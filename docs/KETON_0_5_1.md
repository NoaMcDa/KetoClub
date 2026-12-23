# Keton 0.5.1: the serving bundle since 2026-12-10 (#538)

Keton 0.5.1 replaced Keton 0.4 as the bundle the backend serves on
2026-12-10, by the owner's decision (`architecture.md` D43). It is the first
bundle released by the whole runbook (`docs/MODEL_RELEASE.md`): gate filled
in, signed off, published, fetched back, pinned, confirmed on `/v1/health`,
and a rollback rehearsed. This page holds numbers and ids only: the data,
labels, runs and evaluation outputs are under `ml/tags_051/`,
`ml/tags_en/eval/0.5.1/` and `ml/runs/tags_v2_tags_051/` on the owner's
machine and are not in git.

## The bundle

| | Keton 0.4 (the rollback) | Keton 0.5.1 (serving) |
|---|---|---|
| Tag in the private repository `keton` | `keton-0.4` | `keton-0.5.1` |
| `MODEL_BUNDLE_SHA256` (sha256 of `model_card.json`) | `5902f90009a254696caa1892c3af237ff5acd897383ac20318839dbd57ec3558` | `c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f` |
| `model.onnx` sha256 | `aa8e32c1…f5135` | `db06c6b6232a9442d245812d1669b8e339c08f5d24e8274a4e45800215cd4f18` |
| `model.onnx` size | 563,156,934 bytes | 563,156,934 bytes |
| `tokenizer.json` | `becd1e4f…27bcf` | the same file |
| Training run | `tags_v2_tags_r1/seed_2026` | `tags_v2_tags_051/seed_2026` |
| Data file sha256 | `d46355d9…5c74c` | `f9b8b952…943eb` (`train_data_051.jsonl`) |
| Dev rows, best epoch | 2,612, 8 | 6,214, 8 |
| Temperature | 4.078 | 4.334 |
| Green threshold | 0.82 | 0.79 |
| Text format | 1 | 1 |

The address is `https://huggingface.co/<account>/keton/resolve/keton-0.5.1`
(the owner's account; the repository is private). The upload is the
repository's commit titled `keton-0.5.1`, which the tag `keton-0.5.1`
points to; `keton-0.4` still serves the 0.4 files.

## What changed from 0.4

Only the data and the numbers fitted on dev. The base model
(`jhu-clsp/mmBERT-small`), the architecture, the text builder, the export
and the training settings are 0.4's.

- **Plain drinks, labelled** (`ml/tags_051/PLAN.md`): a pool of 4,246 plain
  drinks, labelled by two Claude Code labeller agents each alone and an
  arbiter agent where they differed (nothing left the machine), then the
  owner's drink rulings applied to every text no written rule covered (543
  texts, 55 changed: `ml/tags_051/RESULT.md` §1). 468 drinks whose name and
  description no training row carries were held out for scoring.
- **English twins** of the training dishes, as in 0.5
  (`docs/KETON_0_5_ENGLISH.md`), kept for the new drinks too.
- **The data file**: 40,451 rows (train 30,094, dev 6,214, test 3,868, gold
  210); 2,137 Hebrew drinks and 1,952 English twins added to train, 876 and
  798 to dev. No venue in two splits, no approved dish in train, no
  training text equal to an evaluation text.
- **The candidate rule was written before training**: of seeds 2026 and 13,
  the one with the higher dev macro-F1. Seed 2026 (0.9421 against 0.9399)
  was chosen and was the only one scored on test, gold and the other sets,
  once.

Keton 0.5 (`docs/KETON_0_5_ENGLISH.md`) passed rows 1 to 8 and showed
sugary drinks green; it was never published or pinned. 0.5.1 is 0.5's data
plus the labelled drinks. English menus are still answered by the rule
engine (D40); the English numbers below are for information.

## The gate

Filled in on 2026-12-09 against the serving `keton-0.4`, signed off by the
owner on 2026-12-10. Row 4 and 5's rule ("the candidate's 95% Wilson
interval overlaps the serving bundle's or lies above it") was confirmed by
the owner as written in the same decision.

| # | Check | Serving (0.4) | Candidate (0.5.1) | Result |
|---|---|---|---|---|
| 1 | Parity | recorded at its release | card flags batch 1, batch 8, tokenizer all `true`; `model_eval.py` `PASS` on test and on gold | pass |
| 2 | Gold, correct of 130 | 122 | 124 | pass |
| 3 | Gold, red called green | 0 | 0 | pass |
| 4 | Test, green precision | 176 / 191 = 92.1% (87.4–95.2) | 192 / 208 = 92.3% (87.9–95.2) | pass (intervals overlap) |
| 5 | Test, accuracy | 2,374 / 2,644 = 89.8% (88.6–90.9) | 2,403 / 2,644 = 90.9% (89.7–91.9) | pass (intervals overlap) |
| 6 | Text format | n/a | card `1`, `TEXT_FORMAT_VERSION` `1` | pass |
| 7 | Card fields | n/a | `missing: none` | pass |
| 8 | Approved dishes | n/a | `170 approved, 0 in train`; data sha256 equal to the card's | pass |
| 9 | A red dish shown green | 20 of 1,894 red | 7 of 1,894 red (4 new, 17 fixed), p = 0.9993 | pass |

**Row 9 by set** (red dishes shown green, 0.4 → 0.5.1; new / fixed; p):

