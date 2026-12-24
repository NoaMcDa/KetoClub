# The fact-extractor bake-off (D64)

A tool the owner runs on her own computer to measure which paid model reads
dish facts best and cheapest. It sends each menu's dishes to the models she
names, checks every answer against the fact schema
(`backend/app/facts/dish_facts.schema.json`), scores the answers against her
approved records and writes what each model cost and how long it took.

**No real request has been sent with this tool.** It was built and tested
against mocked HTTP only. Section 8 lists what that leaves unverified. Read
it before trusting a number.

The tool is not part of the server: no route, service or setting imports it,
the phone app knows nothing about it, and CI never calls a model. What it
measures is the server's, though: the instructions, the schema sent, the
request shapes, the reply reading and the prices are one package
(`backend/app/facts_model/`) that `POST /v1/facts` uses too
(`backend/README.md`, "Dish facts"), so the model it picks answers there as
it answered here. Setting `FACTS_MODEL` to the winner's `name` is what
choosing it means.

| What | Where |
|---|---|
| The command | `backend/tools/fact_bakeoff.py` |
| The logic | `backend/app/facts_bakeoff/` |
| The price table (the only place a price is written); its `google-cloud` entries (D75, D81) can be asked by the server only, so this tool skips them | `backend/app/facts_model/prices.json` |
| The instructions the models get | `backend/app/facts_model/prompt.md` |
| The price research the table came from | `docs/MODEL_COSTS.md` |
| The results (git-ignored) | `bakeoff_work/` in the folder you run from |

## 1. What it costs to try

It spends real money on your own API accounts. Four things keep that small:

- `--dry-run` sends nothing and prints every request it would make with an
  estimated cost. Run it first, always.
- `--max-usd` (default 2.00) is one limit for the whole run, all models
  together. Before each request the tool asks whether a deliberately high
  guess of that request (twice its estimated input, plus the whole output
  cap) still fits. If not, it stops and marks the rest "not sent".
- `--max-requests` (default 30) is the most requests one provider ever gets,
  over every run together and counting every retry. Each request takes a
  numbered slot, an empty file in `backend/bakeoff_work/request_slots/`,
  before it leaves; with every slot taken nothing is sent. A slot is never
  given back and `--out` does not move the folder. The number counts requests
  sent from this copy of the folder: another computer counts its own, and so
  does this one after the folder is deleted.
- A model whose key is not set is skipped. A model that fails three requests
  in a row is stopped (a wrong model id fails the same way every time).

The limit is checked against the price table, not against your bill. Set a
spending limit in each provider's console as well.

## 2. Before the first run

From the repository, once:

```bash
cd backend
uv sync
```

Put the keys in the environment of the terminal you run from. The tool reads
them from there only. It never prints a key, never writes one to a file and
strips them from any error text it shows. Do not put a key in a file inside
the repository.

| Model name (for `--models`) | Variable | Where the key comes from |
|---|---|---|
| `claude-haiku-5-5` | `ANTHROPIC_API_KEY` | Claude Console |
| `gpt-6-luna` | `OPENAI_API_KEY` | OpenAI platform |
| `gemini-3.1-flash-lite`, `gemini-3.5-flash-lite`, `gemini-helium` | `GEMINI_API_KEY` | Google AI Studio |
| `gemma-4-26b-cloudflare` | `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` | Cloudflare dashboard, Workers AI |
| `deepseek-flash` | `DEEPSEEK_API_KEY` | DeepSeek platform |

PowerShell (Windows), for this terminal window only:

```powershell
$env:ANTHROPIC_API_KEY = "paste the key here"
```

bash:

```bash
export ANTHROPIC_API_KEY="paste the key here"
```

You need only the keys of the models you name. Two labels in the table are
warnings, not names: `gemini-helium` is "quality ceiling only" (it is 15
times Haiku's price; run it to see how good the answers can get, not as a
candidate), and `deepseek-flash` is "optional; data stored in China".

Every model receives your dishes' text. Check each provider's data terms
before sending real menus. `docs/MODEL_COSTS.md` notes which free tiers use
prompts for training.

## 3. The input files

Both are JSONL: one JSON object on each line, UTF-8. Both are your data and
stay on your computer; keep them outside the repository or in `bakeoff_work/`.

**Dishes** (`--dishes`, required). Keton's dish input (`category`, `name`,
`description`, `options`) plus `id` (unique in the file) and `menu_id`. The
dishes that share a `menu_id` go to a model together, in the file's order.
An invented example:

