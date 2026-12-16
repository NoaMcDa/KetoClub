# Seeding the map from restaurants' own websites

`architecture.md` D49, issue #674, decided by the owner in #649.

The launch map needs at least 30 Tel Aviv restaurants. This tool finds
Tel Aviv restaurants that have their own website, reads each menu with
KetoClub's website reader, classifies it with Keton, and writes a report.
**Nothing goes on the map until you approve a row.** Approved
restaurants are uploaded as pins "added by KetoClub".

No Wolt or 10bis data is read or stored, and no Tabit or Ontopo data
either. A restaurant that also sells on Wolt can still become a pin, but
only from its own website.

## What you need

- The backend checked out and synced: `cd backend && uv sync`.
- `uv` on your PATH. The list step runs Overture's official tool with
  `uvx overturemaps`, so nothing is added to the backend's dependencies.
- The Keton bundle (`uv run python tools/fetch_model_bundle.py`, see
  `backend/README.md`). Without it the tool still reads menus, but every
  menu is reported "not classified: model unavailable" and has no score.
- For PDF menus that have no text layer, Tesseract (`TESSERACT_CMD` in
  `backend/.env`). Without it those PDFs are reported "the PDF has no text
  layer and no Tesseract is set up".
- For the approve step only: the address of a running KetoClub backend
  that has the menu store on (`MENU_STORE_ENABLED`, the default).

## The four steps

Run everything from `backend/`. Every file goes into one work folder,
`seed_work/` by default (`--work-dir` changes it). Git ignores it.

```bash
cd backend
uv run python tools/seed_from_websites.py list
uv run python tools/seed_from_websites.py read --bundle bundle/keton-0.5.1
uv run python tools/seed_from_websites.py report
# open seed_work/report.html, mark approve=yes in seed_work/report.csv
uv run python tools/seed_from_websites.py approve --backend-url https://<your backend>
```

### 1. `list`: who to read

This step downloads two place lists once and caches them in
`seed_work/cache/`:

- **OpenStreetMap**, through the Overpass API (`overpass-api.de`): one
  query for `amenity=restaurant|cafe|fast_food` with a `website` or
  `contact:website` tag, inside Tel Aviv-Yafo's administrative boundary
  (found by its Wikidata id, Q33935). The reply is cached in
  `cache/overpass.json`.
- **Overture Maps places**, through Overture's official command
  `overturemaps download --bbox=… -f geojson --type=place`. It reads the
  public GeoParquet release on Overture's S3 bucket. The result is cached
  in `cache/overture_places.geojson`. A place is kept when it is in the
  `food_and_drink` part of Overture's taxonomy (`taxonomy.hierarchy[0]`),
  its address's locality is Tel Aviv-Yafo (the box also covers Ramat Gan,
  Givatayim and Bnei Brak), it is not marked closed, it has a website, and
  its `confidence` is at least 0.5. These field names are those of release
  2026-11-18.0. The older `categories` field and its `eat_and_drink` root
  no longer exist.

The two lists are merged. An Overture place closer than 75 m to an
OpenStreetMap place, with the same name (one may contain the other) or the
same website, is the same restaurant. That restaurant keeps
OpenStreetMap's id and position, with Overture's id beside it. A
restaurant's place id is the one the app's "Which restaurant is this?"
step uses: `osm:node/123` for an OpenStreetMap place, so a user who later
names the same place lands on the same row. A place that only Overture
lists gets `overture:<GERS id>`.

Every website is checked before anything is fetched. A website on Wolt,
10bis, Tabit or Ontopo is skipped ("platformWebsite"). So is one that is
not the restaurant's own ("notOwnWebsite"): a social profile, a listing,
ordering or map site, or a short link. The list of those hosts is
`NOT_OWN_HOSTS` in `backend/app/seed/candidates.py`.

The result is `seed_work/candidates.json`.

| Flag | Default | |
|---|---|---|
| `--skip-osm`, `--skip-overture` | off | use one source only |
| `--overture-release` | latest | pin an Overture release, such as `2026-11-18.0` |
| `--overture-bbox` | `34.739,32.029,34.852,32.147` | west,south,east,north |
| `--overture-min-confidence` | `0.5` | Overture's own estimate that the place exists |
| `--duplicate-metres` | `75` | how close two places must be to be one |
| `--refresh` | off | download again instead of using the cache |

