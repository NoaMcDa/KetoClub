# KetoClub backend

A small FastAPI service that reads and classifies menus for every platform
built with `KETOCLUB_BACKEND_URL`: a menu the app already holds, pasted text,
photographed or PDF pages, and a restaurant's own website.

**It fetches nothing from Wolt or 10bis** (`architecture.md` D39). The menu
proxies, the venue-discovery proxies, `/v1/venue-menus` and `/v1/venues/*`
are gone and answer 404, the `menu_cache` table that held their raw replies
is dropped at startup, and the menu store holds only scanned, pasted and
website menus: it refuses a `wolt`, `tenbis`, `tabit` or `ontopo` upload
with 422 (#603 added the last two), and the rows an older server stored for
those sources are deleted at startup. While it looks for a menu on a
restaurant's website (`/v1/website-menu`), the reader skips a link to Wolt,
10bis, Tabit or Ontopo as if the page did not have it, and never fetches it
(#603). `/v1/classify` still accepts a menu of any source a client sends.

**The backend is an accelerator, never a dependency.** With no backend URL
configured, the app behaves exactly as it does without one, including the
web build's paste-a-link path.

**It serves every platform built with `KETOCLUB_BACKEND_URL`** (`architecture.md`
D25, which amends D17). The app asks it first for complete results — an
analysis, a scan, a website menu — and uses its own engines only when this
service cannot answer. A phone built with the define sends it the anonymous
install id, dish text and scan pages. The website-fetch route below still
exists for the web build's fallback.

**Every verdict is made on this server and costs nothing to run.** (Dish
facts for diets other than keto are read by a paid model, off by default:
see "Dish facts".) A text
menu is analysed by Keton, the trained dish classifier
(`CLASSIFIER_ENGINE=keton`), or by the rule engine stamped with its reason.
Since #506/#507 (`architecture.md` D33) `/v1/scan` reads photographed and
PDF pages here with no tokens (a PDF's text layer, else Tesseract) and
classifies them the same way. See "`POST /v1/scan`" below.

Routes shipped so far:

| Route | Issue | Install id? | Limiter? | What it does |
|---|---|---|---|---|
| `GET /v1/health` | #94 | no | no | `{status, version, model_configured, model_version}`; the last two are `true` and the card version only with `CLASSIFIER_ENGINE=keton` and a bundle loaded (#527), never a path |
| `POST /v1/website/fetch` | #181 | **yes** | **yes** (`WEBSITE_RATE_LIMIT_PER_MINUTE`, and per host) | One restaurant page or PDF for the web build, fetched politely (D19), see below |
| `POST /v1/menus` | #310 | **yes** (rate limiting only) | **yes** (`RATE_LIMIT_*`) | Stores one opened menu in the anonymous shared store, see below |
| `GET /v1/menus/{source}/{platform_id}` | #310 | no | no | Reads one stored menu back, see below |
| `GET /v1/restaurants?bbox=…` | #652 | **yes** (rate limiting only) | **yes** (`RESTAURANTS_RATE_LIMIT_PER_MINUTE`) | The stored menus inside a box that have coordinates, with a food-only score and counts, for a map, see below |
| `GET /v1/restaurants/{source}/{platform_id}` | #652 | **yes** (rate limiting only) | **yes** (the same bucket) | One of them with its stored menu and analysis, see below |
| `GET /v1/map/tiles/{cell}` | D47 | **yes** (rate limiting only) | **yes** (`MAP_TILES_RATE_LIMIT_PER_MINUTE`) | The restaurant pins of one geohash5 cell, with an ETag, see "The map, a cell at a time" |
| `GET /v1/map/config` | D63 | no | no | The map's tile source (`MAP_TILE_URL_TEMPLATE`, `MAP_TILE_ATTRIBUTION`), or nulls for the app's own; light bucket, cacheable for an hour |
| `GET /v1/map/clusters/{cell4}` | D47 | **yes** (rate limiting only) | **yes** (the same bucket) | Pin counts and centres per geohash5 child of one geohash4 cell, with an ETag, see below |
| `POST /v1/confirmations` | #656 | **yes** (counted once per install, never stored) | **yes** (`CONFIRMATIONS_RATE_LIMIT_*`) | "I ordered this and it worked" for one dish of a restaurant on the map, as an anonymous count (D54) |
| `GET /v1/confirmations/{source}/{platform_id}` | #656 | **yes** (rate limiting only) | **yes** (`CONFIRMATIONS_READ_RATE_LIMIT_PER_MINUTE`) | How many diners each dish of that restaurant worked for (D54) |
| `POST /v1/classify` | #333 | **yes** | **yes** (`KETON_RATE_LIMIT_*`, only for a Keton inference; empty → the rules stamped `rateLimited`; and `RULES_RATE_LIMIT_*` for a rules answer; empty → 429) | A complete analysis of a menu the client holds (D25), see below |
| `POST /v1/facts` | D64 | **yes** (rate limiting only) | **yes** (`FACTS_RATE_LIMIT_*`, only when the model is asked), and a monthly money cap | A menu's dishes as diet-neutral facts, read by a paid model; **off by default** (503 `notConfigured`), see "Dish facts" |
| `POST /v1/text-menu` | #333 | **yes** | **yes** (`KETON_RATE_LIMIT_*`, only for a Keton inference; empty → the rules stamped `rateLimited`; and `RULES_RATE_LIMIT_*` for a rules answer; empty → 429) | A pasted menu, read and analysed (D18, D25), see below |
| `POST /v1/scan` | #334, #506, #507 | **yes** | **yes** (`KETON_RATE_LIMIT_*`, only for a Keton inference; empty → the rules stamped `rateLimited`; and `RULES_RATE_LIMIT_*` for a rules answer; empty → 429) | Menu pages read with no tokens (a PDF's text layer, else Tesseract) and analysed like a paste (D33), see below |
| `POST /v1/website-menu` | #334 | **yes** | **yes** (`WEBSITE_*` for each fetch, `KETON_RATE_LIMIT_*` for a Keton inference) | A restaurant's site fetched, read and analysed (D19, D25), see below |
| `POST /v1/places/search` | #449 | **yes** (rate limiting only) | **yes** (`PLACE_SEARCH_RATE_LIMIT_PER_MINUTE`) | A typed street geocoded through Photon into at most six places; nothing stored, see below |
| `GET /v1/admin/metrics` | #539 | no (`Authorization: Bearer <ADMIN_TOKEN>`) | no | Operator only: the classification counters as JSON; 503 `notConfigured` with no `ADMIN_TOKEN`, 401 `unauthorized` without the right token, see below |

The website route, `POST /v1/menus`, the two restaurant routes, the four
D25 routes and the street search require `X-KetoClub-Install-Id`
and enforce a per-install limit (`/v1/scan` spends Keton's bucket or the
rule engine's, and nothing for reading the pages). A missing or malformed
install id is answered
`400 {"reason":"badResponse"}`.

The other community routes are later issues (`backend_plan.md` §5).

### No outside model service for an analysis (#557)

No analysis route sends dish text or a page to an outside model service. The
one route that can is `POST /v1/facts`, which gives no verdict and is off by
default ("Dish facts", D64). Only `app/facts_model/` may name a provider:
nothing else in `app/`, `tools/` or `.env.example` does
(`tests/test_no_gemini.py` pins it). `POST /v1/chat` answers 404; an older database's `chat_cache`
table is dropped at startup (`app/services/cache_purge.py`,
`drop_retired_tables`). Keton's bucket and, since #761, the rule engine's are the only analysis buckets; Keton's empty,
it is the rules stamped `rateLimited` on every route. A setting
an older release read, still in `.env`, is ignored at startup with one
`ketoclub.config` warning naming it, never its value (see "Configuration").

## The website fetch route

`POST /v1/website/fetch` (#181, `architecture.md` D19) fetches **one**
restaurant page or PDF for the web build, which cannot read another site
itself (no CORS). Finding the menu on the page — JSON-LD, a `/menu` /
`תפריט` / `.pdf` link, or the page's own text — is the app's job, on every
platform (`lib/services/menu/website/`); this route only fetches, politely.
Phones fetch sites directly under the same rules (D17), so the two must be
kept in step.

- **Request:** `{"url": "https://…"}` (at most 2048 characters) with the
  `X-KetoClub-Install-Id` header. The URL travels in the body so the request
  log, which records the route path, never holds it.
- **Success:** `200 {"kind": "html" | "pdf", "content_type", "body",
  "final_url"}` — `body` is the decoded page for `html` (by its `charset`,
  UTF-8 by default and whenever the declared one is unknown or wrong) and
  standard base64 for `pdf`; `final_url` is the URL
  after redirects, the base the app resolves relative links against.
- **Failures,** each `{"reason", "status_code"}` with its own reason, which
  the app maps one to one (`BackendWebsiteFetcher.reasonFor`):

  | Status | `reason` | When |
  |---|---|---|
  | 400 | `invalidUrl` | not `http`/`https`, user info in the URL, a port other than 80/443, or a host that resolves to a non-public address (checked again on every redirect, and by the connection itself) |
  | 400 | `badResponse` | missing or malformed install id |
  | 403 | `disallowedByRobots` | the site's `robots.txt` disallows `ketoclubbot` (or `*`) for the path |
  | 403 | `aiReserved` | `X-Robots-Tag: noai`, `tdm-reservation: 1`, or their `<meta>` forms |
  | 404 | `notFound` | the site answered 404 or 410 |
  | 413 | `tooLarge` | over `WEBSITE_MAX_HTML_BYTES` or `WEBSITE_MAX_PDF_BYTES` (declared or streamed) |
  | 415 | `unsupportedContent` | neither HTML nor a PDF |
  | 422 | `jsOnlyPage` | a page that renders only with JavaScript: almost no text beside an executable script, or a `<noscript>` asking for JavaScript (a page carrying JSON-LD is left to the app) |
  | 429 | `siteRateLimited` | the per-host limit (the site's budget, shared by every install) |
  | 429 | `rateLimited` | the per-install limit |
  | 502 | `offline` | the site (or its `robots.txt`) could not be reached, answered 5xx on `robots.txt`, or its host did not resolve |
  | 502 | `siteRefused` | the site turned the reader away (#617): 401, 403, 429 or 451, or a bot protection's challenge (`cf-mitigated: challenge`) on the page or in place of its `robots.txt`; asking again gets the same answer |
  | 502 | `upstreamStatus` | any other non-2xx from the site, or more than five redirects |
  | 504 | `timeout` | the site did not answer in time: one read over 15 s, the whole fetch (every hop and its `robots.txt`) over `WEBSITE_FETCH_DEADLINE_SECONDS`, or reading the page over `WEBSITE_PARSE_BUDGET_SECONDS` |

**Crawl hygiene** (the research's §4.4 and §6 posture):

- **Logged out and named.** Nothing of the inbound request is forwarded —
  no cookie, no credential, no install id. Every request sends
  `WEBSITE_USER_AGENT`, which names the fetcher and a contact URL, plus
  `Accept` and `Accept-Language: he,en`.
- **Public hosts only.** The host must resolve only to globally routable
  addresses; loopback, private, link-local, multicast and reserved addresses
  are refused before any request, on the first URL and on every redirect.
  NAT64 (`64:ff9b::/96`, `64:ff9b:1::/48`) and IPv4-compatible (`::a.b.c.d`)
  addresses are refused outright, and an IPv4-mapped one is judged by the
  IPv4 address it maps.
- **The connection dials what was checked** (#267). The website routes have
  their own HTTP client (`app/services/website_transport.py`) whose network
  layer resolves the host once per connection, refuses it unless every
  address is public, and connects to those addresses, never to the name.
  A DNS server that answers a public address to the check and a private one
  to the connection (DNS rebinding) gets `invalidUrl`, on every hop and on
  `robots.txt` alike; TLS still verifies the certificate for the host name.
  The client ignores `HTTP(S)_PROXY`/`ALL_PROXY` (`trust_env=False`): a proxy
  would resolve the name itself, outside this guard. A deployment that can
  only reach the internet through a proxy cannot use the website routes.
- **`robots.txt` first,** per scheme and host, cached in memory for
  `WEBSITE_ROBOTS_TTL_SECONDS`: the groups naming `ketoclubbot`, else `*`;
  longest match wins, a tie goes to `Allow` (RFC 9309). A 4xx (or a 3xx,
  which is not followed) means no rules; a 5xx or no answer means the site is
  not fetched at all. It is streamed and read only up to
  `WEBSITE_MAX_ROBOTS_BYTES` once inflated (#269); `*` wildcards are matched
  without a regex, so no pattern can backtrack (#268). Rules and paths are
  compared with their percent-escapes normalised (RFC 9309 §2.2.2, #272):
  `/%6denu` is `/menu`. The cache keeps at most 1024 hosts (#272).
- **AI opt-outs are honoured** as refusals, not warnings.
- **Rate limits,** in memory: `WEBSITE_HOST_RATE_LIMIT_PER_MINUTE` fetches per
  site across every install (a paste costs at most two), and
  `WEBSITE_RATE_LIMIT_PER_MINUTE` per install, so the route is no open proxy.
- **Size caps** before and while reading the body, on the bytes after
  decompression and checked as they are inflated (#269): only `gzip` and
  `deflate` are asked for, zlib never inflates more than a byte past the
  cap, and any other `Content-Encoding` is `unsupportedContent`. A gzip bomb
  costs its cap, not its inflated size.
- **Time bounds** (#269): 5 s to connect and 15 s per read, and one
  deadline, `WEBSITE_FETCH_DEADLINE_SECONDS` (20 s), for the whole fetch, so
  a server dripping a byte at a time cannot hold the request open.
- **Reading off the event loop** (#268): the page judge (and, for
  `/v1/website-menu`, the ported reader) runs in a worker thread within
  `WEBSITE_PARSE_BUDGET_SECONDS` (10 s). The tag-stripping passes are linear
  (`app/website/linear.py`): a 2 MB page of unclosed `<script>` tags, which
  took about half an hour as regexes, takes well under a second. They give
  the regexes' exact results, pinned by a differential test and, for the D25
  port, by the goldens.
- **Nothing is kept or republished.** No page is cached server-side; the one
  log line per fetch (logger `ketoclub.website`) carries the host and the
  outcome only — never the path, the query or the body.
- **No Wix `_api` calls** and no headless browser (#180 decides the first).

```bash
curl -sS localhost:8000/v1/website/fetch \
  -H 'Content-Type: application/json' \
  -H 'X-KetoClub-Install-Id: 0123456789abcdef0123456789abcdef' \
  -d '{"url": "https://example.com/"}'
```

## The D25 analysis routes (#333)

`POST /v1/classify`, `POST /v1/text-menu`, `POST /v1/scan` and
`POST /v1/website-menu` answer with complete results: the Dart `Menu` and
`MenuAnalysed` JSON (camelCase, `app.keto.models`), read by the ported
website reader (`app/website/`) and analysed on a server with
`CLASSIFIER_ENGINE=keton` by Keton (`app/model/`, `architecture.md` D31), or
by the ported rule engine (`app/keto/`). The ports are proven equal to the
Dart code by the golden corpus; see "Keeping the port honest" below. `backend_plan.md` §3.3 is the contract; in short:

- **Options** are `{netCarbLimitGrams: 1..50, dietaryConstraints: [...]}`,
  each constraint one of the three Dart dietary constraints
  (`seedOilFreeConstraint`, `dairyFreeConstraint`, `carnivoreOnlyConstraint`)
  verbatim, at most once (422 otherwise).
- **The analysis** carries the request's options and `schemaVersion: 1`.
  Its engine is Keton's `{"kind": "model", "model": "keton", "version":
  "0.4"}` (#514), or the rule engine's `{"kind": "rules", "reason": …}`:
  `notConfigured` (engine `off`, a source not listed, no bundle loaded),
  `rateLimited` (Keton's bucket empty) or `badResponse` (Keton failed). A
  rules answer is never an error here. The rule engine works in worker
  threads, 40 dishes at a time, and spends a bucket of its own
  (`RULES_RATE_LIMIT_*`, #761): empty, the answer is 429 `rateLimited` and
  the app judges the menu with the rule engine it carries
  (`/v1/website-menu` answers the menu with `analysis: null` instead). A
  menu with more than `CLASSIFY_MAX_DISHES` dishes is 413 `tooLarge`. An app older than #514 cannot read
  `kind: "model"`.
- **Analysis cache** (`analysis_cache`, `ANALYSIS_CACHE_TTL_SECONDS`): keyed
  by `sha256(menuDigest|model|schemaVersion|netCarbLimitGrams|constraints)`,
  where `menuDigest` is a sha256 of every category name and dish id, name,
  description and option the classifier reads (#464; never the 32-bit scan
  fingerprint, which a crafted menu can be made to match).
  A hit is free; only a Keton analysis is written. A hit whose dish ids do
  not match the menu's (the same dishes under other ids) is a miss. A row's
  `model` is `keton-<bundle version>+<copy fingerprint>`, so a new bundle
  version or a change to Keton's copy (#551, "The Keton runtime" below)
  misses the old rows. A row that no longer validates as a `MenuAnalysed`
  (one written before #557, with an engine kind or a `netCarbsEstimate`
  this server no longer has) is a miss and ages out. A Keton key holds no options
  either (`sha256(menuDigest|model|schemaVersion)`, #552): see **Keton**
  below.
- **Keton** (#527, `CLASSIFIER_ENGINE=keton` with a bundle loaded): the
  order is the analysis cache, Keton, then the rule engine. Only a source
  listed in `KETON_SOURCES` (#536; by default every source with a converter,
  `wolt,tenbis,scan,website`, the owner's decision on #504) reaches Keton; any
  other source, or one with no converter, is the rules stamped
  `notConfigured`, with no cache read and no bucket spent. `engine_plan` in
  `app/services/classify.py` is the one function that decides: `off` (the
  kill switch: the rules stamped `notConfigured`, no cache read, no bucket),
  `keton`, or `rules` (engine `keton` with the source unlisted or no bundle
  loaded). Keton spends its own bucket (`KETON_RATE_LIMIT_*`) just before an
  inference: empty, every route answers 200 with the rules stamped
  `rateLimited`, not a 429 (#557; `/v1/classify` and `/v1/text-menu` used
  to answer 429). A dish whose Keton input does not
  validate (#544) takes the rule engine's verdict inside the Keton-stamped
  analysis; a menu with no valid dish, an inference error and an analysis
  that does not validate are the rules stamped `badResponse`. The request's
  options are recorded on the analysis but change no Keton verdict (#526),
  so changing only the options never runs Keton again (#552): the row is
  served, no bucket spent, with the request's options in place of its own,
  and any dish in it that the rule engine decided is decided again under
  them (the rule engine applies the dietary toggles). At most
  `MODEL_MAX_CONCURRENT_INFERENCES` inferences run at once; a request waits
  for one only until `KETON_DEADLINE_SECONDS` after its Keton step began,
  then answers 200 with the rules stamped `timeout` (not cached, counted as
  `queue_timeout`; a running inference is never cut off).
  Only a menu's first `KETON_MAX_DISHES` dishes go to Keton; the rest take
  the rule engine's verdict inside the Keton analysis, as a dish whose input
  did not validate does (#552). With `KETON_BACKGROUND_TAIL` on (the
  default) the answer then carries `improvement: {id, state: "queued",
  kind: "dishes"}` and a background job judges those dishes with Keton,
  taking the inference slot only when no request waits, writes the complete
  analysis to the analysis cache and answers on
  `GET /v1/scan/improvements/{id}` with the same menu (D38). Since #507 the menu `/v1/scan` reads, and a
  website's PDF menu, go to Keton like any other (sources `scan` and
  `website`). An unsure green
  is a plain `modifiable` with the fallback kitchen question and
  `unsure: true` (`architecture.md` §6.2).
- `/v1/classify` (body ≤
  `CLASSIFY_MAX_BODY_BYTES`, else 413 `payloadTooLarge`) and
  `/v1/text-menu` never write `stored_menus`; a menu or text with no dish is
  422 `noDishesFound`.
- The install id keys Keton's bucket only: it is never stored, never
  logged on these routes, and never handed to the prediction log.
- `/v1/scan` and `/v1/website-menu` are below.

```bash
curl -sS localhost:8000/v1/text-menu \
  -H 'Content-Type: application/json' \
  -H 'X-KetoClub-Install-Id: 0123456789abcdef0123456789abcdef' \
  -d '{"text": "Steak\nPasta carbonara", "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []}}'
```

## `POST /v1/scan` (#334)

`{pages: [{mimeType, data}], options}`: one to six pages, each `image/jpeg`,
`image/png`, `image/webp` or `application/pdf`, `data` strict standard base64,
at most `SCAN_MAX_PAGES` pages (422 otherwise) and `SCAN_MAX_PAGE_BYTES`
decoded per page (413 `tooLarge` otherwise). The body is read by hand under a
cap sized for the largest valid request (about 24 MiB at the defaults, under
Cloud Run's 32 MiB request cap; `architecture.md` D35), so a bigger one is
413 `payloadTooLarge` before any parsing. The app keeps every page under the
cap, shrinking a PDF menu over it on the device, so it never expects either
413; it shows one as its own "too large" message.

Since #506/#507 (`architecture.md` D33) the pages are read here, with no
tokens, by `app/reading/`:

1. **A PDF page with a text layer** is read from it through pypdfium2: words
   with their boxes, sizes and font weights. No pixels, no OCR.
2. **A scanned PDF page** is rendered in grey at 300 dpi and read by
   Tesseract.
3. **A JPEG or PNG** is wrapped as a one-page PDF, rendered in grey, scaled
   up when small (towards a 2400 px short side, at most 3x) and read by
   Tesseract; a WebP goes to Tesseract as it is.

Tesseract runs as `tesseract stdin stdout -l heb+eng --psm 3` with TSV
output, one page at a time and within `OCR_PAGE_TIMEOUT_SECONDS`; at most 30
PDF pages and 6 OCR pages a request are read. A pure structurer
(`app/reading/structure.py`) then turns the positioned words into a menu:
right-to-left lines, columns, prices joined by position, names told from
descriptions by font or by shape, wrapped lines joined, headings as
categories, phone numbers, hours and the like dropped, and each dish with
its `page` (D22). The menu is `scan/<fingerprint hex>`, priced 0, and is
analysed as a pasted menu is (`classify`, source `scan`): the analysis
cache, Keton, then the rule engine.

| Status | When |
|---|---|
| 200 | `{menu, analysis}`, also when only some pages could be read; `X-KetoClub-Cache` says where the analysis came from |
| 503 `notConfigured` | no dish was read and some page needed Tesseract, which the server does not have (`TESSERACT_CMD` empty or naming nothing); the app says reading photographs is not available yet |
| 422 `tooSmall` | no dish was read and some page was too small to read (#588); the body adds `tooSmallPages` and, when any, `unreadPages`, and the app asks for the photos to be taken again, closer |
| 422 `noText` | no dish was read, every page was read, and none held writing: a blank page, a photo of no text (#588) |
| 422 `noDishesFound` | nothing read is a dish (a page that is not a menu, a page that could not be read, bytes that are no picture) |
| 503 `busy` | `SCAN_MAX_WAITING` scans wait for the reader already, or this one waited `SCAN_MAX_WAIT_SECONDS` (#764); the app reads it as the server being unavailable |
| 504 `timeout` | `SCAN_DEADLINE_SECONDS` passed with no dish read (#764) |

At most `SCAN_MAX_CONCURRENT_READS` scans are read at once, in a worker
thread; `SCAN_MAX_WAITING` more wait their turn, each holding its decoded
pages only. A scan has `SCAN_DEADLINE_SECONDS`, its wait included: a read
still going then stops and answers with the pages it has read (the others are
in `unreadPages`), and a scan whose client has gone stops within about a
second, a running Tesseract included. The files themselves are opened in a
process of their own (`app/reading/pdf_worker.py`), with at most 768 MiB of
memory and 30 s a file: 2.4 KB of PDF can ask PDFium for gigabytes. A PDF
page holds at most 30,000 characters (one with more is unread) and a request
150,000 (#760). A photographed page costs about 5 s of one
desktop core with the `tessdata_best` models (the default since
2026-12-16), and a dense page up to 19 s (#571, "Which models";
`tessdata_fast` took about 3 s and 8 s). Reading spends no bucket; Keton's is spent only by a
Keton inference, as for a paste. The route never writes `stored_menus`.
Pages are dropped: nothing stores them, and the one log line,
`scan pages=<n> read=<n> needsOcr=<n> unreadable=<n> skipped=<n> timedOut=<n>
dishes=<n> outcome=<...>`, carries counts only, never a word read from a page.

The answer may also carry `tooSmallPages` (#565: pages whose photograph was
too small to read well; the app asks for them again) and `unreadPages` (pages
nothing was read from), each only when not empty, and, with Surya on,
`improvement` (below).

### Surya reads the photographs again, in the background (#561, off by default)

`architecture.md` D36. With `SCAN_PHOTO_READER=tesseract` (the default)
nothing below exists: no Surya object is built and a scan answers as above.
With `SCAN_PHOTO_READER=surya` and `SURYA_SERVER_URL` naming a llama-server
that serves Surya 2.5 (the backend never starts it; see "Re-running the photo
bake-off" for how one was run), a scan with at least one photographed page
the readability gate calls `readable` also answers
`improvement: {id, state: "queued"}`, and a worker thread
(`app/services/surya_improver.py`) then:

1. sends each readable photograph to Surya, scaled up, one page at a time
   (`app/reading/surya.py`; `SURYA_PAGE_TIMEOUT_SECONDS` a page, a rejected
   request retried once, then Tesseract in Surya's place), loop-guarded
   (`app/reading/loop_guard.py`). A page the gate called too small or
   textless is never sent; neither is a scanned PDF page;
2. fixes misread Hebrew food words in Surya's lines when `SCAN_WORD_FIX` is
   on (#570);
3. turns Surya's blocks into dishes by their position on the page
   (`app/reading/surya_structure.py`, #569), and keeps the first reading's
   dishes for every page that was not improved (text-layer pages, refused
   pages, pages Surya could not read), in page order;
4. classifies that menu as this route does (the analysis cache, Keton, the
   rule engine), on the event loop, with no install id: it spends no bucket
   and takes a Keton slot only when one is free and no request waits for one,
   so a live `/v1/scan` or `/v1/classify` is never queued behind it.

`GET /v1/scan/improvements/{id}` (install id required, its own
`SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE` bucket) answers
`{state, pagesDone, pagesTotal}`, `state` one of `queued`, `running`, `done`
or `failed`; a `done` job adds `keptFirst`, and when that is false `result`,
`{menu, analysis}` in this route's shape. The improved reading replaces the
first only when it has at least as many dishes with a description or a price.
An unknown or expired id (`SCAN_IMPROVE_RESULT_TTL_SECONDS` after the job
ended) or one lost to a restart is 404 `notFound`. Jobs live in this
process's memory; a job holds its pages only while it is queued or running,
and never an install id. The id is the only key to a result, so the request
log and uvicorn's access log write `/v1/scan/improvements/{id}` in its place.
`/v1/admin/metrics` counts the jobs under `scan_improvements` and the reader
under `photo_reader` (pages by outcome, requests, retries, loop-guard lines,
pages the gate skipped).

**What has been checked.** The tests run the whole path against a fake Surya
server and a fake Keton runtime (`tests/test_scan_photo_pipeline.py`). One
real run on a desktop GPU (2026-12-08; Keton 0.4, `tessdata_fast`, a local
llama-server): two public #505 photo units answered first in 6.0 s and 4.3 s
and improved in 19.8 s and 13.4 s (Surya 12.3 s and 6.3 s a page); on both
the first reading had more described dishes and was kept. Not checked: any
hosted Surya and any free host's speed (#562, the gate for turning this on;
`docs/SURYA_HOSTING.md` has desktop stand-in timings and finds no free place
that meets 10 minutes a page). The owner accepted Surya's licence on
2026-12-08 (`docs/SURYA_LICENCE.md`, #563).

### Installing Tesseract (#506)

Tesseract is a system program, not a Python package, and it is optional:
with none, `/v1/scan` still reads PDFs that carry text, and answers 503 to
photographs. It reads with the `tessdata_best` models for `heb` and `eng`
(below), which are fetched separately.

- **Windows:** install Tesseract 5 (the UB Mannheim installer), then in
  `.env`:
  ```
  TESSERACT_CMD=C:\Program Files\Tesseract-OCR\tesseract.exe
  ```
- **Debian or Ubuntu:**
  ```bash
  apt install tesseract-ocr
  ```
  then `TESSERACT_CMD=tesseract`.
- **macOS:** `brew install tesseract`, then `TESSERACT_CMD=tesseract`.

Then fetch the models, once:

```bash
cd backend
uv run python tools/fetch_tessdata.py
```

It downloads `heb.traineddata` and `eng.traineddata` (18 MiB) from a pinned
commit of github.com/tesseract-ocr/tessdata_best (Apache-2.0), checks each
against its sha256 in `app/reading/tessdata.py`, writes only what matches,
and keeps what is already in place. They land in `backend/tessdata_best/`
(git-ignored), the folder the server reads when `TESSDATA_DIR` is empty, so
`.env` needs nothing more. `--dest <folder>` puts them elsewhere; then set
`TESSDATA_DIR` to that folder. The container image holds them already
("The container image").

If `TESSDATA_DIR` is empty and `backend/tessdata_best/` lacks either file,
the server logs `tesseract models=installed` once at startup and reads with
the models Tesseract was installed with (`tessdata_fast` on Debian), so a
setup from before #571 keeps reading photographs until the models are
fetched.

#### Which models: `tessdata_best` (#571, the owner's decision of 2026-12-16)

Photographs are read with Tesseract's `tessdata_best` models for `heb` and
`eng`, and with no others: "the photo reader is Tesseract best only"
(`docs/SURYA_HOSTING.md`, `architecture.md` D36). The pins:

| File | Bytes | sha256 |
|---|---|---|
| `heb.traineddata` | 3,704,077 | `dbaa827aea6bc21215638447f17783a1004987c2d0bf5573d111fee397abdae5` |
| `eng.traineddata` | 15,400,601 | `8280aed0782fe27257a68ea10fe7ef324ca0f8d85bd2fd145d1c2b560bcb66ba` |

both at commit `e2aad9b983032bb1beff9133104a67cdbb87ca4d` (tagged 4.1.0;
neither file has changed since 2017), the same bytes #571 measured.
`tessdata_fast` (5 MB, what Debian's `tesseract-ocr-heb` installs) was the
default until then.

**What was measured.** Inside this reader, on 2026-12-07 and 2026-12-08,
Keton agreed with the clean transcription on 43.5% of the dishes of the
owner's 23 photos with `tessdata_best` against 41.3% with `tessdata_fast`
(+2.2 points), and on 71.1% against 70.2% of #505's 14 units (+0.9). The
table is in `docs/OCR_RESEARCH.md`, "`tessdata_best` inside the served
reader".

**What it costs, and what is not established.** #571's own rule ("at least
2 points better on the photos and not worse on #505") was met by one dish
on the photos as given and not met at 1280 px (+1.5 points); the gain is
within the noise of 23 photos (between -2.1 and +6.7 points when they are
resampled), and `tessdata_best` shows about a tenth more lines that are not
dishes (289 against 261). It keeps more green dishes green (14 lost against
22). It takes 1.8 to 2 times as long: about 5.3 s a photographed page
against 2.9 s on one desktop core.

**The page timeout.** `OCR_PAGE_TIMEOUT_SECONDS` (30) holds on a quiet
desktop core: the slowest page measured took 19 s (7 s with
`tessdata_fast`). On the same machine under heavy load, 7 of 232 page reads
passed 30 s (1 with `tessdata_fast`), and a page past the timeout adds
nothing to the scan. On a host whose cores are slower than a desktop's or
shared (a free tier), set `OCR_PAGE_TIMEOUT_SECONDS=60`. The app waits
120 s for a whole scan of up to six pages.

The server logs `tesseract not found` once at startup when `TESSERACT_CMD`
names nothing runnable, and reads as if it were empty. Check a setup with
the optional test: `TESSERACT_CMD=<path> uv run pytest
tests/test_reading_tesseract.py` (it is skipped when the variable is unset).
To measure the reader on #505's pages (kept out of git, in `ml/eval_505/`):

```bash
uv run python tools/ocr_eval.py --served --units ../ml/eval_505/units.json \
  --truth ../ml/eval_505/truth --bundle <keton bundle> \
  --tesseract <tesseract> [--tessdata <models>] [--long-edge 1280]
```

## `POST /v1/website-menu` (#334)

`{url, options}`. The server does what the app's `WebsiteMenuAdapter` does:
it fetches the pasted URL through the `/v1/website/fetch` rules (public hosts
only, checked by the connection too, robots.txt and the AI opt-outs, size and
decompression caps, the fetch deadline, the per-install and per-site budgets,
now in `app/services/website_fetch.py` and shared by both routes),
reads the page with the ported locator (JSON-LD, or the page's own priced
text), follows **one** menu link, and reads a PDF with the scan reader. A text or
JSON-LD menu is analysed like any text menu (Keton for a listed `website`
source, else the rules stamped with their reason; an empty Keton bucket keeps
the menu and stamps `rateLimited`); a menu with no dish answers
`analysis: null`.
The menu is `website/<normalised url>`, priced in ILS, with no venue name.
The reading runs in a worker thread within `WEBSITE_PARSE_BUDGET_SECONDS`, or
504 `timeout`.

Errors are every `/v1/website/fetch` reason at its status, plus 404
`menuNotFound` and, for a menu only a PDF holds, the scan reader's
answer: the PDF read like a scan (`architecture.md` D33), stamped
`website/<normalised url>` with its pages kept and analysed under source
`website`. Any PDF the fetch downloaded, up to `WEBSITE_MAX_PDF_BYTES`
(32 MiB), is read here within the reader's page caps (D35); one that
cannot be read is 502 with the reader's reason (`notConfigured` for a
scanned PDF on a server with no Tesseract), except that a PDF with no dish
is 422 `noDishesFound`. A page with priced text of its own beside the PDF
link falls back to that text. A returned analysis is also upserted into `stored_menus`
(without `options`) when the store is enabled; a store failure is logged and
never fails the read. The URL travels in the body and no log line carries it.

## Street search (#449)

`POST /v1/places/search` turns a typed street into coordinates for
Discovery's custom location. The geocoder is [Photon](https://photon.komoot.io)
(OpenStreetMap data, no key), called by this server so the provider sees the
backend rather than the user's device. The query travels in the body, so no
access-log line carries it.

- Body: `{"query": "<text>", "language": "he" | "en"}`. `query` is trimmed and
  must be 2 to 120 characters; `language` is optional (default `he`). Anything
  else is FastAPI's ordinary 422, before any upstream call.
- Upstream: `GET {GEOCODER_BASE_URL}/api/?q=&limit=15&lang=&bbox=34.2,29.4,35.9,33.4&layer=house&layer=street`,
  `lang=en` for `en` and `lang=default` (local, mostly Hebrew, names) for
  `he`, since Photon refuses `lang=he`. Only `Accept` and
  `GEOCODER_USER_AGENT` are sent; nothing of the inbound request is forwarded.
  10 s timeout.
- 200: `{"places": [{"label", "city", "latitude", "longitude"}]}`, at most 6,
  in Photon's order; an empty list means no match. A feature is kept only
  when its `countrycode` is `IL`, its `type` is `house` or `street` and its
  coordinates are two finite numbers. The street is `street` for a house
  (`name` for a street), the city `city` else `district` else null, and the
  label `"<street> <housenumber>, <city>"` without the parts that are
  missing. Walking Photon's order, a place is skipped when one already kept
  has the same label, or the same street and house number (each trimmed and
  lowercased; a missing number matches only a missing number) within 0.003°
  in both latitude and longitude: OSM often holds one address under several
  spellings of its city (`תל אביב`, `תל אביב-יפו`, `תל אביב–יפו`). The Flutter
  app's direct fallback applies the same rules.
- Errors: 429 `rateLimited` (`PLACE_SEARCH_RATE_LIMIT_PER_MINUTE` per install
  id, default 20, no daily cap); 502 `offline` (Photon unreachable); 502
  `providerChanged` (a non-2xx status or a body that is not GeoJSON with a
  `features` list); 504 `timeout`; 400 `badResponse` for a missing or
  malformed install id or any `Authorization` header.
- Stored: nothing. No table, no cache, so every search is one upstream
  request. The install id keys the in-memory limiter only.
- Logged: one `places outcome=... features=N places=M` line and the usual
  request line (path and status). The query, the labels and the coordinates
  never reach a log record; httpx's own request line for the geocoder host has
  its query string removed.
- `PLACE_SEARCH_ENABLED=false` unmounts the route (404). Photon's public
  instance asks callers to keep request volumes reasonable and may throttle
  or ban heavy users, with no availability guarantee; a public KetoClub host
  (#109) should revisit the provider or run its own Photon.

```bash
curl -sS localhost:8000/v1/places/search   -H 'Content-Type: application/json'   -H 'X-KetoClub-Install-Id: 0123456789abcdef0123456789abcdef'   -d '{"query": "Dizengoff 50 Tel Aviv", "language": "en"}'
```

## Re-running the photo bake-off (#572)

`docs/OCR_PHOTO_BAKEOFF.md` records how free readers were compared on menu
photographs and why Surya was chosen (`architecture.md` D36). The photos, the
hand transcriptions, every reader's output and the weights stay on the
owner's machine under `ml/eval_photos/` (untracked, as is everything under
`ml/` that `.gitignore` does not re-include): **no photo, transcription or
reader output is in git, and none may be added.** To re-run it you need your
own photos, hand-transcribed truth files in #505's format and a Keton bundle.

What is in git, and what is not:

- **In git, and used as they are:** `tools/ocr_read.py` reads units with
  Tesseract and with Surya (readers `surya` and `surya-up`; its docstring has
  the Windows note for starting `llama-server` by hand), `tools/ocr_eval.py`
  scores text against a truth folder and a Keton bundle, and
  `tools/photo_bakeoff_tables.py` builds the result tables.
- **Not in git:** the model runner for the vision-language models
  (`ml/eval_photos/harness/run_vlm.py`, which needs Pillow and the harness's
  own page helper, its model list and its prompt) and the script that wrote
  the score reports from every reader's output (`harness/score.py`). They were
  not moved because they run only beside the photos and the harness.

```bash
# 1. Read the units with each reader (a scratch venv with pypdf, pdfplumber,
#    pypdfium2 and Pillow, and a surya-ocr venv for the Surya readers)
python backend/tools/ocr_read.py --units <units.json> --out <out>/photos     --tesseract <tesseract> --tessdata fast=<tessdata_fast>     --tessdata best=<tessdata_best> --readers tess-best,surya,surya-up

# 2. Score each reader against the truth (the backend's venv, a Keton bundle)
cd backend
uv run python tools/ocr_eval.py --truth <truth dir> --texts <out>/photos     --bundle bundle/keton-0.4 --out <scores.json>

# 3. Tables from the two score reports (<root>/out/scores_photos.json and
#    <root>/out/scores_505.json, in the layout the tool's docstring gives)
uv run python tools/photo_bakeoff_tables.py --root <root> > tables.md
```

`ocr_eval.py` writes its own report format; the tables tool reads the report
the bake-off's `score.py` wrote (groups of menus by kind, and the
`keton_same`, `recovered` and `junk_shown` counts), so step 3 needs reports in
that shape. The tools make no network call and read no key. CI runs none of
them on a real photo.

## Keeping the port honest (D25)

`app/keto`, `app/platforms` and `app/website` are Python ports of Dart code;
**Dart is the source of truth**. `tool/golden` (in the repository root) runs
the real Dart code over a fixed corpus and writes 12 JSON documents to
`tests/fixtures/golden/`; `test_golden_*.py` replay every entry and must match
it exactly, with no skips. After any change to the Dart vocabulary
(`lib/utils/constants.dart`), normaliser, rules, text menu, website locator
or platform mappers:

```bash
flutter test --dart-define=UPDATE_GOLDEN=true test/golden      # regenerate
cp backend/tests/fixtures/golden/vocabulary.json backend/app/keto/vocabulary.json
cd backend && ./check.sh                                       # the Python replay
```

The analysis's `schemaVersion` is `ANALYSIS_SCHEMA_VERSION` in
`app/keto/models.py`, pinned to the Dart `MenuAnalysed.currentSchemaVersion`
through the golden vocabulary (`caps.analysisSchemaVersion`). A change to the
rule vocabulary does not retire stored Keton analyses by itself; Keton's
cache key carries the copy fingerprint (#551), and a change that should
retire every stored analysis needs a `schemaVersion` bump (see
`architecture.md` D25), or the old ones live out
`ANALYSIS_CACHE_TTL_SECONDS`.

## Dish facts: `POST /v1/facts` (D64)

A menu's dishes read into diet-neutral facts (`app/facts/dish_facts.schema.json`:
which food groups are in a dish, whether each can be left out, its carb
facts) by a paid model, for the app to turn into verdicts for the
preferences a person chose. `docs/DIET_APP_PLAN.md` holds the contract. It
is **off by default**, and no real provider has been asked yet: everything
below is tested against mocked HTTP.

```
POST /v1/facts   {"menu": {…the Dart Menu JSON…}}   X-KetoClub-Install-Id: <32 hex>
200  {"facts": {"schemaVersion": 3, "model": "<FACTS_MODEL>",
                "dishes": {"<dish id>": {…a valid record…}},
                "unread": ["<dish id>", …]}}
     X-KetoClub-Cache: hit | miss
```

`dishes` and `unread` together are exactly the menu's dishes. `hit` means the
cache alone answered; `miss`, that the model read something of it just now.

| Answer | When |
|---|---|
| 503 `notConfigured` | `FACTS_ENGINE=off` (answered before the body is read), or the model's key is not set and the menu is not cached, or the body's `provider` is not the `company` of `FACTS_MODEL` in `prices.json` (#812: the app has not told its user who reads the dishes) |
| 503 `budgetSpent` | The month's money is used up and nothing could be read |
| 429 `rateLimited` | The install's `FACTS_RATE_LIMIT_*` bucket is empty |
| 502 `badResponse` | The model answered nothing usable |
| 504 `timeout` | It did not answer within `FACTS_DEADLINE_SECONDS` |
| 500 `internalError` | The month's spend could not be written, so nothing was sent |
| 422, 413 | `noDishesFound`, `unsupportedLanguage`, `otherLanguage`, `payloadTooLarge`: as `/v1/classify` |

**Turning it on.** Choose the model with the bake-off
(`docs/FACT_BAKEOFF.md`), then:

```bash
export <the variable its key_env names>=…   # in the shell, not in .env
FACTS_ENGINE=model FACTS_MODEL=<its name in app/facts_model/prices.json> \
  uv run uvicorn app.main:app --port 8000
```

The key is read from the process's environment when a request is sent, goes
into one request header, and is in no log line, error, address or stored
row. On Cloud Run `deploy_service.sh` passes the engine, the model and the
month's cap, off by default, and mounts the key from Secret Manager
(`docs/DEPLOY_CLOUD_RUN.md`, section 18).

**How a menu is read** (`app/services/facts_extract.py`). Batches of
`FACTS_BATCH_DISHES`, at most `FACTS_MAX_CONCURRENT_REQUESTS` at once, over
the package the bake-off uses (`app/facts_model/`: instructions, request
shapes, reply reading, prices). A dish goes out as its heading, name,
description and options under an id made up for the request (`d1`…); an
answer for any other id is dropped. Every record must pass
`app.facts.record.validate`. Bad, missing and lost answers are asked for in
one more request, at most one batch; what is still missing is `unread`, and
so is a dish past `FACTS_MAX_DISHES` or longer than 8,000 characters, which
is never sent.

**The money cap** (`app/services/facts_budget.py`). `FACTS_MONTHLY_BUDGET_USD`
in a UTC calendar month, for everyone together. Before a request, the most
it can cost (one token per UTF-8 byte sent, and the whole output cap) is held
in one store transaction, or refused; after it, the hold becomes the bill by
the price table. A request that may have been billed and does not say so (a
timeout, a lost connection, a 500) keeps its hold all month. The total is in
the store (`model_spend`), so neither a restart nor a second instance starts
the money again, and concurrent requests cannot pass the cap together. The
first time a month reaches 80%, one line is logged: `facts spend near cap
month=2026-12 used_usd=8.01 cap_usd=10.00`. Two things it is not:

- **Not the bill.** It is counted at the table's prices, so a price that
  changed is counted wrong until the table is edited. Set a spending limit in
  the provider's console too: the Google Cloud budget and its kill switch
  (D60) do not see another provider's bill.
- **Not a fair share.** An install id is whatever the caller says, so someone
  determined can use up a month's money (never more). Cached menus keep
  answering, and everyone else gets `budgetSpent` until the month ends.

**The cache** (`facts_cache`). Keyed by the dishes' ids and text, the record's
schema version, the model and a fingerprint of its instructions, schema and
settings; so a changed dish, prompt or model is read again and nothing else
is. It is read before the key, the bucket and the budget, so a menu read once
costs nothing for anyone, even in a month whose money is gone. Kept **90
days**: facts about a dish's text do not go stale, so the time only decides
how soon a menu nobody opens leaves, and a shorter one would pay again for
the same words. A menu read in part is kept in part, and only the dishes that
are worth another try are asked for when it is next opened; a dish the model
answered badly twice in one opening stays unread until its entry expires. A
menu of which nothing at all could be read is remembered for **a day**
(#765): it answers 502 `badResponse` and is not paid for again until then.

**What is kept and logged.** The provider gets dish text, headings and
options: no install id, address, venue name or place. The cache row holds a
digest, dish ids and records (whose `evidence` quotes a few of the menu's
words). Log lines hold counts, HTTP statuses and error type names, never a
dish word or the provider's own error text.

## The Keton dish input (#544)

Keton, the trained dish classifier (#511), reads every dish in one standard
JSON shape, whatever menu source it came from. `app/services/keton_classify.py`
(#527) builds it for every dish of a text menu before Keton runs.

```json
{
  "category": "סלטים",
  "name": "סלט קיסר",
  "description": "חסה, פרמזן, קרוטונים",
  "options": [
    {
      "label": "תוספות",
      "required": false,
      "values": [{"name": "חזה עוף", "paid": true}]
    }
  ]
}
```

Every key is required and no other key is allowed. `category` and `name` must
hold a non-whitespace character; `description`, a group's `label` and a
value's `name` may be blank, and `options` and `values` may be empty. `null`
in `required` or `paid` means "the source does not know", never a guess. No
string may hold a lone surrogate.

- `app/model/dish_input.py`: the pydantic models and `validate(raw)`, which
  never raises and returns either a `KetonDishInput` or an
  `InvalidDishInput` whose errors name the field path and the rule, never
  the dish's text. A dish that does not validate is answered by the rule
  engine.
- `app/model/keton_dish_input.schema.json`: the JSON Schema, generated from
  the model (the command is in the module docstring) and pinned by
  `tests/test_dish_input.py`. The Python validator is the authority; the
  schema cannot express the surrogate rule.
- `tests/fixtures/model/dish_input/valid.json` and `invalid.json`: the
  hand-written cases.

A new source adds a converter from `Menu` to dish inputs under
`app/model/sources/`, registers it in `CONVERTERS` under its source name, and
adds a fixture test. A source with no converter gets the rule engine.

- Wolt (`app/model/sources/wolt.py`, #516) is the one source that knows both
  facts: `required` is the mapper's `DishOption.required` (null when the
  dish's `multi_choice_config` gives no numeric `min`, kept as null; the text
  builder writes a null group unmarked, as training read a missing `min` as
  0) and each value's `paid` is `DishOption.paid[i]` (null per value for a
  menu cached before #516).
- 10bis (`app/model/sources/tenbis.py`, #545) sends every `required` and
  `paid` as `null`: its mapper reads neither whether a group must be chosen
  nor whether a value costs money, so the source does not know.
- `scan` (pasted text, `app/model/sources/text.py`, #546): pasted text has
  no option groups, so `options` is empty, and a dish above the first heading
  is sent under the placeholder category the caller named ("Pasted menu" or
  its translation).
- `website` (`app/model/sources/website.py`, #547): website menus have no
  option groups. A PDF menu a website links to is read by the scan reader
  (#506) and converted here too.
- A menu `/v1/scan` reads from photographs or a PDF (#507) is source `scan`
  and goes through the pasted-text converter: no options, dishes above the
  first heading under the vocabulary's scanned placeholder name.

`app/model/dish_text.py` (#521) turns one dish input into the four-line text
Keton reads (`dish_text`), byte for byte as the training code built it, and
names that format `TEXT_FORMAT_VERSION`. `tests/test_model_dish_text.py`
replays `tests/fixtures/model/dish_text_rows.json`, whose expected texts are
the output of the training functions in `ml/tags/` over the golden Wolt
payloads and a few invented dishes; rebuild it with
`uv run python tools/build_dish_text_fixture.py`, never by hand.

## The Keton runtime (#522)

`app/model/runtime.py` runs Keton on the server's CPU. It analyses menus
only when `CLASSIFIER_ENGINE` is `keton` (#527; the **Keton** entry of the
analysis routes' notes above says how). `MODEL_BUNDLE_PATH` names a local folder holding the bundle of
#515: exactly `model.onnx` (the fp32 graph; there is no other variant and no
setting to pick one), `tokenizer.json` and `model_card.json`. In the
lifespan, `open_bundle` loads it once and puts the result on
`app.state.keton`: `ModelReady(runtime)`, or `ModelNotConfigured(reason)`,
whose `status` is `notConfigured`. A missing folder or member, an unreadable
graph, tokenizer or card, a card with a missing or unservable key (a
`text_format_version` other than the server's included, below), or a head
whose graph width differs from its label list in the card all leave the app
running with one `ketoclub.model` warning line. With the setting unset the
runtime module is never imported, nor are numpy, `onnxruntime` or
`tokenizers`. With `CLASSIFIER_ENGINE=off` (the kill switch, #536) the
bundle is not loaded either, even with the path set: `app.state.keton` is
`ModelNotConfigured("CLASSIFIER_ENGINE is off")` and nothing heavy is
imported.

The card is read by two checkers: `decision.read_card` (#517) checks the
heads, their order, activations, label lists and the decision's numbers and
returns the `CardSettings` that `decide` takes; the runtime checks only what
it needs on top (`inputs`, `max_length`, `precision`, `text_format_version`,
the tokenizer's file, `pad_token_id` and sides, `onnx.file`). Each head's
width is taken from `CardSettings.head_labels`, checked against the graph's
declared output shape, and again on a one-text probe run at load.

**The text format (#551).** The card's `text_format_version` names the dish
text the model was trained on; `TEXT_FORMAT_VERSION` in
`app/model/dish_text.py` names the text the server builds (`"1"`). The
runtime refuses a card whose field is missing, not a string, or different,
so a bundle trained on another text never serves: it would otherwise load,
pass the pin and read every dish wrongly. The refusal is an ordinary load
failure: `/v1/health` reports `model_configured: false`, the warning names
both values (`keton bundle not loaded: card text_format_version is '2', but
the server builds dish text in format '1'`), and with `CLASSIFIER_ENGINE=keton`
every text menu is the rule engine stamped `notConfigured`.
Gate row 6 of `docs/MODEL_RELEASE.md` still checks it by hand, before
release.

**The copy fingerprint (#551).** Keton writes no text: a Keton analysis's
reasons, waiter lines, kitchen questions, named keto option and named word
come from `app/keto/vocabulary.json` (its `keton` section, and the rule
vocabulary for each dish whose input did not validate) and
`app/model/word_bank.json`. `app/model/copy_fingerprint.py` hashes the two
files' bytes once, at import (the first 12 hex characters of a sha256 over
the vocabulary followed by the bank), and `cache_model` puts the result in
the analysis cache key, `keton-<version>+<fingerprint>`. A wording change or
a bigger word bank therefore misses every cached Keton analysis after the
next restart, instead of serving the old text for up to 7 days. The engine
stamp, `schemaVersion` and every wire field are unchanged, and
`stored_menus` rows keep their text until a new analysis replaces them
(`docs/MODEL_RELEASE.md` §5).

`runtime.infer(texts)` takes dish texts (from `dish_text`, #521) and returns
`{head: (n, width) float32 array}` in input order, the mapping
`decide(logits, runtime.card_settings)` takes. Texts are tokenised with
`tokenizers.Tokenizer.from_file`, truncated at the card's `max_length`
(special tokens included, on the card's side), sorted by token count, cut
into batches of `MODEL_BATCH_SIZE`, each padded on the right to its own
longest row with `pad_token_id` under mask 0, run, and put back in order. An
empty list returns five empty arrays without touching the session.
`await runtime.infer_async(texts)` runs the same call through
`asyncio.to_thread`, off the event loop. At most
`MODEL_MAX_CONCURRENT_INFERENCES` inferences run at once across the server
(#527; an `asyncio.Semaphore` built in the lifespan), and a request waits
for one no longer than `KETON_DEADLINE_SECONDS` (#552).

The bundle is published to a private Hugging Face repository (see
"Publishing a bundle" below) and fetched into a local folder outside git
(`backend/bundle/` is ignored): never commit it. The tests never
load a real bundle: they build a stand-in of a few kilobytes
(`tests/keton_bundle.py`: an embedding, masked mean pooling and one linear
layer per head, a word-level tokenizer and the example card of
`ml/tags/fixtures/`). The real Keton 0.4 bundle (`model.onnx` 563,156,934
bytes, fp32) has been loaded only on one laptop, by `tools/model_eval.py`
(#533, below) and by the pin check of #520; no hosted server has loaded it,
and latency and memory are unmeasured (#532).

### Pinning and fetching the bundle (#520)

A bundle is pinned by `MODEL_BUNDLE_VERSION` (the card's `version`; the
bundle is named `keton-<version>`, the first one `keton-0.4`) and
`MODEL_BUNDLE_SHA256`, **the sha256 of the bundle's `model_card.json`**. The
card already records the sha256 of the other two members (`onnx.sha256`,
`tokenizer.sha256`, written by #515's export), so one pinned digest covers
all three files as a chain, checked by `app/model/bundle_pin.py`:

1. the folder holds exactly `model.onnx`, `tokenizer.json` and
   `model_card.json`, as plain files: nothing extra, no folder, no link;
2. the card's bytes hash to `MODEL_BUNDLE_SHA256`, so an edited card,
   even one rewritten to record the digest of another graph, is refused
   before it is read;
3. the card is `name` `keton`, `version` as pinned, `precision` `fp32`, and
   names its members `model.onnx` and `tokenizer.json`;
4. `model.onnx` has the size the card's `onnx.bytes` records (when it has
   one; a wrong size is refused without hashing), then `tokenizer.json` and
   `model.onnx` hash to the digests in the card.

A tampered graph therefore needs a tampered card to vouch for it, and a
tampered card no longer matches the pin. Pinning the card rather than each
file keeps one setting, and the card cannot drift from the files it
describes.

At startup, with `CLASSIFIER_ENGINE=keton`, a path and a pin, the lifespan
verifies the bundle before `open_bundle` opens anything; the whole of
`_load_keton` (verification and load) runs in a worker thread, off the event
loop. Hashing the real 563 MB graph took 1.1-1.2 s on a development laptop
(Windows, a warm file cache). A bundle that fails is soft, like every other
load failure: the server starts, `/v1/health` reports
`model_configured: false`, one `ketoclub.model` warning names the reason and
never a path (`keton bundle not loaded: the bundle does not match its pin:
model.onnx does not match the checksum in its card`), and a server set to
`keton` answers with the rule engine. Only one of the two pin
settings set is refused the same way. With neither set nothing is hashed and
the loader behaves as before #520 (it checks only that the members are
there); with `CLASSIFIER_ENGINE=off` nothing is hashed or loaded.

`tools/fetch_model_bundle.py` puts the pinned bundle at `MODEL_BUNDLE_PATH`
(`app/services/model_bundle.py`, `ensure_bundle`; the server never calls
it). It prints one line and exits 0 only when the bundle is in place:

```bash
cd backend
uv run python tools/fetch_model_bundle.py
```

It returns one of five results and never raises: `ready` (already in place,
then no request is sent, or downloaded and verified), `notConfigured` (no
setting at all, no pin or half a pin, no path, a `MODEL_BUNDLE_URL` that is
not `https`, a `MODEL_BUNDLE_TOKEN` with a space or a character a header
cannot carry, or no bundle and no URL; refused before any request),
`downloadFailed` (no answer, a timeout, a non-2xx reply, a redirect away
from https, more than 10 redirects), `checksumMismatch` and
`malformedBundle`. The three files are fetched one by one as
`<MODEL_BUNDLE_URL>/<file>`, the card first: it must match the pin before
anything else is requested, and each other file is hashed while it streams
into a temporary folder beside the target and compared with the card's
digest (a graph that outgrows the card's `onnx.bytes` is cut short). Only
when all three match does the folder move into place; anything else deletes
the download and leaves the target as it was. A target that holds files
other than bundle members is never replaced.

The line starts with a label and each label has its own exit status, so a
script can tell them apart:

| Exit | Label | Meaning |
|---|---|---|
| 0 | `ready` | The pinned bundle is in place |
| 1 | `notConfigured` | A setting is missing or refused; nothing was sent |
| 2 | `downloadFailed` | No answer, a timeout, another status, a bad redirect, or any refusal from the storage host a file was redirected to |
| 3 | `accessDenied` | The repository's host answered 401 or 403: `MODEL_BUNDLE_TOKEN` is not set, or it is wrong, expired or has no read access |
| 4 | `notFound` | The repository's host answered 404: a wrong account, repository, tag or file. A private repository answers 404 to a caller with no token, so the line says the token may be missing when none is set |
| 5 | `checksumMismatch` | A file, or the card's name, version or precision, is not as pinned |
| 6 | `malformedBundle` | Not a bundle |

`accessDenied` and `notFound` are `downloadFailed` results with a `cause`;
only a reply from the origin of `MODEL_BUNDLE_URL` is read as a word about
the token, never one from a storage host.

**The token.** `MODEL_BUNDLE_TOKEN` is a Hugging Face access token with read
access to the repository. Only the fetch tool reads it; the server never
does. It is a `SecretStr`, so a repr of the settings shows `**********`, and
no reason, printed line or log record carries it (pinned by
`tests/test_model_bundle.py`). It goes out as `Authorization: Bearer
<token>`, and only to the origin (scheme, host and port) of
`MODEL_BUNDLE_URL`. Hugging Face answers `/resolve/` for a large file with a
redirect to a storage host, at a signed address of its own. httpx 0.28
would itself drop `Authorization` on a redirect to another origin
(`_redirect_headers`), but the helper does not rely on it: it asks httpx to
follow no redirect (`follow_redirects=False`, `auth=None`) and follows each
hop itself, building that hop's headers for that hop's URL, so the token
reaches only the home origin even through a client that carries default
headers of its own. A hop that is not https is refused before it is
requested.

### Publishing a bundle (#520)

**Decided (the owner, 2026-12-02):**

| | |
|---|---|
| Host | A **private** Hugging Face model repository named `keton` under the owner's account. Not public, not a GitHub release |
| Licence | None chosen. It matters only if the repository is made public later, and must be decided before that |
| Layout | The three files `model.onnx`, `tokenizer.json`, `model_card.json` at the repository root, as three files, not an archive |
| Versions | One git tag per version, named `keton-<version>` after the card (the first `keton-0.4`; `keton-0.5.1` serves since 2026-12-10, D43, and 0.4 is its rollback; checksums in `docs/MODEL_RELEASE.md` section 7). A tag is never moved or reused |
| Checksum | `MODEL_BUNDLE_SHA256` is the sha256 of `model_card.json`, which records the digests of the other two, so it covers all three files |
| Address | `MODEL_BUNDLE_URL=https://huggingface.co/<account>/keton/resolve/keton-<version>`; the helper fetches `<url>/<file>` |
| Access | `MODEL_BUNDLE_TOKEN`, a read token for the repository |

**Rollback:** point `MODEL_BUNDLE_URL` at the previous tag, set
`MODEL_BUNDLE_VERSION` and `MODEL_BUNDLE_SHA256` to the previous card's
version and checksum, run the fetch tool and restart the server. An old tag
keeps serving its files after a newer version is uploaded, so nothing is
deleted to roll back.

The upload is done once per version by a person holding a token with write
access to the repository, with the `huggingface-cli` of `huggingface_hub`
(the commands and flags below are those of its `--help` in version 0.36.2,
the one in `ml/.venv`). From the folder holding the bundle, with
`<account>` the owner's account:

```bash
huggingface-cli login                                   # asks for the write token
huggingface-cli repo create <account>/keton --private   # once, for the first version
huggingface-cli upload <account>/keton . . \
    --include model.onnx tokenizer.json model_card.json \
    --commit-message "keton-0.4"
huggingface-cli tag <account>/keton keton-0.4 -m "Keton 0.4"
```

`repo create` makes a model repository (the default type); without
`--private` it would be public. `upload <repo> . .` sends the folder's three
files to the repository root on `main`. `tag` with no `--revision` tags the
head of `main`, so run it straight after the upload, before anything else
is pushed; `huggingface-cli tag <account>/keton --list` shows the tags. Then
record the URL, the card's sha256 (`sha256sum model_card.json`) and the
size on #520, and run the fetch tool against the published bundle once. The
local bundle folder, `backend/bundle/`, is in `.gitignore`. No address,
account or token is written in the code, the settings or the tests (the
tests use `example.invalid` and a made-up token).

Dependencies (decided in #522):

| Package | Version | Group | Licence | Why |
|---|---|---|---|---|
| `onnxruntime` | 1.32.0 | main | MIT | Runs the graph. About 50 MB installed. cp312 wheels for Linux x86-64 and aarch64 (manylinux_2_28), Windows x64 and arm64, and macOS arm64; none for macOS x86-64 |
| `tokenizers` | 0.23.3 | main | Apache-2.0 | Reads `tokenizer.json` as training did. About 8 MB, abi3 wheels for every platform above; pulls in `huggingface-hub` |
| `numpy` | already a dependency | main | BSD-3-Clause | The logits |
| `onnx` | 1.23.2 | dev | Apache-2.0 | Builds the stand-in graph in tests only; no graph is committed |
| `psutil` | 7.2.2 | dev | BSD-3-Clause | Reads peak memory in `tools/model_bench.py` only (#532); untyped, so strict mypy ignores its imports |

They are main dependencies, not an optional group: the server is one image,
and the import cost is paid only when `MODEL_BUNDLE_PATH` is set.
`onnxruntime` ships no type information, so strict mypy ignores its missing
imports (`pyproject.toml`) and the runtime types the calls it makes with
Protocols; `tokenizers` ships its own stubs. That `Tokenizer.from_file` gives
the ids the training tokenizer gave is checked by #515's export
(`parity.tokenizer` in the card), not here.

## Keton's latency and memory budget (#532)

Measured on 2026-12-02 on one machine: **Intel Core i7-10700 @ 2.90 GHz
(8 cores, 16 logical), 64 GB RAM, Windows 11**, CPU only, the fp32 graph of
Keton 0.4 (the only one), `max_length` 1024. These numbers describe that
desktop, not a cloud host; nothing was measured on one. The full results,
the load on the shared machine during each series, the menus' token lengths
and the event-loop check are in `docs/KETON_BUDGET.md`.

What a run times is Keton's whole CPU path for one menu (Wolt converter,
`dish_text`, tokenising, the ONNX runs, `decide`, `compose_menu`); each row
is a fresh process, then 2 warm-up and 20 timed runs per menu. `gen60` and
`gen150` are Hebrew menus generated in code with the shape of 48,954 real
Wolt dishes; `inventa56` is `test/fixtures/wolt_inventa_menu.json` (the
figures below were measured on the real 56-dish Wolt recording that `wolt_inventa_menu.json` replaced on 2026-12-08 (same structure, invented text)). Seconds;
memory in MiB (peak working set; peak private bytes in the full results).

| Threads | Batch | Max len | Load | First request | gen60 p50 / p95 | gen150 p50 / p95 | inventa56 p50 / p95 | Peak RSS |
|---|---|---|---|---|---|---|---|---|
| **1** | **1** | **1024** | 1.99 | 6.10 | **5.94 / 5.98** | **23.72 / 23.78** | 12.52 / 12.60 | **1,066** |
| 1 | 1 | 512 | 2.01 | 5.68 | 5.62 / 5.71 | 21.75 / 21.89 | 12.39 / 12.50 | 1,065 |
| 1 | 2 | 1024 | 2.07 | 6.50 | 6.41 / 6.44 | 24.16 / 24.27 | 12.97 / 13.08 | 1,072 |
| 1 | 8 | 1024 | 2.02 | 8.55 | 8.31 / 8.39 | 29.37 / 30.44 | 16.33 / 16.85 | 1,297 |
| 1 | 8 | 512 | 2.12 | 7.21 | 6.90 / 6.94 | 24.42 / 24.86 | 15.21 / 15.40 | 1,069 |
| 2 | 1 | 1024 | 2.02 | 3.62 | 3.51 / 3.55 | 13.74 / 13.80 | 7.07 / 7.14 | 1,066 |
| 2 | 8 | 1024 | 2.10 | 5.11 | 5.07 / 5.29 | 16.92 / 18.21 | 9.11 / 9.90 | 1,296 |
| 2 | 8 | 512 | 2.10 | 4.22 | 4.24 / 4.71 | 14.95 / 15.93 | 9.37 / 9.53 | 1,083 |
| 4 | 1 | 1024 | 2.03 | 2.52 | 2.55 / 2.57 | 9.71 / 9.76 | 4.85 / 4.90 | 1,075 |
| 4 | 4 | 1024 | 2.06 | 3.02 | 3.08 / 3.11 | 9.83 / 10.13 | 5.39 / 5.44 | 1,074 |
| 4 | 8 | 1024 | 2.04 | 3.23 | 3.22 / 3.27 | 11.57 / 11.66 | 6.19 / 6.25 | 1,297 |
| 4 | 8 | 512 | 2.31 | 2.61 | 2.60 / 2.76 | 9.41 / 9.45 | 5.94 / 6.09 | 1,065 |
| 4 | 16 | 1024 | 2.01 | 6.17 | 6.16 / 6.20 | 13.08 / 13.13 | 7.54 / 7.57 | 1,327 |
| 4 | 32 | 1024 | 2.03 | 12.15 | 12.10 / 12.15 | 21.26 / 21.51 | 10.94 / 11.88 | 3,619 |

Two rows ran while another test suite shared the machine: 1 / 8 / 1024
(its 56-dish menu) and 2 / 8 / 512; their spread is wider (up to 4.8%
against 0.2 to 0.9% in the batch-1 rows). Two real Wolt menus of exactly
60 and 150 dishes (private, timed locally)
took 10.33 / 10.42 s and 17.76 / 17.83 s at the defaults.

**The defaults** (`MODEL_THREADS=1`, `MODEL_BATCH_SIZE=1`, the card's 1024
tokens): one dish a run was the fastest and leanest on the CPU; one thread
suits a one-vCPU host (2 threads ran about 1.7 times as fast, 4 about 2.5
times, for a bigger host); 512 tokens would save 1 to 8% of the time and no
memory, and changes 1 of the 130 gold verdicts, so the card keeps 1024.

**The budget at the defaults on this machine:** a 60-dish menu p95 under
**12 s**, a 150-dish menu p95 under **30 s**, peak RSS under **1.2 GiB**
with a 150-dish menu in flight (measured: the bench process 1,066 MiB, the
whole server 1,100 MiB resident and 1,774 MiB committed). So 2 GiB looks
sufficient for one inference at a time; batches of 8 or more erode the
margin and a batch of 32 would not fit. All well inside the app's 120 s
wait. While a 150-dish menu is classified, `GET /v1/health` answers within
30 ms (p95 2 ms); the first classify after start holds it about 150 ms once.

### Concurrent load, the deadline and the cap (#552)

Measured on 2026-12-03 on the same desktop (turbo up to 4.8 GHz), with
`model_bench.py concurrent`: three simultaneous `POST /v1/classify` of
generated menus per round, each timed whole over HTTP (queue wait, Keton,
the rule engine, the cache write), a fresh backend per configuration, the
deadline and the cap set out of the way. Quiet machine (other processes
1.2 to 2.9 of 16 logical processors busy; a second run under load is in
`docs/KETON_BUDGET.md`). Seconds.

| Slots | Threads | CPUs | Dishes | p50 | p95 | Menus per minute |
|---|---|---|---|---|---|---|
| 1 | 1 | all | 60 | 16.90 | 25.90 | 7.12 |
| 1 | 1 | all | 150 | 45.33 | 72.94 | 2.56 |
| 1 | 2 | all | 60 | 9.64 | 14.85 | 12.36 |
| 1 | 2 | all | 150 | 26.79 | 41.37 | 4.47 |
| 2 | 1 | all | 60 | 9.83 | 17.38 | 10.80 |
| 2 | 1 | all | 150 | 25.47 | 48.06 | 3.89 |
| 2 | 2 | all | 60 | 7.46 | 12.16 | 15.11 |
| 2 | 2 | all | 150 | 20.23 | 34.72 | 5.35 |
| 1 | 1 | 1 | 60 | 18.72 | 29.00 | 6.28 |
| 1 | 1 | 1 | 150 | 51.84 | 78.41 | 2.32 |
| 2 | 1 | 1 | 60 | 19.85 | 27.38 | 6.65 |
| 2 | 1 | 1 | 150 | 51.96 | 77.39 | 2.38 |

`CPUs 1` pins the backend to one logical processor, a one-vCPU host played
on this machine. The settings it gives (reasons in full in
`docs/KETON_BUDGET.md`, "Decisions (#552)"):

- **`MODEL_MAX_CONCURRENT_INFERENCES=1`.** On one CPU a second slot answers
  no more menus a minute and makes the first answer wait (150 dishes:
  43.5 s against 24.2 s). On two cores, one slot of two threads beats two
  slots of one thread (more menus a minute, lower p95), so a bigger host
  raises `MODEL_THREADS` first.
- **`KETON_MAX_DISHES=100`**, **110 since D59** (the owner's decision of
  2026-12-16 to raise it; measured again with `model_bench.py first-pass`
  in `docs/DEPLOY_CLOUD_RUN.md`, section 14: a 110-dish menu took at most
  20.1 s quiet, 40.1 s doubled, and 120 up to 28.3 s, past the deadline
  doubled; 86% of the Wolt menus have no more than 110). #552's numbers:
  alone on one logical processor a 100-dish menu
  took at most 18.4 s (120: 19.8; 150: 25.2; 200: 30.7); twice that, the top
  of #532's cloud estimate, is 36.9 s. 83% of 728 Wolt menus have no more
  dishes; past the cap goes 9% of all dishes, to the rule engine first and
  to Keton in the background second pass (D38; off on Cloud Run, where
  they keep the rule engine's verdict).
- **`KETON_DEADLINE_SECONDS=45`.** The deadline bounds the wait, not the
  answer: a menu that starts at the deadline still runs. So the latest
  answer is the menu fetch (at most 20 s) + 45 + one capped menu (36.9 s)
  ≈ 102 s, under the app's 120 s (about 112 s with four other requests
  sharing the CPU; a cap of 120 would reach 121 s there). The issue's 90
  would allow about 147 s.
  At 45 and 100, five 150-dish menus at once on one logical processor
  answered Keton at 23.6, 37.9 and 55.4 s and rules stamped `timeout` at
  46.6 s (twice).
- **`KETON_RATE_LIMIT_PER_MINUTE=3`, `KETON_RATE_LIMIT_PER_DAY=180`.** One
  instance answers about 3 median (60-dish) menus a minute within the
  deadline on the 1-vCPU estimate (6.28 here on one logical processor,
  halved). The day cap is an hour of that; Keton costs no money, so it only
  stops one install from holding the one instance all day.

Memory did not move with the slot count: peak RSS 1,101 to 1,119 MiB and
peak private bytes 1,723 to 1,742 MiB in every configuration.

To rerun (the bundle is not in git; `gold` and `--menu` read private files
from `ml/`, printing counts only):

```bash
cd backend
uv run python tools/model_bench.py table --bundle bundle/keton-0.4 \
    --threads 1 2 4 --batch-sizes 1 8 --max-lengths 512 1024
uv run python tools/model_bench.py gold --bundle bundle/keton-0.4 \
    --data ../ml/tags/train_data.jsonl \
    --approved ../ml/tags/APPROVED_170.json --menus ../ml/newdata/menus
uv run python tools/model_bench.py health --bundle bundle/keton-0.4
KETON_BUDGET_BUNDLE=bundle/keton-0.4 uv run pytest tests/test_model_budget.py
# Concurrent load (#552): 3 simultaneous /v1/classify per round, 60 and
# 150 dishes, slots 1 and 2 by threads 1 and 2, a backend per configuration;
# --cpus 1 pins the backend to one logical processor.
uv run python tools/model_bench.py concurrent --bundle bundle/keton-0.4
uv run python tools/model_bench.py concurrent --bundle bundle/keton-0.4 \
    --cpus 1 --slots 1 2 --threads 1 --rounds 2
# One menu at a time at candidate caps, then the chosen deadline and cap
# with five menus at once:
uv run python tools/model_bench.py concurrent --bundle bundle/keton-0.4 \
    --cpus 1 --slots 1 --threads 1 --dishes 100 120 150 200 --clients 1
uv run python tools/model_bench.py concurrent --bundle bundle/keton-0.4 \
    --cpus 1 --slots 1 --threads 1 --clients 5 --rounds 1 \
    --deadline 45 --max-dishes 100
```

`tests/test_model_budget.py` runs in CI on the stand-in bundle: it checks
that every batch is padded to its own longest dish, never to the card's
1024, and that a 150-dish menu takes well under 10 s there. With
`KETON_BUDGET_BUNDLE` set it times the generated 60-dish menu on the real
bundle and fails only when the median exceeds three times the recorded
5.94 s. `psutil` (dev group) reads the memory; `resource` has no peak on
Windows.

**A phone-like run (#508).** `measure --cores N` pins the process to N
physical cores first (one logical CPU per core) and `--per-dish` also times
each dish of the 150-dish menu alone; `table --pin --per-dish` passes both
to every configuration. Each result also carries `memory_after_load`, so the
load's own peak (the tokenizer's JSON parse) is told apart from the menus'.
The desktop simulation of uint8 and fp32 Keton on a phone, the ORT-format
conversion and the estimates are in `docs/KETON_ON_PHONE.md`:

```bash
uv run python tools/model_bench.py measure --bundle bundle/keton-0.4 \
    --threads 4 --batch-size 1 --max-length 1024 --cores 4 --per-dish
```

## Keton's prediction log (#535, D47)

Every fresh Keton answer is saved, so Keton's accuracy on real menus can be
measured against our own labels (`tools/prediction_stats.py`, below). Since
D47 the log lives in the store (`STORE_BACKEND`): Firestore's `predictions`
collection in the cloud, the SQL `predictions` table locally. MongoDB and
`pymongo` are gone (the owner's decision in #649, 2026-12-13). The log is on
only when `PREDICTION_LOG_ENABLED=true` **and** `CLASSIFIER_ENGINE` is
`keton`; otherwise the app holds a null log and nothing is written.

**One document per analysis**, every dish of it in an array
(`app.services.prediction_log`, `DOCUMENT_KEYS` and `DISH_KEYS`):

| Key | Holds |
|---|---|
| `bundle_version` | The bundle's card version, e.g. `0.5.1` |
| `source` | The menu's `MenuSourceName` (`wolt`, `tenbis`, `scan`, ...) |
| `created_at` | UTC time of the analysis |
| `expires_at` | `created_at` plus `PREDICTION_LOG_RETENTION_DAYS` (90, the owner's decision). Firestore's TTL policy deletes the document after it (`deploy/cloud-run/firestore_setup.sh`); the SQL store's hourly purge does locally |
| `dishes` | One entry per dish Keton decided: `key` (SHA-256 hex of the UTF-8 JSON `{"bundle_version", "input", "source"}`, sorted keys, no spaces, non-ASCII kept: the same dish from the same source under the same bundle has the same key), `input` (the #544 Keton dish input), `output` (`logits` and `decision`), `verdict` (after the green guard) and `unsure` |

A menu of more than 200 dishes is written as several documents of at most
200 (`MAX_DISHES_PER_DOCUMENT`), each well under Firestore's 1 MiB.

No install id, IP address, header, request or venue reference is stored or
logged. What is logged: each analysis Keton made on a fresh answer
(`cache=miss`), a `notADish` dish included. Not logged: an analysis-cache
hit, any rules answer (including the kill switch, an unlisted source, an
empty bucket and a failed inference), a dish whose input did not validate,
and a source listed in `PREDICTION_LOG_SKIP_SOURCES`.

**It never fails a request, and holds one for a moment only.** `record` does
no I/O: it starts one task on the event loop (the SQL store writes on its own
one-thread executor) and returns; its body cannot raise. The answer then
waits for the write, `PREDICTION_LOG_WAIT_SECONDS` (1) at most: Cloud Run
gives an instance a CPU only while it answers a request, so a write left for
after the answer was lost (#772). A slower one goes on behind it. Each write is
bounded by `PREDICTION_LOG_TIMEOUT_SECONDS`; any error is one line
`prediction_log outcome=failed error=<type name>` on `ketoclub.prediction_log`
and the document is dropped. No line carries dish text, a dish id or an
error's message. At most 64 writes wait; past that a write is dropped and
counted (`outcome=dropped`). At shutdown the
writes under way get the same wait, and what is left is cancelled.

**Its outcomes are counted (#553)** in `GET /v1/admin/metrics`'s
`prediction_log` block ("Classification counters" below): whether the log
is configured, and since the process started how many batches (one
analysis's documents) were written, dropped, failed or skipped for their
source, how many dish records were written, and when the log last wrote.
Counting happens on the event loop.

Open points, each in one place: a pasted menu (`scan`) is logged by default
(`PREDICTION_LOG_SKIP_SOURCES=scan` leaves it out); the venue is not stored
(adding it is one key in `DISH_KEYS` and `prediction_record`).

### Statistics: `tools/prediction_stats.py`

A person-run, read-only tool (it never writes, and never calls a labeller
or any model; a labelling run that costs money needs the owner's approval
and happens elsewhere). It reads the store the server's settings name:
`STORE_BACKEND` and, for Firestore, `FIRESTORE_PROJECT` and
`FIRESTORE_DATABASE` (signed in with `gcloud auth application-default
login` as someone who may read the project's Firestore), or `DATABASE_URL`
for SQL. A dish seen in several analyses is one record (the first).

```bash
cd backend
# The dishes to label: one JSON line each, key, input, source, bundle_version.
uv run python tools/prediction_stats.py --export to_label.jsonl \
    --source wolt --bundle-version 0.5.1 --limit 500 --seed 1
# Statistics from a labels file: {"key": "<key>", "verdict": "orderAsIs"|...}
uv run python tools/prediction_stats.py --labels labels.jsonl
```

It prints, for all labelled dishes, then per source (and per bundle version
when more than one is present): the number of dishes, the 4 by 4 table of
label against Keton, the agreement rate, green precision, how many dishes
the labels call `nonKeto` and Keton `orderAsIs`, and the unsure share, each
rate with a 95% Wilson interval. Labels with no record, records with no
label and malformed label lines are counted and skipped.

## Scoring the served Keton path (#533)

`tools/model_eval.py` runs the served path (Wolt raw file → `map_wolt_menu`
→ dish input → `dish_text` → the ONNX runtime → `decide` → `compose_menu`)
over the offline evaluation's dishes and compares it, dish by dish, with
the saved PyTorch outputs and with the served rule recomputed by
`ml/tags/derive.py` and `decide.py`. Person-run: it needs the private data
under `ml/`, makes no network call and calls no model but the bundle. Every
path is an argument. It exits 1 when a required check fails. The checks are
listed in the tool's docstring; the results for Keton 0.4 are in
`docs/KETON_EVAL.md`.

```bash
cd backend
uv run python tools/model_eval.py --bundle bundle/keton-0.4 \
    --data ../ml/tags/train_data.jsonl --split test \
    --outputs ../ml/runs/tags_v2_tags_r1/seed_2026/r2out_full.npz \
    --outputs-rows ../ml/tags/train_data_r2.jsonl \
    --approved ../ml/tags/APPROVED_170.json --ml-tags ../ml/tags \
    --menus ../ml/newdata/menus \
    --expect ../ml/tags/R2_EVAL.json --expect-key runs r1/v2/seed_2026 full test
# gold: --split gold and the key's last step gold.
# dev: --split dev --outputs .../dev_outputs.npz, no --outputs-rows and no
# --expect (the card's dev_metrics is the reference).
```

Dish text is never printed unless `--show-text N` asks for it; `--json-out`
writes every number as JSON.

`--ablate options` (or `options-description`) empties those lines of every
text before inference and scores the served rule on what is left (#504); it
needs no `--outputs` and skips the checks that compare with the full text.

`tools/source_eval.py` (#504) scores Keton on labelled dishes of another
source: a folder of `Menu` JSON files (one per venue, as the 10bis mapper or
the website reader built them) and a labels JSONL. Per venue it runs what
`classify_with_keton` runs (the source's converter, `dish_text`, the
runtime, `decide`, `compose_menu`) and scores the rule engine on the same
dishes. The results for 10bis and restaurant websites are in
`docs/KETON_SOURCES_EVAL.md`.

```bash
uv run python tools/source_eval.py --bundle bundle/keton-0.4 \
    --menus ../ml/eval_504/menus_10bis --labels ../ml/eval_504/labels_10bis.jsonl \
    --json-out ../ml/eval_504/score_10bis.json \
    --verdicts-out ../ml/eval_504/verdicts_10bis.jsonl
```

## Classification counters (#539)

`GET /v1/admin/metrics` is for the operator, not the app. It is off until
`ADMIN_TOKEN` is set: with it empty or blank every caller gets
`503 {"reason":"notConfigured"}`. With it set, a request without
`Authorization: Bearer <ADMIN_TOKEN>` (missing, another scheme, a wrong
token) gets `401 {"reason":"unauthorized"}`; the token is compared with
`hmac.compare_digest`. Five wrong tokens from one address in 15 minutes
block it for 15 minutes (429, D52; see "Security headers and the
per-address limit"). CORS does not allow the `Authorization` header, so a
web page cannot send it from a visitor's browser, and the request log never
reads headers. The reply is `Cache-Control: no-store`:

```json
{"started_at": "2026-12-01T12:00:00.123456+00:00", "bundle_version": "0.4",
 "metrics": {
  "menus": {"cache_hit|keton|rules": {"<source>": 0}},
  "dishes": {"keton|rules": {"orderAsIs": 0, "modifiable": 0, "nonKeto": 0}},
  "unclassified": 0,
  "rules_reasons": {"notConfigured": 0, "timeout": 0, "rateLimited": 0,
                    "badResponse": 0},
  "keton": {"dishes": 0, "unsure": 0, "not_a_dish": 0, "invalid_input": 0,
            "over_max_dishes": 0,
            "fallbacks": {"source_not_listed": 0, "no_converter": 0,
                          "no_bundle": 0, "rate_limited": 0,
                          "invalid_input": 0, "inference_error": 0,
                          "invalid_analysis": 0, "queue_timeout": 0},
            "inference_seconds": {"buckets": {"0.25": 0, "0.5": 0, "1": 0,
                                  "2.5": 0, "5": 0, "10": 0, "30": 0,
                                  "+Inf": 0}, "count": 0, "sum": 0.0}},
  "prediction_log": {"configured": false, "written_records": 0,
                     "written_batches": 0, "dropped_batches": 0,
                     "failed_batches": 0, "skipped_source_batches": 0,
                     "index_failed": 0, "last_written_at": null}},
 "facts": {"engine": "off", "model": null, "month": "2026-12",
           "budget_usd": 10.0, "billed_usd": 0.0, "held_usd": 0.0,
           "requests": 0}}
```

- **What is counted.** Every answer of `app.services.classify.classify` (the
  text routes: `/v1/classify`, `/v1/text-menu`, `/v1/website-menu`): one menu by answer and source; each dish by the engine
  that gave its verdict (in a Keton analysis a dish without Keton's
  `confidence`, one whose input did not validate, counts as `rules`) and
  verdict; the `unclassified` names; a rules answer's reason. A fresh Keton
  answer adds its Keton dishes, the unsure ones, the items called not a dish,
  the dishes whose input did not validate and those past `KETON_MAX_DISHES`
  (`over_max_dishes`, #552; both kinds count as `rules` dishes too); a cache
  hit adds none of those. A menu meant for Keton that the rule engine
  answered adds one fallback by cause; `queue_timeout` is a request that
  found no inference slot before `KETON_DEADLINE_SECONDS` (#552). A menu
  with no dish is not counted; since #507 a scan is counted under source
  `scan`, as a paste is.
- **Inference time** is Keton's inference and decision for one menu, measured
  with `time.perf_counter` (monotonic) inside the inference slot, so the wait
  for a slot is not in it; a run that raised is not observed. The buckets are
  not cumulative: a time lands in the first whose edge (seconds) it does not
  exceed, past 30 s in `+Inf`.
- **No user record.** Every key is a name from a closed set in
  `app.services.metrics`; a value outside its set is dropped, so no venue,
  dish, install id or fingerprint can become a key. Every key is present from
  the start, at zero.
- **The prediction log's writes (#553).** `configured` is `true` only when
  the app holds a real writer (`PREDICTION_LOG_ENABLED=true` and
  `CLASSIFIER_ENGINE` is `keton`); the null log leaves it `false`. Each
  batch, one fresh Keton answer's documents, counts once by outcome:
  `written_batches` (the store took it; its dishes add to
  `written_records` and set `last_written_at`, UTC), `dropped_batches` (64
  writes were already waiting), `failed_batches` (it could not be built or
  started, or the write raised or passed its timeout) or
  `skipped_source_batches` (its source is in `PREDICTION_LOG_SKIP_SOURCES`;
  never handed to the writer). With the log off nothing is counted. Every
  count is made on the event loop. (`index_failed` is gone with MongoDB,
  D47.)
- **The menu store's write cap (D56).** `menu_store` holds
  `{"near_cap": {"hour": 0, "day": 0}, "refused": {"hour": 0, "day": 0}}`:
  each time a write brought a window to 80% of its cap (once per climb),
  and each write the cap refused, by window. The snapshot also carries
  `scan_improvements`, `menu_improvements`, `photo_reader` and `app_check`,
  each described with its feature.
- **Dish facts (D64).** The top-level `facts` is the paid model's month,
  read from the store, so it outlives a restart: what is billed, and what is
  held for requests in flight or whose bill never became known (the two
  together are compared with the budget); `null` when the store cannot be
  read. `metrics.facts` holds the counters: `answers` (`hit`, `miss`),
  `refusals` by reason, `dishes` (`read`, `unread`), `requests` to the model
  by outcome (`answered`, `busy`, `refused`, `timeout`, `failed`) and
  `near_cap`.
- **Reset on restart.** The counters are in process memory (one process, one
  worker, like the rate limiters; #109); `started_at` says since when.
- **Not the prediction log.** Keton's prediction log (#535) is the
  per-analysis record in the store (D47); these counters need no database, hold no dish, and also
  cover cache hits and rules answers. They count the log's batches, never
  its records' contents.

## The menu store (#310)

An anonymous, shared store of the menus people open: one row per
`(source, platform_id)` in the `stored_menus` table (or, with
`STORE_BACKEND=firestore`, one document under its restaurant; see "The
store", D47). **Rows are keyed by
venue, never by install id.** `POST /v1/menus` requires
`X-KetoClub-Install-Id` only to spend the per-install rate limiter (the
`RATE_LIMIT_*` bucket) and, when the menu must be analysed, Keton's bucket;
the id is then dropped. It is never
stored, never passed to the store's service and never logged, not even
truncated (D12, #164).

**The analysis stored is the server's own, never the upload's (D55,
#704).** An upload's `analysis` is checked and dropped. Beside the menu the
store keeps `app.services.store_analysis.own_analysis`'s: Keton's analysis
of that menu from the analysis cache (so an upload of a menu this server
analysed costs no inference and stores exactly what the app was shown),
else one Keton inference under the uploader's Keton bucket, slot and
deadline, which the cache then keeps; made under the default options and
stored without `options`. When only the rule engine could answer (Keton
off, the default, or not loaded, the bucket empty, no slot in time, a
failure) the menu is stored with no analysis. Never a language model. The
operator's seed (`POST /v1/admin/seed-menus`, D49) keeps its own analysis.

**A server-wide cap (D56, #705).** Every upload, whatever its install id,
also spends `MENU_STORE_WRITES_PER_HOUR` (500 in any hour) and
`MENU_STORE_WRITES_PER_DAY` (3,300 in any day), after its own bucket and
before its analysis; `/v1/website-menu`'s stored copy spends it too, and the
seed does not. Past either: 429 `storeRateLimited`. At 80% of either window
one warning line, `menus store writes near cap window=<hour|day> used=<n>
cap=<n>`, and the `menu_store` counters of `GET /v1/admin/metrics`. In
memory, so a restart starts it again (#172).

`POST /v1/menus` body:

| Field | Type | Notes |
|---|---|---|
| `source` | `"scan"` or `"website"` | Anything else is 422, `"wolt"` and `"tenbis"` included (D39), and `"tabit"` and `"ontopo"` (#603) |
| `platform_id` | string, 1–512 chars after trimming | The menu's own id (a scan's `scan/<fingerprint>`, a website's address, …) |
| `venue_name`, `city` | string ≤ 200, or null | Optional |
| `menu` | object | The client's normalised menu, read as the Dart `Menu.toJson` (#688): a malformed one is 422, as is one that lists no dish or whose `venueRef` is not this venue's (its `source` is `source`, and its `platformId` is `platform_id`, or, with a `place_id`, `platform_id` is `place/<place_id>`). `dish_count` counts its dishes |
| `analysis` | object or null | Optional; read as the Dart `MenuAnalysed.toJson` (malformed is 422, and so is one placing a dish the menu does not list), then **never stored**: the row gets the server's own analysis (D55, above). The row's `score` stays null; the map's food-only score is computed from the server's analysis (below) |
| `latitude`, `longitude` | numbers, or null | Optional, together or not at all (#652): **the restaurant's** coordinates, never the device's. Must lie in Israel's box, latitude 29.4–33.4 and longitude 34.2–35.9 (the street search's `ISRAEL_BBOX`); anything else, a swapped pair or `0,0` included, is 422. A menu without them is stored as before and never shown on the map |
| `address` | string ≤ 300, or null | Optional (#652) |
| `place_id` | string ≤ 200, or null | Optional (#652): the place's id in the place search the client used |
| `origin` | `"scan"`, `"paste"`, `"pdf"`, `"website"`, or null | Optional (D47): where the menu came from, as the map's pin shows it. A `scan` may say `scan`, `paste` or `pdf`; a `website` may say `website` or `pdf`; anything else is 422 (`seed` included: only KetoClub's own script writes it, through the store). Null shows `source` |

The first upload of a venue answers **201** `{"created": true,
"submission_count": 1}`; a later one answers **200** `{"created": false,
"submission_count": n}`, keeps `first_seen_at` and moves `last_seen_at`.
The menu and its analysis are replaced together, so a stored analysis always
describes the stored menu (#688). A null (or omitted) `venue_name`, `city`,
`analysis`, coordinate pair, `address` or `place_id` never erases what an
earlier upload stored. `submission_count` counts uploads, not distinct
installs.

**What an upload may change** (D62, #759, `app/store/uploads.py`) is decided
inside the write, against the *restaurant*: a place's menus under every
source are one restaurant, and the menu compared is the one the map shows.
A first menu is stored. The same menu again (the dishes, prices and currency
the same; fetch times, dish ids and spacing do not count), with no name,
city, address, place id or coordinates that differ, is a sighting: it counts,
moves `last_seen_at` and changes nothing the map shows. Anything else is not
stored: **202** `{"queued": true}`, and it waits for the owner's review, or,
from an account she marked trusted, it is stored at once and becomes the menu
shown. One account may have 20 replacements waiting; the next is 429
`rateLimited`. Only the operator's seed route still merges an upload into the
row of its own source.

`GET /v1/menus/{source}/{platform_id}` answers 200 with `{source,
platform_id, venue_name, city, menu, analysis, dish_count, score,
first_seen_at, last_seen_at, submission_count}` (UTC timestamps).
`platform_id` may contain `/`. It needs no install id and spends no quota.
A stored analysis whose `engine` is not one this server has (`rules` or
`model`, as `app.keto.models.AnalysisEngine` validates it; a `kind: "llm"`
written before #557, say) is served as none: `analysis` and `score` are
both null, and the row itself is kept. An analysis with no `engine` key is
served as stored.

| Status | `reason` | When |
|---|---|---|
| 400 | `badResponse` | `POST`: missing or malformed install id; either route: an inbound `Authorization` header |
| 404 | `menuNotFound` | `GET`: no row for that pair |
| 404 | (FastAPI's own) | Either route when `MENU_STORE_ENABLED=false`: the router is not mounted |
| 413 | `payloadTooLarge` | `POST`: `Content-Length` or the bytes read over `MENU_STORE_MAX_BODY_BYTES` (1 MiB), or a store document that would pass Firestore's 1 MiB (D47) |
| 422 | (FastAPI's `detail`) | A body or path that does not validate, or a `NaN`/`Infinity` in the JSON; spends no quota |
| 429 | `rateLimited` | `POST`: over `RATE_LIMIT_PER_MINUTE` / `RATE_LIMIT_PER_DAY` for this install |
| 429 | `storeRateLimited` | `POST`: over `MENU_STORE_WRITES_PER_HOUR` / `MENU_STORE_WRITES_PER_DAY`, every client together (D56) |

```bash
curl -sS localhost:8000/v1/menus \
  -H 'Content-Type: application/json' \
  -H 'X-KetoClub-Install-Id: 0123456789abcdef0123456789abcdef' \
  -d '{"source":"website","platform_id":"example.com/menu","venue_name":"Example",
       "menu":{"categories":[{"name":"Mains","dishes":[{"name":"Steak"}]}]}}'
# {"created":true,"submission_count":1}
curl -sS localhost:8000/v1/menus/website/example.com/menu
```

## The map's restaurants (#652)

The read side of the menu store, for a map. A **restaurant** is a
`stored_menus` row that has coordinates; a row without them is never
answered by either route. The server learns coordinates from nothing but
the upload (`POST /v1/menus`, above): it reads nothing from Wolt or 10bis
(D39), so only scanned, pasted and website menus are ever restaurants, and
a scan gets its place when the client names it (#651).

**Score and counts are food only (D21)** and are the backend's own
`app.keto.score.VerdictCounts.of` over the stored menu and the analysis
`GET /v1/menus` would serve: a drink, an extra or a notice moves no number,
and an analysis of an engine this server no longer has (#557), or one that
does not read as the Dart `MenuAnalysed`, gives `score` and `counts` null.
They are kept on the row (`food_green`, `food_yellow`,
`food_hidden_carb_yellow`, `food_red`, `food_score`) at every write so the
area query can filter and order in SQL, and recomputed at startup for every
row whose `counts_version` is not the current fingerprint of `app/keto`'s
sources and `vocabulary.json`. A dish's kind is never stored.

`GET /v1/restaurants` query:

| Parameter | Notes |
|---|---|
| `bbox` | Required. `west,south,east,north` in degrees (GeoJSON's and Photon's order); west ≤ east, south ≤ north, finite, in range. Anything else is 422 on `["query","bbox"]` and spends no quota |
| `min_score` | Optional, 0–10: a food-only score at least this high (a restaurant with no score is left out) |
| `verdict` | Optional, `orderAsIs` or `modifiable`: at least one *food* dish with that verdict |
| `source` | Optional and repeatable, `scan` or `website` |
| `limit` | 1–200, default 100 |
| `offset` | 0–2000, default 0 |

A box is clipped to Israel first (one wholly outside answers an empty list
and reads nothing), and a place with menus under two sources is listed once,
by the menu the map shows. On Firestore a box larger than about 140 by 80 km
is answered for its middle (see "Reads" below).

It answers `{restaurants: [...], next_offset}`, best score first, then
restaurants with no score, newer first within a score; `next_offset` is
null on the last page. Each restaurant is `{source, platform_id, name,
city, address, place_id, latitude, longitude, score, counts, dish_count,
last_seen_at}`, where `counts` is `{green, yellow, hidden_carb_yellow,
red}` or null.

`GET /v1/restaurants/{source}/{platform_id}` answers the same fields plus
`menu`, `analysis` (as `GET /v1/menus` serves it), `first_seen_at` and
`submission_count`; `platform_id` may contain `/`.

Both routes require `X-KetoClub-Install-Id` and spend one per-install,
minute-only bucket between them (`RESTAURANTS_RATE_LIMIT_PER_MINUTE`, 60);
the id is then dropped. No response carries it or anything else that names
who uploaded a menu, and it is never logged, not even truncated.

| Status | `reason` | When |
|---|---|---|
| 400 | `badResponse` | Missing or malformed install id, or an inbound `Authorization` header |
| 404 | `restaurantNotFound` | One restaurant: no row for that pair, or a row with no coordinates |
| 404 | (FastAPI's own) | `RESTAURANTS_ENABLED=false`: the router is not mounted |
| 422 | (FastAPI's `detail`) | A bad `bbox`, filter, page or path (`source=wolt` included) |
| 429 | `rateLimited` | Over `RESTAURANTS_RATE_LIMIT_PER_MINUTE` for this install |

```bash
curl -sS 'localhost:8000/v1/restaurants?bbox=34.7,31.9,34.9,32.2&min_score=5' \
  -H 'X-KetoClub-Install-Id: 0123456789abcdef0123456789abcdef'
```

## The map, a cell at a time (D47)

The map reads restaurants a geohash cell at a time, so a screen costs a
fixed number of store reads whatever is on it. A **pin** is one
restaurant: every stored menu of one place (`place/<id>`, D46) under any
source is one restaurant, and any other key is its own.

`GET /v1/map/tiles/{cell}`, `cell` a lower-case geohash of 5 characters
(about 4.9 by 4.9 km; alphabet `0123456789bcdefghjkmnpqrstuvwxyz`):

```json
{"cell": "sv8wr", "pins": [{"id": "place_osm:node%2F123", "name": "...",
  "lat": 32.08, "lng": 34.78, "score": 7.5, "green": 12, "source": "scan"}]}
```

- `id`: `place_` and the place id URL-encoded (`%` and `/` escaped:
  Firestore allows no `/` in an id), so the client gets the menu's key back
  as `place/` + the URL-decoded rest; a menu keyed otherwise is
  `ref_<source>_<encoded platform id>`. An id past 1,500 bytes is
  `<prefix>h_<sha256>` (`app.store.base.restaurant_id`).
- Of a restaurant's menus with coordinates, the one seen last (ties by
  source name) gives the pin its `name` (the venue name, else the address),
  place, `score` (the food-only score, D21; null with no analysis this
  server reads), `green` (green food dishes, 0 then) and `source`.
- `source`: `scan`, `website`, or what the upload said more precisely in
  its optional `origin` (`POST /v1/menus`: `paste` or `pdf` for a scan,
  `pdf` for a website; anything else is 422), or `seed` for KetoClub's own
  script (written through the store, never accepted from an upload).
- Pins are sorted by `id`. An empty cell is `"pins": []`.

`GET /v1/map/clusters/{cell4}`, `cell4` a geohash of 4 characters (32
tiles, a city and wider), for zoom levels above 11: one entry per non-empty
geohash5 child, its pin count and the mean of its pins' places, sorted by
cell:

```json
{"cell": "sv8w", "clusters": [{"cell": "sv8wr", "count": 14, "lat": 32.08, "lng": 34.78}]}
```

Both answer `ETag` (the quoted SHA-256 of the body, cut to 32 hex
characters, so it survives a restart) and `Cache-Control: no-cache`; an
`If-None-Match` naming the current ETag (or `*`, or a list holding it; `W/`
compares equal) is a 304 with no body. Each cell's answer is kept in memory
for `MAP_TILES_CACHE_SECONDS` (600; `app.services.tile_cache`, at most
4,096 cells); an upload through this instance forgets the cells it changed
at once. A cell that is not a lower-case geohash of the right length is 400
`badResponse`. Both require `X-KetoClub-Install-Id` to spend their own
per-install minute bucket (`MAP_TILES_RATE_LIMIT_PER_MINUTE`, 240: a screen
is at most 12 cells; a 304 counts) and then drop it; an `Authorization`
header is 400; both are mounted with the restaurants (`RESTAURANTS_ENABLED`).
CORS lets a browser send `If-None-Match` and read `ETag`.

```bash
curl -sS -i localhost:8000/v1/map/tiles/sv8wr \
  -H 'X-KetoClub-Install-Id: 0123456789abcdef0123456789abcdef'
```

`GET /v1/restaurants?bbox=` keeps working on both stores.

## The store: SQL or Firestore (D47)

Everything the server keeps sits behind one interface
(`app/store/base.py`): the shared menus and their restaurants, the map's
tiles and clusters, the analysis cache, Keton's prediction log, and the
dish facts' cache and monthly bill (D64).
`STORE_BACKEND` picks the implementation:

- **`sql`** (the default; local development and every test): today's
  SQLAlchemy tables over `DATABASE_URL` (`app/store/sql.py`, which only puts
  the interface in front of `menu_store`, `analysis_cache` and
  `cache_purge`). A tile is a box query over `stored_menus`, reduced to pins
  by the same pure functions Firestore writes them with.
- **`firestore`** (the cloud): Google Firestore through the async client
  (`app/store/firestore_store.py`, over the `Documents` seam in
  `app/store/documents.py`; `google-cloud-firestore` is imported only on
  the first call, never at startup or by a test that does not ask for it).
  Data is written in the shape it is read: `restaurants/{id}` (the pin's
  fields and a summary of each menu), `restaurants/{id}/menus/{source}`
  (the menu and analysis as JSON text), `map_tiles/{geohash5}` (the pins),
  `map_clusters/{geohash4}` (count and centre per child), `analysis_cache/{key}`
  and `predictions/{auto id}`, the last two with `expires_at` for the TTL
  policy, `facts_cache/{key}` (with `expires_at` too) and
  `model_spend/{YYYY-MM}` (one small document a month, kept). **One upload is one transaction**: the menu, its restaurant, the
  tiles its pin leaves and enters and their cluster cells (4 reads and 4
  writes for a new pin, 6 and 6 for a move). A document over 1 MiB is
  refused (`StoreFullError`, 413 `payloadTooLarge` at `POST /v1/menus`); a
  tile past 800,000 bytes logs a warning on every write. **Not built:**
  splitting such a tile into its 32 geohash6 children (the rule is in
  `firestore_store`'s docstring). Counts written under older keto code are
  refreshed by a background task at startup.

**Reads, as Firestore bills them** (pinned by `tests/test_map_read_budget.py`
with a read-counting wrapper): a tile 1, a cluster cell 1, opening the map
(a 3 x 3 block of tiles) at most 9 and nothing again for 10 minutes, a
restaurant page 2, a stored menu 1, an upload 4. `GET /v1/restaurants?bbox=`
(#763) reads the box's cluster cells (at most 32), then the tiles that hold a
pin (at most 64, nearest the middle first), filters and orders by what the
pins say, and reads one document for each restaurant it answers: at most 297
for a page of 200, whatever the map holds. Past either limit it logs one
warning. The map uses the tiles, which cost less.

**Tests.** `tests/test_store_contract.py` runs one suite against the SQL
store, the Firestore store over an in-memory stand-in of Firestore's rules,
and the Firestore store over the real client against the emulator when
`FIRESTORE_EMULATOR_HOST` is set (skipped otherwise). The CI job
`firestore-emulator` runs it against the emulator. Locally:

```bash
# Java 21 and firebase-tools (npm i -g firebase-tools), or
# gcloud components install cloud-firestore-emulator
firebase emulators:start --only firestore --project demo-ketoclub
# (or: gcloud emulators firestore start --host-port=127.0.0.1:8686)
cd backend
FIRESTORE_EMULATOR_HOST=127.0.0.1:8686 uv run pytest tests/test_store_contract.py tests/test_firestore_store.py
```

Every emulator test uses a project of its own (`demo-ketoclub-<random>`),
so runs never share data and need no credentials.

### Adding a column to an existing table

There is no Alembic yet. `create_all` makes a missing table but never
alters one, so the lifespan then runs `app.db.add_missing_columns`: every
column a model declares that an existing table lacks is added with `ALTER
TABLE … ADD COLUMN`, and the table's indexes are created if missing. It
adds only nullable columns with no default and refuses anything else at
startup, which then needs a real migration. #652's columns reached older
databases this way.

## Accounts for contributors (D50)

`GET`, `PUT` and `DELETE /v1/me` (`app/routers/account.py`) keep the
signed-in contributor's profile: one `user_accounts` row (a `users/{uid}`
document on the Firestore store, D47) per Firebase uid
with a nickname or none, whether contributions show as anonymous, and a
date. No email, name, photo or install id. They are **the only routes that
accept `Authorization`**, as `Bearer <Firebase ID token>`, through
`app.accounts.dependencies.require_user`, which a future contribution
route takes too; every other route keeps `reject_authorization`, and
`tests/test_accounts.py` fails on a route that does neither.

- `FIREBASE_PROJECT_ID` empty (the default): every account route is
  `503 notConfigured`, and firebase-admin is never imported.
- Order of checks: install id (400), `ACCOUNT_RATE_LIMIT_PER_MINUTE` (429),
  project (503), token (401 `unauthorized`; 503 `identityUnavailable` when
  Google's certificates cannot be fetched).
- A write and the deletion (any method but `GET`) also ask Firebase whether
  the token was revoked or its user disabled or deleted (`check_revoked`,
  D52): 401 if so, 503 `identityUnavailable` if Google cannot answer (it
  needs Application Default Credentials with `firebaseauth.users.get`, #762).
  A `GET` keeps the local check. The app signs the person out on any 401.
- `PUT` body `{"nickname": str | null, "anonymous": bool}`; nickname rules
  in `app/accounts/nickname.py` (422 `nicknameTooShort`, `nicknameTooLong`,
  `nicknameCharacters`, `nicknameReserved`, `nicknameRequired`).
- `DELETE` deletes the row, then the Firebase Auth user (needs Application
  Default Credentials with `firebaseauth.users.delete`,
  `docs/ACCOUNTS_SETUP.md` section 5); 204, or 503 `identityUnavailable` with the row already gone, safe to repeat.
- `ACCOUNTS_ENABLED=false` unmounts the router (404).

The owner's setup is `docs/ACCOUNTS_SETUP.md`. Tests use a fake identity
provider and a patched firebase-admin; nothing reaches Google.

### Firebase App Check on the writes (D52)

The app sends a short-lived App Check token in `X-Firebase-AppCheck` on
its writes, `POST /v1/menus`, `PUT /v1/me`, `POST /v1/reports` and
`POST /v1/suggestions`, and on nothing else.
`APP_CHECK_MODE` (`app/services/app_check.py`) decides what the server
does with it:

- `off` (the default): nothing; the header is not read and firebase-admin
  is not imported for it.
- `monitor`: each write's token is verified with firebase-admin
  (`app_check.verify_token`, Google's keys cached six hours) and counted
  under `app_check` in `GET /v1/admin/metrics` (`valid`, `invalid`,
  `missing`, `unavailable`). Nothing is refused.
- `enforce-writes`: as `monitor`, and a write without a valid token is
  `401 appCheckRequired` (never `unauthorized`, which the app reads as
  signed out), or `503 appCheckUnavailable` when Google's keys cannot be
  fetched. The check runs before the body is read.

Reads, scans, classification, `GET /v1/me` and `DELETE /v1/me` are never
checked: deleting one's own account needs only its ID token. Any mode but
`off` needs `FIREBASE_PROJECT_ID`, or the server refuses to start. The
token is never logged; tests use a fake verifier and a patched
firebase-admin (`tests/test_app_check.py`).

The Cloud Run deploy launches in `monitor` and moves to `enforce-writes`
about two weeks later (the owner's decision of 2026-12-16, D60;
`docs/DEPLOY_CLOUD_RUN.md` section 15). The counters live in process
memory: they start again at every restart and every scale to zero.

## The review queue (#660)

What diners report and what contributors send waits in one queue for the
owner, who decides within `MODERATION_REVIEW_HOURS` (48). The records live
in `app/moderation/contributions.py`: a `contributions` table and a
`moderation_log` table on SQL, `contributions/{id}` and
`moderation_log/{id}` documents on Firestore, behind
`ContributionRepository` (`contribution_repository_for(store)`), outside
the `Store` interface. A queued menu is kept apart from its item
(`contribution_payloads`, #768), so listing the queue never reads a menu:
`GET /v1/admin/queue` shows the item's summary and
`GET /v1/admin/contributions/{id}` the whole upload. The log holds what was done, by which action, and
the operator's note, never a contribution's words or who sent it.

- `POST /v1/reports` (no account; install id, App Check on writes): body
  `{"restaurant": {"source", "platform_id"}, "reason"}` or
  `{"contribution_id", "reason"}`, reason one of `incorrect`, `closed`,
  `offensive`, `spam`, `other`. 202 `{"received": true}`. A restaurant's
  reports gather in one queue item (`report_<hash>`), and the restaurant
  stays on the map. Reporting an approved contribution puts it in the queue
  (D63): a signed-in diner's app may send `Authorization: Bearer <Firebase
  ID token>`, and when the owner marked that account trusted (D62) the
  contribution is hidden until she decides; any other report (no token, a
  bad one, an untrusted account) leaves it shown, `flagged` in the queue.
  404 `restaurantNotFound` / `contributionNotFound`, 429 over
  `REPORT_RATE_LIMIT_PER_MINUTE` / `_PER_DAY` per install. Nothing about
  the sender is kept. Every report logs one `WARNING` line, `moderation
  report received target=… kind=… reason=… hidden=…`, which the owner's
  email alert matches (`deploy/cloud-run/alerts_setup.sh`).
- `POST /v1/moderation/overdue-check` (no body, no credential, always
  204): the owner's daily reminder (D63). Cloud Scheduler calls it once a
  day; when a queue item waits past `MODERATION_REVIEW_HOURS` it logs one
  `WARNING` line, `moderation overdue items count=… oldest_hours=…`, which
  an email alert matches. It reads the queue at most once each
  `MODERATION_REMINDER_MIN_INTERVAL_SECONDS` per instance.
- `GET /v1/admin/queue?limit=` (oldest waiting first, with `due_at` and
  `overdue`), `GET /v1/admin/contributions/{id}`,
  `POST /v1/admin/contributions/{id}/review` with
  `{"action": "approve" | "reject" | "remove" | "edit", "note"?, "content"?}`
  and `GET /v1/admin/log?limit=&contribution_id=`: `Authorization: Bearer
  <ADMIN_TOKEN>`, through `require_admin` (D52's lock-out included).
  Approving a restaurant's report takes the restaurant off the map: every
  menu of a `place/` key under every source, or the one menu otherwise
  (`MenuRepository.take_down`), and the map's tile cache forgets its cells.
  The diners' confirmation counts stay, for a restaurant that comes back
  (#774).
  A `flagged` item (reported, still shown, D63) is kept with `approve` and
  taken down with `reject` or `remove`; what approval changes (a
  correction, a replacement menu) is applied only the first time.
  409 `invalidTransition` for an action that does not apply to the item's
  status, 422 `notEditable` for an edit of a kind with no content rules.
  An item shows its author's nickname only, never a uid.
- `MODERATION_ENABLED=false` unmounts the three routers (404).

### Suggestions (#662)

A signed-in diner suggests a change; each suggestion is a contribution
that waits in the same queue, and changes nothing until the owner approves
it. Mounted when both `MODERATION_ENABLED` and `ACCOUNTS_ENABLED` are on.

- `POST /v1/suggestions` (signed in: Firebase ID token plus install id;
  App Check on writes): `{"kind", "restaurant"?: {"source",
  "platform_id"}, "content"}`. 201 with the suggestion as its author sees
  it. The kinds and their content (`app/moderation/kinds.py`, which also
  rules the owner's edits): `waiterLine` `{dish_id, dish_name, text}` (5 to
  300 characters, the dish on the restaurant's stored menu), `outdatedMenu`
  `{note?}`, `placeCorrection` `{name?, address?, city?}` (at least one),
  `newRestaurant` `{name, address?, city?, link?, note?}` (no restaurant;
  an `https` link). Text is NFC-normalised and its whitespace collapsed;
  control characters are refused. 422 names the broken rule
  (`textTooShort`, `dishNotFound`, `nothingToChange`, ...), 404
  `restaurantNotFound`, 429 over `SUGGESTION_RATE_LIMIT_PER_MINUTE` /
  `_PER_DAY` per install.
- `GET /v1/suggestions/mine` (signed in): the person's own, newest first,
  with their status.
- `GET /v1/suggestions?source=&platform_id=` (no account, no
  `Authorization`): what approved suggestions show about a restaurant: its
  waiter lines with the author's nickname (none when anonymous), and
  `outdated: {count, since}` while approved `outdatedMenu` suggestions are
  newer than its latest menu.
- Approving a `placeCorrection` sets the given name, address or city on
  every menu of the restaurant (`MenuRepository.correct_place`) and the
  tile cache forgets its cells; approving a `newRestaurant` only records
  it. `DELETE /v1/me` deletes every contribution its person sent.

## Running locally

```bash
cd backend
uv sync
uv run uvicorn app.main:app --reload --port 8000
curl http://localhost:8000/v1/health
# {"status":"ok","version":"0.1.0","model_configured":false,"model_version":null}
```

Point the Flutter web build at it:

```bash
flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000
```

An iOS or Android build uses the define too since D25: it asks this service
first for analyses, scans and website menus, and falls back to the rule
engine on the device when this service cannot answer. A phone must be able to reach the address, so use the machine's LAN
address, not `localhost`:

```bash
flutter run -d <device> --dart-define=KETOCLUB_BACKEND_URL=http://<lan-ip>:8000
# listen beyond localhost, and answer to the LAN address (#99, #271)
ALLOWED_HOSTS='localhost,127.0.0.1,[::1],<lan-ip>' \
  uv run uvicorn app.main:app --host 0.0.0.0 --port 8000
```

CORS does not matter to a phone; the install id and Keton's 10/60 bucket
do. Hosting beyond a developer's machine is still open (#109). When it is
hosted, the web build is served by Cloudflare Pages (D60), and the Cloud
Run deploy sets `CORS_ORIGIN_REGEX` to its origins: the Pages site, its
previews and the custom domain (`deploy/cloud-run/config.sh`,
`docs/DEPLOY_WEB.md`).

### The `Host` check (#271)

Every request's `Host` header must name a host in `ALLOWED_HOSTS` (any
port), or it is `400 {"reason":"invalidHost"}` before CORS, the log or any
route sees it. The default, `localhost,127.0.0.1,[::1]`, is the developer's
own machine. The check exists because CORS cannot stop **DNS rebinding**: a
page on `evil.example` can point its own name at 127.0.0.1, and the browser
then treats `http://evil.example:8000` as the page's own origin and lets it
spend the server's Keton inferences (`/v1/classify`) or website fetches
(`/v1/website/fetch`) with no cross-origin check at all. The request still says `Host: evil.example`.

- **Phones on the LAN (#99):** add the machine's LAN address, exactly as the
  phone's `KETOCLUB_BACKEND_URL` spells it (`192.168.1.20`). The Android
  emulator reaches the host as `10.0.2.2`; add that when using it.
- **A hosted deploy (#171):** set it to the public host name
  (`api.example.com`), or a pattern for its subdomains
  (`*.preview.example.com`); behind a reverse proxy, the name the proxy
  forwards in `Host`. `*` alone turns the check off; do not use it on a
  machine a browser can reach.

### Security headers and the per-address limit (D52)

Every reply, from any route or refusal (the `invalidHost` 400 and the
docs pages included), carries `X-Content-Type-Options: nosniff`,
`Strict-Transport-Security: max-age=31536000`, `X-Frame-Options: DENY`,
`Referrer-Policy: no-referrer` and `Content-Security-Policy: default-src
'none'; frame-ancestors 'none'` (`app/services/security_headers.py`, the
outermost middleware). That policy also stops a browser from running
FastAPI's `/docs` page; read `/openapi.json` instead.

Every request also spends one hit of one of its network address's two
buckets (D59), beside the per-install buckets: a light read
`IP_LIGHT_RATE_LIMIT_PER_MINUTE` (600) in any 60 s, every other request
`IP_RATE_LIMIT_PER_MINUTE` (120). Over either, `429
{"reason":"rateLimited"}` with CORS headers, before any route runs
(`app/services/ip_rate_limit.py`). A preflight spends nothing. The light
reads are the map's tiles and clusters, one restaurant (`GET
/v1/restaurants/…`), a stored menu (`GET /v1/menus/…`), a scan's status, `GET
/v1/me`, `GET /v1/suggestions` and `/mine`, the health check and the
schema and docs pages; the heavy ones are `GET /v1/restaurants?bbox=` (up to
297 store reads, #763), the analyses (`/v1/classify`,
`/v1/text-menu`), `/v1/scan`, the website routes, the street search,
every write (`POST /v1/menus`, `POST /v1/reports`, `POST
/v1/suggestions`, `PUT` and `DELETE /v1/me`), every operator route under
`/v1/admin` (reads too: each is a try at `ADMIN_TOKEN`), and any request
no route answers. Each route's bucket is
written down once, in `ROUTE_BUCKETS`; `tests/test_security_hardening.py`
fails when a route is missing from it, so **a new route needs an entry
there**, light only if it is a cheap `GET`. The address is read by `app/services/client_ip.py`: the
`X-Forwarded-For` entry at `FORWARDED_FOR_CLIENT_POSITION` from the right
(a client may write entries in front; each proxy appends what it saw), else
the socket peer; an IPv6 address counts by its /64. It is kept only as a
digest under a key made at startup, in memory, for at most a minute, and is
never logged or stored (uvicorn's own access line shows `-` in its place). **Unverified on a real Cloud Run service:** that
Cloud Run's front end appends the client's address as the last entry is
what others report, not a documented contract. On the first deployment,
send `curl -H 'X-Forwarded-For: 192.0.2.1' <url>/v1/nowhere` 121 times (an
unknown path spends the heavy bucket, 120) and check that a request
without the header to `/v1/nowhere` is then refused too (your own address
was counted, not `192.0.2.1`).

`/v1/admin/*` takes an `ADMIN_TOKEN` of at least 32 characters (the server
refuses to start with a shorter one, without quoting it). Five wrong tokens
from one address within 15 minutes block that address from every
`/v1/admin/*` route for 15 minutes, the right token included (429), and the
block writes one warning, `ketoclub.admin admin blocked: a client was blocked
from /v1/admin for 15 minutes after 5 wrong tokens`, with no address or
token; the owner's alert matches its words `admin blocked`
(`app/services/admin_guard.py`, `ALERT_ADMIN_BLOCK_TEXT` in
`deploy/cloud-run/config.sh`).

### The log and unexpected errors

Every `ketoclub.*` logger prints through one stream handler on the
`ketoclub` parent, at INFO, installed by `create_app` (`app/logs.py`, #467):
uvicorn configures only its own loggers, so a module logger with no handler
of its own was silently dropped. Lines read `<time> <logger> <message>`, for
example `ketoclub.request request request_id=… method=GET route=/v1/health
status=200 latency_ms=1.2` or `ketoclub.classify classify engine=rules
reason=timeout`.

An exception no route handles is `500 {"reason":"internalError"}`, answered
inside CORS so a browser sees the status rather than a CORS failure (#270),
and logged as `ketoclub.errors unhandled error type=<ExceptionType>`: the
type only, since a message can quote request content.

## The container image (#171, #540)

`backend/Dockerfile` builds the backend into one host-neutral Linux image,
from `python:3.12-slim-bookworm` pinned by digest (`uv` itself is installed
with its hashes checked):
the locked runtime dependencies (`uv sync --locked --no-dev`; no dev group,
no `uv`, and the build fails if `torch` or `transformers` is there),
Tesseract 5 (`TESSERACT_CMD=tesseract`, D33) with the `tessdata_best`
models for Hebrew and English and no others (#571: each added with `ADD
--checksum` from the pinned commit, refused unless its sha256 is the pin in
`app/reading/tessdata.py`, into `/srv/tessdata_best`, the folder the server
reads when `TESSDATA_DIR` is empty; a dpkg filter keeps Debian's
`tessdata_fast` and `osd` files out), and
`app/`, run by one uvicorn worker on `$PORT` (8080 by default) as uid 10001,
not root. The context is `backend/`, and `backend/.dockerignore` is an
allow-list: only `pyproject.toml`, `uv.lock`, `app/` and
`tools/fetch_model_bundle.py` enter it, so no `.env`, database, `data/`,
`bundle/` or `.venv/` can reach a layer. `GEMINI_API_KEY` is not read by
anything (D32); the image builds and runs without it.

### Building it

With no bundle (Keton off, `CLASSIFIER_ENGINE=off`, exactly today's
backend):

```bash
docker build -t ketoclub-backend backend
```

With the pinned Keton bundle, fetched and verified by the build itself:

```bash
export MODEL_BUNDLE_TOKEN=<a read token>      # or read -r -s MODEL_BUNDLE_TOKEN
docker build -t ketoclub-backend \
  --build-arg MODEL_BUNDLE_URL=https://huggingface.co/<account>/keton/resolve/keton-0.5.1 \
  --build-arg MODEL_BUNDLE_VERSION=0.5.1 \
  --build-arg MODEL_BUNDLE_SHA256=<the pin, as in .env.example> \
  --secret id=model_bundle_token,env=MODEL_BUNDLE_TOKEN \
  backend
```

(`deploy/cloud-run/build_image.sh` runs this with the pin in
`deploy/cloud-run/config.sh`.) The bundle stage runs
`tools/fetch_model_bundle.py` (#520) with those three arguments and a fixed
path, `/srv/bundle/keton`:

| Input | Default | What it does |
|---|---|---|
| `MODEL_BUNDLE_URL` (argument) | empty | Empty: no bundle, and the step does nothing. Set: the https address the three files are fetched under |
| `MODEL_BUNDLE_VERSION`, `MODEL_BUNDLE_SHA256` (arguments) | empty | The pin (#520): the card's version and its sha256. The bundle is refused unless all three files match |
| `model_bundle_token` (secret) | none | The Hugging Face read token for the private repository. A build secret, mounted for that one step only: never an argument, so it is in no layer, no history and no image setting (the image check greps all three for it) |
| `model_bundle_ca` (secret) | none | A CA certificate to trust for the bundle's host instead of the public ones: for a private mirror, and for the image check's local server |

Anything but a verified bundle stops the build: a wrong pin, a cut-short or
altered file, a refused token, an unreachable host. The last line names what
was expected and what was found, for example:

```
checksumMismatch: model.onnx does not match the checksum in its card (expected sha256 <the card's>, actual <the download's>)
error: no verified Keton bundle, so no image: expected keton-0.5.1 with model_card.json sha256 <the pin>; the line above says what was found
```

With a bundle the image also sets `MODEL_BUNDLE_PATH=/srv/bundle/keton`,
`MODEL_BUNDLE_VERSION`, `MODEL_BUNDLE_SHA256` (the server verifies the
bundle again at startup) and `CLASSIFIER_ENGINE=keton`; without one they
are empty and `off`. A deployment's own environment overrides any of them.
A running container never downloads weights: the bundle is in the image.

**Layers and the cache.** The fetch runs in a stage of its own that copies
only the files the tool imports (`tests/test_image_files.py` checks the
list is whole), and the image takes the bundle as its own layer before the
dependencies and `app/`. So a change to `app/` rebuilds only `app/`'s two
layers: the bundle is neither downloaded nor uploaded again. A change to the
pin fetches it again. Docker's build cache also keeps each verified version
(`/var/cache/keton`, a cache mount, never in the image), so even a rebuild
of the fetch step, after `uv.lock` or `config.py` changed, verifies the
cached copy and downloads nothing. A release or a rollback (#538) is a new
pin, so a rebuild and a redeploy.

### Running it

```bash
docker run --rm -p 8080:8080 ketoclub-backend
curl -sS localhost:8080/v1/health
# {"status":"ok","version":"0.1.0","model_configured":true,"model_version":"0.5.1"}
```

The settings are the backend's own ("Configuration" below), given as
`-e NAME=value`. Behind a public name set `ALLOWED_HOSTS` to it (#271).
The SQLite file is `/tmp/ketoclub.db` (`DATABASE_URL`), inside the
container: it is gone when the container is, so a hosted deploy uses
Firestore (`STORE_BACKEND=firestore`, D47) or mounts a volume there.

The image's `HEALTHCHECK` runs `python -m app.healthcheck`: one `GET
/v1/health` on `127.0.0.1:$PORT` with a `Host` that `ALLOWED_HOSTS` admits,
healthy on 200 with `"status":"ok"` (`docker inspect` shows the last
replies). It allows two minutes for the bundle to be verified and loaded.
Cloud Run ignores a Dockerfile `HEALTHCHECK` and probes the port.

### Checking it, and its size

```bash
backend/tools/check_image_build.sh
```

builds and runs the image against a stand-in Keton bundle (a few kilobytes,
`tests/keton_bundle.py`) served over https from 127.0.0.1, behind a token:
no bundle; then a wrong pin, a cut-short graph, no token and an unreachable
host, each of which must fail naming the digests; then the right pin; then an
application change, which must reuse every layer but `app/`'s and download
nothing. Both images run with no network at all, and must answer
`/v1/health` with Keton off and on. It also checks the user, the models
(with `TESSDATA_DIR` empty the server reads `/srv/tessdata_best`, whose two
files match the pins, Tesseract reads Hebrew and English from it, and no
other `.traineddata` is in the image), that neither `torch`, `transformers` nor `uv` is in the image,
that the token is in no file, history or setting, and the size budget. It
needs Docker, `uv`, `openssl` and `python3`; CI runs it on every pull request
as "Backend image (Docker)".

**Size budget**, measured by that check in CI on 2026-12-16 (linux/amd64):

| Image | Uncompressed | Compressed | Ceiling the check enforces |
|---|---|---|---|
| No bundle, measured | 555 MiB (581,980,160 bytes) | 190 MiB (199,491,854 bytes) | 600 MiB, 210 MiB (`IMAGE_BUDGET_MIB`, `IMAGE_BUDGET_COMPRESSED_MIB`) |
| No bundle, before #571 (Debian's `tessdata_fast` and `osd` in place of `tessdata_best`) | 551 MiB (578,306,048 bytes) | 181 MiB (190,349,989 bytes) | 600 MiB, 200 MiB |
| With `keton-0.5.1`, **estimate** (the image above plus the bundle's own 597,525,643 bytes, 526,676,896 gzipped) | about 1,125 MiB | about 692 MiB | none: no build here holds the real bundle |

The `tessdata_best` pair adds 18.2 MiB (15.2 MiB gzipped); leaving out
Debian's own model files takes back about 15 MiB, so #571 cost 3.5 MiB
uncompressed and 8.7 MiB compressed (the best models compress less). The
compressed ceiling moved from 200 to 210 MiB to keep about a tenth for
growth.

Uncompressed is every file of the image's file system; compressed is the
saved image through gzip, about what a registry stores. #537's budget (at
most 400 MiB and 150 MiB without the bundle, 1,000 and 650 with it,
`docs/KETON_HOSTING_FIT.md`) was an estimate from parts made before the
image held Firestore's client libraries (`firebase-admin`,
`google-cloud-firestore` and `grpcio`, D47) and Tesseract (D33), and before
dependencies were compiled to bytecode for faster cold starts; the check's
ceilings are the measured sizes plus about a tenth, until the owner sets the
budget. Artifact Registry stores 0.5 GB a month free, so an image with the
bundle costs a few cents a month over it (two kept images share every layer
but `app/`'s when the pin is the same; **estimate**).

## Hosting on Google Cloud Run (#666)

Not deployed anywhere yet. Cloud Run with Firestore in me-west1 is where
hosting starts (`docs/BUSINESS_PLAN.md`, the owner's decisions of
2026-12-13), and `docs/DEPLOY_CLOUD_RUN.md` is the step-by-step guide (from
Cloud Shell). `deploy/cloud-run/` holds its scripts and cost cap: at most
one instance, a monthly budget with alerts, and a kill switch that closes
the service when the budget is reached; `deploy/cloud-run/build_image.sh`
builds the image above. It changes no setting default: the deployment sets
the variables in "Configuration" below.

## Configuration

Copy `.env.example` to `.env` and fill in values; every variable has a safe
default. Keton's text analysis needs `CLASSIFIER_ENGINE=keton` and a bundle
at `MODEL_BUNDLE_PATH`; without them every text menu is the rule engine's.
A name in `.env` that no setting reads (one an older release read, or a
typo) is ignored at startup with one `ketoclub.config` warning naming it,
never its value; a misspelt setting therefore keeps its default, so read
that warning after editing `.env`.
`ADMIN_TOKEN` guards the operator routes `/v1/admin/*` (#539);
unset, they answer 503, and set it must be at least 32 characters (D52). `PREDICTION_LOG_ENABLED` turns on Keton's
prediction log (#535, D47), and `STORE_BACKEND` picks where everything is
kept (D47).
The bundle is pinned by `MODEL_BUNDLE_VERSION` and `MODEL_BUNDLE_SHA256` and
fetched from a private Hugging Face repository with `MODEL_BUNDLE_URL` and
`MODEL_BUNDLE_TOKEN` (#520, "Publishing a bundle"). See `.env.example` for
the full list with defaults and descriptions.

| Variable | Default | Meaning |
|---|---|---|
| `MODEL_BUNDLE_PATH` | unset | A local folder holding the Keton bundle (`model.onnx`, `tokenizer.json`, `model_card.json`). Unset → nothing is loaded and `onnxruntime` is never imported; a bundle that fails to load is logged once and is `notConfigured` (#522) |
| `MODEL_BUNDLE_VERSION` | unset | The pinned card `version` (e.g. `0.5.1`, the serving bundle); the bundle is `keton-<version>`. Set with `MODEL_BUNDLE_SHA256`; both unset → no pin and nothing is hashed (#520) |
| `MODEL_BUNDLE_SHA256` | unset | The sha256 of the bundle's `model_card.json`, which records the other two members' digests. Set → the bundle is verified at startup before it loads, off the event loop; a mismatch is logged once without a path and is `notConfigured` (#520) |
| `MODEL_BUNDLE_URL` | unset | The https address `tools/fetch_model_bundle.py` fetches the three files under (`<url>/<file>`). No default; never read by the server; refused without the pin or without https. The bundle's address is `https://huggingface.co/<account>/keton/resolve/keton-<version>` (a private repository, one tag per version); rollback points it at the previous tag (#520) |
| `MODEL_BUNDLE_TOKEN` | unset | A Hugging Face read token for the private bundle repository. Read only by `tools/fetch_model_bundle.py`, never by the server. Sent as `Authorization: Bearer <token>` only to the origin of `MODEL_BUNDLE_URL`, never across a redirect to another host; never logged, printed or in a repr. Unset → no header is sent, and the private repository answers 401 or 404 (#520) |
| `MODEL_BATCH_SIZE` | `1` | Most dishes in one ONNX Runtime run. One dish a run was the fastest and leanest on the CPU (#532; "Keton's latency and memory budget") |
| `MODEL_THREADS` | `1` | ONNX Runtime's intra-op thread count (`0` lets it use every core). 1 suits a one-vCPU host; on a bigger one set it to the cores Keton may use (#532) |
| `CLASSIFIER_ENGINE` | `off` | `off` or `keton`; any other value fails at startup. `keton` analyses a text menu from a source listed in `KETON_SOURCES` with the analysis cache, Keton, then the rule engine; an unlisted source, or `keton` with no bundle loaded, is the rules stamped `notConfigured`. `off` is the kill switch (#536): every text menu is the rule engine stamped `notConfigured`, and no bundle is loaded at startup, even with `MODEL_BUNDLE_PATH` set, so `/v1/health` reports `model_configured: false`. A change takes effect on restart |
| `KETON_SOURCES` | `wolt,tenbis,scan,website` | The menu sources Keton answers when `CLASSIFIER_ENGINE=keton`: comma-separated source names (`wolt`, `tenbis`, `tabit`, `ontopo`, `scan`, `website`). Spaces are ignored, a repeat counts once, an empty value lists none, and an unknown name fails at startup naming it. A source not listed gets the rule engine stamped `notConfigured`. A pasted menu is `scan`, and so is a scanned menu analysed again through `/v1/classify`. The default is every source with a converter, the owner's decision on #504 (2026-12-03: "Keton answers everything for now; we will make more model versions"); `tabit` and `ontopo` have none, so listing them changes nothing until they do. `/v1/scan` and website PDFs never reach Keton whatever it says. A change takes effect on restart (#536) |
| `MODEL_MAX_CONCURRENT_INFERENCES` | `1` | How many Keton inferences run at once across the server; further requests wait their turn, until `KETON_DEADLINE_SECONDS`. On one CPU a second slot answered no more menus a minute and delayed the first answer; on more cores raise `MODEL_THREADS` first (#552; "Keton's latency and memory budget") |
| `KETON_DEADLINE_SECONDS` | `45` | At least 1. The latest a Keton inference may start, from the start of the request's Keton step. A request still waiting for a slot then answers 200 with the rule engine stamped `timeout`: not cached, counted as `queue_timeout`. A running inference is never interrupted, so the latest answer is this plus one menu's run: with a 110-dish menu on the 1-vCPU estimate (40 s) and a 15 s cold start, about 100 s, under the app's 120 s (#552, D59) |
| `KETON_MAX_DISHES` | `110` | At least 1. The most dishes of one menu Keton reads: the first this many, in menu order; the rest take the rule engine's verdict inside the Keton analysis and are counted as `over_max_dishes`. A 110-dish menu runs about 40 s on the 1-vCPU estimate, inside the deadline; 86% of 728 Wolt menus have no more (#552; raised from 100 by D59, measured on a desktop: measure it again on Cloud Run, `docs/DEPLOY_CLOUD_RUN.md` step 11) |
| `KETON_BACKGROUND_TAIL` | `true` | The second pass (D38). On, a Keton answer that left dishes past `KETON_MAX_DISHES` to the rule engine carries an `improvement` ticket of `kind: "dishes"`, and a background job judges those dishes with Keton in idle inference slots, writes the whole analysis to the analysis cache under the first answer's key and answers on `GET /v1/scan/improvements/{id}`. A job holds no install id. Off, every route answers as before, with no ticket. Runs only when `CLASSIFIER_ENGINE=keton` |
| `KETON_TAIL_MAX_QUEUE` | `20` | At least 0. Most second-pass jobs waiting at once; past it the answer carries no ticket and keeps its rules verdicts. Two opens of one menu share one job. Each job holds one menu, so 20 hold at most about 15 MiB |
| `KETON_TAIL_JOB_TIMEOUT_SECONDS` | `1800` | The longest one second-pass job may run before it is counted `failed`; the first answer stays |
| `KETON_TAIL_RESULT_TTL_SECONDS` | `3600` | How long a finished second-pass job's status is kept for the app to read; the cache keeps the analysis itself for its own TTL |
| `KETON_RATE_LIMIT_PER_MINUTE`, `KETON_RATE_LIMIT_PER_DAY` | `3`, `180` | Per install id, Keton's own bucket: spent only just before a Keton inference, never on a cache hit or a rules result (#527). Empty → the rules stamped `rateLimited` on every route, never a 429 (#557). 3 a minute is what one 1-vCPU instance answers within the deadline; 180 a day is an hour of that, so one install cannot hold the one instance all day (#552) |
| `FACTS_ENGINE` | `off` | `model` lets `POST /v1/facts` ask a paid model (D64); `off` answers 503 `notConfigured` and sends nothing. See "Dish facts" |
| `FACTS_MODEL` | unset | A `name` in `app/facts_model/prices.json`; required with `FACTS_ENGINE=model`, and an unknown one stops the server at startup. Its key is read from the environment variable the table names, never from `.env` |
| `FACTS_MONTHLY_BUDGET_USD` | `10.00` | The most the model may cost in a UTC calendar month, for everyone together, kept in the store. Spent → 503 `budgetSpent`; cached menus still answer |
| `FACTS_RATE_LIMIT_PER_MINUTE`, `FACTS_RATE_LIMIT_PER_DAY` | `3`, `30` | Per install id, menus the model is asked about; a cached menu spends nothing. Empty → 429 `rateLimited` |
| `FACTS_CACHE_TTL_SECONDS` | `7776000` | How long a menu's facts are kept (90 days) |
| `FACTS_BATCH_DISHES`, `FACTS_MAX_DISHES` | `25`, `300` | Dishes in one request, and the most of one menu that is read; the rest are `unread` |
| `FACTS_MAX_OUTPUT_TOKENS` | `16000` | One request's output cap, thinking included; all of it is held from the budget while the request runs |
| `FACTS_DEADLINE_SECONDS` | `100` | The longest one `POST /v1/facts` may take |
| `FACTS_MAX_CONCURRENT_REQUESTS` | `6` | Requests to the model at once, across the server |
| `PREDICTION_LOG_ENABLED` | `false` | `true`, with `CLASSIFIER_ENGINE=keton`, writes one document per fresh Keton answer to the store's `predictions` (#535, D47). Replaces `MONGODB_URI` |
| `PREDICTION_LOG_RETENTION_DAYS` | `90` | Days a prediction document is kept (`expires_at`); Firestore's TTL policy or the SQL purge deletes it after |
| `PREDICTION_LOG_TIMEOUT_SECONDS` | `5` | Longest one write may take; past it the document is dropped and counted as failed |
| `PREDICTION_LOG_WAIT_SECONDS` | `1` | Longest an answer waits for its document to be written (#772); `0` never waits, which loses documents on a host that stops the CPU between requests |
| `PREDICTION_LOG_SKIP_SOURCES` | unset | Sources whose predictions are not logged, comma-separated as `KETON_SOURCES`; unset logs every source, `scan` included |
| `STORE_BACKEND` | `sql` | `sql` (SQLAlchemy over `DATABASE_URL`) or `firestore` (D47); see "The store" |
| `FIRESTORE_PROJECT` | unset | The Google Cloud project holding the Firestore database; unset → the client library's default (the service's project on Cloud Run) |
| `FIRESTORE_DATABASE` | `(default)` | The Firestore database id |
| `FIRESTORE_TIMEOUT_SECONDS` | `10` | Bound on each Firestore call, a transaction's retries included |
| `ADMIN_TOKEN` | unset | Bearer token for the operator routes `/v1/admin/*` (#539). Unset or blank → 503 `notConfigured` to everyone. Set, at least 32 characters, or the server refuses to start (D52); 5 wrong tokens from one address in 15 minutes block it for 15 minutes (429) |
| `IP_LIGHT_RATE_LIMIT_PER_MINUTE` | `600` | Light reads per network address in any 60 s (D59): the map's tiles and clusters, restaurants, stored menus, a scan's status, `GET /v1/me`, the health check and the other cheap `GET`s (`ROUTE_BUCKETS` in `app/services/ip_rate_limit.py`), beside the per-install buckets; over it → 429 `rateLimited`. In memory, as a keyed digest, for at most a minute |
| `IP_RATE_LIMIT_PER_MINUTE` | `120` | Every other request per network address in any 60 s (D52, D59): analyses, scans, website reads, the street search, every write, the operator's `/v1/admin` routes, and any request no route answers; over it → 429 `rateLimited`. In memory, as a keyed digest, for at most a minute |
| `FORWARDED_FOR_CLIENT_POSITION` | `1` | Which `X-Forwarded-For` entry, from the right, is the client's address: `1` Cloud Run, `2` behind an external load balancer, `0` never read the header (no proxy in front). Unverified on real Cloud Run; see "Security headers and the per-address limit" |
| `SCAN_MAX_PAGES` | `6` | Most pages one `/v1/scan` request may carry (#334, D35); more is 422. Was `VISION_MAX_IMAGES`, still read with a warning. Keep equal to the app's `maxScanPages` |
| `SCAN_MAX_PAGE_BYTES` | `3145728` | Largest scan page once decoded, in bytes (3 MiB, D35); over is 413 `tooLarge`. Six such pages are a 24 MiB body, under Cloud Run's 32 MiB. Was `VISION_MAX_IMAGE_BYTES`, still read with a warning. Keep equal to the app's `maxScanPageBytes` |
| `TESSERACT_CMD` | empty | Tesseract 5's executable (a path, or a name on `PATH`), which reads photographs and PDF pages with no text (#506). Empty or not found → such a page is not read, and a scan of only those is 503 `notConfigured`; PDFs with text are still read. See "Installing Tesseract" |
| `TESSDATA_DIR` | empty | The folder holding Tesseract's `heb` and `eng` models. Empty → the `tessdata_best` pair (#571, the owner's decision of 2026-12-16) in `backend/tessdata_best/`, which `tools/fetch_tessdata.py` fills and the image holds as `/srv/tessdata_best`; if that folder lacks either file, the models Tesseract was installed with, logged once at startup. See "Which models" |
| `OCR_PAGE_TIMEOUT_SECONDS` | `30` | Longest one page may take in Tesseract; a page past it adds nothing and the scan answers with the rest. With `tessdata_best` the slowest page measured took 19 s on a quiet desktop core, so on a slower or shared core use `60` (#571) |
| `SCAN_MAX_CONCURRENT_READS` | `1` | Scans read at once across the server; another waits its turn |
| `SCAN_MAX_WAITING` | `2` | Scans that may wait for their turn; one more is 503 `busy` (#769). Each holds its pages, at most 18 MiB |
| `SCAN_MAX_WAIT_SECONDS` | `30` | Longest a scan waits for its turn; past it 503 `busy` (#764) |
| `SCAN_DEADLINE_SECONDS` | `75` | One scan's time, its wait included; the read then stops and answers with what it has read (#764). The app waits 120 s, and Keton comes after the read |
| `SCAN_PHOTO_READER` | `tesseract` | `tesseract` or `surya` (#561, D36). `surya` reads each readable photograph again in the background and offers the better reading through `GET /v1/scan/improvements/{id}`; see "Surya reads the photographs again". Off by default: no free place is shown to read a page within 10 minutes (#562, `docs/SURYA_HOSTING.md`); the licence was accepted on 2026-12-08 (#563) |
| `SURYA_SERVER_URL` | empty | The llama-server serving Surya 2.5 (http or https). Required with `surya`: the server refuses to start without it (#564) |
| `SURYA_PAGE_TIMEOUT_SECONDS` | `600` | Longest Surya may take on one page, both attempts together; past it Tesseract reads the page in Surya's place and it counts as not improved |
| `SCAN_IMPROVE_WORKERS`, `SCAN_IMPROVE_MAX_QUEUE` | `1`, `5` | Background jobs run at once, and jobs waiting (each holds its pages); a full queue answers a scan with no `improvement` |
| `SCAN_IMPROVE_JOB_TIMEOUT_SECONDS` | `3600` | A job past it stops at its next page and ends `failed`; the app keeps the first reading |
| `SCAN_IMPROVE_RESULT_TTL_SECONDS` | `86400` | How long a finished job's result is kept (in memory) |
| `SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE` | `30` | Per install id, polls of the status route; the app polls 3 a minute |
| `SCAN_WORD_FIX` | `false` | Fix misread Hebrew food words with the lexicon (#570), in Tesseract's words and, with `surya`, in Surya's lines. 1 to 2 points on photographs (`docs/OCR_RESEARCH.md`) |
| `RATE_LIMIT_PER_MINUTE`, `RATE_LIMIT_PER_DAY` | `5`, `40` | Per install id on `POST /v1/menus`, in memory |
| `MENU_STORE_ENABLED` | `true` | `false` → the menu store's router is not mounted and both `/v1/menus` routes answer 404 (#310) |
| `MENU_STORE_MAX_BODY_BYTES` | `1048576` | Largest `POST /v1/menus` body (1 MiB); over it → 413 `payloadTooLarge` |
| `MENU_STORE_WRITES_PER_HOUR`, `MENU_STORE_WRITES_PER_DAY` | `500`, `3300` | At least 1. The server-wide cap on menu-store writes, every client and install id together (D56, #705): uploads to `POST /v1/menus` and the copy `/v1/website-menu` keeps, in any hour and any day (sliding). Past either: an upload is 429 `storeRateLimited` and a website read is not stored. Sized to Firestore's free 20,000 writes a day: 4 to 6 an upload, so 3,300 uploads are at most 19,800 writes (D60). At 80% of either, one warning line, `menus store writes near cap`. In memory; the seed is not counted |
| `RESTAURANTS_ENABLED` | `true` | `false` → both `/v1/restaurants` routes are not mounted and answer 404 (#652) |
| `RESTAURANTS_RATE_LIMIT_PER_MINUTE` | `60` | Area and restaurant reads per install id in any 60 s, both routes together; no daily cap |
| `MAP_TILES_RATE_LIMIT_PER_MINUTE` | `240` | Tile and cluster reads per install id in any 60 s, both routes together (D47) |
| `MAP_TILES_CACHE_SECONDS` | `600` | How long one instance keeps a cell's answer in memory; `0` keeps nothing (D47) |
| `CONFIRMATIONS_ENABLED` | `true` | `false` → both `/v1/confirmations` routes are not mounted and answer 404 (#656) |
| `CONFIRMATIONS_RATE_LIMIT_PER_MINUTE`, `CONFIRMATIONS_RATE_LIMIT_PER_DAY` | `10`, `60` | Dish confirmations per install id (D54) |
| `CONFIRMATIONS_READ_RATE_LIMIT_PER_MINUTE` | `60` | Confirmation-count reads per install id in any 60 s; no daily cap (D54) |
| `ANALYSIS_CACHE_TTL_SECONDS` | `604800` | The D25 analysis cache's TTL (7 days, #333) |
| `RULES_RATE_LIMIT_PER_MINUTE`, `RULES_RATE_LIMIT_PER_DAY` | `20`, `400` | Per install id, answers of the rule engine (#761): every analysis with `CLASSIFIER_ENGINE=off`, else those Keton could not give. Empty → 429 `rateLimited`, and the app's own rule engine answers |
| `CLASSIFY_MAX_DISHES` | `2000` | Most dishes a menu may hold to be analysed (#761); more → 413 `tooLarge`. Pasted and website menus are cut at 1,000 before |
| `CLASSIFY_MAX_BODY_BYTES` | `786432` | Largest `POST /v1/classify` body (768 KiB); over it → 413 `payloadTooLarge` |
| `TEXT_MENU_MAX_BODY_BYTES` | `1310720` | Largest `POST /v1/text-menu` body (1.25 MiB); over it → 413 `payloadTooLarge` (#689) |
| `QUERY_MAX_BODY_BYTES` | `65536` | Largest body (64 KiB) of `POST /v1/places/search`, `/v1/website/fetch`, `/v1/website-menu` and `/v1/confirmations`, and of `PUT /v1/me` (read only after its token is checked); over it → 413 `payloadTooLarge` (#689) |
| `PLACE_SEARCH_ENABLED` | `true` | `false` → `POST /v1/places/search` is not mounted and answers 404 (#449) |
| `GEOCODER_BASE_URL` | `https://photon.komoot.io` | Photon host for the street search; never taken from a request |
| `GEOCODER_USER_AGENT` | `KetoClub/1.0 (+https://github.com/NoaMcDa/KetoClub; place search)` | Sent on every geocoder request |
| `PLACE_SEARCH_RATE_LIMIT_PER_MINUTE` | `20` | Street searches per install id in any 60 s; no daily cap |
| `WEBSITE_USER_AGENT` | `KetoClubBot/1.0 (+https://github.com/NoaMcDa/KetoClub; menu reader)` | Sent on every website fetch; names the fetcher and a contact URL (D19) |
| `WEBSITE_MAX_HTML_BYTES`, `WEBSITE_MAX_PDF_BYTES` | `2097152`, `33554432` | Size caps for a fetched page and PDF (2 MiB, 32 MiB). A PDF is read on the server, within the reader's page caps, never uploaded at that size (D35); the app's `websiteMaxPdfBytes` is the same number |
| `WEBSITE_MAX_ROBOTS_BYTES`, `WEBSITE_ROBOTS_TTL_SECONDS` | `524288`, `3600` | How much of `robots.txt` is read, and how long it is cached per host |
| `WEBSITE_HOST_RATE_LIMIT_PER_MINUTE` | `6` | Website fetches per site across every install |
| `WEBSITE_RATE_LIMIT_PER_MINUTE` | `10` | Website fetches per install id |
| `WEBSITE_FETCH_DEADLINE_SECONDS` | `20` | One deadline for a whole website fetch: every hop, its `robots.txt` and every read (#269); past it → 504 `timeout` |
| `WEBSITE_PARSE_BUDGET_SECONDS` | `10` | How long reading one fetched page may take in its worker thread (#268); past it → 504 `timeout` |
| `ALLOWED_HOSTS` | `localhost,127.0.0.1,[::1]` | Host names (any port) a request's `Host` header may carry; anything else → 400 `invalidHost` (#271). Add the LAN address for phones (#99) and the public name on a hosted deploy (#171) |

## The gate

```bash
backend/check.sh
```

Runs exactly what the CI `backend` job runs: `uv sync --frozen`, `ruff
check`, `ruff format --check`, `mypy app` (strict), then `pytest
--cov=app --cov-fail-under=80`. It is a required check on every pull
request, independent of whether the PR touches `backend/` — see
`architecture.md` §18.5 for why a path-filtered required check is worse than
an always-green one.

## Tests

`uv run pytest` runs the suite over an in-memory SQLite database
(`sqlite:///:memory:`, `StaticPool`) with respx blocking any real network
call — no test in this suite ever reaches the network
(`architecture.md` constraint 12). `tests/test_golden_*.py` replay the 14
golden documents the Dart exporter wrote (D25) and are part of the same run;
see "Keeping the port honest" above for regenerating them.

## Manual end-to-end check

Every automated test above mocks the network and runs Keton over a
stand-in bundle. This is the one way to confirm the
whole path really works, from a machine that has a real network: linked from
`README.md` and `HANDOFF.md` as *the* place this check lives, so it is written
once.

1. **Set up Keton.** `cp .env.example .env` (if not already done), fetch
   the pinned bundle (`tools/fetch_model_bundle.py`, "Publishing a bundle")
   and set `CLASSIFIER_ENGINE=keton` and `MODEL_BUNDLE_PATH`.
2. **Start the backend.**
   ```bash
   cd backend
   uv sync
   uv run uvicorn app.main:app --reload --port 8000
   ```
3. **Health check.**
   ```bash
   curl -sS localhost:8000/v1/health
   # {"status":"ok","version":"0.1.0","model_configured":true,"model_version":"0.4"}
   ```
   `model_configured` must read `true` and `model_version` the card's
   version — if not, the bundle was not loaded (the `ketoclub.model` warning
   says why; check `.env` is in `backend/`, not the repository root).
4. **The D25 routes:**
   ```bash
   ID=0123456789abcdef0123456789abcdef
   curl -sS localhost:8000/v1/text-menu \
     -H 'Content-Type: application/json' -H "X-KetoClub-Install-Id: $ID" \
     -d '{"text": "Steak\nPasta carbonara", "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []}}' \
     | head -c 600
   ```
   The answer is `{menu, analysis}` with Keton's `model` engine (a repeat
   is an analysis-cache hit: no inference, no bucket). `POST /v1/scan`
   reads a PDF with a text layer with no further setup, and a photograph
   once `TESSERACT_CMD` is set (see "Installing Tesseract").
6. **The Flutter app, end to end:**
   ```bash
   flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000
   ```
   Paste a menu's text, or a restaurant's own website address, on the Scan
   tab. The menu is classified with the engine chip showing Keton — with no
   key entered anywhere in the app, because there is none. Run the same on
   a phone with the machine's LAN address (see "Running locally"), and the
   Recent tab lists the menu.
7. **The unreachable-backend path.** Stop the `uvicorn` process (Ctrl-C) and
   retry the same paste in the still-running Flutter app: the fetch fails with
   "KetoClub's server could not be reached, so the menu could not be read.",
   and a fresh classification attempt falls back to the rule engine with the
   `backendUnreachable` reason shown on the engine chip — never a bare "no
   internet" message, per `architecture.md` constraint 10.

It is written here, once, for whoever next runs it.
