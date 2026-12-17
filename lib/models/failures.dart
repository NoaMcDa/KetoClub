/// Why a menu could not be fetched from a restaurant platform
/// (architecture.md §10).
enum MenuFetchFailureReason {
  /// The adapter hit a socket or DNS error. Shown as "No connection.
  /// Showing the cached menu from {date}." when a cached menu exists.
  offline,

  /// The adapter ran in a browser, where the site's missing CORS headers
  /// make the browser refuse the request before any response is seen
  /// (architecture.md §13): a restaurant's own website read with no
  /// KetoClub backend to fetch it (D19). Kept apart from [offline] because
  /// the way out differs: no retry will help; the Scan tab will. Wolt and
  /// 10bis answer [platformNotRead] instead, on every device (D61). Shown
  /// as "KetoClub cannot open {platform} menus in a web browser. …",
  /// naming no phone app, since none is released (issue #604).
  blockedByBrowser,

  /// The adapter got a 404. Shown as "Venue not found on {platform}.
  /// Check the link."
  notFound,

  /// The adapter got a non-JSON or unexpectedly shaped body. Shown as
  /// "{platform} changed its menu format. Please report this."
  platformChanged,

  /// The repository was asked to read a site with no adapter for it.
  /// Shown as "KetoClub cannot read menus from this site yet."
  unsupportedSource,

  /// The adapter was configured with a proxy base (architecture.md D11,
  /// `backend_plan.md` §4.1) and could not reach KetoClub's own backend —
  /// a socket or DNS error talking to it, never a status Wolt itself
  /// returned. KetoClub's own backend could not be reached; only possible
  /// when a proxy base is configured. Shown as "KetoClub's server could not
  /// be reached, so the menu could not be read."
  backendUnreachable,

  /// KetoClub's own backend answered, but with a server error (a 5xx whose
  /// body names no reason this client knows): the server, or a proxy in
  /// front of it, is down or overloaded for now. Kept apart from
  /// [backendUnreachable], where no answer came at all (issue #608), and
  /// treated exactly like it everywhere else: a fallback chain tries the
  /// device's own reader, and the user may retry. Shown as "KetoClub's
  /// server is unavailable right now, so the menu could not be read. Try
  /// again in a minute."
  backendUnavailable,

  /// The repository was asked for a menu the user supplied as text
  /// (`MenuSource.scan`) and its cache no longer holds it — a scan has no
  /// platform to fetch from again (architecture.md D18). Shown as "This
  /// pasted menu is no longer saved on this device. Paste it again."
  scanNotSaved,

  /// A restaurant website was read, but no menu KetoClub can read was found
  /// on it: no JSON-LD menu, no menu page or PDF link, and no priced dish
  /// list in the page's own text — or the only text there was reversed
  /// Hebrew (architecture.md D19). Shown as "KetoClub could not find a menu
  /// it can read on {site}."
  menuNotFound,

  /// The website asks automated readers not to read the page: its
  /// `robots.txt` disallows KetoClub, or the page opts out of AI use
  /// (`noai`, `tdm-reservation`). Nothing is fetched past the refusal
  /// (D19). Shown as "{site} asks apps like KetoClub not to read its
  /// pages, so KetoClub does not."
  disallowedByRobots,

  /// The website builds its page with JavaScript only, which KetoClub does
  /// not run (D19). Shown as "{site} only shows its menu with JavaScript,
  /// which KetoClub cannot read yet."
  jsOnlyPage,

  /// The website itself could not be reached (no such host, a refused or
  /// broken connection), timed out or answered with a server error, while
  /// KetoClub's own backend (web) was fine (D19). It may pass, so the menu
  /// screen offers Try again. Shown as "KetoClub could not reach {site}:
  /// the site did not answer. Check the address and try again later, …".
  websiteUnreachable,

  /// The website answered and turned the reader away (issue #617): a 401,
  /// 403, 429 or 451, or a bot protection's challenge in place of the page
  /// or its `robots.txt` (`siteRefused` on the wire). Asking again gets
  /// the same answer, so no Try again is offered. Shown as "{site} turned
  /// KetoClub's request away, …".
  websiteRefused,

  /// The page or PDF is larger than KetoClub reads (D19). Shown as "The
  /// menu on {site} is too large for KetoClub to read."
  websiteTooLarge,

  /// KetoClub already read this site several times in the last minute,
  /// and spaces its requests to any one site (D19): the backend's
  /// per-site budget, `siteRateLimited` on the wire. Shown as "KetoClub
  /// read {site} a moment ago. Wait a minute, then try again."
  websiteRateLimited,

  /// KetoClub's backend refused the request because this install sent
  /// too many in the last minute: its per-install budget, a 429
  /// `rateLimited` (issue #284). Kept apart from [websiteRateLimited],
  /// which is the site's budget, not this device's. Shown as "KetoClub's
  /// server has had many requests from this device in the last minute.
  /// Wait a minute, then try again."
  backendRateLimited,

  /// The website's menu is a PDF, and only KetoClub's server reads a PDF:
  /// its reader could not read this one, the request was not allowed, or
  /// no dish was found (D19, D33). `MenuFetchFailed.pdfFailure` names why
  /// when it is known, and the copy says it (issue #284): "The menu on
  /// {site} is a PDF, which only KetoClub's server can read. {why}". With
  /// no known cause it is "The menu on {site} is a PDF, which only
  /// KetoClub's server can read, and it could not be read now. Try again
  /// later."
  websitePdfUnread,

  /// The venue is a shop, not a restaurant: Wolt answered its assortment
  /// with `loading_strategy: partial`, the products of a supermarket or
  /// pet shop loaded per category, not a menu (issue #476). Shown as
  /// "{platform} lists this place as a shop, not a restaurant, so there is
  /// no menu for KetoClub to read."
  notARestaurant,

