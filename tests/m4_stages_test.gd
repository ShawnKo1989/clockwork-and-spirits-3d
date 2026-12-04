extends Node
## M4 headless test — stages 1-10 playable (Stage 1 = no-wave flood pilot).
## Stage 1 runs the flood (~100 mobs + final boss); stages 2-10
## keep classic wave combat. Carryover is REMOVED globally
## (2026-12-02): each stage starts empty, nothing carries except
## the skill tree + gold; sequential unlock stays.
## Run: godot --headless --path <project> res://tests/m4_stages_test.tscn
## What it checks (all headless; a full per-stage playthrough is NOT
## simulated — combat balance still needs the user's in-game playtest):
##  * data: every stage's grid/waves/entrances/path/slots/obstacles
##    against the GDD table; waves_for_stage counts; a boss wave
##    every 5 waves with a real boss def (mid stoneDrop 1, final 2).
##  * scene: every stage instantiates in the real battle scene
##    (multi-entrance ribbons, pads, NPCs outside the field),
##    slot cells match slotCount, draw-call estimate recorded.
##  * spawn: wave totals are SPLIT across entrances (never
##    multiplied), secondary entrances start >=2.5s late, the boss
##    spawns only on the main entrance.
##  * gimmicks: S3 altar +20% dmg, S5 flat range -15%, S6 locked
##    slots unlock for evolution stones (click path included), S8 frost 6 slots
##    / -40% attack speed.
##  * panning: S10 camera clamp + tap-to-place raycast round-trip
##    at every field corner while panned, at three zoom levels.
##  * unlock / no-carryover: scripted clear of stage N unlocks
##    N+1; clearing stage 1 then launching stage 2 starts EMPTY
##    (no field towers, no checkpoint, no bench)
##    — only the skill tree + gold persist across stages.
##  * live wave: S5 wave 1 spawns from BOTH entrances and every
##    enemy stays on its own route (no drift).
## Prints M4_STAGES_OK on success, M4_STAGES_FAIL otherwise, plus a
## per-stage summary table. The GameState save is snapshotted at
## start and restored on exit, so the test never keeps its unlocks.

const EXPECT_GRIDS: Array = [[16, 17], [14, 10], [15, 11], [16, 11], [17, 12], [18, 12], [19, 13], [20, 13], [22, 14], [24, 14]]
const EXPECT_WAVES: Array = [10, 15, 15, 20, 20, 25, 25, 30, 30, 30]
# 2026-12-03 maps (user-drawn S2-7 + approved S8-10 proposal):
# entrances 3/3/6/3/5/2/3/4/4, main path = first entrance route.
const EXPECT_PATHS: Array = [1, 3, 3, 6, 3, 5, 2, 3, 4, 4]
const EXPECT_MAIN_LEN: Array = [61, 16, 16, 16, 28, 18, 29, 25, 25, 7]
const SLOT_FLOORS: Array = [60, 45, 45, 45, 45, 40, 40, 40, 35, 35]

