extends Node
## New-8 verification (2026-12-02, worker A).
## Run: ~/godot/godot --headless --path <project> res://tests/new8_verify.tscn
## Checks (debug-granted unlocks, no save mutation beyond restore):
##  * build list shows exactly the 8 new towers (2-L/3-I/3-J/4-I/
##    4-J/4-K/5-G/5-H), capacity 1 each, art path resolves.
##  * all 8 place via card+slot (hero model loads, head + muzzle exist).
##  * EVERY new tower fires at least once — tested ONE AT A TIME
##    (a full field starves downstream towers: upstream towers kill
##    the flood before it reaches them, so a shared flood cannot
##    prove each tower fires).
##  * skill-tree side: 4-I is locked on a fresh state (merge gate).
## Prints NEW8_VERIFY_OK on success, NEW8_VERIFY_FAIL otherwise.
## The GameState save is snapshotted and restored on exit.

const NEW8: Array = ["2-L", "3-I", "3-J", "4-I", "4-J", "4-K", "5-G", "5-H"]

var _failures: Array = []
var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _fired: Dictionary = {}
var _kills0: int = 0
var _idx: int = 0 # which NEW8 tower is under the solo-fire test


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	Engine.time_scale = 1.0
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_restore()
	if _failures.is_empty():
		print("NEW8_VERIFY_OK")
		get_tree().quit(0)
	else:
		print("NEW8_VERIFY_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _snapshot() -> void:
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
		"save_text": FileAccess.get_file_as_string(GameState.SAVE_PATH) if FileAccess.file_exists(GameState.SAVE_PATH) else "",
	}


func _restore() -> void:
	if _snap.is_empty() or _gs == null:
		return
	_gs.skill_unlocked = (_snap["unlocked"] as Dictionary).duplicate()
	_gs.skill_upgrades = (_snap["upgrades"] as Dictionary).duplicate(true)
	_gs.evolution_stones = int(_snap["stones"])
	_gs.gold = int(_snap["gold"])
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.selected_stage = str(_snap["selected"])
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)


## Slot cells closest to the Stage-1 path first, so a tower is in
## range of the flood (towers only fire at enemies in range).
func _slots_near_path(b: Battle, n: int) -> Array:
	var stage: Dictionary = b.data.stage("stage-1")
	var cells: Array = DataLoader._stage_path_cells(stage)
	var scored: Array = []
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(cell):
				continue
			var best: int = 99
			for c in cells:
				var d: int = abs(int(c[0]) - x) + abs(int(c[1]) - y)
				best = mini(best, d)
			scored.append([best, cell])
	scored.sort_custom(func(a: Array, c: Array) -> bool: return int(a[0]) < int(c[0]))
	var out: Array = []
	for s in scored:
		out.append(s[1])
		if out.size() >= n:
			break
	return out


func _place_at(b: Battle, tower_id: String, cell: Vector2i) -> bool:
	if b.placing_def.is_empty() or b._build_selected_id != tower_id:
		b._on_build_card_pressed(tower_id)
	if b.placing_def.is_empty():
		return false
	return b._place_tower_at(cell)


