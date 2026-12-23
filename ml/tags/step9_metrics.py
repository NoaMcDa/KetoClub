"""Step 9, part 2: everything that is tuned (on dev only) and every score (test and gold), from the saved outputs.

    ml/.venv/Scripts/python.exe ml/tags/step9_metrics.py
Per run, on dev: temperature of the colour head, a threshold per fact and per flag (best F1), the green threshold
(best F0.5 of green on the calibrated probability), and the consistency guard (the version's tree on the predicted
facts and flags; when it disagrees with the colour head the dish is "unsure" and is never shown green).
Then test and the 130 gold dishes are scored with those frozen values. Writes ml/tags/EVAL.json.
"""
import json, math, random, sys
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
from scipy.optimize import minimize_scalar
from scipy.stats import binomtest
from sklearn.metrics import f1_score, precision_recall_fscore_support

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from derive import FACTS, FLAGS, ITEM_TYPES, consistency, derive  # noqa: E402

RUNS = HERE.parent / "runs"
LABELS = ["orderAsIs", "modifiable", "nonKeto", "notADish"]
RULES = {"v2": ["G1", "G2", "G3", "Y1", "Y2", "Y3", "Y4", "Y5", "Y6", "R1", "R2", "R3", "R4", "R5", "R6", "N1"]}
RULES["v3"] = RULES["v2"] + ["R7"]
G, Y, R = 0, 1, 2
sig = lambda x: 1 / (1 + np.exp(-x))


def softmax(z):
    z = z - z.max(1, keepdims=True); e = np.exp(z); return e / e.sum(1, keepdims=True)


def ece(p, truth, bins=15):
    conf, pred = p.max(1), p.argmax(1); out = 0.0
    for lo in np.linspace(0, 1, bins + 1)[:-1]:
        m = (conf > lo) & (conf <= lo + 1 / bins)
        if m.any():
            out += m.mean() * abs((pred[m] == truth[m]).mean() - conf[m].mean())
    return float(out)


def wilson(k, n, z=1.96):
    if not n: return [None, None]
    p = k / n; d = 1 + z * z / n; c = p + z * z / (2 * n); h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n))
    return [round((c - h) / d, 3), round((c + h) / d, 3)]


def colour(truth, pred):
    p, r, f, _ = precision_recall_fscore_support(truth, pred, labels=[0, 1, 2, 3], zero_division=0)
    g = pred == G
    return {"n": int(len(truth)), "accuracy": float((truth == pred).mean()), "macro_f1": float(f.mean()), **{f"f1_{LABELS[i]}": float(f[i]) for i in range(4)},
            **{f"recall_{LABELS[i]}": float(r[i]) for i in range(4)}, **{f"precision_{LABELS[i]}": float(p[i]) for i in range(4)},
            "green_verdicts": int(g.sum()), "green_correct": int((truth[g] == G).sum()), "green_precision": float((truth[g] == G).mean()) if g.any() else None,
            "red_called_green": int(((truth == R) & g).sum()), "yellow_called_green": int(((truth == Y) & g).sum()),
            "confusion": [[int(((truth == a) & (pred == b)).sum()) for b in range(4)] for a in range(4)]}


def green_after(truth, pred, keep):
    """Green verdicts that survive a filter (keep = boolean per dish)."""
    g = (pred == G) & keep; a = pred == G
    return {"green_verdicts": int(g.sum()), "green_correct": int((truth[g] == G).sum()), "green_precision": float((truth[g] == G).mean()) if g.any() else None,
            "red_called_green": int(((truth == R) & g).sum()), "removed_share_of_green": float(1 - g.sum() / a.sum()) if a.any() else 0.0,
            "green_recall": float(g[truth == G].mean()) if (truth == G).any() else None}


THRESHOLD_GRID = np.round(np.arange(0.05, 0.96, 0.05), 2)       # a fact's or flag's threshold: 0.05 ... 0.95
GREEN_GRID = np.round(np.arange(0.30, 0.996, 0.01), 2)          # the green threshold: 0.30 ... 0.99
TEMPERATURE_BOUNDS = (0.5, 10)


