# Releasing a Keton bundle (#538)

Once the backend serves Keton, a new bundle changes verdicts for every user
of that backend at once, with no app release. This runbook says how a bundle
is named, what its model card must hold, the gate a candidate must pass, how
it is published and pinned, how to go back, and who approves. App builds are
in `docs/RELEASE.md`.

**Nothing here has been run end to end.** No bundle has been released, none
has been uploaded, and there is no hosted backend (#109, `docs/RELEASE.md`
§3): every step is written for a backend run locally from `backend/`. A step
marked **not yet exercised** has never been run by anyone; treat its
commands as the design, and correct this page the first time one of them
disagrees with reality.

Only the fp32 bundle exists and only fp32 is served (the loader refuses any
other `precision`). An int8 graph is being measured for a possible on-phone
use (#508); it is not a served bundle, and the gate has no quantisation
check.

## 1. Naming and versions

- A bundle is named `keton-<version>`, where `<version>` is the card's
  `version`. The first is `keton-0.4`.
- The same version is in three places, and they must agree: the card's
  `version`, the engine stamp the server writes on every Keton analysis
  (`{"kind": "model", "model": "keton", "version": "<version>"}`, #514), and
  the publishing tag `keton-<version>` (section 4).
- `MODEL_BUNDLE_VERSION` pins it: the server refuses a bundle whose card
  says another version (`backend/app/model/bundle_pin.py`).
- **A version is never reused for different weights.** New weights, a new
  tokenizer or a refitted card (temperature, thresholds, green threshold)
  is a new version, and its tag is new; a tag is never moved or reused.
  The server keys the analysis cache (`keton-<version>+<copy fingerprint>`,
  #551), the prediction log and the operator counters by version, so two
  bundles under one version would be indistinguishable in every record they
  leave.

## 2. The model card and its required fields

`model_card.json` is written by `ml/tags/export_onnx.py` (#515). Its fields
are described in `ml/README.md`, "The model card", and a complete example
with invented numbers is `ml/tags/fixtures/model_card_example.json`. Every
top-level field below is required; **a bundle whose card lacks one is not
released.**

| Field | Why the release needs it |
|---|---|
| `schema` | The card's own format version (`1`) |
| `name`, `version` | `keton` and the version: the bundle's name, the pin and the engine stamp |
| `mode`, `label_set` | Restaurant (`v2`) or delivery (`v3`) |
| `precision` | `fp32`; the pin refuses anything else |
| `base_model` | The encoder it was trained from |
| `inputs`, `outputs` | The graph's inputs, and the five heads with their label lists and rule codes, in graph order |
| `temperature`, `thresholds`, `green_threshold` | The numbers fitted on dev that the decision reads |
| `max_length` | Truncation length, in tokens |
| `pooling` | Informative (`mean`, inside the graph) |
| `text_format_version` | The dish text the model was trained on (#521) |
| `tokenizer` | File, sha256, padding token and sides |
| `training` | Run, data file and **`data_sha256`, the hash of the training rows** |
| `dev_metrics` | The colour head's metrics on dev |
| `onnx` | File, **sha256** and size of `model.onnx`: what the pin chain trusts |
| `parity` | The export's parity run (section 3, first row) |
| `libraries` | The library versions that exported it |

The server itself reads only part of the card: `decision.read_card` (#517)
and the runtime (#522) refuse a card missing what they need (the runtime
also refuses a `text_format_version` other than the server's, #551), and the
pin (#520) needs `name`, `version`, `precision`, `onnx.sha256` and
`tokenizer.sha256`. The rest is checked here, by hand, against the example
card. From the repository root, with the candidate's card at `<card>`:

```bash
python -c "import json,sys; ex=json.load(open('ml/tags/fixtures/model_card_example.json',encoding='utf-8')); c=json.load(open(sys.argv[1],encoding='utf-8')); m=sorted(set(ex)-set(c)); print('missing:', m or 'none')" <card>
```

`missing: none` is a pass. **Not yet exercised** on a real card.

## 3. The gate

A candidate is released only when every row of this table passes. The
person running it fills in the two number columns and the result, and the
repository owner signs it off (section 6) before any pin changes.

**The rules the numbers rest on** (from the training handoff,
`ml/tags/HANDOFF.md`, which is not in git):

- **The candidate is chosen on dev.** The model, the epoch, the temperature,
  the thresholds and the green threshold are all chosen on dev; the export
  fits the card's numbers from the run's own dev outputs
  (`step9_metrics.fit`).
- **Test is scored once per frozen candidate**, after the model, the epoch
  and the thresholds are frozen. A candidate changed after seeing its test
  numbers is a new candidate, chosen on dev again, and scored on test once.
- **Gold is never trained on, tuned on, or copied into a prompt.** The
  approved dishes (`ml/tags/APPROVED_170.json`: 130 with role `gold`, 40
  with role `prompt_example`) must be absent from the training rows.
- **The gate uses only labels that already exist.** A labelling run that
  costs money needs the owner's approval and is not part of a release.

**The approved dishes are not training rows.** Before scoring a new round,
compare the `dish_id` values of `APPROVED_170.json` with the `id` of every
row whose `split` is `train` in the data file the candidate's card names
(`training.data_file`). From the repository root, with that file at
`<data>`:

```bash
python -c "import json,sys; a={str(d['dish_id']) for d in json.load(open('ml/tags/APPROVED_170.json',encoding='utf-8'))}; t={str(r['id']) for r in map(json.loads,open(sys.argv[1],encoding='utf-8')) if r.get('split')=='train'}; print(len(a),'approved,',len(a&t),'in train')" <data>
```

`170 approved, 0 in train` is a pass. It prints counts only, never an id.
Run on 2026-12-02 against `train_data.jsonl` and `train_data_r2.jsonl`: 0
in train for both. Also confirm the card's `training.data_sha256` is the
sha256 of that same file.

**How the numbers are produced.** `backend/tools/model_eval.py` (#533)
runs the served path (Wolt raw file, dish input, `dish_text`, the ONNX
runtime, `decide`, `compose_menu`) over the test split and over the 130
gold dishes, compares it with the saved PyTorch outputs and the reference
rule, and scores the served rule with 95% Wilson intervals. The commands,
for `--split test` and `--split gold` with `--json-out`, are in
`backend/README.md`, "Scoring the served Keton path"; it exits 1 when a
required check fails. The numbers each row reads are in the JSON it writes:
`served_rule.accuracy` and `served_rule.green_precision` (`hits`, `total`,
`ci95`) and `served_rule.red_called_green`. Run it for the candidate; the
serving bundle's numbers are the ones recorded at its own release.

| # | Check | Pass when | Serving bundle | Candidate | Pass / fail |
|---|---|---|---|---|---|
| 1 | Parity (#515) | The card's `parity.batch_1.passed`, `parity.batch_8.passed` and `parity.tokenizer.passed` are all `true` (the export writes no card otherwise), and `model_eval.py` prints `PASS` on test and on gold: served text equal to the training text, no argmax change, served verdicts equal to the reference | | | |
| 2 | Gold, exact counts: correct | The candidate's correct count out of 130 (`served_rule.accuracy.hits`, split gold) is not lower than the serving bundle's | | / 130 | |
| 3 | Gold, exact counts: red called green | `served_rule.red_called_green` on gold is 0 | | | |
| 4 | Test, intervals: green precision | The candidate's 95% Wilson interval of `served_rule.green_precision` overlaps the serving bundle's or lies above it | | | |
| 5 | Test, intervals: accuracy | `served_rule.accuracy`, by the same rule as row 4 | | | |
| 6 | Text format | The card's `text_format_version` equals `TEXT_FORMAT_VERSION` in `backend/app/model/dish_text.py`, or a new text builder (#521) is released in the same change. The server refuses the bundle otherwise (#551); this row catches it before release | | | |
| 7 | Card fields | Section 2's check prints `missing: none` | | | |
| 8 | Approved dishes | The check above prints `0 in train` | | | |

Rows 7 and 8 have no serving-bundle number; write "n/a". Row 6 is also
enforced by the server since #551: the runtime (`_RuntimeCard` in
`backend/app/model/runtime.py`) refuses a card whose `text_format_version`
is missing or differs from `TEXT_FORMAT_VERSION`, so such a bundle is not
loaded: `/v1/health` reports `model_configured: false`, one
`ketoclub.model` warning names both formats, and every text menu is
answered by the rule engine stamped `notConfigured`. The row
stays in the gate as the early check: it catches the mismatch before the
bundle is published and pinned, rather than at the server's next restart.

**The first release, `keton-0.4`, has no serving bundle.** Only the
absolute checks apply: row 1 (parity), row 3 (no red dish called green on
gold), and rows 6 to 8. Rows 2, 4 and 5 are recorded, not compared, and
its numbers become the baseline the next candidate is compared with. They
are recorded in `docs/KETON_EVAL.md` ("The served rule: first measurement
on test"), which is where the reference numbers come from.

The interval rule of rows 4 and 5 ("overlaps or lies above") is the
issue's reading of "intervals on test" and is still to be confirmed by the
owner (#538). The latency budget is not a gate row; to see that a
candidate stays inside it, rerun `tests/test_model_budget.py` with
`KETON_BUDGET_BUNDLE` set and compare with `docs/KETON_BUDGET.md`.

For `keton-0.4` the inputs exist as measurements, not as a release:
`model_eval.py` printed `PASS` on dev, test and gold (#533,
`docs/KETON_EVAL.md`), and on 2026-12-02 its card had all three parity
flags `true`, text format `1`, no field missing against the example, a
`training.data_sha256` equal to its data file's, and 0 approved dishes in
that file's training rows. The gate as a whole, filled in and signed, is
**not yet exercised**.

## 4. Publish and pin

Where and how a bundle is published is settled in `backend/README.md`,
["Publishing a bundle"](../backend/README.md#publishing-a-bundle-520): a
**private** Hugging Face model repository named `keton` under the owner's
account, the three files `model.onnx`, `tokenizer.json` and
`model_card.json` at its root, and one git tag per version named
`keton-<version>`, never moved or reused. No licence is chosen yet. The
upload commands are in that section; they are not repeated here.

1. **Publish** (once per version, by a person holding a write token): upload
   the three files and tag them `keton-<version>`, as that section says.
   **Not yet exercised.**
2. **Record** on the release issue: the address
   `https://huggingface.co/<account>/keton/resolve/keton-<version>`, the
   sha256 of `model_card.json` (`sha256sum model_card.json`) and the size
   of `model.onnx`. The card records the sha256 of the other two files, so
   this one digest covers all three.
3. **Set** in `backend/.env`, after the owner's sign-off (section 6):

   | Setting | Value |
   |---|---|
   | `MODEL_BUNDLE_URL` | the address of step 2 (read only by the fetch tool) |
   | `MODEL_BUNDLE_VERSION` | `<version>`, the card's `version` |
   | `MODEL_BUNDLE_SHA256` | the sha256 of step 2 |
   | `MODEL_BUNDLE_TOKEN` | a read token for the repository (fetch tool only; a secret, never in git) |
   | `MODEL_BUNDLE_PATH` | the local folder the bundle goes in, e.g. `bundle/keton-<version>` |
   | `CLASSIFIER_ENGINE` | `keton` |
   | `KETON_SOURCES` | the sources Keton answers (default `wolt,tenbis,scan,website`, every source with a converter, #504) |

   One folder per version (`bundle/keton-0.4`, `bundle/keton-0.5`, ...)
   keeps the previous bundle on disk, so a rollback needs no download.
4. **Fetch** the bundle into place: from `backend/`,
   `uv run python tools/fetch_model_bundle.py`. Exit 0 (`ready`) is the only
   pass; the other exit statuses (1 to 6) and what each means are in the
   table in `backend/README.md`, "Pinning and fetching the bundle". The
   fetch against the real repository is **not yet exercised**.
5. **Restart** the server. The settings are read once (`get_settings` is
   cached, `backend/app/config.py`), so a changed pin or switch takes
   effect only on restart; `uvicorn --reload` reloads on code changes, not
   on `.env`. With a pin set, startup verifies the bundle before loading it
   (the card against `MODEL_BUNDLE_SHA256`, then both files against the
   card). With a build-time fetch (#540, not built) this step would be a
   rebuild and a redeploy.
6. **Confirm the version:**

   ```bash
   curl -sS localhost:8000/v1/health
   # ... "model_configured":true,"model_version":"<version>"
   ```

   `model_configured: false` with `CLASSIFIER_ENGINE=keton` means the bundle
   did not load: one `ketoclub.model` warning line in the server log says
   why (for example `keton bundle not loaded: the bundle does not match its
   pin: ...`), and meanwhile every text menu is answered by the rule engine
   stamped `notConfigured`. With `ADMIN_TOKEN` set,
   `GET /v1/admin/metrics` also reports `bundle_version` (#539).

What has run: the pin check has verified the real `keton-0.4` bundle on
one laptop (#520), and the tests drive the fetch tool and the startup check
against a stand-in bundle and a mocked host. Against a published bundle,
steps 3 to 6 are **not yet exercised**.

## 5. Rollback

**Rollback is one setting: `off`.** Since Gemini was removed (#557) no
language model stands behind the kill switch, so nothing else needs to be
set, unset or checked: `off` is always the rule engine. Steps 2 and 3 only
bring the previous bundle back afterwards.

1. **The kill switch (#536).** Set `CLASSIFIER_ENGINE=off` in
   `backend/.env` and restart. No bundle is loaded, `/v1/health` reports
   `"model_configured":false,"model_version":null`, and every text menu is
   answered by the rule engine stamped `notConfigured`, with no cache read
   and no bucket spent. This step needs no download and is the first thing
   to do whenever a released bundle is in doubt. **Not yet exercised** on a
   served bundle.
2. **Point the pin back at the previous bundle.** Set
   `MODEL_BUNDLE_VERSION` and `MODEL_BUNDLE_SHA256` to the previous card's
   version and checksum (recorded on its release issue), and
   `MODEL_BUNDLE_URL` to the previous tag. With one folder per version, also
   point `MODEL_BUNDLE_PATH` back at the previous folder; the fetch tool then
   answers `ready: the pinned bundle is already in place` without a request.
   Otherwise run the fetch tool, which replaces the folder only once the
   previous bundle has been downloaded and verified. Set
   `CLASSIFIER_ENGINE=keton` again only when the previous bundle should
   serve, and restart. An old tag keeps its files after a newer version is
   uploaded, so nothing is deleted to roll back. **Not yet exercised.**
3. **Confirm the version** on `/v1/health`, as in section 4, step 6:
   `"model_version"` is the previous version (or `null` while the kill switch
   is on).
4. **What outlives the rollback:**
   - **The analysis cache.** `analysis_cache` rows live 7 days
     (`ANALYSIS_CACHE_TTL_SECONDS`, `backend/app/config.py`). A Keton row's
     key includes `keton-<version>+<copy fingerprint>` (`cache_model` in
     `backend/app/services/keton_classify.py`), so a row the bad bundle
     wrote is never served under another version or with the kill switch
     on. It stays in the table until it expires and is replaced.

     The copy fingerprint (#551, `backend/app/model/copy_fingerprint.py`)
     is the first 12 hex characters of a sha256 over the bytes of
     `backend/app/keto/vocabulary.json` and `backend/app/model/word_bank.json`,
     the files every reason, waiter line, kitchen question and named word of
     a Keton analysis comes from (the rule vocabulary also gives the verdict
     of each dish whose input did not validate). It is computed when the
     server starts, so a **copy change** (approved wording, a bigger word
     bank, a rule vocabulary change) retires every cached Keton analysis at
     the next restart, with no new bundle version and no `SCHEMA_VERSION`
     bump.
   - **The shared menu store.** `stored_menus.analysis_json` (`StoredMenu`,
     `backend/app/models.py`) is replaced only when a new Keton analysis
     arrives for that venue; a rules answer, which is what the kill switch
     gives, never replaces it. So rows the bad bundle wrote stay, and so
     does the old text after a copy change: the copy fingerprint is in the
     analysis cache's key only, not in `stored_menus`, and the engine stamp
     a row carries names the bundle version alone, so the statement below
     cannot tell a row written before a copy change from one written after.
     No `/v1/admin` route removes them. The statement that lists a version's
     rows (SQLite, the default `DATABASE_URL` `sqlite:///./ketoclub.db`, run
     from `backend/`):

     ```sql
     SELECT source, platform_id, last_seen_at
     FROM stored_menus
     WHERE json_extract(analysis_json, '$.engine.kind') = 'model'
       AND json_extract(analysis_json, '$.engine.model') = 'keton'
       AND json_extract(analysis_json, '$.engine.version') = '<version>';
     ```

     Removing their analysis is one more statement with the same `WHERE`:
     `UPDATE stored_menus SET analysis_json = NULL, score = NULL WHERE ...;`.
     It deletes data, so it waits for the owner's word.
   - **The devices.** A phone or browser keeps an analysis for 24 hours
     (`menuCacheTtl`, `lib/utils/constants.dart`). The server cannot reach
     it; it ages out.
   - **The prediction log (#535).** Every record keeps its
     `bundle_version`, and nothing is deleted on rollback, so statistics
     must be read per version: `tools/prediction_stats.py --export` takes
     `--bundle-version <version>`, and its statistics print per bundle
     version when the records cover more than one (`backend/README.md`,
     "Statistics: `tools/prediction_stats.py`").

## 6. Approval

**The repository owner signs off the gate table before the pin changes.**
The filled-in table of section 3, with the commands run and the candidate's
`model_card.json` sha256, goes on the release's GitHub issue; the owner's
written approval there is the sign-off. Until it exists, no one publishes
the tag for use, sets `MODEL_BUNDLE_VERSION` or `MODEL_BUNDLE_SHA256` to the
candidate, or switches `CLASSIFIER_ENGINE` to `keton` for it.

A rollback needs no prior approval: anyone running the server may use the
kill switch at once, and then tells the owner on the release issue. Going
back to the previous bundle (section 5, step 2) re-pins a bundle the owner
already approved. Clearing `stored_menus` rows waits for the owner.
