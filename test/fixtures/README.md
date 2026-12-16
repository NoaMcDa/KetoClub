# Fixtures

## Wolt

### `wolt_inventa_menu.json` — invented, in the real shape

An **invented** menu in the shape of Wolt's consumer-assortment reply (`GET consumer-api.wolt.com/consumer-api/consumer-assortment/v1/venues/slug/{slug}/assortment`). No venue called Inventa is meant: every category name (bar the generic headings the dish-kind vocabulary reads, such as `רטבים`, `בירות`, `שתייה`, `לקוחות יקרים`), dish name, description, option name and value, price, id, checksum, blurhash and image URL (all under `example.invalid`) was made up on 2026-12-08. The keys, nesting, types, counts and joins are those of a real reply recorded for #168: 12 categories, 56 items, 48 option groups, 0 variant groups, every `subcategories` list empty, no top-level `currency`. Its `_fixture_note` says it is invented.

It replaced the real recording `wolt_hamosad_menu.json` on the owner's decision of 2026-12-08: this repository is public, and it holds no menu recorded from a real platform. The recording is still in git history; removing it from there would need a force-push the owner has not approved. The invented menu keeps what the tests rely on: Hebrew text with direction marks (`U+202B`) and emoji, burgers, combos with a mandatory side and drink, sides, wings, sauces, beers (with `alcohol_permille` and an age restriction), soft drinks, a `"price": 0` notice line under a notice heading, items with an empty `images` list, two `option_id`s with no matching group, and item-level option names that differ from their group's. The rule engine's verdicts on it are a similar mix to the recording's (28 modifiable, 16 non-keto, 12 order-as-is on the defaults).

It is **the** fixture `WoltMenuMapper` is tested against (`wolt_menu_mapper_test.dart`), the one `wolt_fixture_shape_test.dart` checks field by field, a decode + map row in `test/tool/perf_menu_test.dart`, and the `wolt_inventa` case of the golden corpus. Its `_fixture_note` first key doubles as the mapper's unknown-top-level-key test.

Why this endpoint: the previously-shipped `/v4/venues/slug/{slug}/menu/data` endpoint answers `HTTP 200` with a zero-byte body for every anonymous caller (measured on 2026-09-25, with and without the full web-client header set). The synthetic `/v4`-shaped `wolt_vitrina_lilinblum_menu.json` that used to stand in here was removed with the port.

What this payload does **not** exercise, so `wolt_menu_mapper_test.dart` builds small synthetic, assortment-shaped maps inline for it rather than keeping a second fixture: a dish id listed under two categories, an `item_id` absent from `items[]`, a null or absent `description`, a populated `subcategories` list, a non-null `disabled_info`, a top-level `currency`, and malformed images.

`wolt_fixture_shape_test.dart` also pins this file's counts (12/56/48, no top-level `currency`, every listed `item_id` present), so an edit that quietly loses half the menu fails loudly until those numbers are updated on purpose.

### `wolt_malformed_menu.json` — synthetic

A plausible 2xx body of the wrong shape (an error envelope with none of `categories`/`items`), used to exercise the `platformChanged` path in `wolt_menu_mapper_test.dart`. It says so in its own `_fixture_note`.

### Checking the live shape

```bash
tool/record_wolt_fixture.sh <venue-slug>
```

