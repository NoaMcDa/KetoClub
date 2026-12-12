# Keton on English dishes, measured before launch (#550)

Run on 2026-12-02 and 2026-12-03 on one Windows laptop, CPU only. The
menus were fetched with plain, polite GETs. Scoring made no network call and
used no LLM and no paid labeller; the only model was the local bundle
(`keton` 0.4, the bundle that `docs/KETON_EVAL.md` scored). This page holds
numbers and a few words per example only. The menus, sample, labels and
per-dish results are under `ml/eval_english/` on the owner's machine and are
not in git.

## The answer

**Yes, Keton needs improving for English.** On English dishes it is safe but
not useful:

- It showed **no red dish green**: 0 of 45, the same as in Hebrew.
- It showed only **3 of 30 truly green dishes green**, and 12 of those 30 red.
- Its accuracy was **54%**, against **89.8%** on the Hebrew test set and
  **72%** for the rule engine on the same dishes.

A diner reading an English menu would see almost nothing green. Whisky, wine,
lamb chops and a brisket would be marked not keto.

The cause is the language itself:

- On the same dishes, the same model scored 14 to 27 points higher on the
  Hebrew version.
- Training held 189 English rows out of 16,667 (1.1%), and only 14 of them
  were green.

**The fix: add English dishes in the next training round.** Most of them can
come at no labelling cost from Wolt's own English translations of menus that
are already labelled. The cost is in the recommendation section below.

## What was measured

### Venues and how they were chosen

All venues are in Israel and outside the training and test venues and their
brand groups. The exclusion list was the 487 venues in `train_data.jsonl`
and the 473 brand keys they share (`exclusion.json`).

- **Wolt.** I took names from the Wolt Israel venue list that suggest an
  English menu: bagel shops, Indian and Thai kitchens, and cafés. I fetched
  35 assortments with the backend's consumer-assortment URL and header set,
  3 s apart.
  - 5 of the 35 were English-written: 4 have English as their primary
    language, and 1 is labelled Hebrew but every dish is in English. The
    other 30 were Hebrew-primary and were dropped.
  - One Wolt item search was tried. It returned Wolt's machine translations,
    not English-written menus, so it was not used.
- **Websites.** I tried 11 restaurant sites. Each fetch read robots.txt
  first, used the backend's website User-Agent and made one GET per page.
  Each page was then read by the served website reader.

  | Outcome | Sites |
  |---|---|
  | Used | 2 |
  | Excluded: the venue is in the test split | 1 |
  | Discarded: the "menu" was room-booking text | 1 |
  | No menu found | 3 |
  | Menu only as a PDF (the vision path, not used here) | 2 |
  | Did not connect | 2 |

  No dish from #504's `ml/eval_504` was used.

  One of the two sites links its English page to its Hebrew menu. Given the
  English URL, the served reader follows that link and serves the Hebrew menu.
  So for this measurement, its English page was read as the menu page itself,
  with the same reader.
- **Translated set, recorded separately.** Wolt returns its own machine
  translation for `?language=he` or `?language=en`. I used this only for the
  paired check, and it is labelled "translated" there.
  - For the 5 English venues, I fetched their Hebrew translation.
  - For 3 test-split venues, I fetched their current Hebrew menu and its
    English translation.

### The sample

