-- Run after hyderabad_catalog.sql, only after upgrading the private copy path.
DO $activity$
DECLARE
 b bigint; s jsonb; d jsonb; t jsonb; x jsonb; tag jsonb := '{"catalogEdition":"activity-v1","unit":"kg"}';
 si bigint; di bigint; ti bigint; oi bigint; q int; held int; wanted int; st text; ts timestamptz;
 peer jsonb; profile jsonb; counterpart jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock(740308);
 IF NOT EXISTS (SELECT FROM public.rl_workspace WHERE scope=-308 AND meta->>'catalog'='hyderabad14-v1' FOR UPDATE) THEN RAISE EXCEPTION 'Missing Hyderabad base'; END IF;
 IF EXISTS (SELECT FROM public.rl_workspace WHERE scope=-308 AND meta->>'activityEdition'='activity-v1') THEN RETURN; END IF;
 b:=nextval('public.rl_block');
 FOR i IN 1..15 LOOP
  SELECT body INTO STRICT t FROM public.rl_record WHERE scope=-308 AND kind='trips' AND body->>'catalog'='hyderabad14-v1' AND NOT body ? 'catalogEdition' ORDER BY id OFFSET ((i-1)%10) LIMIT 1;
  ti:=b+i; INSERT INTO public.rl_record VALUES(ti,-308,'trips',t||tag||jsonb_build_object('id',ti,'capacity',350+i*8,'originalCapacity',350+i*8,'efficiency',13,'fuelPrice',97,'overhead',30));
 END LOOP;
 FOR i IN 1..40 LOOP
  SELECT body INTO STRICT s FROM public.rl_record WHERE scope=-308 AND kind='supplies' AND body->>'catalog'='hyderabad14-v1' AND NOT body ? 'catalogEdition' ORDER BY id OFFSET ((i-1)%28) LIMIT 1;
  SELECT body INTO STRICT d FROM public.rl_record WHERE scope=-308 AND kind='demands' AND body->>'catalog'='hyderabad14-v1' AND material=s->>'material' AND NOT body ? 'catalogEdition' ORDER BY id OFFSET ((i-1)/14) LIMIT 1;
  si:=b+20+i; di:=b+65+i; oi:=b+110+i; ti:=b+1+((i-1)%15);
  SELECT body INTO STRICT t FROM public.rl_record WHERE id=ti;
  q:=12+(i*7)%23; st:=(ARRAY['Accepted','Collected','Delivered','Cancelled'])[1+(i-1)%4]; held:=CASE WHEN st='Cancelled' THEN 0 ELSE q END;
  wanted:=CASE WHEN i%3=0 THEN 1300 ELSE 195 END;
  INSERT INTO public.rl_record VALUES(si,-308,'supplies',s||tag||jsonb_build_object('id',si,'originalKg',q+18,'kg',q+18-held));
  INSERT INTO public.rl_record VALUES(di,-308,'demands',d||tag||jsonb_build_object('id',di,'originalKg',wanted,'kg',wanted-held));
  UPDATE public.rl_record SET body=body||jsonb_build_object('capacity',capacity-held) WHERE id=ti AND scope=-308;
  ts:='2026-12-01 09:00:00+05:30'::timestamptz+i*interval '6 hours';
  x:=jsonb_build_object('id',si,'kg',q,'owner',s->'owner','name',s->'name','location',s->'location','price',s->'price','quality',s->'quality','intent','Sell');
  INSERT INTO public.rl_record VALUES(oi,-308,'orders',tag||jsonb_build_object('id',oi,'scope',-308,'catalog','hyderabad14-v1','demo',true,'region','HYD','owner',d->'owner','buyerId',d->'owner','buyerName',d->'name','sellerId',s->'owner','carrier',t->'owner','name',d->'name','location',d->'location','material',s->'material','kg',q,'status',st,'demandId',di,'tripId',ti,'trip',t->'name','plannedMethod','Recycle','deliveryMethod','Collector transport','cost',t->'cost','solo',480,'parts',jsonb_build_array(x),'acceptedAt',ts,'updated',ts+interval '2 hours'));
  INSERT INTO public.rl_allocation VALUES(-308,oi,si,q);
  IF i<=14 THEN
   SELECT body INTO STRICT peer FROM public.rl_person WHERE body->>'demoFixture'='hyderabad14-v1' AND body->>'role'='Industry' AND id<>(d->>'owner')::bigint ORDER BY id OFFSET i LIMIT 1;
   profile:=tag||jsonb_build_object('id',b+151+i,'scope',-308,'catalog','hyderabad14-v1','demo',true,'owner',d->'owner','name',d->'name','location',d->'location','category',s->'material','specific',s->'listingTitle','direction','Require','quantity',wanted,'frequency','Weekly','price',d->'price','quality','Sorted');
   counterpart:=profile||jsonb_build_object('id',b+166+i,'owner',peer->'id','name',peer->'name','location',peer->'location','direction','Generate');
   INSERT INTO public.rl_record VALUES(b+151+i,-308,'recurringProfiles',profile),(b+166+i,-308,'recurringProfiles',counterpart);
   INSERT INTO public.rl_record VALUES(b+181+i,-308,'partnerships',tag||jsonb_build_object('id',b+181+i,'scope',-308,'demo',true,'catalog','hyderabad14-v1','owner',d->'owner','name',d->'name','partner',peer->'id','partnerName',peer->'name','author',peer->'id','source',profile->'id','target',counterpart->'id','sourceProfile',profile,'targetProfile',counterpart,'specific',s->'listingTitle','terms','Weekly sorted collection; confirm lot and price before each pickup.','revision',2,'collection','Collector transport','status',(ARRAY['Pending','Active','Paused'])[1+(i-1)%3]));
  END IF;
 END LOOP;
 UPDATE public.rl_workspace SET meta=meta||jsonb_build_object('activityEdition','activity-v1') WHERE scope=-308;
END $activity$;
