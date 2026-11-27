class_name SettingsPanel
extends Control
## Shared settings panel (2026-11-26, ch. 33) — ONE implementation,
## two entry points: the lobby gear button and the battle HUD gear
## button both open THIS panel. Three toggles, all persisted in
## user://save.json via GameState (the single source of truth):
##   (1) 배경음악 (BGM) on/off — lobby music; battle has no BGM, the
##       flag is still persisted there and applies back in the lobby.
##   (2) 효과음 (SFX) on/off — SoundManager mute, immediate.
##   (3) 일반몹 체력바 표시 on/off, default ON — normal mobs' small
##       3D HP bars only; the boss HUD bar is never affected.
## The panel writes the flags + save_game itself, then emits one
## signal per toggle so the OWNER applies the immediate effect
## (lobby: start/stop BGM; battle: mute/unmute SFX, show/hide live
## HP bars). Battle does not connect bgm_changed — it has no BGM.
## Hidden by default (visible=false costs 0 draw calls); the dim
## ColorRect blocks clicks from reaching the scene behind it.
##
## REDESIGN 2026-11-27 (reference:
## user/media_library/image/Gemini_Generated_Image_h9x5v7h9x5v7h9x5.jpg):
## dark warm panel + generated ornate gold clockwork frame
## (assets/art/lobby-ui/settings-frame.png, landscape, gear clusters
## at the corners — the lobby's portrait panel-border-frame.png was
## tried first as a NinePatchRect and REJECTED: on a 660-wide panel
## its centered top sunburst stretches ~3.2x wide and its side
## diamonds squash ~28% vertically, see /tmp/ninepatch_sim_640x500.png),
## gold "설정" title flanked by small gears, three dark plaque rows
## with gold trim and pointed ends, code-drawn toggle pills (OFF dark
## pill, knob left with "꺼짐"; ON green glowing pill, knob right
## with "켜짐"), the exact HP-bar note, and a dark-plaque "닫기"
## button (lobby _make_dark_plaque_button style, replicated here —
## this class is standalone, it cannot call lobby code).
## The frame texture is optional at runtime: if it fails to load the
## panel falls back to a flat warm panel with a 2px brass border.
## LOGIC UNCHANGED by the redesign: the three flags, persistence,
## migration, signals, and immediate apply are exactly as shipped.
##
## LAYOUT NOTE — font metrics differ between headless and real GL:
## NotoSansKR's line box measures 3x the font size headless
## (get_height(18) = 54) but ~1.5x in a real GL render (measured
## off the Xvfb renders: an 18px label is a 27px box). The panel is
## therefore NOT a fixed size: its width is fixed (918) and its
## height follows the content, so it is centered and complete in
## both regimes; the frame is a root child laid out from the panel's
## actual rect (lobby _layout_preview_frame pattern) and stretches
## to fit. Sizes below are tuned for the REAL render (~1.5x boxes);
## headless the panel is taller and the frame stretches more, which
## no render ever shows.

signal bgm_changed(on: bool)
signal sfx_changed(on: bool)
signal hp_bars_changed(on: bool)

const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
const FRAME_TEX_PATH := "res://assets/art/lobby-ui/settings-frame.png"
const GEAR_PATH := "res://assets/art/gallery/gear-corner.png"

## Fixed panel width (design 1280x720); height follows the content.
const PANEL_WIDTH := 918.0
## Content margins inside the panel: 56px sides clear the frame's
## corner gear clusters and side diamonds (measured off the frame
## texture at display scale); 64px top clears the trimmed sunburst;
## 72px bottom clears the bottom-center diamond (it rises 9% of the
## panel height above the bottom edge).
const PANEL_MARGIN_LEFT := 56.0
const PANEL_MARGIN_RIGHT := 56.0
const PANEL_MARGIN_TOP := 64.0
const PANEL_MARGIN_BOTTOM := 72.0

