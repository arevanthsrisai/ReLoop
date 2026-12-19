# ReLoop | YUGMORA ’26 · Sustainability Tech ST-02

[Open the public Flutter demo](https://reloop-yugmora26.serverpod.space/)

A household has 10 kg of PET; a factory needs 100 kg. ReLoop combines smaller lots, compares pickup options and records the chain of custody from reservation to delivery. Prices are in INR, weight is in whole kilograms, and scenarios are simulations rather than verified environmental outcomes.

## Architecture and data ownership

```text
Flutter Web → generated Dart client → Serverpod Cloud /market/exchange
                                         ├─ authenticated scan → NVIDIA → local decision forest
                                         └─ marketplace → TLS PostgreSQL pool → Neon
```

- `reloop_flutter/lib`: responsive role-based workspace, material search, listing forms, logistics, orders and impact. `reloop_client` contains generated bindings and a lifecycle check.
- `reloop_server/lib/src/market_endpoint.dart` exposes one Serverpod RPC. The server validates the action and JSON payload in `market.dart`, resolves the hashed session and chooses the scope. The client cannot assign an owner or override the role on a profile edit. Industry and Recycler procure; Transporter and Collector post routes. All roles can offer material.
- **Where updates appear:** select the branch connected to the Cloud `PGHOST`, database `neondb`, schema `public`, table `loop_state`, row `id=1`. Existing installations store **one JSONB document**, not one SQL row per listing. Refresh the data viewer after a committed change. Do not export the document: it contains private accounts and authentication hashes. For a safe count:

```sql
SELECT current_database(), current_schema(),
       jsonb_array_length(data->'supplies') AS supply_records,
       jsonb_array_length(data->'orders') AS order_records
FROM public.loop_state WHERE id=1;
```

For an easier Neon dashboard, run `reloop_server/tool/reporting.sql` once on a fresh installation after creating the table. `SELECT * FROM public.reloop_market_totals;` reads current aggregate counts with invoker permissions. Counts include historical and simulated records. Live (`0`), shared judging (`-26`) and private practice (account ID) never share an inventory pool. Mutations use a PostgreSQL transaction and `FOR UPDATE`; failures roll back. Snapshot and match read a committed document without taking the writer lock. New document fields are additive; no destructive conversion or Serverpod ORM table replacement is required.

## Decisions and safeguards

1. **Quote:** filter open lots by material, budget, scope and practice round. Exclude self-trades outside practice. Sort by ascending price, then descending quantity. Take up to the remaining requirement from each lot. A preview can show a shortfall; a booking must cover the whole order. Refresh after a price or allocation change.
2. **Transport:** filter peer routes by destination and capacity. Buyer pickup uses an editable estimate; a single qualifying lot can use its seller’s delivery quote. A common hub within one city counts as one pickup stop. The separate-trip baseline assumes ₹180 per stop.
3. **Optimisation:** the comparison score is 35% unspent budget after material and freight (floor zero), 30% fraction of requested weight recoverable, 20% logistics and 15% carrier history. Logistics combines 60% baseline/(baseline + cost) and 40% detour factor `10/(10 + km)` (neutral 0.5 for direct modes). History is `(delivered + 1)/(assigned + 2)` in this workspace. These estimates are not a route solver, verified reliability or a material assay.
4. **Negotiation:** submit a quantity, per-kg bid and buyer pickup estimate. A seller can decline, shortlist, accept or counter. Only the buyer can accept the counter. Agreement reserves the lot once; other active bids against the changed lot expire. Edits can reduce stock; list additional inventory separately. Weekly/monthly lots require explicit renewal when due, never automatic creation of unconfirmed inventory.
5. **Traceability:** only the assigned carrier confirms collection and the order owner confirms delivery. The order and its allocation lines form the passport. Delivered weight is summed from terminal orders, not incremented by retries. Pickup and delivery are account confirmations, not independent physical evidence.

## Shared judging workspace
The dedicated demo logins are restricted on the server to one simulated market. The designated household opens there by default; Live switches to real data. Household → incoming offers, history and buyer opportunities. Industry → Demand → 100 kg PET → Match suppliers → accept a quote. Transport → Orders → confirm pickup. Industry → confirm delivery. Impact shows a simulated passport. Do not mix these numbers with real results. Listing artwork is illustrative.

The transaction-safe, one-time seed in reloop_server/tool/seed.py requires DEMO_OWNER, DEMO_PASSWORD and NEON_URL in the process environment. It refuses existing demo email collisions. Re-running never resets credentials or consumed inventory. Only configure NVIDIA_VERIFIED_VISION_MODEL after a successful independent image test. Images are decoded, stripped of metadata and JPEG-compressed. Hosted requests have a six-second timeout within a 15-second inference budget. Transient 502/503/504 errors permit one retry per provider after alternatives. A separate compatible HTTPS endpoint requires server-only VISION_FALLBACK_URL, VISION_FALLBACK_MODEL and VISION_FALLBACK_KEY plus opt-in on the listing form. No hosted recognition is guaranteed. If none responds, the embedded classifier and editable form remain available.

## Judge walkthrough
1. Register with a test email and password. Use **PET demo** for private data and access to all three roles. Live posts remain separate.
2. Under Supply → List material, try a clear bottle photo. Check the resin code yourself: NVIDIA Nemotron suggests a material, probable subtype, condition, recovery methods, title and description. Confirm or correct the fields; an image cannot establish polymer chemistry. Suggestions are editable. Use manual entry if inference fails. Post an unrelated material to keep the PET example intact.
3. Demand → Match suppliers. The 100 kg PET order draws on 10, 20, 15, 30 and 25 kg. Matching enforces material and buyer budget, then selects lowest asking price and larger lots first. Only full orders can be booked. Quotes require destination city and capacity; detours are reported by carriers, not GPS measurements.
4. Compare the ₹380 and ₹550 quotes. Accept the shared van. Orders → Confirm pickup → Confirm delivery. Impact shows the passport and 100 kg delivered. Five assumed ₹180 pickups minus ₹380 yields ₹520 **estimated** savings. This is not a measured emissions reduction or a payment. Replay in private practice after delivery for a fresh round with new IDs; history remains. Never reset shared inventory during judging.

## Running and verification
- Run `dart pub get` in reloop_server and reloop_client, `flutter pub get` in reloop_flutter. Run `serverpod generate` in reloop_server after endpoint changes.
- On a fresh PostgreSQL database named neondb create `CREATE TABLE loop_state (id integer PRIMARY KEY, data jsonb NOT NULL);` and grant reloop_app SELECT, INSERT, UPDATE on it. Provide PGHOST and PGPASSWORD via server environment with verified TLS. Never commit passwords. Use development.nvidiaApiKey in the Git-ignored config/passwords.yaml locally and NVIDIA_API_KEY as an encrypted Serverpod Cloud secret. A signed-in scan sends one image to nvidia/nemotron-3.5-super-vl-120b-a12b via NVIDIA’s hosted chat completions endpoint. The image is not stored in the marketplace. Manual entry works without the service. When NVIDIA is unavailable, a small Serverpod-side decision forest suggests a broad category and recovery tip. It does not infer resin codes, subtype or condition. Review all suggestions.

### Backup classifier
Trained offline on Gary Thung and Mindy Yang’s TrashNet dataset (github.com/garythung/trashnet, dataset-resized.zip; see tools/TrashNet-LICENSE). Run `uv run --no-project --with scikit-learn --with pillow tools/train.py DATASET_DIR` from the repo root to regenerate the compiled model. No Python service is required. The training split excludes photo numbers congruent to 1 modulo 5. Set TRASHNET_TEST_DIR to the flattened JPEG directory and run `dart test test/classifier_test.dart` in reloop_server to check the Dart classifier. On 50 held-out single-item photos, it suggested 39 categories, 34 correct, and abstained on 11. This is not a field accuracy estimate.
- Run `dart run bin/main.dart` in reloop_server. Run `flutter run -d chrome --dart-define=API_URL=http://localhost:8080/` in reloop_flutter. Run `flutter test` there. From reloop_client, `dart run bin/check.dart http://localhost:8080/` creates an isolated QA account and exercises the transaction lifecycle.
- Release: `flutter build web --release --dart-define=API_URL=https://reloop-yugmora26.api.serverpod.space/` then copy build/web contents into reloop_server/web/app and run `scloud deploy` from reloop_server. Set PGPASSWORD as an encrypted Cloud secret.

## Evaluation limits
One locked JSONB row serializes marketplace transactions for the demo, not high-volume use. Refresh to see other accounts’ changes. Session hashes persist in Neon; the client holds the bearer token in memory for at most 24 hours; sign in again after reload. Valuation uses average active asking prices, not a guaranteed sale price. Maps open a city search, not tracked addresses. No Gnani voice integration or verified hosted alternative is supplied. No email verification, payments or recovery flow. Use test data only.
