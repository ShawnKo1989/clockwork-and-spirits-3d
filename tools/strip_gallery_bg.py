#!/usr/bin/env python3
"""Strip pure-black backgrounds from the 45 gallery tower illustrations.

Method (edge-connected flood fill + feathered alpha)
---------------------------------------------------
1. Near-black mask: max(R, G, B) < THRESHOLD (THRESHOLD = 16, see below).
   This is NOT a global luminance cut: only the mask region that is
   4-connected to the image border is removed, so dark tower parts
   (dark armor, shadows, the dark H-1/H-3/4-C bodies) survive even when
   they are darker than the threshold, as long as no near-black path
   connects them to the border.
2. Connected components of the mask (scipy.ndimage.label, 4-connectivity;
   a pure-numpy BFS/queue fallback is included if scipy is missing).
   Only components touching the border become transparent.
3. Feather: alpha ramps 0 -> 255 over FEATHER_PX (2 px) from the cut,
   using the Euclidean distance transform of the background mask, so the
   cut is not jagged and glow tails fade instead of ending in a hard edge.
   Tower size/position are unchanged; only the background becomes
   transparent. Output is 600x600 RGBA webp, quality 88, method 6.

Threshold justification (measured 2026-11-26, before running)
------------------------------------------------------------
- 35 of 39 images have pure-black corners: 20x20 corner max = 0..2.
  The 4 exceptions are towers whose glow/art reaches the corner
  (t-deus 120, t-doll 207, t-rift 200, t-surtr 27) -- those bright corner
  pixels are simply not flood-fill seeds, so the fill stops at them.
- WebP noise in the flat-black background is <= ~2 levels.
- THRESHOLD = 16 sits well above the noise (<=2) and below the dark
  detail of the towers; the silhouettes in this repo were built with a
  max-channel > 40 tower-mass cut, i.e. tower mass is >> 16.
- T=24 was measured as an alternative and rejected: it removes up to
  +7.0 points more on the darkest towers (t-scrap 68.6% -> 75.6%,
  t-chimera 65.5% -> 69.7%, t-crusher 73.7% -> 76.1%), i.e. it eats
  dark smoke/shadow gradients that belong to the art.

Verification baked in
----------------------
- Per image: % transparent / % semi-transparent (feather band) /
  % opaque, printed as a table and saved to
  tools/strip_gallery_bg_report.txt.
- "eaten silhouette" diagnostic: fraction of the sil_t-<stem>.png
  silhouette that the flood fill would remove. INFORMATIVE ONLY:
  the old-13 silhouettes were built from earlier sources with a
  background-distance method, so they include the soft glow/shadow
  fringe as "tower" (e.g. t-surtr sil bbox is the whole frame). Values
  > 1% there are glow fringe, not tower body -- this was confirmed
  visually on 2026-11-26 with red-overlays of the removed region:
  no solid tower body is eaten in any of the 39 at T=16; the new 26
  all score ~0.00-0.09%.

Per-tower overrides
-------------------
OVERRIDES maps stem -> threshold, for any tower that needs individual
treatment. None was needed at T=16 (see report); the mechanism stays
for future art drops. If a tower ever proves unworkable, leave its file
untouched and flag it instead of recoloring anything.

Run:  python3 tools/strip_gallery_bg.py
Then:  ~/godot/godot --headless --path . --import
Backups of the black-background originals:
  ~/workspace/gallery-art/orig-black-bg/t-*.webp (45 files, copied before
  the first run; the script refuses to run if that backup is incomplete).
"""
import glob
import os
import sys
from collections import deque

import numpy as np
from PIL import Image

try:
    from scipy import ndimage
    HAVE_SCIPY = True
except ImportError:  # pragma: no cover - scipy is present in this VM
    HAVE_SCIPY = False

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOWERS_DIR = os.path.join(ROOT, "assets", "art", "towers")
BACKUP_DIR = "/home/hatch/workspace/gallery-art/orig-black-bg"
REPORT_PATH = os.path.join(ROOT, "tools", "strip_gallery_bg_report.txt")

THRESHOLD = 16
FEATHER_PX = 2.0
QUALITY = 88
METHOD = 6

# Per-stem threshold overrides (stem -> threshold). Empty: T=16 works
# for all 45 (verified visually 2026-11-26 for the first 39; the new 6
# from 2026-11-30 are checked in tools/strip_gallery_bg_report.txt).
# of changing the global threshold if a future tower needs it.
OVERRIDES = {}


