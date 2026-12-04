class_name Lobby
extends Control
## M3 lobby — WORLD-MAP redesign (2026-11-26, ref: world-map lobby
## image): the 10 stages are terrain islands along one winding dotted
## path — bottom row left->right (1-3), middle row right->left (4-7),
## top row left->right (8-10), final stage top-right. Row change
## 2026-11-26: was 3,3,4 (bottom 1-4, middle 5-7, top 8-10); now
## 3,4,3 — the middle row holds 4 islands, the bottom and top rows 3
## each, centered. The user's message wrote top "7,8,9" and middle
## "4,5,6,7" (7 twice, 10 missing) — treated as a typo for top
## 8,9,10 / middle 4,5,6,7, and told to the user in chat.
## get a green check + gold 클리어 banner, locked islands a lock +
## chains look (dimmed art), the selected island a dreamy cyan-blue
## aura with 3 floating glowing orbs (2026-11-26, ref
## image-5b56a009.png — replaces the old gold elliptical glow) and
## a gentle pulse. Each island floats directly on the gear
## background with no backing panel at all — only a soft elliptical
## ground shadow (the old rectangular StyleBoxFlat shadow read as a
## black square and is gone). Stage names/waves come from data/stages.json — never from
## the AI reference image (its stage labels are garbled). Right panel
## previews the selected stage; the big golden 출전 button sits at
## its bottom. Bright 2D UI — the lobby stays 2D art, only the
## battle is 3D. Built in code like battle.gd (same helpers, same
## explicit Korean fonts, same DesignTokens). Art lives in
## res://assets/art/ (binary files, carried by the web-export zip —
## see assets/art/README.md, they are NOT in the GitHub snapshot
## push). Island art: transparent bg-removed miniatures in
## assets/art/lobby-islands/ (user-supplied, 726x343 wide for
## stages 1,2,5,6,7,8,9 and 500x500 square for 3,4,10 — alpha-
## cropped at the transparent margins 2026-11-26).
## VISUAL-SIZE NORMALIZATION (fix round 2026-11-26): a common
## bounding box is WRONG here — wide islands (aspect ~2.0) fill
## the box width while square islands (aspect ~1.1) only fill its
## height, so the squares render at a much smaller visual AREA.
## Instead every island is sized by equal DISPLAY AREA: pick a
## target area A, then w = sqrt(A x aspect), h = sqrt(A / aspect)
## from the texture's own aspect (loaded at build time, never
## hardcoded). Stage 10 is deliberately 10% larger in each
## dimension (final stage). Measured display sizes (px, w x h):
## 1: 209x107, 2: 212x105, 3: 156x143, 4: 166x135, 5: 210x107,
## 6: 198x113, 7: 222x101, 8: 196x114, 9: 188x119, 10: 186x145.
## Areas equal (22,361 px^2) except stage 10 (27,076, 1.21x).
## The pre-crop originals are kept in
## ~/workspace/lobby-verification/orig-islands/ (the pre-bg-removal
## generations are in ~/workspace/lobby-islands/).
## Top-bar / launch art: user-supplied bg-removed icons in
## assets/art/lobby-ui/ (real alpha, used as-is — no conversion):
## recipe-flask.png, gallery-book.png, launch-frame.png (v2 frame,
## 866x288).
## The map is full-bleed on the key-art clockwork background — no
## dark panel box behind the islands (removed 2026-11-26).
## PREVIEW PANEL (redesign 2026-11-26, concept art 2026-11-26):
## the right panel shows the stage's CONCEPT art
## (assets/art/concept/concept-stageN.webp — the stage image + the
## mobs that appear there), NOT the playable battlefield terrain:
## the panel previews the stage's concept, the battle shows the map.
## If the concept file is not there yet, fall back to the full
## battlefield art (bg-stageN.webp), then preview-stageN.webp —
## never a broken/missing texture (see _resolve_preview_art_path).
## FULL-BLEED across the panel width, cover-fit center-cropped,
## with a canvas_item feather shader fading the art's edges into
## the panel (see PREVIEW_FEATHER_SHADER_CODE) and a
## dark-translucent info chip (drawn difficulty stars + label,
## waves / entrances / gimmick) centered in the panel DIRECTLY
## ABOVE the stage name banner — between the art and the banner,
## never overlaying the art (final lobby change 2026-11-26). The
## chip is a normal child of the preview vbox, so the shader never
## touches it and it stays fully opaque. The island miniature is
## gone from the panel (it stays on the map itself). Below the
## chip: stage name, waves + clear status, golden launch frame —
## unchanged.
## FRAME ASSEMBLY (2026-11-26, frame fix 2026-11-26): the panel
## wears the user-supplied portrait border frame over the whole
## panel (a root-level NinePatchRect fitted to the panel's EXACT
## rect, above the panel subtree, mouse IGNORE),
## the stage name renders on the steel name-banner image
## (20px gold), and the gear row sits behind the launch plaque,
## larger than the panel and half-cropped at its edges — see
## _apply_preview_frames. A missing frame image falls back to the
## unframed panel. The three new images are color-harmony matched
## to the launch plaque with slight modulate tints (BORDER_TINT /
## BANNER_TINT / GEARS_TINT), and the panel background is a warm
## brown gradient (see _preview_panel_stylebox).
## SMOOTH FEEL (polish round 2026-11-26, press strengthened
## 2026-11-26): every lobby button and island lifts on hover (scale
## ~1.05, ~0.12s tween); every press SINKS on button_down (launch
## 0.88 + 3px down in ~0.07s with a brightness dip, other buttons
## 0.92 + 2px) and SPRINGS back on release with a small overshoot
## (~1.04, ~0.2s, back/ease-out) plus the UI click sound
## (audio/click.wav) — the old `pressed`-only 0.96 bounce never
## showed anything until release, so the press felt unchanged; and
## changing stages crossfades the preview (fade out ~0.13s, swap,
## fade in ~0.18s — "스르륵");
## rapid re-clicks kill/restart the in-flight tween so the panel
## can never be left invisible (see _crossfade_preview).

const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
# Explicit preload (not the global class name): a fresh class_name needs
# the editor's global class cache to be rebuilt, and headless runs do
# not reliably refresh it — the preload resolves either way.
const SoundManager = preload("res://scripts/sound_manager.gd")
# Shared settings panel (2026-11-26, ch. 33): one implementation for
# the lobby and the battle — see scripts/settings_panel.gd.
const SettingsPanel = preload("res://scripts/settings_panel.gd")

## Tower illustration files (tower id -> art stem). 45 of the 51
## towers have illustrations (2026-11-26 gallery redesign: the 26
## new ones were generated + converted by tools/prep_gallery_art.py;
## the 6 sheet-patch towers were added 2026-11-30 the same way);
## every illustrated tower also has a black silhouette
## (sil_<stem>.png) for its locked card. The 6 proposal towers
## (3-G/3-H/4-G/4-H/5-E/5-F) have no illustration yet — their
## gallery cards show an empty image area until the illustration
## round adds them (TOWER_ART entries + webp + sil).
const TOWER_ART: Dictionary = {
	"1-A": "t-rust", "1-B": "t-wood", "1-C": "t-crystal",
	"1-D": "t-fire", "1-E": "t-frost", "1-F": "t-spark",
	"1-G": "t-steelcog", "1-H": "t-shadow",
	"2-A": "t-cannon", "2-B": "t-flamespray", "2-C": "t-coolspray",
	"2-D": "t-guardian", "2-E": "t-mace", "2-F": "t-magma",
	"2-G": "t-amplifier", "2-H": "t-freezecrystal", "2-I": "t-rod",
	"2-J": "t-gearcrusher", "2-K": "t-abyssaltar",
	"2-L": "t-vibmortar",
	"3-A": "t-ballista", "3-B": "t-furnace", "3-C": "t-snowtower",
	"3-D": "t-golem", "3-E": "t-obelisk", "3-F": "t-stele",
	"3-I": "t-gravlauncher", "3-J": "t-coil",
	"4-A": "t-crusher", "4-B": "t-ifrit", "4-C": "t-zeroguardian",
	"4-D": "t-executor", "4-E": "t-judge", "4-F": "t-valkyrie",
	"4-I": "t-furnaceballista", "4-J": "t-gravbombard", "4-K": "t-railgun",
	"5-A": "t-omega", "5-B": "t-ra", "5-C": "t-skadi",
	"5-D": "t-akashic",
	"5-G": "t-blackhole", "5-H": "t-orbitcannon",
	"6-A": "t-asgard", "6-B": "t-surtr", "6-C": "t-jormun", "6-D": "t-deus",
	"6-E": "t-chronos",
	"H-1": "t-scrap", "H-2": "t-doll", "H-3": "t-chimera", "H-4": "t-rift",
	"H-5": "t-belphegor",
}
const DAMAGE_TYPE_KR: Dictionary = {
	"physical": "물리", "fire": "화염", "frost": "서리",
	"spark": "번개", "none": "보조",
}
const ROLE_KR: Dictionary = {"dealer": "공격", "support": "지원"}

## World-map layout (design size 1280x720): serpentine path, bottom
## row left->right, middle row right->left, top row left->right.
## ROWS 3,4,3 (2026-11-26, was 3,3,4): bottom 1-3, middle 4-7,
## top 8-10. The 3-island rows are CENTERED (x 115 / 345 / 575, same
## 230 pitch, offset by half a pitch), so the snake turns read
## vertically aligned: stage 3 -> 4 is a short diagonal up-right,
## stage 7 -> 8 is straight up. The middle row fills all 4 columns
## (x 0 / 230 / 460 / 690, left->right 7,6,5,4).
## Island nodes are 230x166: the art (per-island display size from
## island_display_size(), widest 222px, tallest 145px) is centered
## in a 148px art zone at the top of the node, and the name banner
## + state badge are OVERLAID on the art's lower part (banner
## bottom 4px above the art's bottom edge, badge hanging 18px
## below it) — so the node is only ~art height + 18px, and no wide
## name/state bar sticks out past the island. The map area is
## 920x610 at 1280x720 (12px side margins, 320px preview panel,
## 16px separation): the column pitch stays 230 (8px gaps — the
## widest art is 222px, so no overlap; the middle row's 4 islands
## fit exactly in 920px, and the centered 3-island rows reuse the
## same pitch, so the equal-area sizing in island_display_size()
## and ISLAND_ART_MAX are UNCHANGED), rows at
## y 22 / 222 / 422 (pitch 200, 34px gaps, block vertically
## centered). Rotation overhang (~3.6px) stays inside the gaps.
## MAP_SIZE is the dotted-path bake size (see MapPath).
const MAP_SIZE := Vector2(920, 610)
const ISLAND_SIZE := Vector2(230, 166)
## Art zone inside the node (top 148px): art is vertically
## centered in it, so every island's art center is at the same
## node-relative offset (ISLAND_CENTER_OFFSET) whatever its size.
const ISLAND_ART_ZONE_H := 148.0
## Target display AREA (px^2) for equal-visual-size islands, and
## the hard max that fits the 230px column pitch / 148px art zone.
## The widest source aspect is 2.204 (stage 7): sqrt(22361 x 2.204)
## = 222px wide, which sets the area — any larger A would overlap
## the neighbour column.
const ISLAND_DISPLAY_AREA := 22361.0
const ISLAND_ART_MAX := Vector2(222, 146)
const ISLAND_POS: Dictionary = {
	"stage-1": Vector2(115, 422), "stage-2": Vector2(345, 422),
	"stage-3": Vector2(575, 422), "stage-4": Vector2(690, 222),
	"stage-5": Vector2(460, 222), "stage-6": Vector2(230, 222),
	"stage-7": Vector2(0, 222), "stage-8": Vector2(115, 22),
	"stage-9": Vector2(345, 22), "stage-10": Vector2(575, 22),
}
## Dotted-path centers = island position + art center (art is
## centered in the 148px art zone, so the center is the same for
## every island: x = 230/2, y = 148/2).
const ISLAND_CENTER_OFFSET := Vector2(115, 74)
## Locked-island dim (fix round 2026-11-26): 0.70, up from 0.62 —
## terrain stays visible while the dark badge + chain + padlock
## still mark it locked. Used in _refresh_stage_rows() and
## _refresh_preview().
const LOCKED_DIM := Color(0.70, 0.70, 0.74)
## Transparent island miniatures (user-supplied bg-removed art).
const ISLAND_ART_FMT := "res://assets/art/lobby-islands/lobby_stage%d-removebg.png"
## Preview-panel art: the per-stage CONCEPT art
## (assets/art/concept/concept-stageN.webp — stage image + the mobs
## that appear there, generated separately). If a concept file is
## not there yet, fall back to the full battlefield terrain
## (bg-stageN.webp), then the old preview-stageN.webp (stages 1–4
## only) — see _resolve_preview_art_path, which never returns a
## path that does not exist unless all three are missing.
const PREVIEW_CONCEPT_FMT := "res://assets/art/concept/concept-stage%d.webp"
const PREVIEW_ART_FMT := "res://assets/art/stages/bg-stage%d.webp"
const PREVIEW_ART_FALLBACK_FMT := "res://assets/art/stages/preview-stage%d.webp"
## Feather shader for the preview art (polish round 2026-11-26):
## fades alpha near the borders (smoothstep, ~10% of width/height)
## plus a subtle dark vignette, so the art blends into the panel
## instead of reading as a hard full rectangle. UV-based only, no
## textures or screen reads — works in gl_compatibility. Applied
## ONLY to _preview_art's material: the info chip is a separate
## node above the art and is never faded by this shader.
const PREVIEW_FEATHER_SHADER_CODE := """
shader_type canvas_item;

uniform float fade_x : hint_range(0.0, 0.45) = 0.10;
uniform float fade_y : hint_range(0.0, 0.45) = 0.10;
uniform float vignette : hint_range(0.0, 1.0) = 0.22;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float fx = smoothstep(0.0, fade_x, UV.x) * smoothstep(1.0, 1.0 - fade_x, UV.x);
	float fy = smoothstep(0.0, fade_y, UV.y) * smoothstep(1.0, 1.0 - fade_y, UV.y);
	float edge = fx * fy;
	float d = distance(UV, vec2(0.5, 0.5));
	float vig = 1.0 - vignette * smoothstep(0.35, 0.75, d);
	COLOR = vec4(tex.rgb * vig, tex.a * edge);
}
"""
## Difficulty ratings (PROPOSAL 2026-11-26 — NOT user-approved yet:
## first-pass guess from wave counts + gimmicks, adjust when
## playtesting says otherwise). Stars S1–S10 = 1,1,2,2,3,3,4,4,5,5.
const STAGE_DIFFICULTY: Dictionary = {
	1: [1, "가장 쉬움"], 2: [1, "쉬움"], 3: [2, "보통"], 4: [2, "보통"],
	5: [3, "어려움"], 6: [3, "어려움"], 7: [4, "매우 어려움"],
	8: [4, "매우 어려움"], 9: [5, "가장 어려움"], 10: [5, "가장 어려움"],
}


## One-line gimmick summary for the preview overlay, from the stage's
## own modifiers in data/stages.json (numbers match battle.gd:
## ALTAR_DAMAGE_MULT 1.2, FLAT_RANGE_MULT 0.85, 16 locked slots at 2
## evolution stones, frost re-roll of 6 slots every 5 waves at x0.6). Stages with
## no gimmick modifier say so — no gimmick is ever invented here.
static func stage_gimmick_text(s: Dictionary) -> String:
	var mods: Array = s.get("modifiers", [])
	if mods.has("altar"):
		return "기믹: 제단 — 앞쪽 슬롯 데미지 +20%"
	if mods.has("flatRangePenalty"):
		return "기믹: 고지대 — 언덕 밖 타워 사거리 −15%"
	if mods.has("unlockableSlots"):
		return "기믹: 봉인된 슬롯 16개 (진화석 2개에 해제)"
	if mods.has("frostDebuff"):
		return "기믹: 서리 — 5웨이브마다 6개 슬롯 공속 ×0.6"
	return "기믹 없음"
## Converted UI art (user-supplied bg-removed icons, real alpha,
## used as-is — see assets/art/README.md).
const UI_ART: Dictionary = {
	"gallery": "res://assets/art/lobby-ui/gallery-book.png",
	"settings_gear": "res://assets/art/lobby-ui/settings-gear-button.png",
	# 스킬창 gear icon (2026-12-02, user-approved): brass gear with
	# glowing center, bg-removed from the dark source
	# (media-generation-skill-window-gear-icon-*.webp) via
	# luminance-smoothstep alpha (lo=32/hi=96), 512x512 — same
	# treatment as the gallery chain/padlock.
	"skill_gear": "res://assets/art/lobby-ui/skill-gear-icon.png",
	"launch": "res://assets/art/lobby-ui/launch-frame.png",
	"logo": "res://assets/art/lobby-ui/game-logo.png",
	# Preview-panel frame assembly (2026-11-26, user-supplied
	# bg-removed art): the portrait border frame, the steel name
	# banner, and the gear row behind the launch plaque. All three
	# are optional at runtime — a missing file falls back to the
	# unframed panel (see _apply_preview_frames), never a broken one.
	"panel_border": "res://assets/art/lobby-ui/panel-border-frame.png",
	"name_banner": "res://assets/art/lobby-ui/name-banner-frame.png",
	"launch_gears": "res://assets/art/lobby-ui/launch-gears.png",
}
## COLOR HARMONY (assembly 2026-11-26): measured gold tones of the
## opaque pixels (gold-only means, R/G and B/G ratios) — launch
## plaque 204,170,104 (R/G 1.20, B/G 0.61) is the reference the
## three new images must sit with:
##  * border gold 185,161,124 (R/G 1.15, B/G 0.77) reads cooler and
##    paler than the plaque — BORDER_TINT warms it (cuts blue).
##  * gears gold 195,157,96 (R/G 1.25, B/G 0.61) matches the plaque's
##    hue but the gears are darker overall (mean 125,89,48 vs plaque
##    151,122,72) — GEARS_TINT lifts brightness ~15%.
##  * banner steel 53,54,52 is neutral dark, a good match for the
##    dark panel (SURFACE #22334A); its gold trim is only slightly
##    cooler (R/G 1.08) — BANNER_TINT is a whisper-warm so the trim
##    joins the brass family without yellowing the steel.
## All three are slight modulates in code, not regenerated art.
## GEARS_TINT (frame fix 2026-11-26, ref image-8ddc6040.png):
## SUPERSEDES the brightening above — the gears now read as
## background decoration melting into the warm brown panel, not
## separate bright objects: darker/desaturated warm
## (~0.6 brightness), so the plaque and "출전" stay the focus.
const BORDER_TINT := Color(1.06, 1.0, 0.84)
const BANNER_TINT := Color(1.03, 1.0, 0.94)
const GEARS_TINT := Color(0.62, 0.57, 0.50)
## Preview-frame display sizes (design 1280x720, panel 320 wide):
## the name banner is 866x288 shown at 296 wide -> 98 tall with
## the name in 20px gold on the steel plaque; the gears are
## 866x288 shown at 470x156 centered on the launch wrap (frame fix
## 2026-11-26 — was 320x107: now LARGER than the 296x98 wrap and
## wider than the 320 panel, so their outer halves are CUT OFF by
## the panel edges — the panel clips, see _build_ui — while the
## plaque stays 260x86 in the middle).
## The border frame (frame fix 2026-11-26, supersedes the old
## width-fit 353x707 -> 641 tall): the texture's opaque art is
## only the inner 262x647 (transparent margins ~46px sides,
## ~21px top, ~40px bottom — measured off the PNG), so it is
## cropped to its alpha bbox first (see _cropped_frame_texture)
## and drawn as a NinePatchRect. Patch margins keep the corner
## gear clusters (~40px wide) and the top/bottom bands (~55px
## deep, sunburst + horizontal lines) undistorted; only the
## straight double-line middle bands stretch.
## Thin-line refinement (2026-11-26): the border's outermost
## THIN golden line does NOT sit on the texture's edge — measured
## off the cropped 262x647 texture, the line runs at x 14.5 / 245
## and y 25 / 638.5, i.e. 14.5px left, 25px top, 17px right,
## 8.5px bottom inside the bbox. NinePatch border bands are drawn
## unscaled, so those insets are constant screen pixels at any
## window size (confirmed in the 1280x720 render: the line sat
## 14px / 17px / 8px inside the panel's left / right / bottom
## edges). Fitting the texture to the panel rect therefore leaves
## the line floating inside — so _layout_preview_frame expands
## the NinePatchRect outward by exactly these insets, and the
## thin line lands ON the panel edge. The thicker inner frame
## stays ~9px further in. The expansion overhangs the window by
## a few px on the right (the panel nearly touches the window
## edge), but only transparent texture margin is clipped there.
const FRAME_PATCH_MARGIN_SIDE := 48
const FRAME_PATCH_MARGIN_TOP_BOTTOM := 60
## Outward expansion of the border NinePatchRect so the thin gold
## line sits on the panel edge (see above): top-left and
## bottom-right insets of the line inside the cropped texture.
const FRAME_LINE_INSET_TOP_LEFT := Vector2(14.5, 25.0)
const FRAME_LINE_INSET_BOTTOM_RIGHT := Vector2(17.0, 8.5)
const NAME_BANNER_SIZE := Vector2(296, 98)
const LAUNCH_GEARS_SIZE := Vector2(470, 156)
const LAUNCH_PLAQUE_FRAMED_SIZE := Vector2(260, 86)
## Warm brown panel gradient (frame fix 2026-11-26, sampled from
## ref image-8ddc6040.png — supersedes the navy SURFACE panel):
## top of the lower section dark warm brown #3A2A18, a lighter
## warm glow #6B4F2A behind the launch area, bottom dark warm
## brown #241708. The gradient is a generated 1x64 texture used
## as the panel's StyleBoxTexture (0 extra draw calls). Stops are
## placed on the WHOLE panel height: the art covers the top
## ~51-63% (window-size dependent), so the flat #3A2A18 run to
## 62% keeps the visible lower-section top dark, the glow peaks
## at 86% (just behind the launch plaque at both 720p and 900p),
## and the bottom fades to #241708.
const PANEL_GRADIENT_TOP := Color(0.227, 0.165, 0.094) # #3A2A18
const PANEL_GRADIENT_GLOW := Color(0.420, 0.310, 0.165) # #6B4F2A
const PANEL_GRADIENT_BOTTOM := Color(0.141, 0.090, 0.031) # #241708
## Selected-island blue aura (2026-11-26, ref image-5b56a009.png):
## a soft cyan-blue radial aura, slightly larger than the island
## node (270x200 over the 230x166 node), with 3 small glowing orbs
## floating above the island (gold / cyan / gold, like the
## reference) and a gentle ~2.4s pulse. Replaces the old gold
## elliptical glow entirely.
const AURA_SIZE := Vector2(270, 200)
const AURA_PULSE_PERIOD := 2.4
const AURA_DOT_DEFS: Array = [
	# [center in node coords, diameter px, color]
	[Vector2(115, 8), 16.0, Color(1.0, 0.85, 0.45)],
	[Vector2(173, 20), 11.0, Color(0.6, 0.92, 1.0)],
	[Vector2(52, 26), 9.0, Color(1.0, 0.85, 0.45)],
]
## Small deterministic rotation per island (degrees, index = stage
## number): +/-2 deg max. Rows are nudged apart in ISLAND_POS so the
## rotated corners (max ~2.7px overhang) never touch a neighbour row.
const ISLAND_ANGLES: Array = [
	0.0, -2.0, 1.5, -1.5, 2.0, -2.0, 1.5, -1.0, 2.0, -1.0, 1.0,
]


