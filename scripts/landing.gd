class_name Landing
extends Control
## Landing page / title screen (2026-12-03, user request): the
## game's first screen, before the lobby. Built in code like
## lobby.gd (same helpers, same explicit Korean fonts, same
## DesignTokens) and on the same art direction — the key-art
## clockwork background, dark warm panels, brass buttons.
##   처음하기 — no save: start a fresh game straight into the
##     lobby (a fresh default save is written so 이어하기 works
##     after). Save exists: show the reset-confirm popup first.
##   이어하기 — loads the save and goes to the lobby. Disabled
##     (dimmed, no response) when no save file exists.
##   설정 — the SAME shared settings panel as the lobby/battle
##     (scripts/settings_panel.gd): BGM / SFX / HP-bar toggles.
##   업그레이드 — opens the lobby's fullscreen skill tree via the
##     existing transient flag (GameState.open_upgrade_on_lobby);
##     closing it returns here (GameState.
##     return_to_landing_after_upgrade — see lobby.gd
##     _close_skill_tree), never strands the player in the lobby.
## Reset-confirm popup (exact user wording): "이전파일이 모두
## 초기화 됩니다 계속 진행하시겠습니까?" with "처음부터" (wipes
## the save via GameState.reset_save and starts fresh) and
## "닫기" (closes the popup; the landing page stays so the user
## can pick again).

const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
const SoundManager = preload("res://scripts/sound_manager.gd")
const SettingsPanel = preload("res://scripts/settings_panel.gd")

const LOBBY_SCENE_PATH := "res://scenes/lobby.tscn"
const BG_PATH := "res://assets/art/keyart-lobby.webp"
const LOGO_PATH := "res://assets/art/lobby-ui/game-logo.png"
## Logo display size: the source is the user-made logo 1464x488
## (3.0:1, transparent margins trimmed) — shown larger than the
## lobby's 249x83 since it IS the title here.
const LOGO_SIZE := Vector2(411, 137)
const BUTTON_SIZE := Vector2(340, 64)
const BUTTON_FONT_SIZE := 22
const POPUP_WIDTH := 560.0
## Exact popup wording (user-written 2026-12-03) — do not rephrase.
const RESET_POPUP_TEXT := "이전파일이 모두 초기화 됩니다 계속 진행하시겠습니까?"
const HINT_NO_SAVE := "저장 파일이 없습니다 — 처음하기부터 시작하세요"
const HINT_HAS_SAVE := "저장된 기록이 있습니다"

var _gs: Node = null
var _sound: SoundManager = null
var _settings_panel: SettingsPanel = null

var _new_button: Button = null
var _continue_button: Button = null
var _settings_button: Button = null
var _upgrade_button: Button = null
var _save_hint_label: Label = null
var _popup: Control = null
var _popup_message: Label = null
var _popup_new_button: Button = null
var _popup_close_button: Button = null
var _click_plays: int = 0 # times _play_click ran (test-visible)
var _hover_tweens: Dictionary = {} # Control -> Tween (hover or press)
var _hover_state: Dictionary = {} # Control -> bool (mouse inside now)
var _press_base_pos: Dictionary = {} # Control -> Vector2 (pre-sink)


func _ready() -> void:
	ThemeDB.fallback_font = FONT_KR
	_gs = get_tree().root.get_node_or_null("GameState")
	_sound = SoundManager.new()
	add_child(_sound)
	if _gs != null:
		_sound.set_muted(not bool(_gs.sfx_on))
	_build_ui()
	_build_popup()
	_build_settings_panel()
	_refresh_continue_button()


# ---------------------------------------------------------------- UI build

func _build_ui() -> void:
	# Key-art backdrop + dim (same as the lobby's _build_ui).
	var bg_tex: Texture2D = _load_texture(BG_PATH)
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

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	center.add_child(vbox)
	# Title: the game logo (it already carries "태엽과 정령 /
	# 슬라임 홍수 디펜스" as image text — no duplicate text title).
	var logo := TextureRect.new()
	logo.texture = _load_texture(LOGO_PATH)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = LOGO_SIZE
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(logo)
	vbox.add_child(_spacer(30.0))
	# The four menu buttons, one column.
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	buttons.custom_minimum_size = Vector2(BUTTON_SIZE.x, 0)
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(buttons)
	_new_button = _make_menu_button("처음하기", true)
	_new_button.pressed.connect(_on_new_pressed)
	buttons.add_child(_new_button)
	_continue_button = _make_menu_button("이어하기", true)
	_continue_button.pressed.connect(_on_continue_pressed)
	buttons.add_child(_continue_button)
	_settings_button = _make_menu_button("설정", false)
	_settings_button.pressed.connect(_on_settings_pressed)
	buttons.add_child(_settings_button)
	_upgrade_button = _make_menu_button("업그레이드", false)
	_upgrade_button.pressed.connect(_on_upgrade_pressed)
	buttons.add_child(_upgrade_button)
	vbox.add_child(_spacer(18.0))
	_save_hint_label = _make_label()
	_save_hint_label.add_theme_font_size_override("font_size", 14)
	_save_hint_label.add_theme_color_override("font_color", DesignTokens.TEXT_TERTIARY)
	_save_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_hint_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(_save_hint_label)


