"""Step 8 of ml/tags/HANDOFF.md: one mmBERT-small encoder with a colour head and, for the tags models, rule, facts and flags heads.

    ml/.venv/Scripts/python.exe ml/tags/train_tags.py --version v2 --heads tags --seed 2026
    ml/.venv/Scripts/python.exe ml/tags/train_tags.py --version v3 --heads base --seed 13 [--smoke]

The four models differ only in --version (which derived labels) and --heads (tags = colour + rule + facts + flags,
base = colour only). Settings are the handoff's: lr 5e-5, up to 8 epochs with the schedule set for 8, early stopping on
dev macro-F1 of the colour head (patience 2), no label smoothing, class weights to the power 0.5, at most 3 copies of a
normalised text in train (done in step8_data.py). The test split is never read here.

Writes ml/runs/tags_<version>_<heads>/seed_<n>/: history.json and metrics.csv (train and dev loss per head, per epoch),
config.json, best.pt, tokenizer/, dev_outputs.npz (logits of every head at the best epoch), curves.png.
"""
from __future__ import annotations

import argparse, csv, json, math, os, random, sys, time
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import torch
from sklearn.metrics import precision_recall_fscore_support
from torch import nn
from torch.utils.data import DataLoader
from transformers import AutoConfig, AutoModelForSequenceClassification, AutoTokenizer, get_linear_schedule_with_warmup

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from derive import FACTS, FLAGS, ITEM_TYPES  # noqa: E402

LABELS = ["orderAsIs", "modifiable", "nonKeto", "notADish"]
RULES = {"v2": ["G1", "G2", "G3", "Y1", "Y2", "Y3", "Y4", "Y5", "Y6", "R1", "R2", "R3", "R4", "R5", "R6", "N1"]}
RULES["v3"] = RULES["v2"] + ["R7"]
MODEL = "jhu-clsp/mmBERT-small"
SET = {"lr": 5e-5, "epochs": 8, "patience": 2, "batch": 4, "accumulate": 8, "max_length": 1024, "eval_batch": 8, "warmup": 0.06, "weight_decay": 0.01,
       "beta2": 0.98, "eps": 1e-6, "dropout": 0.1, "class_weight_power": 0.5, "w_colour": 1.0, "w_rule": 0.4, "w_facts": 0.4, "w_flags": 0.2}
HEADS = ("colour", "rule", "type", "facts", "flags")


def read(split, version, data="train_data.jsonl", strip=False):
    """strip=True reads the text without the paid optional groups (round 2)."""
    rows = []
    for line in open(HERE / data, encoding="utf-8"):
        r = json.loads(line)
        if r["split"] == split:
            lab, rule = r[version]
            rows.append({"id": r["id"], "text": r["text_strip"] if strip else r["text"], "text_strip": r.get("text_strip", r["text"]), "colour": LABELS.index(lab), "rule": RULES[version].index(rule), "type": ITEM_TYPES.index(r["item_type"]),
                         "facts": [float(f in r["facts"]) for f in FACTS], "flags": [float(f in r["flags"]) for f in FLAGS]})
    return rows


class Collator:
    def __init__(self, tokenizer, max_length, mix=None):
        self.tokenizer, self.max_length, self.mix = tokenizer, max_length, mix      # mix: a random.Random; half the dishes then lose their paid optional groups

    def __call__(self, batch):
        enc = self.tokenizer([b["text_strip"] if self.mix and self.mix.random() < 0.5 else b["text"] for b in batch], truncation=True, max_length=self.max_length, padding=True, return_tensors="pt")
        enc.pop("token_type_ids", None)
        y = {"colour": torch.tensor([b["colour"] for b in batch]), "rule": torch.tensor([b["rule"] for b in batch]), "type": torch.tensor([b["type"] for b in batch]),
             "facts": torch.tensor([b["facts"] for b in batch]), "flags": torch.tensor([b["flags"] for b in batch])}
        return dict(enc), y


