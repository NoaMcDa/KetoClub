# Keton (`backend/app/model/`)

Keton is our own dish classifier. It runs on the server only, on the processor,
from an ONNX file (D31). Version 0.5.1 is the one chosen (D43). The folder is pure:
no web, HTTP or database code, and only `runtime.py` imports `onnxruntime` and
`tokenizers`, inside its loader. Tests check both.

## The bundle

- It is three files, `model.onnx` (563 MB), `tokenizer.json` and `model_card.json`,
  in the folder that `MODEL_BUNDLE_PATH` names. It is never committed. Tests build a
  small stand-in (`tests/keton_bundle.py`).
- It is pinned by `MODEL_BUNDLE_VERSION` and `MODEL_BUNDLE_SHA256`, the checksum of
  the card, which holds the checksums of the other two. A bundle that does not match
  is not loaded: the server starts, and the rules answer.
- `tools/fetch_model_bundle.py` downloads it. `docs/MODEL_RELEASE.md` is the way to
  release or roll back a version.
- **A new bundle needs a new version in its card.** The version is part of the
  analysis cache's key. Without a new one, the old verdicts are served for 7 more
  days.
- The loader refuses a card whose `text_format_version` is not
  `TEXT_FORMAT_VERSION` (`dish_text.py`). The text built for a dish is the same, byte
  for byte, as in training. A change to it means training again.

## Its words

- Keton writes no text. Its sentences are templates in the app's
  `lib/utils/constants.dart`, which reach the server in `app/keto/vocabulary.json`.
  A wording change is a Dart change and the golden steps in `/CLAUDE.md`.
- `word_bank.json` must hold every word of the rules' vocabulary, with the facts it
  explains, written by hand. `uv run python tools/word_bank_seed.py`, run in
  `backend/`, prints the missing ones.
- `copy_fingerprint.py` hashes both files into the cache key, so a change of wording
  retires the cached analyses by itself. Never raise the schema version for one. It
  does not reach the menus already stored for the map.

## Its input and its limits

- Every source is turned into one dish input, checked by `validate` in
  `dish_input.py`. A new source needs a converter in `sources/`, an entry in
  `CONVERTERS`, a fixture test and a place in `KETON_SOURCES`. A source with no
  converter gets the rules.
- One request reads at most `KETON_MAX_DISHES` (110) dishes. The rest are judged in
  the background after the answer (D38), where a job never takes a place that a live
  request wants. The Cloud Run settings turn that second pass off (D59).
- The training code is in `ml/`, and the verdict trees here are copies of
  `ml/tags/derive.py` and `decide.py`.
- Everything measured so far is from one desktop: `docs/KETON_BUDGET.md`,
  `docs/KETON_EVAL.md`, `docs/KETON_0_5_1.md`.
