# Presenting restaurants without relying on Wolt and 10bis

Written 2026-12-07 and 2026-12-08, on `claude/keton-sources-research`.
Research only: no code changed. It answers the owner's question of
2026-12-07: "We might want to change the way we present restaurants and not
rely on Wolt and 10bis because of licence."

**Status, 2026-12-16.** Section 5's step 1 was built on 2026-12-08
(`architecture.md` D39): the server fetches and keeps nothing from Wolt or
10bis, the quick score and the platforms' photographs are gone, and the
recorded menus were replaced. On 2026-12-16 the owner answered section 6's
first question: "We're removing the Wolt menus from links on the phone: it
becomes like in the browser. Don't change Keton's training for now." So
since `architecture.md` D61 no platform reads Wolt or 10bis: a Wolt or
10bis link, on a phone as in a browser, opens a page offering the Scan tab
and the restaurant's own website, and the phone's own Wolt venue list is
gone (the restaurant map, D44, is the list). Keton's training, section 6's
fifth question, is unchanged. Sections 0 to 4 describe the app as it was
when they were written.

**This is not legal advice.** It describes what the published terms say, what
KetoClub does, and where the two meet, so that the owner can decide what to
ask a lawyer and what to change without one. Every place where only a lawyer
can answer is marked **[lawyer]**.

Every outside claim carries a link and the date it was read. Evidence levels,
as in `docs/menu_sources_research.md`:

- **read**: the page itself was opened and the sentence copied from it.
- **snippet**: seen only in a search result; the page was not opened.
- **not established**: looked for and not found, or not checked.

Nothing here was learned by calling Wolt's or 10bis's APIs, by signing up for
anything or by contacting anyone. Only public terms pages, robots.txt files,
developer pages, law texts and open datasets were read.

Sections: 0 the short answer · 1 what the terms say · 2 what KetoClub does
and the risk of each part · 3 other ways to present restaurants · 4 three
directions · 5 recommendation · 6 questions only the owner can answer · 7 what
was not established · 8 sources.

`docs/menu_sources_research.md` (2026-09-24) covered where *menus* can come
from and quoted the Wolt and 10bis terms from search snippets, because its
sandbox could not open them. This document read both in full. Both have been
updated since.

## 0. The short answer

**The concern is justified.** Both companies' terms, as they stand today,
forbid what KetoClub does, in plain words, and both say so for visitors who
are not signed in. Neither publishes an API or a programme that would permit
it. The three findings that matter most:

1. **The terms have closed the gap KetoClub's design relied on.** Wolt's
   Israeli terms (updated 30 July 2026) prohibit "scraping or otherwise
   conducting any systematic retrieval of data or other content from the Wolt
   Service (including content accessible without being logged into your
   account)", any use of "bots or other automated methods", and any access
   "except through the interfaces expressly provided by Wolt". 10bis's
   regulations (updated 29 November 2026) forbid crawlers and robots,
   building "a compilation, collection or database" of its content, showing
   its content anywhere else, in-line linking, and even a link to any page
   but its home page. Section 1.
2. **The risk is not spread evenly, and the worst of it is on the server and
   in the photos.** In Israeli law a list of dish names and prices is facts,
   which copyright does not protect, Israel has no separate database right,
   and the two court decisions found on copying listings between websites
   (2010, job advertisements) refused to let a site's terms restrict the
   copying of unprotected facts. So one menu, read once on a phone because
   its owner asked, is the weakest case against KetoClub. The strong cases
   are the photographs (copyright, with damages of up to NIS 100,000 per
   infringement without proof of damage), the server that fetches and keeps
   menus for everyone (`stored_menus`, D24 and D25), the twelve menus the
   Explore tab fetches on its own for every list (D21), and the two real
   recorded menus in the public GitHub repository. Section 2.
3. **A restaurant list can come from open data at no cost, but it is a
   thinner list.** The Overture Maps places dataset holds about 19,650
   eating and drinking places in Israel (12,354 of them restaurants), free
   to copy, store and ship inside the app; OpenStreetMap holds about 3,100
   restaurants for Israel and the Palestinian territories together. Neither
   has menus, photographs or reliable opening hours, and nothing licensed
   replaces Wolt's menus: those would come from each restaurant's own
   website, from scans and pastes, and from what users add. Section 3.

**The recommendation** (section 5): take direction B. The Explore list comes
from open data shipped with the app; menus come from the restaurant's own
website, a scan, a paste or a QR code; Wolt and 10bis become links, not
content. Do B's first step now, before the backend is hosted anywhere: stop
the server fetching and storing Wolt and 10bis menus, stop the automatic
quick score, stop showing their photographs, and take the recorded menus out
of the public repository. Whether pasting a Wolt link may stay, as a fetch
the user's own phone makes for the user, is the one question worth a
lawyer's hour.

KetoClub has not been released: no phone has run it and the backend runs
only on `localhost` (`docs/STATUS.md`, "Not built yet"). That is the
moment at which this is cheapest to change.

## 1. What the terms say

### 1.1 Wolt

**The document.** "User Terms of Service - Israel",
<https://explore.wolt.com/en/isr/terms> (English) and
<https://explore.wolt.com/he/isr/terms> (Hebrew), both read in full on
2026-12-07. Footer: "Updated July 30, 2026. The update is valid from August
2, 2026." The contracting company is "Wolt Enterprises Israel Ltd., Menachem
Begin 9, Ramat Gan". The Hebrew text governs: "if there is a contradiction
between the Hebrew version of the Terms of Service ... and the versions in
other languages, the provisions in Hebrew shall prevail with respect to the
services provided in Israel." Disputes go to "the competent courts in Tel
Aviv ... in accordance with the laws of the state of Israel" (§16.3).

**What "the Wolt Service" is.** "both Wolt App and Wolt Oy's website which
address is wolt.com, and other additional websites as mentioned at that
website" (§1). The terms never name `consumer-api.wolt.com`. It is the
address wolt.com's own pages call, so it is hard to argue that it is outside
"the Wolt Service", but the text does not say so. **[lawyer]**

**How one becomes bound.** "By using the Wolt Service, you agree to be bound
by these User Terms of Service." There is no tick-box for a visitor who is
not signed in.

**The governing sentences.** English text; the Hebrew of §12.1, §12.3 and
§13.6(vi), (vii) and (x) was compared and says the same.

- §12.3: "Wolt prohibits scraping or otherwise conducting any systematic
  retrieval of data or other content from the Wolt Service (including content
  accessible without being logged into your account), or attempting any of
  the foregoing or similar practices."
  Hebrew: "וולט אוסרת על גרידת מידע (scraping) או על ביצוע כל איסוף שיטתי אחר
  של נתונים או תוכן מהשירות של וולט (לרבות תוכן הנגיש גם ללא התחברות לחשבון
  המשתמש), וכן על כל ניסיון לבצע פעולות אלה או פרקטיקות דומות."
- §13.6: "The User will not: ... (ii) copy, modify or create derivative works
  of the Wolt Service or any related technology; (iii) reverse engineer,
  decompile, disassemble, decipher or otherwise attempt to derive the source
  code for the Wolt Service ...; (vi) collect, use, copy, or transfer any
  information obtained from the Wolt Service without the consent of Wolt;
  (vii) use bots or other automated methods to use the Wolt Service; ... or
  (x) access the Wolt Service except through the interfaces expressly
  provided by Wolt, such as the Wolt App and Wolt Website."
- §12.1: "All Intellectual Property Rights in or related to the Wolt Service
  ... shall remain exclusively vested with and be the sole and exclusive
  property of Wolt and/or its affiliates/subcontractors/licensors.
  'Intellectual Property Rights' shall mean copyrights and related rights
  (including database and catalogue rights and photography rights), patents,
  ... trademarks, tradenames, trade secrets, know-how ..."
- §13.4, on whose content the menus are: "Wolt generally does not review
  content provided by the Partners. Wolt is not responsible for third
  parties' (including the Partners') content or information".

Three things in that text matter for KetoClub:

