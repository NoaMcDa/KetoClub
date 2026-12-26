# Release checklist

What a release verifies by hand: CI, the backend smoke test, real fixtures,
the two release builds, a security review, and a walk of the core flows on
real devices. The web is released first, the stores later. This is a
checklist, not a design document; see
`architecture.md` for the design and `docs/STATUS.md` for what is still
unfinished.

The model check used to be `tool/measure_model_latency.dart` against
OpenRouter, then a Gemini smoke curl and a phone with its own Gemini key
(D17). All of them are gone: Komeet calls no language model (D32, D34).
The one model is Keton, on the backend, and a Keton bundle has its own
release runbook (`docs/MODEL_RELEASE.md`).

## 1. The web launch

The owner decided on 2026-12-23: **the web comes first** (#829), with
Google sign-in only (D70), with sharing, reports and suggestions on, and with
Premium off (#830). A web launch needs no store, no Apple membership and no
phone build. Everything about the stores waits in section 3.

### Before the first upload

- [ ] The owner has done the steps of [`LAUNCH_SETUP.md`](LAUNCH_SETUP.md) up
      to the Deploy button.
- [ ] Section 2 is done for the commit being released: CI, the backend, the
      web build and its policy, the gates, the security review.
- [ ] The variables of [`DEPLOY_WEB.md`](DEPLOY_WEB.md) section 1 are set:
      the five `KETOCLUB_FIREBASE_*` values and the App Check site key. Leave
      `KETOCLUB_APPLE_SIGN_IN` unset. `KETOCLUB_TIP_URL` is optional: without
      it there is no Support page. Set it only once the owner's story on that
      page is written; it is a placeholder today.
- [ ] The owner has approved the four texts in `assets/legal/` (#659, D102), and
      no place in square brackets is left in them. The build stops otherwise.
      `KETOCLUB_OPERATOR_NAME` is set as a repository secret.
- [ ] A message sent from `/contact` on the real site is in Firebase's console
      (`docs/DEPLOY_WEB.md` section 6). Delete it afterwards.
- [ ] CI's "Backend store on the Firestore emulator" job is green. It holds
      the whole route of a shared menu
      (`backend/tests/test_launch_route.py`), and
      `web_launch_flow_test.dart` holds the app's half.

### After it, on the real site

- [ ] Walk the route once with a real account: sign in with Google, share a
      menu, find it on the map, report it from another browser that is not
      signed in, then approve the report on `/admin` and see it leave the map.
      Another browser can go on showing it for up to 2 minutes.
- [ ] Open the site in **Safari on an iPhone** and in **Chrome on an Android
      phone**: the map, a pasted menu, a photographed page, the waiter card,
      Hebrew.
- [ ] On the iPhone, in Safari: photograph a menu, and also choose a photo that is
      already in the library. Both are read, and neither is refused as "not a photo".
- [ ] On both: tap the text box of "Paste text". The keyboard does not hide what is
      typed, and the page is back in place when it closes.
- [ ] On both: move the map with one finger and zoom with two. The page itself does
      not zoom.
- [ ] Add it to the home screen on both (iPhone: Share → Add to Home Screen.
      Android: ⋮ → Install app). It is called Komeet, has the comet icon (D79),
      opens on the map with no address bar, and keeps its Recent list.
- [ ] **Sign in from the home screen app too, on both.** Google opens a second
      window there, and nobody has tried it on a phone.
- [ ] Nothing offers Premium, and Support Komeet, if it is shown, opens the
      owner's tip page. A build for the web cannot sell Premium (D76).
- [ ] Know this about iPhones: when tracking prevention is on, as it is by default,
      Safari deletes what a site keeps on the phone after seven days of using Safari
      without touching the site
      ([MDN](https://developer.mozilla.org/docs/Web/API/Storage_API/Storage_quotas_and_eviction_criteria)).
      So a visitor who comes back after a while can find Recent, liked places and
      notes gone. Only keeping them in the account (#658) solves it.
- [ ] The two-week App Check dates are written down (section 2).

## 2. Checks for every release

### CI

- [ ] `main` is green on all required checks: `backend`, `quality`, `test`,
      `integration`, `build (web)`, `build (apk)`, `security` ("Security
      scanning", D52; see "Security review" below).
- [ ] For a store release only: the "iOS build" workflow
      (`.github/workflows/ios.yml`, which runs `flutter build ios --release
      --no-codesign`) is green on the release commit. Nothing starts it but a
      person, under Actions → iOS build → Run workflow. No merge and no web
      release waits for it.

### Backend

- [ ] `cd backend && cp .env.example .env` (if not already done). No key is
      needed. For Keton set `CLASSIFIER_ENGINE=keton` and `MODEL_BUNDLE_PATH`;
      for photographed pages install Tesseract, set `TESSERACT_CMD` and run
      `uv run python tools/fetch_tessdata.py` for the `tessdata_best`
      models (`backend/README.md`, "Installing Tesseract").
- [ ] Start it: `uv sync && uv run uvicorn app.main:app --reload --port 8000`.
- [ ] `curl -sS localhost:8000/v1/health` answers. (It no longer reports
      `llm_configured`, removed by D34.)
- [ ] Open a pasted menu or a restaurant's website through the backend and
      check the engine chip: "Keton 0.4" with Keton configured, "Rules" with
      `CLASSIFIER_ENGINE=off`. (No device reads a Wolt menu since D61.)
- [ ] `backend/check.sh` passes locally (mirrors the `backend` CI job).
- [ ] CI's "Backend image (Docker)" job is green: it builds and runs
      `backend/Dockerfile` with a stand-in bundle
      (`backend/tools/check_image_build.sh`, #540). A hosted backend runs
      that image built with the pinned bundle (`docs/DEPLOY_CLOUD_RUN.md`,
      step 4).
- [ ] Against a hosted backend: Keton's first pass has been measured on
      it (`docs/DEPLOY_CLOUD_RUN.md`, step 11, D59) after its first deploy
      and after any change to its vCPU count, the bundle or
      `KETON_MAX_DISHES`, and the numbers kept the cap (the slowest
      110-dish request at most 40 s, cold start + 45 + that at most 110 s)
      or the cap was lowered. The cap was chosen on a desktop, not on Cloud Run.
- [ ] A Keton bundle is not part of an app release: a new bundle changes
      verdicts with no app build, and is released by its own runbook,
      [`docs/MODEL_RELEASE.md`](MODEL_RELEASE.md) (naming, the gate,
      publish and pin, rollback, approval).

### The web build

- [ ] Web: built and served by **Firebase Hosting** (architecture.md D65),
      from Actions → Deploy → "web app", which runs
      `deploy/firebase-hosting/build.sh`; [`docs/DEPLOY_WEB.md`](DEPLOY_WEB.md)
      has the project's settings and variables. To build the same thing
      locally:
      ```bash
      KETOCLUB_BACKEND_URL=<host> deploy/firebase-hosting/build.sh
      ```
      It runs `flutter build web --release --csp --no-web-resources-cdn` and
      writes `build/firebase.json`: the security headers and the
      Content-Security-Policy, which name `<host>`'s origin (#707).
- [ ] Web, the policy: open a local build of the release commit
      (`docs/DEPLOY_WEB.md` section 5) in Chrome with DevTools'
      console open, and walk Explore (the map's tiles load), a menu, Scan
      (pick a photo, paste a menu) and, in a build with
      Firebase, Settings → Account and a shared menu. The console shows no
      `Content-Security-Policy` violation but the one for
      `accounts.google.com/gsi/client`, which the policy blocks on purpose
      (`docs/DEPLOY_WEB.md`, "What the policy allows"). A new violation is a
      blocked request: allow it in `web_headers.py` with a reason, or find
      out why the app makes it.

### Version

- [ ] Bump `version:` in `pubspec.yaml` (currently `1.0.0+1`, `x.y.z+build`).
      Bump both the semantic version and the build number in one commit.

### Gates

- [ ] `test/architecture/import_rules_test.dart` passes: the boundary test
      that keeps every Wolt and 10bis menu and venue address out of
      `lib/` (D61), and the retired `menu/data` path with them,
      `KETOCLUB_BACKEND_URL` inside `di.dart` only, and `gemini`,
      `googleapis.com` and `/v1/chat` out of every file under `lib/` (D32).
- [ ] `tool/check.sh` passes: format, `flutter analyze --fatal-infos
      --fatal-warnings`, the full test suite, and the 80% coverage gate.
- [ ] `backend/check.sh` passes: `ruff check`, `ruff format --check`, `mypy
      app` (strict), and `pytest --cov=app --cov-fail-under=80`.

### Security review (D52)

Before the web launch, and before every store release, with
[`docs/SECURITY.md`](SECURITY.md) open:

- [ ] The "Security scanning" CI job is green on the commit being
      released: gitleaks over the whole history, pip-audit over
      `backend/uv.lock`, osv-scanner over `pubspec.lock`. Read every
      allow-list entry added since the last release (`.gitleaks.toml`, the
      pip-audit `ignored` list in `ci.yml`, `osv-scanner.toml`) and check
      its reason still holds; delete any whose `ignoreUntil` has passed or
      whose advisory now applies.
- [ ] Rerun the audit table ("The audit of 2026-12-13"): check each row
      against the code as it is now, add a row for anything new that takes
      input from outside (a route, an upload, a sign-in, a fetch), and
      write the date of this review under the table.
- [ ] Go through "Still open": anything fixed moves to "What D52
      changes" or the audit table; anything newly known is added, with
      what it would cost to close.
- [ ] Every item in "The owner's tasks" is done or, for this release,
      knowingly left (say which in the release notes' own record).
- [ ] No open private vulnerability report is unanswered.

### App Check, two weeks after launch (D60)

The first release that goes to the public launches with the backend's
`APP_CHECK_MODE=monitor` (the default of `deploy/cloud-run/config.sh`):
every write's App Check token is counted and none is refused.

- [ ] **Launch day:** write the launch date and the review date, launch
      plus 14 days, in the operations log. Every build released carries
      App Check (`KETOCLUB_FIREBASE_APP_CHECK=true` on the phones,
      `KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY` on the web) and the operator
      token exists (`docs/DEPLOY_CLOUD_RUN.md`, step 5).
- [ ] **Every few days until the review date:** read `GET /v1/admin/metrics`
      and write down `started_at` and the four `app_check` counters
      (`docs/DEPLOY_CLOUD_RUN.md` section 15 has the command; the counters
      start again whenever the service scales to zero, so one reading is
      hours, not weeks).
- [ ] **Review date:** if the readings count at least 50 writes, `missing`
      plus `invalid` is at most 2% of them, `unavailable` is about 0 and
      no one has seen "could not confirm this is the official Komeet
      app", switch to `enforce-writes` (section 15's commit and redeploy).
      Otherwise wait a week and look again.

## 3. Later: the store releases

Nothing here is needed for the web launch. It waits for the owner's decision
to pay for the stores: Apple is $99 a year and Google Play is $25 once
(#829). Section 2 is done for these releases too.

- [ ] Sign in with Apple is on (`docs/ACCOUNTS_SETUP.md`, "Apple, later"), in
      the iPhone app at least.
- [ ] The three tips exist in both stores and one of each was bought in the
      test store (`docs/TIPS_SETUP.md`).
- [ ] App Check knows both phone apps (`docs/ACCOUNTS_SETUP.md` section 7).

### Phones with and without a backend

- [ ] On a real iPhone and a real Android phone, with no
      `KETOCLUB_BACKEND_URL` define: paste a menu and see rules verdicts,
      the engine chip reading "Rules". There is no key field in Settings
      (D32).
- [ ] With the define pointing at a reachable backend: the same menu reads
      Keton's or the server's rules verdicts, and a photographed page is read
      (D33).

### Phone builds

- [ ] Android:
      ```bash
      flutter build apk --release
      ```
      `android/app/build.gradle.kts`'s `release` block still points
      `signingConfig` at the debug config (its own comment says so). A real
      release needs a keystore the user supplies and a proper
      `signingConfig` swapped in before this build is store-ready; until
      then the command succeeds but produces a debug-signed APK.
- [ ] iOS:
      ```bash
      flutter build ipa
      ```
      Needs, supplied by the user, not in this repository: an active Apple
      Developer Program membership, a distribution certificate and
      provisioning profile for bundle id `club.keto.app`, and Xcode signed
      in to that team (the Runner target's `CODE_SIGN_STYLE` is
      `Automatic`, so Xcode can pick the profile once a team is set). The
      "iOS build" workflow only proves `--no-codesign` builds; it does not exercise
      signing at all.

### Komeet Premium, before it is switched on (D53)

Premium ships switched off (`KETOCLUB_PREMIUM` unset, `NullEntitlement`).
The owner decided on 2026-12-17 that it is switched on **only together
with cross-device sync (#658)**; no release before that sells it.

- [ ] Sync (#658) works on iOS, Android and the web, and the paywall no
      longer lists it as "Coming soon".
- [ ] **A one-time consult with a consumer-protection lawyer** (approved by
      the owner) on the terms of use and the paywall copy: Premium as a
      continuing deal with no fixed term (Consumer Protection Law, 13ג-13ד),
      cancel any time, a full refund in the first 14 days and a prorated
      one after, the reminder 30 to 60 days before a yearly renewal, and the
      trial's reminder before its first charge. Ask too how to honour the
      refund promise when Apple alone decides App Store refunds.
- [ ] The terms of use page carries those cancellation and refund terms,
      and the privacy policy (D102) says what a purchase sends and keeps.
- [ ] **Prices.** In App Store Connect, look for a ₪49.00 price point for
      the yearly plan. If it exists, set ₪49.00 in both stores and change
      `PremiumPlan.yearly`'s `plannedAgorot` to 4900; if not, ₪49.90 in both
      (the default). Monthly ₪9.90 in both.
- [ ] **Free trial.** A 7-day free introductory offer on the yearly
      subscription only, in both stores (`PremiumPlan.trialDays`); none on
      the monthly. Changing it means changing both stores and the code.
- [ ] **Founders' price.** Write the launch date in the operations log.
      Whoever subscribes in the first three months keeps their price for as
      long as the subscription lasts: any later price change is made with
      Apple's "preserve prices for existing subscribers" and Google Play's
      default of keeping existing subscribers on their price (no
      "legacy price migration"). Write this in the terms too.
- [ ] Grace period on in both stores, so a failed card is not a lapsed
      subscription at once.
- [ ] A store-backed `Entitlement` replaces the preview, reporting the
      subscription's next charge and trial (`PremiumSubscription`), which
      the reminders and Settings read; the build must never ship with
      `KETOCLUB_PREMIUM=preview`.
- [ ] Settings → Premium → "Manage subscription" opens the store's own
      subscriptions page on a real iPhone and a real Android phone.

## 4. Device test matrix

### Targets

| Target | How to reach it | Backend URL |
|---|---|---|
| Web, Chrome, desktop width | `flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000` | localhost, backend on the same machine |
| Web, Chrome, mobile width | Same build, DevTools device toolbar at ~390px | localhost |
| One iOS device | `flutter run -d <device> --dart-define=KETOCLUB_BACKEND_URL=http://<lan-ip>:8000` | the host machine's LAN IP; `localhost` on the phone means the phone itself |
| One Android device | Same as iOS. An Android **emulator** uses `http://10.0.2.2:8000` instead, not a real LAN IP | LAN IP for a real device, `10.0.2.2` for the emulator |

Find `<lan-ip>` with `ipconfig getifaddr en0` (macOS) or `ip addr` (Linux),
on the same network as the phone. There is no hosted backend yet (#109);
`--dart-define` is the only way to point a phone at one today. The backend answers
only the host names in `ALLOWED_HOSTS` (#271): add the LAN IP (or `10.0.2.2`)
there, or every request from the phone is 400 `invalidHost`.

### Flows to walk

| Flow | Steps | What "pass" looks like | Platforms |
|---|---|---|---|
| Paste a Wolt or 10bis link | Paste a real Wolt or 10bis venue URL into Explore's field, or scan a table QR code holding one | The page "Not available in Komeet" says Komeet does not open that platform's menus, with "Paste or scan a menu" first and "Copy link"; nothing is sent to Wolt or 10bis (D61) | All four targets |
| Paste a menu | Scan tab → paste a menu's text | Menu loads, dishes are classified, engine chip reads "Keton 0.4" (or "Rules") | All four targets |
| Saved tab offline | Open a menu, let it cache, turn off networking (airplane mode on a phone, DevTools offline on web), open the Saved tab | The cached menu opens and reads normally with no network error | All four targets |
| Settings: appearance | Settings → Appearance, switch Light / Dark / System | The whole app re-themes immediately, choice persists across a restart | All four targets |
| Settings: language | Settings → Language, switch English / Hebrew / System | UI text switches language and layout direction (see RTL row); choice persists across a restart | All four targets |
| Waiter Card brightness | Open a dish's Waiter Card | Screen brightness visibly rises while the card is open and returns to normal on close | iOS and Android only; the `screen_brightness` plugin has no effect on web |
| RTL in Hebrew | Set language to Hebrew, open a menu and the Waiter Card | Layout mirrors right to left: nav, verdict tiles, text alignment, icons that imply direction | All four targets |
| Rules-fallback banner | Stop the backend (or use a build with no `KETOCLUB_BACKEND_URL`), open or refresh a menu | Engine chip reads "Rules ({reason})", e.g. `notConfigured` or `backendUnreachable`; dishes are still classified, never blank | All four targets |

Repeat the whole matrix once per target; do not assume a pass on one
target predicts another; the brightness and RTL rows in particular have no
web equivalent or behave differently there.

## 5. Rollback

Nothing is deployed yet (#109): the backend is to run on Cloud Run
(`docs/DEPLOY_CLOUD_RUN.md`) and the web build on Firebase Hosting
(`docs/DEPLOY_WEB.md`). "Rollback" means: do not publish a broken artifact,
and undo what was published if one slipped through.

- **Before publishing**: if a build or device check fails, stop. Do not
  bump `pubspec.yaml`'s version further or tag a release; fix the issue
  and restart this checklist from the pre-release section.
- **Store builds already submitted**: use the App Store Connect / Google
  Play Console "halt rollout" or "unpublish" action for that platform, and
  re-promote the previous accepted build. This repository does not
  automate either; both consoles are the source of truth for what is live.
- **Web build already deployed**: Firebase console, the web app's project →
  Hosting → Release history → the last good release → **Roll back**. It
  serves that release again, its headers included, with no rebuild (the last
  10 releases are kept, `docs/DEPLOY_WEB.md` section 1). Nothing deploys by
  itself, so the bad one does not come back; revert the commit all the same.
- **The version bump commit**: `git revert` it rather than editing
  `pubspec.yaml` back by hand, so the bump and its revert are both in the
  history.
- **A Keton bundle**: rolled back on the backend, not in an app build. The
  kill switch first, then the pin back at the previous bundle, then what
  outlives it: [`docs/MODEL_RELEASE.md`](MODEL_RELEASE.md) §5.

## 6. Known limitations to state in release notes

| Limitation | Detail |
|---|---|
| No Wolt or 10bis menus | Komeet opens no Wolt or 10bis menu on any device (D39, D61): a link to one says so and points to the Scan tab and the restaurant's own website. The map lists restaurants from OpenStreetMap |
| Mobile without the backend define is rules-only | Analysis beyond the rules goes through the backend (`/v1/classify`; Keton or the server's rules). With no `KETOCLUB_BACKEND_URL` set at build time, every platform, including phones, uses the on-device rule engine and shows "Rules" |
| WCAG AA contrast failures | Fixed (issue #64, contrast half): the green status pill's own text on its green fill, light-mode `ink3` on `bg`, and dark-mode `ink3` on `bg` all now clear 4.5:1. Pinned by `test/theme/contrast_test.dart`; see `lib/theme/app_tokens.dart` |

Also worth a line if still true at release time: no human has reviewed the
code (`docs/STATUS.md`), and Keton has run only on one laptop (`architecture.md`
D31).

## 7. Performance budget (#65)

The Phase 2 success criterion. Nothing below has been measured yet: every
cell is blank until someone runs it on the target and writes the number in.
Do not copy a number from one target into another.

### Budgets

| What | Budget |
|---|---|
| Re-opening a menu whose analysis is already in the Hive cache, on 4G | under 3 s from tap to classified dishes |
| Decode + map of a 60-dish payload, on a phone | 16 ms (one frame at 60 Hz) |
| Any single frame while a menu renders | 32 ms |
| Analysis by the backend | no fixed budget (the client waits 15 to 59 s for a keto text menu, by its dishes, `ketoAnswerWait`, D112, and up to 120 s for a scan or a website, `analysisRequestTimeout`), but the screen must say "Analysing the menu…" or "Applying the rules…" the whole time |

### How to take each number

Use a 60-dish menu. Run the app with `flutter run --profile` (not debug)
and the `KETOCLUB_BACKEND_URL` define (`docs/RUNNING.md` §3). On web,
throttle to "Fast 4G" in the DevTools network panel; on a phone, use a real 4G
connection with Wi-Fi off. Time from the tap that opens the menu to the frame where verdicts appear
(the DevTools Performance view, or a screen recording, both work).

- **Cold fetch**: Settings → "Clear saved menus", then open the menu. Use
  a restaurant's website or a pasted menu: since architecture.md D61 no
  device reads a Wolt menu.
- **Hive-cached open**: reopen the same menu within 24 hours without
  clearing anything. This is the one held to the 3 s budget. It measures
  a cached *analysis* only when `MenuController.open` reuses one (#57):
  the cached result must come from Keton, the dish text must be unchanged
  and the net-carb limit and dietary rules must be the same. Consent is not
  part of the check (#641): with consent off, a stored Keton result is
  still shown, since showing it sends nothing, and only a new request is
  withheld. A rules result is never reused, so a menu whose stored result
  is rules runs the rule engine again. Note the engine chip next to the
  number.
- **Keton analysis cold**: a menu the backend's analysis cache has not seen,
  on a server with `CLASSIFIER_ENGINE=keton`. Time how long "Analysing the
  menu…" stays on screen.
- **Keton analysis server-cached**: "Clear saved menus", then reopen the
  same menu so the app asks again and the backend answers from its analysis
  cache (D25, 7 days). Same measurement.

| Target | Cold fetch | Hive-cached open | Keton analysis cold | Keton analysis server-cached |
|---|---|---|---|---|
| iOS | | | | |
| Android | | | | |

*Historical note (not a Keton number):* the 2026-09-28 Gemini smoke test
(#165), on a laptop through the local backend, took 33.5 s for a 20-dish
English menu and 8.8 s for a 10-dish Hebrew one, and 4 ms for a repeat from
the completion cache. Gemini is gone (D32, D34); those numbers say nothing
about Keton. Fill the rows in during #166.

### Main-thread steps on a phone

`tool/perf_menu.dart` times decoding a menu's JSON, the menu
fingerprint and the rules engine over generated 60-dish menus (the reply
parse step went with the parser, D34). `tool/README.md` has the commands. Only a `--profile` run on the
device counts; the host numbers from `flutter test` do not.

| Step (60 dishes) | iOS median / max ms | Android median / max ms |
|---|---|---|
| decode (synthetic) | | |
| fingerprint | | |
| rules engine | | |

If a decode + map median exceeds 16 ms on either phone,
that step moves to `compute` (the last criterion of #65). Until a phone
says so, nothing moves: `compute` runs on the main thread on web anyway, and
the move is only worth its cost against a measured stall.

### Frame check (32 ms)

With `flutter run --profile`, open the DevTools Performance view, record
while a 60-dish menu opens and scrolls from top to bottom, and read the
slowest frame (UI and raster).

| Target | Slowest frame while rendering (ms) | Pass (under 32 ms)? |
|---|---|---|
| Web via local backend | | |
| iOS | | |
| Android | | |
