-- Apply before deploying the recovery-aware server. Safe to run twice.
DO $migration$
BEGIN
  CREATE TABLE IF NOT EXISTS public.reloop_recovery (
    state_id integer NOT NULL REFERENCES public.loop_state(id),
    order_id bigint NOT NULL,
    scope bigint NOT NULL,
    material text NOT NULL,
    method text NOT NULL CHECK (method IN ('Reuse','Repair','Remanufacture','Recycle')),
    kg integer NOT NULL CHECK (kg>0),
    recorded_at timestamptz NOT NULL,
    PRIMARY KEY(state_id,order_id)
  );
  CREATE INDEX IF NOT EXISTS reloop_recovery_scope_time ON public.reloop_recovery(scope,recorded_at);
  GRANT SELECT,INSERT ON public.reloop_recovery TO reloop_app;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='reloop_nonnegative_stock' AND conrelid='public.loop_state'::regclass) THEN
    ALTER TABLE public.loop_state ADD CONSTRAINT reloop_nonnegative_stock CHECK (
      NOT (data @? '$.supplies[*] ? (@.kg < 0)' OR data @? '$.demands[*] ? (@.kg < 0)' OR data @? '$.trips[*] ? (@.capacity < 0)'));
  END IF;
END $migration$;
