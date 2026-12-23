# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Komeet** (called KetoClub until 2026-12-23; the repository, the Dart package, the `KETOCLUB_*` settings and the `X-KetoClub-*` headers keep the old name) is a restaurant menu analysis platform designed to help keto dieters find safe dining options. The app ingests live menus from restaurant delivery platforms, classifies dishes by keto-compatibility, and generates automatic waiter instructions for modifications.

> **Status: Phase 1 and Phase 2 are built and merged, Phase 3 backend
> foundations and hosted classification have landed underneath both, and
> Phase 4 ("Menu Scanning") has its core built.**
> Build-order steps 1–7 of `architecture.md` §16 (models and service
> contracts, the bilingual heuristic engine, Wolt ingestion with a Hive
> cache, the classified menu screen and Waiter Card, the LLM client with its
> router and Settings, and a local FastAPI backend (`backend/`, D11) that
> proxies Wolt for the web build and forwards one chat completion per menu to
> Google Gemini, D12) shipped first. Steps 8–10 landed on top in Phase 2's
> run: the 10bis adapter (`TenBisAdapter`, registered in `di.dart` — 10bis
> links resolve and fetch end to end, not just parse), location and nearby
> search (`LocationService` over `geolocator`, `WoltVenueSearchService`, and
> a real Discovery screen at `venue_search_screen.dart` with a location
> header, search, filter chips and venue cards — `architecture.md` D13,
> amended by D21: the first cards of every list are scored on their own by
> the rule engine, and every score and count covers food only), and
> platform setup (icons, splash, bundle ids, permissions). The same run also
> built a real Saved tab, dish/venue photos, and several Settings features
> (appearance, saved-menus management; a net-carb limit and dietary rule
> toggles were built too and removed by D37)
> that build-order steps 8–10 do not individually name. `BackendChatClient`
> replaced `OpenRouterClient` for the web build. Since D17 (issue #194) iOS and
> Android call Wolt and Gemini themselves: `GeminiChatClient` calls Google
> directly with a key the user pastes into Settings, kept by `ApiKeyStore` over
> `flutter_secure_storage`, and the backend serves the web build only. Three earlier decisions were reversed in the Phase 1 close-out pass
> (`architecture.md`): D10 reinstates `Connectivity`, §17.4 now renders
> `net_carbs_estimate` as a labelled chip, and §6.6's collapsed red-dish group
> is gone — the verdict counter tiles are the filter now. Phase 4's core has
> shipped on top: a menu no platform serves can come from text pasted into the
> Scan tab (`TextMenuSource`, D18), or from photographs or a PDF that Gemini
> reads and classifies in one request (D15 — image parts on `/v1/chat` and on
> both chat clients, `VisionMenuClassifier` behind `RoutingScannedMenuClassifier`,
> the Scan tab's photo/gallery/PDF pickers). There is no on-device OCR. A
> restaurant's own website is a menu source too (#181, D19): paste any
> restaurant URL and its menu page, JSON-LD or PDF is found and classified.
> A table's QR code is a menu source too (#182): the Scan tab's "Scan QR code"
> action (phones, not web) reads it with the camera and routes a Wolt, 10bis,
> website or PDF link to that menu. No real Gemini request carrying images
> has been sent yet (#88). D22 (#295, #296) budgets a scan's image bytes as a
> whole before it is sent (`ScanBudget`, shrinking each page down a ladder, or
> refusing with no Retry) and has every transcribed dish remember its page
> (`Dish.page`, the vision-only `page` property), so the menu screen groups a
> multi-page scan under page headers and page chips. D23 (#305, #307, #308,
> #312–#315) gives the device a permanent history of the menus opened on it
> (`VisitHistoryStore`, the `menu_history` box), which the Recent tab now
> lists joined to the cache, lets a scan be renamed with a city, and addresses
> a scan by its content fingerprint, as a paste already was. D24 (#306,
> #309–#312) adds a shared menu store on the backend (`stored_menus`,
> `POST /v1/menus`, keyed by venue, never by install id) that every platform
> built with a backend URL uploads opened menus to, under the AI consent.
> **Phase 8 ("UI Polish & Desktop Web", issues #221–#264, `docs/UX_REVIEW.md`)
> shipped on top of all of that, and merged (PR #266):** every
> screen body sits in a `ContentWidth` cap (680px; Discovery 1080px), Discovery
> is a 1/2/3-column venue grid with a card surface, a `NavigationRail` replaces
> the bottom bar at 840px and wider, modal sheets are capped at 560px, the menu
> screen goes two-pane at 1080px, the web shell has a splash, cream manifest
> colours, path URLs and per-route tab titles, and Noto Sans Hebrew is bundled.
> Per screen: the menu puts header, tiles, chips and dishes first with search,
> budget and legend in a collapsible Filters row, names the venue in the app
> bar once scrolled, keeps Share in an overflow, shows one waiter action per
> yellow dish and unclassified dishes as cards; Explore shows a "Closed" tag,
> distance, multi-select filter chips, a drinks-guide card and keeps its search
> across tabs; "Saved" is now "Recent" with score, counts, an expiry countdown
> and a Keep pin; Scan has three modes and reorderable pages; Settings opens on
> Language and Appearance (segmented), collapses the AI disclosure and ends
> with an About group. Cross-cutting: `FilledButton` only, themed field
> borders, one `AppNotice` banner vocabulary, one name per verdict, the keto
> score toned by band, focus rings, and browser Back that returns to Explore.
>
> **D25 (#318, #319, #320–#335, `claude/d25-wave-4`) then made the backend serve
> complete results on every platform:** `/v1/venue-menus`, `/v1/classify`,
> `/v1/scan`, `/v1/text-menu`, `/v1/website-menu` and `/v1/venues/*` read,
> classify and scan on the server, from a Python port of the Dart menu logic
> (`backend/app/keto`, `platforms`, `website`) pinned to the Dart code by a
> golden corpus (`tool/golden`, `test/golden`, `backend/tests/fixtures/golden`).
> A build with `KETOCLUB_BACKEND_URL` asks the backend first on web **and
> phones**, and falls back to the device's own adapters and engines when it
> cannot answer (`FallbackMenuAdapter`, `FallbackMenuClassifier`,
> `FallbackScannedMenuClassifier`, `FallbackVenueSearchService`,
> `FallbackChatClient`); consent is still checked first, Discovery's quick score
> never asks the server (`estimateMenuRepository`), and the D24 upload is
> skipped when the analysis came with the fetch. With no URL the app is exactly
> the pre-D25 graph. D25 amends D2, D11, D15, D17, D19 and D24. *(D39 removed
> `/v1/venue-menus`, `/v1/venues/*`, the quick score and
> `FallbackVenueSearchService`.)*
>
> **D26 (#443) lets Discovery look around a place the user chooses.** "Choose a
> location" (the header, and the location-denied and -unavailable cards) opens
> `LocationPickerSheet`: the device's position, or a city from a bundled list
> (`utils/known_places.dart`, 42 Israeli cities, no geocoder). A chosen city
> runs the ordinary nearby search at its centre, names the header, is saved as
> `AppSettings.discoveryPlaceId` and restored on the next launch; a device
> position that is found replaces it. The chip row gains a distance filter
> ("Any distance" / "Within 1, 2, 5 or 10 km", `VenueSearchController.radiusKm`),
> which is not a `DiscoveryChip` and survives a new result list.
>
> **D27 (#446) builds the Discovery list lazily.** A nearby search answers
> hundreds of venues (334 around Herzliya), and the page built, laid out and
> painted every card at once, and again on every controller notification,
> freezing for seconds. The page is now a `CustomScrollView` whose cards are a
> `SliverVenueGrid` (the same 1/2/3-column layout, built row by row); the eager
> `VenueGrid` is left for the loading skeletons. Measured on that list: main
> thread blocked 21 s → 2.3 s in a debug build and 8.5 s → 0.4 s in release,
> photos requested on arrival 328 → 15.

> **D28 (#449) adds a street to the picker, found on an explicit tap.** Typing
> in the picker still filters the cities on the device and sends nothing; at
> three characters a "Search streets for “…”" action appears, captioned with
> where the text goes. One tap is one `PlaceSearchService.search`
> (`services/place/`): KetoClub's backend (`POST /v1/places/search`) first and
> Photon (`photon.komoot.io`, OpenStreetMap) directly when the backend cannot
> answer, or Photon alone with no backend URL. A picked street
> (`StreetPlace`) runs the same nearby search at its coordinates, names the
> header with its label, and is saved as `AppSettings.discoveryStreet`
> (label and coordinates, on the device only) in place of any saved city.
>
> **D29 (#450, #451) makes every wait one designed family.** A steak, a fried
> egg and a lettuce leaf orbit a dashed ring (`KetoOrbit`,
> `widgets/keto_foods.dart`, `LoaderColors`): round the KetoClub mark on the web
> splash (`web/index.html`, inline SVG), with the status and a rotating line of
> kitchen talk on Explore's first wait and the question sheet (`KetoLoader`,
> deleted by D61 with both waits),
> and as a small strip on the menu's fetch and analysis (`KetoLoaderStrip`,
> `AnalysisProgressRow`). Skeletons gain a light sweep (the quick score's
> segmented progress went with it, D39). Reduced motion holds everything still, and a screen
> reader hears one status line.
>
> **D30 (#273, #274, #276, #469, #470, #472–#475) has the rule engine read a drink's
> heading and skip upsell option groups.** See `architecture.md` D30.
>
> **D31 (epic #511, `claude/keton-epic`) lets the backend answer a text menu
> with Keton**, KetoClub's own trained dish classifier (version 0.5.1 since
> D43, 0.4 before it, an encoder exported to an fp32 ONNX graph and run on the server's CPU,
> `backend/app/model/`). With `CLASSIFIER_ENGINE=keton` and a bundle at
> `MODEL_BUNDLE_PATH`, the server's order for a text menu is the analysis
> cache, Keton, then the rule engine, and **nothing on that path calls
> Gemini**; `KETON_SOURCES` (default `wolt,tenbis,scan,website`, every source
> with a converter, since the owner's decision on #504) lists the sources
> Keton answers, and any other source, or a server with no bundle, gets the
> rule engine.
> `CLASSIFIER_ENGINE=off` is the default and the kill switch: since D32 the
> server then answers the rule engine stamped `notConfigured`. The device chain
> is unchanged.
> Every source is converted to one Keton dish input with one validator
> (#544–#547); the reasons and waiter lines are templates in
> `constants.dart` (#523), a named keto option (#525) and a word bank
> (#548). The result is stamped `ModelEngine` (`{kind: "model", model:
> "keton", version: "0.5.1"}`) and shows a "Keton 0.5.1" chip; the dietary
> toggles (since removed from Settings, D37) were not applied to it, it has no carb estimate (so no carb
> budget), and the "Ask about this menu" action is hidden for it. An optional
> MongoDB prediction log (`MONGODB_URI`, #535) keeps each prediction with no
> install id (D47 moved it into the store: Firestore in the cloud). Scored offline in `docs/KETON_EVAL.md` for 0.4 (test: 89.8%
> accuracy, 92.1% green precision, 3 red dishes called green) and in
> `docs/KETON_0_5_1.md` for 0.5.1 (90.9%, 92.3%, 2). **Keton has run only on
> one desktop**: it is not hosted and its latency and memory were measured
> there only (#532, `docs/KETON_BUDGET.md`; defaults batch 1, 1 thread, 1
> slot, 110 dishes a request (D59; the rest in a background pass, D38), a 45 s
> deadline, a bucket of 3 a minute and 180 a day).
> The bundle is pinned by `MODEL_BUNDLE_VERSION` and `MODEL_BUNDLE_SHA256` and
> verified at startup (#520, `backend/app/model/bundle_pin.py`); the owner
> chose a private Hugging Face repository `keton` for it (2026-12-02).
> **D43 (#538, 2026-12-10): Keton 0.5.1 serves**, published and tagged
> `keton-0.5.1` there beside `keton-0.4` (the rollback, kept on disk), pinned
> `MODEL_BUNDLE_VERSION=0.5.1` and `MODEL_BUNDLE_SHA256=c4d26555…11ed8f`; the
> release runbook (`docs/MODEL_RELEASE.md`) ran end to end for it on one
> desktop, with a nine-row gate (row 9: red dishes shown green) and the
> interval rule confirmed. The hosting fit (`docs/KETON_HOSTING_FIT.md`,
> #537, on paper) has never been exercised. The same run widened the rule
> vocabulary by 154 triggers (#525), which changes rule-engine verdicts for
> everyone.
>
> **D44 (#653, #654, #661, branch `claude/map-main-page`) makes the
> restaurant map the first tab** (Map, Scan, Recent, Settings): the stored
> restaurants of `GET /v1/restaurants` (#652) as pins scored by band
> (`MapScreen`, `RestaurantMapController`, `flutter_map` in
> `widgets/restaurant_map_view.dart` only; tiles from
> `KETOCLUB_MAP_TILE_URL`, OpenStreetMap's by default), a List, on-device
> filters (score, order-as-is, distance, source) and a read-only restaurant
> page at `/restaurant/{source}/{id}`. Opening a menu puts the stored menu
> and analysis in the cache and opens the ordinary menu screen. Discovery
> moved to `/explore`, linked from the List and the no-backend card.
>
> **D50 (#658, #663, #649; branch `claude/accounts-sign-in`) adds accounts
> for contributors only.** Browsing, scanning and My places need none.
> Google and Apple sign-in through Firebase (`services/account/`,
> `FirebaseAuthService` the only file over the Firebase and sign-in
> plugins; started on the first sign-in tap, never at launch), configured
> by `KETOCLUB_FIREBASE_*` defines and no committed file
> (`docs/ACCOUNTS_SETUP.md`); with none the app says sign-in is not
> available yet. `requireAccount(context)` is the door for every future
> contribution; Settings has an Account group (nickname or "Stay
> anonymous", sign out, delete). The backend's `GET`/`PUT`/`DELETE /v1/me`
> take `Authorization: Bearer <Firebase ID token>` through `require_user`
> (firebase-admin) and keep one `user_accounts` row per contributor (uid,
> nickname or none, anonymous, date: no email, no name), which amends D24's
> "never a per-user record". **Every other route still refuses an
> `Authorization` header**, and `BackendAccountClient` is the only client
> that sends one. No real Firebase project has been used yet.
> **D49 (#674, branch `claude/seed-from-websites`) seeds the map from
> restaurants' own websites, with the owner approving every pin.** A
> person-run tool (`backend/app/seed/`, `backend/tools/seed_from_websites.py`,
> guide `docs/SEED_FROM_WEBSITES.md`) lists Tel Aviv eateries with a website
> from OpenStreetMap (Overpass) and Overture places, skips Wolt, 10bis,
> Tabit, Ontopo and sites that are not the restaurant's own, reads each one
> through the backend's own `/v1/website-menu` run in process (robots.txt,
> one request every 3 s per site, a `KetoClubBot` User-Agent), classifies
> it with Keton ("model unavailable" without a bundle), writes a CSV and
> HTML report, and uploads only the rows marked `approve=yes` through
> the operator route `POST /v1/admin/seed-menus` (`ADMIN_TOKEN`), which
> marks each pin `seed`, "added by KetoClub". Its work folder
> `seed_work/` is git-ignored: nothing scraped is committed. No live read
> or upload has run.
> **D48 (#653, #649, branch `claude/map-tiles-client`) has the map read
> tiles.** A view reads at most 12 geohash cells (`utils/geohash.dart`,
> `MapCellPlan`): above zoom 11 the pins of its 5-character cells
> (`GET /v1/map/tiles/{cell}`), at 11 and below, or past 12 cells, count
> bubbles from 4-character ones (`GET /v1/map/clusters/{cell4}`,
> `MapClusterBubble`; a tap zooms in). `BackendMapTileClient` revalidates
> with `If-None-Match`; `CachedMapTileService` keeps each cell's body and
> `ETag` in the `map_tiles` Hive box (2 minutes with no request, 7 days at
> most, 400 cells), and a 304 reuses its pins. Filters still run on the
> phone over the union of pins. `GET /v1/restaurants?bbox=` is read only
> when a tiles route answers 404 (an older backend); with no backend URL
> nothing changes. With tiles the map opens on Tel Aviv at zoom 11. The
> server side is D47's; this was built against the contract with fakes.
> **D47 (#657, #653, #649, branch `claude/firestore-store`) puts everything
> the backend keeps behind one store interface, with Firestore in the
> cloud.** `backend/app/store/`: the protocols and the pure pin, cluster
> and restaurant-id shapes (`base.py`), today's SQLAlchemy tables behind
> them (`sql.py`, `STORE_BACKEND=sql`, the default, so local runs and every
> test are as before) and Firestore (`firestore_store.py` over the async
> client, `STORE_BACKEND=firestore`; the backend is its only reader and
> writer, its rules deny every client). A place's menus under any source
> are one restaurant, `place_<id>`; one upload is one transaction over the
> menu, the restaurant, its map tile and cluster cell. **The map is read a
> cell at a time**: `GET /v1/map/tiles/{geohash5}` (pins `{id, name, lat,
> lng, score, green, source}`) and `GET /v1/map/clusters/{geohash4}`, with
> ETags, 304s and 10 minutes in memory; a pin's `source` is the upload's
> new optional `origin` (`paste`, `pdf`) or its source, and `seed` only
> from KetoClub's script. A test holds the read budget (map open ≤ 9
> reads, restaurant page ≤ 2). **Keton's prediction log moved from MongoDB
> into the store**: one document per analysis, 90 days (`expires_at`, a
> TTL policy), `PREDICTION_LOG_ENABLED`; `pymongo` is gone.
> `deploy/cloud-run/firestore_setup.sh` makes the database, its rules
> (`firestore.rules`), exemptions and TTL (`firestore.indexes.json`). One
> contract suite runs on SQL, an in-memory stand-in and the Firestore
> emulator (a CI job of its own). Nothing has run on a real Firestore.
> **D51 (#676, branch `claude/support-tip-jar`) adds Support KetoClub**, a
> personal tip jar for the owner: a row first in Settings → About opens
> `/support` (`SupportScreen`) with her story (a bracketed placeholder in both
> ARB files until she writes it) and three tips, ₪5, ₪10 and ₪20, that unlock
> nothing. On iOS and Android each is a consumable in-app purchase
> (`ketoclub.tip.small|medium|large`, written once in `TipSize`;
> `StoreTipStore` is the one file over `in_app_purchase`); the web build links
> to the owner's Buy Me a Coffee page from `KETOCLUB_TIP_URL`, and takes no
> tips while it is empty. The About row is the only way in: the app never
> offers it on its own (the owner removed the one-time "worked for me" card
> on 2026-12-16, D51's amendment). Tips and Premium never share a prompt. No
> store product exists and no real purchase has run (`docs/TIPS_SETUP.md`).
>
> **D60 (2026-12-16, branch `chore/launch-config-decisions`) sets the
> launch defaults the owner chose:** a $10 monthly budget whose kill switch
> shuts the Cloud Run service down (reversible, billing never detached;
> `deploy/cloud-run/install_cost_cap.sh`), App Check in `monitor` at launch
> and `enforce-writes` about two weeks later (`docs/DEPLOY_CLOUD_RUN.md`
> §15), and the web build on static hosting,
> Firebase Hosting since D65 (`deploy/firebase-hosting/build.sh`, `docs/DEPLOY_WEB.md`) with a
> Content-Security-Policy written per build into `build/firebase.json` by
> `web_headers.py` (#707). **`web/index.html` takes no inline script or
> style** (the splash lives in `web/splash.css` and `web/splash.js`;
> `test/web_shell_test.dart` pins it). A new origin the web build talks to
> must be added to `web_headers.py`, or the browser blocks it. **Since D65
> nothing deploys by itself:** the owner starts `deploy.yml` by hand
> and approves each run. Chain
> nutrition (#183) is dropped. Nothing is deployed.
>
> **D52 (2026-12-13; branches `claude/security-hardening`, `-app-check`,
> `-cloud`, `-report`) adds ten security controls before the cloud goes
> live**, ranked by the owner as the bill, the map's integrity, a
> contributor's privacy, then availability: security headers on every
> reply, a per-IP rate limit (memory only), App Check (`APP_CHECK_MODE`,
> `off` by default, `enforce-writes` refuses unattested contributions), an
> `ADMIN_TOKEN` of 32+ characters with a per-IP lock-out, revoked sign-ins
> refused on account writes, Firestore delete protection and weekly
> backups, email alerts, a CI "Security scanning" job (gitleaks over all
> history, pip-audit, osv-scanner; allow lists with reasons in
> `.gitleaks.toml`, the job and `osv-scanner.toml`) and `docs/SECURITY.md`
> with a release step in `docs/RELEASE.md`. Still no IP, install id, token,
> uid or email in a log line or record. Nothing has run on real Google
> Cloud.
> **D53 (#664, `feature/premium-groundwork`) lays KetoClub Premium's
> groundwork, off by default.** `Entitlement` (`services/premium/`) with
> `NullEntitlement` (sells nothing: every build, so nothing is gated) and
> `PreviewEntitlement` (`--dart-define=KETOCLUB_PREMIUM=preview`, read in
> `di.dart` only: sells Premium, charges nothing, forgets on restart). The
> gates live in `utils/premium_gates.dart`: the map's "order as-is" and
> "Added from" filters and Recent's Keep (offline use) open the paywall
> (`/premium`, `PaywallScreen`, draft copy in both languages) on the free
> plan; sync waits for #658. No billing API is called and no store product
> exists. Tips and Premium never share a prompt. **The owner's decisions of
> 2026-12-17:** Premium switches on only together with sync (#658); a
> 7-day store trial on the yearly plan, reminded two days before it
> charges; ₪49.90 a year (the Apple point nearest ₪49; ₪49.00 if App
> Store Connect has it) and ₪9.90 a month, with a founders' price kept by
> the stores' price preservation; the paywall opens unasked only at four
> milestones (`utils/paywall_milestones.dart`), each once ever, at most 3
> a year, 14 days apart, only from the map or Recent
> (`widgets/premium_prompts.dart`), never on a day the Support page
> showed; cancel any time, a renewal reminder 30–60 days before a yearly
> renewal, "Manage subscription" in Settings; a lawyer's consult before
> launch (`docs/RELEASE.md`). The gates stay as built.
> **D59 (2026-12-16) splits the per-IP limit in two**: light reads (map
> tiles and clusters, restaurants, stored menus, a scan's status, health,
> the other cheap GETs) 600 a minute (`IP_LIGHT_RATE_LIMIT_PER_MINUTE`),
> everything else 120 (`IP_RATE_LIMIT_PER_MINUTE`), the operator's
> `/v1/admin` routes included. **A new backend route needs an entry in
> `ROUTE_BUCKETS`** (`app/services/ip_rate_limit.py`) or
> `test_security_hardening.py` fails; light only for a cheap public `GET`.
> D59 also raises `KETON_MAX_DISHES` from 100 to **110**, measured on the
> desktop only (`docs/DEPLOY_CLOUD_RUN.md` section 14); **measure it again
> on Cloud Run after the first deploy** (step 11, `model_bench.py
> first-pass --url`).
>
> **D64 (branch `claude/all-diets`, 2026-12-22, not in `claude/keton-epic`
> or `main`) judges menus by thirteen dietary preferences, off by
> default.** `--dart-define=KETOCLUB_DIET_PREFERENCES=true` offers them; the
> server reads a dish once into neutral facts (`POST /v1/facts`,
> `backend/app/facts/`, `FACTS_ENGINE=off` by default) and the phone judges
> by rules (`lib/utils/diet_rules.dart`, a port: **Python is the source of
> truth here**, `test/fixtures/diet/`). **Keto alone must leave every screen
> and request as it was**, and no other choice may ever show a keto verdict
> or score: ask `needsDishFacts` or `watchDietPreferences`. The map counts
> from a tally on each pin (`fit`, `FIT_VERSION`): the order of
> `DietProfile` and `Profile` is wire format, so append only and bump the
> version on both sides. **No dish goes to a model the app has not named**
> (#812): the build's `KETOCLUB_FACTS_PROVIDER` is in the privacy text and
> in each request, and the server refuses any company but `FACTS_MODEL`'s.
> Rules: `docs/DIET_PROFILES.md`; contracts:
> `docs/DIET_APP_PLAN.md`. No model is chosen, no real menu has been read,
> and the app's name is undecided.
>
> **D32 (#557; Part A backend `claude/keton-557a`, Part B app
> `claude/keton-557b`) removes Gemini completely.** The owner, 2026-12-02:
> "remove the dependency on Gemini completely" — a deletion, not a switch. No
> code path in the app or the backend calls Gemini and nobody holds a Gemini
> key. The backend has no `/v1/chat`; `CLASSIFIER_ENGINE=off` answers every
> text menu with the rule engine stamped `notConfigured`; `/v1/scan` answers
> 503 `notConfigured` until a token-free reader lands (#505, #506/#507). In the
> app, `services/llm/`, `LlmMenuClassifier`, `VisionMenuClassifier`, the
> `Fallback*Classifier`s, the "Ask about this menu" feature, `ApiKeyStore`,
> `flutter_secure_storage` and Settings' key section are deleted. Every
> platform classifies a text menu through `BackendMenuClassifier`
> (`/v1/classify`: Keton or the server's rules) with the device's rule engine
> as the fallback, or with the rule engine alone when the build has no backend
> URL. The Scan tab's photos and PDFs say "not available yet"; paste, QR and
> website links keep working. Earlier paragraphs of this banner that
> describe Gemini are history.
>
> **D33 (#506, #507; `claude/keton-506`) reads scans with no tokens.**
> `/v1/scan` reads each page the cheapest way that works, on the server
> (`backend/app/reading/`): a PDF page's text layer through pypdfium2 (fonts
> and boxes, no pixels), else Tesseract 5 (`heb+eng`, `--psm 3`, a
> subprocess with TSV output, small pictures scaled up) when `TESSERACT_CMD`
> names one. A pure positional structurer turns the words into a `Menu`
> (right-to-left lines, columns kept apart, prices joined by position, names
> told from descriptions by font or by shape, headings as categories, junk
> dropped, every dish with its `page`), which `classify` then analyses as it
> analyses a paste: cache, Keton, rule engine. **The rule engine can answer a
> scan now** (amends D15). A website whose menu is only a PDF is read the
> same way and classified under `website`. A server with no Tesseract answers
> photographs 503 `notConfigured` (the app's "not available yet") and still
> reads PDFs with text. Nothing runs on the device; the app's only changes are
> the neutral "Read from your pages" copy (a draft for #558) and a flow test.
> Measured on #505's 14 pages: Keton agrees with the truth on 228/325 dishes
> (#505's best pair of readers: 224), with 100 junk entries instead of 311;
> photographs still lose dishes the #505 rows reader found. No phone has
> uploaded a page to a running backend, and Tesseract has run only on one
> Windows laptop.

> **D34 (#557; `claude/keton-557c`) removes what was left for a language
> model.** The Dart and Python prompt and reply parser, their goldens
> (`prompt.json`, `parser.json`) and the `llm*` fixtures; `LlmEngine`,
> `ClassifyingEngine.llm` and `LoadPhase.classifyingLlm`; the engine chip's and
> legend's AI branches; the carb budget (`CarbBudgetController`,
> `CarbBudgetField`) and `netCarbsEstimate` / `net_carbs_estimate`; and on the
> backend `llm_configured` in `/v1/health` and the `llm` admin metrics, are
> deleted. The net-carb limit setting and the dietary toggles stayed then;
> D37 removed them from Settings.
> `llmRequestTimeout` is `analysisRequestTimeout`, and
> `MenuAnalysed.currentSchemaVersion` (still 1) replaces
> `MenuResponseParser.schemaVersion`. A device entry stamped `llm` now reads
> as its menu with no analysis and is classified again on open; an old
> server cache row is a miss; an old `stored_menus` row is served with no
> analysis. A website PDF is one request, with no phone-key fallback. The
> backend ignores unknown settings with a warning, so an old `.env` with
> `GEMINI_*` still starts. AI wording in the copy now names KetoClub's
> server, Keton or the reader (drafts for #558, except the nine consent
> strings the owner approved on 2026-12-08, where "AI analysis" became
> "analysis": the consent label is now "Allow analysis").
>
> **D35 (#506; `claude/keton-scan-size`) shrinks a PDF menu over the upload
> limit on the device and sends it.** A pure-Dart reader and rewriter
> (`services/platform/pdf/`, over `archive` for zlib, run off the UI thread
> by `IsolatePdfShrinker`) keeps only the objects the first 30 pages use,
> writes duplicates once, empties pictures on pages the server reads from
> their text layer, and only then re-encodes picture pages' pictures in grey
> or leaves trailing pages out. Measured: 6.2 MB → 0.97 MB and 13.9 MB →
> 0.20 MB, every text page reading the same words and Keton giving the same
> verdicts. The Scan tab says nothing unless pages were lost. Limits are set
> for hosting: 6 pages of 3 MiB (24 MiB of JSON, under Cloud Run's 32 MiB),
> `SCAN_MAX_PAGES`/`SCAN_MAX_PAGE_BYTES` on the server (old `VISION_*` names
> still read), pinned to `maxScanPages`/`maxScanPageBytes` by a backend
> test; a website PDF is downloaded up to 32 MiB and read on the server. A
> 413 is its own `MenuAnalysisFailureReason.tooLarge`, never "could not be
> reached". No phone or browser has shrunk a PDF yet.
>
> **D36 (#572, epic #561) decides a better photo reader; it is built, joined
> and switched off by default.** A bake-off of free readers on 23 of the owner's menu photos
> (`docs/OCR_PHOTO_BAKEOFF.md`) chose Surya 2.5 with small images scaled up
> as a background reader: Tesseract still answers a photo at once, and Surya
> reads it again later and replaces the reading when it is better; a PDF's
> text layer is unchanged; Qwen3.5-9B is the fallback if the owner rules out
> Surya's licence (`docs/SURYA_LICENCE.md`: the cap is $5M, not $2M). **Built
> and joined, off by default** (`SCAN_PHOTO_READER=tesseract`; with `surya`
> and `SURYA_SERVER_URL`): a scan's readable photographs (the gate, #565) are
> queued (#567), read by Surya (#564, loop-guarded #566, word-fixed with
> `SCAN_WORD_FIX`, #570), turned into dishes by position (#569) beside the
> first reading's dishes for every page not improved, classified by Keton on
> the event loop with no install id (`app/services/surya_improver.py`), and
> polled and replaced by the app (#568). One real run on a desktop GPU (two
> public #505 photos) answered first in 4 to 6 s and improved in 13 to 20 s;
> both kept the first reading. Still open: #562 (can a free host read a page
> fast enough; the gate for turning it on; `docs/SURYA_HOSTING.md` finds no
> free place within 10 minutes a page). The owner accepted the licence on
> 2026-12-08 (#563); nothing has run against a hosted Surya. **Amended
> 2026-12-16:** the owner decided Surya stays off and the photo reader is
> Tesseract with the `tessdata_best` models only (#571). With `TESSDATA_DIR`
> empty the server reads the pair from `backend/tessdata_best`
> (`tools/fetch_tessdata.py` fills it; pinned by sha256 in
> `app/reading/tessdata.py`), falling back to Tesseract's own models with a
> startup warning when the folder is not there; the image adds the pair with
> `ADD --checksum` as `/srv/tessdata_best` and keeps Debian's
> `tessdata_fast` files out.
>
> **D37 (2026-12-07) removed the net-carb limit and the dietary toggles from
> Settings.** The rule engine's side, `ClassificationOptions` and the wire stay
> (dormant), so no golden moved; every caller classifies under the default
> options, and an analysis cached under others is made again.
>
> **D38 (2026-12-08) judges a long menu's dishes past `KETON_MAX_DISHES` in a
> background second pass.** The capped answer goes out at once with an
> `improvement` ticket of `kind: "dishes"`; a `MenuImprovementQueue` (the
> Surya queue's machinery, `scan_improve.py`) judges the tail with Keton in
> idle slots only, fills the analysis cache and answers on
> `GET /v1/scan/improvements/{id}`; the app polls it through the
> `ScanImprovementWatcher` and swaps the verdicts in
> (`MenuController.adoptImprovement`). No install id is held. On by default;
> `KETON_BACKGROUND_TAIL=false` answers as before.
>
> **D39 (2026-12-08, `docs/RESTAURANT_SOURCES.md` direction B, its removals
> first) stops the backend fetching or keeping Wolt and 10bis, removes the
> quick score and shows no platform photograph.** The proxy, discovery,
> `/v1/venue-menus` and `/v1/venues/*` routes are gone, and `stored_menus`
> keeps only scans, pastes and website menus. A phone reads Wolt and 10bis
> itself and asks `/v1/classify` for the analysis; the web build cannot read
> either platform and says so on Explore. A Discovery card shows numbers only
> for a menu this device already opened. `Dish.imageUrl` and `Venue.imageUrl`
> are gone; `PhotoTile` was a placeholder (deleted by D61). "Paste a Wolt link", the phone's own
> Wolt list and the open-data list are left for the owner (D39's last list).
>
> **D61 (2026-12-16, branch `feature/phone-like-browser-platforms`) has the
> phone do what the browser does.** The owner: "We're removing the Wolt menus
> from links on the phone: it becomes like in the browser. Don't change
> Keton's training for now." No platform reads Wolt or 10bis: an
> `UnreadPlatformAdapter` per source sends nothing and answers the new
> reason `platformNotRead` ("Not available in KetoClub", with "Paste or scan
> a menu" first), so a pasted or QR-scanned Wolt or 10bis link gets the same
> page on a phone as in a browser. Explore is the browser's layout everywhere
> (a website field, "Paste or scan a menu", the Continue row, the drinks
> card) and lists no venues; the map's link reads "More ways to open a menu".
> `WoltMenuAdapter`, `TenBisAdapter`, `WoltVenueSearchService`,
> `WoltVenueMapper`, `VenueSearchService`, `wolt_headers.dart`, the `Venue`
> class and the venue cards and grid are deleted; the Wolt and 10bis menu
> mappers and their goldens stay for Keton's tooling. `blockedByBrowser`
> stays for a website read in a browser with no backend.
>
> **The branch `claude/keton-epic` has been pushed and a draft pull request,
> #573, opened on the owner's decision.** It is not merged.
>
> **Read `architecture.md` first — it is authoritative.** This file and `README.md`
> predate the code in places; where any of them disagrees with `architecture.md`,
> architecture.md wins. **`HANDOFF.md` is the fastest way in**: what exists, what is
> deliberately unfinished, and the traps that already cost time.

## Architecture & Core Components

### Client + optional local backend

Single Flutter codebase for web, iOS, and Android, plus a small optional FastAPI
backend (`backend/`, D11) that is an accelerator, never a dependency — with no
`KETOCLUB_BACKEND_URL` define, the app behaves exactly as it would with none:
- **Classification Engine**: **KetoClub's backend is the primary classifier, with
  an on-device rule engine as the fallback** (`architecture.md` D2 as amended by
  D32). **No Gemini, anywhere, since D32.** With a backend URL every platform asks
  the backend (`/v1/classify`, or the analysis that arrives with the menu from
  `/v1/website-menu`), which answers with Keton or its own
  rules. With no backend URL, `BackendMenuClassifier` answers `notConfigured`
  without I/O and the rule engine answers. When there is no backend, no consent,
  or no network, or the backend fails, the rule engine answers and the UI labels
  the result "rules". Both sit behind one `MenuClassifier` interface
  (`RoutingMenuClassifier(BackendMenuClassifier, HeuristicMenuClassifier,
  Connectivity)`, built by `menuClassifierFor` in `di.dart`)
  and a router picks per call. A `Connectivity` pre-check (`architecture.md` D10,
  reinstated in the Phase 1 close-out pass, extended to the backend call by D11)
  asks the device whether it looks online before ever spending a model request;
  it is a hint, never a verdict, so a failed call still reports `offline` exactly
  as it did before this check existed. D11's "the call is the probe" applies to
  the backend itself too: nothing pre-checks whether the server is up, so an
  unreachable backend surfaces as `backendUnreachable` from the failing call.
  **Since D31 a backend may answer text menus with Keton**
  (`CLASSIFIER_ENGINE=keton`, off by default): its own order is then the
  analysis cache, Keton, the rule engine. With `off` it answers the rule
  engine stamped `notConfigured` (D32). The device does not know or choose: it
  reads a `ModelEngine` result like any backend analysis. Keton runs on the
  server only. Scans go to `/v1/scan` alone, which reads the pages with no
  tokens (D33: a PDF's text layer, else Tesseract) and classifies the read
  menu like a paste, so its analysis is Keton's or the server's rules; a
  server with no Tesseract answers photographs 503 `notConfigured`, and with
  no backend the Scan tab's photos and PDFs say "not available yet". There
  are no menu questions any more.
- **API Integration**: **Nothing reads Wolt or 10bis, on any platform (D39,
  D61).** The backend fetches nothing from either, and since D61 neither does
  a phone: `UnreadPlatformAdapter`, registered for both sources, answers
  `platformNotRead` without a request, and there is no venue search. A
  Wolt or 10bis menu opened before D61 still opens from the device cache
  while fresh or pinned. A build with the URL asks the
  backend first for a website menu (`/v1/website-menu`), a scan and an
  analysis (`/v1/classify`), and falls back to the device (a website menu's
  reader, the rule engine; a scan to nothing, D32). No build calls Google or
  `/v1/chat` (D32). A website fetch uses the backend only with the
  AI-analysis consent. The shared menu store's upload, `POST /v1/menus`
  (D24), never carries a Wolt or 10bis menu (D39) and is skipped when the
  analysis came with the fetch. Tabit and Ontopo are not built.
- **Local Storage**: Hive caches the normalised menu and its analysis for 24 hours;
  `shared_preferences` holds non-secret settings and, since D12, an anonymous
  install id (`InstallIdStore`) sent to the backend only for rate limiting (since
  D25 by every platform built with a backend URL). No platform has a key store
  since D32: `ApiKeyStore` and `flutter_secure_storage` are deleted.
  Since D23 a third Hive box, `menu_history`, holds `VisitHistoryStore`: one
  entry per menu opened on this device, kept until removed or cleared in
  Settings, which is what the Recent tab lists. A cached Keton analysis is
  reused (`AnalysisEngine.countsAsAnalysis`, D31); the device stores nothing
  new for Keton. A cached analysis stamped `llm` from before D32 reads as no
  analysis since D34: the cache keeps the menu and the menu screen classifies
  it again.
- **No client-side database**: menu analysis happens on the user's device; the
  device keeps the cache and a list of the menus opened on it (D23), which
  never leaves it. The backend, when configured, kept a Wolt-proxy cache
  until D39 (it fetches nothing from Wolt or 10bis now), until D32 a shared completion cache for `/v1/chat` (D12,
  issue #103), since D25 an analysis cache (one Keton analysis, before D32
  an LLM one, per menu digest, model, schema version and options, 7 days; a
  Keton row's model is `keton-<bundle version>+<copy fingerprint>` and its
  key holds no options, #551, #552) and, since D24, the shared menu store (`stored_menus`: menu,
  analysis without `options`, venue name and city, keyed by venue; scans, pastes and
  website menus only since D39) — never a
  per-user record. Since D31 a Keton server may also keep a prediction log
  (since D47 in the store, `PREDICTION_LOG_ENABLED`, off by default; it was
  MongoDB before): one document per analysis, every dish's Keton input,
  Keton's output and verdict, the bundle version, the source and a time,
  deleted 90 days on, with no install id and nothing that identifies a
  user. **Since D47 all of it sits behind one store interface**
  (`backend/app/store/`): SQL locally and in the tests, Firestore in the
  cloud (`STORE_BACKEND`).

### Menu Ingestion & API Integration

KetoClub integrates with four restaurant platform APIs:

| Platform | Auth | Data Format | Primary Use |
|----------|------|-------------|------------|
| **Wolt** | None (slug-based) | Standardized JSON (items, categories, options) | Primary delivery aggregator |
| **10bis** | None (restaurant ID) | Hierarchical JSON (categories → dishes) | Israeli corporate delivery |
| **Tabit** | Session token via QR | POS-level JSON (modifiers, kitchen groups) | Restaurant dine-in QR ordering |
| **Ontopo** | Anonymous bearer token | PDF/S3-hosted links (OCR-capable) | Reservation platform with menu links |

Key fetch patterns (history for Wolt and 10bis: since D61 the app calls
neither; the endpoints are kept here for the mappers' fixtures and
`tool/record_wolt_fixture.sh`):
- **Wolt**: `GET https://consumer-api.wolt.com/consumer-api/consumer-assortment/v1/venues/slug/{venue_slug}/assortment`
  with the web-client header set (issue #168; `lib/utils/wolt_headers.dart`, deleted by D61). The older
  `restaurant-api.wolt.com/v4/venues/slug/{slug}/menu/data` answers every anonymous
  caller with `200` and an empty body and is no longer called
- **10bis**: `GET https://www.10bis.co.il/NextApi/GetRestaurantMenu?culture=he-IL&uiCulture=he&restaurantId={restaurantId}&deliveryMethod=delivery`
  (#468; the older `api/v1.0/Restaurants/{id}/Menu` answers 404 for every id)
- **Tabit**: `GET https://tgp-api.tabit.cloud/menu/v2/{site_id}`
- **Ontopo**: `POST /api/loginAnonymously` → `GET /api/venue/{venue_id}` with bearer token

All APIs return unstructured dish names/descriptions that feed into the classification engine.

### Keto Classification Engine

Every dish is evaluated against regex-based heuristics and classified:

- **🟢 GREEN**: Net carbs ≤6g, healthy fat/protein, no starchy sides/sauces → Order as-is
- **🟡 YELLOW**: Salvageable core (protein/salad) but includes carb sides/sauces → Order with modifications
- **🔴 RED**: Fundamentally high-carb (pasta, pizza, risotto, etc.) → Filtered from display

**Carb triggers** (partial list from README's `CARB_MODIFIERS`):
- Starch: puree, mashed potatoes, fries, chips, rice, corn, beets, sweet potato
- Sugary sauces: teriyaki, honey, BBQ

**Non-keto bases** that auto-fail:
- pasta, spaghetti, pizza, calzone, risotto, noodles, ramen, brioche, sandwich, pancake, waffle

The pastry counter also auto-fails: danish, pastry, muffin, scone, and Hebrew
מאפה/שמרים/דניש (issue #190), since a plain bakery-counter dish has no other
trigger to catch it.

Classification generates automatic waiter scripts for Yellow dishes (e.g., "Replace potato purée with green salad or steamed vegetables").

### Database Schema

Three core entities:

**Venues** (restaurants)
- `id`, `name`, `address`, `latitude`, `longitude`
- `keto_rating_score`: Community-derived score
- `is_verified_keto_friendly`: Flag for venues offering deliberate keto options (cloud bread, cauliflower rice, tallow)

**Menus** (per-venue, per-platform)
- `id`, `venue_id`, `last_scraped_at`, `data_source` (enum: wolt, 10bis, tabit, ontopo)
- Cache expiration tracking for stale menu detection

**Dishes** (menu items)
- `id`, `menu_id`, `name`, `description`, `price`, `status` (GREEN/YELLOW/RED)
- `waiter_script`: Auto-generated modification instructions
- `net_carbs_estimate`: deleted by D34. Only a language model ever set it, and
  the dish card's chip and the carb budget that read it went with it
  (`architecture.md` §17.4 is history)

Future additions: user ratings and a review feedback loop. A scanned or pasted
menu is stored under `MenuSource.scan` (D18) and is otherwise an ordinary `Menu`
(no venue, no prices).

## Development Workflow

### Current status

Phase 1 and Phase 2 are built and merged, Phase 3 backend foundations and
hosted classification have landed underneath both, and Phase 4's menu-scanning
core is built (see the banner at the top). The repository holds a working Flutter app, an optional local FastAPI
backend (`backend/`), plus the planning documents all three were built from.

### Actual project structure

```
lib/
├── main.dart                  # runApp(KetoClubApp(dependencies: buildDependencies()))
├── di.dart                    # composition root: the ONLY file constructing concrete services
├── app.dart                   # MaterialApp, localisation delegates, generateRoute
├── l10n/                      # app_en.arb, app_he.arb + committed generated/ output
├── models/                    # venue, menu, analysis, failures, scanned_menu (the pages of
│                              # one scan, in memory only), place (KnownPlace, a city the
│                              # user can look around, D26; StreetPlace, a street a street
│                              # search found, D28) — plain immutable Dart. analysis holds
│                              # RulesEngine, ModelEngine (Keton's stamp), the one engine
│                              # predicate (countsAsAnalysis, D31) and currentSchemaVersion;
│                              # LlmEngine and estimatesNetCarbs deleted, D34
├── utils/                     # constants (the keto vocabulary, and Keton's copy, which
│                              # only the server reads, D31), text_normaliser,
│                              # classification_rules, price_format, keto_score,
│                              # venue_route (venueRoutePath + VenueOpenHint {name, city},
│                              # the venue route's arguments, D23),
│                              # known_places (the cities the location picker offers, D26)
├── services/
│   ├── platform/              # clock, app_logger, connectivity (D10), screen_brightness,
│   │                          # scan_budget (every scan page kept under the per-page upload
│   │                          # limit, D35), pdf/ (the pure-Dart PDF reader and shrinker that
│   │                          # sends a PDF menu over the limit instead of refusing it, D35),
│   │                          # page_picker (interface + a null picker) and
│   │                          # device_page_picker (camera, gallery and PDF over
│   │                          # image_picker and file_picker, #82) and qr_scanner
│   │                          # (interface + a null scanner, #182)
│   ├── storage/               # install_id_store (and installIdHeader, the header venue
│   │                          # and place search send, D32), menu_cache, settings_store,
│   │                          # notes_store, visit_history_store (the menus opened on this
│   │                          # device, D23); api_key_store deleted (D32)
│   ├── support/               # Support KetoClub's tips (D51): tip_store (TipSize and its
│   │                          # product ids, TipStore, sealed TipResult, TipChannel,
│   │                          # TipJar), store_tip_store (the one file over in_app_purchase)
│   ├── premium/               # KetoClub Premium (D53): entitlement (PremiumPlan and its
│   │                          # product ids, Entitlement, NullEntitlement), preview_entitlement
│   ├── restaurant/            # the map's restaurants (D44): restaurant_map_service
│   │                          # (interface + sealed results), backend_restaurant_map_service
│   │                          # (names /v1/restaurants); D48: map_tile_service (interfaces),
│   │                          # backend_map_tile_client (names /v1/map/tiles/ and
│   │                          # /v1/map/clusters/), cached_map_tile_service (ETag + cache)
│   ├── community/             # menu_store_client (MenuStoreClient + BackendMenuStoreClient,
│   │                          # the shared menu store's upload; names /v1/menus, D24),
│   │                          # dish_confirmation_client ("it worked" as an anonymous
│   │                          # count; names /v1/confirmations, #656, D54)
│   ├── location/              # location_service, geolocator_location_service (issue #37)
│   ├── place/                 # the location picker's street search (#449, D28):
│   │                          # place_search_service (interface + sealed result),
│   │                          # backend_place_search_service (names /v1/places/search),
│   │                          # fallback_place_search_service (backend first, Photon second),
│   │                          # photon/ (PhotonPlaceSearchService, HTTP, names
│   │                          # photon.komoot.io; PhotonPlaceMapper, pure)
│   ├── venue/                 # venue_ref_resolver (paste-a-URL, pure), qr_payload_router
│   │                          # (a scanned QR payload → venue / unsupported / photograph, pure, #182);
│   │                          # the venue search and wolt/ were deleted by D61
│   ├── menu/                  # platform_menu_adapter, menu_repository,
│   │                          # unread_platform_adapter (Wolt and 10bis: sends nothing,
│   │                          # answers platformNotRead, D61), wolt/ and tenbis/ (the pure
│   │                          # mappers only, kept for the goldens and Keton's tooling),
│   │                          # text/ (TextMenuSource: pasted text to a Menu, pure, D18),
│   │                          # website/ (a restaurant's own site: locator, fetchers, D19),
│   │                          # backend/ (BackendMenuAdapter: a website menu + analysis in
│   │                          # one request, /v1/website-menu, D25, D39) and
│   │                          # fallback_menu_adapter (backend first, direct adapter second, D25)
│   └── classifier/            # menu_classifier, heuristic, router, backend_menu_classifier
│                              # (/v1/classify), the scan path's siblings:
│                              # scanned_menu_classifier (interface +
│                              # UnavailableScannedMenuClassifier), scanned_classifier_router
│                              # (D15), backend_scanned_menu_classifier (/v1/scan).
│                              # services/llm/, llm_menu_classifier, vision_menu_classifier,
│                              # fallback_classifiers and the menu-question files were
│                              # deleted by D32; the prompt and parser by D34
├── theme/                     # app_tokens, verdict_colors, app_typography, app_theme
├── state/                     # app_dependencies, locale_controller + one ChangeNotifier per
│                              # screen, including venue_search_controller and saved_controller,
│                              # scan_controller and scanned_pages_registry (the in-memory
│                              # page thumbnails behind "View pages")
├── widgets/                   # dish_card, status_badge, engine_chip, waiter_script_widget,
│                              # verdict_counter_tiles, keto_score_badge, app_shell, failure_copy,
│                              # category_chips, offline_banner,
│                              # fetch_failure_action, analysis_progress_row, menu_search_field,
│                              # note_editor_sheet, rules_reason_banner, scanned_pages_sheet,
│                              # scanned_page_header, scanned_page_chips (a scan's pages on
│                              # the menu screen, D22),
│                              # scan_failure_copy, mobile_qr_scanner (the QR camera page and
│                              # its QrScanner, the one file over mobile_scanner, #182),
│                              # rename_menu_dialog (a scan's name and city, #315),
│                              # location_picker_sheet (the device, a city, #443, D26, or a
│                              # street found on an explicit tap, #449, D28),
│                              # restaurant_map_view (the one file over flutter_map, D44),
│                              # map_pin, restaurant_card, map_filters_sheet (D44)
└── screens/                   # map (the first tab, D44), restaurant (a stored restaurant's
                               # page, D44), venue_search (Explore, at /explore since
                               # D44: a website field and the way to Scan; no list, D61), menu,
                               # waiter_card_sheet, settings (no key section since
                               # D32), saved (the Recent tab: the visit
                               # history joined to the cache, #48, #313, D23) and
                               # scan (paste, QR, and photographs, images or a PDF,
                               # read by the backend, D33; "not available yet"
                               # with no backend or no Tesseract there, D32)

test/                          # mirrors lib/, plus architecture/, fakes/, fixtures/, l10n/,
                               # golden/ (golden_drift_test.dart: committed goldens == fresh export, D25)
integration_test/flows/        # flow tests + flow_support.dart (same-directory helper)
tool/                          # check.sh (the gate), coverage_gate.sh, gen_coverage_helper.sh,
                                # record_wolt_fixture.sh (issue #22),
                                # golden/ (golden_corpus.dart + golden_export.dart: the parity
                                # corpus the Python port replays, D25)

backend/                       # optional local FastAPI service (D11, D12, D25, D31) — see backend/README.md
├── app/                       # main.py, config.py, routers/ (health, website, menus — chat
│   │                          # is gone since D32; proxy, discovery, venue_menus and venues
│   │                          # since D39 — plus the D25 classify, text_menu, scan,
│   │                          # website_menu; D31 admin: GET /v1/admin/metrics), services/
│   │                          # (plus classify, scan, analysis_cache, ...; D31: keton_classify,
│   │                          # prediction_log (in the store, D47), metrics, model_bundle (the fetch
│   │                          # tool's logic; the server never calls it, #520))
│   │                          # D36: scan_improve (the background job queue, #567),
│   │                          # surya_improver (the improver and BackgroundClassifier, #561),
│   │                          # surya_server (HTTP to a Surya llama-server, #564)
│   │                          # D47: routers/map_tiles (GET /v1/map/tiles, /v1/map/clusters),
│   │                          # services/tile_cache (the cells in memory, ETags)
│   ├── store/                 # D47: one store interface (base, geohash), sql (today's tables),
│   │                          # firestore_store over the Documents seam (documents: in-memory
│   │                          # and read-counting stand-ins; firestore_documents: the only
│   │                          # google.cloud.firestore importer, lazy), factory (STORE_BACKEND)
│   ├── keto/                  # the Python port of the Dart menu logic (D25); vocabulary.json is a
│   │                          # byte copy of the golden; imports no web, HTTP or database code
│   ├── model/                 # Keton's serving code (D31), pure like keto/: dish_input (+ schema),
│   │                          # sources/ (wolt, tenbis, text, website converters), dish_text,
│   │                          # runtime (the only onnxruntime/tokenizers importer), runtime_state,
│   │                          # decision, templates, keto_choice, word_bank (+ word_bank.json), compose,
│   │                          # bundle_pin (verifies a bundle against its pin, #520), copy_fingerprint
│   ├── platforms/             # Wolt/10bis menu and Wolt venue mappers (ports, D25)
│   ├── reading/               # the scan reader (D33): words, structure (pure, synthetic-box
│   │                          # tested), pdf (pypdfium2), images (JPEG/PNG wrapped as a PDF,
│   │                          # Lanczos upscale), tesseract (subprocess, TSV), tessdata (the
│   │                          # tessdata_best pins and folder, #571), reader; D36 (off by
│   │                          # default): surya, surya_blocks (#564), loop_guard (#566),
│   │                          # readable (#565), surya_structure (#569), lexicon_fix (#570)
│   └── website/               # website locator, JSON-LD and HTML reader (port, D25)
├── tools/                     # (vision_smoke.py, #88's Gemini check, deleted by D32); D31:
│                              # model_eval, prediction_stats, word_bank_seed, word_bank_mine,
│                              # keto_choice_measure, build_dish_text_fixture; #505/#506:
│                              # ocr_read, ocr_eval (--served scores app.reading on #505's pages);
│                              # fetch_model_bundle (#520), model_bench (#532), model_int8 (#508);
│                              # fetch_tessdata (the tessdata_best models into tessdata_best/, #571)
├── tests/                     # respx-mocked; no real network call; fixtures/golden/ (12 documents);
│                              # keton_bundle.py builds a stand-in bundle; fixtures/model/ (D31)
└── check.sh                   # mirrors tool/check.sh; its own required CI job (replays the goldens)

ml/                            # Keton's training code (D31, #513): untracked except README.md,
                               # requirements.txt and the files under ml/tags/ that .gitignore
                               # re-includes one by one (train_tags, derive, decide, export_onnx, ...)
docs/KETON_EVAL.md             # the served Keton path scored on dev, test and gold (#533)
docs/KETON_BUDGET.md           # Keton's measured latency and memory, the chosen defaults (#532, #552)
docs/KETON_HOSTING_FIT.md      # which free tiers fit Keton, on paper (#537)
docs/DEPLOY_CLOUD_RUN.md       # the Cloud Run guide and its cost cap (#666), never yet run
deploy/cloud-run/              # its image, scripts (config.sh holds the cap) and the kill
                               # switch (a Cloud Run function); check.sh is a CI job
docs/MODEL_RELEASE.md          # naming, gate, publishing, pinning and rollback of a bundle (#538)
docs/KETON_ON_PHONE.md         # a desktop simulation of Keton on a phone, int8 (#508)
docs/OCR_RESEARCH.md           # the free Hebrew readers measured (#505)
docs/OCR_PHOTO_BAKEOFF.md      # the photo reader bake-off and its recommendation (#572, D36)
```

`architecture.md` §5 carries the same `lib/` tree with the layer-rank rules the
architecture test enforces.

### Setup and the gate

See `docs/RUNNING.md` for the full run guide (the app, the backend, the
`--dart-define`, builds and troubleshooting); the essentials:

```bash
flutter pub get
tool/check.sh          # format, analyze --fatal-infos --fatal-warnings, tests, 80% coverage gate
flutter run -d chrome  # web; live menu fetching needs the backend running, see architecture.md §13
flutter run -d <device>
```

For website menus, scans and Keton's analysis, run the backend first
(`backend/README.md` has the full setup and a manual end-to-end check; no
build reads Wolt or 10bis menus since D61):

```bash
cd backend && cp .env.example .env   # settings: backend/README.md (no model key since D32)
uv sync
uv run uvicorn app.main:app --reload --port 8000
```

```bash
flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000
```

With no backend running and no define set, the app still works exactly as the
fully client-only version did (D11), minus Wolt and 10bis, which no
platform reads since D61, and every
platform falls back to the on-device rule engine for classification. Since D32
no build needs or accepts a model key, and the backend's analysis is Keton or
its rules (`backend/README.md`).

**Flutter 3.50.3 / Dart 3.14.3**, pinned in `.github/workflows/ci.yml` and
`pubspec.yaml`; bump both in one commit. `tool/check.sh` runs exactly what the
`quality` and `test` CI jobs run — run it before pushing.

An **info-level lint fails the build** (`--fatal-infos`), including the 80-column
limit and `public_member_api_docs`, in `test/` and `integration_test/` too.

### Traps that already cost time

The long form is in `HANDOFF.md`; these are the ones that bite while writing code.

- **Dart's `\b` is ASCII-only.** `RegExp(r'\bפסטה\b')` matches nothing, so a Hebrew
  vocabulary built that way is silently dead while English tests pass. Hebrew triggers
  use unicode lookarounds: permissive left (grammatical particles), strict right.
- **`material.dart` exports its own `MenuController`** in this SDK. Import it with
  `hide MenuController` when you also need ours from `state/`.
- **Flutter 3.50 deprecates `package:flutter/material.dart`** for the standalone
  `material_ui` package, which the app has not adopted. Every Material import
  carries the two lines above it (a reason, then
  `// ignore: deprecated_member_use`); a new file needs the same pair or
  `--fatal-infos` fails it. `analysis_options.yaml` says why and how to migrate.
- **`services/` may import neither `dart:io`** (breaks `flutter build web`) **nor
  `package:flutter/services.dart`** (breaks the architecture test). So no
  `SocketException` — use `ClientException` — and no `PlatformException` by name.
- **No constructor reached from `di.dart` may perform plugin I/O.** Pass a closure
  invoked on first use, as the Hive and preferences wiring does; `di_test` asserts it.
- **A `ListView` builds lazily**, so widgets below the fold are absent from the element
  tree and `find.text` finds nothing. Scroll first, or use a `Column` for short screens.
  **And a sliver wholly below the fold is "offstage" to a finder even when its
  children are built** in the cache extent: `find.text` skips them unless you
  pass `skipOffstage: false` or bring the list into view first. (D27's lazy
  Discovery list, `SliverVenueGrid`, went with Explore's list in D61.)
- **A web flow test's imports must be same-directory or `package:`** — `flutter drive`
  roots the compile at the test file's own directory. Only `flutter drive` catches a
  violation; `flutter test` and `flutter build web --target=…` both pass regardless.
- **A dish's kind (food, drink, extra, notice; D21) is computed, never
  stored.** `utils/dish_kind.dart` reads it from the heading and the name;
  do not add a field to `Dish` or a column to the Hive cache for it, and
  reduce an analysis to counts only through `VerdictCounts.of`.
- **A field that lives on `Menu`/`Dish` never needs a `schemaVersion` bump**
  (`MenuAnalysed.currentSchemaVersion`, Python `ANALYSIS_SCHEMA_VERSION`, both
  1) — bumping it re-analyses every cached scan through the text classifier
  and loses the pages (D22). There is no reply schema any more (D34).
- **A scan's ref is its content fingerprint (D23); never key one on the
  clock.** The server's reader addresses a read menu `scan/<menuFingerprint hex>`,
  the paste scheme, so the same dishes are one entry. **And "in the cache" ≠
  "visited":** a visit is recorded only in `MenuController.open`, and the
  Recent tab lists the history, not the cache.
- **Only `/v1/me` (and the operator's `/v1/admin/*`) may read an
  `Authorization` header (D50).** A new route takes `reject_authorization`,
  or `require_user` when it needs an account; `test_accounts.py` walks every
  router and fails on a route that does neither. In the app only
  `services/account/account_client.dart` may write the header's name, and
  only `firebase_auth_service.dart` may import a Firebase or sign-in
  plugin; nothing may start Firebase at launch (`AccountHintStore` decides
  whether a restore is worth it). Never log or store the ID token or the
  uid, and never read a name or email from the provider.
- **Never put the install id beside content (D24).** `/v1/menus` reads it for
  rate limiting and deletes it; `stored_menus` has no column for it and no log
  line carries it.
- **Never store an upload's analysis (D55).** `POST /v1/menus` checks the
  analysis it is sent and drops it; the row gets `own_analysis`'s (the
  analysis cache's Keton analysis, else one Keton inference, else none). Only
  the operator's seed stores what it sends. A test that uploads and expects
  a stored analysis installs `tests/server_engine.py`'s stand-in engine. And
  every store write spends the server-wide cap (D56, `StoreWriteCap`): a new
  write path calls `app.state.store_write_cap.spend()` first.
- **Any change to the Dart vocabulary, normaliser, rules or the corpus needs
  `flutter test --dart-define=UPDATE_GOLDEN=true test/golden` and a Python
  replay (`backend/check.sh`) (D25).** The corpus is 12 documents since D34
  (no `prompt.json` or `parser.json`). `golden_drift_test.dart` fails CI if
  the committed goldens differ from a fresh export; after regenerating, copy
  the new `vocabulary.json` to `backend/app/keto/vocabulary.json` (a test
  pins them byte-equal). A change that should retire stored analyses needs a
  `schemaVersion` bump (weigh D22's cost) or waits out the 7-day TTL; a
  Keton copy change retires them through the copy fingerprint (#551).
- **Every English non-keto base matches its regular plural (`s`/`es`,
  #274), and a drink takes its heading's base (D30).** Never add a plural
  entry (a test pins it); the singular's guard and label cover it. The
  heuristic classifier needs the dish's category heading, so classify
  through the menu, not a bare dish list.
- **Python parity (D25): `re.ASCII` for Latin `\b`, the `regex` module for
  `\p{}`, UTF-16 code units for the 300-char caps and the fingerprint, Dart's
  `trim` not Python's `strip`.** Also Dart's one-to-one lowercasing (no final
  sigma, `İ`→`i`), `toStringAsFixed(1)` ties-up for the keto score, `round()`
  half away from zero, and `Uri.toString()` escapes for website links. Dart is
  the source of truth; the list is in the `backend/app/keto` docstrings.
- **A fallback chain falls through only when the backend could not answer
  (D25).** Website menus: `backendUnreachable`, `backendUnavailable`,
  `backendRateLimited` and `offline` (#608, #700). Venue search
  has no chain since D39. Since D32 there is no
  classifier, scan or chat chain: a text menu's `/v1/classify` failure (any
  reason but `noDishesFound` and `unsupportedLanguage`, D40) goes to the
  router's rule engine, stamped with
  that reason, and a scan has no fallback at all. A server-stamped
  `rules(reason)` is an answer and is not retried on the device. Put a new
  failure reason on one side deliberately: the switches have no `default`.
- **Nothing reads Wolt or 10bis, on any platform (D39, D61).** There is no
  quick score, venue search or Discovery card; `UnreadPlatformAdapter`
  answers `platformNotRead` for both sources and sends nothing. Do not add a
  Wolt or 10bis route, proxy, adapter, upload or venue search back, on the
  backend or the device, and do not read a platform's image URL:
  `RESTAURANT_SOURCES.md` §2.3. A Wolt or 10bis link must reach the
  not-read page, not `blockedByBrowser`, which is a website read in a
  browser with no backend. The two menu mappers stay: the goldens and
  Keton's tooling read them.
- **A `KnownPlace.id` is stored on the device (D26); never change or reuse
  one.** A chosen street (D28) is stored beside it as
  `AppSettings.discoveryStreet`; the two are never both set, so write them
  together (`RestaurantMapController._saveChoice`, the map's picker; Explore
  has no picker since D61).
- **The picker sends nothing while the user types (D28).** The street search
  runs only from its explicit action; do not debounce it onto the text
  field. The Photon dedupe rule lives twice, in `photon_place_mapper.dart`
  and the backend's port: change both together.
- **A menu reaches the shared store only once its restaurant is named
  (D46, #651).** `MenuController.namePlace(place, share: true)` uploads it
  keyed `place/<RestaurantPlace.id>` with `latitude`, `longitude`,
  `address` and `place_id`; `open` re-uploads only a shared place's news,
  and a rename uploads nothing. The place lives in the visit history
  (`VisitEntry.place`), never on the `Menu`, so a scan's ref stays its
  fingerprint. The restaurant search, like the street search, runs only on
  an explicit tap.
- **Explore is not the first tab any more (D44).** A flow that starts on
  Explore uses `pumpAppOnExplore`, and one that comes back to it
  `backToExplore` (`flow_support.dart`); a test that taps the Map tab and
  expects Discovery finds the map. The map's toggle reads "Map" like the
  tab: scope a finder to `MapScreen`.
- **The backend keeps nothing outside the store interface (D47).** A route
  or service that stores, caches or logs goes through `app.state.store`
  (`backend/app/store/base.py`), never a table or a Firestore client of its
  own, and a new behaviour gets a case in `tests/test_store_contract.py`,
  which runs it on SQL, the in-memory stand-in and the emulator. Only
  `firestore_documents.py` may import `google.cloud.firestore`, inside a
  call. A Firestore document holds at most 1 MiB: big fields are exempt
  from indexing in `deploy/cloud-run/firestore.indexes.json`, and a new
  queried field may need an index there. A pin id is `place_` plus the
  URL-encoded place id: decode it, never split on `_`.
- **A test cannot `pumpAndSettle` while a loader is on screen (D29):** the
  orbit and the skeleton sweep repeat forever. Pump single frames while a wait
  is held open, release it, then settle. And the food shapes live twice, in
  `widgets/keto_foods.dart` and `web/index.html`: change both.
- **A control given a hand-written label needs `ControlSemantics`, not a bare
  `Semantics(excludeSemantics: true)` (#642).** Excluding the children hides
  the `InkWell`'s `Focus` with them, so the node is not focusable: on the web
  it gets no `tabindex` and the screen reader stays on the row or control
  before it while Enter acts on this one. `widgets/control_semantics.dart`
  puts the focus back; pass `onTap` too, since the tap is hidden as well.
- **Open every modal sheet with `showKetoClubSheet` (`widgets/app_sheet.dart`),
  never `showModalBottomSheet` (#224, #643).** It caps the width at 560px,
  is scroll-controlled, and wraps the content in a closed-loop focus scope,
  so Tab goes round the sheet instead of leaving the app on the web (where
  Escape then stops working). `showDialog` takes
  `traversalEdgeBehavior: kModalTraversalEdgeBehavior` for the same reason.
  No test enforces either.
- **CI drives the flows in four shards, one compile each (#453).** A flow file
  must be `integration_test/flows/*_flow_test.dart` for `tool/flow_shard.sh` to
  pick it up, and must leave nothing behind: the flows of a shard share one app
  process and one browser tab. `FLOW_TEST_CONVENTIONS.md`, "CI/CD Integration".
- **Serialise test runs when several agents share a worktree:**
  `flock /tmp/ketoclub.lock -c 'flutter test …'`.
- **Nothing may call Gemini, or even name it in `lib/` (D32) or the backend's
  sources (D34).** `test/architecture/import_rules_test.dart` fails on
  `/v1/chat`, `googleapis.com`, `generativelanguage`, `x-goog-api-key`,
  `flutter_secure_storage` or case-insensitive `gemini` anywhere under `lib/`,
  ARB and generated l10n included — so new copy, comments and identifiers may
  not say "Gemini" either. `no_language_model_test.dart` fails on a retired
  LLM name under `lib/` (`LlmEngine`, `MenuResponseParser`,
  `netCarbsEstimate`, `CarbBudgetController`, …) and on "gemini" in any source
  file under `backend/app/` or `backend/tools/`; `backend/tests/test_no_gemini.py`
  covers the backend too. On the server, `CLASSIFIER_ENGINE=keton` means the
  analysis cache, Keton, the rule engine; `off` means the rule engine stamped
  `notConfigured`; a missing bundle or unlisted source gets the rules stamped
  `notConfigured`. `engine_plan` in `backend/app/services/classify.py` is the
  one place that decides; do not add a second.
- **The Keton bundle is never committed, and its version is in the cache key
  (D31).** `model.onnx` (563 MB, fp32), `tokenizer.json` and
  `model_card.json` live outside git, in a folder named by
  `MODEL_BUNDLE_PATH`; `.gitignore` ignores `backend/bundle/` (the local
  folder `tools/fetch_model_bundle.py` fills), but a bundle kept anywhere else
  in the tree is not covered, so check `git status` before committing near one.
  The bundle is pinned by `MODEL_BUNDLE_VERSION` and `MODEL_BUNDLE_SHA256` (the
  sha256 of `model_card.json`, which records the other two files' digests). Tests build a
  stand-in (`backend/tests/keton_bundle.py`). A Keton analysis is cached
  under `keton-<card version>+<copy fingerprint>` (an LLM one had
  `GEMINI_MODEL`, D32), so a new bundle must carry a new card version or it will
  be served the old bundle's cached verdicts for 7 days. The fingerprint
  (#551, `backend/app/model/copy_fingerprint.py`) hashes
  `backend/app/keto/vocabulary.json` and `backend/app/model/word_bank.json`
  at import, so a copy change retires cached Keton analyses on restart by
  itself: never bump `SCHEMA_VERSION` for one. It does not reach
  `stored_menus`. The runtime also refuses a card whose
  `text_format_version` is not `TEXT_FORMAT_VERSION` (`dish_text.py`).
- **Keton's copy lives in `constants.dart`, and Python reads it from the
  vocabulary (D31, #523).** `ketonWaiterLines*`, `ketonWhy*`,
  `ketonChooseOptions*` and their siblings are exported to
  `vocabulary.json`'s `keton` section, so a wording change is a Dart change
  plus the golden steps above (regenerate, copy `vocabulary.json` to
  `backend/app/keto/`, run `backend/check.sh`). Nothing on the device renders
  them. The `why`, named-word, hidden-carb source and choose-options lines were
  approved by the owner on 2026-12-08 (their names still say draft).
- **The word bank must hold every word of the rule vocabulary (#548).** Every
  key of `carbModifiers*`, `nonKetoBases*` and `doughBases*` must be in
  `backend/app/model/word_bank.json` with the facts it explains, written by
  hand; `test_every_vocabulary_seed_word_is_in_the_bank` fails otherwise. After
  a vocabulary change run `uv run python tools/word_bank_seed.py` and add
  each word it prints.
- **A new Keton source needs a converter and a `KETON_SOURCES` entry (D31).**
  Add a converter under `backend/app/model/sources/`, register it in
  `CONVERTERS`, add a fixture test; then a deployment lists the source in
  `KETON_SOURCES`. A source with no converter, or not listed, gets the rule
  engine, never Gemini. The default lists every source with a converter
  (the owner's decision on #504), so a new converter joins the default too.
- **The prediction log never holds an install id (D31, #535).** The D24 rule
  again: the install id keys Keton's bucket and nothing else. A record holds
  the dish input, Keton's output, the bundle version, the source and a time;
  no IP, header, request or venue. Adding a key means `RECORD_KEYS` and
  `prediction_record` in `backend/app/services/prediction_log.py`, and the
  privacy text in `architecture.md` §11.
- **Ask the engine, do not test its type (#518).** Use
  `AnalysisEngine.countsAsAnalysis` (Python: `counts_as_analysis`), the one
  predicate left (`answersQuestions` was deleted by D32, `estimatesNetCarbs`
  with `LlmEngine` by D34, and `engine_predicate_test.dart` with them). A
  Keton result is stamped `ModelEngine`, and an app older than #514 cannot
  read it.
- **The scan reader (D33) runs PDFium under one lock and Tesseract as a
  subprocess; no test may need either a real menu or Tesseract.** Every
  pypdfium2 call holds `app.reading.pdf.PDFIUM_LOCK` (PDFium is not
  thread-safe, and reads run in worker threads). `structure.py` is pure and
  is tested on synthetic word boxes (`tests/reading_support.py` builds
  PDFs, PNGs and Tesseract TSV by hand); the one real-Tesseract test skips
  unless `TESSERACT_CMD` is set in the environment. Score a reader change
  with `backend/tools/ocr_eval.py --served` on #505's pages in
  `ml/eval_505/` (never commit those pages or their truth), and report every
  page: tuning to one page has already broken others. No dish word may reach
  a log line: the scan log carries counts only, and a test pins it.

## Implementation notes — how it actually works

The section this replaces described a heuristic-first design that predates the code.
`architecture.md` §6 and §9 are the real reference; this is the short version.

1. **Two classifiers behind one interface.** `MenuClassifier.classify(menu)` is one
   call per menu, never one per dish — the backend spends a per-install bucket
   on every analysis (D6, D25). Since D32 the two are `BackendMenuClassifier`
   and `HeuristicMenuClassifier`, on every platform
   (`menuClassifierFor` in `di.dart`). `RoutingMenuClassifier` chooses: consent
   withheld means the heuristic stamped `consentWithheld`; offline means the
   heuristic stamped `offline`; otherwise `POST /v1/classify` (Keton or the
   server's rules), falling back to the heuristic on any failure but
   `noDishesFound` — `offline`, `timeout`, `rateLimited`, `badResponse`,
   `unavailable`, `backendUnreachable`, `notConfigured` — with that reason
   carried through so the UI can say why. With no backend URL the backend
   classifier answers `notConfigured` without I/O. `apiKeyMissing` and
   `apiKeyRejected` are deleted (D32); since D34 a cached rules stamp naming
   either reads as no analysis, and the menu is classified again. A **sibling interface, `ScannedMenuClassifier`**,
   serves the Scan tab's photographs and PDFs (D15): with a backend,
   `RoutingScannedMenuClassifier` applies consent and connectivity in front of
   `BackendScannedMenuClassifier` (`/v1/scan`, which since D33 reads the pages
   with no tokens and classifies them on the server, Keton or its rules; 503
   `notConfigured` from a server with no Tesseract for photographs); with
   none, `UnavailableScannedMenuClassifier` answers `notConfigured` and sends
   nothing (`scannedClassifierFor`). There is **no device fallback**: the
   device has no reader, and since D33 the server's own rule engine can
   answer a read scan. The page bytes live only in memory (`ScannedPagesRegistry`), never in the Hive
   cache. Pasted text needs no sibling: it becomes an ordinary `Menu` through
   `TextMenuSource` (D18). **Keton exists on the server only (D31)**: a Keton
   result arrives from the backend as a `ModelEngine`-stamped analysis that the
   device does not retry. On the server, `CLASSIFIER_ENGINE` picks the order:
   `off`, the rule engine stamped `notConfigured` (D32); `keton`, cache, Keton,
   rules.
2. **A backend analysis is untrusted input.** There is no model reply to parse
   any more (D34 deleted `MenuResponseParser`, whose eight rules are §9.4's
   record). `MenuAnalysed.tryFrom` reads the server's analysis tolerantly and
   returns null rather than throwing; the backend adapter drops an analysis
   made under other options or another `currentSchemaVersion`, and the
   device then classifies the menu itself. Keton composes its dishes from
   the menu it was sent, so it cannot invent one, and it lists what it could
   not place in `unclassified`.
3. **The waiter script *is* `AnalysedDish.modification`** — there is no separate
   generator. It is written in the **menu's** language, detected from the dish text,
   not the UI locale (§12): it gets read aloud to a waiter in that restaurant. That
   is why the heuristic's templates live bilingually in `constants.dart` rather than
   in ARB, a documented exception to "no user-facing literal in Dart".
4. **Adapters are split in two.** `wolt_adapter.dart` does HTTP; `wolt_menu_mapper.dart`
   is a pure JSON→`Menu` function tested against a fixture with no HTTP at all. A URL
   change touches one file, a schema change the other.
5. **Option text is part of what the classifier reads.** A dish's yellow-ness often
   lives in "choice of side", not the description. Refined by issues #191/#192:
   a non-keto base is matched only against the dish's own name and description,
   never its options, and an option value that names a removal ("No onions") is
   dropped rather than read as an ingredient.
6. **Everything at a service boundary returns a sealed result**, never throws, and
   every failure reason is distinct. Collapsing two reasons into one message is the
   bug §10 names; `failure_copy.dart` has a test asserting no two reasons share
   copy in either language.
7. **`di.dart` is the only file that constructs a concrete service**, and nothing it
   calls performs plugin I/O — see the traps above.
8. **No model key exists anywhere (D32).** No client and no server holds a Gemini
   key; `ApiKeyStore`, `GeminiChatClient`, `BackendChatClient` and Settings' key
   section are deleted. The architecture test asserts `/v1/chat`,
   `googleapis.com`, `generativelanguage`, `x-goog-api-key`,
   `flutter_secure_storage`, case-insensitive `gemini`, `openrouter` and
   `sk-or-` appear nowhere under `lib/`. The clients of the complete-result
   routes (`BackendMenuAdapter`, `BackendMenuClassifier`,
   `BackendScannedMenuClassifier`, `BackendVenueSearchService`) send the
   install id as `X-KetoClub-Install-Id` and never a key or an
   `Authorization` header, and
   each route name is pinned to its one client file (D25). The server's own
   secret is `ADMIN_TOKEN` (the operator route), server-side and never
   logged; `MONGODB_URI` went with MongoDB (D47), and Firestore is reached
   with the service's own identity, no key.
9. **The backend is a second implementation of the menu logic (D25).** The
   Python port under `backend/app/{keto,platforms,website}` is proven equal to
   Dart by the golden corpus, never trusted on its own: Dart is the source of
   truth, and a change to either side without the goldens fails a test. Until
   D32 the server analysed with the same prompt and parser and Gemini; since
   D32 it calls no model but Keton, and `off` is the rule engine; D34 deleted
   the prompt and parser on both sides. `/v1/scan`
   reads its pages with no tokens (`backend/app/reading/`, D33) and is
   classified like a paste, rules included; `/v1/text-menu` has no client
   caller yet. **Since D31 a
   Keton server** answers text menus from `backend/app/model/` instead: the
   decision trees are ported from `ml/tags/derive.py` and `decide.py`, the
   dish text is byte-identical to training (`dish_text.py`, pinned by
   `tests/fixtures/model/dish_text_rows.json`), and Keton analyses are
   cached (`counts_as_analysis`). A cache row written before #557 (an `llm`
   stamp or a `netCarbsEstimate`) fails validation and is a miss (D34). Keton
   spends its own bucket (`KETON_RATE_LIMIT_*`, 3/minute, 180/day,
   measured in #552; the analysis bucket is gone with Gemini, D32).

## Planning & Research Documents

**Core Documentation:**
- `architecture.md`: The authoritative architecture (a client app with an optional
  local backend, D11; the backend's classifier, Keton or its rules, with an
  on-device heuristic fallback and no Gemini, D2/D31/D32; adapters, storage, failure
  handling, decisions log). Read this before the README where they disagree
- `README.md`: Full project narrative, API endpoints, database schema, keto classification rules, Phase roadmap
- Engineering standards (SOLID, acyclic imports, clean code, tests, CI) are `architecture.md` §18. Run `tool/check.sh` before pushing; it runs exactly what CI runs.

- `backend_plan.md`: The Python (FastAPI) backend's design — why (CORS on web),
  the API contract, the client seams, and issues #94–#109 in priority order.
  `backend/` now serves `GET /v1/health`, the Wolt menu proxy (#95) and,
  since D25, the seven complete-result routes (§3.3); `POST /v1/chat` (#100)
  was removed with Gemini by D32. The Flutter app talks to it when
  `KETOCLUB_BACKEND_URL` is configured (#96, #102; every platform since D25) and
  behaves exactly as client-only otherwise. `architecture.md` D11, D12 and D25 (§14) are the authoritative
  record of what shipped; `backend_plan.md` is design history and its status
  banner may lag behind them.
- `ml/README.md`: how Keton was trained and exported (D31); `docs/KETON_EVAL.md`:
  the served Keton path scored. `architecture.md` D31 is the record of what
  shipped; the issue texts of epic #511 are planning, not the record.

**Research & Analysis:**
- `m16_menu_scanner_research.md`: Computer vision and OCR strategy for physical menu scanning
  (Phase 4). Its on-device OCR conclusion was **not** adopted: D15 had Gemini read the
  pages itself, D32 removed that, and D33 reads them on the server (a PDF's text
  layer, else Tesseract; #505 measured the candidates). Read it for the
  menu-photo failure modes
- `m15_meal_entry_research.md`: User flow design for meal logging and macro tracking
- `m15_openrouter_models_fix.md` / `m16_structured_output_fix.md`: LLM model evaluation and structured output schemas (if integrating AI for edge cases)
- `menu_api_research`: Platform API comparison and reverse-engineering notes
- `feature_prioratization`: Phase breakdown and feature prioritization

**Conventions:**
When reading research docs (m15/m16), note that prefixes indicate iteration/milestone markers—not all research conclusions are adopted, so verify against the `feature_prioratization` document and README roadmap before implementing.

## Project Phases

- **Phase 1**: menu ingestion, classification and waiter scripts → **Built and merged**
- **Phase 2**: geolocation and nearby search, plus the 10bis adapter → **Built.**
  `TenBisAdapter` is registered in `di.dart` (#134); `LocationService` (#37),
  the Wolt venue-search proxy (#123, #149) and `WoltVenueSearchService` (#39,
  #150) back a real Discovery screen (#40, #154; `architecture.md` D13).
  **D61 removed the platform half:** `TenBisAdapter`, `WoltMenuAdapter`,
  `WoltVenueSearchService` and Explore's venue list are deleted, and the map
  (D44) is the list of restaurants. The performance numbers (#65) still need
  a real phone — see "What is NOT verified yet". See `MILESTONE_CONVENTIONS.md` for the real
  GitHub milestone names — they differ from earlier drafts of this document.
- **Phase 3**: the backend (`backend_plan.md`) → **Foundations and hosted
  classification landed** (D11, D12: the Wolt CORS proxy and Gemini-backed
  chat, the latter removed by D32), and **D25 (#318–#335) extended it to
  complete results for every platform** (see the banner); D31 added Keton.
  Community database, user reviews, restaurant
  submissions and hosting beyond `localhost` → **Planned**
- **Phase 4**: Menu Scanning (one GitHub milestone, "Phase 4: Menu Scanning") →
  **Core built.** Paste-a-menu (#83, D18), image parts on `/v1/chat` and both chat
  clients (#170, D15), the `ScannedMenuClassifier` seam with `VisionMenuClassifier`
  and `RoutingScannedMenuClassifier` (#89), and the Scan tab's photo, image and PDF
  pickers alongside paste (#82), flow tests for the scan paths (#84), and website
  menus (#181, D19), and table QR codes (#182). **D32 removed the Gemini reader**
  and #88's Gemini vision smoke test is moot; **D33 (#506, #507) reads
  photographs and PDFs on the server with no tokens** (a PDF's text layer, else
  Tesseract) and classifies them with Keton. On-device OCR was dropped (D15; #81 closed as
  not planned). Configurable dietary
  rules are not Phase 4 work: they shipped earlier under Phase 2 (#56, #143).

- **Phase 8**: UI Polish & Desktop Web (one GitHub milestone, issues #221–#264,
  from `docs/UX_REVIEW.md`) → **Built and merged (PR #266).** The
  desktop web layout (content-width cap, venue grid, navigation rail, sheet
  width, two-pane menu, web shell) and the per-screen polish listed in the
  status banner above. Phases 5–7 exist on GitHub as milestones; see
  `MILESTONE_CONVENTIONS.md`.

Phase 1 and Phase 2 are built; `feature_prioratization` has the tier breakdown
for what Phase 3's remaining milestone (#105–#108) and Phase 4's open issues pick
up next.

## What is NOT built yet

- Tabit and Ontopo adapters. Wolt and 10bis are not read either since D61:
  `MenuRepository` has an `UnreadPlatformAdapter` registered for each
  (`di.dart`), which answers `platformNotRead`. The `PlatformMenuAdapter`
  interface and its shared contract suite already exist, so a new platform is
  a new adapter plus a registration in `di.dart`.
- **A reader on the device, or on a server without Tesseract.** Since D33
  the backend reads photographs and PDFs (#506, #507); a build with no
  backend, or a backend with no `TESSERACT_CMD`, still says "not available
  yet" for photographs (a backend without Tesseract still reads PDFs with
  text). A Tabit QR code answers "not supported yet" until the Tabit adapter
  exists (#176).
  Also not built: community features — venue ratings, reviews, submissions
  (Phase 3, `backend_plan.md` §5's milestone C). The shared menu store they
  would build on exists (D24), but nothing in the app reads it back yet.
- Backend hosting beyond `localhost` (issue #109, `architecture.md` §17.6). The
  backend is designed to be run locally by whoever has the repository checked
  out; nothing yet says where it runs for anyone else. Since D25 that also
  means a phone gets backend-served results only if someone runs a backend it
  can address; otherwise it falls back to the device path, which since D32 is
  the rule engine alone.
- A client for `POST /v1/text-menu`: the route exists (D25) but the Scan tab
  still pastes on the device.
- **Menu questions.** The "Ask about this menu" feature was deleted by D32,
  not hidden; it would need an engine that costs nothing to run.
- **Keton's delivery (D31).** Built since #541: the pin and its startup
  check (#520), the measured budget (#532), the hosting fit on paper (#537),
  the runbook (#538, run end to end for 0.5.1, D43) and the int8 measuring
  tool (#508), and the backend image (#171, #540: `backend/Dockerfile`,
  whose build fetches and verifies the bundle; built and run in CI with a
  stand-in bundle only, never with the real one). **Not built:** the
  mixed-language measurement
  (#534; English was measured by #550, `docs/KETON_ENGLISH_EVAL.md`, and 0.4
  scored 54% on it), delivery mode (#542) and learning from use (#543). Keton
  on the device (#508) is research; Keton for scans shipped with D33 (#507).
  Owner decisions still open: whether pasted menus are logged and whether the
  log's timestamp is rounded; the draft wording that is left (the Keton
  legend lines, the scan "Read from your pages" copy and pages note; the
  consent copy, `why`, named-word and "Choose: {options}" lines were approved
  on 2026-12-08);
  hosting.
- **The better photo reader (D36, epic #561) is built and joined but off by
  default.** Turning it on waits on #562 (where it can run for free; no free
  host has been measured, and desktop stand-in timings put every free place
  at or past 10 minutes a page, `docs/SURYA_HOSTING.md`). The owner accepted
  Surya's licence on 2026-12-08 (#563), and on 2026-12-16 decided that
  Surya stays off and the photo reader is Tesseract with `tessdata_best`
  only: since then that is the default (#571, D36's amendment).

Nothing above is stubbed — the files simply do not exist, which keeps them out of
the coverage denominator.

## What is NOT verified yet

Built, but not confirmed end to end, and not to be reported as done:

- **No tip has been bought (D51, #676).** The three consumable products do
  not exist in App Store Connect or Google Play Console yet, and
  `StoreTipStore` is proven against a stand-in for the `in_app_purchase`
  plugin only; no sandbox purchase has run on any device, and the web
  build's Buy Me a Coffee link has no address yet. `docs/TIPS_SETUP.md` is
  the person-run check.
- **No Premium purchase exists (D53, #664).** There are no store products
  and no store-backed `Entitlement`; the gates and the paywall have run
  against `FakeEntitlement` and `PreviewEntitlement` only, under
  `flutter-tester`. The paywall's copy is a draft.
- **The restaurant map (D44) has run against fakes only.** No build has
  read `GET /v1/restaurants` from a running backend (the route is on
  another branch, #652), no phone has shown the map, and no tile has been
  drawn outside a widget test. Whether OpenStreetMap's tile server is
  acceptable for a public release is an open decision.
- **The map's tiles (D48) have never met a server.** The client is proven
  against mocked HTTP, the cache against a temporary Hive box, the
  controller, screen and `map_tiles_flow_test` against fakes; the routes
  are D47's, built at the same time on another branch. A pin's id is
  read back into its stored menu's key (`refOfPin`: `place_<key>` is
  `place/<key>`, `ref_<source>_<key>` is that source and key, both
  percent-decoded, as D47's `restaurant_id` encodes them), and a `place/`
  page not found under one source is read under the other once.

- **The Gemini items are moot (D32, D34).** The 2026-09-28 smoke test (#165),
  the phones' never-run direct client (D17) and the never-sent image request
  (#88) described code that D32 deleted; D34 deleted the smoke responses
  with the parser fixtures.
- **D32's app change is evidenced by tests and `flutter-tester` flows only.**
  No phone or browser has run the no-Gemini build against a live backend:
  the Keton-served menu, the Scan tab's "not available yet" state, a scan
  read and classified by Keton (D33, `scan_keton_pages_flow_test.dart`) and
  Settings with no key section are pinned by flows over a faked backend. A
  cached `llm` analysis being re-classified after the upgrade (D34) is
  evidenced by tests over the literal old JSON, not by a device that had
  one.
- **QR scanning is evidenced by a fake scanner only; no device has run the
  camera.** `MobileQrScanner` (over `mobile_scanner`, in
  `lib/widgets/mobile_qr_scanner.dart`) is tested with a stand-in camera view,
  and `QrPayloadRouter` against a table of URL kinds; whether the plugin builds
  for Android and iOS is known only from CI, and how it decodes a real table QR
  code, in Hebrew or a small print, is unobserved.
- **The Scan tab's pickers and permissions are evidenced by fakes only.**
  `DevicePagePicker` (over `image_picker` and `file_picker`) and the iOS camera and
  photo-library permission strings (English and Hebrew `InfoPlist.strings`, not
  yet registered in Xcode, see below) have never run on a phone or a simulator.
- **The Wolt menu fixture is invented, in the real shape**
  (`wolt_inventa_menu.json`; issues #22, #168). Since 2026-12-08 the public
  repository holds no menu recorded from a real platform: the dishes, prices,
  ids and image URLs (`example.invalid`) are made up, while the keys, nesting,
  types, counts and joins are those of one real consumer-assortment reply
  recorded from a laptop on 2026-09-25 (the recording stays in git history).
  This environment still cannot reach `consumer-api.wolt.com`. The shape
  carries no currency (the mapper defaults to `ILS`) and every
  `subcategories` list in it is empty, so how the mapper flattens a populated
  one is inferred, not observed. No app build ever fetched a live
  assortment on a phone, and since D61 none will: the fixture serves the
  mapper and the goldens only.
- **The 10bis fixture is invented, in the real shape**
  (`tenbis_inventa_menu.json`, #468): 38 made-up dishes in the envelope and
  structure of one real `NextApi/GetRestaurantMenu` reply recorded from a
  laptop on 2026-11-13 and trimmed (the recording stays in git history). No
  app build fetched a live 10bis menu on a phone or through a running
  backend, and since D61 none does.
- **The not-read page (D61) is evidenced by tests and `flutter-tester`
  flows only.** No phone has pasted a Wolt or 10bis link or scanned a QR
  code naming one since the change, and no phone carrying a Wolt menu cached
  before it has been upgraded to see the stale banner.
- **Website menus (#181, D19) have never read a real restaurant site.** The
  locator, page reader and both fetchers are tested against synthetic HTML
  (`test/fixtures/website/`) and mocked HTTP only; no browser has run the web
  path and no phone the direct one. How often real Israeli sites carry
  JSON-LD menus, link a menu page or PDF, or render only with JavaScript is
  unmeasured. A website PDF is read by the scan reader since D33, tested
  against hand-built PDFs only.
- **The scan reader (D33) has read #505's 14 pages on one Windows laptop
  only**, with Tesseract 5 and its fast models from `ml/eval_505/tools`. No
  phone or browser has uploaded a page to a running backend, Tesseract has
  never run in a Debian container (#171), and the reading cost per page
  (about 2 s on that laptop, while a GPU job ran) is unmeasured on a server.
  The quality numbers are `architecture.md` D33's; on photographs it still
  loses dishes #505's rows reader found. Since 2026-12-16 it reads with
  `tessdata_best` (#571), measured inside the served reader on the same
  desktop only; no Linux container has read a photograph with it, and the
  page timeout's margin on a hosted core is unmeasured.
- **No physical iOS or Android device has ever run this app.** Screen-brightness
  raising for the Waiter Card in particular is evidenced only by a mocked method
  channel and a fake, and the location-permission prompt (approximate/precise on
  Android 12+, the "Never" path on iOS) is evidenced only by fakes. The Hebrew
  iOS permission strings (location, camera, photo library) exist on disk in
  `ios/Runner/{en,he}.lproj/InfoPlist.strings` (#169, #196, #205), but the
  one-time Xcode step that registers them with the Runner target
  (`docs/RUNNING_IOS.md`, "iOS Hebrew permission string") has not been done or
  checked, so until it is a Hebrew phone may still see the English prompt.
- **The performance budget numbers are unmeasured on a real device** (issue
  #65). `tool/perf_menu.dart` and its 16 ms-per-frame budget table
  (`tool/README.md`) exist, but the measurement itself needs a real phone on
  a real network — see `docs/RELEASE.md` §5.
- **The UI has been compared with the artboards on the web build only.**
  `docs/VISUAL_AUDIT.md` rendered every reachable screen at 390px, light and
  dark, English and Hebrew, against stubbed upstreams, fixed what diverged
  and lists what it left and why. It saw only rules-engine results (no
  model is reachable here) and no phone; token fidelity is enforced by a
  test, pixel fidelity by no test at all.
- **No real menu upload has run (D24).** `BackendMenuStoreClient` is tested
  against a mocked HTTP client and `POST /v1/menus` against an in-memory
  SQLite; no app build has posted a menu to a running backend, from a browser
  or a phone, and the upload rule in `MenuController.open` is evidenced by
  fakes only.
- **No backend-served result has run end to end (D25).** No menu, classification,
  scan or website read has gone through the D25 routes against a live backend
  with live Wolt (and, before D32, Gemini): the routes are proven against respx-mocked
  upstreams and the Dart clients against fakes, the Python port against the
  golden corpus. In particular, whether Wolt answers a server's IP as it answers
  a phone's is unobserved, and a non-2xx from Wolt is 502 `platformChanged`,
  which does **not** fall back to the phone. (The Wolt routes are gone since
  D39 and no platform reads Wolt since D61, so this is history.)
- **The location picker (D26, #443) is evidenced by fakes only.** No phone
  or browser has run it; since D61 it serves the map alone. The 42
  coordinates are approximate centres, checked only to lie inside Israel.
- **No street search (D28, #449) has run in a real browser or on a device.**
  The Photon mapper is tested against two replies recorded from a laptop
  (`test/fixtures/photon/`), both HTTP clients against a mocked client, and
  the picker and controller against fakes. Both clients have run against live
  services only from a throwaway `flutter test` on a laptop (the backend
  client through a local backend to Photon, the direct one to Photon; see
  D28), and Photon's CORS header was checked with a script, not from a
  browser. A backend without that route (404, or
  `PLACE_SEARCH_ENABLED` off) or one refusing a missing install id (400)
  reads as `backendUnreachable` and falls back to Photon; that path is
  proven against a mocked client only. Photon answers `403` to Dart's
  default `User-Agent`, so the direct client sends a KetoClub one on phones;
  a live `flutter test` run of the direct client then answered (see D28),
  but no browser has sent the web path's request, which carries no
  `User-Agent` of ours and relies on the browser's own being accepted.
- **`flutter drive` could not complete in this environment** (a
  chromedriver/Chromium mismatch; runs hang after "Debug service listening",
  including flows that predate D25), so the two new flows
  (`backend_classify_flow_test.dart`, `backend_fallback_flow_test.dart`) are
  proven only under `flutter-tester`.
- **Keton (D31) has run only on one Windows desktop.** The served path was
  scored there, CPU only, with the real bundle (`backend/tools/model_eval.py`,
  `docs/KETON_EVAL.md`: on test 89.8% accuracy, 92.1% green precision, 3 red
  dishes called green, 63.5% of true greens shown green; 122 of 130 gold
  dishes right), and the export's parity check passed (0 decision changes on
  512 dev dishes). Every test and flow uses a stand-in bundle and fakes. No
  hosted backend has loaded the bundle; no phone or real browser has shown a
  Keton result (`keton_waiter_card_flow_test.dart` and the Keton case of
  `backend_classify_flow_test.dart` drive a faked backend). Latency, memory and
  start-up were measured on one desktop (#532, `docs/KETON_BUDGET.md`), and
  the one-vCPU figures are that desktop pinned to one processor and doubled,
  not a host's. Nothing has run in a container, the bundle fetch has never
  downloaded from a real repository (nothing is uploaded), and the release
  runbook has never been followed. Its accuracy on English is 54% on 100
  dishes (#550); mixed-language dishes are unmeasured (#534).
- **No real Firestore has been used (D47).** The store, the map routes,
  the prediction log and `tools/prediction_stats.py` are proven on SQL, on
  an in-memory stand-in and against Google's Firestore emulator (locally
  and in CI); the emulator enforces no security rules, indexes, TTL
  policies, IAM or quotas. `deploy/cloud-run/firestore_setup.sh` has run
  only against a stand-in `gcloud` and `curl`, and no app build reads the
  tiles yet (D48).
- **The wider rule vocabulary (154 triggers, #525) was found on labelled
  menus and is tested against them** (`classification_rules_labelled_words_test.dart`).
  It changes rule-engine verdicts for every user; no live menu has been read
  with it on a phone or in a browser.
- **No Surya read has run on a host, and none has replaced a first reading
  outside the tests (D36).** The bake-off ran Surya by hand on one Windows
  desktop with a GPU, on 23 photos and one transcriber's truth; its CPU time
  (200 to 490 s a page) is from 8 desktop cores. The joined pipeline ran for
  real once, on that desktop's GPU with the real Keton 0.4 bundle (0.5.1
  serves since D43) and
  Tesseract, on two public #505 photo units: first answers in 6.0 s and
  4.3 s, improved answers in 19.8 s and 13.4 s, and both kept the first
  reading (it had more described dishes). The owner's photographs, where the
  bake-off measured Surya's gain, were not posted. The app's replacement is
  evidenced by fakes and a faked backend. Whether a free host reads a page
  fast enough is what #562 will measure.
- **The Cloud Run deployment and its cost cap (#666) have never met Google
  Cloud.** `deploy/cloud-run/` was run only against a stand-in `gcloud`, and
  its image was started only on a Linux machine (without its Tesseract
  layer, and with a stand-in Keton bundle); no budget notification has
  reached the kill switch. `docs/DEPLOY_CLOUD_RUN.md` §9 lists what is owed.
- **No human has reviewed this code.**
- The three colour pairs that failed WCAG AA contrast (green-on-green at
  4.08:1, light `ink3`-on-bg at 2.78:1, dark `ink3`-on-bg at 4.02:1) were
  fixed and are now pinned by `test/theme/contrast_test.dart`, along with
  every other `on`/surface pair `VerdictColors` produces — see the
  "Contrast fixes" note in `lib/theme/app_tokens.dart` (issue #64, the
  contrast half; semantics/RTL/large text are a later PR).

## Getting started

1. **`HANDOFF.md`** — what exists, what is unfinished and why, the traps.
2. **`architecture.md`** — the authoritative design. §16 is the build order —
   steps 6–7 added the backend, and steps 8–10 (the 10bis adapter, location and
   nearby search, platform setup) are now done too, modulo the fixture
   recordings and phone run in "What is NOT verified yet" above. What's next
   is Phase 3's remaining milestone (community database, reviews, submissions;
   `backend_plan.md` §5 milestone C, issues #105–#108) and the token-free
   scan reader's next steps (D33: photographs, the app's upload size, a scan
   rate limit before hosting). §14 has the decisions log D1–D65, §17 the open
   questions with the default the code follows.
3. The convention documents: `PR_CONVENTIONS.md`, `ISSUE_CONVENTIONS.md`,
   `MILESTONE_CONVENTIONS.md`, `UNIT_TEST_CONVENTIONS.md`, `FLOW_TEST_CONVENTIONS.md`.
   **Caveat:** the test-convention documents contain illustrative examples referencing
   screens and workflow files that do not exist (`HomeScreen`, `VenueListScreen`, a
   `test.yml` workflow). Their rules apply; their sample code does not compile.
4. `README.md` for the product narrative and the original keto vocabulary. Its
   classification pseudo-code is superseded — see `architecture.md` §6.2 and
   `lib/utils/constants.dart`, which fixed several defects in it.
5. `docs/RELEASE.md` — the pre-release checklist and device test matrix, for
   when a release is actually being cut.
