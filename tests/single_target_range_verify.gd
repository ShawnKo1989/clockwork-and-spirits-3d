extends Node
## Single-target physical tower range verification (2026-12-03, Ch.68).
## Run headless:
##   ~/godot/godot --headless --path <project> res://tests/single_target_range_verify.tscn
## User: "단일대상 공격 타워는 기본사거리를 조금더 늘려봐. 타일 한칸정도 더?"
## Corrected scope (user, 2026-12-03): "디버프/도트/범위 공격타워는
## 아니고 단일 대상으로 물리적 데미지만 입히는 타워야. 스플레시 타워도 안돼"
## Rule (strict, data fields only; ambiguous -> excluded):
##   damageType == physical AND statusEffects empty AND no burnDps /
##   splashRadius / zoneDps / chainTargets / auraRadius / summon* /
##   buff* AND no 'aoe'/'buff'/'summon' tag.
## Exactly 5 towers satisfy it (range +1.0 tile each):
##   1-A 3.0->4.0, 1-B 2.5->3.5, 2-A 3.5->4.5, 2-D 2.5->3.5, 4-K 5.0->6.0
## Named examples that are EXCLUDED by the rule (recorded honestly):
##   3-A 개틀링 발리스타 (chainTargets=2, chain hits 2 enemies total),
##   5-H 궤도포 (splashRadius 3.0 + 'aoe' tag),
##   4-D 영구기관 집행자 (auraRadius 4.0, buff-radius field -> ambiguous).
## Checks:
##  * Data: the 5 targets have the new ranges; spot-checked excluded
##    towers are unchanged; the strict rule applied to all 59 towers
##    yields exactly the 5-target set (exhaustiveness).
##  * In-game (real Stage-1 battle): a placed 1-A has range aura
##    radius 8.0 world units (4.0 tiles x TILE 2.0); an enemy at
##    3.5 tiles is found with range 4.0 but NOT with the old 3.0
##    (proves the +1 tile actually extends targeting); 4-K and 3-A
##    effective range cells are 6.0 / 4.0 via _range_cells_for_def.
## Prints SINGLE_TARGET_RANGE_OK / FAIL. The GameState save is
## snapshotted and restored on exit.

const SAVE_PATH := "user://save.json"
const TOWERS_JSON := "res://data/towers.json"

const NEW_RANGES := {"1-A": 4.0, "1-B": 3.5, "2-A": 4.5, "2-D": 3.5, "4-K": 6.0}
const UNCHANGED := {
	"3-A": 4.0, "5-H": 5.0, "2-L": 2.0, "1-D": 3.0, "4-D": 3.5,
	"2-B": 2.5, "5-A": 4.5, "1-G": 1.0, "2-J": 1.5, "3-I": 4.0,
	"5-G": 4.5, "6-A": 5.0, "H-1": 4.0, "H-5": 4.0, "1-C": 2.0,
	"2-C": 3.0, "1-E": 3.0, "1-F": 3.5, "2-E": 2.5, "2-I": 3.5,
	"4-A": 4.5, "4-J": 4.5, "3-D": 3.5, "3-J": 3.5, "4-H": 3.5,
}

var _gs: Node = null
var _snap_text: String = ""
var _snap_had_file: bool = false
var _failures: Array = []
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[range-verify] PASS: ", label)
	else:
		_failures.append(label)
		print("[range-verify] FAIL: ", label)


