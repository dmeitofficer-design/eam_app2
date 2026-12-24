-- 033_client_ledger.sql
--
-- A ledger for every client. Bills and their payments stay where they are;
-- client_ledger holds what has no bill:
--   opening_due  what the client already owed before bills were in the app
--   due_payment  money received against that old due
--   advance      money received before any bill, for a challan, a job order
--                or quotation number, or nothing yet (a note says what for)
--   refund       an unused advance given back
--
-- An advance is used by a bill payment (bill_payments.advance_id) or by a
-- due_payment (source_id). Those rows move money already received, so they
-- carry the method 'Advance' and are never counted as received again.
-- What is left of an advance is always worked out from these rows, never
-- stored: removing one gives the money back to the advance.
--
-- Accountants, managers and admins write (no approval, managers and admins
-- are told), like bill payments. Safe to run again.

CREATE SEQUENCE IF NOT EXISTS public.money_receipt_no_seq;
REVOKE ALL ON SEQUENCE public.money_receipt_no_seq FROM anon, authenticated, public;

CREATE TABLE IF NOT EXISTS public.client_ledger (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id       uuid NOT NULL REFERENCES public.hospital_clients (id),
  kind            text NOT NULL CHECK (kind IN ('opening_due', 'due_payment', 'advance', 'refund')),
  entry_date      date NOT NULL,
  amount          numeric(14,2) NOT NULL CHECK (amount > 0),
  method          text CHECK (method IN ('Cash', 'Cheque', 'Bank transfer', 'Mobile banking', 'Other', 'Advance')),
  reference       text,
  note            text,
  -- What an advance is for. Job orders and quotations are typed numbers.
  link_kind       text CHECK (link_kind IN ('challan', 'job_order', 'quotation')),
  link_no         text,
  challan_id      uuid REFERENCES public.delivery_challans (id) ON DELETE SET NULL,
  -- The advance this row takes from.
  source_id       uuid REFERENCES public.client_ledger (id),
  receipt_no      text UNIQUE,       -- MR0001, on money received
  created_at      timestamptz NOT NULL DEFAULT now(),
  created_by      uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  created_by_name text,
  CHECK (CASE kind
           WHEN 'opening_due' THEN method IS NULL AND source_id IS NULL
           WHEN 'advance'     THEN method IS NOT NULL AND method <> 'Advance' AND source_id IS NULL
           WHEN 'refund'      THEN method IS NOT NULL AND method <> 'Advance' AND source_id IS NOT NULL
           ELSE method IS NOT NULL AND (method = 'Advance') = (source_id IS NOT NULL)
         END)
);
CREATE INDEX IF NOT EXISTS client_ledger_client_idx ON public.client_ledger (client_id);
CREATE INDEX IF NOT EXISTS client_ledger_source_idx ON public.client_ledger (source_id);

ALTER TABLE public.client_ledger ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.client_ledger FROM anon;
REVOKE INSERT, UPDATE, DELETE ON public.client_ledger FROM authenticated;
GRANT SELECT ON public.client_ledger TO authenticated;

DROP POLICY IF EXISTS "Portal users read the client ledger" ON public.client_ledger;
CREATE POLICY "Portal users read the client ledger"
  ON public.client_ledger FOR SELECT TO authenticated
  USING ((SELECT public.can_use_portal()));

DROP POLICY IF EXISTS "Require active session" ON public.client_ledger;
CREATE POLICY "Require active session" ON public.client_ledger
  AS RESTRICTIVE FOR ALL TO authenticated
  USING ((SELECT public.session_is_active()))
  WITH CHECK ((SELECT public.session_is_active()));

-- ── Bill payments from an advance ────────────────────────────
ALTER TABLE public.bill_payments
  ADD COLUMN IF NOT EXISTS advance_id uuid REFERENCES public.client_ledger (id);
CREATE INDEX IF NOT EXISTS bill_payments_advance_idx ON public.bill_payments (advance_id);

ALTER TABLE public.bill_payments DROP CONSTRAINT IF EXISTS bill_payments_method_check;
ALTER TABLE public.bill_payments ADD CONSTRAINT bill_payments_method_check
  CHECK (method IN ('Cash', 'Cheque', 'Bank transfer', 'Mobile banking', 'Other', 'Advance'));
-- add_bill_payment() takes the method from the app; without an advance
-- behind it, 'Advance' would be money from nowhere.
ALTER TABLE public.bill_payments DROP CONSTRAINT IF EXISTS bill_payments_advance_check;
ALTER TABLE public.bill_payments ADD CONSTRAINT bill_payments_advance_check
  CHECK ((method = 'Advance') = (advance_id IS NOT NULL));