func _new_battle() -> Battle:
	var packed: PackedScene = load("res://scenes/main.tscn")
	var b: Battle = packed.instantiate()
	add_child(b)
	return b


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("NEW8_VERIFY_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snapshot()
	# Gate check FIRST, on a fresh state: 4-I (merge node) is locked
	# until 3-A + 3-B are completed (skill_tree_test covers the full
	# path; here just the fresh-state gate).
	_gs.skill_unlocked = {}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 0
	_gs.gold = 0
	_check(_gs.node_status("4-I") == "locked", "4-I locked with no prereqs done")
	# Debug grant: all 8 new towers unlocked, nothing else.
	var unlocked: Dictionary = {}
	for tid in NEW8:
		unlocked[tid] = true
	_gs.skill_unlocked = unlocked
	_gs.skill_upgrades = {}
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.start_with_carryover = false
	_battle = _new_battle()
	_step = 0


func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			var b: Battle = _battle
			_check(b.data != null and b.data.loaded, "battle data loaded")
			var ids: Array = []
			for e in b._build_list:
				ids.append(str(e.get("tower_id", "")))
			ids.sort()
			var want: Array = NEW8.duplicate()
			want.sort()
			_check(ids == want, "build list = the 8 new towers (got %s)" % str(ids))
			for tid in NEW8:
				_check(b._build_capacity_of(tid) == 1, "%s capacity 1 (got %d)" % [tid, b._build_capacity_of(tid)])
				_check(_gs.tower_max_units(tid) == 1, "%s max units 1 (got %d)" % [tid, _gs.tower_max_units(tid)])
				var art: String = b._tower_art_path(tid)
				_check(not art.is_empty() and ResourceLoader.exists(art), "%s art resolves (%s)" % [tid, art])
				_check(b.data.tower(tid).get("grade", "") != "", "%s has a grade (%s)" % [tid, str(b.data.tower(tid).get("grade", ""))])
			# Place all 8 on the path-nearest slots (model check).
			var slots: Array = _slots_near_path(b, 8)
			_check(slots.size() == 8, "8 path-near slots found (got %d)" % slots.size())
			var placed: int = 0
			for i in range(mini(8, slots.size())):
				var tid: String = NEW8[i]
				if _place_at(b, tid, slots[i] as Vector2i):
					placed += 1
			_check(placed == 8, "all 8 placed via card+slot (got %d)" % placed)
			for tid in NEW8:
				_check(b._field_count_of(tid) == 1, "field has 1x %s" % tid)
			# Every placed tower built its model: head + muzzle exist.
			for cell in b.field.keys():
				var t: Tower = b.field[cell] as Tower
				var tid2: String = str(t.def.get("id", ""))
				_check(t.head != null, "%s head exists" % tid2)
				_check(t.muzzle != null, "%s muzzle exists" % tid2)
			# Solo-fire test, one tower at a time: free this battle
			# and start the first solo run.
			_battle.queue_free()
			_battle = null
			_idx = 0
			_start_solo()
		2:
			# Solo-fire poll: the single tower's cooldown goes
			# positive the moment it fires.
			_frames += 1
			var b2: Battle = _battle
			var tid: String = NEW8[_idx]
			var fired: bool = false
			for cell in b2.field.keys():
				var t2: Tower = b2.field[cell] as Tower
				if str(t2.def.get("id", "")) == tid and float(t2.cooldown) > 0.001:
					fired = true
			if fired:
				_check(true, "%s fired solo in the flood" % tid)
				print("[solo] %s fired after %d frames (kills=%d, phase=%s)" % [tid, _frames, b2.kills, b2.phase])
				_next_solo()
			elif b2.phase != "fighting" or _frames > 60 * 180:
				_check(false, "%s fired solo in the flood (phase=%s, kills=%d, spawned=%d/%d)" % [tid, b2.phase, b2.kills, b2._flood_spawned, b2._flood_total])
				_next_solo()
		3:
			# One frame for the solo battle's _ready, then place
			# the single tower on the path-nearest slot and start.
			var b3: Battle = _battle
			var tid3: String = NEW8[_idx]
			var slots3: Array = _slots_near_path(b3, 1)
			_check(slots3.size() == 1, "%s solo slot found" % tid3)
			var ok3: bool = false
			if slots3.size() == 1:
				ok3 = _place_at(b3, tid3, slots3[0] as Vector2i)
			_check(ok3, "%s solo placed via card+slot" % tid3)
			_kills0 = b3.kills
			b3.start_wave(0)
			_check(b3.phase == "fighting", "%s solo flood started" % tid3)
			Engine.time_scale = 8.0
			_frames = 0
			_step = 2


func _start_solo() -> void:
	var tid: String = NEW8[_idx]
	_gs.skill_unlocked = {tid: true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 0
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.start_with_carryover = false
	_battle = _new_battle()
	# One frame for _ready, then place + start (step 3).
	_frames = 0
	_step = 3


func _next_solo() -> void:
	Engine.time_scale = 1.0
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_idx += 1
	if _idx >= NEW8.size():
		_finish()
		return
	_start_solo()
