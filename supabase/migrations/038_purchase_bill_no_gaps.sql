-- 038: purchase bill IDs (DMEB001, DMEB002...) without gaps.
--
-- They came from a sequence, and a sequence never takes a number back: every
-- save that failed or was undone used one up (that is why DMEB082 follows
-- DMEB072). A counter row is undone together with the failed save.
-- Numbers already given stay as they are, and a deleted bill's is not reused.

CREATE TABLE IF NOT EXISTS public.purchase_bill_counter (
  one  boolean PRIMARY KEY DEFAULT true CHECK (one),
  last bigint NOT NULL
);
ALTER TABLE public.purchase_bill_counter ENABLE ROW LEVEL SECURITY;  -- no policy: only the trigger uses it
REVOKE ALL ON public.purchase_bill_counter FROM anon, authenticated;

INSERT INTO public.purchase_bill_counter (last)
SELECT coalesce(max(substring(no FROM 5)::bigint), 0)
  FROM (SELECT dme_no AS no FROM public.purchase_bills
        UNION ALL
        SELECT row_data ->> 'dme_no' FROM public.trash WHERE table_name = 'purchase_bills') used
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION public.set_purchase_bill_dme_no()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_no bigint;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.dme_no IS NULL OR coalesce(current_setting('app.restoring', true), '') <> 'on' THEN
      -- The row stays locked until this save ends, so two saves never share a number.
      UPDATE public.purchase_bill_counter
         SET last = greatest(last, (SELECT max(substring(dme_no FROM 5)::bigint) FROM public.purchase_bills)) + 1
      RETURNING last INTO v_no;
      NEW.dme_no := public.format_dme_no(v_no);
    END IF;
  ELSE
    NEW.dme_no := OLD.dme_no;
  END IF;
  RETURN NEW;
END;
$$;

DROP SEQUENCE IF EXISTS public.purchase_bill_dme_no_seq;
