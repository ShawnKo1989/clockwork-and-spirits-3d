extends Node
## Stage-2 solo verification (2026-12-03, round 50). Run under Xvfb
## + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/stage2_verify.tscn
## Captures into ~/workspace/stage2-verification/:
##   stage2_map.png    full 21x15 map fitted, towers on a block + pad
##   stage2_flood.png  both entrances pouring at once (~6s in)
##   stage2_cores.png  red core line close-up (east end)
##   stage2_hills.png  block hill close-up with a tower on it
##   stage2_pan.png    camera panned east (pan works on the big map)
## Asserts (printed, STAGE2_VERIFY_OK/FAIL):
##   * S2 grid 21x15, 3 entrances, 3 cores, every path ends at a core
##   * slots == slotCount (137 after Ch.54 full 3-cell roadbed,
##     was 192 / 212), 61 block obstacles (buildable,
##     pad_top_y 0.85) + 42 wall obstacles (not buildable)
##   * S2 is a flood stage (_is_flood_stage, not _flat_pads):
##     _flood_total == 700, queue split over 3 paths, start button
##     once (second start is a no-op), boss speedScale 1.2x flood
##   * cores are RED (material albedo == DesignTokens.DANGER)
##   * boss HP x2 (e-s1-boss-10 1800, e-s2-boss-15 2430), non-boss kept
##   * regression: S1 still flood + flat pads (28x13 U-map, Ch.61);
##     S3 now flood too (Ch.55, 24x17, 230 slots, 5 cores)
##     (wave mode) with its data untouched (15x11, 125 slots)
## Prints STAGE2_VERIFY_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/stage2-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _failures: Array = []
var _battle: Battle = null
var _step: int = 0
var _step_t0: int = 0
var _flood_t0: int = 0
var _busy: bool = false # re-entrancy guard: _process re-fires while an awaited _capture is pending


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _capture(path: String) -> bool:
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d" % [path, img.get_width(), img.get_height()])
	return img.save_png(path) == OK


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAGE2_VERIFY_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(true),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"evo_stages": _gs.evo_stone_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
		"save_text": FileAccess.get_file_as_string(GameState.SAVE_PATH) if FileAccess.file_exists(GameState.SAVE_PATH) else "",
	}
	_gs.skill_unlocked = {"1-A": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 500
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_step = 0
	_step_t0 = Time.get_ticks_msec()


func _restore() -> void:
	if _snap.is_empty() or _gs == null:
		return
	Engine.time_scale = 1.0
	_gs.skill_unlocked = (_snap["unlocked"] as Dictionary).duplicate(true)
	_gs.skill_upgrades = (_snap["upgrades"] as Dictionary).duplicate(true)
	_gs.evolution_stones = int(_snap["stones"])
	_gs.gold = int(_snap["gold"])
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.evo_stone_stages = (_snap["evo_stages"] as Array).duplicate()
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.selected_stage = str(_snap["selected"])
	if str(_snap["save_text"]) != "":
		var f: FileAccess = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(str(_snap["save_text"]))
	else:
		_gs.save_game()


func _load_battle(stage_id: String) -> Battle:
	_gs.selected_stage = stage_id
	_gs.start_with_carryover = false
	var packed: PackedScene = load("res://scenes/main.tscn")
	var b: Battle = packed.instantiate()
	add_child(b)
	return b


func _free_battle() -> void:
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
		_battle = null


func _core_nodes(b: Battle) -> Array:
	var out: Array = []
	var stack: Array = [b]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh is CylinderMesh:
				var cm := mi.mesh as CylinderMesh
				if is_equal_approx(cm.height, 1.6) and is_equal_approx(cm.top_radius, 0.35):
					out.append(mi)
		for c in n.get_children():
			stack.append(c)
	return out


func _fit_camera(b: Battle, target: Vector3, ortho: float) -> void:
	b.cam_target = target
	b.ortho_size = ortho
	b._update_camera()


func _process(_delta: float) -> void:
	if _busy:
		return
	match _step:
		0:
			# Load S2, static asserts, demo towers, full-map shot.
			_battle = _load_battle("stage-2")
			_step = 1
			_step_t0 = Time.get_ticks_msec()
		1:
			if Time.get_ticks_msec() - _step_t0 < 1500:
				return
			var b: Battle = _battle
			var st: Dictionary = b.stage
			_check(b.cols == 21 and b.rows == 15, "S2 grid 21x15 (got %dx%d)" % [b.cols, b.rows])
			_check(b.path_worlds.size() == 3, "S2 entrances 3 (got %d)" % b.path_worlds.size())
			_check(b.core_cells.size() == 3, "S2 cores 3 (got %d)" % b.core_cells.size())
			for pi in range(b.path_worlds.size()):
				var wpts: Array = b.path_worlds[pi]
				var end_cell: Vector2i = b.world_to_cell(Vector3((wpts[wpts.size() - 1] as Vector3).x, 0, (wpts[wpts.size() - 1] as Vector3).z))
				_check(b.core_cells.has(end_cell), "S2 path %d ends at core %s" % [pi, str(end_cell)])
			var counted: int = 0
			var blocks: int = 0
			var walls: int = 0
			for y in range(b.rows):
				for x in range(b.cols):
					var cell: Vector2i = Vector2i(x, y)
					if b.is_slot_cell(cell):
						counted += 1
					if str(b.obstacle_cells.get(cell, "")) == "block":
						blocks += 1
					elif str(b.obstacle_cells.get(cell, "")) == "wall":
						walls += 1
			_check(counted == int(st.get("slotCount", 0)), "S2 slots %d == slotCount %d" % [counted, int(st.get("slotCount", 0))])
			_check(blocks == 61, "S2 block obstacles 61 (got %d)" % blocks)
			_check(walls == 42, "S2 wall obstacles 42 (got %d)" % walls)
			_check(b._is_flood_stage and not b._flat_pads, "S2 is flood stage, not flat pads")
			_check(b._pad_mesh != null and b._pad_mesh.visible, "S2 hill pads visible")
			_check(is_equal_approx(b.pad_top_y(Vector2i(4, 7)), 0.85), "S2 block pad top y 0.85")
			_check(is_equal_approx(b.pad_top_y(Vector2i(12, 1)), 0.5), "S2 normal pad top y 0.5")
			_check(b.is_slot_cell(Vector2i(4, 7)), "S2 block cell is a build slot")
			_check(not b.is_slot_cell(Vector2i(10, 0)), "S2 wall cell is not a slot")
			# Core color: every core crystal reads RED.
			var cores: Array = _core_nodes(b)
			_check(cores.size() == 3, "S2 core crystal nodes 3 (got %d)" % cores.size())
			for cn in cores:
				var mat: Material = (cn as MeshInstance3D).material_override
				_check(mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_color == DesignTokens.DANGER, "S2 core material is DANGER red")
			# Boss HP x2 (data check).
			# Boss / mob HP (Ch.59 x0.8 boss + x1.1 mob, then Ch.67 a
			# further x0.8 boss = x0.64 cumulative): expectations
			# updated for Ch.67 by the fluid-movement round — the old
			# x2-era values (1800/2430/16200/20/38) went stale in Ch.59.
			_check(int(b.data.enemy("e-s1-boss-10").get("hp", 0)) == 768, "boss e-s1-boss-10 hp 768 (x0.64)")
			_check(int(b.data.enemy("e-s2-boss-15").get("hp", 0)) == 1555, "boss e-s2-boss-15 hp 1555 (x0.64)")
			_check(int(b.data.enemy("e-s10-boss-30").get("hp", 0)) == 10368, "boss e-s10-boss-30 hp 10368 (x0.64)")
			_check(int(b.data.enemy("e-s1-basic").get("hp", 0)) == 22, "non-boss e-s1-basic hp 22 (x1.1)")
			_check(int(b.data.enemy("e-s2-fast-elite").get("hp", 0)) == 42, "elite e-s2-fast-elite hp 42 (x1.1)")
			# Demo towers: block hill, normal pad, near core. Wall must refuse.
			var td: Dictionary = b.data.tower("1-A")
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(4, 7)), "tower placed on block (4,7)")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(12, 1)), "tower placed on pad (12,1)")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(19, 3)), "tower placed near core (19,3)")
			b._cancel_placing()
			b.placing_def = td
			_check(not b._place_tower_at(Vector2i(10, 0)), "wall cell refuses tower")
			b._cancel_placing()
			var t1: Tower = b.field.get(Vector2i(4, 7))
			_check(t1 != null and is_equal_approx(t1.position.y, 0.85), "tower on block stands at y 0.85")
			var aspect: float = 1280.0 / 720.0
			_fit_camera(b, Vector3.ZERO, maxf(float(b.rows) * Battle.TILE * 1.12, float(b.cols) * Battle.TILE / aspect * 1.12))
			_step = 2
			_step_t0 = Time.get_ticks_msec()
		2:
			# Full-map shot, then start the flood (single press).
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage2_map.png"), "stage2_map.png saved")
			_battle.start_wave()
			_check(_battle.phase == "fighting", "S2 flood started (phase fighting)")
			_check(_battle._flood_total == 700, "S2 flood total 700 (got %d)" % _battle._flood_total)
			var shares: Dictionary = {0: 0, 1: 0, 2: 0}
			var boss_ev: Dictionary = {}
			var mob_max_sc: float = 0.0
			for ev in _battle.spawn_events:
				var pi: int = int(ev.get("pathIdx", 0))
				shares[pi] = int(shares.get(pi, 0)) + 1
				if str(ev.get("enemyId", "")) == _battle._final_boss_id:
					boss_ev = ev
				else:
					mob_max_sc = maxf(mob_max_sc, float(ev.get("speedScale", 0.0)))
			_check(int(shares[0]) > 0 and int(shares[1]) > 0 and int(shares[2]) > 0, "flood queue split over 3 paths (%s)" % str(shares))
			_check(not boss_ev.is_empty(), "final boss queued last (%s)" % str(_battle._final_boss_id))
			if not boss_ev.is_empty():
				var expect: float = _battle._flood_scale_at(1.0).y * Battle.FLOOD_BOSS_SPEED_MULT
				_check(is_equal_approx(float(boss_ev.get("speedScale", 0.0)), expect), "boss speedScale %.3f == flood x FLOOD_BOSS_SPEED_MULT" % float(boss_ev.get("speedScale", 0.0)))
				_check(float(boss_ev.get("speedScale", 0.0)) > mob_max_sc, "boss speedScale %.3f > mob max %.3f" % [float(boss_ev.get("speedScale", 0.0)), mob_max_sc])
			_check(is_equal_approx(Battle.FLOOD_BOSS_SPEED_MULT, Battle.FLOOD_SPEED_MULT), "FLOOD_BOSS_SPEED_MULT == FLOOD_SPEED_MULT (1.2)")
			# Second press must be a no-op.
			var ev_n: int = _battle.spawn_events.size()
			_battle.start_wave()
			_check(_battle.spawn_events.size() == ev_n and _battle._flood_total == 700, "second start press is a no-op")
			# Camera on the west half (both entrances) for the flood shot.
			_fit_camera(_battle, Vector3(-10, 0, 0), 20.0)
			_flood_t0 = Time.get_ticks_msec()
			_step = 3
			_busy = false
		3:
			# Wait for the flood to pour (wall-clock cap 30s: under
			# Xvfb software rendering the game clock runs slower
			# than wall time, so wait on spawned count, not seconds).
			if _battle._flood_spawned < 60 and Time.get_ticks_msec() - _flood_t0 < 30000:
				return
			var b2: Battle = _battle
			var top_n: int = 0
			var bot_n: int = 0
			for e in b2.enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				if e.position.x < -5.0:
					if e.position.z < -5.0:
						top_n += 1
					elif e.position.z > 5.0:
						bot_n += 1
			print("[flood] spawned=%d alive=%d top-west=%d bottom-west=%d (wall %dms)" % [b2._flood_spawned, b2.enemies.size(), top_n, bot_n, Time.get_ticks_msec() - _flood_t0])
			_check(b2._flood_spawned > 50, "flood spawned >50 (got %d)" % b2._flood_spawned)
			_check(top_n > 0 and bot_n > 0, "both entrances pouring at once (top %d, bottom %d)" % [top_n, bot_n])
			_busy = true
			_check(await _capture(OUT_DIR + "/stage2_flood.png"), "stage2_flood.png saved")
			# Cores close-up.
			_fit_camera(b2, Vector3(20, 0, -2), 12.0)
			_step = 4
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		4:
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage2_cores.png"), "stage2_cores.png saved")
			# Block hill close-up (tower on the left-middle block).
			_fit_camera(_battle, Vector3(-12, 0, 0), 12.0)
			_step = 5
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		5:
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage2_hills.png"), "stage2_hills.png saved")
			# Pan east: the big map must be pannable to the far end.
			_fit_camera(_battle, Vector3(14, 0, 0), 20.0)
			_step = 6
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		6:
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage2_pan.png"), "stage2_pan.png saved")
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 7
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		7:
			# Regression: S1 still flood + flat pads.
			_battle = _load_battle("stage-1")
			_step = 8
			_step_t0 = Time.get_ticks_msec()
		8:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			_busy = true
			var s1: Battle = _battle
			_check(s1._is_flood_stage and s1._flat_pads, "S1 still flood + flat pads")
			# S1 grid 28x13 (Ch.61 central U-map; was 16x17).
			_check(s1.cols == 28 and s1.rows == 13, "S1 grid 28x13 (Ch.61)")
			_check(is_equal_approx(s1.pad_top_y(Vector2i(1, 1)), 0.0), "S1 pad top y 0.0")
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 9
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		9:
			# Regression: S3 is flood now (Ch.55), data matches the
			# flood build, and its cores are red too.
			_battle = _load_battle("stage-3")
			_step = 10
			_step_t0 = Time.get_ticks_msec()
		10:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s3: Battle = _battle
			_check(s3._is_flood_stage, "S3 is flood (Ch.55)")
			_check(s3.cols == 24 and s3.rows == 17, "S3 grid 24x17")
			_check(int(s3.stage.get("slotCount", 0)) == 230, "S3 slotCount 230")
			_check((s3.stage.get("obstacles", []) as Array).size() == 185, "S3 obstacles 185")
			var cores3: Array = _core_nodes(s3)
			_check(cores3.size() == 5, "S3 core crystal nodes 5 (got %d)" % cores3.size())
			for cn in cores3:
				var mat3: Material = (cn as MeshInstance3D).material_override
				_check(mat3 is StandardMaterial3D and (mat3 as StandardMaterial3D).albedo_color == DesignTokens.DANGER, "S3 core material is DANGER red")
			_free_battle()
			_restore()
			if _failures.is_empty():
				print("STAGE2_VERIFY_OK")
				get_tree().quit(0)
			else:
				print("STAGE2_VERIFY_FAIL: %s" % str(_failures))
				get_tree().quit(1)
