# Komeet: project status and handoff

Written 2026-12-24 (18:00 Israel time) from `main` at `36d0bee`, the open GitHub issues
and that day's work sessions. It is a snapshot. Where it disagrees with `CLAUDE.md`,
`docs/STATUS.md` or a later decision in `docs/decisions/`, they win.

## 1. Executive Summary

- **What it is.** Komeet (called KetoClub until 2026-12-23, and still in the code) tells a
  diner what to order in a restaurant. It reads a Hebrew menu, marks each dish "order as it
  is", "order with a change" or "skip", and writes the sentence for the waiter.
- **What it is made of.** One Flutter app (web, iOS, Android) and an optional FastAPI
  backend. With no backend, the app still judges pasted menus for keto on the device.
- **State.** The code for the web launch is on `main`, and CI passed on `36d0bee`.
  **Nothing is deployed, and no phone has ever run the app.**
- **Milestone.** The first upload to the cloud (#837), part of the launch epic #851. It goes
  up with all 13 dietary preferences, read by Claude Haiku 5.5, and without Keton (D95).
- **What blocks it.** Steps that only the owner can do: the accounts and the setup script,
  one paid check of Haiku (about $0.034, at most $0.265), four lines of legal text, and a
  yes to the deploy.

## 2. What Has Been Done So Far

### Completed work

| When (2026) | What |
|---|---|
| Sep | App core, rule engine, waiter card, saved menus, Hebrew and English. First backend. Scan tab: photo, PDF, paste, QR code, website |
| Oct | One menu store and one analysis on the server, with the device as fallback (D25). Desktop web layout and a UX pass. An allergen version ("Banto") was explored in October and is not in today's app |
| Nov to 12 Dec | Keton, our own trained dish classifier, served by the backend (D31, D43). Gemini removed (D32). Photos read by Tesseract with no paid model (D33) |
| 12 to 17 Dec | Restaurant map as the first tab (D44, D48), Firestore store (D47), Google sign-in (D50), review queue (D57), website seeding tool (D49), ten security controls (D52), tips page and Premium groundwork (D51, D53), $10 cost cap (#670) |
| 22 to 23 Dec | Thirteen preferences from one reading of "dish facts" (D64). 45 defects fixed (#805). Name and logo changed to Komeet (D66, D79). Everything merged to `main` (#852). One-command cloud setup and an approved-only deploy (#863, D65, D71) |
| 24 Dec | Haiku 5.5 passed the dish check: 93.0% right on 171 new dishes, 0 dangerous mistakes (D93). Food and sauce rules (D96, D98). Name search on the whole map (D101). Legal texts and contact form (D102). Report a wrong dish (D103). Built and **off**: sync between devices (D104), free taste and pass (D105). Photo fix for lost dishes (D106, #917) |

Generated assets: the logo and icons (`assets/icon/`, `assets/splash/`, `web/icons/`, made by
`tool/generate_brand_assets.cjs`), subset fonts (`assets/fonts/`, `tool/subset_fonts.py`), the
golden files (`backend/tests/fixtures/golden/`, `tool/golden/`) and the legal texts
(`assets/legal/`).

### Key decisions, and why

The short list. [`DECISIONS.md`](DECISIONS.md) sums up all the important ones by subject, and
`docs/decisions/` is the full record, one file each.

| Decision | Why | Rejected, or the cost |
|---|---|---|
| The backend is optional; device rules are the fallback (D25) | The app must work with no network | The keto rules exist twice, in Dart and Python. Dart is the source; golden files keep them equal |
| No Wolt or 10bis data (D39, D61) | Their terms | Fewer menus. Restaurants come from their own sites, scans and people |
| Read a dish into neutral facts once, then apply a rule per preference (D64) | One paid reading serves all 13 preferences | Asking the model for each preference: more cost, answers that disagree |
| Claude Haiku 5.5 reads the facts (D93) | The cheapest model that passed the bar of 92% and 0 dangerous | The Gemini Flash-Lite models scored 67% to 80%. Gemini Helium cost over ten times more and made dangerous mistakes |
| Haiku directly from Anthropic, not through Google (D95) | The Google project can stay on its free trial | A second bill, with its own $5 limit |
| Keton stays out of the first upload (D95) | Haiku answers keto too (D82), and Keton's file is 563 MB | Keton's code stays. Which engine is deleted is open (D85) |
| $10 a month for everything, one server instance, a kill switch (D60, D65, D71) | Budget is the first priority | Not a hard ceiling: about $12.50 in a bad month, more under attack |
| Every deploy and every paid run needs the owner's yes (D65) | Same | Slower; no automatic deploys |
| Web first, Google sign-in only (D83, D70) | No store fees or review | iOS and Android wait |
| New menus will cost money; the map stays free (D97) | Only the paid reading costs us | A fully free app, and a one-time lifetime payment |
| When in doubt: ask, or "not read" (D90, D91) | A wrong "order as it is" is the worst mistake | More dishes marked "ask" |

## 3. Where to Find Everything (Codebase & Asset Map)

```text
.
├── CLAUDE.md                 rules and commands; read first (lib/, test/, backend/ have their own)
├── DECISIONS.md              the important decisions, by subject
├── architecture.md           full design; section 14 indexes every decision
├── lib/                      the Flutter app
│   ├── main.dart, app.dart   entry point, routes and theme
│   ├── di.dart               builds every service; reads the KETOCLUB_* build settings
│   ├── models/ utils/        data types; pure rules (classification_rules, diet_rules, constants)
│   ├── services/ state/      I/O behind interfaces; the controllers (menu_controller.dart is the main one)
│   ├── screens/ widgets/     the UI
│   └── l10n/                 app_en.arb and app_he.arb: every text people read
├── test/  integration_test/flows/   unit, widget and architecture tests; whole user journeys
├── backend/
│   ├── app/main.py           entry point (create_app)
│   ├── app/config.py         every setting, documented in backend/.env.example
│   ├── app/routers/          the HTTP routes
│   ├── app/services/         classify.py picks the engine; facts*.py call the paid model
│   ├── app/facts/            rules of the 13 preferences (Python is the source)
│   ├── app/facts_model/      prompt.md, prices.json, provider calls: the only place that names a provider
│   ├── app/keto/             port of the Dart keto rules
│   ├── app/model/            Keton
│   ├── app/reading/          photos (Tesseract) and PDFs
│   ├── app/store/            SQL and Firestore behind one interface
│   ├── tools/                scripts a person runs
│   └── tests/                pytest, with the golden fixtures
├── deploy/                   cloud_setup.sh, cloud-run/ (server, cost cap), firebase-hosting/ (web)
├── .github/workflows/        ci.yml, ios.yml, deploy.yml (by hand, with approval)
├── assets/  web/             fonts, icons, legal texts; the web page shell
├── tool/                     check.sh, golden export, CI shards
├── ml/                       Keton's training code
└── docs/                     guides, research, decisions/, STATUS.md
```

**Not in git, on purpose** (the repository is public): the Keton bundle, real menus, labelled
dishes, menu photos, the 42 approved launch restaurants, secrets and the operator's name. The
labelled dishes and check results are in the owner's private project folder, under
`all-diets/`. The restaurants are on the owner's computer.

### Settings

| Where | What |
|---|---|
| `backend/.env.example` | Every server setting. Copy it to `backend/.env` |
| `--dart-define=KETOCLUB_*` | App settings, read in `lib/di.dart`. Listed in `docs/DEPLOY_WEB.md`, section 1 |
| `deploy/cloud-run/config.sh` | Cloud limits: instances, budget, region |
| GitHub variables and secrets | Deploy settings. `docs/DEPLOY_CLOUD_RUN.md`, section 17 |

| Feature | Switch, all off by default |
|---|---|
| The 13 preferences | App `KETOCLUB_DIET_PREFERENCES`, `KETOCLUB_FACTS_PROVIDER`; server `FACTS_ENGINE`, `FACTS_MODEL` |
| Hard photos copied by a paid model (D107) | App `KETOCLUB_PHOTOS_PROVIDER`; server `FACTS_ENGINE`, `FACTS_MODEL` |
| Keton | `CLASSIFIER_ENGINE` |
| Sync between devices | `KETOCLUB_HISTORY_SYNC`, `HISTORY_SYNC` |
| Free taste and pass | `MENU_PASS` |
| Premium | `KETOCLUB_PREMIUM` |

### Outside services

| Service | Used for | State |
|---|---|---|
| Anthropic API (`claude-haiku-5-5`) | Dish facts | Never called from this code |
| Google Cloud Run, Firestore, Secret Manager | The server and its data | Not created |
| Firebase Hosting, Auth, App Check | The web app, sign-in, abuse checks | Not created |
| OpenStreetMap tiles (CARTO as a spare) | The map's pictures | In use locally; CARTO's key not requested |
| Photon | Street and restaurant search | In use locally |
| Tesseract 5 | Reading photos | Installed on the server's image |

### Commands

You need Flutter 3.50.3, Python 3.12 or newer and `uv`. `docs/RUNNING.md` is the full guide.

```bash
# Run the app alone, then with a local server
flutter pub get
flutter run -d chrome
(cd backend && cp .env.example .env && uv sync && uv run uvicorn app.main:app --reload --port 8000)
curl http://localhost:8000/v1/health
flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000

# Read photos locally (needs Tesseract 5 and TESSERACT_CMD in backend/.env)
(cd backend && uv run python tools/fetch_tessdata.py)

# Test: the same gates as CI
tool/check.sh
backend/check.sh
deploy/cloud-run/check.sh
deploy/firebase-hosting/check.sh

# Build
flutter build web --release
flutter build apk --debug

# After changing the Dart keto rules
flutter test --dart-define=UPDATE_GOLDEN=true test/golden
cp backend/tests/fixtures/golden/vocabulary.json backend/app/keto/vocabulary.json
(cd backend && uv run python tools/word_bank_seed.py)

# Price the Haiku check. Sends nothing with --dry-run; without it, it spends money
(cd backend && uv run python tools/facts_server_check.py --dishes <file> \
  --model claude-haiku-5-5 --cache --batch-dishes 10 --dry-run)
```

Deploys: GitHub → **Actions** → **Deploy** → **Run workflow**, then the owner's approval.

## 4. Remaining Tasks & Next Steps

The priorities are a proposal, in the order of `docs/LAUNCH_SETUP.md` and epic #851.
**Tasks marked $ need the owner's yes, with the cost and the maximum stated first.**

### P0: until the site is online

- [ ] **Owner's setup** (#666, #837; steps 1 to 8 of `docs/LAUNCH_SETUP.md`): accounts, the
      setup script, sign-in, App Check, the operator password, the Anthropic key.
      *Touches:* no code. *Needs:* a card at Google; do not press "Upgrade".
- [ ] **$ The last Haiku check** (#836): 177 new dishes through the server's own code.
      A ready script (`haiku-check.sh`) was sent to the owner on 2026-12-24 and has not been
      run. Run it once only. It passes at 92% right with 0 dangerous.
      *Needs:* the Anthropic key.
- [ ] **Record the result.** If it passes, set `FACTS_BATCH_DISHES = 10` and
      `FACTS_CACHE_INSTRUCTIONS = True`, as they were in the check.
      *Touches:* `backend/app/services/facts_extract.py`, D93, D99, `docs/STATUS.md`.
      If it fails, stop: the owner chooses between waiting and going up with keto only.
- [ ] **Legal texts** (#659, PR #914): the owner approves the four lines added after the
      approval, #914 is merged, and `[date]` is filled in. The web build stops until then.
      *Touches:* `assets/legal/*.md`.
- [ ] **$ First upload** (#837, #842): the four preference settings, deploy the server, test
      the kill switch, deploy the web app. *Touches:* GitHub variables and
      section 9 of `docs/DEPLOY_CLOUD_RUN.md` for what was found.
      *Needs:* everything above. Never use an image older than #880: photos failed on one CPU.

### P1: before inviting people

- [ ] **Walk the real site on real phones**, Safari included. *Touches:* the list in
      `docs/RELEASE.md`, section 1. *Needs:* the upload.
- [ ] **Put the 42 approved restaurants on the map** (#674, #646).
      *Touches:* `backend/tools/seed_from_websites.py approve`. *Needs:* the live server and
      the folder on the owner's computer.
- [ ] **$ Read those restaurants for all preferences** (#840), then make the map file again.
      *Touches:* `backend/tools/read_map_facts.py`, `backend/tools/export_map_file.py`.
- [ ] **Measure the hosted server** (#838): wake time, long menus.
      *Touches:* `docs/DEPLOY_CLOUD_RUN.md`.
- [ ] **Better photo reading** (#850): send hard photos to Gemini 3.1 Flash-Lite, with Tesseract as the fallback.
      *Touches:* `backend/app/reading/reader.py`, `backend/app/facts_model/photos.py`,
      `backend/app/services/facts_budget.py`. *Needs:* the owner's choice, $ a paid check,
      and a change to the approved privacy text.
- [ ] **App Check to `enforce-writes`** two weeks after the launch.
      `docs/DEPLOY_CLOUD_RUN.md`, section 15.

### P2: after the launch

- [ ] **Remove the engine that lost** (#827, #847, #849). *Touches:* `backend/app/model/`,
      `backend/app/services/classify.py`. *Needs:* the owner's choice (D85).
- [ ] **Firestore only** (#826). Ready on `claude/komeet-firestore-only`, now far behind
      `main`. *Touches:* `backend/app/store/`, `backend/app/history/`. *Needs:* the first
      upload to have served a real menu (D84).
- [ ] **English menus** (#828): 176 labelled dishes are ready. $ needs its own yes.
- [ ] **Sell a pass** (#903 is built, D97, D105). *Needs:* the list in D97, the limit of a
      pass, a way to pay, a privacy text. *Touches:* `backend/app/accounts/passes.py`,
      `deploy/cloud-run/deploy_service.sh`.
- [ ] **Turn on sync** (#658, D104). *Needs:* approved text, a try on two real devices.
      *Touches:* `deploy/firebase-hosting/build.sh`, `deploy/cloud-run/deploy_service.sh`.
- [ ] **Better restaurant search** with Overture's open data (#650).
      *Touches:* `backend/app/services/places.py`, `lib/services/place/`.
- [ ] **Community and stores:** tips and ratings (#661), profiles (#663), map filters (#654),
      Premium (#664), tip jar (#676), restaurant pages (#665), delivery mode (#542).
- [ ] **Dependency updates:** Dependabot PRs #744 to #747 and #892 to #894. #746 (SQLAlchemy)
      fails and is not needed after #826.

## 5. Known Issues, Bugs & Open Questions

### Broken or weak

| Issue | Where |
|---|---|
| **Photos lose dishes.** On 6 real photos (124 dishes) our reader found 63 and wrongly read 72 lines as dishes. Two dark, tilted photos gave nothing | `backend/app/reading/`, #850 |
| The fix for silently lost dishes was measured on drawn menus only | D106 |
| Restaurant search found 10 of 50 real names in three cities | `docs/PLACE_SEARCH_RESEARCH.md` |
| With Keton on the hosted server, dishes past 110 would keep the word rules. No effect while Keton is off | #849 |
| iPhone Safari deletes Recent, likes and notes after seven days of Safari use without a visit | Solved only by sync (#658) |
| The free web host allows about 2,000 to 2,450 first visits a month, then the site rests | `docs/DEPLOY_WEB.md`, "Room for more visitors" |

### Partly built, or placeholders

- `MENU_PASS` is not passed on by the deploy scripts, on purpose (D105), so a deploy cannot
  turn it on yet.
- The pass's limit is hardcoded as 30 menus in 30 days (`PASS_MENUS` in
  `backend/app/accounts/passes.py`). That number is a proposal.
- The owner's story on the Support page is a placeholder (`supportStory` in `lib/l10n/`).
- The app id `club.keto.app` and the store product ids are not settled for a release (D66).
- `README.md` says MIT, but there is no `LICENSE` file.
- Nicknames are not checked for abusive words (#663).
- The 42 city centres of the location picker are approximate.

### Never verified

Any phone, Safari, Firefox, real Google Cloud, Firestore or Firebase, a real sign-in, and a
paid request from this code. No person has reviewed the code, no lawyer the legal texts, and
no dietitian the food rules. `docs/STATUS.md` has the full list.

### Waiting for the owner

| Question | Recommended |
|---|---|
| Approve the four added legal lines? (PR #914) | Yes |
| Build photo reading with Haiku, switched off? (#850) | Yes. Since then compared again on 15 photos, and the owner chose Gemini 3.1 Flash-Lite (#923, D107) |
| The limit of a pass (D97) | 30 new menus a month |
| Search restaurants in Overture's file? (#650) | Yes, after the first upload |
| "Fits me" on the map keeps places with a single fitting dish. Ask for more? | Leave it |
| Draft Keton and scan texts (#558) | Approve the scan lines as they are |
| One engine on the server: which? (#827) | After the Haiku check |

## 6. Quick Resume Prompt (Context for Next Session)

```text
Komeet (repo NoaMcDa/KetoClub, main at 36d0bee or later): Flutter app + FastAPI backend that tells diners what to order. Read CLAUDE.md, then PROJECT_STATUS.md.
State: launch code merged and CI green; nothing is deployed; the goal is the first upload (#837, epic #851) with 13 preferences read by claude-haiku-5-5, without Keton (D95).
Waiting on the owner: docs/LAUNCH_SETUP.md steps 1-8, the one paid Haiku check (haiku-check.sh, at most $0.265), and approval of PR #914 plus the legal date.
Next for you: when haiku-result.tar.gz arrives, score it (pass = 92%, 0 dangerous), record it in D93/D99, and set FACTS_BATCH_DISHES=10 and FACTS_CACHE_INSTRUCTIONS=True.
Never deploy, call a paid model or commit real menus or personal details without the owner's explicit yes for that step; check open PRs and issues first, this file is a snapshot.
```
