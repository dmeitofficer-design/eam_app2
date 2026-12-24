-- 036_ledger_vouchers.sql
--
-- Every money transaction takes two people, and nothing recorded can be
-- edited or removed.
--
-- What someone records (opening due, advance, old due payment, refund,
-- use of an advance, payment on a bill) becomes a voucher that waits. It
-- reaches client_ledger / bill_payments only when a second person approves
-- it, so every sum over those tables counts approved money only:
--   recorded by an accountant -> a manager or an admin approves
--   recorded by a manager     -> an accountant or an admin approves
--   recorded by an admin      -> an accountant, a manager or another admin
-- Amounts are checked when recorded and again when approved.
--
-- A mistake is corrected by a reversal, which is a voucher too. Approving
-- it takes the entry out of the sums; the voucher keeps the whole entry,
-- and the ledger prints both the entry and its reversal.
--
-- Also here: an opening due keeps the old contract (products, value, what
-- was already paid), several company bank accounts, and receipt numbers
-- stored on bill payments (a reversal must not renumber the others).
-- Safe to run again.

-- ── New details ──────────────────────────────────────────────
ALTER TABLE public.client_ledger
  ADD COLUMN IF NOT EXISTS items            jsonb,    -- [{"name","qty"}]: an old contract's or advance's products
  -- An opening due's contract. amount stays what is left to pay:
  -- contract_value minus the prior payments.
  ADD COLUMN IF NOT EXISTS contract_value   numeric(14,2),
  ADD COLUMN IF NOT EXISTS prior_payments   jsonb,    -- [{"date","amount","method","reference"}]
  ADD COLUMN IF NOT EXISTS bank_account     jsonb,    -- our account, copied from company_settings
  ADD COLUMN IF NOT EXISTS approved_by_name text;
ALTER TABLE public.bill_payments
  ADD COLUMN IF NOT EXISTS bank_account     jsonb,
  ADD COLUMN IF NOT EXISTS approved_by_name text,
  ADD COLUMN IF NOT EXISTS receipt_no       text;

-- Payments from before keep the number the app printed: INV0005-R2.
UPDATE public.bill_payments p SET receipt_no = x.no
  FROM (SELECT bp.id, b.bill_no || '-R' || row_number() OVER (PARTITION BY bp.bill_id ORDER BY bp.paid_on, bp.created_at) AS no
          FROM public.bill_payments bp JOIN public.bills b ON b.id = bp.bill_id) x
 WHERE x.id = p.id AND p.receipt_no IS NULL AND p.advance_id IS NULL
   AND p.approved_by_name IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS bill_payments_receipt_idx ON public.bill_payments (receipt_no);

-- The bank_* columns stay the account printed on bills; these are the others:
-- [{"account_name","account_no","bank_name","branch","routing"}].
ALTER TABLE public.company_settings
  ADD COLUMN IF NOT EXISTS bank_accounts jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(bank_accounts) = 'array');

-- ── Vouchers ─────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.ledger_vouchers (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind             text NOT NULL CHECK (kind IN
                     ('opening_due', 'due_payment', 'advance', 'refund', 'use_advance', 'bill_payment', 'reversal')),
  client_id        uuid REFERENCES public.hospital_clients (id) ON DELETE SET NULL,
  client_name      text NOT NULL,
  bill_id          uuid REFERENCES public.bills (id) ON DELETE SET NULL,
  bill_no          text,
  entry_date       date NOT NULL,
  amount           numeric(14,2) NOT NULL CHECK (amount > 0),
  -- The other details. A reversal's: ledger_id or payment_id, reason, and
  -- original (the entry's whole row).
  payload          jsonb NOT NULL DEFAULT '{}',
  status           text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'withdrawn')),
  created_at       timestamptz NOT NULL DEFAULT now(),
  created_by       uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  created_by_name  text,
  created_role     text NOT NULL,
  reviewed_at      timestamptz,
  reviewed_by      uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  reviewed_by_name text,
  review_reason    text
);
CREATE INDEX IF NOT EXISTS ledger_vouchers_client_idx ON public.ledger_vouchers (client_id);
CREATE INDEX IF NOT EXISTS ledger_vouchers_bill_idx ON public.ledger_vouchers (bill_id);
CREATE INDEX IF NOT EXISTS ledger_vouchers_pending_idx ON public.ledger_vouchers (created_at) WHERE status = 'pending';

