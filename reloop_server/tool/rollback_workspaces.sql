-- Owner only, maintenance window with API writers stopped. Rehearsal by default.
-- Change only the final ROLLBACK to COMMIT after validating a backup and results.
BEGIN;
LOCK TABLE public.rl_control, public.rl_person, public.rl_workspace, public.rl_record,
 public.rl_allocation, public.loop_state IN ACCESS EXCLUSIVE MODE;
DO $rollback$
DECLARE doc jsonb; k text; m record;
BEGIN
 IF NOT (SELECT enabled FROM public.rl_control WHERE id=1) THEN RAISE EXCEPTION 'Not active'; END IF;
 SELECT data INTO STRICT doc FROM public.loop_state WHERE id=1;
 -- Preserve all pre-cutover metadata. Do not restore stale credentials or stock.
 doc := doc || jsonb_build_object('users',(SELECT coalesce(jsonb_agg(body ORDER BY id),'[]') FROM public.rl_person));
 FOREACH k IN ARRAY ARRAY['supplies','demands','trips','offers','orders','hubs'] LOOP
  doc := doc || jsonb_build_object(k,(SELECT coalesce(jsonb_agg(body ORDER BY id),'[]') FROM public.rl_record WHERE kind=k));
 END LOOP;
 FOR m IN SELECT meta FROM public.rl_workspace LOOP doc:=doc || m.meta; END LOOP;
 doc:=doc || jsonb_build_object('next',greatest((doc->>'next')::bigint, (SELECT max(id)+1 FROM public.rl_record),(SELECT max(id)+1 FROM public.rl_person)));
 IF EXISTS (SELECT FROM public.rl_record r WHERE kind='orders' AND kg IS DISTINCT FROM (SELECT sum(kg) FROM public.rl_allocation WHERE order_id=r.id)) THEN RAISE EXCEPTION 'Allocation mismatch'; END IF;
 UPDATE public.rl_control SET enabled=false WHERE id=1;
 UPDATE public.loop_state SET data=doc WHERE id=1;
END $rollback$;
SELECT jsonb_array_length(data->'users')=(SELECT count(*) FROM public.rl_person) users_ok,
 jsonb_array_length(data->'orders')=(SELECT count(*) FROM public.rl_record WHERE kind='orders') orders_ok,
 (SELECT count(*) FROM public.rl_record WHERE NOT (data->kind @> jsonb_build_array(body))) missing
FROM public.loop_state WHERE id=1;
ROLLBACK;
