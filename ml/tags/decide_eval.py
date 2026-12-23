"""The improved decision code (decide.py) against the colour head and the old hard tree, on dev, with one confirmation on gold.

    ml/.venv/Scripts/python.exe ml/tags/decide_eval.py
Nothing is tuned on dev except the colour head's temperature from step 9 (one number per model). Green is compared as a
ranking: precision when 50%, 70% and 80% of the truly green dishes are shown, so no threshold is chosen.
Routes: head | hard tree (0.5) | most probable allowed tags | soft tree | soft tree without forbidden combinations |
mean of head and soft tree | green only when head, rule code and soft tree all say green.
Writes DECIDE_EVAL.json and reports/decide.html.
"""
import json, sys
from pathlib import Path

import numpy as np
from sklearn.metrics import average_precision_score, f1_score

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from decide import LABELS, map_tree, soft_tree  # noqa: E402
from derive import FACTS, FLAGS, ITEM_TYPES, consistency, derive  # noqa: E402

RUNS = HERE.parent / "runs"
RULES = {"v2": ["G1", "G2", "G3", "Y1", "Y2", "Y3", "Y4", "Y5", "Y6", "R1", "R2", "R3", "R4", "R5", "R6", "N1"]}
RULES["v3"] = RULES["v2"] + ["R7"]
COL = {"G": 0, "Y": 1, "R": 2, "N": 3}
sig = lambda x: 1 / (1 + np.exp(-x))


def softmax(z):
    z = z - z.max(1, keepdims=True); e = np.exp(z); return e / e.sum(1, keepdims=True)


def hard(ptype, pf, pl, v3):
    out = []
    for k in range(len(ptype)):
        it = ITEM_TYPES[ptype[k].argmax()]; fs = [f for j, f in enumerate(FACTS) if pf[k, j] >= 0.5]; fl = [f for j, f in enumerate(FLAGS) if pl[k, j] >= 0.5]
        out.append(-1 if consistency(it, fs, fl) else LABELS.index(derive(it, fs, fl, v3)[0]))
    return np.array(out)


def score(t, pred, pgreen=None):
    g = pred == 0
    s = {"accuracy": float((t == pred).mean()), "macro_f1": float(f1_score(t, pred, average="macro", labels=[0, 1, 2, 3], zero_division=0)),
         "green_verdicts": int(g.sum()), "green_correct": int((t[g] == 0).sum()), "green_precision": float((t[g] == 0).mean()) if g.any() else None,
         "green_recall": float(g[t == 0].mean()) if (t == 0).any() else None, "red_called_green": int(((t == 2) & g).sum()), "undecided": int((pred == -1).sum())}
    if pgreen is not None:
        isg = t == 0; order = np.argsort(-pgreen); hit = isg[order]; cum = np.cumsum(hit); total = isg.sum()
        s["green_average_precision"] = float(average_precision_score(isg, pgreen))
        for rc in (0.5, 0.7, 0.8):
            k = int(np.searchsorted(cum, np.ceil(rc * total)))      # the shortest top-list that holds that share of the true greens
            top = order[:k + 1]
            s[f"green_at_{int(rc * 100)}"] = {"shown": int(len(top)), "correct": int(isg[top].sum()), "precision": float(isg[top].mean()), "red": int((t[top] == 2).sum())}
    return s


ROUTES = [("head", "ראש הצבע"), ("hard", "העץ הישן (חיתוך ב-0.5)"), ("map", "הצירוף העקבי הסביר ביותר"), ("soft", "עץ רך"), ("soft_c", "עץ רך, בלי צירופים אסורים"),
          ("blend", "ממוצע של ראש הצבע והעץ הרך"), ("unanimous", "ירוק רק פה אחד (ראש, קוד חוק, עץ רך)")]


