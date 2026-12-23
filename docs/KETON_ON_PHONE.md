# Can Keton run on the phone? A desktop simulation (#508)

Measured on 2026-12-02 and 03 on one Windows desktop with
`backend/tools/model_bench.py` and the converter and checker shipped in the
`onnxruntime` package. **No phone was used.** There is no real device, no
Android emulator and no Docker on this machine, so every latency and memory
number below is a **desktop simulation**: the same ONNX Runtime CPU path a
phone would run, held to phone-like limits (batch 1, 1 to 4 intra-op
threads, one inter-op thread, the process pinned to as many physical cores
as threads). The phone numbers in "Estimates" are **estimates, not
measurements**, scaled from the desktop ones by the factors given there.
Nothing left the machine; no dish text is in this file.

The bundles are the untracked `backend/bundle/keton-0.4` (fp32, the served
graph) and `backend/bundle/keton-0.4-dynamic_uint8` (dynamic quantisation,
unsigned 8-bit weights and activations, made by `tools/model_int8.py`). Their
accuracy is in `ml/int8_results_2026-12-02.md` (not in git): dev accuracy
0.919 against 0.922, test 0.893 against 0.898, red dishes called green on
test 2 against 3.

## The machine

| | |
|---|---|
| CPU | Intel Core i7-10700 @ 2.90 GHz (Comet Lake, turbo up to 4.8 GHz; AVX2 and FMA3, **no AVX-512 and no VNNI**) |
| Cores | 8 physical, 16 logical |
| RAM | 64 GB, about 48 GB free before the runs |
| OS | Windows 11 Pro, Python 3.12, onnxruntime 1.32.0 (CPUExecutionProvider), tokenizers 0.23.3 |

**Load.** The machine was shared with other agents' scoring, OCR and
benchmark jobs, and it never went fully quiet during this work. Before each
configuration the main series below waited for three samples in a row with no
other agent's model, OCR or benchmark tool running and total CPU load under
20% (a music player kept about one logical CPU of 16 busy throughout).
Total load was then logged every 20 to 30 s; with Keton's own threads at
about 6% (1 thread), 12% (2) or 25% (4) of the machine, the load from
everything else during the main series was about **10 to 19%** of the
machine. Another agent's backend benchmark (three cores) ran during the
whole 1-thread uint8 row and a third of the 1-thread fp32 row of the main
series; the 2- and 4-thread rows ran with no competing measuring job. These
numbers are therefore a little slower than a quiet machine would give: the
repeat series (below) of the uint8 rows, under lighter load, was 3 to 17%
faster. A third, interleaved run (both graphs in one process, alternating)
under heavy load (50 to 75%) is not reported beyond its ratio.

