# Deploy the web build to Firebase Hosting (D65)

Rewritten 2026-12-23. **Nothing has been deployed**: the web app's Google
project does not exist yet. The owner chose Google for the web build on
2026-12-23 (`architecture.md` D65), in place of Cloudflare Pages (D60), on
the condition that it is free. It is: the project has **no billing account**,
so nothing in it can ever be charged. The backend stays on Cloud Run in its
own project (`docs/DEPLOY_CLOUD_RUN.md`); this page is the web build only.

What the repository holds for it:

| File | What it does |
|---|---|
| `deploy/firebase-hosting/build.sh` | Runs `flutter build web --release --csp --no-web-resources-cdn` with the `KETOCLUB_*` variables as `--dart-define`s, and writes `build/firebase.json`. Uploads nothing |
| `deploy/firebase-hosting/web_headers.py` | Writes `firebase.json`: the folder to upload, the rewrite, the Content-Security-Policy for this build (#707) and the other security headers. Python 3 standard library only |
| `deploy/firebase-hosting/contact.rules` | Who may do what in the contact form's database: anyone adds a message, nobody reads one (D102). `test_contact_rules.py` checks them on the emulator, in CI too |
| `deploy/firebase-hosting/check.sh` | What CI runs on these (the `Cloud Run deploy scripts` job): shellcheck, the policy's unit tests, `build.sh` against a stand-in `flutter` |
| `.github/workflows/deploy.yml` | The one way to deploy, by hand and with the owner's approval (`docs/DEPLOY_CLOUD_RUN.md` section 17). Its `web` job builds and uploads |
| `web/splash.css`, `web/splash.js` | The splash's style and its removal, moved out of `index.html` so the page has no inline style or script and the policy can forbid both (#707) |

## 1. Make the web app's project (once)

A Google project of its own, never linked to a billing account: Firebase
calls this the Spark plan. The backend's project has a card on it, so the web
app must not live there; the deploy refuses if the two names are the same.

`deploy/cloud_setup.sh` makes it, as its last step (`docs/DEPLOY_CLOUD_RUN.md`
section 6, D71): the project, the hosting service in it, and the right of an
approved deploy to upload to it (`roles/firebasehosting.admin`, and
`roles/serviceusage.apiKeysViewer`, which
[Firebase asks for](https://firebase.google.com/docs/projects/iam/roles-predefined-product)
from its command line tool, and `roles/serviceusage.serviceUsageConsumer`). It
also turns on the Firebase and Hosting APIs in the **server's** project: the
deploy account lives there, and Google checks a request in
[its account's project](https://docs.cloud.google.com/docs/quotas/quota-project).
Both are free. It stops if
the project has a billing account. In the same step it makes the contact form's
database in this project and releases its rules (section 6). Google's project names are unique in the
world: if `ketoclub-web` is taken, give it another and use that one everywhere
below.

By hand, after it:

1. <https://console.firebase.google.com> → **Create a project** → **Add
   Firebase to Google Cloud project**, and choose the web app's project.
   Leave Analytics off.
2. **Build → Hosting → Get started**, and click through. Do not upgrade the
   plan when the console offers to.
3. **Hosting → Release storage settings**: keep the last 10 releases. A
   release is about 45 MB before compression.

**Variables**, in GitHub: Settings → Secrets and variables → Actions →
**Variables**. None is a secret (every value ends up in the page), but they
stay out of git like the rest of the build's configuration:

| Variable | Value |
|---|---|
| `WEB_PROJECT_ID` | **Required.** The project of step 1. The server's deploy reads it too, for its CORS |
| `KETOCLUB_BACKEND_URL` | **Required.** The Cloud Run URL (`docs/DEPLOY_CLOUD_RUN.md` step 6), `https://…run.app`, or the backend's own domain. `build.sh` stops without it |
| `KETOCLUB_CONTACT_URL` | Leave unset. `build.sh` makes the contact form's address from `WEB_PROJECT_ID` (D102) |
| `KETOCLUB_MAP_TILE_URL`, `KETOCLUB_MAP_ATTRIBUTION` | Only to use another tile server than OpenStreetMap's. The policy names whatever this is |
| `KETOCLUB_MAP_TILE_ALT_URLS` | Only before switching the map's tiles on the backend (`MAP_TILE_URL_TEMPLATE`, D63): the tile servers it may switch to, separated by spaces or commas. The policy names each one too, so a browser can fetch them; a server it does not name draws no tiles. Not passed to Flutter |
| `KETOCLUB_TIP_URL` | As for the phones (`docs/TIPS_SETUP.md`) |
| `KETOCLUB_FIREBASE_API_KEY`, `KETOCLUB_FIREBASE_APP_ID`, `KETOCLUB_FIREBASE_SENDER_ID`, `KETOCLUB_FIREBASE_PROJECT_ID`, `KETOCLUB_FIREBASE_AUTH_DOMAIN` | The web values of `docs/ACCOUNTS_SETUP.md` step 3. All four required ones set: the build offers sign-in, and the policy allows Firebase |
| `KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY` | The reCAPTCHA v3 site key (`docs/ACCOUNTS_SETUP.md` section 7). Needed before the backend enforces App Check (`docs/DEPLOY_CLOUD_RUN.md` section 15) |
| `KETOCLUB_APPLE_SIGN_IN` | Leave unset, which is `false`: sign-in is Google only (D70). `true` adds Apple, after the Apple part of `docs/ACCOUNTS_SETUP.md` |
| `KETOCLUB_CANVASKIT_CDN` | Leave unset. `true` makes room for more visitors, after a change to the privacy policy ("Room for more visitors", below) |
| `KETOCLUB_CSP_REPORT_ONLY` | `true` only to try a policy without enforcing it (section 4) |
| `KETOCLUB_DIET_PREFERENCES`, `KETOCLUB_FACTS_PROVIDER` | `true` and `Anthropic` for the first upload, which has all thirteen preferences (D95). Set them together with the server's `FACTS_ENGINE` and `FACTS_MODEL`, in step 10 of `docs/LAUNCH_SETUP.md` and not before, or the deploy stops (`docs/DEPLOY_CLOUD_RUN.md`, section 18, which also says how to switch them off). Unset is keto only |
| `KETOCLUB_PHOTOS_PROVIDER` | **Leave unset.** The company that may receive hard-to-read photos, `Google` for the model chosen. It waits for a paid test, new privacy wording and the owner's yes (D107), and goes on together with the server's `FACTS_ENGINE` (`docs/DEPLOY_CLOUD_RUN.md`, section 18) |
| `KETOCLUB_HISTORY_SYNC` | **Leave unset.** `true` offers the sync between devices. It waits for its privacy text to be approved (D104), and goes on together with the server's `HISTORY_SYNC` (`docs/DEPLOY_CLOUD_RUN.md`, section 17) |

**One secret**, on the **Secrets** tab beside the variables:
`KETOCLUB_OPERATOR_NAME`, **required**: the full name of the person who runs
Komeet, for the privacy policy and the terms (D102). Everybody who opens those
pages can read it. It is a secret only so that this public repository and its logs
do not show it.

`build.sh` also stops while a text in `assets/legal/` still has a place in square
brackets, and when the privacy policy does not name the company in
`KETOCLUB_FACTS_PROVIDER`. With `KETOCLUB_PHOTOS_PROVIDER` it also stops while the policy
says that photos are sent to nobody.

The deploy also saves the map's restaurants to `/map_restaurants.json`, so the
map has pins while the server wakes or is down (D72). It needs no variable: the
deploy account's `roles/datastore.viewer` is enough. If the run warns that they
could not be read, the site works without the file. A phone build reads the
same file with
`--dart-define=KETOCLUB_MAP_FILE_URL=https://<web address>/map_restaurants.json`.

**To deploy**: Actions → **Deploy** → Run workflow, on the branch to deploy,
with "web app", then approve the run. The site is at
`https://<WEB_PROJECT_ID>.web.app` and `https://<WEB_PROJECT_ID>.firebaseapp.com`.
There are no automatic previews: nothing reaches the site without the owner.

**Limits that apply** ([quotas](https://firebase.google.com/docs/hosting/usage-quotas-pricing),
read 2026-12-24): 10 GB stored and 10 GB sent out a month. Past the 10 GB sent
there is a short grace period, then the site stops until the next month. Nobody
is charged. Firebase console → **Hosting → Usage** shows how much is gone.

### Room for more visitors

Measured on 2026-12-24 on a release build with no Firebase, opened in headless
Chrome through a local server that compresses with gzip. The iPhone's row is
Chrome made to load the file that Flutter gives Safari:

| | First visit | First visits in 10 GB | Return visit |
|---|---|---|---|
| Android, Chrome | 4.0 MB | about 2,450 | 0.02 MB |
| iPhone, Safari | 4.9 MB | about 2,000 | 0.02 MB |
| Any phone, `KETOCLUB_CANVASKIT_CDN=true` | 1.8 MB | about 5,400 | 0.02 MB |

After each deploy, a returning visitor downloads the app's code again (1.6 MB),
so ten deploys a month cost far more than return visits do. With brotli instead of
gzip the first two rows are about 10% smaller. What Google really sends has not
been measured.

**`KETOCLUB_CANVASKIT_CDN=true`** is a repository variable, off by default. It
leaves CanvasKit, the drawing engine and more than half of a first visit, to
Google's own address for it (`www.gstatic.com`), where Flutter apps load it from
unless told otherwise. That traffic is free and is not counted in the 10 GB. The
policy allows only the one folder of this build's version. Turn it on when a month
passes 5 GB. **First** add to both privacy policies (`assets/legal/`) that Google
serves a part of the app and receives the IP address at each visit: today they
say that Google's fonts address is asked only when a character is missing. Checked
in headless Chrome with a stand-in for Google's address, never against the real one.

After that, the next step is a card on the project, or a host with no traffic limit
such as Cloudflare Pages.

The app uses path URLs (`/menu/...`): `firebase.json` answers a path that is
no file with `index.html`, and the app routes it.

## 2. The backend admits the site

The backend's CORS admits the site's two addresses (`CORS_ORIGIN_REGEX` in
`deploy/cloud-run/config.sh`,
`^https://ketoclub-web\.(web\.app|firebaseapp\.com)$`), from `WEB_PROJECT`,
which the workflow sets from `WEB_PROJECT_ID`. Deploying the server by hand
with another project id: `WEB_PROJECT=<id> deploy/cloud-run/deploy_service.sh`.
A Hosting preview channel is not admitted.

## 3. A custom domain

The domain is not chosen yet; `app.ketoclub.example` stands for it below.

1. Firebase console → Hosting → **Add custom domain**, enter it, and add the
   DNS records it shows at the domain's registrar. Free; the certificate too.
2. The backend: set `WEB_DOMAIN="${WEB_DOMAIN:-app.ketoclub.example}"` in
   `deploy/cloud-run/config.sh` in a reviewed commit, and deploy the server.
   The browser origins are then the two addresses and the domain.
3. With sign-in: Firebase console, **the server's project** (it holds the
   accounts, `docs/ACCOUNTS_SETUP.md`) → Authentication → Settings →
   **Authorized domains**, add the domain (and `ketoclub-web.web.app`, if
   sign-in should work there too).
4. With App Check: add the same domains to the reCAPTCHA v3 key at
   <https://www.google.com/recaptcha/admin>.

## 4. What the policy allows

`web_headers.py` writes the policy for the build's own settings; its
docstring is the reference. In short, for a build with no Firebase:

```
default-src 'self'; script-src 'self' 'wasm-unsafe-eval';
style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:;
font-src 'self'; connect-src 'self' <backend> https://tile.openstreetmap.org
https://firestore.googleapis.com/v1/projects/<web project>/
https://photon.komoot.io https://fonts.gstatic.com blob:; worker-src 'self';
manifest-src 'self'; frame-src 'none'; object-src 'none'; base-uri 'self';
form-action 'none'; frame-ancestors 'none'
```

Why each exception is there:

- `'wasm-unsafe-eval'`: CanvasKit is WebAssembly. It is served from the
  site itself (`--no-web-resources-cdn`), not from `www.gstatic.com`. No
  `'unsafe-eval'`: `--csp` builds the app without generated code.
- `style-src 'unsafe-inline'`: Flutter's engine writes `<style>` elements
  at start whose text differs between browsers, so no hash can name them.
  Inline style cannot run code; inline **script** stays forbidden.
- `connect-src`: the backend; OpenStreetMap's tiles (the map fetches them,
  so `connect-src`, not `img-src`; OpenStreetMap's tile policy asks for a
  `Referer`, so `Referrer-Policy` is `strict-origin-when-cross-origin`);
  the contact form's database, by the path of its one project and not all of
  Google's address (D102);
  Photon, the street and place search (D28); `fonts.gstatic.com`, where
  Flutter fetches fallback fonts (emoji, and any script the bundled fonts
  lack); `blob:`, how a picked photo's bytes are read.
- With Firebase: the Firebase JS SDK (`www.gstatic.com/firebasejs/`),
  `apis.google.com` for the sign-in popup, Firebase Auth's endpoints and
  its frame on the auth domain, and FlutterFire's own inline loader
  scripts, allowed by their SHA-256 hashes, which `web_headers.py`
  computes from the locked `firebase_core_web` at build time (it stops the
  build if their shape changes). With App Check: reCAPTCHA's scripts,
  frames and calls, and App Check's token exchange.

**Blocked on purpose: `https://accounts.google.com/gsi/client`.** The
`google_sign_in` plugin's web part loads Google Identity Services at every
start, though the web build signs in with Firebase's popup and never uses
it. Allowing it would let Google see every page load for nothing, so the
browser reports one blocked script per load; nothing in the app depends
on it.

The other headers: `Strict-Transport-Security` (one year),
`X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`,
`Permissions-Policy` (location for the page itself, which the map's "my
location" asks for; no camera, microphone, payment or USB, which the web
build never uses, and nothing for a frame), and
`Cross-Origin-Opener-Policy: same-origin-allow-popups` (the sign-in popup
must still reach the page).

`Cache-Control: public, max-age=0, must-revalidate`: Flutter's files keep
their names between builds, so the browser asks each time and is told when
nothing changed. A longer life could mix two builds in one page.

**Trying a changed policy**: build locally with
`KETOCLUB_CSP_REPORT_ONLY=true` (section 5), open it and read the console's
reports.

## 5. Checking a build locally

```bash
KETOCLUB_BACKEND_URL=http://127.0.0.1:8000 WEB_PROJECT_ID=demo-ketoclub \
  KETOCLUB_OPERATOR_NAME="Example Person" deploy/firebase-hosting/build.sh
npx firebase-tools@15.39.0 emulators:start --only hosting \
  --config build/firebase.json --project demo-ketoclub   # no account needed
```

(`http://` is accepted for `localhost` and `127.0.0.1` only; a real build
needs `https://`.) Open it in Chrome with DevTools' console open and walk
Explore, a menu, Scan and, with Firebase, Settings → Account. No
`Content-Security-Policy` line should appear but the one for
`accounts.google.com/gsi/client`.

### Checked

On 2026-12-16, on a Windows laptop, Flutter 3.50.3, Chrome through
Playwright, the build served by a local server that applied the same
headers (written for Cloudflare Pages then), against a local backend:

- A build with no Firebase: start, Explore with the map's tiles,
  Scan (a picked photo sent to `/v1/scan`, a picked PDF, a pasted Hebrew
  menu shown with its verdicts and emoji), naming the restaurant with a
  Photon search. Only violation: the Identity Services script, as above.
- A build with stand-in Firebase and App Check values (no real project):
  the Firebase SDK loaded through FlutterFire's hashed loaders, the
  sign-in sheet opened `apis.google.com`, App Check started reCAPTCHA, and
  a shared menu reached `POST /v1/menus`. Only violation: the same one.

On 2026-12-23, a build with no Firebase, served with every header and the
rewrite of `build/firebase.json`, against a local backend with invented
restaurants, in headless Chrome at 390x844 and 1280x800, in Hebrew and
English: the map, its list, filters and search, a restaurant, a pasted menu
to the waiter card, a PDF, a website that does not answer, My places,
Settings, both languages, dark mode, Back, a reload on a menu's address,
offline, and a backend that is down or takes 12 seconds. Only violation: the
Identity Services script. The map's real tiles and Photon were not reachable
there. The first load, with the browser slowed to a phone's: 25 seconds until
the app shows on a slow 4G connection (1.6 Mbps), 7 on a good one (9 Mbps),
and 3 to 4 on a return visit. CanvasKit (2.0 MB) and the app's code (1.5 MB)
are most of it, and 13 font files another 0.6 MB. (Since this
measurement the fonts went from 13 files to 9 and from 0.6 MB to 0.2 MB
compressed: three of Rubik's weights were removed, and `tool/subset_fonts.py`
drops from each face what a face before it already has. Not measured again.)

On the same day, a build with the new `firebase.json` in Firebase's own
Hosting emulator (`firebase-tools` 15.39.0): `/`, a menu's address and a
script all answered with every header, and the menu's address with the app.

Not checked: an upload to a real Firebase project, a real Firebase sign-in popup or reCAPTCHA
token, Safari and Firefox.

## 6. The contact form (D102)

`/contact` writes each message to the collection `contact_messages` of the
Firestore database in the web app's project. It needs no account and not our
server, so it works when the $10 off switch has closed the server.

- **To read the messages:**
  `https://console.firebase.google.com/project/<WEB_PROJECT_ID>/firestore`. There
  is no email when one arrives, so look once a day. `reply_to` is where to answer.
- **To delete one:** the three dots beside it → **Delete document**. Do it when
  the time in the privacy policy has passed. There is no backup.
- **To change the rules:** edit `deploy/firebase-hosting/contact.rules` in a
  reviewed commit, then run `deploy/cloud_setup.sh` again. It sees that the live
  rules differ and asks for a yes. An upload of the site does not change them.
- **If a script floods it:** the free plan stops at 20,000 writes a day, for
  everybody together, and the form says that it is full until the next day.
  Nobody is charged. `contact.rules` says how to close the form at once, and
  `docs/decisions/D102.md` what App Check would take.

If `cloud_setup.sh` could not make the database, make it by hand: the address
above → **Create database**, location `me-west1`, **production mode**. Say no to
the paid plan (Blaze). Then run the script again, for the rules.

To run the rules' tests, with a Firestore emulator on port 8080:

```bash
cd deploy/firebase-hosting
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 python3 -m unittest test_contact_rules
```

Checked on 2026-12-24: a release build in headless Chrome, with every header of
`build/firebase.json`, sent a message to Google's emulator on the same computer.
Not checked: a message to the real database, and whether
Google makes a database from the command line in a project with no card.
