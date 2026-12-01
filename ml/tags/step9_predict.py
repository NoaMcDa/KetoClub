"""Step 9, part 1: raw outputs of every model on dev, test and gold (GPU). Nothing is tuned or scored here.

    ml/.venv/Scripts/python.exe ml/tags/step9_predict.py
New models: ml/runs/tags_<v>_<heads>/seed_<n>/outputs_<split>.npz (logits of every head). The 130 gold dishes are the
"gold" split of train_data.jsonl. Old models (V1 best of 17 Nov, old V2, old V3): class probabilities on the gold dishes
only, in the text format those models were trained on, written to ml/tags/old_models_gold.json.
"""
import json, sys
from pathlib import Path

import numpy as np
import torch
from transformers import AutoModelForSequenceClassification, AutoTokenizer

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import train_tags as T  # noqa: E402

RUNS = HERE.parent / "runs"
OLD = {"V1 best (17 Nov)": "mmbert_small_lr5e5_ep15_newold", "old V2": "mmbert_small_lr5e5_ep15_v2", "old V3": "mmbert_small_lr5e5_ep15_v3"}


@torch.no_grad()
def new_models():
    device = torch.device("cuda")
    for run in sorted(RUNS.glob("tags_v[23]_*/seed_*")):
        if not (run / "best.json").exists():
            continue
        version, heads = run.parent.name.split("_")[1:3]
        tok = AutoTokenizer.from_pretrained(run / "tokenizer")
        model = None
        for split in ("dev", "test", "gold"):
            out = run / f"outputs_{split}.npz"
            if out.exists():
                continue
            if model is None:
                model = T.TagModel(len(T.RULES[version]), heads == "tags", 0.1)
                model.load_state_dict(torch.load(run / "best.pt", map_location="cpu")); model.to(device).eval()
            rows = T.read(split, version)
            col = T.Collator(tok, T.SET["max_length"])
            outs = {}
            for i in range(0, len(rows), 8):
                enc, _ = col(rows[i:i + 8])
                for k, v in model(**{k: v.to(device) for k, v in enc.items()}).items():
                    outs.setdefault(k, []).append(v.float().cpu().numpy())
            np.savez(out, ids=np.array([r["id"] for r in rows]), **{k: np.concatenate(v) for k, v in outs.items()})
            print(run.parent.name, run.name, split, len(rows), flush=True)
        del model; torch.cuda.empty_cache()


@torch.no_grad()
def old_models():
    out = HERE / "old_models_gold.json"
    if out.exists():
        return
    device = torch.device("cuda")
    items = {}
    for l in open(HERE / "items.jsonl", encoding="utf-8"):
        r = json.loads(l); items[r["id"]] = r
    gold = [json.loads(l)["id"] for l in open(HERE / "train_data.jsonl", encoding="utf-8") if json.loads(l)["split"] == "gold"]
    clean = lambda s: " ".join((s or "").replace("‫", "").split())
    texts = [" | ".join(clean(items[i][k]) for k in ("category", "name", "description", "options_flat")) for i in gold]   # the old models' input format
    res = {"ids": gold, "models": {}}
    for name, run in OLD.items():
        seeds = sorted((RUNS / run).glob("seed_*"))
        if not seeds:
            print("missing", run); continue
        ck = seeds[0] / "checkpoints" / "best"
        tok = AutoTokenizer.from_pretrained(ck); model = AutoModelForSequenceClassification.from_pretrained(ck).to(device).eval()
        probs = []
        for i in range(0, len(texts), 8):
            enc = tok(texts[i:i + 8], truncation=True, max_length=1024, padding=True, return_tensors="pt"); enc.pop("token_type_ids", None)
            probs.append(torch.softmax(model(**{k: v.to(device) for k, v in enc.items()}).logits.float(), -1).cpu().numpy())
        cfg = json.load(open(seeds[0] / "config.json"))
        res["models"][name] = {"run": run, "seed": seeds[0].name, "dataset": cfg.get("DATASET"), "labels": [model.config.id2label[i] for i in range(4)],
                               "probabilities": np.concatenate(probs).round(4).tolist()}
        print(name, run, len(texts), flush=True)
        del model; torch.cuda.empty_cache()
    json.dump(res, open(out, "w", encoding="utf-8"), ensure_ascii=False)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    new_models(); old_models()