1. §12.3's bracket, "including content accessible without being logged into
   your account", is aimed at the argument KetoClub's design leaned on
   ("logged-out reading of public pages is the defensible posture",
   `menu_sources_research.md` §1). The sentence that report and
   `architecture.md` D13 quote ("systematic retrieval, such as use of any
   robot, spider, web crawler ...") is not in the Israeli terms as they
   stand. When the wording changed was **not established**; what is
   established is the wording in force now.
2. §13.6(x) forbids reaching the service "except through the interfaces
   expressly provided by Wolt, such as the Wolt App and Wolt Website". An app
   that calls the web client's endpoints with the web client's headers is not
   one of those interfaces.
3. §13.6(vi) forbids to "collect, use, copy, or transfer any information
   obtained from the Wolt Service" without consent. It has no "systematic"
   in it: read literally it covers one menu as much as a thousand.

**robots.txt.** <https://wolt.com/robots.txt> (read 2026-12-07) is three
lines:

```
User-agent: *
Disallow:
Sitemap: https://wolt.com/sitemap.xml
```

It forbids nothing, and it points crawlers at a sitemap of city and venue
pages. `https://consumer-api.wolt.com/robots.txt` and
`https://restaurant-api.wolt.com/robots.txt` answer 404 (read 2026-12-07):
the API hosts have no robots file. So robots.txt neither permits nor forbids
what KetoClub does. It tells search engines they may index wolt.com's pages;
it is not a licence and does not override §12.3.

**An official API.** Wolt has one, and it is not for this.
<https://developer.wolt.com/> (read 2026-12-07) offers "Wolt Drive" (a shop
sends its own parcels with Wolt's couriers) and "Marketplace integrations"
for businesses that sell on Wolt. The restaurant page
(<https://developer.wolt.com/docs/getting-started/restaurant>, read
2026-12-07) opens: "This is for Restaurant Point of Sale (POS) and
Middleware providers (MWP)." Its Menu, Order and Venue APIs let a restaurant,
or the till system acting for it, manage that restaurant's own venue. Access
is by request: "Yes, we have standard T&Cs that are sent out before we can
share access to our environment", and "Wolt APIs are free to use"
(<https://developer.wolt.com/docs/faq>, read 2026-12-07). Those T&Cs are not
published, so their content is **not established**. No documented API lets a
third party list restaurants or read the menus of venues it does not run.

**An affiliate programme.** None was found for Israel. Search results
(snippets, 2026-12-07) show Wolt affiliate listings on Awin and other
networks for Germany, Denmark, Czechia and a few other countries, several of
them for recruiting couriers; none names Israel and Wolt publishes no rate.
An affiliate link, where one exists, is a tracked link to Wolt. It grants no
right to show Wolt's listings or menus.

### 1.2 10bis

**The document.** "תקנון האתר" (site regulations),
<https://www.10bis.co.il/next/terms-of-use>, Hebrew, read in full on
2026-12-07 (the page is drawn by JavaScript, so it was opened in a browser).
Footer: "עודכן בתאריך: 29/11/2026", eight days before it was read. The
English address, `/next/en/terms-of-use`, serves the same page; no separate
English text was found, so the Hebrew is the governing one. The company is
"10 ביס. קו. איל בע"מ", part of Just Eat Takeaway (snippet). Law and court:
"יחולו חוקי מדינת ישראל בלבד ... בבית המשפט המוסמך בעיר תל אביב בלבד"
(Israeli law only; the competent court in Tel Aviv only).

**How one becomes bound.** "כל משתמש באתר ... מסכים לתקנון האתר" (every user
of the site agrees to the regulations), where "the site" is defined as
`www.10bis.co.il` or the 10bis app.

**The governing sentences**, under the heading "השימוש באתר" (use of the
site). The English after each is this document's translation, not 10bis's:

- "הנך רשאי להשתמש בתכני האתר באופן אישי ובלתי מסחרי בלבד ... אין להשתמש
  באתר באופן אחר, אלא אם קיבלת את הסכמתה המפורשת של תן ביס לכך, מראש, בכתב"
  (You may use the site's content for personal, non-commercial use only; any
  other use needs 10bis's explicit prior written consent.)
- "אין להעתיק ולהשתמש, או לאפשר לאחרים להשתמש, בכל דרך אחרת בתכנים מתוך האתר,
  לרבות באתרי אינטרנט אחרים, בפרסומים אלקטרוניים, בפרסומי דפוס וכיו"ב, לכל
  מטרה אחרת" (No copying or using, or letting others use, content from the
  site in any other way, including on other websites and in electronic
  publications, for any other purpose.)
- "אין להפעיל או לאפשר להפעיל כל יישום מחשב או כל אמצעי אחר, לרבות תוכנות
  מסוג Crawlers ,Robots וכדומה, לשם חיפוש, סריקה, העתקה או אחזור אוטומטי של
  תכנים מתוך האתר. בכלל זה, אין ליצור ואין להשתמש באמצעים כאמור לשם יצירת
  לקט, אוסף או מאגר שיכילו תכנים מהאתר ... או שימוש באמצעי, בתהליך או בשיטה
  ידניים או אוטומטיים אחרים על מנת להיכנס לאתר, לאחזר, לאסוף או לשאוב מידע
  ממנו" (No computer application or other means, including crawlers and
  robots, may be run to search, scan, copy or automatically retrieve content
  from the site. In particular no such means may be made or used to create a
  compilation, collection or database holding content from the site ... nor
  any other manual or automatic means, process or method to enter the site,
  retrieve, collect or draw information from it.)
- "אין להציג תכנים מהאתר בתוך מסגרת (Frame) גלויה או סמויה ליצור העתק
  (mirror) או לבצע in-line linking לכל חלק מהאתר" (No showing the site's
  content in a visible or hidden frame, no mirror, and no in-line linking to
  any part of the site.)
- "אין להציג תכנים מהאתר בכל דרך שהיא – ובכלל זה באמצעות כל תוכנה ... המשנים
  את עיצובם באתר או מחסירים מהם תכנים כלשהם ובפרט פרסומות ותכנים מסחריים"
  (No showing the site's content by any software that changes its design or
  leaves any of it out, advertisements in particular.)
- "אין לקשר לתכנים מהאתר, שאינם דף הבית של האתר ('קישור עמוק') ואין להציג, או
  לפרסם תכנים כאמור בכל דרך אחרת" (No linking to content on the site other
  than its home page, a "deep link", and no showing or publishing such
  content in any other way.) Also: "תן ביס רשאית להורות לך לבטל כל קישור
  עמוק" (10bis may tell you to remove any deep link).
- "אין לעקוף אמצעים בהם תן ביס משתמשת על מנת למנוע או להגביל את הגישה לאתר"
  (No circumventing measures 10bis uses to prevent or limit access.)

Under "הגנה על זכויות קניין רוחני וסודות מסחר" (intellectual property and
trade secrets):

- "כל זכויות היוצרים והקניין הרוחני באתר, בשירותים המוצעים בו ובכל התוכן
  הכלול והמאוגד בו הינן של תן ביס בלבד, או של צדדים שלישיים אחרים כדוגמת בתי
  האוכל, שהתירו לאתר להשתמש בהם. אין להעתיק, להפיץ, להציג בפומבי ... לשנות,
  לעבד, ליצור יצירות נגזרות ... בלא קבלת הסכמה בכתב ומראש של תן ביס או מבעלי
  הזכויות האחרים" (All copyright and intellectual property in the site and
  the content gathered in it belong to 10bis, or to third parties such as
  the restaurants, who let the site use them. No copying, distributing,
  public display, changing, adapting or making derivative works without
  prior written consent from 10bis or the other rights holders.)
- "אינך רשאי להשתמש בכל שם, סימן או סמליל ('לוגו') הזהה או דומה באופן מטעה
  לסימני המסחר, לסמלילים או לשמה של תן ביס." (You may not use any name, mark
  or logo identical or misleadingly similar to 10bis's marks, logos or name.)

