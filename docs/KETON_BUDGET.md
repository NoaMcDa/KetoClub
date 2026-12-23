# Keton's latency and memory budget on the CPU (#532)

Measured on 2026-12-02 (#532) and 2026-12-03 (#552, "Concurrent load"
below) on one Windows desktop with `backend/tools/model_bench.py`. Nothing left the machine: no network call
(the `health` check talks to a backend it starts on `127.0.0.1`), no model
but the local bundle. Numbers only; no dish text is in git.

**These numbers describe this machine, not a cloud host.** Hosting is not
decided; nothing here was measured on Google Cloud Run or any other host
(#537 checks the first candidate).

## The machine

| | |
|---|---|
| CPU | Intel Core i7-10700 @ 2.90 GHz (turbo up to 4.8 GHz) |
| Cores | 8 physical, 16 logical |
| RAM | 64 GB (63.8 GiB) |
| OS | Windows 11 Pro, Python 3.12, onnxruntime 1.32.0 (CPUExecutionProvider), tokenizers 0.23.3 |
| Bundle | `keton` 0.4, fp32 `model.onnx` (563 MB), card `max_length` 1024 (the only graph; every number is fp32) |

**Load.** The machine is shared with other agents. Before each series the
process list was checked, and CPU load and competing processes were logged
once a minute throughout (205 samples: median total load 7%, 90th percentile
17%, maximum 40%; with one Keton thread busy the floor is about 6%). Another
agent's pytest suite ran from 08:41 to 08:56, during the last minutes of the
1-thread / batch 8 / 1024 row (its 56-dish menu) and the whole 2-thread /
batch 8 / 512 row; those two rows were **taken under load** and are marked
below. A lighter tool of another agent (total load 1 to 13%) ran from 09:00
to 09:04, during the 2-thread / batch 8 / 1024 row, and from 11:00 to
11:04, during the 1-thread / batch 2 row. Every other row ran with no
competing process of this kind.

## The menus

| Menu | Dishes | Tokens per dish p50 / p90 / max | Over 512 tokens | Over 1024 |
|---|---|---|---|---|
| `gen60`: generated, seed 532 | 60 | 75 / 193 / 758 | 1 | 0 |
| `gen150`: generated, seed 532 | 150 | 111 / 379 / 3,582 | 5 | 2 |
| `inventa56`: `test/fixtures/wolt_inventa_menu.json`; measured on the real 56-dish Wolt recording that `wolt_inventa_menu.json` replaced on 2026-12-08 (same structure, invented text) | 56 | 230 / 482 / 560 | 2 | 0 |
| `real0_60`: a real Wolt menu (private, local only) | 60 | 148 / 450 / 483 | 0 | 0 |
| `real1_150`: a real Wolt menu (private, local only) | 150 | 127 / 226 / 280 | 0 | 0 |

The generated menus are Hebrew, built in code from a fixed list of generic
food words (no training text), and reach Keton through the Wolt converter
(#516) and `dish_text` (#521) as a served menu does. Their shape (words per
category, name, description, option label and value; option groups per
dish; values per group; the share of required groups and paid values) is
drawn from quantiles measured on the 48,954 dishes of the 728 Wolt menus in
`ml/newdata/menus`. The token lengths that come out, on 6,000 generated
dishes against the 48,954 real ones:

| Tokens per dish | p10 | p50 | p80 | p90 | p95 | p99 | over 512 | over 1024 |
|---|---|---|---|---|---|---|---|---|
| Real Wolt dishes | 33 | 79 | 212 | 331 | 442 | 805 | 3.4% | 0.54% |
| Generated dishes | 37 | 88 | 214 | 310 | 407 | 622 | 2.3% | 0.17% |

The body of the distribution matches; the generated tail is lighter (a real
dish with many option groups tends to have many values in each). The two
real menus, chosen as the menus of exactly 60 and 150 dishes, were timed
locally as a check and are named only by size.

## What a run times

Keton's whole CPU path for one menu, as `keton_classify` runs it: the Wolt
converter, `dish_text`, tokenising, the ONNX runs, `decide` and
`compose_menu`. Not timed: the analysis cache, the rate limit and HTTP (the
`health` check below gives the end-to-end request too). Each configuration
ran in a fresh process: load the bundle, one first request (`gen60`), then
per menu 2 warm-up runs and 20 timed runs. Peak RSS is the process's peak
working set and peak private bytes its peak commit charge, both read with
`psutil`. MiB throughout.

## Results

### Threads and truncation length (batch 8, the old default)

| Threads | Batch | Max len | Load s | First request s | gen60 p50 / p95 s | gen150 p50 / p95 s | inventa56 p50 / p95 s | RSS after load | Peak RSS | Peak private |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 8 | 512 | 2.12 | 7.21 | 6.90 / 6.94 | 24.42 / 24.86 | 15.21 / 15.40 | 710 | 1,069 | 1,695 |
| 1 | 8 | 1024 | 2.02 | 8.55 | 8.31 / 8.39 | 29.37 / 30.44 | 16.33 / 16.85 (under load) | 716 | 1,297 | 2,279 |
| 2 | 8 | 512 (under load) | 2.10 | 4.22 | 4.24 / 4.71 | 14.95 / 15.93 | 9.37 / 9.53 | 724 | 1,083 | 1,709 |
| 2 | 8 | 1024 | 2.10 | 5.11 | 5.07 / 5.29 | 16.92 / 18.21 | 9.11 / 9.90 | 698 | 1,296 | 2,281 |
| 4 | 8 | 512 | 2.31 | 2.61 | 2.60 / 2.76 | 9.41 / 9.45 | 5.94 / 6.09 | 707 | 1,065 | 1,692 |
| 4 | 8 | 1024 | 2.04 | 3.23 | 3.22 / 3.27 | 11.57 / 11.66 | 6.19 / 6.25 | 723 | 1,297 | 2,280 |

### Batch size (4 threads, 1024 tokens)

| Threads | Batch | Max len | Load s | First request s | gen60 p50 / p95 s | gen150 p50 / p95 s | inventa56 p50 / p95 s | RSS after load | Peak RSS | Peak private |
|---|---|---|---|---|---|---|---|---|---|---|
| 4 | 1 | 1024 | 2.03 | 2.52 | 2.55 / 2.57 | 9.71 / 9.76 | 4.85 / 4.90 | 716 | 1,075 | 1,701 |
| 4 | 4 | 1024 | 2.06 | 3.02 | 3.08 / 3.11 | 9.83 / 10.13 | 5.39 / 5.44 | 715 | 1,074 | 1,700 |
| 4 | 8 | 1024 | 2.04 | 3.23 | 3.22 / 3.27 | 11.57 / 11.66 | 6.19 / 6.25 | 723 | 1,297 | 2,280 |
| 4 | 16 | 1024 | 2.01 | 6.17 | 6.16 / 6.20 | 13.08 / 13.13 | 7.54 / 7.57 | 716 | 1,327 | 2,283 |
| 4 | 32 | 1024 | 2.03 | 12.15 | 12.10 / 12.15 | 21.26 / 21.51 | 10.94 / 11.88 | 717 | 3,619 | 4,339 |

### One dish a run, by threads and length

| Threads | Batch | Max len | Load s | First request s | gen60 p50 / p95 s | gen150 p50 / p95 s | inventa56 p50 / p95 s | real0_60 p50 / p95 s | real1_150 p50 / p95 s | RSS after load | Peak RSS | Peak private |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **1** | **1** | **1024** | 1.99 | 6.10 | **5.94 / 5.98** | **23.72 / 23.78** | 12.52 / 12.60 | 10.33 / 10.42 | 17.76 / 17.83 | 707 | **1,066** | 1,692 |
| 1 | 2 | 1024 | 2.07 | 6.50 | 6.41 / 6.44 | 24.16 / 24.27 | 12.97 / 13.08 | 10.50 / 10.60 | 17.39 / 17.54 | 713 | 1,072 | 1,699 |
| 1 | 1 | 512 | 2.01 | 5.68 | 5.62 / 5.71 | 21.75 / 21.89 | 12.39 / 12.50 | | | 707 | 1,065 | 1,691 |
| 2 | 1 | 1024 | 2.02 | 3.62 | 3.51 / 3.55 | 13.74 / 13.80 | 7.07 / 7.14 | | | 708 | 1,066 | 1,692 |
| 4 | 1 | 1024 | 2.03 | 2.52 | 2.55 / 2.57 | 9.71 / 9.76 | 4.85 / 4.90 | | | 716 | 1,075 | 1,701 |

**Spread.** p95 is the 95th percentile of the 20 timed runs; p50 their
median. The standard deviation was 0.2 to 1.3% of the median in 36 of the
46 menu series, 1.8 to 4.8% in the other 10. The widest are the rows run
beside other work: 1 thread / batch 8 / 1024 (56-dish menu 3.5%), both
2-thread batch-8 rows (2.3 to 4.8%); also 4 threads / batch 8 / 512 (60-dish
menu 3.0%) and 4 threads / batch 32 (56-dish menu 3.4%). The rows that
decided the defaults (batch 1 and 2) are all at 0.2 to 0.9%. Load time is 2.0 to 2.3 s in every
process; the first request after load costs the same as a warm one (no cold
penalty beyond the load itself).

### Speed against accuracy: 512 or 1024 tokens

| | |
|---|---|
| Real Wolt dishes over 512 tokens | 1,648 of 48,954 (3.4%); over 1024: 266 (0.5%) |
| Gold dishes over 512 tokens | 11 of 130 (longest 1,378) |
| Gold verdicts (colour and unsure, from `decide`) that change between 512 and 1024 | 1 of 130 |
| Time saved by 512 at the chosen defaults (1 thread, batch 1) | gen60 5.4%, gen150 8.3%, inventa56 1.0% |
| Peak RSS saved by 512 at batch 1 | none (1,065 against 1,066) |

This compares Keton with itself only, not with the labels.

### The event loop (`model_bench.py health`)

The backend started on `127.0.0.1` with `CLASSIFIER_ENGINE=keton` and the
real bundle; one 5-dish warm-up classify, then five 150-dish
`POST /v1/classify` (a new seed each, so never a cache hit) while a second
client polled `GET /v1/health` every 20 ms.

| | 1 thread, batch 1 | 4 threads, batch 1 |
|---|---|---|
| 150-dish classify over HTTP (5 requests), s | 20.45, 21.31, 17.24, 18.68, 19.25 | 8.01, 8.25, 7.21, 7.76, 7.97 |
| Health answers during the 150-dish classifies | 4,362 | 1,720 |
| Health p50 / p95 / max during them | 1.7 / 2.1 / 29.6 ms | 2.1 / 3.2 / 23.6 ms |
| Health idle p50 / max | 1.8 / 10.0 ms | 1.8 / 4.8 ms |
| During the 5-dish warm-up (first classify after start) max | 146.8 ms | 150.5 ms |
| Result | PASS (every answer under 100 ms) | PASS |
| Server process at the end: RSS / peak RSS / peak private | 838 / 1,100 / 1,774 MiB | not read |

The first run of this check **failed**: a health answer waited up to 508 ms
at the end of every 150-dish classify, because `compose_menu` (about 250 ms
for 150 dishes) and the analysis's validation ran on the event loop. They
now run in worker threads (`app/services/keton_classify.py`), and the
numbers above are after that change. The one slow answer left (about
150 ms) is in the first classify after start only, a one-time cost, which
is why the check warms up first and reports it apart.

## Decisions

| Setting | Was | Now | Why |
|---|---|---|---|
| `MODEL_BATCH_SIZE` | 8 (provisional) | **1** | The fastest in every comparison but one: at 1 thread, batch 8 took 40% / 24% / 30% longer (gen60 / gen150 / inventa56); at 4 threads 26% / 19% / 28%, and 16 and 32 longer still. Batch 2 was 2 to 8% slower, except on the real 150-dish menu, where it was 2% faster. Also the leanest: peak RSS 1,066 MiB against 1,297 at batch 8 and 3,619 at batch 32 |
| `MODEL_THREADS` | 1 (provisional) | **1** | Right for a one-vCPU host, the smallest considered. More threads help on a bigger host: at batch 1, 2 threads ran 1.69 to 1.77 times as fast, 4 threads 2.33 to 2.58 times. Set it to the cores Keton may use |
| Truncation | card `max_length` 1024 | **1024, unchanged** | 512 saves 1 to 8% of the time and no memory at batch 1, and changes 1 of 130 gold verdicts. Nothing to record for #515 |

`MODEL_MAX_CONCURRENT_INFERENCES` and Keton's rate limits were not measured
by #532; #552 measured them, with the new deadline and dish cap: see
"Decisions (#552)" below.

## Budget at the defaults (1 thread, batch 1, 1024 tokens, this machine)

| Menu | Measured p95 | Budget p95 | Measured peak RSS | Budget peak RSS |
|---|---|---|---|---|
| 60 dishes | 5.98 s generated, 10.42 s real | **12 s** | 1,066 MiB (the bench process, after its 150-dish menus) | **1.2 GiB** |
| 150 dishes | 23.78 s generated, 17.83 s real | **30 s** | 1,100 MiB (the whole server, after five 150-dish classifies) | **1.2 GiB** |

Both sit well inside the app's 120 s wait. `tests/test_model_budget.py`
fails when the median of the generated 60-dish menu exceeds three times the
recorded 5.94 s (17.8 s), when a bundle is given in `KETON_BUDGET_BUNDLE`.

**Does 2 GiB fit?** On this measure, yes, for one inference at a time: the
server process with the model loaded peaked at 1,100 MiB resident and
1,774 MiB committed after five 150-dish menus, below 2,048 MiB with about
0.9 GiB of margin by the resident figure and 0.27 GiB by the commit charge.
Batches of 8 or more would erode that (peak commit 2,280 MiB at 1024 tokens)
and a batch of 32 would not fit at all (3,619 MiB resident). These are
Windows working-set and commit figures; the container's memory accounting
on Linux was not measured.

**A cloud host (an estimate, unmeasured).** On Cloud Run with 1 vCPU,
`MODEL_THREADS` must stay 1, so the 1-thread column is the comparison. A
cloud vCPU is one hyperthread of a server core, usually clocked well below
this desktop's 4.8 GHz single-core turbo, so the single-thread figures here
are a best case per core: expect a 150-dish menu to take at least the
18 to 24 s measured, and plausibly 1.5 to 2 times that. That guess is not a
measurement; #537 measures the candidate host.

## Concurrent load (#552)

#552 added what #532 left out: several requests at once, the inference slot
count, a deadline on the wait for a slot, a cap on the dishes Keton reads,
and Keton's rate limits.

### What a run times

`model_bench.py concurrent` starts the backend on `127.0.0.1` with Keton on
and the real bundle, one backend per configuration (a fresh database, so
never a cache hit), sends one 5-dish warm-up, then per menu size a number of
rounds, each round `--clients` simultaneous `POST /v1/classify` requests of
generated menus (a new seed per request, the same seeds in every
configuration). It times every request whole, from send to answer over
HTTP: the wait for an inference slot, the inference, the composer, the rule
engine for any dish it decides, the cache write and the HTTP layer. "Menus
per minute" is the requests of a round divided by the round's wall time
(first request sent to last answer), over all rounds. During the timed runs
the deadline and the cap are set out of the way (`--deadline 3600`,
`--max-dishes 100000`), so every answer is Keton's and the wait is measured,
not cut off. `MODEL_BATCH_SIZE` is 1 throughout. `--cpus N` pins the backend
(the launcher and the real interpreter) to the last `N` logical processors
with `psutil`: a small host played on this machine, not measured on one.

The menus are #532's generator (Hebrew, the shape of real Wolt dishes)
with seeds of their own: `30000 + 1000 × dishes + round × clients + i`.
Seconds throughout; p50 and p95 over every request of the configuration.

### The machine and its load (2026-12-03)

The same desktop as above: Intel Core i7-10700, 8 cores and 16 logical
processors, turbo up to 4.8 GHz on one core, 64 GB, Windows 11, Python
3.12. It is shared with other agents. Before the timing runs the process
list was read and other processes' CPU was logged every 30 s (the cores
used by every process not started from this worktree; Windows' own "load
percentage" read 100% whenever the bench ran and is not used):

- 00:08 to 00:43, before any timing run: other agents' Python jobs (OCR
  scoring, test suites, a phone-latency job) used 2 to 13 of the 16
  logical processors. Single requests timed then took 16.2 to 19.9 s at 60
  dishes and 45.6 to 56.0 s at 150, and at 00:43, as the load fell, 8.7 to
  10.6 s at 60.
