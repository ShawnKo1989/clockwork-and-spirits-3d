extends Node
## M5 headless probe — merchant/well fixed spots + carved stream +
## tier-scaled attacks + slot floors.
## Run: godot --headless --path <project> res://tests/npc_probe.tscn
## Checks (all 10 stages, then S1 interaction checks):
##  * well plaza + merchant stall sit at their FIXED grid-relative
##    spots (well (-hw-2.5, -(hd+1.5)), stall (hw+3.5, -(hd+0.5))),
##    outside the field, with stall/ring nodes present and visible.
##  * slot floors intact: 77/81/103/110/128/132/161/158/195/214
##    (total buildable = slots + S6 sealed).
##  * stream is carved, not flat: StreamWater/StreamBank/StreamFoam
##    named meshes exist with vertex y dipping below -0.4.
##  * static draw-call estimate stays < 190 on every stage.
##  * S1: merchant always slides to the stall spot (not a random
##    one), clicking the well/merchant opens their panels, clicking
##    the empty stall shows the "comes after the wave" message.
##  * tier scaling: Battle.tier_visual_scale 1.0/1.44/2.10 for
##    T1/T3/T6; a T6 projectile is ~2.1x a T1 one; a T6 hit burst
##    is ~2.1x a T1 one.
## Prints NPC_PROBE_OK on success, NPC_PROBE_FAIL otherwise.
## The GameState save is snapshotted at start and restored on exit.

const EXPECT_SLOTS: Array = [77, 81, 103, 110, 128, 132, 161, 158, 195, 214]

var _failures: Array = []
var _step: int = 0
var _gs: Node = null
var _battle: Battle = null
var _stage_n: int = 1
var _snap: Dictionary = {}


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	Engine.time_scale = 1.0
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
		_battle = null
	if _gs != null and not _snap.is_empty():
		_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
		_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
		_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
		_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
		_gs.selected_stage = str(_snap["selected"])
		_gs.start_with_carryover = false
	if _failures.is_empty():
		print("NPC_PROBE_OK")
		get_tree().quit(0)
	else:
		print("NPC_PROBE_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		_failures.append("GameState autoload missing")
		_finish()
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
	_gs.discovered_recipes = {}
	_gs.obtained_towers = {}
	_stage_n = 1
	_step = 1


func _process(_delta: float) -> void:
	match _step:
		1:
			_load_battle("stage-%d" % _stage_n)
			_step = 2
		2:
			_check_stage_scene(_battle, _stage_n)
			_free_battle()
			_step = 3
		3:
			_stage_n += 1
			if _stage_n <= 10:
				_step = 1
			else:
				_step = 4
		4:
			_load_battle("stage-1")
			_step = 5
		5:
			_check_s1_interactions(_battle)
			_step = 6
		6:
			_check_tier_scaling(_battle)
			_free_battle()
			_finish()


func _load_battle(stage_id: String) -> void:
	_gs.selected_stage = stage_id
	_gs.start_with_carryover = false
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)


func _free_battle() -> void:
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
	_battle = null


func _mesh_y_range(mi: MeshInstance3D) -> Array:
	if mi == null or mi.mesh == null or not (mi.mesh is ArrayMesh):
		return []
	var arrays: Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
		return []
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ymin: float = 1e9
	var ymax: float = -1e9
	for v in verts:
		ymin = minf(ymin, v.y)
		ymax = maxf(ymax, v.y)
	return [ymin, ymax]


