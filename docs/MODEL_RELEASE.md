# Releasing a Keton bundle (#538)

Once the backend serves Keton, a new bundle changes verdicts for every user
of that backend at once, with no app release. This runbook says how a bundle
is named, what its model card must hold, the gate a candidate must pass, how
it is published and pinned, how to go back, and who approves. App builds are
in `docs/RELEASE.md`.

**The runbook has been run end to end once, for `keton-0.5.1`, on
2026-12-10** (section 7 and `docs/KETON_0_5_1.md`): the gate filled in and
signed off, the bundle published and fetched back, the pin moved, the
version confirmed on `/v1/health`, and a rollback rehearsed. Every step ran
against a backend started locally from `backend/` on one desktop: there is
still no hosted backend (#109, `docs/RELEASE.md` §3). A step marked **not
yet exercised** has never been run by anyone; treat its commands as the
design, and correct this page the first time one of them disagrees with
reality.

Only the fp32 bundle exists and only fp32 is served (the loader refuses any
other `precision`). An int8 graph is being measured for a possible on-phone
use (#508); it is not a served bundle, and the gate has no quantisation
check.

## 1. Naming and versions

- A bundle is named `keton-<version>`, where `<version>` is the card's
  `version`. The first is `keton-0.4`; the one serving now is
  `keton-0.5.1` (section 7).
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

`missing: none` is a pass. Run on the `keton-0.5.1` card on 2026-12-09 and
again on the fetched card on 2026-12-10: `missing: none`.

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
| 9 | A red dish shown green | On every labelled set no bundle trains on, and on all of them together, the candidate does not show significantly more red dishes green than the serving bundle: an exact one-sided sign test on the dishes where the two differ, p ≥ 0.05 (below) | of red | of red | |

**The interval rule of rows 4 and 5 is confirmed.** "The candidate passes
when its 95% Wilson interval overlaps the serving bundle's or lies above
it" was the issue's reading of "intervals on test" (#538); the owner
confirmed it as written on 2026-12-10, with the `keton-0.5.1` gate table.

**Row 9, a red dish shown green** (added for `keton-0.5.1`). Keton 0.5
passed rows 1 to 8 and still showed 8 sugary drinks green on the 10bis
sample where 0.4 showed 1 (`docs/KETON_0_5_ENGLISH.md`). No row could see
it: row 3 counts on gold, which has no drink, and an interval on the 2,644
test dishes does not move when a handful more red dishes turn green.

- **The measure.** For one bundle and one labelled set: the number of dishes
  labelled red (`nonKeto`) that the served path shows green (`orderAsIs`),
  counted per dish. "Shown" is the verdict the app receives (dish text, the
  ONNX runtime, `decide`, the guards, `compose_menu`). An unsure dish is
  shown yellow, and a dish set aside as not a dish is not shown, so neither
  counts.
- **The sets.** Every set whose labels exist and that no bundle trains on.
  For `keton-0.5.1`: the Hebrew test split (2,644 dishes, 1,459 red), #504's
  10bis and website samples (100 each; 60 and 35 red), #550's English 100
  (45 red) and the 468 held-out plain drinks labelled for 0.5.1 (295 red):
  3,412 dishes, **1,894 of them red**. Gold stays in row 3.
- **The comparison.** Both bundles are scored on the same dishes. *New* are
  the red dishes the candidate shows green and the serving bundle does not;
  *fixed* are the reverse. The row fails when `new` is larger than chance
  allows: p = P(X ≥ new) for X ~ Binomial(new + fixed, ½), p < 0.05, on any
  one set or on all sets together. With nothing fixed, 5 new dishes fail
  and 4 pass.
- **Every new dish is listed by id** with the filled-in table, with its
  item type, so the sign-off reads them even when the row passes.
- **How it is produced.** `gate_row_measure.py` writes each bundle's
  verdict per dish and `gate_row_compare.py` the counts and p. Both are
  under `ml/tags_051/scripts/` on the owner's machine, with their output in
  `ml/tags_051/gate/`; they are not in git, and they print ids and numbers,
  never dish text.
- **The threshold** is the one the 0.5.1 round proposed
  (`ml/tags_051/GATE_ROW.md`) and the one applied in the table the owner
  signed off on 2026-12-10. "Not one more than the serving bundle" was
  weighed and not taken: which two or three test dishes a model gets wrong
  moves between any two trainings.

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
on test"), which is where the reference numbers come from. Row 9 did not
exist then; 0.4's counts for it were measured when 0.5.1 was scored.

The latency budget is not a gate row; to see that a candidate stays inside
it, rerun `tests/test_model_budget.py` with `KETON_BUDGET_BUNDLE` set and
compare with `docs/KETON_BUDGET.md`. The test fails only past three times
the recorded median, so on a busy machine also time the serving bundle in
the same run and compare the two (as was done for `keton-0.5.1`,
`docs/KETON_0_5_1.md`, "Latency").

For `keton-0.4` the inputs exist as measurements, not as a release:
`model_eval.py` printed `PASS` on dev, test and gold (#533,
`docs/KETON_EVAL.md`), and on 2026-12-02 its card had all three parity
flags `true`, text format `1`, no field missing against the example, a
`training.data_sha256` equal to its data file's, and 0 approved dishes in
that file's training rows.

**The gate was first filled in and signed for `keton-0.5.1`**: all nine
rows passed against `keton-0.4` on 2026-12-09, and the owner signed the
table off on 2026-12-10. The filled-in table is in `docs/KETON_0_5_1.md`.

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
   Done twice: `keton-0.4` on 2026-12-08 and `keton-0.5.1` on 2026-12-10.
   The second upload replaced the files at the head of `main`; the
   `keton-0.4` tag still serves the 0.4 files. Tag the commit the upload
   returned rather than "the head of `main`" when anything else may be
   pushed in between (`huggingface-cli tag ... --revision <commit>`).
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

   One folder per version (`bundle/keton-0.4`, `bundle/keton-0.5.1`, ...)
   keeps the previous bundle on disk, so a rollback needs no download.
4. **Fetch** the bundle into place: from `backend/`,
   `uv run python tools/fetch_model_bundle.py`. Exit 0 (`ready`) is the only
   pass; the other exit statuses (1 to 6) and what each means are in the
   table in `backend/README.md`, "Pinning and fetching the bundle". Run
   against the real repository on 2026-12-10 for `keton-0.5.1`: it
   downloaded the three files (598 MB) into `bundle/keton-0.5.1`, they hash
   to the card's digests and to the files the export wrote, and a second run
   answers `ready: the pinned bundle is already in place`.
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
one laptop (#520), the tests drive the fetch tool and the startup check
against a stand-in bundle and a mocked host, and on 2026-12-10 steps 1 to 6
ran for `keton-0.5.1` against the published bundle, with the settings given
as environment variables to a backend started locally on a port of its own
(section 7). A hosted backend, and a pin written in a `backend/.env` that
someone else's server reads, are **not yet exercised**: there is no such
server.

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
   to do whenever a released bundle is in doubt. Rehearsed on 2026-12-10
   (section 7).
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
   uploaded, so nothing is deleted to roll back. Rehearsed on 2026-12-10
   with the 0.4 folder already on disk (section 7); a rollback that has to
   download the previous tag is **not yet exercised**.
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

For `keton-0.5.1` the owner gave the sign-off on her decision page on
2026-12-10 (00:42, Israel time): switch from Keton 0.4 to Keton 0.5.1, and
keep the interval rule of rows 4 and 5 as written. It is recorded in
`architecture.md` D43; recording it on #538 is left to the owner (the
release wrote nothing to GitHub).

## 7. Released bundles

| Version | Published | Tag | `MODEL_BUNDLE_SHA256` (sha256 of `model_card.json`) | `model.onnx` | Status |
|---|---|---|---|---|---|
| 0.4 | 2026-12-08 | `keton-0.4` | `5902f90009a254696caa1892c3af237ff5acd897383ac20318839dbd57ec3558` | 563,156,934 bytes | The previous bundle: the rollback target, kept on disk as `bundle/keton-0.4` |
| 0.5.1 | 2026-12-10 | `keton-0.5.1` | `c4d2655581b2bd19a6d7be3ddd2a5d850c0412437585e7ba662171b93111ed8f` | 563,156,934 bytes, sha256 `db06c6b6232a9442d245812d1669b8e339c08f5d24e8274a4e45800215cd4f18` | **Serving** since 2026-12-10 |

Both are in the owner's private Hugging Face repository `keton`, at
`https://huggingface.co/<account>/keton/resolve/keton-<version>`. The two
bundles share one `tokenizer.json` (sha256 `becd1e4f…27bcf`). Keton 0.5
(`docs/KETON_0_5_ENGLISH.md`) was never published or pinned.

**The 0.5.1 release, 2026-12-10**, on one Windows desktop, against a backend
started from `backend/` on port 8107 with a sqlite file of its own:

1. Gate: nine rows passed on 2026-12-09 (`docs/KETON_0_5_1.md`); signed off
   as above. Before publishing, the card check printed `missing: none` and
   the server's own pin check (`verify_bundle`) accepted the folder.
2. Publish: the three files uploaded with the commit message `keton-0.5.1`
   and that commit tagged `keton-0.5.1`; the tag resolves to it (repository
   commit `9c604b45`), and `keton-0.4` still resolves to the 0.4 commit
   (`83ada8d0`) with the 0.4 card (`5902f900…3558`). The repository was
   checked to be private after the upload.
3. Fetch: the fetch tool downloaded the tag into `bundle/keton-0.5.1` and
   answered `ready` (section 4, step 4).
4. Pin, restart, confirm: `/v1/health` answered
   `"model_configured":true,"model_version":"0.5.1"`, and an invented
   11-dish Hebrew menu (four headings; not kept) sent to
   `POST /v1/text-menu` came back stamped
   `{"kind":"model","model":"keton","version":"0.5.1"}`, cache `miss`, in
   1.4 s (3 green, 4 yellow, 4 red; the same request again: cache `hit`,
   0.5 s).
5. **Rollback, rehearsed** on the same port, each step a restart:

   | Step | Settings | `/v1/health` | The same menu |
   |---|---|---|---|
   | The kill switch | `CLASSIFIER_ENGINE=off` | `"model_configured":false,"model_version":null` | rules, `notConfigured`, cache `bypass` |
   | Back to 0.4 | path, version and checksum of 0.4, `keton` | `"model_version":"0.4"` | Keton 0.4, cache `miss` (the 0.5.1 row was not served) |
   | Forward again | path, version and checksum of 0.5.1 | `"model_version":"0.5.1"` | Keton 0.5.1, cache `hit` (its own row of step 4) |

   From start to "startup complete": 4.0 s with the switch off, 7.6 s for
   0.4, 8.4 s for 0.5.1 (the pin check hashes the 563 MB graph first). The
   fetch tool was not needed: both folders were on disk. The rules answer of
   the kill-switch step differed from Keton's on the same menu (3 green,
   3 yellow, 5 red), as it should.
6. Latency: `tests/test_model_budget.py` passed with each bundle, and the
   two timed side by side in one process (60 dishes, 10 runs each,
   alternated) had medians of 11.50 s (0.4) and 11.00 s (0.5.1) with the
   machine about 84% busy with other work (`docs/KETON_0_5_1.md`,
   "Latency").

Not done by this release: nothing was deployed, because nothing is hosted;
`stored_menus` rows and prediction-log records written under 0.4 stay as
they are (section 5, step 4).
