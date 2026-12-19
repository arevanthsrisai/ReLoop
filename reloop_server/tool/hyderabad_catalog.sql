-- Additive demo template, never live stock. Existing copies are never replenished.
DO $seed$
DECLARE
  base bigint; rid bigint; who int; k int; t int; n text; loc text; role text;
  cat text[]:=ARRAY['Floral Waste', 'Agricultural Waste', 'Waste Oils', 'Textiles', 'Plastics', 'Paper & Cardboard', 'E-Waste', 'Metals', 'Glass', 'Wood Waste', 'Construction Waste', 'Need Repairs', 'Industrial Byproducts', 'Miscellaneous'];
  titles text[]:=ARRAY['Marigold garlands', 'Dry paddy straw', 'Used cooking oil', 'Cotton cutting strips', 'Sorted PET bottles', 'Flattened cartons', 'Retired desktop towers', 'Mild steel offcuts', 'Clear beverage jars', 'Pallet boards', 'Clean tile offcuts', 'Fans needing repair', 'Stone polishing fines', 'Mixed display stands', 'Rose petals', 'Groundnut husks', 'Used frying oil', 'Denim remnants', 'HDPE containers', 'Kraft paper rolls', 'Discarded keyboards', 'Aluminium profiles', 'Glass cullet', 'Sawdust sacks', 'Broken paving blocks', 'Chairs with loose joints', 'Ceramic process scrap', 'Surplus stage props'];
  details text[]:=ARRAY['Separated after a local event; no plastic ties.', 'Dry, baled and stored under cover.', 'Kitchen-origin only; collected in sealed cans.', 'Clean, dry workshop remnants packed by colour.', 'Empty, rinsed and sorted by polymer.', 'Dry paper stock bundled for pickup.', 'Unpowered equipment; no loose batteries.', 'Workshop offcuts sorted by alloy and size.', 'Sorted clear glass packed in rigid crates.', 'Untreated timber; kept dry under cover.', 'Sorted construction surplus with no mixed debris.', 'Needs inspection and repair; not sold as working.', 'Single-process mineral residue; composition sheet available for review.', 'Reusable event stock; inspect condition at pickup.'];
  places text[]:=ARRAY['Kukatpally','Jeedimetla','Balanagar','Miyapur','Uppal','Nacharam','Gachibowli','LB Nagar','Secunderabad','Kondapur','Begumpet','Kompally','Malkajgiri','Tarnaka'];
  firsts text[]:=ARRAY['Ananya','Ravi','Meera','Arjun','Kavya','Sai','Neha','Imran','Farah','Rahul','Sravani','Vikram','Padma'];
  lasts text[]:=ARRAY['Reddy','Rao','Kumar','Sharma','Patel'];
  prices int[]:=ARRAY[5,7,32,19,24,12,50,33,9,16,4,20,3,15]; names text[]:='{}';
BEGIN
  PERFORM pg_advisory_xact_lock(740308);
  IF EXISTS(SELECT 1 FROM rl_workspace WHERE scope=-308) THEN
    IF NOT EXISTS(SELECT 1 FROM rl_workspace WHERE scope=-308 AND meta->>'catalog'='hyderabad14-v1') THEN RAISE EXCEPTION 'Scope occupied'; END IF;
    RETURN;
  END IF;
  base:=nextval('rl_block');
  INSERT INTO rl_workspace(scope,meta) VALUES(-308,'{"catalog":"hyderabad14-v1"}');
  FOR i IN 1..65 LOOP
    role:=CASE WHEN i<=30 THEN 'Household' WHEN i<=55 THEN 'Industry' ELSE 'Collector' END;
    loc:=places[1+(i-1)%14]||', Hyderabad'; n:=firsts[1+(i-1)%13]||' '||lasts[1+(i-1)/13];
    IF role='Industry' THEN n:=n||' · '||places[1+(i-1)%14]||' Materials'; ELSIF role='Collector' THEN n:=n||' · Local Collections'; END IF;
    names:=array_append(names,n);
    INSERT INTO rl_person(id,body) VALUES(base+i,jsonb_build_object('id',base+i,'email','demo'||i||'@catalog14.example.invalid','name','DEMO • '||n,'role',role,'location',loc,'demoFixture','hyderabad14-v1','practiceGroup',-308,'password',null));
  END LOOP;
  FOR i IN 1..170 LOOP
    t:=CASE WHEN i<=100 THEN 0 WHEN i<=160 THEN 1 ELSE 2 END;
    k:=1+(CASE WHEN t=0 THEN i-1 WHEN t=1 THEN i-101 ELSE i-161 END)%14;
    who:=CASE WHEN t=0 THEN 1+(i-1)%55 WHEN t=1 THEN 31+(i-101)%25 ELSE 56+i-161 END;
    rid:=base+65+i; loc:=places[1+(who-1)%14]||', Hyderabad';
    INSERT INTO rl_record(id,scope,kind,body) VALUES(rid,-308,(ARRAY['supplies','demands','trips'])[1+t],
      jsonb_build_object('id',rid,'owner',base+who,'name','DEMO • '||names[who],'scope',-308,'demo',true,'region','HYD','catalog','hyderabad14-v1','sellerRole',CASE WHEN who<=30 THEN 'Household' WHEN who<=55 THEN 'Industry' ELSE 'Collector' END,'location',loc)
      || CASE WHEN t=2 THEN jsonb_build_object('origin',places[1+(i-161)%14]||', Hyderabad','capacity',300+(i-161)*20,'originalCapacity',300+(i-161)*20,'cost',220+(i-161)*12,'km',4+(i-161))
      ELSE jsonb_build_object('material',cat[k],'kg',10+(i*13)%85,'originalKg',10+(i*13)%85,'price',prices[k]+CASE WHEN t=1 THEN 9 ELSE i%4 END,'image','category'||k,'description',CASE WHEN t=1 THEN 'Seeking '||lower(titles[k])||' for a scheduled Hyderabad collection. ' ELSE '' END||details[k])
      || CASE WHEN t=0 THEN jsonb_build_object('listingTitle',titles[k+14*((i-1)/14%2)],'quality','Sorted','cadence','Once','intent','Sell') ELSE jsonb_build_object('minQuality','Any','recovery','Auto','localOnly',false) END END);
  END LOOP;
END $seed$;