## Frame geometry (measured off settings-frame.png, 1646x1127, after
## the sunburst-ray trim — see the GDD ch. 33 addendum): the thin
## gold lines sit at x 25 / 1619 and y 57 / 1100 inside the texture,
## so the texture rect is expanded outward by exactly those insets
## and the lines land ON the panel edge (same trick as the lobby's
## FRAME_LINE_INSET_TOP_LEFT / _BOTTOM_RIGHT). At the real-render
## panel size (918x~595) the fitted frame is ~947x656, ~1% stretch.
const FRAME_TEX_SIZE := Vector2(1646, 1127)
const FRAME_LINE_INSET_LEFT := 25.0
const FRAME_LINE_INSET_TOP := 57.0
const FRAME_LINE_INSET_RIGHT := 26.0
const FRAME_LINE_INSET_BOTTOM := 26.0
## The generated frame's gold is darker than the lobby plaque
## (opaque-pixel mean 114,91,59 vs plaque 204,170,104) — the tint
## lifts brightness ~15% and warms it into the brass family.
const FRAME_TINT := Color(1.15, 1.08, 0.92)

## Warm dark panel gradient (sampled from the reference panel):
## top #2E2113, mid #241A0E, bottom #171006.
const PANEL_GRAD_TOP := Color(0.180, 0.129, 0.075)
const PANEL_GRAD_MID := Color(0.141, 0.102, 0.055)
const PANEL_GRAD_BOTTOM := Color(0.090, 0.063, 0.024)
const PANEL_FALLBACK_BG := Color(0.10, 0.08, 0.05)
## Row label gold (reference plaque text) and note gold.
const LABEL_GOLD := Color(0.93, 0.83, 0.60)
const NOTE_GOLD := Color(0.78, 0.68, 0.45)

var _gs: Node = null
var _bgm_btn: TogglePill = null
var _sfx_btn: TogglePill = null
var _hp_btn: TogglePill = null
var _panel: PanelContainer = null
var _frame: TextureRect = null