def routes(o, t, v, T):
    ptype, pf, pl = softmax(o["type"]), sig(o["facts"]), sig(o["flags"]); v3 = v == "v3"
    ph = softmax(o["colour"] / T); ps = soft_tree(ptype, pf, pl, v3); pc = soft_tree(ptype, pf, pl, v3, consistent=True); pb = (ph + pc) / 2
    rule = np.array([COL[RULES[v][k][0]] for k in o["rule"].argmax(1)])
    head, soft = ph.argmax(1), pc.argmax(1)
    un = head.copy(); veto = (head == 0) & ~((rule == 0) & (soft == 0))
    un[veto] = np.where(ph[veto][:, 1:].argmax(1) >= 0, ph[veto][:, 1:].argmax(1) + 1, 1)          # a vetoed green falls to the head's next colour
    return {"head": score(t, head, ph[:, 0]), "hard": score(t, hard(ptype, pf, pl, v3)), "map": score(t, map_tree(ptype, pf, pl, v3)),
            "soft": score(t, ps.argmax(1), ps[:, 0]), "soft_c": score(t, soft, pc[:, 0]), "blend": score(t, pb.argmax(1), pb[:, 0]),
            "unanimous": score(t, un, np.minimum(ph[:, 0], pc[:, 0]) * (rule == 0))}


