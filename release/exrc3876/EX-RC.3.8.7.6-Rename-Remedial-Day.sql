-- Operational rename only; no schema migration. Scoped to 14-15 December 2026.
BEGIN;
LOCK TABLE public.classes IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE remedial_day_rename ON COMMIT DROP AS
SELECT id, display_name AS old_name,
       regexp_replace(display_name, ' (1|2) (IKHWAN|AKHWAT)$', ' DAY \1 \2') AS new_name
FROM public.classes
WHERE program = 'TEMPORARY'
  AND is_active = TRUE
  AND active_from <= DATE '2026-12-15'
  AND active_until >= DATE '2026-12-14'
  AND display_name ~ '^REMEDIAL (SD|SMP-SMA) [12] (IKHWAN|AKHWAT)$';
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM remedial_day_rename GROUP BY lower(new_name) HAVING count(*) > 1
  ) OR EXISTS (
    SELECT 1 FROM remedial_day_rename p JOIN public.classes c
      ON c.id <> p.id AND lower(trim(c.display_name)) = lower(p.new_name)
  ) THEN
    RAISE EXCEPTION 'Nama target DAY sudah digunakan atau ambigu; tidak ada perubahan.';
  END IF;
END $$;
UPDATE public.classes c
SET display_name = p.new_name, updated_at = now()
FROM remedial_day_rename p
WHERE c.id = p.id
RETURNING c.id, p.old_name, c.display_name AS new_name;
COMMIT;

-- Read-only verification; normally eight rows after rename.
SELECT display_name, active_from, active_until
FROM public.classes
WHERE program = 'TEMPORARY' AND is_active = TRUE
  AND active_from <= DATE '2026-12-15' AND active_until >= DATE '2026-12-14'
  AND display_name ~ '^REMEDIAL (SD|SMP-SMA) (DAY )?[12] (IKHWAN|AKHWAT)$'
ORDER BY substring(display_name from ' (?:DAY )?([12]) '), display_name;
