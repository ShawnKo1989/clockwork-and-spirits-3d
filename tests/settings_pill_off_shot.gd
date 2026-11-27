extends Node
## Real-render screenshot of the settings panel with toggles OFF
## (2026-11-27, settings redesign): BGM off (dark pill, knob left,
## "꺼짐" + dim "켬" ghost) and SFX + HP bars on, so the OFF and ON
## pill states can be compared side by side in one frame.
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/settings_pill_off_shot.tscn
## Captures into ~/workspace/settings-verification/:
##   settings_pill_off.png   lobby, panel open, BGM toggled OFF
## Prints SETTINGS_PILL_OFF_SHOT_OK on success. The GameState save
## is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/settings-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _lobby: Control = null


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("SETTINGS_PILL_OFF_SHOT_FAIL: GameState autoload missing")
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
		"bgm_on": bool(_gs.bgm_on),
		"sfx_on": bool(_gs.sfx_on),
		"hp": bool(_gs.show_enemy_hp_bars),
	}
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.beads = 5
	_gs.bead_updated_at = 0
	_gs.set("bgm_on", true)
	_gs.set("sfx_on", true)
	_gs.set("show_enemy_hp_bars", true)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed_lobby: PackedScene = load("res://scenes/lobby.tscn")
	if packed_lobby == null:
		print("SETTINGS_PILL_OFF_SHOT_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	_lobby = packed_lobby.instantiate()
	add_child(_lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	_lobby._on_settings_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	# Turn BGM OFF through the pill itself (same path as a player
	# click): the BGM row must render the OFF pill afterwards.
	_lobby._settings_panel._on_bgm_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] lobby settings panel (BGM OFF): %d" % draws)
	print("[pill] bgm text='%s' sfx text='%s' hp text='%s'" % [
		str(_lobby._settings_panel._bgm_btn.text),
		str(_lobby._settings_panel._sfx_btn.text),
		str(_lobby._settings_panel._hp_btn.text)])
	var ok: bool = _capture(OUT_DIR + "/settings_pill_off.png")
	_restore()
	if ok:
		print("SETTINGS_PILL_OFF_SHOT_OK")
		get_tree().quit(0)
	else:
		print("SETTINGS_PILL_OFF_SHOT_FAIL")
		get_tree().quit(1)


func _capture(path: String) -> bool:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		return false
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return false
	print("[capture] %s %dx%d" % [path, img.get_width(), img.get_height()])
	return img.save_png(path) == OK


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
	_gs.set("bgm_on", bool(_snap["bgm_on"]))
	_gs.set("sfx_on", bool(_snap["sfx_on"]))
	_gs.set("show_enemy_hp_bars", bool(_snap["hp"]))
	_gs.start_with_carryover = false
	_gs.save_game()
