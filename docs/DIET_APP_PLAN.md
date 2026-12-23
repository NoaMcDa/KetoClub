# Building the diet preferences into the app

The build plan and the contracts between its parts. The rules themselves are
`docs/DIET_PROFILES.md` (D64). Where a contract here and the merged code
differ, the code is right and this file is history.

## The idea

A menu's dishes are read once into **facts** (`dish_facts.schema.json`). The
facts do not depend on who is asking. The phone turns facts plus the
person's chosen preferences into the three verdicts the menu screen already
shows. Changing a preference sends nothing and costs nothing.

- **Only keto chosen (the default):** Keton or the rule engine answers
  through `POST /v1/classify`, as today, and no facts are asked for. A build
  that names who reads the dishes (`KETOCLUB_FACTS_PROVIDER`) asks for the
  facts first, and uses the former only when there are none (D82).
- **Any other preference chosen:** the app asks `POST /v1/facts` for the
  menu's facts (once; they are cached with the menu), and computes the
  verdicts on the phone, keto included when it is one of several.
- **No facts** (no backend, no model configured, the monthly budget spent,
  offline, analysis not allowed): the menu is shown with no verdicts and a
  plain reason. The app never shows keto verdicts under another
  preference's name.

## Wire contract: `POST /v1/facts`

Request (camelCase, the Dart `Menu` JSON verbatim, the install id header
and size cap of `/v1/classify`):

```json
{"menu": { }}
```

Reply, 200:

```json
{"facts": {
  "schemaVersion": 3,
  "model": "<the extractor's id>",
  "dishes": {"<dish id>": { "item_type": "dish", "groups": { } }},
  "unread": ["<dish id>"]
}}
```

- Each value of `dishes` is one record of `dish_facts.schema.json`,
  snake_case keys included, and has passed `app.facts.record.validate`.
- `unread` lists every dish the extractor gave no valid record for. The
  two together are exactly the menu's dishes.
- `X-KetoClub-Cache` is `hit` or `miss`, as on `/v1/classify`.

Failures use the error envelope of the other routes:

| Status | Reason | When |
|---|---|---|
| 503 | `notConfigured` | `FACTS_ENGINE=off` (the default), or no key |
| 503 | `budgetSpent` | the month's money cap is reached |
| 429 | `rateLimited` | the install's bucket is empty |
| 502 | `badResponse` | the model answered nothing usable |
| 504 | `timeout` | the model did not answer in time |
| 422 | `noDishesFound`, `unsupportedLanguage`, `otherLanguage` | as `/v1/classify` |
| 413 | `payloadTooLarge` | as `/v1/classify` |

## Dart contract

| Name | File | What |
|---|---|---|
| `DietProfile` | `lib/models/diet_profile.dart` | the thirteen preferences (exists) |
| `DishFacts`, `MenuFacts` and their enums | `lib/models/dish_facts.dart` | the record, `tryFrom`/`toJson`, tolerant, never throws |
| `dietVerdict`, `combinedDietVerdict`, `dietWaiterActions` | `lib/utils/diet_rules.dart` | the port of `app/facts/profiles.py` |
| `AppSettings.dietProfiles` | `lib/services/storage/settings_store.dart` | the choice; missing or unreadable reads as `{keto}`; never empty |
| `DietPreferencesController` | `lib/state/diet_preferences_controller.dart` | the one place the choice is read and changed |

The Python rules are the source of truth here (D25 has it the other way
round for the older rules). Python exports its unit table and its answers to
`test/fixtures/diet/diet_rules.json`; a Python test fails when the file is
out of date, and a Dart test replays it.

## The parts, and what each may touch

| Part | Branch | Owns |
|---|---|---|
| 1. Rules on the phone | `claude/diet-rules-dart` | `lib/models/dish_facts.dart`, `lib/utils/diet_rules.dart`, the parity fixture and its exporter |
| 2. Facts on the server | `claude/diet-facts-route` | `backend/` only |
| 3. Choosing preferences | `claude/diet-preferences` | settings store field, controller, picker screen, Settings card, their ARB copy |
| 4. The menu by preferences | after 1, 2 and 3 | the facts client, `MenuController`, the menu screen, the Waiter Card |
| 5. The map and Recent by preferences | `claude/diet-map` | the tally below, pins, filters, a restaurant's page, Recent |

## The tally on a pin (`fit`)

A pin (`GET /v1/map/tiles/{cell}`, which leaves the key out when there is
none) and a restaurant (`GET /v1/restaurants`, null when there is none)
carry how the menu's food dishes answered the thirteen preferences:

```json
{"v": 1, "dishes": {"8191": 2, "16": 6, "131072": 1}}
```

- Each key is a bit mask in decimal. Bit *i* (0 to 12, the order of
  `Profile` and `DietProfile`) says preference *i* accepts the dish as it
  is; bit 13 + *i* says it refuses it; neither means with a change or a
  question. The value is how many dishes gave those answers.
- Under a choice, `high_protein` counts only when it is alone. A dish any
  counting preference refuses does not suit; one they all accept suits;
  any other suits with a change.
- `test/fixtures/diet/menu_fit.json`, written by
  `backend/tests/test_diet_fit.py`, pins both sides to the same counts.
- A tally with another `v` is ignored. Bump `FIT_VERSION`
  (`backend/app/facts/fit.py`) and `MenuFit.version` together when the
  list, its order or a rule changes.

The app's name does not change in any of them: the new name is not chosen.
