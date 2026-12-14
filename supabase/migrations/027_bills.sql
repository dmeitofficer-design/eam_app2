-- ============================================================
-- EAM Platform - Migration 027   (run after 026)
-- Adds: Bill Against Challan.
--   - bills + bill_items. A bill takes lines from one or more approved
--     challans of one customer; a line can be billed in parts across
--     bills, never more than was delivered.
--   - bill_no: INV0001, INV0002… from a sequence, unique, never changed.
--   - same rights as challans: store keepers and accountants create
--     (waits for approval), managers / admins / super admins approve.
--   - money: lines are qty x unit price; then less discount, add
--     service charges, add VAT % (on the amount after both), less AIT %
--     on the lines marked AIT. net_amount is worked out here.
--   - a challan on a bill (that isn't void) is locked: it can't be
--     edited, voided or deleted until the bill is voided or deleted.
--   - an approved bill is voided (keeps its number, frees its lines);
--     a bill that was never approved can be deleted.
--   - reset_challans() also clears INV bills and restarts at INV0001.
-- Safe to run again.
-- ============================================================

-- ── Tables ───────────────────────────────────────────────────

CREATE SEQUENCE IF NOT EXISTS public.bill_no_seq;
REVOKE ALL ON SEQUENCE public.bill_no_seq FROM anon, authenticated, public;

CREATE TABLE IF NOT EXISTS public.bills (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  bill_no           TEXT NOT NULL UNIQUE,
  bill_date         DATE NOT NULL,
  client_id         UUID REFERENCES public.hospital_clients(id) ON DELETE SET NULL,
  client_name       TEXT NOT NULL,
  client_address    TEXT NOT NULL,
  delivery_address  TEXT,
  attention         TEXT,
  mobile            TEXT,
  po_ref            TEXT,            -- "PO: 3262473 (25 Nov 2026)"
  narration         TEXT,
  terms             TEXT,
  discount          NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (discount >= 0),
  service_charge    NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (service_charge >= 0),
  vat_percent       NUMERIC(5,2)  NOT NULL DEFAULT 0 CHECK (vat_percent BETWEEN 0 AND 100),
  ait_percent       NUMERIC(5,2)  NOT NULL DEFAULT 7 CHECK (ait_percent BETWEEN 0 AND 100),
  net_amount        NUMERIC(14,2) NOT NULL DEFAULT 0,
  status            TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'void')),
  void_reason       TEXT,
  approval_status   TEXT NOT NULL DEFAULT 'pending'
                      CHECK (approval_status IN ('pending', 'approved', 'rejected')),
  ever_approved     BOOLEAN NOT NULL DEFAULT false,
  reviewed_by       UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_by_name  TEXT,
  reviewed_at       TIMESTAMPTZ,
  rejection_reason  TEXT,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_by        UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  created_by_name   TEXT,
  updated_by        UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_by_name   TEXT
);
CREATE INDEX IF NOT EXISTS bills_client_idx ON public.bills (client_id);
CREATE INDEX IF NOT EXISTS bills_date_idx ON public.bills (bill_date DESC);

CREATE TABLE IF NOT EXISTS public.bill_items (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  bill_id          UUID NOT NULL REFERENCES public.bills(id) ON DELETE CASCADE,
  line_no          INT NOT NULL,
  -- Where the line came from; kept as text too so the print survives.
  challan_id       UUID REFERENCES public.delivery_challans(id) ON DELETE SET NULL,
  challan_item_id  UUID REFERENCES public.delivery_challan_items(id) ON DELETE SET NULL,
  challan_no       TEXT,
  description      TEXT NOT NULL,
  details          TEXT,             -- extra printed lines (Article: 42201810)
  brand            TEXT,
  model            TEXT,
  origin           TEXT,
  qty              INT NOT NULL CHECK (qty > 0),
  unit             TEXT NOT NULL DEFAULT 'Pcs',
  unit_price       NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (unit_price >= 0),
  ait              BOOLEAN NOT NULL DEFAULT false,
  UNIQUE (bill_id, line_no)
);
CREATE INDEX IF NOT EXISTS bill_items_bill_idx ON public.bill_items (bill_id);
CREATE INDEX IF NOT EXISTS bill_items_challan_item_idx ON public.bill_items (challan_item_id);