## Dotted route line connecting the island centers, drawn behind
## the islands. The dots are BAKED into a single ImageTexture at
## build time (fix round 2026-11-26): a TextureRect displays it
## for 1 draw call total. The previous _draw version drew one
## draw_circle per dot, and in gl_compatibility EVERY draw_circle
## is its own draw call — 15px spacing would need ~170 dots and
## ~170 calls, which alone would blow the <200 bar (at 30px
## spacing it was already 70 dots / 185 calls). Baking keeps the
## dense 15px trail (radius 6.5 halo + 4.5 core, gold) at the
## cost of one texture. `points` and set_points() stay so tests
## and _build_world_map() are unchanged.
## 2026-12-04 (Ch.90): the bake is NO LONGER a fixed 920x610
## image stretched over the map area. The stretch mode is
## canvas_items + expand, so the map area's real size follows
## the window — but the islands sit at fixed design coords, so
## a fixed bake stretched (STRETCH_SCALE, non-uniform) drifted
## off the island centers on any screen other than 1280x720
## (at 1600x900 the stage-10 dot landed ~235px from its island).
## _bake() now bakes at the control's real size and re-bakes on
## every resize, so the dots are always drawn at the island
## centers in map-area coords, 1:1, on every screen size.
class MapPath:
	extends TextureRect
	var points: PackedVector2Array = PackedVector2Array()
	var dot_color: Color = Color(0.98, 0.83, 0.45, 1.0)
	# Fallback bake size = the design map area (Lobby.MAP_SIZE,
	# 920x610), used only before the first layout assigns a real
	# size; kept as a local const so the inner class never depends
	# on outer-class resolution order.
	const BAKE_SIZE := Vector2i(920, 610)
	const DOT_SPACING := 15.0
	const DOT_HALO_R := 6.5
	const DOT_CORE_R := 4.5

	func _init() -> void:
		# Re-bake whenever the control is resized (Ch.90): the
		# points are island centers in map-area coords, so the
		# bake must track the map area's real size to stay glued
		# to the islands.
		resized.connect(_bake)

	func set_points(p: PackedVector2Array) -> void:
		points = p
		_bake()

	func _bake() -> void:
		if points.size() < 2:
			texture = null
			return
		# Bake at the control's real size (the map area's size):
		# the points are island centers in map-area coords, so
		# baking at exactly this size puts every dot on its
		# island with no scaling — the texture is displayed 1:1.
		# Before the first layout the size is 0, so fall back to
		# the design size; the resized signal re-bakes once the
		# real size is assigned.
		var sz := BAKE_SIZE
		if size.x >= 10.0 and size.y >= 10.0:
			sz = Vector2i(int(round(size.x)), int(round(size.y)))
		var img := Image.create(sz.x, sz.y, false, Image.FORMAT_RGBA8)
		for i in range(points.size() - 1):
			var a: Vector2 = points[i]
			var b: Vector2 = points[i + 1]
			var steps: int = int(a.distance_to(b) / DOT_SPACING)
			for s in range(steps + 1):
				var t: float = float(s) / float(maxi(steps, 1))
				_stamp_dot(img, a.lerp(b, t))
		texture = ImageTexture.create_from_image(img)

	func _stamp_dot(img: Image, c: Vector2) -> void:
		# Soft halo first (alpha 0.28, blended over what is there),
		# then the solid gold core — reads as a glowing trail dot.
		_stamp_disc(img, c, DOT_HALO_R, Color(dot_color.r, dot_color.g, dot_color.b, 0.28))
		_stamp_disc(img, c, DOT_CORE_R, dot_color)

	func _stamp_disc(img: Image, c: Vector2, r: float, col: Color) -> void:
		var r_i: int = int(ceil(r))
		var x0: int = maxi(0, int(c.x) - r_i)
		var y0: int = maxi(0, int(c.y) - r_i)
		var x1: int = mini(img.get_width() - 1, int(c.x) + r_i)
		var y1: int = mini(img.get_height() - 1, int(c.y) + r_i)
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var d: Vector2 = Vector2(x - c.x, y - c.y)
				if d.length() <= r:
					if col.a >= 1.0:
						img.set_pixel(x, y, col)
					else:
						img.set_pixel(x, y, col.blend(img.get_pixel(x, y)))


## Drawn padlock badge (fix 3): the 🔒 emoji renders as a
## missing-glyph circle in NotoSansKR, so the lock is drawn with
## _draw primitives instead. The PanelContainer still draws its
## stylebox natively; _draw only adds on top. The padlock sits at
## the badge's left; the label stays centered and never overlaps it.
class LockBadge:
	extends PanelContainer
	var show_lock: bool = false:
		set(v):
			show_lock = v
			queue_redraw()

	func _draw() -> void:
		if not show_lock:
			return
		var brass := Color(0.91, 0.737, 0.416)
		var cx: float = 16.0
		var cy: float = size.y * 0.5
		# Shackle: one ring-segment polygon (a single draw call — a
		# draw_arc would cost ~3). Body: one rect. Keyhole omitted:
		# at this size the shackle + body already reads as a lock.
		var pts := PackedVector2Array()
		var outer_r: float = 5.5
		var inner_r: float = 3.0
		var segs: int = 8
		for i in range(segs + 1):
			var a: float = PI + float(i) / float(segs) * PI
			pts.append(Vector2(cx, cy - 1.0) + Vector2(cos(a), sin(a)) * outer_r)
		for i in range(segs + 1):
			var a: float = TAU - float(i) / float(segs) * PI
			pts.append(Vector2(cx, cy - 1.0) + Vector2(cos(a), sin(a)) * inner_r)
		draw_colored_polygon(pts, brass)
		# Body.
		draw_rect(Rect2(cx - 7.0, cy - 1.0, 14.0, 11.0), brass)


## Difficulty stars for the preview-panel info chip (redesign
## 2026-11-26): drawn 5-pointed polygons, NOT emoji and NOT the ★
## text glyph — font coverage is unreliable (the 🔒 emoji rendered
## as a placeholder before). One _draw, one polygon per star (5
## draw calls worst case); filled gold up to `stars`, dim for the
## rest. Fixed 96x18 so the chip sizes deterministically.
class StarRow:
	extends Control
	## Ch.59: the row is reusable for earned stage stars — set
	## `star_count` to 3 (and a smaller size) for the island cards;
	## the preview chip keeps the 5-star default. `stars` clamps
	## to `star_count`, never to 5.
	var star_count: int = 5
	var star_outer: float = 8.0
	var star_inner: float = 3.4
	var star_spacing: float = 19.0
	var stars: int = 1:
		set(v):
			stars = clampi(v, 0, star_count)
			queue_redraw()

	func _init(count: int = 5, outer: float = 8.0, spacing: float = 19.0) -> void:
		star_count = count
		star_outer = outer
		star_inner = outer * 0.425
		star_spacing = spacing
		custom_minimum_size = Vector2(star_outer + 1.0 + float(maxi(count - 1, 0)) * spacing + star_outer + 3.0, star_outer * 2.0 + 2.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var gold := Color(0.98, 0.83, 0.45)
		var dim := Color(0.55, 0.55, 0.58, 0.6)
		for i in range(star_count):
			var c := Vector2(star_outer + 1.0 + float(i) * star_spacing, star_outer + 1.0)
			_draw_star(c, star_outer, star_inner, gold if i < stars else dim)

	func _draw_star(center: Vector2, outer_r: float, inner_r: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in range(10):
			var r: float = outer_r if i % 2 == 0 else inner_r
			var a: float = -PI / 2.0 + float(i) * PI / 5.0
			pts.append(center + Vector2(cos(a), sin(a)) * r)
		draw_colored_polygon(pts, col)


## Island art (fix 5): a TextureRect that can draw a diagonal chain
## across itself when the island is locked. The texture still draws
## natively; _draw only adds the chain links on top.
class IslandArt:
	extends TextureRect
	var locked: bool = false:
		set(v):
			locked = v
			queue_redraw()

	func _draw() -> void:
		if not locked:
			return
		# One sagging zigzag polyline (a single draw call) draped
		# across the island: reads as a chain, not a scratch. Kept
		# subtle (alpha 0.6, width 2.0) — the full-strength diagonal
		# read as a crack across the art.
		var chain := Color(0.72, 0.66, 0.48, 0.6)
		var a := Vector2(10.0, 8.0)
		var b := Vector2(size.x - 10.0, size.y - 8.0)
		var mid: Vector2 = (a + b) * 0.5 + Vector2(0, 18.0)
		var dir: Vector2 = (b - a).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var pts := PackedVector2Array()
		var segs: int = 12
		for i in range(segs + 1):
			var t: float = float(i) / float(segs)
			# Quadratic bezier a -> mid -> b, plus a small
			# alternating offset so the line reads as links.
			var p: Vector2 = a.lerp(mid, t).lerp(mid.lerp(b, t), t)
			var off: float = 3.0 if i % 2 == 0 else -3.0
			if i == 0 or i == segs:
				off = 0.0
			pts.append(p + perp * off)
		draw_polyline(pts, chain, 2.0, true)

var data: DataLoader = null
# GameState autoload, fetched by node lookup (same defensive pattern as
# battle.gd): the bare `GameState` identifier does not resolve in bare
# headless/standalone script checks, the node lookup always does.
var _gs: Node = null

var _message_label: Label = null
var _locked_message_label: Label = null # locked-stage msg IN PLACE of the launch button (bug fix 2026-11-26)
var _map_path: MapPath = null
var _card_panels: Dictionary = {} # stage id -> PanelContainer (island)
var _card_art: Dictionary = {} # stage id -> TextureRect
var _card_glow: Dictionary = {} # stage id -> TextureRect (selection glow)
var _card_name_labels: Dictionary = {} # stage id -> Label
var _card_state_labels: Dictionary = {} # stage id -> Label (badge text)
var _card_badge_panels: Dictionary = {} # stage id -> PanelContainer (badge bg)
var _card_stars: Dictionary = {} # stage id -> StarRow (earned stars, Ch.59: 3-star row right of the state badge)
var _preview_art: TextureRect = null
var _preview_overlay: PanelContainer = null
var _preview_stars: StarRow = null
var _preview_diff_label: Label = null
var _preview_overlay_info: Label = null
var _preview_name: Label = null
var _preview_info: Label = null
var _selected_stage: String = "stage-1"
# Polish round 2026-11-26: nodes the tests (and the hover/press
# wiring) need by name, the click SFX, and the hover/press +
# crossfade tween bookkeeping.
var _logo: TextureRect = null
var _icon_buttons: Array = [] # Control (whole-column click target) per top-right icon button
var _launch_wrap: Control = null
var _launch_button: Button = null
var _sound: SoundManager = null
var _bgm_player: AudioStreamPlayer = null # lobby BGM (2026-11-26), null when muted/missing
# Settings panel (2026-11-26, ch. 33): the SAME panel battle.gd opens
# from its HUD gear button. Built last in _ready so it draws above
# the recipe/gallery/ad overlays; hidden until the gear is pressed.
var _settings_panel: SettingsPanel = null
var _settings_button: Control = null
var _click_plays: int = 0 # times _play_click ran (test-visible)
var _hover_tweens: Dictionary = {} # Control -> Tween (hover or press)
var _hover_state: Dictionary = {} # Control -> bool (mouse inside now)
var _hover_lift: Dictionary = {} # Control -> float (hover scale)
var _preview_fade_tween: Tween = null
# Preview-panel frame assembly (2026-11-26): the border frame,
# name-banner wrap, and launch gears — all optional (null when
# their texture failed to load, see _apply_preview_frames).
var _preview_panel: PanelContainer = null
var _preview_lower_vbox: VBoxContainer = null
var _preview_border: NinePatchRect = null
var _preview_frame_rect: Rect2 = Rect2()
var _name_banner_wrap: Control = null
var _name_banner: TextureRect = null
var _launch_gears: TextureRect = null
var _launch_frame: TextureRect = null
# Per-island soft elliptical ground shadow (2026-11-26 — the old
# rectangular StyleBoxFlat shadow is gone, see _island_stylebox)
# and the blue-aura floating orbs (see AURA_DOT_DEFS).
var _card_shadow: Dictionary = {} # stage id -> TextureRect
var _card_dots: Dictionary = {} # stage id -> Array[TextureRect]
# Stronger press feel (2026-11-26): sink on button_down, spring
# back on release. _press_profile maps a control to
# [sink scale, down px, brightness dip]; the launch wrap gets the
# deepest profile (0.88 / 3px / 0.82), other buttons 0.92 / 2px /
# 0.88, islands 0.94 / 2px / 0.90.
var _press_profile: Dictionary = {}
var _press_base_pos: Dictionary = {} # Control -> Vector2 (pre-sink)

var _skill_overlay: Control = null
var _skill_view: SkillTreeView = null
var _skill_info_label: Label = null
## The skill window's close button ("로비로 돌아가기" normally).
## Kept so the landing-page flow can retitle it to "랜딩으로
## 돌아가기" (see _ready / _close_skill_tree).
var _skill_close_button: Button = null
# Skill tree actions (2026-12-02, worker A): currency labels,
# selected node, detail text, unlock + 3 upgrade buttons. All
# spending goes through GameState (unlock = 1 evolution stone,
# upgrades = gold only) and _refresh_skill_panel() re-renders the
# view + buttons after every action.
var _skill_gold_label: Label = null
var _skill_stones_label: Label = null
var _skill_detail_label: Label = null
var _skill_unlock_button: Button = null
var _skill_upgrade_buttons: Dictionary = {} # track -> Button
var _skill_action_row: HBoxContainer = null
var _skill_selected_tower: String = ""
var _skill_selected_passive: String = "" # passive id selected in the upgrade window (gold purchase, Ch.49)
## Skill reset (2026-12-03, user): header button + confirm
## dialog (custom overlay, not ConfirmationDialog — same dark
## brass theme, renders in the headless render tests). The
## dialog shows the refund computed by
## GameState.skill_reset_refund() before the player confirms.
var _skill_reset_button: Button = null
var _skill_reset_dialog: Control = null
var _skill_reset_dialog_text: Label = null
var _skill_reset_refund: Dictionary = {}
var _gallery_overlay: Control = null
var _gallery_grid: GridContainer = null
var _gallery_count_label: Label = null
var _gallery_close_button: Button = null
var _gallery_gears: Array = []
var _gallery_built: bool = false
## The lobby's main content (top bar + map + preview, the MarginContainer
## built in _build_ui) — hidden while the gallery is open so the
## dimmed key-art backdrop is the only thing behind the panel. That
## keeps the gallery-open frame under the 200 draw-call bar (the
## lobby alone is ~140; the gallery adds ~86) and matches the
## reference, which shows dark gears — not the map — behind the panel.
var _lobby_content: Control = null
# Loading screen + async battle load (bug 2 fix, 2026-11-26): the
# old _on_launch_pressed called change_scene_to_file synchronously,
# and battle _ready() then built the whole 3D field (terrain,
# scenery, path, HUD, 73 .obj models) before the first frame — a
# 10+ second freeze on the single-threaded web build. Now the press
# shows this overlay immediately and the battle scene loads on a
# background thread (ResourceLoader.load_threaded_request, polled
# in _process); the scene switches when the load finishes.
var _loading_overlay: Control = null
var _loading_spinner: TextureRect = null
var _loading_title: Label = null
var _loading_bar: ProgressBar = null
var _loading_pct_label: Label = null
var _load_state: int = 0 # 0 idle, 1 battle scene loading
const BATTLE_SCENE_PATH := "res://scenes/main.tscn"


func _ready() -> void:
	ThemeDB.fallback_font = FONT_KR
	_gs = get_tree().root.get_node_or_null("GameState")
	# Own SoundManager instance (same pattern as battle.gd — it is
	# not an autoload): the lobby's click SFX comes from here.
	_sound = SoundManager.new()
	add_child(_sound)
	# Audio settings are persisted in GameState (ch. 33): the SFX flag
	# drives this lobby's SoundManager, the BGM flag the music below —
	# so a setting from the last battle carries into the lobby. Old
	# saves only had `muted`; GameState migrates it (muted=true ->
	# both flags off) at load, so this read is already migrated.
	if _gs != null:
		_sound.set_muted(not bool(_gs.sfx_on))
	_apply_bgm_setting()
	data = DataLoader.new()
	if not data.load_all():
		push_error("Lobby: failed to load game data")
	_selected_stage = _gs.selected_stage
	if _selected_stage.is_empty():
		_selected_stage = "stage-1"
	_build_ui()
	_build_skill_overlay()
	_build_gallery_overlay()
	_build_loading_overlay()
	_build_settings_panel()
	_refresh_stage_rows()
	# Sync the launch area with the initial selection: a locked
	# initial stage shows the locked message, not the button
	# (2026-12-03, locked preview). In practice the persisted
	# selection is always unlocked (launch_stage checks unlock),
	# so this is a no-op guard.
	_set_locked_launch(not _gs.is_stage_unlocked(_gs.stage_number(_selected_stage)))
	# Game-over -> 업그레이드 (2026-12-02): battle sets the
	# transient flag when the player picks 업그레이드 on the fail
	# screen — open straight into the upgrade window with the
	# kept run gold. Cleared here so it fires exactly once.
	if _gs != null and _gs.open_upgrade_on_lobby:
		_gs.open_upgrade_on_lobby = false
		_open_skill_tree()
	# Landing page -> 업그레이드 (2026-12-03): the skill window
	# was opened from the landing page, so its close button
	# returns to the landing page — and says so.
	if _gs != null and _gs.return_to_landing_after_upgrade:
		if _skill_close_button != null:
			_skill_close_button.text = "랜딩으로 돌아가기"


func _process(delta: float) -> void:
	# Preview frame tracks the panel rect (a window resize moves
	# the panel — the border frame is a root-level child, see
	# _layout_preview_frame).
	if _preview_panel != null:
		var r: Rect2 = _preview_panel.get_global_rect()
		if r != _preview_frame_rect:
			_layout_preview_frame()
	# Dreamy blue aura pulse on the selected island (see
	# _pulse_selection_glow).
	_pulse_selection_glow()
	# Async battle load (bug 2 fix): while loading, spin the
	# indicator and poll the threaded load; the scene switches
	# when the load finishes (see _poll_battle_load).
	if _load_state == 1:
		_poll_battle_load(delta)


# ---------------------------------------------------------------- helpers

func _make_button(text: String, primary: bool = false) -> Button:
	var b: Button = Button.new()
	b.add_theme_font_override("font", FONT_KR)
	if primary:
		DesignTokens.style_button_primary(b)
	else:
		DesignTokens.style_button_secondary(b)
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	# Every lobby button gets the click sound + press effect
	# (polish round 2026-11-26, strengthened 2026-11-26): sink on
	# button_down, spring back + click on release (`pressed`).
	_wire_press(b)
	b.button_down.connect(_sink_feedback.bind(b))
	b.button_up.connect(_release_feedback.bind(b))
	b.pressed.connect(_on_lobby_button_pressed.bind(b))
	return b


func _make_label() -> Label:
	var l: Label = Label.new()
	l.add_theme_font_override("font", FONT_KR)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	return l


func _make_symbol_label(text: String) -> Label:
	var l: Label = _make_label()
	l.add_theme_font_override("font", FONT_KR_BOLD)
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## Round brass icon button (top-right): the converted medallion art
## as a TextureRect with its label underneath, like the reference.
## The label text is also the click target's tooltip so tests can
## find the button by text (the Button itself has no text).
## NOTE: this is NOT a TextureButton — a TextureButton's minimum
## size is its 500px texture, and anchors do not shrink a control
## below its minimum size, so it blew the top bar up to 500px tall.
## WHOLE-COLUMN CLICK TARGET (bug 1 fix, 2026-11-26): the root is a
## plain Control sized to the content (56px icon + 2px + label), and
## ONE invisible Button covers its entire rect — icon AND label —
## added last so it draws (and picks) on top of both. The icon and
## the label are visual only (mouse_filter IGNORE) and sit below it.
## The previous layout (VBoxContainer > 56x56 wrap > Button) only
## made the 56px icon itself clickable: the label below it was a
## dead zone, and in the shipped web build icon taps did not reach
## the button at all while label taps did (measured headless, local
## tree AND the shipped 1570f08 pack: icon taps opened the overlay,
## label taps did nothing — the exact inverse of the live symptom,
## so the live failure is a web-runtime hit-testing difference on
## that nested wrap; one full-column Button removes the fragile
## geometry entirely). A Button must NOT be a direct child of the
## VBoxContainer here — the container would resize it to a 0-height
## strip on its next sort — hence the plain-Control root with
## manual child layout. Hover lift + sink/spring press effects
## still run on the root, so icon + label scale together.
func _make_icon_button(tex_path: String, label_text: String, on_pressed: Callable) -> Control:
	# Label first: its minimum size drives the root's width/height.
	var lab: Label = _make_label()
	# 2026-12-03 (user): the old 13px Regular + TEXT_SECONDARY
	# (#B8C2CF) washed out against the bright preview art — the
	# labels now use 15px Bold in BRASS_LIGHT (#E8BC6A, the lobby's
	# brass accent) with a dark shadow, so they read on both the
	# dark gear background and the bright art. Column height
	# 56+2+~19 = ~77px still fits the 83px logo bar, and the wider
	# labels only widen their own column (min 56px).
	lab.add_theme_font_override("font", FONT_KR_BOLD)
	lab.add_theme_font_size_override("font_size", 15)
	lab.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	lab.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	lab.add_theme_constant_override("shadow_offset_x", 1)
	lab.add_theme_constant_override("shadow_offset_y", 1)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.text = label_text
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lab_size: Vector2 = lab.get_combined_minimum_size()
	if lab_size.x <= 0.0 or lab_size.y <= 0.0:
		# Fallback if the font metrics are unavailable off-tree.
		lab_size = Vector2(FONT_KR_BOLD.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15).x, FONT_KR_BOLD.get_height(15))
	var w: float = maxf(56.0, lab_size.x)
	var h: float = 56.0 + 2.0 + lab_size.y
	var root := Control.new()
	root.custom_minimum_size = Vector2(w, h)
	root.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var icon := TextureRect.new()
	icon.texture = _load_texture(tex_path)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.position = Vector2((w - 56.0) * 0.5, 0.0)
	icon.size = Vector2(56, 56)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(icon)
	lab.position = Vector2(0.0, 58.0)
	lab.size = Vector2(w, lab_size.y)
	root.add_child(lab)
	var btn := Button.new()
	var empty_sb := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)
	btn.add_theme_stylebox_override("focus", empty_sb)
	btn.add_theme_stylebox_override("disabled", empty_sb)
	btn.tooltip_text = label_text
	btn.focus_mode = Control.FOCUS_NONE
	root.add_child(btn)
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(on_pressed)
	# Click sound + press effect on the whole root (icon + label
	# scale together), hover lift on the root too (polish round
	# 2026-11-26). The root's own mouse_filter is STOP by default,
	# so it emits mouse_entered/exited; the Button child still gets
	# the click. Sink on button_down, spring back on release
	# (strengthened 2026-11-26 — same strong press as the other
	# lobby buttons).
	_wire_press(root)
	btn.button_down.connect(_sink_feedback.bind(root))
	btn.button_up.connect(_release_feedback.bind(root))
	btn.pressed.connect(_on_lobby_button_pressed.bind(root))
	_wire_hover(root)
	_icon_buttons.append(root)
	return root


