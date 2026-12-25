# The backend (`backend/`)

Read `/CLAUDE.md` first. `backend/README.md` describes every route, limit and setting.
The gate is `backend/check.sh`. No test reaches the network: respx blocks it.

## A new route

- It takes `reject_authorization`, or `require_user` when it needs an account
  (`app/accounts/dependencies.py`), or `require_admin` for the owner's routes.
  `tests/test_accounts.py` walks every router and holds the list of those that
  read the `Authorization` header (D50, D62, D63).
- It needs an entry in `ROUTE_BUCKETS` (`app/services/ip_rate_limit.py`), or
  `tests/test_security_hardening.py` fails. "Light" is only for a cheap public
  `GET` (D59).
- A write that strangers can make also takes App Check, and spends the store's
  write cap with `anonymous=True`. It gets no limit of its own (D74).
- Heavy work leaves the event loop: the rule engine, PDF reading and Tesseract
  run in worker threads or processes, with a limit on how much and how long
  (#760, #761).
- Failures use the reasons that the app already knows. A new reason needs a place
  in the app's `switch`es too (`lib/CLAUDE.md`).

## Storing

- A route or service that stores, caches or counts something goes through the
  store in `app/store/` (`app.state.store`), or through a repository made from it,
  as accounts, contributions and confirmations are. It opens no table and no
  Firestore client of its own (D47).
- Every behaviour of the store gets a case in `tests/test_store_contract.py`,
  which runs on SQL, on the stand-in in memory and, in CI, on the Firestore
  emulator.
- Only `app/store/firestore_documents.py` imports `google.cloud.firestore`, and
  only inside a call.
- A Firestore document holds at most 1 MiB. A big field is left out of the indexes
  in `deploy/cloud-run/firestore.indexes.json`, and a new query may need an index
  there.
- `restaurant_id` in `app/store/base.py` writes a place's id as `place_` and the
  encoded place id. Decode it. Never split it on `_`.
- A column added to an existing SQL table must allow null and have no default
  (`add_missing_columns`). There are no migrations.
- What a request writes spends the cap for the whole server first:
  `app.state.store_write_cap` (D56, D74). A fresh Keton answer asks
  `ClassifyContext.may_keep_answer()`.

## The shared menus

- `POST /v1/menus` checks the analysis it is sent and drops it. The row gets the
  server's own, from `own_analysis`: the cached one, or one run of Keton, or none
  (D55). A test that uploads a menu and expects an analysis uses the stand-in
  engine in `tests/server_engine.py`. Only the owner's seeding keeps the analysis
  it sends.
- An upload needs an account. One that would change what the map shows for a place
  waits for the owner, unless she marked its sender as trusted. The rule is
  decided once, inside the write, in `app/store/uploads.py` (D62).
- A Wolt or 10bis menu is refused (D39), and so is one in a language that no engine
  answers (D40).

## Privacy

- Only `POST /v1/confirmations` reads the install id, to count one install once,
  and it keeps one-way marks, never the id (D54, D74). A new key in that log is added to
  `RECORD_KEYS` and `prediction_record` (`app/services/prediction_log.py`) and to
  the privacy text in `architecture.md` section 11.
- A log line carries counts, statuses and type names. It never carries a dish's
  words, a restaurant's name, a job's id, or anything about the caller.

## Choosing the engine

`engine_plan` in `app/services/classify.py` is the one place that decides what
answers a menu. Do not add a second.

| Case | Answer |
|---|---|
| The menu's language is not served | 422, no engine runs (D40) |
| `CLASSIFIER_ENGINE=off` (the default) | the rules, stamped `notConfigured` |
| `keton`, with a bundle, and the source is in `KETON_SOURCES` | the analysis cache, then Keton, then the rules |
| `keton` otherwise | the rules, stamped `notConfigured` |

## The Python copy of the Dart rules

`app/keto` is a port, proven equal to the Dart code by the 9 golden documents in
`tests/fixtures/golden/` (D25). Change the Dart code first, then run the golden
steps in `/CLAUDE.md`. `app/keto` imports no web, HTTP or database code.

`app/website` is the only website reader (D73). `tests/test_website_pages.py`
holds its cases: a page in `tests/fixtures/website/pages/`, and what the reader
must answer in `readings.json` beside it, changed by hand. Its words are the
`website` section of `app/keto/vocabulary.json`. Edit them there, then run the
golden steps, which copy that section as it is.

Python must copy Dart's behaviour, not its own habits. The list is in the notes at
the top of the files in `app/keto`. The ones that cost time:

- `re.ASCII` for a Latin `\b`, and the `regex` module for `\p{}`.
- Lengths, the 300-character caps and the fingerprint count UTF-16 units.
- `dart_trim` and Dart's lowercasing, not `strip` and `lower`.
- `toStringAsFixed(1)` rounds a tie up, and `round()` rounds a half away from zero.
- `normalise` gives another answer when it runs twice. Keep it so.
- `jsonDecode` refuses NaN and Infinity.

## The other diets

`app/facts/` holds the rules, and here Python is the source of truth. Its tests
write `test/fixtures/diet/`, which the Dart port replays. The specification is
`docs/DIET_PROFILES.md`, whose table a test compares with the code. A change to the
rules, or to the list of diets or its order, raises `FIT_VERSION` here and
`MenuFit.version` in the app together.

`app/facts_model/` is the only folder that may name a model provider, and only the
files listed in `tests/test_no_gemini.py` may hold Google's addresses (D75). It is off
(`FACTS_ENGINE=off`), and it costs money when it is on: `/CLAUDE.md` says who
decides. Every request goes through `SpendCap` (`app/services/facts_budget.py`)
first. The model marked `reads_photos` in `prices.json` can copy photos (D107, off): its instructions,
`photo_prompt.md`, are the measured ones and a test pins them.

## Folders with rules of their own

`app/model/CLAUDE.md` is about Keton, and `app/reading/CLAUDE.md` about photos and
PDFs. `app/seed/` is a tool a person runs (`docs/SEED_FROM_WEBSITES.md`), and
nothing it reads from a website is committed.
