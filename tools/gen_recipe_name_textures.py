# -*- coding: utf-8 -*-
"""Pre-render recipe-book tower names as white PNG textures.

Why: a Label shapes its Korean text at ~7ms a pop in this project
(measured 2026-11-26, tests/recipe_label.gd: ASCII labels are ~0.1ms
each, Korean labels ~7ms each, warm cache does not help — every
Label shapes independently). The recipe book has ~130 Korean name
labels, so labels alone cost ~900ms of the first-open build. The
names are static data (data/towers.json), so they are rendered once
here with the same NotoSansKR fonts the game uses, as white text on
transparent background at 2x (font 36px, displayed at 18px); the
game tints them gold/cream/grey with TextureRect.modulate and
never pays the shaping cost again.

Output: assets/art/recipe/names/n-<tower-id-lower>.png (regular,
ingredient names) and n-<id>-b.png (bold, result names), plus
n-unknown-b.png ("???" for unrevealed results). All 45 towers are
rendered, including proposed ones: 3-G appears as an ingredient
of the H-4 row even though its own recipe is excluded.
"""
import json
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "art", "recipe", "names")
FONT_SIZE = 36  # 2x of the 18px display size
PAD = 4


def render(text, font, path):
    # Measure tight bbox first (raqm shaping, same as the game font).
    probe = Image.new("RGBA", (8, 8), (0, 0, 0, 0))
    d = ImageDraw.Draw(probe)
    bbox = d.textbbox((0, 0), text, font=font)
    w = bbox[2] - bbox[0] + PAD * 2
    h = bbox[3] - bbox[1] + PAD * 2
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.text((PAD - bbox[0], PAD - bbox[1]), text, font=font,
           fill=(255, 255, 255, 255))
    img.save(path)
    return img.size


def main():
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(ROOT, "data", "towers.json"), encoding="utf-8") as f:
        towers = json.load(f)["towers"]
    reg = ImageFont.truetype(
        os.path.join(ROOT, "fonts", "NotoSansKR-Regular.otf"), FONT_SIZE)
    bold = ImageFont.truetype(
        os.path.join(ROOT, "fonts", "NotoSansKR-Bold.otf"), FONT_SIZE)
    n = 0
    for t in towers:
        tid = str(t["id"]).lower()
        name = str(t["name"])
        s1 = render(name, reg, os.path.join(OUT, "n-%s.png" % tid))
        s2 = render(name, bold, os.path.join(OUT, "n-%s-b.png" % tid))
        print("%-5s %-14s regular=%s bold=%s" % (tid, name, s1, s2))
        n += 1
    s = render("???", bold, os.path.join(OUT, "n-unknown-b.png"))
    print("??? bold=%s" % (s,))
    print("rendered %d towers (+ ???) x2 weights in %s" % (n, OUT))


if __name__ == "__main__":
    main()
