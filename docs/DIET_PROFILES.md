# Dish facts and diet profiles

**Status: PROPOSED (decision D64 in `architecture.md`). Not approved by the
owner. Nothing in the app or the server uses it yet.**

Written 2026-12-22 for the owner. It specifies how the app can serve many
ordinary dietary preferences from one reading of each dish.

> **About the number.** The brief calls this "draft D53". On the branch
> `claude/all-diets` D53 is already KetoClub Premium and the log ends at
> D63, so this is written as **D64**. The number may move again.

Contents:

1. [The idea in one page](#1-the-idea-in-one-page)
2. [Glossary](#2-glossary)
3. [The fact record](#3-the-fact-record)
4. [The twelve ingredient groups](#4-the-twelve-ingredient-groups)
5. [Boundary cases, each decided one way](#5-boundary-cases-each-decided-one-way)
6. [How a role is chosen](#6-how-a-role-is-chosen)
7. [The protein level](#7-the-protein-level)
8. [Verdicts and rule codes](#8-verdicts-and-rule-codes)
9. [The profiles of version 1](#9-the-profiles-of-version-1)
10. [Combining preferences](#10-combining-preferences)
11. [Restaurant mode and delivery mode](#11-restaurant-mode-and-delivery-mode)
12. [The waiter lines (draft copy)](#12-the-waiter-lines-draft-copy)
13. [The fixed safety wording](#13-the-fixed-safety-wording)
14. [The unit table](#14-the-unit-table)
15. [What the facts cannot know](#15-what-the-facts-cannot-know)
16. [Open points for the owner](#16-open-points-for-the-owner)
17. [Where the code is](#17-where-the-code-is)

---

## 1. The idea in one page

Today Keton answers one question: is this dish keto? A second diet would
need a second model.

The proposal splits the work in two:

1. **A fact extractor reads each dish once.** It answers facts that are true
   whatever the diner eats: "the cheese is a topping", "the coating is
   flour", "there is honey in the glaze". The facts are stored with the menu.
2. **A diet profile is a short fixed rule over the facts.** "Dairy-free"
   looks at one fact. "Vegan" looks at five. No model runs when the diner
   changes a preference.

So a new preference costs a rule and a row in a table, not a model.

| | Today | Proposed |
|---|---|---|
| What the model answers | keto verdict, 12 carb facts, 5 flags | the same, plus 12 ingredient groups and a protein level |
| Who decides a verdict | the owner's tree (`derive`) | the same tree for keto; one short rule per other profile |
| Adding a preference | a new model | a new rule |
| Keto | Keton | Keton, unchanged |

This document defines the facts and the rules. It does not choose the
extractor (that is the bake-off) and it builds no screen.

---

## 2. Glossary

| Term | Meaning |
|---|---|
| **Dish fact** | Something true of a dish whatever the diner eats. Example: "contains cheese, as a topping". |
| **Fact record** | All the facts of one dish, in one JSON object (`backend/app/facts/dish_facts.schema.json`). |
| **Ingredient group** | One of twelve families of ingredients a diet may avoid: `dairy`, `gluten`, `grains`, `refined_grain`, `legumes`, `meat`, `fish_seafood`, `egg`, `honey`, `added_sugar`, `deep_fried`, `processed_meat`. |
| **Role** | What part a group plays in a dish. One of four values, below. |
| `none` | The group is not in the dish. |
| `core` | The group is in the body of the dish. It cannot be left out. |
| `removable` | The group is a separate part: a topping, a side, a sauce, the bread around a filling, or one option of a choice. The diner can leave it out or swap it. |
| `possible` | The group is not written, but dishes of this kind usually have it. The diner should ask. |
| **Evidence** | The dish's own words that show a group. Copied, never invented. At most 60 characters. Example: `"גבינת פטה"`. |
| **Protein level** | How much protein one portion gives: `low`, `medium`, `high` or `unknown`. A level, never a number. |
| **Diet profile** | One dietary preference as a rule over the fact record. Version 1 has eleven. |
| **Avoidance profile** | A profile that is only a list of groups to avoid (its *avoid-set*). Eight of the eleven. |
| **Goal profile** | A profile that wants more of something. Version 1 has one: `high_protein`. |
| **Verdict** | What a profile says of a dish. One of four values, below. |
| `suitable` | Order it as it is. |
| `modifiable` | It can fit: leave something out, choose an option, or ask the waiter one question. |
| `notSuitable` | It does not fit and cannot be made to fit. |
| `notADish` | The item is not food or drink (cutlery, a delivery fee). |
| **Rule code** | A short code that says which rule gave the verdict. Example: `X1`. |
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
| `groups` | yes | all twelve groups, each with a role | The heart of the record. |
| `evidence` | no | group to a string of at most 60 characters | The dish's words for a group that is not `none`. |
| `option_exists` | no | a list of groups | **New.** The `removable` groups the menu itself lets the diner avoid. Read in delivery mode. See section 11. |
| `protein_level` | yes | `low`, `medium`, `high`, `unknown` | Section 7. |
| `carb_facts` | yes | Keton's twelve facts | Unchanged (`ml/tags/derive.py`). They keep driving keto. |
| `carb_flags` | yes | Keton's five flags | Unchanged. |

### What I changed in the schema file

The shape is kept. Two changes:

1. **Added one optional property, `option_exists`.** Without it delivery
   mode cannot tell "the menu offers a salad instead of fries" from "you
   would have to ask". It is Keton's `keto_option_exists`, per group. A
   record without it is still valid, so nothing built on the first draft
   breaks. This is open point 5.
2. The description now says D64 and points to this document.

### Rules the schema cannot say

The validator (`backend/app/facts/record.py`) checks the schema and these:

| Rule | Why |
|---|---|
| Evidence is given only for a group that is not `none`, and is not blank. | Evidence for nothing is a mistake. |
| `option_exists` names only groups whose role is `removable`. | A core group has no way round. A possible group is not written. |
| An item that is `not_a_dish` has every group `none`, no evidence, protein `unknown`, no carb facts or flags. | Cutlery has no ingredients. |
| `refined_grain` is never stronger than `grains`. | Every refined grain is a grain. |
| `processed_meat` is never stronger than `meat`. | Every processed meat is meat. |
| The item type, carb facts and carb flags pass Keton's own nine checks. | The same checks Keton's labels passed. |

"Stronger" uses one order: `none` < `possible` < `removable` < `core`.

---

## 4. The twelve ingredient groups

Each group below has: a definition, what counts, what does not, example
words in Hebrew and English, and its hard cases.

### 4.1 `dairy`

**Definition.** Milk of any animal, and anything made from it.

| | |
|---|---|
| Counts | milk, cream, sour cream, butter, ghee, yogurt, labneh, every cheese, whey, ice cream, milk chocolate, cream and cheese sauces (Alfredo, rosé, béchamel) |
| Does not count | eggs, mayonnaise, coconut milk or cream, soy, oat or almond "milk", cocoa butter, peanut butter, tahini |
| Hebrew | חלב, שמנת, שמנת חמוצה, חמאה, גהי, יוגורט, לבנה, גבינה, פטה, מוצרלה, פרמזן, חלומי, קוטג', גלידה, רוטב רוזה, אלפרדו |
| English | milk, cream, butter, ghee, yogurt, labneh, cheese, feta, mozzarella, parmesan, halloumi, ice cream, Alfredo |
| Hard cases | Butter and ghee are dairy. Mashed potato, baklava and plain "chocolate" are `possible`. |

### 4.2 `gluten`

**Definition.** Wheat, barley, rye or spelt, and anything made from them.

| | |
|---|---|
| Counts | bread, pita, laffa, buns, bagels, pasta, couscous, ptitim, bulgur, freekeh, wheat berries, flour, breadcrumbs, batter, dough, pastry, soy sauce and teriyaki (brewed with wheat), seitan, beer |
| Does not count | rice, rice noodles, corn, quinoa, buckwheat, potato, oats, a soy sauce bottle left on the table |
| Hebrew | לחם, פיתה, לאפה, לחמנייה, בגט, בייגל, פסטה, קוסקוס, פתיתים, בורגול, קמח, פירורי לחם, בצק, שניצל, רוטב סויה, טריאקי, סייטן, בירה |
| English | bread, pita, bun, pasta, couscous, bulgur, flour, breadcrumbs, batter, dough, schnitzel, soy sauce, teriyaki, seitan, beer |
| Hard cases | Soy sauce is gluten. Oats are not. A kebab or meatball is `possible` (breadcrumb binder). A menu that says "gluten-free" sets it to `none`. |

### 4.3 `grains`

**Definition.** Cereal grains and the seeds eaten like them, and anything
made mostly from them.

| | |
|---|---|
| Counts | everything made of wheat, barley or rye flour (bread, pasta, coatings); rice, white or brown; corn, polenta, tortillas; oats, granola; quinoa, buckwheat, millet; beer |
| Does not count | potato, sweet potato, legumes, nuts, seeds (sesame, tahini), soy sauce (a seasoning: it is `gluten` and `legumes` only) |
| Hebrew | אורז, אורז מלא, תירס, פולנטה, טורטייה, שיבולת שועל, גרנולה, קינואה, כוסמת, גריסים, חיטה, ולחם ופסטה מכל סוג |
| English | rice, corn, polenta, tortilla, oats, granola, quinoa, buckwheat, barley, wheat, and every bread and pasta |
| Hard cases | Quinoa and buckwheat are grains. Corn is a grain. A potato is not. |

### 4.4 `refined_grain`

**Definition.** A grain with its bran and germ taken off, and anything made
from it. Always inside `grains`.

| | |
|---|---|
| Counts | white flour and everything made of it: bread, pita, buns, pasta, couscous, ptitim, breadcrumbs, batter, pastry, pizza dough; white rice, sushi rice, rice noodles |
| Does not count | brown rice, whole-wheat bread or pasta, bulgur, freekeh, wheat berries, oats, quinoa, buckwheat, corn kernels |
| Hebrew | קמח לבן, לחם לבן, פיתה, לחמנייה, פסטה, אורז, אורז לבן, פירורי לחם, בצק. לא נחשב: מלא, מחיטה מלאה, אורז מלא |
| English | white flour, white bread, pasta, white rice, breadcrumbs, dough. Not counted: whole wheat, wholemeal, brown rice |
| Hard cases | **The default is refined.** Bread, pasta and rice are refined unless the menu says whole ("מלא"). |

### 4.5 `legumes`

**Definition.** Pulses and anything made from them. Soy and peanuts
included.

| | |
|---|---|
| Counts | chickpeas, hummus, falafel, lentils, beans, fava beans (ful), split peas, mung beans; soy: tofu, edamame, soy milk, soy sauce, miso, tempeh; peanuts, peanut butter, satay |
| Does not count | green beans and green peas served as a vegetable, tahini and sesame, nuts, seeds |
| Hebrew | חומוס, פלאפל, עדשים, שעועית, פול, מש, טופו, סויה, אדממה, מיסו, בוטנים, חמאת בוטנים |
| English | chickpeas, hummus, falafel, lentils, beans, fava, tofu, soy, edamame, miso, peanuts, satay |
| Hard cases | Peanuts and soy are legumes. Green beans are not. A plant-based patty is `possible`. |

### 4.6 `meat`

**Definition.** Red meat and poultry, and anything made from them.

| | |
|---|---|
| Counts | beef, veal, lamb, chicken, turkey, duck, goose; offal; minced meat; meat stock; animal fat when it is written (lamb fat, goose fat); every processed meat |
| Does not count | fish, seafood, eggs, dairy, gelatin (not tracked), plant-based "meat" |
| Hebrew | בקר, עגל, טלה, כבש, עוף, פרגית, הודו, אווז, שווארמה, קבב, המבורגר, אנטריקוט, אסאדו, כבד, ציר בקר |
| English | beef, veal, lamb, chicken, turkey, duck, shawarma, kebab, burger, steak, liver, beef stock |
| Hard cases | Onion soup, risotto and gravy are `possible` (meat stock). A menu that says "vegetarian" or "vegan" sets it to `none`. |

### 4.7 `fish_seafood`

**Definition.** Fish, shellfish and other animals of the sea, and anything
made from them.

| | |
|---|---|
| Counts | salmon, tuna, sea bream, sea bass, cod, anchovy, herring; shrimp, calamari, mussels, crab, octopus; roe and ikra; fish sauce, oyster sauce; smoked and canned fish |
| Does not count | seaweed, plant-based "fish" |
| Hebrew | דג, סלמון, טונה, דניס, לברק, מושט, בקלה, אנשובי, מטיאס, שרימפס, קלמרי, מולים, איקרה, רוטב דגים |
| English | fish, salmon, tuna, sea bream, cod, anchovy, herring, shrimp, calamari, mussels, roe, fish sauce, oyster sauce |
| Hard cases | Fish sauce is fish. Caesar dressing, pad thai and other Thai or Vietnamese dishes are `possible`. |

### 4.8 `egg`

**Definition.** Birds' eggs, and anything made mainly with them.

| | |
|---|---|
| Counts | fried, boiled, poached and scrambled eggs, omelette, shakshuka; mayonnaise, aioli, hollandaise; meringue; egg noodles |
| Does not count | dairy (a common mix-up), fish roe (`fish_seafood`), a mayonnaise the menu calls vegan |
| Hebrew | ביצה, ביצת עין, ביצה קשה, חביתה, שקשוקה, מיונז, איולי, מרנג |
| English | egg, fried egg, omelette, shakshuka, mayonnaise, aioli, hollandaise, meringue |
| Hard cases | Fresh pasta, schnitzel (egg wash), challah, brioche, cakes and Caesar dressing are `possible`. Dry pasta is `none`. |

### 4.9 `honey`

**Definition.** Bees' honey.

| | |
|---|---|
| Counts | honey, honey mustard, a honey glaze, honey in a dressing or a dessert |
| Does not count | date syrup, which Hebrew also calls "date honey" (`added_sugar`); maple and agave (`added_sugar`); honeydew melon |
| Hebrew | דבש, חרדל ודבש, זיגוג דבש. לא נחשב: סילאן, דבש תמרים, מלון דבש |
| English | honey, honey mustard, honey glaze. Not counted: date syrup, maple, agave |
| Hard cases | **Honey is recorded here and nowhere else.** It is never repeated as `added_sugar`. Baklava and granola are `possible`. |

### 4.10 `added_sugar`

**Definition.** Sugar and sweet syrups put into a dish or a drink, other
than honey.

| | |
|---|---|
| Counts | sugar, brown sugar, syrup, date syrup (silan), maple, agave, molasses, caramel, jam; sweet sauces: teriyaki, sweet chili, barbecue, sweet-and-sour, hoisin; sweetened drinks; cakes, desserts, ice cream; chocolate |
| Does not count | honey (its own group); the sugar that is in fruit, vegetables and milk; fresh juice with nothing added; whole dates and dried fruit; sugar-free sweeteners (not tracked) |
| Hebrew | סוכר, סירופ, סילאן, מייפל, קרמל, ריבה, טריאקי, צ'ילי מתוק, ברביקיו, חמוץ מתוק, לימונדה, עוגה, קינוח, מתוק |
| English | sugar, syrup, date syrup, maple, caramel, jam, teriyaki, sweet chili, barbecue, sweet-and-sour, lemonade, cake, dessert |
| Hard cases | Sushi rice, pad thai sauce, granola and coleslaw are `possible`. A "zero" drink is `none`. |

### 4.11 `deep_fried`

**Definition.** Cooked under oil, or breaded or battered and then fried.

| | |
|---|---|
| Counts | fries, falafel, schnitzel, fried chicken, tempura, onion rings, fried cauliflower or aubergine, crispy fried onion, doughnuts, spring rolls, fried kubbeh |
| Does not count | stir-fried, seared, grilled, a fried egg or an omelette, sautéed vegetables, anything the menu calls baked |
| Hebrew | מטוגן, מטוגנת, צ'יפס, פלאפל, שניצל, טמפורה, קריספי, בציפוי פריך, טבעות בצל, סופגנייה. לא נחשב: מוקפץ, צרוב, על הגריל, אפוי, חביתה |
| English | fried, deep-fried, fries, chips, falafel, schnitzel, tempura, crispy, battered, onion rings. Not counted: stir-fried, seared, grilled, baked |
| Hard cases | A schnitzel is deep-fried even if the kitchen uses a pan. A baked schnitzel is not. Hot wings are `possible`. |

### 4.12 `processed_meat`

**Definition.** Red meat or poultry that was cured, smoked, salted, or made
into a sausage. Always inside `meat`.

| | |
|---|---|
| Counts | every sausage (hot dog, merguez, chorizo, kabanos), salami, pastrami, bacon, ham, prosciutto, smoked goose breast, corned beef |
| Does not count | fresh minced meat (burger, kebab, meatballs), shawarma, schnitzel; smoked or canned fish (`fish_seafood` only); plant-based sausages |
| Hebrew | נקניק, נקניקייה, נקניקיות, מרגז, צ'וריסו, סלמי, פסטרמה, בייקון, קבנוס, חזה אווז מעושן, בשר מעושן |
| English | sausage, hot dog, salami, pastrami, bacon, ham, prosciutto, smoked meat, corned beef |
| Hard cases | Every sausage counts, fresh ones too. Smoked salmon does not. A cholent is `possible` (it often holds a sausage). |

---

## 5. Boundary cases, each decided one way

| Case | Decision | Reason |
|---|---|---|
| Butter | `dairy` | It is made of milk. A dairy-free or vegan diner expects to be told. |
| Ghee | `dairy` | It is made from butter. A fact cannot depend on which diet reads it. Paleo is therefore a little stricter here than some paleo guides (open point 9). |
| Soy sauce, teriyaki | `gluten` and `legumes`. Not `grains`. | It is brewed from wheat and soy. It is a seasoning, not a grain food. |
| Soy sauce bottle on the table | not a fact | Only what is in the dish is a fact. The same for the pita that comes with hummus when the menu does not write it. |
| Quinoa, buckwheat | `grains`. Not `gluten`. Not `refined_grain`. | Only paleo reads `grains`, and paleo treats these seeds as grains. They have no gluten. |
| Corn | `grains`. Kernels are not refined. | Corn is a cereal. |
| Potato, sweet potato | no group | A tuber, not a grain. Fries are `deep_fried` only. Keto and low carb still see it through the carb facts. |
| Plain "rice", "bread", "pasta" | `refined_grain` | White is the default in restaurants. Only the word whole ("מלא") changes it. |
| Bulgur, freekeh, wheat berries | `gluten` and `grains`. Not refined. | Whole wheat kernels. |
| Oats | `grains`. Not `gluten`. | Oats have no gluten of their own. Cross-contamination is out of scope (section 13). |
| Beer | `gluten` and `grains` | It is made from barley. |
| Peanuts, soy, tofu, edamame | `legumes` | They are legumes, and paleo avoids them. |
| Green beans, green peas | not `legumes` | They are eaten as vegetables, and paleo practice accepts them. |
| Tahini, sesame | no group | A seed. Tahini is suitable for every avoidance profile. |
| Honey | `honey` only. Never also `added_sugar`. | The groups do not overlap, so each profile decides. No added sugar and vegan avoid it. Paleo and whole food accept it (open point 4). |
| Date syrup ("date honey") | `added_sugar` | It is a syrup, and no bee made it. |
| Fresh juice, whole fruit, dates | no `added_sugar` | Nothing was added. |
| "Zero" and diet drinks | no group | Sweeteners are not tracked (section 15). |
| Pan-fried schnitzel | `deep_fried` | A menu never says pan or fryer. A breaded coating soaks up oil either way. |
| Baked schnitzel | not `deep_fried` | The menu says so. |
| Stir-fry, omelette, seared fish | not `deep_fried` | Little oil, no coating. |
| Egg in fresh pasta | `egg` is `possible` | Fresh pasta is usually an egg dough, and menus do not write it. A dry shape (penne, spaghetti) is `none`. |
| Mayonnaise | `egg`. Not `dairy`. | It is egg and oil. `core` when mixed in (tuna salad, coleslaw). `removable` when spread or served beside. |
| Caesar dressing | `egg` and `fish_seafood` are `possible` | It usually holds egg and anchovy. Kitchens differ. |
| Fish sauce, oyster sauce | `fish_seafood` | It is fish. `possible` in Thai and Vietnamese dishes that do not write it. |
| **Gelatin** | **NOT tracked** | No group covers it. Vegetarian and vegan cannot see it. A panna cotta reads suitable for a vegetarian (unit table row 36, open point 13). |
| Rennet in cheese, fining in wine | not tracked | The same gap, smaller. |
| Smoked salmon, canned tuna | `fish_seafood` only | "Processed meat" means meat. Pescatarian must not be touched. |
| Fresh sausage (merguez) | `processed_meat` | One rule for every sausage. A menu does not say how it was cured. |
| Burger, kebab, meatballs, shawarma | not `processed_meat` | Fresh meat, minced or sliced. |
| Animal fat (lamb fat, goose fat) | `meat`, when written | It comes from the animal. |
| Meat stock | `meat`. `possible` for onion soup, risotto, gravy. | Not written, but usual. |
| Cheese on a pizza | `dairy` is `removable` | A pizza is put together to order. "Without cheese" is a normal request. A "four cheese" pizza is `core`. |
| Cheese slice or bacon on a burger | `removable` | Laid on at the end. |
| Cream sauce, cheese sauce | `core` | The dish is cooked in it. |
| The bread around a filling | `removable` if a dish is left without it. Otherwise `core`. | Keton's own "without the bread, on a plate". Falafel in a pita: removable. A cheese toastie: core. |
| The menu's own label ("vegan", "gluten-free") | it wins | The menu knows its kitchen better than a guess. Still a preference, never a medical promise. |
| Milk chocolate, plain "chocolate" | `added_sugar` core. `dairy`: core for milk chocolate, `possible` for plain "chocolate". | Dark chocolate may have no milk. |
| A choice of milk in a coffee | every milk's group is `removable` with an option | Each is one option of a mandatory choice. |

---

## 6. How a role is chosen

### 6.1 Is the group in the dish at all?

| Situation | Role |
|---|---|
| The dish's text names an ingredient of the group. | `core` or `removable` (6.2) |
| The text names a dish whose recipe always has it. Schnitzel has a crumb coating. Shakshuka has eggs. Hummus is chickpeas. Pizza has dough and cheese. | `core` or `removable` (6.2) |
| The text names neither, but dishes of this kind usually have it. Kitchens differ. | `possible` |
| None of the above. | `none` |

`possible` is for something **hidden inside** the dish: a binder, a stock, a
dressing's base. It is not for something that may arrive beside the dish.

The test for `possible`: would a cook be unsurprised to find it there? If
yes, it is `possible`. If it would be unusual, it is `none`. When unsure
between the two, choose `possible`: one extra question costs less than a
wrong "suitable".

### 6.2 `core` or `removable`?

Ask these four questions in order. The first "yes" decides.

| # | Question | Role | Examples |
|---|---|---|---|
| 1 | Is it the dish's main item: what the dish is named for, what is left when everything else is taken away? | `core` | the steak; the cheese in a cheese toastie; the dough of a pizza |
| 2 | Is it inside a part made ahead or as one mass: a dough, a batter, a coating, a patty or ball mix, a stuffing, a sauce the dish is cooked in, a stew, a soup, a stock, a marinade? | `core` | cream in a cream sauce; flour in a schnitzel coating; soy sauce in a stir-fry; mayonnaise in a tuna salad |
| 3 | Is it a separate piece put on, in, around or beside the dish when it is put together: a topping, a slice, a sprinkle, a dressing poured over, a sauce on the side, a side dish, the bread around or beside? | `removable` | feta on a salad; the egg in a sabich; croutons; fries; the bun; cheese on a pizza |
| 4 | Is it one option of a choice? | `removable` (6.3) | pita, laffa or plate |

One exception to question 3: bread around a filling is `removable` only when
a dish is left without it. A falafel plate is a dish. Melted cheese without
its toast is not, so there the bread is `core`.

### 6.3 Option groups

Keton reads each option group with a mark (`ml/README.md`). The fact rules
follow the same three cases.

| Option group | Mark in the dish text | Rule for a group of ingredients |
|---|---|---|
| A mandatory choice, and **every** option has the group | `[בחירת חובה]` | As if it were written in the dish. `core` when the choice is the dish's body (the pasta shape). `removable` when it is a side, a bread or a sauce. Not in `option_exists`. |
| A mandatory choice, and **at least one** option does not have the group | `[בחירת חובה]` | `removable`, and the group goes in `option_exists`. |
| An optional extra where every option costs money | `[תוספת אופציונלית בתשלום]` | **Ignored.** The diner did not ask for it. Unless it is ticked by default: then `removable`, and in `option_exists`. |
| An optional group with free options | no mark | The same: ignored unless ticked by default. |
| A "without X" option anywhere | any | X is `removable` and goes in `option_exists`, whatever section 6.2 would say. The option is never read as an ingredient (Keton's rule, issues #191 and #192). |

Examples: unit table rows 6 (shawarma), 14 (burger with a side choice and a
paid cheese), 42 (cappuccino) and 60 (açaí bowl with ticked toppings).

### 6.4 When a group appears twice in one dish

Record the strongest: `core` beats `removable`, and `removable` beats
`possible`. A written ingredient outranks a guess.

Known cost: a written pita hides a possible flour in the falafel (row 5).
The diner hears "without the pita" and not "is there flour in the mix?".

### 6.5 What is not a fact

- Anything on the table that the dish's text does not name: bread, soy
  sauce, ketchup, sugar for the coffee.
- Anything the diner could add: a paid extra that is not ticked.
- How the kitchen works: a shared fryer, the oil, the pan.

---

## 7. The protein level

A level, never a number. The app shows no grams. The levels are defined by
what the dish is built from, so a labeller needs no nutrition table.

| Level | Definition | Examples |
|---|---|---|
| `high` | A full portion of a protein food is the main item: meat, poultry, fish, seafood, tofu or seitan. | steak, schnitzel, salmon fillet, shawarma plate, burger, tuna salad, stir-fried tofu |
| `medium` | A protein food is in the dish but is not the main item. Or the main item is eggs, legumes, or cheese. | Greek salad, shakshuka, omelette, hummus, pizza, sushi roll, sabich, yogurt |
| `low` | No protein food to speak of. | plain pasta, rice bowl, fries, vegetable dishes, most desserts, most dips and drinks |
| `unknown` | The text does not say enough. | soup of the day; anything that is not a dish |

Eggs as the main item are `medium`, because a menu rarely says how many.
They are `high` when the menu says three eggs or more.

---

## 8. Verdicts and rule codes

Every answer is a verdict, a rule code, and the groups responsible.

| Code | Verdict | Used by | Meaning |
|---|---|---|---|
| `N1` | `notADish` | every profile | Not food or drink. |
| `G1` `G2` `G3` | `suitable` | keto | Keton's codes, unchanged. |
| `Y1` to `Y6` | `modifiable` | keto | Keton's codes, unchanged. |
| `R1` to `R7` | `notSuitable` | keto | Keton's codes, unchanged. `R7` is delivery mode only. |
| `LG1` `LG2` `LG3` | `suitable` | low carb | Keton's code for the dish without the small carbs low carb tolerates. |
| `LY1` `LY2` `LY3` `LY5` | `modifiable` | low carb | The same. |
| `LR1` `LR2` `LR4` `LR5` `LR6` `LR7` | `notSuitable` | low carb | The same. `LR2` means a coating and a sweet glaze together. |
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

`LY4`, `LY6` and `LR3` never occur: low carb tolerates what would give them.

---

## 9. The profiles of version 1

### 9.1 The generic rule of an avoidance profile

An avoidance profile is a list of groups, its avoid-set. Look only at those
groups. The first row that matches decides.

| # | Condition | Verdict | Code | Groups responsible |
|---|---|---|---|---|
| 1 | The item is not a dish. | `notADish` | `N1` | none |
| 2 | An avoided group is `core`. | `notSuitable` | `X1` | the core ones |
| 3 | Delivery mode only: an avoided group is `removable` and is not in `option_exists`. | `notSuitable` | `X2` | those groups |
| 4 | An avoided group is `removable`. | `modifiable` | `M1` | the removable and the possible ones |
| 5 | An avoided group is `possible`. | `modifiable` | `M2` | the possible ones |
| 6 | `missing_info` is among the carb facts. | `modifiable` | `M3` | none |
| 7 | Otherwise. | `suitable` | `S0` | none |

### 9.2 Summary

| Profile | Kind | Rule |
|---|---|---|
| `keto` | carb | Keton's tree, unchanged |
| `low_carb` | carb | **proposed**: Keton's tree without the small carbs |
| `no_added_sugar` | avoidance | avoid `added_sugar`, `honey` |
| `high_protein` | goal | **proposed**: from the protein level |
| `dairy_free` | avoidance | avoid `dairy` |
| `gluten_free` | avoidance | avoid `gluten` |
| `vegetarian` | avoidance | avoid `meat`, `fish_seafood` |
| `pescatarian` | avoidance | avoid `meat` |
| `vegan` | avoidance | avoid `meat`, `fish_seafood`, `egg`, `dairy`, `honey` |
| `paleo` | avoidance | avoid `grains`, `legumes`, `dairy`, `added_sugar`, `processed_meat` |
| `whole_food` | avoidance | avoid `refined_grain`, `added_sugar`, `deep_fried`, `processed_meat` |

### 9.3 `keto`

| | |
|---|---|
| Rule | Keton's tree, exactly as it is: `derive(item_type, carb_facts, carb_flags, delivery)` in `backend/app/model/decision.py`. The facts package calls it and holds no copy. |
| Codes | Keton's: `G1` to `G3`, `Y1` to `Y6`, `R1` to `R7`, `N1`. |
| Waiter line | Keton's approved lines and hidden-carb questions (`lib/utils/constants.dart`). Unchanged. |
| Does not promise | Grams of carbs. Ketosis. Anything about the other eleven groups. |

One thing stays upstream: Keton's green guard, which turns an unsure green
into "check with the kitchen". It works on the model's probabilities, not on
facts, so it is applied before a fact record exists.

### 9.4 `low_carb` (PROPOSED, open point 2)

Low carb is looser than keto. A low-carb diner refuses the bread, the rice
and the pasta, and tolerates a breadcrumb coating or a sweet glaze.

**The rule.** Take the carb facts. Remove what low carb tolerates. Run
Keton's tree on what is left. Put `L` before the code.

| Keton's fact or flag | Keto | Low carb |
|---|---|---|
| `carb_body` (pasta, pizza, rice, hummus) | refuses | refuses |
| `in_bread`, `fixed_carb_side`, `carb_choice`, `carb_base_or_topping` | change it | change it, with the same waiter line |
| `missing_info` | ask | ask |
| `coated` alone (schnitzel) | refuses | **tolerates** |
| `sweet_or_starch_cooked_in` alone (teriyaki, honey glaze) | refuses | **tolerates** |
| `coated` **and** `sweet_or_starch_cooked_in` together | refuses | refuses (`LR2`): two small carbs make a big one |
| `sweet_sauce_separable` (sauce on the side) | change it | **tolerates** |
| `adjustable_drink` (a coffee with milk) | change it | **tolerates** |
| the three kitchen-check flags | ask | **ignores** |

| | |
|---|---|
| Waiter line | Keton's line for the same fact: "Without the bread, on a plate", "Swap the side for a ketogenic option". The second needs a low-carb wording (open point 17). |
| Guarantee | Low carb is never stricter than keto. A test checks every combination of facts, in both modes. |
| Does not promise | A number of grams. It cannot see the portion. A schnitzel and a double schnitzel read the same. |

**Alternatives.**

| | Option | For | Against |
|---|---|---|---|
| A | The rule above. **Recommended.** | Uses only facts Keton already predicts. Provably looser than keto. | "Tolerates a coating" is a judgement, not a measurement. |
| B | Low carb is keto, one switch for both. | Nothing to build. | A low-carb diner sees every schnitzel and glazed chicken as forbidden. |
| C | A carb estimate in grams and a daily budget. | The honest definition of low carb. | Needs portions and numbers. Calories and numbers are not in version 1. |

### 9.5 `no_added_sugar`

| | |
|---|---|
| Avoid-set | `added_sugar`, `honey` |
| Waiter line | "Without the sweet chili sauce". "Is sugar or a sweet sauce added?" |
| Does not promise | A sugar-free dish. Fruit, juice, milk and wine have their own sugar. Sweeteners are not seen. Sugar in a bread or a sauce is seen only when it is written or usual. |

The brief's draft avoid-set was `added_sugar` alone. Honey is added because
honey is recorded in its own group (section 5). Open point 4.

### 9.6 `high_protein` (PROPOSED, open point 3)

High protein is a goal, not an avoidance. Nothing is forbidden. The diner
wants to see where the protein is.

**The rule, when it is the only profile chosen.**

| Protein level | Dish or deal | Drink or dip |
|---|---|---|
| `high` | `suitable` (`P1`) | `suitable` (`P1`) |
| `medium` | `modifiable` (`P2`) | `suitable` (`P0`), not judged |
| `low` | `notSuitable` (`P3`) | `suitable` (`P0`), not judged |
| `unknown` | `modifiable` (`P4`) | `suitable` (`P0`), not judged |

A drink or a dip is not where a meal's protein comes from. Marking every
coffee red would only be noise.

**The rule, when it is chosen with other profiles.** It becomes a badge. It
is reported beside the verdict and never makes it worse (section 10). A
vegan who also wants protein still sees a vegan salad as suitable, without
the "high protein" badge.

| | |
|---|---|
| Waiter line (`P2`) | "Can I add a protein, or have a larger portion of it?" |
| Waiter line (`P4`) | Keton's "Ask what the dish contains". |
| Delivery mode | The same verdicts. The level describes the dish as served. |
| Does not promise | Grams. A daily target. It cannot see the portion. |

**Alternatives.**

| | Option | For | Against |
|---|---|---|---|
| A | A verdict alone, a badge when combined. **Recommended.** | One diner with one goal gets a useful traffic light. A goal never vetoes a dish. | Two behaviours to explain. |
| B | Always a badge. High protein never colours a dish. | Simplest. | A diner who chose only high protein sees every dish green. |
| C | Always a verdict, and it counts in the worst-of. | One rule. | Vegan and high protein together turn most vegan dishes red. |

### 9.7 `dairy_free`

| | |
|---|---|
| Avoid-set | `dairy` |
| Waiter line | "Without the feta". "Does it contain dairy: milk, butter, cream or cheese?" |
| Does not promise | **Not for a milk allergy** (section 13). Butter used on the grill. Traces. A shared pan. |

### 9.8 `gluten_free`

| | |
|---|---|
| Avoid-set | `gluten` |
| Waiter line | "Without the pita, on a plate". "Does it contain wheat flour, breadcrumbs or soy sauce?" |
| Does not promise | **Not for coeliac disease** (section 13). A shared fryer. Flour dust. Oats. Soy sauce the menu does not write and the dish does not usually have. |

### 9.9 `vegetarian`

| | |
|---|---|
| Avoid-set | `meat`, `fish_seafood` |
| Allowed | eggs, dairy, honey |
| Waiter line | "Without the chicken breast". "Is it made with meat or a meat stock?" |
| Does not promise | Gelatin. Rennet. A stock or a fat the menu does not name and the dish does not usually have. A shared grill. |

### 9.10 `pescatarian`

| | |
|---|---|
| Avoid-set | `meat` |
| Allowed | fish, seafood, eggs, dairy, honey |
| Waiter line | "Without the bacon". "Is it made with meat or a meat stock?" |
| Does not promise | The same as vegetarian. |

### 9.11 `vegan`

| | |
|---|---|
| Avoid-set | `meat`, `fish_seafood`, `egg`, `dairy`, `honey` |
| Waiter line | "Without the egg and the feta". "Does it contain egg or mayonnaise?" |
| Does not promise | Gelatin. Animal products in wine, beer or sugar. A shared fryer or grill. "May contain" traces. |

The three diets nest: what vegan accepts, vegetarian accepts, and what
vegetarian accepts, pescatarian accepts. A test checks it on every row.

### 9.12 `paleo`

| | |
|---|---|
| Avoid-set | `grains`, `legumes`, `dairy`, `added_sugar`, `processed_meat` |
| Allowed | meat, fish, eggs, vegetables, fruit, nuts, seeds, tahini, honey, potatoes |
| Waiter line | "Without the rice". "Does it contain legumes, soy or peanuts?" |
| Does not promise | Seed oils. Ghee is refused, though some paleo guides allow it. Potatoes are accepted, though some guides refuse them. Alcohol. Salt. |

### 9.13 `whole_food`

| | |
|---|---|
| Avoid-set | `refined_grain`, `added_sugar`, `deep_fried`, `processed_meat` |
| Allowed | whole grains, legumes, dairy, eggs, meat, fish, honey, potatoes |
| Waiter line | "Without the fries". "Is it deep-fried?" |
| Does not promise | It sees four things only. It cannot see sweeteners, stock powder, margarine, a factory-made patty or a seed oil. A "zero" drink reads suitable. |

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

Examples, all from the tests:

| Dish | Chosen | Each says | Combined |
|---|---|---|---|
| Cheeseburger in a bun | keto, dairy-free, pescatarian | `Y2`, `M1`, `X1` | `notSuitable`, `X1`, pescatarian, because of `meat` |
| Salad with cheese, croutons, maybe egg | dairy-free, gluten-free, vegan | `M1`, `M1`, `M1` | `modifiable`, `M1`, dairy-free, groups `dairy`, `gluten`, `egg` |
| Plain vegetable salad | vegan, high protein | `S0`, `P3` | `suitable`, `S0`, vegan. Badge: high protein `P3`. |
| The same salad | high protein | `P3` | `notSuitable`, `P3` |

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
| `removable`, and in `option_exists` | `modifiable` (`M1`): "choose the option without it" | `modifiable` (`M1`): the diner ticks the option |
| `removable`, not in `option_exists` | `modifiable` (`M1`): "without it, please" | **`notSuitable` (`X2`)**: there is nobody to ask |
| `possible` | `modifiable` (`M2`): ask the waiter | `modifiable` (`M2`): still a question, shown as "check with the restaurant before you order" |
| `none`, with `missing_info` | `modifiable` (`M3`) | `modifiable` (`M3`) |

Why `possible` stays `modifiable` in delivery: Keton does the same. Its
"ask" verdicts (`Y5`, `Y6`) stay yellow in `v3`. A question is not a change.
Open point 6.

| Profile | What delivery mode changes |
|---|---|
| keto | Keton's `v3`: `Y1` to `Y4` become `R7` unless `keto_option_exists`. |
| low carb | The same, on the reduced facts: `LR7`. |
| avoidance profiles | `X2`, as in the table above. |
| high protein | Nothing. |

Delivery mode is never kinder than restaurant mode. A test checks it on
every row.

`option_exists` is what makes this work. Without it, delivery mode would
have to refuse every `removable`, and a shawarma with a "plate" option
would be refused for gluten.

---

## 12. The waiter lines (draft copy)

**Draft. Not approved. Not in `constants.dart`.** The code returns actions,
not sentences (`waiter_actions`): the kind, the group and the evidence.
Wording is the owner's, as it was for Keton. Like Keton's lines, these are
said in the menu's language.

| Action | When | English | Hebrew |
|---|---|---|---|
| `without` | a `removable` group, restaurant mode | Without {evidence} | בלי {evidence} |
| `choose` | a `removable` group in `option_exists` | Choose the option without {name} | לבחור את האפשרות בלי {name} |
| `ask` | a `possible` group | the group's question, below | |
| `ask_contents` | `M3` | Ask what the dish contains (Keton's approved line) | לברר מה המנה מכילה |

| Group | Name, English | Name, Hebrew | Question, English | Question, Hebrew |
|---|---|---|---|---|
| `dairy` | dairy | מוצרי חלב | Does it contain dairy: milk, butter, cream or cheese? | יש במנה מוצרי חלב: חלב, חמאה, שמנת או גבינה? |
| `gluten` | gluten | גלוטן | Does it contain wheat flour, breadcrumbs or soy sauce? | יש במנה קמח חיטה, פירורי לחם או רוטב סויה? |
| `grains` | grains | דגנים | Does it contain flour, breadcrumbs, rice or corn? | יש במנה קמח, פירורי לחם, אורז או תירס? |
| `refined_grain` | white flour or white rice | קמח לבן או אורז לבן | Does it contain white flour or breadcrumbs? | יש במנה קמח לבן או פירורי לחם? |
| `legumes` | legumes | קטניות | Does it contain legumes, soy or peanuts? | יש במנה קטניות, סויה או בוטנים? |
| `meat` | meat | בשר | Is it made with meat or a meat stock? | יש במנה בשר או ציר בשר? |
| `fish_seafood` | fish or seafood | דגים או פירות ים | Does it contain fish, anchovy or fish sauce? | יש במנה דג, אנשובי או רוטב דגים? |
| `egg` | egg | ביצה | Does it contain egg or mayonnaise? | יש במנה ביצה או מיונז? |
| `honey` | honey | דבש | Does it contain honey? | יש במנה דבש? |
| `added_sugar` | sugar | סוכר | Is sugar or a sweet sauce added? | מוסיפים למנה סוכר או רוטב מתוק? |
| `deep_fried` | frying | טיגון | Is it deep-fried? | המנה מטוגנת בשמן עמוק? |
| `processed_meat` | sausage or cured meat | נקניק או בשר מעובד | Does it contain sausage or cured meat? | יש במנה נקניק או בשר מעובד? |

When no evidence was given, `without` uses the group's name.

---

## 13. The fixed safety wording

Gluten-free and dairy-free are **preferences**. The app is not for coeliac
disease or for allergies. This is decided and is not an open point.

The rules:

1. This wording is shown, unchanged, when a diner chooses `gluten_free` or
   `dairy_free`, and on the dish sheet of every dish judged under either.
2. The app never says a dish "is gluten-free" or "is dairy-free". It says
   that no ingredient with gluten, or no dairy, is listed.
3. No verdict colour, badge or map score may be read as a medical promise.

The wording (the sentences are fixed; the owner approves the final text):

> **English.** This app reads menus, not kitchens. Gluten-free and
> dairy-free here are preferences. Do not rely on this app if you have
> coeliac disease, an allergy or any medical diet. It cannot see
> cross-contamination, a shared fryer, or an ingredient the menu does not
> list. Always ask the restaurant.

> **Hebrew.** האפליקציה קוראת תפריטים, לא מטבחים. "ללא גלוטן" ו"ללא חלב" כאן
> הם העדפה תזונתית בלבד. אין להסתמך על האפליקציה במקרה של צליאק, אלרגיה או
> תזונה רפואית כלשהי. היא לא יודעת על זיהום צולב, על שמן טיגון משותף או על
> רכיב שלא כתוב בתפריט. תמיד כדאי לשאול במסעדה.

In the code these two profiles are `NOT_MEDICAL_PROFILES`
(`backend/app/facts/names.py`), so a screen can find them without a list of
its own.

---

## 14. The unit table

Sixty **invented** dishes of the kind Israeli restaurants serve. None comes
from a real menu. Each has its full fact record and the expected verdict
under every profile.

The table is data in `backend/tests/test_diet_profiles_table.py`. The
tables below are printed from it, and a test fails when they differ. To
print them again, from `backend/`:

```bash
uv run python -m tests.test_diet_profiles_table
```

How to read a verdict cell: the word is the verdict (`yes` is suitable,
`change` is modifiable, `no` is not suitable) and the code is the rule
(section 8).

The table covers every group in every role, every item type, every protein
level and every rule code. Tests check each of those claims.

<!-- unit-table:begin (generated from the test data, do not edit) -->

### Table A: the dishes and their fact records

A group that is not listed is `none`. The words in brackets are the
evidence. "option" means the group is in `option_exists`.

| # | Dish | Type | Groups | Protein | Carb facts | Flags |
|---|---|---|---|---|---|---|
| 1 | **סטייק אנטריקוט על הגריל**<br>*Grilled entrecôte steak* | dish | `meat` core (אנטריקוט) | high | `keto_core` | none |
| 2 | **שניצל עוף עם צ'יפס**<br>*Chicken schnitzel with fries* | dish | `gluten` core (שניצל); `grains` core (שניצל); `refined_grain` core (שניצל); `meat` core (עוף); `egg` possible (שניצל); `deep_fried` core (שניצל) | high | `keto_core`, `coated`, `fixed_carb_side` | none |
| 3 | **שניצל עוף אפוי בתנור**<br>*Oven-baked chicken schnitzel* | dish | `gluten` core (שניצל); `grains` core (שניצל); `refined_grain` core (שניצל); `meat` core (עוף); `egg` possible (שניצל) | high | `keto_core`, `coated` | none |
| 4 | **חומוס פטריות**<br>*Hummus with mushrooms*<br>חומוס, פטריות מוקפצות, טחינה | dish | `legumes` core (חומוס) | medium | `carb_body` | none |
| 5 | **פלאפל בפיתה**<br>*Falafel in a pita* | dish | `gluten` removable (פיתה); `grains` removable (פיתה); `refined_grain` removable (פיתה); `legumes` core (פלאפל); `deep_fried` core (פלאפל) | medium | `carb_body`, `in_bread` | none |
| 6 | **שווארמה הודו**<br>*Turkey shawarma*<br>הגשה לבחירה: בפיתה / בלאפה / בצלחת [בחירת חובה] | dish | `gluten` removable, option (פיתה); `grains` removable, option (פיתה); `refined_grain` removable, option (פיתה); `meat` core (שווארמה הודו) | high | `keto_core`, `carb_choice`, `keto_option_exists` | none |
| 7 | **קבב טלה על האש**<br>*Grilled lamb kebab*<br>מוגש עם טחינה ועגבנייה צלויה | dish | `gluten` possible (קבב); `grains` possible (קבב); `refined_grain` possible (קבב); `meat` core (קבב טלה) | high | `keto_core` | `check_binder` |
| 8 | **סלט יווני**<br>*Greek salad*<br>עגבנייה, מלפפון, זיתים, בצל סגול, גבינת פטה | dish | `dairy` removable (גבינת פטה) | medium | `keto_core` | none |
| 9 | **סלט קיסר עם חזה עוף**<br>*Caesar salad with chicken breast*<br>חסה רומית, קרוטונים, פרמזן, רוטב קיסר | dish | `dairy` removable (פרמזן); `gluten` removable (קרוטונים); `grains` removable (קרוטונים); `refined_grain` removable (קרוטונים); `meat` removable (חזה עוף); `fish_seafood` possible (רוטב קיסר); `egg` possible (רוטב קיסר) | high | `keto_core`, `carb_base_or_topping` | none |
| 10 | **שקשוקה**<br>*Shakshuka*<br>שתי ביצים ברוטב עגבניות ופלפלים, מוגשת עם לחם | dish | `gluten` removable (לחם); `grains` removable (לחם); `refined_grain` removable (לחם); `egg` core (ביצים) | medium | `keto_core`, `fixed_carb_side` | none |
| 11 | **פיצה מרגריטה**<br>*Pizza Margherita*<br>רוטב עגבניות, מוצרלה, בזיליקום | dish | `dairy` removable (מוצרלה); `gluten` core (פיצה); `grains` core (פיצה); `refined_grain` core (פיצה) | medium | `carb_body` | none |
| 12 | **פסטה טרייה ברוטב שמנת ופטריות**<br>*Fresh pasta in a mushroom cream sauce* | dish | `dairy` core (שמנת); `gluten` core (פסטה); `grains` core (פסטה); `refined_grain` core (פסטה); `egg` possible (פסטה טרייה) | low | `carb_body` | none |
| 13 | **פנה ארביאטה**<br>*Penne arrabbiata*<br>רוטב עגבניות חריף, שום, פטרוזיליה | dish | `gluten` core (פנה); `grains` core (פנה); `refined_grain` core (פנה) | low | `carb_body` | none |
| 14 | **המבורגר 200 גרם**<br>*200 g burger*<br>בלחמנייה, עם חסה, עגבנייה ומיונז. תוספת לבחירה: צ'יפס / סלט ירוק [בחירת חובה]. תוספת גבינה 6 ₪ [תוספת אופציונלית בתשלום] | dish | `gluten` removable (לחמנייה); `grains` removable (לחמנייה); `refined_grain` removable (לחמנייה); `meat` core (המבורגר); `egg` removable (מיונז); `deep_fried` removable, option (צ'יפס) | high | `keto_core`, `in_bread`, `carb_choice` | none |
| 15 | **המבורגר בייקון וצ'דר**<br>*Bacon and cheddar burger*<br>בלחמנייה, עם חסה ובצל | dish | `dairy` removable (צ'דר); `gluten` removable (לחמנייה); `grains` removable (לחמנייה); `refined_grain` removable (לחמנייה); `meat` core (המבורגר); `processed_meat` removable (בייקון) | high | `keto_core`, `in_bread` | none |
| 16 | **טוסט גבינה צהובה**<br>*Yellow-cheese toastie* | dish | `dairy` core (גבינה צהובה); `gluten` core (טוסט); `grains` core (טוסט); `refined_grain` core (טוסט) | medium | `in_bread` | none |
| 17 | **סביח בפיתה**<br>*Sabich in a pita*<br>חציל מטוגן, ביצה קשה, טחינה, סלט קצוץ | dish | `gluten` removable (פיתה); `grains` removable (פיתה); `refined_grain` removable (פיתה); `egg` removable (ביצה קשה); `deep_fried` core (חציל מטוגן) | medium | `keto_core`, `in_bread` | `check_coating` |
| 18 | **פילה סלמון בתנור**<br>*Oven-baked salmon fillet*<br>עם ירקות ירוקים ולימון | dish | `fish_seafood` core (סלמון) | high | `keto_core` | none |
| 19 | **מולים בחמאה ושום**<br>*Mussels in butter and garlic* | dish | `dairy` core (חמאה); `fish_seafood` core (מולים) | high | `keto_core` | `small_portion` |
| 20 | **דאל עדשים כתומות**<br>*Red lentil dal*<br>מבושל בגהי עם כורכום וכמון | dish | `dairy` core (גהי); `legumes` core (עדשים) | medium | `carb_body` | none |
| 21 | **פיש אנד צ'יפס**<br>*Fish and chips*<br>פילה בקלה מטוגן בבלילת בירה, צ'יפס | dish | `gluten` core (בלילת בירה); `grains` core (בלילת בירה); `refined_grain` core (בלילת בירה); `fish_seafood` core (בקלה); `deep_fried` core (מטוגן) | high | `keto_core`, `coated`, `fixed_carb_side` | none |
| 22 | **פאד תאי טופו**<br>*Tofu pad thai*<br>אטריות אורז, טופו, ביצה, נבטים, בוטנים | dish | `gluten` possible (פאד תאי); `grains` core (אטריות אורז); `refined_grain` core (אטריות אורז); `legumes` removable (טופו); `fish_seafood` possible (פאד תאי); `egg` removable (ביצה); `added_sugar` possible (פאד תאי) | medium | `carb_body` | none |
| 23 | **עוף בטריאקי עם אורז לבן**<br>*Teriyaki chicken with white rice* | dish | `gluten` core (טריאקי); `grains` removable (אורז לבן); `refined_grain` removable (אורז לבן); `legumes` core (טריאקי); `meat` core (עוף); `added_sugar` core (טריאקי) | high | `keto_core`, `sweet_or_starch_cooked_in`, `fixed_carb_side` | none |
| 24 | **עוף פריך ברוטב חמוץ מתוק**<br>*Crispy chicken in sweet-and-sour sauce*<br>נתחי עוף בציפוי פריך | dish | `gluten` possible (ציפוי פריך); `grains` possible (ציפוי פריך); `refined_grain` possible (ציפוי פריך); `meat` core (עוף); `added_sugar` core (חמוץ מתוק); `deep_fried` core (ציפוי פריך) | high | `keto_core`, `coated`, `sweet_or_starch_cooked_in` | none |
| 25 | **כנפיים על הגריל**<br>*Grilled chicken wings*<br>רוטב צ'ילי מתוק בצד | dish | `meat` core (כנפיים); `added_sugar` removable (צ'ילי מתוק) | high | `keto_core`, `sweet_sauce_separable` | none |
| 26 | **כנפיים חריפות**<br>*Hot wings* | dish | `gluten` possible (כנפיים חריפות); `grains` possible (כנפיים חריפות); `refined_grain` possible (כנפיים חריפות); `meat` core (כנפיים); `deep_fried` possible (כנפיים חריפות) | high | `keto_core` | `check_coating` |
| 27 | **נקניקיות מרגז עם פירה**<br>*Merguez sausages with mashed potato* | dish | `dairy` possible (פירה); `meat` core (נקניקיות מרגז); `processed_meat` core (נקניקיות) | high | `keto_core`, `fixed_carb_side` | none |
| 28 | **חמין של שבת**<br>*Sabbath cholent*<br>בשר בקר, תפוחי אדמה, שעועית, חיטה, ביצה | dish | `gluten` core (חיטה); `grains` core (חיטה); `legumes` core (שעועית); `meat` core (בשר בקר); `egg` removable (ביצה); `processed_meat` possible (חמין) | high | `carb_body` | none |
| 29 | **מג'דרה**<br>*Mujadara*<br>אורז ועדשים עם בצל מטוגן | dish | `gluten` possible (בצל מטוגן); `grains` core (אורז); `refined_grain` core (אורז); `legumes` core (עדשים); `deep_fried` removable (בצל מטוגן) | medium | `carb_body` | none |
| 30 | **קערת אורז מלא וירקות**<br>*Brown rice and vegetable bowl*<br>ירקות צלויים, טחינה | dish | `grains` core (אורז מלא) | low | `carb_body` | none |
| 31 | **סלט קינואה**<br>*Quinoa salad*<br>עשבי תיבול, שקדים, לימון ושמן זית | dish | `grains` core (קינואה) | low | `carb_body` | none |
| 32 | **חזה עוף בחרדל ודבש**<br>*Chicken breast in honey and mustard* | dish | `meat` core (חזה עוף); `honey` core (דבש) | high | `keto_core`, `sweet_or_starch_cooked_in` | none |
| 33 | **יוגורט עם גרנולה ודבש**<br>*Yogurt with granola and honey* | dish | `dairy` core (יוגורט); `grains` removable (גרנולה); `honey` removable (דבש); `added_sugar` possible (גרנולה) | medium | `keto_core`, `carb_base_or_topping` | none |
| 34 | **בקלאווה**<br>*Baklava* | dish | `dairy` possible (בקלאווה); `gluten` core (בקלאווה); `grains` core (בקלאווה); `refined_grain` core (בקלאווה); `honey` possible (בקלאווה); `added_sugar` core (בקלאווה) | low | `carb_body` | none |
| 35 | **עוגת גבינה אפויה**<br>*Baked cheesecake* | dish | `dairy` core (גבינה); `gluten` possible (עוגת); `grains` possible (עוגת); `refined_grain` possible (עוגת); `egg` possible (עוגת גבינה אפויה); `added_sugar` core (עוגת) | low | `carb_body` | none |
| 36 | **פנה קוטה**<br>*Panna cotta*<br>שמנת מתוקה, רוטב פירות יער | dish | `dairy` core (שמנת); `added_sugar` core (שמנת מתוקה) | low | `carb_body` | none |
| 37 | **חביתת ירק**<br>*Herb omelette* | dish | `egg` core (חביתת) | medium | `keto_core` | none |
| 38 | **סלט טונה**<br>*Tuna salad*<br>טונה, מיונז, בצל ירוק, סלרי | dish | `fish_seafood` core (טונה); `egg` core (מיונז) | high | `keto_core` | none |
| 39 | **רול סלמון אבוקדו**<br>*Salmon and avocado roll*<br>8 יחידות, אורז סושי, אצה | dish | `grains` core (אורז סושי); `refined_grain` core (אורז סושי); `fish_seafood` core (סלמון); `added_sugar` possible (אורז סושי) | medium | `carb_body` | none |
| 40 | **מרק בצל**<br>*Onion soup*<br>עם קרוטון וגבינה מוקרמת | dish | `dairy` removable (גבינה מוקרמת); `gluten` removable (קרוטון); `grains` removable (קרוטון); `refined_grain` removable (קרוטון); `meat` possible (מרק בצל) | low | `carb_base_or_topping` | `check_sugar_or_starch` |
| 41 | **מרק היום**<br>*Soup of the day* | dish | none | unknown | `missing_info` | none |
| 42 | **קפה הפוך**<br>*Cappuccino*<br>חלב לבחירה: רגיל / סויה / שיבולת שועל [בחירת חובה] | drink | `dairy` removable, option (חלב); `grains` removable, option (שיבולת שועל); `legumes` removable, option (סויה) | low | `adjustable_drink` | none |
| 43 | **לימונדה**<br>*Lemonade* | drink | `added_sugar` core (לימונדה) | low | `carb_body` | none |
| 44 | **קולה זירו**<br>*Cola zero* | drink | none | low | none | `gray_keto` |
| 45 | **בירה מהחבית**<br>*Draught beer* | drink | `gluten` core (בירה); `grains` core (בירה) | low | `carb_body` | none |
| 46 | **טחינה**<br>*Tahini* | dip | none | low | `keto_core` | none |
| 47 | **לבנה עם זעתר**<br>*Labneh with za'atar* | dip | `dairy` core (לבנה) | low | `keto_core` | none |
| 48 | **עמבה**<br>*Amba (pickled mango sauce)* | dip | none | low | `carb_body` | none |
| 49 | **דיל פיצה ושתייה**<br>*Pizza and drink deal*<br>פיצה משפחתית ובקבוק שתייה לבחירה | deal | `dairy` removable (פיצה); `gluten` core (פיצה); `grains` core (פיצה); `refined_grain` core (פיצה); `added_sugar` removable, option (שתייה) | medium | `carb_choice` | none |
| 50 | **סכו"ם חד פעמי**<br>*Disposable cutlery* | not_a_dish | none | unknown | none | none |
| 51 | **כרובית מטוגנת**<br>*Fried cauliflower*<br>עם טחינה ולימון | dish | `gluten` possible (כרובית מטוגנת); `grains` possible (כרובית מטוגנת); `refined_grain` possible (כרובית מטוגנת); `deep_fried` core (מטוגנת) | low | `keto_core` | `check_coating` |
| 52 | **חציל שרוף על האש**<br>*Fire-roasted aubergine*<br>טחינה גולמית, שמן זית, פטרוזיליה | dish | none | low | `keto_core` | none |
| 53 | **המבורגר טבעוני**<br>*Vegan burger*<br>קציצה מן הצומח בלחמנייה, חסה, עגבנייה, חמוצים | dish | `gluten` removable (לחמנייה); `grains` removable (לחמנייה); `refined_grain` removable (לחמנייה); `legumes` possible (קציצה מן הצומח) | medium | `in_bread` | none |
| 54 | **פיצה ללא גלוטן**<br>*Gluten-free pizza*<br>בצק ללא גלוטן, רוטב עגבניות, מוצרלה | dish | `dairy` removable (מוצרלה); `grains` core (בצק); `refined_grain` core (בצק) | medium | `carb_body` | none |
| 55 | **סלט ניסואז**<br>*Niçoise salad*<br>טונה, ביצה קשה, שעועית ירוקה, תפוחי אדמה, זיתים | dish | `fish_seafood` removable (טונה); `egg` removable (ביצה קשה) | medium | `keto_core`, `carb_base_or_topping` | none |
| 56 | **טופו מוקפץ עם ירקות**<br>*Stir-fried tofu with vegetables*<br>ברוטב סויה וג'ינג'ר | dish | `gluten` core (רוטב סויה); `legumes` core (טופו) | high | `keto_core` | `check_sugar_or_starch` |
| 57 | **תפוח אדמה אפוי**<br>*Baked potato*<br>עם שמנת חמוצה ועירית | dish | `dairy` removable (שמנת חמוצה) | low | `carb_body` | none |
| 58 | **צ'יפס**<br>*French fries* | dish | `deep_fried` core (צ'יפס) | low | `carb_body` | none |
| 59 | **בייגל סלמון מעושן**<br>*Smoked salmon bagel*<br>גבינת שמנת, בצל סגול, צלפים | dish | `dairy` removable (גבינת שמנת); `gluten` removable (בייגל); `grains` removable (בייגל); `refined_grain` removable (בייגל); `fish_seafood` core (סלמון מעושן) | medium | `keto_core`, `in_bread` | none |
| 60 | **קערת אסאי**<br>*Açaí bowl*<br>תוספות: גרנולה, דבש (מסומנות מראש, אפשר להסיר). חמאת בוטנים 5 ₪ [תוספת אופציונלית בתשלום] | dish | `grains` removable, option (גרנולה); `honey` removable, option (דבש); `added_sugar` possible (אסאי) | low | `carb_body` | none |

### Table B: the expected verdict under every profile, restaurant mode

| # | Dish | keto | low_carb | no_added_sugar | high_protein | dairy_free | gluten_free | vegetarian | pescatarian | vegan | paleo | whole_food |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Grilled entrecôte steak | yes `G1` | yes `LG1` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | yes `S0` |
| 2 | Chicken schnitzel with fries | no `R2` | change `LY1` | yes `S0` | yes `P1` | yes `S0` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` |
| 3 | Oven-baked chicken schnitzel | no `R2` | yes `LG1` | yes `S0` | yes `P1` | yes `S0` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` |
| 4 | Hummus with mushrooms | no `R1` | no `LR1` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 5 | Falafel in a pita | no `R1` | no `LR1` | yes `S0` | change `P2` | yes `S0` | change `M1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 6 | Turkey shawarma | change `Y1` | change `LY1` | yes `S0` | yes `P1` | yes `S0` | change `M1` | no `X1` | no `X1` | no `X1` | change `M1` | change `M1` |
| 7 | Grilled lamb kebab | change `Y6` | yes `LG1` | yes `S0` | yes `P1` | yes `S0` | change `M2` | no `X1` | no `X1` | no `X1` | change `M2` | change `M2` |
| 8 | Greek salad | yes `G1` | yes `LG1` | yes `S0` | change `P2` | change `M1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | yes `S0` |
| 9 | Caesar salad with chicken breast | change `Y3` | change `LY3` | yes `S0` | yes `P1` | change `M1` | change `M1` | change `M1` | change `M1` | change `M1` | change `M1` | change `M1` |
| 10 | Shakshuka | change `Y1` | change `LY1` | yes `S0` | change `P2` | yes `S0` | change `M1` | yes `S0` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 11 | Pizza Margherita | no `R1` | no `LR1` | yes `S0` | change `P2` | change `M1` | no `X1` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` |
| 12 | Fresh pasta in a mushroom cream sauce | no `R1` | no `LR1` | yes `S0` | no `P3` | no `X1` | no `X1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 13 | Penne arrabbiata | no `R1` | no `LR1` | yes `S0` | no `P3` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 14 | 200 g burger | change `Y2` | change `LY2` | yes `S0` | yes `P1` | yes `S0` | change `M1` | no `X1` | no `X1` | no `X1` | change `M1` | change `M1` |
| 15 | Bacon and cheddar burger | change `Y2` | change `LY2` | yes `S0` | yes `P1` | change `M1` | change `M1` | no `X1` | no `X1` | no `X1` | change `M1` | change `M1` |
| 16 | Yellow-cheese toastie | no `R4` | no `LR4` | yes `S0` | change `P2` | no `X1` | no `X1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 17 | Sabich in a pita | change `Y2` | change `LY2` | yes `S0` | change `P2` | yes `S0` | change `M1` | yes `S0` | yes `S0` | change `M1` | change `M1` | no `X1` |
| 18 | Oven-baked salmon fillet | yes `G1` | yes `LG1` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 19 | Mussels in butter and garlic | yes `G1` | yes `LG1` | yes `S0` | yes `P1` | no `X1` | yes `S0` | no `X1` | yes `S0` | no `X1` | no `X1` | yes `S0` |
| 20 | Red lentil dal | no `R1` | no `LR1` | yes `S0` | change `P2` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` |
| 21 | Fish and chips | no `R2` | change `LY1` | yes `S0` | yes `P1` | yes `S0` | no `X1` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 22 | Tofu pad thai | no `R1` | no `LR1` | change `M2` | change `P2` | yes `S0` | change `M2` | change `M2` | yes `S0` | change `M1` | no `X1` | no `X1` |
| 23 | Teriyaki chicken with white rice | no `R3` | change `LY1` | no `X1` | yes `P1` | yes `S0` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` |
| 24 | Crispy chicken in sweet-and-sour sauce | no `R2` | no `LR2` | no `X1` | yes `P1` | yes `S0` | change `M2` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` |
| 25 | Grilled chicken wings | change `Y3` | yes `LG1` | change `M1` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | change `M1` | change `M1` |
| 26 | Hot wings | change `Y6` | yes `LG1` | yes `S0` | yes `P1` | yes `S0` | change `M2` | no `X1` | no `X1` | no `X1` | change `M2` | change `M2` |
| 27 | Merguez sausages with mashed potato | change `Y1` | change `LY1` | yes `S0` | yes `P1` | change `M2` | yes `S0` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` |
| 28 | Sabbath cholent | no `R1` | no `LR1` | yes `S0` | yes `P1` | yes `S0` | no `X1` | no `X1` | no `X1` | no `X1` | no `X1` | change `M2` |
| 29 | Mujadara | no `R1` | no `LR1` | yes `S0` | change `P2` | yes `S0` | change `M2` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 30 | Brown rice and vegetable bowl | no `R1` | no `LR1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 31 | Quinoa salad | no `R1` | no `LR1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 32 | Chicken breast in honey and mustard | no `R3` | yes `LG1` | no `X1` | yes `P1` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` | yes `S0` | yes `S0` |
| 33 | Yogurt with granola and honey | change `Y3` | change `LY3` | change `M1` | change `P2` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | change `M2` |
| 34 | Baklava | no `R1` | no `LR1` | no `X1` | no `P3` | change `M2` | no `X1` | yes `S0` | yes `S0` | change `M2` | no `X1` | no `X1` |
| 35 | Baked cheesecake | no `R1` | no `LR1` | no `X1` | no `P3` | no `X1` | change `M2` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 36 | Panna cotta | no `R1` | no `LR1` | no `X1` | no `P3` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 37 | Herb omelette | yes `G1` | yes `LG1` | yes `S0` | change `P2` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 38 | Tuna salad | yes `G1` | yes `LG1` | yes `S0` | yes `P1` | yes `S0` | yes `S0` | no `X1` | yes `S0` | no `X1` | yes `S0` | yes `S0` |
| 39 | Salmon and avocado roll | no `R1` | no `LR1` | change `M2` | change `P2` | yes `S0` | yes `S0` | no `X1` | yes `S0` | no `X1` | no `X1` | no `X1` |
| 40 | Onion soup | change `Y3` | change `LY3` | yes `S0` | no `P3` | change `M1` | change `M1` | change `M2` | change `M2` | change `M1` | change `M1` | change `M1` |
| 41 | Soup of the day | change `Y5` | change `LY5` | change `M3` | change `P4` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` | change `M3` |
| 42 | Cappuccino | change `Y4` | yes `LG3` | yes `S0` | yes `P0` | change `M1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | yes `S0` |
| 43 | Lemonade | no `R1` | no `LR1` | no `X1` | yes `P0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` |
| 44 | Cola zero | yes `G3` | yes `LG3` | yes `S0` | yes `P0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` |
| 45 | Draught beer | no `R1` | no `LR1` | yes `S0` | yes `P0` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 46 | Tahini | yes `G2` | yes `LG2` | yes `S0` | yes `P0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` |
| 47 | Labneh with za'atar | yes `G2` | yes `LG2` | yes `S0` | yes `P0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | no `X1` | yes `S0` |
| 48 | Amba (pickled mango sauce) | no `R5` | no `LR5` | yes `S0` | yes `P0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` |
| 49 | Pizza and drink deal | no `R6` | no `LR6` | change `M1` | change `P2` | change `M1` | no `X1` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` |
| 50 | Disposable cutlery | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` | not a dish `N1` |
| 51 | Fried cauliflower | change `Y6` | yes `LG1` | yes `S0` | no `P3` | yes `S0` | change `M2` | yes `S0` | yes `S0` | yes `S0` | change `M2` | no `X1` |
| 52 | Fire-roasted aubergine | yes `G1` | yes `LG1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` |
| 53 | Vegan burger | no `R4` | no `LR4` | yes `S0` | change `P2` | yes `S0` | change `M1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` |
| 54 | Gluten-free pizza | no `R1` | no `LR1` | yes `S0` | change `P2` | change `M1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | no `X1` | no `X1` |
| 55 | Niçoise salad | change `Y3` | change `LY3` | yes `S0` | change `P2` | yes `S0` | yes `S0` | change `M1` | yes `S0` | change `M1` | yes `S0` | yes `S0` |
| 56 | Stir-fried tofu with vegetables | change `Y6` | yes `LG1` | yes `S0` | yes `P1` | yes `S0` | no `X1` | yes `S0` | yes `S0` | yes `S0` | no `X1` | yes `S0` |
| 57 | Baked potato | no `R1` | no `LR1` | yes `S0` | no `P3` | change `M1` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | yes `S0` |
| 58 | French fries | no `R1` | no `LR1` | yes `S0` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | no `X1` |
| 59 | Smoked salmon bagel | change `Y2` | change `LY2` | yes `S0` | change `P2` | change `M1` | change `M1` | no `X1` | yes `S0` | no `X1` | change `M1` | change `M1` |
| 60 | Açaí bowl | no `R1` | no `LR1` | change `M1` | no `P3` | yes `S0` | yes `S0` | yes `S0` | yes `S0` | change `M1` | change `M1` | change `M2` |

### Table C: what changes in delivery mode

Every row and profile not listed keeps its Table B verdict.

| # | Dish | Profile | Restaurant | Delivery |
|---|---|---|---|---|
| 2 | Chicken schnitzel with fries | low_carb | change `LY1` | no `LR7` |
| 5 | Falafel in a pita | gluten_free | change `M1` | no `X2` |
| 8 | Greek salad | dairy_free | change `M1` | no `X2` |
| 8 | Greek salad | vegan | change `M1` | no `X2` |
| 8 | Greek salad | paleo | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | keto | change `Y3` | no `R7` |
| 9 | Caesar salad with chicken breast | low_carb | change `LY3` | no `LR7` |
| 9 | Caesar salad with chicken breast | dairy_free | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | gluten_free | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | vegetarian | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | pescatarian | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | vegan | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | paleo | change `M1` | no `X2` |
| 9 | Caesar salad with chicken breast | whole_food | change `M1` | no `X2` |
| 10 | Shakshuka | keto | change `Y1` | no `R7` |
| 10 | Shakshuka | low_carb | change `LY1` | no `LR7` |
| 10 | Shakshuka | gluten_free | change `M1` | no `X2` |
| 10 | Shakshuka | paleo | change `M1` | no `X2` |
| 10 | Shakshuka | whole_food | change `M1` | no `X2` |
| 11 | Pizza Margherita | dairy_free | change `M1` | no `X2` |
| 11 | Pizza Margherita | vegan | change `M1` | no `X2` |
| 14 | 200 g burger | keto | change `Y2` | no `R7` |
| 14 | 200 g burger | low_carb | change `LY2` | no `LR7` |
| 14 | 200 g burger | gluten_free | change `M1` | no `X2` |
| 14 | 200 g burger | paleo | change `M1` | no `X2` |
| 14 | 200 g burger | whole_food | change `M1` | no `X2` |
| 15 | Bacon and cheddar burger | keto | change `Y2` | no `R7` |
| 15 | Bacon and cheddar burger | low_carb | change `LY2` | no `LR7` |
| 15 | Bacon and cheddar burger | dairy_free | change `M1` | no `X2` |
| 15 | Bacon and cheddar burger | gluten_free | change `M1` | no `X2` |
| 15 | Bacon and cheddar burger | paleo | change `M1` | no `X2` |
| 15 | Bacon and cheddar burger | whole_food | change `M1` | no `X2` |
| 17 | Sabich in a pita | keto | change `Y2` | no `R7` |
| 17 | Sabich in a pita | low_carb | change `LY2` | no `LR7` |
| 17 | Sabich in a pita | gluten_free | change `M1` | no `X2` |
| 17 | Sabich in a pita | vegan | change `M1` | no `X2` |
| 17 | Sabich in a pita | paleo | change `M1` | no `X2` |
| 21 | Fish and chips | low_carb | change `LY1` | no `LR7` |
| 22 | Tofu pad thai | vegan | change `M1` | no `X2` |
| 23 | Teriyaki chicken with white rice | low_carb | change `LY1` | no `LR7` |
| 25 | Grilled chicken wings | keto | change `Y3` | no `R7` |
| 25 | Grilled chicken wings | no_added_sugar | change `M1` | no `X2` |
| 25 | Grilled chicken wings | paleo | change `M1` | no `X2` |
| 25 | Grilled chicken wings | whole_food | change `M1` | no `X2` |
| 27 | Merguez sausages with mashed potato | keto | change `Y1` | no `R7` |
| 27 | Merguez sausages with mashed potato | low_carb | change `LY1` | no `LR7` |
| 33 | Yogurt with granola and honey | keto | change `Y3` | no `R7` |
| 33 | Yogurt with granola and honey | low_carb | change `LY3` | no `LR7` |
| 33 | Yogurt with granola and honey | no_added_sugar | change `M1` | no `X2` |
| 40 | Onion soup | keto | change `Y3` | no `R7` |
| 40 | Onion soup | low_carb | change `LY3` | no `LR7` |
| 40 | Onion soup | dairy_free | change `M1` | no `X2` |
| 40 | Onion soup | gluten_free | change `M1` | no `X2` |
| 40 | Onion soup | vegan | change `M1` | no `X2` |
| 40 | Onion soup | paleo | change `M1` | no `X2` |
| 40 | Onion soup | whole_food | change `M1` | no `X2` |
| 42 | Cappuccino | keto | change `Y4` | no `R7` |
| 49 | Pizza and drink deal | dairy_free | change `M1` | no `X2` |
| 49 | Pizza and drink deal | vegan | change `M1` | no `X2` |
| 53 | Vegan burger | gluten_free | change `M1` | no `X2` |
| 53 | Vegan burger | paleo | change `M1` | no `X2` |
| 53 | Vegan burger | whole_food | change `M1` | no `X2` |
| 54 | Gluten-free pizza | dairy_free | change `M1` | no `X2` |
| 54 | Gluten-free pizza | vegan | change `M1` | no `X2` |
| 55 | Niçoise salad | keto | change `Y3` | no `R7` |
| 55 | Niçoise salad | low_carb | change `LY3` | no `LR7` |
| 55 | Niçoise salad | vegetarian | change `M1` | no `X2` |
| 55 | Niçoise salad | vegan | change `M1` | no `X2` |
| 57 | Baked potato | dairy_free | change `M1` | no `X2` |
| 57 | Baked potato | vegan | change `M1` | no `X2` |
| 57 | Baked potato | paleo | change `M1` | no `X2` |
| 59 | Smoked salmon bagel | keto | change `Y2` | no `R7` |
| 59 | Smoked salmon bagel | low_carb | change `LY2` | no `LR7` |
| 59 | Smoked salmon bagel | dairy_free | change `M1` | no `X2` |
| 59 | Smoked salmon bagel | gluten_free | change `M1` | no `X2` |
| 59 | Smoked salmon bagel | paleo | change `M1` | no `X2` |
| 59 | Smoked salmon bagel | whole_food | change `M1` | no `X2` |

### Table D: why, for the boundary rows

| # | Dish | Why |
|---|---|---|
| 2 | Chicken schnitzel with fries | A fried schnitzel is deep_fried whether the kitchen uses a pan or a fryer. Its crumb coating is core gluten; the egg wash is not written, so egg is possible. |
| 3 | Oven-baked chicken schnitzel | The menu says baked, so deep_fried is none. Low carb tolerates a coating on its own. |
| 4 | Hummus with mushrooms | Tahini is in no group. Stir-fried is not deep_fried. The pita that comes to the table is not written, so it is not a fact. |
| 5 | Falafel in a pita | The pita is removable: falafel on a plate is still a dish. Flour in the falafel mix is a guess, and the written pita outranks it. |
| 6 | Turkey shawarma | A mandatory choice with one option without bread: removable, and the menu itself offers the way round, so delivery mode keeps it modifiable. |
| 7 | Grilled lamb kebab | Minced meat is often bound with breadcrumbs: ask. |
| 9 | Caesar salad with chicken breast | The chicken is laid on top, so it is removable. Caesar dressing usually holds anchovy and egg, and neither is written: possible. |
| 11 | Pizza Margherita | A pizza is put together to order, so its cheese is a topping: removable. The dough is core. |
| 12 | Fresh pasta in a mushroom cream sauce | A sauce the dish is cooked in is core. Fresh pasta is usually an egg dough: egg is possible. |
| 13 | Penne arrabbiata | A dry pasta shape has no egg: egg is none. |
| 14 | 200 g burger | The paid optional cheese is ignored: dairy is none. The side is a mandatory choice with a salad, so deep_fried is removable with an option; the bun has no option. Mayonnaise is egg. |
| 15 | Bacon and cheddar burger | A slice laid on a burger is removable, cheese or bacon. |
| 16 | Yellow-cheese toastie | Nothing a kitchen would plate is left without the bread, so here the bread is core. |
| 19 | Mussels in butter and garlic | Butter is dairy, and here the dish is cooked in it: core. |
| 20 | Red lentil dal | Ghee is made from butter: dairy, for every profile. |
| 22 | Tofu pad thai | Fish sauce, soy sauce and sugar are usual in pad thai and not written: fish_seafood, gluten and added_sugar are possible. Tofu and peanuts are legumes. |
| 23 | Teriyaki chicken with white rice | Teriyaki is soy sauce and sugar: gluten (wheat), legumes (soy) and added_sugar, all cooked in. |
| 24 | Crispy chicken in sweet-and-sour sauce | Low carb tolerates a coating or a sweet glaze, not the two together. The coating may be wheat flour or starch: possible. |
| 26 | Hot wings | Hot wings are fried in some kitchens and baked in others. |
| 27 | Merguez sausages with mashed potato | Every sausage counts as processed meat. Mashed potato usually holds butter or milk: dairy is possible. |
| 28 | Sabbath cholent | Wheat berries are a whole grain: grains and gluten, not refined_grain. A cholent often holds a sausage that is not written. |
| 29 | Mujadara | Plain rice is white rice: refined_grain. |
| 30 | Brown rice and vegetable bowl | Brown rice is a grain and not a refined one. |
| 31 | Quinoa salad | Quinoa counts as a grain, with no gluten. |
| 32 | Chicken breast in honey and mustard | Honey is its own group and is never repeated as added_sugar: no added sugar and vegan refuse it, paleo and whole food accept it. |
| 33 | Yogurt with granola and honey | Oats are not counted as gluten. Granola is usually sweetened. |
| 36 | Panna cotta | A known gap: panna cotta is set with gelatin, which no group tracks, so vegetarian reads suitable. |
| 37 | Herb omelette | An omelette fried in a pan is not deep_fried. |
| 38 | Tuna salad | Mayonnaise is egg, not dairy. Mixed into the salad it is core; spread on a bun it is removable. |
| 39 | Salmon and avocado roll | The soy sauce on the table is not part of the dish: gluten is none. Sushi rice is usually seasoned with sugar. |
| 40 | Onion soup | Onion soup is usually made on a meat stock: meat is possible. |
| 41 | Soup of the day | Nothing is known, so no group can be set. Keton's missing_info makes every avoidance profile ask. |
| 42 | Cappuccino | Each milk is one option of a mandatory choice. A known gap: every group has an option without it, yet no single milk here suits paleo. |
| 44 | Cola zero | Sweeteners are not tracked, so whole food reads suitable. |
| 46 | Tahini | Sesame is a seed: tahini is in none of the twelve groups. |
| 49 | Pizza and drink deal | A pizza has cheese unless the menu says otherwise. The drink is a choice, and one option has no sugar. |
| 53 | Vegan burger | The menu's own word wins: vegan sets meat, fish_seafood, egg, dairy and honey to none. A plant patty is usually soy or peas. |
| 54 | Gluten-free pizza | The menu's own word wins: gluten is none. It is still a preference, never a promise for coeliac disease. |
| 55 | Niçoise salad | Green beans are a vegetable, not legumes. A potato is not a grain. |
| 56 | Stir-fried tofu with vegetables | Soy sauce is brewed with wheat: gluten. Cooked into the dish it is core. Stir-fried is not deep_fried. |
| 58 | French fries | Whether the fryer is shared with breaded food is not known. |
| 59 | Smoked salmon bagel | Smoked fish is fish_seafood, never processed_meat. |
| 60 | Açaí bowl | Toppings ticked by default are in the dish, and the diner can untick them: removable with an option. The paid peanut butter is not ticked, so legumes is none. |

<!-- unit-table:end -->

---

## 15. What the facts cannot know

A menu is words. These things are not in the words, and no rule here can
recover them.

| What | Why it matters | What the app must do |
|---|---|---|
| **Seed oils and cooking fat** | Which oil the kitchen fries in. Whether the grill is brushed with butter. Paleo and whole food care. | Say nothing. Never claim "no seed oils". |
| **Cross-contamination** | A shared fryer, grill or board. Flour in the air. "May contain traces". | The safety wording (section 13). |
| **Portion size** | Grams of protein, carbs or sugar. A schnitzel and a double schnitzel read the same. | Levels and verdicts only. No number. |
| **Gelatin, rennet, fining agents** | Animal products with no group. | Say so on the vegetarian and vegan profiles (open point 13). |
| **Sweeteners and factory ingredients** | Stock powder, margarine, a ready-made patty, a "zero" drink. Whole food cares. | Say that whole food sees four things only. |
| **The kitchen's own recipe** | One kitchen binds a kebab with breadcrumbs, the next does not. | That is what `possible` is for: ask. |
| **Whether one option avoids several groups** | A cappuccino has an option without dairy, one without soy and one without oats. No single milk may avoid all three (row 42). | Accept for version 1. The facts are per group, not per option. |
| **A guess hidden by a written fact** | A written pita hides a possible flour in the falafel (section 6.4). | Accept for version 1. |
| **Today's plate** | The menu may be old. The cook may improvise. | The verdict is about the menu, and the app says so already. |
| **How much of a small ingredient** | A teaspoon of honey and a honey glaze read the same. | Roles, not amounts. |

---

## 16. Open points for the owner

Each has my recommendation. Until you answer, the code follows the
recommendation.

| # | Question | Recommendation |
|---|---|---|
| 1 | **The decision's number.** The brief says D53, but D53 is KetoClub Premium on this branch. | Call it **D64**. Rename the schema's text and the bake-off's references to match. |
| 2 | **The low-carb rule** (9.4). | **Option A**: Keton's tree without the small carbs. A coating or a glaze alone is tolerated, the two together are not. |
| 3 | **High protein** (9.6). | **Option A**: a verdict when chosen alone, a badge when combined. Drinks and dips are not judged. |
| 4 | **Honey.** Is it added sugar? | Record honey **only** under `honey`. `no_added_sugar` avoids `added_sugar` and `honey` (this changes the brief's draft set). Paleo and whole food accept honey. |
| 5 | **`option_exists`**, the new optional field. | **Keep it.** Without it, delivery mode must refuse every `removable`. The alternative is no field and a blunter delivery mode. |
| 6 | **`possible` in delivery mode.** | Keep it `modifiable`, as Keton keeps `Y5` and `Y6`. The stricter choice is `notSuitable`. |
| 7 | **`missing_info`** makes every avoidance profile ask (`M3`). | Yes. A "soup of the day" must not read suitable for a vegan. |
| 8 | **`core` or `removable`**: the four questions of 6.2. They make pizza cheese removable. | Approve them. The other choice ("baked on is core") refuses every pizza for dairy-free. |
| 9 | **Ghee and butter** are dairy for every profile, paleo included. | Yes. One fact, no exception per diet. |
| 10 | **Soy sauce** is `gluten` and `legumes`, and not `grains`. Sauces on the table are not facts. | Yes. |
| 11 | **Plants at the edges**: quinoa, buckwheat and corn are grains; potatoes are not; green beans and green peas are not legumes. | Yes. |
| 12 | **A breaded, fried item is `deep_fried`** even when the kitchen may use a pan. | Yes. The menu never says. |
| 13 | **Gelatin is not tracked.** Vegetarian and vegan cannot see it. | Accept for version 1 and say so on the two profiles. The other choice is a thirteenth group, which changes the schema and means every dish is read again. |
| 14 | **A group that appears twice**: the written one hides the guessed one (6.4). | Accept for version 1. |
| 15 | **The menu's own label wins** ("vegan", "gluten-free"). | Yes, and it is still never a medical promise. |
| 16 | **The safety wording** (section 13), and where it is shown. | Approve the text. Show it when the profile is chosen and on the dish sheet. |
| 17 | **The waiter lines** (section 12) are drafts, in both languages. Low carb also needs its own wording for "swap the side for a ketogenic option". | You write or approve them, as you did for Keton. They then move to `constants.dart`. |
| 18 | **Where the rules run.** On the server (verdicts are sent) or on the phone (facts are sent, and a change of profile needs no network). | On the phone, in Dart, with this unit table as the golden corpus both sides replay. This Python package is then the server's copy. Not built. |
| 19 | **The protein levels** are defined by what the dish is built from, with no grams (section 7). | Yes. Numbers are not in version 1. |
| 20 | **Whole food** sees four groups only. It does not avoid `grains` or `dairy`. | Yes, and the profile's text must say what it cannot see. |
| 21 | **Paleo** accepts potatoes and honey and refuses ghee. | Yes. Simple and explainable. |
| 22 | **Vegetarian** means eggs and dairy are fine. **Pescatarian** too. | Yes. They are the common meanings. |

---

## 17. Where the code is

| What | Where |
|---|---|
| The schema | `backend/app/facts/dish_facts.schema.json` |
| The names: groups, roles, profiles, avoid-sets | `backend/app/facts/names.py` |
| The record and its validator | `backend/app/facts/record.py` (`validate`, `parse`) |
| The rules | `backend/app/facts/profiles.py` (`verdict`, `combined_verdict`, `waiter_actions`) |
| The unit table, as data | `backend/tests/test_diet_profiles_table.py` |
| The tests of every rule | `backend/tests/test_diet_profiles.py` |
| The decision | `architecture.md` section 14, D64 |

The package is pure: no web framework, no HTTP, no database. Nothing calls
it yet. Keto is `app.model.decision.derive`, called and not copied; a test
replaces `derive` and checks that keto's answer changes with it.

```python
from app.facts.profiles import combined_verdict, verdict
from app.facts.record import parse

facts = parse(record)                      # raises FactsError with every broken rule
verdict(facts, "dairy_free")               # one profile
verdict(facts, "dairy_free", delivery=True)
combined_verdict(facts, ["keto", "dairy_free", "high_protein"])
```
