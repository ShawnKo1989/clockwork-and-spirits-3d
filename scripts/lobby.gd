class_name Lobby
extends Control
## M3 lobby — WORLD-MAP redesign (2026-11-26, ref: world-map lobby
## image): the 10 stages are terrain islands along one winding dotted
## path — bottom row left->right (1-4), middle row right->left (5-7),
## top row left->right (8-10), final stage top-right. Cleared islands
## get a green check + gold 클리어 banner, locked islands a lock +
## chains look (dimmed art), the selected island a glowing brass
## frame. Stage names/waves come from data/stages.json — never from
## the AI reference image (its stage labels are garbled). Right panel
## previews the selected stage; the big golden 출전 button sits at
## its bottom. Bright 2D UI — the lobby stays 2D art, only the
## battle is 3D. Built in code like battle.gd (same helpers, same
## explicit Korean fonts, same DesignTokens). Art lives in
## res://assets/art/ (copied from the 2D mockup; binary files,
## carried by the web-export zip — see assets/art/README.md, they
## are NOT in the GitHub snapshot push).

const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
# Explicit preload (not the global class name): a fresh class_name needs
# the editor's global class cache to be rebuilt, and headless runs do
# not reliably refresh it — the preload resolves either way.
const AdService = preload("res://scripts/ad_service.gd")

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

## World-map layout (design size 800x544): serpentine path, bottom
## row left->right, middle row right->left, top row left->right.
## Island height 165 is a tight fit on purpose: NotoSansKR's line
## height is ~3x the font size (13px font -> 39px line), so the
## stacked art + name + badge only just fits — see _island_stylebox.
const ISLAND_SIZE := Vector2(152, 165)
const ISLAND_POS: Dictionary = {
	"stage-1": Vector2(8, 372), "stage-2": Vector2(178, 356),
	"stage-3": Vector2(348, 380), "stage-4": Vector2(518, 364),
	"stage-5": Vector2(628, 185), "stage-6": Vector2(448, 188),
	"stage-7": Vector2(268, 180), "stage-8": Vector2(268, 4),
	"stage-9": Vector2(448, 16), "stage-10": Vector2(628, 2),
}
## Small deterministic rotation per island (degrees, index = stage
## number): +/-2 deg max. Rows are nudged apart in ISLAND_POS so the
## rotated corners (max ~2.7px overhang) never touch a neighbour row.
const ISLAND_ANGLES: Array = [
	0.0, -2.0, 1.5, -1.5, 2.0, -2.0, 1.5, -1.0, 2.0, -1.0, 1.0,
]


## Dotted route line connecting the island centers, drawn behind
## the islands. Dots are drawn in _draw (no textures needed).
class MapPath:
	extends Control
	var points: PackedVector2Array = PackedVector2Array()
	var dot_color: Color = Color(0.98, 0.83, 0.45, 1.0)

	func set_points(p: PackedVector2Array) -> void:
		points = p
		queue_redraw()

	func _draw() -> void:
		if points.size() < 2:
			return
		for i in range(points.size() - 1):
			var a: Vector2 = points[i]
			var b: Vector2 = points[i + 1]
			var steps: int = int(a.distance_to(b) / 24.0)
			for s in range(steps + 1):
				var t: float = float(s) / float(maxi(steps, 1))
				var p: Vector2 = a.lerp(b, t)
				draw_circle(p, 5.0, dot_color)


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


## Soul Bead orb (fix 4): a small glowing orb drawn inside the
## beads panel's own _draw — no new canvas item, no new draw call.
## The panel stylebox's left content margin is widened (40px) so the
## label row starts right of the orb.
class BeadsPanel:
	extends PanelContainer

	func _draw() -> void:
		var c := Vector2(19.0, size.y * 0.5)
		var soul := DesignTokens.SOUL
		draw_circle(c, 13.0, Color(soul.r, soul.g, soul.b, 0.22))
		draw_circle(c, 7.0, soul)
		draw_circle(c + Vector2(-2.0, -2.5), 2.4, Color.WHITE)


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
		# One zigzag polyline (a single draw call) along the diagonal:
		# reads as a chain draped across the island. Per-primitive
		# circles/arcs would cost ~13 calls per island and blow the
		# <200 draw-call budget.
		var chain := Color(0.72, 0.66, 0.48, 0.95)
		var a := Vector2(10.0, 10.0)
		var b := Vector2(size.x - 10.0, size.y - 10.0)
		var dir: Vector2 = (b - a).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var pts := PackedVector2Array()
		var links: int = 8
		for i in range(links + 1):
			var t: float = float(i) / float(links)
			var off: float = 4.0 if i % 2 == 0 else -4.0
			if i == 0 or i == links:
				off = 0.0
			pts.append(a.lerp(b, t) + perp * off)
		draw_polyline(pts, chain, 2.5, true)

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
var _card_name_labels: Dictionary = {} # stage id -> Label
var _card_state_labels: Dictionary = {} # stage id -> Label (badge text)
var _card_badge_panels: Dictionary = {} # stage id -> PanelContainer (badge bg)
var _preview_art: TextureRect = null
var _preview_name: Label = null
var _preview_info: Label = null
var _selected_stage: String = "stage-1"
var _refresh_timer: float = 0.0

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