And on where the menu text comes from: "הפרטים וכל המידע המוצגים באתר ביחס
למוצרים או לבתי האוכל נמסרו לתן ביס על ידי בתי האוכל" (the details shown
about products and restaurants were given to 10bis by the restaurants).

10bis's text is wider than Wolt's on three points. It forbids building a
"collection or database" of its content in so many words. It forbids deep
links, which reaches even a plain "open this restaurant in 10bis" link. And
it forbids in-line linking, which is what an app does when it shows a dish
photograph straight from 10bis's image server.

**robots.txt.** <https://www.10bis.co.il/robots.txt> (read 2026-12-07)
disallows account, admin, checkout and sign-in paths and, for restaurants,
only the search and discount pages (`/restaurants/search/`,
`/next/restaurants/search/`, `/Restaurants/Discounts`). It does not mention
`/NextApi/`, the path KetoClub's adapter calls, and it does not disallow a
restaurant's menu page. As with Wolt, that is a statement to search engines,
not a licence, and the regulations are the stricter text.

**An official API or partner programme.** None was found. A search for a
10bis or Just Eat Takeaway developer or partner API for Israel returned
nothing relevant (2026-12-07): **not established** that none exists, only
that none is published where a search finds it. The 10bis web app names a
restaurant sign-up form (`comp.10bis.co.il/res-form`, read in the site's own
script), which is for restaurants joining 10bis.

**A change under way.** Israeli press (snippets, 2026-12-07) reports that
10bis has launched a consumer app under its parent's "Just Eat" brand,
starting in Be'er Sheva, and the 10bis web app's script carries
`just-eat.co.il` addresses beside its own (read). If consumer ordering moves
to that brand, the restaurant ids and the menu address KetoClub uses may move
or split. That is not a licence point, but it is a reason not to build more
on that endpoint.

### 1.3 The two side by side

| | Wolt | 10bis |
|---|---|---|
| Last updated | 30 July 2026 | 29 November 2026 |
| Automated access | forbidden (§12.3, §13.6(vii)) | forbidden (crawlers, robots, "any manual or automatic means") |
| Covers visitors who are not signed in | yes, in so many words | yes: "every user of the site" |
| Copying content | forbidden without consent (§13.6(vi)) | forbidden beyond personal, non-commercial use |
| Building a database | "systematic retrieval" forbidden | "collection or database" forbidden in so many words |
| Other interfaces | only "interfaces expressly provided by Wolt" | no circumventing of access limits |
| Showing content elsewhere | "copy ... or transfer" forbidden; nothing on display or links | forbidden: frames, mirrors, in-line links, changed design, deep links |
| Name and logo | reserved (§12.1) | no identical or misleadingly similar name, mark or logo |
| Official API for third-party apps | no (restaurants and till systems only) | none found |
| Affiliate programme in Israel | none found | none found |
| Law and court | Israeli law, Tel Aviv | Israeli law, Tel Aviv |
| robots.txt | allows all of wolt.com; none on the API host | disallows search pages; silent on `/NextApi/` and menu pages |

Neither company grants anyone a right to do what KetoClub does, and both say
in plain words that they forbid it. What follows from that in law is the next
section.

## 2. What KetoClub does, and the risk of each part

### 2.1 What the app does, exactly

Read from the code and `architecture.md` on `claude/keton-epic` (`e5945ae`).

| What | How | Who makes the request | What is kept |
|---|---|---|---|
| The Explore list (D13, D26) | Wolt's discovery endpoints, nearby or by name | A phone with no backend URL: the phone itself. A web build, or any build with a backend URL: KetoClub's server (`/v1/venues/*`, D25) | Server: 300 s. Device: the list in memory |
| The headers sent to Wolt | `lib/utils/wolt_headers.dart`: "The request headers Wolt's own web client sends": `platform: Web`, a client version, a random `x-wolt-web-clientid`, and a browser `User-Agent` | as above | nothing |
| The quick score (D21) | The menus of the first 12 venues of every result list are fetched and scored without the user opening any of them | The device, from Wolt directly (`estimateMenuRepository`); a web build, through the server's proxy | Device cache, 24 hours |
| Opening a menu | Wolt's assortment endpoint; 10bis's `NextApi/GetRestaurantMenu` | With a backend URL the server (`/v1/venue-menus`, D25), otherwise the phone | Device: 24 hours. Server: raw reply 1 hour, analysis 7 days |
| The shared menu store (D24) | `stored_menus`: the whole normalised menu, venue name and city, one row per venue | The server writes it on every `/v1/venue-menus` answer and every `POST /v1/menus` | **No expiry** |
| Photographs | Venue and dish image addresses are kept and the pictures are loaded by the app straight from Wolt's and 10bis's image servers | The device | The address only |
| Brand names | The words "Wolt" and "10bis" in hints and error messages ("paste a Wolt link"). No logo is shipped | n/a | n/a |
| Recorded menus in the repository | Replaced on 2026-12-08 by invented menus in the same shape (`test/fixtures/wolt_inventa_menu.json`, `test/fixtures/tenbis_inventa_menu.json`), and the goldens under `backend/tests/fixtures/golden/` regenerated from them; the earlier real replies remain in git history | n/a | In git history, in a public GitHub repository |
| Keton's training data | Menus of about 200 Wolt venues under `ml/newdata` (not in git) | Collected once, by script | On the owner's machine |

The last two rows were not in the question. They are listed because the same
clauses reach them: a copy of a real menu published in a public repository,
and a collection of 200 menus used to train a model, are "copy" and
"collect, use" in the words of §13.6(vi).

### 2.2 The law in the background

Israeli law governs both sets of terms. What could be read:

**Copyright Law, 5768-2007** (Hebrew text read on Wikisource, 2026-12-08:
<https://he.wikisource.org/wiki/חוק_זכות_יוצרים>).

- §5: copyright "לא תחול על כל אחד מאלה, ואולם על דרך ביטוים תחול זכות
  היוצרים: (1) רעיון; (2) תהליך ושיטת ביצוע; (3) מושג מתמטי; (4) עובדה או
  נתון; (5) חדשות היום" (does not extend to an idea, a process, a
  mathematical concept, a fact or datum, or the news of the day, but does
  extend to the way they are expressed).
- §1 defines "לקט" (compilation) as including "לקט של נתונים לרבות מאגר
  מידע" (a compilation of data, including a database), and §4(b) says what
  is protected in one: "מקוריות של לקט היא המקוריות בבחירה ובסידור של
  היצירות או של הנתונים שבו" (the originality of a compilation is the
  originality in the selection and arrangement of the works or data in it).
- §19, fair use, is allowed "למטרות כגון אלה: לימוד עצמי, מחקר, ביקורת,
  סקירה, דיווח עיתונאי, הבאת מובאות, או הוראה ובחינה על ידי מוסד חינוך"
  (for purposes such as private study, research, criticism, review,
  journalistic reporting, quotation, or teaching), weighed by four factors:
  the purpose and character of the use, the character of the work, the
  extent of the use, and its effect on the work's value and potential market.
- §33 and §35: the author is the first owner; a commissioned work belongs to
  its author "אלא אם כן הוסכם אחרת" (unless otherwise agreed). So who owns a
  given dish photograph (the photographer, the restaurant or the platform)
  depends on contracts KetoClub cannot see.
- §56(a): "רשאי בית המשפט ... לפסוק לתובע, בשל כל הפרה, פיצויים בלא הוכחת
  נזק בסכום שלא יעלה על 100,000 שקלים חדשים" (the court may award, for each
  infringement, damages without proof of damage of up to NIS 100,000), and
  §56(c): infringements carried out "במסכת אחת של מעשים" (in one set of
  acts) count as one. §58 spares an infringer who "לא ידע ולא היה עליו
  לדעת" (did not know and had no reason to know) that copyright subsists; a
  practitioners' guide calls that threshold "very high" and the defence
  "rarely invoked" (ICLG Copyright 2025, Israel chapter, read 2026-12-08).