- 00:44 to 01:03, **the run under load**: other processes used 6.2 to 11.2
  logical processors (another agent's `llama-server` 3.6 to 8.2 until
  00:58, then another agent's Python jobs about 5, a music player about
  1.2 throughout), except about a minute at 00:58 at 1.8 to 2.6. The log
  of every process began at 00:47; at 00:46 a 10 s sample showed the
  `llama-server` at 7.8.
- 01:04 to 01:36, **every other run**: other processes used 1.2 to 2.9
  logical processors (the music player about 1.2; one other Python process
  at one core in parts of it).

So the quiet table and the one-CPU tables below are the numbers to use;
the run under load is kept to show what sharing the machine did.

### Three at once, all 16 logical processors, quiet (01:04 to 01:18)

`concurrent --slots 1 2 --threads 1 2 --dishes 60 150 --clients 3
--rounds 3`: 9 requests per row.

| Slots | Threads | CPUs | Dishes | At once | Requests | p50 s | p95 s | Max s | Menus per minute | Answers |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1 | all | 60 | 3 | 9 | 16.90 | 25.90 | 26.18 | 7.12 | keton 9 |
| 1 | 1 | all | 150 | 3 | 9 | 45.33 | 72.94 | 75.79 | 2.56 | keton 9 |
| 1 | 2 | all | 60 | 3 | 9 | 9.64 | 14.85 | 15.09 | 12.36 | keton 9 |
| 1 | 2 | all | 150 | 3 | 9 | 26.79 | 41.37 | 43.04 | 4.47 | keton 9 |
| 2 | 1 | all | 60 | 3 | 9 | 9.83 | 17.38 | 17.76 | 10.80 | keton 9 |
| 2 | 1 | all | 150 | 3 | 9 | 25.47 | 48.06 | 50.64 | 3.89 | keton 9 |
| 2 | 2 | all | 60 | 3 | 9 | 7.46 | 12.16 | 12.19 | 15.11 | keton 9 |
| 2 | 2 | all | 150 | 3 | 9 | 20.23 | 34.72 | 35.98 | 5.35 | keton 9 |