var _failures: Array = []
var _step: int = 0
var _frames: int = 0
var _gs: Node = null
var _battle: Battle = null
var _stage_n: int = 1
var _clear_n: int = 1
var _draw_by_stage: Dictionary = {}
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
	# Restore the pre-test save (the test unlocks/clears stages —
	# none of that may leak into the real save).
	if _gs != null and not _snap.is_empty():
		_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
		_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
		_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
		_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
		_gs.selected_stage = str(_snap["selected"])
		_gs.evolution_stones = int(_snap["stones"])
		_gs.start_with_carryover = false
		_gs.save_game()
	print("--- M4 per-stage summary ---")
	for n in range(1, 11):
		print("S%d: grid %dx%d, waves %d, entrances %d, slots %d, static draw ~%d" % [
			n, EXPECT_GRIDS[n - 1][0], EXPECT_GRIDS[n - 1][1], EXPECT_WAVES[n - 1],
			EXPECT_PATHS[n - 1], int(_draw_by_stage.get("slots_%d" % n, -1)),
			int(_draw_by_stage.get("draw_%d" % n, -1))])
	if _failures.is_empty():
		print("M4_STAGES_OK")
		get_tree().quit(0)
	else:
		print("M4_STAGES_FAIL: %s" % str(_failures))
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
		"stones": _gs.evolution_stones,
	}
	# Clean slate in memory only (restored in _finish).
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.discovered_recipes = {}
	_gs.obtained_towers = {}
	_check_data()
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
				_clear_n = 1
				_step = 4
		4:
			_load_battle("stage-%d" % _clear_n)
			_step = 5
		5:
			var total: int = EXPECT_WAVES[_clear_n - 1]
			_battle.wave_index = total
			_battle._wave_cleared()
			_check(_battle.phase == "won", "S%d scripted clear reaches won (phase=%s)" % [_clear_n, _battle.phase])
			_check(_gs.cleared_stages.has("stage-%d" % _clear_n), "S%d recorded cleared" % _clear_n)
			_check(_gs.is_stage_unlocked(_clear_n + 1), "S%d clear unlocks S%d" % [_clear_n, _clear_n + 1])
			_free_battle()
			_step = 6
		6:
			_clear_n += 1
			if _clear_n <= 9:
				_step = 4
			else:
				_step = 7
		7:
			# No-carryover, part 1: build a stage-1 end state, then
			# clear it. Nothing may carry: the checkpoint stays empty
			# and the stage-2 launch does NOT carry over.
			_gs.cleared_stages = []
			_gs.checkpoint = {}
			_load_battle("stage-1")
			_step = 8
		8:
			var b: Battle = _battle
			for tid in ["1-A", "1-D"]:
				b.placing_def = b.data.tower(tid)
				var done: bool = false
				for y in range(b.rows):
					for x in range(b.cols):
						var cell: Vector2i = Vector2i(x, y)
						if b.is_slot_cell(cell) and not b.field.has(cell):
							if b._place_tower_at(cell):
								done = true
								break
					if done:
						break
				b._cancel_placing()
			_check(b.field.size() == 2, "no-carryover setup: 2 towers on the field")
			b.ether = 7
			b.wave_index = 10
			b._wave_cleared()
			_check(b.phase == "won", "stage-1 scripted flood clear wins (phase=%s)" % b.phase)
			_check(_gs.cleared_stages.has("stage-1"), "stage-1 recorded cleared")
			_check(_gs.checkpoint.is_empty(), "no checkpoint after clear (carryover removed)")
			_check(_gs.launch_stage("stage-2"), "launch stage-2 after stage-1 clear")
			_check(not bool(_gs.start_with_carryover), "stage-2 launch does NOT carry over")
			_free_battle()
			_step = 9
		9:
			_load_battle("stage-2")
			_step = 10
		10:
			var b2: Battle = _battle
			_check(b2.field.is_empty(), "no-carryover: field starts empty in stage 2")
			_check(b2.get("mana") == null, "no-carryover: mana var removed (Ch.71)")
			_check(b2.ether == 0, "no-carryover: ether 0 in stage 2 (got %d)" % b2.ether)
			_check(b2.get("enhance_stones") == null, "no-carryover: enhance_stones var removed (Ch.71)")
			_check(not b2.has_method("_take_carried_enhance"), "no carried-enhance hook left")
			_check(_gs.checkpoint.is_empty(), "no-carryover: checkpoint still empty in stage 2")
			_free_battle()
			_step = 11
		11:
			# Live wave: S5 wave 1, no towers — enemies just walk, so
			# all three entrances can be observed before anything dies.
			_load_battle("stage-5")
			_step = 12
		12:
			_battle.start_wave(0)
			_check(_battle.phase == "fighting", "S5 live wave 1 started")
			Engine.time_scale = 8.0
			_frames = 0
			_step = 13
		13:
			_frames += 1
			if _frames % 30 == 0:
				_check_live_drift()
			if _battle.spawn_events.is_empty() and not _battle.enemies.is_empty():
				var starts: Dictionary = {}
				for e in _battle.enemies:
					if is_instance_valid(e) and e.alive:
						starts[(e.path_points[0] as Vector3)] = true
				_check(starts.size() == 3, "S5 live wave 1 uses all THREE entrances (starts=%d)" % starts.size())
				Engine.time_scale = 1.0
				_free_battle()
				_step = 14
			elif _battle.phase != "fighting":
				Engine.time_scale = 1.0
				_check(false, "S5 live wave ended before all spawns observed (phase=%s)" % _battle.phase)
				_free_battle()
				_step = 14
			elif _frames > 3600:
				Engine.time_scale = 1.0
				_check(false, "S5 live wave timed out (spawn_events=%d enemies=%d)" % [_battle.spawn_events.size(), _battle.enemies.size()])
				_free_battle()
				_step = 14
		14:
			_finish()