**No database right.** "There is no sui generis database right in Israel (a
database may enjoy copyright protection if there is originality in the
selection or arrangement of the data)" (ICLG Copyright 2025, Israel chapter,
<https://liadwhatstein.com/wp-content/uploads/2024/11/International-Comparative-Legal-Guide-Copyright-2025-Israel.pdf>,
read 2026-12-08). Wolt's §12.1 claims "database and catalogue rights"; in
Israel that claim has nothing but ordinary copyright behind it.

**The Supreme Court on compilations of facts.** CA 8485/08 *FA Premier
League v. Israel Sports Betting Council* (25 January 2010; English summary
at <https://versa.cardozo.yu.edu/node/425>, read 2026-12-08). Football
fixture lists were used without permission on betting forms. Held: "neither
the selection of the information included in the list ... nor the design of
its presentation (reflecting nothing other than the most logical arrangement
of the basic information) could establish that the required minimal level of
creativity was involved". No copyright. And on unjust enrichment: such
claims "are allowed in cases involving uses of intellectual property that do
not constitute a copyright violation", but "only where the party which is
alleged to have unjustly enriched itself has engaged in improper business
practices, which is not the case here".

**Two district-court decisions on copying listings between websites.** Both
were read through an academic article, not in the original: Miriam Bitton,
"הגנה על מאגרי נתונים בישראל בפרספקטיבה השוואתית" (Database protection in
Israel in comparative perspective), Moznei Mishpat 9 (2014),
<https://sites.biu.ac.il/sites/default/files/inline-files/34%20-%20Database%20Protection%20in%20Israel.pdf>
(read 2026-12-08).

- Civil Case (Tel Aviv District) 1074/05 *Maariv v. All You Need* (final
  judgment 11 July 2010, Judge Agmon-Gonen). The AllJobs site copied "wanted"
  advertisements from Maariv. Held, as the article quotes it: the
  advertisements hold "פרטים טכניים, ללא מידה כלשהי של יצירתיות" (technical
  details with no measure of creativity) and are outside copyright; and of
  the site's terms of use: "כיוון שבענייננו נקבע כי אין זכויות יוצרים בתוכן
  המודעות, ממילא אין בתנאי השימוש כדי להצמיח זכות כלשהי למעריב" (since
  there is no copyright in the content of the advertisements, the terms of
  use cannot give Maariv any right).
- Originating Motion (Central District) 11359-03-09 *JobMaster v. All You
  Need* (28 December 2010). Held, as quoted: "הטלת מגבלה על השימוש הלגיטימי
  במידע השייך לכלל, באמצעות הסכם שהינו למעשה חוזה אחיד, אינה יכולה לעמוד"
  (a restriction on the legitimate use of information that belongs to
  everyone, imposed by what is in fact a standard-form contract, cannot
  stand).

These help KetoClub on dish names and prices, with four limits. They are
district-court decisions, not binding precedent. They are from 2010, before
terms of use named scraping and before the Supreme Court's 2015 decision
below. They concern plain facts, not photographs or written descriptions.
And the article itself says Israeli courts have "פסיקה מחוזית מועטה בלבד"
(only a little district case law) on the point. No Israeli judgment that
uses the word scraping was found (searches in Hebrew and English,
2026-12-08): **not established** either way.

**Unjust enrichment.** The leading case, LCA 5768/94 *A.Sh.I.R. v. Forum*
(read through Bitton's article), allows restitution for copying that no
intellectual-property law forbids when an "יסוד נוסף" (additional element)
is present, which the majority described as conduct in bad faith or unfair
competition. The article notes the courts have not applied it consistently.
*FA Premier League* above is the Supreme Court applying it to a list of
facts and refusing.

**Computers Law, 5755-1995** (Hebrew text read on Wikisource, 2026-12-08:
<https://he.wikisource.org/wiki/חוק_המחשבים>). §4: "החודר שלא כדין לחומר
מחשב הנמצא במחשב, דינו – מאסר שלוש שנים; לענין זה, 'חדירה לחומר מחשב' –
חדירה באמצעות התקשרות או התחברות עם מחשב, או על ידי הפעלתו" (whoever
unlawfully penetrates computer material in a computer is liable to three
years' imprisonment; penetration means penetration by communicating or
connecting with a computer, or by operating it). It is a criminal offence.
The Law's civil wrong (§7) covers unlawful interference with the use of a
computer and deletion or alteration of material, not mere reading.

What "unlawfully" means was decided by the Supreme Court in LCrimA 8464/14
*State of Israel v. Ezra* (December 2015). As summarised at
<https://law.co.il/en/news/2015/12/18/IL-high-court-defines-unauthorized-access-to-computer/>
(read 2026-12-08; the judgment itself was not read): "Unlawful intrusion
should not be limited only to conduct that circumvents technological
barriers"; it is "Any access to a computer absent the owner's permission or
some other legal authority". Before it, magistrates' courts had read the
offence narrowly: one acquitted on the view that it applies only to someone
who breaks a technological lock and that breach of terms of use forbidding
browsing does not found guilt, and another held that where a site has no
barrier at all there is no "penetration" (Bitton, citing Crim. Case
(Jerusalem Magistrates) 3047/03 *State v. Mizrahi*, 2004, and 9497/08
*Jerusalem District Attorney v. Halevi*, 2009). *Ezra* is the later and
higher ruling. No case applying it to an app that reads public data against
a site's terms was found: **not established**. **[lawyer]**

**Terms of use as a contract.** Israeli courts treat website terms as
standard-form contracts and review them under the Standard Contracts Law;
the Supreme Court has done so for Google's and Facebook's terms (snippets,
2026-12-08). One district decision (*Malka v. Ava Financial*, Tel Aviv, 2011,
as summarised at
<https://cyberlaw.stanford.edu/blog/2011/09/israeli-court-says-no-forum-selection-clause-clickwrap-agreement>,
read 2026-12-08) held that "clickwrap agreements better evidence a
consumer's consent than browsewrap agreements". Whether a visitor who never
signed in or ticked a box is bound at all by terms that say "by using the
service you agree" was **not established** for Israel. **[lawyer]** Two
facts cut against relying on that gap: the person who wrote KetoClub's
client read the terms (this repository quotes them), and a clause that
denies permission matters under *Ezra* whether or not it is a contract.

**Trade marks.** Trade Marks Ordinance §47 saves "genuine use" of a
description of one's goods. A district court applied a three-question test
to a shop using another's brand: "Are the goods capable of being easily
identified without use of the relevant trademark? Is the use limited to the
extent needed for identification purposes only? Does the relevant use
indicate sponsorship by the trademark owner?" (*Tommy Hilfiger v. Swissa*,
C.F. 11296-09-10, as summarised at
<https://www.legal500.com/intelligence/israel/media-telecoms-it-entertainment/legitimate-use-of-trademarks-within-advertising-and-promotion>,
read 2026-12-08). The shop had used the brand's logos and colours, and the
court found that went beyond identification.

**Republishing with credit and removal on request.** A Petah Tikva
Magistrates' Court decision of 2013 (*Ofaldorf v. News1*, read 2026-12-08
only in a blog summary,
<https://www.plagiarismtoday.com/2013/02/21/israeli-court-rules-rss-scraping-legal/>)
found no infringement where a site republished another's RSS feed with
credit and took it down when asked: publishing a feed was an implied
licence, which ended when the owner objected. Neither platform publishes
its menus as a feed for others, and both object in advance, in their terms.

**Photographs copied from websites** are a routine source of statutory
damages awards in Israeli courts (snippets, 2026-12-08, including one award
of NIS 25,000 per picture; no judgment was opened, and none about dish
photographs was found).

**Abroad**, for orientation only (both from `menu_sources_research.md` §4.2,
read 2026-09-24): in *hiQ v. LinkedIn* the scraper won on the US computer
statute and still lost on breach of contract; in *Meta v. Bright Data*
(2024) the scraper won because Meta's terms did not reach reading done
while logged out. Wolt's bracket in §12.3 answers exactly that second
argument.

### 2.3 The risk of each part

"Risk" below means: a claim the company could plausibly bring, and how good
its footing looks from the text read. It is not a prediction that either
company would act, and it is not advice.

