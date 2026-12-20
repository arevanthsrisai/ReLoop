-- After workspaces.sql (Postgres 15+). No new kinds, table changes or grants.
-- Rollback: drop these views in reverse order. Preserve all source rows.
BEGIN;
SET LOCAL lock_timeout = '5s';
CREATE OR REPLACE VIEW public.reloop_transporters WITH (security_invoker=true) AS
SELECT id, body->>'name' AS name, body->>'location' AS location,
       body->>'vehicle' AS vehicle, (body->>'vehicleCapacity')::int AS capacity_kg,
       (body->>'volume')::int AS litres, (body->>'radius')::int AS radius_km,
       body->'materials' AS materials, body->>'pricing' AS pricing,
       (body->>'rate')::int AS rate, (body->>'available')::boolean AS available,
       coalesce((body->>'judgingOnly')::boolean,false) AS judging_only
FROM public.rl_person WHERE body->>'role'='Transporter';

CREATE OR REPLACE VIEW public.reloop_freight WITH (security_invoker=true) AS
SELECT scope, id, owner_id, status, material, kg, (body->>'volume')::int AS litres,
       (body->>'revision')::int AS revision, (body->>'buyerId')::bigint AS buyer_id,
       (body->>'demandId')::bigint AS demand_id, body->>'deliveryMethod' AS delivery_method,
       body->>'payer' AS payer, (body->>'cost')::int AS cost,
       (body->>'carrier')::bigint AS carrier_id, (body->>'km')::numeric AS km,
       body->'approved' AS approved, body->'parts' AS parts, body->'quotes' AS quotes,
       (body->>'orderId')::bigint AS order_id
FROM public.rl_record WHERE kind='offers' AND body @> '{"freight":true}';

CREATE OR REPLACE VIEW public.reloop_freight_quotes WITH (security_invoker=true) AS
SELECT scope, id AS request_id, revision, (q->>'carrier')::bigint AS carrier_id,
       q->>'name' AS name, (q->>'cost')::int AS cost
FROM public.reloop_freight CROSS JOIN LATERAL jsonb_array_elements(quotes) q;

CREATE OR REPLACE VIEW public.reloop_freight_trips WITH (security_invoker=true) AS
SELECT f.scope, f.id AS request_id, f.order_id, f.delivery_method, f.payer,
       (o.body->>'carrier')::bigint AS carrier_id, f.km, f.cost AS agreed_cost, f.kg, o.status,
       o.body->>'acceptedAt' AS accepted_at, o.body->>'collectedAt' AS collected_at,
       o.body->>'deliveredAt' AS delivered_at
FROM public.reloop_freight f JOIN public.rl_record o
  ON o.scope=f.scope AND o.kind='orders' AND o.id=f.order_id
WHERE f.status='Confirmed';
COMMIT;
