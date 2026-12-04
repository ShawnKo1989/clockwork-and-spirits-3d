extends Node
## 1-A capacity 4 + buff aura 3x3 square + attack range square verification
## (2026-12-03, Ch.73 + Ch.81).
## Ch.81 update (2026-12-03, user): buff 9x9 was too wide — the user meant
## 3x3 (self + 8 neighbours). 1-C/2-G/2-K/3-E auraRadius 4.0 -> 1.0.
## Attack range display also changed from the 2:1 ellipse to a gold
## square, and targeting follows the same Chebyshev (square) range.
## Run headless:
##   ~/godot/godot --headless --path <project> res://tests/capacity_buff_verify.tscn
## User: "녹슨태엽은 개체수 4까지올릴수있도록 조정해. 대신 금액만 좀 비싸게.
## 그리고 지금 버프타워 영역이 바닥에 타원으로 표시되서, 어디까지 버프가
## 되는지 알수가 없어. 타일로 알수있게 네모낳게 표시하자, 최고티어 타워를
## 제외하고는 다 9X9타일크기만큼 커버하는걸로."
## Task 1 — 1-A capacity 4 (level 4, 2000 gold, completion stays 3/3):
##   capacity_purchase_max_level_for("1-A") == 4; other towers unchanged
##   (T1 3, T2+ 1); upgrade_cost(1, 4, capacity, "1-A") == 2000;
##   node completion still at capacity 3/3 (2-A unlock not gated on 2000g).
## Task 2 — buff aura 3x3 square (top tier T5+ excluded):
##   1-C/2-G/2-K/3-E auraRadius == 1.0 (Ch.81: was 4.0/9x9 in Ch.73,
##   user corrected to 3x3 = self + 8 neighbours); 5-D/6-D keep 5.0;
##   4-B/4-D/6-A (dealers with auraRadius) untouched; buff values
##   unchanged. Buff application is square (Chebyshev) for tier < 5
##   buff towers, circular for top-tier; floor display is a green
##   square for tier < 5 buff towers (selection + placing ghost +
##   pulse ring). Attack range display is a gold SQUARE (Ch.81, was
##   the 2:1 ellipse), with Chebyshev targeting to match.
## NOTE: upgrades are bought BEFORE the battle loads (the real flow —
## lobby first, battle second), because _build_list is built at load.
## Prints CAPACITY_BUFF_OK / FAIL. The GameState save is snapshotted
## and restored on exit.

const SAVE_PATH := "user://save.json"
const TOWERS_JSON := "res://data/towers.json"

