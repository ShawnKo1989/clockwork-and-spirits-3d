extends Node
## Stage-3 solo verification (2026-12-03, Ch.55).
## User map (image-027b26ca.png, top-center panel) + follow-ups:
##   * map clearly bigger than stage-2 (21x15): 24x17 (408 cells)
##   * entrances 3 cells wide FROM THE FIRST CELL (spawn cells
##     3 abreast: mouth = spine +-1 roadbed, exactly 3 wide)
##   * EVERY mob road >= 3 cells — not just the entrances: every
##     section (entrance, top-lane turns, merge below the center
##     square, channel entry, channel, pre-core) is asserted.
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/stage3_verify.tscn
## Captures into ~/workspace/stage3-verification/:
##   stage3_map.png        full 24x17 map, towers on square + pad
##   stage3_entrances.png  both entrances pouring 3-across at once
##   stage3_merge.png      merge below the center square + channel top
##   stage3_cores.png      red 5-core line close-up (bottom center)
## Asserts (printed, STAGE3_VERIFY_OK/FAIL):
##   * DATA: grid 24x17, 2 paths of 25 cells (union 50), 5 cores
##     [[11,16],[12,16],[9,16],[10,16],[13,16]] (core [11,16]),
##     every path ends at a core, legacy `path` == paths[0];
##     slots 230 == slotCount; 120 block obstacles (square 8 +
##     left 56 + right 56, pad_top_y 0.85) + 65 walls; roadbed 60
##     cells, disjoint from path/cores/obstacles; old altar gone
##     (modifiers [], no altarSlots, altar_cells empty)
##   * WIDTH: every centerline cell has a perpendicular contiguous
##     road band (centerline + roadbed + cores) of >= 3 cells;
##     mouth spine cells (3,0)/(20,0) are EXACTLY 3; named zones
##     (top-lane turns, merge below square, channel entry,
##     channel, pre-core) each >= 3
##   * LIVE: flood stage (_is_flood_stage, _wide_road_stage, not
##     _flat_pads, not _is_stage2): _flood_total == 900, queue
##     split 540/360 over the 2 paths (60:40), lanes +-2.4 whole
##     route (lane_max 2.4, flare_to_frac 0.0), final boss
##     e-s3-boss-15 queued LAST with flood-pace speedScale,
##     boss hp 2099 (Ch.59 x0.8, Ch.67 a further x0.8); start button
##     once (second press no-op)
##   * ENTRANCES: both pouring at once; mobs with distance < 6
##     span >= 3 distinct lateral cells at EACH entrance
##     (spawn 3-across, live-measured)
##   * CONTAINMENT (sampled every frame): every alive mob's
##     lateral distance from its own path centerline <= 2.45
##     anywhere, no mob center ever in a wall/block cell; mobs
##     observed past the merge (distance > 30) with wide lanes
##   * CORES: all 5 core crystals are DANGER red
##   * Regression: S1 still flood + flat pads (lane_max 1.2,
##     flood total 500); S2 data untouched (21x15, paths
##     24/26/27, roadbed 75, slots 137, _is_stage2); S4 still
##     classic wave mode (16x11, slotCount 128, not flood)
## Prints STAGE3_VERIFY_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/stage3-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _failures: Array = []
var _battle: Battle = null
var _step: int = 0
var _step_t0: int = 0
var _flood_t0: int = 0
var _busy: bool = false
var _sampling: bool = false
var _max_lat: float = 0.0
var _violations: int = 0
var _lat_violations: int = 0
var _cell_violations: int = 0
var _violation_log: Array = []
var _sampled: int = 0
var _past_merge: int = 0
var _past_merge_wide: int = 0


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
	_sampling = false
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
		_battle = null


func _cores_equal(got: Array, want: Array) -> bool:
	if got.size() != want.size():
		return false
	for i in range(got.size()):
		if int(got[i][0]) != int(want[i][0]) or int(got[i][1]) != int(want[i][1]):
			return false
	return true


func _fit_camera(b: Battle, target: Vector3, ortho: float) -> void:
	b.cam_target = target
	b.ortho_size = ortho
	b._update_camera()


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


func _band_run(b: Battle, band: Dictionary, cell: Vector2i, perp: Vector2i) -> int:
	var run: int = 1
	for sgn in [1, -1]:
		var n: Vector2i = cell
		while true:
			n += perp * sgn
			if band.has(n):
				run += 1
			else:
				break
	return run


