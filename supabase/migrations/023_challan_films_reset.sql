-- ============================================================
-- EAM Platform - Migration 023   (run after 022)
-- - Items get a size (X-ray films: 11X14) and an optional second count
--   (20 Pkt + 04 Carton). save_challan() and review_challan() carry them.
-- - reset_challans(): super admins delete every CN challan, its trash and
--   notifications, and start numbering at CN0001 again (end of testing).
-- Safe to run again.
-- ============================================================

ALTER TABLE public.delivery_challan_items
  ADD COLUMN IF NOT EXISTS size      TEXT,
  ADD COLUMN IF NOT EXISTS pack_qty  INT CHECK (pack_qty IS NULL OR pack_qty > 0),
  ADD COLUMN IF NOT EXISTS pack_unit TEXT;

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
    IF coalesce(nullif(v_item ->> 'pack_qty', '')::int, 1) < 1 THEN
      RAISE EXCEPTION 'Item %: carton count must be 1 or more', v_line;
    END IF;
    INSERT INTO public.delivery_challan_items
      (challan_id, line_no, description, brand, model, origin, serials, qty, unit, warranty_months, remarks,
       size, pack_qty, pack_unit)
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
      nullif(trim(v_item ->> 'remarks'), ''),
      nullif(trim(v_item ->> 'size'), ''),
      nullif(v_item ->> 'pack_qty', '')::int,
      CASE WHEN nullif(v_item ->> 'pack_qty', '') IS NOT NULL
           THEN coalesce(nullif(trim(v_item ->> 'pack_unit'), ''), 'Carton') END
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

CREATE OR REPLACE FUNCTION public.review_challan(p_id uuid, approve boolean, reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r         public.delivery_challans%ROWTYPE;
  v         public.delivery_challans%ROWTYPE;
  v_name    text;
  v_restore boolean;
BEGIN
  IF NOT (public.can_approve_challans() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only managers and admins can approve challans' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.delivery_challans WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR r.approval_status <> 'pending' THEN
    RAISE EXCEPTION 'This challan was already reviewed';
  END IF;
  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();
  v_restore := NOT approve AND r.approved_version IS NOT NULL;

  IF v_restore THEN
    v := jsonb_populate_record(NULL::public.delivery_challans, r.approved_version);
    -- Void and delete-request state are not part of an edit, so they stay.
    -- Linked customers and users may have been deleted meanwhile.
    UPDATE public.delivery_challans SET
      file_no             = v.file_no,
      challan_date        = v.challan_date,
      client_id           = (SELECT id FROM public.hospital_clients WHERE id = v.client_id),
      client_name         = v.client_name,
      client_address      = v.client_address,
      to_dept             = v.to_dept,
      deliver_client_id   = (SELECT id FROM public.hospital_clients WHERE id = v.deliver_client_id),
      delivery_address    = v.delivery_address,
      contact_name        = v.contact_name,
      contact_phone       = v.contact_phone,
      subject             = v.subject,
      quotation_no        = v.quotation_no,
      quotation_date      = v.quotation_date,
      work_order_no       = v.work_order_no,
      work_order_date     = v.work_order_date,
      delivery_order_no   = v.delivery_order_no,
      delivery_order_date = v.delivery_order_date,
      extra_refs          = v.extra_refs,
      note                = v.note,
      approval_status     = 'approved',
      rejection_reason    = NULL,
      reviewed_by         = (SELECT id FROM auth.users WHERE id = v.reviewed_by),
      reviewed_by_name    = v.reviewed_by_name,
      reviewed_at         = v.reviewed_at,
      updated_at          = v.updated_at,
      updated_by          = (SELECT id FROM auth.users WHERE id = v.updated_by),
      updated_by_name     = v.updated_by_name
    WHERE id = p_id;

    -- Not a delete of the challan, so the rejected lines skip the trash.
    DELETE FROM public.delivery_challan_items WHERE challan_id = p_id;
    INSERT INTO public.delivery_challan_items
      (id, challan_id, line_no, description, brand, model, origin, serials, qty, unit, warranty_months, remarks,
       size, pack_qty, pack_unit)
    SELECT i.id, p_id, i.line_no, i.description, i.brand, i.model, i.origin, i.serials, i.qty, i.unit,
           i.warranty_months, i.remarks, i.size, i.pack_qty, i.pack_unit
      FROM jsonb_populate_recordset(NULL::public.delivery_challan_items, r.approved_version -> 'items') i;
  ELSE
    UPDATE public.delivery_challans
       SET approval_status  = CASE WHEN approve THEN 'approved' ELSE 'rejected' END,
           rejection_reason = CASE WHEN approve THEN NULL ELSE nullif(trim(reason), '') END,
           reviewed_by      = auth.uid(),
           reviewed_by_name = v_name,
           reviewed_at      = now()
     WHERE id = p_id;
  END IF;

  PERFORM public.notify_user(r.updated_by,
    CASE WHEN v_restore THEN 'Edit of challan ' ELSE 'Challan ' END
      || r.challan_no || CASE WHEN approve THEN ' approved' ELSE ' rejected' END,
    r.client_name || CASE WHEN v_restore THEN ' · the approved version is back' ELSE '' END
      || CASE WHEN NOT approve AND coalesce(trim(reason), '') <> ''
              THEN ' — ' || trim(reason) ELSE '' END,
    '/challans/' || p_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.review_challan(uuid, boolean, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.review_challan(uuid, boolean, text) TO authenticated;

-- ── Reset (super admin, end of testing) ──────────────────────

CREATE OR REPLACE FUNCTION public.reset_challans()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n int;
BEGIN
  IF NOT (public.is_super_admin() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only a super admin can reset challans' USING ERRCODE = '42501';
  END IF;
  -- Old imported challans (O3415…) are kept; only CN numbers are reset.
  DELETE FROM public.delivery_challans WHERE challan_no LIKE 'CN%';
  GET DIAGNOSTICS n = ROW_COUNT;
  -- Gone for good: nothing in the Trash could be restored with a used number.
  DELETE FROM public.trash
   WHERE batch IN (SELECT batch FROM public.trash
                    WHERE table_name = 'delivery_challans' AND row_data ->> 'challan_no' LIKE 'CN%');
  DELETE FROM public.notifications WHERE link LIKE '/challans/%';
  PERFORM setval('public.challan_no_seq', 1, false);
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.reset_challans() FROM anon, public;
GRANT EXECUTE ON FUNCTION public.reset_challans() TO authenticated;