From any machine that can reach `consumer-api.wolt.com` (this repository's sandbox and CI cannot — the egress proxy 403s the CONNECT). It sends the web-client header set `lib/utils/wolt_headers.dart` sends (keep the two in sync), fails loudly on a non-200, an **empty body** (the symptom that retired `/v4`) or a non-JSON body, redacts any field whose key looks like a token/secret/session/credential and any string value shaped like a bearer token or JWT, writes `test/fixtures/wolt_{slug}_menu.json` pretty-printed with a `_fixture_note` object (venue, UTC time, endpoint, headers, redactions), and runs `wolt_fixture_shape_test.dart` against it.

**Never commit the recording.** It is a real venue's menu: use it to see whether Wolt's shape moved, carry any change of shape into `wolt_inventa_menu.json` with invented text, and delete it.

## Wolt discovery

`wolt_pages_restaurants.json` (the `GET pages/restaurants` "near me" list)
and `wolt_pages_search.json` (the `POST pages/search` by-name result) are
**synthetic**, not recorded responses: neither `consumer-api.wolt.com` nor
`restaurant-api.wolt.com` is reachable from this build environment. Both
say so in their own first key, `_fixture_note`, which
`test/services/venue/wolt/wolt_venue_mapper_test.dart` asserts is ignored.

They are hand-built from the venue object `phase2_discovery_research.md`
§2.1 documents (the union of what 2026 clients read), extended with every
shape variation `WoltVenueMapper` must survive: two sections, a venue
listed in both (dedupe, first wins), an item with no `venue` at all (a
promo tile, a dish result), a venue with no `location`, one with
`online: false`, one with neither an item `image` nor a `brand_image`, an
integer `rating.score`, Hebrew and English names, and unknown keys at the
top level and inside a section, an item, a venue and a rating.

The last two venues of `wolt_pages_restaurants.json` (`hasadnaot-grill`,
`sokolov-salads`; invented names) are shaped as live Wolt sends a venue
(#549, checked against a live `pages/restaurants` answer on 2026-12-07,
which was not kept): `city` is an empty string, as it was for every one of
333 venues, and the city lives only at the end of a Hebrew `address` —
after a comma (`הסדנאות 10, הרצליה`) or, as in 143 of the 333, with no
comma at all (`סוקולוב 81 רמת השרון`), which gives no city.

**Neither file has ever been a real Wolt response.** Re-record both per
`phase2_discovery_research.md` §2.4 (steps 1, 2 and 5: copy the two
requests' JSON responses from wolt.com's own traffic in DevTools, redact
with `tool/record_wolt_fixture.sh`'s rules, keep a `_fixture_note` first
key) before release. `wolt_venue_fixture_shape_test.dart` then checks the
recorded shape against every field the mapper reads. A real response may
not contain every variation above; keep a few hand-added items alongside
the real ones rather than losing that coverage.

## 10bis

`tenbis_inventa_menu.json` is an **invented** menu in the shape of 10bis's
`GET https://www.10bis.co.il/NextApi/GetRestaurantMenu?culture=he-IL&uiCulture=he&restaurantId={id}&deliveryMethod=delivery`
reply, the endpoint 10bis's own web app reads (#468, closing #44). The older
`api/v1.0/Restaurants/{id}/Menu` answers 404 for every id. No restaurant
900001 is meant: every category, dish, description, choice, sub, price, id
and image URL (under `example.invalid`) was made up on 2026-12-08. The
envelope (`Errors`, `Success`, `Data.resId`, `Data.categoriesList`, a zeroed
`ShoppingCartGuid`), keys, nesting, types and counts are those of a real
reply trimmed to two dishes per category: 19 categories, 38 dishes, 66
choices, 295 subs, Hebrew text with trailing spaces in headings, dishes with
an empty `dishImageUrl` (10), an empty `dishDescription` (21) or no choices
(21), and sweet, bread, pasta, pizza, salad, soup,
drink, wine and coffee lines. Its `_fixture_note` key (the Wolt fixtures'
convention) says it is invented. The shape test
(`tenbis_fixture_shape_test.dart`) covers every `tenbis_*_menu.json` but the
malformed one automatically.

It replaced the real recording `tenbis_19156_menu.json` on the owner's
decision of 2026-12-08, as the Wolt menu was replaced; the recording is
still in git history.

The variations this menu does not show (a string `dishId`, a
decimal `dishPrice`, a duplicated dish id, a category without a numeric
`categoryID`, 10bis's two "no such restaurant" answers) are inline
payloads in `tenbis_menu_mapper_test.dart` and the golden corpus
(`tool/golden/golden_corpus.dart`, `tenBisSyntheticPayloads`). The two
not-found shapes were observed live: `Success: false` with an
`InvalidParameters` error for a non-numeric id, and
`Data.categoriesList: null` for an id no restaurant has, both with a 200.

`tenbis_malformed_menu.json` is **synthetic**: a plausible 2xx body of the
wrong shape (no `Success`, no `Data`), for the `platformChanged` path.

To check the live shape, from any machine that can reach `www.10bis.co.il`,
record a reply **outside the repository** and never commit it:

```bash
curl -sS -A 'Mozilla/5.0' -H 'Accept: application/json'   'https://www.10bis.co.il/NextApi/GetRestaurantMenu?culture=he-IL&uiCulture=he&restaurantId={id}&deliveryMethod=delivery'   -o /tmp/tenbis_menu.json
```

The backend has no 10bis route to record through any more
(`architecture.md` D39). Carry any
change of shape into `tenbis_inventa_menu.json` with invented text, then
regenerate the goldens (D25).

## Restaurant websites (`website/*.html`)

**Synthetic**, hand-written for issue #181 (`architecture.md` D19); each says so
in a leading HTML comment. No real restaurant site has been recorded: they pin
the locator's cases, not any real site's markup. `jsonld_menu.html` carries a
schema.org `Menu` (sections, a nested section, a nameless item, a malformed
block); `menu_link.html` links its menu page from the nav (and a Wolt link that
must not be followed); `hebrew_menu_link.html` says `תפריט` only in a link's
text; `legacy_encoded_menu_link.html` links it only as `תפריט`
percent-encoded in `windows-1255` (`%FA%F4%F8%E9%E8`), which is not UTF-8;
`pdf_link.html` links a menu PDF on a file host beside a wine-list PDF;
`no_menu.html` has none of these; `menu_page_separate_prices.html` (Hebrew) and
`menu_page_inline_prices.html` (English) are the two price layouts
`WebsiteMenuLocator.menuText` reads, and `menu_page_double_slash_prices.html`
(issue #718) writes each price after a double slash (`name // 28 ₪`);
`dish_column_with_accessibility_pdf.html` (issue #717) is an English homepage
whose only PDF is its accessibility statement and whose Hebrew dishes are set
as a column of names, then a column of their prices. The four `not_a_menu_*.html` pages (issue
#577) are shaped like non-menu sites QA round 1 saw read as menus on
2026-12-08 (an events calendar, a magazine's headlines, a review widget, a
cookbook's table of contents), in invented text; each has priced lines and
none is a menu. Replace or supplement them with real,
redacted pages once a machine can fetch some, and record which sites they came
from.

## Photon street search (`photon/*.json`)

**Recorded, real**, for issue #449 (`architecture.md` D28): two replies from
Photon's public instance (`https://photon.komoot.io/api/`), recorded
2026-11-12 from a laptop with the exact request the app sends (`limit=15`,
`bbox=34.2,29.4,35.9,33.4`, `layer=house`, `layer=street`), stored as
returned (pretty-printed, nothing redacted; they are public OpenStreetMap
data and carry no user data).

- `photon_herzl_tel_aviv_default.json`: `q=` the Hebrew for "Herzl 10 Tel
  Aviv", `lang=default`. Nine `house` features; it shows Photon returning one
  address under three spellings of the city, which the mapper's dedupe step
  merges.
- `photon_dizengoff_en.json`: `q=dizengoff`, `lang=en`. Eight segments of one
  `street` plus three other features.

Photon sends `Content-Type: application/json` with no charset, which is why
both clients decode `bodyBytes` as UTF-8. These were recorded with Python's
own `User-Agent`; Photon answers `403` to Dart's default one, which is why
`PhotonPlaceSearchService` sends a KetoClub `User-Agent` on phones (a
fixture cannot show that: a mocked client never sees Photon's check). To re-record, send the same `GET`
with any HTTP client and save the body; keep to a handful of requests (the
public instance is fair-use).

### `photon_restaurants_synthetic.json` — synthetic (issue #651)

Invented places in the shape of a Photon reply to the restaurant search
(`osm_tag=amenity`), written by hand on 2026-12-12 because Photon was not
reachable from the environment that built the "Which restaurant is this?"
step. No real restaurant is meant. It holds one restaurant mapped twice
(a point and its building, which the mapper merges), a café, a fast-food
place named by its district, a bank (dropped: no food), a relation with no
street, a place named only by a number (dropped), one abroad (dropped) and
a bar with no address. `photon_restaurant_mapper_test.dart` reads it; the
recorded `photon_herzl_tel_aviv_default.json` above also holds two real
`amenity=restaurant` features, which the same test maps. No live restaurant
search has been sent from the app.