## Toggle pill: a self-drawn capsule switch (Control, not a Button —
## a Button subclass would need its native face suppressed, and the
## tests only need .text + a pressed signal, both kept here).
## OFF: dark pill, knob left with gold "꺼짐", dim "켬" ghost on the
## right of the track. ON: green glowing pill, mint "켜짐" on the left
## of the track, knob right. Matches the reference crops.
class TogglePill:
	extends Control
	signal pressed
	const PILL_SIZE := Vector2(176, 54)
	const KNOB_SIZE := Vector2(84, 44)
	const TRACK_OFF_BG := Color(0.15, 0.13, 0.10)
	const TRACK_OFF_BORDER := Color(0.55, 0.47, 0.30)
	const TRACK_ON_BG := Color(0.10, 0.36, 0.22)
	const TRACK_ON_BORDER := Color(0.45, 0.90, 0.60)
	const TRACK_ON_GLOW := Color(0.20, 0.80, 0.45)
	const TEXT_ON := Color(0.62, 0.98, 0.78)
	const TEXT_GHOST := Color(0.55, 0.48, 0.36, 0.55)
	const KNOB_BG := Color(0.34, 0.33, 0.31)
	const KNOB_BORDER := Color(0.60, 0.55, 0.46)
	const FONT_SIZE := 19
	var font: Font = null
	var text: String = "켜짐":
		set(v):
			text = v
			queue_redraw()
	var is_on: bool = true:
		set(v):
			is_on = v
			queue_redraw()
	var _hovered: bool = false
	var _held: bool = false

	func _init() -> void:
		custom_minimum_size = PILL_SIZE
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _ready() -> void:
		mouse_entered.connect(func() -> void: _hovered = true; queue_redraw())
		mouse_exited.connect(func() -> void: _hovered = false; queue_redraw())

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_held = true
				queue_redraw()
			elif _held:
				_held = false
				queue_redraw()
				if get_global_rect().has_point((event as InputEventMouseButton).global_position):
					pressed.emit()

	func _rounded(bg: Color, radius: float, border_col: Color = Color(0, 0, 0, 0), border_w: int = 0) -> StyleBoxFlat:
		# One stylebox draws bg + border together (one draw call) —
		# the panel must stay cheap: the lobby with the panel open
		# has to stay under 200 draw calls.
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.set_corner_radius_all(int(radius))
		sb.draw_center = true
		if border_w > 0:
			sb.border_color = border_col
			sb.set_border_width_all(border_w)
		return sb

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var r: float = h * 0.5
		var track := Rect2(Vector2.ZERO, size)
		if is_on:
			# One soft green halo shell outside the track.
			draw_style_box(_rounded(Color(TRACK_ON_GLOW, 0.16), r + 4.0), track.grow(4.0))
		var track_bg: Color = TRACK_ON_BG if is_on else TRACK_OFF_BG
		if _held:
			track_bg = track_bg.darkened(0.25)
		var border_col: Color = TRACK_ON_BORDER if is_on else TRACK_OFF_BORDER
		if _hovered:
			border_col = border_col.lerp(Color.WHITE, 0.20)
		draw_style_box(_rounded(track_bg, r, border_col, 2), track)
		# Knob: metallic grey capsule, left when OFF, right when ON.
		var knob_x: float = 5.0 if not is_on else w - 5.0 - KNOB_SIZE.x
		var knob := Rect2(Vector2(knob_x, 5.0), KNOB_SIZE)
		draw_style_box(_rounded(KNOB_BG, KNOB_SIZE.y * 0.5, KNOB_BORDER, 1), knob)
		if font == null:
			return
		# Text: OFF puts "꺼짐" inside the knob + a dim "켬" ghost on
		# the track's right side; ON puts "켜짐" on the track's left.
		var ascent: float = font.get_ascent(FONT_SIZE)
		var descent: float = font.get_descent(FONT_SIZE)
		var baseline: float = h * 0.5 + (ascent - descent) * 0.5
		if is_on:
			draw_string(font, Vector2(5.0, baseline), "켜짐", HORIZONTAL_ALIGNMENT_CENTER, KNOB_SIZE.x + 5.0, FONT_SIZE, TEXT_ON)
		else:
			draw_string(font, Vector2(5.0, baseline), "꺼짐", HORIZONTAL_ALIGNMENT_CENTER, KNOB_SIZE.x, FONT_SIZE, DesignTokens.BRASS_LIGHT)
			draw_string(font, Vector2(w - 5.0 - (KNOB_SIZE.x - 5.0), baseline), "켬", HORIZONTAL_ALIGNMENT_CENTER, KNOB_SIZE.x - 5.0, FONT_SIZE, TEXT_GHOST)


