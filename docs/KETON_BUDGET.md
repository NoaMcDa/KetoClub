# Keton's latency and memory budget on the CPU (#532)

Measured on 2026-12-02 on one Windows laptop with
`backend/tools/model_bench.py`. Nothing left the machine: no network call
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
| `hamosad56`: `test/fixtures/wolt_hamosad_menu.json` | 56 | 230 / 482 / 560 | 2 | 0 |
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

| Threads | Batch | Max len | Load s | First request s | gen60 p50 / p95 s | gen150 p50 / p95 s | hamosad56 p50 / p95 s | RSS after load | Peak RSS | Peak private |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 8 | 512 | 2.12 | 7.21 | 6.90 / 6.94 | 24.42 / 24.86 | 15.21 / 15.40 | 710 | 1,069 | 1,695 |
| 1 | 8 | 1024 | 2.02 | 8.55 | 8.31 / 8.39 | 29.37 / 30.44 | 16.33 / 16.85 (under load) | 716 | 1,297 | 2,279 |
| 2 | 8 | 512 (under load) | 2.10 | 4.22 | 4.24 / 4.71 | 14.95 / 15.93 | 9.37 / 9.53 | 724 | 1,083 | 1,709 |
| 2 | 8 | 1024 | 2.10 | 5.11 | 5.07 / 5.29 | 16.92 / 18.21 | 9.11 / 9.90 | 698 | 1,296 | 2,281 |
| 4 | 8 | 512 | 2.31 | 2.61 | 2.60 / 2.76 | 9.41 / 9.45 | 5.94 / 6.09 | 707 | 1,065 | 1,692 |
| 4 | 8 | 1024 | 2.04 | 3.23 | 3.22 / 3.27 | 11.57 / 11.66 | 6.19 / 6.25 | 723 | 1,297 | 2,280 |

### Batch size (4 threads, 1024 tokens)

| Threads | Batch | Max len | Load s | First request s | gen60 p50 / p95 s | gen150 p50 / p95 s | hamosad56 p50 / p95 s | RSS after load | Peak RSS | Peak private |
|---|---|---|---|---|---|---|---|---|---|---|
| 4 | 1 | 1024 | 2.03 | 2.52 | 2.55 / 2.57 | 9.71 / 9.76 | 4.85 / 4.90 | 716 | 1,075 | 1,701 |
| 4 | 4 | 1024 | 2.06 | 3.02 | 3.08 / 3.11 | 9.83 / 10.13 | 5.39 / 5.44 | 715 | 1,074 | 1,700 |
| 4 | 8 | 1024 | 2.04 | 3.23 | 3.22 / 3.27 | 11.57 / 11.66 | 6.19 / 6.25 | 723 | 1,297 | 2,280 |
| 4 | 16 | 1024 | 2.01 | 6.17 | 6.16 / 6.20 | 13.08 / 13.13 | 7.54 / 7.57 | 716 | 1,327 | 2,283 |
| 4 | 32 | 1024 | 2.03 | 12.15 | 12.10 / 12.15 | 21.26 / 21.51 | 10.94 / 11.88 | 717 | 3,619 | 4,339 |

### One dish a run, by threads and length

| Threads | Batch | Max len | Load s | First request s | gen60 p50 / p95 s | gen150 p50 / p95 s | hamosad56 p50 / p95 s | real0_60 p50 / p95 s | real1_150 p50 / p95 s | RSS after load | Peak RSS | Peak private |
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
| Time saved by 512 at the chosen defaults (1 thread, batch 1) | gen60 5.4%, gen150 8.3%, hamosad56 1.0% |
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
| `MODEL_BATCH_SIZE` | 8 (provisional) | **1** | The fastest in every comparison but one: at 1 thread, batch 8 took 40% / 24% / 30% longer (gen60 / gen150 / hamosad56); at 4 threads 26% / 19% / 28%, and 16 and 32 longer still. Batch 2 was 2 to 8% slower, except on the real 150-dish menu, where it was 2% faster. Also the leanest: peak RSS 1,066 MiB against 1,297 at batch 8 and 3,619 at batch 32 |
| `MODEL_THREADS` | 1 (provisional) | **1** | Right for a one-vCPU host, the smallest considered. More threads help on a bigger host: at batch 1, 2 threads ran 1.69 to 1.77 times as fast, 4 threads 2.33 to 2.58 times. Set it to the cores Keton may use |
| Truncation | card `max_length` 1024 | **1024, unchanged** | 512 saves 1 to 8% of the time and no memory at batch 1, and changes 1 of 130 gold verdicts. Nothing to record for #515 |

`MODEL_MAX_CONCURRENT_INFERENCES` (1) and Keton's rate limits were not
measured here and are unchanged.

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

## How to rerun

See "Keton's latency and memory budget" in `backend/README.md`.
