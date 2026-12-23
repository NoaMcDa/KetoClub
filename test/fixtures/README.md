# Fixtures

## Menus (`menus/*.json`)

Two **invented** menus as plain `Menu` JSON, the form a phone's cache and the
backend hold. No restaurant is meant.

- `inventa_with_options.json`: 12 categories, 56 dishes and their option groups,
  with `required` and `paid`. Hebrew text with direction marks and emoji. Its
  source is `wolt`.
- `inventa_hebrew_sections.json`: 19 Hebrew categories, 38 dishes. Its source is
  `tenbis`.

They are what the Wolt and 10bis mappers made of the invented platform replies
that stood here before `architecture.md` D69 deleted those mappers. The golden
corpus runs the rule engine, the fingerprint, the dish kinds, the score and the
language over them (`wolt_inventa`, `tenbis_inventa`), exactly as before. They
also stand for a menu that a phone cached before D61 and can still open.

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
`PhotonPlaceSearchService` sends a Komeet `User-Agent` on phones (a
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

## Diet rules

### `diet/diet_rules.json` — generated (`docs/DIET_PROFILES.md`)

What the backend's diet rules (`backend/app/facts`) answer for the 75
invented dishes of the unit table, for records at the edge of the validator
and for 1,000 seeded random ones; Keton's tree over every combination of its
facts; and records the validator refuses.
`test/utils/diet_rules_parity_test.dart` replays it against
`lib/utils/diet_rules.dart` and `lib/models/dish_facts.dart`. Python is the
source of truth: never edit the file, and after a rule changes there rewrite
it from `backend/`, or `tests/test_diet_rules_fixture.py` fails:

```bash
uv run python -m tests.test_diet_rules_fixture
```