**(a) Calling undocumented endpoints.**

- *Basis.* Wolt §13.6(vii) ("bots or other automated methods"), §13.6(x)
  ("except through the interfaces expressly provided by Wolt") and §12.3;
  10bis's crawler clause and "any other manual or automatic means". For the
  criminal side, Computers Law §4 as *Ezra* reads it: access "absent the
  owner's permission".
- *What sharpens it.* The app presents itself as Wolt's web client: the
  header file is documented as "The request headers Wolt's own web client
  sends", with a browser `User-Agent` and a made-up web-client id. A company
  could describe that as getting around a measure; 10bis's regulations
  forbid "לעקוף אמצעים" (circumventing measures) in terms. Whether Wolt's
  endpoints answer without those headers was not tested here, because it
  would mean calling Wolt's API.
- *What softens it.* No password, token or account is used; the data is
  what any visitor's browser receives; robots.txt does not exclude it.
- *Level.* Contract: the breach is plain on the text, if the terms bind.
  Criminal: uncertain, and the reading of §4 that would cover it is the
  Supreme Court's. **[lawyer]**: whether an app's unauthenticated request
  to a public endpoint, against express terms, is "חדירה שלא כדין".

**(b) Copying and storing menus on a server (the shared menu store).**

- *Basis.* Wolt §12.3 ("systematic retrieval") and §13.6(vi) ("collect, use,
  copy, or transfer"); 10bis's ban on creating a "לקט, אוסף או מאגר"
  (compilation, collection or database) of its content and on showing its
  content anywhere else. Copyright only at the edges: dish names and prices
  are facts (§5(4)); a restaurant's written descriptions may carry a little
  protected expression, and that belongs to the restaurant; the platform's
  own selection and arrangement of one restaurant's menu is unlikely to
  pass the creativity test of *FA Premier League*. Unjust enrichment needs
  the "additional element".
- *What sharpens it.* `stored_menus` is exactly what both texts name: a
  growing, permanent collection, keyed by the platform's own venue ids,
  filled by a server that fetches from the platform itself, and meant to be
  shared with every user. It has no expiry. Doing this knowingly against
  express terms is the kind of fact a court could treat as the additional
  element. The two recorded menus in the public repository are a small
  instance of the same thing, already published.
- *What softens it.* KetoClub is free, takes no orders and does not compete
  with either platform; *Maariv* and *JobMaster* refused to let terms fence
  in unprotected facts.
- *Level.* The highest of the contract risks, and the one a platform is
  most likely to notice, since all the requests come from one address.
  **[lawyer]**: whether storing facts copied from a menu, with no
  photographs and no descriptions, can be attacked at all once it is not
  fetched from the platform (for example, typed in by a user).

**(c) Showing their photographs.**

- *Basis.* A photograph is an artistic work with full copyright, whoever
  owns it. Wolt's §12.1 reserves "photography rights"; 10bis reserves its
  own and the restaurants' rights and forbids in-line linking by name.
  §56 allows up to NIS 100,000 per infringement with no proof of damage.
- *What sharpens it.* Photographs are the one part of a menu where the
  "facts are free" argument gives no help, and the app shows them whole, as
  decoration, which is far from the purposes §19 lists.
- *What softens it.* KetoClub does not copy the pictures to its server or
  keep them: the app loads each from the platform's image server. Whether
  showing a picture that way is itself an act the Copyright Law reserves to
  the owner was **not established** for Israel. §56(c) may treat one course
  of conduct as one infringement.
- *Level.* The clearest legal exposure per item shown, and the cheapest to
  remove. **[lawyer]** only if the owner wants to keep them.

**(d) Showing their brand names.**

- *Basis.* Trade Marks Ordinance §47 and the *Tommy Hilfiger v. Swissa*
  test; 10bis's ban on a name or logo "identical or misleadingly similar".
- *Where KetoClub stands.* It uses the two words to say where a link or a
  menu comes from, and ships no logo, colour or typeface of either. That is
  the pattern the test allows: the word, only as far as needed, with no
  suggestion of sponsorship.
- *What would change it.* A platform logo on a card or a button, a
  "powered by" line, or store-listing text that leans on the names.
- *Level.* Low. A line saying KetoClub is not affiliated with either
  company would lower it further and costs nothing.

**(e) A user's own device fetching a page the user asked for, against a
server doing it in bulk.**

Israeli sources draw no such line (**not established**; nothing found).
The terms do not draw it either: both forbid automated access as such.
The difference is in how each claim would look:

| | The user's phone, one menu the user chose | The quick score (12 menus per list, unasked) | KetoClub's server |
|---|---|---|---|
| Who accesses | the user, with her own address, as her browser would | the user's phone, but on the app's initiative | KetoClub, from one address, for everyone |
| "Systematic" (Wolt §12.3) | hard to call one menu systematic; §13.6(vi) and (vii) still apply | yes on its face: every list, automatically | yes |
| A collection or database (10bis) | a 24-hour cache on one phone | twelve cached menus per list | yes: a permanent shared store |
| Copies made available to others | none | none | every stored menu, to every user |
| Who is answerable | the user for the request; the developer for building the tool that makes it | the developer: the user did not ask | KetoClub, alone and plainly |
| Likely to be noticed or blocked | least | more: bursts of twelve | most |

Two cautions. First, the left column is the least exposed, not safe: the
clauses apply, and the developer who wrote the tool knowing them is not a
stranger to the breach. Second, since D25 a build with a backend URL sends
even the single menu a user opens through the server, so today's design has
moved most traffic from the left column to the right. **[lawyer]**: whether
the developer is liable for what a user's phone does at the user's request.

### 2.4 The questions for a lawyer, in one place

1. Are Wolt's and 10bis's terms a binding contract on someone who never
   signed in, and on the developer of an app whose users' phones make the
   requests?
2. After *Ezra*, is an unauthenticated request to a public endpoint, made by
   software against express terms, "unlawful penetration" under Computers
   Law §4?
3. Does showing a platform's photograph by loading it from the platform's
   own image server infringe copyright in Israel?
4. Can either company attack a store of dish names and prices that users
   typed or scanned themselves, with no photographs and no platform text?
5. Do *Maariv* and *JobMaster* still describe the law, now that terms name
   scraping and logged-out access expressly?
6. Does the Keton model, trained on about 200 Wolt menus, carry any of this
   with it, and do the two recorded menus in the public repository need to
   be removed from its history, not only from its head?

A lawyer with these six questions and section 1 in hand needs no more
background. Questions 1, 2 and 5 decide whether "paste a Wolt link" can stay.

## 3. Other ways to present restaurants

### 3.1 OpenStreetMap, for the list (and a map, if one is ever wanted)

**Coverage.** Measured 2026-12-08 on Geofabrik's taginfo for its
"Israel and Palestine" extract, data to 2026-11-30
(<https://taginfo.geofabrik.de/asia:israel-and-palestine/>, read through its
API). The extract includes the Palestinian territories, so the counts for
Israel alone are lower.

| `amenity=` | Count |
|---|---|
| `restaurant` | 3,115 |
| `cafe` | 1,732 |
| `fast_food` | 1,687 |
| `bar` | 347 |
| `pub` | 175 |

Of the 3,115 restaurants: 84.9% have a name, 59.6% an English name, 37.4% a
Hebrew name, 36.2% a cuisine, 22.9% a street, 16.3% a phone, 14.9% opening
hours, 12.4% a website, 7.5% a kosher tag. A count for Israel alone through
Overpass was tried once and refused: the public server was "at capacity".

For scale: the app's own measurement found 334 Wolt venues around Herzliya
alone (`architecture.md` D27). A reliable count of restaurants in Israel was
**not established**; one commercial directory claims 12,688 (snippet,
<https://www.poidata.io/report/restaurant/israel>). On any reading,
OpenStreetMap holds a minority of Israel's restaurants and few of their
details.

**Licence.** ODbL 1.0. Attribution "must be to 'OpenStreetMap'" and "must
also make it clear that the data is available under the Open Database
License"; for an app, in a corner of the map, beside it, or on a splash
screen (<https://osmfoundation.org/wiki/Licence/Attribution_Guidelines>,
read 2026-12-08). Share-alike applies to a database derived from
OpenStreetMap, not to KetoClub's own data kept beside it: a combination is a
"Collective Database" when "a non-OSM database replaces or adds a property
of a primary feature, and uses either all OSM data or no OSM data for that
property", and the guideline's own example is a restaurant list to which
"All the restaurant phone numbers ... are provided by you. Your phone
numbers are not subject to share-alike"
(<https://osmfoundation.org/wiki/Licence/Community_Guidelines/Collective_Database_Guideline_Guideline>,
read 2026-12-08). Keto verdicts and menus attached to an OpenStreetMap venue
fit that pattern. Corrections made to the OpenStreetMap fields themselves
would have to be shared.

**How to get it at no cost.** Not through the public query servers from
every user's phone. Overpass lists "Setting up an app for more than just OSM
mappers and relying on the public instances as backend" as a problem and
asks for at most "about 10000 requests per day" and "about 1 GB per day"
(<https://dev.overpass-api.de/overpass-doc/en/preface/commons.html>, read
2026-12-08); its refusal that day said: "This public endpoint is intended
for browser-based and human-operated tools." Photon, which the location
picker already uses, says: "You can use the API for your project, but please
be fair - extensive usage will be throttled. We do not guarantee for the
availability" (<https://photon.komoot.io/>, read 2026-12-08), and its page
documents no search by category. The route that costs nothing and depends
on nobody at run time is to download the extract once a month, keep the few
thousand eating places, and ship them as a file inside the app; the nearby
search then runs on the device.

**Cost.** None.

**What the app would lose against Wolt.** Most venues; photographs; whether
a place is open; delivery details; and a menu behind every card.

### 3.2 Overture Maps places, for the list

Not in the question, and the strongest open source found. The Overture Maps
Foundation publishes a monthly places file built mostly from Meta's data,
with Microsoft, Foursquare and others.

**Coverage.** Measured 2026-12-08 on release `2026-11-18.0`, read from
Overture's public storage with a throwaway script (not kept in the
repository). Records whose address country is `IL`: 181,248. Of those, with
an eating or drinking category: 19,654 (12,354 `restaurant`, 2,296 `bar`,
2,029 `coffee_shop`, 1,801 `cafe`, the rest narrower restaurant kinds; a
further 3,911 `casual_eatery` were not counted). Of the 19,654: 96% have an
address, 87% a phone, 44% a website; 54% have a confidence score of 0.7 or
more; 97% come from Meta. The file has no opening hours, no photographs and
no menus (its column list was read: names, categories, confidence,
websites, socials, emails, phones, brand, addresses, sources).

That is about four times as many restaurants as OpenStreetMap holds for a
larger area (12,354 against 3,115). Its weakness is quality: Meta's records are Facebook pages, so some are closed, duplicated
or not restaurants, and nearly half score below 0.7. How good the Israeli
records are was not checked by eye. The country code `IL` is the data's own
and was not checked against a border.

**Licence.** Per source
(<https://docs.overturemaps.org/attribution/>, read 2026-12-08): Meta,
Microsoft and most others "Available under CDLA Permissive 2.0"; Foursquare
Apache 2.0; AllThePlaces CC0. CDLA Permissive 2.0 lets anyone "use, modify,
and share the Data" on one condition when sharing it, that one "makes
available the text of this agreement with the shared Data", and "does not
impose any restriction or obligations with respect to the use, modification,
or sharing of Results" (<https://cdla.dev/permissive-2-0/>, read
2026-12-08). There is no share-alike. Crediting Overture is optional.

**Cost.** None: the files are public downloads, monthly
(<https://docs.overturemaps.org/guides/places/>, read 2026-12-08).

**What the app would lose.** As 3.1, less the coverage problem.

Foursquare's own open places dataset is Apache 2.0 too but now needs an
account and a token on Foursquare's portal
(<https://docs.foursquare.com/data-products/docs/access-fsq-os-places>, read
2026-12-08); Overture already folds part of it in.

### 3.3 Restaurants' own websites, for the menu (built, D19)

**Coverage.** Every restaurant with a site, in principle. In the open data:
44% of Overture's Israeli eating places list a website (some will be social
pages) and 12.4% of OpenStreetMap's restaurants. How many Israeli restaurant
sites carry a menu the reader can find was never measured: "Website menus
(#181, D19) have never read a real restaurant site" (`CLAUDE.md`, when this was
written; `docs/STATUS.md` has the one real run since, 49 menus on 53 sites).

**Licence.** None is granted; each site has its own terms. The footing is
different in kind from Wolt's: the restaurant published its menu to be read,
the reader asks permission the way the web expects (it honours `robots.txt`,
`noai` and TDM reservations, and names itself `KetoClubBot`, D19), and it
reads one page at a user's request. Dish names and prices are facts; the
site's prose and pictures should not be republished.

**Cost.** None.

**What the app would lose.** Structure and accuracy. Keton scores 67.0% on
website menus against 89.8% on Wolt's (`docs/KETON_SOURCES_EVAL.md`); there
are no option groups, and prices are unverified.

### 3.4 Scans and pasted menus feeding a community list

**Coverage.** Nothing at the start; whatever users add afterwards. It is the
only source that reaches a restaurant with no website and no delivery
listing.

**Licence.** The user photographs or types a menu she is looking at. The
facts are free; the store holds the dish text read from the pages, never
the page images, which is the right rule to keep. The store already exists
(`stored_menus`, D24); the app does not read it back yet, and today it also
receives Wolt and 10bis menus, which is the part to stop.

**Cost.** None beyond the backend that already exists; whether that fits a
free host is `docs/KETON_HOSTING_FIT.md`'s question.

**What it needs.** A read path, a way to tell a stale menu from a fresh one,
and some check on what users upload. The Privacy Protection Authority's
position on collected data was not found and matters only if personal data
is ever stored, which it is not today.

### 3.5 Google Places and similar

**Cost.** Not free in the owner's sense. Google's table
(<https://developers.google.com/maps/billing-and-pricing/pricing>, read
2026-12-08) gives 5,000 free Nearby Search (Pro) calls a month, then $32 per
1,000; Place Details (Pro) 5,000 free, then $17 per 1,000; photos 1,000
free, then $7 per 1,000. Billing must be switched on for the project
(<https://developers.google.com/maps/get-started>, read 2026-12-08), so a
busy month produces a bill.

**Terms.** Google's Places policies
(<https://developers.google.com/maps/documentation/places/web-service/policies>,
read 2026-12-08): place ids may be stored "indefinitely", coordinates "for
up to 30 consecutive calendar days", and an app must not "copy and save
business names, addresses, or user reviews"; results need the Google Maps
logo or text beside them. The Maps Platform terms, read in full on
2026-09-24 (`menu_sources_research.md` §4.3), also bar use "in a listings or
directory service" and feeding Google's content to machine-learning models.
So Google's data cannot seed a list KetoClub keeps, and the shared store
could not hold it.

**Coverage.** The best in Israel, with photographs and hours.

**Others.** Foursquare's, Tripadvisor's and Yelp's APIs were assessed on
2026-09-24 (`menu_sources_research.md` §3.3 and §4.3) and not re-read: all
require attribution, all limit caching, and Yelp does not cover Israel.

### 3.6 Israeli open data

No national list of restaurants was found. The government portal's search
answers one dataset for "מסעדות" (restaurants), a list of travel warnings,
and eight for "עסקים" (businesses), the first of which is fire-safety
requirements for business licensing
(<https://data.gov.il/api/3/action/package_search?q=מסעדות>, read
2026-12-08; only the first of the eight was seen). Business licences are
issued by each municipality, and so are any lists of them. Tel Aviv-Yafo's
open-data portal lists business datasets (snippet) under terms that say "you
are free to share and adapt our data for any purpose, provided you give the
appropriate credit"
(<https://opendatasource.tel-aviv.gov.il/en/Pages/faq.aspx>, read
2026-12-08). That is one city, and its fields and freshness were not
examined. Other municipalities and the Rabbinate's kosher-certificate
records were not checked: **not established**.

**Cost.** None. **Loss.** National coverage: this is a supplement for
checking that a place exists, not a list.

### 3.7 Linking out instead of showing their content

- **Wolt.** Its terms say nothing against links, and its robots.txt invites
  indexing of its venue pages. A "Find on Wolt" button that opens Wolt's own
  site or app uses none of Wolt's content, and sends Wolt a customer. The
  catch: an exact venue link needs Wolt's venue address, which KetoClub
  would only have if the user pasted it. Without it the link can only be a
  search for the restaurant's name, and the address format of Wolt's search
  page was not checked.
- **10bis.** Its regulations forbid any link except to its home page. A
  button could open `www.10bis.co.il` and nothing deeper.
- **Cost.** None. **Loss.** The user leaves the app, and a menu she reads on
  Wolt gets no keto verdicts unless she scans or pastes it back.

### 3.8 Asking either company for permission

Both sets of terms name consent as the way out: Wolt's §13.6(vi) "without
the consent of Wolt"; 10bis's "הסכמתה המפורשת ... מראש, בכתב" (explicit,
prior, written consent). Neither publishes a programme for a third-party
app, so it would be a letter, not a form. A narrow request has the best
chance: read one venue's menu when a user asks, show names and prices, keep
nothing beyond a day, show no photographs, and link back to order. What
KetoClub offers in return is customers who have just decided what to eat.

**Cost.** None. **Risk.** Asking tells the company what the app does today,
so it should follow the changes in section 5, not precede them. **Outcome.**
Unknown; this research contacted nobody.

### 3.9 The alternatives side by side

| Source | For | Coverage in Israel | Licence | Cost | Lost against today |
|---|---|---|---|---|---|
| Overture places (3.2) | the list | about 19,650 eating places; half below 0.7 confidence | CDLA Permissive 2.0, Apache 2.0, CC0: keep and ship freely | none | photographs, hours, delivery, a menu per card |
| OpenStreetMap (3.1) | the list, a map | about 3,100 restaurants incl. the territories | ODbL: attribution; share-alike on the OSM part | none | as above, and most venues |
| Restaurant websites (3.3) | menus | sites exist for under half of listed venues; readable menus unmeasured | none; facts free; honour opt-outs | none | options, sure prices, accuracy (67% against 90%) |
| Scans, pastes, community (3.4) | menus | none at first | the user's own reading of a menu | none | nothing; adds venues nobody else has |
| Google Places (3.5) | the list | best | no stored list, no directory use, attribution | billing account; free caps, then $17–$32 per 1,000 | the shared store and any saved list |
| Israeli open data (3.6) | cross-checks | one city found | Tel Aviv: any purpose, with credit | none | n/a |
| Links to Wolt, 10bis (3.7) | ordering | all their venues | Wolt: not restricted; 10bis: home page only | none | their content in the app |
| Permission (3.8) | everything | all their venues | whatever is agreed in writing | none | nothing, if granted |

## 4. Three directions, from smallest to largest

### A. Keep Wolt and 10bis, on the device only

*The idea.* KetoClub stays a reader the user points at a menu. Nothing of
either platform's is fetched or kept by a server, nothing is fetched that the
user did not ask for, and no photograph of theirs is shown.

*Built.* Little: a phone goes back to its own adapters for Wolt and 10bis,
as it did before D25 (the adapters exist; the routing in `di.dart`
changes); a source line and a "Find on Wolt" link on the menu screen; a
"not affiliated" line in Settings.

*Removed.* Wolt and 10bis rows in `stored_menus` and the upload of those
sources; the server's Wolt and 10bis fetches (`/v1/venue-menus`,
`/v1/venues/*`, the raw proxy routes); the automatic quick score (D21), so
cards show a score only for menus the user has opened; venue and dish
photographs from both platforms; the two recorded menus and their goldens,
replaced by invented fixtures.