func _load_battle(stage_id: String, keep_carryover_flag: bool = false) -> void:
	_gs.selected_stage = stage_id
	if not keep_carryover_flag:
		_gs.start_with_carryover = false
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)


func _free_battle() -> void:
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
	_battle = null


## ---- data checks ----

func _unique_count(cells: Array) -> int:
	var seen: Dictionary = {}
	for c in cells:
		seen[Vector2i(int(c[0]), int(c[1]))] = true
	return seen.size()


func _check_data() -> void:
	var data: DataLoader = DataLoader.new()
	_check(data.load_all(), "data loads (towers/enemies/waves/stages)")
	var errors: Array = data.validate()
	_check(errors.is_empty(), "data validation clean: %s" % str(errors))
	for i in range(10):
		var n: int = i + 1
		var s: Dictionary = data.stage("stage-%d" % n)
		_check(int(s.get("cols", 0)) == EXPECT_GRIDS[i][0] and int(s.get("rows", 0)) == EXPECT_GRIDS[i][1], "S%d grid %dx%d" % [n, EXPECT_GRIDS[i][0], EXPECT_GRIDS[i][1]])
		_check(int(s.get("totalWaves", 0)) == EXPECT_WAVES[i], "S%d totalWaves %d" % [n, EXPECT_WAVES[i]])
		_check((s.get("paths", []) as Array).size() == EXPECT_PATHS[i], "S%d entrances %d" % [n, EXPECT_PATHS[i]])
		var main: Array = s["paths"][0]["cells"]
		_check(main.size() == EXPECT_MAIN_LEN[i], "S%d main path length %d (got %d)" % [n, EXPECT_MAIN_LEN[i], main.size()])
		var union: Dictionary = {}
		var paths_ok: bool = true
		for p in s.get("paths", []):
			var cells: Array = p.get("cells", [])
			for j in range(1, cells.size()):
				if abs(int(cells[j][0]) - int(cells[j - 1][0])) + abs(int(cells[j][1]) - int(cells[j - 1][1])) != 1:
					paths_ok = false
			if cells.size() != _unique_count(cells):
				paths_ok = false
			var cores: Array = s.get("cores", [s.get("core", [])])
			var end_ok: bool = false
			for cc in cores:
				if int(cells[cells.size() - 1][0]) == int(cc[0]) and int(cells[cells.size() - 1][1]) == int(cc[1]):
					end_ok = true
			if not end_ok:
				paths_ok = false
			for c in cells:
				union[Vector2i(int(c[0]), int(c[1]))] = true
		_check(paths_ok, "S%d all paths contiguous, no dupes, end at a core" % n)
		var obs_n: int = (s.get("obstacles", []) as Array).size()
		var slots: int = int(s.get("cols", 0)) * int(s.get("rows", 0)) - union.size() - obs_n
		_check(int(s.get("slotCount", 0)) == slots, "S%d slotCount %d == computed %d" % [n, int(s.get("slotCount", 0)), slots])
		_check(slots >= SLOT_FLOORS[i], "S%d slots %d >= floor %d" % [n, slots, SLOT_FLOORS[i]])
		_draw_by_stage["slots_%d" % n] = slots
		var obs_ok: bool = true
		var cores_all: Array = s.get("cores", [s.get("core", [])])
		for ob in s.get("obstacles", []):
			var oc: Vector2i = Vector2i(int(ob["cell"][0]), int(ob["cell"][1]))
			if union.has(oc):
				obs_ok = false
			for cc in cores_all:
				if oc == Vector2i(int(cc[0]), int(cc[1])):
					obs_ok = false
		_check(obs_ok, "S%d obstacles off path/core" % n)
		# Gimmick cells must be real slots (not path / obstacle / core).
		var gim_ok: bool = true
		for key in ["altarSlots", "highGround"]:
			for c in s.get(key, []):
				var cc: Vector2i = Vector2i(int(c[0]), int(c[1]))
				if union.has(cc):
					gim_ok = false
		for c in (s.get("lockedSlots", {}) as Dictionary).get("cells", []):
			var cc2: Vector2i = Vector2i(int(c[0]), int(c[1]))
			if union.has(cc2):
				gim_ok = false
		_check(gim_ok, "S%d gimmick cells are real slots" % n)
		var ws: Array = data.waves_for_stage("stage-%d" % n)
		_check(ws.size() == EXPECT_WAVES[i], "S%d waves_for_stage %d" % [n, ws.size()])
		var boss_ok: bool = true
		var final_ok: bool = true
		for w in ws:
			var wi: int = int(w.get("waveIndex", 0))
			if bool(w.get("isBossWave", false)) != (wi % 5 == 0):
				boss_ok = false
			if wi % 5 == 0:
				var bd: Dictionary = data.enemy("e-s%d-boss-%d" % [n, wi])
				if bd.is_empty():
					boss_ok = false
				elif wi == EXPECT_WAVES[i]:
					if int(bd.get("stoneDrop", 0)) != 2:
						final_ok = false
				elif int(bd.get("stoneDrop", 0)) != 1:
					boss_ok = false
		_check(boss_ok, "S%d boss wave every 5, real boss defs, mid stone 1" % n)
		_check(final_ok, "S%d final boss drops 2 stones" % n)
		if n == 3:
			_check((s.get("altarSlots", []) as Array).size() == 4, "S3 altarSlots 4")
		if n == 5:
			_check((s.get("highGround", []) as Array).size() == 12, "S5 highGround 12")
		if n == 6:
			var lk: Dictionary = s.get("lockedSlots", {})
			_check((lk.get("cells", []) as Array).size() == 16 and int(lk.get("unlockCostEvo", 0)) == 2, "S6 lockedSlots 16 @ 2 evo")
		if n == 8:
			_check((s.get("paths", []) as Array).size() == 3, "S8 has 3rd entrance (GDD 9.6)")


