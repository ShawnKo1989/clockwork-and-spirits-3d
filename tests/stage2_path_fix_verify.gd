extends Node
## Stage-2 path fix verification (2026-12-03). Run under Xvfb
## + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/stage2_path_fix_verify.tscn
## Captures into ~/workspace/stage2-path-fix/:
##   stage2_pathfix_map.png        full 21x15 map, wide entrance mouths
##   stage2_pathfix_entrances.png  both entrances pouring 5-across at once
##   stage2_pathfix_bend.png       mobs rounding the col-10 bend (no corner cut)
## Asserts (printed, STAGE2_PATHFIX_OK/FAIL):
##   * S2 roadbed: 75 roadbedCells (2026-12-03 Ch.54: full 3-cell
##     band, was 20 mouth-only), slots 137 == slotCount, roadbed
##     cells are not slots, tower placement on roadbed refused
##   * S2 wide-road constants: ribbon 2.9 whole route, lanes ±2.4
##     whole route (flare window retired — flare_to_frac 0.0);
##     flood queue actually uses ±2.4 lanes
##   * CONTAINMENT (sampled every frame while the flood runs):
##     every alive mob's center stays within the road — lateral
##     distance from its own path centerline <= 2.45 ANYWHERE
##     (uniform now: the whole S2 road is 3 cells wide, no narrow
##     zone past a flare) — and no mob center ever sits in a wall
##     or block obstacle cell (the literal walls / tall blocks).
##     Zero violations allowed. (The cell check is deliberately
##     NOT "cell must be a path cell": a lane of 2.4 legitimately
##     puts a center into the neighboring roadbed cell while still
##     on the 2.9 ribbon — the lateral bound is the precise road
##     check.) Mobs are also watched past the first bend
##     (distance > 21) so corner-cutting is covered.
##   * Regression: S1 still flood + flat pads, no flare
##     (lane_max 1.2, flare_to_frac 0.0, |lane| <= 1.2); S3 still
##     classic (15x11, slotCount 125, obstacles 0).
## Prints STAGE2_PATHFIX_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/stage2-path-fix"

var _gs: Node = null
var _snap: Dictionary = {}
var _failures: Array = []
var _battle: Battle = null
var _step: int = 0
var _step_t0: int = 0
var _flood_t0: int = 0
var _busy: bool = false
var _max_lat_flare: float = 0.0
var _max_lat_normal: float = 0.0
var _violations: int = 0
var _lat_violations: int = 0
var _cell_violations: int = 0
var _violation_log: Array = []
var _sampled: int = 0
var _past_flare: int = 0
var _past_bend: int = 0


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
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
		_battle = null


func _fit_camera(b: Battle, target: Vector3, ortho: float) -> void:
	b.cam_target = target
	b.ortho_size = ortho
	b._update_camera()