-- 029's guard, plus: a bill paid from an advance stays with its client.
CREATE OR REPLACE FUNCTION public.guard_paid_bill()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF (NEW.status = 'void' AND OLD.status <> 'void')
     OR NEW.approval_status <> 'approved'
     OR NEW.net_amount IS DISTINCT FROM OLD.net_amount THEN
    IF EXISTS (SELECT 1 FROM public.bill_payments WHERE bill_id = OLD.id) THEN
      RAISE EXCEPTION 'Bill % has payments. Remove them first to void it or change its total.', OLD.bill_no;
    END IF;
  END IF;
  IF NEW.client_id IS DISTINCT FROM OLD.client_id
     AND EXISTS (SELECT 1 FROM public.bill_payments WHERE bill_id = OLD.id AND advance_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Bill % is paid from an advance. Remove that payment first to change its customer.', OLD.bill_no;
  END IF;
  RETURN NEW;
END;
$$;

-- ── A client with ledger entries can't be deleted ────────────
CREATE OR REPLACE FUNCTION public.guard_client_ledger()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.client_ledger WHERE client_id = OLD.id) THEN
    RAISE EXCEPTION '% has entries in the client ledger, so it can''t be deleted.', OLD.name;
  END IF;
  RETURN OLD;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.guard_client_ledger() FROM anon, authenticated, public;
DROP TRIGGER IF EXISTS guard_client_ledger ON public.hospital_clients;
CREATE TRIGGER guard_client_ledger
  BEFORE DELETE ON public.hospital_clients
  FOR EACH ROW EXECUTE FUNCTION public.guard_client_ledger();

-- ── What is left ─────────────────────────────────────────────
-- For the functions below, which lock the advance / the client first.
CREATE OR REPLACE FUNCTION public.advance_left(p_advance uuid)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT a.amount
       - coalesce((SELECT sum(amount) FROM public.bill_payments WHERE advance_id = a.id), 0)
       - coalesce((SELECT sum(amount) FROM public.client_ledger WHERE source_id = a.id), 0)
    FROM public.client_ledger a WHERE a.id = p_advance AND a.kind = 'advance';
$$;
REVOKE EXECUTE ON FUNCTION public.advance_left(uuid) FROM anon, authenticated, public;

CREATE OR REPLACE FUNCTION public.old_due_left(p_client uuid)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(sum(CASE kind WHEN 'opening_due' THEN amount ELSE -amount END), 0)
    FROM public.client_ledger WHERE client_id = p_client AND kind IN ('opening_due', 'due_payment');
$$;
REVOKE EXECUTE ON FUNCTION public.old_due_left(uuid) FROM anon, authenticated, public;