With one slot the three requests of a round answer one after another, so
p50 is about two menus' run and the maximum three: at 1 thread the three
150-dish rounds answered at 21.0, 45.3 and 68.7 s, 23.9, 51.5 and 75.8 s,
and 22.3, 45.1 and 66.5 s. For the same two cores, one slot
of two threads answered more menus a minute than two slots of one thread
(12.36 against 10.80 at 60 dishes, 4.47 against 3.89 at 150) with a lower
p95 (14.85 against 17.38 s, 41.37 against 48.06 s).

### The same, under load (00:44 to 01:03)

| Slots | Threads | CPUs | Dishes | At once | Requests | p50 s | p95 s | Max s | Menus per minute | Answers |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1 | all | 60 | 3 | 9 | 22.94 | 38.35 | 40.58 | 5.00 | keton 9 |
| 1 | 1 | all | 150 | 3 | 9 | 91.83 | 129.40 | 132.68 | 1.47 | keton 9 |
| 1 | 2 | all | 60 | 3 | 9 | 17.01 | 26.46 | 26.57 | 6.92 | keton 9 |
| 1 | 2 | all | 150 | 3 | 9 | 51.81 | 77.83 | 78.63 | 2.53 | keton 9 |
| 2 | 1 | all | 60 | 3 | 9 | 13.13 | 21.75 | 23.36 | 9.05 | keton 9 |
| 2 | 1 | all | 150 | 3 | 9 | 36.32 | 67.79 | 69.91 | 2.80 | keton 9 |
| 2 | 2 | all | 60 | 3 | 9 | 8.93 | 14.25 | 14.70 | 13.02 | keton 9 |
| 2 | 2 | all | 150 | 3 | 9 | 21.57 | 37.78 | 39.83 | 4.94 | keton 9 |