## Tight-margin styleboxes for island nodes: the default
## DesignTokens.stylebox margins (12/6) plus NotoSansKR's tall line
## height (13px font -> 39px line) would make islands ~197px tall
## and overlap on the map. Both builders must use these helpers so
## a state/selection change never resizes an island.
func _island_stylebox(bg: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = DesignTokens.stylebox(bg, border, border_width, 10)
	# Edge-to-edge art (fix 1a): no inner padding at the top/left/right,
	# so the island art fills the full panel width; only a 4px bottom
	# margin remains. Soft drop shadow (fix 1d).
	sb.content_margin_left = 0.0
	sb.content_margin_right = 0.0
	sb.content_margin_top = 0.0
	sb.content_margin_bottom = 4.0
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


## Stage art: 2D lobby previews for stages 1-4, isometric battlefield
## art for stages 5-10 (no dedicated 2D previews exist for 5-10).
func _stage_art_path(n: int) -> String:
	if n >= 1 and n <= 4:
		return "res://assets/art/stages/preview-stage%d.webp" % n
	return "res://assets/art/stages/bg-stage%d.webp" % n


func _load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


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
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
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
	var beads_panel := BeadsPanel.new()
	var beads_sb: StyleBoxFlat = DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 8)
	# Left margin widened so the drawn orb (fix 4, center x=19, r=13)
	# has room and the label row starts right of it.
	beads_sb.content_margin_left = 40.0
	beads_panel.add_theme_stylebox_override("panel", beads_sb)
	beads_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(beads_panel)
	var beads_row := HBoxContainer.new()
	beads_row.add_theme_constant_override("separation", 12)
	beads_panel.add_child(beads_row)
	_beads_label = _make_label()
	_beads_label.add_theme_font_override("font", FONT_KR_BOLD)
	_beads_label.add_theme_font_size_override("font_size", 20)
	_beads_label.add_theme_color_override("font_color", DesignTokens.SOUL)
	beads_row.add_child(_beads_label)
	_timer_label = _make_label()
	_timer_label.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	beads_row.add_child(_timer_label)
	var title_vbox := VBoxContainer.new()
	title_vbox.add_theme_constant_override("separation", 0)
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_vbox)
	var title: Label = _make_label()
	title.add_theme_font_override("font", FONT_KR_BOLD)
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	title.text = "태엽과 정령"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_vbox.add_child(title)
	var subtitle: Label = _make_label()
	subtitle.add_theme_font_size_override("font_size", 16)
	subtitle.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	subtitle.text = "융합 타워 디펜스"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_vbox.add_child(subtitle)
	var ad_button: Button = _make_button(AdService.ad_button_text())
	ad_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ad_button.pressed.connect(_on_ad_button_pressed)
	top.add_child(ad_button)
	var recipe_button: Button = _make_button("조합식")
	recipe_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	recipe_button.pressed.connect(_open_recipe_book)
	top.add_child(recipe_button)
	var gallery_button: Button = _make_button("타워 도감")
	gallery_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gallery_button.pressed.connect(_open_gallery)
	top.add_child(gallery_button)

	# Main area: world map (left) + selected-stage preview (right).
	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 16)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(main)
	_build_world_map(main)

	# Selected stage preview panel (right) with the big launch button.
	var preview_panel := PanelContainer.new()
	preview_panel.custom_minimum_size = Vector2(400, 0)
	preview_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 12))
	main.add_child(preview_panel)
	var preview_vbox := VBoxContainer.new()
	preview_vbox.add_theme_constant_override("separation", 10)
	preview_panel.add_child(preview_vbox)
	_preview_art = TextureRect.new()
	_preview_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_preview_art.custom_minimum_size = Vector2(376, 200)
	_preview_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_vbox.add_child(_preview_art)
	_preview_name = _make_label()
	_preview_name.add_theme_font_override("font", FONT_KR_BOLD)
	_preview_name.add_theme_font_size_override("font_size", 24)
	_preview_name.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_preview_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_vbox.add_child(_preview_name)
	_preview_info = _make_label()
	_preview_info.add_theme_font_size_override("font_size", 17)
	_preview_info.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_preview_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_vbox.add_child(_preview_info)
	var launch_button: Button = _make_button("출전", true)
	launch_button.custom_minimum_size = Vector2(0, 56)
	launch_button.add_theme_font_size_override("font_size", 24)
	launch_button.pressed.connect(_on_launch_pressed)
	preview_vbox.add_child(launch_button)
	_message_label = _make_label()
	_message_label.add_theme_font_size_override("font_size", 16)
	_message_label.add_theme_color_override("font_color", DesignTokens.WARNING)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_vbox.add_child(_message_label)


