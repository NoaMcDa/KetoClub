"""Makes the bundled fonts as small as they can be without losing a letter.

A web page fetches every font before it shows anything. The faces are tried in
the order of lib/theme/app_typography.dart, so a letter that both leading
faces have is never drawn by a face after them. This drops:

* from Noto Sans Hebrew, what Public Sans and Instrument Serif both have;
* from Rubik, that and what Noto Sans Hebrew has;
* from all of them, hinting and glyph names, which Flutter does not use.

Run it from the repository's root after a font changes; a second run changes
nothing. It stops if a letter that some face had would be lost:

    uvx --from fonttools==4.60.1 python tool/subset_fonts.py
"""

import pathlib
import sys

from fontTools import subset
from fontTools.ttLib import TTFont

FONTS = pathlib.Path("assets/fonts")
SPACE = {0x20}


def letters(name: str) -> set[int]:
    return set(TTFont(FONTS / name).getBestCmap())


def keep(name: str, wanted: set[int]) -> None:
    options = subset.Options(hinting=False, glyph_names=False, name_IDs=["*"])
    font = subset.load_font(str(FONTS / name), options)
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=wanted)
    subsetter.subset(font)
    subset.save_font(font, str(FONTS / name), options)


def main() -> None:
    names = sorted(path.name for path in FONTS.glob("*.ttf"))
    before = {name: letters(name) for name in names}
    leading = [before[n] for n in names if n.startswith(("Public", "Instrument"))]
    both = set.intersection(*leading) - SPACE
    hebrew = set().union(*(before[n] for n in names if n.startswith("Noto")))
    for name in names:
        wanted = before[name]
        if name.startswith("Noto"):
            wanted = wanted - both
        elif name.startswith("Rubik"):
            wanted = wanted - both - (hebrew - SPACE)
        keep(name, wanted)
    lost = set().union(*before.values()) - set().union(*map(letters, names))
    if lost:
        sys.exit(f"{len(lost)} letters would be lost: restore the fonts from git")
    print(sum((FONTS / name).stat().st_size for name in names), "bytes")


main()