class TagModel(nn.Module):
    """The stock sequence-classification model (encoder, pooling, head, dropout, colour classifier) plus linear heads on the same pooled vector."""

    def __init__(self, n_rules, tags, dropout):
        super().__init__()
        cfg = AutoConfig.from_pretrained(MODEL, num_labels=len(LABELS))
        cfg.classifier_dropout = cfg.mlp_dropout = dropout
        self.seq = AutoModelForSequenceClassification.from_pretrained(MODEL, config=cfg, dtype=torch.float32)
        self.pooling = cfg.classifier_pooling
        h = cfg.hidden_size
        self.tags = tags
        if tags:
            self.rule, self.kind, self.facts, self.flags = nn.Linear(h, n_rules), nn.Linear(h, len(ITEM_TYPES)), nn.Linear(h, len(FACTS)), nn.Linear(h, len(FLAGS))

    def forward(self, input_ids, attention_mask):
        x = self.seq.model(input_ids=input_ids, attention_mask=attention_mask)[0]
        if self.pooling == "cls":
            x = x[:, 0]
        else:
            m = attention_mask.unsqueeze(-1).to(x.dtype)
            x = (x * m).sum(1) / m.sum(1)
        x = self.seq.drop(self.seq.head(x))
        out = {"colour": self.seq.classifier(x)}
        if self.tags:
            out.update(rule=self.rule(x), type=self.kind(x), facts=self.facts(x), flags=self.flags(x))
        return out


def losses(out, y, colour_loss, tags):
    ls = {"colour": colour_loss(out["colour"].float(), y["colour"])}
    if tags:
        ls["rule"] = nn.functional.cross_entropy(out["rule"].float(), y["rule"])
        ls["type"] = nn.functional.cross_entropy(out["type"].float(), y["type"])
        ls["facts"] = nn.functional.binary_cross_entropy_with_logits(out["facts"].float(), y["facts"])
        ls["flags"] = nn.functional.binary_cross_entropy_with_logits(out["flags"].float(), y["flags"])
        total = SET["w_colour"] * ls["colour"] + SET["w_rule"] * ls["rule"] + SET["w_facts"] * (ls["type"] + ls["facts"]) + SET["w_flags"] * ls["flags"]
    else:
        total = ls["colour"]
    return total, ls


@torch.no_grad()
def evaluate(model, loader, colour_loss, device, tags):
    model.eval()
    sums, n, outs = {}, 0, {}
    for enc, y in loader:
        enc = {k: v.to(device) for k, v in enc.items()}; y = {k: v.to(device) for k, v in y.items()}
        out = model(**enc)
        total, ls = losses(out, y, colour_loss, tags)
        b = len(y["colour"]); n += b
        for k, v in {**ls, "total": total}.items():
            sums[k] = sums.get(k, 0.0) + v.item() * b
        for k, v in out.items():
            outs.setdefault(k, []).append(v.float().cpu().numpy())
    return {k: v / n for k, v in sums.items()}, {k: np.concatenate(v) for k, v in outs.items()}


def colour_scores(truth, pred):
    p, r, f, _ = precision_recall_fscore_support(truth, pred, labels=list(range(4)), zero_division=0)
    green = pred == 0
    s = {"accuracy": float((truth == pred).mean()), "macro_f1": float(f.mean()),
         "green_precision": float((truth[green] == 0).mean()) if green.any() else float("nan"), "green_predicted": int(green.sum()),
         "red_called_green": int(((truth == 2) & green).sum())}
    for i, name in enumerate(LABELS):
        s[f"f1_{name}"] = float(f[i]); s[f"precision_{name}"] = float(p[i]); s[f"recall_{name}"] = float(r[i])
    return s


