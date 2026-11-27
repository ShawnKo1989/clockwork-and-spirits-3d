extends Node
## Real-render screenshots for the settings panel + HP-bar toggle +
## bench selling (2026-11-26, ch. 33).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/settings_shot.tscn
## Captures frames into ~/workspace/settings-verification/:
##   settings_lobby.png    lobby with the settings panel open
##   settings_battle.png   battle with the settings panel open
##   hp_bars_on.png        battle, toggle ON: bars above normal mobs + boss bar
##   hp_bars_off.png       battle, toggle OFF: no normal-mob bars, boss bar still shown
##   bench_sell.png        battle, bench stack panel open with 판매 (+10 마력석)
## Prints SETTINGS_SHOT_OK on success. The GameState save is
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
		print("SETTINGS_SHOT_FAIL: GameState autoload missing")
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

	# 1) Lobby + settings panel open.
	var packed_lobby: PackedScene = load("res://scenes/lobby.tscn")
	if packed_lobby == null:
		print("SETTINGS_SHOT_FAIL: lobby scene failed to load")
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
	_log_draws("lobby settings panel")
	var ok1: bool = _capture(OUT_DIR + "/settings_lobby.png")
	_lobby.queue_free()
	_lobby = null
	await get_tree().process_frame

	# 2) Battle: settings panel open, then HP on/off, then bench sell.
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("SETTINGS_SHOT_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	_b = packed.instantiate()
	add_child(_b)
	await get_tree().process_frame
	await get_tree().process_frame
	_b._on_settings_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	_log_draws("battle settings panel")
	var ok2: bool = _capture(OUT_DIR + "/settings_battle.png")
	_b._settings_panel.hide_panel()

	# 3) HP bars ON: normal mobs + boss spread along the path.
	for i in range(3):
		_b._bench_add(_b.data.tower("1-A"), 0)
	_b._refresh_bench()
	_b.phase = "fighting"
	var mob1: Enemy = _spawn_at(_b, "e-s1-basic", 9.0)
	var mob2: Enemy = _spawn_at(_b, "e-s1-fast", 11.0)
	var mob3: Enemy = _spawn_at(_b, "e-s1-tank", 13.0)
	# The boss parks FAR from the normals (distance 30): it stays
	# alive so the HUD boss bar shows, but its giant name label
	# would otherwise cover the normals' small HP bars at this zoom.
	var boss: Enemy = _spawn_at(_b, "e-s1-boss-5", 30.0)
	# Let two frames pass first: only then has each enemy's _process
	# placed it at its parked distance (right after spawn they all
	# still sit at the path start, so a centroid taken immediately
	# points the camera at the wrong spot). Then zoom to the mobs
	# (ortho 8 = closer than the wheel minimum) and center on their
	# centroid, so the small HP bars above them are legible — at the
	# default zoom they are a few pixels tall. The mobs are frozen
	# (speed_scale 0) so they hold their spread positions.
	await get_tree().process_frame
	await get_tree().process_frame
	var mid: Vector3 = Vector3.ZERO
	var count: int = 0
	for e in [mob1, mob2, mob3]:
		if e != null and is_instance_valid(e):
			mid += e.global_position
			count += 1
	if count > 0:
		_b.ortho_size = 8.0
		_b.cam_target = Vector3(mid.x / count, 0.0, mid.z / count)
		_b._update_camera()
	_b._update_hud()
	await get_tree().process_frame
	await get_tree().process_frame
	_log_draws("HP bars ON")
	var ok3: bool = _capture(OUT_DIR + "/hp_bars_on.png")

	# 4) HP bars OFF: same mobs, no normal bars, boss bar still shown.
	_b._settings_panel.show_panel()
	_b._settings_panel._on_hp_pressed()
	_b._settings_panel.hide_panel()
	_b._update_hud()
	await get_tree().process_frame
	await get_tree().process_frame
	_log_draws("HP bars OFF")
	var ok4: bool = _capture(OUT_DIR + "/hp_bars_off.png")
	# Restore the toggle for the remaining shots.
	_b._settings_panel.show_panel()
	_b._settings_panel._on_hp_pressed()
	_b._settings_panel.hide_panel()

	# 5) Bench sell panel: 1-A x3 stack selected, 판매 button visible.
	_b.phase = "prep"
	for e in _b.enemies.duplicate():
		if is_instance_valid(e):
			e.queue_free()
	_b.enemies.clear()
	_b._update_hud()
	_b._on_bench_pressed(0)
	await get_tree().process_frame
	await get_tree().process_frame
	_log_draws("bench sell panel")
	var ok5: bool = _capture(OUT_DIR + "/bench_sell.png")

	_restore()
	if ok1 and ok2 and ok3 and ok4 and ok5:
		print("SETTINGS_SHOT_OK")
		get_tree().quit(0)
	else:
		print("SETTINGS_SHOT_FAIL: lobby=%s battle=%s hp_on=%s hp_off=%s bench=%s" % [str(ok1), str(ok2), str(ok3), str(ok4), str(ok5)])
		get_tree().quit(1)


func _spawn_at(b: Battle, enemy_id: String, dist: float) -> Enemy:
	var before: int = b.enemies.size()
	b._spawn_enemy(enemy_id, 0)
	if b.enemies.size() <= before:
		return null
	var e: Enemy = b.enemies[b.enemies.size() - 1]
	# Park the enemy mid-path (its _process repositions it from
	# `distance` every frame, so setting distance holds it there)
	# and freeze it (speed 0) so it holds still across the awaited
	# frames before the capture.
	e.distance = dist
	e.speed_scale = 0.0
	return e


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
	_gs.set("bgm_on", bool(_snap["bgm_on"]))
	_gs.set("sfx_on", bool(_snap["sfx_on"]))
	_gs.set("show_enemy_hp_bars", bool(_snap["hp"]))
	_gs.start_with_carryover = false
	_gs.save_game()
