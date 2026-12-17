# Deploy the web build to Cloudflare Pages (D60)

Written 2026-12-16. **Nothing has been deployed**: there is no Cloudflare
account or Pages project yet. The owner chose Cloudflare Pages for the web
build on 2026-12-16 (`architecture.md` D60): static files, free, with a
`_headers` file for the security headers. The backend stays on Cloud Run
(`docs/DEPLOY_CLOUD_RUN.md`); this page is the web build only.

What the repository holds for it:

| File | What it does |
|---|---|
| `deploy/cloudflare-pages/build.sh` | Pages' build command. Installs the Flutter of `pubspec.yaml` when the build image has none, runs `flutter build web --release --csp --no-web-resources-cdn` with the `KETOCLUB_*` variables as `--dart-define`s, and writes `build/web/_headers` |
| `deploy/cloudflare-pages/web_headers.py` | Writes `_headers`: the Content-Security-Policy for this build (#707) and the other security headers. Python 3 standard library only |
| `deploy/cloudflare-pages/check.sh` | What CI runs on these (the `Cloud Run deploy scripts` job): shellcheck, the policy's unit tests, `build.sh` against a stand-in `flutter` |
| `web/splash.css`, `web/splash.js` | The splash's style and its removal, moved out of `index.html` so the page has no inline style or script and the policy can forbid both (#707) |

## 1. Make the Pages project (once)

In the Cloudflare dashboard: **Workers & Pages → Create → Pages → Connect
to Git**, pick the GitHub repository, then:

| Setting | Value |
|---|---|
| Project name | `ketoclub` (the site is then `ketoclub.pages.dev`; if Cloudflare gives another subdomain, set `PAGES_PROJECT` to it in `deploy/cloud-run/config.sh`) |
| Production branch | `main` |
| Framework preset | None |
| Build command | `deploy/cloudflare-pages/build.sh` |
| Build output directory | `build/web` |
| Root directory | (empty: the repository root) |

**Variables** (Settings → Variables and Secrets), for **Production** and
again for **Preview**. None is a secret (every value ends up in the page),
but they stay out of git like the rest of the build's configuration:

| Variable | Value |
|---|---|
| `KETOCLUB_BACKEND_URL` | **Required.** The Cloud Run URL (`docs/DEPLOY_CLOUD_RUN.md` step 6), `https://…run.app`, or the backend's own domain. `build.sh` stops without it |
| `KETOCLUB_MAP_TILE_URL`, `KETOCLUB_MAP_ATTRIBUTION` | Only to use another tile server than OpenStreetMap's. The policy names whatever this is |
| `KETOCLUB_MAP_TILE_ALT_URLS` | Only before switching the map's tiles on the backend (`MAP_TILE_URL_TEMPLATE`, D63): the tile servers it may switch to, separated by spaces or commas. The policy names each one too, so a browser can fetch them; a server it does not name draws no tiles. Not passed to Flutter |
| `KETOCLUB_TIP_URL` | As for the phones (`docs/TIPS_SETUP.md`) |
| `KETOCLUB_FIREBASE_API_KEY`, `KETOCLUB_FIREBASE_APP_ID`, `KETOCLUB_FIREBASE_SENDER_ID`, `KETOCLUB_FIREBASE_PROJECT_ID`, `KETOCLUB_FIREBASE_AUTH_DOMAIN` | The web values of `docs/ACCOUNTS_SETUP.md` step 3. All four required ones set: the build offers sign-in, and the policy allows Firebase |
| `KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY` | The reCAPTCHA v3 site key (`docs/ACCOUNTS_SETUP.md` section 7). Needed before the backend enforces App Check (`docs/DEPLOY_CLOUD_RUN.md` section 15) |
| `KETOCLUB_CSP_REPORT_ONLY` | `true` only to try a policy without enforcing it (section 4) |

Every push to `main` then builds and publishes production; every other
branch and pull request gets a preview at
`<hash>.ketoclub.pages.dev` and `<branch>.ketoclub.pages.dev`.

**Limits that apply** ([Pages limits](https://developers.cloudflare.com/pages/platform/limits/),
read 2026-12-16): a build has 20 minutes, the Free plan 500 builds a month,
a site 20,000 files and 25 MiB a file, `_headers` 100 rules and 2,000
characters a line. This build is 63 files; the largest is `canvaskit.wasm`
at 7.3 MB; `web_headers.py` stops the build if a header line passes 2,000
characters. The build image (v3, Ubuntu 22.04) has Python 3 and no Flutter
([build image](https://developers.cloudflare.com/pages/configuration/build-image/)),
so the first step of every build clones Flutter: how long that takes on
Cloudflare is unmeasured.

The app uses path URLs (`/menu/...`), and the build has no `404.html`, so
Pages answers an unknown path with `index.html` and the app routes it.

## 2. The backend admits the site

The backend's CORS admits, by default, `https://ketoclub.pages.dev` and
every preview of it (`CORS_ORIGIN_REGEX` in `deploy/cloud-run/config.sh`,
`^https://([a-z0-9-]+\.)?ketoclub\.pages\.dev$`). Nothing to do for those,
beyond deploying the backend with this repository's scripts.

Previews are public (anyone with the link) and use the same backend: they
count against the same rate limits and the same budget. Preview builds of
an unmerged branch can be switched off under Settings → Builds → Branch
control, if that ever matters.

## 3. A custom domain

The domain is not chosen yet; `app.ketoclub.example` stands for it below.

1. Pages project → **Custom domains → Set up a custom domain**, enter it.
   If its DNS is on Cloudflare, the record is made for you; otherwise add
   the `CNAME` to `ketoclub.pages.dev` the dashboard shows. An apex domain
   (no `app.`) needs its DNS on Cloudflare.
2. The backend: set `WEB_DOMAIN="${WEB_DOMAIN:-app.ketoclub.example}"` in
   `deploy/cloud-run/config.sh` in a reviewed commit, and run
   `deploy/cloud-run/deploy_service.sh` (`docs/DEPLOY_CLOUD_RUN.md` step 6).
   The browser origins are then the Pages site, its previews and the
   domain.
3. With sign-in: Firebase console → Authentication → Settings →
   **Authorized domains**, add the domain (and `ketoclub.pages.dev`, if
   sign-in should work there too). A preview's `<hash>.ketoclub.pages.dev`
   is not covered: sign-in works on production only.
4. With App Check: add the domain to the reCAPTCHA v3 key's domains at
   <https://www.google.com/recaptcha/admin> (a domain there covers its
   subdomains, so `ketoclub.pages.dev` covers the previews).

## 4. What the policy allows

`web_headers.py` writes the policy for the build's own settings; its
docstring is the reference. In short, for a build with no Firebase:

```
default-src 'self'; script-src 'self' 'wasm-unsafe-eval';
style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:;
font-src 'self'; connect-src 'self' <backend> https://tile.openstreetmap.org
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

**Trying a changed policy**: set `KETOCLUB_CSP_REPORT_ONLY=true` on a
preview, open it, read the console's reports, then remove the variable.

## 5. Checking a build locally

```bash
KETOCLUB_BACKEND_URL=http://127.0.0.1:8000 deploy/cloudflare-pages/build.sh
npx wrangler pages dev build/web     # serves it with its _headers
```

(`http://` is accepted for `localhost` and `127.0.0.1` only; a real build
needs `https://`.) Open it in Chrome with DevTools' console open and walk
Explore, a menu, Scan and, with Firebase, Settings → Account. No
`Content-Security-Policy` line should appear but the one for
`accounts.google.com/gsi/client`.

### Checked

On 2026-12-16, on a Windows laptop, Flutter 3.50.3, Chrome through
Playwright, the build served by a local server that applies `_headers`
as Pages does, against a local backend:

- A build with no Firebase: start, Explore with the map's tiles,
  Scan (a picked photo sent to `/v1/scan`, a picked PDF, a pasted Hebrew
  menu shown with its verdicts and emoji), naming the restaurant with a
  Photon search. Only violation: the Identity Services script, as above.
- A build with stand-in Firebase and App Check values (no real project):
  the Firebase SDK loaded through FlutterFire's hashed loaders, the
  sign-in sheet opened `apis.google.com`, App Check started reCAPTCHA, and
  a shared menu reached `POST /v1/menus`. Only violation: the same one.

Not checked: Cloudflare's own build (Flutter's install time, the image),
Pages serving the headers, a real Firebase sign-in popup or reCAPTCHA
token, Safari and Firefox.