func _build_popup() -> void:
	_popup = Control.new()
	_popup.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup.visible = false
	add_child(_popup)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(POPUP_WIDTH, 0)
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(Color(0.08, 0.07, 0.06), DesignTokens.BRASS, 2, 12))
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 24)
	margin.add_child(vbox)
	_popup_message = _make_label()
	_popup_message.add_theme_font_override("font", FONT_KR_BOLD)
	_popup_message.add_theme_font_size_override("font_size", 20)
	_popup_message.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	_popup_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_popup_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_popup_message.text = RESET_POPUP_TEXT
	vbox.add_child(_popup_message)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	vbox.add_child(row)
	# "처음부터" is the destructive action: dark plaque with
	# red-tinted text (same convention as the lobby's 스킬 초기화
	# button). "닫기" is the safe default — primary brass.
	_popup_new_button = _make_dark_plaque_button("처음부터")
	_popup_new_button.add_theme_color_override("font_color", Color(1.0, 0.62, 0.55))
	_popup_new_button.add_theme_color_override("font_hover_color", Color(1.0, 0.62, 0.55))
	_popup_new_button.add_theme_color_override("font_pressed_color", Color(1.0, 0.62, 0.55))
	_popup_new_button.custom_minimum_size = Vector2(180, 56)
	_popup_new_button.pressed.connect(_on_popup_new_pressed)
	row.add_child(_popup_new_button)
	_popup_close_button = _make_menu_button("닫기", true)
	_popup_close_button.custom_minimum_size = Vector2(180, 56)
	_popup_close_button.pressed.connect(_on_popup_close_pressed)
	row.add_child(_popup_close_button)


func _build_settings_panel() -> void:
	_settings_panel = SettingsPanel.new()
	add_child(_settings_panel)
	# No BGM on the landing page (the lobby starts it on entry),
	# so bgm_changed needs no immediate apply here — the panel
	# persists the flag itself. SFX mutes this page's click sound.
	_settings_panel.sfx_changed.connect(_on_settings_sfx_changed)


func _on_settings_sfx_changed(on: bool) -> void:
	if _sound != null:
		_sound.set_muted(not on)


# ---------------------------------------------------------------- buttons

func _make_label() -> Label:
	var l: Label = Label.new()
	l.add_theme_font_override("font", FONT_KR)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	return l


func _spacer(h: float) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, h)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


func _load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## Menu button: primary brass for 처음하기 / 이어하기 / 닫기,
## dark plaque for 설정 / 업그레이드 (same two styles the lobby
## uses). Every button gets the lobby's soft feel — hover lift,
## sink on button_down, spring back + click sound on release.
func _make_menu_button(text: String, primary: bool) -> Button:
	var b: Button = Button.new()
	b.add_theme_font_override("font", FONT_KR_BOLD)
	b.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
	b.custom_minimum_size = BUTTON_SIZE
	b.focus_mode = Control.FOCUS_NONE
	if primary:
		DesignTokens.style_button_primary(b)
	else:
		b.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
		b.add_theme_color_override("font_hover_color", DesignTokens.BRASS_LIGHT)
		b.add_theme_color_override("font_pressed_color", DesignTokens.BRASS_LIGHT)
		b.add_theme_stylebox_override("normal", DesignTokens.stylebox(Color(0.13, 0.11, 0.09), DesignTokens.BRASS, 1, 8))
		b.add_theme_stylebox_override("hover", DesignTokens.stylebox(Color(0.19, 0.16, 0.12), DesignTokens.BRASS, 1, 8))
		b.add_theme_stylebox_override("pressed", DesignTokens.stylebox(Color(0.09, 0.08, 0.06), DesignTokens.BRASS, 1, 8))
		b.add_theme_stylebox_override("disabled", DesignTokens.stylebox(Color(0.10, 0.09, 0.08), DesignTokens.BRASS_DARK, 1, 8))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.text = text
	_wire_press(b)
	b.button_down.connect(_sink_feedback.bind(b))
	b.button_up.connect(_release_feedback.bind(b))
	b.pressed.connect(_on_menu_button_pressed.bind(b))
	_wire_hover(b)
	return b


