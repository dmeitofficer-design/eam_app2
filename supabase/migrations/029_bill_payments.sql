-- 029_bill_payments.sql
--
-- Bills phase 3: payments received against approved bills. Accountants,
-- managers and admins record them (no approval); managers and admins are
-- told. A bill is Unpaid / Partly paid / Paid from the sum of its payments.
-- A bill with payments can't be voided, and edits can't change its total
-- or send it back for approval: remove the payments first.

CREATE TABLE IF NOT EXISTS public.bill_payments (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bill_id         uuid NOT NULL REFERENCES public.bills (id) ON DELETE CASCADE,
  paid_on         date NOT NULL,
  amount          numeric(14,2) NOT NULL CHECK (amount > 0),
  method          text NOT NULL CHECK (method IN ('Cash', 'Cheque', 'Bank transfer', 'Mobile banking', 'Other')),
  reference       text,
  note            text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  created_by      uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  created_by_name text
);
CREATE INDEX IF NOT EXISTS bill_payments_bill_idx ON public.bill_payments (bill_id);

ALTER TABLE public.bill_payments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bill_payments FROM anon;
REVOKE INSERT, UPDATE, DELETE ON public.bill_payments FROM authenticated;
GRANT SELECT ON public.bill_payments TO authenticated;

-- Seen by whoever can see the bill.
DROP POLICY IF EXISTS "Portal users read bill payments" ON public.bill_payments;
CREATE POLICY "Portal users read bill payments"
  ON public.bill_payments FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.bills b WHERE b.id = bill_id));

DROP POLICY IF EXISTS "Require active session" ON public.bill_payments;
CREATE POLICY "Require active session" ON public.bill_payments
  AS RESTRICTIVE FOR ALL TO authenticated
  USING ((SELECT public.session_is_active()))
  WITH CHECK ((SELECT public.session_is_active()));

CREATE OR REPLACE FUNCTION public.can_record_payments()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(public.my_role() IN ('accountant', 'manager', 'admin', 'super_admin', 'superadmin'), false);
$$;
GRANT EXECUTE ON FUNCTION public.can_record_payments() TO authenticated;

-- ── A paid bill keeps its total ──────────────────────────────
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
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS guard_paid_bill ON public.bills;
CREATE TRIGGER guard_paid_bill
  BEFORE UPDATE ON public.bills
  FOR EACH ROW EXECUTE FUNCTION public.guard_paid_bill();

-- ── Record ───────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.add_bill_payment(p_bill uuid, p jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  b       public.bills%ROWTYPE;
  v_amt   numeric := round(coalesce(nullif(p ->> 'amount', '')::numeric, 0), 2);
  v_left  numeric;
  v_name  text;
  v_id    uuid;
BEGIN
  IF NOT (public.can_record_payments() AND public.session_is_active()) THEN
    RAISE EXCEPTION 'Only accountants, managers and admins can record payments' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO b FROM public.bills WHERE id = p_bill FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This bill no longer exists';
  END IF;
  IF b.status = 'void' OR b.approval_status <> 'approved' THEN
    RAISE EXCEPTION 'Payments can only be recorded on approved bills';
  END IF;
  IF nullif(p ->> 'paid_on', '') IS NULL THEN
    RAISE EXCEPTION 'Give the payment date';
  END IF;
  IF v_amt <= 0 THEN
    RAISE EXCEPTION 'The amount must be more than 0';
  END IF;
  SELECT b.net_amount - coalesce(sum(amount), 0) INTO v_left
    FROM public.bill_payments WHERE bill_id = p_bill;
  IF v_amt > v_left THEN
    RAISE EXCEPTION 'Only Tk % is left to pay on %', v_left, b.bill_no;
  END IF;

  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();
  INSERT INTO public.bill_payments (bill_id, paid_on, amount, method, reference, note, created_by, created_by_name)
  VALUES (p_bill, (p ->> 'paid_on')::date, v_amt, coalesce(nullif(p ->> 'method', ''), 'Other'),
          nullif(trim(p ->> 'reference'), ''), nullif(trim(p ->> 'note'), ''), auth.uid(), v_name)
  RETURNING id INTO v_id;

  PERFORM public.notify_roles(ARRAY['manager', 'admin', 'super_admin', 'superadmin'],
    'Payment on ' || b.bill_no,
    coalesce(v_name, 'Someone') || ' recorded Tk ' || v_amt || ' from ' || b.client_name
      || CASE WHEN v_amt = v_left THEN ' (paid in full)' ELSE '' END,
    '/bills/' || p_bill);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.add_bill_payment(uuid, jsonb) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.add_bill_payment(uuid, jsonb) TO authenticated;

-- ── Remove (a mistake) ───────────────────────────────────────
-- Managers / admins, or whoever recorded it.
CREATE OR REPLACE FUNCTION public.delete_bill_payment(p_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r      public.bill_payments%ROWTYPE;
  v_no   text;
  v_name text;
BEGIN
  SELECT * INTO r FROM public.bill_payments WHERE id = p_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'This payment no longer exists';
  END IF;
  IF NOT (public.session_is_active() AND (public.can_approve_challans()
          OR (public.can_record_payments() AND auth.uid() = r.created_by))) THEN
    RAISE EXCEPTION 'You can''t remove this payment' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.bill_payments WHERE id = p_id;
  SELECT bill_no INTO v_no FROM public.bills WHERE id = r.bill_id;
  SELECT coalesce(nullif(trim(full_name), ''), email) INTO v_name
    FROM public.profiles WHERE id = auth.uid();
  PERFORM public.notify_roles(ARRAY['manager', 'admin', 'super_admin', 'superadmin'],
    'Payment removed from ' || v_no,
    coalesce(v_name, 'Someone') || ' removed Tk ' || r.amount || ' (' || r.method || ', '
      || to_char(r.paid_on, 'DD.MM.YYYY') || ')',
    '/bills/' || r.bill_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.delete_bill_payment(uuid) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.delete_bill_payment(uuid) TO authenticated;
