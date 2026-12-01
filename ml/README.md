# Keton: the trained dish classifier

This folder holds the code that defines **Keton**, the dish classifier the
backend will serve (epic #511), and the decisions it makes. Only code is in
git: no menu, label, training row, run or weight is. Nothing here is part of
the app or the backend, and neither `tool/check.sh` nor `backend/check.sh`
runs it.

## What Keton is

Keton is one **mmBERT-small** encoder (`jhu-clsp/mmBERT-small`) with **five
heads** on the same pooled vector (`train_tags.TagModel`):

| Head     | Output                                                        |
|----------|---------------------------------------------------------------|
| `colour` | the verdict: `orderAsIs`, `modifiable`, `nonKeto`, `notADish` |
| `rule`   | the rule code that gives the verdict (`G1` ... `N1`, `R7`)    |
| `type`   | the item type: dish, dip, drink, deal, not a dish             |
| `facts`  | twelve independent yes/no facts about the dish                |
| `flags`  | five kitchen-check and caution flags                          |

The input is four fields, one per line (`step8_data.text_of`): category, dish
name, description, and the options text with a mark on each choice group
(`step1_items.text`): `[בחירת חובה]` for a mandatory choice,
`[תוספת אופציונלית בתשלום]` for an optional group in which every option costs
money, and no mark otherwise.

There are **two label sets**, one model per set, derived from the same facts
and flags by the two decision trees in `derive.py`:

- **`v2`, restaurant mode**: a dish that needs a change is `modifiable`,
  because the diner can ask the waiter.
- **`v3`, delivery mode**: a dish that needs a change is `nonKeto` (rule `R7`)
  unless the menu itself offers the keto option, because a delivery order
  cannot be talked through.

The verdict served is decided from the heads, not the colour head alone:
`step9_metrics.py` fits on dev a temperature for the colour head, a threshold
per fact and per flag, and a green threshold; `decide.py` applies the tree to
the predicted probabilities (`soft_tree`, `map_tree`); and `decide_eval.py`'s
`routes` holds the "green only when the colour head, the rule head and the
soft tree all say green" rule.

## The pipeline

In order. **Committed** files are in bold; the others stay on the machine
that trained Keton (see below).

1. **`tags/step1_items.py`**: one item file from the labelled Wolt dishes, the
   options text rebuilt from the raw menus with the two group marks
   (`groups_of`, `text`).
2. `tags/step1_tokens.py`: input length in tokens.
3. `tags/step2_split.py`: one fixed train/dev/test split by brand group.
4. **`tags/derive.py`**: the facts, flags and item types, the consistency
   checks, and the two decision trees (`derive`), with a 22-row unit table.
5. `tags/step4.py`, `tags/step4_log.py`, `tags/make_prompts.py`: the
   labelling prompt checked against the approved dishes.
6. `tags/step5.py`, `tags/step6.py`: the full labelling run (facts and flags
   per unique dish) and its statistics.
7. `tags/step7_items.py`: a few synthetic café and bar items for thin rule
   codes, train only.
8. **`tags/step8_data.py`**: the training rows (`text_of`, `strip_paid`, both
   derived labels per dish).
9. **`tags/train_tags.py`**: training (`TagModel`, `LABELS`, `RULES`, `SET`,
   `HEADS`, `MODEL`).
10. **`tags/step9_predict.py`**: the raw outputs of every model on dev, test
    and the approved dishes.
11. **`tags/step9_metrics.py`**: everything fitted on dev (temperature,
    thresholds, green threshold) and every score.
12. **`tags/decide.py`**, **`tags/decide_eval.py`**: the decision from the
    predicted tags, and its comparison with the colour head.

Round 2 (`r2_*.py`, `plan_round2.py`, `tree_vs_head.py`) and the HTML report
helpers (`report.py`, `step5_page.py`, `step9_report.py`) are not committed.

**`train_data_r2.jsonl`, the data file of the `_r2` and `_r3` runs, has no
builder script**: nothing under `ml/tags/` writes it, so those runs cannot be
rebuilt from this folder.

## Commands

From the repository root, with Python 3.12 and `ml/requirements.txt`:

```bash
python -m venv ml/.venv
ml/.venv/Scripts/pip install -r ml/requirements.txt   # bin/pip on Linux/macOS

# The decision trees' unit table. Without APPROVED_170.json (not in git) it
# runs the 22 rows only and says the approved-dish replay was skipped.
ml/.venv/Scripts/python ml/tags/derive.py
```

Every other script reads data that is not in git (`items.jsonl`,
`train_data.jsonl`, `split.json`, the runs under `ml/runs/`) and needs the
machine that holds it:

```bash
python ml/tags/step1_items.py
python ml/tags/step8_data.py
python ml/tags/train_tags.py --version v2 --heads tags --seed 2026
python ml/tags/step9_predict.py      # needs a CUDA GPU
python ml/tags/step9_metrics.py
python ml/tags/decide_eval.py        # also needs report.py (not in git)
```

## What is deliberately not in git

`.gitignore` ignores everything under `ml/` and re-includes the committed
files one by one, so a new data file is never added by accident.

- **Data**: the raw Wolt menus (`ml/newdata/`) and the item, label and
  training-row files (`ml/tags/*.jsonl`): menu text from real venues, and
  hundreds of megabytes.
- **Labels and reports**: every `.json` and `.md` under `ml/tags/`, the
  labeller run folders (`run/`, `run2/`, `r2/`, `syn/`, `prompt_check/`) and
  `reports/`. They quote real dishes.
- **Weights and runs**: `ml/runs/` (checkpoints, `.pt`, `.npz` outputs,
  tokenizers): large binaries, derived from the data above.
- **The earlier trainer**: `ml/train.py`, `ml/configs/`, `ml/eval_slices.py`
  and the `ml/run_*.ps1` queue scripts, by the owner's decision.
- **The handoff files** (`ml/HANDOFF.md`, `ml/tags/HANDOFF.md`): they name
  people and local machine paths. The scripts' docstrings still point at
  `ml/tags/HANDOFF.md` for the step numbers.
- **The approved dishes** (`ml/tags/APPROVED_170.json`): 170 real dishes with
  their venue names.
- **The labelling prompt** (`ml/tags/LABELLING_PROMPT_v1.md`): it quotes forty
  of the approved dishes as examples.

Whether the approved dishes and the labelling prompt are ever committed
(whole, or without names and venues) is the owner's open decision.
