#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Draws the Android launcher icon: Leland's treble clef in the default accent colour (D345). Needs Pillow.
#   mipmap-xxxhdpi/ic_launcher_foreground.png  the adaptive icon's foreground (mipmap-anydpi-v26/ic_launcher.xml; the
#                                              background is the gradient in drawable/ic_launcher_background.xml)
#   mipmap-xxxhdpi/ic_launcher.png             the clef on the gradient as a rounded square (older launchers, and the
#                                              Linux AppImage's icon)
#   packaging/windows/mtrain.ico               that rounded square for the Windows exe, 16 to 256 px
#   scripts/android/make_icon.py
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
SIZE = 192
SS = 4  # drawn 4x larger, then scaled down (smooth edges)
ACCENT = (0x29, 0x61, 0xEB)      # D345
BG_TOP = (0x24, 0x1E, 0x3C)      # the default theme's background, top
BG_BOTTOM = (0x0E, 0x0D, 0x16)   # and bottom
G_CLEF = "\ue050"                # SMuFL gClef

n = SIZE * SS
grad = Image.new("RGBA", (n, n))
px = grad.load()
assert px is not None
for y in range(n):
    t = y / (n - 1)
    c = tuple(round(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOTTOM)) + (255,)
    for x in range(n):
        px[x, y] = c
mask = Image.new("L", (n, n), 0)
margin = 8 * SS
ImageDraw.Draw(mask).rounded_rectangle((margin, margin, n - margin, n - margin), radius=36 * SS, fill=255)
icon = Image.new("RGBA", (n, n), (0, 0, 0, 0))
icon.paste(grad, (0, 0), mask)

font = ImageFont.truetype(os.path.join(ROOT, "resources", "fonts", "Leland.otf"), 88 * SS)
draw = ImageDraw.Draw(icon)
l, t, r, b = draw.textbbox((0, 0), G_CLEF, font=font)
draw.text(((n - (r - l)) / 2 - l, (n - (b - t)) / 2 - t), G_CLEF, font=font, fill=ACCENT + (255,))

out = os.path.join(ROOT, "android", "res", "mipmap-xxxhdpi", "ic_launcher.png")
icon.resize((SIZE, SIZE), Image.Resampling.LANCZOS).save(out)
print("wrote", out)

out = os.path.join(ROOT, "packaging", "windows", "mtrain.ico")
os.makedirs(os.path.dirname(out), exist_ok=True)
icon.resize((256, 256), Image.Resampling.LANCZOS).save(
    out, sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (40, 40), (48, 48), (64, 64), (128, 128), (256, 256)])
print("wrote", out)

# Adaptive foreground: 108 dp (432 px at xxxhdpi) on transparent; launchers show the middle 72 dp and every mask keeps
# the middle 66 dp, so the clef stays 50 dp tall, centred.
FG = 432
m = FG * SS
fg = Image.new("RGBA", (m, m), (0, 0, 0, 0))
draw = ImageDraw.Draw(fg)
font = ImageFont.truetype(os.path.join(ROOT, "resources", "fonts", "Leland.otf"), 100 * SS)
l, t, r, b = draw.textbbox((0, 0), G_CLEF, font=font)
target_h = FG * 50 / 108 * SS
font = ImageFont.truetype(os.path.join(ROOT, "resources", "fonts", "Leland.otf"), round(100 * SS * target_h / (b - t)))
l, t, r, b = draw.textbbox((0, 0), G_CLEF, font=font)
draw.text(((m - (r - l)) / 2 - l, (m - (b - t)) / 2 - t), G_CLEF, font=font, fill=ACCENT + (255,))
out = os.path.join(ROOT, "android", "res", "mipmap-xxxhdpi", "ic_launcher_foreground.png")
fg.resize((FG, FG), Image.Resampling.LANCZOS).save(out)
print("wrote", out)