def fit(dev, data, version, tags=True):
    """The three things fitted on dev, from one run's dev outputs.

    dev: the run's dev outputs (dev_outputs.npz or outputs_dev.npz as a dict): "ids" and the logits of each head.
    data: the run's training rows by id (each with its version's [label, rule], "facts" and "flags").
    version: "v2" or "v3". tags: False for a --heads base run, which has no facts or flags (thresholds is then {}).
    Returns {"temperature": T of the colour head (bounded minimisation of the dev NLL, 0.5 to 10),
             "thresholds": {fact or flag: best-F1 threshold on THRESHOLD_GRID, 0.5 when dev has no positive},
             "green_threshold": best F0.5 of green on the calibrated probability, on GREEN_GRID}.
    """
    truth = np.array([LABELS.index(data[i][version][0]) for i in dev["ids"]])
    zd = dev["colour"]
    nll = lambda t: -np.log(softmax(zd / t)[np.arange(len(zd)), truth] + 1e-12).mean()
    T = float(minimize_scalar(nll, bounds=TEMPERATURE_BOUNDS, method="bounded").x)
    P = softmax(zd / T)
    thr = {}
    if tags:
        for names, head in ((FACTS, "facts"), (FLAGS, "flags")):
            yt = np.array([[f in data[i][head] for f in names] for i in dev["ids"]]); pr = sig(dev[head])
            for j, f in enumerate(names):
                thr[f] = float(max(THRESHOLD_GRID, key=lambda t: f1_score(yt[:, j], pr[:, j] >= t, zero_division=0))) if yt[:, j].any() else 0.5
    pg, isg = P[:, G], truth == G
    def f05(t):
        sel = (P.argmax(1) == G) & (pg >= t)
        if not sel.any(): return 0
        p, r = isg[sel].mean(), sel[isg].mean()
        return 1.25 * p * r / (0.25 * p + r) if p + r else 0
    gthr = float(max(GREEN_GRID, key=f05))
    return {"temperature": T, "thresholds": thr, "green_threshold": gthr}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    data = {}
    for l in open(HERE / "train_data.jsonl", encoding="utf-8"):
        r = json.loads(l); data[r["id"]] = r
    gold_ids = {d["dish_id"] for d in json.load(open(HERE / "APPROVED_170.json", encoding="utf-8")) if d["role"] == "gold"}
    E = {"runs": {}, "note": "everything tuned on dev; test and gold scored with frozen values. gold = the 130 owner-approved dishes; 'ruled' labels apply gold_rulings.json."}
    preds = {}
    for run in sorted(RUNS.glob("tags_v[23]_*/seed_*")):
        if not (run / "outputs_test.npz").exists():
            continue
        version, heads = run.parent.name.split("_")[1:3]; tags = heads == "tags"; key = f"{version}_{heads}/{run.name}"
        O = {s: dict(np.load(run / f"outputs_{s}.npz", allow_pickle=False)) for s in ("dev", "test", "gold")}
        keepg = np.array([i in gold_ids for i in O["gold"]["ids"]])
        O["gold"] = {k: v[keepg] for k, v in O["gold"].items()}
        truth = {s: np.array([LABELS.index(data[i][version][0]) for i in O[s]["ids"]]) for s in O}
        # --- dev: temperature, thresholds, green threshold
        fitted = fit(O["dev"], data, version, tags)
        T, thr, gthr = fitted["temperature"], fitted["thresholds"], fitted["green_threshold"]
        P = {s: softmax(O[s]["colour"] / T) for s in O}
        pg, isg = P["dev"][:, G], truth["dev"] == G
        curve = []
        for t in (0.5, 0.7, 0.8, 0.9, 0.95, 0.98, 0.99):
            sel = (P["dev"].argmax(1) == G) & (pg >= t)
            curve.append({"threshold": t, "green_verdicts": int(sel.sum()), "precision": float(isg[sel].mean()) if sel.any() else None, "recall": float(sel[isg].mean())})
        res = {"version": version, "heads": heads, "seed": int(run.name.split("_")[1]), "best": json.load(open(run / "best.json")), "temperature": T,
               "green_threshold": gthr, "thresholds": thr, "dev_green_curve": curve}
        for s in ("dev", "test", "gold"):
            ids, t, p = O[s]["ids"], truth[s], P[s]; pred = p.argmax(1); conf = p.max(1); ok = pred == t
            m = colour(t, pred)
            m["ece_raw"] = ece(softmax(O[s]["colour"]), t); m["ece_calibrated"] = ece(p, t)
            m["confidence_correct"] = float(conf[ok].mean()); m["confidence_wrong"] = float(conf[~ok].mean()) if (~ok).any() else None
            keep_thr = p[:, G] >= gthr
            m["green_after_threshold"] = green_after(t, pred, keep_thr)
            emp = np.array([not data[i]["has_options"] for i in ids]); ye = (t == Y) & emp; yo = (t == Y) & ~emp
            m["yellow_recall_empty_options"] = {"n": int(ye.sum()), "recall": float((pred[ye] == Y).mean()) if ye.any() else None}
            m["yellow_recall_with_options"] = {"n": int(yo.sum()), "recall": float((pred[yo] == Y).mean()) if yo.any() else None}
            fam = defaultdict(list)
            for k, i in enumerate(ids): fam[data[i]["family"]].append(k)
            m["by_family"] = {f: {"n": len(ix), "accuracy": float(ok[ix].mean()), "macro_f1": float(f1_score(t[ix], pred[ix], average="macro", labels=sorted(set(t[ix])), zero_division=0)),
                                  "green_verdicts": int((pred[ix] == G).sum()), "green_correct": int(((pred[ix] == G) & (t[ix] == G)).sum())} for f, ix in sorted(fam.items()) for ix in [np.array(ix)]}
            if tags:
                pf, pl = sig(O[s]["facts"]), sig(O[s]["flags"]); ptype = O[s]["type"].argmax(1); prule = O[s]["rule"].argmax(1)
                tf = np.array([[f in data[i]["facts"] for f in FACTS] for i in ids]); tl = np.array([[f in data[i]["flags"] for f in FLAGS] for i in ids])
                bf = pf >= np.array([thr[f] for f in FACTS]); bl = pl >= np.array([thr[f] for f in FLAGS])
                m["fact_f1"] = {f: {"f1": float(f1_score(tf[:, j], bf[:, j], zero_division=0)), "true": int(tf[:, j].sum())} for j, f in enumerate(FACTS)}
                m["flag_f1"] = {f: {"f1": float(f1_score(tl[:, j], bl[:, j], zero_division=0)), "true": int(tl[:, j].sum())} for j, f in enumerate(FLAGS)}
                m["rule_accuracy"] = float((prule == np.array([RULES[version].index(data[i][version][1]) for i in ids])).mean())
                m["item_type_accuracy"] = float((ptype == np.array([ITEM_TYPES.index(data[i]["item_type"]) for i in ids])).mean())
                m["all_facts_exact"] = float((bf == tf).all(1).mean())
                tree = []
                for k in range(len(ids)):
                    it = ITEM_TYPES[ptype[k]]; fs = [f for j, f in enumerate(FACTS) if bf[k, j]]; fl = [f for j, f in enumerate(FLAGS) if bl[k, j]]
                    tree.append(-1 if consistency(it, fs, fl) else LABELS.index(derive(it, fs, fl, version == "v3")[0]))
                tree = np.array(tree); unsure = tree != pred
                m["tree_from_predicted_tags"] = {"accuracy": float((tree == t).mean()), "inconsistent_tags": int((tree == -1).sum())}
                m["guard"] = {"unsure_share": float(unsure.mean()), "errors_caught": float(unsure[~ok].mean()) if (~ok).any() else None, "correct_flagged": float(unsure[ok].mean()),
                              "accuracy_when_sure": float(ok[~unsure].mean()), "sure": int((~unsure).sum())}
                m["green_after_guard"] = green_after(t, pred, ~unsure)
                m["green_after_guard_and_threshold"] = green_after(t, pred, ~unsure & keep_thr)
            if s == "gold":
                k = int(ok.sum()); m["correct"] = k; m["interval_95"] = wilson(k, len(t))
                ta = np.array([LABELS.index(data[i][f"approved_{version}"][0]) for i in ids]); m["correct_vs_gold_as_approved"] = int((pred == ta).sum())
                m["green_interval_95"] = wilson(m["green_correct"], m["green_verdicts"])
            res[s] = m
            preds[(key, s)] = (list(ids), pred, t, p)
        E["runs"][key] = res
        print(key, "T %.2f green thr %.2f | test acc %.4f macroF1 %.4f greenP %.3f (%d) red->green %d | gold %d/130" % (
            T, gthr, res["test"]["accuracy"], res["test"]["macro_f1"], res["test"]["green_precision"], res["test"]["green_verdicts"], res["test"]["red_called_green"], res["gold"]["correct"]), flush=True)

    # --- seeds: mean and range; tags vs base, paired (McNemar, exact)
    E["models"], E["tags_vs_base"] = {}, {}
    flat = ("accuracy", "macro_f1", "f1_orderAsIs", "f1_modifiable", "f1_nonKeto", "f1_notADish", "green_precision", "green_verdicts", "red_called_green", "ece_calibrated")
    for v in ("v2", "v3"):
        for h in ("tags", "base"):
            rs = [r for k, r in E["runs"].items() if k.startswith(f"{v}_{h}/")]
            E["models"][f"{v}_{h}"] = {s: {m: {"mean": float(np.mean([r[s][m] for r in rs])), "min": float(min(r[s][m] for r in rs)), "max": float(max(r[s][m] for r in rs))} for m in flat} for s in ("dev", "test", "gold")}
            for s in ("test", "gold"):
                E["models"][f"{v}_{h}"][s]["yellow_recall_empty_options"] = [r[s]["yellow_recall_empty_options"] for r in rs]
        pairs = {}
        for s in ("test", "gold"):
            for seed in ("seed_13", "seed_2026"):
                a, b = preds.get((f"{v}_tags/{seed}", s)), preds.get((f"{v}_base/{seed}", s))
                if a and b:
                    oa, ob = a[1] == a[2], b[1] == b[2]; n10, n01 = int((oa & ~ob).sum()), int((~oa & ob).sum())
                    pairs[f"{s}/{seed}"] = {"tags_right_base_wrong": n10, "base_right_tags_wrong": n01, "p": float(binomtest(n10, n10 + n01, 0.5).pvalue) if n10 + n01 else 1.0}
        E["tags_vs_base"][v] = pairs

    # --- old models on the gold dishes
    old = json.load(open(HERE / "old_models_gold.json", encoding="utf-8"))
    items = {}
    for l in open(HERE / "items.jsonl", encoding="utf-8"):
        r = json.loads(l); items[r["id"]] = r
    E["old_models_on_gold"] = {}
    keep = [k for k, i in enumerate(old["ids"]) if i in gold_ids]
    for name, m in old["models"].items():
        v = "v3" if name.endswith("V3") else "v2"
        ids = [old["ids"][k] for k in keep]; p = np.array(m["probabilities"])[keep]
        pred = np.array([LABELS.index(m["labels"][j]) for j in p.argmax(1)])
        t = np.array([LABELS.index(data[i][v][0]) for i in ids]); ta = np.array([LABELS.index(data[i][f"approved_{v}"][0]) for i in ids])
        ds = (HERE.parent / m["dataset"]).resolve()
        sp = {}
        for l in open(ds, encoding="utf-8"):
            r = json.loads(l); sp[r["key"]] = r["split"]
        where = Counter(sp.get(items[i]["key"], "not in its data") for i in ids)
        c = colour(t, pred)
        E["old_models_on_gold"][name] = {"scored_against": v, "run": m["run"], "correct": int((pred == t).sum()), "interval_95": wilson(int((pred == t).sum()), len(t)),
                                         "correct_vs_gold_as_approved": int((pred == ta).sum()), "gold_dishes_in_its_splits": dict(where), **{k: c[k] for k in ("macro_f1", "green_verdicts", "green_correct", "green_precision", "red_called_green", "confusion")}}
        print(name, "gold", E["old_models_on_gold"][name]["correct"], "/", len(t), dict(where))

    # --- ten test venues, dish by dish, for the report (the V2-tags and V3-tags seeds with the best dev macro-F1)
    pick = {v: max((k for k in E["runs"] if k.startswith(f"{v}_tags/")), key=lambda k: E["runs"][k]["best"]["dev_macro_f1"]) for v in ("v2", "v3")}
    ids, p2, t2, _ = preds[(pick["v2"], "test")]; ids3, p3, t3, _ = preds[(pick["v3"], "test")]
    assert ids == ids3
    byv = defaultdict(list)
    for k, i in enumerate(ids): byv[data[i]["venue"]].append(k)
    fams = defaultdict(list)
    for v, ix in byv.items():
        if 15 <= len(ix): fams[data[ids[ix[0]]]["family"]].append(v)
    rnd = random.Random(9); chosen = [rnd.choice(sorted(vs)) for f, vs in sorted(fams.items())]; rnd.shuffle(chosen); chosen = chosen[:10]
    E["ten_venues"] = {"models": pick, "venues": [{"venue": v, "family": data[ids[byv[v][0]]]["family"], "n": len(byv[v]),
                                                    "v2_correct": int(sum(p2[k] == t2[k] for k in byv[v])), "v3_correct": int(sum(p3[k] == t3[k] for k in byv[v])),
                                                    "dishes": [{"text": data[ids[k]]["text"].split("\n")[1][5:] , "v2_true": LABELS[t2[k]], "v2_pred": LABELS[p2[k]], "v3_true": LABELS[t3[k]], "v3_pred": LABELS[p3[k]]} for k in byv[v]]} for v in chosen]}
    json.dump(E, open(HERE / "EVAL.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("EVAL.json written")


if __name__ == "__main__":
    main()
