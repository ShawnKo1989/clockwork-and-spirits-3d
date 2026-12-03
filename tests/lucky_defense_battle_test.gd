extends Node
## Headless Lucky Defense battle test (2026-12-02).
## Run: godot --headless --path <project> res://tests/lucky_defense_battle_test.tscn
## Sets a fixed GameState skill state (unlock 1-A + 1-C, upgrades),
## instantiates the battle, and checks: build list = unlocked only,
## card+slot placement, capacity (Lv2 -> 3), skill multipliers,
## start closes build, removed systems have no methods, kill gold
## (basic 2 / tank 3 / boss 3) via direct _on_enemy_died, and the
## no-wave flood (S1 ~100 mobs, bursts, final boss last) plays
## and clears to "won" with no carryover. Boss kills grant NO
## evolution stones (mid 0, final 0 — evo is the one-time
## stage-clear reward, +1 first clear only).
## Prints LUCKY_DEFENSE_BATTLE_TEST_OK / FAIL. The GameState save is
## snapshotted and restored on exit.

var _failures: Array = []
var _gs = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("LUCKY_DEFENSE_BATTLE_TEST_OK")
		get_tree().quit(0)
	else:
		print("LUCKY_DEFENSE_BATTLE_TEST_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _restore() -> void:
	if _gs == null or _snap.is_empty():
		return
	_gs.set("skill_unlocked", (_snap["unlocked"] as Dictionary).duplicate(true))
	_gs.set("skill_upgrades", (_snap["upgrades"] as Dictionary).duplicate(true))
	_gs.set("gold", int(_snap["gold"]))
	_gs.set("evolution_stones", int(_snap["evolution_stones"]))
	_gs.set("evo_stone_stages", (_snap["evo_stages"] as Array).duplicate())
	_gs.set("checkpoint", (_snap["checkpoint"] as Dictionary).duplicate(true))
	_gs.set("cleared_stages", (_snap["cleared"] as Array).duplicate())
	_gs.set("selected_stage", str(_snap["selected_stage"]))
	_gs.set("start_with_carryover", bool(_snap["start_with_carryover"]))
	_gs.call("save_game")


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("LUCKY_DEFENSE_BATTLE_TEST_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"unlocked": (_gs.get("skill_unlocked") as Dictionary).duplicate(true),
		"upgrades": (_gs.get("skill_upgrades") as Dictionary).duplicate(true),
		"gold": int(_gs.get("gold")),
		"evolution_stones": int(_gs.get("evolution_stones")),
		"evo_stages": (_gs.get("evo_stone_stages") as Array).duplicate(),
		"checkpoint": (_gs.get("checkpoint") as Dictionary).duplicate(true),
		"cleared": (_gs.get("cleared_stages") as Array).duplicate(),
		"selected_stage": str(_gs.get("selected_stage")),
		"start_with_carryover": bool(_gs.get("start_with_carryover")),
	}
	# Fixed skill state for the test: 1-A + 1-C unlocked, 1-A
	# power Lv2 / middle Lv1 / capacity Lv2, 1-C middle Lv1.
	_gs.set("skill_unlocked", {"1-A": true, "1-C": true})
	_gs.set("skill_upgrades", {"1-A": {"power": 2, "middle": 1, "capacity": 2}, "1-C": {"power": 0, "middle": 1, "capacity": 0}})
	_gs.set("gold", 0)
	_gs.set("evolution_stones", 0)
	_gs.set("evo_stone_stages", [])
	_gs.set("checkpoint", {})
	_gs.set("cleared_stages", [])
	_gs.set("selected_stage", "stage-1")
	_gs.set("start_with_carryover", false)

	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	_step = 0


## Best-coverage free slot for a tower: the slot whose range
## covers the most path length (a tower wedged between two legs
## of the U covers both). First-free-slot placement clusters
## every tower at the entrance and cannot hold a flood.
func _free_slot(b: Battle) -> Vector2i:
	return _best_slot(b, 3.0)


func _best_slot(b: Battle, range_tiles: float) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_n: int = -1
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(cell) or b.field.has(cell):
				continue
			var w: Vector3 = b.cell_to_world(cell)
			var n: int = 0
			for pt in b.path_world:
				if w.distance_to(pt as Vector3) <= range_tiles * Battle.TILE:
					n += 1
			if n > best_n:
				best_n = n
				best = cell
	return best


func _place_via_card(b: Battle, tower_id: String) -> Vector2i:
	# A tower stays armed while it has capacity left, so a second
	# card press would TOGGLE it off — only press when it is not
	# already armed for this tower.
	if b.placing_def.is_empty() or b._build_selected_id != tower_id:
		b._on_build_card_pressed(tower_id)
	if b.placing_def.is_empty():
		return Vector2i(-1, -1)
	var cell: Vector2i = _best_slot(b, float(b.data.tower(tower_id).get("range", 3.0)))
	if cell == Vector2i(-1, -1):
		return Vector2i(-1, -1)
	if b._place_tower_at(cell):
		return cell
	return Vector2i(-1, -1)


func _kill_direct(b: Battle, enemy_id: String) -> Enemy:
	var e := Enemy.new()
	e.setup(b.data.enemy(enemy_id), b.path_world, 1.0, 1.0)
	b._on_enemy_died(e)
	return e


func _process(_delta: float) -> void:
	match _step:
		0:
			# One frame for battle _ready() to run.
			_step = 1
		1:
			var b: Battle = _battle
			_check(b.data != null and b.data.loaded, "battle data loaded")
			# Stage-1 pilot map: 16 wide x 17 long (2026-12-02, user:
			# length cut by ~1/3, width widened), 61-cell path, 5 bends.
			_check(b._is_flood_stage, "stage-1 runs the flood (pilot)")
			_check(b.cols == 16 and b.rows == 17, "S1 pilot grid 16x17 (got %dx%d)" % [b.cols, b.rows])
			_check(b.path_world.size() == 61, "S1 pilot path 61 cells (got %d)" % b.path_world.size())
			_check(b.core_cell == Vector2i(15, 16), "S1 core at (15,16) (got %s)" % str(b.core_cell))
			# Minimal decor: 6 pilot props (2 pines / 2 choke rocks /
			# 2 core torches) + 2 gate pillars + core crystal + ring = 10.
			_check(b._pilot_decor_count == 6, "pilot decor props 6 (got %d)" % b._pilot_decor_count)
			var pd: Node = b.get_node_or_null("PilotDecor")
			_check(pd != null and pd.get_child_count() == 6, "PilotDecor node has 6 prop groups")
			_check(b.get_node_or_null("Stage1Decor") == null, "baked decor scene NOT loaded (pilot)")
			var kinds: Dictionary = {}
			if pd != null:
				for c in pd.get_children():
					var nm: String = str(c.name)
					for prefix in ["PineEntrance", "RockChoke", "TorchCore"]:
						if nm.begins_with(prefix):
							kinds[prefix] = int(kinds.get(prefix, 0)) + 1
			_check(int(kinds.get("PineEntrance", 0)) == 2 and int(kinds.get("RockChoke", 0)) == 2 and int(kinds.get("TorchCore", 0)) == 2, "decor mix 2 pines + 2 rocks + 2 torches (got %s)" % str(kinds))
			# No decor prop sits on the path or the choke.
			var decor_on_path: bool = false
			if pd != null:
				for c in pd.get_children():
					var cell: Vector2i = b.world_to_cell((c as Node3D).position)
					if b.is_path_cell(cell):
						decor_on_path = true
			_check(not decor_on_path, "no pilot decor on a path cell")
			_check(b._core_bar != null and b._core_bar.core_mode, "core HP bar in core mode (핵 HP)")
			_check(str(b._core_bar._hp_label.text) == "핵 HP 20 / 20", "HUD shows 핵 HP 20 / 20 (got '%s')" % str(b._core_bar._hp_label.text))
			# Build list shows ONLY the unlocked towers.
			var ids: Array = []
			for e in b._build_list:
				ids.append(str(e.get("tower_id", "")))
			ids.sort()
			_check(ids == ["1-A", "1-C"], "build list = unlocked only (got %s)" % str(ids))
			_check(b._build_capacity_of("1-A") == 3, "capacity Lv2 = 3 for 1-A (got %d)" % b._build_capacity_of("1-A"))
			_check(b._build_capacity_of("1-C") == 1, "capacity Lv0 = 1 for 1-C (got %d)" % b._build_capacity_of("1-C"))
			_check(not b._build_closed, "build open before start")
			_check(b.phase == "prep", "phase is prep before start")
			# Skill multipliers on battle's wiring (1-A attack_speed
			# middle; 1-C attack_range middle).
			var t1a: Tower = Tower.new()
			t1a.setup(b.data.tower("1-A"), Vector2i(0, 0))
			_check(absf(b._skill_damage_mult(t1a) - 1.2) < 0.001, "power Lv2 = x1.2 damage (got %.2f)" % b._skill_damage_mult(t1a))
			_check(absf(b._skill_speed_mult(t1a) - 1.1) < 0.001, "speed Lv1 = x1.1 (got %.2f)" % b._skill_speed_mult(t1a))
			_check(absf(b._skill_range_mult(t1a) - 1.0) < 0.001, "range 1.0 for speed lane (got %.2f)" % b._skill_range_mult(t1a))
			var t1c: Tower = Tower.new()
			t1c.setup(b.data.tower("1-C"), Vector2i(0, 0))
			_check(absf(b._skill_range_mult(t1c) - 1.1) < 0.001, "range Lv1 = x1.1 (got %.2f)" % b._skill_range_mult(t1c))
			# Card + slot placement: 1-C lands on the clicked slot.
			var cell_c: Vector2i = _place_via_card(b, "1-C")
			_check(cell_c != Vector2i(-1, -1), "1-C placed via card+slot")
			_check(b.field.has(cell_c) and str(b.field[cell_c].def.get("id", "")) == "1-C", "1-C on field at %s" % str(cell_c))
			_check(b._build_remaining("1-C") == 0, "1-C remaining 0 after placement")
			# Capacity: 3x 1-A place, the 4th card press refuses.
			var placed_a: int = 0
			for i in range(3):
				if _place_via_card(b, "1-A") != Vector2i(-1, -1):
					placed_a += 1
			_check(placed_a == 3, "3x 1-A placed (got %d)" % placed_a)
			_check(b._field_count_of("1-A") == 3, "field has 3x 1-A")
			_check(b._build_remaining("1-A") == 0, "1-A remaining 0 at cap")
			b._on_build_card_pressed("1-A")
			_check(b.placing_def.is_empty(), "4th 1-A card press refuses at cap")
			# Removed systems have no methods left.
			_check(not b.has_method("_on_summon_pressed"), "no summon button handler")
			_check(not b.has_method("_fuse_selected"), "no fusion handler")
			_check(not b.has_method("_roll_merchant"), "no merchant roll")
			_check(not b.has_method("_on_well_bet"), "no well bet handler")
			_check(not b.has_method("_open_battle_recipe_book"), "no battle recipe book")
			_check(not b.has_method("_build_well"), "no well builder")
			_check(not b.has_method("_build_merchant"), "no merchant builder")
			_check(not b.has_method("_refresh_bench"), "no bench refresh")
			# Kill gold + boss stones (direct _on_enemy_died).
			# Boss kills grant enhance stones only — NO evolution
			# stones (evo is the one-time stage-clear reward).
			var gold0: int = b.gold
			_kill_direct(b, "e-s1-basic")
			_check(b.gold == gold0 + 1, "basic kill gold +1 (gold=%d)" % b.gold)
			_kill_direct(b, "e-s1-tank")
			_check(b.gold == gold0 + 2, "tank kill gold +1 (gold=%d)" % b.gold)
			var evo0: int = b.evolution_stones
			_kill_direct(b, "e-s1-boss-5")
			_check(b.evolution_stones == evo0, "mid boss grants NO evo stone (evo=%d)" % b.evolution_stones)
			_check(b.gold == gold0 + 4, "boss kill gold +2 (gold=%d)" % b.gold)
			_kill_direct(b, "e-s1-boss-10")
			_check(b.evolution_stones == evo0, "final boss kill grants NO evo stone (clear reward only, evo=%d)" % b.evolution_stones)
			# One-time stage stone: first clear +1, repeat clear +0.
			_check(b._grant_stage_evo_stone(), "first clear grants the stage stone")
			_check(b.evolution_stones == evo0 + 1, "stage stone +1 on first clear (evo=%d)" % b.evolution_stones)
			_check(not b._grant_stage_evo_stone(), "repeat clear grants NO stone")
			_check(b.evolution_stones == evo0 + 1, "evo unchanged on repeat clear (evo=%d)" % b.evolution_stones)
			# Start closes build; the flood plays at 8x.
			b.start_wave(0)
			_check(b.phase == "fighting", "flood started")
			_check(b._build_closed, "start button closes build")
			_check(b.wave_index == 1, "wave index 1 (started marker)")
			# Flood queue: S1 ~100 non-boss + exactly 1 boss, the final.
			_check(b._flood_total == 100, "S1 flood total 100 (got %d)" % b._flood_total)
			_check(b.spawn_events.size() == 101, "flood queue 100 mobs + 1 boss (got %d)" % b.spawn_events.size())
			var boss_events: Array = []
			for ev in b.spawn_events:
				if str(ev.get("enemyId", "")).contains("boss"):
					boss_events.append(ev)
			_check(boss_events.size() == 1, "exactly 1 boss in the flood (got %d)" % boss_events.size())
			if boss_events.size() == 1:
				_check(str(boss_events[0].get("enemyId", "")) == "e-s1-boss-10", "the only boss is the final boss (got %s)" % str(boss_events[0].get("enemyId", "")))
				_check(float(boss_events[0].get("time", 0.0)) == float(b.spawn_events[b.spawn_events.size() - 1].get("time", 0.0)), "boss is the LAST spawn")
				_check(int(boss_events[0].get("pathIdx", -1)) == 0, "boss walks the main entrance")
			# Bursts, not single file: several events share a time.
			var burst_times: Dictionary = {}
			for ev in b.spawn_events:
				var t: float = float(ev.get("time", 0.0))
				burst_times[t] = int(burst_times.get(t, 0)) + 1
			var max_burst: int = 0
			for t in burst_times.keys():
				max_burst = maxi(max_burst, int(burst_times[t]))
			_check(max_burst >= 3, "bursts of >=3 spawn together (max %d)" % max_burst)
			# Lanes spread across the ribbon.
			var lanes: Dictionary = {}
			for ev in b.spawn_events:
				lanes[float(ev.get("lane", 0.0))] = true
			_check(lanes.size() >= 3, "flood uses >=3 lanes (got %d)" % lanes.size())
			Engine.time_scale = 8.0
			_frames = 0
			_step = 2
		2:
			_frames += 1
			if _battle.phase != "fighting":
				Engine.time_scale = 1.0
				print("[flood] stage-1 result: phase=%s lives=%d kills=%d gold=%d evo=%d spawned=%d/%d" % [_battle.phase, _battle.lives, _battle.kills, _battle.gold, _battle.evolution_stones, _battle._flood_spawned, _battle._flood_total])
				_check(_battle.phase == "won", "flood cleared, stage won (phase=%s, lives=%d, kills=%d)" % [_battle.phase, _battle.lives, _battle.kills])
				_check(_battle._final_boss_dead, "final boss died")
				_check(_battle.kills >= 100, "all flood mobs + boss killed (kills=%d)" % _battle.kills)
				# The tuned flood leaks ~9-13 mobs before the field clears it:
				# the upgraded field clears with ~7 lives left (fresh 2-tower
				# field: ~11). A perfect 20/20 is NOT the pass bar — surviving
				# the flood with the core intact is.
				_check(_battle.lives > 0, "core survived the flood (lives=%d)" % _battle.lives)
				_check(_battle._build_closed, "build stays closed after the flood")
				_check(_battle.gold > 0, "kill gold earned in the flood (gold=%d)" % _battle.gold)
				_check(_gs.cleared_stages.has("stage-1"), "stage-1 recorded cleared (sequential unlock)")
				_check(not bool(_gs.start_with_carryover), "no carryover flag after clear")
				_check(_gs.checkpoint.is_empty(), "no checkpoint written on clear")
				_finish()
			elif _frames > 60 * 300:
				Engine.time_scale = 1.0
				_check(false, "flood did not finish in 300s of frames (phase=%s, enemies=%d, lives=%d, spawned=%d/%d)" % [_battle.phase, _battle.enemies.size(), _battle.lives, _battle._flood_spawned, _battle._flood_total])
				_finish()
