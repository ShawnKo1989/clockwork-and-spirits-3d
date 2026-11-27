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

signal bgm_changed(on: bool)
signal sfx_changed(on: bool)
signal hp_bars_changed(on: bool)

const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")

var _gs: Node = null
var _bgm_btn: Button = null
var _sfx_btn: Button = null
var _hp_btn: Button = null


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
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE_STRONG, 1, 16))
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var title := Label.new()
	title.add_theme_font_override("font", FONT_KR_BOLD)
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text = "설정"
	box.add_child(title)
	_bgm_btn = _make_toggle_row(box, "배경음악 (BGM)")
	_bgm_btn.pressed.connect(_on_bgm_pressed)
	_sfx_btn = _make_toggle_row(box, "효과음 (SFX)")
	_sfx_btn.pressed.connect(_on_sfx_pressed)
	_hp_btn = _make_toggle_row(box, "일반몹 체력바 표시")
	_hp_btn.pressed.connect(_on_hp_pressed)
	var hint := Label.new()
	hint.add_theme_font_override("font", FONT_KR)
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.text = "체력바는 일반 몹에만 적용됩니다. 보스 체력바는 항상 표시됩니다."
	box.add_child(hint)
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(hide_panel)
	box.add_child(close_btn)
	refresh_from_state()


## Anchor a control to its parent's full rect, offsets zeroed.
## (set_anchors_preset alone is not enough here — see _ready.)
func _fit_full_rect(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 0)


func _make_toggle_row(parent: Control, label_text: String) -> Button:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var lab := Label.new()
	lab.add_theme_font_override("font", FONT_KR)
	lab.add_theme_font_size_override("font_size", 18)
	lab.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.text = label_text
	row.add_child(lab)
	var btn: Button = _make_button("켜짐")
	btn.custom_minimum_size = Vector2(96, 0)
	# No connection here — the caller connects pressed once.
	row.add_child(btn)
	return btn


func _make_button(text: String) -> Button:
	var b: Button = Button.new()
	b.add_theme_font_override("font", FONT_KR)
	DesignTokens.style_button_secondary(b)
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b


## Re-read the persisted flags into the toggle labels. Call whenever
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


func hide_panel() -> void:
	visible = false


func _flag(key: String, default_value: bool) -> bool:
	if _gs == null:
		return default_value
	# Object.get() takes exactly 1 arg in Godot 4.4 — no default.
	# The key always exists on GameState; null only guards a stale node.
	var v: Variant = _gs.get(key)
	return default_value if v == null else bool(v)


func _sync_button(btn: Button, on: bool) -> void:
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
