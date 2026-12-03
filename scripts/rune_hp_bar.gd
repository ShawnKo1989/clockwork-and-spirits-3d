class_name RuneHpBar
extends Control
## Core lives bar (HUD 2026-12-01): sits just above the bottom bar,
## centered, slightly overlapping its top edge. Dark navy + brass.
## Lives are shown as HP: 1 life = 50 HP, 20 lives = 1000 max.
## Left plaque: build phase ("건설 중") / ready ("준비 완료") / "전투 중".
## Center: "체력 P% · HP / 1000" + a red-to-gold gradient gauge.
## Right plaque: "업그레이드" (visual plaque, no action yet).
## Top: a glowing teal pseudo-rune strip + a center gear emblem
## with a teal spiral rune — all drawn procedurally, so no font
## needs a runic block. Everything is mouse-filter IGNORE: the bar
## never blocks clicks to the bench cards beneath it.

const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
const HP_PER_LIFE: int = 50

var lives: int = 20
var max_lives: int = 20
## Stage-1 pilot core mode: when true the center label shows the
## CORE's HP ("핵 HP 20 / 20") instead of the old lives-as-1000
## display ("체력 100% · 1000 / 1000"). Set by battle from
## _is_flood_stage. The gauge fraction is the same either way.
var core_mode: bool = false:
	set(v):
		if v == core_mode:
			return
		core_mode = v
		if _hp_label != null:
			_update_texts()
			queue_redraw()
var prep_left: float = 20.0
var phase: String = "prep"

var _prep_label: Label = null
var _hp_label: Label = null
var _upg_label: Label = null
var _grad_tex: GradientTexture2D = null
var _frame_sb: StyleBoxFlat = null
var _plaque_sb: StyleBoxFlat = null
var _track_sb: StyleBoxFlat = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(860, 66)
	var grad := Gradient.new()
	grad.set_color(0, Color(0.72, 0.09, 0.07))
	grad.add_point(0.55, Color(0.93, 0.42, 0.07))
	grad.set_color(1, Color(1.0, 0.78, 0.22))
	_grad_tex = GradientTexture2D.new()
	_grad_tex.gradient = grad
	_grad_tex.width = 256
	_grad_tex.height = 8
	_frame_sb = DesignTokens.stylebox(Color(0.055, 0.078, 0.125), DesignTokens.BRASS, 2, 8)
	_plaque_sb = DesignTokens.stylebox(Color(0.07, 0.09, 0.15), DesignTokens.BRASS, 2, 10)
	_track_sb = DesignTokens.stylebox(Color(0.04, 0.05, 0.08), DesignTokens.BRASS_DARK, 1, 6)
	_prep_label = _bar_label(15)
	_hp_label = _bar_label(14)
	_upg_label = _bar_label(15)
	add_child(_prep_label)
	add_child(_hp_label)
	add_child(_upg_label)
	_update_texts()
	_layout()

