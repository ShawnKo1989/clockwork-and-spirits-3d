extends Node
## Upgrade Merchant tests (2026-11-26).
## Run: ~/godot/godot --headless --path <project> res://tests/upgrade_merchant_test.tscn
## Prints UPGRADE_MERCHANT_TEST_OK on success, UPGRADE_MERCHANT_TEST_FAIL otherwise.
## The GameState save file (user://save.json) is snapshotted on entry
## and restored on exit — the carryover/save checks write it for real.
##
## Covers: placeholder costs + 20% escalation, +5% damage / +5% speed
## per level, multiplicative stacking with Enhancement (+10%/level),
## fusion results picking up their NEW tier's bonus, support towers
## unaffected, the 3-per-stage special-goods limit NOT applying to
## upgrades, stage-boundary carryover, save/load round-trip, new-game
## reset, and the merchant shop rendering the 12-track section.

var _failures: Array = []
var _step: int = 0
var _frames: int = 0
var _b: Battle = null
var _b2: Battle = null
var _b3: Battle = null
var _gs: Node = null
var _save_existed: bool = false
var _save_text: String = ""


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore_save()
	if _failures.is_empty():
		print("UPGRADE_MERCHANT_TEST_OK")
		get_tree().quit(0)
	else:
		print("UPGRADE_MERCHANT_TEST_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _snapshot_save() -> void:
	_save_existed = FileAccess.file_exists("user://save.json")
	if _save_existed:
		_save_text = FileAccess.get_file_as_string("user://save.json")


func _restore_save() -> void:
	if _gs != null:
		if _save_existed:
			var f: FileAccess = FileAccess.open("user://save.json", FileAccess.WRITE)
			if f != null:
				f.store_string(_save_text)
				f.close()
			_gs.load_save()
		else:
			DirAccess.remove_absolute("user://save.json")
			_gs.load_save()


func _reset_bench(b: Battle) -> void:
	b.bench.clear()
	b.bench_enhance.clear()
	b.bench_count.clear()
	b._cancel_placing()
	b._refresh_bench()


func _nearest_free_slot_to(b: Battle, pos: Vector3) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = 1e9
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				var d: float = b.cell_to_world(cell).distance_to(pos)
				if d < best_d:
					best_d = d
					best = cell
	return best


func _farthest_free_slot_from(b: Battle, pos: Vector3) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = -1.0
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				var d: float = b.cell_to_world(cell).distance_to(pos)
				if d > best_d:
					best_d = d
					best = cell
	return best


## Place one tower of the given id (optionally at an enhance level) on
## the free slot nearest `near_pos` (or any free slot if null).
## Returns the placed Tower, or null.
func _place_tower(b: Battle, tower_id: String, near_pos: Variant = null, level: int = 0) -> Tower:
	b._bench_add(b.data.tower(tower_id), level)
	var idx: int = b._bench_find_stack(tower_id, level)
	if idx < 0:
		return null
	# ch. 33 bench flow: bench press opens the selection panel;
	# 배치하기 arms placing, then a pad click places.
	b._on_bench_pressed(idx)
	b._on_bench_place_pressed()
	var cell: Vector2i = Vector2i(-1, -1)
	if near_pos != null:
		cell = _nearest_free_slot_to(b, near_pos)
	else:
		for y in range(b.rows):
			for x in range(b.cols):
				var c: Vector2i = Vector2i(x, y)
				if b.is_slot_cell(c) and not b.field.has(c):
					cell = c
					break
			if cell != Vector2i(-1, -1):
				break
	if cell == Vector2i(-1, -1):
		return null
	if not b._place_tower_at(cell):
		return null
	return b.field.get(cell)


func _projectile_damage(b: Battle, tower: Tower, target: Enemy) -> float:
	b._fire_tower(tower, target, 1.0)
	# The newest projectile is the LAST Projectile child (earlier
	# test shots may still be flying).
	var dmg: float = -1.0
	for ch in b.get_children():
		if ch is Projectile:
			dmg = float((ch as Projectile).damage)
	return dmg


func _upgrade_row(b: Battle, tier: int, track: String) -> Dictionary:
	for row in b._upgrade_rows:
		if int(row.get("tier", 0)) == tier and str(row.get("track", "")) == track:
			return row
	return {}


func _ready() -> void:
	_snapshot_save()
	_gs = get_tree().root.get_node_or_null("GameState")
	_check(_gs != null, "GameState autoload present")
	# Clean campaign state so battle 1 starts a fresh run (its _ready
	# resets tier upgrades to 0 on the non-carryover path).
	_gs.checkpoint = {}
	_gs.cleared_stages = []
	_gs.selected_stage = "stage-1"
	_gs.beads = 5
	_gs.bead_updated_at = 0
	_gs.set("start_with_carryover", false)
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_b = packed.instantiate()
	add_child(_b)
	_step = 0


func _process(_delta: float) -> void:
	match _step:
		0:
			_frames += 1
			if _frames >= 2:
				_step_buys_and_combat()
				_step = 1
				_frames = 0
		1:
			_frames += 1
			if _frames >= 2:
				_step_stage_clear()
				_step = 2
				_frames = 0
		2:
			_gs.set("start_with_carryover", true)
			var packed: PackedScene = load("res://scenes/main.tscn")
			_b2 = packed.instantiate()
			add_child(_b2)
			_step = 3
			_frames = 0
		3:
			_frames += 1
			if _frames >= 2:
				_step_carryover_save_reset()
				# _step_carryover_save_reset sets _step = 4 (fresh
				# battle 3 needs two frames before its checks).
				_frames = 0
		4:
			_frames += 1
			if _frames >= 2:
				_step_new_game_reset()
				_finish()


## --- Buys, costs, combat multipliers, fusion, shop render ---
func _step_buys_and_combat() -> void:
	var b: Battle = _b
	b.prep_time_left = 999.0
	# Defaults: all tracks level 0.
	_check(b.tier_upgrades.get("attack", []) == [0, 0, 0, 0, 0, 0], "fresh run: attack levels all 0")
	_check(b.tier_upgrades.get("speed", []) == [0, 0, 0, 0, 0, 0], "fresh run: speed levels all 0")
	# Placeholder base costs (level 0) for every tier / both tracks.
	var bases: Array = [30, 50, 80, 120, 180, 250]
	for t in range(1, 7):
		_check(b._tier_upgrade_cost(t, "attack") == bases[t - 1], "T%d attack base cost %d" % [t, bases[t - 1]])
		_check(b._tier_upgrade_cost(t, "speed") == bases[t - 1], "T%d speed base cost %d" % [t, bases[t - 1]])

	b.mana = 10000
	b.merchant_available = true
	# Buy T1 attack -> +5% damage on tier 1, mana -30.
	b._on_upgrade_buy(1, "attack")
	_check(b.mana == 9970, "T1 attack buy deducts 30 mana (got %d)" % b.mana)
	_check(b._tier_upgrade_level(1, "attack") == 1, "T1 attack level 1")
	_check(absf(b._tier_upgrade_damage_mult_for_tier(1) - 1.05) < 0.001, "T1 damage mult 1.05")
	_check(absf(b._tier_upgrade_damage_mult_for_tier(2) - 1.0) < 0.001, "T2 damage mult still 1.0")
	_check(int(_gs.tier_upgrades.get("attack", [])[0]) == 1, "purchase syncs to GameState live")
	# Buy the same track again -> price +20% (36), bonus 10%.
	_check(b._tier_upgrade_cost(1, "attack") == 36, "T1 attack next cost 36 (+20%)")
	b._on_upgrade_buy(1, "attack")
	_check(b.mana == 9934, "second T1 attack buy deducts 36 (got %d)" % b.mana)
	_check(b._tier_upgrade_level(1, "attack") == 2, "T1 attack level 2")
	_check(absf(b._tier_upgrade_damage_mult_for_tier(1) - 1.10) < 0.001, "T1 damage mult 1.10")
	_check(b._tier_upgrade_cost(1, "attack") == 43, "T1 attack next cost 43 (round(30*1.44))")
	# Buy T3 speed -> +5% attack speed on tier 3 only.
	b._on_upgrade_buy(3, "speed")
	_check(b._tier_upgrade_level(3, "speed") == 1, "T3 speed level 1")
	_check(absf(b._tier_upgrade_speed_mult_for_tier(3) - 1.05) < 0.001, "T3 speed mult 1.05")
	_check(absf(b._tier_upgrade_speed_mult_for_tier(1) - 1.0) < 0.001, "T1 speed mult still 1.0")
	# The 3-per-stage special-goods limit does NOT apply to upgrades:
	# at the limit, an upgrade buy still succeeds and the counter is
	# untouched.
	b.merchant_purchases = 3
	var mana_before: int = b.mana
	b._on_upgrade_buy(2, "attack")
	_check(b._tier_upgrade_level(2, "attack") == 1, "upgrade buy works at merchant_purchases == 3")
	_check(b.merchant_purchases == 3, "upgrade buy does not consume the 3-per-stage limit")
	_check(b.mana == mana_before - 50, "T2 attack buy deducts 50 (got %d)" % b.mana)
	# Unaffordable: level and mana unchanged.
	b.mana = 10
	b._on_upgrade_buy(6, "attack")
	_check(b._tier_upgrade_level(6, "attack") == 0, "unaffordable T6 attack stays level 0")
	_check(b.mana == 10, "unaffordable buy deducts nothing")
	b.mana = 10000
	# Merchant absent: no buy (same gate as exchange / scroll).
	b.merchant_available = false
	b._on_upgrade_buy(1, "speed")
	_check(b._tier_upgrade_level(1, "speed") == 0, "no buy while merchant absent")
	b.merchant_available = true

	# Support towers: the attack track has no effect (no damage), and
	# the speed track has no rate to speed up (attackSpeed 0.0 — the
	# combat loop skips them, their buffs are passive auras).
	var start_pos: Vector3 = b.path_world[0]
	var support_cell: Vector2i = _farthest_free_slot_from(b, start_pos)
	_reset_bench(b)
	b._bench_add(b.data.tower("1-C"), 0)
	b._on_bench_pressed(0)
	b._on_bench_place_pressed()
	_check(b._place_tower_at(support_cell), "support 1-C placed far from path start")
	var support: Tower = b.field[support_cell]
	_check(absf(b._tier_upgrade_damage_mult(support) - 1.0) < 0.001, "support 1-C damage mult 1.0 despite T1 attack Lv2")
	_check(absf(float(support.def.get("attackSpeed", -1.0))) < 0.001, "support 1-C attackSpeed is 0.0 (no rate for the speed track)")
	# Free the support tower so its buff aura cannot leak into the
	# speed-wiring check below.
	b.field.erase(support_cell)
	support.queue_free()

	# Fusion: the result uses its OWN tier's bonus, not the old one.
	# Anchor 1-A + bench 1-A -> 2-A. T1 attack is Lv2 (+10%), T2
	# attack is Lv1 (+5%): the fused 2-A must read 1.05.
	_reset_bench(b)
	for i in range(2):
		b._bench_add(b.data.tower("1-A"), 0)
	b._on_bench_pressed(0)
	b._on_bench_place_pressed()
	var acell: Vector2i = _nearest_free_slot_to(b, start_pos)
	_check(b._place_tower_at(acell), "anchor 1-A placed for fusion")
	var anchor: Tower = b.field[acell]
	b._select_tower(anchor)
	var recipe_2a: Dictionary = {}
	for r in b.data.recipes_with_ingredient("1-A"):
		if str(r.get("resultId", "")) == "2-A":
			recipe_2a = r
			break
	_check(not recipe_2a.is_empty(), "2-A recipe found")
	b._fuse_selected(recipe_2a)
	var fused: Tower = b.field[acell]
	_check(str(fused.def.get("id", "")) == "2-A", "anchor fused to 2-A")
	_check(absf(b._tier_upgrade_damage_mult(fused) - 1.05) < 0.001, "fused 2-A reads T2 bonus 1.05, not T1's 1.10")
	_check(absf(b._tier_upgrade_speed_mult(fused) - 1.0) < 0.001, "fused 2-A speed mult 1.0 (T2 speed 0)")

	# Stacking, end to end through the real fire path: base 8 x
	# enhance 1.20 (level 2) x tier 1.10 (T1 attack Lv2) = 10.56.
	b.wave_index = 1
	b._spawn_enemy("e-s1-basic")
	var enemy: Enemy = b.enemies[b.enemies.size() - 1]
	var t1: Tower = _place_tower(b, "1-A", start_pos)
	_check(t1 != null, "1-A placed for projectile check")
	t1.enhance_level = 2
	var dmg1: float = _projectile_damage(b, t1, enemy)
	_check(absf(dmg1 - 10.56) < 0.01, "1-A projectile 8 x 1.20 x 1.10 = 10.56 (got %.3f)" % dmg1)
	# Tier-2 tower, no enhance: 14 x 1.05 (T2 attack Lv1) = 14.70.
	var t2: Tower = _place_tower(b, "2-A", start_pos)
	_check(t2 != null, "2-A placed for projectile check")
	var dmg2: float = _projectile_damage(b, t2, enemy)
	_check(absf(dmg2 - 14.70) < 0.01, "2-A projectile 14 x 1.05 = 14.70 (got %.3f)" % dmg2)

	# Speed wiring through the real combat tick: 3-A (attackSpeed
	# 3.5, tier 3) with T3 speed Lv1 -> cooldown 1/(3.5*1.05).
	b._spawn_enemy("e-s1-basic")
	var t3: Tower = _place_tower(b, "3-A", start_pos)
	_check(t3 != null, "3-A placed for speed check")
	t3.cooldown = 0.0
	b.phase = "fighting"
	b.wave_time = 0.0
	b._tick_combat(0.016)
	var expect_cd: float = 1.0 / (3.5 * 1.05)
	_check(absf(t3.cooldown - expect_cd) < 0.005, "3-A cooldown 1/(3.5*1.05)=%.4f after tick (got %.4f)" % [expect_cd, t3.cooldown])
	b.phase = "prep"

	# Shop render (headless structural): the panel shows the section
	# with 12 tracks, correct levels/prices, affordability state.
	b._show_merchant_panel()
	_check(b._merchant_panel.visible, "merchant panel opens")
	_check(b._upgrade_rows.size() == 12, "upgrade section has 12 rows (got %d)" % b._upgrade_rows.size())
	var row_t1a: Dictionary = _upgrade_row(b, 1, "attack")
	_check(not row_t1a.is_empty(), "T1 attack row found")
	_check(str((row_t1a.get("label") as Label).text) == "T1 공격력 · Lv 2 (+10%)", "T1 attack row label (got '%s')" % str((row_t1a.get("label") as Label).text))
	_check(str((row_t1a.get("button") as Button).text) == "구매 · 마력석 43", "T1 attack row button price 43 (got '%s')" % str((row_t1a.get("button") as Button).text))
	var row_t3s: Dictionary = _upgrade_row(b, 3, "speed")
	_check(str((row_t3s.get("label") as Label).text) == "T3 공속 · Lv 1 (+5%)", "T3 speed row label (got '%s')" % str((row_t3s.get("label") as Label).text))
	_check(str((row_t3s.get("button") as Button).text) == "구매 · 마력석 96", "T3 speed row button price 96 (got '%s')" % str((row_t3s.get("button") as Button).text))
	var header_found: bool = false
	var all_nodes: Array = []
	_collect(b._merchant_panel, all_nodes)
	for n in all_nodes:
		if n is Label and str((n as Label).text) == "— 업그레이드 —":
			header_found = true
	_check(header_found, "upgrade section header '— 업그레이드 —' present in panel")
	# Affordability: mana 0 -> every buy button disabled; mana high
	# -> every buy button enabled.
	b.mana = 0
	b._refresh_upgrade_rows()
	var all_disabled: bool = true
	var all_enabled: bool = true
	for row in b._upgrade_rows:
		if not ((row.get("button") as Button).disabled):
			all_disabled = false
	_check(all_disabled, "all 12 buy buttons disabled at mana 0")
	b.mana = 10000
	b._refresh_upgrade_rows()
	for row in b._upgrade_rows:
		if (row.get("button") as Button).disabled:
			all_enabled = false
	_check(all_enabled, "all 12 buy buttons enabled at mana 10000")
	b._merchant_panel.visible = false


func _collect(node: Node, out: Array) -> void:
	out.append(node)
	for ch in node.get_children():
		_collect(ch, out)


## --- Stage clear writes the checkpoint with the upgrade levels ---
func _step_stage_clear() -> void:
	var b: Battle = _b
	b.wave_index = int(b.stage.get("totalWaves", 10))
	b.phase = "fighting"
	b._wave_cleared()
	_check(b.phase == "won", "stage clear sets phase won")
	var cp: Dictionary = _gs.checkpoint
	var tu: Dictionary = cp.get("tierUpgrades", {})
	_check(tu.get("attack", []) == [2, 1, 0, 0, 0, 0], "checkpoint attack levels [2,1,0,0,0,0] (got %s)" % str(tu.get("attack", [])))
	_check(tu.get("speed", []) == [0, 0, 1, 0, 0, 0], "checkpoint speed levels [0,0,1,0,0,0] (got %s)" % str(tu.get("speed", [])))


## --- Carryover restore, save/load, new-game reset ---
func _step_carryover_save_reset() -> void:
	var b2: Battle = _b2
	_check(b2.tier_upgrades.get("attack", []) == [2, 1, 0, 0, 0, 0], "carryover battle restores attack [2,1,0,0,0,0] (got %s)" % str(b2.tier_upgrades.get("attack", [])))
	_check(b2.tier_upgrades.get("speed", []) == [0, 0, 1, 0, 0, 0], "carryover battle restores speed [0,0,1,0,0,0] (got %s)" % str(b2.tier_upgrades.get("speed", [])))
	_check(_gs.tier_upgrades.get("attack", []) == [2, 1, 0, 0, 0, 0], "GameState live attack levels match after carryover")
	# Save + reload keeps the levels.
	_gs.save_game()
	_gs.load_save()
	_check(_gs.tier_upgrades.get("attack", []) == [2, 1, 0, 0, 0, 0], "save/load keeps attack [2,1,0,0,0,0] (got %s)" % str(_gs.tier_upgrades.get("attack", [])))
	_check(_gs.tier_upgrades.get("speed", []) == [0, 0, 1, 0, 0, 0], "save/load keeps speed [0,0,1,0,0,0] (got %s)" % str(_gs.tier_upgrades.get("speed", [])))
	# A new game (non-carryover launch) resets them to 0.
	var packed: PackedScene = load("res://scenes/main.tscn")
	_b3 = packed.instantiate()
	add_child(_b3)
	# _ready runs on the next frame; check after two frames via _step
	# 4 — but this function runs inside step 3's frame window, so
	# defer the b3 assertions to the next _process tick.
	_step = 4
	_frames = 0


func _step_new_game_reset() -> void:
	var b3: Battle = _b3
	_check(b3 != null, "fresh battle 3 instantiated")
	if b3 != null:
		_check(b3.tier_upgrades.get("attack", []) == [0, 0, 0, 0, 0, 0], "new game: battle attack levels all 0 (got %s)" % str(b3.tier_upgrades.get("attack", [])))
		_check(b3.tier_upgrades.get("speed", []) == [0, 0, 0, 0, 0, 0], "new game: battle speed levels all 0 (got %s)" % str(b3.tier_upgrades.get("speed", [])))
	_check(_gs.tier_upgrades.get("attack", []) == [0, 0, 0, 0, 0, 0], "new game: GameState attack levels reset to 0")
	_check(_gs.tier_upgrades.get("speed", []) == [0, 0, 0, 0, 0, 0], "new game: GameState speed levels reset to 0")