Sharing the machine slowed one thread most: the 1-slot, 1-thread 150-dish
row took 1.77 times as long at p95 (129.40 against 72.94 s), and two of its
requests answered after the app's 120 s (124.5 and 132.7 s). With no
deadline, that is the failure #552 describes.

### One logical processor (`--cpus 1`), quiet (01:19 to 01:25)

`concurrent --cpus 1 --slots 1 2 --threads 1 --dishes 60 150 --clients 3
--rounds 2`: 6 requests per row.

| Slots | Threads | CPUs | Dishes | At once | Requests | p50 s | p95 s | Max s | Menus per minute | Answers |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1 | 1 | 60 | 3 | 6 | 18.72 | 29.00 | 29.36 | 6.28 | keton 6 |
| 1 | 1 | 1 | 150 | 3 | 6 | 51.84 | 78.41 | 79.16 | 2.32 | keton 6 |
| 2 | 1 | 1 | 60 | 3 | 6 | 19.85 | 27.38 | 27.69 | 6.65 | keton 6 |
| 2 | 1 | 1 | 150 | 3 | 6 | 51.96 | 77.39 | 79.27 | 2.38 | keton 6 |

On one CPU a second slot changes neither the throughput nor p95: it only
splits the CPU between two menus, so the first answer of a round comes
later (60 dishes: 16.1 and 19.8 s against 9.4 and 8.9; 150 dishes: 43.5
and 47.2 s against 24.2 and 24.7).

