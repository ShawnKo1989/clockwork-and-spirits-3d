# 태엽과 정령 (Clockwork and Spirits) — Godot 4

Merge tower defense, rebuilt in real 3D with Godot 4.4 (GDScript).
This is the 3D migration of the Flutter game at `../clockwork-and-spirits`
(kept as reference / data source — do not delete it).

## Status

- **M0 — setup:** Godot 4.4 project, JSON data + 27 WAV SFX carried over,
  data loader + validation, Korean font bundled (Noto Sans KR).
- **M1 — Stage 1 3D prototype (placeholder art):** isometric camera
  (pan + zoom), real 3D terrain from `stages.json`, path as a real mesh
  strip, slots as real tiles, obstacles as blocking meshes, summon →
  bench → place, waves 1–10 + boss, anchored fusion, HUD, SFX.
  Tower/enemy models started as low-poly primitives built in code.
  Blender models for tiers 1–3 landed in M4 (see below); tiers 4–6,
  hidden towers and enemy archetypes got real Blender models in M5.
- **M2+M3 — combat loop + meta (done):** all 51 towers with stats /
  patterns / actives (45 at M2, +6 in the 2026-11-30 sheet patch below), Dark Merchant, Well of Desire, wave variety,
  lobby (stage select + unlock), Soul Beads + regen, campaign carryover
  + checkpoint save, visual recipe book. Stages 2–10 are playable
  since M4 (below).
- **Lobby world-map redesign (2026-11-26):** the card-grid lobby is now
  a world map (`scripts/lobby.gd`, `scenes/lobby.tscn`): the 10 stages
  are terrain islands along one winding dotted path (serpentine: bottom
  row 1–3 left→right, middle row 4–7 right→left, top row 8–10
  left→right — 3,4,3 since 2026-11-26, was 4,3,3), cleared islands get a green check + gold 클리어 banner,
  locked islands are dimmed with a drawn brass padlock + 잠김 badge
  (no emoji — the 🔒 glyph rendered as a placeholder circle), the selected island
  gets a soft elliptical glow behind the art (fix round 2 replaced the
  original glowing 3px brass frame, which read as a card again). Right preview panel (stage art +
  name + waves + state) with the big golden 출전 button bottom-right;
  Soul Beads top-left, ad / recipe / gallery buttons top-right.
  Sequential unlock, bead economy and the recipe/gallery overlays are
  unchanged. Verified by `tests/lobby_probe.gd` (LOBBY_PROBE_OK, 105
  checks: 10 island names/waves vs `data/stages.json`, fresh-save
  unlock, preview waves per stage, dotted path with 10 centers) and
  real-render screenshots (`tools/lobby_shot.sh` →
  `~/workspace/lobby-verification/lobby_shot.png`, 1280×720). Lobby
  draw calls were 191–193 in the real render at redesign time; the
  fix round below brought them to 181–191. Islands are still
  rectangular cards (not organic terrain shapes); see GDD ch. 22–23
  for the honest gap lists.
- **Lobby fix round (2026-11-26):** real-render review of the world-map
  lobby found 5 gaps; all fixed in `scripts/lobby.gd` only (+204/−21).
  Islands now fill the card edge-to-edge (art 128×72 → 152×72,
  stylebox margins 0 left/right/top, 14px rounded alpha mask), tilt
  ±1–2° per stage around the center pivot, sit nudged (top −3, middle
  −4, bottom +4) and cast a shadow ((0,0,0,0.45), size 8, offset
  (0,3)). Dotted path dots grew (radius 3.0 → 5.0, gold
  (0.98,0.83,0.45,1.0), spacing 24). The lock badge is now a drawn
  brass padlock (`LockBadge`, ring-segment shackle + rect body, no
  keyhole) with "잠김" text; the beads panel paints a glowing orb
  (`BeadsPanel`: halo r13 α0.22, core r7, highlight r2.4, 40px left
  margin); locked islands get a diagonal zigzag chain (`IslandArt`,
  one `draw_polyline`, width 2.5). Lesson: each `_draw` primitive
  costs ~1 draw call (`draw_arc` ~3) — an outline-dot first pass hit
  494. Real-render draw calls after the fix: **191 / 181** (fresh /
  cleared), below the pre-fix baseline 193 / 191, 9 headroom under the
  200 bar. Re-verified: `tests/lobby_probe.gd` LOBBY_PROBE_OK (105),
  `tests/smoke_test.gd` SMOKE_TEST_OK (116),
  `tests/lobby_worldmap_test.tscn` LOBBY_PROBE_OK (93). Honest gaps
  remain (GDD ch. 23): islands are rounded rectangles, not organic
  landmasses; dots at 24px spacing are sparser than the reference
  trail; chains read as a zigzag, not distinct links; padlocks are
  flat drawn icons, not 3D-ish; the map frame is still a dark rounded
  rectangle, not full-bleed terrain.
- **Lobby island assembly (2026-11-26):** the rectangular cards are
  gone — the 10 islands are now the user's transparent bg-removed
  miniatures (`assets/art/lobby-islands/`, wide 726×343 for
  1,2,5,6,7,8,9, square 500×500 for 3,4,10, alpha-cropped at the
  transparent margins to 435–606×222–327 / 417–459×358–381, each
  fitted into a common 230×132 box preserving aspect ratio), tilted ±1–2° with a soft drop
  shadow, and the dark panel behind the map is removed so the map is
  full-bleed on the key-art clockwork background. Top-bar art is the
  user's bg-removed icons (`assets/art/lobby-ui/`, real alpha, used
  as-is — NO black-to-alpha conversion: the luminance conversion
  script was written, then deleted when the user returned clean
  transparent icons): soul-bead orb next to the beads count, three
  round brass icon buttons (ad / recipe / gallery) with labels below,
  and the v2 launch plaque (866×288, gears at both ends) with "출전"
  rendered by Godot on top. The preview panel now shows the selected
  stage's island art large. Lesson: a TextureButton's minimum size is
  its texture (500px) and anchors do not shrink a control below its
  minimum — the icon buttons are TextureRect + a transparent Button
  overlay instead. Chains are now a sagging curve (alpha 0.6, width
  2.0) after the straight diagonal read as a crack. Dotted-path
  spacing widened 24 → 30px (each `draw_circle` is a draw call in
  gl_compatibility; 24px cost 88 dots and 203 calls). Real-render draw
  calls: **185 / 175** (fresh / cleared), 15 headroom under the 200
  bar. Re-verified: `tests/lobby_probe.gd` LOBBY_PROBE_OK (127
  checks — 105 + 10 island textures + 10 UI-art loads + preview
  texture + island-node count), `tests/smoke_test.gd`
  SMOKE_TEST_OK. Honest gaps vs the reference: islands read smaller
  and sparser than the reference's large lush landmasses; the
  preview art for wide islands leaves dark bands top/bottom (the
  276×168 preview box is taller than the wide art, even after the
  alpha crop); chains are now very
  subtle; the selection frame hugs the whole island node (name +
  badge included), not just the art.
- **Lobby fix round 2 (2026-11-26):** the 7 gaps from the
  island-assembly render review, all in `scripts/lobby.gd` (+ tests).
  Islands enlarged to the largest that fits 4-across in the 920px map
  (nodes 230×166, rows y 22/222/422, pitch 230; 300px-wide art cannot
  fit — 300×4=1200>920 — widest is 222px) and, per the user's
  point-blank question, sized by equal DISPLAY AREA, not a common
  bounding box: `island_display_size()` computes w = sqrt(A × aspect),
  h = sqrt(A / aspect) from each texture's own aspect, A = 22,361px²,
  stage 10 deliberately 10% larger per dimension (1.21× area) —
  display sizes 209×107 / 212×105 / 156×143 / 166×135 / 210×107 /
  198×113 / 222×101 / 196×114 / 188×119 / 186×145. The dotted path is
  now BAKED into one ImageTexture (15px spacing, halo r6.5 α0.28 +
  core r4.5, gold) displayed by a TextureRect = 1 draw call, instead
  of ~170 `draw_circle` calls. The name is a small banner OVERLAID on
  the island's lower part (≤170px wide) with a compact 104×20 state
  badge below it — no wide UI rows. The 3px rectangular selection
  frame is gone, replaced by a runtime-generated radial-gradient
  elliptical glow behind the art (1 draw call; first pass at pow 1.8
  was invisible in the real render, fixed to pow 0.6 / α0.65 and
  verified by crop zoom). Preview panel widened 300→320 so its art
  grows to 296 wide. Locked dim raised 0.62→0.70. Real-render draw
  calls: **127 / 117** (fresh / cleared), 73 headroom under the 200
  bar. Re-verified: `tests/lobby_probe.gd` LOBBY_PROBE_OK (127),
  `tests/lobby_worldmap_test.tscn` LOBBY_PROBE_OK (125 — now asserts
  equal-area sizes, the glow, the baked path and no rectangular
  frame), `tests/smoke_test.gd` SMOKE_TEST_OK (116). Honest gaps
  remain (GDD ch. 25): islands are still separate miniatures, not one
  continuous landmass; chains are a thin zigzag, not links; wide
  islands still leave vertical dark space in the preview; the padlock
  is flat-drawn, not 3D-ish.