var _gs: Node = null
var _snap_text: String = ""
var _snap_had_file: bool = false
var _failures: Array = []
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[capacity-buff] PASS: ", label)
	else:
		_failures.append(label)
		print("[capacity-buff] FAIL: ", label)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("CAPACITY_BUFF_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap_had_file = FileAccess.file_exists(SAVE_PATH)
	if _snap_had_file:
		_snap_text = FileAccess.get_file_as_string(SAVE_PATH)

	# --- SkillTreeData-level checks (Task 1) ---
	_check(SkillTreeData.capacity_purchase_max_level_for("1-A") == 4, "1-A purchase cap is 4")
	_check(SkillTreeData.capacity_purchase_max_level_for("1-B") == 3, "1-B purchase cap stays 3")
	_check(SkillTreeData.capacity_purchase_max_level_for("2-A") == 1, "2-A purchase cap stays 1")
	_check(SkillTreeData.capacity_purchase_max_level_for("5-D") == 1, "5-D purchase cap stays 1")
	_check(SkillTreeData.capacity_max_units_for("1-A", 4) == 4, "1-A Lv4 -> 4 units")
	_check(SkillTreeData.capacity_max_units_for("1-A", 3) == 3, "1-A Lv3 -> 3 units")
	_check(SkillTreeData.capacity_max_units_for("1-B", 3) == 3, "1-B Lv3 -> 3 units")
	_check(SkillTreeData.capacity_max_units_for("2-A", 1) == 2, "2-A Lv1 -> 2 units")
	_check(SkillTreeData.upgrade_cost(1, 4, "capacity", "1-A") == 2000, "1-A capacity Lv4 costs 2000 (got %d)" % SkillTreeData.upgrade_cost(1, 4, "capacity", "1-A"))
	_check(SkillTreeData.upgrade_cost(1, 3, "capacity", "1-A") == 1728, "1-A capacity Lv3 still costs 1728")
	_check(SkillTreeData.upgrade_cost(1, 4, "capacity", "1-B") == 0, "1-B capacity Lv4 costs 0 (blocked)")
	_check(SkillTreeData.upgrade_cost(1, 4, "capacity") == 0, "capacity Lv4 without tower id costs 0 (blocked)")
	_check(SkillTreeData.capacity_max_level(1) == 3, "completion cap T1 still 3")
	_check(SkillTreeData.track_max_level(1, "capacity") == 3, "track completion cap T1 capacity still 3")
	_check(SkillTreeData.track_purchase_max_level("1-A", "capacity") == 4, "1-A track purchase cap is 4")
	_check(SkillTreeData.track_purchase_max_level("1-B", "capacity") == 3, "1-B track purchase cap stays 3")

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
		_check(is_equal_approx(float(tw.get("auraRadius", -1.0)), 5.0), "%s auraRadius stays 5.0 (got %s)" % [tid, str(tw.get("auraRadius", "?"))])
	_check(is_equal_approx(float((by_id.get("4-B", {}) as Dictionary).get("auraRadius", -1.0)), 4.0), "4-B auraRadius stays 4.0 (dealer, untouched)")
	_check(is_equal_approx(float((by_id.get("4-D", {}) as Dictionary).get("auraRadius", -1.0)), 4.0), "4-D auraRadius stays 4.0 (dealer, untouched)")
	_check(is_equal_approx(float((by_id.get("6-A", {}) as Dictionary).get("auraRadius", -1.0)), 5.0), "6-A auraRadius stays 5.0 (dealer, untouched)")
	# Buff values unchanged.
	_check(is_equal_approx(float((by_id.get("1-C", {}) as Dictionary).get("buffAttackSpeed", -1.0)), 0.15), "1-C buffAttackSpeed stays 0.15")
	_check(is_equal_approx(float((by_id.get("2-G", {}) as Dictionary).get("buffDamage", -1.0)), 0.25), "2-G buffDamage stays 0.25")
	_check(is_equal_approx(float((by_id.get("2-K", {}) as Dictionary).get("buffAttackSpeed", -1.0)), 0.056), "2-K buffAttackSpeed stays 0.056")
	_check(is_equal_approx(float((by_id.get("3-E", {}) as Dictionary).get("buffAttackSpeed", -1.0)), 0.25), "3-E buffAttackSpeed stays 0.25")
	_check(is_equal_approx(float((by_id.get("3-E", {}) as Dictionary).get("buffDamage", -1.0)), 0.2), "3-E buffDamage stays 0.2")
	_check(is_equal_approx(float((by_id.get("5-D", {}) as Dictionary).get("buffAttackSpeed", -1.0)), 0.4), "5-D buffAttackSpeed stays 0.4")
	_check(is_equal_approx(float((by_id.get("5-D", {}) as Dictionary).get("buffDamage", -1.0)), 0.35), "5-D buffDamage stays 0.35")

	# --- GameState: buy 1-A upgrades BEFORE the battle loads ---
	_gs.skill_unlocked = {"1-A": true, "1-B": true, "1-C": true, "1-D": true, "1-E": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 20000
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_check(int(_gs.upgrade_cost_for("1-A", "capacity")) == 1200, "1-A capacity Lv1 costs 1200 (got %d)" % int(_gs.upgrade_cost_for("1-A", "capacity")))
	_check(bool(_gs.upgrade_track("1-A", "power")), "buy 1-A power Lv1")
	_check(bool(_gs.upgrade_track("1-A", "power")), "buy 1-A power Lv2")
	_check(bool(_gs.upgrade_track("1-A", "power")), "buy 1-A power Lv3")
	_check(bool(_gs.upgrade_track("1-A", "middle")), "buy 1-A middle Lv1")
	_check(bool(_gs.upgrade_track("1-A", "middle")), "buy 1-A middle Lv2")
	_check(bool(_gs.upgrade_track("1-A", "middle")), "buy 1-A middle Lv3")
	_check(bool(_gs.upgrade_track("1-A", "capacity")), "buy 1-A capacity Lv1 (1200)")
	_check(int(_gs.upgrade_cost_for("1-A", "capacity")) == 1440, "1-A capacity Lv2 costs 1440 (got %d)" % int(_gs.upgrade_cost_for("1-A", "capacity")))
	_check(bool(_gs.upgrade_track("1-A", "capacity")), "buy 1-A capacity Lv2 (1440)")
	_check(int(_gs.upgrade_cost_for("1-A", "capacity")) == 1728, "1-A capacity Lv3 costs 1728 (got %d)" % int(_gs.upgrade_cost_for("1-A", "capacity")))
	_check(bool(_gs.upgrade_track("1-A", "capacity")), "buy 1-A capacity Lv3 (1728)")
	_check(int(_gs.tower_max_units("1-A")) == 3, "1-A max units is 3 at capacity Lv3")
	_check(bool(_gs.is_node_completed("1-A")), "1-A node COMPLETED at capacity 3/3 (Lv4 not required)")
	_check(int(_gs.upgrade_cost_for("1-A", "capacity")) == 2000, "1-A capacity Lv4 costs 2000 (got %d)" % int(_gs.upgrade_cost_for("1-A", "capacity")))
	_check(bool(_gs.upgrade_track("1-A", "capacity")), "buy 1-A capacity Lv4 (2000)")
	_check(int(_gs.tower_max_units("1-A")) == 4, "1-A max units is 4 at capacity Lv4")
	_check(int(_gs.capacity_max_level("1-A")) == 4, "GameState capacity_max_level(1-A) is 4")
	_check(int(_gs.capacity_max_level("1-B")) == 3, "GameState capacity_max_level(1-B) stays 3")
	_check(bool(_gs.is_node_completed("1-A")), "1-A node still completed after Lv4")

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
	var gs: Node = _gs
	# --- Task 1: place 4x 1-A, remaining hits 0, a 5th cannot be equipped ---
	# Real flow: press the card ONCE (ghost stays active across placements);
	# pressing the same card again while equipped TOGGLES it off. After the
	# 4th placement _place_tower_at auto-cancels (remaining 0).
	b._on_build_card_pressed("1-A")
	_check(not b.placing_def.is_empty(), "1-A card equips")
	var placed_1a: Array = []
	for i in range(4):
		var cell: Vector2i = _first_free_slot(b)
		if cell == Vector2i(-1, -1):
			_check(false, "a free slot exists for 1-A #%d" % (i + 1))
			return
		if not b._place_tower_at(cell):
			_check(false, "1-A #%d placed on %s" % [i + 1, str(cell)])
			return
		_check(true, "1-A #%d placed on %s" % [i + 1, str(cell)])
		placed_1a.append(cell)
	_check(b._build_remaining("1-A") == 0, "1-A remaining is 0 after placing 4")
	_check(b.placing_def.is_empty(), "placing auto-cancels after the 4th 1-A (max reached)")
	b._on_build_card_pressed("1-A")
	_check(b.placing_def.is_empty(), "5th 1-A cannot be equipped (max reached)")
	_check(int(gs.tower_max_units("1-B")) == 1, "1-B max units is 1 without upgrades")
	# Clear the field for the buff test.
	for c in placed_1a:
		var t: Tower = b.field.get(c, null)
		if t != null:
			t.queue_free()
		b.field.erase(c)

	# --- Task 2: square buff coverage (Chebyshev) ---
	_check(b._is_square_aura_def(by_id.get("1-C", {})), "1-C is a square-aura tower")
	_check(b._is_square_aura_def(by_id.get("2-G", {})), "2-G is a square-aura tower")
	_check(b._is_square_aura_def(by_id.get("2-K", {})), "2-K is a square-aura tower")
	_check(b._is_square_aura_def(by_id.get("3-E", {})), "3-E is a square-aura tower")
	_check(not b._is_square_aura_def(by_id.get("5-D", {})), "5-D is NOT square-aura (top tier kept)")
	_check(not b._is_square_aura_def(by_id.get("6-D", {})), "6-D is NOT square-aura (top tier kept)")
	_check(not b._is_square_aura_def(by_id.get("1-A", {})), "1-A is NOT square-aura (attacker)")
	_check(not b._is_square_aura_def(by_id.get("4-D", {})), "4-D is NOT square-aura (dealer with auraRadius)")
	# --- Placing ghost: 1-C ghost shows the square (before placing 1-C,
	# because its max is 1 unit — once placed, the card cannot re-equip) ---
	b._on_build_card_pressed("1-C")
	_check(b.ghost != null and b.ghost.visible, "1-C ghost exists and is visible")
	if b.ghost != null:
		var ghost_cell: Vector2i = _first_free_slot(b)
		b.ghost.global_position = b.cell_to_world(ghost_cell)
		b._update_range_aura()
		_check(is_equal_approx(b._range_aura.scale.x, 3.0) and is_equal_approx(b._range_aura.scale.z, 3.0),
		"1-C ghost aura is a square 3x3 tiles (scale 3, got %s)" % str(b._range_aura.scale))
		_check(b._range_aura_mat.albedo_texture == b._range_aura_square_texture(), "1-C ghost aura uses the square texture")
	b._cancel_placing()
	# Place 1-C at the first free slot, then pick test slots by their
	# offset from it: A = Chebyshev 1 & Euclidean <= 1 (axis),
	# B = Chebyshev 1 & Euclidean > 1 (off-axis, square-only zone),
	# C = Chebyshev 2 (outside).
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
	_check(bool(sup._pulse_square), "placed 1-C pulse is square")
	_check(sup._pulse_ring != null and sup._pulse_ring.mesh is PlaneMesh, "placed 1-C pulse mesh is a PlaneMesh (square)")
	var slot_a: Vector2i = Vector2i(-1, -1)
	var slot_b: Vector2i = Vector2i(-1, -1)
	var slot_c: Vector2i = Vector2i(-1, -1)
	var best_b_euclid: float = -1.0
	for y in range(b.rows):
		for x in range(b.cols):
			var c: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(c) or b.field.has(c):
				continue
			var dx: int = absi(c.x - base.x)
			var dz: int = absi(c.y - base.y)
			var cheb: int = maxi(dx, dz)
			var euclid: float = sqrt(float(dx * dx + dz * dz))
			if cheb == 1 and euclid <= 1.0 and slot_a == Vector2i(-1, -1):
				slot_a = c
			elif cheb == 1 and euclid > 1.0 and euclid > best_b_euclid:
				slot_b = c
				best_b_euclid = euclid
			elif cheb == 2 and slot_c == Vector2i(-1, -1):
				slot_c = c
	_check(slot_a != Vector2i(-1, -1), "a slot at Chebyshev 1, Euclidean <= 1 exists (got %s)" % str(slot_a))
	_check(slot_b != Vector2i(-1, -1), "a slot at Chebyshev 1, Euclidean > 1 exists (got %s, euclid %.2f)" % [str(slot_b), best_b_euclid])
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
	_check(is_equal_approx(m0.x, 1.15), "tower at Chebyshev 1 / Euclid<=1 is buffed (aspd 1.15, got %.3f)" % m0.x)
	var m1: Vector2 = b._support_multipliers(test_towers[1] as Tower)
	_check(is_equal_approx(m1.x, 1.15), "tower at Chebyshev 1 / Euclid>1 is buffed — square-only zone (aspd 1.15, got %.3f)" % m1.x)
	var m2: Vector2 = b._support_multipliers(test_towers[2] as Tower)
	_check(is_equal_approx(m2.x, 1.0), "tower at Chebyshev 2 is NOT buffed (aspd 1.0, got %.3f)" % m2.x)
	# --- Display: selected 1-C shows a green square; selected 1-A a gold square ---
	b._select_tower(sup)
	b._update_range_aura()
	_check(b._range_aura.visible, "range aura visible for selected 1-C")
	_check(is_equal_approx(b._range_aura.scale.x, 3.0) and is_equal_approx(b._range_aura.scale.z, 3.0),
		"1-C aura is a square 3x3 tiles (scale 3, got %s)" % str(b._range_aura.scale))
	_check(b._range_aura_mat.albedo_texture == b._range_aura_square_texture(), "1-C aura uses the square texture")
	var atk: Tower = test_towers[0] as Tower
	b._select_tower(atk)
	b._update_range_aura()
	_check(b._range_aura.visible, "range aura visible for selected 1-A")
	_check(is_equal_approx(b._range_aura.scale.x, 8.0) and is_equal_approx(b._range_aura.scale.z, 8.0),
		"1-A aura is a square 8x8 world units (got %s)" % str(b._range_aura.scale))
	_check(b._range_aura_mat.albedo_texture == b._range_aura_square_texture(), "1-A aura uses the square texture")
	# --- Top-tier pulse stays a torus (direct Tower, no unlock chain needed) ---
	var t5: Tower = Tower.new()
	t5.setup(by_id.get("5-D", {}), Vector2i(0, 0))
	add_child(t5)
	_check(not bool(t5._pulse_square), "5-D pulse is NOT square (top tier kept)")
	_check(t5._pulse_ring != null and t5._pulse_ring.mesh is TorusMesh, "5-D pulse mesh is a TorusMesh")
	t5.queue_free()
	# --- Refund: 1-A fully bought (power 3 + middle 3 + capacity 4) ---
	# power 600+720+864=2184, middle 2184, capacity 1200+1440+1728+2000=6368 -> 10736 gold; 5 stones.
	var refund: Dictionary = gs.skill_reset_refund()
	_check(int(refund.get("gold", -1)) == 10736, "refund gold is 10736 (got %s)" % str(refund.get("gold", "?")))
	_check(int(refund.get("stones", -1)) == 5, "refund stones is 5 (got %s)" % str(refund.get("stones", "?")))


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
		print("CAPACITY_BUFF_OK")
		get_tree().quit(0)
	else:
		print("CAPACITY_BUFF_FAIL: %d failures: %s" % [_failures.size(), ", ".join(_failures)])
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
