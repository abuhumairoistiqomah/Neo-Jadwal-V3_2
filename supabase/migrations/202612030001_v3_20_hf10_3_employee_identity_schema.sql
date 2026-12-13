-- Schema only. Production UUID-to-employee mapping was applied separately by the admin.
-- No employee identities are assigned or changed by this migration.
BEGIN;
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS employee_id text;
CREATE UNIQUE INDEX IF NOT EXISTS teachers_employee_id_uidx ON public.teachers(employee_id);
COMMIT;
