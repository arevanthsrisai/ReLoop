-- Run once as schema owner after recovery.sql. Do not run on the active store.
BEGIN;
CREATE TABLE public.rl_control(id integer PRIMARY KEY CHECK(id=1), enabled boolean NOT NULL DEFAULT false, meta jsonb NOT NULL DEFAULT '{}');
INSERT INTO public.rl_control(id) VALUES(1);
CREATE SEQUENCE public.rl_block START 1000000 INCREMENT BY 256;
CREATE TABLE public.rl_person(id bigint PRIMARY KEY,body jsonb NOT NULL,
 email text GENERATED ALWAYS AS (lower(body->>'email')) STORED UNIQUE NOT NULL,
 session_hash text GENERATED ALWAYS AS (body->>'session') STORED UNIQUE, CHECK(id=(body->>'id')::bigint));
CREATE TABLE public.rl_workspace(scope bigint PRIMARY KEY, meta jsonb NOT NULL DEFAULT '{}');
CREATE TABLE public.rl_record(id bigint PRIMARY KEY,scope bigint NOT NULL REFERENCES public.rl_workspace(scope),
 kind text NOT NULL CHECK(kind IN ('supplies','demands','trips','orders','offers','hubs')),body jsonb NOT NULL,
 owner_id bigint GENERATED ALWAYS AS ((body->>'owner')::bigint) STORED NOT NULL REFERENCES public.rl_person(id),
 material text GENERATED ALWAYS AS (body->>'material') STORED,
 kg integer GENERATED ALWAYS AS ((body->>'kg')::integer) STORED CHECK(kg>=0),
 capacity integer GENERATED ALWAYS AS ((body->>'capacity')::integer) STORED CHECK(capacity>=0),
 status text GENERATED ALWAYS AS (body->>'status') STORED,
 CHECK(id=(body->>'id')::bigint AND scope=(body->>'scope')::bigint),
 CHECK(kind<>'orders' OR (kg>0 AND status IN ('Accepted','Collected','Delivered','Cancelled','Expired','Failed','Rejected','Disputed'))),UNIQUE(scope,id));
CREATE INDEX rl_lookup ON public.rl_record(scope,kind,material,id);
CREATE INDEX rl_owner ON public.rl_record(owner_id,scope,kind);
CREATE UNIQUE INDEX rl_request ON public.rl_record((body->>'requestKey')) WHERE body ? 'requestKey';
CREATE TABLE public.rl_allocation(scope bigint NOT NULL,order_id bigint NOT NULL,listing_id bigint NOT NULL,kg integer NOT NULL CHECK(kg>=0),
 PRIMARY KEY(order_id,listing_id), FOREIGN KEY(scope,order_id) REFERENCES public.rl_record(scope,id),FOREIGN KEY(scope,listing_id) REFERENCES public.rl_record(scope,id));
CREATE TABLE public.rl_audit(event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,scope bigint NOT NULL,actor bigint NOT NULL REFERENCES public.rl_person(id),action text NOT NULL,record_id bigint,at timestamptz NOT NULL DEFAULT now());
CREATE INDEX rl_events ON public.rl_audit(scope,at);
GRANT SELECT ON public.rl_control TO reloop_app;
GRANT SELECT,INSERT,UPDATE ON public.rl_person, public.rl_workspace, public.rl_record,public.rl_allocation TO reloop_app;
GRANT INSERT ON public.rl_audit TO reloop_app;
GRANT USAGE ON SEQUENCE public.rl_block TO reloop_app;
ALTER TABLE public.reloop_recovery ADD CONSTRAINT rl_methods CHECK(method IN ('Reuse','Repair','Remanufacture','Refurbish','Recycle','Dispose'));
ALTER TABLE public.reloop_recovery DROP CONSTRAINT reloop_recovery_method_check;
CREATE FUNCTION public.rl_guard() RETURNS trigger LANGUAGE plpgsql AS $fn$
BEGIN
 IF (SELECT enabled FROM public.rl_control WHERE id=1) THEN RAISE EXCEPTION 'Legacy marketplace frozen'; END IF;
 RETURN NEW;
END $fn$;
CREATE TRIGGER rl_guard BEFORE UPDATE OF data ON public.loop_state FOR EACH ROW EXECUTE FUNCTION public.rl_guard();
CREATE FUNCTION public.rl_backfill(activate boolean DEFAULT false) RETURNS integer LANGUAGE plpgsql AS $fn$
DECLARE d jsonb; n integer;
BEGIN
 IF (SELECT enabled FROM public.rl_control WHERE id=1 FOR UPDATE) THEN RAISE EXCEPTION 'Already active'; END IF;
 SELECT data INTO STRICT d FROM public.loop_state WHERE id=1 FOR UPDATE;
 IF (d->>'next')::bigint>=1000000 THEN RAISE EXCEPTION 'ID range conflict'; END IF;
 INSERT INTO public.rl_person(id,body) SELECT (x->>'id')::bigint,x FROM jsonb_array_elements(d->'users') x ON CONFLICT(id) DO UPDATE SET body=excluded.body;
 INSERT INTO public.rl_workspace(scope,meta)
 SELECT DISTINCT scope,CASE WHEN d ? ('hyderabadV1:'||scope) THEN jsonb_build_object('hyderabadV1:'||scope,true) ELSE '{}'::jsonb END
 FROM (SELECT (x->>'scope')::bigint scope FROM unnest(ARRAY['supplies','demands','trips','orders','offers','hubs']) k CROSS JOIN LATERAL jsonb_array_elements(d->k)x UNION SELECT 0) a
 ON CONFLICT(scope) DO UPDATE SET meta=excluded.meta;
 INSERT INTO public.rl_record(id,scope,kind,body)
 SELECT (x->>'id')::bigint,(x->>'scope')::bigint,k,x FROM unnest(ARRAY['supplies','demands','trips','orders','offers','hubs']) k CROSS JOIN LATERAL jsonb_array_elements(d->k)x
 ON CONFLICT(id) DO UPDATE SET body=excluded.body;
 INSERT INTO public.rl_allocation SELECT scope,id,(p->>'id')::bigint,(p->>'kg')::int
 FROM public.rl_record CROSS JOIN LATERAL jsonb_array_elements(body->'parts') p WHERE kind='orders'
 ON CONFLICT(order_id,listing_id) DO UPDATE SET kg=excluded.kg;
 IF EXISTS (SELECT 1 FROM public.rl_record r WHERE kind='orders' AND kg IS DISTINCT FROM (SELECT sum(a.kg) FROM public.rl_allocation a WHERE a.order_id=r.id)) THEN RAISE EXCEPTION 'Allocation mismatch'; END IF;
 SELECT count(*) INTO n FROM public.rl_record;
 IF n<>(SELECT sum(coalesce(jsonb_array_length(d->k),0)) FROM unnest(ARRAY['supplies','demands','trips','orders','offers','hubs']) k) OR (select count(*) from public.rl_person)<>jsonb_array_length(d->'users') THEN RAISE EXCEPTION 'Count mismatch'; END IF;
 UPDATE public.rl_control SET meta=jsonb_build_object('judging26',d->'judging26'),enabled=activate WHERE id=1;
 RETURN n;
END $fn$;
REVOKE EXECUTE ON FUNCTION public.rl_backfill(boolean) FROM PUBLIC;
SELECT public.rl_backfill(false);
COMMIT;
-- Verify all rows and run SELECT public.rl_backfill(true) only after compatible server rollout.
