"""The two decision trees of ml/tags/HANDOFF.md §3: facts + flags -> (label, rule) for V2 (restaurant) and V3 (delivery).

Do not change this without the owner. `python ml/tags/derive.py` runs the unit table of HANDOFF step 3 and replays the
170 approved dishes (APPROVED_170.json); it exits non-zero on any mismatch. Without APPROVED_170.json (it is not in
git) it runs the unit table only, says the replay was skipped and writes nothing.
"""
import json, sys
from pathlib import Path

ITEM_TYPES = ("dish", "dip", "drink", "deal", "not_a_dish")
FACTS = ("keto_core", "carb_body", "coated", "sweet_or_starch_cooked_in", "in_bread", "fixed_carb_side", "carb_choice",
         "carb_base_or_topping", "sweet_sauce_separable", "adjustable_drink", "keto_option_exists", "missing_info")
FLAGS = ("check_binder", "check_coating", "check_sugar_or_starch", "small_portion", "gray_keto")
CHECKS = {"check_binder", "check_coating", "check_sugar_or_starch"}


def derive(item_type, facts, flags, v3):
    """facts: set of true fact names; flags: set. v3=False is restaurant mode, v3=True is delivery mode."""
    facts, flags = set(facts), set(flags)
    f = lambda k: k in facts
    t = item_type
    if t == "not_a_dish":                          return "notADish", "N1"
    if f("carb_body") and t == "dip":              return "nonKeto", "R5"
    if f("carb_body"):                             return "nonKeto", "R1"
    if f("coated"):                                return "nonKeto", "R2"
    if f("sweet_or_starch_cooked_in"):             return "nonKeto", "R3"
    if f("in_bread") and not f("keto_core"):       return "nonKeto", "R4"
    if t == "deal" and not f("keto_core"):         return "nonKeto", "R6"
    if f("missing_info"):                          return "modifiable", "Y5"
    s = None
    if f("in_bread"):                                              s = "Y2"
    elif f("fixed_carb_side") or f("carb_choice"):                 s = "Y1"
    elif f("carb_base_or_topping") or f("sweet_sauce_separable"):  s = "Y3"
    elif f("adjustable_drink"):                                    s = "Y4"
    if s:
        if v3 and not f("keto_option_exists"):     return "nonKeto", "R7"
        return "modifiable", s
    if flags & CHECKS:                             return "modifiable", "Y6"
    return "orderAsIs", {"dish": "G1", "deal": "G1", "dip": "G2", "drink": "G3"}[t]


def consistency(item_type, facts, flags):
    """The automatic checks of HANDOFF step 5; returns the list of broken constraints."""
    facts, flags, bad = set(facts), set(flags), []
    if item_type not in ITEM_TYPES: bad.append("unknown item_type")
    if facts - set(FACTS): bad.append("unknown fact")
    if flags - set(FLAGS): bad.append("unknown flag")
    if item_type == "not_a_dish" and (facts or flags): bad.append("not_a_dish with facts or flags")
    if "carb_body" in facts and "keto_core" in facts: bad.append("carb_body with keto_core")
    if "adjustable_drink" in facts and item_type != "drink": bad.append("adjustable_drink on a non-drink")
    if "in_bread" in facts and item_type not in ("dish", "deal"): bad.append("in_bread on a non-dish")
    if "coated" in facts and "check_coating" in flags: bad.append("coated with check_coating")
    if "missing_info" in facts and facts & {"carb_body", "coated", "sweet_or_starch_cooked_in"}: bad.append("missing_info with a red fact")
    return bad


