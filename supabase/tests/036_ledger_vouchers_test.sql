-- supabase test db --linked     (runs in a transaction, rolled back)
BEGIN;
SET LOCAL ROLE postgres;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET search_path = public, extensions;
ALTER SEQUENCE public.money_receipt_no_seq RESTART WITH 900000001;
ALTER SEQUENCE public.bill_no_seq RESTART WITH 900000001;

SELECT plan(36);

-- 1, 2: accountants. 3, 4: managers. 5: admin. 6: store keeper.
INSERT INTO auth.users (id, email, raw_app_meta_data)
SELECT ('c0360000-0000-0000-0000-0000000000a' || n)::uuid, 'u' || n || '036@test.local', jsonb_build_object('role', r)
  FROM unnest(ARRAY['accountant', 'accountant', 'manager', 'manager', 'admin', 'store_keeper']) WITH ORDINALITY AS t(r, n);
INSERT INTO auth.sessions (id, user_id)
SELECT ('c0360000-0000-0000-0000-0000000000b' || n)::uuid, ('c0360000-0000-0000-0000-0000000000a' || n)::uuid FROM generate_series(1, 6) n;
INSERT INTO public.hospital_clients
  (id, name, address, division, contact_person_name, contact_person_designation, contact_person_phone, district, genre)
VALUES ('c0360000-0000-0000-0000-000000000001', 'Voucher Test', 'A', 'Dhaka', 'X', 'Y', '0', 'Dhaka', 'General');
INSERT INTO public.bills (id, bill_date, client_id, client_name, client_address, net_amount, approval_status, ever_approved)
VALUES ('c0360000-0000-0000-0000-000000000011', '2026-12-01', 'c0360000-0000-0000-0000-000000000001', 'Voucher Test', 'A', 1000, 'approved', true);
UPDATE public.company_settings SET bank_accounts =
  '[{"account_name":"DME 036","account_no":"036-TEST","bank_name":"Test Bank","branch":"B","routing":"R"}]';

CREATE FUNCTION pg_temp.sign_in(n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format(
    '{"sub":"c0360000-0000-0000-0000-0000000000a%s","session_id":"c0360000-0000-0000-0000-0000000000b%s","role":"authenticated"}', n, n), true);
$$;
CREATE FUNCTION pg_temp.add(p jsonb) RETURNS uuid LANGUAGE sql AS $$
  SELECT public.add_client_ledger('c0360000-0000-0000-0000-000000000001', '{"entry_date":"2026-12-02","method":"Cash"}'::jsonb || p);
$$;
CREATE FUNCTION pg_temp.pay(p jsonb) RETURNS uuid LANGUAGE sql AS $$
  SELECT public.add_bill_payment('c0360000-0000-0000-0000-000000000011', '{"paid_on":"2026-12-02","method":"Cash"}'::jsonb || p);
$$;
CREATE FUNCTION pg_temp.waiting() RETURNS uuid LANGUAGE sql AS $$
  SELECT id FROM public.ledger_vouchers WHERE status = 'pending' AND client_id = 'c0360000-0000-0000-0000-000000000001';
$$;
CREATE FUNCTION pg_temp.entry(k text) RETURNS public.client_ledger LANGUAGE sql AS $$
  SELECT * FROM public.client_ledger WHERE client_id = 'c0360000-0000-0000-0000-000000000001' AND kind = k;
$$;

-- ── An old contract of 35,000 with 20,000 paid ───────────────
SELECT pg_temp.sign_in(1);
SELECT throws_ok($$SELECT pg_temp.add('{"kind":"opening_due","contract_value":100,"prior_payments":[{"date":"2025-01-01","amount":100}]}')$$,
  'P0001', NULL, 'a fully paid contract is no opening due');
SELECT throws_ok($$SELECT pg_temp.add('{"kind":"opening_due","contract_value":100,"prior_payments":[{"amount":10}]}')$$,
  'P0001', NULL, 'an earlier payment needs its date');
SELECT throws_ok($$SELECT pg_temp.add('{"kind":"opening_due","contract_value":100,"items":[{"name":" ","qty":1}]}')$$,
  'P0001', NULL, 'a product needs a name');
