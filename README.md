# ReLoop | YUGMORA ’26 · Sustainability Tech ST-02

[Open the public Flutter demo](https://reloop-yugmora26.serverpod.space/)

A household has 10 kg of PET; a factory needs 100 kg. ReLoop combines smaller lots, compares pickup options and records the chain of custody from reservation through confirmed recovery. Prices are in INR, weight is in whole kilograms, and scenarios are simulations rather than verified environmental outcomes.

## Architecture and data ownership

```text
Flutter Web → generated Dart client → Serverpod Cloud /market/exchange
                                         ├─ authenticated scan → NVIDIA → local decision forest
                                         └─ marketplace → TLS PostgreSQL pool → Neon
```

- `reloop_flutter/lib`: responsive role-based workspace, material search, listing forms, logistics, orders and impact. `reloop_client` contains generated bindings and a lifecycle check.
- `reloop_server/lib/src/market_endpoint.dart` exposes one Serverpod RPC. The server validates the action and JSON payload in `market.dart`, resolves the hashed session and chooses the scope. The client cannot assign an owner or override the role on a profile edit. Household and Commercial supply. Industry, Recycler, Manufacturer, Repairer and Aggregator procure. Transporter, Municipal, Collector and Aggregator post routes. All roles can offer material. Only the receiving buyer can confirm recovery, once.
- **Storage:** use `neondb.public` on the branch connected to the Cloud PGHOST. `rl_control.enabled` selects the active store. False uses `loop_state` row 1; true uses indexed `rl_person` and `rl_record` rows, `rl_workspace`, `rl_allocation`, `rl_audit` and the existing `reloop_recovery` ledger. Keep authentication bodies, order codes and session hashes private. Never export the source document for debugging.
- **Write boundary:** the server resolves the account, locks only the relevant workspace, loads its records, applies the same business rules and persists changed rows, allocation weights, audit metadata and recovery together. Profiles use compare-and-swap. The sequence grants distinct ID blocks, so gaps are expected. Scopes: 0 live, −26 judging, positive private PET, −1000 minus account ID for private Hyderabad. Operator-assigned rehearsal groups −999 through −100 use normal permissions and codes without mixing simulated trades into live totals. Never accept a group from a registration payload.

### Migrate and verify

Create the empty legacy table as below. On a **fresh** database initialize row 1 with `INSERT INTO public.loop_state VALUES (1, '{"next":1,"users":[],"supplies":[],"demands":[],"orders":[],"trips":[]}') ON CONFLICT DO NOTHING;`. As owner, run `reloop_server/tool/recovery.sql`, then `workspaces.sql` once, then `reporting.sql`. Do not recreate tables on an upgraded database. The first backfill is inactive. Compare every account and record body, reference and allocation sum against the source; verify the ledger. Deploy a compatible dual-reader server before calling `SELECT public.rl_backfill(true)` in a transaction; check parity again before committing. This freezes legacy writes. Never seed an active deployment from `tool/seed.py`.

```sql
SELECT current_database(),current_schema(),enabled FROM public.rl_control;
SELECT * FROM public.reloop_market_totals; -- historical and demo included
SELECT scope,kind,count(*),sum(kg) FROM public.rl_record GROUP BY scope,kind;
SELECT count(*) AS mismatches FROM public.rl_record r WHERE kind='orders'
AND kg IS DISTINCT FROM (SELECT sum(a.kg) FROM public.rl_allocation a WHERE a.order_id=r.id);
SELECT count(*) AS missing_recovery FROM public.rl_record r LEFT JOIN public.reloop_recovery z
 ON z.order_id=r.id AND z.scope=r.scope AND z.kg=r.kg AND z.method=r.body->>'method'
 WHERE r.kind='orders' AND r.body ? 'recoveredAt' AND z.order_id IS NULL;
```

## Decisions and safeguards

1. **Quote:** filter open lots by material, budget, scope and practice round. Exclude self-trades outside practice. Enforce the minimum grade and optional same-city requirement. Lower rank cost wins: 0.40 for mismatch with preferred recovery, 0.10 per step down the reuse → repair → refurbishment → remanufacture → recycling → disposal hierarchy, 0.06 per grade below Ready, 0.15 across cities and 0.35 × ask/cap. Break ties by larger lot then ID. Take only the requested weight. A partial booking requires the current outstanding quantity; the rest stays open. Compatible unreserved requests from the same buyer can be consolidated. Refresh after a price or allocation change.
2. **Transport:** filter peer routes by destination and capacity. Buyer pickup uses an editable estimate; a single qualifying lot can use its seller’s delivery quote. A common hub within one city counts as one pickup stop. The separate-trip baseline assumes ₹180 per stop.
3. **Optimisation:** the comparison score is 35% unspent budget after material and freight (floor zero), 30% fraction of requested weight available, 20% logistics and 15% carrier history. Logistics combines 60% baseline/(baseline + cost) and 40% detour factor `10/(10 + km)` (neutral 0.5 for direct modes). History is `(delivered + 1)/(assigned + 2)` in this workspace. These estimates are not a route solver, verified reliability or a material assay.
4. **Negotiation:** submit a quantity, per-kg bid and buyer pickup estimate. A seller can decline, shortlist, accept or counter. Only the buyer can accept the counter. Agreement reserves the lot once; other active bids against the changed lot expire. Edits can reduce stock; list additional inventory separately. Weekly/monthly lots require explicit renewal when due, never automatic creation of unconfirmed inventory.
5. **Traceability:** only the assigned carrier confirms collection and the order owner confirms delivery. The order and its allocation lines form the passport. Delivered weight is summed from terminal orders, not incremented by retries. Pickup and delivery are account confirmations, not independent physical evidence.

6. **Collection:** Aggregator/Municipal accounts schedule a batch; suppliers attach their own open lots. Capacity includes outstanding reservations. Target, positive gross value after handling and at least one potential buyer gate availability, not guaranteed offtake. Handling estimates are rounded per allocated weight. Fuel = entered detour km ÷ km/L (default 12); carrier outlay = rounded litres × fuel price (default ₹95/L, rounded after multiplication) plus overhead. The optional 2.64 kg CO₂/L diesel scenario is illustrative tailpipe only, not measured vehicle emissions. No verified road routing or lifecycle netting.
7. **Exceptions:** new live handoffs use ten-minute issuer-only codes. Single-source pickup issuer is the supplier; a pooled pickup uses the receiving coordinator. Delivery issuer is the carrier. Roles can overlap on direct routes: this is not independent evidence. Failed pickups can be rescheduled; cancellation and lazy expiry release eligible stock once. Disputes freeze the order pending operator review. Partial receipts use largest remainders; original parts stay in the passport. Rejects and disposal do not inflate recovered totals. Notifications are participant-specific snapshots with account-scoped read markers.

## Confirmed recovery and impact

Apply `reloop_server/tool/recovery.sql` with the schema owner **after** creating `loop_state`, before first launch or upgrade. This additive migration checks non-negative inventory and creates the indexed `reloop_recovery` table with a foreign key and one record per order. The server inserts recovery rows in the marketplace transaction, not from the browser. No manual replay of old deliveries: confirmation is required. To inspect recovery by workspace:

```sql
SELECT scope, method, count(*) AS passports, sum(kg) AS recovered_kg
FROM public.reloop_recovery GROUP BY scope,method;
```

Delivered kg measures movement. Recovered kg counts the full order only once, after the buyer records its final method. This is self-reported diversion potential, not measured landfill avoidance. Rate = confirmed recovered / delivered kg. Participation counts distinct account IDs on delivered journeys, not physical individuals. Seller proceeds = allocated kg × unit price where recorded; gross freight excludes buyer pickup. Budget headroom = buyer cap × booked kg − material cost − freight; it can be negative. These are estimates, not payouts or net profit after operating costs.

For **recycling only**, [US EPA WARM v16, Containers, Packaging and Non-Durable Goods, Exhibit 5-3](https://www.epa.gov/system/files/documents/2023-12/warm_containers_packaging_and_non-durable_goods_materials_v16_dec.pdf) gives landfill minus recycling in metric tonnes CO₂e per US short ton: PET 0.02 − (−1.04) = 1.06; HDPE 0.02 − (−0.76) = 0.78. Multiply kg by that difference × 1000 / 907.18474. The dashboard reports covered weight separately. Other materials and methods have no estimate. These US scenarios are proxies, not India-specific measurements or credits. Detours and quotes are supplied by participants; the calculation does not model local vehicle emissions.

## Shared judging workspace
The dedicated demo logins are restricted on the server to one simulated market. The designated household opens there by default; Live switches to real data. Household → incoming offers, history and buyer opportunities. Industry → Demand → 100 kg PET → Match suppliers → accept a quote. Transport → Orders → confirm pickup. Industry → confirm delivery. Record final recovery on the delivered order. Impact shows a simulated passport. Do not mix these numbers with real results. Listing artwork is illustrative.

Choose Hyderabad demo on an unlocked account to practise all steps privately. Its workspace is keyed by account and seeded once on first access. The shared Hyderabad extension is also applied once at sign-in for the designated household or a locked judging account. It never resets the original PET circuit.

The transaction-safe, one-time seed in reloop_server/tool/seed.py requires DEMO_OWNER, DEMO_PASSWORD and NEON_URL in the process environment. It refuses existing demo email collisions. Re-running never resets credentials or consumed inventory. Only configure NVIDIA_VERIFIED_VISION_MODEL after a successful independent image test. Images are decoded, stripped of metadata and JPEG-compressed. Hosted requests have a six-second timeout within a 15-second inference budget. Transient 500/502/503/504 errors permit one retry per provider after alternatives. A separate compatible HTTPS endpoint requires server-only VISION_FALLBACK_URL, VISION_FALLBACK_MODEL and VISION_FALLBACK_KEY plus opt-in on the listing form. No hosted recognition is guaranteed. If none responds, the embedded classifier and editable form remain available.

## Judge walkthrough
1. Register with a test email and password. Use **PET demo** for private data and access to all three roles. Live posts remain separate.
2. Under Supply → List material, try a clear bottle photo. Check the resin code yourself: NVIDIA Nemotron suggests a material, probable subtype, condition, recovery methods, title and description. Confirm or correct the fields; an image cannot establish polymer chemistry. Suggestions are editable. Use manual entry if inference fails. Post an unrelated material to keep the PET example intact.
3. Demand → Match suppliers. The 100 kg PET order draws on 10, 20, 15, 30 and 25 kg. The private PET walkthrough reserves all five lots as one shipment. Other procurement can be partial. Quotes require destination city and capacity; detours are reported by carriers, not GPS measurements.
4. Compare the ₹380 and ₹550 quotes. Accept the shared van. Orders → Confirm pickup → Confirm delivery. Impact shows the passport and 100 kg delivered. Five assumed ₹180 pickups minus ₹380 yields ₹520 **estimated** savings. This is not a measured emissions reduction or a payment. Replay in private practice after delivery for a fresh round with new IDs; history remains. Never reset shared inventory during judging.

## Running and verification
- Run `dart pub get` in reloop_server and reloop_client, `flutter pub get` in reloop_flutter. Run `serverpod generate` in reloop_server after endpoint changes.
- On a fresh PostgreSQL database named neondb create `CREATE TABLE loop_state (id integer PRIMARY KEY, data jsonb NOT NULL);` and grant reloop_app SELECT, INSERT, UPDATE on it. Provide PGHOST and PGPASSWORD via server environment with verified TLS. Never commit passwords. Use development.nvidiaApiKey in the Git-ignored config/passwords.yaml locally and NVIDIA_API_KEY as an encrypted Serverpod Cloud secret. A signed-in scan sends one image to nvidia/nemotron-3.5-super-vl-120b-a12b via NVIDIA’s hosted chat completions endpoint. The image is not stored in the marketplace. Manual entry works without the service. When NVIDIA is unavailable, a small Serverpod-side decision forest suggests a broad category and recovery tip. It does not infer resin codes, subtype or condition. Review all suggestions.

### Backup classifier
Trained offline on Gary Thung and Mindy Yang’s TrashNet dataset (github.com/garythung/trashnet, dataset-resized.zip; see tools/TrashNet-LICENSE). Run `uv run --no-project --with scikit-learn --with pillow tools/train.py DATASET_DIR` from the repo root to regenerate the compiled model. No Python service is required. The training split excludes photo numbers congruent to 1 modulo 5. Set TRASHNET_TEST_DIR to the flattened JPEG directory and run `dart test test/classifier_test.dart` in reloop_server to check the Dart classifier. On 50 held-out single-item photos, it suggested 26 categories, 25 correct, and abstained on 24. This is not a field accuracy estimate.
- Run `dart run bin/main.dart` in reloop_server. Run `flutter run -d chrome --dart-define=API_URL=http://localhost:8080/` in reloop_flutter. Run `flutter test` there. From reloop_client, `dart run bin/check.dart http://localhost:8080/` creates an isolated QA account and exercises the transaction lifecycle.
- Release: `flutter build web --release --dart-define=API_URL=https://reloop-yugmora26.api.serverpod.space/` then copy build/web contents into reloop_server/web/app and run `scloud deploy` from reloop_server. Set PGPASSWORD as an encrypted Cloud secret.

### Scanner and database regression checks

Use `dart run tool/evaluate.dart` with the same TRASHNET_TEST_DIR. `tools/validate_classifier.py` checks forest provenance and grouped validation (scikit-learn 1.10.0, Pillow 13.0.0). Excluding two exact training duplicates, 246/268 suggestions were correct among 478 material images (210 abstentions); 3/28 additional trash controls received a suggestion. This is within-corpus, not independent field validation. Local decisions and thresholds are unchanged. Remote attempts have a 6 s limit and 15 s overall budget, circuit cooldown and one bounded transient retry. NVIDIA_VERIFIED_VISION_MODEL must name a tested multimodal model. A separate HTTPS VISION_FALLBACK_URL, VISION_FALLBACK_MODEL and VISION_FALLBACK_KEY also require per-request consent; no third-party upload is enabled in the UI.

On an isolated disposable PostgreSQL instance only, migrate and activate as above, then set PGHOST=127.0.0.1, PGPORT and PGPASSWORD in the server process and run `dart run tool/workspace_check.dart`. This creates ten test accounts and checks a concurrent 8-request booking race, handoffs, partial receipt, reporting, isolation and revocation. TLS verification is disabled only for literal loopback.

### Verification and rollback
Run `dart analyze` and `dart test -r expanded` in `reloop_server`, `dart analyze` in `reloop_client`, then `flutter analyze` and `flutter test -r expanded` in `reloop_flutter`. Use `scloud deploy --wet-run --show-files` to exclude credentials, `scloud deploy --await` then `scloud status live`. Check the served JS digest against the release and run the lifecycle check. Before activation, redeploy the prior bundle and matching server revision if needed. After activation do **not** toggle the flag or run the old server against stale data. Stop writers, back up, rehearse `tool/rollback_workspaces.sql` as owner (defaults to ROLLBACK), require both parity flags and zero missing records. Only after review commit the reconstruction and use a server that understands the newer order, group and session fields. Retain the relational tables and ledger. A later reactivation requires reconciling ID ranges and replaying newer writes; the original migration deliberately refuses reused ranges. Never restore a demo fixture over live data.

## Evaluation limits
This is an incremental migration, not full normalization. Record bodies remain JSONB; one workspace still serializes its own mutations, including all real marketplace writes. Pagination is client-side. Organizations, notifications, custody and passports are not independent tables. No QR/photo proof, dispute adjudication, multilingual UI or independently verified diversion. Enter city names only, never addresses or contact details in public text. Refresh to see other accounts’ changes. Session hashes persist in Neon; the client holds the bearer token in memory for at most 24 hours; sign in again after reload. Valuation uses average active asking prices, not a guaranteed sale price. Maps open a city search, not tracked addresses. No Gnani voice integration or verified hosted alternative is supplied. No email verification, payments or password reset. Alerts are derived on refresh, not push messages. Use test data only.