def plot(history, title, out, best):
    ep = [h["epoch"] for h in history]
    fig, ax = plt.subplots(1, 3, figsize=(15, 4.2))
    for k in HEADS:
        if f"train_loss_{k}" in history[0]:
            ax[0].plot(ep, [h[f"train_loss_{k}"] for h in history], "-", label=f"train {k}")
            ax[0].plot(ep, [h[f"dev_loss_{k}"] for h in history], "--", label=f"dev {k}")
    ax[0].set(title="Loss per head", xlabel="epoch"); ax[0].legend(frameon=False, fontsize=7, ncol=2)
    ax[1].plot(ep, [h["dev_macro_f1"] for h in history], "o-", label="macro-F1"); ax[1].plot(ep, [h["dev_accuracy"] for h in history], "o-", label="accuracy")
    ax[1].plot(ep, [h["dev_green_precision"] for h in history], "o-", label="green precision")
    ax[1].set(title="Dev, colour head", xlabel="epoch", ylim=(0.5, 1)); ax[1].legend(frameon=False, fontsize=8)
    for name in LABELS:
        ax[2].plot(ep, [h[f"dev_f1_{name}"] for h in history], "o-", label=name)
    ax[2].set(title="Dev F1 per class", xlabel="epoch", ylim=(0.5, 1)); ax[2].legend(frameon=False, fontsize=8)
    for a in ax:
        a.axvline(best, color="black", alpha=0.25, linestyle=":"); a.grid(alpha=0.25)
    fig.suptitle(f"{title} (best epoch {best})", fontweight="bold"); fig.tight_layout(); fig.savefig(out, dpi=130); plt.close(fig)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", choices=("v2", "v3"), required=True)
    ap.add_argument("--heads", choices=("tags", "base"), required=True)
    ap.add_argument("--seed", type=int, required=True)
    ap.add_argument("--smoke", action="store_true")
    ap.add_argument("--data", default="train_data.jsonl")
    ap.add_argument("--mix-strip", action="store_true", help="in training, drop the paid optional groups from half of the dishes")
    ap.add_argument("--tag", default="", help="suffix of the run folder, e.g. r1")
    a = ap.parse_args()
    tags = a.heads == "tags"
    if os.environ.get("TAGS_BATCH"):          # a smaller micro-batch with the same effective batch of 32, for when memory is short
        SET["batch"] = SET["eval_batch"] = int(os.environ["TAGS_BATCH"]); SET["accumulate"] = 32 // SET["batch"]
    name = f"tags_{a.version}_{a.heads}" + (f"_{a.tag}" if a.tag else "") + ("_smoke" if a.smoke else "")
    out = HERE.parent / "runs" / name / f"seed_{a.seed}"
    out.mkdir(parents=True, exist_ok=True)
    random.seed(a.seed); np.random.seed(a.seed); torch.manual_seed(a.seed); torch.cuda.manual_seed_all(a.seed)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    train, dev = read("train", a.version, a.data), read("dev", a.version, a.data)
    epochs = SET["epochs"]
    if a.smoke:
        random.Random(0).shuffle(train); train, dev, epochs = train[:160], dev[:80], 1
    tok = AutoTokenizer.from_pretrained(MODEL)
    model = TagModel(len(RULES[a.version]), tags, SET["dropout"]).to(device)
    col = Collator(tok, SET["max_length"])
    tl = DataLoader(train, batch_size=SET["batch"], shuffle=True, collate_fn=Collator(tok, SET["max_length"], random.Random(a.seed) if a.mix_strip else None), generator=torch.Generator().manual_seed(a.seed))
    dl = DataLoader(dev, batch_size=SET["eval_batch"], collate_fn=col)
    counts = np.bincount([r["colour"] for r in train], minlength=4)
    weights = (len(train) / (4 * counts.clip(min=1))) ** SET["class_weight_power"]
    colour_loss = nn.CrossEntropyLoss(weight=torch.tensor(weights, dtype=torch.float32, device=device))      # no label smoothing
    named = list(model.named_parameters())
    nd = ("bias", "LayerNorm.weight", "norm.weight", "layer_norm")
    opt = torch.optim.AdamW([{"params": [p for n, p in named if not any(k in n for k in nd)], "weight_decay": SET["weight_decay"]},
                             {"params": [p for n, p in named if any(k in n for k in nd)], "weight_decay": 0.0}], lr=SET["lr"], betas=(0.9, SET["beta2"]), eps=SET["eps"])
    steps = math.ceil(len(tl) / SET["accumulate"]) * SET["epochs"]                                               # the schedule is set for 8 epochs
    sched = get_linear_schedule_with_warmup(opt, int(SET["warmup"] * steps), steps)
    json.dump({**SET, "model": MODEL, "version": a.version, "heads": a.heads, "seed": a.seed, "data": a.data, "mix_strip": a.mix_strip, "train_rows": len(train), "dev_rows": len(dev),
               "class_weights": dict(zip(LABELS, map(float, weights))), "gpu": torch.cuda.get_device_name(0) if device.type == "cuda" else None,
               "pooling": model.pooling, "parameters": sum(p.numel() for p in model.parameters())}, open(out / "config.json", "w"), indent=1)
    truth = np.array([r["colour"] for r in dev])
    history, best, stale = [], None, 0
    for epoch in range(1, epochs + 1):
        model.train(); t0 = time.time(); sums, seen = {}, 0
        opt.zero_grad(set_to_none=True)
        for step, (enc, y) in enumerate(tl, 1):
            enc = {k: v.to(device) for k, v in enc.items()}; y = {k: v.to(device) for k, v in y.items()}
            total, ls = losses(model(**enc), y, colour_loss, tags)
            if not torch.isfinite(total):
                raise SystemExit(f"non-finite loss at epoch {epoch}, step {step}")
            (total / SET["accumulate"]).backward()
            if step % SET["accumulate"] == 0 or step == len(tl):
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0); opt.step(); sched.step(); opt.zero_grad(set_to_none=True)
            b = len(y["colour"]); seen += b
            for k, v in {**ls, "total": total}.items():
                sums[k] = sums.get(k, 0.0) + v.item() * b
            if step % 500 == 0:
                print(f"[{name} seed {a.seed}] epoch {epoch} step {step}/{len(tl)} loss {sums['total'] / seen:.4f} {(time.time() - t0) / 60:.1f}m", flush=True)
        dev_loss, outs = evaluate(model, dl, colour_loss, device, tags)
        row = {"epoch": epoch, "seconds": round(time.time() - t0, 1), "learning_rate": sched.get_last_lr()[0]}
        row.update({f"train_loss_{k}": v / seen for k, v in sums.items()}); row.update({f"dev_loss_{k}": v for k, v in dev_loss.items()})
        row.update({f"dev_{k}": v for k, v in colour_scores(truth, outs["colour"].argmax(1)).items()})
        history.append(row)
        print(f"[{name} seed {a.seed}] epoch {epoch}/{epochs} train {row['train_loss_total']:.4f} dev {row['dev_loss_total']:.4f} macroF1 {row['dev_macro_f1']:.4f} "
              f"acc {row['dev_accuracy']:.4f} green precision {row['dev_green_precision']:.3f} ({row['dev_green_predicted']}) {row['seconds']}s", flush=True)
        with open(out / "metrics.csv", "w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(history[0])); w.writeheader(); w.writerows(history)
        json.dump(history, open(out / "history.json", "w"), indent=1)
        if best is None or row["dev_macro_f1"] > best["dev_macro_f1"]:
            best, stale = row, 0
            torch.save(model.state_dict(), out / "best.pt"); tok.save_pretrained(out / "tokenizer")
            np.savez(out / "dev_outputs.npz", ids=np.array([r["id"] for r in dev]), **outs)
        else:
            stale += 1
        plot(history, f"{name} seed {a.seed}", out / "curves.png", best["epoch"])
        if stale >= SET["patience"]:
            print(f"early stop after epoch {epoch}: no better dev macro-F1 for {stale} epochs", flush=True)
            break
    json.dump({**best, "epochs_run": len(history)}, open(out / "best.json", "w"), indent=1)
    print(f"done {name} seed {a.seed}: best epoch {best['epoch']} macroF1 {best['dev_macro_f1']:.4f}", flush=True)


if __name__ == "__main__":
    main()
