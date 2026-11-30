-- 018: Brand -> model -> genre library for machine autocomplete.
-- Models live in machine_config (config_type = 'model') so approvals,
-- trash and restore keep working. `brand` and `genre` link a model to
-- its brand and genre (tube current / category) rows. Safe to re-run.

ALTER TABLE public.machine_config ADD COLUMN IF NOT EXISTS brand TEXT;
ALTER TABLE public.machine_config ADD COLUMN IF NOT EXISTS genre TEXT;

INSERT INTO public.machine_config (config_type, value, sort_order) VALUES
  ('brand', 'DRGEM', 100),
  ('brand', 'Cerfla', 101),
  ('brand', 'DRTECH', 102),
  ('brand', 'SG Healthcare', 103),
  ('brand', 'EDAN', 104),
  ('brand', 'hu.q', 105),
  ('brand', 'Totus Ray', 106),
  ('brand', 'Genoray', 107),
  ('brand', 'Fisher & Paykel', 108),
  ('brand', 'Infunix', 109)
ON CONFLICT (config_type, value) DO NOTHING;

INSERT INTO public.machine_config (config_type, value, sort_order) VALUES
  ('genre', '500mA X-ray', 100),
  ('genre', '800mA X-ray', 101),
  ('genre', '1000mA X-ray', 102),
  ('genre', 'Portable X-ray', 103),
  ('genre', 'FPD', 104),
  ('genre', 'OPG', 105),
  ('genre', 'USG', 106),
  ('genre', 'Dry Imager', 107),
  ('genre', 'C-arm', 108),
  ('genre', 'C-PAP', 109),
  ('genre', 'Patient Monitor', 110)
ON CONFLICT (config_type, value) DO NOTHING;

INSERT INTO public.machine_config (config_type, value, brand, genre, sort_order) VALUES
  ('model', 'GXR-40S', 'DRGEM', '500mA X-ray', 100),
  ('model', 'GXR-68S', 'DRGEM', '800mA X-ray', 101),
  ('model', 'GXR-E40S', 'DRGEM', '500mA X-ray', 102),
  ('model', 'GXR-82S', 'DRGEM', '1000mA X-ray', 103),
  ('model', 'GXR-E40S Plus', 'DRGEM', '500mA X-ray', 104),
  ('model', 'Jade 40D', 'DRGEM', 'Portable X-ray', 105),
  ('model', 'TOPAZ-40D', 'DRGEM', 'Portable X-ray', 106),
  ('model', 'Mano4343W', 'DRGEM', 'FPD', 107),
  ('model', 'Mano4343T', 'DRGEM', 'FPD', 108),
  ('model', 'Newtom Go', 'Cerfla', 'OPG', 109),
  ('model', 'EVS 4343G', 'DRTECH', 'FPD', 111),
  ('model', 'EVS 4343A', 'DRTECH', 'FPD', 112),
  ('model', 'EVS 4343', 'DRTECH', 'FPD', 113),
  ('model', 'EXPD 4343P', 'DRTECH', 'FPD', 114),
  ('model', 'EXPD 4343PW', 'DRTECH', 'FPD', 115),
  ('model', 'Q40', 'SG Healthcare', 'USG', 116),
  ('model', 'Acclarix AX3', 'EDAN', 'USG', 117),
  ('model', 'Acclarix AX4', 'EDAN', 'USG', 118),
  ('model', 'Acclarix AX5', 'EDAN', 'USG', 119),
  ('model', 'Acclarix AX6', 'EDAN', 'USG', 120),
  ('model', 'Acclarix AX7', 'EDAN', 'USG', 121),
  ('model', 'Acclarix AX8', 'EDAN', 'USG', 122),
  ('model', 'Acclarix AX10', 'EDAN', 'USG', 123),
  ('model', 'HQ460DY', 'hu.q', 'Dry Imager', 124),
  ('model', 'HQ460DY 1600dy lucky', 'hu.q', 'Dry Imager', 125),
  ('model', 'MARS1717V', 'Totus Ray', 'FPD', 126),
  ('model', 'OSCAR Prime', 'Genoray', 'C-arm', 127),
  ('model', 'OSCAR 15', 'Genoray', 'C-arm', 128),
  ('model', 'MR-850', 'Fisher & Paykel', 'C-PAP', 129),
  ('model', 'IP-5000', 'Infunix', 'Patient Monitor', 130)
ON CONFLICT (config_type, value) DO NOTHING;

