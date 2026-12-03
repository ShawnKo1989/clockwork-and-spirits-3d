extends Node
## Headless Lucky Defense battle test (2026-12-02).
## Run: godot --headless --path <project> res://tests/lucky_defense_battle_test.tscn
## Sets a fixed GameState skill state (unlock 1-A + 1-C, upgrades),
## instantiates the battle, and checks: build list = unlocked only,
## card+slot placement, capacity (Lv2 -> 3), skill multipliers,
## start closes build, removed systems have no methods, kill gold
## (basic 2 / tank 3 / boss 3) + boss evolution stones (mid 1 /
## final 2) via direct _on_enemy_died, wave 1 plays and clears.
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
	_gs.set("checkpoint", (_snap["checkpoint"] as Dictionary).duplicate(true))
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
		"checkpoint": (_gs.get("checkpoint") as Dictionary).duplicate(true),
		"selected_stage": str(_gs.get("selected_stage")),
		"start_with_carryover": bool(_gs.get("start_with_carryover")),
	}
	# Fixed skill state for the test: 1-A + 1-C unlocked, 1-A
	# power Lv2 / middle Lv1 / capacity Lv2, 1-C middle Lv1.
	_gs.set("skill_unlocked", {"1-A": true, "1-C": true})
	_gs.set("skill_upgrades", {"1-A": {"power": 2, "middle": 1, "capacity": 2}, "1-C": {"power": 0, "middle": 1, "capacity": 0}})
	_gs.set("gold", 0)
	_gs.set("evolution_stones", 0)
	_gs.set("checkpoint", {})
	_gs.set("selected_stage", "stage-1")
	_gs.set("start_with_carryover", false)

	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	_step = 0


func _free_slot(b: Battle) -> Vector2i:
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				return cell
	return Vector2i(-1, -1)


func _place_via_card(b: Battle, tower_id: String) -> Vector2i:
	# A tower stays armed while it has capacity left, so a second
	# card press would TOGGLE it off — only press when it is not
	# already armed for this tower.
	if b.placing_def.is_empty() or b._build_selected_id != tower_id:
		b._on_build_card_pressed(tower_id)
	if b.placing_def.is_empty():
		return Vector2i(-1, -1)
	var cell: Vector2i = _free_slot(b)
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
			# Kill gold + boss evolution stones (direct _on_enemy_died).
			var gold0: int = b.gold
			_kill_direct(b, "e-s1-basic")
			_check(b.gold == gold0 + 2, "basic kill gold +2 (gold=%d)" % b.gold)
			_kill_direct(b, "e-s1-tank")
			_check(b.gold == gold0 + 5, "tank kill gold +3 (gold=%d)" % b.gold)
			var evo0: int = b.evolution_stones
			_kill_direct(b, "e-s1-boss-5")
			_check(b.evolution_stones == evo0 + 1, "mid boss evo stone +1 (evo=%d)" % b.evolution_stones)
			_check(b.gold == gold0 + 8, "boss kill gold +3 (gold=%d)" % b.gold)
			_kill_direct(b, "e-s1-boss-10")
			_check(b.evolution_stones == evo0 + 3, "final boss evo stone +2 (evo=%d)" % b.evolution_stones)
			# Start closes build; wave 1 plays at 8x.
			b.start_wave(0)
			_check(b.phase == "fighting", "wave 1 started")
			_check(b._build_closed, "start button closes build")
			_check(b.wave_index == 1, "wave index 1")
			Engine.time_scale = 8.0
			_frames = 0
			_step = 2
		2:
			_frames += 1
			if _battle.phase != "fighting":
				Engine.time_scale = 1.0
				_check(_battle.phase == "prep", "wave 1 cleared, back to prep (phase=%s, wave=%d, lives=%d, kills=%d)" % [_battle.phase, _battle.wave_index, _battle.lives, _battle.kills])
				_check(_battle.kills > 0, "enemies killed in wave 1 (got %d)" % _battle.kills)
				_check(_battle.lives == 20, "no lives lost in wave 1 (lives=%d)" % _battle.lives)
				_check(_battle._build_closed, "build stays closed after wave 1")
				_check(_battle.gold > 0, "kill gold earned in wave 1 (gold=%d)" % _battle.gold)
				_finish()
			elif _frames > 60 * 180:
				Engine.time_scale = 1.0
				_check(false, "wave 1 did not finish in 180s of frames (phase=%s, enemies=%d, lives=%d)" % [_battle.phase, _battle.enemies.size(), _battle.lives])
				_finish()
