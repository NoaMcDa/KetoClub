# A database for accounts and community content (#657)

> **Overtaken.** This research recommends Neon. The owner chose **Firestore** on
> 2026-12-13 ([D47](decisions/D47.md)), and Firestore will be the only database
> ([D84](decisions/D84.md)). The findings below are kept as they were written.

Desk research of 2026-12-12. Nothing was signed up for, deployed or run on any
service. Dates in the tables are the dates of the page copies the reading tool
served (most are 2026-12-11); where a page is older, the row says so.

## The answer

Use **Neon** (serverless Postgres) on its free plan for accounts and community
content, and **Firebase Authentication** for sign-in. Neon is the only
candidate that is free, does not pause the database in a way that needs a
person to resume it (it scales to zero after 5 minutes and wakes on the next
connection), keeps a 6-hour restore window on the free plan, and holds 1 GB,
twice Supabase's and MongoDB Atlas's free storage. The backend already talks
SQL through SQLAlchemy, so moving from SQLite is a connection string and a
driver, not a rewrite. At 1,000 users every free tier here is enough. At
10,000 users Neon's free compute (100 CU-hours a month) is likely to run out,
and the next step up is Neon's Launch plan at roughly $13 to $20 a month by the
arithmetic below. Cloud SQL has no free tier and costs about $10 a month from
day one. Supabase is the close second: free, with sign-in built in, but it
pauses after a quiet week and has no backups on the free plan.

## Comparison table

