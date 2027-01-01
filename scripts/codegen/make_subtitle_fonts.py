#!/usr/bin/env python3
"""Make the fonts of the subtitle styles: assets/subtitle_fonts/*.ttf.

Each style of the gallery (lib/services/subtitle_looks.dart) is written in a
typeface of its own, cut down from an open one (SIL Open Font License) of
Google Fonts. What is done to every one of them, and why:

* Renamed to ``lgscobra <style>``. The licence asks for another name on a
  changed font, and libass finds a font by its family name alone.
* One weight, declared as the regular one (400). libass picks among the fonts
  of a family by weight, and the bundled Noto joins every family to draw what
  the typeface lacks (lib/mpv/font_loader.dart); see there for why 400.
* Cut to Latin, Greek and Cyrillic, without hinting: a few dozen kilobytes.
* One height for all. libass takes ``sub-font-size`` as the height of a line
  (usWinAscent + usWinDescent), Flutter as the size of the em. Here both are
  the same number, chosen so that the small letters of every typeface are as
  tall as those of the usual subtitle font. A style can therefore be changed
  without the size moving, and the app can draw the same thing as the player.

Usage
-----
    python3 -m venv /tmp/ftenv && /tmp/ftenv/bin/pip install fonttools
    /tmp/ftenv/bin/python scripts/codegen/make_subtitle_fonts.py

Needs the network: the sources are fetched from a pinned commit of
google/fonts, along with their licences.
"""

from __future__ import annotations

import io
import re
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

from fontTools.pens.boundsPen import BoundsPen
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/subtitle_fonts"
LICENCES = ROOT / "assets/licenses/SubtitleFonts.txt"
COMMIT = "d50d12f162efc7bde4ce60f64b03949c56c9f317"
SOURCE = f"https://raw.githubusercontent.com/google/fonts/{COMMIT}/ofl"

# The small letters of Go Noto Current-Regular, as a share of its line.
SMALL_LETTERS = 536 / (1124 + 395)

UNICODES = [
    *range(0x20, 0x7F),
    *range(0xA0, 0x250),  # Latin-1, Extended A and B
    *range(0x2B0, 0x370),  # Modifiers and combining marks
    *range(0x370, 0x530),  # Greek and Cyrillic
    *range(0x1E00, 0x1F00),  # Latin Extended Additional
    *range(0x2000, 0x2070),  # Punctuation
    *range(0x20A0, 0x20D0),  # Currency
    0x2116, 0x2122, 0x2190, 0x2191, 0x2192, 0x2193, 0x2212, 0x266A, 0x266B,
]


@dataclass(frozen=True)
class Face:
    style: str
    path: str
    axes: dict[str, float] = field(default_factory=dict)
    # Larger than the usual font, where a typeface reads smaller than it is.
    size: float = 1.0


FACES = [
    Face("cinema", "jost/Jost[wght].ttf", {"wght": 500}),
    Face("anime", "mplusrounded1c/MPLUSRounded1c-ExtraBold.ttf"),
    Face("neon", "quicksand/Quicksand[wght].ttf", {"wght": 700}),
    Face("arthouse", "librefranklin/LibreFranklin-Italic[wght].ttf", {"wght": 600}),
    Face("whisper", "figtree/Figtree[wght].ttf", {"wght": 500}),
    Face("clear", "atkinsonhyperlegiblenext/AtkinsonHyperlegibleNext[wght].ttf", {"wght": 600}),
    Face("comic", "comicrelief/ComicRelief-Bold.ttf"),
    Face("typewriter", "courierprime/CourierPrime-Bold.ttf"),
    Face("storybook", "alegreya/Alegreya[wght].ttf", {"wght": 600}),
    Face("arcade", "jersey15/Jersey15-Regular.ttf", size=1.12),
    Face("karaoke", "baloo2/Baloo2[wght].ttf", {"wght": 800}),
]


def fetch(path: str) -> bytes:
    with urllib.request.urlopen(f"{SOURCE}/{urllib.parse.quote(path)}") as answer:
        return answer.read()


def small_letters(font: TTFont) -> int:
    declared = getattr(font["OS/2"], "sxHeight", 0)
    if declared:
        return declared
    glyphs = font.getGlyphSet()
    pen = BoundsPen(glyphs)
    glyphs[font.getBestCmap()[ord("x")]].draw(pen)
    return round(pen.bounds[3])


def rename(font: TTFont, style: str) -> None:
    family = f"lgscobra {style}"
    table = font["name"]
    keep = {0, 9, 13, 14}  # Copyright, designer, licence and its address.
    table.names = [r for r in table.names if r.nameID in keep and r.platformID == 3]
    for name_id, text in {
        1: family,
        2: "Regular",
        3: f"1.0;LGSC;lgscobra-{style}",
        4: family,
        5: "Version 1.0",
        6: f"lgscobra-{style}",
    }.items():
        table.setName(text, name_id, 3, 1, 0x409)


def set_height(font: TTFont, size: float) -> None:
    os2, hhea = font["OS/2"], font["hhea"]
    line = round(small_letters(font) / (SMALL_LETTERS * size))
    # The share of the line above the letters' foot is that of the typeface.
    above = os2.usWinAscent / (os2.usWinAscent + os2.usWinDescent)
    ascent = round(line * above)
    descent = line - ascent
    font["head"].unitsPerEm = line
    os2.usWinAscent, os2.usWinDescent = ascent, descent
    os2.sTypoAscender, os2.sTypoDescender, os2.sTypoLineGap = ascent, -descent, 0
    hhea.ascent, hhea.descent, hhea.lineGap = ascent, -descent, 0


def make(face: Face) -> tuple[bytes, str]:
    """The font, and who holds the copyright of what it was made from."""
    font = TTFont(io.BytesIO(fetch(face.path)), recalcTimestamp=False)
    copyright = font["name"].getDebugName(0)
    if "fvar" in font:
        # Axes that are not named stay at their default.
        instantiateVariableFont(font, {a.axisTag: face.axes.get(a.axisTag) for a in font["fvar"].axes}, inplace=True)

    options = Options()
    options.hinting = False
    options.layout_features = ["kern", "mark", "mkmk", "ccmp", "locl", "liga"]
    options.name_IDs = ["*"]
    options.notdef_outline = True
    options.recalc_timestamp = False
    subsetter = Subsetter(options)
    subsetter.populate(unicodes=UNICODES)
    subsetter.subset(font)
    font.reader and font.ensureDecompiled()

    rename(font, face.style)
    set_height(font, face.size)
    os2 = font["OS/2"]
    os2.usWeightClass = 400
    os2.fsSelection = (os2.fsSelection & ~0b1000100001) | (1 << 6)
    font["head"].macStyle = 0
    font["post"].italicAngle = 0
    if "STAT" in font:
        del font["STAT"]

    made = io.BytesIO()
    font.save(made)
    return made.getvalue(), copyright


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    notice = ["The lettering of the subtitle styles, cut down and renamed from:", ""]
    for face in FACES:
        data, copyright = make(face)
        (OUT / f"{face.style}.ttf").write_bytes(data)
        name = re.split(r"[-\\[.]", face.path.split("/")[1])[0]
        notice.append(f"lgscobra {face.style}: {name}. {copyright}")
        print(f"{face.style}: {len(data)} bytes")
    # The terms are the same for all of them, below each one's first lines.
    terms = fetch("jost/OFL.txt").decode()
    terms = terms[terms.index("This Font Software is licensed under the SIL Open Font License") :]
    LICENCES.write_text("\n".join([*notice, "", terms.replace("\r\n", "\n").strip(), ""]))


if __name__ == "__main__":
    main()