## Dark-plaque button (lobby _make_dark_plaque_button style):
## used for the popup's destructive "처음부터".
func _make_dark_plaque_button(text: String) -> Button:
	var b: Button = _make_menu_button(text, false)
	b.add_theme_font_size_override("font_size", 19)
	return b


## 이어하기 enable state + hint line, from the save file's
## existence on disk. Called at _ready; the save state cannot
## change while the landing page is open (every flow that writes
## a save leaves the page), so no refresh-on-show is needed.
func _refresh_continue_button() -> void:
	var has_save: bool = _gs != null and _gs.has_save_file()
	if _continue_button != null:
		_continue_button.disabled = not has_save
	if _save_hint_label != null:
		_save_hint_label.text = HINT_HAS_SAVE if has_save else HINT_NO_SAVE


# ---------------------------------------------------------------- actions

func _go_lobby() -> void:
	get_tree().change_scene_to_file(LOBBY_SCENE_PATH)


func _on_new_pressed() -> void:
	# Save exists: confirm the wipe first. No save: straight
	# into a fresh game (a default save is written so 이어하기
	# works afterwards).
	if _gs != null and _gs.has_save_file():
		_popup.visible = true
		return
	if _gs != null:
		_gs.save_game()
	_go_lobby()


func _on_popup_new_pressed() -> void:
	_popup.visible = false
	if _gs != null:
		_gs.reset_save()
	_go_lobby()


func _on_popup_close_pressed() -> void:
	# Back to the landing page — the user re-picks from the menu.
	_popup.visible = false


func _on_continue_pressed() -> void:
	if _gs != null and not _gs.has_save_file():
		return
	_go_lobby()


func _on_settings_pressed() -> void:
	if _settings_panel != null:
		_settings_panel.show_panel()


func _on_upgrade_pressed() -> void:
	# Reuse the lobby's fullscreen skill tree: the lobby opens it
	# on load (open_upgrade_on_lobby) and closing it returns here
	# (return_to_landing_after_upgrade) — see lobby.gd.
	if _gs != null:
		_gs.open_upgrade_on_lobby = true
		_gs.return_to_landing_after_upgrade = true
	_go_lobby()


# ---------------------------------------------------------------- feel
# Compact copy of the lobby's soft UI feel (2026-11-26 polish):
# hover lift (~1.05, ~0.12s), sink on button_down (0.92 + 2px
# down in ~0.07s with a brightness dip), spring back on release
# with a small overshoot plus the UI click sound.

func _play_click() -> void:
	_click_plays += 1
	if _sound != null:
		_sound.play("click")


func _on_menu_button_pressed(b: Button) -> void:
	_play_click()
	_release_feedback(b)


func _wire_press(c: Control) -> void:
	_press_base_pos[c] = c.position


func _sink_feedback(c: Control) -> void:
	if c == null:
		return
	var old: Tween = _hover_tweens.get(c, null)
	if old is Tween and old.is_valid():
		old.kill()
	_press_base_pos[c] = c.position
	c.pivot_offset = c.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2(0.92, 0.92), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "position", _press_base_pos[c] + Vector2(0, 2.0), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "modulate", Color(0.88, 0.88, 0.88), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_hover_tweens[c] = tw


func _release_feedback(c: Control) -> void:
	if c == null:
		return
	var old: Tween = _hover_tweens.get(c, null)
	if old is Tween and old.is_valid():
		old.kill()
	c.pivot_offset = c.size * 0.5
	var target: float = 1.05 if bool(_hover_state.get(c, false)) else 1.0
	var over: float = target + 0.04
	var base: Vector2 = _press_base_pos.get(c, c.position)
	var target_mod: Color = Color(1.08, 1.08, 1.08) if bool(_hover_state.get(c, false)) else Color.WHITE
	var tw := create_tween()
	tw.tween_property(c, "scale", Vector2(over, over), 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(c, "position", base, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(c, "modulate", target_mod, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2(target, target), 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tweens[c] = tw


func _wire_hover(c: Control) -> void:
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
	var lift: float = 1.05 if lifted else 1.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2(lift, lift), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate", Color(1.08, 1.08, 1.08) if lifted else Color.WHITE, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tweens[c] = tw
