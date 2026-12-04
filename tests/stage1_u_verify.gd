extends Node
## Stage-1 U-shape verification (2026-12-03, Ch.61).
## User instruction: simple U-shape map, EVERY mob road >= 3 cells
## wide. New map (sim-verified, tools/sim_flood.py --all, 3 seeds):
##   * 28x13, legs rows 3/9 (6 apart, so a mid tower covers BOTH
##     legs -- the old serpentine's double-dip; edge legs lose it
##     and NO field clears in the sim)
##   * path 59 cells: entrance (27,3) -> (1,3) -> (1,9) -> core
##     (27,9) on the bottom leg (a map-corner core would be 2 wide)
##   * roadbed 118 (band 116 + 2 diagonal outer bend corners),
##     slots 187, 1 entrance, 1 core, 2 bends
##   * wide road joins stage-1 (2.9 ribbon, +-2.4 lanes); flat
##     pads stay; flood 500 + final boss last, alone.
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/stage1_u_verify.tscn
## Captures into ~/workspace/stage1-u-verification/:
##   stage1u_map.png       full 28x13 map, U-shape + mid towers
##   stage1u_entrance.png  single entrance pouring 3-across
##   stage1u_bends.png     bottom-left bend + choke (bottom leg)
##   stage1u_core.png      red core close-up (bottom-right)
## Asserts (printed, STAGE1U_VERIFY_OK/FAIL):
##   * DATA: grid 28x13, 1 path of 59 cells, core [27,9], legacy
##     `path` == paths[0]; slots 187 == slotCount; roadbed 118,
##     disjoint from path/core; obstacles [] / modifiers []
##   * WIDTH: every centerline cell has a perpendicular contiguous
##     road band (centerline + roadbed + core) of >= 3 cells;
##     mouth (27,3) is EXACTLY 3; named zones (top-left bend,
##     bottom-left bend, mid legs, pre-core, core) each >= 3
##   * LIVE: flood stage (_is_flood_stage, _wide_road_stage,
##     _flat_pads, not _is_stage2): _flood_total == 800, lanes
##     +-2.4 whole route (lane_max 2.4, flare_to_frac 0.0),
##     final boss e-s1-boss-10 queued LAST with flood-pace
##     speedScale, boss hp 960; start button once (2nd no-op)
##     Ch.87 (2026-12-04, user): +300 mobs on every stage (500 -> 800).
##   * ENTRANCE: single entrance pouring; mobs with distance < 6
##     span >= 3 distinct lateral rows (spawn 3-across)
##   * CONTAINMENT (sampled every frame): every alive mob's
##     lateral distance from its own path centerline <= 2.45
##     anywhere; every mob center cell is a road cell
##     (path/roadbed/core) -- the stage-2 path-fix lesson: mobs
##     must NEVER leave the road, even at the bends (symmetric
##     chord heading + lateral clamp in enemy.gd)
##   * BENDS: mobs observed past bend 1 (distance > 56) and past
##     bend 2 (distance > 68), with wide lanes past bend 2
##   * CORES: the 1 core crystal is DANGER red
##   * PILOT DECOR: 6 props, repositioned for the U-shape --
##     pines flank the east entrance, rocks flank the choke on
##     the bottom leg, torches flank the core
##   * Regression: S2 (21x15, roadbed 75, slots 137, wide-road),
##     S3 (24x17, roadbed 60, slots 230, wide-road) and S4
##     (16x11, slotCount 128, classic) untouched
## Prints STAGE1U_VERIFY_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/stage1-u-verification"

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
var _past_bend1: int = 0
var _past_bend2: int = 0
var _past_bend2_wide: int = 0
var _band: Dictionary = {}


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


