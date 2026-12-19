-- Read-only rollout gate, limited to the canonical demonstration template.
DO $verify$
BEGIN
 IF NOT EXISTS (SELECT FROM public.rl_workspace WHERE scope=-308 AND meta @> '{"catalog":"hyderabad14-v1","activityEdition":"activity-v1"}') THEN RAISE EXCEPTION 'Missing demo edition'; END IF;
 IF EXISTS (SELECT FROM (VALUES ('supplies',140),('demands',100),('trips',25),('orders',40),('recurringProfiles',28),('partnerships',14)) v(k,n) WHERE n<>(SELECT count(*) FROM public.rl_record WHERE scope=-308 AND body->>'catalog'='hyderabad14-v1' AND kind=k)) THEN RAISE EXCEPTION 'Unexpected template counts'; END IF;
 IF EXISTS (SELECT FROM public.rl_record o WHERE o.scope=-308 AND o.kind='orders' AND o.body->>'catalogEdition'='activity-v1' AND (o.kg IS DISTINCT FROM (SELECT sum(a.kg) FROM public.rl_allocation a WHERE a.scope=o.scope AND a.order_id=o.id) OR NOT EXISTS(SELECT FROM public.rl_record d JOIN public.rl_record t ON t.scope=d.scope WHERE d.scope=o.scope AND d.kind='demands' AND t.kind='trips' AND d.id=(o.body->>'demandId')::bigint AND t.id=(o.body->>'tripId')::bigint))) THEN RAISE EXCEPTION 'Bad allocation or order link'; END IF;
 IF EXISTS (WITH used AS (
 SELECT a.listing_id id, a.kg FROM public.rl_allocation a JOIN public.rl_record o ON o.id=a.order_id WHERE a.scope=-308 AND o.status<>'Cancelled'
 UNION ALL SELECT (o.body->>'demandId')::bigint,o.kg FROM public.rl_record o WHERE scope=-308 AND kind='orders' AND status<>'Cancelled'
 UNION ALL SELECT (o.body->>'tripId')::bigint,o.kg FROM public.rl_record o WHERE scope=-308 AND kind='orders' AND status<>'Cancelled'
 ) SELECT FROM public.rl_record r WHERE scope=-308 AND kind IN ('trips','demands','supplies') AND coalesce(capacity,kg)+coalesce((SELECT sum(used.kg) FROM used WHERE used.id=r.id),0) IS DISTINCT FROM coalesce((body->>'originalCapacity')::int,(body->>'originalKg')::int)) THEN RAISE EXCEPTION 'Template quantity mismatch'; END IF;
END $verify$;