ALTER TABLE public.ledger_vouchers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.ledger_vouchers FROM anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.ledger_vouchers FROM authenticated;
GRANT SELECT ON public.ledger_vouchers TO authenticated;

DROP POLICY IF EXISTS "Portal users read vouchers" ON public.ledger_vouchers;
CREATE POLICY "Portal users read vouchers"
  ON public.ledger_vouchers FOR SELECT TO authenticated
  USING ((SELECT public.can_use_portal()));

DROP POLICY IF EXISTS "Require active session" ON public.ledger_vouchers;
CREATE POLICY "Require active session" ON public.ledger_vouchers
  AS RESTRICTIVE FOR ALL TO authenticated
  USING ((SELECT public.session_is_active()))
  WITH CHECK ((SELECT public.session_is_active()));

-- ── Guards: same rules, new wording ──────────────────────────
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
      RAISE EXCEPTION 'Bill % has payments. Reverse them first to void it or change its total.', OLD.bill_no;
    END IF;
  END IF;
  IF NEW.client_id IS DISTINCT FROM OLD.client_id
     AND EXISTS (SELECT 1 FROM public.bill_payments WHERE bill_id = OLD.id AND advance_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Bill % is paid from an advance. Reverse that payment first to change its customer.', OLD.bill_no;
  END IF;
  RETURN NEW;
END;
$$;

-- Also while a transaction waits, or once one was reversed.
CREATE OR REPLACE FUNCTION public.guard_client_ledger()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.client_ledger WHERE client_id = OLD.id)
     OR EXISTS (SELECT 1 FROM public.ledger_vouchers
                 WHERE client_id = OLD.id AND (status = 'pending' OR (status = 'approved' AND bill_id IS NULL))) THEN
    RAISE EXCEPTION '% has entries in the client ledger, so it can''t be deleted.', OLD.name;
  END IF;
  RETURN OLD;
END;
$$;

