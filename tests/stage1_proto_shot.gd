extends Node
## Stage 1 battlefield prototype renders (2026-11-27).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/stage1_proto_shot.tscn
## Captures into ~/workspace/stage1-prototype/ (HUD hidden for clean
## field comparisons; 3 towers placed + wave 1 running in every shot):
##   baseline_wide.png      normal game, default camera (before)
##   ground_on_wide.png     ground-plane texture, sprites+scenery ON
##   ground_on_close.png    same, close (ortho 16, field center)
##   ground_off_wide.png    ground-plane texture, sprites+scenery OFF
##   ground_off_close.png   same, close
##   backdrop_off.png       fixed-camera backdrop, sprites OFF (locked)
##   backdrop_on.png        fixed-camera backdrop, sprites ON (doubling)
##   grass_wide.png         forensics fallback: pathless palette grass
##   grass_close.png        + data ribbon + full 3D scenery/sprites
## Also writes ribbon_*.json: the 3D path ribbon's screen polyline
## (camera.unproject_position per waypoint) for the overlay check
## against the painted road, and prints estimate + live draw calls
## per config. Prints STAGE1_PROTO_SHOT_OK on success.
## The GameState save is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/stage1-prototype"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAGE1_PROTO_SHOT_FAIL: GameState autoload missing")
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

	# (name, mode, sprites, scenery, shots: [{suffix, ortho, target}])
	# Backdrop configs have one shot: the camera is locked.
	var configs: Array = [
		{"name": "baseline", "mode": 0, "sprites": true, "scenery": true,
			"shots": [{"suffix": "wide", "ortho": 24.0, "target": Vector3(-7.8, 0, -5.2)}]},
		{"name": "ground_on", "mode": 1, "sprites": true, "scenery": true,
			"shots": [{"suffix": "wide", "ortho": 24.0, "target": Vector3(-7.8, 0, -5.2)},
				{"suffix": "close", "ortho": 16.0, "target": Vector3(0, 0, 0)}]},
		{"name": "ground_off", "mode": 1, "sprites": false, "scenery": false,
			"shots": [{"suffix": "wide", "ortho": 24.0, "target": Vector3(-7.8, 0, -5.2)},
				{"suffix": "close", "ortho": 16.0, "target": Vector3(0, 0, 0)}]},
		{"name": "backdrop_off", "mode": 2, "sprites": false, "scenery": false,
			"shots": [{"suffix": "", "ortho": -1.0, "target": Vector3.ZERO}]},
		{"name": "backdrop_on", "mode": 2, "sprites": true, "scenery": false,
			"shots": [{"suffix": "", "ortho": -1.0, "target": Vector3.ZERO}]},
		{"name": "grass", "mode": 3, "sprites": true, "scenery": true,
			"shots": [{"suffix": "wide", "ortho": 24.0, "target": Vector3(-7.8, 0, -5.2)},
				{"suffix": "close", "ortho": 16.0, "target": Vector3(0, 0, 0)}]},
	]
	var all_ok: bool = true
	for cfg in configs:
		all_ok = await _run_config(cfg) and all_ok
	_restore()
	if all_ok:
		print("STAGE1_PROTO_SHOT_OK")
		get_tree().quit(0)
	else:
		print("STAGE1_PROTO_SHOT_FAIL")
		get_tree().quit(1)


func _run_config(cfg: Dictionary) -> bool:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("STAGE1_PROTO_SHOT_FAIL: main scene failed to load")
		return false
	_battle = packed.instantiate()
	_battle.prototype_mode = int(cfg["mode"])
	_battle.prototype_sprites = bool(cfg["sprites"])
	_battle.prototype_scenery = bool(cfg["scenery"])
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	# Clean field shots: hide the HUD CanvasLayer (top bar + bench
	# bar would cover the field's top/bottom).
	for ch in _battle.get_children():
		if ch is CanvasLayer:
			(ch as CanvasLayer).visible = false
	var est: Dictionary = _battle.estimate_draw_calls()
	print("[drawcalls] %s prep estimate: base=%d shadow=%d total=%d" % [
		str(cfg["name"]), int(est["base"]), int(est["shadow"]), int(est["total"])])
	# Playable scene for the shot: 3 towers placed, wave 1 running.
	_battle.debug_simulate()
	_battle._on_start_wave_pressed()
	await get_tree().create_timer(4.0).timeout
	await get_tree().process_frame
	await get_tree().process_frame
	var ok: bool = true
	for shot in (cfg["shots"] as Array):
		var ortho: float = float(shot["ortho"])
		if ortho > 0.0 and int(cfg["mode"]) != 2:
			_battle.ortho_size = ortho
			_battle.cam_target = shot["target"]
			_battle._update_camera()
			await get_tree().process_frame
			await get_tree().process_frame
		var suffix: String = str(shot["suffix"])
		var fname: String = str(cfg["name"]) + (("_" + suffix) if suffix != "" else "") + ".png"
		var live: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		print("[drawcalls] %s live in frame: %d (ortho=%.1f)" % [fname, live, _battle.ortho_size])
		ok = _capture(OUT_DIR + "/" + fname) and ok
		_write_ribbon_json(str(cfg["name"]) + (("_" + suffix) if suffix != "" else ""))
	_battle.queue_free()
	_battle = null
	await get_tree().process_frame
	await get_tree().process_frame
	return ok


func _write_ribbon_json(tag: String) -> void:
	# Screen polyline of the 3D path ribbon (one point per waypoint)
	# at 1280x720, for the overlay check against the painted road.
	var pts: Array = []
	for w in _battle.path_world:
		var sp: Vector2 = _battle.camera.unproject_position(w)
		pts.append([snappedf(sp.x, 0.1), snappedf(sp.y, 0.1)])
	var f := FileAccess.open(OUT_DIR + "/ribbon_" + tag + ".json", FileAccess.WRITE)
	if f == null:
		print("[ribbon] could not write ribbon_%s.json" % tag)
		return
	f.store_string(JSON.stringify({"tag": tag, "ortho": _battle.ortho_size,
		"cam_target": [_battle.cam_target.x, _battle.cam_target.y, _battle.cam_target.z],
		"points": pts}))
	f.close()
	print("[ribbon] ribbon_%s.json: %d points, first %s last %s" % [tag, pts.size(), str(pts[0]), str(pts[pts.size() - 1])])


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
