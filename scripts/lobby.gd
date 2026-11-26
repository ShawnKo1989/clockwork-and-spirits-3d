class_name Lobby
extends Control
## M3 lobby — WORLD-MAP redesign (2026-11-26, ref: world-map lobby
## image): the 10 stages are terrain islands along one winding dotted
## path — bottom row left->right (1-4), middle row right->left (5-7),
## top row left->right (8-10), final stage top-right. Cleared islands
## get a green check + gold 클리어 banner, locked islands a lock +
## chains look (dimmed art), the selected island a soft elliptical
## glow behind the art (no rectangular frame). Stage names/waves come from data/stages.json — never from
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
## soul-bead-orb.png, ad-play.png, recipe-flask.png,
## gallery-book.png, launch-frame.png (v2 frame, 866x288).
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
## dark-translucent info chip overlaid top-left (drawn difficulty
## stars + label, waves / entrances / gimmick). The chip is a
## separate node above the art: the shader never touches it, so it
## stays fully opaque. The island miniature is gone from the panel
## (it stays on the map itself). Below the art: stage name, waves +
## clear status, golden launch frame — unchanged.
## SMOOTH FEEL (polish round 2026-11-26): every lobby button and
## island lifts on hover (scale ~1.05, ~0.12s tween), every press
## plays the UI click sound (audio/click.wav) plus a quick
## scale-down press effect, and changing stages crossfades the
## preview (fade out ~0.13s, swap, fade in ~0.18s — "스르륵");
## rapid re-clicks kill/restart the in-flight tween so the panel
## can never be left invisible (see _crossfade_preview).

const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
# Explicit preload (not the global class name): a fresh class_name needs
# the editor's global class cache to be rebuilt, and headless runs do
# not reliably refresh it — the preload resolves either way.
const AdService = preload("res://scripts/ad_service.gd")
# Same reason as AdService above: the bare class name does not
# reliably resolve in headless/standalone script checks.
const SoundManager = preload("res://scripts/sound_manager.gd")

## Tower illustration files from the mockup (tower id -> art stem).
## Only 13 towers have illustrations; the rest use the 3D model preview.
const TOWER_ART: Dictionary = {
	"1-A": "t-rust", "1-B": "t-wood", "1-C": "t-crystal",
	"1-D": "t-fire", "1-E": "t-frost", "1-F": "t-spark",
	"2-A": "t-cannon",
	"6-A": "t-asgard", "6-B": "t-surtr", "6-C": "t-jormun", "6-D": "t-deus",
	"H-2": "t-doll", "H-4": "t-rift",
}
const DAMAGE_TYPE_KR: Dictionary = {
	"physical": "물리", "fire": "화염", "frost": "서리",
	"spark": "번개", "none": "보조",
}
const ROLE_KR: Dictionary = {"dealer": "공격", "support": "지원"}

## World-map layout (design size 1280x720): serpentine path, bottom
## row left->right, middle row right->left, top row left->right.
## Island nodes are 230x166: the art (per-island display size from
## island_display_size(), widest 222px, tallest 145px) is centered
## in a 148px art zone at the top of the node, and the name banner
## + state badge are OVERLAID on the art's lower part (banner
## bottom 4px above the art's bottom edge, badge hanging 18px
## below it) — so the node is only ~art height + 18px, and no wide
## name/state bar sticks out past the island. The map area is
## 920x610 at 1280x720 (12px side margins, 320px preview panel,
## 16px separation): 4 islands across at pitch 230 (8px gaps — the
## widest art is 222px, so no overlap; 300px-wide art cannot fit
## 4-across in 920px, 230 is the largest that fits), rows at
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
	"stage-1": Vector2(0, 422), "stage-2": Vector2(230, 422),
	"stage-3": Vector2(460, 422), "stage-4": Vector2(690, 422),
	"stage-5": Vector2(690, 222), "stage-6": Vector2(460, 222),
	"stage-7": Vector2(230, 222), "stage-8": Vector2(230, 22),
	"stage-9": Vector2(460, 22), "stage-10": Vector2(690, 22),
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
## ALTAR_DAMAGE_MULT 1.2, FLAT_RANGE_MULT 0.85, 16 locked slots at 30
## mana, frost re-roll of 6 slots every 5 waves at x0.6). Stages with
## no gimmick modifier say so — no gimmick is ever invented here.
static func stage_gimmick_text(s: Dictionary) -> String:
	var mods: Array = s.get("modifiers", [])
	if mods.has("altar"):
		return "기믹: 제단 — 앞쪽 슬롯 데미지 +20%"
	if mods.has("flatRangePenalty"):
		return "기믹: 고지대 — 언덕 밖 타워 사거리 −15%"
	if mods.has("unlockableSlots"):
		return "기믹: 봉인된 슬롯 16개 (마력석 30에 해제)"
	if mods.has("frostDebuff"):
		return "기믹: 서리 — 5웨이브마다 6개 슬롯 공속 ×0.6"
	return "기믹 없음"
