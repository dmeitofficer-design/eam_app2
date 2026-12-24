-- supabase test db --linked     (runs in a transaction, rolled back)
BEGIN;
SET LOCAL ROLE postgres;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET search_path = public, extensions;

-- RESTART is undone by the rollback, along with every nextval after it.
ALTER SEQUENCE public.money_receipt_no_seq RESTART WITH 900000001;
ALTER SEQUENCE public.bill_no_seq RESTART WITH 900000001;

SELECT plan(30);

-- An accountant, a store keeper and a manager, all signed in.
INSERT INTO auth.users (id, email, raw_app_meta_data) VALUES
  ('c0330000-0000-0000-0000-0000000000a1', 'acc033@test.local', '{"role":"accountant"}'),
  ('c0330000-0000-0000-0000-0000000000a2', 'store033@test.local', '{"role":"store_keeper"}'),
  ('c0330000-0000-0000-0000-0000000000a3', 'mgr033@test.local', '{"role":"manager"}');
INSERT INTO auth.sessions (id, user_id) VALUES
  ('c0330000-0000-0000-0000-0000000000b1', 'c0330000-0000-0000-0000-0000000000a1'),
  ('c0330000-0000-0000-0000-0000000000b2', 'c0330000-0000-0000-0000-0000000000a2'),
  ('c0330000-0000-0000-0000-0000000000b3', 'c0330000-0000-0000-0000-0000000000a3');

INSERT INTO public.hospital_clients
  (id, name, address, division, contact_person_name, contact_person_designation, contact_person_phone, district, genre)
VALUES
  ('c0330000-0000-0000-0000-000000000001', 'Ledger Test', 'A', 'Dhaka', 'X', 'Y', '0', 'Dhaka', 'General'),
  ('c0330000-0000-0000-0000-000000000002', 'Other Client', 'A', 'Dhaka', 'X', 'Y', '0', 'Dhaka', 'General');
INSERT INTO public.bills (id, bill_date, client_id, client_name, client_address, net_amount, approval_status, ever_approved)
VALUES
  ('c0330000-0000-0000-0000-000000000011', '2026-12-01', 'c0330000-0000-0000-0000-000000000001', 'Ledger Test', 'A', 1000, 'approved', true),
  ('c0330000-0000-0000-0000-000000000012', '2026-12-01', 'c0330000-0000-0000-0000-000000000002', 'Other Client', 'A', 1000, 'approved', true),
  ('c0330000-0000-0000-0000-000000000013', '2026-12-01', 'c0330000-0000-0000-0000-000000000001', 'Ledger Test', 'A', 1000, 'pending', false);

CREATE FUNCTION pg_temp.sign_in(n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', format(
    '{"sub":"c0330000-0000-0000-0000-0000000000a%s","session_id":"c0330000-0000-0000-0000-0000000000b%s","role":"authenticated"}', n, n), true);
$$;
-- The manager approves what the accountant recorded last (migration 036).
CREATE FUNCTION pg_temp.approve() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_temp.sign_in(3);
  PERFORM public.review_voucher((SELECT id FROM public.ledger_vouchers WHERE status = 'pending' AND client_id::text LIKE 'c0330000%'), true);
  PERFORM pg_temp.sign_in(1);
END;
$$;
CREATE FUNCTION pg_temp.add(k text, amt numeric, extra jsonb DEFAULT '{}') RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM public.add_client_ledger('c0330000-0000-0000-0000-000000000001',
    jsonb_build_object('kind', k, 'amount', amt, 'entry_date', '2026-12-02', 'method', 'Cash') || extra);
  PERFORM pg_temp.approve();
END;
$$;
CREATE FUNCTION pg_temp.use(b uuid, amt numeric) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM public.use_advance(pg_temp.advance(), b, amt);
  PERFORM pg_temp.approve();
