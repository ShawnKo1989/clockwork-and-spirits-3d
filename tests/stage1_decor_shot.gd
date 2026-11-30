extends Node
## Stage 1 decor before/after render check (2026-11-30, decor-scene refactor).
## Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/stage1_decor_shot.tscn -- tag=before
## Captures into ~/workspace/stage1-decor/ (HUD hidden; 3 towers placed
## + wave 1 running; same framing as the proto baseline):
##   <tag>_wide.png   ortho 24, target (-7.8, 0, -5.2)
##   <tag>_close.png  ortho 16, target (0, 0, 0)
## Also prints live draw calls per shot and STAGE1_DECOR_SHOT_OK.
## The GameState save is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/stage1-decor"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _tag() -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("tag="):
			return str(a).trim_prefix("tag=")
	return "before"


func _mode() -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("mode="):
			return str(a).trim_prefix("mode=")
	return "wave"


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAGE1_DECOR_SHOT_FAIL: GameState autoload missing")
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
	var tag: String = _tag()
	var ok: bool = await _run(tag)
	_restore()
	if ok:
		print("STAGE1_DECOR_SHOT_OK")
		get_tree().quit(0)
	else:
		print("STAGE1_DECOR_SHOT_FAIL")
		get_tree().quit(1)


func _run(tag: String) -> bool:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("STAGE1_DECOR_SHOT_FAIL: main scene failed to load")
		return false
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	for ch in _battle.get_children():
		if ch is CanvasLayer:
			(ch as CanvasLayer).visible = false
	var est: Dictionary = _battle.estimate_draw_calls()
	print("[drawcalls] %s prep estimate: base=%d shadow=%d total=%d" % [
		tag, int(est["base"]), int(est["shadow"]), int(est["total"])])
	if _mode() == "prep":
		# Prep-only shot: no towers, no wave — the decor alone, so
		# before/after renders are comparable (combat RNG excluded).
		await get_tree().process_frame
		await get_tree().process_frame
	else:
		_battle.debug_simulate()
		_battle._on_start_wave_pressed()
		await get_tree().create_timer(4.0).timeout
		await get_tree().process_frame
		await get_tree().process_frame
	var ok: bool = true
	for shot in [
		{"suffix": "wide", "ortho": 24.0, "target": Vector3(-7.8, 0, -5.2)},
		{"suffix": "close", "ortho": 16.0, "target": Vector3(0, 0, 0)},
	]:
		_battle.ortho_size = float(shot["ortho"])
		_battle.cam_target = shot["target"]
		_battle._update_camera()
		await get_tree().process_frame
		await get_tree().process_frame
		var fname: String = tag + "_" + str(shot["suffix"]) + ".png"
		var live: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		print("[drawcalls] %s live in frame: %d (ortho=%.1f)" % [fname, live, _battle.ortho_size])
		ok = _capture(OUT_DIR + "/" + fname) and ok
	_battle.queue_free()
	_battle = null
	await get_tree().process_frame
	await get_tree().process_frame
	return ok


func _capture(path: String) -> bool:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		print("[capture] no viewport texture for ", path)
		return false
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d format=%s" % [path, img.get_width(), img.get_height(), str(img.get_format())])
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