```json
{"id": "m1-1", "menu_id": "m1", "category": "עיקריות", "name": "שניצל בצלחת", "description": "מוגש עם פירה וסלט", "options": [{"label": "תוספת", "required": true, "values": [{"name": "פירה", "paid": false}, {"name": "סלט ירוק", "paid": false}]}]}
{"id": "m1-2", "menu_id": "m1", "category": "Salads", "name": "Greek salad", "description": "Tomato, cucumber, olives, feta", "options": []}
{"id": "m2-1", "menu_id": "m2", "category": "שתיה", "name": "קולה זירו", "description": "", "options": []}
```

`required` and `paid` may be `true`, `false` or `null` (not known).

**Truth** (`--truth`, optional). One approved fact record per dish id. Every
record must be valid against the fact schema, or the tool stops before
sending anything and names the line and the rule. An invented example for
the second dish above:

```json
{"id": "m1-2", "facts": {"item_type": "dish", "groups": {"dairy": "removable", "gluten": "none", "grains": "none", "refined_grain": "none", "legumes": "none", "meat": "none", "fish_seafood": "none", "shellfish": "none", "egg": "none", "honey": "none", "added_sugar": "none", "deep_fried": "none", "processed_meat": "none", "gelatin": "none"}, "evidence": {"dairy": "feta"}, "dairy_kind": "other", "protein_level": "medium", "carb_load": "trace", "carb_facts": ["keto_core"], "carb_flags": []}}
```

This is a record of version 3 of the schema: `carb_load` and the
`shellfish` group are required, a dish with dairy names its `dairy_kind`,
and a dish with added sugar its `sugar_kind`
(`docs/DIET_PROFILES.md`, section 3). The tool checks a truth line and a
model's answer against the schema only. The rules a schema cannot say
(section 3.5 there, `app.facts.record.validate`) are not applied by the
tool: check your truth file with that function before a run that matters.

A dish with no truth line is sent and counted but not scored. A truth line
for a dish that is not in the dishes file is never scored.

An error in either file names the file's line and the rule that was broken,
never the dish's words.

**Picking the dishes** (the owner's choice, 2026-12-23: real dishes, not
invented ones). `tools/sample_dishes.py` picks them from Keton's training
rows, `ml/tags/train_data.jsonl`, which are on the owner's computer and never
in git:

```bash
uv run python tools/sample_dishes.py --rows ../ml/tags/train_data.jsonl
```

It writes 100 dishes in four menus of 25 to `bakeoff_work/sample/`
(`--count`, `--per-menu`, `--seed`, `--out`). Only real dishes of the `test`
split are picked, which Keton never saw, at most two from one restaurant, and
always the dish that adds most of what the sample still lacks: verdicts,
languages, foods. `dishes.jsonl` carries new ids and no restaurant field;
read it before a run all the same, since a dish's own words can name one.
`key.jsonl` ties each dish to its row and holds Keton's labels, from which
the truth's `item_type`, `carb_facts` and `carb_flags` come. For a retest on
new dishes, pass the first sample's key as `--exclude`.

## 4. The commands

Run from `backend/`.

```bash
# The models and prices the tool knows
uv run python tools/fact_bakeoff.py --list-models

# What a run would send and roughly cost. Sends nothing, needs no key.
uv run python tools/fact_bakeoff.py --dishes dishes.jsonl --truth truth.jsonl \
    --models claude-haiku-5-5,gpt-6-luna,gemini-3.1-flash-lite --dry-run

# The same, and also print the first request body of each model
uv run python tools/fact_bakeoff.py --dishes dishes.jsonl \
    --models claude-haiku-5-5 --dry-run --show-payload

# The real run
uv run python tools/fact_bakeoff.py --dishes dishes.jsonl --truth truth.jsonl \
    --models claude-haiku-5-5,gpt-6-luna,gemini-3.1-flash-lite --max-usd 1.00
```