func _bar_label(font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", FONT_KR_BOLD)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color(1.0, 0.86, 0.48))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Battle calls this every frame from _update_hud; only redraws
## when something visible actually changed.
func set_state(p_lives: int, p_max: int, p_prep: float, p_phase: String) -> void:
	var changed: bool = p_lives != lives or p_max != max_lives or p_phase != phase
	var prep_s: int = int(ceil(p_prep))
	if prep_s != int(ceil(prep_left)):
		changed = true
	lives = p_lives
	max_lives = p_max
	prep_left = p_prep
	phase = p_phase
	if changed:
		_update_texts()
		queue_redraw()

func _update_texts() -> void:
	if _prep_label != null:
		if phase == "prep":
			# Lucky Defense: no prep timer — -1 = build phase, 0 = ready.
			if prep_left < 0.0:
				_prep_label.text = "건설 중"
			elif prep_left <= 0.0:
				_prep_label.text = "준비 완료"
			else:
				_prep_label.text = "준비 %d초" % maxi(0, int(ceil(prep_left)))
		elif phase == "fighting":
			_prep_label.text = "전투 중"
		else:
			_prep_label.text = "—"
	if _hp_label != null:
		if core_mode:
			_hp_label.text = "핵 HP %d / %d" % [maxi(0, lives), maxi(1, max_lives)]
		else:
			var hp: int = maxi(0, lives) * HP_PER_LIFE
			var max_hp: int = maxi(1, max_lives) * HP_PER_LIFE
			var pct: int = int(round(100.0 * float(maxi(0, lives)) / float(maxi(1, max_lives))))
			_hp_label.text = "체력 %d%% · %d / %d" % [pct, hp, max_hp]
	if _upg_label != null:
		_upg_label.text = "업그레이드"

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()

func _layout() -> void:
	if _prep_label == null:
		return
	# Plaques flank the gauge; the HP text sits centered above it.
	_prep_label.position = Vector2(10, 22)
	_prep_label.size = Vector2(142, 40)
	_hp_label.position = Vector2(170, 32)
	_hp_label.size = Vector2(520, 16)
	_upg_label.position = Vector2(708, 22)
	_upg_label.size = Vector2(142, 40)

func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	# Frame (full rect) + gauge track + plaques.
	draw_style_box(_frame_sb, Rect2(0, 0, w, h))
	draw_style_box(_plaque_sb, Rect2(8, 22, 146, 40))
	draw_style_box(_plaque_sb, Rect2(w - 154, 22, 146, 40))
	var track := Rect2(170, 50, w - 340, 14)
	draw_style_box(_track_sb, track)
	var frac: float = clampf(float(maxi(0, lives)) / float(maxi(1, max_lives)), 0.0, 1.0)
	if frac > 0.0 and _grad_tex != null:
		var fill := Rect2(track.position + Vector2(2, 2), Vector2((track.size.x - 4) * frac, track.size.y - 4))
		draw_texture_rect(_grad_tex, fill, false)
		# Bright leading edge where the fill ends.
		var ex: float = fill.position.x + fill.size.x
		draw_line(Vector2(ex, fill.position.y), Vector2(ex, fill.position.y + fill.size.y), Color(1.0, 0.9, 0.5, 0.9), 2.0, true)
	# Rune strip across the top (pseudo-runes: stem + branches,
	# teal with a soft glow pass underneath).
	var cx: float = w * 0.5
	var rune_col := Color(0.35, 0.9, 1.0)
	var x: float = 18.0
	var idx: int = 0
	while x < w - 18.0:
		if absf(x - cx) > 46.0:
			var branch: int = idx % 3
			var top := Vector2(x, 3)
			var bot := Vector2(x, 13)
			draw_line(top, bot, Color(rune_col, 0.25), 3.0, true)
			draw_line(top, bot, rune_col, 1.4, true)
			if branch == 0:
				draw_line(Vector2(x, 5), Vector2(x + 4, 2), rune_col, 1.2, true)
				draw_line(Vector2(x, 8), Vector2(x + 4, 11), rune_col, 1.2, true)
			elif branch == 1:
				draw_line(Vector2(x, 6), Vector2(x - 4, 3), rune_col, 1.2, true)
			else:
				draw_line(Vector2(x, 5), Vector2(x + 4, 2), rune_col, 1.2, true)
				draw_line(Vector2(x, 7), Vector2(x - 4, 10), rune_col, 1.2, true)
		x += 26.0
		idx += 1
	# Center gear emblem: toothed brass ring + teal spiral rune.
	# Centered on the strip's line so it hangs half above the bar.
	var c := Vector2(cx, 6)
	var r: float = 20.0
	for i in range(12):
		var a: float = float(i) * TAU / 12.0
		var dir: Vector2 = Vector2(cos(a), sin(a))
		draw_line(c + dir * (r - 1.0), c + dir * (r + 4.0), Color(0.79, 0.59, 0.25), 3.0, true)
	draw_circle(c, r, Color(0.16, 0.12, 0.06))
	draw_circle(c, r - 3.0, Color(0.55, 0.42, 0.18))
	draw_circle(c, r - 6.0, Color(0.055, 0.078, 0.125))
	draw_arc(c, r - 4.5, 0, TAU, 32, Color(1.0, 0.85, 0.4, 0.8), 1.5, true)
	# Teal spiral (2 turns) inside the emblem.
	var pts := PackedVector2Array()
	var steps: int = 42
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var ang: float = t * TAU * 2.0 - PI * 0.5
		var rr: float = 1.5 + t * 11.0
		pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
	for i in range(pts.size() - 1):
		draw_line(pts[i], pts[i + 1], Color(0.35, 0.9, 1.0), 2.0, true)
