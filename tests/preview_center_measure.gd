extends Node
## Preview-card centering measurement (Ch.85): prints the lobby main-area
## rect, the preview panel rect, and the frame rect so the top/bottom
## margins can be compared exactly. Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot --path . \
##     --resolution 1280x720 res://tests/preview_center_measure.tscn

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("CENTER_MEASURE_FAIL: GameState autoload missing")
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
		print("CENTER_MEASURE_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	var vp: Vector2 = get_viewport().get_visible_rect().size
	var panel: Control = lobby.get("_preview_panel")
	var frame_rect: Rect2 = lobby.get("_preview_frame_rect")
	var content: Control = lobby.get("_lobby_content")
	print("[measure] viewport=%s" % str(vp))
	if content != null:
		print("[measure] lobby_content rect=%s" % str(content.get_global_rect()))
	if panel != null:
		_print_measure(panel, vp, "stage-1")
		# Stage 6 has the longest chip line — check the panel height
		# (content-driven) and centering for it too.
		_gs.cleared_stages = ["stage-1", "stage-2", "stage-3", "stage-4", "stage-5"]
		_gs.selected_stage = "stage-6"
		if lobby.has_method("_refresh_stage_rows"):
			lobby.call("_refresh_stage_rows")
		if lobby.has_method("_select_stage"):
			lobby.call("_select_stage", "stage-6")
		await get_tree().create_timer(0.5).timeout
		await get_tree().process_frame
		await get_tree().process_frame
		_print_measure(panel, vp, "stage-6")
	print("[measure] preview_frame_rect=%s" % str(frame_rect))
	print("CENTER_MEASURE_OK")
	_restore()
	get_tree().quit(0)


func _print_measure(panel: Control, vp: Vector2, tag: String) -> void:
	var pr: Rect2 = panel.get_global_rect()
	print("[measure:%s] preview_panel rect=%s size=%s" % [tag, str(pr), str(pr.size)])
	print("[measure:%s] preview_panel get_combined_minimum_size=%s" % [tag, str(panel.get_combined_minimum_size())])
	var main: Control = panel.get_parent() as Control
	if main != null:
		var mr: Rect2 = main.get_global_rect()
		print("[measure:%s] main HBox rect=%s" % [tag, str(mr)])
		var top_m: float = pr.position.y - mr.position.y
		var bot_m: float = mr.end.y - pr.end.y
		print("[measure:%s] main-area top margin=%.1f bottom margin=%.1f" % [tag, top_m, bot_m])
		var stop_m: float = pr.position.y
		var sbot_m: float = vp.y - pr.end.y
		print("[measure:%s] screen top margin=%.1f bottom margin=%.1f diff=%.1f" % [tag, stop_m, sbot_m, stop_m - sbot_m])
		var center_y: float = pr.position.y + pr.size.y / 2.0
		print("[measure:%s] panel center y=%.1f screen center y=%.1f offset=%.1f" % [tag, center_y, vp.y / 2.0, center_y - vp.y / 2.0])


func _restore() -> void:
	if _gs == null or _snap.is_empty():
		return
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.discovered_recipes = (_snap["recipes"] as Array).duplicate()
	_gs.obtained_towers = (_snap["obtained"] as Array).duplicate()
	_gs.selected_stage = str(_snap["selected"])
	_gs.start_with_carryover = false
	_gs.save_game()