### One menu at a time at candidate caps (`--cpus 1`), quiet (01:25 to 01:31)

`concurrent --cpus 1 --slots 1 --threads 1 --dishes 100 120 150 200
--clients 1 --rounds 3`: 3 requests per row, one at a time.

| Dishes | Seconds (3 requests) | Max s | 1-vCPU estimate (twice the max) s |
|---|---|---|---|
| 100 | 18.43, 16.06, 15.07 | 18.43 | 36.9 |
| 120 | 19.20, 19.45, 19.77 | 19.77 | 39.5 |
| 150 | 25.20, 21.87, 24.21 | 25.20 | 50.4 |
| 200 | 30.71, 29.86, 29.15 | 30.71 | 61.4 |

The estimate is the top of #532's guess for a cloud vCPU ("plausibly 1.5
to 2 times" this machine's single thread), not a measurement.

How many dishes the 728 Wolt menus of `ml/newdata/menus` have (counts only):
p50 59, p75 87, p90 124, p95 143, p99 199, max 226.

| Cap | Menus over it | Dishes past it |
|---|---|---|
| 100 | 125 (17.2%) | 4,480 (9.2%) |
| 120 | 79 (10.9%) | 2,436 (5.0%) |
| 150 | 30 (4.1%) | 848 (1.7%) |
| 200 | 7 (1.0%) | 93 (0.2%) |

