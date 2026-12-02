# The served Keton pipeline, scored (#533)

Run on 2026-12-02 on one Windows laptop, CPU only, with
`backend/tools/model_eval.py`. Nothing left the machine: no network call, no
labeller, no model but the local bundle. This page holds numbers only; no
dish text or label is in git.

## The bundle

| | |
|---|---|
| Version | `keton` 0.4, restaurant mode (label set `v2`), text format `1` |
| Run | `tags_v2_tags_r1/seed_2026` (trained with `mix_strip`) |
| `model.onnx` sha256 | `aa8e32c158b2e4ff086b20c06bed2171dfaa53a4da655327ce46a63523fb5135` (equals the card) |
| `tokenizer.json` sha256 | `becd1e4f4de2611317d0a5d5366a7cf8b5e56560ebe43ccab753198318927bcf` (equals the card) |
| Card settings | temperature 4.078, green threshold 0.82 (fitted on dev) |

The served rule: a dish is green only when the colour head says green with a
calibrated probability of at least 0.82, the rule head's code starts with
`G` and the soft tree (without forbidden combinations) says green. A green
that fails is a plain yellow with `unsure: true`. The composer also turns a
green that has a kitchen-check flag over its threshold into a yellow (not
unsure).

## The checks

| Check | dev (2,612) | test (2,644) | gold (130) |
|---|---|---|---|
| Text: served text built from the raw Wolt file, against the training text | 2,612 built, **0 differ** | 2,644 built, **0 differ** | 130 built, **0 differ** |
| Logits, largest absolute difference: colour | 4.8e-5 | 1.3e-4 | 3.9e-5 |
| Logits: rule / type / facts / flags | 3.8e-5 / 4.0e-5 / 3.8e-5 / 2.2e-5 | not saved | not saved |
| Argmax changes, every saved head | 0 | 0 | 0 |
| Facts and flags on/off at the card's thresholds | 0 cells change | not saved | not saved |
| Colour head reproduces the offline numbers | equal to the card's `dev_metrics` (accuracy, macro-F1, confusion, green counts) | equal to `R2_EVAL.json` `r1/v2/seed_2026` `full` (accuracy, macro-F1, green counts) | equal to the same entry |
| Served verdicts = reference verdicts (`derive.py` + `decide.py`) on the served logits | 0 of 2,612 differ | 0 of 2,644 differ | 0 of 130 differ |
| Reference on the saved PyTorch logits | 0 differ | 0 differ (colour saved, other heads served) | 0 differ (same) |
| Greens the composer's check-flag rule turns yellow | 1 | 0 | 0 |
| Every `modifiable` has a `modification`; no `notADish` in `dishes` | 0 problems | 0 problems | 0 problems |
| End to end on the served text | nothing to rerun (texts equal) | same | same |
| Result | PASS | PASS | PASS |

The saved outputs for test and gold (`r2out_full.npz`, written by
`ml/tags/r2_eval.py`) hold only the colour head, and no `outputs_test.npz` or
`outputs_gold.npz` exists. So on test and gold the rule, type, facts and
flags heads were compared with nothing saved; dev (`dev_outputs.npz`) has
all five heads and they agree. The text check compares with the raw files
training read (`ml/newdata/menus`), not with a fresh fetch from Wolt.

## The colour head alone (the offline reference)

| | test | gold |
|---|---|---|
| Accuracy | 2,401 / 2,644 = 90.81% | 123 / 130 = 94.6% |
| Macro-F1 | 0.8950 | 0.7050 |
| Green precision | 209 / 234 = 89.3% | 17 / 17 |
| True greens shown green | 209 / 277 = 75.5% | 17 / 20 |
| Red called green | 6 | 0 |
| Confusion (rows = label G/Y/R/N) | `[[209,41,27,0],[18,741,55,1],[6,86,1367,0],[1,0,8,84]]` | `[[17,2,1,0],[0,59,4,0],[0,0,47,0],[0,0,0,0]]` |

## The served rule: first measurement on test

The green threshold and the agreement rule were never measured together on
test before this run. Intervals are 95% Wilson.

| | test | gold | dev (threshold fitted here) |
|---|---|---|---|
| Accuracy | 2,374 / 2,644 = 89.8% (88.6–90.9%) | 122 / 130 = 93.8% (88.3–96.8%) | 2,407 / 2,612 = 92.2% |
| Macro-F1 | 0.8748 | 0.6956 | 0.9143 |
| Green precision | **176 / 191 = 92.1% (87.4–95.2%)** | 16 / 16 = 100% (80.6–100%) | 201 / 208 = 96.6% |
| True greens still shown green | 176 / 277 = 63.5% (57.7–69.0%) | 16 / 20 = 80.0% (58.4–91.9%) | 201 / 275 = 73.1% |
| Red called green | **3** | 0 | 2 |
| Yellow called green | 12 | 0 | 5 |
| Unsure share | 43 / 2,644 = 1.6% (1.2–2.2%) | 1 / 130 = 0.8% | 40 / 2,612 = 1.5% |
| … of the unsure, labelled green | 33 | 1 | 24 |
| … of the unsure, labelled red | 3 | 0 | 10 |
| Confusion (rows = label G/Y/R/N) | `[[176,74,27,0],[12,747,55,1],[3,89,1367,0],[0,1,8,84]]` | `[[16,3,1,0],[0,59,4,0],[0,0,47,0],[0,0,0,0]]` | `[[201,58,16,0],[5,747,51,0],[2,70,1367,0],[0,0,3,92]]` |

What the rule does on test, against the colour head alone: it moves 43
greens to unsure yellow. 33 of them were truly green, 6 truly yellow, 3
truly red and 1 not a dish. Green precision goes from 89.3% to 92.1%, red called green from 6
to 3, and the true greens shown green from 75.5% to 63.5%. Accuracy drops
from 90.8% to 89.8%, because an unsure yellow counts as wrong for a true
green. Test precision (92.1%) is below dev's (96.6%), where the threshold
was fitted; the dev figure is optimistic by construction.

## Verdict for switching Keton on (#536)

**PASS.** The served path answers exactly like the trained model on every
dish checked: equal texts, logits within 1.3e-4 with no decision change,
and served verdicts equal to the reference on 100% of dev, test and gold.
What users get on test is the served rule's numbers above: green
precision 92.1% (176/191), 3 red dishes called green, 1.6% unsure.

To rerun: see "Scoring the served Keton path" in `backend/README.md`.
