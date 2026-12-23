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
13. **`tags/export_onnx.py`**: one run exported to the bundle the backend
    serves (see "Exporting Keton" below).

Round 2 (`r2_*.py`, `plan_round2.py`, `tree_vs_head.py`) and the HTML report
helpers (`report.py`, `step5_page.py`, `step9_report.py`) are not committed.

**`train_data_r2.jsonl`, the data file of the `_r2` and `_r3` runs, has no
builder script**: nothing under `ml/tags/` writes it, so those runs cannot be
rebuilt from this folder.

## The Wolt and 10bis code this data came from

Keton was trained on dishes of Wolt menus. D69 deleted the app's and the server's
code for Wolt and 10bis menus. The last commit that has it is

```
fb41be2e7a00f89d13a8f9f9d4b45a2d58df79b4
```

**What the training data needs.** `tags/step1_items.py` is still here and reads
the raw Wolt menus by itself, so building and training need none of the deleted
files. What does need them is checking new data against the served path: that a
raw Wolt menu becomes the same dish text on the server as in training.

| Deleted file | What it did |
|---|---|
| `backend/app/platforms/` (`wolt_menu.py`, `tenbis_menu.py`, `_dart.py`) | A raw Wolt or 10bis menu to a `Menu` |
| `backend/app/model/sources/wolt.py`, `tenbis.py` | That `Menu` to Keton's dish input |
| `backend/tools/build_dish_text_fixture.py` | Wrote `dish_text_rows.json` from raw menus with `step1_items.py` and `step8_data.py` |
| `backend/tools/model_eval.py`, checks 1 and 8 (`--menus`) | Compared the served text with the training text |
| `backend/tools/model_bench.py`, `gold --menus` | Counted the tokens of the raw menus |
| `backend/tests/fixtures/golden/wolt_menu.json`, `tenbis_menu.json`, `test/fixtures/wolt_*.json`, `tenbis_*.json` | The invented menus the code was tested on |
| `lib/services/menu/wolt/`, `lib/services/menu/tenbis/` | The Dart originals |

**To bring them back for a check**, make a separate worktree and leave this one
alone:

```bash
git worktree add ../with-platform-code fb41be2e7a00f89d13a8f9f9d4b45a2d58df79b4
```

Run the tools there. To bring one file back into a branch:

```bash
git checkout fb41be2e7a00f89d13a8f9f9d4b45a2d58df79b4 -- backend/app/platforms
```

A converter then needs its line in `CONVERTERS`
(`backend/app/model/sources/__init__.py`) again. The app must not read Wolt or
10bis menus (D39, D61), whatever comes back here.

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

## Tests

Neither needs weights, data or a network:

```bash
ml/.venv/Scripts/python.exe -m pytest ml/tags
# or, without pytest:
ml/.venv/Scripts/python.exe -m unittest discover -s ml/tags -p "test_*.py"
```

`test_step9_fit.py` checks `step9_metrics.fit` (the three numbers fitted on
dev) on synthetic logits; `test_export_onnx.py` checks the card writer on a
fake run folder and the export's refusals.

## Exporting Keton (#515)

```bash
ml/.venv/Scripts/python.exe ml/tags/export_onnx.py \
    --run ml/runs/<run>/seed_<n> --out <empty folder> [--name keton] [--model-version 0.4]
```

The run folder has no default. The script refuses a `--heads base` run, a run
with no `best.pt` or no `dev_outputs.npz`, and an `--out` that is not empty. It
writes exactly three files, the bundle the backend serves:

- `model.onnx`: one **fp32** graph. There is no quantisation, now or as an
  option. Inputs `input_ids` and `attention_mask`, int64, `[batch, sequence]`,
  both axes dynamic (no `token_type_ids`). Outputs `colour`, `rule`, `type`,
  `facts`, `flags`, each `[batch, width]`, raw logits; the mean pooling over
  the mask is inside the graph.
- `tokenizer.json`: the run's `tokenizer/tokenizer.json`, copied.
- `model_card.json`: see below. Written only when both parity checks pass.

Parity, inside the script: 512 dev dishes drawn with seed 515, ONNX Runtime
against PyTorch on the CPU, at batch 1 and at batch 8 with padding. Every
logit within 1e-3; the same argmax for `colour`, `rule` and `type`; every fact
and flag on the same side of its threshold. Then the tokenizer: the ids of
`tokenizers.Tokenizer.from_file` (with `enable_truncation(max_length)`) equal
`AutoTokenizer`'s on the same dishes and on one text longer than 1,024 tokens.
On a failure it prints the largest difference per head and exits 1.

Recorded decisions:

| | |
|---|---|
| Exporter | `torch.onnx.export` with `dynamo=False` (the TorchScript exporter), not `optimum`: `TagModel` is a custom five-output module |
| Opset | 17 |
| Attention traced | `eager` (the model is switched to it for the trace only; parity is against the model as loaded, `sdpa`) |
| Libraries | torch 2.6.0, transformers 4.57.6, tokenizers 0.22.2, onnx 1.17.0, onnxruntime 1.20.1 |
| Size of `model.onnx` | **owed**: not exported yet (the weights alone are 563 MB, 140,657,706 parameters) |

