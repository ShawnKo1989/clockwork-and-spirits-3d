extends Node
## Top-bar button spacing measurement (Ch.89): prints the left_buttons
## HBox rect, each button's global rect, the left pad width, and the
## logo rect so the 24px separation, 15px left pad, and logo centering
## can be verified exactly. Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot --path . \
##     --resolution 1280x720 res://tests/topbar_measure.tscn

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("TOPBAR_MEASURE_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"recipes": _gs.discovered_recipes.duplicate(),
		"obtained": _gs.obtained_towers.duplicate(),
		"selected": _gs.selected_stage,
	}
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("TOPBAR_MEASURE_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	# Navigate: lobby -> MarginContainer -> VBox root -> top HBox.
	var margin: Control = null
	for c in lobby.get_children():
		if c is MarginContainer:
			margin = c
			break
	if margin == null:
		print("TOPBAR_MEASURE_FAIL: MarginContainer not found")
		_restore()
		get_tree().quit(1)
		return
	var root_vbox: Control = margin.get_child(0)
	var top: HBoxContainer = root_vbox.get_child(0)
	var left_wrap: MarginContainer = top.get_child(0)
	var left_buttons: HBoxContainer = left_wrap.get_child(0)
	var title_center: Control = top.get_child(1)
	var right_spacer: Control = top.get_child(2)
	print("[topbar] left_wrap rect: %s" % str(left_wrap.get_global_rect()))
	print("[topbar] left_buttons rect: %s" % str(left_buttons.get_global_rect()))
	print("[topbar] left_buttons separation: %s" % str(left_buttons.get_theme_constant("separation")))
	for i in range(left_buttons.get_child_count()):
		var ch: Control = left_buttons.get_child(i)
		print("[topbar] child %d (%s) rect: %s min: %s" % [i, ch.get_class(), str(ch.get_global_rect()), str(ch.custom_minimum_size)])
	print("[topbar] right_spacer rect: %s" % str(right_spacer.get_global_rect()))
	# Logo rect: find the TextureRect under title_center.
	for c in title_center.get_children():
		if c is TextureRect:
			print("[topbar] logo rect: %s center_x: %.1f (screen center 640)" % [str(c.get_global_rect()), c.get_global_rect().get_center().x])
	var lb_rect: Rect2 = left_wrap.get_global_rect()
	var rs_rect: Rect2 = right_spacer.get_global_rect()
	var ok: bool = true
	# Child 0 is 업그레이드 — its left edge should be ~27px from the
	# screen edge (12px root margin + 15px wrapper margin).
	var b1: Control = left_buttons.get_child(0)
	var b2: Control = left_buttons.get_child(1)
	var b3: Control = left_buttons.get_child(2)
	if absf(b1.global_position.x - 27.0) > 1.0:
		print("TOPBAR_MEASURE_FAIL: upgrade left edge %.1f != 27" % b1.global_position.x)
		ok = false
	var gap1: float = b2.global_position.x - (b1.global_position.x + b1.size.x)
	var gap2: float = b3.global_position.x - (b2.global_position.x + b2.size.x)
	print("[topbar] gap upgrade->gallery: %.1f  gap gallery->settings: %.1f" % [gap1, gap2])
	if absf(gap1 - 24.0) > 0.5 or absf(gap2 - 24.0) > 0.5:
		print("TOPBAR_MEASURE_FAIL: gaps %.1f/%.1f != 24" % [gap1, gap2])
		ok = false
	if absf(lb_rect.size.x - rs_rect.size.x) > 1.0:
		print("TOPBAR_MEASURE_FAIL: left block %.1f vs right spacer %.1f" % [lb_rect.size.x, rs_rect.size.x])
		ok = false
	# Logo must stay screen-centered (center_x 640 +/- 1).
	for c in title_center.get_children():
		if c is TextureRect:
			var cx: float = c.get_global_rect().get_center().x
			if absf(cx - 640.0) > 1.0:
				print("TOPBAR_MEASURE_FAIL: logo center_x %.1f != 640" % cx)
				ok = false
	if ok:
		print("TOPBAR_MEASURE_OK")
	_restore()
	get_tree().quit(0 if ok else 1)


func _restore() -> void:
	_gs.cleared_stages = _snap["cleared"]
	_gs.checkpoint = _snap["checkpoint"]
	_gs.discovered_recipes = _snap["recipes"]
	_gs.obtained_towers = _snap["obtained"]
	_gs.selected_stage = _snap["selected"]
