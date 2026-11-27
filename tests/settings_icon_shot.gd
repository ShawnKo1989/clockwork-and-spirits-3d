extends Node
## Real-render screenshots for the settings GEAR BUTTON icon
## (2026-11-27, settings redesign): the lobby top bar and the battle
## HUD with the settings panel CLOSED, so the gear emblem itself is
## visible (settings_shot.gd captures the panel OPEN, where the dim
## covers both buttons).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/settings_icon_shot.tscn
## Captures frames into ~/workspace/settings-verification/:
##   settings_gear_lobby.png   lobby, panel closed (top bar, gear at right)
##   settings_gear_battle.png  battle, panel closed (HUD, gear at right)
## Prints SETTINGS_ICON_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit. Draw calls per frame are printed
## for each shot (real render, not the headless 0).

const OUT_DIR := "/home/hatch/workspace/settings-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _lobby: Control = null
var _b: Battle = null


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("SETTINGS_ICON_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"recipes": _gs.discovered_recipes.duplicate(),
		"obtained": _gs.obtained_towers.duplicate(),
		"selected": _gs.selected_stage,
		"beads": _gs.beads_now(),
		"bead_at": _gs.bead_updated_at,
	}
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.beads = 5
	_gs.bead_updated_at = 0
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	# 1) Lobby, panel closed: the gear emblem in the top bar.
	var packed_lobby: PackedScene = load("res://scenes/lobby.tscn")
	if packed_lobby == null:
		print("SETTINGS_ICON_SHOT_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	_lobby = packed_lobby.instantiate()
	add_child(_lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	_log_draws("lobby gear button (panel closed)")
	_log_button_rect("lobby", _lobby._settings_button)
	var ok1: bool = _capture(OUT_DIR + "/settings_gear_lobby.png")
	_lobby.queue_free()
	_lobby = null
	await get_tree().process_frame

	# 2) Battle, panel closed: the gear emblem in the HUD top bar.
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("SETTINGS_ICON_SHOT_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	_b = packed.instantiate()
	add_child(_b)
	await get_tree().process_frame
	await get_tree().process_frame
	_log_draws("battle gear button (panel closed)")
	_log_button_rect("battle", _b._settings_button)
	var ok2: bool = _capture(OUT_DIR + "/settings_gear_battle.png")

	_restore()
	if ok1 and ok2:
		print("SETTINGS_ICON_SHOT_OK")
		get_tree().quit(0)
	else:
		print("SETTINGS_ICON_SHOT_FAIL: lobby=%s battle=%s" % [str(ok1), str(ok2)])
		get_tree().quit(1)


func _log_button_rect(label: String, btn: Control) -> void:
	if btn == null:
		print("[gear] %s: button is null" % label)
		return
	print("[gear] %s: root rect %s" % [label, str(btn.get_global_rect())])
	for ch in btn.get_children():
		if ch is TextureRect:
			var tr: TextureRect = ch
			print("[gear] %s: icon rect %s texture %s" % [label, str(tr.get_global_rect()), str(tr.texture != null)])
		if ch is Button:
			print("[gear] %s: click Button rect %s tooltip '%s'" % [label, str((ch as Button).get_global_rect()), str((ch as Button).tooltip_text)])


func _log_draws(label: String) -> void:
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] %s: %d" % [label, draws])


func _capture(path: String) -> bool:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		print("[capture] no viewport texture for ", path)
		return false
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d" % [path, img.get_width(), img.get_height()])
	var err: int = img.save_png(path)
	print("[capture] saved %s err=%d" % [path, err])
	return err == OK


func _restore() -> void:
	if _gs == null or _snap.is_empty():
		return
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
	_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
	_gs.selected_stage = str(_snap["selected"])
	_gs.beads = int(_snap["beads"])
	_gs.bead_updated_at = int(_snap["bead_at"])
	_gs.start_with_carryover = false
	_gs.save_game()