func _sample_containment() -> void:
	if not _sampling:
		return
	if _battle == null or not is_instance_valid(_battle):
		return
	if _battle.phase != "fighting":
		return
	for e in _battle.enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		if e.path_total <= 0.0:
			continue
		_sampled += 1
		var c: Vector3 = e._pos_at(e.distance)
		var lat: float = Vector2(e.position.x - c.x, e.position.z - c.z).length()
		_max_lat = maxf(_max_lat, lat)
		if e.distance > 30.0:
			_past_merge += 1
			if absf(e.lane_offset) > 1.2:
				_past_merge_wide += 1
		if lat > 2.45:
			_lat_violations += 1
			_violations += 1
			if _violation_log.size() < 5:
				_violation_log.append("lat %.2f > 2.45 at dist %.1f pos %s" % [lat, e.distance, str(e.position)])
		var cell: Vector2i = _battle.world_to_cell(e.position)
		var kind: String = str(_battle.obstacle_cells.get(cell, ""))
		if kind == "wall" or kind == "block":
			_cell_violations += 1
			_violations += 1
			if _violation_log.size() < 5:
				_violation_log.append("in %s cell %s at dist %.1f pos %s" % [kind, str(cell), e.distance, str(e.position)])


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAGE3_VERIFY_FAIL: GameState autoload missing")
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


