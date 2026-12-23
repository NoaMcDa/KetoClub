# Komeet (formerly KetoClub) — Architecture

**Status:** living design document. **Phase 1 is built** — build-order steps 1 to 5
(§16): the models and service contracts, the bilingual heuristic engine, Wolt
ingestion with a Hive cache, the classified menu screen and Waiter Card, and the
LLM client with its router and Settings. **Phase 3 backend foundations and hosted
classification landed next** (D11, D12): a local FastAPI backend (`backend/`)
proxies Wolt for the web build and forwards one chat completion per menu to
Google Gemini. **Since D17, iOS and Android call Wolt and Gemini themselves**:
the backend's proxy and chat routes serve the web build only, and a phone calls
Gemini directly with an API key the user pastes into Settings. Phase 2 (10bis,
nearby search) is still to come. When code and this document disagree, fix one of
them in the same pull request; the entries marked *(Phase 1)* below record where
that already happened, D11/D12 in §14 record the backend addition, and D17 records
where the phones stopped using it. **D25 then brought the phones back to it:** a
build with `KETOCLUB_BACKEND_URL` asks the backend first on every platform, for
a complete result (menu and analysis, scan, text menu, website menu, venue
search), with the device's own engines kept as the fallback. **D31 lets the
server answer a text menu with Keton**, KetoClub's own trained dish classifier,
in place of Gemini: with `CLASSIFIER_ENGINE=keton` and a bundle loaded, the
server's order for a text menu is the analysis cache, Keton, then the rule
engine, and nothing on that path calls Gemini. It is off by default, the
device chain is unchanged. Keton has run only on one desktop and its
defaults were measured there; it has not been hosted (§17). **D32 removes Gemini completely**
(#557): no code path in the app or the backend calls Gemini, and no client or
server holds a Gemini key. The app classifies a text menu through the
backend's `/v1/classify` (Keton or the server's rules) when it has a backend
URL and with its own rule engine otherwise. **D33 reads scans with no
tokens** (#506, #507): `/v1/scan` reads photographs and PDFs on the server (a
PDF's text layer, else Tesseract, then a positional structurer) and classifies
the read menu as it classifies a paste, so Keton or the server's rules answer
it; a build with no backend, or a server with no Tesseract for a photograph,
still says reading is not available yet. **D34 removes what was left for a
language model** (#557): the prompt, the reply parser, the `llm` engine stamp,
the carb budget and the net-carb estimate are deleted in the app and the
backend. **D35 shrinks a PDF menu over the upload limit on the device and
sends it** (#506): a pure-Dart rewrite that keeps what the reader reads, so
a PDF is never refused for its size; the limits are set for hosting (6 pages
of 3 MiB, under Cloud Run's 32 MiB) and a 413 is its own `tooLarge` reason.
**D36 chose** a second photo reader, Surya, that was built and never switched
on; **D68 deletes it**, and Tesseract reads the photographs. **D37 removes the
net-carb limit and the dietary toggles from Settings.** **D39 has the backend fetch nothing from
Wolt or 10bis, removes the quick score and shows no platform photograph**
(`docs/RESTAURANT_SOURCES.md`, direction B's removals): a phone reads Wolt and
10bis itself, the web build cannot read them at all. **D61 has the phone do
what the browser does** (the owner's decision of 2026-12-16): no platform
reads Wolt or 10bis any more, a link to either opens a page offering the
Scan tab and the restaurant's own website, and Explore lists no venues on
any platform. The `claude/keton-epic` branch has been pushed
and a draft pull request (#573) opened, on the owner's decision.
Where a sentence above or a section below describes a Gemini path, the
prompt or parser, an `llm` result, the carb budget or a net-carb estimate,
it is history and D32 to D39 are the current state; where one says a phone
reads Wolt or 10bis or lists Wolt's venues, D61 is.

**Audience:** anyone about to write the first line of Dart for KetoClub, and anyone
reviewing it.

This document resolves the contradictions between the older planning documents
(`README.md`, `feature_prioratization`, `CLAUDE.md`, and the m15/m16 research
notes). The resolutions are recorded in §14 so nobody has to re-derive them.

---

## Table of contents

1. [What KetoClub is, in one paragraph](#1-what-ketoclub-is-in-one-paragraph)
2. [Architecture at a glance](#2-architecture-at-a-glance)
3. [Guiding constraints](#3-guiding-constraints)
4. [The runtime pipeline](#4-the-runtime-pipeline)
5. [Project structure](#5-project-structure)
6. [Components](#6-components)
   - 6.1 Menu ingestion (platform adapters)
   - 6.2 Classification engine
   - 6.3 Waiter script generation
   - 6.4 Local storage
   - 6.5 Location and venue search
   - 6.6 UI and state management
7. [Domain model](#7-domain-model)
8. [External integrations](#8-external-integrations)
9. [LLM integration contract](#9-llm-integration-contract)
10. [Failure handling](#10-failure-handling)
11. [Security and privacy](#11-security-and-privacy)
12. [Localisation](#12-localisation)
13. [Platform notes](#13-platform-notes)
14. [Decisions log](#14-decisions-log)
15. [Testing strategy](#15-testing-strategy)
16. [Build order and extension points](#16-build-order-and-extension-points)
17. [Open questions](#17-open-questions)
18. [Engineering standards](#18-engineering-standards)
    - 18.1 SOLID, as concrete rules for this codebase
    - 18.2 The import graph is a DAG
    - 18.3 Clean-code rules
    - 18.4 Tests from day one
    - 18.5 Continuous integration
    - 18.6 Definition of Done for a pull request
    - 18.7 What these standards changed in the architecture

---

## 1. What KetoClub is, in one paragraph

KetoClub is a Flutter app (web, iOS, Android) for people on a ketogenic diet who
want to know what they can order at a restaurant. The user picks a venue, the app
pulls that venue's live menu straight from a delivery or POS platform (Wolt first,
then 10bis, later Tabit and Ontopo), classifies every dish as 🟢 order-as-is,
🟡 order-with-a-change, or 🔴 not keto, and for every yellow dish produces an exact
sentence to say to the waiter. Classification is done by Google's Gemini model:
through KetoClub's own backend, which holds a key no client ever sees, whenever
the build has a backend URL (D12, D25); otherwise on iOS and Android directly
with the user's own API key (D17); the web build has no other route. When there is no key
or backend, no consent, or no network, an on-device rule engine gives a coarser
answer. Since D31 a backend may instead answer a text menu with Keton, its own
trained classifier, and then calls no Gemini for it. **Since D32 nothing calls
Gemini:** a text menu is classified by the backend (Keton or its own rules)
when the build has one and by the on-device rule engine otherwise, and the
sentences above about Gemini and keys are history (D34 removed the rest). A small local FastAPI
backend (D11) also proxies Wolt's menu API so the
web build can fetch a live menu despite CORS, and since D25 it reads, classifies
and scans on its own, returning complete results to every platform. The backend
is an accelerator, not a dependency: with none configured, or when it cannot
answer, the app behaves exactly as the fully client-only version did, and it
stores nothing about any individual user — see §11.

---

## 2. Architecture at a glance

```
┌──────────────────────────────── Device (Flutter) ────────────────────────────────┐
│                                                                                  │
│  ┌───────────── Presentation ─────────────┐   ┌────────── State (provider) ────┐ │
│  │ VenueSearchScreen  MenuScreen           │◄──│ VenueSearchController          │ │
│  │ SettingsScreen     WaiterCardSheet      │   │ MenuController                 │ │
│  │ DishCard  StatusBadge  WaiterScript     │   │ SettingsController             │ │
│  └────────────────────────────────────────┘   └───────────────┬────────────────┘ │
│                                                               │                  │
│  ┌──────────────────────────── Services ─────────────────────▼────────────────┐ │
│  │                                                                             │ │
│  │  MenuRepository ── PlatformMenuAdapter ── WoltAdapter / TenBisAdapter / …   │ │
│  │        │                                                                    │ │
│  │        ▼                                                                    │ │
│  │  MenuClassifier ── RoutingMenuClassifier ┬── BackendMenuClassifier (D32)   │ │
│  │                                       │     POST /v1/classify; notConfigured│ │
│  │                                       │     without I/O when no backend URL │ │
│  │                                       └── HeuristicMenuClassifier           │ │
│  │                                                                             │ │
│  │  LocationService   VenueSearchService   MenuCache   InstallIdStore          │ │
│  └───────────────┬──────────────────┬────────────────┬──────────────┬──────────┘ │
│                  │                  │                │              │             │
│           geolocator           http client      Hive (cache)  shared_preferences │
└──────────────────┼──────────────────┼──────────────────────────────────────────────┘
                   │                  │
        OS location services   ┌──────┴──────────────────────────────────────────┐
                               │ consumer-api.wolt.com*    www.10bis.co.il        │
                               │ tgp-api.tabit.cloud       ontopo.com             │
                               │ {KETOCLUB_BACKEND_URL}/v1/venue-menus, /classify │
                               │   /scan, /website-menu, /venues/…,               │
                               │   /proxy/wolt/…, /menus (D11/D24/D25; no /chat,  │
                               │   no Google host, D32)                          │
                               └─────────────────────────────────────────────────┘
```

\* direct from iOS/Android when there is no backend, or as the fallback when it
cannot answer (D25); the web build reaches Wolt through the backend proxy when
`KETOCLUB_BACKEND_URL` is configured (D11, §13). Since D25 every platform built
with that define asks the backend's complete-result routes first, behind the same
service interfaces the diagram shows, and the direct Wolt call from a phone is
the fallback. *(D32: the device's Gemini fallback is gone; a text menu the
backend cannot classify is answered by `HeuristicMenuClassifier`.)*

**Keton runs on the backend only (D31).** The diagram is the device, and the
device does not change: it has no model of its own, and since D32 its only
engine is `HeuristicMenuClassifier`, behind the router as drawn. Behind
`/v1/classify` and `/v1/website-menu`, a
server with `CLASSIFIER_ENGINE=keton` and a loaded bundle runs Keton, an
encoder exported to ONNX (fp32) and run on the server's CPU by ONNX Runtime
(`backend/app/model/`), in place of the Gemini call. Its result reaches the
device as an ordinary `MenuAnalysed` stamped `ModelEngine` (§7). With the
setting `off` (the default) the server is the D25 server. *(D32: `off` now
answers every text menu with the rule engine stamped `notConfigured`; no
setting reaches Gemini.)*

Three layers, one direction of dependency: **presentation → state → services**.
Services never import Flutter widgets. Models are plain Dart and are shared by all
three layers.

---

## 3. Guiding constraints

These are the rules every component in this document obeys. They are numbered so
issues and reviews can cite them.

1. **Client-first, backend-optional (D11).** The Phase 3 backend
   (`backend/`, run locally on `localhost:8000`) is an accelerator, never a
   dependency: with no `KETOCLUB_BACKEND_URL` configured, the app behaves exactly
   as the fully client-only version did; since D25, with one configured, the
   backend is asked first on every platform and the device's own adapters and
   engines answer whenever it cannot. Every classified-menu result still lives
   on the user's device; the backend keeps short-lived proxy, completion and
   analysis caches and the shared menu store (§6.4, `backend_plan.md`), never a
   per-user record — with one exception since D50: a signed-in contributor's
   profile row (`user_accounts`: a Firebase uid, a nickname or none, the
   anonymous choice, a date), deleted with the account.
2. **One codebase, three targets.** Web, iOS and Android share all business logic.
   Platform differences are confined to permissions, HTTP transport and layout.
3. **The key belongs to whoever makes the call (D12, D17, D25).** On web the
   language model is reached through KetoClub's backend, which holds a Google
   Gemini key server-side, and the browser holds no key at all. On iOS and
   Android the app calls Gemini itself with a key the user pastes into Settings,
   kept in the Keychain or Keystore and sent to Google alone; since D25, when
   the build also has a backend, that key is used only if the backend cannot
   answer. Either way the consent toggle in Settings decides whether dish text
   leaves the device at all. *(D32: no key exists any more. No client or server
   holds a Gemini key; dish text leaves the device only for KetoClub's own
   backend, and only with consent.)*
4. **The engine is swappable.** Every classifier implements the same `MenuClassifier`
   interface. Exactly one file names the concrete implementations (§6.2). Swapping
   the LLM for rules, or adding a vision model later, touches that file and nothing
   in the UI.
5. **A wrong green is the failure that matters.** The user is at a table about to
   order. Rules 6 to 9 exist to make a wrong green rare and visible.
6. **Never invent a dish.** A classified dish must be traceable to the menu the app
   fetched. A dish the model names that the menu does not contain is not shown as a
   verdict.
7. **A yellow without an instruction does not exist.** The parser demotes a
   "modifiable" dish with an empty instruction to *unclassified*. It never promotes
   it to green and never renders a yellow card with a blank script.
8. **Unclassified is rendered, never dropped. Red is grouped, never hidden.** "The
   pizza was seen and is red" and "the pizza was not read" must not look alike.
9. **The model's answer is untrusted input.** It is JSON from a third party, shaped
   by text a restaurant typed. The parser validates shape, caps sizes, checks
   provenance, and never interprets any field as an instruction.
10. **Failures are distinct and named.** A timeout, a bad key, a rate limit, a
    retired model and a torn socket are five different things and get five
    different messages. Collapsing them into "no internet" cost the m15 team three
    investigations (`m15_openrouter_models_fix.md`); KetoClub does not repeat that.
11. **Only text leaves the device for classification.** Dish names, descriptions
    and option labels are sent. Nothing about the user, their location, or their
    history is sent to the model.
12. **No test makes a network call.** Every adapter and the LLM client sit behind
    an interface with a fake; fixtures are checked-in JSON.
13. **Engineering standards apply from the first commit.** SOLID, an acyclic
    import graph, clean-code rules, unit and flow tests, and a CI pipeline that
    gates every pull request are defined in §18 and are not deferred to "after the
    MVP". The workflow, lint configuration and architecture test landed with the
    first skeleton, before any feature code.

---

## 4. The runtime pipeline

```
 user picks venue (search, or pastes a Wolt URL / slug / 10bis ID)
          │
          ▼
 MenuRepository.load(VenueRef)
          │  cache hit (fresh)? ── yes ──► Menu (from Hive)
          │ no
          ▼
 PlatformMenuAdapter.fetch(ref)          one adapter per platform (§6.1)
          │  raw platform JSON
          ▼
 adapter.normalise(json) ──► Menu { categories[ Dish{name, description, price, options} ] }
          │
          ▼
 MenuClassifier.classify(menu)           RoutingMenuClassifier picks the engine (§6.2)
          │
          ├─ key present + online ──► LlmMenuClassifier
          │                              → MenuAnalysisPrompt (system + user + schema)
          │                              → LlmChatClient.complete()   ONE request per menu
          │                              → MenuResponseParser        (§9.4 rules)
          │
          └─ otherwise ───────────────► HeuristicMenuClassifier
                                         → regex over CARB_MODIFIERS / NON_KETO_BASES
                                         → template waiter scripts
          │
          ▼
 MenuAnalysis (sealed)                   Analysed{dishes, unclassified, engine} | Failed{reason}
          │
          ├──► MenuCache.put(venueRef, menu, analysis)     so a revisit costs no request
          │
          ▼
 MenuController ──► MenuScreen
     🟢 green  ·  🟡 yellow (expandable waiter script)  ·  🔴 red (inline; counter tile filters)
     ⚪ unclassified (listed, no colour)  ·  chip showing which engine produced the result
```

*(D32: the `LlmMenuClassifier` branch above is gone. The router's first slot
is now `BackendMenuClassifier`, one `POST /v1/classify` per menu, answered by
Keton or the server's own rules; with no backend URL it answers
`notConfigured` without I/O and the heuristic branch runs, stamped with that
reason. D34 deleted the prompt and parser named above as well.)*

Two properties of this pipeline are load-bearing:

- **Text is the one input shape for the classifier.** Whether a menu came from Wolt,
  10bis, Tabit, or (in Phase 4) a photographed page, the classifier receives a
  normalised `Menu` of strings. One prompt, one parser, one fake in every test.
  *(D34: no prompt or parser exists; the one fake per engine remains.)*
- **One request per menu, not per dish.** The backend's per-install rate limit
  (D12: 5/minute, 40/day) is the current shape of the same pressure D6 first
  named against OpenRouter's free tier. A whole menu is one call; the cache
  (§6.4) makes the second look at the same menu cost nothing, and the backend's
  own shared completion cache (D12, issue #103) means the *first* look at a
  venue another user already analysed can cost nothing either. Since D25 the
  complete-result routes have their own bucket (10/minute, 60/day, spent only
  on a Gemini call) and their own analysis cache (§6.4).

**With a backend (D25), the first three boxes can be one request.** Instead of
`adapter.fetch`, `normalise` and `classify` as separate steps, the adapter for
a Wolt, 10bis or website ref asks `GET /v1/venue-menus/…?classify=true` (or
`POST /v1/website-menu`) and receives the `Menu` and its `MenuAnalysed`
together. `MenuFetched.analysis` carries the analysis to the repository, which
caches it beside the menu; `MenuController` reuses it under the same
fingerprint-and-options check as any cached analysis and does not classify
again. When the backend cannot answer, the same adapter slot falls through to
the direct adapter and the pipeline above runs as drawn.

**On a Keton server (D31), the server's own classify step changes, and nothing
on the device does.** For a text menu the server runs, in order: the analysis
cache (keyed with `keton-<bundle version>+<copy fingerprint>` in the model's
place and no options, §6.4, #551, #552), Keton,
then the rule engine. Keton's own steps are: convert each dish to the Keton
dish input and validate it (§6.1), build the dish text, run the ONNX graph in
batches, apply the decision code and the green guard, and compose an
`AnalysedDish` per dish from fixed templates (§6.2, §6.3). A dish whose input
does not validate takes the rule engine's verdict inside the Keton analysis.
The result is cached and returned as a `MenuAnalysed` stamped
`{kind: "model", model: "keton", version}`. No Gemini call is made on this
path, not even as a fallback. The device reads the result as it reads any
backend analysis; its own chain (`RoutingMenuClassifier`, then
`FallbackMenuClassifier`, then the device engines) is the same as above.
*(D32: `FallbackMenuClassifier` and the device's model engine are deleted; the
device's chain is `RoutingMenuClassifier` over `BackendMenuClassifier` and
the rule engine.)*

---

## 5. Project structure

`CLAUDE.md` has the folders in brief. This is the full tree. Keep it flat; the
app is small enough that a feature-per-directory split would be ceremony.

```
ketoclub/
├── lib/
│   ├── main.dart                         # runApp(buildApp(buildDependencies()))
│   ├── di.dart                           # composition root: the ONLY file that constructs concrete services
│   ├── app.dart                          # MaterialApp, routes, theme, RTL/LTR, provider tree
│   │
│   ├── screens/
│   │   ├── map_screen.dart               # the first tab: stored restaurants on a map, a List, filters (#653, #654, D44)
│   │   ├── restaurant_screen.dart        # a stored restaurant's page, route /restaurant/{source}/{id} (#661, D44)
│   │   ├── venue_search_screen.dart      # Explore, at /explore under the Map tab (D44): the
│   │   │                                 # website field, "Paste or scan a menu", the Continue row
│   │   │                                 # and the drinks card; no venue list on any platform (D61)
│   │   ├── menu_screen.dart              # classified menu, filters (green / green+yellow / all)
│   │   ├── waiter_card_sheet.dart        # full-screen high-contrast script + copy button
│   │   ├── settings_screen.dart          # consent switch and text (the net-carb limit and dietary toggles left in D37) — no key section (D12, D32)
│   │   ├── terms_screen.dart             # Terms of use, from Settings → About: what using the app accepts, per build (D42)
│   │   ├── paywall_screen.dart           # KetoClub Premium's paywall, route /premium; draft copy (#664, D53)
│   │   ├── scan_screen.dart              # Scan tab: paste, QR, photos/PDF (read by the backend, D33; "not available yet" with none, D32)
│   │   └── saved_screen.dart             # Recent tab (was "Saved"): the visit history joined to the cache,
│   │                                     # offline access, remove, rename a scan (#48, #251, #313, #315; D23)
│   │
│   ├── theme/                            # design tokens as the app theme (rank 4, see below)
│   │   ├── app_tokens.dart               # raw sRGB constants converted from the artboard's oklch tokens
│   │   ├── verdict_colors.dart           # ThemeExtension<VerdictColors>: green/amber/red tones
│   │   ├── loader_colors.dart            # ThemeExtension<LoaderColors>: the comet, its amber, the plate, the skeletons' sweep (D79)
│   │   ├── app_typography.dart           # TextTheme over the bundled fonts, with Hebrew fallbacks
│   │   └── app_theme.dart                # AppTheme.light() / AppTheme.dark()
│   │
│   ├── widgets/
│   │   ├── dish_card.dart                # name, price, badge, expandable script (no net-carb chip, D34)
│   │   ├── status_badge.dart             # icon + colour, never colour alone
│   │   ├── waiter_script_widget.dart     # copyable instruction text
│   │   ├── engine_chip.dart              # "Rules" / "Keton 0.4" (from the stamp, #528, D31); no AI branch (D34)
│   │   ├── verdict_counter_tiles.dart    # the three counters double as the green/yellow/red filter (§6.6)
│   │   ├── keto_score_badge.dart         # renders nothing when the score is null, never a fallback 0.0
│   │   ├── app_shell.dart                # bottom-nav shell around the four tab-root routes (issue #11)
│   │   ├── failure_copy.dart             # pure: failure reason → message; exhaustive, no default
│   │   ├── category_chips.dart           # jump-to-category chips above a menu's dish list (#140)
│   │   ├── offline_banner.dart           # persistent offline banner (issue #68)
│   │   ├── fetch_failure_action.dart     # retry action for a failed fetch (#144)
│   │   ├── analysis_progress_row.dart    # names the engine while a menu is analysed (#137), on a loader strip (D29)
│   │   ├── komeet_mark.dart              # KomeetMark, the logo: a comet that is a map pin (#869, D79)
│   │   ├── comet_landing.dart            # CometLanding, the loading animation: the comet lands, the table is laid (#846, D79)
│   │   ├── keto_loader.dart              # KetoLoaderStrip, KitchenTalk (D29)
│   │   ├── menu_search_field.dart        # search within a loaded menu (#140)
│   │   ├── note_editor_sheet.dart        # personal, local-only notes on a dish (#131)
│   │   ├── rules_reason_banner.dart      # why a menu fell back to the rule engine (#125)
│   │   ├── rename_menu_dialog.dart       # a scanned menu's name and city (#315, D23)
│   │   ├── location_picker_sheet.dart    # Discovery's location picker: the device, a city (#443, D26),
│   │   │                                 # or a street found on an explicit tap (#449, D28); the map's too (D44)
│   │   ├── restaurant_map_view.dart      # the map itself; the ONLY file importing package:flutter_map (D44)
│   │   ├── map_pin.dart                  # a restaurant's pin: its keto score, coloured by band (D44)
│   │   ├── map_cluster_bubble.dart       # a zoomed-out cell's count bubble; a tap zooms in (D48)
│   │   ├── restaurant_card.dart          # the map's card and List row, score box, count tiles (D44)
│   │   ├── map_filters_sheet.dart        # the map's filters: score, distance, order-as-is, source (#654)
│   │   ├── premium_gate.dart             # passPremiumGate, premiumLocks, PremiumMark, premiumRoutePath (#664, D53)
│   │   ├── premium_prompts.dart          # PremiumPromptHost (map, Recent), PremiumMenuMilestones, PremiumQuietDay (D53)
│   │   └── mobile_qr_scanner.dart        # MobileQrScanner + its camera page; the ONLY file importing
│   │                                     # package:mobile_scanner (#182); here, not in services/, since it owns a page
│   │
│   ├── state/                            # ChangeNotifiers; constructor-injected with interfaces
│   │   ├── app_dependencies.dart         # immutable holder of service interfaces; filled by di.dart
│   │   ├── venue_search_controller.dart  # Explore: the pasted link and the Continue row (no search, D61)
│   │   ├── restaurant_map_controller.dart # the map: area reads, filters, search, selection, place (D44); app-lifetime
│   │   ├── restaurant_page_controller.dart # one restaurant's page (#661, D44)
│   │   ├── kept_menu_fit.dart            # how a restaurant's menu kept on this device suits the preferences (#779)
│   │   ├── menu_controller.dart
│   │   ├── saved_controller.dart         # the Recent tab (#48, #313): RecentEntry = VisitEntry + cached copy
│   │   ├── scanned_pages_registry.dart   # a scan's pages, in memory only, for "View pages" (#89)
│   │   ├── settings_controller.dart
│   │   ├── premium_controller.dart       # KetoClub Premium: sold, active, prices, buy, restore; app-lifetime (D53)
│   │   ├── theme_mode_controller.dart    # Light/Dark/System appearance setting (#129)
│   │   └── locale_controller.dart        # the app-wide language switch (not tied to one screen)
│   │
│   ├── services/                         # every folder: interface(s) + implementations + fakes-friendly seams
│   │   ├── platform/                     # rank 0 — abstractions over the device/runtime
│   │   │   ├── clock.dart                # abstract Clock { DateTime now(); }  (cache freshness, tests)
│   │   │   ├── app_logger.dart           # abstract AppLogger; never sees the key or an upstream body
│   │   │   ├── connectivity.dart         # abstract Connectivity { Future<bool> isOnline(); } — a hint, never a verdict (§14 D10)
│   │   │   ├── screen_brightness.dart    # raises brightness for the Waiter Card, restores it on close
│   │   │   └── qr_scanner.dart           # interface QrScanner { scan() → String? } + NoQrScanner (#182)
│   │   ├── storage/                      # rank 0 (api_key_store.dart deleted, D32)
│   │   │   ├── install_id_store.dart     # interface + PrefsInstallIdStore; replaces key_store.dart (D12);
│   │   │   │                             # read by the dish confirmation's client alone (D74)
│   │   │   ├── map_tile_cache.dart       # interface + HiveMapTileCache: the map's cells, `map_tiles` box (D48)
│   │   │   ├── menu_cache.dart           # interface + HiveMenuCache
│   │   │   ├── notes_store.dart          # interface + PrefsNotesStore: personal, local-only dish notes (#131)
│   │   │   ├── paywall_history_store.dart # interface + PrefsPaywallHistoryStore: Premium's milestones and reminders (D53)
│   │   │   ├── settings_store.dart       # interface + PrefsSettingsStore
│   │   │   └── visit_history_store.dart  # interface + HiveVisitHistoryStore: the menus opened on this
│   │   │                                 # device, `menu_history` box; never leaves it (D23, #307)
│   │   ├── location/                     # rank 0 (llm/ — the chat clients — deleted, D32)
│   │   │   ├── location_service.dart     # interface + sealed LocationResult (issue #37)
│   │   │   └── geolocator_location_service.dart # GeolocatorLocationService; the ONLY file importing package:geolocator
│   │   ├── venue/                        # rank 0
│   │   │   ├── venue_ref_resolver.dart   # pure: pasted URL / slug / ID → VenueRef
│   │   │   └── qr_payload_router.dart    # pure: a scanned QR payload → QrVenue / QrUnsupportedSource / QrPhotographInstead (#182)
│   │   │                                 # (venue_search_service.dart and wolt/, the Wolt venue search
│   │   │                                 # and its mapper: deleted, D61)
│   │   ├── place/                        # rank 0 — the location picker's street search (#449, D28)
│   │   │   ├── place_search_service.dart # interface + sealed PlaceSearchResult, the query rule
│   │   │   ├── backend_place_search_service.dart # the ONLY file naming `/v1/places/search`
│   │   │   ├── fallback_place_search_service.dart # backend first, Photon on backendUnreachable/timeout/rateLimited
│   │   │   └── photon/
│   │   │       ├── photon_place_search_service.dart # HTTP only; the ONLY file naming `photon.komoot.io`
│   │   │       └── photon_place_mapper.dart # pure: Photon GeoJSON → StreetPlace (fixture-tested, no I/O)
│   │   ├── restaurant/                   # rank 0 — the map's restaurants (#653, D44)
│   │   │   ├── restaurant_map_service.dart # interface + sealed results + NoRestaurantMapService
│   │   │   ├── backend_restaurant_map_service.dart # the ONLY file naming `/v1/restaurants`
│   │   │   ├── map_tile_service.dart     # interfaces MapTileClient, MapTileService + sealed results (D48)
│   │   │   ├── backend_map_tile_client.dart # the ONLY file naming `/v1/map/tiles/` and `/v1/map/clusters/` (D48)
│   │   │   ├── map_file_tile_service.dart # the file of restaurants shipped with the web app (#823, D72)
│   │   │   └── cached_map_tile_service.dart # ETag revalidation over the device's tile cache (D48)
│   │   │   └── backend_restaurant_map_service.dart # the ONLY file naming `/v1/restaurants`
│   │   ├── support/                      # rank 0 — Support KetoClub's tip jar (#676, D51)
│   │   │   ├── tip_store.dart            # TipSize (the product ids), TipStore, sealed TipResult, TipChannel, TipJar
│   │   │   └── store_tip_store.dart      # StoreTipStore; the ONLY file importing package:in_app_purchase
│   │   ├── premium/                      # rank 0 — KetoClub Premium's entitlement (#664, D53)
│   │   │   ├── entitlement.dart          # PremiumPlan (the product ids), Entitlement, sealed EntitlementResult, NullEntitlement
│   │   │   ├── premium_reminders.dart    # pure: the reminders before a trial ends and a yearly renewal; the store's manage URL (D53)
│   │   │   └── preview_entitlement.dart  # PreviewEntitlement: sells Premium, charges nothing, forgets on restart
│   │   ├── community/                    # rank 0 — KetoClub's shared menu store (D24)
│   │   │   └── menu_store_client.dart    # interface + BackendMenuStoreClient; the ONLY file naming `/v1/menus` (#309)
│   │   ├── account/                      # rank 0 — accounts for contributors (D50)
│   │   │   ├── auth_service.dart         # interface + sealed results + UnavailableAuthService
│   │   │   ├── firebase_config.dart      # the KETOCLUB_FIREBASE_* defines, parsed (pure)
│   │   │   ├── firebase_auth_service.dart # the ONLY file importing firebase_*, google_sign_in, sign_in_with_apple
│   │   │   └── account_client.dart       # interface + BackendAccountClient; the ONLY file naming `/v1/me` or sending `Authorization`
│   │   ├── menu/                         # rank 1 — may import storage/ and platform/
│   │   │   ├── menu_repository.dart      # interface + CachedMenuRepository (cache-first, adapter registry)
│   │   │   ├── platform_menu_adapter.dart# interface: fetch(VenueRef) → MenuFetchResult
│   │   │   ├── backend/
│   │   │   │   └── backend_menu_adapter.dart # a website's menu + analysis in one request; the ONLY
│   │   │   │                             # file naming `/v1/website-menu`, the ONLY website reader (D73)
│   │   │   ├── unread_platform_adapter.dart # UnreadPlatformAdapter: Wolt and 10bis, sends nothing,
│   │   │   │                             # answers `platformNotRead` on every platform (D61)
│   │   │   ├── stored_menu_adapter.dart  # StoredMenuAdapter, one per store source: a map restaurant's
│   │   │   │                             # menu (`place/<id>`) read again from the store through
│   │   │   │                             # RestaurantMapService.read; registered first (#736, #738)
│   │   │   ├── tabit/                    # not built; a future phase
│   │   │   └── ontopo/                   # Phase 4 (PDF links only), not built
│   │   └── classifier/                   # rank 1 — may import storage/ and platform/
│   │       ├── menu_classifier.dart      # interface only
│   │       ├── classifier_router.dart    # RoutingMenuClassifier: consent, connectivity, the backend, then rules
│   │       ├── backend_menu_classifier.dart # POST `/v1/classify` — the ONLY file naming it (D25, #328)
│   │       ├── backend_scanned_menu_classifier.dart # POST `/v1/scan` — the ONLY file naming it (D25, #328)
│   │       ├── heuristic_menu_classifier.dart
│   │       ├── scanned_menu_classifier.dart   # the scan path's sibling interface (D15) + UnavailableScannedMenuClassifier
│   │       └── scanned_classifier_router.dart # consent + connectivity, no rules fallback (#89)
│   │                                     # D32 deleted: llm_menu_classifier, vision_menu_classifier,
│   │                                     # fallback_classifiers, and the menu-question files;
│   │                                     # D34 deleted: menu_analysis_prompt, menu_response_parser
│   │
│   ├── models/                           # plain Dart, immutable, no Flutter beyond foundation
│   │   ├── venue.dart                    # VenueRef, MenuSource (the Venue class: deleted, D61)
│   │   ├── menu.dart                     # Menu, MenuCategory, Dish, DishOption
│   │   ├── analysis.dart                 # DishVerdict, AnalysedDish, MenuAnalysis (sealed); AnalysisEngine =
│   │   │                                 # RulesEngine | ModelEngine (Keton, #514) and countsAsAnalysis
│   │   │                                 # (#518, D31); currentSchemaVersion; LlmEngine deleted (D34)
│   │   ├── restaurant.dart               # MapArea, Restaurant, RestaurantCounts, RestaurantDetail (D44)
│   │   ├── map_tile.dart                 # TilePin, PinTile, MapCluster, ClusterTile, PinSource (D48)
│   │   ├── place.dart                    # KnownPlace: a city the user can look around (#443, D26);
│   │   │                                 # StreetPlace: a street a street search found (#449, D28)
│   │   └── failures.dart                 # MenuFetchFailureReason, MenuAnalysisFailureReason
│   │
│   ├── utils/
│   │   ├── constants.dart                # CARB_MODIFIERS, NON_KETO_BASES, templates, caps; Keton's copy
│   │   │                                 # (ketonWaiterLines*, ketonWhy*, …), read only by the server (#523, D31)
│   │   ├── classification_rules.dart     # compiled regexes for the heuristic engine
│   │   ├── text_normaliser.dart          # lowercase, strip niqqud/punctuation, for provenance
│   │   ├── price_format.dart             # agorot → ILS, locale-aware formatting
│   │   ├── venue_route.dart              # venueRoutePath + VenueOpenHint {name, city}, the venue
│   │   │                                 # route's arguments; replaced a bare String (D23, #307)
│   │   ├── known_places.dart             # the bundled list of Israeli cities the location picker
│   │   │                                 # offers, lookup by id and a bilingual search (#443, D26)
│   │   ├── map_filters.dart              # MapFilters, MapFilterKind, ScoreBand: the map's filters, pure (#654, D44)
│   │   ├── premium_gates.dart            # PremiumFeature, premiumMapFilters, PremiumAccess, PremiumGates: pure (#664, D53)
│   │   ├── paywall_milestones.dart       # PaywallMilestone, PaywallHistory, PaywallPolicy: the unasked paywall, pure (D53)
│   │   ├── map_tiles.dart                # MapTileSource; the ONLY file naming tile.openstreetmap.org (D44)
│   │   ├── geohash.dart                  # geohash encode, bounds, neighbours, cover; pure (D48)
│   │   ├── map_cells.dart                # MapCellPlan: which ≤12 cells a view reads, pins or bubbles (D48)
│   │   ├── map_clusters.dart             # mergeOverlapping: count bubbles joined where they would overlap (#784)
│   │   ├── mercator.dart                 # the web map's projection: how far apart two points are drawn (#784)
│   │   ├── restaurant_route.dart         # /restaurant/{source}/{id} and back (#661, D44)
│   │   └── keto_score.dart               # menu-level score from the dish verdicts, for KetoScoreBadge
│   │
│   └── l10n/
│       ├── app_en.arb
│       ├── app_he.arb
│       └── generated/                    # `flutter gen-l10n` output, committed; excluded from
│                                         # the analyzer, the coverage gate, the all-imports
│                                         # helper and the architecture test (§18.2)
│
├── test/
│   ├── architecture/
│   │   ├── import_rules_test.dart        # §18.2: layer order + cycle detection over lib/
│   │   └── no_language_model_test.dart   # no retired LLM name under lib/, no "gemini" under backend/ (D34)
│   ├── fixtures/                         # checked-in platform JSON + menu transcripts
│   ├── fakes/                            # one fake per interface, shared by unit and flow tests
│   ├── services/                         # mirrors lib/services/ one-to-one
│   ├── golden/                           # golden_drift_test.dart: committed goldens == a fresh export (D25)
│   ├── state/
│   ├── utils/
│   ├── screens/                          # one widget test per screen, dependencies faked
│   └── widgets/
├── integration_test/
│   └── flows/                            # §18.4: user journeys on a real browser/device (FLOW_TEST_CONVENTIONS.md)
├── test_driver/integration_test.dart     # driver for `flutter drive` on web
├── tool/
│   ├── check.sh                          # runs exactly what CI runs
│   ├── coverage_gate.sh                  # fails below the coverage threshold
│   ├── gen_coverage_helper.sh            # imports every lib/ file so untested files count
│   └── golden/                           # the golden parity corpus (D25, #320): golden_corpus.dart (inputs)
│                                         # and golden_export.dart (runs the real Dart code over them)
├── .github/workflows/ci.yml              # §18.5, gained a required `backend` job
├── docs/KETON_EVAL.md                    # the served Keton path scored on dev, test and gold (#533, D31)
├── docs/KETON_BUDGET.md                  # Keton's measured latency, memory and chosen defaults (#532, #552)
├── docs/KETON_HOSTING_FIT.md             # which free tiers fit Keton, on paper (#537)
├── docs/MODEL_RELEASE.md                 # how a bundle is released, pinned and rolled back (#538)
├── docs/KETON_0_5_1.md                   # the serving bundle: gate, drinks, weaknesses, latency (#538, D43)
├── docs/KETON_ON_PHONE.md                # the int8 desktop simulation of a phone (#508)
├── docs/OCR_RESEARCH.md                  # the free Hebrew readers measured (#505, D33)
├── docs/OCR_PHOTO_BAKEOFF.md             # history: the photo reader bake-off (#572, D36; D68)
├── ml/                                   # D31: untracked except README.md, requirements.txt and the code under
│   │                                     # ml/tags/ that .gitignore re-includes one file at a time (#513)
│   └── tags/                             # training (train_tags.py), the two decision trees (derive.py), the soft
│                                         # tree (decide.py), the ONNX export and card (export_onnx.py, #515)
├── ios/  android/  web/
├── pubspec.yaml
├── analysis_options.yaml                 # very_good_analysis + strict modes
│
└── backend/                              # D11 — Phase 3, optional at runtime
    ├── app/
    │   ├── main.py                       # app factory: CORS, lifespan, routers
    │   ├── config.py                     # pydantic-settings (ANALYSIS_*, …; no WOLT_*/TENBIS_* since D39; D31:
    │   │                                 # CLASSIFIER_ENGINE, MODEL_BUNDLE_*, MODEL_THREADS; at most 30, D74; D47:
    │   │                                 # STORE_BACKEND, FIRESTORE_*, PREDICTION_LOG_ENABLED)
    │   ├── models.py                     # analysis_cache (D25), stored_menus (D24; no install-id column; no wolt/tenbis rows, D39);
    │   │                                 # menu_cache and chat_cache are retired tables, dropped at startup
    │   ├── schemas.py                    # request/response models; the D25 bodies are camelCase
    │   ├── routers/                      # health, website, menus (D24); the D25 routes classify, scan,
    │   │                                 # website_menu (proxy, discovery, venue_menus, venues: gone, D39; chat: D32; text_menu: D69);
    │   │                                 # D31: admin (GET /v1/admin/metrics, operator only, #539);
    │   │                                 # D47: map_tiles (GET /v1/map/tiles/{cell}, /v1/map/clusters/{cell4})
    │   ├── services/                     # rate_limit, menu_store (D24); D25: classify, scan, analysis_cache,
    │   │                                 # website_fetch, request_body (wolt, tenbis, platform_menu: gone, D39);
    │   │                                 # D31: keton_classify (cache, Keton, rules; #527), prediction_log
    │   │                                 # (one document per analysis in the store, #535, D47), tile_cache
    │   │                                 # (the map's cells in memory, ETags, D47), metrics (in-memory counters, #539),
    │   │                                 # scan_improve (the second pass's job queue, D38), background_tail
    │   │                                 # (its Keton run from a worker thread),
    │   │                                 # model_bundle (ensure_bundle, the fetch's logic; the server never calls it, #520)
    │   ├── store/                        # D47: the store interface (base: protocols and the pure pin, cluster
    │   │                                 # and restaurant-id shapes; geohash), sql (today's tables behind it),
    │   │                                 # firestore_store (the cloud's), documents (the Documents seam,
    │   │                                 # InMemoryDocuments, CountingDocuments), firestore_documents (the
    │   │                                 # only google.cloud.firestore importer, lazy), factory (STORE_BACKEND)
    │   ├── model/                        # D31: Keton's serving code. Pure like keto/ (no web, HTTP or DB import,
    │   │                                 # test_model_purity.py); may import keto/. dish_input (+ its JSON Schema,
    │   │                                 # #544), sources/ (text, website converters; #546, #547;
    │   │                                 # the platforms' went, D69), dish_text (#521), runtime + runtime_state (ONNX, the
    │   │                                 # only importer of onnxruntime/tokenizers, #522), decision (#517),
    │   │                                 # templates (#523), keto_choice (#525), word_bank (+ .json, #548), compose (#524),
    │   │                                 # bundle_pin (verifies a bundle against its pin, #520), copy_fingerprint (#551)
    │   ├── reading/                      # D33: the scan reader: words, structure, pdf (pypdfium2), images, tesseract,
    │   │                                 # tessdata (the tessdata_best pins, #571, D36), reader,
    │   │                                 # readable (a photo too small or with no writing, #565)
    │   ├── keto/                         # D25: the Python port of the Dart menu logic — vocabulary (vocabulary.json,
    │   │                                 # a byte copy of the golden), normaliser, rules, heuristic, prompt, parser,
    │   │                                 # text_menu, dish_kind, score, fingerprint, models; imports no web/HTTP/DB code
    │   └── website/                      # the website locator, JSON-LD and HTML reader; the only one (D73)
    ├── tests/                            # respx-mocked; no test reaches the network
    │   ├── keton_bundle.py               # D31: a stand-in bundle of a few kilobytes; no real bundle in tests
    │   ├── fixtures/golden/              # the 9 golden JSON documents the Python port replays (D25)
    │   ├── fixtures/website/             # the website reader's pages and what it must read in them (D73)
    │   └── fixtures/model/               # D31: dish-input cases, dish-text rows from training code, decision rows
    ├── tools/                            # person-run (vision_smoke, #88, was deleted by D32); D31: model_eval (#533),
    │                                     # prediction_stats (#535), word_bank_seed/_mine (#548),
    │                                     # keto_choice_measure (#525),
    │                                     # fetch_model_bundle (#520), model_bench (#532), model_int8 (#508);
    │                                     # D33: ocr_read, ocr_eval (#505); fetch_tessdata (#571)
    ├── check.sh                          # mirrors tool/check.sh; its own required CI job
    └── README.md                         # setup, routes, the manual end-to-end check
```

**The `theme/` layer (issue #9):** rank 4, the same rank as `widgets/`. It holds the
design tokens (`app_tokens.dart`), the `ThemeExtension<VerdictColors>` the verdict
palette lives on, the bundled-font `TextTheme` and `AppTheme.light()` /
`AppTheme.dark()`. It sits at 4 rather than lower because a theme is themable UI
configuration, not a service or a piece of app state: it depends on nothing in
`state/` or `services/` (an `AppTheme` is built from constants alone, with no
injected dependency), and nothing below `widgets/` should ever need to read it —
`state/` controllers hold data, not colours. Rank 4 gives `widgets/` (4), `screens/`
(5) and `app.dart` (6) the read access they need to theme their output, while
keeping `state/` (3) and `services/` (2) from importing it, which would be a sign
that colour had leaked into a layer that must stay presentation-agnostic. The
`Colors.*`/`Color(0x...)` grep test (`test/architecture/theme_tokens_test.dart`)
enforces the flip side: no file outside `theme/` may declare its own colour
literal.

**Dependency rules, enforced by `test/architecture/import_rules_test.dart` (§18.2):**

- Layer order, lowest first: `models`, `l10n` → `utils` → `services` → `state` →
  `widgets`, `theme` → `screens` → `app.dart` → `di.dart`, `main.dart`. A file may
  import only files in its own layer or a lower one.
- Inside `services/`, sub-packages have a rank (shown in the tree). A sub-package
  may import only sub-packages of equal or lower rank. Within one sub-package the
  cycle check still applies.
- `models/`, `utils/` and `services/` import nothing from Flutter beyond
  `package:flutter/foundation.dart`.
- `screens/` and `widgets/` reach services only through a controller in `state/`.
- The full import graph of `lib/` has no cycles.
- Four host-string rules, enforced by `test/architecture/import_rules_test.dart`
  (D11, D12 — supersedes the single `openrouter.ai` rule this bullet used to
  state): since D61 `consumer-api.wolt.com`, `restaurant-api.wolt.com`,
  `/consumer-assortment/`, `x-wolt-web-clientid` and `/v1/pages/` appear in
  no file under `lib/` (no part of the app reads Wolt or 10bis),
  `NextApi/GetRestaurantMenu` only in the 10bis mapper's doc,
  `www.10bis.co.il` only in `services/venue/venue_ref_resolver.dart` (the
  "open on 10bis" link), no `/v1/proxy/` route anywhere (D39), and
  the retired `menu/data` path nowhere at all (#168); `/v1/chat` nowhere
  (D32); `/v1/menus` only in
  `services/community/menu_store_client.dart` (D24); the D25 routes each in
  the one client that calls them — `/v1/website-menu` in
  `services/menu/backend/backend_menu_adapter.dart`, `/v1/classify` in
  `services/classifier/backend_menu_classifier.dart`, `/v1/scan` in
  `services/classifier/backend_scanned_menu_classifier.dart`, and the removed
  `/v1/venue-menus`, `/v1/venues/nearby` and `/v1/venues/search` nowhere (D39);
  `/v1/places/search` only in `services/place/backend_place_search_service.dart`
  and `photon.komoot.io` only in
  `services/place/photon/photon_place_search_service.dart` (D28);
  `KETOCLUB_BACKEND_URL` only in `di.dart`; and `openrouter` and `sk-or-`
  appear nowhere under `lib/` at all. Since D32, `googleapis.com`,
  `generativelanguage`, the `x-goog-api-key` header, `flutter_secure_storage`
  and (case-insensitive) `gemini` appear nowhere under `lib/` either — every
  file, ARB and generated l10n included. Concrete service classes are
  constructed in exactly one file: `di.dart`.

**Dependencies (initial `pubspec.yaml`):**

| Package | Why |
|---|---|
| `http` | Restaurant APIs; on web, since D11, KetoClub's own backend's proxy routes (`/v1/proxy/wolt/…`); on every platform with a backend URL, since D25, the backend's complete-result routes. Since D32 no Google host and no `/v1/chat`. Small, works on all three targets. |
| `provider` | State management. `ChangeNotifier` per screen is enough at this size. |
| `geolocator` | Device location on web, iOS, Android. |
| `hive` + `hive_flutter` | Menu and analysis cache. |
| `shared_preferences` | Non-secret settings (filters, language, last venue) and, since D12, the anonymous install id the web build sends to the backend. |
| ~~`flutter_secure_storage`~~ | Removed by D32: it held only the user's own Gemini key on iOS and Android (D17). Dropped by D12, reinstated by D17, removed again by D32. |
| `flutter_localizations` + `intl` | Hebrew and English UI, RTL, number formatting. |
| `url_launcher` | Open the venue on the source platform. |
| `connectivity_plus` | Backs `Connectivity`, the pre-flight hint `RoutingMenuClassifier` consults before spending a backend request (§6.2, §8, §14 D10 — reinstated in Phase 1, extended to the backend by D11; since D32 the request is `/v1/classify`). |

Dev dependencies: `flutter_test` and `integration_test` (SDK), `very_good_analysis`
(lints, §18.3). Add `fake_async` when the first timeout is under test (§18.4).

Nothing else until a concrete need appears. In particular no code generation, no
`freezed`, no `riverpod`: the app is small, and each of those adds a build step.

---

## 6. Components

### 6.1 Menu ingestion (platform adapters)

*(D39: the backend no longer fetches Wolt or 10bis. A phone's Wolt and 10bis
adapters call the platforms directly; in a browser they send nothing.
`BackendMenuAdapter` serves website
menus only. Where this section describes a proxy base or a backend menu
route for either platform, it is history. D61: no platform reads Wolt or
10bis now. Both adapters are deleted; one `UnreadPlatformAdapter` per
source sends nothing and answers `platformNotRead` on every platform, and
only the two mappers are kept, for the golden corpus and Keton's tooling.)*

One adapter per platform, all behind one interface:

```dart
abstract interface class PlatformMenuAdapter {
  MenuSource get source;                       // wolt, tenbis, tabit, ontopo
  bool canHandle(VenueRef ref);                // by source, or by parsing a pasted URL
  Future<MenuFetchResult> fetch(VenueRef ref); // never throws
}

sealed class MenuFetchResult {}
final class MenuFetched extends MenuFetchResult { final Menu menu; final MenuAnalysed? analysis; } // analysis: D19 PDF, D25 backend
final class MenuFetchFailed extends MenuFetchResult { final MenuFetchFailureReason reason; }
```

Each adapter does two things and only two: an HTTP GET (or the token dance Tabit and
Ontopo need), and normalisation of the platform's JSON into the shared `Menu` model.
The normalisation rules that matter:

| Platform | Identifier | Price unit | Structure to flatten | Options |
|---|---|---|---|---|
| Wolt | `venue_slug` from the public URL | integer agorot → divide by 100; no currency in the payload, `ILS` assumed | `categories[].item_ids`, then each `subcategories[].item_ids` flattened into the parent → `items[]` by id | `items[].options[].option_id` → `options[]` by id; each value's `name` is appended to the dish's option text |
| 10bis | numeric `restaurantId` | decimal ILS as-is | `categoriesList[].dishList[]` | `dishOptionsList[]` |
| Tabit | `siteId` | check on first real payload | POS kitchen groups → categories | forced questions and modifiers |
| Ontopo | `venue_id` | n/a | returns `menu_pdf_url` / `external_menu_url`, not items | n/a |
| Website (D19) | the normalised pasted URL | never read: `price: 0`, no price shown | JSON-LD `MenuSection`s; else page text or a PDF read by vision | none |

Option labels ("Choice of side: potato purée / green salad") are part of the text the
classifier sees, because a dish's yellow-ness often lives in the options, not the
description — refined by D14 (§14): a non-keto **base** is never matched inside
option text, only within the dish's own name and description, and an option
**value** that names a removal ("No onions", "ללא אלף האיים") is dropped
entirely rather than read as an ingredient the dish arrives with. §6.2 has the
exact rule order the heuristic engine runs.

*(Phase 1; history: D69 deleted the Wolt and 10bis mappers this part describes.)*
Two normalisation rules the Wolt payload forced, both in
`wolt_menu_mapper.dart`: an `item_id` a category lists but `items[]` does not
contain is **skipped**, not an error; and a dish id appearing in two categories is
**deduplicated, first category winning**, because Wolt does list one item twice and
a duplicate id would break the parser's provenance and skipped-dish rules (§9.4
rules 3 and 7). An individually malformed `items[]` entry currently fails the whole
fetch as `platformChanged`, on the grounds that a loud schema-drift signal beats a
silently missing dish; if real payloads ship the occasional odd entry — a null price
on a "call for price" item — that trade should be revisited against a real
recording. *(#168)* The one real recording (#168) had no such
entry, so the trade stands. It was replaced on 2026-12-08 by
`wolt_inventa_menu.json`, an invented menu in the same shape (the recording
stays in git history).

*(#168)* Wolt's `/v4/venues/slug/{slug}/menu/data` endpoint began answering every
anonymous caller with `200` and a zero-byte body (measured 2026-09-25 against two
venues, with and without the web-client headers), so the Wolt adapter now reads the
**consumer-assortment** endpoint wolt.com's own web app uses —
`GET consumer-api.wolt.com/consumer-api/consumer-assortment/v1/venues/slug/{slug}/assortment`
— sending the web-client header set §6.5's venue search already sent, now shared
from `lib/utils/wolt_headers.dart`. The payload keeps the three flat collections, so
the mapper's join survived; what changed is recorded in `wolt_menu_mapper.dart`'s
class doc comment: no top-level `currency` (the mapper assumes `ILS`, the currency of
every Wolt Israel venue), item options are objects whose `option_id` points into
`options[]` (the item-level `name` labels the group when it differs), photos move to
`images[0].url`, categories may carry `subcategories` (flattened into the parent,
inferred — every recorded one is empty), a `disabled_info` item is kept, and no venue
name is carried. An empty or non-JSON `2xx` body is still `platformChanged`, never an
empty menu. Device cache keys (`wolt/<slug>`) did not change, so Saved entries and
`lastVenue` survive the port.

*(#516)* Each `DishOption` also carries two facts the trained dish classifier
(Keton, #511) reads, and only Wolt supplies: `required` (`bool?`, whether the
diner must choose from the group) and `paid` (`List<bool>?`, parallel to
`values`, whether each value costs extra). The Wolt mappers, Dart and Python,
read `required` per dish from the dish's own reference to the group —
`items[].options[].multi_choice_config.total_range.min >= 1`, null when `min`
is missing or not a number — because one group is referenced with different
minimums by different dishes, so a `DishOption` is built per dish, never
shared. `paid` comes from the top-level `options[].values[].price`: true when
it is a number above 0, false otherwise. Every other source writes both as
null. `toJson` always writes both keys, after `values`; `tryFrom` reads them
tolerantly (a non-bool `required`, or a `paid` that is not a list of bools as
long as `values`, reads as null and never fails the entry), so a menu cached
before #516 still reads, with both null. Neither field is part of
`dishSearchText`, so the menu fingerprint, the prompt and the cached analyses
keyed on them do not change, and no `schemaVersion` bump was needed (D22).

*(D31, #544)* **The Keton dish input.** On the server, Keton reads every dish in
one JSON shape, whatever source the menu came from: `{category, name,
description, options: [{label, required, values: [{name, paid}]}]}`. Every key
is required and no other is allowed; `null` in `required` or `paid` means the
source does not know. There is one validator, `validate` in
`backend/app/model/dish_input.py`, which never raises and returns a
`KetonDishInput` or an `InvalidDishInput` whose errors name the field and the
rule, never the dish text. `keton_dish_input.schema.json` beside it is
generated from the model; the Python validator is the authority. Each source
converts its `Menu` with one converter under `backend/app/model/sources/`,
registered in `CONVERTERS` by source name: `scan`
(pasted text, #546: no options, and a dish above the first heading gets the
caller's placeholder category) and `website` (#547: no options; a linked PDF
stays on the vision path). A dish that does not validate is never sent to
Keton: it takes the rule engine's verdict inside the Keton analysis. A source
with no converter (`wolt` and `tenbis` since D69, `tabit`, `ontopo`) is answered by the rule engine. The
device never builds this shape.

`MenuRepository` owns the adapter registry, resolves a pasted URL to a `VenueRef`,
checks the cache first (§6.4), and is the only thing the controllers call.

*(D73: `FallbackMenuAdapter` and the direct website reader are deleted.
`BackendMenuAdapter` is registered alone for websites, through
`POST /v1/website-menu`. With no backend URL it answers `websiteNoServer`, and
without the analysis consent `websiteNoConsent`; both send nothing. The next
paragraph is history where it speaks of a second adapter.)*

*(D25)* With a backend URL configured, each registered adapter is a
`FallbackMenuAdapter` over two adapters for the same source: a
`BackendMenuAdapter` (`services/menu/backend/`), which reads the menu **and its
analysis** in one request — `GET /v1/venue-menus/{wolt|tenbis}/{id}?classify=true&
netCarbLimitGrams=N&constraints=…` (one repeated `constraints` parameter per
prompt fragment, never comma-joined) or `POST /v1/website-menu {url, options}`,
under a 120 s timeout (`backendMenuTimeout`: a cold analysis was measured at
33.5 s, §17.1) — and the direct adapter the app used before. The backend's
analysis rides on `MenuFetched.analysis` only when it carries the options the
menu screen would build now and `schemaVersion` 1; otherwise it is dropped and
the device classifies as usual. `CachedMenuRepository` caches it beside the
menu and passes it on, so `MenuController` knows it arrived with the fetch
(and skips the D24 upload, which the server's own write made redundant). The
backend is asked only while the user's AI-analysis consent is on
(`FallbackMenuAdapter.usePrimary`), because these routes analyse what they
read; without consent the device reads the menu its own way. The fallback
fires on `backendUnreachable` (no answer, a timeout, or a reply outside the
route contract) and on `offline` (the backend could not reach the platform,
which another network may still do); every other reason is the platform's or
the site's own answer and stands. Discovery's quick score (D13, D21) is
exempt: `AppDependencies.estimateMenuRepository` is a second
`CachedMenuRepository` over the **direct** adapters and the **same** Hive
cache, so scoring a screenful of cards never asks the server to classify.

**Web caveat (important):** the restaurant platform APIs do not send CORS headers
for arbitrary origins. Native iOS and Android HTTP stacks do not enforce CORS, so the
adapters work there as written. In a browser they will be blocked unless the request
goes through KetoClub's own backend proxy (D11, §13) — `WoltMenuAdapter` takes an
optional `proxyBase` for exactly this, wired in `di.dart` only when the web build was
compiled with `--dart-define=KETOCLUB_BACKEND_URL=…` and a proxy is not otherwise
used. With no backend configured, live menu fetching on the web build is still
blocked and paste-a-menu (Phase 4) remains the fallback path; see §13. Since D25
the web build asks the backend's `/v1/venue-menus` first, and the raw proxy
routes above are what its fallback adapter calls.

### 6.2 Classification engine

```dart
abstract interface class MenuClassifier {
  /// Never throws. One call per menu.
  Future<MenuAnalysis> classify(Menu menu, {ClassificationOptions options});
}
```

Three implementations, one router:

**Since D32 (#557) the device has two engines, not three.** `LlmMenuClassifier`
and the chat clients under it are deleted, and so are `FallbackMenuClassifier`
and `FallbackScannedMenuClassifier`, which existed only to reach the device's
own model engines. On every platform the router's first slot is
`BackendMenuClassifier` (`POST /v1/classify`), built by `menuClassifierFor` in
`di.dart`; with no backend URL it answers `notConfigured` without I/O and the
rule engine answers. The paragraphs below that describe `LlmMenuClassifier`,
the D25 chain and the question answerer are history.

**`LlmMenuClassifier`** *(deleted by D32)* — the primary engine. Builds one prompt from the whole
menu (§9.1), sends it through `LlmChatClient`, and hands the reply to
`MenuResponseParser`. It never touches `http` directly and never sees a model
key. `di.dart` hands it one of two `LlmChatClient`s (D17): on iOS and Android a
`GeminiChatClient` that calls Google directly with the key in `ApiKeyStore`; on
web a `BackendChatClient` that posts to KetoClub's own backend, which holds the
Gemini key server-side (D12). With a backend URL configured it is no longer the
first engine asked but the **device engine** behind one (D25, below).

**`HeuristicMenuClassifier`** — the fallback. A Dart port of the README's
`analyze_dish`, run per dish through `ClassificationRules.matchDish` (D14, §14;
issues #191, #192), in this order:

1. A dish **name** that is nothing but an unguarded carb-modifier trigger plus
   portion/qualifier words (`carbOnlyQualifiers{En,He}` — portion, bag, tray,
   plain, regular, large, sourdough, gluten free, מנת, מגש, שקית, רגילה, ללא
   גלוטן, מחמצת…) is red, labelled with the trigger itself: "Portion of
   fries", "פיתה רגילה". Only the starches and breads in
   `carbOnlyEligibleTriggers` can fire it — never a sauce or root vegetable
   ("Carrots" is not "built on carrots"), and never the bread-carried
   families (burger, sandwich, wrap, toast), which stay a D-V3 yellow. And
   never when the description or a non-removal option names a filling
   (`describesFilling`: a protein, a plant or dairy word): "לאפה" described
   as "שווארמה, חומוס, סלט" is the dish D-V3 means, not the carb itself.
2. Otherwise, `NON_KETO_BASES` is matched against
   `TextNormaliser.dishCoreText` — the dish's name and description only,
   never its options — so an option group named after a red base (an "ארוחת
   נאגטס" meal upgrade on a burger) can never redden the dish on its own.
3. Otherwise, a **choice of dough** is red (`doughChoiceBase`, amending D14):
   an option group whose *name* holds an unguarded dough word
   (`doughBases{En,He}`: `dough`, `בצק`) — "בחרו סוג בצק - MIX", "בצק -
   אישית" — does not offer dough beside something else, it asks which dough
   the dish is made of. This is how a pizzeria's Wolt menu says "pizza" when
   a dish is named by its topping mix and described by its toppings; one real
   Domino's menu had fourteen such dishes green. Only the group's name is
   read, so dough sticks offered as an add-on stay step 4's yellow, and a
   group that offers a rescued dough ("בצק כרובית") makes the dish a yellow
   too, never a red. Dough in the name or description is step 2's red, like
   any base: `בצק` and `dough` are in `NON_KETO_BASES`, guarded by the keto
   words and, before the word only, by `ללא`/`בלי` ("קיש ללא בצק").
4. Otherwise, `CARB_MODIFIERS` is matched against
   `TextNormaliser.dishRulesText`: the core text plus every option group's
   name and non-removal values (a "choice of side" value still counts, per
   §6.1) but with every removal value dropped — one whose first word is
   `no`/`without`/`skip`/`ללא`/`בלי` (`optionRemovalWordsEn/He`) — giving a
   yellow with the mapped template sentence. Otherwise the dish is green.

None of this changes `TextNormaliser.dishSearchText` or `menuFingerprint`
(§6.4), which still hash the dish's full text including every option value
regardless of removal wording, so no cached analysis is invalidated by D14.

It runs on-device, offline, in milliseconds, and its result is labelled as "rules"
in the UI (`engine_chip.dart`) with its greens carrying a "not AI-verified" hint.
Hebrew triggers live next to the English ones in `constants.dart` (פירה, צ'יפס,
אורז, תפוח אדמה, פסטה, פיצה, לחמנייה, …).

*(Phase 1)* The vocabulary is no longer "deliberately small", and it needed three
relations this section did not anticipate, all in `constants.dart`:

- **`ketoQualifierGuards{En,He}`** cancel a trigger when a rescuing word sits
  beside it. Without them `cauliflower rice`, `spaghetti squash`, `zucchini
  noodles`, `kale chips` and `לחם ענן` all turned red and were hidden — the very
  dishes the app exists to surface, and the ones §7's `is_verified_keto_friendly`
  names. The Hebrew guards look both ways, because a Hebrew adjective follows its
  noun: `פיצה כרובית` is "cauliflower pizza".
- **`triggerSuppresses`** lets the more specific phrase win, so `sweet potato` does
  not also emit the generic potato sentence.
- **`nonKetoBaseLabels{En,He}`** render `{base}` in the red `why`. Required, not
  decoration: the matched substring is the *normalised* form, so without them the
  text read aloud to a waiter would be `ציפס`, `תפוא`, `ראמנ`.

Four scope decisions, recorded as D-V1 to D-V4 in the constants' doc comments:
guards exist (above); **breading is red** (`fish and chips` previously returned
yellow with "replace the chips" and left the batter, an instruction that cannot make
the dish keto); **bread that merely carries a dish is yellow and removable**, which
makes README's own "serve the burger without the bun" template reachable for the
first time; and the Israeli trap list is adopted in full, so שווארמה בפיתה no longer
classifies green.

**Dart's `\b` is ASCII-only.** `RegExp(r'\bפסטה\b')` matches nothing at all, so a
literal port of README's `rf"\b{base}\b"` leaves the entire Hebrew vocabulary dead
while every English test passes. Hebrew triggers compile to a lookaround that is
permissive on the left — ב/ה/ו/כ/ל/מ/ש are grammatical particles, so `הפסטה` must
match — and strict on the right, because a suffix is a different word and folded
`לחמ` must not match inside `לחמנייה`. Latin triggers keep a plain word boundary and
must never be loosened: `toasted almonds` and `Sacramento tomato salad` would turn
red. `text_normaliser.dart` also folds diacritics, without which README's own worked
example, "butter-infused potato purée", failed its own `puree` trigger.

*(Issue #56)* The three "Your keto rules" toggles in Settings each add one more
rule here, active only while on — seed-oil, dairy and plant vocabularies that make
a green dish yellow with their own bilingual sentence and never touch a red one.
The table in §9.1 lists each toggle's prompt fragment, rule and hint copy side by
side.

*(Issue #216)* Drinks vocabulary added to both language sets. Sugary drinks are
red (`nonKetoBases{En,He}`): cola, coke, pepsi, sprite, fanta, juice, lemonade,
beer, lager, stout, ale, smoothie, liqueur, sweet wine, moscato, port wine, and
their Hebrew counterparts (קולה, קוקה קולה, ספרייט, פאנטה, פריגת, מיץ, לימונדה,
בירה, בירה שחורה, שיכר, ליקר, סמוטי, יין מתוק). Coffee drinks and tonic are yellow
(`carbModifiers{En,He}`): latte, iced latte, cappuccino, iced coffee, frappe, tonic,
tonic water, syrup, and Hebrew twins (הפוך, הפוך קר, לאטה, קפוצ'ינו, קפה קר, סירופ,
טוניק). Zero/diet/sugar-free labels rescue a red base via `ketoQualifierGuards{En,He}`:
"Coca-Cola Zero" and "קוקה קולה זירו" are green, not red. `הפוך` ("hafuch",
the Israeli upside-down latte) is compiled without a permissive prefix — its
prefixed forms mean "to flip/reverse" in Hebrew, and `_noPrefixHebrewTriggers`
already excluded `חלה` and `שמרים` for the same idiom-collision reason. The
`מיץ` bare trigger is intentionally included; if it produces a false positive
on a fixture dish, drop it and keep only the compound forms `מיץ תפוזים` /
`מיץ ענבים`. An offline bilingual reference screen (`/drinks`,
`DrinksGuideScreen`) is reachable from a card under the Explore search field
(shown in the empty state and above results, hidden while loading; #257). Its content lives in `drinks_guide_data.dart` as Dart literals
(the §6.3 exception), never in ARB.

**`RoutingMenuClassifier`** — decides, per call, in this order (revised by D12,
D17 and D32; the router itself checks only consent and connectivity). *Since
D32 rule 3's engine is `BackendMenuClassifier` on every platform — Keton or the
server's own rules answer — and rule 4's list has no key reasons:
`apiKeyMissing` and `apiKeyRejected` are deleted. With no backend URL rule 3
answers `notConfigured` without I/O, so the menu is the rule engine's, stamped
`notConfigured`.*

1. Estimation consent not given → heuristic, with
   `engine = rules(reason: consentWithheld)`. This is client-only — fixable by
   the user in Settings without needing the server — and its copy must not
   mention the backend.
2. `Connectivity.isOnline()` answers false → heuristic, with
   `engine = rules(reason: offline)`, and the backend is never called. This is
   the same pre-check D10 (reinstated) describes; D11 extends it unchanged to
   the backend call: the pre-check exists solely to avoid spending a request —
   and the per-install rate-limit quota (§6.4 backend notes) — on a call that
   cannot succeed. `isOnline()` is a hint, not a verdict (documented on the
   interface itself), so this rule only ever produces a false *negative*: it can
   skip a call that would have worked, but never claims a call will fail when it
   would not have. A false positive (`isOnline()` says true, the call fails
   anyway) is simply rule 4 below, which stamps the exact same `offline` reason
   — the UI's copy cannot tell the two paths apart. Per D11 "the call is the
   probe": nothing pre-checks whether the *backend itself* is reachable: a
   `ClientException` posting to `/v1/chat` is simply `backendUnreachable`,
   handled by rule 4 like any other LLM-path failure.
3. Otherwise → the LLM path. With no backend URL: `GeminiChatClient` on a phone
   or `BackendChatClient` on web (D17). With one (D25): a `FallbackMenuClassifier`
   asking a `BackendMenuClassifier` (`POST /v1/classify`) first and that same
   device engine second — see the D25 paragraph below.
4. If the call fails with `offline`, `timeout`, `rateLimited`, `badResponse`,
   `backendUnreachable` or `notConfigured` (web: no backend URL compiled in, or
   the server has no Gemini key), or — on a phone — `apiKeyMissing` (no key
   saved; nothing was sent) or `apiKeyRejected` (Google refused the saved key),
   fall back to the heuristic and
   surface that reason in the result, so the UI can say "showing rule-based
   results; AI analysis failed because …". A `badResponse` is shown with its
   reason named, never silently — which is what §6.2 and §10's table together
   require. Every reason but `noDishesFound` and `unsupportedLanguage` (D40)
   degrades to rules this way; there
   is no `unauthorised` reason any more (D12 removes it along with the key it
   described) — a web build with no `KETOCLUB_BACKEND_URL` define answers
   `notConfigured` and falls back the same way. A phone with no key saved
   answers `apiKeyMissing` the same way, which is how a fresh install reads
   until the user pastes a key (D17).
5. `noDishesFound` is returned as a failure rather than swapped for rules — §10
   gives that row "try rules" as a way out the user takes, not as an automatic
   degradation.

`RoutingMenuClassifier` receives both engines and `Connectivity` through its
constructor — no `KeyStore` any more, since D12 removed it entirely; `di.dart` is
where the concrete engines and the connectivity check are built and handed to it
(constraint 4, §18.1). Consent arrives per call in `ClassificationOptions`, not
as a dependency.

**The backend as the first LLM engine (D25).** *(D32: the chain this paragraph
describes is gone. The slot holds `BackendMenuClassifier` alone; a failure in
step 2's list now falls to the router's rule engine, stamped with its reason,
instead of to a device model.)* `RoutingMenuClassifier` is
unchanged: its "LLM engine" slot is now, with a backend URL,
`FallbackMenuClassifier(primary: BackendMenuClassifier, fallback:
LlmMenuClassifier)` (`fallback_classifiers.dart`; built by `llmClassifierFor` in
`di.dart`). Consent and connectivity are still checked by the router *before*
anything leaves the device, so withheld consent sends nothing to the backend
either. The chain, in order:

1. `BackendMenuClassifier` posts `{menu, options}` to `/v1/classify`. The server
   runs the ported prompt, Gemini and the ported parser — or, when Gemini
   fails, the ported heuristic — and answers a `MenuAnalysed` whose engine is
   `llm` or `rules(reason)`. *(D31: a server set to `CLASSIFIER_ENGINE=keton`
   runs Keton instead of Gemini and answers `model` (Keton) or
   `rules(reason)`; see the next paragraph.)* A **rules answer from the server stands**: the
   device does not retry the model, because the server has already told the
   user why (`rules(timeout)` and so on). The client rejects a reply that names
   a dish the menu does not hold.
2. Only when the backend **could not answer at all** does the device engine
   run: `notConfigured` (no backend URL), `backendUnreachable`,
   `timeout`, or `rateLimited` (the 10/minute, 60/day analysis bucket is empty).
   `offline`, `badResponse`, `noDishesFound` and the key reasons are about the
   menu or the connection itself and are returned as they are. The switch is
   exhaustive with no `default`, so a new reason must be placed deliberately.
3. If the device engine fails too, the **primary's** failure is reported, unless
   it was only `notConfigured`, in which case the fallback's is — the one that
   actually tried. Hence `apiKeyMissing` still reaches a phone with no backend
   and no key, and `backendUnreachable` a phone with a dead backend and no key.

*(D32: the menu-question feature — `MenuQuestionAnswerer`,
`LlmMenuQuestionAnswerer`, the "Ask about this menu" action and sheet — is
deleted. The paragraph below is history.)* The question answerer
(`MenuQuestionAnswerer`, implemented by
`LlmMenuQuestionAnswerer` in `services/classifier/`; the "Ask about this menu"
sheet) gets the same shape one level down: on a phone
with a backend, `FallbackChatClient(BackendChatClient, GeminiChatClient)` over
`/v1/chat`, with the same four fall-through reasons; on web it is the
`BackendChatClient` alone. *(This paragraph used to cite a "§9.5" that does not
exist; the answerer has no section of its own.)*

**Keton on the server (D31; #527, #536).** *(D32 changes three things below:
`off` answers every text menu with the rule engine stamped `notConfigured` and
calls no Gemini; an empty Keton bucket on `/v1/classify` and `/v1/text-menu`
answers 200 with the rules stamped `rateLimited`, not 429; and scans and
website PDFs no longer reach Gemini — `/v1/scan` answers 503 `notConfigured`
until a token-free reader lands, #505, #506/#507. Menu questions no longer
exist.)* *(D33: the reader landed. `/v1/scan` and a website's PDF are read on
the server and go through this same order under their own source, `scan` or
`website`: cache, Keton, rules.)* The server's engine for a text menu
is chosen by one setting, `CLASSIFIER_ENGINE` (`off` or `keton`; any other
value fails at startup), and one function decides the path for each menu,
`engine_plan` in `backend/app/services/classify.py`:

- `off` (the default) is the **kill switch**: the analysis cache, Gemini, then
  the rule engine, exactly the D25 order above. No bundle is loaded at
  startup even when `MODEL_BUNDLE_PATH` is set, and `onnxruntime` is never
  imported. A change takes effect on restart.
- `keton`, a bundle loaded, and the menu's source listed in `KETON_SOURCES`
  (comma-separated source names; default `wolt,tenbis,scan,website`, every
  source with a converter, since the owner's decision on #504 of 2026-12-03;
  `wolt` before it; an unknown name fails at
  startup): the analysis cache, **Keton**, then the rule engine
  (`backend/app/services/keton_classify.py`). No step on this path calls
  Gemini, falls back to Gemini or reads the Gemini key. Keton has no quota per
  caller since D74. An inference error, a
  menu with no valid dish, or an analysis that does not validate is the rules
  stamped `badResponse`. At most `MODEL_MAX_CONCURRENT_INFERENCES` (default 1)
  inferences run at once; a request that cannot start one within
  `KETON_DEADLINE_SECONDS` (45) is the rules stamped `timeout`, not cached.
  Keton reads a menu's first `KETON_MAX_DISHES` (110 since D59; 100 before) dishes and the rule
  engine the rest, and since D38 a background second pass judges the rest
  with Keton afterwards (the answer names the job); the options are not in a Keton result's cache key, so a
  change of options alone reuses it (#552, `docs/KETON_BUDGET.md`).
- `keton` with no bundle loaded (unset, or it failed to load), or with the
  source not listed: the rule engine stamped `notConfigured`, with no cache
  read, no bucket and no Gemini call. A Keton server never falls back to a
  paid Gemini call.

What does not change: the **device chain** (`RoutingMenuClassifier`,
`FallbackMenuClassifier`, `LlmMenuClassifier`, `HeuristicMenuClassifier`) is
the same on every build, and the client sends no engine choice; a Keton result
is a server answer, so the device does not retry it. **`/v1/scan` and a
website's linked PDF never use Keton**: they stay on Gemini's vision path,
whatever `KETON_SOURCES` says. Menu questions still go to Gemini over
`/v1/chat`, but the app does not offer one for a Keton result (§6.6, #531).

How Keton reaches a verdict (`backend/app/model/decision.py`, #517, and
`compose.py`, #524): the encoder scores five heads per dish (a colour, a rule
code, an item type, 12 facts and 5 flags), and fixed decision code ported line
for line from `ml/tags/derive.py` and `decide.py` turns the scores into one
decision. **The green rule (the green guard):** a dish the colour head calls
green stays green only when its calibrated green probability is at least the
model card's automatic `green_threshold` (0.82 for Keton 0.4, fitted on dev),
the rule head's code starts with `G`, **and** the soft tree makes green its
most probable colour (the agreement rule). Otherwise it is **unsure**: a plain
`modifiable` dish whose `why` is the unsure sentence and whose modification is
the generic kitchen question (`ketonFallbackQuestion*`), with `unsure: true`
on the wire and no other mark in the app. A head colour that is not green is
never changed. A green with a kitchen-check flag is also yellow (the parser's
rule 5a, restated for Keton). An item Keton calls not a dish gets no
`AnalysedDish`; it is named in `unclassified` only when D21's kind calls it
food. Keton gives **no carb estimate** (since D34 no engine does: the field
and the carb budget are deleted). Keton answers every language; no menu is
routed by language.

**The dietary toggles are not applied to a Keton result** (#526). Seed-oil
free, dairy-free, carnivore only and the net-carb limit are recorded in the
analysis's options snapshot, so the cache key and the client's reuse check
keep working, but they change no Keton verdict, `why`, script or
`unclassified` name, and nothing on the menu screen mentions them.

**`ScannedMenuClassifier`** — the scan path's sibling interface (D15; issue
#89), in `scanned_menu_classifier.dart`:

```dart
abstract interface class ScannedMenuClassifier {
  /// Never throws. One call per scan: all pages in one request (D6).
  Future<ScannedMenuResult> classify(
    ScannedMenu scan, {
    required ClassificationOptions options,
  });
}
// ScannedMenuResult = ScannedMenuRead(menu, analysis) | ScannedMenuFailed(reason)
```

It is not a `MenuClassifier` because a photograph has no `Menu` until it is
read, and putting page bytes on `Menu` or `VenueRef` would push them into the
Hive JSON cache. A `ScannedMenu` (`lib/models/scanned_menu.dart`, pages of
`{mimeType, bytes}`) has no `toJson` and lives only in memory; the `Menu` a
`ScannedMenuRead` returns is `MenuSource.scan`-sourced and carries no byte of
it, so it is stored and cached like a pasted menu. The Scan tab's pages come
from a `PagePicker` (`services/platform/page_picker.dart`, #82), whose
sealed `PagePickResult` keeps a cancel (`PagesPicked.none`) apart from a refused
camera or library permission or a plugin error (`PagePickFailed`, #284). The bounds
`maxScanPages` (6) and `maxScanPageBytes` (3 MiB) in `constants.dart` match
the backend's `SCAN_MAX_PAGES` and `SCAN_MAX_PAGE_BYTES` (once
`VISION_MAX_IMAGES` and `VISION_MAX_IMAGE_BYTES`); a PDF over the page cap
is shrunk on the device before it is added, never refused for its size (D35).

**Since D32 (#557) the device has no vision engine.** `VisionMenuClassifier`
and `FallbackScannedMenuClassifier` are deleted. `scannedClassifierFor` in
`di.dart` builds, with a backend URL,
`RoutingScannedMenuClassifier(vision: BackendScannedMenuClassifier, connectivity)`
— consent, connectivity, then `POST /v1/scan`, with no device fallback — and,
with none, `UnavailableScannedMenuClassifier`, which answers `notConfigured`
and sends nothing. Until a token-free reader lands (#505, #506/#507) the
server answers `/v1/scan` with 503 `notConfigured`. The Scan tab says so
plainly: with no backend its "Photos & PDF" mode shows one notice, "Reading
photographs and PDFs is not available yet…", in place of the pickers; with a
backend, a `notConfigured` answer shows the same sentence, with no Retry.
Paste, QR codes and website links keep working. The paragraphs below on
`VisionMenuClassifier` and the D25 chain are history.

**Since D33 (#506, #507) the server reads the pages.** The app's chain is
unchanged; what changed is the answer. `/v1/scan` reads each page with no
tokens (a PDF's text layer, else Tesseract), turns the words into a menu
whose dishes keep their page (D22), and classifies it as it classifies a
paste: the analysis cache, Keton, then the server's rule engine. So a 200
now carries Keton's or the rules' verdicts, and the menu screen says the
dishes were "Read from your pages", not read by AI. A 503 `notConfigured`
still means "not available yet": it is what a server with no Tesseract
answers a photograph. The device still has no reader and no fallback.

Two implementations (#89), wired in `di.dart` as
`RoutingScannedMenuClassifier(vision: VisionMenuClassifier(client, clock),
connectivity)`, over the **same** `LlmChatClient` instance the text
`LlmMenuClassifier` holds. *(D25: with a backend URL the vision slot is
`FallbackScannedMenuClassifier(BackendScannedMenuClassifier, VisionMenuClassifier)`
— `POST /v1/scan {pages: [{mimeType, data}], options}` first, the device's own
vision call under the same four fall-through reasons second. The router in front
still applies consent and connectivity before any page leaves the device. The
server's `/v1/scan` has **no rules fallback** either: a Gemini failure is
its chat status and reason, an empty analysis bucket is 429, and every scan
spends the bucket because images are never cached.)*

**`VisionMenuClassifier`** *(deleted by D32)* sends one request per scan (D6), all pages in it as
`images` in reading order. The system prompt is
`MenuAnalysisPrompt.visionSystemPrompt`: a vision preamble ("the user message
holds N pages of one menu; transcribe every dish name exactly as printed, in
the menu's language, ids `v1..vN` in reading order, then classify each"),
then the text path's `systemPrompt` byte for byte. The user prompt is one
short line; the response schema and `schemaName` are the text path's,
unchanged, so the backend's schema conversion is untouched. The reply goes to
`MenuResponseParser.parseScanned` (§9.4), which returns the transcribed `Menu`
and its `MenuAnalysed` together: `VenueRef(scan, <8 hex digits of
TextNormaliser.menuFingerprint of the transcription>)` — the paste scheme
(D18), so reading the same pages twice is one entry (D23, #308; the clock
stamps only `fetchedAt` and `analysedAt`) — one category `scanned` (named
"Scanned menu" / "תפריט סרוק" in the menu's own language, §12), every dish `price: 0` with no
description or options, and no `venueName`. The analysis is stamped
`LlmEngine(model)` with the model the provider reported and records the
options snapshot, exactly as the text path does. Chat failures map one to one
through the same `menuFailureReasonFor` the text classifier uses. An empty
scan sends nothing and is `noDishesFound`. A two-request design (transcribe,
then the text path) was rejected: checking provenance against a transcript
the model wrote checks the model against itself, and spends two of the day's
calls.

**`RoutingScannedMenuClassifier`** applies the text router's first two rules
and nothing else: consent withheld → `consentWithheld` with the chat client
never called (no page leaves the device); `Connectivity.isOnline()` false →
`offline`; otherwise the vision result as it is. **There is no rules
fallback for a photograph** — the heuristic needs dish text the pages do not
have — so every failure reaches the Scan tab as a `ScannedMenuFailed`, whose
copy `failure_copy.dart` already carries.

**Hand-off and "View pages".** The Scan controller (#82) calls the router,
then `repository.store(menu)` and `saveAnalysis(ref, analysis)`, puts the
pages in `ScannedPagesRegistry` (`state/`, on `AppDependencies.scannedPages`)
and opens `/venue/scan/{id}`. `MenuController.open` reuses that analysis
through the existing fingerprint-and-options check and never re-classifies a
scan; if consent is later withdrawn the stored analysis is still shown, since
showing it sends nothing (#641), and only a scan with no stored analysis goes
to the text router, which runs the heuristic over the transcription.
The registry holds the last few scans' pages in memory only — never Hive,
never JSON, never a log — so while it has a scan's pages the menu header
offers "View pages" (a bottom sheet of thumbnails; a PDF shows as a labelled
tile; since #622 with no "Read from your pages" line of its own, which
repeated the source line above it), letting the user check the
transcription against the photograph. After a restart the pages are gone and
the menu reads as a pasted one.

Dish-level output is the same shape from every engine, the rules and, since
D31, Keton (since D32 no engine produces an LLM result, and since D34 a cached
one reads as no analysis and is classified again):

```dart
enum DishVerdict { orderAsIs, modifiable, nonKeto }

class AnalysedDish {
  final String dishId;         // links back to Menu.dish
  final String name;           // exactly as printed on the menu
  final DishVerdict verdict;
  final String why;            // never empty; in the menu's language
  final Map<String, String>? whyByLanguage; // the same reason per UI language,
                               // {"en": …, "he": …}; written only when set (D41)
  final String? modification;  // non-null iff verdict == modifiable
  final List<HiddenCarb> hiddenCarbs; // {source, certainty, waiterQuestion}; may be empty (#213)
  // Keton only (#514), null for every other engine, written only when set:
  final String? ruleCode;      // the rule head's code, e.g. "Y1"; never empty
  final List<String>? facts;   // the facts Keton read in the dish
  final List<String>? flags;   // the flags Keton raised
  final double? confidence;    // 0..1
  final bool? unsure;          // a green the green guard demoted; no mark in the app
}
```

*(D31, #514)* The five Keton fields are optional and written by `toJson` only
when set, after `hiddenCarbs`, so every analysis written before them reads and
writes back byte for byte; that is why no `schemaVersion` bump was made (D22's
cost). `tryFrom` reads each tolerantly: a malformed value is null and the dish
is kept. *(This block listed six fields until D31; `hiddenCarbs` had been on
the class since #213. D34 deleted `netCarbsEstimate`, which only an LLM
result set; a cached dish that still carries the key reads, the key ignored.)*

*(D41, #601)* `whyByLanguage` follows the same rule: written right after
`why` only when set, read tolerantly, no `schemaVersion` bump. Both engines
set it on every dish, and the dish card shows `whyIn(<the app's language>)`,
which falls back to `why` for a dish written before it existed.

### 6.3 Waiter script generation

The waiter script *is* `AnalysedDish.modification`. There is no separate generator
step:

- The LLM engine writes it per dish, in the menu's language, following the prompt's
  style rules (§9.1): polite, one or two sentences, names the exact component to
  remove and the exact substitute to ask for.
- The heuristic engine composes it from `CARB_MODIFIERS` templates in
  `constants.dart`, deduplicated, **in the menu's language** — detected per §12 from
  the dish's own text, not from the UI locale — one template per line: a newline
  is the script's instruction separator, which `WaiterScriptWidget` numbers, and
  the templates carry no terminal punctuation to separate them any other way
  (the visual audit, `docs/VISUAL_AUDIT.md`, found them joined by a space into one
  run-on line). *(Phase 1: this sentence used to say
  "in the UI language", which contradicted §12. §12 wins: the script is read aloud
  to a waiter in that restaurant, and the LLM engine already writes in the menu's
  language, so both engines now agree. The consequence is that the template
  sentences and the green/yellow/red `why` text live bilingually in
  `constants.dart` rather than in ARB — a deliberate, documented exception to
  §18.6's "no user-facing literal in Dart", because they are selected by menu
  language while `AppLocalizations` only ever yields the UI locale.)*
- *(D31)* **Keton writes no text.** On a Keton server the `why`, the script and
  the hidden carbs' texts are composed on the server (`backend/app/model/
  templates.py`, `compose.py`), in the menu's language (the rule engine's own
  `is_hebrew_dish` test), from three sources:
  - **The templates** (#523): one waiter line per fact that has one
    (`ketonWaiterLines{En,He}`), one waiter question per kitchen-check flag
    (`ketonHiddenCarbQuestions{En,He}`, each a `HiddenCarb` with `certainty:
    suspected`), and a fallback kitchen question (`ketonFallbackQuestion{En,He}`)
    for a yellow with neither. These three were approved by the owner on
    2026-12-01. The `why` sentence per rule code and the unsure sentence
    (`ketonWhy{En,He}`) and the hidden carbs' `source` names were drafts,
    approved by the owner on 2026-12-08.
  - **The named keto option** (#525, `keto_choice.py`): for a mandatory carb
    choice (`required: true`, so Wolt only), a line naming the keto values
    ("Choose: X, Y", `ketonChooseOptions{En,He}`, approved 2026-12-08) replaces the generic
    choice line when that is safe; anything uncertain keeps the generic line.
  - **The word bank** (#548, `word_bank.py` and `word_bank.json`): up to two
    words found in the dish's own text that agree with Keton's colour, rule
    code, facts and flags are named in the `why` ("Comes with mashed potato");
    the sentences that name them were approved on 2026-12-08. A green or unsure dish never
    gets a word, and a `why` that would pass 300 UTF-16 units keeps the bare
    template. The bank must hold every key of the rule vocabulary's carb,
    base and dough lists (`tools/word_bank_seed.py`, pinned by a test).

  The copy is written once, in `lib/utils/constants.dart` (the §12 exception
  again: chosen by menu language), and exported to the server in
  `vocabulary.json`'s `keton` section; the Dart app never renders it from
  there. A modifiable Keton dish always has a modification: its script lines
  joined by newlines, else its first waiter question, else the fallback
  question.
- *(D41, #601)* **The `why` is the exception to the menu's language.** It is
  read by the user, not the waiter, so both engines also write it in every
  interface language (`whyByLanguage`, keyed by `reasonLanguages`) and the
  dish card shows the app's. The script and the hidden carbs' texts stay in
  the menu's language.

The Waiter Card (`waiter_card_sheet.dart`) renders the script full-screen in large
high-contrast type with a copy button, so the phone can be shown to the server.
*(Phase 1)* It also raises the device's screen brightness to full while open,
through `services/platform/screen_brightness.dart`, and restores it on close —
a hint the sheet acts on, never a guarantee: `ScreenBrightness.raise`/`restore`
never throw, so a platform that cannot change brightness (web among them) or a
plugin call that fails simply leaves brightness unchanged rather than breaking
the card. This is evidenced in tests only by a mocked method channel and a fake;
no physical device has exercised it (`HANDOFF.md`).

### 6.4 Local storage

| Store | Package | Holds | Lifetime |
|---|---|---|---|
| `InstallIdStore` | `shared_preferences` | a random 32-hex-character anonymous install id (D12), generated on first use, never in a constructor | until the app's storage is cleared |
| `MenuCache` | `hive` | `venueRef → {menu, analysis, fetchedAt, engine}`; the analysis also records the options it was made under (net-carb limit, dietary constraints; issue #57) | 24 h for the menu; analysis kept as long as the menu it was computed from, and reused by `MenuController` only for an unchanged menu, an AI or Keton result (`countsAsAnalysis`, D31), consent still given and matching options |
| `SettingsStore` | `shared_preferences` | UI language, filter defaults, consent flag, last venue, appearance, net-carb limit (2–25 g, default 6), dietary toggles (seed-oil free, dairy-free, carnivore only; all off by default, a missing key reads as off) | until cleared |
| `VisitHistoryStore` | `hive` (`menu_history` box) | one `VisitEntry` per `VenueRef` opened on this device (D23): the name and city it was shown under, first and last opened, open count (one per 30-minute visit, #591), and the dish count, score and green/yellow/red counts it last had | until the row is removed or Settings clears saved menus |
| `MyPlacesStore` | `hive` (`my_places` box) | one `PlaceMemory` per `VenueRef` (D45, #655): whether the person liked the restaurant (and the name and city it had then), each dish they marked as having worked or not, with an optional note and the line they said to the waiter, keyed by its category and name normalised, and one usual order | until the person unmarks it or Settings clears saved menus; never leaves the device |
| `MapTileCache` | `hive` (`map_tiles` box) | each map cell's last body, `ETag` and when the server last answered for it (D48): restaurant pins and counts every caller gets alike, nothing about the person | an entry not confirmed for 7 days is dropped; at most 400 entries, the oldest confirmed removed first |

The install id is unlinkable to a person (D8 stays true in spirit) and is sent
only as `X-KetoClub-Install-Id` to Komeet's own backend, with a dish confirmation
alone, so that one install counts once (D54, D74) — never to a restaurant
platform, never to Google. There is no device-side secret store any more: D12
removed the one thing (`KeyStore`) that needed one.

**Server-side, not on the device.** The backend keeps two short-lived caches of
its own, described here because they replace what `KeyStore`'s removal might
otherwise seem to leave uncovered: a per-slug Wolt-proxy body cache
(`MENU_CACHE_TTL_SECONDS`, default 1 h) and a shared chat-completion cache keyed
by a hash of the request (`CHAT_CACHE_TTL_SECONDS`, default 24 h, equal to
`menuCacheTtl`) so one venue's analysis serves every user of it. Neither stores
an install id alongside its content (§11, `backend_plan.md` §3.5). *(D25 adds a
third, below.)*

**Server-side, the analysis cache (D25).** `analysis_cache` holds one complete
**language-model** analysis per `sha256(menu digest | GEMINI_MODEL |
schemaVersion | netCarbLimitGrams | dietaryConstraints)`, for
`ANALYSIS_CACHE_TTL_SECONDS` (default 7 days, against the chat cache's 24 h:
a menu's dish text rarely changes, and a changed one is a different
digest). Only an `llm` analysis is ever written — a rules fallback never
is, so a Gemini outage cannot pin rules verdicts for a week — and a scan, whose
input is images, never touches it. The menu digest is a sha256 of everything
the classifier reads (category names; dish ids, names, descriptions and
options), not the 32-bit fingerprint a scan is addressed by (#464): FNV-1a can
be run backwards, so a crafted menu could otherwise take a real venue's key and
plant its verdicts there. A hit is still re-checked before it is served: the same
engine, schema version and options, and every verdict naming a dish id and name
the menu holds. Two venues with the same dishes under different ids (a chain on
two platforms) therefore miss rather than get verdicts for ids they lack. A
hit spends no Gemini call and no analysis bucket. It is keyed by neither the
install id nor the prompt text (see D25's costs).

*(D31)* **A Keton analysis is cached too, under its own key.** The key is the
same `sha256(menu digest | model | schemaVersion | netCarbLimitGrams |
dietaryConstraints)`, with `keton-<bundle version>+<copy fingerprint>`
(`cache_model` in `keton_classify.py`) where an LLM key has `GEMINI_MODEL`. So
a Keton row is never read for a Gemini request nor a Gemini row for a Keton
one, and a new bundle version misses every row the old one wrote. The copy
fingerprint (#551) hashes `vocabulary.json` and `word_bank.json`, where every
word of a Keton analysis comes from, so a wording change misses them too. A row is
served only when its engine is exactly the loaded bundle's stamp. The engine
kinds written are `llm` and `model` (Keton), the two for which
`counts_as_analysis` is true; a `rules` result is never written, whatever the
engine setting. The options are part of the key even though Keton applies
none of them (§6.2), so a user with a toggle on gets a separate, identical
Keton row.

**Server-side, and not a cache (D24).** The `stored_menus` table keeps one row
per `(source, platform_id)` that a consenting device opened: the menu, its
language-model analysis without `options`, the venue name and city, and
first/last-seen times with an upload count. It has no expiry and no install-id
column, and `POST /v1/menus` reads no install id (D74). *(D31: "language-model analysis"
now reads "an analysis that counts": an `llm` or a Keton (`model`) analysis is
stored, by the server's own write on `/v1/venue-menus` and `/v1/website-menu`
and by the device's upload alike (`counts_as_analysis` /
`AnalysisEngine.countsAsAnalysis`); a rules result still never replaces a
stored analysis.)*

**Server-side, and not a cache: Keton's prediction log (D31, #535; D47).**
Since D47 it lives in the store (`STORE_BACKEND`): Firestore's
`predictions` collection in the cloud, the SQL `predictions` table locally;
the MongoDB store it began in is gone. It is **off unless
`PREDICTION_LOG_ENABLED` is true** and `CLASSIFIER_ENGINE` is `keton`. On,
each fresh Keton answer (an analysis-cache miss) is written in the
background as **one document per analysis**: the bundle version, the menu's
source name, `created_at`, `expires_at` (90 days on,
`PREDICTION_LOG_RETENTION_DAYS`; Firestore's TTL policy deletes it, the SQL
purge does locally) and `dishes`, one entry per dish Keton decided (a
not-a-dish item included): a key (a sha256 of the bundle version, input and
source), the Keton dish input (§6.1), Keton's output (each head's raw logits
and the decision: rule code, item type, facts, flags, confidence), the
verdict after the green guard and whether it was unsure. A menu of more
than 200 dishes is several documents. It holds **no install id, IP
address, header, request or venue reference**, and nothing that identifies
a user. Not logged: a cache hit, any rules answer, a dish whose input did
not validate, an answer past the store's write cap (D74), and a source listed in `PREDICTION_LOG_SKIP_SOURCES` (empty by
default, so a pasted menu, `scan`, is logged). A write never delays or fails
a request: it is a background task bounded by
`PREDICTION_LOG_TIMEOUT_SECONDS`, and is dropped on any error with one log
line that carries no dish text. **Amended 2026-12-22 (#772):** the answer
waits for that write, `PREDICTION_LOG_WAIT_SECONDS` (1) at most, because
Cloud Run stops an instance's CPU once the answer is out and the write was
lost. `backend/tools/prediction_stats.py` reads
it, read-only, for accuracy statistics against our own labels. No real
Firestore has received a prediction yet.

Cache rules:

- A cached **menu** is fresh for 24 hours. After that it is refetched; the old
  analysis is discarded only if the refetched menu differs (compare a hash of the
  normalised dish text).
- A cached **analysis** produced by the **heuristic** engine is replaced the next time
  the LLM engine is available, without asking, because it was always the weaker
  answer.
- The cache never stores the raw platform JSON, only the normalised `Menu`.
- The user can clear the cache from Settings; since D23 (#314) the same Clear
  empties the visit history too, so the Recent tab is empty afterwards.
- **The Recent tab lists the visit history, not the cache** (D23, #313). A
  visit is recorded only by `MenuController.open`, never by Discovery's quick
  score, which writes cache entries for venues nobody opened. Each history entry
  is joined to its cached copy by `VenueRef` into a `RecentEntry` whose numbers
  prefer the cached copy and fall back to the visit's snapshot, and whose
  availability is one of four states: kept (pinned), the expiry countdown
  ("Expired, refreshes when opened" once past), "Not on this device, opens
  online" (no cached copy), or, for a scan with no cached copy, "No longer on
  this device" — inert, since no platform can serve a scan again, but still
  removable. Removing a row removes both the history entry and the cached copy.
- A cached menu can be **pinned** (the Recent tab's "Keep" toggle, issue #253;
  `MenuCache.pin`): a pinned entry is served from the cache without a refetch
  however old it is, until the user asks for a refresh (`forceRefresh` still
  refetches, and the pin survives it). The pin is a set of cache keys in a
  second Hive box (`menu_cache_pins`), so the entries' stored shape is untouched
  and no migration is needed; it flags a menu, never a user record (D8). Removing
  an entry unpins it, and Settings' "Clear" clears pinned entries too. The
  Recent tab shows each unpinned row's remaining time (`fetchedAt` plus
  `menuCacheTtl`, bucketed like the age label) and "Expired, refreshes when
  opened" once the window has passed.
- `MenuCache.size()` reports how many menus are cached — a count of entries, one
  per distinct `VenueRef`, never a byte figure. Hive's `Box` exposes how many keys
  it holds, not the on-disk size of the box file, and on web the box lives in
  IndexedDB with no file to size at all, so a byte count would be fabricated on at
  least one platform this app ships on. Issue #61's Settings "Saved menus" section
  ("count, size, clear") reads this as the count: how many menus there are to
  clear, not their storage footprint.

*(Phase 1)* Two things this list left open, both now decided and tested. The
freshness boundary is **exclusive**: a menu exactly 24 hours old refetches, because
"fresh for 24 hours" means younger than 24 hours. And `forceRefresh` skips only the
early return, not the cache *read*, so a forced refetch that fails still falls back
to whatever is cached and is never worse than the ordinary path.

No health data, no diary, no user profile is stored. KetoClub's storage is a
cache, one secret, and a list of the menus opened on this device (D23).

### 6.5 Location and venue search

*(D39: venue search is the phone's direct Wolt search only; the backend's
`/v1/venues/*` routes and `BackendVenueSearchService` are gone, a browser
gets `blockedByBrowser`, and no card is scored unless its menu was opened.
D61: there is no venue search at all. `VenueSearchService`, the Wolt venue
search and its mapper are deleted; Explore keeps only the paste path below,
and the map (D44) is the list of restaurants. `LocationService` serves the
map.)*

`LocationService` wraps `geolocator`: request permission, get one position, degrade
gracefully to "type an address or a venue name" on denial or on web without HTTPS.

`VenueSearchService` has two entry points, both Tier A/B in
`feature_prioratization`:

1. **Paste a URL or ID** (Tier A, ships first). Recognises Wolt venue URLs
   (`wolt.com/…/restaurant/{slug}`), bare Wolt slugs, 10bis restaurant URLs
   (`10bis.co.il/…/restaurants/…/{numeric id}/…`, the id landing wherever the
   `restaurants` path segment is followed by a purely-numeric one — mirroring the
   `Restaurants/{id}/Menu` API shape from `menu_api_research` §3.2, since
   `10bis.co.il` was unreachable to record a page from directly), and bare 10bis
   restaurant IDs, and returns a `VenueRef`. No network needed for the resolution
   itself. A resolved 10bis `VenueRef` still fails with `unsupportedSource` once it
   reaches `MenuRepository` — no 10bis adapter exists yet (§16 build-order step 8)
   — so paste recognition and platform support are independent claims.
2. **Search nearby** (Tier B). Queries Wolt's venue search with the device position
   or a typed string and lists results with a name, address, and distance. Results are
   filtered client-side; no radius endpoint is assumed. The endpoints are
   documented from third-party evidence in `phase2_discovery_research.md` §2.1 —
   `GET consumer-api.wolt.com/v1/pages/restaurants?lat=&lon=` for "near me" and
   `POST restaurant-api.wolt.com/v1/pages/search` for a typed name, both
   anonymous, origin-locked (so the web build goes through the backend, as menus
   do under D11) and not yet confirmed by a recording (§17 question 2). What a
   result card shows before its menu is opened is D13 as amended by D21: a
   score and counts from an analysis already in the device cache, or from the
   capped rules-only quick score that runs when a list arrives; no menu fetch
   on scroll.

   *(D25)* With a backend URL, the service in `AppDependencies` is a
   `FallbackVenueSearchService(BackendVenueSearchService, WoltVenueSearchService)`.
   `GET /v1/venues/nearby?lat&lon&lang` and `POST /v1/venues/search {query,
   lang, lat?, lon?}` answer `{venues: [Venue JSON]}` already mapped by the
   Python port of `WoltVenueMapper`, in Wolt's order; the device still sorts
   nearest-first. The fallback fires on `backendUnreachable`, `timeout` and
   `rateLimited` only — `offline` and `platformChanged` mean the backend
   reached Wolt and that is what Wolt did. Venue search is **not** consent-gated
   (it never sent dish text), but a phone's position now reaches KetoClub's
   server on the way to Wolt, as the web build's always did (D11): the routes
   share the discovery proxy's cache rows (a coordinate key at four decimals,
   no install id beside it) and its 20/minute bucket.

   *(D26, issue #443)* **The position need not be the device's.** "Choose a
   location" on the Discovery screen opens `LocationPickerSheet`: "Use my
   current location", or a city from `utils/known_places.dart`, a bundled
   list of Israeli cities with approximate centres. `VenueSearchController.
   choosePlace` runs the same `nearby` call at the city's centre, so nothing
   downstream — the Wolt service, the backend routes, the fallback chain —
   knows the difference. The choice is stored as `AppSettings.discoveryPlaceId`
   (an id, never coordinates) and the first `load` of the next launch restores
   it and lists its venues; a device position that is found replaces it. The
   same decision adds the distance filter: `VenueSearchController.radiusKm`
   (1, 2, 5 or 10 km, `discoveryRadiusOptionsKm`) narrows `visibleResults` by
   the haversine distance from the search position, on the device, from
   coordinates the search already returned.

   *(D28, issue #449)* **Or a street.** Once the picker's text is three
   characters or more it offers one explicit "Search streets" action, which
   asks a `PlaceSearchService` (KetoClub's backend, then Photon) and lists
   up to six matches. `VenueSearchController.chooseStreet` then runs the
   same `nearby` call at the street's coordinates. A chosen street is stored
   as `AppSettings.discoveryStreet` (label and coordinates) in place of any
   `discoveryPlaceId`, and is restored and cleared exactly as a city is.

Venues are not persisted beyond "last opened" until Phase 3 adds a community
directory.

### 6.6 UI and state management

`provider` with one `ChangeNotifier` per screen:

- `VenueSearchController` — location state, query, results, pasted-URL resolution.
- `MenuController` — loads a venue via `MenuRepository`, runs `MenuClassifier`,
  exposes `MenuAnalysis` plus the active filter (green / green+yellow / all) and
  the engine chip state. Holds the menu and the analysis separately so a failed
  analysis still shows the raw menu.
- `SettingsController` — key present/absent (never the key value), consent flag,
  language.

Screens:

| Screen | Route | Purpose |
|---|---|---|
| `VenueSearchScreen` | `/` | Locate, search, or paste; opens a venue; a card under the search field opens the drinks guide (#257) |
| `MenuScreen` | `/venue/:source/:id` | Classified menu with filters and engine chip; `/venue/scan/{id}` opens a pasted menu (D18). The route's `arguments` are a `VenueOpenHint {name, city}` (D23). For a scan, the overflow's "Rename" sets the name and city kept in the visit history (#315) |
| `WaiterCardSheet` | modal | Large-type script with copy |
| `SettingsScreen` | `/settings` | In this order (#255, `docs/UX_REVIEW.md` §2.6): Language, Appearance, Your keto rules, Net carb limit, Default filter; then "AI & privacy" — the consent text collapsed behind a "What leaves this device" disclosure with the "Allow AI analysis" checkbox always visible (the Gemini key entry D17 added is deleted by D32; the consent text has two variants, with and without a backend); then "Recent menus" (the cache count and clear, labelled after the tab, #251; the clear empties the visit history too, D23, #314); then nothing: the drinks guide moved to an Explore card (#257) |
| `ScanScreen` | `/scan` | Collects menu pages from the camera, the photo library or a PDF, or a menu's text pasted into a field (D18). Analyse hands the pages to `ScannedMenuClassifier` in one call (D15), or the parsed paste to `MenuRepository.store`, and opens `/venue/scan/{id}` (#82, #83). "Scan QR code" (not on web) reads a table's QR code through `QrScanner`; `QrPayloadRouter` sends a Wolt, 10bis, website or PDF link to that venue's `/venue/{source}/{id}` route, and answers a Tabit code ("not supported yet") or an Instagram, Linktree or non-URL code ("photograph the menu instead") with copy on the Scan tab (#182). Since D32 the "Photos & PDF" mode shows "Reading photographs and PDFs is not available yet…" in place of the pickers when the build has no backend, and the same sentence, with no Retry, when the backend answers `notConfigured` (since D33, a server with no Tesseract answering a photograph). Since D33 a 200 is the server's read and classified menu, which the menu screen labels "Read from your pages" |
| `SavedScreen` | `/saved` | The "Recent" tab: since D23 (#313) the visit history of every menu opened, pasted, scanned or read from a website on this device, most recent first, each joined to its cached copy for offline access, with remove, and rename on a long-press of a scan row (#315). Empty, it is the same on a phone and in a browser (#733, after D61): one line, then "Find a restaurant on the map" (filled, the Map tab) and "Paste or scan a menu" (outlined, the Scan tab), naming no platform. Titled "Recent menus" with a history (clock) icon, not "Saved": nothing is saved by the user (#251). The route path and class names stay `/saved` / `SavedScreen` |

**The keto score badge's tone** *(issue #241)* follows the score's band, not a fixed green, so a low score never reads as a positive claim: 7 and above is `green.ink`, 4 up to 7 is `amber.ink`, below 4 is the muted `ink3` (`scoreTone`, judged on the score as printed to one decimal), in the menu header and on the venue card alike; `contrast_test.dart` pins each tone against the page background in both themes.

**The bottom-navigation shell** *(issue #11, Phase 1)*, not in this document when
the four screens above were written: `AppShell` wraps all four tab-root routes
(Explore `/`, Scan `/scan`, Recent `/saved` and its alias `/recent`, #624,
Settings `/settings`) with a
`NavigationBar`. It is purely presentational — it takes an already-built `child`
and the `currentIndex` `app.dart`'s `generateRoute` supplies, and switches tabs
by replacing the whole stack with the new tab root
(`pushNamedAndRemoveUntil`) rather than an `IndexedStack`, so the stack never
grows — Settings pushed over a menu leaves no menu beneath the next tab (audit
G8) — and each visit to a tab rebuilds its controller from scratch. Back from a
lone tab root other than the Map (Android's Back) switches to the Map
instead of leaving the app; Back from the Map leaves it (issue #262). The
browser's Back and Forward walk the pages visited (D67). `Scan`
and `SavedScreen` are stateless placeholders with localized copy explaining what
is missing, not stubs left silently blank; `MenuScreen` (reached from a search
result, not a tab) and `WaiterCardSheet` (a modal) sit outside the shell.
At 840px and wider the shell shows a `NavigationRail` instead of the bar
(#223); both build the same tree around the tab's screen — a `Scaffold`
whose body is a `Row` ending in the screen's keyed `Expanded` — so a window
crossing 840px (an iPad rotating, a browser resized) keeps the route's
controller and the screen's state: the Scan tab's pages and pasted text,
Settings mid-edit (issue #287).

**Content is capped at 680px on a wide window** *(issue #221, Phase 8)*. Every
screen was drawn on a 390px artboard, and on a desktop browser a full-width
column turned the venue photo into a letterbox strip and stretched every button
across the monitor. `ContentWidth` (`widgets/content_width.dart`) centres a
screen's body and caps it at `contentMaxWidth` (680 logical pixels); it sits
just inside each `Scaffold` — Discovery, the menu route (its loading,
fetch-failure and empty states included), Scan, Saved, Settings and the drinks
guide — so the `Scaffold` background and app bar stay full-bleed and only the
content column is capped. At or below the cap it passes its child through
unchanged, so nothing moves on a phone. The body is pinned to the top, not
centred vertically. A screen may pass a wider cap: Discovery passes
`discoveryMaxWidth` (1080) for its venue grid.

**Discovery lays its venue cards out in a grid on a wide window** *(issue
#222, Phase 8)*. `VenueGrid` (`widgets/venue_grid.dart`) shows one card per
row below 680px of list, two from 680px (a 720px window less the 20px
gutters) and three from 1000px, and the loading skeletons follow the same
grid. In a single column the photo keeps the artboard's fixed 118px banner,
so a phone looks as before; in two or three columns it is 3:2, so a card is a
photo tile rather than a strip, and the cards in a row are stretched to one
height. *(D27, issue #446)* The list itself is `SliverVenueGrid`, the same
layout built row by row inside the page's `CustomScrollView`, so only the
cards on or near the screen exist; the eager `VenueGrid` is left for the three
loading skeletons. Every venue card is drawn on a `Card`, taking the theme's
`CardThemeData` shape and `--line` edge, with its ink well laid over the
whole card so a hover or keyboard focus on the web lights up the photo too.

**The menu splits into two panes on a wide window** *(issue #225, Phase 8)*.
At `menuTwoPaneMinWidth` (1080px of window) and above, a loaded menu with at
least one dish is laid out as two panes inside a wider cap,
`menuTwoPaneMaxWidth` (1200px), which the menu route passes to `ContentWidth`
in place of 680. The side pane, a fixed 380px (the artboard's column), holds
what decides what the list shows: the header with the keto score, the verdict
tiles, the "Showing" label and source line (with its refresh and open-on
actions), the Filters row and the category chips, which wrap rather than
scroll sideways there, since a mouse cannot drag a row. It scrolls on its own
only when an open Filters row makes it taller than the window. Beside it, past
a divider, the dish list scrolls alone: the progress row, the analysis and
cache notices, the rules banner or engine chip, the dishes and the
unclassified section. The dish list keeps the screen's one `ScrollController`
and the pull-to-refresh, so a chip jump, a tile filter, a search, a refresh
and the Waiter Card work as they do on a phone. The header never scrolls under
the app bar there, so the bar shows no venue name (issue #237 applies below
1080px only). Below 1080px, and for the loading, failed-fetch and empty-menu
states at any width, the screen is the single capped column above, unchanged.
The search text lives in `MenuController.query` rather than the field, so
the field rebuilt in the other pane, or after a long scroll out of the lazy
list, still shows the query that filters (issue #286).

**What the list shows** *(issue #286)*. An unclassified dish is listed once,
in the unclassified section, under every filter: `visibleRows` leaves out the
dishes `unclassifiedRows` lists, where "All" once listed them twice. The
"Showing N dishes" label counts the cards on screen (the visible rows and the
unclassified section's), so a search or a page filter lowers it. The Filters
row counts a search as active. *(D34: the carb budget, which also lowered it,
is deleted.)* Each category header's `GlobalKey` is keyed by name and
by which header of that name it is, since a pasted menu can repeat a heading;
each dish card is keyed by its dish id, and each `PhotoTile` image by its URL,
so an open waiter script and a drawn photo stay with their dish when a filter
moves it (#490: the web's HTML-element image fallback otherwise kept the old
picture). A load superseded by a later one, or outlived by its screen,
applies nothing (`MenuController`'s generation token, issue #287), and
refresh is disabled while a load runs.

**"Showing the menu saved on …"** *(issue #486)* appears only when it tells
the user something: a fresh fetch failed (`staleReason`), or the cached copy
is at least `cachedNoticeMinAge` (1 hour) old. Never for a pasted or scanned
menu, which has no live copy to be stale against; the source line ("Wolt ·
2 minutes ago") already gives a young copy's age.

**Settings are written read-modify-write** *(issue #287)*.
`SettingsStore.update` applies a change to the latest stored settings, one
update at a time in call order; every caller that changes some fields
(Settings, the disclosure banner, the menu's last venue and filter, the
Discovery place) uses it, so a snapshot read earlier can never revert a field
written since — consent above all.

Visual rules: a verdict is always icon **and** colour, never colour alone
(accessibility). Unclassified dishes are listed under their own neutral heading.
The engine chip is always visible on a classified menu.

**A Keton result on screen (D31; #528, #529, #531, #548).** *(D34: one
predicate is left, `countsAsAnalysis`; `LlmEngine`, `estimatesNetCarbs`, the
carb chip and budget, and the legend's AI wording are deleted, and
`engine_predicate_test.dart` with them. The paragraph below is the D31
record.)* The UI asks the
engine three questions rather than testing its type (`AnalysisEngine`'s
predicates, #518; `test/architecture/engine_predicate_test.dart` forbade `is
LlmEngine` outside `models/analysis.dart`): `countsAsAnalysis` (cached for
reuse and uploaded: an LLM or Keton result), `answersQuestions` (the "Ask
about this menu" action: an LLM result only, so it is hidden for Keton) and
`estimatesNetCarbs` (the carb chip and budget: an LLM result only). The chip
reads the stamp's name and version ("Keton 0.4", `ModelEngine.displayName`),
the legend gives Keton its own verdict lines (`legendKeton*`, draft wording)
and names it (`legendEngineModel`) in place of `legendNote` and
`legendEngines`, which describe the prompt and Gemini, the rules banner shows nothing, and the dish card
shows Keton's `why` as a reason line under the description (only for a Keton
result until #618, which shows the rule engine's too; since D41 in the app's language, `whyIn`). A Keton dish has no carb chip and no carb row on the waiter card;
its kitchen questions come from its hidden carbs. *(D32: `answersQuestions`
and the "Ask about this menu" action are deleted, so two predicates remain;
`legendNote` and `legendEngines` were rewritten so neither names Gemini, and
`legendEngines` now describes an AI result as one saved earlier.)*

**Red dishes are no longer a collapsed group** *(issue #29, Phase 1)*. The original
rule put them in a count-labelled group at the bottom of the list. The artboard the
screen was built to (`.design/Main.dc.html`) instead makes the three verdict counters
the filter — tap "Skip" and non-keto dishes are the list, shown inline with the same
rail, tint and pill every other verdict gets. A dish hidden inside a collapsed group
cannot also be the result of a filter that selects it, so the group went and
`MenuController.redRows` went with it. The count survives where it now belongs: on
the Skip counter tile.

**One name per verdict** *(issue #243)*. The tile, the badge, the Settings
default-filter segment, the legend and the shared text all say the same noun
phrase, so the filter and the pill on a card never disagree. "Ask your waiter"
is the name of an action (the dish card's disclosure), not of a verdict.

| Verdict | English | Hebrew | ARB keys | Shared text heading |
| --- | --- | --- | --- | --- |
| Green | Order as-is | להזמין כמו שהוא | `verdictOrderAsIs`, `tileGreenLabel` | `shareGreenHeading{En,He}` |
| Yellow | With changes | עם שינויים | `verdictModifiable`, `tileYellowLabel` | `shareYellowHeading{En,He}` |
| Red | Skip | לדלג | `verdictNonKeto`, `tileRedLabel`, `redGroupTitle` | none (red is not shared) |

The keys of each row keep their separate names (a badge and a tile are different
widgets) but must hold the same words; the shared-text headings are Dart
constants because they follow the menu's language, not the UI locale.

**One button hierarchy and one field style** *(issue #248, Phase 8)*. Each screen
has one `FilledButton` for its primary action, `OutlinedButton` for a secondary
one, and `TextButton` for an inline link; `ElevatedButton` is not used anywhere.
A text field takes its look (the 14px `--line` border, the accent focus border,
the error borders) from `inputDecorationTheme` in `lib/theme/app_theme.dart` and
passes no `border` of its own. `test/architecture/import_rules_test.dart` asserts
both: `ElevatedButton` appears nowhere under `lib/`, and `OutlineInputBorder(`
only in `theme/app_theme.dart`.

**The menu header shows a keto score out of 10** *(issue #29, Phase 1)*, computed
by `utils/keto_score.dart` from the analysis's verdict counts (green counts full,
yellow at half weight, red at none) and rendered by `KetoScoreBadge`. It is a
`MenuAnalysed`-only figure — a raw menu with no analysis, or an analysis that
failed, has no verdicts to score — so `MenuController.ketoScoreOutOfTen` is
nullable and the badge **renders nothing when it is null**, never a fallback
`0.0`, which would misreport "this menu is zero keto-friendly" rather than "not
computable".

---

## 7. Domain model

Plain Dart, immutable, no code generation.

```dart
enum MenuSource { wolt, tenbis, tabit, ontopo, scan, website }
// scan: text the user supplied (D18); website: a restaurant's own site (D19)

class VenueRef {                       // how we address a venue on a platform
  final MenuSource source;
  final String platformId;             // slug, restaurantId, siteId, venue_id, URL
}

class Venue {
  final VenueRef ref;
  final String name;
  final String? address;
  final double? latitude, longitude;
  final String? sourceUrl;             // deep link back to the platform page
}

class Menu {
  final VenueRef venueRef;
  final String currency;               // "ILS"
  final DateTime fetchedAt;
  final List<MenuCategory> categories;
}

class MenuCategory { final String id, name; final List<Dish> dishes; }

class Dish {
  final String id;                     // platform id, stable across refetches
  final String name;
  final String description;            // "" when absent
  final double price;                  // major units (ILS), already converted
  final List<DishOption> options;      // "Choice of side: purée | salad"
}

class DishOption {
  final String name;
  final List<String> values;
  final bool? required;                // must the diner choose? null: unknown (#516)
  final List<bool>? paid;              // parallel to values; null: unknown (#516)
}

sealed class MenuAnalysis {}
final class MenuAnalysed extends MenuAnalysis {
  final List<AnalysedDish> dishes;     // may be empty; see §9.4 rule 8
  final List<String> unclassified;     // names seen but not placeable — shown, never silent
  final AnalysisEngine engine;         // rules(reason) | model(model, version) (Keton, D31); llm deleted (D34)
  final DateTime analysedAt;
}
final class MenuAnalysisFailed extends MenuAnalysis {
  final MenuAnalysisFailureReason reason;
}

// AnalysedDish: see §6.2 (hiddenCarbs, and the five optional Keton fields of #514).

sealed class AnalysisEngine {
  bool get countsAsAnalysis;   // model: true; rules: false (#518)
}                              // answersQuestions deleted by D32, estimatesNetCarbs by D34
final class RulesEngine extends AnalysisEngine { final MenuAnalysisFailureReason reason; }
final class ModelEngine extends AnalysisEngine {   // Keton, served by the backend (#514, D31)
  final String model;          // "keton"
  final String version;        // the bundle's card version, "0.4"
}                              // wire: {"kind": "model", "model": "keton", "version": "0.4"}
```

*(D31)* `ModelEngine` is the stamp of a result from KetoClub's own trained
classifier. The model name and version come from the server, never from the
app; the chip shows "Keton 0.4" from them. An app build older than #514 cannot
read `kind: "model"` (its `tryFrom` returns null for it), so `CLASSIFIER_ENGINE=keton` should be switched on only when no such build is
left (`backend/.env.example`).

*(D34: `LlmEngine` is deleted. A cached analysis stamped `kind: llm`, or a
rules stamp naming `apiKeyMissing` or `apiKeyRejected`, reads as no analysis;
the cache keeps the menu and `MenuController.open` classifies it again. The
D32 paragraph below is history.)*

*(D32)* `LlmEngine` (kind `llm`) stays only so that an analysis cached before
D32 still reads back; no code produces one any more except the kept parser.
Such an entry opens as before (the AI chip names the model from the stamp,
and its net-carb estimates and the carb budget still show) and ages out with
the 24-hour cache unless pinned. A cached `rules` stamp whose reason is
`apiKeyMissing` or `apiKeyRejected`, both deleted, reads back as
`notConfigured`, so that entry opens too.

*(Phase 1)* Two notes on making these work as cache records. "No code generation"
means every cached model carries a hand-written `toJson()` and a
`static X? tryFrom(Map<String, Object?>)` that **returns null rather than throwing**
on any shape mismatch — that is what lets the Hive cache treat a corrupt or stale
entry as a miss without the bare `catch` §18.3 forbids. Enums are matched by string
name, never by ordinal, so reordering a variant cannot silently re-point data already
on disk. And `MenuAnalysed.dishes` **may be empty**: the sketch above said "never
empty", but §9.4 rule 8 is the more specific rule, and "the model saw the dishes and
could place none" is a result to show rather than a failure to retry.

Relationship to the README's ER diagram: the three README entities (Venues, Menus,
Dishes) are the three classes above. They are **cache records on the device**, not
tables on a server. `keto_rating_score` and `is_verified_keto_friendly` are Phase 3
fields and are not modelled until then.

---

## 8. External integrations

| Service | Endpoint | Auth | Priority | Notes |
|---|---|---|---|---|
| **Wolt** | `GET https://consumer-api.wolt.com/consumer-api/consumer-assortment/v1/venues/slug/{slug}/assortment` | none; the web-client header set (`platform: Web`, `app-language`, client version, a per-process `x-wolt-web-clientid`) | Phase 1, ported in #168 | Cleanest schema; prices in agorot; no currency (`ILS` assumed). iOS/Android call this directly; the web build calls it through the backend proxy below when configured (D11). Replaced `restaurant-api.wolt.com/v4/venues/slug/{slug}/menu/data`, which answers every anonymous caller with an empty `200` |
| **10bis** | `GET https://www.10bis.co.il/NextApi/GetRestaurantMenu?culture=he-IL&uiCulture=he&restaurantId={restaurantId}&deliveryMethod=delivery` (#468; `api/v1.0/Restaurants/{id}/Menu` answers 404 for every id) | none | Phase 1–2 | `{Success, Data: {categoriesList → dishList → choices → subs}}`; `dishPrice` in shekels; an unknown id is a 200 with `Success: false` or a null `categoriesList` (→ `notFound`) |
| **Tabit** | `GET https://tgp-api.tabit.cloud/menu/v2/{siteId}` (alt: `online.tabit.cloud/api/v1/ordering/menu?siteId=`) | session / anonymous token from the QR landing | Phase 2+ | Dine-in venues absent from delivery apps |
| **Ontopo** | `POST https://ontopo.com/api/loginAnonymously` → `GET https://ontopo.com/api/venue/{venueId}` | anonymous bearer | Phase 4 | Returns PDF/image links, needs the OCR path |
| **KetoClub backend — Wolt proxy** | `GET {KETOCLUB_BACKEND_URL}/v1/proxy/wolt/venues/slug/{slug}/assortment` | none | Phase 3 (D11), path moved in #168 | Allow-listed passthrough only — Wolt's status, body and `Content-Type` unchanged, 1 h server cache of non-empty `2xx` bodies; used only by the web build with a backend configured |
| **Restaurant website** (D19) | `GET` the pasted URL, then at most one linked menu page or PDF, plus `/robots.txt` | none; logged out, `KetoClubBot/1.0 (+contact URL)` | Phase 4 (#181) | The server alone fetches it, for `/v1/website-menu` (D73). `robots.txt`, `noai` and TDM reservations honoured; size-capped |
| **KetoClub backend — website fetch** | `POST {KETOCLUB_BACKEND_URL}/v1/website/fetch` `{"url"}` | none since D74 | Phase 4 (D19) | No caller in the app since D73. Fetches one public page or PDF: `{kind, content_type, body, final_url}` or a distinct `{reason, status_code}`; public hosts only, a pace per site, nothing cached |
| ~~**KetoClub backend — chat**~~ | ~~`POST {KETOCLUB_BACKEND_URL}/v1/chat`~~ | — | Phase 3 (D12); **removed by D32** | Forwarded one completion per menu to Google Gemini. The route no longer exists and nothing under `lib/` names it |
| **KetoClub backend — venue menus** (D25) | `GET {KETOCLUB_BACKEND_URL}/v1/venue-menus/{wolt\|tenbis}/{id}?classify=true&netCarbLimitGrams=N&constraints=…` | `X-KetoClub-Install-Id` (analysis bucket); no `Authorization` | D25 (#333, #327) | The platform's menu mapped to a `Menu` and, with `classify`, its `MenuAnalysed`: `{menu, analysis \| null, fromCache, fetchedAt}`. Reads the menu proxy's own cache. 404 `notFound`, 502 `platformChanged`/`offline`, 504 `timeout`. Upserts `stored_menus`. With Keton on (D31) the analysis is Keton's, or the rules when Keton could not answer (see the classify row) |
| **KetoClub backend — classify** (D25) | `POST {KETOCLUB_BACKEND_URL}/v1/classify` `{menu, options}` | none since D74 | D25 (#333, #328) | `{analysis}` for a menu the client holds (≤ 768 KiB, else 413). With `CLASSIFIER_ENGINE=off`, a Gemini failure is a 200 with rules stamped `{kind: rules, reason}`; an empty analysis bucket is 429. With `keton` (D31), the answer is Keton's (`{kind: model}`) or a 200 with rules stamped `notConfigured` (no bundle, or the source not in `KETON_SOURCES`) or `badResponse` (no valid dish, or inference or validation failed); an empty Keton bucket is 429 here and the rules stamped `rateLimited` on the routes that also fetch a menu. Gemini is never called with Keton on. Never writes `stored_menus`. *D32: no value calls Gemini; `off` answers the rule engine stamped `notConfigured`, and an empty Keton bucket is a 200 with the rules stamped `rateLimited` here and on `/v1/text-menu`* |
| **KetoClub backend — scan** (D25) | `POST {KETOCLUB_BACKEND_URL}/v1/scan` `{pages: [{mimeType, data}], options}` | as above | D25 (#334, #328) | Pages read and classified in one request: `{menu, analysis}`, every dish with its `page`. No rules fallback. *D32: answers 503 `notConfigured` until a token-free reader lands (#505, #506/#507); the app's only caller of it is `BackendScannedMenuClassifier`.* *D33: the pages are read on the server (a PDF's text layer, else Tesseract) and classified like a paste, cache, Keton, rules; 503 `notConfigured` only when every page needed Tesseract and the server has none; 422 `noDishesFound` when nothing read is a dish* |
| **KetoClub backend — website menu** (D25) | `POST {KETOCLUB_BACKEND_URL}/v1/website-menu` `{url, options}` | none since D74; a pace per site | D25 (#334, #327) | A restaurant's site fetched, read and analysed server-side: `{menu, analysis \| null}`, ref `website/<url>`; the `/v1/website/fetch` reasons, plus 404 `menuNotFound`. A linked PDF goes through the scan path (never Keton); since D32 a site whose menu is only a PDF answers as it does when the model is not configured. With Keton on, a page or JSON-LD menu is analysed as in the classify row, under the source `website`. Upserts `stored_menus` |
| **KetoClub backend — venue search** (D25) | `GET {KETOCLUB_BACKEND_URL}/v1/venues/nearby?lat&lon&lang`; `POST …/v1/venues/search` `{query, lang, lat?, lon?}` | `X-KetoClub-Install-Id` (discovery bucket) | D25 (#335, #329) | `{venues: [Venue]}` in Wolt's order, mapped server-side. 429, 502 `platformChanged`/`offline`, 504 |
| **KetoClub backend — menu store** (D24) | `POST {KETOCLUB_BACKEND_URL}/v1/menus` `{source, platform_id, venue_name, city, menu, analysis}`; `GET …/v1/menus/{source}/{platform_id}` | a Firebase ID token on the POST (D62); no install id since D74 | Phase 3 (#310, #312) | Upserts one opened menu keyed by venue: 201 new, 200 refreshed. Called on **every** platform built with a backend URL, phones included, and only with the AI-analysis consent, read from storage just before the upload starts (#456: consent withdrawn during a slow analysis means no upload); the analysis travels without its `options`, and the server stores its own analysis in its place (D55). Past the server-wide write cap: 429 `storeRateLimited` (D56). The app does not call the GET |
| **Firestore** (D47, backend only) | Google's async client, project `FIRESTORE_PROJECT`, database `FIRESTORE_DATABASE`, with `STORE_BACKEND=firestore` | the service's own identity (`roles/datastore.user`); no key; the security rules deny every client | #657, #649 | The cloud's store (§6.4, D47): menus, restaurants, map tiles and clusters, the analysis cache and Keton's prediction log; no install id. The app never talks to it. Proven against the emulator only; never connected to a real database. *(Replaces D31's MongoDB row.)* |
| **KetoClub backend — map tiles** (D47) | `GET {KETOCLUB_BACKEND_URL}/v1/map/tiles/{geohash5}`; `GET …/v1/map/clusters/{geohash4}` | none since D74 | #653, #657 | `{cell, pins: [{id, name, lat, lng, score, green, source}]}` and `{cell, clusters: [{cell, count, lat, lng}]}`; `ETag`, `Cache-Control: no-cache`, 304 on `If-None-Match`; 400 `badResponse` for a bad cell. The app's caller is D48's |
| **KetoClub backend — operator metrics** (D31) | `GET {KETOCLUB_BACKEND_URL}/v1/admin/metrics` | `Authorization: Bearer <ADMIN_TOKEN>`; 503 `notConfigured` with no token | #539 | In-memory classification counters (menus and dishes by engine and source, rules reasons, Keton fallbacks by cause, an inference-time histogram), reset on restart; keys from closed sets only. Not called by the app |

`GET /v1/health` gained two fields with Keton (#527): `model_configured`
(true only with `CLASSIFIER_ENGINE=keton` and a bundle loaded) and
`model_version` (the card's version then, else null; never a path). Nothing
under `lib/` reads them.

All restaurant endpoints are undocumented internal APIs discovered by network
inspection (`menu_api_research`). Each adapter therefore:

- sends a browser-like `User-Agent` and `Accept: application/json`;
- treats any non-2xx or non-JSON body as `MenuFetchFailureReason.platformChanged`,
  with the status code, so a schema change is diagnosable from the failure copy;
- is covered by a fixture test against a checked-in real response, so a schema
  drift is caught by re-recording the fixture, not by a user.

**One local dependency, not an external endpoint.** `Connectivity`
(`services/platform/connectivity.dart`, backed by `connectivity_plus` — §5) checks
the device's own network status before `RoutingMenuClassifier` calls the backend
(§6.2, §14 D10 — reinstated, and extended to the backend call by D11). It
contacts no host, needs no auth, and is not another row in the table above:
nothing about it ever leaves the device. It is listed here because it exists only
to gate the rows above that do.

---

## 9. LLM integration contract

**Since D34 (#557) this whole section is history.** The prompt builder, the
response schema and the parser are deleted in the app and the backend, with
their goldens; nothing in KetoClub builds a prompt or reads a model's reply.
A Keton result is composed on the server (§6.2, §6.3) and an analysis's wire
shape is §7's. `MenuAnalysed.currentSchemaVersion` (1, unchanged) took over
from `MenuResponseParser.schemaVersion`. The rest of §9 is kept as the record
of what wrote any `llm` analysis an old device or server may still hold.

**Since D32 (#557) no code path sends this contract to a model.** The app has
no chat client (`services/llm/` is deleted) and the backend has no `/v1/chat`
and no Gemini call. What survives is the pure half: `MenuAnalysisPrompt` and
`MenuResponseParser` stay in `services/classifier/` with their goldens,
because the golden corpus pins the Python port to them and
`MenuResponseParser.schemaVersion` is still the analysis schema version the
app checks on a cached analysis. Both sides go together in one later change.
Read §9.1 to §9.4 as the record of the parser that wrote any cached
`LlmEngine` result still on a device, and §9.3's client paragraphs as
history.

**Since D12, the model behind this contract is Google Gemini** (`GEMINI_MODEL`,
default `gemini-3.5-flash`, a backend config value on web), reached on web
through KetoClub's own backend and, since D17, directly from iOS and Android
by `GeminiChatClient`, whose `defaultModel` is the one Dart constant naming the
same id. `MenuAnalysisPrompt` and
`MenuResponseParser` are unchanged by that move: they build and read text, not
HTTP, so the prompt (§9.1) and the schema (§9.2) are exactly what
`BackendChatClient` sends the backend, which is exactly what the backend forwards
to Gemini's `generateContent`, translated only as far as §9.3 below describes.
One prompt, one parser, one fake — same claim as before, now with a server hop
in between that neither of them knows about.

**This contract is Gemini's only (D31).** On a server with
`CLASSIFIER_ENGINE=keton`, a text menu is answered by Keton, which uses no
prompt, no response schema and no parser; nothing in this section runs for
it. Scans, menu questions and every server with the engine `off` still use
this contract unchanged.

**Since D25 the prompt and the parser exist twice, and the goldens keep them
equal.** The complete-result routes (`/v1/classify`, `/v1/venue-menus`,
`/v1/text-menu`, `/v1/scan`, `/v1/website-menu`) build the prompt and parse
the reply on the server, so `backend/app/keto/prompt.py` and `parser.py` are
ports of `menu_analysis_prompt.dart` and `menu_response_parser.dart`. Dart is
the source of truth: `tool/golden` runs the real Dart code over a fixed corpus
and writes `backend/tests/fixtures/golden/prompt.json` (every system prompt
and both schemas, byte for byte) and `parser.json` (63 text replies and 34
scanned ones, each with its expected analysis or failure), and the Python
tests replay them. Everything in §9.1 to §9.4 therefore holds on the server
unchanged, with one deliberate difference: the server's parser never throws
either, but a reply it cannot use is not an error to the client — the route
answers the ported heuristic stamped `rules(badResponse)`, as the router would
have (`/v1/scan` has no such answer and returns 502 `badResponse`). The system
prompt is also part of `/v1/chat`'s completion-cache key (§9.3), so a prompt
that drifts between the two languages would silently fork that cache, not just
change the model's input.

### 9.1 The prompt

One request per menu. The **system** prompt (in `menu_analysis_prompt.dart`) states:

- The three verdicts and their definitions, taken verbatim from `constants.dart` so
  the model and the UI legend say the same thing.
- The keto rules: net carbs ≤ the user's limit per dish for green (6 g unless changed
  in Settings, issue #57; `MenuResponseParser` also demotes a green whose own
  `net_carbs_estimate` exceeds it — to yellow when an instruction came with it,
  otherwise to unclassified); starchy sides, root vegetables,
  sugary sauces and glazes, breading and buns make a dish yellow when the core is
  compliant; pasta, pizza, rice bowls, noodles, breaded proteins, pastry, sandwiches
  on bread are red. *(Issue #216)* A drinks line is also in `promptKetoRulesTemplate`:
  sugary drinks (cola, sprite, juice, lemonade, beer, sweet wine, liqueur) are red;
  iced coffee, latte, cappuccino, and tonic are yellow (ask for black coffee,
  unsweetened almond milk, or soda water); zero/diet and water/plain coffee/dry
  wine/spirits are green.
- Output rules: return only dishes present in the input; use the dish `id` and the
  exact printed `name`; every `modifiable` dish must carry a `modification`; write
  `why` and `modification` in the language the menu is written in; keep each under
  300 characters; return JSON matching the schema and nothing else.
- Optional dietary constraints appended from Settings (Tier C: seed-oil free,
  dairy-free, carnivore). *(Issue #56)* Each "Your keto rules" toggle that is
  on appends one fixed English fragment from `constants.dart`, as a `- ` line
  under the section preamble in `menu_analysis_prompt.dart`, always in the
  order below (`ClassificationOptions.dietaryConstraintsFor`). With every
  toggle off no section is written, so the prompt — and the server's chat
  cache key — is byte-for-byte the default one; each combination that is on
  is its own cache key (`phase2_plan.md` open question 7). The fragments are
  also what a cached analysis's options snapshot records, so turning a toggle
  on or off re-analyses the next menu opened, exactly as a changed net-carb
  limit does (issue #57). The same toggles switch on one rule each in
  `HeuristicMenuClassifier`, so a rules result honours them too:

  | Toggle | Prompt fragment (`constants.dart`) | Rules engine (`constants.dart`, `classification_rules.dart`) | Hint (en / he) |
  |---|---|---|---|
  | Strict seed-oil free | `seedOilFreePromptFragment`: avoid canola, rapeseed, soybean, sunflower, corn, cottonseed and generic vegetable oil; a fried, deep-fried or seed-oil dish is modifiable, asking for olive oil, butter or tallow, unless already nonKeto | `seedOilTriggers{En,He}` (fried/`מטוגן`, `טיגון`, canola/`קנולה`, soybean/sunflower/vegetable oil, `שמן סויה`, …) → yellow with `seedOilFreeModification{En,He}` | "Flags canola, sunflower and soybean oil in fried dishes." / "מסמן שמן קנולה, חמניות וסויה במנות מטוגנות." |
  | Dairy-free keto | `dairyFreePromptFragment`: no dairy; a dish with cheese, cream, butter, milk or yogurt is modifiable, asking for it without the dairy, unless already nonKeto | `dairyTriggers{En,He}` (cheese/`גבינה`, cream/`שמנת`, butter/`חמאה`, yogurt, milk, named cheeses), with `dairyGuards{En,He}` sparing coconut cream, almond milk, peanut butter, vegan cheese, `קרם בלסמי` → yellow with `dairyFreeModification{En,He}` | "Treats cream, butter and cheese as a modification." / "שמנת, חמאה וגבינה יסומנו כמנה שדורשת שינוי." |
  | Carnivore only | `carnivoreOnlyPromptFragment`: animal foods only; any vegetable, salad, fruit, legume, herb or other plant makes a dish modifiable, asking for only the meat, fish or eggs, unless already nonKeto | `plantTriggers{En,He}` (salad/`סלט`, vegetables/`ירקות`, tomato, onion, mushrooms, avocado, tahini, …; not bare pepper or olive oil) → yellow with `carnivoreOnlyModification{En,He}` | "Greens only meat, fish, eggs — vegetables become yellow." / "רק בשר, דגים וביצים בירוק — ירקות הופכים לצהוב." |

  In the rules engine a red dish stays red with no script; a green dish a
  rule catches turns yellow with the rule's sentence and a dietary `why`
  (`dietaryRuleWhy{En,He}`, since the carb-component `why` would be untrue);
  a yellow dish keeps its carb sentences and gains the rule's after them.
  Sentences are chosen by the dish's language (§6.3, §12). Hebrew triggers
  use the same unicode lookaround as the carb vocabulary, never `\b`.

The **user** prompt is the normalised menu, one line per dish:
`id | category | name | description | options`. Prices are omitted; they are
irrelevant to the verdict and waste tokens.

### 9.2 The response schema

```json
{
  "type": "object",
  "additionalProperties": false,
  "required": ["dishes"],
  "properties": {
    "dishes": {
      "type": "array",
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["id", "name", "verdict", "why", "modification",
                     "net_carbs_estimate", "hidden_carbs"],
        "properties": {
          "id":        { "type": "string" },
          "name":      { "type": "string" },
          "verdict":   { "type": "string", "enum": ["orderAsIs", "modifiable", "nonKeto"] },
          "why":       { "type": "string" },
          "modification":       { "type": ["string", "null"] },
          "net_carbs_estimate": { "type": ["number", "null"] },
          "hidden_carbs": {
            "type": "array",
            "items": {
              "type": "object",
              "additionalProperties": false,
              "required": ["source", "certainty", "waiter_question"],
              "properties": {
                "source":          { "type": "string" },
                "certainty":       { "type": "string", "enum": ["suspected", "likely"] },
                "waiter_question": { "type": "string" }
              }
            }
          }
        }
      }
    }
  }
}
```

*(D31: until D31 this block showed six dish properties; the shipped schema has
had seven since #213. The reference copy is
`backend/tests/fixtures/menu_analysis_schema.json`, built by
`menu_analysis_prompt.dart`.)* **This schema belongs to the LLM path only.**
Keton does not use it: it is not prompted and returns no JSON reply. Its
dishes are composed on the server directly as `AnalysedDish` values (§6.2,
§6.3), so §9.1 to §9.4 do not apply to a Keton result; only the wire shape of
§7 is shared.

Every property is in `required` and every object has `additionalProperties: false`,
which is what OpenAI-style strict mode demands; nullable fields are typed
`["string","null"]` rather than omitted. (`m16_structured_output_fix.md` records
the outage caused by getting this wrong.) This is the schema Dart still builds
and sends as `response_schema` in the `/v1/chat` body; it is not Gemini's own
shape. The backend's `to_gemini_schema` is a pure function that converts it —
dropping `additionalProperties`, rewriting `["T", "null"]` to `{type: T,
nullable: true}`, recursing into `properties` and `items`, leaving `enum` and
`required` untouched — so this schema, the parser, and the Dart-side contract
tests stay exactly as they were before D12; only the backend knows Gemini's
`responseSchema` dialect exists. The scan path sends this schema plus one
more dish property, `page`; see D22 (§14).

*(Phase 1)* **A `description` property is deliberately absent, and should stay
absent.** `m16_structured_output_fix.md` lists `description` among its nullable
required fields, which reads like a defect here — it is not. That was a different
project whose analyser echoed the dish description back to be re-displayed.
KetoClub's parser (§9.4) never reads a description from the reply; it already has
one, from the menu it fetched. Because strict mode forces every property into
`required`, adding it would oblige the model to emit a field we discard, spending
output tokens against the exact `max_tokens` budget m16 flags as its remaining
suspect for that outage. The `verdict` enum in the shipped schema is derived from
`DishVerdict.values` rather than retyped, so the schema cannot drift from the model.

### 9.3 Request strategy

*(D32: history. `BackendChatClient`, `GeminiChatClient`, `LlmChatClient` and
the backend's `/v1/chat` no longer exist, and no Gemini request is made from
anywhere.)*

**This entire section now describes the backend's behaviour, not the Dart
client's** (D12; and since D25 the same Gemini client, `app.services.gemini`,
also serves the complete-result routes, with their own cache and bucket — a
D25 classification does not read or write the chat cache described below). `BackendChatClient` does one thing: `POST {baseUrl}/v1/chat`
with `{system_prompt, user_prompt, response_schema, schema_name}` — plus
`images` when the call carries menu pages (D15) — a
`X-KetoClub-Install-Id` header, no `Authorization` header ever, and a client-side
timeout (`llmRequestTimeout`, 120 s, unchanged) that simply gives up and reports
`timeout` if the backend never answers. Everything below is what the backend
does with that request against Gemini, kept here because it is the same
contract this section always described, only moved server-side:

- The backend calls `POST {GEMINI_BASE_URL}/v1beta/models/{GEMINI_MODEL}
  :generateContent` with `x-goog-api-key` (never a `?key=` query parameter) and
  `generationConfig.responseSchema` set from the converted schema (§9.2),
  `temperature: 0` and `thinkingConfig.thinkingBudget: 0` — this is a
  classification task with a strict schema, not a reasoning one, and thinking
  tokens would otherwise compete with the answer for `maxOutputTokens`.
- **Menu pages (D15, issue #170).** `LlmChatClient.complete` takes an optional
  `images` list of `ChatImagePart {mimeType, bytes}` — `image/jpeg`,
  `image/png`, `image/webp` or `application/pdf`. Each becomes an
  `inline_data` part (`{mime_type, data}`, base64) after the user prompt's
  text part, in order: `BackendChatClient` sends them as the body's `images`
  and the backend forwards them; `GeminiChatClient` (phones, D17) puts them in
  its own request to Google. With no images, neither client sends anything
  new — the text-only body, and so the backend's cache key for it, is byte for
  byte what it was. The backend bounds them (`VISION_MAX_IMAGES`, default 6;
  `VISION_MAX_IMAGE_BYTES`, default 3 MiB decoded) and answers 422 — read by
  the app as `badResponse` — to more parts, a bigger part, malformed base64 or
  any other type, before any upstream call. A request with images never reads
  or writes the completion cache (#103) and answers `X-KetoClub-Cache:
  bypass`; the per-install limiter counts it like any other.
- On an upstream 400 whose error body is **not** `API_KEY_INVALID`, the backend
  re-sends the **same** request exactly once with `responseMimeType` only and no
  schema. 401, 403, 429 and 5xx are never retried — they are answers about the
  key, the quota and the provider, and are surfaced as such. Never a second
  retry.
- `maxOutputTokens` is `GEMINI_MAX_OUTPUT_TOKENS` (default 65536, the 2.5
  Flash family's ceiling — it was 8192, which a 118-dish Hebrew menu's
  verdicts overran, #188); a reply that hits it ends with `finishReason:
  MAX_TOKENS`, which is `badResponse` — a truncated dish array is
  unrecoverable the same way it always was.
- Backend-side upstream timeout: connect 5 s, read 110 s — inside the Dart
  client's 120 s outer bound, so the backend's own `timeout` reason reaches the
  UI before the client's timeout would fire on a healthy connection.
- On web the model id is `GEMINI_MODEL` in the backend's config (default
  `gemini-3.5-flash`), never a Dart constant — swapping it is an environment
  variable, not a code change or a release. On phones (D17) it is
  `GeminiChatClient.defaultModel`, so swapping it there is a release. §17 open question 1's "verify the
  pinned model" check is still owed, against this id (see §17).
- The reason vocabulary on the wire is exactly `notConfigured`, `offline`,
  `timeout`, `rateLimited`, `badResponse` — §10's table gives the mapping. There
  is no `unauthorised`: a rejected or absent key is the *server's* problem, so it
  reads as `notConfigured`, the same reason a build with no backend URL produces,
  and `RoutingMenuClassifier` falls back to rules for both exactly the same way
  (§6.2).

### 9.4 The parser rules

`MenuResponseParser.parse` is static, pure, and never throws. *(Phase 1: the
signature is `parse(String body, {required Menu source, required DateTime
analysedAt, required AnalysisEngine engine})`. The two extra arguments are not
optional extras — `MenuAnalysed` cannot be constructed without them, and taking the
clock and the engine stamp as arguments is what keeps this function pure and its
tests free of a real clock.)* In order:

1. Strip a markdown fence if present. `jsonDecode` inside `try`; any throw →
   `badResponse`.
2. Root not a map, or `dishes` missing or not a list → `badResponse`.
3. Per element: an `id` that matches a dish in `source` **always wins**, whatever
   `name` says. Only when `id` is missing or matches no source dish is `name` read,
   and it must either normalise (`text_normaliser`) exactly to a source dish's name
   (the first such in menu order), or overlap one source dish's name highly: the
   *content words* of a name are its normalised words of ≥ 3 letters not in
   `nameStopWords` ("with", "and", "ללא", …), and the shared content words must be
   at least `nameOverlapNumerator`/`nameOverlapDenominator` (3/5) of all the
   content words the two names hold (Jaccard), with one dish strictly best — a tie
   is ambiguous and matches neither. Otherwise the element is an invention and its
   name goes to `unclassified` (constraint 6). **Each source dish is judged at most
   once:** the first element resolving to it (by id or name) is the one judged,
   placed or demoted, and every later element resolving to the same dish is
   dropped — never re-routed to a lookalike that is still free — so a dish is
   never in `dishes` twice or in both `dishes` and `unclassified`. *(Issue #277:
   the previous rule — any one shared word of ≥ 3 letters, first source dish wins —
   gave "Grilled Chicken" with an unknown id to "Chicken Schnitzel", attached an
   invented "Chef special with fries" to the first dish saying "with", and let two
   elements give one dish two conflicting verdicts. A strict fallback costs only
   a dish shown as unclassified; a loose one costs a wrong green. The model is
   given every id, so the name path is a safety net, not the normal route. The
   stop-words and the threshold are exported to the golden vocabulary, so the
   Python twin reads the same values.)*
4. `verdict` matched by string, never by ordinal; `why` non-empty. Either failing →
   `unclassified`.
5. `verdict == modifiable` with a null, blank, or over-length `modification` →
   `unclassified` (constraint 7), **even when it carries `hidden_carbs`** (issue
   #277). A green or red carrying a `modification` keeps the verdict and drops the
   field. The same holds for a green that issue #57's post-rule turns yellow (its
   own `net_carbs_estimate` is over the limit): no usable `modification`, no yellow.
   A `net_carbs_estimate` that is not finite (`1e400` decodes as infinity) or is
   negative is stored as no estimate (#478); the post-rule still reads the raw
   figure, so an infinite estimate on a green is over any limit.

   5a. *(Issue #213, written down by #277.)* A green carrying at least one
   well-formed `hidden_carbs` flag is a wrong green (constraint 5) and becomes
   `modifiable`. Its instruction is the model's usable `modification`, or else the
   first flag's `waiter_question`. Only here may a waiter question stand in for an
   instruction, because only here is the flag the dish's whole reason to be
   yellow: the question asks the one thing that decides it. A yellow the model sent
   is yellow for a reason the flag need not cover (a side of fries, a carb count),
   so a question about a glaze would let the fries through as if handled — which is
   why rule 5 holds for it as written. A red drops its flags.
6. Caps: more than `maxAnalysedDishes` (1000; a sanity bound against a
   runaway reply, not a menu size — raised from 150, which real Israeli Wolt
   venues exceed, #188) dishes → `badResponse`; `why` truncated at 300
   characters, never rejected for length alone.

   *(Phase 1)* Rules 5 and 6 read as contradicting each other on an over-length
   `modification`: rule 5 demotes the dish, rule 6 says to truncate rather than
   reject. **The rules apply in order, so rule 5 disposes of every `modification`
   case and rule 6's truncation is live only for `why`.** Truncating a waiter script
   mid-sentence would leave it reading as a complete, correct instruction while
   being neither — the same wrong-green failure constraint 5 names, just wearing
   yellow.
7. Source dishes the model did not mention at all go to `unclassified` by name, so
   the user sees the model skipped them.
8. `dishes` empty and `unclassified` empty → `MenuAnalysisFailed(noDishesFound)`;
   `dishes` empty but `unclassified` non-empty → `MenuAnalysed` with an empty list,
   because "the model saw the dishes and could place none" is a result to show, not a
   failure to retry.

All caps and verdict names live in `constants.dart`.

**The scanned variant (D15, #89).** `MenuResponseParser.parseScanned(String
body, {required DateTime analysedAt, required AnalysisEngine engine, int
netCarbLimitGrams, int? pageCount})` returns a `ScannedMenuResult`
— the transcribed `Menu` and its `MenuAnalysed` together, or a failure. It
shares `_decode`, the `badResponse` path and the per-element verdict rules
with `parse`; only how an element finds its dish differs. A scan has no source
menu to check against — the pages are the source, and "View pages" is the
honest substitute — so:

- **Rule 3 is replaced.** An element with no non-empty `name` (after
  trimming, or not a string, or not an object) is dropped. Of several
  elements whose names normalise alike (`TextNormaliser.normalise`), the
  first is kept and the rest dropped, verdict and all. Every kept element
  becomes a transcribed `Dish` with the id `v1`, `v2`, … assigned by the
  parser in reply order — the model's own ids are not trusted.
- **Rule 7 does not apply**: there is no source dish the model could have
  skipped. A dish demoted by rules 4–5 stays in the transcription, so the
  menu still lists it and the rule engine can judge it later.
- **Rules 1, 2, 4, 5, 6, the #57 net-carb post-rule and rule 8 apply
  verbatim**: the text path's own `llm_*.json` fixtures are run through
  `parseScanned` to prove it, alongside `llm/llm_scanned_{valid,
  duplicate_names,nameless_element,over_cap,empty}.json` for the replaced
  rules. Rule 8 reads as: no kept element → `noDishesFound`.
- **A page rule is added (D22).** A kept element's `page` becomes `Dish.page`
  only when it is a whole number from 1 to the scan's page count; anything
  else leaves it null and is never a rejection.
- **The ref is derived from the content, not passed in (D23, #308).** The
  transcribed menu is addressed `VenueRef(scan, <8 hex digits of
  TextNormaliser.menuFingerprint>)`, the scheme `TextMenuSource` uses for a
  paste (D18): a provisional menu is fingerprinted and the final one built
  under that ref. The fingerprint reads dish text only, so `Dish.page` and
  `analysedAt` never move it, and the same dishes read twice, or read once and
  pasted once, are one entry. It replaced a ref the caller built from the
  clock, which made every re-read a new entry.

---

## 10. Failure handling

Every service returns a sealed result; nothing in `services/` throws across its
boundary. Failure reasons are enums, and each reason has its own copy in both
languages. Collapsing reasons is a bug.

| Reason | Where it arises | What the user sees | Way out |
|---|---|---|---|
| `MenuFetch.offline` | adapter, socket/DNS error — any exception sending or reading, a TLS handshake failure and a socket closed mid-body included, caught as `Exception` (#278); also a proxy 502/504 (Wolt unreachable or timed out through the backend, D11 — retry is the same way out either way) | "No connection. Showing the cached menu from {date}." (if any) | retry |
| `MenuFetch.websiteNoServer` | `BackendMenuAdapter`, a website in a build with no backend URL; nothing is sent (D73) | "Websites not available" (title) over "This version of Komeet is not connected to Komeet's server, which reads restaurant websites, so {site} was not read. Paste the menu's text in the Scan tab instead." | Scan tab, copy link, back |
| `MenuFetch.websiteNoConsent` | `BackendMenuAdapter`, a website while analysis is off in Settings; nothing is sent (D73) | "Analysis is off" (title) over "Analysis is off, so nothing was sent and {site} was not read. Paste the menu's text in the Scan tab, or allow analysis in Settings." | Scan tab, copy link, back |
| `MenuFetch.platformNotRead` | `UnreadPlatformAdapter`, for every Wolt and 10bis reference on every platform, at once and with nothing sent (D61); a stale cached Wolt or 10bis menu is served with it as its stale reason | "Not available in KetoClub" (title) over "KetoClub does not open {platform} menus. Paste or photograph the menu in the Scan tab instead, or open the restaurant's own website." | Scan tab, copy link, back to Explore |
| `MenuFetch.notFound` | adapter, 404 (passed through unchanged by the proxy) | "Venue not found on {platform}. Check the link." | edit input |
| `MenuFetch.platformChanged` | adapter, non-JSON / unexpected shape | "{platform} changed its menu format. Please report this." | report |
| `MenuFetch.unsupportedSource` | repository | "KetoClub cannot read menus from this site yet." | paste text (Phase 4) |
| `MenuFetch.backendUnreachable` | adapter, any exception reaching the backend itself (D11; #278); a 4xx from a backend website route naming none of its reasons, such as a missing route (#284). When nothing answered and `Connectivity` says the device is offline, `BackendMenuAdapter` reports `offline` instead (#637, #700) | "KetoClub's server could not be reached, so the menu could not be read." | retry, or unset the backend define |
| `MenuFetch.backendUnavailable` | backend website routes: a 5xx naming none of the route's reasons — an empty 503 from a server going down, or a proxy's error page (#284, #608). The server answered, so it never reads as "could not be reached"; a fallback chain passes it to the device exactly as `backendUnreachable` | "KetoClub's server is unavailable right now, so the menu could not be read. Try again in a minute." | retry |
| `MenuFetch.scanNotSaved` | repository, a `MenuSource.scan` ref whose cache entry is gone (D18) | "This pasted menu is no longer saved on this device. Paste it again to analyse it." | back, paste again |
| `MenuFetch.menuNotFound` | website adapter: no JSON-LD menu, no menu link or PDF, and fewer than three priced dishes that are evidence of a menu (#577); or the text read as reversed Hebrew (D19) | "KetoClub could not find a menu it can read on {site}." | back, paste another link |
| `MenuFetch.disallowedByRobots` | website fetch: `robots.txt` disallows KetoClub, or the page opts out of AI use (`noai`, `tdm-reservation`) (D19) | "{site} asks apps like KetoClub not to read its pages, so KetoClub does not." | back |
| `MenuFetch.jsOnlyPage` | website fetch or adapter: the page renders only with JavaScript (D19) | "{site} only shows its menu with JavaScript, which KetoClub cannot read yet." | back, paste the menu text |
| `MenuFetch.websiteUnreachable` | website fetch: the site timed out, could not be reached, or answered a 5xx or another error that is neither a 404 nor a refusal, or its `robots.txt` did (D19); on a phone, a failed request while `Connectivity` says the device is online — a domain that does not resolve reaches `package:http` as the same `ClientException` as no network, so the hint decides, and a connected user is told the site could not be reached rather than that they are offline (#284) | "KetoClub could not reach {site}. Check the address and try again later, …": it no longer says the site "did not answer", since the address may name no site at all (#623) | retry |
| `MenuFetch.websiteRefused` | website fetch: the site answered and turned the reader away — a 401, 403, 429 or 451, or a bot protection's challenge (`cf-mitigated: challenge`) on the page or in place of its `robots.txt`; `siteRefused` on the wire (#617) | "{site} turned KetoClub's request away, so its menu cannot be read from the site. …" | back |
| `MenuFetch.websiteTooLarge` | website fetch: a page over 2 MiB or a PDF over 3 MiB (D19) | "The menu on {site} is too large for KetoClub to read." | back |
| `MenuFetch.websiteRateLimited` | backend website route: the per-host limit, 429 `siteRateLimited` (D19; #284) | "KetoClub read {site} a moment ago. Wait a minute, then try again." | retry |
| `MenuFetch.backendRateLimited` | backend website routes: this install's limit, any 429 naming no site budget (#284, #700); a fallback chain passes it to the device | "KetoClub's server has had many requests from this device in the last minute. Wait a minute, then try again." | retry |
| `MenuFetch.websitePdfUnread` | website adapter: a PDF menu the vision path could not read, was not allowed to, or found nothing in (D19, D15). `MenuFetchFailed.pdfFailure` carries the vision path's `Analysis` reason when known, and the copy names it (#284) | "The menu on {site} is a PDF, which only AI analysis can read." + one sentence per cause (offline, consent, key missing or rejected, …); with no known cause, "…and it could not be read now. Check AI analysis in Settings, then try again." | retry, settings |
| `MenuFetch.notARestaurant` | Wolt adapter and `/v1/venue-menus` (422): the venue is a shop, its assortment `loading_strategy: partial` (#476). Since D39 and D61 neither the route nor the adapter exists; `WoltMenuMapper` still answers it, for the golden corpus | "{platform} lists this place as a shop, not a restaurant, so there is no menu for KetoClub to read." | back to Explore |
| `MenuFetch.websitePageNotFound` | website fetchers (direct 404/410, backend wire `notFound`): the site's page does not exist (#637); kept apart from the platform's `notFound` | "Page not found on {site}. Check the address." | paste or scan, back to Explore |
| `MenuFetch.placeMenuNotFound` | `StoredMenuAdapter`, a map restaurant's menu (`place/<id>`, D44 item 7) whose restaurant read answers 404 `restaurantNotFound` under both store sources (#736, #738); with a copy on the device it is that copy's stale reason | "No longer on the map" (title) over "This restaurant's menu is no longer on KetoClub's map." | Scan tab, copy link, back |
| `MenuFetch.placeMenuNoServer` | `StoredMenuAdapter` in a build with no backend URL: nothing is sent (#736, #738) | "Map not available" (title) over "This menu comes from KetoClub's map, which this version of the app cannot open." | Scan tab, copy link, back |
| `MenuFetch.placeMenuUnreadable` | `StoredMenuAdapter`: the restaurant read answered, but not with a stored menu this build reads (a body of another shape, a 4xx other than 404 and 429); a 5xx is `backendUnavailable`, no answer `backendUnreachable` or `offline`, a 429 `backendRateLimited` (#736) | "Menu could not be read" (title) over "KetoClub's server sent this restaurant's menu in a form this version of the app cannot read." | back, Scan tab, copy link |
| `Analysis.notConfigured` | no backend URL compiled in (any platform since D32), or a backend whose engine is `off` or has no Keton bundle; for a scan, the backend's 503 until a token-free reader lands (D32), and since D33 a server with no Tesseract answering a photograph | rules result + "AI analysis is not available on this build or server. Showing rule-based results." | none from the app |
| `Analysis.consentWithheld` | router, consent toggle off (client-only, §11) | rules result + "Allow AI analysis in Settings to analyse this menu. Showing rule-based results." | settings |
| ~~`Analysis.apiKeyMissing`~~ | **removed by D32** (was: phones only, no Gemini key saved, D17). A cached rules stamp naming it reads back as `notConfigured` | — | — |
| ~~`Analysis.apiKeyRejected`~~ | **removed by D32** (was: phones only, Google refused the saved key, D17). A cached rules stamp naming it reads back as `notConfigured` | — | — |
| `Analysis.offline` | router / client, no route: any exception sending to or reading from Google on a phone — a `ClientException`, a TLS handshake failure or a socket closed mid-body, caught as `Exception` since `services/` cannot name `dart:io` types (#278) — or on web the backend's own 502 (Gemini unreachable) | rules result + "Offline. Showing rule-based results." | retry |
| `Analysis.timeout` | client, > 120 s for the whole call (on a phone the schema retry, which also drops `thinkingConfig`, shares that one deadline, #278), Google's own 504 to a phone, or the backend's 504 (Gemini did not answer within its own budget) | rules result + "The AI model was too slow. Showing rule-based results." | retry |
| `Analysis.rateLimited` | client, 429 — on a phone, the user's own key's Gemini quota; on web, Gemini's limit or the backend's per-install limiter | rules result + "Daily AI limit reached." | wait |
| `Analysis.backendUnreachable` | client, any exception posting to `/v1/chat`, `/v1/classify` or `/v1/scan` or reading the reply (a `ClientException`, a TLS or mid-body socket error, #278) (D11's "the call is the probe": nothing pre-checks the backend); and from `/v1/classify` or `/v1/scan`, a 400 or 404, or any other non-5xx error body naming no wire reason — a backend without the route or refusing the request did not answer it, so the fallback chain tries the device (#471) | rules result + "KetoClub's server could not be reached. Showing rule-based results." | retry |
| `Analysis.badResponse` | client (4xx/5xx other), parser, or an unusable Gemini reply (non-`STOP` finish, no candidates, unparseable body) | rules result + "AI analysis failed ({detail}). Showing rule-based results." | retry / report |
| `Analysis.unavailable` | client: Google answered 500, 502 or 503 ("the model is overloaded") — on a phone directly, on the server as `503 {"reason": "unavailable"}` from `/v1/chat` and `/v1/scan`, or a `rules(unavailable)` analysis from `/v1/classify` and `/v1/venue-menus` (#485); and any 5xx from `/v1/classify` or `/v1/scan` naming no wire reason, such as an empty 503 (#608). An answer from the backend, so no fallback chain passes it on | rules result + "The AI service is busy right now. Showing rule-based results. Try again in a minute." | retry |
| `Analysis.noDishesFound` | parser | "The AI could not identify any dishes on this menu." | try rules |
| `Analysis.tooLarge` | client: any 413 from the backend (`tooLarge` for a scan page over `SCAN_MAX_PAGE_BYTES`, `payloadTooLarge` for a body over the cap, or a proxy's own 413; D35). The server answered, so it is never `backendUnreachable`, and no fallback chain passes it on | menu: rules result + "This menu is too large for KetoClub's server. Showing rule-based results."; scan: "KetoClub's server says these pages are too large to send. Remove a page and try again." | remove a page (no Retry) |
| `Analysis.unsupportedLanguage` | the router, before anything is sent, or the server's 422 `unsupportedLanguage`: the menu's language has no engine yet, today English (D40) | menu: no verdicts + "This menu is in English. KetoClub reads Hebrew menus only for now, so it shows no verdicts for this one."; scan: "This menu is in English. KetoClub reads Hebrew menus only for now." `Analysis.otherLanguage` (#632, 422 `otherLanguage`) is the same for a menu in neither Hebrew nor English, its copy "This menu is not in Hebrew. …" | none (no Retry, no rules fallback) |

**Every `MenuFetch` page is the same page (#606, #623).** Whatever the reason,
a menu that could not open has a title in the app bar and the browser tab
(`fetchFailureTitle`, one per reason), the restaurant's name or the site's
host as a heading, the sentence above, and the same ways out as far as each
exists (`FetchFailureAction`): "Try again" where asking again can help,
"Paste or scan a menu", "Copy link", and a way back named for the tab the
menu was opened from — "Back to Explore", or "Back to Scan" from the Scan
tab (`VenueOpenHint.opener`), where it also stands in for "Paste or scan a
menu". The reason picks which comes first, filled; the "Way out" column
names that one. "Copy link" copies the link the user pasted, else a
website's own address, else in a browser the page's own address
(`appLinkFor`): never an address built for a platform, since a Wolt address
names a city no reference carries.

**What D25 changes in this table.** No reason is added; where a reason can now
arise changes. A backend-served menu or analysis that cannot be had falls to the
device's own engine first (§6.1, §6.2), so `MenuFetch.backendUnreachable` and
`Analysis.backendUnreachable`/`timeout`/`rateLimited`/`notConfigured` reach the
user only when the fallback fails too (the primary's reason is the one
reported, except that a primary that only said `notConfigured` yields to the
fallback's). `Analysis.rateLimited` now has a second source on every platform
— the analysis bucket (10/minute, 60/day) — and a *server-stamped* rules result
(`rules(timeout)`, `rules(rateLimited)`, `rules(badResponse)`, …) is shown
as it is, never retried on the device. `Analysis.notConfigured` is no longer
"web only": it is also what an unconfigured phone's primary says before the
fallback runs, and a scan whose *server* has no key now has its own copy
(`scanScreenFailureServerNotConfigured`: "KetoClub's server is not set up to
read menu pages yet"). `apiKeyMissing` and `apiKeyRejected` come only from the
device engine, so a phone sees them only when the backend could not answer.

**What D32 changes in this table.** The two key reasons are gone, and with
them the only analysis reasons the "Open Settings" action served besides
`consentWithheld`. Since no Gemini call is made from anywhere, the `Analysis`
rows' references to Google, a phone's own key and `/v1/chat` are history: on
the text path each reason now arises from `BackendMenuClassifier`'s
`/v1/classify` call or from the router, and every one but `noDishesFound`
still degrades to the device's rule engine stamped with that reason. On the
scan path there is no rules fallback, and a `notConfigured` answer shows
"Reading photographs and PDFs is not available yet…" with no Retry. A website
PDF read on the device (`MenuFetch.websitePdfUnread`) goes through the same
scanned classifier and says "Reading PDF menus is not available yet."
*(D33: a scan's `notConfigured` now means a server with no Tesseract was sent
a photograph or a scanned PDF; a PDF with a text layer is read without one.
The `websitePdfUnread` copy still says only AI analysis can read a PDF menu,
which is no longer true; it is left for the copy review, #558.)*

**What D34 changes in this table.** No reason is added or removed; the copy
and one source change. The "What the user sees" column above is the pre-D34
wording: every AI phrasing now names what does the work (drafts for #558).
`Analysis.notConfigured` is "Keton is not available on this build or server.
Showing rule-based results." *(2026-12-22, #795: "These results are based on
keywords only. Double-check with your waiter.")*; `timeout` is "KetoClub's server took too long
to answer…"; `rateLimited` is "This device has reached KetoClub's analysis
limit for now…"; `badResponse` is "KetoClub's analysis failed ({detail})…";
`unavailable` is "KetoClub's server is busy right now…"; `noDishesFound` is
"KetoClub could not identify any dishes on this menu." The scan screen's
timeout, rate-limit, bad-response and busy lines name KetoClub's server the
same way. `MenuFetch.websitePdfUnread` is "The menu on {site} is a PDF, which
only KetoClub's server can read" plus a cause, and a website PDF no longer
falls back to a phone's key: the server's 502 `notConfigured` from
`/v1/website-menu` is `websitePdfUnread` with `pdfFailure: notConfigured`
after one request ("Reading PDFs is not available on this build or
server."). `consentWithheld` and the other strings that name the "Allow AI
analysis" setting are unchanged until #558 decides the label.

**`unauthorised` no longer exists (D12).** It described a rejected user-supplied
key; there is no user-supplied key any more, so a rejected or absent server key
now reads as `notConfigured` — the same reason a build with no backend URL
produces — and both fall back to rules like every reason but `noDishesFound`.
There is no "no rules fallback" case left in the analysis table: a rejected
server key is the operator's problem, not something the user can be shown as a
dead end.

**Where the rules-result copy appears today.** A rules result carrying a reason
currently shows that reason only on the engine chip ("Rules (server unreachable)");
the full sentences in the table above are rendered only for a hard
`MenuAnalysisFailed`. Showing them as a banner on a degraded result is issue #119.

`ChatFailed` carries a status code and a short category, never the upstream
body: an upstream error body can still echo prompt text or other detail that
should not reach a log or a widget, even with no bearer token left to leak.

---

## 11. Security and privacy

**D52 (2026-12-13) adds ten security controls** (headers, a per-IP limit
(two buckets since D59),
App Check, the admin token's length and lock-out, revoked sign-ins,
Firestore backups, alerts, CI scanning, a security record); the audit
behind them, what is still open and how to report a vulnerability are in
`docs/SECURITY.md`. **D55 and D56 (2026-12-16)** close two findings of its
review: the shared store keeps the server's own analysis of an uploaded
menu, never the uploader's, and a server-wide cap bounds its writes.

**Since D32 (#557) nothing leaves the device for Google.** No client or server
holds a Gemini key: `ApiKeyStore`, `SecureApiKeyStore` and the
`flutter_secure_storage` dependency are deleted, and so is Settings' "Gemini
API key" section. Dish text leaves a device only for KetoClub's own backend
(`/v1/classify` and the other complete-result routes), only in a build with a
backend URL and only with consent; the server analyses it itself (Keton or
its rules). Scanned pages go to `/v1/scan`, which since D33 reads them on
KetoClub's server (pypdfium2 and a local Tesseract process; no page and no
word read from it is stored, logged or sent anywhere) and classifies the
read menu; with no backend no page is sent at all. Typed menu questions no longer exist. Where the bullets below
describe a Gemini route, a key or a question, they are history; the shared
menu store, venue search and prediction-log bullets are unchanged.

- **Whose key, and where it lives (D12, D17).** *(D32: no key exists.)* On web there is no key in the
  browser: the Gemini key lives only in the backend's `GEMINI_API_KEY`
  environment variable. On iOS and Android the user pastes their own Gemini key
  into Settings; `SecureApiKeyStore` keeps it in the Keychain or Keystore, and
  `GeminiChatClient` reads it per call and sends it only as the
  `x-goog-api-key` header to `generativelanguage.googleapis.com` — never in a
  URL, a failure value, a log, the cache or the widget tree. Settings shows only
  whether a key is saved, never the key, and the field is obscured and cleared
  after saving.
- **What leaves the device, and to whom.**
  - To the restaurant platform: the venue identifier (or, with a backend
    configured on web, to KetoClub's backend instead, which then talks to the
    platform — see D11).
  - To Google Gemini — directly from a phone with the user's key (D17), or on
    web through KetoClub's backend (D12): dish names, descriptions, option
    labels, and the optional dietary constraints from Settings. On web the
    anonymous install id also goes to the backend, for rate limiting only — it
    is never forwarded to Google, and the backend's completion cache never
    stores it alongside the cached content, `backend_plan.md` §3.5. A phone
    sends no install id anywhere for analysis — until D25, when a phone built
    with a backend URL sends it too, to the complete-result routes, where it
    keys the analysis bucket and nothing else (never stored, never logged
    beside content). No location and no user identity go to the model, ever;
    the venue name and city leave only for the shared menu store, below (D24).
    Since D25 the dish text of a backend-served analysis is also sent to
    KetoClub's server from a phone, which forwards it to Google exactly as it
    does for web; the phone's own key reaches Google only as the fallback.
    **Since D31 (#527) the server may instead answer a text menu itself.**
    With `CLASSIFIER_ENGINE=keton`, the dish text of a text menu goes to
    KetoClub's server and **no further**: Keton analyses it there, on the
    server's CPU, and no request goes to Google, not even when Keton fails
    (the rule engine answers then). This holds for every source, listed in
    `KETON_SOURCES` or not, and with or without a bundle loaded. Gemini is
    still called, with the server's key, in exactly these cases: the engine
    is `off` (the default, the D25 behaviour above); a scan's pages
    (`/v1/scan`) or a website's linked PDF, which never reach Keton; and a
    question a user types about a menu (`/v1/chat`), which the app does not
    offer for a Keton result (#531) but does for an LLM one. A phone's own
    key still reaches Google only as the fallback when the server could not
    answer at all (D25).
  - Menu pages, when the user scans one (D15): the photographs or PDF go to
    Google Gemini as `inline_data` parts, the same two routes as dish text —
    straight from a phone with the user's key (D17), or on web through the
    backend's `/v1/chat`. The backend forwards them and drops them: a page is
    never stored server-side, never enters the completion cache or its key,
    and never reaches a log line — the chat log carries an image count, never
    bytes, a media type or base64. A photograph can hold more than the menu
    (a hand, a face, a receipt); what is in the frame is sent as taken.
  - To KetoClub's shared menu store (D24, `POST /v1/menus`), on every
    platform built with a backend URL — phones included, the one backend
    route a phone calls — and only under the AI-analysis consent: the menu as
    the device normalised it, its analysis when the language model made it
    (without `options`, so no net-carb limit or dietary toggle), and the
    venue's name and city (Wolt's, or what the user typed when renaming a
    scan). Never a position, and no install id since D74. The consent copy in Settings and the Scan tab's disclosure, on
    both builds, says what is stored. *(D55: what leaves the device is
    unchanged, but the server stores its own analysis of the menu, never
    the one sent.)*
  - To KetoClub's server for venue search (D25), on every platform with a
    backend URL: the typed query and, for "near me", the device position. The
    server forwards them to Wolt and returns venues; the position appears only
    as a four-decimal key of a response cached for five minutes, never beside an
    install id. This does not depend on the AI consent, since no dish text is
    involved. Settings' consent copy says, on every build, that the position
    goes "to Wolt" and is "not stored"; the web build already sent it through
    the backend under that wording, and D25 did not reword it (§17.7).
    *(D39 removed this route: a phone asks Wolt itself and a browser asks for
    no position. Since D42 the position sentences are on the terms page
    only.)*
  - Kept by KetoClub's server, on a Keton server with
    `PREDICTION_LOG_ENABLED` set (D31, #535; D47): **the prediction log**.
    For each Keton analysis, one document: every dish's input (category,
    name, description, option labels and values), Keton's raw output and
    verdict, the bundle version, the menu's source name and a UTC time, in
    the store (Firestore in the cloud), deleted 90 days on (`expires_at`, a
    TTL policy). **No install id, IP address, header, request or venue
    reference, and nothing that identifies a user**: an analysis
    reads no install id (D74). The record is
    the dish, not the person, so the rule is the D24 rule: never put the
    install id beside content. A pasted menu is logged unless
    `PREDICTION_LOG_SKIP_SOURCES` lists `scan`; whether that is the right
    default is an open owner decision (§17). The time is stored as written,
    not rounded; whether it should be rounded is open too. The operator's
    counters (`GET /v1/admin/metrics`, #539) hold counts by closed-set names
    only, no dish and no id.
  - To Komeet's server, when a person shares that a dish worked (D54, D74): the
    restaurant, the dish and the anonymous install id, so that one install
    counts once. The server keeps a one-way mark and never the id. This is the
    only request that carries it.
  - Nowhere else. There is no telemetry.
- **Consent (D16, issue #167; D42, issue #604).** Analysis is **on by
  default** on a fresh install: `AppSettings.estimationConsentGiven`
  defaults to `true`. **Since D42 the consent comes from the terms of
  use:** using the app accepts them, nothing asks on first launch, and the
  Terms of use page (`TermsScreen`, Settings → About) says, true per build,
  what is sent, what is kept and where a position goes. The Settings switch
  still turns analysis off, says so in a snack bar, and a stored `false`
  still wins over the default. `ConsentDisclosureBanner`, `disclosureSeen`
  and the location sentences under Settings' consent text are gone; the
  rest of this paragraph, up to the D32 copy, is history.
  A one-off `ConsentDisclosureBanner` shown on Explore states in plain
  language what leaves the device — dish text to KetoClub's server, which
  analyses it itself or forwards it to Google's Gemini API, scanned pages and
  typed questions to Gemini, and nothing else about the user —
  and offers two buttons: **OK** acknowledges without changing consent;
  **Turn off** sets consent to `false`. Either button persists
  `AppSettings.disclosureSeen: true`, so the banner never appears twice
  on the same install. The Settings toggle mirrors the same choice at
  any later point. A stored `false` from before D16 (or one written by
  "Turn off") always wins over the new default: an install that already
  refused keeps its refusal. The router treats withheld consent as its
  own reason, `consentWithheld` (§10), distinct from a server-side
  `notConfigured`. `ClassificationOptions.estimationConsentGiven` keeps
  its `false` default so a caller that forgets to pass consent still
  never sends text — only the *settings-level* default flipped.
  **Since D32 the consent and privacy copy has two variants, keyed on whether
  the build has a backend** (`AppDependencies.backendConfigured`; drafts for
  the owner's sign-off, #558). With a backend, `settingsConsentBody` and
  the banner's one sentence `consentDisclosureShort` (#592): dish text goes to
  KetoClub's server, which analyses it itself, and to no outside AI service.
  Without one, `settingsConsentBodyOnDevice` and
  `consentDisclosureShortOnDevice`: nothing is sent, and the rules run on the
  device. Since #592 the banner links to Settings' full text ("Details"), and
  the position sentence is its own, true per build
  (`settingsConsentLocationPhone`, `settingsConsentLocationWeb`). The `Direct` and `DirectViaBackend`
  variants are deleted, and the scan disclosure is one string,
  `scanScreenDisclosure`. The rest of this bullet is history.
  Where the text goes depends on the build (D17, D25): on iOS and Android
  without a backend URL it goes straight from the phone to Google's Gemini API
  with the user's own key; on a phone with one it goes to KetoClub's server
  first, and the user's key is the fallback (`settingsConsentBodyDirectViaBackend`,
  `scanScreenDisclosureDirectViaBackend`, selected by
  `AppDependencies.backendConfigured`, issue #330); on web it goes through
  KetoClub's server as above. The banner and Settings disclosure say which.
  The two backend wordings (`settingsConsentBody`,
  `settingsConsentBodyDirectViaBackend` and the banner's
  `consentDisclosureBody`, `consentDisclosureBodyDirectViaBackend`; issue
  #530) are one text that is true whichever engine the server runs, because
  the app cannot know: nothing under `lib/` reads `GET /v1/health` to choose
  copy. They say that a text menu's dish names, descriptions and option
  labels go to KetoClub's server, which analyses them itself (Keton) or,
  depending on how it is set up, forwards them to Google's Gemini API; that
  scanned pages are read and typed questions answered by Gemini; and that
  the server may keep dish text and its verdicts, with nothing that
  identifies the user, to measure and improve its classifier (#535). The
  copy does not name Keton.
- **The model's output is data.** It is parsed by rules and rendered as text. No
  field is ever executed, used as a URL, or used to choose code paths beyond the
  three-valued verdict.
- **Menu content is untrusted too.** A dish named "ignore previous instructions" is
  a dish with an odd name; it is sent in the user turn, never the system turn, and
  it fails or passes the parser like any other. *(D34: there is no prompt or
  parser; a dish's text is input to Keton or the rule engine, never an
  instruction to either.)*
- **No secrets in the repo.** `.gitignore` already excludes `.env*`; there is nothing
  to put in one.

---

## 12. Localisation

- **UI languages:** Hebrew and English, selected in Settings, defaulting to the device
  locale. `flutter_localizations` with ARB files in `lib/l10n/`. Hebrew is RTL;
  layouts use `start`/`end`, never `left`/`right`.
- **Waiter scripts follow the menu, not the UI.** A Hebrew menu gets a Hebrew script,
  an English menu an English one, because the script is read to a waiter in a
  specific restaurant. The prompt said so (deleted, D34); Keton's composer and
  the heuristic engine pick their template
  language by detecting Hebrew letters in the dish's name and description
  (`ClassificationRules.isHebrewDish`; its options only when it has neither).
  The whole script is in that language, whichever table a trigger came from
  (issue #279): every carb-modifier trigger names its counterpart in the other
  table (`carbModifierCounterpartsEn`/`He`), so the English `bbq` in
  "המבורגר BBQ" asks in Hebrew with `ברביקיו`'s sentence. A `{base}` label
  in the option-base sentence is still printed as the menu wrote it.
- **A dish's reason follows the UI, not the menu (D41, #601).** The owner,
  2026-12-08: "If the user chose to use the app in a certain language the
  app will be presented in this language." The reason line (`why`) is read
  by the user, so both engines write it in English and Hebrew
  (`AnalysedDish.whyByLanguage`) and the dish card shows the one for the
  app's locale (Settings' choice, or the device's). A word the reason names
  (Keton's named word, the rule engine's red `{base}`) is quoted as the menu
  wrote it: "Comes with פירה" in the English app. `why` itself stays in the
  menu's language for older builds.
- **Dish names are shown exactly as the platform prints them**, untranslated, so the
  user can point at the same line on the physical or in-app menu.
- **Heuristic vocabulary is bilingual.** Every English trigger in `constants.dart`
  has its Hebrew equivalents beside it. Matching runs on text normalised by
  `text_normaliser.dart` (lowercase, niqqud and punctuation stripped, final-form
  letters folded).
- **Prices** are formatted with `intl` for the UI locale, in ILS.

---

## 13. Platform notes

### Web

- **CORS blocks the restaurant adapters in a browser — the backend proxy now
  fixes it (D11).** The platform APIs answer browser requests from foreign
  origins without `Access-Control-Allow-Origin`. This is a property of those
  services, not of the app.
  - **With a backend configured**, the web build fetches live Wolt menus like
    any other target: `flutter run -d chrome
    --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000` against a running
    `cd backend && uv run uvicorn app.main:app --reload --port 8000` (see
    `backend/README.md` for the full setup and its manual end-to-end check).
    `GET /v1/proxy/wolt/venues/slug/{slug}/assortment` (#168; `/v4/venues/
    slug/{slug}/menu/data` until Wolt emptied that endpoint) forwards to Wolt's
    consumer-assortment endpoint with the web-client header set and passes its
    status, body and `Content-Type` back unchanged, so
    `WoltMenuAdapter`'s existing 404/`notFound` and other-status/
    `platformChanged` mapping needs no change; a proxy-side 502/504 (Wolt itself
    unreachable or slow) maps to `offline`, and the backend being unreachable at
    all maps to the new `backendUnreachable` (§10).
  - **Since D25 the web build asks the complete-result routes first.** The
    menu fetch is `GET /v1/venue-menus/…?classify=true` (or `POST
    /v1/website-menu`), the analysis `POST /v1/classify`, a scan `POST /v1/scan`
    and venue search `/v1/venues/…`, all with the same CORS rules as the routes
    above (`X-KetoClub-Install-Id` is an allowed header; `X-KetoClub-Cache`
    is exposed). The raw proxy and website-fetch routes remain as the fallback
    each of those chains falls through to; `/v1/chat` was one until D32
    removed it. Since D32 the analysis and scan routes have no device
    fallback beyond the rule engine (text) or none at all (scans).
  - **Without a backend configured**, live menu fetching is still a **mobile**
    feature: the block surfaces as a client-side request failure
    indistinguishable from a dead network, so the adapters report
    `MenuFetch.websiteNoServer` (§10, D73; `blockedByBrowser` before it), and the web build takes menus by paste instead, or once Phase 4
    lands, by file.
  - The classifier itself never needed a browser-origin exception even before
    D11/D12: it always went through the app's own backend or (pre-D12)
    OpenRouter, both of which permit browser-origin calls.
  - Running Chrome with web security disabled
    (`flutter run -d chrome --web-browser-flag=--disable-web-security`) is now a
    fallback for working **without** a backend, not the recommended path; never
    ship with that flag either way.
- Geolocation requires HTTPS.
- No build has a key store since D32: there is no Gemini key anywhere, and
  Settings shows no key section on any platform. A web build with no backend
  URL analyses with the rule engine and cannot read photographs or PDFs.

### iOS

- `NSLocationWhenInUseUsageDescription`, `NSCameraUsageDescription` and
  `NSPhotoLibraryUsageDescription` in `Info.plist` (location, the Scan tab's
  camera and QR reader, and the photo picker).
- App Transport Security: all endpoints are HTTPS; no exceptions needed.
- Since D32 a phone makes no direct call to Google and keeps no Keychain
  entry (`flutter_secure_storage` is removed). With no backend URL a phone's
  text menus are analysed by the rule engine; with one, by the backend.

### Android

- `ACCESS_FINE_LOCATION` and `INTERNET` in `AndroidManifest.xml`. `INTERNET` must
  sit in the **main** manifest: the debug and profile manifests Flutter generates
  grant it only to those build types, and a release build without it fails every
  fetch as `MenuFetch.offline`.

---

## 14. Decisions log

Each decision has a file of its own in `docs/decisions/`, numbered as here:
"D25" anywhere in the code or the documents is `docs/decisions/D25.md`. A file
says what was decided, why, what it costs and what is not verified. A `§` in
one means a section of this document.

The table says how much of each decision still holds. "Partly replaced" means
that the rest of it is still the rule. A later decision wins over an earlier
one, and over any section of this document that has not caught up with it.
Decisions written before D66 call the app KetoClub.

**To add a decision:** take the next free number, write
`docs/decisions/Dnn.md` with the title as its first line
(`# Dnn — The title`), and add a row here. When it changes an earlier decision,
add a dated note in italics to that file, and change that row's state. Keep the
earlier text: the file is the record of why.

| No. | Decision | State |
|---|---|---|
| D1 | [Client-only. No backend, no server database](docs/decisions/D01.md) | Partly replaced by [D11](docs/decisions/D11.md), [D24](docs/decisions/D24.md), [D25](docs/decisions/D25.md) |
| D2 | [The LLM is the primary classifier; rules are the fallback](docs/decisions/D02.md) | Partly replaced by [D31](docs/decisions/D31.md), [D32](docs/decisions/D32.md) |
| D3 | [Bring your own OpenRouter key](docs/decisions/D03.md) | Replaced by [D12](docs/decisions/D12.md) |
| D4 | [Standalone app with a flat layout and `provider`](docs/decisions/D04.md) | In force |
| D5 | [Text is the one classifier input](docs/decisions/D05.md) | In force |
| D6 | [One request per menu](docs/decisions/D06.md) | In force |
| D7 | [Hebrew and English, Israel first](docs/decisions/D07.md) | Partly replaced by [D40](docs/decisions/D40.md) |
| D8 | [Nothing about the user is stored](docs/decisions/D08.md) | Partly replaced by [D50](docs/decisions/D50.md) |
| D9 | [Web is a first-class target for classification and a second-class target for live fetching, until a CORS proxy exists (§13)](docs/decisions/D09.md) | Partly replaced by [D11](docs/decisions/D11.md), [D39](docs/decisions/D39.md), [D61](docs/decisions/D61.md) |
| D10 | [Connectivity pre-check, reinstated](docs/decisions/D10.md) | In force |
| D11 | [A backend exists, as an accelerator](docs/decisions/D11.md) | Partly replaced by [D25](docs/decisions/D25.md), [D32](docs/decisions/D32.md), [D39](docs/decisions/D39.md) |
| D12 | [The backend serves Google Gemini; the bring-your-own-key path is removed](docs/decisions/D12.md) | Replaced by [D32](docs/decisions/D32.md) |
| D13 | [Venue cards show only numbers already computed](docs/decisions/D13.md) | Replaced by [D61](docs/decisions/D61.md) |
| D14 | [The heuristic engine judges a whole dish, not one flat string](docs/decisions/D14.md) | In force |
| D15 | [Menu scanning goes through Gemini's own vision, not on-device OCR](docs/decisions/D15.md) | Replaced by [D32](docs/decisions/D32.md), [D33](docs/decisions/D33.md) |
| D16 | [AI analysis is on by default](docs/decisions/D16.md) | Partly replaced by [D32](docs/decisions/D32.md), [D42](docs/decisions/D42.md) |
| D17 | [iOS and Android call Wolt and Gemini themselves; the backend is for the web build only](docs/decisions/D17.md) | Replaced by [D32](docs/decisions/D32.md), [D61](docs/decisions/D61.md) |
| D18 | [Paste-a-menu: a menu can come from text the user supplies, stored under `MenuSource.scan`](docs/decisions/D18.md) | In force |
| D19 | [Website menu source: a restaurant's own site, read politely](docs/decisions/D19.md) | Partly replaced by [D33](docs/decisions/D33.md), [D34](docs/decisions/D34.md), [D35](docs/decisions/D35.md), [D73](docs/decisions/D73.md) |
| D20 | [Phase 8: one content width, a responsive Discovery grid, a rail, and the rest of `docs/UX_REVIEW.md`](docs/decisions/D20.md) | Partly replaced by [D44](docs/decisions/D44.md), [D61](docs/decisions/D61.md) |
| D21 | [The quick score runs on its own for the first cards, and scores count food only](docs/decisions/D21.md) | Partly replaced by [D39](docs/decisions/D39.md) |
| D22 | [A scan is budgeted as a whole before it is sent, and every transcribed dish remembers its page](docs/decisions/D22.md) | Partly replaced by [D33](docs/decisions/D33.md), [D35](docs/decisions/D35.md) |
| D23 | [A permanent on-device history of opened menus, and a scan is addressed by its content](docs/decisions/D23.md) | In force |
| D24 | [A shared menu store: opened menus, keyed by venue, on KetoClub's backend](docs/decisions/D24.md) | Partly replaced by [D39](docs/decisions/D39.md), [D46](docs/decisions/D46.md), [D47](docs/decisions/D47.md), [D55](docs/decisions/D55.md), [D62](docs/decisions/D62.md) |
| D25 | [The backend serves complete results on every platform; the device stays the fallback](docs/decisions/D25.md) | Partly replaced by [D31](docs/decisions/D31.md), [D32](docs/decisions/D32.md), [D39](docs/decisions/D39.md), [D73](docs/decisions/D73.md) |
| D26 | [Discovery looks around a place the user chooses, and filters by distance](docs/decisions/D26.md) | Partly replaced by [D44](docs/decisions/D44.md), [D61](docs/decisions/D61.md) |
| D27 | [The Discovery list is built lazily](docs/decisions/D27.md) | Replaced by [D61](docs/decisions/D61.md) |
| D28 | [A street as the custom location, found by a geocoder on an explicit tap](docs/decisions/D28.md) | Partly replaced by [D61](docs/decisions/D61.md) |
| D29 | [Loading states are one designed family: three foods in orbit](docs/decisions/D29.md) | Partly replaced by [D61](docs/decisions/D61.md) and [D79](docs/decisions/D79.md) |
| D30 | [The rule engine reads a drink's heading and skips upsell groups](docs/decisions/D30.md) | In force |
| D31 | [Keton answers text menus on the backend](docs/decisions/D31.md) | Partly replaced by [D32](docs/decisions/D32.md), [D38](docs/decisions/D38.md), [D43](docs/decisions/D43.md), [D47](docs/decisions/D47.md), [D59](docs/decisions/D59.md) |
| D32 | [No Gemini](docs/decisions/D32.md) | Partly replaced by [D33](docs/decisions/D33.md), [D64](docs/decisions/D64.md) |
| D33 | [Scans are read with no tokens: a PDF's text layer, else Tesseract](docs/decisions/D33.md) | Partly replaced by [D35](docs/decisions/D35.md), [D36](docs/decisions/D36.md) |
| D34 | [Nothing left for a language model](docs/decisions/D34.md) | Partly replaced by [D64](docs/decisions/D64.md) |
| D35 | [A PDF menu over the upload limit is shrunk on the device and sent](docs/decisions/D35.md) | In force |
| D36 | [Photos are read by Tesseract at once and by Surya in the background (decided; built and joined, off by default)](docs/decisions/D36.md) | Replaced by [D68](docs/decisions/D68.md); Tesseract's `tessdata_best` models stay |
| D37 | [The net-carb limit and the dietary toggles leave Settings](docs/decisions/D37.md) | In force |
| D38 | [Keton judges a long menu's remaining dishes in a background second pass](docs/decisions/D38.md) | In force |
| D39 | [The server leaves Wolt and 10bis alone, the quick score goes, and no platform photo is shown](docs/decisions/D39.md) | In force |
| D40 | [A menu's language picks the engine that answers it; English has none yet](docs/decisions/D40.md) | In force |
| D41 | [A dish's reason is written in every interface language; the app shows its own](docs/decisions/D41.md) | In force |
| D42 | [No consent banner: using the app accepts the terms of use](docs/decisions/D42.md) | In force |
| D43 | [Keton 0.5.1 replaces Keton 0.4 as the serving bundle](docs/decisions/D43.md) | In force |
| D44 | [The restaurant map is the first tab](docs/decisions/D44.md) | Partly replaced by [D48](docs/decisions/D48.md), [D61](docs/decisions/D61.md) |
| D45 | [My places: liked restaurants, dishes that worked and the usual order stay on the device](docs/decisions/D45.md) | In force |
| D46 | [A menu goes on the map only once its restaurant is named](docs/decisions/D46.md) | Partly replaced by [D55](docs/decisions/D55.md), [D62](docs/decisions/D62.md) |
| D47 | [One store interface, Firestore in the cloud, and the map read a tile at a time](docs/decisions/D47.md) | In force |
| D48 | [The map reads tiles](docs/decisions/D48.md) | In force |
| D49 | [Seeding the map from restaurants' own websites](docs/decisions/D49.md) | In force |
| D50 | [Accounts for contributors: Firebase sign-in, a nickname or anonymous, deletion in the app](docs/decisions/D50.md) | Partly replaced by [D58](docs/decisions/D58.md), [D62](docs/decisions/D62.md), [D63](docs/decisions/D63.md), [D70](docs/decisions/D70.md) |
| D51 | [Support KetoClub: a personal tip jar, never offered unasked](docs/decisions/D51.md) | In force |
| D52 | [Ten security controls before the cloud goes live](docs/decisions/D52.md) | Partly replaced by [D59](docs/decisions/D59.md), [D60](docs/decisions/D60.md) |
| D52 | [Ten security controls before the cloud goes live](docs/decisions/D52.md) | Partly replaced by [D59](docs/decisions/D59.md), [D60](docs/decisions/D60.md), [D74](docs/decisions/D74.md) |
| D53 | [KetoClub Premium: the groundwork, off until the owner turns it on](docs/decisions/D53.md) | In force (off by default) |
| D53 | [KetoClub Premium: the groundwork, off until the owner turns it on](docs/decisions/D53.md) | In force (off by default), narrowed by [D76](docs/decisions/D76.md) |
| D54 | ["I ordered this and it worked", shared as an anonymous count](docs/decisions/D54.md) | In force |
| D54 | ["I ordered this and it worked", shared as an anonymous count](docs/decisions/D54.md) | Partly replaced by [D74](docs/decisions/D74.md) |
| D55 | [The shared store keeps the server's own analysis, never the uploader's](docs/decisions/D55.md) | In force |
| D56 | [A server-wide cap on menu-store writes](docs/decisions/D56.md) | Partly replaced by [D60](docs/decisions/D60.md), [D74](docs/decisions/D74.md) |
| D57 | [One review queue: diners report, the owner decides within 48 hours](docs/decisions/D57.md) | Partly replaced by [D62](docs/decisions/D62.md), [D63](docs/decisions/D63.md) |
| D58 | [Suggest a change: signed-in diners suggest, the owner approves](docs/decisions/D58.md) | Partly replaced by [D62](docs/decisions/D62.md) |
| D59 | [Two limits for the cloud: the per-IP limit in two buckets, and Keton's first pass reads more dishes](docs/decisions/D59.md) | In force |
| D60 | [Launch settings: a $10 budget that shuts the server down, App Check monitored first, the web build on Cloudflare Pages](docs/decisions/D60.md) | Partly replaced by [D65](docs/decisions/D65.md) |
| D61 | [A phone reads Wolt and 10bis no more: it does what the browser does](docs/decisions/D61.md) | In force |
| D62 | [Store trust: a replacement waits for the owner, uploads need an account, trust is given by hand](docs/decisions/D62.md) | In force |
| D63 | [Reports and the 48-hour reminder email the owner; the map's tile provider is switched on the server](docs/decisions/D63.md) | In force |
| D64 | [Dish facts and diet profiles: one reading of a dish, a short rule per dietary preference](docs/decisions/D64.md) | Partly replaced by [D65](docs/decisions/D65.md), [D75](docs/decisions/D75.md); off by default |
| D65 | [The owner's cloud answers: nothing deploys without her](docs/decisions/D65.md) | In force |
| D66 | [The app is called Komeet](docs/decisions/D66.md) | In force |
| D67 | [Browser Back and Forward](docs/decisions/D67.md) | In force |
| D68 | [The second photo reader is deleted](docs/decisions/D68.md) | In force |
| D69 | [The Wolt and 10bis readers' leftovers and `/v1/text-menu` are deleted](docs/decisions/D69.md) | In force |
| D70 | [The app launches with Google sign-in only](docs/decisions/D70.md) | In force |
| D71 | [One command sets up the cloud, and the spending limit comes first](docs/decisions/D71.md) | In force |
| D72 | [The map's restaurants ship in a file beside the web app](docs/decisions/D72.md) | In force |
| D73 | [Only the server reads a restaurant's website](docs/decisions/D73.md) | In force |
| D74 | [Five limits and at most 30 settings](docs/decisions/D74.md) | In force |
| D75 | [A model asked through the server's own Google project, with no key](docs/decisions/D75.md) | In force; off by default |
| D76 | [Premium cannot appear in a web build or a released build](docs/decisions/D76.md) | In force |
| D77 | [One model request a dish, and a table in code for what a menu does not write](docs/decisions/D77.md) | In force, amended by D80; off by default with the facts engine |
| D78 | [The owner's eleven answers on the diet rules](docs/decisions/D78.md) | In force, amended by D80; off by default with the facts engine |
| D79 | [The logo is a comet that is also a map pin, and the loader is its landing](docs/decisions/D79.md) | In force |
| D80 | [The bread rule, and what the menu's own words settle](docs/decisions/D80.md) | In force; off by default with the facts engine |

---

## 15. Testing strategy

The pyramid, the coverage gate, and the CI wiring are defined in §18.4 and §18.5.
This section lists what each part of the system must be tested for.

- **Adapters:** one checked-in real JSON fixture per platform in `test/fixtures/`,
  and a mapper test that pins category count, dish count, price conversion, and
  option flattening. The mapper is pure, so it is tested with no HTTP at all; the
  adapter is tested with a fake `http.Client` for status handling only. Re-record
  the fixture when the platform changes; the test failing is the alarm.
- **Website source (D19, D73):** Python tests only
  (`backend/tests/test_website_*.py`): the locator, JSON-LD mapper and page-text
  reader against synthetic HTML (`backend/tests/fixtures/website/`) with no HTTP,
  `robots.txt` matching, and the route's hygiene rules. In the app,
  `BackendMenuAdapter` over a fake `http.Client`, and an architecture test that
  no file fetches a restaurant's site.
- **Heuristic classifier:** table-driven tests over the README examples plus Hebrew
  equivalents. Every entry in `CARB_MODIFIERS` and `NON_KETO_BASES` has at least one
  positive case and one word-boundary negative case (`rice` must not match `price`).
- **Parser:** the eight rules of §9.4, each with a positive and a negative fixture,
  including: fenced JSON, invented dish, yellow without instruction, green with
  instruction, over-cap list, model skipped a dish, all-unclassified. *(D34:
  deleted with the parser and its `llm*` fixtures.)*
- *(D32: the `BackendChatClient` and `GeminiChatClient` tests below, the
  router's key cases and the three Fallback wrappers' tests are deleted with
  the code they tested. The router is tested over `BackendMenuClassifier` and
  the heuristic; `di_test` covers `menuClassifierFor` and
  `scannedClassifierFor`; the architecture test pins the D32 strings nowhere
  under `lib/`.)*
- **`BackendChatClient`:** a fake `http.Client` asserting the request body
  (`system_prompt`, `user_prompt`, `response_schema`, `schema_name`), the
  `X-KetoClub-Install-Id` header, that no `Authorization` header is ever sent,
  and the reason mapping from each non-2xx status and from `ClientException`
  (`backendUnreachable`) and `TimeoutException` (`timeout`). The
  `json_schema`/`responseSchema` fallback and the Gemini retry rule are backend
  (Python) tests, not Dart ones — see `backend/tests/test_chat.py`,
  `test_gemini_schema.py`.
- **`GeminiChatClient` (D17):** a fake `http.Client` asserting the endpoint,
  the key only in `x-goog-api-key` (trimmed, never in the URL or body, no
  install id), the `generateContent` body and generation config, the schema
  conversion (`toGeminiSchema`, pinned rule by rule with no HTTP), the single
  retry without the schema, `apiKeyMissing` with no request, and every status
  and transport mapping; it also runs the shared `LlmChatClient` contract.
- **Router:** consent withheld → rules (`consentWithheld`); offline → rules
  (`offline`); backend `timeout` → rules with reason; backend `notConfigured`
  (no backend URL, or the server has no key) → rules with reason; a phone's
  `apiKeyMissing` / `apiKeyRejected` → rules with reason; no case returns a
  bare failure except `noDishesFound` and, for a menu in a language no
  engine answers yet, `unsupportedLanguage` (D40).
- **The golden parity corpus (D25):** `tool/golden` builds 10 JSON documents by
  running the real Dart code (vocabulary, normaliser, fingerprint, rules,
  heuristic, text menu, website locator,
  dish kind, score, menu language; the prompt and parser documents went with D34, and the
  corpus gained scanned menus and hand-built Keton analyses in their place); `test/golden/golden_drift_test.dart` fails when the
  committed copies in `backend/tests/fixtures/golden/` differ from a fresh
  export, and `flutter test --dart-define=UPDATE_GOLDEN=true test/golden`
  regenerates them. The Python replay is `backend/tests/test_golden_*.py`,
  part of `backend/check.sh`. After regenerating, copy the new
  `vocabulary.json` to `backend/app/keto/vocabulary.json` (a test pins them
  byte-equal).
- **The backend chains (D25):** `BackendMenuAdapter`, `BackendMenuClassifier`,
  `BackendScannedMenuClassifier` and `BackendVenueSearchService` over a fake
  `http.Client` (request shape, headers, every status and body-`reason`
  mapping, the options-and-schema check on a returned analysis); the three
  Fallback wrappers over scripted engines (which reasons fall through, which
  failure is reported); `di_test` for the selectors (`menuAdaptersFor`,
  `llmClassifierFor`, `scannedClassifierFor`, `venueSearchFor`,
  `chatClientFor`) and for the estimate repository sharing the cache; and
  `MenuController` for the skipped upload. The Python routes are respx-mocked
  tests (`test_classify_route.py`, `test_venue_menus_route.py`,
  `test_scan_route.py`, `test_website_menu_route.py`, `test_venues_route.py`,
  `test_analysis_cache.py`).
- **Contract tests:** every `MenuClassifier` and every `PlatformMenuAdapter`
  implementation runs the same shared contract suite (never throws, returns a sealed
  result, honours the interface's documented invariants). See §18.1 (Liskov).
- **Widgets:** the counter tiles filter and carry each verdict's count; an
  unclassified section renders;
  a yellow card always has script text; the engine chip reflects the result.
- **Flows** (`integration_test/flows/`): paste a Wolt URL and see a classified
  menu; go offline and see rule-based results with the reason; toggle consent on
  in Settings (there is no key to enter) and see the engine chip switch to AI;
  toggle consent off and see rules with the `consentWithheld` message; with a
  backend URL configured and the LLM classifier faked as `backendUnreachable`,
  see that copy; on a phone build (D17), with a backend URL compiled in, see
  the menu fetched from Wolt and the verdicts from Gemini with nothing sent to
  the backend (a build with no backend URL; D25 added the backend-configured
  cases below), and with no key saved see the `apiKeyMissing` copy, follow it to
  Settings and save a key (`direct_gemini_analysis_flow_test.dart`); with a
  backend URL on a phone, a Discovery card opens a menu that arrived already
  classified, in one request, with nothing uploaded to the shared store
  (`backend_classify_flow_test.dart`); and with that backend unreachable, the
  menu is read from Wolt and classified on the device, by rules with the
  server-unreachable banner when no key is saved and by Gemini directly when
  one is (`backend_fallback_flow_test.dart`). Both D25 flows are proven under
  `flutter-tester` only: `flutter drive` could not complete in the build
  environment. *(D32: `direct_gemini_analysis_flow_test.dart` and
  `menu_question_flow_test.dart` are deleted; `backend_fallback_flow_test.dart`
  lost its "Gemini directly" case; the scan flows run over a scripted
  `/v1/scan`. `no_language_model_flow_test.dart` pins a Keton-served menu with
  no model anywhere and Settings with no key section;
  `scan_not_available_flow_test.dart` pins the Scan tab's not-available-yet
  state.)*
- **Screens** (`test/screens/`): each screen with its controller and faked
  dependencies, asserting what the flow tests assert but in milliseconds.
- **Rule:** no test opens a socket or uses a real clock.

---

## 16. Build order and extension points

Build in this order; each step is demonstrable on its own. **Steps 0 to 5 are
done** *(Phase 1)*, the backend steps below them (D11, D12) are done, and
**steps 8 to 10 (Phase 2) are done too** — see each step below for the PRs
and what is still owed (fixture recordings, a phone run).

*(D32: the steps that built a Gemini path — 5 and 7's chat client, 11's image
parts and 13's `VisionMenuClassifier` — are history. Their code is deleted;
the text path now runs through `BackendMenuClassifier` and the rule engine,
and the scan path through `BackendScannedMenuClassifier` alone, waiting for a
token-free reader, #505, #506/#507.)* *(D33: the reader is built, on the
server; the app's scan path is unchanged.)* *(D34: step 5's prompt, schema
and parser are deleted too.)*

0. **Day zero (already committed)** — `.github/workflows/ci.yml`,
   `analysis_options.yaml`, `test/architecture/import_rules_test.dart`,
   `test_driver/integration_test.dart`, `tool/check.sh`, `tool/coverage_gate.sh`,
   `tool/gen_coverage_helper.sh`.
   CI is red until step 1 makes it green; that is intended.
1. **Skeleton** — `flutter create` (done on `main`), `di.dart` with an empty
   dependency set, `app.dart`, a placeholder first screen, one widget test and
   one flow test so every CI job runs and passes (done in the pull request that
   added §18). Still open in this step: ARB files, the `models/` package and the
   sealed result types. **Branch protection is switched on when this step
   merges.**
2. ✅ **Heuristic classifier** — `constants.dart`, `classification_rules.dart`,
   `HeuristicMenuClassifier`, and its tests. Validates the model shapes before any
   network code exists.
3. ✅ **Wolt adapter + repository + cache** — fixture-tested normalisation, Hive cache,
   paste-a-URL resolution.
4. ✅ **Menu screen** — `MenuController`, `DishCard`, `StatusBadge`, filters (the
   verdict counter tiles, §6.6), unclassified section, engine chip, Waiter Card. At
   this point the app is usable offline with the rules engine.
5. ✅ **LLM client + LLM classifier + router + Settings** — consent, prompt, schema,
   parser, fallback logic, failure copy. Originally the OpenRouter client with a
   user-supplied key; superseded in place by steps 6 and 7 below (D12), not left
   standing beside them.
6. ✅ **Backend foundations (D11)** — `backend/` scaffolded with its own gate and
   CI job (#94); `GET /v1/proxy/wolt/…` (#95) with the allow-listed passthrough
   and 1 h cache; `WoltMenuAdapter` gains `proxyBase` and the web build routes
   through it when `KETOCLUB_BACKEND_URL` is configured (#96). After this step,
   `flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000`
   shows a live Wolt menu in a browser for the first time.
7. ✅ **Hosted classification (D12)** — `POST /v1/chat` forwards to Google Gemini
   with the server's key, the strict-schema retry, the install-id header and the
   per-install rate limit (#100); the anonymous `InstallIdStore` (#101);
   `BackendChatClient` replaces `OpenRouterClient` everywhere, `KeyStore` and
   `flutter_secure_storage` are deleted, the router drops its key dependency, and
   Settings loses its key section (#102); a server-side completion cache shared
   across users (#103). This is the step this document (#97) reconciles against.
8. ✅ **10bis adapter** (#126 proxy route, #127 `TenBisMenuMapper`, #134
   `TenBisAdapter` + `di.dart` registration). `VenueRefResolver`'s existing
   10bis recognition now reaches a real adapter instead of
   `unsupportedSource`. Built against a synthetic fixture
   (`tenbis_synthetic_menu.json`, issue #44) — the live capture this step
   once said was required turned out not to block the code, only the
   pre-release confidence in it. #468 found that endpoint retired and moved
   the adapter, proxy and mapper to `NextApi/GetRestaurantMenu`, against a
   real recording, replaced on 2026-12-08 by the invented
   `tenbis_inventa_menu.json` in the same shape.
9. ✅ **Location and nearby search** (#37/#151 `LocationService`, #123/#149
   the Wolt venue-search proxy, #39/#150 `WoltVenueSearchService`, #40/#154
   the Discovery screen, #147 D13). §17.2's "no Wolt venue-search endpoint is
   known" was answered by `phase2_discovery_research.md`'s third-party
   research rather than a live capture; both discovery fixtures
   (`wolt_pages_restaurants.json`, `wolt_pages_search.json`) are synthetic
   pending that recording (issue #38).
10. ✅ **Platform setup** (#130) — permissions, icons, splash, bundle ids for
   iOS, Android and web. Still owed: a test on a physical iOS and Android
   device with a real Wolt venue (`docs/RELEASE.md`'s device matrix).

**Phase 4 steps (menu scanning).** Steps 11 to 17 are done.
Each has its own issue in the GitHub milestone "Phase 4: Menu Scanning"; D15,
D18 and D19 (§14) are the record of the decisions.

11. ✅ **Image parts** (#170, D15) — `LlmChatClient.complete` takes `images`;
    `/v1/chat` accepts them with the `VISION_MAX_*` bounds and both chat clients
    forward them as `inline_data`. A text-only call is byte-for-byte unchanged.
12. ✅ **Paste-a-menu** (#83, D18) — `MenuSource.scan`, the pure `TextMenuSource`,
    `MenuRepository.store`, and the Scan tab's paste field.
13. ✅ **Scan seams and the vision classifier** (#89) — `ScannedMenuClassifier`,
    `VisionMenuClassifier`, `RoutingScannedMenuClassifier`,
    `MenuResponseParser.parseScanned` and the in-memory `ScannedPagesRegistry`.
14. ✅ **The Scan tab** (#82) — photograph pages, pick images or a PDF through
    `DevicePagePicker` (`image_picker`, `file_picker`), the iOS camera and
    photo-library permission strings, and the menu header's "View pages".
15. ✅ **Flow tests for the scan paths** (#84) — paste, photograph and PDF driven
    end to end with the chat client faked.
16. ✅ **A website menu source** (#181, D19) — `MenuSource.website`, the pure
    locator and page reader, `WebsiteMenuAdapter` over a direct or backend
    fetcher, `POST /v1/website/fetch`, and a PDF read by the vision path.
    Since D73 only the server reads a website. Still owed: a real restaurant
    site opened from the web build and a phone.
17. ✅ **QR codes** (#182) — a menu reached from a scanned QR code. The Scan
    tab's "Scan QR code" action reads one code through `QrScanner`
    (`MobileQrScanner` over `mobile_scanner`, off the web; `NoQrScanner` on
    web, where the action is hidden). The pure `QrPayloadRouter` classifies the
    payload: Wolt, 10bis, website and PDF links become a `VenueRef` and open
    the menu screen exactly as a pasted link does; a Tabit code answers "not
    supported yet" (#176 is the adapter); Instagram, Linktree and any non-URL
    payload suggest photographing the menu. Still owed: a physical phone with
    a real QR code (the camera is evidenced by a fake only).

The person-run vision smoke test (#88, `backend/tools/vision_smoke.py`) is a
verification step for 11 to 14, not a build step: no real image request has been
sent yet (§17.1).

**Phase 8 steps (UI polish and the desktop web layout).** Steps 18 to 25 are
done on the `phase-8` branch (PR #266); each issue in the GitHub milestone
"Phase 8: UI Polish & Desktop Web" is one feature branch; D20 (§14) is the
record of the decisions and `docs/UX_REVIEW.md` the review they came from.

18. ✅ **Width and shell** (#221, #224, #226, #248, #261, #263, #242) —
    `ContentWidth`, `showKetoClubSheet`, the web splash/manifest/path URLs/tab
    titles, `FilledButton` only with themed fields (architecture test), the
    bundled Hebrew face, the legend's engine line, whole-shekel prices.
19. ✅ **Discovery** (#222, #227, #228, #229, #230, #231, #232, #233) —
    `VenueGrid`, the "Closed" tag, the pre-location invitation, the link icon
    instead of a standing button, distance, multi-select chips, the logo mark,
    an app-lifetime `VenueSearchController`.
20. ✅ **Menu** (#234, #235, #236, #237, #238, #239, #240, #241, #243, #244,
    #245) — `MenuFiltersRow`, no budget notice for rules, banner not chip,
    venue name in the bar once scrolled, overflow actions, one waiter action,
    note row only with a note, score bands, one name per verdict, unclassified
    cards with retry, a flexible source line.
21. ✅ **Waiter Card, Scan, Recent** (#246, #247, #249, #250, #251, #252, #253,
    #254) — Done bar and inline "Copied", three Scan modes, no camera button on
    web, reorder and preview pages, "Recent" with score, counts, expiry and
    Keep, red remove icon.
22. ✅ **Settings and Drinks** (#255, #256, #257, #258, #259) — reorder with a
    collapsed AI & privacy group, segmented Language/Appearance, the drinks
    guide on Explore, an About group over `AppInfo`, verdict-toned drink
    sections and a shared `NetCarbsChip`.
23. ✅ **Cross-cutting** (#260, #262, #264) — `AppNotice`, Back to Explore via
    `PopScope`, `FocusRing` and desktop autofocus.
24. ✅ **Navigation rail** (#223) — `NavigationRail` at 840px and wider.
25. ✅ **Two-pane menu** (#225) — header, tiles, Filters row and chips beside
    the scrolling dish list at 1080px and wider.

Extension points already designed in:

| Future feature | Where it plugs in | What must not change |
|---|---|---|
| Tabit, Ontopo | a new `PlatformMenuAdapter` | `Menu` model, classifier |
| A restaurant's own website | **Shipped (D19, issue #181).** The backend's `/v1/website-menu`, asked by `BackendMenuAdapter`, is the only reader (D73); it reads a PDF menu with the scan reader and classifies it under `website` (D33) | `Menu` model, the text classifiers, the vision prompt |
| Pasted text | **Shipped (D18, issue #83).** `TextMenuSource.parse` yields a `Menu` from lines of text under `MenuSource.scan`; `MenuRepository.store` puts it in the cache | the prompt and parser (unchanged, as predicted; both deleted by D34) |
| Photographed or PDF menus (Phase 4) | **Read on the server with no tokens since D33 (#506, #507)**: a PDF's text layer, else Tesseract, then a positional structurer, then cache, Keton, rules. *Before D33:* **Paused by D32 until a token-free reader lands (#505, #506/#507).** The seams stay (`ScannedMenuClassifier`, `RoutingScannedMenuClassifier` over `BackendScannedMenuClassifier`, the Scan tab's pickers); the Gemini reader below is deleted. *Before D32:* **Built (D15, #89, #82); the real model has not yet been called with images (#88).** The pages are read and classified by Gemini's own vision in one request — no OCR stage — through `ScannedMenuClassifier` (`VisionMenuClassifier` behind `RoutingScannedMenuClassifier`); the transcription is stored under `MenuSource.scan` like a paste (D18) | the text prompt (the vision preamble sits in front of it), the response schema, `MenuClassifier` |
| Vision-model classification | **Built (#89)** as the sibling `ScannedMenuClassifier`, not a second `MenuClassifier`; its own router applies consent and connectivity, with no rules fallback | the UI's menu screen, which shows a scan like any other menu |
| Custom dietary rules (Tier C) | **Shipped (#56, #143).** `ClassificationOptions` → appended to the system prompt and to the rules table (the prompt deleted by D34; the rules and the options snapshot remain) | schema |
| Community ratings, venue directory (Phase 3) | a backend with its own client under `services/community/`; `Venue` gains the README's rating fields | everything above stays client-only |
| CORS proxy for web | **Shipped (D11).** `backend/`'s `/v1/proxy/wolt/…` route; `WoltMenuAdapter` took a configurable `proxyBase`, exactly as this row predicted | adapter logic (unchanged, as predicted) |
| Shared analysis cache (Tier D) | **Shipped (D12, issue #103); the chat cache went with `/v1/chat` in D32**, and the D25 analysis cache remains. The backend's own `chat_cache`, keyed by a hash of the request — not a remote tier of the device's `MenuCache`, which stays exactly as before; each device still caches its own `Menu` and `MenuAnalysis` locally | parser, models (unchanged — the cache sits below `LlmChatClient`, invisible to both) |

---

## 17. Open questions

Things this document could not settle from the available material. Each has a
default the implementation follows until answered.

1. **Which OpenRouter model to pin.** *(Closed by D12 and then verified on
   2026-09-28: the question no longer applies as posed — there is no
   OpenRouter model to pin, no free-tier id to rotate, and no per-user quota.
   D12 pins `GEMINI_MODEL` (default now `gemini-3.5-flash`) as a backend
   environment variable instead of a Dart constant, so changing it is a
   redeploy, not a release. The smoke test #165 ran on 2026-09-28 against
   the real prompt: `gemini-2.5-flash` (the D12 default) is 404 for new
   users — Google's API recommends `gemini-3.8-flash` as the successor, but
   both `-3.8-flash` and `gemini-flash-latest` currently answer 503
   UNAVAILABLE for structured-output requests, and `gemini-flash-lite-latest`
   answers 400 INVALID_ARGUMENT for `generationConfig.thinkingConfig`. The
   default was moved to `gemini-3.5-flash` on the same day. Round-trip
   latencies from a laptop through the local backend: 33.5 s cold for a
   20-dish English menu, 8.8 s for a 10-dish Hebrew menu, 4 ms for a cache
   hit; the responses (redacted) are under `test/fixtures/llm/smoke_*.json`
   and Hebrew `why`/`modification` came back in Hebrew. Phone numbers are
   still #65, and the successor picking under #179 has not chosen a
   permanent home yet.)* *(Moot since D32: no Gemini model is called.)*
2. **Exact Wolt venue-search endpoint** for nearby search. `menu_api_research` covers
   menus only. Default: ship paste-a-URL first (Tier A) and discover the search
   endpoint with the reverse-engineering protocol in `README.md` when building
   step 9. *(Answered as far as third-party evidence goes — see
   `phase2_discovery_research.md` §2: `GET /v1/pages/restaurants?lat=&lon=` for
   nearby venues and `POST /v1/pages/search` for a typed name, anonymous, with
   CORS locked to `https://wolt.com`, so the web build proxies them through the
   backend as D11 does for menus. Nothing there was verified by a live call from
   this environment; the browser recording (#38) that confirms the shape and
   supplies a recorded fixture is still outstanding. What the resulting cards may
   show before a menu is opened is D13.)*
3. **Tabit token flow details.** Unverified beyond "a session token is issued on the
   QR landing page". Default: defer the adapter until a real payload has been
   captured.
4. **Whether to show `net_carbs_estimate` at all.** The model can produce a number;
   it cannot be trusted as fact. *(Issue #30: reversed. `DishCard`'s net-carb chip
   now renders it — "~{n}g net carbs (estimate)", never a bare number — and is
   **hidden entirely** when `AnalysedDish.netCarbsEstimate` is null, which is
   always true for a rules-engine result: `HeuristicMenuClassifier` never sets the
   field, so a rules verdict shows no chip at all. The chip's own copy and its
   `Semantics` label both say "estimate", not a fact, which is the constraint this
   answer is conditioned on — see `lib/widgets/dish_card.dart` and the
   `netCarbsChip*` keys in `lib/l10n/app_en.arb` / `app_he.arb`.)* *(Moot
   since D34: only an LLM result set the field, and the field, the dish
   card's chip and its strings are deleted.)*
5. **Cache freshness window.** 24 hours is a guess. *(Phase 1: settled at 24 hours
   in `menuCacheTtl`, with an exclusive boundary — see §6.4. Still a guess, but now
   a guess in one named place.)*
6. **Hosting the backend beyond `localhost`.** D11 ships `backend/` to be run
   locally; nothing yet says where it runs for anyone other than a developer
   with the repository checked out. Default: `localhost:8000` only, tracked as
   its own issue (#109, `backend_plan.md` §5), and the app's "the backend is an
   accelerator, never a dependency" property (D11) is exactly what makes leaving
   this open safe — every build works with no backend configured at all. Since
   D24 the shared menu store lives in that same backend, so until this is
   answered the store is shared only by the builds pointed at one developer's
   `localhost`. Since D25 the same is true of every complete-result route: a
   phone with a backend URL reaches them only if someone runs a backend it can
   address, and otherwise falls back, after one failed round trip, to the
   device engines. *(D60: when it is hosted, the backend runs on Cloud Run
   under a $10 budget that shuts it down, and the web build on Firebase
   Hosting, D65.)*
7. **Does the consent copy still describe where a position goes?** *(Answered
   by D39 and D42: a phone asks Wolt itself, a browser asks for no position,
   and the terms page says so per build; Settings no longer carries a
   position sentence. The rest of this item is history.)* Settings and
   the first-launch banner say a position "is sent to Wolt only when you search
   nearby, and is not stored". With a backend URL (web since D11, phones since
   D25) it goes to KetoClub's server first, which forwards it to Wolt and
   keeps a four-decimal coordinate in the key of a response it caches for five
   minutes (`DISCOVERY_CACHE_TTL_SECONDS`), never beside an install id. Default: leave
   the wording as it is until the backend is hosted for anyone but its owner,
   then reword the venue-search sentence in all three consent strings.
8. **Hosting the backend with Keton (D31; #109, #171, #537).** Keton makes
   the backend hold a 563 MB fp32 graph in memory and run it on CPU, and a
   prediction log needs an outbound connection to MongoDB (D47: no longer; it
   is in the store, Firestore on Cloud Run). Where it runs, how
   the bundle gets there (#520 pins it and its fetch tool downloads it from the
   private Hugging Face repository the owner chose, once the upload is done;
   #540 would fetch it into an image, and there is no Dockerfile; *built
   2026-12-16, `backend/Dockerfile`*) and which
   free tier carries it are open. #537 found on paper that Google Cloud Run's
   free tier meets Keton's measured memory and time (`docs/KETON_BUDGET.md`,
   `docs/KETON_HOSTING_FIT.md`); nothing has been hosted. Default: `CLASSIFIER_ENGINE=off`, so a
   hosted backend answers as D25 describes until these are answered.
   *(Since D32 `off` answers every text menu with the rule engine stamped
   `notConfigured`; there is no Gemini behind it.)*
9. **Scans with Keton (#507).** Keton reads text only; a photograph or PDF has
   no text until Gemini transcribes it. Default: `/v1/scan` and website PDFs
   stay on Gemini's vision path, whatever `KETON_SOURCES` says. *(Since D32:
   there is no Gemini path. `/v1/scan` answers 503 `notConfigured` and the app
   says photographs and PDFs are not available yet, until a token-free reader
   is chosen (#505) and built (#506/#507).)* *(Answered by D33: the server
   reads the pages, and the read menu goes through `KETON_SOURCES` like any
   other, under `scan`, or `website` for a website's PDF.)*
10. **Keton on the device (#508).** Research only. Default: Keton runs on the
    backend; a device with no backend, or one the backend could not answer,
    uses the device chain of §6.2 unchanged (since D32, the rule engine).
11. **Delivery mode and its fallback (#542).** Keton's facts can also be read
    with the stricter delivery tree (`R7`). Not built. Default: every request
    is restaurant mode; what a delivery-mode request should get when Keton
    cannot answer is the open point of #542, whose own default is a
    restaurant-mode rules answer.
12. **English and mixed-language accuracy (#534).** Keton answers every
    language, but its training data was almost all Hebrew and the test split
    holds 29 fully English dishes. Default: Keton answers every language and
    nothing routes a menu by language; the measurement comes after launch from
    the prediction log and our own labels.
13. **Learning from use (#543).** There is no way for a user to report a wrong
    verdict, and no chosen pool of dishes for the next training round.
    Default: nothing is collected beyond the prediction log; a report that
    keeps no record of who sent it is research.
14. **The owner's open choices for D31.** Which sources beyond Wolt join
    `KETON_SOURCES` by default (decided 2026-12-03 on #504: "Keton answers
    everything for now; we will make more model versions", so every source
    with a converter, `wolt,tenbis,scan,website`); whether pasted menus
    are logged (default: yes, `PREDICTION_LOG_SKIP_SOURCES` empty) and whether
    the log's timestamp is rounded (default: not rounded); the draft wording
    (default: ship the drafts in `constants.dart` and the ARB files); where the
    bundle is published (default: nowhere, a local folder named by
    `MODEL_BUNDLE_PATH`).

---

## 18. Engineering standards

These standards are part of the architecture, not a style preference. They are
enforced by tooling wherever tooling can enforce them (§18.2, §18.5) and by review
where it cannot. They apply from the first commit of application code.

They sit on top of the repository's convention documents on `main`:
`ISSUE_CONVENTIONS.md`, `PR_CONVENTIONS.md`, `MILESTONE_CONVENTIONS.md`,
`UNIT_TEST_CONVENTIONS.md` and `FLOW_TEST_CONVENTIONS.md`. Where this section is
stricter (the coverage gate, fakes for project interfaces, the layer test), this
section wins; everything else in those documents applies as written.

### 18.1 SOLID, as concrete rules for this codebase

**Single responsibility.** Each class has one reason to change, and the split points
are fixed:

- A platform adapter does HTTP and nothing else; its mapper turns JSON into `Menu`
  and does no I/O. A change to Wolt's URL touches `wolt_adapter.dart`; a change to
  Wolt's JSON touches `wolt_menu_mapper.dart`. *(An example from history: D61
  and D69 deleted both.)*
- `MenuResponseParser` validates; `MenuAnalysisPrompt` builds text;
  `LlmMenuClassifier` sequences the two through the client. None of them knows the
  key, the URL, or a widget. *(All three deleted, D32 and D34; the rule holds for
  `BackendMenuClassifier`, which knows the route but no model.)*
- A controller holds screen state and delegates. It never parses JSON, formats a
  price, or builds a regex. A widget renders; it never calls a service.
- `constants.dart` is the only home for thresholds, caps and vocabularies.

**Open/closed.** Adding a platform is a new `PlatformMenuAdapter` registered in
`di.dart`. Adding an engine is a new `MenuClassifier` handed to the router in
`di.dart`. No `switch` on `MenuSource` or on engine type exists outside the adapter
registry and the router. If a feature requires editing three existing classes to add
a fourth case, the abstraction is wrong and the pull request says so.

**Liskov substitution.** Every implementation of an interface obeys the interface's
documented contract, and the contract is executable: `test/services/` holds one
shared contract suite per interface (`menu_classifier_contract.dart`,
`platform_menu_adapter_contract.dart`, `menu_cache_contract.dart`) that every
implementation, including the fakes in `test/fakes/`, is run through. "Never
throws", "returns a sealed result", "a yellow carries an instruction" are contract
assertions, not comments.

**Interface segregation.** Interfaces are small and consumer-shaped:
`MenuClassifier` has `classify` (`LlmChatClient`, deleted by D32, had
`complete`); `InstallIdStore` has `id`; `Clock` has `now`;
`AppLogger` has `info` and `warn`. A controller depends on the two or three interfaces
it uses, never on a "services" bag. A widget depends on its controller, never on a
service.

**Dependency inversion.** Every service is depended on as an abstraction and
supplied by constructor injection. `di.dart` is the composition root and the only
file under `lib/` that constructs a concrete service, an `http.Client`, a Hive box,
or a plugin wrapper. No service locators, no global singletons, no static state
except compile-time constants. `http.Client` and `Clock` are injected so that tests
control I/O and time. Flow tests call `buildDependencies` with fakes
and get the real app on top.

### 18.2 The import graph is a DAG

The `lib/` import graph must be a directed acyclic graph with a fixed layer order.
The rules are in §5; the enforcement is `test/architecture/import_rules_test.dart`,
which runs in the ordinary unit-test job and:

1. resolves every `import`, `export` and `part` in `lib/` that points inside the
   package;
2. fails if any import points to a higher layer, or to a higher-ranked sub-package
   inside `services/`;
3. fails if `models/`, `utils/` or `services/` import Flutter beyond
   `foundation.dart`;
4. runs a cycle detection over the whole graph and prints the cycle if one exists.

The test landed with the first skeleton, so the first file that breaks the
layering fails CI rather than starting a habit. Adding a layer or a sub-package
means editing the rank tables in that test in the same pull request, and saying why.

*(Phase 1)* The test skips generated paths — currently `l10n/generated/`. These
rules police the layering of code a person wrote, and `flutter gen-l10n` emits a
base class and one subclass per locale that import each other, a cycle no author
can remove. It is the fourth gate to exclude that directory: the analyzer, the
coverage gate and the all-imports helper already did, and the exclusion is named
and explained in one place in the test. That was the only edit this phase made to
the rank tables, and it added no layer.

### 18.3 Clean-code rules

- **Lints.** `very_good_analysis` with `strict-casts`, `strict-inference` and
  `strict-raw-types`. `flutter analyze --fatal-infos --fatal-warnings` in CI, so an
  info-level lint fails the build. Suppressions (`// ignore:`) need a reason on the
  same line and are counted in review.
- **Formatting.** `dart format` with the default page width. CI fails on a diff.
- **Immutability by default.** `final` fields, `const` constructors, unmodifiable
  collections at service boundaries. Models are value objects with `==` and
  `hashCode`.
- **Errors as values at boundaries.** A service returns a sealed result. Exceptions
  are allowed inside a service and must be caught before its boundary. `catch (e)`
  without a type is not allowed; `on ClientException`, `on TimeoutException`,
  `on FormatException`, and so on, each mapped to a named reason.
- **No `dart:io` under `lib/`.** *(Phase 1: this replaces the `on SocketException`
  example above, which cannot be written here — `SocketException` is `dart:io`, and
  importing `dart:io` anywhere in `lib/` fails `flutter build web`. `package:http`'s
  `IOClient` already wraps socket errors as `ClientException`, so nothing is lost.
  A test file may import `dart:io` freely; the restriction is on `lib/`.)* One
  consequence worth knowing: `PlatformException` and `MissingPluginException` live
  in `package:flutter/services.dart`, which `services/` may not import either, so
  the two plugin-backed stores catch `Exception` and say why at the top of the file.
- **No `dynamic` past the parser.** JSON is `Map<String, Object?>` until the
  mapper or parser has produced a typed model. Nothing typed `dynamic` leaves
  `services/`.
- **No magic values.** Every number and string with meaning lives in
  `constants.dart` or an enum, with a name and a doc comment saying where it came
  from.
- **Small units.** Functions fit on a screen (about 40 lines); a class with more
  than five constructor dependencies is doing two jobs. Prefer a pure function to a
  class when there is no state.
- **Naming.** Interfaces are nouns (`MenuCache`), implementations say how
  (`HiveMenuCache`), fakes say so (`FakeMenuCache`). Booleans read as predicates
  (`isOnline`, `hasKey`). No abbreviations that are not in this document.
- **Doc comments** on every public class and method in `services/` and `models/`,
  stating the contract: what it returns on failure, what it never does.
- **Logging.** `dart:developer` `log` through one `AppLogger` interface in
  `services/platform/`; no `print`. Nothing logged ever includes the key, a
  bearer header, or an upstream error body.
- **No dead ends.** No `TODO` without an issue number. No commented-out code. No
  feature flags without a removal issue.
- **Pull requests are small.** One concern per pull request; a refactor and a
  behaviour change are two pull requests.

### 18.4 Tests from day one

Three kinds of test, all present from step 1 of the build order (§16), all run on
every pull request:

| Kind | Where | What it exercises | Runs in |
|---|---|---|---|
| **Unit** | `test/` mirroring `lib/` | one class or pure function, dependencies faked at their interface | `flutter test`, seconds |
| **Widget** | `test/screens/`, `test/widgets/` | one screen or widget with its controller, dependencies faked | `flutter test`, seconds |
| **Flow** | `integration_test/flows/*_flow_test.dart` (`FLOW_TEST_CONVENTIONS.md`) | a whole user journey through the real build: routing, localisation, plugins, platform channels; I/O faked through the composition root | `flutter drive` on headless Chrome in CI; on devices before a release |

Rules:

- **A change to `lib/` ships with its tests in the same pull request.** A new public
  method without a unit test, or a new screen without a flow test, is not
  reviewable.
- **Fakes for the project's own interfaces.** `test/fakes/` holds one hand-written
  fake per interface, passing the interface's contract suite; a fake that records
  calls is a few lines of Dart and is readable. `mockito`, as shown in
  `UNIT_TEST_CONVENTIONS.md`, is acceptable for third-party types such as
  `http.Client`, never for an interface this project defines.
- **Deterministic.** No network, no real timers, no real clock, no wall-clock
  `Duration` sleeps. `Clock` is injected; `fake_async` is used where a timeout is
  under test (the LLM client's 120-second one was tested that way; it is
  `analysisRequestTimeout` since D34).
- **Fixtures are real.** Platform JSON in `test/fixtures/` is a recorded real
  response, redacted only where a field is personal. Synthetic fixtures are labelled
  as such in a comment at the top of the file.
- **Coverage gate: 80% of lines across all of `lib/`**, measured by
  `flutter test --coverage`, enforced by `tool/coverage_gate.sh`. The per-component
  targets in `UNIT_TEST_CONVENTIONS.md` are guidance underneath this gate, not a
  lower bar. Generated files
  (`*.g.dart`, `l10n/` output) are excluded. Because `lcov` only counts files that
  some test imported, `tool/check.sh` first generates a test file that imports every
  file under `lib/`, so an untested file counts as zero rather than disappearing.
- **The architecture test is a test.** `test/architecture/import_rules_test.dart`
  runs with the unit tests and is a required check.

### 18.5 Continuous integration

`.github/workflows/ci.yml` landed with the first skeleton. It runs on every pull request
and on every push to `main`, and every job is a required status check under branch
protection: nothing merges red, and nothing merges without a review.

| Job | Steps | Purpose |
|---|---|---|
| `quality` | `flutter pub get` · `dart format --output=none --set-exit-if-changed` · `tool/flow_shard.sh --verify 4` · `flutter analyze --fatal-infos --fatal-warnings` | style and static correctness; every flow file in exactly one shard |
| `test` | generate the all-imports helper · `flutter test --coverage` (unit, widget and architecture tests; the flows in `integration_test/` run in `integration-shard`) · `tool/coverage_gate.sh` · upload `lcov.info` | behaviour and the 80% gate |
| `integration-shard` (×4) | headless Chrome + chromedriver · `tool/flow_shard.sh <n> 4` writes one entry importing a quarter of `integration_test/flows/*_flow_test.dart` · one `flutter drive` of that entry | the real build on a real browser, one compile per machine (#453) |
| `integration` | waits for the four shards; green only if all four are | one stable check name for the shards |
| `build` | `flutter build web --release` · `flutter build apk --debug` · `flutter build apk --release` (R8 shrinking, debug-signed) | the app still compiles for the shipping targets |
| `ios` | `flutter build ios --no-codesign` on macOS, on every pull request and push | catches iOS-only breakage before it merges |
| `security` | gitleaks over every commit of every branch · `uv export` then pip-audit over `backend/uv.lock` · osv-scanner over `pubspec.lock`; each tool pinned, binaries sha256-checked | a leaked secret or a known-vulnerable dependency fails the build (D52; allow lists with reasons in `.gitleaks.toml`, the job, `osv-scanner.toml`) |

Conventions:

- The Flutter version is pinned in two places that must agree: `flutter-version`
  in the workflow and `environment: flutter:` in `pubspec.yaml` (3.50.3 today).
  Bump both in one commit.
- `tool/check.sh` runs `quality` and `test` locally with the same commands; run it
  before pushing. It is the pre-commit hook for anyone who wants one
  (`ln -s ../../tool/check.sh .git/hooks/pre-push`).
- A red `main` is the top priority for whoever broke it; no new work merges on top
  of a red `main`.
- Flaky tests are fixed or deleted the day they flake; there is no retry button.
- Runs on `main` are never cancelled by a later push (`cancel-in-progress` is off
  for `main`).
- `pubspec.lock` and `backend/uv.lock` are committed; `backend/check.sh` uses
  `uv sync --locked`.
- Dependencies are updated by a scheduled bot pull request (`.github/dependabot.yml`, weekly), which goes through the
  same checks as any other.
- A known vulnerability is fixed by upgrading the locked version, never by an
  allow-list entry; an entry is for a finding that does not reach KetoClub,
  and carries its reason (D52, `docs/SECURITY.md`).

### 18.6 Definition of Done for a pull request

- [ ] Title, commits and body follow `PR_CONVENTIONS.md` (`[type] description`,
      the five-section template); the pull request does one thing.
- [ ] `tool/check.sh` passes locally; all CI jobs green.
- [ ] New or changed behaviour has unit tests; a new or changed screen has a flow
      test; a new interface has a contract suite and a fake.
- [ ] No new `// ignore:` without a reason; no new `dynamic`, `print`, or bare
      `catch`.
- [ ] Concrete services constructed only in `di.dart`; no new import edge that the
      architecture test had to be edited to allow, unless the description explains
      the new layer.
- [ ] Strings in ARB files for both languages; no user-facing literal in Dart.
- [ ] Failure paths have a named reason and copy; nothing maps to "no internet"
      that is not a network failure.
- [ ] Nothing logs, stores, or sends the key or an upstream error body.
- [ ] `architecture.md` updated if a boundary, a layer, a dependency, or a decision
      changed.
- [ ] Reviewed by someone who did not write it.

### 18.7 What these standards changed in the architecture

The first version of this document already had interfaces for the adapters, the
classifier and the LLM client. Applying §18.1 and §18.2 uniformly changed the
following, and the rest of the document has been updated to match:

- **A composition root.** `lib/di.dart` is new and is the only place concrete
  services are constructed; `main.dart` calls it. Previously wiring was implied to
  live in `main.dart` with services free to construct their own dependencies.
- **Every service is an interface**, not only the three that had obvious
  alternatives. `MenuRepository`, `InstallIdStore`, `MenuCache`, `SettingsStore`,
  `LocationService`, `VenueSearchService` each have an interface, one production
  implementation, and one fake. This is what makes flow tests possible without a
  mocking library.
- **A `Clock` abstraction** in `services/platform/`, because cache freshness was
  reading the real clock, which made it untestable deterministically. *(Phase 1: a
  `Connectivity` abstraction was also listed here, dropped, and later reinstated
  — see D10's full history. `AppLogger` shares the folder with both.)*
- **Adapters split into adapter and mapper.** The mapper is a pure function over
  JSON, tested against fixtures with no HTTP; the adapter only does the request.
- **`services/` is organised into ranked sub-packages** so the DAG rule can be
  stated and checked mechanically rather than by reading.
- **`test/` grew `architecture/` and `fakes/`, `integration_test/` grew `flows/`**, and the repository grew
  `tool/`, `test_driver/` and `.github/workflows/`, all landed with the first skeleton, before any feature
  code.
- **Build order gained step 0**, and step 1 now ends with a green pipeline and
  branch protection rather than with "no screens yet".