**Compare within a series, not across documents.** #532 measured the same
fp32 graph at batch 1 on a quieter machine and without pinning
(`docs/KETON_BUDGET.md`): 5.94, 3.51 and 2.55 s for `gen60` at 1, 2 and 4
threads, faster than this document's fp32 rows (7.65, 4.66, 3.46 s). The
load and the pinning (one logical CPU per core, the first of them shared
with the system's own work) may both account for it; this was not
separated. The uint8 against fp32 ratios below come from rows taken
minutes apart under the same conditions.

## 1. Latency and memory, desktop simulation

How it was run (desktop simulation of a phone app):

```
cd backend
uv run python tools/model_bench.py measure --bundle <bundle> \
    --threads <1|2|4> --batch-size 1 --max-length 1024 \
    --runs 3 --warmup 0 --cores <same as threads> --per-dish
```

Each configuration is a fresh process, pinned (`--cores`, #508's addition to
`model_bench.py`) to as many physical cores as it has intra-op threads, one
logical CPU per core (0, 2, 4, 6), with one inter-op thread and batch 1. The
menus are `model_bench`'s: `gen60` and `gen150`, generated in code from
generic food words in the shape of 48,954 real Wolt dishes, and `inventa56`,
the committed Wolt fixture (figures measured on the real 56-dish recording
it replaced on 2026-12-08, same structure, invented text;
`docs/KETON_BUDGET.md` has their token counts).
A menu's time is Keton's whole CPU path for it (convert, write the texts,
tokenise, infer, decide, compose), the median of 3 runs with the range in
brackets. "Per dish" is each of `gen150`'s 150 dishes classified alone
(tokenise, infer one row, decide), as a phone would classify a dish as it
comes into view. "Load" is opening the bundle: tokenizer, session and a
one-text probe run. Memory is the process's working set: after load, its
peak up to then, at the end, the overall peak, and the peak private
(committed) bytes. The process includes the Python interpreter (about 60 MB
with numpy and the ONNX Runtime import).

### Main series (2026-12-03, 01:18 to 01:46)

| Graph | Threads (pinned cores) | Load s | Per dish p50 / p95 / max ms | gen60 s | inventa56 s | gen150 s | RSS after load MB | Peak RSS at load MB | RSS at end MB | Peak RSS MB | Peak private MB |
|---|---|---|---|---|---|---|---|---|---|---|---|
| uint8 | 1 (1) | 1.72 | 94 / 462 / 1,477 | 6.62 (6.62-6.65) | 14.34 (14.30-14.42) | 27.50 (27.47-27.50) | 312 | 530 | 386 | 530 | 1,015 |
| fp32 | 1 (1) | 2.10 | 109 / 460 / 1,386 | 7.65 (7.62-7.74) | 15.16 (14.99-16.38) | 31.15 (30.90-31.32) | 713 | 1,106 | 791 | 1,106 | 1,743 |
| uint8 | 2 (2) | 1.67 | 56 / 230 / 736 | 3.92 (3.92-3.93) | 7.84 (7.78-7.92) | 15.10 (14.78-15.15) | 310 | 530 | 389 | 530 | 1,015 |
| fp32 | 2 (2) | 2.05 | 63 / 269 / 821 | 4.66 (4.53-4.76) | 9.07 (8.93-9.48) | 17.15 (16.91-17.17) | 714 | 1,107 | 795 | 1,107 | 1,743 |
| **uint8** | **4 (4)** | 2.12 | **42 / 179 / 627** | **2.81** (2.77-2.95) | 5.84 (5.81-6.13) | **10.77** (10.76-10.84) | 312 | 528 | 393 | 528 | 1,013 |
| fp32 | 4 (4) | 2.23 | 49 / 190 / 630 | 3.46 (3.43-3.55) | 6.38 (6.28-7.03) | 13.42 (12.97-13.53) | 714 | 1,073 | 797 | 1,073 | 1,743 |

uint8 time as a share of fp32's (medians): per dish 0.85 to 0.89, `gen60`
0.81 to 0.87, `inventa56` 0.86 to 0.95, `gen150` 0.80 to 0.88.

### Repeat series (2026-12-02, 23:29 to 23:42, lighter load)

The same command from `model_bench.py table --pin --per-dish` (an earlier
build of the tool, without the memory-after-load fields). The fp32 4-thread
row of this series ran while other agents loaded the machine to 47 to 95%
and is left out.

| Graph | Threads | Per dish p50 / p95 ms | gen60 s | inventa56 s | gen150 s | Peak RSS MB |
|---|---|---|---|---|---|---|
| uint8 | 1 | 84 / 388 | 5.94 | 13.09 | 23.75 | 524 |
| uint8 | 2 | 50 / 218 | 3.77 | 7.17 | 14.31 | 524 |
| uint8 | 4 | 35 / 151 | 2.72 | 4.92 | 10.17 | 524 |
| fp32 | 1 | 102 / 438 | 7.24 | 14.50 | 27.55 | 1,100 |
| fp32 | 2 | 62 / 270 | 4.25 | 8.64 | 16.44 | 1,101 |

The interleaved run (one process holding both graphs, alternating graph
order per round and per dish, under 50 to 75% load) gave uint8 at 0.91 to
1.00 of fp32's menu time: the same conclusion.

### What the measurements say

- **uint8 is only 10 to 20% faster than fp32 on this desktop.** Its x86 CPU
  has no 8-bit dot-product instructions; see section 3 for why a phone is
  expected to differ.
- **uint8 halves the memory.** About 310 MB resident after load against
  about 714 MB, about 390 against 795 MB at the end, and a peak of about
  530 MB against 1,100 MB. **The peak is at load, not during inference**:
  the peak right after load equals the overall peak in every row. The
  tokenizer's JSON parse is most of it (alone, in a bare process, it peaks
  about 350 MB above the process and settles at +74 MB).
- **Threads help, sub-linearly:** 1 to 4 threads takes `gen60` from 6.6 to
  2.8 s (2.4 times) for uint8.