*The price.* The web build loses Wolt and 10bis altogether, because a
browser cannot call either without the server (D11). On a phone, a Wolt
menu is classified by the on-device rules unless its dish text is sent to
the server for Keton, which is a "transfer" in §13.6(vi)'s word; so on this
direction Wolt menus get the rule engine.

*Still uncertain.* Everything in section 2.3(a): the clauses still apply to
every request, and the Explore list is still Wolt's. This direction lowers
the exposure; it does not end the reliance the owner asked about.

### B. Open data for the list, the restaurant itself for the menu, links for the platforms

*The idea.* KetoClub stops presenting Wolt's and 10bis's content. Explore
shows restaurants from an open dataset; a menu comes from the restaurant's
own website, a scan, a paste or a QR code; Wolt is a button.

*Built.*

- A places file: a script that reduces Overture's monthly release (and
  OpenStreetMap's, where it adds a venue or a Hebrew name) to Israel's
  eating places, perhaps two or three megabytes, bundled with the app or
  fetched once from KetoClub's own static hosting. No third-party API is
  called at run time, so there is no quota and no cost.
- A venue search that reads that file on the device (nearby, by name, by
  distance: the existing Discovery screen, location picker and filters
  stay), behind the existing `VenueSearchService` interface.
- A card that says what is known: name, address, distance, and one of
  "menu on its website", "menu added by KetoClub users", or "no menu yet:
  scan it". Opening a venue with a website runs the D19 reader.