## Dark plaque row: warm dark body + 1px brass border + small brass
## diamonds at the mid-left / mid-right ends (the reference rows'
## pointed ends). Content is a plain HBox child (label + pill).
class PlaqueRow:
	extends Control
	const ROW_BG := Color(0.13, 0.10, 0.07)
	const ROW_BORDER := Color(0.788, 0.592, 0.247) # DesignTokens.BRASS
	var _body_sb: StyleBoxFlat = null

	func _init() -> void:
		# 66 = 54px pill + 6px top/bottom breathing room (the 20px
		# label's real-render line box is 30, so the pill drives it).
		custom_minimum_size = Vector2(0, 66)
		# One stylebox draws bg + border together (one draw call) —
		# the panel must stay cheap: the lobby with the panel open
		# has to stay under 200 draw calls.
		_body_sb = StyleBoxFlat.new()
		_body_sb.bg_color = ROW_BG
		_body_sb.border_color = ROW_BORDER
		_body_sb.set_border_width_all(1)
		_body_sb.set_corner_radius_all(8)

	func _diamond(c: Vector2) -> void:
		# Solid brass diamond (the reference rows' pointed ends) —
		# no outline stroke, one polygon draw per end.
		var pts := PackedVector2Array([
			c + Vector2(-7, 0), c + Vector2(0, -9),
			c + Vector2(7, 0), c + Vector2(0, 9),
		])
		draw_colored_polygon(pts, ROW_BORDER)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_style_box(_body_sb, r)
		_diamond(Vector2(0, size.y * 0.5))
		_diamond(Vector2(size.x, size.y * 0.5))


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	# Full-rect via anchors AND offsets (not set_anchors_preset
	# alone: called in _ready, after entering the tree, that preset
	# kept the then-current 0x0 rect as negative offsets, so the
	# panel stayed 0x0 and rendered top-left instead of centered).
	_fit_full_rect(self)
	visible = false
	# Dim backdrop: blocks clicks to the scene behind the panel.
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	_fit_full_rect(dim)
	add_child(dim)
	var center := CenterContainer.new()
	_fit_full_rect(center)
	add_child(center)
	# The panel is the CenterContainer's DIRECT child (like the old
	# panel): the container centers it whatever height the content
	# needs, in both font-metric regimes (see the layout note).
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	center.add_child(_panel)
	var frame_tex: Texture2D = null
	if ResourceLoader.exists(FRAME_TEX_PATH):
		frame_tex = load(FRAME_TEX_PATH) as Texture2D
	if frame_tex != null:
		_panel.add_theme_stylebox_override("panel", _gradient_stylebox())
	else:
		# Missing frame art: flat warm panel + 2px brass border,
		# never a broken panel (same fallback rule as the lobby).
		_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(PANEL_FALLBACK_BG, DesignTokens.BRASS, 2, 10))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", int(PANEL_MARGIN_LEFT))
	margin.add_theme_constant_override("margin_right", int(PANEL_MARGIN_RIGHT))
	margin.add_theme_constant_override("margin_top", int(PANEL_MARGIN_TOP))
	margin.add_theme_constant_override("margin_bottom", int(PANEL_MARGIN_BOTTOM))
	_panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	margin.add_child(box)
	# Title: small gears flanking gold "설정" (reference title).
	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 12)
	box.add_child(title_row)
	title_row.add_child(_gear_icon(32.0))
	var title := Label.new()
	title.add_theme_font_override("font", FONT_KR_BOLD)
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	title.add_theme_color_override("font_shadow_color", Color(0.55, 0.38, 0.12, 0.9))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 2)
	title.text = "설정"
	title_row.add_child(title)
	title_row.add_child(_gear_icon(32.0))
	box.add_child(_spacer(12.0))
	# Divider: thin gold line, small gear at the center (reference
	# title underline with a center flourish).
	var divider := HBoxContainer.new()
	divider.add_theme_constant_override("separation", 8)
	box.add_child(divider)
	var line_l := ColorRect.new()
	line_l.color = DesignTokens.BRASS_DARK
	line_l.custom_minimum_size = Vector2(0, 1)
	line_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.add_child(line_l)
	divider.add_child(_gear_icon(18.0))
	var line_r := ColorRect.new()
	line_r.color = DesignTokens.BRASS_DARK
	line_r.custom_minimum_size = Vector2(0, 1)
	line_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.add_child(line_r)
	box.add_child(_spacer(12.0))
	_bgm_btn = _make_toggle_row(box, "배경음악 (BGM)")
	_bgm_btn.pressed.connect(_on_bgm_pressed)
	box.add_child(_spacer(16.0))
	_sfx_btn = _make_toggle_row(box, "효과음 (SFX)")
	_sfx_btn.pressed.connect(_on_sfx_pressed)
	box.add_child(_spacer(16.0))
	_hp_btn = _make_toggle_row(box, "일반몹 체력바 표시")
	_hp_btn.pressed.connect(_on_hp_pressed)
	box.add_child(_spacer(16.0))
	# Note: exact reference wording, broken onto two lines exactly
	# where the reference breaks it ("...보스 / 체력바는 항상...").
	# One label with an explicit newline — its minimum height is two
	# line boxes, so the second line never overlaps the close button.
	var hint := Label.new()
	hint.add_theme_font_override("font", FONT_KR)
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", NOTE_GOLD)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.text = "체력바는 일반 몹에만 적용됩니다. 보스\n체력바는 항상 표시됩니다."
	box.add_child(hint)
	box.add_child(_spacer(16.0))
	# Close: dark-plaque button (lobby plaque style) with small
	# gears at both ends, like the reference 닫기 plaque.
	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	close_row.add_theme_constant_override("separation", 8)
	box.add_child(close_row)
	close_row.add_child(_gear_icon(24.0))
	var close_btn: Button = _make_plaque_button("닫기")
	close_btn.custom_minimum_size = Vector2(220, 52)
	close_btn.pressed.connect(hide_panel)
	close_row.add_child(close_btn)
	close_row.add_child(_gear_icon(24.0))
	# Ornate frame: a root child ABOVE the panel (added after the
	# CenterContainer), laid out from the panel's actual rect so the
	# thin gold lines land on the panel edge at any content height
	# (lobby _layout_preview_frame pattern). Mouse-ignore, never
	# blocks clicks.
	if frame_tex != null:
		_frame = TextureRect.new()
		_frame.texture = frame_tex
		_frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_frame.stretch_mode = TextureRect.STRETCH_SCALE
		_frame.modulate = FRAME_TINT
		_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_frame)
		_panel.resized.connect(_layout_frame)
	refresh_from_state()