- **Per dish, the median is 42 to 94 ms and the slowest dish 0.6 to 1.5 s**
  (the longest dishes, truncated at 1,024 tokens), depending on threads.
- Load takes about 1.7 to 2.1 s for uint8 and 2.1 to 2.2 s for fp32.

## 2. Phone runtime readiness

### The ORT format: it converts

`python -m onnxruntime.tools.convert_onnx_models_to_ort --target_platform arm`
(onnxruntime 1.32.0, the backend venv) converted the uint8 `model.onnx` in
about 11 s, with both optimisation styles, and with no warning but the usual
one about saved runtime optimisations. The default target platform gives the
same operator list.

| File | Bytes |
|---|---|
| uint8 `model.onnx` (input) | 141,558,280 |
| `model.ort` (style `Fixed`, level `all`) | 141,748,296 |
| `model.with_runtime_opt.ort` (style `Runtime`) | 141,861,504 |

Loading `model.ort` in ONNX Runtime on the desktop (one thread) took 0.31 s
and added 154 MB of resident memory, against 0.45 s and 164 MB for the uint8
`model.onnx` and 0.83 s and 566 MB for the fp32 one (each in a fresh
process, the session only, no tokenizer).

### The operators it uses

From `model.required_operators.config` (style `Fixed`, level `all`):

| Domain | Opset | Operators |
|---|---|---|
| ai.onnx | 7 | Cos, Sin |
| ai.onnx | 11 | DynamicQuantizeLinear, Range |
| ai.onnx | 13 | Abs, Cast, Concat, DequantizeLinear, Equal, Expand, Gather, MatMul, Neg, ReduceSum, Slice, Softmax, Split, Squeeze, Transpose, Unsqueeze |
| ai.onnx | 14 | Add, Div, Mul, Reshape, Sub |
| ai.onnx | 15 | Shape |
| ai.onnx | 16 | LessOrEqual, Where |
| ai.onnx | 17 | LayerNormalization |
| com.microsoft | 1 | DynamicQuantizeMatMul, FusedMatMul, Gelu, MatMulIntegerToFloat |

The `Runtime` style's config adds the unfused forms, MatMulInteger (opset
10) and Erf (opset 13). The quantised matrix products are
`DynamicQuantizeMatMul` / `MatMulIntegerToFloat`: contrib operators of the
CPU execution provider. Every one of these ran on the desktop's CPU EP in the
measurements above.

### Execution providers