## Island nodes have NO backing panel at all (black-square fix
## 2026-11-26): the old version returned a transparent StyleBoxFlat
## that still drew its drop shadow — a blurred RECTANGLE the size
## of the whole 230x166 node, which read as a messy black square
## behind every island. Now the panel draws nothing (StyleBoxEmpty)
## and the island floats directly on the gear background; its only
## shadow is the soft elliptical texture added in _build_stage_card
## (see _island_shadow_texture). Content margins are 0 either way —
## the art, banner and badge are positioned absolutely inside.
func _island_stylebox(_bg: Color, _border: Color, _border_width: int) -> StyleBoxEmpty:
	return StyleBoxEmpty.new()


func _badge_stylebox(bg: Color, border: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = DesignTokens.stylebox(bg, border, 1, 6)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	return sb


func _show_message(text: String) -> void:
	_message_label.text = text


func _load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## Preview-panel frame assembly (2026-11-26). Idempotent: frees
## any previous frame nodes, then rebuilds from the given textures
## — each texture may be null, and a null texture simply skips that
## element, so a missing file falls back to the current unframed
## panel instead of a broken one. The probe exercises this directly
## with (null, null, null) and then restores the real textures.
##  * border: a NinePatchRect over the WHOLE preview panel, a direct
##    child of the lobby root (above the panel subtree).
##    The texture is cropped to its opaque bbox first (see
##    _cropped_frame_texture) and the NinePatch is expanded
##    outward from the panel's rect by the thin gold line's
##    insets in _layout_preview_frame, so the thin line sits
##    exactly on the panel edge at any window size (thin-line
##    refinement 2026-11-26, supersedes the exact-rect fit);
##    mouse IGNORE so
##    it never blocks clicks; BORDER_TINT warms its gold to the
##    launch plaque.
##  * name banner: the plain name label moves into a 296x98 wrap
##    with the steel banner image behind it (label on top, 20px gold
##    — the banner's flat center fits ~200px of text, so 24px would
##    spill onto the folded ribbon ends); BANNER_TINT is a
##    whisper-warm. The waves/status line below is untouched.
##  * gears: 470x156 centered on the launch wrap, BEHIND the plaque
##    (added before the frame node); the plaque shrinks to 260x86
##    and the gears extend past the PANEL edges — the panel clips
##    (clip_contents, see _build_ui), so their outer halves are cut
##    off at the panel edge like the reference. GEARS_TINT
##    darkens/desaturates them into the warm brown so they read as
##    background decoration. Without the gears texture the plaque
##    stays full-rect as before.
func _apply_preview_frames(border_tex: Texture2D, banner_tex: Texture2D, gears_tex: Texture2D) -> void:
	# --- Border frame (whole panel).
	if _preview_border != null and is_instance_valid(_preview_border):
		_preview_border.queue_free()
		_preview_border = null
	if border_tex != null and _preview_panel != null:
		var border := NinePatchRect.new()
		border.name = "PreviewBorder"
		border.texture = _cropped_frame_texture(border_tex)
		border.patch_margin_left = FRAME_PATCH_MARGIN_SIDE
		border.patch_margin_right = FRAME_PATCH_MARGIN_SIDE
		border.patch_margin_top = FRAME_PATCH_MARGIN_TOP_BOTTOM
		border.patch_margin_bottom = FRAME_PATCH_MARGIN_TOP_BOTTOM
		border.mouse_filter = Control.MOUSE_FILTER_IGNORE
		border.modulate = BORDER_TINT
		add_child(border)
		_preview_border = border
		_layout_preview_frame()
	# --- Name banner (replaces the plain name label area).
	if _preview_name != null and _preview_name.get_parent() != null:
		_preview_name.get_parent().remove_child(_preview_name)
	if _name_banner_wrap != null and is_instance_valid(_name_banner_wrap):
		_name_banner_wrap.queue_free()
		_name_banner_wrap = null
		_name_banner = null
	if banner_tex != null and _preview_lower_vbox != null and _preview_name != null:
		var wrap := Control.new()
		wrap.name = "NameBannerWrap"
		wrap.custom_minimum_size = NAME_BANNER_SIZE
		wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_preview_lower_vbox.add_child(wrap)
		_preview_lower_vbox.move_child(wrap, 0)
		var banner := TextureRect.new()
		banner.name = "NameBanner"
		banner.texture = banner_tex
		banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		banner.set_anchors_preset(Control.PRESET_FULL_RECT)
		banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		banner.modulate = BANNER_TINT
		wrap.add_child(banner)
		_name_banner = banner
		_name_banner_wrap = wrap
		# The name text renders ON TOP of the banner, centered, in
		# the existing gold name style at 20px (see above). The
		# label must center VERTICALLY in the 98px wrap: the steel
		# plaque itself is only ~55px tall in the middle of the
		# banner image, so top-aligned text would sit on the
		# banner's top trim instead of on the plaque.
		_preview_name.add_theme_font_size_override("font_size", 20)
		_preview_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_preview_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_preview_name.set_anchors_preset(Control.PRESET_FULL_RECT)
		wrap.add_child(_preview_name)
	else:
		# Fallback: the plain label, as before the assembly.
		if _preview_lower_vbox != null and _preview_name != null:
			_preview_name.add_theme_font_size_override("font_size", 24)
			_preview_name.set_anchors_preset(Control.PRESET_TOP_LEFT)
			_preview_lower_vbox.add_child(_preview_name)
			_preview_lower_vbox.move_child(_preview_name, 0)
	# --- Launch gears (behind the plaque).
	if _launch_gears != null and is_instance_valid(_launch_gears):
		_launch_gears.queue_free()
		_launch_gears = null
	if gears_tex != null and _launch_wrap != null and _launch_frame != null:
		var gears := TextureRect.new()
		gears.name = "LaunchGears"
		gears.texture = gears_tex
		gears.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		gears.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		gears.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gears.modulate = GEARS_TINT
		gears.anchor_left = 0.5
		gears.anchor_right = 0.5
		gears.anchor_top = 0.5
		gears.anchor_bottom = 0.5
		gears.offset_left = -LAUNCH_GEARS_SIZE.x * 0.5
		gears.offset_right = LAUNCH_GEARS_SIZE.x * 0.5
		gears.offset_top = -LAUNCH_GEARS_SIZE.y * 0.5
		gears.offset_bottom = LAUNCH_GEARS_SIZE.y * 0.5
		_launch_wrap.add_child(gears)
		# Gears go BEHIND the plaque (lowest index in the wrap
		# after nothing else is below the frame): move to index 0.
		_launch_wrap.move_child(gears, 0)
		_launch_gears = gears
		# The plaque shrinks so the end gears peek out.
		_launch_frame.anchor_left = 0.5
		_launch_frame.anchor_right = 0.5
		_launch_frame.anchor_top = 0.5
		_launch_frame.anchor_bottom = 0.5
		_launch_frame.offset_left = -LAUNCH_PLAQUE_FRAMED_SIZE.x * 0.5
		_launch_frame.offset_right = LAUNCH_PLAQUE_FRAMED_SIZE.x * 0.5
		_launch_frame.offset_top = -LAUNCH_PLAQUE_FRAMED_SIZE.y * 0.5
		_launch_frame.offset_bottom = LAUNCH_PLAQUE_FRAMED_SIZE.y * 0.5
	elif _launch_frame != null:
		# Fallback: the plaque stays full-rect as before.
		_launch_frame.set_anchors_preset(Control.PRESET_FULL_RECT)


## Keep the border frame wrapped on the preview panel. Called
## once the panel is laid out and whenever its rect changes (see
## _process) — a window resize moves the panel. The frame is a
## NinePatchRect expanded outward from the panel's rect by the thin
## gold line's insets (FRAME_LINE_INSET_*, thin-line refinement
## 2026-11-26): the LINE lands exactly on the panel edge at any
## window size — the texture's own outer edge overhangs the panel
## by those few pixels instead. (Final lobby change 2026-11-26:
## the info chip is no longer positioned here — it lives in the
## preview vbox between the art and the name banner, laid out by
## the container, centered and clear of the frame.)
func _layout_preview_frame() -> void:
	if _preview_panel == null:
		return
	_center_preview_panel_on_screen()
	var r: Rect2 = _preview_panel.get_global_rect()
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	_preview_frame_rect = r
	if _preview_border != null and is_instance_valid(_preview_border):
		_preview_border.position = r.position - FRAME_LINE_INSET_TOP_LEFT
		_preview_border.size = r.size + FRAME_LINE_INSET_TOP_LEFT + FRAME_LINE_INSET_BOTTOM_RIGHT


## Screen-centering for the preview card (2026-12-04, user: the
## space above and below the card must be equal). The container
## centers the panel in the MAIN area, whose center sits (top bar
## 83 + root separation 8) / 2 = 45.5px below the screen center,
## so the card sat 45px low on the full screen (measured 121px
## above / 31px below). This lifts the panel so its center lands
## on the viewport center instead. It only moves the panel's
## position — never its size — so the height stays content-driven
## (it varies a little per stage as the chip text wraps) and the
## shift is recomputed from the current height each time. It is
## idempotent (a no-op once the panel is centered) and runs from
## _layout_preview_frame, which _process already calls whenever
## the panel rect changes (resize, stage select) — so a container
## re-sort that resets the position is corrected in the same
## frame, before rendering. Setting position never marks the
## container dirty, so there is no layout loop.
func _center_preview_panel_on_screen() -> void:
	var panel: Control = _preview_panel
	if panel == null:
		return
	var parent: Control = panel.get_parent() as Control
	if parent == null:
		return
	var r: Rect2 = panel.get_global_rect()
	if r.size.y <= 0.0:
		return
	var vp_h: float = get_viewport().get_visible_rect().size.y
	var target_top: float = vp_h * 0.5 - r.size.y * 0.5
	var parent_top: float = parent.get_global_rect().position.y
	var target_y: float = target_top - parent_top
	if absf(panel.position.y - target_y) > 0.5:
		panel.position.y = target_y


## Crop the border-frame texture to its opaque bbox (frame fix
## 2026-11-26): the 353x707 PNG is mostly transparent margin
## (~46px sides, ~21px top, ~40px bottom — measured), so the
## visible gold lines only hug the panel edge once the margins are
## gone (cropped 262x647). Cached — the crop runs once per lobby.
static var _cropped_border_texture: Texture2D = null


static func _cropped_frame_texture(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	if _cropped_border_texture != null:
		return _cropped_border_texture
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return tex
	var used: Rect2i = img.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return tex
	_cropped_border_texture = ImageTexture.create_from_image(img.get_region(used))
	return _cropped_border_texture


## Warm brown panel gradient (frame fix 2026-11-26, sampled from
## ref image-8ddc6040.png): a generated 1x64 vertical gradient
## used as the panel's StyleBoxTexture — 0 extra draw calls.
## Stops (whole-panel fractions, see the consts above): flat dark
## warm brown to 62%, glow peak at 86% (behind the launch plaque),
## dark warm brown at the bottom. Cached — generated once.
static var _panel_gradient_texture: Texture2D = null


static func _warm_panel_gradient_texture() -> Texture2D:
	if _panel_gradient_texture != null:
		return _panel_gradient_texture
	var stops: Array = [
		[0.0, PANEL_GRADIENT_TOP],
		[0.62, PANEL_GRADIENT_TOP],
		[0.86, PANEL_GRADIENT_GLOW],
		[1.0, PANEL_GRADIENT_BOTTOM],
	]
	var img := Image.create(1, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		img.set_pixel(0, y, _sample_gradient(stops, float(y) / 63.0))
	_panel_gradient_texture = ImageTexture.create_from_image(img)
	return _panel_gradient_texture


static func _sample_gradient(stops: Array, t: float) -> Color:
	var tt: float = clampf(t, 0.0, 1.0)
	for i in range(stops.size() - 1):
		var t0: float = float(stops[i][0])
		var t1: float = float(stops[i + 1][0])
		if tt >= t0 and tt <= t1:
			var f: float = 0.0 if t1 <= t0 else (tt - t0) / (t1 - t0)
			return (stops[i][1] as Color).lerp(stops[i + 1][1] as Color, f)
	return stops[stops.size() - 1][1] as Color


## The panel's background stylebox (frame fix 2026-11-26): the
## warm gradient above, 0 content margins so the art touches the
## panel edges. NOTE: StyleBoxTexture has no corner radius in
## Godot 4.4 (set_corner_radius_all does not exist on it — calling
## it aborts the function and leaves the panel unstyled), so the
## panel corners are square; the border frame drawn over the
## panel edge covers them.
static func _preview_panel_stylebox() -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = _warm_panel_gradient_texture()
	sb.content_margin_left = 0.0
	sb.content_margin_right = 0.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	return sb


## Preview-art source (polish round 2026-11-26): concept art first,
## then the battlefield art, then the old preview art. Returns the
## first path that actually exists — never a missing texture.
func _resolve_preview_art_path(n: int) -> String:
	var concept: String = PREVIEW_CONCEPT_FMT % n
	if ResourceLoader.exists(concept):
		return concept
	var bg: String = PREVIEW_ART_FMT % n
	if ResourceLoader.exists(bg):
		return bg
	return PREVIEW_ART_FALLBACK_FMT % n


## Feather shader material for the preview art (see
## PREVIEW_FEATHER_SHADER_CODE): soft-fades the art's edges into
## the panel. Built once per lobby; a shader costs no extra draw
## calls, only the one TextureRect draw.
static func _make_preview_fade_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = PREVIEW_FEATHER_SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat


## UI click sound (audio/click.wav via this lobby's SoundManager).
## _click_plays counts the calls so tests can verify the press path
## headless (no audio device is needed to prove the call ran).
func _play_click() -> void:
	_click_plays += 1
	if _sound != null:
		_sound.play("click")


## Lobby BGM (2026-11-26): soft cheerful music-box loop
## (audio/bgm_lobby.ogg, 32s, synthesized by tools/gen_bgm.py).
## Autoplay at -18 dB, looped. Silent when GameState.bgm_on is off
## (ch. 33 — the old single `muted` flag is split into bgm_on /
## sfx_on; GameState migrates old saves). A plain child of the lobby
## scene, so it stops automatically when the scene changes to battle
## — battle stays SFX-only.
const BGM_PATH := "res://audio/bgm_lobby.ogg"
const BGM_VOLUME_DB := -18.0


func _start_bgm() -> void:
	if _bgm_player != null:
		return
	if _gs != null and not bool(_gs.bgm_on):
		return
	if not ResourceLoader.exists(BGM_PATH):
		return
	var base: AudioStreamOggVorbis = load(BGM_PATH) as AudioStreamOggVorbis
	if base == null:
		return
	var stream: AudioStreamOggVorbis = base.duplicate() as AudioStreamOggVorbis
	stream.loop = true
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.stream = stream
	_bgm_player.volume_db = BGM_VOLUME_DB
	_bgm_player.bus = "Master"
	add_child(_bgm_player)
	_bgm_player.play()


## Stop the lobby BGM now (settings toggle off). The player node is
## freed so a later _start_bgm builds a fresh looped stream.
func _stop_bgm() -> void:
	if _bgm_player == null:
		return
	_bgm_player.stop()
	_bgm_player.queue_free()
	_bgm_player = null


## Apply the persisted BGM flag right now: off stops the music at
## once, on (re)starts it. Called at _ready and from the settings
## panel's bgm_changed signal.
func _apply_bgm_setting() -> void:
	if _gs != null and not bool(_gs.bgm_on):
		_stop_bgm()
	else:
		_start_bgm()


## Settings panel (2026-11-26, ch. 33): the SAME panel battle.gd
## opens — built once, hidden until the gear button is pressed.
## BGM/SFX signals apply immediately here; the HP-bar signal is not
## connected (no mobs in the lobby — the flag is only persisted).
func _build_settings_panel() -> void:
	_settings_panel = SettingsPanel.new()
	add_child(_settings_panel)
	_settings_panel.bgm_changed.connect(_on_settings_bgm_changed)
	_settings_panel.sfx_changed.connect(_on_settings_sfx_changed)


func _on_settings_pressed() -> void:
	_play_click()
	if _settings_panel != null:
		_settings_panel.show_panel()


func _on_settings_bgm_changed(_on: bool) -> void:
	_apply_bgm_setting()


func _on_settings_sfx_changed(on: bool) -> void:
	if _sound != null:
		_sound.set_muted(not on)


## Shared press handler for every lobby button: click sound plus a
## spring-back release (see _release_feedback). `root` is the visual
## root to scale — the button itself for plain Buttons, the vbox/wrap
## for icon/launch buttons (so frame + label scale together with the
## text). Connected to `pressed` (fires on release), while
## `button_down`/`button_up` drive the sink/spring (see
## _sink_feedback) — the old version only ran on `pressed`, so
## nothing visibly happened until release and the press felt stiff.
func _on_lobby_button_pressed(root: Control) -> void:
	_press_feedback(root)


## Press profile for a control: [sink scale, down px, brightness
## dip]. The launch wrap gets the deepest profile at its build site;
## everything else defaults to the standard strong press.
func _wire_press(c: Control, sink_scale: float = 0.92, down_px: float = 2.0, dip: float = 0.88) -> void:
	_press_profile[c] = [sink_scale, down_px, dip]


## Sink (button_down): the button travels DOWN like a physical
## button — scale to its sink depth AND 2-3px down in ~0.07s, with
## a slight brightness dip. The pre-sink position is recorded so the
## release can spring back to exactly where the button lives (the
## button may be a container child — its layout position).
func _sink_feedback(c: Control) -> void:
	if c == null:
		return
	var old: Tween = _hover_tweens.get(c, null)
	if old is Tween and old.is_valid():
		old.kill()
	_press_base_pos[c] = c.position
	var prof: Array = _press_profile.get(c, [0.92, 2.0, 0.88])
	var sink_scale: float = float(prof[0])
	var down: float = float(prof[1])
	var dip: float = float(prof[2])
	c.pivot_offset = c.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2(sink_scale, sink_scale), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "position", _press_base_pos[c] + Vector2(0, down), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "modulate", Color(dip, dip, dip), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_hover_tweens[c] = tw


## Spring back (button_up / release): scale overshoots to target +
## 0.04 (~1.04 unhovered) in ~0.10s with a back/ease-out, then
## settles to the hover lift (1.05) or 1.0 in ~0.10s; position and
## brightness return over the same ~0.20s. Visual only — no sound.
func _release_feedback(c: Control) -> void:
	if c == null:
		return
	var old: Tween = _hover_tweens.get(c, null)
	if old is Tween and old.is_valid():
		old.kill()
	c.pivot_offset = c.size * 0.5
	var target: float = 1.0
	if bool(_hover_state.get(c, false)):
		target = float(_hover_lift.get(c, 1.05))
	var over: float = target + 0.04
	var base: Vector2 = _press_base_pos.get(c, c.position)
	var target_mod: Color = Color(1.08, 1.08, 1.08) if bool(_hover_state.get(c, false)) else Color.WHITE
	var tw := create_tween()
	tw.tween_property(c, "scale", Vector2(over, over), 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(c, "position", base, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(c, "modulate", target_mod, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2(target, target), 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tweens[c] = tw


func _press_feedback(c: Control) -> void:
	# Click sound + spring back (kept as one call so the old press
	# path — _on_lobby_button_pressed, island release, tests — is
	# unchanged: press = sound + release spring).
	_play_click()
	_release_feedback(c)


## Hover lift (polish round 2026-11-26): on mouse_entered, tween a
## subtle scale lift + brightness lift (~0.12s); on mouse_exited,
## tween back. The control's own mouse_filter must let the events
## through — PanelContainer / Button / VBoxContainer default to
## MOUSE_FILTER_STOP, so they emit mouse_entered natively; children
## that must not block clicks keep MOUSE_FILTER_IGNORE (the hover
## still fires on the parent, which is rect-based, not topmost-based).
func _wire_hover(c: Control, lift: float = 1.05) -> void:
	_hover_lift[c] = lift
	_hover_state[c] = false
	c.mouse_entered.connect(_on_hover_entered.bind(c))
	c.mouse_exited.connect(_on_hover_exited.bind(c))


func _on_hover_entered(c: Control) -> void:
	_hover_state[c] = true
	_apply_hover_lift(c, true)


func _on_hover_exited(c: Control) -> void:
	_hover_state[c] = false
	_apply_hover_lift(c, false)


func _apply_hover_lift(c: Control, lifted: bool) -> void:
	var old: Tween = _hover_tweens.get(c, null)
	if old is Tween and old.is_valid():
		old.kill()
	c.pivot_offset = c.size * 0.5
	var lift: float = float(_hover_lift.get(c, 1.05)) if lifted else 1.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2(lift, lift), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate", Color(1.08, 1.08, 1.08) if lifted else Color.WHITE, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tweens[c] = tw


## Preview crossfade (polish round 2026-11-26): fade the preview
## art + info content 1→0 (~0.13s), run `swap` (which replaces the
## content), then fade 0→1 (~0.18s) — total ~0.3s, "스르륵". A
## rapid re-click kills the in-flight tween and restarts from the
## CURRENT alpha (no snap, no stacked tweens), so the panel can
## never be left invisible. The fade uses self_modulate on the art
## (modulate stays reserved for the locked dim) and modulate on the
## chip + name/info labels; the launch button and message label are
## not faded.
func _crossfade_preview(swap: Callable) -> void:
	if _preview_art == null:
		swap.call()
		return
	if _preview_fade_tween != null and _preview_fade_tween.is_valid():
		_preview_fade_tween.kill()
	var start_a: float = clampf(_preview_art.self_modulate.a, 0.0, 1.0)
	_preview_fade_tween = create_tween()
	_preview_fade_tween.tween_method(_set_preview_fade, start_a, 0.0, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_preview_fade_tween.tween_callback(swap)
	_preview_fade_tween.tween_method(_set_preview_fade, 0.0, 1.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_preview_fade(a: float) -> void:
	var v: float = clampf(a, 0.0, 1.0)
	if _preview_art != null:
		_preview_art.self_modulate = Color(1, 1, 1, v)
	if _preview_overlay != null:
		_preview_overlay.modulate = Color(1, 1, 1, v)
	# The name fades as one unit with its banner (the wrap's
	# modulate multiplies into both children): when the banner is
	# present, fade the wrap only — fading the label as well would
	# square the alpha. Without the banner, fade the plain label.
	if _name_banner_wrap != null and is_instance_valid(_name_banner_wrap):
		_name_banner_wrap.modulate = Color(1, 1, 1, v)
	elif _preview_name != null:
		_preview_name.modulate = Color(1, 1, 1, v)
	if _preview_info != null:
		_preview_info.modulate = Color(1, 1, 1, v)


## Equal-visual-area island display size (fix round 2026-11-26).
## `aspect` is the texture's own w/h (the caller reads it off the
## loaded texture — never a hardcoded table). w = sqrt(A x aspect),
## h = sqrt(A / aspect), so every island covers the same area A
## whatever its shape. Stage 10 is deliberately 10% larger per
## dimension (1.21x area) as the final stage. A safety clamp keeps
## the result inside ISLAND_ART_MAX (the 230px column pitch and
## the 148px art zone) if a future texture has an extreme aspect.
static func island_display_size(aspect: float, stage_num: int) -> Vector2:
	if aspect <= 0.0:
		aspect = 1.6
	var w: float = sqrt(ISLAND_DISPLAY_AREA * aspect)
	var h: float = sqrt(ISLAND_DISPLAY_AREA / aspect)
	if stage_num == 10:
		w *= 1.10
		h *= 1.10
	var s: float = minf(1.0, minf(ISLAND_ART_MAX.x / w, ISLAND_ART_MAX.y / h))
	return Vector2(w * s, h * s)


## Soft dreamy cyan-blue selection aura (2026-11-26, ref
## image-5b56a009.png — REPLACES the old gold elliptical glow):
## a radial-gradient aura, slightly larger than the island node
## (AURA_SIZE 270x200 over the 230x166 node), brighter as a cyan
## ring hugging the island's edge and fading to nothing at the
## texture edge, with almost no tint over the island's center so
## the art never washes out. The 3 floating orbs are separate nodes
## (see _build_stage_card — they must draw IN FRONT of the art,
## while the aura draws behind it). Generated once and cached.
static var _glow_texture: Texture2D = null


static func _selection_glow_texture() -> Texture2D:
	if _glow_texture != null:
		return _glow_texture
	var size := Vector2i(int(AURA_SIZE.x), int(AURA_SIZE.y))
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var cx: float = size.x * 0.5
	var cy: float = size.y * 0.5
	for y in range(size.y):
		for x in range(size.x):
			var nx: float = (float(x) - cx) / cx
			var ny: float = (float(y) - cy) / cy
			var d: float = sqrt(nx * nx + ny * ny)
			if d >= 1.0:
				continue
			# Wide faint haze (0.16 peak, strongest at the center,
			# fading out) + a brighter ring band hugging the island
			# (peaks at d ~0.55, gone by the edge) — the reference's
			# bright cyan rim with a soft mist around it.
			var haze: float = 0.16 * pow(1.0 - d, 1.5)
			var band: float = smoothstep(0.30, 0.55, d) * (1.0 - smoothstep(0.55, 0.95, d))
			var a: float = haze + 0.55 * band
			# The ring reads brighter/cyan, the haze deeper blue.
			var w: float = clampf(band, 0.0, 1.0)
			var col := Color(0.30, 0.60, 1.0).lerp(Color(0.55, 0.92, 1.0), w)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	_glow_texture = ImageTexture.create_from_image(img)
	return _glow_texture


## Soft elliptical ground shadow for one island (2026-11-26 — the
## black-square fix: the old StyleBoxFlat shadow was a blurred
## RECTANGLE the size of the whole 230x166 node, which read as a
## messy black square behind the island; the island textures
## themselves are clean — corner mean alpha 0-5, low-alpha dark
## residue under 2% of pixels). A dark radial ellipse, widest under
## the island and fading to nothing, so the island floats on the
## gear background with only a soft offset shadow. Cached.
static var _shadow_texture: Texture2D = null


static func _island_shadow_texture() -> Texture2D:
	if _shadow_texture != null:
		return _shadow_texture
	var size := Vector2i(256, 128)
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var cx: float = size.x * 0.5
	var cy: float = size.y * 0.5
	for y in range(size.y):
		for x in range(size.x):
			var nx: float = (float(x) - cx) / cx
			var ny: float = (float(y) - cy) / cy
			var d: float = sqrt(nx * nx + ny * ny)
			if d >= 1.0:
				continue
			img.set_pixel(x, y, Color(0, 0, 0, 0.45 * pow(1.0 - d, 1.8)))
	_shadow_texture = ImageTexture.create_from_image(img)
	return _shadow_texture


## One glowing orb (the aura's floating dots): a 64x64 radial dot
## with a bright core and a soft falloff. Cached per color (gold
## and cyan — the reference's orbs).
static var _dot_textures: Dictionary = {}


static func _glow_dot_texture(col: Color) -> Texture2D:
	var key: String = "%d_%d_%d" % [int(col.r * 255.0), int(col.g * 255.0), int(col.b * 255.0)]
	if _dot_textures.has(key):
		return _dot_textures[key]
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c: float = size * 0.5
	for y in range(size):
		for x in range(size):
			var d: float = Vector2(float(x) - c, float(y) - c).length() / c
			if d >= 1.0:
				continue
			# Bright core (full alpha inside 0.35r) + soft skirt.
			var a: float = 1.0 if d < 0.35 else pow(1.0 - (d - 0.35) / 0.65, 2.0)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	var tex: Texture2D = ImageTexture.create_from_image(img)
	_dot_textures[key] = tex
	return tex


## Gentle slow pulse for the dreamy feel (~2.4s): the selected
## island's aura breathes (alpha 0.64-1.0, scale 0.97-1.03) and its
## orbs shimmer with phase offsets. Driven in _process from the
## clock (no tween lifecycle to manage across selection changes).
func _pulse_selection_glow() -> void:
	var glow: TextureRect = _card_glow.get(_selected_stage, null)
	if glow == null or not glow.visible:
		return
	var t: float = Time.get_ticks_msec() / 1000.0
	var ph: float = t * TAU / AURA_PULSE_PERIOD
	var s: float = 1.0 + 0.03 * sin(ph)
	glow.modulate = Color(1, 1, 1, 0.82 + 0.18 * sin(ph))
	glow.scale = Vector2(s, s)
	var dots: Array = _card_dots.get(_selected_stage, [])
	for i in range(dots.size()):
		var d: TextureRect = dots[i]
		if d == null:
			continue
		d.modulate = Color(1, 1, 1, 0.65 + 0.35 * sin(ph + float(i) * 1.3))


# ---------------------------------------------------------------- UI build

func _build_ui() -> void:
	# Key art backdrop (dark clockwork frame + fire/ice spirits) with a
	# dim overlay so the panels read on top.
	var bg_tex: Texture2D = _load_texture("res://assets/art/keyart-lobby.webp")
	if bg_tex != null:
		var bg := TextureRect.new()
		bg.texture = bg_tex
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	else:
		var bg := ColorRect.new()
		bg.color = DesignTokens.BG_DEEP
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)
	_lobby_content = margin

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	# Top bar: icon buttons (left), title (center), spacer (right).
	# 2026-12-03 (user): the buttons were at the top-right where the
	# preview card hid them — moved to the top-left. The right
	# spacer is exactly as wide as the left button block, so the
	# CenterContainer still centers the logo on the screen.
	# NOTE (2026-11-30, Steam): the Soul Bead panel that used to sit
	# at the left is gone with the beads.
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	root.add_child(top)
	# Left button block: 업그레이드 / 타워 도감 / 설정, in that
	# order. Skill tree (2026-12-02, Lucky Defense): replaces the
	# removed recipe book in this slot. Icon: the user-approved
	# brass gear (UI_ART["skill_gear"], bg-removed) in the same
	# 56px icon column as the gallery/settings buttons.
	# 2026-12-04 (user): buttons still too close together and
	# 업그레이드 hugged the left edge — separation 19 -> 24, and
	# the whole block sits 15px further from the edge (12px root
	# margin + 15px wrapper margin = 27px from screen). The margin
	# lives on a MarginContainer wrapper, NOT a spacer child inside
	# the HBox — a spacer child would also get a 24px separation
	# after it and push 업그레이드 to 51px instead of 27px.
	var left_wrap := MarginContainer.new()
	left_wrap.add_theme_constant_override("margin_left", 15)
	top.add_child(left_wrap)
	var left_buttons := HBoxContainer.new()
	left_buttons.add_theme_constant_override("separation", 24)
	left_wrap.add_child(left_buttons)
	var upgrade_button := _make_icon_button(str(UI_ART["skill_gear"]), "업그레이드", _open_skill_tree)
	left_buttons.add_child(upgrade_button)
	var gallery_button := _make_icon_button(str(UI_ART["gallery"]), "타워 도감", _open_gallery)
	left_buttons.add_child(gallery_button)
	# Settings (2026-11-27, gear emblem): the user-supplied bg-removed
	# gear medallion replaces the old plain text button. 2026-12-03
	# (user): the medallion's baked-in "설정" is unreadable at 56px,
	# so the icon-button's own label is shown again, like the other
	# two buttons (the loop that hid it is gone). The baked-in text
	# stays part of the art — at 56px it reads as medallion detail,
	# not as a second label. Same panel as the battle HUD.
	_settings_button = _make_icon_button(str(UI_ART["settings_gear"]), "설정", _on_settings_pressed)
	left_buttons.add_child(_settings_button)
	# Game logo (user-supplied bg-removed art, 2026-11-26): the
	# golden clockwork "태엽과 정령 / 슬라임 홍수 디펜스" logo
	# replaces the old text title — no duplicate title text, and
	# no separate subtitle label (the subtitle is part of the
	# image). Alpha-cropped to its content bbox (702x229, 3.07:1)
	# and shown at 255x83 top-center (polish round 2026-11-26:
	# shrunk ~15% from 300x98): prominent, but clear of the
	# icon buttons (left). The CenterContainer claims the
	# middle space so the logo stays centered.
	var title_center := CenterContainer.new()
	title_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_center)
	var logo := TextureRect.new()
	logo.texture = _load_texture(str(UI_ART["logo"]))
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(249, 83)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo = logo
	title_center.add_child(logo)
	# Right spacer: balances the left button block so the logo stays
	# screen-centered. Width = the three button columns + the two
	# 24px separations between them + the 15px left wrapper margin
	# (2026-12-04); the top HBox's own 16px separations are
	# symmetric on both sides of title_center. (Was +32.0 from when
	# the separation was 16px — it went stale at 19px in Ch.84 and
	# is fixed here.)
	var right_spacer := Control.new()
	var buttons_width: float = upgrade_button.custom_minimum_size.x + gallery_button.custom_minimum_size.x + _settings_button.custom_minimum_size.x + 2.0 * 24.0 + 15.0
	right_spacer.custom_minimum_size = Vector2(buttons_width, 0)
	right_spacer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(right_spacer)

	# Main area: world map (left) + selected-stage preview (right).
	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 16)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(main)
	_build_world_map(main)

	# Selected stage preview panel (right) with the big launch button.
	# 320px wide. REDESIGN 2026-11-26: the art is the stage's
	# CONCEPT art (concept-stageN.webp, bg-stageN.webp fallback),
	# FULL-BLEED across the panel width — cover-fit, center-cropped,
	# no dark bars — with a feather shader softening its edges into
	# the panel. The panel stylebox has 0 content margins so the art
	# touches the panel edges; a 1px MarginContainer around the art
	# keeps the brass border visible at the rounded corners. The info
	# chip (stars + difficulty + waves/entrances/gimmick) sits
	# centered in the panel directly above the name banner, between
	# the art and the banner — the art is fully uncovered (final
	# lobby change 2026-11-26). Below the chip, in a padded inner
	# vbox: stage name, waves + clear status, launch frame —
	# unchanged.
	var preview_panel := PanelContainer.new()
	# 326 wide (was 320): the 2026-12-04 size-up grew the card 10px
	# taller (art 170 -> 180, content ~568 -> ~578) and the width
	# scales by the same ratio to keep the card's proportions
	# (578/568 x 320 = 325.6 -> 326).
	preview_panel.custom_minimum_size = Vector2(326, 0)
	# 2026-12-04 (user): the card must sit at the vertical center
	# of the LOBBY SCREEN — equal space above and below it — not
	# just the center of the main area. Measured 2026-12-04, the
	# panel WAS centered in the main area (18px top / 19px bottom),
	# but on the full screen it sat 45px low (121px above / 31px
	# below): the main area's center is (top bar 83 + root
	# separation 8) / 2 = 45.5px below the screen center. A taller
	# wrapper does NOT fix this — the containers expand to fit a
	# taller child's minimum size instead of overflowing it (the
	# main area grew 605 -> 644, measured). So the panel stays
	# SHRINK_CENTER in the main area and _layout_preview_frame
	# shifts it up onto the screen center afterwards (see
	# _center_preview_panel_on_screen) — the shift is computed
	# from the viewport center and the panel's current height, so
	# it stays correct if the content height changes per stage.
	# The border frame follows the panel rect via
	# _layout_preview_frame, so it moves with it. (History: the
	# 2026-12-03 SHRINK_CENTER change fixed the old bottom-aligned
	# look — the panel's content minimum was ~598px against a 605px
	# main area, so it still spanned the full height until the art
	# minimum dropped 200 -> 130, then 130 -> 170.)
	preview_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_preview_panel = preview_panel
	# Warm brown gradient background (frame fix 2026-11-26,
	# supersedes the navy SURFACE stylebox) + clipping: the
	# launch gears overflow the panel sideways on purpose and
	# the panel cuts them off at its edges (see _apply_preview_
	# frames). The border frame is a root-level sibling, so
	# clipping the panel never touches it; the info chip is a
	# normal child of the preview vbox (final lobby change
	# 2026-11-26), inside the panel's clip.
	preview_panel.clip_contents = true
	preview_panel.add_theme_stylebox_override("panel", _preview_panel_stylebox())
	main.add_child(preview_panel)
	var preview_vbox := VBoxContainer.new()
	preview_vbox.add_theme_constant_override("separation", 0)
	preview_panel.add_child(preview_vbox)
	# Art wrap: full panel width, min 180 tall, expand-fills the
	# panel height. The TextureRect is COVERED (center crop) so the
	# 1920x1280 art fills the area with no letterboxing.
	# (Min 200 -> 130, 2026-12-03: the 200px art minimum made the
	# panel's content minimum ~598px, as tall as the main area, so
	# the panel could not center vertically. 130px kept a panoramic
	# art strip with ~38px equal margins top/bottom at 720p. Min
	# 130 -> 170, 2026-12-03, and 170 -> 180, 2026-12-04: the user
	# said the preview card is still too small — the taller art
	# makes the card ~578px tall. The card is centered on the
	# SCREEN now, not the main area — see the panel note above and
	# _center_preview_panel_on_screen.)
	var art_margin := MarginContainer.new()
	art_margin.add_theme_constant_override("margin_left", 1)
	art_margin.add_theme_constant_override("margin_right", 1)
	art_margin.add_theme_constant_override("margin_top", 1)
	art_margin.add_theme_constant_override("margin_bottom", 0)
	# The margin is the vbox's expanding child (the art itself was
	# before the redesign): it claims the panel's spare height so
	# the art fills the panel and the launch button stays at the
	# bottom. Without EXPAND_FILL the margin only takes its minimum
	# height and the whole lower block floats up.
	art_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_vbox.add_child(art_margin)
	var art_wrap := Control.new()
	art_wrap.custom_minimum_size = Vector2(0, 180)
	art_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_wrap.clip_contents = true
	art_margin.add_child(art_wrap)
	_preview_art = TextureRect.new()
	_preview_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_preview_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Feather shader (polish round 2026-11-26): soft-fades the
	# art's edges into the panel. The info chip is a separate node
	# in the vbox below, so the shader never touches it.
	_preview_art.material = _make_preview_fade_material()
	art_wrap.add_child(_preview_art)
	# Info chip, CENTERED in the panel directly ABOVE the stage
	# name banner (final lobby change 2026-11-26 — it used to be
	# overlaid top-left on the art; the art is fully uncovered
	# now). The chip is a normal child of the preview vbox, in
	# flow between the art and the lower block: the art (EXPAND_
	# FILL) gives up the chip's height, so nothing overlaps and
	# the panel never overflows — the art min height dropped
	# 240 -> 200 to make room (2026-12-03: 200 -> 130, for the
	# vertical centering — see the SHRINK_CENTER note above). The chip is 296 wide (same as the
	# name banner below it, 12px clear of the panel edges on both
	# sides) and centered; its content is centered too (stars +
	# difficulty row centered, info lines centered), and the info
	# label autowraps so the longest gimmick line (stage 6,
	# "봉인된 슬롯 16개 (진화석 2개에 해제)") fits inside 296px
	# instead of overflowing. It ignores the mouse so it never
	# blocks clicks on the panel.
	var chip_margin := MarginContainer.new()
	chip_margin.add_theme_constant_override("margin_left", 0)
	chip_margin.add_theme_constant_override("margin_right", 0)
	chip_margin.add_theme_constant_override("margin_top", 8)
	chip_margin.add_theme_constant_override("margin_bottom", 2)
	chip_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_vbox.add_child(chip_margin)
	_preview_overlay = PanelContainer.new()
	_preview_overlay.add_theme_stylebox_override("panel", _info_chip_stylebox())
	_preview_overlay.custom_minimum_size = Vector2(296, 0)
	_preview_overlay.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_preview_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_margin.add_child(_preview_overlay)
	var chip_vbox := VBoxContainer.new()
	chip_vbox.add_theme_constant_override("separation", 4)
	chip_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_overlay.add_child(chip_vbox)
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	diff_row.alignment = BoxContainer.ALIGNMENT_CENTER
	diff_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_vbox.add_child(diff_row)
	_preview_stars = StarRow.new()
	diff_row.add_child(_preview_stars)
	_preview_diff_label = _make_label()
	_preview_diff_label.add_theme_font_override("font", FONT_KR_BOLD)
	_preview_diff_label.add_theme_font_size_override("font_size", 15)
	_preview_diff_label.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_preview_diff_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_preview_diff_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	diff_row.add_child(_preview_diff_label)
	_preview_overlay_info = _make_label()
	_preview_overlay_info.add_theme_font_size_override("font_size", 14)
	_preview_overlay_info.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	_preview_overlay_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_overlay_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_overlay_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_vbox.add_child(_preview_overlay_info)
	# Below the chip: padded inner vbox — name, waves + status,
	# launch frame, message. Unchanged from before the redesign.
	var lower_margin := MarginContainer.new()
	lower_margin.add_theme_constant_override("margin_left", 12)
	lower_margin.add_theme_constant_override("margin_right", 12)
	lower_margin.add_theme_constant_override("margin_top", 10)
	lower_margin.add_theme_constant_override("margin_bottom", 12)
	preview_vbox.add_child(lower_margin)
	var lower_vbox := VBoxContainer.new()
	lower_vbox.add_theme_constant_override("separation", 10)
	_preview_lower_vbox = lower_vbox
	lower_margin.add_child(lower_vbox)
	_preview_name = _make_label()
	_preview_name.add_theme_font_override("font", FONT_KR_BOLD)
	_preview_name.add_theme_font_size_override("font_size", 24)
	_preview_name.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_preview_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lower_vbox.add_child(_preview_name)
	_preview_info = _make_label()
	_preview_info.add_theme_font_size_override("font_size", 17)
	# Cream on the warm brown gradient (frame fix 2026-11-26):
	# the old cool-grey TEXT_SECONDARY read washed-out on brown.
	_preview_info.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	_preview_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lower_vbox.add_child(_preview_info)
	# Launch button: the v2 golden plaque frame with "출전" rendered
	# by Godot on top (no baked-in text). The frame is 866x288
	# (3.01:1), so at 296px wide it is 98px tall and fills the wrap;
	# the Button itself is a transparent flat button over the whole
	# wrap (empty styleboxes, dark text on the light-gold plaque).
	# FRAME ASSEMBLY 2026-11-26 (frame fix 2026-11-26): when the
	# gear texture loads, the plaque shrinks to 260x86 centered
	# on the wrap and the gears (470x156, see
	# _apply_preview_frames) sit behind it, larger than the panel
	# and half-cropped at its edges; without the gears the plaque
	# stays full-rect as before. The launch wrap gets the
	# DEEPEST press profile (0.88 / 3px / 0.82) — the most physical
	# button in the lobby.
	var launch_wrap := Control.new()
	launch_wrap.custom_minimum_size = Vector2(296, 98)
	# Hover lift + press effect on the wrap (frame + text scale
	# together — hovering only the Button would grow the text
	# without its golden frame). Polish round 2026-11-26.
	_wire_hover(launch_wrap)
	_wire_press(launch_wrap, 0.88, 3.0, 0.82)
	_launch_wrap = launch_wrap
	lower_vbox.add_child(launch_wrap)
	var launch_frame := TextureRect.new()
	launch_frame.texture = _load_texture(str(UI_ART["launch"]))
	launch_frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	launch_frame.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	launch_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	launch_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_launch_frame = launch_frame
	launch_wrap.add_child(launch_frame)
	var launch_button := Button.new()
	launch_button.add_theme_font_override("font", FONT_KR_BOLD)
	launch_button.add_theme_font_size_override("font_size", 26)
	launch_button.add_theme_color_override("font_color", DesignTokens.TEXT_ON_BRASS)
	launch_button.add_theme_color_override("font_hover_color", DesignTokens.TEXT_ON_BRASS)
	launch_button.add_theme_color_override("font_pressed_color", DesignTokens.TEXT_ON_BRASS)
	var empty_sb := StyleBoxEmpty.new()
	launch_button.add_theme_stylebox_override("normal", empty_sb)
	launch_button.add_theme_stylebox_override("hover", empty_sb)
	launch_button.add_theme_stylebox_override("pressed", empty_sb)
	launch_button.add_theme_stylebox_override("focus", empty_sb)
	launch_button.add_theme_stylebox_override("disabled", empty_sb)
	launch_button.text = "출전"
	launch_button.focus_mode = Control.FOCUS_NONE
	launch_button.set_anchors_preset(Control.PRESET_FULL_RECT)
	launch_button.pressed.connect(_on_launch_pressed)
	launch_button.pressed.connect(_on_lobby_button_pressed.bind(launch_wrap))
	# Sink on button_down, spring back on button_up — the press
	# handler IS wired to the launch button (both signals, verified
	# by the probe): the old `pressed`-only bounce never showed
	# anything until release, which is why the press felt unchanged.
	launch_button.button_down.connect(_sink_feedback.bind(launch_wrap))
	launch_button.button_up.connect(_release_feedback.bind(launch_wrap))
	_launch_button = launch_button
	launch_wrap.add_child(launch_button)
	# Locked-stage message IN PLACE of the launch button (bug fix
	# 2026-11-26): when a locked island is clicked, the whole launch
	# control (plaque + gears + 출전) hides and this label shows
	# centered in the same 296x98 slot — the old message label below
	# the wrap collided with the gears' bottom overhang and the
	# frame's lower border. Same slot size, so the panel never
	# shifts; hidden by default (stage 1 is unlocked).
	_locked_message_label = _make_label()
	_locked_message_label.add_theme_font_override("font", FONT_KR_BOLD)
	_locked_message_label.add_theme_font_size_override("font_size", 18)
	_locked_message_label.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_locked_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_locked_message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_locked_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_locked_message_label.custom_minimum_size = Vector2(296, 98)
	_locked_message_label.text = "이전 스테이지를 클리어해야 합니다"
	_locked_message_label.visible = false
	lower_vbox.add_child(_locked_message_label)
	_message_label = _make_label()
	_message_label.add_theme_font_size_override("font_size", 16)
	_message_label.add_theme_color_override("font_color", DesignTokens.WARNING)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lower_vbox.add_child(_message_label)

	# Frame assembly: border + name banner + launch gears, each
	# falling back to the unframed panel when its texture is missing.
	# (Final lobby change 2026-11-26: the info chip no longer
	# leaves the panel for the lobby root — it lives in the preview
	# vbox between the art and the name banner, so there is no
	# root-level layering with the border frame anymore. The border
	# is a root child above the whole panel subtree; the chip sits
	# 12px clear of the panel edges, so the frame's thin gold line
	# never crosses it.)
	_apply_preview_frames(
		_load_texture(str(UI_ART["panel_border"])),
		_load_texture(str(UI_ART["name_banner"])),
		_load_texture(str(UI_ART["launch_gears"])))
	call_deferred("_layout_preview_frame")


## World map: full-bleed on the key-art clockwork background — no
## dark panel box behind the islands. The dotted route + the 10
## stage islands sit directly in this Control.
func _build_world_map(parent: Control) -> void:
	var map_area := Control.new()
	map_area.custom_minimum_size = Vector2(880, 544)
	map_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(map_area)
	# Dotted path behind the islands, through island art centers.
	# Baked ImageTexture (see MapPath): one TextureRect, 1 draw
	# call. The bake is at the map area's real size (MapPath
	# re-bakes on resize, Ch.90), so STRETCH_SCALE is 1:1 — the
	# dots stay glued to the island centers on every screen size.
	_map_path = MapPath.new()
	_map_path.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_path.stretch_mode = TextureRect.STRETCH_SCALE
	_map_path.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_path.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_area.add_child(_map_path)
	var centers := PackedVector2Array()
	for s in data.stages:
		var sid: String = str(s.get("id", ""))
		var pos: Vector2 = ISLAND_POS.get(sid, Vector2.ZERO)
		centers.append(pos + ISLAND_CENTER_OFFSET)
		_build_stage_card(s, map_area, pos)
	_map_path.set_points(centers)


## One stage island on the world map: the transparent island
## miniature at its equal-visual-area display size (see
## island_display_size), with the name as a small banner OVERLAID
## on the art's lower part and a compact state badge hanging just
## below it (gold 클리어 banner / 출전 가능 / 잠김 with a drawn
## padlock) — both narrower than the island art, so nothing reads
## as a UI row. Positioned absolutely at `pos` inside the map area.
## The panel behind the art draws NOTHING — the island texture IS
## the island, floating on the gear background with only a soft
## elliptical ground shadow; selection is the dreamy blue aura
## behind the art plus 3 floating orbs above it (see
## _selection_glow_texture). The whole island
## carries a small deterministic rotation (ISLAND_ANGLES, pivot at
## panel center). All inner children ignore the mouse so clicks
## reach the panel's gui_input (click-to-select).
func _build_stage_card(s: Dictionary, parent: Control, pos: Vector2) -> void:
	var sid: String = str(s.get("id", ""))
	var n: int = _gs.stage_number(sid)
	var panel := PanelContainer.new()
	panel.position = pos
	panel.size = ISLAND_SIZE
	panel.pivot_offset = ISLAND_SIZE * 0.5
	panel.rotation = deg_to_rad(float(ISLAND_ANGLES[n]))
	panel.add_theme_stylebox_override("panel", _island_stylebox(Color(0, 0, 0, 0), DesignTokens.OUTLINE, 0))
	var inner := Control.new()
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(inner)
	# Soft elliptical ground shadow behind the art (black-square fix
	# 2026-11-26 — see _island_stylebox): a dark radial ellipse a
	# little wider than the art, centered under it and offset down,
	# so the island floats on the gear background with no rectangle
	# behind it. Sizing needs the art's display size, so it is
	# placed after the art below (shadow node created here, sized
	# there — it stays index 0, behind the art).
	var shadow := TextureRect.new()
	shadow.name = "IslandShadow"
	shadow.texture = _island_shadow_texture()
	shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shadow.stretch_mode = TextureRect.STRETCH_SCALE
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(shadow)
	# Selection aura behind the art (blue, 2026-11-26 — see
	# _selection_glow_texture): slightly larger than the node
	# (270x200 over 230x166), centered, visible only when selected.
	# The pulse scales it about its center (pivot set here).
	var glow := TextureRect.new()
	glow.name = "SelectGlow"
	glow.texture = _selection_glow_texture()
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.position = (ISLAND_SIZE - AURA_SIZE) * 0.5
	glow.size = AURA_SIZE
	glow.pivot_offset = AURA_SIZE * 0.5
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.visible = false
	inner.add_child(glow)
	# Art at its equal-area display size, centered in the 148px
	# art zone at the top of the node.
	var tex: Texture2D = _load_texture(ISLAND_ART_FMT % n)
	var aspect: float = 1.6
	if tex != null and tex.get_height() > 0:
		aspect = float(tex.get_width()) / float(tex.get_height())
	var disp: Vector2 = island_display_size(aspect, n)
	var art := IslandArt.new()
	art.texture = tex
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.position = Vector2((ISLAND_SIZE.x - disp.x) * 0.5, (ISLAND_ART_ZONE_H - disp.y) * 0.5)
	art.size = disp
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(art)
	# Size the ground shadow to this art: a little wider than the
	# art, a flat ellipse under it (see _island_stylebox).
	var sh_size := Vector2(disp.x + 20.0, disp.y * 0.38 + 10.0)
	shadow.position = Vector2(art.position.x + disp.x * 0.5 - sh_size.x * 0.5, art.position.y + disp.y - 6.0 - sh_size.y * 0.5)
	shadow.size = sh_size
	# Floating orbs above the island (blue aura, 2026-11-26): 3
	# small glowing dots, IN FRONT of the art (unlike the aura
	# behind it), visible only when selected — like the reference's
	# orbs floating in the sky above the island.
	var dots: Array = []
	for def in AURA_DOT_DEFS:
		var center: Vector2 = def[0]
		var dia: float = float(def[1])
		var dot := TextureRect.new()
		dot.name = "AuraOrb"
		dot.texture = _glow_dot_texture(def[2])
		dot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		dot.stretch_mode = TextureRect.STRETCH_SCALE
		dot.position = center - Vector2(dia, dia) * 0.5
		dot.size = Vector2(dia, dia)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.visible = false
		inner.add_child(dot)
		dots.append(dot)
	_card_dots[sid] = dots
	var art_bottom: float = art.position.y + disp.y
	# Name banner overlaid on the art's lower part: no wider than
	# the art (capped at 170px), dark translucent with a brass edge.
	var banner_w: float = minf(disp.x, 170.0)
	var banner := PanelContainer.new()
	banner.add_theme_stylebox_override("panel", _name_banner_stylebox())
	banner.position = Vector2((ISLAND_SIZE.x - banner_w) * 0.5, art_bottom - 28.0)
	banner.size = Vector2(banner_w, 24.0)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(banner)
	var name_l: Label = _make_label()
	name_l.add_theme_font_override("font", FONT_KR_BOLD)
	name_l.add_theme_font_size_override("font_size", 13)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_l.clip_text = true
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_l.text = "%d. %s" % [n, str(s.get("name", sid))]
	banner.add_child(name_l)
	# Compact state badge hanging just below the banner (its top
	# overlaps the art's bottom edge by 2px).
	var badge := LockBadge.new()
	badge.add_theme_stylebox_override("panel", _badge_stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE))
	badge.position = Vector2((ISLAND_SIZE.x - 104.0) * 0.5, art_bottom - 2.0)
	badge.size = Vector2(104.0, 20.0)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(badge)
	var state_l: Label = _make_label()
	state_l.add_theme_font_override("font", FONT_KR_BOLD)
	state_l.add_theme_font_size_override("font_size", 12)
	state_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	state_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	state_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(state_l)
	# Earned stars (2026-12-03, Ch.59): a compact 3-star row right
	# of the state badge, vertically centered on it. Below the badge
	# does not fit — tall island art (stage 3, aspect 1.09) leaves
	# only ~2px under the badge inside the 166px island node.
	# Gold = best record (0 = all dim, never earned). The value is
	# refreshed in _refresh_island_states from GameState.
	var stars_row := StarRow.new(3, 6.5, 15.0)
	stars_row.position = Vector2((ISLAND_SIZE.x - 104.0) * 0.5 + 104.0 + 4.0, art_bottom - 2.0 + 2.5)
	stars_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(stars_row)
	_card_stars[sid] = stars_row
	panel.gui_input.connect(_on_row_gui_input.bind(sid))
	# Hover lift before selection (polish round 2026-11-26): a
	# touch smaller than buttons (1.04) — the islands are already
	# large. All inner children ignore the mouse, so hover/click
	# reach the panel itself.
	_wire_hover(panel, 1.04)
	parent.add_child(panel)
	_card_panels[sid] = panel
	_card_art[sid] = art
	_card_glow[sid] = glow
	_card_shadow[sid] = shadow
	_card_name_labels[sid] = name_l
	_card_state_labels[sid] = state_l
	_card_badge_panels[sid] = badge
	# Islands get the same strong press as the buttons (sink on
	# press, spring on release — see _on_row_gui_input), a touch
	# shallower than the launch button.
	_wire_press(panel, 0.94, 2.0, 0.90)


## Dark translucent banner behind an overlaid island name: the
## name sits ON the art (like the reference), so the banner needs
## its own readable background.
func _name_banner_stylebox() -> StyleBoxFlat:
	var sb: StyleBoxFlat = DesignTokens.stylebox(Color(0.07, 0.08, 0.11, 0.82), DesignTokens.BRASS, 1, 6)
	sb.content_margin_left = 6.0
	sb.content_margin_right = 6.0
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	return sb


## Dark translucent chip behind the preview-panel info overlay: the
## chip sits on the warm brown panel gradient between the art and
## the name banner (final lobby change 2026-11-26 — it used to sit
## ON the battlefield art), so the stars + text need their own
## readable background (same fill as the name banner, roomier
## padding for two text rows).
func _info_chip_stylebox() -> StyleBoxFlat:
	var sb: StyleBoxFlat = DesignTokens.stylebox(Color(0.07, 0.08, 0.11, 0.82), DesignTokens.BRASS, 1, 8)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


func _stage_state_text(sid: String, n: int) -> String:
	if not _gs.is_stage_unlocked(n):
		return "잠김" # No emoji: the 🔒 glyph renders as a missing-glyph
		# circle in NotoSansKR — the lock is drawn by LockBadge instead.
	if _gs.cleared_stages.has(sid):
		return "✓ 클리어"
	return "출전 가능"


func _refresh_stage_rows() -> void:
	_refresh_island_states()
	_refresh_preview()


func _refresh_island_states() -> void:
	for s in data.stages:
		var sid: String = str(s.get("id", ""))
		var n: int = _gs.stage_number(sid)
		var panel: PanelContainer = _card_panels.get(sid)
		var state_l: Label = _card_state_labels.get(sid)
		var name_l: Label = _card_name_labels.get(sid)
		var art: TextureRect = _card_art.get(sid)
		var badge: PanelContainer = _card_badge_panels.get(sid)
		if panel == null or state_l == null or name_l == null:
			continue
		var unlocked: bool = _gs.is_stage_unlocked(n)
		state_l.text = _stage_state_text(sid, n)
		# Earned stars (Ch.59): best record from GameState (0 when
		# never recorded — all three stars dim).
		var stars_row: StarRow = _card_stars.get(sid)
		if stars_row != null and _gs.has_method("stage_stars_for"):
			stars_row.stars = int(_gs.call("stage_stars_for", sid))
		var lb: LockBadge = badge as LockBadge
		if lb != null:
			lb.show_lock = not unlocked
		if not unlocked:
			# Locked: dimmed art, greyed name, dark lock badge, chain.
			state_l.add_theme_color_override("font_color", DesignTokens.TEXT_DISABLED)
			name_l.add_theme_color_override("font_color", DesignTokens.TEXT_DISABLED)
			if badge != null:
				badge.add_theme_stylebox_override("panel", _badge_stylebox(DesignTokens.DISABLED_BG, DesignTokens.OUTLINE))
			if art != null:
				# Locked: light dim (LOCKED_DIM 0.70, was 0.62) so
				# the terrain art still reads — the old 0.35 turned
				# stages 2/3/4/7 into near-black blobs. The dark
				# lock badge + chain on top still mark it locked.
				art.modulate = LOCKED_DIM
				if art is IslandArt:
					(art as IslandArt).locked = true
		elif _gs.cleared_stages.has(sid):
			# Cleared: gold 클리어 banner, green check.
			state_l.add_theme_color_override("font_color", DesignTokens.TEXT_ON_BRASS)
			name_l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
			if badge != null:
				badge.add_theme_stylebox_override("panel", _badge_stylebox(DesignTokens.BRASS, DesignTokens.BRASS_LIGHT))
			if art != null:
				art.modulate = Color.WHITE
				if art is IslandArt:
					(art as IslandArt).locked = false
		else:
			state_l.add_theme_color_override("font_color", DesignTokens.ETHER)
			name_l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
			if badge != null:
				badge.add_theme_stylebox_override("panel", _badge_stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE))
			if art != null:
				art.modulate = Color.WHITE
				if art is IslandArt:
					(art as IslandArt).locked = false
		# Selection highlight: the soft blue aura behind the art
		# plus its floating orbs (2026-11-26 — see
		# _selection_glow_texture) — no rectangular frame. The
		# panel stylebox never changes on selection, so a state
		# change can never resize an island.
		var glow: TextureRect = _card_glow.get(sid)
		if glow != null:
			glow.visible = (sid == _selected_stage)
		var dots: Array = _card_dots.get(sid, [])
		for d in dots:
			var dot: TextureRect = d as TextureRect
			if dot != null:
				dot.visible = (sid == _selected_stage)


func _refresh_preview() -> void:
	if _preview_art == null:
		return
	var s: Dictionary = data.stage(_selected_stage)
	if s.is_empty():
		return
	var n: int = _gs.stage_number(_selected_stage)
	# Concept art first, then the battlefield art, then the old
	# preview art (see _resolve_preview_art_path — never a missing
	# texture). The feather shader on _preview_art softens the
	# edges; the locked dim below is the art's modulate, which the
	# crossfade's self_modulate does not disturb.
	_preview_art.texture = _load_texture(_resolve_preview_art_path(n))
	if not _gs.is_stage_unlocked(n):
		# Same light locked dim as the map islands (see above).
		_preview_art.modulate = LOCKED_DIM
	else:
		_preview_art.modulate = Color.WHITE
	_preview_name.text = "%d. %s" % [n, str(s.get("name", _selected_stage))]
	# Mob count (2026-12-03, user): the preview shows how many mobs
	# come out, not the wave count — the game is flood (no waves).
	# Flood target: 800 + 200*(n-1) — S1 800, S2 1000, S3 1200, ...
	# S10 2600 (see battle.gd _flood_target_total). The waves.json
	# non-boss sums equal these targets for S2-S10; S1's defs hold
	# 185 and the flood cycles them up to 800, so the formula is
	# the count that actually comes out on every stage. Ch.87
	# (2026-12-04, user): +300 mobs on every stage (base 500 -> 800).
	var _mobs_text: String = "%d개체" % (800 + 200 * maxi(0, n - 1))
	_preview_info.text = "%s · %s" % [_mobs_text, _stage_state_text(_selected_stage, n)]
	# Info chip centered above the name banner (final lobby change
	# 2026-11-26): drawn stars + difficulty label, then mob count /
	# entrances / gimmick. Entrance count comes from the stage's
	# own paths in data/stages.json (1/3/2/6/3/5/2/3/4/4 — S3 is 2
	# after the Round 55 rebuild, not 3 as the Ch.49 maps had it);
	# the gimmick line from its modifiers (see stage_gimmick_text).
	# The chip IS in a container now (preview vbox, 296 wide), so
	# its size is automatic — no manual re-measure here; the info
	# label autowraps if a gimmick line ever outgrows the chip.
	if _preview_stars != null and _preview_diff_label != null and _preview_overlay_info != null:
		var diff: Array = STAGE_DIFFICULTY.get(n, [1, "보통"])
		_preview_stars.stars = int(diff[0])
		_preview_diff_label.text = str(diff[1])
		var paths: Array = s.get("paths", [])
		var entrances: int = maxi(1, paths.size())
		_preview_overlay_info.text = "%s · 입구 %d개\n%s" % [_mobs_text, entrances, stage_gimmick_text(s)]


# ---------------------------------------------------------------- stage select / launch

func _on_row_gui_input(event: InputEvent, sid: String) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var panel: Control = _card_panels.get(sid, null) as Control
			if mb.pressed:
				# Sink on press (strong press, 2026-11-26), then
				# select. The press feedback runs even for a locked
				# stage — the click happened.
				_sink_feedback(panel)
				_select_stage(sid)
			else:
				# Spring back + click sound on release.
				_press_feedback(panel)


## Locked launch state (bug fix 2026-11-26): a locked click swaps
## the LAUNCH area — the whole launch control (plaque + gears +
## 출전 button) hides and the locked message shows centered in its
## 296x98 slot; an unlocked select restores the button. Safe to
## call before the nodes exist (build order).
func _set_locked_launch(locked: bool) -> void:
	if _launch_wrap != null:
		_launch_wrap.visible = not locked
	if _locked_message_label != null:
		_locked_message_label.visible = locked


## Stage select (2026-12-03, user): a locked click SELECTS the
## stage — the preview panel shows its (dimmed) art, name, mob
## count and "잠김" state — but the launch stays disabled: the launch
## control hides and the locked message shows in its slot
## (see _set_locked_launch). Launch itself is still guarded in
## _on_launch_pressed and GameState.launch_stage, so a locked
## stage can be previewed but never entered.
func _select_stage(sid: String) -> void:
	var n: int = _gs.stage_number(sid)
	var locked: bool = not _gs.is_stage_unlocked(n)
	# The launch area swaps for a locked stage (button hidden,
	# locked message shown); an unlocked select restores it.
	# The old message below the wrap is cleared so the text
	# never appears twice.
	_set_locked_launch(locked)
	_selected_stage = sid
	# Island glow/badges update immediately (selection feedback);
	# the preview panel crossfades to the new stage ("스르륵") —
	# it must NOT swap instantly (see _crossfade_preview).
	# _refresh_preview already dims locked art (LOCKED_DIM) and
	# shows "잠김", so a locked preview reads as locked.
	_refresh_island_states()
	_crossfade_preview(_refresh_preview)
	_show_message("")


func _on_launch_pressed() -> void:
	# A launch already in flight ignores further presses (the
	# loading overlay covers the button once it shows, but this
	# guard also makes a re-entrant / double press a no-op BEFORE
	# launch_stage runs — bug 2 fix, 2026-11-26).
	if _load_state == 1:
		return
	var sid: String = _selected_stage
	var n: int = _gs.stage_number(sid)
	if not _gs.is_stage_unlocked(n):
		_show_message("이전 스테이지를 클리어해야 합니다")
		return
	# NOTE (2026-11-30, Steam): stage attempts are unlimited now —
	# the old Soul Bead gate ("영혼구슬이 부족합니다") is gone.
	# launch_stage still checks unlock + built state.
	if _gs.launch_stage(sid):
		_start_battle_load()
	else:
		_show_message("출전할 수 없습니다")


# ---------------------------------------------------------------- battle loading screen (bug 2)

## Spinning loading indicator (bug 2, 2026-11-26): a gold ring with
## a fading tail, drawn once and cached — rotating the TextureRect
## in _poll_battle_load makes the head sweep around. Same
## generate-once pattern as the selection glow / island shadow.
static var _spinner_texture: Texture2D = null


static func _loading_spinner_texture() -> Texture2D:
	if _spinner_texture != null:
		return _spinner_texture
	var size := 96
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c: float = size * 0.5
	var gold := Color(0.98, 0.83, 0.45)
	for y in range(size):
		for x in range(size):
			var d: Vector2 = Vector2(float(x) - c, float(y) - c)
			var r: float = d.length()
			if r < 30.0 or r > 44.0:
				continue
			# Arc head at angle 0 (pointing right), fading tail over
			# 270 degrees: alpha 1.0 at the head, ~0.08 at the tail.
			var ang: float = fposmod(rad_to_deg(atan2(d.y, d.x)), 360.0)
			var a: float = 0.08 if ang > 270.0 else 1.0 - (ang / 270.0) * 0.92
			img.set_pixel(x, y, Color(gold.r, gold.g, gold.b, a))
	_spinner_texture = ImageTexture.create_from_image(img)
	return _spinner_texture


## Full-screen loading overlay (bug 2): dim + spinning indicator +
## "전장에 입장하는 중..." + progress bar + status line. Built once
## in _ready (last root child, so topmost — above the recipe /
## gallery / ad overlays), hidden until a launch starts. It is a
## full-rect Control with the default STOP filter, so it also blocks
## input to the lobby behind it while loading (no double launch).
func _build_loading_overlay() -> void:
	_loading_overlay = Control.new()
	_loading_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_overlay.visible = false
	add_child(_loading_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_overlay.add_child(center)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(vbox)
	_loading_spinner = TextureRect.new()
	_loading_spinner.texture = _loading_spinner_texture()
	_loading_spinner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_loading_spinner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_loading_spinner.custom_minimum_size = Vector2(96, 96)
	_loading_spinner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_loading_spinner.pivot_offset = Vector2(48, 48)
	_loading_spinner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_loading_spinner)
	_loading_title = _make_label()
	_loading_title.add_theme_font_override("font", FONT_KR_BOLD)
	_loading_title.add_theme_font_size_override("font_size", 26)
	_loading_title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_loading_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_title.text = "전장에 입장하는 중..."
	vbox.add_child(_loading_title)
	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(420, 18)
	_loading_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_loading_bar.min_value = 0.0
	_loading_bar.max_value = 1.0
	_loading_bar.value = 0.0
	_loading_bar.show_percentage = false
	_loading_bar.add_theme_stylebox_override("background", DesignTokens.stylebox(Color(0.10, 0.12, 0.17), DesignTokens.OUTLINE, 1, 9))
	_loading_bar.add_theme_stylebox_override("fill", DesignTokens.stylebox(DesignTokens.BRASS, DesignTokens.BRASS_LIGHT, 0, 9))
	vbox.add_child(_loading_bar)
	_loading_pct_label = _make_label()
	_loading_pct_label.add_theme_font_size_override("font_size", 15)
	_loading_pct_label.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_loading_pct_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_pct_label.text = "전장을 불러오는 중입니다"
	vbox.add_child(_loading_pct_label)


## Start the async battle load (bug 2): show the loading screen
## FIRST, let it actually render (two frames), then request the
## battle scene on a background thread. The two-frame wait matters
## on the single-threaded web build, where the threaded request can
## still block the main thread — the loading screen must already be
## on screen when the heavy work begins, or the user sees the same
## frozen lobby as before. Progress + the scene switch live in
## _poll_battle_load (called from _process while _load_state == 1).
## Fire-and-forget: called from _on_launch_pressed without await;
## the _load_state guard makes a double press a no-op.
func _start_battle_load() -> void:
	if _load_state == 1:
		return
	_load_state = 1
	_loading_overlay.visible = true
	_update_loading_progress(0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	if _load_state != 1:
		return
	var err: Error = ResourceLoader.load_threaded_request(BATTLE_SCENE_PATH)
	if err != OK:
		_load_state = 0
		_loading_overlay.visible = false
		_show_message("전장 입장 중 문제가 발생했습니다. 다시 시도해 주세요")
		push_error("Lobby: load_threaded_request failed: %s" % str(err))


## Poll the threaded battle load every frame while loading (bug 2):
## spin the indicator, update the progress bar / status line, and
## switch scenes the moment the load finishes. On a threaded build
## the load runs on a background thread and the bar moves; on the
## single-threaded web build the progress may jump 0 -> 1, but the
## loading screen is already visible, so the user still gets
## instant feedback instead of a frozen lobby.
func _poll_battle_load(delta: float) -> void:
	if _loading_spinner != null:
		_loading_spinner.rotation += delta * 4.5
	var prog: Array = [0.0]
	var st: int = ResourceLoader.load_threaded_get_status(BATTLE_SCENE_PATH, prog)
	_update_loading_progress(clampf(float(prog[0]), 0.0, 1.0))
	if st == ResourceLoader.THREAD_LOAD_LOADED:
		var packed: PackedScene = ResourceLoader.load_threaded_get(BATTLE_SCENE_PATH)
		if packed == null:
			_load_state = 0
			_loading_overlay.visible = false
			_show_message("전장 입장 중 문제가 발생했습니다. 다시 시도해 주세요")
			push_error("Lobby: threaded load returned a null battle scene")
			return
		_load_state = 0
		get_tree().change_scene_to_packed(packed)
	elif st == ResourceLoader.THREAD_LOAD_FAILED:
		_load_state = 0
		_loading_overlay.visible = false
		_show_message("전장 입장 중 문제가 발생했습니다. 다시 시도해 주세요")
		push_error("Lobby: threaded load of the battle scene failed")


func _update_loading_progress(p: float) -> void:
	if _loading_bar != null:
		_loading_bar.value = p
	if _loading_pct_label != null:
		if p >= 1.0:
			_loading_pct_label.text = "전장 준비 완료!"
		elif p > 0.0:
			_loading_pct_label.text = "전장을 불러오는 중입니다... %d%%" % int(p * 100.0)
		else:
			_loading_pct_label.text = "전장을 불러오는 중입니다"

## Dark-plaque button (gallery + skill tree 닫기 since the
## 2026-11-26 scrollbar fix round — both overlays match their
## references now): a dark warm plaque with a 1px BRASS border
## and BRASS_LIGHT text. Built on _make_button (keeps the click
## sound + press effects) with all styleboxes overridden.
func _make_dark_plaque_button(text: String) -> Button:
	var b: Button = _make_button(text)
	b.add_theme_font_override("font", FONT_KR_BOLD)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	b.add_theme_color_override("font_hover_color", DesignTokens.BRASS_LIGHT)
	b.add_theme_color_override("font_pressed_color", DesignTokens.BRASS_LIGHT)
	b.add_theme_stylebox_override("normal", DesignTokens.stylebox(Color(0.13, 0.11, 0.09), DesignTokens.BRASS, 1, 6))
	b.add_theme_stylebox_override("hover", DesignTokens.stylebox(Color(0.19, 0.16, 0.12), DesignTokens.BRASS, 1, 6))
	b.add_theme_stylebox_override("pressed", DesignTokens.stylebox(Color(0.09, 0.08, 0.06), DesignTokens.BRASS, 1, 6))
	b.add_theme_stylebox_override("disabled", DesignTokens.stylebox(Color(0.10, 0.09, 0.08), DesignTokens.BRASS_DARK, 1, 6))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b



# ---------------------------------------------------------------- skill tree overlay

## Skill tree overlay (2026-12-02, Lucky Defense final — 5 tiers
## only; replaces the removed recipe book). FULLSCREEN (2026-12-03,
## user: "업그레이드창을 팝업창보다는 전체화면으로 봤으면 좋겠는데"):
## the old 1220x672 centered popup is gone — the overlay fills the
## whole screen (same dark warm double-gold-border panel as the
## gallery, 64px gear corner ornaments on the screen corners),
## header "업그레이드" in ETHER cyan and a DARK plaque
## "로비로 돌아가기" with gold trim at top-right (closes back to
## the lobby). Two rule lines under the header, then the
## SkillTreeView mind-map in a plain host Control that takes all
## remaining height — icon nodes (64px design), hover tooltips,
## right-click-drag panning (the old "whole tree fits one screen,
## NO scrolling" rule is superseded: min zoom 0.70 + pan) — and an
## info line at the bottom showing the hovered/clicked tower.
## Actions (2026-12-02, worker A): the selected node shows a
## detail line + a 해금 button (1 evolution stone, prereq-gated)
## or 3 upgrade buttons (gold only) below the info line, and the
## header shows the gold / evolution-stone balances.
## Game-over -> 업그레이드 (2026-12-02): battle sets
## GameState.open_upgrade_on_lobby and the lobby opens this same
## fullscreen window on load — no separate path needed.


func _build_skill_overlay() -> void:
	_skill_overlay = Control.new()
	_skill_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_skill_overlay.visible = false
	add_child(_skill_overlay)
	_skill_overlay.visibility_changed.connect(_on_skill_visibility_changed)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_skill_overlay.add_child(dim)
	# Fullscreen wrap (2026-12-03): the panel fills the whole
	# screen with a 10px margin — no CenterContainer, no fixed
	# size. The four gear ornaments straddle the screen corners
	# (clip is off by default, so the overhang draws outside).
	var wrap := MarginContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_theme_constant_override("margin_left", 10)
	wrap.add_theme_constant_override("margin_right", 10)
	wrap.add_theme_constant_override("margin_top", 10)
	wrap.add_theme_constant_override("margin_bottom", 10)
	_skill_overlay.add_child(wrap)
	# Outer border: 2px BRASS.
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(GALLERY_PANEL_BG, DesignTokens.BRASS, 2, 12))
	wrap.add_child(panel)
	# Inner border: 1px BRASS, 8px inside the outer one.
	var inner_margin := MarginContainer.new()
	inner_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner_margin.add_theme_constant_override("margin_left", 8)
	inner_margin.add_theme_constant_override("margin_right", 8)
	inner_margin.add_theme_constant_override("margin_top", 8)
	inner_margin.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(inner_margin)
	var inner := PanelContainer.new()
	inner.add_theme_stylebox_override("panel", DesignTokens.stylebox(GALLERY_PANEL_BG, DesignTokens.BRASS, 1, 8))
	inner_margin.add_child(inner)
	var content_margin := MarginContainer.new()
	content_margin.add_theme_constant_override("margin_left", 14)
	content_margin.add_theme_constant_override("margin_right", 14)
	content_margin.add_theme_constant_override("margin_top", 10)
	content_margin.add_theme_constant_override("margin_bottom", 12)
	inner.add_child(content_margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	content_margin.add_child(vbox)
	# Header sits 60px in from each side so the corner gears
	# (which cover the panel's top corners) never cover the title's
	# first glyph or the 닫기 button — same indent as the gallery.
	var head_margin := MarginContainer.new()
	head_margin.add_theme_constant_override("margin_left", int(GALLERY_HEADER_INDENT))
	head_margin.add_theme_constant_override("margin_right", int(GALLERY_HEADER_INDENT))
	vbox.add_child(head_margin)
	var head_box := VBoxContainer.new()
	head_box.add_theme_constant_override("separation", 6)
	head_margin.add_child(head_box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	head_box.add_child(header)
	var title_l: Label = _make_label()
	title_l.add_theme_font_override("font", FONT_KR_BOLD)
	title_l.add_theme_font_size_override("font_size", 24)
	title_l.add_theme_color_override("font_color", DesignTokens.ETHER)
	title_l.text = "업그레이드"
	title_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(title_l)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close_btn: Button = _make_dark_plaque_button("로비로 돌아가기")
	_skill_close_button = close_btn
	close_btn.pressed.connect(_close_skill_tree)
	# Skill reset (2026-12-03, user): in the header, directly left
	# of "로비로 돌아가기" so it is visible without scrolling —
	# red-tinted text marks it as the destructive action. Disabled
	# (see _refresh_skill_panel) while there is nothing to reset.
	_skill_reset_button = _make_dark_plaque_button("스킬 초기화")
	_skill_reset_button.add_theme_color_override("font_color", Color(1.0, 0.62, 0.55))
	_skill_reset_button.add_theme_color_override("font_hover_color", Color(1.0, 0.62, 0.55))
	_skill_reset_button.add_theme_color_override("font_pressed_color", Color(1.0, 0.62, 0.55))
	_skill_reset_button.tooltip_text = "모든 스킬을 초기화하고 쓴 금화와 진화석을 돌려받습니다"
	_skill_reset_button.pressed.connect(_on_skill_reset_pressed)
	header.add_child(_skill_reset_button)
	header.add_child(close_btn)
	for rule in [SkillTreeData.RULE_LINE_1, SkillTreeData.RULE_LINE_2]:
		var rl: Label = _make_label()
		rl.add_theme_font_size_override("font_size", 14)
		rl.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
		rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rl.text = rule
		head_box.add_child(rl)
	# Currency row (2026-12-02, worker A): gold + evolution stones
	# from GameState, refreshed every time the panel opens or an
	# action is taken.
	var currency_row := HBoxContainer.new()
	currency_row.add_theme_constant_override("separation", 24)
	head_box.add_child(currency_row)
	_skill_gold_label = _make_label()
	_skill_gold_label.add_theme_font_override("font", FONT_KR_BOLD)
	_skill_gold_label.add_theme_font_size_override("font_size", 16)
	_skill_gold_label.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_skill_gold_label.text = "금화: 0"
	currency_row.add_child(_skill_gold_label)
	_skill_stones_label = _make_label()
	_skill_stones_label.add_theme_font_override("font", FONT_KR_BOLD)
	_skill_stones_label.add_theme_font_size_override("font_size", 16)
	_skill_stones_label.add_theme_color_override("font_color", DesignTokens.ETHER)
	_skill_stones_label.text = "진화석: 0"
	currency_row.add_child(_skill_stones_label)
	var currency_hint: Label = _make_label()
	currency_hint.add_theme_font_size_override("font_size", 13)
	currency_hint.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	currency_hint.text = "금화는 처치 보상, 진화석은 스테이지 첫 클리어 시 1개 (스테이지당 1회성)"
	currency_row.add_child(currency_hint)
	# Hint row (2026-12-03): how to pan + where the detail lives,
	# and a re-center button for the panned map.
	var skill_hint_row := HBoxContainer.new()
	skill_hint_row.add_theme_constant_override("separation", 12)
	head_box.add_child(skill_hint_row)
	var skill_hint: Label = _make_label()
	skill_hint.add_theme_font_size_override("font_size", 13)
	skill_hint.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	skill_hint.text = "우클릭 드래그: 맵 이동 · 노드에 마우스를 올리면 상세 정보(비용·효과·해금 조건)가 표시됩니다 · 유저 위쪽: 패시브 스킬(몹 출현·생명력 강화)"
	skill_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_hint_row.add_child(skill_hint)
	var recenter_btn: Button = _make_button("맵 중앙으로")
	recenter_btn.pressed.connect(func() -> void:
		if _skill_view != null:
			_skill_view.reset_view()
	)
	skill_hint_row.add_child(recenter_btn)
	# Tree host (2026-12-03, fullscreen): a plain Control, not a
	# ScrollContainer — the view anchors full-rect to the host,
	# zooms to min 0.85 and pans with right-click-drag when the
	# 1800x600 grid is larger than the host.
	var tree_host := Control.new()
	tree_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(tree_host)
	_skill_view = SkillTreeView.new()
	_skill_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	tree_host.add_child(_skill_view)
	_skill_view.node_hovered.connect(_on_skill_node_hover)
	_skill_view.node_chosen.connect(_on_skill_node_chosen)
	_skill_info_label = _make_label()
	_skill_info_label.add_theme_font_size_override("font_size", 15)
	_skill_info_label.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	_skill_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_skill_info_label.text = "타워 노드를 클릭하면 해금/업그레이드를 할 수 있습니다."
	vbox.add_child(_skill_info_label)
	# Detail + actions for the selected node (2026-12-02, worker A).
	_skill_detail_label = _make_label()
	_skill_detail_label.add_theme_font_size_override("font_size", 14)
	_skill_detail_label.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_skill_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_skill_detail_label.text = ""
	vbox.add_child(_skill_detail_label)
	_skill_action_row = HBoxContainer.new()
	_skill_action_row.add_theme_constant_override("separation", 10)
	vbox.add_child(_skill_action_row)
	_skill_unlock_button = _make_button("해금하기 (진화석 1개)", true)
	_skill_unlock_button.pressed.connect(_on_skill_unlock_pressed)
	_skill_action_row.add_child(_skill_unlock_button)
	_skill_upgrade_buttons = {}
	for track in SkillTreeData.TRACKS:
		var ub: Button = _make_button("")
		ub.pressed.connect(_on_skill_upgrade_pressed.bind(track))
		_skill_action_row.add_child(ub)
		_skill_upgrade_buttons[track] = ub
	# Gear corner ornaments (same asset, size, overhang and
	# rotations as the gallery — mouse-transparent, above the panel).
	# Fullscreen (2026-12-03): anchored to the SCREEN corners, not
	# a fixed-size panel — parented to the overlay itself (NOT the
	# MarginContainer wrap, which would stretch them full-rect).
	# Each entry: [anchor_left, anchor_top, anchor_right,
	# anchor_bottom, rotation] — offsets straddle the corner by the
	# overhang on both axes.
	var gear_tex: Texture2D = _load_texture(GALLERY_GEAR_PATH)
	if gear_tex != null:
		var corners: Array = [
			[0.0, 0.0, 0.0, 0.0, 0.0],
			[1.0, 0.0, 1.0, 0.0, PI * 0.5],
			[0.0, 1.0, 0.0, 1.0, PI * 1.5],
			[1.0, 1.0, 1.0, 1.0, PI],
		]
		for c in corners:
			var g := TextureRect.new()
			g.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			g.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			g.texture = gear_tex
			g.anchor_left = float(c[0])
			g.anchor_top = float(c[1])
			g.anchor_right = float(c[2])
			g.anchor_bottom = float(c[3])
			g.offset_left = -GALLERY_GEAR_OVERHANG if float(c[0]) < 0.5 else -GALLERY_GEAR_SIZE + GALLERY_GEAR_OVERHANG
			g.offset_right = -GALLERY_GEAR_OVERHANG + GALLERY_GEAR_SIZE if float(c[0]) < 0.5 else GALLERY_GEAR_OVERHANG
			g.offset_top = -GALLERY_GEAR_OVERHANG if float(c[1]) < 0.5 else -GALLERY_GEAR_SIZE + GALLERY_GEAR_OVERHANG
			g.offset_bottom = -GALLERY_GEAR_OVERHANG + GALLERY_GEAR_SIZE if float(c[1]) < 0.5 else GALLERY_GEAR_OVERHANG
			g.pivot_offset = Vector2(GALLERY_GEAR_SIZE * 0.5, GALLERY_GEAR_SIZE * 0.5)
			g.rotation = float(c[4])
			g.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_skill_overlay.add_child(g)
	# --- Skill reset confirm dialog (2026-12-03, user): a custom
	# centered overlay (not ConfirmationDialog) so it matches the
	# dark-brass theme and renders in the headless render tests.
	# Hidden until the 스킬 초기화 button opens it with the refund
	# amounts filled in (see _on_skill_reset_pressed). Child of
	# the skill overlay, so closing the overlay hides it too.
	_skill_reset_dialog = Control.new()
	_skill_reset_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
	_skill_reset_dialog.visible = false
	_skill_overlay.add_child(_skill_reset_dialog)
	var rdim := ColorRect.new()
	rdim.color = Color(0, 0, 0, 0.65)
	rdim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_skill_reset_dialog.add_child(rdim)
	var rcenter := CenterContainer.new()
	rcenter.set_anchors_preset(Control.PRESET_FULL_RECT)
	_skill_reset_dialog.add_child(rcenter)
	var rpanel := PanelContainer.new()
	rpanel.add_theme_stylebox_override("panel", DesignTokens.stylebox(GALLERY_PANEL_BG, DesignTokens.BRASS, 2, 10))
	rcenter.add_child(rpanel)
	var rmargin := MarginContainer.new()
	rmargin.add_theme_constant_override("margin_left", 28)
	rmargin.add_theme_constant_override("margin_right", 28)
	rmargin.add_theme_constant_override("margin_top", 20)
	rmargin.add_theme_constant_override("margin_bottom", 20)
	rpanel.add_child(rmargin)
	var rvbox := VBoxContainer.new()
	rvbox.add_theme_constant_override("separation", 12)
	rmargin.add_child(rvbox)
	var rtitle: Label = _make_label()
	rtitle.add_theme_font_override("font", FONT_KR_BOLD)
	rtitle.add_theme_font_size_override("font_size", 20)
	rtitle.add_theme_color_override("font_color", Color(1.0, 0.62, 0.55))
	rtitle.text = "스킬 초기화"
	rtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rvbox.add_child(rtitle)
	_skill_reset_dialog_text = _make_label()
	_skill_reset_dialog_text.add_theme_font_size_override("font_size", 15)
	_skill_reset_dialog_text.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	_skill_reset_dialog_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_skill_reset_dialog_text.custom_minimum_size = Vector2(460, 0)
	_skill_reset_dialog_text.text = ""
	rvbox.add_child(_skill_reset_dialog_text)
	var rbtn_row := HBoxContainer.new()
	rbtn_row.add_theme_constant_override("separation", 12)
	rbtn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rvbox.add_child(rbtn_row)
	var rconfirm: Button = _make_dark_plaque_button("초기화하기")
	rconfirm.add_theme_color_override("font_color", Color(1.0, 0.62, 0.55))
	rconfirm.add_theme_color_override("font_hover_color", Color(1.0, 0.62, 0.55))
	rconfirm.add_theme_color_override("font_pressed_color", Color(1.0, 0.62, 0.55))
	rconfirm.pressed.connect(_on_skill_reset_confirmed)
	rbtn_row.add_child(rconfirm)
	var rcancel: Button = _make_button("취소")
	rcancel.pressed.connect(_on_skill_reset_cancelled)
	rbtn_row.add_child(rcancel)


## Hover: info line only (no selection change). Passive nodes
## show the passive summary instead of the tower info line.
func _on_skill_node_hover(node: Dictionary) -> void:
	if _skill_info_label == null:
		return
	if bool(node.get("passive", false)):
		_skill_info_label.text = SkillTreeData.passive_info_text(node)
	else:
		_skill_info_label.text = SkillTreeData.info_text(node)


## Click: select the node and show its detail + actions.
## Passive nodes select nothing tower-side (no 해금/업그레이드
## buttons — purchase wiring is a later round): only the info
## line shows the passive summary.
func _on_skill_node_chosen(node: Dictionary) -> void:
	if bool(node.get("passive", false)):
		_skill_selected_tower = ""
		_skill_selected_passive = str(node.get("id", ""))
		if _skill_info_label != null:
			_skill_info_label.text = SkillTreeData.passive_info_text(node)
		_refresh_skill_panel()
		return
	_skill_selected_passive = ""
	_skill_selected_tower = SkillTreeData.tower_id_for_lane_node(str(node.get("id", "")))
	if _skill_info_label != null:
		_skill_info_label.text = SkillTreeData.info_text(node)
	_refresh_skill_panel()


## GameState snapshot for the view: tower id -> status + levels +
## selected flag. Empty when GameState is missing (all locked).
func _skill_statuses() -> Dictionary:
	var out: Dictionary = {}
	for lane_id in SkillTreeData.LANE_NODE_TO_TOWER.keys():
		var tower_id: String = SkillTreeData.tower_id_for_lane_node(str(lane_id))
		var entry: Dictionary = {"status": "locked", "power": 0, "middle": 0, "capacity": 0, "selected": false}
		if _gs != null:
			entry["status"] = _gs.node_status(tower_id)
			entry["power"] = _gs.skill_upgrade_level(tower_id, SkillTreeData.TRACK_POWER)
			entry["middle"] = _gs.skill_upgrade_level(tower_id, SkillTreeData.TRACK_MIDDLE)
			entry["capacity"] = _gs.skill_upgrade_level(tower_id, SkillTreeData.TRACK_CAPACITY)
		if tower_id == _skill_selected_tower:
			entry["selected"] = true
		out[tower_id] = entry
	return out


## Passive statuses for the view, from real GameState state:
## unlocked when bought, available when its prereqs are
## unlocked, locked otherwise. Purchase is wired (Ch.49):
## selecting a passive shows the unlock button with its gold
## cost (see _refresh_skill_panel / _on_skill_unlock_pressed).
func _skill_passive_statuses() -> Dictionary:
	var out: Dictionary = {}
	if _gs == null:
		return out
	for n in SkillTreeData.passive_nodes():
		var pid: String = str((n as Dictionary)["id"])
		if _gs.is_passive_unlocked(pid):
			out[pid] = "unlocked"
		else:
			var prereqs_ok: bool = true
			for pre in SkillTreeData.passive_prereqs_for(pid):
				if not _gs.is_passive_unlocked(str(pre)):
					prereqs_ok = false
			out[pid] = "available" if prereqs_ok else "locked"
	return out


## Re-render the whole skill panel from GameState: currency, view
## states, detail text, unlock/upgrade buttons. Called on open and
## after every unlock/upgrade.
func _refresh_skill_panel() -> void:
	if _skill_overlay == null:
		return
	if _skill_gold_label != null:
		_skill_gold_label.text = "금화: %d" % (int(_gs.gold) if _gs != null else 0)
	if _skill_stones_label != null:
		_skill_stones_label.text = "진화석: %d" % (int(_gs.evolution_stones) if _gs != null else 0)
	if _skill_view != null:
		_skill_view.apply_state(_skill_statuses())
	if _skill_view != null and _gs != null:
		_skill_view.set_passive_statuses(_skill_passive_statuses())
	if _skill_reset_button != null and _gs != null:
		var refund0: Dictionary = _gs.skill_reset_refund()
		_skill_reset_button.disabled = int(refund0["gold"]) <= 0 and int(refund0["stones"]) <= 0 and int(refund0["passives"]) <= 0
	var tid: String = _skill_selected_tower
	if _skill_detail_label != null:
		_skill_detail_label.text = _skill_detail_text(tid) if not tid.is_empty() else ""
	if _skill_unlock_button != null:
		# Tower unlock (1 stone) or passive purchase (gold, Ch.49):
		# whichever node kind is selected. The button text shows
		# the price for the selected kind.
		var show_unlock: bool = false
		if not _skill_selected_passive.is_empty() and _gs != null and not _gs.is_passive_unlocked(_skill_selected_passive):
			show_unlock = true
			_skill_unlock_button.text = "해금하기 (%d금화)" % _gs.passive_cost_for(_skill_selected_passive)
			_skill_unlock_button.disabled = not _gs.can_unlock_passive(_skill_selected_passive)
		elif not tid.is_empty() and _gs != null and not _gs.is_tower_unlocked(tid):
			show_unlock = true
			_skill_unlock_button.text = "해금하기 (진화석 1개)"
			_skill_unlock_button.disabled = not _gs.can_unlock_tower(tid)
		_skill_unlock_button.visible = show_unlock
	for track in SkillTreeData.TRACKS:
		var ub: Button = _skill_upgrade_buttons.get(track, null) as Button
		if ub == null:
			continue
		var show_up: bool = not tid.is_empty() and _gs != null and _gs.is_tower_unlocked(tid)
		ub.visible = show_up
		if show_up:
			ub.text = _skill_upgrade_button_text(tid, track)
			ub.disabled = not _gs.can_upgrade_track(tid, track)


func _skill_upgrade_button_text(tower_id: String, track: String) -> String:
	var names: Dictionary = {
		SkillTreeData.TRACK_POWER: "파워+",
		SkillTreeData.TRACK_MIDDLE: "공격속도+" if SkillTreeData.middle_track_for(tower_id) == "attack_speed" else "공격범위+",
		SkillTreeData.TRACK_CAPACITY: "개체수+",
	}
	var level: int = _gs.skill_upgrade_level(tower_id, track)
	var max_level: int = SkillTreeData.track_purchase_max_level(tower_id, track)
	if level >= max_level:
		# Capacity on a T2+ tower caps at Lv1 — the button reads
		# "개체수+ Lv 1/1 (최대)" so the tier cap is visible, and the
		# button stays disabled (can_upgrade_track is false).
		return "%s Lv %d/%d (최대)" % [str(names[track]), level, max_level]
	return "%s Lv %d/%d · %d금화" % [str(names[track]), level, max_level, _gs.upgrade_cost_for(tower_id, track)]


## Detail text for the selected node: status, prereq states,
## upgrade levels + effects. Empty when nothing is selected.
func _skill_detail_text(tower_id: String) -> String:
	if _gs == null:
		return ""
	var nodes: Dictionary = SkillTreeData.nodes_by_id()
	var node: Dictionary = {}
	for lane_id in nodes.keys():
		if SkillTreeData.tower_id_for_lane_node(str(lane_id)) == tower_id:
			node = nodes[lane_id]
			break
	var single_name: String = str(node.get("name", tower_id)).replace("\n", " ")
	var status: String = _gs.node_status(tower_id)
	var status_kr: Dictionary = {"locked": "잠김", "available": "해금 가능", "unlocked": "해금됨", "completed": "완료"}
	var lines: Array = ["%s — %s · %d티어 · 상태: %s" % [
		single_name, str(node.get("lane", "?")), SkillTreeData.tier_for(tower_id), str(status_kr.get(status, status)),
	]]
	if status == "locked":
		var missing: Array = []
		for pre in SkillTreeData.prereqs_for(tower_id):
			if not _gs.is_node_completed(str(pre)):
				missing.append(str(pre))
		lines.append("선행 조건 미완료: %s (해당 타워의 파워/중간 트랙 3/3, 개체수는 티어별 상한까지 올려야 합니다)" % " · ".join(missing))
	elif status == "available" and _gs.evolution_stones < SkillTreeData.UNLOCK_COST_EVOLUTION_STONES:
		lines.append("진화석이 부족합니다 (스테이지 클리어 시 1개, 스테이지당 1회성).")
	elif status in ["unlocked", "completed"]:
		var mid_name: String = "공격속도" if SkillTreeData.middle_track_for(tower_id) == "attack_speed" else "공격범위"
		lines.append("업그레이드: 파워+ %d/3 (피해 +%d%%) · %s+ %d/3 (+%d%%) · 개체수+ %d/%d (최대 %d기 건설 가능)" % [
			_gs.skill_upgrade_level(tower_id, SkillTreeData.TRACK_POWER),
			_gs.skill_upgrade_level(tower_id, SkillTreeData.TRACK_POWER) * 10,
			mid_name, _gs.skill_upgrade_level(tower_id, SkillTreeData.TRACK_MIDDLE),
			_gs.skill_upgrade_level(tower_id, SkillTreeData.TRACK_MIDDLE) * 10,
			_gs.skill_upgrade_level(tower_id, SkillTreeData.TRACK_CAPACITY),
			_gs.capacity_max_level(tower_id),
			_gs.tower_max_units(tower_id),
		])
		if status == "completed":
			lines.append("완료 — 다음 타워를 해금할 수 있습니다.")
	return "\n".join(lines)


func _on_skill_unlock_pressed() -> void:
	if _gs == null:
		return
	if not _skill_selected_passive.is_empty():
		if _gs.unlock_passive(_skill_selected_passive):
			_play_click()
		_refresh_skill_panel()
		return
	if _skill_selected_tower.is_empty():
		return
	if _gs.unlock_tower(_skill_selected_tower):
		_play_click()
	_refresh_skill_panel()


func _on_skill_upgrade_pressed(track: String) -> void:
	if _gs == null or _skill_selected_tower.is_empty():
		return
	if _gs.upgrade_track(_skill_selected_tower, track):
		_play_click()
	_refresh_skill_panel()


## Skill reset (2026-12-03, user): the header button opens the
## confirm dialog with the exact refund; nothing is cleared
## until the player presses 초기화하기 in the dialog.
func _on_skill_reset_pressed() -> void:
	if _gs == null or _skill_reset_dialog == null:
		return
	var refund: Dictionary = _gs.skill_reset_refund()
	if int(refund["gold"]) <= 0 and int(refund["stones"]) <= 0 and int(refund["passives"]) <= 0:
		if _skill_info_label != null:
			_skill_info_label.text = "초기화할 스킬이 없습니다. 아직 해금한 타워나 패시브 스킬이 없습니다."
		return
	_skill_reset_refund = refund
	if _skill_reset_dialog_text != null:
		_skill_reset_dialog_text.text = "모든 타워 해금·업그레이드·패시브 스킬을 초기화하고, 쓴 재화를 돌려받습니다.\n\n돌려받는 금화: %d\n돌려받는 진화석: %d\n(해금한 타워 %d개 · 업그레이드 %d레벨 · 패시브 스킬 %d개)\n\n스테이지 클리어 기록과 진화석 획득 기록은 그대로 유지됩니다.\n초기화 후 스킬을 처음부터 다시 찍을 수 있습니다." % [
			int(refund["gold"]), int(refund["stones"]), int(refund["towers"]),
			int(refund["upgrade_levels"]), int(refund["passives"]),
		]
	_skill_reset_dialog.visible = true
	_play_click()


## Confirm: perform the reset in GameState (refund + clear +
## save), clear the selection, re-render, and report the refund
## on the info line.
func _on_skill_reset_confirmed() -> void:
	if _skill_reset_dialog != null:
		_skill_reset_dialog.visible = false
	if _gs == null:
		return
	var refund: Dictionary = _gs.reset_skill_tree()
	_skill_selected_tower = ""
	_skill_selected_passive = ""
	_skill_reset_refund = {}
	_refresh_skill_panel()
	_play_click()
	if _skill_info_label != null:
		_skill_info_label.text = "스킬을 초기화했습니다. 금화 %d, 진화석 %d를 돌려받았습니다. 스킬을 처음부터 다시 찍을 수 있습니다." % [int(refund["gold"]), int(refund["stones"])]


func _on_skill_reset_cancelled() -> void:
	if _skill_reset_dialog != null:
		_skill_reset_dialog.visible = false


func _close_skill_tree() -> void:
	if _skill_reset_dialog != null:
		_skill_reset_dialog.visible = false
	_skill_overlay.visible = false
	# Landing page -> 업그레이드 (2026-12-03): closing the skill
	# window returns to the landing page instead of staying in
	# the lobby. The flag is cleared here so a later lobby visit
	# (e.g. after launching a stage) behaves normally.
	if _gs != null and _gs.return_to_landing_after_upgrade:
		_gs.return_to_landing_after_upgrade = false
		get_tree().change_scene_to_file("res://scenes/landing.tscn")


## Same visibility-driven rule as the gallery: while the skill tree
## is open the lobby content behind the panel is hidden (draw-call
## bar — the lobby alone is ~140 draw calls; the panel then sits on
## the dimmed key art, like the reference). Any path that closes the
## overlay (the 닫기 button, or a test setting .visible directly)
## brings the lobby back. If the gallery happens to be open too, the
## lobby stays hidden until both are closed.
func _on_skill_visibility_changed() -> void:
	var skill_open: bool = _skill_overlay != null and _skill_overlay.visible
	var gallery_open: bool = _gallery_overlay != null and _gallery_overlay.visible
	var any_open: bool = skill_open or gallery_open
	if _lobby_content != null:
		_lobby_content.visible = not any_open
	if _preview_border != null:
		_preview_border.visible = not any_open
	# Refresh balances/states when the panel opens (gold/stones may
	# have changed since it was last open).
	if skill_open:
		_refresh_skill_panel()


func _open_skill_tree() -> void:
	_refresh_skill_panel()
	_skill_overlay.visible = true
	# Fullscreen (2026-12-03): re-center the panned map every
	# time the window opens, so the player always starts on 유저.
	if _skill_view != null:
		_skill_view.reset_view()

# ---------------------------------------------------------------- tower gallery overlay

## Tower gallery overlay (redesign 2026-11-26, reference
## Gemini_Generated_Image_mx4hq6mx4hq6mx4h.jpg): a dark warm
## near-black brown panel with an ornate DOUBLE gold border
## (outer 2px BRASS + inner 1px BRASS via a nested margin) and a
## cropped gear ornament on each corner (assets/art/gallery/
## gear-corner.png, ~120px, cut from launch-gears.png — the four
## corners rotate 0/90/180/270 so the gear teeth point outward).
## Header: "타워 도감" in ETHER cyan + "해금 X / 45" count +
## subtitle, gold "닫기" button top-right (primary _make_button).
## 5-column scrollable grid, same as before.
const GALLERY_PANEL_SIZE := Vector2(1080, 640)
const GALLERY_PANEL_BG := Color(0.08, 0.07, 0.06)
const GALLERY_IMAGE_BG := Color(0.02, 0.02, 0.03)
## Locked cards use a lighter slate image area: a black silhouette
## on the near-black bg is invisible (first render 2026-11-26 —
## only the chain + padlock read). The reference shows the
## silhouette black against dark gray, so locked cards get slate.
const GALLERY_IMAGE_BG_LOCKED := Color(0.16, 0.16, 0.18)
const GALLERY_GEAR_SIZE := 64.0
const GALLERY_GEAR_OVERHANG := 22.0
## Header indent: the corner gears cover the panel's top corners,
## so the title + subtitle + close button sit 60px in from each
## side (first render 2026-11-26: the 120px gears covered the
## "타" of the title and hid the 닫기 button entirely).
const GALLERY_HEADER_INDENT := 60.0
const GALLERY_GEAR_PATH := "res://assets/art/gallery/gear-corner.png"
const GALLERY_CHAIN_PATH := "res://assets/art/gallery/chain-drape.png"
const GALLERY_PADLOCK_PATH := "res://assets/art/gallery/padlock.png"


func _build_gallery_overlay() -> void:
	_gallery_overlay = Control.new()
	_gallery_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery_overlay.visible = false
	add_child(_gallery_overlay)
	# Visibility-driven content hide (draw-call bar — see
	# _lobby_content): the lobby content follows the overlay's
	# visibility, so ANY path that hides the overlay (the 닫기
	# button, or a test setting .visible directly) brings the lobby
	# back. The first version hid the content only in
	# _open_gallery / _close_gallery, which broke the click test:
	# it closes the overlay by setting .visible = false directly,
	# so the content stayed hidden and the next click could not
	# reach the gallery button at all.
	_gallery_overlay.visibility_changed.connect(_on_gallery_visibility_changed)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery_overlay.add_child(center)
	# Fixed-size wrap: the panel fills it, the four gear ornaments
	# straddle its corners (30px overhang each side, drawn outside
	# the wrap rect — clip_contents is off by default).
	var wrap := Control.new()
	wrap.custom_minimum_size = GALLERY_PANEL_SIZE
	center.add_child(wrap)
	# Outer border: 2px BRASS.
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(GALLERY_PANEL_BG, DesignTokens.BRASS, 2, 12))
	wrap.add_child(panel)
	# Inner border: 1px BRASS, 8px inside the outer one.
	var inner_margin := MarginContainer.new()
	inner_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner_margin.add_theme_constant_override("margin_left", 8)
	inner_margin.add_theme_constant_override("margin_right", 8)
	inner_margin.add_theme_constant_override("margin_top", 8)
	inner_margin.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(inner_margin)
	var inner := PanelContainer.new()
	inner.add_theme_stylebox_override("panel", DesignTokens.stylebox(GALLERY_PANEL_BG, DesignTokens.BRASS, 1, 8))
	inner_margin.add_child(inner)
	var content_margin := MarginContainer.new()
	content_margin.add_theme_constant_override("margin_left", 14)
	content_margin.add_theme_constant_override("margin_right", 14)
	content_margin.add_theme_constant_override("margin_top", 10)
	content_margin.add_theme_constant_override("margin_bottom", 12)
	inner.add_child(content_margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	content_margin.add_child(vbox)
	# Header + subtitle sit 60px in from each side so the corner
	# gears (which cover the panel's top corners) never cover the
	# title's first glyph or the 닫기 button — see
	# GALLERY_HEADER_INDENT. The grid below keeps the full width.
	var head_margin := MarginContainer.new()
	head_margin.add_theme_constant_override("margin_left", int(GALLERY_HEADER_INDENT))
	head_margin.add_theme_constant_override("margin_right", int(GALLERY_HEADER_INDENT))
	vbox.add_child(head_margin)
	var head_box := VBoxContainer.new()
	head_box.add_theme_constant_override("separation", 10)
	head_margin.add_child(head_box)
	var header := HBoxContainer.new()
	head_box.add_child(header)
	var title_l: Label = _make_label()
	title_l.add_theme_font_override("font", FONT_KR_BOLD)
	title_l.add_theme_font_size_override("font_size", 24)
	title_l.add_theme_color_override("font_color", DesignTokens.ETHER)
	title_l.text = "타워 도감"
	header.add_child(title_l)
	_gallery_count_label = _make_label()
	_gallery_count_label.add_theme_font_size_override("font_size", 17)
	_gallery_count_label.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	_gallery_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_gallery_count_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close_btn: Button = _make_dark_plaque_button("닫기")
	close_btn.pressed.connect(_close_gallery)
	header.add_child(close_btn)
	_gallery_close_button = close_btn
	var hint: Label = _make_label()
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	hint.text = "타워를 한 번이라도 얻으면(소환·융합) 도감에 해금됩니다"
	head_box.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Scrollbar fix 2026-11-26: the vertical bar never renders
	# (SHOW_NEVER hides the bar only — wheel / drag / touch
	# scrolling still works, see tests/lobby_probe.gd).
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	vbox.add_child(scroll)
	_gallery_grid = GridContainer.new()
	_gallery_grid.columns = 5
	_gallery_grid.add_theme_constant_override("h_separation", 10)
	_gallery_grid.add_theme_constant_override("v_separation", 10)
	_gallery_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_gallery_grid)
	# Gear corner ornaments (mouse-transparent, above the panel).
	_gallery_gears = []
	var gear_tex: Texture2D = _load_texture(GALLERY_GEAR_PATH)
	if gear_tex != null:
		var corners: Array = [
			[Vector2(-GALLERY_GEAR_OVERHANG, -GALLERY_GEAR_OVERHANG), 0.0],
			[Vector2(GALLERY_PANEL_SIZE.x - GALLERY_GEAR_SIZE + GALLERY_GEAR_OVERHANG, -GALLERY_GEAR_OVERHANG), PI * 0.5],
			[Vector2(-GALLERY_GEAR_OVERHANG, GALLERY_PANEL_SIZE.y - GALLERY_GEAR_SIZE + GALLERY_GEAR_OVERHANG), PI * 1.5],
			[Vector2(GALLERY_PANEL_SIZE.x - GALLERY_GEAR_SIZE + GALLERY_GEAR_OVERHANG, GALLERY_PANEL_SIZE.y - GALLERY_GEAR_SIZE + GALLERY_GEAR_OVERHANG), PI],
		]
		for c in corners:
			var g := TextureRect.new()
			# expand_mode FIRST: with the default EXPAND_KEEP_SIZE
			# the 120px texture forces a 120px minimum size, and
			# the size assignment below gets clamped up to it —
			# the first render's 90px gears actually drew at
			# 120px and the top-right one covered the 닫기 button.
			# EXPAND_IGNORE_SIZE drops the texture minimum, so
			# the 64px size sticks.
			g.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			g.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			g.texture = gear_tex
			g.custom_minimum_size = Vector2(GALLERY_GEAR_SIZE, GALLERY_GEAR_SIZE)
			g.size = Vector2(GALLERY_GEAR_SIZE, GALLERY_GEAR_SIZE)
			g.position = c[0]
			g.pivot_offset = Vector2(GALLERY_GEAR_SIZE * 0.5, GALLERY_GEAR_SIZE * 0.5)
			g.rotation = float(c[1])
			g.mouse_filter = Control.MOUSE_FILTER_IGNORE
			wrap.add_child(g)
			_gallery_gears.append(g)


func _open_gallery() -> void:
	# Same visibility-first rule as the recipe book: static previews
	# render their one frame only once visible. Hiding the lobby
	# content behind the panel is done by
	# _on_gallery_visibility_changed (fired by the visible=true
	# below), not here — see the note in _build_gallery_overlay.
	_gallery_overlay.visible = true
	if not _gallery_built:
		_build_gallery_rows()
		_gallery_built = true
	else:
		_refresh_gallery_states()


## Close the gallery (the visibility handler brings the lobby
## content back — see _on_gallery_visibility_changed).
func _close_gallery() -> void:
	_gallery_overlay.visible = false


## Sync the lobby content with the gallery overlay's visibility:
## open -> hide the lobby behind the panel (draw-call bar — the
## lobby alone is ~140 draw calls, the gallery adds ~86); closed
## -> show it again. The preview border is a root-level child, so
## it needs hiding separately from _lobby_content.
func _on_gallery_visibility_changed() -> void:
	var open: bool = _gallery_overlay != null and _gallery_overlay.visible
	if _lobby_content != null:
		_lobby_content.visible = not open
	if _preview_border != null:
		_preview_border.visible = not open


func _gallery_tower_ids() -> Array:
	# All playable towers (proposed towers excluded, same rule as the
	# recipe book), sorted by tier then id.
	var ids: Array = []
	for tid in data.towers.keys():
		var tdef: Dictionary = data.towers[tid]
		if str(tdef.get("status", "")) == "proposed":
			continue
		ids.append(str(tid))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ta: Dictionary = data.towers[a]
		var tb: Dictionary = data.towers[b]
		var ka: int = int(ta.get("tier", 0))
		var kb: int = int(tb.get("tier", 0))
		if ka != kb:
			return ka < kb
		return a < b
	)
	return ids


func _build_gallery_rows() -> void:
	var ids: Array = _gallery_tower_ids()
	for tid in ids:
		_gallery_grid.add_child(_build_gallery_card(str(tid)))
	_refresh_gallery_states()


## One gallery card (redesign 2026-11-26, reference
## Gemini_Generated_Image_mx4hq6mx4hq6mx4h.jpg): gold-framed card
## (dark interior, 2px BRASS border, 6px radius) over a near-black
## image area so the pure-black-bg art blends in. Unlocked cards
## show the illustration + grade-colored name + "등급 · 원소 · 역할".
## Locked cards show the black silhouette with metal chains
## draped across the TOP of the image area and a padlock centered
## at the BOTTOM — and NO text at all, like the reference. 45 of
## the 51 towers have illustrations (the 6 sheet-patch towers were
## added 2026-11-30); the 6 proposal towers still show an empty
## image area here until their illustration round adds them, so there
## is no BenchPreview branch here anymore (the recipe book still
## uses BenchPreview).
func _build_gallery_card(tid: String) -> PanelContainer:
	var tdef: Dictionary = data.tower(tid)
	var unlocked: bool = _gs.obtained_towers.has(tid)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(196, 0)
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(Color(0.10, 0.09, 0.08), DesignTokens.BRASS, 2, 6))
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)
	# Image area: plain Control so the overlays can be positioned
	# freely — a PanelContainer would force every child full-rect.
	# Near-black bg so the black-bg art / silhouette blends in.
	var img_box := Control.new()
	img_box.custom_minimum_size = Vector2(180, 150)
	vbox.add_child(img_box)
	var img_bg := PanelContainer.new()
	img_bg.name = "ImageBg"
	img_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Locked cards get the lighter slate bg so the black
	# silhouette reads (see GALLERY_IMAGE_BG_LOCKED); unlocked
	# cards keep near-black so the black-bg art blends in.
	var img_bg_color: Color = GALLERY_IMAGE_BG_LOCKED if not unlocked else GALLERY_IMAGE_BG
	img_bg.add_theme_stylebox_override("panel", DesignTokens.stylebox(img_bg_color, DesignTokens.BRASS_DARK, 1, 4))
	img_box.add_child(img_bg)
	var art_stem: String = str(TOWER_ART.get(tid, ""))
	var tex_path: String = ""
	if art_stem != "":
		tex_path = "res://assets/art/towers/%s.webp" % art_stem
		if not unlocked:
			tex_path = "res://assets/art/towers/sil_%s.png" % art_stem
	var art := TextureRect.new()
	art.name = "Art"
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.texture = _load_texture(tex_path)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img_box.add_child(art)
	if not unlocked:
		# Chains draped across the TOP of the image area
		# (chain-drape.png is 900x300 = 3:1, so 180x60 fits).
		var chain := TextureRect.new()
		chain.name = "Chain"
		chain.texture = _load_texture(GALLERY_CHAIN_PATH)
		chain.anchor_left = 0.0
		chain.anchor_right = 1.0
		chain.anchor_top = 0.0
		chain.anchor_bottom = 0.0
		chain.offset_bottom = 60.0
		chain.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		chain.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		chain.mouse_filter = Control.MOUSE_FILTER_IGNORE
		img_box.add_child(chain)
		# Padlock centered at the BOTTOM (padlock.png 261x400).
		var padlock := TextureRect.new()
		padlock.name = "Padlock"
		padlock.texture = _load_texture(GALLERY_PADLOCK_PATH)
		padlock.anchor_left = 0.5
		padlock.anchor_right = 0.5
		padlock.anchor_top = 1.0
		padlock.anchor_bottom = 1.0
		padlock.offset_left = -28.0
		padlock.offset_right = 28.0
		padlock.offset_top = -90.0
		padlock.offset_bottom = -4.0
		padlock.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		padlock.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		padlock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		img_box.add_child(padlock)
	var name_l: Label = _make_label()
	name_l.add_theme_font_override("font", FONT_KR_BOLD)
	name_l.add_theme_font_size_override("font_size", 16)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(name_l)
	var sub_l: Label = _make_label()
	sub_l.add_theme_font_size_override("font_size", 14)
	sub_l.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	sub_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub_l)
	if unlocked:
		name_l.text = str(tdef.get("name", tid))
		name_l.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
		var dt: String = str(DAMAGE_TYPE_KR.get(str(tdef.get("damageType", "none")), "보조"))
		var role: String = str(ROLE_KR.get(str(tdef.get("role", "dealer")), "공격"))
		sub_l.text = "%s · %s · %s" % [DesignTokens.grade_name(tdef), dt, role]
		sub_l.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
	else:
		# Reference shows NO text on locked cards — leave both
		# labels empty (they keep their height so unlocked and
		# locked cards stay the same size in the grid).
		name_l.text = ""
		sub_l.text = ""
	panel.set_meta("tower_id", tid)
	panel.set_meta("unlocked", unlocked)
	panel.set_meta("name_label", name_l)
	panel.set_meta("sub_label", sub_l)
	return panel


## Refresh names/states in place (unlocks happen while the lobby is
## open only via a fresh play session, but cheap to re-run on open).
func _refresh_gallery_states() -> void:
	var total: int = 0
	var got: int = 0
	for child in _gallery_grid.get_children():
		var panel: PanelContainer = child as PanelContainer
		if panel == null:
			continue
		total += 1
		var tid: String = str(panel.get_meta("tower_id", ""))
		if _gs.obtained_towers.has(tid):
			got += 1
	if _gallery_count_label != null:
		_gallery_count_label.text = "해금 %d / %d" % [got, total]
