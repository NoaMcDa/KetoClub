# Restaurant pages: claiming a page, a keto-friendly badge and paid listings (#665)

Desk research of 2026-12-16. Nothing was signed up for, no restaurant was
contacted and no lawyer was asked. Every page below was read on 2026-12-16
unless the row says otherwise. Where a company's own help page could not be
read, the row says which third-party guide stands in for it.

Acceptance criterion 3, "three to five conversations with real restaurant
owners", is **not done**: it needs the owner. A short interview guide is at
the end, so the answers can be added to #665.

## The answer

Restaurant pages can start small and cost nothing to run, but they are worth
little before diners use the map (`docs/BUSINESS_PLAN.md` §6, build order
step 8). In order:

1. **Claiming, verified by hand.** A restaurant asks to claim its page; the
   owner calls the restaurant's public phone number (from its own website or
   OpenStreetMap, never a number the claimant gives) or visits, then marks the
   page claimed through the operator route. No new service, no SMS cost, no
   identity documents. Google, Tripadvisor and Yelp all verify through a
   channel the business already controls in public (its listed phone, its
   address, its website domain); this is the same idea done by a person.
2. **A badge KetoClub computes and nobody can buy or request.** It follows
   from published criteria over the menu KetoClub has read and, once #656
   exists, diners' confirmations. Claiming the page has no effect on it, as
   Tripadvisor's awards come from reviews and HappyCow's categories from a
   published menu rule.
3. **Paid listings only later, sold on the web, marked "פרסומת" with the
   restaurant's name, in a slot of their own.** Israeli law treats a paid
   promotion that a reasonable person could take for an editorial result as
   misleading advertising (Consumer Protection Law §7(c)), and the Consumer
   Protection Authority's own research found "פרסומת" plus the advertiser's
   name the clearest label. Payment never changes a score, a badge, the order
   of ordinary results or a diner's tip.

## How others prove a business owns its page