END;
$$;
CREATE FUNCTION pg_temp.reverse(l uuid, pay uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM public.reverse_entry(l, pay, 'Wrong');
  PERFORM pg_temp.approve();
END;
$$;
CREATE FUNCTION pg_temp.advance() RETURNS uuid LANGUAGE sql AS $$
  SELECT id FROM public.client_ledger WHERE client_id = 'c0330000-0000-0000-0000-000000000001' AND kind = 'advance';
$$;

SELECT pg_temp.sign_in(2);
SELECT throws_ok($$SELECT pg_temp.add('advance', 5)$$, '42501', NULL, 'a store keeper can''t write');

SELECT pg_temp.sign_in(1);

-- Opening due and its payments.
SELECT throws_ok($$SELECT pg_temp.add('due_payment', 1)$$, 'P0001', NULL, 'no old due, nothing to pay');
SELECT lives_ok($$SELECT pg_temp.add('opening_due', 500)$$, 'opening due');
SELECT throws_ok($$SELECT pg_temp.add('due_payment', 501)$$, 'P0001', NULL, 'not more than the old due');
SELECT lives_ok($$SELECT pg_temp.add('due_payment', 200)$$, 'part of the old due paid');
SELECT throws_ok(
  $$SELECT pg_temp.reverse((SELECT id FROM public.client_ledger WHERE kind = 'opening_due'
      AND client_id = 'c0330000-0000-0000-0000-000000000001'), NULL)$$,
  'P0001', NULL, 'a paid opening due stays');

-- An advance.
SELECT throws_ok($$SELECT pg_temp.add('advance', 0)$$, 'P0001', NULL, 'an amount is needed');
SELECT throws_ok($$SELECT pg_temp.add('advance', 5, '{"method":"Advance"}')$$, 'P0001', NULL, 'an advance is real money');
SELECT throws_ok($$SELECT pg_temp.add('advance', 5, '{"link_kind":"job_order"}')$$, 'P0001', NULL, 'a job order needs a number');
SELECT throws_ok($$SELECT pg_temp.add('advance', 5, '{"link_kind":"challan"}')$$, 'P0001', NULL, 'a challan must be picked');
SELECT lives_ok($$SELECT pg_temp.add('advance', 1500, '{"link_kind":"job_order","link_no":"JO-7"}')$$, 'advance for a job order');
SELECT matches((SELECT receipt_no FROM public.client_ledger WHERE id = pg_temp.advance()), '^MR[0-9]{4,}$', 'it gets a receipt number');

-- Used on a bill.
SELECT throws_ok($$SELECT pg_temp.use('c0330000-0000-0000-0000-000000000012', 1)$$,
  'P0001', NULL, 'not on another client''s bill');
SELECT throws_ok($$SELECT pg_temp.use('c0330000-0000-0000-0000-000000000013', 1)$$,
  'P0001', NULL, 'not on a pending bill');
SELECT throws_ok($$SELECT pg_temp.use('c0330000-0000-0000-0000-000000000011', 1000.01)$$,
  'P0001', NULL, 'not more than the bill');
SELECT lives_ok($$SELECT pg_temp.use('c0330000-0000-0000-0000-000000000011', 900)$$, 'used on the bill');
SELECT is(public.advance_left(pg_temp.advance()), 600.00, 'the advance went down by the same amount');
SELECT throws_ok(
  $$SELECT public.add_bill_payment('c0330000-0000-0000-0000-000000000011',
      '{"amount":101,"paid_on":"2026-12-03","method":"Cash"}')$$,
  'P0001', NULL, 'the bill counts it as paid');
SELECT throws_ok(
  $$SELECT public.add_bill_payment('c0330000-0000-0000-0000-000000000011',
      '{"amount":1,"paid_on":"2026-12-03","method":"Advance"}')$$,
  'P0001', NULL, 'no Advance payment without an advance');
SELECT throws_ok(
  $$UPDATE public.bills SET client_id = NULL WHERE id = 'c0330000-0000-0000-0000-000000000011'$$,
  'P0001', NULL, 'the bill stays with its client');
SELECT throws_ok(
  $$UPDATE public.bills SET status = 'void' WHERE id = 'c0330000-0000-0000-0000-000000000011'$$,
  'P0001', NULL, 'the bill can''t be voided');

-- Used on the old due, refunded.
SELECT throws_ok($$SELECT pg_temp.use(NULL, 301)$$, 'P0001', NULL, 'not more than the old due');
SELECT lives_ok($$SELECT pg_temp.use(NULL, 300)$$, 'used on the old due');
SELECT throws_ok(
  $$SELECT pg_temp.add('refund', 301, jsonb_build_object('source_id', pg_temp.advance()))$$,
  'P0001', NULL, 'not more than is unused');
SELECT lives_ok($$SELECT pg_temp.add('refund', 300, jsonb_build_object('source_id', pg_temp.advance()))$$, 'the rest refunded');
SELECT is(public.advance_left(pg_temp.advance()), 0.00, 'nothing left');
SELECT throws_ok($$SELECT pg_temp.reverse(pg_temp.advance(), NULL)$$, 'P0001', NULL, 'a used advance stays');

-- Reversing the bill payment gives it back.
SELECT pg_temp.reverse(NULL, id) FROM public.bill_payments WHERE advance_id = pg_temp.advance();
SELECT is(public.advance_left(pg_temp.advance()), 900.00, 'the advance gets it back');
SELECT lives_ok(
  $$UPDATE public.bills SET status = 'void' WHERE id = 'c0330000-0000-0000-0000-000000000011'$$,
  'then the bill can be voided');

SELECT throws_ok(
  $$DELETE FROM public.hospital_clients WHERE id = 'c0330000-0000-0000-0000-000000000001'$$,
  'P0001', NULL, 'a client with a ledger can''t be deleted');

SELECT * FROM finish();
ROLLBACK;