-- ── Bill number ──────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.set_bill_no()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n bigint;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    NEW.bill_no := OLD.bill_no;
  ELSIF NEW.bill_no IS NULL OR auth.uid() IS NOT NULL THEN
    n := nextval('public.bill_no_seq');
    NEW.bill_no := 'INV' || lpad(n::text, greatest(4, length(n::text)), '0');
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS set_bill_no ON public.bills;
CREATE TRIGGER set_bill_no
  BEFORE INSERT OR UPDATE ON public.bills
  FOR EACH ROW EXECUTE FUNCTION public.set_bill_no();

-- ── Row security: read only; writes go through the RPCs ──────

ALTER TABLE public.bills ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bill_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bills, public.bill_items FROM anon;
REVOKE INSERT, UPDATE, DELETE ON public.bills, public.bill_items FROM authenticated;
GRANT SELECT ON public.bills, public.bill_items TO authenticated;

DROP POLICY IF EXISTS "Portal users read bills" ON public.bills;
CREATE POLICY "Portal users read bills"
  ON public.bills FOR SELECT TO authenticated
  USING ((SELECT public.can_use_portal())
         AND (approval_status = 'approved'
              OR created_by = auth.uid()
              OR updated_by = auth.uid()
              OR (SELECT public.can_approve_challans())));

DROP POLICY IF EXISTS "Portal users read bill items" ON public.bill_items;
CREATE POLICY "Portal users read bill items"
  ON public.bill_items FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.bills b WHERE b.id = bill_id));

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['bills', 'bill_items']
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

-- ── Billed amounts of challan lines ──────────────────────────

