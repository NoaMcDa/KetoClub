# Flow tests (`integration_test/flows/`)

A flow test walks one whole journey through the real app over faked services.
The rules are in `FLOW_TEST_CONVENTIONS.md`. Its sample code names screens that
do not exist: follow the rules, not the samples.

- **A web flow test's imports** are files in the same folder or `package:`
  imports. `flutter drive` compiles from the test's own folder, so `../` does not
  resolve. Only `flutter drive` finds this mistake: `flutter test` and
  `flutter build web` both pass. This is why `flow_support.dart` repeats a few of
  the fakes.
- CI runs the flows in four shards, each one compile, one app process and one
  browser tab (`tool/flow_shard.sh`). A flow file is named `*_flow_test.dart`, or
  it never runs. A flow leaves nothing behind for the next one, screen size
  included.
- **A `ListView` and a sliver build only what is near the screen**, so
  `find.text` finds nothing further down, and a sliver wholly below the screen is
  offstage. Scroll first, or set a taller screen and reset it when the test ends.
- **`pumpAndSettle` never returns while a loader is on screen** (D29). Pump single
  frames until the wait is over, then settle.
- The app opens on the map. A flow about the page with the other ways to open a
  menu starts with `pumpAppOnExplore` and returns with `backToExplore`
  (`flow_support.dart`, D44). The map's own switch reads "Map" like the tab, so
  look for it inside `MapScreen`.
- `flutter test integration_test/flows/<file> -d flutter-tester` is the quick
  run. The run in a browser is CI's.
