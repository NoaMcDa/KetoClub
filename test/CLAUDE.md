# Unit, widget and architecture tests (`test/`)

`test/` mirrors `lib/`. The rules are in `UNIT_TEST_CONVENTIONS.md`. Its sample
code names screens and workflow files that do not exist: follow the rules, not
the samples.

- No test makes a network call. The fakes are in `test/fakes/`.
- The lints are the same as in `lib/`: 80 columns, and a doc comment on every
  public member.
- **A `ListView` and a sliver build only what is near the screen.** A widget
  further down is not in the tree, and `find.text` finds nothing. Scroll to it
  first, or give the test a taller screen. A sliver wholly below the screen counts
  as offstage even when its children are built: pass `skipOffstage: false`, or
  scroll it into view.
- **`pumpAndSettle` never returns while a loader is on screen**, because the
  loader and the skeletons move forever (D29). Pump single frames while the wait
  is open, release it, then settle.
- `material.dart` exports its own `MenuController`. Import it with
  `hide MenuController` where the test needs ours.
- Every fixture menu is invented, in the shape of a real reply
  (`test/fixtures/README.md`). Never commit a recorded one.
- `golden/golden_drift_test.dart` fails when the committed golden files differ
  from a fresh export. Regenerate them with the golden steps in `/CLAUDE.md`,
  never by hand.
- `test/fixtures/diet/` is written by the backend's tests, because the diet rules
  start in Python (D64).
- `architecture/` holds the import order, the names each file may use and the
  forbidden names. When one fails, change the code. Change the test only when the
  rule itself has changed.
