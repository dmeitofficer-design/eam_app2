-- ============================================================
-- EAM Platform - Migration 021   (run after 020)
-- Fixes found by testing the challan rules as each role:
--   - save_challan(): a challan for a new customer failed, because
--     district and genre have no default on hospital_clients.
--   - save_challan(), delete_challan(): staff could change, or ask to
--     delete, another person's unapproved challan they can't see.
-- Safe to run again.
-- ============================================================

CREATE OR REPLACE FUNCTION public.save_challan(p_id uuid, p jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_approver  boolean := public.can_approve_challans();
  v_role      text := public.my_role();
  v_name      text;
  v_client    uuid := nullif(p ->> 'client_id', '')::uuid;
  v_cname     text := nullif(trim(p ->> 'client_name'), '');
  v_caddr     text := nullif(trim(p ->> 'client_address'), '');
  v_daddr     text := nullif(trim(p ->> 'delivery_address'), '');
  v_items     jsonb := coalesce(p -> 'items', '[]'::jsonb);
  v_item      jsonb;
  v_line      int := 0;
  v_id        uuid;
  v_no        text;
  v_old       public.delivery_challans%ROWTYPE;
BEGIN
  IF NOT (public.can_use_portal() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'You can''t create or edit challans' USING ERRCODE = '42501';
  END IF;
  IF nullif(p ->> 'challan_date', '') IS NULL OR v_cname IS NULL
     OR v_caddr IS NULL OR v_daddr IS NULL THEN
    RAISE EXCEPTION 'Date, customer name, address and final destination are required';
  END IF;
  IF jsonb_array_length(v_items) = 0 THEN
    RAISE EXCEPTION 'Add at least one item';
  END IF;

  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();

  IF p_id IS NOT NULL THEN
    SELECT * INTO v_old FROM public.delivery_challans WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'This challan no longer exists';
    END IF;
    -- Same rule as the SELECT policy: no editing what you can't see.
    IF NOT v_approver AND v_old.approval_status <> 'approved'
       AND auth.uid() IS DISTINCT FROM v_old.created_by
       AND auth.uid() IS DISTINCT FROM v_old.updated_by THEN
      RAISE EXCEPTION 'You can''t edit this challan' USING ERRCODE = '42501';
    END IF;
    IF v_old.status = 'void' THEN
      RAISE EXCEPTION 'A void challan can''t be edited';
    END IF;
  END IF;

  -- A customer that isn't in the list yet becomes a pending client.
  IF v_client IS NULL THEN
    SELECT id INTO v_client FROM public.hospital_clients
     WHERE lower(trim(name)) = lower(v_cname)
     ORDER BY (approval_status = 'approved') DESC
     LIMIT 1;
    IF v_client IS NULL THEN
      INSERT INTO public.hospital_clients
        (name, address, division, contact_person_name, contact_person_designation, contact_person_phone,
         district, genre)
      VALUES (v_cname, v_caddr, 'Dhaka',
              coalesce(nullif(trim(p ->> 'contact_name'), ''), ''), '',
              coalesce(nullif(trim(p ->> 'contact_phone'), ''), ''),
              '', 'General')
      RETURNING id INTO v_client;
    END IF;
  END IF;

  IF p_id IS NULL THEN
    INSERT INTO public.delivery_challans (challan_date, client_name, client_address, delivery_address,
                                          created_by, created_by_name)
    VALUES ((p ->> 'challan_date')::date, v_cname, v_caddr, v_daddr, auth.uid(), v_name)
    RETURNING id INTO v_id;
  ELSE
    v_id := p_id;
  END IF;

  UPDATE public.delivery_challans SET
    file_no             = nullif(trim(p ->> 'file_no'), ''),
    challan_date        = (p ->> 'challan_date')::date,
    client_id           = v_client,
    client_name         = v_cname,
    client_address      = v_caddr,
    to_dept             = nullif(trim(p ->> 'to_dept'), ''),
    deliver_client_id   = nullif(p ->> 'deliver_client_id', '')::uuid,
    delivery_address    = v_daddr,
    contact_name        = nullif(trim(p ->> 'contact_name'), ''),
    contact_phone       = nullif(trim(p ->> 'contact_phone'), ''),
    subject             = nullif(trim(p ->> 'subject'), ''),
    quotation_no        = nullif(trim(p ->> 'quotation_no'), ''),
    quotation_date      = nullif(p ->> 'quotation_date', '')::date,
    work_order_no       = nullif(trim(p ->> 'work_order_no'), ''),
    work_order_date     = nullif(p ->> 'work_order_date', '')::date,
    delivery_order_no   = nullif(trim(p ->> 'delivery_order_no'), ''),
    delivery_order_date = nullif(p ->> 'delivery_order_date', '')::date,
    extra_refs          = coalesce(p -> 'extra_refs', '[]'::jsonb),
    note                = nullif(trim(p ->> 'note'), ''),
    approval_status     = CASE WHEN v_approver THEN 'approved' ELSE 'pending' END,
    reviewed_by         = CASE WHEN v_approver THEN auth.uid() END,
    reviewed_by_name    = CASE WHEN v_approver THEN v_name END,
    reviewed_at         = CASE WHEN v_approver THEN now() END,
    rejection_reason    = NULL,
    updated_at          = now(),
    updated_by          = auth.uid(),
    updated_by_name     = v_name
  WHERE id = v_id
  RETURNING challan_no INTO v_no;

  -- Not a delete of the challan, so the old lines skip the trash.
  DELETE FROM public.delivery_challan_items WHERE challan_id = v_id;
  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
    v_line := v_line + 1;
    IF nullif(trim(v_item ->> 'description'), '') IS NULL THEN
      RAISE EXCEPTION 'Item % has no description', v_line;
    END IF;
    IF coalesce((v_item ->> 'qty')::int, 0) < 1 THEN
      RAISE EXCEPTION 'Item %: quantity must be 1 or more', v_line;
    END IF;
    INSERT INTO public.delivery_challan_items
      (challan_id, line_no, description, brand, model, origin, serials, qty, unit, warranty_months, remarks)
    VALUES (
      v_id, v_line,
      trim(v_item ->> 'description'),
      nullif(trim(v_item ->> 'brand'), ''),
      nullif(trim(v_item ->> 'model'), ''),
      nullif(trim(v_item ->> 'origin'), ''),
      ARRAY(SELECT trim(s) FROM jsonb_array_elements_text(coalesce(v_item -> 'serials', '[]'::jsonb)) s
             WHERE trim(s) <> ''),
      (v_item ->> 'qty')::int,
      coalesce(nullif(trim(v_item ->> 'unit'), ''), 'Pcs'),
      nullif(v_item ->> 'warranty_months', '')::int,
      nullif(trim(v_item ->> 'remarks'), '')
    );
  END LOOP;

  IF NOT v_approver THEN
    PERFORM public.notify_roles(ARRAY['manager', 'admin', 'super_admin', 'superadmin'],
      'Challan ' || v_no || ' awaiting approval',
      coalesce(v_name, 'Someone') || CASE WHEN p_id IS NULL THEN ' created ' ELSE ' edited ' END
        || v_no || ' for ' || v_cname,
      '/challans/' || v_id);
  ELSIF v_role = 'manager' THEN
    PERFORM public.notify_roles(ARRAY['admin', 'super_admin', 'superadmin'],
      'Challan ' || v_no || CASE WHEN p_id IS NULL THEN ' created' ELSE ' edited' END,
      coalesce(v_name, 'A manager') || ' (manager) · ' || v_cname,
      '/challans/' || v_id);
  END IF;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.save_challan(uuid, jsonb) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.save_challan(uuid, jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.delete_challan(p_id uuid, reason text DEFAULT NULL)
RETURNS boolean   -- true = deleted, false = request sent
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r      public.delivery_challans%ROWTYPE;
  v_name text;
BEGIN
  IF NOT (public.can_use_portal() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'You can''t delete challans' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.delivery_challans WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This challan no longer exists';
  END IF;
  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();

  IF public.can_approve_challans() THEN
    DELETE FROM public.delivery_challans WHERE id = p_id;  -- → Trash
    IF public.my_role() = 'manager' THEN
      PERFORM public.notify_roles(ARRAY['admin', 'super_admin', 'superadmin'],
        'Challan ' || r.challan_no || ' deleted',
        coalesce(v_name, 'A manager') || ' (manager) · ' || r.client_name || ' · restore it from the Trash',
        '/trash');
    END IF;
    RETURN true;
  END IF;

  -- Same rule as the SELECT policy: no acting on what you can't see.
  IF r.approval_status <> 'approved'
     AND auth.uid() IS DISTINCT FROM r.created_by
     AND auth.uid() IS DISTINCT FROM r.updated_by THEN
    RAISE EXCEPTION 'You can''t delete this challan' USING ERRCODE = '42501';
  END IF;
  IF r.delete_requested_at IS NOT NULL THEN
    RAISE EXCEPTION 'A delete request for this challan is already waiting';
  END IF;
  UPDATE public.delivery_challans
     SET delete_requested_by = auth.uid(), delete_requested_by_name = v_name,
         delete_requested_at = now(), delete_reason = nullif(trim(reason), '')
   WHERE id = p_id;
  PERFORM public.notify_roles(ARRAY['manager', 'admin', 'super_admin', 'superadmin'],
    'Delete challan ' || r.challan_no || '?',
    coalesce(v_name, 'Someone') || ' asked to delete it'
      || CASE WHEN coalesce(trim(reason), '') <> '' THEN ' — ' || trim(reason) ELSE '' END,
    '/challans/' || p_id);
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.delete_challan(uuid, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.delete_challan(uuid, text) TO authenticated;