func _notification(what: int) -> void:
	# Viewport resize while the panel is open: the CenterContainer
	# recenters the panel, so the frame must follow it.
	if what == NOTIFICATION_RESIZED and visible:
		_layout_frame()


## Frame rect from the panel's actual rect: the texture is fitted so
## its thin gold lines sit on the panel edge — the display scales
## are solved from the panel size (see the consts above).
func _layout_frame() -> void:
	if _frame == null or _panel == null or not visible:
		return
	var r: Rect2 = _panel.get_global_rect()
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		# Not sorted yet (first show): retry once next frame — the
		# panel's resized signal also fires when it sorts, so this
		# cannot loop: a hidden panel returns above.
		call_deferred("_layout_frame")
		return
	var sx: float = r.size.x / (FRAME_TEX_SIZE.x - FRAME_LINE_INSET_LEFT - FRAME_LINE_INSET_RIGHT)
	var sy: float = r.size.y / (FRAME_TEX_SIZE.y - FRAME_LINE_INSET_TOP - FRAME_LINE_INSET_BOTTOM)
	_frame.position = r.position - Vector2(FRAME_LINE_INSET_LEFT * sx, FRAME_LINE_INSET_TOP * sy)
	_frame.size = Vector2(FRAME_TEX_SIZE.x * sx, FRAME_TEX_SIZE.y * sy)


## Anchor a control to its parent's full rect, offsets zeroed.
## (set_anchors_preset alone is not enough here — see _ready.)
func _fit_full_rect(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 0)


func _spacer(h: float) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, h)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


func _gear_icon(size_px: float) -> TextureRect:
	var t := TextureRect.new()
	if ResourceLoader.exists(GEAR_PATH):
		t.texture = load(GEAR_PATH) as Texture2D
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(size_px, size_px)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


## Warm panel gradient as a generated 1x64 texture (same pattern as
## the lobby's _warm_panel_gradient_texture — 0 extra draw calls).
## Cached — generated once.
static var _panel_gradient_texture: Texture2D = null


static func _gradient_stylebox() -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = _panel_gradient_texture_or_new()
	return sb


