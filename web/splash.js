// Removes the loading splash (splash.css) once Flutter has painted: Flutter
// dispatches `flutter-first-frame` on window after its first frame. A file,
// not an inline <script>, so the page's Content-Security-Policy needs no
// 'unsafe-inline' (#707, architecture.md D60). Loaded before
// flutter_bootstrap.js and without `async`, so the listener is in place
// before the first frame can come.
window.addEventListener('flutter-first-frame', function () {
  var splash = document.getElementById('splash');
  if (splash) splash.remove();
});