## ---- per-stage scene checks ----

func _check_stage_scene(b: Battle, n: int) -> void:
	_check(b.data != null and b.data.loaded, "S%d battle data loaded" % n)
	_check(b.cols == EXPECT_GRIDS[n - 1][0] and b.rows == EXPECT_GRIDS[n - 1][1], "S%d battle grid %dx%d" % [n, b.cols, b.rows])
	_check(b.path_worlds.size() == EXPECT_PATHS[n - 1], "S%d path_worlds %d == entrances" % [n, b.path_worlds.size()])
	_check(b.path_world.size() == EXPECT_MAIN_LEN[n - 1], "S%d main waypoints %d" % [n, b.path_world.size()])
	# Slot cells (locked S6 cells excluded until unlocked).
	var counted: int = 0
	for y in range(b.rows):
		for x in range(b.cols):
			if b.is_slot_cell(Vector2i(x, y)):
				counted += 1
	var expect_slots: int = int(b.stage.get("slotCount", 0)) - b.locked_cells.size()
	_check(counted == expect_slots, "S%d slot cells %d == slotCount-locked %d" % [n, counted, expect_slots])
	var est: Dictionary = b.estimate_draw_calls()
	_draw_by_stage["draw_%d" % n] = int(est["total"])
	# Informational only since the Steam switch (2026-11-30):
	# the mobile <200 draw-call ceiling is retired as a gate.
	print("[drawcalls] S%d static draw estimate ~%d (informational)" % [n, int(est["total"])])
	# NPCs must sit OUTSIDE the field rectangle on every stage.
	var hw: float = float(b.cols) * Battle.TILE * 0.5 + 1.0
	var hd: float = float(b.rows) * Battle.TILE * 0.5 + 1.0
	var well_out: bool = absf(b._well_pos.x) > hw or absf(b._well_pos.z) > hd
	_check(well_out, "S%d well outside field (%s)" % [n, str(b._well_pos)])
	# Battle keeps a single fixed stall spot (_merchant_spot, singular);
	# the old plural name never existed, so this check used to error
	# and pass vacuously. (Fixed 2026-11-26 during Stage 1 sprite verification.)
	var spot: Vector3 = b._merchant_spot
	var spots_out: bool = absf(spot.x) > hw or absf(spot.z) > hd
	_check(spots_out, "S%d merchant spot outside field (%s)" % [n, str(spot)])
	if n == 10:
		_check_panning(b)
	_check_gimmicks(b, n)
	_check_wave_split(b, n)
	_check_boss_wave(b, n)
	if n == 8:
		_check_frost(b)
	if n == 10:
		_check_busy_draw(b)