func _process(_delta: float) -> void:
	if _busy:
		return
	_sample_containment()
	match _step:
		0:
			_battle = _load_battle("stage-3")
			_step = 1
			_step_t0 = Time.get_ticks_msec()
		1:
			if Time.get_ticks_msec() - _step_t0 < 1500:
				return
			var b: Battle = _battle
			var st: Dictionary = b.stage
			# --- data: grid / paths / cores ---
			_check(b.cols == 24 and b.rows == 17, "S3 grid 24x17 (got %dx%d)" % [b.cols, b.rows])
			_check(b.cols * b.rows > 21 * 15, "S3 map bigger than S2 (408 > 315 cells)")
			_check(b.path_worlds.size() == 2, "S3 entrances 2 (got %d)" % b.path_worlds.size())
			_check(b.core_cells.size() == 5, "S3 cores 5 (got %d)" % b.core_cells.size())
			var paths: Array = st.get("paths", [])
			_check(paths.size() == 2, "S3 has 2 paths in data")
			var lens: Array = []
			var center: Dictionary = {}
			for p in paths:
				var cells: Array = p.get("cells", [])
				lens.append(cells.size())
				for c in cells:
					center[Vector2i(int(c[0]), int(c[1]))] = true
			_check(str(lens) == "[25, 25]", "S3 path lengths 25/25 (got %s)" % str(lens))
			_check(center.size() == 50, "S3 path union 50 cells (got %d)" % center.size())
			_check(st.get("path", []) == (paths[0] as Dictionary).get("cells", []), "S3 legacy path == paths[0]")
			var cores: Array = st.get("cores", [])
			_check(_cores_equal(cores, [[11, 16], [12, 16], [9, 16], [10, 16], [13, 16]]), "S3 cores bottom-center line (got %s)" % str(cores))
			_check(Vector2i(int(st.get("core", [0, 0])[0]), int(st.get("core", [0, 0])[1])) == Vector2i(11, 16), "S3 core [11,16]")
			for pi in range(b.path_worlds.size()):
				var wpts: Array = b.path_worlds[pi]
				var end_cell: Vector2i = b.world_to_cell(Vector3((wpts[wpts.size() - 1] as Vector3).x, 0, (wpts[wpts.size() - 1] as Vector3).z))
				_check(b.core_cells.has(end_cell), "S3 path %d ends at core %s" % [pi, str(end_cell)])
			# --- data: slots / obstacles / roadbed ---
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
			_check(counted == 230, "S3 slots 230 (got %d)" % counted)
			_check(counted == int(st.get("slotCount", 0)), "S3 slots == slotCount 230")
			_check(blocks == 120, "S3 block obstacles 120 (got %d)" % blocks)
			_check(walls == 65, "S3 wall obstacles 65 (got %d)" % walls)
			_check(b.roadbed_cells.size() == 60, "S3 roadbed cells 60 (got %d)" % b.roadbed_cells.size())
			var rb_bad: int = 0
			for k in b.roadbed_cells.keys():
				if center.has(k) or b.core_cells.has(k) or b.obstacle_cells.has(k):
					rb_bad += 1
			_check(rb_bad == 0, "roadbed disjoint from path/cores/obstacles (bad %d)" % rb_bad)
			# --- data: old altar gone (flood stage has no altar) ---
			_check((st.get("modifiers", []) as Array).is_empty(), "S3 modifiers empty (altar removed)")
			_check(not st.has("altarSlots"), "S3 has no altarSlots")
			_check(b.altar_cells.is_empty(), "S3 altar_cells empty")
			# --- flags / pads ---
			_check(b._is_flood_stage and b._wide_road_stage, "S3 is flood + wide-road stage")
			_check(not b._is_stage2 and not b._flat_pads, "S3 is not stage-2 and not flat pads")
			_check(b._pad_mesh != null and b._pad_mesh.visible, "S3 hill pads visible")
			_check(is_equal_approx(b.pad_top_y(Vector2i(11, 2)), 0.85), "S3 square block pad top y 0.85")
			_check(is_equal_approx(b.pad_top_y(Vector2i(5, 14)), 0.5), "S3 normal pad top y 0.5")
			_check(b.is_slot_cell(Vector2i(11, 2)), "S3 square block cell is a build slot")
			_check(not b.is_slot_cell(Vector2i(5, 0)), "S3 wall cell is not a slot")
			_check(not b.is_slot_cell(Vector2i(10, 4)), "S3 merge roadbed (10,4) is not a slot")
			_check(b.is_slot_cell(Vector2i(5, 14)), "S3 normal pad (5,14) still a slot")
			# --- core color: all 5 crystals RED ---
			var core_nodes: Array = _core_nodes(b)
			_check(core_nodes.size() == 5, "S3 core crystal nodes 5 (got %d)" % core_nodes.size())
			for cn in core_nodes:
				var mat: Material = (cn as MeshInstance3D).material_override
				_check(mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_color == DesignTokens.DANGER, "S3 core material is DANGER red")
			# --- boss HP x2 already applied (data check, untouched) ---
			# Boss / mob HP (Ch.59 x0.8 boss + x1.1 mob, then Ch.67 a
			# further x0.8 boss = x0.64 cumulative): expectations
			# updated for Ch.67 by the fluid-movement round — the old
			# x2-era values (3280/36) went stale in Ch.59.
			_check(int(b.data.enemy("e-s3-boss-15").get("hp", 0)) == 2099, "boss e-s3-boss-15 hp 2099 (x0.64)")
			_check(int(b.data.enemy("e-s3-basic").get("hp", 0)) == 40, "non-boss e-s3-basic hp 40 (x1.1)")
			# --- width >= 3 at EVERY centerline cell ---
			var band: Dictionary = {}
			for k in center.keys():
				band[k] = true
			for k in b.roadbed_cells.keys():
				band[k] = true
			for k in b.core_cells.keys():
				band[k] = true
			var width_bad: Array = []
			var mouth_runs: Dictionary = {}
			for p in paths:
				var cells: Array = p.get("cells", [])
				for i in range(cells.size()):
					var cell: Vector2i = Vector2i(int(cells[i][0]), int(cells[i][1]))
					var prev: Vector2i = Vector2i(int(cells[maxi(i - 1, 0)][0]), int(cells[maxi(i - 1, 0)][1]))
					var nxt: Vector2i = Vector2i(int(cells[mini(i + 1, cells.size() - 1)][0]), int(cells[mini(i + 1, cells.size() - 1)][1]))
					var d: Vector2i = nxt - prev
					var perp: Vector2i = Vector2i(0, 1) if d.x != 0 else Vector2i(1, 0)
					var run: int = _band_run(b, band, cell, perp)
					if i == 0:
						mouth_runs[str(p.get("id", "?"))] = run
					if run < 3:
						width_bad.append([str(p.get("id", "?")), str(cell), run])
			_check(width_bad.is_empty(), "every path cell width >= 3 (violations: %s)" % str(width_bad))
			_check(int(mouth_runs.get("main", 0)) == 3, "left mouth (3,0) exactly 3 wide (got %s)" % str(mouth_runs.get("main", 0)))
			_check(int(mouth_runs.get("entrance-2", 0)) == 3, "right mouth (20,0) exactly 3 wide (got %s)" % str(mouth_runs.get("entrance-2", 0)))
			# Named zones: top-lane turns, merge below square,
			# channel entry, channel, pre-core — each >= 3.
			var zone_cells: Array = [
				[Vector2i(9, 2), "top-lane left turn"], [Vector2i(14, 2), "top-lane right turn"],
				[Vector2i(9, 5), "merge left"], [Vector2i(10, 5), "merge center-left"],
				[Vector2i(11, 5), "merge center-right"], [Vector2i(12, 5), "merge right"],
				[Vector2i(11, 6), "channel entry left"], [Vector2i(12, 6), "channel entry right"],
				[Vector2i(11, 10), "channel mid"], [Vector2i(12, 10), "channel mid right"],
				[Vector2i(11, 15), "pre-core left"], [Vector2i(12, 15), "pre-core right"],
			]
			for z in zone_cells:
				var zc: Vector2i = z[0]
				# Horizontal run across the road at that cell.
				var zrun: int = 1
				for sgn in [1, -1]:
					var n: Vector2i = zc
					while true:
						n += Vector2i(1, 0) * sgn
						if band.has(n):
							zrun += 1
						else:
							break
				_check(zrun >= 3, "zone %s at %s width %d >= 3" % [str(z[1]), str(zc), zrun])
			# --- tower placement ---
			var td: Dictionary = b.data.tower("1-A")
			b.placing_def = td
			_check(not b._place_tower_at(Vector2i(10, 4)), "merge roadbed cell refuses tower")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(11, 2)), "tower placed on square block (11,2)")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(5, 14)), "tower placed on pad (5,14)")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(8, 15)), "tower placed near core (8,15)")
			b._cancel_placing()
			b.placing_def = td
			_check(not b._place_tower_at(Vector2i(5, 0)), "wall cell refuses tower")
			b._cancel_placing()
			var t1: Tower = b.field.get(Vector2i(11, 2))
			_check(t1 != null and is_equal_approx(t1.position.y, 0.85), "tower on square stands at y 0.85")
			b.lives = 9999
			var aspect: float = 1280.0 / 720.0
			_fit_camera(b, Vector3.ZERO, maxf(float(b.rows) * Battle.TILE * 1.12, float(b.cols) * Battle.TILE / aspect * 1.12))
			_step = 2
			_step_t0 = Time.get_ticks_msec()
		2:
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage3_map.png"), "stage3_map.png saved")
			_battle.start_wave()
			_check(_battle.phase == "fighting", "S3 flood started (phase fighting)")
			_check(_battle._flood_total == 900, "S3 flood total 900 (got %d)" % _battle._flood_total)
			_check(_battle._final_boss_id == "e-s3-boss-15", "final boss e-s3-boss-15 (got %s)" % str(_battle._final_boss_id))
			var shares: Dictionary = {0: 0, 1: 0}
			var boss_ev: Dictionary = {}
			var mob_max_sc: float = 0.0
			var max_lane: float = 0.0
			var wide_n: int = 0
			for ev in _battle.spawn_events:
				if str(ev.get("enemyId", "")) == _battle._final_boss_id:
					boss_ev = ev
					continue
				var pi: int = int(ev.get("pathIdx", 0))
				shares[pi] = int(shares.get(pi, 0)) + 1
				mob_max_sc = maxf(mob_max_sc, float(ev.get("speedScale", 0.0)))
				var ln: float = absf(float(ev.get("lane", 0.0)))
				max_lane = maxf(max_lane, ln)
				if ln > 1.2:
					wide_n += 1
			_check(int(shares[0]) == 540 and int(shares[1]) == 360, "flood queue split 540/360 over 2 paths (%s)" % str(shares))
			_check(not boss_ev.is_empty(), "final boss queued last")
			if not boss_ev.is_empty():
				var last_t: float = 0.0
				for ev in _battle.spawn_events:
					if str(ev.get("enemyId", "")) != _battle._final_boss_id:
						last_t = maxf(last_t, float(ev.get("time", 0.0)))
				_check(float(boss_ev.get("time", 0.0)) > last_t, "boss time %.1f after last mob %.1f" % [float(boss_ev.get("time", 0.0)), last_t])
				var expect: float = _battle._flood_scale_at(1.0).y * Battle.FLOOD_BOSS_SPEED_MULT
				_check(is_equal_approx(float(boss_ev.get("speedScale", 0.0)), expect), "boss speedScale %.3f == flood x FLOOD_BOSS_SPEED_MULT" % float(boss_ev.get("speedScale", 0.0)))
				_check(float(boss_ev.get("speedScale", 0.0)) > mob_max_sc, "boss speedScale %.3f > mob max %.3f" % [float(boss_ev.get("speedScale", 0.0)), mob_max_sc])
			# Ch.65: lanes are random continuous in [-2.4, 2.4] now (no fixed
			# 5-lane cycle), so the max is near 2.4 but not exactly 2.4.
			_check(max_lane > 2.3 and max_lane <= 2.4, "flood queue max |lane| near 2.4 (got %.2f)" % max_lane)
			_check(wide_n > 0, "flood queue uses wide lanes (%d events |lane|>1.2)" % wide_n)
			# Second press must be a no-op.
			var ev_n: int = _battle.spawn_events.size()
			_battle.start_wave()
			_check(_battle.spawn_events.size() == ev_n and _battle._flood_total == 900, "second start press is a no-op")
			Engine.time_scale = 2.0
			_sampling = true
			_fit_camera(_battle, Vector3(0, 0, -13), 20.0)
			_flood_t0 = Time.get_ticks_msec()
			_step = 3
			_busy = false
		3:
			if _battle._flood_spawned < 60 and Time.get_ticks_msec() - _flood_t0 < 90000:
				return
			var b2: Battle = _battle
			var left_n: int = 0
			var right_n: int = 0
			var left_cols: Dictionary = {}
			var right_cols: Dictionary = {}
			var wide_checked: int = 0
			var wide_lane_ok: bool = true
			for e in b2.enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				wide_checked += 1
				if not is_equal_approx(e.lane_max, 2.4) or not is_equal_approx(e.flare_to_frac, 0.0):
					wide_lane_ok = false
				# Mouth mobs (distance < 6): still in the first
				# 3 cells of travel — lateral spread is the spawn
				# width. Left mouth is x < -10, right is x > 10.
				if e.distance < 6.0:
					var cell: Vector2i = b2.world_to_cell(e.position)
					if e.position.x < -10.0:
						left_n += 1
						left_cols[cell.x] = true
					elif e.position.x > 10.0:
						right_n += 1
						right_cols[cell.x] = true
			print("[flood] spawned=%d alive=%d left-mouth=%d (cols %s) right-mouth=%d (cols %s) (wall %dms)" % [b2._flood_spawned, b2.enemies.size(), left_n, str(left_cols.keys()), right_n, str(right_cols.keys()), Time.get_ticks_msec() - _flood_t0])
			_check(b2._flood_spawned > 50, "flood spawned >50 (got %d)" % b2._flood_spawned)
			_check(left_n > 0 and right_n > 0, "both entrances pouring at once (left %d, right %d)" % [left_n, right_n])
			_check(left_cols.size() >= 3, "left entrance spawn spans >=3 cols (got %s)" % str(left_cols.keys()))
			_check(right_cols.size() >= 3, "right entrance spawn spans >=3 cols (got %s)" % str(right_cols.keys()))
			_check(wide_checked > 0 and wide_lane_ok, "S3 mobs: lane_max 2.4, flare_to_frac 0.0 whole route (%d checked)" % wide_checked)
			_busy = true
			_check(await _capture(OUT_DIR + "/stage3_entrances.png"), "stage3_entrances.png saved")
			_step = 4
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		4:
			# Wait until mobs have rounded the merge into the
			# channel (distance > 30 = past the (11,5)/(12,5)
			# merge) or the wall cap.
			if _past_merge < 5 and Time.get_ticks_msec() - _step_t0 < 240000:
				return
			print("[merge] sampled=%d past-merge=%d past-merge-wide=%d max-lat=%.2f violations=%d (lat %d, cell %d)" % [_sampled, _past_merge, _past_merge_wide, _max_lat, _violations, _lat_violations, _cell_violations])
			for v in _violation_log:
				print("[violation] ", v)
			_busy = true
			# Merge close-up: the center square + channel top.
			_fit_camera(_battle, Vector3(0, 0, -9), 16.0)
			_check(await _capture(OUT_DIR + "/stage3_merge.png"), "stage3_merge.png saved")
			# Cores close-up: the 5-core line at the bottom.
			_fit_camera(_battle, Vector3(-1, 0, 14), 12.0)
			_step = 5
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		5:
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage3_cores.png"), "stage3_cores.png saved")
			_check(_sampled > 1000, "containment sampled >1000 mob-frames (got %d)" % _sampled)
			_check(_past_merge >= 5, "mobs observed past the merge (%d)" % _past_merge)
			_check(_past_merge_wide > 0, "wide-lane mobs past the merge (%d)" % _past_merge_wide)
			_check(_max_lat <= 2.45, "max lateral anywhere %.2f <= 2.45" % _max_lat)
			_check(_violations == 0, "zero containment violations (got %d)" % _violations)
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 6
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		6:
			# Regression: S1 still flood + flat pads, no flare.
			_battle = _load_battle("stage-1")
			_step = 7
			_step_t0 = Time.get_ticks_msec()
		7:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s1: Battle = _battle
			_check(s1._is_flood_stage and s1._flat_pads, "S1 still flood + flat pads")
			# S1 joined wide-road in Ch.61 (28x13 U-map, roadbed 118).
			_check(not s1._is_stage2 and s1._wide_road_stage, "S1 is a wide-road stage (Ch.61)")
			_check(s1.roadbed_cells.size() == 118, "S1 roadbed 118 cells (got %d)" % s1.roadbed_cells.size())
			_check(s1.cols == 28 and s1.rows == 13, "S1 grid 28x13 (Ch.61)")
			s1.lives = 9999
			s1.start_wave()
			_step = 8
			_step_t0 = Time.get_ticks_msec()
		8:
			if _battle._flood_spawned < 20 and Time.get_ticks_msec() - _step_t0 < 60000:
				return
			var s1b: Battle = _battle
			_check(s1b._flood_total == 500, "S1 flood total still 500 (got %d)" % s1b._flood_total)
			var checked: int = 0
			var s1_ok: bool = true
			for e in s1b.enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				checked += 1
				# S1 is wide-road since Ch.61: lane_max 2.4, no flare.
				if not is_equal_approx(e.lane_max, 2.4) or not is_equal_approx(e.flare_to_frac, 0.0) or absf(e.lane_offset) > 2.4:
					s1_ok = false
			_check(checked > 0 and s1_ok, "S1 mobs: lane_max 2.4, no flare, |lane|<=2.4 (%d checked)" % checked)
			_busy = true
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 9
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		9:
			# Regression: S2 data untouched (21x15, paths 24/26/27,
			# roadbed 75, slots 137, still stage-2 + wide-road).
			_battle = _load_battle("stage-2")
			_step = 10
			_step_t0 = Time.get_ticks_msec()
		10:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s2: Battle = _battle
			_check(s2._is_flood_stage and s2._is_stage2 and s2._wide_road_stage, "S2 still flood + stage-2 + wide-road")
			_check(s2.cols == 21 and s2.rows == 15, "S2 grid still 21x15")
			var s2paths: Array = s2.stage.get("paths", [])
			var s2lens: Array = []
			for p in s2paths:
				s2lens.append((p.get("cells", []) as Array).size())
			_check(str(s2lens) == "[24, 26, 27]", "S2 path lengths still 24/26/27 (got %s)" % str(s2lens))
			_check(s2.roadbed_cells.size() == 75, "S2 roadbed still 75 (got %d)" % s2.roadbed_cells.size())
			_check(int(s2.stage.get("slotCount", 0)) == 137, "S2 slotCount still 137")
			var s2cores: Array = s2.stage.get("cores", [])
			_check(_cores_equal(s2cores, [[20, 5], [20, 6], [20, 7]]), "S2 cores unchanged (got %s)" % str(s2cores))
			_busy = true
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 11
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		11:
			# Regression: S4 still classic wave mode, untouched.
			_battle = _load_battle("stage-4")
			_step = 12
			_step_t0 = Time.get_ticks_msec()
		12:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s4: Battle = _battle
			_check(not s4._is_flood_stage and not s4._wide_road_stage, "S4 still classic (not flood)")
			_check(s4.cols == 16 and s4.rows == 11, "S4 grid still 16x11")
			_check(int(s4.stage.get("slotCount", 0)) == 128, "S4 slotCount still 128")
			_free_battle()
			_restore()
			if _failures.is_empty():
				print("STAGE3_VERIFY_OK")
				get_tree().quit(0)
			else:
				print("STAGE3_VERIFY_FAIL: %s" % str(_failures))
				get_tree().quit(1)
