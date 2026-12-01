class_name RoundButton
extends Control
## Round brass button with an outer rune ring (HUD 2026-12-01).
## Wave Start: play triangle + "웨이브 시작" + a ring that drains
## with the prep timer (set ring_fraction 1 -> 0, clockwise from
## the top). Summon: gear icon + "소환" + "30 마력석" + a full
## static glowing ring (ring_fraction -1).
## Hover brightens, press dims + sinks (modulate/scale only — the
## click itself is unchanged). Emits pressed on release inside the
## circle. Disabled is greyed and ignores clicks.

signal pressed

const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const GEAR_ICON_PATH := "res://assets/art/gallery/gear-corner.png"

var title: String = "":
	set(v):
		title = v
		if _title_label != null:
			_title_label.text = v
var subtitle: String = "":
	set(v):
		subtitle = v
		if _subtitle_label != null:
			_subtitle_label.text = v
var icon_kind: String = "play":
	set(v):
		icon_kind = v
		if _gear_icon != null:
			_gear_icon.visible = icon_kind == "gear"
		queue_redraw()
## Ring fill: -1 = full static glowing ring; 0..1 = drained arc
## (1 = full, 0 = empty), sweeping clockwise from the top.
var ring_fraction: float = -1.0:
	set(v):
		ring_fraction = clampf(v, -1.0, 1.0)
		queue_redraw()
var disabled: bool = false:
	set(v):
		disabled = v
		_apply_state()

var _hovering: bool = false
var _pressing: bool = false
var _title_label: Label = null
var _subtitle_label: Label = null
var _gear_icon: TextureRect = null

func _ready() -> void:
	custom_minimum_size = Vector2(128, 128)
	mouse_filter = Control.MOUSE_FILTER_STOP
	pivot_offset = size * 0.5
	_gear_icon = TextureRect.new()
	_gear_icon.texture = load(GEAR_ICON_PATH) as Texture2D
	_gear_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_gear_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_gear_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_gear_icon)
	_title_label = Label.new()
	_title_label.add_theme_font_override("font", FONT_KR_BOLD)
	_title_label.add_theme_font_size_override("font_size", 16)
	_title_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.48))
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_title_label)
	_subtitle_label = Label.new()
	_subtitle_label.add_theme_font_override("font", FONT_KR)
	_subtitle_label.add_theme_font_size_override("font_size", 11)
	_subtitle_label.add_theme_color_override("font_color", Color(0.85, 0.80, 0.65))
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_subtitle_label)
	_title_label.text = title
	_subtitle_label.text = subtitle
	_gear_icon.visible = icon_kind == "gear"
	_layout()
	mouse_entered.connect(func() -> void:
		_hovering = true
		_apply_state())
	mouse_exited.connect(func() -> void:
		_hovering = false
		_pressing = false
		_apply_state())

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		pivot_offset = size * 0.5
		_layout()

func _layout() -> void:
	var c: Vector2 = size * 0.5
	if _gear_icon != null:
		_gear_icon.position = c + Vector2(-21, -38)
		_gear_icon.size = Vector2(42, 42)
	if _title_label != null:
		_title_label.position = Vector2(0, c.y + 8)
		_title_label.size = Vector2(size.x, 22)
	if _subtitle_label != null:
		_subtitle_label.position = Vector2(0, c.y + 30)
		_subtitle_label.size = Vector2(size.x, 16)

func _apply_state() -> void:
	if disabled:
		modulate = Color(0.5, 0.5, 0.5)
		scale = Vector2.ONE
	elif _pressing:
		modulate = Color(0.8, 0.8, 0.8)
		scale = Vector2(0.96, 0.96)
	elif _hovering:
		modulate = Color(1.15, 1.12, 1.05)
		scale = Vector2.ONE
	else:
		modulate = Color.WHITE
		scale = Vector2.ONE

func _gui_input(event: InputEvent) -> void:
	if disabled:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var inside: bool = (mb.position - size * 0.5).length() <= size.x * 0.5
		if mb.pressed:
			if inside:
				_pressing = true
				_apply_state()
				accept_event()
		else:
			if _pressing:
				_pressing = false
				_apply_state()
				if inside:
					pressed.emit()
				accept_event()

func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r_out: float = minf(size.x, size.y) * 0.5
	var r_ring: float = r_out - 7.0
	# Dark ring track (full circle).
	draw_arc(c, r_ring, 0, TAU, 64, Color(0.04, 0.05, 0.08), 7.0, true)
	# Rune marks around the ring: radial tick + one branch each.
	# Lit gold while the arc covers them, dim otherwise.
	var n: int = 24
	for i in range(n):
		var a: float = -PI * 0.5 + float(i) * TAU / float(n)
		var dir: Vector2 = Vector2(cos(a), sin(a))
		var lit: bool = ring_fraction < 0.0 or float(i) / float(n) < ring_fraction
		var col: Color = Color(1.0, 0.8, 0.35) if lit else Color(0.28, 0.24, 0.17)
		var p0: Vector2 = c + dir * (r_ring - 2.5)
		var p1: Vector2 = c + dir * (r_ring + 2.5)
		draw_line(p0, p1, col, 1.6, true)
		var perp: Vector2 = Vector2(-dir.y, dir.x)
		draw_line(p0, p0 + perp * 3.0 + dir * 2.0, col, 1.2, true)
	# Bright arc over the lit portion (full ring when static).
	if ring_fraction < 0.0:
		draw_arc(c, r_ring, 0, TAU, 64, Color(1.0, 0.85, 0.4, 0.9), 2.5, true)
	elif ring_fraction > 0.0:
		draw_arc(c, r_ring, -PI * 0.5, -PI * 0.5 + ring_fraction * TAU, 64, Color(1.0, 0.85, 0.4, 0.9), 2.5, true)
	# Brass disc: dark rim, brass body, lighter inner, sheen.
	var r_disc: float = r_ring - 9.0
	draw_circle(c, r_disc, Color(0.16, 0.12, 0.06))
	draw_circle(c, r_disc - 3.0, Color(0.55, 0.42, 0.18))
	draw_circle(c, r_disc - 8.0, Color(0.68, 0.53, 0.24))
	draw_arc(c, r_disc - 5.0, PI * 0.9, PI * 1.6, 24, Color(1.0, 0.9, 0.6, 0.35), 3.0, true)
	draw_arc(c, r_disc - 14.0, 0, TAU, 64, Color(0.25, 0.19, 0.08), 1.5, true)
	# Play triangle (upper half of the disc).
	if icon_kind == "play":
		var tri_c: Vector2 = c + Vector2(2, -14)
		var s: float = 15.0
		draw_colored_polygon(PackedVector2Array([
			tri_c + Vector2(-s * 0.6, -s),
			tri_c + Vector2(-s * 0.6, s),
			tri_c + Vector2(s, 0),
		]), Color(1.0, 0.85, 0.45))