## Converted UI art (user-supplied bg-removed icons, real alpha,
## used as-is — see assets/art/README.md).
const UI_ART: Dictionary = {
	"orb": "res://assets/art/lobby-ui/soul-bead-orb.png",
	"ad": "res://assets/art/lobby-ui/ad-play.png",
	"recipe": "res://assets/art/lobby-ui/recipe-flask.png",
	"gallery": "res://assets/art/lobby-ui/gallery-book.png",
	"launch": "res://assets/art/lobby-ui/launch-frame.png",
	"logo": "res://assets/art/lobby-ui/game-logo.png",
}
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
class MapPath:
	extends TextureRect
	var points: PackedVector2Array = PackedVector2Array()
	var dot_color: Color = Color(0.98, 0.83, 0.45, 1.0)
	# Bake size = the design map area (Lobby.MAP_SIZE, 920x610);
	# kept as a local const so the inner class never depends on
	# outer-class resolution order.
	const BAKE_SIZE := Vector2i(920, 610)
	const DOT_SPACING := 15.0
	const DOT_HALO_R := 6.5
	const DOT_CORE_R := 4.5

	func set_points(p: PackedVector2Array) -> void:
		points = p
		_bake()

	func _bake() -> void:
		if points.size() < 2:
			texture = null
			return
		var img := Image.create(BAKE_SIZE.x, BAKE_SIZE.y, false, Image.FORMAT_RGBA8)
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
	var stars: int = 1:
		set(v):
			stars = clampi(v, 0, 5)
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(96, 18)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var gold := Color(0.98, 0.83, 0.45)
		var dim := Color(0.55, 0.55, 0.58, 0.6)
		for i in range(5):
			var c := Vector2(9.0 + float(i) * 19.0, 9.0)
			_draw_star(c, 8.0, 3.4, gold if i < stars else dim)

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

var _beads_label: Label = null
var _timer_label: Label = null
var _message_label: Label = null
var _map_path: MapPath = null
var _card_panels: Dictionary = {} # stage id -> PanelContainer (island)
var _card_art: Dictionary = {} # stage id -> TextureRect
var _card_glow: Dictionary = {} # stage id -> TextureRect (selection glow)
var _card_name_labels: Dictionary = {} # stage id -> Label
var _card_state_labels: Dictionary = {} # stage id -> Label (badge text)
var _card_badge_panels: Dictionary = {} # stage id -> PanelContainer (badge bg)
var _preview_art: TextureRect = null
var _preview_overlay: PanelContainer = null
var _preview_stars: StarRow = null
var _preview_diff_label: Label = null
var _preview_overlay_info: Label = null
var _preview_name: Label = null
var _preview_info: Label = null
var _selected_stage: String = "stage-1"
var _refresh_timer: float = 0.0
# Polish round 2026-11-26: nodes the tests (and the hover/press
# wiring) need by name, the click SFX, and the hover/press +
# crossfade tween bookkeeping.
var _logo: TextureRect = null
var _beads_panel: PanelContainer = null
var _icon_buttons: Array = [] # VBoxContainer per top-right icon button
var _launch_wrap: Control = null
var _launch_button: Button = null
var _sound: SoundManager = null
var _click_plays: int = 0 # times _play_click ran (test-visible)
var _hover_tweens: Dictionary = {} # Control -> Tween (hover or press)
var _hover_state: Dictionary = {} # Control -> bool (mouse inside now)
var _hover_lift: Dictionary = {} # Control -> float (hover scale)
var _preview_fade_tween: Tween = null

