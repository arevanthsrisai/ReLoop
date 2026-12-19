CREATE VIEW public.reloop_market_totals WITH (security_invoker = true) AS
SELECT jsonb_array_length(data->'users') AS accounts,
       jsonb_array_length(data->'supplies') AS supply_records,
       jsonb_array_length(data->'demands') AS demand_records,
       jsonb_array_length(data->'trips') AS transport_records,
       coalesce(jsonb_array_length(data->'offers'),0) AS bids,
       jsonb_array_length(data->'orders') AS orders,
       (SELECT count(*) FROM jsonb_array_elements(data->'orders') o WHERE o->>'status'='Delivered') AS delivered_orders
FROM public.loop_state WHERE id=1;
