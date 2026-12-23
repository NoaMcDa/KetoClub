# Keton on a free host: what it needs and which free tiers fit (#537)

Desk research of 2026-12-02. Every host figure below was read that day
from the host's own public page, linked in its row. Nothing was signed up
for, deployed or run on any host. **No host is chosen here.** "Fits" means
the documented free tier meets the figure in question, on paper; it is not
a recommendation.

**What this document does not have.** This machine has no Docker, Podman or
WSL, so no container ran. Every measured answer the issue asks for (task 3,
the repeat in task 4, the measured half of task 5) is **owed**; the
commands a person with Docker would run are in "Owed: the container runs".

All Keton numbers are for the fp32 bundle `keton-0.4`, the only one.

## 1. What Keton needs (task 1)

Sources: #515 (the export) and #532 (`docs/KETON_BUDGET.md`). The #532
machine is one Windows 11 laptop, Intel Core i7-10700 (8 cores, turbo
4.8 GHz), 64 GB, Python 3.12, onnxruntime 1.32.0; called **"#532 laptop"**
below. Latency is Keton's whole CPU path for one menu at the defaults
(`MODEL_THREADS=1`, `MODEL_BATCH_SIZE=1`, `max_length` 1024).

| Requirement | Value | Source and machine |
|---|---|---|
| `model.onnx` | 563,156,934 bytes | #515; card `onnx.bytes`; file read on the #532 laptop |
| Bundle (`model.onnx` + `tokenizer.json` 34,363,442 + `model_card.json` 5,267) | **597,525,643 bytes (570 MiB)**; 526,676,896 bytes gzipped | #515's bundle; sizes read and gzip measured on the #532 laptop, 2026-12-02 |
| Image size, x86_64 | **about 943 MB (900 MiB) uncompressed, 639 MB (609 MiB) gzipped. An estimate**, arithmetic below | this issue, #532 laptop |
| Image size without the bundle | about 346 MB uncompressed, 112 MB gzipped (estimate) | this issue, #532 laptop |
| RSS of one worker, idle with the model loaded | 707 MiB (bench process, after load) | #532, #532 laptop |
| Peak RSS while classifying 150 dishes | 1,066 MiB (bench process); **1,100 MiB resident, 1,774 MiB committed** (the whole server after five 150-dish `/v1/classify`) | #532, #532 laptop (Windows working set and commit; Linux cgroup accounting not measured) |
| Cold start to the first classified menu | bundle load 1.99 s + first request (60 dishes) 6.10 s = **about 8.1 s**, not counting Python start and imports | #532, #532 laptop |
| 60 dishes p50 / p95 | 5.94 / 5.98 s generated; 10.33 / 10.42 s a real Wolt menu | #532, #532 laptop |
| 150 dishes p50 / p95 | 23.72 / 23.78 s generated; 17.76 / 17.83 s a real Wolt menu; 17.2 to 21.3 s over HTTP | #532, #532 laptop |
| Same at 2 threads (for a 2-core host) | 60: 3.51 / 3.55 s; 150: 13.74 / 13.80 s (generated) | #532, #532 laptop |
| Budget set by #532 | 60 dishes p95 12 s, 150 dishes p95 30 s, peak RSS 1.2 GiB | #532 |

**Image size arithmetic (estimate, not a built image).** Measured on the
#532 laptop on 2026-12-02 without building an image:

| Layer | Uncompressed | gzip -6 | How it was measured |
|---|---|---|---|
| `python:3.12-slim`, linux/amd64 | 123,533,312 B | 43,254,974 B | its four layers pulled from Docker Hub and un-gzipped; compressed size from Docker Hub |
| Runtime dependencies (`uv export --no-dev` of `backend/uv.lock`, 40 packages) | 221,491,200 B | 68,456,280 B | `uv pip install --target --python-platform x86_64-manylinux_2_28 --python-version 3.12 --only-binary :all:`, then tar / gzip of the folder |
| `backend/app` | 919,772 B | 241,271 B | `du`, tar / gzip |
| Bundle | 597,534,720 B (tar) | 526,676,896 B | tar / gzip of the folder |
| **Total** | **943,479,004 B (900 MiB)** | **638,629,421 B (609 MiB)** | sum |