var _recipe_overlay: Control = null
var _recipe_vbox: VBoxContainer = null
var _recipe_built: bool = false
var _gallery_overlay: Control = null
var _gallery_grid: GridContainer = null
var _gallery_count_label: Label = null
var _gallery_built: bool = false
var _ad_dialog: Control = null


func _ready() -> void:
	ThemeDB.fallback_font = FONT_KR
	_gs = get_tree().root.get_node_or_null("GameState")
	_gs.settle_beads()
	# Own SoundManager instance (same pattern as battle.gd — it is
	# not an autoload): the lobby's click SFX comes from here.
	_sound = SoundManager.new()
	add_child(_sound)
	data = DataLoader.new()
	if not data.load_all():
		push_error("Lobby: failed to load game data")
	_selected_stage = _gs.selected_stage
	if _selected_stage.is_empty():
		_selected_stage = "stage-1"
	_build_ui()
	_build_recipe_overlay()
	_build_gallery_overlay()
	_build_ad_dialog()
	_refresh_beads()
	_refresh_stage_rows()


func _process(delta: float) -> void:
	# The next-bead timer is minute-granular; refresh once a second.
	_refresh_timer += delta
	if _refresh_timer >= 1.0:
		_refresh_timer = 0.0
		_refresh_beads()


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
	# (polish round 2026-11-26).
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
## The wrap is SHRINK_CENTER so the 56px icon stays square instead
## of stretching to the label's width.
func _make_icon_button(tex_path: String, label_text: String, on_pressed: Callable) -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(56, 56)
	wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(wrap)
	var icon := TextureRect.new()
	icon.texture = _load_texture(tex_path)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(icon)
	var btn := Button.new()
	var empty_sb := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)
	btn.add_theme_stylebox_override("focus", empty_sb)
	btn.add_theme_stylebox_override("disabled", empty_sb)
	btn.tooltip_text = label_text
	btn.focus_mode = Control.FOCUS_NONE
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(on_pressed)
	wrap.add_child(btn)
	# Click sound + press effect on the whole vbox (icon + label
	# scale together), hover lift on the vbox too (polish round
	# 2026-11-26). The vbox's own mouse_filter is STOP, so it emits
	# mouse_entered/exited; the Button child still gets the click.
	btn.pressed.connect(_on_lobby_button_pressed.bind(vbox))
	_wire_hover(vbox)
	_icon_buttons.append(vbox)
	var lab: Label = _make_label()
	lab.add_theme_font_size_override("font_size", 13)
	lab.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.text = label_text
	vbox.add_child(lab)
	return vbox


## Tight-margin styleboxes for island nodes. The island panel
## background is fully transparent — the island texture is the
## island — the panel only carries the soft drop shadow. Selection
## is the elliptical glow TextureRect behind the art (see
## _selection_glow_texture), NOT a border on this stylebox: the
## old 3px rectangular brass frame read as a card again. Content
## margins are all 0 — the art, banner and badge are positioned
## absolutely inside the panel by _build_stage_card. Soft drop
## shadow (fix 1d).
func _island_stylebox(bg: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = DesignTokens.stylebox(bg, border, border_width, 10)
	sb.content_margin_left = 0.0
	sb.content_margin_right = 0.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 0.0
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 3)
	return sb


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


## Shared press handler for every lobby button: click sound plus a
## quick scale-down press effect. `root` is the visual root to
## scale — the button itself for plain Buttons, the vbox/wrap for
## icon/launch buttons (so frame + label scale together with the
## text). Connected in _make_button / _make_icon_button / launch.
func _on_lobby_button_pressed(root: Control) -> void:
	_press_feedback(root)