The package's own checker (`python -m
onnxruntime.tools.check_onnx_model_mobile_usability`, which reads the NNAPI
and CoreML operator lists shipped in `onnxruntime/tools/mobile_helpers/`)
on the uint8 `model.onnx` (1,833 nodes):

| Provider | Nodes it could take | Partitions | With fixed input shapes | Checker's verdict |
|---|---|---|---|---|
| NNAPI (Android) | 392 (21.4%) | 134 | 1,474 (80.4%) in 162 | not recommended |
| CoreML NeuralNetwork (iOS) | 323 (17.6%) | 135 | 1,440 (78.6%) in 162 | not recommended |
| CoreML MLProgram (iOS) | 301 (16.4%) | 134 | 1,502 (81.9%) in 158 | not recommended |

Its last line: "For optimal performance the model should be used with the
CPU EP." The blockers are the dynamic sequence length (1,434 nodes) and
operators neither accelerator has: DynamicQuantizeLinear and MatMulInteger
for both, plus LayerNormalization, Range, Where, Equal, Expand, Cos and Erf
for NNAPI and DequantizeLinear, Abs, Neg and Gather for CoreML MLProgram.
Fixing the shapes would still leave 158 to 162 partitions, each a hop between
providers.

XNNPACK is not in the checker. From ONNX Runtime's documentation as known to
this author (not re-read today, no network): the XNNPACK EP takes float
Conv/Pool/Softmax/Resize/Gemm/MatMul (MatMul with a constant second input)
and the QLinear/QDQ convolution family, and none of the dynamic-quantisation
operators above. Here it could take at most the Softmax and the float
attention products, while the quantised weight products, the bulk of the
work, stay on the CPU EP. **Expected gain: none worth the extra provider.**
An accelerator would need a different export (static QDQ quantisation, fixed
or bucketed shapes), which is another recipe and another accuracy run.

**Runtime packages.** ONNX Runtime publishes `onnxruntime-android` (Maven
AAR) and `onnxruntime-c` / `onnxruntime-objc` (CocoaPods) for iOS; as far as
this author knows they are full builds (both `.onnx` and `.ort`, the
`com.microsoft` contrib operators included), and the separate reduced
"mobile" package was retired. A custom minimal build from
`model.required_operators.config` would cut the native library. Not checked
today (no network); the Windows x64 `onnxruntime.dll` in the venv is
22.7 MB, as a rough sense of a full CPU build's size. Flutter bindings: a
community `onnxruntime` package on pub.dev wraps the C API over `dart:ffi`;
its maintenance and ORT version were not checked.

**Fit with the app's rules** (`lib/CLAUDE.md`): `dart:ffi` does not exist on the
web, so the on-device engine needs a conditional import with a web stub (the
web build keeps the backend, as #508 says), must not live where `services/`
would import `package:flutter/services.dart`, and must open the model on first
use, never in a constructor reached from `di.dart`.

### The tokenizer

`tokenizer.json` (34,363,442 bytes) is a byte-fallback BPE: 256,000 vocabulary
entries, 580,604 merges, a `Metaspace` pre-tokenizer, a `Replace`
normaliser, a `TemplateProcessing` post-processor and 249 added tokens (the
SentencePiece-style tokenizer mmBERT inherits). On the desktop the Python
`tokenizers` 0.23.3 loads it in 0.92 s, settles at +74 MB resident, but peaks
about 350 MB above the bare process while parsing the JSON, and encodes a
short dish in 0.04 ms. The phone needs one of:

1. **The same Rust `tokenizers` library over FFI** (e.g. through
   `flutter_rust_bridge`), built for arm64 Android and iOS. Identical ids by
   construction, the server's own code; costs a Rust toolchain in the app
   build and the same load peak.
2. **onnxruntime-extensions**: tokenizer operators and a C tokenizer API that
   read Hugging Face `tokenizer.json` for the tokenizer families it supports,
   with Android and iOS packages. Whether it reproduces this file's ids
   exactly (byte fallback, Metaspace, the added tokens) is unverified; not
   installed here.
3. **A Dart port** of this one tokenizer: BPE with byte fallback and
   Metaspace is small code, runs on every platform, and can be pinned to the
   Python tokenizer with a golden list of ids, as the menu logic is (D25).
   The 34 MB JSON would be precomputed into a compact binary at build time.

Whatever the choice, a golden test of token ids against the server's
tokenizer is the acceptance bar: a different id changes the verdict.

**A lever not measured:** the 256,000-row embedding table is 70% of the
uint8 graph (see "App size"), and menus use a small share of the
vocabulary: through the served path (`map_wolt_menu`, the Wolt converter,
`dish_text`), the 48,954 dishes of the 728 real Wolt menus in `ml/newdata`
use 6,060 distinct token ids; 918 ids cover 99% of their tokens, 2,863 cover
99.9%. Pruning the table is a model change (re-export and a new accuracy
run, with a rule for ids outside the kept set), not a packaging step.

## 3. Estimates for phones (not measured)

**Everything in this section is an estimate.** It scales the desktop uint8
rows above by a factor per phone class; the factors come from published CPU
characteristics as this author knows them (not re-checked today, no
network), not from any measurement on a phone.

| | This desktop core | Mid-range Android big core (Snapdragon 7 Gen 1 / 7 Gen 3: Cortex-A710/A715; 7s Gen 2: Cortex-A78) | iPhone performance core (A15 to A17 Pro) |
|---|---|---|---|
| Clock | 4.6 to 4.8 GHz (turbo; not capped for this run) | 2.4 to 2.6 GHz | 3.2 to 3.8 GHz |
| Vector width per cycle | 2 x 256-bit FMA | 2 x 128-bit | 4 x 128-bit |
| 8-bit dot product instructions | none (no VNNI) | dotprod; i8mm on A710/A715 | dotprod (i8mm on recent cores: not checked) |
| Geekbench 6 single core, roughly | 1,600 to 1,700 | 1,000 to 1,200 | 2,200 to 2,900 |
| Big cores a model can use | 8 | 4 (1 prime + 3, or 4 x A78) | 2 (then efficiency cores) |

**What the time is spent on (measured).** ONNX Runtime's profiler, 1
thread, batch 1, the 60 dishes of `gen60` (taken while the machine was
busy, so only the shares are used): in the uint8 graph the quantised weight
products (`DynamicQuantizeMatMul`) take **66%** of the kernel time and
everything else (attention products, Add, Slice, Mul, Gelu, Softmax,
LayerNormalization, ...) 34%; in the fp32 graph `MatMul` takes 73%. The
uint8 kernel time was 0.88 of fp32's: on this desktop, which has no 8-bit
dot-product instructions (no VNNI), the quantised products are only about
1.25 times faster than the float ones, although they read a quarter of the
bytes. That is the whole uint8 gain here (the menus ran in 0.80 to 0.95 of
the fp32 time).

**The factor per phone class** is then 0.66 x (factor on the quantised
products) + 0.34 x (factor on the rest):

- **Mid-range Android, 4 threads on the 4 big cores: 1.0x to 3.0x the
  desktop uint8 time.** Quantised products 0.8x to 2.5x: ONNX Runtime's ARM64
  int8 kernels use the dot-product (`udot`) and, on A710/A715, matrix
  (`ummla`) instructions this desktop lacks, which can make up for half the
  clock (low end), or not (high end: half the clock and half the vector width
  per cycle on an A78 with dot products only). The rest 1.5x to 2.5x (the
  general single-core ratio up to the vector ratio). Then up to 20% more at
  the high end for heat over a 10 to 40 s run.
- **iPhone, 2 threads on the 2 performance cores: 0.5x to 1.5x.**
  Quantised products 0.4x to 1.0x (four 128-bit vector pipes with dot
  products at 3.2 to 3.8 GHz), the rest 0.6x to 1.0x (faster than this
  desktop on general code), widened at the high end for heat and for what
  is not known. The 2-thread row is the base because a third and fourth
  thread would land on efficiency cores.

By the same reasoning the fp32 graph would be about 2x to 4x slower than
the desktop on the Android class (its float products scale with the vector
ratio), so **on a phone uint8 should be clearly faster than fp32, unlike
here**; by how much is exactly what this machine cannot show.

| Phone class (estimate) | Graph, threads | Factor | Per dish p50 / p95 ms | gen60 s | inventa56 s | gen150 s | Load s |
|---|---|---|---|---|---|---|---|
| Mid-range Android (Snapdragon 7-series) | uint8, 4 threads | 1.0x to 3.0x | 42-125 / 179-538 | 2.8-8.4 | 5.8-17.5 | 10.8-32.3 | 2.1-6.4 |
| iPhone (A15 to A17 Pro) | uint8, 2 threads | 0.5x to 1.5x | 28-83 / 115-344 | 2.0-5.9 | 3.9-11.8 | 7.5-22.6 | 0.8-2.5 |

(The base is the main series' uint8 rows above, the slower of the two
series. A lower-end phone, with only Cortex-A55-class cores, would be well
beyond these ranges; it was not estimated.)

Memory on the phone (estimate): the desktop process holds about 310 MB
after load and about 390 MB at the end of the menus, of which about 60 MB is
the Python interpreter, numpy and the ONNX Runtime import, about 74 MB the
tokenizer and about 160 MB the uint8 session. Without Python, **about 250 to
350 MB while classifying** is the expectation, plus a load-time peak that
depends on how the tokenizer reads its 34 MB JSON (Python's `tokenizers`
peaks about 350 MB above the bare process doing it). A mid-range Android
phone has 6 to 8 GB and recent iPhones 4 to 8 GB; a foreground app of this
size is ordinary, but the transient load peak is worth avoiding (a compact
tokenizer format, see above).

Not estimated at all: energy per menu, and sustained thermal behaviour over
several menus in a row.

## 4. App size

What a phone build would carry, raw and compressed with zip deflate at level
9 (Python `zipfile`, the compression APKs and IPAs use):

| File | Raw bytes | Deflated bytes | Deflated MiB |
|---|---|---|---|
| uint8 `model.ort` | 141,748,296 | 111,116,608 | 106.0 |
| (uint8 `model.onnx`, for comparison) | 141,558,280 | 110,936,025 | 105.8 |
| `tokenizer.json` | 34,363,442 | 5,333,419 | 5.1 |
| `model_card.json` | 6,406 | 2,455 | 0.0 |
| **uint8 total (`.ort` + tokenizer + card)** | **176,118,144** (168.0 MiB) | **116,452,482** | **111.1** |
| (fp32 `model.onnx`, for comparison) | 563,156,934 | 521,620,595 | 497.5 |

Quantised weights barely compress (the graph shrinks by 22%); the tokenizer
JSON shrinks to a sixth. **The embedding table alone is 98,304,000 bytes
(256,000 x 384, uint8): 70% of the graph's 140.7 MB of weights**, which is
why vocabulary pruning is the one lever that would change the size by a lot.

Not counted above: the native ONNX Runtime library for arm64 (and its
iOS framework) and whatever the tokenizer needs, neither of which could be
built or downloaded here; the 22.7 MB x64 `onnxruntime.dll` is only a hint.
So the app grows by **about 111 MB to download, plus the runtime library**,
and by about 168 MB on disk if the model is stored uncompressed (Android
cannot memory-map a compressed asset, and ONNX Runtime reads a model from a
file path or a byte buffer: a Flutter asset read into a Dart buffer and then
copied by the session would hold the model twice; `.ort` with
`session.use_ort_model_bytes_directly` avoids the copy).

Store limits as this author knows them (not re-checked today): Google Play
caps the compressed download of an app bundle's base module at 200 MB and
offers Play Asset Delivery packs for more; the App Store asks for
confirmation before a cellular download over 200 MB. The current app's size
was not measured here (no release build was made); whatever it is, the
111 MB model would very likely be the largest part of the download.

## Verdict

**uint8 Keton on a phone is plausible, not proven.** For it:

- Accuracy holds: the uint8 graph is 0.3 points behind fp32 on dev and 0.5
  on test, with 2 red dishes called green on test against fp32's 3
  (`ml/int8_results_2026-12-02.md`).
- It converts to the ORT format and needs only CPU-provider operators that
  ran here; no accelerator is needed or wanted (the package's own checker
  says CPU).
- Memory, about 250 to 350 MB while classifying (estimate), fits a
  mid-range phone.
- Latency, estimated: on a mid-range Android phone roughly 40 to 130 ms
  for a typical dish, 3 to 8 s for a 60-dish menu and 11 to 32 s for a
  150-dish one; on an iPhone roughly 30 to 80 ms, 2 to 6 s and 8 to 23 s.
  That is slower than the backend, but usable if verdicts appear dish by
  dish (visible dishes first) rather than after the whole menu, and a
  classified menu is cached.

Against it, or still open:

- **Size: about 111 MB more to download** (plus the native runtime), most
  of it one embedding table of which the 48,954 dishes of the 728 real Wolt
  menus use 6,060 of 256,000 rows (918 rows cover 99% of their tokens).
  Pruning it could bring the graph to roughly 45 to 50 MB, but that is a new
  model and needs its own accuracy run. Shipping it on demand after install
  needs a public download host: today's bundle lives in a private Hugging
  Face repository (`fetch_model_bundle.py`).
- **The tokenizer has to be ported or bridged** and pinned to the server's
  ids by a golden test.
- **The int8 numbers may differ on ARM.** Dynamic quantisation runs
  different int8 kernels on ARM than on this x86 desktop, so the accuracy
  above must be re-scored there. A related unverified hypothesis: ONNX
  Runtime's quantisation documentation, as this author recalls it, warns
  that its x86 AVX2 kernel for unsigned-activation by
  signed-weight products (U8S8, `vpmaddubsw`) can saturate on machines
  without VNNI, as this one is; that may be why the signed-int8 recipes
  collapsed here, and those recipes might work on ARM.

**What only a real device can settle** (the second research item of #508):
per-dish and per-menu latency and its spread on one mid-range Android phone
(a Snapdragon 7-series) and one iPhone, with ONNX Runtime's mobile package
and the chosen tokenizer; the same dev/test accuracy scored with the ARM
kernels; peak memory against Android's low-memory killer and iOS's per-app
limit, load peak included; heat and battery over several menus in a row; the
release app's download and install size with the model and native
libraries; and whether the Flutter binding meets the app's rules (no
`dart:io` in `services/`, a web stub, lazy load).

The decision #508 asks for (on the device, backend only, or downloaded on
demand) is the owner's; this simulation removes no option, makes on-device
look feasible on speed and memory, and puts the cost in size.