## World map: dark map frame holding the dotted route + the 10
## stage islands at their ISLAND_POS spots.
func _build_world_map(parent: Control) -> void:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(800, 544)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_theme_stylebox_override("panel", DesignTokens.stylebox(Color(0.03, 0.05, 0.09, 0.55), DesignTokens.OUTLINE, 1, 12))
	parent.add_child(frame)
	var map_area := Control.new()
	map_area.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(map_area)
	# Dotted path behind the islands, through island centers.
	_map_path = MapPath.new()
	_map_path.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_path.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_area.add_child(_map_path)
	var centers := PackedVector2Array()
	for s in data.stages:
		var sid: String = str(s.get("id", ""))
		var pos: Vector2 = ISLAND_POS.get(sid, Vector2.ZERO)
		centers.append(pos + ISLAND_SIZE * 0.5)
		_build_stage_card(s, map_area, pos)
	_map_path.set_points(centers)


## One stage island on the world map: its own stage art, name, and
## a state badge (gold 클리어 banner / 출전 가능 / 잠김 with a drawn
## padlock). Positioned absolutely at `pos` inside the map area.
## The art is edge-to-edge (full 152px panel width, zero side/top
## margins — see _island_stylebox) with large rounded corners from
## _rounded_island_texture, and the whole island carries a small
## deterministic rotation (ISLAND_ANGLES, pivot at panel center).
func _build_stage_card(s: Dictionary, parent: Control, pos: Vector2) -> void:
	var sid: String = str(s.get("id", ""))
	var n: int = _gs.stage_number(sid)
	var panel := PanelContainer.new()
	panel.position = pos
	panel.size = ISLAND_SIZE
	panel.pivot_offset = ISLAND_SIZE * 0.5
	panel.rotation = deg_to_rad(float(ISLAND_ANGLES[n]))
	panel.add_theme_stylebox_override("panel", _island_stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1))
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	panel.add_child(vbox)
	var art := IslandArt.new()
	art.texture = _rounded_island_texture(_stage_art_path(n))
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.custom_minimum_size = Vector2(152, 72)
	vbox.add_child(art)
	var name_l: Label = _make_label()
	name_l.add_theme_font_override("font", FONT_KR_BOLD)
	name_l.add_theme_font_size_override("font_size", 13)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.clip_text = true
	name_l.text = "%d. %s" % [n, str(s.get("name", sid))]
	vbox.add_child(name_l)
	var badge := LockBadge.new()
	badge.add_theme_stylebox_override("panel", _badge_stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE))
	vbox.add_child(badge)
	var state_l: Label = _make_label()
	state_l.add_theme_font_override("font", FONT_KR_BOLD)
	state_l.add_theme_font_size_override("font_size", 12)
	state_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_child(state_l)
	panel.gui_input.connect(_on_row_gui_input.bind(sid))
	parent.add_child(panel)
	_card_panels[sid] = panel
	_card_art[sid] = art
	_card_name_labels[sid] = name_l
	_card_state_labels[sid] = state_l
	_card_badge_panels[sid] = badge