### The chosen deadline and cap, five at once (`--cpus 1`), quiet (01:31 to 01:36)

`concurrent --cpus 1 --slots 1 --threads 1 --clients 5 --rounds 1
--deadline 45 --max-dishes 100` (and once with `--max-dishes 120`).

| Cap | Dishes | Answers, in order (s) |
|---|---|---|
| 100 | 60 | Keton at 10.4, 18.1, 27.9, 37.2, 45.4 |
| 100 | 150 | Keton at 23.6, 37.9, 55.4; rules stamped `timeout` at 46.6, 46.6 |
| 120 | 60 | Keton at 9.4, 19.5, 29.8, 40.4, 48.7 |
| 120 | 150 | Keton at 27.8, 48.3; rules stamped `timeout` at 47.4, 47.4, 47.4 |

The deadline bounds the wait, never the answer: the third 150-dish menu
started at 37.9 s, inside the 45 s, and answered at 55.4 s. A timed-out
request answered 1.6 to 2.4 s after the deadline, because on one CPU the
event loop shares the processor with the running inference. Beside four
other requests a menu's run is longer than alone: the first 150-dish menu
took 23.6 s for its 100 Keton dishes (18.43 s at most alone) and 27.8 s for
120 (19.77 s alone), the other requests' parsing and rule engine sharing
the CPU. "Menus per minute" is left out here: it would count the rule
engine's answers too.

### Memory

Peak RSS 1,101 to 1,119 MiB and peak private bytes 1,723 to 1,742 MiB in
every configuration above, two slots included: two one-dish inferences at
once added nothing measurable to the server's peak.

## Decisions (#552)

