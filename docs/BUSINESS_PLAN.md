# Komeet business plan

Written 2026-12-12, updated 2026-12-23. This is a plan, not a record of what is
built: that is `docs/STATUS.md`. User numbers and conversion rates are estimates
until a measurement replaces them; each is marked. The product was called KetoClub
until December 2026 ([D66](decisions/D66.md)).

## 1. What Komeet is

Komeet tells a diner what to order in a restaurant. It reads a menu, marks each dish
"Order as-is", "With changes" or "Skip", and writes the line to say to the waiter
when a change fixes the dish.

**Menus come from people and from restaurants themselves**: text a diner pastes, a
photo, a PDF, a restaurant's own website, a QR code that leads to it, and the map.
They do not come from Wolt, 10bis or any other ordering platform
([D39](decisions/D39.md), [D61](decisions/D61.md)).

**It answers for keto today.** Twelve more dietary preferences, from low carb to
vegan and gluten-free, are built and switched off
([D64](decisions/D64.md)). They need a paid model that reads what is in each dish,
and no model has passed the check yet
([D85](decisions/D85.md)). Switching them on is what takes Komeet beyond keto diners.

Two things sit on top of that. Both are built, and nothing is online yet:

- **A map as the main page.** Every restaurant ever added is a pin with its
  keto score. A diner filters the map and opens a restaurant's menu from its
  pin.
