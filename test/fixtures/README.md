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

## Restaurant names (`map/name_search.json`)

Ten **invented** restaurants, and what a typed name must find among them, in
order (`architecture.md` D101); `null` where it is too short to search by. Written
by hand. `test/utils/restaurant_name_search_test.dart` and
`backend/tests/test_map_search_route.py` both read it, so that the app and the
server find the same.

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