func _check_panning(b: Battle) -> void:
	b.cam_target = Vector3(100, 0, 100)
	b._clamp_camera()
	_check(b.cam_target == Vector3(26, 0, 16), "S10 clamp max (26,16) got %s" % str(b.cam_target))
	b.cam_target = Vector3(-100, 0, -100)
	b._clamp_camera()
	_check(b.cam_target == Vector3(-26, 0, -16), "S10 clamp min (-26,-16) got %s" % str(b.cam_target))
	for corner in [Vector2i(0, 0), Vector2i(23, 0), Vector2i(0, 13), Vector2i(23, 13), Vector2i(12, 7)]:
		var w: Vector3 = b.cell_to_world(corner)
		b.cam_target = Vector3(clampf(w.x, -26.0, 26.0), 0, clampf(w.z, -16.0, 16.0))
		b._clamp_camera()
		b._update_camera()
		var scr: Vector2 = b.camera.unproject_position(w)
		var g: Vector3 = b._ray_to_ground(scr)
		_check(g != Vector3.INF and b.world_to_cell(g) == corner, "S10 tap round-trip %s while panned" % str(corner))
	for zoom in [12.0, 24.0, 30.0]:
		b.ortho_size = zoom
		b.cam_target = Vector3.ZERO
		b._update_camera()
		var w2: Vector3 = b.cell_to_world(Vector2i(12, 7))
		var scr2: Vector2 = b.camera.unproject_position(w2)
		var g2: Vector3 = b._ray_to_ground(scr2)
		_check(g2 != Vector3.INF and b.world_to_cell(g2) == Vector2i(12, 7), "S10 tap round-trip center at zoom %d" % int(zoom))
	b.ortho_size = 24.0
	b._update_camera()


