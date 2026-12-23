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
**D36 decides** a better photo reader, Surya reading in the background after
Tesseract has answered at once (`docs/OCR_PHOTO_BAKEOFF.md`): the reader, loop
guard, readability gate, positional structurer, job queue and the app's polling
are built and joined into one pipeline, switched off by default
(`SCAN_PHOTO_READER=tesseract`). **D37 removes the net-carb limit and the
dietary toggles from Settings.** **D39 has the backend fetch nothing from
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
                               │   /scan, /text-menu, /website-menu, /venues/…,   │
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
`/v1/classify`, `/v1/venue-menus`, `/v1/text-menu` and `/v1/website-menu`, a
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

The layout below extends the one in `CLAUDE.md` with the pieces the LLM engine, the
key store and the cache need. Keep it flat; the app is small enough that a
feature-per-directory split would be ceremony.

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
│   │   ├── loader_colors.dart            # ThemeExtension<LoaderColors>: the loaders' foods, ring, sweep (D29)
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
│   │   ├── keto_foods.dart               # the steak, egg and lettuce drawings the loaders circle (#450, D29)
│   │   ├── keto_loader.dart              # KetoOrbit, KetoLoaderStrip, KitchenTalk, EstimateProgress (D29; KetoLoader deleted, D61)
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
│   │   │   │                             # installIdHeader, the header venue and place search send (D32)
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
│   │   │   ├── fallback_menu_adapter.dart# FallbackMenuAdapter: backend adapter first, the direct one second (D25, #327)
│   │   │   ├── backend/
│   │   │   │   └── backend_menu_adapter.dart # menu + analysis in one request; the ONLY file naming
│   │   │   │                             # `/v1/venue-menus` and `/v1/website-menu` (D25, #327)
│   │   │   ├── unread_platform_adapter.dart # UnreadPlatformAdapter: Wolt and 10bis, sends nothing,
│   │   │   │                             # answers `platformNotRead` on every platform (D61)
│   │   │   ├── stored_menu_adapter.dart  # StoredMenuAdapter, one per store source: a map restaurant's
│   │   │   │                             # menu (`place/<id>`) read again from the store through
│   │   │   │                             # RestaurantMapService.read; registered first (#736, #738)
│   │   │   ├── wolt/
│   │   │   │   └── wolt_menu_mapper.dart # pure: Wolt JSON → Menu (fixture-tested, no I/O); kept for the
│   │   │   │                             # golden corpus and Keton's tooling (wolt_adapter.dart deleted, D61)
│   │   │   ├── tenbis/                   # TenBisMenuMapper only, kept the same way (#126, #127; TenBisAdapter deleted, D61)
│   │   │   ├── website/                  # D19 (#181): WebsiteMenuAdapter; pure locator, JSON-LD mapper,
│   │   │   │                             # HTML reader, robots.txt; direct and backend fetchers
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
├── docs/OCR_PHOTO_BAKEOFF.md             # the photo reader bake-off and its recommendation (#572, D36)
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
    │   │                                 # CLASSIFIER_ENGINE, KETON_SOURCES, MODEL_*, KETON_RATE_LIMIT_*; D47:
    │   │                                 # STORE_BACKEND, FIRESTORE_*, PREDICTION_LOG_*, MAP_TILES_*)
    │   ├── models.py                     # analysis_cache (D25), stored_menus (D24; no install-id column; no wolt/tenbis rows, D39);
    │   │                                 # menu_cache and chat_cache are retired tables, dropped at startup
    │   ├── schemas.py                    # request/response models; the D25 bodies are camelCase
    │   ├── routers/                      # health, website, menus (D24); the D25 routes classify, text_menu,
    │   │                                 # scan, website_menu (proxy, discovery, venue_menus, venues: gone, D39; chat: D32);
    │   │                                 # D31: admin (GET /v1/admin/metrics, operator only, #539);
    │   │                                 # D47: map_tiles (GET /v1/map/tiles/{cell}, /v1/map/clusters/{cell4})
    │   ├── services/                     # rate_limit, menu_store (D24); D25: classify, scan, analysis_cache,
    │   │                                 # website_fetch, request_body (wolt, tenbis, platform_menu: gone, D39);
    │   │                                 # D31: keton_classify (cache, Keton, rules; #527), prediction_log
    │   │                                 # (one document per analysis in the store, #535, D47), tile_cache
    │   │                                 # (the map's cells in memory, ETags, D47), metrics (in-memory counters, #539),
    │   │                                 # scan_improve (the background job queue, #567), surya_improver
    │   │                                 # (the improver and its background Keton path, #561),
    │   │                                 # surya_server (HTTP to a Surya llama-server, #564),
    │   │                                 # model_bundle (ensure_bundle, the fetch's logic; the server never calls it, #520)
    │   ├── store/                        # D47: the store interface (base: protocols and the pure pin, cluster
    │   │                                 # and restaurant-id shapes; geohash), sql (today's tables behind it),
    │   │                                 # firestore_store (the cloud's), documents (the Documents seam,
    │   │                                 # InMemoryDocuments, CountingDocuments), firestore_documents (the
    │   │                                 # only google.cloud.firestore importer, lazy), factory (STORE_BACKEND)
    │   ├── model/                        # D31: Keton's serving code. Pure like keto/ (no web, HTTP or DB import,
    │   │                                 # test_model_purity.py); may import keto/. dish_input (+ its JSON Schema,
    │   │                                 # #544), sources/ (wolt, tenbis, text, website converters; #516,
    │   │                                 # #545–#547), dish_text (#521), runtime + runtime_state (ONNX, the
    │   │                                 # only importer of onnxruntime/tokenizers, #522), decision (#517),
    │   │                                 # templates (#523), keto_choice (#525), word_bank (+ .json, #548), compose (#524),
    │   │                                 # bundle_pin (verifies a bundle against its pin, #520), copy_fingerprint (#551)
    │   ├── reading/                      # D33: the scan reader: words, structure, pdf (pypdfium2), images, tesseract,
    │   │                                 # tessdata (the tessdata_best pins, #571, D36), reader;
    │   │                                 # D36: surya, surya_blocks (#564), loop_guard (#566), readable (#565),
    │   │                                 # surya_structure (#569), lexicon_fix (#570); off by default
    │   ├── keto/                         # D25: the Python port of the Dart menu logic — vocabulary (vocabulary.json,
    │   │                                 # a byte copy of the golden), normaliser, rules, heuristic, prompt, parser,
    │   │                                 # text_menu, dish_kind, score, fingerprint, models; imports no web/HTTP/DB code
    │   ├── platforms/                    # D25: Wolt menu, 10bis menu and Wolt venue mappers (ports of the Dart mappers)
    │   └── website/                      # D25: the website locator, JSON-LD and HTML reader (port of services/menu/website/)
    ├── tests/                            # respx-mocked; no test reaches the network
    │   ├── keton_bundle.py               # D31: a stand-in bundle of a few kilobytes; no real bundle in tests
    │   ├── fixtures/golden/              # the 14 golden JSON documents the Python port replays (D25)
    │   └── fixtures/model/               # D31: dish-input cases, dish-text rows from training code, decision rows
    ├── tools/                            # person-run (vision_smoke, #88, was deleted by D32); D31: model_eval (#533),
    │                                     # prediction_stats (#535), word_bank_seed/_mine (#548),
    │                                     # keto_choice_measure (#525), build_dish_text_fixture (#521),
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
adapters call the platforms directly; in a browser they answer
`blockedByBrowser` and send nothing. `BackendMenuAdapter` serves website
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

*(Phase 1)* Two normalisation rules the Wolt payload forced, both in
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
registered in `CONVERTERS` by source name: `wolt` (#516, the only source that
fills `required` and `paid`), `tenbis` (#545, both always null), `scan`
(pasted text, #546: no options, and a dish above the first heading gets the
caller's placeholder category) and `website` (#547: no options; a linked PDF
stays on the vision path). A dish that does not validate is never sent to
Keton: it takes the rule engine's verdict inside the Keton analysis. A source
with no converter (`tabit`, `ontopo`) is answered by the rule engine. The
device never builds this shape.

`MenuRepository` owns the adapter registry, resolves a pasted URL to a `VenueRef`,
checks the cache first (§6.4), and is the only thing the controllers call.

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
  Gemini, falls back to Gemini or reads the Gemini key. Keton spends its own
  per-install bucket (`KETON_RATE_LIMIT_PER_MINUTE`/`_PER_DAY`, 3 and 180,
  measured in #552), never the analysis bucket. An inference error, a
  menu with no valid dish, or an analysis that does not validate is the rules
  stamped `badResponse`; an empty Keton bucket is 429 on `/v1/classify` and
  `/v1/text-menu` and the rules stamped `rateLimited` on the routes that also
  fetched a menu. At most `MODEL_MAX_CONCURRENT_INFERENCES` (default 1)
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
only as `X-KetoClub-Install-Id` to KetoClub's own backend, for its per-install
rate limiter (§6.2 rule 2 note, `backend_plan.md` §3.4) — never to a restaurant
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
column; the id `POST /v1/menus` requires spends the rate limiter and is
deleted before anything is stored or logged. *(D31: "language-model analysis"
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
not validate, and a source listed in `PREDICTION_LOG_SKIP_SOURCES` (empty by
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
lone tab root other than Explore — the browser's Back button, which a
`Router`-less `Navigator` turns into a pop, or Android's — switches to Explore
instead of leaving the app; Back from Explore leaves it (issue #262). `Scan`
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
| **Restaurant website** (D19) | `GET` the pasted URL, then at most one linked menu page or PDF, plus `/robots.txt` | none; logged out, `KetoClubBot/1.0 (+contact URL)` | Phase 4 (#181) | Phones fetch directly; web goes through the route below. `robots.txt`, `noai` and TDM reservations honoured; size-capped |
| **KetoClub backend — website fetch** | `POST {KETOCLUB_BACKEND_URL}/v1/website/fetch` `{"url"}` | `X-KetoClub-Install-Id` | Phase 4 (D19) | Fetches one public page or PDF: `{kind, content_type, body, final_url}` or a distinct `{reason, status_code}`; public hosts only, per-host and per-install limits, nothing cached |
| ~~**KetoClub backend — chat**~~ | ~~`POST {KETOCLUB_BACKEND_URL}/v1/chat`~~ | — | Phase 3 (D12); **removed by D32** | Forwarded one completion per menu to Google Gemini. The route no longer exists and nothing under `lib/` names it |
| **KetoClub backend — venue menus** (D25) | `GET {KETOCLUB_BACKEND_URL}/v1/venue-menus/{wolt\|tenbis}/{id}?classify=true&netCarbLimitGrams=N&constraints=…` | `X-KetoClub-Install-Id` (analysis bucket); no `Authorization` | D25 (#333, #327) | The platform's menu mapped to a `Menu` and, with `classify`, its `MenuAnalysed`: `{menu, analysis \| null, fromCache, fetchedAt}`. Reads the menu proxy's own cache. 404 `notFound`, 502 `platformChanged`/`offline`, 504 `timeout`. Upserts `stored_menus`. With Keton on (D31) the analysis is Keton's, or the rules when Keton could not answer (see the classify row) |
| **KetoClub backend — classify** (D25) | `POST {KETOCLUB_BACKEND_URL}/v1/classify` `{menu, options}` | as above | D25 (#333, #328) | `{analysis}` for a menu the client holds (≤ 768 KiB, else 413). With `CLASSIFIER_ENGINE=off`, a Gemini failure is a 200 with rules stamped `{kind: rules, reason}`; an empty analysis bucket is 429. With `keton` (D31), the answer is Keton's (`{kind: model}`) or a 200 with rules stamped `notConfigured` (no bundle, or the source not in `KETON_SOURCES`) or `badResponse` (no valid dish, or inference or validation failed); an empty Keton bucket is 429 here and the rules stamped `rateLimited` on the routes that also fetch a menu. Gemini is never called with Keton on. Never writes `stored_menus`. *D32: no value calls Gemini; `off` answers the rule engine stamped `notConfigured`, and an empty Keton bucket is a 200 with the rules stamped `rateLimited` here and on `/v1/text-menu`* |
| **KetoClub backend — text menu** (D25) | `POST {KETOCLUB_BACKEND_URL}/v1/text-menu` `{text, options}` | as above | D25 (#333) | A pasted menu read by the ported `TextMenuSource` and analysed: `{menu, analysis}`, ref `scan/<fingerprint>`. 422 `noDishesFound`. With Keton on, analysed as in the classify row, under the source `scan`. The shipped client still pastes on the device; this route has no caller in `lib/` |
| **KetoClub backend — scan** (D25) | `POST {KETOCLUB_BACKEND_URL}/v1/scan` `{pages: [{mimeType, data}], options}` | as above | D25 (#334, #328) | Pages read and classified in one request: `{menu, analysis}`, every dish with its `page`. No rules fallback. *D32: answers 503 `notConfigured` until a token-free reader lands (#505, #506/#507); the app's only caller of it is `BackendScannedMenuClassifier`.* *D33: the pages are read on the server (a PDF's text layer, else Tesseract) and classified like a paste, cache, Keton, rules; 503 `notConfigured` only when every page needed Tesseract and the server has none; 422 `noDishesFound` when nothing read is a dish* |
| **KetoClub backend — website menu** (D25) | `POST {KETOCLUB_BACKEND_URL}/v1/website-menu` `{url, options}` | as above, plus the website install and per-site buckets | D25 (#334, #327) | A restaurant's site fetched, read and analysed server-side: `{menu, analysis \| null}`, ref `website/<url>`; the `/v1/website/fetch` reasons, plus 404 `menuNotFound`. A linked PDF goes through the scan path (never Keton); since D32 a site whose menu is only a PDF answers as it does when the model is not configured. With Keton on, a page or JSON-LD menu is analysed as in the classify row, under the source `website`. Upserts `stored_menus` |
| **KetoClub backend — venue search** (D25) | `GET {KETOCLUB_BACKEND_URL}/v1/venues/nearby?lat&lon&lang`; `POST …/v1/venues/search` `{query, lang, lat?, lon?}` | `X-KetoClub-Install-Id` (discovery bucket) | D25 (#335, #329) | `{venues: [Venue]}` in Wolt's order, mapped server-side. 429, 502 `platformChanged`/`offline`, 504 |
| **KetoClub backend — menu store** (D24) | `POST {KETOCLUB_BACKEND_URL}/v1/menus` `{source, platform_id, venue_name, city, menu, analysis}`; `GET …/v1/menus/{source}/{platform_id}` | `X-KetoClub-Install-Id` on the POST, for the rate limiter only (the `/v1/chat` bucket until D32 removed that route); none on the GET | Phase 3 (#310, #312) | Upserts one opened menu keyed by venue: 201 new, 200 refreshed. Called on **every** platform built with a backend URL, phones included, and only with the AI-analysis consent, read from storage just before the upload starts (#456: consent withdrawn during a slow analysis means no upload); the analysis travels without its `options`, and the server stores its own analysis in its place (D55). Past the server-wide write cap: 429 `storeRateLimited` (D56). The app does not call the GET |
| **Firestore** (D47, backend only) | Google's async client, project `FIRESTORE_PROJECT`, database `FIRESTORE_DATABASE`, with `STORE_BACKEND=firestore` | the service's own identity (`roles/datastore.user`); no key; the security rules deny every client | #657, #649 | The cloud's store (§6.4, D47): menus, restaurants, map tiles and clusters, the analysis cache and Keton's prediction log; no install id. The app never talks to it. Proven against the emulator only; never connected to a real database. *(Replaces D31's MongoDB row.)* |
| **KetoClub backend — map tiles** (D47) | `GET {KETOCLUB_BACKEND_URL}/v1/map/tiles/{geohash5}`; `GET …/v1/map/clusters/{geohash4}` | `X-KetoClub-Install-Id`, for its own minute bucket only | #653, #657 | `{cell, pins: [{id, name, lat, lng, score, green, source}]}` and `{cell, clusters: [{cell, count, lat, lng}]}`; `ETag`, `Cache-Control: no-cache`, 304 on `If-None-Match`; 400 `badResponse` for a bad cell. The app's caller is D48's |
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
| `MenuFetch.blockedByBrowser` | adapter, request refused by the browser (CORS, §13), only when no backend proxy is configured; since D61 only a restaurant website's direct fetch in a browser with no backend, since Wolt and 10bis answer `platformNotRead` | "Not available in a browser" (the app bar's and the tab's title, the restaurant named from the link when it names one, #606) over "KetoClub cannot open {platform} menus in a web browser. …", naming no phone app since D42 (#575, #604) | Scan tab, copy link, back to Explore |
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
    scan). Never a position. The install id goes in the same request for the
    rate limiter only and is deleted before anything is stored or logged:
    `stored_menus` has no column for it and no log line puts it beside the
    content. The consent copy in Settings and the Scan tab's disclosure, on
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
    reference, and nothing that identifies a user**: the install id keys
    Keton's rate-limit bucket and is never handed to the log. The record is
    the dish, not the person, so the rule is the D24 rule: never put the
    install id beside content. A pasted menu is logged unless
    `PREDICTION_LOG_SKIP_SOURCES` lists `scan`; whether that is the right
    default is an open owner decision (§17). The time is stored as written,
    not rounded; whether it should be rounded is open too. The operator's
    counters (`GET /v1/admin/metrics`, #539) hold counts by closed-set names
    only, no dish and no id.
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
    `MenuFetch.blockedByBrowser` (§10) when built for web rather than as
    `offline`, and the web build takes menus by paste instead, or once Phase 4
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

Short ADR-style records of the choices that resolve the contradictions in the older
documents. Each names what was decided, why, and what it supersedes.

**D1 — Client-only. No backend, no server database.**
Supersedes README §9 ("Backend Service Setup", PostgreSQL). The MVP has nothing a
server would do better, and a server would need a hosted key and a data policy. A
backend enters at Phase 3 for community data and, optionally, a CORS proxy for web.
*(D11 amends this; D24 adds the first server-side record that outlives a
cache, `stored_menus`: opened menus keyed by venue, never by user; D25 makes
the backend the first thing every platform asks, with the client-only app as
its fallback.)*

**D2 — The LLM is the primary classifier; rules are the fallback.**
Supersedes README §3/§6 and `CLAUDE.md`'s "heuristic-based classification". Follows
`feature_prioratization` Tier A and the engine analysis in
`m16_menu_scanner_research.md` §4: a rule table cannot explain *why* or write a
dish-specific instruction, and cannot read a dish it has never seen. The rule engine
stays because it answers offline and without a key, behind the same interface.
*(D25 amends this: the rule engine now exists twice, in Dart and in a Python port
on the backend, which uses it for its own fallback; the model is still primary
and the Dart engine is still the one the device falls back to.)* *(Amended by
D31: on a server set to `CLASSIFIER_ENGINE=keton`, the primary classifier for
a text menu is Keton, KetoClub's own trained model, not the hosted LLM, and
the LLM is not its fallback; the rule engine is. The LLM stays primary on the
device, for scans, and on every server with the engine `off`.)* *(D32: there
is no LLM anywhere any more. The backend's `/v1/classify` (Keton or its own
rules) is the first engine for a text menu, the device's rule engine the
fallback; scans have no engine until a token-free reader lands.)* *(D33:
a scan is read on the server with no tokens and classified like a paste:
Keton, then the server's rule engine.)*

**D3 — Bring your own OpenRouter key.** *(Superseded by D12.)*
Follows `feature_prioratization` Tier A. Shipping a key in a client is not an option,
and a proxy is D1's backend. Free-tier quota is 50 requests a day, which one request
per menu plus a cache makes workable. D12 replaces the user's own OpenRouter key
with a backend-held Google Gemini key; the reasoning about not shipping a key in
the client and about one-request-per-menu quota pressure carries over unchanged,
it is simply the operator's quota now instead of the user's.

**D4 — Standalone app with a flat layout and `provider`.**
The m15/m16 documents describe a separate, existing Flutter application (Keto Lens,
diary, riverpod, sembast, Tesseract, milestones M2–M16). KetoClub is **not** a module
of that app and does not adopt its feature-first layering, riverpod, or sembast. Its
post-mortems are still the best evidence available on OpenRouter behaviour, and their
lessons are carried over as rules: distinct failure reasons (constraint 10), the
120-second timeout, strict-schema shape with a `json_object` fallback, verifying the
model with the real prompt before release, the parser discipline in §9.4.

**D5 — Text is the one classifier input.**
Every source, including future OCR, is normalised to dish text before
classification. One prompt, one parser, one fake. A vision-model path is a sibling
interface, `ScannedMenuClassifier`, not a second `MenuClassifier` and not a change
to this one: a photograph has no `Menu` to pass in until the model reads it
(D15, §6.2).

**D6 — One request per menu.**
Per-dish requests would burn the free quota on a single restaurant and cost the
user latency per card.

**D7 — Hebrew and English, Israel first.**
The four platforms are Israeli; menus are Hebrew, English, or mixed. Waiter scripts
are generated in the menu's language.

**D8 — Nothing about the user is stored.**
No diary, no macro tracking, no profile. The meal-logging design in
`m15_meal_entry_research.md` belongs to the other application and is out of scope
here. *(D23 and D24 keep this true by what they key on: the visit history is a
list of the menus opened on this device, like pins and notes, and the shared
menu store holds menus keyed by venue with no install id beside them. Neither is
a record of the user.)*

**D9 — Web is a first-class target for classification and a second-class target for
live fetching**, until a CORS proxy exists (§13). *(D11 delivers that proxy. With
`KETOCLUB_BACKEND_URL` configured, live fetching on web is first-class too; with
none configured — including every build before D11 — this decision's original
text still holds exactly as written.)*

**D10 — Connectivity pre-check, reinstated.** *(Reverses this decision's own
Phase 1 text below; §18.6 forbids the code and this document disagreeing, so
the old paragraph is replaced rather than left standing beside the new one.)*
`services/platform/connectivity.dart` now exists: `Connectivity` is a
one-method interface (`isOnline()`), backed in production by `DeviceConnectivity`
over the `connectivity_plus` plugin (added to the §5 dependency table and named
in §8 as the one dependency that is local rather than an external endpoint), with
a settable `FakeConnectivity` in `test/fakes/`. `RoutingMenuClassifier`'s rule 2
(§6.2, restored to its original position) asks it before ever building an
model request (OpenRouter then, the backend since D12), falling back to the heuristic — stamped `offline`, the same
reason a failed call already produced — when it answers false.

**The cost:** one more plugin (§5), one more service threaded through
`di.dart` and the router's constructor (four arguments then; three since D12
removed the `KeyStore`), and one more
abstraction whose fake can disagree with the device it stands in for.
`isOnline()` is documented on the interface itself as a hint, never a verdict,
precisely because of that last point: a `true` reading can still be followed by
a request that fails. That failure still reports `offline` through the ordinary
post-call path (§6.2 rule 4), exactly as it did before this decision existed —
the pre-check narrows *when* the LLM is tried, it never changes what a failure
means.

**What it buys:** the device being plainly offline — a lift, a restaurant with
a dead signal, the app opened before the phone reconnects — used to cost one
model request every time, which was one unit of the user's 50-a-day OpenRouter
quota (D3, D6) and is now one unit of the per-install limit (D12) spent on a call that could not have succeeded. That
case is common enough that the recurring cost of the wasted requests it
prevents was judged larger than the cost of the extra abstraction. `Clock`
stayed injected throughout both versions of this decision — cache freshness
genuinely cannot be tested without it — and this reversal changes nothing
about that.

**D11 — A backend exists, as an accelerator.** *(Amends D1, D9 and D10. D39 removed its Wolt and 10bis proxy routes: the web build reads neither platform any more.)*
`backend/` is a small FastAPI service, run locally on `localhost:8000` (hosting
beyond that is still open, §17). It ships three routes: `GET /v1/health`;
`GET /v1/proxy/wolt/v4/venues/slug/{slug}/menu/data` — since #168
`GET /v1/proxy/wolt/venues/slug/{slug}/assortment`, forwarding to Wolt's
consumer-assortment endpoint on `WOLT_CONSUMER_BASE_URL`, because the `/v4` one
began answering every anonymous caller with an empty `200` — an allow-listed
passthrough that returns Wolt's status, body and `Content-Type` unchanged (404
included),
with a 1 h per-slug server cache (`X-KetoClub-Cache: hit|miss`) and its own
originated statuses — 502 on a connect failure, 504 on an upstream timeout,
never anything else; and `POST /v1/chat` (D12, below). The web build fetches
Wolt menus through the proxy when built with
`--dart-define=KETOCLUB_BACKEND_URL=…`; iOS and Android keep calling Wolt
directly — D1's "client-only" constraint is amended, not repealed: nothing the
backend does requires a server-side record of who is using it, and with no
backend URL configured the app is exactly the client-only app D1 described.
D9's "web is second-class for live fetching" is resolved for any build that
configures a backend (see D9's own note). D10 extends unchanged to the backend
call: `Connectivity.isOnline()` still only gates *whether the call is tried*;
once it is, "the call is the probe" — nothing pre-checks whether the backend
itself is up, so a backend that has gone away is discovered the same way an
unreachable OpenRouter used to be, by the call failing (now as
`backendUnreachable`, §10).

*(D25 amends this: the backend is still an accelerator, but no longer a
passthrough. "Nothing above the seam knows the backend exists" now holds for
the screens and the parser, not for `MenuFetched.analysis` and the estimate
repository, and `backend_plan.md` §2's "deliberately dumb: it does not
normalise Wolt JSON, build prompts or parse model replies" is reversed — it
does all three, from a Python port pinned to the Dart code by a golden corpus.)*

**What it costs:** a second project in the repository (`backend/`, its own
`check.sh`, its own always-run CI job — `architecture.md` §18.5's reasoning
about a path-filtered required check applies here too), a host string
(`KETOCLUB_BACKEND_URL`) threaded through `di.dart` and nowhere else (§5), and
one more failure mode per client seam (`backendUnreachable` on both the fetch
and analysis failure enums, §10). Nothing above the seam — the repository,
the controllers, the screens, the parser — knows the backend exists; `Menu` and
`MenuAnalysis` are unchanged.

**D12 — The backend serves Google Gemini; the bring-your-own-key path is
removed.** *(Supersedes D3; closes §17 open question 1 as originally posed —
"which OpenRouter model to pin" no longer applies. **Superseded on iOS and
Android by D17**, which puts a user-supplied key back on phones; D12 still
describes the web build exactly.)* *(D32: history. `BackendChatClient`,
`/v1/chat` and the backend's Gemini key are gone; the web build classifies
through `/v1/classify` or with the rule engine.)* The backend holds a
Gemini key server-side (`GEMINI_API_KEY`, model `GEMINI_MODEL`, default
`gemini-2.5-flash` at the time; now `gemini-3.5-flash`, see §17.1) and the app never holds a model key at all:
`flutter_secure_storage` and `KeyStore` are gone, and so is the Settings key
section. `BackendChatClient` posts `{system_prompt, user_prompt,
response_schema, schema_name}` to `/v1/chat` with an `X-KetoClub-Install-Id`
header and no `Authorization` header; the backend converts the strict JSON
schema to Gemini's `responseSchema` subset, retries once without a schema on a
non-key-related 400, and answers only with `notConfigured`, `offline`,
`timeout`, `rateLimited` or `badResponse` (§9.3, §10) — `unauthorised` no
longer exists, because a rejected key is now the operator's problem, not the
user's: it reads as `notConfigured` and falls back to rules like every other
reason but `noDishesFound`. A per-install in-memory rate limiter (5/minute,
40/day) replaces the free-tier-quota pressure D3 and D6 described; a shared
completion cache, keyed by a hash of the request, serves identical menus to
every user of a venue without spending the limiter (`backend_plan.md` §3,
issue #103). Privacy shifts accordingly (§11): dish text now leaves the device
for KetoClub's own server, which forwards it to Google, rather than leaving for
OpenRouter directly — the Settings disclosure says so.

**What it costs:** an operator now pays for every classification instead of
each user paying with their own free-tier quota, which is the trade D12 makes
deliberately — it is what lets Settings lose its key section and the app work
for someone who has never heard of OpenRouter. `notConfigured` becomes a wider
reason than it was (no backend URL compiled in, *or* the server has no key),
which is a coarser signal than the old "you have no key" but is the honest one:
the user cannot fix a missing server key either way.

*(D24 amends this: `POST /v1/menus` spends the same per-install bucket as
`/v1/chat`, and the backend now keeps one table that is not a cache,
`stored_menus`, beside its two caches. D25 adds a third cache, `analysis_cache`,
and a second per-install bucket, for the complete-result routes.)* *(Amended
by D31: a backend need not serve Gemini for text menus. With
`CLASSIFIER_ENGINE=keton` it answers them with Keton and needs no Gemini key
for that path; it still serves Gemini for scans and `/v1/chat`. It gains a
third per-install bucket, `KETON_RATE_LIMIT_*`, and an optional second store,
MongoDB, for the prediction log.)* *(D47: the prediction log moved into the
store, Firestore in the cloud; MongoDB is gone.)*

**D13 — Venue cards show only numbers already computed.** *(D39 returned to this: no menu is fetched to score a card. Answers issue
#41; rescopes #42; extends §6.5's "Search nearby" to what a result card may
show. The comparison behind it is `phase2_discovery_research.md` §7.)* The
Discovery artboard (`.design/Discovery.dc.html`) shows a keto score and green/yellow counts on
every venue card, before any menu has been opened. Two facts make that
expensive to honour literally. Each AI analysis is one `POST /v1/chat`,
limited to 5 a minute and 40 a day per install (D12), so AI numbers for a list
of twenty venues would spend half a day's allowance on menus nobody asked to
see. And Wolt's user terms forbid "systematic retrieval, such as use of any
robot, spider, web crawler, extraction software, automated process and/or
device to scrape, copy and/or monitor" the service
(`phase2_discovery_research.md` §2.3): one fetch per user action is the
exposure the shipped menu fetch already carries, but fetching N menus in the
background for every list is a different category, and bursty callers are the
ones Wolt throttles.

Three options were compared:

| Option | Cost | Accuracy | Latency | Privacy / terms |
|---|---|---|---|---|
| **A. Rules pre-analysis** — fetch every visible venue's menu in the background, run `HeuristicMenuClassifier` | N Wolt menu calls per list (proxied and 1 h-cached on web, direct on phones); no `/v1/chat` spend | Rules only, so a card promises a score the menu screen then revises | Numbers pop in over seconds (20 cards at concurrency 3) | The "systematic retrieval" pattern; every scroll fans out to Wolt |
| **B. Server-cached AI analyses** — the backend reports which slugs have a fresh shared completion (#103) and their counts | One backend call per list; phones would need the backend for this, a first | AI-grade, identical to the menu screen | One call, no popping | No Wolt traffic; needs a new route mapping slug → cached counts, which a cache keyed by request hash does not have today |
| **C. Cached-only** — numbers only for venues whose analysis is already in the device cache | Zero | Exact for what it shows; shows nothing it cannot back | None | None |

**Decision: C now, B later, A only on request.**

- **C ships now.** A venue card shows a score and counts **only** when
  `MenuRepository.cached(ref)` holds a `MenuAnalysed` for that venue;
  otherwise the card shows neither, never a placeholder `0`. Reading the
  device cache performs no network call.
- **B follows once the backend is hosted (#109)**: a backend route mapping a
  Wolt slug to the verdict counts of a fresh shared completion, so "someone
  analysed it" has a population behind it. Until the backend runs somewhere
  other than `localhost` (§17 question 6), that population is one developer.
- **A, bounded, since D21.** As decided here, A was never background
  behaviour: an explicit "Estimate this list" tap only. D21 reverses that
  one point — the first `venueAutoEstimateLimit` visible venues are scored on
  their own when a list arrives — and keeps every bound: the rules engine
  only, `venueEstimateConcurrency` fetches at a time, each venue once per
  result set, cancelled when the list changes, never on scroll. The tap
  remains, as "Quick score the rest", for the venues past the cap.

**The score formula is kept exactly as `utils/keto_score.dart` computes it**:
`10 × (green + 0.5 × yellow) / (green + yellow + red)`, rounded to one
decimal, with unclassified dishes in neither numerator nor denominator, and
null — nothing rendered — when no dish was placed. Since D21 only *food*
dishes feed those counts: a drink or a sauce or add-on is listed but not
counted, and a notice line is neither (issue #445). The card reuses that
function; there is no second formula. Its status is stated plainly: **it is a
UI ranking heuristic with no nutrition basis, never a health claim.** No
source says a dish needing one swap is worth half a safe one; #41 was meant
to give the 0.5 weight a basis and found none, so the weight stays as a
ranking convenience rather than being dressed up as evidence. Numbers that
came from the rules engine always carry the "estimate" marker, through the
existing engine label (`RulesEngine` → the rules variant of `EngineChip`'s
copy) rather than a new one — under C that happens whenever the cached
analysis was rules-only, and under A it is always the case.

**Consequences.** #40's *Keto 8+* chip filters on the card score, so it is
disabled (with a tooltip saying why) until at least one visible card has
numbers, rather than offered as a filter that always returns an empty list;
it stays on screen so the chip row never changes shape (issue #231). The
chips are multi-select and combine; "Nearby" is the default order, not a
filter, so it has no chip. #42 is rescoped from "fetch menus
for the visible venues in the background" to "read cached analyses for the
visible venues, plus the explicit estimate action". The Discovery list's
performance budget gains a hard rule: **no menu fetch on scroll** — scrolling
reads the device cache and nothing else. (On load, D21's capped rules run is
the one fetch this rule now allows.)

**What it costs:** most cards on a first visit show no score, which is further
from the artboard than any other option; the artboard's every-card score is
honoured only as far as the device (and, after B, the backend) has actually
analysed. That gap is the point: a number on a card is a claim about food
someone is about to order, and D13 only makes claims it can back.

**D14 — The heuristic engine judges a whole dish, not one flat string.**
*(Amends §6.1's "option labels are part of the text the classifier sees" and
D-V3's bread-carrier rule; answers issues #190, #191, #192.)* Two real-menu
misreads showed `ClassificationRules.match(String)` was too blunt: an
"ארוחת נאגטס" (nuggets meal) option group on a burger reddened the whole
dish from its option text alone, and a plain "פיתה רגילה" or "Portion of
fries" with no other words came out yellow with "serve it without the pita"
— an instruction that cannot be followed — because nothing told the engine
a dish could *be* the carb rather than merely contain one. Fixing both from one flat string
was not possible — the fix needs to know which part of the dish a word came
from — so `ClassificationRules.matchDish(Dish)` replaces `match` as the
heuristic's entry point and runs three steps in order: (1) a dish **name**
made only of unguarded carb-modifier triggers plus portion/qualifier words
(`carbOnlyQualifiers{En,He}`) is red, labelled with the trigger, when the
trigger is a starch or bread in `carbOnlyEligibleTriggers` (never a sauce or
vegetable, never the bread-carried burger, sandwich, wrap and toast families
— D-V3's yellow) and nothing in the description or options names a filling
(`describesFilling`); (2) a
non-keto base is matched on `TextNormaliser.dishCoreText` — name and
description, never options; (3) a carb modifier is matched on
`TextNormaliser.dishRulesText` — the core text plus option group names and
values, with a removal value (first word `no`/`without`/`skip`/`ללא`/`בלי`)
dropped, and a red base found only among the options ("Choice of side:
pasta / salad") is a yellow asking for the other option, never a red.
`match(String)` is kept for callers with only a string. The same
pass also filled two vocabulary gaps the same real menus exposed: the pastry
counter (danish, pastry, muffin, scone, מאפה, שמרים, דניש, …) as a red base,
and the burger word families (`burger`, `hamburger`, `בורגר`, …) as bun
carriers, so a bare "Cheeseburger" gets the bun sentence instead of reading
green for want of the literal word "bun".

**What it costs:** three ordered rules instead of one flat regex pass, and a
`Dish` parameter where a `String` used to do — every heuristic call site now
needs the whole dish object, not just its joined text. **What it does not
touch:** `TextNormaliser.dishSearchText` and `menuFingerprint` (§6.4) are
unchanged and still hash every option value regardless of removal wording,
so no cached analysis is invalidated by this decision.

**D15 — Menu scanning goes through Gemini's own vision, not on-device
OCR.** *(Decided 2026-09-24, recorded 2026-09-29; answers issue #81, closed
as not planned, and #170. Amends D5 for the Phase 4 scan path and §16's
"Photographed or PDF menus" row, which both assumed OCR text.)* *(D32:
history. `VisionMenuClassifier` and every Gemini vision call are gone; a scan
goes only to the backend's `/v1/scan`, which answers 503 `notConfigured`
until a token-free reader lands, #505, #506/#507.)* *(D33: the reader landed,
and it is the OCR stage this decision rejected, on the server rather than
the device: a PDF's text layer, else Tesseract. Its "no rules fallback" no
longer holds: the read text goes to Keton and the rule engine.)* The default
model, `gemini-3.5-flash`, reads photographs and PDFs natively, so a separate
OCR stage (the M16 research's on-device text recognition, then text into the
existing prompt) would add a second engine whose errors the model can no
longer see past: a misread price column or a dish name split across two
lines is lost before classification starts. Instead a menu page travels as an
image part of the same one-request-per-menu chat call (D6): `LlmChatClient.
complete` gained `images` (`ChatImagePart {mimeType, bytes}`), and both
clients carry them as `inline_data` parts after the user prompt (§9.3).

- **Web** posts them to `/v1/chat` as `images: [{mime_type, data}]`, bounded
  by `VISION_MAX_IMAGES` (6) and `VISION_MAX_IMAGE_BYTES` (3 MiB decoded); the
  install id, the `Authorization` rejection, the limiter and the error
  vocabulary are the route's own, not a second copy.
- **Phones** (D17) send them straight to Google in `GeminiChatClient`'s own
  request, with the user's key.
- **Never kept.** Pages are forwarded and dropped: never stored server-side,
  never cached — a request with images bypasses the completion cache (#103)
  both ways and images never enter its key — and never logged beyond a count
  (§11).
- **A text-only call is unchanged.** Both clients send nothing new when
  `images` is empty, so no server cache key moves and no existing prompt is
  touched.

**What it costs:** the scan path depends on a network and a model, with no
offline OCR fallback to degrade to — the rules engine needs text a photo does
not have. A page costs more tokens than its text would, and no two scans ever
share a cached answer. The default model has not yet been confirmed to accept
image and `application/pdf` parts with the real prompt (#179), and the Scan
screen that produces pages (#89) and the person-run smoke check
(`backend/tools/vision_smoke.py`, #88) come after this transport change.

**The classifier on top (#89, 2026-09-29).** The pages are read and
classified by `VisionMenuClassifier` behind `RoutingScannedMenuClassifier`
(§6.2), a sibling of `MenuClassifier` rather than one of its implementations,
in **one** request: the text path's system prompt behind a vision preamble,
the pages as image parts, and the unchanged response schema. The reply is
parsed by `MenuResponseParser.parseScanned` (§9.4), which replaces "never
invent a dish" — there is no source menu to check against — with "drop a
nameless element; keep the first of duplicate names", and applies every other
rule verbatim. The honest substitute for provenance is the page itself: the
menu header says "Read by AI from your pages" and offers "View pages" from an
in-memory `ScannedPagesRegistry`, so the user can check the transcription
against the photograph. Consent withheld means no page is sent; offline means
no request is spent; and there is no rules fallback. No real image request
has yet been sent with this prompt (#88).

*(D22 amends this: the pages are budgeted as a whole before the request, and
the vision reply's schema gains a per-dish `page`. D23 supersedes the scan's
clock-stamped ref: a read menu is `VenueRef(scan, <menuFingerprint hex>)`, the
paste scheme, so reading the same pages twice is one entry. D25 puts the
backend's `POST /v1/scan` in front of the device's vision call, still with no
rules fallback; see D25.)*

**D16 — AI analysis is on by default.** *(2026-09-28; answers issue #167;
amends §11. D42 removed the banner: the consent now comes from the terms
of use, and the default stays on.)* D2 makes the language model the primary classifier, but
`AppSettings.estimationConsentGiven` defaulted to `false`, so a fresh
install always saw rules-engine verdicts and the "why not AI" banner until
the user hunted for the Settings switch. That defeated the point of D2 for
every new user and turned the model into an opt-in feature the app is not
scoped around. The flip: on a fresh install `estimationConsentGiven`
defaults to `true`, and a one-off `ConsentDisclosureBanner` on Explore
tells the user in plain language what leaves the device (dish text to
KetoClub's backend, on to Google Gemini) with two buttons — **OK**
acknowledges, **Turn off** sets consent to `false`. Either dismisses the
banner permanently through a new `AppSettings.disclosureSeen: true`. A
stored `false` from before D16 (or one written by "Turn off") always wins
over the new default; the Settings toggle mirrors the same choice at any
later point. `ClassificationOptions.estimationConsentGiven` keeps its
`false` default: a caller that forgets to pass consent still never sends
text — only the *settings-level* default flipped, not the classifier's
own contract.

**D17 — iOS and Android call Wolt and Gemini themselves; the backend is for
the web build only.** *(D32: the Gemini half is history. `GeminiChatClient`,
`ApiKeyStore`, `flutter_secure_storage` and the Settings key section are
deleted; a phone still calls Wolt and 10bis itself.)* *(Issue #194. Supersedes D12 on iOS and Android; D12
still describes the web build. Leaves D11 unchanged: the menu proxy was
already web-only. **Amended by D24 for one route only:** a phone built with
`KETOCLUB_BACKEND_URL` posts the menus it opens to the shared menu store,
`/v1/menus`; it still calls Wolt and Gemini directly. **Amended again by
D25:** a phone built with a backend URL asks the backend first for menus,
analyses, scans and venue search, and calls Wolt and Gemini itself only as the
fallback; the rules below describe a phone with no backend URL, and the
fallback path of one with it. "Has no effect there even when it is set" is no
longer true.)* D11 promised that
the backend is "an accelerator, never a dependency", but D12 made every platform's AI analysis depend on it: a phone
with no backend compiled in was rules-only by construction, and there is still
no hosted backend (§17.6, issue #109). The CORS problem that justifies the
proxy does not exist in native HTTP either. So on iOS and Android every request
to Wolt — menu and discovery — and to Gemini now leaves from the app itself,
and `KETOCLUB_BACKEND_URL` has no effect there even when it is set.

- **Wolt and 10bis.** Already true before this decision: `menuProxyBase`
  answers null whenever `runsInBrowser` is false, and `di.dart` passes that to
  both menu adapters and to `WoltVenueSearchService`. D17 only records it as a
  rule, pinned by `di_test.dart` and the phone flow test.
- **Gemini.** `di.dart`'s `chatClientFor` builds a `GeminiChatClient` whenever
  it is given an `ApiKeyStore`, and `apiKeyStoreFor` gives one only off the
  web. The client is a Dart port of the backend's `services/gemini.py`: the
  same `generateContent` body, the same strict-schema-to-`responseSchema`
  conversion (`toGeminiSchema`), the same model default (`gemini-3.5-flash`, the
  `GEMINI_MODEL` that `backend/.env.example` sets since #165),
  output budget and zero thinking budget, the same single retry without the
  schema on a non-key 400, and the same `finishReason == STOP` and
  thought-part rules for reading the reply. Keying the choice on the store,
  not on `kIsWeb` a second time, is what keeps "the key field Settings shows"
  and "the client that reads the key" from ever disagreeing.
- **Whose key.** For now, the user's own: they create one in Google AI Studio
  and paste it into a Settings section shown only on phones. It is stored with
  `flutter_secure_storage` (Keychain on iOS, Keystore-backed on Android),
  reinstated for this, and read per call. A bundled key (extractable from any
  release binary) and a backend-minted short-lived token (which would bring the
  backend dependency straight back for the first call) were the alternatives
  weighed in the issue; a user-supplied key was chosen as the one that needs no
  server and puts no shared secret in the binary.
- **Two new failure reasons.** `apiKeyMissing` (no key saved; the client sends
  nothing) and `apiKeyRejected` (401, 403, or a 400 naming `API_KEY_INVALID`)
  exist only on the phone path. They are distinct from `notConfigured`, which
  still means "this web build or its server has no model", because the user can
  fix these two themselves: both fall back to rules, both banners offer "Open
  Settings", neither offers Retry. A `ClientException` calling Google is
  `offline`, not `backendUnreachable`, because there is no KetoClub server in
  between. The backend client never trusts either new reason from the wire.
- **Privacy.** Dish text now goes from a phone straight to Google, with no
  install id; Settings' disclosure and D16's first-launch banner say so on
  phones and keep the via-server wording on web.

**What it costs:** a phone user must now get a Gemini key before AI analysis
works, where D12's plan was that nobody would ever have to — though D12's plan
only worked with a hosted backend that does not exist. Each phone user spends
their own key's quota rather than the backend's per-install limiter (5/minute,
40/day), and phones no longer benefit from the backend's shared completion
cache (#103), so the same menu opened on two phones is two model calls. The
backend's `/v1/chat` remains the web build's only path to a model, unchanged.

**Amended by D61** (the owner's decision of 2026-12-16): the Wolt and 10bis
half is history too. A phone no longer calls Wolt or 10bis for a menu or a
venue list; it does what the browser does, so nothing of this decision is
left on any platform.

**D18 — Paste-a-menu: a menu can come from text the user supplies, stored
under `MenuSource.scan`.** *(Issue #83; the first Phase 4 item and the only one
with no blocker: no OCR, no new dependency, no backend change.)* Text is the one
classifier input (D5), so a pasted menu needs no engine of its own, only a
way to become dishes. Three documents already named paste-a-menu as the web
fallback when a platform blocks the browser (§6, §13); this builds it.

- **The source.** `MenuSource` gains `scan`, the wire value `scan`. A new pure
  `TextMenuSource.parse(text, {required now})` in `services/menu/text/` turns
  lines into a `Menu`: lines are trimmed and blank ones dropped; a trailing price
  (`₪`, `NIS`, `ILS`, or a bare trailing number, one regex in `constants.dart`) is
  stripped before anything else reads the line, so no price reaches a dish, a
  prompt or a cache entry; a line ending in `:` is a section header; a line that
  starts with `-`, `(` or a lowercase letter straight after a dish is that dish's
  description continued; every other line is a dish with `price: 0`, no options and
  an id `p1..pN` in line order. At most `maxAnalysedDishes` dishes are kept (a
  pasted, scanned or website menu that reaches that many says so on the menu
  screen, `reachedDishCap`, #581), and the result is null when none survived, or
  (#580) when the text is one unpriced
  word and nothing else: `hello`, or a link, which the Scan tab offers to open
  as the site's menu instead. The one refinement of the issue's "a short
  line before a blank line is a header" is that the line must also stand alone (a
  blank line, or the start of the text, above it): the last dish of every group is
  also followed by a blank line, and without this it would read as a header. A paste
  where every line is separated by a blank one switches the rule off, since every
  dish would otherwise be a header.
- **Amended by #282 and #479 (2026-11).** Before the rules above, a line loses a
  WhatsApp sender prefix, `*bold*`/`_italic_` markers (a wholly emphasised,
  unpriced line is a header) and a leading bullet (dash, number or symbols). A
  price may also lead the line (`45 Pasta`, `₪38 Omelette`), sit in parentheses,
  after dot leaders or `|`, be a `48/56` pair, or carry `ש"ח`/`שקלים`/`shkalim`
  (`priceCurrencySource`, shared with the website reader). Dashes under a dish
  that was itself bulleted, and lowercase lines under a lowercase dish, are list
  items, not descriptions. The price is now a signal: in a paste with at least
  three priced lines and at least half as many as unpriced ones, an unpriced line
  under a priced dish is its description (a short all-capitals Latin line is a
  header; so, since #576, is a line of at most four words with no digit or comma
  right before the next priced dish, when more of the paste's priced lines are
  followed by a priced line than by a description, or when the dish above
  already has a description and the paste's described dishes go straight on to
  the next dish at least as often as they trail such a line, which is otherwise
  a wrapped description's end), and an unpriced short line before a priced one is a
  header; a paste without prices reads as before. The Python twin (`app/keto/text_menu.py`) and
  the `text_menu` goldens move with it. Since #612 an unpriced line that is all
  of a section's name or a menu's title (`sectionNamesHe`, `menuTitleWords`:
  `מנות ראשונות`, `Starters`, `תפריט פסח`) is a header with or without prices,
  `# ` marks a header, and an emoji before a short line heads a section where
  the paste's emoji mostly start unpriced lines; the scan structurers read the
  same names as headings. Since #620 a notice line (`noticeLineWordsHe/En`:
  VAT, service, booking, kashrut, allergens, a marking legend) is read before
  the description, header and blank-line rules: it is a dish of its own that
  `dishKindOf` calls a notice, wherever it stands, and it is left out of the
  counts those rules read. Since #621 a name between two runs of one mark
  (`headingWrapMarks`: `== דגים ==`, `--- תוספות ---`, `*** שתייה ***`, at
  most four words) is a header without them, in a paste and in both scan
  structurers, and a plural section name (`sectionNamesByDishHe`: `סלטים`)
  heads its section when the next line holds its singular. Since #622 the
  dishes before the first heading of a paste or a scan have no section header
  and no chip (`MenuController.unheadedCategory`), and a scan line set as a
  heading that names no section (marks inside, a fragment of two scripts, a
  lone Latin word on a Hebrew page) is dropped (`heading_name`).
- **The reference.** A paste's `VenueRef` is `scan/<hex of
  TextNormaliser.menuFingerprint(menu)>`, eight digits, so the same dishes pasted
  again are the same cache entry (the price does not enter the fingerprint) and
  the same prompt, and the backend's `chat_cache` (D12) answers the second one.
  The fingerprint is 32 bits, so two different pastes could in principle collide
  and share an entry; at a person's own paste volume that is accepted, and a
  collision would show as the other paste's dishes, never as an invented dish.
  `venueName` is null, and the screens name it by its first dishes, labelled
  "Pasted menu" (`sourcePasted`), instead of the hash (#609): the dishes'
  names only, without the ingredient list a line wrote after one
  (`dishNameOnly`, #624).
- **The repository.** `MenuRepository` gains `store(Menu)`, which writes the menu
  under its own ref and keeps an analysis already cached for the same dish text.
  `CachedMenuRepository.load` answers a `scan` ref from the cache alone, served
  `fromCache: true` and never stale: there is no platform to ask again, so
  freshness is meaningless, and `refresh` re-serves the entry. A miss is a new
  `MenuFetchFailureReason.scanNotSaved` with its own copy in both languages and
  a back-to-search action rather than Retry, because retrying finds nothing
  either. Nothing evicts a cache entry by age, so a scan stays until the user
  removes it from Saved or clears the cache; only then is it `scanNotSaved`.
- **No price for a scan.** `DishCard` gains `showPrice` (default true), and the
  menu screen passes `false` for a scan. The share text already carries no price,
  and the classifier prompt omits it (§9).
- **The entry point.** The Scan tab's body is a multi-line paste field and an
  Analyse button (`ScanController`), which stores the parsed menu and pushes
  `/venue/scan/{id}`; from there the menu is loaded, classified by the router and
  cached like any other venue. Consent (D16) is unchanged, and Settings' disclosure
  now says "open or paste". Photo actions around the field arrive with #82.
- **What it does not do.** No OCR, no language detection beyond what the
  classifier already does, and no editing of a stored paste: to change one, paste
  it again. Pasted text is treated exactly as untrusted as a fetched menu.

*(D23 amends this: a scan read from photographs now takes the same
content-addressed ref, a scan can be given a name and a city through "Rename"
(kept in the visit history, never on the `Menu`), and its Recent row outlives
its cache entry as an inert "No longer on this device".)*

**D19 — Website menu source: a restaurant's own site, read politely.**
*(Issue #181, 2026-09-29; follows `docs/menu_sources_research.md` §1, §3.2,
§3.6 and §6, which found no licensed menu API for Israeli restaurants and the
restaurant's own site or PDF the only source that covers them all.)* Wolt and
10bis cover delivery; the dine-in restaurants a keto diner actually sits in
often appear on neither.

- **The source.** `MenuSource` gains `website`, wire value `website`.
  `VenueRefResolver.resolve` returns it for any `http`/`https` URL on a dotted
  host it does not otherwise recognise and with no user info; Wolt and 10bis
  keep priority (a Wolt URL that is not a venue page is still null), and the
  bare-word guard of #169 is unchanged. `platformId` is the URL normalised by
  `normaliseWebsiteUrl` (lower-case scheme and host, no fragment, no default
  port, no trailing `/`), and `platformUrl` returns it. The route path
  percent-encodes it (`utils/venue_route.dart`) so a URL stays one segment.
- **Finding the menu** (`services/menu/website/`, pure, every platform).
  `WebsiteMenuLocator.locate` tries, in order: (1) JSON-LD `Menu` /
  `MenuSection` / `MenuItem` with named items, mapped straight to categories by
  `JsonLdMenuMapper`; (2) a link to the menu — JSON-LD `hasMenu` first, then a
  page link whose address or text says `menu` or `תפריט`, or that ends in
  `.pdf` (a menu-named PDF, then a menu-named page, then any PDF; a page link
  must stay on the same site, a PDF may be on a file host); (3) the page's own
  text. A link is followed **once**, never a second hop, and a linked page that
  yields nothing falls back to the first page's own text.
- **Reading it.** Page text becomes `TextMenuSource` input (D18) through
  `WebsiteMenuLocator.menuText`, which reads only the stretch between the first
  and last priced line (so navigation and footers never become dishes), needs at
  least three priced dishes that are evidence of a menu to call a page one (#577:
  a price that is not a year, a star rating or the next number of a count, unless
  written with a currency; a name of a two-letter word, at most 12 words, no `!`
  or `?`; a description of at most 300 characters; no name twice), and handles both "price on its
  own line" and "price at the end of the line" layouts. A **PDF goes to the
  vision path** (`ScannedMenuClassifier`, D15) as one `application/pdf` page —
  **never through a text layer**, which reverses most Hebrew PDFs. The
  transcription and its analysis come back from the same one request (D6); the
  analysis rides on the new `MenuFetched.analysis`, the repository caches it
  beside the menu, and the menu screen reuses it because both build their
  options with `ClassificationOptions.fromSettings`. Any text that is read (page
  text or JSON-LD) is rejected as `menuNotFound` when a Hebrew word in it starts
  with a final-form letter (ך ם ן ף ץ) — `utils/hebrew_order.dart` — since that
  is proof of reversed text. A geresh or gershayim between two letters is part
  of the word (פרמז'ן, תנ"ך), so a loanword's final letter is not read as the
  start of one (issue #442).
- **Amended by #480 and #283 (2026-11).** A price may carry a currency word or
  a `מחיר:` label (`priceCurrencySource`, one source with the paste reader);
  visually hidden text (`sr-only` and kin) and dietary tag lines (`מנה
  צמחונית`, `vegan`, `GF`) are dropped before lines are read; a page set as
  `name / price / description` (most prices followed by a longer line than
  the one before) is read in that order; a line that reads as a street address
  is never a priced dish. Among menu links, one whose own address names the
  menu beats one only its text names (an events page linked "תפריט בהתאמה").
  A page's charset may come from a `<meta>` tag, and the `iso-8859-8` labels
  all read as Hebrew. The resolver reads a bare domain as `https://`, refuses a
  port the fetcher would refuse (anything but 80 and 443), reads Wolt
  `/venue/` links, and refuses `*.app.link` short links rather than fetching
  them as a website.
- **Amended by #716 (2026-12).** A Hebrew restaurant page whose one menu
  link led to the site's English copy was read in English, which is not
  classified yet (D40). A link is now marked with a language by its
  `hreflang`, its address (`?lang=en`, an `en.` subdomain, an `/en/` or
  `/en-us/` segment, `english` or `אנגלית` in the path), its text (`EN`,
  `English`, `באנגלית`), or, on a page that labels its menu links in both
  scripts (`תפריט` and `MENU`), its text's script; the page's own language
  is the script most of its visible lines use (not `<html lang>`, which
  Hebrew WordPress sites leave at `en-US`). On a Hebrew page, a menu link
  marked as another language ranks below every menu-named link that is
  Hebrew or unmarked, but above a PDF nothing names (an accessibility
  statement). When such a link is still the best, the reader takes its
  twin without the language mark if the page links it (`/en/menu/` →
  `/menu/`), and otherwise reads the page's own text first, following the
  English link only when that text holds no menu. A page in any other
  language ranks its links as before, so an English-only site still reads
  its English menu. A link to an image is never a menu page. Nothing is
  guessed: a twin the page does not link is never fetched.
- **Amended by #718 (2026-12).** A run of `/` between a dish's name and its
  price is a separator, as `-`, `|` and `:` are (`קבב טלה // 62 ₪`). A name
  left ending in a digit is still no dish, so `Coffee 12/15` and `35/30` are
  not split into a name and a price.
- **Amended by #717 (2026-12).** A link whose text or address names another
  kind of document (`נגישות`, `accessibility`, `תקנון`, `terms`, `פרטיות`,
  `privacy`: an accessibility statement, terms of use, a privacy policy) is
  never a menu candidate, even when it is the page's only PDF, nor is an
  accessibility toolbar's `תפריט נגישות`. A page that lists its dishes'
  names and then their prices in the same order (two columns) is read pair
  by pair: a run of at least three prices on lines of their own right after
  as many lines with none closes those names one each, and a short line
  before them is their header. Two sizes' prices on lines of their own are
  no column; three after a header, a name and a description would read as
  one. A price line may be two sizes' prices with a slash when it carries a
  currency (`35/30 ש"ח`; a bare `16/12` may be a date), and the shekel may be
  written `ש”ח` with a typographic quote, in a paste too.
- **Amended by #726 (2026-12).** A page whose own address names the menu (a
  menu word in its path: `/menu/`, `/תפריט-ערב/`) reads its own text before
  any link it has: every `MenuLinkFound` it yields, the JSON-LD `hasMenu`, the
  best link or a Hebrew twin, is marked `ownTextFirst`, as #716 marks an
  other-language link. A pasted menu page, or a seed row's chosen tab, is the
  menu the person meant; its tabs to the lunch or wine menu are followed only
  when its own text holds no menu. A page whose address does not name the
  menu (a homepage, `/about/`) still follows its best link first.
- **Amended by #735 (2026-12).** On a page whose prices end each dish line,
  the last line before the next dish was a header whenever there were two
  lines or more, so a description wrapped onto a second line gave a header
  made of its tail. That line is now a header only when it looks like one
  (three words at most, no comma), does not end with a full stop, and does
  not follow a line ending in a comma; otherwise it joins the description.
  A price may also be for a weight (`פריים ריב // 65 ₪ ל100 ג'`, `ל-100
  גרם`, `לק"ג`, `per 100g`, `/kg`): such a line is a priced dish, where
  before it was swallowed into the dish above, heading and all. A price
  for a glass or a person is not read. Pasted menus (D18) are unchanged.
- **Fetching it (crawl hygiene).** Web goes through the backend's new
  `POST /v1/website/fetch` (`{"url"}` in the body, so no URL reaches a request
  log; answers `{kind: html|pdf, content_type, body, final_url}`, a PDF's body in
  base64). Phones (D17) fetch the site themselves through
  `DirectWebsiteFetcher` with the same rules; a web build with no backend meets
  the site's cross-origin block and says so (`blockedByBrowser`). The rules,
  both ways: logged out, no cookies; a named User-Agent with a contact URL
  (`KetoClubBot/1.0 (+https://github.com/NoaMcDa/KetoClub; menu reader)`, where
  the platform lets a request set one); `robots.txt` honoured for `ketoclubbot`,
  else `*` (RFC 9309 longest match; a 4xx means no rules, a 5xx or no answer
  means the site is not read); `X-Robots-Tag: noai`, `tdm-reservation: 1` and
  their `<meta>` forms honoured; at most five redirects, each re-checked; 2 MiB
  for a page and `maxScanPageBytes` (3 MiB) for a PDF. The backend adds a
  public-address check on every hop (no private, loopback or link-local
  address, so the route cannot reach its own network), only default ports, a
  per-host limit (6 a minute across all installs), a per-install limit (10 a
  minute) and an in-memory `robots.txt` cache (1 h); it keeps no page and logs
  the host and outcome only. A page that renders only with JavaScript fails
  with its own reason: no headless browser is in scope. **No Wix `_api` calls**
  (#180 decides that route).
- **Showing it.** Every dish has `price: 0` and `DishCard.showPrice` is false
  for a website (M16: a scraped price is unverified); the source line, header
  and Saved entry show the site's host. The menu is cached 24 hours like any
  other and nothing is republished (research §4.4).
- **Seven new fetch reasons** (§10), each with its own copy in both languages:
  `menuNotFound`, `disallowedByRobots` (robots.txt or an AI opt-out: the user's
  way out is the same), `jsOnlyPage`, `websiteUnreachable`, `websiteTooLarge`,
  `websiteRateLimited` and `websitePdfUnread` (the vision read failed, was not
  allowed, or found nothing — there is no rules fallback for a PDF).

**What it costs:** a second, looser proxy on the backend — the upstream host
comes from the request, which the Wolt and 10bis proxies never allow — fenced
by the public-address check and the limits above; two fetchers applying the
same hygiene rules, in Dart and in Python, that must be kept in step; and a
text heuristic that will misread some page layouts (the model then sees a few
wrong "dishes", or none). **What it does not do:** no headless browser, no
sitemap crawl, no second hop, no Wix structured route, and no real site has
been fetched yet — the fixtures under `test/fixtures/website/` are synthetic.

*(D25 amends this: `POST /v1/website-menu` does the whole read on the server —
fetch through the same hygiene, locator, JSON-LD and text reading from a Python
port, one link hop, a PDF through the scan path — and returns `{menu,
analysis}`; `/v1/website/fetch` stays as the raw fetch the fallback web
fetcher uses. The hygiene rules now live once, in
`backend/app/services/website_fetch.py`, shared by both routes. Still no real
site has been read.)*

### D20 — Phase 8: one content width, a responsive Discovery grid, a rail, and the rest of `docs/UX_REVIEW.md`

*(Issues #221–#264, PR #266; `docs/UX_REVIEW.md` is the record of the review
and `MILESTONE_CONVENTIONS.md` the milestone.)* The artboards are 390px phone
frames and nothing constrained width, so the web build on a computer stretched
every card and photo across the window. **Decision:** every screen body sits in
`ContentWidth` (top-aligned, 680px; Discovery 1080px for its grid; the menu
route wider for two panes), the venue list is a `VenueGrid` (1/2/3 columns by
width, 3:2 photos only in the grid, a card surface), `AppShell` shows a
`NavigationRail` at 840px and wider and handles Back with a `PopScope` (Back
from a lone non-Explore tab goes to Explore), sheets open through
`showKetoClubSheet` capped at 560px, and the web shell gets a splash, `--bg`
manifest colours, path URLs and per-route titles. The per-screen decisions the
review left open were taken as the issues recorded: the standing open button
is gone (D8), prices are whole shekels (M12), the menu screen shows the rules
banner and not the chip (M14), Language and Appearance are segmented (S6),
Noto Sans Hebrew is bundled (G7), the yellow verdict has one name, the keto
score is toned by band, and "Saved" is "Recent" with an expiry countdown and a
Keep pin kept in a second Hive box. **What it costs:** more layout code paths
(phone, rail, two-pane) that only widget tests at 390/1200/1440px and CI's
1600px Chrome run exercise; no real browser or phone has shown any of it.

### D21 — The quick score runs on its own for the first cards, and scores count food only

*(Reverses one bullet of D13; answers the owner's review of the Discovery
screen on 2026-10-05. **D39 removed the quick score entirely**, automatic and
tapped; decision 2, food-only counts, stands.)*

**What changed.** D13 kept option A — fetch the visible venues' menus and
score them with the rule engine — behind an explicit "Estimate this list"
tap, so that fetching N menus in the background was never something the app
did on its own. In practice most cards on a first visit showed no score at
all, which was further from the artboard than the terms risk warranted, and
the tap was mistaken for an AI action that spent tokens (it never did: the
quick score has only ever run `HeuristicMenuClassifier`). Two decisions:

1. **The quick score starts on its own.** When a result list lands (nearby
   or by name), and after a chip change puts venues in view,
   `VenueSearchController` scores the first `venueAutoEstimateLimit` (12)
   visible venues that have no numbers and that no run has fetched in this
   result set. The explicit tap stays as "Quick score the rest" for the
   venues past the cap. Opening a venue is unchanged: `MenuController`
   reuses only an `LlmEngine` analysis, so the AI still runs on open and
   its result overwrites the estimate.
2. **Scores and counts cover food only.** `utils/dish_kind.dart` reads
   each dish's kind — food, drink, extra (sauces, add-ons, cutlery,
   deposits, delivery, gift cards) or notice ("לקוחות יקרים", "coming
   soon", a zero-priced allergen-information line) — from the category heading first and the dish name second
   (except a zero-priced line about the whole menu, "מחירים כוללים מע"מ",
   which is a notice under any heading, #613), never
   the description, and `utils/verdict_counts.dart` is the one place an
   analysis is reduced to counts: the menu header and tiles, the Discovery
   card and the Recent tab all read it. A drink or an extra is still classified
   and listed under its heading and its verdict filter; it just moves no
   number. **A notice is not listed at all (issue #445):** nobody can order
   "for allergen information contact the restaurant", so the menu screen
   draws no dish card for it, no chip or header for a category holding
   only notices, and leaves it out of the search, the unclassified list,
   the dish total and the share text. It is not thrown away either, since
   an allergen notice matters to some diners: `MenuController.restaurantNotices`
   feeds one collapsed line under the Filters row (`RestaurantNoticesRow`,
   "1 note from the restaurant") that shows the restaurant's own words on
   a tap. On doubt a dish is food, and a dish the menu does not hold is
   food. The kind is computed, never stored: no field on `Dish`, no cache
   schema change.

**What it accepts.** The background fetches are the "systematic retrieval"
pattern D13 refused. The owner accepted that exposure with these bounds: at
most 12 menus per list, 3 in flight, each venue once per result set, cancelled
on any list change, nothing on scroll, nothing when the remembered nearby
list is put back, and on web every fetch goes through the backend's 1 h
menu cache. `/v1/chat` spend stays zero: the rule engine is the only
classifier the quick score may hold (`estimateClassifier` in `di.dart`).

**Vocabulary decisions.** `תוספות` is *not* an extras heading: on an Israeli
menu it means sides, which are food. A heading that names food beside a
drink or extras word — "תוספות ורטבים", "Sauces & Sides", "קפה ומאפה",
"Beers & Burgers" — decides nothing, and each dish under it is read by its
own name, so the croissant counts and the latte does not. Hebrew headings
are matched without the permissive grammatical prefix so `ורטבים` cannot
fire the sauces word. A
drink word in a dish name is an ingredient, not the dish, when a guard word
sits beside it ("beer-battered", "wine-braised", "ברוטב יין"). The drink
lists reuse the classifier's own (`nonKetoDrinkBasesEn/He`, the drink keys of
`carbModifiers`) plus the plain drinks the rules never trigger on (water,
coffee, tea, dry wine, spirits).

**Known limitation.** While *Keto 8+* is on, venues without numbers are
hidden, so a run started by a chip change has nothing to score until the chip
is turned off. Tiles count food only while a tile's filter still lists every
dish of that verdict, drinks included; the legend says so.

**What it costs.** Cards past the cap are still blank until the tap; a 30-venue
nearby list is scored to the twelfth card. The automatic run adds up to 12
Wolt fetches per list, which D13's reading of Wolt's terms counted as a
different category from one fetch per user action.

### D22 — A scan is budgeted as a whole before it is sent, and every transcribed dish remembers its page

*(Amends D15 and the scanned variant of §9.4; adds one vision-only property to
§9.2. Issues #294 (the 503 on a multi-page scan), #295, #296 and #297–#303.)*

**What changed.** D15 sent the pages as they came, each shrunk on its own to
`inlineImageByteTarget` (900 KiB). That limit is per request, not per page:
Gemini answered 503 UNAVAILABLE once the body passed about 1.5 MB on the wire,
so three pages each just under the target still failed together (#294). And
the transcription threw away where a dish came from: a six-page menu was one
flat list, and the only way to check a dish was to open every page. Two
decisions:

1. **A scan is budgeted as a whole (#295, #298).** `ScanBudget`
   (`services/platform/scan_budget.dart`; *D35 retired the total budget below:
   a page is kept under `maxScanPageBytes` on its own, and a PDF over it is
   shrunk*) holds `scanInlineByteBudget`, the
   same 900 KiB as the per-page target but summed over every image page of
   the request. `ScanController.analysePages` runs `fit` before the
   classifier is called. A scan already within budget goes through as the
   same object. Otherwise each image page is shrunk towards an even share of
   the budget (never below `minScanPageTargetBytes`, 120 KiB, under which
   printed text stops being legible) by `ImageDownscaler.downscaleTo`, which
   walks `downscaleLadder` — (1280 px, q75), (1024, 70), (900, 65), (768, 60),
   (640, 55) — decoding once and keeping the first rung at or below the
   target, else the smallest, never anything larger than the input. If the
   shrunk pages still exceed the budget, nothing is sent: `fit` answers
   `ScanTooLarge` and the controller sets `pagesTooLarge`. What is sent, and
   what `ScannedPagesRegistry` keeps, is the fitted scan; the controller's
   own page list keeps the originals.
   - **`pagesTooLarge` is its own state, not a `MenuAnalysisFailureReason`.**
     No request was made, so nothing failed at a service boundary, and the
     failure vocabulary (§10) stays a list of things a call can do. It also
     has no Retry: retrying would send the same pages. The Scan tab says so
     and the way out is to remove a page.
   - **PDFs are exempt, a known limit.** The downscaler cannot shrink one,
     and the backend and the direct client already cap a PDF on its own
     (`VISION_MAX_IMAGE_BYTES`, `maxScanPageBytes`). A PDF is neither counted
     nor refused here, so a large PDF can still meet the 503 this decision
     removes for images.
2. **Every transcribed dish remembers its page (#296, #299–#303).**
   `Dish.page` is a nullable 1-based number. On the wire:
   - **`visionResponseSchema` is the one vision-only divergence from §9.2.**
     It is `responseSchema` plus a `page` property, `["integer", "null"]` and
     in `required` like every other (strict mode has no "optional"), and the
     vision preamble asks for "the number of the page it is printed on, 1 to
     N in the order given, or null". The text schema keeps exactly seven
     properties: a platform or pasted menu has no pages, and a shared schema
     would put a meaningless field in front of every text reply and move the
     backend's completion-cache key for a request that did not change.
   - **The page rule (§9.4, scanned variant).** `parseScanned` keeps an
     element's `page` only when it is a whole number from 1 to the scan's
     page count; `2.0` counts, `2.5`, `0`, `N+1`, a string and `null` do not.
     A bad page leaves the dish's `page` null and is never a rejection: the
     dish keeps its verdict, because a wrong page costs a header, a wrong
     rejection costs a dish.
   - **`schemaVersion` is deliberately not bumped.** `page` lives on `Menu`
     and `Dish`, not in the analysis cache's shape, and an older cached scan
     simply has dishes with no page. Bumping the version would re-analyse
     every cached scan through the text classifier, which has no pages to
     read, and lose the page numbers of every scan that has them. A field
     that lives on `Menu`/`Dish` never needs the bump.
   - **The menu screen groups by page (§6.6).** `MenuController` derives
     `attributedPages` (the distinct pages dishes name, ascending; empty for a
     platform menu), `hasUnattributedDishes` and `pageFilter` (null for every
     page, a page number, or `scanPageUnknown`, 0, for the dishes no page was
     matched to). `visibleRows` applies the page filter last and stably sorts
     by page, unknown last, so each page's dishes sit together in their
     transcribed order. `ScannedPageHeader` heads each group with the page's
     thumbnail, "Page n of N" and its dish count, and opens that page;
     `ScannedPageHeader.unknown` heads the unplaced dishes and is plain
     information. `ScannedPageChips` filters by page and offers "unknown" only
     when some dish has no page. **A one-page scan, a scan whose dishes name
     no page and every platform or pasted menu are unchanged**: no header, no
     chips, category headers as before.
   - **When the registry no longer holds the pages** (a restart, or eviction
     past the last few scans), the headers still number the dishes but cannot
     show a thumbnail or open a page; the page count is then the highest page
     a dish names, and an info notice says the pages are gone.

**What it accepts.** Page provenance is only as good as the model's `page`,
and it has not been observed on a real request (#88). A dish the model could
not place falls under the unknown header, which is honest but unhelpful on a
scan where the model never fills it. Shrinking harder than 640 px is refused
rather than attempted, so a scan of many dense pages may be told it is too
large where a lossier encoding would have gone through.

**What it costs.** Up to five decode-and-encode passes per oversize page on
the device before every analysis of an oversize scan; a vision reply carries
one more integer per dish; the registry holds the fitted, lower-resolution
pages, so "View pages" shows what the model saw, not the original photograph.
The Scan tab gained a state with no failure reason behind it.

### D23 — A permanent on-device history of opened menus, and a scan is addressed by its content

*(Amends §6.4, D8's framing, D15's scan addressing and D18. Issues #305,
#307, #308, #312, #313, #314 and #315.)*

**What changed.** The Recent tab was the menu cache under another name. A
menu was listed while its cached copy lived, so an unpinned venue dropped off
the list a day after it was last opened, and Discovery's quick score (D21), which
writes cache entries for venues the user never opened, put menus nobody had
looked at in it. A scan had a second problem: its ref was the clock's
millisecond stamp, so reading the same pages twice made two entries. Seven
decisions:

1. **A visit history, separate from the cache (#307).** `VisitHistoryStore`
   (`services/storage/visit_history_store.dart`) holds one `VisitEntry` per
   `VenueRef`: the name and city the menu was shown under, when it was first
   and last opened, how often, and the dish count, keto score and green and
   yellow counts it last had (and, since #591, red; an opening within
   `sameVisitWindow`, 30 minutes, of the last is the same visit, so a reload
   or a second pass does not count again). `HiveVisitHistoryStore` keeps it in a third
   Hive box, `menu_history`, opened by a closure on first use like the
   cache's. An entry never expires. Every method never throws: a broken box
   reads as an empty history, so a bad history degrades the Recent list
   rather than the screen above it. It is a list of menus, like pins and
   notes; nothing in it names who opened them, and it leaves the device
   through nothing (D8).
2. **A visit is recorded only in `MenuController.open` (#312).** "In the
   cache" is not "visited". One successful `open` records one visit, once the
   analysis is settled: the name the menu carries, else the opener's hint;
   the hint's city; the dish count; and, for a completed analysis, its score
   and counts through `VerdictCounts.of`. A null never erases a value an
   earlier visit recorded. A failed fetch records nothing, and neither does
   `refresh`. Before fetching, `open` reads the entry so the header can name
   the venue while the menu loads.
3. **`VenueOpenHint` replaces the route's `String` argument (#307).** The
   venue route's `arguments` were the venue's name as a bare string (#169);
   they are now a `VenueOpenHint {name, city}` (`utils/venue_route.dart`),
   passed by a Discovery card and a Recent row and handed by `app.dart`'s
   route builder to `MenuController.open(hint:)`. A deep link carries none.
   Because names and cities are persisted in the history and read back, a
   menu reopened from Recent shows its name, not its slug, cached or not.
4. **The Recent tab lists the history (#313).** `SavedController` joins
   `VisitHistoryStore.entries()` to the cache by ref into `RecentEntry`s,
   most recently opened first; a cached menu with no visit is not listed.
   A row's numbers prefer the cached copy (the menu as it is now) and fall
   back to the visit's snapshot. Its availability is one of four states:
   kept (pinned); the expiry countdown, "Expired, refreshes when opened"
   once past; "Not on this device, opens online" when nothing is cached; and
   "No longer on this device" for a scan whose cached copy has gone. No
   platform can serve a scan again, so that last row is inert: it cannot
   open, but it can be removed. Removing a row removes both the history
   entry and the cached copy.
5. **A scan can be renamed (#315).** A scan has no name of its own (D18).
   The menu screen's overflow offers "Rename" for a `scan` ref, and a
   long-press on a scan row in Recent does the same: a dialog takes a name
   and a city, each trimmed and blank meaning none, written by
   `VisitHistoryStore.rename`, which never creates an entry. The name and
   city live in the history, never on the `Menu`, so the cache, the
   fingerprint and the ref are untouched. Renaming from the menu screen
   uploads the menu again under the new name and city when the user consents
   (D24); renaming from Recent writes the history only. The controller holds
   the opener's hint (a Recent row's name and city) as the menu's name and
   city from `open` on, and a rename replaces both, clearing included, in the
   header, the source line and the tab title at once (issue #457).
6. **Settings' Clear clears the history (#314).** "Recent menus → Clear"
   empties the cache and the history together, so the tab it is labelled
   after is empty afterwards.
7. **A scan is addressed by its content (#308).**
   `MenuResponseParser.parseScanned` derives the ref the way
   `TextMenuSource` does for a paste (D18): `VenueRef(scan, <8 hex digits of
   TextNormaliser.menuFingerprint of the transcription>)`. The fingerprint
   reads dish text only, so `Dish.page` and the read time never move it; the
   clock now stamps only `Menu.fetchedAt` and `analysedAt`. The same pages
   read twice, or a photograph and a paste of the same dishes, are one cache
   entry and one Recent row.

**What it accepts.**

- **No backfill.** Menus cached before this change have no visit and are not
  listed until they are opened again, and a scan stored under a clock ref is
  listed nowhere unless the same pages are read again, under the new ref.
- **Collisions.** The fingerprint is 32-bit FNV-1a, so two different
  transcriptions could share an entry, exactly as two pastes already could
  (D18); a collision shows the other menu's dishes, never an invented one.
- **`refresh` does not re-snapshot.** A refresh that changes the menu leaves
  the visit's numbers as they were at open; the Recent row shows fresh ones
  only while the cached copy lasts, because it prefers that copy.
- **Scan-gone rows are inert.** A scan's Recent row outlives its only copy
  and says so; the way back is to scan or paste the menu again.

**What it costs.** One more Hive box, and one more interface threaded
through `di.dart` into `AppDependencies.visitHistory` and three controllers
(menu, Recent, Settings). Two store calls per open: one read before the
fetch, one write after. The Recent tab now joins two stores instead of
reading one.

### D24 — A shared menu store: opened menus, keyed by venue, on KetoClub's backend

*(D39: the store keeps no Wolt or 10bis menu, and the app uploads none.)*

*(D46: a scan, paste or website menu is uploaded only once the user has
named its restaurant and ticked "Share this menu with everyone"; a rename
uploads nothing.)*

*(D50: the backend keeps one record per signed-in contributor,
`user_accounts`, the first record keyed by a person. `stored_menus` is
unchanged: still keyed by venue, still with no install id and no uid.)*

*(D55: the analysis stored beside a menu is the server's own, never the
one the upload carries. D56: every upload also spends a server-wide cap,
429 `storeRateLimited` past it.)*

*(Amends §11, D1's and D8's "no server database" framing, D12 and D17.
Issues #306, #309, #310, #311 and #312.)*

**What changed.** Nothing the app saw used to outlive the backend's short
caches: every analysis of a venue lived on one device, and Phase 3's
community work (`backend_plan.md` §5, milestone C) has nothing to attach a
rating to until a venue's menu exists server-side. Seven decisions:

1. **One table, `stored_menus` (#310).** One row per `(source,
   platform_id)`: `venue_name`, `city`, `menu_json` (the client's normalised
   `Menu`), `analysis_json`, `dish_count`, `score`, `first_seen_at`,
   `last_seen_at` and `submission_count` (uploads, not installs). **There is
   no install-id column.** `menu_json` and `dish_count` are replaced on every
   upload; `analysis_json` and `score`, `venue_name` and `city` only when the
   upload carries one, so a rules-only upload never erases a stored model
   analysis.
2. **Two routes (#310).** `POST /v1/menus` upserts: 201 when the row is new,
   200 when it was refreshed. It rejects an `Authorization` header as
   `/v1/chat` does, and checks the body against `MENU_STORE_MAX_BODY_BYTES`
   (1 MiB; `Content-Length` first, then the bytes actually read) before
   anything parses it, answering 413 `payloadTooLarge`. It requires
   `X-KetoClub-Install-Id`, which spends the per-install limiter — the same
   `RATE_LIMIT_*` bucket as `/v1/chat` — and is then deleted from scope: it
   is never passed to `services/menu_store.py` and never logged, not even
   truncated. `GET /v1/menus/{source}/{platform_id}` reads a row back with no
   install id and no quota; the app does not call it yet.
   `MENU_STORE_ENABLED` (default true) mounts the router; false makes both
   routes a plain 404.
3. **One client, `MenuStoreClient` (#309),** in a new rank-0 sub-package,
   `services/community/`, and the only file under `lib/` that may name
   `/v1/menus` (an architecture-test boundary). `BackendMenuStoreClient`
   sends one POST per upload — no retries, no pre-check, a 20 s timeout — and
   refuses a body over `maxMenuUploadBytes` (768 KiB) on the device. It
   answers a sealed `MenuStoreResult` with seven distinct failure reasons,
   none collapsed into another (§10), and logs one line per failure, never a
   body or the install id.
   `MenuUpload.toJson` strips the analysis's `options`: the net-carb limit and
   dietary toggles are personal settings and never travel.
   `NoMenuStoreClient` is the default for any dependency set that does not
   name one.
4. **Every platform uploads (amends D17 for this route only).** `di.dart`
   builds the client from `backendBaseUrl(KETOCLUB_BACKEND_URL)` on every
   platform, not from `menuProxyBase`, which is null off the web. So a phone
   built with a backend URL posts here while still calling Wolt and Gemini
   itself, and reads the install id for this alone. With no URL the client
   answers `notConfigured` with no I/O at all.
5. **When it uploads (#312).** In `MenuController.open`, right after the
   visit is recorded (D23), in the background, and only when the user
   consents to AI analysis and the store is configured — and then only when
   the visit is new, or a language-model (`LlmEngine`) analysis was freshly
   classified in this open, or the cached `LlmEngine` analysis is newer than
   the previous visit (a scan or a background fetch saved it since). The
   analysis rides along only when the model made it, so a menu only the
   rules judged uploads once, on its first visit, with `analysis` null: a
   rules result is never reused, and counting it as news would upload on
   every open. Renaming a scan from its menu screen (D23) uploads it again
   under the new name and city. The result is never shown.
6. **The AI consent covers it.** There is no second switch: the consent D16
   defaults on gates the upload, and its copy now says what is stored —
   `settingsConsentBody` and `settingsConsentBodyDirect` ("The menu, its
   analysis, the venue name and city are also stored on KetoClub's server,
   with nothing that identifies you, so others can find them"), and the Scan
   tab's `scanScreenDisclosureWeb` and `scanScreenDisclosureDirect`.
7. **A venue knows its city (#311).** `Venue.city` is read from Wolt's
   discovery items by `WoltVenueMapper` and carried by `VenueOpenHint` into
   the history and the upload. A scan's city is whatever the user types into
   the rename dialog. No platform menu payload carries a city of its own.

**What it accepts.**

- **Over-disclosure on a phone build without a backend URL.** The consent
  copy is chosen per route (web or direct), not per configuration, so such a
  build says menus are stored on KetoClub's server while it sends nothing.
- **Two limiter hits per open on web.** The upload shares the 5/minute,
  40/day bucket with `/v1/chat`, so a first open spends two units where it
  used to spend one, and an upload can leave the next open's analysis
  rate-limited into a rules fallback.
- **A rules-only menu is stored without an analysis.** The row holds the
  dishes and nothing judged until a consenting device with a model opens it.
- **No hosting yet (#109, §17.6).** The store lives in whichever backend a
  build points at, so until the backend is hosted it is shared only by the
  builds pointed at one developer's `localhost`.
- **Fire-and-forget.** A failed upload is neither retried nor surfaced; the
  next qualifying open sends again.
- **The content is unverified and the guard is spoofable.** Any client can
  post any menu for any venue; the install id is random and spoofable
  (`backend_plan.md` §3.4), which is acceptable while the backend is local
  and is #109's to revisit. *(D55: the verdicts no longer are: the store
  keeps the server's own analysis, never the upload's. The menu text and
  the place still are. D56: a server-wide cap bounds the writes whatever
  install id a client sends.)*
- **A stored name can be replaced, not removed.** A rename that clears a
  scan's name or city uploads null, which the store reads as "keep the last
  one".
- **`score` is null for every upload the app makes.** The backend copies a
  top-level `score` from the analysis and computes none; `MenuAnalysed`
  carries no such field.

**What it costs.** A new `services/` sub-package and its rank entry in the
architecture test, one boundary string, one table, one client, and one more
`AppDependencies` field (`menuStoreClient`) and `MenuController` argument.
A phone build with a backend URL now depends on the backend for something,
though nothing the user sees waits on it.

*(D25 amends rules 4 and 5 of this decision: when a menu's analysis arrived
with its fetch from `/v1/venue-menus` or `/v1/website-menu`, the server wrote
the row itself, so `MenuController.open` uploads nothing unless a
language-model analysis was freshly made on the device in that same open. That
also removes the "two limiter hits per open on web" cost above for backend-served
menus. `/v1/classify`, `/v1/text-menu` and `/v1/scan` never write the store;
the client's own upload covers a pasted or scanned menu.)* *(Amended by D31:
"a model analysis" now means an analysis that counts, `llm` or Keton
(`model`), on both sides (`countsAsAnalysis` in Dart, `counts_as_analysis` in
Python, #518). A Keton analysis is stored and uploaded like an LLM one; a
rules result still never is.)*

### D25 — The backend serves complete results on every platform; the device stays the fallback

*(D39: `/v1/venue-menus` and `/v1/venues/*` are removed; the backend fetches nothing from Wolt or 10bis. `/v1/classify`, `/v1/scan`, `/v1/text-menu` and `/v1/website-menu` stay.)*

*(Amends D2, D11, D15, D17, D19 and D24. Issues #318 and #319 and their
sub-issues #320–#335. Written after waves 0–4 landed on `claude/d25-wave-4`.)*
*(Amended by D31: the server's engine order for a text menu is chosen by
`CLASSIFIER_ENGINE`. `off` is the order below, cache, Gemini, rules; `keton`
is cache, Keton, rules, with no Gemini call. Points 3, 7 and 8 read "a
language-model analysis" as "an analysis that counts", LLM or Keton. Scans
(point 4) are unchanged.)*
*(D32: no step on any route calls Gemini. `off` answers a text menu with the
rule engine stamped `notConfigured`; `/v1/scan` answers 503 `notConfigured`;
the device's fallback is the rule engine for text and nothing for scans, and
`FallbackMenuClassifier`, `FallbackScannedMenuClassifier` and
`FallbackChatClient` are deleted.)*

**What changed.** Until D25 the backend was a passthrough that only the web
build used for menus and analysis: it forwarded Wolt's bytes and one Gemini
completion, and every parser, prompt and rule lived in Dart on the device. A
phone with no Gemini key was rules-only, and nothing a device computed was
shared. D25 moves the whole read-and-classify pipeline behind the backend, so a
client with a backend URL asks for a *complete result* in one request, on
every platform, and keeps the Dart code as its fallback. Nine decisions:

1. **Seven routes, camelCase bodies (#321, #333–#335).** All require
   `X-KetoClub-Install-Id` and refuse an `Authorization` header; the contract
   is `backend_plan.md` §3.3.
   - `GET /v1/venue-menus/{wolt|tenbis}/{id}?classify&netCarbLimitGrams&constraints`
     — the platform's menu, mapped, and with `classify=true` analysed.
   - `POST /v1/classify {menu, options}` — an analysis of a menu the client holds.
   - `POST /v1/scan {pages, options}` — photographed or PDF pages, transcribed
     and classified in one Gemini request (D15, D22).
   - `POST /v1/text-menu {text, options}` — a pasted menu (D18), read and
     analysed. **No caller in `lib/` yet:** the Scan tab still pastes on the
     device, so this route exists for the day it should not.
   - `POST /v1/website-menu {url, options}` — a restaurant's own site (D19).
   - `GET /v1/venues/nearby` and `POST /v1/venues/search` — Wolt discovery,
     mapped to `{venues: [Venue]}`.

   The bodies carry the Dart `Menu`, `MenuAnalysed` and `Venue` JSON key for key
   (nulls included), so the client's `tryFrom` reads them as if it had made
   them. The returned analysis carries the **request's own options** and
   `schemaVersion` 1, which is what lets `MenuController`'s reuse check accept
   it. Options are `{netCarbLimitGrams: 1..50, dietaryConstraints}`, each
   constraint one of the three Dart prompt fragments verbatim (422 otherwise:
   free text would otherwise reach the system prompt under the server's key).
   Consent is not a field: calling a route that analyses *is* the consent, so
   the client never calls one without it (point 5).
2. **A Python port, pinned by a golden corpus, with Dart as the source of
   truth (#320, #322–#326).** `backend/app/keto` (vocabulary, normaliser,
   fingerprint, rules, heuristic, prompt, parser, text menu, dish kind, score,
   wire models), `backend/app/platforms` (the Wolt and 10bis menu mappers and
   the Wolt venue mapper) and `backend/app/website` (locator, JSON-LD, HTML
   reader) reproduce the Dart behaviour. Nothing in Python is the reference:
   `tool/golden` runs the **real Dart code** over a fixed corpus and writes 14
   JSON documents to `backend/tests/fixtures/golden/`; `test/golden/
   golden_drift_test.dart` fails when the committed files differ from a fresh
   export (so CI catches a Dart change that forgot the goldens), and
   `flutter test --dart-define=UPDATE_GOLDEN=true test/golden` regenerates them.
   The Python tests (`backend/tests/test_golden_*.py`, run by `backend/check.sh`)
   replay every entry — thousands of strings, dishes, menus, replies and
   pages — and must reproduce them with no skips. `backend/app/keto/
   vocabulary.json` is a byte copy of the golden `vocabulary.json`, so the
   Dart `constants.dart` stays the one place the keto vocabulary is written.
   The port had to reproduce Dart's quirks rather than Python's (`re.ASCII` for
   Latin `\b`; the `regex` module for `\p{}`; UTF-16 code units for lengths,
   caps and the FNV fingerprint; Dart's `trim`, lowercasing and rounding); the
   list is in the module docstrings and the golden tests. Building the corpus
   found one Dart bug, fixed in the same wave: the 300-unit caps on `why` and
   a question's answer could cut a surrogate pair in half, leaving a lone
   surrogate that is not valid UTF-8 and so could not be sent to or stored by
   the backend (#320). The cut now backs off one unit.
3. **The fallback rule: fall through only when the backend could not answer at
   all (#327, #328, #329, #331).** Wrapped in the same interface the app
   already used, each chain asks the backend first (`di.dart`'s `*For` selectors):
   menus `FallbackMenuAdapter` (§6.1), text classification and scans
   `FallbackMenuClassifier`/`FallbackScannedMenuClassifier` behind their
   routers (§6.2), venue search `FallbackVenueSearchService` (§6.5), menu
   questions `FallbackChatClient`. What falls through, and what is reported:
   - Menus: `backendUnreachable` and `offline`. Every other reason is the
     platform's or the site's own answer, which the device would only hear again.
     A website's PDF the server could not read at all (a 502 `notConfigured`,
     `timeout` or `rateLimited` from `/v1/website-menu`) reads as
     `backendUnreachable`, as the same failure falls through on `/v1/scan`; a
     502 `badResponse` and a 422 `noDishesFound` stay `websitePdfUnread`
     (#465). When the device then fails with `websitePdfUnread` too, that is
     reported: it names what to fix.
   - Classifiers and chat: `notConfigured`, `backendUnreachable`, `timeout`,
     `rateLimited`. `offline`, `badResponse`, `noDishesFound`, `consentWithheld`
     and the key reasons are returned as they are.
   - Venue search: `backendUnreachable`, `timeout`, `rateLimited`.
   - If the fallback fails too, the **primary's** failure is reported (it was
     the first and better explanation) — except a primary that only said
     `notConfigured` (no backend URL, or the fallback is the only engine that
     tried), where the fallback's is. A venue search always reports the primary's.
   - A **server-stamped rules result is an answer**, not a failure: when
     Gemini fails on the server, the text routes return the ported heuristic
     stamped `{kind: rules, reason}` (`notConfigured`, `offline`, `timeout`,
     `rateLimited`, `badResponse`) exactly as `RoutingMenuClassifier` would, and
     the device does not ask the model again. Only an empty analysis bucket on
     a route whose sole product is the analysis (`/v1/classify`, `/v1/text-menu`,
     `/v1/scan`) is a 429 that sends the device to its own engine; on
     `/v1/venue-menus` and `/v1/website-menu`, which also fetched a menu, the
     menu is kept and the rules are stamped `rateLimited`.
4. **No rules fallback for a scan, as in D15.** `/v1/scan` has none: the rule
   engine needs text, so a Gemini failure is `/v1/chat`'s status and reason
   (503 `notConfigured`, 502 `offline`/`badResponse`, 504 `timeout`, 429
   `rateLimited`), a reply naming no dish is 422 `noDishesFound`, and every scan
   spends the analysis bucket, since images never reach a cache. The pages are
   forwarded to Gemini and dropped; no log line carries more than their count.
   `scanScreenFailureServerNotConfigured` is the copy for a server with no key.
5. **Consent is still checked first, on the device.** Both routers
   (`RoutingMenuClassifier`, `RoutingScannedMenuClassifier`) run their consent
   and connectivity rules *before* the backend chain, so withheld consent sends
   nothing anywhere. A menu fetch has no router in front of it, so
   `FallbackMenuAdapter.usePrimary` reads the user's AI-analysis consent per
   fetch: the backend's menu routes analyse what they read, and without consent
   the device reads the menu its own way. Venue search is not consent-gated
   (it carries no dish text) but does send a position to the server (§6.5, §11).
6. **The quick score is exempt (#331).** Discovery's rules-only quick score
   (D13, D21) must never cause a server classification for a venue nobody opened.
   `AppDependencies.estimateMenuRepository` is a second `CachedMenuRepository`
   over the **direct** adapters and the **same** Hive cache as the menu
   repository (with no backend URL the two are one object), so a menu the quick
   score read is the menu screen's too and the reverse.
7. **The analysis cache and the analysis bucket (#333).** `analysis_cache` holds
   a complete **language-model** analysis per menu fingerprint, model, schema
   version and options for 7 days (`ANALYSIS_CACHE_TTL_SECONDS`, §6.4); only
   LLM results are written. A separate per-install bucket, 10/minute and
   60/day (`ANALYSIS_RATE_LIMIT_PER_MINUTE`/`_PER_DAY`), is spent **only
   when a Gemini call is about to be made** — never on an analysis-cache hit,
   never for a rules-only result, never for an empty menu, never when the
   server has no key. It is separate from the chat bucket (5/minute, 40/day,
   shared with `POST /v1/menus`), which is why a first open no longer spends
   two units of one bucket. `POST /v1/classify` is capped at 768 KiB
   (`CLASSIFY_MAX_BODY_BYTES`, 413 `payloadTooLarge`) and `/v1/scan` at a body
   sized from `VISION_MAX_IMAGES` × `VISION_MAX_IMAGE_BYTES`, both before any
   parsing.
8. **The D24 upload is skipped when the analysis came with the fetch (#331).**
   `/v1/venue-menus` and `/v1/website-menu` write `stored_menus` themselves when
   they return an analysis (the menu and the analysis without `options`, keyed
   by venue, never by install id; a store failure is logged and swallowed).
   As in D24's client rule, only a model analysis is stored: a rules result
   never replaces a stored model analysis, nor the menu that analysis
   describes (#688: a stored menu and its analysis are replaced together).
   `MenuFetched.analysis` tells `MenuController.open` the analysis arrived with
   the fetch, so it uploads nothing unless a model analysis was freshly made
   on the device in the same open. `/v1/classify`, `/v1/text-menu` and `/v1/scan`
   never write the store.
9. **Disclosure follows the route (#330).** `AppDependencies.backendConfigured`
   selects `settingsConsentBodyDirectViaBackend`, `settingsKeyBodyViaBackend`
   and `scanScreenDisclosureDirectViaBackend` on a phone with a backend URL: dish
   text and scan pages go to KetoClub's server first and the user's own key is
   used only if the server cannot be reached.

**What it accepts.**

- **Wolt may throttle datacenter IPs.** The platform fetch now leaves from
  wherever the backend runs, not from the user's phone. The direct adapters stay,
  deliberately, as the fallback, and `FallbackMenuAdapter` falls back on
  `offline` (a connect failure or timeout reaching the platform) for this
  reason. But the server answers any non-2xx from the platform other than a 404
  (a 403 or 429 from a blocked IP, Wolt's 410) as 502 `platformChanged`, which
  does **not** fall through: a Wolt block of the server's address would show the
  user "Wolt changed its menu format" instead of reading the menu from the
  phone. Whether Wolt does this to a server is unobserved.
- **The venue and 10bis goldens are synthetic.** `wolt_venues.json` and
  `tenbis_menu.json` replay synthetic payloads (#38, #44 are still open); the
  Wolt menu golden uses the one real recording. The port is proven equal to
  the Dart mappers on those inputs, not equal to what Wolt or 10bis really send.
- **The server pays for every analysis.** Every platform's classification is
  now the operator's Gemini quota (the trade D12 made for web, extended to
  phones), rationed by the 10/60 bucket and softened by the 7-day cache. A phone
  with a key still has a way out of an empty bucket (its own quota); a web
  build's is the chat route's smaller bucket, then rules.
- **The backend is still unhosted (#109, §17.6).** A build with a backend URL
  works only against a backend someone runs; with an unreachable one every
  call is one failed round trip before the device engine starts (the call is
  the probe, D11), up to the 120 s menu timeout in the worst case.
- **`prompt.py` is byte-coupled to the Dart prompt.** The system prompt is part
  of `/v1/chat`'s completion-cache key, and the model must see what the goldens
  pin. The analysis cache's key omits the prompt text, so a prompt or parser
  change that should retire stored analyses needs a `schemaVersion` bump (and
  D22's cost of losing cached scan pages) or waits out the 7 days.
- **Two copies of the logic in two languages.** Each Dart behaviour change to the
  vocabulary, normaliser, rules, prompt or parser is a Python change too. The
  drift test catches the Dart side forgetting the goldens; the replay catches
  the Python side forgetting the port; nothing catches someone editing both
  to agree on a wrong answer.
- **Known gaps in the port.** Dart's `List.sort` is an unstable quicksort above
  33 elements and Python's is stable, so a dish with more than 33 rule matches
  and two at one offset could order its sentences differently (no corpus dish
  reaches it, `app/keto/rules.py`); the 10bis mapper's category-id fallback for
  a name with no letter or digit uses Dart's `String.hashCode`, which was
  hand-ported and is verified by no golden (`app/platforms/_dart.py`).
- **Unverified end to end.** No backend-served menu, classification, scan or
  website read has run against a live backend with live Wolt and Gemini.
  `flutter drive` could not complete in the build environment, so the two flows
  `backend_classify_flow_test.dart` and `backend_fallback_flow_test.dart` are
  proven under `flutter-tester` only (`CLAUDE.md`, "What is NOT verified yet").
- **The consent copy says the position goes "to Wolt" and is "not stored"**
  on every build; with a backend, the position passes through KetoClub's
  server first (§11, §17.7).

**What it costs.** About 7,400 lines of Python (`backend/app/keto`,
`platforms`, `website`, the services and six routers) and 14 committed golden
documents of about 137,000 lines that must be regenerated on any change to the
Dart logic; a second test suite that replays them; six new client files
(`BackendMenuAdapter`, `FallbackMenuAdapter`, `BackendMenuClassifier`,
`BackendScannedMenuClassifier`, `fallback_classifiers.dart`,
`BackendVenueSearchService`) and a `FallbackChatClient`; six new
architecture-test host-string boundaries; one `AppDependencies` field for the
estimate repository and one for `backendConfigured`; and `MenuFetched.analysis`
now meaning "the backend answered with this" as well as "a website PDF was read".

### D26 — Discovery looks around a place the user chooses, and filters by distance

*(Issue #443. Extends D13 and §6.5; reverses nothing.)*

**What changed.** Discovery could look around one place only: wherever the
device said it was. That left search by name as the only way in whenever
location was refused, unavailable (a browser on `http`), or simply not where
the user meant to eat. And a nearby list was sorted nearest first but could
not be narrowed to "walking distance". Two decisions:

1. **A chosen place stands in for the device position.** The header's
   "Choose a location" action, and the same action on the location-denied and
   location-unavailable cards, opens `LocationPickerSheet`: "Use my current
   location" above a searchable list of cities. `VenueSearchController.
   choosePlace(KnownPlace)` sets `position` to the city's centre and runs the
   ordinary `VenueSearchService.nearby` there, so the remembered nearby list,
   card distances, the bias of a search by name, the quick score (D21) and
   the D25 fallback chain all behave as they do for a device position. The
   header names the city in the UI language. The choice is written to
   `AppSettings.discoveryPlaceId` and restored by the controller's first
   `load`, which then lists the city's venues once, only while the screen is
   untouched. `locate` returning a position clears both the chosen place and
   the saved id; a refusal or failure leaves them, and — because the denied
   card has no room while a list is on screen — the screen says so in a snack
   bar. No permission is requested anywhere on this path.
2. **A distance filter, kept apart from the chips.** Once there is a position
   of either kind, the chip row starts with a chip reading "Any distance" or
   "Within N km" that opens a menu of `discoveryRadiusOptionsKm` (1, 2, 5,
   10). `radiusKm` is not a `DiscoveryChip`: it is a number, not an on/off,
   and it survives a new result list where the chips are cleared, because a
   filter about where the user is should not drop when they type a name. A
   venue with no coordinates is hidden while a distance is picked. Changing it
   cancels a running quick score and starts the automatic one over what is
   now in view, exactly as a chip change does, so no menu is fetched twice.

**Why a bundled list and not a typed address.** Turning an address into
coordinates needs a geocoder. None is in use; adding one would be a new
outside host (and a new architecture-test boundary), a new failure mode on a
screen whose point is to work when location does not, and would send what the
user types to another company. §6.5 already defers reverse geocoding for the
same reason. A list of 42 cities works offline, on every platform, with no
permission and no dependency, and covers the area Wolt Israel and 10bis
serve. Place names are data — a proper noun in each UI language on the model
itself — not UI copy, the same exception to "no user-facing literal in Dart"
that the keto vocabulary makes (§12).

**What it accepts.**

- **A city centre, not a street.** Coordinates are approximate centres, so
  "Within 1 km" around a chosen city means the middle of town. A user who
  wants their own street still uses the device position.
- **Israel only.** A Wolt link from another country still opens by paste; the
  picker does not offer its cities.
- **The picked distance is not saved across launches**, where the chosen city
  is: filters are session state everywhere in the app, and a restored list
  that opens already narrowed would read as "few restaurants here".
- **A saved id the list no longer holds is ignored**, not migrated. An id
  already shipped must never be reused for another place
  (`known_places.dart` says so).
- **With a backend URL the city's centre reaches KetoClub's server** on the
  way to Wolt, as a device position does (D25, §17.7). It is a published city
  centre, not the user's whereabouts.
- **Evidence.** Unit, widget and flow tests against fakes only. No phone or
  browser has run the picker, and no live Wolt search has been made at a
  city centre: whether Wolt answers a centre with as full a list as it does a
  residential address is unobserved.

*(Amended by D28, issue #449: the picker also finds a street, through a
geocoder, on an explicit tap only. "A city centre, not a street" and the
reasoning under "Why a bundled list" still hold for the city list, which
stays the offline, no-network path.)*

**What it costs.** Two small files of data and model (`models/place.dart`,
`utils/known_places.dart`), one widget (`location_picker_sheet.dart`), one
`AppSettings` field decoded by the "added later" rule, three controller
members (`choosePlace`, `setRadius`, the restoring `load`), eight ARB keys in
each language, and `locate` now completing with the device's answer.

### D27 — The Discovery list is built lazily

*(Issue #446. Reverses the "plain `Column`" choice of the Discovery screen
and of `VenueGrid`, D20; changes no behaviour a user can name except speed.)*

**What changed.** The Discovery page was one `SingleChildScrollView` over a
`Column` holding every venue card, each row of the grid wrapped in
`IntrinsicHeight`. The screen's own comment gave the reason: "a search
answers a few dozen venues at most, and every card is then in the element
tree for tests and for screen readers alike." A real nearby search around
Herzliya answers **334**. All 334 cards were built, laid out and painted when
the list arrived, and again on every `notifyListeners` of
`VenueSearchController` — once per quick-score result (D21), per chip tap,
per keystroke — because the whole screen watches the controller. All 328
venue photos (44 MB) were requested in one burst. D26 made it visible on
launch, by restoring a saved city's list with no tap.

Now the page is a `CustomScrollView`. Everything above the list is one box
sliver; the cards are a `SliverVenueGrid`, which lays rows out exactly as
`VenueGrid` does (one, two or three columns, the row gap, a row's cards
stretched to its tallest, a short last row keeping its cards' width) but
builds only the rows on or near the screen, through a `SliverList`. The scroll
view's cache extent is 1,200px, about three rows, so a card just under the
fold already has its photo. The eager `VenueGrid` stays for the three loading
skeletons, and both grids build a row through one shared function so they
cannot drift apart.

**Measured**, on the same 334-venue list, web build, a visible tab in headless
Chrome driven over the DevTools protocol:

| | Debug before | Debug after | Release before | Release after |
|---|---|---|---|---|
| Main thread blocked after the list arrives | about 21 s | 2.3 s | 8.5 s | 0.4 s |
| Longest single block | 4.3 s | 0.3 s | 1.35 s | 0.12 s |
| Tapping a chip | 1.2–3.5 s | 0.2 s | 0.6–0.9 s | 0.07–0.12 s |
| Typing one letter | about 1.8 s | 0.1–0.5 s | about 10 ms | 7–21 ms |
| Photos requested on arrival | 328 (44.4 MB) | 15 (1.8 MB) | 328 (44.4 MB) | 15 (1.8 MB) |

**What it accepts.**

- **A card far below the fold is not in the element tree**, as on the menu
  screen. A test scrolls to it. And a sliver wholly under the fold is
  "offstage" to a test finder even when its cards are built in the cache:
  flows call `showVenueList` (`flow_support.dart`) before looking for a card,
  and a scroll moves a sliver's children only once a frame has laid the page
  out, so `ensureVisible` needs a pump before a tap.
- **Fast scrolling in a debug build is less smooth than it was.** Rows are
  built as they come into view: a debug build scrolled at about 120 fps once
  everything existed and now scrolls a 3,000px-per-second fling at 40–50 fps,
  with hitches up to 190 ms. A release build holds about 115–128 fps.
- **The scroll extent of rows not yet built is an estimate**, so the scroll
  bar's thumb can shift a little as rows of different heights are built.
- **The screen still watches the whole controller.** A notification now
  rebuilds a screenful of cards, not hundreds, which was enough; a per-card
  listener was not needed and was not added.
- **Each photo is still tried as a fetch first** (it fails on CORS, then
  loads as an image), and still at full size. There are now 15 of them, not
  328.
- **Evidence.** Unit, widget and flow tests, and the measurements above on
  one list from one machine. No phone has run it.

**What it costs.** `SliverVenueGrid` beside `VenueGrid`, a screen `build`
split into slivers, and four flows that bring the list into view first.

### D28 — A street as the custom location, found by a geocoder on an explicit tap

*(Issue #449. Amends D26; extends D25's fallback pattern to a new outside
host.)*

**What changed.** D26 let the user look around one of 42 bundled cities,
which puts "Within 1 km" at the middle of town. A user who is planning a
meal near their office, or whose browser cannot give a position, needs a
street. The location picker now offers one more thing beneath the city
list: once the trimmed text is at least three characters, a single action
reading "Search streets for “…”", with a caption naming where the text
goes. Tapping it runs one street search; the picker shows progress, then up
to six matches by label, or "no street found", or a failure with its own
copy and a retry. Picking a match closes the sheet and
`VenueSearchController.chooseStreet` looks around it exactly as
`choosePlace` looks around a city: the same `VenueSearchService.nearby`
call at the street's coordinates, the same `position` for card distances,
the distance filter and a search by name, and the header shows the label.

**The provider.** Photon (`photon.komoot.io`), komoot's public geocoder
over OpenStreetMap data: no key, no account, and it answers every origin
with `Access-Control-Allow-Origin: *` (checked 2026-11-12), so a browser
can call it without a proxy. One request per search:
`GET /api/?q=…&limit=15&lang=…&bbox=34.2,29.4,35.9,33.4&layer=house&layer=street`,
with `lang=en` under English and `lang=default` otherwise (Photon has no
Hebrew; `default` gives the local, mostly Hebrew, names). On a phone the
request carries `User-Agent: KetoClub/1.0 (+https://github.com/NoaMcDa/KetoClub;
place search)`, the backend's `GEOCODER_USER_AGENT` default: Photon's
public instance answers `403` to Dart's default `User-Agent` (found in a
live check; the recorded fixtures came from a script with its own). In a
browser the header is left out, as the Wolt adapter and the website
fetcher leave theirs out — a page cannot set it — and the browser's own is
sent. The reply is
mapped by one rule set, implemented twice and kept identical —
`services/place/photon/photon_place_mapper.dart` on the device and the
backend's own port: keep a feature only in `IL`, of type `house` or
`street`, with two finite coordinates; name it `"<street> <number>,
<city>"` (`street` for a house, `name` for a street, either only when it
has a letter; a house without one is named by its own `name` and no
number, and dropped without that either, #599; `city`, else
`district`); then skip a place when one already kept has the same label,
or the same street and house number (trimmed, lower-cased; no number
matches only no number) within 0.003° of latitude and of longitude —
Photon returns one address under several spellings of its city, and one
street in several segments — and keep the first six.

**Routing.** As D25 does for every other outside call: with
`KETOCLUB_BACKEND_URL`, `FallbackPlaceSearchService` asks
`BackendPlaceSearchService` (`POST /v1/places/search`, `{query,
language}`, the install id header and nothing else identifying) and falls
through to `PhotonPlaceSearchService` only on `backendUnreachable`,
`timeout` or `rateLimited`. A `404` (a backend without the route: older, or
with `PLACE_SEARCH_ENABLED` off) and a `400` (the route's `badResponse` for a
missing install id) read as `backendUnreachable`, as
`BackendVenueSearchService` reads them, so they reach Photon too; without a URL, Photon alone, on every platform.
Failures are a sealed `PlaceSearchResult` with five reasons (`offline`,
`timeout`, `rateLimited`, `backendUnreachable`, `providerChanged`), each
with its own copy in both languages.

**The explicit-action rule.** Typing filters the bundled cities on the
device and sends nothing anywhere — not debounced, not on submit. The text
leaves the device only on the tap, and the caption under the action says
where: "KetoClub's server and Photon, an OpenStreetMap search service" in
a build with a backend, "Photon" in one without. Choosing a city still
makes no request at all. This is the difference from the venue search by
name, which runs as the user types: that text goes to the platform the
user is already searching, this text is about where the user is.

**What leaves the device, and what is stored.**

- On the tap, the trimmed query (2 to 120 characters) and the UI language
  go to KetoClub's backend with the install id (its rate-limit key), or to
  Photon with neither. Nothing else: no position, no key.
- On a pick, only the street's latitude and longitude leave the device,
  as the nearby search that already exists (D25 sends that to KetoClub's
  server on the way to Wolt, as it does a device position or a city
  centre).
- The chosen street — label, latitude, longitude, never the city or the
  query — is `AppSettings.discoveryStreet`, in `shared_preferences` on the
  device. It and `discoveryPlaceId` are never both set: choosing either
  clears the other, a found device position clears both, a refused one
  keeps them, and a record holding both reads back as the city. The first
  `load` restores it as it restores a city. It is never logged
  (`StreetPlace.toString` names no place) and never sent beside the
  install id except as the nearby search's coordinates.

**What it accepts.**

- **A new outside host.** Photon sees what the user types when there is no
  backend, or when the backend cannot answer. That is why the action is
  explicit and captioned. Photon's public instance is a fair-use service
  with no SLA; heavy use would need our own instance, which is what the
  backend's `GEOCODER_BASE_URL` setting is for.
- **Coverage is OpenStreetMap's.** A street OSM does not know is "no street
  found"; Hebrew and English spellings both work only as far as OSM's
  names do.
- **An older or switched-off backend costs a round trip.** A backend
  without the route answers `404` and the app then asks Photon, so street
  search works with any backend, at the price of one wasted request per
  search. Only `providerChanged` (an unexpected status or body) and
  `offline` stop at the backend.
- **Evidence.** Unit tests (the mapper against two recorded Photon replies,
  `test/fixtures/photon/`, and hand-built edge cases; both HTTP clients
  against a mocked `http.Client`; the fallback; settings; the controller),
  widget tests of the picker in both languages, and a flow test under
  `flutter-tester`. On 2026-11-12 a throwaway `flutter test` (plain `test()`,
  real HTTP, not committed) ran `PhotonPlaceSearchService` with the phone's
  `User-Agent` against the live instance: "Dizengoff 50 Tel Aviv" in English
  gave one place ("Dizengoff 50, Tel Aviv"), and the Hebrew "Herzl 10 Tel
  Aviv" the same six labels the recorded fixture maps to. A separate check
  ran `BackendPlaceSearchService` through a local backend to Photon. No street
  search has run in a real browser or on a device.

**What it costs.** One services sub-package (`services/place/`, rank 0,
five files), one model (`StreetPlace`), one `AppSettings` field decoded by
the "added later" rule, three controller members (`chooseStreet`,
`searchStreets`, `canSearchStreets`), an optional `AppDependencies` field,
two architecture-test boundaries, and eleven new ARB keys in each language
(one changed: the picker's field now reads "Search for a city or a
street").

---

### D29 — Loading states are one designed family: three foods in orbit

*(Issues #450, #451. Reverses #63's "never animated" note on the skeletons.)*

**What changed.** Every wait looked the same and said little: a blank cream
page with the word "KetoClub" while the web build downloaded, then static grey
shapes, or a plain spinner. The waits were designed as one family first, on a
design canvas in the KetoClub palette (five artboards, light and dark, with a
reduced-motion toggle), then built:

- **The orbit** (`widgets/keto_loader.dart`, `KetoOrbit`): a steak, a fried egg
  and a lettuce leaf (`widgets/keto_foods.dart`, flat drawings on a 48 × 48
  grid in `LoaderColors`) going round a dashed ring once every 3.6 s, upright
  all the way, each with a 2 px bob of its own. Below 30 px it is three dots
  in the foods' colours.
- **The web splash** (`web/index.html`) draws the same three shapes, inline
  SVG and CSS with no request of their own, round the KetoClub mark.
- **A screen's first wait** (`KetoLoader`): the orbit, the status in bold, and a
  line of **kitchen talk** under it ("Checking the sauces…", five lines,
  English and Hebrew, a new one every 2.4 s). Explore's locate and search show
  it over the venue skeletons; the "Ask about this menu" sheet shows it alone.
  *(D61: neither wait exists any more, so `KetoLoader` is deleted; the strip
  below, which uses the same orbit and kitchen talk, stays.)*
- **A wait beside content** (`KetoLoaderStrip`): a 44 px orbit, the status and
  kitchen talk on one card. The menu's fetch shows it over the dish
  skeletons, and `AnalysisProgressRow` (menu and scan) is now one.
- **Skeletons sweep**: each block gets a 40%-wide highlight in
  `LoaderColors.sweep` crossing it in 1.6 s of a 2.2 s cycle, from the reading
  side (right to left in Hebrew). No package.
- **The quick score** shows the dots in its button and an `EstimateProgress`
  bar under it, one segment per restaurant up to 24, a continuous bar past that.

**Rules the family keeps.** A screen reader hears one stable status, as a live
region, from the `KetoLoader`/`KetoLoaderStrip`'s own `Semantics`; the orbit,
the kitchen talk, the skeletons and the progress bar are excluded. Reduced
motion (`MediaQuery.disableAnimations`, `prefers-reduced-motion` on the splash)
holds everything still: the foods at twelve, four and eight o'clock, no bob, no
sweep, the first line of talk. Each animation lives in the widget that shows
the wait, so it stops the moment the wait ends; an idle screen schedules no
frames. Every colour is a token (`AppTokens`, `LoaderColors`), pinned on the
splash by `test/web_shell_test.dart`.

**What it accepts.**

- **A test that holds a wait open cannot `pumpAndSettle`**, since the orbit
  never settles. The existing tests already pumped single frames there; the new
  ones do too.
- **The shapes are drawn twice**, as Flutter `Path`s in `keto_foods.dart` and as
  SVG paths in `web/index.html`, from the same coordinates. A change to one
  must be made to the other.
- **The phones' launch screen is unchanged**: it is the operating system's and
  cannot move. The orbit appears from the first Flutter frame.
- **The splash has no words but "KetoClub"**: it is shown before Dart runs, so
  it cannot know the UI language. It is announced as "Loading KetoClub".
- **Evidence.** Unit, widget and flow tests, and screenshots of the web splash
  and Explore's wait from a debug web build in Chrome. No phone has run it.

**What it costs.** Two widget files, one theme extension and twenty tokens,
five ARB keys in each language, a stateful skeleton block, and the splash's
inline SVG.

---

### D30 — The rule engine reads a drink's heading and skips upsell groups

*(Issues #273, #274, #276, #469, #470, #472–#475. Amends §6.1, §6.2 and D21.)*

**What changed.** A QA pass replayed 18 real Wolt menus through the rule
engine and found it judging dishes by text that does not say what they are.
Besides vocabulary (desserts, sushi, beer brands, plural and construct forms),
three rules now read more than the dish's own words:

- **A drink takes its heading's base** (`headingDrinkBase`,
  `utils/dish_kind.dart`; #474). A drink (D21's kind) under a beer, juice or
  shake heading (`drinkHeadingBases*`) is red with that base unless its name is
  a plain drink (wine, water, spirits) or carries a zero, diet or no-sugar word.
  "היינקן" under "בירות" and "תפוז" under "מיצים טבעיים" were green. The
  heuristic classifier now walks categories, so it knows each dish's heading.
- **An upsell group is not read** (`TextNormaliser.isAddOnOptionGroup`; #475).
  A group whose name holds an `optionAddOnGroupWords*` phrase ("תוספות
  בתשלום", "תרצו להוסיף…?", "Add a drink", "A small discount") is left out of
  the rules text, the filling check and the choice-of-dough check. A required
  choice ("בחרו תוספת") still counts. `dishSearchText`, and so
  `menuFingerprint`, is unchanged.
- **A choice of pasta is the base** (#473): an option group naming pasta or
  noodles beside a choice word is read like #447's choice of dough.
- **A starch named alone is the dish** (#276): rice, purée or fries named alone
  is red unless the description names a protein; a bread keeps #191's filling
  rule. The name-wide keto substitutes (`ketoSubstituteNameWords*`, #273) and
  the regular English plural on every base (#274) also land here.
- **A non-edible line is named as such** (`extraNameWords*`, #472): cutlery,
  candles and greeting cards are extras under any heading.

**What it accepts.** A heading is evidence only for drinks; food is never
reddened by its heading. An alcohol-free beer under "Beers" stays red (it is
still malt). An upsell word in a required group's name ("Extra side") hides
that group. The Python port and the goldens move with every rule (D25).

### D31 — Keton answers text menus on the backend

*(Amends D2, D12, D24 and D25. The owner's decisions of 2026-12-01 (#512).
Epic #511; issues #513–#518, #521–#531, #533, #535, #536, #539, #544–#548,
merged on `claude/keton-epic`. Written while #520, #532, #534, #537, #538,
#540, #542 and #543 were still open. **Amended after #541 on 2026-12-07**:
#520, #532, #537 (its desk part), #538 and #508 merged afterwards and "Unverified
beyond one laptop" and "Not built, and not decided" below now say what is in
the tree. #534, #540, #542 and #543 are still open. This entry records what is
in the tree, not what was planned.)*
*(D32: "the Gemini code is not deleted" no longer holds; Gemini is removed
from the app and the backend. `off` now answers the rule engine stamped
`notConfigured`, scans and website PDFs no longer reach Gemini, an empty
Keton bucket on `/v1/classify` and `/v1/text-menu` is a 200 rules
`rateLimited` result, and the "Ask about this menu" action is deleted.)*

**What changed.** Until D31 every analysis of a text menu was Gemini's or the
rule engine's. D31 adds a third engine on the backend: **Keton**, a dish
classifier KetoClub trained itself on labelled Israeli Wolt menus, exported
to ONNX and run on the server's CPU. The decisions:

1. **The classifier is Keton, first served as version 0.4.** Its stamp on the
   wire is `ModelEngine {kind: "model", model: "keton", version: "0.4"}` (#514;
   `ModelEngine` in `lib/models/analysis.dart` and `backend/app/keto/models.py`),
   the version taken from the bundle's model card. The engine chip reads
   "Keton 0.4" from the stamp (#528). The bundle was exported on 2026-12-01
   from the training run `tags_v2_tags_r1/seed_2026` by
   `ml/tags/export_onnx.py` (#515), and its parity check against PyTorch
   passed with 0 decision changes on the 512 dev dishes it compares
   (`parity` in the card). The bundle lives outside git.
2. **No Gemini in the Keton path.** With `CLASSIFIER_ENGINE=keton`, the
   server's order for a text menu is: the analysis cache, Keton, then the rule
   engine (#527; `engine_plan` in `backend/app/services/classify.py`,
   `backend/app/services/keton_classify.py`). Nothing on that path calls
   Gemini, falls back to it or reads its key; with no bundle loaded, or for a
   source not in `KETON_SOURCES` (default `wolt`, #536; every source with a
   converter since 2026-12-03, #504), the rule engine
   answers, stamped `notConfigured`. The Gemini code is not deleted and not
   edited. With `CLASSIFIER_ENGINE=off` (the default and the kill switch) the
   server answers exactly as before D31 and loads no bundle. **Scans are
   unchanged**: `/v1/scan` and a website's linked PDF stay on Gemini's vision
   path. The device chain is unchanged on every platform (§6.2).
3. **Only the fp32 ONNX graph** is exported, served and published (the
   publishing decision is below). There is no quantised variant and no setting
   to choose one; `tools/model_int8.py` (#508) makes an int8 graph only to
   measure it, and the loader opens an int8 card only when a tool asks.
4. **One standard dish input, one validator** (#544). Every source is
   converted to the Keton dish input JSON (§6.1) by one converter per source
   (`wolt` #516, `tenbis` #545, `scan` #546, `website` #547), validated by
   `validate` in `backend/app/model/dish_input.py`. A dish that does not
   validate goes to the rule engine; its verdict sits inside the Keton
   analysis. The dish text Keton reads is built from that input by
   `dish_text.py` (#521), byte for byte as training built it.
5. **Every Keton prediction is saved to a prediction log in MongoDB** (#535):
   an optional second store, off when `MONGODB_URI` is unset, holding the dish
   input, Keton's raw output and verdict, the bundle version, the source and a
   time, and **no install id and nothing that identifies a user** (§6.4, §11).
   *(D47: one document per analysis in the store, Firestore in the cloud,
   `PREDICTION_LOG_ENABLED`, 90 days; MongoDB and `pymongo` are gone.)*
6. *(D37: the toggles and the net-carb limit are no longer in Settings.)*
   **The dietary toggles are not applied to Keton results** (#526). Seed-oil
   free, dairy-free and carnivore only, and the net-carb limit, are recorded in
   the options snapshot and change nothing, and nothing on the menu screen
   mentions them.
7. **The rest of the owner's answers.** An unsure dish is a plain yellow with
   the generic kitchen question (`unsure: true` on the wire, no mark in the
   app). Keton gives no carb estimate. Keton answers every language. Green
   uses the model card's automatic threshold (0.82 for 0.4) with the agreement
   rule: the rule head's code must start with `G` and the soft tree must make
   green its most probable colour (§6.2, #517). The "Ask about this menu"
   action is hidden for a Keton-analysed menu (#531; the engine predicates of
   #518 decide it).
8. **Keton's texts are templates, not generated** (#523, #524, #525, #548):
   fixed bilingual copy in `lib/utils/constants.dart`, exported to the server
   in `vocabulary.json`'s `keton` section, plus a named keto option for a
   mandatory carb choice and up to two words from a hand-written word bank
   (§6.3). The waiter lines, kitchen questions and fallback question are
   approved; the rest was approved on 2026-12-08.
9. **What the user is told** (#530). The backend consent copy says that a
   text menu's dish text goes to KetoClub's server, which analyses it itself
   or forwards it to Gemini depending on how it is set up, that scans and
   typed questions go to Gemini, and that the server may keep dish text and
   verdicts, with nothing that identifies the user, to improve its classifier
   (§11). It does not name Keton, because the app cannot know which engine a
   server runs.
10. **Measured, offline** (#533, `docs/KETON_EVAL.md`). The served pipeline
    (raw Wolt file, mapper, dish input, dish text, ONNX, decision, composer)
    reproduces the trained model on dev, test and gold with no verdict
    change. What users would get, on the fixed test split: accuracy 89.8%,
    green precision 92.1% (176 of 191), 3 red dishes called green, 63.5% of
    true greens shown green, 1.6% unsure; on gold, 122 of 130 right.
11. **Operator tools** (#539): `GET /v1/health` reports `model_configured` and
    `model_version`; `GET /v1/admin/metrics`, behind `ADMIN_TOKEN`, returns
    in-memory counters by closed-set names.

Landed with #525 and **not part of Keton**: the rule engine's vocabulary
gained 154 triggers found on labelled menus (`lib/utils/constants.dart`,
with the goldens). This changes rule-engine verdicts for every user, Keton
or not, on the device and on the server. It did not change the system prompt.

**What it accepts.**

- **A wrong green is still possible**: 3 of 2,644 test dishes, and 12 yellows,
  were called green (`docs/KETON_EVAL.md`). The guard trades greens for
  safety: on test, 36.5% of true greens are not shown green (74 yellow, 27
  red).
- **Keton learned almost only from Hebrew Wolt menus.** On 100 English
  dishes (#550, `docs/KETON_ENGLISH_EVAL.md`) 0.4 scored 54% against 89.8% on
  Hebrew: it showed no red dish green, but only 3 of 30 truly green dishes
  green. Mixed-language accuracy is unmeasured (#534); only Wolt sends `required`
  and `paid`, so other sources read less than training did.
- **Wording approved 2026-12-08.** The `why` sentences, the named-word sentences, the
  hidden-carb source names, "Choose: {options}" (`ketonChooseOptions*`), the
  Keton legend lines (`legendKeton*`) are drafts the owner has not approved.
  The consent copy's nine strings were approved on 2026-12-08 ("AI analysis"
  became "analysis"); the rest of #558's "Copy" is not on that list.
- **An old app build cannot read the stamp.** A build from before #514 does
  not know `kind: "model"`; switch Keton on only when none is left.
- **Unverified beyond one desktop.** Keton has been run only on one Windows
  desktop (an i7-10700), by tests, `tools/model_eval.py` and
  `tools/model_bench.py`. It has not been hosted, has not answered a phone or a
  real browser, and no real MongoDB has received a record. Its latency and
  memory were measured there (#532, `docs/KETON_BUDGET.md`; #552 added the
  concurrency figures), so the defaults are measured on that desktop, not on a
  host: `MODEL_BATCH_SIZE` 1, `MODEL_THREADS` 1, `MODEL_MAX_CONCURRENT_INFERENCES`
  1, `KETON_MAX_DISHES` 100 (110 since D59), `KETON_DEADLINE_SECONDS` 45, and a Keton bucket of
  3 a minute and 180 a day. (D38: `KETON_MAX_DISHES` now caps one request,
  not the menu; the dishes past it are judged by a background second pass.) The figures for one vCPU are that desktop pinned
  to one logical processor and doubled, an estimate; nothing ran on a cloud
  host.

**What it costs.**

- **The dietary toggles do nothing on a Keton result**, and the screen does
  not say so.
- **No carb estimate, so no carb budget**: the budget neither filters nor
  counts a Keton result, and a Keton dish shows no carb chip.
- **Menu questions are hidden** for a Keton result, since they would go to
  Gemini.
- **A 563 MB bundle the host must hold**: `model.onnx` is 563,156,934 bytes
  (fp32; the encoder has 140,657,706 weights) plus a 34 MB `tokenizer.json`
  and the card, kept outside git. The server must load it into memory at
  startup and run it on CPU, and adds `onnxruntime`, `tokenizers` (main
  dependencies, imported only when a bundle is loaded) and `pymongo`.
- **A second, optional store**, MongoDB, beside SQLite, with its own secret
  (`MONGODB_URI`) and retention setting, for the prediction log only.
  *(D47 removed it: the log is in the store.)*
- **More copies of the logic.** The decision trees exist in `ml/tags/` and in
  `backend/app/model/decision.py`; Keton's copy exists in `constants.dart` and,
  through the goldens, on the server; the word bank must list every word of
  the rule vocabulary's seed lists (`tools/word_bank_seed.py`). A rule
  vocabulary change is a word-bank change too.
- **A third per-install bucket** (`KETON_RATE_LIMIT_*`) and one more cache
  model name per bundle version.

**Built after #541, and what each is evidenced by.**

- **The pin and its startup check (#520).** `MODEL_BUNDLE_VERSION` and
  `MODEL_BUNDLE_SHA256` (the sha256 of `model_card.json`, which records the
  digests of the other two files) pin a bundle; with `CLASSIFIER_ENGINE=keton`
  the lifespan verifies the folder before `open_bundle` opens anything
  (`backend/app/model/bundle_pin.py`). A bundle that does not match is soft:
  the server starts, `model_configured` is false and the rule engine answers.
  With neither setting set nothing is hashed. `tools/fetch_model_bundle.py`
  (`backend/app/services/model_bundle.py`) downloads a pinned bundle, with
  seven exit statuses. Evidenced by tests over a stand-in bundle and a mocked
  HTTP client, and by hashing the real 563 MB graph (1.1 to 1.2 s) on the
  desktop; **it has never downloaded from a real repository.** *(D43: it
  fetched `keton-0.5.1` from the real repository on 2026-12-10, `ready`.)*
- **The publishing decision (#520).** The owner decided on 2026-12-02: a
  private Hugging Face model repository named `keton`, the three files at its
  root, one git tag `keton-<version>` per version, never moved. **The upload
  has not been done**; the repository's address and the bundle's checksum are
  not recorded anywhere yet (`backend/README.md`, "Publishing a bundle").
  *(Since done: `keton-0.4` on 2026-12-08 and `keton-0.5.1` on 2026-12-10;
  addresses and checksums in `docs/MODEL_RELEASE.md` §7, D43.)*
- **The measured budget (#532).** `docs/KETON_BUDGET.md`: on the desktop, 60
  dishes p95 about 6 s generated and 10.4 s from a real Wolt menu, 150 dishes
  p95 23.8 s and 17.8 s, a peak of about 1.1 GiB resident for the whole server
  (1,774 MiB committed). The chosen defaults are in the paragraph above.
- **The hosting fit, on paper only (#537).** `docs/KETON_HOSTING_FIT.md` is
  desk research read from hosts' public pages on 2026-12-02. On paper the free
  tier of Google Cloud Run meets Keton's memory and time figures; it names the
  other tiers that do not fit. No host is chosen, nothing was signed up for or
  deployed, and no container ran (the machine has no Docker), so every
  container measurement it lists is owed.
- **The release runbook, not yet exercised (#538).** `docs/MODEL_RELEASE.md`
  says how a bundle is named, what its card must hold, the gate, publishing,
  pinning, rollback and who approves. It says itself that nothing in it has
  been run end to end: no bundle has been released and none uploaded.
  *(D43: run end to end for `keton-0.5.1` on 2026-12-10, locally.)*
- **The quantisation tool, measuring only (#508).** `tools/model_int8.py` and
  `docs/KETON_ON_PHONE.md`: a desktop simulation of phone limits. The int8
  graph is not served and not published, and no phone was used.

**Not built, and not decided.** ~~The backend image (#540; there is no
Dockerfile, #171)~~ *(built 2026-12-16: `backend/Dockerfile`, whose build
fetches the pinned bundle with `tools/fetch_model_bundle.py` into a layer of
its own and stops on any mismatch, naming the expected and the actual
sha256; checked in CI by `backend/tools/check_image_build.sh` with a
stand-in bundle; `backend/README.md`, "The container image")*; the
mixed-language measurement (#534; the English one is
`docs/KETON_ENGLISH_EVAL.md`, and `docs/KETON_0_5_ENGLISH.md` describes an
unpublished 0.5 bundle, so 0.4 is still the only bundle served); delivery mode (#542);
learning from use (#543). There is no hosted backend (#109). **Owner
decisions still open:** whether pasted menus are logged and whether the log's
timestamp is rounded; the draft wording (the consent copy, the Keton legend
lines, the `why` and named-word sentences, "Choose: {options}"); hosting. (The
sources beyond Wolt were decided on #504 on 2026-12-03: every source with a
converter, `KETON_SOURCES`; where the bundle is published was decided on
2026-12-02, above.)

### D32 — No Gemini

*(Amends D2, D12, D15, D17, D25 and D31. Issue #557, part of epic #511. Part A
is the backend (`claude/keton-557a`), Part B the app (`claude/keton-557b`).
Supersedes D31's note that the Gemini code is kept.)*

**What was decided.** The owner, 2026-12-02: "remove the dependency on Gemini
completely." It is a deletion, not a switch. No code path in the app or the
backend calls Gemini, no client or server holds a Gemini key, and the Gemini
clients, routes, settings and copy are gone. It follows the owner's rule that
menu analysis costs nothing to run (2026-11-15), and closes the three ways a
Keton server could still reach Gemini: the `off` kill switch, the web app's
fallback to `/v1/chat`, and a phone's own key.

**The backend contract (Part A).** Only what the app relies on:

- `/v1/chat` no longer exists.
- `CLASSIFIER_ENGINE=off` answers every text menu with the rule engine
  stamped `notConfigured`. `keton` is as D31 describes. No setting enables
  Gemini.
- `/v1/scan` answers 503 `notConfigured` until a token-free reader lands
  (#505 chooses it, #506/#507 build it).
- A website whose menu is only a PDF answers as it does when the model is not
  configured.
- An empty Keton bucket on `/v1/classify` and `/v1/text-menu` answers 200 with
  the rules stamped `rateLimited`, as `/v1/venue-menus` already did, not 429.

**The app (Part B).**

1. **Deleted from `lib/`.** The whole `services/llm/` directory
   (`LlmChatClient`, `GeminiChatClient`, `BackendChatClient`,
   `FallbackChatClient`); `services/classifier/llm_menu_classifier.dart`
   (`LlmMenuClassifier`), `vision_menu_classifier.dart`
   (`VisionMenuClassifier`) and `fallback_classifiers.dart`
   (`FallbackMenuClassifier`, `FallbackScannedMenuClassifier`), which existed
   only to reach the device's own model engines. The menu-question feature:
   `models/menu_question.dart`, `services/classifier/menu_question_answerer.dart`,
   `llm_menu_question_answerer.dart`, `menu_question_parser.dart`,
   `menu_question_prompt.dart`, `widgets/menu_question_sheet.dart`,
   `MenuController`'s question state, the "Ask about this menu" app-bar action
   and `AnalysisEngine.answersQuestions`. `services/storage/api_key_store.dart`
   (`ApiKeyStore`, `SecureApiKeyStore`) and the `flutter_secure_storage`
   dependency; Settings' "Gemini API key" section and `SettingsController`'s
   key methods; `AppDependencies.apiKeyStore` and `menuQuestionAnswerer`.
   From `di.dart`: `apiKeyStoreFor`, `deviceChatClientFor`, `chatClientFor`
   and `llmClassifierFor`.
2. **Two failure reasons go.** `MenuAnalysisFailureReason.apiKeyMissing` and
   `apiKeyRejected` are deleted. A cached rules stamp naming either reads back
   as `notConfigured`, so an old entry still opens.
3. **Text menus.** Every platform uses
   `RoutingMenuClassifier(BackendMenuClassifier, HeuristicMenuClassifier,
   Connectivity)`, built by the new `di.dart` selector
   `menuClassifierFor(backendBase, client, installIdStore, heuristic,
   connectivity)`. Consent withheld → `rules(consentWithheld)`; the device
   offline → `rules(offline)`; otherwise `POST /v1/classify` (Keton or the
   server's own rules). Any failure except `noDishesFound` → the device's rule
   engine, stamped with that reason. With no backend URL,
   `BackendMenuClassifier` answers `notConfigured` without I/O, so the rule
   engine answers, stamped `notConfigured`. Menus that arrive with their
   analysis from `/v1/venue-menus` and `/v1/website-menu` are unchanged, and
   Discovery's quick score still uses the rule engine alone.
4. **Scans.** `scannedClassifierFor(backendBase, client, installIdStore,
   connectivity)`. With a backend: `RoutingScannedMenuClassifier` (consent,
   connectivity) in front of `BackendScannedMenuClassifier` (`POST /v1/scan`),
   with no device fallback. With none: `UnavailableScannedMenuClassifier`,
   which answers `notConfigured` and sends nothing. On the Scan tab with no
   backend, the "Photos & PDF" mode shows one notice, "Reading photographs and
   PDFs is not available yet…", in place of the pickers; with a backend, a
   `notConfigured` answer (the server's 503 until #506/#507) shows the same
   sentence, with no Retry. Paste, QR codes and website links keep working. A
   website PDF read on the device goes through the same scanned classifier and
   says "Reading PDF menus is not available yet."
5. **A cached LLM analysis still opens.** `LlmEngine` (kind `llm`) stays in
   `models/analysis.dart` as a legacy stamp only; no code produces one any
   more except the kept parser. An old entry is reused as before: the AI chip
   names the model from the stamp, and its net-carb estimates and the carb
   budget still show. There is no question action. It is not re-analysed
   automatically, because a re-analysis of a scan would go through the text
   path and lose its pages (D22). It ages out with the 24-hour cache unless
   pinned, and Refresh or a re-analysis replaces it with a Keton or rules
   result.
6. **The install-id header moved.** Venue and place search read
   `installIdHeader` in `services/storage/install_id_store.dart`; they used
   `BackendChatClient.installIdHeader` before. The other backend clients keep
   their own constant of the same value, as before.
7. **The architecture test** (`test/architecture/import_rules_test.dart`):
   `/v1/chat`, `googleapis.com`, `generativelanguage`, `x-goog-api-key`,
   `flutter_secure_storage` and case-insensitive `gemini` appear nowhere under
   `lib/` — every file, ARB and generated l10n included.
8. **Copy, drafts for the owner's sign-off (#558).** The consent and privacy
   text has two variants, keyed on whether the build has a backend. With one,
   `settingsConsentBody` and the banner's `consentDisclosureShort` (#592):
   dish text goes to KetoClub's server, which analyses it itself, and to no
   outside AI service. Without one, `settingsConsentBodyOnDevice` and
   `consentDisclosureShortOnDevice`: nothing is sent, and the rules run on the
   device. The `Direct` and `DirectViaBackend` variants and every Settings key
   string are gone; the scan disclosure is one string, `scanScreenDisclosure`.
   *(D42 deleted the banner and its two strings; the terms page took them
   over.)*
9. **Flows.** `direct_gemini_analysis_flow_test.dart` and
   `menu_question_flow_test.dart` are deleted;
   `backend_fallback_flow_test.dart` lost its "with a key, Gemini directly"
   case; `backend_classify_flow_test.dart`'s journeys expect Keton and absorbed
   its two Keton-only cases; the scan flows were rewritten over a scripted
   `/v1/scan` (`FlowScanServer`), which stands in a reader the server does not
   have yet. Every flow over `FlowBackendNetwork` asserts no request went to a
   host other than the backend and Wolt (`strayHosts`). New:
   `no_language_model_flow_test.dart` (a Keton-served menu with no model, no
   `/v1/chat` and no key on any request; Settings with no key section, with a
   backend and without) and `scan_not_available_flow_test.dart` (the Scan
   tab's not-available-yet state with no backend and on a 503
   `notConfigured`, with paste still classifying).

**Kept on purpose, as a follow-up.** `services/classifier/menu_analysis_prompt.dart`
and `menu_response_parser.dart`, with their goldens (`tool/golden`,
`test/golden`, `backend/tests/fixtures/golden/prompt.json` and
`parser.json`). The golden corpus pins the Python port to them,
`MenuResponseParser.schemaVersion` is still the analysis schema version the
app checks, and Part A keeps the Python side; both sides are deleted together
in one later change. Also kept: `ClassifyingEngine.llm` and
`LoadPhase.classifyingLlm`, which `BackendScannedMenuClassifier` still
announces.

**What it costs.**

- **No model on a build without a backend.** A phone with no backend URL lost
  its Gemini path and has only the rule engine, on every platform. There is
  no hosted backend yet (#109), so today that is every phone not pointed at a
  developer's laptop.
- **No photographs or PDFs until #506/#507.** Every scan, and every website
  whose menu is only a PDF, says it is not available yet.
- **No menu questions.** The feature is gone, not hidden; bringing it back
  needs an engine that costs nothing to run.
- **A rule-engine server with `off`.** The kill switch no longer falls back to
  a model; it is the rule engine everywhere.
- **Dead code kept for parity.** The prompt builder and the parser stay, with
  their goldens, until one change removes them on both sides.

**Not verified.** No phone or browser has run this build against a live
backend, and no real Keton result has reached a device (D31's "unverified
beyond one laptop" still holds).

**Amended 2026-12-22 (#761): the rule engine has a bucket too.** It ran on
the server's event loop, so one legal menu stopped every route for seconds.
It now works in worker threads, 40 dishes at a time, and spends
`RULES_RATE_LIMIT_*` (20 a minute and 400 a day per install id). An empty one
is 429 `rateLimited`, and a menu of more than `CLASSIFY_MAX_DISHES` (2,000)
dishes 413 `tooLarge`; the app answers both with the rule engine it carries.
An empty Keton bucket is still the server's rules, stamped `rateLimited`.

### D33 — Scans are read with no tokens: a PDF's text layer, else Tesseract

*(Amends D15, D22, D25 and D32. Issues #506 and #507, built together on
`claude/keton-506` after #505 measured the readers. Records that the rule
engine can now answer a scan.)*

**What was decided.** Photographed and PDF menus are read on KetoClub's
server with no tokens and classified by Keton, by the same order as a pasted
menu. It follows the owner's rule that menu analysis costs nothing to run
(2026-11-15) and D32's removal of Gemini, which had left `/v1/scan` answering
503.

**How a page is read (`backend/app/reading/`).** Each page the cheapest way
that works:

1. **A PDF page with a text layer** is read from it through pypdfium2 (the
   one new dependency, 5.15.2): each character's box, size and font weight,
   joined into words in logical order whatever order the PDF drew them in.
   No pixels and no OCR; the fonts tell a dish's name from its description.
   At most 30 PDF pages a request.
2. **A scanned PDF page** is rendered in grey at 300 dpi and read by
   Tesseract.
3. **A JPEG or PNG** is wrapped, bytes unchanged where PDF can carry them,
   as a one-page PDF (EXIF orientation through the page matrix, PNG alpha
   laid on white), rendered one pixel to a point, scaled up towards a
   2400 px short side (at most 3x, #505's finding) with a Lanczos-3 filter,
   and read by Tesseract. A WebP goes to Tesseract as it is.

Tesseract 5 runs as a subprocess (`tesseract stdin stdout -l heb+eng --psm 3`
with TSV output, one thread, `OCR_PAGE_TIMEOUT_SECONDS`, at most 6 OCR pages a
request); there is no Python binding. It is optional: `TESSERACT_CMD` names
it (empty by default) and `TESSDATA_DIR` its models. A page that needs it on
a server without it is not read. Every call into PDFium holds one lock, and
`SCAN_MAX_CONCURRENT_READS` (default 1) scans are read at once, in a worker
thread.

**Amended 2026-12-22 (#760, #764, #769).** A read is bounded. A request's
files are opened in a process of their own (`app/reading/pdf_worker.py`, one
a file, 768 MiB and 30 s at most, killed when the read must stop): 2.4 KB of
PDF drawing one form forty times took PDFium 3.9 GiB inside one call that no
deadline can reach. A PDF page holds at most 30,000 characters and a request
150,000. A scan has `SCAN_DEADLINE_SECONDS` (75, its wait included) and then
answers with the pages read; it waits for its turn at most
`SCAN_MAX_WAIT_SECONDS` (30), behind at most `SCAN_MAX_WAITING` (2) others,
else 503 `busy`; and it stops when its client has gone.

**How words become a menu (`structure.py`, pure).** #505 found that the
letters are the easy part and the paste parser loses the layout. The
structurer reads positions instead: words to segments in reading order
(right to left for Hebrew, word-level bidi), prices joined to the text they
price by position (or kept as a lone price closing the dish above), an
English translation level with a Hebrew line dropped, columns found by
gutters and read right to left on a Hebrew page, lines to paragraphs, and a
paragraph to dishes by its prices, its fonts (a PDF) or its shape (OCR: a
short line with no comma after a description starts the next dish, unless
the line before it runs the block's width and is wrapping). Wrapped lines
are joined into one description. Headings become categories;
phone numbers, addresses, hours, VAT and allergen notes and page numbers are
dropped. Every dish keeps the scan page it was read from (`Dish.page`, D22);
a PDF of several pages is one scan page. The menu is addressed
`scan/<fingerprint hex>` (D23), with dish ids `v1…` and price 0.

**How it is answered.** `/v1/scan` classifies the read menu with
`classify(menu, options)` under source `scan`: the analysis cache, Keton,
then the rule engine (D31), with the pages kept. **The rule engine can
answer a scan now**: D15's "no rules fallback" held because a photograph
gave it no text; the reader gives it text. Statuses: 200 with the menu and
its analysis, even when only some pages could be read; 503 `notConfigured`
when nothing was read and some page needed a Tesseract the server does not
have; 422 `noDishesFound` when nothing read is a dish, or, where the reading
shows why (#588), 422 `tooSmall` (a page too small to read, with
`tooSmallPages`) or 422 `noText` (no writing on any page). A website whose menu
is only a PDF (`/v1/website-menu`) is read the same way, stamped with the
website's ref and classified under `website`; a PDF over
`VISION_MAX_IMAGE_BYTES` is 413, and one that cannot be read is 502 with the
reader's reason (`noDishesFound` stays 422). Neither route stores a page, and
the scan log carries counts only: pages, read, needing OCR, unreadable,
skipped, dishes.

**The app.** The contract did not change, so neither did the chain:
`BackendScannedMenuClassifier` already accepted any engine in a 200. The menu
screen's line under a scan reads "Read from your pages" (`scannedMenuReadFromPages`,
"נקרא מהעמודים שלכם"; no longer shown since #622) in place of "read by AI", and the pages note asks the
user to check dish names for misread words; both are drafts for the copy
review (#558). A new flow, `scan_keton_pages_flow_test.dart`, photographs two
pages over a scripted server and sees four dishes under two page headers
with Keton's verdicts and chip; `scan_not_available_flow_test.dart` still
passes.

**Measured** (`backend/tools/ocr_eval.py --served`, #505's 14 pages and their
truth in `ml/eval_505/`, which stay out of git; Tesseract 5 with the fast
models). "Before" is #505's best reader for each kind of page: the PDF text
layer for PDF pages, Tesseract with the rows repair for pictures. Keton is
dishes whose Keton verdict matches the truth's; junk is entries that are no
dish.

| Group | Before: recovered | Before: Keton | Before: junk | D33: recovered | D33: Keton | D33: junk |
|---|---|---|---|---|---|---|
| Hebrew PDF pages (6) | 146/149 | 118/149 | 167 | 139/149 | 122/149 | 20 |
| Hebrew pictures (5) | 87/123 | 66/123 | 105 | 78/123 | 63/123 | 68 |
| English (3) | 50/53 | 40/53 | 39 | 47/53 | 43/53 | 12 |
| All (14) | 283/325 | 224/325 | 311 | 264/325 | 228/325 | 100 |

Descriptions attached to their dish: 188/236 (the PDF text layer alone,
before: 61/139 PDF dishes; D33: 129/139). About 1.9 s a page on a Windows
laptop with a GPU job running. With pictures first shrunk to the app's
1280 px long edge (in grey, lossless; the app's JPEG quality 75 is not
modelled), the total is 269/325 recovered and 234/325 Keton: the app's
downscale does not hurt. Per page, the worst are a dense poster
(`owner_kabish90`, 13/36), a photographed wall board (`he_emek_photo`,
9/19) and a page with image headings (`he_angelina_p1`, Keton 25/39).

**What it costs.**

- **Photographs still lose dishes.** On pictures the reader recovers fewer
  dishes than #505's rows reader (87 against 100 of 137) in exchange for far
  less junk; a poster or a wall board reads badly.
- **CPU on the server.** OCR costs about 2 s a page and is bounded only by
  `SCAN_MAX_CONCURRENT_READS`; no per-install scan limit exists beyond Keton's
  bucket, which a rules answer does not spend. One is needed before hosting
  (#109, #171).
- **Tesseract is a system package.** It is not in `pyproject.toml`; a server
  needs `tesseract-ocr` and `tesseract-ocr-heb` (Debian) or the Windows
  installer and `TESSERACT_CMD`. Without it, photographs are 503.
- **Names kept from Gemini.** The upload limits are still `VISION_MAX_IMAGES`
  and `VISION_MAX_IMAGE_BYTES`, the app's `ScanBudget` (900 KiB, 1280 px) was
  sized for Gemini, and the scan's progress line still announces
  `ClassifyingEngine.llm`. *(D35 renamed the limits to `SCAN_MAX_PAGES` and
  `SCAN_MAX_PAGE_BYTES` and retired the 900 KiB scan total.)*

**Not verified.** The reader has read #505's pages on one Windows laptop only.
No phone or browser has uploaded a page to a running backend, Tesseract has
never run in a container, and no real scan has been classified by Keton
outside the eval tool.

*(D36 records the photo reader the owner asked to have chosen, a background
Surya read beside this Tesseract one; it is built and joined, and off by
default.)*

*(QA round 4, #633 and #634, branch `claude/fix-r4-r`: the structurer read
dish names as headings and gave a Hebrew PDF's brackets backwards, so
`structure.py` changed (Python only, the reader has no Dart side; tests in
`test_reading_structure_headings.py`).*

- *A line holding a price wherever it stands (`OTORO CRISPY RICE 56 2p`;
  not a weight, a count or a year) is never a heading, and a count of
  pieces after a price (`2p`, `4pc`) stays with the name.*
- *A page that prints its dish names `Name:` (`colon_names`: at least
  `COLON_NAMES_MIN`, 3, short lines ending in `:`, and at least
  `COLON_NAMES_SHARE`, 40%, of its name-shaped lines) reads a colon as a
  dish's name: only a section's own name is a heading, the line after
  `Name:` is its description, and on such a photographed page size alone
  makes no heading.*
- *When at least `DESCRIBED_NAMES_MIN` (3) would-be headings by size, and at
  least half of them, are each followed by a description alone (unpriced,
  not bold), they are the dish names: their size becomes the names' size,
  and only a clearly larger line is a heading.*
- *A dish whose name is an allergy or legal statement (`עשויות להכיל`,
  `להמחשה בלבד`, `may contain`) and an icon legend line (`מנה טבעונית מנה
  צמחונית`) are dropped; `ש׳׳ח` with two gereshes reads as a currency word.*
- *A PDF text layer's right-to-left run has its brackets mirrored back
  (`)חיטה(` reads `(חיטה)`); a Latin run keeps its own, and OCR words,
  already in reading order, are never mirrored.*

*The same branch changed the website reader (D19), in Dart and the Python
port together with one golden case added (`inline_counter_and_separators`):
a price-only line that reads zero (a cart's `0`) is a counter and is
dropped, so it no longer starts the menu at the site's navigation, and a
dish name loses a separator at either end (`בוקר קל |`).)*

### D34 — Nothing left for a language model

*(Amends D2, D6, D10, D11, D12, D15, D17, D19, D25 and D32. Issue #557, part
of epic #511, built on `claude/keton-557c`. Finishes what D32 kept "on
purpose, as a follow-up".)*

**What was decided.** The owner, on #557: leave nothing that exists only
because of Gemini or a language model. D32 took Gemini out of the request
path but kept its prompt, its reply parser, the `llm` engine stamp and the
features that read a model's carb estimate. D34 deletes them in the app and
the backend together, so no code, test, copy or setting is there for a model
that no longer runs.

**Deleted.**

- **The prompt and the reply parser, on both sides.** Dart
  `services/classifier/menu_analysis_prompt.dart` and
  `menu_response_parser.dart`; Python `backend/app/keto/prompt.py` and
  `parser.py`; their goldens (`prompt.json`, `parser.json`), their tests
  (`test_golden_prompt.py`, `test_golden_parser.py` and the Dart suites) and
  every `test/fixtures/llm*` reply fixture, the 2026-09-28 smoke responses
  included. The normaliser's `words` helper, which only the parser used, went with
  them, and so did the `reply parse` step of `tool/perf_menu.dart`.
- **The `llm` engine.** `LlmEngine` (kind `llm`), `ClassifyingEngine.llm` and
  `LoadPhase.classifyingLlm`. The engine chip reads "Rules" or the Keton
  stamp ("Keton 0.4"), nothing else; the menu's progress row says "Analysing
  the menu…" or "Applying the rules…", never "Asking the AI…";
  `BackendScannedMenuClassifier` announces no engine (D33's note that it
  still announced `llm` is closed). The legend has the rules lines and the
  Keton lines; its AI branch is gone.
- **The carb budget and the net-carb estimate.** `CarbBudgetController`,
  `CarbBudgetField`, `legendBudget`, the net-carb chip on a dish card, the
  waiter card's "after" line, and the field itself: `AnalysedDish.netCarbsEstimate`
  in Dart and `net_carbs_estimate` / `netCarbsEstimate` in Python. Only an LLM
  result ever set it, so nothing filtered or showed by it was reachable since
  D32. `AnalysisEngine.estimatesNetCarbs` went with it; `countsAsAnalysis` is
  the one predicate left. The Filters row counts only a search as active.
- **On the backend:** `llm_configured` in `GET /v1/health` (nothing in the
  app, the flows or `backend/tools` read it), and the `llm` answer and
  dish-engine counters of the admin metrics. The rules-reason counters keep
  only the reasons the server still stamps: `notConfigured`, `timeout`,
  `rateLimited` and `badResponse`.
- **Dead copy.** The `engineChipAi*`, `engineChipReason*` (unused since
  #169), `menuProgressAskingAi`, `netCarbsChip*`, `waiterCardAfterText` and
  `carbBudgetField*` strings.

**Kept.** *(D37 removed both from Settings on 2026-12-07; what follows is what
D34 kept.)* The net-carb **limit** setting and the dietary toggles: they are
recorded in the options snapshot, steer the rule engine and key the caches,
as before. `NetCarbsChip` stays for the drinks guide, which has its own
numbers. The stored setting `estimationConsentGiven` keeps its name, since it
is a key on every device. The dietary constraint strings keep their values
(they are wire and cache identity) and now live in `constants.dart` as
`seedOilFreeConstraint`, `dairyFreeConstraint` and `carnivoreOnlyConstraint`,
and in a new `dietary` section of the golden vocabulary. `maxWhyLength` (300)
stays: it is Keton's `MAX_WHY_UNITS`, pinned through the vocabulary's caps.

**Renamed.** `llmRequestTimeout` is `analysisRequestTimeout` (120 s,
unchanged). `MenuResponseParser.schemaVersion` is
`MenuAnalysed.currentSchemaVersion`, and the vocabulary's
`parserSchemaVersion` is `analysisSchemaVersion` (`ANALYSIS_SCHEMA_VERSION` in
`app/keto/models.py`). The value stays 1, so no cached Keton or rules
analysis is retired by the rename. `RoutingScannedMenuClassifier`'s `vision:`
parameter is `reader:`, after D33's page reader.

**Old data.** Nothing crashes on a record an older build or server wrote:

- **On the device.** A Hive entry whose analysis is stamped `kind: llm`, or
  whose rules stamp names a reason deleted by D32 (`apiKeyMissing`,
  `apiKeyRejected`), no longer reads as an analysis: `MenuAnalysed.tryFrom`
  returns null for it, `CachedMenu.tryFrom` keeps the menu with no analysis,
  and `MenuController.open` classifies that menu again (one `/v1/classify`
  request, or the rule engine). This replaces D32's rule that such an entry
  opens as it was. A `netCarbsEstimate` key on any cached dish is ignored, so
  a Keton or rules entry written before D34 still reads and is reused.
- **`analysis_cache` on the server.** A row written before #557 carries an
  `llm` stamp, a `netCarbsEstimate`, or both; it fails `MenuAnalysed`
  validation (`extra="forbid"`), which the cache already treats as a miss.
  The menu is analysed again, by Keton or the rules, at no token cost, and
  the old row ages out within its 7 days.
- **`stored_menus`.** A row whose analysis names an engine the server no
  longer has is kept, and `GET /v1/menus/…` serves it with `analysis: null`
  and `score: null` (`menu_store.served_analysis`). An upload is still a
  plain object, so an older app's upload is accepted as before.

**Website PDFs: one request.** A website whose menu is a PDF no longer falls
back to a phone's key (#465's `_pdfNotRunReasons` is deleted). The server's
502 `notConfigured` from `/v1/website-menu` means its page reader could not
read the PDF (D33: no text layer and no Tesseract); `BackendMenuAdapter` maps
it to `websitePdfUnread` with `pdfFailure: notConfigured` and does not retry
on the device, since `/v1/scan` would give the same answer. The copy says
the PDF is one "only KetoClub's server can read" and that reading PDFs is not
available on this build or server.

**Config.** `Settings` (`backend/app/config.py`) ignores keys it does not know
(`extra="ignore"`) and logs one `ketoclub.config` warning naming them, never
their values, so an old `.env` that still sets `GEMINI_*` starts. No list of
Gemini names is kept to do that. The cost: a misspelt live setting now warns
and keeps its default instead of refusing to start. `.env.example` names no
Gemini setting.

**Copy (draft for owner sign-off on #558; only the nine consent strings
were approved, 2026-12-08).** Every string that said "AI",
"the AI model" or "AI analysis" for a failure, a progress step or the scan
reader now names what actually does the work: KetoClub's server, Keton or the
server's reader. Examples: `analysisTimeout` is "KetoClub's server took too
long to answer…", `rulesNotVerifiedHint` is "Rule-based result, not checked
by Keton.", `legendEngines` describes only the rules. Hebrew uses the plural
address and the brand "KetoClub" in Latin letters. The consent label "Allow
AI analysis", its body and the strings that name that setting are kept
unchanged and listed as an open question on #558. The iOS camera and
photo-library permission strings (`Info.plist`, `en.lproj` and `he.lproj`)
now say a photo is sent to KetoClub's server, not to Google's Gemini API.
The sparkle icon on a scanned menu's source line is a document-scanner
icon.

**Tests.** `test/architecture/no_language_model_test.dart` replaces
`engine_predicate_test.dart` (whose subject, `is LlmEngine`, no longer
exists): no retired Dart name (`LlmEngine`, `classifyingLlm`,
`MenuResponseParser`, `netCarbsEstimate`, `CarbBudgetController`, …) under
`lib/`, no "gemini" in any source file under `backend/app/` or
`backend/tools/`, and no `prompt.py` or `parser.py`. `import_rules_test.dart`
keeps D32's check that no file under `lib/` names Gemini. The golden corpus
is 12 documents; to keep the fingerprint and score coverage the parser's
replies gave, it gained scanned menus and hand-built Keton analyses.
`backend/tests/test_no_gemini.py` covers the backend side.

**What it costs.**

- **One re-analysis per old entry.** A device entry or a server cache row
  from before D34 is analysed once more. Both are free to run (D31, D33).
- **A typo in `.env` no longer stops the server.** It is a warning at start.
- **The consent wording still says "AI"** until #558 decides it.

**Left for other branches.** The scan size limits and their names
(`VISION_MAX_IMAGE_BYTES`, `VISION_MAX_IMAGES`, `maxScanPages`,
`maxScanPageBytes`, the website route's 413 `tooLarge`) and the page picker
belong to `claude/keton-scan-size`; their comments (`scan_budget.dart`,
`image_downscaler.dart`, `device_page_picker.dart`, the scan constants) may
still speak of a "vision request" or a "vision model". *(D35: renamed to
`SCAN_MAX_PAGES` and `SCAN_MAX_PAGE_BYTES`, and those comments now name the
server's reader.)*

**Not verified.** As D32 and D33: no phone or browser has run this build
against a live backend. The stale-row rules are proven by unit tests over
the literal old JSON only.

### D35 — A PDF menu over the upload limit is shrunk on the device and sent

*(Amends D15, D19, D22 and D33. Issue #506, branch `claude/keton-scan-size`.
The owner's decision of 2026-12-03, "תקטין אותו ותשלח": shrink it and send
it. A PDF menu is never refused for its size again.)*

**Context.** A scan page was capped at 3 MiB, by the app when it was picked
and by the server, and a website's PDF at the same 3 MiB. The owner's own
menu (`owner_menu.pdf`, 6.2 MB) and a restaurant's website menu
(`he_batzir_summer.pdf`, 13.9 MB, the "fattoush" case) were both refused,
the second as "the server could not be reached" because the client read a
413 as a backend that did not serve the request (#471).

**What was measured first** (`ml/eval_scan_size/`, kept out of git with its
dish text; the pages were read by the server's own reader, D33, with
Tesseract, and classified by Keton v0.4, all on this laptop):

- The 6.2 MB menu has no pictures at all. It is 6 pages of text whose fonts
  are embedded again in every one of many incremental revisions, and dead
  revisions are still in the file. Writing only the objects the pages still
  use, and identical objects once, gives 0.97 MB.
- The 13.9 MB menu is 8 pages: 6 with a text layer, each over a large CMYK
  photograph the reader never looks at (D33 reads a text page from its text
  layer), and 2 covers that are only a picture. Pictures on text pages were
  replaced by an empty one; the covers' pictures, which the reader does
  render, still left 2.3 MB for 7 pages, so they were re-encoded in grey
  (the reader renders in grey) at most 2000 px long: 0.20 MB for 8 pages.
- Dropping embedded font programs was tried and rejected: pdfium then maps
  glyphs to different characters on some pages, and the words change.

| File | Before | After | Shrink (laptop, AOT) | Text pages, same words | Dishes, identical | Keton, same verdict |
|---|---|---|---|---|---|---|
| `owner_menu.pdf` | 6,235,354 B | 969,877 B | 0.2 s | 6 / 6 | 97 / 97 | 97 / 97 |
| `he_batzir_summer.pdf` | 13,950,999 B | 197,600 B | 2.5 s | 6 / 6 | 45 / 48 | 45 / 48 |

The three dishes that differ in the second file are the covers' OCR noise
(a logo read as two or three stray words) in both readings; every dish on a
text page is identical, with the same verdict. These are the only two files
over 3 MB in `ml/eval_505/inputs/`. The read itself was also faster (0.46 →
0.34 s and 5.5 → 4.2 s on the server).

**Decision.**

1. **The app shrinks, in pure Dart** (`services/platform/pdf/`):
   `PdfFile` reads the file (classic and stream cross-references, object
   streams, incremental updates, and a scan of the bytes when the
   cross-reference is broken), and `RewritingPdfShrinker` writes it again
   in three steps, stopping at the first that fits
   [`maxScanPageBytes`](lib/utils/constants.dart):
   - *Lossless for the reader.* Only the objects the first
     `scanPdfMaxPages` (30, the reader's `MAX_PDF_PAGES`) pages use are
     written, identical objects once, unfiltered streams deflated; a page
     that shows at least `scanTextPageMinLetters` (20) glyphs is a text page
     and its pictures are replaced by a 1x1 empty stencil; a picture page
     past `scanMaxPicturePages` (6, the reader's `MAX_OCR_PAGES`) is sent
     without its pictures. Fonts and content streams are copied byte for
     byte, so a text page reads the same words.
   - *Lossy, only if still too large.* The pictures of the picture pages
     the reader will render are re-encoded as grey JPEGs down
     `pdfPictureLadder` (2000 px q75, 1600 px q70, 1400 px q60), never
     below the 1280 px a photograph is already sent at.
   - *Last.* Pages are left out from the end until the file fits.
   `IsolatePdfShrinker` runs it with `compute`, off the UI thread on phones.
   `ScanBudget` now keeps every page under the per-page cap (a photograph
   is re-encoded, a PDF shrunk) and no longer fits a scan's total into 900
   KiB: that was Gemini's inline request, and the reader reads a larger
   photograph no worse.
2. **The user sees nothing extra unless something was lost.** While a PDF
   is shrunk the Scan tab shows one line, "Making the PDF smaller to send…",
   with the actions disabled. If the shrink left out pages the reader would
   have read, or picture pages past its cap, a warning notice says so in
   plain words beside the pages (`scanScreenPdfPagesLeftOut`,
   `scanScreenPdfPicturesNotRead`) until that PDF is removed. A PDF that
   cannot be shrunk (not a PDF, or its first page alone too large) is
   refused with its own line (`scanScreenPdfNotShrunk`).
3. **Website PDFs are read where they are fetched.** The server downloads a
   website's PDF up to `WEBSITE_MAX_PDF_BYTES` (now 32 MiB) and reads it
   itself within the reader's page caps; nothing that size is uploaded, so
   the scan page cap no longer applies to it. The fetcher chooses a body's
   cap from its first inflated bytes (`%PDF-` or the media type), so a page
   is still inflated no further than `WEBSITE_MAX_HTML_BYTES`: a gzip bomb
   served as HTML costs no more than it did. A phone that reads one through
   the device path (`WebsiteMenuAdapter`, up to `websiteMaxPdfBytes`, also
   32 MiB) shrinks it like a picked PDF before `/v1/scan`.
4. **The limits are set for hosting and named for what they are.** Cloud
   Run refuses a request over 32 MiB. Six pages of 3 MiB, base64-encoded in
   one JSON body, are about 24 MiB; 4 MiB pages would be 32.1 MiB, over it.
   So `maxScanPages` = `SCAN_MAX_PAGES` = 6 and `maxScanPageBytes` =
   `SCAN_MAX_PAGE_BYTES` = 3 MiB, pinned equal by
   `backend/tests/test_scan_limits.py`, which also checks the largest valid
   body against 32 MiB. The backend still reads the old names
   `VISION_MAX_IMAGES` and `VISION_MAX_IMAGE_BYTES` (as aliases, with a
   startup warning naming the new ones); the new name wins when both are
   set.
5. **A 413 is its own reason.** `MenuAnalysisFailureReason.tooLarge`: the
   server answered, so it is never `backendUnreachable`. A scan page over
   the cap is now 413 `tooLarge` (was 422); a body over the cap is still 413
   `payloadTooLarge`, and the client reads any 413 as `tooLarge`. The Scan
   tab says the pages are too large to send (no Retry); a menu too large
   for `/v1/classify` falls back to the rules with that reason; a website
   PDF says it is too large for the server. Since the app keeps every page
   under the cap, a 413 means the app and the server disagree.

**Alternatives rejected.**

- *A PDF engine on the device* (`pdfrx`, PDFium): renders and extracts, but
  adds about 4 to 5 MB of WebAssembly to the web build and native binaries
  to both phones, and its text extraction is not the server's, so "the same
  words" would have to be re-proved. Syncfusion's PDF library is not free.
- *Sending the text layer as words with positions*: a new wire contract,
  and the structurer would lose the font size and weight it reads headings
  from (D33).
- *Rasterising pages*: turns a text page, which the reader reads exactly,
  into OCR, which it reads worse (D33's measurement).
- *A higher cap*: 4 MiB pages do not fit Cloud Run, and a 14 MB menu would
  not fit any page cap.

**Cost.** `archive` (MIT, already in the build through `image`) becomes a
direct dependency for zlib; nothing else is added. The web build's
`main.dart.js` grows by the shrinker's code only: 4,703,566 → 4,778,479
bytes (+75 KB, +1.6%; gzipped 1,321,102 → 1,346,698, +26 KB). On the web
`archive` inflates in pure Dart and `compute` runs on the UI thread,
between the shrinker's yields.

**Not verified.** The shrinker has run on two real files, on a Windows
laptop (Dart VM and AOT). No phone, and no browser, has shrunk a PDF: the
times above are a laptop's, and a mid-range phone is expected to take about
three times as long (under a second for the first file, 6 to 8 s for the
second), a phone's browser longer, since the JPEG decoding is pure Dart
everywhere. No hosted server has received a 24 MiB scan, and the website
path's 32 MiB download has run against mocked sites only. `/v1/website/fetch`
returns a PDF base64-encoded, so a PDF over about 24 MiB there would pass
Cloud Run's 32 MiB response cap; only the device fallback reads that route.
The new copy is a draft awaiting the owner's sign-off, except the nine strings approved on 2026-12-08.


### D36 — Photos are read by Tesseract at once and by Surya in the background (decided; built and joined, off by default)

*(Amends D33. Issue #572, part of epic #561; the plan is issues #562 to #572.
The owner, 2026-12-07: "choose the model and add issues for ketoclub to work
with it." The choice was made by Claude from the bake-off numbers in
`docs/OCR_PHOTO_BAKEOFF.md`. Status amended on 2026-12-08, after #564 to
#571 merged on `claude/keton-epic` and the pieces were joined on
`claude/keton-photo-pipeline`. Amended again on 2026-12-16 by the owner's
decision that Surya stays off and Tesseract reads with `tessdata_best` only;
see the end of this entry.)*

**Context.** D33 reads a PDF page from its text layer and a picture with
Tesseract. On the owner's own menu photos that served reader agrees with the
hand transcription on 41% of the dishes (16% on the six phone photos). The
bake-off of 2026-12-03 and 04 ran every free reader that could be run on this
machine on 23 of the owner's photos (547 dishes, nearly all Hebrew) and on
#505's 14 units, scoring the share of dishes Keton 0.4 judges as it judges
the hand transcription.

| Reader | Owner's photos | Phone photos (6) | #505 units | Weights |
|---|---|---|---|---|
| Chandra OCR 2, its own prompt | 66% | 45% | 54% | 4.7 GB |
| Surya 2.5, small images scaled up | 64% | 47% | 68% | 0.8 GB |
| Qwen3.5-9B, JSON | 61% | 50% | 52% | 6.6 GB |
| Tesseract best, with price rows | 46% | 22% | 62% | 19 MB |
| Served reader (D33) | 41% | 16% | 70% | 5 MB |

The top three are a tie on the owner's photos: 23 photos cannot separate 2 to
5 points.

**What was decided.**

1. **Surya 2.5, with small images scaled up first, is the background reader
   for photos.** Reasons: it is the only one of the top three that could fit a
   free host (0.8 GB of weights and about 2 GB of RAM, against 4.7 to 6.6 GB
   of weights and 5 to 8 GB of RAM); it is the best on #505's units; it is the
   fastest of the three (9 s a page on the bake-off GPU, 200 to 490 s on 8
   desktop cores); and `backend/tools/ocr_read.py` already runs it.
2. **Three lanes.** A PDF with a text layer is read from that layer, as D33
   does: nothing changes (84% on #505's PDF pages). A photo is answered at
   once by Tesseract, as today. The same photo is then read again by Surya in
   the background, and the better reading replaces the first one when it is
   ready.
3. **The fallback is Qwen3.5-9B (Apache-2.0)** if the owner rules out Surya's
   licence. `docs/SURYA_LICENCE.md` (#563, read on 2026-12-07) corrects the
   bake-off's figure: the cap on Surya 2.5's weights is **$5M** of gross
   revenue in the prior year and no more than $5M raised in total, not $2M
   ($2M is Chandra's). The licence also forbids any use that competes with a
   Datalab product or service and asks for credit and for its restrictions to
   pass to users. The owner accepted it on 2026-12-08 (#563); the text was
   read again, unchanged, on 2026-12-16 (`docs/SURYA_LICENCE.md` section 13).
4. **Free, and no cloud reader.** No paid model or host (2026-11-15) and
   nothing to a cloud OCR service (2026-12-02).

**What is built, and what is not.** All of it is off by default
(`SCAN_PHOTO_READER=tesseract`): then no Surya object is built, a scan answer
carries no `improvement` ticket, and `/v1/scan` answers exactly as D33 says.
With `SCAN_PHOTO_READER=surya` and `SURYA_SERVER_URL` set, the pieces run as
one pipeline:

1. `POST /v1/scan` answers at once with Tesseract's reading (D33), and with
   it the readability gate's answer for each photographed page
   (`app/reading/readable.py`, #565), worked out from the words Tesseract
   already read (`Scanned.readability`): no page is read twice to decide.
   When at least one photographed page is `readable`, the answer carries
   `improvement {id, state: "queued"}` and the pages are queued
   (`app/services/scan_improve.py`, #567).
2. A worker thread runs `SuryaImprover` (`app/services/surya_improver.py`):
   each readable photograph is read by Surya (`app/reading/surya.py`, #564,
   loop-guarded, #566); with `SCAN_WORD_FIX` on, its lines go through the food
   lexicon (#570); Surya's blocks become dishes by position
   (`app/reading/surya_structure.py`, #569), never through the paste parser.
   A page that was not improved (a text-layer page, a page the gate refused,
   a scanned PDF page, a page whose read fell back to Tesseract or was
   unread) keeps the first reading's dishes, in page order.
3. The menu is classified as `/v1/scan` classifies (the analysis cache,
   Keton, the rule engine), on the app's event loop (below). The job ends
   `done` with the result when it has at least as many dishes with a
   description or a price as the first reading (`replaces_first`), else
   `done` with `keptFirst`; `failed` past `SCAN_IMPROVE_JOB_TIMEOUT_SECONDS`
   (it stops at the next page).
4. The app polls `GET /v1/scan/improvements/{id}` every 20 s and replaces the
   first reading (#568).

**Keton from the worker thread.** Keton's slots are an `asyncio.Semaphore` of
the app's loop and its bucket is keyed by an install id, which no job may hold
(D24's rule). `BackgroundClassifier` schedules `classify` on the loop with
`asyncio.run_coroutine_threadsafe`, under `ClassifyContext.background`: no
install id, so no bucket is spent, and a Keton slot is taken only at a moment
when one is free and no live request waits for one
(`keton_classify.slot_when_idle`), polling every 50 ms and never joining the
semaphore's queue. A live `/v1/scan` or `/v1/classify` request is therefore
never queued behind a background one; at worst it waits for the one inference
a background job is already running, which its own `KETON_DEADLINE_SECONDS`
still bounds. The background job has no deadline for a slot; a job asked to
stop cancels its wait. Its answers count in `/v1/admin/metrics`' `menus` as
any scan does (source `scan`).

**What else came with the join.** The job id is the only key to a result for
24 hours, so the request log and uvicorn's access log write
`/v1/scan/improvements/{id}` in its place
(`app/services/request_logging.py`). `/v1/admin/metrics` has a `photo_reader`
block: pages read by Surya, cut off at the token limit, fallen back to
Tesseract and unread; requests and retries; lines the loop guard removed or
shortened; pages the gate skipped as too small or as holding no text. A
scanned PDF page is not sent to Surya: its reader takes JPEG and PNG
pictures.

**What the real check showed (2026-12-08, one desktop, GPU).** The backend
with the real Keton 0.4 bundle, Tesseract (`tessdata_fast`) and
`SCAN_PHOTO_READER=surya`, against a local llama-server serving Surya on an
RTX 2080 SUPER; two public #505 photo units, posted one at a time:

| Unit | First answer | Dishes (with a description) | Improved answer | Surya's dishes | Result |
|---|---|---|---|---|---|
| A Hebrew restaurant photo (web) | 6.0 s | 27 (25) | 19.8 s | 14 | first kept |
| The English ranch page, phone-shot (synthetic) | 4.3 s | 21 (15) | 13.4 s | 13 | first kept |

Surya read both pages on the first request (12.3 s and 6.3 s), the loop guard
removed nothing, and both improved menus were classified by Keton from the
worker thread. On both, Tesseract's reading had more dishes with a
description, so the replace rule kept it. On #505's units the two readers are
close (70.2% served, 72% for Surya structured by position, #569); the gain the
bake-off measured is on the owner's photographs (41% served, 69% structured),
which are not public and were not posted. Two pages say nothing about how
often the replace rule picks the better reading.

**Not verified.** No Surya read has run on a hosted backend, and no free
host has been measured (#562 is open: it is the gate, and if a page takes too
long Surya stays off; `docs/SURYA_HOSTING.md` found no free place that meets
10 minutes a page). The owner accepted Surya's licence on 2026-12-08, after
its real terms were read (`docs/SURYA_LICENCE.md`, #563). No improved reading has
replaced a first one outside the tests, and the app's replacement has run
against fakes and a faked backend only. Every bake-off figure is from one
Windows desktop with an RTX 2080 SUPER (and its 8 CPU cores for the CPU
range), on 23 photos and one transcriber's truth, with one quantisation and
one decoding setting per model.

**What it costs.** A second reader is a second copy of the reading path to
keep right; a result that changes after the user has seen it (the notes under
the first reading's address and the Keep pin are not carried over, and an old
address does not load); a job queue the backend did not have; a licence with
conditions; and 0.8 GB of weights plus a llama.cpp server on the host.

**Amended 2026-12-16: Surya stays off, and Tesseract reads with
`tessdata_best` only (#571, #562).** The owner, after `docs/SURYA_HOSTING.md`
found no free host that reads a page within 10 minutes: "Surya stays off; the
photo reader is Tesseract best only; revisit only if a free host becomes fast
enough." Nothing in the Surya lane changed: it stays built and off behind
`SCAN_PHOTO_READER=tesseract`. What changed is the instant reader's models:

- **The default is Tesseract's `tessdata_best` pair for `heb` and `eng`**
  (19 MB, Apache-2.0), no longer `tessdata_fast` (5 MB, what Debian's
  `tesseract-ocr-heb` installs). `backend/app/reading/tessdata.py` pins both
  files by sha256 at one commit of `tesseract-ocr/tessdata_best` (the 4.1.0
  tag; the bytes #571 measured). With `TESSDATA_DIR` empty (still its
  default) the server reads them from `backend/tessdata_best`, beside `app/`,
  which `backend/tools/fetch_tessdata.py` fills and checks; a set
  `TESSDATA_DIR` wins as before. If that folder lacks either file, the server
  logs `tesseract models=installed` once at startup and reads with the
  models Tesseract was installed with, so a setup from before this keeps
  reading photographs (`app/reading/tesseract.py`, `models_folder`).
- **The image holds `tessdata_best` and nothing else.** `backend/Dockerfile`
  adds each file with `ADD --checksum` (the build fails on any other bytes)
  to `/srv/tessdata_best`, which is that default folder in the image, and a
  dpkg filter keeps out Debian's own `eng` and `osd` files, which
  `tesseract-ocr` depends on; `tesseract-ocr-heb` is no longer installed.
  `tests/test_image_files.py` keeps the Dockerfile's pins equal to the
  module's, and `tools/check_image_build.sh` checks, in the built image,
  that the server picks that folder, the files match the pins, Tesseract
  lists both languages from it, and no other `.traineddata` exists. The
  image with no bundle went from 551 to 555 MiB, and from 181 to 190 MiB
  compressed (CI, 2026-12-16); the compressed ceiling moved from 200 to
  210 MiB to keep about a tenth for growth.
- **What it buys and costs** (#571, inside the served reader,
  `docs/OCR_RESEARCH.md`): Keton agreement 43.5% against 41.3% on the
  owner's 23 photos and 71.1% against 70.2% on #505's units, a gain within
  the noise of 23 photos (#571's own rule was met by one dish, and not met
  at the app's 1280 px); about a tenth more lines that are not dishes; fewer
  green dishes lost (14 against 22); 1.8 to 2 times the time, about 5 s a
  photographed page on one desktop core, a dense one up to 19 s. The 46% of
  the bake-off was the research reader's, with a price-row repair the served
  reader does not have. `OCR_PAGE_TIMEOUT_SECONDS` stays 30, which held on a
  quiet desktop core; 60 is advised on a slower or shared one.

**Not verified** for this amendment: no hosted core has read a page with
`tessdata_best`, so the timeout's margin on Cloud Run's vCPU is unmeasured.

### D37 — The net-carb limit and the dietary toggles leave Settings

*(Amends D31, D34 and the Settings entries of D14, #135 and #143. The owner's
decision of 2026-12-07; branch `claude/keton-settings`, merged on
`claude/keton-epic`.)*

**What was decided.** No engine used the net-carb limit, yet Settings promised
that dishes above it are never green, and Keton ignores the dietary toggles,
which only the on-device rule engine applied. Settings lost both groups and
their wording in both languages. `AppSettings` no longer holds or writes
`netCarbLimitGrams`, `seedOilFree`, `dairyFree` or `carnivoreOnly`; a record an
older build saved still reads, the keys ignored, and the next save drops them.
Every caller classifies under the default options (6 g, no constraint), so an
analysis cached under any other options is made again. The rules legend states
the fixed 6 g line.

**What stays.** The rule engine, `ClassificationOptions`, the dietary
constraint strings and the wire are unchanged, so no golden moved, and the
backend still reads a request's options. That code is dormant on purpose:
removing it needs the goldens and the Python port changed together, and the
owner has not decided it. Where §6.2, D31 item 6, D34's "Kept" paragraph and
the storage table in §6.4 speak of the limit and the toggles as settings, they
are history.

### D38 — Keton judges a long menu's remaining dishes in a background second pass

*(Amends D31 and D36. The owner's decision of 2026-12-08; branch
`claude/keton-over100`, off `claude/keton-epic`.)*

**Context.** D31 has Keton read a menu's first `KETON_MAX_DISHES` (100) dishes
and the rule engine the rest, so one request stays inside
`KETON_DEADLINE_SECONDS` on one vCPU. About 17% of Wolt menus are longer
(#552), and their tail kept rules verdicts for as long as the analysis stayed
cached.

**What was decided.** An answer that left dishes past the cap to the rule
engine is still sent at once, unchanged, and the server then judges exactly
those dishes with Keton in the background:

- **One machinery, two queues.** D36's `ImprovementQueue` became a
  `_JobQueue` base (job ids from `secrets.token_urlsafe`, the TTL sweep, the
  worker loop, the metrics family, the job timeout) with two kinds:
  `ImprovementQueue` (Surya's page reading, D36) and `MenuImprovementQueue`
  (the second pass, `backend/app/services/scan_improve.py`). A menu job never
  waits behind a Surya job. Jobs are deduplicated by the analysis cache key,
  so two opens of one long menu share one job. A job holds the menu, the first
  analysis, the tail's indexes and Keton inputs, and the cache key: **never an
  install id**, and the job id never reaches a log line.
- **The same wire.** The answer carries `improvement: {id, state: "queued",
  kind: "dishes"}` (D36's ticket with a `kind`; a Surya ticket has none), on
  `POST /v1/classify`, `/v1/text-menu`, `/v1/scan`, `/v1/website-menu` and
  `/v1/venue-menus` (that route removed by D39). `/v1/scan` names the Surya job when there is one, else the
  dishes job. `GET /v1/scan/improvements/{id}` answers both kinds; a menu job's
  `pagesDone`/`pagesTotal` are 0/0, and its `result` is the same menu (same ref)
  with every dish judged.
- **How the tail is judged** (`keton_classify.finish_tail`). The dishes at
  index ≥ `KETON_MAX_DISHES` whose verdict has no Keton confidence and whose
  input is valid, `KETON_MAX_DISHES` at a time; each batch takes the inference
  slot only through `slot_when_idle`, never by joining the queue, so a live
  request never waits behind it. Each verdict replaces the rules one in the
  first analysis (a dish Keton calls not a dish leaves the list; a food one
  Keton cannot place goes to `unclassified`), the result is validated and
  written to the analysis cache under the first answer's key. A cache hit
  still holding a rules tail queues the job again, so a cached capped menu is
  finished on its next open. If the bundle changed, inference fails or the
  result does not validate, nothing is written and the job reads `failed`
  (`keptFirst: true`). A Surya re-read (D36) that is itself over the cap
  finishes its tail inline, being in the background already.
- **The app.** `BackendMenuClassifier` tells
  `ClassificationOptions.onDishesJobQueued` the id; `BackendMenuAdapter` puts
  it on `MenuFetched.dishesJob`. `MenuController.dishesJob` hands it to the
  `ScanImprovementWatcher`, which polls as for a scan (every 20 s, at most
  30 min) and shows "KetoClub is still checking the rest of the dishes…"
  instead of the scan line; while it runs, each verdict with no Keton
  confidence carries a "Still checking" pill (#578). A finished job goes to
  `MenuController.adoptImprovement`: for the open menu's own ref it takes the
  analysis only if every verdict names a dish on screen, merges it by dish
  id (a dish Keton had already judged keeps the verdict shown, #578), saves
  it in the cache, records the visit's counts again, and the line says so in
  place, at the same height. Any other end (failed, unknown, expired)
  keeps the first verdicts and the line says the rest could not be checked;
  consent withdrawn just ends the line.
- **Not counted until checked (#605).** While the job is followed, a dish
  still being checked (`MenuController.isStillChecking`: a verdict with no
  Keton confidence, while `checkingRest`, which the menu screen sets from
  the watcher through `followSecondPass`) is in no verdict tile, not in the
  keto score (`VerdictCounts.of(…, leaveOutUnconfirmed: true)` counts it in
  `stillChecking` instead) and listed under no verdict filter, so a tile
  still lists exactly its count (#585); under "All" it is listed with its
  pill. The line says how many food dishes that leaves out ("KetoClub is
  still checking 40 dishes, so they are not in the counters or the score
  yet…") and keeps room for every text it may show. When Keton's verdicts
  arrive, or the job ends without them, those dishes count. The visit
  history and the cache keep every verdict, as before, and are written
  again at the swap. Under "All" the "Showing" line counts dishes as the
  tiles do, food only (D21), and names drinks and extras apart ("Showing
  17 dishes, plus 6 drinks and extras"; QA round 2, F7).
- **On by default.** `KETON_BACKGROUND_TAIL=true`; false answers exactly as
  D31 did (no ticket, no job). Also `KETON_TAIL_MAX_QUEUE` (20),
  `KETON_TAIL_JOB_TIMEOUT_SECONDS` (1800), `KETON_TAIL_RESULT_TTL_SECONDS`
  (3600). The queue runs only when Keton is the selected classifier.

**What it costs.**

- The app follows a job only while that menu screen is open in the session;
  after a restart the registry is empty, so the device's cached capped
  analysis stays until a refresh or the 24-hour cache expiry, when the server's
  cache answers complete.
- A menu job still waits 20 s for its first check, although it finishes in
  seconds when the server is idle.
- A refresh or re-analysis started while a job is followed is not followed
  itself; the first job's result still replaces the verdicts if its dishes
  match.
- While the rest is checked, a verdict filter hides the dishes still being
  checked (#605): they are found under "All" until the swap. The Recent
  tab's score for that visit still counts their quick verdicts until then.
- The shared menu store (D24) keeps whatever analysis was uploaded first, the
  capped one included.
- The status route keeps its `/scan/` name for both kinds.
- Unverified beyond tests: no live server has run a second pass, and its CPU
  cost on one vCPU beside live traffic is unmeasured.

---

### D39 — The server leaves Wolt and 10bis alone, the quick score goes, and no platform photo is shown

*(Amends D11, D13, D21, D24 and D25; reverses D21's first decision. The
owner's decision of 2026-12-08: follow `docs/RESTAURANT_SOURCES.md`,
direction B, its removals first. Branch `claude/keton-sources`.)*

**Why.** `docs/RESTAURANT_SOURCES.md` §2.3 found the highest exposure to
Wolt's and 10bis's terms in four places: KetoClub's own server fetching and
keeping their menus and lists, the automatic quick score fetching menus the
user never opened, showing their photographs, and the two recorded menus in
the repository. §5 step 1 removes all four before anything is hosted; this
decision is the first three. The recorded menus are replaced on their own
branch (`claude/keton-fixtures`).

**What was removed.**

1. **The backend fetches nothing from Wolt or 10bis.** The raw proxy routes
   (`/v1/proxy/wolt/…`, `/v1/proxy/tenbis/…`), the discovery proxy, the
   complete-result routes `/v1/venue-menus/{source}/{id}`,
   `/v1/venues/nearby` and `/v1/venues/search`, the services behind them,
   their settings and their tests are deleted. The proxy cache table is
   retired. The Python Wolt venue mapper and its golden (`wolt_venues`)
   left the parity corpus with them; the Wolt and 10bis *menu* mappers and
   their goldens stay, because Keton's tooling reads dish text through them.
2. **The shared menu store keeps no Wolt or 10bis menu.** `POST /v1/menus`
   accepts a scan, a pasted menu or a website menu only, and the app never
   uploads a Wolt or 10bis menu (`isStorableSource`). Rows an older build
   stored under those sources are deleted when the backend starts.
3. **The quick score is gone, automatic and tapped.** Discovery fetches no
   menu for a card. A card shows numbers only when this device already has
   the venue's menu and analysis in its cache, because the user opened it.
   `estimateMenuRepository`, `estimateClassifier`, "Quick score the rest",
   its progress row and both limits are deleted.
4. **No Wolt or 10bis photograph is read or shown.** `Dish.imageUrl` and
   `Venue.imageUrl` are gone from the models and the mappers (an old cache
   entry's `imageUrl` key is ignored), the dish card has no picture, and a
   venue card's banner is a plain placeholder with a restaurant icon.
   `PhotoTile` draws only that placeholder. The goldens lost the key.

**What a user sees now.**

- **On a phone**, nothing about Wolt or 10bis changes but the pictures and
  the scores on unopened cards: the phone itself lists Wolt's venues and
  reads a Wolt or 10bis menu, as with no backend (D17). With a backend URL
  it then asks `/v1/classify` for the analysis, under the consent, and
  falls back to its own rules. A website menu still goes to
  `/v1/website-menu` first.
- **On the web build**, Wolt and 10bis cannot be read at all: both refuse a
  browser (no CORS) and nothing forwards the request any more. The Wolt and
  10bis adapters and the Wolt venue search answer `blockedByBrowser` at
  once and send nothing. Explore shows no location, list or name search:
  it says what works in a browser, with ways to the Scan tab and to a
  restaurant's website, and its field takes a website address (#574). A
  Wolt or 10bis link opens a titled page offering the Scan tab and Back
  (#575). Scans, pastes and restaurant websites work as before.
- **The consent text** says only a scanned, pasted or website menu is
  stored on KetoClub's server.

**What was deliberately left, for the owner** (`RESTAURANT_SOURCES.md` §5
steps 2 to 5 and §6):

- Whether "paste a Wolt link" stays on the phone (§6 Q1), and §5 step 4's
  cautious default of turning such a link into "Find on Wolt" plus a prompt
  to scan or paste. On the phone the link field and its hints are
  unchanged.
- The phone's own Wolt venue list, which step 2's open-data list (Overture
  Maps) would replace. Not built here.
- `/v1/classify` still receives a Wolt menu's dish text from a phone, and
  the backend's analysis cache and Keton's prediction log keep what it
  answered.
- Keton was trained on Wolt menus (§6 Q5); the repository's history (§6
  Q6); users' own photographs (§6 Q7); the lawyer's questions (§2.4).
- ~~`tabit` and `ontopo` stay accepted by the store, since neither has an
  adapter; the website reader may still follow a restaurant's link to
  wolt.com.~~ Closed by #603, below.

**Cost.** Explore on the web shows no list, and cards on a phone show no
score until opened. The pre-D39 behaviour in D11, D13, D21, D24 and D25,
and in §6.1 and §6.5, is history where it says otherwise.

**Amended by #603** (the owner's approval on the Decision Desk, card 71,
2026-12-08). Tabit and Ontopo are platforms under the same kind of terms, so
D39's two remaining gaps are closed:

- **The store refuses `tabit` and `ontopo` too.** `POST /v1/menus` accepts
  `scan` and `website` only (`MenuStoreSource`); the other four sources are
  the same 422 on `source`, with no log line, and `GET` of one is 422.
  `RETIRED_SOURCES` names all four, so their rows go at startup. The app
  never uploads them (`isStorableSource`).
- **The website reader never requests a Wolt, 10bis, Tabit or Ontopo page
  while it looks for a menu.** A JSON-LD `hasMenu` (or `Menu` `url`) and a
  page link whose host is one of theirs or a subdomain of one is skipped as
  if absent, so the next candidate, or the page's own text, is read. The
  hosts are `platformHosts` (`lib/utils/platform_hosts.dart`), exported as
  `website.platformHosts` in the golden `vocabulary.json`, which the Python
  port (`backend/app/website/platform_hosts.py`) reads, and the golden
  website corpus pins the skip on both sides (`inline_platform_*`).

  Not covered: the fetchers still follow a redirect, so a restaurant's own
  menu link that answers 3xx to a platform is fetched there; and a Tabit or
  Ontopo URL the user pastes is read as a website, since neither has an
  adapter.

**Amended by D61** (the owner's decision of 2026-12-16). "What a user sees
now" on a phone is history: a phone reads neither Wolt nor 10bis and lists
no Wolt venues, and a Wolt or 10bis link gets the same page on a phone as in
a browser, under its own reason, `platformNotRead`. Two of the items left
for the owner above are answered: "paste a Wolt link" does not stay on the
phone, and the phone's own Wolt venue list is gone (the map, D44, is the
list of restaurants).

### D40 — A menu's language picks the engine that answers it; English has none yet

*(Amends §6.2, §10 and D24. The owner's decision of 2026-12-08: "For now -
English menus are not supported." Issue #579; branch `claude/fix-r1-g5`.
If another branch also took D40, renumber this one at the merge.)*

**Why.** Keton 0.4 learned from Hebrew menus, and on an English menu its
verdicts are noise. Showing them, or the rule engine's in their place, tells
a user something KetoClub does not know. The owner will train a separate
English model ("Keton-en"); until it ships, an English menu gets a notice
instead of verdicts.

**The menu's language.** One pure function on each side, pinned together by
the golden `menu_language.json`: `menuLanguageOf` in
`lib/utils/menu_language.dart` and `menu_language` in
`backend/app/keto/language.py`. It answers `he`, `en` or `unknown`:

1. Each dish is read once, by its name and description, never a heading (a
   pasted menu's first heading is named in the UI's language, which must not
   decide the menu's). A Hebrew letter makes it a Hebrew dish ("המבורגר BBQ"
   included); otherwise a Latin letter makes it a Latin one; otherwise it is
   not counted. Notice lines are never counted.
2. Only food dishes are counted when any food dish has a letter, as the keto
   score counts food alone (D21): a Hebrew bar that names its cocktails in
   English stays Hebrew. With no such food dish, every dish is counted.
3. The menu is `en` when its Latin dishes are more than
   `englishShareThreshold` (0.5; `ENGLISH_SHARE_THRESHOLD`) of the counted
   ones, so a tie is `he`. `other` (#632) when the dishes with no Hebrew
   letter, in Latin or any other script (Cyrillic, Arabic), are more than
   half and the Latin ones alone are not. `unknown` when nothing is counted
   (no dish, or only digits and symbols); it is served as Hebrew is.

**The engine choice.** One place on each side says which engine answers a
language: `engine_plan` in `backend/app/services/classify.py` (with
`UNSERVED_LANGUAGES = {"en", "other"}`) and `unservedLanguageFailure` in
`lib/services/classifier/classifier_router.dart` (with
`unservedMenuLanguages = {MenuLanguage.en, MenuLanguage.other}`). Today
`he` and `unknown` go to Keton 0.4 (or the rules, as before) and `en` and
`other` to no engine; `other` has its own reason, `otherLanguage` (422
`otherLanguage`), whose copy says "not in Hebrew" rather than "English". **This seam
is where Keton-en will route per request:** once it is served, `en` leaves
the two sets and `engine_plan` sends an English menu to it, with nothing
else changed.

**On every path.**

- **The server.** `classify()`, the one path every text analysis takes,
  raises 422 `unsupportedLanguage` before any engine runs, so
  `/v1/classify`, `/v1/text-menu` and `/v1/scan` answer it with nothing
  spent and no improvement job queued. `/v1/website-menu` answers the menu
  with `analysis: null` and stores nothing. `POST /v1/menus` refuses an
  English menu with 422, and the scan improver keeps the first reading.
- **The app.** The router answers `MenuAnalysisFailed(unsupportedLanguage)`
  first, before consent, and sends nothing. `MenuController` asks the same
  function to keep an English menu from the paths that skip the router: it
  never reuses a cached analysis or one that came with the fetch for it (an
  older build or server may have made one), never uploads it to the shared
  store, and refuses a second pass's verdicts for it. So a paste, a scan, a
  website menu, a Wolt or 10bis menu on a phone and the cache all end the
  same way.
- **What the user sees.** The menu, unjudged, under the notice "This menu
  is in English. KetoClub reads Hebrew menus only for now, so it shows no
  verdicts for this one." No score, no counts, no waiter lines, no Retry
  and no rules fallback. The Scan tab says "This menu is in English.
  KetoClub reads Hebrew menus only for now." with no Retry; a website PDF
  says the same as its reason. The UI language plays no part.

**Cost.** An English menu, and a mostly English bilingual one, shows no
verdicts at all until Keton-en exists. The threshold counts dishes, not
letters, so a Hebrew menu with more English-only food names than Hebrew
ones is English. An older app reads the server's 422 as
`backendUnreachable` and falls back to its rules. A Recent row recorded
before this change keeps its old score, because a visit's score is never
erased by a later open with none.

**Amended by #725 (2026-12; the owner chose option (c)).** A menu printed
once in Hebrew and again in English sat on the threshold, and a few extra
English lines made the whole of it `en` with no verdicts (Anastasia's PDF:
52 Hebrew food dishes to 58 Latin). A menu with a Hebrew part of its own is
now `he`: when more than half its counted dishes have no Hebrew letter, but
its Hebrew dishes are at least `hebrewPartShare` (0.4;
`HEBREW_PART_SHARE`) of them and at least `hebrewPartMinDishes` (3;
`HEBREW_PART_MIN_DISHES`), `MenuScriptTally.bilingual` is true. Only that
part is judged: `servedPartOf` / `served_part` withholds every dish but a
notice line whose name and description have letters and no Hebrew one (its
English copies, its drinks named in English, any dish in another script),
and the engines judge the rest. The withheld names are added to the
analysis's `unclassified`, so the menu screen lists them under "Not read",
never judged. On the server `classify()` does it before the analysis cache
(whose key is the Hebrew part's) and adds the names after the answer is
counted; a second pass (D38) answers the whole menu with the names still
listed. On the device the router sends the whole menu to the backend, which
withholds them itself, and its rules judge the Hebrew part only.

Why 40% and three. A menu printed in both languages sits near half, and its
English half usually holds a few more lines (English-only specials, a
description read as a dish); 40% leaves that margin. An English menu that
names a dish or two in Hebrew sits far lower, and the floor of three keeps a
small English menu with two Hebrew names English (`one_over_the_tie`, two of
five, stays `en`); three is also how many priced lines the website reader
takes as a menu (#577). A menu whose Hebrew dishes are more than half is
untouched: its English-named dishes still go to Keton, as before. A purely
English menu is `en` exactly as before. When Keton-en is served, the
withheld dishes are the ones it will take.

### D41 — A dish's reason is written in every interface language; the app shows its own

*(Amends §6.2, §6.3, §12 and D31. Issue #601; branch
`claude/why-ui-language`. The owner, 2026-12-08: "If the user chose to use
the app in a certain language the app will be presented in this language."
If another branch also took D41, renumber this one at the merge.)*

**Why.** §12 put every analysis text in the menu's language, because the
waiter script is read aloud in that restaurant. The reason line ("why") is
not: the user reads it, so a Hebrew menu in the English app showed a Hebrew
sentence among English ones. The waiter line keeps the menu's language.

**Two candidates.** (1) The server writes the reason in both languages;
(2) the app sends its language with each request and the server writes one.
(1) was chosen. A language change then needs no new request, so the reason
follows Settings while the menu is open, offline included. (2) would put
the UI language in the request and so in the analysis cache key (one
inference per menu per language, or a key that ignores it and serves the
wrong one), would make a cached analysis wrong the moment the language
changes, and would need the same field on `/v1/classify`, `/v1/scan`,
`/v1/text-menu`, `/v1/website-menu`, the second pass and the shared store.
The cost of (1) is two sentences per dish on the wire and in the cache.

**The shape.** `AnalysedDish.whyByLanguage`, a map from a language code to
the reason (`{"en": …, "he": …}`), written right after `why` and only when
set, read tolerantly (a malformed map is null and the dish is kept), so a
dish written before it reads and writes back byte for byte: no
`schemaVersion` bump (D22's and D34's costs). `why` is unchanged, in the
menu's language, for older builds. The languages are `reasonLanguages` in
`constants.dart`, exported to `vocabulary.json` as `reasonLanguages` and
read by the port (`REASON_LANGUAGES`, `reasons_by_language` in
`backend/app/keto/language.py`); a test pins them to the app's supported
locales.

- **The rule engine** (`HeuristicMenuClassifier`, `heuristic.py`) fills the
  map from the green, yellow, dietary-rule and red templates it already
  had; the golden `heuristic.json` pins the port.
- **Keton** (`compose.py`) fills it from `ketonWhy{En,He}` and
  `ketonNamedWhy{En,He}`, choosing the named words once, in the dish's own
  language, and naming them in both sentences under the same 300-unit cap.
- **The dish card** shows `whyIn(<the locale's language>)`, which falls back
  to `why`; a reason in the app's language takes the app's direction, a
  fallback `why` keeps its own (#548). An unsure dish reads the plain
  yellow's sentence in the app's language, as before but no longer in
  English alone.

No sentence was added: both languages of every reason already existed.

**Cost.** A word a reason names (Keton's named word, the rule engine's red
`{base}`) is quoted as the menu wrote it, so the English app reads "Comes
with פירה" and "Built on פסטה, which is not keto". Adding
`reasonLanguages` changed `vocabulary.json`'s bytes and so the Keton copy
fingerprint (#551, §6.4): every Keton analysis the server has cached misses
once and is inferred again. An analysis already in a device's Hive cache
has no map and shows its menu-language `why` until that menu is analysed
again. A rules-only analysis showed no reason line (D31) until #618: since
then a rules yellow or red dish shows its template sentence from the map
too, so every yellow says why in either engine (#600).

---

### D42 — No consent banner: using the app accepts the terms of use

*(Amends D16, §11 and #592's banner and location sentences. The owner's
answers on the Decision Desk, 2026-12-08, cards 58 to 60; issue #604,
branch `claude/terms-604`. D41 is #601's.)*

**Why.** The owner: "I want it to be added to terms and conditions. No
more banners anymore." The first-launch banner on Explore was the only
thing between a fresh install and its first analysis, and it pushed
Explore's content down on every new phone and browser. The two location
sentences under Settings' consent text named Wolt to a web user who has
none (D39), and the browser messages pointed to a phone app that is not
released.

**What was decided.**

1. **No banner.** `ConsentDisclosureBanner`, its five strings
   (`consentDisclosureOk`, `…TurnOff`, `…Short`, `…ShortOnDevice`,
   `…Details`), `AppSettings.disclosureSeen` (an older record's key is
   ignored and dropped on the next save), `SettingsController`'s
   `acknowledgeDisclosure` and `declineDisclosure`, and `SettingsSection`
   (the banner's way into Settings) are deleted. `VenueSearchScreen` no
   longer takes the settings store. No other banner replaces it.
2. **A Terms of use page** (`lib/screens/terms_screen.dart`, route
   `/terms`, under the Settings tab), opened from a "Terms of use" row in
   Settings → About, by tap or by keyboard. It says that using the app
   accepts the terms, then two sections, each paragraph chosen by the
   build (`termsMenuParagraphs`, `termsLocationParagraphs`):
   - *Menus.* With a backend: what the app sends KetoClub's server to
     analyse a menu (dish text, scanned pages, or a website's address),
     what the server keeps (D24, D31, D39), the install id (D12, D24), and
     that the Settings switch stops every menu being sent to be analysed or
     kept. Without one: every menu is analysed on the device and no dish
     text leaves it.
   - *Your position.* On a phone: the nearby search sends the position to
     Wolt from the phone (D39), KetoClub does not store it, a chosen city or
     street stays on the device, and a street search goes to KetoClub's
     server and Photon, or Photon alone (D28). In a browser: nothing asks
     for a position.
   The English is a draft; the Hebrew is a draft for the owner's wording
   page.
3. **Consent comes from the terms.** `estimationConsentGiven` still
   defaults to `true` (D16), now with no first-run prompt. The Settings
   switch stays; turning it off says so in a snack bar ("Analysis by
   KetoClub's server is off. Menus now stay on this device.", the
   confirmation the banner's "Turn off" gave), and a stored `false` still
   wins over the default.
4. **No location sentences in Settings.** `settingsConsentLocationPhone`
   and `settingsConsentLocationWeb` are deleted; Settings' consent
   disclosure holds the consent text alone.
5. **The browser messages name no phone app.** `fetchFailedBlockedByBrowser`
   and `venueSearchFailedBlockedByBrowser` keep the Scan tab and the
   restaurant's own website as the way out.

**Cost.** A new user is told nothing about analysis unless they open
Settings → About; an install that never opens it has accepted terms it has
not read. The terms page is the third place that describes what leaves the
device, beside Settings' consent text and the Scan tab's lines, and the
three must be kept true together. Settings' consent text still says
"Untick this to keep every menu on this device", which is loose on the web
build, where a restaurant's website is fetched through the server's proxy
(it keeps nothing); the terms page says it precisely.

---

### D43 — Keton 0.5.1 replaces Keton 0.4 as the serving bundle

*(Amends D31's "nothing has been uploaded" and "the release runbook, not
yet exercised", and D40's numbers for the bundle that serves. The owner's
decision page, 2026-12-10 00:42; issue #538, branch
`claude/keton-051-switch`.)*

**Why.** Keton 0.4 showed most keto-safe plain drinks yellow or red (69 of
170 held-out green drinks shown green), and Keton 0.5, trained with English
twins, fixed that at the cost of sugary drinks shown green (79 of 295 red
held-out drinks). Keton 0.5.1 is 0.5's data plus 4,246 labelled plain
drinks under the owner's drink rulings, and on the same held-out drinks
shows 155 of 170 green ones green and 5 of 295 red ones green
(`docs/KETON_0_5_1.md`).

**What was decided.**

1. **Serve `keton-0.5.1`** (run `tags_v2_tags_051/seed_2026`, chosen on dev
   by a rule written before training). Its pin is
   `MODEL_BUNDLE_VERSION=0.5.1`,
   `MODEL_BUNDLE_SHA256=c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f`,
   the bundle in the owner's private Hugging Face repository `keton` under
   the tag `keton-0.5.1`. The owner's sign-off of the filled-in gate table
   is this decision.
2. **Keton 0.4 is the rollback**, kept on disk (`backend/bundle/keton-0.4`)
   and under its tag; its pin is `0.4` and `5902f900…3558`. Nothing written
   under 0.4 (analysis cache rows, `stored_menus`, prediction-log records)
   is rewritten: the cache key carries the version, so 0.4's rows are
   simply no longer read while 0.5.1 serves.
3. **The gate's interval rule is confirmed as written**: rows 4 and 5 pass
   when the candidate's 95% Wilson interval overlaps the serving bundle's or
   lies above it. #538's open point is closed.
4. **The gate has a ninth row**, a red dish shown green, on every labelled
   set no bundle trains on: an exact one-sided sign test on the dishes where
   the two bundles differ, failing at p < 0.05 (`docs/MODEL_RELEASE.md` §3).
   0.5.1: 20 → 7 of 1,894 red, 4 new and 17 fixed, p = 0.9993.

**What ran.** The runbook end to end for the first time
(`docs/MODEL_RELEASE.md` §7): published and tagged, fetched back by
`tools/fetch_model_bundle.py` (`ready`, three digests equal to the card's),
a local backend on its own port answering `/v1/health` with
`"model_version":"0.5.1"` and an invented Hebrew menu stamped Keton 0.5.1,
the kill switch, a rollback to 0.4 and forward again, and the latency
budget timed for both bundles side by side. The app needed no change: its
chip reads the version from the stamp. There is still no hosted backend
(#109), so "serving" means every configured pin in this repository and on
the owner's machine.

**Cost.** One more gold dish shown green that is labelled yellow (17
shown green, 16 right; 0.4: 16 of 16); four red dishes newly shown green
(three held-out drinks, one Hebrew test dish), outweighed in row 9 by 17
fixed; a restaurant website's green drinks are still none shown green (0
of 10); every menu analysed by 0.4 is analysed again on its next request,
since its cache rows carry 0.4's version.

### D44 — The restaurant map is the first tab

*(Amends D13's "Discovery is the first tab" and #233/#262's "back to
Explore". The owner's mockups `Map`, `MapFilters` and `RestaurantPage`;
issues #653, #654, #661 under epic #648; branch `claude/map-main-page`.
The number may need to move at merge: other branches add decisions too.)*

**Why.** The owner wants a diner to open the app on the places near them
whose menus are already known, not on a search for one platform's venues.
The restaurants come from the shared menu store (D24, D39): menus scanned,
pasted or read from a website, with coordinates, served by `GET
/v1/restaurants` (#652, PR #667) with their score and counts already read
from the stored analysis, so the map classifies nothing and costs no model
request.

**What was decided.**

1. **The first tab is the map** (`MapScreen`, `/`), labelled "Map"; the
   tabs are Map, Scan, Recent, Settings. Discovery is not deleted: it moved
   to `/explore`, a page under the Map tab, linked from the map's List view
   and from the card a build with no backend shows. Back from another tab
   returns to the map. A flow that began on Explore now opens it first
   (`pumpAppOnExplore`, `backToExplore` in `flow_support.dart`).
2. **The map is `flutter_map`** (BSD-3) over `latlong2`, in one file,
   `widgets/restaurant_map_view.dart`. Tiles come from
   `--dart-define=KETOCLUB_MAP_TILE_URL` (and `KETOCLUB_MAP_ATTRIBUTION`),
   OpenStreetMap's own tile server by default, with "© OpenStreetMap
   contributors" shown on the map and the bundle id `club.keto.app` as the
   user agent. That default is an open decision for a public release: the
   OpenStreetMap Foundation's tile policy has no service guarantee, forbids
   heavy use and bulk download, and asks a heavy app to find another
   provider. The map is laid out left to right in every language; the page
   around it follows the language.
3. **A pin is a restaurant's keto score** (as printed, `toStringAsFixed(1)`)
   coloured by band: green from 7, amber from 4, red below, neutral with no
   score. Tapping one opens a card: name, where, distance, source, score,
   the three counts, "Open the menu" and "About this place". The List shows
   the same restaurants, filtered the same way. At 1080px and wider the
   List stays beside the map.
4. **The map reads what it shows.** Every rested move asks for the visible
   box (debounced 350 ms), up to three pages of 200; an area inside a
   complete earlier read is not asked again. More than 600 says "zoom in".
5. **Filters (#654) run on the device** over the area's restaurants: a
   score floor (5+, 7+, 8+), "has dishes to order as-is" (a green count of
   one or more), a distance (1, 2, 5, 10 km from the chosen place or the
   device) and a source (scan or website, the store's two). The route's
   own `min_score`, `verdict` and `source` parameters are not used: one
   read serves every filter change with no request. "Open now" and a
   cuisine filter are not built: the store has neither.
6. **The place the map looks at is Discovery's** (D26, D28): the same
   picker, the same saved city or street, the device's position on "centre
   on me". With none, the map opens on the whole country.
7. **Opening a menu opens the stored one.** The card reads the restaurant
   (`GET /v1/restaurants/{source}/{platform_id}`), puts its menu and
   analysis in the cache unless the device already holds that menu, and
   opens the ordinary menu screen at `venueRoutePath`. The menu screen
   reuses the stored analysis when it still applies, as for any cached
   menu. *(#722: such a menu is addressed by its place's store key,
   `place/<id>` (`isPlaceRef`). It is named by the restaurant's stored
   name, which the card passes and the visit history then keeps, else
   "Unnamed restaurant" as its pin; its source line reads "Restaurant
   website" or the scan's own word; it offers no "open on" link; and it
   never shows "Which restaurant is this?", since its restaurant is named
   and placed already. The key itself is never shown.)* *(#737: a browser
   shows the key's own slashes in the address bar,
   `/venue/scan/place/osm:node/42`, so `venueRefFromPath` reads everything
   after `/venue/scan/` or `/venue/website/` that begins `place/` as the
   key: a reload, a bookmark or a copied address opens the same menu.)*
   *(#736: such a menu is read again from the store, never from a website,
   by `StoredMenuAdapter`, one per store source, which `di.dart` registers
   before every other adapter. It reads the restaurant route the card
   reads (`RestaurantMapService.read`) and answers the stored menu under
   the place key with the stored analysis on `MenuFetched.analysis`, so a
   copy past the device's 24 hours is replaced by the store's, and a
   scanned one, which has the store to be read again from, is no longer
   served however old: the repository loads any scan reference an adapter
   handles like any other, and the menu screen offers Refresh and the
   "Showing the menu saved on …" line for it. The menu keeps the time it
   was read, so a stored menu older than a day is asked for again on
   every open, one restaurant read each. There is no device fallback: the
   store's failures are the answer, three of them its own
   (`placeMenuNotFound`, `placeMenuNoServer`, `placeMenuUnreadable`, §10),
   and with a copy kept it is shown with the reason.)*
   *(#738: so a link to such a menu, `/venue/{scan|website}/place/<id>`,
   opens on a device that never opened it: the device keeps nothing, the
   adapter reads the store, and the menu is named by the restaurant's
   stored name, carried beside it as `MenuFetched.storedName` rather than
   on the menu, so it names the visit only when no opener's hint, earlier
   visit or rename does. With no backend in the build the page says
   `placeMenuNoServer` and with no stored menu `placeMenuNotFound`, never
   `scanNotSaved`. `appLinkFor` gives a scanned pin's menu an app link,
   which its failure page offers to copy.)*
8. **A restaurant page (#661)** at `/restaurant/{source}/{id}` shows the
   read-only part of the mockup: name, place, score, counts, "Open the full
   menu" and when the menu was last added. Tips, diner ratings, likes and
   "diners confirmed" are not built here.
9. **No backend, no map data.** With no `KETOCLUB_BACKEND_URL`,
   `NoRestaurantMapService` answers and the map says there are no
   restaurants yet, with "Scan a menu" and the link to Explore. A backend
   without the route (404) reads as unreachable.

**Cost.** A second map of the country beside Wolt's own venue list, and
the two do not merge: a Wolt venue near a stored restaurant is not on the
map. Pins are not clustered, so a zoomed-out city is a pile of pins. The
default tile server is a third party the app depends on for a public
release, and nothing about the map has run on a phone or against a live
backend.

---

### D45 — My places: liked restaurants, dishes that worked and the usual order stay on the device

*(Issue #655 and the on-device half of #656, epic #648; branch
`claude/my-places`. Built from the owner's `MyPlaces` and `DishFeedback`
mockups, approved 2026-12-12. The number may need to move if another
decision of the epic lands first.)*

**What was decided.**

1. **A fourth on-device store, `MyPlacesStore`** (the `my_places` Hive box,
   opened lazily like `menu_history`), holds one `PlaceMemory` per menu:
   `likedAt`, the dishes marked (`DishMemory`: worked or not, a note, the
   waiter line, when) and one `UsualOrder`. It is keyed by
   `storageKeyFor(ref)`, so a platform venue, a website and a scan's
   fingerprint ref (D23) all work. **Nothing in it leaves the device**:
   `test/architecture/my_places_local_test.dart` pins that only the listed
   files import the store or its two controllers and that those import no
   HTTP client or server-facing service. Sync waits for accounts (#658).
2. **A dish's identity is its category and name, normalised**
   (`dishMemoryKey`: `TextNormaliser.normalise` of each), not the
   platform's dish id, which a refresh may change and a paste or scan does
   not keep. The same name under another heading is another dish.
3. **The Recent tab becomes "My places"**, in the same place and at the
   same `/saved` and `/recent` addresses, with three chips: Liked, Dishes
   that worked, Recent. Recent is the visit history list unchanged (D23).
   The tab opens on Liked when something is liked, else on the dishes that
   worked, else on Recent, so a person who keeps nothing sees the list they
   always saw. The "Did not work" section sits under Liked, as drawn.
4. **The menu screen** gains a heart in the app bar, a "How did it go?"
   action on each green and yellow dish card (an outcome row replaces it
   once answered), and a "Last time" box under the header: the usual order,
   else the dish that last worked, with "Show my usual order as a waiter
   card" opening the existing `WaiterCardSheet` with the saved line.
5. **Settings' Clear empties My places too**, and its confirmation and
   "cleared" lines say so; Clear is offered while either the Recent list or
   My places holds something.

**Not built here:** the mockup's "Share with other diners" switch and its
"The verdict on this dish is wrong" link (#656's backend half, #543), the
"Sign in to keep these" prompt (#658), hiding a dish that did not work from
suggestions, and sorting liked restaurants first on the map (the map's own
issue).

---

### D46 — A menu goes on the map only once its restaurant is named

*(Amends D24 rule 5 and its rename upload, and D39's "scans, pastes and
website menus" upload. Issue #651, epic #648, branch
`claude/name-the-restaurant`; it needs the backend fields of PR #667.)*

**Why.** The owner: whoever adds a menu from a PDF, a photograph, a paste
or a website must pick the restaurant's exact place, as on a maps
service, before it shows on the community map. A scan's ref is its content
fingerprint (D23) and a website's is its address: neither says where the
restaurant is, so a stored scan could not be put on a map at all, and two
scans of one restaurant were two rows.

**What was decided.**

1. **A "Which restaurant is this?" step** (`screens/name_place_screen.dart`,
   `NamePlaceController`), opened from a card on the menu screen of any
   menu whose source can be stored (`isStorableSource`) in a build with a
   store: a name field, a search that runs only on an explicit tap or the
   keyboard's search key (D28's rule), the places that match (name and
   address), "It is not in the list. Add the place by hand" (a name and a
   street from the D28 street search), a note when the picked place already
   has a menu on the map (`GET /v1/menus/{source}/place/<id>`, sent with no
   install id), "Share this menu with everyone" (ticked by default) and
   "Put it on the map".
2. **The restaurant search is Photon directly** (`RestaurantSearchService`,
   `PhotonRestaurantSearchService`, `osm_tag=amenity`, Israel's box; the
   mapper keeps restaurant, cafe, fast_food, food_court, bar, pub,
   biergarten and ice_cream, in Israel, with a name and an OSM id). There is
   no backend route for it yet, so nothing changed in Python. Google Places
   was ruled out: its terms forbid storing results (PR #668's research).
3. **A place is a `RestaurantPlace`**: an id (`osm:<type>/<id>`, or
   `hand:<lat>,<lon>:<name hash>` for a place added by hand), a name, an
   address, a city and coordinates. It lives in the visit history
   (`VisitEntry.place`, `placeShared`), never on the `Menu`, so a scan's ref
   stays its fingerprint (D23). Naming a place also names the history entry
   after it.
4. **Only a named, shared menu is uploaded**, keyed `place/<id>` under its
   own source, with `latitude`, `longitude`, `address` and `place_id` (#667's
   names). It is not uploaded when the tick is off, the consent is off, the
   menu's language is not served (D40), the place lies outside the map's box
   (latitude 29.4–33.4, longitude 34.2–35.9) or the build has no store; each
   is its own `PlaceKeptReason` with its own words. After that, D24's rule
   applies again: a fresh or newer Keton analysis is uploaded on open.
5. **A rename (#315) is the device's own label and uploads nothing.**

**Cost.** A menu nobody names never reaches the map, where every scan used
to be stored on open. Two sources of one restaurant (its website and a
scan) are two rows, since the key holds the source. A place added by hand
is one row only when the same street and the same name are picked again.
The restaurant search depends on Photon's coverage of Israeli eateries,
which nobody has measured, and the step has no pin to drop on a map.
*(D47: on the server, a place's menus under two sources are one restaurant
and one pin, `place_<id>`; the two rows stay two menus.)*

### D47 — One store interface, Firestore in the cloud, and the map read a tile at a time

*(Amends D24's `stored_menus`, D25's analysis cache, D31's MongoDB
prediction log and #652's `GET /v1/restaurants`. Issues #657, #653, #649;
branch `claude/firestore-store`. Implements the owner-approved Firestore
plan of 2026-12-13. Backend and deploy scripts only; the app's switch to
tiles is D48.)*

**Why.** Cloud Run's file system is in memory and empties on every scale to
zero (`docs/DEPLOY_CLOUD_RUN.md`), so the shared menus, the analysis cache
and the map would vanish many times a day; a MongoDB host was a second
service, secret and bill for one log. The owner chose Firestore: in
Google's free tier, in me-west1 beside the service, and stopped by the same
kill switch (closing the service stops its only reader). And a map that
asks for a box (`/v1/restaurants?bbox=`) costs a read per restaurant in
it; a map read a tile at a time costs a read per tile.

**What was decided.**

1. **One interface, two implementations** (`backend/app/store/`):
   `base.py` holds the protocols (menus and restaurants, tiles and
   clusters, the analysis cache, the prediction log) and the pure shapes
   both use (a restaurant's id, a pin, a cluster); `sql.py` puts today's
   SQLAlchemy code behind it unchanged; `firestore_store.py` implements it
   over the async client through a small `Documents` seam
   (`documents.py`: `InMemoryDocuments`, Firestore's rules in a dictionary,
   and `CountingDocuments`; `firestore_documents.py`, the only importer of
   `google.cloud.firestore`, lazily). `STORE_BACKEND=sql|firestore`,
   default `sql`, so local development and every existing test are as
   before. The routes and services talk only to the interface.
2. **A restaurant** is `place_<place id, URL-encoded>` for a menu keyed
   `place/<id>` (D46), so its menus under every source are one restaurant
   and one pin, and `ref_<source>_<encoded platform id>` otherwise
   (`restaurant_id`; a hash past Firestore's 1,500-byte id limit). Its pin
   comes from its located menu seen last.
3. **Firestore's data is written in the shape it is read**:
   `restaurants/{id}` (the pin's fields and a summary of each menu; later
   fields such as ratings are kept), `restaurants/{id}/menus/{source}`,
   `map_tiles/{geohash5}` (the pins), `map_clusters/{geohash4}` (count and
   mean place per child, recomputed from the tile, never incremented),
   `analysis_cache/{key}` and `predictions/{auto id}`. **One upload is one
   transaction** over the menu, the restaurant, the tiles its pin leaves
   and enters and their cluster cells.
4. **`GET /v1/map/tiles/{cell}` and `GET /v1/map/clusters/{cell4}`** answer
   the contract the app is built against (pins `{id, name, lat, lng,
   score, green, source}`; clusters `{cell, count, lat, lng}`), with an
   ETag, `Cache-Control: no-cache`, 304 on `If-None-Match`, 10 minutes in
   memory per cell, forgotten at once by an upload through the instance;
   400 `badResponse` for a cell that is not a geohash of the right length;
   the install id only for their own minute bucket. `/v1/restaurants?bbox=`
   keeps working on both stores. *(Amended 2026-12-22, #770: the readers of
   one cold cell share one read, and a read that an upload overlapped is
   answered but not kept.)*
5. **A pin's `source`** is the upload's optional `origin` (`paste` or `pdf`
   for a scan, `pdf` for a website) or the stored source; `seed` is written
   only through the store, by KetoClub's own script (D49), never accepted
   from an upload.
6. **The read budget is a test**: opening the map (3 by 3 tiles) at most 9
   document reads and none again within the cache, a cluster cell 1, a
   restaurant page at most 2.
7. **Keton's prediction log moves into the store**: one document per
   analysis (every dish in an array, split past 200 dishes), `expires_at`
   90 days on, written as a background task bounded by a timeout and never
   raising; `PREDICTION_LOG_ENABLED` replaces `MONGODB_URI`, and `pymongo`
   is gone. `tools/prediction_stats.py` reads the store.
8. **Deployment** (`deploy/cloud-run/`): `firestore_setup.sh` creates the
   database in me-west1, grants the service `roles/datastore.user` (its one
   project role), releases `firestore.rules` (deny every client) and applies
   `firestore.indexes.json` (big fields not indexed, the counts refresh's
   collection-group index, TTL on `expires_at` for `analysis_cache` and
   `predictions`); `deploy_service.sh` sets `STORE_BACKEND=firestore`.
   *Amended 2026-12-22 (#762): the service has a second project role,
   `roles/firebaseauth.viewer`, granted by `setup.sh`: D52's check for a
   revoked sign-in is a lookup of the user, and was refused without it.*
9. **One contract suite** runs on the SQL store, the in-memory stand-in and
   the real client against the Firestore emulator (when
   `FIRESTORE_EMULATOR_HOST` is set; a CI job of its own).

**Cost.** Two implementations of one interface to keep equal (the contract
suite is what holds them together). On Firestore, `/v1/restaurants?bbox=`
reads every restaurant in the box's latitude band (capped at 5,000), so a
wide box is dear until the map uses tiles (D48). *(Amended 2026-12-22,
#763: it now reads at most 32 cluster cells and the 64 occupied tiles
nearest the box's middle, whose pins carry what the filters and the order
need, and then one document for each restaurant it answers: at most 297
reads for the largest page. A box is clipped to Israel, one past about 140
by 80 km is answered for its middle with a warning in the log, and a place
is listed once, by the menu the map shows, on both stores.)*
A tile holds about 6,000 pins; past 800,000 bytes each write logs a warning and past 1 MiB the
upload is refused, and **splitting a full tile into geohash6 is not built**.
The cache is per instance (one instance, #666), so an upload through another
instance would show within 10 minutes. Nothing has run against a real
Firestore: the emulator enforces no rules, indexes, TTL or quotas.

### D49 — Seeding the map from restaurants' own websites

*(Issue #674, epic #648, owner decisions #649; branch
`claude/seed-from-websites`. Builds on D19, D24, D39, D46.)*

**Why.** The owner wants at least 30 Tel Aviv restaurants on the map at
launch (#649), with no Wolt or 10bis data (D39, #603, #675). Google Places
is ruled out because its terms forbid storing results. A user's scan or
paste adds one restaurant at a time, so KetoClub adds the first pins
itself, from each restaurant's own website, and the owner approves each
one.

**What was decided.**

1. **A person-run tool, not a server feature.** The logic is in
   `backend/app/seed/` (`candidates`, `sources`, `polite`, `reader`,
   `report`, `approve`) and the command line is
   `backend/tools/seed_from_websites.py`. It has four steps, `list`,
   `read`, `report` and `approve`, and each writes into one work folder
   (`seed_work/`, which git ignores). The server never imports it. The
   guide is `docs/SEED_FROM_WEBSITES.md`.
2. **Candidates come from OpenStreetMap and Overture.** For
   OpenStreetMap, one Overpass query returns restaurants, cafés and
   fast-food places with a `website` or `contact:website` tag in Tel
   Aviv-Yafo's boundary. For Overture, its official `overturemaps download
   --type=place -f geojson` (run with `uvx`, so the backend gains no
   dependency) returns places under `taxonomy.hierarchy[0] ==
   "food_and_drink"` (release 2026-11-18.0; the old `categories` /
   `eat_and_drink` schema is gone) with a Tel Aviv locality, not closed,
   and with confidence ≥ 0.5. Both downloads are cached. The two lists
   are merged by name and distance (< 75 m, or the same website under
   75 m). A merged place keeps OpenStreetMap's id, and every place id is
   D46's (`osm:<type>/<n>`, else `overture:<GERS id>`), so a seeded pin
   and a user's naming of the same place share one row.
3. **Only a restaurant's own website is read.** The golden
   `website.platformHosts` (plus Tabit's `tbit.be`) is refused as
   `platformWebsite`. `NOT_OWN_HOSTS` (social profiles, listing, ordering
   and map sites, short links) is refused as `notOwnWebsite`. Both are
   checked on the list and again on every request, so a redirect from a
   restaurant's site to a platform is refused before it is sent.
4. **The reader is the backend's own route, run in process.** The tool
   builds `create_app` with batch settings: no menu store, no map routes,
   no prediction log, Keton on for `website` with every dish in one pass,
   and roomy budgets. It wraps the website client in `PoliteClient` and
   posts each distinct website to `POST /v1/website-menu` over an ASGI
   transport. robots.txt, the AI opt-outs, public hosts only, size caps,
   the one menu link, the PDF reader (D33) and `classify` (Keton) are
   therefore exactly the app's. On top, the tool adds one request every
   3 s per site, robots.txt included (`--delay`), at most 3 documents
   per site per run, and the User-Agent `KetoClubBot/1.0 (+<contact
   page>; map seed from restaurant websites)`, with no e-mail address.
   Results are appended to `reads.jsonl`, so a run resumes.
5. **No model, no score.** Without a loaded Keton bundle every menu is
   "not classified: model unavailable" and carries no score or counts. A
   rules answer is never presented as Keton's. An English menu is "not
   classified: English menu (D40)".
6. **The owner approves every pin.** `report.csv` (spreadsheet-safe cells,
   with approvals kept across runs) and `report.html` (escaped, with
   links only for `http`/`https`) list each restaurant: its website,
   whether a menu was found and why not, the dish count, the classifier,
   the keto score and the food-only verdict counts. `approve` uploads
   each row marked `yes` through the operator route
   `POST /v1/admin/seed-menus` (guarded by `ADMIN_TOKEN`, sent as a bearer
   token read from `KETOCLUB_ADMIN_TOKEN`), in D46's body: `source:
   website`, `platform_id: place/<id>`, coordinates, address, `place_id`,
   and the analysis only when Keton made it, without options. The route
   stores it as `POST /v1/menus` does and marks the pin `seed`, "added by
   KetoClub" (D47's pin source); the public route refuses that mark, so
   only the operator can claim it. Uploads are spaced 1 s apart, a 429
   waits a minute, and a 401 or 503 stops the run. A row whose website or
   saved menu points at a platform is refused before any request.
7. **A hand-made list can join the open data** (#646). `list --sources
   <csv>` reads restaurants chosen by hand, each with a D46 place id
   (the one Photon gives the app's naming step), a position and the
   address of its menu (a PDF or menu page on its own website). They come
   first; an open-data place that is one of them is dropped. The file is
   never committed (owner, 2026-12-16): it lives on the operator's machine
   outside the repository, `list` refuses a path inside it, `.gitignore`
   guards `backend/tools/seed_sources/` and a test fails if a seed CSV or
   menu file is tracked under `backend/` or `tool/`. Every other rule above
   applies to its rows.

**Cost.** The operator route is one more door guarded by a shared token:
whoever holds `ADMIN_TOKEN` can put a pin marked "added by KetoClub" on the
map. It takes only website menus with no `origin` of their own.

---

### D50 — Accounts for contributors: Firebase sign-in, a nickname or anonymous, deletion in the app

*(Amends D24's and constraint 1's "never a per-user record", and D12's and
D25's "no client sends an `Authorization` header". Issues #658, #663 and
#649's decisions of 2026-12-13; branch `claude/accounts-sign-in`.)*

**Why.** The shared map needs contributions — tips, ratings, suggested
changes — and a contribution needs someone to answer for it, to be shown
under a name the person chose, and to be removable with the person. The
owner decided on 2026-12-13 (#649): an account is needed **only** to
contribute; browsing, scanning and My places need none. Sign-in is Google
and Apple (Apple's rules require it beside Google; email may come later).
A contribution shows a nickname the person picks, or no name — their
choice, never their real name. Auth is Firebase Authentication; the backend
verifies the Firebase ID token and stays the only reader and writer of the
server's data (the Firestore spec).

**What was decided.**

1. **The server keeps one record per signed-in contributor, and only
   this.** `user_accounts` (`backend/app/accounts/users.py`; on D47's
   Firestore store one `users/{uid}` document each, chosen by
   `user_repository_for`): the Firebase uid (primary key), a nickname or null, `anonymous` (true until the person
   picks a name) and `created_at`. **No email, no real name, no photo, no
   provider, no install id**: the uid is the only link to a person, and the
   server never asks Firebase for more. This is what D24's "never a per-user
   record" now means: no record of what a person *read*, opened, scanned or
   liked is kept on the server (My places stays on the device, D45; menus
   stay keyed by venue, D24), and the one record keyed by a person is the
   profile a contributor made by signing in. Contributions will reference
   the uid when they are built; they are not built here.
2. **Three routes, `GET`, `PUT` and `DELETE /v1/me`** (`routers/account.py`,
   `ACCOUNTS_ENABLED`, default true). `GET` answers the profile and makes it
   on the first call; `PUT` sets `{nickname, anonymous}` (showing a name
   needs a nickname: 422 `nicknameRequired`); `DELETE` deletes the row, then
   the Firebase Auth user through firebase-admin, 204. A deletion whose
   Firebase half fails answers 503 `identityUnavailable` with the row
   already gone, and can be repeated. No answer carries the uid, and
   every answer is `Cache-Control: no-store`. *(Amended 2026-12-16, the
   owner's decision: a deleted account's contributions are kept, unnamed;
   see D58 rule 5.)*
3. **`require_user` is the one way a route needs an account**
   (`backend/app/accounts/dependencies.py`): a valid install id (400), the
   account bucket (`ACCOUNT_RATE_LIMIT_PER_MINUTE`, 20, spent before the
   token is checked; 429), a configured project (`FIREBASE_PROJECT_ID`;
   503 `notConfigured`), then `Authorization: Bearer <Firebase ID token>`
   verified by firebase-admin (signature, audience, issuer, expiry; 401
   `unauthorized`; 503 `identityUnavailable` when Google's certificates
   cannot be fetched). firebase-admin is imported on the first verification,
   under its own app name, never at start-up.
4. **The Authorization rule, narrowed, not dropped.** Every route that
   existed before D50 keeps `reject_authorization` (400 for any
   `Authorization` header); `/v1/me` takes `require_user` instead, and the
   operator's `/v1/admin/*` keeps its `ADMIN_TOKEN`. A backend test walks
   every router and fails on a route that neither refuses nor requires the
   header (`/v1/health` and `/v1/website/fetch` ignore it, as before). On
   the device, `BackendAccountClient` is the only file under `lib/` that
   writes the header's name (an architecture-test boundary), it sends it
   to `/v1/me` alone and only with a token from a signed-in session, and
   every other client still sends none. CORS lists `Authorization`, `PUT`
   and `DELETE` for the app's own origins.
5. **Nickname rules** (`backend/app/accounts/nickname.py`, mirrored by
   `utils/nickname_rules.dart`, whose reserved list a test pins to the
   Python one): NFC, trimmed, 3 to 24 characters; letters of any script,
   combining marks, digits, space, `_`, `-`, `.`; at least one letter;
   starting with a letter or a digit; no double space; not a name KetoClub
   keeps ("KetoClub", "admin", "anonymous", their Hebrew forms…). Not yet:
   abuse words (a TODO, waiting for a word list the owner reviews) and
   uniqueness (#663 asks for it; it waits for an index in D47's store).
6. **The app.** `AuthService` (`services/account/`, sealed results, never
   throws; failures `cancelled`, `network`, `notConfigured`, `rejected`,
   `unsupported`, `signedOut`, `failed`, each with its own words) over
   Firebase in `FirebaseAuthService`, the only file importing
   `firebase_core`, `firebase_auth`, `google_sign_in` and
   `sign_in_with_apple`. Google is offered everywhere (Firebase's popup on
   the web, `google_sign_in`'s native sheet on phones); Apple on iOS, macOS
   and the web (`sign_in_with_apple` with a hashed nonce natively, Firebase's
   popup on the web), asking for no scope — no name, no email.
   **Nothing starts Firebase until it is needed**: the first sign-in tap,
   or a restore on a device whose `AccountHintStore` (one boolean in
   preferences) says it signed in before. **No Firebase file is committed**:
   the project comes from `KETOCLUB_FIREBASE_*` defines read in `di.dart`
   (`FirebaseConfig`); with none, the service is `UnavailableAuthService`
   and the app says "Signing in is not available yet."
   (`docs/ACCOUNTS_SETUP.md` is the owner's one-time setup.)
7. **Screens.** `requireAccount(context)` (`widgets/sign_in_sheet.dart`)
   is the door every contribution will go through: true at once when
   signed in, else the sign-in sheet (why an account is asked for, what is
   shown of the person, one button per provider). Settings gains an
   "Account" group (`AccountPanel`): Sign in, or how contributions are shown
   (a nickname, or "Stay anonymous"), Save, Sign out, and Delete account
   behind a confirmation. `AccountController` is app-lifetime, like the
   map's controller.

**Cost.** The server now holds data about people, so the privacy policy and
consent copy (#659) must say so before release; deletion removes the row
and the Firebase user; contributions are kept anonymous (the owner's
decision of 2026-12-16, D58 rule 5). The SQL `UserRepository` serves local
development and tests; a Firestore implementation (`users/{uid}`) follows
once D47's store layer lands. No real Firebase project exists yet, so no
real sign-in, token verification or user deletion has run: every path is
proven against fakes and a patched SDK only.
### D48 — The map reads tiles

*(Amends D44 points 4, 6 and 9. Issues #653 and #649, the owner's
Firestore spec of 2026-12-13; branch `claude/map-tiles-client`. The app
side only: the server side of the two routes is D47, built on another
branch at the same time against the same contract, so this was built
against that contract alone, with fakes and mocked HTTP.)*

**Why.** In the cloud the restaurants live in Firestore, where every
document read is counted against a free daily quota (50,000) and paid past
it. One request per visible box read one document per restaurant in it;
the spec stores each ~5 km cell's pins as one document (`map_tiles/
{geohash5}`) so a screen costs a dozen reads at most, and its read-budget
test fails above 9 reads for opening the map.

**What was decided.**

1. **The cells are geohashes, computed on the device**
   (`utils/geohash.dart`, pure: encode, a cell's bounds, its eight
   neighbours, and the cells covering a box, nearest the box's centre
   first, never enumerating more than it keeps). A 5-character cell is
   about 4.9 by 4.1 km in Israel, a 4-character one about 39 by 20 km.
2. **The routes** (the contract, `wave2` common rules): `GET
   /v1/map/tiles/{cell5}` answers `{cell, pins: [{id, name, lat, lng,
   score, green, source}]}` and `GET /v1/map/clusters/{cell4}` answers
   `{cell, clusters: [{cell, count, lat, lng}]}`, one cluster per
   non-empty 5-character child; both with an `ETag`, `Cache-Control:
   no-cache` and a 304 for a matching `If-None-Match`. The app sends the
   install id header and never an `Authorization` header;
   `BackendMapTileClient` is the only file naming either route
   (`import_rules_test`). A 404 is `routeMissing`, every other failure
   reason the restaurants route's own.
3. **At most 12 cells a screen** (`MapCellPlan`, `utils/map_cells.dart`).
   Above zoom 11 the map reads pins from the 5-character cells in view,
   when there are at most 12 of them; at zoom 11 and below, or when a
   wide window at street level touches more than 12, it reads count
   bubbles from the 4-character cells. When even those are more than 12
   (the whole country) it reads the 12 nearest the view's middle and says
   "only those near the middle are counted. Zoom in".
4. **Bubbles, not pins, when zoomed out** (`MapClusterBubble`): a circle
   sized by the count's logarithm (44 to 72 px), the count printed on it
   ("999+" past 999), labelled "14 restaurants here. Zoom in to see them."
   in English and Hebrew. Tapping one moves the map to its middle at zoom
   14 (or two steps in, whichever is closer), where its pins show. The
   List, while bubbles show, says how many restaurants are in view and to
   zoom in; filters and the name search apply to pins only.
5. **Filters still run on the phone**, over the union of the cells' pins
   (deduplicated by id, best score first). A pin becomes a `Restaurant`
   addressed `<source>/<id>`: `scan`, `paste` and `pdf` under
   `MenuSource.scan`, `website` and `seed` (KetoClub's own script, D49)
   under `MenuSource.website`, so the source filter keeps its two values.
   A pin carries a score and a green count only: `Restaurant.counts`,
   `dishCount` and `lastSeenAt` are null for it (`pinGreenCount` holds the
   green count, `greenCount` reads either), and the card shows the score
   without the three count tiles until the restaurant's page reads them.
6. **The device keeps each cell** (`HiveMapTileCache`, the `map_tiles`
   box, opened on first use): its body, its `ETag` and when the server last
   answered for it. `CachedMapTileService` asks a cell with the `ETag` it
   holds, reuses the kept pins on a 304, replaces them on a 200, and reuses
   a cell confirmed in the last **2 minutes** with no request at all (the
   server keeps each cell 10 minutes itself). When a cell cannot be asked
   (a timeout, the server unreachable or at its rate limit) its kept pins
   are shown. **Bounds:** an entry not confirmed for **7 days** is dropped
   on read, and past **400** entries the cells confirmed longest ago are
   removed down to 360 (a tile of 50 pins is about 7 KB). A body that does
   not read, or names another cell, is a bad response and is not kept.
7. **The restaurants route stays.** It reads a restaurant's own page and
   menu (`GET /v1/restaurants/{source}/{key}`, the stored menu's key read back
   from the pin's id by `refOfPin`: D47 names a restaurant `place_<key>` for
   a `place/<key>` menu and `ref_<source>_<key>` for any other), and,
   **only when a tiles route answers 404** (a backend older than D47, or
   with the routes switched off), the visible box as before, for the rest
   of the session. With no backend URL nothing changes: the tiles client
   answers `notConfigured` with no I/O, and the map behaves as D44 built
   it.
8. **The map opens on Tel Aviv at zoom 11** when it reads tiles and no
   place is chosen (`mapTilesDefaultCentre`, the launch city of #649): the
   whole country touches far more than 12 cells, and the 12 nearest its
   middle miss Tel Aviv. A build that does not read tiles still opens on
   the whole country.
9. **A stored menu opened from a pin is kept under the pin's address**
   (`keepStoredMenu(…, as:)`), whatever reference the backend's detail
   names, so the menu route finds it in the cache.

**Cost.** Two requests where one was: the map's pins, then the page's
detail for the counts. A restaurant's page and menu depend on the backend
answering `GET /v1/restaurants/{scan|website}/place_<id>` for a pin's id,
which the contract does not name: that seam is a guess for D47 to confirm.
A city at zoom 11 shows bubbles, not scores, so the score is one tap
further away than D44's pins. Nothing has run against a running backend:
the client is proven against mocked HTTP, the cache against a temporary
Hive box, the controller, the screen and the flow (`map_tiles_flow_test`)
against fakes.

*(Amended 2026-12-22, #784, #782, #783.)* Bubbles that would cover each
other at the zoom shown are drawn as one with their total
(`mergeOverlapping`, `utils/map_clusters.dart`), and tapping it opens the
map to all of its cells. While bubbles show, the List's notice also carries
"Go to the restaurants" (`RestaurantMapController.showRestaurants`), which
moves the map to where most of them are, close enough for pins, and reads
those at once; the controller remembers where the map looks
(`viewpoint`), so it opens there again after the List or another tab. The
filter sheet names no number while bubbles show, since it cannot count
what no pin was read for.

### D51 — Support KetoClub: a personal tip jar, never offered unasked

*(Issue #676, the owner's decisions of 2026-12-13 in #649; branch
`claude/support-tip-jar`. Next to Premium (#664), never with it. Amended
on 2026-12-16, below: the one-time card is gone, and the title said
"offered once" until then.)*

**Why.** The owner wants diners who love KetoClub to be able to thank her
with a "buy me a coffee", without ever being pushed, and without a tip
buying anything.

**What was decided.**

1. **A "Support KetoClub" row, first in Settings → About**, opens
   `/support` (`SupportScreen`, `SupportController`, under the Settings
   tab): the owner's story (`supportStory`, a bracketed placeholder in both
   ARB files until she writes it), a line saying a tip unlocks nothing, and
   three tips, ₪5, ₪10 and ₪20. A tip that goes through replaces the
   buttons with thanks. There is no profile screen yet; when accounts add
   one (D50), the same row goes there too.
2. **On iOS and Android a tip is a consumable in-app purchase**: Apple
   rejects an external tip link (guideline 3.1.1) and Google Play exempts
   only tax-exempt donations. The products are `ketoclub.tip.small`,
   `ketoclub.tip.medium` and `ketoclub.tip.large`, written once, in
   `TipSize` (`services/support/tip_store.dart`); the owner creates them
   (`docs/TIPS_SETUP.md`). `StoreTipStore` is the only file importing
   `in_app_purchase` (pinned by the architecture test), behind the
   `TipStore` interface; it connects to the plugin on first use, waits on
   the purchase stream for its own product's update, answers a sealed
   `TipResult` (purchased, cancelled, pending, unavailable, or failed with
   `productMissing`, `notStarted` or `storeError`, each with its own copy)
   and finishes every tip update with `completePurchase`. The app starts
   listening after its first frame, so a tip an earlier session left
   unfinished is finished when the store hands it back. A button shows the
   store's own price once the store answers, and the owner's amount until
   then.
3. **The web build links out instead**, to the owner's Buy Me a Coffee
   page, read from `--dart-define=KETOCLUB_TIP_URL=https://…` in `di.dart`
   only (`tipPageUrl`: https with a host, or nothing). **While it is empty
   the web build takes no tips**: no row, no page. A phone never uses it,
   whatever it holds. A desktop build takes no tips either.
4. ~~**The app offers it on its own exactly once**: the first time a person
   marks a dish "worked for me" (D45's feedback sheet), a small card
   (`SupportOfferCard`, an `AppNotice.decision`) appears under the menu,
   with "Support KetoClub" and "Not now". `SupportOfferStore` (one
   `shared_preferences` flag) records the offer as made when the card
   appears, and a tip or a visit to the web page records it too, so after
   a dismissal, a tip or simply leaving the menu, the card never comes back.
   One `SupportOfferController` per menu route.~~ Removed on 2026-12-16,
   below.
5. **Tips and Premium never share a prompt**, and a tip unlocks nothing:
   no code reads whether a person has tipped. `AppDependencies.tipJar` is
   null in a build that takes no tips, which hides everything above.

**Cost.** No real purchase has been made: the products do not exist yet,
and the wrapper is proven against a stand-in for the plugin only. A tip
held for approval (Ask to Buy) is thanked as pending and never
re-announced when it clears. Since the amendment below, the app never
offers Support on its own, so a person hears of it only by opening About.

**Amended on 2026-12-16** (the owner's decision, #676, #649): **keep only
the row in About.** The one-time card that appeared the first time a person
marked a dish "worked for me" is gone, with everything that served it:
`SupportOfferCard`, `SupportOfferController`, `SupportOfferStore` and its
`ketoclub_support_offered` flag, the `supportOffer*` strings in both ARB
files, and their tests. Marking a dish now only records it (D45); a test
pins that it brings nothing about Support. `TipJar` holds the channel
alone, and neither a tip nor a visit to the web page records anything. An
install that showed the card keeps the old flag in `shared_preferences`;
nothing reads it, so it is left alone rather than cleared by new code. The
Support page, its three tips, the web link and the About row are
unchanged. Whether the profile row that item 1 plans for accounts still
stands is left open: no profile screen exists, so nothing was built or
removed for it.

### D52 — Ten security controls before the cloud goes live

*(Amends D47's deployment, D50's `require_user` and §18.5's CI. Approved by
the owner on 2026-12-13; built in four pull requests into
`claude/keton-epic`: hardening (`claude/security-hardening`), app-check
(`claude/security-app-check`), cloud (`claude/security-cloud`) and report
(`claude/security-report`). The working list is `docs/SECURITY.md`.)*

**Why.** The backend is about to go on the public internet (#666) with a
shared map people can write to (D46, D47) and accounts (D50). An audit of
2026-12-13 found the basics in place (no keys in code, `ADMIN_TOKEN` in
Secret Manager, Firebase tokens verified on the server, CORS, the Host
check, a website reader that fetches public hosts only, Firestore rules
that deny every client, every change through a pull request) and named
the gaps. The owner ranked what must not happen: **a bill she cannot pay,
then the map being changed by someone else, then a contributor's privacy,
then availability.** Each control below answers one of these for no
monthly cost.

**What was decided.**

1. **Security headers** on every backend reply (`nosniff`, HSTS for a
   year, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, a CSP of
   `default-src 'none'; frame-ancestors 'none'`), one middleware in
   `main.py`, a test over every route.
2. **A per-IP rate limit**, about 120 requests a minute (a setting), beside
   the install-id bucket, the same for everyone (no Premium tier).
   *(D59: two buckets, light reads 600 a minute and the rest 120.)* The IP
   is the `X-Forwarded-For` entry Cloud Run's front end appends, not one a
   client wrote (which entry is a setting, unverified on real Cloud Run),
   held in memory for the window only. Over it: `429 rateLimited`.
3. **App Check.** The phone sends a short-lived token in
   `X-Firebase-AppCheck`; the server verifies it with firebase-admin.
   `APP_CHECK_MODE`: `off` (default), `monitor` (count, refuse nothing) or
   `enforce-writes` (`POST /v1/menus` and future contributions without a
   valid token: 401). Reads and scans stay open.
4. **The admin token.** No start with an `ADMIN_TOKEN` under 32
   characters; five wrong tries from one IP in 15 minutes block it from
   `/v1/admin/*` for 15 minutes (429), each block one warning log line with
   no IP and no token.
5. **Two-factor sign-in** on the owner's accounts, by passkey or
   authenticator, not SMS (her task).
6. **Revoked sign-ins.** `require_user` asks Firebase (`check_revoked`) on
   every account write and on deletion; reads keep the local check.
   Revoked: 401, and the app signs the person out.
7. **Firestore protection.** `firestore_setup.sh` turns on delete
   protection and a weekly backup kept four weeks;
   `docs/DEPLOY_CLOUD_RUN.md` has a restore drill.
8. **Email alerts** to the owner: an admin block (4's log line), more than
   100 `429` in 5 minutes, more than 20 `5xx` in 5 minutes, the budget at
   50% and 90%, made by a script in `deploy/cloud-run/`, log-match
   conditions where possible.
9. **Scanning in CI.** A "Security scanning" job runs gitleaks over every
   commit of every branch, pip-audit over `backend/uv.lock` and
   osv-scanner over `pubspec.lock`, each pinned to one release. A finding
   fails the job; a false positive goes in an allow list with its reason
   (`.gitleaks.toml`, the job's pip-audit list, `osv-scanner.toml`). Its
   first run fixed `certifi` (PYSEC-2026-4320) and allow-listed four
   made-up test values.
10. **A security record and a release step.** `docs/SECURITY.md` (the
    audit, these controls, what is still open, the owner's tasks, how to
    report a vulnerability through GitHub's private reporting);
    `docs/RELEASE.md` reviews it before every store release.

The privacy rule holds throughout: no IP, install id, token, uid or email
in any log line or stored record, and a test pins it for every control
that sees an IP or a token.

**Cost.** Nothing a month today: alerting is free until at least
2027-09-01, then $0.35 a month per metric reference (hence log-match
conditions); the backups are billed as Firestore storage, small at this
size. App Check adds a token fetch to a phone's write. A person behind a
shared address (a large office, a carrier's NAT) shares one per-IP bucket.

**Not verified, and still open.** Nothing has run on real Google Cloud:
the `X-Forwarded-For` entry, real App Check tokens, the backup and its
restore, and the alerts are proven by tests and stand-ins only, and
osv-scanner's first real query is CI's (the sandbox could not reach the
OSV database; pub.dev's advisories were checked instead). Left open on
purpose: a flood can still slow the one instance (Cloud Armor is not
free); App Check can be beaten on a rooted phone; the admin token is a
shared secret on the public internet (IAM later); the web build's CSP
waits for its hosting. *(D60: App Check launches in `monitor` and is
enforced about two weeks later; the web build is hosted on static
hosting with a CSP, #707; Firebase Hosting since D65.)*

### D53 — KetoClub Premium: the groundwork, off until the owner turns it on

*(Issue #664, the owner's decisions of 2026-12-13 in #649 and of
2026-12-17 below; branch `feature/premium-groundwork`, PR #713 into
`claude/keton-epic`. Beside Support KetoClub (D51), never with it.)*

**Settled by the owner.** Premium is about ₪49 a year or ₪9.90 a month,
and sells convenience: history synced across devices, offline use and
advanced filters. Scans stay unlimited for everyone (analysis must cost
nothing, #537); the community stays free forever, as a public promise;
a tip unlocks nothing and never shares a prompt with Premium. No store
product or payment account exists yet: the owner creates them.

**What was built.** Everything that needs no store account, behind a
flag that leaves today's app unchanged:

1. **The seam.** `Entitlement` (`services/premium/entitlement.dart`):
   whether the build sells Premium, whether it is active, its changes,
   refresh, the store's price per plan, purchase and restore, each
   answering a sealed `EntitlementResult` and never throwing.
   `PremiumPlan` writes the two product ids once, as a default the owner
   may change before creating them (`ketoclub.premium.yearly`,
   `ketoclub.premium.monthly`), with the owner's prices in agorot.
   `NullEntitlement` sells nothing; `PreviewEntitlement` sells Premium
   and charges nothing: Subscribe turns it on in memory until the app
   restarts, with no store, plugin or network. No file calls a billing
   API; `in_app_purchase` stays in the tip wrapper alone.
2. **The flag.** `--dart-define=KETOCLUB_PREMIUM=preview`, read in
   `di.dart` only (`entitlementFor`, pinned by the architecture test),
   gives the preview; anything else, the default included, gives
   `NullEntitlement`. A store build must never ship with the preview.
   A store-backed `Entitlement` replaces it once the products exist.
3. **The gates, in one place.** `utils/premium_gates.dart`, pure:
   `PremiumFeature` (exactly the three named, pinned by a test),
   `PremiumAccess` (limited only when Premium is sold and not active)
   and `PremiumGates`. Only taking up a feature is gated; turning a
   filter off, letting a kept menu go, and everything already on the
   screen never is. `PremiumController` (app-lifetime) reads the store
   once per session, on the first gate that needs it, never at start-up.
   `passPremiumGate` (`widgets/premium_gate.dart`) goes ahead at once in
   a build that sells nothing, and otherwise opens the paywall and goes
   ahead only once Premium is active.
   - *Advanced filters*: the map sheet's "has dishes to order as-is" and
     "Added from" (`premiumMapFilters`), each marked "Premium" on the
     free plan. The score and the distance stay free.
   - *Offline use*: Recent's Keep, which keeps a menu past the 24-hour
     cache window to open offline.
   - *Synced history*: `PremiumGates.locksSync`, with no caller until
     sync exists (#658); the paywall lists it as "Coming soon".
4. **The paywall** (`screens/paywall_screen.dart`, route `/premium`,
   only in a build that sells Premium): why it opened, what Premium
   adds, what is always free, the two plans at the store's price (the
   owner's until the store answers), Subscribe, "Continue with the free
   plan", Restore purchases, the renewal terms and the Terms of use and
   Privacy links. It never mentions tips. A "Premium" group in Settings,
   its own and not About's, opens it. Its copy, in English and Hebrew,
   is a draft (`DRAFT` in each ARB description) until the owner signs
   it off.

**Not built, and not decided** *(as written on 2026-12-13; the trial,
the gates and the launch are decided below, on 2026-12-17)*. The store
products and a store-backed entitlement (the owner's accounts first),
receipt checks, a free trial (the business plan argues for a long one;
no length is chosen), sync
itself (#658), a privacy policy page (#659; the Privacy link opens the
terms page meanwhile), whether the web build sells Premium at all, and
whether gating Keep and two of today's free filters is acceptable: with
the flag on, a free user loses what they have today. No real purchase
has been made, and the gates have run only against fakes and the
preview.

**The owner's decisions of 2026-12-17** (from the Premium research of
2026-12-16, which answered the open questions above):

1. **Launch: only together with cross-device sync (#658).** The flag
   stays off by default, and no release sells Premium before sync works
   on iOS, Android and the web: sync is the package's anchor, and selling
   it as "Coming soon" invites a store rejection (Apple 3.1.2) and a
   consumer complaint. `docs/RELEASE.md` ("KetoClub Premium, before it is
   switched on") holds the checklist.
2. **Free trial: 7 days, run by the store, with a reminder before the
   charge.** The owner chose 7 over the research's 14. `PremiumPlan`
   carries `trialDays` (yearly 7, monthly 0: the trial is on the yearly
   plan only, as the research recommended; the monthly plan is cheap and
   can be cancelled at once, so it serves as its own trial). The trial is
   an introductory offer set in each store, not app code; the paywall
   states it on the yearly plan ("7 days free, then ₪49.90 a year") and
   under the plans. `PremiumReminders` (`services/premium/
   premium_reminders.dart`, pure) makes the reminder due from two days
   before the trial ends, once per trial.
3. **Price: ₪49 a year at the nearest real Apple price point, ₪9.90 a
   month; a founders' price.** Israeli App Store prices end in .90, and a
   ₪49.00 point could not be confirmed without App Store Connect, so
   `PremiumPlan.yearly` defaults to ₪49.90 (4990 agorot) in both stores;
   if App Store Connect offers ₪49.00, the release checklist switches
   both stores and the code to it. **Whoever subscribes in the first three
   months keeps the price for as long as the subscription lasts**: a later
   price change is made with Apple's "preserve prices for existing
   subscribers" and Google Play's default of leaving existing subscribers
   on their price. No app code does it.
4. **The paywall opens unasked only at four milestones, each once
   ever** (`utils/paywall_milestones.dart`, pure): signing in on a second
   device, the third separate day with a menu opened, the fifth liked
   restaurant, and a menu that fails to load offline. **At most three a
   year (any 365 days), at least 14 days apart, never on the menu screen
   or the Waiter Card, and never on a day the tip line was shown.** How it
   is built: `PremiumMenuMilestones`, around the menu route, records an
   opened menu's day, an offline failure and the fifth like (counted from
   My places on the device); `PremiumPromptHost`, around the map and Recent
   only, asks `PremiumController.takePrompt` once its screen opens, so a
   milestone reached on a menu waits for the next map or Recent.
   `PremiumQuietDay`, around the Support page, records the day it showed:
   since D51's amendment the tip line is the About row's page, so "a day
   the tip line was shown" is read as a day that page opened (it records
   only that, never a tip). The history (`PaywallHistory`: reached, shown,
   when, the menu days, the tip day, the reminders given) lives in
   `shared_preferences` (`PrefsPaywallHistoryStore`,
   `ketoclub_paywall_history`), on the device only; a damaged record
   counts every milestone as shown, so damage can only make the paywall
   quieter. Nothing records or prompts in a build that sells nothing, and
   a person with Premium is never shown one. **Signing in on a second
   device has no caller yet**: nothing on the device can tell a second
   device until sync exists, so sync (#658) calls
   `PremiumController.noteMilestone(PaywallMilestone.secondDeviceSignIn)`.
   A gate's paywall (a tap on a Premium feature) answers the person's own
   tap and is not limited by any of this.
5. **Cancellation: a continuing deal with no fixed term, cancel any time;
   a full refund in the first 14 days and a prorated one after; a reminder
   30–60 days before a yearly renewal.** The paywall's renewal terms say
   so (draft copy). `PremiumReminders` makes the renewal reminder due from
   60 days before the renewal, once per renewal; a person who first opens
   the app later is still reminded, up to the renewal itself. Both
   reminders are a dialog on the map or Recent with the date, the price
   and "Manage subscription", and are not paywalls: they count towards no
   limit. Settings → Premium says when the trial ends or the subscription
   renews, and with Premium on has a "Manage subscription" row opening the
   store's own subscriptions page (`manageSubscriptionUri`), which both
   stores require. `Entitlement.subscription` (`PremiumSubscription`: plan,
   next charge, in trial) is what they read: null from `NullEntitlement`,
   set by the preview's purchase, and the store-backed entitlement must
   fill it. Refunds on the App Store are Apple's to grant, so the refund
   promise is one of the questions for **a one-time consult with a
   consumer-protection lawyer before launch**, which the owner approved
   (a `docs/RELEASE.md` item).
6. **What stays free: the gates as built.** The owner has no users yet,
   so nothing free today is taken from anyone: Recent's Keep and the
   map's "order as-is" and "Added from" filters stay Premium features as
   built above. The research's recommendation (keep those free and sell
   only new features) is not adopted.

**Not built.** The store products, a store-backed entitlement and its
receipt checks; the reminder in e-mail or a notification (the app shows
it only when it is opened; Google Play also e-mails before a trial ends);
the second-device trigger (with sync); the terms-of-use text for
cancellation and refunds (after the lawyer); a privacy policy page (#659).

### D54 — "I ordered this and it worked", shared as an anonymous count

*(Issue #656, part of epic #648, on D47's store and D52's write controls;
branch `feature/confirmations-and-profile`. The number may move if another
decision lands first.)*

**Why.** A verdict is a prediction; a diner who ate the dish knows. The
owner's decisions of 2026-12-13 (#649, `docs/BUSINESS_PLAN.md` step 4)
make this anonymous feedback: an account is needed only for tips, ratings
and suggesting a change, so confirming a dish needs none.

**What was decided.**

1. **Only a menu on the map has counts**: one opened from a pin (its
   reference is the store's `place/<id>` key) or one the person named after
   a place and shared (D46, #651), counted under that place's key
   (`confirmationTarget`, `state/dish_confirmation_controller.dart`). A
   menu kept to the person, a Wolt or 10bis menu, or a build with no
   backend names nothing to the server: not even its counts are asked for.
2. **Sharing is a switch on "How was the dish?"** (D45's sheet),
   "Share with other diners", enabled only for "It worked". *(Amended
   2026-12-16, the owner's decision: it starts **on**, and the device
   remembers the last choice saved with it, `AppSettings.shareConfirmations`,
   read and written through `DishConfirmationController`; it was "off
   every time the sheet opens".)* The switch's hint says both. Only that the dish worked is sent: `{source,
   platform_id, category, dish}`, never the waiter line or the note. The
   sheet's privacy line says so while the switch is on. The dish card shows
   "N diners say it worked" and the menu's header "N diners shared what
   worked here", once there is one.
3. **The backend** (`app/confirmations`, `routers/confirmations.py`):
   `POST /v1/confirmations` (201 counted, 200 a repeat; 404
   `restaurantNotFound` or `dishNotFound` against the stored menu's
   normalised category and name; 409 `confirmationsFull` past 200 dishes a
   restaurant) and `GET /v1/confirmations/{source}/{key}`. Counts are kept
   per restaurant (`restaurant_id`), so a place's menus under two sources
   share them. SQL: `dish_confirmations`, `restaurant_confirmations`,
   `confirmation_marks`. Firestore: `dish_stats` and `confirmed_diners` on
   `restaurants/{id}`, as the approved Firestore spec has it ("numbers are
   maintained, not counted"), and `confirmation_marks/{digest}`, written in
   the same transaction.
4. **One install counts once, and nothing names it.** The install id is
   spent on the write's own limiter (10 a minute, 60 a day; reads 60 a
   minute) and turned into two one-way marks, a SHA-256 of a fixed label,
   the install id, the restaurant and the dish (or "restaurant"). A mark is
   stored with nothing beside it (an empty document, a digest-only row): no
   time, no dish, no count. Then the id is dropped; no log line carries it,
   the restaurant or the dish (D24, D52). The write refuses `Authorization`,
   reads its body under the query cap (#689) and needs App Check under
   `enforce-writes`. `CONFIRMATIONS_ENABLED=false` unmounts both routes.
5. **A dish is matched by its normalised category and name**
   (`utils/dish_identity.dart`, which My places' `dishMemoryKey` now
   delegates to; the backend's normaliser is the golden-pinned port), so a
   count follows the dish across refreshes and ids.

*(Amended 2026-12-22, #774: the counts outlive a take-down on Firestore, as
they always did in SQL. The restaurant document then holds the counts and
nothing else, because the marks stay and a diner counted once is never
counted again.)*

**Cost.** The marks carry no secret: anyone holding both the database and
an install id could test whether that install confirmed a given dish. A
confirmation cannot be taken back, and a repeat from a reinstalled app
counts again. A confirmation has no author, so deleting an account
leaves it as it was (the owner's decision of 2026-12-16, D58 rule 5: a
contributor's work is kept, unnamed). On by default means a diner who
never looks at the switch shares that a dish worked; the hint says so on
every sheet. The contributions queue of the Firestore spec (`uid`,
moderation) is not used: an anonymous count has no author to moderate.

**Not verified.** Nothing has run against a deployed backend or Firestore
(the emulator variants of the contract suite skip without one); the flow
(`dish_confirmation_flow_test.dart`) has passed under `flutter-tester` only.
### D55 — The shared store keeps the server's own analysis, never the uploader's

*(Amends D24 rule 1, rule 3's 20 s timeout and its "the content is
unverified" caveat, and D46 rule 4's upload. Issue #704, found in the
security review of 2026-12-16 (`docs/SECURITY.md`). The owner's decision of
2026-12-16: "the server keeps its own analysis and ignores the
uploader's", option (a) of #704. Branch
`fix/store-own-analysis-and-write-cap`.)*

**Why.** `POST /v1/menus` stored the analysis the upload carried, and the
map's score, counts and pins are computed from it. The server checked its
shape (#688), never its verdicts: a pasta-and-pizza menu sent as all green
by "Keton" scored 10.0 on `/v1/restaurants`, while the server's own engine
called both dishes `nonKeto`. With a `place/<id>` key a new upload also
replaces what an existing restaurant's pin shows. That is the owner's
second threat (D52, "the map being changed by someone else"), and App
Check only makes it harder.

**What was decided.**

1. **The upload's analysis is never stored.** It is still read and checked
   as before (#688: a malformed one, or one placing a dish the menu does not
   list, is 422), then dropped. The app keeps sending it, unchanged, so no
   app has to update; nothing reads it.
2. **What the store keeps is the server's own analysis of the menu**
   (`app/services/store_analysis.py`, `own_analysis`), made by the engine
   the D25 routes answer with and never by a language model (D34): the
   analysis cache's Keton analysis of that menu's digest when it holds one
   (the app's analysis came from this server, so an honest upload costs no
   inference and stores exactly what the app was shown), else one Keton
   inference under the uploader's Keton bucket, slot and deadline, which the
   cache then keeps. **When only the rule engine could answer** (Keton off,
   which is the default, or not loaded, a source Keton does not read, the
   bucket empty, no slot before the deadline, a failure), **the menu is
   stored with no analysis**: a rules result never counts (D24), so the
   row is a sighting and its pin shows no score.
3. **One classification per menu.** The cache keeps a fresh analysis for
   `ANALYSIS_CACHE_TTL_SECONDS` (7 days), so a menu uploaded again, by
   anyone, reads it back. A new menu costs at most one inference, bounded by
   the uploader's Keton bucket, the one inference slot and the server-wide
   write cap (D56), which refuses an upload before anything is classified.
4. **It is made under the defaults** (`store_options`: the default net-carb
   limit, no dietary toggle), not the uploader's settings, and stored
   without `options`: Keton's verdicts ignore the settings (#526), and the
   few dishes the rule engine decided inside a Keton analysis are decided
   again under the defaults, so the stored analysis depends on the menu
   alone.
5. **The operator's seed keeps its own analysis.**
   `POST /v1/admin/seed-menus` is `ADMIN_TOKEN`'s (D49): its Keton analysis,
   made by the seed's read step, is stored as sent.
6. **The app waits as long as for a classify call.**
   `BackendMenuStoreClient` times out after `analysisRequestTimeout`
   (120 s), not 20 s: an upload the cache cannot answer waits for an
   inference.

**What it accepts.** A menu uploaded to a server with Keton off gets no
score on the map, whatever the app showed, until Keton is on. And since an
upload with no analysis is weaker than a row that has one (#688), such an
upload, or one whose inference the bucket or the deadline stopped, only
counts as a sighting of a row that already has an analysis (a seeded one,
say): it does not replace that row's menu. The menu
text, the restaurant's name and place are still the uploader's word: only
the verdicts are the server's. An upload the cache cannot answer can take as
long as a classify call. The seed is trusted as long as `ADMIN_TOKEN` is
secret. The metrics' `menus` counters count answers someone was shown, so
an upload's own analysis is counted only under `keton`.

**Cost.** Nothing a month: a cache read per upload (one Firestore read), and
for a menu the cache does not hold, one Keton inference and one cache
write.

### D56 — A server-wide cap on menu-store writes

*(Amends D24 rule 2's limits and D47. Issue #705, found in the security
review of 2026-12-16. The owner's decision of 2026-12-16: a server-wide cap
sized to Firestore's free tier, 500 uploads an hour and 5,000 a day across
all clients, with a log line at 80% so an alert can be set later. Branch
`fix/store-own-analysis-and-write-cap`.)*

**Why.** `POST /v1/menus` was limited per install id (5 a minute, 40 a day),
and an install id is whatever the client says (#173): sixty uploads, each
with a new id, all got 201 within a minute. Only the per-address limit (120
a minute, every route) stood in the way, so one address could store up to
172,800 menus a day, each 4 to 6 Firestore writes that Cloud Run's instance
cap does not bound, and kept until someone deletes them. That is the owner's
first threat (D52, "a bill she cannot pay").

**What was decided.**

1. **`StoreWriteCap`** (`app/services/write_cap.py`): at most
   `MENU_STORE_WRITES_PER_HOUR` (500) writes in any hour and
   `MENU_STORE_WRITES_PER_DAY` (5,000; 3,300 since D60, see "Sizing") in
   any day, across every client and
   install id. Both windows slide. A refused write is not counted.
2. **What spends it:** an upload to `POST /v1/menus`, after its per-install
   bucket and before its analysis (D55), and the copy `POST /v1/website-menu`
   keeps of the menu it read. **Past either window** an upload is
   **429 `storeRateLimited`**, a reason of its own, which the app reads as
   any 429 (`MenuStoreFailureReason.rateLimited`, "Too many menus shared in
   a row. Wait a minute, then try again."), and a website read is answered
   and not stored. The operator's seed does not spend it.
3. **At 80% of either window** one warning line, `menus store writes near
   cap window=<hour|day> used=<n> cap=<n>`, once per climb past it, and the
   counters `menu_store.near_cap` and `menu_store.refused` in
   `GET /v1/admin/metrics`. No alert is made yet; a log-match condition on
   that line is free (D52, control 8).
4. **In memory, one process**, like every limiter here: Cloud Run runs at
   most one instance (#666), so it is server-wide; a restart starts it from
   zero (#172 is the persistent limiter).

**Sizing.** Firestore's free quota is 20,000 writes a day
(`docs/DEPLOY_CLOUD_RUN.md`). At 4 to 6 writes an upload, 5,000 uploads
are 20,000 to 30,000 writes, so a day at the cap can pass the free quota by
up to half of it; 500 an hour lets a burst use a tenth of the day.
*(Amended by D60, 2026-12-16: the owner chose "a cap by Firestore's free
quota", her 5,000 being an example, so the day's default is **3,300**:
3,300 uploads × at most 6 writes = 19,800, under 20,000 even when every
upload writes 6. Still 500 an hour. The analysis-cache write and the
prediction document an upload can add (D55) are not among the 6 and come
on top, as `docs/DEPLOY_CLOUD_RUN.md` says.)*

**What it accepts.** Once the cap is full, honest uploads are refused for
everyone until the window moves, which a script can cause: availability is
the owner's last threat, the bill her first. A restart forgets the count. No
cap on stored bytes or rows, and no lower per-address limit for this route
(#705's optional items, not decided).

### D57 — One review queue: diners report, the owner decides within 48 hours

*(Issue #660, the owner's decisions of 2026-12-13 in #649; branch
`feature/moderation-and-suggestions`. The number may move if another
decision lands first. #662's suggestions join the same queue.)*

**Why.** The shared map takes writes from strangers (D46, D50). The owner
wants to approve what changes it within 48 hours, and a diner to be able
to flag what is wrong: "A newly named scan shows on the map at once, with
a report button. Edits to an existing restaurant wait in the review
queue."

**What was decided.**

1. **One record for everything that waits** (`backend/app/moderation/`):
   a contribution has a kind, a status (`pending`, `approved`, `rejected`,
   `removed`), an optional restaurant, its words, an optional author uid,
   report counts and its times. `queued_at` restarts when a report sends an
   approved item back. *(D63: a report from anyone the owner has not
   marked trusted leaves an approved item shown and `flagged` in the
   queue.)* It lives beside the `Store`, not in it
   (`ContributionRepository`, SQL tables and Firestore documents, one
   contract suite), as D50's accounts do, so the parallel contribution
   features add to it without touching the store's interface.
2. **A moderation log** records every submission, report and decision:
   the action, the statuses, the time, the operator's note and, for an
   edit, the names of the fields changed. Never the words, an author or an
   install id.
3. **Reporting needs no account.** `POST /v1/reports` takes a restaurant
   or an approved contribution and one of five reasons; it is limited per
   install id (5 a minute, 30 a day) and keeps nothing about the sender.
   App Check guards it as a write (D52).
4. **A reported restaurant stays on the map** until the owner decides: a
   restaurant's reports gather in one queue item, which "Take off the map"
   approves (every menu of a `place/` key under every source, or the one
   menu otherwise) and "Dismiss" rejects. A later report reopens it. A
   reported contribution is hidden again at once and returns to the queue.
   *(D63: only when a trusted contributor reported it; otherwise it stays
   shown until the owner decides.)*
5. **The queue is the owner's**, behind `ADMIN_TOKEN` (`require_admin`,
   D52's lock-out included): the queue, oldest first with its due time and
   whether it is overdue, the actions, and the log. An item shows its
   author's nickname, or "anonymous", never a uid. In the app the page is
   `/admin` (a long press on Settings → About's version on a phone); the
   token is typed there, checked by the server and held in the page's
   memory alone, never on the device.
6. **No composite Firestore index**: the queue is an equality query of at
   most 500 documents, ordered in the server, so `firestore_setup.sh`
   still applies none.

**Cost.** Nothing a month. The owner must look: nothing reminds her when
an item is overdue (an alert or an e-mail is open), and a diner who
reports gets no answer. A report spends one write and one read.

**Not verified, and still open.** No live Firestore has run the queries,
and no real report has been sent from a phone or a browser. Whether
reports should hide a restaurant after some count, whether trusted
contributors skip the queue, and how the owner is reminded are open.
*(D62 settled the trusted contributors; D63 the reminder and the
notification of each report.)*

### D58 — Suggest a change: signed-in diners suggest, the owner approves

*(Issue #662, on top of D57; branch `feature/suggestions`. The number may
move if another decision lands first.)*

**Why.** Diners know what the stored menus get wrong: a better line for
the waiter, a menu that changed, a wrong name or place, a restaurant that
is missing. The owner wants them to say so, and to approve what changes
the map ("Edits to an existing restaurant wait in the review queue",
#649).

**What was decided.**

1. **Four kinds, one queue.** `waiterLine` (a dish on the restaurant's
   stored menu and 5 to 300 characters), `outdatedMenu` (an optional
   note), `placeCorrection` (a new name, address or city, at least one)
   and `newRestaurant` (a name, and optionally an address, a city, an
   `https` link and a note). Each is a D57 contribution, `pending` until
   the owner decides; nobody skips the queue. `app/moderation/kinds.py`
   holds one content rule per kind, which both the diner's send and the
   owner's edit pass: text is NFC-normalised, its whitespace collapsed,
   control characters refused, each field capped.
2. **Suggesting needs an account** (D50, #649): `POST /v1/suggestions`
   carries the Firebase ID token beside the install id, App Check guards
   it as a write (D52), and a separate per-install limit (5 a minute, 30
   a day) applies. The app asks someone to sign in (`requireAccount`)
   before the sheet opens. `GET /v1/suggestions/mine` lists the person's
   own with their status, under Settings → "My suggestions".
3. **What approval changes.** An approved waiter line is shown on the
   restaurant's page, with its dish and its author's nickname (or
   "anonymous"), and can be reported (D57). An approved `outdatedMenu`
   shows a notice ("out of date since …") until a newer menu is uploaded.
   An approved `placeCorrection` sets its fields on every menu of the
   restaurant (`MenuRepository.correct_place`, both stores, one contract
   suite) and the tile cache forgets the cells. An approved
   `newRestaurant` is only recorded: the owner adds the restaurant.
4. **The public read** `GET /v1/suggestions?source=&platform_id=` needs no
   account and refuses `Authorization`, as the other public reads do.
5. **Deleting an account keeps its contributions, unnamed** (`DELETE
   /v1/me`; amended by the owner's decision of 2026-12-16, which replaced
   "deletes its suggestions"). The profile and the Firebase user are
   deleted; every suggestion, waiter line and report the person wrote
   stays in its status with its `author_uid` cleared
   (`ContributionRepository.unname_author`, SQL and Firestore, one
   contract test), so it reads as "anonymous" and no nickname can reach
   it, and "My suggestions" of a new account never lists it. The
   moderation log keeps no words and no author, so it stays. The
   delete-confirmation copy says what stays.

**Cost.** Nothing a month. Each suggestion spends one write; a restaurant
page spends one more read for what is shown.

**Not verified, and still open.** No suggestion has been sent from a phone
or a browser to a running backend, and no live Firestore has run the
correction. Open: whether a removed correction should restore the old
name (it does not), whether waiter lines should also show on the menu
screen beside the dish (they show on the restaurant page only), and
whether trusted contributors may skip the queue (they may not).

### D59 — Two limits for the cloud: the per-IP limit in two buckets, and Keton's first pass reads more dishes

*(Amends D52's control 2, and D31's and D38's `KETON_MAX_DISHES`. The
owner's two decisions of 2026-12-16; branch
`feature/rate-limit-split-and-keton-limit`, off `claude/keton-epic`.)*

#### A. The per-IP limit is two buckets: light reads 600, the rest 120

**Why.** D52 gave every request one per-address bucket of 120 a minute. A
person panning the map asks for up to 12 tiles a screen, and the people
behind one carrier NAT or office address share the bucket, so cheap reads
would empty it long before anyone could run up a bill, while the routes
that do cost CPU (Keton, Tesseract, a website fetch) or write to the
store need the tighter number.

**What was decided.**

1. **Two buckets per address**, beside the per-install ones, which are
   unchanged: **light** reads get `IP_LIGHT_RATE_LIMIT_PER_MINUTE` (600)
   in any minute; **every other request** keeps `IP_RATE_LIMIT_PER_MINUTE`
   (120, D52's setting and name). A request spends one bucket, never both.
   Over either: `429 {"reason": "rateLimited"}`, as before. Both are held
   the D52 way (a keyed digest, in memory, for at most a minute) and
   swept by the same timer.
2. **Light** is the cheap `GET`s: the map's tiles and clusters,
   `GET /v1/restaurants` and a restaurant, a stored menu, a scan's
   status, `GET /v1/me`, a restaurant's shown suggestions and one's own
   (`GET /v1/suggestions`, `/mine`), the health check and the schema and
   docs pages. **Heavy** is the analyses (`/v1/classify`,
   `/v1/text-menu`), `/v1/scan`, the website routes, the street search
   (each one a request to Photon), every write (`POST /v1/menus`,
   `POST /v1/reports`, `POST /v1/suggestions`, `PUT` and `DELETE
   /v1/me`) and every operator route under `/v1/admin`, reads
   included: one person uses them and each request is a try at
   `ADMIN_TOKEN`, so a guess spends the tighter bucket. *(Amended
   2026-12-22, #763: `GET /v1/restaurants`, the area list, is heavy: on
   Firestore one request may read 297 documents. One restaurant stays
   light.)*
3. **Every route is classified by name**, in one table,
   `ROUTE_BUCKETS` (`backend/app/services/ip_rate_limit.py`), by method
   and path template. `tests/test_security_hardening.py` fails when a
   mounted route (or a documented operation) is not in it, or an entry
   names a route that is gone, so a new route is put in a bucket on
   purpose. A request no route answers (an unknown path, a wrong method)
   spends the heavy bucket, so probing costs the tighter number.

**Cost.** One more limiter in memory; its size is bounded by the
requests in the last minute, as before. One address can now make up to
720 requests a minute in all. Nothing has run on Cloud Run (D52's
`X-Forwarded-For` caveat stands), and the 600 is the owner's number, not a
measurement of how many tiles a session asks for.

#### B. Keton's first pass reads 110 dishes; measured again on Cloud Run

**Why.** `KETON_MAX_DISHES` (D31, #552) is how many dishes of one menu
Keton reads inside the request; the rest take the rule engine's verdict.
On Cloud Run the second pass that would judge them later (D38) is off
(`KETON_BACKGROUND_TAIL=false`: request-based billing gives an instance no
CPU after the answer), so there the cap is what a long menu gets from
Keton at all. At 100, 125 of the 728 Wolt menus (17%) and 9% of all their
dishes were past it. The owner chose to raise it and to check later how
long an answer takes on Cloud Run.

**What was decided.**

1. **`KETON_MAX_DISHES` is 110** (it was 100), still a setting. It was
   measured on the #532 desktop, not on Cloud Run, by a new
   `model_bench.py first-pass`: one menu at a time, a fresh backend per
   size with the real 0.5.1 bundle, one thread, pinned from its start to
   one logical processor, the second pass off, generated Hebrew menus of
   the real dishes' shape (fixture dishes too, as the light case), with
   other agents' load on the machine logged. The rule is #552's, on #532's
   guess that a cloud vCPU takes up to twice as long: **a capped menu,
   doubled, ends inside the 45 s deadline** (so a request queued behind
   one still gets Keton), and **the latest answer stays inside the app's
   120 s** (cold start, guessed at 15 s, + 45 + a capped run beside other
   requests, doubled; since D39 `/v1/classify` has no fetch before Keton).
   The slowest quiet 110-dish menu took 20.05 s (40.1 s doubled, about
   5 s inside the deadline, the margin #552 left for 100); a five-at-once
   burst gives about 104 s. The slowest quiet 120-dish menu took 28.31 s
   (56.6 s doubled, past the deadline), so 120 and above were not taken.
   At 110, 103 menus (14%) and 6.8% of dishes are past the cap.
2. **It is measured again on Cloud Run after the first deploy**, and after
   any change to the vCPU count, the bundle or the cap:
   `docs/DEPLOY_CLOUD_RUN.md` step 11 (`first-pass --url`, every dish id
   tagged per run so nothing is a cache hit) with the rule to keep, lower
   or raise it, and a `docs/RELEASE.md` checklist item. Lowering it at once
   is `gcloud run services update --update-env-vars`, which lasts until the
   next `deploy_service.sh`, so the default changes in a reviewed commit
   too.

**Cost.** A menu of more than 100 dishes (17% of them) uses up to 10%
more instance time, a rounding error in `docs/DEPLOY_CLOUD_RUN.md`'s
section 3 at the expected use. It also holds the one inference slot that
much longer, so in a burst a queued request reaches the deadline (and the
rule engine's `timeout`) a little sooner. The measurements share a
desktop with other agents; the loaded runs are reported and not used for
the rule. **Not verified:** no number is from Cloud Run, the doubling and
the 15 s cold start are guesses, and `/v1/website-menu`'s worst case
(its fetch + cold start + 45 + a capped run) can pass 120 s at 110 as it
already could at 100, when the app answers on the device. Every table is
in `docs/DEPLOY_CLOUD_RUN.md`, section 14.

### D60 — Launch settings: a $10 budget that shuts the server down, App Check monitored first, the web build on Cloudflare Pages

*(The owner's decisions of 2026-12-16. Amends #666's cost cap, D52's
controls 3 and 1's open end, the web build's CSP (#707), and D56's daily
write cap; branch
`chore/launch-config-decisions`. Nothing is deployed: there is no Google
Cloud project and no Cloudflare account yet.)*

**Why.** The cost cap (#666) and App Check (D52) were built with their
amounts and modes left to the owner, and the web build had nowhere to be
served from, so it had no Content-Security-Policy. Zero running cost stays
the rule; a bill she cannot pay stays the first threat (D52).

**What was decided.**

1. **The budget is $10 a month, and reaching it shuts the server down.**
   `install_cost_cap.sh` defaults to `BUDGET_AMOUNT=10`,
   `BUDGET_CURRENCY=USD` (both overridable; it stops if the billing
   account bills in another currency). At 100% the kill switch's
   `close-service` mode removes the service's public access, so it
   refuses every request before an instance starts and scales to zero;
   `reopen_service.sh` reverses it. Billing is never detached:
   `disable-billing` stays only as an explicit override behind a dry run
   and a confirmation. Google reports cost hours late, so a month's worst
   case is about $12.50 (an estimate, `docs/DEPLOY_CLOUD_RUN.md` §1).
2. **App Check launches in `monitor`** (the deploy's default,
   `APP_CHECK_MODE` in `deploy/cloud-run/config.sh`, with
   `FIREBASE_PROJECT_ID` the same project) and moves to `enforce-writes`
   **about two weeks after launch**, once `missing` and `invalid` are near
   zero. `docs/DEPLOY_CLOUD_RUN.md` §15 is the dated runbook: what to write
   down on launch day, reading `GET /v1/admin/metrics` every few days
   (the counters live in memory and restart at every scale to zero), the
   thresholds (at least 50 writes, `missing` + `invalid` at most 2%) and
   the one-line switch. `docs/RELEASE.md` carries the dates.
   `backend/.env.example` keeps `off` for a local backend.
3. *(Since D65: Firebase Hosting, and the files are in
   `deploy/firebase-hosting/`.)* **The web build is served by Cloudflare Pages.**
   `deploy/cloudflare-pages/build.sh` is the build command (it installs
   the pinned Flutter when the build image has none, and builds with
   `--csp --no-web-resources-cdn`), and `web_headers.py` writes the
   build's `_headers`: a Content-Security-Policy derived from the build's
   own `KETOCLUB_*` settings (the backend's origin, the tile server,
   Firebase and App Check only when the build has them, FlutterFire's
   inline loaders by hash) and the usual security headers. The splash's
   inline style and script moved to `web/splash.css` and `web/splash.js`,
   so no inline script is allowed but FlutterFire's. Inline styles are
   allowed (Flutter's engine writes them, differently per browser);
   Google Identity Services, which `google_sign_in`'s web part loads at
   every start for nothing, is blocked. The backend's `CORS_ORIGIN_REGEX`
   on Cloud Run admits the Pages site, its previews and `WEB_DOMAIN`, the
   custom domain once chosen. `docs/DEPLOY_WEB.md` is the setup.
4. **Chain restaurants' published nutrition is dropped** (#183, from
   `docs/menu_sources_research.md` §3.8): no chain-menu feature is
   planned.
5. **The menu store's daily write cap is 3,300** (D56's
   `MENU_STORE_WRITES_PER_DAY`, was 5,000; 500 an hour unchanged). The
   owner chose a cap by Firestore's free quota, and her 5,000 was an
   example: an upload writes 4 to 6 documents, so 5,000 could reach 30,000
   writes against the free 20,000, while 3,300 × 6 = 19,800. The backend's
   default, `backend/.env.example` and the Cloud Run deploy's environment
   (`config.sh`, `deploy_service.sh`) all carry it.
6. **Cloud Run's request log is not stored** (#706): it records every
   caller's IP and full URL. `deploy_service.sh` adds an exclusion to the
   `_Default` log sink for `run.googleapis.com/requests`; the backend's
   own lines (no IP) and every D52 alert keep working, the 429/5xx alerts
   reading the request-count metric (`docs/DEPLOY_CLOUD_RUN.md` §16).
7. *(Reversed by D65: nothing deploys by itself.)* **The backend deploys
   itself after every green CI run on `main`**
   (`.github/workflows/deploy-backend.yml`), keyless through Workload
   Identity Federation: no JSON key and no secret in GitHub or the
   repository; the Hugging Face token is read from Secret Manager. It does
   nothing until the repository variables are set, and refuses to deploy
   while the kill switch has the service closed (`docs/DEPLOY_CLOUD_RUN.md`
   §17).

**Cost.** Nothing a month: Cloudflare Pages serves static files on its
Free plan (500 builds a month, 20 minutes each), and the budget, its
Pub/Sub topic and the switch fit Google's free tiers. A shut-down server
means the app's reads fail until it is reopened or the month turns; the
web build itself stays up.

**Verified.** The policy in Chrome (Playwright), on a local
`flutter build web --release --csp` served with its `_headers`: start,
Explore's map, Scan (a photo, a PDF, a pasted menu), a menu and a Photon
search, and with stand-in Firebase and App Check values the sign-in
sheet, App Check's reCAPTCHA and a shared menu; no violation but the
deliberate one. The scripts' defaults by `deploy/cloud-run/check.sh` and
`deploy/cloudflare-pages/check.sh` against stand-in `gcloud` and
`flutter`.

**Not verified, and still open.** Cloudflare's own build (Flutter's
install time on its image), Pages serving the headers, a real Firebase
popup and reCAPTCHA token, Safari and Firefox; nothing has run on Google
Cloud. The custom domain is not chosen. Whether to stop `google_sign_in`
loading its script on the web, and whether the App Check counters should
outlive a scale to zero, are open (the PR's open decisions).

### D61 — A phone reads Wolt and 10bis no more: it does what the browser does

*(Amends D17 and D39, and D13, D26, D28 and D44 where they speak of
Explore's list. The owner's decision of 2026-12-16, answering the legal
question about Wolt and 10bis: "We're removing the Wolt menus from links on
the phone: it becomes like in the browser. Don't change Keton's training for
now." Branch `feature/phone-like-browser-platforms`. D61, not the next
number after D52: D53 to D60 went to other branches merging at the same
time.)*

**Why.** D39 removed the server's contact with Wolt and 10bis but left the
phone reading both itself: a pasted or scanned link opened the platform's
menu, and Explore listed Wolt's venues around the user. D39 left both for
the owner (`docs/RESTAURANT_SOURCES.md` §6 Q1 and §5's steps 2 and 4). The
owner's answer is that the phone stops too and behaves as the browser
already did.

**What changed.**

1. **No platform reads Wolt or 10bis.** `WoltMenuAdapter` and
   `TenBisAdapter` are deleted. One `UnreadPlatformAdapter`
   (`services/menu/unread_platform_adapter.dart`) is registered in `di.dart`
   for `MenuSource.wolt` and one for `MenuSource.tenbis`, on every platform.
   It sends nothing and answers at once with a new reason,
   `MenuFetchFailureReason.platformNotRead`.
2. **Its own reason, not `blockedByBrowser`.** That reason still names its
   remaining case, which is a browser's alone: a restaurant website read in
   a browser with no backend, where `DirectWebsiteFetcher` meets the site's
   CORS block. The Wolt and 10bis cause is now a choice, not a browser
   limit, and §10 forbids collapsing two causes into one reason. Its copy
   names no browser. English: the title "Not available in KetoClub" over
   "KetoClub does not open {platform} menus. Paste or photograph the menu
   in the Scan tab instead, or open the restaurant's own website." Hebrew:
   "לא זמין בקטוקלאב" over "קטוקלאב לא פותח תפריטים מ‑{platform}. במקום זה
   הדביקו או צלמו את התפריט בלשונית הסריקה, או פתחו את האתר של המסעדה."
   Its page offers "Paste or scan a menu" first, filled, then "Copy link"
   and the way back: the actions the browser's Wolt page had.
3. **Explore is the browser's layout on every platform.** The page the map
   links to (`exploreRoutePath`) shows the title, one line ("KetoClub does
   not open Wolt or 10bis menus. Here it reads a menu in two ways."), two
   cards — the restaurant's website, whose field takes a link (a Wolt or
   10bis link opens the page above; text that is not a link says it is not
   a website address), and "Paste or scan a menu" (the Scan tab) — the
   Continue row and the drinks guide card. It has no location header,
   place picker, chips, distance filter, name search or venue cards on any
   platform. The map's link that read "Search Wolt and 10bis nearby" now
   reads "More ways to open a menu" ("עוד דרכים לפתוח תפריט") and still
   opens Explore.
4. **The terms of use name no Wolt.** One position paragraph serves every
   platform: the app asks for the position only when the user centres the
   map on themselves; it stays on the device, where it moves the map and
   measures distances, and KetoClub neither receives nor stores it; the map
   then loads the area on screen as it does for any area; a city or street
   chosen instead is saved on the device only. The street-search paragraph
   (KetoClub's server and Photon, or Photon alone, D28) now shows on every
   platform, since the map's picker offers the search everywhere.

**What a user sees now.**

- A Wolt or 10bis link, pasted on Explore or the Scan tab or read from a
  table's QR code (#182), opens the same titled page on a phone as in a
  browser, the restaurant named from the link when it names one (#606).
  A deep link to a 10bis id that is not a number (#693) opens that page
  too: nothing reads the id, so there is no "check the link" to say.
- A Wolt or 10bis menu this device opened before still opens from its
  cache while it is fresh (24 hours) or kept (pinned). Once stale it is
  served from the cache with `platformNotRead` as its stale banner's
  reason. Nothing fetches it again.
- Explore lists nothing on any platform; the map (D44, D48) is the list of
  restaurants, unchanged, with its own location picker, street search and
  `AppSettings.discoveryPlaceId` and `discoveryStreet`.
- The empty Recent list is the same on every device too (#733, after this
  decision merged): the phone's line ("Every menu you open is listed
  here…"), then "Find a restaurant on the map" first and filled, and "Paste
  or scan a menu" beside it. `SavedScreen` lost its `runsInBrowser`
  switch, the browser's own line (`savedPlaceholderBodyWeb`) and the
  phone's "Find a restaurant" (`venueSearchLabel`, which nothing else used)
  went with it.

**What was removed, as dead code.** `WoltMenuAdapter` and `TenBisAdapter`
and their tests; `WoltVenueSearchService`, the Dart `WoltVenueMapper` and
the whole `services/venue/wolt/` folder, their tests and the synthetic
discovery fixtures `wolt_pages_restaurants.json` and
`wolt_pages_search.json`; the `VenueSearchService` interface,
`VenueSearchFailureReason`, its fake and its contract suite;
`AppDependencies.venueSearchService`; `utils/wolt_headers.dart` and the
`browserUserAgent` constant; the `Venue` model class (`VenueRef` and
`MenuSource` stay); `widgets/venue_card.dart`, `widgets/venue_grid.dart`
(`SliverVenueGrid`, D27), `VenueCardSkeleton` and `widgets/photo_tile.dart`
(the card's placeholder, which nothing else drew); `KetoLoader`, the big
loader of Explore's first wait (the strip stays); `sortNearestFirst`; the
venue-search constants (the debounce, the query length cap, the Keto 8+
threshold, the radius options) and `defaultSearchPlace`; and the list
logic of `VenueSearchController` (locate, the nearby and by-name searches,
the chips, the card numbers, the restored place). The flow tests of
Explore's list went with it, and the flows that pasted a Wolt or 10bis link
now assert the page above. The architecture test (`import_rules_test.dart`)
now lets `consumer-api.wolt.com`, `restaurant-api.wolt.com`,
`/consumer-assortment/`, `x-wolt-web-clientid` and `/v1/pages/` appear in
no file under `lib/`, `NextApi/GetRestaurantMenu` only in
`services/menu/tenbis/tenbis_menu_mapper.dart` (whose doc names the reply
shape it reads), and `www.10bis.co.il` only in
`services/venue/venue_ref_resolver.dart` (the "open on 10bis" link).

**What was kept, on purpose.**

- `WoltMenuMapper` and `TenBisMenuMapper`, their tests, fixtures and the
  golden corpus entries: `tool/golden` reads them, and the backend's Python
  port and Keton's tooling read dish text through the same shapes. Keton's
  training does not change, on the owner's word, and nothing under `ml/`
  was touched.
- `VenueRefResolver` still parses Wolt and 10bis links, so they reach the
  page above, and `platform_hosts.dart` (#603) is unchanged.
- `tool/record_wolt_fixture.sh`, which records the mapper's fixture and is
  not app code.
- `MenuFetchFailureReason.blockedByBrowser`, for the website case in a
  browser with no backend.

**What this closes from D39's list.** §6 Q1, whether "paste a Wolt link"
stays on the phone: it does not, it gets the browser's page. The phone's own
Wolt venue list: gone, and the map is the list. Still open and unchanged:
`/v1/classify` receives practically no Wolt dish text now (no path in the
app produces a Wolt menu but an old cache entry analysed again); Keton was
trained on Wolt menus (§6 Q5; "Don't change Keton's training for now");
the repository's history (§6 Q6); the lawyer's questions (§2.4).

**Cost.** A phone user can no longer open a Wolt or 10bis menu or list the
Wolt venues around them. They paste, photograph or scan the menu, open the
restaurant's own website, or use the map. D17's and D39's phone paths, and
D13, D26, D27 and D28 where they describe Explore's list, are history.

### D62 — Store trust: a replacement waits for the owner, uploads need an account, trust is given by hand

**Decision (the owner, 2026-12-16).** Three rules on top of the store (D55,
D56) and the review queue (D57, D58):

1. **A replacement waits.** An upload to `POST /v1/menus` that would change
   a restaurant already on the map (`Store.menus.restaurant` finds it) is
   not stored. It joins the review queue as a `menuReplacement`
   contribution, the answer is **202** `{"queued": true}`, and the menu on
   the map stays until the owner approves it on `/admin`. "Would change"
   means another menu, or a venue name, address, place id or coordinates the
   body gives that differ from the stored ones; the same menu again is a
   sighting and is stored as before. A first menu of a place is stored at
   once, as before. The queue item holds the upload as sent, the server's
   own analysis made when it arrived (D55, never the uploader's), and a
   summary (`venue_name`, `dish_count`). Approving it writes the upload and
   that analysis through the same path as a live upload
   (`app.routers.menus.put_menu`); rejecting or removing it changes nothing.
   It cannot be edited (`notEditable`). The uploader's own
   `/v1/suggestions/mine` lists it with its summary only.
2. **Uploads need an account.** `POST /v1/menus` takes `require_user`
   (D50) in place of `reject_authorization`: 401 `unauthorized` with no
   valid Firebase ID token, 503 `notConfigured` on a server with no Firebase
   project. The uid keys the queue item's author and nothing else; it is
   never logged, and no answer carries it. The app asks
   `AuthService.idToken` as the upload is about to go: with no one signed
   in it sends nothing (`MenuStoreFailureReason.signedOut`), the menu stays
   on the device, and "Which restaurant is this?" says to sign in
   (`PlaceKeptReason.signedOut`). A queued replacement reads "already has a
   menu on the map, so yours goes to KetoClub for review"
   (`PlaceSentForReview`).
3. **Trust is given by hand.** The owner marks an account trusted on
   `/admin`, from a contribution it sent
   (`POST /v1/admin/contributions/{id}/author-trust {"trusted": bool}`),
   lists them (`GET /v1/admin/trusted`) and un-marks one
   (`DELETE /v1/admin/trusted/{handle}`). Nothing marks an account
   automatically. A trusted account's menu replacements are stored at once,
   and its suggestions (D58) are approved as they arrive, with what
   approval changes applied first and the log noting `trusted contributor`.
   The account record keeps `trusted_at` (a nullable `user_accounts`
   column, which `add_missing_columns` adds to an older table; `trusted`
   and `trusted_at` on the Firestore `users/{uid}` document, kept across a
   profile save). The admin routes name an account by an opaque `handle`
   (32 hex characters of a SHA-256 of the uid) and its shown nickname,
   never its uid. All three routes are `ADMIN_TOKEN`'s and in the heavy
   per-address bucket (`ROUTE_BUCKETS`, D59); the one with a body reads it
   through the capped reader.

**Cost.** An upload is one or two more store reads (whether the place is on
the map; the uploader's record when it is), so the map's read budget for an
upload is six reads, not four *(four again since the amendment below)*.
Every uploader needs an account, so a person
who never signs in contributes nothing to the map. A trusted account is
trusted with everything it sends until the owner un-marks it.

**Amended 2026-12-22 (#759, #766, #767, #768, #771, #775): the rule is
decided once, against the restaurant, inside the write.** The first version
asked, before the write, whether the upload differed from the menu stored
under the upload's *own source*, and the write then followed older rules of
its own. So a menu of a place under its other source went live unreviewed,
two first uploads at once could both pass, a menu read again at another time
counted as another menu, and an approved or trusted replacement could be
dropped without a word when it had no analysis.

- **One rule** (`app/store/uploads.py`, the same on both stores). A place
  under any source is one restaurant, and an upload is compared with the
  menu the map shows for it: dishes, prices and currency, and the name,
  city, address, place id and coordinates the upload gives. Fetch times,
  dish ids, pages and spacing are not a difference. The same menu is a
  sighting and changes nothing shown; anything else is refused by the write
  itself and queued.
- **An approved or trusted replacement becomes the menu shown**, with its
  own analysis or none. An approval whose queued analysis is missing asks
  the server's engine for one again.
- **A queued menu is kept apart from its queue item**
  (`contribution_payloads`), so the queue is listed without reading a menu
  and in the order the items began to wait, and **one account may have 20
  replacements waiting**; the next is 429 `rateLimited`.
- The operator's seed (D49) keeps the older merge rules.

### D63 — Reports and the 48-hour reminder email the owner; the map's tile provider is switched on the server

*(The owner's decisions of 2026-12-17. Amends D57's point 4 and its open
end, D62's trust, D52's control 8 and #653's tile define; branch
`feature/report-alerts-and-tile-config`. Nothing is deployed.)*

**Why.** D57 hid a reported contribution at once, on any diner's word,
and told the owner nothing: she had to open `/admin` to learn of a report
or of an item waiting past her 48 hours. And the map's tile provider was
fixed in each build (#653), so moving off OpenStreetMap's servers, which
are free only within their usage policy, needed an app update.

**What was decided.**

1. **A report hides an approved contribution at once only when a trusted
   contributor sent it** (D62, marked by the owner by hand). Any other
   report leaves it shown, `flagged`, in the queue at the back of the line
   until she decides: `approve` ("Keep shown" on `/admin`) clears the flag,
   `reject` or `remove` takes it down. A report needs no account still; a
   signed-in diner's app sends its Firebase ID token with a contribution's
   report (never a restaurant's), and the server checks it only after the
   report's rate limit and only to ask whether the account is trusted
   (`optional_authorization` and `optional_user`: a missing, bad, revoked
   or uncheckable token is an anonymous report, never a refusal). The uid
   is not stored with the report, logged or answered. `flagged` is a
   nullable `contributions` column (`add_missing_columns` adds it) and a
   Firestore field read as false when absent; the queue is pending items
   and flagged ones (two equality queries on Firestore, no composite
   index). What approval changes (a correction, a replacement menu) is
   applied the first time only: approving again an item that was approved
   once and then reported only answers the reports.
2. **The owner is told of every report**, at no cost: each accepted
   report logs one `WARNING` line, `moderation report received
   target=<restaurant|contribution> kind=… reason=… hidden=…`, naming no
   restaurant, words, author or sender. A Cloud Monitoring log-match
   policy (`ketoclub report received`, `deploy/cloud-run/alerts_setup.sh`)
   emails her, at most once in five minutes (Monitoring's least period
   for a log match), so a burst of reports is one email. Restaurant
   reports send it too: they wait on her decision the same way (an open
   decision of this PR).
3. **The 48-hour reminder.** Nothing on a server that scales to zero runs
   by itself, so a Cloud Scheduler job (`ketoclub-moderation-reminder`,
   09:00 Asia/Jerusalem, `europe-west1`) posts once a day to `POST
   /v1/moderation/overdue-check`. When anything in the queue waits past
   `MODERATION_REVIEW_HOURS` it logs `moderation overdue items count=…
   oldest_hours=…` at `WARNING`, which a second log-match policy (`ketoclub
   review queue overdue`) emails: daily while anything is late. The route
   takes no body and no credential, answers `204` whatever it found, reads
   the queue at most once an hour per instance
   (`MODERATION_REMINDER_MIN_INTERVAL_SECONDS`) and is in the heavy
   per-address bucket. A backend test pins both alert texts equal to
   `config.sh`'s `ALERT_REPORT_TEXT` and `ALERT_OVERDUE_TEXT`.
4. **The map's tile provider is switchable without an app update.** `GET
   /v1/map/config` (light bucket, no install id, `Cache-Control: public,
   max-age=3600`, `reject_authorization`, always mounted) answers
   `{tile_url_template, attribution}` from `MAP_TILE_URL_TEMPLATE` and
   `MAP_TILE_ATTRIBUTION`, or two nulls while the template is empty (the
   default). The server refuses to start with a template that is not
   `https` with a host, `{z}`, `{x}` and `{y}`, no whitespace and at most
   512 characters, or with no credit (at most 200). The app
   (`BackendMapTileConfigClient`, the route's one client;
   `MapTileSourceController`) asks once, when the map is first drawn,
   checks the answer by the same rules (`MapTileSource.fromServer`), draws
   from it and keeps it in `shared_preferences`
   (`PrefsMapTileSourceStore`); the next launch draws from the kept source
   before the answer arrives and when none comes. Two nulls return the map
   to the build's own source (OpenStreetMap's, or `KETOCLUB_MAP_TILE_URL`)
   and forget the kept one; a failed request changes nothing. The Cloud
   Run deploy writes both settings (`config.sh`, the deploy workflow's
   repository variables of the same names), so switching is setting them
   and deploying the backend again. On the web the build's
   Content-Security-Policy must name the new host first
   (`KETOCLUB_MAP_TILE_ALT_URLS`, `deploy/firebase-hosting/web_headers.py`),
   so a switch there is a headers redeploy, still no app update.

**Cost.** Nothing a month: log-match policies reference no metric and
return no points (free after 2027-09-01 too); Cloud Scheduler gives each
billing account three jobs a month free and this is the only one (a
fourth would be $0.10 a month); the daily call may wake the service, a
cold start within the free tier. A contribution's report from a signed-in
diner costs one Firebase revocation check and one account read. The map
config route is one small cached read a launch.

**Verified.** Backend tests (both stores' contract suite for `flagged`,
the routes, the reminder's throttle, the settings checks, the alert texts
against `config.sh`), the deploy scripts against stand-in `gcloud`
(`deploy/cloud-run/tests/smoke_test.sh`), the web headers' unit tests,
Dart unit tests (the client, the store, the controller, the report
client's token, the `/admin` card) and one flow
(`map_tile_source_flow_test.dart`, `flutter-tester`).

**Not verified, and still open.** Nothing has run on Google Cloud: no
email has been sent by either new policy, no Cloud Scheduler job exists,
and whether `europe-west1` is the best place for it is unobserved. No
real Firebase token has been checked on a report. No browser has drawn a
switched provider under the web build's policy. Open (the PR's
decisions): whether restaurant reports should email too (they do), and
whether a trusted contributor's report on a restaurant should hide it
(it does not).

### D64 — Dish facts and diet profiles: one reading of a dish, a short rule per dietary preference

**The rules are decided by the owner (2026-12-22); the model that fills
the facts is not chosen, and nothing is served.** *(Written 2026-12-22 on branch
`claude/diet-facts-spec`, for the integration branch `claude/all-diets`.
Amended the same day on branch `claude/diet-rules-research` as **version
2 of the fact record**, after a research round and the owner's rulings;
and again that evening on branch `claude/diet-rules-v3` as **version 3**,
after she answered 23 of 25 questions. This entry describes version 3.
The brief calls this "draft D53"; D53 is
KetoClub Premium, so it takes the next free number, which may move if
another decision lands first. Nothing below is served: no route, service
or screen uses it.)*

**Why.** The owner decided on 2026-12-22 that the app will serve many
ordinary, non-medical dietary preferences, with keto as the first: keto
and low carb, no added sugar, high protein, dairy-free, gluten-free,
vegetarian, pescatarian, vegan, paleo and whole food. Kosher, calories,
coeliac disease, allergies, FODMAP, diabetes and low sodium are out.
Keton answers one question, is this dish keto, so a model per preference
would mean a model for each.

**The research behind version 2.** The first draft was written from
general knowledge, and the owner said it lacked research. A research
round followed (`docs/DIET_RESEARCH.md`: about 150 pages opened, 28
corrections to the draft, 15 decisions left to the owner; afterwards the
FDA's and the EU's added-sugar wordings and the USDA protein table were
read too). It supports the shape, groups with roles, and contradicts the
draft where one fact carried one diet's judgement: a carbohydrate needs a
size, dairy needs a kind, and an ingredient a dish is built around is
`core` until the menu itself offers a way round. The owner ruled on the
same day: cheese on a pizza cannot realistically be removed, and a cream
sauce is built in too; most versions of paleo allow ghee and butter; high
protein is a verdict alone and a badge when combined; honey is avoided by
no added sugar and by vegan; there is no kosher feature. Every rule of
`docs/DIET_PROFILES.md` now says whether it is sourced, an inference, the
owner's ruling or unknown, and its opening sections list each change with
the unit-table rows it moved.

**Her answers, version 3.** Most keep version 2's default. Six changed a
rule: dairy-free and lactose-free are two settings (`lactose_free`, and a
`low_lactose` dairy kind); rennet is not mentioned; a pescatarian does not
avoid gelatin unless the menu says it is from beef (the record then sets
`meat` too); "no shellfish" is a preference of its own (`no_shellfish`, and
a `shellfish` group inside `fish_seafood`); butter on a grilled steak
counts only when it is written; and paleo takes date syrup and maple syrup
as it takes honey, with a note (`sugar_kind`). The rules are to run on the
phone. All 25 are in `docs/DIET_PROFILES.md` section 16.

**What is decided.** `docs/DIET_PROFILES.md` is the specification; this
is its summary.

1. **A fact record per dish, diet-neutral, made once and stored with the
   menu** (`backend/app/facts/dish_facts.schema.json`, version 3): Keton's
   item type; for each of fourteen ingredient groups (`dairy`, `gluten`,
   `grains`, `refined_grain`, `legumes`, `meat`, `fish_seafood`, `egg`,
   `shellfish`, `honey`, `added_sugar`, `deep_fried`, `processed_meat`
   and `gelatin`) a role, `none`, `core`, `removable` or `possible`; optional
   evidence copied from the dish; `option_exists`, the removable groups
   the menu itself offers a way round (an option, a phrase of offer, a
   plate version); a protein level, `low`, `medium`, `high` or `unknown`,
   never a number; and Keton's twelve carb facts and five flags,
   unchanged. Three more facts: **`carb_load`** (required:
   `trace`, `moderate`, `high`, `unknown`; the carbohydrate that stays
   once everything removable is taken away), **`dairy_kind`**
   (`clarified`, `butter`, `low_lactose`, `other`) and **`sugar_kind`**
   (`syrup`, `other`). A record of an earlier version is not valid.
2. **A role is chosen by six questions asked in order**, the menu's own
   offer first: what a dish is built around, or what was combined before
   the order, is `core`; a separate part added when the plate is put
   together is `removable`; `possible` is only for a practice a source
   names. Bread that is a container filled to order is swappable for the
   plate version, which may be a separate, dearer item; bread cooked with
   its filling (arayes, a toastie) is `core`.
3. **A diet profile is a pure rule over the record.** Ten of the
   thirteen are avoidance
   profiles, a set of groups: the worst role over the set decides, `core`
   not suitable (`X1`), `removable` modifiable (`M1`), `possible`
   modifiable (`M2`), and Keton's `missing_info` makes every one of them
   ask (`M3`). `no_added_sugar` avoids `added_sugar` and `honey`.
   Vegetarian and vegan avoid `gelatin`; pescatarian avoids `meat` only.
   Paleo avoids `grains`, `legumes`, `added_sugar` of kind `other`, and
   dairy but for butter and ghee. Lactose-free avoids only dairy of kind
   `other`.
4. **A verdict carries notes that never change it** (new): legumes under
   low carb, butter or ghee as the only dairy under dairy-free,
   and butter, honey, syrup and processed meat under paleo ("it depends on your version"). A refused
   dish has none.
5. **Keto is Keton's tree, unchanged and not copied**:
   `app.model.decision.derive` is called as it is, and reads none of the
   new facts.
6. **Low carb is rewritten as a carbohydrate budget** about three to four
   times keto's: a `high` load is not suitable, sugar or honey cooked in
   is not suitable, a sweet sauce that can be left off or a starch that
   can be dropped, swapped or halved is modifiable, an unknown load asks,
   and anything else is suitable, a schnitzel alone and a plate of hummus
   included. Six validator rules tie the new facts to Keton's carb facts
   (a `high` load only on a dish Keton's tree refuses, and so on), and
   with them low carb is never stricter than keto, on every valid
   combination, in both modes.
7. **High protein is a goal, not an avoidance** (the owner's ruling): a
   verdict from the protein level when it is the only profile chosen (a
   drink or a dip is not judged), and a badge that never worsens the
   verdict when it is combined with others.
8. **Several profiles together**: the worst verdict, the first profile
   that has it, the groups of every profile that has it, and the notes of
   every chosen profile.
9. **Delivery mode** follows Keton's `v3`: a removable group the menu
   offers no way round is not suitable (`X2`; `LX3` for low carb; the `R7`
   of the other profiles); a possible group stays a question, as `Y5` and
   `Y6` do. The research would ask where this refuses; the
   owner kept the refusal.
10. **Gluten-free, dairy-free, lactose-free and no shellfish are
    preferences.** The fixed safety wording of `docs/DIET_PROFILES.md`
    section 13 goes wherever one of them is chosen or shown: the app is not for coeliac disease or allergies, and
    it says "no gluten ingredients listed", never "gluten-free".
11. **The reference rules** are a pure Python package, `backend/app/facts/`
    (`names`, `record` with the validator, `profiles` with `verdict`,
    `combined_verdict`, `avoid_set` and `waiter_actions`), pinned to the
    document by a unit table of seventy-five invented dishes
    (`backend/tests/test_diet_profiles_table.py`), which the document
    prints and a test compares.

**What it amends.**

- **D2** (the backend classifies, the device's rule engine is the
  fallback): the unit of analysis becomes a fact record, and a verdict is
  computed from it per chosen profile. The device's rule engine knows keto
  only, so with no facts the other twelve profiles get no verdict and a
  reason.
- **D31** (Keton): Keton's carb facts, flags and tree are kept whole and
  keep deciding keto. Keton is to grow heads for the fourteen groups, the
  dairy and sugar kinds, the carb load and the protein level; until it has them,
  something else must fill them.
- **D32 and D34** ("no Gemini, anywhere", and the removal of everything
  kept for a language model): the owner's model plan is hybrid, a paid
  language model extracts the facts from day one and its answers train
  the extended Keton. This decision does not choose that model or call
  one; a measured bake-off does (`docs/FACT_BAKEOFF.md`, whose prompt and
  fixtures follow version 3). The guard tests
  of D32 and D34 are untouched here and still pass.
- **#537** ("menu analysis must cost nothing"): reversed by the same
  plan, under a hard monthly cap of $10 to start (the owner's decision 4
  of 2026-12-22; since D65 $7, inside one $10 for everything). No cap is built here.
- **D37** (the dietary toggles left Settings): profiles are their
  successor. The dormant `ClassificationOptions` and its three
  constraints are not reused.

**Not built.** The extractor, by any model. Keton's new heads, their
labels and their training. Storage of a fact record with a menu, in the
analysis cache or in `stored_menus`. Any route or wire format. The app:
choosing profiles, showing a verdict per profile, the badge, the notes,
the safety wording, delivery mode. The waiter lines' and the notes'
wording (drafts in the document; nothing is in `constants.dart`). A Dart
port and its golden corpus, so the "Dart is the source of truth" rule of
D25 does not yet cover these rules. The device fallback for any profile
but keto. The token cap. A reading of sibling menu items (the plate
version listed as its own line) and of a printed "no changes" line.

**Built since, on `claude/all-diets` (2026-12-22): the app side, off by
default.** *(This paragraph replaces the parts of "Not built" it names;
the contracts are `docs/DIET_APP_PLAN.md`.)* A build with
`KETOCLUB_DIET_PREFERENCES=true` offers the thirteen preferences on first
run and in Settings (`DietPreferencesController`); without the define the
app is as it was. **Keto alone changes nothing** on any path. Any other
choice asks `POST /v1/facts` once per menu, keeps the answer on the device
(`KeptMenuFactsService`) and judges on the phone by the Dart port of the
rules (`lib/utils/diet_rules.dart`), which replays
`test/fixtures/diet/diet_rules.json`; here Python is the source of truth.
With no facts a menu shows its dishes, no verdicts and the reason, never
keto's verdicts under another preference's name. `FACTS_ENGINE` is `off`
by default, so no server answers facts yet.

**Who reads the dishes is named before they are sent (#812, 2026-12-23).**
A build names the company in `KETOCLUB_FACTS_PROVIDER`; the consent text and
the terms say it, and each `POST /v1/facts` carries it as `provider`. The
server compares it with the `company` of `FACTS_MODEL` in the price table
and answers 503 `notConfigured`, sending nothing, when it is another or
none. A build with no name asks nothing.

**The map counts by the preferences from a tally on each pin.** When the
server reads a stored menu's facts, or stores a menu whose facts it holds,
it writes `fit` beside the menu (`app/facts/fit.py`,
`app/services/diet_fit.py`): `{"v": 1, "dishes": {"<answers>": count}}`,
how many food dishes got each combination of the thirteen preferences'
answers, two bits a preference (suits; does not suit; neither is "with a
change"). A pin, a restaurant and its page carry it, so the phone counts a
place under any choice with no request (`lib/models/menu_fit.dart`), and
nothing about the person is sent or stored. The share shown is dishes that
suit as they are out of the dishes judged, green from 60, amber from 40.
A place with no tally shows a dash and says it was not checked, never its
keto score. **The order of `DietProfile` and `FIT_VERSION` are part of the
wire**: the phone ignores a tally of another version, so a change to the
rules or to the list bumps it on both sides. A menu whose dishes change
loses its tally until its facts are read again. The Recent tab counts from
the facts the device keeps and asks for none.
*(Amended 2026-12-22, #779, #780.)* A place whose menu this device keeps
together with its facts is counted from those instead, on its pin, card,
row and page (`keptMenuFit`, `Restaurant.withFit`), over the server's tally
or over no tally: the numbers are the ones its menu just showed. They are
read again when the map or the page is back on screen; nothing is asked or
sent. "Fits me" says how many places it hides because nobody checked them,
and offers to show them, and never says that none match on their account.

**Verified.** `backend/check.sh`: the validator against the schema file
and its own rules, every rule code and note, keto against `derive` on
every combination of facts in both modes, low carb never stricter than
keto on every record the validator accepts, combining, delivery mode,
and the unit table against both the rules and the document.

**Not verified, and open.** No extractor has produced a fact record: the
seventy-five records were written by hand, and so were their expected
verdicts, by the same author as the rules. Whether a model can tell
`core` from `removable` from `possible`, or `moderate` from `high`, as
the document defines them is unmeasured; the bake-off's scorer does not
score the carb load or the two kinds. The research itself read pages through a
reader that relays quotations, found no Israeli source on what kitchens
change, and left the WHO sugars guideline, NOVA and the Primal version
of paleo unread, so whole food is an inference and butter under paleo
rests on the owner's ruling with a note. No dietitian and no diner has
read the definitions. Her answers and the points still open, each with the
default the code follows until she answers, are `docs/DIET_PROFILES.md`
section 16.

### D65 — The owner's cloud answers: nothing deploys without her

*(The owner's answers of 2026-12-23. Amends D60. Nothing is deployed.)*

**Why.** Her rule for anything that costs money or goes to the cloud is that
it happens only with her permission each time. D60's point 7 deployed the
backend by itself after every green run on `main`.

**What was decided.**

1. **A deploy starts by hand and waits for her approval.**
   `deploy.yml` has one trigger, `workflow_dispatch`; it runs for the
   repository's owner only, refuses when CI has not passed on that exact
   commit, and refuses when the `production` environment has no required
   reviewer. Google enforces the same: the identity provider accepts only a
   token that names that environment, which GitHub issues after the approval.
   So a merge to `main` can never reach the cloud.

2. **One limit of $10 a month, and the model stops at $7 of it.** D60's
   budget and D64's model cap were $10 each, so a bad month could reach $20.
   `FACTS_MONTHLY_BUDGET_USD` is 7 by default, and `deploy_service.sh`
   refuses more. When the model stops, cached menus, the map and the keto
   check go on; at $10 the kill switch closes the server. The sum holds by
   itself only when Google bills the model in the same project; another
   company's bill needs the Google budget lowered to $3
   (`docs/DEPLOY_CLOUD_RUN.md` section 18). Google reports costs hours late,
   so $10 can still be passed by a little.

3. **The web app is on Google Firebase Hosting, not Cloudflare Pages**, in a
   Google project of its own with **no billing account**. One company and one
   sign-in to look after; and since the project has no card, no visit and no
   attack can produce a bill: past 10 GB sent in a month (roughly 2,000 first
   visits, an estimate from a local build) the site stops until the next
   month. It is not in the server's project, which has a card: the kill
   switch there does not cover hosting. `web_headers.py` now writes
   `firebase.json`; the policy and the other headers are D60's, unchanged.
   `deploy.yml` deploys the server, the web app or both, one approval each.
   The cost of this choice: Cloudflare has no traffic limit, so a popular
   web app would have to move back or take a card.

**Rejected.** Keeping the automatic run behind the reviewer alone: every
merge would then ask her for an approval, and one careless click is a deploy.

**Not verified.** No run has reached GitHub's button (it appears once the
file is on `main`) or Google. The web app's own project does not exist yet;
how `firebase-tools` signs in with the workflow's keyless token, and whether
`roles/firebasehosting.admin` is enough for it, are read from the documents.

### D66 — The app is called Komeet

*(The owner's decision of 2026-12-23. Issue #844.)*

**Why.** The app serves 13 dietary preferences, most of them not keto, and the
name is hardest to change after people arrive.

**What changed.** Every place a person meets the name says Komeet: both ARB
files, the web title, manifest and splash, the iOS and Android labels and
permission texts, the server's pages, and the robot that reads restaurant
websites (`KomeetBot`, robots.txt token `komeetbot`). In Hebrew text the name
is written in Latin letters, and a one-letter prefix joins it with a hyphen
("ב-Komeet"); a test pins it. This replaces #616's Hebrew spelling.

**What keeps the old name,** because nobody sees it: the repository, the Dart
package `ketoclub`, class names such as `KetoClubApp`, the `KETOCLUB_*`
settings, the `X-KetoClub-*` headers, the Hive boxes and stored ids, and the
cloud resource names. Older decisions and documents say KetoClub and mean this
app.

**Not decided.** The logo and the loading animation (#846). The iOS and Android
app ids (`club.keto.app`) and the store product ids, which must be settled
before the first store release. No trademark or web-address check was made.

---

## 15. Testing strategy

The pyramid, the coverage gate, and the CI wiring are defined in §18.4 and §18.5.
This section lists what each part of the system must be tested for.

- **Adapters:** one checked-in real JSON fixture per platform in `test/fixtures/`,
  and a mapper test that pins category count, dish count, price conversion, and
  option flattening. The mapper is pure, so it is tested with no HTTP at all; the
  adapter is tested with a fake `http.Client` for status handling only. Re-record
  the fixture when the platform changes; the test failing is the alarm.
- **Website source (D19):** the locator, JSON-LD mapper and page-text reader
  against synthetic HTML fixtures (`test/fixtures/website/`: JSON-LD, a
  `/menu` link, a Hebrew `תפריט` link, a PDF link, none, and both price
  layouts) with no HTTP; `robots.txt` matching; both fetchers over a fake
  `http.Client`; the adapter over a scripted fetcher, including the PDF's
  one vision call and the reversed-Hebrew guard. The backend route's hygiene
  rules are Python tests (`backend/tests/test_website_*.py`).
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
- **The golden parity corpus (D25):** `tool/golden` builds 12 JSON documents by
  running the real Dart code (vocabulary, normaliser, fingerprint, rules,
  heuristic, text menu, website locator, the platform mappers, Wolt venues,
  dish kind, score; the prompt and parser documents went with D34, and the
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
  `test_text_menu_route.py`, `test_analysis_cache.py`).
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
    Still owed: a real restaurant site fetched, on the web build and a phone.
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
| A restaurant's own website | **Shipped (D19, issue #181).** `WebsiteMenuAdapter` over a `WebsiteFetcher` (the backend's `/v1/website/fetch` on web, direct on phones); page text through `TextMenuSource`, a PDF through `ScannedMenuClassifier` (since D32: "Reading PDF menus is not available yet."; since D33 the backend's `/v1/website-menu` reads a PDF menu with the scan reader and classifies it under `website`) | `Menu` model, the text classifiers, the vision prompt |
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
  Wolt's JSON touches `wolt_menu_mapper.dart`.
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
