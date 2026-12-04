extends Node
## Attack range square + buff 3x3 verification (2026-12-03, Ch.81).
## Run headless:
##   ~/godot/godot --headless --path <project> res://tests/range_square_buff3_verify.tscn
## User: "타워들 클릭했을때 밑에 타원형으로 나오는거 뭐야? 공격범위야?
## 이거도 사각형으로 바꾸자. 찌그러진 타원은 지금 화면이랑 안맞아.
## 동그라미나 정사각형식으로 바꿔줘. 그리고, 마력수정 3X3맞아? 내
## 생각보다 범위가 훨씬 넓은데? 자신을 포함한 주변의 타워 9개까지를
## 커버할정도의 범위를 생각햇는데 커버 범위가 너무 넓잖아."
## Task 1 — attack range display ellipse -> square + judgment Chebyshev:
##   Clicking / placing an attack tower shows a gold SQUARE (not the
##   2:1 ellipse): scale.x == scale.z == range * TILE, square texture.
##   Targeting uses the same Chebyshev (square) range, so display and
##   judgment match exactly: an enemy at diagonal (3.5, 3.5) tiles
##   (Chebyshev 3.5, Euclidean 4.95) is in range for a 4.0-range tower;
##   an enemy at (4.5, 0) (Chebyshev 4.5) is out of range.
## Task 2 — buff 9x9 -> 3x3 (user correction: 3x3 = self + 8 neighbours):
##   1-C/2-G/2-K/3-E auraRadius 4.0 -> 1.0; 5-D/6-D stay 5.0 (top tier,
##   circular); dealers 4-B/4-D/6-A untouched. Buff applies at Chebyshev
##   1 (axis AND diagonal) but not at Chebyshev 2. Info text reads
##   "반경 1칸" (dynamic from auraRadius). 2-K curse also shrinks to
##   radius 1 (shared auraRadius) and follows the square display.
## Prints RANGE_SQUARE_BUFF3_OK / FAIL. The GameState save is
## snapshotted and restored on exit.

const SAVE_PATH := "user://save.json"
const TOWERS_JSON := "res://data/towers.json"

