-- supabase test db --linked     (runs in a transaction, rolled back)
BEGIN;
SET LOCAL ROLE postgres;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET search_path = public, extensions;

SELECT plan(6);

SELECT has_table('public', 'push_tokens', 'push tokens table exists');

SELECT ok(
  EXISTS (SELECT 1 FROM pg_publication_tables
           WHERE pubname = 'supabase_realtime' AND tablename = 'notifications'),
  'notifications are sent over Realtime');

SELECT ok(
  EXISTS (SELECT 1 FROM cron.job
           WHERE jobname = 'remind-pending-approvals' AND schedule = '0 4,10 * * *'),
  'reminders run at 10:00 and 16:00 Dhaka');

-- A challan waiting for approval (no signed-in user: it stays pending).
INSERT INTO public.delivery_challans (id, challan_no, challan_date, client_name, client_address, delivery_address)
VALUES ('c0310000-0000-0000-0000-000000000001', 'O0310', '2026-12-15', 'Test Hospital', 'Dhaka', 'Dhaka');

SELECT public.remind_pending_approvals();
SELECT public.remind_pending_approvals();

-- Each approver gets one challan reminder; the second run replaced the first.
SELECT is(
  (SELECT count(*) FROM public.notifications
    WHERE title = 'Reminder: challans waiting for you' AND link = '/challans'),
  (SELECT count(*) FROM public.profiles
    WHERE role::text IN ('manager', 'admin', 'super_admin', 'superadmin') AND NOT is_banned),
  'one challan reminder per approver');

-- Tokens: removed by token alone (sign-out, or FCM says it is gone).
INSERT INTO public.push_tokens (token, user_id)
SELECT 'test-token-0310-xxxxxxxxxxxx', id FROM auth.users LIMIT 1;
SELECT public.unregister_push_token('test-token-0310-xxxxxxxxxxxx');
SELECT is(
  (SELECT count(*) FROM public.push_tokens WHERE token = 'test-token-0310-xxxxxxxxxxxx'),
  0::bigint, 'unregister removes the token');

-- Without a signed-in user nothing is registered.
SELECT public.register_push_token('test-token-0310-yyyyyyyyyyyy');
SELECT is(
  (SELECT count(*) FROM public.push_tokens WHERE token = 'test-token-0310-yyyyyyyyyyyy'),
  0::bigint, 'register needs a signed-in user');

SELECT * FROM finish();
ROLLBACK;