- A read path for the shared store, so one user's scan serves the next
  (section 3.4), and "Find on Wolt".
- Attribution lines for OpenStreetMap and the Overture sources in Settings.

*Removed.* Everything in A, plus `WoltVenueSearchService`, the discovery
proxy, the quick score entirely, and Wolt as the default way in. Whether the
Wolt and 10bis menu adapters stay, reachable only by pasting a link (the
left column of 2.3(e)), is question 1 of section 6.

*The price.* The Explore tab changes character. Today most cards lead to a
classified menu with prices; after B many lead to "no menu yet". Scores on
unopened cards go. Photographs go. "Open now" goes for most venues. Menus
from websites are less accurate than Wolt's. The list will contain closed
and misfiled places until users or a confidence cut-off thin them out.

*Still uncertain.* How good Overture's Israeli records are (not inspected);
how many Israeli restaurant sites the D19 reader can actually read (never
measured); whether users will scan enough menus to matter.

### C. KetoClub's own restaurant data, with permission where it can be had

*The idea.* The list and the menus become KetoClub's own asset: seeded from
open data, filled by users and by restaurants, and open to a written
agreement with either platform.

*Built.* Everything in B; then accounts or some lighter way to trust a
contribution; ratings and corrections (Phase 3's milestone C,
`backend_plan.md` §5); a way for a restaurant to submit its own menu; a
letter to Wolt and to 10bis (section 3.8); and, if question 6 of section 2.4
comes back badly, a Keton trained without Wolt's menus.

*Removed.* All Wolt and 10bis code that no agreement covers.

*The price.* The largest build by far, hosting that must stay up, and the
work of moderating what strangers upload.

*Still uncertain.* Whether a small free app can gather enough menus;
whether either company answers; whether free hosting carries it.

## 5. Recommendation

**Take direction B, and do its removals first.**

1. **Now, before anything is hosted or released:** stop the server fetching
   and storing Wolt and 10bis menus and lists; stop the automatic quick
   score; stop showing both platforms' photographs; replace the two recorded
   menus in the repository with invented fixtures. These are the four
   places where the exposure is highest (2.3(b), (c) and (e)) and they cost
   the product little: scores on unopened cards and pictures.
2. **Then build B's list:** the bundled places file and the on-device
   search. This is the part that answers the owner's sentence, "not rely on
   Wolt and 10bis", and it has no running cost. *(2026-12-16, D61: the
   phone's own Wolt venue list is gone without waiting for this list;
   Explore lists no venues on any platform, and the restaurant map, D44, is
   the list.)*
