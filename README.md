# ReLoop — Circular Economy Marketplace & Logistics Platform

**Live Production App:** https://reloop-yugmora26.serverpod.space/  
**Live API Endpoint:** https://reloop-yugmora26.api.serverpod.space/  
**Repository:** https://github.com/arevanthsrisai/ReLoop.git  
**Release:** `v1.0.0` (YUGMORA '26 · Sustainability Tech ST-02)

ReLoop connects **Households**, **Collectors**, **Industries**, and **Transporters** in a unified circular economy ecosystem—combining AI-assisted material identification and insights, transparent provenance, multi-party matching, collector aggregation, freight negotiation, QR-verified handovers, and confirmed recovery impact tracking.

---

## Architecture

```text
Flutter Web (reloop_flutter)
  └─ Generated Dart Client (reloop_client)
       └─ Serverpod Cloud RPC (/market/exchange) & Image Endpoint (/lot-image)
            ├─ Groq Vision & AI Image Insights (qwen/qwen3.8-27b)
            ├─ OpenStreetMap / Nominatim Geocoding & OpenRouteService Road Routing
            └─ Neon PostgreSQL (neondb.public: rl_person, rl_record, rl_allocation,
                                rl_workspace, rl_audit, rl_image, rl_geo_cache,
                                reloop_recovery, reloop_freight views)
```

### Key Modules
- **`reloop_server/lib/src/`**
  - `market.dart` & `market_endpoint.dart`: Core marketplace RPC, 14 material categories, `priceGuide`, `matchBuyers`, `proposeSale`, `collectorOpportunities`, `acceptOpportunity`, and profile persistence.
  - `vision.dart` & `photo.dart`: Groq Vision (`qwen/qwen3.8-27b`) multi-photo scanning (up to 50 MB chunked upload), persistent image storage (`rl_image` + `/lot-image`), and controlled **AI Image Insights** with 7 predefined question chips and response caching.
  - `freight.dart` & `fleet.dart`: Dedicated **Transporter** role, vehicle/capacity/pricing profiles, universal freight workflows (`Buyer pickup`, `Seller delivery`, `ReLoop` freight), multi-stop pickups, competing transporter quotes, and cost breakdowns.
  - `handover.dart`: One-time QR pickup and delivery handover receipts with custody verification.
  - `recurring.dart` & `hubs.dart`: Recurring industrial material profiles, mutual partnerships, and collector aggregation batches.
  - `recovery.dart` & `geo.dart`: Confirmed recovery ledger (`reloop_recovery`), role-specific impact metrics, US EPA WARM v16 recycling proxy estimates (PET/HDPE), and OpenStreetMap/OpenRouteService geocoding & road routing with `rl_geo_cache`.
- **`reloop_flutter/lib/`**
  - `main.dart`, `discover.dart`, `listing_detail.dart`: Role-based navigation, rich material listings with AI-detected vs. supplier-confirmed vs. unknown provenance, expandable photo previews, and interactive AI Image Insights.
  - `workflows.dart`, `freight.dart`, `handover.dart`, `circularity.dart`: Match explanations, proposals/counteroffers, freight negotiation, visual transaction timelines with next-action indicators, QR handovers, and material passports.
  - `collector.dart`, `recurring.dart`, `location.dart`, `profile.dart`, `demo_guide.dart`, `brand.dart`: Collector aggregation, recurring partnerships, interactive `flutter_map` discovery & route maps, profile management, contextual demo walkthroughs, and Light/Dark themes.

---

## Demonstration Accounts

All eight demonstration accounts share password **`12345678`** and operate in the live shared marketplace (`scope = 0`) with immediate sign-in (no email verification blocker):

| Role | Email | Display Name | Location |
|---|---|---|---|
| Household | `householdtest1@mail.com` | Ananya Reddy (Demo Household 1) | Kukatpally, Hyderabad |
| Household | `householdtest2@mail.com` | Vikram Rao (Demo Household 2) | Gachibowli, Hyderabad |
| Collector | `collectortest1@mail.com` | Green Lane Collections (Demo Collector 1) | Moosapet, Hyderabad |
| Collector | `collectortest2@mail.com` | Musi Materials Co-op (Demo Collector 2) | Uppal, Hyderabad |
| Industry | `industrytest1@mail.com` | Deccan Polymer Recyclers (Demo Industry 1) | Jeedimetla, Hyderabad |
| Industry | `industrytest2@mail.com` | Telangana Fibre & Metal Works (Demo Industry 2) | Nacharam, Hyderabad |
| Transporter | `transportertest1@mail.com` | Bala Cargo Logistics (Demo Transporter 1) | Balanagar, Hyderabad |
| Transporter | `transportertest2@mail.com` | Kiran Heavy Freight (Demo Transporter 2) | Secunderabad, Hyderabad |

---

## Technology Stack

- **Frontend:** Flutter Web (Material 3, Light/Dark themes, `flutter_map`, `latlong2`, `qr_flutter`, `mobile_scanner`)
- **Backend:** Dart & Serverpod (`reloop_server`, `reloop_client`)
- **Database:** Neon Serverless PostgreSQL (`neondb`)
- **AI Vision & Insights:** Groq API (`qwen/qwen3.8-27b`)
- **Maps & Routing:** OpenStreetMap / Nominatim + OpenRouteService
- **Hosting:** Serverpod Cloud (`reloop-yugmora26`)

---

## Local Setup & Verification

1. **Configure environment:**
   - Copy `reloop_server/.env.example` to `reloop_server/.env` and fill in your Neon PostgreSQL, Groq, and OpenRouteService credentials (never commit `.env` or `config/passwords.yaml`).
2. **Install dependencies:**
   ```bash
   cd reloop_server && dart pub get
   cd ../reloop_client && dart pub get
   cd ../reloop_flutter && flutter pub get
   ```
3. **Run static analysis & tests:**
   ```bash
   dart analyze reloop_server && (cd reloop_server && dart test -r compact)
   dart analyze reloop_client
   (cd reloop_flutter && flutter analyze && flutter test -r compact)
   ```
4. **Build & deploy to Serverpod Cloud:**
   ```bash
   cd reloop_flutter
   flutter build web --release --no-wasm-dry-run --dart-define=API_URL=https://reloop-yugmora26.api.serverpod.space/
   rm -rf ../reloop_server/web/app/* && cp -R build/web/. ../reloop_server/web/app/
   cd ../reloop_server
   scloud deploy --await
   ```