K, IB, CC, KO, FS, BT = "keto_core", "in_bread", "carb_choice", "keto_option_exists", "fixed_carb_side", "carb_base_or_topping"
TABLE = [  # (dish, item_type, facts, flags, V2, V3) - HANDOFF step 3
    ("פרגית בפיתה", "dish", {K, IB}, set(), ("modifiable", "Y2"), ("nonKeto", "R7")),
    ("שווארמה, פיתה / לאפה / צלחת", "dish", {K, CC, KO}, set(), ("modifiable", "Y1"), ("modifiable", "Y1")),
    ("קבב בצלחת עם צ'יפס וחומוס", "dish", {K, FS}, {"check_binder"}, ("modifiable", "Y1"), ("nonKeto", "R7")),
    ("סלט קיסר, ללא קרוטונים", "dish", {K, BT, KO}, set(), ("modifiable", "Y3"), ("modifiable", "Y3")),
    ("סלט קיסר עם קרוטונים, בלי אפשרויות", "dish", {K, BT}, set(), ("modifiable", "Y3"), ("nonKeto", "R7")),
    ("טאקו בשר", "dish", {IB}, set(), ("nonKeto", "R4"), ("nonKeto", "R4")),
    ("קפה הפוך", "drink", {"adjustable_drink"}, set(), ("modifiable", "Y4"), ("nonKeto", "R7")),
    ("מרק היום", "dish", {"missing_info"}, set(), ("modifiable", "Y5"), ("modifiable", "Y5")),
    ("כרובית מטוגנת", "dish", {K}, {"check_coating"}, ("modifiable", "Y6"), ("modifiable", "Y6")),
    ("קציצות ברוטב עגבניות", "dish", {K}, {"check_binder"}, ("modifiable", "Y6"), ("modifiable", "Y6")),
    ("קארי עוף, בלי אורז", "dish", {K}, {"check_sugar_or_starch"}, ("modifiable", "Y6"), ("modifiable", "Y6")),
    ("מטבוחה", "dip", {K}, {"check_sugar_or_starch"}, ("modifiable", "Y6"), ("modifiable", "Y6")),
    ("סטייק אנטריקוט", "dish", {K}, set(), ("orderAsIs", "G1"), ("orderAsIs", "G1")),
    ("מולים בחמאה ושום", "dish", {K}, {"small_portion"}, ("orderAsIs", "G1"), ("orderAsIs", "G1")),
    ("קולה זירו", "drink", set(), {"gray_keto"}, ("orderAsIs", "G3"), ("orderAsIs", "G3")),
    ("טחינה 500 מ\"ל", "dip", {K}, set(), ("orderAsIs", "G2"), ("orderAsIs", "G2")),
    ("עמבה", "dip", {"carb_body"}, set(), ("nonKeto", "R5"), ("nonKeto", "R5")),
    ("חומוס בשר", "dish", {"carb_body"}, set(), ("nonKeto", "R1"), ("nonKeto", "R1")),
    ("שניצל בצלחת", "dish", {K, "coated"}, set(), ("nonKeto", "R2"), ("nonKeto", "R2")),
    ("עוף בטריאקי", "dish", {K, "sweet_or_starch_cooked_in"}, set(), ("nonKeto", "R3"), ("nonKeto", "R3")),
    ("דיל פיצה ושתייה", "deal", {CC}, set(), ("nonKeto", "R6"), ("nonKeto", "R6")),
    ("סכו\"ם חד פעמי", "not_a_dish", set(), set(), ("notADish", "N1"), ("notADish", "N1")),
]


def approved_facts(d):
    """The true facts of an approved dish; keto_option_exists is a separate field in APPROVED_170.json."""
    return set(d["facts"]) | ({"keto_option_exists"} if d.get("keto_option_exists") else set())


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    here = Path(__file__).resolve().parent
    res = {"table": [], "approved": {"n": 0, "v2_ok": 0, "v3_ok": 0, "mismatch": [], "consistency": []}}
    for name, t, facts, flags, v2, v3 in TABLE:
        a, b = derive(t, facts, flags, False), derive(t, facts, flags, True)
        res["table"].append({"dish": name, "item_type": t, "facts": sorted(facts), "flags": sorted(flags),
                             "v2": list(a), "v3": list(b), "ok": a == v2 and b == v3})
    if not (here / "APPROVED_170.json").exists():
        ok = sum(x["ok"] for x in res["table"])
        print("unit table:", ok, "/", len(TABLE))
        print("approved-dish replay skipped: APPROVED_170.json is not present (it is not in git)")
        sys.exit(0 if ok == len(TABLE) else 1)
    for d in json.load(open(here / "APPROVED_170.json", encoding="utf-8")):
        facts = approved_facts(d)
        a, b = derive(d["item_type"], facts, d["flags"], False), derive(d["item_type"], facts, d["flags"], True)
        ok2, ok3 = a == (d["v2_label"], d["v2_rule"]), b == (d["v3_label"], d["v3_rule"])
        r = res["approved"]; r["n"] += 1; r["v2_ok"] += ok2; r["v3_ok"] += ok3
        if not (ok2 and ok3):
            r["mismatch"].append({"dish_id": d["dish_id"], "name": d["name"], "facts": sorted(facts), "flags": d["flags"],
                                  "file": [d["v2_label"], d["v2_rule"], d["v3_label"], d["v3_rule"]], "derive": [*a, *b]})
        bad = consistency(d["item_type"], facts, d["flags"])
        if bad:
            r["consistency"].append({"dish_id": d["dish_id"], "name": d["name"], "broken": bad})
    res["table_ok"] = sum(x["ok"] for x in res["table"])
    json.dump(res, open(here / "step3_tests.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("unit table:", res["table_ok"], "/", len(TABLE))
    print("approved 170: V2", res["approved"]["v2_ok"], "V3", res["approved"]["v3_ok"], "of", res["approved"]["n"])
    for m in res["approved"]["mismatch"] + res["approved"]["consistency"]:
        print(json.dumps(m, ensure_ascii=False))
    sys.exit(0 if res["table_ok"] == len(TABLE) and not res["approved"]["mismatch"] else 1)


if __name__ == "__main__":
    main()
