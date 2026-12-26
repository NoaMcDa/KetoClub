# Komeet's important decisions

The decisions that shape Komeet, on one page, as they stood on **2026-12-24**.

This page is a summary. The record is `docs/decisions/`: one file for each
decision, with the reasons, the cost and what nobody has verified. The full list
of all of them, with how much of each still holds, is `architecture.md`
section 14. "D65" here is `docs/decisions/D65.md`. Where this page and a decision
file disagree, the file wins.

Add a line here when a new decision changes one of these tables, in the same
pull request as its `Dnn.md`.

## 1. The owner's standing rules

These hold for every task, and no plan or issue overrides them.

| Rule | Why | Where |
|---|---|---|
| Nothing is deployed, bought or switched on in a cloud service, and no paid model is asked, without the owner's yes for that one time. The cost and its maximum are stated first. An approved plan is not that yes | The budget comes first. A bill she cannot pay is the first threat | D65, D52 |
| Everything shares one limit of $10 a month. The paid model stops at $7 of it, and at $10 the server closes itself | Two separate limits of $10 could reach $20 in a bad month | D60, D65 |
| A wrong "order as it is" is the worst mistake. When in doubt, the answer is a change, a question or "not read". A dish that was not read is shown, never dropped | A diner trusts a green answer at the table | D90, D91, D106 |
| Nothing reads Wolt or 10bis, and none of their photos is shown | Their terms. A link to either opens a page that says so | D39, D61, D69 |
| The repository is public. It never holds the operator's name, a secret, the Keton model, a real menu, training data or anyone's personal details | Anyone can read it | D102, `CLAUDE.md` |
| The backend is an accelerator and never a dependency. With no server the app still answers keto with the rules on the device | The app must work offline and when the server is closed | D11, D25, D85 |

## 2. The product

| Decision | Why | Where |
|---|---|---|
| The app serves many ordinary, non-medical dietary preferences. Keto was the first; thirteen are built. No kosher feature, no calories, no medical diets | The owner's change of direction on 2026-12-22: stay on your way of eating without giving up eating out | D64 |
| The app is called **Komeet**, in Latin letters in Hebrew too. Internal names keep `ketoclub` | The name had to fit all the preferences, and is hardest to change after people arrive | D66 |
| The logo is a comet that is also a map pin. The loader is the comet landing on the map | A steak is the wrong first picture for a vegan, and green means "order as it is" | D79 |
| The restaurant map is the first tab. It opens on the middle of Tel Aviv at zoom 14, on pins | The first view should say which restaurants suit the person | D44, D100 |
| A name is searched on the whole map, not only the part on screen | | D101 |
| Hebrew menus first. An English menu gets a notice and no verdicts until a check passes | No engine has been shown to work on English menus | D40, D86 |
| Every answer is for eating in the restaurant, with a sentence to say to the waiter | A stricter answer for deliveries is still an open question | `architecture.md` 17.1 |

## 3. Who judges a dish

| Decision | Why | Where |
|---|---|---|
| The app itself calls no model provider. Only the server may, in one folder, and it is off | The owner removed Gemini completely on 2026-12-02: menu analysis should cost nothing to run | D32, D34 |
| A paid model may read **dish facts** only: one reading of a dish, the same for every diet. Each preference is then a short rule over the facts | One reading serves thirteen preferences, and a rule can be read, tested and corrected | D64, D77 |
| The model for the dish facts is **Claude Haiku 5.5**. The bar was fixed before the checks: at least 92% right, no dangerous answer, the cheapest model that passes wins. It passed the fifth check (93.0% of 171 new Hebrew dishes, none dangerous) | Four earlier checks passed no model | D93 |
| Haiku stays **off** until it passes once more through the server's own route, with the owner's yes for that run | The check did not ask the way the server asks | D93, D94 |
| Where a build reads dish facts, keto is answered from them too | One answer for a dish, whatever the preference | D82 |
| All thirteen preferences go up in the first upload, and Keton, our own trained model, does not. Haiku is reached at Anthropic with a key, with a $5 monthly limit there | No paid Google account is needed, so the server's project can stay in the free trial | D95 |
| One engine will be left on the server. Which one is not decided. The word rules on the device stay in every case, and Keton's file, code and documents are kept even if it is not chosen | Four engines are too many to keep right | D85 |
| The server never trusts an uploaded analysis. It stores the one it made itself | A false "all green" upload could change a restaurant's score on the map | D55 |
| The menu rules exist in Dart and in Python, and Dart is the source of truth. For the diet rules Python is | Two copies drift unless one is named | `CLAUDE.md` |

## 4. The diet rules