-- Every bill that isn't void counts, pending ones too, so two people
-- can't bill the same pieces. Visible to every portal user (a creator
-- can't read other people's pending bills).
CREATE OR REPLACE FUNCTION public.challan_billed(p_challan_ids uuid[])
RETURNS TABLE (challan_item_id uuid, billed int, bill_nos text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT bi.challan_item_id, sum(bi.qty)::int, string_agg(DISTINCT b.bill_no, ', ')
    FROM public.bill_items bi
    JOIN public.bills b ON b.id = bi.bill_id AND b.status <> 'void'
    JOIN public.delivery_challan_items ci ON ci.id = bi.challan_item_id
   WHERE public.can_use_portal() AND ci.challan_id = ANY (p_challan_ids)
   GROUP BY bi.challan_item_id;
$$;
REVOKE EXECUTE ON FUNCTION public.challan_billed(uuid[]) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.challan_billed(uuid[]) TO authenticated;

-- ── Billed challans are locked ───────────────────────────────

-- Bills that bill any line of a challan (or one line), void ones aside.
CREATE OR REPLACE FUNCTION public.bills_of_challan(p_challan uuid, p_item uuid DEFAULT NULL)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT string_agg(DISTINCT b.bill_no, ', ')
    FROM public.bill_items bi
    JOIN public.bills b ON b.id = bi.bill_id AND b.status <> 'void'
    JOIN public.delivery_challan_items ci ON ci.id = bi.challan_item_id
   WHERE ci.challan_id = p_challan AND (p_item IS NULL OR ci.id = p_item);
$$;
REVOKE EXECUTE ON FUNCTION public.bills_of_challan(uuid, uuid) FROM anon, authenticated, public;

-- Lines can't be removed (edit, delete of the challan) while billed.
CREATE OR REPLACE FUNCTION public.guard_billed_challan_item()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_bills text := public.bills_of_challan(OLD.challan_id, OLD.id);
BEGIN
  IF v_bills IS NOT NULL THEN
    RAISE EXCEPTION 'This challan is on bill %. Void or delete the bill first.', v_bills;
  END IF;
  RETURN OLD;
END;
$$;

-- A billed challan can't be voided either.
CREATE OR REPLACE FUNCTION public.guard_billed_challan()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_bills text;
BEGIN
  IF NEW.status = 'void' AND OLD.status <> 'void' THEN
    v_bills := public.bills_of_challan(OLD.id);
    IF v_bills IS NOT NULL THEN
      RAISE EXCEPTION 'This challan is on bill %. Void or delete the bill first.', v_bills;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS guard_billed_challan ON public.delivery_challan_items;
CREATE TRIGGER guard_billed_challan
  BEFORE DELETE ON public.delivery_challan_items
  FOR EACH ROW EXECUTE FUNCTION public.guard_billed_challan_item();

DROP TRIGGER IF EXISTS guard_billed_challan ON public.delivery_challans;
CREATE TRIGGER guard_billed_challan
  BEFORE UPDATE OF status ON public.delivery_challans
  FOR EACH ROW EXECUTE FUNCTION public.guard_billed_challan();

-- ── Save (create or edit) ────────────────────────────────────

CREATE OR REPLACE FUNCTION public.save_bill(p_id uuid, p jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_approver  boolean := public.can_approve_challans();
  v_role      text := public.my_role();
  v_name      text;
  v_cname     text := nullif(trim(p ->> 'client_name'), '');
  v_caddr     text := nullif(trim(p ->> 'client_address'), '');
  v_items     jsonb := coalesce(p -> 'items', '[]'::jsonb);
  v_item      jsonb;
  v_line      int := 0;
  v_id        uuid;
  v_no        text;
  v_old       public.bills%ROWTYPE;
  v_ci        public.delivery_challan_items%ROWTYPE;
  v_ch        public.delivery_challans%ROWTYPE;
  v_client    uuid;
  v_left      int;
  v_qty       int;
  v_sub       numeric := 0;
  v_ait_base  numeric := 0;
  v_disc      numeric := coalesce(nullif(p ->> 'discount', '')::numeric, 0);
  v_service   numeric := coalesce(nullif(p ->> 'service_charge', '')::numeric, 0);
  v_vat       numeric := coalesce(nullif(p ->> 'vat_percent', '')::numeric, 0);
  v_ait       numeric := coalesce(nullif(p ->> 'ait_percent', '')::numeric, 7);
  v_taxable   numeric;
  v_price     numeric;
  v_used      jsonb := '{}';
  v_rows      jsonb := '[]';
BEGIN
  IF NOT (public.can_use_portal() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'You can''t create or edit bills' USING ERRCODE = '42501';
  END IF;
  IF nullif(p ->> 'bill_date', '') IS NULL OR v_cname IS NULL OR v_caddr IS NULL THEN
    RAISE EXCEPTION 'Date, customer name and address are required';
  END IF;
  IF jsonb_array_length(v_items) = 0 THEN
    RAISE EXCEPTION 'Add at least one item';
  END IF;

  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();

  IF p_id IS NOT NULL THEN
    SELECT * INTO v_old FROM public.bills WHERE id = p_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'This bill no longer exists';
    END IF;
    IF NOT v_approver AND v_old.approval_status <> 'approved'
       AND auth.uid() IS DISTINCT FROM v_old.created_by
       AND auth.uid() IS DISTINCT FROM v_old.updated_by THEN
      RAISE EXCEPTION 'You can''t edit this bill' USING ERRCODE = '42501';
    END IF;
    IF v_old.status = 'void' THEN
      RAISE EXCEPTION 'A void bill can''t be edited';
    END IF;
  END IF;

  -- Every line is checked before the bill gets a number, so a refused
  -- save doesn't leave a gap in the INV numbers.
  FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
    v_line := v_line + 1;
    v_qty := coalesce(nullif(v_item ->> 'qty', '')::int, 0);
    v_price := round(coalesce(nullif(v_item ->> 'unit_price', '')::numeric, 0), 2);
    IF nullif(trim(v_item ->> 'description'), '') IS NULL THEN
      RAISE EXCEPTION 'Item % has no description', v_line;
    END IF;
    IF v_qty < 1 THEN
      RAISE EXCEPTION 'Item %: quantity must be 1 or more', v_line;
    END IF;
    IF v_price < 0 THEN
      RAISE EXCEPTION 'Item %: price can''t be negative', v_line;
    END IF;

    v_ci := NULL;
    v_ch := NULL;
    IF nullif(v_item ->> 'challan_item_id', '') IS NOT NULL THEN
      SELECT * INTO v_ci FROM public.delivery_challan_items
       WHERE id = (v_item ->> 'challan_item_id')::uuid FOR UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Item %: its challan line no longer exists', v_line;
      END IF;
      SELECT * INTO v_ch FROM public.delivery_challans WHERE id = v_ci.challan_id;
      IF v_ch.approval_status <> 'approved' OR v_ch.status = 'void' THEN
        RAISE EXCEPTION 'Challan % isn''t approved, or is void', v_ch.challan_no;
      END IF;
      -- One customer per bill.
      IF v_client IS NULL THEN
        v_client := v_ch.client_id;
      ELSIF v_ch.client_id IS DISTINCT FROM v_client THEN
        RAISE EXCEPTION 'Challan % is for another customer', v_ch.challan_no;
      END IF;
      -- Other bills (not this one, not void) and earlier lines of this one.
      SELECT v_ci.qty - coalesce(sum(bi.qty), 0) - coalesce((v_used ->> v_ci.id::text)::int, 0) INTO v_left
        FROM public.bill_items bi
        JOIN public.bills b ON b.id = bi.bill_id AND b.status <> 'void'
       WHERE bi.challan_item_id = v_ci.id AND bi.bill_id IS DISTINCT FROM p_id;
      IF v_qty > v_left THEN
        RAISE EXCEPTION 'Item %: only % % left to bill on challan %',
          v_line, greatest(v_left, 0), v_ci.unit, v_ch.challan_no;
      END IF;
      v_used := v_used || jsonb_build_object(v_ci.id::text,
                  coalesce((v_used ->> v_ci.id::text)::int, 0) + v_qty);
    END IF;

    v_rows := v_rows || jsonb_build_object(
      'challan_id', v_ch.id, 'challan_item_id', v_ci.id, 'challan_no', v_ch.challan_no,
      'description', trim(v_item ->> 'description'),
      'details', nullif(trim(v_item ->> 'details'), ''),
      'brand', nullif(trim(v_item ->> 'brand'), ''),
      'model', nullif(trim(v_item ->> 'model'), ''),
      'origin', nullif(trim(v_item ->> 'origin'), ''),
      'qty', v_qty,
      'unit', coalesce(nullif(trim(v_item ->> 'unit'), ''), 'Pcs'),
      'unit_price', v_price,
      'ait', coalesce((v_item ->> 'ait')::boolean, false));
    v_sub := v_sub + v_qty * v_price;
    IF coalesce((v_item ->> 'ait')::boolean, false) THEN
      v_ait_base := v_ait_base + v_qty * v_price;
    END IF;
  END LOOP;

  IF v_sub - v_disc + v_service < 0 THEN
    RAISE EXCEPTION 'The discount is more than the bill';
  END IF;

  IF p_id IS NULL THEN
    INSERT INTO public.bills (bill_date, client_name, client_address, created_by, created_by_name)
    VALUES ((p ->> 'bill_date')::date, v_cname, v_caddr, auth.uid(), v_name)
    RETURNING id INTO v_id;
  ELSE
    v_id := p_id;
  END IF;

  DELETE FROM public.bill_items WHERE bill_id = v_id;
  INSERT INTO public.bill_items
    (bill_id, line_no, challan_id, challan_item_id, challan_no, description, details,
     brand, model, origin, qty, unit, unit_price, ait)
  SELECT v_id, r.n, (r.j ->> 'challan_id')::uuid, (r.j ->> 'challan_item_id')::uuid, r.j ->> 'challan_no',
         r.j ->> 'description', r.j ->> 'details', r.j ->> 'brand', r.j ->> 'model', r.j ->> 'origin',
         (r.j ->> 'qty')::int, r.j ->> 'unit', (r.j ->> 'unit_price')::numeric, (r.j ->> 'ait')::boolean
    FROM jsonb_array_elements(v_rows) WITH ORDINALITY AS r(j, n);

  v_taxable := v_sub - v_disc + v_service;

  UPDATE public.bills SET
    bill_date        = (p ->> 'bill_date')::date,
    client_id        = coalesce(v_client, nullif(p ->> 'client_id', '')::uuid),
    client_name      = v_cname,
    client_address   = v_caddr,
    delivery_address = nullif(trim(p ->> 'delivery_address'), ''),
    attention        = nullif(trim(p ->> 'attention'), ''),
    mobile           = nullif(trim(p ->> 'mobile'), ''),
    po_ref           = nullif(trim(p ->> 'po_ref'), ''),
    narration        = nullif(trim(p ->> 'narration'), ''),
    terms            = nullif(trim(p ->> 'terms'), ''),
    discount         = v_disc,
    service_charge   = v_service,
    vat_percent      = v_vat,
    ait_percent      = v_ait,
    -- Same sums as the app: VAT on the amount after discount and charges,
    -- AIT on the AIT lines, each rounded to paisa.
    net_amount       = v_taxable + round(v_taxable * v_vat / 100, 2) - round(v_ait_base * v_ait / 100, 2),
    approval_status  = CASE WHEN v_approver THEN 'approved' ELSE 'pending' END,
    ever_approved    = ever_approved OR v_approver,
    reviewed_by      = CASE WHEN v_approver THEN auth.uid() END,
    reviewed_by_name = CASE WHEN v_approver THEN v_name END,
    reviewed_at      = CASE WHEN v_approver THEN now() END,
    rejection_reason = NULL,
    updated_at       = now(),
    updated_by       = auth.uid(),
    updated_by_name  = v_name
  WHERE id = v_id
  RETURNING bill_no INTO v_no;

  IF NOT v_approver THEN
    PERFORM public.notify_roles(ARRAY['manager', 'admin', 'super_admin', 'superadmin'],
      'Bill ' || v_no || ' awaiting approval',
      coalesce(v_name, 'Someone') || CASE WHEN p_id IS NULL THEN ' created ' ELSE ' edited ' END
        || v_no || ' for ' || v_cname,
      '/bills/' || v_id);
  ELSIF v_role = 'manager' THEN
    PERFORM public.notify_roles(ARRAY['admin', 'super_admin', 'superadmin'],
      'Bill ' || v_no || CASE WHEN p_id IS NULL THEN ' created' ELSE ' edited' END,
      coalesce(v_name, 'A manager') || ' (manager) · ' || v_cname,
      '/bills/' || v_id);
  END IF;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.save_bill(uuid, jsonb) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.save_bill(uuid, jsonb) TO authenticated;

-- ── Review ───────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.review_bill(p_id uuid, approve boolean, reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r      public.bills%ROWTYPE;
  v_name text;
BEGIN
  IF NOT (public.can_approve_challans() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only managers and admins can approve bills' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.bills WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR r.approval_status <> 'pending' THEN
    RAISE EXCEPTION 'This bill was already reviewed';
  END IF;
  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();
  UPDATE public.bills
     SET approval_status  = CASE WHEN approve THEN 'approved' ELSE 'rejected' END,
         ever_approved    = ever_approved OR approve,
         rejection_reason = CASE WHEN approve THEN NULL ELSE nullif(trim(reason), '') END,
         reviewed_by      = auth.uid(),
         reviewed_by_name = v_name,
         reviewed_at      = now()
   WHERE id = p_id;
  IF r.updated_by IS NOT NULL AND r.updated_by IS DISTINCT FROM auth.uid() THEN
    INSERT INTO public.notifications (user_id, title, body, link)
    VALUES (r.updated_by,
            'Bill ' || r.bill_no || CASE WHEN approve THEN ' approved' ELSE ' rejected' END,
            coalesce(v_name, 'An approver')
              || CASE WHEN approve THEN ' approved it.'
                      ELSE ' rejected it' || coalesce(': ' || nullif(trim(reason), ''), '.') END,
            '/bills/' || p_id);
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.review_bill(uuid, boolean, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.review_bill(uuid, boolean, text) TO authenticated;

-- ── Void (approved bills) and delete (never approved) ────────

CREATE OR REPLACE FUNCTION public.void_bill(p_id uuid, reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.can_approve_challans() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only managers and admins can void bills' USING ERRCODE = '42501';
  END IF;
  IF nullif(trim(reason), '') IS NULL THEN
    RAISE EXCEPTION 'Give a reason';
  END IF;
  UPDATE public.bills SET status = 'void', void_reason = trim(reason), updated_at = now()
   WHERE id = p_id AND status <> 'void';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This bill doesn''t exist or is already void';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.void_bill(uuid, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.void_bill(uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.delete_bill(p_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.bills%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.bills WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This bill no longer exists';
  END IF;
  IF NOT (public.session_is_active() AND (public.can_approve_challans()
          OR (public.can_use_portal() AND auth.uid() IN (r.created_by, r.updated_by)))) THEN
    RAISE EXCEPTION 'You can''t delete this bill' USING ERRCODE = '42501';
  END IF;
  -- An approved bill went out with its number; it's voided instead.
  IF r.ever_approved THEN
    RAISE EXCEPTION 'Bill % was approved; void it instead', r.bill_no;
  END IF;
  DELETE FROM public.bills WHERE id = p_id;
  DELETE FROM public.notifications WHERE link = '/bills/' || p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.delete_bill(uuid) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.delete_bill(uuid) TO authenticated;

-- ── Reset (super admin, end of testing): bills go too ────────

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
  -- Bills first: they lock the challans they bill.
  DELETE FROM public.bills WHERE bill_no LIKE 'INV%';
  DELETE FROM public.notifications WHERE link LIKE '/bills/%';
  PERFORM setval('public.bill_no_seq', 1, false);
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
