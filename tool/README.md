# `tool/`

## `check.sh`, `coverage_gate.sh`, `gen_coverage_helper.sh`

The gate. See `CLAUDE.md` / `architecture.md` §18.5 — run
`flock /tmp/ketoclub.lock tool/check.sh` before pushing.

## `record_wolt_fixture.sh` — re-record the Wolt fixture (issue #22)

`test/fixtures/wolt_hamosad_menu.json` is a real recording of Wolt's
consumer-assortment endpoint, the one `WoltMenuAdapter` fetches (issue #168).
This script re-records it, or records another venue, from any machine that
can reach `consumer-api.wolt.com` — this repository's build environment
cannot. It sends the web-client header set the recording needed and fails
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
| reply parse | `MenuResponseParser.parse` of a 60-dish AI reply | 16 ms |

The 16 ms budget is one frame at 60 Hz. Issue #65's rule: if decode + map
or the reply parse takes longer than that **on a phone**, that step moves to
`compute`. Nothing has been moved yet. The move depends on a phone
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
  (`test/fixtures/wolt_hamosad_menu.json`,
  `tenbis_19156_menu.json`) added as extra decode + map rows. These are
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

`stub_upstream.py` stands in for Wolt and 10bis with `test/fixtures/`,
`shoot.py` drives the real web build in headless Chromium (Playwright) and
screenshots every reachable screen at 390px, light and dark, English and
Hebrew, and `render_artboards.py` (with `support.js`, a stand-in for the
design canvas runtime) renders the `.design/` artboards at the same size.
`docs/VISUAL_AUDIT.md` has the full recipe and what the first run found.
None of it runs in CI.

## `golden/` — the golden parity corpus (D25, issue #320)

`backend/tests/fixtures/golden/*.json` pins what the Dart menu logic does,
so a Python port of it can be proven byte-equal to the Dart source of
truth. `golden_corpus.dart` holds the inputs (edge-case strings, rule
texts and dishes, hand-built bilingual menus, pasted texts, hand-written
model replies, synthetic platform payloads, website pages);
`golden_export.dart` runs the real Dart code over them, the vocabulary in
`lib/utils/constants.dart` and the fixtures in `test/fixtures/`, and
returns one JSON document per file: the vocabulary, the normaliser, menu
fingerprints, the rule engine, the heuristic classifier, the prompt, the
reply parser, pasted menus, website pages, the Wolt and 10bis mappers,
Wolt venues, dish kinds and the keto score. Every file is written with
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

## Model verification moved to the backend (D12)

**There is no `measure_model_latency.dart` any more.** Before D12, this
directory held a script that ran KetoClub's real system prompt against the
pinned OpenRouter model from the command line, because the model was reached
directly from the Dart client with the user's own key. Since D12, classification
goes through KetoClub's own backend, which holds a Google Gemini key
server-side, so there is no client-side model call left to measure this way —
`OpenRouterClient`, the script, and its test were all deleted together in #102.

The equivalent check now lives in `backend/README.md`'s "Manual end-to-end
check" section: with `GEMINI_API_KEY` set and the backend running, a `curl`
against `/v1/chat` is the one-command way to see a real completion from the
pinned model (`GEMINI_MODEL`, default `gemini-3.5-flash`) — see that file for
the exact command. The model has been called once this way (smoke test
2026-09-28, #165; redacted responses in `test/fixtures/llm/smoke_*.json`);
phone latency is still unmeasured (`architecture.md` §17.1, `HANDOFF.md`).