func _check_gimmicks(b: Battle, n: int) -> void:
	if n == 3:
		var altar: Vector2i = Vector2i(1, 0)
		_check(absf(b._gimmick_damage_mult(altar) - 1.2) < 0.001, "S3 altar cell damage x1.2")
		_check(absf(b._gimmick_damage_mult(Vector2i(5, 5)) - 1.0) < 0.001, "S3 non-altar cell damage x1.0")
		b.placing_def = b.data.tower("1-A")
		_check(b._place_tower_at(altar), "S3 tower placed on altar cell")
		b._select_tower(b.field[altar])
		_check(str(b._select_stats.text).contains("제단"), "S3 panel shows altar bonus")
	if n == 5:
		var high_cell: Vector2i = b.high_ground_cells.keys()[0]
		var flat_cell: Vector2i = Vector2i(-1, -1)
		for y in range(b.rows):
			for x in range(b.cols):
				var cell: Vector2i = Vector2i(x, y)
				if b.is_slot_cell(cell) and not b.high_ground_cells.has(cell):
					flat_cell = cell
					break
			if flat_cell.x >= 0:
				break
		b.placing_def = b.data.tower("1-A")
		_check(b._place_tower_at(high_cell), "S5 tower placed on high ground")
		b.placing_def = b.data.tower("1-A")
		_check(b._place_tower_at(flat_cell), "S5 tower placed on flat ground")
		var base_range: float = float(b.data.tower("1-A").get("range", 3.0))
		_check(absf(b._gimmick_range(b.field[high_cell], high_cell) - base_range) < 0.001, "S5 high ground keeps full range %.2f" % base_range)
		_check(absf(b._gimmick_range(b.field[flat_cell], flat_cell) - base_range * 0.85) < 0.001, "S5 flat ground range -15%% (%.2f)" % (base_range * 0.85))
	if n == 6:
		var locked_cell: Vector2i = b.locked_cells_order[0]
		_check(not b.is_slot_cell(locked_cell), "S6 locked cell is not a slot")
		b.placing_def = b.data.tower("1-A")
		_check(not b._place_tower_at(locked_cell), "S6 cannot place on locked cell")
		b._cancel_placing()
		# S6 unlock now costs evolution stones (2026-12-03, Ch.71):
		# 1 stone fails, 3 stones unlocks one slot for 2 (mirror +
		# GameState both deducted).
		_gs.evolution_stones = 1
		b.evolution_stones = 1
		_check(not b.try_unlock_locked_slot(locked_cell), "S6 unlock fails without enough evo stones")
		_check(b.locked_cells.has(locked_cell), "S6 cell stays locked without enough evo stones")
		_gs.evolution_stones = 3
		b.evolution_stones = 3
		var scr: Vector2 = b.camera.unproject_position(b.cell_to_world(locked_cell))
		b._on_click(scr)
		_check(not b.locked_cells.has(locked_cell), "S6 click unlocks the sealed slot")
		_check(b.evolution_stones == 1, "S6 unlock costs 2 evo stones (evo=%d)" % b.evolution_stones)
		_check(_gs.evolution_stones == 1, "S6 unlock deducts 2 evo stones from GameState (gs evo=%d)" % _gs.evolution_stones)
		_check(b.is_slot_cell(locked_cell), "S6 unlocked cell is a slot now")
		_check(b.locked_cells.size() == 15, "S6 15 sealed slots remain")


## Independent re-implementation of the split ratios (guards the
## wiring, not just the helper).
func _expected_shares(count: int, n_paths: int) -> Array:
	if n_paths == 1:
		return [count, 0, 0]
	var ratios: Array = [0.6, 0.4]
	if n_paths == 3:
		ratios = [0.5, 0.3, 0.2]
	elif n_paths == 4:
		ratios = [0.4, 0.3, 0.2, 0.1]
	elif n_paths == 5:
		ratios = [0.3, 0.25, 0.2, 0.15, 0.1]
	elif n_paths >= 6:
		ratios = [0.25, 0.2, 0.2, 0.15, 0.1, 0.1]
	while ratios.size() < n_paths:
		ratios.append(0.1)
	var shares: Array = []
	for k in range(n_paths):
		shares.append(0)
	var assigned: int = 0
	for i in range(n_paths):
		if i < n_paths - 1:
			shares[i] = int(round(float(count) * float(ratios[i])))
		else:
			shares[i] = count - assigned
		assigned += int(shares[i])
	if count >= n_paths:
		for i in range(n_paths):
			if int(shares[i]) == 0:
				var big: int = 0
				for j in range(n_paths):
					if int(shares[j]) > int(shares[big]):
						big = j
				shares[big] = int(shares[big]) - 1
				shares[i] = 1
	else:
		for i in range(n_paths):
			shares[i] = 1 if i < count else 0
	return shares


