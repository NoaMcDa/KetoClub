# Keton 0.5: English added to the training data (#559)

Run on 2026-12-03 on one Windows laptop: the menus fetched with plain,
polite GETs, the model trained on its RTX 2080 SUPER (8 GB), the scoring on
the CPU. No Gemini, no other LLM API and no paid labeller was used; the
labels are the project's written rules applied by two Claude Code agents
(the owner's approved route) and the V2 decision tree. This page holds
numbers only: the data, labels, runs and bundles are under `ml/tags_en/`
and `ml/runs/tags_v2_tags_en_r1/` on the owner's machine and are not in git.

## The answer

- **Every row of the release gate passes** (`docs/MODEL_RELEASE.md` §3;
  table below). **Hebrew holds:** on test, accuracy 90.7% against 0.4's
  89.8% and green precision 91.2% against 92.1%, the intervals overlapping;
  gold 122 of 130 for both, with no red dish shown green.
- **English improves a great deal:** #550's 100 English dishes 54% → 68%,
  the English side of its 142 pairs 70.4% → 86.6%, the English twins of the
  test venues 65.3% → 90.1%. Of the dishes labelled green in English, 0.4
  showed about one in ten green; 0.5 shows half to four in five.
- **The cost: more red dishes shown green outside gold**, which the gate
  checks on gold only. Hebrew test 3 → 7; #504's 10bis sample 1 → 8, all
  eight drinks labelled red (sugared soft drinks, a flavoured water, a juice
  and a fruit shake); #550's English 100: 0 → 2, both drinks.
- **`keton-0.5` is exported, parity passing**, to `ml/tags_en/bundles/` on
  the owner's machine (and a git-ignored `backend/bundle/keton-0.5/` in the
  working copy that ran the gate). It is not published, uploaded or pinned,
  and the `MODEL_BUNDLE_*` defaults are unchanged.

## Recommendation

**Do not pin 0.5 yet: close the soft-drink gap in a 0.5.1 first.** 0.5
passes the gate, keeps Hebrew where it was and makes English usable (68%
against 54% on #550's 100, 87% against 70% on the English side of the
pairs), so it is the better model for Wolt menus in both languages. But on
10bis it shows half of the drinks labelled red as green (8 of 16, mostly
sugared soft drinks), the error the app most needs to avoid, and the gate
cannot see it: it counts red shown green on gold only. The fix is data, not
recipe: label packaged and soft drinks (sugared, diet and zero, juices,
flavoured waters) in the bare form delivery apps list them, from venues
outside every evaluation set, by the same agent route and written rules;
add them to train; train again with this recipe and these seeds; and
rescore on this page's sets. If English matters more now than that risk,
0.5 can be pinned as it is, with the risk known; the 10bis sample is 100
dishes, so its intervals are wide. A gate row for red shown green on test
and on #504's sets would catch this kind of change next time.

## Results: 0.4 against 0.5 on the served path

Both bundles were scored through the served path (dish input, `dish_text`,
the ONNX runtime, `decide`, `compose_menu`): `backend/tools/model_eval.py`
on Hebrew dev, test and gold (0.4's `train_data.jsonl` and the Wolt raw
files) and on the English twins of test and gold (the English raw files);
`backend/tools/model_eval_labelled.py` on #550's 100 dishes and 142 pairs;
`backend/tools/source_eval.py` on #504's 10bis and website samples. 0.4 is
the served `keton-0.4` (seed 2026); 0.5 is the candidate (seed 13). Every
`model_eval.py` run, for both bundles, printed `PASS` (served text equal to
the training text, no argmax change, served verdicts equal to the
reference). Intervals are 95% Wilson.

**Accuracy**