SELECT lives_ok($$SELECT pg_temp.add('{"kind":"opening_due","contract_value":35000,"amount":1,"reference":"C-12",
  "items":[{"name":"Samsung HS40","qty":1}],
  "prior_payments":[{"date":"2025-03-01","amount":5000,"method":"Cash"},{"date":"2025-02-01","amount":15000,"method":"Cheque"}]}')$$,
  'an accountant records it');
SELECT is((SELECT amount FROM public.ledger_vouchers WHERE id = pg_temp.waiting()), 15000.00, 'what is left is worked out here');
SELECT is((SELECT count(*)::int FROM public.client_ledger WHERE client_id = 'c0360000-0000-0000-0000-000000000001'), 0, 'nothing counts yet');
SELECT is((SELECT array_agg(p.role::text ORDER BY p.role::text) FROM public.notifications n JOIN public.profiles p ON p.id = n.user_id
            WHERE n.link = '/clients/c0360000-0000-0000-0000-000000000001/ledger' AND p.email LIKE '%036@test.local'),
  ARRAY['admin', 'manager', 'manager'], 'managers and admins are asked, accountants are not');

SELECT throws_ok($$SELECT public.review_voucher(pg_temp.waiting(), true)$$, '42501', NULL, 'not by the person who recorded it');
SELECT pg_temp.sign_in(2);
SELECT throws_ok($$SELECT public.review_voucher(pg_temp.waiting(), true)$$, '42501', NULL, 'nor by another accountant');
SELECT pg_temp.sign_in(6);
SELECT throws_ok($$SELECT public.review_voucher(pg_temp.waiting(), true)$$, '42501', NULL, 'nor by a store keeper');
SELECT pg_temp.sign_in(3);
SELECT throws_ok($$SELECT public.withdraw_voucher(pg_temp.waiting())$$, 'P0001', NULL, 'only its recorder withdraws it');
SELECT lives_ok($$SELECT public.review_voucher(pg_temp.waiting(), true)$$, 'a manager approves');
SELECT results_eq($$SELECT (e).amount, (e).contract_value, (e).prior_payments #>> '{0,date}', (e).created_by_name, (e).approved_by_name
    FROM (SELECT pg_temp.entry('opening_due') AS e) x$$,
  $$VALUES (15000.00, 35000.00, '2025-02-01', 'u1036@test.local', 'u3036@test.local')$$, 'the whole contract and both people are kept');
SELECT throws_ok($$SELECT public.review_voucher((SELECT id FROM public.ledger_vouchers WHERE client_id = 'c0360000-0000-0000-0000-000000000001'), true)$$,
  'P0001', NULL, 'it can''t be approved twice');
SELECT is((SELECT old_due FROM public.client_balances() WHERE client_id = 'c0360000-0000-0000-0000-000000000001'), 15000.00, 'the balance is what is left');

-- ── A manager's advance, by bank ─────────────────────────────
SELECT throws_ok($$SELECT pg_temp.add('{"kind":"advance","amount":500,"method":"Bank transfer","bank_account":{"account_no":"nope"}}')$$,
  'P0001', NULL, 'only our own accounts');
SELECT pg_temp.add('{"kind":"advance","amount":500,"method":"Bank transfer","bank_account":{"account_no":"036-TEST","bank_name":"Fake"},
  "items":[{"name":"X-ray film","qty":3}]}');
SELECT pg_temp.sign_in(4);
SELECT throws_ok($$SELECT public.review_voucher(pg_temp.waiting(), true)$$, '42501', NULL, 'not by another manager');
SELECT pg_temp.sign_in(1);
SELECT throws_ok($$SELECT public.review_voucher(pg_temp.waiting(), false)$$, 'P0001', NULL, 'rejecting needs a reason');
SELECT public.review_voucher(pg_temp.waiting(), true);
SELECT is((pg_temp.entry('advance')).bank_account ->> 'bank_name', 'Test Bank', 'the account is copied from the settings');
SELECT is((pg_temp.entry('advance')).receipt_no, 'MR900000001', 'the receipt is numbered on approval');

