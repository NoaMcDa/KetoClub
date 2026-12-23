# Place search for "name the restaurant" (#650)

Desk research of 2026-12-12. Nothing was signed up for. No paid service was
called. Dates in the tables are the dates of the page copies the reading tool
served (most are 2026-12-11); where a page is older, the row says so.

## The answer

Keep Photon, which the app already calls (D28), as the first search, and stop
throwing away the restaurants it returns. Add a free list of restaurants that
KetoClub may keep and ship, built from the Overture Maps places file (about
12,354 Israeli restaurants, measured in `docs/RESTAURANT_SOURCES.md` on
2026-12-08) and searched on KetoClub's own backend. When neither finds the
place, the user adds it by hand: a name, and a pin at her own position or on
the map. Google Places is the best paid step up, and it is free up to about
10,000 searches a month, but its terms forbid keeping the name and address,
and keep coordinates for 30 days only. That conflicts with a community list
of restaurants, so it should stay a fallback idea, not the base. Wolt's venue
data cannot be the stored place: its terms forbid copying it. The 50-name
coverage sample could not be run from this sandbox (Photon and Nominatim
were refused by the network), so coverage is **not measured**; the method is
below.

## Comparison table

"Coverage on the sample" is the 50-name test the issue asks for. It was not
run. The "size" figures are whole-country counts, not the sample.

