# Where Surya can run for free (#562)

> **History.** The code of this reader is deleted (D68). The last commit that has it is `fb41be2e7a00f89d13a8f9f9d4b45a2d58df79b4`.

Measured and read on 2026-12-07 and 08, and again on 2026-12-16 (sections 7
to 9: four pages, three runs each at 2 and 4 threads, and every host page
read again). Surya 2.5 with small images scaled
up (`surya-up`) is the photo reader #561 chose for the background lane. This
document measures what a page costs on a CPU, reads what each free host
allows, and says where the reader can run at no cost, against the rule "the
better reading arrives within 10 minutes a page, or Surya stays off".

Every number is marked **measured** (on the machine named in section 1),
**cited** (read from the linked page on 2026-12-07 or 08) or **estimate**.
Nothing was signed up for, deployed or run on any host or phone. No menu
text, photo or reader output is in this file: the timing tool keeps numbers
only.

The owner's answers of 2026-12-07 and 08 shape the comparison:

- Her GPU desktop is **not** a candidate. Its number is kept as context only.
- Surya's licence: accepted on 2026-12-07 conditional on #563's reading of
  the real terms, and accepted on 2026-12-08 (`docs/SURYA_LICENCE.md`).
- The 10 minutes a page limit is not confirmed ("If surya takes 10 minutes we
  might want to use a different one"), so results are given against 10, 5
  and 2 minutes.

**Owner decision, 2026-12-16:** "Surya stays off; the photo reader is
Tesseract best only; revisit only if a free host becomes fast enough"
(section 9).

## The owner's three questions, answered

**(a) Will Surya run on a phone? Not practical.** It could start on a
recent phone with 6 GB of memory or more, but no phone has run it and the
cost is: **836 MB** of weights to download (Keton's 111 MB is already the
largest thing the app carries), **about 1.7 GiB** of memory at peak
(measured on the desktop), and **3 to 8 minutes a typical page** of full
load on every big core with the app held on screen (estimate from the
desktop runs), plus a native llama.cpp plugin for Android and iOS that does
not exist, and nothing on the web build. The licence allows it, with
conditions: putting the weights in the app is "Distribute copies of the
Model", so every user must get a copy of the licence, the app's own terms
must carry its use restrictions (paragraph 5), and Datalab must be credited
(`docs/SURYA_LICENCE.md`, paragraph 4). Section 4.

**(b) Where can it run for free, hosted?** Only two free hosts hold it, and
neither has been tried (estimates from this desktop, section 3):

| Free hosted place | Seconds a typical page | Pages a day at no cost | Verdict |
|---|---|---|---|
| Oracle Cloud Always Free, Ampere A1 VM, 2 OCPU, 12 GB | 390 to 780 s (6.5 to 13 min), estimate; no arm64 core has run Surya | 110 to 215, one at a time, nothing to spend | The only free place with volume; on the 10-minute line |
| Google Cloud Run job, 4 vCPU | 225 to 420 s (3.8 to 7 min), estimate | 5 to 9 at most, out of the same monthly allowance Keton runs on, and billed past it | Fast enough for a typical page; a trickle, and not safe at zero cost |
| Cloud Run service (request-based billing, #537's default) | as the job, but only inside a request held open | as above | A reading started after the response stalls: no CPU is given |
| Hugging Face ZeroGPU | about 9 s (the desktop GPU's speed; not run) | about 33 (5 GPU-minutes a day) | Unverified lead: Gradio and PyTorch only, Surya runs under llama.cpp; photos would go to Hugging Face |
| Fly.io, Render, Koyeb, e2-micro, HF CPU Spaces | no fit: 512 MB to 2 GB, or a fraction of a CPU, or not free | none | Out |
| Scheduled GitHub Actions runner | 300 to 840 s, estimate | hundreds | Out: GitHub's terms forbid it |

Measured on the desktop as a stand-in (section 1): **348 s a page at 1
thread, 208 s at 2 and 149 s at 4 with the machine nearly quiet; 638, 321,
191 and 138 s at 1, 2, 4 and 8 threads with it busy** (the busy figures
are closer to a shared cloud vCPU), on the shortest public page; about
1.7 GiB of RAM at any thread count.

**(c) Surya takes minutes a page everywhere free, so which reader
instead?** No other model reader is faster on a CPU: HunyuanOCR, the
smallest model in the bake-off, was timed here and spends as long on the
image as Surya does (section 5), and Chandra and Qwen3.5-9B are slower and
need 5 to 8 GB. The alternative is **Tesseract with `tessdata_best` and
the price-row repair**: 46% Keton agreement on the owner's photos against
41% for the reader served today and 64% for Surya (`docs/OCR_PHOTO_BAKEOFF.md`),
at **4.0 s a page** on one core (the bake-off) and a median of 12 s on this
busy machine, with a 19 MB model under Apache-2.0. It is the free gain that
exists now; Surya's extra 18 points cost minutes a page.

**The recommendation (section 6):** no free place is shown to meet 10
minutes a page, so **Surya stays off behind its setting**, and the instant
reader moves to Tesseract best with rows. The one measurement that could
change that is a Surya page on a real Oracle A1 VM. The re-run of
2026-12-16 (sections 7 to 9: three pages, 17 runs at 2 and 4 threads)
confirms it, and the owner decided the same day that Surya stays off.

## 1. What a page costs on a CPU (measured)

**The machine.** One Windows 11 desktop: Intel Core i7-10700 @ 2.90 GHz
(8 cores, 16 logical processors, turbo to 4.8 GHz), 64 GB of RAM. It is the
machine of #505, #532 and the photo bake-off. llama.cpp build b12931, the
CPU build of `llama-server` (65 MB), Surya 2.5 as the Q8_0 GGUF with its
projector, and `surya-ocr` 0.24.0's own page preparation and prompt.

**It is a stand-in, not a host.** The thread count is limited with
`llama-server`'s own `--threads` and `--threads-batch`, as the issue asks;
the process is not pinned. A desktop core at turbo clock is faster than a
free host's vCPU, so every figure here is a floor for a host.

**How it was run.** `backend/tools/surya_cpu_bench.py` (new, this issue)
starts `llama-server` on 127.0.0.1 with one slot and a 16,384-token
context, sends the single full-page request `surya-up` sends for a page
(the page scaled up as `ocr_read.py` does, Surya's `scale_to_fit`, Surya's
full-page prompt, temperature 0, at most 12,288 output tokens), reads the
server's own timings, its peak memory and the machine's load, and stops the
server. Every run is a cold start with no prompt cache. Pages were read in
full, not cut short: nothing below is extrapolated from a truncated run.
The page is `he_emek_photo`, a public photograph from #505's 14 units
(19 dishes, Hebrew), scaled up to 2,156 x 2,884 px: **4,130 image tokens**
and 417 or 509 output tokens (the reading is not identical at every thread
count). One more public unit, `he_grill_p1` (a rendered PDF page, 4,088
image tokens, 1,162 output tokens), checks the arithmetic below. No owner
photo was used.

**How loaded the machine was: heavily.** Eleven other agents ran tests on
it throughout. The tool measured 9 to 15 of the 16 logical processors busy
with other work during all runs but one, and for long stretches the machine
sat at 100%. A load gate (start only when fewer than 4 logical processors
are busy) waited 13 minutes without opening on 2026-12-07 and was given
up; on 2026-12-08 it opened twice, for one run at 4 threads and one at 1.
So there are three kinds of run:

- **Quiet**: three runs, at 1, 2 and 4 threads, started with fewer than 4
  logical processors busy elsewhere (1.7, 3.0 and 5.2 busy on average
  while they ran; the 4-thread run was joined by other work halfway). They
  are the figures for cores the reader had more or less to itself, at
  turbo clock.
- **Busy, high priority**: `llama-server` in Windows' high priority class,
  so its threads always ran (the "cores it got" column is the proof), but
  each shared a physical core with other work and the clock was the
  all-core one. That is close to what a cloud vCPU is, one hardware thread
  of a shared core (the usual arrangement; the Cloud Run pages read do not
  say), so these rows are used as the stand-in for a host.
- The first runs, at normal priority on the busy machine, did not get
  their threads and are listed only to show the spread.

One 1-thread run at normal priority was lost when its server was stopped
from outside in mid-page (another agent's clean-up, presumably).

### Every run (measured)

| Threads | Condition | Page, s | Of which the image, s | Tokens written a second | Cores it got | Other logical processors busy |
|---|---|---|---|---|---|---|
| 1 | **quiet**, high priority | **348** | 310 | 11.2 | 1.00 | 1.7 |
| 1 | busy, high priority | **638** | 566 | 5.9 | 1.00 | 13.7 |
| 1 | busy, high priority | 777 | 673 | 4.0 | 1.00 | 14.9 |
| 2 | **quiet** | **208** | 180 | 15.1 | 1.93 | 3.0 |
| 2 | busy, high priority | **321** | 265 | 7.6 | 1.92 | 10.2 |
| 2 | busy, high priority | 367 | 320 | 9.2 | 1.92 | 12.6 |
| 2 | busy, normal priority | 308 | 276 | 14.0 | 1.76 | 9.8 |
| 4 | **quiet** at the start, high priority | **149** | 96 | 9.8 | 3.57 | 5.2 |
| 4 | busy, high priority | **191** | 146 | 11.4 | 3.52 | 9.1 |
| 4 | busy, high priority | 214 | 167 | 11.1 | 3.59 | 10.9 |
| 4 | busy, normal priority | 283 | 199 | 6.2 | 2.69 | 12.8 |
| 4 | busy, normal priority | 377 | 280 | 5.4 | 1.99 | 14.0 |
| 8 | busy, high priority | **138** | 95 | 10.0 | 6.48 | 8.9 |
| 8 | idle (#505, `docs/OCR_RESEARCH.md`) | 199 for a 1,162-token page | about 90 | about 10 | not recorded | idle |

### The table the issue asks for

Seconds for this page, the minimum and (all runs); memory is the
`llama-server` process alone.

| Threads | Seconds a page, busy machine: min (runs) | Seconds a page, quiet machine | RAM after load | Peak RAM (resident) | Peak RAM (committed) |
|---|---|---|---|---|---|
| 1 | **638** (638, 777) | **348** (one run) | 1,056 MiB | 1,657 MiB | 1,469 MiB |
| 2 | **321** (321, 367) | **208** (one run) | 1,056 MiB | 1,658 MiB | 1,470 MiB |
| 4 | **191** (191, 214) | **149** (one run) | 1,056 MiB | 1,659 MiB | 1,470 MiB |
| 8 | **138** (one run) | about 130 (estimate from #505's idle speeds) | 1,056 MiB | 1,658 MiB | 1,473 MiB |

Memory did not change with the thread count (peak resident 1,657 to 1,659
MiB on this page, 1,606 MiB on `he_grill_p1`). These are Windows'
working-set and private-byte figures; Linux cgroup accounting was not
measured. Loading took 1.0 to 2.6 s with the weights already in the file
cache.

*Corrected by section 7 (2026-12-16):* the quiet 4-thread run above (149
s) was slowed by work that joined it halfway; quiet, this page took 119 to
123 s at 4 threads, and the 4-thread estimates below are about a fifth too
high for a quiet core. The 2-thread figures and the memory figures were
confirmed.

### From this page to any page

A page's time is the image, then the writing: **image seconds + output
tokens / tokens a second.** The image costs the same for every page,
because a scaled-up page fills Surya's image budget: the 12 public units
of #505 came to 4,064 to 4,130 image tokens each on the GPU run. Their
output ran from 498 to 4,161 tokens, **median 1,292**, mean 1,684 (read
from that run's server log; numbers only). The owner's photos are much the
same length: the GPU run took 9.0 s a page on them and 10.7 s on #505's
units.

| Threads, condition | This page (417 to 509 tokens), **measured** | Median page (1,292 tokens), **estimate** | Longest page (4,161 tokens), **estimate** |
|---|---|---|---|
| 1, quiet | 348 s | 425 s (7.1 min) | 680 s (11.3 min) |
| 1, busy | 638 to 777 s | 785 to 990 s (13 to 17 min) | 1,270 to 1,700 s (21 to 28 min) |
| 2, busy | 321 to 367 s | 435 to 460 s (7 to 8 min) | 775 to 810 s (13 to 14 min) |
| 2, quiet | 208 s | 265 s (4.4 min) | 455 s (7.6 min) |
| 4, quiet at the start | 149 s | 225 s (3.8 min) | 520 s (8.7 min) |
| 4, busy | 191 to 214 s | 260 to 285 s (4.3 to 4.7 min) | 510 to 540 s (8.5 to 9 min) |
| 8, busy | 138 s | 225 s (3.7 min) | 515 s (8.6 min) |

The check: `he_grill_p1`, 1,162 tokens, at 2 threads on the busy machine
took **405 s, measured**; the arithmetic from the other page's two
2-thread runs gives 418 and 446 s.

### What the measurements say

- **A page takes minutes on any CPU, and the image is most of it**: 89% of
  this page's time at 1 thread, 83% at 2, 76% at 4 and 69% at 8.
- **More threads help less and less.** On the busy machine 1 to 2 threads
  is 2.0 times as fast, 2 to 4 is 1.7 times, 4 to 8 is 1.4 times. Writing
  does not speed up past 2 to 4 threads at all (15 tokens a second at 2
  quiet threads, 10 at 8).
- **About 1.7 GiB of RAM**, whatever the thread count.
- **What shares the core matters as much as the thread count.** One
  thread took 348 s with the machine nearly idle and 638 to 777 s with the
  other hardware thread of its core and the rest of the machine busy: about
  twice as long, for the same work. A cloud vCPU can be either, depending
  on its neighbours, which is why the host estimates below run from the
  quiet figure to the busy one times 1.5.
- **One vCPU does not reliably meet 10 minutes.** Quiet, at turbo clock,
  it reads a typical page in about 7 minutes and the longest in 11; busy,
  the shortest page of the set took 638 s.
- `surya-ocr` gives a request 600 s by default
  (`SURYA_INFERENCE_TIMEOUT_SECONDS`) and then retries or falls back to
  reading block by block; at 1 or 2 threads a long page would hit that, so
  #564 has to raise it or call the server itself.

## 2. Does Surya fit beside Keton on each free host

The hosts are those of `docs/KETON_HOSTING_FIT.md` (#537), whose figures
for Keton are used unchanged: about 1.1 GiB resident and 1.8 GiB committed
at peak. Surya adds, measured in section 1, about **1.66 GiB resident at
peak (1.47 GiB committed)** in its own `llama-server` process, and to the
image **836 MB of weights** (Q8_0 628,680,096 B and projector
207,345,920 B, which barely compress) and the **65 MB** CPU build of
llama.cpp (`docs/OCR_RESEARCH.md`); `surya-ocr`'s Python client would add
0.16 GB if #564 uses it instead of calling the server itself. Together:
**about 2.8 GiB resident, so a 4 GiB instance**, and an image of about
1.8 GiB uncompressed in place of 0.9 GiB (estimate: the sum of the parts).

"Survives" answers the issue's question: does a job that runs for minutes
keep the CPU after the HTTP response has been sent?

| Host | Fits beside Keton (RAM, image) | A minutes-long job after the response | Source (cited) |
|---|---|---|---|
| **Google Cloud Run, service, request-based billing** (the default) | RAM: needs the 4 GiB setting, which 1 vCPU allows ("Up to 4 GiB"); the 2 GiB setting of #537 does not hold both. Image: "No direct limit on container image size" (#537's row) | **No.** "CPU is only allocated during request processing"; after the response "the instance's access to CPU will be disabled or severely limited", and a later request "resumes any suspended background activity". A reading started after the response would stall until the next request, or die when the idle instance is stopped | [billing settings](https://docs.cloud.google.com/run/docs/configuring/billing-settings), [tips](https://docs.cloud.google.com/run/docs/tips/general), [CPU](https://docs.cloud.google.com/run/docs/configuring/services/cpu) |
| **Cloud Run, service, a request held open** | as above | **Yes, while the request lasts**: the reading runs inside a request (the app's own, or one a queue such as Cloud Tasks delivers, which "supports running times up to 30 minutes"). Request timeout default 300 s, up to 3,600 s. Billed as request time | [billing settings](https://docs.cloud.google.com/run/docs/configuring/billing-settings), [request timeout](https://docs.cloud.google.com/run/docs/configuring/request-timeout) |
| **Cloud Run, service, instance-based billing** | as above | **Only for short work.** CPU is allocated "for the entire container instance lifecycle", "letting you execute short-lived background tasks", but scaling to zero looks at requests only: an instance with no request is kept "at most 15 minutes" and "can be shut down at any time" with 10 s of notice (SIGTERM). The whole instance lifetime is billed | [billing settings](https://docs.cloud.google.com/run/docs/configuring/billing-settings), [container contract](https://docs.cloud.google.com/run/docs/container-contract) |
| **Cloud Run job** | Its own container, so Keton's service stays at 2 GiB; Surya alone peaks at 1.66 GiB, so a 2 GiB task (tight) or 4 GiB | **Yes.** A job "only runs its tasks and exits when finished"; a task runs 10 minutes by default and "up to 168 hours (7 days)"; a failed task is retried 3 times by default. Billed for the instance's lifetime, 1 minute at least | [create jobs](https://docs.cloud.google.com/run/docs/create-jobs), [task timeout](https://docs.cloud.google.com/run/docs/configuring/task-timeout), [pricing](https://cloud.google.com/run/pricing) |
| **Oracle Cloud Always Free, Ampere A1 VM** | **Yes**: 2 OCPU and 12 GB ("the first 1,500 OCPU hours and 9,000 GB hours per month ... equivalent to 2 OCPUs and 12 GB of memory"), 200 GB of block storage. arm64: llama.cpp builds for it; no arm64 core has run Surya here | **Yes.** A VM: a process runs as long as it likes; the page names no limit. The one rule is the idle reclaim (CPU 95th percentile under 20%, network under 20%, memory under 20% over 7 days), which a busy reader works against, not for | [Always Free resources](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm) |
| Hugging Face Spaces, CPU Basic | RAM yes (2 vCPU, 16 GB), but **not free**: "Gradio and Docker Spaces run on compute and require a paid plan to create" | Not while it sleeps: "On free hardware, your Space will 'go to sleep' and stop executing after a period of time if unused" | [Spaces overview](https://huggingface.co/docs/hub/spaces-overview) |
| Hugging Face Spaces, ZeroGPU | Not a host for the backend (Gradio SDK only). See section 3: a possible free GPU for the reader alone | A call holds a GPU for 60 s by default, longer on request | [ZeroGPU](https://huggingface.co/docs/hub/spaces-zerogpu) |
| Fly.io, free allowance | **No**: shared-cpu-1x has at most 2 GB, under the 2.8 GiB; and the shared CPU falls to 6.25% of a core after its burst (#537's row) | A Machine keeps running if autostop is off, but at 6.25% of a core a page would take hours (estimate: section 1's 1-thread time times 16) | [autostop](https://docs.fly.io/launch/autostop-autostart), #537's sources |
| Render, free web service | **No**: 512 MB, 0.1 CPU | No: spun down after "15 minutes without receiving any inbound traffic", and "Render might restart a Free web service at any time"; free instances exist only for web services, not background workers | [free](https://render.com/docs/free) |
| Koyeb, free instance | **No**: 512 MB, 0.1 vCPU | No: scales to zero after 1 hour without traffic; free instances "can't run Worker Services" | [instances](https://www.koyeb.com/docs/reference/instances) |
| Google Compute Engine e2-micro | **No**: 1 GB (#537's row) | Yes in principle (a VM), but it does not hold Keton, let alone both | #537's source |

**Two hosts can hold Surya beside Keton: Cloud Run (as a job, or inside a
held request, at 4 GiB or in its own 2 GiB container) and the Oracle A1
VM.** They are the same two that fit Keton.

### What Cloud Run's free tier covers

Cited from the [pricing page](https://cloud.google.com/run/pricing): each
month, per billing account, 180,000 vCPU-seconds and 360,000 GiB-seconds
for request-based services, 240,000 and 450,000 for instance-based services
and for jobs; me-west1 (Tel Aviv) is Tier 1; "the free tier is applied as a
spending based discount using Tier 1 pricing". Tier 1 prices: request-based
$0.000024 a vCPU-second and $0.0000025 a GiB-second; instance-based and jobs
$0.000018 and $0.000002.

**These are one allowance, not three** (an inference from the page's own
numbers, not a sentence on it): 180,000 x $0.000024 and 240,000 x $0.000018
are both **$4.32**, and 360,000 x $0.0000025 and 450,000 x $0.000002 are
both **$0.90**. So a month's free use is $4.32 of CPU and $0.90 of memory
across the service and any job together, and every page Surya reads is paid
from the allowance Keton's requests live on.

**What a page would cost there (estimate).** A Cloud Run vCPU is taken as
anything from section 1's quiet rows to its busy rows 1.5 times slower
(the upper end is a guess, in line with #532's "1.5 to 2 times slower than the laptop"
for Keton). For the median page, as a job (the job price; memory 2 GiB,
4 GiB at 8 vCPU, adds 4 to 8% and is left out):

| Job size | Median page, estimate | vCPU-seconds a page | Pages a month the whole $4.32 buys | Pages a day |
|---|---|---|---|---|
| 1 vCPU | 7.1 to 20 min | 425 to 1,180 | 205 to 565 | 7 to 19 |
| 2 vCPU | 4.4 to 11.5 min | 530 to 1,380 | 175 to 450 | 6 to 15 |
| 4 vCPU | 3.8 to 7 min | 900 to 1,700 | 140 to 265 | 5 to 9 |
| 8 vCPU | 3.7 to 5.6 min (busy rows only) | 1,800 to 2,700 | 90 to 135 | 3 to 4 |

Those page counts are the ceiling **if Keton used nothing**. One page read
by Surya at 4 vCPU costs $0.016 to $0.031 of the allowance, as much as
about 30 to 150 classified menus (estimate: a 60-dish menu at 9 to 20 s of
one vCPU, $0.0002 to $0.0005 at the request price). Past the allowance the
card on the billing account is charged; Cloud Run has no setting that
stops at the free tier. A job also adds its own start (the container, then
1 to 3 s to load the weights; the start itself was not measured) and is
billed for a minute at least.

## 3. The places compared

"Typical page" is the median page of section 1 (1,292 output tokens);
"longest" its longest (4,161). Every time in this table is an **estimate**
except the GPU desktop's, which is the bake-off's measurement. "Until the
better reading" counts from the moment the first (Tesseract) reading is
shown.

| Place | Typical page | Longest page | Pages a day, free | Until the user sees the better reading | When it is off or used up | Standing |
|---|---|---|---|---|---|---|
| **Cloud Run job, 4 vCPU** (the free host's own CPU, if the backend is on Cloud Run) | 3.8 to 7 min | 8.7 to 13.5 min | **5 to 9 at most**, out of the one allowance Keton also lives on | The page time plus the job's start (not measured). Pages of one scan can run as parallel tasks, each paid for | It is never off: it starts on demand. When the month's allowance is spent it does not stop, it bills | Meets 10 minutes for a typical page, not for a long one; not 5; a trickle |
| **Oracle A1 VM, 2 OCPU** (the free host's own CPU, if the backend is there) | 6.5 to 13 min | 11 to 23 min | 110 to 215, one page at a time, nothing to spend | The page time plus the queue: pages wait in line, so the fifth page of a scan arrives after five page times. Keton shares the two cores while it reads | Always on. Oracle may reclaim an idle VM; a reclaimed or stopped VM takes the whole backend with it | On the 10-minute line, unmeasured: no arm64 core has run Surya |
| **Scheduled CI runner** (GitHub-hosted, 4 vCPU, 16 GB, public repository) | 5 to 14 min: the page as on 4 vCPU, up to 5 min until the next scheduled run, 1 to 2 min to fetch the weights and start | 10 to 20 min | Hundreds: "free and unlimited on public repositories", 6 h a job, 20 jobs at once | As left; later when GitHub is busy (a schedule "can be delayed" and "some queued jobs may be dropped") | Scheduled workflows are "automatically disabled when no repository activity has occurred in 60 days" | **Ruled out by GitHub's terms** (below) |
| Owner's GPU desktop, pulling jobs | 9 s (**measured**, RTX 2080 SUPER, the bake-off's mean) | up to 64 s (measured, #505) | About 9,600 while it is on | Seconds while it is on | Nothing arrives until it is switched on | **Ruled out by the owner on 2026-12-07.** Context only |
| **The phone itself** (section 4) | 3 to 8 min at full load, app in front | 5.5 to 14 min | A few, by heat and battery | The page time, on that phone only | No reading on the web build, on a phone with too little memory, or once the app leaves the screen | Not a candidate now |

How the estimates are made: Cloud Run and the runner from the 4-thread
rows, from the quiet run as it is to the fastest busy run times 1.5; the A1 VM from the quiet 2-thread run
times 1.5 to 3 (a Neoverse N1 core against this desktop's, with 128-bit
vectors against 256-bit: a guess, not a benchmark); the phone in section
4. Section 9 redoes these estimates with the runs of 2026-12-16.

**Why the CI runner is out.** GitHub's terms for Actions list what it may
not be used for, including "any activity that places a burden on our
servers, where that burden is disproportionate to the benefits provided to
users" with "as part of a serverless application" as its example, and, on
GitHub-hosted runners, "any other activity unrelated to the production,
testing, deployment, or publication of the software project associated
with the repository" ([terms](https://docs.github.com/en/site-policy/github-terms/github-terms-for-additional-products-and-features),
quoted in pieces: the page was read through a summariser). Reading users'
menu photos for a running app is that. It would also send users' photos
through the build machines of a public repository. The runner's limits are
from [runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners),
[limits](https://docs.github.com/en/actions/reference/limits) and
[events](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows).

**A free hosted GPU exists, unverified: Hugging Face ZeroGPU.** A free
personal account "in good standing" can host up to 2 ZeroGPU Spaces, which
borrow half an NVIDIA RTX Pro 6000 (48 GB) for the length of a call, with a
daily quota of **5 GPU-minutes** for a free account (2 unauthenticated, 40
with PRO) ([ZeroGPU](https://huggingface.co/docs/hub/spaces-zerogpu)). At
the 2080 SUPER's 9 s a page that is about 33 pages a day, each arriving in
seconds (estimate). It is the only free hosted place that could meet a
2-minute limit. Nothing about it is proven: ZeroGPU Spaces are "exclusively
compatible with the Gradio SDK" and built for PyTorch, while Surya runs
under llama.cpp or vLLM; a Space sleeps when unused; whose quota a call
from KetoClub's backend spends, and whether the terms allow a Space as an
app's back end, were not read; and every photo would pass through Hugging
Face. It is a lead for a spike, not a recommendation.

## 4. On the phone

The owner asked on 2026-12-07: "Will Surya run on phone? If not we might
want to change it." **No phone has run it.** What follows is what the
documentation says and what section 1's numbers imply.

### Can it run at all: yes on paper, on a recent phone

| Question | Answer | Kind |
|---|---|---|
| Is there a runtime? | llama.cpp documents Android (cross-compiling with the NDK to "a portable Android `arm64-v8a` build", an Android Studio example app, Termux) and Apple ("a precompiled version of the library for iOS, visionOS, tvOS, and macOS", an XCFramework) | cited: [android](https://github.com/ggml-org/llama.cpp/blob/master/docs/android.md), [xcframework](https://github.com/ggml-org/llama.cpp/blob/master/docs/xcframework.md) |
| Does that runtime read images? | Image input is a separate library ("llama.cpp supports multimodal input via `libmtmd`"). Neither mobile page mentions it, so whether the prebuilt framework or the example app carries it is not stated: plan on building it | cited: [multimodal](https://github.com/ggml-org/llama.cpp/blob/master/docs/multimodal.md) |
| Is the model in a format a phone can load? | Yes: the same two GGUF files. Surya's own card names llama.cpp on "Apple Silicon and CPU" and says nothing about phones | cited: [model card](https://huggingface.co/datalab-to/surya-ocr-2.5-gguf) |
| Would KetoClub's app take it? | Not as it is: a native plugin for two platforms around llama.cpp and `libmtmd`, behind the app's service rules, with nothing on the web build. None was looked for or built | this author's reading of the code base |
| App size | **836 MB** of weights that barely compress, against 111 MB for the uint8 Keton that `docs/KETON_ON_PHONE.md` already called "the cost". Too big for Google Play's base module (500 MB of compressed download), so an asset pack (1.5 GB each) or a download after install; the App Store's ceiling is 4 GB. Datalab publishes only the bf16 and Q8_0 files; a smaller quantisation would have to be made and scored | measured size; cited: [Play](https://support.google.com/googleplay/android-developer/answer/9859372), [App Store](https://developer.apple.com/help/app-store-connect/reference/maximum-build-file-sizes), model card |
| RAM | **About 1.7 GiB at peak** for the reader (1.06 GiB once loaded), beside the app. A mid-range Android phone has 6 to 8 GB and recent iPhones 4 to 8 GB (`docs/KETON_ON_PHONE.md`'s figures, not re-checked). iOS ends an app that passes a per-app limit Apple does not publish, so a 4 GB iPhone is doubtful and 6 GB or more plausible | measured on the desktop; the phone side is an estimate |

### What a page would take on a phone core (estimate)

Scaled from section 1's quiet 2-thread run with the per-core factors of
`docs/KETON_ON_PHONE.md` section 3, which are themselves estimates:

| Phone class | Threads | Factor on the desktop | Typical page | Longest page |
|---|---|---|---|---|
| iPhone (A15 to A17 Pro), 2 performance cores | 2 | 0.7 to 1.5 times the quiet 2-thread time | 3 to 7 min | 5.5 to 11.5 min |
| Mid-range Android (Snapdragon 7-series), 4 big cores | 4 | each core 1.5 to 3 times slower; 4 threads 1.7 times as fast as 2 (section 1) | 4 to 8 min | 7 to 13.5 min |

Three things make the real figure worse and none is in the table: minutes
of full load on every big core heat a phone until it slows itself; the app
has to stay on screen for the whole reading (iOS suspends an app soon
after it leaves the front, Android needs a foreground service to keep
going: this author's knowledge, not re-read); and each page is a visible
slice of battery (roughly 3 to 5 W for those minutes: a guess). A phone's
graphics processor might do far better, as an M4 Max does on Surya's own
card (0.198 pages a second at 96 DPI through Metal, cited), but no phone
figure exists and none is estimated here.

### Is the phone a fourth candidate: no, not now

It could be made to run on recent phones with 6 GB or more. It is not a
candidate because of what it costs to get there: an 836 MB download, about
1.7 GiB of memory, 3 to 8 minutes of full load a page with the app held
open, a native plugin nobody has built, nothing on the web build, and not
one measurement on a device. Against the limits it is no better than a
free host: it might pass 10 minutes, it does not pass 5 or 2.

### What an on-phone reader would have to be instead

- **Tens of megabytes**, not hundreds: Keton's 111 MB is already the
  largest thing the app would carry.
- **A few hundred megabytes of memory** and **seconds a page** on 2 to 4
  phone cores, so the reading finishes while the user is still looking.
- **Hebrew and English**, under a licence that allows shipping inside an
  app, on one runtime for Android and iOS (ONNX Runtime, which #508
  already examined for Keton, is the natural one).
- **Better than what the server gives for nothing**: 46% Keton agreement
  on the owner's photos and 22% on her phone photos (Tesseract
  `tessdata_best` with the row repair, section 5).

No reader in the bake-off is that. The smallest model that beat Tesseract
is HunyuanOCR at 1.3 GB, and Surya is 0.8 GB. What does fit a phone today
is the classic kind: Tesseract itself (5 to 19 MB of Hebrew and English
models), which would give the server's reading with no upload and nothing
better; or the phone's built-in text recognition, where Google's ML Kit
does not list Hebrew ([languages](https://developers.google.com/ml-kit/vision/text-recognition/v2/languages),
cited) and Apple's list could not be confirmed from its documentation (it
is returned by the device at run time). A small detector with a Hebrew
line recogniser, a few tens of megabytes, is the shape that would qualify;
none was in the bake-off, so it would be a new evaluation, not a change of
setting.

## 5. If not Surya: the other readers on a free CPU host

The owner, on 2026-12-07: "If surya takes 10 minutes we might want to use a
different one." So the question is whether any other reader of
`docs/OCR_PHOTO_BAKEOFF.md` (#572) is much faster on a CPU at an
acceptable score. Its scores are copied from that document (Keton
agreement on the owner's 23 photos, on her 6 phone photos, and on #505's
14 units); the CPU times are its estimates, except HunyuanOCR's, which was
**measured** for this issue.

| Reader | Owner photos | Phone | #505 | CPU time a page | RAM | Weights | Licence |
|---|---|---|---|---|---|---|---|
| Surya 2.5, scaled up | **64%** | 47% | 68% | 191 s at 4 threads, 321 s at 2, 638 s at 1 (measured, short page; section 1) | 1.7 GiB | 0.8 GB | Datalab OpenRAIL-M ($5M cap) |
| Chandra OCR 2, own prompt | 66% | 45% | 54% | about 400 s on 8 threads (bake-off) | 5 to 8 GB | 4.7 GB | Datalab OpenRAIL-M ($2M cap) |
| Qwen3.5-9B, JSON | 61% | 50% | 52% | about 500 s on 8 threads (bake-off) | about 8 GB | 6.6 GB | Apache-2.0 |
| HunyuanOCR, own prompt, penalty 1.1 | 48% | 37% | 55% | see below | 2.3 GiB | 1.3 GB | Tencent; excludes the EU, the UK and South Korea |
| **Tesseract best, with the price rows** | **46%** | 22% | 62% | **4.0 s** on one core (bake-off); median 12.4 s over 12 public units (3 of them made phone-like) on this busy machine (measured) | small, not measured | 19 MB | Apache-2.0 |
| Served today (D33, Tesseract fast with rows) | 41% | 16% | 70% | 2.8 s (bake-off); median 7.4 s here, busy (measured) | small, not measured | 5 MB | Apache-2.0 |

**HunyuanOCR, measured.** The smallest model reader (1.3 GB), so the one
that might have been fast. Same page (`he_emek_photo`), the bake-off's
setting (fitted to 1,600 px: 1,968 image tokens, its own OCR prompt,
greedy), `llama-server` CPU build at high priority, the writing cut at 300
tokens; the machine was less loaded than for Surya's runs (1.2 to 4.1 other
logical processors busy):

| Threads | Image, s | Tokens written a second | Peak RAM (resident) | Typical page of 1,292 tokens, **estimate** |
|---|---|---|---|---|
| 1 | 362 | 6.2 | 2,295 MiB | about 570 s (9.5 min) |
| 2 | 195 | 13.6 | 2,294 MiB | about 290 s (4.8 min) |
| 4 | 93 | 17.1 | 2,295 MiB | about 170 s (2.8 min) |

Its image costs what Surya's does on a quiet machine (Surya: 310 s at 1
thread, 180 s at 2, 96 s at 4) although it is half as many tokens: the
model behind them is larger. A typical page comes out about the same as
Surya's quiet estimates (425, 265 and 225 s), slower at 1 thread and a
little faster at 4. So on a CPU it is no faster than Surya, for 16 points
less than Surya and 2 more than Tesseract best, under a licence with
regional exclusions. It is not the answer. (The typical-page column borrows Surya's median length; its
own output is plain text and may be shorter.)

**What follows.** Every model reader that beats Tesseract takes minutes a
page on any free CPU; the ones that score like Surya are slower and do not
fit a free host's memory. The only reader that takes seconds is Tesseract.
Within it, `tessdata_best` with the price-row repair is 5 points above the
served reader on the owner's photos and 6 on her phone photos, for about
1.5 times the time, and it is a change of model files
(`TESSDATA_DIR` pointing at `tessdata_best`), not of code. It loses 8
points on #505, all of them on PDF pages that the text layer reads first
anyway. That is the recommended alternative if Surya is not run.

## 6. Recommendation

**No free place is shown to meet the limit, so Surya stays off behind its
setting** (`SCAN_PHOTO_READER=tesseract`, the default of D36).

The limit that decides it is **10 minutes a page for the better reading**,
on every page, not only a typical one:

- **On Cloud Run** (the host #537 leans towards) a 4 vCPU job reads a
  typical page in 3.8 to 7 minutes but a long one in 8.7 to 13.5, and,
  more to the point, the month's free allowance covers **5 to 9 pages a
  day** even if Keton used none of it, after which the billing account is
  charged with nothing to stop it. That breaks the zero-cost rule unless
  the backend counts pages and stops itself, and 5 to 9 pages a day is not
  a feature. A request-based service, #537's default, gives no CPU to a
  reading after the response, so the background lane of D36 would not run
  there at all.
- **On an Oracle A1 VM** (2 OCPU, always on, nothing to spend) the
  estimate is 6.5 to 13 minutes a typical page and 11 to 23 for a long
  one, pages of one scan waiting in line behind each other. It is the
  only free place with room for real use (110 to 215 pages a day), but
  the estimate straddles the limit and rests on a guess about arm64 cores.
- **GitHub's runners** are ruled out by GitHub's terms, **the owner's GPU
  desktop** by the owner, **the phone** by its size, memory and minutes of
  full load (section 4), and every other free host by its memory.

**Meanwhile:** point the instant reader at `tessdata_best` (section 5): 46%
against 41% on the owner's photos, at seconds a page, for nothing.
*(Done on 2026-12-16, #571: `tessdata_best` is the server's default and the
image's only model set, `architecture.md` D36. Inside the served reader it
measured 43.5% against 41.3%; the 46% is the research reader's, with the
price-row repair the served reader does not have, `docs/OCR_RESEARCH.md`.)*

**What would change this.** One Surya page timed on a real Oracle A1 VM
(the tool in "Reproduce" runs on Linux and arm64 as it is). If a long
page there comes in under 10 minutes, run Surya there as a worker that
pulls queued pages from the backend wherever the backend is hosted; that
needs an Oracle account and a card for sign-up, which is the owner's step.
If the owner relaxes the limit to "a typical page within 10 minutes", the
same A1 VM becomes the recommendation without further work, and Cloud Run
does not, because of the allowance.

## 7. Measured again on 2026-12-16: three pages, 2 and 4 threads, three runs each

Section 1 read one page in full at every thread count, once to three times
each, and a second page once. This re-run reads three pages at the two
thread counts that stand in for the small hosts (2 for an Oracle A1 VM's 2
OCPUs, 4 for a 4 vCPU Cloud Run job), three times each, and gives the
median and the spread. It is still a stand-in on a desktop, not a host.

**Set-up.** The machine of section 1 (Intel Core i7-10700, 8 cores and 16
logical processors, 64 GB, Windows 11). Everything installed afresh in a
scratch folder outside the repository: `surya-ocr` 0.24.0 in its own venv
(Pillow 13.0.0, pypdfium2 5.15.2; 0.24.1 is out since 2026-12-04, but the
epic pins 0.24.0); llama.cpp b12931's CPU build downloaded again from its
GitHub release (`llama-b12931-bin-win-cpu-x64.zip`, sha256
`721df5b2…7d17a1678e`, the same file as section 1's); and Surya 2.5's
Q8_0 GGUF and projector downloaded again from `datalab-to/surya-ocr-2.5-gguf`,
whose sha256 digests match those in `docs/SURYA_LICENCE.md` section 1. The
tool, request and server settings are section 1's
(`backend/tools/surya_cpu_bench.py`, `surya-up`'s full-page request,
temperature 0, a 12,288-token cap, a 16,384-token context, one slot, a cold
start and no prompt cache on every run), at high priority, with no quiet
gate. The runs were interleaved (every page at both thread counts once,
then again), so a busy spell falls on every page rather than on one.

**The pages.** Three public units of #505, all Hebrew, none of them the
owner's:

| Page | What it is | Source | Scaled up to | Image tokens | Output tokens |
|---|---|---|---|---|---|
| `he_emek_photo` | A phone photo of a fast-food stand's price board (section 1's page) | Wikimedia Commons, CC BY-SA 4.0 | 2,156 x 2,884 | 4,130 | 417 to 509: a short page |
| `he_dok_photo` | A phone photo of a restaurant menu | Wikimedia Commons, CC BY 4.0 | 2,156 x 2,884 | 4,130 | 2,298: a long page |
| `SYNTH_he_dairy_p1_phone` | A synthetic phone picture of a public restaurant PDF page (warp, rotation, uneven light, blur, JPEG q70; `ml/eval_505/SOURCES.md`) | rest.co.il PDF, made phone-like by #505 | 2,156 x 2,912 | 4,130 | 2,522: a long page |

The twelve public units of #505 ran from 498 to 4,161 output tokens, median
1,292 (section 1), so these are one short page and two long ones, between
the median and the longest.

**How busy the machine was: it varied from quiet to full.** Other agents ran
builds and tests on the same machine throughout. The tool measured 1.3 to 12.4
other logical processors busy with other work while a page was read (median
2.9): 10 of the 17 runs had fewer than 4 busy, 4 had 8 or more,
and before some runs all 16 were busy. The runner was stopped from outside
at 11:04 UTC (the session was paused), losing the one run in flight; the
missing runs were made from 14:04 UTC. Every row below shows the load its
runs met, and the spread in each row is mostly that load, not the page.

### Every page (measured)

Seconds a page is the request's wall time; memory is the `llama-server`
process alone (Windows' peak working set). Ranges are the lowest and
highest of the runs.

| Page | Threads | Runs | Seconds a page, median (range) | Image, s, median (range) | Output tokens | Tokens written a second, median (range) | Peak RAM, MiB | Other logical processors busy, median (range) |
|---|---|---|---|---|---|---|---|---|
| `he_emek_photo` | 2 | 3 | **199** (197 to 233) | 172 (168 to 207) | 417 | 15.7 (15.1 to 16.3) | 1,658 to 1,659 | 2.8 (2.4 to 5.9) |
| `he_emek_photo` | 4 | 3 | **123** (119 to 139) | 94 (90 to 98) | 509 | 17.8 (12.6 to 18.1) | 1,657 to 1,659 | 2.0 (1.3 to 4.2) |
| `he_dok_photo` | 2 | 3 | **531** (347 to 539) | 232 (159 to 259) | 2,298 | 8.3 (7.7 to 12.3) | 1,691 | 10.3 (2.9 to 10.7) |
| `he_dok_photo` | 4 | 3 | **241** (228 to 432) | 104 (92 to 166) | 2,298 | 16.9 (8.7 to 17.0) | 1,691 | 2.9 (1.6 to 12.4) |
| `SYNTH_he_dairy_p1_phone` | 2 | 3 | **350** (342 to 599) | 171 (161 to 269) | 2,522 | 13.4 (7.7 to 14.8) | 1,664 to 1,665 | 2.5 (1.9 to 11.4) |
| `SYNTH_he_dairy_p1_phone` | 4 | 2 | **287** (254 to 320) | 127 (104 to 150) | 2,522 | 15.9 (14.9 to 16.9) | 1,664 to 1,665 | 4.5 (2.5 to 6.6) |

### By thread count, all pages together (measured)

| Threads | Runs | Image, s, median (range) | Tokens written a second, median (range) | Peak RAM, MiB (range) | Load, s | Cores it got, median | Other busy, median (range) |
|---|---|---|---|---|---|---|---|
| 2 | 9 | 172 (159 to 269) | 13.4 (7.7 to 16.3) | 1,658 to 1,691 | 1.1 to 1.6 | 1.85 | 2.9 (1.9 to 11.4) |
| 4 | 8 | 101 (90 to 166) | 16.9 (8.7 to 18.1) | 1,657 to 1,691 | 1.1 to 1.6 | 3.37 | 2.7 (1.3 to 12.4) |

The 4-thread row has eight runs, not nine: the third 4-thread run of the
dairy page was not started, because the owner's decision of the same day
(section 9) ended the measurement.

### What the runs say

- **Section 1's 2-thread figures and its memory figure hold.** Section 1's
  page took 197 to 199 s at 2 threads on a quiet machine (section 1: 208 s).
  Section 1's arithmetic (image seconds plus output tokens over tokens a
  second, here from this re-run's medians) comes within 15% of every run
  that had fewer than 4 other logical processors busy.
- **Section 1's quiet 4-thread run was slow.** Its 149 s was joined by other
  work halfway; quiet, the same page took 119 to 123 s here. So a quiet
  4-thread page is about a fifth faster than section 1 estimated: a typical
  page (1,292 tokens) 161 to 177 s (2.7 to 2.9 min) instead of 225 s, and the
  longest (4,161) 320 to 346 s (5.3 to 5.8 min) instead of 520 s
  (estimates).
- **Load nearly doubles a long page.** On the same page and thread count,
  the runs with 10 or more other logical processors busy took 1.5 to 1.8
  times as long as the quiet ones: `he_dok_photo` at 2 threads 347 s quiet
  against 531 and 539 s busy, the dairy page at 2 threads 342 and 350 s
  against 599 s, `he_dok_photo` at 4 threads 228 and 241 s against 432 s.
  Most of the loss is in the writing, which fell from 12 to 17 tokens a
  second to 7.7 to 8.7. With the busy run's speeds, the longest page would
  take 644 s (10.7 min) at 4 threads and 812 s (13.5 min) at 2, on this
  desktop (estimates). A shared cloud vCPU sits somewhere on that range.
- **Long pages decide the 10-minute limit.** Two of the three pages are
  long (2,298 and 2,522 tokens). At 2 threads they took 5.7 to 5.8 minutes
  quiet and 8.9 to 10.0 minutes busy, on desktop cores at turbo clock,
  before any slower host core is counted.
- **Memory: 1,657 to 1,691 MiB at peak** (1,458 to 1,491 MiB committed,
  1,056 to 1,057 MiB once loaded), whatever the thread count; a long page
  peaks about 30 MiB above a short one. Loading took 1.1 to 1.6 s with the
  weights already in the file cache. "About 1.7 GiB" stands.

## 8. The hosts read again on 2026-12-16, and how a minutes-long job stays alive

Every page below was read on 2026-12-16. What changed since section 2:

- **The backend's host is chosen.** The owner decided on 2026-12-13 that
  hosting starts on Google Cloud Run and Firestore in Tel Aviv
  (`docs/BUSINESS_PLAN.md` section 10), and `docs/DEPLOY_CLOUD_RUN.md` sets
  the service to 1 vCPU, 2 GiB, request-based billing and at most one
  instance. That service cannot hold Surya: Keton peaks at about 1.1 GiB
  resident and Surya at 1.66 GiB, over the 2 GiB, and request-based billing
  gives no CPU after the response (below). Surya on Cloud Run would be a
  second resource beside the service, paid from the same allowance.
- **Cloud Run has two new resources.** *Worker pools*, "a Cloud Run resource
  specifically designed for performing continuous background work", have no
  URL and "do not support autoscaling": the number of instances is set by
  hand ([worker pools](https://docs.cloud.google.com/run/docs/deploy-worker-pools)).
  *Delayed jobs* (Preview) are jobs Google starts "in a low utilization
  window, in exchange for a lower price": "The provisioning of a delayed job
  execution is potentially up to 12 hours"
  ([delayed jobs](https://docs.cloud.google.com/run/docs/delayed-jobs)), so
  they cannot meet a 10-minute limit.
- **The free tier now lists worker pools, and it is still one allowance.**
  The [pricing page](https://cloud.google.com/run/pricing) gives worker
  pools their own line, "First 384,204 vCPU-seconds free per month" and
  "First 728,744 GiB-seconds free per month", at $0.000011244 a
  vCPU-second and $0.000001235 a GiB-second. 384,204 x $0.000011244 is
  $4.32 and 728,744 x $0.000001235 is $0.90: the same $4.32 of CPU and
  $0.90 of memory as every other line. With "The free tier is applied as a
  spending based discount using Tier 1 pricing", that still reads as one
  dollar allowance shared by the service, jobs and worker pools (an
  inference, as in section 2; no sentence says so). A worker pool's
  vCPU-second is the cheapest, so the same $4.32 buys more reading there,
  but only if the pool is scaled to zero when there is nothing to read. Jobs are still "billed at the Instance-based billing
  rate, for the entire lifetime of any instance started, with a minimum of
  1 minute".
- **Hugging Face CPU Basic is still not free to use as a host.** "The
  default CPU Basic hardware has no hourly cost, but creating a Space that
  runs on compute (Gradio or Docker) requires a paid plan, while Static
  Spaces are free for everyone"
  ([Spaces overview](https://huggingface.co/docs/hub/spaces-overview)); the
  plan is PRO at "$9 /month" ([pricing](https://huggingface.co/pricing)).
  ZeroGPU is unchanged: free accounts "in good standing (verified email,
  account older than 30 days) can host up to 2 ZeroGPU Spaces", 5 GPU
  minutes a day, "exclusively compatible with the Gradio SDK"
  ([ZeroGPU](https://huggingface.co/docs/hub/spaces-zerogpu)).
- **Oracle and GitHub are unchanged.** Oracle's A1 allowance is still "the
  first 1,500 OCPU hours and 9,000 GB hours per month ... equivalent to 2
  OCPUs and 12 GB of memory", in the home region only, with the same idle
  reclaim rule and the warning that "out of host capacity" means "a
  temporary lack of Always Free shapes in your home region"
  ([Always Free](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm)).
  GitHub's terms still exclude "any other activity unrelated to the
  production, testing, deployment, or publication of the software project"
  on its hosted runners and "part of a serverless application" on Actions
  ([terms](https://docs.github.com/en/site-policy/github-terms/github-terms-for-additional-products-and-features));
  the public-repository runner is still 4 CPUs and 16 GB, x64 or arm64, and
  "free and unlimited on public repositories"
  ([runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)).

### How a reading of several minutes stays alive, host by host

"Survives" means the reader keeps its CPU until the page is read, after the
app's own request has been answered.

| Host and pattern | How it is kept alive | Survives a page of 3 to 15 min | Limit that matters | Source |
|---|---|---|---|---|
| Cloud Run service, request-based (the planned setting), thread started after the response | Nothing keeps it: "With request-based billing, CPU is only allocated during request processing" | **No** | The reading stalls until the next request arrives | [billing settings](https://docs.cloud.google.com/run/docs/configuring/billing-settings) |
| Cloud Run service, the reading inside a request a queue sends to it | Cloud Tasks calls the service and holds the request open while the page is read | Yes, up to the queue's deadline | Cloud Tasks: "for all HTTP target task handlers the default timeout is 10 minutes, with a maximum of 30 minutes"; the service's request timeout is "5 minutes (300 seconds)" by default and "can be extended up to 60 minutes (3600 seconds)"; Cloud Tasks' first 1,000,000 operations a month are free. Pub/Sub push is shorter: its acknowledgement deadline is at most 600 s | [Cloud Tasks](https://docs.cloud.google.com/tasks/docs/creating-http-target-tasks), [request timeout](https://docs.cloud.google.com/run/docs/configuring/request-timeout), [Tasks pricing](https://cloud.google.com/tasks/pricing), [Pub/Sub](https://docs.cloud.google.com/pubsub/docs/subscription-properties) |
| Cloud Run service, instance-based billing | CPU "even outside of request processing, letting you execute short-lived background tasks" | Not reliably: "An instance will never stay idle for more than 15 minutes after processing a request", idle instances "can be shut down at any time", with 10 s after SIGTERM | 15 minutes idle at most, and the whole lifetime billed | [billing settings](https://docs.cloud.google.com/run/docs/configuring/billing-settings) |
| **Cloud Run job**, started by the backend for each scan | The job runs its tasks and exits | **Yes** | "By default, each task runs for a maximum of 10 minutes", settable "up to 168 hours (7 days)"; billed for the instance's whole lifetime, 1 minute at least | [task timeout](https://docs.cloud.google.com/run/docs/configuring/task-timeout), [pricing](https://cloud.google.com/run/pricing) |
| Cloud Run worker pool, pulling pages from a queue | An always-running instance with no URL | Yes, while an instance exists | No autoscaling: one instance left at 1 all month is far past the allowance (below), so the backend would have to set the count to 1 when a page waits and to 0 after | [worker pools](https://docs.cloud.google.com/run/docs/deploy-worker-pools) |
| Cloud Run delayed job | Started by Google within 12 hours | Yes, but late | "potentially up to 12 hours" before it starts: out for any limit under 12 hours | [delayed jobs](https://docs.cloud.google.com/run/docs/delayed-jobs) |
| **Oracle A1 VM**, a worker under systemd that pulls pages from the backend | A VM: the process runs until it stops | **Yes** | Only the idle reclaim (below 20% CPU, network and memory over 7 days), which a working reader does not meet; the home region may have no A1 capacity at sign-up | [Always Free](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm) |
| Hugging Face CPU Basic Space | It "will 'go to sleep' and stop executing after a period of time if unused" | Not free: creating one needs PRO | $9 a month | [Spaces overview](https://huggingface.co/docs/hub/spaces-overview) |
| Hugging Face ZeroGPU Space | A GPU is lent for one decorated call: "the default 60-second of GPU runtime", longer by request | A GPU page takes seconds, so yes | 5 GPU minutes a day on a free account; Gradio and PyTorch only, while Surya runs under llama.cpp | [ZeroGPU](https://huggingface.co/docs/hub/spaces-zerogpu) |
| Scheduled GitHub Actions run draining a queue | The job runs until the queue is empty | Yes: "Each job in a workflow can run for up to 6 hours of execution time" | Ruled out by GitHub's terms (above); the schedule runs "once every 5 minutes" at best, "can be delayed", and "some queued jobs may be dropped" | [limits](https://docs.github.com/en/actions/reference/limits), [events](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows) |

## 9. What the re-run changes, and the owner's decision

**The estimates of section 3, redone with section 7's runs.** The same
method: a 4 vCPU Cloud Run task from the quiet 4-thread runs as they are
(their medians: 94 s for the image, 17.0 tokens a second) to the busy run
times 1.5; the Oracle A1 VM from the quiet 2-thread runs (168 s, 14.8 tokens
a second) times 1.5 to 3 (an Ampere core against this desktop's, still a
guess). "Quiet" is fewer than 4 other logical processors busy. Every figure
is an estimate.

| Place | Typical page (1,292 tokens) | Pages of 2,300 to 2,500 tokens | Longest page (4,161 tokens) | Pages a day at no cost |
|---|---|---|---|---|
| Cloud Run job, 4 vCPU | 2.8 to 7.9 min (section 3: 3.8 to 7) | 3.8 to 10.8 min (228 to 254 s measured quiet; 432 s busy, times 1.5) | 5.7 to 16 min (section 3: 8.7 to 13.5) | 4 to 12, if Keton used none of the allowance (below) |
| Cloud Run worker pool, 4 vCPU | as the job | as the job | as the job | 7 to 19, if Keton used none, and only if the backend scales the pool to zero between pages itself |
| Oracle A1 VM, 2 OCPU | 6.4 to 12.8 min (section 3: 6.5 to 13) | 8.6 to 17.5 min (342 to 350 s measured quiet, times 1.5 to 3) | 11.2 to 22.5 min (section 3: 11 to 23) | about 110 to 225, one page at a time |

The page counts for Cloud Run: a typical page at 4 vCPU is 680 to 1,884
vCPU-seconds (170 to 471 s); at the job price ($0.000018) that is $0.012 to
$0.034 a page, so the month's $4.32 buys 127 to 353 pages; at the worker
pool price ($0.000011244), $0.008 to $0.021 a page, 204 to 565 pages.
Memory adds about 5% and is left out.

What changes and what does not:

- **The quiet end of every Cloud Run figure is faster, the busy end
  slower.** The range is wider, not moved: a typical page fits 10 minutes
  on 4 vCPU, and the longest page does not reliably.
- **The A1 VM stays on the 10-minute line for a typical page and past it
  for a long one.** The longest page is over 10 minutes even at the fast
  end of the core factor, and the long pages measured here would take 8.6
  to 17.5 minutes there.
- **Section 6 stands:** no free place is shown to meet 10 minutes a page,
  every page. Cloud Run's free allowance still covers only a few pages a
  day, shared with Keton, and is billed past it.

**Owner decision, 2026-12-16 (relayed to this run by its coordinator):**
"Surya stays off; the photo reader is Tesseract best only; revisit only if
a free host becomes fast enough." So nothing in this document is to be
switched on, and the Surya code stays as built, off behind
`SCAN_PHOTO_READER=tesseract`.

**What would count as "fast enough".** A free host measured, not
estimated, to read the longest page within the limit (10 minutes unless the
owner sets another). The first candidate is still one Surya page timed on
an Oracle A1 VM, which needs an Oracle account (the owner's step). A
fixed-price server, which `docs/BUSINESS_PLAN.md` plans for Keton once its
bill passes about €6 a month, is not free and so is outside the decision;
it would need about 1.7 GiB beside Keton and minutes of its cores a page.

## Least certain

- **Every host figure is an estimate from one desktop.** No host, phone or
  arm64 core has run Surya. The factor from a desktop thread to a cloud
  vCPU (1 to 1.5) and to an Ampere core (1.5 to 3) are guesses.
- **The machine was busy.** Most runs shared it with eleven other agents'
  tests; the high-priority runs got their threads but not their cores to
  themselves, which is the reason they stand in for a vCPU. Quiet runs are
  few (section 1).
- **Two pages, not 14.** The issue asked for the 14 units; at minutes a
  run on a shared machine only `he_emek_photo` (all thread counts) and
  `he_grill_p1` (2 threads) were read in full. Other pages are computed
  from the image time, which is the same for every scaled-up page, and the
  output lengths of #505's GPU run; the one check (`he_grill_p1`) came
  within 3 to 10% of the arithmetic.
- **Memory is Windows'.** Working set and private bytes, not Linux cgroup
  accounting, which is what Cloud Run and a container limit count.
- **The free-tier arithmetic** (that Cloud Run's request and instance
  allowances are one $5.22 discount) is an inference from the pricing
  page's numbers, not a sentence on it.
- **The re-run of section 7 is still one desktop, and it was shared.**
  Three pages, 17 runs (the dairy page twice at 4 threads, not three times);
  10 of the 17 met a nearly quiet machine and 4 a busy one, so a median
  mixes the two. The runner was stopped from outside once and one run was
  lost and repeated. The pages are two real phone photos and one made
  phone-like, none of them the owner's.
- **GitHub's terms** were read through a summariser and quoted in pieces.
- **ZeroGPU** was read about, not tried; whether a llama.cpp reader can run
  in a Gradio Space under its quota is unknown.

## Reproduce

The tool is `backend/tools/surya_cpu_bench.py`, run with the Surya scratch
venv (it needs `surya-ocr`, Pillow and pypdfium2; nothing is imported by the
server). On this machine, from the repository root, in Git Bash:

```sh
T=ml/eval_505/tools
ml/eval_photos/venv-surya/Scripts/python.exe backend/tools/surya_cpu_bench.py \
  --server $T/llama_cpu/llama-server.exe \
  --model $T/surya_gguf/surya-2.5-Q8_0.gguf \
  --mmproj $T/surya_gguf/surya-2.5-mmproj.gguf \
  --units ml/eval_photos/units_505.json --only he_emek_photo \
  --threads 1,2,4,8 --repeats 1 --high-priority --quiet-below 4 \
  --out bench.json --server-log bench_server.log
```

HunyuanOCR the same way, with `--model`/`--mmproj` its Q8_0 files under
`ml/eval_photos/models/hunyuanocr`, `--dpi 200 --ctx 12288 --max-tokens 300`,
`--prompt "Extract all the text in the image, in reading order."` and the
server arguments `--seed 1 -fa on -ctk q8_0 -ctv q8_0 --no-mmproj-offload`
(each as `--server-arg=...`). The output file holds numbers only; keep the
server log off git, it may echo text. On a host, the same command with the
Linux `llama-server` and `--threads` set to the host's vCPUs.

Section 7's re-run used the same tool once per run, interleaved, with a
manifest of the three pages (paths to copies of `he_emek_refaim_stand_photo.jpg`,
`he_dok_photo.jpg` and `SYNTH_he_dairy_p1_phone.jpg` from
`ml/eval_505/inputs`):

```sh
for r in 1 2 3; do for u in he_emek_photo he_dok_photo SYNTH_he_dairy_p1_phone; do
  for t in 2 4; do
    python backend/tools/surya_cpu_bench.py --server llama-server.exe \
      --model surya-2.5-Q8_0.gguf --mmproj surya-2.5-mmproj.gguf \
      --units units.json --only $u --threads $t --repeats 1 --high-priority \
      --port 8562 --out bench.json --server-log server.log
  done
done; done
```
