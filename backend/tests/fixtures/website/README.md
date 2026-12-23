# The website reader's pages (D73)

**Synthetic**, hand-written for issue #181 (`architecture.md` D19); each says so
in a leading HTML comment. No real restaurant site has been recorded: they pin
the locator's cases, not any real site's markup. `jsonld_menu.html` carries a
schema.org `Menu` (sections, a nested section, a nameless item, a malformed
block); `menu_link.html` links its menu page from the nav (and a Wolt link that
must not be followed); `hebrew_menu_link.html` says `תפריט` only in a link's
text; `legacy_encoded_menu_link.html` links it only as `תפריט`
percent-encoded in `windows-1255` (`%FA%F4%F8%E9%E8`), which is not UTF-8;
`pdf_link.html` links a menu PDF on a file host beside a wine-list PDF;
`no_menu.html` has none of these; `menu_page_separate_prices.html` (Hebrew) and
`menu_page_inline_prices.html` (English) are the two price layouts
`menu_text` reads, and `menu_page_double_slash_prices.html`
(issue #718) writes each price after a double slash (`name // 28 ₪`);
`dish_column_with_accessibility_pdf.html` (issue #717) is an English homepage
whose only PDF is its accessibility statement and whose Hebrew dishes are set
as a column of names, then a column of their prices. The four `not_a_menu_*.html` pages (issue
#577) are shaped like non-menu sites QA round 1 saw read as menus on
2026-12-08 (an events calendar, a magazine's headlines, a review widget, a
cookbook's table of contents), in invented text; each has priced lines and
none is a menu. Replace or supplement them with real,
redacted pages once a machine can fetch some, and record which sites they came
from.

The `inline_*.html` pages are one small case each. `readings.json` holds, for every
page, the URL it was fetched from and what the reader must read in it. Change it
by hand, together with the reader.