3. **In parallel, measure the two unknowns B rests on,** neither of which
   needs Wolt: open fifty Israeli restaurants from the Overture file and
   count how many are real, open and correctly placed; and run the D19
   reader on fifty real restaurant websites.
4. **Take section 2.4's questions to a lawyer once,** chiefly whether
   "paste a Wolt link", fetched by the user's own phone, may stay. Until
   there is an answer, the cautious default is to keep the link field but
   turn a Wolt or 10bis link into "Find on Wolt" and a prompt to scan or
   paste the menu. *(Settled by the owner on 2026-12-16, without waiting
   for a lawyer, `architecture.md` D61: the phone no longer fetches a Wolt
   or 10bis link. The link field stays, and such a link opens a page
   offering the Scan tab and the restaurant's own website, as in a browser;
   no "Find on Wolt" link was added.)*
5. **Only after 1 and 2, consider writing to Wolt** (direction C's letter).
   A request from an app that already shows none of their content, and
   sends them customers, is a stronger one.

Why not A: it keeps the Explore tab as a window on Wolt's catalogue, which
is the reliance the owner wants to end, and it leaves every clause of
section 1 in play. Why not C now: it is B plus a year of work, and B has to
exist first in any case.

## 6. Questions only the owner can answer

1. **Does "paste a Wolt link" stay?** It is the feature Phase 1 was built
   on and the best menus the app has. Keeping it, on the device only, is the
   least exposed form of the thing both companies forbid; removing it ends
   the question. The lawyer's answer informs this; the choice of how much
   risk to carry is the owner's. **Answered 2026-12-16:** "We're removing
   the Wolt menus from links on the phone: it becomes like in the browser."
   It does not stay; no platform reads Wolt or 10bis (`architecture.md`
   D61).
2. **Is an Explore tab where many cards say "no menu yet" acceptable?** That
   is what B looks like on the first day.
3. **Will there be a lawyer, and when?** If not before release, the cautious
   defaults in section 5 apply throughout.
4. **Should KetoClub write to Wolt or 10bis at all?** Asking may get a yes;
   it also puts the app in front of their legal teams.
5. **What happens to the Keton model?** It was trained on Wolt menus. The
   owner decides whether to wait for a lawyer's view, retrain on other text,
   or accept it. *(2026-12-16: "Don't change Keton's training for now.")*
6. **Is the repository staying public?** If so, the recorded menus should
   leave it, and whether their history must be rewritten is a decision with
   costs for every open branch.
7. **Photographs: none, or users' own?** B shows none. A later version could
   let a user attach her own picture of a dish, which brings its own rules.

## 7. What was not established

- When Wolt added the logged-out bracket to §12.3, and what its unpublished
  integration T&Cs say.
- Whether 10bis or Just Eat Takeaway has any partner API for Israel.
- Whether Wolt's endpoints answer without the web client's headers.
- Any Israeli judgment on scraping by that name; any on whether terms bind a
  visitor who never signed in; any applying *Ezra* to public data; any on
  showing a picture loaded from another site's server.
- The judgments in *Ezra*, *Maariv*, *JobMaster*, *A.Sh.I.R.*, *Malka* and
  *Tommy Hilfiger v. Swissa* themselves: each was read through a summary or
  an article, named where cited.
- The Privacy Protection Authority's position on scraping (it would matter
  only for personal data).
- A count of restaurants in Israel, and how many venues Wolt lists there.
- An OpenStreetMap count for Israel without the Palestinian territories.
- The quality of Overture's Israeli records, beyond the counts.
- Municipal open data other than Tel Aviv-Yafo's, and the Rabbinate's kosher
  records.
- The address format of Wolt's search page, for a "Find on Wolt" link.
- Google's Maps Platform terms as they stand today; they were read in full
  on 2026-09-24 and only the Places policies and prices were re-read.

## 8. Sources

Read 2026-12-07:

- Wolt, User Terms of Service - Israel: <https://explore.wolt.com/en/isr/terms>
  and <https://explore.wolt.com/he/isr/terms>
- Wolt robots.txt and sitemap: <https://wolt.com/robots.txt>,
  <https://wolt.com/sitemap.xml>
- Wolt for Developers: <https://developer.wolt.com/>,
  <https://developer.wolt.com/docs/getting-started/restaurant>,
  <https://developer.wolt.com/docs/faq>
- 10bis site regulations: <https://www.10bis.co.il/next/terms-of-use>
- 10bis robots.txt: <https://www.10bis.co.il/robots.txt>

Read 2026-12-08:

- Copyright Law, 5768-2007: <https://he.wikisource.org/wiki/חוק_זכות_יוצרים>
- Computers Law, 5755-1995: <https://he.wikisource.org/wiki/חוק_המחשבים>
- CA 8485/08 *FA Premier League v. Israel Sports Betting Council*:
  <https://versa.cardozo.yu.edu/node/425>
- Miriam Bitton, Database protection in Israel in comparative perspective,
  Moznei Mishpat 9 (2014):
  <https://sites.biu.ac.il/sites/default/files/inline-files/34%20-%20Database%20Protection%20in%20Israel.pdf>
- *Ezra*, summary:
  <https://law.co.il/en/news/2015/12/18/IL-high-court-defines-unauthorized-access-to-computer/>
- ICLG Copyright 2025, Israel chapter:
  <https://liadwhatstein.com/wp-content/uploads/2024/11/International-Comparative-Legal-Guide-Copyright-2025-Israel.pdf>
- *Malka v. Ava Financial*, summary:
  <https://cyberlaw.stanford.edu/blog/2011/09/israeli-court-says-no-forum-selection-clause-clickwrap-agreement>
- *Tommy Hilfiger v. Swissa*, summary:
  <https://www.legal500.com/intelligence/israel/media-telecoms-it-entertainment/legitimate-use-of-trademarks-within-advertising-and-promotion>
- Petah Tikva Magistrates' Court on RSS republication (2013), blog summary:
  <https://www.plagiarismtoday.com/2013/02/21/israeli-court-rules-rss-scraping-legal/>
- OpenStreetMap tag counts: <https://taginfo.geofabrik.de/asia:israel-and-palestine/>
- OSMF attribution and collective-database guidelines:
  <https://osmfoundation.org/wiki/Licence/Attribution_Guidelines>,
  <https://osmfoundation.org/wiki/Licence/Community_Guidelines/Collective_Database_Guideline_Guideline>
- Overpass usage: <https://dev.overpass-api.de/overpass-doc/en/preface/commons.html>
- Photon: <https://photon.komoot.io/>
- Overture Maps: <https://docs.overturemaps.org/attribution/>,
  <https://docs.overturemaps.org/guides/places/>,
  <https://stac.overturemaps.org/catalog.json> (release `2026-11-18.0`)
- CDLA Permissive 2.0: <https://cdla.dev/permissive-2-0/>
- Foursquare open places: <https://docs.foursquare.com/data-products/docs/access-fsq-os-places>
- Google Maps Platform prices, start page and Places policies:
  <https://developers.google.com/maps/billing-and-pricing/pricing>,
  <https://developers.google.com/maps/get-started>,
  <https://developers.google.com/maps/documentation/places/web-service/policies>
- Israeli government open data search:
  <https://data.gov.il/api/3/action/package_search?q=מסעדות>
- Tel Aviv-Yafo open data, FAQ: <https://opendatasource.tel-aviv.gov.il/en/Pages/faq.aspx>

Snippets only (search results, pages not opened), 2026-12-07 and 2026-12-08:
Wolt affiliate listings on Awin and other networks; press reports of the
"Just Eat" app in Israel; Supreme Court decisions on Google's and Facebook's
terms; awards for photographs copied from websites; the poidata.io count of
restaurants; the Tel Aviv-Yafo business datasets.

In this repository: `docs/menu_sources_research.md` (2026-09-24),
`architecture.md` D11, D13, D17, D19, D21, D24 to D28, `CLAUDE.md`,
`docs/KETON_SOURCES_EVAL.md`, `lib/utils/wolt_headers.dart`,
`test/fixtures/README.md`.
