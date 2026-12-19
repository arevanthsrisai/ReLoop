-- Apply after workspaces.sql. Existing rows and account data are unchanged.
BEGIN;
ALTER TABLE public.rl_record DROP CONSTRAINT rl_record_kind_check;
ALTER TABLE public.rl_record ADD CONSTRAINT rl_record_kind_check CHECK(kind IN ('supplies','demands','trips','orders','offers','hubs','recurringProfiles','partnerships')) NOT VALID;
ALTER TABLE public.rl_record VALIDATE CONSTRAINT rl_record_kind_check;
COMMIT;
