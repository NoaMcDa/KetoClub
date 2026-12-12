"""Export one Keton run to the three-file bundle the backend serves: model.onnx, tokenizer.json, model_card.json.

    ml/.venv/Scripts/python.exe ml/tags/export_onnx.py --run ml/runs/<run>/seed_<n> --out <empty folder>
        [--name keton] [--model-version 0.4]

The run folder is always given: there is no default run. The script

1. refuses a run whose config.json says "heads": "base", or that has no best.pt or no dev_outputs.npz, and an
   --out folder that already holds anything;
2. loads TagModel from best.pt on the CPU in eval mode, fp32, and exports it with torch.onnx.export (the TorchScript
   exporter, opset OPSET) as model.onnx: int64 inputs input_ids and attention_mask, both [batch, sequence] with
   dynamic axes, and five outputs in the order colour, rule, type, facts, flags. The mask-weighted mean pooling is
   inside the graph. Only fp32 is exported: there is no quantisation, now or as an option;
3. copies tokenizer/tokenizer.json from the run folder;
4. checks parity on PARITY_DISHES dev dishes drawn with PARITY_SEED, ONNX Runtime against PyTorch, both on the CPU,
   at batch 1 and at batch 8 with padding: every logit within PARITY_TOLERANCE, the same argmax for colour, rule and
   type, every fact and flag on the same side of its threshold. Then tokenizer parity on the same dishes and on one
   text longer than the max length: tokenizers.Tokenizer.from_file gives the ids AutoTokenizer gives;
5. only when both parity checks pass, writes model_card.json (schema: ml/README.md, "The model card"; a documented
   example with invented numbers: ml/tags/fixtures/model_card_example.json). Its temperature, thresholds and green
   threshold are fitted here with step9_metrics.fit, from this run's dev_outputs.npz and the dev rows of this run's
   data file, never read from EVAL.json (which keys runs without their --tag suffix and skips the suffixed runs).

On a parity failure it prints the largest difference per head, writes no card and exits 1. A refused run exits 2.
Nothing is downloaded: HF_HUB_OFFLINE and TRANSFORMERS_OFFLINE are set before transformers is imported, so the base
model (TagModel.__init__ loads it before the state dict) must already be in the local Hugging Face cache.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import random
import shutil
import sys
from pathlib import Path

import numpy as np

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from derive import FACTS, FLAGS, ITEM_TYPES  # noqa: E402
from step9_metrics import LABELS, RULES, colour, ece, fit, green_after, softmax  # noqa: E402

CARD_SCHEMA = 1                         # bumped when a card field is added, removed or changes meaning
PRECISION = "fp32"
OPSET = 17
EXPORTER = "torch.onnx.export (TorchScript)"
EXPORT_ATTENTION = "eager"              # the attention implementation traced into the graph; parity is against the model as loaded
TEXT_FORMAT_VERSION = "1"               # step8_data.text_of over step1_items.text(groups, marked=True), paid optional groups kept
OUTPUTS = ("colour", "rule", "type", "facts", "flags")
INPUTS = ("input_ids", "attention_mask")
ACTIVATION = {"colour": "softmax", "rule": "softmax", "type": "softmax", "facts": "sigmoid", "flags": "sigmoid"}
MODES = {"v2": "restaurant", "v3": "delivery"}
BUNDLE = ("model.onnx", "tokenizer.json", "model_card.json")
PARITY_DISHES = 512
PARITY_SEED = 515
PARITY_BATCHES = (1, 8)
PARITY_TOLERANCE = 1e-3


class RunRefused(Exception):
    """The run folder or the output folder cannot be exported; the message says why."""


def label_lists(version):
    """The five heads' label lists, in output order."""
    return {"colour": list(LABELS), "rule": list(RULES[version]), "type": list(ITEM_TYPES), "facts": list(FACTS), "flags": list(FLAGS)}


def check_run(run):
    """The run's config.json, or RunRefused when the run cannot be exported."""
    run = Path(run)
    if not (run / "config.json").is_file():
        raise RunRefused(f"{run} has no config.json")
    config = json.loads((run / "config.json").read_text(encoding="utf-8"))
    if config.get("heads") != "tags":
        raise RunRefused(f'{run} is a "heads": "{config.get("heads")}" run; only "tags" runs have the five heads')
    if config.get("version") not in MODES:
        raise RunRefused(f'{run} has version {config.get("version")!r}, not one of {sorted(MODES)}')
    for name in ("best.pt", "dev_outputs.npz", "tokenizer/tokenizer.json"):
        if not (run / name).is_file():
            raise RunRefused(f"{run} has no {name}")
    return config