- **A community.** Diners add menus of restaurants, confirm dishes that worked,
  report wrong verdicts and suggest changes. Ratings are not built (#661).

**The web launches first, with the community features on. The app stores come
later** ([D83](decisions/D83.md)).

## 2. Who it is for

- **Keto and low-carb diners in Israel**, first in one city. They eat out
  a few times a week and use the app about once on those days.
- **Then diners with the other preferences**, once those are switched on. The app is
  not for allergies, and must keep saying so.
- **Later, restaurants** that want keto diners to find them.

Usage is light: one menu on the days a person eats out. The plan is built
around that. It rules out pricing per use and it means the free tier must be
generous.

## 3. What it costs to run

Komeet's own classifier, Keton, runs on a CPU and needs no paid model tokens
(owner decision, #557, #537). It answers keto only. The other preferences need the
paid model, which is held to a limit of its own (below). One of the two will be
chosen for the server ([D85](decisions/D85.md)); the figures here are for Keton.

| Cost | Amount | Basis |
|---|---|---|
| Menu analysis on Google Cloud Run | $0 for roughly the first 9,000 menus a month, then about $0.0006 a menu | Free tier of 180,000 vCPU-seconds and 360,000 GiB-seconds a month; about $0.00003 a second for 1 vCPU with 2 GiB. Assumes 20 seconds a menu, which is not measured yet (#532) |
| Database for accounts and community content | $0 on a free tier at the start | Firestore (owner decision, 2026-12-13): 50,000 reads, 20,000 writes and 1 GiB free a day; Keton's prediction log is kept 90 days and fits inside it |
| Paid model for the other preferences | $0 while it is off. When on, about 1 to 7 cents a menu depending on the model, and at most $7 a month | An estimate from the model check of 2026-12-23 (#836). The server stops asking at $7 (`FACTS_MONTHLY_BUDGET_USD`, [D65](decisions/D65.md)) |
| Store fee | 15% of each subscription | Apple and Google small-developer rate. Not needed for the web |
| Developer accounts | About $99 a year (Apple), $25 once (Google) | Approximate. Not needed for the web |

For comparison, the same menu through a paid model API costs about $0.004
(Claude Haiku 5.5 at $0.10 and $0.50 per million input and output tokens,
estimating 8,000 input and 6,000 output tokens a menu). Running Keton is
about a seventh of that once past the free tier.

Estimated monthly cost by size, at 10 new menus per user a month:

| Users a month | Cloud Run with Keton | Paid model API |
|---|---|---|
| 100 | $0 | about $4 |
| 1,000 | about $1 | about $40 |
| 10,000 | about $53 | about $400 |

A menu that was analysed is kept for 7 days, so the next person who opens the same menu
costs nothing.

**Capping the bill.** Cloud Run is set to at most one instance. The worst case
is then one server busy all month, about $70. A budget of **$10 a month**
warns by email at 50%, 90% and 100%, and at 100% a kill switch **shuts the
server down** until the owner reopens it (owner decision, 2026-12-16): the
app's reads then fail until it is reopened or the month turns. Google reports
cost hours late, so a month can end a little over the budget, about $12.50
at worst (`docs/DEPLOY_CLOUD_RUN.md`). Billing stays linked; nothing is
deleted. The $10 is one limit for everything: the paid model's $7 is inside it.
Nothing is deployed without the owner's approval each time
([D65](decisions/D65.md)).

**The web app** is hosted on Google Firebase Hosting, in a project with no
billing account: it costs nothing and pauses at 10 GB sent in a month (owner
decision, 2026-12-23).

## 4. What users pay

Free use is the way the app gathers users, and a free user costs almost
nothing. Payment is for convenience, on a yearly plan.

| Tier | Includes | Proposed price |
|---|---|---|
| Free | The map, unlimited menus and scans, the waiter card, every community feature, history on the device | ₪0 |
| Premium (off, not sold) | History backed up and synced across devices, offline use, advanced filters | About ₪49 a year or ₪9.90 a month |
| Tip | "Buy me a coffee": ₪5, ₪10 or ₪20, unlocks nothing (#676) | Optional |

Rules:

- **Contributing is always free, and the community stays free forever.**
  This is a public promise (owner decision, 2026-12-13). What diners add is
  what makes the map worth opening, so it never sits behind payment.
- **Scans are unlimited for everyone.** Premium sells convenience, never the scan
  itself. Keto analysis costs nothing at the start (#537). The other preferences
  stop for the month when the paid model's $7 is spent, and keto goes on.
- **Tips are personal and never pushy.** A "Support Komeet" row in Settings, under
  About, opens the owner's story. The app never offers it
  on its own: the one-time card after a diner's first dish that "worked for
  me" was dropped (owner decision, 2026-12-16). Tips and Premium never share a
  prompt. In the phone apps a tip is an in-app purchase, as the stores
  require; the web links to an outside page ([D51](decisions/D51.md)).
- **No pay-per-scan credits.** Paying each time discourages a daily habit.
- **A long free trial.** Trials of 17 to 32 days convert 42.5% of the time,
  against 25.5% for trials under 4 days (RevenueCat, State of Subscription
  Apps 2026).

The owner confirmed the prices on 2026-12-13, and set the details on 2026-12-17: ₪49.90
a year, ₪9.90 a month and a 7-day trial on the yearly plan
([D53](decisions/D53.md)). The Premium page is built and cannot appear in a web build or
a released build ([D76](decisions/D76.md)). Premium switches on only together with
sync, which is not built.

## 5. What it could earn

In freemium apps about 2% of people who start a trial end up paying
(RevenueCat 2026). At ₪49 a year:

| Users | Paying (2%) | Revenue a year, before the 15% store fee |
|---|---|---|
| 1,000 | 20 | about ₪1,000 |
| 10,000 | 200 | about ₪10,000 |
| 100,000 | 2,000 | about ₪100,000 |

Subscriptions cover the running costs from the start but are not an income at
a small size. For reference, Yuka, a free food scanner with one optional
yearly plan of $10 to $20, reported about $7 million from Premium in 2024 with
tens of millions of users.

## 6. Where the larger income is

1. **Restaurants.** A restaurant claims its page, confirms its keto dishes and
   earns a "keto-friendly" badge. Claiming is free at first. A paid listing or
   featured placement follows once there are enough diners to make it worth
   paying for.
2. **Affiliate links** to keto products and meal services, clearly marked.
3. **Content.** The app's data makes articles such as "the ten most
   keto-friendly restaurants in a city", which bring new users.

## 7. How it grows

Each contribution makes the map more useful to the next diner, and each new
diner can contribute. The risk is the empty start: a map with no pins gives
nobody a reason to join. The plan for that:

1. Launch in Tel Aviv, with at least 30 restaurants on the map (owner
   decision, 2026-12-13).
2. A script reads menus from restaurants' own websites, listed from
   OpenStreetMap and Overture Maps' open data, and the owner approves each
   one before it becomes a pin (#674). The owner adds PDF menus for the rest
   (#646). No pin comes from Wolt or 10bis data (#675).
3. Invite the existing keto audience first, and mark early contributors as
   founders.

## 8. What has to be done, in order

1. **Launch the web.** The code is ready; nothing is online. The owner's steps are in
   `docs/LAUNCH_SETUP.md` and the checklist is `docs/RELEASE.md`.
2. **Choose the engine** ([D85](decisions/D85.md)), and with it whether the other
   dietary preferences are switched on.
3. **English menus**, after a small check ([D86](decisions/D86.md)).
4. **The app stores**, which need a developer account, a real phone and a legal
   check.
5. **Premium**, together with sync.
6. **Ratings (#661), then restaurant pages that a restaurant can claim.**

Built already: the map with filters, naming a restaurant after a scan, My places on
the device, "it worked" counts, reports, suggestions, the review queue, accounts and
account deletion. The server keeps a small record of a contributor only
([D50](decisions/D50.md)); everyone else has none.

## 9. Risks

- **Empty map.** Covered by section 7; still the largest risk.
- **Unmeasured server time.** Every cost figure assumes 20 seconds a menu. If
  Keton is slower, costs rise in proportion and stay small.
- **No engine chosen.** No paid model has passed the check for the other
  preferences (#836). Until the owner chooses one, Komeet is a keto app.
- **Reaching a limit.** At $10 the server closes until the owner reopens it, and past
  10 GB in a month the site pauses. A good month could therefore stop the app.
- **Moderation load.** The owner reviews within 48 hours at the start. A
  newly named scan shows at once with a report button; edits to an existing
  restaurant wait in the queue. Trusted contributors must be able to skip the queue before the
  community grows.
- **Menu sources.** The map depends on people sharing menus and on what restaurants
  publish on their own websites. Many websites cannot be read, and a stored menu
  grows old.
- **Store review.** Apps with user content must offer reporting, blocking and
  account deletion.
- **Health claims.** Verdicts are estimates, not medical advice, and the app
  must keep saying so.

## 10. Decisions

All the open decisions were answered by the owner on 2026-12-13 and are
recorded in #649:

- An account is needed only to contribute; browsing, scanning and personal
  history need none. Sign-in is with Google only at launch
  ([D70](decisions/D70.md)); Apple sign-in waits for the iPhone app.
- Contributors choose a nickname or stay anonymous.
- The owner approves content within 48 hours.
- Tel Aviv launches first, with at least 30 restaurants.
- Premium is about ₪49 a year or ₪9.90 a month; scans stay unlimited; tips
  sit beside it.
- The community stays free forever, as a public promise.
- Hosting starts on Google Cloud Run and Firestore in the Tel Aviv region;
  Keton moves to a fixed-price server once the bill passes about €6 a month.

Answered on 2026-12-16 (`architecture.md` D60):

- The budget is $10 a month; reaching it shuts the server down (reversible,
  billing never detached).
- App Check starts in monitor mode and is enforced on writes about two weeks
  after launch.
- The web app is hosted on Firebase Hosting (2026-12-23).
- Chain restaurants' published nutrition (#183) is dropped: the app does not
  plan a chain-menu feature.

## Sources

- Google Cloud Run pricing: https://cloud.google.com/run/pricing/
- Claude API pricing: https://platform.claude.com/docs/en/about-claude/pricing
- RevenueCat, State of Subscription Apps 2026:
  https://revenuecat.com/blog/growth/subscription-app-trends-benchmarks-2026
- App store fees: https://www.revenuecat.com/blog/engineering/app-store-fees
- Yuka's pricing and revenue, as reported by a competing app's write-up, so
  approximate:
  https://nutriscan.app/blog/posts/is-yuka-free-2026-premium-pricing-32eae3fdda
