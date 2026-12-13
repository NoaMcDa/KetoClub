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
(`docs/DEPLOY_CLOUD_RUN.md`), an Apple Developer account (for Sign in with
Apple), and the app ids already in the repository: Android
`club.keto.app`, iOS `club.keto.app`.

## 1. Add Firebase to the Google Cloud project

1. Open <https://console.firebase.google.com>, **Add project**, and pick
   the existing Google Cloud project (so Firebase and Cloud Run share one
   project id). Analytics is not needed; leave it off.
2. **Build → Authentication → Get started.**
3. **Settings → Authorized domains**: `localhost` is there already. Add the
   web build's own domain once it has one.

## 2. Turn on the two providers

**Google.** Authentication → Sign-in method → Google → Enable, pick the
support email, Save. Firebase makes an OAuth client called "Web client
(auto created by Google Service)": its **client id** is the
`KETOCLUB_GOOGLE_SERVER_CLIENT_ID` below.

**Apple.** In the Apple Developer portal:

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
of the repository.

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
  the app. In Xcode, Runner → Signing & Capabilities → **+ Sign in with
  Apple** (it writes `Runner.entitlements`).
- **Brand assets**: the sign-in sheet's Google button uses a plain icon.
  Google's branding guidelines ask for the official "G" mark; Apple's
  button already uses the Apple glyph. Swap the Google icon before a store
  release.

## 5. The backend

- Set `FIREBASE_PROJECT_ID=<project-id>` on the server (`backend/.env`, or
  the Cloud Run service's environment). That is all verification needs:
  firebase-admin checks each ID token against Google's public
  certificates.
- **Deleting an account** also deletes the Firebase Auth user, which
  needs credentials: on Cloud Run, grant the service's service account
  **Firebase Authentication Admin** (`roles/firebaseauth.admin`) on the
  project. Locally, `gcloud auth application-default login` with an
  account that may manage users. Without them, `DELETE /v1/me` deletes the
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
5. Delete account: the row is gone, and the user is gone from Firebase →
   Authentication → Users.
6. Repeat on an iPhone with Apple, and on Android with Google.

Until this has been done, accounts are proven against fakes and a patched
firebase-admin only (`architecture.md` D50, "Cost").