The largest dependencies installed: `onnxruntime` 75.7 MB, `numpy` with its
libraries 52.6 MB, `uvloop` 16.4 MB, `sqlalchemy` 13.3 MB, `tokenizers`
11.5 MB, `hf_xet` 11.4 MB (pulled in by `tokenizers` through
`huggingface-hub`, unused at runtime). For linux/arm64 the dependencies are
202.8 MB installed, 63.0 MB gzipped; the arm64 base is 43.5 MB compressed
(uncompressed not measured). The fp32 weights barely compress (gzip saves
6%), so the bundle dominates both figures. A real image adds the `uv` or
`pip` metadata and whatever #540's Dockerfile copies; the figures are a
floor, not a ceiling.

### Image size budget for #540

- With the bundle inside the image: **at most 1,000 MiB uncompressed and
  650 MiB compressed** (the estimate is 900 / 609 MiB).
- Without the bundle (fetched by `tools/fetch_model_bundle.py` or mounted):
  **at most 400 MiB uncompressed and 150 MiB compressed** (estimate 330 /
  107 MiB).

Which of the two #540 builds is not decided here. It matters on Cloud Run:
see the registry row below.

## 2. The fit table (tasks 2 and 4)

All pages read 2026-12-02. "Not stated" means the pages read did not give
the figure. Keton's limiting needs, from section 1: about **1.1 GiB
resident (1.8 GiB committed) at peak, so 2 GiB of RAM**; one process; a
60-dish menu answered within the app's 120 s; an outbound connection to
MongoDB (#535).

### Google Cloud Run (first candidate)

| Column | Cloud Run | Link |
|---|---|---|
| Free tier | Request-based billing: 180,000 vCPU-seconds, 360,000 GiB-seconds and 2 million requests a month. Instance-based billing: 240,000 vCPU-s and 450,000 GiB-s. Applied as a spending discount at Tier 1 prices, per billing account; me-west1 (Tel Aviv) is listed among the Tier 1 regions. 1 GiB of outbound data a month from North America | [pricing](https://cloud.google.com/run/pricing), [free features](https://docs.cloud.google.com/free/docs/free-cloud-features) |
| What the free tier buys at 1 vCPU / 2 GiB | 180,000 vCPU-s = 50 h; 360,000 GiB-s / 2 GiB = 50 h. So **50 hours of billed instance time a month** under request-based billing (startup and request time only) | arithmetic on the row above |
| RAM and CPU per instance | 0.08 to 8 vCPU, 128 MiB to 32 GiB. 1 vCPU allows up to 4 GiB; more than 1 GiB needs at least 1 vCPU; under 1 vCPU the CPU is shared (baseline 6.25% outside the burst budget) and concurrency must be 1. Default 512 MiB | [memory](https://docs.cloud.google.com/run/docs/configuring/services/memory-limits), [CPU](https://docs.cloud.google.com/run/docs/configuring/services/cpu), [quotas](https://docs.cloud.google.com/run/quotas) |
| Image size and build limits | "No direct limit on container image size". Layers over 9.9 GB refused from Docker Hub or a remote repository. Image size "does not affect container startup times" (image streaming) and does not count against memory. Images must include linux/amd64. Artifact Registry free storage **0.5 GB a month**, then $0.000136986 per GiB-hour (about $0.10 per GiB-month). Cloud Build 2,500 build-minutes a month free. Public Docker Hub and GHCR images can be deployed directly | [quotas](https://docs.cloud.google.com/run/quotas), [deploying](https://docs.cloud.google.com/run/docs/deploying), [tips](https://docs.cloud.google.com/run/docs/tips/general), [container contract](https://docs.cloud.google.com/run/docs/container-contract), [Artifact Registry pricing](https://cloud.google.com/artifact-registry/pricing), [free features](https://docs.cloud.google.com/free/docs/free-cloud-features) |
| Persistent disk | **None by default.** The container file system is in memory: writing to it uses the instance's memory and "doesn't persist when the instance stops". An ephemeral disk (1 to 100 GiB, billed) lives only as long as the instance. A Cloud Storage volume persists, but "does not provide concurrency control ... (file locking)" and is "not a fully POSIX-compliant file system" | [container contract](https://docs.cloud.google.com/run/docs/container-contract), [ephemeral disk](https://docs.cloud.google.com/run/docs/configuring/services/ephemeral-disk), [Cloud Storage volumes](https://docs.cloud.google.com/run/docs/configuring/services/cloud-storage-volume-mounts) |
| Scale to zero and wake time | Scales to the minimum instances, zero by default. An idle instance is kept at most 15 minutes. Startup must listen within 4 minutes; startup CPU boost is available. A request waiting for an instance pends up to 3.5 times the average startup time or 10 s, whichever is greater. Wake time itself: not stated | [container contract](https://docs.cloud.google.com/run/docs/container-contract), [tips](https://docs.cloud.google.com/run/docs/tips/general), [quotas](https://docs.cloud.google.com/run/quotas) |
| Request timeout | Default 300 s, up to 3,600 s; the container's startup counts inside it | [request timeout](https://docs.cloud.google.com/run/docs/configuring/request-timeout), [container contract](https://docs.cloud.google.com/run/docs/container-contract) |
| Holding to one instance | `--max-instances=1`; "can be exceeded for a brief period due to circumstances such as traffic spikes" | [max instances](https://docs.cloud.google.com/run/docs/configuring/max-instances) |
| Outbound connections (MongoDB) | Allowed; limits 50,000 open connections, 700 new outbound connections per second and 5,000 per minute per instance. No port restriction stated | [quotas](https://docs.cloud.google.com/run/quotas) |
| Card required | Yes: a billing account; Free Trial signup asks for "a credit card or other payment method" | [free features](https://docs.cloud.google.com/free/docs/free-cloud-features) |
| Commercial use | Not stated | |
| CPU architecture | Linux x86_64 only | [container contract](https://docs.cloud.google.com/run/docs/container-contract) |
| **Fit** | **Fits** at 1 vCPU / 2 GiB on memory (1.1 GiB resident, 1.8 GiB committed against 2 GiB), timeout (300 s default) and cost (50 h a month of request time). **Limiting figures:** (1) the in-memory file system: the SQLite file and anything fetched at startup count against the 2 GiB; a bundle fetched at startup (570 MiB) would leave about 0.3 GiB by the resident figure and none by the committed one, so the bundle belongs in the image or on a read-only volume; (2) a private image with the bundle (609 MiB compressed) is over Artifact Registry's 0.5 GB free storage, about $0.01 a month by the listed price, so a zero-cost build either keeps the bundle out of the image or uses a public registry; (3) no SQLite survives a scale to zero (task 5) | |

### The other candidates

| Column | Hugging Face Spaces | Fly.io | Render | Koyeb | Oracle Cloud Always Free (Ampere A1) | Google Compute Engine e2-micro |
|---|---|---|---|---|---|---|
| Free tier | CPU Basic hardware "FREE", but "Gradio and Docker Spaces run on compute and require a paid plan to create: PRO for personal accounts" (PRO $9 a month) [1][2] | Free plan: $1 one-time credit without a card (7 days); **$5 of usage a month with a card**. Past $5 the organization moves to Pay As You Go and "the whole month's usage is billed ... from the first cent" [3] | Free web service; 750 free instance hours a month per workspace [6] | One Free Instance per organization [8] | 1,500 OCPU-hours and 9,000 GB-hours a month of A1, "equivalent to 2 OCPUs and 12 GB"; 200 GB block storage; 10 TB outbound a month; for the life of the account [10] | One e2-micro a month in us-west1, us-central1 or us-east1; 30 GB-months standard disk [12] |
| RAM and CPU | CPU Basic: 2 vCPU, 16 GB [1] | shared-cpu-1x: up to 2 GB (memory limit is 2 GB per shared CPU). Shared vCPU: baseline 6.25% (5 ms per 80 ms), initial burst balance 5 s, max 500 s. No performance Machines on the Free plan. Prices: shared-cpu-1x 1 GB $6.70 per 30 days, each extra GB $6.00 [3][4][5] | **512 MB**, less than 1 CPU [7] | **512 MB, 0.1 vCPU**, 2 GB SSD [8] | Up to 2 OCPU, 12 GB, arm64; one or two instances [10] | 1 GB; 2 shared vCPU (the shape, not stated on the free page) [12] |
| Image size and build limits | Not stated | Not stated; a stopped Machine's root file system is billed at $0.15 per GB-month [3] | Not stated | Not stated | A VM: limited by the boot volume (47 GB minimum per instance) [10] | A VM: 30 GB disk [12] |
| Persistent disk | Ephemeral; "lost if your Space restarts or is stopped"; Storage Buckets can be mounted as volumes [11] | Volumes up to 5 GB each on the Free plan, $0.15 per GB-month, one volume per Machine, "persist after deploy or restart" [3][5b] | **None**: Free web services "cannot" attach a persistent disk; local SQLite lost on every redeploy, restart or spin-down [6] | None: Free Instances "can't be used with Volumes" [8] | Yes: boot and block volumes [10] | Yes: 30 GB standard disk [12] |
| Scale to zero and wake time | Sleeps "after a period of time if unused" (period not stated) [1] | Autostop to zero; "a cold start takes about 2 seconds or more for common apps", suspend resumes in a few hundred ms [9] | Spins down after 15 minutes without traffic; spin-up "takes about one minute" [6] | Scales to zero after 1 hour without traffic; Deep Sleep cold start 1 to 5 s [8][8b] | Always on; "idle" instances may be reclaimed when, over 7 days, 95th-percentile CPU < 20%, network < 20% and memory < 20% (A1) [10] | Always on |
| Request timeout | Not stated | Not stated | Not stated | Not stated | None (own server) | None (own server) |
| Holding to one instance | Not stated | `fly deploy --ha=false` runs one Machine per app [3] | Free cannot scale beyond one instance [6] | Free Instances "can't have custom Scaling configurations" [8] | One VM | One VM |
| Outbound connections (MongoDB) | **Only ports 80, 443 and 8080**; a MongoDB connection on 27017 would be blocked [1] | No restriction stated | Ports 25, 465, 587 blocked; others allowed [6] | Not stated | Port 25 blocked by default; others not stated [10] | Not stated |
| Card required | Yes, for PRO | Yes for the $5 a month; $1 for 7 days without [3] | Not stated (without a payment method Render suspends rather than bills) [6] | Yes; a $29 pre-authorization hold [8b] | Yes, for verification [13] | Yes, a billing account [12] |
| Commercial use | Not stated | Not stated | Not stated; free is described for hobby projects and previews [6] | Free Instances "should not be used for production applications" [8] | Not stated | Not stated |
| CPU architecture | Not stated | x86_64 (the docs' `uname` output) [4b] | Not stated | Not stated | **arm64** | x86_64 |
| **Fit** | **Does not fit**: a Docker Space needs the PRO plan ($9 a month); also no MongoDB port | **Does not fit on paper, for the cold start.** RAM fits (2 GB). CPU: after a start the burst balance is 5 s, then 6.25% of a core; the bundle load and a first 60-dish menu need about 8 CPU-seconds on the #532 laptop and plausibly 12 to 16 on a shared cloud core, which at 6.25% after the first 5 s comes to about 115 to 180 s, over the 120 s. Cost: always-on 2 GB is about $12.70 per 30 days, so $5 buys about 283 running hours a month before the whole month is billed. Limiting figure: **5 s initial burst, 6.25% baseline** | **Does not fit**: **512 MB** RAM, under the 707 MiB Keton holds idle | **Does not fit**: **512 MB** RAM, 0.1 vCPU | **Fits** on RAM (12 GB), CPU (2 dedicated OCPU), disk and outbound. Risk, not a figure: the idle-reclaim rule; a quiet backend using 1.1 GB of 12 GB is under the 20% memory line | **Does not fit**: **1 GB** RAM, under the 1,100 MiB peak |

Links for the second table, all read 2026-12-02:
[1] https://huggingface.co/docs/hub/spaces-overview ·
[2] https://huggingface.co/pricing ·
[3] https://docs.fly.io/about/pricing and https://docs.fly.io/about/free-plan ·
[4] https://docs.fly.io/machines/guides-examples/machine-sizing ·
[4b] https://docs.fly.io/machines/overview ·
[5] https://docs.fly.io/machines/cpu-performance ·
[5b] https://docs.fly.io/volumes/overview ·
[6] https://render.com/docs/free ·
[7] https://render.com/pricing ·
[8] https://www.koyeb.com/docs/reference/instances ·
[8b] https://www.koyeb.com/docs/run-and-scale/scale-to-zero and https://www.koyeb.com/docs/faqs/pricing ·
[9] https://docs.fly.io/launch/autostop-autostart ·
[10] https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm ·
[11] https://huggingface.co/docs/hub/spaces-storage ·
[12] https://docs.cloud.google.com/free/docs/free-cloud-features ·
[13] https://www.oracle.com/cloud/free/faq/

**On paper, two fit: Google Cloud Run (1 vCPU / 2 GiB) and an Oracle Cloud
Always Free Ampere A1 VM.** Neither is chosen here.

## 3. Wheels for each architecture (Python 3.12)

Read from PyPI's file lists on 2026-12-02, and proven by `uv pip install
--only-binary :all:` for both Linux platforms (section 1).

| Package | linux x86_64 | linux aarch64 | Note |
|---|---|---|---|
| [`onnxruntime` 1.32.0](https://pypi.org/project/onnxruntime/1.32.0/#files) | `cp312-cp312-manylinux_2_28_x86_64` (27.8 MB) | `cp312-cp312-manylinux_2_28_aarch64` (23.2 MB) | No musllinux wheel: the image needs glibc 2.28 or newer (not Alpine) |
| [`tokenizers` 0.23.3](https://pypi.org/project/tokenizers/0.23.3/#files) | `cp310-abi3-manylinux_2_17_x86_64` (3.4 MB) | `cp310-abi3-manylinux_2_17_aarch64` (3.5 MB) | abi3 covers 3.12; musllinux also exists |
| [`numpy` 2.5.5](https://pypi.org/project/numpy/2.5.5/#files) | `cp312-cp312-manylinux_2_27_x86_64` (15.7 MB) | `cp312-cp312-manylinux_2_27_aarch64` (15.3 MB) | |

Every host's architecture is covered: x86_64 for Cloud Run and the
others, arm64 for the Ampere A1 VM. The #532 timings are x86 timings; an
arm64 core has not run Keton.

## 4. Configuration each fitting host needs

| Setting | Google Cloud Run | Oracle Cloud Ampere A1 VM |
|---|---|---|
| Size | 1 vCPU, 2 GiB (`--cpu=1 --memory=2Gi`); not below 1 vCPU, which would make the CPU shared | 2 OCPU in one instance; memory 4 to 12 GB. At 4 GB Keton's 1.1 GB is above the 20% idle line, at 12 GB it is not |
| Workers and instances | `uvicorn --workers 1`; `--max-instances=1`; `--min-instances=0` | `uvicorn --workers 1`, one VM |
| `MODEL_THREADS` | `1` (one vCPU) | `2` (two OCPUs; #532 measured 2 threads 1.69 to 1.77 times as fast on x86) |
| `MODEL_BATCH_SIZE` | `1` (#532 default) | `1` |
| Max length | 1024, the card's `max_length` (no setting; #532 kept it) | 1024 |
| `MODEL_MAX_CONCURRENT_INFERENCES` | `1` | `1` |
| Bundle | In the image at `MODEL_BUNDLE_PATH`, or on a read-only Cloud Storage volume; not fetched at startup into the in-memory file system | On the boot volume, fetched once with `tools/fetch_model_bundle.py` |
| SQLite (`DATABASE_URL`; removed by D84, the store is Firestore) | The default `sqlite:///./ketoclub.db` lives in memory and counts against the 2 GiB; better an in-memory volume with a size limit (for example `/cache`, `sqlite:////cache/ketoclub.db`), accepting that it empties on every scale to zero. Not on a Cloud Storage volume: no file locking | A path on the boot volume, for example `sqlite:////var/lib/ketoclub/ketoclub.db` |
| Request timeout | 300 s default is enough (over the app's 120 s) | None |
| Startup | Startup CPU boost on; startup must listen within 4 minutes | A system service restarting the backend at boot |
| Outbound | MongoDB (`MONGODB_URI`) allowed | MongoDB allowed (only port 25 is named as blocked) |
| Image | linux/amd64 | linux/arm64 |

## 5. Cold start and restarts (task 5)

**Does the SQLite file survive a restart?** *(History: since D84 there is no
such file; the store is Firestore.)* From the documentation:

- Cloud Run: **no.** The file system is in memory and "doesn't persist
  when the instance stops", and an idle instance is kept at most
  15 minutes. Every scale to zero empties the analysis cache, the chat and
  proxy caches and `stored_menus` (D24). An ephemeral disk does not help.
  A Cloud Storage volume persists but has no file locking, so it is not a
  place for SQLite.
- Oracle A1 VM: **yes.** The boot volume persists across a process or VM
  restart.

**Does a 60-dish menu after an idle sleep answer within the 120 s of
`backendMenuTimeout`?** From the documentation and the #532 numbers, as an
estimate only:

- Cloud Run: **probably, on paper.** The image size does not slow startup
  (image streaming). The #532 laptop loads the bundle in 2.0 s and answers
  the first 60-dish menu in 6.1 s; #532 guesses a cloud vCPU at 1.5 to 2
  times slower, so about 12 to 16 s, plus Python's start. The documented
  ceilings are 4 minutes to listen and the 300 s request timeout. Not
  known: how fast a 563 MB `model.onnx` is first read from a streamed image
  (or from a Cloud Storage volume). **The measurement is owed.**
- Oracle A1 VM: no sleep; it is always on. After a reboot, the load and
  first menu as above, on arm64, unmeasured.

## Owed: the container runs

*(2026-12-16: the real image exists, `backend/Dockerfile` (#171, #540), and
CI builds and runs it with a stand-in bundle (`backend/tools/check_image_build.sh`);
its size without a bundle is in `backend/README.md`, "Size budget". The
measurements below, with the real bundle, are still owed; use that image,
with `--build-arg`s as `backend/README.md` shows, in place of the throwaway
file below.)*

Not done: this machine has no Docker, Podman or WSL. A person with Docker,
from the repository's `backend/` with the real bundle at
`backend/bundle/keton-0.4/`, would run the following. The Dockerfile is
throwaway and must not be committed (#540 owns the real one); it installs
the dev group too, because `tools/model_bench.py` needs `psutil`.

```dockerfile
# /tmp/Dockerfile.keton-fit  (throwaway, not committed)
FROM python:3.12-slim
RUN pip install --no-cache-dir uv
WORKDIR /srv
COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-install-project
COPY app ./app
COPY tools ./tools
COPY tests ./tests
COPY bundle/keton-0.4 ./bundle/keton-0.4
ENV PATH="/srv/.venv/bin:$PATH" \
    CLASSIFIER_ENGINE=keton \
    MODEL_BUNDLE_PATH=/srv/bundle/keton-0.4 \
    MODEL_THREADS=1 MODEL_BATCH_SIZE=1
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080", "--workers", "1"]
```

1. **Cloud Run limits (task 3, the first run).** 1 vCPU, 2 GiB, no swap:

   ```sh
   docker build -t keton-fit -f /tmp/Dockerfile.keton-fit .
   docker image inspect keton-fit --format '{{.Size}}'   # the real image size
   # cold start: from run to model_configured=true
   date +%s.%N; docker run -d --name kf --cpus=1 --memory=2g --memory-swap=2g -p 8080:8080 keton-fit
   until curl -s localhost:8080/v1/health | grep -q '"model_configured":true'; do sleep 0.2; done; date +%s.%N
   # load, first request, 60/150-dish p50/p95 and peak RSS under the limits
   docker exec kf python tools/model_bench.py measure --bundle bundle/keton-0.4 \
     --threads 1 --batch-size 1 --max-length 1024 --runs 20
   docker exec kf cat /sys/fs/cgroup/memory.peak   # the cgroup's peak, Linux accounting
   docker rm -f kf
   ```

   Record: image size, the time to `model_configured: true`, the first
   60-dish time, p50/p95 for 60 and 150 dishes, `memory.peak`, and whether
   the container was OOM-killed (`docker inspect kf --format '{{.State.OOMKilled}}'`
   before removing it).

2. **The smallest other tier that looks like it fits (task 4's repeat).**
   On paper that is Fly.io's shared-cpu-1x at 2 GB, to test the burst
   finding. Docker cannot reproduce a burst balance; run the same steps
   with the baseline quota alone (`--cpu-period=80000 --cpu-quota=5000
   --memory=2g --memory-swap=2g`) to get the worst case, and with
   `--cpus=1` for the best case. The Oracle A1 shape needs a real arm64
   machine (`--platform linux/arm64` under emulation gives no usable
   timings), with `--cpus=2 --memory=4g` and `MODEL_THREADS=2`.

3. **Task 5, measured.** On a deployed instance only: a 60-dish menu after
   more than 15 minutes idle (Cloud Run), timed against 120 s; and the
   SQLite file's presence after a restart. No host is deployed by this
   issue.

## Least certain

- The image size is an estimate from parts, not a built image: layer
  metadata, `pip`/`uv` caches and the real Dockerfile's choices are not in
  it.
- The cloud CPU slowdown (1.5 to 2 times the #532 laptop) is #532's guess,
  and the Fly.io cold-start figure rests on it and on the burst balance
  starting at 5 s after every start.
- Memory: #532's figures are Windows working-set and commit numbers; Linux
  cgroup accounting may differ, and 2 GiB on Cloud Run also holds the
  in-memory file system.
- Free tiers change often; every host figure is as of 2026-12-02.