When one source cannot be reached, the step goes on with the other and
prints a warning that names it.

#### A hand-made list (`--sources`)

`--sources <path>` adds restaurants chosen by hand (#646), each with the menu to read: the PDF or menu page on the
restaurant's own website, which the open-data lists do not know. They come
first in `candidates.json`. An OpenStreetMap or Overture place that is one
of them (the same id, or the same name or website under 75 m) is dropped,
and only fills in the source id the listed row lacks. With `--skip-osm
--skip-overture`, the list is the file alone:

```bash
uv run python tools/seed_from_websites.py list \
  --sources <seed-data folder>/tel_aviv_726/tel_aviv.csv --skip-osm --skip-overture
```

**The list is never committed** (owner, 2026-12-16). It lives in the
seed-data folder on the owner's machine, `C:\Users\noada\KetoClub-seed-data`,
outside any repository; `tel_aviv_726/` is the latest work folder. Instead
of `--sources`, the path can be set once in `KETOCLUB_SEED_SOURCES`. `list`
refuses a sources file inside the repository, `.gitignore` ignores
`backend/tools/seed_sources/`, and `backend/tests/test_no_seed_data.py`
fails if a seed CSV or menu file is tracked under `backend/` or `tool/`.

The step reads these columns and ignores the rest, which are notes for
whoever keeps the list:

| Column | |
|---|---|
| `id` | the place id, `osm:node/123` (or `way`, `relation`), else `overture:<GERS id>`: the one the app's "Which restaurant is this?" search (Photon) gives for the place |
| `name`, `address` | as the pin shows them |
| `latitude`, `longitude` | the pin's position |
| `menu_url` | what the `read` step reads; empty → `website` |
| `website` | the restaurant's own website |

A row with no place id, name, position or address to read is left out
with a warning that names its line, and so is a second row for one id. A
menu on Wolt, 10bis, Tabit, Ontopo or a site that is not the restaurant's
own is listed but never read, as for an open-data place.

The `read` step's rules hold for these rows too, but a list of menus
chosen by hand asks each site for one document, often on a shared file
host (`static.wixstatic.com`, for one): raise `--max-pages-per-site`
(for example to 50) so the third menu on one host is not refused.
`--delay` still spaces the requests to one host.

The file holds only names, addresses, places and links, never a menu's
text (#646), and still stays out of the repository.

The reader takes a menu page's own text or a PDF (one with no text layer
is read by Tesseract, when `TESSERACT_CMD` is set). It does not read a
menu that is only pictures: an image answers `unsupportedContent`. Such
restaurants are kept apart in a second CSV in the seed-data folder,
with the page and the image addresses (`image_urls`), and are read like a
photographed menu (#646, see "Keeping a run" below); `--sources` is never
pointed at it.

### 2. `read`: read and classify each website

Each distinct website is read once: a chain's branches that share one
website share one read. The tool reads the same way a link pasted into the
app is read. It runs the backend's own `POST /v1/website-menu` inside the
tool process, so nothing is reimplemented:

- robots.txt is honoured for `KetoClubBot` (else `*`). A site that
  disallows it is reported "robots.txt does not allow KetoClubBot" and its
  pages are never requested. A 5xx or unreachable robots.txt means the
  site is not read.
- Only public addresses are fetched, with size caps. A site that opts out
  of AI use (`X-Robots-Tag: noai`, `tdm-reservation`, or their `<meta>`
  forms) is not read.
- The menu is the page's JSON-LD, the page's own priced text, its one menu
  link, or a PDF. A PDF is read by the scan reader.
- The menu is classified by Keton under the source `website`, with every
  dish in one pass.

On top of that, the tool adds its own rules:

- **One request every 3 seconds per site** (`--delay`), robots.txt
  included. Different sites do not wait for each other.
- **At most 3 documents per site per run** (`--max-pages-per-site`;
  robots.txt is not counted).
- **No request ever goes to Wolt, 10bis, Tabit, Ontopo or a host in
  `NOT_OWN_HOSTS`.** This holds even when a restaurant's own site
  redirects there. Such a redirect is refused before it is sent and
  reported as "platformWebsite".
- **An honest User-Agent**:
  `KetoClubBot/1.0 (+https://github.com/NoaMcDa/KetoClub; map seed from
  restaurant websites)`. `--contact-url` replaces the page it names. It
  names no e-mail address.
- **Timeouts**: 15 s per read, and one deadline for each fetch with all its
  redirects (60 s plus room for the pacing).

The tool keeps nothing in a database and uploads nothing in this step.
Results are appended to `seed_work/reads.jsonl` as they come in, and each
menu found is saved in `seed_work/menus/` (file names are hashes, not
addresses). **The step can be stopped and run again.** Websites already
read are skipped unless you pass `--refresh`. `--limit 20` reads only the
next 20 websites, which is a good first run.

### 3. `report`: what was found

This step writes `seed_work/report.csv` and `seed_work/report.html`, one
row per restaurant, in this order: menus found first (best keto score
first), then the rest. The columns are the restaurant, its address and
position, its website, its OpenStreetMap and Overture ids, whether a menu
was found, why not, page or PDF, the number of dishes, how it was
classified, the keto score, and the green, yellow and red counts. Counts
cover food only, as on the map (D21).

"Classified" is one of:

- `Keton 0.5.1`
- `not classified: model unavailable` (no bundle, or it failed to load)
- `not classified: English menu (D40)` (the store refuses English menus
  until Keton-en exists)
- `not classified: menu in another language`
- `not classified: Keton timed out`, `… failed`, or `… budget ran out`

The score and counts are shown only for a Keton analysis.

Writing the report again keeps every `approve` mark already made.

### 4. `approve`: put the approved restaurants on the map

1. Write `yes` in the `approve` column of each row you want on the map.
   `y`, `x`, `1`, `true` and `כן` also count.
2. Run the step with your backend's address. Use `--dry-run` first to see
   what would be sent.

Set `KETOCLUB_ADMIN_TOKEN` in your shell to the backend's `ADMIN_TOKEN`
first; the step refuses to run without it (a dry run needs none).

Each approved row is uploaded through the backend's operator route
`POST /v1/admin/seed-menus`, sent with `Authorization: Bearer <token>`. It
stores the menu exactly as the app's own upload does when a user names a
restaurant (`POST /v1/menus`, D46), but marks its pin `seed`, "added by
KetoClub". The public route never accepts that mark, so only someone with
the token can add one. The upload carries:

- `source: "website"` and `platform_id: "place/<place id>"`
- the saved menu
- the analysis without its options, only when Keton made it (a rules
  answer is never stored, D24)
- the place's `latitude`, `longitude`, `address` and `place_id`, its name,
  and the city (`--city`, default `תל אביב-יפו`)

A row is refused before any request when its website, or the saved menu's
address, is on a platform. A row with no menu is refused too.

The operator route spends no install's rate limit. The tool waits 1 s
between uploads (`--interval`) and waits a minute and tries again after a
429. A 404 means that backend has no menu store or no seed route, and a
401 or 503 means the token was refused or the backend has no
`ADMIN_TOKEN`; either stops the run. The outcome of every row is in
`seed_work/uploads.csv`.

### Keeping a run, and uploading it to a hosted backend later

`approve` reads only the work folder: `candidates.json`, the menus in
`menus/` and the marks in `report.csv`. It reads no website again, so a
kept work folder can be uploaded again at any time, to any backend. The
folder holds menus' text, so it is kept outside the repository.

The Tel Aviv list (#646) was read on 2026-12-16 and the owner approved it.
Every row whose Hebrew menu Keton classified is marked `yes`: 42 of the 53.
The 7 menus read in English wait for the reader to prefer a site's Hebrew
menu, and the 4 with no menu found are left out. There is no hosted backend
yet, so the rows were uploaded only to a local one, to check them on the
map. The work folder is kept on the owner's machine in the seed-data
folder, outside any repository, as `tel_aviv/`.

Once a hosted backend exists (#109, #666), this one command puts the
approved rows on its map:

```bash
cd backend
KETOCLUB_ADMIN_TOKEN=<the hosted backend's ADMIN_TOKEN> \
  uv run python tools/seed_from_websites.py \
  --work-dir <seed-data folder>/tel_aviv approve \
  --backend-url https://<the hosted backend>
```

Run it with `--dry-run` first (no token needed) to list what it would
send. Running it twice is harmless: a restaurant already stored is
refreshed (200), not added again.

The four menus that are only pictures are not uploaded by this command.
They were read like a photographed menu (`POST /v1/scan`: Tesseract, then
Keton, run locally). The seed route takes only website menus, so they were
uploaded the way the app uploads a scan after "Which restaurant is this?"
(`POST /v1/menus`, `source: scan`, with the place). Their pins say
"photographed or pasted", not "added by KetoClub". The seed-data folder
keeps each upload body in `tel_aviv_images/uploads/`. To send them to a
hosted backend:

```bash
for body in <seed-data folder>/tel_aviv_images/uploads/*.json; do
  curl -sS -X POST https://<the hosted backend>/v1/menus \
    -H 'Content-Type: application/json' \
    -H "X-KetoClub-Install-Id: $(openssl rand -hex 16)" \
    --data-binary @"$body"
done
```

If that backend enforces App Check on writes, it refuses these four.
Photograph them in the app's Scan tab instead.

## How long it takes

Measured on 2026-12-13 against Overture release 2026-11-18.0 (the
Overpass API could not be reached from that machine, see below):

- The Overture download for the Tel Aviv box took about 4 seconds:
  38,391 places, 49 MB of GeoJSON.
- That gave **1,606** Tel Aviv food places with a website, of which **1,137**
  may be read (181 were on a platform, 288 were not the restaurant's own),
  on about **960 distinct websites**.
- Reading costs at least one robots.txt and one page per website, 3 s apart,
  plus a menu link or PDF on some (3 s more), plus Keton's time for each menu
  found (seconds to tens of seconds on one CPU, `docs/KETON_BUDGET.md`). Expect
  **roughly two to four hours** for the whole list. This is an estimate:
  the whole list has never been read. The 53-row hand-made Tel Aviv list
  took 12 minutes on a laptop on 2026-12-16.
- `approve` took 23 s for 42 rows against a local backend on 2026-12-16
  (`--interval 0.5`; every upload answered in under 0.25 s).

## Politeness and what may be read

The tool reads only a restaurant's **own** website. It never reads Wolt,
10bis, Tabit or Ontopo, and skips social, listing and ordering sites. It
honours robots.txt and AI opt-out signals, sends one request every few
seconds per site under a User-Agent that names KetoClub and a page about it,
and reads at most a few documents per site.

What it keeps and publishes are facts about dishes: their names, whether
they suit keto, and the counts and score. These come from the restaurant's
own menu and are shown with a link to the restaurant. It does not
republish a site's descriptions, photographs or layout as its own. The
downloaded place lists are open data: OpenStreetMap under the ODbL, and
Overture places under their per-source licences (CDLA-Permissive-2.0 for
the places measured here). This is a description of what the tool does, not
legal advice.

Nothing scraped is committed. The work folder is ignored by git: the
caches, `reads.jsonl`, `menus/`, the report and the upload log.

## What has not been verified

- **One live run, from a laptop, and no hosted upload.** On 2026-12-16
  the read step read the 53 restaurants of the hand-made Tel Aviv list
  (#646). It found 49 menus, and Keton classified 42 of them. `approve`
  then uploaded the 42 to a local backend over a scratch SQLite file, and
  the local web build showed them on the map. The open-data lists
  (Overture, Overpass) have not been read live end to end, and no hosted
  backend has received an upload. Five Hebrew sites lost their menu to the
  reader: it followed the site's one menu link to the English version
  (D40 leaves an English menu unclassified).
- **The Overpass query has never been sent.** `overpass-api.de` was blocked
  on that machine. The query and the reply's shape follow the Overpass
  documentation, and the fixture is synthetic. The Wikidata id Q33935 for
  Tel Aviv-Yafo's boundary is unchecked.
- **Overture was downloaded live once**, through the same S3 data the
  `overturemaps` tool reads. Overture's release catalogue
  (`stac.overturemaps.org`) was blocked, so the release was named by hand.
  The `uvx overturemaps download` command itself has run only up to that
  catalogue lookup. The fixture is synthetic, in the shape of that
  download.
- **No real upload has run.** The operator route and the `seed` pin
  source are proven against the in-process backend on SQLite only.