func _press_feedback(c: Control) -> void:
	_play_click()
	if c == null:
		return
	var old: Tween = _hover_tweens.get(c, null)
	if old is Tween and old.is_valid():
		old.kill()
	c.pivot_offset = c.size * 0.5
	# Bounce back to the hover lift if the mouse is still over the
	# control, else to 1.0 — the press never leaves the control
	# stuck small or big.
	var target: float = 1.0
	if bool(_hover_state.get(c, false)):
		target = float(_hover_lift.get(c, 1.05))
	var tw := create_tween()
	tw.tween_property(c, "scale", Vector2(0.96, 0.96), 0.05).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "scale", Vector2(target, target), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_hover_tweens[c] = tw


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
	if _preview_name != null:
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


## Soft elliptical selection glow (fix round 2026-11-26): a
## runtime-generated radial-gradient texture, drawn once per
## selected island (1 draw call), replacing the old 3px rectangular
## brass StyleBoxFlat frame — no sharp rectangle, and the ellipse
## hugs the island's own bounds. Generated once and cached.
static var _glow_texture: Texture2D = null


static func _selection_glow_texture() -> Texture2D:
	if _glow_texture != null:
		return _glow_texture
	var size := Vector2i(int(ISLAND_SIZE.x), int(ISLAND_SIZE.y))
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var cx: float = size.x * 0.5
	var cy: float = size.y * 0.5
	for y in range(size.y):
		for x in range(size.x):
			var nx: float = (float(x) - cx) / (cx + 10.0)
			var ny: float = (float(y) - cy) / (cy + 10.0)
			var d: float = sqrt(nx * nx + ny * ny)
			if d < 1.0:
				# Gentle falloff (pow 0.6, peak 0.65): the first
				# pass used pow 1.8, which made the visible ring
				# outside the art nearly transparent — the glow
				# was unreadable in the real render. The halo must
				# stay visible right up to the node's edge, where
				# it reads as a golden aura around the island.
				var a: float = pow(1.0 - d, 0.6) * 0.65
				img.set_pixel(x, y, Color(0.95, 0.78, 0.45, a))
	_glow_texture = ImageTexture.create_from_image(img)
	return _glow_texture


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

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	# Top bar: Soul Beads (left), title (center), ad/recipe/gallery (right).
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	root.add_child(top)
	var beads_panel := PanelContainer.new()
	beads_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 8))
	beads_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Hover lift (polish round 2026-11-26): the beads panel is not
	# a button, but it gets the same lift as the buttons.
	_wire_hover(beads_panel)
	_beads_panel = beads_panel
	top.add_child(beads_panel)
	var beads_row := HBoxContainer.new()
	beads_row.add_theme_constant_override("separation", 10)
	beads_panel.add_child(beads_row)
	# Soul-bead orb image (converted art, replaces the drawn orb):
	# the medallion is round, so a square TextureRect shows it whole.
	var orb := TextureRect.new()
	orb.texture = _load_texture(str(UI_ART["orb"]))
	orb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	orb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	orb.custom_minimum_size = Vector2(44, 44)
	orb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	beads_row.add_child(orb)
	_beads_label = _make_label()
	_beads_label.add_theme_font_override("font", FONT_KR_BOLD)
	_beads_label.add_theme_font_size_override("font_size", 20)
	_beads_label.add_theme_color_override("font_color", DesignTokens.SOUL)
	beads_row.add_child(_beads_label)
	_timer_label = _make_label()
	_timer_label.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	beads_row.add_child(_timer_label)
	# Game logo (user-supplied bg-removed art, 2026-11-26): the
	# golden clockwork "태엽과 정령 / 융합 타워 디펜스" logo
	# replaces the old text title — no duplicate title text, and
	# no separate subtitle label (the subtitle is part of the
	# image). Alpha-cropped to its content bbox (702x229, 3.07:1)
	# and shown at 255x83 top-center (polish round 2026-11-26:
	# shrunk ~15% from 300x98): prominent, but clear of the
	# beads (left) and the icon buttons (right). The
	# CenterContainer claims the middle space so the logo stays
	# centered between them.
	var title_center := CenterContainer.new()
	title_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_center)
	var logo := TextureRect.new()
	logo.texture = _load_texture(str(UI_ART["logo"]))
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(255, 83)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo = logo
	title_center.add_child(logo)
	top.add_child(_make_icon_button(str(UI_ART["ad"]), AdService.ad_button_text(), _on_ad_button_pressed))
	top.add_child(_make_icon_button(str(UI_ART["recipe"]), "조합식", _open_recipe_book))
	top.add_child(_make_icon_button(str(UI_ART["gallery"]), "타워 도감", _open_gallery))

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
	# chip (stars + difficulty + waves/entrances/gimmick) is overlaid
	# on the art's top-left. Below the art, in a padded inner vbox:
	# stage name, waves + clear status, launch frame — unchanged.
	var preview_panel := PanelContainer.new()
	preview_panel.custom_minimum_size = Vector2(320, 0)
	var preview_sb := DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 12)
	preview_sb.content_margin_left = 0.0
	preview_sb.content_margin_right = 0.0
	preview_sb.content_margin_top = 0.0
	preview_sb.content_margin_bottom = 0.0
	preview_panel.add_theme_stylebox_override("panel", preview_sb)
	main.add_child(preview_panel)
	var preview_vbox := VBoxContainer.new()
	preview_vbox.add_theme_constant_override("separation", 0)
	preview_panel.add_child(preview_vbox)
	# Art wrap: full panel width, min 240 tall, expand-fills the
	# panel height. The TextureRect is COVERED (center crop) so the
	# 1920x1280 art fills the area with no letterboxing.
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
	art_wrap.custom_minimum_size = Vector2(0, 240)
	art_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_wrap.clip_contents = true
	art_margin.add_child(art_wrap)
	_preview_art = TextureRect.new()
	_preview_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_preview_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Feather shader (polish round 2026-11-26): soft-fades the
	# art's edges into the panel. The info chip below is a separate
	# sibling node, so the shader never touches it.
	_preview_art.material = _make_preview_fade_material()
	art_wrap.add_child(_preview_art)
	# Info chip overlaid top-left on the art: drawn stars +
	# difficulty label on the first row, waves / entrances / gimmick
	# below. The chip sizes to its content (see _refresh_preview,
	# which re-measures after every text change); it ignores the
	# mouse so it never blocks clicks on the panel.
	_preview_overlay = PanelContainer.new()
	_preview_overlay.add_theme_stylebox_override("panel", _info_chip_stylebox())
	_preview_overlay.position = Vector2(10, 10)
	_preview_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_wrap.add_child(_preview_overlay)
	var chip_vbox := VBoxContainer.new()
	chip_vbox.add_theme_constant_override("separation", 4)
	chip_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_overlay.add_child(chip_vbox)
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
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
	_preview_overlay_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_vbox.add_child(_preview_overlay_info)
	# Below the art: padded inner vbox — name, waves + status,
	# launch frame, message. Unchanged from before the redesign.
	var lower_margin := MarginContainer.new()
	lower_margin.add_theme_constant_override("margin_left", 12)
	lower_margin.add_theme_constant_override("margin_right", 12)
	lower_margin.add_theme_constant_override("margin_top", 10)
	lower_margin.add_theme_constant_override("margin_bottom", 12)
	preview_vbox.add_child(lower_margin)
	var lower_vbox := VBoxContainer.new()
	lower_vbox.add_theme_constant_override("separation", 10)
	lower_margin.add_child(lower_vbox)
	_preview_name = _make_label()
	_preview_name.add_theme_font_override("font", FONT_KR_BOLD)
	_preview_name.add_theme_font_size_override("font_size", 24)
	_preview_name.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_preview_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lower_vbox.add_child(_preview_name)
	_preview_info = _make_label()
	_preview_info.add_theme_font_size_override("font_size", 17)
	_preview_info.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_preview_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lower_vbox.add_child(_preview_info)
	# Launch button: the v2 golden plaque frame with "출전" rendered
	# by Godot on top (no baked-in text). The frame is 866x288
	# (3.01:1), so at 296px wide it is 98px tall and fills the wrap;
	# the Button itself is a transparent flat button over the whole
	# wrap (empty styleboxes, dark text on the light-gold plaque).
	var launch_wrap := Control.new()
	launch_wrap.custom_minimum_size = Vector2(296, 98)
	# Hover lift + press effect on the wrap (frame + text scale
	# together — hovering only the Button would grow the text
	# without its golden frame). Polish round 2026-11-26.
	_wire_hover(launch_wrap)
	_launch_wrap = launch_wrap
	lower_vbox.add_child(launch_wrap)
	var launch_frame := TextureRect.new()
	launch_frame.texture = _load_texture(str(UI_ART["launch"]))
	launch_frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	launch_frame.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	launch_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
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
	_launch_button = launch_button
	launch_wrap.add_child(launch_button)
	_message_label = _make_label()
	_message_label.add_theme_font_size_override("font_size", 16)
	_message_label.add_theme_color_override("font_color", DesignTokens.WARNING)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lower_vbox.add_child(_message_label)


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
	# call; STRETCH_SCALE so the 920x610 bake fills the map area
	# whatever its real size is.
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
## The panel behind the art is transparent — the island texture IS
## the island — and only carries the drop shadow; selection is the
## elliptical glow TextureRect behind the art. The whole island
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
	# Selection glow behind the art (visible only when selected).
	var glow := TextureRect.new()
	glow.texture = _selection_glow_texture()
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.set_anchors_preset(Control.PRESET_FULL_RECT)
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
	_card_name_labels[sid] = name_l
	_card_state_labels[sid] = state_l
	_card_badge_panels[sid] = badge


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
## chip sits ON the battlefield art, so the stars + text need their
## own readable background (same fill as the name banner, roomier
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
		# Selection highlight: the soft elliptical glow behind the
		# art (fix round 2026-11-26) — no rectangular frame. The
		# panel stylebox never changes on selection, so a state
		# change can never resize an island.
		var glow: TextureRect = _card_glow.get(sid)
		if glow != null:
			glow.visible = (sid == _selected_stage)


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
	_preview_info.text = "%d웨이브 · %s" % [int(s.get("totalWaves", 10)), _stage_state_text(_selected_stage, n)]
	# Info chip on the art (top-left): drawn stars + difficulty
	# label, then waves / entrances / gimmick. Entrance count comes
	# from the stage's own paths in data/stages.json (1/1/1/1/2/2/2/
	# 3/3/3); the gimmick line from its modifiers (see
	# stage_gimmick_text). The chip is NOT in a container, so its
	# size is re-measured here after every text change.
	if _preview_stars != null and _preview_diff_label != null and _preview_overlay_info != null:
		var diff: Array = STAGE_DIFFICULTY.get(n, [1, "보통"])
		_preview_stars.stars = int(diff[0])
		_preview_diff_label.text = str(diff[1])
		var paths: Array = s.get("paths", [])
		var entrances: int = maxi(1, paths.size())
		_preview_overlay_info.text = "%d웨이브 · 입구 %d개\n%s" % [int(s.get("totalWaves", 10)), entrances, stage_gimmick_text(s)]
	if _preview_overlay != null:
		_preview_overlay.size = _preview_overlay.get_combined_minimum_size()


