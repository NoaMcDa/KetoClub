# KetoClub — handoff after Phase 1, the Phase 3 backend, Phase 2, Phase 4's scan core, Phase 8, D25, Keton (D31), No Gemini (D32), token-free scans (D33), nothing left for a language model (D34), PDF shrinking (D35), the photo reader decision (D36), two Settings groups out (D37), Wolt and 10bis off the server (D39), no consent banner (D42), Keton 0.5.1 serving (D43) and the phone reading Wolt and 10bis no more (D61)

> **This page is history.** Its last full update was on 2026-12-16, and it uses
> the app's old name. For what is true today, read:
>
> - `CLAUDE.md`: what the app is, the rules and the commands. Each area has a
>   `CLAUDE.md` of its own with its traps (`lib/`, `test/`, `integration_test/`,
>   `backend/`).
> - `docs/STATUS.md`: what is not built and what nobody has verified.
> - `docs/decisions/`: every decision, indexed in `architecture.md` section 14.
> - `docs/SECURITY.md` and `docs/DEPLOY_CLOUD_RUN.md`: security and hosting.

Written at the end of the session that built Phase 1, updated at the close of
issue #36 after a second wave of parallel work substantially extended it,
updated again at the close of issue #97 after the Phase 3 backend foundations
and hosted-classification milestones landed (D11, D12), and updated once more
now that Phase 2's run (10bis, location and nearby search, the Discovery
screen, platform setup, and a run of features beyond those) has landed on top
of both, again for Phase 4's menu-scanning core (paste, photographs, PDF),
and once more for Phase 8 (the UI/UX review's 44 issues, #221–#264, built in
parallel on the `phase-8` branch, merged as PR #266), and for the menu
history and the shared menu store that followed it (#305, #306; D23, D24), and
for D25, the backend serving complete results to every platform (#318, #319,
#320–#335, branch `claude/d25-wave-4`), for Keton, the trained dish
classifier the backend can answer text menus with (D31, epic #511), for
the removal of Gemini from the app and the backend (D32, #557), for
scans read on the server with no tokens (D33, #506, #507), and for the
removal of what was left for a language model (D34, #557), for a PDF shrunk
on the device (D35), and for the decision on a better photo reader (D36, #572),
which is built and joined and off by default, and for the removal of two Settings
groups (D37), for the background second pass over a long menu (D38), and for direction B's removals from
`docs/RESTAURANT_SOURCES.md` (D39, branch `claude/keton-sources`), and for
the phone doing what the browser does with Wolt and 10bis (D61, branch
`feature/phone-like-browser-platforms`). The branch `claude/keton-epic` has been pushed and a draft pull
request, #573, opened on the owner's decision; it is not merged.
It says what exists, what is deliberately unfinished, and which
mistakes are already paid for so nobody pays for them twice.

`architecture.md` is the authoritative design. Where it and `README.md` or
`CLAUDE.md` disagree, architecture.md wins; where architecture.md and the code
disagree, that is a bug in one of them and §18.6 wants it fixed in the same pull
request.

---

## What shipped

**D69: the leftovers of the Wolt and 10bis readers are deleted (2026-12-23,
#821).** The Dart mappers, their Python ports, Keton's two converters, the
fixtures and two goldens, `tool/record_wolt_fixture.sh`,
`build_dish_text_fixture.py` and `POST /v1/text-menu` are gone. Entries below
that name them are history. `ml/README.md` says how to bring them back.

**D61 — A phone reads Wolt and 10bis no more: it does what the browser does
(2026-12-16, branch `feature/phone-like-browser-platforms`).** Read
`architecture.md` D61. The owner's decision: "We're removing the Wolt menus
from links on the phone: it becomes like in the browser. Don't change
Keton's training for now." No platform reads Wolt or 10bis: one
`UnreadPlatformAdapter` per source (`services/menu/unread_platform_adapter.dart`)
sends nothing and answers a new reason, `platformNotRead` ("Not available
in KetoClub" over "KetoClub does not open {platform} menus. …", with "Paste
or scan a menu" first, then "Copy link" and the way back). A pasted or
QR-scanned Wolt or 10bis link gets that page on a phone and in a browser
alike; `blockedByBrowser` is left to a website read in a browser with no
backend. Explore is the browser's layout everywhere (a website field,
"Paste or scan a menu", the Continue row, the drinks card) and lists no
venues; the map's link reads "More ways to open a menu". The terms' position
paragraph names no Wolt and is the same on every platform. Deleted:
`WoltMenuAdapter`, `TenBisAdapter`, `WoltVenueSearchService`, the Dart
`WoltVenueMapper`, `VenueSearchService`, `wolt_headers.dart`,
`browserUserAgent`, the `Venue` class, the venue card and grid, the
synthetic discovery fixtures and Explore's list flows. Kept: the Wolt and
10bis menu mappers, their fixtures and goldens (Keton's tooling and the
Python port read the same shapes; nothing under `ml/` changed). A Wolt menu
cached before the change still opens while fresh or pinned.

**D60 — Launch settings (2026-12-16, branch
`chore/launch-config-decisions`).** Read `architecture.md` D60. The deploy
defaults are the owner's: a $10 budget whose switch shuts the service down,
App Check in `monitor` and then `enforce-writes` about two weeks after
launch (`docs/DEPLOY_CLOUD_RUN.md` §15, `docs/RELEASE.md`), and the web
build on Firebase Hosting since D65 (`docs/DEPLOY_WEB.md`). The web build's
Content-Security-Policy is written per build by
`deploy/firebase-hosting/web_headers.py`: anything new the web build
fetches, frames or loads must be allowed there, and `web/index.html` keeps
no inline script or style. Checked in Chrome on a local build only;
nothing is deployed.

**D52 — Ten security controls (2026-12-13, four pull requests on branches
`claude/security-hardening`, `-app-check`, `-cloud` and `-report`).** Read
`architecture.md` D52 and `docs/SECURITY.md`: the audit of 2026-12-13, the
controls, what is still open, the owner's tasks (two-factor sign-in, GitHub
push protection and private vulnerability reporting, a 32+ character admin
token, App Check registration) and how to report a vulnerability. CI's
"Security scanning" job fails on a leaked secret anywhere in history or a
known-vulnerable locked dependency; fix by upgrading, and allow-list only a
finding that does not reach KetoClub, with its reason. Nothing has run on
real Google Cloud.

**D44 — The restaurant map is the first tab (#653, #654, #661, branch
`claude/map-main-page`).** Read `architecture.md` D44. The tabs are Map,
Scan, Recent, Settings. `MapScreen` shows the shared menu store's
restaurants (`GET /v1/restaurants`, #652) as pins with their keto score,
a card per pin, a List, on-device filters and a read-only restaurant page
(`/restaurant/{source}/{id}`); "Open the menu" caches the stored menu and
analysis and opens the ordinary menu screen. Discovery is at `/explore`,
linked from the List and from the card a build with no backend shows.
Tiles: `--dart-define=KETOCLUB_MAP_TILE_URL` (and
`KETOCLUB_MAP_ATTRIBUTION`), OpenStreetMap's server by default, an open
decision for release. Not built: clustering, "open now", cuisine, tips,
ratings and likes. Proven against fakes only.

**D43 — Keton 0.5.1 replaces Keton 0.4 (2026-12-10, #538, branch
`claude/keton-051-switch`).** Read `architecture.md` D43 and
`docs/KETON_0_5_1.md`. The owner signed off the nine-row gate (all pass
against 0.4; row 9, red dishes shown green, is new) and confirmed the
interval rule. The bundle is in the private Hugging Face repository
`keton` under the tag `keton-0.5.1`; every configured pin is
`MODEL_BUNDLE_VERSION=0.5.1`,
`MODEL_BUNDLE_SHA256=c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f`
(`backend/.env.example`, `docs/RUNNING.md`, the owner's
`ml/ui_test/run_backend*.sh`). `keton-0.4` stays on disk and under its tag
as the rollback (`docs/MODEL_RELEASE.md` §5, rehearsed, §7). No code
changed: the app's chip reads the version from the stamp. Known weak
spots: a restaurant website's green drinks (0 of 10 shown green) and one
gold dish labelled yellow shown green.

**D42 — No consent banner: using the app accepts the terms of use
(2026-12-08, issue #604, branch `claude/terms-604`).** Read
`architecture.md` D42. `ConsentDisclosureBanner`, `disclosureSeen`,
`SettingsSection` and Settings' two location sentences are deleted.
Settings → About has a "Terms of use" row opening `/terms`
(`lib/screens/terms_screen.dart`), whose paragraphs are picked per build
(backend or not, browser or phone) so each is true where it is shown.
Analysis is on from a fresh install with no prompt; the Settings switch
turns it off and says so in a snack bar. The browser messages no longer
mention a phone app. The terms copy is a draft; the Hebrew is a draft for
the owner's wording page. Keep the terms page, Settings' consent text and
the Scan tab's lines true together.

**#605 — Dishes still being checked are not counted (2026-12-08, branch
`claude/terms-604`).** While a long menu's second pass runs (D38), a dish
showing "Still checking" is in no tile, not in the keto score and under no
verdict filter; the quiet line says how many ("still checking 40 dishes").
They count once Keton's verdicts arrive or the job ends. The one rule is
`MenuController.isStillChecking`, fed by `followSecondPass` from the menu
screen's watcher. The "Showing" line under All counts food like the tiles
and names drinks and extras apart (QA F7). See `architecture.md` D38.

**D39 — Wolt and 10bis off the server, no quick score, no platform photos
(2026-12-08).** Read `architecture.md` D39 and `docs/RESTAURANT_SOURCES.md`
§5 step 1. The backend's Wolt and 10bis proxy, discovery,
`/v1/venue-menus` and `/v1/venues/*` routes, their services, settings, proxy
cache table, tests and the `wolt_venues` golden are deleted; `stored_menus`
keeps scans, pastes and website menus only, and old Wolt and 10bis rows are
deleted at startup (#603 added Tabit and Ontopo to both rules, and the
website reader now skips a menu link to any of the four platforms as if
absent: `lib/utils/platform_hosts.dart`, its Python twin and the golden
`website.platformHosts`). In the app: a phone reads Wolt and 10bis directly and
asks `/v1/classify` for the analysis; the web build answers
`blockedByBrowser` for both platforms and Explore says what works in a
browser, with ways to the Scan tab and a restaurant website (#574); Discovery fetches no menu for a card (the quick score,
`estimateMenuRepository`, `estimateClassifier`, "Quick score the rest" and
`BackendVenueSearchService` are gone); `Dish.imageUrl` and `Venue.imageUrl`
are gone and `PhotoTile` was a placeholder (deleted by D61); Wolt and 10bis menus are never
uploaded (`isStorableSource`). `tool/visual_audit/stub_upstream.py` went with
the routes it fed. **Left for the owner:** whether "paste a Wolt link" stays
(§6 Q1, and §5 step 4's "Find on Wolt" default), the phone's own Wolt list
and the open-data list that would replace it (§5 step 2, Overture Maps; not
built), `/v1/classify` and its caches still seeing Wolt dish text, Keton's
Wolt training data, the repository's history, users' own photos, and the
lawyer's questions (§2.4). The two recorded menus are replaced on
`claude/keton-fixtures`. **D61 (2026-12-16) answered the first two:** the
phone no longer reads Wolt or 10bis or lists Wolt's venues; it does what
the browser does.

**D38 — A long menu's dishes past `KETON_MAX_DISHES` are judged in a
background second pass (2026-12-08, branch `claude/keton-over100`).** Read
`architecture.md` D38. The capped answer is unchanged and carries an
`improvement` ticket with `kind: "dishes"` on `/v1/classify`,
`/v1/text-menu`, `/v1/scan`, `/v1/website-menu` and `/v1/venue-menus` (removed
by D39). A
`MenuImprovementQueue` (the generalised Surya queue in
`backend/app/services/scan_improve.py`) judges the tail with Keton
(`keton_classify.finish_tail`), taking the inference slot only when idle,
writes the whole analysis to the analysis cache and answers on
`GET /v1/scan/improvements/{id}`. The app follows the job with the
`ScanImprovementWatcher` (a "still checking the rest of the dishes" line) and
swaps the verdicts in through `MenuController.adoptImprovement`; a failed job
keeps the rules verdicts. No install id is held with a job. On by default;
`KETON_BACKGROUND_TAIL=false` answers as before. Not followed after an app
restart; never run against a live server.

**D37 — The net-carb limit and the dietary toggles leave Settings
(2026-12-07).** Read `architecture.md` D37. Settings no longer has either
group; `AppSettings` neither holds nor writes them, and every caller
classifies under the default options (6 g, no constraint), so an analysis
cached under other options is made again. `ClassificationOptions`, the rule
engine's dietary rules, the wire and the backend's options parsing are left in
place on purpose (removing them needs the goldens and the Python port changed
together; the owner has not decided). Two flow tests were deleted.

**D36 — Photos get a background reader (#572, epic #561; decided; built and
joined, off by default).** Read `architecture.md` D36 and `docs/OCR_PHOTO_BAKEOFF.md`. In short:

- **The decision.** On the owner's photos the served Tesseract reader agrees
  with a hand transcription on 41% of dishes; Surya 2.5 with small images
  scaled up reaches 64%. The plan: Tesseract answers a photo at once, Surya
  reads it again in the background and replaces the reading when better, a
  PDF's text layer stays as it is, and Qwen3.5-9B (Apache-2.0) is the fallback
  if the owner rules out Datalab's licence.
- **Built and joined, off by default** (`SCAN_PHOTO_READER=tesseract`;
  `surya` plus `SURYA_SERVER_URL` turns it on). `configured_improver`
  (`backend/app/services/scan_improve.py`) builds `SuryaImprover`
  (`backend/app/services/surya_improver.py`): a readable photograph (the
  gate's answer, #565, carried from the first reading's words) is read by
  Surya (#564, loop-guarded #566, word-fixed with `SCAN_WORD_FIX` #570),
  structured by position (#569), merged with the first reading's dishes of
  every page not improved, and classified. The job queue and
  `GET /v1/scan/improvements/{id}` are #567's; the app polls and replaces
  the first reading (#568, `ScanImprovementWatcher`).
- **Tesseract reads with `tessdata_best` only (#571, D36's amendment of
  2026-12-16).** `backend/app/reading/tessdata.py` pins `heb` and `eng` by
  sha256; with `TESSDATA_DIR` empty the server reads them from
  `backend/tessdata_best/` (git-ignored; `uv run python
  tools/fetch_tessdata.py` fills it), and when that folder lacks either file
  it logs `tesseract models=installed` and reads with Tesseract's own
  models. The image adds the pair with `ADD --checksum` as
  `/srv/tessdata_best` and a dpkg filter keeps Debian's `tessdata_fast` and
  `osd` files out. A change to the pins is a change to both the module and
  the Dockerfile (`tests/test_image_files.py` fails otherwise).
- **Keton from the worker thread.** `BackgroundClassifier` runs `classify`
  on the event loop (`run_coroutine_threadsafe`) under
  `ClassifyContext.background`: no install id, so no bucket, and a Keton
  slot only when one is free and no live request waits
  (`keton_classify.slot_when_idle`). Do not give a job an install id, and do
  not make the background path join the semaphore's queue: a live request
  would then wait behind it. The job id is redacted from the request log and
  uvicorn's access log; `/v1/admin/metrics` has a `photo_reader` block.
- **Checked:** the whole path against a fake Surya server and a fake Keton
  runtime (`backend/tests/test_scan_photo_pipeline.py`), and one real run on
  the desktop GPU on two public #505 photos (first answer 4 to 6 s, improved
  13 to 20 s, both kept the first reading). #562 timed Surya on the desktop
  CPU as a stand-in for small hosts (`docs/SURYA_HOSTING.md`: 3 to 10 min a
  page at 2 threads, 2 to 7 min at 4, about 1.7 GiB) and found no free place
  that meets 10 minutes a page; nothing has run against a hosted Surya.
  **Owner decision, 2026-12-16:** Surya stays off; the photo reader is
  Tesseract best only; revisit only if a free host becomes fast enough.
  `backend/tools/ocr_read.py` can run Surya by hand;
  `backend/tools/photo_bakeoff_tables.py` rebuilds the bake-off's tables (see
  `backend/README.md`, "Re-running the photo bake-off").
- **Surya's licence: accepted by the owner on 2026-12-08** (#563). The cap
  is $5M of gross revenue and $5M raised in total, not $2M, and it forbids
  use that competes with Datalab (`docs/SURYA_LICENCE.md`; read again,
  unchanged, on 2026-12-16, with what it means for Premium and tips in its
  section 13).

**D34 — Nothing left for a language model (#557; branch
`claude/keton-557c`).** Read `architecture.md` D34. In short:

- **Deleted, app and backend together:** the prompt builder and the reply
  parser (`menu_analysis_prompt.dart`, `menu_response_parser.dart`,
  `app/keto/prompt.py`, `parser.py`), their goldens and tests, and every
  `llm*` fixture; `LlmEngine`, `ClassifyingEngine.llm`,
  `LoadPhase.classifyingLlm` and the "Asking the AI…" line; the engine chip's
  and legend's AI branches; the carb budget (`CarbBudgetController`,
  `CarbBudgetField`, `legendBudget`), the dish card's net-carb chip, the
  waiter card's "after" line and `netCarbsEstimate` itself; `llm_configured`
  in `/v1/health` and the `llm` admin metrics.
- **Kept:** `NetCarbsChip` for the drinks guide, the stored setting name
  `estimationConsentGiven`, and `maxWhyLength` (Keton's `MAX_WHY_UNITS`).
  D34 also kept the net-carb limit setting and the dietary toggles; **D37
  removed both from Settings on 2026-12-07** (the rule engine's side stays).
- **Renamed:** `llmRequestTimeout` → `analysisRequestTimeout`;
  `MenuResponseParser.schemaVersion` → `MenuAnalysed.currentSchemaVersion`,
  and the vocabulary's `parserSchemaVersion` → `analysisSchemaVersion`, the
  value still 1; the scanned router's `vision:` → `reader:`.
- **Old data:** a device entry stamped `llm` (or naming a D32-deleted key
  reason) reads as its menu with no analysis and is classified again on
  open; a server `analysis_cache` row from before #557 fails validation and
  is a miss; a `stored_menus` row naming a gone engine is served with
  `analysis` and `score` null.
- **Website PDFs** are one request: the server's 502 `notConfigured` is
  `websitePdfUnread`, never retried with a phone's key.
- **Config:** unknown settings are ignored with one warning naming them, so
  an old `.env` with `GEMINI_*` starts; a typo in a live setting now warns
  instead of failing.
- **Copy:** AI wording names KetoClub's server, Keton or the reader instead,
  as drafts for #558, except the nine consent strings approved on 2026-12-08
  ("AI analysis" became "analysis"; the label is "Allow analysis"). The iOS camera and photo-library strings say photos
  go to KetoClub's server. The scan no longer announces an `llm` engine.
- **Tests:** `test/architecture/no_language_model_test.dart` replaces
  `engine_predicate_test.dart`; the golden corpus is 12 documents.

**D33 — Scans are read with no tokens (#506, #507; branch
`claude/keton-506`).** Read `architecture.md` D33. In short:

- **The reader** (`backend/app/reading/`): a PDF page's text layer through
  pypdfium2 5.15.2 (the one new dependency), else Tesseract 5 as a
  subprocess (`heb+eng`, `--psm 3`, TSV) on the page rendered in grey, a
  small picture scaled up with a Lanczos filter first. Tesseract is optional
  (`TESSERACT_CMD`, `TESSDATA_DIR`, `OCR_PAGE_TIMEOUT_SECONDS`,
  `SCAN_MAX_CONCURRENT_READS`); with none, photographs are 503
  `notConfigured` and PDFs with text are still read. Its models are
  `tessdata_best` since 2026-12-16 (#571; see D36 above).
- **The structurer** (`structure.py`, pure): positioned words to a `Menu` —
  right-to-left lines, columns, prices joined by position, names told from
  descriptions by font or by shape, wrapped lines joined, headings as
  categories, junk dropped, every dish with its page (D22).
- **`/v1/scan`** classifies the read menu as a paste: cache, Keton, rules,
  source `scan`. The rule engine can answer a scan now (amends D15). A
  website whose menu is only a PDF is read the same way, under `website`.
  Scans are counted in the admin metrics under `scan`.
- **The app** changed only its copy and tests: the scan line says "Read from
  your pages" (`scannedMenuReadFromPages`, replacing the "read by AI" key;
  the line is no longer shown since #622, the key is left unused)
  and the pages note asks to check names for misread words, both drafts for
  #558; `FlowScanServer.enqueueMenu` answers a read menu, and
  `scan_keton_pages_flow_test.dart` is new.
- **Measured** with `backend/tools/ocr_eval.py --served` on #505's 14 pages
  (in `ml/eval_505/`, never committed): Keton agrees with the truth on
  228/325 dishes against 224 for #505's best readers, with 100 junk entries
  against 311; Hebrew PDF pages 122/149 (was 118), Hebrew pictures 63/123
  (was 66), English 43/53 (was 40). Photographs recover fewer dishes than
  #505's rows reader (87 against 100 of 137). D33 has the per-page table.
- **Still drafts or open for the owner:** the two copy strings above, the
  `websitePdfUnread*` copy (rewritten by D34 to name KetoClub's server, still
  a draft for #558), a per-install scan limit and a queue deadline
  before hosting, the `VISION_*` setting names, and whether a partial read
  should say so.

**D32 — No Gemini (#557; Part A backend `claude/keton-557a`, Part B app
`claude/keton-557b`).** The owner, 2026-12-02: "remove the dependency on Gemini
completely." A deletion, not a switch; read `architecture.md` D32. Where a
section below describes Gemini, a key, menu questions or the device's model
fallback, it is history. In short:

- **The backend contract.** `/v1/chat` is gone. `CLASSIFIER_ENGINE=off`
  answers every text menu with the rule engine stamped `notConfigured`; no
  setting enables Gemini. `/v1/scan` answers 503 `notConfigured` until a
  token-free reader lands (#505, #506/#507), and a website whose menu is only
  a PDF answers as when the model is not configured. An empty Keton bucket on
  `/v1/classify` and `/v1/text-menu` is a 200 rules `rateLimited` result.
- **Deleted from the app.** `services/llm/` (`LlmChatClient`,
  `GeminiChatClient`, `BackendChatClient`, `FallbackChatClient`),
  `LlmMenuClassifier`, `VisionMenuClassifier`, `fallback_classifiers.dart`;
  the menu-question feature (model, answerer, parser, prompt, sheet,
  `MenuController`'s question state, the "Ask about this menu" action,
  `AnalysisEngine.answersQuestions`); `ApiKeyStore`, `SecureApiKeyStore`,
  `flutter_secure_storage`, Settings' key section and `SettingsController`'s
  key methods; `AppDependencies.apiKeyStore` and `menuQuestionAnswerer`;
  `apiKeyStoreFor`, `deviceChatClientFor`, `chatClientFor` and
  `llmClassifierFor` in `di.dart`; the reasons `apiKeyMissing` and
  `apiKeyRejected` (a cached rules stamp naming either reads back as
  `notConfigured`).
- **Text menus.** `menuClassifierFor` builds
  `RoutingMenuClassifier(BackendMenuClassifier, HeuristicMenuClassifier,
  Connectivity)` on every platform: consent, connectivity, `/v1/classify`
  (Keton or the server's rules), then the device's rule engine on any failure
  but `noDishesFound` and `unsupportedLanguage` (D40: an English menu is
  answered with a notice before anything is sent), stamped with the
  reason. With no backend URL the
  backend classifier answers `notConfigured` without I/O.
- **Scans.** `scannedClassifierFor`: with a backend,
  `RoutingScannedMenuClassifier` over `BackendScannedMenuClassifier`, no device
  fallback; with none, `UnavailableScannedMenuClassifier` (nothing sent). The
  Scan tab's "Photos & PDF" mode says "Reading photographs and PDFs is not
  available yet…" (in place of the pickers with no backend; on a
  `notConfigured` answer with one, no Retry). A website PDF on the device says
  "Reading PDF menus is not available yet." Paste, QR and website links work.
- **Old cached LLM analyses still open.** `LlmEngine` is a legacy stamp only:
  the AI chip and carb estimates show as before, there is no question action,
  nothing re-analyses it automatically (a scan would lose its pages, D22), and
  it ages out with the 24-hour cache unless pinned.
- **Kept as a follow-up.** `menu_analysis_prompt.dart`,
  `menu_response_parser.dart` and their goldens (the Python port is pinned to
  them; `MenuResponseParser.schemaVersion` is still checked), and
  `ClassifyingEngine.llm` / `LoadPhase.classifyingLlm`, which
  `BackendScannedMenuClassifier` still announces.
- **Guard rails.** Venue and place search read `installIdHeader` in
  `services/storage/install_id_store.dart`, where `BackendChatClient` kept it
  before. The architecture test fails on
  `/v1/chat`, `googleapis.com`, `generativelanguage`, `x-goog-api-key`,
  `flutter_secure_storage` or case-insensitive `gemini` anywhere under `lib/`,
  ARB and generated l10n included.
- **Copy (#558).** Approved by the owner on 2026-12-08: the nine consent
  strings, the scan notices, Keton's `why`, named-word, hidden-carb source,
  waiter and choose-options lines. Still drafts: the legend, the scan "Read
  from your pages" copy and pages note. Consent and privacy text in two
  variants, with a backend (`settingsConsentBody`: KetoClub's server
  analyses dish text itself, no outside AI service) and without
  (`settingsConsentBodyOnDevice`: nothing is sent); one scan disclosure,
  `scanScreenDisclosure`. Since D42 (#604) there is no banner and no
  position sentence in Settings: the terms page (`terms*` strings, drafts)
  holds both.
- **Flows.** `direct_gemini_analysis_flow_test.dart` and
  `menu_question_flow_test.dart` are deleted; `backend_fallback_flow_test.dart`
  lost its "Gemini directly" case; `backend_classify_flow_test.dart`'s two
  journeys now expect Keton (the scripted server's default) and absorbed its
  two Keton-only cases; the scan flows run over a scripted `/v1/scan`
  (`FlowScanServer`, `wireScanServer` in `flow_support.dart`), standing in a
  reader the server does not have yet. Every flow over `FlowBackendNetwork`
  asserts `strayHosts` is empty: no request to any host but the backend and
  Wolt. New: `no_language_model_flow_test.dart` (a Keton-served menu with no
  model, no `/v1/chat` and no key on any request; Settings with no key
  section, with and without a backend) and `scan_not_available_flow_test.dart`
  (the not-available-yet state with no backend and on a 503 `notConfigured`,
  and paste still working).

**D31 — Keton answers text menus on the backend (epic #511, branch
`claude/keton-epic`).** Read `architecture.md` D31 first; `backend/README.md`
is the operator's view and `docs/KETON_EVAL.md` the numbers. In short:

- **What it is.** Keton (0.5.1 since D43; 0.4 is described here) is a dish
  classifier trained on labelled Israeli
  Wolt menus (`ml/tags/`, #513), exported to one fp32 ONNX graph with a model
  card (`ml/tags/export_onnx.py`, #515; run `tags_v2_tags_r1/seed_2026`,
  exported 2026-12-01, parity passed with 0 decision changes on 512 dev
  dishes). The bundle (`model.onnx` 563 MB, `tokenizer.json`,
  `model_card.json`) is **not in git**. The owner chose a private Hugging Face
  repository `keton`, one tag per version, on 2026-12-02 (#520);
  `keton-0.4` was uploaded on 2026-12-08 and `keton-0.5.1` on 2026-12-10
  (D43), and `backend/bundle/` is git-ignored.
- **Where it runs.** On the backend only (`backend/app/model/`). With
  `CLASSIFIER_ENGINE=keton` and `MODEL_BUNDLE_PATH` set, the server's order
  for a text menu is the analysis cache, Keton, the rule engine
  (`backend/app/services/keton_classify.py`, #527); **no Gemini call on that
  path**, not even as a fallback. `KETON_SOURCES` (#536; default
  `scan,website` since D69, every source with a converter, since the
  owner's decision on #504 of 2026-12-03)
  lists the sources Keton answers; any other, or no bundle, gets the rules
  stamped `notConfigured`. `off` is the default and the kill switch. The device
  chain is unchanged. *(D32: `off` is the rule engine, and scans no longer
  reach Gemini.)*
- **The pipeline.** Each source converts to one Keton dish input, checked by
  one validator (#544; converters for wolt #516, tenbis #545, pasted text
  #546, website #547); a dish that fails goes to the rule engine. Then the
  dish text, byte-identical to training (#521), the ONNX runtime (#522), the
  decision code with its green guard (#517), and the composer (#524), whose
  texts come from templates in `constants.dart` exported in the vocabulary
  (#523), a named keto option (#525) and a word bank (#548).
- **In the app.** The stamp is `ModelEngine` (#514); the UI asks three
  engine predicates instead of testing types (#518). The chip reads "Keton
  <version>" ("Keton 0.5.1" since D43) and the legend has Keton lines (#528); the dish card shows Keton's
  reason line, with no carb chip and no carb budget (#529, #548; D34 deleted
  both for every engine); the dietary
  toggles are not applied (#526; D37 removed them from Settings); the "Ask about this menu" action is hidden
  (#531; D32 deleted it outright); the consent copy says the server may analyse dish text itself
  (#530).
- **Operator side.** An optional prediction log (#535; no install id; MongoDB
  until D47, now one document per analysis in the store, Firestore in the
  cloud, `PREDICTION_LOG_ENABLED`) with a read-only statistics tool; `/v1/health` reports
  `model_configured` and `model_version`; `GET /v1/admin/metrics` behind
  `ADMIN_TOKEN` (#539).
- **Measured offline** (#533): on test, accuracy 89.8%, green precision 92.1%,
  3 red dishes called green, 63.5% of true greens shown green; gold 122 of 130.
- **Also in this run, not Keton:** 154 new rule-vocabulary triggers (#525),
  which change rule-engine verdicts for every user. The system prompt did not
  change.
- **Built since #541:** the pin and its startup check (#520:
  `backend/app/model/bundle_pin.py`, `tools/fetch_model_bundle.py`), the
  measured budget and chosen defaults (#532, #552: `docs/KETON_BUDGET.md`),
  the hosting fit on paper (#537: `docs/KETON_HOSTING_FIT.md`), the release
  runbook (#538: `docs/MODEL_RELEASE.md`, run end to end for 0.5.1, D43)
  and the int8 measuring tool (#508: `tools/model_int8.py`,
  `docs/KETON_ON_PHONE.md`; no phone was used).
- **Built since (2026-12-16):** the backend image, #171 and #540
  (`backend/Dockerfile`; `backend/README.md`, "The container image"): its
  build fetches the pinned bundle and stops on any mismatch, and
  `backend/tools/check_image_build.sh` (CI's "Backend image (Docker)") builds
  and runs it with a stand-in bundle. The real bundle has never been built
  into it, and no image has been pushed or deployed. Its Tesseract reads
  with the `tessdata_best` pair only, added by sha256 (#571).
- **Not built:** #534 (mixed-language measurement; English
  is measured, 0.4 scored 54%, `docs/KETON_ENGLISH_EVAL.md`), #542, #543.
  Nothing is hosted, no real Firestore has been used (D47), the container
  has run only in CI with a stand-in bundle, and Keton has never run on a phone, in a real browser, or anywhere but one
  desktop, where its budget was measured.
- **Owner decisions still open:** whether pasted menus are logged and
  whether the log's timestamp is rounded; the draft wording that is left (Keton
  legend lines, the scan "Read from your pages" copy and pages note; the
  rest was approved 2026-12-08); hosting. (Which sources join `KETON_SOURCES` by default was
  decided on #504, 2026-12-03: every source with a converter. Where the
  bundle is published was decided on 2026-12-02.)

**D29 — every wait is one designed family (#450, #451).** Designed first on a
canvas in the KetoClub palette, then built: a steak, a fried egg and a lettuce
leaf orbit a dashed ring (`KetoOrbit`) on the web splash, on Explore's first
wait and the question sheet (deleted by D32) (`KetoLoader`, deleted by D61, with a rotating line of kitchen
talk), and on the menu's fetch and analysis (`KetoLoaderStrip`). Skeletons
gain a light sweep and the quick score a segmented bar. Reduced motion holds
everything still; a screen reader hears one status. A test cannot
`pumpAndSettle` while a loader shows. See `architecture.md` D29.

**D27 — the Discovery list is built lazily (#446).** A nearby search answers
hundreds of venues (334 around Herzliya); the page built every card at once and
again on every controller notification, and froze for seconds. It is now a
`CustomScrollView` whose cards are a `SliverVenueGrid`: `VenueGrid`'s layout,
built row by row, with a 1,200px cache extent. On that list the main thread was
blocked for about 21 s in a debug build and is now blocked for 2.3 s (release:
8.5 s to 0.4 s), and 15 photos are requested on arrival where 328 were. A card
far below the fold is no longer in the element tree, and fast scrolling in a
debug build is less smooth than it was; see `architecture.md` D27.

**D28 — a street as the custom location, found by a geocoder on an explicit
tap (#449).** The location picker's field now reads "Search for a city or a
street". Typing still filters the bundled cities on the device and sends
nothing; from three characters a "Search streets for “…”" action appears with
a caption naming where the text goes. One tap is one
`PlaceSearchService.search` (`services/place/`): `BackendPlaceSearchService`
(`POST /v1/places/search`, install id header only) first and
`PhotonPlaceSearchService` (`photon.komoot.io`, HTTP only, with the pure
`PhotonPlaceMapper`) when the backend could not answer; Photon alone with no
backend URL. A picked `StreetPlace` goes to `VenueSearchController.chooseStreet`,
which is `choosePlace` for coordinates; it is saved as
`AppSettings.discoveryStreet` (label and coordinates) and cleared exactly as a
city is. The mapper's dedupe step merges one address under several spellings
of its city and a street in several segments; the backend's port must match
it. Evidence is fakes, mocked HTTP and two recorded Photon replies; see
`architecture.md` D28.

**D26 — Discovery looks around a place the user chooses, and filters by
distance (#443).** "Choose a location", in the Discovery header and on the
location-denied and location-unavailable cards, opens `LocationPickerSheet`:
"Use my current location" above a searchable, bilingual list of 42 Israeli
cities (`utils/known_places.dart`; a bundled list, because a typed address
would need a geocoder). `VenueSearchController.choosePlace` runs the ordinary
nearby search at the city's centre, so everything downstream is unchanged. The
choice is saved as `AppSettings.discoveryPlaceId` and restored, with its list,
by the first `load` of the next launch; a device position that is found
replaces it. The chip row starts with a distance filter ("Any distance" or
"Within 1, 2, 5 or 10 km"): `radiusKm` is kept apart from the chips and
survives a new result list. Evidence is fakes only; see `architecture.md` D26.

**D25 — the backend serves complete results on every platform; the device is
the fallback (#318, #319; sub-issues #320–#335, waves 0–4 on
`claude/d25-wave-4`).** Read `architecture.md` D25 first; `backend_plan.md`
§3.3 is the route contract; `backend/README.md` the operator's view. In short:

- **Seven new routes**, camelCase bodies carrying the Dart `Menu`,
  `MenuAnalysed` and `Venue` JSON: `GET /v1/venue-menus/{wolt|tenbis}/{id}`,
  `POST /v1/classify`, `/v1/scan`, `/v1/text-menu`, `/v1/website-menu`,
  `GET /v1/venues/nearby`, `POST /v1/venues/search`. A new `analysis_cache`
  table (LLM analyses only, 7 days) and a new per-install **analysis bucket**
  (10/minute, 60/day, spent only on a real Gemini call) back them; four new
  settings, `ANALYSIS_CACHE_TTL_SECONDS`, `ANALYSIS_RATE_LIMIT_PER_MINUTE`,
  `ANALYSIS_RATE_LIMIT_PER_DAY` and `CLASSIFY_MAX_BODY_BYTES`.
- **A Python port of the Dart menu logic** (`backend/app/keto`, `platforms`,
  `website`): vocabulary, normaliser, fingerprint, rules, heuristic, prompt,
  parser, text menu, dish kind, score, the Wolt/10bis/venue mappers, the website
  locator. **Dart is the source of truth.** `tool/golden` runs the real Dart code
  over a fixed corpus and writes 14 documents to
  `backend/tests/fixtures/golden/`; `test/golden/golden_drift_test.dart` fails CI
  when they drift (`flutter test --dart-define=UPDATE_GOLDEN=true test/golden`
  regenerates); `backend/tests/test_golden_*.py` replay every entry exactly.
  Building the corpus found a Dart bug, fixed in #320: the 300-unit caps could cut
  a surrogate pair in half.
- **The thin client** (#327–#331): `BackendMenuAdapter` and `FallbackMenuAdapter`
  (`services/menu/`), `BackendMenuClassifier`, `BackendScannedMenuClassifier` and
  `fallback_classifiers.dart` (`services/classifier/`),
  `BackendVenueSearchService` with `FallbackVenueSearchService`
  (`services/venue/`), `FallbackChatClient` (`services/llm/`) — the two
  classifier fallbacks and the chat fallback were deleted by D32. `di.dart` builds
  each chain from the backend URL on **every** platform, behind the routers that
  check consent and connectivity first; with no URL it builds exactly the pre-D25
  graph. A menu fetch uses the backend only with the AI consent
  (`FallbackMenuAdapter.usePrimary`). Discovery's quick score reads
  `AppDependencies.estimateMenuRepository` (direct adapters, same Hive cache), so
  it never classifies on the server. `MenuFetched.analysis` now also means "the
  backend answered with this"; `MenuController` skips the D24 upload then.
  `AppDependencies.backendConfigured` switches the consent, key-section and scan
  disclosure copy (#330); there is one new scan failure string,
  `scanScreenFailureServerNotConfigured`.
- **Decisions the code made that the issues did not predict.** A server rules
  result (`rules(timeout)` and so on) is an answer and is not retried on the
  device; only "could not answer at all" falls through. `/v1/text-menu` has no
  client caller. The server's store write can put a rules-stamped analysis over a
  stored model one (see "Known limitations"). The analysis cache is checked
  before it is served (same engine, schema version, options, and every verdict's
  dish id and name must be in the menu), because its key holds only a 32-bit
  fingerprint. Two flows prove the wiring end to end under `flutter-tester`:
  `backend_classify_flow_test.dart` and `backend_fallback_flow_test.dart`,
  built on `wireBackendBuild` and `FlowBackendNetwork` in `flow_support.dart`,
  which drive `di.dart`'s own selectors with only the network scripted.

**The menu history and the shared menu store (#305 → D23, #306 → D24; issues
#307–#315, branch `claude/history-and-menu-store`).** Two epics, built
together because the upload hangs off the visit:

- **D23, a permanent on-device history.** `VisitHistoryStore` (a third Hive
  box, `menu_history`) keeps one `VisitEntry` per menu opened on this device —
  name, city, first and last opened, open count, and the last dish count,
  score and counts — until the row is removed or Settings' Clear empties it
  with the cache (#314). A visit is recorded only by `MenuController.open`
  (#312), never by Discovery's quick score. The venue route's argument is now
  a `VenueOpenHint {name, city}` (`utils/venue_route.dart`) instead of a bare
  name string. The Recent tab lists the history joined to the cache
  (`RecentEntry`, #313), with four availability states: kept, the expiry
  countdown, "Not on this device, opens online", and an inert "No longer on
  this device" for a scan whose only copy has gone. A scan can be renamed,
  name and city, from the menu screen's overflow or a long-press in Recent
  (#315). And a photographed scan is now addressed by its content fingerprint,
  `scan/<menuFingerprint hex>`, like a paste (#308), so reading the same
  pages twice is one entry.
- **D24, a shared menu store.** The backend's `stored_menus` table (#310), one
  row per `(source, platform_id)`, filled by `POST /v1/menus` and read back by
  an optional `GET` the app does not call yet; `MENU_STORE_ENABLED` and
  `MENU_STORE_MAX_BODY_BYTES` configure it. The client is `MenuStoreClient`
  in a new `services/community/` sub-package (#309), built in `di.dart` from
  `backendBaseUrl` on **every** platform, so it is the one backend route a
  phone calls when `KETOCLUB_BACKEND_URL` is set. `MenuController.open`
  uploads, in the background and only under the AI consent, when the visit
  is new, a language-model analysis was freshly made, or the cached one is
  newer than the last visit; a rules-only menu uploads once, on its first
  visit, without an analysis (#312). The analysis travels without its
  `options`. `Venue.city` now comes from Wolt's discovery items (#311) and,
  for a scan, from the rename dialog. The consent copy in Settings and the
  Scan tab says what is stored.

**Phase 8 — UI Polish & Desktop Web (PR #266, issues #221–#264).** Every
remark in `docs/UX_REVIEW.md` became one issue and one feature branch
(`p8/<n>-<slug>`), merged into `phase-8` in eight waves with `tool/check.sh`
green after each. The two threads: the web build on a computer (a
`ContentWidth` cap on every screen, a 1/2/3-column venue grid, a
`NavigationRail` at 840px+, 560px modal sheets, a two-pane menu at 1080px+, a
web splash, cream manifest colours, path URLs, per-route tab titles, focus
rings and desktop autofocus) and per-screen polish (see CLAUDE.md's status
banner for the list). Things to know that the issues did not predict:
`ContentWidth` is top-aligned, not centred, because a Scaffold body gets loose
height; the venue photo stays a 118px banner in one column and is 3:2 only in
the grid; browser Back is handled by a `PopScope` in `AppShell` (a plain
`pushReplacementNamed` could not work, since `MaterialApp` without a `Router`
uses single-entry browser history); the Recent tab's Keep pin lives in a
second Hive box (`menu_cache_pins`), so no schema migration; `package_info_plus`
backs the About group behind an `AppInfo` seam. **Unverified**: nothing in
Phase 8 has been seen in a real browser or on a phone; the wide layouts are
evidenced by widget tests at 1200/1440px and by CI's 1600px headless-Chrome
flow run only.


**Phase 1 — build-order steps 1 to 5 of architecture.md §16**, originally merged
in #90/#91, then substantially extended by a second wave of parallel work closed
out by this documentation pass (issue #36 — the last Phase 1 issue). Three
previously-recorded decisions were **reversed** in that second wave, in place, not
appended beside the old text (§18.6 forbids code and this document disagreeing):

- **`Connectivity` is reinstated** (`architecture.md` §14 D10). It previously
  recorded that this abstraction was deliberately cut; `services/platform/
  connectivity.dart` now exists and `RoutingMenuClassifier` asks it before ever
  spending a model request, to avoid burning the per-install rate limit (D12) on
  a call that cannot succeed. It is a hint, never a verdict: a failed call still
  reports `offline` exactly as before.
- **`net_carbs_estimate` now renders** (`architecture.md` §17.4). It previously
  said "never shown as fact" and meant "never shown at all"; `DishCard` now
  renders it as a labelled `"~{n}g net carbs (estimate)"` chip, hidden entirely
  when the field is null — which is always true for a rules-engine result, since
  `HeuristicMenuClassifier` never sets it. *(D34: the field and the chip are
  deleted.)*
- **The collapsed red-dish group is gone** (`architecture.md` §6.6, issue #29).
  The three verdict counter tiles are the filter now — tap the "Skip" tile and
  non-keto dishes are the list, shown inline with the same rail, tint and pill
  every other verdict gets. `MenuController.redRows` went with the group.

Also new since #90/#91: a menu-header **keto score out of 10** (`utils/
keto_score.dart`, renders nothing when null, never a fallback `0.0`); the Waiter
Card **raises screen brightness** while open and restores it on close
(`services/platform/screen_brightness.dart`); a **bottom-navigation shell**
(`AppShell`, issue #11) around four tabs — Explore, Scan, Saved, Settings — with
Scan and Saved as localized placeholder screens at the time, not blank stubs
(Saved became a real tab in Phase 2, Scan in Phase 4 — see below); and a light/dark
**design-token theme** (`theme/`, issue #9) with two known WCAG AA contrast
failures kept intentionally rather than silently drifting from the artboard (see
"Known limitations" below).

The app still does its job end to end: paste a restaurant's website (a Wolt
or 10bis link before D61), or paste, photograph or scan its menu, fetch and
cache the menu, classify every dish 🟢 order-as-is / 🟡 order-with-a-change / 🔴 not
keto through KetoClub's backend (Keton or its rules) — or with an on-device
bilingual rule engine when there is no backend, no consent or no network — and
show the verdicts with a full-screen Waiter Card to read to a server. *(Until
D32 the model was Google's Gemini, called directly with the user's key on a
phone or through the backend on web.)*

| | |
|---|---|
| Tests | 1707+ unit, widget and architecture on the Flutter side (figure as of the Phase 1 close-out; the backend work since added its own suite, see below), plus flow tests on real headless Chrome |
| Coverage | 98.5% of 2331 instrumented lines as of Phase 1 close-out (gate is 80%, both `tool/check.sh` and `backend/check.sh`) |
| CI | seven checks: backend, format/analyze, tests, integration, build web, build apk, build iOS (main only) |

**The `backend` CI check, started as scaffolding-only Phase 1 work (PR #111,
issue #94, `GET /v1/health` only), is now doing the job it was built for**: the
Phase 3 FastAPI backend `backend_plan.md` designs is built out — the Wolt menu
proxy (#95), `WoltMenuAdapter` taking a `proxyBase` so the web build routes
through it (#96), and `POST /v1/chat` forwarding to Google Gemini with the
server's own key, an anonymous install id and a per-install rate limit
(#100–#103). `lib/` now reads `KETOCLUB_BACKEND_URL` (in `di.dart` only) and
`BackendChatClient` replaced `OpenRouterClient` — the bring-your-own-key path is
gone entirely (D12). The backend remains an accelerator, never a dependency: with
no backend URL configured the app still behaves exactly as the fully
client-only version did. `architecture.md` D11 and D12 (§14) are the
authoritative record of what shipped; `backend_plan.md`'s own status banner may
lag behind them. *(D32 removed `/v1/chat` and `BackendChatClient`.)*

**Since D17 (issue #194) the backend serves the web build only.** iOS and
Android call Wolt and Google's Gemini API themselves and ignore
`KETOCLUB_BACKEND_URL`. The Wolt half was already true (`menuProxyBase` is null
off the web). The Gemini half is new: `GeminiChatClient`
(`services/llm/gemini_chat_client.dart`) is a Dart port of the backend's
`services/gemini.py` and calls `generateContent` with a key the user pastes into
a phone-only Settings section, kept in the Keychain/Keystore by
`SecureApiKeyStore` (`flutter_secure_storage`, reinstated). `di.dart`'s
`apiKeyStoreFor`/`chatClientFor` pick the phone or web path. Two failure
reasons exist only on phones, `apiKeyMissing` and `apiKeyRejected`; both fall
back to rules and offer "Open Settings". `architecture.md` D17 is the record.
*(D32: the whole Gemini half is deleted — `GeminiChatClient`,
`SecureApiKeyStore`, `flutter_secure_storage`, the key section, both
selectors and both reasons. Phones still call Wolt and 10bis themselves.)*

**Phase 2 — build-order steps 8 to 10, plus a run of features neither step
names — has since landed too.** It shipped as a run of PRs (#124–#154) after
the plan in `phase2_plan.md`, with a mid-run docs pass (#146, #147) closing
out the Discovery chain that first run had deferred:

- **Step 8, the 10bis adapter** (#126 proxy route, #127 `TenBisMenuMapper`,
  #134 `TenBisAdapter` + `di.dart` registration). `VenueRefResolver` had
  already recognised a pasted 10bis URL or bare id since Phase 1; #134 is what
  closed the gap HANDOFF previously recorded — `MenuRepository` now has an
  adapter for it, so a 10bis link resolves and fetches end to end, not just
  parses. The 10bis menu fixture is still synthetic (issue #44, tracked
  separately from the Wolt one) — `test/fixtures/README.md` has the curl to
  run once a machine can reach `www.10bis.co.il`.
- **Step 9, location and nearby search.** §17.2's blocker ("no Wolt
  venue-search endpoint is known") was resolved by research rather than a
  live capture: `phase2_discovery_research.md` documents two unofficial,
  anonymous, origin-locked Wolt endpoints (`GET .../v1/pages/restaurants`
  near a point, `POST .../v1/pages/search` by name) from third-party clients,
  confidence-rated since none of them were reachable to verify directly.
  `LocationService` (#151, issue #37) wraps `geolocator` — bumped from the
  `^11.0.0` the dependency had sat at unused to `^14.0.0` — behind a sealed
  `LocationResult`; the Wolt venue-search proxy (#149, issue #123) and
  `WoltVenueSearchService` (#150, issue #39) back a real Discovery screen
  (#154, issue #40) with a location header, search, filter chips and venue
  cards. `architecture.md` D13 (added by #147) governs what a venue card may
  claim before its menu is ever opened: a score and counts for venues whose
  analysis is cached on the device or, since D21, scored by the capped
  rules-only quick score that runs when a list arrives; nothing fetched on
  scroll. Both discovery fixtures (`wolt_pages_restaurants.json`,
  `wolt_pages_search.json`) are synthetic, same reason and same tracking
  issue (#38) as the Wolt menu fixture below.
- **Step 10, platform setup** (#130): icons, splash, bundle ids and
  permissions for iOS, Android and web. The iOS permission strings have Hebrew
  translations on disk (`ios/Runner/{en,he}.lproj/InfoPlist.strings`, #169,
  #196; the camera and photo-library ones arrived with the Scan tab), but the
  Runner target registers them only after a one-time Xcode step
  (`docs/RUNNING_IOS.md`), because hand-editing the pbxproj risked corrupting
  it. Still owed: an actual run on a physical iOS or Android device (see
  "Outstanding before release" below).

The same run also built a real Saved tab (#132, issue #48: cached menus,
offline access, remove — no longer a placeholder), dish and venue photos from
the feeds with a placeholder tile (#152, issue #50), and a run of features
`architecture.md` §16 does not name step-by-step: pull-to-refresh and
stale-menu refetch (#128), personal notes on dishes (#131), a menu source/
freshness line with refresh (#136), the net-carb limit stepper (#135), an
engine name shown while analysing plus a perf harness (#137), opening the
venue on its source platform (#138), a Settings appearance toggle (#129),
persisted last-filter/last-venue (#141), search within a menu with
category-jump chips (#140), dietary rule toggles (#143; removed from Settings by D37), a shareable
text-summary menu card (#145), and error-recovery UX — retry actions, an
offline banner, cached-menu fallback copy (#144). `docs/RELEASE.md` (#133)
is the pre-release checklist and device-test matrix that names what a real
device run still needs to confirm.

**Phase 4, "Menu Scanning", has its core built** (the one GitHub milestone
"Phase 4: Menu Scanning"; it absorbed the earlier Vision Classifier milestone).
*(D32: the Gemini reader described in the photographs bullet below is deleted.
Photographs, images and PDFs now go only to the backend's `/v1/scan`, which
answers 503 `notConfigured` until a token-free reader lands (#505,
#506/#507); the Scan tab says they are not available yet. The budget, page
grouping, registry and pickers stay.)* *(D33: the reader landed on the
server; `/v1/scan` reads and classifies the pages again, by Keton or the
rules.)*
A menu no delivery platform serves now comes from the Scan tab, three ways, all
stored under `MenuSource.scan` and opened at `/venue/scan/{id}` like any venue:

- **Paste** (#83, D18): `TextMenuSource.parse` turns lines of text into a `Menu`
  (prices stripped, no options, ids `p1..pN`); `MenuRepository.store` caches it
  and the ordinary classifier router reads it. The ref is a hash of the dishes,
  so pasting the same menu twice is one cache entry.
- **Photographs, gallery images and a PDF** (#170, #89, #82; D15): pages travel
  as image parts of the one chat request per menu (`LlmChatClient.complete`'s
  `images`; `/v1/chat`'s `images` on web, straight to Google on phones), and
  `VisionMenuClassifier` has Gemini transcribe *and* classify them in that one
  call. It is a **sibling** of `MenuClassifier` (`ScannedMenuClassifier`),
  fronted by `RoutingScannedMenuClassifier` (consent, then connectivity), with
  **no rules fallback**: the rule engine needs text and a photo has none. The
  reply goes through `MenuResponseParser.parseScanned`, which swaps "never
  invent a dish" (there is no source menu to check against) for "drop a
  nameless element, keep the first of duplicate names". The scan menu's header
  says it was read by AI and offers **View pages** from `ScannedPagesRegistry`,
  the in-memory page thumbnails, so the user can check the transcription
  against the photograph. Page bytes are never cached (Hive would hold them
  as JSON), never stored server-side and never logged beyond a count.
  `DevicePagePicker` (over `image_picker` and `file_picker`) is the one place
  that touches the camera, gallery or file system.
- **No on-device OCR** (D15; #81 closed as not planned): Gemini reads the page
  itself, so a misread column cannot be lost before classification starts.
- **A scan is budgeted whole, and dishes remember their page** (#294–#303,
  D22). Gemini's 503 at about 1.5 MB on the wire is per request, so
  `ScanBudget` fits all image pages into one 900 KiB budget before sending,
  shrinking each down `downscaleLadder` (never below 120 KiB a page); a scan
  that still does not fit sends nothing and shows a no-Retry message
  (`ScanController.pagesTooLarge`, not a failure reason). *(D35: the 900 KiB
  total is gone; `ScanBudget` keeps each page under `maxScanPageBytes` on
  its own, re-encoding a photograph and shrinking a PDF.)* The vision reply
  carries a per-dish `page` (`visionResponseSchema`, vision only); the parser
  keeps it only as a whole number in 1..N, else null, never a rejection. A
  multi-page scan's menu screen is grouped under `ScannedPageHeader`s with
  `ScannedPageChips` to filter, and an "unknown" group for unplaced dishes;
  a one-page scan is unchanged, and once the registry has lost the pages the
  headers stay but an info notice says the pages are gone.

Also shipped: flow tests for the three scan paths (**#84**), menus read
from a restaurant's own website (**#181**, D19: paste any restaurant URL; the
backend's `POST /v1/website/fetch` on web, a direct fetch on phones, a PDF
read by the vision path), and a table's QR code (**#182**: the Scan tab's
"Scan QR code" reads it with the camera through `MobileQrScanner`, and the
pure `QrPayloadRouter` sends a Wolt, 10bis, website or PDF link to that menu
— since D61 a Wolt or 10bis one reaches the `platformNotRead` page —
says Tabit is not supported yet, and suggests photographing the menu for
Instagram, Linktree or a non-link code). **#88**, the person-run Gemini vision
smoke test, is moot since D32. Since D33 a website PDF is read on the
server; one it cannot read says it is a PDF "which only KetoClub's server can
read" (D34).
Configurable dietary rules, which the roadmap once listed under
Phase 4, had already shipped under Phase 2 (#56, #143).

What is **not** built: Tabit and Ontopo adapters — and since D61 Wolt and
10bis are not read either (`UnreadPlatformAdapter` answers `platformNotRead`
for both), while a restaurant's own website (D19) and a scanned QR code
(#182) ship; Phase 3's
community database, user reviews and venue submissions (`backend_plan.md` §5
milestone C, issues #105–#108); and hosting the backend anywhere beyond
`localhost` (issue #109). None of it is stubbed — the files simply do not
exist, which keeps them out of the coverage denominator.

---

## Outstanding before release

Several things are genuinely unfinished. None is a surprise; each is unfinished
for a stated reason, and issues #16, #38, #44, #65 and #88 are still **open**
on GitHub — tooling exists for several of them, it did not close any of them.

1. *(Moot since D32: no Gemini call exists, so this item and item 5 describe
   deleted code. What is owed instead is a token-free reader for scans,
   #505, #506/#507, and a live run of the no-Gemini build against a backend.
   D33 built the reader; a phone uploading a page to a running backend is
   still owed.)*
   **The pinned Gemini model has never answered a phone's request** (§9.3, §17
   open question 1 — closed as posed by D12, but the verification it always
   asked for is still owed for phones). The model is `gemini-3.5-flash` on
   both paths: the backend's `GEMINI_MODEL` default on web, and
   `GeminiChatClient.defaultModel` on phones (D17) — a Dart constant there, so
   swapping the phones' model is a release, not a redeploy. The retiring
   `gemini-2.5-flash` answers 404 to new keys, which is why both moved. As of
   2026-09-28 `generativelanguage.googleapis.com` **is** reachable from the
   build environment (it was blocked before): Google's real invalid-key 400
   was recorded into `gemini_chat_client_test.dart`, and the Gemini smoke test
   (#165, `architecture.md` §17.1) saw real completions through the local
   backend from a laptop. **No completion has been seen from the phone path
   (`GeminiChatClient`) with a valid key.** For the web path, the one-command
   check is in `backend/README.md`'s "Manual end-to-end check" section. For a
   phone, run the app on a device, paste a key in Settings, leave AI analysis
   on (the D16 default) and open a Wolt menu; the engine chip should read
   "AI".
2. **The Wolt menu fixture is real now; the endpoint moved** (issues #22,
   #168, both closed by the port). Wolt's `/v4/venues/slug/{slug}/menu/data`
   answers every anonymous caller with `200` and a zero-byte body — measured
   2026-09-25 by the owner against two venues, with and without the web-client
   header set — so every Wolt menu in the shipped app read `platformChanged`.
   `WoltMenuAdapter` and the backend's menu proxy now call Wolt's
   consumer-assortment endpoint (`consumer-api.wolt.com/consumer-api/
   consumer-assortment/v1/venues/slug/{slug}/assortment`) with the web-client
   header set (`lib/utils/wolt_headers.dart`), and `WoltMenuMapper` reads its
   shape. `test/fixtures/wolt_inventa_menu.json` is an **invented menu in the shape
   of a real recording** of it (the recording was replaced on 2026-12-08)
   (12 categories, 56 items), the fixture the mapper and shape tests run
   against; the synthetic `/v4` fixture is gone. What the recording could not
   settle: the payload names no currency (the mapper defaults to `ILS`), no
   venue name, and every recorded `subcategories` list is empty, so the
   flattening rule for them is inferred, not observed. Re-record with
   `tool/record_wolt_fixture.sh <slug>` from any machine that can reach
   `consumer-api.wolt.com` (this one cannot). Since D61 the app calls
   neither endpoint nor sends that header set (`WoltMenuAdapter` and
   `wolt_headers.dart` are deleted); the mapper and this fixture stay for
   the goldens and Keton's tooling.
3. ~~**The Wolt discovery fixtures are synthetic too** (issue #38).~~
   **Moot since D61:** the Wolt venue search, its mapper and both synthetic
   discovery fixtures (`wolt_pages_restaurants.json`,
   `wolt_pages_search.json`) are deleted, so there is nothing to record.
4. **The 10bis fixture is invented, in the shape of a trimmed recording** (#468, closing #44).
   The recording from `NextApi/GetRestaurantMenu` (now replaced by the
   invented `tenbis_inventa_menu.json` in the same shape, 2026-12-08) was taken
   (10bis retired `api/v1.0/Restaurants/{id}/Menu`; it answers 404 for
   every id) and keeps 38 of the venue's 247 dishes. No phone or running
   backend ever fetched a live 10bis menu, and since D61 none does; the
   fixture serves the mapper and the goldens. `test/fixtures/README.md`
   has the curl to re-record.
5. *(Moot since D32.)* **No real Gemini request has carried images** (#88, D15). Everything on the
   vision path is proven against fakes: whether `gemini-3.5-flash` accepts
   `image/*` and `application/pdf` parts with the real prompt and schema, how
   long a multi-page scan takes (the text path took 33.5 s cold for 20 dishes),
   and how faithfully it transcribes a real printed, photographed or Hebrew menu
   are unobserved. Run `backend/tools/vision_smoke.py` against a backend that
   holds a key (its docstring has the command), with real menu photos, and
   record the outcome in `architecture.md` §17.
6. **iOS and every physical device are unexercised.** CI builds web and an Android
   APK, and builds iOS without codesigning on pushes to `main`. Nothing has run on
   a real phone. Screen-brightness raising for the Waiter Card in particular is
   evidenced only by a mocked method channel and a fake — it has never been seen
   to actually happen — and the same is true of the location-permission prompt
   added in Phase 2 (the approximate/precise choice on Android 12+, the "Never"
   path on iOS): evidenced only by fakes until a phone runs it
   (`docs/RELEASE.md`'s device matrix has the row). The Scan tab's pickers are
   in the same position: the camera and photo-library permission prompts, the
   gallery and PDF pickers and a real photograph's size and orientation are
   evidenced only by fakes until a phone runs them. The iOS Hebrew permission
   strings still need their Xcode registration — see "Known limitations" below.
7. **The performance budget is unmeasured on a real device** (issue #65).
   `tool/perf_menu.dart` and its 16 ms-per-frame budget table (`tool/README.md`)
   exist; the 60-dish-fixture, real-phone, real-4G measurement itself does not.
8. **No D25 result has run against a live backend** (#318, #319). The routes
   are proven against respx-mocked Wolt (and, before D32, Gemini), the Python port against the
   golden corpus and the Dart clients against fakes. Unobserved: a real
   website read through `/v1/website-menu` (the `/v1/venue-menus` route is
   gone, D39), a real `/v1/classify` and `/v1/scan` round trip with the
   shared prompt, a real website read, and a phone built with the define talking
   to a backend on a LAN address. `backend/README.md` step 5b has the curls. The
   `wolt_venues` and `tenbis_menu` goldens replay **synthetic** payloads (#38,
   #44), so the venue and 10bis ports are proven equal to the Dart mappers, not to
   what the platforms send.
9. **`flutter drive` could not complete in the environment that built D25** (a
   chromedriver/Chromium mismatch: runs hang after "Debug service listening",
   including flows that predate D25), so the two new flows are proven only under
   `flutter test -d flutter-tester`. Run all flows once on a machine with a
   matching browser before release.
10. **No human has reviewed the code.** §18.6 wants a review by someone who did
   not write it; none of #90, #91, the second wave, or Phase 2's run, was
   merged with one.

Also lower stakes: the UI has now been compared with the `.design/`
artboards, on the web build at 390px, light and dark, English and Hebrew —
`docs/VISUAL_AUDIT.md` has the recipe (`tool/visual_audit/`), the findings
and what was deliberately left. It could render rules-engine results only
(no model is reachable here) and ran on no phone. Token fidelity (colours,
spacing values) is enforced by a test; pixel fidelity by no test at all.

---

## Known limitations, deliberately accepted

- **A single malformed `items[]` entry fails a whole Wolt fetch** as
  `platformChanged`, on the theory that a loud schema-drift signal beats a silently
  missing dish. If real payloads ship the occasional odd entry — a null price on a
  "call for price" item — this turns one bad dish into an unreadable menu. The one
  real recording (#168; now replaced by the invented `wolt_inventa_menu.json`) had no such entry — every item has
  an integer price, a string description and well-formed options — so the trade
  stands; the two joins stay lenient (an unknown `item_id` or `option_id` is
  skipped, and the recording does carry two dangling `option_id`s). The trade is
  documented in `wolt_menu_mapper.dart`.
- **The keto-substitute guard scans a two-word window**, so `"rice, made from
  cauliflower"` produces a needless yellow ("omit the rice" on a dish with no rice).
  That fails in the safe direction — a pointless modification request, not the wrong
  green architecture.md constraint 5 names as the failure that matters.
- **The carb-only-dish rule (#191) fires on the dish name only**, and
  stands down when the description or an option names a filling from a
  fixed protein/plant/dairy vocabulary. A bread named "לאפה" and described
  with a filling word the vocabulary lacks is still red, and a dish named
  plainly but described as "just a basket of fries" still gets the D-V3
  yellow. **The option-removal rule (#192) keys on a value's first word
  only**, so "Bun, no sesame" — a removal that is not the first word — is
  still read as an ingredient, not dropped. **`מאפה` is red** even for a
  crustless "מאפה חצילים", accepted as the rarer reading.
- **A pizza is red through its dough, not its heading.** A dish with an
  option group named after dough ("בחרו סוג בצק"), or with `בצק`/`dough` in
  its name or description, is red (`doughChoiceBase`; found on a Domino's
  card that read "29 dishes as-is", now 3). The category heading is still
  never read by the rule engine, so a pizza named only "Capra Piccante"
  under a "פיצות" heading, with no dough group and no dough word, is still
  green; so is a filled dough roll whose description never says dough ("מיט
  רולס"). Reading the heading was left out on purpose: "ליד הפיצה" (beside
  the pizza) holds the wings. A dough group that offers a keto dough gets
  the generic "skip the dough, choose a salad" script, not "choose the
  cauliflower dough": there is no template for that yet.
- **The web build cannot fetch menus only without the backend running.** The
  restaurant APIs send no CORS headers, so live fetching needed a CORS-forwarding
  proxy (§13, D9); D11 shipped one (`backend/`'s `/v1/proxy/wolt/…` route). With
  `KETOCLUB_BACKEND_URL` configured and the backend up, the web build fetches
  live Wolt menus like any other target; with neither, it is still a mobile
  feature and the Scan tab's paste-a-menu (D18) is the fallback. The web build's classifier has
  always worked regardless, because it always went through a backend that
  permits browser-origin calls — KetoClub's own since D12, OpenRouter before it.
  Since D32 a web build with no backend has only the rule engine and cannot
  read photographs or PDFs.
- **`net_carbs_estimate` was an LLM-only figure the user was told is an estimate**
  (§17.4, reversed this pass from "never rendered"; deleted by D34 with the
  chip and the carb budget). `DishCard` now shows it as
  `"~{n}g net carbs (estimate)"`, hidden entirely when null — always true for a
  rules-engine result — because the model can produce a number but it cannot be
  trusted as fact, and the copy and `Semantics` label both say so.
- **The three colour pairs that failed WCAG AA contrast are fixed**: the
  green status pill's own text on its green fill was 4.08:1 (now 4.97:1),
  light `ink3` on `bg` was 2.78:1 (now 4.57:1), and dark `ink3` on `bg` was
  4.02:1 (now 5.08:1). The new values and the reasoning are in
  `lib/theme/app_tokens.dart`'s "Contrast fixes" note, and every drawn
  `on`/surface pair — these three plus every other one `VerdictColors`
  produces — is pinned by `test/theme/contrast_test.dart` (issue #64's
  contrast half; semantics/RTL/large text are a later PR).
- **A scan has no rules fallback and no offline path.** The rule engine needs
  text, so with consent withheld, no network or a failed model call a photograph
  or PDF produces an error and nothing else (D15). Since D32 every photograph or
  PDF says "not available yet" until #506/#507 land. *(D33: the server reads
  the pages, so its own rule engine can answer a scan; the device still has
  no reader and no offline path for one.)* Pasted text does fall back to
  rules, being an ordinary menu. Scan pages also never survive a restart: only the
  transcription is cached, and the registry keeps the pages of at most the last
  four scans, so "View pages" disappears once the app is closed (or the scan is
  evicted) and the menu then reads like a pasted one.
- **PDFs are outside a scan's byte budget, and page provenance is only as good
  as the model's `page`** (D22). The downscaler cannot shrink a PDF, so a large
  PDF can still meet the 503 that `ScanBudget` prevents for images, and the
  model's `page` values have never been observed on a real request (#88): a
  dish it does not place lands under the "unknown" header. *(D33: the server
  reader sets every dish's page itself, so no dish is unplaced; a PDF of
  several pages is one scan page. `ScanBudget`'s 1280 px was sized for
  Gemini; measured on #505's pictures it costs the reader nothing.)* *(D35: a
  PDF over the page cap is shrunk on the device by
  `services/platform/pdf/`, never refused for its size.)*
- **The PDF shrinker must keep what the server reads (D35).** It classifies
  a page as text by counting the glyphs its content streams show (the
  reader's 20-letter threshold), copies fonts and content streams byte for
  byte, and empties only pictures on text pages; re-encoding pictures and
  leaving pages out come after, and the Scan tab names anything left out.
  Dropping font programs was measured and rejected (pdfium maps glyphs
  differently and the words change). `scanPdfMaxPages`,
  `scanMaxPicturePages` and `scanTextPageMinLetters` mirror the reader's
  `MAX_PDF_PAGES`, `MAX_OCR_PAGES` and `MIN_TEXT_LETTERS`: change them
  together. `tool/pdf_shrink.dart` shrinks files from the command line to
  measure a change; check its output with the server's reader before
  trusting it.
- **The visit history has no backfill, and a gone scan's row is inert**
  (D23). Menus cached before the history existed are not listed in Recent
  until they are opened again, and a scan stored under the old clock ref is
  listed nowhere. A scan's Recent row outlives its only cached copy and then
  cannot open ("No longer on this device"); it can only be removed. `refresh`
  does not re-snapshot the visit's numbers.
- **The D25 fallbacks do not cover every backend failure.** Menus fall through on
  `backendUnreachable`, `backendUnavailable` (#608) and `offline` only; a platform's own non-2xx reaches the
  user as `platformChanged`/`notFound`. Since D32 a text menu's analysis has no
  device model to fall to: any `/v1/classify` failure but `noDishesFound` and
  `unsupportedLanguage` (D40) is the
  rule engine stamped with that reason. After a dead backend the first call
  costs one failed round trip before the device engine starts, up to the 120 s
  menu timeout in the worst case.
- ~~**The consent copy says a position goes "to Wolt" and is "not stored" on every
  build.**~~ Moot: the venue search is gone (D39 on the server, D61 on the
  phone), and since D61 the terms' one position paragraph names no Wolt.
- **The port has two known gaps against Dart** (`backend/app/keto/rules.py`
  and `backend/app/platforms/_dart.py` say so): Dart's `List.sort` is an unstable
  quicksort above 33 elements and Python's is stable, so a dish with more than 33
  rule matches and two at one offset could order its sentences differently (no
  corpus dish reaches it); and the 10bis mapper's category-id fallback for a
  name with no letter or digit uses a hand-ported `String.hashCode` that no
  golden verifies.
- **Menu uploads share the chat limiter, and the store is not hosted** (D24).
  On web `POST /v1/menus` spent the same 5/minute, 40/day bucket as
  `/v1/chat`, so a first open cost two units and an upload could push the next
  analysis into a rate-limited rules fallback. (`/v1/chat` is gone since D32;
  which bucket the upload now spends is a backend detail Part A settles.)
  Uploads are fire-and-forget:
  never retried, never shown. Until #109 hosts the backend, the "shared"
  store is whichever `localhost` a build points at. A phone build with no
  backend URL still shows consent copy saying menus are stored on the server,
  while sending nothing.
- **The iOS Hebrew permission strings are unregistered until someone runs one
  Xcode step.** `ios/Runner/{en,he}.lproj/InfoPlist.strings` hold the location,
  camera and photo-library prompts in both languages (#169, #196, #205), but
  `Runner.xcodeproj` was not edited by hand — nothing here can build-test a
  project file — so iOS cannot discover them until the "Add Files to Runner"
  step in `docs/RUNNING_IOS.md` ("iOS Hebrew permission string") is done on a
  Mac. Until then, and until a Hebrew phone has shown the result, a
  Hebrew-speaking user may still see the English prompt.
- ~~**Wolt's discovery endpoints are unofficial and origin-locked**, and Wolt's
  ToS forbid "systematic retrieval" by a bot.~~ Moot: D39 removed the quick
  score that pre-fetched menus, and D61 removed the phone's Wolt venue
  search and menu fetch; no part of the app calls Wolt.

---

## Where to start next

**The backend came first, and it has landed** (build-order §16 steps 6–7, D11,
D12): `backend/` now serves `GET /v1/health`, the Wolt menu proxy (#95, D11),
and `POST /v1/chat` against Google Gemini with the server's own key, an
anonymous install id and a per-install rate limit (#100–#103, D12).
`WoltMenuAdapter` takes a `proxyBase` and the web build routes through it when
configured (#96); `BackendChatClient` replaced `OpenRouterClient` and the
bring-your-own-key path is gone entirely (#102). `flutter run -d chrome
--dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000` against a running
backend shows a live menu with AI analysis and no key entered anywhere — see
`backend/README.md`'s manual end-to-end check for the exact steps. *(D32 removed
`/v1/chat` and Gemini; the analysis is now Keton's or the server's rules.)*

**Next after D32:** a token-free reader for photographs and PDFs (#505 chooses
it, #506/#507 build it), which turns the Scan tab's "not available yet" back
into a scan; and one change that deletes the kept prompt builder and parser
with their goldens on both sides. *(D33 built the reader. Next for scans:
photographs, which still lose dishes on dense posters and wall boards; a
Tesseract in the container (#171); a scan limit before hosting; and a live
upload from a phone.)*

**Build-order §16's steps 8, 9 and 10 have since landed too**, closing out
what this section previously called blocked:

- **Step 8 — the 10bis adapter** (#126, #127, #134). The live capture this
  section used to say was required turned out not to be, in the same way
  step 9 below did: `TenBisAdapter` was written against a synthetic fixture
  built from `menu_api_research` §3.2 and issue #44's body text, and is
  registered in `di.dart`. `VenueRefResolver`'s existing 10bis recognition
  now actually reaches an adapter instead of `unsupportedSource`. The real
  capture (issue #44) is still owed before release — see "Outstanding before
  release".
- **Step 9 — location and nearby search** (#37/#151, #39/#150, #123/#149,
  #40/#154, D13). §17.2's "no Wolt venue-search endpoint is known" was
  answered by `phase2_discovery_research.md`'s third-party research rather
  than a live capture, the same move as step 8: two unofficial, anonymous
  Wolt endpoints were documented with confidence ratings and built against
  synthetic fixtures. `LocationService`, `WoltVenueSearchService`, the
  discovery proxy routes and the Discovery screen all shipped; D39 removed
  the proxy routes and D61 the venue search and Explore's list, so only
  `LocationService` (for the map) remains, and a phone run of the
  permission prompt is still owed.
- **Step 10 — platform setup** (#130): icons, splash, bundle ids and
  permissions. A run on a physical iOS and Android device (against a real
  backend; since D61 no Wolt venue is read) is still owed — see
  "Outstanding before release" item 6.

What resumes now is the remaining Phase 3 milestone — community database,
ratings, submissions (`backend_plan.md` §5 milestone C, #105–#108) — and
hosting the backend beyond `localhost` (#109), both still open and tracked
separately from the build order above, plus the recordings and phone/device
work "Outstanding before release" lists.

---

## Environment and workflow

- **Flutter 3.50.3 / Dart 3.14.3**, pinned in two places that must agree:
  `flutter-version` in `.github/workflows/ci.yml` and `environment: flutter` in
  `pubspec.yaml`. Bump both in one commit.
- **Flutter 3.50 deprecates `package:flutter/material.dart`** in favour of the
  standalone `material_ui` package. The app stays on the SDK's library for
  now: `migrate_design_widgets` is off in `analysis_options.yaml`, and each
  Material import (and the two SDK localization delegates in `app.dart`)
  carries a reason line and `// ignore: deprecated_member_use`. A new file
  that imports Material needs the same pair. `analysis_options.yaml` has the
  migration steps.
- **`tool/check.sh` is the gate.** It runs exactly what the `quality` and `test` CI
  jobs run: `pub get`, `dart format --set-exit-if-changed`, `flutter analyze
  --fatal-infos --fatal-warnings`, the all-imports coverage helper, `flutter test
  --coverage`, and the 80% coverage gate. Run it before pushing.
- **An info-level lint fails the build.** `--fatal-infos` is not decoration: the
  80-column limit and `public_member_api_docs` apply to `test/` and
  `integration_test/` too.
- **The egress proxy blocks `restaurant-api.wolt.com`, `consumer-api.wolt.com`,
  `wolt.com` and `www.10bis.co.il`.** (Google's Gemini host no longer matters:
  nothing calls it since D32.) Nothing else can be verified against a live service from CI or
  from a Claude Code session —
  including Phase 2's discovery endpoints, which is why
  `phase2_discovery_research.md` is confidence-rated third-party evidence
  rather than a capture. `pub.dev` and `storage.googleapis.com` are reachable.
- **Running several agents in one worktree:** serialise test runs with
  `flock /tmp/ketoclub.lock -c 'flutter test …'`. Concurrent `flutter test` races on
  `.dart_tool` and `coverage/lcov.info` and produces failures that are not real.
  `tool/check.sh` formats the whole tree, so it will trip over another agent's
  in-flight file; scope checks to your own paths until the wave ends.

---

## Traps that already cost time

Each of these was found the expensive way. They are in `architecture.md` too, but
this is the short list.

- **Dart's `\b` is ASCII-only.** `RegExp(r'\bפסטה\b')` matches *nothing*, and
  `unicode: true` does not change it. A literal port of README's `rf"\b{base}\b"`
  leaves the entire Hebrew vocabulary dead while every English test passes. Hebrew
  triggers use a lookaround that is permissive on the left (ב/ה/ו/כ/ל/מ/ש are
  grammatical particles) and strict on the right (a suffix is a different word).
- **A web flow test's imports must be same-directory or `package:`.** `flutter
  drive` compiles the test as a web app entry point and roots
  `org-dartlang-app:///` at that file's directory, so `../support/…` or
  `../../test/fakes/…` fails to resolve and the app never compiles. This is why
  `integration_test/flows/flow_support.dart` duplicates a few fakes instead of
  importing `test/fakes/`. Note that **`flutter test -d flutter-tester` and
  `flutter build web --target=…` both pass anyway** — only `flutter drive` catches
  it, and it does so without needing a working browser, because the compile happens
  while it waits for one.
- **`material.dart` exports its own `MenuController`** in this SDK, colliding with
  ours in `state/`. Files needing both import material with `hide MenuController`.
- **`services/` may import neither `dart:io` nor `package:flutter/services.dart`.**
  The first breaks `flutter build web`; the second breaks the architecture test. So
  no `SocketException` (use `ClientException`) and no `PlatformException` by name —
  the plugin-backed stores catch `Exception` and say why at the top of the file.
- **No constructor reached from `di.dart` may perform plugin I/O.**
  `buildDependencies()` runs from `main()` and from tests with no plugin binding, so
  Hive and shared_preferences are reached through closures invoked on first use. Break
  this and `di_test`, `main_test` and the launch flow test all fail at once with
  `MissingPluginException`, and `di.dart` becomes uncoverable. `di_test` asserts it.
- **A `ListView` builds lazily against the viewport**, so widgets below the fold do
  not exist in the element tree and `find.text` returns nothing rather than
  "off-screen". `MenuScreen` keeps its `ListView` deliberately — a 60-dish menu
  should stay lazy — so a test asserting on content below its fold must scroll first.
  `SettingsScreen` uses a `Column` in a `SingleChildScrollView` for the opposite
  reason: it is short, and a screen reader should not have to scroll to find a control.
  (The Discovery list was a lazy `SliverVenueGrid`, D27, until D61 removed
  Explore's list.) A sliver wholly below the fold is also "offstage" to a
  finder even when its children are built in the cache extent, so
  `find.text` on an item there finds nothing: pass `skipOffstage: false`,
  or scroll the list into view first.
- **A field that lives on `Menu`/`Dish` never needs a `schemaVersion` bump**
  (`MenuAnalysed.currentSchemaVersion`, 1) — bumping it re-analyses every
  cached scan through the text classifier and loses the pages (D22). The
  reply schemas went with the parser (D34).
- **Nothing under `lib/` may name Gemini (D32), nor any backend source file
  (D34).** The architecture test fails on `/v1/chat`, `googleapis.com`,
  `generativelanguage`, `x-goog-api-key`, `flutter_secure_storage` or
  case-insensitive `gemini` in any file under `lib/`, ARB and generated l10n
  included — new copy and comments too. `no_language_model_test.dart` also
  fails on a retired LLM name under `lib/` and on "gemini" under
  `backend/app/` or `backend/tools/`.
- **A scan's ref is its content fingerprint (D23); never key one on the
  clock.** And "in the cache" is not "visited": a visit is recorded only in
  `MenuController.open`, and Recent lists the history, not the cache.
- **Any change to the Dart vocabulary, normaliser, rules or the golden corpus
  needs `flutter test --dart-define=UPDATE_GOLDEN=true test/golden`, a copy of
  the new `vocabulary.json` to `backend/app/keto/vocabulary.json`, and a
  Python replay (`backend/check.sh`) (D25).** The corpus is 10 documents
  since D69. A change that should retire stored analyses needs a
  `schemaVersion` bump (weigh the D22 cost) or waits out the 7 days.
- **Python parity (D25): `re.ASCII` for Latin `\b`, the `regex` module for
  `\p{}`, UTF-16 code units for the 300-char caps and the fingerprint, Dart's
  `trim` not Python's `strip`.** Also Dart's lowercasing (`İ`→`i`, no final
  sigma), `toStringAsFixed(1)` ties-up for the score, half-away-from-zero
  `round()`, VM `num.toString()` for 10bis ids and `Uri.toString()` escapes for
  website links. `normalise` is not idempotent (`Ÿ`→`ÿ`→`y`); keep it so.
  `jsonDecode` rejects NaN/Infinity, so Python uses `parse_constant`.
- **A fallback chain falls through only when the backend could not answer
  (D25), and its `switch`es have no `default`.** Website menus:
  `backendUnreachable`, `backendUnavailable` (a 5xx naming no reason, #608),
  `backendRateLimited`, `offline`. Venue search has no chain since D39.
  The classifier, scan and chat chains are gone (D32): a text menu's
  `/v1/classify` failure goes to the router's rule engine, a scan has no
  fallback. A new failure reason must be placed deliberately.
- **Nothing reads Wolt or 10bis, on any platform (D39, D61).** There is no
  quick score, venue search or Discovery card; `UnreadPlatformAdapter`
  answers `platformNotRead` for both and sends nothing. Do not bring a Wolt
  or 10bis route, proxy, adapter, venue search, upload or image URL back,
  on the backend or the device: `docs/RESTAURANT_SOURCES.md` §2.3. Keep
  `platformNotRead` and `blockedByBrowser` apart: the latter is a website
  read in a browser with no backend.
- **Each D25 route name is pinned to one client file** by the architecture test,
  and the removed ones (`/v1/proxy/`, `/v1/venue-menus`, `/v1/venues/nearby`,
  `/v1/venues/search`) to none (D39). `/v1/text-menu` is not pinned: nothing
  calls it.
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
- **`FLOW_TEST_CONVENTIONS.md`'s examples do not match this codebase.** They
  reference `HomeScreen`, `VenueListScreen` and a string `status` field, none of which
  exist. They are illustrative, not runnable. Same for the hypothetical workflow files
  in `UNIT_TEST_CONVENTIONS.md`: the real CI is the single `.github/workflows/ci.yml`.
  Worth tidying both documents.

---

## Where the reasoning lives

- `architecture.md` §14 — the decisions log, now D1 to D61, each
  recording what was decided, why, and what it supersedes. The `(Phase 1)` markers throughout
  were added across both waves of that work. D10 was rewritten in place, not
  appended to: it first recorded that a connectivity pre-check was deliberately
  cut, then — in the second wave — that decision was reversed and the old
  paragraph replaced, per §18.6's rule that code and this document may not
  disagree. D11 and D12 record the backend (an accelerator amending D1/D9/D10)
  and the move to a backend-held Google Gemini key (superseding D3) the same
  way — as decisions with reasoning and a named cost, not a silent rewrite. D13
  (Phase 2, issue #41/#42) records what a Discovery venue card may claim before
  its menu is opened — a score and counts only for venues already cached on the
  device, nothing fetched on load or scroll.
- D61 (`architecture.md` §14) is the newest entry: a phone reads Wolt and
  10bis no more and does what the browser does (the owner's decision of
  2026-12-16); Explore lists no venues on any platform.
- D52 (`architecture.md` §14): ten security controls
  before the cloud goes live; `docs/SECURITY.md` is its working list.
- D44 (`architecture.md` §14): the restaurant map is
  the first tab, Discovery moved to `/explore`.
- D43 (`architecture.md` §14): Keton 0.5.1 serves, 0.4
  is the rollback (#538). D42: no consent banner,
  the consent comes from the terms of use (#604). D41 is #601's.
- D39 (`architecture.md` §14): the backend leaves Wolt and
  10bis alone, the quick score and platform photos go
  (`docs/RESTAURANT_SOURCES.md`, direction B). D38: a long menu's dishes past
  `KETON_MAX_DISHES` get a background second pass. D37: the net-carb limit and dietary
  toggles left Settings. D36 is the photo reader decision (#572): built and joined,
  off by default. `docs/OCR_PHOTO_BAKEOFF.md` has the numbers.
- D34 (`architecture.md` §14) is an earlier entry: what was left for a
  language model is deleted (#557). Its "Old data" and "What it costs"
  paragraphs say how old cache rows are handled.
- D33 (`architecture.md` §14): scans read on the server
  with no tokens (#506, #507). Its measured table and "What it costs" list
  are the honest summary (photographs lose dishes, CPU on the server,
  Tesseract a system package, names kept from Gemini).
- D32 (`architecture.md` §14): no Gemini, in the app or
  the backend (#557). Its "What it costs" list is the honest summary (no model
  without a backend, no scans until #506/#507, no menu questions, dead
  prompt/parser code kept for parity, deleted by D34).
- D31 (`architecture.md` §14): Keton on the backend. Its
  "What it accepts", "What it costs" and "Not built, and not decided" lists
  are the honest summary (wording partly approved 2026-12-08, no carb estimate, a 563 MB bundle,
  a second store, nothing hosted). §17 items 8 to 14 are its open questions.
- D25 (`architecture.md` §14): its "What it accepts" and
  "What it costs" lists are the honest summary of the risk (Wolt and a server's
  address, the two copies of the logic, the unhosted backend). `backend_plan.md`
  §3.3 is the route contract and §4 item 9 the client seams.
- `architecture.md` §17 — open questions, each with the default the code
  follows. Open question 1 ("which OpenRouter model to pin") is closed as posed
  by D12 — there is no OpenRouter model any more — and moot since D32, which
  removed Gemini too. Question 2 (the Wolt
  venue-search endpoint) is answered as far as third-party evidence goes —
  `phase2_discovery_research.md` §2 — but not verified by a live call; the
  browser recording (#38) is still outstanding. Question 4
  (`net_carbs_estimate`) was answered in the second Phase 1 wave (issue #30).
  Question 5 (cache TTL) has not changed since the first wave: still 24 hours,
  still recorded as a guess, just a guess in one named place (`menuCacheTtl`).
  Question 6 (hosting the backend beyond `localhost`, issue #109) is still
  open on purpose: D11's "accelerator, never a dependency" is exactly what
  makes that safe to leave open.
- `phase2_plan.md` and `phase2_discovery_research.md` are Phase 2's own
  planning documents — an execution plan and issue list, then the research
  that unblocked the Discovery chain a first run of that plan had deferred.
  Read them for the reasoning behind individual Phase 2 issues; this document
  and `CLAUDE.md`/`architecture.md` are where that reasoning gets reconciled
  against what actually shipped.
- The commit messages on #90, #91, and the pull requests merged into
  `claude/phase-1-milestones-parallel-26wbh2` carry the reasoning for individual
  Phase 1 decisions; the pull requests closing #94–#103 carry the same for the
  backend and D11/D12, and #124–#154 for Phase 2 and D13, including the
  corrections made to agents' first attempts and why.
- Issue #36 (the first documentation pass) reconciled `CLAUDE.md`,
  `architecture.md`, `MILESTONE_CONVENTIONS.md` and this file against the code
  as it stood after the second Phase 1 wave — including three reversed
  decisions, a parallel-track backend scaffold that landed with no client
  wiring, and a `MILESTONE_CONVENTIONS.md` phase breakdown that had drifted
  from the milestones actually created on GitHub. Issue #97 (this pass) did the
  same after the backend foundations and hosted-classification milestones
  landed, adding D11 and D12 and correcting every reference to OpenRouter, a
  user-supplied key, or a client-only web build across these documents,
  `backend_plan.md`, `MILESTONE_CONVENTIONS.md` and `tool/README.md`.
- `m15_openrouter_models_fix.md` and `m16_structured_output_fix.md` are
  post-mortems from a different application and a different provider, but they
  are still the best evidence available on hosted-LLM failure modes in
  general, and their lessons — distinct failure reasons, a strict-schema
  request with a fallback, verifying the pinned model before release — are
  encoded as rules in §9, later against Gemini rather than OpenRouter; since
  D32 no hosted LLM is called at all.