## Island art with large rounded corners (fix 1b, island art ONLY —
## the right preview panel art stays rectangular). The mask is applied
## in image space to the corners of the STRETCH_KEEP_ASPECT_COVERED
## visible rect (source aspects vary 1.5-4.0 vs the 152x72 target, so
## masking the raw image corners would be cropped away). Only the
## corner quadrants are touched, so the load-time cost is small.
func _rounded_island_texture(path: String) -> Texture2D:
	var tex: Texture2D = _load_texture(path)
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null:
		return tex
	img = img.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	var target := Vector2(152, 72)
	var scale: float = maxf(target.x / float(w), target.y / float(h))
	var vis := Vector2(target.x / scale, target.y / scale)
	var off := Vector2((float(w) - vis.x) * 0.5, (float(h) - vis.y) * 0.5)
	var r: float = 14.0 / scale # 14 display px corner radius
	var r2: float = r * r
	var r1: float = r - 1.0
	var r1sq: float = r1 * r1
	# Corner arc centers, in image space (visible rect's corners).
	var centers: Array = [
		Vector2(off.x + r, off.y + r),
		Vector2(off.x + vis.x - r, off.y + r),
		Vector2(off.x + r, off.y + vis.y - r),
		Vector2(off.x + vis.x - r, off.y + vis.y - r),
	]
	# Quadrant bounds per corner: (x0, y0, x_step, y_step) toward the
	# image corner from the arc center.
	var quads: Array = [
		[Vector2(off.x, off.y), Vector2(1, 1)],
		[Vector2(off.x + vis.x, off.y), Vector2(-1, 1)],
		[Vector2(off.x, off.y + vis.y), Vector2(1, -1)],
		[Vector2(off.x + vis.x, off.y + vis.y), Vector2(-1, -1)],
	]
	for ci in range(4):
		var c: Vector2 = centers[ci]
		var q: Array = quads[ci]
		var start: Vector2 = q[0]
		var step: Vector2 = q[1]
		var steps: int = int(ceil(r)) + 1
		for j in range(steps):
			for i in range(steps):
				var x: int = int(start.x) + int(step.x) * i
				var y: int = int(start.y) + int(step.y) * j
				if x < 0 or y < 0 or x >= w or y >= h:
					continue
				var dx: float = (float(x) + 0.5) - c.x
				var dy: float = (float(y) + 0.5) - c.y
				var d2: float = dx * dx + dy * dy
				if d2 <= r1sq:
					continue # Fully inside: stays opaque.
				var px: Color = img.get_pixel(x, y)
				if d2 >= r2:
					px.a = 0.0
				else:
					px.a *= clampf(r - sqrt(d2), 0.0, 1.0)
				img.set_pixel(x, y, px)
	return ImageTexture.create_from_image(img)


func _stage_state_text(sid: String, n: int) -> String:
	if not _gs.is_stage_unlocked(n):
		return "잠김" # No emoji: the 🔒 glyph renders as a missing-glyph
		# circle in NotoSansKR — the lock is drawn by LockBadge instead.
	if _gs.cleared_stages.has(sid):
		return "✓ 클리어"
	return "출전 가능"


func _refresh_stage_rows() -> void:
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
				art.modulate = Color(0.35, 0.35, 0.4)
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
		# Selection highlight: glowing brass frame on the selected island.
		if sid == _selected_stage:
			var sel_sb: StyleBoxFlat = _island_stylebox(DesignTokens.SURFACE, DesignTokens.BRASS, 3)
			sel_sb.shadow_color = Color(0.91, 0.737, 0.416, 0.45)
			sel_sb.shadow_size = 12
			panel.add_theme_stylebox_override("panel", sel_sb)
		else:
			panel.add_theme_stylebox_override("panel", _island_stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1))
	_refresh_preview()


func _refresh_preview() -> void:
	if _preview_art == null:
		return
	var s: Dictionary = data.stage(_selected_stage)
	if s.is_empty():
		return
	var n: int = _gs.stage_number(_selected_stage)
	_preview_art.texture = _load_texture(_stage_art_path(n))
	if not _gs.is_stage_unlocked(n):
		_preview_art.modulate = Color(0.35, 0.35, 0.4)
	else:
		_preview_art.modulate = Color.WHITE
	_preview_name.text = "%d. %s" % [n, str(s.get("name", _selected_stage))]
	_preview_info.text = "%d웨이브 · %s" % [int(s.get("totalWaves", 10)), _stage_state_text(_selected_stage, n)]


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
			_select_stage(sid)


func _select_stage(sid: String) -> void:
	var n: int = _gs.stage_number(sid)
	if not _gs.is_stage_unlocked(n):
		_show_message("이전 스테이지를 클리어해야 합니다")
		return
	_selected_stage = sid
	_refresh_stage_rows()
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