| Set | 0.4 | 0.5 |
|---|---|---|
| Hebrew dev | 2407/2612 = 92.2% (91.1–93.1) | 2424/2612 = 92.8% (91.7–93.7) |
| Hebrew test | 2374/2644 = 89.8% (88.6–90.9) | 2398/2644 = 90.7% (89.5–91.7) |
| Gold (130) | 122/130 = 93.8% (88.3–96.8) | 122/130 = 93.8% (88.3–96.8) |
| English 100 (#550) | 54/100 = 54.0% (44.3–63.4) | 68/100 = 68.0% (58.3–76.3) |
| 142 pairs, English side | 100/142 = 70.4% (62.5–77.3) | 123/142 = 86.6% (80.0–91.3) |
| 142 pairs, Hebrew side | 124/142 = 87.3% (80.9–91.8) | 123/142 = 86.6% (80.0–91.3) |
| English twins of test | 799/1224 = 65.3% (62.6–67.9) | 1103/1224 = 90.1% (88.3–91.7) |
| English twins of gold | 52/79 = 65.8% (54.8–75.3) | 75/79 = 94.9% (87.7–98.0) |
| 10bis (#504) | 86/100 = 86.0% (77.9–91.5) | 83/100 = 83.0% (74.5–89.1) |
| Websites (#504) | 67/100 = 67.0% (57.3–75.4) | 70/100 = 70.0% (60.4–78.1) |

**Green precision** (of the dishes shown green, how many are labelled green)

| Set | 0.4 | 0.5 |
|---|---|---|
| Hebrew dev | 201/208 = 96.6% (93.2–98.4) | 215/231 = 93.1% (89.0–95.7) |
| Hebrew test | 176/191 = 92.1% (87.4–95.2) | 197/216 = 91.2% (86.7–94.3) |
| Gold (130) | 16/16 = 100.0% (80.6–100.0) | 16/16 = 100.0% (80.6–100.0) |
| English 100 (#550) | 3/3 = 100.0% (43.9–100.0) | 15/19 = 78.9% (56.7–91.5) |
| 142 pairs, English side | 2/3 = 66.7% (20.8–93.9) | 20/24 = 83.3% (64.1–93.3) |
| 142 pairs, Hebrew side | 15/17 = 88.2% (65.7–96.7) | 18/21 = 85.7% (65.4–95.0) |
| English twins of test | 10/16 = 62.5% (38.6–81.5) | 90/104 = 86.5% (78.7–91.8) |
| English twins of gold | 1/1 = 100.0% (20.7–100.0) | 14/15 = 93.3% (70.2–98.8) |
| 10bis (#504) | 10/11 = 90.9% (62.3–98.4) | 15/23 = 65.2% (44.9–81.2) |
| Websites (#504) | 4/6 = 66.7% (30.0–90.3) | 6/7 = 85.7% (48.7–97.4) |

**Green dishes shown green** (of the dishes labelled green)

| Set | 0.4 | 0.5 |
|---|---|---|
| Hebrew dev | 201/275 = 73.1% (67.6–78.0) | 215/275 = 78.2% (72.9–82.7) |
| Hebrew test | 176/277 = 63.5% (57.7–69.0) | 197/277 = 71.1% (65.5–76.1) |
| Gold (130) | 16/20 = 80.0% (58.4–91.9) | 16/20 = 80.0% (58.4–91.9) |
| English 100 (#550) | 3/30 = 10.0% (3.5–25.6) | 15/30 = 50.0% (33.2–66.8) |
| 142 pairs, English side | 2/25 = 8.0% (2.2–25.0) | 20/25 = 80.0% (60.9–91.1) |
| 142 pairs, Hebrew side | 15/25 = 60.0% (40.7–76.6) | 18/25 = 72.0% (52.4–85.7) |
| English twins of test | 10/123 = 8.1% (4.5–14.3) | 90/123 = 73.2% (64.7–80.2) |
| English twins of gold | 1/14 = 7.1% (1.3–31.5) | 14/14 = 100.0% (78.5–100.0) |
| 10bis (#504) | 10/17 = 58.8% (36.0–78.4) | 15/17 = 88.2% (65.7–96.7) |
| Websites (#504) | 4/24 = 16.7% (6.7–35.9) | 6/24 = 25.0% (12.0–44.9) |

**Red shown green, unsure share and macro-F1**

| Set | Red shown green, 0.4 | 0.5 | Unsure, 0.4 | 0.5 | Macro-F1, 0.4 | 0.5 |
|---|---|---|---|---|---|---|
| Hebrew dev | 2 | 4 | 1.5% | 1.1% | 0.914 | 0.923 |
| Hebrew test | 3 | 7 | 1.6% | 1.9% | 0.875 | 0.893 |
| Gold (130) | 0 | 0 | 0.8% | 3.1% | 0.696 | 0.696 |
| English 100 (#550) | 0 | 2 | 17.0% | 10.0% | 0.577 | 0.731 |
| 142 pairs, English side | 0 | 0 | 4.2% | 0.7% | 0.649 | 0.880 |
| 142 pairs, Hebrew side | 0 | 0 | 1.4% | 2.8% | 0.869 | 0.874 |
| English twins of test | 5 | 3 | 5.7% | 1.6% | 0.568 | 0.878 |
| English twins of gold | 0 | 0 | 5.1% | 0.0% | 0.390 | 0.714 |
| 10bis (#504) | 1 | 8 | 7.0% | 7.0% | 0.606 | 0.610 |
| Websites (#504) | 0 | 0 | 7.0% | 2.0% | 0.604 | 0.481 |

The English twins of test come from 47 of the 80 test venues, translated by
Wolt's machine, and carry the Hebrew rows' labels; they measure English
written the way the twins were trained, so the English 100 and the pairs,
labelled on the English itself, are the fairer English numbers.

**Where the new reds shown green are.** On Hebrew test, 2 of 0.5's 7 are
drinks and 5 are dishes labelled as a carb body; on #550's English 100 both
are drinks. On 10bis all 8 are drinks: five sugared soft drinks (cans and
bottles), a flavoured water, a grape juice and a strawberry-banana drink,
the listing's dish text being little more than a name and a price per
100 ml. 0.4 showed one of those eight green. 0.5's calibrated green
probability on them is 0.75 to 0.84, above its green threshold of 0.66.

**Is it the data or the seed?** A diagnosis made after the scores and not
used to choose anything: the colour head's argmax on all 26 drinks of the
10bis sample (16 labelled red, 10 green) under the four checkpoints, from
PyTorch outputs. Red drinks with a green argmax: 0.4 seed 2026, 4 of 16;
0.4 seed 13, 2; 0.5 seed 2026, 6; 0.5 seed 13, 12. Green drinks with a
green argmax: 9, 8, 10 and 10 of 10. Both 0.5 seeds lean further toward
green on these bare listings than both 0.4 seeds, and the candidate seed
furthest: the added data moves them and the seed decides how far.
Switching to seed 2026 on this evidence would choose the candidate on an
evaluation set, which the gate's rules forbid.

**What changed in the card.** Fitted on the run's own dev as the recipe
does: temperature 4.08 → 2.19, green threshold 0.82 → 0.66. The lower
threshold is not the mixed dev's doing: fitted on the Hebrew dev rows
alone, the same outputs give 2.10 and 0.56; on the English rows alone,
2.29 and 0.72.

## Release gate (`docs/MODEL_RELEASE.md` §3)

Filled in for `keton-0.5` against the serving `keton-0.4`; not signed. The
owner's sign-off (section 6) is the step before any pin, and nothing was
pinned.

| # | Check | Serving bundle (`keton-0.4`) | Candidate (`keton-0.5`) | Pass / fail |
|---|---|---|---|---|
| 1 | Parity | parity flags true; `PASS` on test and gold | `parity.batch_1`, `batch_8`, `tokenizer` all true (largest \|onnx − torch\| 3.7e-05, 0 argmax or threshold-side changes, 0 of 513 tokenizer texts differ); `model_eval.py` `PASS` on dev, test and gold | pass |
| 2 | Gold, exact counts: correct | 122 / 130 | 122 / 130 | pass |
| 3 | Gold, exact counts: red called green | 0 | 0 | pass |
| 4 | Test, intervals: green precision | 176/191 = 92.1% (87.4–95.2) | 197/216 = 91.2% (86.7–94.3) | pass (overlap) |
| 5 | Test, intervals: accuracy | 2374/2644 = 89.8% (88.6–90.9) | 2398/2644 = 90.7% (89.5–91.7) | pass (overlap) |
| 6 | Text format | `1` | `1`, equal to `TEXT_FORMAT_VERSION` | pass |
| 7 | Card fields | n/a | `missing: none` | pass |
| 8 | Approved dishes | n/a | `170 approved, 0 in train` on `train_data_en.jsonl`; the card's `training.data_sha256` (`f3bacdc6…`) is that file's sha256 | pass |

`model.onnx` is 563,156,934 bytes, the same size as 0.4's (the same
architecture, fp32), sha256 `14f2e18a…51e24f2db`. The latency budget
(`tests/test_model_budget.py` with `KETON_BUDGET_BUNDLE`) was not rerun.

## What changed: only the data

Keton 0.5 is Keton 0.4's recipe (`ml/tags/train_tags.py --version v2
--heads tags --mix-strip`, every setting in `train_tags.py` unchanged:
learning rate 5e-5, 8 epochs, patience 2, batch 4 × 8, max length 1,024,
warm-up 0.06, class-weight power 0.5, head weights 1.0 / 0.4 / 0.4 / 0.2)
on a data file with English added. It was trained with 0.4's two seeds,
2026 and 13. The two runs' `config.json` differ from 0.4's only in the
data path, the row counts and the class weights computed from them.

### Translated twins of the training dishes

Wolt serves a Hebrew-written venue's menu in English through its own
machine translation. The fetch used the backend's web-client header set
(`app/services/wolt.py`, `wolt_web_headers` with app language `en`) and
`?language=en`, the mechanism of #550 (the header alone answers Hebrew for a
Hebrew-written venue).

- **Requests: 400 in all**, 3 s apart, between 05:22 and 05:46 UTC: 298 to
  the train and dev venues of the new data, 47 to test venues (an English
  test, never trained; drawn at random with seed 559, leaving out the three
  test venues of #550's 142 pairs), and 55 to find English-written venues
  (below). 399 answered 200; one answered 400 (the venue is gone). No request
  was refused, retried or repeated.
- **Matching.** A twin is the English version of a Hebrew training row with
  the same Wolt item id. Wolt's item `checksum` is the same in both languages
  and does not change when a name or a description is edited (checked on
  #550's three paired venues), so it cannot detect a changed dish. Instead,
  each Hebrew row is checked against its venue's training-time raw file,
  and the English item against it, structurally:
  1. the item is in today's English menu;
  2. its category ids and every option group (ids, minimum, maximum, value
     ids and prices) are the same as at training time;
  3. the description and the options are not emptied or added;
  4. the numbers in the name and description (digit runs) are the same;
  5. with a Hebrew description of 20 characters or more, the English one has
     at least 0.7 of its length and at most one comma fewer (a venue's own,
     abridged English can drop the fries and the pita that set the label);
  6. the English text differs from the Hebrew.
  Validated on #550's three venues before use: 141 of 142 unchanged dishes
  kept, all 9 dishes whose options changed caught, 7 description-only edits
  not detectable (on inspection, none changed its label).
- **Labels.** A kept twin carries its Hebrew row's facts, flags, item type
  and V2 and V3 labels, and stays in that row's split, so no venue crosses
  splits. The 4,237 old-data and synthetic training rows have no
  training-time raw file and were not twinned.

| Split | Hebrew rows checked | Twins kept | Item gone | Options changed | Category changed | Numbers differ | English shorter | Same text |
|---|---|---|---|---|---|---|---|---|
| Train | 12,430 | 9,204 (74.0%) | 587 | 1,564 | 261 | 317 | 194 | 303 |
| Dev | 2,612 | 1,987 (76.1%) | 154 | 372 | 0 | 46 | 34 | 19 |
| Test (47 of 80 venues) | 1,488 | 1,224 (82.3%) | 38 | 151 | 1 | 19 | 18 | 37 |
| Gold | 130 | 79 | 11 | 17 | 0 | 11 | 4 | 8 |
| Prompt examples | 40 | 25 | 5 | 7 | 0 | 1 | 0 | 2 |

Every kept twin came from a venue whose English is marked
`autotranslated` by Wolt. Across them the English description is a median
1.32 times the Hebrew's length.

### Natively English dishes

The issue asked for a few hundred dishes from venues written in English,
outside the training set. Wolt names a venue's own language
(`primary_language`). 55 venues outside training, #550 and #504 were tried
(three seen in the local listings, then Thai, Korean and Anglo restaurants
from earlier listings), and the search ended there to keep the fetch at about
400 requests. Seven said `en`, but four of them write their menu in Hebrew
(every dish has Hebrew in its name or description), so **three venues** are
English-written. Their dishes were eligible as in #550:
a valid served input, no Hebrew letter in name and description, not in the
training data, the twins or any evaluation set (#550's 100 and 142 pairs,
#504's two samples, the approved 170), and not a repeat. All **217**
eligible dishes were labelled (36, 37 and 144 per venue; the third is a
Korean restaurant with a grocery corner, so most of its dishes are packaged
drinks, sweets and instant noodles).

Two agents labelled them blind to each other and to every model, by
`ml/tags/prompt_check/prompt_v3.md` (facts and flags), and
`ml/tags/derive.py` derived the verdicts. They gave identical facts and
flags on 199 of 217 dishes, the same V2 colour on 212 (Cohen's kappa
0.953) and the same item type on 216. The 18 disagreements were ruled by the
written rules ("Labelling rulings" below).

| Label | Native English dishes | Rule codes |
|---|---|---|
| Green | 19 | G1 2, G2 2, G3 15 |
| Yellow | 53 | Y1 7, Y3 20, Y4 1, Y6 25 |
| Red | 144 | R1 131, R2 4, R3 2, R5 6, R6 1 |
| Not a dish | 1 | N1 1 |

### The data file

`ml/tags_en/train_data_en.jsonl`: every row of 0.4's `train_data.jsonl`,
unchanged, then the twins and the native rows. A train or dev twin whose
name and description equal a held-out evaluation dish (#550, #504, the
approved 170) or a gold or example twin was dropped (69 train, 59 dev), and
train keeps at most three copies of one normalised text, as `step8_data.py`
does (14 dropped).

| Split | Hebrew text | English text | Of the English: 0.4's own rows | twins | native |
|---|---|---|---|---|---|
| Train | 16,478 | 9,527 (36.6%) | 189 | 9,121 | 217 |
| Dev | 2,609 | 1,931 | 3 | 1,928 | 0 |
| Test | 2,615 | 1,253 | 29 | 1,224 | 0 |
| Gold | 123 | 87 | 8 | 79 | 0 |

Train grew from 16,667 to 26,005 rows and dev from 2,612 to 4,540. Dev
keeps the English twins of dev rows, so the epoch was chosen, and the
card's temperature, thresholds and green threshold were fitted, on Hebrew
and English dev together. No approved dish is a training row, by id or as
the source of a twin. No venue is in more than one of train, dev and test.

## Training

One run at a time on the RTX 2080 SUPER (about 7.2 GB of its 8 GB in use),
started at 07:51 and done at 10:50:

| Run | Epochs run | Best epoch | Dev macro-F1 at best (run's own dev, 4,540) | Time | Seconds per epoch |
|---|---|---|---|---|---|
| `tags_v2_tags_en_r1/seed_2026` | 8 | 8 | 0.9151 | 105.4 min | 729–832 |
| `tags_v2_tags_en_r1/seed_13` | 6 (early stop) | 4 | 0.9170 | 73.2 min | 712–746 |

0.4's epochs took about 444 s on 16,667 rows; 0.5's took 1.6 to 1.9 times as
long on 1.56 times the rows and a 1.74 times larger dev.

**The candidate was chosen on dev, before any test score.** The rule was
written down (`ml/tags_en/CANDIDATE_RULE.txt`, 09:52) before seed 13
finished: the seed with the higher dev macro-F1 in its `best.json`, the
training's own criterion. Seed 13 won by 0.0019, which is less than the range
between seeds, so either seed would do. Only seed 13 was then scored on test,
gold and the English and #504 sets.

Dev, offline (the colour head's argmax on the saved PyTorch outputs, before
the served rule's threshold and guards):

| Dev set | 0.4, seed 2026 (served) | 0.4, seed 13 | 0.5, seed 2026 | 0.5, seed 13 (candidate) |
|---|---|---|---|---|
| Hebrew dev (2,612): accuracy | 92.9% | 93.9% | 93.3% | 93.2% |
| Hebrew dev: macro-F1 | 0.926 | 0.934 | 0.927 | 0.930 |
| English dev twins (1,928): accuracy | 64.9% | not run | 90.3% | 89.7% |
| English dev twins: macro-F1 | 0.604 | not run | 0.900 | 0.901 |

## Labelling rulings

The rulings name the written rule (`prompt_v3`, its rulings in
`PROMPT_CHECK_LOG.json` and `gold_rulings.json`) that answered each doubt.
All 18 disagreements went to the second labeller; five of them changed the
derived colour.

**The five that changed the colour:**

- **"Thai soda" in a soft-drinks list: green (G3), not red.** The input is
  judged "from how the dish is normally made in Israeli restaurants"; on an
  Israeli menu "soda" is soda water.
- **Beef grilled in a sauce the menu calls "sweet & savory": red (R3).**
  Fact 4's head is sugar "cooked, glazed or marinated into the core"; the
  fact accepts the text's own word ("a sauce the text says is thickened with
  flour"). Ruling 3's closed list is for sauces whose sweetness the text does
  not state.
- **Two bottled Korean spicy sauces with no description: yellow (Y6), not
  red.** List C is closed (rulings 1 and 3) and the name is not on it, and
  the text does not call the sauce sweet, so it is a sauce "in which sugar …
  is common": `check_sugar_or_starch`.
- **Fried chicken wings with a sauce to choose: yellow (Y3), not red.** The
  `check_coating` flag covers "fried" with no word about a coating, "also
  wings"; the wings are not `coated`. One sauce option is not on list C
  (ruling 2), so fact 11 gives a way out.

**Thirteen that changed only the facts, flags, rule code or item type:**

- Pad thai and tteokbokki with a sauce choice or a list-C sauce cooked in
  (six dishes): every true fact is listed also on a red dish (ruling 4), so
  `sweet_sauce_separable` (fact 9) or `sweet_or_starch_cooked_in` (fact 4)
  is added. A lunch box with the same tteokbokki sauce choice: the same.
- Coated fried chicken (three dishes): no `gray_keto` and no check flag; the
  approved coated examples (both schnitzels) carry none, and a check flag is
  set "only when the question is real".
- A soju with a flavour choice that includes "no flavor": `carb_choice` with
  a way out (facts 7 and 11), not `adjustable_drink` (fact 10 is a change to
  the drink as served).
- A grocery bundle of tea bags and sweetened matcha-latte sticks: a deal
  with no keto main and a fixed carb component (R6), not a carb body (R1).
- Ten packs of one kind of mochi: a `dish`, not a `deal` (count changes
  nothing).

**Doubts both labellers answered the same way** (the main ones):

- Curry or stir-fry on rice or noodles: "Curry served on rice" →
  `carb_base_or_topping` + `check_sugar_or_starch`; rice beside it →
  `fixed_carb_side`. Rice implied only by a "RICE" heading was read as
  served (the category is part of the text); rice not written anywhere was
  not assumed (fact 6).
- Noodles in a soup and glass noodles in a salad: `carb_base_or_topping`
  (fact 8); soba noodles as the base of a salad: `carb_body`.
- Egg rolls and spring rolls, som tam, fried rice: list A.
- Kimchi and dressed cabbage or cucumber salads sold by weight: `dip` with
  `check_sugar_or_starch` (the flag list's cabbage salad).
- A bottled sauce the text calls sweet, or one named on list C (teriyaki,
  gochujang): its sugar is the body (`carb_body`, R5).
- Tom yum, tom kha, larb, Thai curries: always `check_sugar_or_starch`;
  "house sauce" and unspecified stir-fry sauces: the same.
- Groceries were labelled by their content; "Lite" drinks described as sweet
  are sweetened drinks, "zero" drinks `gray_keto`.

The second labeller marked 48 dishes unsure and the first 43.

## Reproducing

The scripts are under `ml/tags_en/scripts/` on the owner's machine (not in
git: they name local paths and print dish text for inspection). Fetching
and the backend imports use the backend's virtual environment (`httpx`);
training and the PyTorch outputs use `ml/.venv`, unchanged.

1. `fetch_train_en.py --splits train dev`, then `--splits test --shuffle 559
   --limit 47 --skip` the three venues of #550's pairs: the English raw
   files, 3 s apart, logged in `ml/tags_en/fetch_log.jsonl`.
2. `fetch_native_en.py` over the 55 venues of `ml/tags_en/native_order.txt`:
   the English-written venues.
3. `build_twins.py validate`, then `build_twins.py`: the twins and the drop
   table above (`twins_report.json`).
4. `build_native_pool.py 200`: the 217 native dishes to label;
   `labels_first.py` (first labeller) and the second labeller's
   `labels_second.jsonl` (brief: `second_labeller_brief.md`);
   `finalize_native.py`: the rulings and the native training rows.
5. `build_data.py`: `train_data_en.jsonl` and its report.
6. `run_queue_en.ps1`: both seeds, one at a time, with `train_tags.py
   --version v2 --heads tags --seed <seed> --data <train_data_en.jsonl>
   --tag en_r1 --mix-strip`.
7. `after_train.sh dev`, then `after_train.sh candidate 13`: offline dev
   numbers, test and gold outputs of the candidate, the export
   (`ml/tags/export_onnx.py --model-version 0.5`, with its parity checks)
   and every served-path score (`eval_bundle.sh`, `eval_en_twins.sh`).
8. `compare.py 0.4 0.5`: the tables above.