| | **Neon** (Postgres) | **Supabase** (Postgres + Auth) | **Cloud SQL** for PostgreSQL | **MongoDB Atlas** M0 (in use for #535) |
|---|---|---|---|---|
| Free limits | 1 GB storage per project (20 GB per account); 100 CU-hours compute per project a month; autoscaling to 2 CU; 5 GB egress a month; 100 projects | 500 MB database per project; 5 GB egress; shared CPU, 0.5 GB RAM; 2 active projects | **No free tier.** $300 trial credit for new customers | 512 MB storage; shared RAM and CPU; 100 operations a second; 10 GB in and 10 GB out per rolling 7 days; one free cluster per project |
| Sleep or pause | Scales to zero after 5 minutes idle; cannot be turned off; wakes on the next connection (wake time not stated). When the 100 CU-hours run out, "that project's compute is suspended until the next billing period or until you upgrade". Free projects inactive 90 days or more "are subject to deletion" (from 5 October 2026) | Free projects with "low activity over a 7-day period" are paused; "a few user requests to the database each day over the previous week is enough" to prevent it. A paused project is resumed **by hand** in the dashboard, up to 1 year after the pause | None: always on (billed) | Paused "after 30 days of inactivity where there are zero connections" |
| Backups | Instant restore within the last **6 hours**, up to 1 GB of change history (free). Launch: up to 7 days, $0.20 per GB-month | **None** on free ("regularly export your data using the Supabase CLI `db dump`"). Pro: daily, kept 7 days | Automated backups, billed at $0.000109589 per GiB-hour used | "Only available as a private preview feature": daily snapshot, 4 kept. Otherwise none |
| Region | AWS: us-east-1, us-east-2, us-west-2, eu-central-1 (Frankfurt), eu-west-2 (London), ap-southeast-1, ap-southeast-2, sa-east-1. **No Israel region** | 17 AWS regions, nearest is eu-central-1 (Frankfurt). **No Israel region** | Any Google region, including me-west1 (Tel Aviv); me-west1 price not read | GCP me-west1 (Tel Aviv) is listed; whether Free or Flex runs there **could not be read** from the page |
| Connections from Cloud Run | Pooler accepts up to 10,000 client connections; 0.25 CU has `max_connections` 112 (105 usable) | Free (Nano): 60 direct, 200 through the pooler | Not read; Cloud Run connects through the Cloud SQL connector | 500 connections |
| Sign-in on the same service | "Managed Better Auth", up to 60k MAU per project on free | Supabase Auth, 50,000 MAU free; Pro 100,000, then $0.00325 per MAU | No (Google's sign-in is Firebase Authentication / Identity Platform) | No |
| Next step up | Launch: no minimum; $0.106 per CU-hour, $0.35 per GB-month; 500 GB egress per project | Pro: from $25 a month; 8 GB disk then $0.125 per GB; Micro compute (1 GB RAM, 60 direct, 200 pooler connections) included; never paused | Smallest shared-core `db-f1-micro` (0.6 GiB): $0.0105 an hour (Iowa); SSD storage $0.000232877 per GiB-hour; "not covered by the Cloud SQL SLA" | Flex: $0.011 an hour, "Up to $30/month", 5 GB. Dedicated from $0.08 an hour, "Starts at $56.94/month" |
| Fits the current code | Yes: SQLAlchemy, Postgres driver | Yes: SQLAlchemy, Postgres driver | Yes: SQLAlchemy, Postgres driver | No: the community tables would be rewritten for documents |
| Sources (date read) | [pricing](https://neon.com/pricing) (copy 2026-12-11), [plans](https://neon.com/docs/introduction/plans) (copy 2026-12-11), [regions](https://neon.com/docs/introduction/regions) (copy 2026-12-11), [connection pooling](https://neon.com/docs/connect/connection-pooling) (copy 2026-12-11) | [pricing](https://supabase.com/pricing) (copy 2026-12-11), [pausing](https://supabase.com/docs/guides/platform/free-project-pausing.md) (copy 2026-12-11), [backups](https://supabase.com/docs/guides/platform/backups) (copy 2026-12-11), [regions](https://supabase.com/docs/guides/platform/regions) (copy 2026-12-11), [compute](https://supabase.com/docs/guides/platform/compute-and-disk) (2026-12-12) | [pricing](https://cloud.google.com/sql/pricing) (**older copy, 2026-10-27**) | [pricing](https://www.mongodb.com/pricing) (copy 2026-12-11), [free limits](https://www.mongodb.com/docs/atlas/reference/free-shared-limitations/) (copy 2026-12-11), [GCP regions](https://www.mongodb.com/docs/atlas/reference/google-gcp/) (copy 2026-12-11) |

Sign-in, if kept apart from the database: **Firebase Authentication**, 50,000
MAU at no cost on both the Spark (no card) and Blaze plans; phone sign-in is
billed per SMS and is not free
([Firebase pricing](https://firebase.google.com/pricing), copy 2026-12-11).
Firestore was not a candidate in the issue; its free quota is 1 GiB, 50,000
reads and 20,000 writes a day (same page), and it would also mean rewriting
the tables.

Traffic between Cloud Run and a database outside Google: Cloud Run's outbound
internet data is free for 1 GiB a month "within North America", then billed
at Google's network prices; transfer to Google resources in the same region is
free ([Cloud Run pricing](https://cloud.google.com/run/pricing), 2026-12-12).
Queries leaving Cloud Run are small; replies coming in are inbound.

## Cost at 1,000 and 10,000 users

**Assumptions, not measurements.** The database grows with restaurants, not
users. A normalised menu is about 1 KB per dish: the recorded 56-dish Wolt
menu in `backend/tests/fixtures/golden/wolt_menu.json` is 58,162 bytes as
JSON (measured here). A stored menu with its analysis is taken as about
120 KB before Postgres compresses it. Users are assumed to add one menu for
every two users at 1,000 users, and 4,000 menus at 10,000 users (Overture
lists about 12,354 Israeli restaurants, so not every place gets one). An
account with its settings is taken as 2 KB. Compute: a quiet backend wakes the
database a few hours a day at 1,000 users; at 10,000 users it is busy most
waking hours (16 hours a day).

| | 1,000 users | 10,000 users |
|---|---|---|
| Data | about 500 menus, 60 MB, plus 2 MB of accounts | about 4,000 menus, 480 MB, plus 20 MB of accounts |
| **Neon** | **$0.** Storage and compute within free | Storage fits (about 0.5 of 1 GB). Compute: 16 h × 30 days × 0.25 CU = 120 CU-hours, over the 100 free. On Launch (no free allowance): 120 × $0.106 = **about $13**, up to 0.25 CU always on, 730 × 0.25 × $0.106 = **about $19.35**, plus 0.5 GB × $0.35 = $0.18 a month |
| **Supabase** | **$0** (sign-in included) | At or over the 500 MB limit: **$25 a month** Pro, unless menus are stored compressed |
| **Cloud SQL** | **about $9.40 a month**: `db-f1-micro` 730 h × $0.0105 = $7.67, plus 10 GiB SSD × 730 h × $0.000232877 = $1.70, plus backups (Iowa prices) | Same, about $9.40, unless the instance must grow |
| **MongoDB Atlas** | **$0**, if the Keton prediction log leaves room in the 512 MB | Over 512 MB: Flex, $0.011 an hour = about $8 a month at the base, "up to $30" |
| **Sign-in** (Firebase Auth or Supabase Auth) | $0 | $0 (both free to 50,000 MAU) |

## Recommendation

1. **Neon free plan for the community database** (accounts' profile rows,
   places, menus, ratings), in Frankfurt (`aws-eu-central-1`), the nearest
   region. Set `DATABASE_URL` to Neon's **pooled** connection string. Keep
   SQLAlchemy's pool small (the backend runs one Cloud Run instance), with
   `pool_pre_ping=True` so a connection dropped while Neon was asleep is
   replaced. Run Cloud Run in a region close to Frankfurt if the
   free-tier terms allow; the latency was not measured.
2. **Firebase Authentication for sign-in.** It is Google's, like Cloud Run;
   free to 50,000 users; FlutterFire is its first-party Flutter client; the
   backend checks the ID token and stores only the Firebase user id. Keep
   sign-in separate from the data so either can be changed alone. Supabase
   (database and sign-in together) is the alternative if one vendor matters
   more than the weekly pause and the missing backups.
3. **Backups beyond Neon's 6 hours, at no cost:** a scheduled `pg_dump`
   (for example a weekly GitHub Actions job) to a private store. This also
   keeps the project active, so the 90-day deletion rule never applies.
4. **Leave MongoDB to the prediction log.** Its 512 MB is better kept for
   #535; moving community tables there would mean rewriting them.
5. **Next step up when the free compute runs out:** Neon Launch, pay as you
   go, roughly $13 to $20 a month at 10,000 users by the arithmetic above.

## Migration from SQLite

`backend/app/db.py` already says "Postgres is an env-var swap later (set
DATABASE_URL to a postgres:// URL and remove the SQLite-specific
connect_args)". What was checked in the code on `claude/keton-epic`:

- The SQLite-only parts are in `db.py` alone: `check_same_thread`, the
  `StaticPool` for in-memory tests and `PRAGMA journal_mode=WAL`, each already
  behind a `startswith("sqlite")` test.
- The services use portable SQLAlchemy ORM calls (`session.get`,
  `session.add`, `session.merge`, `select`), and `cache_purge.py` uses
  `DROP TABLE IF EXISTS`, which Postgres accepts.
- Add a Postgres driver to `backend/pyproject.toml` (none is listed today) and
  Alembic for schema changes; today the schema is made by `create_all` at
  start.
- **`analysis_cache`**: a 7-day cache. Start it empty on Postgres; nothing is
  lost but some repeated work.
- **`stored_menus`**: copy the rows once with a short script that reads the
  SQLite file and inserts through the same models (the table has no
  install-id column, so nothing personal moves). Only `scan` and `website`
  rows exist since D39 and #603. One thing to fix on the way: an upload reads
  the row and then adds it, which SQLite serialises but two concurrent
  uploads on Postgres could turn into a duplicate-key error. An
  `INSERT ... ON CONFLICT` upsert avoids that.
- Test against a local Postgres in CI as well as in-memory SQLite, since the
  tests today run only on SQLite.

## What remains unmeasured

- Neon's wake time after scale to zero, and the round trip from Cloud Run to
  Frankfurt (no page states it; nothing was deployed).
- Whether Atlas Free or Flex runs in me-west1 (the page's table cells were
  empty when read).
- Cloud SQL's me-west1 prices; the figures above are Iowa's, from a page copy
  of 2026-10-27.
- Real menu and analysis sizes in Postgres after compression, and how many
  menus users actually add. The cost table rests on the stated assumptions.
- Whether Neon's free plan asks for a card (the plans page did not say).
- How Neon's "Managed Better Auth" works from Flutter; not read, because
  Firebase Authentication was preferred.
