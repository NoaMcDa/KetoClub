# Accounts: the owner's one-time setup

Accounts exist only so a person can contribute to the shared map (tips,
ratings, suggested changes; `architecture.md` D50, issues #658 and #649).
The code is merged with **no Firebase project behind it**: every build
says "Signing in is not available yet." and every backend answers the
account routes `503 notConfigured`, until the steps below are done once.
Nothing here is committed to git: no `google-services.json`, no
`GoogleService-Info.plist`, no `firebase_options.dart` (`.gitignore` lists
them).

What you need: the Google Cloud project the backend deploys to
(`docs/DEPLOY_CLOUD_RUN.md`) and the app ids already in the repository:
Android `club.keto.app`, iOS `club.keto.app`.

**The launch is Google only (D70).** The web launch needs nothing from
Apple. Every step marked "Apple, later" needs a paid Apple Developer
account (about $99 a year); skip those steps until the iOS app.

## 1. Add Firebase to the Google Cloud project

1. Open <https://console.firebase.google.com>, **Add project**, and pick
   the existing Google Cloud project (so Firebase and Cloud Run share one
   project id). Analytics is not needed; leave it off.
2. **Build → Authentication → Get started.**
3. **Settings → Authorized domains**: `localhost` is there already. Add
   the web build's: `<your web project>.web.app` and
   `<your web project>.firebaseapp.com` (Firebase Hosting, D65), and its
   custom domain once it has one (`docs/DEPLOY_WEB.md`, section 3).

**Never turn on the Gemini API (Generative Language API) in this project.**
Every page of the web app carries this project's Firebase key, and a key that
may reach that API lets a stranger spend your money
([Firebase's warning](https://firebase.google.com/docs/projects/api-keys)). In
Google Cloud → APIs & Services → Credentials, open "Browser key (auto created
by Firebase)" and see that "API restrictions" is on and does not list it.

## 2. Turn on Google sign-in

**Google.** Authentication → Sign-in method → Google → Enable, pick the
support email, Save. Firebase makes an OAuth client called "Web client
(auto created by Google Service)": its **client id** is the
`KETOCLUB_GOOGLE_SERVER_CLIENT_ID` below.

### Apple, later (paid, not needed for the web launch)

A build shows the Apple button only with
`--dart-define=KETOCLUB_APPLE_SIGN_IN=true`. Leave it out until these steps
are done. In the Apple Developer portal:

1. Certificates, Identifiers & Profiles → Identifiers → the App ID
   `club.keto.app` → tick **Sign in with Apple**.
2. Make a **Services ID** (for the web build), e.g. `club.keto.app.web`,
   tick Sign in with Apple, and add the domain
   `<project-id>.firebaseapp.com` and the return URL
   `https://<project-id>.firebaseapp.com/__/auth/handler`.
3. Keys → make a key with **Sign in with Apple**, download the `.p8`
   (once only), note its Key ID and your Team ID.

Then Firebase → Authentication → Sign-in method → Apple → Enable, and fill
in the Services ID, Team ID, Key ID and the `.p8` key. Keep the `.p8` out
of the repository. Last, build with `KETOCLUB_APPLE_SIGN_IN` set to `true`:
in the defines files of step 3 for the web and iOS, and as a GitHub variable
for the hosted web build (`docs/DEPLOY_WEB.md`).

## 3. Register the three apps and collect their values

Install the FlutterFire CLI and run it **outside the repository's tracked
files** (its output is ignored by git, but it is simplest to write the
Dart file to a scratch path):

```bash
dart pub global activate flutterfire_cli
flutterfire configure --project=<project-id> \
  --platforms=web,android,ios \
  --android-package-name=club.keto.app --ios-bundle-id=club.keto.app \
  --out=/tmp/firebase_options.dart
```

It registers a web, an Android and an iOS app and writes
`/tmp/firebase_options.dart` (and `google-services.json` /
`GoogleService-Info.plist` in the platform folders, which git ignores and
the app does not read). Copy each platform's values into a defines file
under `config/` (also ignored by git):

`config/firebase.web.json`

```json
{
  "KETOCLUB_FIREBASE_API_KEY": "<web apiKey>",
  "KETOCLUB_FIREBASE_APP_ID": "<web appId>",
  "KETOCLUB_FIREBASE_SENDER_ID": "<messagingSenderId>",
  "KETOCLUB_FIREBASE_PROJECT_ID": "<projectId>",
  "KETOCLUB_FIREBASE_AUTH_DOMAIN": "<project-id>.firebaseapp.com"
}
```

`config/firebase.android.json`

```json
{
  "KETOCLUB_FIREBASE_API_KEY": "<android apiKey>",
  "KETOCLUB_FIREBASE_APP_ID": "<android appId>",
  "KETOCLUB_FIREBASE_SENDER_ID": "<messagingSenderId>",
  "KETOCLUB_FIREBASE_PROJECT_ID": "<projectId>",
  "KETOCLUB_GOOGLE_SERVER_CLIENT_ID": "<the web client id from step 2>"
}
```

`config/firebase.ios.json`

```json
{
  "KETOCLUB_FIREBASE_API_KEY": "<ios apiKey>",
  "KETOCLUB_FIREBASE_APP_ID": "<ios appId>",
  "KETOCLUB_FIREBASE_SENDER_ID": "<messagingSenderId>",
  "KETOCLUB_FIREBASE_PROJECT_ID": "<projectId>",
  "KETOCLUB_FIREBASE_IOS_BUNDLE_ID": "club.keto.app",
  "KETOCLUB_GOOGLE_CLIENT_ID": "<iosClientId>"
}
```

A Firebase API key names the project; it is not a secret, but it is still
kept out of the public repository. The four `KETOCLUB_FIREBASE_*` values
without a suffix are required; with any missing the build offers no
sign-in.

Build each platform with its file, beside the backend URL:

```bash
flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000 \
  --dart-define-from-file=config/firebase.web.json
flutter build apk --dart-define-from-file=config/firebase.android.json ...
flutter build ios --dart-define-from-file=config/firebase.ios.json ...
```

## 4. Platform steps that touch the repository once

These hold project-specific (not secret) values, so they are a small
commit of their own once the project exists:

- **Android**: add the SHA-1 and SHA-256 of the debug key, the release
  key and, once on Play, the Play App Signing key to the Android app in
  Firebase → Project settings (Google sign-in fails with
  `clientConfigurationError` without them).
- **iOS**: in `ios/Runner/Info.plist`, add a `CFBundleURLTypes` entry whose
  URL scheme is the **reversed** iOS client id
  (`com.googleusercontent.apps.<…>`), for Google's sign-in to return to
  the app.
- **iOS, Apple, later**: in Xcode, Runner → Signing & Capabilities →
  **+ Sign in with Apple** (it writes `Runner.entitlements`).
- **Brand assets**: the sign-in sheet's Google button uses a plain icon.
  Google's branding guidelines ask for the official "G" mark; Apple's
  button already uses the Apple glyph. Swap the Google icon before a store
  release.

## 5. The backend

- Set `FIREBASE_PROJECT_ID=<project-id>` on the server (`backend/.env`, or
  the Cloud Run service's environment). A read of the caller's own profile
  needs no permission: firebase-admin checks the ID token against Google's
  public certificates. It does need credentials to be there at all, or it
  answers `503 identityUnavailable`: Cloud Run has them, and a local server
  needs the login below.
- **Contributing** (a menu upload, a suggestion, a profile save) also asks
  Firebase whether the sign-in was revoked (D52), which is a lookup of the
  user and needs credentials: the permission `firebaseauth.users.get`. On
  Cloud Run, `deploy/cloud-run/setup.sh` gives it to the service's identity
  with **Firebase Authentication Viewer** (`roles/firebaseauth.viewer`) and
  turns on the Identity Toolkit API (#762); run it again if the project was
  set up before 2026-12-22. Locally, `gcloud auth application-default
  login`. Without it every contribution answers `503 identityUnavailable`.
- **Deleting an account** also deletes the Firebase Auth user, which the
  viewer role does **not** allow; Apple requires it to work. `setup.sh`
  makes a role with that one permission, `ketoclubAccountDeleter`, and
  gives it to the service's identity (#811). Run it again before anyone can
  sign in if the project was set up before 2026-12-23. By hand it is:

  ```bash
  gcloud iam roles create ketoclubAccountDeleter --project <project-id> \
    --title "Komeet account deletion" --permissions firebaseauth.users.delete
  gcloud projects add-iam-policy-binding <project-id> --condition None \
    --member "serviceAccount:ketoclub-backend@<project-id>.iam.gserviceaccount.com" \
    --role projects/<project-id>/roles/ketoclubAccountDeleter
  ```

  (`roles/firebaseauth.admin` holds it too, with every other right over
  users and sign-in settings.) Without it, `DELETE /v1/me` deletes the
  profile row and answers `503 identityUnavailable`; the app says so and
  the person can try again.
- The users live beside the store's other data (D47): the `user_accounts`
  table of `DATABASE_URL` with `STORE_BACKEND=sql` (the default), one
  `users/{uid}` document each with `STORE_BACKEND=firestore`. The
  Firestore rules already deny every client; only the backend reads them.

## 6. Check it end to end

1. Start the backend with `FIREBASE_PROJECT_ID` set.
2. Run the web build with both define sets above, open Settings →
   Account → Sign in → Continue with Google.
3. Pick a nickname, Save; the backend's `user_accounts` row shows it.
4. Sign out, sign in again: the nickname is still there.
5. Delete account: the row is gone, the user is gone from Firebase →
   Authentication → Users, and the person's suggestions stay with no
   `author_uid` (shown as "anonymous"; the owner's decision of 2026-12-16).
6. Repeat on Android and on an iPhone with Google. Once Apple is on, repeat
   on an iPhone and on the web with Apple.

Until this has been done, accounts are proven against fakes and a patched
firebase-admin only (`architecture.md` D50, "Cost").

## 7. App Check on the writes (D52)

App Check lets the backend tell Komeet's own app from a script: on the
writes, such as a menu upload (`POST /v1/menus`), a profile save
(`PUT /v1/me`) and a code for a pass (`POST /v1/me/pass`), the app sends a short-lived token in `X-Firebase-AppCheck`
that Firebase gives only to the real app on a device that passed its
check. It names the app, never the person. Reads, scans and deleting an
account never send or need one. It raises the cost of abuse; a rooted
phone can still mint tokens.

**In the Firebase console** (Build → App Check → Apps), register each app:

- **Android**: **Play Integrity**. In the Play Console, link the Google
  Cloud project under Release → App integrity, and add the app's SHA-256
  fingerprints in Firebase if step 4 has not already.
- **iOS**: **App Attest** (iOS 14 and later; the app falls back to
  DeviceCheck on older devices, so register **DeviceCheck** too, with an
  Apple DeviceCheck key). In Xcode, Runner → Signing & Capabilities →
  **+ App Attest**, environment `production` for a store build.
- **Web**: **reCAPTCHA v3**. Create a v3 site key for the web build's
  domains, `<your web project>.web.app`, `<your web project>.firebaseapp.com`,
  the custom domain and `localhost`, at
  <https://www.google.com/recaptcha/admin>, paste its secret into Firebase,
  and keep the **site key** for the build (the GitHub
  variable `KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY`, `docs/DEPLOY_WEB.md`).
- Leave **Enforcement** off for Authentication and Firestore in the
  console: the backend decides, below.
- **Debug builds** use the debug providers. The first run prints a debug
  token (Android logcat, the Xcode console, or the browser console on the
  web); add it under App Check → Apps → ⋮ → **Manage debug tokens**.

**In the build**, beside the step 3 values:

```json
{
  "KETOCLUB_FIREBASE_APP_CHECK": "true"
}
```

in the Android and iOS files, and in the web file:

```json
{
  "KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY": "<reCAPTCHA v3 site key>"
}
```

The site key is public (every page carries it) but is kept out of git like
the rest. With neither value a build sends no token, and nothing starts:
the app starts Firebase and App Check only when a write is about to go,
never at launch. A token that cannot be had within 5 seconds is no token;
the write still goes out and the backend decides.

**On the backend**, `APP_CHECK_MODE` (needs `FIREBASE_PROJECT_ID`):

1. Ship the builds with App Check on, and set `APP_CHECK_MODE=monitor`
   (the Cloud Run deploy's default since the owner's decision of
   2026-12-16, D60).
   `GET /v1/admin/metrics` then counts each write's token under
   `app_check`: `valid`, `invalid`, `missing`, `unavailable`. Nothing is
   refused.
2. About two weeks after launch, once old app versions have aged out and
   `missing` and `invalid` are near zero (only scripts and very old
   installs), set `APP_CHECK_MODE=enforce-writes`
   (`docs/DEPLOY_CLOUD_RUN.md` section 15: the dates, reading the
   counters, the switch): a write without a valid token is
   `401 appCheckRequired` (the app says it could not confirm it is the
   official app, and keeps the person signed in).
3. `APP_CHECK_MODE=off` is the kill switch: the header is not even read.

No App Check token has been issued or verified for real yet: the app side
is proven against fakes and the backend against a fake verifier and a
patched firebase-admin.