func _refresh_beads() -> void:
	var n: int = _gs.beads_now()
	_beads_label.text = "영혼구슬 %d / 5" % n
	if n >= 5:
		_timer_label.text = "구슬 가득 참"
	else:
		_timer_label.text = "다음 구슬까지 약 %d분" % _gs.minutes_to_next_bead()


# ---------------------------------------------------------------- stage select / launch

func _on_row_gui_input(event: InputEvent, sid: String) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			# Click sound + press effect on the island (polish
			# round 2026-11-26), then select. The press feedback
			# runs even for a locked stage — the click happened.
			_press_feedback(_card_panels.get(sid, null) as Control)
			_select_stage(sid)


func _select_stage(sid: String) -> void:
	var n: int = _gs.stage_number(sid)
	if not _gs.is_stage_unlocked(n):
		_show_message("이전 스테이지를 클리어해야 합니다")
		return
	_selected_stage = sid
	# Island glow/badges update immediately (selection feedback);
	# the preview panel crossfades to the new stage ("스르륵") —
	# it must NOT swap instantly (see _crossfade_preview).
	_refresh_island_states()
	_crossfade_preview(_refresh_preview)
	_show_message("")


func _on_launch_pressed() -> void:
	var sid: String = _selected_stage
	var n: int = _gs.stage_number(sid)
	if not _gs.is_stage_unlocked(n):
		_show_message("이전 스테이지를 클리어해야 합니다")
		return
	if _gs.beads_now() < 1:
		_show_message("영혼구슬이 부족합니다 (광고를 보거나 기다리세요)")
		return
	if _gs.launch_stage(sid):
		get_tree().change_scene_to_file("res://scenes/main.tscn")
	else:
		_show_message("출전할 수 없습니다")