| Set | Dishes | Red | 0.4 | 0.5.1 | New | Fixed | p |
|---|---|---|---|---|---|---|---|
| Held-out drinks | 468 | 295 | 16 | 5 | 3 | 14 | 0.9988 |
| English 100 (#550) | 100 | 45 | 0 | 0 | 0 | 0 | 1.0000 |
| Hebrew test | 2,644 | 1,459 | 3 | 2 | 1 | 2 | 0.8750 |
| 10bis sample (#504) | 100 | 60 | 1 | 0 | 0 | 1 | 1.0000 |
| Website sample (#504) | 100 | 35 | 0 | 0 | 0 | 0 | 1.0000 |
| All sets | 3,412 | 1,894 | 20 | 7 | 4 | 17 | 0.9993 |

**The four new red dishes shown green**, by id (item type): held-out
drinks `bal-abait/c4d580cae0cc4ba82bc0e375`,
`pizza-shalachmech/2c8405815e2b0a53d1add0f4`,
`pizza-shalachmech/b578245a1bf7c6ab33fcdf27` (drinks); Hebrew test
`salome/d27a1fed0e968897c70014f9` (a dish).

**Other sets, correct of all** (`ml/tags_en/scripts/compare.py 0.4 0.5
0.5.1`): English 100, 54 → 74; English twins of test, 799 → 1,116 of
1,224; 10bis sample, 86 → 94 of 100; website sample, 67 → 70 of 100; the
Hebrew side of #550's 142 pairs, 124 → 122.

## Drinks: 0.4, 0.5 and 0.5.1

Served verdicts on labelled drinks; an unsure yellow is not green.

| Set | Measure | 0.4 | 0.5 | 0.5.1 |
|---|---|---|---|---|
| Held-out drinks (468) | green drinks shown green, of 170 | 69 | 112 | 155 |
| | red drinks shown green, of 295 | 16 | 79 | 5 |
| | red drinks shown red, of 295 | 224 | 139 | 285 |
| 10bis sample | green drinks shown green, of 10 | 5 | 9 | 10 |
| | red drinks shown green, of 16 | 1 | 8 | 0 |
| English 100 | green drinks shown green, of 16 | 1 | 7 | 9 |
| | red drinks shown green, of 11 | 0 | 2 | 0 |
| Websites | green drinks shown green, of 10 | 1 | 1 | 0 |
| | red drinks shown green, of 3 | 0 | 0 | 0 |
| Hebrew test | green drinks shown green, of 4 | 0 | 0 | 0 |
| | red drinks shown green, of 21 | 0 | 2 | 0 |
| Four sets together | green drinks shown green, of 40 | 7 | 17 | 19 |
| | red drinks shown green, of 51 | 1 | 12 | 0 |

0.5.1 keeps 0.5's gain on green drinks and removes its cost.

## Known weaknesses

- **Website drinks: 0 of 10 green drinks shown green** (0.4: 1 of 10). The
  website sample did not move with the drink labels; a keto-safe drink on a
  restaurant's own site is still shown yellow or red.
- **One more dish shown green on gold that is not green.** On gold 0.5.1
  shows 17 dishes green, 16 of them labelled green (0.4: 16 of 16). The
  extra one is labelled yellow, not red, so row 3 holds; a user is told to
  order as is a dish the label would have them modify.
- **Four red dishes newly shown green** (above): three drinks of the
  held-out set and one Hebrew test dish. Row 9 passes because 17 others
  were fixed.
- **The Hebrew side of #550's pairs** fell from 124 to 122 of 142, and
  against 0.5 the English twins of gold fell from 75 to 71 of 79, true
  greens shown green there from 14 to 8 of 14.
- Readings of the drink rulings the owner may want to look at are listed in
  `ml/tags_051/RESULT.md` §1 (for example "Monster Ultra" is labelled red
  because its name has no zero word).

## Latency

The runbook's budget check (`docs/MODEL_RELEASE.md` §3): the generated
60-dish menu (seed 532) at the default settings (batch 1, 1 thread), whose
recorded median is 5.94 s on this desktop (`docs/KETON_BUDGET.md`); the
test fails past three times that, 17.82 s. Same Intel Core i7-10700 (16
logical processors), **shared with other agents' work while measuring**, so
the absolute numbers are about twice the recorded ones; the comparison
between the two bundles is what counts. The graphs have the same size and
architecture.

| Run, 2026-12-10 | CPU load while it ran (median of samples) | Keton 0.4 | Keton 0.5.1 |
|---|---|---|---|
| `KETON_BUDGET_BUNDLE=… pytest tests/test_model_budget.py` (5 runs each, one bundle after the other) | about 84% | passed (56 s for the test) | passed (73 s for the test) |
| Side by side, one process, both loaded, 10 runs each, order alternated per round | 84% (28–100%) | median 11.50 s (8.56–18.38) | median 11.00 s (8.06–17.33) |
| The same, an earlier round | 91% (59–100%) | median 13.56 s (10.55–15.66) | median 14.70 s (9.48–16.09) |

The two bundles are equal within the noise of a loaded machine (0.5.1
4% faster in one round, 8% slower in the other), and both stay inside
the budget. On the local backend the invented 11-dish menu took 1.4 s
with 0.5.1 and 1.9 s with 0.4, each a cache miss, one request each.
A quiet-machine rerun would bring the absolute numbers back to the
recorded scale; it was not possible during this release.

## The release, 2026-12-10

Published, fetched, pinned, confirmed and rolled back as recorded in
`docs/MODEL_RELEASE.md` §7.
