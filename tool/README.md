# `tool/`

## `check.sh`, `coverage_gate.sh`, `gen_coverage_helper.sh`

The gate. See `CLAUDE.md` / `architecture.md` §18.5 — run
`flock /tmp/ketoclub.lock tool/check.sh` before pushing.

## `record_wolt_fixture.sh` — re-record the Wolt fixture (issue #22)

`test/fixtures/wolt_inventa_menu.json` is an invented menu in the shape of
Wolt's consumer-assortment endpoint, the one `WoltMenuAdapter` fetched (issue
#168) until D61 removed it, and the shape `WoltMenuMapper` still reads for the
golden corpus; a real reply is never committed (`test/fixtures/README.md`). This
script records a venue, to check the live shape, from any machine that can
reach `consumer-api.wolt.com` — this repository's build environment cannot.
Delete the recording once compared. It sends the web-client header set the recording needed and fails
loudly on an empty body, the symptom that retired Wolt's older menu
endpoint.

## `perf_menu.dart`: main-thread timings for a 60-dish menu (issue #65)

Times the CPU-bound steps of opening a menu, on the thread that also draws
frames, over generated 60-dish menus:

| Step | What runs | Budget |
|---|---|---|
| decode + map (Wolt / 10bis) | `jsonDecode` then `WoltMenuMapper.toMenu` / `TenBisMenuMapper.toMenu` | 16 ms |
| fingerprint | `TextNormaliser.menuFingerprint` (a refresh runs it twice) | none, informational |
| rules engine | `HeuristicMenuClassifier.classify` | none, informational |

The 16 ms budget is one frame at 60 Hz. Issue #65's rule: if decode + map
takes longer than that **on a phone**, that step moves to `compute`. Nothing has been moved yet. The move depends on a phone
measurement, and `compute` gains nothing on web, where it runs on the
main thread anyway.

It cannot be run with `dart run`: everything it times imports
`package:flutter/foundation.dart`, which needs `dart:ui`.

- **On a phone (the numbers that count)**:
  ```bash
  flutter run --profile -t tool/perf_menu.dart -d <device>
  ```
  The table prints to the `flutter run` console. The screen stays blank
  because the entry point never calls `runApp`. The 60-dish payloads are
  generated in code, so nothing has to be copied to the device. Copy the
  medians into `docs/RELEASE.md` §5.
- **On the host** (relative cost and regressions only, not the budget):
  ```bash
  flutter test test/tool/perf_menu_test.dart --reporter expanded
  ```
  One test prints the same table with the two checked-in fixtures
  (`test/fixtures/wolt_inventa_menu.json`,
  `tenbis_inventa_menu.json`) added as extra decode + map rows. These are
  unoptimised JIT timings on a desktop CPU. The test asserts no duration,
  so CI never fails on a slow runner.

A row ending in `OVER` has a median above its budget.

## `pdf_shrink.dart` — shrink PDF menus the way the Scan tab does (D35)

Runs `RewritingPdfShrinker` with the picture codec on the files given and
prints each one's size before and after, the time taken and what the shrink
left out, writing `<name>.shrunk.pdf` under `--out`:

```bash
dart run tool/pdf_shrink.dart --out /tmp/shrunk menu.pdf other.pdf
dart compile exe tool/pdf_shrink.dart -o pdf_shrink   # AOT, closer to a phone
```

`--target BYTES` changes the target (default `maxScanPageBytes`) and
`--no-pictures` skips re-encoding pictures. Nothing leaves the machine. Check
a change's output with the server's reader (`backend/app/reading`) before
trusting it: the point of the shrinker is that the reader reads the same.

## `visual_audit/` — render the web build and the artboards

`shoot.py` drives the real web build in headless Chromium (Playwright) and
screenshots every reachable screen at 390px, light and dark, English and
Hebrew, and `render_artboards.py` (with `support.js`, a stand-in for the
design canvas runtime) renders the `.design/` artboards at the same size.
`docs/VISUAL_AUDIT.md` has the full recipe and what the first run found.
None of it runs in CI. The stub upstream that fed the backend Wolt and 10bis
fixtures is gone with the backend's Wolt and 10bis routes (architecture.md
D39), so the web build no longer renders a Wolt list or menu.

## `golden/` — the golden parity corpus (D25, issue #320)

`backend/tests/fixtures/golden/*.json` pins what the Dart menu logic does,
so a Python port of it can be proven byte-equal to the Dart source of
truth. `golden_corpus.dart` holds the inputs (edge-case strings, rule
texts and dishes, hand-built bilingual menus, pasted texts, scanned menus
and hand-built analyses, synthetic platform payloads, website pages);
`golden_export.dart` runs the real Dart code over them, the vocabulary in
`lib/utils/constants.dart` and the fixtures in `test/fixtures/`, and
returns one JSON document per file: the vocabulary, the normaliser, menu
fingerprints, the rule engine, the heuristic classifier, pasted menus,
website pages, the Wolt and 10bis mappers, Wolt venues, dish kinds and the
keto score. Every file is written with
sorted keys, two-space indentation and a fixed clock, so a rebuild is
byte-identical.

Like `perf_menu.dart` it runs under `flutter test`, not `dart run`.

- **Check** (part of the normal test run, so CI catches drift):
  ```bash
  flutter test test/golden/golden_drift_test.dart
  ```
- **Regenerate** after a deliberate behaviour change, then review the diff:
  ```bash
  flutter test --dart-define=UPDATE_GOLDEN=true test/golden/golden_drift_test.dart
  ```

The Python replay lives in `backend/tests/test_golden_*.py`: a changed
golden means the Python port must change with it.

## No model to verify from here (D32, D34)

There is no client-side model call to measure. Menus are analysed by
KetoClub's own model, Keton, on the backend (D31, D32), or by the rule
engine on the device; neither spends tokens or needs a key. Keton's
accuracy and speed are measured by the backend's own tools
(`backend/tools/model_bench.py`, `backend/tools/model_eval.py`).