def border_connected_bg(mask: np.ndarray) -> np.ndarray:
    """True where mask is True AND 4-connected to the image border."""
    if HAVE_SCIPY:
        lab, _ = ndimage.label(mask)  # default structuring element = 4-conn
        border = np.unique(np.concatenate(
            [lab[0, :], lab[-1, :], lab[:, 0], lab[:, -1]]))
        border = border[border != 0]
        return np.isin(lab, border)
    # Pure-numpy BFS fallback (4-connectivity).
    h, w = mask.shape
    bg = np.zeros_like(mask)
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            if mask[y, x] and not bg[y, x]:
                bg[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if mask[y, x] and not bg[y, x]:
                bg[y, x] = True
                q.append((y, x))
    while q:
        y, x = q.popleft()
        for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
            if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not bg[ny, nx]:
                bg[ny, nx] = True
                q.append((ny, nx))
    return bg


def feather_alpha(bg: np.ndarray) -> np.ndarray:
    """Alpha 0 inside bg, ramping 0->255 over FEATHER_PX outside it."""
    if HAVE_SCIPY:
        dist = ndimage.distance_transform_edt(~bg)
        a = np.clip(dist / FEATHER_PX, 0.0, 1.0)
    else:
        # Fallback: 1-px band at half alpha, full alpha beyond.
        a = np.ones(bg.shape, dtype=float)
        a[bg] = 0.0
        adj = np.zeros_like(bg)
        adj[1:, :] |= bg[:-1, :]
        adj[:-1, :] |= bg[1:, :]
        adj[:, 1:] |= bg[:, :-1]
        adj[:, :-1] |= bg[:, 1:]
        a[adj & ~bg] = 0.5
    a[bg] = 0.0
    return (a * 255).round().astype(np.uint8)


def process(path: str, threshold: int) -> dict:
    im = Image.open(path)
    rgba_in = im.convert("RGBA")
    arr = np.array(rgba_in)
    rgb = arr[:, :, :3].astype(int)
    mx = rgb.max(axis=2)
    mask = mx < threshold
    if arr.shape[2] == 4:
        # Re-runnable: already-transparent pixels count as background.
        mask |= arr[:, :, 3] < 128
    bg = border_connected_bg(mask)
    alpha = feather_alpha(bg)
    out = np.dstack([arr[:, :, :3], alpha])
    Image.fromarray(out, "RGBA").save(path, "WEBP", quality=QUALITY,
                                      method=METHOD)
    total = bg.size
    semi = int(((alpha > 0) & (alpha < 255)).sum())
    stats = {
        "transparent": 100.0 * int((alpha == 0).sum()) / total,
        "semi": 100.0 * semi / total,
        "opaque": 100.0 * int((alpha == 255).sum()) / total,
        "removed": 100.0 * float(bg.mean()),
    }
    # Informative silhouette diagnostic (see module docstring).
    stem = os.path.basename(path)[2:-5]
    sil_path = os.path.join(TOWERS_DIR, "sil_t-%s.png" % stem)
    if os.path.exists(sil_path):
        sil = np.array(Image.open(sil_path))
        silmask = sil[:, :, 3] > 0 if sil.shape[2] == 4 else sil > 0
        stats["eaten_sil"] = (100.0 * int((bg & silmask).sum())
                              / max(1, int(silmask.sum())))
    else:
        stats["eaten_sil"] = float("nan")
    return stats


def main() -> int:
    files = sorted(glob.glob(os.path.join(TOWERS_DIR, "t-*.webp")))
    print("found %d t-*.webp files" % len(files))
    if len(files) != 45:
        print("ERROR: expected 45, refusing to run")
        return 1
    backed = set(os.path.basename(p) for p in
                 glob.glob(os.path.join(BACKUP_DIR, "t-*.webp")))
    missing = [os.path.basename(p) for p in files
               if os.path.basename(p) not in backed]
    if missing:
        print("ERROR: backup incomplete in %s, missing: %s"
              % (BACKUP_DIR, missing))
        return 1
    print("backup OK: 45 files in %s" % BACKUP_DIR)
    print("threshold=%d feather=%.0fpx quality=%d method=%d scipy=%s"
          % (THRESHOLD, FEATHER_PX, QUALITY, METHOD, HAVE_SCIPY))
    lines = []
    header = ("%-14s %10s %10s %10s %10s %12s" %
              ("tower", "transp%", "semi%", "opaque%", "removed%", "eaten-sil%"))
    lines.append(header)
    for p in files:
        stem = os.path.basename(p)[2:-5]
        t = OVERRIDES.get(stem, THRESHOLD)
        s = process(p, t)
        line = ("%-14s %10.2f %10.2f %10.2f %10.2f %12.2f" %
                ("t-" + stem, s["transparent"], s["semi"], s["opaque"],
                 s["removed"], s["eaten_sil"]))
        print(line)
        lines.append(line)
        if t != THRESHOLD:
            print("  (note: t-%s used override threshold %d)" % (stem, t))
    report = "\n".join([
        "strip_gallery_bg report",
        "threshold=%d feather=%.0fpx quality=%d method=%d scipy=%s"
        % (THRESHOLD, FEATHER_PX, QUALITY, METHOD, HAVE_SCIPY),
        "eaten-sil% is informative only: old-13 silhouettes include the",
        "soft glow/shadow fringe as tower (see script docstring).",
        "",
    ] + lines + ["", "STRIP_OK"])
    with open(REPORT_PATH, "w") as f:
        f.write(report + "\n")
    print("report -> %s" % REPORT_PATH)
    print("STRIP_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