The host is one small free instance (owner, 2026-11-15), so every setting
is chosen for one vCPU, using the one-CPU rows and #532's estimate that a
cloud vCPU takes up to twice as long as this desktop's single thread. The
app waits 120 s for `/v1/venue-menus` and `/v1/classify`; the Wolt or 10bis
fetch before the Keton step is bounded by its timeouts, 5 s to connect and
15 s to read, so about 20 s at most.

| Setting | Was | Now | Why |
|---|---|---|---|
| `MODEL_MAX_CONCURRENT_INFERENCES` | 1 (provisional) | **1** | On one CPU a second slot answered no more menus a minute (60 dishes 6.65 against 6.28, 150 dishes 2.38 against 2.32) and delayed every round's first answer (150 dishes 43.5 s against 24.2 s). Two menus sharing one CPU each run about twice as long, so with two slots a menu that starts at the deadline could answer at the deadline plus twice a capped menu's run, past the app's wait. On more cores raise `MODEL_THREADS` first: one slot of two threads beat two slots of one thread on throughput and p95 |
| `KETON_MAX_DISHES` | none (new) | **100** (**110** since D59, below) | A 100-dish menu took at most 18.43 s alone on one logical processor; twice that, 36.9 s, is inside the deadline, which the issue requires. 120 fits that rule too (39.5 s), but not the app's wait once other requests share the CPU: beside four others its first 120 dishes took 27.8 s, doubled 55.6 s, and 20 + 45 + 55.6 is 121 s. The same burst at 100 took 23.6 s: 20 + 45 + 47.2 ≈ 112 s. 82.8% of the 728 Wolt menus are read whole; 9.2% of all dishes take the rule engine's verdict, counted as `over_max_dishes` |
| `KETON_DEADLINE_SECONDS` | none (new; the issue proposed 90) | **45** | The deadline bounds the wait for a slot, not the answer: a menu that starts at the deadline runs to the end. The latest answer is therefore fetch + deadline + one capped menu: 20 + 45 + 36.9 ≈ 102 s on the 1-vCPU estimate (112 s with the burst above), under the app's 120 s. With 90 it would be about 147 s, which is the failure #552 sets out to stop. 45 is also above the capped menu's 36.9 s, so a request queued behind one capped menu still gets Keton |
| `KETON_RATE_LIMIT_PER_MINUTE` (removed by D74) | 10 (the analysis bucket's, provisional) | **3** | The menus one instance answers a minute within the deadline: 6.28 median-size (60-dish) menus a minute on one logical processor here, halved for the 1-vCPU estimate, 3.1. On that estimate a 60-dish menu runs about 19 s, so of menus sent at once the third starts at about 38 s, inside the deadline, and a fourth would start past it. More from one install in a minute could only queue behind each other and others into a `timeout` |
| `KETON_RATE_LIMIT_PER_DAY` (removed by D74) | 60 (the analysis bucket's, provisional) | **180** | An hour of the minute rate (3 × 60). Keton costs no money (the analysis bucket's 60 rationed paid Gemini calls until #557 retired both), so the day cap only stops one install from holding the one instance all day; a cache hit, including a change of options (#552), spends nothing |

What these do not cover: the 1-vCPU figures are this desktop pinned to one
logical processor, doubled; nothing ran on a cloud host (#537). The fetch's
20 s is its timeouts, not a measurement. A request spends its Keton bucket
token before it waits for a slot, so a request that then times out has
spent one.

**D59 (2026-12-16): the cap is 110.** The owner chose to raise it from 100
and to check the answer's time on Cloud Run later. Measured again on this
desktop with `model_bench.py first-pass` (one menu at a time, a fresh
backend per size, pinned to one logical processor, generated menus, the
load of other agents logged): the slowest quiet 110-dish menu took 20.05 s
(40.1 s doubled, inside the deadline), the slowest quiet 120-dish one
28.31 s (56.6 s doubled, past it). Since D39 `/v1/classify` has no fetch
before the Keton step, and the 15 s cold start guessed for Cloud Run
takes its place in the latest answer. Every number, the bursts and the
rule are in `docs/DEPLOY_CLOUD_RUN.md`, section 14; its step 11 measures
the cap again on Cloud Run after the first deploy.

## How to rerun

See "Keton's latency and memory budget" in `backend/README.md`.
