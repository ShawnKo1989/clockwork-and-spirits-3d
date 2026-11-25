class_name Lobby
extends Control
## M3 lobby (bright/pretty 2D UI — no 3D field here): title, Soul Beads
## + test-ad button, stage list with unlock/clear states, launch,
## recipe book overlay. Built in code like battle.gd (same helpers,
## same explicit Korean fonts, same DesignTokens).

const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
# Explicit preload (not the global class name): a fresh class_name needs
# the editor's global class cache to be rebuilt, and headless runs do
# not reliably refresh it — the preload resolves either way.
const AdService = preload("res://scripts/ad_service.gd")

var data: DataLoader = null
# GameState autoload, fetched by node lookup (same defensive pattern as
# battle.gd): the bare `GameState` identifier does not resolve in bare
# headless/standalone script checks, the node lookup always does.
var _gs: Node = null

var _beads_label: Label = null
var _timer_label: Label = null
var _message_label: Label = null
var _stage_vbox: VBoxContainer = null
var _row_panels: Dictionary = {} # stage id -> PanelContainer
var _row_name_labels: Dictionary = {} # stage id -> Label
var _row_state_labels: Dictionary = {} # stage id -> Label
var _selected_stage: String = "stage-1"
var _refresh_timer: float = 0.0

var _recipe_overlay: Control = null
var _recipe_vbox: VBoxContainer = null
var _recipe_built: bool = false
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


func _show_message(text: String) -> void:
	_message_label.text = text


# ---------------------------------------------------------------- UI build

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = DesignTokens.BG_DEEP
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	# Title.
	var title: Label = _make_label()
	title.add_theme_font_override("font", FONT_KR_BOLD)
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	title.text = "태엽과 정령"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)
	var subtitle: Label = _make_label()
	subtitle.add_theme_font_size_override("font_size", 18)
	subtitle.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	subtitle.text = "융합 타워 디펜스"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(subtitle)

	# Beads row.
	var beads_panel := PanelContainer.new()
	beads_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 8))
	root.add_child(beads_panel)
	var beads_row := HBoxContainer.new()
	beads_row.add_theme_constant_override("separation", 16)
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
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	beads_row.add_child(spacer)
	var ad_button: Button = _make_button(AdService.ad_button_text())
	ad_button.pressed.connect(_on_ad_button_pressed)
	beads_row.add_child(ad_button)
	var recipe_button: Button = _make_button("조합식")
	recipe_button.pressed.connect(_open_recipe_book)
	beads_row.add_child(recipe_button)

	# Stage list.
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_stage_vbox = VBoxContainer.new()
	_stage_vbox.add_theme_constant_override("separation", 8)
	_stage_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_stage_vbox)
	for s in data.stages:
		_build_stage_row(s)

	# Bottom: launch + message.
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 16)
	root.add_child(bottom)
	var launch_button: Button = _make_button("출전", true)
	launch_button.custom_minimum_size = Vector2(220, 52)
	launch_button.add_theme_font_size_override("font_size", 22)
	launch_button.pressed.connect(_on_launch_pressed)
	bottom.add_child(launch_button)
	_message_label = _make_label()
	_message_label.add_theme_font_size_override("font_size", 17)
	_message_label.add_theme_color_override("font_color", DesignTokens.WARNING)
	_message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_message_label)


func _build_stage_row(s: Dictionary) -> void:
	var sid: String = str(s.get("id", ""))
	var n: int = _gs.stage_number(sid)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 8))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	panel.add_child(row)
	var name_l: Label = _make_label()
	name_l.add_theme_font_override("font", FONT_KR_BOLD)
	name_l.add_theme_font_size_override("font_size", 20)
	name_l.text = "%d. %s" % [n, str(s.get("name", sid))]
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_l)
	var waves_l: Label = _make_label()
	waves_l.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	waves_l.text = "%d웨이브" % int(s.get("totalWaves", 10))
	waves_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(waves_l)
	var state_l: Label = _make_label()
	state_l.add_theme_font_size_override("font_size", 17)
	state_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(state_l)
	panel.gui_input.connect(_on_row_gui_input.bind(sid))
	_row_panels[sid] = panel
	_row_name_labels[sid] = name_l
	_row_state_labels[sid] = state_l
	_stage_vbox.add_child(panel)


func _stage_state_text(sid: String, n: int) -> String:
	if not _gs.is_stage_unlocked(n):
		return "🔒 잠김"
	if _gs.cleared_stages.has(sid):
		return "✓ 클리어"
	if not _gs.is_stage_built(sid):
		return "전장 준비 중 (M4)"
	return "출전 가능"


func _refresh_stage_rows() -> void:
	for s in data.stages:
		var sid: String = str(s.get("id", ""))
		var n: int = _gs.stage_number(sid)
		var panel: PanelContainer = _row_panels.get(sid)
		var state_l: Label = _row_state_labels.get(sid)
		var name_l: Label = _row_name_labels.get(sid)
		if panel == null or state_l == null or name_l == null:
			continue
		state_l.text = _stage_state_text(sid, n)
		if not _gs.is_stage_unlocked(n):
			state_l.add_theme_color_override("font_color", DesignTokens.TEXT_DISABLED)
			name_l.add_theme_color_override("font_color", DesignTokens.TEXT_DISABLED)
		elif _gs.cleared_stages.has(sid):
			state_l.add_theme_color_override("font_color", DesignTokens.SUCCESS)
			name_l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
		elif not _gs.is_stage_built(sid):
			state_l.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
			name_l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
		else:
			state_l.add_theme_color_override("font_color", DesignTokens.ETHER)
			name_l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
		# Selection highlight: brass border on the selected row.
		if sid == _selected_stage:
			panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.BRASS, 2, 8))
		else:
			panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 8))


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
	if not _gs.is_stage_built(sid):
		_show_message("이 스테이지는 아직 준비 중입니다")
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
