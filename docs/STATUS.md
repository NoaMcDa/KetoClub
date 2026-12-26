# What is not built, and what nobody has verified

Updated 2026-12-24. This page moved here from `CLAUDE.md` (#820), without the
items that are no longer true. Do not report anything below as working. When an
item is built or verified, delete it here in the same pull request. The plan to
the launch is GitHub epic #851.

## Not built yet

**Menus**

- English menus get no verdicts (D40). They are planned, after a small check
  (D86). A menu in another language than Hebrew does not either.
- Tabit and Ontopo menus cannot be read. A table's QR code that leads to Tabit
  says so (#176). Wolt and 10bis are left out on purpose (D39, D61).
- Nothing on the device reads photos or PDFs. A build with no backend, or a backend
  with no Tesseract, says that photos are not available yet (D33).
- The app cannot answer questions about a menu. That feature was removed (D32).

**The dietary preferences other than keto (D64)**

- The app side and the server route are built and off. Claude Haiku 5.5 was
  chosen to read the dish facts on 2026-12-24, after it passed a check that ran outside
  the app (D93, #836). It must pass once more through the server's own route before it
  is switched on. The app and its server have never sent a paid request. The chosen
  way to the model is Anthropic's own API with a key (D95). The route through the
  server's own Google project is written too, and off (D81).
- The wording of the instructions that the server sends now, the sixth, has not been
  measured (D99).
- Keton does not know the new facts, so only a paid model can fill them.
- The device has rules for keto only. With no facts, the other preferences show no
  verdicts and the reason.
- The word "Cheese" in the lactose note, when the menu names no cheese, is a draft
  (D78).
- With keto chosen alone, the app shows Keton's own analysis, which does not follow
  the bread rule (D80). A build that reads dish facts answers keto from them (D82),
  and the first upload is planned that way (D95). It is off, and it has run against
  stand-ins only. In the last check the model's keto answers were right on 90.1% of
  the dishes. Nobody has run Keton on the same ones (D93, #847), and the cost is an
  estimate. The sentence that names the company is a draft.

**Keton**

- Delivery mode (#542). Choosing dishes to train Keton on was dropped (#543, D103).
- A measurement on dishes that mix Hebrew and English (#534). Running it on a phone
  is research only (#508).
- The owner has not approved the legend for a Keton menu, the note on a scan's pages
  and the waiter line for an adjustable drink (#558).

**Accounts, community and money**

- A way to pay for a pass (D97). The count of new menus, the pass and the money kept
  for it are built and off (D105). Nobody can be charged today.
- Kitchen tips about a restaurant (#661), and four filters on the map: the kind of
  restaurant, open now, confirmed by diners, and places I liked (#654).
- Sync across devices (#658, D104) is built and switched off. It has never run with a
  real sign-in, a real Firestore or two real devices, and the owner has not approved
  the privacy text for it. No store product exists for Premium (D53), and the two
  in the code are names only.
- No store product exists for the tips either, and the web build has no tip address
  yet (`docs/TIPS_SETUP.md`). The owner's story on the Support page is a
  placeholder.
- Restaurant ratings, points and a list of top contributors (#661, #663).
- The owner approved the privacy policy and the terms on 2026-12-24. The
  lines added after that are approved too, and so is any change until the launch. No lawyer has
  read them. Their date is not filled in, and the web build stops until it is. The
  contact form has run only against Google's emulator (#659, D102).
- The app ids and store product ids are not settled for a release (D66, #844).
- The search for logos similar to the new one compared words and descriptions, not
  pictures. It found no other comet-shaped map pin, and it is not legal advice
  (D79, #869).

**Simplifications that are decided and not built**

- Firestore as the only database (D84), and one engine on the server (D85). Which
  engine stays is not decided.

**Hosting**

- Nothing is hosted. The scripts and the guides are ready: `docs/DEPLOY_CLOUD_RUN.md`
  for the backend, `docs/DEPLOY_WEB.md` for the web build. The two Google projects
  do not exist yet.

## Not verified

**Devices and browsers**

- **No phone, Android or iOS, has ever run this app.** The following have run
  against stand-ins only: the camera and photo pickers, the QR scanner, the location
  question, the brighter screen of the waiter card, shrinking a PDF, sign-in and
  purchases.
- The Hebrew texts of the iOS permission questions exist, but nobody has done the
  one step in Xcode that turns them on (`docs/RUNNING_IOS.md`). Until then a Hebrew
  iPhone may show them in English.
- The speed budgets need a real phone on a real network (#65,
  `docs/RELEASE.md` section 7).
- The web build has been walked in headless Chrome only: in CI, for the
  policy of D60, in the sweep of 2026-12-22 (#804) and at six phone and tablet
  sizes on 2026-12-24. Safari and Firefox are unseen. `docs/VISUAL_AUDIT.md` compared the screens with the designs, at the
  width of a phone, before the map became the first tab.

**Google Cloud and Firebase**

- **Nothing has run on Google Cloud.** The deploy scripts have run against a
  stand-in `gcloud` only: the cost cap and its switch, the alerts, the backups, the
  daily reminder and the approved deploy. `docs/DEPLOY_CLOUD_RUN.md` section 9 lists
  what is owed.
- **No real Firestore has been used.** The store is proven on SQL, in memory and on
  Google's emulator, which checks no security rules, indexes, expiry or quotas (D47).
- **No real Firebase project has been used** (D50, D52). No real sign-in, account
  deletion, App Check token or token check has run.
- **The free taste and the pass** (D105) are built and off. Passes cannot be paid for in
  the app, no real account has been counted, and the limit of a pass waits for the owner.
- **The server has asked no paid model**, neither through Anthropic's own API (D95)
  nor through the Google project (D75, D81). For the Google project it is not known:
  whether the project may use structured outputs with Claude, what Claude's terms
  and quota are there, and whether the $10 budget sees its cost. `docs/decisions/D81.md`
  has the owner's list.
- The container image has never held the real Keton bundle. Its size, its start-up
  time and Keton's speed in it are unmeasured.
- The server answers the map before Keton is loaded (D88). This was measured on a
  development machine with a stand-in bundle only. Not known on Cloud Run: how long
  the server takes to wake, how long the real bundle takes to load there, and
  whether the load goes on at all between two requests (#838).

**Between the app and a backend**

- No phone has talked to a backend, and nothing has talked to a hosted one. The
  following have run against stand-ins only:
  sharing a menu and the owner's review of a replacement (D46, D62), reports and
  suggestions (D57, D58), a report on a dish (D103), "it worked" counts (D54), the
  change of the map's tile provider from the server (D63), and the search for a name
  on the whole map (D101).
- OpenStreetMap's own tile server may be used for a public release, with no promise
  that it goes on (`docs/MAP_TILES_RESEARCH.md`, checked again on 2026-12-24). The
  server can switch to another one without a new version of the app. The key for the
  other one has not been requested.
- The street and restaurant searches have reached Photon from scripts and tests on a
  laptop, never from a phone. On 50 real names Photon found 9 of 17 in Tel Aviv, and
  3 of 33 in Jerusalem and Haifa (`docs/PLACE_SEARCH_RESEARCH.md`, 2026-12-24).
- The 42 city centres in the location picker are approximate.

**Reading and judging menus**

- **Keton has run on one Windows desktop only.** On its test dishes from
  Hebrew Wolt menus, 0.5.1 is right for 90.9%, 92.3% of its greens are right, and
  it called 2 red dishes green (`docs/KETON_0_5_1.md`). Time and memory were
  measured on that desktop too (`docs/KETON_BUDGET.md`), so
  `KETON_MAX_DISHES` is to be measured again if Keton goes to Cloud Run (D59, #838).
  The first upload goes without it (D95).
- **The photo and PDF reader has been measured on real pages on one Windows desktop
  only** (D33). It still loses dishes on photographs, and says so only when the page
  shows a sign of it (D106, measured on drawn menus and not on real ones). Turning a
  page and telling a notice from a menu (D111) were measured on drawn pages too. Its time on
  Cloud Run is unknown. In the container on a development machine, six photographs
  took about 12 s (`docs/DEPLOY_CLOUD_RUN.md` section 9).
- **Hard photos copied by a paid model are built and off** (D107). The model, Gemini 3.1
  Flash-Lite, was measured on 15 photos, but not through the server's own code, which has
  never sent one. Its thresholds are guesses. It waits for the first upload, a paid Google
  account, a paid test, new privacy wording and the owner's yes.
- Restaurant websites have been read once for real, from a laptop: on 2026-12-16 the
  seeding tool found 49 menus on 53 Tel Aviv sites, Keton judged 42 of them, and a
  local web build showed them on its map (`docs/SEED_FROM_WEBSITES.md`). The lists
  from OpenStreetMap and Overture have not been read end to end, and the app itself
  has never opened a site's menu in a browser or on a phone. Only the server reads
  sites (D73), so a build with no server opens none.
- The rules for the other diets were checked against dishes written by hand by their
  own author. No dietitian and no diner has read them (D64).

**The code**

- No person has reviewed it.