func _check_wave_split(b: Battle, n: int) -> void:
	if n == 1:
		# Stage-1 pilot: no waves — the flood. 100 mobs + 1 final
		# boss, pre-built as one queue; bursts of 4 across 5 lanes.
		b.wave_index = 0
		b.phase = "prep"
		b.start_wave(0)
		_check(b.phase == "fighting", "S1 flood starts")
		_check(b._is_flood_stage, "S1 runs the flood (no waves)")
		_check(b.spawn_events.size() == 101, "S1 flood queue 100 mobs + 1 boss (got %d)" % b.spawn_events.size())
		var boss_ev: Array = []
		var lanes: Dictionary = {}
		var times: Dictionary = {}
		for ev in b.spawn_events:
			if str(ev.get("enemyId", "")).contains("boss"):
				boss_ev.append(ev)
			lanes[float(ev.get("lane", 0.0))] = true
			times[float(ev.get("time", 0.0))] = int(times.get(float(ev.get("time", 0.0)), 0)) + 1
		_check(boss_ev.size() == 1, "S1 flood has exactly 1 boss (got %d)" % boss_ev.size())
		if boss_ev.size() == 1:
			_check(str(boss_ev[0].get("enemyId", "")) == "e-s1-boss-10", "S1 flood boss is e-s1-boss-10")
			_check(int(boss_ev[0].get("pathIdx", -1)) == 0, "S1 flood boss on main entrance")
			_check(b.spawn_events[b.spawn_events.size() - 1] == boss_ev[0], "S1 flood boss is the last spawn")
		_check(lanes.size() >= 3, "S1 flood uses >=3 lanes (got %d)" % lanes.size())
		var max_burst: int = 0
		for t in times.keys():
			max_burst = maxi(max_burst, int(times[t]))
		_check(max_burst >= 3, "S1 flood spawns in bursts (max %d at one time)" % max_burst)
		return
	var w1: Dictionary = {}
	for w in b.data.waves_for_stage("stage-%d" % n):
		if int(w.get("waveIndex", 0)) == 1:
			w1 = w
			break
	var total_expected: int = 0
	for g in w1.get("spawns", []):
		total_expected += int(g.get("count", 0))
	b.wave_index = 0
	b.phase = "prep"
	b.start_wave(0)
	_check(b.wave_index == 1, "S%d wave 1 starts" % n)
	_check(b.spawn_events.size() == total_expected, "S%d wave 1 total %d == def %d (not multiplied)" % [n, b.spawn_events.size(), total_expected])
	var n_paths: int = b.path_worlds.size()
	var got_by_id: Dictionary = {}
	var exp_by_id: Dictionary = {}
	var first_by_id: Dictionary = {}
	for g in w1.get("spawns", []):
		var eid: String = str(g.get("enemyId", ""))
		var sh: Array = _expected_shares(int(g.get("count", 0)), n_paths)
		if not exp_by_id.has(eid):
			var ez: Array = []
			var inf: Array = []
			for k in range(n_paths):
				ez.append(0)
				inf.append(1e9)
			exp_by_id[eid] = ez
			first_by_id[eid] = inf
		for pi in range(n_paths):
			exp_by_id[eid][pi] = int(exp_by_id[eid][pi]) + int(sh[pi])
	for ev in b.spawn_events:
		var eid2: String = str(ev.get("enemyId", ""))
		if not got_by_id.has(eid2):
			var gz: Array = []
			for k in range(n_paths):
				gz.append(0)
			got_by_id[eid2] = gz
		var pi2: int = int(ev.get("pathIdx", 0))
		got_by_id[eid2][pi2] = int(got_by_id[eid2][pi2]) + 1
		first_by_id[eid2][pi2] = minf(float(first_by_id[eid2][pi2]), float(ev.get("time", 0.0)))
	for eid3 in exp_by_id.keys():
		var ok: bool = true
		for pi in range(n_paths):
			if int(got_by_id[eid3][pi]) != int(exp_by_id[eid3][pi]):
				ok = false
		_check(ok, "S%d wave 1 %s split %s == %s" % [n, eid3, str(got_by_id[eid3]), str(exp_by_id[eid3])])
		if n_paths > 1:
			for pi in range(1, n_paths):
				_check(float(first_by_id[eid3][pi]) >= 2.5, "S%d wave 1 %s entrance %d starts >=2.5s late (%.1f)" % [n, eid3, pi + 1, float(first_by_id[eid3][pi])])
	if n == 8:
		_check(b.frosted_cells.is_empty(), "S8 no frost before wave 5")


