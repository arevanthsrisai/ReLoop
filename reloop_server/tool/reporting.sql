CREATE OR REPLACE VIEW public.reloop_market_totals WITH (security_invoker = true) AS
SELECT (SELECT count(*)::int FROM public.rl_person) AS accounts,
 (count(*) FILTER (WHERE kind='supplies'))::int AS supply_records,
 (count(*) FILTER (WHERE kind='demands'))::int AS demand_records,
 (count(*) FILTER (WHERE kind='trips'))::int AS transport_records,
 (count(*) FILTER (WHERE kind='offers'))::int AS bids,
 (count(*) FILTER (WHERE kind='orders'))::int AS orders,
 count(*) FILTER (WHERE kind='orders' AND status='Delivered') AS delivered_orders
FROM public.rl_record HAVING (SELECT enabled FROM public.rl_control WHERE id=1)
UNION ALL
SELECT jsonb_array_length(data->'users') AS accounts,
       jsonb_array_length(data->'supplies') AS supply_records,
       jsonb_array_length(data->'demands') AS demand_records,
       jsonb_array_length(data->'trips') AS transport_records,
       coalesce(jsonb_array_length(data->'offers'),0) AS bids,
       jsonb_array_length(data->'orders') AS orders,
       (SELECT count(*) FROM jsonb_array_elements(data->'orders') o WHERE o->>'status'='Delivered') AS delivered_orders
FROM public.loop_state WHERE id=1 AND NOT (SELECT enabled FROM public.rl_control WHERE id=1);
