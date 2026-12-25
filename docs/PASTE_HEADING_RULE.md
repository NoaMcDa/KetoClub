# The paste heading rule, measured both ways (#602)

Measured on 2026-12-08 on one Windows laptop, on `claude/keton-epic` at
`8d47cc18`. The question, from the owner: does the #576 rule ("an unpriced
line between priced dishes is a heading") make dishes disappear, and what
happens to headings without it? This page holds counts and line shapes
only: no menu line is in git. The pastes, the scripts and the per-line
outcomes are in `ml/paste_602/` on the owner's machine. No model or paid
service was called.

**Answer: the rule makes no dish disappear that the parser would otherwise
keep, so it stays as it is.** It reads a few unpriced dishes as headings
(12 pasted lines at the sources' own prices, 5 distinct Wolt dishes), but
without it every one of those dishes becomes the description of the dish
above, so it is lost either way. With the rule off, the 5,580 heading lines
it reads right become descriptions of the dish above; none comes back as a
dish. No refinement removed the misses without bringing headings back, so
the code is unchanged.

## 1. The rule

`TextMenuSource` (`lib/services/menu/text/text_menu_source.dart`) and its
Python port (`backend/app/keto/text_menu.py`). In a priced paste, a line
straight after a priced dish that is unpriced, unbulleted and shaped like a
section's name (at most four words, no digit, no comma), and whose next line
is priced, is a heading when the paste lists its dishes bare, or when the
dish above already has a description and the paste's descriptions are one
line long (#576).

- **Rule on** is the code as it is.
- **Rule off** is the code before #576: that line is the description of
  the dish above.
- The older #479 rule reads the same kind of line as a heading anywhere
  else (after a blank line, a heading or an unpriced dish). It is counted
  separately and was kept on in both runs, except in section 5.

## 2. What was pasted

| Source | Menus | Dishes | Headings | Dishes with no price in the source |
|---|---|---|---|---|
| Wolt (`ml/newdata`, the 200-venue dataset, whole menus as the app maps them) | 200 | 16,852 | 2,618 | 276 (price 0 on Wolt) |
| 10bis (`ml/eval_504/menus_10bis`) | 22 | 1,689 | 227 | 6 |
| Restaurant websites (`ml/eval_504/menus_website`, the 13 kept menus) | 13 | 636 | 85 | 636 (all) |
| Photo transcriptions (`ml/eval_photos/truth`, 23, and `ml/eval_505/truth`, 11) | 34 | 814 | 153 | none recorded |

The hand transcriptions of the photos record no prices, so each of their
dishes was given a whole-shekel price between 18 and 139.

Each menu was pasted in **6 layouts**, the way a person would paste it:

- **described**: the heading on its own line, then `name price` and the
  description on the next line or lines; **bare**: the heading, then
  `name price` only.
- **tight**: no blank lines; **spaced**: a blank line before every heading;
  **mixed**: a blank line before a random half of the headings.
- Headings are plain text. A heading ending in `:` or set in `*bold*` is
  always read as a heading, so the plain one is the hard case.

And in **4 price variants**:

- **source**: the source's own prices; a dish with none is pasted without one.
- **drop15**: a seeded random 15% of the priced dishes lose their price.
- **section20**: a seeded random 20% of the sections lose all their prices.
- **none**: no dish has a price, as on most restaurant websites.

That gives 269 menus × 6 × 4 = 6,456 pastes. **The counts below are pasted
lines summed over the 6 layouts**, so each dish or heading counts once per
layout. Every pasted line knows its true role (heading, dish name or
description line), so each line's reading is checked against its role.

**Checks.** The per-line decisions come from a copy of the Python port that
also records which rule decided each line. That copy gave exactly the port's
menu on all 6,456 pastes, and the port gave exactly the Dart parser's menu
on all 6,456 pastes (categories, dish names and descriptions), run through a
throwaway Dart test on `8d47cc18`. So the counts are the app's own behaviour.

## 3. Results at the sources' own prices

| Source | Dish lines (no price) | Rule on: dish lines read as headings by the rule | Rule off: of those, kept as dishes | Heading lines | Rule on: headings the rule reads right | Rule off: those headings read as | Rule on: description lines read as headings by the rule |
|---|---|---|---|---|---|---|---|
| Wolt | 101,112 (1,656) | 12 | 0 (all 12: the description above) | 15,708 | 4,746 | 4,746 descriptions, 0 dishes | 1,890 of 50,184 |
| 10bis | 10,134 (36) | 0 | – | 1,362 | 492 | 492 descriptions, 0 dishes | 30 of 4,263 |
| Websites | 3,816 (3,816) | 0: no prices, so the rule never runs | – | 510 | 0 | – | 0 |
| Photos | 4,884 (0) | 0 | – | 918 | 342 | 342 descriptions, 0 dishes | 39 of 1,263 |
| **All** | 119,946 (5,508) | **12** | **0** | 18,498 | **5,580** | **5,580 descriptions, 0 dishes** | 1,959 of 57,039 |

The 12 lines are 5 distinct dishes in 4 of the 200 Wolt venues. Each has
price 0 on Wolt, is two or three Hebrew words long, and sits between priced
dishes. The #479 rule reads 3 more dish lines as headings, in both runs.

## 4. Results with dishes that have no price

| Variant | Source | Dish lines with no price | Rule on: dish lines read as headings by the rule | Rule off: of those, kept as dishes | Headings the rule reads right (rule off: descriptions) | Description lines read as headings by the rule |
|---|---|---|---|---|---|---|
| drop15 | Wolt | 16,732 | 4,223 | 0 | 3,915 | 1,532 |
| drop15 | 10bis | 1,538 | 481 | 0 | 432 | 86 |
| drop15 | Photos | 744 | 248 | 0 | 254 | 34 |
| drop15 | **All** | 22,830 | **4,952** | **0** | **4,601** | 1,652 |
| section20 | Wolt | 21,310 | 39 | 0 | 3,222 | 1,169 |
| section20 | 10bis | 1,932 | 24 | 0 | 395 | 23 |
| section20 | Photos | 1,308 | 6 | 0 | 212 | 39 |
| section20 | **All** | 28,366 | **69** | **0** | **3,829** | 1,231 |
| none | All | 119,946 | 0: the rule never runs | – | 0 | 0 |

The website menus have no prices in any variant, so they add nothing here.

With 15% of prices gone, the rule reads 4,952 unpriced dish lines as
headings. With the rule off, all 4,952 are glued to the dish above as its
description instead, and none is kept as a dish. A whole unpriced section
(section20) costs few dishes: inside the section there is no priced dish
above for the rule to start from. In every variant, with the rule off, the
headings come back as descriptions, never as dishes.

## 5. The #479 rule, measured the same way

The #479 rule reads 3 dish lines as headings at the sources' prices (783 in
drop15, 50 in section20). Turning it off as well brings back 8,096 heading
lines as dishes at the sources' prices (3,612 become 11,708), and 6,920 in
drop15. It stays too.

## 6. Refinements tried

Each was run through the same harness, as a change to the #576 branch only,
and compared line by line with the rule as it is.

| Candidate | Dish lines saved | Headings brought back | Verdict |
|---|---|---|---|
| A paste with at least two headings after a blank line heads no section straight after a priced dish: the line is a **dish** | Spaced pastes: 1,480 of 1,971 dish lines read as headings (drop15), 3 of 5 (source). Mixed: 1,406 and 3. Tight: none | Spaced: 0. **Mixed: 1,754 (source), 1,357 (drop15), as dishes.** It also turns 520–641 short descriptions in spaced pastes into dishes | Fails |
| The same gate, but the line is the **description above** (the pre-#576 reading) | 0: the dishes become descriptions | Mixed: 1,754 (source), 1,357 (drop15), as descriptions | Fails |
| The rule only for lines of **at most two words** | 0 kept as dishes: 8 of the 15 dish lines read as headings (source) and 2,076 of 5,859 (drop15) become descriptions instead | 730 (source), 592 (drop15), as descriptions | Fails |

Why nothing works: in a pasted menu an unpriced dish and a section's name
have the same shape, a short unpriced line between priced lines. Among the
lines the rule reads as headings in tight pastes, headings are 1 word long
57% of the time, 2 words 30% and 3–4 words 13%. Unpriced dishes (drop15)
are 1 word 12%, 2 words 46% and 3–4 words 42%. Both are about 97% Hebrew.
Any cut on length costs headings. Blank lines tell them apart only if every
section is set off by one, and the parser cannot tell such a paste from one
that sets off only some of its sections.

## 7. Recommendation

**Keep the rule as it is; no code change.** It loses no dish that the parser
would otherwise keep, and it reads 5,580 heading lines right (4,601 with 15%
of prices missing) that would otherwise be glued to the dish above.

What is left is not this rule's to fix, but the owner may want issues for it:

1. **An unpriced dish between priced ones is lost either way**: as a
   heading with the rule, as the dish above's description without it (12
   lines at the sources' prices, 4,952 with 15% missing). The paste holds
   nothing to tell it from a heading. A `:` after a heading, or bold, always
   makes the heading certain.
2. **The rule's real cost is descriptions, not dishes.** At the sources'
   prices it reads 1,959 of 57,039 description lines (3.4%) as headings,
   1,890 of them in Wolt menus. Without the rule, all of them read right.
   1,422 are the short last line of a description that runs over several
   lines, mostly in pastes where most descriptions take one line. 537 are
   a short description of one line, mostly in pastes that list most of
   their dishes bare.
3. **Headings the parser misses in both runs**: 3,612 heading lines are
   read as dishes at the sources' prices, rule on or off. By the first
   reason that applies:
   - 1,434 start with an emoji or a symbol, which the parser takes for a
     bullet, and the heading rules skip bulleted lines.
   - 1,089 are followed by an unpriced line.
   - 660 are in a paste with too few prices to count as priced.
   - 364 are longer than four words.
   - 65 hold a digit or end in a number.
4. **Pastes with no prices**, which is every website menu here: the rule
   never runs, and 18,439 of 18,498 heading lines are read as dishes, with
   or without it.

## Since then (D108, 2026-12-25)

The rules measured here did not change. What changed is around them: a heading with
nothing under it is kept as a dish that was not read, a price on its own line marks a
dish, and in a menu without prices whose groups are each one dish, a line alone is a
dish. The counts above were not measured again.