# ---------------------------------------------------------------- ad test dialog

func _build_ad_dialog() -> void:
	_ad_dialog = Control.new()
	_ad_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ad_dialog.visible = false
	add_child(_ad_dialog)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ad_dialog.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ad_dialog.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.BRASS, 1, 12))
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)
	var title_l: Label = _make_label()
	title_l.add_theme_font_override("font", FONT_KR_BOLD)
	title_l.add_theme_font_size_override("font_size", 22)
	title_l.text = AdService.test_dialog_title()
	vbox.add_child(title_l)
	var body_l: Label = _make_label()
	body_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_l.text = AdService.test_dialog_body()
	vbox.add_child(body_l)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(buttons)
	var cancel_btn: Button = _make_button("닫기")
	cancel_btn.pressed.connect(func() -> void: _ad_dialog.visible = false)
	buttons.add_child(cancel_btn)
	var confirm_btn: Button = _make_button("구슬 받기 (테스트)", true)
	confirm_btn.pressed.connect(_on_ad_confirm)
	buttons.add_child(confirm_btn)


func _on_ad_button_pressed() -> void:
	if AdService.real_ads_available():
		# Real AdMob path (not wired yet — M3 mobile work).
		return
	_ad_dialog.visible = true


func _on_ad_confirm() -> void:
	_ad_dialog.visible = false
	var before: int = _gs.beads_now()
	_gs.grant_bead_ad()
	_refresh_beads()
	if _gs.beads_now() > before:
		_show_message("테스트 광고: 영혼구슬 +1")
	else:
		_show_message("영혼구슬이 가득 찼습니다")


