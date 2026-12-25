# CLAUDE.md

Guidance for anyone, person or agent, who works in this repository. It holds
what every task needs. Rules that belong to one area are in a `CLAUDE.md`
beside that area, listed under "Where to look for more".

## What the app is

**Komeet** tells a diner what they can order in a restaurant. It reads the
restaurant's menu (a photo, a PDF, pasted text, a table's QR code or the
restaurant's own website), judges every dish as "order as it is", "order with a
change" or "skip", and writes the sentence to say to the waiter. Keto was the
first dietary preference. Twelve more are built and switched off.

It is one Flutter app for the web, iOS and Android, and a Python (FastAPI)
backend in `backend/`. Menus are in Hebrew. A menu in English gets no verdicts
yet (D40).

The app was called **KetoClub** until 2026-12-23 (D66). These keep the old
name, because no user sees them: the repository, the Dart package `ketoclub`,
class names such as `KetoClubApp`, the `KETOCLUB_*` settings, the `X-KetoClub-*`
headers, the stored ids and the cloud resource names. Anything a person reads
says Komeet, in Latin letters in Hebrew too.

## Where things stand

- **Nothing is deployed.** There is no cloud project yet, no store release, and
  no phone has ever run the app. The plan to the launch is GitHub epic #851.
- **A menu's verdicts** come from the backend: Keton, our own trained model,
  when the server has it, or else the server's rule engine. With no backend, no
  network or no consent, the rule engine on the device answers.
- **The map** of restaurants is the first tab. A menu joins it when a signed-in
  person names the restaurant and shares it.
- **Off by default:** Keton (`CLASSIFIER_ENGINE`), the other preferences
  (`KETOCLUB_DIET_PREFERENCES`, and `FACTS_ENGINE` on the server), the count of new
  menus with its pass (`MENU_PASS` on the server, D105), hard photos copied by a paid
  model (`KETOCLUB_PHOTOS_PROVIDER`, and `FACTS_ENGINE` on the server, D107), Premium
  (`KETOCLUB_PREMIUM`) and sync between devices (`KETOCLUB_HISTORY_SYNC`, and
  `HISTORY_SYNC` on the server).
- `docs/STATUS.md` lists what is not built and what nobody has verified. Read it
  before you report that something works.

## Rules that prevent real damage

**Money and the cloud**

- Nothing is deployed, uploaded, bought or switched on in a cloud service
  without the owner's explicit yes, each time, with the cost and the maximum
  stated first. An issue, a plan or an earlier yes is not permission. `deploy.yml`
  starts by hand only and waits for her approval (D65).
- The same holds for every request to a paid model, in a test or a trial too.
- Everything, the paid model included, shares one limit of $10 a month (D60,
  D65). Do not raise a cap or add a service that costs money.

**What never enters git.** The repository is public.

- The name of the person who runs Komeet. The legal pages take it from
  `KETOCLUB_OPERATOR_NAME` at build time (D102).
- Secrets: `.env` files, tokens, keys, Firebase config files. The app reads its
  settings from `--dart-define`; the server reads its own from the environment.
- The Keton bundle (`model.onnx`, `tokenizer.json`, `model_card.json`). Only
  `backend/bundle/` is ignored, so check `git status` if you keep one elsewhere.
- A menu recorded from a real platform or restaurant, menu photos, training data
  or the list of restaurants for the map. Every fixture is invented.
- Personal details of the owner or of anyone else.

**What the app and the server do not do**

- Nothing reads Wolt or 10bis, on the device or the server, and no platform
  photo is shown (D39, D61). A link to either opens a page that says so. Do not
  add an adapter, a route, a proxy, a search or an upload for them.
- The app calls no model provider, and no file under `lib/` may even name Gemini,
  comments and translations included (D32). On the server only
  `backend/app/facts_model/` may name one, and it is off (D64). Tests check both.
- The server never trusts an uploaded analysis. It stores the one it made itself
  (D55).
- A wrong "order as it is" is the worst mistake the app can make. When in doubt,
  the answer is a change or "not read". A dish that was not read is shown as
  such, never dropped.

**Privacy**

- The install id leaves the device with a dish confirmation only, so that one
  install counts once. No other route reads it. Never store it or log it (D24,
  D74).
- No log line and no stored record holds an IP address, an install id, a token
  or an email. One exception: a message in the contact form holds the reply
  address its writer typed. It is in the web app's own project, never on the
  server (D102). A Firebase uid is in no log line and no answer. Only a
  contributor's profile and contributions, and the copy that sync keeps, hold it.
- What a person read, liked or noted stays on their device (D45). One exception, off
  by default: a signed-in person may switch on sync of what they liked, marked and
  noted (D104). The opened menus, the preferences and the position never leave.
- A route refuses an `Authorization` header unless it needs one. The routes that
  read it are `/v1/me` and the routes under it, `/v1/admin/*`, an upload to `/v1/menus`,
  sending or listing one's own `/v1/suggestions`, and `/v1/reports`. With `MENU_PASS` on,
  `/v1/facts` reads it too, and only for a menu that is new to the server (D105). A
  test holds the list.

**Limits and settings (D74)**

- The server has five limits: requests per address, the paid model's money, what
  people write to the store, wrong admin passwords, and the pace of asking one
  outside site. Do not add a sixth, and never one that counts an install id: a
  caller can make one up. The count of new menus for each account (D105) is a part of
  the product and not one of the five.
