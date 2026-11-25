extends Node
## Headless smoke test for M0/M1.
## Run: godot --headless --path <project> res://tests/smoke_test.tscn
## Checks: data loads + validates, Stage 1 path is continuous,
## the battle scene instantiates, towers can be summoned/placed,
## wave 1 spawns and clears in fast-forward, no crash.
## Prints SMOKE_TEST_OK on success, SMOKE_TEST_FAIL otherwise.

var _failures: Array = []
var _step: int = 0
var _battle: Battle = null
var _frames: int = 0
var _max_draw: int = 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	if _failures.is_empty():
		print("SMOKE_TEST_OK")
		get_tree().quit(0)
	else:
		print("SMOKE_TEST_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	# --- M0: data loads and validates (no scene tree needed) ---
	var data: DataLoader = DataLoader.new()
	_check(data.load_all(), "data loads (towers/enemies/waves/stages)")
	_check(data.towers.size() == 45, "45 towers (got %d)" % data.towers.size())
	_check(data.enemies.size() == 60, "60 enemies (got %d)" % data.enemies.size())
	_check(data.waves.size() == 220, "220 waves (got %d)" % data.waves.size())
	_check(data.stages.size() == 10, "10 stages (got %d)" % data.stages.size())
	var errors: Array = data.validate()
	_check(errors.is_empty(), "data validation clean: %s" % str(errors))

	var stage1: Dictionary = data.stage("stage-1")
	_check(int(stage1.get("cols", 0)) == 13 and int(stage1.get("rows", 0)) == 10, "stage 1 grid 13x10")
	var cells: Array = DataLoader._stage_path_cells(stage1)
	_check(cells.size() == 49, "stage 1 path length 49 (got %d)" % cells.size())
	_check(int(cells[0][0]) == 0 and int(cells[0][1]) == 1, "stage 1 path starts at entrance [0,1]")
	_check(int(cells[cells.size() - 1][0]) == int(stage1.get("core", [0, 0])[0]) and int(cells[cells.size() - 1][1]) == int(stage1.get("core", [0, 0])[1]), "stage 1 path ends at core")

	var t1: Array = data.tier1_ids()
	_check(t1.size() == 6, "6 tier-1 towers (got %d)" % t1.size())
	var recipes: Array = data.recipes_with_ingredient("1-A")
	_check(recipes.size() >= 3, "1-A has fusion recipes (got %d)" % recipes.size())
	var s1waves: Array = data.waves_for_stage("stage-1")
	_check(s1waves.size() == 10, "stage 1 has 10 waves (got %d)" % s1waves.size())

	# --- M1: battle scene instantiates ---
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	_step = 0


func _process(_delta: float) -> void:
	match _step:
		0:
			# One frame for battle _ready() to run.
			_step = 1
		1:
			_check(_battle.data != null and _battle.data.loaded, "battle data loaded")
			_check(_battle.path_world.size() == 49, "battle path waypoints 49 (got %d)" % _battle.path_world.size())
			_check(_battle.field.is_empty(), "field starts empty")
			_check(_battle.mana == 90, "start mana 90 (got %d)" % _battle.mana)
			_check(_battle.lives == 20, "start lives 20 (got %d)" % _battle.lives)
			var sim: Dictionary = _battle.debug_simulate()
			_check(int(sim["field"]) >= 1, "towers placed (got %d)" % int(sim["field"]))
			_check(int(sim["mana"]) < 90, "mana spent on summons (now %d)" % int(sim["mana"]))
			_check(_battle.phase == "prep", "phase is prep before wave start")
			_battle.start_wave(0)
			_check(_battle.phase == "fighting", "wave 1 started")
			_check(_battle.wave_index == 1, "wave index 1")
			Engine.time_scale = 8.0
			_frames = 0
			_step = 2
		2:
			_frames += 1
			if _frames % 30 == 0:
				_check_path_drift()
				_sample_draw_calls()
			if _battle.phase != "fighting":
				Engine.time_scale = 1.0
				_check(_battle.phase == "prep", "wave 1 cleared, back to prep (phase=%s, wave=%d, lives=%d, kills=%d)" % [_battle.phase, _battle.wave_index, _battle.lives, _battle.kills])
				_check(_battle.kills > 0, "enemies killed in wave 1 (got %d)" % _battle.kills)
				_check(_battle.lives == 20, "no lives lost in wave 1 (lives=%d)" % _battle.lives)
				_step = 3
			elif _frames > 60 * 180:
				Engine.time_scale = 1.0
				_check(false, "wave 1 did not finish in 180s of frames (phase=%s, enemies=%d, lives=%d)" % [_battle.phase, _battle.enemies.size(), _battle.lives])
				_finish()
		3:
			# Fusion: force two 1-A towers into the bench, place them,
			# fuse the first into 2-A in place.
			var b: Battle = _battle
			b.bench.append(b.data.tower("1-A"))
			b.bench.append(b.data.tower("1-A"))
			var placed: Array = []
			for i in range(2):
				b.placing_def = b.bench[b.bench.size() - 1]
				var done: bool = false
				for y in range(b.rows):
					for x in range(b.cols):
						var cell: Vector2i = Vector2i(x, y)
						if b.is_slot_cell(cell) and not b.field.has(cell):
							if b._place_tower_at(cell):
								placed.append(cell)
								done = true
								break
					if done:
						break
				b._cancel_placing()
			_check(placed.size() == 2, "two 1-A towers placed for fusion (got %d)" % placed.size())
			var anchor: Tower = b.field[placed[0]]
			b._select_tower(anchor)
			var recipe_2a: Dictionary = {}
			for r in b.data.recipes_with_ingredient("1-A"):
				if str(r.get("resultId", "")) == "2-A":
					recipe_2a = r
					break
			_check(not recipe_2a.is_empty(), "2-A recipe found")
			b._fuse_selected(recipe_2a)
			_check(str(b.field[placed[0]].def.get("id", "")) == "2-A", "anchor upgraded in place to 2-A (got %s)" % str(b.field[placed[0]].def.get("id", "")))
			_check(b.field.size() >= 4, "fusion consumed the partner (field=%d)" % b.field.size())
			# Wave 2 (fast enemies with dodge) must also clear.
			b.start_wave(0)
			_check(b.phase == "fighting", "wave 2 started")
			Engine.time_scale = 8.0
			_frames = 0
			_step = 4
		4:
			_frames += 1
			if _frames % 30 == 0:
				_check_path_drift()
				_sample_draw_calls()
			if _battle.phase != "fighting":
				Engine.time_scale = 1.0
				_check(_battle.wave_index == 2, "wave 2 cleared (wave=%d, lives=%d, kills=%d)" % [_battle.wave_index, _battle.lives, _battle.kills])
				_check(_battle.lives == 20, "no lives lost through wave 2 (lives=%d)" % _battle.lives)
				_check(_max_draw < 200, "sampled live draw calls < 200 (max %d)" % _max_draw)
				_busy_snapshot()
				_finish()
			elif _frames > 60 * 180:
				Engine.time_scale = 1.0
				_check(false, "wave 2 did not finish (phase=%s, enemies=%d, lives=%d)" % [_battle.phase, _battle.enemies.size(), _battle.lives])
				_finish()


## Every live enemy must stay on the path polyline (the core M1 promise).
func _check_path_drift() -> void:
	var pts: Array = _battle.path_world
	for e in _battle.enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		var best: float = 1e9
		for i in range(pts.size() - 1):
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var ab: Vector3 = b - a
			var t: float = clampf((e.global_position - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var closest: Vector3 = a + ab * t
			best = minf(best, e.global_position.distance_to(closest))
		if best > 1.0:
			_failures.append("enemy drifted %.2f off path" % best)
			print("[FAIL] enemy drifted %.2f off path" % best)
			return


## Tracks the worst static draw-call estimate seen while waves run.
func _sample_draw_calls() -> void:
	var est: Dictionary = _battle.estimate_draw_calls()
	_max_draw = maxi(_max_draw, int(est["total"]))


## Busy-combat projection: 12 towers on the field + 20 live enemies.
## The M1 pass criterion is <200 draw calls in Stage 1 combat.
func _busy_snapshot() -> void:
	var b: Battle = _battle
	while b.field.size() < 12:
		b.bench.append(b.data.tower("1-A"))
		b.placing_def = b.bench[b.bench.size() - 1]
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
		b._spawn_enemy("e-s1-basic")
	var est: Dictionary = b.estimate_draw_calls()
	print("[drawcalls] busy snapshot (towers=%d enemies=%d): base=%d shadow=%d total~%d" % [b.field.size(), b.enemies.size(), int(est["base"]), int(est["shadow"]), int(est["total"])])
	_check(int(est["total"]) < 200, "busy-scene estimate < 200 (got %d)" % int(est["total"]))
	print("[drawcalls] sampled live max during waves 1-2: %d" % _max_draw)