func _band_run(band: Dictionary, cell: Vector2i, perp: Vector2i) -> int:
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
		if e.distance > 56.0:
			_past_bend1 += 1
		if e.distance > 68.0:
			_past_bend2 += 1
			if absf(e.lane_offset) > 1.2:
				_past_bend2_wide += 1
		if lat > 2.45:
			_lat_violations += 1
			_violations += 1
			if _violation_log.size() < 5:
				_violation_log.append("lat %.2f > 2.45 at dist %.1f pos %s" % [lat, e.distance, str(e.position)])
		var cell: Vector2i = _battle.world_to_cell(e.position)
		if not _band.has(cell):
			_cell_violations += 1
			_violations += 1
			if _violation_log.size() < 5:
				_violation_log.append("off-road cell %s at dist %.1f pos %s" % [str(cell), e.distance, str(e.position)])


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAGE1U_VERIFY_FAIL: GameState autoload missing")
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
			_battle = _load_battle("stage-1")
			_step = 1
			_step_t0 = Time.get_ticks_msec()
		1:
			if Time.get_ticks_msec() - _step_t0 < 1500:
				return
			var b: Battle = _battle
			var st: Dictionary = b.stage
			# --- data: grid / path / core ---
			_check(b.cols == 28 and b.rows == 13, "S1 grid 28x13 (got %dx%d)" % [b.cols, b.rows])
			_check(b.path_worlds.size() == 1, "S1 entrances 1 (got %d)" % b.path_worlds.size())
			_check(b.core_cells.size() == 1, "S1 cores 1 (got %d)" % b.core_cells.size())
			var paths: Array = st.get("paths", [])
			_check(paths.size() == 1, "S1 has 1 path in data")
			var cells: Array = (paths[0] as Dictionary).get("cells", [])
			_check(cells.size() == 59, "S1 path length 59 (got %d)" % cells.size())
			_check(st.get("path", []) == cells, "S1 legacy path == paths[0]")
			_check(Vector2i(int(cells[0][0]), int(cells[0][1])) == Vector2i(27, 3), "S1 entrance (27,3) (got %s)" % str(cells[0]))
			_check(Vector2i(int(cells[cells.size() - 1][0]), int(cells[cells.size() - 1][1])) == Vector2i(27, 9), "S1 core (27,9) (got %s)" % str(cells[cells.size() - 1]))
			_check(Vector2i(int(st.get("core", [0, 0])[0]), int(st.get("core", [0, 0])[1])) == Vector2i(27, 9), "S1 core field [27,9]")
			var center: Dictionary = {}
			for c in cells:
				center[Vector2i(int(c[0]), int(c[1]))] = true
			# bends: exactly 2 direction changes, at (1,3) and (1,9)
			var bends: Array = []
			for i in range(1, cells.size() - 1):
				var d0: Vector2i = Vector2i(int(cells[i][0]) - int(cells[i - 1][0]), int(cells[i][1]) - int(cells[i - 1][1]))
				var d1: Vector2i = Vector2i(int(cells[i + 1][0]) - int(cells[i][0]), int(cells[i + 1][1]) - int(cells[i][1]))
				if d0 != d1:
					bends.append(Vector2i(int(cells[i][0]), int(cells[i][1])))
			_check(str(bends) == "[(1, 3), (1, 9)]", "S1 bends exactly 2 at (1,3),(1,9) (got %s)" % str(bends))
			# --- data: slots / roadbed ---
			var counted: int = 0
			for y in range(b.rows):
				for x in range(b.cols):
					if b.is_slot_cell(Vector2i(x, y)):
						counted += 1
			_check(counted == 187, "S1 slots 187 (got %d)" % counted)
			_check(counted == int(st.get("slotCount", 0)), "S1 slots == slotCount 187")
			_check(b.roadbed_cells.size() == 118, "S1 roadbed cells 118 (got %d)" % b.roadbed_cells.size())
			var rb_bad: int = 0
			for k in b.roadbed_cells.keys():
				if center.has(k) or b.core_cells.has(k):
					rb_bad += 1
			_check(rb_bad == 0, "roadbed disjoint from path/core (bad %d)" % rb_bad)
			_check((st.get("obstacles", []) as Array).is_empty(), "S1 obstacles empty")
			_check((st.get("modifiers", []) as Array).is_empty(), "S1 modifiers empty")
			# --- flags / pads ---
			_check(b._is_flood_stage and b._wide_road_stage, "S1 is flood + wide-road stage")
			_check(b._flat_pads and not b._is_stage2, "S1 flat pads, not stage-2")
			_check(is_equal_approx(b.pad_top_y(Vector2i(14, 6)), 0.0), "S1 pad top y 0.0 (flat)")
			_check(not b.is_slot_cell(Vector2i(14, 2)), "S1 top-leg roadbed (14,2) is not a slot")
			_check(b.is_slot_cell(Vector2i(14, 6)), "S1 mid-band slot (14,6) is a slot")
			_check(not b.is_slot_cell(Vector2i(27, 9)), "S1 core (27,9) is not a slot")
			# --- core color: the 1 crystal is RED ---
			var core_nodes: Array = _core_nodes(b)
			_check(core_nodes.size() == 1, "S1 core crystal nodes 1 (got %d)" % core_nodes.size())
			for cn in core_nodes:
				var mat: Material = (cn as MeshInstance3D).material_override
				_check(mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_color == DesignTokens.DANGER, "S1 core material is DANGER red")
			# --- boss HP (Ch.59 x0.8, then Ch.67 a further x0.8 = x0.64
			# cumulative: 1200 -> 960 -> 768). Updated for Ch.67 by the
			# fluid-movement round (this probe's old 960 expectation
			# went stale when Ch.67 landed mid-round).
			_check(int(b.data.enemy("e-s1-boss-10").get("hp", 0)) == 768, "boss e-s1-boss-10 hp 768")
			# --- Ch.86 (2026-12-04): regular mob HP +30% (22 -> 29); bosses unchanged.
			_check(int(b.data.enemy("e-s1-basic").get("hp", 0)) == 29, "non-boss e-s1-basic hp 29 (Ch.86 +30%)")
			# --- pilot decor: 6 props, repositioned for the U-shape ---
			_check(b._pilot_decor_count == 6, "S1 pilot decor 6 props (got %d)" % b._pilot_decor_count)
			var decor: Node = b.get_node_or_null("PilotDecor")
			_check(decor != null, "PilotDecor node exists")
			if decor != null:
				var pines: Array = []
				var rocks: Array = []
				var torches: Array = []
				for ch in decor.get_children():
					if str(ch.name).begins_with("PineEntrance"):
						pines.append((ch as Node3D).position)
					elif str(ch.name).begins_with("RockChoke"):
						rocks.append((ch as Node3D).position)
					elif str(ch.name).begins_with("TorchCore"):
						torches.append((ch as Node3D).position)
				_check(pines.size() == 2 and rocks.size() == 2 and torches.size() == 2, "decor 2 pines + 2 rocks + 2 torches (got %d/%d/%d)" % [pines.size(), rocks.size(), torches.size()])
				var pines_east: bool = true
				for p in pines:
					if (p as Vector3).x < 28.0:
						pines_east = false
				_check(pines_east, "pines on the east skirt (x > 28, flanking the entrance)")
				var rocks_at_choke: bool = true
				for r in rocks:
					if absf((r as Vector3).x - (-17.0)) > 0.6 or absf(absf((r as Vector3).z - 6.0) - 2.9) > 0.6:
						rocks_at_choke = false
				_check(rocks_at_choke, "rocks flank the choke at (-17, 6+-2.9)")
				var torches_at_core: bool = true
				for t in torches:
					if absf(absf((t as Vector3).x - 27.0) - 2.0) > 0.6 or absf((t as Vector3).z - 6.0) > 0.6:
						torches_at_core = false
				_check(torches_at_core, "torches flank the core at (27+-2, 6)")
			# --- width >= 3 at EVERY centerline cell ---
			_band.clear()
			for k in center.keys():
				_band[k] = true
			for k in b.roadbed_cells.keys():
				_band[k] = true
			for k in b.core_cells.keys():
				_band[k] = true
			var width_bad: Array = []
			var mouth_run: int = 0
			for i in range(cells.size()):
				var cell: Vector2i = Vector2i(int(cells[i][0]), int(cells[i][1]))
				var prev: Vector2i = Vector2i(int(cells[maxi(i - 1, 0)][0]), int(cells[maxi(i - 1, 0)][1]))
				var nxt: Vector2i = Vector2i(int(cells[mini(i + 1, cells.size() - 1)][0]), int(cells[mini(i + 1, cells.size() - 1)][1]))
				var d: Vector2i = nxt - prev
				var perp: Vector2i = Vector2i(0, 1) if d.x != 0 else Vector2i(1, 0)
				var run: int = _band_run(_band, cell, perp)
				if i == 0:
					mouth_run = run
				if run < 3:
					width_bad.append([str(cell), run])
			_check(width_bad.is_empty(), "every path cell width >= 3 (violations: %s)" % str(width_bad))
			_check(mouth_run == 3, "entrance mouth (27,3) exactly 3 wide (got %d)" % mouth_run)
			var zone_cells: Array = [
				[Vector2i(1, 3), "top-left bend"], [Vector2i(1, 9), "bottom-left bend"],
				[Vector2i(14, 3), "mid top leg"], [Vector2i(14, 9), "mid bottom leg"],
				[Vector2i(26, 9), "pre-core"], [Vector2i(27, 9), "core"],
			]
			for z in zone_cells:
				var zc: Vector2i = z[0]
				# Bend cells need BOTH directions >= 3 (the road
				# must not narrow at the turn); leg cells need
				# their perpendicular run >= 3.
				var is_bend: bool = zc == Vector2i(1, 3) or zc == Vector2i(1, 9)
				if is_bend:
					var rh: int = _band_run(_band, zc, Vector2i(1, 0))
					var rv: int = _band_run(_band, zc, Vector2i(0, 1))
					_check(rh >= 3 and rv >= 3, "zone %s at %s widths h %d / v %d >= 3" % [str(z[1]), str(zc), rh, rv])
				else:
					var perp: Vector2i = Vector2i(0, 1) if zc.y == 3 or zc.y == 9 else Vector2i(1, 0)
					var zrun: int = _band_run(_band, zc, perp)
					_check(zrun >= 3, "zone %s at %s width %d >= 3" % [str(z[1]), str(zc), zrun])
			# --- tower placement ---
			var td: Dictionary = b.data.tower("1-A")
			b.placing_def = td
			_check(not b._place_tower_at(Vector2i(14, 2)), "top-leg roadbed cell refuses tower")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(14, 6)), "tower placed on mid-band slot (14,6)")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(6, 6)), "tower placed on mid-band slot (6,6)")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(22, 6)), "tower placed on mid-band slot (22,6)")
			b._cancel_placing()
			b.placing_def = td
			_check(not b._place_tower_at(Vector2i(27, 9)), "core cell refuses tower")
			b._cancel_placing()
			var t1: Tower = b.field.get(Vector2i(14, 6))
			_check(t1 != null and is_equal_approx(t1.position.y, 0.0), "tower on flat pad stands at y 0.0")
			b.lives = 9999
			var aspect: float = 1280.0 / 720.0
			_fit_camera(b, Vector3.ZERO, maxf(float(b.rows) * Battle.TILE * 1.12, float(b.cols) * Battle.TILE / aspect * 1.12))
			_step = 2
			_step_t0 = Time.get_ticks_msec()
		2:
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage1u_map.png"), "stage1u_map.png saved")
			_battle.start_wave()
			_check(_battle.phase == "fighting", "S1 flood started (phase fighting)")
			_check(_battle._flood_total == 800, "S1 flood total 800 (got %d)" % _battle._flood_total)
			_check(_battle._final_boss_id == "e-s1-boss-10", "final boss e-s1-boss-10 (got %s)" % str(_battle._final_boss_id))
			var boss_ev: Dictionary = {}
			var mob_max_sc: float = 0.0
			var max_lane: float = 0.0
			var wide_n: int = 0
			var mob_n: int = 0
			for ev in _battle.spawn_events:
				if str(ev.get("enemyId", "")) == _battle._final_boss_id:
					boss_ev = ev
					continue
				mob_n += 1
				mob_max_sc = maxf(mob_max_sc, float(ev.get("speedScale", 0.0)))
				var ln: float = absf(float(ev.get("lane", 0.0)))
				max_lane = maxf(max_lane, ln)
				if ln > 1.2:
					wide_n += 1
			_check(mob_n == 800, "flood queue 800 non-boss mobs (got %d)" % mob_n)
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
			_check(_battle.spawn_events.size() == ev_n and _battle._flood_total == 800, "second start press is a no-op")
			Engine.time_scale = 2.0
			_sampling = true
			_fit_camera(_battle, Vector3(22, 0, -6), 16.0)
			_flood_t0 = Time.get_ticks_msec()
			_step = 3
			_busy = false
		3:
			if _battle._flood_spawned < 60 and Time.get_ticks_msec() - _flood_t0 < 90000:
				return
			var b2: Battle = _battle
			var mouth_n: int = 0
			var mouth_rows: Dictionary = {}
			var wide_checked: int = 0
			var wide_lane_ok: bool = true
			for e in b2.enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				wide_checked += 1
				if not is_equal_approx(e.lane_max, 2.4) or not is_equal_approx(e.flare_to_frac, 0.0):
					wide_lane_ok = false
				# Mouth mobs (distance < 6): still in the first
				# 3 cells of travel -- lateral spread is the spawn
				# width. The entrance faces west, so lateral = rows.
				if e.distance < 6.0:
					var cell: Vector2i = b2.world_to_cell(e.position)
					mouth_n += 1
					mouth_rows[cell.y] = true
			print("[flood] spawned=%d alive=%d mouth=%d (rows %s) (wall %dms)" % [b2._flood_spawned, b2.enemies.size(), mouth_n, str(mouth_rows.keys()), Time.get_ticks_msec() - _flood_t0])
			_check(b2._flood_spawned > 50, "flood spawned >50 (got %d)" % b2._flood_spawned)
			_check(mouth_n > 0, "entrance pouring (mouth mobs %d)" % mouth_n)
			_check(mouth_rows.size() >= 3, "entrance spawn spans >=3 rows (got %s)" % str(mouth_rows.keys()))
			_check(wide_checked > 0 and wide_lane_ok, "S1 mobs: lane_max 2.4, flare_to_frac 0.0 whole route (%d checked)" % wide_checked)
			_busy = true
			_check(await _capture(OUT_DIR + "/stage1u_entrance.png"), "stage1u_entrance.png saved")
			_fit_camera(_battle, Vector3(-20, 0, 4), 18.0)
			_step = 4
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		4:
			# Wait until mobs have rounded both bends (distance >
			# 68 = past the (1,9) bend) or the wall cap.
			if _past_bend2 < 5 and Time.get_ticks_msec() - _step_t0 < 240000:
				return
			print("[bends] sampled=%d past-bend1=%d past-bend2=%d past-bend2-wide=%d max-lat=%.2f violations=%d (lat %d, cell %d)" % [_sampled, _past_bend1, _past_bend2, _past_bend2_wide, _max_lat, _violations, _lat_violations, _cell_violations])
			for v in _violation_log:
				print("[violation] ", v)
			_busy = true
			_check(await _capture(OUT_DIR + "/stage1u_bends.png"), "stage1u_bends.png saved")
			_fit_camera(_battle, Vector3(24, 0, 6), 12.0)
			_step = 5
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		5:
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage1u_core.png"), "stage1u_core.png saved")
			_check(_sampled > 1000, "containment sampled >1000 mob-frames (got %d)" % _sampled)
			_check(_past_bend1 >= 5, "mobs observed past bend 1 (%d)" % _past_bend1)
			_check(_past_bend2 >= 5, "mobs observed past bend 2 (%d)" % _past_bend2)
			_check(_past_bend2_wide > 0, "wide-lane mobs past bend 2 (%d)" % _past_bend2_wide)
			_check(_max_lat <= 2.45, "max lateral anywhere %.2f <= 2.45" % _max_lat)
			_check(_violations == 0, "zero containment violations (got %d)" % _violations)
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 6
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		6:
			# Regression: S2 data untouched (21x15, roadbed 75,
			# slots 137, still stage-2 + wide-road).
			_battle = _load_battle("stage-2")
			_step = 7
			_step_t0 = Time.get_ticks_msec()
		7:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s2: Battle = _battle
			_check(s2._is_flood_stage and s2._is_stage2 and s2._wide_road_stage, "S2 still flood + stage-2 + wide-road")
			_check(s2.cols == 21 and s2.rows == 15, "S2 grid still 21x15")
			_check(s2.roadbed_cells.size() == 75, "S2 roadbed still 75 (got %d)" % s2.roadbed_cells.size())
			_check(int(s2.stage.get("slotCount", 0)) == 137, "S2 slotCount still 137")
			_busy = true
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 8
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		8:
			# Regression: S3 data untouched (24x17, roadbed 60,
			# slots 230, still wide-road).
			_battle = _load_battle("stage-3")
			_step = 9
			_step_t0 = Time.get_ticks_msec()
		9:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s3: Battle = _battle
			_check(s3._is_flood_stage and s3._wide_road_stage, "S3 still flood + wide-road")
			_check(s3.cols == 24 and s3.rows == 17, "S3 grid still 24x17")
			_check(s3.roadbed_cells.size() == 60, "S3 roadbed still 60 (got %d)" % s3.roadbed_cells.size())
			_check(int(s3.stage.get("slotCount", 0)) == 230, "S3 slotCount still 230")
			_busy = true
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 10
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		10:
			# Regression: S4 still classic wave mode, untouched.
			_battle = _load_battle("stage-4")
			_step = 11
			_step_t0 = Time.get_ticks_msec()
		11:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s4: Battle = _battle
			_check(not s4._is_flood_stage and not s4._wide_road_stage, "S4 still classic (not flood)")
			_check(s4.cols == 16 and s4.rows == 11, "S4 grid still 16x11")
			_check(int(s4.stage.get("slotCount", 0)) == 128, "S4 slotCount still 128")
			_free_battle()
			_restore()
			if _failures.is_empty():
				print("STAGE1U_VERIFY_OK")
				get_tree().quit(0)
			else:
				print("STAGE1U_VERIFY_FAIL: %s" % str(_failures))
				get_tree().quit(1)