- **Pool.** Every dish of the 7 menus, converted by the converter the served
  path uses for its source. A dish was eligible when:
  - its input is valid;
  - its name and description hold no Hebrew letter (the #534 rule);
  - its name and description are not in `train_data.jsonl` or
    `APPROVED_170.json` (compared case- and space-folded);
  - it does not repeat a pool dish.
- **Draw.** At most 15 dishes per venue, seed 550, trimmed at random to 100.
  - Wolt: 72 dishes (15, 15, 12, 15 and 15 per venue).
  - Websites: 28 dishes (14 and 14).
- **What the 100 are.** 68 food, 29 drinks and 3 not-a-dish.

### Labels

Two labellers worked blind to Keton, and both labels were written before any
Keton run:

- this agent;
- an independent agent working from the same `prompt_v3` and the same
  four-line inputs.

Each labeller gave facts and flags per dish. Verdicts were derived by
`ml/tags/derive.py` (V2, restaurant mode).

- They agreed on **96 of 100** derived verdicts (Cohen's kappa 0.939) and on
  every item type.
- The four disagreements were ruled by the written rules (see "Labelling
  rulings").
- The frozen labels' sha256 begins `3d7f3793`. It was recorded in
  `freeze_log.txt` before the first scoring run.

| Label | Count | Rule codes |
|---|---|---|
| Green (`orderAsIs`) | 30 | G1 11, G2 3, G3 16 |
| Yellow (`modifiable`) | 22 | Y1 5, Y2 4, Y3 3, Y4 2, Y5 1, Y6 7 |
| Red (`nonKeto`) | 45 | R1 34, R2 4, R4 6, R5 1 |
| Not a dish | 3 | N1 3 |

### Scoring

The new tool `backend/tools/model_eval_labelled.py` runs what the server runs
for a menu, on menus saved as `Menu` JSON:

1. the source's converter;
2. the dish text;
3. the runtime;
4. `decide`;
5. the composer.

Every dish here took Keton's path; none fell back to the rule engine. The
tool scores the rule engine (`classify_heuristic`) on the same dishes. It also
compares each labelled dish with its other-language version.

Intervals are 95% Wilson. Macro-F1 is not a proportion and has no interval.

## Results, beside the Hebrew reference and the rule engine

| | Keton, English (100) | Rule engine, same 100 | Keton, Hebrew test (`KETON_EVAL.md`) |
|---|---|---|---|
| Accuracy | **54 / 100 = 54.0%** (44.3–63.4%) | 72 / 100 = 72.0% (62.5–79.9%) | 2,374 / 2,644 = 89.8% (88.6–90.9%) |
| Macro-F1 | 0.577 | 0.536 | 0.875 |
| Green precision | 3 / 3 = 100% (43.9–100%) | 29 / 46 = 63.0% (48.6–75.5%) | 176 / 191 = 92.1% (87.4–95.2%) |
| True greens shown green | **3 / 30 = 10.0%** (3.5–25.6%) | 29 / 30 = 96.7% (83.3–99.4%) | 176 / 277 = 63.5% (57.7–69.0%) |
| Red called green | **0 / 45 = 0%** (0–7.9%) | 7 / 45 = 15.6% (7.7–28.8%) | 3 / 1,459 = 0.2% (0.1–0.6%) |
| Yellow called green | 0 | 7 | 12 |
| Unsure share | 17 / 100 = 17.0% (10.9–25.5%) | 0 (the rule engine has no unsure) | 43 / 2,644 = 1.6% (1.2–2.2%) |
| Confusion (rows = label G/Y/R/N) | `[[3,15,12,0],[0,13,9,0],[0,10,35,0],[0,0,0,3]]` | `[[29,1,0,0],[7,14,1,0],[7,9,29,0],[3,0,0,0]]` | `[[176,74,27,0],[12,747,55,1],[3,89,1367,0],[0,1,8,84]]` |

How the 17 unsure dishes were labelled:

| Label | Unsure dishes |
|---|---|
| Green | 9 |
| Yellow | 5 |
| Red | 3 |

### By source and kind

| Slice | n | Keton accuracy | Rule engine accuracy | Keton: true greens shown green |
|---|---|---|---|---|
| Wolt | 72 | 45 = 62.5% (51.0–72.8%) | 50 = 69.4% (58.0–78.9%) | 2 / 13 |
| Websites | 28 | 9 = 32.1% (17.9–50.7%) | 22 = 78.6% (60.5–89.8%) | 1 / 17 |
| Food (dish, deal, dip) | 68 | 43 = 63.2% (51.4–73.7%) | 46 = 67.6% (55.8–77.6%) | 2 / 14 |
| Drinks | 29 | 8 = 27.6% (14.7–45.7%) | 26 = 89.7% (73.6–96.4%) | 1 / 16 |
| Not a dish | 3 | 3 | 0 (the rule engine has no such verdict) | — |

Keton showed no red dish green in any slice.

**Drinks** are the weakest slice. Of 16 keto drinks, Keton showed:

- 1 green;
- 7 yellow (5 of them unsure);
- 8 red: four whisky or rum brands, three wines and a diet soft drink.

**Websites** fare worse than Wolt, for two reasons:

- They carry the spirits and wines.
- The reader misaligns one site's menu. On 5 of its 14 sampled dishes, the
  name is a weight or a heading ("300 g", "MAIN COURSE"). That site's Hebrew
  page is misaligned the same way, so this is a reader issue, not a language
  issue.

## The paired check: does the language alone change the verdict?

Each pair is the same dish in two languages, scored against the same label.

| Pairs | n | Keton colour changes | of them right → wrong | wrong → right | Keton accuracy, English → Hebrew | Rule engine changes |
|---|---|---|---|---|---|---|
| Wolt English venues vs Wolt's Hebrew translation | 57 | **14 = 24.6%** (15.2–37.1%) | 2 | 10 | 35 → 43 (61.4% → 75.4%) | 7 (accuracy 41 → 43) |
| Websites vs the restaurant's own Hebrew page (aligned by hand) | 26 | **13 = 50.0%** (32.1–67.9%) | 1 | 8 | 8 → 15 (30.8% → 57.7%) | 1 (21 → 22) |
| **Translated set:** 3 test venues, Hebrew vs Wolt's English translation | 142 | **41 = 28.9%** (22.1–36.8%) | **31** | 7 | 124 → 100, read Hebrew → English (87.3% → 70.4%) | 15 (86 → 77) |

How the pairs were built:

- **Wolt.** 72 sampled Wolt dishes had a Hebrew version. 15 of those
  versions had text identical to the English (one venue's "Hebrew" menu is
  English), so they were not paired.
- **Websites.** 2 of the 28 website dishes have no counterpart on the
  Hebrew page.
- **Translated set.** A dish was kept only when its current Hebrew text
  equals its training text, so its label is the training label (v2). Of the
  202 Hebrew dishes:
  - 142 were kept;
  - 16 had changed since training;
  - 44 were not training rows.

The translated set is the cleanest test of the language alone. The dishes,
labels and venues are the same, and only the words change. The Hebrew
versions are test-split dishes, and Keton's 87.3% on them matches its test
accuracy. English costs 17 points.

| | Hebrew version (142) | Wolt's English translation (142) |
|---|---|---|
| Accuracy | 87.3% (80.9–91.8%) | 70.4% (62.5–77.3%) |
| Macro-F1 | 0.870 | 0.649 |
| True greens shown green | 15 / 25 | 2 / 25 |
| Green precision | 15 / 17 | 2 / 3 |
| Red called green | 0 | 0 |
| Yellow called green | 2 | 1 |
| Rule engine: red called green | 5 | 10 |

On the English venues the change runs the other way: Wolt's Hebrew
translation scores higher than the original English.

## Error causes

All 46 of Keton's errors on the 100, each counted once by its first cause.
The labels on the left are the ones the issue named.

| Cause | Count | What happened (a few words each) |
|---|---|---|
| **An English carb word missed** (a red shown yellow) | 10 | Coca-Cola, Coke, tonic, two juices, a smoothie, panko, a bagel, a breaded cutlet, som tam. All 10 were held at yellow: 3 had a green head that the guard stopped, and 7 had a yellow head. None was shown green. |
| **A right green held back** (green head, guard made it unsure) | 9 | Coke Zero ×3, Sprite Zero, soda water, dry chilli, halloumi, a pork steak, a chicken salad. The head said green with p 0.36–0.78, below the 0.82 the guard requires. |
| **A dish type misread** | 12 | 7 keto drinks read as dishes: 4 whisky or rum brands, 2 wines and a mineral water; 5 of them were then shown red. 3 sauces or sides read as a dish or a drink. A starter platter and a main (its name misread as a heading) read as drinks. |
| **A fact or flag head wrong** (type right) | 15 | `carb_body` fired on a keto item ×8: a paneer curry, a Thai soup, eggs, an omelette sandwich, a pork sausage, Diet Sprite and two wines. No `keto_core` on plain meat ×2 (lamb chops, a brisket). The colour head disagreed with its own facts ×3. A sugar flag on a plain dish ×2. |
| **The Hebrew line labels around English text** | 0 | Not a cause (see below). |

In the first two rows, Keton lost greens or showed a red dish as yellow,
with a question for the waiter. None of them showed a red dish green. The 27
errors in the last two rows cost the most: they include 21 keto or modifiable
dishes shown red.

**The Hebrew line labels are not the cause.** A diagnostic outside the
served path replaced `קטגוריה:`/`מנה:`/`תיאור:`/`אפשרויות:` with English
labels:

| Text | Accuracy | Colour changes against the served text | Red called green |
|---|---|---|---|
| Served text (Hebrew line labels) | 54 / 100 | — | 0 |
| English line labels | 48 / 100 | 12 | 0 |
| English line labels and option marks | 48 / 100 | 14 | 0 |

The model leans on the Hebrew labels as its format. They should stay.

## Labelling rulings

The rulings name the written rule (`prompt_v3`) that answered each doubt.

**The four disagreements between the labellers:**

- **A potato-and-cauliflower dish: red (R1).** Fact 2: a carb "mixed or
  cooked into it inseparably: … potato". Here the potato is half the dish, not
  "one removable ingredient" (fact 8's exception). The training precedent is
  R1.
- **A larb with toasted rice powder: yellow (Y6).** The flag rule names larb
  "also when the ingredients are listed". Fact 4 excludes what is added at
  assembly.
- **A bagel with one egg and cheese: red (R4).** Fact 1: "a small sandwich
  with a cheese slice or egg salad" is not a portion, and one egg is not
  "halloumi with egg". A training precedent (an egg-and-labneh croissant) is
  R4.
- **A "signature" tikka sauce: yellow (Y6).** The flag rule covers "always:
  curry, masala" and `רוטב הבית`. The "tomato sauce" exemption covers a plain
  tomato sauce, not this one.

**Other doubts, each ruled by one labeller and accepted:**

- **A soup with a marked mandatory "Extra rice?" group that offers "No rice":
  yellow (Y1).** The input's marks are trusted: carb choice plus a keto
  option. The flag rule covers Thai soups, and `check_binder` covers chicken
  balls.
- **A green curry with "palm sauce": yellow (Y1).** List C is closed, and
  curry is a flag, not `sweet_or_starch_cooked_in`.
- **Tuna-mix sandwiches ×2: red (R4).** Fact 1's small-sandwich rule.
  Training precedent: tuna-salad sandwiches are R4.
- **An omelette sandwich: yellow (Y2).** Fact 1's portion list, and the
  training precedent for omelette sandwiches.
- **A quinoa salad with an orange-miso dressing: yellow (Y3).** Fact 8: the
  carb is one removable ingredient. "ויניגרט הדרים" is on list C, and a miso
  dressing is flagged.
- **Chicken livers with caramelised onion and "a delicate sweet sauce":
  yellow (Y3).** Fact 8 names caramelised onion, and the flag rule covers
  "any unnamed sauce". It is not fact 4, because the sauce is added at
  assembly.
- **A whipped-cream side: yellow (Y6).** The sugar check flag applies: sugar
  is common and not written.
- **A starter platter whose content is "listed above": yellow (Y5).**
  `missing_info`.
- **A cutlet in a pita meal: coated.** List B, "breaded".
- **Indian sauce dishes ×3: flagged.** The flag rule covers "always: curry,
  masala".

**Readings where no doubt was raised:**

- Keto drinks (spirits, dry wine, zero drinks) are green (G3) with
  `gray_keto`.
- Tonic and nectar are sweetened drinks (R1).

## Recommendation

**Add English dishes to the next training round.** The paired check shows
that English, not the rule tree, costs the accuracy. The 1.1% English share
of training explains it.

The cheapest source is free of labelling:

1. For the training venues (328 train, 79 dev), fetch Wolt's English
   translation with `?language=en`.
2. Keep each dish whose current Hebrew text still equals its training text:
   142 of 202 here, so about 70%.
3. Give the English version the Hebrew row's label, by item id.

Expected cost:

| Item | Cost |
|---|---|
| Fetching | About 400 polite GETs. At 3 s apart that is about 20 minutes. |
| Labelling | None. |
| Data | Roughly +11,000 rows. |
| Training | One training run at about 1.7× the last round's size, or the same size with fewer Hebrew epochs. |
| Native English | A few hundred natively English dishes, labelled by the approved agent route: about 1 to 2 hours of agent time. Wolt's machine English is not how English-written menus read; websites scored 32% here. |
| Re-measuring | `model_eval_labelled.py` re-scores these 100 and the 142 pairs in about a minute. |

Success would be English accuracy near the translated set's Hebrew 87%, with
red called green still 0.

The other options, and why they rank lower:

- **No change.** It is safe: 0 of 45 reds shown green. But it is not useful
  on English menus: 10% of true greens are shown green, 40% are shown red, and
  17% of dishes are unsure. It does not block launch on safety. English menus
  would look nearly all yellow and red.
- **A translation step.** For English-primary Wolt venues, the server could
  also fetch Wolt's own Hebrew translation (`?language=he`) and classify that.
  - Measured: 61% → 75% on 57 pairs, with no red called green.
  - Cost: one extra Wolt request per English venue (about 1 in 100 venues),
    plus mapping verdicts back by item id.
  - Limits: it does nothing for websites or for venues whose "Hebrew" menu is
    English. Any other translator would be an LLM or a model of about 300 MB
    in the request path, against the zero-cost and no-LLM rules.
  - It is a reasonable stop-gap if launch comes before the next training
    round.
- **An English word bank.** It addresses only the 10 missed carb words, and
  none of those reached green. The 21 keto dishes shown red need the model to
  know English, which a word list cannot add. Its cost is small (a list and
  tests), but so is its effect.

## Reproducing

```
cd backend
uv run python tools/model_eval_labelled.py \
    --bundle bundle/keton-0.4 \
    --menus ../ml/eval_english/menus \
    --labels ../ml/eval_english/labels.jsonl \
    --pairs ../ml/eval_english/pairs.jsonl \
    --json-out ../ml/eval_english/results.json
# the translated set
uv run python tools/model_eval_labelled.py --bundle bundle/keton-0.4 \
    --menus ../ml/eval_english/menus \
    --labels ../ml/eval_english/translated/labels.jsonl \
    --pairs ../ml/eval_english/translated/pairs.jsonl
```

The menus and samples were built by person-run scripts that are not in git:

- fetch with 3 s pauses;
- build a `Menu` with the served Wolt mapper and the served website reader;
- draw the sample.

The data, labels from both labellers and their agreement report,
`freeze_log.txt` with the sha256 of every input, and the output of both runs
are in `ml/eval_english/`.
