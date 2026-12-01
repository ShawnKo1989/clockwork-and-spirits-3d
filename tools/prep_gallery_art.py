#!/usr/bin/env python3
"""Gallery art pipeline (2026-11-26, tower gallery redesign).
- New 26 illustrations (~/workspace/gallery-art/t-<stem>.png, square,
  pure-black bg) -> assets/art/towers/t-<stem>.webp, 600x600, q85.
- Old 13 illustrations: uniform dark-navy bg -> pure black, so all 39
  cards read the same against the near-black card image area.
  Originals are backed up to ~/workspace/gallery-art/orig-13/ first
  (the mockup source also still has them).
- Silhouettes for the new 26: sil_<stem>.png (RGBA, black, alpha from
  max-channel threshold + 3x3 open/close), same method family as the
  existing sil_*.png (background-distance threshold).
- chain-drape.png / padlock.png (black bg) -> RGBA with
  luminance-smoothstep alpha, alpha-cropped, into assets/art/gallery/.
Run: python3 tools/prep_gallery_art.py
Then: ~/godot/godot --headless --path . --import  (generates .import files)
"""
import os
import sys
from PIL import Image, ImageFilter
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC_DIR = "/home/hatch/workspace/gallery-art"
TOWERS_DIR = os.path.join(ROOT, "assets", "art", "towers")
GALLERY_DIR = os.path.join(ROOT, "assets", "art", "gallery")

NEW_STEMS = [
    "flamespray", "coolspray", "guardian", "mace",
    "magma", "amplifier", "freezecrystal", "rod",
    "ballista", "furnace", "snowtower", "golem", "obelisk", "stele",
    "crusher", "ifrit", "zeroguardian", "executor", "judge", "valkyrie",
    "omega", "ra", "skadi", "akashic", "scrap", "chimera",
]
# New 6 from the 2026-11-30 sheet patch (45 -> 51 towers).
# NEW6_ONLY=1 runs only this list (no re-encode of the old 39).
NEW6_STEMS = ["steelcog", "shadow", "gearcrusher", "abyssaltar", "chronos", "belphegor"]
OLD_STEMS = [
    "rust", "wood", "crystal", "fire", "frost", "spark", "cannon",
    "asgard", "surtr", "jormun", "deus", "doll", "rift",
]


def smooth_alpha(lum: np.ndarray, lo: float = 8.0, hi: float = 64.0) -> np.ndarray:
    a = (lum - lo) / (hi - lo)
    return (np.clip(a, 0.0, 1.0) * 255).astype(np.uint8)


def alpha_crop(rgba: Image.Image, thresh: int = 8) -> Image.Image:
    a = np.array(rgba)[:, :, 3]
    ys, xs = np.where(a > thresh)
    if len(xs) == 0:
        return rgba
    return rgba.crop((max(0, xs.min() - 2), max(0, ys.min() - 2),
                      min(rgba.width, xs.max() + 3), min(rgba.height, ys.max() + 3)))


