-- 035_client_balances.sql
--
-- One line per client for the portal's Ledger page: old due left, unpaid
-- bills and unused advance, by the same rules as one client's ledger
-- (approved bills that aren't void; an advance used on a bill counts once).
-- Added up here so the app never has to download every bill to list who
-- owes what. Nothing is stored, so it can't go out of step.
-- Bills whose client was deleted come as lines without a client_id: the
-- page then adds up to the same "Owed" as the Sales Overview.
-- Safe to run again.

CREATE OR REPLACE FUNCTION public.client_balances()
RETURNS TABLE (
  client_id    uuid,
  client_code  text,
  name         text,
  phone        text,
  old_due      numeric,
  bills_due    numeric,
  unpaid_bills int,
  advance      numeric,
  oldest_due   date        -- of the unpaid bills and the old due
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH allowed AS MATERIALIZED (
    SELECT public.can_use_portal() AND public.session_is_active() AS ok
  ), paid AS (
    SELECT bill_id, sum(amount) AS amount FROM public.bill_payments GROUP BY bill_id
  ), owed AS (
    SELECT b.client_id,
           CASE WHEN b.client_id IS NULL THEN b.client_name END AS loose_name,
           sum(b.net_amount - coalesce(p.amount, 0)) AS due,
           count(*)::int AS bills,
           min(b.bill_date) AS oldest
      FROM public.bills b
      LEFT JOIN paid p ON p.bill_id = b.id
     WHERE b.status <> 'void' AND b.approval_status = 'approved'
       AND b.net_amount > coalesce(p.amount, 0)
     GROUP BY 1, 2
  ), entries AS (
    SELECT l.client_id,
           coalesce(sum(l.amount) FILTER (WHERE l.kind = 'opening_due'), 0)
             - coalesce(sum(l.amount) FILTER (WHERE l.kind = 'due_payment'), 0) AS old_due,
           coalesce(sum(l.amount) FILTER (WHERE l.kind = 'advance'), 0)
             - coalesce(sum(l.amount) FILTER (WHERE l.source_id IS NOT NULL), 0) AS advance,
           min(l.entry_date) FILTER (WHERE l.kind = 'opening_due') AS oldest
      FROM public.client_ledger l
     GROUP BY 1
  ), used AS (
    SELECT a.client_id, sum(p.amount) AS amount
      FROM public.bill_payments p
      JOIN public.client_ledger a ON a.id = p.advance_id
     GROUP BY 1
  )
  SELECT c.id, c.client_code::text, c.name, c.contact_person_phone,
         coalesce(e.old_due, 0), coalesce(o.due, 0), coalesce(o.bills, 0),
         coalesce(e.advance, 0) - coalesce(u.amount, 0),
         least(o.oldest, CASE WHEN e.old_due > 0 THEN e.oldest END)
    FROM public.hospital_clients c
    LEFT JOIN owed o    ON o.client_id = c.id
    LEFT JOIN entries e ON e.client_id = c.id
    LEFT JOIN used u    ON u.client_id = c.id
   WHERE (SELECT ok FROM allowed)
     AND (c.approval_status = 'approved' OR o.client_id IS NOT NULL OR e.client_id IS NOT NULL)
  UNION ALL
  SELECT NULL, NULL, o.loose_name, NULL, 0, o.due, o.bills, 0, o.oldest
    FROM owed o
   WHERE o.client_id IS NULL AND (SELECT ok FROM allowed);
$$;
REVOKE EXECUTE ON FUNCTION public.client_balances() FROM anon, public;
GRANT EXECUTE ON FUNCTION public.client_balances() TO authenticated;
