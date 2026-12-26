# Deploying the backend to Google Cloud Run, with a cost cap (#666)

Written 2026-12-12. **Nothing has been deployed.** No Google Cloud project
was reachable when this was written: the scripts were run only against a
stand-in `gcloud` (`deploy/cloud-run/tests/smoke_test.sh`), and the image
was built and started only on a Linux machine (see "What is verified and
what is not"). Every Google figure below was read on the page linked next to
it on 2026-12-12; a figure marked **estimate** is arithmetic, not a
measurement.

Hosting starts on Cloud Run with Firestore in me-west1 (the owner's
decisions of 2026-12-13, `docs/BUSINESS_PLAN.md`); there is still no Google
Cloud project. `docs/KETON_HOSTING_FIT.md` is why Cloud Run was the first
candidate.

**The owner's launch decisions of 2026-12-16** (`architecture.md` D60) are
the scripts' defaults: a budget of **$10 a month**, and a kill switch that
**shuts the service down** when it is reached (reversible, billing stays
linked; section 1); **App Check in `monitor`** at launch and
`enforce-writes` about two weeks later (section 15); and the web build on
**Firebase Hosting** (D65), whose origins the backend's CORS admits
(`docs/DEPLOY_WEB.md`). Each stays overridable from the environment.

## 1. How the cap works, in short

There are three layers, and only together do they make a ceiling:

1. **At most one instance** (`--max-instances 1`, `deploy/cloud-run/config.sh`).
   This bounds how fast money can be spent: one instance of 1 vCPU and
   2 GiB, busy every second, costs about **$0.104 an hour**, so the worst
   month is about **$70** (section 3). It also keeps the in-memory rate
   limiters and the Keton bundle single (#537). Google says the maximum
   "can be exceeded for a brief period" in a traffic spike
   ([max instances](https://docs.cloud.google.com/run/docs/configuring/max-instances)).
2. **A monthly budget with email alerts at 50%, 90% and 100%**: **$10 a
   month**, the owner's choice of 2026-12-16 (`BUDGET_AMOUNT` and
   `BUDGET_CURRENCY` in `config.sh`). **A budget on its own only warns**: "Setting an alerts-only
   budget doesn't automatically cap Google Cloud ... usage or spending"
   ([budgets](https://docs.cloud.google.com/billing/docs/how-to/budgets)).
3. **A kill switch** that acts when the month's cost reaches the budget:
   Cloud Billing publishes the budget's status to a Pub/Sub topic "multiple
   times per day"
   ([programmatic notifications](https://docs.cloud.google.com/billing/docs/how-to/budgets-programmatic-notifications)),
   and a small Cloud Run function on that topic (`deploy/cloud-run/kill_switch/`)
   **shuts the service down**: it closes it to the public, so every request
   is refused before it starts an instance and the service scales to zero.
   Reversible with `reopen_service.sh`; nothing is deleted and billing stays
   linked (the owner's choice, D60). Google's documented alternative,
   **disabling billing for the project**
   ([disable billing with notifications](https://docs.cloud.google.com/billing/docs/how-to/disable-billing-with-notifications)),
   is still in the scripts as an explicit override the owner decided against
   (section 8).

**It is a near-cap, not an exact one.** Google is explicit: "There's a delay
between incurring costs and receiving budget notifications, so you might
incur additional costs", and "Following the steps in this example doesn't
guarantee that you won't spend more than your budget"
([disable billing](https://docs.cloud.google.com/billing/docs/how-to/disable-billing-with-notifications));
"it may take several hours before you receive the first ... notification"
([programmatic notifications](https://docs.cloud.google.com/billing/docs/how-to/budgets-programmatic-notifications)).
Google says costs are typically there "within a day, but can sometimes take
more than 24 hours" ([cost history](https://docs.cloud.google.com/billing/docs/how-to/view-history)).
Layer 1 is what keeps the overshoot small: while the notification is late,
the service can spend at most about $0.10 an hour of compute, so a delay of
a full day is about $2.50 past the budget (**estimate**): a bad month is
about **$12.50**.

**A real attack can pass that.** One instance limits the computing, not the
data sent out ($0.15 per GiB) nor the Firestore reads ($0.03 per 100,000).
Two **estimates** for one day before Google notices:

- One address at its limit, 600 stored menus of 40 KB a minute: about 32 GiB,
  about **$5 a day**.
- Many addresses together, 200 such answers a second (a guess at what one
  processor can send, not measured): about 640 GiB, about **$100 a day**.

What makes it smaller, at no cost: stay in the Free Trial for its 90 days
(below), read the 50% and 90% emails the same day, and if something looks
wrong close the server by hand at once (section 7).

**During Google's Free Trial nothing is charged at all**, so do not press
"Activate" or "Upgrade" before you must. A new account gets
90 days and $300 of credit; it is not billed during the trial, and if it is
not upgraded "Resources are stopped" when the credit or the 90 days run out
([free features](https://docs.cloud.google.com/free/docs/free-cloud-features)).
The cap matters from the day the account is upgraded to a paid one. The credit does
not pay for a hosted model (section 18): the same page excludes partner models such
as Claude, and all of Agent Platform for a trial started from 2026-11-16 on (D81).

## 2. What the service is set to, and why

All of these are in git: `deploy/cloud-run/config.sh` (the cap's values are
`readonly` constants there, not read from the environment) and the flags in
`deploy/cloud-run/deploy_service.sh`.

| Setting | Value | Why |
|---|---|---|
| Maximum instances | **1** (`--max-instances 1` on the revision and `--max 1` on the service) | The cap (layer 1); one set of rate limiters and one Keton bundle (#537) |
| Minimum instances | **0** | Nothing runs, and nothing is billed, while no request is served. The price of it is a cold start (section 6) |
| Billing | **Request-based** (`--cpu-throttling`) | "CPU is only allocated during request processing"; instances are charged "only when they process requests, when they start, and when they shut down" ([billing settings](https://docs.cloud.google.com/run/docs/configuring/billing-settings)). Idle time between requests is free |
| CPU, memory | **1 vCPU, 2 GiB** | Keton peaks at about 1.1 GiB resident and 1.8 GiB committed (`docs/KETON_HOSTING_FIT.md`, #532); more than 1 GiB needs at least 1 vCPU |
| Concurrency | **8** requests per instance | Keton runs one menu at a time anyway (`MODEL_MAX_CONCURRENT_INFERENCES=1`) and queues the rest in the process until `KETON_DEADLINE_SECONDS` (45 s); the light routes run beside it. 8 also bounds the request bodies in memory (8 scans of 24 MiB = 192 MiB) |
| Request timeout | **300 s** (Cloud Run's default) | Above the app's longest wait, 120 s (`analysisRequestTimeout`). A keto text menu waits 15 to 59 s, by its dishes (`ketoAnswerWait`, D112), and then the device answers |
| Startup CPU boost | **On** | A faster cold start: extra CPU while the instance starts and for 10 seconds after. The bundle loads after the start (D88). It is not free: that time is billed as 2 vCPU ([CPU](https://docs.cloud.google.com/run/docs/configuring/cpu)), at the usual price. 50 starts a day of 15 s add about 37,500 vCPU-seconds a month, inside the free 180,000 |
| Execution environment | **gen2** | Full Linux compatibility, chosen for CPU-heavy work; not measured against the default; open decision (section 10) |
| Region | **me-west1 (Tel Aviv)** | Nearest the users; a **Tier 1** region, and the free tier is "applied as a spending based discount using Tier 1 pricing" ([pricing](https://cloud.google.com/run/pricing)) |
| Access | **Public** (`--allow-unauthenticated`, ingress all) | The app calls it with no credentials (D25). The kill switch removes this public access to shut the service down and stop the bill |
| Identity | `ketoclub-backend@…` with **three project roles, `roles/datastore.user`** (D47), **`roles/firebaseauth.viewer`** (#762) and **`ketoclubAccountDeleter`**, a role of ours that holds `firebaseauth.users.delete` alone (#811; neither of the last two with `FIREBASE_PROJECT_ID=''`) | Not the default compute account; it can read and write Firestore's documents (not its rules, indexes or settings), look up a signed-in user (to see whether the sign-in was revoked) and read the secrets below. It can delete a sign-in, which it does only when its owner deletes the account |
| `CLASSIFIER_ENGINE`, `MODEL_BUNDLE_*` | `keton`, the bundle in the image at `/srv/bundle/keton`, pinned by version (0.5.1) and sha256 | The serving bundle (`docs/KETON_0_5_1.md`). An image built with `NO_BUNDLE=1` deploys with `off` (the rule engine) |
| `MODEL_THREADS` | 1 | Measured for one vCPU (#532). One dish a run and one inference at a time are constants of the backend (#552, D74) |
| `KETON_BACKGROUND_TAIL` | **false** | The second pass (D38) works after the answer is sent, when request-based billing gives the instance no CPU. Open decision (section 10) |
| `STORE_BACKEND`, `FIRESTORE_PROJECT`, `FIRESTORE_DATABASE` | `firestore`, the project, `(default)` (D47) | Cloud Run's file system is in memory and "doesn't persist when the instance stops" (`docs/KETON_HOSTING_FIT.md`), so the shared menus, the map's tiles, the analysis cache and the prediction log live in Firestore, in me-west1 beside the service. The backend is Firestore's only reader and writer; its rules deny every client. `deploy_service.sh` stops if the database does not exist yet |
| `PREDICTION_LOG_ENABLED` | `true` | Keton's prediction log (#535): one document per fresh Keton answer, deleted by Firestore's TTL policy 90 days on (D47). It replaces the MongoDB log and its secret |
| `MENU_STORE_WRITES_PER_HOUR`, `MENU_STORE_WRITES_PER_DAY` | **500**, **3,300** (constants in `config.sh`) | Every menu-store write, every client together (D56). 3,300 uploads of at most 6 Firestore writes each stay inside the free 20,000 writes a day (D60; section 3) |
| `TESSERACT_CMD` | `tesseract` (installed in the image, with the `tessdata_best` models for Hebrew and English, #571) | So `/v1/scan` reads photographs (D33). `TESSDATA_DIR` stays unset: the server then reads the image's `/srv/tessdata_best` |
| (a constant, D74) `OCR_PAGE_TIMEOUT_SECONDS` | **60** | How long Tesseract may spend on one page; a page past it adds nothing to the scan. With `tessdata_best`, now the default reader (#571, #729), the slowest page measured took **19 s on a quiet desktop core**, and under load 7 of 232 page reads passed 30 s. A Cloud Run vCPU is likely slower than a desktop core (not measured), so 30 would drop dense pages here. The app waits 120 s for a whole scan, so a scan with several slow pages can still run out of the app's time first |
| `ALLOWED_HOSTS` | The service's run.app host names, found by the script, plus `EXTRA_ALLOWED_HOSTS` | The backend refuses any other `Host` (#271) |
| `CORS_ORIGIN_REGEX` | `^https://ketoclub-web\.(web\.app|firebaseapp\.com)$`, plus `WEB_DOMAIN` when set (`config.sh`) | The web build is served by Firebase Hosting (D65, `docs/DEPLOY_WEB.md`): its two addresses and its custom domain. `WEB_PROJECT` is the web app's own Google project (`ketoclub-web` unless Google gave another id); an exported `CORS_ORIGIN_REGEX` replaces it whole. https only; no localhost |
| `FIREBASE_PROJECT_ID` | This project (`config.sh`) | Firebase is added to the same Google Cloud project (`docs/ACCOUNTS_SETUP.md`, step 1): sign-in and App Check tokens are checked against it. Until Firebase is set up nobody has a token, so the account routes refuse every sign-in and App Check counts every write `missing`. `FIREBASE_PROJECT_ID=''` with `APP_CHECK_MODE=off` deploys with no Firebase at all |
| `APP_CHECK_MODE` | **`monitor`** (`config.sh`) | The owner's decision of 2026-12-16 (D60): count every write's App Check token and refuse nothing at launch; `enforce-writes` about two weeks later (section 15). `deploy_service.sh` stops on an unknown mode, and on any mode but `off` with no Firebase project, as the server would |
| `ADMIN_TOKEN` | From Secret Manager, only if the secret `ketoclub-admin-token` exists | Never in an environment file or in git. Secret Manager's free tier is 6 active secret versions ([free features](https://docs.cloud.google.com/free/docs/free-cloud-features)) |
| `FACTS_ENGINE`, `FACTS_MODEL`, `FACTS_MONTHLY_BUDGET_USD` | **`off`**, none, 7, which is also the most the script accepts (`config.sh`, D65) | Dish facts from a paid model (D64), and hard photos (D107). The model's key is mounted from Secret Manager only when the engine is not `off`; a model of this project has none (D75). Section 18 |
| `HISTORY_SYNC` | **`false`** (`config.sh`) | The sync between devices (D104). `deploy_service.sh` refuses it with no `FIREBASE_PROJECT_ID`. It stays off for now: section 17 |

The image is the backend's own, `backend/Dockerfile` (#171, #540;
`backend/README.md`, "The container image"); the stopgap that used to sit
in `deploy/cloud-run/` is gone. Its build fetches and verifies the bundle
itself and stops on any mismatch. It runs one uvicorn worker as uid 10001,
listens on `$PORT` (8080 by default, Cloud Run's), holds Tesseract with
the `tessdata_best` models for Hebrew and English (pinned by sha256, #571;
fetched from GitHub by the build), and holds neither `torch` nor `transformers` (the build
fails if either is there). Its Docker `HEALTHCHECK` is for other hosts:
Cloud Run ignores it, and `deploy_service.sh` keeps Cloud Run's default
startup probe, a TCP connection to the port. The server accepts it before the
bundle is verified and loaded (D88): the map answers at once, and a menu that
needs Keton waits for the load. With request-based billing the load has CPU only
while some request is open.
**No backend default changed** for this deployment: everything above is a
setting the backend reads. The store (`STORE_BACKEND`) defaults to SQL, so a
local backend and every test are unchanged (D47).

## 3. What it costs

### Prices (request-based billing, Tier 1; read 2026-12-12)

From [Cloud Run pricing](https://cloud.google.com/run/pricing):

| | Price | Free each month |
|---|---|---|
| CPU, while serving | $0.000024 per vCPU-second | 180,000 vCPU-seconds |
| Memory, while serving | $0.0000025 per GiB-second | 360,000 GiB-seconds |
| Requests | $0.40 per million | 2 million |
| Billing granularity | "rounded up to the nearest 100 millisecond" | |

The free tier "is aggregated across projects by billing account and resets
every month". At 1 vCPU and 2 GiB both free allowances last **50 hours of
busy instance time a month**. Requests "denied by IAM are not billed", which
is what the kill switch's default relies on.

Outbound data goes through the Premium tier "charged at Google Cloud
networking pricing"; to the Middle East that is **$0.15 per GiB** after the
first GiB ([network pricing](https://cloud.google.com/vpc/network-pricing)).
Artifact Registry stores 0.5 GB a month free; Cloud Build gives 2,500
build-minutes; Pub/Sub 10 GiB of messages
([free features](https://docs.cloud.google.com/free/docs/free-cloud-features)).

**Firestore (D47)** has a free quota each day: 50,000 document reads,
20,000 writes, 20,000 deletes and 1 GiB stored (the figures of the
owner-approved Firestore plan, 2026-12-13; not re-read on Google's pricing
page for this guide). What one screen costs, pinned by a test
(`backend/tests/test_map_read_budget.py`): opening the map (3 by 3 tiles) at
most 9 reads and none again for 10 minutes on the same instance; a zoomed
out cluster cell 1; a restaurant page 2; a stored menu 1; an upload 4 to 6
reads and as many writes. **Not bounded by the instance cap**: Firestore's
operations are billed per document, so a flood of map reads past the free
quota is billed until the kill switch closes the service (closing it stops
the reads too, since only the service reads Firestore). Not estimated here.

**Writes have a cap of their own (D56, #705, D74).** What people write to the
store spends one server-wide cap: an upload to `POST /v1/menus`, the copy
`/v1/website-menu` keeps, a suggestion, a report, a confirmation, a saved
profile, and a fresh Keton answer that is kept. A write that needs no account
may fill half of it only:
`MENU_STORE_WRITES_PER_HOUR` **500** and `MENU_STORE_WRITES_PER_DAY`
**3,300**, set by `deploy_service.sh` from `config.sh`. The owner chose a cap
by Firestore's free quota of 20,000 writes a day (her 5,000 was an
example; D60 amends D56): an upload writes 4 to 6 documents, so a day at
the cap is **13,200 to 19,800 writes**, inside the quota even at 6. An upload whose menu the analysis cache does not hold adds one
cache write (D55), and with `PREDICTION_LOG_ENABLED` one prediction
document. Past the cap an upload is 429 `storeRateLimited`, and a website
read or an analysis is answered without being stored. At 80% of either window the backend
logs one warning line, `menus store writes near cap window=<hour|day>`, the
line to match when an alert is wanted (section 12). The cap lives in the
instance's memory, like every limit below.

### The worst month (issue #666's figure, recomputed)

One instance busy every second of the month, at 1 vCPU and 2 GiB:

| | 30 days | 31 days |
|---|---|---|
| CPU: 2,592,000 s (2,678,400 s) × $0.000024, less 180,000 free | $57.89 | $59.96 |
| Memory: 5,184,000 GiB-s (5,356,800) × $0.0000025, less 360,000 free | $12.06 | $12.49 |
| **Compute, worst case** | **$69.95** | **$72.45** |

`docs/BUSINESS_PLAN.md` (on another branch) says "about $70"; that holds.
**Not bounded by the instance cap:** outbound data (each request's answer;
section 1 says how much an attack could cost), image storage over 0.5 GB (about $0.01 a month for one image with the
bundle, **estimate**), and the kill switch's own few invocations a day
(inside the free tier). A flood of requests that each fetch a large answer
could add data charges the single instance does not limit; the budget and
the kill switch are what stop those.

### Expected cost by use (**estimates**)

Assumptions, each an estimate: **20 s of billed instance time per uncached
analysis** (a real 60-dish Wolt menu took 10.3 s on one thread of the #532
desktop; #532 guesses a cloud vCPU is up to twice as slow; the median Wolt
menu has 59 dishes, `docs/KETON_BUDGET.md`); **every analysis uncached** (in
practice a menu already analysed in the last 7 days costs milliseconds);
cold starts of **15 s** (bundle load and checksum, Python start; not
measured); **40 KB** of answer per analysis (a 56-dish `/v1/classify` answer
measured 36 KB here); 30-day months. Nobody has measured Keton on a Cloud
Run vCPU (section 9).

| Analyses a day | Busy hours a month | Within the free 50 h? | Compute | Data out | **Total a month** |
|---|---|---|---|---|---|
| 100 (+50 cold starts a day) | 23 | yes | $0 | $0.02 | **about $0** |
| 300 (+40 cold starts) | 55 | just over | $0.52 | $0.05 | **about $0.60** |
| 1,000 (+20 cold starts) | 169 | no | $12.45 | $0.17 | **about $13** |
| 10,000 | 1,667 wanted, **720 possible** | no | $69.95 (the cap) | $1.72 | **about $72** |

At 10,000 a day the one instance is saturated: it can analyse about
**4,300 menus a day** at 20 s each, and the rest are answered with the rule
engine (section 5), so the bill stops at the cap while the quality of the
answers drops. The free tier covers about **9,000 analyses a month (300 a
day)**. Requests stay inside the free 2 million at every level shown.

## 4. The rate limits the backend already has

`backend/README.md`, "The five limits", lists the five that count requests,
writes or money (D74). The rows below add the constants that bound one request.
The deploy sets the write cap and the model's budget only.

| Limit | Value | What happens past it |
|---|---|---|
| Light reads per network address (the map's tiles, clusters and search by name, one restaurant, stored menus, a scan's status, the health check, the other cheap `GET`s) | 600 a minute (`IP_LIGHT_RATE_LIMIT_PER_MINUTE`, D59) | 429 |
| Every other request per network address (analyses, scans, website reads, text menus, the area list `GET /v1/restaurants` (#763), the street search, every write, the operator's `/v1/admin` routes) | 120 a minute (`IP_RATE_LIMIT_PER_MINUTE`, D52, D59) | 429 |
| Rule engine at once | One part (40 dishes) of one menu | The request waits its turn |
| Dishes in one menu | 2,000 (`CLASSIFY_MAX_DISHES`) | 413 `tooLarge`; the app's own rule engine answers |
| Keton inferences at once | 1 (`MODEL_MAX_CONCURRENT_INFERENCES`) | The request waits its turn |
| Wait for an inference | 45 s (`KETON_DEADLINE_SECONDS`) | The rule engine answers, stamped `timeout` |
| Dishes Keton reads per menu | 110 (`KETON_MAX_DISHES`, D59; was 100) | The rest get the rule engine's verdict; measure it on Cloud Run (step 11) |
| Store writes, every client together (D56, D74) | 500 an hour, 3,300 a day (`MENU_STORE_WRITES_PER_*`) | 429 `storeRateLimited`; a website read or an analysis is answered and not stored |
| Website fetches, every client together | 6 a minute per site | 429 `siteRateLimited` |
| Street searches, every client together | 60 a minute | 429; the app asks Photon itself |
| Wrong admin passwords from one address | 5 in 15 minutes | 429 for 15 minutes |
| Scans read at once | 1 (`SCAN_MAX_CONCURRENT_READS`) | 2 more wait (`SCAN_MAX_WAITING`), 30 s at most; then 503 `busy` |
| One scan's time, its wait included | 75 s (`SCAN_DEADLINE_SECONDS`) | The pages read by then are the answer; 504 `timeout` with no dish |
| Body sizes | `/v1/classify` 768 KiB, `/v1/menus` 1 MiB, `/v1/scan` 6 pages of 3 MiB | 413 |

**These live in the instance's memory**, the model's budget excepted, so they
start again from zero after every scale to zero (a day cap is really "per
instance lifetime"; #172 is the persistent limiter), and nothing counts a
person: someone with many addresses gets many shares. The instance cap and the
kill switch are what bound the bill.

## 5. What happens to traffic above the cap

| Situation | What the caller gets | What the app does |
|---|---|---|
| More than one menu needs Keton at once | Waits up to 45 s for the one inference slot, then the rule engine's answer (200) | Shows it, labelled "rules" |
| More than 8 requests at once on the one instance | Cloud Run holds the request briefly, then answers 429 "no available container instances" ([max instances](https://docs.cloud.google.com/run/docs/configuring/max-instances)) | Reads the non-JSON 429 as `backendUnreachable` and answers with the device's rule engine (D25, D32) |
| No instance running (after 15 idle minutes) | A cold start. The map and the other light routes wait for the server's own start only. A menu that needs Keton also waits for the bundle to load, inside the 45 s of the first row, then gets the rule engine's answer (D88) | Waits 15 to 59 s, by the menu's dishes (D112), then the device's rule engine |
| The kill switch closed the service | 403 from Google, before the backend (not billed) | `backendUnreachable`: the device's rule engine for menus, the device's reader for website menus; **scans have no device fallback** and fail until the service reopens |
| Billing disabled (the other mode) | The service is stopped | As above |

The backend is an accelerator, never a dependency (D11): every text menu
still gets an answer when it is closed.

## 6. Step by step, from Cloud Shell

Cloud Shell is a free Linux shell in the browser with `gcloud`, `git`,
Python and Docker installed, and 5 GB of home directory that persists
([Cloud Shell](https://docs.cloud.google.com/shell/docs/how-cloud-shell-works)).
Open it from the `>_` button at the top of <https://console.cloud.google.com>.

**Decided** (2026-12-16, D60): the budget is $10 a month and the kill
switch shuts the service down; both are the scripts' defaults. If the
billing account bills in another currency than US dollars, have the amount
in that currency ready (step 7).

### The one command (D71)

```bash
git clone https://github.com/NoaMcDa/KetoClub.git
cd KetoClub
deploy/cloud_setup.sh
```

It asks for the names it needs and then does the whole setup, one step at a
time. Before each step it says what it makes and whether that can ever cost
money, and waits for a typed **yes**; any other answer stops it there. It
uploads nothing. Run it again at any time: a finished step is only looked at.

| Step | What it makes | Script | Below |
|---|---|---|---|
| 1 | The server's project, linked to the card | | step 1 |
| 2 | **The spending limit and the off switch** | `install_cost_cap.sh` | step 7 |
| 3 | The image repository, the server's identity | `setup.sh` | step 3 |
| 4 | The database | `firestore_setup.sh` | step 3b |
| 5 | The emails | `alerts_setup.sh` | step 7b |
| 6 | The link between GitHub and Google | | section 17 |
| 7 | The web app's own project, with no card, and the contact form's database in it | | `docs/DEPLOY_WEB.md` |

It makes nothing after step 2 unless the limit is complete: the budget
exists, it may tell the switch, and the switch is running for real. It stops
if the web app's project has a billing account. It ends with a numbered list
of what only a person can do.

**By hand, only these:** a billing account with your card (step 1), the
operator's password (step 5), the numbered list the script prints
(section 17 and `docs/DEPLOY_WEB.md` section 1), then the first upload with
the Deploy button (section 17). After it, run the script once more for the
daily reminder, and do steps 8 to 12. Steps 4 and 6 are the upload by hand,
for when GitHub cannot do it.

**If the window closes or a step fails**, nothing is lost. Cloud Shell closes
after 40 minutes with no typing
([limits](https://docs.cloud.google.com/shell/docs/limitations)). Open it
again and type these two lines, with the same names as before:

```bash
cd ~/KetoClub && git pull
deploy/cloud_setup.sh
```

**Before any other command on this page**, in every new window, tell Google
which project you mean. Without it a command can land in another project:

```bash
gcloud config set project <the server's project>
```

### Step 1. A billing account

Google asks for a card even for the free tier
([free features](https://docs.cloud.google.com/free/docs/free-cloud-features)).
Only you can add it: <https://console.cloud.google.com/billing>. The script
makes the project and links it. You need Owner on the project and Billing
Account Administrator (or Costs Manager) on the billing account; the person
who created both has them.

### Step 2. The code

The clone above. If the repository is private, `git clone` asks for a GitHub
user name and a personal access token as the password. To set up from a
branch that is not merged: `git checkout <branch>` before the script.

### Step 3. The server's own parts (the script's step 3)

`setup.sh` enables the APIs, creates the image repository in me-west1 with a cleanup
policy (keep the two newest images), and the service's own identity, which
may look up a signed-in user in the Firebase project
(`roles/firebaseauth.viewer`) and delete one (`ketoclubAccountDeleter`, a
custom role the script makes, #811). Safe to run again.

### Step 3b. Firestore (the script's step 4)

`firestore_setup.sh` enables Firestore and its security-rules API, creates the database in
me-west1 (native mode) unless it exists, gives the service's identity
`roles/datastore.user`, uploads and releases `deploy/cloud-run/firestore.rules`
(every client refused) and applies `deploy/cloud-run/firestore.indexes.json`:
the big fields left out of indexing (a menu, an analysis, the pins, a
cluster's children, the predictions' dishes, a menu's facts), the one collection-group index
the counts refresh needs (`menus.counts_version`), and a TTL policy on
`expires_at` for `analysis_cache`, `predictions` and `facts_cache`. Firestore applies the
indexes and TTL policies in the background, in minutes; a TTL policy
deletes an expired document within a day or so, not to the second. Safe to
run again.

It also protects the data (D52): **delete protection** on the database (it
cannot be deleted until the protection is turned off, section 11), and a
**weekly backup kept 4 weeks** (`FIRESTORE_BACKUP_RETENTION=4w` in
`config.sh`; the day is `FIRESTORE_BACKUP_DAY`, Sunday UTC by default, and
Google picks the hour). Firestore allows one weekly schedule per database;
a rerun keeps it and sets its retention. Section 13 is the restore drill.

### Step 4. Build the image with Keton inside

```bash
pip install --user uv                     # once; Cloud Shell keeps it in $HOME
export PATH="$HOME/.local/bin:$PATH"
export MODEL_BUNDLE_URL=https://huggingface.co/<account>/keton/resolve/keton-0.5.1
deploy/cloud-run/build_image.sh           # asks for the Hugging Face read token
```

The script builds `backend/Dockerfile` with the pin in `config.sh`: the
build downloads the bundle with `backend/tools/fetch_model_bundle.py`,
verifies it and stops on any mismatch, naming the digest it expected and the
one it found. The token reaches the build as a build secret: typed, not
saved, and in no layer, history or image setting. The context is
`backend/` through its `.dockerignore`, which admits only `pyproject.toml`,
`uv.lock`, `app/` and the fetch tool (no `.env`, no database, no local
bundle). Docker's build cache keeps the verified bundle, so a rebuild with
the same pin downloads nothing; `docker builder prune` frees it. Then it
pushes the image. Its size is in `backend/README.md` ("Size budget").

### Step 5. Secrets (optional)

The operator route's token, which the App Check counters of the first two
weeks are read with (section 15), so make it before launch. It is at least
32 characters, and read from the prompt, never from a file (the prediction
log needs no secret since D47: it is in Firestore):

```bash
read -r -s -p "ADMIN_TOKEN: " v; printf %s "$v" | gcloud secrets create ketoclub-admin-token --data-file=-; unset v
```

A new value later: `gcloud secrets versions add <name> --data-file=-` the same
way, then press **Deploy**, "server" (section 17).

### Step 6. Deploy

```bash
deploy/cloud-run/deploy_service.sh
```

**Once GitHub deploys the server, do not run this by hand to change one thing.**
Cloud Shell has neither the image GitHub built nor GitHub's variables. The script
stops with "no image", and with `IMAGE` given it would switch the dish reader off
and let in the web app `ketoclub-web` in place of yours. Press **Deploy**, "server"
(section 17). To change one setting at once, without waiting for a deploy:

```bash
gcloud run services update ketoclub-backend --region me-west1 \
  --update-env-vars NAME=value
```

The next deploy sets it back to what `config.sh` or GitHub's variable says.

It prints the service's URL and its `/v1/health` answer; with the bundle,
`"model_configured":true,"model_version":"0.5.1"`. The first request after
idle starts an instance, so allow a minute. It stops with an error when
that answer is a refusal, or says the bundle did not load (#776): the new
revision is then serving, but not as it should.

The web build's origins are admitted by default: `ketoclub-web.web.app` and
`ketoclub-web.firebaseapp.com` (`docs/DEPLOY_WEB.md`). Once the web
build has its own domain: `WEB_DOMAIN=app.ketoclub.example
deploy/cloud-run/deploy_service.sh` (the domain is a placeholder until the
owner picks one; set it in `config.sh` in a reviewed commit so every later
deploy keeps it). If Google named the web app's project otherwise, set
`WEB_PROJECT` the same way. For the backend's own custom domain:
`EXTRA_ALLOWED_HOSTS=api.example.com`.

App Check starts in `monitor` (D60): `/v1/health` answers as before, and
`GET /v1/admin/metrics` counts each write's token under `app_check`
(section 15).

### Step 7. The cap (the script's step 2)

`install_cost_cap.sh` runs right after the card is linked, before anything
Google can charge for and before any server exists (D71). The budget is made
first, then the switch.

The budget is **$10 a month** (`BUDGET_AMOUNT=10`, `BUDGET_CURRENCY=USD` in
`config.sh`, the owner's choice of 2026-12-16). A budget is kept in its
billing account's currency: when the account bills in another one,
`cloud_setup.sh` asks for the amount in it. To change the limit later, for
example `BUDGET_CURRENCY=ILS BUDGET_AMOUNT=37 deploy/cloud-run/install_cost_cap.sh`
(37 is an example; convert at the day's rate). This creates
the topic, the kill switch with its own identity (installed before the first
deploy, it has a custom role, `ketoclubServiceCloser`, that may change who can
call the project's Cloud Run services and nothing else; installed after, it
has `roles/run.admin` on the one service), and the budget: this project only,
monthly, counted after credits (the free tier and promotions included, so it
tracks what would be paid), alerts at 50%, 90% and 100%. The emails go to
the billing account's administrators and users
([budgets](https://docs.cloud.google.com/billing/docs/how-to/budgets)).

**The switch runs in europe-west1**, not beside the server. A new project can
be refused builds in most regions ("due to quota restrictions, cannot run
builds in this region"); Google's support lists the ones that stay open, and
europe-west1 is the nearest of them
([thread](https://community.apigee.com/gc/Developer-Tools/Google-Cloud-Build-throwing-quota-error/m-p/699912)).
It only sends a request to Google, so the distance does not matter
(`FUNCTION_REGION` in `config.sh`).

**One limit, one project.** If a budget of this name already watches another
project of the same billing account, the script stops and names it. It neither
moves the limit away from a server that needs it nor adds a second $10.

If the script warns that it could not grant Cloud Billing publish access on
the topic: Billing → Budgets & alerts → `ketoclub-monthly-cap` → Manage
notifications → "Connect a Pub/Sub topic to this budget" →
`ketoclub-budget`, then save.

### Step 7b. Email alerts (the script's step 5)

The script asks for the address and never writes it to git. To see an email
arrive, after the first deploy:

```bash
ALERT_TEST=yes deploy/cloud-run/alerts_setup.sh '<your email address>'
```

This creates one email notification channel and five alerting
policies, adds the channel to the budget, so the 50%, 90% and 100%
emails reach that address too, and makes the review queue's daily reminder
job in Cloud Scheduler (D63; it needs the deployed service, so run
`cloud_setup.sh` again after the first deploy). `ALERT_TEST=yes` writes one made-up
admin-block line to the service's log: an email titled "ketoclub admin
blocked" should arrive within minutes. Section 12 explains each alert.
Safe to run again.

### Step 8. Test the switch

```bash
deploy/cloud-run/test_cost_cap.sh
```

It publishes a made-up notification (cost 2.00 of a budget of 1.00; nothing
is spent), waits until the service answers 403, reopens it and checks it
answers 200 again, then prints the switch's log. A pass looks like
`over budget: 2.00 of 1.00 USD ...; closed ketoclub-backend (removed allUsers
from roles/run.invoker)`.

### Step 9. A few hours later

```bash
gcloud functions logs read ketoclub-cost-cap --region europe-west1
```

should show a real notification: `under budget: 0.00 of 10.00 ...`. That
proves Cloud Billing reaches the switch. If nothing has arrived after a day,
check the topic connection (step 7).

### Step 10. Point the app at it

Build with `--dart-define=KETOCLUB_BACKEND_URL=<the URL from step 6>`
(`docs/RUNNING.md`). Per-flavour URLs are #174. The web build is built and
served by Firebase Hosting with that URL as a variable: `docs/DEPLOY_WEB.md`.

### Step 11. Measure Keton's first pass on Cloud Run (D59)

`KETON_MAX_DISHES` was raised from 100 to 110 on numbers from one
desktop, pinned to one logical processor and doubled as a guess for a
Cloud Run vCPU (section 14). **Measure it again on the real service after
the first deploy**, and again after any change to the vCPU count, the
bundle or the cap. From Cloud Shell, in the repository's `backend/`:

```bash
URL=$(gcloud run services describe ketoclub-backend --region me-west1 --format 'value(status.url)')
curl -sS "$URL/v1/health?wait_for_model=true"      # wake the instance and load Keton, not timed here
uv run python tools/model_bench.py first-pass --url "$URL" --dishes 100 110 --repeats 5
```

Each size is sent 5 times after a 5-dish warm-up, one at a time, 21 s
apart: the generated Hebrew
menus of section 14 (invented words, the shape of real Wolt dishes),
every dish id tagged with the run's time so no request is answered from
the analysis cache, an earlier run's included. It prints every request's
seconds, what answered and how many dishes Keton judged, then the median,
lowest and highest per size; an answer other than `keton` (for example
`rules:timeout`) means that request did not time Keton. The cold start
is the time of the first request after 15 idle minutes, less a warm one,
and since D88 it is two numbers. After the service has idled, before anything
else wakes it, run `curl -o /dev/null -sS -w '%{time_total}\n'
"$URL/v1/health"`: that is what the map waits. Then the same with
`"$URL/v1/health?wait_for_model=true"`: that is what a menu waits on top, for
the bundle. The two together are *S* below. Repeat after another sleep with a
minute between the two commands: if the second is as long as before, the load
stood still meanwhile (D88). These menus are analysed like any
other: they land in the analysis cache and, with `PREDICTION_LOG_ENABLED`,
in the prediction log (invented text, nothing personal).

**How long it takes to wake (#838).** `tools/wake_bench.py` leaves the
service alone for an hour, times the first answer, and does so five times
each for the health route, the map and a pasted menu: 15 hours in all. It
keeps each measurement in the file as it is made, so stop it when you like
and run it again to go on. Each wake is a few billed seconds. Let nobody else
use the service meanwhile.

```bash
uv run python tools/wake_bench.py --url "$URL" --out "$HOME/wake.jsonl"
```

**What to do with the numbers.** With the slowest 110-dish request as
*C* (section 14 chose the cap on the slowest, doubled) and the cold start
as *S*:

- *C* at most 40 s, and *S* + 45 + *C* at most 110 s (the 10 s left over
  for the other requests sharing the CPU): keep the cap. Write the numbers
  into section 14 with the date.
- *C* over 40 s: a menu queued behind a capped one is answered by the
  rule engine (`timeout`) instead of Keton. Lower `KETON_MAX_DISHES` to
  the largest size whose slowest request is under 40 s. It is a constant
  (D74): change it in `backend/app/services/classify.py`, with its test
  `test_the_measured_defaults` and this section, in a reviewed commit, then
  build and deploy the image again.
- *S* + 45 + *C* over 110 s: the latest answer can pass the app's 120 s
  wait; lower the cap the same way.
- Far under both: the cap could go up; measure the larger size first.

Also read `GET /v1/admin/metrics` (with `ADMIN_TOKEN`): `keton.inference_seconds`
is every real menu's inference time since the instance started, and
`keton.fallbacks.queue_timeout` counts the requests that waited past the
deadline.

### Step 12. Two weeks after launch: enforce App Check

Write the launch date in the operations log of your choice, and the date 14
days later beside it. On that date, section 15.

## 7. Closing by hand, and reopening after the switch fired

**To close the server yourself, at once** (every request is then refused, and
Google does not bill a request it refuses this way):

```bash
gcloud run services remove-iam-policy-binding ketoclub-backend --region me-west1 \
  --member allUsers --role roles/run.invoker
```

The budget counts the whole month, so the next notification closes the
service again while this month's cost is over the budget. Either raise the
budget, or wait for the 1st of the month:

```bash
BUDGET_AMOUNT=15 deploy/cloud-run/install_cost_cap.sh   # if raising it for this month
deploy/cloud-run/reopen_service.sh
```

On an account billed in shekels, add `BUDGET_CURRENCY=ILS` and give the amount in
shekels. A raise given this way lasts until the next run of `install_cost_cap.sh`
without it, which puts the owner's $10 back.

Note that `deploy_service.sh` makes the service public again too
(`--allow-unauthenticated`), so a redeploy reopens a closed service.

## 8. The other mode: disable billing

**Not the owner's choice** (2026-12-16, D60: the switch shuts the service
down and never detaches billing). It stays in the scripts only as an
explicit override, behind a dry run and `CONFIRM_DISABLE_BILLING=yes`.

Google's documented pattern unlinks the project from its billing account.
Google's own warnings: it "removes Cloud Billing from your project, shutting
down all resources"; "Resources might be irretrievably deleted"; "there's no
guarantee of service recovery"; it terminates "all Google Cloud services in
the project, including Free Tier services"; and "You can't disable billing on
a project that's locked to a billing account"
([disable billing](https://docs.cloud.google.com/billing/docs/how-to/disable-billing-with-notifications),
[modify project](https://docs.cloud.google.com/billing/docs/how-to/modify-project)).
Here that would take the image repository and the secrets with it. It is
the stronger cap (it stops every charge, data included) at the cost of a
real outage and possible loss. To use it, install in dry run, test, then
switch it on:

```bash
KILL_SWITCH_MODE=disable-billing KILL_SWITCH_DRY_RUN=true deploy/cloud-run/install_cost_cap.sh
KILL_SWITCH_MODE=disable-billing deploy/cloud-run/test_cost_cap.sh          # logs "dry run, would disable-billing"
KILL_SWITCH_MODE=disable-billing KILL_SWITCH_DRY_RUN=false CONFIRM_DISABLE_BILLING=yes deploy/cloud-run/install_cost_cap.sh
```

Its identity gets Project Billing Manager and Project Browser on the project,
which is what unlinking needs
([modify project](https://docs.cloud.google.com/billing/docs/how-to/modify-project));
Google's sample grants Billing Account Administrator, which is broader. To
recover: link the billing account again (Billing → Account management), then
`deploy_service.sh`.

The kill switch differs from Google's sample in four ways: the
`close-service` mode; the target project named explicitly
(`TARGET_PROJECT`), as the sample advises; dry run is a setting, not an edit
of the code; and it does nothing on a notification of zero cost.

## 9. What is verified and what is not

Verified here (2026-12-12, one Linux machine, no Google project):

- `deploy/cloud-run/check.sh` passes: `shellcheck` on every script, 19 unit
  tests of the kill switch's decisions, and every script run end to end
  against a stand-in `gcloud` that checks the flags (max 1 instance, min 0,
  request-based billing, 1 vCPU / 2 GiB, the budget's thresholds, the
  switch's mode). CI runs it (`Cloud Run deploy scripts`).
- The switch's Google calls (`google_actions.py`) run against the real
  `google-cloud-run` and `google-cloud-billing` libraries with a mocked
  client: public members are removed, other bindings and their conditions
  kept, billing unlinked; the entry point ran with a real CloudEvent.
- The image, built without the Tesseract layer (Debian's mirror was not
  reachable from that machine), started under `--cpus=1 --memory=2g` on a
  `PORT` of its own, as a non-root user: `/v1/health` answered, a wrong
  `Host` got 400, a 56-dish `/v1/classify` answered (rules, 36 KB), SQLite
  was written in `/tmp`; with a stand-in Keton bundle (`tests/keton_bundle.py`)
  it loaded the bundle and answered with Keton. `fetch_model_bundle.py` said
  `ready` for a pinned bundle in place and refused a bad pin.

Added 2026-12-13 (D47, Firestore), on the same kind of machine:

- `check.sh` runs `firestore_setup.sh` against the stand-in too: the APIs,
  the database in me-west1, the role, the rules upload and release (the
  access token stays in a header file, never on a command line), every
  exemption, the collection-group index and both TTL policies; and
  `deploy_service.sh` refuses to deploy before the database exists.
  `gcloud firestore` flag names were checked against `gcloud` 570.0.0's
  help; its `--index` cannot name a query scope, so the collection-group
  index goes through Firestore's admin API with `curl`, as the Firebase CLI
  does.
- The backend's store ran against Google's Firestore emulator (v1.22.0,
  Java 21, from `firebase-tools` 15.39.0): the store contract and the
  Firestore store's own tests pass on the real client. CI runs them
  (`Backend store on the Firestore emulator`).

Added 2026-12-13 (D52, controls 7 and 8), on the same kind of machine:

- `check.sh` runs `firestore_setup.sh` and the new `alerts_setup.sh`
  against the stand-in: delete protection on a new and an existing
  database, the weekly 4-week backup created once and updated after;
  the email channel made from a file (the address on no command line), the
  three policies created and then updated, the budget given the channel
  with its topic kept, `install_cost_cap.sh` keeping the channel on a
  rerun, and the test line. Flag names were checked against `gcloud`
  570.0.0's help, except `gcloud beta monitoring channels`, which is not
  installed on that machine and was checked against its reference page.

Added 2026-12-16 (#171, #540), in CI (GitHub's Ubuntu runner, which has
Docker); this machine still has none:

- `backend/tools/check_image_build.sh` built `backend/Dockerfile`, the
  Tesseract layer included, with no bundle and with a stand-in Keton
  bundle fetched over https from 127.0.0.1 behind a token; a wrong pin, a
  cut-short graph, no token and an unreachable host each failed the build
  naming the digests; an application change reused every layer but
  `app/`'s and downloaded nothing. Both images, run with no network,
  answered `/v1/health` (Keton off, and Keton on with the stand-in's
  version) and passed Docker's health check, as uid 10001, with Tesseract's
  Hebrew and English and without `torch`, `transformers`, `uv` or the token.
- `smoke_test.sh` runs `build_image.sh` against a stand-in `docker`: it
  builds `backend/Dockerfile` with the pin of `config.sh` as build arguments
  and the token as a build secret (on no command line), and a `NO_BUNDLE`
  build with neither; and `deploy_service.sh` keeps one instance, none when
  idle and 1 vCPU / 2 GiB even when the environment says otherwise.

Added 2026-12-23 (D71, #834):

- `smoke_test.sh` runs `deploy/cloud_setup.sh` against a `gcloud` that
  remembers what was made: the order, the limit before anything billable, a
  web project with a card refused, the provider's condition, "no" at each of
  the seven questions, a step that breaks and is taken up again, and a second
  run that changes nothing.

Added 2026-12-23 (#837's walk, rehearsed on one Linux machine, no Google
project): the image, with no Keton bundle, run on 1 vCPU and 2 GiB with the
environment `deploy_service.sh` writes, against the Firestore and Firebase
Auth emulators.

- Walked over HTTP: health, the map and its ready-made file, a pasted menu, a
  menu of 300 dishes, a website and a PDF on it from a local stand-in, a
  photograph, a PDF with text and one without, uploads, the review queue, a
  wrong host, CORS for the web app's two addresses, every limit's refusal,
  and a restart, after which the map, the profile and the queue were there.
  No log line held an address, an install id, a token or a dish.
- **It found that no photograph could be read on one vCPU**: each waited 30 s
  and was answered 500. Fixed in the same change.
- From `docker run` to the first health answer: **2.2 to 2.7 s**, five
  starts. Memory: 97 MiB idle, **310 to 370 MiB** at most with five scans of
  six photographs sent at once (three read, two answered `busy`) beside a
  300-dish menu. Six photographs took about 12 s. This is that machine's
  core, not Cloud Run's, and without Keton.
- Tesseract was built from its 5.3.0 source, Debian's version, because
  Debian's mirror was not reachable there. CI installs Debian's own package.

Added 2026-12-23, each step read against Google's, Firebase's and GitHub's
own pages, and the scripts corrected where they differed. Still a reading, not
a run:

- Changed: the switch's region, a pause and another try where a new project is
  slow, no questions of `gcloud`'s own in the middle, the other project's
  limit left alone, the upload tool's roles and APIs, a narrower rule for
  GitHub, count alerts that may wait for the server.
- Confirmed: me-west1 has Cloud Run at Tier 1 prices, Firestore and Artifact
  Registry's flat price; a Pub/Sub trigger's identity needs
  `roles/run.invoker` only
  ([roles](https://docs.cloud.google.com/eventarc/standard/docs/functions/roles-permissions));
  the builder's three roles
  ([build account](https://docs.cloud.google.com/functions/docs/securing/build-custom-sa));
  changing who may call a service needs `run.services.setIamPolicy`
  ([public access](https://docs.cloud.google.com/run/docs/authenticating/public)).

Not verified, and not to be reported as done:

- **`cloud_setup.sh` has never met Google.** In particular unproven: the
  custom role being enough for the switch to close a service; the switch's
  first build right after the APIs are enabled (a new project may need a few
  minutes, then run the script again); the answers the "already done" checks
  read; and an alert policy accepted before the first deploy.
- **The real bundle has never been built into the image**, so the image's
  real size, its cold start and Keton's speed inside it are unmeasured; the
  size in `backend/README.md` is the image without a bundle plus the
  bundle's own size. No image has been pushed or deployed.
- **No alert has been sent and no backup taken or restored.** Whether the
  admin-block filter matches the backend's real line depends on the text
  the hardening change (control 4) logs: the policy matches `admin blocked`
  in a plain-text line, or as a structured line's `event` or `message`
  (`ALERT_ADMIN_BLOCK_TEXT` in `config.sh`). The request-count filters,
  the budget's email channel and the restore drill (section 13) are
  unobserved.
- **No real Firestore database has been created or used.** The emulator
  enforces no security rules, indexes, TTL policies, IAM or quotas; the
  rules REST calls, the admin API PATCH, `roles/datastore.user` being enough,
  me-west1 accepting a native database and the TTL deletions are unobserved.

- **Nothing has run on Google Cloud.** No `gcloud` command here has met the
  real API: flag names were checked against `gcloud` 570.0.0's help, not by a
  deploy. In particular unproven: the budget's Pub/Sub delivery and the
  publisher grant to `billing-budget-alert@system.gserviceaccount.com`; the
  function's build with its own build identity; the Eventarc trigger with
  the switch's identity; `--max` beside
  `--max-instances`.
- **Keton's speed and memory on a Cloud Run vCPU, and the cold start**, are
  unmeasured; the cost table rests on #532's desktop doubled, and so does
  the dish cap of 110 (D59, section 14): step 11 is how it gets measured.
  The real bundle has never been in a container.
- **The delay between cost and notification** is Google's "several hours",
  not observed.

## 10. Open decisions

1. ~~**The budget amount**~~ Settled 2026-12-16 (D60): **$10 a month**, the
   default of `install_cost_cap.sh`.
2. ~~**Kill-switch mode**~~ Settled 2026-12-16 (D60): `close-service`, which
   shuts the service down (reversible, stops the service's compute and its
   data out, leaves a few cents of storage, never detaches billing).
   `disable-billing` stays only as an explicit override.
3. **`KETON_BACKGROUND_TAIL`**: off here, against the default of D38,
   because request-based billing gives no CPU after an answer is sent.
   Turning it on means instance-based billing (`--no-cpu-throttling`,
   charged for the whole life of the instance, up to 15 idle minutes after
   each request) or accepting that the second pass rarely finishes.
4. **gen2 or the default execution environment**; neither has run Keton,
   so the choice is unmeasured.
5. ~~This Dockerfile or #171/#540's~~ Settled 2026-12-16: `build_image.sh`
   builds `backend/Dockerfile`, which keeps Tesseract (`/v1/scan` reads
   photographs with it, D33). Still open: the image's size budget
   (`backend/README.md`, "Size budget").
6. **Concurrency 8**: a guess from body sizes, not a measurement.
7. **Google's own spend cap, as a second lock.** Since 2026-10-30 Google can
   pause Cloud Run by itself when a budget is reached
   ([spend caps](https://docs.cloud.google.com/billing/docs/how-to/budgets-spend-caps)).
   No price is named for it. It would work beside the kill switch, even if the
   switch broke. It has limits: one project and one service, so not Firestore;
   it is not instant either; and it counts the price **before** the free tier,
   about $5 of it, so at $10 it would pause at about $5 of real money. By
   hand: Billing → Budgets & alerts → Create → **Spend cap enforcement**, the
   server's project, the service Cloud Run.

## 11. Removing everything

```bash
gcloud billing budgets list --billing-account ACCOUNT_ID     # then: budgets delete <id>
gcloud functions delete ketoclub-cost-cap --region europe-west1
gcloud run services delete ketoclub-backend --region me-west1
gcloud pubsub topics delete ketoclub-budget
gcloud artifacts repositories delete ketoclub --location me-west1
gcloud firestore databases update --database '(default)' --no-delete-protection
gcloud firestore databases delete --database '(default)'   # every stored menu and prediction
gcloud firestore backups list --location me-west1           # backups outlive the database:
                                                            # gcloud firestore backups delete <id> --location me-west1
gcloud monitoring policies list --filter 'userLabels.app=ketoclub' --format 'value(name)'
                                                            # then: monitoring policies delete <name>
gcloud beta monitoring channels list --filter 'displayName="ketoclub-owner-email"' --format 'value(name)'
                                                            # then: beta monitoring channels delete <name>
```

or delete the whole project: `gcloud projects delete ketoclub-prod`.

## 12. Email alerts (D52, D63)

`deploy/cloud-run/alerts_setup.sh` (step 7b) makes one email notification
channel, `ketoclub-owner-email`, for the address it is given, and these
alerts to it. Thresholds are constants in `config.sh`.

| Alert | Condition | Kind |
|---|---|---|
| **ketoclub admin blocked** | The backend logs that an address was blocked from `/v1/admin/*` after repeated wrong tokens (control 4). At most one email each 5 minutes | Log match on the service's log: `admin blocked` in a plain-text line, or a structured line's `event` or `message` |
| **ketoclub 429 flood** | More than **100** replies `429` in 5 minutes | Cloud Run's `run.googleapis.com/request_count`, `response_code="429"`: the backend's own rate limits and Cloud Run's "no available instance" both count |
| **ketoclub 5xx burst** | More than **20** replies `5xx` in 5 minutes | The same metric, `response_code_class="5xx"` |
| **Budget** | 50%, 90% and 100% of the month's budget | The cost cap's budget (step 7), with the channel added to its recipients; at 100% the kill switch acts too |
| **ketoclub report received** (D63) | A diner reported a restaurant or a contribution. The line says the target, the contribution's kind, the reason and `hidden=True` when a contributor you marked trusted reported it (it is hidden until you decide) or `hidden=False` (it is still shown). At most one email each 5 minutes | Log match on the service's `WARNING` lines: `moderation report received` |
| **ketoclub review queue overdue** (D63) | Something in the review queue has waited more than 48 hours. The line says how many and how long the oldest has waited. Once a day while anything is overdue | Log match on `moderation overdue items`, which the backend writes only when the Cloud Scheduler job `ketoclub-moderation-reminder` (09:00 Asia/Jerusalem, `REMINDER_SCHEDULE` in `config.sh`) posts to `/v1/moderation/overdue-check` |

Not made yet: an alert on the menu store's write cap (D56). The backend
logs `menus store writes near cap window=<hour|day> used=<n> cap=<n>` once
each time a window reaches 80% of its cap; a log-match condition on
`menus store writes near cap`, made like the admin-block one, would be free.

**What they cost.** Alerting is free today. "Starting no sooner than
September 1, 2027", Cloud Monitoring charges "$0.35 per month for each
metric reference in an alerting policy" and "$0.50 per 1,000,000 points
returned"; "Log-match conditions return no points"
([observability pricing](https://cloud.google.com/products/observability/pricing),
read 2026-12-13). So the three log-match alerts and the budget emails stay free,
and the two request-count alerts would cost about **$0.70 a month**
(**estimate**; their points returned, one series each every evaluation,
are far below a million a month). A count cannot be a log match, which
fires on each matching line, so those two reference a metric; Cloud Run's
own request count costs nothing to collect. To keep everything free after
that date, delete the two policies and rely on the budget and the kill
switch.

**What an email means.**
- *admin blocked*: someone guessed at the operator token. The block lifts
  itself in 15 minutes. If it was not you, give the secret a new value
  (step 5) and press **Deploy**, "server".
- *429 flood*: a client is past the rate limits, or the one instance is
  full (section 5). Cloud Run's request log is not stored (section 16), so
  read the backend's own lines (`gcloud run services logs read`); the kill
  switch still bounds the bill.
- *5xx burst*: the backend is failing. `gcloud run services logs read
  ketoclub-backend --region me-west1`.
- *Budget*: as section 1.
- *report received*: open `/admin` in the app. A reported contribution
  you keep ("Keep") stays shown; "Reject" or "Remove" takes it down. Many
  reports within 5 minutes send one email; the queue shows them all.
- *review queue overdue*: open `/admin`; the overdue items are marked.

**The reminder job.** Cloud Scheduler gives each billing account three
jobs a month free ([Cloud Scheduler pricing](https://cloud.google.com/scheduler/pricing));
this is the project's only one, so it costs nothing (an extra job is
$0.10 a month). Its daily call wakes the service if it sleeps, a cold
start within the free tier. The route needs no credential: it answers
`204` to anyone, says nothing about what it found, and reads the queue at
most once an hour in each instance
(`MODERATION_REMINDER_MIN_INTERVAL_SECONDS`), so a stranger calling it
spends at most a few store reads an hour. While the kill switch has the
service closed the job's calls are refused and no reminder comes.
**Not verified:** nothing has run on Google Cloud; whether
`europe-west1` (`SCHEDULER_REGION`) is the best location for the job, and
whether Cloud Scheduler reaches a `*.run.app` URL on its first try, are
unobserved.

Monitoring closes a request-count incident once its count is back under
the line, and an admin-block one 30 minutes after it opened
(`autoClose`), so a new block emails again. Budget emails also go to the
billing account's administrators and users, as before.

## 13. Restoring Firestore from a backup (the drill)

What a backup holds: "all data and index configurations at that point in
time"; it "does not contain database time to live policies or Firebase
Security Rules". A restore always makes a **new** database ("You cannot
use a database ID that is already in use"), in the backup's location, and
"Deleting the source database does not automatically delete related
backups" ([backups](https://docs.cloud.google.com/firestore/native/docs/backups)).
Backups and restores have no free quota: storage is billed per GiB and a
restore at $0.20 per GiB ([Firestore pricing](https://cloud.google.com/firestore/pricing));
for a store of a few megabytes that is fractions of a cent (**estimate**).

**The drill, once after the first backup exists and then every few months**
(about 15 minutes, from Cloud Shell in the repository):

1. Find the newest backup:

   ```bash
   gcloud firestore backups list --location me-west1 \
     --format 'table(name, database, snapshotTime, state)'
   ```

   Its `state` should be `READY`. No backup a week after step 3b means the
   schedule is not running: `gcloud firestore backups schedules list
   --database '(default)'`.
2. Restore it into a drill database:

   ```bash
   gcloud firestore databases restore \
     --source-backup projects/PROJECT_ID/locations/me-west1/backups/BACKUP_ID \
     --destination-database restore-drill
   gcloud firestore operations list --database restore-drill   # until it is done
   ```

3. Compare the counts of the live database and the drill (Cloud Shell's
   own sign-in reads both; a count costs one read per 1,000 documents):

   ```bash
   uv run --no-project --with google-cloud-firestore python - \
     "$(gcloud config get-value project)" '(default)' restore-drill <<'PY'
   import sys
   from google.cloud import firestore
   groups = ["restaurants", "menus", "map_tiles", "map_clusters", "analysis_cache", "predictions", "facts_cache", "model_spend"]
   for database in sys.argv[2:]:
       client = firestore.Client(project=sys.argv[1], database=database)
       counts = {g: client.collection_group(g).count().get()[0][0].value for g in groups}
       print(database, counts)
   PY
   ```

   The drill's counts should be the live ones as of the backup's
   `snapshotTime`: equal, or a little lower where the live store has grown
   since.
4. Delete the drill database (it has no delete protection):

   ```bash
   gcloud firestore databases delete --database restore-drill
   ```

5. Write the date and the counts in the operations log of your choice.

**A real recovery** uses the same restore into a new database, for example
`ketoclub-restored`, then gives it what the backup lacks and points the
service at it:

```bash
FIRESTORE_DATABASE=ketoclub-restored deploy/cloud-run/firestore_setup.sh   # rules, TTL, protection, its own weekly backup
gcloud run services update ketoclub-backend --region me-west1 \
  --update-env-vars FIRESTORE_DATABASE=ketoclub-restored                    # the server, at once
```

Then change the default of `FIRESTORE_DATABASE` in `config.sh` in a reviewed
commit, or the next deploy goes back to the old database. The old database
can stay, protected, until the new one is trusted. Anything written after
the backup's `snapshotTime` is lost; the shared menus come back as phones
upload them again, and the analysis cache refills by itself.

## 14. Keton's first pass and the dish cap (D59)

`KETON_MAX_DISHES` is how many dishes of one menu Keton reads inside the
request (#552); the rest take the rule engine's verdict. On Cloud Run they
keep it, because the second pass that would judge them later (D38) is off
there (`KETON_BACKGROUND_TAIL=false`, section 2). On 2026-12-16 the owner
chose to raise the cap from #552's 100 and to check later how long an
answer takes on Cloud Run. **It is now 110.** Everything below was measured
on a desktop on 2026-12-16, not on Cloud Run; step 11 measures it there.

### How it was measured

`backend/tools/model_bench.py first-pass` (local mode), on the desktop of
`docs/KETON_BUDGET.md` (Intel Core i7-10700, 8 cores and 16 logical
processors, Windows 11, Python 3.12). For each size it starts a fresh
backend with the real Keton 0.5.1 bundle (its sha256 checked against the
pin in `deploy/cloud-run/config.sh`), `MODEL_THREADS=1`,
`MODEL_BATCH_SIZE=1`, one inference slot, `KETON_MAX_DISHES` at the size,
the second pass off and the deadline out of the way, **pinned from its
start to one logical processor** (a one-vCPU host played on this machine),
sends a 5-dish warm-up, then one menu at a time. Each request is a whole
`POST /v1/classify` over HTTP, from send to answer, of a menu the analysis
cache has never seen. Two kinds of menu:

- **pool**: Hebrew dishes of committed fixtures (today's
  `test/fixtures/menus/` and the golden corpus's menus), 237 unique
  dishes in a fixed shuffle, from the start again past the end. Their text
  is shorter than real dishes' (median 37 tokens a dish against the real
  Wolt median of 79), so they are the light case. A few do not validate and
  take the rule engine's verdict (98 of 100 went to Keton).
- **generated**: #532's generator (`docs/KETON_BUDGET.md`, "The menus"),
  the shape of real Wolt dishes, a new seed per request. **The cap is
  chosen on these.** Because each request is a different menu, the spread
  inside one size is partly the menus' own.

**The machine was shared** with other agents throughout (Flutter test
runs, Dart analysers, Python jobs, Defender). A monitor logged every
~18 s the logical processors other processes used and the load on the
pinned processor's hyperthread sibling, which slows the pinned one most.
Each row says how loaded it was; the "quiet" runs had other processes at
1 to 5 logical processors and the sibling mostly under 20% (24% and 32% at
moments, noted where it reached a row).

### One menu at a time

| Menus | Dishes | Seconds per request | Median | Load |
|---|---|---|---|---|
| pool | 100 | 11.96, 12.63, 12.90 | 12.63 | quiet |
| pool | 150 | 18.07, 19.08, 20.11 | 19.08 | quiet |
| pool | 200 | 20.76, 20.15, 19.41 | 20.15 | quiet |
| pool | 300 | 34.82, 37.31, 33.76 | 34.82 | quiet |
| generated | 100 | 16.46, 11.86, 17.34 | 16.46 | quiet |
| generated | 150 | 27.11, 26.31, 24.71 | 26.31 | quiet |
| generated | 200 | 31.43, 32.39, 38.70 | 32.39 | quiet (sibling up to 32% in the last) |
| generated | 300 | 79.24, 95.12, 63.89 | 79.24 | **loaded**: other processes 5 to 9 logical processors, sibling 39 to 93% |
| generated | 110 | 26.04, 20.44, 17.72 | 20.44 | first two loaded (sibling up to 46%) |
| generated | 110 | 20.05, 17.76, 16.61, 15.15, 16.35 | 16.61 | quiet |
| generated | 120 | 27.16, 30.82, 20.35 | 27.16 | first two loaded (sibling up to 76%) |
| generated | 120 | 18.40, 21.89, 21.41, 23.65, 28.31 | 21.89 | quiet |
| generated | 130 | 28.37, 22.63, 22.78 | 22.78 | first two loaded (sibling up to 60%) |
| generated | 140 | 25.10, 30.24, 20.77 | 25.10 | quiet to light (sibling up to 24%) |

The backend was ready 5.9 to 11.2 s after it started (the bundle's check
and load, and Python's start, on a fast local disk): a floor for Cloud
Run's cold start, not a measure of it. Memory did not move with the cap:
peak RSS 1,107 to 1,145 MiB and peak private bytes 1,733 to 1,849 MiB,
under the instance's 2 GiB. The 100-dish generated row agrees with #552's
(at most 18.43 s), so this machine had not changed.

### Five at once (150-dish menus, the deadline at 45 s)

`model_bench.py concurrent --cpus 1 --slots 1 --threads 1 --dishes 150
--clients 5 --rounds 1 --deadline 45 --max-dishes <cap>`: five menus sent
together, so four wait for the one slot.

| Cap | Keton answered at (s) | Rules stamped `timeout` at (s) | Load |
|---|---|---|---|
| 100 | 19.2, 37.1, 52.3 | 47.3, 47.3 | quiet |
| 110 | 22.2, 66.8 | 50.2 (three) | light for the first menu (sibling 20 to 37%); the second ran beside another agent's Flutter tests (sibling 62 to 91%) |
| 110 | 27.8, 47.7, 73.7 | 47.7 (two) | first menu loaded (sibling 54 to 70%), the rest quiet |
| 110 | 35.6, 61.2 | 49.8 (three) | **loaded** (sibling 40 to 77%) |
| 120 | 21.6, 51.6 | 48.5 (three) | quiet |
| 120 | 41.5, 74.1 | 51.3 (three) | **loaded** (sibling 88 to 96%) |

### The rule, and why 110

The same two conditions as #552's (`docs/KETON_BUDGET.md`, "Decisions
(#552)"), on #532's guess that a cloud vCPU takes up to twice as long as
this desktop's single logical processor:

1. **A capped menu, doubled, ends inside the 45 s deadline**, so a request
   queued behind one capped menu still gets Keton rather than `timeout`.
   At 110 the slowest quiet request took 20.05 s: 40.1 s doubled, about
   5 s inside. At 120 the slowest quiet one took 28.31 s: 56.6 s doubled,
   past the deadline (#552's three 120-dish menus took at most 19.77 s, so
   120 passes on some menus and not on others). 130 and up fail it too.
2. **The latest answer stays inside the app's 120 s wait.** *(Since D112 a
   text menu for keto waits at most 59 s, `ketoAnswerWait`: enough for a cold
   start and a capped run, not for a place in the queue too, after which the
   device answers. The 120 s are still the wait of a scan or a website.)*
   *(Since D88 the
   bundle's load counts inside the 45 s, so the cold start added below is only
   the server's own start and the sums are upper bounds.)* A request that
   takes the slot just before the deadline answers at the cold start + 45
   + its capped run, slowed by the requests sharing the CPU. Since D39
   `/v1/classify` fetches nothing before the Keton step, so #552's 20 s
   fetch is gone and the cold start (15 s, the guess in section 3) takes
   its place. At 110, with the lightly loaded burst's first menu, 22.2 s,
   doubled: 15 + 45 + 44.4 ≈ 104 s; with the 27.8 s of the burst whose
   first menu was loaded: about 116 s. At 100 #552 had about 112 s with
   its fetch. The heavily loaded bursts (first menus at 35.6 and 41.5 s)
   would pass 120 s at any of these caps: they show this processor shared
   with another busy one, which the doubling is not meant to stand for.

**110** passes the first with the margin #552 left for 100 (about 5 s) and
the second within the app's wait; it reads 22 more of the 728 Wolt menus
whole than 100 did. A measurement on Cloud Run's own vCPU (step 11) can
move it either way: a vCPU faster than the doubled guess would let it rise
toward 130 to 150, a slower one would bring it back to 100.

| Cap | Wolt menus over it (of 728) | Dishes past it (of 48,954) |
|---|---|---|
| 100 | 125 (17.2%) | 4,480 (9.2%) |
| **110** | **103 (14.1%)** | **3,347 (6.8%)** |
| 120 | 79 (10.9%) | 2,436 (5.0%) |
| 130 | 62 (8.5%) | 1,727 (3.5%) |
| 150 | 30 (4.1%) | 848 (1.7%) |
| 200 | 7 (1.0%) | 93 (0.2%) |

(Counts only, through `map_wolt_menu`, as #552's table; its 100 and 120
rows are the same. Since D61 no device sends a Wolt menu for analysis;
these 728 menus stand for how long a restaurant's menu is, scanned,
pasted or read from its website.)

**Not covered.** No number here is from Cloud Run; the doubling is a guess,
and so is the 15 s cold start. `/v1/website-menu` still fetches the site
first (up to `WEBSITE_FETCH_DEADLINE_SECONDS`, 20 s), so its worst case,
20 + 15 + 45 + a capped run, can pass 120 s at 110 as it already could at
100; the app then answers on the device. `/v1/scan` reads its pages with
Tesseract before Keton and has its own budget (D33). To rerun:
`uv run python tools/model_bench.py first-pass --bundle <bundle> --cpus 1
--dishes 100 110 120 --repeats 5` (generated menus are the default;
`--menus pool` for the fixture dishes).

## 15. App Check: from monitor to enforce-writes

The owner's decision of 2026-12-16 (D60): launch with `APP_CHECK_MODE=monitor`,
and switch to `enforce-writes` **about two weeks after launch**, once the
`missing` and `invalid` counters are near zero. What the modes do is
`docs/ACCOUNTS_SETUP.md` section 7; only the writes take part
(`POST /v1/menus`, `PUT /v1/me`, `POST /v1/reports`,
`POST /v1/suggestions`), never a read or a scan.

**On launch day** write two dates in the operations log of your choice: the
launch, and the launch plus 14 days (the review date). Every build that
ships must send a token: Android and iOS with
`KETOCLUB_FIREBASE_APP_CHECK=true`, the web build with
`KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY` among its Pages variables
(`docs/DEPLOY_WEB.md`). The counters need the operator token (step 5); with
none the route answers `503 notConfigured`.

**Reading the counters.** From Cloud Shell, with the token read from the
prompt so it stays out of the shell history:

```bash
url="$(gcloud run services describe ketoclub-backend --region me-west1 --format 'value(status.url)')"
read -r -s -p "ADMIN_TOKEN: " t; echo
curl -sS -H "Authorization: Bearer ${t}" "${url}/v1/admin/metrics" \
  | python3 -c 'import json,sys; m=json.load(sys.stdin); print(m["started_at"], m["app_check"])'
unset t
```

It prints, for example,
`2026-12-30T08:12:04+00:00 {'valid': 41, 'invalid': 0, 'missing': 2, 'unavailable': 0}`:

| Counter | A write that... | Near zero means |
|---|---|---|
| `valid` | carried a token Firebase signed for this project | (the good ones) |
| `missing` | carried no token: an old build, a build without App Check, a token not had within 5 seconds, or a script | almost every install runs a build that sends one |
| `invalid` | carried a token that failed: expired, another project, forged | no client is sending stale or foreign tokens |
| `unavailable` | could not be checked: Google's keys could not be fetched | Google's side was reachable (this one is refused with 503 under `enforce-writes`, so it should be 0) |

**The counters live in the server's memory** (`started_at` says since when):
they start again at every new revision and every time the service scales to
zero, which on this deploy is after any idle stretch. So one reading covers
hours, not two weeks. Read them **once a day or every few days, late in an
active day**, and write each reading down (`started_at` and the four
numbers); add the readings up on the review date. A reading whose
`started_at` is the same as the last one's replaces it rather than adding
to it.

**On the review date**, switch when all of these hold, else wait a week and
look again:

1. The readings together count **at least 50 writes** (fewer says nothing
   either way; with that few writes, waiting costs nothing).
2. `missing` plus `invalid` is **at most 2%** of all writes, and has not
   been rising.
3. `unavailable` is 0, or a handful on one day only.
4. Nobody has reported "could not confirm this is the official Komeet
   app" in the monitor period (that message is the app's reaction to `401
   appCheckRequired`, so under `monitor` it should never appear).

**Switching** is a reviewed one-line commit and a deploy from GitHub:

1. In `deploy/cloud-run/config.sh`, set
   `APP_CHECK_MODE="${APP_CHECK_MODE:-enforce-writes}"`, and record the
   date and the summed counters in the commit message.
2. Press **Deploy**, "server", on the branch that has the commit (section 17).
   Not `deploy_service.sh` from Cloud Shell: step 6 says why.
3. Read the counters an hour later and the next day: `valid` still rising
   means the app's writes still arrive.

**Going back** if the app's writes start failing, at once, from Cloud Shell:

```bash
gcloud run services update ketoclub-backend --region me-west1 \
  --update-env-vars APP_CHECK_MODE=monitor
```

(`off` in place of `monitor` stops reading the header at all.) Then revert the
commit, or the next deploy enforces again. Neither touches the data.

## 16. Cloud Run's request log is not stored (#706)

Cloud Run writes a request log of its own for every request, with the
caller's IP (`remoteIp`) and the full URL. The owner turned it off on
2026-12-16 (D60): `deploy_service.sh` adds the exclusion
`ketoclub-no-request-log` to the project's `_Default` sink, filter
`resource.type="cloud_run_revision" AND log_id("run.googleapis.com/requests")`,
once (a later run sees it and leaves it). Excluded entries are never
stored or billed. What still works: the backend's own stdout and stderr
lines (no IP, no install id, D52), so the admin-block alert; the 429 and
5xx alerts, which read the `run.googleapis.com/request_count` metric, not
the log; and Cloud Run's request metrics in the console. To see it again
for a debugging hour: `gcloud logging sinks update _Default
--remove-exclusions ketoclub-no-request-log`, and the next deploy puts it
back. In that hour the log also holds the names people type in the map's
search, which travel in the address (D101).

## 17. Deploys from GitHub, each one approved by the owner (D65)

`.github/workflows/deploy.yml` deploys the server (it builds the image and
runs `deploy_service.sh`), the web app (`docs/DEPLOY_WEB.md`) or both,
**only when the owner starts it** (Actions → Deploy → Run workflow, on the
branch to deploy, choosing what) **and then approves it**.
No push or merge deploys anything. The run stops by itself when CI has not
passed on that exact commit (a branch's merge commit has no run of its own:
start the CI workflow on the branch first), or when the `production`
environment has no required reviewer. GitHub shows the button only once the
workflow file is on the default branch, `main`; until then a deploy is by
hand from Cloud Shell (steps 1 to 7).

It signs in to Google **keyless**, with Workload Identity
Federation: GitHub's short-lived OIDC token is exchanged for one deploy
service account's token. There is no JSON key and no secret in GitHub or
the repository. **It stops, and names what is missing, until the first three
repository variables below are set**, and it **refuses to deploy while the kill switch has the
service closed**, since a deploy would make it public again (section 7).

Google's side is step 6 of `deploy/cloud_setup.sh` (section 6): the deploy
account `ketoclub-deployer` with its roles, the bundle's read token in Secret
Manager, and the identity pool `github` with the provider `ketoclub`, whose
condition is

```
assertion.repository=='<owner>/<repository>' && assertion.environment=='production'
  && assertion.event_name=='workflow_dispatch'
  && assertion.workflow_ref.startsWith('<owner>/<repository>/.github/workflows/deploy.yml@')
```

GitHub puts the environment's name in the token only after the owner approves
the run, so Google refuses a run she did not approve. The last two lines
refuse any other workflow, and any run a push or a pull request starts. A test pins the
condition, and a second run of the script puts back one that was changed. If
you make the operator's password (step 5) or the facts key (section 18)
later, run the script again: it lets the server read it, and GitHub see that it
is there.

Then in GitHub, Settings → Secrets and variables → Actions → **Variables**
(not secrets: none of these is secret; the script prints the values):

| Variable | Value |
|---|---|
| `GCP_PROJECT_ID` | the project id |
| `GCP_WIF_PROVIDER` | the script prints it at the end |
| `GCP_DEPLOY_SA` | `ketoclub-deployer@<project>.iam.gserviceaccount.com` |
| `MODEL_BUNDLE_URL` | as for step 4. **Not set, the server goes up without Keton**, as the launch does (D95) |
| `WEB_PROJECT_ID`, `KETOCLUB_*` | the web app's, `docs/DEPLOY_WEB.md` section 1 |
| `FACTS_ENGINE`, `FACTS_MODEL`, `FACTS_MONTHLY_BUDGET_USD` | the dish reader's, section 18. The third may stay unset: it is then 7 |
| `HISTORY_SYNC` | **leave unset**, which is off (below) |

and Settings → Environments → **production** (the job names it): add
yourself under **Required reviewers**, leave "Prevent self-review" off (you
both start and approve), and limit the deployment branches to the ones you
deploy from. **Without the reviewer the workflow refuses to run.** On a free GitHub plan
only a public repository can have a reviewer
([environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)):
if the repository ever becomes private, delete `GCP_WIF_PROVIDER` first. To close
this way of deploying altogether, delete `GCP_WIF_PROVIDER`.

**The sync between devices must stay unset for now**: `HISTORY_SYNC` for the
server and `KETOCLUB_HISTORY_SYNC` for the app. Not before the owner approves
its privacy text and it is tried on two real devices (D104), and then only with
the owner's yes to that deploy. No script checks those conditions. To turn it on,
set both to `true` in one sitting: a deploy with only one of them stops. To switch
it off again, delete both and deploy "web app and server". That deletes nothing
already kept in the database.

A deploy does not pass `MENU_PASS` (the count of new menus), on purpose (D105).

Before either half is deployed, `deploy/check_preferences.sh` compares these
variables and the four of section 18. It sees the variables, not what is live.
So after a change to a pair, deploy both halves, in one run or the server first.

Not verified: no workflow run has reached Google (there is no project).
The roles above are the least the scripts' calls appear to need, read from
the scripts, not from a run; a missing one shows as a permission error in
the run's log.

## 18. Dish facts from a paid model (D64)

`POST /v1/facts` is off until these steps. It sends restaurant dish text to
the model's provider, and costs money. **The owner's limit is $10 a month for
everything (D65)**: the model stops at `FACTS_MONTHLY_BUDGET_USD`, $7, kept
in Firestore, and the deploy refuses a larger number. When it stops, the
map, the saved menus and the keto check keep working. The $10 budget and its
kill switch (section 1) see Google's bill only: a model Google bills in this
project is inside it, and one another company bills is not, so for that one
run `BUDGET_AMOUNT=3 deploy/cloud-run/install_cost_cap.sh` and set a limit of at
most $7 in the company's own console too ($5 at the launch, D95). An account billed
in shekels needs `BUDGET_CURRENCY=ILS` as well, and the amount in shekels, not 3.

1. Choose the model with the bake-off (`docs/FACT_BAKEOFF.md`): a `name` in
   `backend/app/facts_model/prices.json`. Its `key_env` is the environment
   variable that holds the key.
2. Put the key in Secret Manager, under `ketoclub-` and that variable's name
   in lower case with `-` for `_` (`EXAMPLE_API_KEY` is
   `ketoclub-example-api-key`), typed at the prompt and written nowhere else:

   ```bash
   read -r -s -p "Key: " v; printf %s "$v" | gcloud secrets create ketoclub-example-api-key --data-file=-; unset v
   ```

   A model whose `base_url` names another variable in braces, such as an
   account id, needs that one as a secret in the same way.
3. Run `deploy/cloud_setup.sh` again: it lets the server read the key, and
   GitHub see only that it is there. Then set the repository variables below
   and deploy (section 17). The deploy stops when the model is not in the price
   table or a secret does not exist. Before any deploy from GitHub, by hand:

   ```bash
   FACTS_ENGINE=model FACTS_MODEL=<name> \
     deploy/cloud-run/deploy_service.sh
   ```

4. Build the app with the company that receives the dishes, the `company`
   of the model's entry in `prices.json`:

   ```bash
   flutter build ... --dart-define=KETOCLUB_DIET_PREFERENCES=true \
     --dart-define=KETOCLUB_FACTS_PROVIDER=<company>
   ```

   The app then names it in its privacy text and terms, and in each
   request. The server answers `notConfigured` and sends nothing when the
   request names another company or none (#812), so changing to another
   company's model needs a new build first. Such a build asks for the facts
   for a person who eats keto alone too (D82), so the cost the owner approves
   must count them.

5. Read the restaurants already on the map once (#840). The seed judges them
   for keto only, so until then their pins say nothing about the other
   preferences. The first line only looks and says what it can cost. The
   second **spends money, and needs the owner's yes to that amount**:

   ```bash
   cd backend && export KETOCLUB_ADMIN_TOKEN=<the server's ADMIN_TOKEN>
   uv run python tools/read_map_facts.py --server https://<server>
   uv run python tools/read_map_facts.py --server https://<server> --read --max-usd <amount>
   ```

   It stops at that amount, or when the month's model money is used up. Run
   it again to go on. Then make the map file again (D72).

**The four settings, for a deploy from GitHub (#842).** The owner sets them as
repository variables, all four in one sitting, after her yes to the cost for
each menu and the monthly maximum:

| Variable | To turn the preferences on |
|---|---|
| `KETOCLUB_DIET_PREFERENCES` | `true` |
| `KETOCLUB_FACTS_PROVIDER` | the `company` of the model's entry in `prices.json` |
| `FACTS_ENGINE` | `model` |
| `FACTS_MODEL` | the model's `name` in `prices.json` |

Then run the **Deploy** workflow with "server", and after it with "web app", as
`docs/LAUNCH_SETUP.md` steps 11 to 13 say, or once with "web app and server".
`deploy/check_preferences.sh` stops any deploy where the app has the
preferences and the server does not, or the other way round, and one that
names another company than the model's. It sees the settings, not what is live:
after a change always deploy both halves. `build.sh` refuses a build by
hand that names no company.

**Photos (D107) stay off at the launch.** They go on later, after a paid test through
`backend/tools/photo_server_check.py`, new privacy wording and a separate yes. The model
that copies them is the one with `reads_photos` in `backend/app/facts_model/prices.json`,
not `FACTS_MODEL`. It is Google's and is asked through this project with no key, so the
billing account must be a paid one, not a trial (D81). Then set
`FACTS_ENGINE` to `model+photos` (or `photos` alone) and `KETOCLUB_PHOTOS_PROVIDER` to that
model's `company`, `Google`, and deploy both halves. The same script stops a deploy with one of
them. Do not
roll the server back to a version from before D107 after that: it refuses the menus
that carry the new marks. To switch photos off, set `FACTS_ENGINE` back to `model`, delete the variable and
deploy both halves.

**Before it goes on**, the check's dishes are read once through the server's own
code (D94). Claude supplies the file, 177 new dishes, and scores the answers.
Upload the file to Cloud Shell (the three dots → **Upload**): it lands in your home
folder. With a key (`claude-haiku-5-5`, the launch's way, D95), from Cloud
Shell. **It costs money, so it needs the owner's yes to that run
and its maximums**:

```bash
cd ~/KetoClub/backend
uv run python tools/facts_server_check.py --dishes ~/<file> --model claude-haiku-5-5 \
  --cache --batch-dishes 10 --dry-run
```

This sends nothing and prints the most the check can cost. It should say about
26.5 cents: more than D93, because the instructions have grown since. **If it prints
more than 26.5 cents or 24 requests, stop and ask.** Only then, and with the yes, the
one that costs money:

```bash
cd ~/KetoClub/backend
gcloud config set project <the server's project>
ANTHROPIC_API_KEY="$(gcloud secrets versions access latest --secret ketoclub-anthropic-api-key)" \
  uv run python tools/facts_server_check.py --dishes ~/<file> --model claude-haiku-5-5 \
  --cache --batch-dishes 10 --out ~/check --max-usd 0.265 --max-requests 24
```

It stops at 26.5 cents and 24 requests. The tool says how many dishes were read, never
"passed": the scoring is done after, from the folder `~/check` (the three dots →
**Download**). That folder must be new or empty for each run. If `uv` is not found,
[uv's page](https://docs.astral.sh/uv/getting-started/installation/) has the line
that installs it; nobody has run this in Cloud Shell yet.

**With no key, through this project (D75, D81).** The models whose `provider` is
`google-cloud` or `google-cloud-anthropic` in `prices.json` need neither step 2 nor a $3 budget: Google
bills them in this project, inside the $10. **Turning one on needs the owner's
yes, with the cost and the monthly maximum stated first.** Do step 3 once by
hand from Cloud Shell, with that name as `FACTS_MODEL` (and `IMAGE` and
`WEB_PROJECT`, once GitHub has deployed: step 6). The script then
enables `aiplatform.googleapis.com` and gives the service's identity a role of
its own, `ketoclubModelCaller`, with the single permission
`aiplatform.endpoints.predict`; no key is mounted. Later deploys, GitHub's
included, find the role and change nothing. In step 4 the company is the entry's
`company`: `Google`, or `Anthropic` for Claude.
The global endpoint answers, so Google does not promise the country. To take
the permission back:

```bash
gcloud projects remove-iam-policy-binding <project> --condition None \
  --member "serviceAccount:ketoclub-backend@<project>.iam.gserviceaccount.com" \
  --role projects/<project>/roles/ketoclubModelCaller
```

**Claude Haiku needs more, once and by hand (D81)**, before step 3. The script does
none of this:

1. Upgrade the billing account to a paid one. A trial account cannot buy partner
   models, and the credit does not pay for them.
2. In the project, open
   <https://console.cloud.google.com/agent-platform/publishers/anthropic/model-garden/claude-haiku-5-5>,
   press **Enable**, answer the questions and accept the terms. This needs
   `roles/billing.admin` or `roles/consumerprocurement.orderAdmin` on the billing
   account.
3. Leave "data sharing" off. Nothing here needs it.
4. If the project is in an organization, let the policy
   `constraints/vertexai.allowedPartnerModelFeatures` allow `structured_outputs`.
   Google's page says it is off by default.
5. Look at the project's quota for the model on the global endpoint.

Then read the check's dishes once through the server's own code, before
`FACTS_ENGINE` goes on (D94). **It costs money, so it needs the owner's yes to
that run and its maximums.** From Cloud Shell, in `backend/`:

```bash
uv run python tools/facts_server_check.py --dishes <file> --model claude-haiku-5-5-cloud --dry-run
FACTS_CHECK_PROJECT=<project> FACTS_CHECK_TOKEN="$(gcloud auth print-access-token)" \
  uv run python tools/facts_server_check.py --dishes <file> --model claude-haiku-5-5-cloud \
  --out ~/check --max-usd <dollars> --max-requests <number>
```

The first line sends nothing and prints what the second would send and the most it
can cost. Add `--cache --batch-dishes 10` to both to try the other shape.

If it passes, use `claude-haiku-5-5-cloud` as `FACTS_MODEL`.

### Switching the preferences off again

Delete `KETOCLUB_DIET_PREFERENCES` and `FACTS_ENGINE` from the repository
variables, both together, and run **Deploy** with "web app and server". The app
is then keto only and the key is not mounted. The other two variables may stay.

To stop the spending at once, before that deploy, from Cloud Shell:

```bash
gcloud config set project <the server's project>
gcloud run services update ketoclub-backend --region me-west1 \
  --update-env-vars FACTS_ENGINE=off
```

It changes that one setting. The app then shows menus without those verdicts.
The next deploy sets the variables' values again, so delete them too.

Not verified: no deploy has run with it on, and nobody has switched it off yet.

## Sources

All read 2026-12-12 (some pages served as Google's cached copy of an
earlier date in December or October 2026).

- Cloud Run pricing: <https://cloud.google.com/run/pricing>
- Free tier and Free Trial: <https://docs.cloud.google.com/free/docs/free-cloud-features>
- Billing settings (request- or instance-based): <https://docs.cloud.google.com/run/docs/configuring/billing-settings>
- Maximum instances: <https://docs.cloud.google.com/run/docs/configuring/max-instances>
- Budgets and alerts: <https://docs.cloud.google.com/billing/docs/how-to/budgets>
- Programmatic budget notifications: <https://docs.cloud.google.com/billing/docs/how-to/budgets-programmatic-notifications>
- Disable billing with notifications (the official sample and its caveats): <https://docs.cloud.google.com/billing/docs/how-to/disable-billing-with-notifications>
- Control resource usage with notifications (stopping some resources instead): <https://docs.cloud.google.com/billing/docs/how-to/control-usage>
- Enable, disable or change billing for a project (roles to unlink): <https://docs.cloud.google.com/billing/docs/how-to/modify-project>
- A function's build service account: <https://docs.cloud.google.com/functions/docs/securing/build-custom-sa>
- Network pricing (data out): <https://cloud.google.com/vpc/network-pricing>
- Artifact Registry cleanup policies: <https://docs.cloud.google.com/artifact-registry/docs/repositories/cleanup-policy>
- Cloud Run URLs: <https://docs.cloud.google.com/run/docs/triggering/https-request>
- Cloud Shell: <https://docs.cloud.google.com/shell/docs/how-cloud-shell-works>
- Keton's needs: `docs/KETON_HOSTING_FIT.md` (#537), `docs/KETON_BUDGET.md` (#532, #552)

Added 2026-12-13 (D52):

- Firestore backups, schedules and restore: <https://docs.cloud.google.com/firestore/native/docs/backups>
- `gcloud firestore backups schedules create`: <https://docs.cloud.google.com/sdk/gcloud/reference/firestore/backups/schedules/create>
- Firestore pricing (backups, restores): <https://cloud.google.com/firestore/pricing>
- Log-based alerting policies: <https://docs.cloud.google.com/logging/docs/alerting/log-based-alerts>
- `gcloud beta monitoring channels create`: <https://docs.cloud.google.com/sdk/gcloud/reference/beta/monitoring/channels/create>
- Budget email recipients through Monitoring channels: <https://docs.cloud.google.com/billing/docs/how-to/budgets-notification-recipients>
- Alerting costs: <https://docs.cloud.google.com/monitoring/alerts/cost-control>, <https://cloud.google.com/products/observability/pricing>
- Cloud Run's request count in a filter: <https://docs.cloud.google.com/stackdriver/docs/solutions/slo-monitoring/sli-metrics/req-resp-metrics>
