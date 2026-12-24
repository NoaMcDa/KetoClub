# The app (`lib/`)

Read `/CLAUDE.md` first. The file tree with a line on each file is
`architecture.md` section 5.

Every file under `lib/` is searched for a list of forbidden names, this one
included. The list is `_forbiddenEverywhere` in
`test/architecture/import_rules_test.dart`. `no_language_model_test.dart` beside it
holds the names of removed classes that may not come back.

## Structure

- A file imports only its own layer or a lower one: `models` and `l10n`,
  `utils`, `services`, `state`, then `widgets` and `theme`, then `screens`,
  `app.dart`, `di.dart`. Sub-folders of `services/` have ranks too. A new one
  needs a rank in `test/architecture/import_rules_test.dart`.
- `di.dart` is the only file that constructs a concrete service and reads a
  `KETOCLUB_*` define (Firebase's are parsed in `firebase_config.dart`).
- Nothing that `di.dart` calls may do plugin work, such as opening Hive or
  starting Firebase. Pass a closure that runs on first use. `di_test` checks it.
- Each backend route, outside host and plugin is named in one file, listed in
  `_boundaries` in the same architecture test. A new route or plugin needs its
  entry there.
- `services/` imports neither `dart:io`, which breaks the web build, nor
  `package:flutter/services.dart`. So catch `ClientException`, not
  `SocketException`, and never name `PlatformException`.
- `package:flutter/material.dart` is deprecated in this SDK. Each import of it
  carries two lines above it: a reason, then
  `// ignore: deprecated_member_use`. `analysis_options.yaml` says why.
- `material.dart` exports its own `MenuController`. Import it with
  `hide MenuController` where you need ours from `state/`.

## Results and failures

- A call at a service boundary answers a sealed result and never throws.
- Every failure reason is distinct and has its own words. Two causes never share
  a reason or a message, and a test compares the messages in both languages.
- The `switch`es over failure reasons have no `default`, so that a new reason is
  placed on purpose.
- Only the server reads a restaurant's website (D73). No file here fetches a
  site. With no backend address the adapter answers `websiteNoServer`, without
  the analysis consent `websiteNoConsent`, and both send nothing. When the server
  cannot answer, the page puts "Paste or scan a menu" first.
- A failed `/v1/classify` falls back to the device's rules, with the reason kept
  so that the screen can say why. The exceptions are `noDishesFound`,
  `unsupportedLanguage` and `otherLanguage`, which are the answer (D40). A result
  the server itself stamped "rules" is an answer too, and is not asked for again.
- A scan has no fallback: the phone has no reader for photos or PDFs (D33).
- A menu is one request, never one request per dish (D6).
- An analysis from the backend is untrusted input. `MenuAnalysed.tryFrom` answers
  null for one it cannot read, and never throws. The device then judges the menu
  itself.
- Nothing asks `Connectivity` before a request: the request is the probe (D10,
  D11). Only a request that got no answer asks it, to say "offline" rather than
  "the server is down". The offline banner asks it too.
- A Wolt or 10bis link answers `platformNotRead`: Komeet does not read the
  platform on any device (D61).

## Judging dishes

- **Dart's `\b` knows ASCII only.** `RegExp(r'\bפסטה\b')` matches nothing, so a
  Hebrew word list built that way is dead while the English tests pass. Hebrew
  triggers use Unicode lookarounds: loose on the left, where Hebrew joins
  prefixes, and strict on the right.
- After a change to `utils/constants.dart`, the normaliser, the rules, the menu
  language or the pasted-text reader, run the golden steps in `/CLAUDE.md`. A new trigger word must also be
  in the word bank, with the facts it explains, written by hand.
- An English base that is never keto matches its own plural. Do not add plural
  entries (#274).
- Give the classifier a menu, not a bare list of dishes: a drink takes its
  verdict from its heading (D30).
- A base that is never keto is looked for in the dish's name and description
  only. In an option it means "choose the other one". An option that removes
  something ("no onions") is not an ingredient (D14).
- What a line is (food, drink, extra or notice) is computed in
  `utils/dish_kind.dart` and never stored. Count verdicts only through
  `VerdictCounts.of` (D21).
- The line for the waiter is `AnalysedDish.modification`. It is in the menu's
  language, because it is read aloud there. The reason is shown in the app's
  language (D41).
- Keton's sentences live in `utils/constants.dart` though only the server uses
  them. A change to their wording follows the golden steps too.
- Ask an engine what it is through `AnalysisEngine.countsAsAnalysis`. Do not
  test its type (#518).
- The rules for the other diets, `utils/diet_rules.dart`, are a port of the
  Python ones. A change starts in `backend/app/facts/` (D64). With no facts the
  menu shows no verdicts, and never keto's under another preference's name. Keto
  alone comes from the facts where `MenuFactsService.answersKeto` says so, and from
  the classifier when there are none (D82).

## What is kept on the device

- A scan or a paste is addressed by a fingerprint of its content, never by the
  clock (D23). The scanned pages stay in memory only.
- "In the cache" is not "visited". Only `MenuController` records a visit, when a
  person opens a menu, and the Recent list shows the visits.
- A menu's restaurant is kept in the visit history (`VisitEntry.place`), not on
  the `Menu`. `MenuController.namePlace` is the first upload to the map, and it
  needs a signed-in person and their tick (D46, D62). A rename uploads nothing.
- "My places" and the notes are sent only by `HistorySyncController`, when the person
  switched sync on (D104). A test lists the files that may import the store (D45).
  Change them only through `MyPlacesStore` and `NotesStore` from `AppDependencies`, or
  the other devices never hear of it.
- How a typed name matches a restaurant is `utils/restaurant_name_search.dart`,
  and again `app/services/map_search.py` in the backend. Change both, and add a case
  to `test/fixtures/map/name_search.json`, which both read (D101).
- `KnownPlace.id` is stored on devices. Never change or reuse one. The chosen
  city and the chosen street are never both set, so write them together, through
  `RestaurantMapController._saveChoice` (D26, D28).
- The street search and the search for a menu's restaurant, which both reach
  Photon, run only when the person asks, never while they type (D28, D46). The
  map's search by name asks Komeet's server alone, a moment after the typing
  stops (D101). The rule that removes double streets is
  written twice, in `photon_place_mapper.dart` and in the backend's
  `services/places.py`.
- A sign-in starts on a tap, never at launch: `AccountHintStore` says whether
  there is a session to restore. The app never keeps or logs the token or the
  uid, and never reads a name or an email from Google or Apple (D50).
- `POST /v1/facts` goes first with no token, and once more with it only when the
  server answers that a new menu needs an account (D105). Keep that order: with the
  token on every request the server would learn what each person reads.

## Screens

- Open every sheet with `showKetoClubSheet`, never `showModalBottomSheet`, and
  give `showDialog` `traversalEdgeBehavior: kModalTraversalEdgeBehavior`.
  Otherwise Tab leaves the app on the web, and Escape stops working (#643). No
  test checks this.
- A control with a hand-written label needs `ControlSemantics`, not a bare
  `Semantics(excludeSemantics: true)`, which also hides the control from the
  keyboard on the web (#642). Pass `onTap` too.
- No text literal reaches `Text()`, and no colour is written outside `theme/`.
  Tests check both. New copy goes in both ARB files, then run
  `flutter gen-l10n` and commit `l10n/generated/`.
- The privacy policy and the terms are the owner's texts in `assets/legal/`, in
  two languages. Change no word there without her yes, and never write the name
  of the person who runs Komeet in them: `{operator}` is filled in from the build
  (D102). When what the app sends or keeps changes, the policy must change too.
- Hebrew copy follows `test/l10n/hebrew_wording_test.dart`: buttons are action
  nouns, the diet is "קיטו", the app is "Komeet". Use directional insets and
  alignment, never left and right.
- The app builds its own navigator, `BrowserHistoryNavigator`, which writes the
  browser's history from the names of the open pages (D67). A sheet, a dialog or
  a page with no name gets no step. Never give `MaterialApp` a route or set
  `reportsRouteUpdateToEngine`: Forward stops working.
- The loader is drawn twice, in `widgets/comet_landing.dart` and in
  `web/index.html` with `web/splash.css`. Change both (D79). The logo is drawn
  twice too, in `widgets/komeet_mark.dart` and in `assets/icon/komeet_mark.svg`,
  which every icon file is made from (`tool/generate_brand_assets.cjs`).
- Tips and Premium never share a prompt, and the app never asks for a tip on its
  own (D51, D53). A Premium gate goes in `utils/premium_gates.dart`.
