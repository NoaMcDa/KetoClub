# Security

Komeet's security record: what was checked, what decision D52 changed,
what is still open, what only the owner can do, and how to report a
vulnerability. `architecture.md` D52 is the decision; this page is the
working list. Re-read it before every store release (`docs/RELEASE.md`,
"Security review").

## Reporting a vulnerability

Please report privately, through GitHub's private vulnerability reporting
on this repository: the **Security** tab, then **Report a vulnerability**.
Only the owner sees the report. Please do not open a public issue, pull
request or discussion about it.

If that button is not there yet (the owner turns it on; see "The owner's
tasks"), open an issue that says only that you have a security report and
asks for a private channel, with no details in it.

Please include what you found, where (a route, a screen, a file), how to
reproduce it, and what it lets someone do. There is no bounty. The owner
will answer as soon as she can, fix what is real, and credit you in the
fix if you want.

Out of scope: denial of service by sheer volume (a known limit, below),
reports from automated scanners with no demonstrated impact, and anything
that needs a rooted or jailbroken phone you control.

## The audit of 2026-12-13

Before D52 the owner had the whole system reviewed against the threats
that matter for Komeet, in this order: a bill nobody can pay, someone
changing what the map says, a contributor's privacy, and the service
staying up. The table is what that review found. Rerun it before each
store release.

| Area | Finding on 2026-12-13 |
|---|---|
| Keys in code | **Done.** No key, token or password in the app or the backend (D32). The server's secrets, `ADMIN_TOKEN` and, only with `FACTS_ENGINE=model` (D64), that model's key (none for a model the server asks with its own identity, D75), are read from Secret Manager by the Cloud Run deploy (`deploy/cloud-run/deploy_service.sh`), never from a file in git. Since D52 CI also scans the whole git history for secrets. |
| Sign-in | **Done.** Firebase ID tokens are verified on the server by firebase-admin (signature, audience, issuer, expiry) in `require_user`; no route trusts a uid the app claims (D50). |
| CORS | **Done.** The backend answers browser requests only from the origins `CORS_ORIGIN_REGEX` names (localhost by default), with no credentials (`backend/app/main.py`). |
| Host check | **Done.** `AllowedHostsMiddleware` refuses a request whose `Host` is not in `ALLOWED_HOSTS`. |
| Website reader | **Done.** `/v1/website-menu` and its fetches resolve every host and fetch only public addresses (`is_public_address`), checked again on every redirect hop, at most five (`backend/app/services/website_fetch.py`), so the server cannot be pointed at its own network. |
| Firestore | **Done.** The rules deny every client (`deploy/cloud-run/firestore.rules`); the backend is the only reader and writer, with its own service identity (D47). |
| Changes | **Done.** Every change reaches the code through a pull request and CI. |
| Request size and floods | **Partly.** Uploads and classify requests have body caps (413), and scans have page and byte limits (D35), but not every route has its own cap. The service runs at most one instance (#666), which bounds the bill, but one instance can still be flooded. *(Since #689 and the review of 2026-12-16, every route with a body reads it under a cap; see below.)* |
| Dependencies | **Partly.** Dependabot opens weekly updates for pub, uv and GitHub Actions, but nothing failed a build on a known vulnerability. Closed by control 9. |
| Gaps | Rate limits keyed only by install id (which a caller makes up), no security headers, no proof a request came from the real app, admin token length and guessing unchecked, revoked sign-ins accepted until the token expired, no Firestore backup, no alerts. Closed by D52's ten controls, below. |
| Passwords | **Not applicable.** Komeet stores none: sign-in is Google through Firebase (Apple too in a build that turns it on, D70). |
| CSRF | **Not applicable.** The backend sets and reads no cookies; a write is JSON from an allowed origin, and an account write needs a bearer token, which a browser never attaches by itself. |

## What D52 changes

The owner approved ten controls on 2026-12-13 (`architecture.md` D52).
They were built in four pull requests into `claude/keton-epic`, one per
branch:

- **hardening** (`claude/security-hardening`): controls 1, 2, 4 and 6;
- **app-check** (`claude/security-app-check`): control 3;
- **cloud** (`claude/security-cloud`): controls 7 and 8;
- **report** (`claude/security-report`, this page): controls 9 and 10.

Control 5 is the owner's own (below).

1. **Security headers on every backend reply**: `X-Content-Type-Options:
   nosniff`, `Strict-Transport-Security: max-age=31536000`,
   `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer` and
   `Content-Security-Policy: default-src 'none'; frame-ancestors 'none'`,
   from one middleware, with a test over every route.
2. **A per-IP rate limit** (the only one per caller since D74), about 120 requests
   a minute, the same for everyone. The IP is read from the
   `X-Forwarded-For` entry Cloud Run's front end appends (a setting), and
   is kept in memory only, for the length of the window. Over it: `429
   rateLimited`, which the app already handles. *Split in two by D59
   (the owner, 2026-12-16): the light reads (the map's tiles, clusters and,
   since D101, search by name, one restaurant, stored menus, a scan's status, the health check and the
   other cheap `GET`s) get 600 a minute (`IP_LIGHT_RATE_LIMIT_PER_MINUTE`);
   analyses, scans, website reads, text menus, the street search and every
   write keep 120 (`IP_RATE_LIMIT_PER_MINUTE`). Every route is put in one
   bucket by name (`ROUTE_BUCKETS`), and a test fails on a route that is
   not.*
3. **App Check**: the phone sends a short-lived App Check token in
   `X-Firebase-AppCheck` and the server verifies it. `APP_CHECK_MODE` is
   `off` (the default), `monitor` (count, refuse nothing) or
   `enforce-writes` (`POST /v1/menus` and future contributions without a
   valid token answer 401). Reading and scanning stay open.
4. **The admin token**: the server will not start with an `ADMIN_TOKEN`
   shorter than 32 characters, and five wrong tries from one IP within 15
   minutes block that IP from `/v1/admin/*` for 15 minutes (429), with one
   warning log line per block that holds no IP and no token.
5. **Two-factor sign-in on the owner's accounts** (her task, below).
6. **Revoked sign-ins**: every account write and an account deletion ask
   Firebase whether the token was revoked; reads keep the local check. A
   revoked token answers 401 and the app signs the person out.
7. **Firestore protection**: delete protection on the database and a
   weekly backup kept four weeks, made by `firestore_setup.sh`, with a
   restore drill in `docs/DEPLOY_CLOUD_RUN.md`.
8. **Email alerts to the owner**: an admin block, more than 100 `429`
   answers in 5 minutes, more than 20 `5xx` in 5 minutes, and the budget at
   50% and 90%, made by a script in `deploy/cloud-run/`.
9. **Scanning in CI**: the "Security scanning" job (`.github/workflows/ci.yml`)
   runs gitleaks over the whole git history, pip-audit over
   `backend/uv.lock` and osv-scanner over `pubspec.lock`. Any finding fails
   the job. See "Scanners" below.
10. **This page and a release step**: `docs/RELEASE.md` gains a security
    review before each store release.

### Privacy rules the controls keep

No IP, install id, token, uid or email in any log line or stored record of
the server. The contact form's messages, which the server never sees, may hold
the reply address the writer typed (D102). A name typed in the map's search
(D101) is in none either; it does travel in the request's address, so this also
depends on Cloud Run's own request log staying switched off (#706).
An IP lives in process memory only, for the length of a rate-limit window
(controls 2 and 4). Each control that sees an IP or a token has a test
that pins this.

## Scanners (control 9)

| Tool | Reads | Version | Allow list |
|---|---|---|---|
| gitleaks | every commit of every branch | 8.30.1, sha256-checked | `.gitleaks.toml` |
| pip-audit | `backend/uv.lock`, through `uv export --frozen --all-groups` | 2.10.1 | the `ignored` list in the job's step |
| osv-scanner | `pubspec.lock` | 2.7.1, sha256-checked | `osv-scanner.toml` |

Every allow-list entry carries its reason. A gitleaks entry matches one
exact made-up value, never a file (gitleaks 8.30 skips the whole file when
an entry names a path, which would hide a real key there). A pip-audit or
osv-scanner entry is for an advisory that does not reach Komeet; a real
vulnerability is fixed by upgrading, never listed. osv-scanner fails the
job when it cannot reach the OSV database too, so a scan that did not run
never passes.

To run them on your own machine (with the binaries from the same releases):

```bash
gitleaks git --config .gitleaks.toml --redact --verbose .
(cd backend && uv export --frozen --all-groups --no-emit-project \
  --format requirements-txt > /tmp/backend-requirements.txt)
uvx pip-audit==2.10.1 --disable-pip --require-hashes \
  -r /tmp/backend-requirements.txt
osv-scanner scan source --config osv-scanner.toml --lockfile pubspec.lock
```

### What they found on 2026-12-13

- **gitleaks**: 27 findings over 916 commits, all four made-up test values
  read by the generic-api-key rule: an install id in the install id
  store's test, a fake key in the deleted phone model client's test (git
  history only), a fake OpenRouter key in the logger's redaction test and a
  scanned menu's cache key in a backend model test. None is a credential;
  each is allow-listed by its exact value with its reason.
- **pip-audit**: `certifi` 2026.7.22 (PYSEC-2026-4320, GHSA-6q48-6c7w-9gw2:
  it still trusted a root whose intermediate certificates' keys were
  compromised). Fixed by locking `certifi` 2026.11.20, not allow-listed.
  Nothing else.
- **osv-scanner**: could not reach the OSV database from the sandbox the
  scan was run in, so its first real run is CI's. As a stand-in, all 177
  hosted packages of `pubspec.lock` were checked against pub.dev's
  advisories: four advisories on `archive`, `http` and
  `shared_preferences_android`, every one fixed in a version older than the
  one locked. Nothing applies.

## The review of 2026-12-16

This was the pre-release checklist, run against `claude/keton-epic` at
`76821adf`: every route, the auth paths, the stores, the website reader,
the deploy files, the app's token handling and all three scanners. Each
finding was confirmed with a request against `create_app` or by reading the
code path. None of it is speculation.

| Finding | Severity | Status |
|---|---|---|
| `PUT /v1/me` declared its body as a parameter, so FastAPI read and parsed it whole, with no cap, before the install id, the rate limit, App Check or the token were checked. One 30 MiB body of nested arrays, sent with no credential at all, held about 700 MiB, and the instance has 2 GiB. | High (anyone could crash the one instance) | **Fixed.** The body is read by hand under `QUERY_MAX_BODY_BYTES`, after every check. A test fails on any route that lets FastAPI parse its body. |
| `POST /v1/menus` stores the uploader's own verdicts, and the map's score, counts and pins come from them. A pasta-and-pizza menu uploaded as all green scored 10.0 on `/v1/restaurants`, while the server's own engine said `nonKeto` for both dishes. | High (the map, the owner's second threat) | **Fixed (#704, D55).** The upload's analysis is still checked (#688), then dropped. The store keeps the server's own analysis of the menu: Keton's from the analysis cache, else one Keton inference that the cache then keeps, else none (the rule engine's is never stored). The same forged upload is now stored with the server's verdicts, or with none when Keton is off, and never scores 10 on `/v1/restaurants` or a map tile (`tests/test_store_analysis.py`). The operator's seed keeps its own analysis. |
| The menu store's upload limit is per install id, which a client makes up. Sixty uploads, each with a new id, all got 201 within a minute. Only the per-address limit of 120 a minute (shared by every heavy route, D59) applies, and nothing caps Firestore writes or stored bytes server-wide. | Medium (the bill) | **Fixed (#705, D56).** A server-wide cap, `MENU_STORE_WRITES_PER_HOUR` (500) and `MENU_STORE_WRITES_PER_DAY` (3,300 since D60: at most 6 writes an upload stays under Firestore's free 20,000 a day), counts every upload and every copy `/v1/website-menu` keeps, whatever install id it carries. Past it: 429 `storeRateLimited` (the app's "wait, then try again"). At 80% of either window, one warning line (`menus store writes near cap`) and a counter in `GET /v1/admin/metrics`, ready for an alert. In memory, so a restart starts it again (#172); no cap on stored bytes yet. |
| Cloud Run writes its own request log with `remoteIp` and the full `requestUrl` (scan improvement job ids included), outside the backend's control. Nothing excludes it. | Medium (privacy rule) | #706. **Fixed 2026-12-16** (the owner's decision, D60): `deploy_service.sh` adds an exclusion, `ketoclub-no-request-log`, to the project's `_Default` log sink for `log_id("run.googleapis.com/requests")` on Cloud Run, so that log is never stored. The backend's own log lines (no IP, D52) are kept, the admin-block alert still matches them, and the 429/5xx alerts read Cloud Run's `request_count` metric, which an exclusion does not touch. |
| The web build has no CSP. What one must allow is listed. | Low | #707. **Fixed 2026-12-16** (D60): the web build is hosted on Firebase Hosting (D65), and each build writes a `firebase.json` with a Content-Security-Policy for that build and the usual security headers (`deploy/firebase-hosting/web_headers.py`, `docs/DEPLOY_WEB.md`). No inline script (the splash's moved to `web/splash.js`) but FlutterFire's loaders, by hash; no `eval` (`flutter build web --csp`); inline styles allowed, which Flutter's engine needs. Checked in Chrome on every main screen. |

**Checked and found sound:** the admin token (constant-time compare, the
32-character floor, the block after 5 wrong tries); Firebase ID tokens
(firebase-admin checks signature, audience, issuer and expiry, plus
revocation on writes) and App Check tokens (`aud` is the project, `iss` is
App Check); every other route's body cap and input bounds; the website
reader's public-address check (loopback, private, link-local, CGNAT,
6to4, Teredo, NAT64 and IPv4-mapped addresses are all refused, it is checked
again on every redirect and again on the connection itself, and it never
uses a proxy); SQL through SQLAlchemy only, and Firestore document ids
URL-encoded under a fixed prefix; no install id beside content in any
store or log line; scan improvement ids from `secrets.token_urlsafe`; the
image runs as a non-root user and holds no secret; the app keeps no token
itself (the Firebase SDKs hold them, release builds use Play Integrity and
App Attest), Android allows no cleartext and iOS has no ATS exception.