func _check_stage_scene(b: Battle, n: int) -> void:
	var hw: float = float(b.cols) * Battle.TILE * 0.5 + 1.0
	var hd: float = float(b.rows) * Battle.TILE * 0.5 + 1.0
	# --- fixed NPC spots (grid-relative formulas) ---
	var exp_well := Vector3(-hw - 2.5, -0.25, -(hd + 1.5))
	var exp_stall := Vector3(hw + 3.5, -0.25, -(hd + 0.5))
	_check(b._well_pos.distance_to(exp_well) < 0.01, "S%d well at fixed plaza %s (got %s)" % [n, str(exp_well), str(b._well_pos)])
	_check(b._merchant_spot.distance_to(exp_stall) < 0.01, "S%d stall at fixed spot %s (got %s)" % [n, str(exp_stall), str(b._merchant_spot)])
	_check(absf(b._well_pos.x) > hw and absf(b._well_pos.z) > hd, "S%d well outside the field" % n)
	_check(absf(b._merchant_spot.x) > hw, "S%d stall outside the field" % n)
	_check(b._well_node != null and b._well_node.visible, "S%d well node present" % n)
	_check(b._merchant_stall != null and b._merchant_stall.visible, "S%d stall node present (visible even while merchant is away)" % n)
	_check(b._well_ring != null and b._merchant_ring != null, "S%d glow rings present" % n)
	_check(b._merchant_root != null and not b._merchant_root.visible, "S%d merchant hidden before arrival" % n)
	# --- slot floors intact (slots + S6 sealed) ---
	var total_slots: int = 0
	for y in range(b.rows):
		for x in range(b.cols):
			var cell := Vector2i(x, y)
			if b.is_path_cell(cell) or b.obstacle_cells.has(cell) or cell == b.core_cell:
				continue
			total_slots += 1
	_check(total_slots == int(EXPECT_SLOTS[n - 1]), "S%d slot floor %d (got %d)" % [n, int(EXPECT_SLOTS[n - 1]), total_slots])
	# --- carved stream (same code path on every stage) ---
	var water := b.get_node_or_null("StreamWater") as MeshInstance3D
	var bank := b.get_node_or_null("StreamBank") as MeshInstance3D
	var foam := b.get_node_or_null("StreamFoam") as MeshInstance3D
	_check(water != null and bank != null and foam != null, "S%d stream meshes named + present" % n)
	if water != null:
		var wr: Array = _mesh_y_range(water)
		_check(not wr.is_empty() and float(wr[0]) < -0.4 and float(wr[1]) > -0.35, "S%d water carved: y %.2f..%.2f (flat was -0.20)" % [n, float(wr[0]) if not wr.is_empty() else 0.0, float(wr[1]) if not wr.is_empty() else 0.0])
	if bank != null:
		var br: Array = _mesh_y_range(bank)
		_check(not br.is_empty() and float(br[0]) < -0.45, "S%d bank carved: ymin %.2f" % [n, float(br[0]) if not br.is_empty() else 0.0])
	# --- draw budget ---
	var est: Dictionary = b.estimate_draw_calls()
	_check(int(est["total"]) < 190, "S%d static draw estimate < 190 (got %d)" % [n, int(est["total"])])
	print("[drawcalls] S%d static total~%d (slots=%d)" % [n, int(est["total"]), total_slots])


func _check_s1_interactions(b: Battle) -> void:
	# Well click opens/closes the panel (prep, no pause).
	var well_screen: Vector2 = b.camera.unproject_position(b._well_pos)
	b._on_click(well_screen)
	_check(b._well_panel.visible, "S1 clicking the well plaza opens the panel")
	b._on_click(well_screen)
	_check(not b._well_panel.visible, "S1 clicking the well again closes it")
	# Empty stall tap answers instead of silently doing nothing.
	var stall_screen: Vector2 = b.camera.unproject_position(b._merchant_spot)
	b._on_click(stall_screen)
	_check(str(b._message_label.text).contains("상인"), "S1 tapping the empty stall explains when he comes (got '%s')" % str(b._message_label.text))
	# Merchant always arrives AT the stall spot (not a random one).
	b.merchant_threshold = 1
	b._roll_merchant()
	_check(b.merchant_available, "S1 merchant roll with threshold 1 appears")
	_check(b._merchant_state == 1, "S1 merchant sliding in (state=%d)" % b._merchant_state)
	b._tick_merchant(2.0)
	_check(b._merchant_state == 2, "S1 merchant slide-in completes (state=%d)" % b._merchant_state)
	_check(b._merchant_root.position.distance_to(b._merchant_spot) < 0.01, "S1 merchant arrived AT the stall %s (got %s)" % [str(b._merchant_spot), str(b._merchant_root.position)])
	var merch_screen: Vector2 = b.camera.unproject_position(b._merchant_root.position)
	b._on_click(merch_screen)
	_check(b._merchant_panel.visible, "S1 clicking the merchant opens the shop")
	b._merchant_panel.visible = false
	b.start_wave(0)
	_check(b._merchant_state == 3, "S1 merchant slides out on wave start (state=%d)" % b._merchant_state)
	b._tick_merchant(2.0)
	_check(b._merchant_state == 0 and not b._merchant_root.visible, "S1 merchant gone after slide-out (stall stays)")