-- ── Bill payments ────────────────────────────────────────────
SELECT pg_temp.pay('{"amount":600}');
SELECT is((SELECT count(*)::int FROM public.bill_payments WHERE bill_id = 'c0360000-0000-0000-0000-000000000011'), 0, 'a bill payment waits too');
SELECT pg_temp.sign_in(3);
SELECT public.review_voucher(pg_temp.waiting(), false, 'Wrong date');
SELECT is((SELECT body LIKE '%Wrong date' FROM public.notifications WHERE user_id = 'c0360000-0000-0000-0000-0000000000a1'
            AND title = 'Rejected: Payment on INV900000001'), true, 'the recorder is told why');
SELECT pg_temp.sign_in(1);
SELECT pg_temp.pay('{"amount":600}');
SELECT public.withdraw_voucher(pg_temp.waiting());
SELECT is(pg_temp.waiting(), NULL, 'a withdrawn one no longer waits');
SELECT pg_temp.pay('{"amount":600}');
SELECT pg_temp.pay('{"amount":600}');
SELECT pg_temp.sign_in(5);
SELECT lives_ok($$SELECT public.review_voucher((SELECT id FROM public.ledger_vouchers WHERE status = 'pending' AND bill_no = 'INV900000001' LIMIT 1), true)$$,
  'an admin approves one');
SELECT is((SELECT receipt_no FROM public.bill_payments WHERE bill_id = 'c0360000-0000-0000-0000-000000000011'), 'MR900000002',
  'rejected ones leave no gap');
SELECT throws_ok($$SELECT public.review_voucher(pg_temp.waiting(), true)$$, 'P0001', NULL, 'the same money twice is over the bill');
SELECT public.review_voucher(pg_temp.waiting(), false, 'Double');

-- ── Reversal ─────────────────────────────────────────────────
SELECT pg_temp.sign_in(1);
SELECT throws_ok($$SELECT public.reverse_entry(NULL, (SELECT id FROM public.bill_payments WHERE receipt_no = 'MR900000002'), ' ')$$,
  'P0001', NULL, 'a reversal needs a reason');
SELECT public.reverse_entry(NULL, (SELECT id FROM public.bill_payments WHERE receipt_no = 'MR900000002'), 'Cheque bounced');
SELECT is((SELECT count(*)::int FROM public.bill_payments WHERE receipt_no = 'MR900000002'), 1, 'it stays until approved');
SELECT throws_ok($$SELECT public.reverse_entry(NULL, (SELECT id FROM public.bill_payments WHERE receipt_no = 'MR900000002'), 'Again')$$,
  'P0001', NULL, 'one reversal at a time');
SELECT pg_temp.sign_in(3);
SELECT public.review_voucher(pg_temp.waiting(), true);
SELECT is((SELECT count(*)::int FROM public.bill_payments WHERE receipt_no = 'MR900000002'), 0, 'then it no longer counts');
SELECT is((SELECT payload #>> '{original,receipt_no}' FROM public.ledger_vouchers WHERE kind = 'reversal' AND bill_no = 'INV900000001'), 'MR900000002',
  'and the voucher keeps it');
SELECT throws_ok($$SELECT public.delete_client_ledger((pg_temp.entry('advance')).id)$$, 'P0001', NULL, 'nothing can be removed');

-- ── Straight to the tables ───────────────────────────────────
SELECT pg_temp.sign_in(1);
SET LOCAL ROLE authenticated;
SELECT throws_ok($$UPDATE public.client_ledger SET amount = 1$$, '42501', NULL, 'entries can''t be edited');
SELECT throws_ok($$UPDATE public.ledger_vouchers SET status = 'approved'$$, '42501', NULL, 'nor a voucher approved by hand');
SELECT throws_ok($$SELECT public.submit_voucher('advance', NULL, NULL, '2026-12-01', 1, '{}')$$, '42501', NULL, 'the inner functions are closed');
SELECT throws_ok($$SELECT public.post_voucher(NULL, true, NULL)$$, '42501', NULL, 'the posting one too');

SELECT * FROM finish();
ROLLBACK;