-- ── Record ───────────────────────────────────────────────────
-- An opening due, an advance, a payment of the old due, or a refund.
CREATE OR REPLACE FUNCTION public.add_client_ledger(p_client uuid, p jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c        public.hospital_clients%ROWTYPE;
  a        public.client_ledger%ROWTYPE;
  v_kind   text := p ->> 'kind';
  v_amt    numeric := round(coalesce(nullif(p ->> 'amount', '')::numeric, 0), 2);
  v_link   text := nullif(p ->> 'link_kind', '');
  v_no     text := nullif(trim(p ->> 'link_no'), '');
  v_ch     uuid := nullif(p ->> 'challan_id', '')::uuid;
  v_source uuid;
  v_left   numeric;
  v_n      bigint;
  v_rcpt   text;
  v_name   text;
  v_id     uuid;
BEGIN
  IF NOT (public.can_record_payments() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only accountants, managers and admins can change the client ledger' USING ERRCODE = '42501';
  END IF;
  -- One change to a client's old due at a time.
  SELECT * INTO c FROM public.hospital_clients WHERE id = p_client FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This client no longer exists';
  END IF;
  IF v_kind IS NULL OR v_kind NOT IN ('opening_due', 'due_payment', 'advance', 'refund') THEN
    RAISE EXCEPTION 'Unknown ledger entry';
  END IF;
  IF nullif(p ->> 'entry_date', '') IS NULL THEN
    RAISE EXCEPTION 'Give the date';
  END IF;
  IF v_amt <= 0 THEN
    RAISE EXCEPTION 'The amount must be more than 0';
  END IF;

  IF v_kind = 'due_payment' THEN
    v_left := public.old_due_left(p_client);
    IF v_amt > v_left THEN
      RAISE EXCEPTION 'Only Tk % of the old due is left to pay', v_left;
    END IF;
  ELSIF v_kind = 'refund' THEN
    v_source := nullif(p ->> 'source_id', '')::uuid;
    SELECT * INTO a FROM public.client_ledger
     WHERE id = v_source AND kind = 'advance' AND client_id = p_client FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'This advance no longer exists';
    END IF;
    v_left := public.advance_left(v_source);
    IF v_amt > v_left THEN
      RAISE EXCEPTION 'Only Tk % of advance % is unused', v_left, a.receipt_no;
    END IF;
  END IF;

  IF v_kind <> 'advance' OR v_link IS NULL THEN
    v_link := NULL;
    v_no := NULL;
    v_ch := NULL;
  ELSIF v_link = 'challan' THEN
    SELECT challan_no INTO v_no FROM public.delivery_challans
     WHERE id = v_ch AND client_id = p_client AND status <> 'void';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Pick one of this client''s challans';
    END IF;
  ELSE
    v_ch := NULL;
    IF v_no IS NULL THEN
      RAISE EXCEPTION 'Give the % number', replace(v_link, '_', ' ');
    END IF;
  END IF;

  IF v_kind IN ('advance', 'due_payment') THEN
    v_n := nextval('public.money_receipt_no_seq');
    v_rcpt := 'MR' || lpad(v_n::text, greatest(4, length(v_n::text)), '0');
  END IF;

  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();
  INSERT INTO public.client_ledger
    (client_id, kind, entry_date, amount, method, reference, note,
     link_kind, link_no, challan_id, source_id, receipt_no, created_by, created_by_name)
  VALUES
    (p_client, v_kind, (p ->> 'entry_date')::date, v_amt,
     CASE WHEN v_kind <> 'opening_due' THEN coalesce(nullif(p ->> 'method', ''), 'Other') END,
     nullif(trim(p ->> 'reference'), ''), nullif(trim(p ->> 'note'), ''),
     v_link, v_no, v_ch, v_source, v_rcpt, auth.uid(), v_name)
  RETURNING id INTO v_id;

  PERFORM public.notify_roles(ARRAY['manager', 'admin', 'super_admin', 'superadmin'],
    CASE v_kind WHEN 'opening_due' THEN 'Opening due for '
                WHEN 'due_payment' THEN 'Old due payment from '
                WHEN 'advance'     THEN 'Advance from '
                ELSE 'Advance refunded to ' END || c.name,
    coalesce(v_name, 'Someone') || ' recorded Tk ' || v_amt
      || CASE WHEN v_no IS NOT NULL THEN ' for ' || replace(v_link, '_', ' ') || ' ' || v_no ELSE '' END,
    '/clients/' || p_client || '/ledger');
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.add_client_ledger(uuid, jsonb) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.add_client_ledger(uuid, jsonb) TO authenticated;

-- ── Use an advance ───────────────────────────────────────────
-- On a bill, or (p_bill null) on the client's old due. One row does both
-- sides: the due and the unused advance go down by the same amount.
CREATE OR REPLACE FUNCTION public.use_advance(p_advance uuid, p_bill uuid, p_amount numeric)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  a        public.client_ledger%ROWTYPE;
  b        public.bills%ROWTYPE;
  v_amt    numeric := round(coalesce(p_amount, 0), 2);
  v_left   numeric;
  v_today  date := (now() AT TIME ZONE 'Asia/Dhaka')::date;
  v_client uuid;
  v_cname  text;
  v_name   text;
BEGIN
  IF NOT (public.can_record_payments() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only accountants, managers and admins can use an advance' USING ERRCODE = '42501';
  END IF;
  IF v_amt <= 0 THEN
    RAISE EXCEPTION 'The amount must be more than 0';
  END IF;

  -- The bill or client is locked before the advance, as everywhere here.
  IF p_bill IS NOT NULL THEN
    SELECT * INTO b FROM public.bills WHERE id = p_bill FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'This bill no longer exists';
    END IF;
  ELSE
    SELECT client_id INTO v_client FROM public.client_ledger WHERE id = p_advance;
    PERFORM 1 FROM public.hospital_clients WHERE id = v_client FOR UPDATE;
  END IF;
  SELECT * INTO a FROM public.client_ledger WHERE id = p_advance AND kind = 'advance' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This advance no longer exists';
  END IF;
  v_left := public.advance_left(p_advance);
  IF v_amt > v_left THEN
    RAISE EXCEPTION 'Only Tk % of advance % is unused', v_left, a.receipt_no;
  END IF;
  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();

  IF p_bill IS NOT NULL THEN
    IF b.client_id IS DISTINCT FROM a.client_id THEN
      RAISE EXCEPTION 'Advance % is from another customer', a.receipt_no;
    END IF;
    IF b.status = 'void' OR b.approval_status <> 'approved' THEN
      RAISE EXCEPTION 'An advance can only be used on an approved bill';
    END IF;
    SELECT b.net_amount - coalesce(sum(amount), 0) INTO v_left
      FROM public.bill_payments WHERE bill_id = p_bill;
    IF v_amt > v_left THEN
      RAISE EXCEPTION 'Only Tk % is left to pay on %', v_left, b.bill_no;
    END IF;
    INSERT INTO public.bill_payments (bill_id, paid_on, amount, method, reference, advance_id, created_by, created_by_name)
    VALUES (p_bill, v_today, v_amt, 'Advance', a.receipt_no, p_advance, auth.uid(), v_name);
  ELSE
    v_left := public.old_due_left(a.client_id);
    IF v_amt > v_left THEN
      RAISE EXCEPTION 'Only Tk % of the old due is left to pay', v_left;
    END IF;
    INSERT INTO public.client_ledger
      (client_id, kind, entry_date, amount, method, reference, source_id, created_by, created_by_name)
    VALUES (a.client_id, 'due_payment', v_today, v_amt, 'Advance', a.receipt_no, p_advance, auth.uid(), v_name);
  END IF;

  SELECT name INTO v_cname FROM public.hospital_clients WHERE id = a.client_id;
  PERFORM public.notify_roles(ARRAY['manager', 'admin', 'super_admin', 'superadmin'],
    'Advance used on ' || coalesce(b.bill_no, 'the old due'),
    coalesce(v_name, 'Someone') || ' used Tk ' || v_amt || ' of ' || v_cname || '''s advance ' || a.receipt_no,
    CASE WHEN p_bill IS NULL THEN '/clients/' || a.client_id || '/ledger' ELSE '/bills/' || p_bill END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.use_advance(uuid, uuid, numeric) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.use_advance(uuid, uuid, numeric) TO authenticated;

-- ── Remove (a mistake) ───────────────────────────────────────
-- Managers / admins, or whoever recorded it. A bill payment made from an
-- advance is removed with delete_bill_payment(), as before.
CREATE OR REPLACE FUNCTION public.delete_client_ledger(p_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r        public.client_ledger%ROWTYPE;
  v_client uuid;
  v_cname  text;
  v_name   text;
BEGIN
  SELECT client_id INTO v_client FROM public.client_ledger WHERE id = p_id;
  SELECT name INTO v_cname FROM public.hospital_clients WHERE id = v_client FOR UPDATE;
  SELECT * INTO r FROM public.client_ledger WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This entry no longer exists';
  END IF;
  IF NOT (public.session_is_active() AND (public.can_approve_challans()
          OR (public.can_record_payments() AND auth.uid() = r.created_by))) THEN
    RAISE EXCEPTION 'You can''t remove this entry' USING ERRCODE = '42501';
  END IF;
  IF r.kind = 'advance' AND public.advance_left(p_id) <> r.amount THEN
    RAISE EXCEPTION 'Advance % is already used or refunded. Remove that first.', r.receipt_no;
  END IF;
  IF r.kind = 'opening_due' AND public.old_due_left(r.client_id) < r.amount THEN
    RAISE EXCEPTION 'The old due already has payments. Remove them first.';
  END IF;
  DELETE FROM public.client_ledger WHERE id = p_id;

  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();
  PERFORM public.notify_roles(ARRAY['manager', 'admin', 'super_admin', 'superadmin'],
    'Ledger entry removed for ' || v_cname,
    coalesce(v_name, 'Someone') || ' removed Tk ' || r.amount || ' ('
      || CASE r.kind WHEN 'opening_due' THEN 'opening due' WHEN 'due_payment' THEN 'old due payment'
                     WHEN 'advance' THEN 'advance' ELSE 'refund' END
      || ', ' || to_char(r.entry_date, 'DD.MM.YYYY') || ')',
    '/clients/' || r.client_id || '/ledger');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.delete_client_ledger(uuid) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.delete_client_ledger(uuid) TO authenticated;