| Service | Coverage on the sample | Size of the restaurant data | Cost per 1,000 searches | Terms that matter | Sources (date read) |
|---|---|---|---|---|---|
| **Photon** (photon.komoot.io, OpenStreetMap) | Not measured | OpenStreetMap: 3,115 `amenity=restaurant`, 1,732 cafes, 1,687 fast food, for Israel and the Palestinian territories together | $0 | Public demo server: "You are welcome to use the API for your project as long as the number of requests stay in a reasonable limit. Extensive usage will be throttled or completely banned." No availability guarantee. No rate limit number is published. Answers `403` to Dart's default User-Agent (found in D28). Data is ODbL: credit "OpenStreetMap"; KetoClub's own data kept beside it is a "Collective Database", not share-alike | [GitHub README](https://github.com/komoot/photon) (copy 2026-10-24), [API docs](https://github.com/komoot/photon/blob/master/docs/api-v1.md) (copy 2026-11-25); counts: `docs/RESTAURANT_SOURCES.md` §3.1, measured 2026-12-08 on taginfo |
| **Nominatim** (public OSM server) | Not measured | Same OpenStreetMap data as Photon | $0 | Hard limit **1 request a second for the whole app**, all users together. No autocomplete. App must send its own User-Agent or Referer. Must be possible to switch it off from the server side "without a software update". "Apps whose main function is geocoding must run their own instance". Bulk or periodic queries forbidden. ODbL attribution | [Nominatim usage policy](https://operations.osmfoundation.org/policies/nominatim/) (copy 2026-12-11), [search API](https://nominatim.org/release-docs/latest/api/Search/) (2026-12-12) |
| **Overture Maps places**, as a file KetoClub searches itself | Not measured | 19,654 eating and drinking places with country `IL`, 12,354 of them `restaurant`; 96% with an address; 54% with confidence 0.7 or more | $0 (monthly public download; search runs on the backend or the device) | CDLA Permissive 2.0 (Meta, Microsoft), Apache 2.0 (Foursquare), CC0: may be stored, changed and shipped; no share-alike. Quality is uneven (Facebook pages: closed, duplicated or not restaurants) | `docs/RESTAURANT_SOURCES.md` §3.2, measured 2026-12-08 on release `2026-11-18.0`; licences read there from [Overture attribution](https://docs.overturemaps.org/attribution/) |
| **Google Places API (New)** (paid) | Not measured; best known coverage in Israel (not measured) | Not stated | **$0 up to the free caps.** Autocomplete sessions that end in a Place Details call: "currently free". Place Details Essentials (`location`, `formattedAddress`): 10,000 free a month, then **$5.00**. `displayName` is a Pro field: 5,000 free, then **$17.00**. Text Search Pro (needed for name, address, location): 5,000 free, then **$32.00**. A billing account is required | Place ids may be kept "indefinitely". Coordinates "for up to 30 consecutive calendar days". Must not "copy and save business names, addresses, or user reviews". Google Maps logo (or "Google Maps" text) beside results | [Pricing](https://developers.google.com/maps/billing-and-pricing/pricing) (copy 2026-12-11), [fields per SKU](https://developers.google.com/maps/documentation/places/web-service/data-fields) (copy 2026-12-11), [usage and billing](https://developers.google.com/maps/documentation/places/web-service/usage-and-billing) (copy 2026-12-11), [policies](https://developers.google.com/maps/documentation/places/web-service/policies) (copy 2026-12-11) |
| **Mapbox Search Box API** (the other paid service) | Not measured; Israel and Hebrew not mentioned on the pages read | Not stated | 500 sessions a month free, then **$3.00 per 1,000 sessions** ("introductory preview pricing"); requests: 50,000 free, then $1.00 per 1,000. Mapbox's Geocoding API has no restaurants: "The Geocoding v6 API no longer provides POI data" | Storage terms for Search Box results not found on the pages read. For the Geocoding API, temporary results "are not allowed to be cached"; permanent ones may be stored, cost $5.00 per 1,000 with no free tier, and need a card on file | [Mapbox pricing](https://www.mapbox.com/pricing) (copy 2026-12-11), [Search Box API](https://docs.mapbox.com/api/search/search-box/) (copy 2026-12-11), [Geocoding API](https://docs.mapbox.com/api/search/geocoding/) (copy 2026-12-11), [temporary vs permanent](https://docs.mapbox.com/help/dive-deeper/understand-temporary-vs-permanent-geocoding.md) (2026-12-12) |
| **Wolt venue data** (phone only, D39) | Not measured; Wolt lists 334 venues around Herzliya alone (D27) | Name, address and `[longitude, latitude]` per venue, read on the phone (`WoltVenueMapper`) | $0 | Terms (updated 30 July 2026): "Wolt prohibits scraping or otherwise conducting any systematic retrieval of data"; the user will not "collect, use, copy, or transfer any information obtained from the Wolt Service without the consent of Wolt". D39 already removed every server-side Wolt fetch | [Wolt Israel terms](https://explore.wolt.com/en/isr/terms) (copy 2026-12-10); `architecture.md` D39 |

### Notes on the table

- **Cost per 1,000 searches for Google.** One "name the restaurant" search is
  an Autocomplete session that ends in one Place Details call. The session's
  autocomplete requests are free when it ends in Place Details. So 1,000
  searches cost $0 up to 10,000 a month if only coordinates and address are
  asked for, then $5.00. Asking Place Details for the name moves the call to
  Pro: $0 up to 5,000, then $17.00. The name shown in the suggestion list
  comes with the autocomplete reply, but it may not be saved.
- **Photon already returns restaurants.** The recorded reply
  `test/fixtures/photon/photon_herzl_tel_aviv_default.json` (recorded
  2026-11-12) holds two `amenity=restaurant` features ("Donkey Fresh Mex",
  "PokeShop") on the `house` layer. Today's mapper turns them into street
  addresses and drops the restaurant name and type. Photon can also filter by
  tag (`osm_tag=amenity:restaurant`, marked deprecated in favour of
  `include`/`exclude` categories) and bias by position (`lat`, `lon`).
- **Whether Wolt can supply the place.** Technically yes on a phone: the venue
  list carries name, address and coordinates. But keeping that place in the
  community store is copying "information obtained from the Wolt Service",
  and D39's direction is to stop exactly that. A Wolt link may stay a link
  on a place KetoClub found elsewhere; it should not be the place's source.

### Hebrew and English names

- OpenStreetMap keeps one `name` plus `name:he`, `name:en` and others. Of the
  3,115 restaurants: 84.9% have a name, 59.6% an English name, 37.4% a
  Hebrew name (`docs/RESTAURANT_SOURCES.md` §3.1, 2026-12-08). The `name` tag
  itself is in whatever language the mapper chose: in the recorded fixture
  both restaurants are named in English.
- Photon's public server returns names in English, German, French and the
  local name ("The dumps contain names in English, German, French and local
  language", [README](https://github.com/komoot/photon)). It has no Hebrew
  language; D28 sends `lang=default` for Hebrew. Whether a Hebrew query finds
  a place whose `name` is English (and the other way round) was **not
  tested**.
- Nominatim's `namedetails=1` returns "a full list of names for the result",
  including language variants. Whether its search matches `name:he` was
  **not tested**.
- Overture has a primary name and language-tagged common names; how many
  Israeli records carry both a Hebrew and an English name was **not
  checked**.
- Google and Mapbox: Hebrew support was not confirmed on the pages read.
- Whatever the source, KetoClub's own place record should hold both a Hebrew
  and an English name field, filled from the source where it has one and by
  users otherwise.

## Recommendation

1. **Search order, all free:** KetoClub's own place list first (the Overture
   file, loaded into the backend's database and searched there, with
   OpenStreetMap places added where they bring a venue or a Hebrew name),
   then Photon through the existing `/v1/places/search` route with the
   restaurant kept as a restaurant (name, type, OSM id) instead of an
   address. Do not call Nominatim from the app: one request a second for all
   users together and no autocomplete. It is fine for a one-off check or a
   script.
2. **Store KetoClub's own record**, not the provider's: names (Hebrew and
   English), coordinates, address, and the source id (`osm:node/…` or the
   Overture id) for later updates. ODbL needs "OpenStreetMap" credited; the
   menus and verdicts beside it stay KetoClub's.
3. **Fallback when nothing is found: add it by hand.** The user types the
   name, then sets the place with "I am here" (the device position) or a pin
   on the map, or picks a street result from the existing street search. The
   address can be filled from that street search. A hand-added place is
   marked as user-added until a second user or a moderator confirms it.
4. **Next step up, if coverage proves too thin:** Google Places Autocomplete
   plus Place Details Essentials, free to 10,000 searches a month and $5.00
   per 1,000 after, used only to find the coordinates; KetoClub keeps the
   place id and asks the user to confirm or type the name herself, since
   Google's name and address may not be saved. This should be measured on the
   sample before it is chosen.

## What remains unmeasured

- **The 50-name coverage sample, for every service.** This sandbox refused
  connections to photon.komoot.io, nominatim.openstreetmap.org,
  consumer-api.wolt.com and the Google and Mapbox APIs. No number was
  invented. Method for the owner (about 30 minutes, free):
  1. Pick 50 real restaurants in three cities (for example 17 in Tel Aviv,
     17 in Jerusalem, 16 in Haifa), mixing chains and small places, with
     each one's true location from walking past it or from a map. Write the
     name as the sign shows it, and in the other language where one exists.
  2. For each name, send one Photon request:
     `https://photon.komoot.io/api/?q=<name> <city>&limit=5&bbox=34.2,29.4,35.9,33.4`
     with a User-Agent naming the script, at most one request a second.
  3. Send the same to Nominatim:
     `https://nominatim.openstreetmap.org/search?q=<name>, <city>&countrycodes=il&format=jsonv2&namedetails=1&limit=5`,
     one request a second, own User-Agent. Fifty requests is within the
     policy for a one-off check.
  4. Search the Overture file for the same names within the city (a
     throwaway script over the Israel extract).
  5. Count a hit when one of the first five results is an eating place within
     200 m of the true location. Count Hebrew and English queries apart.
  6. Optionally run the same 50 through Google Places Autocomplete inside the
     free cap, to see the gap a paid service would close.
- Photon's real throttling threshold for an app (no number is published).
- Whether Mapbox Search Box covers Israeli restaurants or Hebrew, and whether
  its results may be stored.
- How good Overture's Israeli restaurant records are (closed, duplicated or
  not restaurants), not checked by eye.
- Regional prices: the Google and Mapbox figures above are the global list.