func _sample_containment() -> void:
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
		var frac: float = clampf(e.distance / e.path_total, 0.0, 1.0)
		var c: Vector3 = e._pos_at(e.distance)
		var lat: float = Vector2(e.position.x - c.x, e.position.z - c.z).length()
		var allowed: float = 2.4 # uniform (Ch.54): whole S2 road is 3 cells wide
		if frac < 0.25:
			_max_lat_flare = maxf(_max_lat_flare, lat)
		else:
			_max_lat_normal = maxf(_max_lat_normal, lat)
			_past_flare += 1
		if e.distance > 21.0:
			_past_bend += 1
		if lat > allowed + 0.05:
			_lat_violations += 1
			_violations += 1
			if _violation_log.size() < 5:
				_violation_log.append("lat %.2f > %.2f at frac %.2f dist %.1f pos %s" % [lat, allowed, frac, e.distance, str(e.position)])
		# Never inside a wall / tall-block cell. (A center 0.2
		# into the NEIGHBORING pad cell while on the ribbon is
		# legitimate — the lateral bound above is the road check.)
		var cell: Vector2i = _battle.world_to_cell(e.position)
		var kind: String = str(_battle.obstacle_cells.get(cell, ""))
		if kind == "wall" or kind == "block":
			_cell_violations += 1
			_violations += 1
			if _violation_log.size() < 5:
				_violation_log.append("in %s cell %s at frac %.2f pos %s" % [kind, str(cell), frac, str(e.position)])


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAGE2_PATHFIX_FAIL: GameState autoload missing")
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
			_battle = _load_battle("stage-2")
			_step = 1
			_step_t0 = Time.get_ticks_msec()
		1:
			if Time.get_ticks_msec() - _step_t0 < 1500:
				return
			var b: Battle = _battle
			_check(b._is_stage2, "S2 flag _is_stage2")
			_check(b.roadbed_cells.size() == 75, "S2 roadbed cells 75 (got %d)" % b.roadbed_cells.size())
			var counted: int = 0
			for y in range(b.rows):
				for x in range(b.cols):
					if b.is_slot_cell(Vector2i(x, y)):
						counted += 1
			_check(counted == 137, "S2 slots 137 (got %d)" % counted)
			_check(counted == int(b.stage.get("slotCount", 0)), "S2 slots == slotCount 137")
			_check(not b.is_slot_cell(Vector2i(0, 1)), "roadbed (0,1) is not a slot")
			_check(not b.is_slot_cell(Vector2i(4, 3)), "roadbed (4,3) is not a slot")
			_check(not b.is_slot_cell(Vector2i(2, 13)), "roadbed (2,13) is not a slot")
			_check(b.is_slot_cell(Vector2i(12, 1)), "normal pad (12,1) still a slot")
			_check(is_equal_approx(Battle.S2_RIBBON_FLARE_HALF_W, 2.9), "S2 ribbon half-width 2.9 whole route")
			_check(is_equal_approx(Battle.S2_LANE_FLARE_MAX, 2.4), "S2 lane max 2.4 whole route")
			_check(is_equal_approx(Battle.FLOOD_RIBBON_HALF_W, 1.9), "flood ribbon base still 1.9")
			# Roadbed refuses towers; a normal pad still accepts.
			var td: Dictionary = b.data.tower("1-A")
			b.placing_def = td
			_check(not b._place_tower_at(Vector2i(2, 1)), "roadbed cell refuses tower")
			b._cancel_placing()
			b.placing_def = td
			_check(b._place_tower_at(Vector2i(12, 1)), "tower placed on pad (12,1)")
			b._cancel_placing()
			# No towers in the flood run itself (they would kill the
			# sample) — keep the field empty and lives high so the
			# flood can walk to the bends without ending the stage.
			b.lives = 9999
			var aspect: float = 1280.0 / 720.0
			_fit_camera(b, Vector3.ZERO, maxf(float(b.rows) * Battle.TILE * 1.12, float(b.cols) * Battle.TILE / aspect * 1.12))
			_step = 2
			_step_t0 = Time.get_ticks_msec()
		2:
			if Time.get_ticks_msec() - _step_t0 < 800:
				return
			_busy = true
			_check(await _capture(OUT_DIR + "/stage2_pathfix_map.png"), "stage2_pathfix_map.png saved")
			_battle.start_wave()
			_check(_battle.phase == "fighting", "S2 flood started")
			_check(_battle._flood_total == 700, "S2 flood total 700 (got %d)" % _battle._flood_total)
			var max_lane: float = 0.0
			var wide_n: int = 0
			for ev in _battle.spawn_events:
				var ln: float = absf(float(ev.get("lane", 0.0)))
				max_lane = maxf(max_lane, ln)
				if ln > 1.2:
					wide_n += 1
			_check(is_equal_approx(max_lane, 2.4), "flood queue max |lane| 2.4 (got %.2f)" % max_lane)
			_check(wide_n > 0, "flood queue uses wide lanes (%d events |lane|>1.2)" % wide_n)
			Engine.time_scale = 2.0
			_fit_camera(_battle, Vector3(-10, 0, 0), 20.0)
			_flood_t0 = Time.get_ticks_msec()
			_step = 3
			_busy = false
		3:
			if _battle._flood_spawned < 60 and Time.get_ticks_msec() - _flood_t0 < 60000:
				return
			var b2: Battle = _battle
			var top_n: int = 0
			var bot_n: int = 0
			var wide_spawned: int = 0
			for e in b2.enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				if absf(e.lane_offset) > 1.2:
					wide_spawned += 1
				if e.position.x < -5.0:
					if e.position.z < -5.0:
						top_n += 1
					elif e.position.z > 5.0:
						bot_n += 1
			print("[flood] spawned=%d alive=%d top-west=%d bottom-west=%d wide-lane alive=%d (wall %dms)" % [b2._flood_spawned, b2.enemies.size(), top_n, bot_n, wide_spawned, Time.get_ticks_msec() - _flood_t0])
			_check(b2._flood_spawned > 50, "flood spawned >50 (got %d)" % b2._flood_spawned)
			_check(top_n > 0 and bot_n > 0, "both entrances pouring at once (top %d, bottom %d)" % [top_n, bot_n])
			var wide_lane_ok: bool = true
			var wide_checked: int = 0
			for e in b2.enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				wide_checked += 1
				if not is_equal_approx(e.lane_max, 2.4) or not is_equal_approx(e.flare_to_frac, 0.0):
					wide_lane_ok = false
			_check(wide_checked > 0 and wide_lane_ok, "S2 mobs: lane_max 2.4, flare_to_frac 0.0 whole route (%d checked)" % wide_checked)
			_busy = true
			_check(await _capture(OUT_DIR + "/stage2_pathfix_entrances.png"), "stage2_pathfix_entrances.png saved")
			# Bend close-up: the col-10 bend (world x 0, z -10..-4).
			_fit_camera(b2, Vector3(0, 0, -7), 14.0)
			_step = 4
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		4:
			# Wait until mobs have rounded the first bend (distance
			# > 21 = past the 10-cell entrance leg) or the wall cap.
			if _past_bend < 5 and Time.get_ticks_msec() - _step_t0 < 180000:
				return
			print("[bend] sampled=%d past-flare=%d past-bend=%d max-lat-flare=%.2f max-lat-normal=%.2f violations=%d (lat %d, cell %d)" % [_sampled, _past_flare, _past_bend, _max_lat_flare, _max_lat_normal, _violations, _lat_violations, _cell_violations])
			for v in _violation_log:
				print("[violation] ", v)
			_busy = true
			_check(await _capture(OUT_DIR + "/stage2_pathfix_bend.png"), "stage2_pathfix_bend.png saved")
			_check(_sampled > 1000, "containment sampled >1000 mob-frames (got %d)" % _sampled)
			_check(_past_bend >= 5, "mobs observed past the first bend (%d)" % _past_bend)
			_check(_max_lat_flare <= 2.45, "max lateral in flare zone %.2f <= 2.45" % _max_lat_flare)
			_check(_max_lat_normal <= 2.45, "max lateral past flare %.2f <= 2.45 (whole route wide)" % _max_lat_normal)
			_check(_violations == 0, "zero containment violations (got %d)" % _violations)
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 5
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		5:
			# Regression: S1 still flood + flat pads, no flare.
			_battle = _load_battle("stage-1")
			_step = 6
			_step_t0 = Time.get_ticks_msec()
		6:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s1: Battle = _battle
			_check(s1._is_flood_stage and s1._flat_pads, "S1 still flood + flat pads")
			_check(not s1._is_stage2, "S1 is not stage-2")
			_check(s1.roadbed_cells.is_empty(), "S1 roadbed empty")
			_check(s1.cols == 16 and s1.rows == 17, "S1 grid still 16x17")
			s1.lives = 9999
			s1.start_wave()
			_step = 7
			_step_t0 = Time.get_ticks_msec()
		7:
			if _battle._flood_spawned < 20 and Time.get_ticks_msec() - _step_t0 < 60000:
				return
			var s1b: Battle = _battle
			var checked: int = 0
			var s1_ok: bool = true
			for e in s1b.enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				checked += 1
				if not is_equal_approx(e.lane_max, 1.2) or not is_equal_approx(e.flare_to_frac, 0.0) or absf(e.lane_offset) > 1.2:
					s1_ok = false
			_check(checked > 0 and s1_ok, "S1 mobs: lane_max 1.2, no flare, |lane|<=1.2 (%d checked)" % checked)
			_busy = true
			_free_battle()
			for i in range(3):
				await get_tree().process_frame
			_step = 8
			_step_t0 = Time.get_ticks_msec()
			_busy = false
		8:
			# Regression: S3 still classic wave mode, data untouched.
			_battle = _load_battle("stage-3")
			_step = 9
			_step_t0 = Time.get_ticks_msec()
		9:
			if Time.get_ticks_msec() - _step_t0 < 1200:
				return
			var s3: Battle = _battle
			_check(not s3._is_flood_stage, "S3 still classic (not flood)")
			_check(not s3._is_stage2, "S3 is not stage-2")
			_check(s3.cols == 15 and s3.rows == 11, "S3 grid still 15x11")
			_check(int(s3.stage.get("slotCount", 0)) == 125, "S3 slotCount still 125")
			_check((s3.stage.get("obstacles", []) as Array).is_empty(), "S3 obstacles still 0")
			_check(not s3.stage.has("roadbedCells"), "S3 has no roadbedCells")
			_free_battle()
			_restore()
			if _failures.is_empty():
				print("STAGE2_PATHFIX_OK")
				get_tree().quit(0)
			else:
				print("STAGE2_PATHFIX_FAIL: %s" % str(_failures))
				get_tree().quit(1)
