#!/usr/bin/env python3
"""Render the Coach Says app icon: black "CS" on jersey yellow.

Writes every macOS AppIcon size and the single 1024 iOS/iPadOS icon into
the asset catalog. Needs Pillow.
Usage: python3 tools/make_app_icon.py
"""
import os
from PIL import Image, ImageDraw, ImageFont

YELLOW = (0xFF, 0xD1, 0x00, 255)
BLACK = (0x0B, 0x0B, 0x0B, 255)
FONT = "/System/Library/Fonts/Supplemental/Arial Black.ttf"
OUT = os.path.join(os.path.dirname(__file__), "..", "CoachSays", "CoachSays",
                   "Resources", "Assets.xcassets", "AppIcon.appiconset")


def master(size=1024, full_bleed=False):
    """macOS: rounded body on the 1024 grid. iOS: opaque full-bleed square
    (the system applies the mask)."""
    img = Image.new("RGBA" if not full_bleed else "RGB", (size, size),
                    (0, 0, 0, 0) if not full_bleed else YELLOW[:3])
    d = ImageDraw.Draw(img)
    if not full_bleed:
        # macOS icon grid: 824 pt body centred in 1024, corner radius ~185.
        inset, radius = size * 100 // 1024, size * 185 // 1024
        d.rounded_rectangle([inset, inset, size - inset, size - inset], radius, fill=YELLOW)
    font = ImageFont.truetype(FONT, size * (420 if not full_bleed else 500) // 1024)
    text = "CS"
    l, t, r, b = d.textbbox((0, 0), text, font=font)
    d.text(((size - (r - l)) / 2 - l, (size - (b - t)) / 2 - t), text,
           font=font, fill=BLACK)
    return img


def main():
    big = master()
    for pt in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = pt * scale
            name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
            big.resize((px, px), Image.LANCZOS).save(os.path.join(OUT, name))
    master(full_bleed=True).save(os.path.join(OUT, "icon_ios_1024.png"))
    print("wrote icons to", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
