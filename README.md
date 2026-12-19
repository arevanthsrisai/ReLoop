# ReLoop | YUGMORA ’26 · ST-02

ReLoop pools small recyclable lots to fill an industrial order and compares shared transport against separate pickups. Flutter Web uses the generated Serverpod client. Serverpod runs on Serverpod Cloud, with a restricted PostgreSQL role on Neon.

## Shared judging workspace
The dedicated demo logins are restricted on the server to one simulated market. The designated household opens there by default; Live switches to real data. Household → incoming offers, history and buyer opportunities. Industry → Demand → 100 kg PET → Match suppliers → accept a quote. Transport → Orders → confirm pickup. Industry → confirm delivery. Impact shows a simulated passport. Do not mix these numbers with real results. Listing artwork is illustrative.

The transaction-safe, one-time seed in reloop_server/tool/seed.py requires DEMO_OWNER, DEMO_PASSWORD and NEON_URL in the process environment. It refuses existing demo email collisions. Re-running never resets credentials or consumed inventory. Only configure NVIDIA_VERIFIED_VISION_MODEL after a successful independent image test. Each enabled hosted model has at most two requests with 12-second timeouts. If none responds, the embedded classifier and editable form remain available.

## Judge walkthrough
1. Register with a test email and password. Use **PET demo** for private data and access to all three roles. Live posts remain separate.
2. Under Supply → List material, try a clear bottle photo. Check the resin code yourself: NVIDIA Nemotron suggests a material, probable subtype, condition, recovery methods, title and description. Confirm or correct the fields; an image cannot establish polymer chemistry. Suggestions are editable. Use manual entry if inference fails. Post an unrelated material to keep the PET example intact.
3. Demand → Match suppliers. The 100 kg PET order draws on 10, 20, 15, 30 and 25 kg. Matching enforces material and buyer budget, then selects lowest asking price and larger lots first. Only full orders can be booked. Quotes require destination city and capacity; detours are reported by carriers, not GPS measurements.
4. Compare the ₹380 and ₹550 quotes. Accept the shared van. Orders → Confirm pickup → Confirm delivery. Impact shows the passport and 100 kg delivered. Five assumed ₹180 pickups minus ₹380 yields ₹520 **estimated** savings. This is not a measured emissions reduction or a payment.

## Running and verification
- Run `dart pub get` in reloop_server and reloop_client, `flutter pub get` in reloop_flutter. Run `serverpod generate` in reloop_server after endpoint changes.
- On a fresh PostgreSQL database named neondb create `CREATE TABLE loop_state (id integer PRIMARY KEY, data jsonb NOT NULL);` and grant reloop_app SELECT, INSERT, UPDATE on it. Provide PGHOST and PGPASSWORD via server environment with verified TLS. Never commit passwords. Use development.nvidiaApiKey in the Git-ignored config/passwords.yaml locally and NVIDIA_API_KEY as an encrypted Serverpod Cloud secret. A signed-in scan sends one image to nvidia/nemotron-3.5-super-vl-120b-a12b via NVIDIA’s hosted chat completions endpoint. The image is not stored in the marketplace. Manual entry works without the service. When NVIDIA is unavailable, a small Serverpod-side decision forest suggests a broad category and recovery tip. It does not infer resin codes, subtype or condition. Review all suggestions.

### Backup classifier
Trained offline on Gary Thung and Mindy Yang’s TrashNet dataset (github.com/garythung/trashnet, dataset-resized.zip; see tools/TrashNet-LICENSE). Run `uv run --no-project --with scikit-learn --with pillow tools/train.py DATASET_DIR` from the repo root to regenerate the compiled model. No Python service is required. The training split excludes photo numbers congruent to 1 modulo 5. Set TRASHNET_TEST_DIR to the flattened JPEG directory and run `dart test test/classifier_test.dart` in reloop_server to check the Dart classifier. On 50 held-out single-item photos, it suggested 39 categories, 34 correct, and abstained on 11. This is not a field accuracy estimate.
- Run `dart run bin/main.dart` in reloop_server. Run `flutter run -d chrome --dart-define=API_URL=http://localhost:8080/` in reloop_flutter. Run `flutter test` there. From reloop_client, `dart run bin/check.dart http://localhost:8080/` creates an isolated QA account and exercises the transaction lifecycle.
- Release: `flutter build web --release --dart-define=API_URL=https://reloop-yugmora26.api.serverpod.space/` then copy build/web contents into reloop_server/web/app and run `scloud deploy` from reloop_server. Set PGPASSWORD as an encrypted Cloud secret.

## Prototype limits
One locked JSONB row serializes marketplace transactions for the demo, not high-volume use. Refresh to see other accounts’ changes. Sessions last up to 24 hours in memory; sign in again after reload. No email verification, payments or recovery flow. Use test data only.
