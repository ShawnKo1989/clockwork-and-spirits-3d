extends Node
## HUD frame round shot harness (2026-12-02).
## Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/hud_frame_shot.tscn
## Captures into ~/workspace/hud-frame/:
##   prep.png      prep state, default HUD, 3 towers placed
##   combat.png    wave started, enemies walking
##   selected.png  a field tower selected (selection ring + range aura)
##   hover.png     a field tower hovered (hover ring)
##   bench.png     expanded bench, card 0 selected + placing armed
##   bench_hover.png  expanded bench, card 1 hovered
##   topbar.png    top bar close-up framing (recipe button legibility)
## Also prints live draw calls per shot, HUD control rects (for frame
## slice alignment), and HUD_FRAME_SHOT_OK.
## The GameState save is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/hud-frame"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("HUD_FRAME_SHOT_FAIL: GameState autoload missing")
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
		print("HUD_FRAME_SHOT_OK")
		get_tree().quit(0)
	else:
		print("HUD_FRAME_SHOT_FAIL")
		get_tree().quit(1)


func _run() -> bool:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("HUD_FRAME_SHOT_FAIL: main scene failed to load")
		return false
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var b: Battle = _battle
	b.debug_simulate()
	for tid in ["1-B", "1-C", "1-D", "1-E", "2-A", "2-B", "3-A"]:
		b._bench_add(b.data.tower(tid), 0)
	b._bench_add(b.data.tower("1-C"), 0)
	# Second row: force >7 stacks so the expanded bench shows two
	# rows and the 8/9/0 key hints (stacks 8-10) render.
	for tid in ["2-C", "2-D", "3-B", "3-C", "4-A", "4-B", "5-A"]:
		b._bench_add(b.data.tower(tid), 0)
	b._refresh_bench()
	_print_rects()
	var ok: bool = true
	ok = await _shot("prep", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	# Combat: start wave 1, let enemies walk in.
	b._on_start_wave_pressed()
	await get_tree().create_timer(2.0).timeout
	await get_tree().process_frame
	ok = await _shot("combat", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	# Selected tower: first field tower, framed close.
	var tower: Tower = null
	for t in b.field.values():
		if is_instance_valid(t):
			tower = t
			break
	if tower != null:
		b._select_tower(tower)
		await get_tree().process_frame
		await get_tree().process_frame
		var tp: Vector3 = tower.global_position
		print("[selected] tower=%s range=%s pos=%s" % [str(tower.def.get("name", "?")), str(tower.def.get("range", "?")), str(tp)])
		if b.has_method("_range_aura_radius"):
			print("[selected] aura_radius=%.2f (range %.1f cells x TILE %.1f)" % [float(b.call("_range_aura_radius", tower)), float(tower.def.get("range", 0.0)), 2.0])
		ok = await _shot("selected", 14.0, Vector3(tp.x, 0, tp.z)) and ok
		# Hover: same tower, selection cleared first so only hover shows.
		b._deselect()
		await get_tree().process_frame
		if b.has_method("_update_tower_hover"):
			# Aim at the tower's lower body (y 0.5): the picking ray
			# hits the ground ~0.57 from the base there, inside the
			# 1.1 picking radius. At the tower top (y 1.0) the offset
			# is ~1.13 — just outside it (same for click picking).
			var sp: Vector2 = b.camera.unproject_position(tp + Vector3(0, 0.5, 0))
			# Park the virtual mouse over the tower: _process clears the
			# hover ring whenever the cursor sits over a HUD control,
			# and the Xvfb cursor defaults to (0,0) — on the top bar.
			var mm := InputEventMouseMotion.new()
			mm.position = sp
			Input.parse_input_event(mm)
			b.call("_update_tower_hover", sp)
			await get_tree().process_frame
			print("[hover] hovered=%s" % str(b.get("_hovered_tower") != null))
			ok = await _shot("hover", 14.0, Vector3(tp.x, 0, tp.z)) and ok
			if b.has_method("_clear_tower_hover"):
				b.call("_clear_tower_hover")
	# Bench: expanded, card 0 selected + placing armed (hotkey path).
	var expand_btn: Button = b.get("_bench_expand_button") as Button
	if expand_btn != null:
		expand_btn.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
	if b.has_method("_hotkey_place"):
		b.call("_hotkey_place", 0)
		await get_tree().process_frame
		await get_tree().process_frame
		print("[bench] placing_idx=%s placing_def=%s" % [str(b.get("_placing_idx")), str(b.get("placing_def").get("name", "?"))])
		ok = await _shot("bench", 24.0, Vector3(-7.8, 0, -5.2)) and ok
		# Bench hover on card 1 while card 0 stays selected/placing.
		if b.has_method("_set_bench_hover"):
			b.call("_set_bench_hover", 1)
			await get_tree().process_frame
			ok = await _shot("bench_hover", 24.0, Vector3(-7.8, 0, -5.2)) and ok
			b.call("_set_bench_hover", -1)
		if b.has_method("_cancel_placing"):
			b.call("_cancel_placing")
	# Top bar: same framing as prep (recipe button legibility check).
	ok = await _shot("topbar", 24.0, Vector3(-7.8, 0, -5.2)) and ok
	_battle.queue_free()
	_battle = null
	await get_tree().process_frame
	await get_tree().process_frame
	return ok


func _print_rects() -> void:
	var b: Battle = _battle
	print("[rects] viewport=%s" % str(get_viewport().get_visible_rect().size))
	var names: Array = ["_hud_top_panel", "_mana_label", "_ether_label", "_enhance_label", "_wave_label", "_pause_btn", "_play_btn", "_ff_btn", "_recipe_button", "_settings_button", "_quit_button", "_bench_bottom_panel", "_summon_button", "_start_button", "_prep_label", "_bench_expand_button", "_bench_scroll", "_rune_bar", "_npc_shortcut_box", "_well_button", "_merchant_button"]
	for n in names:
		var c: Control = b.get(n) as Control
		if c == null:
			print("[rect] %s = null" % n)
		else:
			var r: Rect2 = c.get_global_rect()
			print("[rect] %s pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [n, r.position.x, r.position.y, r.size.x, r.size.y])
	var box: Container = b.get("_bench_box") as Container
	if box != null:
		for i in range(box.get_child_count()):
			var ch: Control = box.get_child(i) as Control
			if ch != null:
				var r2: Rect2 = ch.get_global_rect()
				print("[rect] bench_card[%d] pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [i, r2.position.x, r2.position.y, r2.size.x, r2.size.y])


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
