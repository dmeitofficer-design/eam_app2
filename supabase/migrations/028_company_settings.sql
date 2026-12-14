-- 028_company_settings.sql
--
-- Bills phase 2: company details printed on bills (bank, signatory) and
-- the VAT / AIT defaults, edited by admins. VAT can be locked so bills
-- can't change it. Each bill keeps a copy of the details it was saved
-- with, so old bills reprint the same. Also: last prices for suggestions.

CREATE TABLE IF NOT EXISTS public.company_settings (
  id                boolean PRIMARY KEY DEFAULT true CHECK (id),
  company_name      text NOT NULL DEFAULT 'Digital Machinery Equipment',
  bank_account_name text NOT NULL DEFAULT 'Digital Machinery Equipment',
  bank_account_no   text NOT NULL DEFAULT '1502436027001',
  bank_name         text NOT NULL DEFAULT 'The City Bank PLC.',
  bank_branch       text NOT NULL DEFAULT 'House: 28, Road: 11, Block: F, Banani, Gulshan, Dhaka-1212',
  bank_routing      text NOT NULL DEFAULT '225260438 / CIBLBDDH',
  signatory_name    text NOT NULL DEFAULT 'Md. Razu Raihan (Akil)',
  signatory_title   text NOT NULL DEFAULT 'Accounts Officer',
  signatory_phone   text NOT NULL DEFAULT '+8801321222166',
  vat_percent       numeric(5,2) NOT NULL DEFAULT 0 CHECK (vat_percent BETWEEN 0 AND 100),
  vat_locked        boolean NOT NULL DEFAULT false,
  ait_percent       numeric(5,2) NOT NULL DEFAULT 7 CHECK (ait_percent BETWEEN 0 AND 100),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  updated_by        uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  updated_by_name   text
);
INSERT INTO public.company_settings (id) VALUES (true) ON CONFLICT DO NOTHING;

ALTER TABLE public.company_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.company_settings FROM anon;
REVOKE INSERT, DELETE ON public.company_settings FROM authenticated;
GRANT SELECT, UPDATE ON public.company_settings TO authenticated;

DROP POLICY IF EXISTS "Portal users read company settings" ON public.company_settings;
CREATE POLICY "Portal users read company settings"
  ON public.company_settings FOR SELECT TO authenticated
  USING ((SELECT public.can_use_portal()));

DROP POLICY IF EXISTS "Admins edit company settings" ON public.company_settings;
CREATE POLICY "Admins edit company settings"
  ON public.company_settings FOR UPDATE TO authenticated
  USING ((SELECT public.is_admin_or_super()))
  WITH CHECK ((SELECT public.is_admin_or_super()));

DROP POLICY IF EXISTS "Require active session" ON public.company_settings;
CREATE POLICY "Require active session" ON public.company_settings
  AS RESTRICTIVE FOR ALL TO authenticated
  USING ((SELECT public.session_is_active()))
  WITH CHECK ((SELECT public.session_is_active()));

-- Who changed it, set here so the app can't fake it.
CREATE OR REPLACE FUNCTION public.stamp_company_settings()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  NEW.id := true;
  NEW.updated_at := now();
  NEW.updated_by := auth.uid();
  NEW.updated_by_name := (SELECT coalesce(nullif(trim(full_name), ''), email)
                            FROM public.profiles WHERE id = auth.uid());
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS stamp_company_settings ON public.company_settings;
CREATE TRIGGER stamp_company_settings
  BEFORE UPDATE ON public.company_settings
  FOR EACH ROW EXECUTE FUNCTION public.stamp_company_settings();

-- The details a bill was saved with (null on bills from before this).
ALTER TABLE public.bills ADD COLUMN IF NOT EXISTS company jsonb;

-- ── Last prices ──────────────────────────────────────────────
-- Latest price per item (model, else description) per customer, from
-- bills that aren't void. The app prefers the same customer's price.
CREATE OR REPLACE FUNCTION public.last_bill_prices()
RETURNS TABLE (item_key text, client_name text, unit_price numeric, bill_no text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT DISTINCT ON (k, b.client_name)
         k, b.client_name, bi.unit_price, b.bill_no
    FROM public.bill_items bi
    JOIN public.bills b ON b.id = bi.bill_id AND b.status <> 'void'
    CROSS JOIN LATERAL (SELECT lower(trim(coalesce(nullif(trim(bi.model), ''), bi.description)))) AS x(k)
   WHERE public.can_use_portal() AND bi.unit_price > 0
   ORDER BY k, b.client_name, b.bill_date DESC, b.created_at DESC;
$$;
REVOKE EXECUTE ON FUNCTION public.last_bill_prices() FROM anon, public;
GRANT EXECUTE ON FUNCTION public.last_bill_prices() TO authenticated;

-- ── save_bill: VAT lock and the company copy ─────────────────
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
  v_set       public.company_settings%ROWTYPE;
BEGIN
  IF NOT (public.can_use_portal() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'You can''t create or edit bills' USING ERRCODE = '42501';
  END IF;
  IF nullif(p ->> 'bill_date', '') IS NULL OR v_cname IS NULL OR v_caddr IS NULL THEN
    RAISE EXCEPTION 'Date, customer name and address are required';
  END IF;
  SELECT * INTO v_set FROM public.company_settings WHERE id;
  IF coalesce(v_set.vat_locked, false) AND v_vat IS DISTINCT FROM v_set.vat_percent THEN
    RAISE EXCEPTION 'VAT is fixed at % percent by an admin', v_set.vat_percent;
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
    company          = to_jsonb(v_set) - 'id' - 'updated_at' - 'updated_by' - 'updated_by_name',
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
