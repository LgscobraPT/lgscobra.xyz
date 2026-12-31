#!/usr/bin/env python3
"""Prepares the shapes of the app's opening from the logo.

  python3 scripts/codegen/draw_opening.py path/to/syne-latin-700-normal.woff2

Writes
  lib/opening/opening_shapes.dart  the outline of the logo without the gaps in
                                   it, through which the app comes into view, the
                                   widest place inside it, and the letters of
                                   the app's name
  assets/opening/glow.webp         the light around the logo, blurred here once
                                   so that no device has to do it

The letters are outlines from Syne (SIL Open Font License), which the npm
package @fontsource/syne holds. The app does not carry the font itself.

Needs numpy, pillow, scipy, shapely and fonttools with brotli.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

import numpy as np
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw
from scipy import ndimage
from shapely.geometry import Polygon
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parents[2]
NAME = "lgscobra.xyz"
WIDTH, HEIGHT = 144, 208
# How far the light reaches around the logo, in units of the logo.
MARGIN = 72
LIGHT = ((0.0, (139, 233, 255)), (0.5, (77, 184, 255)), (1.0, (47, 107, 255)))


def outlines() -> list[list[tuple[float, float]]]:
    path = re.search(r' d="([^"]+)"', (ROOT / "assets/lgscobra.svg").read_text())[1]
    result = []
    for part in path.split("M")[1:]:
        tokens = re.findall(r"[CLZ]|-?\d+\.?\d*", part)
        points = [(float(tokens[0]), float(tokens[1]))]
        command, i = "L", 2
        while i < len(tokens):
            if tokens[i] in "CLZ":
                command = tokens[i]
                i += 1
                continue
            if command == "L":
                points.append((float(tokens[i]), float(tokens[i + 1])))
                i += 2
                continue
            c = [float(v) for v in tokens[i : i + 6]]
            i += 6
            a = points[-1]
            for k in range(1, 7):
                u = k / 6
                points.append(
                    tuple(
                        (1 - u) ** 3 * a[n] + 3 * (1 - u) ** 2 * u * c[n] + 3 * (1 - u) * u * u * c[n + 2] + u**3 * c[n + 4]
                        for n in (0, 1)
                    )
                )
        result.append(points)
    return result


def silhouette() -> Polygon:
    parts = [Polygon(points).buffer(0) for points in outlines()]
    joined = unary_union([part.buffer(2.6) for part in parts]).buffer(-2.6)
    if joined.geom_type != "Polygon":
        joined = max(joined.geoms, key=lambda part: part.area)
    return Polygon(joined.exterior).simplify(0.06)


def raster(shape: Polygon, scale: float, margin: float) -> np.ndarray:
    image = Image.new("L", (round((WIDTH + 2 * margin) * scale), round((HEIGHT + 2 * margin) * scale)), 0)
    ImageDraw.Draw(image).polygon([((x + margin) * scale, (y + margin) * scale) for x, y in shape.exterior.coords], fill=255)
    return np.asarray(image, dtype=np.float32) / 255


def widest(shape: Polygon) -> tuple[float, float, float]:
    distance = ndimage.distance_transform_edt(raster(shape, 8, 0) > 0.5)
    y, x = np.unravel_index(distance.argmax(), distance.shape)
    return x / 8, y / 8, float(distance.max()) / 8


def glow(shape: Polygon) -> None:
    scale = 1.25
    mask = raster(shape, scale, MARGIN)
    light = sum(weight * ndimage.gaussian_filter(mask, radius * scale) for radius, weight in ((3, 0.5), (9, 0.75), (22, 1.0)))
    light = np.clip(light / light.max() * 1.15, 0, 1)
    # Down to nothing before the border of the picture.
    y, x = np.mgrid[0 : mask.shape[0], 0 : mask.shape[1]]
    edge = np.minimum.reduce([x, y, mask.shape[1] - 1 - x, mask.shape[0] - 1 - y]) / (24 * scale)
    light *= np.clip(edge, 0, 1) ** 2
    place = np.clip((y / scale - MARGIN) / HEIGHT, 0, 1)
    colours = np.stack([np.interp(place, [s for s, _ in LIGHT], [c[n] for _, c in LIGHT]) for n in range(3)], axis=-1)
    pixels = np.dstack([colours, light * 255]).round().astype(np.uint8)
    target = ROOT / "assets/opening/glow.webp"
    target.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(pixels, "RGBA").save(target, quality=82, method=6)
    print(target, f"{target.stat().st_size / 1024:.0f} KB", pixels.shape)


def letters(font_file: str) -> list[tuple[str, float]]:
    """Each letter as a path with y pointing down, on a line of 1000 units an em."""
    font = TTFont(font_file)
    glyphs, names, unit = font.getGlyphSet(), font.getBestCmap(), 1000 / font["head"].unitsPerEm
    result = []
    for letter in NAME:
        glyph = glyphs[names[ord(letter)]]
        pen = SVGPathPen(glyphs, ntos=lambda v: str(v))
        glyph.draw(pen)
        tokens = re.findall(r"[A-Z]|-?\d+\.?\d*", pen.getCommands())
        out, command, x_next, last_x, last_y = [], "M", True, "0", "0"
        for token in tokens:
            if token.isalpha():
                command, x_next = token, True
                out.append({"H": "L", "V": "L"}.get(token, token))
                continue
            value = f"{float(token) * unit:.0f}"
            flipped = f"{-float(token) * unit:.0f}"
            if command == "H":
                last_x = value
                out.append(f"{value},{last_y}")
            elif command == "V":
                last_y = flipped
                out.append(f"{last_x},{flipped}")
            elif x_next:
                last_x, x_next = value, False
            else:
                last_y, x_next = flipped, True
                out.append(f"{last_x},{last_y}")
        text = ""
        for piece in out:
            text += piece if piece.isalpha() or not text or text[-1].isalpha() else " " + piece
        result.append((text.replace("-0,", "0,").replace(",-0", ",0"), glyph.width * unit))
    return result


def main() -> None:
    shape = silhouette()
    x, y, radius = widest(shape)
    glow(shape)
    window = "M" + "L".join(f"{px:.2f},{py:.2f}" for px, py in shape.exterior.coords[:-1]) + "Z"
    lines = [
        "// Written by scripts/codegen/draw_opening.py. Do not change by hand.",
        "",
        "/// The logo's outline without the gaps in it, in the units of assets/lgscobra.svg.",
        "const openingWindow =",
        f"    '{window}';",
        "",
        "/// The middle of the widest place inside [openingWindow], and how far it is from there to the outline.",
        f"const openingWindowMiddle = (x: {x:.2f}, y: {y:.2f}, radius: {radius:.2f});",
        "",
        "/// How far assets/opening/glow.webp reaches beyond the logo on every side, in the same units.",
        f"const openingGlowMargin = {MARGIN}.0;",
        "",
        "/// The letters of the app's name: outline and width, 1000 units an em, y pointing down from the line.",
        "const openingLetters = [",
        *(f"  (path: '{path}', width: {width:.0f}.0)," for path, width in letters(sys.argv[1])),
        "];",
        "",
    ]
    target = ROOT / "lib/opening/opening_shapes.dart"
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text("\n".join(lines))
    print(target, f"{target.stat().st_size / 1024:.0f} KB", "widest", x, y, radius, "points", len(shape.exterior.coords))


if __name__ == "__main__":
    main()
