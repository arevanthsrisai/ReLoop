-- Additive location cache and Hyderabad demo coordinate enrichment.
CREATE TABLE IF NOT EXISTS public.rl_geo_cache (
  cache_key TEXT PRIMARY KEY,
  payload JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.rl_geo_cache TO reloop_app;

DO $geo$
DECLARE
  areas text[] := ARRAY['Kukatpally','Jeedimetla','Balanagar','Miyapur','Uppal','Nacharam','Gachibowli','LB Nagar','Secunderabad','Kondapur','Begumpet','Kompally','Malkajgiri','Tarnaka','Moosapet'];
  lats double precision[] := ARRAY[17.4849,17.5150,17.4694,17.4968,17.4018,17.4328,17.4401,17.3457,17.4399,17.4622,17.4447,17.5356,17.4508,17.4281,17.4682];
  lngs double precision[] := ARRAY[78.4138,78.4580,78.4480,78.3614,78.5602,78.5522,78.3489,78.5522,78.4983,78.3568,78.4664,78.4856,78.5260,78.5326,78.4265];
  pins text[] := ARRAY['500072','500055','500037','500049','500039','500076','500032','500074','500003','500084','500016','500014','500047','500017','500018'];
  i int;
BEGIN
  FOR i IN 1..15 LOOP
    UPDATE public.rl_person
    SET body = body || jsonb_build_object(
      'geo', jsonb_build_object(
        'lat', lats[i] + ((id % 7) - 3) * 0.0012,
        'lng', lngs[i] + ((id % 5) - 2) * 0.0012,
        'locality', areas[i],
        'city', 'Hyderabad',
        'state', 'Telangana',
        'pinCode', pins[i]
      )
    )
    WHERE body->>'demoFixture' = 'hyderabad14-v1'
      AND (body->>'location') ILIKE areas[i] || '%'
      AND NOT (body ? 'geo');

    UPDATE public.rl_record
    SET body = body || jsonb_build_object(
      'geo', jsonb_build_object(
        'lat', lats[i] + ((id % 9) - 4) * 0.0011,
        'lng', lngs[i] + ((id % 7) - 3) * 0.0011,
        'locality', areas[i],
        'city', 'Hyderabad',
        'state', 'Telangana',
        'pinCode', pins[i]
      )
    )
    WHERE scope = -308
      AND body->>'catalog' = 'hyderabad14-v1'
      AND (body->>'location') ILIKE areas[i] || '%'
      AND NOT (body ? 'geo');
  END LOOP;
END $geo$;