# ---------------------------------------------------------------- recipe book overlay

func _build_recipe_overlay() -> void:
	_recipe_overlay = Control.new()
	_recipe_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_recipe_overlay.visible = false
	add_child(_recipe_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_recipe_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_recipe_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(980, 620)
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.BRASS, 1, 12))
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title_l: Label = _make_label()
	title_l.add_theme_font_override("font", FONT_KR_BOLD)
	title_l.add_theme_font_size_override("font_size", 24)
	title_l.text = "조합식"
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_l)
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(func() -> void: _recipe_overlay.visible = false)
	header.add_child(close_btn)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_recipe_vbox = VBoxContainer.new()
	_recipe_vbox.add_theme_constant_override("separation", 6)
	_recipe_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_recipe_vbox)


func _open_recipe_book() -> void:
	# Show first: the static (UPDATE_ONCE) previews render their one
	# frame only once visible, so the overlay must be visible before
	# the rows are built on first open.
	_recipe_overlay.visible = true
	if not _recipe_built:
		_build_recipe_rows()
		_recipe_built = true


func _build_recipe_rows() -> void:
	for r in data.recipes:
		var result_id: String = str(r.get("resultId", ""))
		var result_def: Dictionary = data.tower(result_id)
		# Proposed towers (3-G, 3-H, 4-G, 4-H, 5-E, 5-F) are deferred
		# to the balancing stage: excluded from the recipe book.
		if str(result_def.get("status", "")) == "proposed":
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var first_preview: bool = true
		for ing in r.get("ingredients", []):
			var ing_def: Dictionary = data.tower(str(ing.get("towerId", "")))
			if ing_def.is_empty():
				continue
			var count: int = int(ing.get("count", 1))
			for i in range(count):
				if not first_preview:
					row.add_child(_make_symbol_label("+"))
				first_preview = false
				var pv := BenchPreview.new()
				row.add_child(pv)
				pv.setup_static(ing_def)
		row.add_child(_make_symbol_label("="))
		if _gs.discovered_recipes.has(result_id):
			var pv2 := BenchPreview.new()
			row.add_child(pv2)
			pv2.setup_static(result_def)
			var nm: Label = _make_label()
			nm.text = str(result_def.get("name", result_id))
			nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(nm)
		else:
			var pv3 := BenchPreview.new()
			row.add_child(pv3)
			pv3.setup_silhouette(result_def)
			var q: Label = _make_label()
			q.add_theme_font_override("font", FONT_KR_BOLD)
			q.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
			q.text = "???"
			q.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(q)
		_recipe_vbox.add_child(row)


