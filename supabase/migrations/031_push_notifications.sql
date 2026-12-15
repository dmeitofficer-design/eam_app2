-- 031_push_notifications.sql
--
-- Push notifications. Every event already lands in public.notifications
-- (the bell inbox); this makes it reach people outside the inbox:
--   • notifications join Realtime: an open app (Windows, Android, web) pops
--     up a system notification the moment a row is added
--   • push_tokens + a trigger: each new row is also sent to the user's
--     Android phones through the `push` Edge Function (FCM), for when the
--     app is closed
--   • a reminder at 10:00 and 16:00 (Dhaka) to managers and admins while
--     challans, bills or delete requests still wait for approval
--
-- Safe to run again. Android pushes stay off until the one-time setup in
-- supabase/README.md ("Push notifications") is done; the rest works without it.

-- ── Realtime ─────────────────────────────────────────────────
-- Realtime applies the table's RLS, so each user only hears their own rows.

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
     WHERE pubname = 'supabase_realtime'
       AND schemaname = 'public' AND tablename = 'notifications'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
  END IF;
END;
$$;

-- ── Android push tokens (FCM) ────────────────────────────────

CREATE TABLE IF NOT EXISTS public.push_tokens (
  token      TEXT PRIMARY KEY,
  user_id    UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_push_tokens_user ON public.push_tokens (user_id);

-- No policies: only the functions below read or write it.
ALTER TABLE public.push_tokens ENABLE ROW LEVEL SECURITY;

-- The phone now belongs to the signed-in user (another user may have
-- signed in on it before).
CREATE OR REPLACE FUNCTION public.register_push_token(p_token text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.push_tokens (token, user_id)
  SELECT p_token, auth.uid()
   WHERE auth.uid() IS NOT NULL
     AND public.session_is_active()
     AND length(p_token) BETWEEN 20 AND 4096
  ON CONFLICT (token) DO UPDATE
     SET user_id = excluded.user_id, updated_at = now();
$$;

-- On sign-out the session may already be gone, so anon may call this too:
-- only the phone (or FCM, via the push function) knows its token.
CREATE OR REPLACE FUNCTION public.unregister_push_token(p_token text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  DELETE FROM public.push_tokens WHERE token = p_token;
$$;

REVOKE EXECUTE ON FUNCTION public.register_push_token(text) FROM anon, public;
GRANT EXECUTE ON FUNCTION public.register_push_token(text) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.unregister_push_token(text) FROM public;
GRANT EXECUTE ON FUNCTION public.unregister_push_token(text) TO anon, authenticated;

-- ── Send each new notification to the user's phones ──────────

CREATE EXTENSION IF NOT EXISTS pg_net;

CREATE OR REPLACE FUNCTION public.push_notification()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tokens text[];
  v_url    text;
  v_secret text;
BEGIN
  SELECT array_agg(token) INTO v_tokens
    FROM public.push_tokens WHERE user_id = NEW.user_id;
  IF v_tokens IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT decrypted_secret INTO v_url
    FROM vault.decrypted_secrets WHERE name = 'push_url';
  SELECT decrypted_secret INTO v_secret
    FROM vault.decrypted_secrets WHERE name = 'push_secret';
  IF v_url IS NULL OR v_secret IS NULL THEN
    RETURN NEW; -- not set up yet
  END IF;

  -- Queued; pg_net sends it after the transaction commits.
  PERFORM net.http_post(
    url     := v_url,
    body    := jsonb_build_object(
                 'tokens', to_jsonb(v_tokens),
                 'title',  NEW.title,
                 'body',   NEW.body,
                 'link',   NEW.link),
    headers := jsonb_build_object(
                 'Content-Type',  'application/json',
                 'x-push-secret', v_secret));
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- A failed push must never undo the approval or payment that raised it.
  RAISE WARNING 'push_notification: %', SQLERRM;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.push_notification() FROM anon, authenticated, public;

DROP TRIGGER IF EXISTS trg_push_notification ON public.notifications;
CREATE TRIGGER trg_push_notification
  AFTER INSERT ON public.notifications
  FOR EACH ROW EXECUTE FUNCTION public.push_notification();

-- ── Reminders: approvals still waiting ───────────────────────

CREATE OR REPLACE FUNCTION public.remind_pending_approvals()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_approvers text[] := ARRAY['manager', 'admin', 'super_admin', 'superadmin'];
  v_challans  int;
  v_deletes   int;
  v_bills     int;
BEGIN
  SELECT count(*) FILTER (WHERE approval_status = 'pending'),
         count(*) FILTER (WHERE delete_requested_at IS NOT NULL)
    INTO v_challans, v_deletes
    FROM public.delivery_challans
   WHERE status <> 'void';

  SELECT count(*) INTO v_bills
    FROM public.bills
   WHERE approval_status = 'pending' AND status <> 'void';

  -- Each reminder replaces the last one, so the inbox holds at most two.
  DELETE FROM public.notifications
   WHERE title LIKE 'Reminder:%' AND link IN ('/challans', '/bills');

  IF v_challans + v_deletes > 0 THEN
    PERFORM public.notify_roles(v_approvers,
      'Reminder: challans waiting for you',
      concat_ws(' · ',
        CASE WHEN v_challans > 0 THEN v_challans || ' to approve' END,
        CASE WHEN v_deletes > 0 THEN v_deletes || ' delete request'
          || CASE WHEN v_deletes > 1 THEN 's' ELSE '' END END),
      '/challans');
  END IF;

  IF v_bills > 0 THEN
    PERFORM public.notify_roles(v_approvers,
      'Reminder: bills waiting for you',
      v_bills || ' to approve',
      '/bills');
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.remind_pending_approvals() FROM anon, authenticated, public;

CREATE EXTENSION IF NOT EXISTS pg_cron;

-- pg_cron runs in UTC: 04:00 and 10:00 UTC are 10:00 and 16:00 in Dhaka.
-- Scheduling the same name again replaces the job.
SELECT cron.schedule(
  'remind-pending-approvals',
  '0 4,10 * * *',
  'SELECT public.remind_pending_approvals()'
);