The full rules are `docs/DIET_PROFILES.md`. The owner answered every question in
them herself. The ones that surprise people:

| Decision | Where |
|---|---|
| Low carb is a budget of about 30 g a dish, not "keto with less" | D64 |
| Dairy free and lactose free are two settings. Mozzarella and hard cheese fit lactose free, with a note | D64, D78 |
| Pescatarian includes shellfish. "No shellfish" is a preference of its own | D64 |
| Cheese on a pizza cannot be asked off. A pizza whose cheese is not named does not fit lactose free | D64, D92 |
| A dish the menu describes only in part says "ask first", and the waiter hears what the text does say | D78, D89 |
| What the reader is not sure of becomes a question, never a guess | D90 |
| A dish the rules know nothing about gets no verdict | D91 |
| Cheese or egg as the main part is medium protein. Starters are not judged for protein. Usual milk that is not written is asked about. A pizza named for its meat does not fit vegetarians | D96 |
| A sour or salty sauce is asked about sugar. A sauce of fat, milk, egg, herbs or tahini is not, and neither is tomato sauce. A marinade is asked about only when a sweet word is written | D98 |
| The bread rule, and what the menu's own words (such as "vegan") settle | D80 |
| Waiter lines and notes are drafts until the owner approves the wording | D64 |

## 5. Where a menu comes from

| Decision | Why | Where |
|---|---|---|
| A menu comes from a photo, a PDF, pasted text, a table's QR code or the restaurant's own website | | D18, D19 |
| Photos and PDFs are read with no tokens: a PDF's text layer, else Tesseract. The second photo reader (Surya) was deleted | Reading must cost nothing | D33, D68 |
| Only the server reads a restaurant's website, slowly and by the site's robots rules | One polite reader, in one language | D19, D73 |
| A dish whose price was not read is still a dish | Dishes were lost from photographed menus | D106 |
| A photo that was hard to read can be copied by **Gemini 3.1 Flash-Lite**, after the person agrees. Every dish it copied says "check it on the menu". Built and off | On 15 photos the free reader found 166 of 271 dishes and Flash-Lite 260, at 0.22 cents a photo. It does not say when it is unsure | D107 |
| The first restaurants on the map come from their own websites, by a tool a person runs. The owner approves each one | At least 30 Tel Aviv restaurants at launch, with nothing from Wolt, 10bis or Google Places | D49 |

## 6. The map and the community

| Decision | Why | Where |
|---|---|---|
| A menu joins the map only when a signed-in person names the restaurant and shares it | | D46, D62 |
| A first menu of a place shows at once, with a report button. A change to a restaurant already on the map waits for the owner | The map must not be changed by a stranger | D57, D62 |
| One review queue. The owner decides within 48 hours, and gets an email for a report | | D57, D63 |
| A diner can report a dish that was marked wrong, by choices only, with no account | Only the diner at the table sees a wrong answer | D103 |
| "I ordered this and it worked" is shared as an anonymous count, by and for people who eat keto alone | A count does not say what the diner eats, so to a vegan it would prove nothing | D54, D110 |
| The map's restaurants also ship in a file beside the web app | A visitor should not wait for a sleeping server | D72 |
| The map pictures are OpenStreetMap's. The server can switch the provider with no new app version | Whether a public release may use them is not settled | D63 |

## 7. Accounts, privacy and the legal pages

| Decision | Why | Where |
|---|---|---|
| An account is needed only to contribute. Browsing, reading a menu and My places need none | | D50 |
| Sign-in is with Google only at launch. The Apple code stays, switched off | Apple sign-in needs a paid developer account | D70 |
| A contributor shows a nickname or stays anonymous, and can delete the account in the app | | D50 |
| What a person read, liked or noted stays on the device | | D45 |
| One exception, off by default: a signed-in person may switch on sync of what they liked, marked and noted. Opened menus, preferences and position never leave. When a pass ends, the copy is deleted after 90 days | People lose their history when they change a phone | D104 |
| No log line and no stored record holds an IP address, an install id, a token or an email. The install id leaves the device with a dish confirmation only | | D24, D74 |
| No consent banner. Using the app accepts the terms | | D42 |
| The privacy policy and the terms are the owner's texts, approved on 2026-12-24. The contact form stands apart from the server. No lawyer has read them | The form must still work on the day the $10 switch closes the server | D102 |

## 8. Money