func _check_boss_wave(b: Battle, n: int) -> void:
	if n == 1:
		# Stage-1 pilot: no wave 5 — the single final boss is
		# already asserted in _check_wave_split (flood variant).
		_check(str(b._final_boss_id) == "e-s1-boss-10", "S1 final boss id e-s1-boss-10")
		return
	b.phase = "prep"
	b.wave_index = 4
	b.start_wave(0)
	_check(b.wave_index == 5, "S%d wave 5 starts" % n)
	var boss_events: Array = []
	for ev in b.spawn_events:
		if str(ev.get("enemyId", "")).contains("boss"):
			boss_events.append(ev)
	_check(boss_events.size() == 1, "S%d wave 5 has exactly 1 boss spawn (got %d)" % [n, boss_events.size()])
	if boss_events.size() == 1:
		_check(int(boss_events[0].get("pathIdx", -1)) == 0, "S%d boss spawns on main entrance" % n)
		_check(str(boss_events[0].get("enemyId", "")) == "e-s%d-boss-5" % n, "S%d boss id e-s%d-boss-5" % [n, n])


func _check_frost(b: Battle) -> void:
	_check(b.frosted_cells.size() == 6, "S8 frost rolls 6 slots (got %d)" % b.frosted_cells.size())
	var vis: int = 0
	for m in b._frost_markers:
		if m.visible:
			vis += 1
	_check(vis == 6, "S8 6 frost markers visible (got %d)" % vis)
	var all_slots: bool = true
	for cell in b.frosted_cells.keys():
		if not b.is_slot_cell(cell):
			all_slots = false
	_check(all_slots, "S8 frosted cells are all slots")
	var fc: Vector2i = b.frosted_cells.keys()[0]
	_check(absf(b._gimmick_attack_speed_mult(fc) - 0.6) < 0.001, "S8 frosted slot attack speed x0.6")
	var plain: Vector2i = Vector2i(-1, -1)
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.frosted_cells.has(cell):
				plain = cell
				break
		if plain.x >= 0:
			break
	_check(absf(b._gimmick_attack_speed_mult(plain) - 1.0) < 0.001, "S8 unfrosted slot attack speed x1.0")


func _check_busy_draw(b: Battle) -> void:
	# S10 busy-scene projection (same shape as the smoke test):
	# 12 towers on the field + 20 live enemies.
	b.wave_index = 1
	while b.field.size() < 12:
		b.placing_def = b.data.tower("1-A")
		var done: bool = false
		for y in range(b.rows):
			for x in range(b.cols):
				var cell: Vector2i = Vector2i(x, y)
				if b.is_slot_cell(cell) and not b.field.has(cell):
					if b._place_tower_at(cell):
						done = true
						break
			if done:
				break
		b._cancel_placing()
		if not done:
			break
	for i in range(20):
		b._spawn_enemy("e-s10-basic")
	var est: Dictionary = b.estimate_draw_calls()
	print("[drawcalls] S10 busy snapshot (towers=%d enemies=%d): base=%d shadow=%d total~%d" % [b.field.size(), b.enemies.size(), int(est["base"]), int(est["shadow"]), int(est["total"])])
	# Informational only since the Steam switch (2026-11-30).


## Every live enemy must stay on ITS OWN route's polyline.
## Horizontal (XZ) distance only: flying mobs hover at Y ~1.1
## by design, so a 3D distance would flag them as drifted.
func _check_live_drift() -> void:
	for e in _battle.enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		var pts: Array = e.path_points
		var ep: Vector2 = Vector2(e.global_position.x, e.global_position.z)
		var best: float = 1e9
		for i in range(pts.size() - 1):
			var a: Vector2 = Vector2((pts[i] as Vector3).x, (pts[i] as Vector3).z)
			var b2: Vector2 = Vector2((pts[i + 1] as Vector3).x, (pts[i + 1] as Vector3).z)
			var ab: Vector2 = b2 - a
			var t: float = clampf((ep - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var closest: Vector2 = a + ab * t
			best = minf(best, ep.distance_to(closest))
		if best > 1.0:
			_failures.append("S5 live enemy drifted %.2f off its own path" % best)
			print("[FAIL] S5 live enemy drifted %.2f off its own path" % best)
			return
