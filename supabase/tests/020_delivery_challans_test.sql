-- supabase test db --linked     (runs in a transaction, rolled back)
BEGIN;
-- The CLI's temporary login role can't use the extensions schema; postgres can.
SET LOCAL ROLE postgres;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET search_path = public, extensions;

-- nextval survives a rollback, but RESTART is undone by it, along with every
-- nextval after it. Keeps the real CN numbers unused; starts high to avoid clashes.
ALTER SEQUENCE public.challan_no_seq RESTART WITH 900000001;

SELECT plan(10);

SELECT has_table('public', 'delivery_challans', 'challans table exists');
SELECT has_table('public', 'delivery_challan_items', 'items table exists');
SELECT has_column('public', 'machine_config', 'default_warranty_months', 'library warranty column exists');

-- No signed-in user (SQL editor / import): a new row gets the next CN number…
INSERT INTO public.delivery_challans (id, challan_date, client_name, client_address, delivery_address)
VALUES ('c0200000-0000-0000-0000-000000000001', '2026-11-15', 'Jhilmil Hospital Ltd', 'Keranigang', 'Banani');
SELECT matches(
  (SELECT challan_no FROM public.delivery_challans WHERE id = 'c0200000-0000-0000-0000-000000000001'),
  '^CN[0-9]{4,}$', 'new challans are numbered CN0001…');

-- …and an imported old challan keeps its own number.
INSERT INTO public.delivery_challans (id, challan_no, challan_date, client_name, client_address, delivery_address)
VALUES ('c0200000-0000-0000-0000-000000000002', 'O3415', '2024-07-04', 'BRAC', 'Mohakhali', 'Siddheswari');
SELECT is(
  (SELECT challan_no FROM public.delivery_challans WHERE id = 'c0200000-0000-0000-0000-000000000002'),
  'O3415', 'imported challans keep their O number');

SELECT throws_ok(
  $$INSERT INTO public.delivery_challans (challan_no, challan_date, client_name, client_address, delivery_address)
    VALUES ('O3415', '2024-07-04', 'X', 'Y', 'Z')$$,
  '23505', NULL, 'challan numbers are unique');

UPDATE public.delivery_challans SET challan_no = 'CN9999' WHERE id = 'c0200000-0000-0000-0000-000000000002';
SELECT is(
  (SELECT challan_no FROM public.delivery_challans WHERE id = 'c0200000-0000-0000-0000-000000000002'),
  'O3415', 'a challan number never changes');

-- Without a portal role every write RPC refuses.
SELECT throws_ok(
  $$SELECT public.save_challan(NULL, '{}'::jsonb)$$,
  '42501', NULL, 'save_challan needs a portal role');

-- An edit waiting for review keeps the approved version (022).
UPDATE public.delivery_challans SET approval_status = 'approved', note = 'old' WHERE id = 'c0200000-0000-0000-0000-000000000002';
UPDATE public.delivery_challans SET approval_status = 'pending', note = 'new' WHERE id = 'c0200000-0000-0000-0000-000000000002';
SELECT is(
  (SELECT approved_version ->> 'note' FROM public.delivery_challans WHERE id = 'c0200000-0000-0000-0000-000000000002'),
  'old', 'a waiting edit keeps the approved version');

-- Deleting puts the challan in the Trash.
DELETE FROM public.delivery_challans WHERE id = 'c0200000-0000-0000-0000-000000000001';
SELECT is(
  (SELECT count(*)::int FROM public.trash WHERE row_id = 'c0200000-0000-0000-0000-000000000001'),
  1, 'deleted challans go to the trash');

SELECT * FROM finish();
ROLLBACK;
