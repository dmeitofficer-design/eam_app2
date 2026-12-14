-- 030_letterhead.sql
--
-- Bills phase 4: an optional company letterhead (a full A4 page image with
-- the header and footer) printed behind bills and / or challans. Admins
-- upload it in Company Settings and say how much room its header and footer
-- take. Each upload gets a new file name, so bills that kept a copy of the
-- settings (028) keep printing the letterhead they were saved with.

ALTER TABLE public.company_settings
  ADD COLUMN IF NOT EXISTS letterhead_path        text,
  ADD COLUMN IF NOT EXISTS letterhead_on_bills    boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS letterhead_on_challans boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS letterhead_top_mm      numeric(5,1) NOT NULL DEFAULT 40
    CHECK (letterhead_top_mm BETWEEN 0 AND 150),
  ADD COLUMN IF NOT EXISTS letterhead_bottom_mm   numeric(5,1) NOT NULL DEFAULT 25
    CHECK (letterhead_bottom_mm BETWEEN 0 AND 150);

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('letterheads', 'letterheads', false, 5242880, ARRAY['image/png', 'image/jpeg'])
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "Portal users read letterheads" ON storage.objects;
CREATE POLICY "Portal users read letterheads"
  ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'letterheads' AND (SELECT public.can_use_portal()));

DROP POLICY IF EXISTS "Admins upload letterheads" ON storage.objects;
CREATE POLICY "Admins upload letterheads"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'letterheads' AND (SELECT public.is_admin_or_super()));

-- No UPDATE or DELETE: old bills may still point at an older file.
