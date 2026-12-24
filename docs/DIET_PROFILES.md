# Dish facts and diet profiles

**Status: the rules are decided (decision D64 in `architecture.md`). The
owner answered the open questions on 2026-12-22. Nothing in the app or the
server uses them yet, and the model that fills the facts (Claude Haiku 5.5,
D93) is not switched on.**

**Version 2, 2026-12-22.** Version 1 was written the same day from general
knowledge. The owner said it lacked research. A research round followed
(`docs/DIET_RESEARCH.md`), she ruled on four points, and this version was
rewritten from both. The second section below lists every change.

**Version 3, 2026-12-22 (evening).** The owner answered 23 of the 25
decisions put to her. Most of her answers keep version 2's default. The
first section below lists the ones that changed a rule.

It specifies how the app can serve many ordinary dietary preferences from
one reading of each dish.

> **About the number.** The brief calls this "draft D53". On the branch
> `claude/all-diets` D53 is already Komeet Premium and the log ends at
> D63, so this is written as **D64**. The number may move again.

**How to read the evidence marks.** Every rule that the research touched
carries one of four marks:

| Mark | Meaning |
|---|---|
| **Sourced** | A page that was opened says it. The page is named, and its address is beside the rule or in `docs/DIET_RESEARCH.md`. |
| **Inference** | Reasoned from sourced facts. No source says it in these words. |
| **Owner's ruling** | The owner decided it on 2026-12-22. It outranks any source. |
| **Unknown** | No source was read. The rule says what the code does meanwhile. |

Contents:

