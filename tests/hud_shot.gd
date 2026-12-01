extends Node
## Battle HUD before/after render check (2026-11-30, HUD rework round).
## Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/hud_shot.tscn -- tag=before
## Captures into ~/workspace/hud-rework/ with the HUD VISIBLE:
##   <tag>_hud.png       default top bar + bottom bar, prep, 3 towers placed
##   <tag>_bench.png     bench with several stacks (expanded if the
##                       expand control exists, collapsed otherwise)
##   <tag>_merchant.png  merchant forced available (button enabled state)
##   <tag>_floater.png   an enemy hit mid-walk (floating text if present)
## Also prints live draw calls per shot and HUD_SHOT_OK.
## The GameState save is snapshotted and restored on exit.
## Defensive: works on the pre-rework battle too (new HUD controls are
## probed with get(), never assumed).

const OUT_DIR := "/home/hatch/workspace/hud-rework"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _tag() -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("tag="):
			return str(a).trim_prefix("tag=")
	return "before"


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("HUD_SHOT_FAIL: GameState autoload missing")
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
		print("HUD_SHOT_OK")
		get_tree().quit(0)
	else:
		print("HUD_SHOT_FAIL")
		get_tree().quit(1)


func _run(tag: String) -> bool:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("HUD_SHOT_FAIL: main scene failed to load")
		return false
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var b: Battle = _battle
	# 3 towers on the field + a bench with several distinct stacks.
	b.debug_simulate()
	for tid in ["1-B", "1-C", "1-D", "1-E", "2-A", "2-B", "3-A"]:
		b.bench.append(b.data.tower(tid))
	b._refresh_bench()
	var ok: bool = true
	# Shot 1: default HUD, wide framing.
	ok = await _shot(tag + "_hud", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	# Shot 2: bench — expand if the control exists (post-rework).
	var expand_btn: Button = b.get("_bench_expand_button") as Button
	if expand_btn != null:
		expand_btn.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		print("[bench] expanded=%s" % str(b.get("_bench_expanded")))
	else:
		print("[bench] no expand control (pre-rework), collapsed shot")
	ok = await _shot(tag + "_bench", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	if expand_btn != null:
		expand_btn.pressed.emit()
		await get_tree().process_frame
	# Shot 3: merchant available — the merchant button enabled state.
	b.merchant_available = true
	b._merchant_state = 2
	if b._merchant_root != null:
		b._merchant_root.visible = true
	b._update_hud()
	await get_tree().process_frame
	await get_tree().process_frame
	ok = await _shot(tag + "_merchant", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	b.merchant_available = false
	b._merchant_state = 0
	if b._merchant_root != null:
		b._merchant_root.visible = false
	# Shot 4: floating text — spawn one enemy and hit it (non-lethal).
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
		# Frame the enemy so the popup is in view (use the pre-hit
		# position — the enemy may have moved or died since).
		b.ortho_size = 12.0
		b.cam_target = Vector3(target_pos.x, 0, target_pos.z)
		b._update_camera()
		await get_tree().process_frame
		await get_tree().process_frame
		ok = await _shot(tag + "_floater", 12.0, b.cam_target) and ok
	else:
		print("[floater] no enemy spawned, skipping")
	_battle.queue_free()
	_battle = null
	await get_tree().process_frame
	await get_tree().process_frame
	return ok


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
	_gs.beads = int(_snap["beads"])
	_gs.bead_updated_at = int(_snap["bead_at"])
	_gs.start_with_carryover = false
	_gs.save_game()