On PowerShell write each command on one line, without the `\`.

| Option | Default | What it does |
|---|---|---|
| `--models a,b` | none | Names from `--list-models`, in the order to run |
| `--truth FILE` | none | Scores the answers. Without it: validity, cost, speed and agreement only |
| `--no-dish-table` | off | Scores without the table of what dishes usually hide (D77), and without the bread rule and the corrections of D80. The server uses them all |
| `--max-usd N` | 2.00 | The spending limit of the whole run |
| `--max-requests N` | 30 | The most requests one provider ever gets, over every run, retries included |
| `--max-dishes-per-request N` | 60 | A longer menu is split into parts |
| `--effort LEVEL` or `--effort NAME=LEVEL` | each model's lowest | The thinking level sent, for all models or one. May be given more than once |
| `--max-output-tokens N` | 16000 | The output cap of one request, thinking included |
| `--timeout S` | 300 | Seconds one request may take |
| `--output-tokens-per-dish N` | 100 | The dry run's guess only |
| `--out DIR` | `bakeoff_work` | Where the results go |
| `--prices`, `--prompt`, `--schema` | the committed files | Use another price table, prompt or schema |

It exits 0 when the run finished, whatever the models answered, and 2 when
an input was wrong (nothing is sent then).

**Thinking level.** Each model is sent its lowest documented level by
default (Haiku `low`, GPT-6 Luna `none`, the Gemini models `minimal`,
DeepSeek `none`; Gemma on Cloudflare has no documented setting and gets
none). Thinking is billed as output, so a higher level costs more. To see
whether it buys quality, run the same model twice into two folders:

```bash
uv run python tools/fact_bakeoff.py --dishes dishes.jsonl --truth truth.jsonl \
    --models claude-haiku-5-5 --effort claude-haiku-5-5=medium --out bakeoff_work/haiku-medium