func _check_tier_scaling(b: Battle) -> void:
	_check(absf(Battle.tier_visual_scale(1) - 1.0) < 0.001, "tier scale T1 = 1.00")
	_check(absf(Battle.tier_visual_scale(3) - 1.44) < 0.001, "tier scale T3 = 1.44")
	_check(absf(Battle.tier_visual_scale(6) - 2.10) < 0.001, "tier scale T6 = 2.10")
	# Real projectiles: T6 vs T1 streak scale. 6-B, not 6-A: 6-A
	# (and 6-D) are chain towers since the 2026-11-30 sheet patch
	# (chainTargets 4), so _fire_at takes the chain branch and never
	# spawns a Projectile for them. 6-B is tier 6 with no chain, so
	# it fires a real projectile with the same T6 streak scale.
	b._spawn_enemy("e-s1-basic")
	var enemy: Enemy = b.enemies[0]
	var muzzle := Vector3(0, 1.0, 0)
	b._fire_at(muzzle, enemy, b.data.tower("6-B"), 1.0)
	var proj6: Projectile = null
	var proj1: Projectile = null
	for c in b.get_children():
		if c is Projectile:
			if proj6 == null:
				proj6 = c
	b._fire_at(muzzle, enemy, b.data.tower("1-A"), 1.0)
	for c in b.get_children():
		if c is Projectile and c != proj6:
			proj1 = c
	_check(proj6 != null and proj1 != null, "T6 + T1 projectiles fired")
	if proj6 != null and proj1 != null:
		var s6: float = (proj6.get("_mesh") as MeshInstance3D).scale.x
		var s1: float = (proj1.get("_mesh") as MeshInstance3D).scale.x
		# 6-B is fire: base streak 0.9 (physical was 0.7), so the T6
		# streak is 0.9 * 2.1 = 1.89 — same 2.1x tier scale.
		_check(absf(s6 - 0.9 * 2.1) < 0.05, "T6 projectile streak x %.2f (expect 1.89)" % s6)
		_check(absf(s1 - 0.7) < 0.05, "T1 projectile streak x %.2f (expect 0.70)" % s1)
	# Hit bursts: T6 radius ~2.1x T1.
	b._spawn_hit_effect(Vector3(0, 1, 0), Color(1, 0, 0), 0.55, "physical", 6)
	b._spawn_hit_effect(Vector3(0, 1, 0), Color(1, 0, 0), 0.55, "physical", 1)
	var radii: Array = []
	for e in b._effects:
		var node: MeshInstance3D = e["node"]
		if node != null and node.mesh is SphereMesh:
			radii.append((node.mesh as SphereMesh).radius)
	_check(radii.size() >= 2, "hit bursts spawned (%d)" % radii.size())
	if radii.size() >= 2:
		var r6: float = float(radii[radii.size() - 2])
		var r1: float = float(radii[radii.size() - 1])
		_check(absf(r6 - 0.3 * 0.55 * 2.1) < 0.02, "T6 burst radius %.3f (expect 0.347)" % r6)
		_check(absf(r1 - 0.3 * 0.55) < 0.02, "T1 burst radius %.3f (expect 0.165)" % r1)
