-- 037: an earlier payment of an old contract keeps the bank account it came into.

-- Our own copy of the account with this number: the app only says which one.
CREATE OR REPLACE FUNCTION public.company_bank_account(p_no text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v jsonb;
BEGIN
  IF p_no IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT x.acc INTO v
    FROM public.company_settings s
    CROSS JOIN LATERAL (
      SELECT jsonb_build_object('account_name', s.bank_account_name, 'account_no', s.bank_account_no, 'bank_name', s.bank_name) AS acc
      UNION ALL
      SELECT jsonb_build_object('account_name', o ->> 'account_name', 'account_no', o ->> 'account_no', 'bank_name', o ->> 'bank_name')
        FROM jsonb_array_elements(s.bank_accounts) o) x
   WHERE x.acc ->> 'account_no' = p_no
   LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'That bank account is no longer in the company settings. Pick another.';
  END IF;
  RETURN v;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.company_bank_account(text) FROM anon, authenticated, public;

-- As in 036, but prior_payments also keep bank_account.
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
                 'method', i ->> 'method', 'reference', nullif(trim(i ->> 'reference'), ''),
                 'bank_account', CASE WHEN i ->> 'method' = 'Bank transfer' THEN public.company_bank_account(i #>> '{bank_account,account_no}') END) ORDER BY (i ->> 'date')::date, n),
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