def check_out(out):
    """--out must be missing or empty, so that the bundle is exactly its three files."""
    out = Path(out)
    if out.exists() and (not out.is_dir() or any(out.iterdir())):
        raise RunRefused(f"{out} is not an empty folder")


def data_file(config, tags_dir=HERE):
    """The run's training rows file: config.json's "data" (absent before round 2, when it was train_data.jsonl)."""
    return Path(tags_dir) / config.get("data", "train_data.jsonl")


def read_dev(run, config, tags_dir=HERE):
    """The run's dev outputs (a dict of arrays) and its data file's dev rows by id; RunRefused when they disagree."""
    path = data_file(config, tags_dir)
    if not path.is_file():
        raise RunRefused(f"the run's data file {path.name} is not in {Path(tags_dir)}")
    rows = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            r = json.loads(line)
            if r["split"] == "dev":
                rows[r["id"]] = r
    with np.load(Path(run) / "dev_outputs.npz", allow_pickle=False) as z:
        dev = {k: z[k] for k in z.files}
    missing = [k for k in ("ids", *OUTPUTS) if k not in dev]
    if missing:
        raise RunRefused(f"dev_outputs.npz has no {', '.join(missing)}")
    ids = [str(i) for i in dev["ids"]]
    if set(ids) != set(rows) or len(ids) != len(rows):
        raise RunRefused(f"dev_outputs.npz holds {len(ids)} dishes but {path.name} has {len(rows)} dev rows, not the same ids")
    return dev, rows


def sha256(path):
    """The hex sha256 of a file, read in chunks."""
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def dev_metrics(dev, rows, version, temperature, green_threshold):
    """The colour head on dev, calibrated with the fitted temperature (the same measures as EVAL.json's)."""
    truth = np.array([LABELS.index(rows[str(i)][version][0]) for i in dev["ids"]])
    p = softmax(dev["colour"] / temperature)
    pred = p.argmax(1)
    m = colour(truth, pred)
    m["ece_raw"] = ece(softmax(dev["colour"]), truth)
    m["ece_calibrated"] = ece(p, truth)
    m["green_after_threshold"] = green_after(truth, pred, p[:, 0] >= green_threshold)
    return m


def tokenizer_facts(run, tokenizer_json):
    """What the runtime needs to tokenise as training did: the pad token, its id, and the padding and truncation sides."""
    from tokenizers import Tokenizer

    cfg = json.loads((Path(run) / "tokenizer" / "tokenizer_config.json").read_text(encoding="utf-8"))
    pad = cfg["pad_token"]
    pad_id = Tokenizer.from_file(str(tokenizer_json)).token_to_id(pad)
    if pad_id is None:
        raise RunRefused(f"the pad token {pad!r} is not in tokenizer.json")
    return {"file": "tokenizer.json", "sha256": sha256(tokenizer_json), "pad_token": pad, "pad_token_id": int(pad_id),
            "padding_side": cfg.get("padding_side", "right"), "truncation_side": cfg.get("truncation_side", "right")}


def library_versions():
    """The versions of the libraries that took part in the export, for the card."""
    out = {}
    for name in ("torch", "transformers", "tokenizers", "onnx", "onnxruntime", "numpy"):
        try:
            out[name] = __import__(name).__version__
        except ImportError:
            out[name] = None
    return out


def build_card(run, out, *, name, model_version, parity, tags_dir=HERE, libraries=None, fitted=None):
    """The model card of an exported run, as a dict. out must already hold model.onnx and tokenizer.json.

    The fitted numbers come from step9_metrics.fit over this run's dev_outputs.npz and its data file's dev rows
    (fitted, when given, is that function's result for the same run, so it is not computed twice).
    """
    run, out = Path(run), Path(out)
    config = check_run(run)
    version = config["version"]
    dev, rows = read_dev(run, config, tags_dir)
    fitted = fitted or fit(dev, rows, version)
    lists = label_lists(version)
    best = json.loads((run / "best.json").read_text(encoding="utf-8")) if (run / "best.json").is_file() else {}
    onnx_path = out / "model.onnx"
    return {
        "schema": CARD_SCHEMA,
        "name": name,
        "version": model_version,
        "mode": MODES[version],
        "label_set": version,
        "precision": PRECISION,
        "base_model": config["model"],
        "inputs": [{"name": n, "dtype": "int64", "shape": ["batch", "sequence"]} for n in INPUTS],
        "outputs": [{"name": h, "activation": ACTIVATION[h], "labels": lists[h]} for h in OUTPUTS],
        "temperature": fitted["temperature"],
        "thresholds": fitted["thresholds"],
        "green_threshold": fitted["green_threshold"],
        "max_length": int(config["max_length"]),
        "pooling": config.get("pooling", "mean"),
        "text_format_version": TEXT_FORMAT_VERSION,
        "tokenizer": tokenizer_facts(run, out / "tokenizer.json"),
        "training": {"run": f"{run.parent.name}/{run.name}", "data_file": data_file(config, tags_dir).name,
                     "data_sha256": sha256(data_file(config, tags_dir)), "dev_rows": len(rows),
                     "mix_strip": bool(config.get("mix_strip", False)), "best_epoch": best.get("epoch")},
        "dev_metrics": dev_metrics(dev, rows, version, fitted["temperature"], fitted["green_threshold"]),
        "onnx": {"file": "model.onnx", "sha256": sha256(onnx_path), "bytes": onnx_path.stat().st_size, "opset": OPSET,
                 "exporter": EXPORTER, "attention": EXPORT_ATTENTION},
        "parity": parity,
        "libraries": libraries if libraries is not None else library_versions(),
    }


