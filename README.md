# Komeet

**Komeet tells you what you can order in a restaurant.** It reads the menu, says
which dishes suit the way you eat, and writes the sentence to say to the waiter.

Each dish gets one of three answers:

| Answer | Meaning |
|---|---|
| **Order as it is** | The dish suits you |
| **Order with a change** | It suits you once something is left out or swapped. Komeet writes the request, such as "without the fries, please, with a salad instead" |
| **Skip** | It is built on something you avoid |

A dish that Komeet could not judge is shown as not judged. The answers are
estimates. They are not medical advice, and the app is not for allergies.

The app was called KetoClub until December 2026. The repository and the code keep
that name.

## Where things stand

- The app and its server are built and tested. **Nothing is online yet**, and no phone
  has ever run the app. The web comes first, and the app stores later
  ([D83](docs/decisions/D83.md)).
- **Keto works today. Twelve more dietary preferences are built and switched off**,
  because the model chosen to read what is in a dish has not been switched on
  ([D64](docs/decisions/D64.md), [D93](docs/decisions/D93.md)). They are: low carb, no added sugar, high protein,
  dairy-free, lactose-free, gluten-free, no shellfish, vegetarian, pescatarian, vegan,
  paleo and whole food.
- **Menus must be in Hebrew.** A menu in another language gets a notice and no answers
  ([D40](docs/decisions/D40.md)). The app itself is in Hebrew and English.
- [`docs/STATUS.md`](docs/STATUS.md) lists what is not built and what nobody has
  verified.

## Where menus come from

| Source | What it needs |
|---|---|
| Text that you paste | Nothing. It works with no server too |
| Photos of a menu, or a PDF | Komeet's server |
| A restaurant's own website, or a QR code that leads to it | Komeet's server |
| The map: restaurants whose menus people shared, or the owner added | Komeet's server |

The camera reads QR codes on phones only. In a browser, paste the link.

**Komeet does not read Wolt or 10bis**, and a link to either opens a page that says so
([D39](docs/decisions/D39.md), [D61](docs/decisions/D61.md)).

## What else the app does

- **The map** is the first page. It shows restaurants with a score, a list and filters.
- **The waiter card** shows the request in large letters, in the menu's language.
- **My places** keeps the restaurants you liked, the dishes that worked and the menus you
  opened. It stays on your device.
- **Sharing** needs a Google sign-in: you can put a menu on the map or suggest a
  correction. Reporting a mistake needs none.

## How it works

The app is written in Flutter: one code base for the web, iOS and Android. A small
Python server ([`backend/`](backend/README.md)) reads photos, PDFs and websites, and
judges menus. It uses **Keton**, a model that Komeet trained itself, or a list of word
rules. Keton is off by default. The app holds the same word rules, so pasted menus are
judged with no server and no internet.

[`architecture.md`](architecture.md) has the design. It starts with the parts, the
routes a menu takes, what is stored, and what happens when something stops.

## Run it

You need Flutter **3.50.3** and Chrome. For the server you also need Python 3.12 or
newer and [uv](https://docs.astral.sh/uv/).

```bash
git clone https://github.com/NoaMcDa/KetoClub.git
cd KetoClub
flutter pub get
flutter run -d chrome        # the app alone: paste a menu in the Scan tab
```

With the server, in a second terminal:

```bash
cd backend
cp .env.example .env         # every setting has a safe default
uv sync
uv run uvicorn app.main:app --reload --port 8000
```

```bash
flutter run -d chrome --dart-define=KETOCLUB_BACKEND_URL=http://localhost:8000
```

[`docs/RUNNING.md`](docs/RUNNING.md) has the rest: phones, reading photos (Tesseract),
Keton, builds and common problems.

## Test it

```bash
tool/check.sh       # the app
backend/check.sh    # the server
```

They run the same checks as CI.

## Read more

| For | Read |
|---|---|
| Working on the code | [`CLAUDE.md`](CLAUDE.md), then the `CLAUDE.md` in the folder you work in |
| Why something is as it is | [`docs/decisions/`](docs/decisions), indexed in [`architecture.md`](architecture.md) section 14 |
| The dietary preferences | [`docs/DIET_PROFILES.md`](docs/DIET_PROFILES.md) |
| Security and privacy | [`docs/SECURITY.md`](docs/SECURITY.md) |
| The launch | [`docs/RELEASE.md`](docs/RELEASE.md), [`docs/LAUNCH_SETUP.md`](docs/LAUNCH_SETUP.md) |
| The business plan | [`docs/BUSINESS_PLAN.md`](docs/BUSINESS_PLAN.md) |

Some code comments cite "the README" for the first word rules and the first table of
answers. They mean this file's first version, which is in git at commit `5572b2cb`. The
rules in use are in `lib/utils/constants.dart`.

## Licence

MIT. The repository has no `LICENSE` file yet.