| Decision | Why | Where |
|---|---|---|
| Komeet is not free without limit. Free for everyone: the map, every menu already on it, contributing, reporting, and a taste of 2 new menus. After that, a pass | Only a new menu costs money, because the paid model reads it. The map grows only if everyone can open it | D97 |
| A pass costs ₪49 a year for the first 100 people, ₪79 a year after them, or ₪14.90 for 30 days. It does not renew by itself, and it has a limit too | | D97 |
| "The community stays free forever" stands. "Unlimited scans" was withdrawn before it was ever said in public | | D97 |
| New menus are counted for each account, and a code from the owner opens a pass. The app sells nothing. Built and off (`MENU_PASS`) | How people will pay is not decided | D105 |
| A personal tip jar, never offered unasked | | D51 |
| Premium's groundwork stays switched off, and cannot appear in a web build or a released build | D97 replaced what it would sell | D53, D76 |

## 9. The cloud and security

Nothing is deployed. There is no store release, and no phone has run the app.

| Decision | Why | Where |
|---|---|---|
| The server runs on Google Cloud Run with Firestore. The web app is on Firebase Hosting, in a project of its own with no card | The free plan pauses and never bills | D47, D65 |
| A deploy starts by hand and waits for the owner's approval in GitHub. A merge to `main` can never reach the cloud | Her money rule | D65 |
| One command sets up the cloud, and the spending limit comes first | | D71 |
| The owner's order of what must not happen: a bill she cannot pay, then the map changed by someone else, then a contributor's privacy, then availability | It ranks every security choice | D52 |
| Ten security controls before the cloud goes live, among them security headers, App Check (monitored first), a guarded admin password, backups and scanning in CI | | D52, D60 |
| The server has five limits and at most 30 settings. No limit counts an install id | A caller can make up an install id, so such a limit stops only honest people | D74 |
| A route refuses an `Authorization` header unless it needs one | The server should not learn who reads what | D105, `CLAUDE.md` |
| One database, Firestore only. The SQL store is removed after the first upload has served a real menu | Everything stored is written and tested twice today | D84 |

## 10. The launch

| Decision | Why | Where |
|---|---|---|
| The web launches first. The app stores come later | The web costs nothing to publish. The stores ask for money first | D83 |
| The community features are on from the first day | The owner chose the full launch over a smaller one | D83 |
| Tel Aviv first, with at least 30 restaurants on the map | | D49 |
| The name stays Komeet. One talk with a professional comes before the first payment, the stores or registering the mark | No trademark check has been made | D66 |

## 11. How the work is done

| Decision | When |
|---|---|
| Every change goes through a branch and a pull request. Claude merges a pull request by itself once its checks pass. Deploys and paid steps still need the owner's own yes | 2026-12-12 |
| A plan, a design or a result that the owner must judge is shown to her as a page, before the work | 2026-12-23 |
| Questions that do not block the work go on one decisions page a day | 2026-12-24 |
| An iOS build does not hold up a merge. iOS builds run before a store release | 2026-12-24 |
| The model checks use real dishes from restaurants' own websites, labelled twice and locked before the run. A set that was used is never used again. These dishes never enter git | 2026-12-23 |
| A decision that changes how the app works gets a file in `docs/decisions/` and a row in `architecture.md` section 14 | Always |

## 12. Tried and dropped

So that nobody builds them again without a new decision.

| What | Dropped by |
|---|---|
| Client-only app with no server | D11 |
| Bring your own model key | D12 |
| Gemini for verdicts and for reading photos | D32, D33 |
| Reading Wolt and 10bis, on the server and then on the phone | D39, D61 |
| A quick score for menus the person never opened | D39 |
| The second photo reader, Surya | D68 |
| The web app on Cloudflare Pages, and a deploy after every merge | D65 |
| About 20 limits and 100 settings on the server | D74 |
| A free app whose Premium sells sync, offline use and filters | D97 |
| A first upload with keto only | D95 |

## 13. Decided but waiting, on 2026-12-24

| What | It waits for |
|---|---|
| The first upload | The owner's cloud setup steps (`docs/LAUNCH_SETUP.md`), the key for Haiku, the check through the server's own route, and her yes for each step |
| Which engine stays on the server (D85) | The owner, after Haiku has run on the server |
| English menus (D86) | A check with its own yes, and the owner's bar for it |
| The limit of a pass (D97, D105) | The owner. 30 new menus a month is a proposal |
| How people pay for a pass | The owner chooses a company to pay through |
| The date the privacy policy and the terms start (D102) | The owner. The web build stops until it is filled in |
| The app ids and the store product ids (D66) | Before the first store release |
| Firestore only (D84) | The first upload serving a real menu |
| Whose map pictures a public release uses | `architecture.md` 17.1, question 16 |

`docs/STATUS.md` lists what is not built and what nobody has verified.