var _gs: Node = null
var _snap_text: String = ""
var _snap_had_file: bool = false
var _failures: Array = []
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[range-square] PASS: ", label)
	else:
		_failures.append(label)
		print("[range-square] FAIL: ", label)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("RANGE_SQUARE_BUFF3_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap_had_file = FileAccess.file_exists(SAVE_PATH)
	if _snap_had_file:
		_snap_text = FileAccess.get_file_as_string(SAVE_PATH)

	# --- Data checks (Task 2, towers.json as loaded by the game) ---
	var text: String = FileAccess.get_file_as_string(TOWERS_JSON)
	var parsed: Variant = JSON.parse_string(text)
	_check(parsed is Dictionary, "towers.json parses as a Dictionary")
	if not (parsed is Dictionary):
		_finish()
		return
	var towers: Array = (parsed as Dictionary).get("towers", [])
	_check(towers.size() == 59, "towers.json still has 59 towers (got %d)" % towers.size())
	var by_id: Dictionary = {}
	for tw in towers:
		by_id[str(tw.get("id", ""))] = tw
	for tid in ["1-C", "2-G", "2-K", "3-E"]:
		var tw: Dictionary = by_id.get(tid, {})
		_check(is_equal_approx(float(tw.get("auraRadius", -1.0)), 1.0), "%s auraRadius is 1.0 (3x3, got %s)" % [tid, str(tw.get("auraRadius", "?"))])
	for tid in ["5-D", "6-D"]:
		var tw: Dictionary = by_id.get(tid, {})
		_check(is_equal_approx(float(tw.get("auraRadius", -1.0)), 5.0), "%s auraRadius stays 5.0 (top tier, got %s)" % [tid, str(tw.get("auraRadius", "?"))])
	_check(is_equal_approx(float((by_id.get("4-B", {}) as Dictionary).get("auraRadius", -1.0)), 4.0), "4-B auraRadius stays 4.0 (dealer, untouched)")
	_check(is_equal_approx(float((by_id.get("4-D", {}) as Dictionary).get("auraRadius", -1.0)), 4.0), "4-D auraRadius stays 4.0 (dealer, untouched)")
	_check(is_equal_approx(float((by_id.get("6-A", {}) as Dictionary).get("auraRadius", -1.0)), 5.0), "6-A auraRadius stays 5.0 (dealer, untouched)")
	# Buff values unchanged.
	_check(is_equal_approx(float((by_id.get("1-C", {}) as Dictionary).get("buffAttackSpeed", -1.0)), 0.15), "1-C buffAttackSpeed stays 0.15")
	_check(is_equal_approx(float((by_id.get("2-G", {}) as Dictionary).get("buffDamage", -1.0)), 0.25), "2-G buffDamage stays 0.25")
	_check(is_equal_approx(float((by_id.get("2-K", {}) as Dictionary).get("buffAttackSpeed", -1.0)), 0.056), "2-K buffAttackSpeed stays 0.056")
	_check(is_equal_approx(float((by_id.get("3-E", {}) as Dictionary).get("buffAttackSpeed", -1.0)), 0.25), "3-E buffAttackSpeed stays 0.25")
	_check(is_equal_approx(float((by_id.get("3-E", {}) as Dictionary).get("buffDamage", -1.0)), 0.2), "3-E buffDamage stays 0.2")

	# --- GameState: unlock the towers used below BEFORE the battle loads ---
	_gs.skill_unlocked = {"1-A": true, "1-B": true, "1-C": true, "1-D": true, "1-E": true, "2-K": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 20000
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"

	# --- In-game checks (real Stage-1 battle) ---
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		_failures.append("main scene failed to load")
		_finish()
		return
	_battle = packed.instantiate() as Battle
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	_run_battle_checks(by_id)
	_finish()


func _run_battle_checks(by_id: Dictionary) -> void:
	var b: Battle = _battle
	# --- Task 2: square buff coverage is now 3x3 (Chebyshev 1) ---
	_check(b._is_square_aura_def(by_id.get("1-C", {})), "1-C is a square-aura tower")
	_check(b._is_square_aura_def(by_id.get("2-K", {})), "2-K is a square-aura tower")
	_check(not b._is_square_aura_def(by_id.get("5-D", {})), "5-D is NOT square-aura (top tier kept)")
	_check(not b._is_square_aura_def(by_id.get("1-A", {})), "1-A is NOT square-aura (attacker)")
	# Place 1-C at the first free slot, then pick test slots by their
	# offset from it: A = Chebyshev 1 axis (1,0), B = Chebyshev 1
	# diagonal (1,1, square-only zone: Euclidean 1.41), C = Chebyshev 2.
	var base: Vector2i = _first_free_slot(b)
	_check(base != Vector2i(-1, -1), "a free slot exists for 1-C")
	if base == Vector2i(-1, -1):
		return
	b._on_build_card_pressed("1-C")
	if not b._place_tower_at(base):
		_check(false, "1-C placed at base %s" % str(base))
		return
	_check(true, "1-C placed at base %s" % str(base))
	var sup: Tower = b.field.get(base, null)
	_check(sup != null, "placed 1-C is on the field")
	if sup == null:
		return
	# 1-C ghost display was already checked before placing (max 1 unit,
	# so the card cannot re-equip once placed) — check the selected
	# display instead below, after the buff test.
	var slot_a: Vector2i = Vector2i(-1, -1)
	var slot_b: Vector2i = Vector2i(-1, -1)
	var slot_c: Vector2i = Vector2i(-1, -1)
	for y in range(b.rows):
		for x in range(b.cols):
			var c: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(c) or b.field.has(c):
				continue
			var dx: int = absi(c.x - base.x)
			var dz: int = absi(c.y - base.y)
			var cheb: int = maxi(dx, dz)
			if cheb == 1 and dx == 1 and dz == 0 and slot_a == Vector2i(-1, -1):
				slot_a = c
			elif cheb == 1 and dx == 1 and dz == 1 and slot_b == Vector2i(-1, -1):
				slot_b = c
			elif cheb == 2 and slot_c == Vector2i(-1, -1):
				slot_c = c
	_check(slot_a != Vector2i(-1, -1), "a slot at Chebyshev 1 axis exists (got %s)" % str(slot_a))
	_check(slot_b != Vector2i(-1, -1), "a slot at Chebyshev 1 diagonal exists (got %s)" % str(slot_b))
	_check(slot_c != Vector2i(-1, -1), "a slot at Chebyshev 2 exists (got %s)" % str(slot_c))
	if slot_a == Vector2i(-1, -1) or slot_b == Vector2i(-1, -1) or slot_c == Vector2i(-1, -1):
		return
	var test_ids: Array = ["1-A", "1-B", "1-D"]
	var test_cells: Array = [slot_a, slot_b, slot_c]
	var test_towers: Array = []
	for i in range(3):
		var tid: String = str(test_ids[i])
		b._on_build_card_pressed(tid)
		if not b._place_tower_at(test_cells[i]):
			_check(false, "%s placed at %s" % [tid, str(test_cells[i])])
			return
		_check(true, "%s placed at %s" % [tid, str(test_cells[i])])
		var tt: Tower = b.field.get(test_cells[i], null)
		_check(tt != null, "placed %s is on the field" % tid)
		if tt != null:
			test_towers.append(tt)
	if test_towers.size() != 3:
		return
	# 1-C buffAttackSpeed 0.15 -> aspd 1.15 when inside, 1.0 when outside.
	var m0: Vector2 = b._support_multipliers(test_towers[0] as Tower)
	_check(is_equal_approx(m0.x, 1.15), "tower at Chebyshev 1 axis is buffed (aspd 1.15, got %.3f)" % m0.x)
	var m1: Vector2 = b._support_multipliers(test_towers[1] as Tower)
	_check(is_equal_approx(m1.x, 1.15), "tower at Chebyshev 1 diagonal is buffed — square includes diagonals (aspd 1.15, got %.3f)" % m1.x)
	var m2: Vector2 = b._support_multipliers(test_towers[2] as Tower)
	_check(is_equal_approx(m2.x, 1.0), "tower at Chebyshev 2 is NOT buffed (aspd 1.0, got %.3f)" % m2.x)
	# Info text reads the radius from the data (dynamic).
	var stats_1c: String = b._tower_stats_text(by_id.get("1-C", {}))
	_check("반경 1칸" in stats_1c, "1-C info text says 반경 1칸 (got: %s)" % stats_1c.replace("\n", " / "))

	# --- Task 2 display: selected 1-C shows a small green 3x3 square ---
	b._select_tower(sup)
	b._update_range_aura()
	_check(b._range_aura.visible, "range aura visible for selected 1-C")
	_check(is_equal_approx(b._range_aura.scale.x, 3.0) and is_equal_approx(b._range_aura.scale.z, 3.0),
		"1-C aura is a square 3x3 tiles (scale 3, got %s)" % str(b._range_aura.scale))
	_check(b._range_aura_mat.albedo_texture == b._range_aura_square_texture(), "1-C aura uses the square texture")
	_check(is_equal_approx(b._range_aura_mat.albedo_color.g, 0.839), "1-C aura is green (got %s)" % str(b._range_aura_mat.albedo_color))

	# --- Task 1 display: selected 1-A shows a gold SQUARE, not an ellipse ---
	var atk: Tower = test_towers[0] as Tower
	b._select_tower(atk)
	b._update_range_aura()
	_check(b._range_aura.visible, "range aura visible for selected 1-A")
	# 1-A range 4.0 tiles (Ch.68) -> half-side 8.0 world units, square.
	_check(is_equal_approx(b._range_aura.scale.x, 8.0) and is_equal_approx(b._range_aura.scale.z, 8.0),
		"1-A aura is a square (scale 8x8, got %s)" % str(b._range_aura.scale))
	_check(is_equal_approx(b._range_aura.scale.x, b._range_aura.scale.z), "1-A aura has no 2:1 squish (x == z)")
	_check(b._range_aura_mat.albedo_texture == b._range_aura_square_texture(), "1-A aura uses the square texture")
	_check(is_equal_approx(b._range_aura_mat.albedo_color.r, 1.0) and is_equal_approx(b._range_aura_mat.albedo_color.g, 0.85), "1-A aura is gold (got %s)" % str(b._range_aura_mat.albedo_color))
	# Placing ghost: equip 1-E (unlocked, never placed — 1-A is already
	# at its base capacity of 1 after the buff test, so it cannot
	# re-equip). 1-E range is 3.0 tiles -> ghost aura square 6x6.
	b._on_build_card_pressed("1-E")
	if b.ghost != null and b.ghost.visible:
		var ghost_cell: Vector2i = _first_free_slot(b)
		b.ghost.global_position = b.cell_to_world(ghost_cell)
		b._update_range_aura()
		_check(is_equal_approx(b._range_aura.scale.x, 6.0) and is_equal_approx(b._range_aura.scale.z, 6.0),
			"1-E ghost aura is a square (scale 6x6, got %s)" % str(b._range_aura.scale))
		_check(b._range_aura_mat.albedo_texture == b._range_aura_square_texture(), "1-E ghost aura uses the square texture")
		b._cancel_placing()
	else:
		_check(false, "1-E ghost exists and is visible for the placing check")

	# --- Task 1 judgment: Chebyshev targeting ---
	# 1-A range is 4.0 tiles. Spawn one enemy and put it at:
	#   A = diagonal (3.5, 3.5): Chebyshev 3.5 (IN), Euclidean 4.95 (OUT)
	#   B = axis (4.5, 0): Chebyshev 4.5 (OUT)
	#   C = axis (3.0, 0): Chebyshev 3.0 (IN, control)
	# All synchronous (no await) so the enemy does not move between
	# positioning and the find call.
	var tower_pos: Vector3 = atk.global_position
	b._spawn_enemy("e-s1-basic")
	if b.enemies.is_empty():
		_check(false, "an enemy spawned for the targeting test")
		return
	var e: Enemy = b.enemies[b.enemies.size() - 1] as Enemy
	_check(e != null and e.alive, "spawned enemy is alive")
	if e == null:
		return
	var tile: float = 2.0
	e.global_position = tower_pos + Vector3(3.5 * tile, 0, 3.5 * tile)
	var found_a: Enemy = b._find_target_at(tower_pos, 4.0, [])
	_check(found_a == e, "enemy at diagonal (3.5, 3.5) is targeted (Chebyshev 3.5 <= 4.0, Euclid 4.95 > 4.0)")
	e.global_position = tower_pos + Vector3(4.5 * tile, 0, 0)
	var found_b: Enemy = b._find_target_at(tower_pos, 4.0, [])
	_check(found_b != e, "enemy at axis (4.5, 0) is NOT targeted (Chebyshev 4.5 > 4.0)")
	e.global_position = tower_pos + Vector3(3.0 * tile, 0, 0)
	var found_c: Enemy = b._find_target_at(tower_pos, 4.0, [])
	_check(found_c == e, "enemy at axis (3.0, 0) is targeted (control, Chebyshev 3.0 <= 4.0)")
	e.queue_free()
	b.enemies.erase(e)


func _first_free_slot(b: Battle) -> Vector2i:
	for y in range(b.rows):
		for x in range(b.cols):
			var c: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(c) and not b.field.has(c):
				return c
	return Vector2i(-1, -1)


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("RANGE_SQUARE_BUFF3_OK")
		get_tree().quit(0)
	else:
		print("RANGE_SQUARE_BUFF3_FAIL: %d failures: %s" % [_failures.size(), ", ".join(_failures)])
		get_tree().quit(1)


func _restore() -> void:
	if _gs == null:
		return
	if _snap_had_file:
		var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_snap_text)
			f.close()
	else:
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(SAVE_PATH)
	_gs.load_save()