**Scanners:** gitleaks 8.30.1 over every ref (945 commits): no leaks. A
second pass for Google, Hugging Face, GitHub and OpenRouter keys, private
keys and MongoDB URIs found only made-up test values. pip-audit 2.10.1 over
every package in `backend/uv.lock`, and over the kill switch's
`requirements.txt` (which CI does not audit): nothing. osv-scanner 2.7.1
over `pubspec.lock` (188 packages): nothing. `flutter pub outdated` lists
34 packages behind the latest release, none with an advisory.

**Noted, not filed** (inside what "Still open" already accepts): `/v1/scan`
and a website's PDF (up to 30 pages read with Tesseract) have no
per-install bucket in front of the reader, only the per-address limit and
one reading slot, so one address can keep the reader busy. *(Since
2026-12-22, #760, #764 and #769: one request keeps it busy for 75 s at most,
its files are opened in a separate process with bounded memory and time and
none of the server's settings, and at most two scans wait.)* ~~The image's
base is pinned by tag, not digest, and `uv` is installed without a hash.~~
*Fixed 2026-12-16 (#709): `backend/Dockerfile` pins the base by digest and
installs `uv` with `--require-hashes`, and `tests/test_image_files.py`
keeps both. The Tesseract models it adds since #571 are pinned the same
way, by sha256 (`ADD --checksum`, kept equal to
`app/reading/tessdata.py` by the same test). Since #740 the Dockerfile
frontend (`# syntax=`) is pinned by version and digest too, and comes
from `mirror.gcr.io` like the base, so the build pulls nothing from Docker
Hub (the same test keeps it).*

## A person's synced history (D104, off by default)

- The copy is keyed by the Firebase uid from the checked token. No answer and no log
  line holds the uid, a note or a restaurant's name.
- A write asks Firebase whether the token was revoked, carries an App Check token and
  counts in the server-wide cap on store writes. The body is capped at 512 KiB and an
  account at 2,000 items.
- A copy is private to its account. Nothing in it reaches the map, a count or
  another person.

## Store trust (D62, 2026-12-16)

- `POST /v1/menus` takes `require_user`: the upload carries the person's
  Firebase ID token (`Authorization: Bearer`), checked with revocation as
  every write is (D52). The uid keys a queued replacement's author only; it
  is never logged, and no answer carries it.
- An upload that would change a restaurant already on the map is held in
  the review queue (`menuReplacement`) and stored only when the owner
  approves it; the stored analysis is still the server's own (D55).
  *(2026-12-22, #759: the store decides this inside the write, against the
  menu the map shows for the place under any source, so neither the other
  source nor two uploads at once goes round the queue. One account may have
  20 replacements waiting, #771.)*
- The owner marks trusted accounts by hand: three `ADMIN_TOKEN` routes
  (`/v1/admin/contributions/{id}/author-trust`, `/v1/admin/trusted`,
  `/v1/admin/trusted/{handle}`), in the heavy per-address bucket, the body
  read through the capped reader. They name an account by an opaque handle
  (a SHA-256 of the uid, cut to 32 hex characters) and its shown nickname.

## Still open

Known, accepted for now, and not built:

- **A first menu is still the uploader's word.** Since D55 the verdicts
  on the map are the server's own. Since D62 an upload needs a signed-in
  account, and one that would replace a restaurant's menu or move it waits
  for the owner unless she marked its sender trusted; but the first menu
  of a new place still goes live at once, so a signed-in person can still
  put a wrong menu or a wrong place on the map, until a report (D57) takes
  it down. Since D56 a script can also fill the write cap and keep honest
  uploads out until its window moves: the bill comes first.
- **A trusted account is trusted with everything** (D62): its suggestions
  and replacements skip the queue until the owner un-marks it. A stolen
  trusted account can change the map without review.

- **A flood can still slow the one instance.** The per-IP limit refuses a
  flood but still has to answer it, and Cloud Armor, which would stop it in
  front of the service, is not free. The one-instance cap keeps the bill
  bounded, not the service up.
- **App Check can be beaten** on a rooted or jailbroken phone, or by
  someone who extracts a valid token. It raises the cost of abuse; it does
  not prove a person is honest.
- **Anyone can write to the contact form** (D102). Its rules let nobody read a
  message and bound each one's size and fields, and its project has no card. But
  nothing limits one sender: a script can use up the free 20,000 writes a day
  and close the form until the next day, or bury real messages. App Check is the
  next step if that happens; `docs/decisions/D102.md` says what it takes.
- **The admin token is a shared secret on the public internet.** Control 4
  limits guessing; moving the operator routes behind Google IAM is later
  work.
- **Nothing has run on real Google Cloud.** Every control is proven by
  tests, stand-ins and the Firestore emulator only: the `X-Forwarded-For`
  entry Cloud Run appends, App Check tokens from real phones, backups and
  restore, and the alerts have not met the real services.
- **The web build's policy allows inline styles** (`style-src
  'unsafe-inline'`): Flutter's engine writes `<style>` elements whose text
  differs per browser, so no hash can name them. Inline style cannot run
  code. And `google_sign_in`'s web part loads Google Identity Services at
  every start for nothing; the policy blocks it, so each page load logs
  one violation (`docs/DEPLOY_WEB.md`, "What the policy allows").
- osv-scanner's first real run is CI's (see above).

## The owner's tasks

Only the owner can do these; none is code.

1. **Two-factor sign-in** on GitHub, Google (the Cloud project, Firebase and
   Play), Hugging Face (the private `keton` repository), Apple (the
   developer account) and Google Play Console, with a passkey or an
   authenticator app, **not SMS** (a phone number can be taken over). Keep
   the recovery codes offline.
2. **GitHub**: turn on secret scanning with push protection, and private
   vulnerability reporting (Settings → Code security), so the reporting
   path above works.
3. **The admin token**: generate one of at least 32 random characters (for
   example `openssl rand -base64 48`) and store it only in Secret Manager
   as `ketoclub-admin-token`; the server will not start with a shorter one.
4. **App Check**: register the iOS app (App Attest), the Android app (Play
   Integrity) and the web app (reCAPTCHA v3) in the Firebase console. The
   deploy launches in `monitor` (the owner's decision of 2026-12-16, D60);
   about two weeks after launch, once `missing` and `invalid` are near
   zero, move to `enforce-writes` (`docs/DEPLOY_CLOUD_RUN.md` section 15
   has the dated steps and how to read the counters).
