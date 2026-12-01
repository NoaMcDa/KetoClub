"""Builds ml/tags/train_data.jsonl for step 8: one row per dish with its text, split, facts, flags and both derived labels.

    python ml/tags/step8_data.py
- text: the four-field input of the handoff, with the marked options the labellers read.
- split: train / dev / test from split.json; the approved 170 are gold / example and are never trained on.
- gold rows carry the approved values, with the rulings of gold_rulings.json applied.
- train keeps at most 3 copies of one normalised text; the synthetic café and bar items join train only.
"""
import csv, json, re, sys, unicodedata
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from derive import approved_facts, derive  # noqa: E402

flat = lambda s: " ".join((s or "").split())


def text_of(r):
    return f"קטגוריה: {flat(r['category'])}\nמנה: {flat(r['name'])}\nתיאור: {flat(r['description'])}\nאפשרויות: {flat(r['options'])}"


PAID = "[תוספת אופציונלית בתשלום]"


def strip_paid(options):
    """Options without the groups marked as paid optional extras (round 2, change B). Mandatory and free optional groups stay."""
    return "; ".join(g for g in flat(options).split("; ") if g and not g.startswith(PAID))


def norm(s):
    s = "".join(c for c in s.lower() if unicodedata.category(c) != "Cf")
    return " ".join(re.sub(r"[^\w\s]", " ", s).split())


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    items = [json.loads(l) for l in open(HERE / "items.jsonl", encoding="utf-8")]
    split = json.load(open(HERE / "split.json", encoding="utf-8"))["dish"]
    fam = {r["slug"]: r.get("family") for r in csv.DictReader(open(HERE.parent / "newdata" / "venues_all.csv", encoding="utf-8-sig"))}
    lab = {json.loads(l)["id"]: json.loads(l) for l in open(HERE / "labels.jsonl", encoding="utf-8")}
    rulings = json.load(open(HERE / "gold_rulings.json", encoding="utf-8"))["amendments"]
    approved = {}
    for d in json.load(open(HERE / "APPROVED_170.json", encoding="utf-8")):
        a = rulings.get(d["dish_id"], {})
        f = sorted((set(approved_facts(d)) | set(a.get("facts_add", []))) - set(a.get("facts_remove", [])))
        approved[d["dish_id"]] = {"item_type": d["item_type"], "facts": f, "flags": sorted(d["flags"]), "venue_type": d["venue_type"],
                                  "approved_v2": [d["v2_label"], d["v2_rule"]], "approved_v3": [d["v3_label"], d["v3_rule"]]}
    by_uid = {}
    for r in items:
        if r["id"] in approved:
            by_uid[r["uid"]] = approved[r["id"]]
    rows, seen, dropped = [], Counter(), 0
    for r in items:
        x = by_uid.get(r["uid"]) or lab[r["id"]]
        s = split[r["id"]]
        text = text_of(r)
        if s == "train":
            k = norm(text); seen[k] += 1
            if seen[k] > 3:
                dropped += 1
                continue
        row = {"id": r["id"], "split": s, "text": text, "text_strip": text_of({**r, "options": strip_paid(r["options"])}), "item_type": x["item_type"], "facts": x["facts"], "flags": x["flags"],
               "v2": list(derive(x["item_type"], x["facts"], x["flags"], False)), "v3": list(derive(x["item_type"], x["facts"], x["flags"], True)),
               "venue": r["venue"], "family": x.get("venue_type") or fam.get(r["venue"]) or "old data", "source": r["source"], "synthetic": r["synthetic"] in (True, "True"),
               "has_options": bool(r["options"].strip())}
        if "approved_v2" in x:
            row.update(approved_v2=x["approved_v2"], approved_v3=x["approved_v3"])
        rows.append(row)
    for l in open(HERE / "synthetic_labels.jsonl", encoding="utf-8"):
        r = json.loads(l)
        rows.append({"id": r["id"], "split": "train", "text": text_of(r), "text_strip": text_of({**r, "options": strip_paid(r["options"])}), "item_type": r["item_type"], "facts": r["facts"], "flags": r["flags"], "v2": r["v2"], "v3": r["v3"],
                     "venue": "synthetic-cafe", "family": "synthetic", "source": "synthetic-cafe", "synthetic": True, "has_options": bool(r["options"].strip())})
    with open(HERE / "train_data.jsonl", "w", encoding="utf-8") as f:
        for row in rows:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")
    print(len(rows), "rows |", dict(Counter(r["split"] for r in rows)), "| dropped as 4th+ copy in train:", dropped)
    for v in ("v2", "v3"):
        print(v, "train", dict(Counter(r[v][0] for r in rows if r["split"] == "train")), "| thin train codes", {k: c for k, c in Counter(r[v][1] for r in rows if r["split"] == "train").items() if c < 50})


if __name__ == "__main__":
    main()