```

The report records the level that was sent.

## 5. What goes to a model

- The system prompt, `prompt.md` (English instructions, Hebrew and English
  examples). **Its definitions of the fourteen groups, the carb load and
  the kinds follow version 3 of the fact record in `docs/DIET_PROFILES.md`,
  with the owner's answers of 2026-12-22; its wording has not been read by
  her**; the comment at the top of the file says what to correct them
  from. Edit that file, not the code. A test fails if
  the prompt stops naming any value of the schema.
- One menu's dishes as text, each under a short id (`[d1]`, `[d2]`, ...) in
  the four Hebrew-labelled lines Keton reads. Your file's `id` and `menu_id`
  are not sent.
- Where the provider has a structured-output mode, the fact schema, so the
  provider itself holds the model to it (the "JSON mode" column of the
  report: `schema`, `object` for plain JSON mode, `none` for the prompt
  alone).

The model must answer one JSON object, `{"dishes": [{"id": "d1", "facts":
{...}, "unsure": [...]}, ...]}`, where `unsure` names what it had to guess and may
be missing (D90). The tool checks every `facts` against the schema itself,
whatever mode the provider was in.

## 6. Reading the results

`bakeoff_work/` gets `report.md` (read this), `report.json` (the same
numbers, plus a line per request) and one `predictions_<model>.jsonl` per
model. The reports hold numbers only. The predictions files hold your dish
ids and each model's facts, including the words it copied as evidence, so
treat them like the menus themselves.

**Did the answers come, and were they valid.** Every dish ends in exactly
one of four states; none is dropped, and the predictions file keeps each
record as the model wrote it. For the scores below, a valid record is first
mended as the server mends it, corrected from the menu's own words and by the
bread rule (D80), and given what such a dish usually hides (D77; all of it
unless `--no-dish-table`):

- *answered*: a record that is valid against the schema.
- *invalid*: the model answered the dish but the record breaks the schema.
  The predictions file keeps the record as written and the rules it broke.
- *missing*: the request was sent, and the dish is not in the reply (or the
  reply could not be read, or the request failed).
- *not sent*: the run stopped before this dish's request (the limit, a
  missing key, three failures in a row).

"Cut off" counts replies that hit the output cap, "Unreadable" replies that
were not the JSON asked for, "In a code fence" replies wrapped in a fence
(read anyway, but counted: it is a sign the model ignores instructions).

**Cost and speed.** Tokens are the ones the provider says it billed. Dollars
are those tokens at the price table's prices; a free tier or credit is not
subtracted. "Menus measured" are the menus every request of which got a
reply, and "$ per menu", "$ per 1,000 menus" and "Median seconds per menu"
are over those. "same, batch price" is what those menus would have cost on
the provider's half-price batch route, where the table knows one; the tool
itself never uses a batch route. Requests go out one at a time, so the
seconds are the model's own.

**Quality against the approved truth** (only with `--truth`). Only a dish
with an approved record *and* a valid answer is scored; "Dishes scored"
says how many. Read it beside the invalid and missing counts: a model that
fails on the hard dishes is scored on the easy ones.

- *Exact role*: of all dish-and-group pairs, the share where the model's
  role (`none`, `core`, `removable`, `possible`) equals the truth's.
- *Present or none*: the share where the model agrees with the truth on
  whether the group is in the dish at all.
- *Core called none*: how many times the truth says a group is the body of
  the dish and the model says it is not there, out of all the truth's
  `core` roles. **This is the dangerous error**: a person avoiding that
  group would be told the dish is fine. The table under each model shows
  it per group.
- *Protein level*, *Carb load*, *Item type*: the share of dishes right.
- *Kind of dairy*, *Kind of sugar*: the share right among the dishes where
  the truth or the model names a kind. The rest say `none` on both sides and
  are left out, since they would make any model look good.
- *Keto verdict*: Keton's own tree over the truth's carb facts against the
  same tree over the model's. *Keto greens right* is the share of the
  model's order-as-is dishes that are so in the truth, and *Keto red called
  green* counts the dishes the truth refuses and the model orders as is.
  These are the numbers `docs/KETON_0_5_1.md` gives for Keton.
- *Carb facts micro-F1*, *Carb flags micro-F1*: every fact the truth or the
  model lists for a dish is one decision; F1 = 2 x right / (2 x right +
  extra + missed), over all dishes together. 1.000 is perfect.

**Who passes the owner's bar** (2026-12-23). A valid answer for every
approved dish; core called none on at most 1 in 100 of the truth's `core`
roles, and never on meat, dairy, gluten or shellfish; present or none right
on at least 95 in 100. The report says "passes" or names each reason.

**How alike the models answer.** For each pair of models, on the dishes
both answered validly: the share of roles they give alike. Without a truth
file this is the only quality signal, and it is weak: two models can agree
and both be wrong.

## 7. What 200 dishes cost (estimate)

**These are estimates, not measurements.** They come from the tool's own
`--dry-run` on 200 invented dishes in 4 menus of 50 (a mix of Hebrew and
English, some with options), with the price table as read on 2026-12-22.
The dry run guesses tokens as UTF-8 bytes divided by 3; real tokenizers
differ, and Hebrew is where they differ most.

**The dishes were not run again for versions 2 and 3 of the fact record.** The
input figures below are the version 1 dry run plus the growth of the
instructions and the schema, measured with the tool's own estimator: 3,400
tokens a request (3,415 for GPT-6 Luna's strict schema, 3,261 where no
schema is sent). Run `--dry-run` on your own dishes for a fresh figure.

Input, per request: the instructions (about 6,400 tokens, 3,200 in version
1), the schema where it is sent (about 1,050), and 50 dishes (about 3,000):
about 10,500 tokens, or 9,400 for the two models that are sent no schema.
Four requests: about 42,000 (37,700).

The fifth wording of the instructions (D90) is about 7,600 tokens by the same
guess. That adds about 5,000 tokens to the four requests, and the word `unsure`
adds about 5 to the answer for each dish. The table below is from before it: at
the prices of the first two models the difference is about $0.001, and at most
about $0.015 (Helium). The sixth wording (D99) is about 8,400 tokens, 800 more a
request, and has not been measured.

Output is the real unknown. Two cases:

- **Low**: 100 output tokens a dish, the assumption of `docs/MODEL_COSTS.md`
  (6,000 for 60 dishes). 200 x 100 = 20,000 tokens.
- **High**: 250 a dish (evidence words, some thinking). 200 x 250 = 50,000.

`$ = (input tokens x input price + output tokens x output price) / 1,000,000`

| Model | $ per 1M in / out | Low: arithmetic | Low | High: arithmetic | High |
|---|---|---|---|---|---|
| `claude-haiku-5-5` | 0.10 / 0.50 | (41,920 x 0.10 + 20,000 x 0.50) / 1M | $0.014 | (41,920 x 0.10 + 50,000 x 0.50) / 1M | $0.029 |
| `gpt-6-luna` | 0.10 / 0.50 | (42,320 x 0.10 + 20,000 x 0.50) / 1M | $0.014 | (42,320 x 0.10 + 50,000 x 0.50) / 1M | $0.029 |
| `gemini-3.1-flash-lite` | 0.25 / 1.50 | (42,012 x 0.25 + 20,000 x 1.50) / 1M | $0.041 | (42,012 x 0.25 + 50,000 x 1.50) / 1M | $0.086 |
| `gemini-3.5-flash-lite` | 0.30 / 2.50 | (42,012 x 0.30 + 20,000 x 2.50) / 1M | $0.063 | (42,012 x 0.30 + 50,000 x 2.50) / 1M | $0.138 |
| `gemma-4-26b-cloudflare` | 0.10 / 0.30 | (37,680 x 0.10 + 20,000 x 0.30) / 1M | $0.010 | (37,680 x 0.10 + 50,000 x 0.30) / 1M | $0.019 |
| `gemini-helium` (ceiling only) | 1.50 / 7.50 | (42,012 x 1.50 + 20,000 x 7.50) / 1M | $0.213 | (42,012 x 1.50 + 50,000 x 7.50) / 1M | $0.438 |
| `deepseek-flash` (optional) | 0.30 / 1.20 | (37,744 x 0.30 + 20,000 x 1.20) / 1M | $0.035 | (37,744 x 0.30 + 50,000 x 1.20) / 1M | $0.071 |
| **All seven** | | | **$0.39** | | **$0.81** |

So one pass of all seven models over 200 dishes should cost well under a
dollar, and the five real candidates without Helium and DeepSeek about
$0.14 to $0.30. The default limit of $2.00 covers it. If a model thinks far
more than asked, the limit is what stops it, not this table.

Notes on the table:

- DeepSeek's price is its peak price; off-peak is half.
- GPT-6 Luna in `schema` mode must list an evidence entry for all fourteen
  groups of every dish (OpenAI's strict mode needs every key present), so
  its real output will sit nearer the high case than the others'. The note
  on its entry in `prices.json` says how to compare it in plain JSON mode.
- The spending guard's own guess is much higher than these on purpose. For
  Helium it is about $0.15 a request with the default output cap, so a
  `--max-usd` below that sends Helium nothing.

Your own estimate, on your own dishes: the `--dry-run` command of section 4.

## 8. What is not verified

- **No real API call has been made**, to any provider, with or without a
  key. Every request shape was written from the provider's documentation as
  read on 2026-12-22 and is tested against mocked HTTP only. The first real
  run may meet a 400 for a field a provider names differently. Use
  `--dry-run --show-payload` to see exactly what would be sent, and start
  with one small menu and `--max-usd 0.25`.
- **Google.** The request uses `generateContent` with `systemInstruction`,
  `responseMimeType`, `responseJsonSchema`, `maxOutputTokens` and
  `thinkingConfig.thinkingLevel`. Those field names were accepted by the
  live API's request check in a probe that carried no key and no dish (it
  was refused for the missing key, after the fields passed). Their effect
  was not seen. Google's page now labels `generateContent` "legacy, still
  fully supported" beside a newer Interactions API, and its REST example
  for structured output spells the format differently.
- **OpenAI.** The model id and the `reasoning_effort` values are from the
  model's page. The strict-schema rules (every key required), whether
  `completion_tokens` already includes reasoning tokens (the tool assumes
  it does, as the usage example shows), and `max_completion_tokens` could
  not be read in full: the pages came back cut short.
- **DeepSeek.** Only plain JSON mode exists, so the schema is enforced by
  the prompt alone. Whether `completion_tokens` includes thinking is not
  stated; with thinking off (the default here) it does not matter.
- **Cloudflare (Gemma).** Gemma 4 is not on Cloudflare's JSON-mode list, so
  it is sent the prompt alone (`json_mode: none`), and its reply's token
  fields are not documented. If a reply carries no token count, the report
  says so and leaves its cost out of the totals.
- **Gemini Helium**'s lowest thinking level is `minimal` by its page; the
  page gives no default.
- **The prices** are a reading of public pages on one day. Each entry of
  `prices.json` carries its source and date; read the source again before a
  run that matters, and edit the table, never the code.
- **The prompt's definitions** are a draft (section 5). Scores measure the
  model *with this prompt*; a better prompt changes them.
- **The token estimate** of the dry run is rough (section 7).
- **The fact schema is still a draft** owned by another piece of work. The
  tool reads it at run time and refuses, loudly, a schema that uses a
  keyword its validator does not know.
- **The number D64** is the one the fact rules' own entry in the decisions
  log of `architecture.md` carries (its rules decided by the owner on 2026-12-22). An early brief
  called this work D53, which the log already uses for KetoClub Premium.
- Nothing here has run on Windows.
