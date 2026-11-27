# assets/art — 2D mockup illustrations used by the lobby

These images come from the 2D design mockup
(`~/workspace/ts-spaces/taeyeobgwa-jeongryeong-dijain-mogeob/assets/`):

- `keyart-lobby.webp` — lobby key art (dark clockwork frame + fire/ice spirits)
- `stages/preview-stage1-4.webp` — 2D lobby previews for stages 1–4
- `stages/bg-stage1-10.webp` — isometric battlefield art (used for stage
  cards 5–10, which have no dedicated 2D preview)
- `towers/t-*.webp` — tower illustrations (13 towers: all of tier 1,
  2-A, all of tier 6, H-2, H-4)
- `towers/sil_*.png` — black silhouettes of the same 13 illustrations,
  generated with PIL (background-distance threshold) for locked gallery
  entries
- `lobby-islands/lobby_stage1-10-removebg.png` — transparent
  bg-removed stage island miniatures (user-supplied 2026-11-26):
  stages 1,2,5,6,7,8,9 are 726×343 wide, stages 3,4,10 are 500×500
  square; alpha-cropped at the transparent margins to 435–606×222–327
  (wide) / 417–459×358–381 (square); the lobby fits each into a common
  230×132 box preserving aspect ratio. Used for the map islands AND the
  preview panel.
- `lobby-ui/*.png` — top-bar / launch art, user-supplied
  bg-removed icons (2026-11-26, real alpha, used as-is — no
  conversion): `soul-bead-orb.png`, `ad-play.png`,
  `recipe-flask.png`, `gallery-book.png` (all 500×500),
  `launch-frame.png` (v2 frame — the clean empty plaque, 866×288,
  NOT the v1 frame), `game-logo.png` (the golden clockwork
  "태엽과 정령 / 융합 타워 디펜스" logo, 1003×249 source
  alpha-cropped to its content bbox 702×229, shown 255×83
  top-center as the lobby title since the 2026-11-26 polish round —
  was 300×98 before), plus the 2026-11-26 frame-assembly set (GDD
  ch. 28): `panel-border-frame.png` (preview-panel border, interior
  flood-filled to transparent — use this file, not the raw user file
  whose interior was opaque black; shown 320×641),
  `name-banner-frame.png` (stage-name banner, shown 296×98 with a
  Godot-rendered 20px gold name on top), `launch-gears.png` (gears
  behind the launch plaque, shown 320×107; plaque shrunk to 260×86
  so the end gears peek out 30px each side). Tints in code:
  BORDER_TINT (1.06, 1.0, 0.84), GEARS_TINT (1.16, 1.14, 1.10),
  BANNER_TINT (1.03, 1.0, 0.94).
- `concept/concept-stage1-10.webp` — per-stage concept art for the
  lobby preview panel (2026-11-26 polish round, 1920×1280 WebP,
  438–671 KB each): each stage's environment + 2–3 of its real
  roster mobs (S1 leaf slime / wind rabbit / boar … S10 abyss shard
  soldier / colossus / Lord of the Abyss). The battlefield art
  stays in the game; only the lobby preview uses these. See
  `concept/MANIFEST.md` for the per-stage mob list.

## GitHub snapshot pushes do NOT include these files

Pushes from this VM use the GitHub snapshot route, which accepts UTF-8
text files only. These .webp/.png binaries are therefore NOT in the
`ShawnKo1989/clockwork-and-spirits-3d` repo. After cloning, copy this
whole `assets/art/` folder from the web-export zip
(`clockwork-and-spirits-3d-web-export.zip`, which always carries the
art inside its .pck) or from the mockup folder above, then re-import
in the Godot editor. Without them the lobby falls back to a plain dark
background and the gallery falls back to 3D model previews.