static func _panel_gradient_texture_or_new() -> Texture2D:
	if _panel_gradient_texture != null:
		return _panel_gradient_texture
	var stops: Array = [
		[0.0, PANEL_GRAD_TOP],
		[0.55, PANEL_GRAD_MID],
		[1.0, PANEL_GRAD_BOTTOM],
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


func _make_toggle_row(parent: Control, label_text: String) -> TogglePill:
	var row := PlaqueRow.new()
	parent.add_child(row)
	var content := HBoxContainer.new()
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	# 40px side padding: the frame's corner satellite gears reach
	# ~52px into the panel at the rows' height, so the labels start
	# clear of them (first render: a gear tooth covered the "배" of
	# 배경음악 at 22px padding).
	content.offset_left = 40.0
	content.offset_right = -40.0
	content.offset_top = 6.0
	content.offset_bottom = -6.0
	content.add_theme_constant_override("separation", 12)
	row.add_child(content)
	var lab := Label.new()
	lab.add_theme_font_override("font", FONT_KR)
	lab.add_theme_font_size_override("font_size", 20)
	lab.add_theme_color_override("font_color", LABEL_GOLD)
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.text = label_text
	content.add_child(lab)
	var pill := TogglePill.new()
	pill.font = FONT_KR_BOLD
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# No connection here — the caller connects pressed once.
	content.add_child(pill)
	return pill


## Dark-plaque button (lobby _make_dark_plaque_button style, values
## copied — this class cannot call lobby code).
func _make_plaque_button(text: String) -> Button:
	var b: Button = Button.new()
	b.add_theme_font_override("font", FONT_KR_BOLD)
	b.add_theme_font_size_override("font_size", 19)
	b.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	b.add_theme_color_override("font_hover_color", DesignTokens.BRASS_LIGHT)
	b.add_theme_color_override("font_pressed_color", DesignTokens.BRASS_LIGHT)
	b.add_theme_stylebox_override("normal", DesignTokens.stylebox(Color(0.13, 0.11, 0.09), DesignTokens.BRASS, 1, 6))
	b.add_theme_stylebox_override("hover", DesignTokens.stylebox(Color(0.19, 0.16, 0.12), DesignTokens.BRASS, 1, 6))
	b.add_theme_stylebox_override("pressed", DesignTokens.stylebox(Color(0.09, 0.08, 0.06), DesignTokens.BRASS, 1, 6))
	b.add_theme_stylebox_override("disabled", DesignTokens.stylebox(Color(0.10, 0.09, 0.08), DesignTokens.BRASS_DARK, 1, 6))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b


## Re-read the persisted flags into the toggle pills. Call whenever
## the panel is shown — another path (e.g. the battle mute button)
## may have changed a flag while the panel was hidden.
func refresh_from_state() -> void:
	if _bgm_btn == null:
		return
	_sync_button(_bgm_btn, _flag("bgm_on", true))
	_sync_button(_sfx_btn, _flag("sfx_on", true))
	_sync_button(_hp_btn, _flag("show_enemy_hp_bars", true))


func show_panel() -> void:
	refresh_from_state()
	visible = true
	call_deferred("_layout_frame")


func hide_panel() -> void:
	visible = false


func _flag(key: String, default_value: bool) -> bool:
	if _gs == null:
		return default_value
	# Object.get() takes exactly 1 arg in Godot 4.4 — no default.
	# The key always exists on GameState; null only guards a stale node.
	var v: Variant = _gs.get(key)
	return default_value if v == null else bool(v)


func _sync_button(btn: TogglePill, on: bool) -> void:
	btn.is_on = on
	btn.text = "켜짐" if on else "꺼짐"


func _persist(key: String, value: bool) -> void:
	if _gs == null:
		return
	_gs.set(key, value)
	_gs.call("save_game")


func _on_bgm_pressed() -> void:
	var on: bool = not _flag("bgm_on", true)
	_persist("bgm_on", on)
	_sync_button(_bgm_btn, on)
	bgm_changed.emit(on)


func _on_sfx_pressed() -> void:
	var on: bool = not _flag("sfx_on", true)
	_persist("sfx_on", on)
	_sync_button(_sfx_btn, on)
	sfx_changed.emit(on)


func _on_hp_pressed() -> void:
	var on: bool = not _flag("show_enemy_hp_bars", true)
	_persist("show_enemy_hp_bars", on)
	_sync_button(_hp_btn, on)
	hp_bars_changed.emit(on)
