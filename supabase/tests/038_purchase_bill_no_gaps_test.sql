-- supabase test db --linked     (runs in a transaction, rolled back)
BEGIN;
SET LOCAL ROLE postgres;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET search_path = public, extensions;

SELECT plan(6);

INSERT INTO auth.users (id, email, raw_app_meta_data) VALUES ('c0380000-0000-0000-0000-0000000000a1', 'u038@test.local', '{"role":"super_admin"}');
UPDATE public.profiles SET role = 'super_admin' WHERE id = 'c0380000-0000-0000-0000-0000000000a1';
INSERT INTO auth.sessions (id, user_id) VALUES ('c0380000-0000-0000-0000-0000000000b1', 'c0380000-0000-0000-0000-0000000000a1');
SELECT set_config('request.jwt.claims',
  '{"sub":"c0380000-0000-0000-0000-0000000000a1","session_id":"c0380000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);

-- plpgsql: each statement sees the bill the one before it saved.
CREATE FUNCTION pg_temp.new_no(p_no text, p_item text DEFAULT 'PC') RETURNS int LANGUAGE plpgsql AS $$
DECLARE v_id uuid;
BEGIN
  v_id := public.create_purchase_bill(jsonb_build_object('vendor', 'Gap Test', 'bill_no', p_no, 'bill_date', '2026-12-01',
    'items', jsonb_build_array(jsonb_build_object('description', p_item, 'qty', 1, 'unit_price', 5))));
  RETURN (SELECT substring(dme_no FROM 5)::int FROM public.purchase_bills WHERE id = v_id);
END $$;

CREATE TEMP TABLE got (step text, no int);
INSERT INTO got SELECT 'first', pg_temp.new_no('A');
SELECT throws_ok($$SELECT pg_temp.new_no('A')$$, 'P0001', NULL, 'the same bill twice fails');
SELECT throws_ok($$SELECT pg_temp.new_no('B', '')$$, 'P0001', NULL, 'an item without a description fails');
INSERT INTO got SELECT 'second', pg_temp.new_no('B');
SELECT is((SELECT no FROM got WHERE step = 'second'), (SELECT no + 1 FROM got WHERE step = 'first'), 'failed saves use no number');

DELETE FROM public.purchase_bills WHERE bill_no = 'B' AND bill_date = '2026-12-01';
INSERT INTO got SELECT 'third', pg_temp.new_no('C');
SELECT is((SELECT no FROM got WHERE step = 'third'), (SELECT no + 2 FROM got WHERE step = 'first'), 'a deleted bill''s number is not reused');

SELECT public.restore_trash(txid_current());
SELECT is((SELECT substring(dme_no FROM 5)::int FROM public.purchase_bills WHERE bill_no = 'B' AND bill_date = '2026-12-01'),
          (SELECT no FROM got WHERE step = 'second'), 'a restored bill keeps its number');
SELECT ok(NOT has_table_privilege('authenticated', 'public.purchase_bill_counter', 'UPDATE'), 'users cannot change the counter');

SELECT * FROM finish();
ROLLBACK;