| Service | How ownership is proven | Cost to the business | Who decides the method | Sources (read 2026-12-16) |
|---|---|---|---|---|
| **Google Business Profile** | A code by phone call or text to the business number; an email; a recorded video; a live video call showing the place, signs and proof of management; a postcard with a 5-digit code to the address (arrives within 14 days, expires after 30); instant when the website is verified in Search Console | Free | Google: "Verification methods are automatically determined by Google and can't be changed." Review takes up to 5 business days | [Verify your business](https://support.google.com/business/answer/7107242?hl=en) |
| **Tripadvisor** | A call or text with a code to the phone number on the listing (not a personal phone); a credit card used for verification only; email "in select cases" | Free to claim | Tripadvisor; some instant, some a few business days | Tripadvisor's own help page refused the reader; from [BrightLocal's guide](https://www.brightlocal.com/learn/how-to-add-or-claim-your-tripadvisor-listing/) |
| **Yelp** | Phone verification to the listed number; failing that, a report to support with the business details | Free to claim | Yelp | [How do I claim a business page](https://biz.yelp.com/support-center/article/How-do-I-claim-a-business-page); third-party guides add a text or an email on the website's domain for some owners ([BrightLocal](https://www.brightlocal.com/learn/how-to-add-or-claim-a-yelp-business-listing/)) |
| **HappyCow** (closest to KetoClub: a diet-specific community map) | A member account claims the listing; usually within 5 business days. No separate identity step is described. Every new listing is reviewed by a person who checks location, hours and menu | Free ("completely free"); paid Partner Program on top | HappyCow's editors | HappyCow's pages render only in a browser; from search excerpts of [claim-listing](https://www.happycow.net/claim-listing) and [Wikipedia](https://en.wikipedia.org/wiki/HappyCow) |

What KetoClub already has for this: the restaurant's own website (D49 seeds
pins from it), often its public phone (website or OpenStreetMap), Google and
Apple sign-in for contributors (D50), the owner's 48-hour review queue (#649)
and an operator route guarded by `ADMIN_TOKEN` (D49).

### Options for KetoClub

| Method | Strength | Running cost | Work |
|---|---|---|---|
| **The owner calls the restaurant's public number**, or visits | Strong: the public number reaches the restaurant, not the claimant | $0; about 10 minutes of the owner's time per claim | A "Claim this page" request and an operator action |
| **A code on the restaurant's own website or Instagram bio**, checked by KetoClub | Strong for the website (the domain is the one D49 read); weaker for Instagram (anyone can open an account) | $0 | A code, a fetch of one page within robots.txt |
| **A sign-in link to an e-mail address on the website's domain** (Firebase e-mail link) | Strong where the restaurant has its own domain; many small places use Gmail | $0 (Firebase sends it) | E-mail sign-in, which #649 left for later |
| An SMS code | Medium: a mobile number is rarely the listed one | Paid per SMS (Firebase phone sign-in is not free, `docs/DATABASE_RESEARCH.md`) | Phone sign-in |
| Business documents (עוסק מורשה, a licence) | Medium: easy to forge, hard to check | $0 in money; personal data to store and protect | An upload and a review |

## What a keto-friendly badge needs to be trusted

What the comparable marks do:

- **Tripadvisor Travellers' Choice** comes from reviews alone: "the quality and
  quantity of traveller reviews and ratings ... over a 12-month period", with
  a minimum number of reviews, a minimum rating, 12 months listed, and
  exclusion for "fraudulent review submissions, intimidation of users" and
  similar. Winners are the top 10% of listings
  ([Tripadvisor Trust and awards](https://www.tripadvisor.co.uk/Trust-lAkEadpFVLyU.html),
  read through a search excerpt: the page refused the reader).
- **HappyCow's categories** follow a published menu rule: "Veg-Options" needs
  "3 or more fully vegan options"; the paid Partner Program (Premium,
  Essentials, Lite, since 2022) buys placement above search results, not a
  category ([Wikipedia](https://en.wikipedia.org/wiki/HappyCow)).
- **Keto Certified** (Paleo Foundation), the best-known keto mark, certifies
  packaged products only: at most 10 g net carbs a serving for meals, 6 g for
  snacks, an audit and a licence per product. Nothing covers restaurants
  ([2027 standards](https://ketocertified.com/research/keto-certified-standards-2026/)).
  KetoClub cannot audit a kitchen, so its badge must say what it is: a reading
  of the menu.
- **Israel's Consumer Protection Authority**, in a draft guideline on online
  reviews and ratings (5 January 2021), says a business that shows an overall
  score must disclose whether it includes reviews given for an incentive;
  that all reviews, positive and negative, be published in date order or
  another objective, transparent order; that no review be held back "בשל
  אינטרס עסקי"; and that the moderation policy be public
  ([draft guideline](https://www.gov.il/BlobFolder/news/cpfta_internetopinion2021/he/docs_draft_supervisor_guide.pdf);
  whether a final version was published was not found).

So a trusted badge here needs:

1. **Published criteria**, the same for every restaurant, on a page the badge
   links to.
2. **Computed, not granted.** The app shows it when the criteria hold and drops
   it when they stop holding; no one asks for it and no one buys it.
3. **Independent of claiming and of payment.** An unclaimed restaurant can
   have it; a paying one gets nothing towards it.
4. **Dated and honest about its basis.** "Read from the menu of <date>", never
   "certified", "approved" or a word that suggests an inspection.
5. **More than the model.** Diners' confirmations (#656) make the badge more
   than a repeat of the keto score already on the pin.
6. **A way to dispute it**, through the existing report path and the owner's
   queue, with changes only when the dish facts change.

A starting proposal for the criteria, for the owner to tune:

- the keto score is 7 or more (the green band, D44);
- at least 3 food dishes (D21's food kind) are "Order as-is";
- the menu was read within the last 180 days;
- once #656 is built: at least 3 diner confirmations in the last 12 months,
  and no wrong-verdict report on the restaurant upheld in the last 90 days.

## Paid listings

| Model | Seen at | Trust risk | Fits KetoClub |
|---|---|---|---|
| Featured placement: a paid spot above or among results | HappyCow Partner Program; Yelp and Tripadvisor ads | High if it sits among ordinary results or moves them | Later, only as a separate, marked slot |
| An enhanced page: photos, hours, an offer, a link, replies, statistics | Google Business Profile (free), Yelp and Tripadvisor upgrades | Low: it changes what the restaurant says, not what KetoClub says | **The first paid product**, if any |
| Pay per click or per lead | Yelp Ads | Medium; needs a billing system | No |
| Commission per order or booking | Wolt, 10bis, booking platforms | Low trust risk, but KetoClub takes no orders | No |
| A paid certification | Keto Certified (products) | High: a badge for money is what a diner fears most | **Never** |

### Trust

Even a lawful separation is hard to see from outside. In *Levitt v. Yelp!
Inc.* (9th Cir., filed 2 September 2014) business owners alleged that Yelp
"extorted or attempted to extort advertising payments from them by
manipulating user reviews" (the court staff's summary). The court affirmed
the dismissal, but the case shows how readily a platform that sells
advertising to the businesses it rates is suspected of trading one for the
other
([opinion](https://cdn.ca9.uscourts.gov/datastore/opinions/2014/09/02/11-17676.pdf)).
For KetoClub the rule in #665 ("paid placement must be marked as such and
must never change a keto score") should be written into the terms and the
About screen, and the score and badge code should take no payment input at
all, so the rule can be shown, not only promised.

### Israeli law (not checked by a lawyer)

- **Consumer Protection Law, 5741-1981.** §1 defines advertising to include
  publication "שממומן או נתמך בידי גורם מסחרי" or paid for by one; §2(a)
  forbids anything "העלול להטעות צרכן בכל עניין מהותי בעסקה"; §7(c)(1): an
  advertisement "העלולה להביא אדם סביר להניח, כי האמור בה אינו פרסומת" is
  misleading "אף אם תכנה אינו מטעה" (quoted in the Authority's research
  below). A featured restaurant that looks like an ordinary result falls
  here.
- **The label.** The Authority's research (October 2020, 2,239 participants
  in two experiments) found Israelis rarely recognise covert advertising, that
  adding the advertiser's name helps significantly, and recommends one phrase:
  "פרסומת" plus the name of the commercial party
  ([research](https://www.gov.il/BlobFolder/dynamiccollectorresultitem/cpfta_advertising2020/he/docs_dalia_covert_advertising.pdf)).
  For KetoClub: "פרסומת · <restaurant name>", and "Ad · <restaurant name>" in
  English.
- **Reviews and scores.** The 2021 draft guideline above: tips (#661) must not
  be hidden, reordered or delayed for a paying restaurant, and incentivised
  tips (a free dessert for a tip) must be disclosed and excluded or flagged in
  any overall rating.
- **Contacting restaurants.** The Communications Law §30A(b) forbids
  advertising by e-mail, SMS, fax or automatic dialling without prior written
  consent, but "פנייה חד־פעמית מטעם מפרסם לנמען שהוא בית עסק ... המהווה הצעה
  להסכים לקבל דברי פרסומת מטעמו" is not a breach; a court may award up to
  ₪1,000 per message without proof of damage (§30A(i))
  ([text](https://he.wikisource.org/wiki/%D7%97%D7%95%D7%A7_%D7%94%D7%AA%D7%A7%D7%A9%D7%95%D7%A8%D7%AA_(%D7%91%D7%96%D7%A7_%D7%95%D7%A9%D7%99%D7%93%D7%95%D7%A8%D7%99%D7%9D))).
  Phone calls and visits are outside §30A; one written invitation per
  restaurant is allowed; a sales mailing is not.
- **Not checked:** whether a restaurant printing "keto-friendly" on its own
  menu or ads falls under Israel's food labelling and nutrition-claim rules.
  Until a lawyer says otherwise, the badge lives only in KetoClub, with a link
  to its criteria, and is not offered for print.

### Store rules

Apple's guideline 3.1.1 requires in-app purchase "to unlock features or
functionality within your app", and 3.1.3(g) says "buying advertisements to display in the same app (such
as sales of 'boosts' for posts in a social media app) must use in-app
purchase"
([App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)).
Selling a featured spot from inside the app would therefore cost Apple's
commission and need store products. Sell restaurant plans on the web, with no
purchase button or link in the app, and check the rule again when it is
built. Google Play's rules were not read.

## A minimal first version at zero running cost

**Version 0, no code (now, with #646).** While the owner collects PDF menus in
Tel Aviv she asks each restaurant whether it wants to check its page. A menu a
restaurant sends is added through the existing operator route. These are
also the interview conversations below.

**Version 1, claiming.** A "Is this your restaurant?" link on the restaurant
page (D44 item 8) sends a request with the claimant's signed-in account
(D50). The owner verifies by calling the public number and marks the page
claimed through an operator route. A claimed page shows "Claimed by the
restaurant". The restaurant may send a new menu (reviewed and classified like
any other), add a short note on a dish ("dressing on the side on request"),
shown as the restaurant's words, apart from KetoClub's verdict, and later reply
to tips. It may not change a verdict, the score or the badge, or remove a tip
(it can report one, like anyone). Cost: Firestore within its free tier and
the owner's time.

**Version 2, the badge,** after #656: computed from the criteria above,
explained on one page, and shown on the pin card and the restaurant page.

**Version 3, self-serve verification,** when claims outgrow the owner's
calls: a code on the restaurant's own website, checked by one fetch.

**Version 4, a paid plan,** when the trigger below is met: an enhanced page
first (photos, hours, a keto offer, a link, view statistics), a featured slot
marked "פרסומת" second, both sold on the web.

## When to start

- **Version 0:** now. It costs nothing, fills the map (#646) and is the
  interview work #665 needs.
- **Version 1:** after accounts (D50) and the review queue are live in the
  cloud, and the map shows at least the 30 Tel Aviv restaurants of the launch.
- **Version 2:** when #656's confirmations are live.
- **Any paid plan:** not before about 1,000 monthly diners in Tel Aviv, and
  only if at least three of the five owners interviewed say they would pay
  for something specific. Until then a restaurant has no reason to pay, and a
  paid spot on an empty map would read as the only thing on it.

## Conversations with restaurant owners (to do)

Five restaurants among the Tel Aviv launch list: two already keto-friendly,
two with a mixed menu, one chain branch. In person or by phone (outside
§30A); 15 minutes; notes added to #665.

1. How do diners who eat keto, low-carb or gluten-free find you today?
2. What do you pay for today to be found: Wolt or 10bis commission, Google
   Ads, Instagram, a guide site, nothing? About how much a month?
3. (Show the restaurant's KetoClub page.) Is anything wrong? Would you
   correct it yourself if you could?
4. Would you tell us what is in a sauce or a side, so the verdict is right?
5. Which would you pay for, if any: photos and an offer on your page; a
   marked featured spot near diners; a monthly report of how many diners saw
   your page; nothing? At ₪49, ₪99 or ₪199 a month?
6. What would make you distrust a "keto-friendly" mark, or make your
   customers distrust it?
7. Who at the restaurant would look after the page?

## Open decisions

1. **How does a restaurant prove it owns its page?**
   Options: the owner calls the restaurant's public number or visits; a code
   on the restaurant's own website; an e-mail link on the website's domain;
   an SMS code; business documents.
   Recommendation: the owner's call or visit first; the website code later.
   Why: $0, dozens of claims at most in the first year, uses data KetoClub
   already holds, and stores no identity documents.
2. **What may a claimed restaurant change?**
   Options: send a new menu; add notes on dishes; reply to tips; edit
   verdicts; hide tips.
   Recommendation: the first three, never the last two.
   Why: the restaurant knows its ingredients, but a verdict it can edit is
   worth nothing to diners.
3. **What does the badge mean, and who grants it?**
   Options: computed by KetoClub from published criteria, free and
   unrequested; granted on request after a check; a paid certification.
   Recommendation: computed, with the starting criteria above.
   Why: the only form that cannot be bought or argued for, and it needs no
   inspection KetoClub cannot do.
4. **Does the badge wait for diner confirmations (#656)?**
   Options: launch it with menu-only criteria; wait for #656.
   Recommendation: wait.
   Why: from the menu alone it only repeats the score on the pin, in a
   stronger word.
5. **Which paid product first, and when?**
   Options: none for now; an enhanced page; a marked featured slot; pay per
   click.
   Recommendation: none for now; an enhanced page first once there are about
   1,000 monthly diners in Tel Aviv and three of five owners say they would
   pay; a featured slot only after that, always in its own place.
   Why: nothing to sell on an empty map, and the enhanced page carries the
   least trust risk.
6. **How is a paid placement labelled?**
   Options: "פרסומת" with the restaurant's name; "ממומן"; "Sponsored" alone.
   Recommendation: "פרסומת · <name>" in Hebrew, "Ad · <name>" in English.
   Why: the wording the Consumer Protection Authority's research recommends,
   matching the law's own word.
7. **Where are restaurant plans sold?**
   Options: on the web only; in the app with in-app purchase.
   Recommendation: on the web only.
   Why: Apple requires in-app purchase for ads bought inside the app
   (3.1.3(g)), with its commission.

## Not checked

- Conversations with restaurant owners (criterion 3), and what they would pay.
- Tripadvisor's and HappyCow's own help pages (read through guides and search
  excerpts), and HappyCow's Partner Program prices.
- Whether the 2021 draft guideline on reviews became final.
- Israel's food labelling and nutrition-claim rules for a restaurant's own use
  of the word "keto".
- Google Play's rules on businesses paying for placement in an app.
- Any Israeli restaurant-guide price list: rest.co.il and similar sites
  publish none.