  /// A restaurant website's page answered 404 or 410: the address names no
  /// page there (issue #637). Kept apart from [notFound], whose copy names
  /// a venue missing from a platform, and from [menuNotFound], where the
  /// page was read and held no menu. Asking again gets the same answer, so
  /// the page offers "Paste or scan a menu" first. Shown as "Page not found
  /// on {site}. Check the address."
  websitePageNotFound,

  /// The venue is on a delivery platform KetoClub does not read, Wolt or
  /// 10bis, on any device (architecture.md D61): nothing was sent. Kept
  /// apart from [blockedByBrowser], which is a browser's limit on a
  /// restaurant's own website, while this is KetoClub's choice and the
  /// same on a phone and in a browser. No retry will help; the Scan tab or
  /// the restaurant's own website will. Shown as "KetoClub does not open
  /// {platform} menus. …".
  platformNotRead,

  /// A menu the map opened by its restaurant's place (`place/<id>`,
  /// `isPlaceRef`; issues #736, #738), read from KetoClub's shared menu
  /// store: the store holds no menu for that restaurant any more (its
  /// restaurant read answered 404 `restaurantNotFound` under either of
  /// the store's sources). Asking again gets the same answer. Shown as
  /// "This restaurant's menu is no longer on KetoClub's map."
  placeMenuNotFound,

  /// A menu the map opened by its restaurant's place, in a build with no
  /// KetoClub backend: there is no store to read it from, and nothing was
  /// sent (issues #736, #738). Kept apart from [backendUnreachable], where
  /// a server was asked. Shown as "This menu comes from KetoClub's map,
  /// which this version of the app cannot open."
  placeMenuNoServer,

  /// A menu the map opened by its restaurant's place: KetoClub's backend
  /// answered, but not with a stored menu this build reads (a body of
  /// another shape, or a refused request; issues #736, #738). A server
  /// error is [backendUnavailable] instead. Shown as "KetoClub's server
  /// sent this restaurant's menu in a form this version of the app cannot
  /// read."
  placeMenuUnreadable,
}

/// Why menu analysis could not be produced, or fell back to the rules
/// engine (architecture.md §6.2, §10).
enum MenuAnalysisFailureReason {
  /// Keton is not available: this build has no backend URL, or KetoClub's
  /// server says it cannot do the work (a 503, or a 502 from its page
  /// reader). The router falls back to the rules engine; the user sees
  /// "Keton is not available on this build or server. Showing rule-based
  /// results."
  notConfigured,

  /// No network route was found — by the device's connectivity
  /// pre-check, or by the server talking to a platform. The router falls
  /// back to the rules engine; the user sees "Offline.
  /// Showing rule-based results."
  offline,

  /// The request to KetoClub's server waited past its 120-second budget.
  /// The router falls back to the rules engine; the user sees "KetoClub's
  /// server took too long to answer. Showing rule-based results."
  timeout,

  /// This install used up its budget on KetoClub's server (the server
  /// answered 429). The router falls back to the rules engine; the user
  /// sees "This device has reached KetoClub's analysis limit for now.
  /// Showing rule-based results."
  rateLimited,

  /// The server answered another error status, or its reply could not be
  /// read. The router falls back to the rules engine; the user sees
  /// "KetoClub's analysis failed ({detail}). Showing rule-based
  /// results."
  badResponse,

  /// The menu has no dish to analyse, or a scan was read and none was
  /// found. The only reason with no rules fallback; the user sees
  /// "KetoClub could not identify any dishes on this menu."
  noDishesFound,

  /// KetoClub's server could not be reached — a socket or DNS error
  /// before any HTTP status was received. Never sent by the server
  /// itself. The router falls back to the rules engine; the user sees
  /// "KetoClub's server could not be reached. Showing rule-based
  /// results."
  backendUnreachable,

  /// The user has not allowed analysis in Settings. Client-only: the
  /// server is never asked, and the user can fix it themselves. The
  /// router falls back to the rules engine; the user sees "Allow AI
  /// analysis in Settings to analyse this menu. Showing rule-based
  /// results."
  consentWithheld,

  /// The analysis service was busy or down: KetoClub's server said so
  /// (issue #485). Not a defect in the reply, so it is not [badResponse].
  /// The router falls back to the rules engine; the user sees
  /// "KetoClub's server is busy right now. Showing rule-based results.
  /// Try again in a minute."
  unavailable,

  /// KetoClub's server refused the request as too large: HTTP 413
  /// (architecture.md D35). The app keeps every scan page under the
  /// server's cap, so this means the two disagree (an older app, or a
  /// server configured with a smaller limit), or a menu too long to send.
  /// Not [backendUnreachable]: the server answered. The router falls back
  /// to the rules engine for a menu; a scan has no fallback, and the Scan
  /// tab says the pages are too large to send.
  tooLarge,

  /// The menu is written in a language no engine answers yet (D40, issue
  /// #579): today English, by the script most of its dishes use
  /// (`menuLanguageOf`). Decided on the device before anything is sent, and
  /// by KetoClub's server (422 `unsupportedLanguage`) for a menu it read
  /// itself. No rules fallback and no Retry: the user sees "This menu is
  /// in English. KetoClub reads Hebrew menus only for now, so it shows no
  /// verdicts." and the menu unjudged.
  unsupportedLanguage,

  /// The menu is written in a language other than Hebrew and English
  /// (issue #632): most of its dishes hold letters, none of them Hebrew,
  /// and not most of them Latin (`MenuLanguage.other`: Russian, Arabic).
  /// Treated as [unsupportedLanguage] in every way but its copy, which
  /// does not say "English": decided on the device, and by KetoClub's
  /// server as 422 `otherLanguage`.
  otherLanguage,
}