func _is_single_physical(tw: Dictionary) -> bool:
	if str(tw.get("damageType", "")) != "physical":
		return false
	if not (tw.get("statusEffects", []) as Array).is_empty():
		return false
	for k in ["burnDps", "splashRadius", "zoneDps", "zoneRadius", "chainTargets",
			"auraRadius", "summonDamage", "summonMax", "summonCooldownSeconds",
			"buffDamage", "buffAttackSpeed",
			# Debuff fields: some towers apply slow/stun/curse/defenseDown
			# via dedicated fields with an EMPTY statusEffects array
			# (e.g. 5-A has defenseDownPct 36.2 with statusEffects []),
			# so the array alone does not catch every debuffer.
			"slowPct", "slowSeconds", "stunChance", "stunSeconds",
			"curseSeconds", "curseTakenDamageUp",
			"defenseDownPct", "defenseDownSeconds"]:
		if tw.has(k):
			return false
	var tags: Array = tw.get("tags", [])
	for t in ["aoe", "buff", "summon"]:
		if t in tags:
			return false
	return true


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("SINGLE_TARGET_RANGE_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap_had_file = FileAccess.file_exists(SAVE_PATH)
	if _snap_had_file:
		_snap_text = FileAccess.get_file_as_string(SAVE_PATH)

	# --- Data-level checks (towers.json as loaded by the game) ---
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
	for tid in NEW_RANGES:
		var tw: Dictionary = by_id.get(tid, {})
		_check(not tw.is_empty(), "target tower %s exists" % tid)
		if not tw.is_empty():
			_check(is_equal_approx(float(tw.get("range", -1.0)), float(NEW_RANGES[tid])),
				"%s range is %s (got %s)" % [tid, str(NEW_RANGES[tid]), str(tw.get("range", "?"))])
	for tid in UNCHANGED:
		var tw: Dictionary = by_id.get(tid, {})
		_check(not tw.is_empty(), "spot-check tower %s exists" % tid)
		if not tw.is_empty():
			_check(is_equal_approx(float(tw.get("range", -1.0)), float(UNCHANGED[tid])),
				"%s range unchanged at %s (got %s)" % [tid, str(UNCHANGED[tid]), str(tw.get("range", "?"))])
	# Exhaustiveness: the strict rule must yield exactly the 5 targets.
	var rule_set: Array = []
	for tw in towers:
		if _is_single_physical(tw):
			rule_set.append(str(tw.get("id", "")))
	rule_set.sort()
	var expect: Array = ["1-A", "1-B", "2-A", "2-D", "4-K"]
	expect.sort()
	_check(rule_set == expect, "strict rule yields exactly the 5 targets (got %s)" % str(rule_set))
	# Named examples excluded for the recorded reasons.
	_check(not _is_single_physical(by_id.get("3-A", {})), "3-A excluded by rule (chainTargets=2)")
	_check(not _is_single_physical(by_id.get("5-H", {})), "5-H excluded by rule (splash + aoe)")
	_check(not _is_single_physical(by_id.get("4-D", {})), "4-D excluded by rule (auraRadius)")
	_check(not _is_single_physical(by_id.get("5-A", {})), "5-A excluded by rule (defenseDownPct 36.2 despite empty statusEffects)")
	_check(not _is_single_physical(by_id.get("2-L", {})), "2-L excluded by rule (splash + aoe)")
	_check(not _is_single_physical(by_id.get("3-I", {})), "3-I excluded by rule (slow + splash)")

	# --- In-game checks (real Stage-1 battle) ---
	_gs.skill_unlocked = {"1-A": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		_failures.append("main scene failed to load")
		_finish()
		return
	_battle = packed.instantiate() as Battle
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	_run_battle_checks()
	_finish()


func _run_battle_checks() -> void:
	var b: Battle = _battle
	# Place 1-A on the first free slot.
	b._on_build_card_pressed("1-A")
	_check(not b.placing_def.is_empty(), "1-A card equips (buildable)")
	var cell: Vector2i = Vector2i(-1, -1)
	for y in range(b.rows):
		for x in range(b.cols):
			var c: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(c) and not b.field.has(c):
				cell = c
				break
		if cell != Vector2i(-1, -1):
			break
	_check(cell != Vector2i(-1, -1), "a free slot cell exists")
	if cell == Vector2i(-1, -1):
		return
	_check(b._place_tower_at(cell), "1-A placed on slot %s" % str(cell))
	var tower: Tower = b.field.get(cell, null)
	_check(tower != null, "placed 1-A is on the field")
	if tower == null:
		return
	# Range aura radius: 4.0 tiles x TILE 2.0 = 8.0 world units.
	var aura: float = b._range_aura_radius(tower)
	_check(is_equal_approx(aura, 8.0), "1-A range aura radius is 8.0 world units (got %.2f)" % aura)
	# Effective range cells via def (no upgrades -> mult 1.0).
	var r4k: float = b._range_cells_for_def(b.data.tower("4-K"), cell)
	_check(is_equal_approx(r4k, 6.0), "4-K effective range is 6.0 cells (got %.2f)" % r4k)
	var r3a: float = b._range_cells_for_def(b.data.tower("3-A"), cell)
	_check(is_equal_approx(r3a, 4.0), "3-A effective range unchanged at 4.0 cells (got %.2f)" % r3a)
	# Targeting: enemy at 3.5 tiles (inside new 4.0, outside old 3.0).
	var enemy := Enemy.new()
	enemy.def = {"id": "test-slime"}
	enemy.alive = true
	enemy.distance = 100.0
	enemy.position = tower.global_position + Vector3(3.5 * Battle.TILE, 0, 0)
	b.add_child(enemy)
	b.enemies.append(enemy)
	var found_new: Enemy = b._find_target_at(tower.global_position, 4.0, ["gear"])
	_check(found_new == enemy, "enemy at 3.5 tiles IS targeted with new range 4.0")
	var found_old: Enemy = b._find_target_at(tower.global_position, 3.0, ["gear"])
	_check(found_old == null, "enemy at 3.5 tiles is NOT targeted with old range 3.0")
	# Boundary: enemy at exactly 4.0 tiles is still in range (<=).
	enemy.position = tower.global_position + Vector3(4.0 * Battle.TILE, 0, 0)
	var found_edge: Enemy = b._find_target_at(tower.global_position, 4.0, ["gear"])
	_check(found_edge == enemy, "enemy at exactly 4.0 tiles is targeted (boundary inclusive)")
	# Just outside: 4.1 tiles is out of range.
	enemy.position = tower.global_position + Vector3(4.1 * Battle.TILE, 0, 0)
	var found_out: Enemy = b._find_target_at(tower.global_position, 4.0, ["gear"])
	_check(found_out == null, "enemy at 4.1 tiles is NOT targeted with range 4.0")


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("SINGLE_TARGET_RANGE_OK")
		get_tree().quit(0)
	else:
		print("SINGLE_TARGET_RANGE_FAIL: %d failures: %s" % [_failures.size(), ", ".join(_failures)])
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
