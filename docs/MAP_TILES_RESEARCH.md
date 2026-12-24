# Map tiles for the public release (#649, #653)

Desk research of 2026-12-16. Nothing was signed up for and no key was
requested. Every page below was read on 2026-12-16 unless the row says
otherwise. Three small checks were run from a laptop: one Tel Aviv tile from
each provider that answers without a key, a dry run of a Protomaps extract
for Israel, and one day of the OpenStreetMap tile logs.

The owner decided on 2026-12-13 (#649): "OpenStreetMap's public tiles for the
Tel Aviv pilot, with credit shown; free tile providers are compared before the
public store release." This is that comparison.

## Checked again on 2026-12-24

- **OpenStreetMap's tiles may be used for a site that is open to everyone.** The
  [policy](https://operations.osmfoundation.org/policies/tiles/) does not forbid
  commercial use. It promises nothing: access "may be withdrawn at any point".
- The web build keeps the rules a browser can keep. In a release build at six screen
  sizes, tile requests carried a `Referer` and no `no-cache`, and the credit was
  on the map.
- **One opening of the map asks for 20 to 24 tiles on a phone** and 42 on a small
  tablet, counted at the map's first view, before any move. The table below
  assumed about 35.
- The two things the answer asked for: the server can now switch the tiles (D63),
  and the CARTO key still has to be requested. It is free, needs an email address
  and no card ([key page](https://www.carto.com/basemaps/apikey/)).
- To be able to switch without a new web deploy, set
  `KETOCLUB_MAP_TILE_ALT_URLS=https://basemaps.cartocdn.com` **before** the first
  one. If OpenStreetMap blocks the app, set on the server
  `MAP_TILE_URL_TEMPLATE=https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png?key=<key>`
  and `MAP_TILE_ATTRIBUTION=© OpenStreetMap contributors, © CARTO`, and name CARTO
  in the privacy policy. The key reaches every browser, so restrict it to the
  site's address in CARTO's dashboard.

## The answer

Keep OpenStreetMap's own tiles for the public release. They cost nothing, they
label Tel Aviv's streets in Hebrew, the app already uses them within the
OpenStreetMap Foundation's policy, and at the size KetoClub expects (about
2 tiles a second at 10,000 monthly users) the app is a small user of a server
that serves about 54,000 tiles a second. Two things should change before the
store release:

1. **The tile source should come from the server, not only from the build.**
   Today the URL is a `--dart-define`, so a block, or a move to another
   provider, needs a new store release. The OSMF policy recommends being able
   to switch "without needing a software update".
2. **A ready fallback with no cost: CARTO's raster tiles with a free key.**
   CARTO's tiles now need a key (a keyless tile reads "API KEY REQUIRED"),
   and from 1 December 2026 its free tier allows a commercial app 1,000,000
   tile requests a month (about 2,000 monthly users at the planning figure
   below). It is a URL and a credit change, nothing else.

Every hosted raster provider other than OpenStreetMap is either
non-commercial on its free tier (MapTiler, Stadia, Protomaps' own API) or
small (Thunderforest 150,000 tiles a month, Mapbox 200,000), and KetoClub is
"commercial" by their definitions because it takes tips and will sell
Premium. The only options that stay free at 100,000 users are vector tiles:
**OpenFreeMap** (hosted, no key, no limits, commercial use allowed, donation
funded, no guarantee) or **a Protomaps file KetoClub hosts itself** (188 MB
for Israel). Both need a vector layer in `flutter_map`, which is young
(see "Vector tiles in flutter_map"). That is the next step at about 10,000
monthly users, after a short spike on real phones.

## What the app does today

From `lib/utils/map_tiles.dart`, `lib/widgets/restaurant_map_view.dart` and
`architecture.md` D44:

- Raster tiles from `https://tile.openstreetmap.org/{z}/{x}/{y}.png`, 256 px,
  zoom 3 to 18, no retina tiles.
- `KETOCLUB_MAP_TILE_URL` and `KETOCLUB_MAP_ATTRIBUTION` change the source at
  build time. A blank attribution never leaves a map uncredited.
- User agent `club.keto.app` on phones (`userAgentPackageName`); the browser
  sends its own User-Agent and Referer on web.
- "© OpenStreetMap contributors" drawn on the map by its own widget.
- `flutter_map` 8.4.0, whose tile layer caches tiles on the device by itself
  from 8.2.0 on (honouring the server's cache headers).

Against the [OSM tile usage policy](https://operations.osmfoundation.org/policies/tiles/):

| Policy rule | The app |
|---|---|
| Use `https://tile.openstreetmap.org/{z}/{x}/{y}.png` exactly | Yes |
| Attribution "clearly on the map", not hidden behind a toggle | Yes |
| "A clear, unique User-Agent string that names your app"; generic ones "will be blocked" | Yes on phones (`club.keto.app`); the browser's own on web |
| Web: a valid Referer, no restrictive Referrer-Policy | Yes: `web/index.html` sets no Referrer-Policy |
| Honour `Cache-Control`/`Expires`/`Etag`; never send no-cache | Yes, `flutter_map`'s built-in cache on phones, the browser cache on web |
| No bulk download, no offline areas | Yes: the app fetches only what is on screen |
| Recommended: switch provider "without needing a software update" | **No.** The URL is fixed at build time |
| Commercial services: access "may be withdrawn" at any time; "no SLA or guarantee" | A risk, not a rule; covered by the fallback |

`flutter_map`'s own page on OpenStreetMap
([docs](https://docs.fleaflet.dev/tile-servers/using-openstreetmap-direct))
says the same: allowed, not guaranteed, prepare a backup. It also records that
in May 2025 more than 99 million tiles a day came from `flutter_map` apps that
did not name themselves, which is why the default user agent is blocked. The
app names itself, so this does not apply.

## How many tiles a user costs

Not measured. The planning figure is **500 tiles per monthly user**, from:

- The map is the first tab (D44), so every app open loads it. The business
  plan expects one menu on the days a diner eats out: about 12 opens a month.
- A phone screen (390 x 844 logical pixels) at 256-px tiles shows about
  15 tiles; with `flutter_map`'s one-tile buffer about 35. A zoom or a pan
  loads about as many again: about 75 tiles an open.
- The device cache serves repeat views of the diner's own area: about 40 new
  tiles an open. 12 x 40 is about 500.

A desktop browser shows about three times as many tiles; a heavy user many
more. The costs below are linear in this figure, so double it if the real
number is double. Once the app is public it can be measured: OpenStreetMap
publishes the daily tile rate of every app above 5 tiles a second
([tile logs](https://planet.openstreetmap.org/tile_logs/), `apps-*.csv`), and
`club.keto.app` will appear there by name at about 25,000 monthly users.

| Monthly users | Tiles a month | Average tiles a second |
|---|---|---|
| 1,000 | 0.5 million | 0.2 |
| 10,000 | 5 million | 1.9 |
| 100,000 | 50 million | 19 |

For scale, from OpenStreetMap's log for 2026-12-15: all users together, about
54,000 tiles a second; all of Israel, 143 a second; unnamed `flutter_map` apps,
2,460 a second; the last of the 284 apps the log names, 5 a second.

## Comparison table

"Commercial use on the free tier" matters because KetoClub takes tips
(D51) and plans Premium, so it "generates revenue" in every provider's sense.

| Provider | Free tier | Commercial use on the free tier | Credit required | Hebrew labels | Works with `flutter_map` | Sources (read 2026-12-16) |
|---|---|---|---|---|---|---|
| **OpenStreetMap** (tile.openstreetmap.org) | No quota number; "heavy use" may be blocked "without notice" | Allowed, but "access may be withdrawn" for commercial services; "no SLA or guarantee" | "© OpenStreetMap contributors", on the map | **Yes: streets in Hebrew** (the local `name` tag). Seen on a Tel Aviv tile, zoom 16 | Yes, today. Raster, no key | [tile policy](https://operations.osmfoundation.org/policies/tiles/), [flutter_map on OSM](https://docs.fleaflet.dev/tile-servers/using-openstreetmap-direct), [tile logs](https://planet.openstreetmap.org/tile_logs/) |
| **CARTO** basemaps (Voyager, Positron) | 1,000,000 tile requests a month for commercial use, 5,000,000 non-commercial, counted across all keys. **A key is required**: a keyless tile now reads "API KEY REQUIRED" | Yes, up to 1,000,000 a month (§12.d, "From 1 December 2026") | "© OpenStreetMap contributors, © CARTO", "prominent and conspicuous" | Mixed: city and place names English first (`name:en`), street names local (Hebrew), per CARTO's Voyager style. Raster tile not seen (needs a key) | Yes. Raster, `?key=` on the URL. Device cache limited to 30 days | [basemaps](https://carto.com/basemaps), [basemap terms](https://carto.com/legal/basemap-terms/) (updated 29 September 2026), [Voyager style](https://basemaps.cartocdn.com/gl/voyager-gl-style/style.json) |
| **Stadia Maps** | 200,000 credits a month; a raster tile is 1 credit | **No**: "Commercial use not allowed"; "Our free tier may only be used for non-commercial or evaluation purposes" | Required; text on their attribution page (not read) | Bilingual: Latin name, then the local non-Latin name (English and Hebrew together) on every label, per the Alidade Smooth style. Raster tile not seen (401 without a key) | Yes. Raster, `api_key` on the URL. Server-side caching forbidden; 7 days on the device | [pricing](https://stadiamaps.com/pricing/), [terms](https://stadiamaps.com/terms-of-service/) (effective 9 November 2026), [raster docs](https://docs.stadiamaps.com/raster/), [label language](https://docs.stadiamaps.com/tutorials/changing-the-map-label-language) |
| **MapTiler** Cloud | 100,000 API requests (and 5,000 SDK sessions) a month. A 256-px raster tile is 1 request, a 512-px one is 4. Over the limit "service will pause until the next month" | **No**: "limited to non-commercial use and research & development" | "MapTiler logo on the map" on Free | Not checked for the raster styles; Hebrew is possible in a custom style | Yes. Raster, `?key=`. `flutter_map` is billed per request, not per session | [pricing](https://www.maptiler.com/cloud/pricing/), [Cloud terms](https://www.maptiler.com/terms/cloud/), [sessions vs requests](https://docs.maptiler.com/guides/account/sessions-vs-requests/) |
| **Thunderforest** | 150,000 tiles a month ("Hobby Project": "Test out your ideas") | Unclear: terms say "Commercial use is permitted and encouraged" but the free plan is "to test out our product", "at our discretion" | "Thunderforest" and "OpenStreetMap contributors", with links | Not checked | Yes. Raster, `apikey` on the URL. On-device caching allowed; no pre-caching below Small Business | [pricing](https://www.thunderforest.com/pricing/), [terms](https://www.thunderforest.com/terms/) |
| **Mapbox** | Static Tiles API (what `flutter_map` uses): 200,000 tiles a month. A card is needed for production; overage is invoiced automatically | Yes | Mapbox logo plus text with at least three links | No Hebrew name field in Mapbox Streets (`name_he` does not exist); a style can show the local `name` | Yes. Raster through the Static Tiles API ("CARTO integration" URL) | [pricing](https://www.mapbox.com/pricing), [flutter_map on Mapbox](https://docs.fleaflet.dev/tile-servers/using-mapbox), [attribution](https://docs.mapbox.com/help/getting-started/attribution/), [Streets v8 fields](https://docs.mapbox.com/data/tilesets/reference/mapbox-streets-v8/), [sign-up](https://docs.mapbox.com/accounts/guides/signup/) |
| **OpenFreeMap** (hosted) | "No limits on the number of map views or requests"; no key, no sign-up | **Yes** | "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" | Tiles carry `name:he` on every label layer (checked in its TileJSON); default styles show Latin and Hebrew together; a self-hosted style can show Hebrew only | **Vector only** ("raster tile hosting" excluded): needs a vector layer (below) | [openfreemap.org](https://openfreemap.org/), [quick start](https://openfreemap.org/quick_start/), [GitHub](https://github.com/hyperknot/openfreemap), [TileJSON](https://tiles.openfreemap.org/planet) |
| **Protomaps**, a file KetoClub hosts | Not a service: one `.pmtiles` file. Israel (bbox 34.2,29.4,35.95,33.35), zoom 0 to 15: **188 MB** (measured by `pmtiles extract --dry-run` on build 2026-12-15). Hosted on Cloudflare R2 + a Worker, or on any server | Yes. The data is an ODbL produced work, "OpenStreetMap attribution required". (Protomaps' own hosted API is free only for non-commercial use) | "© OpenStreetMap" | **Yes**: `name:he` among 41 languages | **Vector only**: needs a vector layer (below) | [downloads](https://docs.protomaps.com/basemaps/downloads), [localization](https://docs.protomaps.com/basemaps/localization), [Cloudflare deploy](https://docs.protomaps.com/deploy/cloudflare), [API](https://protomaps.com/api), [R2 pricing](https://developers.cloudflare.com/r2/pricing/), [Workers pricing](https://developers.cloudflare.com/workers/platform/pricing/) |
| **OpenStreetMap vector tiles** (vector.openstreetmap.org) | As the raster policy: no number, best effort | As the raster policy | On the map, bottom right | Depends on the style KetoClub writes (Shortbread schema) | Vector only | [vector tile policy](https://operations.osmfoundation.org/policies/vector/) |

## Cost by size

At the planning figure (500 tiles per monthly user), 256-px raster tiles,
monthly, in US dollars, before tax. A cell names the cheapest plan that fits.

| Provider | 1,000 users (0.5 M tiles) | 10,000 users (5 M) | 100,000 users (50 M) |
|---|---|---|---|
| OpenStreetMap | $0 | $0 | $0, but 19 tiles a second would make KetoClub a named top user (risk of a block) |
| CARTO | $0 (under 1 M free) | $500 (Commercial: 10 M) | $1,500 (Commercial Plus: 50 M, at its cap) |
| Stadia | $20 (Starter: 1 M) | $80 (Standard: 7.5 M) | $625 (Professional $250 + 25 M at $0.015 per 1,000) |
| MapTiler (requests) | $30 (Flex: 500,000) | $705 (Flex + 4.5 M at $0.15 per 1,000) | $7,455 |
| Thunderforest | $125 (Solo Developer: 1.5 M) | $255 (Small Business: 15 M) | $525 (Large Business: 150 M) |
| Mapbox Static Tiles | $150 | $2,000 | $6,500 for the first 20 M, then a quote |
| OpenFreeMap | $0 | $0 | $0 |
| Protomaps on Cloudflare R2 + Worker | $0 (Workers free: 100,000 requests a day) | $5 (Workers Paid: 10 M included) | about $17 ($5 + 40 M at $0.30 per million) |

Notes:

- **MapTiler** with its own SDK is billed per session (25,000 included in Flex,
  then $2.50 per 1,000), which is much cheaper, but its SDK is not
  `flutter_map`; with `flutter_map` every tile is a request.
- **Mapbox** with 512-px tiles cuts the count about four times. Mapbox's own
  mobile SDK is billed per monthly user (25,000 free, then $4.00 per 1,000),
  but it would replace `flutter_map` and has no web build.
- **Protomaps on Cloudflare** also needs a domain in Cloudflare (the Worker
  caches only on a custom domain) and a Cloudflare account; R2 storage
  (10 GB) and reads (10 M a month) stay inside the free tier. On a fixed-price
  server the owner already pays for, the marginal cost is zero; its traffic
  allowance was not checked.
- Vector tiles cover more ground per request than 256-px raster tiles, so the
  OpenFreeMap and Protomaps counts are likely lower than shown.

## Vector tiles in flutter_map

Raster providers are a URL change in this app. OpenFreeMap and Protomaps are
not: they need a package that draws vector tiles under `flutter_map`. State on
pub.dev on 2026-12-16 (from `https://pub.dev/api/packages/<name>`):

| Package | Latest | Web | Notes |
|---|---|---|---|
| `vector_map_tiles` | 8.0.0 (2024-08-16); betas to 2026-09 | Not listed | **Discontinued**; pub.dev names `flutter_mapigrade` as the replacement |
| `flutter_map_vector_tiles` | 2.12.0 (2026-11-19) | Yes, without a disk cache; hosts must send CORS headers | MapLibre style JSON; verified with OpenFreeMap, Protomaps (`pmtiles://`), MapTiler, Stadia; one maintainer; says nothing about right-to-left text |
| `flutter_mapigrade` | 1.0.4 (published 2026-12-16) | Desktop browsers with WebGPU or WebGL2 | MapLibre Native through FFI under `flutter_map`; Android API 29+, iOS 15+; adds about 60 MB of native libraries; days old |
| `vector_map_tiles_pmtiles` | 1.5.2 (2026-10-31) | Not listed | Depends on the discontinued `vector_map_tiles` beta |

Not checked: whether either live package shapes Hebrew labels correctly
(right to left, joined to the street line), and how fast it draws on a
mid-range Android phone. `MapLibre`'s web renderer needs a separate
right-to-left plugin for Hebrew
([Protomaps localization](https://docs.protomaps.com/basemaps/localization));
a Flutter renderer uses Flutter's own text engine, which handles Hebrew, but
that was not tried.

## Recommendation

**OpenStreetMap's own raster tiles, kept for the public store release,** with:

1. **The tile source served by the backend** (URL and credit), the build
   define staying as the default for builds with no backend. A block then
   costs a config change, not a store review. This is an app and backend
   change and is not built.
2. **A CARTO key requested now** and CARTO Voyager raster kept as the ready
   fallback: $0 up to 1,000,000 tiles a month for a commercial app, the same
   `flutter_map` layer, credit "© OpenStreetMap contributors, © CARTO". The
   key goes in server config or a define, never in the repository.
3. **A move to vector tiles at about 10,000 monthly users**, or as soon as
   OpenStreetMap blocks the app or `club.keto.app` appears in its daily app
   log: OpenFreeMap, or the 188 MB Protomaps file on KetoClub's own hosting,
   after a one-to-two-day spike with `flutter_map_vector_tiles` on an Android
   phone, an iPhone and the web build, with Hebrew labels.

Why not the others: Stadia and MapTiler forbid commercial use on their free
tiers; Thunderforest's free plan is for testing; Mapbox is the most expensive
here and needs a card; CARTO is free only to about 2,000 users and then
$500 a month; the vector options are free at any size but need code that has
never run in this app.

## Open decisions

1. **Which tile provider for the public store release?**
   Options: keep OpenStreetMap; CARTO with a free key; OpenFreeMap (vector);
   self-hosted Protomaps (vector); a paid raster plan (Stadia from $20 a
   month, MapTiler from $30).
   Recommendation: keep OpenStreetMap.
   Why: $0, Hebrew street names, already built and within the policy, and at
   about 2 tiles a second at 10,000 users a small user of the server.
2. **Should the backend tell the app which tiles to use?**
   Options: yes (backend config, the define as default); no (keep the build
   define only).
   Recommendation: yes.
   Why: the OSMF policy recommends switching without an app update, and
   without it a block leaves a blank map until a new release passes store
   review.
3. **Which fallback, and get its key now?**
   Options: CARTO free key; Stadia Starter ($20 a month); none.
   Recommendation: CARTO, key requested now.
   Why: the only free raster tier that allows commercial use; a URL change.
4. **Which language should the map's labels be in?**
   Options: Hebrew street names for everyone (OpenStreetMap); English places
   and Hebrew streets (CARTO); English and Hebrew together (Stadia,
   OpenFreeMap's default); the UI's language (vector tiles only).
   Recommendation: Hebrew now; follow the UI language once on vector tiles.
   Why: Hebrew matches the street signs and most of the audience; raster
   tiles cannot change language per user.
5. **When to move to vector tiles?**
   Options: now; at about 10,000 monthly users or on a block; never (pay a
   raster provider instead).
   Recommendation: at about 10,000 monthly users or on a block, after a
   one-to-two-day spike.
   Why: it is the only path that stays free at 100,000 users, but the
   `flutter_map` vector packages are weeks to months old.

## What remains unmeasured

- Tiles per user: the 500 a month is arithmetic, not a measurement.
- CARTO, Stadia, MapTiler and Thunderforest raster tiles over Tel Aviv: not
  seen, since each needs a key. Their label languages come from their vector
  style files, which the raster tiles are assumed to follow.
- Whether OpenStreetMap would act on an app at 19 tiles a second: the policy
  gives no number.
- Hebrew label shaping and speed of `flutter_map_vector_tiles` and
  `flutter_mapigrade` on real phones.
- Thunderforest's and Stadia's attribution pages, and the traffic allowance
  of a fixed-price server for self-hosting.
