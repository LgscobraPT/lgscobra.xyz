#!/usr/bin/env python3
"""Build assets/look/fonts/*.ttf, the headings on the pages of titles.

Each mood of lib/look/title_mood.dart has a font of its own. They come from
Google Fonts, all under the SIL Open Font License 1.1, and are made small here:
one weight, only the letters of European languages, no hints. Whatever else a
name needs, such as Japanese, comes from the font of the system. Several of the
originals have reserved names, so the copies are called "Look Space" and so on.
Their authors are in assets/licenses/LookFonts.txt: a font that changes here
changes there too.

    python3 -m venv /tmp/ftenv && /tmp/ftenv/bin/pip install fonttools
    /tmp/ftenv/bin/python scripts/codegen/build_look_fonts.py
"""

from __future__ import annotations

import io
import urllib.parse
import urllib.request
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

SOURCE = "https://raw.githubusercontent.com/google/fonts/main/ofl/"
TARGET = Path(__file__).resolve().parents[2] / "assets" / "look" / "fonts"

# Mood, file at Google Fonts, and where on its axes a variable font is cut.
FONTS = [
    ("space", "kronaone/KronaOne-Regular.ttf", {}),
    ("fire", "anton/Anton-Regular.ttf", {}),
    ("night", "playfairdisplay/PlayfairDisplay[wght].ttf", {"wght": 700}),
    ("dread", "grenzegotisch/GrenzeGotisch[wght].ttf", {"wght": 600}),
    ("tender", "dmserifdisplay/DMSerifDisplay-Italic.ttf", {}),
    ("playful", "fredoka/Fredoka[wdth,wght].ttf", {"wght": 600, "wdth": 100}),
    ("wonder", "cinzel/Cinzel[wght].ttf", {"wght": 700}),
    ("anime", "reggaeone/ReggaeOne-Regular.ttf", {}),
    ("real", "marcellus/Marcellus-Regular.ttf", {}),
]

LETTERS = [
    *range(0x20, 0x7F),
    *range(0xA0, 0x180),
    *range(0x218, 0x21C),
    *(0x2C6, 0x2DA, 0x2DC),
    *range(0x2010, 0x2027),
    *(0x2030, 0x2039, 0x203A, 0x2044, 0x20AC, 0x2122, 0x2212),
]


def build(mood: str, source: str, axes: dict[str, float]) -> None:
    with urllib.request.urlopen(SOURCE + urllib.parse.quote(source)) as answer:
        font = TTFont(io.BytesIO(answer.read()))
    if "fvar" in font:
        font = instancer.instantiateVariableFont(font, axes)

    options = subset.Options()
    options.layout_features = ["kern", "liga", "mark", "mkmk", "ccmp", "locl", "calt"]
    options.hinting = False
    options.notdef_outline = True
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=LETTERS)
    subsetter.subset(font)

    name = f"Look {mood.capitalize()}"
    plain = name.replace(" ", "")
    names = {1: name, 2: "Regular", 3: f"{plain} (subset)", 4: name, 6: f"{plain}-Regular"}
    for record in font["name"].names:
        if record.nameID in names:
            record.string = names[record.nameID]
    font["OS/2"].usWeightClass = 700

    target = TARGET / f"{mood}.ttf"
    font.save(target)
    print(f"{target.name}: {target.stat().st_size // 1024} KB")


if __name__ == "__main__":
    TARGET.mkdir(parents=True, exist_ok=True)
    for entry in FONTS:
        build(*entry)
