-- ============================================================
-- EAM Platform - Migration 025   (run after 024)
-- - Every client gets a unique code: CS0001, CS0002, ...
--   Existing clients are numbered by their oldest machine installation
--   date (clients without machines last, by when they were added).
--   New clients get the next code automatically on insert.
-- Safe to run again.
-- ============================================================

CREATE SEQUENCE IF NOT EXISTS public.client_code_seq;

CREATE OR REPLACE FUNCTION public.next_client_code()
RETURNS text
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  -- Grows past 4 digits instead of truncating after CS9999.
  SELECT 'CS' || lpad(n::text, greatest(4, length(n::text)), '0')
    FROM (SELECT nextval('public.client_code_seq') AS n) s;
$$;

ALTER TABLE public.hospital_clients
  ADD COLUMN IF NOT EXISTS client_code TEXT;

-- Backfill only on the first run (no client has a code yet).
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.hospital_clients WHERE client_code IS NOT NULL) THEN
    WITH ranked AS (
      SELECT c.id,
             row_number() OVER (
               ORDER BY (SELECT min(m.installation_date)
                           FROM public.installed_machines m
                          WHERE m.hospital_id = c.id) NULLS LAST,
                        c.created_at, c.id) AS n
        FROM public.hospital_clients c
    )
    UPDATE public.hospital_clients c
       SET client_code = 'CS' || lpad(r.n::text, greatest(4, length(r.n::text)), '0')
      FROM ranked r
     WHERE r.id = c.id;

    PERFORM setval('public.client_code_seq',
                   greatest((SELECT count(*) FROM public.hospital_clients), 1),
                   (SELECT count(*) FROM public.hospital_clients) > 0);
  END IF;
END $$;

ALTER TABLE public.hospital_clients
  ALTER COLUMN client_code SET DEFAULT public.next_client_code(),
  ALTER COLUMN client_code SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'hospital_clients_client_code_key') THEN
    ALTER TABLE public.hospital_clients
      ADD CONSTRAINT hospital_clients_client_code_key UNIQUE (client_code);
  END IF;
END $$;

-- New rows get the next code (also restored trash rows saved before this
-- migration, which carry no code); the code never changes once given.
CREATE OR REPLACE FUNCTION public.set_client_code()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    NEW.client_code := OLD.client_code;
  ELSIF NEW.client_code IS NULL THEN
    NEW.client_code := public.next_client_code();
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS keep_client_code ON public.hospital_clients;
DROP TRIGGER IF EXISTS set_client_code ON public.hospital_clients;
CREATE TRIGGER set_client_code
  BEFORE INSERT OR UPDATE OF client_code ON public.hospital_clients
  FOR EACH ROW EXECUTE FUNCTION public.set_client_code();
