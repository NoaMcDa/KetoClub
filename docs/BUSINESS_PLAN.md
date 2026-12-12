# KetoClub business plan

Written 2026-12-12. This is a plan, not a record of what is built. Prices,
user numbers and conversion rates are proposals and estimates until the owner
confirms them or a measurement replaces them; each is marked.

## 1. What KetoClub is

KetoClub tells a keto diner what to order in a restaurant. It reads a menu
(from Wolt, 10bis, a restaurant's website, a PDF or a photograph), marks each
dish "Order as-is", "With changes" or "Skip", and writes the line to say to the
waiter when a change fixes the dish.

The plan adds two things on top of that:

- **A map as the main page.** Every restaurant ever added is a pin with its
  keto score. A diner filters the map and opens a restaurant's menu from its
  pin.
- **A community.** Diners add menus of restaurants that no delivery platform
  lists, confirm dishes that worked, report wrong verdicts, leave tips and
  suggest changes.

## 2. Who it is for

- **Keto and low-carb diners in Israel**, first in one city. They eat out or
  order in a few times a week and use the app about once on those days.
- **Later, restaurants** that want keto diners to find them.

Usage is light: one menu on the days a person eats out. The plan is built
around that. It rules out pricing per use and it means the free tier must be
generous.

## 3. What it costs to run

KetoClub's own classifier, Keton, runs on a CPU. It needs no paid model tokens
(owner decision, #557, #537).

| Cost | Amount | Basis |
|---|---|---|
| Menu analysis on Google Cloud Run | $0 for roughly the first 9,000 menus a month, then about $0.0006 a menu | Free tier of 180,000 vCPU-seconds and 360,000 GiB-seconds a month; about $0.00003 a second for 1 vCPU with 2 GiB. Assumes 20 seconds a menu, which is not measured yet (#532) |
| Database for accounts and community content | $0 on a free tier at the start | Candidates and limits not checked yet |
| Store fee | 15% of each subscription | Apple and Google small-developer rate |
| Developer accounts | About $99 a year (Apple), $25 once (Google) | Approximate |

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

A menu one user opened is cached, so the next user who opens it costs nothing.

**Capping the bill.** Cloud Run is set to at most one instance. The worst case
is then one server busy all month, about $70. A budget alert warns by email;
it does not stop charges on its own.

## 4. What users pay

Free use is the way the app gathers users, and a free user costs almost
nothing. Payment is for convenience, on a yearly plan.

| Tier | Includes | Proposed price |
|---|---|---|
| Free | The map, unlimited Wolt, 10bis and website menus, the waiter card, every community feature, history on the device, 5 photo or PDF scans a month | ₪0 |
| Premium | Unlimited scans, history backed up and synced across devices, kept menus that never expire, personal carb limit and dietary rules, delivery mode | About ₪49 a year or ₪9.90 a month |

Rules:

- **Contributing is always free.** What diners add is what makes the map worth
  opening, so it never sits behind payment.
- **No pay-per-scan credits.** Paying each time discourages a daily habit.
- **A long free trial.** Trials of 17 to 32 days convert 42.5% of the time,
  against 25.5% for trials under 4 days (RevenueCat, State of Subscription
  Apps 2026).

The prices and the 5-scan limit are proposals for the owner to confirm. The
app already has a paywall built for the allergens variant (#408), so Premium
is mostly store setup.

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

1. Launch in one city.
2. The owner adds PDF menus of real restaurants there before launch (#646).
3. Invite the existing keto audience first, and mark early contributors as
   founders.

## 8. What has to be built, in order

1. Finish what is open: merge the Keton work (#573), sign off the wording
   (#558), host the backend (#109, #171).
2. The map as the main page, with filters, and the "name the restaurant" step
   after a scan.
3. Personal history on the device: liked restaurants, dishes that worked.
4. Anonymous feedback: wrong-verdict reports (#543) and "I ordered this"
   confirmations.
5. Accounts, a hosted database, the privacy policy and account deletion.
6. Public contributions with a review queue: tips, ratings, suggested changes.
7. Premium.
8. Restaurant pages.

Steps 2 to 4 need no user accounts. Step 5 reverses a rule of the current
architecture, that the server keeps no record of any user (`architecture.md`
D24), and needs its own decision entry.

## 9. Risks

- **Empty map.** Covered by section 7; still the largest risk.
- **Unmeasured server time.** Every cost figure assumes 20 seconds a menu. If
  Keton is slower, costs rise in proportion and stay small.
- **Moderation load.** Every contribution is reviewed at the start, by one
  person. Trusted contributors must be able to skip the queue before the
  community grows.
- **Menu sources.** Wolt and 10bis can change or block their endpoints. Menus
  added by diners reduce that dependence.
- **Store review.** Apps with user content must offer reporting, blocking and
  account deletion.
- **Health claims.** Verdicts are estimates, not medical advice, and the app
  must keep saying so.

## 10. Decisions still open

- Is an account required to contribute, or only to sync history?
- Which sign-in methods?
- Are contributions shown with a nickname or anonymously?
- Who approves content at the start?
- Which city launches first?
- Is Premium ₪49 a year, and how long is the trial?
- Does the community stay free forever, as a public promise?

## Sources

- Google Cloud Run pricing: https://cloud.google.com/run/pricing/
- Claude API pricing: https://platform.claude.com/docs/en/about-claude/pricing
- RevenueCat, State of Subscription Apps 2026:
  https://revenuecat.com/blog/growth/subscription-app-trends-benchmarks-2026
- App store fees: https://www.revenuecat.com/blog/engineering/app-store-fees
- Yuka's pricing and revenue, as reported by a competing app's write-up, so
  approximate:
  https://nutriscan.app/blog/posts/is-yuka-free-2026-premium-pricing-32eae3fdda
