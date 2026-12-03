class_name CoreHpBar
extends Control
## Image core-HP bar (HUD 2026-12-02, user-approved bottom UI):
## the user-supplied rune HP bar image
## (assets/art/ui/rune-hp-bar-user-gold.png — thin red bar in a
## dark metal frame with gold runes), centered in the bottom gear
## strip with the gold medal start button overlapping its center.
## Depletion: a darkened "empty" copy of the bar sits underneath
## and a full-color copy is clipped from the right by the HP
## fraction (clip Control + fixed-size fill TextureRect, so the
## image is cropped, never squashed). The image's transparent
## top/bottom margins are cropped out with an AtlasTexture, so the
## control's height is the bar content itself (273/2609 of width).
## The numeric label ("핵 HP n / 20" in core mode, "체력 P% ·
## HP / 1000" otherwise — the same formats as the retired
## code-drawn RuneHpBar) sits in the bar's left half, clear of the
## medal at the center. The "업그레이드" plaque is gone with the
## old bar (bottom has only the start button now). Everything is
## mouse-filter IGNORE: the bar never blocks build-list clicks.

const BAR_TEX_PATH := "res://assets/art/ui/rune-hp-bar-user-gold.png"
## Content crop of the bar image (measured 2026-12-02): the image
## is 2627x501, non-transparent content rows 103..376 (273 tall),
## full width. The red band itself is rows 164..317.
const BAR_ATLAS_REGION := Rect2(0, 103, 2609, 273)
const HP_PER_LIFE: int = 50

var lives: int = 20
var max_lives: int = 20
## Stage-1 pilot core mode: when true the label shows the CORE's
## HP ("핵 HP 20 / 20") instead of the old lives-as-1000 display
## ("체력 100% · 1000 / 1000"). Set by battle from _is_flood_stage.
## The fill fraction is the same either way.
var core_mode: bool = false:
	set(v):
		if v == core_mode:
			return
		core_mode = v
		if _hp_label != null:
			_update_texts()

var _empty: TextureRect = null
var _clip: Control = null
var _fill: TextureRect = null
var _hp_label: Label = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex: Texture2D = load(BAR_TEX_PATH) as Texture2D
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = BAR_ATLAS_REGION
	_empty = TextureRect.new()
	_empty.texture = atlas
	_empty.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_empty.stretch_mode = TextureRect.STRETCH_SCALE
	_empty.modulate = Color(0.22, 0.22, 0.22)
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_empty)
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clip)
	_fill = TextureRect.new()
	_fill.texture = atlas
	_fill.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fill.stretch_mode = TextureRect.STRETCH_SCALE
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip.add_child(_fill)
	_hp_label = Label.new()
	_hp_label.add_theme_font_override("font", preload("res://fonts/NotoSansKR-Bold.otf") as Font)
	_hp_label.add_theme_font_size_override("font_size", 18)
	_hp_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.48))
	_hp_label.add_theme_constant_override("outline_size", 4)
	_hp_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_label)
	_update_texts()
	_layout()


## Battle calls this every frame from _update_hud; only re-lays
## out when something visible actually changed.
func set_state(p_lives: int, p_max: int) -> void:
	if p_lives == lives and p_max == max_lives:
		return
	lives = p_lives
	max_lives = p_max
	_update_texts()
	_layout()


func _update_texts() -> void:
	if _hp_label == null:
		return
	if core_mode:
		_hp_label.text = "핵 HP %d / %d" % [maxi(0, lives), maxi(1, max_lives)]
	else:
		var hp: int = maxi(0, lives) * HP_PER_LIFE
		var max_hp: int = maxi(1, max_lives) * HP_PER_LIFE
		var pct: int = int(round(100.0 * float(maxi(0, lives)) / float(maxi(1, max_lives))))
		_hp_label.text = "체력 %d%% · %d / %d" % [pct, hp, max_hp]


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()


func _layout() -> void:
	if _empty == null or _clip == null or _fill == null or _hp_label == null:
		return
	_empty.position = Vector2.ZERO
	_empty.size = size
	_fill.position = Vector2.ZERO
	_fill.size = size
	var frac: float = clampf(float(maxi(0, lives)) / float(maxi(1, max_lives)), 0.0, 1.0)
	_clip.position = Vector2.ZERO
	_clip.size = Vector2(size.x * frac, size.y)
	# Label in the bar's left half (the medal covers the center):
	# 3%..40% of the width, vertically centered on the red band.
	_hp_label.position = Vector2(size.x * 0.03, (size.y - 26.0) * 0.5)
	_hp_label.size = Vector2(size.x * 0.37, 26.0)
