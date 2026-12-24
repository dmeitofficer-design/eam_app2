-- supabase test db --linked     (runs in a transaction, rolled back)
BEGIN;
SET LOCAL ROLE postgres;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET search_path = public, extensions;

SELECT plan(5);

INSERT INTO auth.users (id, email, raw_app_meta_data) VALUES ('c0370000-0000-0000-0000-0000000000a1', 'u037@test.local', '{"role":"accountant"}');
INSERT INTO auth.sessions (id, user_id) VALUES ('c0370000-0000-0000-0000-0000000000b1', 'c0370000-0000-0000-0000-0000000000a1');
INSERT INTO public.hospital_clients
  (id, name, address, division, contact_person_name, contact_person_designation, contact_person_phone, district, genre)
VALUES ('c0370000-0000-0000-0000-000000000001', 'Bank Test', 'A', 'Dhaka', 'X', 'Y', '0', 'Dhaka', 'General');
UPDATE public.company_settings SET bank_accounts =
  '[{"account_name":"DME 037","account_no":"037-TEST","bank_name":"Test Bank","branch":"B","routing":"R"}]';
SELECT set_config('request.jwt.claims',
  '{"sub":"c0370000-0000-0000-0000-0000000000a1","session_id":"c0370000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);

CREATE FUNCTION pg_temp.add(prior jsonb) RETURNS uuid LANGUAGE sql AS $$
  SELECT public.add_client_ledger('c0370000-0000-0000-0000-000000000001',
    jsonb_build_object('kind', 'opening_due', 'entry_date', '2026-12-02', 'contract_value', 100, 'prior_payments', prior));
$$;

SELECT throws_ok($$SELECT pg_temp.add('[{"date":"2025-01-01","amount":10,"method":"Bank transfer","bank_account":{"account_no":"nope"}}]')$$,
  'P0001', NULL, 'only a company account');
SELECT lives_ok($$SELECT pg_temp.add('[
  {"date":"2025-01-01","amount":10,"method":"Bank transfer","bank_account":{"account_no":"037-TEST","account_name":"Faked"}},
  {"date":"2025-01-02","amount":20,"method":"Cash","bank_account":{"account_no":"037-TEST"}},
  {"date":"2025-01-03","amount":30,"method":"Bank transfer"}]')$$, 'recorded');
CREATE TEMP TABLE got AS SELECT amount, payload -> 'prior_payments' AS p FROM public.ledger_vouchers WHERE client_id = 'c0370000-0000-0000-0000-000000000001';
SELECT is((SELECT p #>> '{0,bank_account,account_name}' FROM got), 'DME 037', 'the account is copied from the settings');
SELECT ok((SELECT p #> '{1,bank_account}' IS NULL AND p #> '{2,bank_account}' IS NULL FROM got), 'none for cash, or when not given');
SELECT is((SELECT amount FROM got), 40.00, 'what is left is unchanged');

SELECT * FROM finish();
ROLLBACK;
