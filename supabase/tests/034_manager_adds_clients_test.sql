-- supabase test db --linked     (runs in a transaction, rolled back)
BEGIN;
SET LOCAL ROLE postgres;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET search_path = public, extensions;

SELECT plan(7);

INSERT INTO auth.users (id, email, raw_app_meta_data) VALUES
  ('c0340000-0000-0000-0000-0000000000a1', 'manager034@test.local', '{"role":"manager"}'),
  ('c0340000-0000-0000-0000-0000000000a2', 'store034@test.local', '{"role":"store_keeper"}');
INSERT INTO auth.sessions (id, user_id) VALUES
  ('c0340000-0000-0000-0000-0000000000b1', 'c0340000-0000-0000-0000-0000000000a1'),
  ('c0340000-0000-0000-0000-0000000000b2', 'c0340000-0000-0000-0000-0000000000a2');

CREATE FUNCTION pg_temp.add_client(p_id uuid) RETURNS void LANGUAGE sql AS $$
  INSERT INTO public.hospital_clients
    (id, name, address, division, contact_person_name, contact_person_designation, contact_person_phone, district, genre)
  VALUES (p_id, 'Manager Test', 'A', 'Dhaka', 'X', 'Y', '0', 'Dhaka', 'General');
$$;
GRANT USAGE ON SCHEMA extensions TO authenticated;

SELECT set_config('request.jwt.claims',
  '{"sub":"c0340000-0000-0000-0000-0000000000a2","session_id":"c0340000-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.add_client('c0340000-0000-0000-0000-000000000002')$$, '42501', NULL, 'a store keeper can''t add clients');

SELECT set_config('request.jwt.claims',
  '{"sub":"c0340000-0000-0000-0000-0000000000a1","session_id":"c0340000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
SELECT lives_ok($$SELECT pg_temp.add_client('c0340000-0000-0000-0000-000000000001')$$, 'a manager can');
SELECT is((SELECT approval_status::text FROM public.hospital_clients WHERE id = 'c0340000-0000-0000-0000-000000000001'),
  'pending', 'it waits for approval');
UPDATE public.hospital_clients SET address = 'B' WHERE id = 'c0340000-0000-0000-0000-000000000001';
SELECT is((SELECT address FROM public.hospital_clients WHERE id = 'c0340000-0000-0000-0000-000000000001'),
  'B', 'its manager edits it meanwhile');
SELECT throws_ok(
  $$UPDATE public.hospital_clients SET approval_status = 'approved' WHERE id = 'c0340000-0000-0000-0000-000000000001'$$,
  '42501', NULL, 'but can''t approve it');
SELECT throws_ok(
  $$INSERT INTO public.installed_machines (hospital_id, machine_type, brand, model, installation_date, warranty_period)
    VALUES ('c0340000-0000-0000-0000-000000000001', 'X-ray', 'B', 'M', '2026-01-01', 12)$$,
  '42501', NULL, 'and can''t add machines');

SET LOCAL ROLE postgres;
SELECT set_config('request.jwt.claims', '', true);
UPDATE public.hospital_clients SET approval_status = 'approved' WHERE id = 'c0340000-0000-0000-0000-000000000001';
SELECT set_config('request.jwt.claims',
  '{"sub":"c0340000-0000-0000-0000-0000000000a1","session_id":"c0340000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
UPDATE public.hospital_clients SET address = 'C' WHERE id = 'c0340000-0000-0000-0000-000000000001';
SELECT is((SELECT address FROM public.hospital_clients WHERE id = 'c0340000-0000-0000-0000-000000000001'),
  'B', 'approved clients are for admins to edit');

SELECT * FROM finish();
ROLLBACK;
