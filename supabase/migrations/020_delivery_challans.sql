-- ============================================================
-- EAM Platform - Migration 020   (run after 019, on its own run)
-- Adds: the Delivery Challan portal.
--   - portal roles, kept apart from the client manager's role levels:
--       creators  : store_keeper, accountant  (changes wait for approval)
--       approvers : manager, admin, super_admin (changes apply at once;
--                   a manager's changes notify the admins)
--     operators (data_entry) and viewers never see the portal.
--   - delivery_challans + delivery_challan_items. Every write goes
--     through the RPCs below; the tables only grant SELECT.
--   - challan_no: CN0001, CN0002… from a sequence, unique, never
--     changed. Rows inserted without a signed-in user (restore, SQL
--     import of old challans as O3415…) keep the number they bring.
--   - a client typed in that isn't in the list becomes a pending
--     client (approved in the client manager as usual).
--   - delete: approvers delete (→ Trash); creators request it and an
--     approver accepts or rejects. Managers and admins can restore
--     challans from the Trash; only super admins delete for good.
--   - manager also gets purchases (can_manage_purchases).
--   - machine_config.default_warranty_months + RPCs so portal users
--     can add a model to the Machine Library and save its warranty.
-- Safe to run again.
-- ============================================================

-- ── Portal helpers ───────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.my_role()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT role::text FROM public.profiles WHERE id = auth.uid() AND NOT is_banned;
$$;

CREATE OR REPLACE FUNCTION public.can_use_portal()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(public.my_role() IN
    ('store_keeper', 'accountant', 'manager', 'admin', 'super_admin', 'superadmin'), false);
$$;

CREATE OR REPLACE FUNCTION public.can_approve_challans()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(public.my_role() IN ('manager', 'admin', 'super_admin', 'superadmin'), false);
$$;

REVOKE EXECUTE ON FUNCTION public.my_role() FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.can_use_portal() FROM anon, public;
REVOKE EXECUTE ON FUNCTION public.can_approve_challans() FROM anon, public;
GRANT EXECUTE ON FUNCTION public.my_role() TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_use_portal() TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_approve_challans() TO authenticated;

-- Everyone with one of p_roles (except the actor).
CREATE OR REPLACE FUNCTION public.notify_roles(
  p_roles text[], p_title text, p_body text, p_link text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.notifications (user_id, title, body, link)
  SELECT id, p_title, p_body, p_link
    FROM public.profiles
   WHERE role::text = ANY (p_roles)
     AND NOT is_banned
     AND id IS DISTINCT FROM auth.uid();
$$;
REVOKE EXECUTE ON FUNCTION public.notify_roles(text[], text, text, text) FROM anon, authenticated, public;

-- ── New users: allow the new roles ───────────────────────────

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_role text := NEW.raw_app_meta_data ->> 'role';
BEGIN
  IF v_role IS NULL OR v_role NOT IN
     ('user', 'accountant', 'store_keeper', 'manager', 'data_entry', 'admin') THEN
    v_role := 'user';
  END IF;

  INSERT INTO public.profiles (id, full_name, role, email)
  VALUES (
    NEW.id,
    nullif(trim(NEW.raw_user_meta_data ->> 'full_name'), ''),
    v_role::public.app_role,
    NEW.email
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

-- ── Purchases: managers too ──────────────────────────────────

CREATE OR REPLACE FUNCTION public.can_manage_purchases()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.current_role_level() >= 3
      OR coalesce(public.my_role() IN ('accountant', 'manager'), false);
$$;

-- ── Tables ───────────────────────────────────────────────────

CREATE SEQUENCE IF NOT EXISTS public.challan_no_seq;
REVOKE ALL ON SEQUENCE public.challan_no_seq FROM anon, authenticated, public;

CREATE TABLE IF NOT EXISTS public.delivery_challans (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  challan_no           TEXT NOT NULL UNIQUE,
  file_no              TEXT,
  challan_date         DATE NOT NULL,
  -- Bill-to: the link plus the name/address as printed on this challan.
  client_id            UUID REFERENCES public.hospital_clients(id) ON DELETE SET NULL,
  client_name          TEXT NOT NULL,
  client_address       TEXT NOT NULL,
  to_dept              TEXT,               -- "Procurement Dept"
  -- Final destination: another client (a group's other site) or free text.
  deliver_client_id    UUID REFERENCES public.hospital_clients(id) ON DELETE SET NULL,
  delivery_address     TEXT NOT NULL,
  contact_name         TEXT,
  contact_phone        TEXT,
  subject              TEXT,
  quotation_no         TEXT,
  quotation_date       DATE,
  work_order_no        TEXT,
  work_order_date      DATE,
  delivery_order_no    TEXT,
  delivery_order_date  DATE,
  extra_refs           JSONB NOT NULL DEFAULT '[]',  -- [{label, number, date}]
  note                 TEXT,
  status               TEXT NOT NULL DEFAULT 'issued'
                         CHECK (status IN ('issued', 'delivered', 'void')),
  void_reason          TEXT,
  approval_status      TEXT NOT NULL DEFAULT 'pending'
                         CHECK (approval_status IN ('pending', 'approved', 'rejected')),
  reviewed_by          UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_by_name     TEXT,
  reviewed_at          TIMESTAMPTZ,
  rejection_reason     TEXT,
  delete_requested_by      UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  delete_requested_by_name TEXT,
  delete_requested_at      TIMESTAMPTZ,
  delete_reason            TEXT,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_by           UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_by_name      TEXT,
  updated_by           UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_by_name      TEXT
);
CREATE INDEX IF NOT EXISTS delivery_challans_client_idx ON public.delivery_challans (client_id);
CREATE INDEX IF NOT EXISTS delivery_challans_deliver_idx ON public.delivery_challans (deliver_client_id);
CREATE INDEX IF NOT EXISTS delivery_challans_date_idx ON public.delivery_challans (challan_date DESC);

CREATE TABLE IF NOT EXISTS public.delivery_challan_items (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  challan_id      UUID NOT NULL REFERENCES public.delivery_challans(id) ON DELETE CASCADE,
  line_no         INT NOT NULL,
  description     TEXT NOT NULL,
  brand           TEXT,
  model           TEXT,
  origin          TEXT,
  serials         TEXT[] NOT NULL DEFAULT '{}',
  qty             INT NOT NULL CHECK (qty > 0),
  unit            TEXT NOT NULL DEFAULT 'Pcs',
  warranty_months INT CHECK (warranty_months IS NULL OR warranty_months > 0),
  remarks         TEXT,
  UNIQUE (challan_id, line_no)
);
CREATE INDEX IF NOT EXISTS delivery_challan_items_challan_idx
  ON public.delivery_challan_items (challan_id);

-- ── Challan number ───────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.set_challan_no()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n bigint;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    NEW.challan_no := OLD.challan_no;
  ELSIF NEW.challan_no IS NULL OR auth.uid() IS NOT NULL THEN
    n := nextval('public.challan_no_seq');
    NEW.challan_no := 'CN' || lpad(n::text, greatest(4, length(n::text)), '0');
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS set_challan_no ON public.delivery_challans;
CREATE TRIGGER set_challan_no
  BEFORE INSERT OR UPDATE ON public.delivery_challans
  FOR EACH ROW EXECUTE FUNCTION public.set_challan_no();

-- ── Row security: read only; writes go through the RPCs ──────

ALTER TABLE public.delivery_challans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_challan_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.delivery_challans, public.delivery_challan_items FROM anon;
REVOKE INSERT, UPDATE, DELETE ON public.delivery_challans, public.delivery_challan_items FROM authenticated;
GRANT SELECT ON public.delivery_challans, public.delivery_challan_items TO authenticated;

DROP POLICY IF EXISTS "Portal users read challans" ON public.delivery_challans;
CREATE POLICY "Portal users read challans"
  ON public.delivery_challans FOR SELECT TO authenticated
  USING ((SELECT public.can_use_portal())
         AND (approval_status = 'approved'
              OR created_by = auth.uid()
              OR updated_by = auth.uid()
              OR (SELECT public.can_approve_challans())));

-- Items follow their challan (its policy applies inside the subquery).
DROP POLICY IF EXISTS "Portal users read challan items" ON public.delivery_challan_items;
CREATE POLICY "Portal users read challan items"
  ON public.delivery_challan_items FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.delivery_challans c WHERE c.id = challan_id));

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['delivery_challans', 'delivery_challan_items']
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS "Require active session" ON public.%I', t);
    EXECUTE format(
      'CREATE POLICY "Require active session" ON public.%I
         AS RESTRICTIVE FOR ALL TO authenticated
         USING ((SELECT public.session_is_active()))
         WITH CHECK ((SELECT public.session_is_active()))', t);
  END LOOP;
END;
$$;

-- ── Save (create or edit) ────────────────────────────────────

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
        (name, address, division, contact_person_name, contact_person_designation, contact_person_phone)
      VALUES (v_cname, v_caddr, 'Dhaka',
              coalesce(nullif(trim(p ->> 'contact_name'), ''), ''), '',
              coalesce(nullif(trim(p ->> 'contact_phone'), ''), ''))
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

-- ── Approve / reject an edit ─────────────────────────────────

CREATE OR REPLACE FUNCTION public.review_challan(p_id uuid, approve boolean, reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r      public.delivery_challans%ROWTYPE;
  v_name text;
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

  UPDATE public.delivery_challans
     SET approval_status  = CASE WHEN approve THEN 'approved' ELSE 'rejected' END,
         rejection_reason = CASE WHEN approve THEN NULL ELSE nullif(trim(reason), '') END,
         reviewed_by      = auth.uid(),
         reviewed_by_name = v_name,
         reviewed_at      = now()
   WHERE id = p_id;

  PERFORM public.notify_user(r.updated_by,
    'Challan ' || r.challan_no || CASE WHEN approve THEN ' approved' ELSE ' rejected' END,
    r.client_name || CASE WHEN NOT approve AND coalesce(trim(reason), '') <> ''
                          THEN ' — ' || trim(reason) ELSE '' END,
    '/challans/' || p_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.review_challan(uuid, boolean, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.review_challan(uuid, boolean, text) TO authenticated;

-- ── Void (approvers only; the number stays used) ─────────────

CREATE OR REPLACE FUNCTION public.void_challan(p_id uuid, reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_no text;
BEGIN
  IF NOT (public.can_approve_challans() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only managers and admins can void challans' USING ERRCODE = '42501';
  END IF;
  IF nullif(trim(reason), '') IS NULL THEN
    RAISE EXCEPTION 'Give a reason for voiding';
  END IF;
  UPDATE public.delivery_challans
     SET status = 'void', void_reason = trim(reason), updated_at = now(),
         updated_by = auth.uid(),
         updated_by_name = (SELECT coalesce(nullif(trim(full_name), ''), email)
                              FROM public.profiles WHERE id = auth.uid())
   WHERE id = p_id AND status <> 'void'
  RETURNING challan_no INTO v_no;
  IF v_no IS NULL THEN
    RAISE EXCEPTION 'This challan is already void or no longer exists';
  END IF;
  IF public.my_role() = 'manager' THEN
    PERFORM public.notify_roles(ARRAY['admin', 'super_admin', 'superadmin'],
      'Challan ' || v_no || ' voided', trim(reason), '/challans/' || p_id);
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.void_challan(uuid, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.void_challan(uuid, text) TO authenticated;

-- ── Delete: approvers at once, creators by request ───────────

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

CREATE OR REPLACE FUNCTION public.review_challan_delete(p_id uuid, approve boolean, note text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.delivery_challans%ROWTYPE;
BEGIN
  IF NOT (public.can_approve_challans() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only managers and admins can review delete requests' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.delivery_challans WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR r.delete_requested_at IS NULL THEN
    RAISE EXCEPTION 'This request was already handled';
  END IF;

  -- Cleared first too, so a restored challan doesn't come back "asked to delete".
  UPDATE public.delivery_challans
     SET delete_requested_by = NULL, delete_requested_by_name = NULL,
         delete_requested_at = NULL, delete_reason = NULL
   WHERE id = p_id;
  IF approve THEN
    DELETE FROM public.delivery_challans WHERE id = p_id;  -- → Trash
  END IF;

  PERFORM public.notify_user(r.delete_requested_by,
    'Delete of ' || r.challan_no || CASE WHEN approve THEN ' approved' ELSE ' rejected' END,
    r.client_name || CASE WHEN coalesce(trim(note), '') <> '' THEN ' — ' || trim(note) ELSE '' END,
    CASE WHEN approve THEN NULL ELSE '/challans/' || p_id END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.review_challan_delete(uuid, boolean, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.review_challan_delete(uuid, boolean, text) TO authenticated;

-- ── Machine Library from the portal ──────────────────────────

ALTER TABLE public.machine_config ADD COLUMN IF NOT EXISTS default_warranty_months INT;

-- Adds the brand (if new) and the model. Returns false if the model was already there.
CREATE OR REPLACE FUNCTION public.add_library_model(p_brand text, p_model text, p_genre text DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_brand text := nullif(trim(p_brand), '');
  v_model text := nullif(trim(p_model), '');
  v_genre text := nullif(trim(p_genre), '');
  n int;
BEGIN
  IF NOT (public.can_use_portal() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'You can''t add to the Machine Library' USING ERRCODE = '42501';
  END IF;
  IF v_brand IS NULL OR v_model IS NULL THEN
    RAISE EXCEPTION 'Brand and model are required';
  END IF;
  INSERT INTO public.machine_config (config_type, value, sort_order)
  VALUES ('brand', v_brand, 1000) ON CONFLICT (config_type, value) DO NOTHING;
  IF v_genre IS NOT NULL THEN
    INSERT INTO public.machine_config (config_type, value, sort_order)
    VALUES ('genre', v_genre, 1000) ON CONFLICT (config_type, value) DO NOTHING;
  END IF;
  INSERT INTO public.machine_config (config_type, value, brand, genre, sort_order)
  VALUES ('model', v_model, v_brand, v_genre, 1000) ON CONFLICT (config_type, value) DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.add_library_model(text, text, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.add_library_model(text, text, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_model_warranty(p_model text, p_months int)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.can_use_portal() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'You can''t change the Machine Library' USING ERRCODE = '42501';
  END IF;
  UPDATE public.machine_config
     SET default_warranty_months = CASE WHEN p_months > 0 THEN p_months END
   WHERE config_type = 'model' AND value = trim(p_model);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.set_model_warranty(text, int) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.set_model_warranty(text, int) TO authenticated;

-- ── Trash: challans go there too ─────────────────────────────

CREATE OR REPLACE FUNCTION public.trash_row()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_row   jsonb := to_jsonb(OLD);
  v_top   boolean := TG_ARGV[0] = 'top';
  v_label text;
  v_extra jsonb;
BEGIN
  -- Child rows only travel with a parent deleted in this transaction.
  IF NOT v_top AND NOT EXISTS (
       SELECT 1 FROM public.trash WHERE batch = txid_current() AND is_top) THEN
    RETURN OLD;
  END IF;

  v_label := CASE TG_TABLE_NAME
    WHEN 'hospital_clients'   THEN v_row ->> 'name'
    WHEN 'installed_machines' THEN concat_ws(' ', v_row ->> 'brand', v_row ->> 'model',
                                             '(' || (v_row ->> 'serial_number') || ')')
    WHEN 'engineers'          THEN v_row ->> 'name'
    WHEN 'machine_config'     THEN concat_ws(': ', v_row ->> 'config_type', v_row ->> 'value')
    WHEN 'purchase_bills'     THEN concat_ws(' · ', v_row ->> 'dme_no', 'bill ' || (v_row ->> 'bill_no'))
    WHEN 'purchase_bill_items' THEN v_row ->> 'description'
    WHEN 'purchase_item_serials' THEN v_row ->> 'serial_no'
    WHEN 'machine_parts'      THEN concat_ws(' ', v_row ->> 'part_name', v_row ->> 'serial_number')
    WHEN 'delivery_challans'  THEN concat_ws(' · ', v_row ->> 'challan_no', v_row ->> 'client_name')
    WHEN 'delivery_challan_items' THEN v_row ->> 'description'
    ELSE TG_TABLE_NAME
  END;

  -- Deleting a machine unlinks its purchased parts (ON DELETE SET NULL);
  -- remember them so a restore links them again.
  IF TG_TABLE_NAME = 'installed_machines' THEN
    SELECT jsonb_build_object('serial_ids', jsonb_agg(id))
      INTO v_extra
      FROM public.purchase_item_serials
     WHERE machine_id = OLD.id
    HAVING count(*) > 0;
  END IF;

  INSERT INTO public.trash
    (batch, table_name, row_id, label, row_data, extra, is_top, deleted_by, deleted_by_name)
  VALUES (
    txid_current(), TG_TABLE_NAME, (v_row ->> 'id')::uuid,
    coalesce(nullif(v_label, ''), TG_TABLE_NAME), v_row, v_extra, v_top, auth.uid(),
    (SELECT coalesce(nullif(trim(full_name), ''), email) FROM public.profiles WHERE id = auth.uid())
  );
  RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trash_row ON public.delivery_challans;
CREATE TRIGGER trash_row BEFORE DELETE ON public.delivery_challans
  FOR EACH ROW EXECUTE FUNCTION public.trash_row('top');
DROP TRIGGER IF EXISTS trash_row ON public.delivery_challan_items;
CREATE TRIGGER trash_row BEFORE DELETE ON public.delivery_challan_items
  FOR EACH ROW EXECUTE FUNCTION public.trash_row('child');

-- A batch made only of challan rows: managers and admins may see and restore it.
CREATE OR REPLACE FUNCTION public.is_challan_batch(p_batch bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT NOT EXISTS (
    SELECT 1 FROM public.trash
     WHERE batch = p_batch
       AND table_name NOT IN ('delivery_challans', 'delivery_challan_items'));
$$;

DROP POLICY IF EXISTS "Super admins can read trash" ON public.trash;
DROP POLICY IF EXISTS "Read trash" ON public.trash;
CREATE POLICY "Read trash"
  ON public.trash FOR SELECT TO authenticated
  USING ((SELECT public.is_super_admin())
         OR ((SELECT public.can_approve_challans())
             AND table_name IN ('delivery_challans', 'delivery_challan_items')));

-- Same as 017, plus: challan batches for managers / admins.
CREATE OR REPLACE FUNCTION public.restore_trash(p_batch bigint)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r      public.trash%ROWTYPE;
  v_cols text;
  n      int := 0;
BEGIN
  IF NOT (public.is_super_admin()
          OR (public.can_approve_challans() AND public.is_challan_batch(p_batch))) THEN
    RAISE EXCEPTION 'You can''t restore this from the trash' USING ERRCODE = '42501';
  END IF;

  -- Without a signed-in user the audit, approval, number and pin triggers
  -- keep the stored values (original "added by", approval state, numbers).
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('app.restoring', 'on', true);

  -- Parents before children.
  FOR r IN
    SELECT * FROM public.trash WHERE batch = p_batch
     ORDER BY CASE table_name
                WHEN 'hospital_clients' THEN 0 WHEN 'engineers' THEN 0
                WHEN 'machine_config' THEN 0 WHEN 'purchase_bills' THEN 0
                WHEN 'delivery_challans' THEN 0
                WHEN 'installed_machines' THEN 1 WHEN 'purchase_bill_items' THEN 1
                ELSE 2 END,
              id
  LOOP
    SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum)
      INTO v_cols
      FROM pg_catalog.pg_attribute
     WHERE attrelid = ('public.' || quote_ident(r.table_name))::regclass
       AND attnum > 0 AND NOT attisdropped AND attgenerated = '';

    BEGIN
      EXECUTE format(
        'INSERT INTO public.%I (%s) SELECT %s FROM jsonb_populate_record(NULL::public.%I, $1)',
        r.table_name, v_cols, v_cols, r.table_name)
      USING r.row_data;
    EXCEPTION
      WHEN unique_violation THEN
        RAISE EXCEPTION '"%" cannot be restored: it already exists again.', r.label;
      WHEN foreign_key_violation THEN
        RAISE EXCEPTION '"%" cannot be restored: what it belonged to was deleted for good.', r.label;
    END;

    IF r.extra ? 'serial_ids' THEN
      UPDATE public.purchase_item_serials
         SET machine_id = r.row_id
       WHERE machine_id IS NULL
         AND id IN (SELECT (jsonb_array_elements_text(r.extra -> 'serial_ids'))::uuid);
    END IF;
    n := n + 1;
  END LOOP;

  IF n = 0 THEN
    RAISE EXCEPTION 'Nothing to restore: it was already restored or deleted for good.';
  END IF;
  DELETE FROM public.trash WHERE batch = p_batch;
  RETURN n;
END;
$$;
