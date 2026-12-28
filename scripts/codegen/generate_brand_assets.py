#!/usr/bin/env python3
"""Render every launcher icon, banner and tile from assets/lgscobra.svg.

Needs: pip install cairosvg pillow
Run from the repository root: python3 scripts/codegen/generate_brand_assets.py
"""

import io
import re
import shutil
from pathlib import Path

import cairosvg
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
SVG = ROOT / "assets/lgscobra.svg"
RES = ROOT / "android/app/src/main/res"
VIEW_W, VIEW_H = 144, 208
NAVY = "#0A1226"
TOP, BOTTOM = (20, 38, 78), (6, 10, 22)


def mark(height: int) -> Image.Image:
    data = cairosvg.svg2png(url=str(SVG), output_height=height, output_width=round(height * VIEW_W / VIEW_H))
    return Image.open(io.BytesIO(data)).convert("RGBA")


def plate(width: int, height: int, share: float = 0.7) -> Image.Image:
    """The mark on the navy gradient, with a soft glow behind it."""
    ramp = Image.new("RGB", (1, 256))
    for y in range(256):
        ramp.putpixel((0, y), tuple(round(a + (b - a) * y / 255) for a, b in zip(TOP, BOTTOM)))
    out = ramp.resize((width, height), Image.BICUBIC).convert("RGBA")
    m = mark(max(8, round(height * share)))
    at = ((width - m.width) // 2, (height - m.height) // 2)
    glow = Image.new("RGBA", out.size, (64, 160, 255, 0))
    glow.paste(m, at, m)
    glow = glow.filter(ImageFilter.GaussianBlur(height * 0.06))
    out = Image.alpha_composite(out, glow)
    out.alpha_composite(m, at)
    return out


def rounded(img: Image.Image, radius: float = 0.22) -> Image.Image:
    scale = 4
    mask = Image.new("L", (img.width * scale, img.height * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, mask.width - 1, mask.height - 1), radius * mask.width, fill=255
    )
    img = img.copy()
    img.putalpha(mask.resize(img.size, Image.LANCZOS))
    return img


def vector(fill: str) -> str:
    """Android vector drawable: the mark inside the adaptive icon's safe circle."""
    path = re.search(r' d="([^"]+)"', SVG.read_text()).group(1)
    s = 64 / VIEW_H
    return f"""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <group
        android:scaleX="{s:.5f}"
        android:scaleY="{s:.5f}"
        android:translateX="{54 - VIEW_W * s / 2:.3f}"
        android:translateY="22">
        <path{fill}
            android:fillType="evenOdd"
            android:pathData="{path}"{'>' if not fill else '/>'}"""


def main() -> None:
    icon = rounded(plate(1024, 1024))
    icon.save(ROOT / "assets/lgscobra.png")

    for name, size in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        icon.resize((size, size), Image.LANCZOS).save(RES / f"mipmap-{name}/ic_launcher.png")
        side = size // 2
        m = mark(side)
        white = Image.new("RGBA", (side, side), (255, 255, 255, 0))
        flat = Image.new("RGBA", m.size, (255, 255, 255, 255))
        white.paste(flat, ((side - m.width) // 2, 0), m.getchannel("A"))
        white.save(RES / f"drawable-{name}/ic_stat_notification.png")
    for name, scale in {"xhdpi": 1, "xxhdpi": 1.5, "xxxhdpi": 2}.items():
        plate(round(320 * scale), round(180 * scale), 0.8).convert("RGB").save(RES / f"drawable-{name}/tv_banner.png")

    gradient = """
            <aapt:attr name="android:fillColor">
                <gradient
                    android:startX="100"
                    android:startY="4"
                    android:endX="30"
                    android:endY="204"
                    android:type="linear">
                    <item android:color="#8BE9FF" android:offset="0" />
                    <item android:color="#4DB8FF" android:offset="0.5" />
                    <item android:color="#2F6BFF" android:offset="1" />
                </gradient>
            </aapt:attr>
        </path>"""
    tail = "\n    </group>\n</vector>\n"
    (RES / "drawable/ic_launcher_foreground.xml").write_text(vector("") + gradient + tail)
    mono = vector('\n            android:fillColor="#FFFFFFFF"')
    (RES / "drawable/ic_launcher_monochrome.xml").write_text(mono + tail)
    for colors in RES.glob("values*/colors.xml"):
        text = colors.read_text()
        text = re.sub(r'(ic_launcher_background">)#\w+', rf"\g<1>{NAVY}", text)
        text = re.sub(r'((?:splash_background|splash_dark)">)#\w+', r"\g<1>#080D1A", text)
        colors.write_text(text)

    icon.save(
        ROOT / "windows/runner/resources/app_icon.ico",
        sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)],
    )
    for tile in (ROOT / "windows/msix/assets").glob("*.png"):
        with Image.open(tile) as old:
            size = old.size
        plate(*size).save(tile)

    for bundle in ("ios/plezy.icon", "macos/plezy.icon"):
        # Icon Composer reads the art by name from icon.json; keep the name.
        art = SVG.read_text()
        (ROOT / bundle / "Assets/plezy-cropped.svg").write_text(art)
        meta = ROOT / bundle / "icon.json"
        meta.write_text(
            re.sub(r'"solid" : "[^"]+"', '"solid" : "srgb:0.03922,0.07059,0.14902,1.00000"', meta.read_text())
            .replace('"scale" : 2,', '"scale" : 3.4,')
        )


if __name__ == "__main__":
    main()