- **Lobby preview-panel redesign + game logo (2026-11-26):** the
  preview panel no longer shows the island miniature — it shows the
  stage's full battlefield art (`assets/art/stages/bg-stageN.webp`,
  the same 1920×1280 terrain the battle uses), full-bleed across the
  panel (TextureRect `STRETCH_KEEP_ASPECT_COVERED`, panel stylebox
  content margins 0, 1px margin so the brass border stays visible),
  with a dark-translucent info chip (drawn 5-point polygon stars
  (`StarRow`, no emoji / no ★ glyph — font coverage) + difficulty
  label + "N웨이브 · 입구 M개" (from `data/stages.json`) + a one-line
  gimmick (S3 제단 +20%, S5 고지대 사거리 −15%, S6 봉인 슬롯 16개/30마력석,
  S8 서리 5웨이브마다 6슬롯 공속 ×0.6; other stages "기믹 없음"). The chip
  was first overlaid top-left on the art; the final lobby change
  (2026-11-26, see the note below) moved it to centered in the panel
  directly above the name banner, art fully uncovered. The art wrap is
  min 200 tall (was 240 before the chip move) + EXPAND_FILL so
  the art claims the panel's spare height and the launch button stays
  at the bottom. The difficulty table is a **PROPOSAL, not
  user-approved** (stars 1,1,2,2,3,3,4,4,5,5; labels 가장 쉬움 /
  쉬움 / 보통 / 보통 / 어려움 / 어려움 / 매우 어려움 / 매우 어려움 /
  가장 어려움 / 가장 어려움 — GDD ch. 26). The top text title is
  replaced by the user's bg-removed golden clockwork logo
  (`assets/art/lobby-ui/game-logo.png`): the 1003×249 source was
  alpha-cropped to its content bbox (702×229) and is shown 300×98
  top-center in a CenterContainer, clear of the beads (left) and the
  icon buttons (right); the old title/subtitle labels are gone and
  the subtitle lives inside the image. Real-render draw calls:
  **134 / 124 / 89** (stage 1 fresh / stage 3 cleared / stage 10
  dark art), 66 headroom under the 200 bar. Re-verified:
  `tests/lobby_probe.gd` LOBBY_PROBE_OK (172 — now checks all 10
  overlay texts, star counts, difficulty labels and 6 UI images),
  `tests/lobby_worldmap_test.tscn` LOBBY_PROBE_OK (125),
  `tests/smoke_test.gd` SMOKE_TEST_OK (116); renders read at
  `~/workspace/lobby-verification/lobby_shot.png` (stage 1),
  `lobby_shot_cleared.png` (stage 3) and `lobby_shot_stage10.png`
  (stage 10). Honest gaps remain (GDD ch. 26): the portrait-ish art
  area (~318×360) center-crops the 3:2 terrain, so only a slice of
  the meadow shows; islands are still separate miniatures; chains
  are a thin zigzag; the launch button is still the plaque inside
  the panel, not the reference's oval gear button.
- **Lobby polish round (2026-11-26):** user review of the ch. 26 lobby
  asked for 4 changes, all in `scripts/lobby.gd` (+302/−31) + tests.
  (1) Logo shrunk ~15%: 300×98 → **255×83** top-center. (2) Preview
  panel now shows per-stage **concept art** (`assets/art/concept/
  concept-stageN.webp`, 1920×1280 WebP, 438–671 KB each) — each image
  shows the stage's environment and 2–3 of its real roster mobs
  (from `data/enemies.json`, nothing invented; S1 leaf slime / wind
  rabbit / boar … S10 abyss shard soldier / colossus / Lord of the
  Abyss). The battlefield art stays in the game; only the lobby
  preview switched. Missing concept art falls back to bg-stage art,
  then preview-stageN.webp (`_resolve_preview_art_path`). (3) Preview
  art edges are feathered with a `canvas_item` shader (UV smoothstep
  fade ~10% + 0.22 vignette) so the art blends into the panel; the
  info chip is a separate node and stays fully opaque. (4) Smooth
  feel: hover lift (~1.05 scale + brightness, 0.12s) on the bead
  panel, all 3 icon buttons, launch button and all 10 islands;
  press feedback = `audio/click.wav` + scale 0.96 bounce (~0.17s);
  stage-select crossfades the preview (0.13s out → swap → 0.18s in,
  ~0.31s total, rapid re-clicks restart from current alpha). Draw
  calls unchanged: **134 / 124** (shader and tweens cost 0). Re-verified:
  `tests/lobby_probe.gd` LOBBY_PROBE_OK (231 — new polish checks),
  `tests/lobby_worldmap_test.tscn` LOBBY_PROBE_OK (125),
  `tests/smoke_test.gd` SMOKE_TEST_OK; renders at
  `~/workspace/lobby-verification/lobby_shot.png`,
  `lobby_shot_cleared.png`, `lobby_shot_stage10.png` (stage-10 shot
  added to `tests/lobby_shot.gd`). Honest gaps (GDD ch. 27): 3:2 art
  is cropped left/right by the portrait panel; the feather is most
  visible at the art's bottom edge; hover/click/crossfade feel is
  verified headlessly (paths + tweens + sound calls) and needs the
  user's hands to judge.
- **Lobby frame assembly + icon/launch bug fixes (2026-11-26, GDD ch. 28):**
  all in `scripts/lobby.gd` + new tests. (1) User-supplied frame images
  assembled: panel border (`assets/art/lobby-ui/panel-border-frame.png`,
  fixed transparent interior) overlays the whole preview panel at
  320×641, mouse-transparent, info chip reparented above it (superseded
  2026-11-26: the chip now lives in the preview vbox, centered above the
  name banner — see the final-change note below); name banner
  (296×98) with Godot-rendered stage name centered on top (20px gold);
  launch gears (320×107) behind the launch plaque, plaque shrunk to
  260×86 so big end gears peek out 30px each side; "출전" uncovered;
  null-guarded fallback to the unframed panel. Color-harmony tints in
  code: BORDER_TINT (1.06, 1.0, 0.84), GEARS_TINT (1.16, 1.14, 1.10),
  BANNER_TINT (1.03, 1.0, 0.94). (2) Selected-island glow is now a
  dreamy cyan-blue radial aura (generated 270×200 over the 230×166
  island node) + 3 glowing orbs above the island, ~2.4s pulse — replaces
  the gold glow. (3) Black-square fix: island panel StyleBoxFlat shadow
  → StyleBoxEmpty + soft elliptical ground-shadow texture per island.
  (4) Stronger press: launch sinks to 0.88 scale + 3px down in 0.07s
  with brightness dip 0.82; other lobby buttons 0.92 + 2px, dip 0.88;
  islands 0.94 + 2px, dip 0.90; spring back with ~1.04 overshoot then
  settle in ~0.2s + click sound. (5) BUG 1 — icon buttons: the old
  `_make_icon_button` put the Button inside the VBox wrap so only part
  of the column was clickable (live: icon dead, label worked; headless
  reproduced the inverse, consistent with a web input-coordinate offset
  on the 56px top-edge target). Fix: root is now a plain Control sized
  to content with icon + label as mouse-IGNORE visuals below ONE
  invisible Button covering the entire column, added last (topmost);
  measured Button rect == root rect for all three (ad 212×106, recipe
  56×106, gallery 64×106). Verified by new `tests/lobby_click_test.gd`
  (LOBBY_CLICK_OK, 23 checks — real clicks at icon center and label
  center of all three). (6) BUG 2 — launch freeze: `_on_launch_pressed`
  now keeps unlock/bead checks + `launch_stage()` first, then
  `_start_battle_load()`: loading overlay (full-screen dim + gold-ring
  spinner + "전장에 입장하는 중..." + progress bar) shown immediately,
  2 frames awaited so it renders, then
  `ResourceLoader.load_threaded_request("res://scenes/main.tscn")`
  polled in `_process`, `change_scene_to_packed` on LOADED. Double-press
  guard sits at the top of `_on_launch_pressed` before `launch_stage`
  (a second press cannot deduct another bead). Measured:
  overlay visible 20ms after press (before: 1,493ms to first battle
  frame, no feedback); total load ~1.2s headless (battle 1,236ms, first
  frame 1,242ms), still seconds on web but with instant feedback.
  Verified by new `tests/lobby_launch_test.gd` (LAUNCH_TEST_OK).
  Honest caveat: `battle.gd _ready()` is still fully synchronous —
  splitting it is out of scope. Re-verified: `tests/lobby_probe.gd`
  LOBBY_PROBE_OK (442), `tests/lobby_worldmap_test.tscn` LOBBY_PROBE_OK
  (136), `tests/smoke_test.gd` SMOKE_TEST_OK; real-render draw calls
  **140 / 130** (was 134/124, +6 for frames + aura, still <200);
  renders re-shot at `~/workspace/lobby-verification/lobby_shot.png`,
  `lobby_shot_cleared.png`, `lobby_shot_stage10.png`. Honest gaps
  (GDD ch. 28): blue aura reads clearly on bright islands (S1) but is
  faint against dark S10 art; icon-button fix needs the user's live
  check on the real Pages link; launch total time on web still needs
  the user's check.
- **Lobby frame fit + lobby BGM (2026-11-26, GDD ch. 29):** user review
  of the ch. 28 live build (close-up screenshot) + a BGM request, all in
  `scripts/lobby.gd` (+ `scripts/game_state.gd`, `scripts/battle.gd` for
  mute persistence) and new `tools/gen_bgm.py`. (1) Frame fit: the border
  was width-scaled only (320→641px) so it floated with gaps at other
  window sizes. Now a NinePatchRect (patch margins side 48, top/bottom
  60) with the texture cropped to its opaque bbox (262×648; raw 353×707
  is mostly transparent margin) fitted to the panel's EXACT rect in
  `_layout_preview_frame()` on every resize — verified at 1280×720 and
  1600×900, hugs all four sides. (2) Warm brown gradient: the lower
  panel (name/waves/launch area) changed from navy SURFACE to a generated
  1×64 gradient StyleBoxTexture — #3A2A18 flat to 62%, #6B4F2A glow peak
  at 86% behind the plaque, #241708 at the bottom (sampled from the
  user's reference); waves line recolored to cream TEXT_PRIMARY.
  Gotcha: StyleBoxTexture has no `set_corner_radius_all` in Godot 4.4 —
  calling it aborted the function; removed, panel corners are square
  under the frame. (3) Gears: 320×107 → 470×156 (wider than the 320px
  panel), `clip_contents = true` on the panel so the outer halves are
  actually cut at the panel edges, GEARS_TINT 1.16 brightening →
  Color(0.62, 0.57, 0.50) darker/desaturated, still behind the 260×86
  plaque; "출전" fully readable. (4) Lobby BGM: soft cheerful music-box
  loop synthesized by `tools/gen_bgm.py` (120 BPM, 4/4, 16 bars = 32.0s,
  C major I–vi–IV–V → I–vi–V–I, pentatonic melody, sine + soft harmonics
  with ~1.2s decay, no drums) → `audio/bgm_lobby.ogg` (100,621 bytes,
  Vorbis q5; .ogg binary ships in the web zip only, `.import` is text
  and pushed). Lobby `_start_bgm()` autoplays at -18 dB with
  `loop = true` (the .import default is loop=false, and this Godot
  version has no `loop_begin`/`loop_end` on AudioStreamOggVorbis); the
  player is a lobby child so it stops on scene change — battle stays
  SFX-only. Mute: `GameState.muted` is now persisted in
  `user://save.json`; the battle mute button writes it through, and the
  lobby applies it to its SoundManager and the BGM. (5) Deliberately
  NOT done at the time: the recipe/gallery ~5s first-open freeze — the user cancelled
  it ("일단은 냅둬"), they will fully redo those two screens after the
  lobby design is finished. UPDATE 2026-11-26 (GDD ch. 30): the user
  asked for the GALLERY overhaul after the lobby was declared final, so
  the gallery is now redone (all 39 towers illustrated, freeze gone:
  first open ~400ms, see the gallery bullet below). UPDATE 2026-11-26
  (GDD ch. 31): the RECIPE book got its own redesign the same day
  (same reference treatment as the gallery — see the recipe bullet
  below; first open 11076ms → ~300ms, BenchPreview gone).
  (6) Thin-line refinement (same day, GDD
  ch. 29 §29.8): the user said the frame still sat inside the panel and
  the outermost thin gold line must sit exactly on the panel edge.
  Cause: the line itself is inset inside the cropped texture (measured
  off the 262×647 crop: line at x 14.5 / 245, y 25 / 638.5 — i.e. 14.5px
  left, 25px top, 17px right, 8.5px bottom), and NinePatch border bands
  are drawn unscaled, so fitting the texture to the panel rect left the
  line floating inside (verified in the old render: 14px / 17px / 8px
  inside on left / right / bottom). Fix: `_layout_preview_frame()` now
  expands the NinePatchRect outward by exactly those insets
  (`FRAME_LINE_INSET_TOP_LEFT (14.5, 25)`, `FRAME_LINE_INSET_BOTTOM_RIGHT
  (17, 8.5)`); the probe's frame check expects the expanded rect.
  Re-verified by pixel measurement in fresh renders: the line straddles
  the panel edge within ±2px on all four sides at both 1280×720 and
  1600×900. Re-verified: `tests/lobby_probe.gd`
  LOBBY_PROBE_OK (459, incl. new frame + BGM checks),
  `tests/lobby_worldmap_test.tscn` LOBBY_PROBE_OK (136),
  `tests/lobby_click_test.tscn` LOBBY_CLICK_OK (23),
  `tests/lobby_launch_test.tscn` LAUNCH_TEST_OK (14),
  `tests/smoke_test.gd` SMOKE_TEST_OK; real-render draw calls
  **140 / 130** at both 1280×720 and 1600×900 (unchanged); renders at
  `~/workspace/lobby-verification/lobby_shot_1280.png`,
  `lobby_shot_1600.png` (+ cleared/stage10 variants).
- **Lobby info chip moved — FINAL lobby change (2026-11-26, GDD ch. 29
  §29.9):** the user declared this the really last lobby change
  ("이제 진짜 최종이야. 로비는."). One layout move only, in
  `scripts/lobby.gd`: the preview panel's info chip (drawn stars +
  difficulty label + waves/entrances/gimmick, same dark-translucent
  style, same content, same difficulty proposal 1,1,2,2,3,3,4,4,5,5)
  moved from overlaid top-left on the concept art to a normal child of
  the preview vbox, horizontally centered in the 320px panel (296 wide,
  same as the name banner) directly above the name banner, between the
  art and the banner — the art is fully uncovered now. The art
  (EXPAND_FILL) gives up the chip's height, so nothing overlaps and the
  panel never overflows; art min height 240 → 200 to make room. The info
  label autowraps, so the longest gimmick line (S6 "봉인된 슬롯 16개
  (마력석 30에 해제)") fits inside the 296px chip — verified on one line
  in the stage-6 render. `_refresh_preview()` no longer re-measures the
  chip by hand; `_layout_preview_frame()` positions the border only.
  Re-verified: `tests/lobby_probe.gd` LOBBY_PROBE_OK (483, incl. new
  `_run_chip_checks` for stage 1 + stage 6: centered ±2px, no overlap
  with art or banner, lower block inside the panel),
  `tests/lobby_worldmap_test.tscn` LOBBY_PROBE_OK (136),
  `tests/lobby_click_test.tscn` LOBBY_CLICK_OK (23),
  `tests/lobby_launch_test.tscn` LAUNCH_TEST_OK (14),
  `tests/smoke_test.gd` SMOKE_TEST_OK; real-render draw calls
  **140 / 130** at both 1280×720 and 1600×900 (unchanged); renders at
  `~/workspace/lobby-verification/720p/lobby_shot.png` (stage 1) and
  `lobby_shot_stage6.png` (stage 6) + `900p/` 1600×900 variants.
  Nothing else touched: name banner, waves line, launch button, frame,
  gradient, gears, BGM, blue aura, islands, dotted path, logo,
  hover/press effects, launch loading screen, recipe/gallery.
- **Locked-stage launch overlap fix (2026-11-26, GDD ch. 29 §29.10):**
  bug fix, not a design change — the "lobby final" declaration stands.
  Clicking a locked island used to show the locked message right below
  the launch button, where it collided with the gears' bottom overhang
  and the frame's lower border. Now a locked click hides the whole
  launch control (plaque + gears + 출전) and shows the locked message
  ("이전 스테이지를 클리어해야 합니다", 18px bold gold) centered in the
  same 296×98 slot; an unlocked select restores the button. Selection
  refusal is unchanged (a locked click still does not change
  `_selected_stage`). Verified: `tests/lobby_probe.gd` LOBBY_PROBE_OK
  (1236, incl. 8 new locked-launch checks), `tests/smoke_test.gd`
  SMOKE_TEST_OK, `tests/lobby_locked_shot.gd` LOBBY_LOCKED_SHOT_OK
  (locked-state frame 138 draw calls); renders at
  `~/workspace/lobby-verification/lobby_shot_locked.png` (message in
  place of the button) and `lobby_shot_unlocked.png` (button normal).
- **Tower gallery overhaul (2026-11-26, GDD ch. 30):** after the lobby
  was declared final, the user asked for the gallery (타워 도감) to be
  redone to match their reference image
  (`Gemini_Generated_Image_mx4hq6mx4hq6mx4h.jpg`). `TOWER_ART` in
  `scripts/lobby.gd` now covers all 39 towers (the new 26 stems:
  flamespray, coolspray, guardian, mace, magma, amplifier,
  freezecrystal, rod, ballista, furnace, snowtower, golem, obelisk,
  stele, crusher, ifrit, zeroguardian, executor, judge, valkyrie,
  omega, ra, skadi, akashic, scrap, chimera — `assets/art/towers/
  t-<stem>.webp`, 600×600, via `tools/prep_gallery_art.py`;
  the old 13 had their dark-navy bg normalized to pure black, backups
  in `~/workspace/gallery-art/orig-13/`). The pure-black backgrounds
  were stripped to transparent alpha the same day (see the
  background-removal bullet below), so the art is now RGBA. Panel 1080×640, dark warm
  near-black brown, double gold border (outer 2px BRASS + inner 1px
  BRASS), 4 gear corner ornaments (64px, cropped from
  `launch-gears.png` → `assets/art/gallery/gear-corner.png`,
  rotated 0/90/180/270), cyan "타워 도감" title + "해금 X / 39" +
  subtitle + gold "닫기" (primary button), 5-column scroll grid.
  Unlocked cards: illustration + gold name + "N티어 · 원소 · 역할" on
  near-black; locked cards: black silhouette (`sil_<stem>.png`) on a
  lighter slate bg + `chain-drape.png` across the top +
  `padlock.png` centered at the bottom, NO text. The BenchPreview
  branch is gone from the gallery entirely (the recipe book dropped
  BenchPreview the same day too — see the recipe bullet below).
  First-open freeze fixed: 3114ms → ~400ms
  headless (`tests/gallery_timing.gd`, kept in the tree for
  before/after numbers; second open 0ms). Gallery-open draw calls
  (real render, Xvfb + Mesa): **87** (13-unlocked mix) / **79** (all
  39) / **138** (all 39 scrolled to tiers 4–5) — under 200 because
  the lobby content hides while the gallery is open
  (`_lobby_content` + `_preview_border`, driven by the overlay's
  `visibility_changed` via `_on_gallery_visibility_changed`, so any
  close path restores the lobby). Two render-round fixes: (1) locked
  silhouettes were invisible on near-black → slate locked bg;
  (2) the gear TextureRects drew at 120px instead of 90px (texture
  set before `EXPAND_IGNORE_SIZE` clamps the size up to the texture
  minimum) and the top-right gear covered the 닫기 button → 64px
  gears with `expand_mode` set before the texture, header indented
  60px each side. Re-verified: `tests/lobby_probe.gd`
  LOBBY_PROBE_OK (1228, incl. new `_run_gallery_checks`: 39 cards,
  ZERO BenchPreview nodes, silhouette + chain + padlock + no text on
  locked cards, count label, close-button + direct-visibility close,
  gear size / no button overlap),
  `tests/lobby_worldmap_test.tscn` LOBBY_PROBE_OK,
  `tests/lobby_click_test.tscn` LOBBY_CLICK_OK,
  `tests/lobby_launch_test.tscn` LAUNCH_TEST_OK,
  `tests/smoke_test.gd` SMOKE_TEST_OK; renders at
  `~/workspace/gallery-verification/gallery_shot.png` (13-unlocked
  mix), `gallery_shot_all.png` (all 39),
  `gallery_shot_all_scrolled.png` (tiers 3–5). Shot script:
  `tests/gallery_shot.gd` + `.tscn`, `tools/gallery_shot.sh`.
  Still differs from the reference (honest): 닫기 is a solid gold
  button, not the reference's dark plaque; the count number is not
  cyan; a scrollbar shows; corner gears are 64px, smaller than the
  reference's. Lobby map, preview panel, BGM untouched.
- **Gallery illustration background removal (2026-11-26, GDD ch. 30
  §30.9):** the user pointed out each illustration's pure-black square
  background showed inside the gold-framed card. Fix:
  `tools/strip_gallery_bg.py` removes only the edge-connected
  near-black region (flood fill, threshold T=16 measured from corner
  values, 2px alpha feather) — never a global luminance threshold, so
  dark tower parts survive. All 39 `t-<stem>.webp` are now RGBA
  600×600 (backups in `~/workspace/gallery-art/orig-black-bg/`);
  contact sheets composited over the card colors
  (`~/workspace/gallery-verification/contact_sheet_card_image_bg_5_5_8.png`,
  `contact_sheet_card_panel_bg_26_23_20.png`) show no black box on any
  tile, and fresh renders (`gallery_shot_all.png`,
  `gallery_shot_all_scrolled.png`) confirm the towers float cleanly in
  their frames. Honest fringe notes: t-deus / t-doll / t-rift / t-surtr
  have glow that legitimately touches the frame corners (in the source
  art, not leftover background); t-omega's golden halo has a faintly
  straight edge at high zoom. Gallery first open re-measured at 501ms
  after the strip (was ~400ms; second open 0ms). The same transparent
  art is reused by the recipe book (see the recipe bullet below).
- **Recipe book redesign (2026-11-26, GDD ch. 31):** right after the
  gallery, the user asked for the recipe book (조합식) to get the same
  treatment against its own reference image
  (`Gemini_Generated_Image_iomiooiomiooiomi.jpg`). Same dark warm
  panel as the gallery (1080×640, double gold border, 64px gear corner
  ornaments, cyan "조합식" title with the `recipe-flask.png` emblem at
  left) — but the 닫기 button IS the reference's dark plaque with gold
  trim (`_make_dark_plaque_button`), not the gallery's solid gold.
  Rows are full-width ornate bars: one generated texture
  (`assets/art/recipe/recipe-row-bar.png`, 1040×86, PIL — dark warm
  gradient, double gold border, pointed ends, transparent outside, 1
  draw call each) with `[illustration] name + [illustration] name =
  [illustration] name` and gold `+`/`=` signs; ingredient names cream,
  revealed result names gold. Illustrations are the same transparent
  2D tower art the gallery uses (`TOWER_ART`, `t-<stem>.webp`), drawn
  DIRECTLY on the bar — no backing panel of any kind, so no black box
  behind any tower image (the user's hard requirement: "이번에도 배경이
  겹치게 하면 안돼"). Reveal rule (hard): a result shows its
  illustration + name ONLY if the player fused it themselves
  (`_gs.discovered_recipes`) — otherwise, INCLUDING every hidden-tower
  result (H-1–H-4), the result slot shows ONLY the black silhouette
  (`sil_<stem>.png`) + `???`, no name, no illustration, no stats.
  First-open freeze fixed: 11076ms → ~300ms headless
  (`tests/recipe_timing.gd`, 33 rows; second open 0ms). Two-step cause:
  (1) BenchPreview SubViewports (~100 of them, one per tower slot)
  were the ~11s; removing them got to ~1100ms. (2) The remaining ~800ms
  was Korean text shaping — every Label shapes its text at ~7ms a pop
  (measured `tests/recipe_label.gd`; ASCII labels are ~0.1ms, warm cache
  does not help) and the book has ~130 name labels — so names are
  pre-rendered white PNG textures (`tools/gen_recipe_name_textures.py`,
  NotoSansKR regular + bold at 2x, `assets/art/recipe/names/n-<id>.png`
  / `n-<id>-b.png`, tinted cream/gold/grey with `modulate`; Label
  fallback if a texture is missing). 4-ingredient rows (6-tier +
  hidden) are wider than the panel, so `_fit_recipe_rows()` scales
  those rows' HBox down around its own center after layout (0.78–0.97;
  2-ingredient rows stay at 1.0) — three render-round fixes to get
  there: fitting before layout read the pre-layout 301px width and
  shrank every row to ~46%; pivoting on the row center instead of the
  HBox center pushed 6-C/6-D results out of view. Recipe-open draw
  calls (real render, Xvfb + Mesa): **74** (6-discovered mix) /
  **115** (mix, scrolled to the hidden rows) / **74** (all 33 revealed)
  / **110** (all 33, scrolled to 5–6 tier) — under 200 because the
  lobby content hides while the book is open (same
  `visibility_changed` pattern as the gallery,
  `_on_recipe_visibility_changed`). Re-verified: `tests/lobby_probe.gd`
  LOBBY_PROBE_OK (1236 ok, 0 failures),
  `tests/lobby_click_test.tscn` LOBBY_CLICK_OK,
  `tests/lobby_launch_test.tscn` LAUNCH_TEST_OK,
  `tests/smoke_test.gd` SMOKE_TEST_OK; renders at
  `~/workspace/gallery-verification/recipe_shot.png` (mix),
  `recipe_shot_hidden.png` (hidden rows),
  `recipe_shot_all.png` (all 33 revealed),
  `recipe_shot_all_mid.png` (5–6 tier). Shot script:
  `tests/recipe_shot.gd` + `.tscn`, `tools/recipe_shot.sh`. Honest
  gaps vs the reference: a scrollbar shows (33 rows need scrolling);
  t-omega's soft golden halo has a faintly rectangular edge if you zoom
  to 4x (at row size it reads as a glow aura, not a box — the art's own
  halo, not a background, so no fix was attempted); the lobby-content
  hide handlers of the gallery and the recipe book do not know about
  each other (unreachable from the UI — the other overlay's button
  hides with the lobby content — noted in the code, not fixed, to keep
  the gallery code untouched). The gallery comment in
  `_build_gallery_card` saying "the recipe book still uses
  BenchPreview" is now stale (gallery code untouched by design).
- **Three fixes in one build (2026-11-26, GDD ch. 32):** the user
  approved the two honest gaps from the gallery/recipe round and added
  two gameplay changes. (1) Scrollbars hidden in both overlays
  (`vertical_scroll_mode = SCROLL_MODE_SHOW_NEVER` on both
  ScrollContainers; scrolling still works — verified with real wheel
  events, gallery 0.0 → 275.0 → 0.0, recipe 0.0 → 310.0 → 0.0, and
  both scrollbars report `visible == false`) and the gallery's 닫기
  changed from solid gold to the dark plaque with gold trim
  (`_make_dark_plaque_button`, same as the recipe book — no size tweak
  needed, 56×72 both). Note: mouse-drag scrolling is NOT a desktop
  gesture in Godot 4.4 by engine design (the ScrollContainer only
  accepts drags when a touchscreen is available), so wheel is the
  verified desktop gesture and iPad touch-drag still needs a live-device
  check. (2) Bench auto-stacking: same-type bench towers stack with a
  "×N" badge (N>1), keyed on tower id + enhancement level (+0 and +3
  of the same id are different stacks, since placement/fusion inherit
  the level). `bench_count` parallel array + `_bench_add` /
  `_bench_take_at` / `_bench_take_id` helpers used by every consumer
  (summon, carryover restore, refresh, place-out, fusion bench-first
  consumption, H-1 scrap picker, checkpoint save); taking one out
  decrements, the stack vanishes at 0. The bench is now wrapped in a
  horizontal ScrollContainer so 30+ towers stay reachable (verified:
  36 towers in 12 stacks, all buttons reachable). Checkpoint saves
  stacks expanded (id repeated N times in `benchTowerIds` + parallel
  `benchTowerEnhance`; `set_checkpoint` gained an optional
  `bench_enhance` param, old saves restore at +0). Also fixed two
  pre-existing gaps on the same path: `_ready` never called
  `_refresh_bench()` (a carried-over bench was invisible until the
  first summon), and the checkpoint saved bench ids with no levels (a
  carried +N bench tower lost its level on the next carryover).
  Verified by `tests/bench_stack_test.gd` (BENCH_STACK_TEST_OK, 59
  checks). (3) Stage-clear celebration: a gold "축하합니다!" banner
  (40px bold brass + dark outline, looping alpha pulse, no extra draw
  calls) above the clear overlay title, and a synthesized fanfare
  (`audio/clear_fanfare.wav`, 2.70s, brass-like C-major arpeggio
  C4–C6 + final chord, generated by `tools/gen_sfx.py`) played on
  stage clear — it REPLACES the old `stage_clear` call there
  (`stage_clear` stays the Well of Desire jackpot sound). Stage 10
  shows the grander "모든 스테이지 클리어!". The fanfare goes through
  `SoundManager.play()`, so mute applies; also fixed the battle's
  SoundManager starting unmuted even when `GameState.muted` was true.
  Clear-overlay frame: 73 draw calls. Re-verified:
  `tests/lobby_probe.gd` LOBBY_PROBE_OK (1280 checks),
  `tests/smoke_test.gd` SMOKE_TEST_OK; renders at
  `~/workspace/battle-verification/clear_overlay.png` and
  `clear_overlay_s10.png`. Honest gaps: bench items are 146px tall vs
  the 118px bottom bar, so populated bench items overflow the bar's
  top edge slightly (pre-existing); the fanfare tone was verified
  headless only — the user should listen to it.
- **Balance pass (2026-11-25, Stage-1 playtest feedback):** economy
  loosened — start mana 90 → 105, wave-clear bonus base 14 → 18, kill
  rewards basic/fast 1 → 2, tank/special 2 → 3 (first fusion ~waves
  3–4 and no 3-tier before wave 2 are kept). **Boss every 5 waves**
  (was 10): 44 boss waves across 220; the stage-final boss is the
  "true" boss, other boss waves spawn the same boss type at 60% HP.
  **Bosses weaker:** final boss HP ×80 → ×45 of normal (S10 final
  ×120 → ×67.5), mid boss ×27; boss armor/magicResist 5 → 3, shields
  scaled to the new HP at the same %. **강화석 (Enhancement Stone):**
  boss kills drop it (mid 1, final 2); spend 1 in the tower info panel
  to reinforce a tower +1 level (+10% damage, max +5); fusion keeps
  the higher level of the ingredients; levels persist through campaign
  carryover. The merchant's boss scroll (25 ether) is how you get
  more stones — it summons an extra boss on the next boss wave.
- **M4 — stages 2–10 playable + per-stage themes (done, 2026-11-26):**
  all 10 stages open in the real battle scene. Grids grow 13×10 →
  24×14 (area 130 → 336), entrances 1 for stages 1–4, 2 for 5–7, 3
  for 8–10; buildable slots (from `data/stages.json`, verified by the
  M4 test) are 77 / 81 / 103 / 110 / 128 / 132 / 161 / 158 / 195 /
  214 — every stage clears its GDD slot floor (60 / 45 / 45 / 45 /
  45 / 40 / 40 / 40 / 35 / 35). Waves 10 / 15 / 15 / 20 / 20 / 25 /
  25 / 30 / 30 / 30 = 220 total, boss every 5 waves (44 boss waves,
  final-wave boss is the true boss, other boss waves spawn the same
  boss at 60% HP); wave spawns are split across entrances (never
  multiplied), secondary entrances start 2.5 s late, bosses spawn
  only on the main entrance. Sequential unlock (only Stage 1 open at
  first) and campaign carryover (field + bench towers with
  reinforcement levels, mana / ether / stones, recipes; the field
  starts empty with towers on the bench) both work across stages.
  Stage gimmicks (M4 decisions, `scripts/battle.gd`): **S3 altar** —
  towers on the 4 front-column altar cells ([1,0], [1,2], [1,4],
  [1,6]) deal +20% damage; **S5 high ground** — full range on the
  12-cell dune ridge (cols 13–16 × rows 0–2), range −15% everywhere
  else; **S6 sealed slots** — 16 eastern slots unbuildable until
  unlocked by clicking for 30 mana stones each (S6's 132 slots
  include the 16 sealed ones; 116 are buildable at start); **S8
  frost** — at the start of waves 5 / 10 / 15 / 20 / 25 / 30, 6
  random slots are frosted and towers there attack 40% slower
  (×0.6) until the next re-roll. Per-stage themes
  (`scripts/stage_theme.gd` + `scripts/stage_scenery.gd`) run bright
  → dark: relative brightness 1.00 (S1 sunlit meadow) → 0.94 → 0.83
  → 0.74 → 0.73 → 0.67 → 0.57 (S7 ashen battlefield) → 0.55 → 0.49
  (S9 burning village) → 0.39 (S10 abyss), strictly decreasing, each
  stage with its own ground / sky / fog palette and prop set.
  **Blender models:** tier 1 (6: 1-A–1-F), tier 2 (9: 2-A–2-I) and
  tier 3 (6: 3-A–3-F; 3-G/3-H are proposal-only) are real Blender
  `.obj` models (`models/tower_*.obj`, generators in
  `tools/build_heroes_t1/t2/t3.py`), each with a procedural fallback
  if its file is missing. Tier 4 / 5 / 6 and the 4 hidden towers are
  still the code-built generic models (`Tower._build_generic`) —
  the M4 "final glTF for all towers" goal is only partly done, and
  the rest is M5+ work. New headless tests:
  `tests/m4_stages_test.gd` (629 lines: data, scene, spawn split,
  gimmicks, panning, unlock/carryover, a live S5 wave — prints
  `M4_STAGES_OK`) and `tests/m4_theme_probe.gd` (177 lines: theme
  application, brightness steps down, busy-scene draw-call estimate
  < 200 — prints `M4_THEME_PROBE_OK`). Neither test simulates a full
  per-stage playthrough, so combat balance still needs the user's
  in-game playtest. Full M4 record: GDD chapter 17.
- **NPC presentation (2026-11-25):** the merchant and the well are real
  3D objects in the battle map, not text buttons — see
  [NPC presentation](#npc-presentation) below.
- **Difficulty rebalance + settings + bench sell + upgrade merchant + map rows + draw-call audit (2026-11-26, GDD ch. 33–36 + §22.7):**
  Stage 5 waves 17–18 were unwinnable with 6+ tier-6 towers — root cause
  was the wave curve itself (`enemyHpScalePerWave` 1.32 compounded to
  195× across a stage while tower DPS grows only ~112× T1→T6; S5W18
  total HP was 736,753). Fix: 1.32 → **1.09** (`data/balance.json` v2),
  wave-composition smoothing (`tools/smooth_waves.py`, adjacent-wave
  ratio cap 1.56× non-boss), S5 final-boss escort trim. S5W18 total HP
  736,753 → 21,249; S10W30 86.2M → 325k. Headless DPS-vs-HP simulation
  (`tools/sim_balance.py`, NO-upgrade baseline) clears all 10 stage
  finals with 0 leaks; worst margin S5W20 1.28×. Regression test
  `tests/balance_curve_test.gd` (BALANCE_CURVE_OK). Settings panel
  (`scripts/settings_panel.gd`, one panel, two entry points: lobby
  gear-emblem button (56px, `assets/art/lobby-ui/settings-gear-button.png`)
  + battle HUD settings button (real Button: gear icon + "설정" text label)) with three persisted toggles
  — 배경음악, 효과음, 일반몹 체력바 표시 (default ON, boss bar never
  affected; old `muted` migrates to the two audio flags). Bench towers
  are sellable from the same info panel as field towers (flat +10
  마력석 refund, one per sale). Upgrade Merchant: a new "업그레이드"
  section inside the Dark Merchant shop — tiers 1–6 × attack/attack-speed
  tracks (+5%/level to all towers of that tier, base costs 30/50/80/120/
  180/250 마력석, +20% per level bought, no cap; multiplicative with
  Enhancement). Lobby map rows are now 3,4,3 (bottom 1–3, middle 4–7,
  top 8–10). Draw-call audit: the old estimator undercounted busy by
  ~66; fixed HP-bar shadows, orthogonal sun shadows, bench-preview
  lights, corpse hiding — S1 live busy 260 → 205, S10 252 → 174
  (honest estimate S1 185, S10 156). `tests/smoke_test.gd` balance
  expectations updated to the 1.09 curve (S10W30 final is raw-DPS
  killable since the rebalance).
- **Design pass (on M1):** design-guide tokens applied — `scripts/theme.gd`
  holds the guide's color tokens (ch. 5); towers follow the triple-coding
  rules (tier = base-ring count + border color, element = core light,
  role = silhouette, ch. 11); enemies are dark with danger HP bars and a
  boss ring (ch. 12); HUD is dark surface + brass primary / ether
  selection (ch. 9/10); warm sun + Stage 1 meadow palette (ch. 3/14).

- **Sheet patch Phase 0 + minimum 1st patch (2026-11-30, GDD ch. 2.8/3/8/9/10/15/33/35/36/37):**
  the user's design sheet ("디펜스 게임 초안", Google Sheets) is a NEW design, not a patch — direction B
  (keep the game structure, borrow content only; numbers recalculated to the game curve), S/I/A stays a design
  language only (flat stats in `towers.json`), the sheet's T4 4 towers demoted to [제안] (0 adopted), and the
  crit ×2.0 re-fit (game crit is ×2.0, sheet assumed 1.5× — high-crit tower damage lowered ~10–15%).
  Data-only, no `balance.json` change, no save-structure change.
  `data/towers.json` v3: 45 → **51 towers** — 19 number swaps (ADOPT) + 6 new towers (1-G 강철 톱니, 1-H 그림자 정령,
  2-J 톱니 분쇄기, 2-K 심연의 제단, 6-E 만물의 크로노스, H-5 심연의 군주 벨페고르).
  6-D 데우스 엑스 마키나 is now a hybrid: direct damage (100/3.6/5.0, chain 4, crit 50%) + its support buffs;
  the combat loop fires any tower with attackSpeed > 0 regardless of damageType, so this works data-only
  (the merchant attack track still does not apply to it — damageType "none" gate; the speed track does).
  `data/enemies.json` v4: 84 → **121 enemies** — 30 renames to the sheet roster names + 37 new elite/flying/variant
  entries (elite = HP ×2.4, armor/magic-resist 2, physical resist 30% tank / 15% other, reward ×2).
  `data/waves.json` v4: spawn totals unchanged; from wave 11, 10% of non-boss spawns are replaced by elites under a
  budget cap (wave total ≤1.15× its baseline, ≤1.58× the previous wave). `data/recipes.json` v3: 4 new recipes
  (2-J = 1-G+1-A, 2-K = 1-H+1-B, 6-E = 5-D+4-D+3-E+1-H, H-5 = H-2+H-3+4-F+1-H); 1-G/1-H are tier-1 summon seeds
  with no recipe by design. Count guards updated (`scripts/data_loader.gd` 51/121, `tests/smoke_test.gd` 51/121/8 tier-1).
  Verification: headless sim clears all 10 stage finals, 0 leaks (worst margin now S2W15 1.32×, was S5W20 1.28×);
  smoke 6/6 OK; M4_STAGES_OK; draw calls unchanged (estimate S1 busy 185, live 202).
  Boss ratios kept (final ×45, mid ×27, S10 final ×67.5); dodge is now fixed per archetype
  (basic/tank/special 10%, fast 20%, flying special 15%), boss 0%.
  Deferred to Phase 2 (code): splash/ground zones, summons, curse (1-H/2-K), time-stop (6-E), DoT (H-5),
  control/pushback resist + H-4 interaction, auto-active toggle, CDR, flight-special, status-stack cap,
  sheet-T4 promotion review (max 2). The other 38 sheet decisions (결-4–결-43 except 결-1/2/3/29) are still open — see GDD ch. 15.

- **Battle HUD rework (2026-11-30, GDD ch. 33/39):** mute button removed (mute lives in the
  settings panel only); settings is now a real Button — gear icon + a real "설정" text label
  (the baked text in the 36px emblem was illegible); "속도 x1" cycle button replaced by
  pause/play/fast-forward icon buttons (drawn glyphs, `scripts/hud_icons.gd` — the font has no
  ▶ ⏸ ⏩; pause is new, `Engine.time_scale = 0`, active state reads gold); bottom-right
  욕망의 우물 + 어둠의 상인 shortcut buttons (merchant greyed out until he is on the map,
  shop opens on click only, never auto); floating combat text — damage numbers, gold crits,
  blue 회피, teal 보호막 (`Enemy.damage_dealt` signal, caps 3/enemy + 24 total, ~0.9s);
  expandable bench — 펼치기 ▲ grows the bar to 2 rows of 7 with vertical scroll, 접기 ▼ back
  to one row (drag/click/sell still work); bench towers show their gallery illustrations
  (39/51 have art — new 1-G/1-H/2-J/2-K/6-E/H-5 have none yet and keep the small 3D preview;
  fallback undecided, see GDD ch. 15); top/bottom bars shrunk ~10% (top 44→40px, bottom
  118→106px, HUD text 16→14px, bench art 64→56px). The 146px-bench-item overflow is fixed
  (items now 92px: 56px art + 34px compact name button via a FontVariation that trims the
  font's excess leading — Godot reports 48px line height for 16px NotoSansKR vs 23px real).
  Verification: HUD_REWORK_PROBE_OK (46 checks, `tests/hud_rework_probe.gd`); smoke 4/6
  (2 known flakes: draw-call estimate 204 once, lives RNG once); SETTINGS_BENCH_SELL_TEST_OK,
  BENCH_STACK_TEST_OK, STAGE1_DECOR_PROBE_OK, M4_STAGES_OK; before/after renders
  (`workspace/hud-rework/`, Xvfb 1280×720). Draw calls informational only: 146/146/150/147 →
  109/109/113/110 (bench 3D previews became illustrations).

- **Launch target change — mobile → Steam (PC) (2026-11-30):** the release target is now Steam, not mobile.
  Reason: draw calls after the sheet patch will not stay phone-manageable. The mobile <200 draw-call ceiling
  (M1 criterion) is retired as a pass/fail gate — draw calls are informational numbers only, and no visuals are
  cut for them. The web export (iPad Safari) stays as the demo/test vehicle, not the release build.
  Decided (2026-11-30): cheap paid Steam launch; Soul Beads + ads removed entirely (no bead cost per attempt,
  no max 5, no 15-min regen, no ad button/service). Stage attempts become unlimited; sequential unlock and
  campaign carryover stay. Price not yet set. The removal work runs as the next round after this patch lands
  (to avoid colliding on the GDD/push). Godot 4.4 exports Windows/Linux natively; Steamworks integration +
  store page are not started. No Steamworks or monetization/ads code changes in this patch.

## How to run

Requires Godot 4.4 stable.

```sh
# Play (editor or CLI)
godot --path . scenes/main.tscn

# Headless smoke test (no graphics — logic + data checks)
godot --headless --path . -s tests/smoke_test.gd

# M4 headless tests (stages 2-10 + per-stage themes)
godot --headless --path . res://tests/m4_stages_test.tscn
godot --headless --path . res://tests/m4_theme_probe.tscn
```

On PC: open the project in the Godot editor and press Play, or run the
command above. Drag empty ground to pan, mouse wheel to zoom, click a
bench tower then click a pad to place it, click a placed tower for
fusion / sell.

## Web export (M1 verification on iPad Safari)

No Mac, so iOS export is impossible — the web build is how the user
plays M1 on iPad. The preset is `export_presets.cfg` ("Web", regular
variant, **thread support OFF** — Safari needs the non-threaded build).

```sh
# Requires Godot 4.4 export templates installed.
godot --headless --path . --export-release "Web" ../web-export/index.html

# Serve over local Wi-Fi from a PC and open on iPad Safari:
cd ../web-export && python3 -m http.server 8000
# iPad Safari -> http://<PC-IP>:8000/ (same Wi-Fi)
```

The top-right overlay shows live `FPS | 드로우콜` — the M1 pass check
is FPS 30+ and draw calls < 200 in busy Stage 1 combat. Web numbers
are indicative only; final on-device iOS measurement needs a Mac/Xcode.

## Controls

| Input | Action |
|---|---|
| Left-click bench tower, then click a pad | Place tower |
| Left-click placed tower | Select (fusion / sell / reinforce) |
| Drag empty ground | Pan camera |
| Mouse wheel | Zoom |
| 소환 | Summon random Tier-1 tower (30 mana) |
| 웨이브 시작 | Start wave (early-start bonus: +2 per 5s left, cap +8) |
| 강화 (tower panel) | Spend 1 강화석: +1 level, +10% damage (max +5); boss kills drop 강화석 (mid 1, final 2) |
| Click the well (stone well by the entrance pond) | Open Well of Desire betting (10 / 30 / 50, anytime) |
| Click the merchant (when present) | Open merchant shop (exchange 20:1, boss scroll 25 ether — extra boss = extra 강화석, 3/stage) |

## NPC presentation

**Well of Desire** — a permanent 3D object in the battle map, not a
button: stone well + wooden roof/beam + bucket + rope, glowing ether
water, at the field edge near the entrance pond (`Vector3(-16.5, -0.25,
-12.5)`), never on a path or pad. Click/touch it at **any** time — prep
or combat — to open the betting UI (10 / 30 / 50; jackpot 4% 7x, big
12% 3x, small 18% 2x, miss 66%, EV 1.00, unlimited uses). Opening it
does **not** pause combat. Clicking empty ground closes it.

**Dark Merchant** — a 3D hooded character (dark violet cloak, glowing
amber eyes, brass clasp, lantern, goods cart) that appears per the GDD
d6 rule: at the end of every wave roll d6, appears on 4+ (threshold −1
on a miss, min 2, reset to 4 on appearance). When he appears he
**slides in** from the map edge (1.2 s smoothstep) to a random spot
near the field edge and a laugh-like SFX (`merchant_laugh`, synthesized
chuckle tones, not a recorded laugh) plays **on slide-in only**. The
shop window **never auto-opens** — it opens only on player click/touch.
When the next wave starts he **slides out** the same way; he never
pops in or out. Both NPCs are picked via the same raycast/tap picking
as towers; `project.godot` sets `pointing/emulate_mouse_from_touch`
so iPad Safari taps arrive as mouse events. The old HUD text buttons
(🎩 상인 / 🌀 우물) were removed — the 3D objects are the only access.

## Project layout

```
project.godot          Godot 4.4, GL Compatibility renderer, landscape
scenes/main.tscn       Battle scene (any stage 1-10)
scenes/lobby.tscn      World-map lobby (10 stage islands + dotted path)
scripts/
  data_loader.gd       JSON data loading + validation
  battle.gd            Terrain gen, camera, game loop, combat, HUD,
                       M4 stage gimmicks (S3 altar / S5 range / S6
                       sealed slots / S8 frost)
  stage_theme.gd       Per-stage theme table (bright -> dark, M4)
  stage_scenery.gd     Per-stage terrain re-tint + prop sets (M4)
  tower.gd             Tower models: Blender .obj for tiers 1-3,
                       procedural generic for tier 4+ / hidden
  enemy.gd             Placeholder enemy models + path following
  projectile.gd        Projectiles + hit
  sound_manager.gd     Pooled SFX (28 WAVs, attack throttle)
data/                  towers/recipes/enemies/waves/stages/balance/monetization
audio/                 28 synthesized WAV SFX (see tools/gen_sfx.py)
fonts/                 Noto Sans KR (Regular/Bold, OFL)
models/                Blender .obj tower models, tiers 1-3 (21 towers)
tests/smoke_test.gd    Headless smoke test
tests/m4_stages_test.gd   Headless M4 test: stages 2-10 playable
tests/m4_theme_probe.gd   Headless M4 probe: per-stage themes
```

## Design source

Game design document (43 pp, Korean): `../clockwork-and-spirits`
is the Flutter project; the GDD docx lives in the shared workspace
under `merge-tower-defense-gdd/`. Migration plan:
`../clockwork-and-spirits/3D-MIGRATION-PLAN.md`.

## M5 — design finish/polish (done, 2026-11-26)

- **Fixed NPC spots:** the Well sits in a stone plaza on the west skirt
  (north end, entrance side) with a lantern, signpost and pulsing ether
  glow ring; the Merchant always slides to a permanent awning stall on the
  east skirt with a pulsing amber glow ring. Both spots are grid-relative
  (work on stages 1–10), never on path/pads/obstacles. Behavior unchanged:
  well always usable, merchant d6 slide-in/out, shop opens only on click,
  laugh SFX on slide-in only. Tapping the empty stall explains the
  merchant comes after a wave ends.
- **Difficulty correction:** the runtime never applied a stage multiplier
  (`balance.json` stageHpMultiplier 2.4 / waveHpScale 1.13 were dead keys),
  so S4W1 mobs had S1W1 HP. Fixed in data: per-stage base-HP factor
  ×1.35^(s−1) capped ×6 baked into `enemies.json`; wave factor 1.31 → 1.32;
  boss armor 3+(s−1)//2, slowResist 0/0.25/0.35/0.5, boss speed
  0.5/0.55/0.6 by stage band. S1W5 boss +3% (still 2-tier killable);
  S4W10 mid boss 2.6×, S10W30 final 7.5×. Economy, boss-every-5-waves and
  Enhancement Stone rules untouched. Full record: GDD chapter 18.
- **Final Blender models:** T4 (6 confirmed), T5 (4), T6 (4), hidden (4)
  and enemy archetypes (slime/rabbit/boar/mushroom/wing/boss) are now real
  `.obj` models (generators `tools/build_heroes_t4.py`, `t5`, `t6`,
  `hidden`, `build_enemies.py`). Proposed towers stay excluded.
- **Tier-scaled attacks:** projectile/trail/hit-effect scale
  1.0 + 0.22×(tier−1) (T6 = 2.10×). **Carved river channel** (water dips
  to −0.48 at center) instead of the flat ribbon; skirt pebbles/tufts;
  sun shadow blur 2.0 → 3.0.
- Verification (integrated tree): SMOKE_TEST_OK (busy 186, live max 79),
  M4_STAGES_OK, M4_THEME_PROBE_OK, NPC_PROBE_OK. Draw calls < 200 on all
  stages (worst S10 busy 144).

## Visual quality pass — Stage 1 to reference level (done, 2026-11-26)

- **Quality target:** the user's reference image (a polished vibrant
  low-poly 3D TD scene) is the Stage 1 bar. File:
  `workspace/user/media_library/image/Gemini_Generated_Image_7988o7988o7988o7.jpg`.
  Layout unchanged (13×10 grid, path, pads, well plaza, merchant stall) —
  visual pass only.
- **Stage 1 terrain/props:** saturated palette (grass 0.30,0.58,0.26;
  dirt 0.79,0.53,0.25; stream 0.26,0.62,0.93; sun 1.45, ambient 1.00);
  path ribbon with sun-bleached worn center + soft edge blend; river
  restyled with per-stage bank colors; props densified at zero extra draw
  calls (tufts 180→300, flowers 80→140, bushes 32→48, rocks 18→26,
  mushrooms 14→24, clover 16→24, pebbles 42→58, +4 big round trees +2
  pines, fence 4536→5544 verts). Props are skirt-only, never on
  path/pads/obstacles/NPC plazas.
- **Style system:** reference style extracted into shared tokens in
  `scripts/theme.gd` (`RIVER_DEEP/MID/SPARKLE`, `TORCH_FLAME/CORE`,
  `FLOWER_YELLOW/WHITE`, `PATH_WORN`, `BOULDER`, `GRASS_VIVID`) and
  per-stage entries in `scripts/stage_theme.gd`; stages 2–10 get the
  same finish with their own themes (bright → dark arc kept, 1.00→0.39).
- **Tower/mob models enriched:** brass/gold trim rings + rivet studs,
  glow cores ~20% bigger with satellite shards/orbs, thicker horns/spikes,
  warmed palettes; tower.gd procedural base pad gains a brass rim torus +
  8 rivets (merged, 0 draws). Mobs get faces (eyes/nose), boss gets a
  7-point crown + gold chest emblem + fangs; HP bars bigger (1.35×0.15,
  boss 1.9×0.18) with dark border, boss bar raised to y 3.15 (was hidden
  inside the body at 1.7). Generators are the source of truth
  (`tools/build_heroes_t*.py`, `build_enemies.py`); 104 model files
  regenerated. A first pass added a 3rd enemy material and pushed busy
  draw calls to 205 — fixed by reusing materials (back to 2 per mob).
- **Floating trees fixed:** battle.gd ring/hero trees sat at y=0, ~0.25
  above the skirt top (−0.26); bases now sit at −0.26.
- **Stage 1 user-asset sprites (done, 2026-11-26):** the user's 6 RGBA
  prop renders (`assets/art/stage1/`: tree/mushroom/flowers/grass/rock/
  river.png, cropped to alpha bbox + 8 px) are placed as MultiMesh
  quads by `scripts/stage1_sprites.gd` — 140 sprites (trees 14 /
  mushrooms 18 / flowers 38 / grass 56 / rocks 14) in 5 vertical
  MultiMeshes + 3 flat river-tile quads = 6 draw calls, Stage 1 only
  (wired in `scripts/stage_scenery.gd`, deterministic seed 20261126).
  Materials are unshaded + alpha scissor 0.5 (no black boxes/halos);
  quads are pre-yawed to the fixed isometric camera. The river tiles
  are a fallback overlay (StreamWater has no UVs): flat slabs at
  y=−0.22 over the stream's north half. Fix round (below) aligned the
  tile channel with the stream and color-matched its grass.
  Verified by a real-GL render (Xvfb + llvmpipe) and eyeballed
  screenshots — no black boxes; trees/mushrooms read well at gameplay
  zoom. Probe: `STAGE1_SPRITES_PROBE_OK`. Full record: GDD chapter 20.
  **ZIP-ONLY:** these PNGs are not on GitHub (snapshot push is
  text-only); see "After cloning" below.
- **Stage 1 fix round (done, 2026-11-26):** after the sprite build, a
  real render checked against the reference jpg showed 4 misses, all
  fixed and re-verified with fresh renders. (1) Path was bright yellow
  (255,255,120): S1 theme dirt (0.79,0.53,0.25) → (0.45,0.26,0.08)
  and the worn-center wash reduced S1-only (0.28/0.45 → 0.12/0.30);
  now renders warm dirt, median (200,161,64) vs reference (198,153,75).
  (2) River tiles: river.png rotated 27° (channel now 0.8° off axis),
  grass recolored to the skirt (median 95,221,101), dark slab-side
  strips erased; quad height fixed at 2.72. (3) Interior density:
  +64 instances in the same 5 MultiMeshes (0 draws) — rim band 30 +
  corner tufts 34 (0.6 scale, pad corners ≥0.65 from center, never on
  a pad center/path). (4) Tower name labels: 64/0.012 → 48/0.009 plus
  a checkerboard Y stagger (0.55) by slot parity; neighbours no longer
  overlap. Probes updated (sprite probe: 3 origin classes;
  m4_theme_probe skips stage1 sprite meshes in its off-field check).
  Full record: GDD chapter 21.
- Verification (integrated tree): SMOKE_TEST_OK (busy snapshot 190, live
  max 86), M4_STAGES_OK, M4_THEME_PROBE_OK, VERIFY_MODELS_OK (73 models),
  NPC_PROBE_OK, STAGE1_SPRITES_PROBE_OK. Per-stage busy draw calls: S1 164, S2 166, S3 149, S4 155,
  S5 150, S6 149, S7 148, S8 154, S9 150, S10 144 — all < 200.
  (S1's smoke-test busy snapshot rose 185 → 190 with the 6 sprite draws;
  headroom to the 200 budget is now only 10.)
- Still short of the reference: no real textures (procedural assemblies,
  flat colors); torches are static matte flames (no flicker/glow); path
  is still a flat ribbon; river width/shape unchanged from M5. Stage 1
  has now had a real-GL eyeball check (Xvfb + llvmpipe screenshots, GDD
  ch. 20), but stages 2–10 are still headless-only and the real-device
  (iPad Safari) check is still pending. Full record: GDD chapter 19.

## Known limitations (after M5)

- Proposed towers (3-G/3-H/4-G/4-H/5-E/5-F) are still generic fallbacks,
  excluded until the balancing stage confirms them.
- Lobby BGM added 2026-11-26 (soft cheerful music-box loop, 32s, -18 dB,
  lobby only); battle is still SFX-only, no battle BGM yet.
- Initial camera frames the main entrance; no minimap yet.
- Balance numbers are the Flutter placeholders, except the M5 difficulty
  curve (GDD ch. 18) and the 2026-11-25 balance pass.
- Stages 2–10 have headless verification only; S8–S10 endgame difficulty
  (esp. the S10W30 final boss) needs a real playtest before release.

## After cloning (binary assets)

The GitHub snapshot push is text-only, so the binary assets are **not**
in the repo. After cloning, restore them (then open the project once so
Godot re-imports):

```sh
# 1. Sound effects (28 WAVs, regenerated from the included script)
python3 tools/gen_sfx.py        # writes audio/*.wav (incl. merchant_laugh)
# 2. Korean font (Noto Sans KR, OFL) — download into fonts/
curl -sL -o fonts/NotoSansKR-Regular.otf \
  "https://github.com/googlefonts/noto-cjk/raw/main/Sans/SubsetOTF/KR/NotoSansKR-Regular.otf"
curl -sL -o fonts/NotoSansKR-Bold.otf \
  "https://github.com/googlefonts/noto-cjk/raw/main/Sans/SubsetOTF/KR/NotoSansKR-Bold.otf"
# 3. Stage 1 user-asset sprites (6 PNGs, ZIP-ONLY — not on GitHub)
#    Copy from the web-export zip into assets/art/stage1/:
#    tree.png, mushroom.png, flowers.png, grass.png, rock.png, river.png
#    Godot generates the .import files on first open. Without them the
#    Stage 1 sprites are skipped (probe reports them missing); the rest
#    of the game still runs.
```
