/// The hosts of the delivery and reservation platforms whose terms forbid
/// copying their content (architecture.md D39; issue #603): Wolt, 10bis,
/// Tabit and Ontopo.
///
/// The website reader never requests a page on one of them while it looks
/// for a restaurant's menu: a link there is skipped as if the page did not
/// have it. The backend's port reads the same list from the golden
/// `vocabulary.json` (`website.platformHosts`), so the two sides skip the
/// same links.
library;

/// The platforms' registrable hosts; a subdomain of one (`cdn.wolt.com`,
/// `pay.tabit.cloud`) is the platform too. `wolt.app.link` is Wolt's own
/// short-link host, which redirects to `wolt.com`.
const List<String> platformHosts = <String>[
  'wolt.com',
  'wolt.app.link',
  '10bis.co.il',
  'tabit.cloud',
  'tabitisrael.co.il',
  'tabitorder.co.il',
  'tabit.us',
  'ontopo.com',
  'ontopo.co.il',
];

/// Whether [uri] points at one of the [platformHosts] or a subdomain of
/// one. Lower-cased and with one trailing dot dropped (`WOLT.com.` is
/// `wolt.com`); a lookalike such as `wolt.com.example` or `notwolt.com`
/// is not a platform.
bool isPlatformLink(Uri uri) {
  var host = uri.host.toLowerCase();
  if (host.endsWith('.')) host = host.substring(0, host.length - 1);
  return platformHosts.any(
    (platform) => host == platform || host.endsWith('.$platform'),
  );
}
