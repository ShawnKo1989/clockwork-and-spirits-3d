extends Node
## Phase 2 before/after renders (2026-12-01).
## Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/phase2_shot.tscn
## Captures into ~/workspace/phase2-shots/:
##   phase2_gallery.png  lobby gallery, all 51 unlocked (grade names + colors)
##   phase2_bench.png    expanded bench, grade-colored mini gallery cards
##   phase2_panel.png    1-E selected: stats text + fusion buttons (no recipe) + 조합식
##   phase2_recipe.png   battle recipe book open (2-J revealed, rest ???)
##   phase2_floater.png  enemy hit mid-walk (damage numbers, 40 normal / 56 crit)
## Prints live draw calls per shot and PHASE2_SHOT_OK.
## The GameState save is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/phase2-shots"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("PHASE2_SHOT_FAIL: GameState autoload missing")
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
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var ok: bool = await _run()
	_restore()
	if ok:
		print("PHASE2_SHOT_OK")
		get_tree().quit(0)
	else:
		print("PHASE2_SHOT_FAIL")
		get_tree().quit(1)


func _run() -> bool:
	var ok: bool = true
	# Shot 1: gallery, all 51 unlocked — every grade name + color.
	var lobby: Control = await _instantiate_lobby()
	if lobby == null:
		return false
	var all_ids: Array = lobby.call("_gallery_tower_ids")
	var obtained: Dictionary = {}
	for tid in all_ids:
		obtained[str(tid)] = true
	_gs.obtained_towers = obtained
	lobby.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	lobby = await _instantiate_lobby()
	if lobby == null:
		return false
	lobby.call("_open_gallery")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	print("[gallery] cards=%d obtained=%d" % [all_ids.size(), obtained.size()])
	ok = _capture(OUT_DIR + "/phase2_gallery.png") and ok
	lobby.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

	# Battle shots.
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("PHASE2_SHOT_FAIL: main scene failed to load")
		return false
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var b: Battle = _battle
	b.debug_simulate()
	# Shot 2: expanded bench — grade-colored mini gallery cards.
	for tid in ["1-A", "1-C", "1-E", "1-G", "2-J", "2-K", "3-A", "3-F", "4-A", "5-A", "6-A", "H-1", "H-4", "H-5"]:
		b._bench_add(b.data.tower(tid), 0)
	b._refresh_bench()
	b._bench_expand_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	ok = await _shot("phase2_bench", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	b._bench_expand_button.pressed.emit()
	await get_tree().process_frame
	# Shot 3: info panel — 1-E selected (stats + fusion, no recipe).
	var tower1e: Tower = _place(b, "1-E")
	if tower1e != null:
		b._select_tower(tower1e)
		await get_tree().process_frame
		await get_tree().process_frame
		print("[panel] stats=%s" % b._select_stats.text.replace("\n", " | "))
		ok = await _shot("phase2_panel", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	else:
		print("[panel] could not place 1-E")
		ok = false
	# Shot 4: battle recipe book (2-J revealed, rest ???).
	b.discovered_recipes["2-J"] = true
	b._open_battle_recipe_book()
	await get_tree().process_frame
	await get_tree().process_frame
	ok = await _shot("phase2_recipe", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	b._recipe_panel.visible = false
	await get_tree().process_frame
	# Shot 5: floating text — spawn one enemy and hit it (non-lethal).
	b._spawn_enemy("e-s1-tank")
	await get_tree().process_frame
	await get_tree().process_frame
	var target: Enemy = null
	for e in b.enemies:
		if is_instance_valid(e) and e.alive:
			target = e
			break
	if target != null:
		var target_pos: Vector3 = target.global_position
		target.take_damage(10.0, "physical", b.data.tower("1-A"), true)
		await get_tree().create_timer(0.25).timeout
		await get_tree().process_frame
		ok = await _shot("phase2_floater", 12.0, Vector3(target_pos.x, 0, target_pos.z)) and ok
	else:
		print("[floater] no enemy spawned, skipping")
		ok = false
	_battle.queue_free()
	_battle = null
	await get_tree().process_frame
	await get_tree().process_frame
	return ok


func _place(b: Battle, tid: String) -> Tower:
	var tdef: Dictionary = b.data.tower(tid)
	b.bench = [tdef]
	b.placing_def = tdef
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				if b._place_tower_at(cell):
					b._cancel_placing()
					return b.field[cell] as Tower
	b._cancel_placing()
	return null


func _instantiate_lobby() -> Control:
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("PHASE2_SHOT_FAIL: lobby scene failed to load")
		return null
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	return lobby


func _shot(fname: String, ortho: float, target: Vector3) -> bool:
	var b: Battle = _battle
	b.ortho_size = ortho
	b.cam_target = target
	b._update_camera()
	await get_tree().process_frame
	await get_tree().process_frame
	var live: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] %s live in frame: %d (ortho=%.1f)" % [fname, live, ortho])
	return _capture(OUT_DIR + "/" + fname + ".png")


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
	_gs.start_with_carryover = false
	_gs.save_game()