- It has at most 30 settings, all in `backend/.env.example`. Any other number is a
  constant beside the code that uses it.

**Data and versions**

- The backend stores data only through its store interfaces, each with an SQL
  and a Firestore version and one shared test suite (D47).
- The menu rules exist twice, in Dart and in Python, and **Dart is the source
  of truth**. After a change to the keto vocabulary, the text normaliser, the
  rules or the pasted-text reader, run the golden steps below. For the diet rules
  (D64) Python is the source of truth. The website reader exists in Python only
  (D73).
- `MenuAnalysed.currentSchemaVersion` and the server's `ANALYSIS_SCHEMA_VERSION`
  are the same number. A new field on `Menu` or `Dish` never needs a new
  version. Raising it throws away every stored analysis (D22, D25).

## Commands

Flutter **3.50.3** (Dart 3.14.3), pinned in `.github/workflows/ci.yml` (and `ios.yml`, `deploy.yml`) and
`pubspec.yaml`. Change both in one commit. The backend uses `uv`.

```bash
tool/check.sh                       # the app's gate: format, analyze, tests, 80% coverage
backend/check.sh                    # the backend's gate: ruff, mypy, pytest, 80% coverage
deploy/cloud-run/check.sh           # the deploy scripts, against a stand-in gcloud
deploy/firebase-hosting/check.sh    # the web hosting scripts
```

Run the gates for what you changed before you push. CI runs the same ones. An
info-level lint fails the build, in `test/` and `integration_test/` too: 80
columns and a doc comment on every public member.

The golden steps, after a change to the Dart rules:

```bash
flutter test --dart-define=UPDATE_GOLDEN=true test/golden
cp backend/tests/fixtures/golden/vocabulary.json backend/app/keto/vocabulary.json
(cd backend && uv run python tools/word_bank_seed.py)   # add each word it prints to the word bank
backend/check.sh
```

To run the app with a local backend (`docs/RUNNING.md` has the full guide):

```bash
(cd backend && cp .env.example .env && uv sync && uv run uvicorn app.main:app --reload --port 8000)
flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000
```

The backend is an accelerator and never a dependency. With no
`KETOCLUB_BACKEND_URL` the app must still work, with the device's own rules.

When several agents share one worktree, run tests one at a time:
`flock /tmp/ketoclub.lock -c 'flutter test'`.

## Layout

| Folder | What is in it |
|---|---|
| `lib/` | The app, in layers: `models`, `utils`, `services`, `state`, `widgets`, `screens`. `di.dart` alone constructs the services |
| `test/`, `integration_test/flows/` | Unit, widget and architecture tests, and whole user journeys |
| `backend/app/` | `routers`, `services`, `store`, `keto` (the port of the Dart rules), `model` (Keton), `reading` (photos and PDFs), `website`, `facts` and `facts_model` (the diets), `moderation`, `accounts`, `seed` |
| `backend/tools/` | Scripts a person runs: measuring, fetching the model, filling the map |
| `web/` | The page the web build starts from. Everything in it is published |
| `deploy/`, `.github/workflows/` | The scripts for Cloud Run and Firebase Hosting, CI, and the deploy started by hand |
| `tool/` | The gate, the golden export and the CI shards |
| `ml/` | Keton's training code. Git ignores the folder; `.gitignore` admits files one by one |
| `docs/` | The guides, the research and the decisions |

For the web page: no inline script, style or event handler in
`web/index.html`, because the security policy forbids them (D60). A new outside
address that the web build talks to must be added to
`deploy/firebase-hosting/web_headers.py`, or the browser blocks it.

## Working here

- Write a decision down when it changes how the app works: a new file in
  `docs/decisions/` and a row in `architecture.md` section 14, which says how.
- When a change makes a document wrong, correct it in the same pull request.
- Work on a branch and open a pull request. `PR_CONVENTIONS.md`,
  `ISSUE_CONVENTIONS.md` and `MILESTONE_CONVENTIONS.md` say how.
- Documents in this repository are written in plain English.

## Where to look for more

| For | Read |
|---|---|
| Code in `lib/` | `lib/CLAUDE.md` |
| Tests | `test/CLAUDE.md`, `integration_test/CLAUDE.md` |
| The backend | `backend/CLAUDE.md`, then `backend/README.md` for its routes and settings |
| Keton, the model | `backend/app/model/CLAUDE.md`, `docs/MODEL_RELEASE.md`, `docs/KETON_EVAL.md` |
| Reading photos and PDFs | `backend/app/reading/CLAUDE.md` |
| The important decisions on one page | `DECISIONS.md` |
| Why something is as it is | `docs/decisions/`, indexed in `architecture.md` section 14. "D25" in a comment is `docs/decisions/D25.md` |
| The design in full | `architecture.md`. Where it and this file disagree, it wins; a later decision wins over both |
| What is unbuilt or unverified | `docs/STATUS.md` |
| The diets | `docs/DIET_PROFILES.md`, `docs/DIET_APP_PLAN.md` |
| Security, deploying, releasing | `docs/SECURITY.md`, `docs/DEPLOY_CLOUD_RUN.md`, `docs/DEPLOY_WEB.md`, `docs/RELEASE.md` |

`HANDOFF.md`, `backend_plan.md`, `phase2_plan.md` and the `m15_`, `m16_` and
research files are history. Check them against the
code before you rely on them.