def main():
    import report as R
    sys.stdout.reconfigure(encoding="utf-8")
    data = {}
    for l in open(HERE / "train_data.jsonl", encoding="utf-8"):
        r = json.loads(l); data[r["id"]] = r
    E = json.load(open(HERE / "EVAL.json", encoding="utf-8"))
    gold_ids = {d["dish_id"] for d in json.load(open(HERE / "APPROVED_170.json", encoding="utf-8")) if d["role"] == "gold"}
    res = {"dev": {}, "gold": {}}
    for run in sorted(RUNS.glob("tags_v[23]_tags/seed_*")):
        v = run.parent.name.split("_")[1]; key = f"{v}/{run.name}"; T = E["runs"][f"{v}_tags/{run.name}"]["temperature"]
        for split in ("dev", "gold"):
            o = dict(np.load(run / f"outputs_{split}.npz"))
            if split == "gold":
                keep = np.array([i in gold_ids for i in o["ids"]]); o = {k: x[keep] for k, x in o.items()}
            t = np.array([LABELS.index(data[i][v][0]) for i in o["ids"]])
            res[split][key] = routes(o, t, v, T)
        d = res["dev"][key]
        print(key, " | ".join(f"{r} acc {d[r]['accuracy']:.4f} g {d[r]['green_correct']}/{d[r]['green_verdicts']} red {d[r]['red_called_green']}" + (f" @70 {d[r]['green_at_70']['precision']:.3f}" if 'green_at_70' in d[r] else "") for r, _ in ROUTES), flush=True)
    json.dump(res, open(HERE / "DECIDE_EVAL.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    table = R.table
    pc = lambda x: "–" if x is None else f"{100 * x:.1f}%"
    keys = list(res["dev"]); nm = lambda k: f"{k.split('/')[0].upper()}, {k.split('/')[1].replace('seed_', 'seed ')}"
    avg = lambda split, r, m: float(np.mean([res[split][k][r][m] for k in keys]))
    tot = lambda split, r, m: int(sum(res[split][k][r][m] for k in keys))
    gsum = lambda split, r: f"{tot(split, r, 'green_correct')} / {tot(split, r, 'green_verdicts')} ({pc(tot(split, r, 'green_correct') / max(tot(split, r, 'green_verdicts'), 1))})"
    at = lambda split, r, n: (lambda c, s: f"{c} / {s} ({pc(c / s)})")(sum(res[split][k][r][f"green_at_{n}"]["correct"] for k in keys), sum(res[split][k][r][f"green_at_{n}"]["shown"] for k in keys)) if "green_at_70" in res[split][keys[0]][r] else "–"
    body = R.kpis([("העץ הישן, דיוק", pc(avg("dev", "hard", "accuracy"))), ("העץ הרך, דיוק", pc(avg("dev", "soft_c", "accuracy"))), ("ראש הצבע, דיוק", pc(avg("dev", "head", "accuracy"))), ("הממוצע של שניהם, דיוק", pc(avg("dev", "blend", "accuracy")))])
    body += f"""<section class="ask"><h2>מה יצא</h2><ul>
<li><b>הקוד החדש סוגר את רוב הפער מראש הצבע.</b> הדיוק של הכרעה מהתגים בלבד עלה מ-{pc(avg('dev', 'hard', 'accuracy'))} (העץ הישן) ל-{pc(avg('dev', 'soft_c', 'accuracy'))} (העץ הרך), מול {pc(avg('dev', 'head', 'accuracy'))} של ראש הצבע.</li>
<li><b>בירוק השיפור גדול יותר:</b> העץ הישן קרא ירוק נכון ב-{gsum('dev', 'hard')}, והעץ הרך ב-{gsum('dev', 'soft_c')}. אדומות שנקראו ירוקות: {tot('dev', 'hard', 'red_called_green')} בעץ הישן, {tot('dev', 'soft_c', 'red_called_green')} ברך, {tot('dev', 'head', 'red_called_green')} בראש הצבע (סכום ארבעת המודלים).</li>
<li><b>השילוב עם ראש הצבע לא מוסיף דיוק:</b> הממוצע של ראש הצבע והעץ הרך נותן {pc(avg('dev', 'blend', 'accuracy'))}, כמעט זהה ל-{pc(avg('dev', 'head', 'accuracy'))} של ראש הצבע לבדו. הוא קורא ירוק ליותר מנות ({gsum('dev', 'blend')}) בדיוק נמוך יותר.</li>
<li><b>"ירוק פה אחד" משפר מעט את דיוק הירוק:</b> {gsum('dev', 'unanimous')}, מול {gsum('dev', 'head')} בראש הצבע, במחיר של פחות מנות ירוקות.</li>
<li><b>השורה התחתונה: אף דרך לא מדרגת ירוקים טוב יותר מראש הצבע.</b> בכיסוי קבוע (הטבלה השלישית) ראש הצבע, הממוצע ו"פה אחד" נותנים אותו דיוק עד כדי מנה או שתיים. הקוד השתפר מאוד כמכריע מהתגים בלבד, אבל הוא לא מקרב אותנו ליעד של 99%.</li>
<li>שום דבר לא כוונן על dev, חוץ מטמפרטורה אחת לכל מודל משלב 9. על 130 מנות הזהב התמונה מופיעה למטה.</li></ul></section>
<section><h2>כל הדרכים על dev</h2><p>ממוצע ארבעת מודלי התגים (V2 ו-V3, שני seeds). בירוק: סכום ארבעתם.</p>
{table(["דרך ההכרעה", "דיוק", "macro-F1", "ירוק נכון / נקרא ירוק", "אדום שנקרא ירוק", "לא הוכרע"], [[n, pc(avg("dev", r, "accuracy")), f"{avg('dev', r, 'macro_f1'):.3f}", gsum("dev", r), tot("dev", r, "red_called_green"), tot("dev", r, "undecided")] for r, n in ROUTES])}</section>
<section><h2>הירוק בכיסוי קבוע</h2><p>מדרגים את המנות לפי הביטחון בירוק, ומציגים מלמעלה עד שמכסים חלק קבוע מהמנות הירוקות האמיתיות. כך משווים בלי לבחור סף. ירוק נכון / מוצג, סכום ארבעת המודלים.</p>
{table(["דרך ההכרעה", "כשמוצגות 50% מהירוקות", "70%", "80%", "average precision"], [[n, at("dev", r, 50), at("dev", r, 70), at("dev", r, 80), f"{avg('dev', r, 'green_average_precision'):.3f}"] for r, n in ROUTES if "green_at_70" in res["dev"][keys[0]][r]])}</section>
<section><h2>לכל מודל בנפרד (dev, דיוק)</h2>
{table(["מודל"] + [n for _, n in ROUTES], [[nm(k)] + [pc(res["dev"][k][r]["accuracy"]) for r, _ in ROUTES] for k in keys])}
<h3>ירוק נכון / נקרא ירוק</h3>
{table(["מודל"] + [n for _, n in ROUTES], [[nm(k)] + [f"{res['dev'][k][r]['green_correct']} / {res['dev'][k][r]['green_verdicts']}" for r, _ in ROUTES] for k in keys])}</section>
<section><h2>אישור על 130 מנות הזהב</h2><p>אותו קוד בדיוק, בלי שום שינוי. נכון מתוך 130 לכל מודל; בירוק סכום ארבעתם.</p>
{table(["דרך ההכרעה"] + [nm(k) for k in keys] + ["ירוק נכון / נקרא ירוק", "אדום שנקרא ירוק"], [[n] + [round(res["gold"][k][r]["accuracy"] * 130) for k in keys] + [gsum("gold", r), tot("gold", r, "red_called_green")] for r, n in ROUTES])}
<p class="mut">130 מנות עם כ-20 ירוקות: הפרש של מנה או שתיים בין שורות אינו הפרש.</p></section>
<section><h2>מה השתנה בקוד</h2><ul>
<li><b>עץ רך:</b> במקום לחתוך כל עובדה ב"כן" או "לא", מחשבים לכל אחד מ-40,960 הצירופים האפשריים (12 עובדות, יש או אין שאלה למטבח, 5 סוגי פריט) את ההסתברות שלו ואת הצבע שהעץ נותן לו, ומסכמים. מנה עם 40% ל"גוף המנה פחמימה" כבר לא יוצאת ירוקה בביטחון.</li>
<li><b>בלי צירופים אסורים:</b> צירופים שהכללים אוסרים (למשל גוף פחמימה יחד עם ליבה קיטו) מוסרים מהחישוב. כך אין יותר מנות "לא הוכרע".</li>
<li><b>ממוצע עם ראש הצבע:</b> ממוצע פשוט של שתי ההתפלגויות, בלי משקל מכוונן.</li>
<li><b>ירוק פה אחד:</b> ירוק רק כשראש הצבע, קוד החוק והעץ הרך מסכימים; אחרת הצבע הבא של ראש הצבע.</li>
<li>הקוד: <code>ml/tags/decide.py</code>. הוא משתמש ב-<code>derive</code> כמו שהוא, ולא משנה את העצים.</li></ul></section>
<section><h2>מגבלות</h2><ul><li>dev נמדד מול התיוגים של המתייגים, והאפוק של כל מודל נבחר על אותו dev לפי ראש הצבע.</li>
<li>החישוב מניח שהעובדות בלתי תלויות זו בזו. זה לא מדויק, וזו כנראה הסיבה שהעץ הרך עדיין לא משיג את ראש הצבע לבדו.</li>
<li>test לא נבדק: הוא נוקד פעם אחת בשלב 9, ולא השתמשתי בו כדי לבחור בין הדרכים.</li>
<li>כל המספרים: <code>ml/tags/DECIDE_EVAL.json</code>.</li></ul></section>"""
    (HERE / "reports" / "decide.html").write_text(R.page("הכרעת צבע מהתגים: הקוד המשופר", "העץ הרך מול העץ הישן ומול ראש הצבע, על dev, עם אישור על 130 מנות הזהב.", body), encoding="utf-8")
    for split in ("dev", "gold"):
        print(split, {r: (round(avg(split, r, "accuracy"), 4), gsum(split, r), tot(split, r, "red_called_green")) for r, _ in ROUTES})
    print({r: (at("dev", r, 50), at("dev", r, 70), at("dev", r, 80)) for r, _ in ROUTES})


if __name__ == "__main__":
    main()