-- ── Check, and post, one voucher ─────────────────────────────
-- p_post false: only the checks, when it is recorded. True: the same
-- checks again, then the entry, when it is approved. Locks the bill or the
-- client before the advance, as everywhere.
CREATE OR REPLACE FUNCTION public.post_voucher(v public.ledger_vouchers, p_post boolean, p_approver text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  p         jsonb := v.payload;
  b         public.bills%ROWTYPE;
  a         public.client_ledger%ROWTYPE;
  r         public.client_ledger%ROWTYPE;
  v_source  uuid := nullif(p ->> 'source_id', '')::uuid;
  v_method  text := coalesce(nullif(p ->> 'method', ''), 'Other');
  v_left    numeric;
  v_n       bigint;
  v_receipt text;
BEGIN
  IF v.kind = 'bill_payment' OR v.bill_id IS NOT NULL THEN
    SELECT * INTO b FROM public.bills WHERE id = v.bill_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'This bill no longer exists';
    END IF;
  ELSE
    PERFORM 1 FROM public.hospital_clients WHERE id = v.client_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'This client no longer exists';
    END IF;
  END IF;

  IF v.kind = 'reversal' THEN
    IF p ? 'payment_id' THEN
      PERFORM 1 FROM public.bill_payments WHERE id = (p ->> 'payment_id')::uuid FOR UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'This payment is already reversed';
      END IF;
      IF p_post THEN
        DELETE FROM public.bill_payments WHERE id = (p ->> 'payment_id')::uuid;
      END IF;
    ELSE
      SELECT * INTO r FROM public.client_ledger WHERE id = (p ->> 'ledger_id')::uuid FOR UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'This entry is already reversed';
      END IF;
      IF r.kind = 'advance' AND public.advance_left(r.id) <> r.amount THEN
        RAISE EXCEPTION 'Advance % is already used or refunded. Reverse that first.', r.receipt_no;
      END IF;
      IF r.kind = 'opening_due' AND public.old_due_left(r.client_id) < r.amount THEN
        RAISE EXCEPTION 'The old due already has payments. Reverse them first.';
      END IF;
      IF p_post THEN
        DELETE FROM public.client_ledger WHERE id = r.id;
      END IF;
    END IF;
    RETURN;
  END IF;

  -- Only real money has a method the user picks.
  IF v.kind <> 'use_advance' AND v_method NOT IN ('Cash', 'Cheque', 'Bank transfer', 'Mobile banking', 'Other') THEN
    RAISE EXCEPTION 'Pick how the money was paid';
  END IF;

  IF v.kind IN ('refund', 'use_advance') THEN
    SELECT * INTO a FROM public.client_ledger
     WHERE id = v_source AND kind = 'advance' AND client_id = v.client_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'This advance no longer exists';
    END IF;
    v_left := public.advance_left(v_source);
    IF v.amount > v_left THEN
      RAISE EXCEPTION 'Only Tk % of advance % is unused', v_left, a.receipt_no;
    END IF;
  END IF;

  IF v.bill_id IS NOT NULL THEN
    IF v.kind = 'use_advance' AND b.client_id IS DISTINCT FROM a.client_id THEN
      RAISE EXCEPTION 'Advance % is from another customer', a.receipt_no;
    END IF;
    IF b.status = 'void' OR b.approval_status <> 'approved' THEN
      RAISE EXCEPTION 'Payments can only be recorded on approved bills';
    END IF;
    SELECT b.net_amount - coalesce(sum(amount), 0) INTO v_left
      FROM public.bill_payments WHERE bill_id = b.id;
    IF v.amount > v_left THEN
      RAISE EXCEPTION 'Only Tk % is left to pay on %', v_left, b.bill_no;
    END IF;
  ELSIF v.kind IN ('due_payment', 'use_advance') THEN
    v_left := public.old_due_left(v.client_id);
    IF v.amount > v_left THEN
      RAISE EXCEPTION 'Only Tk % of the old due is left to pay', v_left;
    END IF;
  END IF;

  IF NOT p_post THEN
    RETURN;
  END IF;

  -- Numbered here, so a rejected voucher leaves no gap.
  IF v.kind IN ('advance', 'due_payment', 'bill_payment') THEN
    v_n := nextval('public.money_receipt_no_seq');
    v_receipt := 'MR' || lpad(v_n::text, greatest(4, length(v_n::text)), '0');
  END IF;

  IF v.bill_id IS NOT NULL THEN
    INSERT INTO public.bill_payments
      (bill_id, paid_on, amount, method, reference, note, advance_id, bank_account, receipt_no,
       created_by, created_by_name, approved_by_name)
    VALUES
      (v.bill_id, v.entry_date, v.amount,
       CASE v.kind WHEN 'use_advance' THEN 'Advance' ELSE v_method END,
       CASE v.kind WHEN 'use_advance' THEN a.receipt_no ELSE p ->> 'reference' END,
       p ->> 'note', a.id, nullif(p -> 'bank_account', 'null'), v_receipt,
       v.created_by, v.created_by_name, p_approver);
  ELSE
    INSERT INTO public.client_ledger
      (client_id, kind, entry_date, amount, method, reference, note, link_kind, link_no, challan_id,
       source_id, receipt_no, items, contract_value, prior_payments, bank_account,
       created_by, created_by_name, approved_by_name)
    VALUES
      (v.client_id, CASE v.kind WHEN 'use_advance' THEN 'due_payment' ELSE v.kind END, v.entry_date, v.amount,
       CASE v.kind WHEN 'opening_due' THEN NULL WHEN 'use_advance' THEN 'Advance' ELSE v_method END,
       CASE v.kind WHEN 'use_advance' THEN a.receipt_no ELSE p ->> 'reference' END,
       p ->> 'note', p ->> 'link_kind', p ->> 'link_no', nullif(p ->> 'challan_id', '')::uuid,
       a.id, v_receipt, nullif(p -> 'items', 'null'), (p ->> 'contract_value')::numeric,
       nullif(p -> 'prior_payments', 'null'), nullif(p -> 'bank_account', 'null'),
       v.created_by, v.created_by_name, p_approver);
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.post_voucher(public.ledger_vouchers, boolean, text) FROM anon, authenticated, public;

CREATE OR REPLACE FUNCTION public.voucher_title(v public.ledger_vouchers)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE v.kind
           WHEN 'opening_due'  THEN 'Opening due for ' || v.client_name
           WHEN 'due_payment'  THEN 'Old due payment from ' || v.client_name
           WHEN 'advance'      THEN 'Advance from ' || v.client_name
           WHEN 'refund'       THEN 'Refund to ' || v.client_name
           WHEN 'use_advance'  THEN 'Advance used on ' || coalesce(v.bill_no, 'the old due of ' || v.client_name)
           WHEN 'bill_payment' THEN 'Payment on ' || v.bill_no
           ELSE 'Reversal for ' || coalesce(v.bill_no, v.client_name)
         END;
$$;
REVOKE EXECUTE ON FUNCTION public.voucher_title(public.ledger_vouchers) FROM anon, authenticated, public;

CREATE OR REPLACE FUNCTION public.voucher_link(v public.ledger_vouchers)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN v.bill_id IS NOT NULL THEN '/bills/' || v.bill_id
              WHEN v.client_id IS NOT NULL THEN '/clients/' || v.client_id || '/ledger' END;
$$;
REVOKE EXECUTE ON FUNCTION public.voucher_link(public.ledger_vouchers) FROM anon, authenticated, public;

-- ── Record ───────────────────────────────────────────────────
-- Behind every "record" function: checks it, keeps it, tells the people
-- who may approve it.
CREATE OR REPLACE FUNCTION public.submit_voucher(
  p_kind text, p_client uuid, p_bill uuid, p_date date, p_amount numeric, p jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v      public.ledger_vouchers%ROWTYPE;
  v_bank jsonb;
BEGIN
  IF NOT (public.can_record_payments() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only accountants, managers and admins can record transactions' USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL THEN
    RAISE EXCEPTION 'Give the date';
  END IF;
  IF coalesce(p_amount, 0) <= 0 THEN
    RAISE EXCEPTION 'The amount must be more than 0';
  END IF;

  -- Our own copy of the account: the app only says which one.
  IF p ->> 'method' = 'Bank transfer' AND p #>> '{bank_account,account_no}' IS NOT NULL THEN
    SELECT x.acc INTO v_bank
      FROM public.company_settings s
      CROSS JOIN LATERAL (
        SELECT jsonb_build_object('account_name', s.bank_account_name, 'account_no', s.bank_account_no, 'bank_name', s.bank_name) AS acc
        UNION ALL
        SELECT jsonb_build_object('account_name', o ->> 'account_name', 'account_no', o ->> 'account_no', 'bank_name', o ->> 'bank_name')
          FROM jsonb_array_elements(s.bank_accounts) o) x
     WHERE x.acc ->> 'account_no' = p #>> '{bank_account,account_no}'
     LIMIT 1;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'That bank account is no longer in the company settings. Pick another.';
    END IF;
  END IF;

  v.id := gen_random_uuid();
  v.kind := p_kind;
  v.client_id := p_client;
  v.bill_id := p_bill;
  v.entry_date := p_date;
  v.amount := round(p_amount, 2);
  v.payload := jsonb_strip_nulls(p || jsonb_build_object(
    'reference', nullif(trim(p ->> 'reference'), ''),
    'note', nullif(trim(p ->> 'note'), ''),
    'bank_account', v_bank,
    -- Whose number the approver sees.
    'source_no', (SELECT receipt_no FROM public.client_ledger WHERE id = nullif(p ->> 'source_id', '')::uuid)));
  v.status := 'pending';
  v.created_at := now();
  v.created_by := auth.uid();
  v.created_role := public.my_role();
  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v.created_by_name
    FROM public.profiles WHERE id = auth.uid();
  IF p_bill IS NOT NULL THEN
    SELECT bill_no, client_name INTO v.bill_no, v.client_name FROM public.bills WHERE id = p_bill;
  ELSE
    SELECT name INTO v.client_name FROM public.hospital_clients WHERE id = p_client;
  END IF;

  PERFORM public.post_voucher(v, false, NULL);
  INSERT INTO public.ledger_vouchers SELECT v.*;

  PERFORM public.notify_roles(
    CASE v.created_role
      WHEN 'accountant' THEN ARRAY['manager', 'admin', 'super_admin', 'superadmin']
      WHEN 'manager'    THEN ARRAY['accountant', 'admin', 'super_admin', 'superadmin']
      ELSE ARRAY['accountant', 'manager', 'admin', 'super_admin', 'superadmin'] END,
    'Approve: ' || public.voucher_title(v),
    coalesce(v.created_by_name, 'Someone') || ' recorded Tk ' || v.amount || '. It counts once you approve it.',
    public.voucher_link(v));
  RETURN v.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.submit_voucher(text, uuid, uuid, date, numeric, jsonb) FROM anon, authenticated, public;

-- An opening due, an advance, a payment of the old due, or a refund.
CREATE OR REPLACE FUNCTION public.add_client_ledger(p_client uuid, p jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_kind  text := p ->> 'kind';
  v_amt   numeric := round(coalesce(nullif(p ->> 'amount', '')::numeric, 0), 2);
  v_link  text := nullif(p ->> 'link_kind', '');
  v_no    text := nullif(trim(p ->> 'link_no'), '');
  v_ch    uuid := nullif(p ->> 'challan_id', '')::uuid;
  v_value numeric;
  v_prior jsonb;
  v_paid  numeric := 0;
  v_items jsonb;
  v_pay   jsonb := jsonb_build_object('reference', p -> 'reference', 'note', p -> 'note');
BEGIN
  -- Before any lookup, so others learn nothing from the messages.
  IF NOT (public.can_record_payments() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only accountants, managers and admins can change the client ledger' USING ERRCODE = '42501';
  END IF;
  IF v_kind IS NULL OR v_kind NOT IN ('opening_due', 'due_payment', 'advance', 'refund') THEN
    RAISE EXCEPTION 'Unknown ledger entry';
  END IF;

  IF v_kind IN ('opening_due', 'advance') AND jsonb_typeof(p -> 'items') = 'array' THEN
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p -> 'items') i
                WHERE coalesce(trim(i ->> 'name'), '') = '' OR coalesce((i ->> 'qty')::int, 0) <= 0) THEN
      RAISE EXCEPTION 'Every product needs a name and a quantity';
    END IF;
    SELECT jsonb_agg(jsonb_build_object('name', trim(i ->> 'name'), 'qty', (i ->> 'qty')::int) ORDER BY n)
      INTO v_items FROM jsonb_array_elements(p -> 'items') WITH ORDINALITY AS t(i, n);
  END IF;

  IF v_kind = 'opening_due' THEN
    v_value := round(nullif(p ->> 'contract_value', '')::numeric, 2);
    IF v_value IS NOT NULL THEN
      IF jsonb_typeof(p -> 'prior_payments') = 'array' THEN
        IF EXISTS (SELECT 1 FROM jsonb_array_elements(p -> 'prior_payments') i
                    WHERE coalesce((i ->> 'amount')::numeric, 0) <= 0 OR (i ->> 'date')::date IS NULL) THEN
          RAISE EXCEPTION 'Every earlier payment needs a date and an amount';
        END IF;
        SELECT jsonb_agg(jsonb_build_object('date', (i ->> 'date')::date, 'amount', round((i ->> 'amount')::numeric, 2),
                 'method', i ->> 'method', 'reference', nullif(trim(i ->> 'reference'), '')) ORDER BY (i ->> 'date')::date, n),
               coalesce(sum(round((i ->> 'amount')::numeric, 2)), 0)
          INTO v_prior, v_paid FROM jsonb_array_elements(p -> 'prior_payments') WITH ORDINALITY AS t(i, n);
      END IF;
      v_amt := v_value - v_paid;
      IF v_amt <= 0 THEN
        RAISE EXCEPTION 'Nothing is left to pay: Tk % was paid of Tk %', v_paid, v_value;
      END IF;
    END IF;
    v_pay := v_pay || jsonb_build_object('contract_value', v_value, 'prior_payments', v_prior, 'items', v_items);
  ELSE
    v_pay := v_pay || jsonb_build_object('method', coalesce(nullif(p ->> 'method', ''), 'Other'),
                                         'bank_account', p -> 'bank_account');
  END IF;

  IF v_kind = 'refund' THEN
    v_pay := v_pay || jsonb_build_object('source_id', p ->> 'source_id');
  ELSIF v_kind = 'advance' THEN
    IF v_link IS NULL THEN
      v_pay := v_pay || jsonb_build_object('items', v_items);
    ELSIF v_link = 'challan' THEN
      SELECT challan_no INTO v_no FROM public.delivery_challans
       WHERE id = v_ch AND client_id = p_client AND status <> 'void';
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Pick one of this client''s challans';
      END IF;
      v_pay := v_pay || jsonb_build_object('link_kind', v_link, 'link_no', v_no, 'challan_id', v_ch);
    ELSIF v_link IN ('job_order', 'quotation') THEN
      IF v_no IS NULL THEN
        RAISE EXCEPTION 'Give the % number', replace(v_link, '_', ' ');
      END IF;
      v_pay := v_pay || jsonb_build_object('link_kind', v_link, 'link_no', v_no);
    ELSE
      RAISE EXCEPTION 'Unknown advance link';
    END IF;
  END IF;

  RETURN public.submit_voucher(v_kind, p_client, NULL, nullif(p ->> 'entry_date', '')::date, v_amt, v_pay);
END;
$$;

CREATE OR REPLACE FUNCTION public.add_bill_payment(p_bill uuid, p jsonb)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.submit_voucher('bill_payment', (SELECT client_id FROM public.bills WHERE id = p_bill), p_bill,
    nullif(p ->> 'paid_on', '')::date, round(nullif(p ->> 'amount', '')::numeric, 2),
    jsonb_build_object('method', coalesce(nullif(p ->> 'method', ''), 'Other'), 'reference', p -> 'reference',
                       'note', p -> 'note', 'bank_account', p -> 'bank_account'));
$$;

-- On a bill, or (p_bill null) on the client's old due.
CREATE OR REPLACE FUNCTION public.use_advance(p_advance uuid, p_bill uuid, p_amount numeric)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.submit_voucher('use_advance', (SELECT client_id FROM public.client_ledger WHERE id = p_advance), p_bill,
    (now() AT TIME ZONE 'Asia/Dhaka')::date, round(p_amount, 2), jsonb_build_object('source_id', p_advance));
END;
$$;

-- Asks to reverse a ledger entry or a bill payment (give one of them).
CREATE OR REPLACE FUNCTION public.reverse_entry(p_ledger uuid, p_payment uuid, p_reason text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l        public.client_ledger%ROWTYPE;
  b        public.bill_payments%ROWTYPE;
  v_client uuid;
  v_key    jsonb := jsonb_strip_nulls(jsonb_build_object('ledger_id', p_ledger, 'payment_id', p_payment));
BEGIN
  IF NOT (public.can_record_payments() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only accountants, managers and admins can reverse an entry' USING ERRCODE = '42501';
  END IF;
  IF coalesce(trim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'Give the reason for the reversal';
  END IF;
  IF p_payment IS NOT NULL THEN
    SELECT * INTO b FROM public.bill_payments WHERE id = p_payment FOR UPDATE;
    SELECT client_id INTO v_client FROM public.bills WHERE id = b.bill_id;
  ELSE
    SELECT * INTO l FROM public.client_ledger WHERE id = p_ledger FOR UPDATE;
    v_client := l.client_id;
  END IF;
  IF coalesce(b.id, l.id) IS NULL THEN
    RAISE EXCEPTION 'This entry is already reversed';
  END IF;
  IF EXISTS (SELECT 1 FROM public.ledger_vouchers
              WHERE status = 'pending' AND kind = 'reversal' AND payload @> v_key) THEN
    RAISE EXCEPTION 'A reversal of this entry already waits for approval';
  END IF;
  RETURN public.submit_voucher('reversal', v_client, b.bill_id,
    (now() AT TIME ZONE 'Asia/Dhaka')::date, coalesce(b.amount, l.amount),
    v_key || jsonb_build_object('reason', trim(p_reason),
      'original', CASE WHEN p_payment IS NOT NULL THEN to_jsonb(b) ELSE to_jsonb(l) END));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.reverse_entry(uuid, uuid, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.reverse_entry(uuid, uuid, text) TO authenticated;

-- Nothing is removed any more. Kept so an older app gets a clear answer.
CREATE OR REPLACE FUNCTION public.delete_client_ledger(p_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'Entries can''t be removed any more. Update the app to reverse one instead.';
END;
$$;
CREATE OR REPLACE FUNCTION public.delete_bill_payment(p_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'Payments can''t be removed any more. Update the app to reverse one instead.';
END;
$$;

-- ── Approve, reject, withdraw ────────────────────────────────
CREATE OR REPLACE FUNCTION public.review_voucher(p_id uuid, approve boolean, reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v      public.ledger_vouchers%ROWTYPE;
  v_role text := public.my_role();
  v_name text;
BEGIN
  IF NOT (public.can_record_payments() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only accountants, managers and admins can approve transactions' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v FROM public.ledger_vouchers WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This transaction no longer exists';
  END IF;
  IF v.status <> 'pending' THEN
    RAISE EXCEPTION 'This transaction was already %', v.status;
  END IF;
  IF v.created_by = auth.uid() THEN
    RAISE EXCEPTION 'Someone else must approve what you recorded' USING ERRCODE = '42501';
  END IF;
  IF v_role = v.created_role AND v_role IN ('accountant', 'manager') THEN
    RAISE EXCEPTION 'What % records is approved by % or an admin',
      CASE v_role WHEN 'accountant' THEN 'an accountant' ELSE 'a manager' END,
      CASE v_role WHEN 'accountant' THEN 'a manager' ELSE 'an accountant' END USING ERRCODE = '42501';
  END IF;
  IF NOT coalesce(approve, false) AND coalesce(trim(reason), '') = '' THEN
    RAISE EXCEPTION 'Give the reason for rejecting it';
  END IF;

  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();
  IF approve THEN
    PERFORM public.post_voucher(v, true, v_name);
  END IF;
  UPDATE public.ledger_vouchers
     SET status = CASE WHEN approve THEN 'approved' ELSE 'rejected' END,
         reviewed_at = now(), reviewed_by = auth.uid(), reviewed_by_name = v_name,
         review_reason = nullif(trim(reason), '')
   WHERE id = p_id;

  IF v.created_by IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, link)
    VALUES (v.created_by,
      CASE WHEN approve THEN 'Approved: ' ELSE 'Rejected: ' END || public.voucher_title(v),
      'Tk ' || v.amount || ', by ' || coalesce(v_name, 'someone')
        || CASE WHEN approve THEN '' ELSE '. Reason: ' || trim(reason) END,
      public.voucher_link(v));
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.review_voucher(uuid, boolean, text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.review_voucher(uuid, boolean, text) TO authenticated;

-- Whoever recorded it may take it back while it waits.
CREATE OR REPLACE FUNCTION public.withdraw_voucher(p_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.ledger_vouchers SET status = 'withdrawn', reviewed_at = now()
   WHERE id = p_id AND status = 'pending' AND created_by = auth.uid()
     AND public.can_record_payments() AND public.session_is_active();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Only what you recorded yourself, and is still waiting, can be withdrawn';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.withdraw_voucher(uuid) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.withdraw_voucher(uuid) TO authenticated;