- [What changed in version 3: the owner's answers](#what-changed-in-version-3-the-owners-answers)
- [What changed in version 2 and why](#what-changed-in-version-2-and-why)

1. [The idea in one page](#1-the-idea-in-one-page)
2. [Glossary](#2-glossary)
3. [The fact record](#3-the-fact-record)
4. [The fourteen ingredient groups](#4-the-fourteen-ingredient-groups)
5. [Boundary cases, each decided one way](#5-boundary-cases-each-decided-one-way)
6. [How a role is chosen](#6-how-a-role-is-chosen)
7. [The protein level](#7-the-protein-level)
8. [Verdicts, rule codes and notes](#8-verdicts-rule-codes-and-notes)
9. [The profiles of version 1 of the app](#9-the-profiles-of-version-1-of-the-app)
10. [Combining preferences](#10-combining-preferences)
11. [Restaurant mode and delivery mode](#11-restaurant-mode-and-delivery-mode)
12. [The waiter lines](#12-the-waiter-lines)
13. [The fixed safety wording](#13-the-fixed-safety-wording)
14. [The unit table](#14-the-unit-table)
15. [What the facts cannot know](#15-what-the-facts-cannot-know)
16. [Open points for the owner](#16-open-points-for-the-owner)
17. [Where the code is](#17-where-the-code-is)

---

## What changed in version 3: the owner's answers

"Decision N" is the number on the decisions page she answered. Section 16
lists all 25 with her answer.

| Decision | Version 2 | Her answer | What changed | Rows it moved |
|---|---|---|---|---|
| 5. What dairy-free is for | All dairy, one profile | Two separate settings | A new profile, `lactose_free`, beside `dairy_free`. A new dairy kind, `low_lactose`: hard cheese, or dairy the menu calls lactose-free. Lactose-free avoids only dairy of kind `other`. | none for dairy-free; the new column |
| 7. Rennet | A soft note for vegetarians | Not mentioned at all | The note `rennet` and the field `ingredient_flags` are deleted. | 9 (its note) |
| 8. Gelatin and pescatarians | Avoided | Not avoided, "only if it is beef gelatin" | `gelatin` leaves pescatarian's avoid-set. When the menu's words name the animal ("ג'לטין בקר"), the record gives `meat` the same role, and pescatarian refuses the meat. | 36, 69, 70: pescatarian to yes; new 72 |
| 9. Shellfish | Included, no other option | Included, and a separate "no shellfish" preference | A fourteenth group, `shellfish`, always inside `fish_seafood`, and a new profile, `no_shellfish`. | new 73, 75; the new column |
| 19. Grilled steak and dairy-free | Ask about butter on every steak | Ask only when butter is written ("it usually is written") | A steak's unwritten butter is no longer `possible`. | 1: dairy-free change to yes |
| 21. Date syrup and maple under paleo | Refused, as added sugar | Accepted with a note, like honey | A new fact, `sugar_kind` (`syrup` or `other`), and the note `paleo_syrup`. Paleo avoids only added sugar of kind `other`. | new 74 |

Her answer to decision 8 is short, and it was read this way: gelatin whose
source the menu does not name is not a question for a pescatarian.

Two things follow from her answers and were not asked: the safety wording
(section 13) also goes with `lactose_free` and `no_shellfish`, because both
name something people are allergic or intolerant to; and crab sticks are
`possible` shellfish (4.8).

---

## The owner's answers of 2026-12-23

She read a second reading of 100 real dishes and answered five questions.
The fact record and the code of the rules did not change: only what counts
as a hidden ingredient, and how a sandwich and a wrapper are read.

| Question | Her answer | What changed | Rows |
|---|---|---|---|
| Six hidden ingredients the lists did not hold | Add all six | `possible`: wheat in injera (4.2); butter in pie dough and in malawach, yogurt in rogan josh (4.1); egg in tempura (4.9); honey in granola (4.10). Each was checked against a source first. | 80, 81, 83 to 86 |
| A house dressing the menu does not describe | Ask under keto, paleo and whole food too, not only under no added sugar | `added_sugar` is `possible`, and the flag `check_sugar_or_starch` is raised (4.11) | 82 |
| Shakshuka under keto | It fits, without the bread | Nothing: the rules already say so | 10 |
| A sandwich | "Think it through with the nutrition expert" | **Replaced the same evening by the bread rule below.** It said: a sandwich is its filling on a plate | 76 |
| A thin wrapper under low carb | "Check with the nutrition expert" | A thin wrapper is one moderate component. A starch body, or a starch in the filling, is `high` (3.2) | 77, 78, 79 |

The last one is **inference**: the expert's reading, not a published rule.

**The bread rule** (her decision of the same evening, D80). It replaces the
answer about a sandwich.

| The dish | Keto, low carb, gluten free, paleo | Whole food |
|---|---|---|
| A sandwich, a baguette, a filled bagel, a hot dog in a bun | Does not fit: the bread is the dish | Does not fit, unless the menu says the bread is whole |
| A filled tortilla, wrap, burrito or laffa roll | The same | The same |
| An injera roll | The same, but gluten free asks: teff has no gluten, and some mix it with wheat | The same |
| A taco | The same. A corn taco is judged for gluten by its own flour | The same |
| A burger in a bun | With a change: without the bun | With a change |
| Shawarma, falafel, sabich, schnitzel, kebab or skewers in a pita or laffa | Ask: "Do you have this on a plate?" When the menu offers a plate: with a change | The same |
| A dish laid on bread | With a change. Does not fit when the name itself is bruschetta, toast, crostini or an open sandwich | The same |
| Bread beside the dish | With a change | With a change |

Another reason to refuse stays a reason: a schnitzel in a pita does not fit
gluten free, for its coating. No other preference reads the bread: the cheese
in a sandwich can still be left out. When the bread is the only thing in the
way of every chosen preference, the app adds: "The bread is part of the dish.
Look for a similar salad or plate on the menu."

The rule is kept twice. The model's instructions say it, and
`backend/app/facts/bread.py` applies it to every record from the menu's own
words, so that a model that misses it is corrected at no cost. What the words
of the rule leave open is **inference**:

| Case | Decision |
|---|---|
| A pita or laffa with another filling | Ask for a plate, like shawarma. |
| Bread to choose, a plate or a salad among the choices | With a change. With only breads to choose: as the bread itself. |
| A burger in a tortilla | A wrap. |
| Whole bread, or bread without gluten, as a choice | With a change, for whole food or for gluten free. |
| Arayes, a quesadilla, a toastie | Cooked with the bread, so the bread is the dish. As before. |
| A burger that names no bun | Judged as a burger in a bun (D89, 2026-12-24). |
| A bread for a name, and no filling written | The bread is refused, and every other preference asks. |

**Four more answers, at 23:37 the same evening** (issue #872).

| Question | Her answer | Where |
|---|---|---|
| A cake whose flour the menu does not write | It has flour: gluten free is refused. A cheesecake, a soufflé, a cake of nuts and a keto cake are asked about | Sections 4.2 and 5 |
| The gluten of an injera roll | Ask. Its bread is still the dish for keto, low carb, paleo and whole food | Section 5 |
| The question lines of a menu that makes no changes, the English on bread, and the safety text of every mix | Approved as they stand | Sections 12 and 13 |
| "Vegan" on the menu, beside a cheese that it names | The menu's word still wins, as before | Section 5 |

**Nine more answers, in the night of 2026-12-24**, and seventeen smaller gaps
settled with them (decision D89). Where one of the seventeen disagreed with a
row of the unit table, the row won.

| Question | Her answer |
|---|---|
| A side with no name ("with a side") | Ask: keto, low carb, paleo and whole food |
| A sauce or a side to choose, and one of them fits | It fits with a change: choose that one. When none fits, the dish is judged as if it is there |
| A sandwich whose filling only the description names | The filling is the dish, and cannot be left out |
| Gnocchi, tiramisu, pani puri | Wheat flour is in them, as in a cake, unless the menu says gluten free. (Gnocchi is still to be checked with the nutrition expert.) |
| An Asian sauce, dressing or marinade that is not described | Ask: vegetarian, vegan, no shellfish |
| Polenta and purées of other vegetables | Ask about butter and milk, as for mashed potato |
| A liqueur or a sweet vermouth in a cocktail | It is added sugar |
| Calamari with no word on how; taramasalata; a panko coating | Ask: about flour in the first two, about egg in the third |
| A sausage | Keto and low carb fit. Gluten free and no added sugar ask |

**Four more answers, on the evening page of 2026-12-24** (decision D96):

| Question | Her answer |
|---|---|
| Do cheese and egg count as protein? | Yes, as a main part of the dish: high protein fits if protein is added. Some Parmesan over a salad does not count |
| Hummus, aubergine or olives as a starter | Not judged for protein, like a dip. Hummus as a main is judged: it fits if protein is added |
| Milk that is usual and not written: malabi, hot chocolate, iced coffee, a chocolate dessert | Ask: dairy-free, lactose-free and vegan. Never "fits" |
| A pizza named for its meat | It does not fit vegetarian. A meat topping that only the description names can be left off |

Later the same day she answered the eleven questions that were open (issue
#843, decision D78). Section 16.1 lists her answers. Six changed a rule: what
fits lactose-free (3.3), a dish the menu says little about (9.1), a potato
under paleo (9.12), fried food the menu does not describe (4.12), a group that
is written in one place and hidden in another (6.2), and a menu that makes no
changes (section 11).

---

## What changed in version 2 and why

This section is the record of version 2. Where the table above differs, the
table above is the rule.

The shape is kept: groups with four roles, evidence, a protein level,
Keton's carb facts and flags, and keto decided by Keton's own tree. Four
things were added to the fact record: `carb_load`, `dairy_kind`, a
thirteenth group `gelatin`, and `ingredient_flags`. A verdict can now carry
**notes**, which never change it.

"Rows" are rows of the unit table (section 14). A row "moved" when a
profile's verdict on it changed. Rows 61 to 71 are new.

### The owner's rulings

| # | Ruling (2026-12-22) | Where it lands |
|---|---|---|
| R1 | Cheese on a pizza cannot realistically be removed. "Without the cheese" is not a suggestion the app makes. A cream sauce is also built in. | Change 5 |
| R2 | Most versions of paleo allow ghee and butter. | Change 8 |
| R3 | High protein: a verdict when chosen alone, a badge when combined. | Kept (9.6). No longer an open point. |
| R4 | Honey is avoided by no added sugar and by vegan. | Kept (9.5, 9.11). No longer an open point. |
| R5 | No kosher feature. | The app takes no kashrut type as an input (section 15). |

### The changes, one per row

| # | Old rule (version 1) | New rule (version 2) | Evidence | Rows it moved |
|---|---|---|---|---|
| 1 | Low carb was Keton's tree with the "small carbs" taken out. It refused every `carb_body`. | Low carb is a carbohydrate budget about three to four times keto's. It reads a new fact, `carb_load`, then sugar, then what can be dropped (9.4). | **Sourced** definitions: under 130 g a day (Feinman 2015, StatPearls), 50 to 130 g (Diabetes UK), tiers (Diet Doctor). **Inference**: the per-dish budgets. | 4, 5, 20, 48, 53 looser; 23, 25, 32 stricter |
| 2 | No fact said how much carbohydrate a dish holds. | `carb_load`, required: `trace`, `moderate`, `high`, `unknown` (3.2). It describes what stays after everything removable is taken away. | **Sourced** grams (USDA). **Inference**: the three classes and their borders. | none alone; it carries change 1 |
| 3 | A legume body (hummus, lentils) was refused by low carb. | One moderate component: suitable for low carb, not for keto. A note says that guides differ on legumes. | **Sourced** split: StatPearls and Diabetes UK include legumes, Diet Doctor avoids them. **Inference**: the verdict. | 4 and 20 no to yes; 5 no to change; new 71 |
| 4 | Low carb tolerated a sweet glaze and a sweet sauce on the side. | Sugar or honey cooked in: not suitable. A sweet sauce that can be left off: change ("sauce on the side"). A possible sugar changes nothing. | **Sourced**: sugar is the first thing low-carb guides drop (Diet Doctor: "The worst choice, period"; Diabetes UK). | 23 change to no; 32 yes to no; 25 yes to change |
| 5 | Cheese on a pizza was `removable`. | `core`. It is `removable`, with `option_exists`, only when the menu offers that pizza without cheese or with a vegan cheese. One topping stays removable. A cream sauce is `core`, as before. | **Owner's ruling** R1. **Sourced**: chefs refuse when a dish is "built around" an ingredient (Irish Times). | 11, 49, 54: dairy-free and vegan change to no; new 61 |
| 6 | `core` or `removable` by four questions. | Six questions, asked in order (section 6). The menu's own offer comes first. | **Inference** from a sourced gradient: kitchens leave things off and swap sides, and refuse to change a recipe (Chowhound, AOL, Tasting Table, Irish Times). | 22 (the tofu is `core`; no verdict moved) |
| 7 | Bread around a filling was removable "if a dish is left without it". | Bread that is a container filled to order is swappable for the plate version, which may be a separate, dearer item. Bread cooked with the filling is `core`: arayes, a toastie. | **Sourced**: one Wolt menu lists every filling in bread and "בצלחת", the plate 46% to 68% dearer; arayes is grilled inside the pita (https://en.wikipedia.org/wiki/Hawawshi). | none; new 65, 66 |
| 8 | Paleo avoided `dairy`, so butter and ghee were refused. | A new fact, `dairy_kind`. Paleo avoids only dairy of kind `other`. Ghee is accepted. Butter is accepted with the note `paleo_butter`. | **Owner's ruling** R2. **Sourced** for ghee: two of the three versions that name it allow it. For butter the count read is one of five versions; the note says "depends on your version". | 19 no to yes; new 62, 63 |
| 9 | Paleo avoided `processed_meat`. | Not avoided. The note `paleo_processed_meat` says versions differ. | **Sourced** split: Cordain's site refuses bacon, Kresser allows it in moderation. | 27 no to change |
| 10 | Paleo accepted honey with no remark. | Accepted, with the note `paleo_honey`. | **Sourced** split: occasional on Cordain's site, refused in the 30-day versions. | none (notes on 32, 60) |
| 11 | Dairy was one fact for every profile. | Still one group. `dairy_kind` says `clarified`, `butter` or `other`. Dairy-free and vegan read every kind as dairy. Dairy-free adds the note `dairy_cooking_fat` when butter or ghee is `possible` or `removable`. | **Sourced**: butter and ghee are on the milk-allergy list (FARE) and "still dairy" (Go Dairy Free); ghee holds under 3 mg of lactose per 100 g, butter about 0.7 g (Portnoi and MacDonald 2015). **Inference**: the soft note. | none (notes on 1, 34, 62) |
| 12 | Gelatin was not tracked. A panna cotta read suitable for a vegetarian. | A thirteenth group, `gelatin`. Vegetarian, pescatarian and vegan avoid it. | **Sourced**: the Vegetarian Society, V-Label and the American Vegan Society exclude gelatin by name. The dessert list is sourced in part (4.14). | 36: vegetarian and pescatarian yes to change; new 69, 70 |
| 13 | Rennet was not tracked. | A flag, `animal_rennet_cheese`, and a soft note for vegetarians. Never a verdict. | **Sourced**: the Vegetarian Society's cheese list. Practice varies (Healthline). | none (note on 9) |
| 14 | Egg was `possible` in schnitzel and challah. | `core` in both. | **Sourced**: an Israeli schnitzel is coated with beaten egg and breadcrumbs; challah is made with eggs (Wikipedia). | none (facts of 2, 3; new 67) |
| 15 | "Oats are not gluten." | Oats and granola are `possible` for gluten. | **Sourced**: ordinary oats are contaminated with wheat (Coeliac UK; https://celiac.org/gluten-free-living/gluten-free-foods/). | 33, 42, 60: gluten-free yes to change |
| 16 | Soy sauce in a stir-fry was `core` gluten. | Soy sauce is a gluten ingredient. Its role is `possible`, unless the sauce is what the dish is (teriyaki, a soy glaze): then `core`. | **Sourced** ingredient (Celiac Disease Foundation). **Inference**: the role. The owner's decision 6. | 56: gluten-free no to change |
| 17 | A grilled steak had no dairy. | `dairy` is `possible`, kind `butter`. Butter written on top is `removable`. | **Sourced**: "You can't see the butter after it melts" (FARE). | 1: dairy-free yes to change; new 62 |
| 18 | Fries and sausages had no gluten. | `possible`: a flour coating on fries, a filler in sausages. | **Sourced**: both are named hidden sources (Celiac Disease Foundation). | 27, 58: gluten-free yes to change; 58: paleo yes to change |
| 19 | Hidden fish: Thai and Vietnamese dishes, Caesar dressing. | Also dashi and bonito (miso soup, Japanese sauces), shrimp paste, oyster sauce in an Asian stir-fry, Worcestershire sauce, kimchi. | **Sourced**: The Takeout, VRG, https://en.wikipedia.org/wiki/Miso_soup. | 56: vegetarian and vegan yes to change; new 64 |
| 20 | Hidden meat: onion soup, risotto, gravy. | Also any soup that names no meat. Lard is named as meat. | **Sourced** rule (Vegetarian Society; VRG on mulukhiya; https://en.wikipedia.org/wiki/French_onion_soup). Where lard hides: **unknown**. | none; new 71 |
| 21 | No added sugar asked wherever sugar was "usual". | It asks only on a short list: sauces, dressings and glazes that are usually sweet, Asian stir-fries, coleslaw, sushi rice, iced coffee and shakes. Never for bread, pickles, a marinade or a tomato sauce. | **Inference**: the long list marks most of a menu "ask". The owner's decision 10. | 56: no added sugar and whole food yes to change (an Asian stir-fry) |
| 22 | Granola's sugar was `possible`. | Granola is sweetened by its recipe, so its sugar takes the granola's own role. | **Sourced**: "rolled oats, nuts, seeds, honey (or other sweeteners such as brown sugar)" (https://en.wikipedia.org/wiki/Granola). | 33: whole food in delivery, change to no; facts of 60 |
| 23 | A kebab had no `added_sugar`. | Unchanged, and now said out loud: two kebab recipes were read, and only one adds date syrup. Both bind with breadcrumbs. | **Sourced**: Makor Rishon; https://www.bhol.co.il/news/1673768. One recipe of two is not a practice. | none |
| 24 | Firm tofu as the body was `high` protein. | Unchanged, now sourced. The EU's "high protein" claim is a different measure and is named in 7. | **Sourced**: half a cup of firm tofu is 21.76 g (USDA). | none; new 68 |
| 25 | Whole food had no stated meaning. | "Minimally processed", said in plain language. Never described as NOVA. | NOVA was not read: **unknown**. The four avoided groups are an **inference**. | none |
| 26 | The app might say "gluten-free". | It says "no gluten ingredients listed". It never says "gluten-free". | **Inference** from three sourced levels of claim (dedicated kitchen, tested product, no gluten ingredients). | none |
| 27 | Mujadara's fried onion was `possible` gluten. | Dropped. No source was found for flour on the onion. | **Unknown**, so not flagged. | 29: gluten-free change to yes |
| 28 | Low carb used Keton's waiter lines. | Low carb has its own actions: leave the sweet sauce off, without the bread, swap or halve the side, without the topping (section 12). | **Sourced**: the ordinary requests in diner guides (Diet Doctor). **Inference**: "halve". | none |
| 29 | Quinoa, buckwheat and corn "have no gluten". | Unchanged, now sourced. | **Sourced**: https://celiac.org/gluten-free-living/gluten-free-foods/ names quinoa, buckwheat, corn, rice and millet. | none |

### Two places where this version does not follow the research report

| Point | What the report says | What version 2 does | Why |
|---|---|---|---|
| Delivery mode | A delivery order with no matching option "downgrades swappable to ask", and keeps the simplest leave-offs. | A change the menu does not offer makes the dish not suitable (`X2`, `LX3`), as Keton's delivery mode does (`R7`). | The brief keeps Keton's behaviour. It is open point 4 below. |
| Low carb's order | The brief lists "can be dropped" before "nothing is known". | `missing_info` is read first. | Otherwise low carb would refuse, in delivery mode, a dish that keto only asks about, and low carb must never be stricter than keto. |

---

## 1. The idea in one page

Today Keton answers one question: is this dish keto? A second diet would
need a second model.

The proposal splits the work in two:

1. **A fact extractor reads each dish once.** It answers facts that are true
   whatever the diner eats: "the cheese is built in", "the coating is
   flour", "there is honey in the glaze". The facts are stored with the menu.
2. **A diet profile is a short fixed rule over the facts.** "Dairy-free"
   looks at one fact. "Vegan" looks at six. No model runs when the diner
   changes a preference.

So a new preference costs a rule and a row in a table, not a model.

| | Today | Proposed |
|---|---|---|
| What the model answers | keto verdict, 12 carb facts, 5 flags | the same, plus 14 ingredient groups, a dairy kind, a sugar kind, a protein level and a carb load |
| Who decides a verdict | the owner's tree (`derive`) | the same tree for keto; one short rule per other profile |
| Adding a preference | a new model | a new rule |
| Keto | Keton | Keton, unchanged |

A fact is never one diet's judgement. Version 1 broke that in three places,
and the research found all three: a carbohydrate needs a size, dairy needs
a kind, and an ingredient the dish is built around is `core` until the menu
itself offers a way round.

This document defines the facts and the rules. It does not choose the
extractor (that is the bake-off) and it builds no screen.

---

## 2. Glossary

| Term | Meaning |
|---|---|
| **Dish fact** | Something true of a dish whatever the diner eats. Example: "contains cheese, as a topping". |
| **Fact record** | All the facts of one dish, in one JSON object (`backend/app/facts/dish_facts.schema.json`). |
| **Ingredient group** | One of fourteen families of ingredients a diet may avoid: `dairy`, `gluten`, `grains`, `refined_grain`, `legumes`, `meat`, `fish_seafood`, `shellfish`, `egg`, `honey`, `added_sugar`, `deep_fried`, `processed_meat`, `gelatin`. |
| **Role** | What part a group plays in a dish. One of four values, below. |
| `none` | The group is not in the dish. |
| `core` | The group is built into the dish. The kitchen cannot leave it out. The app suggests another dish. |
| `removable` | The group is a separate part that the kitchen can leave off or swap, or the menu itself offers a way round it. |
| `possible` | The group is not written, but dishes of this kind usually have it. The diner should ask. |
| **Evidence** | The dish's own words that show a group. Copied, never invented. At most 60 characters. Example: `"גבינת פטה"`. |
| **Dairy kind** | Which dairy is in the dish: `clarified` (ghee), `butter`, `low_lactose` (hard cheese) or `other`. |
| **Sugar kind** | Which added sugar is in the dish: `syrup` (date syrup or maple) or `other`. |
| **Carb load** | How much carbohydrate stays once everything removable is taken away: `trace`, `moderate`, `high` or `unknown`. A level, never a number. |
| **Protein level** | How much protein one portion gives: `low`, `medium`, `high` or `unknown`. A level, never a number. |
| **Diet profile** | One dietary preference as a rule over the fact record. Version 1 of the app has thirteen. |
| **Avoidance profile** | A profile that is only a list of groups to avoid (its *avoid-set*). Ten of the thirteen. |
| **Goal profile** | A profile that wants more of something. There is one: `high_protein`. |
| **Verdict** | What a profile says of a dish. One of four values, below. |
| `suitable` | Order it as it is. |
| `modifiable` | It can fit: leave something out, choose an option, or ask the waiter one question. |
| `notSuitable` | It does not fit and cannot be made to fit. |
| `notADish` | The item is not food or drink (cutlery, a delivery fee). |
| **Rule code** | A short code that says which rule gave the verdict. Example: `X1`. |
| **Note** | A remark that goes with a verdict and never changes it. Example: "butter: it depends on your version of paleo". |
| **Combined profile** | Several profiles chosen by one diner. The dish must pass all of them. |
| **Restaurant mode** | The diner can talk to a waiter. Keton's `v2`. |
| **Delivery mode** | The diner cannot talk to anyone. Keton's `v3`. |

The four verdicts are Keton's four colours under diet-neutral names:

| Keton (keto only) | Any profile |
|---|---|
| `orderAsIs` | `suitable` |
| `modifiable` | `modifiable` |
| `nonKeto` | `notSuitable` |
| `notADish` | `notADish` |

---

## 3. The fact record

| Field | Required | Values | Meaning |
|---|---|---|---|
| `item_type` | yes | `dish`, `dip`, `drink`, `deal`, `not_a_dish` | Keton's item types, unchanged. |
| `groups` | yes | all fourteen groups, each with a role | The heart of the record. |
| `evidence` | no | group to a string of at most 60 characters | The dish's words for a group that is not `none`. |
| `option_exists` | no | a list of groups | The `removable` groups the menu itself lets the diner avoid. Section 11. |
| `dairy_kind` | when dairy is not `none` | `none`, `clarified`, `butter`, `low_lactose`, `other` | Section 3.3. |
| `sugar_kind` | when added sugar is not `none` | `none`, `syrup`, `other` | **New.** Section 3.4. |
| `protein_level` | yes | `low`, `medium`, `high`, `unknown` | Section 7. |
| `carb_load` | yes | `trace`, `moderate`, `high`, `unknown` | Section 3.2. |
| `carb_facts` | yes | Keton's twelve facts | Unchanged (`ml/tags/derive.py`). They keep driving keto. |
| `carb_flags` | yes | Keton's five flags | Unchanged. |

### 3.1 What changed in the schema file

This is version 3 of the schema. A version 2 record is not valid under it:
the `shellfish` group is required, a dish with added sugar needs a
`sugar_kind`, and `ingredient_flags` is refused.

| Change in version 3 | Why |
|---|---|
| `shellfish`, a fourteenth group | "No shellfish" is a preference of its own (decision 9). |
| `sugar_kind` | Paleo accepts date syrup and maple syrup and no other sugar (decision 21). |
| `low_lactose`, a dairy kind | Lactose-free accepts hard cheese (decision 5). |
| `ingredient_flags`, removed | Its one flag, on rennet, is not used (decision 7). |

| Change in version 2 | Why |
|---|---|
| `carb_load`, required | Low carb needs the size of the carbohydrate, not only where it sits. |
| `gelatin`, a thirteenth group | Every vegetarian standard read excludes gelatin. |
| `dairy_kind`, optional in the schema | Paleo and dairy-free read butter and ghee differently from cheese. |
| `dairy_kind` may be `none` | A provider's strict output mode makes every key required, so the key needs a value for a dish with no dairy. |

The schema uses only the keywords the bake-off's validator reads (`type`,
`enum`, `required`, `properties`, `additionalProperties`, `items`,
`uniqueItems`, `maxLength`, `$ref`, `$defs`). A rule it cannot say is in
section 3.5 and in `backend/app/facts/record.py`.

### 3.2 `carb_load`

**Definition.** How much carbohydrate stays in the dish after everything
`removable` is taken away: the pita, the bun, the side, the croutons, the
sauce on the side. A level, never a number. The app shows no grams.

| Level | Meaning | Examples |
|---|---|---|
| `trace` | Under about 10 g. | steak, fish, omelette, salad, cheese, tahini, a coffee with milk, dry wine |
| `moderate` | One component of about 10 to 25 g that cannot be removed. | a breaded or floured coating; one thin wrapper round a filling with no starch (a Moroccan cigar, a crispy roll, rice paper); a body of legumes (hummus, falafel, lentil soup, a bean stew); root vegetables; a body of tomato sauce or cooked onion; a few pieces of potato cooked beside meat; fruit; a glass of milk; yogurt |
| `high` | Starch or sugar is the body of the dish, or two or more moderate components that cannot be removed. | pasta, pizza, rice, noodles, potato as the body or cooked in a sauce as the dish, bread that is built in, a dish whose body is dough, dessert, juice, a sweet drink, regular beer; a starch shell the diner bites through (potato, dough, bulgur); a filling of rice, bulgur or noodles; a breaded dish in a sweet sauce |
| `unknown` | The text does not say enough. | soup of the day; a plant-based patty of unnamed contents |

**Where the borders come from.**

| Class | Grams, per stated measure | Keto (about 7 to 10 g a dish) | Low carb (about 30 g a dish) |
|---|---|---|---|
| Starch or sugar is the body: about 35 to 65 g and up | cup of white rice 53.18; baked Russet potato 64.11; quarter-pie pizza slice 58.16; bagel 51.86; cup of macaroni 35.66; large white pita 33.42; cup of orange juice 28.06 | does not fit | does not fit |
| One moderate component: about 10 to 25 g | battered fried chicken 7.68 per 3 oz (about 14 to 18 g for a cutlet of 150 to 200 g, by arithmetic); medium sweet potato 23.61; cup of chopped carrots 12.26; cup of chopped onion 14.94; cup of tomato sauce with onions 24.35; cup of milk 11.35; 6 oz plain low-fat yogurt 11.97 | does not fit as it is | fits |
| Trace | 5 fl oz dry white wine 3.8; 12 fl oz light beer 4.6 | fits | fits |

- **Sourced**: every gram figure, from the USDA carbohydrate list
  (https://www.nal.usda.gov/sites/default/files/page-files/Carbohydrate.pdf).
  The batter row stands in for breadcrumbs.
- **Inference**: the three classes, their borders, the cutlet's weight and
  the two verdict columns. Nobody publishes a per-dish number for low carb.
  The budgets are the daily figures divided by three meals: keto 20 to 50 g
  a day, low carb 50 to 130 g a day (the sources are in 9.4).
- The report's "trace" class is under about 5 g. The line here is about
  10 g, keto's working line for a dish, so that nothing falls between
  `trace` and `moderate`.
- **Unknown**: grams for a hummus plate, a falafel portion, cooked lentils
  or chickpeas, quinoa, a burger bun and regular beer. The USDA list read
  does not hold them. Hummus and falafel are `moderate` by their class (a
  legume body), not by a measured portion: hummus is about 15% carbohydrate
  by weight and falafel about 32% (Wikipedia, secondary figures), and no
  Israeli portion weight was found. Regular beer is `high` because every
  low-carb source read refuses it.

**Wrapped and stuffed dishes** (**inference**, 2026-12-23). Two questions:
is there starch in the filling, and is the wrapper something the diner bites
through? A yes to either makes the load `high`. Estimates for a portion:
four cigars or a crispy avocado roll 14 to 48 g, most of it a sweet topping
that can be left off; mafrum 26 to 44 g, the closest call; cabbage stuffed
with rice 39 to 76 g.

"Served with rice" does not make the load `high`. The rice is a side: it is
recorded by Keton's fact `fixed_carb_side`, and low carb answers
"modifiable", because the portion is unknown.

### 3.3 `dairy_kind`

| Kind | Meaning |
|---|---|
| `none` | The `dairy` role is `none`. The key may also be left out. |
| `clarified` | Ghee, samneh or clarified butter, and no other dairy. |
| `butter` | Butter, and nothing heavier. |
| `low_lactose` | Hard or aged cheese (Parmesan, pecorino, cheddar, gouda, Emmental, Gruyère, "גבינה צהובה"), mozzarella, or dairy the menu itself calls lactose-free, and nothing heavier. |
| `other` | Milk, cream, yogurt, labaneh, ice cream, whey, a fresh, soft or brined cheese (feta, burrata, cream cheese), a cheese the menu does not name, or anything else made of milk. |

When several kinds are in the dish, the heaviest is recorded: `other`, then
`low_lactose`, then `butter`, then `clarified`. For a `possible` dairy the
kind is the one the usual practice means: `butter` in baklava, `other` in
mashed potato (butter or milk).

That butter, ghee and hard cheese are low in lactose is **sourced**
(`docs/DIET_RESEARCH.md`). Which cheeses count as hard is an **inference** on
the careful side. Mozzarella counting among them is the owner's answer of
2026-12-23, always with the note `low_lactose` (8.1). Feta, and a cheese the
menu does not name, stay `other`.

| Who reads it | How |
|---|---|
| dairy-free, vegan | Every kind is dairy. **Sourced**: FARE's milk-allergy list names butter and ghee; Go Dairy Free says of ghee "it's still dairy". |
| dairy-free, as a note | Butter or ghee that is `possible` or `removable` adds `dairy_cooking_fat`: "a little dairy, can usually be cooked in oil". **Inference.** |
| lactose-free | Only `other` is avoided. Section 9.14. |
| paleo | `low_lactose` and `other` are avoided: cheese is cheese. Butter adds a note. Section 9.12. |

### 3.4 `sugar_kind`

| Kind | Meaning |
|---|---|
| `none` | The `added_sugar` role is `none`. The key may also be left out. |
| `syrup` | Date syrup (silan) or maple syrup, and no other added sugar. |
| `other` | Sugar, any other syrup, a sweet sauce, jam, a dessert, a sweetened drink, or a sugar that is only usual and not written. |

When both are in the dish, `other` is recorded. Only paleo reads the kind:
it accepts `syrup` with the note `paleo_syrup` (**owner's decision** 21).
For every other profile a syrup is an added sugar like any other. Agave,
molasses and coconut sugar are `other`: her answer named two syrups.

### 3.5 Rules the schema cannot say

The validator (`backend/app/facts/record.py`) checks the schema and these:

| Rule | Why |
|---|---|
| Evidence is given only for a group that is not `none`, and is not blank. | Evidence for nothing is a mistake. |
| `option_exists` names only groups whose role is `removable`. | A core group has no way round. A possible group is not written. |
| `dairy_kind` is `none` (or left out) exactly when `dairy` is `none`. | The kind describes the dairy that is there. |
| `sugar_kind` is `none` (or left out) exactly when `added_sugar` is `none`. | The kind describes the sugar that is there. |
| An item that is `not_a_dish` has every group `none`, no evidence, protein and carb load `unknown`, no dairy or sugar kind, no carb facts or flags. | Cutlery has no ingredients. |
| `refined_grain` is never stronger than `grains`. | Every refined grain is a grain. |
| `processed_meat` is never stronger than `meat`. | Every processed meat is meat. |
| `shellfish` is never stronger than `fish_seafood`. | All shellfish is seafood. |
| The item type, carb facts and carb flags pass Keton's own nine checks. | The same checks Keton's labels passed. |

**Five keys are the server's own** (D78, D80). The schema does not have them,
so no model is asked for them. The steps of 3.6 add them, in code. A record
may lack all five.

| Key | Meaning | Rule |
|---|---|---|
| `also_possible` | The groups the dish writes in one part and usually hides in another: the flour of a falafel mix, in a pita. | Only groups whose role is `removable` or `core`. |
| `also_dairy_kind` | Which dairy hides there. | Given exactly when `also_possible` names `dairy`. |
| `potato` | The dish's words name a potato. | Never on an item that is not a dish. |
| `bread` | `is_the_dish` or `ask_for_plate`: what the bread rule says of this dish. | Only with `in_bread`. `is_the_dish` only when `grains` is `core` and `keto_core` is not given. |
| `ruled_out` | The groups the menu's own mark says are not in a dish whose contents it does not write: a vegan stew of the day. | Only groups whose role is `none`. Added only with `missing_info`. |

The phone reads what it knows in them and skips the rest.

"Stronger" uses one order: `none` < `possible` < `removable` < `core`.

Six more rules tie the new facts to Keton's carb facts. Each says that low
carb may not see more carbohydrate in a dish than Keton's tree does. They
are what makes "low carb is never stricter than keto" true (9.4).

| # | Rule | Example of a record it refuses |
|---|---|---|
| C1 | With `carb_body` or `coated`, `carb_load` is `moderate` or `high`. | a schnitzel with a `trace` load |
| C2 | `carb_load` is `high` only on a dish Keton's tree refuses. | a steak with a `high` load |
| C3 | `carb_load` is `unknown` only on a dish Keton's tree does not order as it is. | a steak with an `unknown` load |
| C4 | `added_sugar` or `honey` is `core` only on a dish Keton's tree refuses. | a honey glaze with no `sweet_or_starch_cooked_in` |
| C5 | `added_sugar` or `honey` is `removable` only on a dish Keton's tree changes, asks the contents of, or refuses (not `G1` to `G3`, not `Y6`). | a sweet sauce on the side with no `sweet_sauce_separable` |
| C6 | `sweet_sauce_separable` needs `added_sugar` or `honey` at a role that is not `none`. | a separable sweet sauce with no sugar in the record |

### 3.6 What the server mends

A model's record can break these rules. Before it checks the record, the
server mends a mistake that has only one careful reading, and never so that
a dish looks better for any preference (`backend/app/facts/repair.py`). For
example, it drops the question about a coating when the coating is already
written, and it records dairy of an unknown kind as `other`. Everything else
stays refused, and the app shows the dish as not read. The server also
refuses a `dish` whose `grains` is `core` when no carb fact says where the
grain is and keto or low carb would say it fits: cabbage stuffed with rice is
an example. The file lists what is mended, what is not, and why.

Then the server looks the dish up in a table of what such dishes usually hide
(`backend/app/facts/dish_table.py`, D77). A moussaka usually has a white
sauce, so its `dairy` and `gluten` become at least `possible`. The table only
raises roles and adds questions. It also adds the first three keys of 3.5, and
asks about honey, fish sauce, oyster sauce or shrimp paste that a dish marked
vegan names itself (D78, D80).

Around the table, three more steps read the menu's own words (D80):

- **What the menu says** (`backend/app/facts/menu_says.py`). A dish called a
  steak, a schnitzel or a shawarma is meat. A mark such as "vegan" or
  "gluten-free" answers what the model only guessed. A dish sold as keto that
  names no starch hides no flour and no sugar. A dish that the menu also makes
  vegan can lose its animal foods. Teff, oats and a soy sauce that seasons are
  a question about gluten and not a refusal. Coconut milk and peanut butter
  are no dairy. A named fish, seafood or cut of meat ("דניס", "קלמרי", "סינטה") is in
  the dish, whatever the model made of the word. A body of starch is recorded as one in the carb facts too. A
  dessert is low in protein.
- **The bread rule** (`backend/app/facts/bread.py`).
- **The rulings of 2026-12-24** (`backend/app/facts/rulings.py`, D89): a side
  with no name, a sauce to choose, a filling that only the description names, and
  the other cases that a row of the table cannot say.
- **Dishes known by their name** (`backend/app/facts/known_dishes.py`,
  2026-12-24, after the fourth check): a ceviche, a sashimi or a "catch of the
  day" is fish, and a sloppy joe or a bolognese is meat, also when the model
  found neither. The pita of a fattoush can stay off, and a taco of no named
  flour is a question about gluten. A fried fish or potato may be dusted with
  flour: ask. A lemonade has sugar. A chocolate spread has milk. A skordalia
  has none.
- **What the kind of a dish settles** (`backend/app/facts/by_kind.py`, D96):
  cheese or egg as a main part raises the protein level to `medium`; a dip,
  olives, nuts, cooked vegetables or a plain hummus among the starters becomes a
  `dip`; a milk that a model was sure of, and that no word shows, is a question in
  a malabi, a hot chocolate, an iced coffee and a chocolate dessert; the meat or
  the fish that a pizza is named for is `core`.
- **Which sauces are asked about sugar** (`backend/app/facts/sauces.py`, D98): a
  sour dressing on a leaf salad and beef that is cooked slowly are a question; a
  guess about sugar that rests only on a rich sauce, such as an aioli or a
  mushroom cream, goes (4.11).

These steps may also take a question away. Each word list says what it does
not cover: "vegan option" is not a vegan dish, and "keto" says nothing about
the gluten of a bread. Added on 2026-12-24, from the rules above: a plain tomato
sauce and pickles lose the question about sugar; "seafood" is shellfish; fries
and an unnamed coating are a question about flour; one thin sheet is a moderate
load, and a shell of dough a high one; the cream of a pasta is its sauce; a soup
never follows the bread rule. **A doubt keeps the caution** (2026-12-24): a mark that
is one value of a choice ("chicken / vegan"), about one part ("gluten-free bun"),
or shared by a heading of two kinds ("vegetarian / vegan") is not the dish's.
(V) and (VG) are read as vegetarian, because menus differ on them.

---

## 4. The fourteen ingredient groups

Each group below has: a definition, what counts, what does not, example
words in Hebrew and English, and its hard cases. The Hebrew word lists are
working lists from knowledge of Israeli menus. They were not checked
against real menus: **unknown** until they are.

### 4.1 `dairy`

**Definition.** Milk of any animal, and anything made from it. **Sourced**:
dairy is the group of foods made from animal milk; lactose is only its
sugar, and lactose-free milk is still dairy (Monash University).

| | |
|---|---|
| Counts | milk, cream, sour cream, butter, ghee, yogurt, labneh, every cheese, whey, ice cream, milk chocolate, cream and cheese sauces (Alfredo, rosé, béchamel) |
| Does not count | eggs, mayonnaise, coconut milk or cream, soy, oat or almond "milk", cocoa butter, peanut butter, tahini |
| Hebrew | חלב, שמנת, שמנת חמוצה, חמאה, גהי, יוגורט, לבנה, גבינה, פטה, מוצרלה, פרמזן, חלומי, קוטג', גלידה, רוטב רוזה, אלפרדו |
| English | milk, cream, butter, ghee, yogurt, labneh, cheese, feta, mozzarella, parmesan, halloumi, ice cream, Alfredo |
| `core` by name | Crème brûlée, panna cotta (cream). A pizza, a Margherita and a caprese (cheese). The cheese of a pizza is of kind `other` unless the menu names one with little lactose (D92). Pancakes, waffles, crepes and French toast (milk in the batter) (D89). |
| Hidden, `possible` | Mashed potato, polenta and a purée of another vegetable (butter or milk). A pizza whose whole list of toppings names no cheese. Baklava and other filo pastry (butter or oil between the layers; **sourced**, https://en.wikipedia.org/wiki/Baklava). Malawach ("either butter, clarified butter, or margarine if pareve", https://en.wikipedia.org/wiki/Malawach): kind `butter`. The dough of a pie, a tart or a quiche ("lard, shortening, butter or traditional margarine", https://en.wikipedia.org/wiki/Shortcrust_pastry): kind `butter`. A North Indian curry that names no dairy (masala, korma, makhani, tikka, rogan josh: "others add yoghurt", https://en.wikipedia.org/wiki/Rogan_josh): kind `other`. Another curry is flagged only when its text names dairy. Plain "chocolate". A malabi, a hot chocolate, an iced coffee and a chocolate dessert (mousse, fondant, soufflé, brownie, chocolate cake), dark chocolate too: kind `other` (**owner's decision**, D96). Not when the menu says vegan, parve or dairy-free, not when it names a plant's milk, and not in a black iced coffee. |
| Not in Israel | An Israeli schnitzel is fried in oil, shawarma comes with tahini, challah is parve: dairy is `none` (**sourced**, Wikipedia). |
| Not flagged | Butter on a grilled steak that the menu does not write: FARE warns of it, and the owner decided to flag only written butter, because menus here usually write it (decision 19). Butter on fish, vegetables or rice: **unknown**, no source was read, so `none`. Milk in an omelette, in scrambled or in fried eggs: only when written (D89). |

The kind of dairy is its own fact (3.3).

### 4.2 `gluten`

**Definition.** Wheat in every form (durum, semolina, spelt, farro), rye,
barley and malt, and anything made from them. **Sourced**: Celiac Disease
Foundation.

| | |
|---|---|
| Counts | bread, pita, laffa, buns, bagels, pasta, couscous, ptitim, bulgur, freekeh, wheat berries, flour, breadcrumbs, batter, dough, pastry, soy sauce and teriyaki (brewed with wheat), hoisin, seitan, beer |
| Does not count | rice, rice noodles, corn, quinoa, buckwheat, millet, potato, a soy sauce bottle left on the table. **Sourced**: https://celiac.org/gluten-free-living/gluten-free-foods/ names all five grains as naturally gluten-free. |
| Hebrew | לחם, פיתה, לאפה, לחמנייה, בגט, בייגל, פסטה, קוסקוס, פתיתים, בורגול, קמח, פירורי לחם, בצק, שניצל, רוטב סויה, טריאקי, סייטן, בירה, כוסמין |
| English | bread, pita, bun, pasta, couscous, bulgur, flour, breadcrumbs, batter, dough, schnitzel, soy sauce, teriyaki, seitan, beer, spelt |
| A Hebrew trap | כוסמין (spelt) is wheat. כוסמת (buckwheat) is not. |
| Hidden, `possible` | Falafel (flour in the mix; two recipes read). Kebab, meatballs and patties (a breadcrumb binder; two recipes read). Sausages and processed meats. Fries (a flour coating). Fried food whose coating is not named. Oats and granola. A dish seasoned with soy sauce. Injera ("some restaurants may combine teff flour with a more economical flour such as barley or wheat", https://gluten.org/2021/09/29/embark-on-an-exploration-of-ethiopian-food/). A cheesecake, a soufflé, a fondant, a cake of nuts (https://en.wikipedia.org/wiki/Cheesecake). |
| Cakes | `core`, also when no flour is written: a cake, tart, pie, cookie, brownie, éclair or another sweet of batter or pastry (https://en.wikipedia.org/wiki/Cake, https://en.wikipedia.org/wiki/Tart). **Owner's decision** (2026-12-23). The exceptions are in section 5. |
| Gnocchi, tiramisu, pani puri | `core`, as a cake (**owner's decision**, 2026-12-24). |
| Sausages, calamari with no word on how, taramasalata, fattoush | `possible` (D89). |
| Soy sauce | `possible` as a seasoning. `core` when the sauce is what the dish is: teriyaki, a soy glaze. The role is an **inference**, and the owner's decision 6. |
| Oats | `possible`, not `none`. **Sourced**: sources disagree; ordinary oats are contaminated (Coeliac UK; Celiac Disease Foundation). |
| Not flagged | Omelettes, cream soups, dressings and marinades are named as hidden sources by the Celiac Disease Foundation, and are not flagged here: it would mark most of a menu "ask". The owner's decision 20. Gluten in miso: **unknown**. |
| The menu's word | A menu that says "ללא גלוטן" sets it to `none`. The app then says "no gluten ingredients listed", never "gluten-free" (section 13). |

### 4.3 `grains`

**Definition.** Cereal grains and the seeds eaten like them, and anything
made mostly from them.

| | |
|---|---|
| Counts | everything made of wheat, barley or rye flour (bread, pasta, coatings); rice, white or brown; corn, polenta, tortillas; oats, granola; quinoa, buckwheat, millet; beer |
| Does not count | potato, sweet potato, legumes, nuts, seeds (sesame, tahini), soy sauce (a seasoning: it is `gluten` and `legumes` only) |
| Hebrew | אורז, אורז מלא, תירס, פולנטה, טורטייה, שיבולת שועל, גרנולה, קינואה, כוסמת, גריסים, חיטה, ולחם ופסטה מכל סוג |
| English | rice, corn, polenta, tortilla, oats, granola, quinoa, buckwheat, barley, wheat, and every bread and pasta |
| Hard cases | Quinoa and buckwheat are grains. Corn is a grain. A potato is not. **Sourced**: all five paleo versions read refuse grains, with wheat, oats and corn named. |

### 4.4 `refined_grain`

**Definition.** A grain with its bran and germ taken off, and anything made
from it. Always inside `grains`.

| | |
|---|---|
| Counts | white flour and everything made of it: bread, pita, buns, pasta, couscous, ptitim, breadcrumbs, batter, pastry, pizza dough; white rice, sushi rice, rice noodles |
| Does not count | brown rice, whole-wheat bread or pasta, bulgur, freekeh, wheat berries, oats, quinoa, buckwheat, corn kernels |
| Hebrew | קמח לבן, לחם לבן, פיתה, לחמנייה, פסטה, אורז, אורז לבן, פירורי לחם, בצק. לא נחשב: מלא, מחיטה מלאה, אורז מלא |
| English | white flour, white bread, pasta, white rice, breadcrumbs, dough. Not counted: whole wheat, wholemeal, brown rice |
| Hard cases | **The default is refined.** Bread, pasta and rice are refined unless the menu says whole ("מלא"). So are a tortilla and an injera, unless the menu says whole, teff or corn (D89); an injera that is the plate under vegetable stews stays as row 81 has it. Polenta is not refined. |

### 4.5 `legumes`

**Definition.** Pulses and anything made from them. Soy and peanuts
included.

| | |
|---|---|
| Counts | chickpeas, hummus, falafel, lentils, beans, fava beans (ful), split peas, mung beans; soy: tofu, edamame, soy milk, soy sauce, miso, tempeh; peanuts, peanut butter, satay |
| Does not count | green beans and green peas served as a vegetable, tahini and sesame, nuts, seeds |
| Hebrew | חומוס, פלאפל, עדשים, שעועית, פול, מש, טופו, סויה, אדממה, מיסו, בוטנים, חמאת בוטנים |
| English | chickpeas, hummus, falafel, lentils, beans, fava, tofu, soy, edamame, miso, peanuts, satay |
| Hard cases | Peanuts and soy are legumes. A plant-based patty is `possible`. **Sourced**: all five paleo versions refuse beans, lentils, soy and peanuts. |
| Green beans and peas | Not `legumes`. **Sourced** split: Whole30 and Paleo Leap accept green beans, Cordain's site refuses them, Kresser limits them. |

### 4.6 `meat`

**Definition.** Red meat and poultry, and anything made from them.

| | |
|---|---|
| Counts | beef, veal, lamb, chicken, turkey, duck, goose; offal; minced meat; meat, chicken or bone stock; lard, tallow, suet, dripping and other animal fat; every processed meat |
| Does not count | fish, seafood, eggs, dairy, gelatin (its own group), plant-based "meat" |
| Hebrew | בקר, עגל, טלה, כבש, עוף, פרגית, הודו, אווז, שווארמה, קבב, המבורגר, אנטריקוט, אסאדו, כבד, ציר בקר, שומן אווז |
| English | beef, veal, lamb, chicken, turkey, duck, shawarma, kebab, burger, steak, liver, beef stock, lard |
| Hidden, `possible` | A soup that names no meat (a meat or chicken stock). Onion soup ("Beef stock is the most commonly used", https://en.wikipedia.org/wiki/French_onion_soup). Gravy. **Sourced** rule: the Vegetarian Society excludes "Meat, fish or bone stock"; VRG says of mulukhiya soup in Israel "be sure to inquire if chicken stock is in their recipe". |
| Risotto | `possible`, as in version 1. The page read says the broth "can be derived from meat, fish or vegetables" (https://en.wikipedia.org/wiki/Risotto): it varies, it is not a usual practice either way. |
| Lard and other carcass fat | `meat` when written. **Sourced**: the Vegetarian Society excludes "Animal carcass fats (including suet, lard or dripping)". Where it hides unwritten (pastry and fried food in a kitchen that is not kosher): **unknown**, and the dish text does not carry the kitchen's type, so nothing is flagged. |
| The menu's word | A menu that says "vegetarian" or "vegan" sets it to `none`. |

### 4.7 `fish_seafood`

**Definition.** Fish, shellfish and other animals of the sea, and anything
made from them.

| | |
|---|---|
| Counts | salmon, tuna, sea bream, sea bass, cod, anchovy, herring; shrimp, calamari, mussels, crab, octopus; roe and ikra; fish sauce, oyster sauce, shrimp paste, dried shrimp, dashi, bonito, Worcestershire sauce; smoked and canned fish |
| Does not count | seaweed, plant-based "fish" |
| Hebrew | דג, סלמון, טונה, דניס, לברק, מושט, בקלה, אנשובי, מטיאס, שרימפס, קלמרי, מולים, איקרה, רוטב דגים, רוטב צדפות, דאשי |
| English | fish, salmon, tuna, sea bream, cod, anchovy, herring, shrimp, calamari, mussels, roe, fish sauce, oyster sauce, dashi, bonito |
| Hidden, `possible` | Thai and Vietnamese dishes (fish sauce, shrimp paste, dried shrimp). Miso soup and other Japanese soups and sauces (dashi, bonito). An Asian stir-fry sauce (oyster sauce). Caesar dressing (anchovy, Worcestershire). Kimchi. An Asian sauce, dressing or marinade with no description (D89). |
| Sources | **Sourced**: The Takeout (fish sauce, oyster sauce, shrimp paste, dashi); VRG (fish paste in a Thai curry "will not be noted in the menu item"); https://en.wikipedia.org/wiki/Miso_soup (dashi of dried sardines, kelp, bonito or shiitake; "Kelp or shiitake dashi give a vegetarian soup stock"); https://en.wikipedia.org/wiki/Caesar_salad ("Contemporary recipes typically include anchovies"). |
| Pescatarian | Needs none of these flags: fish and shellfish are fine. |
| Not flagged | Anchovy in puttanesca and tapenade, fish broth in ramen: **unknown**. |

### 4.8 `shellfish`

**Definition.** Seafood that is not fish: crustaceans and molluscs, and
anything made from them. Always inside `fish_seafood`, with a role that is
never stronger.

| | |
|---|---|
| Counts | shrimp, prawns, crab, lobster, calamari, octopus, mussels, clams, oysters, scallops; shrimp paste, dried shrimp, oyster sauce |
| Does not count | fish of any kind, roe, fish sauce, anchovy, dashi |
| Hebrew | פירות ים, שרימפס, חסילונים, סרטן, לובסטר, קלמרי, תמנון, מולים, צדפות, סקאלופ, רוטב צדפות |
| English | shellfish, shrimp, prawn, crab, lobster, calamari, octopus, mussels, clams, oysters, scallops, oyster sauce |
| Hidden, `possible` | Thai and Vietnamese dishes (dried shrimp, shrimp paste). An Asian stir-fry sauce (oyster sauce). **Sourced**, the same pages as 4.7. Crab sticks ("קאני", "סורימי"): made of white fish, and some brands add crab extract. **Inference.** |
| Who avoids it | Only `no_shellfish`. Vegetarian and vegan already avoid `fish_seafood`. |

### 4.9 `egg`

**Definition.** Birds' eggs, and anything made mainly with them.

| | |
|---|---|
| Counts | fried, boiled, poached and scrambled eggs, omelette, shakshuka; mayonnaise, aioli, hollandaise; meringue; egg noodles; an egg coating; an egg wash |
| Does not count | dairy (a common mix-up), fish roe (`fish_seafood`), a mayonnaise the menu calls vegan |
| Hebrew | ביצה, ביצת עין, ביצה קשה, חביתה, שקשוקה, מיונז, איולי, מרנג |
| English | egg, fried egg, omelette, shakshuka, mayonnaise, aioli, hollandaise, meringue |
| `core` by recipe | A schnitzel: "coated with beaten egg and breadcrumbs" (**sourced**, Wikipedia: Israeli schnitzel). Challah: eggs in the dough and an egg wash; a "water challah" has none (**sourced**, Wikipedia: Challah). |
| Hidden, `possible` | Fresh pasta ("usually made with a mixture of eggs and ... flour", https://en.wikipedia.org/wiki/Pasta; dry pasta needs none). Caesar dressing ("eggs or egg yolks", https://en.wikipedia.org/wiki/Caesar_salad). Fried rice and noodle dishes that name no egg (**sourced**, VRG). Tempura batter ("a low-gluten flour, egg, and water", https://sudachirecipes.com/authentic-tempura-batter/; some kitchens leave the egg out). Brioche, challah and cakes. The egg of a panko coating. |

### 4.10 `honey`

**Definition.** Bees' honey.

| | |
|---|---|
| Counts | honey, honey mustard, a honey glaze, honey in a dressing or a dessert |
| Does not count | date syrup, which Hebrew also calls "date honey" (`added_sugar`); maple and agave (`added_sugar`); honeydew melon |
| Hebrew | דבש, חרדל ודבש, זיגוג דבש. לא נחשב: סילאן, דבש תמרים, מלון דבש |
| English | honey, honey mustard, honey glaze. Not counted: date syrup, maple, agave |
| Hard cases | **Honey is recorded here and nowhere else.** It is never repeated as `added_sugar`. Baklava ("sweetened with either syrup or honey", https://en.wikipedia.org/wiki/Baklava) and challah are `possible`. Granola that names no honey is `possible` too ("honey (or other sweeteners such as brown sugar)", https://en.wikipedia.org/wiki/Granola). |
| Who avoids it | No added sugar, vegan (**owner's ruling** R4; **sourced**: FDA counts honey as added sugar, and The Vegan Society excludes it). Low carb refuses it cooked in. Paleo and whole food accept it; paleo adds a note. |

### 4.11 `added_sugar`

**Definition.** Sugar and sweet syrups put into a dish or a drink, other
than honey.

| | |
|---|---|
| Counts | sugar, brown sugar, syrup, date syrup (silan), date paste used to sweeten, maple, agave, molasses, caramel, jam, fruit juice concentrate used to sweeten; sweet sauces: teriyaki, sweet chili, barbecue, ketchup, sweet-and-sour, hoisin; sweetened drinks; cakes, desserts, ice cream; chocolate |
| Does not count | honey (its own group); the sugar that is in fruit, vegetables and milk; fresh juice with nothing added; whole dates and whole dried fruit; sweeteners with no calories (not tracked) |
| Hebrew | סוכר, סירופ, סילאן, מייפל, קרמל, ריבה, טריאקי, צ'ילי מתוק, ברביקיו, חמוץ מתוק, לימונדה, עוגה, קינוח, מתוק |
| English | sugar, syrup, date syrup, maple, caramel, jam, teriyaki, sweet chili, barbecue, sweet-and-sour, lemonade, cake, dessert |
| The definition | **Sourced**: the FDA counts as added sugars the sugars added in processing, and also honey, syrups and concentrated fruit or vegetable juices; the sugars of milk, fruit and vegetables do not count (https://www.fda.gov/food/nutrition-facts-label/added-sugars-nutrition-facts-label). The EU allows "with no added sugars" only where no mono- or disaccharides were added "or any other food used for its sweetening properties" (https://www.legislation.gov.uk/eur/2006/1924/annex). So date syrup and date paste used to sweeten count. |
| `core` by recipe | Teriyaki: soy sauce, mirin or sake, and sugar, brushed on while the food cooks (https://en.wikipedia.org/wiki/Teriyaki). Challah: sugar is a main ingredient (Wikipedia). |
| Hidden, `possible`: the short list | A sauce, dressing or glaze that is usually sweet. A house dressing or a house sauce the menu does not describe (the owner's answer of 2026-12-23): raise `check_sugar_or_starch` with it, so keto asks too. An Asian stir-fry ("soy sauce, sugar, and starch", Virta). Coleslaw. Sushi rice ("rice vinegar, sugar, and salt", Ruled.me). Iced coffee and shakes. A sausage, an Asian sauce with no description and a sauce to choose with no name (D89). |
| Which sauces: the rule (D98) | **A sauce that is sour or salty needs something sweet for balance: ask. A sauce of fat, milk, egg, herbs or ground seeds does not: do not ask. A sauce that is sweet by nature counts as written.** |
| `possible` by that rule | A vinaigrette, or another dressing of vinegar, lemon, citrus or mustard, on a **leaf** salad (31% of 201 recipes; 12 of 14 read). A mixed Asian sauce: soy with ginger or sesame, peanut, oyster, Korean, Japanese (68% of 256; 6 of 6 stir-fry sauces). Coleslaw (45% of 93; 3 of 4). A red wine sauce, and beef in red wine (23% of 22; 4 of 8, up to a teaspoon). Beef cooked slowly: an asado, a brisket, short ribs, a pot roast (43% of 83; 4 of 4). Not an asado from the grill, a smoked brisket or a patty. |
| Never `possible` by that rule | Cream, mushroom, pepper, butter, cheese, béchamel, hollandaise, mayonnaise, aioli, Caesar, pesto, yogurt, guacamole (9% of 398 recipes together). Tahini (0 of 4), a pepper sauce (0 of 4), caramelised onion (1 of 5), a chopped salad with lemon and oil (0 of 2). A white wine sauce (1 of 4, a pinch), plain soy sauce (0 of 2), chimichurri, a shakshuka, a matbucha, a chraime. A guess of the model that rests on one of these alone is taken back. |
| Where the counts come from | The percentages: a collection of 13,501 recipes in English, counted by the name of the recipe, so at times the sugar was in another part of the dish. "x of y": recipes that were opened, most of them Israeli. Small numbers. |
| Who is asked | No added sugar, whole food and paleo. It is a spoon in a pan, so the sauces that D98 adds raise no carb flag, and keto and low carb answer as before. A sauce that raised `check_sugar_or_starch` before still does (coleslaw, a house sauce, an Asian sauce with no description). |
| On top or cooked in | A balsamic reduction, an onion jam, a chutney or a date syrup dressing: `removable` on top, `core` when it is cooked in (D89). |
| Cocktails | A liqueur or a sweet vermouth is `core` (**owner's decision**, 2026-12-24), also in a cocktail known by its name, such as a negroni. |
| Never `possible` | Bread, pickles, a marinade, a plain tomato sauce. They may hold sugar, and asking about them marks most of a menu "ask". The owner's decision 10. She was asked again about the tomato sauce (14% of 73 recipes; 4 of 5 Israeli ones, but they were searched for with the word sugar) and the marinade (38%; 4 of 7). Open; until she answers, decision 10 stands and a marinade counts only with a written sweet word. |
| Granola | Sweetened by its recipe (https://en.wikipedia.org/wiki/Granola): its sugar takes the granola's own role. |
| Kebab and meatballs | `none`. Two kebab recipes were read (Makor Rishon; https://www.bhol.co.il/news/1673768). One adds a spoon of date syrup, the other no sweetener. One recipe of two is not a usual practice. |
| Dried fruit used to sweeten | **Unknown** as a menu rule. The EU wording would count it; whole dried fruit in a dish is not counted here (the owner's decision 11). |

### 4.12 `deep_fried`

**Definition.** Cooked under oil.

| | |
|---|---|
| Counts | fries, falafel, tempura, onion rings, doughnuts, spring rolls, fried kubbeh, and anything the menu calls deep-fried |
| Counts as `possible`: ask | a coated or fried food whose text does not say how it was fried: schnitzel, fried chicken, fried calamari, fried cauliflower or aubergine (the owner's answer of 2026-12-23); fried potatoes that are not called chips or fries (D89) |
| Does not count | stir-fried, seared, grilled, a fried egg or an omelette, sautéed vegetables, anything the menu calls baked |
| Hebrew | מטוגן, מטוגנת, צ'יפס, פלאפל, שניצל, טמפורה, קריספי, בציפוי פריך, טבעות בצל, סופגנייה. לא נחשב: מוקפץ, צרוב, על הגריל, אפוי, חביתה |
| English | fried, deep-fried, fries, chips, falafel, schnitzel, tempura, crispy, battered, onion rings. Not counted: stir-fried, seared, grilled, baked |
| Hard cases | A schnitzel is `possible`: some kitchens use a pan. With breadcrumbs or white flour whole food refuses it anyway, for `refined_grain`. A baked schnitzel is `none`. Hot wings are `possible`. |

### 4.13 `processed_meat`

**Definition.** Red meat or poultry that was cured, smoked, salted, or made
into a sausage. Always inside `meat`.

| | |
|---|---|
| Counts | every sausage (hot dog, merguez, chorizo, kabanos), salami, pastrami, bacon, ham, prosciutto, smoked goose breast, corned beef |
| Does not count | fresh minced meat (burger, kebab, meatballs), shawarma, schnitzel; smoked or canned fish (`fish_seafood` only); plant-based sausages |
| Hebrew | נקניק, נקניקייה, נקניקיות, מרגז, צ'וריסו, סלמי, פסטרמה, בייקון, קבנוס, חזה אווז מעושן, בשר מעושן |
| English | sausage, hot dog, salami, pastrami, bacon, ham, prosciutto, smoked meat, corned beef |
| Hard cases | Every sausage counts, fresh ones too. Smoked salmon does not. A cholent is `possible` (a sausage in the pot: **unknown**, background knowledge only). |
| Who avoids it | Whole food. Paleo no longer does: it adds a note (9.12). |

### 4.14 `gelatin`

**Definition.** Gelatin: a setting agent made from animal bone and skin.
**Sourced**: https://en.wikipedia.org/wiki/Gelatin_dessert.

| | |
|---|---|
| Counts | gelatin, aspic, jelly, marshmallow, gummy sweets, a dessert set with gelatin |
| Does not count | agar, carrageenan, pectin, starch (malabi is set with starch); a dessert the menu calls vegan |
| Hebrew | ג'לטין, ג'לי, מרשמלו, סוכריות גומי, אספיק |
| English | gelatin, gelatine, jelly, jello, marshmallow, gummies, aspic |
| `core` | Jelly, marshmallow, gummy sweets. **Sourced**. |
| `possible` | Panna cotta (main ingredients "cream, sugar, gelatin", https://en.wikipedia.org/wiki/Panna_cotta). Mousse ("sometimes stabilized with gelatin", https://en.wikipedia.org/wiki/Mousse). Bavarois (custard "and gelatin or isinglass", https://en.wikipedia.org/wiki/Bavarian_cream). A cold or glazed cheesecake. |
| Cold cheesecake | **Unknown** as a rule. The page read names gelatin for one unbaked variety only (https://en.wikipedia.org/wiki/Cheesecake). It stays `possible`, on the report's list. |
| `none` | A baked cheesecake: it is set by its eggs (the same page). |
| Who avoids it | Vegetarian and vegan. **Sourced**: the Vegetarian Society excludes "Gelatine, aspic, gelatine-based block or jelly crystals, or isinglass"; V-Label and the American Vegan Society say the same. |
| Kosher does not answer it | **Sourced**: kosher products use gelatin from animal bones and treat it as parve; stricter ones use fish gelatin (Yeshiva.org.il). "Parve" on a dessert says nothing about gelatin. |
| Beef or pork gelatin, written | When the menu names the animal ("ג'לטין בקר"), `meat` takes the same role as `gelatin`. That is how a pescatarian avoids it (**owner's decision** 8). |
| A source the menu does not name | Not a question for a pescatarian (**owner's decision** 8). A vegetarian still asks. |

---

## 5. Boundary cases, each decided one way

| Case | Decision | Reason |
|---|---|---|
| Butter | `dairy`, kind `butter` | It is made of milk. A dairy-free or vegan diner expects to be told. Paleo reads the kind. |
| Ghee | `dairy`, kind `clarified` | It is made from butter. Dairy-free and vegan count it. Paleo accepts it (**owner's ruling** R2). |
| Butter melted on a steak, not written | not a fact | **Owner's decision** 19: only written butter counts. |
| Garlic butter written on a steak | `dairy` is `removable` | A separate part added at the end. Question 4. |
| Soy sauce, teriyaki | `gluten` and `legumes`. Not `grains`. | It is brewed from wheat and soy. It is a seasoning, not a grain food. |
| Soy sauce as a seasoning, a dip or a plain sauce beside the dish | `gluten` is `possible` | A preference eater reduces gluten and does not eliminate it (**sourced** surveys). The role is an **inference**, accepted by the owner (decision 6). |
| Soy sauce as the dish's identity (teriyaki) | `gluten` is `core` | The sauce is what the dish is. |
| Soy sauce bottle on the table | not a fact | Only what is in the dish is a fact. The same for the pita that comes with hummus when the menu does not write it. |
| Quinoa, buckwheat | `grains`. Not `gluten`. Not `refined_grain`. | Paleo treats these seeds as grains. They have no gluten (**sourced**). |
| Corn | `grains`. Kernels are not refined. | Corn is a cereal. |
| Potato, sweet potato | no group | A tuber, not a grain. As the body of the dish, or cooked in a sauce as the dish, its load is `high`; a few pieces beside meat are `moderate`. Fries are `deep_fried`, and `gluten` `possible`. Keto and low carb see a potato through the carb facts and the carb load. The key `potato` (3.5) says that one is named, for paleo's note. |
| Plain "rice", "bread", "pasta" | `refined_grain` | White is the default in restaurants. Only the word whole ("מלא") changes it. |
| Bulgur, freekeh, wheat berries | `gluten` and `grains`. Not refined. | Whole wheat kernels. |
| Oats, granola | `grains`. `gluten` is `possible`. | Oats have no gluten of their own, and ordinary oats are contaminated (**sourced**). |
| Beer | `gluten` and `grains` | It is made from barley. |
| Peanuts, soy, tofu, edamame, miso | `legumes` | They are legumes, and every paleo version refuses them. |
| Green beans, green peas | not `legumes` | They are eaten as vegetables. Paleo versions differ. |
| Tahini, sesame | no group | A seed. No paleo version read bans seeds. |
| Honey | `honey` only. Never also `added_sugar`. | The groups do not overlap, so each profile decides. |
| Date syrup ("date honey"), maple, agave | `added_sugar` | Syrups. The FDA and EU wordings count them. Date syrup and maple are of kind `syrup`, which paleo accepts with a note (**owner's decision** 21). Agave is of kind `other`. |
| Fresh juice, whole fruit, dates | no `added_sugar` | Nothing was added. Juice is still a `high` carb load. |
| "Zero" and diet drinks | no group | Sweeteners are not tracked (section 15). |
| A schnitzel, or other fried food with no word on how | `deep_fried` is `possible` | A menu seldom says pan or fryer, so ask (the owner's answer of 2026-12-23). |
| Baked schnitzel | not `deep_fried` | The menu says so. |
| Stir-fry, omelette, seared fish | not `deep_fried` | Little oil, no coating. |
| Egg in a schnitzel | `core` | The coating is made with beaten egg (**sourced**). |
| Egg in challah | `core` | Eggs are in the dough (**sourced**). |
| Egg in fresh pasta | `possible` | Usually an egg dough. A dry shape (penne, spaghetti) is `none`. |
| Mayonnaise | `egg`. Not `dairy`. | It is egg and oil. `core` when mixed in (tuna salad, coleslaw). `removable` when spread or served beside. |
| Caesar dressing | `egg` and `fish_seafood` are `possible` | It usually holds egg and anchovy. Kitchens differ. |
| Parmesan on a Caesar salad | `dairy` is `removable`, kind `low_lactose` | A topping, and a hard cheese: lactose-free accepts it. Rennet is not mentioned (**owner's decision** 7). |
| Shrimp, calamari, mussels | `fish_seafood` and `shellfish` | Pescatarian eats them. "No shellfish" does not. |
| Crab sticks | `fish_seafood`; `shellfish` is `possible` | Made of fish; some hold crab extract (**inference**). |
| Fish sauce, oyster sauce, dashi | `fish_seafood` | It is fish. `possible` where the dish type usually has it (4.7). |
| A dressing with fish sauce, poured on | `removable`. `core` in a salad pounded or mixed with it by kind (papaya salad). | Question 3's exception: a whole dressing can be left off. |
| The flour of a cake, tart, pie, cookie, brownie, éclair or another sweet of batter or pastry, not written | `gluten`, `grains` and `refined_grain` are `core` | **Owner's decision** (2026-12-23): it is made of wheat flour (https://en.wikipedia.org/wiki/Cake, https://en.wikipedia.org/wiki/Tart). A pecan pie has a crust of flour too. With whole wheat or spelt flour, `refined_grain` is `possible`. |
| The flour of a cheesecake, soufflé, fondant, fudge, mousse cake, ice cream or cold cake; of a cake of nuts or coconut, or a tart with such a base; of a cake sold as keto | `possible`. `core` when the menu's words show it: dough, a biscuit base, a sponge. | **Owner's decision** (2026-12-23). Some have no base, and some are made of ground nuts (https://en.wikipedia.org/wiki/Cheesecake). A flour that is named and is not of wheat, such as rice flour, is asked about too (**inference**). |
| A cake that the menu calls flourless or gluten-free; shepherd's pie, cottage pie, rice cakes, a potato cake | no flour is added | The menu's word, or no batter at all. "Can be made gluten-free" is an offer: ask. Fish, crab and meat cakes are read as patties: ask about the binder. |
| A cake beside another dish, or named in the description | `possible` | "Coffee and cake", "ice cream with a brownie": it comes with the order, so ask (2026-12-24, **inference**). A cake that only the heading names adds nothing. |
| A usual food nobody wrote: the cheese of a lasagne, the cream of a lemon filling | `possible`, never `core` | `core` is for a food the text names, or that a list of section 4 calls `core`. |
| Gelatin | its own group | Section 4.14. |
| Fining in wine, bone-char sugar | not tracked | Invisible in menu text. PETA: "We discourage vegans from grilling waiters at restaurants about micro-ingredients". |
| Smoked salmon, canned tuna | `fish_seafood` only | "Processed meat" means meat. Pescatarian must not be touched. |
| Fresh sausage (merguez) | `processed_meat` | One rule for every sausage. A menu does not say how it was cured. |
| Burger, kebab, meatballs, shawarma | not `processed_meat` | Fresh meat, minced or sliced. |
| Meat stock | `meat`. `possible` for a soup that names no meat. | Not written, but usual. |
| **Cheese on a pizza** | **`dairy` is `core`** | **Owner's ruling** R1: a pizza is built around its cheese. The app suggests another dish. |
| Cheese on a pizza the menu offers without cheese, or with a vegan cheese | `removable`, and in `option_exists` | The menu itself shows the way. Question 1. |
| One topping on a pizza (olives, onion, sausage) | `removable` | **Sourced** (AOL). |
| The meat or the fish that a pizza is named for ("Pepperoni pizza") | `core`. `removable` when only the description names it, or when the menu offers the pizza without it. | **Owner's decision** (D96): without it, it is another pizza. A pizza marked vegan or vegetarian has none. |
| Cheese slice or bacon on a burger | `removable` | Laid on at the end (**sourced**, AOL). |
| Cheese on a salad | `removable` | **Sourced** (PETA). |
| A caprese | `dairy` is `core`, kind `low_lactose` | D89: the mozzarella is the dish. A "tomato and mozzarella salad" stays `removable` (row 91), and lactose-free accepts both (D78). |
| Stuffed vine leaves | `grains` and `refined_grain` are `core` | There is rice in them. A stuffed cabbage, chard or vegetable with no filling written: `possible` (D89). |
| The milk and egg of a bun | no question | D89. A challah asks a vegan about egg. A brioche asks about both, as row 95 does. |
| The egg of noodles or fried rice | `removable` | D89: cooked to order. Egg noodles are not, and the meat or tofu that the dish is named for is `core`. |
| The flour of a plain ice cream | not asked about | D89. With a cookie, a cone or a cake: `possible`. |
| Cream sauce, cheese sauce | `core` | Made ahead, and the dish is cooked in it (**owner's ruling** R1; **sourced**, AOL). |
| Pita or laffa around shawarma, falafel, sabich, schnitzel, kebab or skewers | `removable`, and the waiter is asked for a plate. In `option_exists` when the menu offers one. | **Owner's decision** (D80). The plate may be a separate, dearer item (**sourced**, one Wolt menu). |
| Pita of arayes | `core` | The meat is grilled inside it (**sourced**). No plate version exists. |
| A burger that names no bun | as a burger in a bun | D89. It replaces "its flour is asked about". A burger on a plate, or without a bun, has none. |
| A sandwich whose name says no food | its main filling is `core` | **Owner's decision** (2026-12-24): meat or fish first, else the egg or the cheese that the description opens with. |
| A burger's bun | `removable` | **Sourced** (Diet Doctor; a "בצלחת" category on one Wolt menu). |
| A sandwich, a baguette, a filled bagel, a hot dog in a bun, a wrap, a burrito, a taco, a filled laffa roll or injera roll | the bread is `core` | **Owner's decision** (D80): the bread is the dish. It replaces "its filling on a plate". |
| The gluten of an injera roll | `possible`. `core` when the text names wheat, barley, rye or spelt, or a food made of them that fills it: bulgur, couscous, seitan, pasta, a schnitzel. | **Owner's decision** (2026-12-23). `grains` and `refined_grain` stay `core`. |
| A dish laid on bread | `removable`. `core` when the name is bruschetta, toast, crostini or an open sandwich. | **Owner's decision** (D80). |
| A toastie, a panini, a melt, a quesadilla, burekas, a ready or packed sandwich | the bread is `core` | Cooked together, or made ahead (**sourced** for ready items, Mashed). |
| Sushi rice | `core` | The roll is built on it. Removable only if the menu offers a roll without rice. |
| The menu's own label ("vegan", "gluten-free") | it wins | The menu knows its kitchen better than a guess. Still a preference, never a medical promise. One exception (2026-12-23): a dish marked vegan that itself names honey, fish sauce, oyster sauce or shrimp paste is asked about it. "Without honey" is not that. "Vegan" also wins over a cheese that is named beside it: the owner kept this on 2026-12-23. A restaurant's "vegan" mark is a self-declaration with no rule found behind it. |
| Milk chocolate, plain "chocolate" | `added_sugar` core. `dairy`: core for milk chocolate, `possible` for plain "chocolate". | Dark chocolate may have no milk. |
| The milk of a coffee, with no choice written | `removable`, not in `option_exists` | Question 5: another milk is a standard swap. `core` when the milk is mixed in before the order: a coffee slush, a frappé, condensed milk. |
| A choice of milk in a coffee | every milk's group is `removable` with an option | Each is one option of a mandatory choice. Oat milk brings `gluten` and `grains`. |

---

## 6. How a role is chosen

For one dish and one group, ask the six questions in order. **Stop at the
first that answers.** The procedure is an **inference**: the researchers'
synthesis of what chefs and diner guides say (sources below the table).

| # | Question | Role | Examples |
|---|---|---|---|
| 1 | Does the menu itself offer the dish without it, or with something else? An option value, a sibling item such as "בצלחת", a phrase of offer ("ניתן ללא גבינה"). | `removable`, and the group goes in `option_exists` | "pita / laffa / plate"; a vegan cheese on a pizza; another milk |
| 2 | Is it the dish's base, or what its name or category says the dish is? | `core`: suggest another dish | the dough and the cheese of a pizza; the pasta; the rice of a risotto; the coating of a schnitzel; the cream of a cream soup; the hummus of a hummus plate |
| 3 | Was it combined before the order: mixed, marinated, battered, breaded, stuffed, baked, simmered, blended, cured, or inside a sauce made ahead? | `core` | flour in a coating; mayonnaise in a tuna salad; sugar in a teriyaki glaze; tofu cooked into a pad thai |
| 4 | Is it a separate part added when the plate is put together: a slice, a topping, a drizzle, a garnish, a side, bread beside or around, an egg on top? | go to 5 | feta on a salad; croutons; fries; the bun; butter on a steak |
| 5 | Is there a standard alternative the kitchen already has: another side, a plate or lettuce, another milk, oil and lemon? | `removable` either way: swapped if yes, left off if no. If what is left is not a meal: `core`. | fries for a salad; a pita for a plate |
| 6 | Is it not written, but usual for this kind of dish? | `possible`: ask | sugar in a stir-fry sauce; breadcrumbs in a kebab; fish sauce in a Thai dish |

If no question answers, the role is `none`.

**Rules that go with the questions.**

| Rule | Detail |
|---|---|
| Question 1 is the only way out of "built in". | The cheese of a pizza and the rice of a sushi roll leave `core` only when the menu offers it. |
| One exception to question 3. | A whole sauce or dressing added at the end is `removable`. An ingredient inside a sauce never is: "without the sugar in the sauce" is not a request. |
| A name's "with". | Something the name adds after "with" or "עם" and that lies on top (bacon on a burger, chicken on a salad) is not the base: question 4, not question 2. Cheese too ("polenta with cheese"), unless it is baked or melted in: a pizza, a pastry, a pasta. |
| Bread. | The bread rule decides (D80): the bread is the dish, it comes off, or a plate is asked for. |
| Meat, fish, egg and cheese are read together. | If leaving off all of them leaves only bread, leaves and sauce, the food the dish is named for is `core`. |
| A starch in the name is the body. | Rice with a stew: `core`, with `carb_body`. |
| What "can be added" is not in the dish. | "אפשר להוסיף", or an optional list of extras. |
| `possible` is for a named practice only. | The lists of section 4. A dish type that is not on a list is not flagged. Version 1 said "when unsure, choose `possible`"; version 2 does not, because a `possible` with no source behind it sends the diner to ask for nothing. |

**Sources of the gradient.** "Omissions are easier to accommodate than
substitutions" (Chowhound). Sauces, soups and starchy sides are prepared
ahead (AOL). A casual place "will likely have no issue swapping ... fries
for a side salad" (Tasting Table). Chefs hold firm when "a dish is built
around a particular ingredient" (Irish Times). Diner guides list the
ordinary requests: no bun, a salad for the starch, sauce on the side, the
grilled version, a topping left off (Diet Doctor; PETA). They never
recommend asking a kitchen to change a recipe. All addresses are in
`docs/DIET_RESEARCH.md`.

**How far it is sourced.** The research applied the procedure to 98 pairs
of dish and ingredient. 52 carry a source for at least part of the row, and
46 are reasoning alone. Reasoning alone, with no source: the egg of a
sabich, the pita beside a hummus plate, the bread beside a shakshuka, the
cheese filling of an omelette. No Israeli source on special requests was
found, and nothing here says how often a request is honoured.

### 6.1 Option groups

Keton reads each option group with a mark (`ml/README.md`). The fact rules
follow the same cases.

| Option group | Mark in the dish text | Rule for a group of ingredients |
|---|---|---|
| A mandatory choice, and **every** option has the group | `[בחירת חובה]` | As if it were written in the dish. `core` when the choice is the dish's body (the pasta shape). `removable` when it is a side, a bread or a sauce. Not in `option_exists`. |
| A mandatory choice, and **at least one** option does not have the group | `[בחירת חובה]` | `removable`, and the group goes in `option_exists`. Question 1. |
| An optional extra where every option costs money | `[תוספת אופציונלית בתשלום]` | **Ignored.** The diner did not ask for it. Unless it is ticked by default: then `removable`, and in `option_exists`. |
| An optional group with free options | no mark | The same: ignored unless ticked by default. |
| A "without X" option, or a phrase of offer | any | X is `removable` and goes in `option_exists`, whatever questions 2 and 3 would say. The option is never read as an ingredient (Keton's rule, issues #191 and #192). |
| A sibling item: the same dish listed again "בצלחת" | another menu line | The bread groups are `removable` and in `option_exists`, when the dish's own text says so (row 66). A sibling the dish's text does not mention is not visible to a record of one dish: section 15. |

Examples: rows 6 (shawarma), 14 (burger with a side choice and a paid
cheese), 42 (cappuccino), 60 (açaí bowl with ticked toppings), 61 (pizza
with a vegan cheese) and 66 (shawarma with a plate version).

### 6.2 When a group appears twice in one dish

Record the strongest: `core` beats `removable`, and `removable` beats
`possible`. A written ingredient outranks a guess.

The role alone would hide a guess behind a written part: the pita of row 5
hides the flour in the falafel, and both falafel recipes read add wheat flour.
So the server also names the group in `also_possible` (3.5), and the diner
hears both: "without the pita", and then the question about flour. The verdict
stays "with a change". The same holds for a mozzarella over a white sauce (row
90): lactose-free accepts the first and asks about the second.

Only a hiding place that the table of 3.6 knows is asked about. When the part
that is written is the one the table means, such as the croutons of a Caesar
salad, nothing is asked twice.

### 6.3 What is not a fact

- Anything on the table that the dish's text does not name: bread, soy
  sauce, ketchup, sugar for the coffee.
- Anything the diner could add: a paid extra that is not ticked.
- How the kitchen works: a shared fryer, the oil, the pan.
- A printed "no changes" line on the menu. It is a fact about the menu, not
  about a dish, and the app reads it in code. Section 11.

---

## 7. The protein level

A level, never a number. The app shows no grams. The levels are defined by
what the dish is built from, so a labeller needs no nutrition table.

| Level | Definition | Examples |
|---|---|---|
| `high` | A full portion of a protein food is the dish's body: meat, poultry, fish, seafood, or firm tofu or seitan. | steak, schnitzel, salmon fillet, shawarma plate, burger, a tuna or chicken salad, a tofu bowl |
| `medium` | The body, or a main part, is eggs, legumes, cheese or yogurt. Or meat, fish or tofu is in the dish and is not its body: pieces in rice, noodles, a soup or a leaf salad. | Greek salad, egg salad, shakshuka, omelette, hummus, pizza, sushi roll, sabich, yogurt |
| `low` | No protein food to speak of. | plain pasta, rice bowl, fries, vegetable dishes, desserts (a cheesecake too), most dips and drinks |
| `unknown` | The text does not say enough. | soup of the day; anything that is not a dish |

**The name decides** (D89). A meat, a poultry or a fish in the dish's name is
`high`, also in a sandwich or on a salad ("Caesar with chicken"). Named only in
the description, as pieces in noodles, rice, a soup or a salad, it is `medium`.
Smoked salmon in bread stays `medium` (row 59). Olives, nuts, a dip or a spread
before the meal is a `dip`, and is not judged.

**Cheese and egg count as a main part** (**owner's decision**, D96): a cheese toast,
a pizza, a cheese pastry or quiche, a salad named for its cheese, an egg salad, a
shakshuka, an omelette. They are `medium`. A cheese that is grated or crumbled over
a dish, and a cheese sauce, do not lift `low`. A Greek salad is its cheese. A
dessert stays `low`.

**Starters** (**owner's decision**, D96). Under a heading of starters a dip, olives,
nuts, cooked vegetables and a plain hummus are of type `dip`: not judged. Hummus
under another heading, or with a topping such as meat, egg or mushrooms, is a dish
and `medium`. A starter of meat, fish, egg or cheese is judged, and so are a leaf
salad, bread and fries.

**What "high" means.** A dish that plausibly gives 20 g of protein or more.
**Sourced**: the International Society of Sports Nutrition recommends "an
absolute dose of 20–40 g" per eating occasion. **Inference**: `medium` is
roughly 10 to 20 g and `low` under about 10 g.

**The figures behind the levels.** **Sourced**: the USDA protein list
(https://www.nal.usda.gov/sites/default/files/page-files/Protein.pdf).

| Food, per stated measure | Protein | Level as a dish's body |
|---|---|---|
| 3 oz sirloin steak | 25.75 g | `high` |
| 3 oz turkey breast | 25.61 g | `high` |
| 3 oz salmon | 23.26 g | `high` |
| 3 oz ground-beef patty | 22.19 g | `high` |
| half a cup of firm tofu | 21.76 g | `high` |
| one large egg | 6.28 g | two or three eggs: `medium` |
| 6 oz plain low-fat yogurt | 8.93 g | `medium`, at its lower edge |

So firm tofu as the body of a dish is `high`. The research report had
placed it in `medium` before the table was read. Eggs as the body are
`medium`, because a menu rarely says how many; they are `high` when the
menu says three eggs or more.

**A different measure with the same name.** The EU lets a food be labelled
"high protein" when at least 20% of its energy comes from protein, and
"source of protein" at 12%
(https://www.legislation.gov.uk/eur/2006/1924/annex). That is a share of
energy, not grams in a portion. A dish can pass one and fail the other.
The app's `high_protein` is the grams reading, and its text must not cite
the EU claim. The owner chose grams (decision 12).

**Unknown**: portion weight, the number of eggs, how much of a "chicken
salad" is chicken.

---

## 8. Verdicts, rule codes and notes

Every answer is a verdict, a rule code, the groups responsible, and the
notes.

| Code | Verdict | Used by | Meaning |
|---|---|---|---|
| `N1` | `notADish` | every profile | Not food or drink. |
| `G1` `G2` `G3` | `suitable` | keto | Keton's codes, unchanged. |
| `Y1` to `Y6` | `modifiable` | keto | Keton's codes, unchanged. |
| `R1` to `R7` | `notSuitable` | keto | Keton's codes, unchanged. `R7` is delivery mode only. |
| `LS0` | `suitable` | low carb | What stays is a trace or one moderate component, and no sugar is cooked in. |
| `LM1` | `modifiable` | low carb | A sweet sauce can be left off. |
| `LM2` | `modifiable` | low carb | A starch can be dropped, swapped or halved. |
| `LM3` | `modifiable` | low carb | Nothing is known: `missing_info`, or an `unknown` carb load. Ask. |
| `LX1` | `notSuitable` | low carb | The carb load is `high`. |
| `LX2` | `notSuitable` | low carb | Sugar or honey is cooked in. |
| `LX3` | `notSuitable` | low carb, delivery mode only | A change is needed and the menu offers none. |
| `S0` | `suitable` | avoidance profiles | No avoided group is in the dish. |
| `M1` | `modifiable` | avoidance profiles | An avoided group is `removable`. Leave it out, or choose the option without it. |
| `M2` | `modifiable` | avoidance profiles | An avoided group is `possible`. Ask. |
| `M3` | `modifiable` | avoidance profiles | Keton's `missing_info`: nothing is known. Ask what the dish contains. |
| `X1` | `notSuitable` | avoidance profiles | An avoided group is `core`. |
| `X2` | `notSuitable` | avoidance profiles, delivery mode only | An avoided group is `removable` and the menu offers no way round. |
| `P0` | `suitable` | high protein | A drink or a dip: not judged. |
| `P1` | `suitable` | high protein | Protein level `high`. |
| `P2` | `modifiable` | high protein | `medium`. |
| `P3` | `notSuitable` | high protein | `low`. |
| `P4` | `modifiable` | high protein | `unknown`. |

Version 1's low-carb codes (`LG1` to `LR7`) are gone with its rule.

### 8.1 Notes

A note **never changes a verdict**. It says that the published versions of
a diet disagree about something in the dish, or adds a soft caution. A dish
the profile refuses has no notes: the refusal is the message.

The owner approved the English and Hebrew lines on 2026-12-23 (section
16.1; the last two under issue #843).

| Note | Profile | When | English | Hebrew |
|---|---|---|---|---|
| `low_carb_legumes` | low carb | `legumes` is `core` and the carb load is `moderate` | Legumes: on low carb, some people eat them and some avoid them. | קטניות: בתזונה דלת פחמימות יש מי שאוכלים אותן ויש מי שנמנעים. |
| `dairy_cooking_fat` | dairy-free | `dairy` is `possible` or `removable`, of kind `butter` or `clarified` | A little butter or ghee, which is dairy. Worth asking if it can be made with oil. | מעט חמאה או גהי, שהם מוצרי חלב. כדאי לשאול אם אפשר להכין בשמן. |
| `paleo_butter` | paleo | the dish has dairy of kind `butter` | Butter: it depends on your version of paleo. | חמאה: תלוי בגרסת הפליאו שלך. |
| `paleo_honey` | paleo | `honey` is not `none` | Honey: it depends on your version of paleo. | דבש: תלוי בגרסת הפליאו שלך. |
| `paleo_syrup` | paleo | the added sugar is of kind `syrup` | Date syrup or maple: it depends on your version of paleo. | סילאן או מייפל: תלוי בגרסת הפליאו שלך. |
| `paleo_processed_meat` | paleo | `processed_meat` is not `none` | Sausage or cured meat: it depends on your version of paleo. | נקניק או בשר מעובד: תלוי בגרסת הפליאו שלך. |
| `paleo_potato` | paleo | `potato` is true (3.5) | Potato: it depends on your version of paleo. | תפוח אדמה: תלוי בגרסת הפליאו שלך. |
| `low_lactose` | lactose-free | `dairy` is `core` or `removable`, of kind `low_lactose`, and its evidence does not speak of lactose | {evidence}: a little lactose | {evidence}: מעט לקטוז |

Each note's evidence is beside its profile in section 9.

---

## 9. The profiles of version 1 of the app

### 9.1 The generic rule of an avoidance profile

An avoidance profile is a list of groups, its avoid-set. Look only at those
groups. The first row that matches decides. Unchanged from version 1.

| # | Condition | Verdict | Code | Groups responsible |
|---|---|---|---|---|
| 1 | The item is not a dish. | `notADish` | `N1` | none |
| 2 | An avoided group is `core`. | `notSuitable` | `X1` | the core ones |
| 3 | Delivery mode only: an avoided group is `removable` and is not in `option_exists`. | `notSuitable` | `X2` | those groups |
| 4 | An avoided group is `removable`. | `modifiable` | `M1` | the removable and the possible ones |
| 5 | An avoided group is `possible`. | `modifiable` | `M2` | the possible ones |
| 6 | `missing_info` is among the carb facts, and the menu's own mark does not rule out every avoided group (`ruled_out`, 3.5). | `modifiable` | `M3` | none |
| 7 | Otherwise. | `suitable` | `S0` | none |

An avoided group in `also_possible` counts as `possible` as well: beside the
removable ones in row 4, and alone in row 5 when the profile accepts the part
that is written.

**A dish the menu says little about** (`missing_info`) is never suitable, with
one exception: the menu's own mark answers for what it rules out, so a vegan
stew of the day fits vegan, and paleo still asks (D80). What
its text does say comes first: "without the fries", and then the question what
the dish contains (the owner's answer of 2026-12-23). The app shows such a dish
as "ask first", whichever row matched.

### 9.2 Summary

| Profile | Kind | Rule | Notes it can add |
|---|---|---|---|
| `keto` | carb | Keton's tree, unchanged | none |
| `low_carb` | carb | the carb load, then sugar, then what can be dropped | `low_carb_legumes` |
| `no_added_sugar` | avoidance | avoid `added_sugar`, `honey` | none |
| `high_protein` | goal | from the protein level | none |
| `dairy_free` | avoidance | avoid `dairy`, of every kind | `dairy_cooking_fat` |
| `lactose_free` | avoidance | avoid `dairy` of kind `other` | `low_lactose` |
| `gluten_free` | avoidance | avoid `gluten` | none |
| `vegetarian` | avoidance | avoid `meat`, `fish_seafood`, `gelatin` | none |
| `pescatarian` | avoidance | avoid `meat` | none |
| `no_shellfish` | avoidance | avoid `shellfish` | none |
| `vegan` | avoidance | avoid `meat`, `fish_seafood`, `egg`, `dairy`, `honey`, `gelatin` | none |
| `paleo` | avoidance | avoid `grains`, `legumes`, `added_sugar` of kind `other`, and `dairy` of kind `low_lactose` or `other` | `paleo_butter`, `paleo_honey`, `paleo_syrup`, `paleo_processed_meat`, `paleo_potato` |
| `whole_food` | avoidance | avoid `refined_grain`, `added_sugar`, `deep_fried`, `processed_meat` | none |

### 9.3 `keto`

| | |
|---|---|
| Rule | Keton's tree, exactly as it is: `derive(item_type, carb_facts, carb_flags, delivery)` in `backend/app/model/decision.py`. The facts package calls it and holds no copy. |
| Codes | Keton's: `G1` to `G3`, `Y1` to `Y6`, `R1` to `R7`, `N1`. |
| Waiter line | Keton's approved lines and hidden-carb questions (`lib/utils/constants.dart`). Unchanged. |
| What it means | **Sourced**: 20 to 50 g of carbohydrate a day (Feinman 2015; StatPearls; Harvard). Diet Doctor is the only source with a per-meal figure: 7 g or less. **Inference**: "under about 10 g net a dish" as the working line. |
| Does not read | `carb_load`, `dairy_kind`, or any group. Keton's facts are unchanged by version 2. |
| Does not promise | Grams of carbs. Ketosis. Anything about protein: keto protein "is kept moderate" (Harvard), so a keto verdict is never a protein claim. |

One thing stays upstream: Keton's green guard, which turns an unsure green
into "check with the kitchen". It works on the model's probabilities, not on
facts, so it is applied before a fact record exists.

### 9.4 `low_carb`

**What low carb is.** A daily carbohydrate budget about three to four times
keto's, in which whole food groups come back in portions and sugar does
not.

| Statement | Mark |
|---|---|
| Low carb is under 130 g a day, or under 26% of energy. | **Sourced**: Feinman 2015; StatPearls. |
| Diabetes UK defines it as 50 to 130 g a day. Diet Doctor's "liberal" tier is 50 to 100 g. | **Sourced**. |
| What comes back in portions: legumes, whole grains, root vegetables, fruit, milk, yogurt, and a breaded coating ("a relatively small indulgence"). | **Sourced**: StatPearls; Diabetes UK; Diet Doctor. |
| What does not come back: the starch body of a dish, and sugar ("The worst choice, period"). | **Sourced**: Diet Doctor; Diabetes UK. |
| A dish budget of about 30 g, against keto's 7 to 10 g. | **Inference**: the daily figures divided by three meals. Nobody publishes a per-dish number. |
| The tier meant here is the liberal one. | **Owner's decision** 1. |

**The rule.** The first row that matches decides.

| # | Condition | Verdict | Code | Groups responsible |
|---|---|---|---|---|
| 1 | The item is not a dish. | `notADish` | `N1` | none |
| 2 | `carb_load` is `high`. | `notSuitable` | `LX1` | none |
| 3 | `added_sugar` or `honey` is `core`. | `notSuitable` | `LX2` | the core sweeteners |
| 4 | `missing_info` is among the carb facts. The waiter hears what can be dropped first, then the question what the dish contains. | `modifiable` | `LM3` | the removable sweeteners |
| 5 | Delivery mode only: a change is needed (row 6 or 7 would match), `keto_option_exists` is not among the carb facts, and the change is a starch, or a sweetener that is not in `option_exists`. | `notSuitable` | `LX3` | the sweeteners with no option |
| 6 | `added_sugar` or `honey` is `removable`. | `modifiable` | `LM1` | the removable sweeteners |
| 7 | One of Keton's separable-starch facts is true: `in_bread`, `fixed_carb_side`, `carb_choice`, `carb_base_or_topping`. | `modifiable` | `LM2` | none |
| 8 | `carb_load` is `unknown`. | `modifiable` | `LM3` | none |
| 9 | Otherwise. | `suitable` | `LS0` | none |

A `possible` sugar never changes a low-carb verdict: a spoon of sugar in a
sauce is few grams, and no added sugar is the profile that asks about it.

**What the rule gives.**

| Dish as the menu states it | Keto | Low carb | Why |
|---|---|---|---|
| Steak, fish, omelette, salad | suitable | suitable (`LS0`) | Nothing to count. |
| Schnitzel alone | not suitable | **suitable** (`LS0`) | One moderate component. |
| Hummus on a plate, lentil soup, a bean stew | not suitable | **suitable** (`LS0`), with the note `low_carb_legumes` | One moderate component. Guides differ on legumes. |
| A sweet sauce on the side | modifiable | modifiable (`LM1`) | Leave it off. |
| Chicken in teriyaki, a honey glaze | not suitable | **not suitable** (`LX2`) | Sugar is cooked in. |
| Steak with fries, a burger in a bun, shawarma in a pita, a salad with croutons | modifiable | modifiable (`LM2`) | Drop, swap or halve. |
| Schnitzel with fries | not suitable | modifiable (`LM2`) | Two moderate components: drop one. |
| Pasta, pizza, a rice bowl, pastry, dessert, juice, regular beer | not suitable | not suitable (`LX1`) | Starch or sugar is the dish. |
| Soup of the day | modifiable | modifiable (`LM3`) | Ask. |

The table is the report's per-dish rule, and it is the researchers'
construction (**inference**), not a published scheme. One line differs on
purpose: the report says a sweet glaze is "modifiable (sauce on the side)",
and here that holds only for a sauce that can be left off. A glaze cooked
in is refused.

**Low carb is never stricter than keto.** The research supports it under
every tier read, and it is proved here, not assumed.

| Low carb says | Why keto cannot be kinder |
|---|---|
| `LX1` | Rule C2: the load is `high` only on a dish Keton's tree refuses. |
| `LX2` | Rule C4: a sweetener is `core` only on a dish Keton's tree refuses. |
| `LM3`, from `missing_info` | Keton's tree answers `Y5` or a refusal. |
| `LM1` | Rule C5: Keton's tree changes the dish, asks what it contains, or refuses it. |
| `LM2` | The same four facts make Keton's tree answer `Y1`, `Y2`, `Y3` or a refusal. |
| `LM3`, from an `unknown` load | Rule C3: Keton's tree does not order the dish as it is. |
| `LX3` | Keton's delivery tree answers `R7` for the same change with no `keto_option_exists`. `missing_info` is read first (row 4), because Keton's tree reads it first too. |

A test walks every item type, every combination of Keton's twelve facts, a
dish with and without a kitchen-check flag, every carb load and every state
of the sweetener groups, keeps the records the validator accepts, and
checks both modes. Another test shows the proof needs the validator: a
steak with a `high` load, which rule C2 refuses, would break it.

| | |
|---|---|
| Waiter actions | The sweet sauce first (`without` or `choose`), then `without_bread` or `ask_for_plate`, `swap_side`, `without_topping`. Section 12. |
| Note | `low_carb_legumes`, when `legumes` is `core` and the load is `moderate`. **Sourced** split: Diet Doctor lists beans and lentils to avoid at every level; StatPearls and Diabetes UK include them. Tofu as a body has a `trace` load and no note. |
| Does not promise | A number of grams. It cannot see the portion: a full cup of rice is more than a low-carb meal and a few spoonfuls are not, so "served with rice" is "modifiable" and never "suitable". |
| Cannot see | Sugar and starch inside a sauce or a marinade. A flour dusting. Whether a glaze was cooked in or spooned on. |

### 9.5 `no_added_sugar`

| | |
|---|---|
| Avoid-set | `added_sugar`, `honey` (**owner's ruling** R4) |
| What it means | No sugar, honey or syrup that a cook or a factory added. The sugar of whole fruit and plain milk is not counted. **Sourced**: the FDA's and the EU's wordings (4.11). |
| When it asks | Only on the short list of 4.11. |
| Waiter line | "Without the sweet chili sauce". "Is sugar, honey, date syrup or a sweet sauce added?" |
| Does not promise | A sugar-free dish. Fruit, juice, milk and wine have their own sugar. Sweeteners are not seen: a diet drink reads suitable, and the app claims no more than that. Sugar in bread, pickles, a marinade or a tomato sauce is not asked about. |
| Unknown | The WHO free-sugars guideline was not read. Nothing was read on Israel's sugar guidance or its red front-of-pack label. |

### 9.6 `high_protein`

High protein is a goal, not an avoidance. Nothing is forbidden. The diner
wants to see where the protein is. **Owner's ruling** R3: a verdict when
chosen alone, a badge when combined.

**The rule, when it is the only profile chosen.**

| Protein level | Dish or deal | Drink or dip |
|---|---|---|
| `high` | `suitable` (`P1`) | `suitable` (`P1`) |
| `medium` | `modifiable` (`P2`) | `suitable` (`P0`), not judged |
| `low` | `notSuitable` (`P3`) | `suitable` (`P0`), not judged |
| `unknown` | `modifiable` (`P4`) | `suitable` (`P0`), not judged |

A drink or a dip is not where a meal's protein comes from. Marking every
coffee red would only be noise. The same holds for the starters of section 7:
olives, cooked vegetables and a hummus plate under a heading of starters (D96).

**The rule, when it is chosen with other profiles.** It becomes a badge. It
is reported beside the verdict and never makes it worse (section 10). A
vegan who also wants protein still sees a vegan salad as suitable, without
the "high protein" badge.

| | |
|---|---|
| Waiter line (`P2`) | "Can I add a protein, or have more of the one in the dish?" |
| Waiter line (`P4`) | "What is in this dish?" |
| Delivery mode | The same verdicts. The level describes the dish as served. |
| Does not promise | Grams. A daily target. It cannot see the portion. It is not the EU's "high protein" claim (section 7). |

### 9.7 `dairy_free`

| | |
|---|---|
| Avoid-set | `dairy`, of every kind. Butter and ghee are dairy (**sourced**, FARE; Go Dairy Free). |
| Note | `dairy_cooking_fat`: the only dairy is butter or ghee, and it is `possible` or `removable`. A dish cooked in butter (`core`) is refused like any other. **Inference.** |
| Waiter line | "Without the feta". "Does it contain dairy: milk, butter, cream or cheese?" |
| What it is for | All dairy, not only lactose. Someone who avoids only lactose chooses `lactose_free` (9.14). **Owner's decision** 5. |
| Does not promise | **Not for a milk allergy** (section 13). Butter on fish, vegetables or rice. Milk in an omelette. Butter or margarine in a purée, a pastry or a bun. Traces. A shared pan. |
| Unknown | Whether people who avoid dairy by preference skip butter and ghee: no survey was found. |

### 9.8 `gluten_free`

| | |
|---|---|
| Avoid-set | `gluten` |
| Waiter line | "Do you have this on a plate?", or "The plate version, please" when the menu offers one. "Does it contain wheat flour, breadcrumbs or soy sauce?" |
| The wording | "No gluten ingredients listed". Never "gluten-free". An app that reads menu text can only ever say the third of three levels: a dedicated kitchen, a product tested to 20 ppm, a dish made without gluten ingredients (**inference** from sourced levels). |
| Who it is for | A preference eater. **Sourced**: in a UK survey people who reported gluten sensitivity still ate 11.3 g of gluten a day against 14.4 g for everyone else (Croall et al. 2019). |
| Does not promise | **Not for coeliac disease** (section 13). A shared fryer or grill. Flour dust. Which soy sauce the kitchen pours. A gluten-free base baked in a shared oven. |
| Unknown | The Israeli Celiac Association's site could not be read. The Hebrew phrase "ללא רכיבי גלוטן לפי התפריט" is a proposal: no Israeli authority's text confirms it. |

### 9.9 `vegetarian`

| | |
|---|---|
| Avoid-set | `meat`, `fish_seafood`, `gelatin` |
| Allowed | eggs, dairy, honey. **Sourced**: a vegetarian with no qualifier is lacto-ovo in every society text read. |
| Rennet | Not tracked and not mentioned (**owner's decision** 7). A cheese set with animal rennet reads suitable, though the societies read exclude it. |
| Waiter line | "Without the chicken breast". "Is it made with meat, chicken, or a meat or chicken stock?" "Is there gelatin in it?" |
| Does not promise | Anything about the rennet of a cheese. A stock or a fat the menu does not name and the dish type does not usually have. Fining in wine. A shared grill. |

### 9.10 `pescatarian`

| | |
|---|---|
| Avoid-set | `meat` |
| Allowed | fish, shellfish, eggs, dairy, honey. **Sourced**: "a vegetarian diet that also includes seafood" (Harvard Health). No society publishes a pescatarian standard. |
| Gelatin | Accepted, unless the menu says it is from beef or pork: then the record sets `meat`, and the dish is refused (**owner's decision** 8). |
| Shellfish | Included, by the definition. A diner who avoids it adds `no_shellfish` (9.15). **Owner's decision** 9. |
| Waiter line | "Without the bacon". "Is it made with meat, chicken, or a meat or chicken stock?" |
| Does not promise | The same as vegetarian. |

### 9.11 `vegan`

| | |
|---|---|
| Avoid-set | `meat`, `fish_seafood`, `egg`, `dairy`, `honey`, `gelatin` |
| What it means | **Sourced**: a vegan avoids "all animal foods such as meat (including fish, shellfish and insects), dairy, eggs and honey" (The Vegan Society). |
| Waiter line | "Without the egg and the feta". "Does it contain egg or mayonnaise?" |
| Does not promise | Animal products in wine, beer or sugar. Butter or an egg wash on a pastry the menu does not describe. A shared fryer or grill. "May contain" traces. |

The three diets nest: what vegan accepts, vegetarian accepts, and what
vegetarian accepts, pescatarian accepts. A test checks it on every row.

### 9.12 `paleo`

**What every version agrees on.** **Sourced**: five versions were read
(Cordain's site, Robb Wolf's, Kresser's 30-day reset, Paleo Leap, Whole30).
All five refuse grains (wheat, oats and corn included), beans, lentils,
soy and peanuts, and refined sugar. None refuses meat, fish, vegetables,
fruit, nuts or seeds.

| | |
|---|---|
| Avoid-set | `grains`, `legumes`, `added_sugar` of kind `other`, and `dairy` of kind `low_lactose` or `other` |
| Ghee | Accepted, with no note. **Owner's ruling** R2. **Sourced**: of the three versions that name ghee, Whole30 and Paleo Leap allow it and Cordain's site refuses. |
| Butter | Accepted, with the note `paleo_butter`. **Owner's ruling** R2 says most versions allow it. The count read is one version of five (Paleo Leap); the version usually cited for butter, Primal, could not be read. The note keeps both in view (**owner's decision** 3). |
| Cheese, cream, milk, yogurt | Refused when `core`. **Sourced**: four versions refuse; Paleo Leap calls it a grey zone. |
| Honey | Accepted, with the note `paleo_honey`. **Sourced** split. |
| Date syrup, maple syrup | Accepted, with the note `paleo_syrup`. **Owner's decision** 21: some versions treat them like honey. |
| Sausage, bacon, cured meat | Accepted, with the note `paleo_processed_meat`. **Sourced** split. |
| Waiter line | "Without the rice". "Does it contain legumes, soy or peanuts?" |

**What the versions disagree on.** Except for potatoes, no fact holds these,
and the app says nothing about them on a dish.

| Food | The versions | What the facts do |
|---|---|---|
| White potatoes | no (Cordain), optional (Paleo Leap), yes since 2014 (Whole30) | No group holds a potato, so it changes no verdict. A dish that names one gets the note `paleo_potato` (the owner's answer of 2026-12-23; row 57). |
| Wine and spirits | occasional, avoided, or no | No fact holds alcohol. |
| White rice | four of five refuse; Paleo Leap: "save the rice for eating out" | Refused, as a grain. |
| Green beans and green peas | accepted by two, refused or limited by two | Not `legumes`, so accepted. |
| Seed oils, added salt | Whole30 dropped its seed-oil ban in August 2024; Cordain's site is the outlier on salt | A menu does not state them. |

A setting for a strict version (Whole30-style) would settle most of this
ring. It is not built: the owner chose one rule with
notes (decision 2).

### 9.13 `whole_food`

"Whole food" here means **minimally processed food, in plain language**:
food close to how it grew or was raised, cooked in an ordinary kitchen.

| | |
|---|---|
| Avoid-set | `refined_grain`, `added_sugar`, `deep_fried`, `processed_meat` |
| Allowed | whole grains, legumes, dairy, eggs, meat, fish, honey, potatoes |
| Evidence | **Inference.** No source read supports the avoid-set item by item. It is a plain-language rule, stated as such. |
| Not NOVA | The NOVA classification was not read, so this profile is never described as NOVA. By the researcher's unverified recollection, NOVA does not penalise white rice, plain pasta or kitchen frying, and this rule does. |
| Two other meanings | **Sourced**: Whole-Food Plant-Based avoids meat, eggs, dairy and added oils (Forks Over Knives): closer to vegan. Whole30 bans all grains, legumes and dairy except ghee: closer to a strict paleo. This profile is neither. **Owner's decision** 4. |
| Waiter line | "Without the fries". "Is it deep-fried?" |
| Does not promise | It sees four things only. It cannot see whether a sauce, a stock or a patty is made in the kitchen or bought ready, sweeteners, margarine or a seed oil. A "zero" drink reads suitable. |

### 9.14 `lactose_free`

| | |
|---|---|
| Avoid-set | `dairy` of kind `other` |
| Allowed | ghee, butter, hard cheese, mozzarella, and dairy the menu calls lactose-free. **Sourced**: they are low in lactose (`docs/DIET_RESEARCH.md`). Mozzarella is the owner's answer of 2026-12-23. |
| Note | `low_lactose`, on hard cheese and mozzarella: "Mozzarella: a little lactose". |
| Beside dairy-free | Two separate settings (**owner's decision** 5). Lactose-free is never stricter than dairy-free; a test checks it on every row. |
| Waiter line | The same as dairy-free. |
| Does not promise | **Not for a diagnosed intolerance or a milk allergy** (section 13). How much lactose a person can take. Milk powder in a sauce or a bun. |
| A known gap | A coffee offered with ordinary or lactose-free milk is recorded by the heavier kind. In delivery mode it can read "not suitable" although the menu has the answer: `option_exists` is per group, and lactose-free milk is still `dairy`. |

### 9.15 `no_shellfish`

| | |
|---|---|
| Avoid-set | `shellfish` |
| What it is for | A diner who does not eat shellfish, whatever the reason. It is usually chosen with another preference. |
| Waiter line | "Without the shrimp". "Does it contain shrimp, oyster sauce or other shellfish?" |
| Does not promise | **Not for a shellfish allergy** (section 13). A shared fryer, grill or stock. It is not a kosher feature (**owner's ruling** R5): it says nothing about anything else. |

---

## 10. Combining preferences

A diner may choose several profiles. The dish must pass all of them.

| # | Rule |
|---|---|
| 1 | Answer every chosen profile on its own. |
| 2 | Set the goal profiles (`high_protein`) aside. They are reported as badges. |
| 3 | The combined verdict is the **worst** verdict among the rest: `suitable` < `modifiable` < `notSuitable`. |
| 4 | The combined rule code is the code of the first profile, in the order of section 9.2, that has that worst verdict. |
| 5 | The groups responsible are those of **every** profile with that worst verdict, so the waiter hears everything in one go. |
| 6 | If only goal profiles are chosen, they are not set aside: the worst of them is the verdict. |
| 7 | Choosing no profile is an error. Choosing one twice counts once. |
| 8 | The combined notes are the notes of every chosen profile, in the order of section 8.1. A refused dish has none. |

Examples, all from the tests:

| Dish | Chosen | Each says | Combined |
|---|---|---|---|
| Cheeseburger in a bun | keto, dairy-free, pescatarian | `Y2`, `M1`, `X1` | `notSuitable`, `X1`, pescatarian, because of `meat` |
| Salad with cheese, croutons, maybe egg | dairy-free, gluten-free, vegan | `M1`, `M1`, `M1` | `modifiable`, `M1`, dairy-free, groups `dairy`, `gluten`, `egg` |
| Plain vegetable salad | vegan, high protein | `S0`, `P3` | `suitable`, `S0`, vegan. Badge: high protein `P3`. |
| The same salad | high protein | `P3` | `notSuitable`, `P3` |
| Steak, butter `possible`, maybe a sausage beside | paleo, dairy-free, high protein | `S0`, `M2`, `P1` | `modifiable`, `M2`, dairy-free. Notes: `dairy_cooking_fat`, `paleo_butter`, `paleo_processed_meat`. |

Nothing special happens for diets that overlap. Vegan with vegetarian is
just vegan. Keto with low carb is just keto.

---

## 11. Restaurant mode and delivery mode

Keton has two label sets. In `v2`, restaurant mode, a dish that needs a
change is `modifiable`, because the diner can ask. In `v3`, delivery mode,
it is `nonKeto` (`R7`) unless the menu itself offers the keto option.

The profiles follow the same idea.

| Role of an avoided group | Restaurant mode | Delivery mode |
|---|---|---|
| `core` | `notSuitable` (`X1`) | `notSuitable` (`X1`) |
| `removable`, and in `option_exists` | `modifiable` (`M1`): "choose the option without it" | `modifiable` (`M1`): the diner ticks the option, or orders the plate version |
| `removable`, not in `option_exists` | `modifiable` (`M1`): "without it, please" | **`notSuitable` (`X2`)**: there is nobody to ask |
| `possible` | `modifiable` (`M2`): ask the waiter | `modifiable` (`M2`): still a question, shown as "check with the restaurant before you order" |
| `none`, with `missing_info` | `modifiable` (`M3`) | `modifiable` (`M3`) |

| Profile | What delivery mode changes |
|---|---|
| keto | Keton's `v3`: `Y1` to `Y4` become `R7` unless `keto_option_exists`. |
| low carb | `LM1` and `LM2` become `LX3`, unless the menu offers the change: `keto_option_exists`, or, for a sweet sauce alone, the sweetener in `option_exists`. |
| avoidance profiles | `X2`, as in the table above. |
| high protein | Nothing. |

Delivery mode is never kinder than restaurant mode. A test checks it on
every row.

**What counts as the menu's offer.** The first of the six questions: an
option value, a phrase of offer, or a sibling item such as the plate
version. **Sourced**: a structured option is something the restaurant
wrote and priced (Wolt's developer guide), while a free-text note to the
venue carries no promise that it is followed (Wolt's help page).

**Where the research would be softer.** The report says a delivery order
with no matching option "downgrades swappable to ask and keeps only the
simplest leave-offs". These rules keep Keton's instead: no offer, not
suitable. It is simpler, it matches what keto already does, and "the
simplest leave-offs" has no definition that a rule can apply. The
owner kept Keton's rule (decision 18).

**A printed "no changes" line** ("אין אפשרות לשינויים", "no substitutions").
Every "with a change" of that menu becomes "ask first", and its line becomes a
question: "אפשר לקבל את המנה בלי צ'דר?" (the owner's answer of 2026-12-23). The
phone reads the line from the menu's text (`lib/utils/no_changes.dart`), so it
is in no record and costs nothing. The rules:

- A line of its own covers the whole menu. One in a category's heading covers
  that category. One in a dish's text covers that dish.
- The sentence must say this and nothing more. "אין שינויים במשלוחים", "no
  changes to the business lunch" and "no changes, except for allergies" do not
  count: when in doubt, nothing changes.
- The counts on a restaurant's pin stay as they are. "With a change" and "ask
  first" are counted together.
- With keto chosen alone the app shows Keton's own analysis, which does not
  read this line, unless the build reads dish facts (D82).

---

## 12. The waiter lines

**Approved by the owner on 2026-12-23** (issue #841), except the questions
for a menu that makes no changes, which are marked below. The rules return
actions, not sentences (`waiter_actions`): the kind, the group and the
evidence. The app words them, from `lib/utils/constants.dart`. Like Keton's
lines, these are said in the menu's language, and the words change only with
the owner.

**The line the app never offers.** "Without the cheese" on a pizza, and any
request to change a recipe: a sauce's sugar, a schnitzel's coating, the
rice of a sushi roll. Those groups are `core`, the verdict is "not
suitable", and the app suggests another dish (**owner's ruling** R1).

| Action | When | English | Hebrew |
|---|---|---|---|
| `without` | a `removable` group | Without {evidence} | בלי {evidence} |
| `choose` | a `removable` group in `option_exists` | The option without {evidence}, please. For bread: The plate version, please. | את האפשרות בלי {evidence}, בבקשה. ללחם: את המנה בצלחת, בבקשה. |
| `ask` | a `possible` group | the group's question, below | |
| `ask_contents` | `M3`, `LM3` | What is in this dish? | מה יש במנה הזאת? |
| `ask_for_plate` | `bread` is `ask_for_plate`, for every preference that avoids the bread | Do you have this on a plate? | יש את זה בצלחת? |
| `without_bread` | low carb, `in_bread` with no `bread` key | Without the bread, on a plate | בלי הלחם, בצלחת |
| `swap_side` | low carb, `fixed_carb_side` or `carb_choice` | Swap the side for a salad or vegetables, or have half of it | להחליף את התוספת בסלט או בירקות, או לקבל חצי ממנה |
| `without_topping` | low carb, `carb_base_or_topping` | Without the starchy part, such as mash, rice or croutons | בלי הפחמימה שבמנה, כמו פירה, אורז או קרוטונים |

**The hint on a refused bread** (D80, the owner's words; she approved the
English on 2026-12-23, issue #872). It is shown on the dish, and it is not said
to a waiter: "The bread is part of the dish. Look for a similar salad or plate
on the menu.", "הלחם הוא חלק מהמנה. אפשר לחפש בתפריט סלט או צלחת דומים." It is
shown when the bread alone refuses the dish for every chosen preference that
refuses it, because a salad with the same bacon would not help a vegetarian.
Keto chosen alone shows Keton's own analysis, and no hint, unless the build
reads dish facts (D82).

**On a menu that makes no changes** (section 11) each change is a question.
**Approved by the owner on 2026-12-23** (issue #872; `dietMayBeWithoutEn` and
the lines after it in `constants.dart`).

| Instead of | English | Hebrew |
|---|---|---|
| `without`, `choose` | Could I have it without {evidence}? | אפשר לקבל את המנה בלי {evidence}? |
| `without_bread`, and `choose` for bread | Could I have it on a plate, without the bread? | אפשר לקבל את המנה בצלחת, בלי הלחם? |
| `swap_side` | Could I have a salad or vegetables instead of the side? | אפשר לקבל סלט או ירקות במקום התוספת? |
| `without_topping` | Could I have it without the starchy part, such as mash, rice or croutons? | אפשר לקבל את המנה בלי הפחמימה שבה, כמו פירה, אורז או קרוטונים? |
| keto: the sweet sauce | Could I have it without the sweet sauce, or with the sauce on the side? | אפשר לקבל את המנה בלי הרוטב המתוק, או עם הרוטב בצד? |
| keto: a drink | Could I have it with cream or unsweetened almond milk, and no sugar? | אפשר לקבל את המשקה עם שמנת או חלב שקדים לא ממותק, בלי סוכר? |

"The plate version, please" must not read as a free favour. On the one menu
read, the plate cost ₪25 to ₪65 more than the same filling in bread
(**sourced**, one Wolt menu; no second menu was checked).

| Group | Name, English | Name, Hebrew | Question, English | Question, Hebrew |
|---|---|---|---|---|
| `dairy` | dairy | מוצרי חלב | Does it contain dairy: milk, butter, cream or cheese? | יש במנה מוצרי חלב: חלב, חמאה, שמנת או גבינה? |
| `gluten` | gluten | גלוטן | Does it contain wheat flour, breadcrumbs or soy sauce? | יש במנה קמח חיטה, פירורי לחם או רוטב סויה? |
| `grains` | grains | דגנים | Does it contain flour, breadcrumbs, rice or corn? | יש במנה קמח, פירורי לחם, אורז או תירס? |
| `refined_grain` | white flour or white rice | קמח לבן או אורז לבן | Does it contain white flour or breadcrumbs? | יש במנה קמח לבן או פירורי לחם? |
| `legumes` | legumes | קטניות | Does it contain legumes, soy or peanuts? | יש במנה קטניות, סויה או בוטנים? |
| `meat` | meat | בשר | Is it made with meat, chicken, or a meat or chicken stock? | יש במנה בשר, עוף, או ציר של בשר או עוף? |
| `fish_seafood` | fish or seafood | דגים או פירות ים | Does it contain fish, anchovy or fish sauce? | יש במנה דג, אנשובי או רוטב דגים? |
| `shellfish` | shellfish | פירות ים | Does it contain shrimp, oyster sauce or other shellfish? | יש במנה שרימפס, רוטב צדפות או פירות ים אחרים? |
| `egg` | egg | ביצה | Does it contain egg or mayonnaise? | יש במנה ביצה או מיונז? |
| `honey` | honey | דבש | Does it contain honey? | יש במנה דבש? |
| `added_sugar` | sugar | סוכר | Is sugar, honey, date syrup or a sweet sauce added? | מוסיפים למנה סוכר, דבש, סילאן או רוטב מתוק? |
| `deep_fried` | the fried part | החלק המטוגן | Is it deep-fried? | המנה מטוגנת בשמן עמוק? |
| `processed_meat` | sausage or cured meat | נקניק או בשר מעובד | Does it contain sausage or cured meat? | יש במנה נקניק או בשר מעובד? |
| `gelatin` | gelatin | ג'לטין | Is there gelatin in it? | יש בזה ג'לטין? |

When no evidence was given, `without` and `choose` use the group's name.

Keto's lines are Keton's own and high protein's one line is fixed, so
`waiter_actions` answers for the avoidance profiles and for low carb only.
High protein's line: "Can I add a protein, or have more of the one in the
dish?", "אפשר להוסיף חלבון, או להגדיל את כמות החלבון במנה?". When keto is
chosen with another preference, a dish the menu says too little about gets
"What is in this dish?" once, not Keton's "Ask what the dish contains" too.

---

## 13. The fixed safety wording

Gluten-free, dairy-free, lactose-free and "no shellfish" are
**preferences**. The app is not for coeliac disease, allergies or
intolerances. This is decided and is not an open point.

The rules:

1. This wording is shown when a diner chooses `gluten_free`, `dairy_free`,
   `lactose_free` or `no_shellfish`, and on the dish sheet of every dish
   judged under any of them. The owner approved both places (decision 22).
2. The app never says a dish "is gluten-free" or "is dairy-free". It says
   "no gluten ingredients listed", or that no dairy is listed.
3. No verdict colour, badge, note or map score may be read as a medical
   promise.
4. No rule here leans on kashrut. A kosher kitchen that cooks meat holds no
   dairy, but the OU itself says a parve product "still might" concern
   someone with an allergy (**sourced**), and the app has no kosher feature
   (**owner's ruling** R5).

The wording. The owner approved the Hebrew text below on 2026-12-22
(decision 22), for gluten-free and dairy-free; the English is its source:

> **English.** This app reads menus, not kitchens. Gluten-free and
> dairy-free here are preferences. Do not rely on this app if you have
> coeliac disease, an allergy or any medical diet. It cannot see
> cross-contamination, a shared fryer, or an ingredient the menu does not
> list. Always ask the restaurant.

> **Hebrew.** האפליקציה קוראת תפריטים, לא מטבחים. ללא גלוטן וללא חלב הם כאן
> העדפות. אין להסתמך על האפליקציה במקרה של צליאק, אלרגיה או תזונה רפואית. היא
> לא רואה זיהום צולב, מטגנת משותפת או מרכיב שלא כתוב בתפריט. תמיד כדאי לשאול
> במסעדה.

On 2026-12-23 she approved the text for `lactose_free`, for `no_shellfish`
and for the two together (issue #841). It is the text above with these
differences:

| Chosen | Second sentence | Third sentence |
|---|---|---|
| `lactose_free` | Lactose-free here is a preference. / ״ללא לקטוז״ היא כאן העדפה. | Names the intolerance first: "if you have a lactose intolerance, coeliac disease, ..." / "במקרה של אי-סבילות ללקטוז, צליאק, ..." |
| `no_shellfish` | “No shellfish” here is a preference. / ״בלי פירות ים״ היא כאן העדפה. | As above |
| Both | Lactose-free and “no shellfish” here are preferences. / ״ללא לקטוז״ ו״בלי פירות ים״ הן כאן העדפות. | As for `lactose_free` |

A choice that mixes one of these with gluten-free or dairy-free is put
together from the same parts, and says "הם" as the first approved text does.
She approved every mix on 2026-12-23 (issue #872).

In the code these four profiles are `NOT_MEDICAL_PROFILES`
(`backend/app/facts/names.py`), so a screen can find them without a list of
its own.

---

## 14. The unit table

Ninety-six **invented** dishes of the kind Israeli restaurants serve. None
comes from a real menu. Each has its full fact record, the expected verdict
under every profile, and the expected notes.

The table is data in `backend/tests/test_diet_profiles_table.py`. The
tables below are printed from it, and a test fails when they differ. To
print them again, from `backend/`:

```bash
uv run python -m tests.test_diet_profiles_table
```

How to read a verdict cell: the word is the verdict (`yes` is suitable,
`change` is modifiable, `no` is not suitable) and the code is the rule
(section 8).

Every expected verdict and note was derived by hand from the rules before
the code ran. The first run of version 3 agreed on all 75 rows.
Rows 76 to 86 were added on 2026-12-23; the first run differed on one code
and three notes, and in each the hand-written expectation was the mistake.
Rows 87 to 91 came with the owner's answers of 2026-12-23; the first run
differed on one note. D89 changed row 27 (a sausage asks about sugar). Rows 92
to 96 came with D80. It changed what
rows 59 and 76 answer, and rows 5, 16, 17 and 65 now say what their bread is.
D96 changed row 70 (the milk of a hot chocolate is asked about).

The table covers every group in every role, every item type, every protein
level, every carb load, every dairy kind, every sugar kind, every note
and every rule code. Tests check each of those claims.

Rows for the owner's answers of version 3: 1 (a steak with no butter
written), 9, 15 and 16 (hard cheese for lactose-free), 72 (beef gelatin),
73 and 75 (shellfish), 74 (date syrup under paleo).

Rows for the cases version 2 corrected: 11 and 61 (a pizza without and
with a menu option), 4 (hummus on a plate), 3 (a schnitzel alone), 23
(teriyaki chicken), 62 (a steak finished with butter), 63 (a dish cooked in
ghee), 36 (panna cotta), 9 (Caesar salad with Parmesan), 22 (pad thai), 64
(miso soup), 65 (arayes), 66 (shawarma in a pita with a plate version), 33
(oats and granola), 67 (challah), 56 (a soy-sauce stir-fry), 68 (a tofu
bowl).

<!-- unit-table:begin (generated from the test data, do not edit) -->

### Table A: the dishes and their fact records

A group that is not listed is `none`. The words in brackets are the
evidence. "option" means the group is in `option_exists`, and "kind"
is the dish's `dairy_kind` or `sugar_kind`. "May also hide", "a
potato", "bread" and "ruled out" are the keys the server adds. "Load"
is `carb_load`.

| # | Dish | Type | Groups | Protein | Load | Carb facts | Flags |
|---|---|---|---|---|---|---|---|
| 1 | **סטייק אנטריקוט על הגריל**<br>*Grilled entrecôte steak* | dish | `meat` core (אנטריקוט) | high | trace | `keto_core` | none |
| 2 | **שניצל עוף עם צ'יפס**<br>*Chicken schnitzel with fries* | dish | `gluten` core (שניצל); `grains` core (שניצל); `refined_grain` core (שניצל); `meat` core (עוף); `egg` core (שניצל); `deep_fried` removable (צ'יפס); a potato | high | moderate | `keto_core`, `coated`, `fixed_carb_side` | none |
| 3 | **שניצל עוף אפוי בתנור**<br>*Oven-baked chicken schnitzel* | dish | `gluten` core (שניצל); `grains` core (שניצל); `refined_grain` core (שניצל); `meat` core (עוף); `egg` core (שניצל) | high | moderate | `keto_core`, `coated` | none |
| 4 | **חומוס פטריות**<br>*Hummus with mushrooms*<br>חומוס, פטריות מוקפצות, טחינה | dish | `legumes` core (חומוס) | medium | moderate | `carb_body` | none |
| 5 | **פלאפל בפיתה**<br>*Falafel in a pita* | dish | `gluten` removable (פיתה); `grains` removable (פיתה); `refined_grain` removable (פיתה); `legumes` core (פלאפל); `deep_fried` core (פלאפל); may also hide: `gluten`, `grains`, `refined_grain`; bread `ask_for_plate` | medium | moderate | `carb_body`, `in_bread` | none |
| 6 | **שווארמה הודו**<br>*Turkey shawarma*<br>הגשה לבחירה: בפיתה / בלאפה / בצלחת [בחירת חובה] | dish | `gluten` removable, option (פיתה); `grains` removable, option (פיתה); `refined_grain` removable, option (פיתה); `meat` core (שווארמה הודו) | high | trace | `keto_core`, `carb_choice`, `keto_option_exists` | none |
| 7 | **קבב טלה על האש**<br>*Grilled lamb kebab*<br>מוגש עם טחינה ועגבנייה צלויה | dish | `gluten` possible (קבב); `grains` possible (קבב); `refined_grain` possible (קבב); `meat` core (קבב טלה) | high | trace | `keto_core` | `check_binder` |
| 8 | **סלט יווני**<br>*Greek salad*<br>עגבנייה, מלפפון, זיתים, בצל סגול, גבינת פטה | dish | `dairy` removable, kind other (גבינת פטה) | medium | trace | `keto_core` | none |
| 9 | **סלט קיסר עם חזה עוף**<br>*Caesar salad with chicken breast*<br>חסה רומית, קרוטונים, פרמזן, רוטב קיסר | dish | `dairy` removable, kind low_lactose (פרמזן); `gluten` removable (קרוטונים); `grains` removable (קרוטונים); `refined_grain` removable (קרוטונים); `meat` removable (חזה עוף); `fish_seafood` possible (רוטב קיסר); `egg` possible (רוטב קיסר) | high | trace | `keto_core`, `carb_base_or_topping` | none |
| 10 | **שקשוקה**<br>*Shakshuka*<br>שתי ביצים ברוטב עגבניות ופלפלים, מוגשת עם לחם | dish | `gluten` removable (לחם); `grains` removable (לחם); `refined_grain` removable (לחם); `egg` core (ביצים) | medium | moderate | `keto_core`, `fixed_carb_side` | none |
| 11 | **פיצה מרגריטה**<br>*Pizza Margherita*<br>רוטב עגבניות, מוצרלה, בזיליקום | dish | `dairy` core, kind low_lactose (מוצרלה); `gluten` core (פיצה); `grains` core (פיצה); `refined_grain` core (פיצה) | medium | high | `carb_body` | none |
| 12 | **פסטה טרייה ברוטב שמנת ופטריות**<br>*Fresh pasta in a mushroom cream sauce* | dish | `dairy` core, kind other (שמנת); `gluten` core (פסטה); `grains` core (פסטה); `refined_grain` core (פסטה); `egg` possible (פסטה טרייה) | low | high | `carb_body` | none |
| 13 | **פנה ארביאטה**<br>*Penne arrabbiata*<br>רוטב עגבניות חריף, שום, פטרוזיליה | dish | `gluten` core (פנה); `grains` core (פנה); `refined_grain` core (פנה) | low | high | `carb_body` | none |
| 14 | **המבורגר 200 גרם**<br>*200 g burger*<br>בלחמנייה, עם חסה, עגבנייה ומיונז. תוספת לבחירה: צ'יפס / סלט ירוק [בחירת חובה]. תוספת גבינה 6 ₪ [תוספת אופציונלית בתשלום] | dish | `gluten` removable (לחמנייה); `grains` removable (לחמנייה); `refined_grain` removable (לחמנייה); `meat` core (המבורגר); `egg` removable (מיונז); `deep_fried` removable, option (צ'יפס); a potato | high | trace | `keto_core`, `in_bread`, `carb_choice` | none |
| 15 | **המבורגר בייקון וצ'דר**<br>*Bacon and cheddar burger*<br>בלחמנייה, עם חסה ובצל | dish | `dairy` removable, kind low_lactose (צ'דר); `gluten` removable (לחמנייה); `grains` removable (לחמנייה); `refined_grain` removable (לחמנייה); `meat` core (המבורגר); `processed_meat` removable (בייקון) | high | trace | `keto_core`, `in_bread` | none |
| 16 | **טוסט גבינה צהובה**<br>*Yellow-cheese toastie* | dish | `dairy` core, kind low_lactose (גבינה צהובה); `gluten` core (טוסט); `grains` core (טוסט); `refined_grain` core (טוסט); bread `is_the_dish` | medium | high | `in_bread` | none |
| 17 | **סביח בפיתה**<br>*Sabich in a pita*<br>חציל מטוגן, ביצה קשה, טחינה, סלט קצוץ | dish | `gluten` removable (פיתה); `grains` removable (פיתה); `refined_grain` removable (פיתה); `egg` removable (ביצה קשה); `deep_fried` possible (חציל מטוגן); bread `ask_for_plate` | medium | trace | `keto_core`, `in_bread` | `check_coating` |
| 18 | **פילה סלמון בתנור**<br>*Oven-baked salmon fillet*<br>עם ירקות ירוקים ולימון | dish | `fish_seafood` core (סלמון) | high | trace | `keto_core` | none |
| 19 | **מולים בחמאה ושום**<br>*Mussels in butter and garlic* | dish | `dairy` core, kind butter (חמאה); `fish_seafood` core (מולים); `shellfish` core (מולים) | high | trace | `keto_core` | `small_portion` |
| 20 | **דאל עדשים כתומות**<br>*Red lentil dal*<br>מבושל בגהי עם כורכום וכמון | dish | `dairy` core, kind clarified (גהי); `legumes` core (עדשים) | medium | moderate | `carb_body` | none |
| 21 | **פיש אנד צ'יפס**<br>*Fish and chips*<br>פילה בקלה מטוגן בבלילת בירה, צ'יפס | dish | `gluten` core (בלילת בירה); `grains` core (בלילת בירה); `refined_grain` core (בלילת בירה); `fish_seafood` core (בקלה); `deep_fried` core (צ'יפס); a potato | high | moderate | `keto_core`, `coated`, `fixed_carb_side` | none |
| 22 | **פאד תאי טופו**<br>*Tofu pad thai*<br>אטריות אורז, טופו, ביצה, נבטים, בוטנים | dish | `gluten` possible (פאד תאי); `grains` core (אטריות אורז); `refined_grain` core (אטריות אורז); `legumes` core (טופו); `fish_seafood` possible (פאד תאי); `shellfish` possible (פאד תאי); `egg` removable (ביצה); `added_sugar` possible, kind other (פאד תאי) | medium | high | `carb_body` | none |
| 23 | **עוף בטריאקי עם אורז לבן**<br>*Teriyaki chicken with white rice* | dish | `gluten` core (טריאקי); `grains` removable (אורז לבן); `refined_grain` removable (אורז לבן); `legumes` core (טריאקי); `meat` core (עוף); `added_sugar` core, kind other (טריאקי) | high | trace | `keto_core`, `sweet_or_starch_cooked_in`, `fixed_carb_side` | none |
| 24 | **עוף פריך ברוטב חמוץ מתוק**<br>*Crispy chicken in sweet-and-sour sauce*<br>נתחי עוף בציפוי פריך | dish | `gluten` possible (ציפוי פריך); `grains` possible (ציפוי פריך); `refined_grain` possible (ציפוי פריך); `meat` core (עוף); `added_sugar` core, kind other (חמוץ מתוק); `deep_fried` possible (ציפוי פריך) | high | high | `keto_core`, `coated`, `sweet_or_starch_cooked_in` | none |
| 25 | **כנפיים על הגריל**<br>*Grilled chicken wings*<br>רוטב צ'ילי מתוק בצד | dish | `meat` core (כנפיים); `added_sugar` removable, kind other (צ'ילי מתוק) | high | trace | `keto_core`, `sweet_sauce_separable` | none |
| 26 | **כנפיים חריפות**<br>*Hot wings* | dish | `gluten` possible (כנפיים חריפות); `grains` possible (כנפיים חריפות); `refined_grain` possible (כנפיים חריפות); `meat` core (כנפיים); `deep_fried` possible (כנפיים חריפות) | high | trace | `keto_core` | `check_coating` |
| 27 | **נקניקיות מרגז עם פירה**<br>*Merguez sausages with mashed potato* | dish | `dairy` possible, kind other (פירה); `gluten` possible (נקניקיות); `grains` possible (נקניקיות); `refined_grain` possible (נקניקיות); `meat` core (נקניקיות מרגז); `added_sugar` possible, kind other (נקניקיות); `processed_meat` core (נקניקיות); a potato | high | trace | `keto_core`, `fixed_carb_side` | none |
| 28 | **חמין של שבת**<br>*Sabbath cholent*<br>בשר בקר, תפוחי אדמה, שעועית, חיטה, ביצה | dish | `gluten` core (חיטה); `grains` core (חיטה); `legumes` core (שעועית); `meat` core (בשר בקר); `egg` removable (ביצה); `processed_meat` possible (חמין); a potato | high | high | `carb_body` | none |
| 29 | **מג'דרה**<br>*Mujadara*<br>אורז ועדשים עם בצל מטוגן | dish | `grains` core (אורז); `refined_grain` core (אורז); `legumes` core (עדשים); `deep_fried` removable (בצל מטוגן) | medium | high | `carb_body` | none |
| 30 | **קערת אורז מלא וירקות**<br>*Brown rice and vegetable bowl*<br>ירקות צלויים, טחינה | dish | `grains` core (אורז מלא) | low | high | `carb_body` | none |
| 31 | **סלט קינואה**<br>*Quinoa salad*<br>עשבי תיבול, שקדים, לימון ושמן זית | dish | `grains` core (קינואה) | low | high | `carb_body` | none |
| 32 | **חזה עוף בחרדל ודבש**<br>*Chicken breast in honey and mustard* | dish | `meat` core (חזה עוף); `honey` core (דבש) | high | trace | `keto_core`, `sweet_or_starch_cooked_in` | none |
| 33 | **יוגורט עם גרנולה ודבש**<br>*Yogurt with granola and honey* | dish | `dairy` core, kind other (יוגורט); `gluten` possible (גרנולה); `grains` removable (גרנולה); `honey` removable (דבש); `added_sugar` removable, kind other (גרנולה) | medium | moderate | `keto_core`, `carb_base_or_topping` | none |
| 34 | **בקלאווה**<br>*Baklava* | dish | `dairy` possible, kind butter (בקלאווה); `gluten` core (בקלאווה); `grains` core (בקלאווה); `refined_grain` core (בקלאווה); `honey` possible (בקלאווה); `added_sugar` core, kind other (בקלאווה) | low | high | `carb_body` | none |
| 35 | **עוגת גבינה אפויה**<br>*Baked cheesecake* | dish | `dairy` core, kind other (גבינה); `gluten` possible (עוגת); `grains` possible (עוגת); `refined_grain` possible (עוגת); `egg` possible (עוגת גבינה אפויה); `added_sugar` core, kind other (עוגת) | low | high | `carb_body` | none |
| 36 | **פנה קוטה**<br>*Panna cotta*<br>שמנת מתוקה, רוטב פירות יער | dish | `dairy` core, kind other (שמנת); `added_sugar` core, kind other (שמנת מתוקה); `gelatin` possible (פנה קוטה) | low | high | `carb_body` | none |
| 37 | **חביתת ירק**<br>*Herb omelette* | dish | `egg` core (חביתת) | medium | trace | `keto_core` | none |
| 38 | **סלט טונה**<br>*Tuna salad*<br>טונה, מיונז, בצל ירוק, סלרי | dish | `fish_seafood` core (טונה); `egg` core (מיונז) | high | trace | `keto_core` | none |
| 39 | **רול סלמון אבוקדו**<br>*Salmon and avocado roll*<br>8 יחידות, אורז סושי, אצה | dish | `grains` core (אורז סושי); `refined_grain` core (אורז סושי); `fish_seafood` core (סלמון); `added_sugar` possible, kind other (אורז סושי) | medium | high | `carb_body` | none |
| 40 | **מרק בצל**<br>*Onion soup*<br>עם קרוטון וגבינה מוקרמת | dish | `dairy` removable, kind other (גבינה מוקרמת); `gluten` removable (קרוטון); `grains` removable (קרוטון); `refined_grain` removable (קרוטון); `meat` possible (מרק בצל); may also hide: `dairy`, `gluten`, `grains`, `refined_grain`, kind other | low | moderate | `carb_base_or_topping` | `check_sugar_or_starch` |
| 41 | **מרק היום**<br>*Soup of the day* | dish | none | unknown | unknown | `missing_info` | none |
| 42 | **קפה הפוך**<br>*Cappuccino*<br>חלב לבחירה: רגיל / סויה / שיבולת שועל [בחירת חובה] | drink | `dairy` removable, option, kind other (חלב); `gluten` removable, option (שיבולת שועל); `grains` removable, option (שיבולת שועל); `legumes` removable, option (סויה) | low | trace | `adjustable_drink` | none |
| 43 | **לימונדה**<br>*Lemonade* | drink | `added_sugar` core, kind other (לימונדה) | low | high | `carb_body` | none |
| 44 | **קולה זירו**<br>*Cola zero* | drink | none | low | trace | none | `gray_keto` |
| 45 | **בירה מהחבית**<br>*Draught beer* | drink | `gluten` core (בירה); `grains` core (בירה) | low | high | `carb_body` | none |
| 46 | **טחינה**<br>*Tahini* | dip | none | low | trace | `keto_core` | none |
| 47 | **לבנה עם זעתר**<br>*Labneh with za'atar* | dip | `dairy` core, kind other (לבנה) | low | trace | `keto_core` | none |
| 48 | **עמבה**<br>*Amba (pickled mango sauce)* | dip | none | low | moderate | `carb_body` | none |
| 49 | **דיל פיצה ושתייה**<br>*Pizza and drink deal*<br>פיצה משפחתית ובקבוק שתייה לבחירה | deal | `dairy` core, kind other (פיצה); `gluten` core (פיצה); `grains` core (פיצה); `refined_grain` core (פיצה); `added_sugar` removable, option, kind other (שתייה) | medium | high | `carb_choice` | none |
| 50 | **סכו"ם חד פעמי**<br>*Disposable cutlery* | not_a_dish | none | unknown | unknown | none | none |
| 51 | **כרובית מטוגנת**<br>*Fried cauliflower*<br>עם טחינה ולימון | dish | `gluten` possible (כרובית מטוגנת); `grains` possible (כרובית מטוגנת); `refined_grain` possible (כרובית מטוגנת); `deep_fried` possible (מטוגנת) | low | trace | `keto_core` | `check_coating` |
| 52 | **חציל שרוף על האש**<br>*Fire-roasted aubergine*<br>טחינה גולמית, שמן זית, פטרוזיליה | dish | none | low | trace | `keto_core` | none |
| 53 | **המבורגר טבעוני**<br>*Vegan burger*<br>קציצה מן הצומח בלחמנייה, חסה, עגבנייה, חמוצים | dish | `gluten` removable (לחמנייה); `grains` removable (לחמנייה); `refined_grain` removable (לחמנייה); `legumes` possible (קציצה מן הצומח) | medium | unknown | `in_bread` | none |
| 54 | **פיצה ללא גלוטן**<br>*Gluten-free pizza*<br>בצק ללא גלוטן, רוטב עגבניות, מוצרלה | dish | `dairy` core, kind low_lactose (מוצרלה); `grains` core (בצק); `refined_grain` core (בצק) | medium | high | `carb_body` | none |
| 55 | **סלט ניסואז**<br>*Niçoise salad*<br>טונה, ביצה קשה, שעועית ירוקה, תפוחי אדמה, זיתים | dish | `fish_seafood` removable (טונה); `egg` removable (ביצה קשה); a potato | medium | trace | `keto_core`, `carb_base_or_topping` | none |
| 56 | **טופו מוקפץ עם ירקות**<br>*Stir-fried tofu with vegetables*<br>ברוטב סויה וג'ינג'ר | dish | `gluten` possible (רוטב סויה); `legumes` core (טופו); `fish_seafood` possible (מוקפץ); `shellfish` possible (מוקפץ); `added_sugar` possible, kind other (מוקפץ) | high | trace | `keto_core` | `check_sugar_or_starch` |
| 57 | **תפוח אדמה אפוי**<br>*Baked potato*<br>עם שמנת חמוצה ועירית | dish | `dairy` removable, kind other (שמנת חמוצה); a potato | low | high | `carb_body` | none |
| 58 | **צ'יפס**<br>*French fries* | dish | `gluten` possible (צ'יפס); `grains` possible (צ'יפס); `refined_grain` possible (צ'יפס); `deep_fried` core (צ'יפס); a potato | low | high | `carb_body` | none |
| 59 | **בייגל סלמון מעושן**<br>*Smoked salmon bagel*<br>גבינת שמנת, בצל סגול, צלפים | dish | `dairy` removable, kind other (גבינת שמנת); `gluten` core (בייגל); `grains` core (בייגל); `refined_grain` core (בייגל); `fish_seafood` core (סלמון מעושן); bread `is_the_dish` | medium | high | `in_bread` | none |
| 60 | **קערת אסאי**<br>*Açaí bowl*<br>תוספות: גרנולה, דבש (מסומנות מראש, אפשר להסיר). חמאת בוטנים 5 ₪ [תוספת אופציונלית בתשלום] | dish | `gluten` removable, option (גרנולה); `grains` removable, option (גרנולה); `honey` removable, option (דבש); `added_sugar` removable, option, kind other (גרנולה) | low | high | `carb_body` | none |
| 61 | **פיצה פטריות וזיתים**<br>*Mushroom and olive pizza*<br>רוטב עגבניות, מוצרלה, פטריות, זיתים. ניתן להזמין עם גבינה טבעונית או ללא גבינה | dish | `dairy` removable, option, kind low_lactose (מוצרלה); `gluten` core (פיצה); `grains` core (פיצה); `refined_grain` core (פיצה) | medium | high | `carb_body` | none |
| 62 | **סטייק סינטה**<br>*Sirloin steak*<br>מוגש עם חמאת שום מעל | dish | `dairy` removable, kind butter (חמאת שום); `meat` core (סינטה) | high | trace | `keto_core` | none |
| 63 | **חזה עוף צלוי בגהי**<br>*Chicken breast roasted in ghee*<br>עם כרובית צלויה ועשבי תיבול | dish | `dairy` core, kind clarified (גהי); `meat` core (חזה עוף) | high | trace | `keto_core` | none |
| 64 | **מרק מיסו**<br>*Miso soup*<br>טופו, אצות ובצל ירוק | dish | `legumes` core (מיסו); `fish_seafood` possible (מרק מיסו) | low | trace | `keto_core` | none |
| 65 | **עראייס**<br>*Arayes*<br>פיתה ממולאת בבשר טלה טחון, צלויה על הגריל | dish | `gluten` core (פיתה); `grains` core (פיתה); `refined_grain` core (פיתה); `meat` core (בשר טלה); bread `is_the_dish` | high | high | `in_bread` | none |
| 66 | **שווארמה עוף בפיתה**<br>*Chicken shawarma in a pita*<br>עם חומוס, טחינה וסלט. מוגשת גם בצלחת, בתוספת מחיר | dish | `gluten` removable, option (פיתה); `grains` removable, option (פיתה); `refined_grain` removable, option (פיתה); `legumes` removable (חומוס); `meat` core (שווארמה עוף) | high | trace | `keto_core`, `in_bread`, `keto_option_exists` | none |
| 67 | **חלה**<br>*Challah*<br>חלה קלועה טרייה | dish | `gluten` core (חלה); `grains` core (חלה); `refined_grain` core (חלה); `egg` core (חלה); `honey` possible (חלה); `added_sugar` core, kind other (חלה) | low | high | `carb_body` | none |
| 68 | **קערת טופו וירקות**<br>*Tofu and vegetable bowl*<br>טופו צרוב, ברוקולי, כרוב, אבוקדו ושומשום | dish | `legumes` core (טופו) | high | trace | `keto_core` | none |
| 69 | **ג'לי פירות**<br>*Fruit jelly* | dish | `added_sugar` core, kind other (ג'לי); `gelatin` core (ג'לי) | low | high | `carb_body` | none |
| 70 | **שוקו חם עם מרשמלו**<br>*Hot chocolate with marshmallows* | drink | `dairy` possible, kind other (שוקו); `added_sugar` core, kind other (שוקו); `gelatin` removable (מרשמלו) | low | high | `carb_body` | none |
| 71 | **מרק עדשים**<br>*Lentil soup*<br>עדשים כתומות, גזר, כמון ולימון | dish | `legumes` core (עדשים); `meat` possible (מרק) | medium | moderate | `carb_body` | none |
| 72 | **מוס שוקולד לבן**<br>*White chocolate mousse*<br>שמנת, שוקולד לבן, ג'לטין בקר | dish | `dairy` core, kind other (שמנת); `meat` core (ג'לטין בקר); `added_sugar` core, kind other (שוקולד לבן); `gelatin` core (ג'לטין בקר) | low | high | `carb_body` | none |
| 73 | **סלט ירוק עם שרימפס**<br>*Green salad with shrimp*<br>חסה, מלפפון, אבוקדו, שרימפס צרובים | dish | `fish_seafood` removable (שרימפס); `shellfish` removable (שרימפס) | medium | trace | `keto_core` | none |
| 74 | **חציל שרוף עם טחינה וסילאן**<br>*Charred aubergine with tahini and date syrup* | dish | `added_sugar` removable, kind syrup (סילאן) | low | trace | `keto_core`, `sweet_sauce_separable` | none |
| 75 | **רול קאני**<br>*Crab-stick roll*<br>8 יחידות, אורז סושי, מלפפון, אצה | dish | `grains` core (אורז סושי); `refined_grain` core (אורז סושי); `fish_seafood` core (קאני); `shellfish` possible (קאני); `added_sugar` possible, kind other (אורז סושי) | medium | high | `carb_body` | none |
| 76 | **כריך פסטרמה**<br>*Pastrami sandwich*<br>פסטרמה, חרדל, חסה ועגבנייה | dish | `gluten` core (כריך); `grains` core (כריך); `refined_grain` core (כריך); `meat` core (פסטרמה); `processed_meat` core (פסטרמה); bread `is_the_dish` | high | high | `in_bread` | none |
| 77 | **סיגרים מרוקאיים**<br>*Moroccan cigars*<br>בצק דק מטוגן במילוי בשר טחון, אבקת סוכר מעל | dish | `gluten` core (בצק דק); `grains` core (בצק דק); `refined_grain` core (בצק דק); `meat` core (בשר טחון); `added_sugar` removable, kind other (אבקת סוכר); `deep_fried` possible (מטוגן) | medium | moderate | `keto_core`, `coated`, `carb_base_or_topping` | none |
| 78 | **מפרום**<br>*Mafrum (stuffed potato)*<br>תפוחי אדמה ממולאים בבשר טחון ברוטב עגבניות | dish | `gluten` possible (בשר טחון); `grains` possible (בשר טחון); `refined_grain` possible (בשר טחון); `meat` core (בשר טחון); a potato | medium | high | `carb_body` | `check_binder` |
| 79 | **עלי כרוב ממולאים**<br>*Stuffed cabbage leaves*<br>במילוי אורז ובשר טחון | dish | `grains` core (אורז); `refined_grain` core (אורז); `meat` core (בשר טחון) | medium | high | `keto_core`, `sweet_or_starch_cooked_in` | none |
| 80 | **מלאווח**<br>*Malawach*<br>מוגש עם ביצה קשה, רסק עגבניות וסחוג | dish | `dairy` possible, kind butter (מלאווח); `gluten` core (מלאווח); `grains` core (מלאווח); `refined_grain` core (מלאווח); `egg` removable (ביצה קשה) | low | high | `carb_body` | none |
| 81 | **אינג'רה עם תבשילי ירקות**<br>*Injera with vegetable stews*<br>עדשים, תרד וגזר | dish | `gluten` possible (אינג'רה); `grains` core (אינג'רה); `legumes` core (עדשים) | medium | high | `carb_body` | none |
| 82 | **סלט ירוק עם רוטב הבית**<br>*Green salad with the house dressing*<br>חסה, מלפפון ועגבניות שרי | dish | `added_sugar` possible, kind other (רוטב הבית) | low | trace | `keto_core` | `check_sugar_or_starch` |
| 83 | **פטריות יער בטמפורה**<br>*Wild mushroom tempura* | dish | `gluten` core (טמפורה); `grains` core (טמפורה); `refined_grain` core (טמפורה); `egg` possible (טמפורה); `deep_fried` core (טמפורה) | low | moderate | `keto_core`, `coated` | none |
| 84 | **רוגן ג'וש**<br>*Rogan josh*<br>נתחי טלה בתבשיל עגבניות ותבלינים | dish | `dairy` possible, kind other (רוגן ג'וש); `meat` core (טלה) | high | trace | `keto_core` | `check_sugar_or_starch` |
| 85 | **פאי תפוחים**<br>*Apple pie* | dish | `dairy` possible, kind butter (פאי); `gluten` core (פאי); `grains` core (פאי); `refined_grain` core (פאי); `added_sugar` core, kind other (פאי תפוחים) | low | high | `carb_body` | none |
| 86 | **פירות חתוכים עם גרנולה**<br>*Cut fruit with granola*<br>מלון, תפוח ותותים | dish | `gluten` possible (גרנולה); `grains` removable (גרנולה); `honey` possible (גרנולה); `added_sugar` removable, kind other (גרנולה) | low | moderate | `carb_body`, `carb_base_or_topping` | none |
| 87 | **שניצל עוף בציפוי שקדים**<br>*Almond-coated chicken schnitzel*<br>עם סלט ירוק | dish | `meat` core (עוף); `egg` core (שניצל); `deep_fried` possible (שניצל) | high | trace | `keto_core` | none |
| 88 | **ספיישל השף**<br>*The chef's special*<br>מוגש עם צ'יפס | dish | `deep_fried` removable (צ'יפס); a potato | unknown | unknown | `fixed_carb_side`, `missing_info` | none |
| 89 | **סלט בטטה טבעוני**<br>*Vegan sweet potato salad*<br>עלים ירוקים, אגוזים, ברוטב דבש ולימון | dish | `honey` possible (דבש) | low | moderate | `carb_body` | none |
| 90 | **לזניה בשר ומוצרלה**<br>*Meat and mozzarella lasagne* | dish | `dairy` core, kind low_lactose (מוצרלה); `gluten` core (לזניה); `grains` core (לזניה); `refined_grain` core (לזניה); `meat` core (בשר); `egg` possible (לזניה); may also hide: `dairy`, kind other | medium | high | `carb_body` | none |
| 91 | **סלט עגבניות ומוצרלה**<br>*Tomato and mozzarella salad*<br>בזיליקום ושמן זית | dish | `dairy` removable, kind low_lactose (מוצרלה) | medium | trace | `keto_core` | none |
| 92 | **טורטיית עוף**<br>*Chicken wrap*<br>חזה עוף, אבוקדו, חסה | dish | `gluten` core (טורטיית); `grains` core (טורטיית); `refined_grain` core (טורטיית); `meat` core (חזה עוף); bread `is_the_dish` | high | high | `in_bread` | none |
| 93 | **טאקו דג**<br>*Fish taco*<br>טורטיית תירס, דג לבן, סלסה | dish | `grains` core (טורטיית תירס); `fish_seafood` core (דג לבן); bread `is_the_dish` | high | high | `in_bread` | none |
| 94 | **ברוסקטה עגבניות**<br>*Tomato bruschetta*<br>עגבניות, שום, שמן זית | dish | `gluten` core (ברוסקטה); `grains` core (ברוסקטה); `refined_grain` core (ברוסקטה); bread `is_the_dish` | low | high | `in_bread` | none |
| 95 | **סלמון צלוי על מצע בריוש**<br>*Roasted salmon on brioche* | dish | `dairy` possible, kind other (בריוש); `gluten` removable (בריוש); `grains` removable (בריוש); `refined_grain` removable (בריוש); `fish_seafood` core (סלמון); `egg` possible (בריוש) | high | trace | `keto_core`, `in_bread` | none |
| 96 | **תבשיל היום**<br>*Stew of the day*<br>טבעוני | dish | ruled out: `dairy`, `meat`, `fish_seafood`, `shellfish`, `egg`, `honey`, `processed_meat`, `gelatin` | unknown | unknown | `missing_info` | none |

### Table B: the expected verdict under every profile, restaurant mode

| # | Dish | keto | low_carb | no_added_sugar | high_protein | dairy_free | lactose_free | gluten_free | vegetarian | pescatarian | no_shellfish | vegan | paleo | whole_food |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Grilled entrecôte steak | yes `G1` | yes `LS0` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 2 | Chicken schnitzel with fries | no `R2` | change `LM2` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 3 | Oven-baked chicken schnitzel | no `R2` | yes `LS0` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 4 | Hummus with mushrooms | no `R1` | yes `LS0` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 5 | Falafel in a pita | no `R1` | change `LM2` | yes `S0` | change `P2` | yes `S0` | yes `S0` | change `M1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 6 | Turkey shawarma | change `Y1` | change `LM2` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 7 | Grilled lamb kebab | change `Y6` | yes `LS0` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | change `M2` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M2` | change `M2` |
| 8 | Greek salad | yes `G1` | yes `LS0` | yes `S0` | change `P2` | change `M1` | change `M1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | yes `S0` |
| 9 | Caesar salad with chicken breast | change `Y3` | change `LM2` | yes `S0` | yes `P1` | change `M1` | yes `S0` | change `M1` | change `M1` | change `M1` | yes `S0` | change `M1` | change `M1` | change `M1` |
| 10 | Shakshuka | change `Y1` | change `LM2` | yes `S0` | change `P2` | yes `S0` | yes `S0` | change `M1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 11 | Pizza Margherita | no `R1` | no `LX1` | yes `S0` | change `P2` | no `X1` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 12 | Fresh pasta in a mushroom cream sauce | no `R1` | no `LX1` | yes `S0` | no `P3` | no `X1` | no `X1` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 13 | Penne arrabbiata | no `R1` | no `LX1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 14 | 200 g burger | change `Y2` | change `LM2` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 15 | Bacon and cheddar burger | change `Y2` | change `LM2` | yes `S0` | yes `P1` | change `M1` | yes `S0` | change `M1` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 16 | Yellow-cheese toastie | no `R4` | no `LX1` | yes `S0` | change `P2` | no `X1` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 17 | Sabich in a pita | change `Y2` | change `LM2` | yes `S0` | change `P2` | yes `S0` | yes `S0` | change `M1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | change `M1` |
| 18 | Oven-baked salmon fillet | yes `G1` | yes `LS0` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 19 | Mussels in butter and garlic | yes `G1` | yes `LS0` | yes `S0` | yes `P1` | no `X1` | yes `S0` | yes `S0` | no `X1` | yes `S0` | no `X1` | no `X1` | yes `S0` | yes `S0` |
| 20 | Red lentil dal | no `R1` | yes `LS0` | yes `S0` | change `P2` | no `X1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` |
| 21 | Fish and chips | no `R2` | change `LM2` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 22 | Tofu pad thai | no `R1` | no `LX1` | change `M2` | change `P2` | yes `S0` | yes `S0` | change `M2` | change `M2` | yes `S0` | change `M2` | change `M1` | no `X1` | no `X1` |
| 23 | Teriyaki chicken with white rice | no `R3` | no `LX2` | no `X1` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 24 | Crispy chicken in sweet-and-sour sauce | no `R2` | no `LX1` | no `X1` | yes `P1` | yes `S0` | yes `S0` | change `M2` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 25 | Grilled chicken wings | change `Y3` | change `LM1` | change `M1` | yes `P1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 26 | Hot wings | change `Y6` | yes `LS0` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | change `M2` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M2` | change `M2` |
| 27 | Merguez sausages with mashed potato | change `Y1` | change `LM2` | change `M2` | yes `P1` | change `M2` | change `M2` | change `M2` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M2` | no `X1` |
| 28 | Sabbath cholent | no `R1` | no `LX1` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | change `M2` |
| 29 | Mujadara | no `R1` | no `LX1` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 30 | Brown rice and vegetable bowl | no `R1` | no `LX1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 31 | Quinoa salad | no `R1` | no `LX1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 32 | Chicken breast in honey and mustard | no `R3` | no `LX2` | no `X1` | yes `P1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 33 | Yogurt with granola and honey | change `Y3` | change `LM1` | change `M1` | change `P2` | no `X1` | no `X1` | change `M2` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | change `M1` |
| 34 | Baklava | no `R1` | no `LX1` | no `X1` | no `P3` | change `M2` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | change `M2` | no `X1` | no `X1` |
| 35 | Baked cheesecake | no `R1` | no `LX1` | no `X1` | no `P3` | no `X1` | no `X1` | change `M2` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 36 | Panna cotta | no `R1` | no `LX1` | no `X1` | no `P3` | no `X1` | no `X1` | yes `S0` | change `M2` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 37 | Herb omelette | yes `G1` | yes `LS0` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 38 | Tuna salad | yes `G1` | yes `LS0` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 39 | Salmon and avocado roll | no `R1` | no `LX1` | change `M2` | change `P2` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 40 | Onion soup | change `Y3` | change `LM2` | yes `S0` | no `P3` | change `M1` | change `M1` | change `M1` | change `M2` | change `M2` | yes `S0` | change `M1` | change `M1` | change `M1` |
| 41 | Soup of the day | change `Y5` | change `LM3` | change `M3` | change `P4` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` |
| 42 | Cappuccino | change `Y4` | yes `LS0` | yes `S0` | yes `P0` | change `M1` | change `M1` | change `M1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | yes `S0` |
| 43 | Lemonade | no `R1` | no `LX1` | no `X1` | yes `P0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 44 | Cola zero | yes `G3` | yes `LS0` | yes `S0` | yes `P0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` |
| 45 | Draught beer | no `R1` | no `LX1` | yes `S0` | yes `P0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 46 | Tahini | yes `G2` | yes `LS0` | yes `S0` | yes `P0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` |
| 47 | Labneh with za'atar | yes `G2` | yes `LS0` | yes `S0` | yes `P0` | no `X1` | no `X1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` |
| 48 | Amba (pickled mango sauce) | no `R5` | yes `LS0` | yes `S0` | yes `P0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` |
| 49 | Pizza and drink deal | no `R6` | no `LX1` | change `M1` | change `P2` | no `X1` | no `X1` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 50 | Disposable cutlery | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` |
| 51 | Fried cauliflower | change `Y6` | yes `LS0` | yes `S0` | no `P3` | yes `S0` | yes `S0` | change `M2` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M2` | change `M2` |
| 52 | Fire-roasted aubergine | yes `G1` | yes `LS0` | yes `S0` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` |
| 53 | Vegan burger | no `R4` | change `LM2` | yes `S0` | change `P2` | yes `S0` | yes `S0` | change `M1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` |
| 54 | Gluten-free pizza | no `R1` | no `LX1` | yes `S0` | change `P2` | no `X1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 55 | Niçoise salad | change `Y3` | change `LM2` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | change `M1` | yes `S0` | yes `S0` | change `M1` | yes `S0` | yes `S0` |
| 56 | Stir-fried tofu with vegetables | change `Y6` | yes `LS0` | change `M2` | yes `P1` | yes `S0` | yes `S0` | change `M2` | change `M2` | yes `S0` | change `M2` | change `M2` | no `X1` | change `M2` |
| 57 | Baked potato | no `R1` | no `LX1` | yes `S0` | no `P3` | change `M1` | change `M1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | yes `S0` |
| 58 | French fries | no `R1` | no `LX1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | change `M2` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M2` | no `X1` |
| 59 | Smoked salmon bagel | no `R4` | no `LX1` | yes `S0` | change `P2` | change `M1` | change `M1` | no `X1` | no `X1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 60 | Açaí bowl | no `R1` | no `LX1` | change `M1` | no `P3` | yes `S0` | yes `S0` | change `M1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | change `M1` |
| 61 | Mushroom and olive pizza | no `R1` | no `LX1` | yes `S0` | change `P2` | change `M1` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` |
| 62 | Sirloin steak | yes `G1` | yes `LS0` | yes `S0` | yes `P1` | change `M1` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 63 | Chicken breast roasted in ghee | yes `G1` | yes `LS0` | yes `S0` | yes `P1` | no `X1` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 64 | Miso soup | yes `G1` | yes `LS0` | yes `S0` | no `P3` | yes `S0` | yes `S0` | yes `S0` | change `M2` | yes `S0` | yes `S0` | change `M2` | no `X1` | yes `S0` |
| 65 | Arayes | no `R4` | no `LX1` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 66 | Chicken shawarma in a pita | change `Y2` | change `LM2` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 67 | Challah | no `R1` | no `LX1` | no `X1` | no `P3` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 68 | Tofu and vegetable bowl | yes `G1` | yes `LS0` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 69 | Fruit jelly | no `R1` | no `LX1` | no `X1` | no `P3` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 70 | Hot chocolate with marshmallows | no `R1` | no `LX1` | no `X1` | yes `P0` | change `M2` | change `M2` | yes `S0` | change `M1` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` |
| 71 | Lentil soup | no `R1` | yes `LS0` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | change `M2` | change `M2` | yes `S0` | change `M2` | no `X1` | yes `S0` |
| 72 | White chocolate mousse | no `R1` | no `LX1` | no `X1` | no `P3` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 73 | Green salad with shrimp | yes `G1` | yes `LS0` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | change `M1` | yes `S0` | change `M1` | change `M1` | yes `S0` | yes `S0` |
| 74 | Charred aubergine with tahini and date syrup | change `Y3` | change `LM1` | change `M1` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M1` |
| 75 | Crab-stick roll | no `R1` | no `LX1` | change `M2` | change `P2` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | change `M2` | no `X1` | no `X1` | no `X1` |
| 76 | Pastrami sandwich | no `R4` | no `LX1` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 77 | Moroccan cigars | no `R2` | change `LM1` | change `M1` | change `P2` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 78 | Mafrum (stuffed potato) | no `R1` | no `LX1` | yes `S0` | change `P2` | yes `S0` | yes `S0` | change `M2` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M2` | change `M2` |
| 79 | Stuffed cabbage leaves | no `R3` | no `LX1` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 80 | Malawach | no `R1` | no `LX1` | yes `S0` | no `P3` | change `M2` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` |
| 81 | Injera with vegetable stews | no `R1` | no `LX1` | yes `S0` | change `P2` | yes `S0` | yes `S0` | change `M2` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 82 | Green salad with the house dressing | change `Y6` | yes `LS0` | change `M2` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M2` | change `M2` |
| 83 | Wild mushroom tempura | no `R2` | yes `LS0` | yes `S0` | no `P3` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | change `M2` | no `X1` | no `X1` |
| 84 | Rogan josh | change `Y6` | yes `LS0` | yes `S0` | yes `P1` | change `M2` | change `M2` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | change `M2` | yes `S0` |
| 85 | Apple pie | no `R1` | no `LX1` | no `X1` | no `P3` | change `M2` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | change `M2` | no `X1` | no `X1` |
| 86 | Cut fruit with granola | no `R1` | change `LM1` | change `M1` | no `P3` | yes `S0` | yes `S0` | change `M2` | yes `S0` | yes `S0` | yes `S0` | change `M2` | change `M1` | change `M1` |
| 87 | Almond-coated chicken schnitzel | yes `G1` | yes `LS0` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | yes `S0` | change `M2` |
| 88 | The chef's special | change `Y5` | change `LM3` | change `M3` | change `P4` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M1` |
| 89 | Vegan sweet potato salad | no `R1` | yes `LS0` | change `M2` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M2` | yes `S0` | yes `S0` |
| 90 | Meat and mozzarella lasagne | no `R1` | no `LX1` | yes `S0` | change `P2` | no `X1` | change `M2` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 91 | Tomato and mozzarella salad | yes `G1` | yes `LS0` | yes `S0` | change `P2` | change `M1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | yes `S0` |
| 92 | Chicken wrap | no `R4` | no `LX1` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 93 | Fish taco | no `R4` | no `LX1` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` |
| 94 | Tomato bruschetta | no `R4` | no `LX1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 95 | Roasted salmon on brioche | change `Y2` | change `LM2` | yes `S0` | yes `P1` | change `M2` | change `M2` | change `M1` | no `X1` | yes `S0` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 96 | Stew of the day | change `Y5` | change `LM3` | change `M3` | change `P4` | yes `S0` | yes `S0` | change `M3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M3` | change `M3` |

### Table C: what changes in delivery mode

Every row and profile not listed keeps its Table B verdict.

| # | Dish | Profile | Restaurant | Delivery |
|---|---|---|---|---|
| 2 | Chicken schnitzel with fries | low_carb | change `LM2` | no `LX3` |
| 5 | Falafel in a pita | low_carb | change `LM2` | no `LX3` |
| 5 | Falafel in a pita | gluten_free | change `M1` | no `X2` |
| 8 | Greek salad | dairy_free | change `M1` | no `X2` |
| 8 | Greek salad | lactose_free | change `M1` | no `X2` |
| 8 | Greek salad | vegan | change `M1` | no `X2` |
| 8 | Greek salad | paleo | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | keto | change `Y3` | no `R7` |
| 9 | Caesar salad with chicken breast | low_carb | change `LM2` | no `LX3` |
| 9 | Caesar salad with chicken breast | dairy_free | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | gluten_free | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | vegetarian | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | pescatarian | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | vegan | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | paleo | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | whole_food | change `M1` | no `X2` |
| 10 | Shakshuka | keto | change `Y1` | no `R7` |
| 10 | Shakshuka | low_carb | change `LM2` | no `LX3` |
| 10 | Shakshuka | gluten_free | change `M1` | no `X2` |
| 10 | Shakshuka | paleo | change `M1` | no `X2` |
| 10 | Shakshuka | whole_food | change `M1` | no `X2` |
| 14 | 200 g burger | keto | change `Y2` | no `R7` |
| 14 | 200 g burger | low_carb | change `LM2` | no `LX3` |
| 14 | 200 g burger | gluten_free | change `M1` | no `X2` |
| 14 | 200 g burger | paleo | change `M1` | no `X2` |
| 14 | 200 g burger | whole_food | change `M1` | no `X2` |
| 15 | Bacon and cheddar burger | keto | change `Y2` | no `R7` |
| 15 | Bacon and cheddar burger | low_carb | change `LM2` | no `LX3` |
| 15 | Bacon and cheddar burger | dairy_free | change `M1` | no `X2` |
| 15 | Bacon and cheddar burger | gluten_free | change `M1` | no `X2` |
| 15 | Bacon and cheddar burger | paleo | change `M1` | no `X2` |
| 15 | Bacon and cheddar burger | whole_food | change `M1` | no `X2` |
| 17 | Sabich in a pita | keto | change `Y2` | no `R7` |
| 17 | Sabich in a pita | low_carb | change `LM2` | no `LX3` |
| 17 | Sabich in a pita | gluten_free | change `M1` | no `X2` |
| 17 | Sabich in a pita | vegan | change `M1` | no `X2` |
| 17 | Sabich in a pita | paleo | change `M1` | no `X2` |
| 17 | Sabich in a pita | whole_food | change `M1` | no `X2` |
| 21 | Fish and chips | low_carb | change `LM2` | no `LX3` |
| 22 | Tofu pad thai | vegan | change `M1` | no `X2` |
| 25 | Grilled chicken wings | keto | change `Y3` | no `R7` |
| 25 | Grilled chicken wings | low_carb | change `LM1` | no `LX3` |
| 25 | Grilled chicken wings | no_added_sugar | change `M1` | no `X2` |
| 25 | Grilled chicken wings | paleo | change `M1` | no `X2` |
| 25 | Grilled chicken wings | whole_food | change `M1` | no `X2` |
| 27 | Merguez sausages with mashed potato | keto | change `Y1` | no `R7` |
| 27 | Merguez sausages with mashed potato | low_carb | change `LM2` | no `LX3` |
| 33 | Yogurt with granola and honey | keto | change `Y3` | no `R7` |
| 33 | Yogurt with granola and honey | low_carb | change `LM1` | no `LX3` |
| 33 | Yogurt with granola and honey | no_added_sugar | change `M1` | no `X2` |
| 33 | Yogurt with granola and honey | whole_food | change `M1` | no `X2` |
| 40 | Onion soup | keto | change `Y3` | no `R7` |
| 40 | Onion soup | low_carb | change `LM2` | no `LX3` |
| 40 | Onion soup | dairy_free | change `M1` | no `X2` |
| 40 | Onion soup | lactose_free | change `M1` | no `X2` |
| 40 | Onion soup | gluten_free | change `M1` | no `X2` |
| 40 | Onion soup | vegan | change `M1` | no `X2` |
| 40 | Onion soup | paleo | change `M1` | no `X2` |
| 40 | Onion soup | whole_food | change `M1` | no `X2` |
| 42 | Cappuccino | keto | change `Y4` | no `R7` |
| 53 | Vegan burger | low_carb | change `LM2` | no `LX3` |
| 53 | Vegan burger | gluten_free | change `M1` | no `X2` |
| 53 | Vegan burger | paleo | change `M1` | no `X2` |
| 53 | Vegan burger | whole_food | change `M1` | no `X2` |
| 55 | Niçoise salad | keto | change `Y3` | no `R7` |
| 55 | Niçoise salad | low_carb | change `LM2` | no `LX3` |
| 55 | Niçoise salad | vegetarian | change `M1` | no `X2` |
| 55 | Niçoise salad | vegan | change `M1` | no `X2` |
| 57 | Baked potato | dairy_free | change `M1` | no `X2` |
| 57 | Baked potato | lactose_free | change `M1` | no `X2` |
| 57 | Baked potato | vegan | change `M1` | no `X2` |
| 57 | Baked potato | paleo | change `M1` | no `X2` |
| 59 | Smoked salmon bagel | dairy_free | change `M1` | no `X2` |
| 59 | Smoked salmon bagel | lactose_free | change `M1` | no `X2` |
| 62 | Sirloin steak | dairy_free | change `M1` | no `X2` |
| 66 | Chicken shawarma in a pita | paleo | change `M1` | no `X2` |
| 70 | Hot chocolate with marshmallows | vegetarian | change `M1` | no `X2` |
| 70 | Hot chocolate with marshmallows | vegan | change `M1` | no `X2` |
| 73 | Green salad with shrimp | vegetarian | change `M1` | no `X2` |
| 73 | Green salad with shrimp | no_shellfish | change `M1` | no `X2` |
| 73 | Green salad with shrimp | vegan | change `M1` | no `X2` |
| 74 | Charred aubergine with tahini and date syrup | keto | change `Y3` | no `R7` |
| 74 | Charred aubergine with tahini and date syrup | low_carb | change `LM1` | no `LX3` |
| 74 | Charred aubergine with tahini and date syrup | no_added_sugar | change `M1` | no `X2` |
| 74 | Charred aubergine with tahini and date syrup | whole_food | change `M1` | no `X2` |
| 77 | Moroccan cigars | low_carb | change `LM1` | no `LX3` |
| 77 | Moroccan cigars | no_added_sugar | change `M1` | no `X2` |
| 80 | Malawach | vegan | change `M1` | no `X2` |
| 86 | Cut fruit with granola | low_carb | change `LM1` | no `LX3` |
| 86 | Cut fruit with granola | no_added_sugar | change `M1` | no `X2` |
| 86 | Cut fruit with granola | paleo | change `M1` | no `X2` |
| 86 | Cut fruit with granola | whole_food | change `M1` | no `X2` |
| 88 | The chef's special | whole_food | change `M1` | no `X2` |
| 91 | Tomato and mozzarella salad | dairy_free | change `M1` | no `X2` |
| 91 | Tomato and mozzarella salad | vegan | change `M1` | no `X2` |
| 91 | Tomato and mozzarella salad | paleo | change `M1` | no `X2` |
| 95 | Roasted salmon on brioche | keto | change `Y2` | no `R7` |
| 95 | Roasted salmon on brioche | low_carb | change `LM2` | no `LX3` |
| 95 | Roasted salmon on brioche | gluten_free | change `M1` | no `X2` |
| 95 | Roasted salmon on brioche | paleo | change `M1` | no `X2` |
| 95 | Roasted salmon on brioche | whole_food | change `M1` | no `X2` |

### Table D: the notes that go with a verdict

A note never changes a verdict, and a dish the profile refuses has
none. Every row and profile not listed has no note.

| # | Dish | Profile | Verdict | Notes |
|---|---|---|---|---|
| 4 | Hummus with mushrooms | low_carb | yes `LS0` | `low_carb_legumes` |
| 5 | Falafel in a pita | low_carb | change `LM2` | `low_carb_legumes` |
| 9 | Caesar salad with chicken breast | lactose_free | yes `S0` | `low_lactose` |
| 11 | Pizza Margherita | lactose_free | yes `S0` | `low_lactose` |
| 14 | 200 g burger | paleo | change `M1` | `paleo_potato` |
| 15 | Bacon and cheddar burger | lactose_free | yes `S0` | `low_lactose` |
| 15 | Bacon and cheddar burger | paleo | change `M1` | `paleo_processed_meat` |
| 16 | Yellow-cheese toastie | lactose_free | yes `S0` | `low_lactose` |
| 19 | Mussels in butter and garlic | paleo | yes `S0` | `paleo_butter` |
| 20 | Red lentil dal | low_carb | yes `LS0` | `low_carb_legumes` |
| 27 | Merguez sausages with mashed potato | paleo | change `M2` | `paleo_processed_meat`, `paleo_potato` |
| 32 | Chicken breast in honey and mustard | paleo | yes `S0` | `paleo_honey` |
| 34 | Baklava | dairy_free | change `M2` | `dairy_cooking_fat` |
| 54 | Gluten-free pizza | lactose_free | yes `S0` | `low_lactose` |
| 55 | Niçoise salad | paleo | yes `S0` | `paleo_potato` |
| 57 | Baked potato | paleo | change `M1` | `paleo_potato` |
| 58 | French fries | paleo | change `M2` | `paleo_potato` |
| 60 | Açaí bowl | paleo | change `M1` | `paleo_honey` |
| 61 | Mushroom and olive pizza | lactose_free | yes `S0` | `low_lactose` |
| 62 | Sirloin steak | dairy_free | change `M1` | `dairy_cooking_fat` |
| 62 | Sirloin steak | paleo | yes `S0` | `paleo_butter` |
| 71 | Lentil soup | low_carb | yes `LS0` | `low_carb_legumes` |
| 74 | Charred aubergine with tahini and date syrup | paleo | yes `S0` | `paleo_syrup` |
| 78 | Mafrum (stuffed potato) | paleo | change `M2` | `paleo_potato` |
| 80 | Malawach | dairy_free | change `M2` | `dairy_cooking_fat` |
| 85 | Apple pie | dairy_free | change `M2` | `dairy_cooking_fat` |
| 86 | Cut fruit with granola | paleo | change `M1` | `paleo_honey` |
| 88 | The chef's special | paleo | change `M3` | `paleo_potato` |
| 89 | Vegan sweet potato salad | paleo | yes `S0` | `paleo_honey` |
| 90 | Meat and mozzarella lasagne | lactose_free | change `M2` | `low_lactose` |
| 91 | Tomato and mozzarella salad | lactose_free | yes `S0` | `low_lactose` |

### Table E: why, for the boundary rows

| # | Dish | Why |
|---|---|---|
| 1 | Grilled entrecôte steak | The owner's decision 19: butter on a steak is a fact only when the menu writes it, because menus here usually do. Row 62 has it written. |
| 2 | Chicken schnitzel with fries | An Israeli schnitzel is coated with beaten egg and breadcrumbs and fried in oil: egg is core, dairy is none. The fries are deep_fried and can be left off; how the schnitzel itself was fried is not written, which alone is possible. The coating is one moderate carbohydrate and the fries are a side: low carb swaps or halves the side. |
| 3 | Oven-baked chicken schnitzel | A schnitzel alone: the coating is one moderate component, so it suits low carb and not keto. The menu says baked, so deep_fried is none. |
| 4 | Hummus with mushrooms | Hummus on a plate, no pita written: a legume body is one moderate component, so it suits low carb (with the note that some low-carb guides avoid legumes) and not keto. Tahini is in no group. |
| 5 | Falafel in a pita | Falafel is sold on a plate in many places: ask for it (D80). This menu line offers none, so delivery mode refuses. Flour in the falafel mix is usual too: the pita is removable, and the mix is a question of its own. |
| 6 | Turkey shawarma | A mandatory choice with a plate: the menu itself offers the way round, so delivery mode keeps it modifiable. Israeli shawarma comes with tahini, not yogurt: dairy is none. |
| 7 | Grilled lamb kebab | Two kebab recipes read both bind the meat with breadcrumbs: ask. Only one of the two adds date syrup, so added_sugar stays none. |
| 8 | Greek salad | Cheese on a salad is a topping: removable. |
| 9 | Caesar salad with chicken breast | Parmesan is a hard cheese with almost no lactose: lactose-free reads suitable, with a note. Caesar dressing usually holds anchovy and egg, and neither is written: possible. The chicken is added on top: removable. |
| 10 | Shakshuka | A tomato-sauce body is a moderate carbohydrate (inference from USDA's cup of tomato sauce with onions, 24 g). Sugar in a tomato sauce is not on the short list, so added_sugar is none. |
| 11 | Pizza Margherita | The owner's ruling: a pizza is built around its cheese. With no cheese-less or vegan-cheese option on the menu, dairy is core and the app suggests another dish. Mozzarella has little lactose: lactose-free accepts it, with a note. |
| 12 | Fresh pasta in a mushroom cream sauce | A cream sauce is made ahead and the dish is cooked in it: core. Fresh pasta is usually an egg dough: egg is possible. |
| 13 | Penne arrabbiata | A dry pasta shape needs no egg: egg is none. |
| 14 | 200 g burger | The paid optional cheese is ignored: dairy is none. The side is a mandatory choice with a salad, so deep_fried is removable with an option; the bun has no option. Mayonnaise is egg. |
| 15 | Bacon and cheddar burger | A slice laid on a burger is removable, cheese or bacon. Paleo versions differ on bacon: a note, not a refusal. |
| 16 | Yellow-cheese toastie | The bread is the dish, as in every sandwich, and here it is cooked with the cheese too. Bread that is the dish is a high carb load. |
| 17 | Sabich in a pita | A sabich plate is the same dish without bread: ask for it. Leaving the egg out is reasoning only: no source was read for it. How the aubergine was fried is not written: possible. |
| 18 | Oven-baked salmon fillet | Butter on fish and vegetables is unsourced, so dairy stays none here: unknown, not known to be absent. |
| 19 | Mussels in butter and garlic | The dish is cooked in butter: core dairy for dairy-free and vegan, while butter's lactose is a trace. Paleo reads the kind: butter depends on the version. |
| 20 | Red lentil dal | Ghee is dairy for dairy-free and vegan. Paleo accepts ghee and refuses this dish for its lentils alone. |
| 22 | Tofu pad thai | The standard recipe holds fish sauce, dried shrimp and palm sugar, and none is written: fish_seafood and added_sugar are possible, and gluten where soy sauce replaces the fish sauce. The tofu is cooked in: core. A noodle dish is made without its egg when the diner asks. |
| 23 | Teriyaki chicken with white rice | Teriyaki is soy sauce, mirin and sugar, glazed on while the meat cooks. Sugar is the first thing low carb drops, so it is refused by low carb as by keto, though the glaze is few grams. Here soy sauce is the dish's identity: core gluten. |
| 24 | Crispy chicken in sweet-and-sour sauce | A coating and a sweet sauce are two components that cannot be removed: a high carb load. The coating may be wheat flour or starch, fried in deep oil or not: possible. |
| 25 | Grilled chicken wings | A sweet sauce on the side: low carb leaves it off, as keto does. In delivery mode the profiles follow Keton's own tree, which refuses a change the menu does not offer. |
| 26 | Hot wings | Hot wings are fried in some kitchens and baked in others. |
| 27 | Merguez sausages with mashed potato | Mashed potato usually holds butter or milk: dairy is possible, and the heavier kind is recorded. Processed meats are a named hidden source of gluten: ask. Some hold sugar: ask, and keto does not (the owner, 2026-12-24). Paleo no longer refuses a sausage; it adds a note. |
| 28 | Sabbath cholent | Wheat berries are a whole grain: grains and gluten, not refined_grain. A sausage in a cholent is background knowledge only: unsourced. |
| 29 | Mujadara | Rice is the body, with lentils: a high carb load. Plain rice is white rice. The text says rice, so this is not the bulgur version: gluten is none. |
| 30 | Brown rice and vegetable bowl | Brown rice is a grain and not a refined one. |
| 31 | Quinoa salad | Quinoa is named as naturally gluten-free by the Celiac Disease Foundation. Paleo counts it as a grain. |
| 32 | Chicken breast in honey and mustard | Honey is its own group, never repeated as added_sugar. No added sugar, vegan and low carb refuse a honey glaze. Paleo versions differ on honey: a note. Whole food accepts it. |
| 33 | Yogurt with granola and honey | Ordinary oats are usually contaminated with wheat: gluten is possible. Granola is sweetened by its recipe, so added_sugar takes the granola's own role. Yogurt is one moderate carbohydrate. |
| 34 | Baklava | Filo layers are separated by melted butter, or by oil in a parve kitchen, and the syrup may hold honey: both possible. |
| 35 | Baked cheesecake | A baked cheesecake is set by its eggs: gelatin is none. A cold or glazed one would be possible. |
| 36 | Panna cotta | Panna cotta is set with gelatin, which every vegetarian standard read excludes: a vegetarian asks what it is set with. Kosher or parve does not answer it. A pescatarian does not avoid gelatin of an unnamed source (the owner's decision 8). |
| 37 | Herb omelette | An omelette fried in a pan is not deep_fried. |
| 38 | Tuna salad | Mayonnaise is egg, not dairy. Mixed in before the order it is core; spread on a bun it is removable. |
| 39 | Salmon and avocado roll | The soy sauce on the table is not part of the dish: gluten is none. Sushi rice is cooked with vinegar, sugar and salt, and is on the short list of sugar worth a question. |
| 40 | Onion soup | Beef stock is the most common base of onion soup: meat is possible. A body of cooked onion is a moderate carbohydrate (inference). The crouton and the cheese can go; the soup under them may be thickened with flour and butter: ask as well. |
| 41 | Soup of the day | Nothing is known, so no group can be set. Keton's missing_info makes low carb and every avoidance profile ask. |
| 42 | Cappuccino | Each milk is one option of a mandatory choice. Milk in a coffee is a trace for low carb. Oats may carry gluten, and another milk avoids them. A known gap: every group has an option without it, yet no single milk here suits paleo. |
| 44 | Cola zero | Non-caloric sweeteners are not added sugar and are not tracked, so no added sugar and whole food read suitable. |
| 45 | Draught beer | Regular beer is refused by every low-carb source read. Its grams are unsourced: the USDA list read holds light beer only. |
| 46 | Tahini | Sesame is a seed: tahini is in none of the fourteen groups. |
| 48 | Amba (pickled mango sauce) | A fruit dip is at most one moderate component. Sugar in a pickle is not on the short list: added_sugar is none. |
| 49 | Pizza and drink deal | A pizza has cheese unless the menu says otherwise, and the cheese is built in. The drink is a choice, and one option has no sugar. |
| 51 | Fried cauliflower | How it was fried is not written: ask (the owner's answer c07). |
| 53 | Vegan burger | The menu's own word wins: vegan sets meat, fish_seafood, egg, dairy, honey and gelatin to none. What a plant patty is made of is not written, so its carb load is unknown. |
| 54 | Gluten-free pizza | The menu's own word wins: gluten is none, and the app says that no gluten ingredients are listed. It is still a preference, never a promise for coeliac disease. |
| 55 | Niçoise salad | Green beans are a vegetable, not legumes. A potato is not a grain, and paleo versions differ on it: a note. |
| 56 | Stir-fried tofu with vegetables | Soy sauce is a gluten ingredient. As a seasoning, not the dish's identity, its role is possible: gluten-free asks (the owner's decision 6). An Asian stir-fry sauce often holds sugar and oyster sauce (shellfish), and neither is written. Firm tofu as the body is high protein. |
| 57 | Baked potato | A baked potato is 64 g of carbohydrate (USDA): a high carb load. Paleo versions differ on white potatoes: a note. |
| 58 | French fries | Fries with a flour coating are a named hidden source of gluten: ask. Whether the fryer is shared is not known. |
| 59 | Smoked salmon bagel | Smoked fish is fish_seafood, never processed_meat. The bagel is the dish (D80); the cream cheese in it can still be left out. |
| 60 | Açaí bowl | Toppings ticked by default are in the dish, and the diner can untick them: removable with an option. The paid peanut butter is not ticked, so legumes is none. A known cost: the written granola hides a possible sugar in the açaí base. |
| 61 | Mushroom and olive pizza | The menu itself offers a vegan cheese or no cheese: the only way pizza cheese becomes removable. The app then points at the menu's option. |
| 62 | Sirloin steak | A steak finished with butter: a discrete part added at the end, so removable. Dairy-free leaves it off; paleo keeps the dish and notes that versions differ on butter. |
| 63 | Chicken breast roasted in ghee | Ghee is allowed by the paleo versions that name it, bar one: paleo reads suitable, with no note. Dairy-free and vegan still count ghee as dairy. |
| 64 | Miso soup | Miso soup is miso in a dashi stock, usually made with bonito or dried sardines; a kelp or shiitake dashi is vegetarian. Pescatarian needs no question. Gluten in miso is unsourced and not flagged. |
| 65 | Arayes | The meat is cooked inside the pita, so the pita is built in: there is no plate version to suggest. |
| 66 | Chicken shawarma in a pita | The menu sells the plate version, at a higher price: the pita is swappable and the waiter line is "order the plate version". The hummus spread has no option, so in delivery mode paleo refuses. |
| 67 | Challah | Challah is made with eggs, white flour, sugar and oil, and is always parve: egg and added_sugar are core, dairy is none. A "water challah" has no eggs. Honey varies. |
| 68 | Tofu and vegetable bowl | Half a cup of firm tofu is about 22 g of protein (USDA), so tofu as the body is high. Tofu is a legume for paleo, and low in carbohydrate: no low-carb note. |
| 69 | Fruit jelly | A jelly is made of gelatin, from animal bone and skin: core. A menu that says agar or vegan sets it to none. |
| 70 | Hot chocolate with marshmallows | Marshmallows are gelatin, and here a topping: removable. The milk of a hot chocolate is usual and not written, so it is asked about (the owner, 2026-12-24, D96). |
| 71 | Lentil soup | A soup with no meat named may still be made on a meat or chicken stock: ask. A legume soup is one moderate component: it suits low carb and not keto. |
| 72 | White chocolate mousse | The owner's decision 8: a pescatarian avoids gelatin only when the menu says it is from beef. The words name an animal, so the record sets meat beside gelatin. |
| 73 | Green salad with shrimp | Shrimp laid on a salad is a topping: removable. Pescatarian eats it; the separate no-shellfish preference leaves it off. |
| 74 | Charred aubergine with tahini and date syrup | The owner's decision 21: paleo takes date syrup as it takes honey, with a note. It is still an added sugar for everyone else, and a drizzle is removable. |
| 75 | Crab-stick roll | Crab sticks (kani, surimi) are made of white fish, and some brands add crab extract: shellfish is possible (inference). |
| 76 | Pastrami sandwich | The owner's rule of 2026-12-23 (D80): the bread of a sandwich is the dish and does not come off, whenever it was filled. |
| 77 | Moroccan cigars | One thin sheet round a meat filling is one moderate component, like a breaded coating: it suits low carb once the icing sugar is left off. |
| 78 | Mafrum (stuffed potato) | The potato is the body the diner bites through, not a thin wrapper: the load is high. The closest call of the group. |
| 79 | Stuffed cabbage leaves | The leaf holds almost no carbohydrate, and the rice inside it does: a starch in the filling makes the load high. |
| 80 | Malawach | The dough is layered with butter, clarified butter or margarine, and the menu rarely says which: ask. |
| 81 | Injera with vegetable stews | Teff has no gluten, and some restaurants mix it with wheat or barley flour: ask. |
| 82 | Green salad with the house dressing | Nobody can tell what is in a house dressing, and many are sweet. Low carb does not ask: a spoon of sugar is few grams. |
| 83 | Wild mushroom tempura | The classic batter is flour, egg and iced water, and some kitchens leave the egg out: ask. |
| 84 | Rogan josh | Some versions are cooked with yogurt and some are not: ask. |
| 85 | Apple pie | Pie dough is made with butter, margarine or another fat: ask. Butter has almost no lactose. |
| 86 | Cut fruit with granola | Granola is sweetened with honey or another sweetener, so a vegan asks which. |
| 87 | Almond-coated chicken schnitzel | A schnitzel with no crumbs, and no word on how it was fried: whole food asks (the owner's answer c07). |
| 88 | The chef's special | What the text does say comes first: leave the fries off, and then ask what is in the dish (the owner's answer c05). |
| 89 | Vegan sweet potato salad | The menu's vegan stands, but the same dish names honey: ask (the owner's answer c09). A sweet potato is no potato. |
| 90 | Meat and mozzarella lasagne | Lactose-free accepts the mozzarella that is written, and asks about the white sauce that is usually under it. |
| 91 | Tomato and mozzarella salad | The owner's answer c02: mozzarella suits lactose-free, with a note that says it has a little. |
| 92 | Chicken wrap | A filled tortilla is a sandwich (D80): nothing else is refused. |
| 93 | Fish taco | Corn is a grain and has no gluten: a corn taco is refused for its carbs and its grain, and judged for gluten by its own flour. |
| 94 | Tomato bruschetta | The name itself is the bread, so the bread is the dish. |
| 95 | Roasted salmon on brioche | The bread is only what the salmon lies on, and the name is not a bread's: it comes off. |
| 96 | Stew of the day | What is in it is not written, and the menu's own mark says what is not: every preference that avoids only animal foods is answered (D80), and the others ask. |

<!-- unit-table:end -->

---

## 15. What the facts cannot know

A menu is words. These things are not in the words, and no rule here can
recover them.

| What | Why it matters | What the app must do |
|---|---|---|
| **Seed oils and cooking fat** | Which oil the kitchen fries in. Whether the grill is brushed with butter. Paleo and whole food care. | Say nothing. Never claim "no seed oils". |
| **Cross-contamination** | A shared fryer, grill or board. Flour in the air. "May contain traces". | The safety wording (section 13). |
| **Portion size** | Grams of protein, carbohydrate or sugar. A schnitzel and a double schnitzel read the same. A cup of rice and three spoonfuls read the same. | Levels and verdicts only. No number. "Served with rice" is never "suitable" for low carb. |
| **The kitchen's type** | A supervised kosher meat kitchen holds no dairy, so its purée has none. A kitchen that is not kosher may use lard. | Not an input (**owner's ruling** R5). `possible` stays `possible`. |
| **Fining agents, bone-char sugar, the rennet of a cheese** | Animal products with no fact. | Say so on the vegetarian and vegan profiles. Do not ask the diner to interrogate a waiter about them. |
| **Which gelatin** | Beef, pork or fish, when the menu does not say. | A vegetarian asks. A pescatarian is not asked (decision 8). |
| **Which soy sauce** | Wheat-free tamari or the ordinary kind. | `possible`: ask. |
| **Sweeteners and factory ingredients** | Stock powder, margarine, a ready-made patty, a "zero" drink. Whole food cares. | Say that whole food sees four things only. |
| **The kitchen's own recipe** | One kitchen binds a kebab with breadcrumbs, the next does not. One sweetens it with date syrup. | That is what `possible` is for, and only for a practice that a source names. |
| **Wine, for paleo** | The versions disagree, and no fact holds it (9.12). | Say nothing on the dish. |
| **A sibling menu item** | The same shawarma is listed again "בצלחת", dearer. A record of one dish sees it only when its own text mentions it. | The extractor reads one dish. Joining siblings is work for whoever builds the menu-level step. Not built. |
| **Whether one option avoids several groups** | A cappuccino has an option without dairy, one without soy and one without oats. No single milk may avoid all three (row 42). | Accepted. The facts are per group, not per option. |
| **A hiding place the table does not know** | A group that is written once and hidden again elsewhere is asked about only for the dishes the table of 3.6 names (6.2). | Accepted. |
| **Today's plate** | The menu may be old. The cook may improvise. | The verdict is about the menu, and the app says so already. |
| **How much of a small ingredient** | A teaspoon of honey and a honey glaze read the same when both are cooked in. | Roles, not amounts. Low carb refuses both; that is its known cost. |
| **Israeli practice** | How often a kebab holds bread, whether a sushi bar rolls without rice, which requests are honoured, what a plate costs beyond one menu. | **Unknown.** No page read says. The project's labelled menus and community reports are better placed to answer than more web reading. |

---

## 16. Open points for the owner

### 16.1 Her answers of 2026-12-22

Twenty-five decisions were put to her on one page. She answered 23. The
number is the page's; "decision N" elsewhere in this document means a row
here. **Bold** marks an answer that differs from version 2's default.

| # | Decision | Her answer |
|---|---|---|
| 1 | Which tier "low carb" means | Liberal: 50 to 130 g a day, about 30 g a dish |
| 2 | Paleo's disputed foods | One rule with "depends on your version" notes |
| 3 | Butter under paleo | Accepted, with the note |
| 4 | What "whole food" means | Minimally processed, in plain language |
| 5 | What dairy-free is for | **Two separate settings**: dairy-free and lactose-free |
| 6 | Soy sauce under gluten-free | Ask, except teriyaki and a soy glaze, which are refused |
| 7 | Rennet for vegetarians | **Not mentioned at all** |
| 8 | Gelatin for pescatarians | **Not avoided**, unless it is beef gelatin |
| 9 | Shellfish for pescatarians | Included, **and a separate "no shellfish" preference** |
| 10 | Which hidden sugars to ask about | The short list of 4.11 |
| 11 | Date syrup, sweeteners, dried fruit | Syrups count as added sugar; sweeteners and whole dried fruit do not |
| 12 | How high protein is measured | Grams in the dish, in levels |
| 13 | Vegan cheese or a gluten-free base on a pizza | Suggested only when the menu shows it |
| 14 | The restaurant's kashrut type as an input | No |
| 15 | Another research round now | No: measure the models first |
| 16 | Which paid models to measure | Not answered. She asked why so many menus: 1,000 is only the unit of the price. |
| 17 | The app's name | Not decided |
| 18 | Delivery, a change needed, none offered | Not suitable, as Keton |
| 19 | A grilled steak and dairy-free | **Ask only when butter is written** |
| 20 | Which hidden gluten is flagged | The list of 4.2, as written |
| 21 | Date syrup and maple under paleo | **Accepted with a note, like honey** |
| 22 | The safety wording | Approved, in both places |
| 23 | The waiter lines and the notes | Stayed drafts then. **Approved on 2026-12-23**, with the wording of sections 8.1, 12 and 13 (issue #841) |
| 24 | Where the rules run | On the phone |
| 25 | The border of a `trace` carb load | About 10 g |

**Her answers of 2026-12-23** to the questions that were still open (issue
#843, decision D78). The number is the question's on the page she answered.
**Bold** marks an answer that changed a rule.

| # | Question | Her answer |
|---|---|---|
| c02 | Which cheeses fit lactose-free | **Mozzarella too, with the note "Mozzarella: a little lactose".** Feta and a cheese with no name do not (3.3) |
| c03 | Crab sticks | Ask about shellfish, as before (4.8) |
| c04 | A `possible` ingredient in a delivery | Ask first, as before (section 11) |
| c05 | A dish the menu says little about | Ask first, **and say first what the text does state** (9.1, 9.4) |
| c06 | Plants at the edges | As before, **with a note on potato under paleo** (9.12) |
| c07 | A coated, fried food with no word on how it was fried | **Ask.** Fries, falafel, tempura and what the menu calls deep-fried stay as they were (4.12) |
| c08 | A group that is written in one place and usually hidden in another | **Say both** (6.2) |
| c09 | The menu's own "vegan" or "gluten-free" | It wins, as before. **A dish marked vegan that itself names honey or fish sauce is asked about it** (section 5) |
| c10 | Lard and other carcass fat that is not written | Not asked about, as before (4.6) |
| c11 | A kebab's sugar | Not asked about, as before (4.11) |
| c12 | A menu that says it makes no changes | **Every "with a change" becomes "ask first", and its line a question** (section 11) |

**The bread rule** (her answer of the evening of 2026-12-23) is at the top of
this document, under "The owner's answers of 2026-12-23". Decision D80.

### 16.2 Still open

Five places of D89 where a ruling and a row of the unit table disagree, and the
row stands (`docs/decisions/D89.md`), and whether gnocchi counts as a flour food,
which she asked the nutrition expert to confirm.

Three questions of the page on sauces (`docs/decisions/D98.md`): whether the rule of
4.11 suits her, and, asked again, whether a tomato sauce and a marinade are asked about.

---

## 17. Where the code is

| What | Where |
|---|---|
| The research | `docs/DIET_RESEARCH.md` |
| The schema, version 3 | `backend/app/facts/dish_facts.schema.json` |
| The names: groups, roles, loads, dairy and sugar kinds, notes, profiles, avoid-sets | `backend/app/facts/names.py` |
| The record and its validator | `backend/app/facts/record.py` (`validate`, `parse`, `carb_consistency`) |
| The order of the steps on a model's record | `backend/app/facts/reading.py` (`as_kept`) |
| What the server mends or refuses in a model's record | `backend/app/facts/repair.py` (`repair`, `answer_errors`) |
| The rules | `backend/app/facts/profiles.py` (`verdict`, `combined_verdict`, `avoid_set`, `waiter_actions`) |
| The unit table, as data | `backend/tests/test_diet_profiles_table.py` |
| The tests of every rule | `backend/tests/test_diet_profiles.py` |
| What the menu's own words settle | `backend/app/facts/menu_says.py`, `backend/app/facts/menu_words.py` |
| The bread rule | `backend/app/facts/bread.py` (`with_bread`) |
| The rulings on dishes a menu describes only in part | `backend/app/facts/rulings.py` |
| Dishes known by their name | `backend/app/facts/known_dishes.py` |
| What the kind of a dish settles | `backend/app/facts/by_kind.py` |
| Which sauces are asked about sugar | `backend/app/facts/sauces.py`, and two rows of `dish_table.py` |
| What a dish usually hides | `backend/app/facts/dish_table.py` (`with_usual`) |
| What the reader was not sure of | `backend/app/facts/doubts.py` (`with_doubts`) |
| The "no changes" line | `lib/utils/no_changes.dart` (`dishesWithNoChanges`) |
| The extractor's instructions for the bake-off | `backend/app/facts_model/prompt.md` |
| The decisions | `docs/decisions/D64.md`, `docs/decisions/D77.md`, `docs/decisions/D78.md`, `docs/decisions/D80.md`, `docs/decisions/D89.md`, `docs/decisions/D90.md` |

The package is pure: no web framework, no HTTP, no database. Nothing calls
it yet. Keto is `app.model.decision.derive`, called and not copied; a test
replaces `derive` and checks that keto's answer changes with it.

```python
from app.facts.profiles import combined_verdict, verdict, waiter_actions
from app.facts.record import parse

facts = parse(record)                      # raises FactsError with every broken rule
answer = verdict(facts, "low_carb")        # .verdict, .rule, .groups, .notes
verdict(facts, "dairy_free", delivery=True)
waiter_actions(facts, answer)              # for an avoidance profile or low carb
combined_verdict(facts, ["keto", "dairy_free", "high_protein"])
```

**Not built, and not verified.**

| | |
|---|---|
| No model has produced a version 3 record. | Every record in the tests was written by hand. |
| The bake-off validates a model's answer with the schema only. | The rules of 3.5 are applied by `record.validate`, which the bake-off does not call. A model can return a record the schema accepts and those rules refuse. |
| The bake-off's scorer scores every fact. | The fourteen roles, the protein level, the carb load, the kinds of dairy and sugar, the item type, and Keton's carb facts and flags with the keto verdict they give. |
| The bake-off's cost estimate was not run again. | The version 2 prompt is about twice as long. `docs/FACT_BAKEOFF.md`, section 7, adds the measured growth to the version 1 dry run: about $0.39 to $0.81 for one pass of all seven models over 200 dishes. |
| No screen, no Dart, no stored facts. | As in version 1. |
