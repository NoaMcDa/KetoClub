"""Step 1 of ml/tags/HANDOFF.md: one item file for the labelling run.

    python ml/tags/step1_items.py

Reads every dish of the last labelled round (ml/newdata/relabel_v23/labels_v2.jsonl: 17,987 new + 4,165 old), rebuilds the
options text from the raw Wolt assortment (ml/newdata/menus/<slug>.json) with a mark on each choice group, and groups exact
duplicates.

Marks (the group's total_range.min and the option prices in the raw file):
  [בחירת חובה]                    min >= 1
  [תוספת אופציונלית בתשלום]        min == 0 and every option costs money
  (no mark)                       min == 0 with free options (changes, removals, free toppings)
Writes ml/tags/items.jsonl (one row per dish, with `uid` of its unique text) and ml/tags/step1_stats.json.
"""
import hashlib, json, re, sys, unicodedata
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
NEW = HERE.parent / "newdata"
CLEAN = re.compile("[‪-‮⁦-⁩]")
MUST, PAID = "[בחירת חובה]", "[תוספת אופציונלית בתשלום]"


def clean(s):
    return " ".join(CLEAN.sub("", s or "").replace("‏", "").replace("‎", "").split())


def bare(s):
    """Text without invisible direction marks (the dataset keeps a few the raw-file cleaning drops)."""
    return " ".join("".join(c for c in s if unicodedata.category(c) != "Cf").split())


def groups_of(menu):
    """item id -> list of (label, min, values[(name, price)])"""
    table = {o["id"]: o for o in menu.get("options") or [] if isinstance(o, dict) and o.get("id")}
    out = {}
    for it in menu.get("items") or []:
        gs = []
        for io in it.get("options") or []:
            g = table.get(io.get("option_id"))
            if not g:
                continue
            vals = [(v.get("name") or "", v.get("price") or 0) for v in g.get("values") or [] if isinstance(v, dict)]
            vals = [v for v in vals if v[0].strip()]
            if not vals:
                continue
            rng = ((io.get("multi_choice_config") or {}).get("total_range") or {})
            gs.append((io.get("name") or g.get("name") or "", rng.get("min"), vals))
        out[it["id"]] = gs
    return out


def text(gs, marked):
    parts = []
    for name, mn, vals in gs:
        mark = ""
        if marked:
            if (mn or 0) >= 1:
                mark = MUST + " "
            elif all(p > 0 for _, p in vals):
                mark = PAID + " "
        parts.append(f"{mark}{name}: {', '.join(n for n, _ in vals)}")
    return clean("; ".join(parts))


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    rows = [json.loads(l) for l in open(NEW / "relabel_v23" / "labels_v2.jsonl", encoding="utf-8")]
    v3 = {json.loads(l)["key"]: json.loads(l) for l in open(NEW / "relabel_v23" / "labels_v3.jsonl", encoding="utf-8")}
    cache, st = {}, Counter()
    out = []
    for r in rows:
        slug, item = None, None
        if r["source"] == "new":
            slug, item = r["id"].split("/", 1)
        elif r["id"].startswith("wolt/"):
            _, slug, item = r["id"].split("/", 2)
        marked, how = r["options"], "flat"
        if not r["options"]:
            how = "empty"
        elif slug:
            p = NEW / "menus" / f"{slug}.json"
            if slug not in cache:
                cache[slug] = groups_of(json.loads(p.read_text(encoding="utf-8"))) if p.exists() else None
            gs = (cache[slug] or {}).get(item)
            if gs is None:
                how = "no raw file" if cache[slug] is None else "item not in raw file"
            elif bare(text(gs, False)) != bare(r["options"]):
                how = "raw text differs"
            else:
                marked, how = text(gs, True), "marked"
                for _, mn, vals in gs:
                    st["group " + ("mandatory" if (mn or 0) >= 1 else "optional paid" if all(p > 0 for _, p in vals) else "optional free")] += 1
        st[f"{r['source']} {how}"] += 1
        uid = hashlib.sha1("\x1f".join([r["category"], r["name"], r["description"], marked]).encode("utf-8")).hexdigest()[:16]
        out.append({"id": r["id"], "key": r["key"], "venue": r["venue"], "source": r["source"], "synthetic": bool(r.get("synthetic")),
                    "old_split": r["split"] if r["source"] == "old" else None,
                    "category": r["category"], "name": r["name"], "description": r["description"],
                    "options_flat": r["options"], "options": marked, "options_how": how, "uid": uid,
                    "prev_v2": [r["label"], r["rule"]], "prev_v3": [v3[r["key"]]["label"], v3[r["key"]]["rule"]]})
    with open(HERE / "items.jsonl", "w", encoding="utf-8") as f:
        for r in out:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    heb = re.compile("[֐-׿]")
    stats = {"dishes": len(out), "by_source": dict(Counter(r["source"] for r in out)), "options": dict(st),
             "unique_all": len({r["uid"] for r in out}),
             "unique_new": len({r["uid"] for r in out if r["source"] == "new"}),
             "unique_old": len({r["uid"] for r in out if r["source"] == "old"}),
             "unique_old_not_in_new": len({r["uid"] for r in out if r["source"] == "old"} - {r["uid"] for r in out if r["source"] == "new"}),
             "english": {s: sum(1 for r in out if r["source"] == s and not heb.search(r["name"] + r["description"])) for s in ("new", "old")},
             "english_name_only": {s: sum(1 for r in out if r["source"] == s and not heb.search(r["name"]) and heb.search(r["description"])) for s in ("new", "old")},
             "old": {"synthetic": sum(r["synthetic"] for r in out), "with_options": sum(1 for r in out if r["source"] == "old" and r["options"]),
                     "wolt": sum(1 for r in out if r["source"] == "old" and r["id"].startswith("wolt/"))}}
    json.dump(stats, open(HERE / "step1_stats.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps(stats, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
