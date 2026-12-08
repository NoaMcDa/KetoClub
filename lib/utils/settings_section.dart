/// A part of the Settings screen a push of the Settings route can open at,
/// passed as the route's `arguments` (issue #592).
///
/// Lives here rather than beside `SettingsScreen` because the widget that
/// pushes it, the first-launch consent banner, sits below the screens in
/// the layer order (architecture.md §5).
enum SettingsSection {
  /// The "What leaves this device" disclosure, expanded and scrolled into
  /// view: the full consent text the banner's Details link stands for.
  consent,
}