**Not verified yet.** `onnx` and `onnxruntime` are not installed in the
training virtualenv, so no graph has been written and no parity check has run.
A trace of a round-1 run (`tags_v2_tags/seed_13`) converted every operator at
opset 17 and stopped only at serialisation (`Module onnx is not installed!`).
The opset, the dynamic axes at lengths 1 to 1,024 with the encoder's local
attention, and the versions above are therefore unproven until the export
runs. Which run folder is Keton 0.4 is the owner's open decision (#515).

### The model card

`model_card.json` holds every list and number the serving code needs; #517
(decision) and #522 (runtime) read it. A complete example with **invented
numbers** is `tags/fixtures/model_card_example.json`, and
`test_export_onnx.py` checks that a written card has exactly its structure.
Its temperature, thresholds and green threshold are fitted by
`step9_metrics.fit` from the exported run's own `dev_outputs.npz` and the dev
rows of its own data file, never read from `EVAL.json` (which keys runs
without their `--tag` suffix and has no numbers for the suffixed runs).

| Field | Meaning |
|---|---|
| `schema` | `1`. Raised when a field is added, removed or changes meaning |
| `name`, `version` | `"keton"`, `"0.4"`: the engine stamp `ModelEngine {kind: "model", model, version}` |
| `mode` | `"restaurant"` for a `v2` run, `"delivery"` for `v3` |
| `label_set` | `"v2"` or `"v3"`, the training label set behind `mode` |
| `precision` | always `"fp32"` |
| `base_model` | `"jhu-clsp/mmBERT-small"` |
| `inputs` | `[{name, dtype: "int64", shape: ["batch", "sequence"]}]` for `input_ids`, `attention_mask`, in feed order |
| `outputs` | the five heads in graph output order: `{name, activation, labels}`. `colour` softmax (after dividing by `temperature`) over `orderAsIs, modifiable, nonKeto, notADish`; `rule` softmax over the 16 (`v2`) or 17 (`v3`) codes; `type` softmax over the 5 item types; `facts` sigmoid, 12 names; `flags` sigmoid, 5 names. The output width equals the length of `labels` |
| `temperature` | divides the colour logits before the softmax (bounded fit on dev, 0.5 to 10) |
| `thresholds` | `{name: t}` for the 12 facts then the 5 flags, in label order: true when `sigmoid(logit) >= t`. Grid 0.05 to 0.95 by 0.05; 0.5 when dev had no positive |
| `green_threshold` | the automatic green threshold: a green head stays green only when its calibrated green probability is at least this (grid 0.30 to 0.99 by 0.01, best F0.5 of green on dev). Used together with the agreement rule (#517) |
| `max_length` | `1024`: truncate on the right to this many tokens, special tokens included |
| `pooling` | `"mean"` (inside the graph; informative) |
| `text_format_version` | `"1"`: the text is `step8_data.text_of` over `step1_items.text(groups, marked=True)`, with the paid optional groups kept (#521 names the same value) |
| `tokenizer` | `{file, sha256, pad_token, pad_token_id, padding_side, truncation_side}`: pad a batch on the right with `pad_token_id` and mask 0 |
| `training` | `{run, data_file, data_sha256, dev_rows, mix_strip, best_epoch}`: which run and which training rows file (its sha256) the card was fitted from |
| `dev_metrics` | the colour head on dev, calibrated: `n`, `accuracy`, `macro_f1`, `f1_`/`recall_`/`precision_` per label, `green_verdicts`, `green_correct`, `green_precision`, `red_called_green`, `yellow_called_green`, `confusion` (rows truth, columns prediction, label order), `ece_raw`, `ece_calibrated`, `green_after_threshold` |
| `onnx` | `{file, sha256, bytes, opset, exporter, attention}` of `model.onnx` |
| `parity` | the parity run: `dishes`, `tolerance`, `seed`, `batch_1` and `batch_8` (`max_abs_diff` and `decision_changes` per head, `passed`), `tokenizer` (`texts`, `mismatches`, `long_text_tokens`, `long_text_truncated_to`, `passed`) |
| `libraries` | the versions of torch, transformers, tokenizers, onnx, onnxruntime and numpy that exported it |

## Publishing the bundle (#520)

Decided by the owner on 2026-12-02. The three files the export writes are
published, as they are, to a **private** Hugging Face model repository named
`keton` under the owner's account: not public, not a GitHub release, and
not as an archive. They sit at the repository root, and each version is one
git tag named after the card, `keton-<version>` (the first `keton-0.4`); a
tag is never moved or reused. **No licence is chosen**: it matters only if
the repository is made public later, and must be decided before that. The
checksum the backend pins (`MODEL_BUNDLE_SHA256`) is the sha256 of
`model_card.json`, which records the sha256 of the other two files, so it
covers all three.

The backend fetches a version from
`https://huggingface.co/<account>/keton/resolve/keton-<version>` with a read
token (`MODEL_BUNDLE_TOKEN`). To roll back, it points at the previous tag
and pins the previous card. The upload commands, the settings and the
fetch tool are in `backend/README.md`, "Publishing a bundle". Weights are
never committed to git.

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