def main() -> int:
    os.makedirs(TOWERS_DIR, exist_ok=True)
    os.makedirs(GALLERY_DIR, exist_ok=True)
    if os.environ.get("NEW6_ONLY") == "1":
        print("== new 6 illustrations -> 600x600 webp (NEW6_ONLY) ==")
        for stem in NEW6_STEMS:
            src = os.path.join(SRC_DIR, "t-%s.png" % stem)
            if not os.path.exists(src):
                print("MISSING", src)
                return 1
            im = Image.open(src).convert("RGB")
            corner = np.array(im.resize((20, 20)))
            print("t-%s: %s corner_max=%d" % (stem, im.size, int(corner.max())))
            if im.size != (600, 600):
                im = im.resize((600, 600), Image.LANCZOS)
            im.save(os.path.join(TOWERS_DIR, "t-%s.webp" % stem),
                    "WEBP", quality=85, method=6)
            # silhouette: black where the tower mass is
            arr = np.array(im).astype(int)
            mask = arr.max(axis=2) > 40
            m = Image.fromarray((mask * 255).astype(np.uint8))
            m = m.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.MaxFilter(3))
            m = m.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.MinFilter(3))
            sil = Image.new("RGBA", (600, 600), (0, 0, 0, 0))
            black = Image.new("RGBA", (600, 600), (0, 0, 0, 255))
            sil.paste(black, (0, 0), m)
            sil.save(os.path.join(TOWERS_DIR, "sil_t-%s.png" % stem))
        print("PIPELINE_OK")
        return 0
    print("== new 26 illustrations -> 600x600 webp ==")
    for stem in NEW_STEMS:
        src = os.path.join(SRC_DIR, "t-%s.png" % stem)
        if not os.path.exists(src):
            print("MISSING", src)
            return 1
        im = Image.open(src).convert("RGB")
        corner = np.array(im.resize((20, 20)))
        print("t-%s: %s corner_max=%d" % (stem, im.size, int(corner.max())))
        if im.size != (600, 600):
            im = im.resize((600, 600), Image.LANCZOS)
        im.save(os.path.join(TOWERS_DIR, "t-%s.webp" % stem),
                "WEBP", quality=85, method=6)
        # silhouette: black where the tower mass is
        arr = np.array(im).astype(int)
        mask = arr.max(axis=2) > 40
        m = Image.fromarray((mask * 255).astype(np.uint8))
        m = m.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.MaxFilter(3))
        m = m.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.MinFilter(3))
        sil = Image.new("RGBA", (600, 600), (0, 0, 0, 0))
        black = Image.new("RGBA", (600, 600), (0, 0, 0, 255))
        sil.paste(black, (0, 0), m)
        sil.save(os.path.join(TOWERS_DIR, "sil_t-%s.png" % stem))
    print("== old 13: navy bg -> pure black ==")
    backup = os.path.join(SRC_DIR, "orig-13")
    os.makedirs(backup, exist_ok=True)
    for stem in OLD_STEMS:
        p = os.path.join(TOWERS_DIR, "t-%s.webp" % stem)
        im = Image.open(p).convert("RGB")
        if not os.path.exists(os.path.join(backup, "t-%s.webp" % stem)):
            im.save(os.path.join(backup, "t-%s.webp" % stem), "WEBP", quality=95)
        a = np.array(im).astype(float)
        corners = np.concatenate([a[:20, :20].reshape(-1, 3), a[:20, -20:].reshape(-1, 3),
                                  a[-20:, :20].reshape(-1, 3), a[-20:, -20:].reshape(-1, 3)])
        bg = corners.mean(axis=0)
        dist = np.sqrt(((a - bg) ** 2).sum(axis=2))
        a[dist < 25] = 0
        Image.fromarray(a.astype(np.uint8)).save(p, "WEBP", quality=85, method=6)
        print("t-%s: bg %s -> black" % (stem, bg.round(1)))
    print("== chain + padlock -> RGBA ==")
    chain = Image.open(os.path.join(SRC_DIR, "chain-drape.png")).convert("RGB")
    lum = np.array(chain).astype(float).max(axis=2)
    rgba = np.dstack([np.array(chain), smooth_alpha(lum)])
    chain_rgba = alpha_crop(Image.fromarray(rgba, "RGBA"))
    chain_rgba = chain_rgba.resize((900, 300), Image.LANCZOS)
    chain_rgba.save(os.path.join(GALLERY_DIR, "chain-drape.png"))
    print("chain-drape.png:", chain_rgba.size)
    lock = Image.open(os.path.join(SRC_DIR, "padlock.png")).convert("RGB")
    lum = np.array(lock).astype(float).max(axis=2)
    rgba = np.dstack([np.array(lock), smooth_alpha(lum)])
    lock_rgba = alpha_crop(Image.fromarray(rgba, "RGBA"))
    lock_rgba.thumbnail((400, 400), Image.LANCZOS)
    lock_rgba.save(os.path.join(GALLERY_DIR, "padlock.png"))
    print("padlock.png:", lock_rgba.size)
    print("PIPELINE_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