def write_card(card, out):
    """Write model_card.json (UTF-8, indented, keys in the order built)."""
    path = Path(out) / "model_card.json"
    path.write_text(json.dumps(card, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    return path


# --- the parts that need torch, onnx and onnxruntime: imported only here


def load_model(run, config):
    """TagModel with the run's weights, on the CPU, fp32, in eval mode."""
    import torch
    from train_tags import TagModel

    model = TagModel(len(RULES[config["version"]]), True, config["dropout"])
    model.load_state_dict(torch.load(Path(run) / "best.pt", map_location="cpu", weights_only=True), strict=True)
    return model.float().eval()


def five_heads(model):
    """A module whose forward returns the five heads as a tuple, in OUTPUTS order."""
    import torch

    class FiveHeads(torch.nn.Module):
        def __init__(self, inner):
            super().__init__()
            self.inner = inner

        def forward(self, input_ids, attention_mask):
            out = self.inner(input_ids, attention_mask)
            return tuple(out[h] for h in OUTPUTS)

    return FiveHeads(model).eval()


def export(model, path, tokenizer):
    """Trace the five-head module into one fp32 ONNX graph at path, with the eager attention."""
    import torch

    cfg = model.seq.config
    before = cfg._attn_implementation
    cfg._attn_implementation = EXPORT_ATTENTION
    try:
        enc = tokenizer(["a b c d e f g h", "a"], padding=True, return_tensors="pt")      # two rows, one padded
        args = (enc["input_ids"].long(), enc["attention_mask"].long())
        axes = {n: {0: "batch", 1: "sequence"} for n in INPUTS} | {h: {0: "batch"} for h in OUTPUTS}
        with torch.no_grad():
            torch.onnx.export(five_heads(model), args, str(path), input_names=list(INPUTS), output_names=list(OUTPUTS),
                              dynamic_axes=axes, opset_version=OPSET, do_constant_folding=True, dynamo=False)
    finally:
        cfg._attn_implementation = before


def parity(model, onnx_path, tokenizer, texts, thresholds, max_length):
    """ONNX Runtime against PyTorch on texts, at each batch size of PARITY_BATCHES. Returns (passed, summary)."""
    import onnxruntime as ort
    import torch

    session = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
    thr = {"facts": np.array([thresholds[f] for f in FACTS]), "flags": np.array([thresholds[f] for f in FLAGS])}
    sig = lambda x: 1 / (1 + np.exp(-x.astype(np.float64)))
    summary, passed = {"dishes": len(texts), "tolerance": PARITY_TOLERANCE}, True
    for b in PARITY_BATCHES:
        diff = {h: 0.0 for h in OUTPUTS}
        flips = {h: 0 for h in OUTPUTS}
        for k in range(0, len(texts), b):
            enc = tokenizer(texts[k:k + b], truncation=True, max_length=max_length, padding=True, return_tensors="np")
            ids, mask = enc["input_ids"].astype(np.int64), enc["attention_mask"].astype(np.int64)
            with torch.no_grad():
                ref = model(torch.from_numpy(ids), torch.from_numpy(mask))
            got = dict(zip(OUTPUTS, session.run(list(OUTPUTS), {"input_ids": ids, "attention_mask": mask})))
            for h in OUTPUTS:
                r = ref[h].numpy()
                diff[h] = max(diff[h], float(np.abs(r - got[h]).max()))
                if h in thr:
                    flips[h] += int(((sig(r) >= thr[h]) != (sig(got[h]) >= thr[h])).sum())
                else:
                    flips[h] += int((r.argmax(1) != got[h].argmax(1)).sum())
        ok = all(diff[h] <= PARITY_TOLERANCE for h in OUTPUTS) and not any(flips.values())
        passed &= ok
        summary[f"batch_{b}"] = {"max_abs_diff": diff, "decision_changes": flips, "passed": ok}
        print(f"parity at batch {b}: {'pass' if ok else 'FAIL'}")
        for h in OUTPUTS:
            what = "threshold side" if h in thr else "argmax"
            print(f"  {h:6s} largest |onnx - torch| {diff[h]:.3e}   {what} changes {flips[h]}")
    return passed, summary


def tokenizer_parity(tokenizer, tokenizer_json, texts, max_length):
    """tokenizers.Tokenizer.from_file against AutoTokenizer, with truncation at max_length, on texts and one long text."""
    from tokenizers import Tokenizer

    fast = Tokenizer.from_file(str(tokenizer_json))
    fast.no_padding()
    fast.enable_truncation(max_length)
    long_text, n = "", 0
    for t in texts:                      # the sampled dishes run together until they are past the max length
        long_text += t + "\n"
        n = len(tokenizer(long_text)["input_ids"])
        if n > max_length + 64:
            break
    if n <= max_length:
        raise RunRefused("the sampled dishes are too short to build a text longer than the max length")
    mismatches = 0
    for t in [*texts, long_text]:
        want = tokenizer(t, truncation=True, max_length=max_length)["input_ids"]
        mismatches += fast.encode(t).ids != want
    truncated = len(fast.encode(long_text).ids)
    ok = mismatches == 0 and truncated == max_length
    print(f"tokenizer parity: {'pass' if ok else 'FAIL'} ({mismatches} of {len(texts) + 1} texts differ; "
          f"a text of {n} tokens is cut to {truncated})")
    return ok, {"texts": len(texts) + 1, "mismatches": mismatches, "long_text_tokens": n, "long_text_truncated_to": truncated, "passed": ok}


def parser():
    """The command line. There is deliberately no precision or quantisation option."""
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--run", required=True, help="the run folder, ml/runs/tags_<version>_tags[_<tag>]/seed_<n>")
    ap.add_argument("--out", required=True, help="an empty or missing folder for the three bundle files")
    ap.add_argument("--name", default="keton")
    ap.add_argument("--model-version", default="0.4")
    return ap


def main(argv=None):
    a = parser().parse_args(argv)
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    run, out = Path(a.run), Path(a.out)
    try:
        config = check_run(run)
        check_out(out)
        dev, rows = read_dev(run, config)
    except RunRefused as e:
        print(f"refused: {e}", file=sys.stderr)
        return 2

    from transformers import AutoTokenizer

    out.mkdir(parents=True, exist_ok=True)
    tokenizer = AutoTokenizer.from_pretrained(run / "tokenizer")
    model = load_model(run, config)
    print(f"exporting {run.parent.name}/{run.name} ({sum(p.numel() for p in model.parameters()):,} parameters), opset {OPSET}")
    export(model, out / "model.onnx", tokenizer)
    shutil.copyfile(run / "tokenizer" / "tokenizer.json", out / "tokenizer.json")
    if sorted(p.name for p in out.iterdir()) != ["model.onnx", "tokenizer.json"]:
        print(f"the export wrote more than one graph file: {sorted(p.name for p in out.iterdir())}", file=sys.stderr)
        return 1

    fitted = fit(dev, rows, config["version"])
    thresholds = fitted["thresholds"]
    ids = sorted(str(i) for i in dev["ids"])
    sample = random.Random(PARITY_SEED).sample(ids, min(PARITY_DISHES, len(ids)))
    texts = [rows[i]["text"] for i in sample]
    ok, summary = parity(model, out / "model.onnx", tokenizer, texts, thresholds, int(config["max_length"]))
    tok_ok, tok_summary = tokenizer_parity(tokenizer, out / "tokenizer.json", texts, int(config["max_length"]))
    if not (ok and tok_ok):
        print("parity failed: no model_card.json written", file=sys.stderr)
        return 1
    card = build_card(run, out, name=a.name, model_version=a.model_version, parity={**summary, "seed": PARITY_SEED, "tokenizer": tok_summary}, fitted=fitted)
    write_card(card, out)
    size = (out / "model.onnx").stat().st_size
    print(f"wrote {', '.join(BUNDLE)} to {out}; model.onnx is {size:,} bytes, sha256 {card['onnx']['sha256']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