# ---------------------------------------------------------------- tower gallery overlay

func _build_gallery_overlay() -> void:
	_gallery_overlay = Control.new()
	_gallery_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery_overlay.visible = false
	add_child(_gallery_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gallery_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(1080, 640)
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.BRASS, 1, 12))
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)
	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title_l: Label = _make_label()
	title_l.add_theme_font_override("font", FONT_KR_BOLD)
	title_l.add_theme_font_size_override("font_size", 24)
	title_l.text = "타워 도감"
	header.add_child(title_l)
	_gallery_count_label = _make_label()
	_gallery_count_label.add_theme_font_size_override("font_size", 17)
	_gallery_count_label.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_gallery_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_gallery_count_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(func() -> void: _gallery_overlay.visible = false)
	header.add_child(close_btn)
	var hint: Label = _make_label()
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	hint.text = "타워를 한 번이라도 얻으면(소환·융합) 도감에 해금됩니다"
	vbox.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_gallery_grid = GridContainer.new()
	_gallery_grid.columns = 5
	_gallery_grid.add_theme_constant_override("h_separation", 10)
	_gallery_grid.add_theme_constant_override("v_separation", 10)
	_gallery_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_gallery_grid)


func _open_gallery() -> void:
	# Same visibility-first rule as the recipe book: static previews
	# render their one frame only once visible.
	_gallery_overlay.visible = true
	if not _gallery_built:
		_build_gallery_rows()
		_gallery_built = true
	else:
		_refresh_gallery_states()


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


## One gallery card. Locked cards show a black silhouette + "???" and
## no name or stats; unlocked cards show the illustration (or the 3D
## model when no illustration exists) plus name, tier and element.
func _build_gallery_card(tid: String) -> PanelContainer:
	var tdef: Dictionary = data.tower(tid)
	var unlocked: bool = _gs.obtained_towers.has(tid)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(196, 0)
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 8))
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)
	# Image area: slate background so a black silhouette reads clearly.
	var img_box := PanelContainer.new()
	img_box.custom_minimum_size = Vector2(180, 150)
	img_box.add_theme_stylebox_override("panel", DesignTokens.stylebox(Color(0.23, 0.26, 0.33), DesignTokens.OUTLINE, 1, 6))
	vbox.add_child(img_box)
	var art_stem: String = str(TOWER_ART.get(tid, ""))
	if art_stem != "":
		var tex_path: String = "res://assets/art/towers/%s.webp" % art_stem
		if not unlocked:
			tex_path = "res://assets/art/towers/sil_%s.png" % art_stem
		var tex: Texture2D = _load_texture(tex_path)
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(180, 150)
		img_box.add_child(tr)
	else:
		var pv := BenchPreview.new()
		img_box.add_child(pv)
		if unlocked:
			pv.setup_static(tdef)
		else:
			pv.setup_silhouette(tdef)
		pv.custom_minimum_size = Vector2(180, 150)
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
		var dt: String = str(DAMAGE_TYPE_KR.get(str(tdef.get("damageType", "none")), "보조"))
		var role: String = str(ROLE_KR.get(str(tdef.get("role", "dealer")), "공격"))
		sub_l.text = "%d티어 · %s · %s" % [int(tdef.get("tier", 1)), dt, role]
	else:
		name_l.text = "???"
		sub_l.text = "미해금"
		name_l.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	panel.set_meta("tower_id", tid)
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
