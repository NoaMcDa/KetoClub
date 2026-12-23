# Keton on 10bis and restaurant-website menus (#504)

Measured on 2026-12-02 and 2026-12-03 on one Windows laptop, CPU only, with
the fp32 bundle `keton` 0.4 (restaurant mode, the bundle of
`docs/KETON_EVAL.md`). This page holds numbers only: no dish text, label or
menu is in git. The menus, samples, labels and per-dish verdicts are in
`ml/eval_504/` on the owner's machine, with `SOURCES.md` naming every venue.

**No Gemini or other model API was called.** Labels come from the project's
labelling rules (`ml/tags/prompt_check/prompt_v3.md`, facts and flags,
labelled by a Claude Code agent, the owner's approved route) and the V2
decision tree (`ml/tags/derive.py`). Keton's verdicts come from the local
bundle only. The rule engine's are `classify_heuristic`.

## 1. The cheap check: dev with less text

`backend/tools/model_eval.py --split dev --ablate …`: the 2,612 dev dishes
of `train_data.jsonl` through the served path, once as they are, once with
the options line emptied, once with the options and the description lines
emptied. In dev, 1,630 dishes have options and 2,129 a description.
Intervals are 95% Wilson.

| Served rule, dev | As is | Options emptied | Options and description emptied |
|---|---|---|---|
| Accuracy | 2,407 / 2,612 = 92.2% (91.1–93.1%) | 2,352 / 2,612 = 90.0% (88.8–91.1%) | 2,085 / 2,612 = 79.8% (78.2–81.3%) |
| Macro-F1 | 0.9143 | 0.8931 | 0.7665 |
| Green precision | 201 / 208 = 96.6% (93.2–98.4%) | 208 / 248 = 83.9% (78.8–87.9%) | 204 / 397 = 51.4% (46.5–56.3%) |
| True greens shown green | 201 / 275 | 208 / 275 | 204 / 275 |
| Red called green | 2 | 4 | 23 |
| Yellow called green | 5 | 36 | 170 |
| Unsure share | 40 = 1.5% | 61 = 2.3% | 166 = 6.4% |
| Confusion (rows = label G/Y/R/N) | `[[201,58,16,0],[5,747,51,0],[2,70,1367,0],[0,0,3,92]]` | `[[208,51,16,0],[36,686,81,0],[4,69,1366,0],[0,0,3,92]]` | `[[204,53,18,0],[170,500,121,12],[23,118,1291,7],[0,2,3,90]]` |

The "as is" column is the served-path check of `docs/KETON_EVAL.md` again
(PASS, 0 of 2,612 verdicts differ from the reference), so the ablation runs
the same code with only the text changed.

The labels belong to the full text. Once the options or the description
are gone, some dishes are labelled yellow or red for a reason the remaining
text no longer shows (a side to choose, a coating in the description), so
part of the drop is information that is not there to read, not a model
mistake. It is still what Keton would face on a source that gives only a
name: with no options and no description, about half the green verdicts
are wrong (193 of 397) and 23 red dishes are shown green. Without options
alone, the cost is mostly yellow dishes shown green (36, from 5): the
choice that makes them yellow is gone.

## 2. The two labelled sets

Both sets were fetched, sampled and labelled before Keton or the rule engine
saw a dish (`ml/eval_504/SOURCES.md` has the venues, the URLs and every
fetch outcome).

| | 10bis | Restaurant websites |
|---|---|---|
| Venues | 22 | 13 (target was 15–25, see below) |
| How chosen | 60 entries drawn at random (seed 504) from 10bis's public restaurant sitemap, read in draw order, skipping a chain or kind already covered | 120 homepages of Israeli restaurants written from general knowledge (no public list exists), each tried once; the 13 that read as a restaurant menu kept |
| Fetches refused | 0 of 22 | 0 refused by robots.txt or an AI opt-out; 5 non-2xx answers, 2 timeouts, 9 unreachable, 53 no such host |
| Not read | — | 10 PDF menus (Gemini's vision path, not Keton's), 20 with no menu the reader finds, 1 over the size cap, 7 readings that were not a restaurant menu |
| Dishes on the menus | 1,689 | 636 |
| Dropped: also in `train_data.jsonl` | 28 by full text, 139 by name and description | 6 by full text |
| Dropped: same text twice in a venue | 0 | 6 |
| Sampled | 100 (at most 5 a venue) | 100 (at most 9 a venue) |
| With a description / with options | 73 / 48 | 78 / 0 |
| Drinks / deals / dips / not a dish | 26 / 6 / 5 / 0 | 13 / 8 / 1 / 2 |
| Labels green / yellow / red / not a dish | 17 / 23 / 60 / 0 | 24 / 39 / 35 / 2 |
| Labels the labeller marked unsure | 10 | 25 |

Fetching used the backend's own code: `app/services/tenbis.py` for 10bis
(`NextApi/GetRestaurantMenu`), and for websites `POST /v1/website/fetch`
(robots.txt, public hosts, AI opt-outs, size caps) with the reader steps
of `POST /v1/website-menu`. Requests were 4–5 s apart, with no login.
The website count stayed below 15 because most guessed domains do not
exist or do not serve a menu the reader can find, and the rest serve PDFs.
Reaching 15 would have meant guessing many more domains. The 120 tries
also reached 67 hosts that resolved, which is more than the brief's "a few
dozen venues".

Each dish was labelled with facts and flags by the rules of
`ml/tags/prompt_check/prompt_v3.md` (by a Claude Code agent, blind to every
verdict), then given a colour by `derive.py` (V2, restaurant mode). Where
the prompt left a doubt, the ruling was taken from its own examples and
`ml/tags/gold_rulings.json` (the rulings are listed in the #504 hand-off,
without dish text). The most common rule codes: 10bis R1 44, Y2 15, G3 10,
R2 10, G1 5; websites R1 25, G1 14, Y3 13, Y1 13, G3 10. A few readings are imperfect, for example a dish's name joined
to the next dish's description, or another dish's text read as the
category. They were labelled as read, because that text is what Keton
receives.

## 3. Results, beside the Wolt reference

`backend/tools/source_eval.py` with each set's own converter
(`converter_for("tenbis")`, `converter_for("website")`), the same served
rule and the same composer as the live path. No input failed validation,
so every dish got Keton's own answer. Each source was run twice; the two
runs agree exactly. Intervals are 95% Wilson. The Wolt column is the served
rule on test, from `docs/KETON_EVAL.md`.

| | Wolt test (reference) | 10bis, Keton | 10bis, rule engine | Websites, Keton | Websites, rule engine |
|---|---|---|---|---|---|
| Dishes | 2,644 | 100 | 100 | 100 | 100 |
| Accuracy | 89.8% (88.6–90.9%) | **86 / 100 = 86.0% (77.9–91.5%)** | 80 / 100 = 80.0% (71.1–86.7%) | **67 / 100 = 67.0% (57.3–75.4%)** | 54 / 100 = 54.0% (44.3–63.4%) |
| Macro-F1, 4 classes | 0.8748 | 0.6063 | 0.5928 | 0.6045 | 0.4097 |
| Macro-F1, classes present | 0.8748 | 0.8084 | 0.7904 | 0.6045 | 0.4097 |
| Green precision | 176 / 191 = 92.1% (87.4–95.2%) | **10 / 11 = 90.9% (62.3–98.4%)** | 16 / 20 = 80.0% (58.4–91.9%) | **4 / 6 = 66.7% (30.0–90.3%)** | 20 / 41 = 48.8% (34.3–63.5%) |
| True greens shown green | 176 / 277 = 63.5% (57.7–69.0%) | 10 / 17 = 58.8% (36.0–78.4%) | 16 / 17 = 94.1% (73.0–99.0%) | 4 / 24 = 16.7% (6.7–35.9%) | 20 / 24 = 83.3% (64.1–93.3%) |
| Red called green | **3** of 1,459 reds = 0.2% (0.1–0.6%) | **1** of 60 = 1.7% (0.3–8.9%) | 1 of 60 = 1.7% (0.3–8.9%) | **0** of 35 = 0% (0–9.9%) | 7 of 35 = 20.0% (10.0–35.9%) |
| Yellow called green | 12 | 0 | 3 | 2 | 13 |
| Unsure share | 43 / 2,644 = 1.6% (1.2–2.2%) | 7 / 100 = 7.0% (3.4–13.7%) | — | 7 / 100 = 7.0% (3.4–13.7%) | — |
| … of the unsure, labelled green / red | 33 / 3 | 4 / 3 | — | 4 / 2 | — |
| Confusion (rows = label G/Y/R/N) | `[[176,74,27,0],[12,747,55,1],[3,89,1367,0],[0,1,8,84]]` | `[[10,7,0,0],[0,22,1,0],[1,5,54,0],[0,0,0,0]]` | `[[16,1,0,0],[3,18,2,0],[1,13,46,0],[0,0,0,0]]` | `[[4,10,10,0],[2,30,7,0],[0,3,32,0],[0,0,1,1]]` | `[[20,4,0,0],[13,15,11,0],[7,9,19,0],[1,0,1,0]]` |

The 10bis set has no not-a-dish item, and the 4-class macro-F1 counts a
missing class as 0. So for 10bis the "classes present" row (green, yellow,
red) is the one to compare with Wolt. The website set has two not-a-dish
items, so both rows are equal there. The rule engine has no not-a-dish
verdict and no unsure. It is the row to compare with, because a server set
to `keton` answers a source not in `KETON_SOURCES` with the rule engine.

### Where the errors are

| Subset | 10bis, Keton | 10bis, rule engine | Websites, Keton | Websites, rule engine |
|---|---|---|---|---|
| Food (no drink, no not-a-dish): accuracy | 69 / 74 = 93.2% (85.1–97.1%) | 56 / 74 = 75.7% (64.8–84.0%) | 63 / 85 = 74.1% (63.9–82.2%) | 45 / 85 = 52.9% (42.4–63.2%) |
| Food: green precision | 5 / 5 | 7 / 11 | 3 / 5 | 12 / 31 |
| Food: red called green | 0 | 1 | 0 | 6 |
| Food: unsure | 0 / 74 | — | 4 / 85 | — |
| Drinks: accuracy | 17 / 26 = 65.4% (46.2–80.6%) | 24 / 26 = 92.3% (75.9–97.9%) | 3 / 13 = 23.1% (8.2–50.3%) | 9 / 13 = 69.2% (42.4–87.3%) |
| Drinks: unsure | 7 / 26 | — | 3 / 13 | — |
| Labels the labeller was sure of: accuracy | 78 / 90 = 86.7% (78.1–92.2%) | 72 / 90 = 80.0% (70.6–87.0%) | 49 / 75 = 65.3% (54.1–75.1%) | 48 / 75 = 64.0% (52.7–73.9%) |

- **10bis food is as good as Wolt or better** (93.2%), with no green error.
  Keton's 14 errors on 10bis are 9 drinks, 2 noodle dishes shown yellow
  instead of red, 2 dips and 1 cut of raw meat sold by weight (shown yellow
  instead of green). Every unsure verdict on 10bis is a drink: plain water,
  soda or a zero-sugar soft drink 4 times (labelled green), and a sugared
  soft drink or a fruit shake 3 times (labelled red). **The one red called green is a can of a regular sugared soft
  drink, shown green and not unsure.** The rule engine gets these drinks
  right; on 10bis it beats Keton on drinks and loses on food.
- **10bis puts a unit price in the description.** 202 of the 1,689 10bis
  dishes (22 of the 100 sampled, 15 of them drinks) have a description that
  is only a price per 100 ml or per kg. 10bis sends it that way in
  `dishDescription`; the mapper passes it on. None of the 22,094 rows of
  `train_data.jsonl` has such a description, so this text is new to Keton.
  It may be part of why plain drinks come out unsure.
- **Website errors are mostly about reading, not about the dishes.** Of the
  24 true greens, Keton showed 4 green. The other 20 are 9 drinks and 11
  dishes:
  - 8 of the 9 drinks are wines listed by producer, grape and region under
    a heading such as a colour or a vintage note, with no word for wine in
    the line;
    the ninth is a spirit whose description is another drink's name. Keton
    showed 7 of the 9 red.
  - 4 of the 11 dishes are garbled readings: 3 have another dish's text as
    their category, and 1 has a wrong heading and another dish's word as its
    description. Every category line over 60 characters in the sample
    (those 3 and one wine) came out wrong. The other 7 are plain dishes (fish, meat,
    seafood, a salad, a vegetable dish) with a sauce or a vegetable side,
    shown yellow (4) or red (3).
- **Keton is conservative on websites, the rule engine is not.** Keton
  called no red dish green (0 of 35). The rule engine called 7 of 35 red
  dishes green and 13 yellow ones green, so fewer than half its greens
  are right (20 of 41).

## 4. Recommendation (the decision is the owner's)

- **10bis: close to Wolt; worth listing, with an eye on drinks.** Accuracy
  (86.0%, 77.9–91.5%) and green precision (10/11) overlap Wolt's. On food,
  Keton is at or above Wolt and well above the rule engine, which is what a
  10bis menu gets today. The cost is drinks: more unsure verdicts, and one
  sugared soft drink shown green. At 100 dishes the red-called-green rate
  (1.7%, up to 8.9%) cannot be shown to be as low as Wolt's (0.2%). Before
  listing 10bis, the owner may want a larger 10bis drinks check, or to
  accept the rule engine's edge on drinks as known.
- **Websites: not at Wolt's level, but safer than what they get now.**
  Accuracy (67.0%) is clearly below Wolt's 89.8%, and Keton finds few greens
  (4 of 24). Against the rule engine, the real alternative, Keton is ahead on
  accuracy, green precision and red called green (0 against 7 of 35). If
  the bar is "as good as Wolt", websites do not meet it. If the bar is
  "better and safer than the rule engine on this source", they do, at the
  price of a menu with almost no green. Most errors come from the reader
  (wine lists, text joined to the wrong dish), so improving the website
  reader may help more than any change to the model.

## 5. Limits

- **100 dishes per source.** Intervals are wide: green precision rests on
  11 and 6 greens, and red called green on 60 and 35 reds. The sets support
  "close to Wolt" or "clearly below Wolt", not finer claims.
- **One labeller, not the gold set.** The Wolt numbers are measured against
  labels from the same prompt and tree. The labeller was unsure on 10 (10bis)
  and 25 (websites) of the 100. The subset of sure labels gives about the
  same numbers (table above).
- **The website venues are not a random sample.** They are the 13 of 120
  guessed homepages that served a menu the reader could find, so they lean
  toward well-built sites with HTML menus. PDF and JavaScript-built menus
  are not covered: on the served path a PDF goes to Gemini and Keton never
  reads it.
- **10bis venues are a random draw from the sitemap, lightly de-duplicated**
  by chain or kind, so the mix of chains, kosher places and delis follows
  10bis's own list rather than where users order.
- **Options on websites are always empty.** The reader does not produce
  options, so section 1's middle column is the closest dev picture of a
  website menu.
- **10bis's `isForced` choices.** 10bis says which choices are required,
  but the mapper and the converter send `required: null`. This was not
  changed here.

## Rerunning

See "Scoring the served Keton path" in `backend/README.md`
(`tools/model_eval.py --ablate`, `tools/source_eval.py`).
