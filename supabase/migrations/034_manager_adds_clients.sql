-- 034_manager_adds_clients.sql
--
-- Managers add clients like operators do: the new client waits for an
-- admin's approval, and until then its submitter can edit or withdraw it
-- (008's policies already go by who submitted it). Clients only: machines
-- stay with operators and admins. Safe to run again.

DROP POLICY IF EXISTS "Data entry and admins can insert clients" ON public.hospital_clients;
DROP POLICY IF EXISTS "Data entry, managers and admins can insert clients" ON public.hospital_clients;
CREATE POLICY "Data entry, managers and admins can insert clients"
  ON public.hospital_clients FOR INSERT
  TO authenticated
  WITH CHECK (public.current_role_level() >= 2
              OR coalesce(public.my_role() = 'manager', false));
