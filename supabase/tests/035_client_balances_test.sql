-- supabase test db --linked     (runs in a transaction, rolled back)
BEGIN;
SET LOCAL ROLE postgres;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET search_path = public, extensions;
ALTER SEQUENCE public.bill_no_seq RESTART WITH 900000001;

SELECT plan(6);

INSERT INTO auth.users (id, email, raw_app_meta_data) VALUES
  ('c0350000-0000-0000-0000-0000000000a1', 'acc035@test.local', '{"role":"accountant"}'),
  ('c0350000-0000-0000-0000-0000000000a2', 'viewer035@test.local', '{"role":"user"}');
INSERT INTO auth.sessions (id, user_id) VALUES
  ('c0350000-0000-0000-0000-0000000000b1', 'c0350000-0000-0000-0000-0000000000a1'),
  ('c0350000-0000-0000-0000-0000000000b2', 'c0350000-0000-0000-0000-0000000000a2');
INSERT INTO public.hospital_clients
  (id, name, address, division, contact_person_name, contact_person_designation, contact_person_phone, district, genre)
VALUES
  ('c0350000-0000-0000-0000-000000000001', 'Balance Test', 'A', 'Dhaka', 'X', 'Y', '0', 'Dhaka', 'General'),
  ('c0350000-0000-0000-0000-000000000002', 'Balance None', 'A', 'Dhaka', 'X', 'Y', '0', 'Dhaka', 'General');

-- 1,000 with 100 cash and 300 of the advance; paid in full; void; pending; no client.
INSERT INTO public.bills (id, bill_date, client_id, client_name, client_address, net_amount, approval_status, status) VALUES
  ('c0350000-0000-0000-0000-000000000011', '2026-11-05', 'c0350000-0000-0000-0000-000000000001', 'T', 'A', 1000, 'approved', 'active'),
  ('c0350000-0000-0000-0000-000000000012', '2026-10-01', 'c0350000-0000-0000-0000-000000000001', 'T', 'A', 50, 'approved', 'active'),
  ('c0350000-0000-0000-0000-000000000013', '2026-09-01', 'c0350000-0000-0000-0000-000000000001', 'T', 'A', 7000, 'approved', 'void'),
  ('c0350000-0000-0000-0000-000000000014', '2026-09-01', 'c0350000-0000-0000-0000-000000000001', 'T', 'A', 7000, 'pending', 'active'),
  ('c0350000-0000-0000-0000-000000000015', '2026-12-01', NULL, 'Balance Loose 035', 'A', 70, 'approved', 'active');
-- Opening due 500, 200 paid (150 cash, 50 from the advance). Advance 900, 100 refunded.
INSERT INTO public.client_ledger (id, client_id, kind, entry_date, amount, method, source_id) VALUES
  ('c0350000-0000-0000-0000-000000000021', 'c0350000-0000-0000-0000-000000000001', 'opening_due', '2025-06-01', 500, NULL, NULL),
  ('c0350000-0000-0000-0000-000000000022', 'c0350000-0000-0000-0000-000000000001', 'advance', '2026-11-01', 900, 'Cash', NULL),
  ('c0350000-0000-0000-0000-000000000023', 'c0350000-0000-0000-0000-000000000001', 'due_payment', '2026-11-02', 150, 'Cash', NULL),
  ('c0350000-0000-0000-0000-000000000024', 'c0350000-0000-0000-0000-000000000001', 'due_payment', '2026-11-02', 50, 'Advance', 'c0350000-0000-0000-0000-000000000022'),
  ('c0350000-0000-0000-0000-000000000025', 'c0350000-0000-0000-0000-000000000001', 'refund', '2026-11-03', 100, 'Cash', 'c0350000-0000-0000-0000-000000000022');
INSERT INTO public.bill_payments (bill_id, paid_on, amount, method, advance_id) VALUES
  ('c0350000-0000-0000-0000-000000000011', '2026-11-06', 100, 'Cash', NULL),
  ('c0350000-0000-0000-0000-000000000011', '2026-11-06', 300, 'Advance', 'c0350000-0000-0000-0000-000000000022'),
  ('c0350000-0000-0000-0000-000000000012', '2026-10-02', 50, 'Cash', NULL);

SELECT set_config('request.jwt.claims',
  '{"sub":"c0350000-0000-0000-0000-0000000000a1","session_id":"c0350000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
SELECT results_eq(
  $$SELECT old_due, bills_due, unpaid_bills, advance, oldest_due FROM public.client_balances()
     WHERE client_id = 'c0350000-0000-0000-0000-000000000001'$$,
  $$VALUES (300.00, 600.00, 1, 450.00, '2025-06-01'::date)$$, 'every part is counted once');
SELECT results_eq(
  $$SELECT old_due, bills_due, unpaid_bills, advance, oldest_due FROM public.client_balances()
     WHERE client_id = 'c0350000-0000-0000-0000-000000000002'$$,
  $$VALUES (0::numeric, 0::numeric, 0, 0::numeric, NULL::date)$$, 'a client with nothing is listed too');
SELECT results_eq(
  $$SELECT client_id, bills_due FROM public.client_balances() WHERE name = 'Balance Loose 035'$$,
  $$VALUES (NULL::uuid, 70.00)$$, 'bills without a client are not lost');
SELECT is(
  (SELECT sum(bills_due) FROM public.client_balances()),
  (SELECT sum(b.net_amount - coalesce((SELECT sum(amount) FROM public.bill_payments WHERE bill_id = b.id), 0))
     FROM public.bills b WHERE b.status <> 'void' AND b.approval_status = 'approved'),
  'the lines add up to everything owed on bills');

UPDATE public.client_ledger SET amount = 450 WHERE id = 'c0350000-0000-0000-0000-000000000023';
SELECT is(
  (SELECT oldest_due FROM public.client_balances() WHERE client_id = 'c0350000-0000-0000-0000-000000000001'),
  '2026-11-05'::date, 'a paid old due no longer sets the age');

SELECT set_config('request.jwt.claims',
  '{"sub":"c0350000-0000-0000-0000-0000000000a2","session_id":"c0350000-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
SELECT is((SELECT count(*)::int FROM public.client_balances()), 0, 'a viewer sees nothing');

SELECT * FROM finish();
ROLLBACK;
