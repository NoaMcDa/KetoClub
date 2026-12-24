# Running Komeet

How to run the Flutter app (web, iOS, Android) and the optional FastAPI
backend on your own machine. `CLAUDE.md` and `architecture.md` explain *why*
things are shaped this way; this page is only the commands.

## What you need

| Tool | Version | Why |
|---|---|---|
| Flutter | **3.50.3** (Dart 3.14.3) — pinned in `pubspec.yaml` and `.github/workflows/ci.yml` | the app |
| Chrome | any current | `flutter run -d chrome` and the flow tests |
| Python | ≥ 3.12 (`backend/pyproject.toml`) | the backend |
| [uv](https://docs.astral.sh/uv/) | any current | backend dependencies and scripts |
| Xcode / Android Studio | current | only for a phone or simulator run |

Check the Flutter version with `flutter --version`; if it differs, check out
the `3.50.3` tag in the SDK's directory or use `fvm`.

iOS-specific steps (simulator, a physical iPhone, signing, ATS for a LAN
backend) are in `docs/RUNNING_IOS.md`.

## 1. The app on its own (no backend)

With no `KETOCLUB_BACKEND_URL` the app uses only what is on the device. No model key
exists, so there is none to create or paste. No platform reads Wolt or 10bis, with or
without a backend (D61).

| Platform | A link to a menu | Finding restaurants nearby | Analysis | Scan tab (camera, photos, PDF, QR codes) |
|---|---|---|---|---|
| iOS, Android | none: only the backend reads a restaurant's website (D73) | none: the map needs a backend | the on-device rules engine (labelled "rules") | **Photos & PDF** says "Reading photographs and PDFs is not available yet…" (D32: the device has no reader; a backend reads them, D33, §2). Pasting text works. "Scan QR code" uses the camera permission to read a table's QR code: a Wolt, 10bis or restaurant-site link opens a page that says it was not read, a Tabit code says it is not supported yet, and an Instagram, Linktree or non-link code suggests photographing the menu |
| Web (Chrome) | the same as a phone: a website link shows "Websites not available" and offers pasting | none | the on-device rules engine | **Photos & PDF** says it is not available yet, as on a phone; pasting text still works. No "Scan QR code" button on web: paste the link on Explore instead |

```bash
git clone https://github.com/NoaMcDa/KetoClub.git
cd KetoClub
flutter pub get
flutter gen-l10n            # regenerates lib/l10n/generated/ (committed, but harmless)

flutter run -d chrome       # web
flutter run -d <device-id>  # phone or simulator; `flutter devices` lists ids
```

## 2. The backend

The backend serves every platform built with its URL, phones included: a
pasted or fetched website menu (`/v1/website-menu`), a scan (`/v1/scan`) and
an analysis of a menu the app already holds (`/v1/classify`). It also serves the map
and everything people share. It fetches nothing from Wolt or 10bis (D39).

**Since D32 the backend calls no Gemini and needs no Gemini key.** A text menu
is analysed by Keton or by the server's own rules engine: with
`CLASSIFIER_ENGINE=off` (the default) every text menu gets the rules engine,
and Keton runs only with `CLASSIFIER_ENGINE=keton` and a model bundle;
`backend/README.md` has the setup.

**Since D33 the backend reads scans with no tokens** (#506, #507). A PDF whose
pages carry text is read with no further setup. Photographs, and PDFs that
are only scanned pictures, need Tesseract 5, installed on the backend's
machine and named in `.env`, and its `tessdata_best` models for Hebrew and
English (#571, the owner's choice of 2026-12-16), fetched once:

```bash
# Windows: the UB Mannheim installer; then in backend/.env
TESSERACT_CMD=C:\Program Files\Tesseract-OCR\tesseract.exe
# Debian or Ubuntu
sudo apt install tesseract-ocr          # then TESSERACT_CMD=tesseract
# macOS
brew install tesseract                  # then TESSERACT_CMD=tesseract

# then, on any of them: the two models (18 MiB, checked against their
# sha256) into backend/tessdata_best, which the server reads by default
cd backend && uv run python tools/fetch_tessdata.py
```

With `TESSERACT_CMD` empty (the default) a scan of photographs answers 503
`notConfigured`, which the app shows as "Reading photographs and PDFs is not
available yet…". Without the fetched models the server says
`tesseract models=installed` at startup and reads with the models Tesseract
came with. `backend/README.md` ("`POST /v1/scan`", "Installing Tesseract")
has the details and a check.

```bash
cd backend
cp .env.example .env         # every variable has a safe default; see backend/README.md
uv sync                      # creates .venv from uv.lock
uv run uvicorn app.main:app --reload --port 8000
```

Check it: `curl http://localhost:8000/v1/health` → `{"status":"ok",…}`; with
Keton on, `model_configured` is `true` and `model_version` names the bundle
(`backend/README.md` lists every field).

Everything in `.env` has a safe default; `backend/README.md` and
`.env.example` have the full list, including the variables that govern the
D25 routes and Keton.

`backend/README.md` documents every route, error and cache.

### Where it keeps things

Komeet has one database, Google Firestore (D84). One setting,
`STORE_IN_MEMORY`, says whether a server uses it.

**On a laptop (`STORE_IN_MEMORY=true`, the default)** the server needs no cloud
and no account. It keeps everything in its own memory. **When the server stops,
all of it is lost**, and also each time `--reload` restarts it after a change in
the code. One warning at startup says so. What is lost:

- the shared menus, so the map and the restaurant pages are empty again;
- accounts, reports, suggestions and the review queue;
- the counts of dishes that worked;
- Keton's cached answers and its prediction log;
- cached dish facts, and what the paid model has cost this month. A server that
  asks a paid model starts its monthly limit again at each start, so set the
  limit at the provider too.

What the app keeps on the device is not touched.

**To keep data between restarts**, run Google's Firestore emulator beside the
server. It needs Java 21 and Node, and no account. Its data stays for as long as
the emulator runs:

```bash
npx --yes firebase-tools@15.39.0 setup:emulators:firestore     # once
java -jar ~/.cache/firebase/emulators/cloud-firestore-emulator-*.jar \
  --host=127.0.0.1 --port=8686

# in another terminal
cd backend
STORE_IN_MEMORY=false FIRESTORE_PROJECT=demo-ketoclub \
  FIRESTORE_EMULATOR_HOST=127.0.0.1:8686 \
  uv run uvicorn app.main:app --reload --port 8000
```

`FIRESTORE_EMULATOR_HOST` is read from the shell, not from `.env`. On Windows, set
the three names before the command (`$env:STORE_IN_MEMORY="false"`).

**With the real Firestore**, set `STORE_IN_MEMORY=false` and `FIRESTORE_PROJECT`,
and sign in with `gcloud auth application-default login`. The Cloud Run deploy sets
both.

**The server never changes to memory by itself.** It stops at startup, with a
message that says what to change, when:

- `STORE_IN_MEMORY` is `false` and Firestore cannot be read;
- `STORE_IN_MEMORY` is `true` on Cloud Run;
- `STORE_IN_MEMORY` is `true` and `FIRESTORE_PROJECT` is set.

**If you ran the backend before D84:** `STORE_BACKEND` and `DATABASE_URL` no longer
exist. An old `.env` still starts, with one warning that names them, so you can
delete them. The old `backend/ketoclub.db` is not read any more and can be deleted.
Nothing moves its data. `tools/prediction_stats.py` and `tools/export_map_file.py`
read Firestore or the emulator only.

The location picker's street search (D28, #449) needs no client
configuration: a build with `KETOCLUB_BACKEND_URL` asks the backend's
`POST /v1/places/search` first and Photon directly when the backend cannot
answer, and a build without it asks Photon (`photon.komoot.io`) directly, on
every platform. The backend asks Photon at most 60
times a minute for everyone together (D74). Past that, or from a backend
without the route, the app asks Photon directly.

### Run the backend with Keton

Keton is the backend's own dish classifier. It is **optional and off by
default**; without it the backend answers text menus with the rule engine.
Nothing here has been run against a hosted backend. The bundles are
published in the owner's private Hugging Face repository `keton`, one tag per
version (`backend/README.md`, "Publishing a bundle"); **the one serving is
`keton-0.5.1`** since 2026-12-10, and `keton-0.4` is the rollback
(`docs/MODEL_RELEASE.md`, section 7, has both checksums). There is no Gemini key to set
or to leave empty: since D32 no code reads one.

1. **Get the bundle.** Either use a folder that already holds `model.onnx`,
   `tokenizer.json` and `model_card.json`, or fetch it with a Hugging Face read token (the commands and the exit statuses are
   in `backend/README.md`, "Pinning and fetching the bundle"):

   ```bash
   cd backend
   # in .env: MODEL_BUNDLE_URL, MODEL_BUNDLE_TOKEN and the pin below
   uv run python tools/fetch_model_bundle.py    # prints one line, exit 0 = ready
   ```

2. **Set the pin and switch it on**, in `backend/.env`:

   ```bash
   MODEL_BUNDLE_URL=https://huggingface.co/<account>/keton/resolve/keton-0.5.1
   MODEL_BUNDLE_PATH=bundle/keton-0.5.1        # the folder from step 1
   MODEL_BUNDLE_VERSION=0.5.1                  # the card's version
   MODEL_BUNDLE_SHA256=c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f
   CLASSIFIER_ENGINE=keton
   ```

   `sha256sum model_card.json` gives the digest. A bundle that does not match
   the pin is not loaded: the server still starts and answers with the rule
   engine. Leaving both pin settings empty loads the bundle unchecked. To go
   back to the previous bundle, pin `keton-0.4` (version `0.4`, checksum
   `5902f90009a254696caa1892c3af237ff5acd897383ac20318839dbd57ec3558`) and
   restart (`docs/MODEL_RELEASE.md`, section 5).

3. **Start it and check `/v1/health`:**

   ```bash
   uv run uvicorn app.main:app --reload --port 8000
   curl 'http://localhost:8000/v1/health?wait_for_model=true'
   # {"status":"ok",...,"model_configured":true,"model_version":"0.5.1","model_loading":false}
   ```

   The server answers before the bundle is loaded (D88); `wait_for_model` waits
   for it. `model_configured: false` then means no bundle is loaded; the server log has one
   `ketoclub.model` line with the reason, never a path.

4. **Run the app against it**, as in section 3:

   ```bash
   flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000
   ```

   A menu analysed by Keton shows a "Keton 0.5.1" chip; one answered by the
   rules shows "rules". The defaults (one thread, one slot, 110 dishes at most
   per menu, a 45 s deadline) were measured on one desktop
   (`docs/KETON_BUDGET.md`; the dish cap, D59: `docs/DEPLOY_CLOUD_RUN.md`
   section 14); the model's release process is
   `docs/MODEL_RELEASE.md`.

## 3. The app talking to the backend

The backend URL is compiled in with a `--dart-define`; there is no in-app
setting for it. Every platform reads it.

```bash
# web, backend on the same machine
flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000

# a phone: the backend must listen beyond localhost, answer to its LAN address
# (ALLOWED_HOSTS, #271; add 10.0.2.2 for the Android emulator) and the phone
# must reach it
cd backend && ALLOWED_HOSTS='localhost,127.0.0.1,[::1],<lan-ip>'   uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
flutter run -d <device-id> --dart-define=KETOCLUB_BACKEND_URL=http://<lan-ip>:8000
```

On a phone with the define, dish text and scan pages go to the backend first. An iOS device on a plain `http://` LAN address needs
the ATS exception in `docs/RUNNING_IOS.md`. Nothing is sent to the analysis
routes without the AI-analysis consent (Settings, on by default): without it
the app reads and classifies on the device exactly as it does with no
backend. If the backend cannot analyse a text menu, the device's rules engine
answers and the banner says why; a scan has no such fallback on the device
(the backend reads it and, since D33, its own rules engine can answer it).

Then in the app: **analysis on Komeet's server is on by default** (D16). Settings →
**What leaves this device** says what is sent and has the switch. An install that turned
it off keeps it off.

To try it, paste a menu in the Scan tab, or put a restaurant's website address into
Explore's field.

### Builds

```bash
flutter build web --release      # build/web — serve with any static server
flutter build apk --debug        # build/app/outputs/flutter-apk/app-debug.apk
flutter build ios --no-codesign  # needs Xcode
```

Add the same `--dart-define=KETOCLUB_BACKEND_URL=…` to a build that should
talk to a backend — any platform, since D25.

`--dart-define=KETOCLUB_DIET_PREFERENCES=true` turns on the choice of dietary
preferences (D64, `docs/DIET_APP_PLAN.md`): the question on a fresh install,
`/preferences` and Settings' "My preferences" card. It is off by default and
must stay off in a release until the menu and the map follow the choice.
With it, `--dart-define=KETOCLUB_FACTS_PROVIDER=<company>` names the company
whose model reads the dishes (the `company` of the server's `FACTS_MODEL` in
`backend/app/facts_model/prices.json`): the privacy text and the terms say
it, and with none, or another than the server's, no dish is read (#812). A
named company also answers keto chosen alone from the facts (D82), so every new
menu is then a paid read.

A **release** build (`--release`) takes a public backend only over
`https://` (#171): `http://` to a public host is treated as no backend at
all, so the app answers on the device. `http://` to the device's own
network (`localhost`, a private or link-local address such as
`192.168.1.20` or the emulator's `10.0.2.2`, a `.local` or dotless name)
works in every build, and debug and profile builds take `http://`
anywhere (`backendBaseUrl` in `lib/di.dart`).

### A hosted backend (#171)

The backend runs anywhere as one container image, `backend/Dockerfile`:
`backend/README.md`, "The container image", says how to build it (with or
without the Keton bundle, which the build fetches and verifies) and run it.
Hosting starts on Google Cloud Run with Firestore in me-west1, and
`docs/DEPLOY_CLOUD_RUN.md` is the step-by-step guide, cost cap included (at
most one instance, a budget with alerts and a kill switch, #666). Nothing is
deployed yet. A hosted backend's address is `https://…`; build the app with
`--dart-define=KETOCLUB_BACKEND_URL=<that address>`. A web build served from
its own origin also needs that origin in the backend's `CORS_ORIGIN_REGEX`
(`CORS_ORIGIN_REGEX='^https://…$' deploy/cloud-run/deploy_service.sh`).

### Web shell: path URLs, splash and tab titles (issue #226)

The web build uses **path URLs**: a shared link reads
`/venue/wolt/inventa`, not `/#/venue/wolt/inventa` (`usePathUrlStrategy()` in
`main.dart`, web only). That works only if the host answers **every unknown
path with `index.html`** (a single-page-app fallback); otherwise a reload or a
pasted deep link is a 404.

- `flutter run -d chrome` and `flutter drive` already do this.
- A static server must be told: `npx serve -s build/web` (the `-s` flag),
  `python3 -m http.server` does **not** (it 404s on `/venue/...`), nginx wants
  `try_files $uri /index.html;`, Firebase Hosting (ours, `docs/DEPLOY_WEB.md`) a `rewrites` entry to
  `/index.html`, Netlify/Cloudflare Pages a `/* /index.html 200` rule. The
  `<base href>` must match the path the app is served from
  (`--base-href /sub/` for a sub-path). Hosting itself is issue #109.
- **A website menu's address holds the site's own address** (issue #635):
  the address bar shows `/venue/website/https://cafe.co.il/menu?lang=he`,
  so the fallback must also cover a path whose last segment has a dot
  (`/venue/website/https://example.com`); a server that merges the double
  slash is forgiven (the app reads `https:/` too). A server that answers a dotted last segment as a missing
  file (as the round's test server does) gives its own 404 for a site
  address that ends in its host; rewrite every `/venue/...` path to
  `index.html` before looking for a file.

Two more web-only touches, checked by hand because no test drives a browser:

- **Loading splash.** `web/index.html` paints the comet's landing (D79) and
  the app name on the `--bg`
  cream (dark `--bg` under a dark system theme) straight away and removes it
  on Flutter's `flutter-first-frame` event. Manual check: open DevTools
  Network, throttle to "Slow 3G", hard-reload; the name shows while
  `canvaskit` downloads, then the app replaces it and
  `document.getElementById('splash')` is `null`.
- **Tab titles.** The tab reads "Explore · Komeet", "Settings · Komeet",
  "<venue name> · Komeet" and so on (`documentTitle`, `RouteTitle`);
  the venue's name appears once its menu has loaded. Manual check: open two
  tabs on different screens and confirm they are distinguishable, and that
  Back restores the earlier title.

`web/manifest.json`'s `background_color` and `theme_color` are the light
`--bg` (`#FAF7F0`), pinned against `AppTokens.lightBg` by
`test/web_shell_test.dart`; it no longer locks the orientation.

## 4. Tests and the gate

```bash
tool/check.sh          # everything CI runs for the app: format, analyze, tests, 80 % coverage
backend/check.sh       # everything CI runs for the backend: ruff, mypy, pytest, coverage
```

Pieces, when you want one thing:

```bash
dart format --set-exit-if-changed lib test integration_test test_driver
flutter analyze --fatal-infos --fatal-warnings    # an info-level lint fails CI
flutter test                                      # unit, widget, architecture
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/flows/menu_display_flow_test.dart -d chrome   # one flow test
tool/flow_shard.sh 0 4    # writes the entry CI drives for shard 0 of 4 (#453)
cd backend && uv run pytest
```

`test/` and `integration_test/` are held to the same lints as `lib/`
(80 columns, `public_member_api_docs`).

## 5. Things that need a real network path

The CI runners and the cloud sandbox cannot reach most restaurants'
websites, and every checked-in fixture menu is invented. A real menu is never
committed.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| "These results are based on keywords only" | no backend URL compiled in, or a backend with `CLASSIFIER_ENGINE=off` or no Keton bundle; the rules engine answers | expected without Keton; `backend/README.md` for Keton |
| "Showing rule-based results" after a wait | the backend was unreachable, timed out or was rate-limited, so the device's rules engine answered | `curl /v1/health`; read the backend log |
| A Wolt or 10bis link opens a page that says it was not read | no platform reads them (D61) | paste the menu's text, or photograph it |
| A website link says "Websites not available" | no backend configured | run §2 and add the `--dart-define` (§3) |
| Scan tab: "Reading photographs and PDFs is not available yet…" | no backend URL compiled in (the device has no reader, D32), or a backend with no `TESSERACT_CMD` sent a photograph (D33) | run §2 with Tesseract and add the `--dart-define` (§3); or paste the menu text |
| Website link: "The menu on {site} is a PDF, which only Komeet's server can read…" | the site's menu is only a PDF, and either the build has no backend or the server could not read it (a PDF with no text layer on a server with no Tesseract; D33, D34) | add a backend (§2, §3) with Tesseract, or paste the menu text |
| A scanned menu misses dishes or lists odd lines | the server read the page with Tesseract, which misreads dense posters, wall boards and small print (D33) | photograph one column at a time, straight on; or paste the text |
| `flutter analyze` fails on an info | intended — CI runs `--fatal-infos` | fix the lint |
| Location button does nothing on web | browser Geolocation needs `https://` or `localhost` | use `localhost`, not a LAN IP, for the web build |
