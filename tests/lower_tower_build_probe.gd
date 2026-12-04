extends Node
## Lower-tower construction BAN LIFTED probe (2026-12-04, user — Ch.86).
## The Ch.60 ban ("업그레이드 되고 나면, 하위타워는 건설에 쓰이지
## 못하게 해야되") is gone: the user lifted it because the balance
## did not work out ("밸런스가 좀 안맞아"). Every unlocked tower is
## buildable again, lower tiers included (mob HP +30% offsets it).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/lower_tower_build_probe.tscn
## Verifies (pure rule + real battle):
##  * SkillTreeData.buildable_towers: T2 unlock keeps T1 buildable,
##    T3 keeps T1+T2, the 용광로 발리스타 merge (4-I, prereqs
##    3-A + 3-B) no longer hides either line, 5-A no longer hides
##    anything below it; all 34 towers buildable when fully unlocked.
##  * GameState.is_tower_buildable / buildable_tower_ids wrappers.
##  * Real battle: with {1-A, 2-A, 1-D} unlocked the build list
##    holds all three (3 bottom-bar cards); a 1-A placed while only
##    {1-A, 1-D} are unlocked stays on the field after 2-A is
##    unlocked, and pressing 1-A's card still arms it.
## Captures into ~/workspace/battle-verification/:
##   lower_tower_build_list.png (real render of the build list)
## Prints LOWER_TOWER_BUILD_OK / FAIL. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/battle-verification"

var _failures: Array = []
var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _busy: bool = false
var _placed_cell: Vector2i = Vector2i(-1, -1)


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("LOWER_TOWER_BUILD_OK")
		get_tree().quit(0)
	else:
		print("LOWER_TOWER_BUILD_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _snapshot() -> void:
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
	_gs.open_upgrade_on_lobby = false
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)


func _capture(path: String) -> bool:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		print("[capture] no viewport texture for ", path)
		return false
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d" % [path, img.get_width(), img.get_height()])
	var err: int = img.save_png(path)
	print("[capture] saved %s err=%d" % [path, err])
	return err == OK


func _ids(list: Array) -> Array:
	var out: Array = []
	for e in list:
		out.append(str((e as Dictionary).get("tower_id", "")))
	return out


func _same_set(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for x in a:
		if not b.has(x):
			return false
	return true


func _pure_rule_checks() -> void:
	# Single tower: buildable.
	_check(_same_set(SkillTreeData.buildable_towers({"1-A": true}), ["1-A"]),
		"rule: {1-A} -> buildable [1-A]")
	# Ch.86: T2 unlock keeps T1 buildable; T3 keeps T1+T2.
	_check(_same_set(SkillTreeData.buildable_towers({"1-A": true, "2-A": true}), ["1-A", "2-A"]),
		"rule: {1-A,2-A} -> buildable [1-A, 2-A]")
	_check(_same_set(SkillTreeData.buildable_towers({"1-A": true, "2-A": true, "3-A": true}), ["1-A", "2-A", "3-A"]),
		"rule: {1-A,2-A,3-A} -> buildable all three")
	_check(SkillTreeData.is_buildable_tower("1-A", {"1-A": true, "2-A": true}),
		"rule: 1-A still buildable once 2-A unlocked")
	_check(SkillTreeData.is_buildable_tower("2-A", {"1-A": true, "2-A": true, "3-A": true}),
		"rule: 2-A still buildable once 3-A unlocked")
	_check(SkillTreeData.is_buildable_tower("3-A", {"1-A": true, "2-A": true, "3-A": true}),
		"rule: 3-A buildable as chain tip")
	_check(not SkillTreeData.is_buildable_tower("9-Z", {"1-A": true}),
		"rule: unknown/locked id never buildable")
	# Independent lanes do not affect each other.
	_check(_same_set(SkillTreeData.buildable_towers({"1-A": true, "1-D": true}), ["1-A", "1-D"]),
		"rule: {1-A,1-D} -> both buildable (separate chains)")
	# Merge: 4-I no longer hides either line.
	_check(_same_set(SkillTreeData.buildable_towers({"2-B": true, "3-B": true, "4-I": true}), ["2-B", "3-B", "4-I"]),
		"rule merge: {2-B,3-B,4-I} -> buildable all three")
	_check(_same_set(SkillTreeData.buildable_towers({"3-A": true, "4-I": true}), ["3-A", "4-I"]),
		"rule merge: {3-A,4-I} -> both buildable")
	_check(_same_set(SkillTreeData.buildable_towers(
		{"1-A": true, "2-A": true, "3-A": true, "2-B": true, "3-B": true, "4-I": true}),
		["1-A", "2-A", "3-A", "2-B", "3-B", "4-I"]),
		"rule merge: full 태엽+화염기계 up to 4-I -> all 6 buildable")
	# 5-A no longer hides 4-I and everything below in both lines.
	_check(_same_set(SkillTreeData.buildable_towers(
		{"1-A": true, "2-A": true, "3-A": true, "2-B": true, "3-B": true, "4-I": true, "5-A": true}),
		["1-A", "2-A", "3-A", "2-B", "3-B", "4-I", "5-A"]),
		"rule merge: up to 5-A -> all 7 buildable")
	# Every other lane, full chain -> all towers in the lane.
	_check(_same_set(SkillTreeData.buildable_towers({"1-D": true, "2-F": true, "4-B": true, "5-B": true}), ["1-D", "2-F", "4-B", "5-B"]),
		"rule: fire lane full -> all 4")
	_check(_same_set(SkillTreeData.buildable_towers({"1-E": true, "3-C": true, "4-C": true, "5-C": true}), ["1-E", "3-C", "4-C", "5-C"]),
		"rule: ice lane full -> all 4")
	_check(_same_set(SkillTreeData.buildable_towers({"1-F": true, "3-D": true, "4-H": true, "5-E": true}), ["1-F", "3-D", "4-H", "5-E"]),
		"rule: lightning lane full -> all 4")
	_check(_same_set(SkillTreeData.buildable_towers({"1-H": true, "2-K": true, "3-F": true}), ["1-H", "2-K", "3-F"]),
		"rule: shadow lane full -> all 3")
	_check(_same_set(SkillTreeData.buildable_towers({"1-C": true, "2-G": true, "3-E": true, "5-D": true}), ["1-C", "2-G", "3-E", "5-D"]),
		"rule: mana lane full -> all 4")
	_check(_same_set(SkillTreeData.buildable_towers({"2-L": true, "3-I": true, "4-J": true, "5-G": true}), ["2-L", "3-I", "4-J", "5-G"]),
		"rule: vibration lane full -> all 4")
	_check(_same_set(SkillTreeData.buildable_towers({"2-J": true, "3-J": true, "4-K": true, "5-H": true}), ["2-J", "3-J", "4-K", "5-H"]),
		"rule: gear lane full -> all 4")
	# All 9 lanes fully unlocked -> all 34 towers.
	var all: Dictionary = {}
	for tid in ["1-A", "2-A", "3-A", "2-B", "3-B", "4-I", "5-A",
			"2-L", "3-I", "4-J", "5-G", "2-J", "3-J", "4-K", "5-H",
			"1-D", "2-F", "4-B", "5-B", "1-E", "3-C", "4-C", "5-C",
			"1-F", "3-D", "4-H", "5-E", "1-H", "2-K", "3-F",
			"1-C", "2-G", "3-E", "5-D"]:
		all[tid] = true
	_check(_same_set(SkillTreeData.buildable_towers(all),
		["1-A", "2-A", "3-A", "2-B", "3-B", "4-I", "5-A",
			"2-L", "3-I", "4-J", "5-G", "2-J", "3-J", "4-K", "5-H",
			"1-D", "2-F", "4-B", "5-B", "1-E", "3-C", "4-C", "5-C",
			"1-F", "3-D", "4-H", "5-E", "1-H", "2-K", "3-F",
			"1-C", "2-G", "3-E", "5-D"]),
		"rule: all lanes full -> all 34 buildable (got %d)" % SkillTreeData.buildable_towers(all).size())


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("LOWER_TOWER_BUILD_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snapshot()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_pure_rule_checks()
	# GameState wrappers on a clockwork chain.
	_gs.skill_unlocked = {"1-A": true, "2-A": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.open_upgrade_on_lobby = false
	_gs.save_game()
	_check(_gs.is_tower_buildable("1-A"), "GameState: 1-A buildable with 2-A unlocked")
	_check(_gs.is_tower_buildable("2-A"), "GameState: 2-A buildable as tip")
	_check(_same_set(_gs.buildable_tower_ids(), ["1-A", "2-A"]), "GameState: buildable ids [1-A, 2-A]")

	# Battle baseline: only {1-A, 1-D} unlocked — place a 1-A first,
	# then unlock 2-A and verify the field tower stays AND 1-A stays
	# in the list (ban lifted). 1-A gets capacity level 1 (max 2
	# units) so that after placing one, pressing its card can still
	# arm placing (level 0 caps at 1 unit, which would mask the
	# arming check with the capacity limit).
	_gs.skill_unlocked = {"1-A": true, "1-D": true}
	_gs.skill_upgrades = {"1-A": {"capacity": 1}}
	_gs.save_game()
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	_step = 0


func _first_free_slot(b: Battle) -> Vector2i:
	for y in range(b.rows):
		for x in range(b.cols):
			var cell := Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				return cell
	return Vector2i(-1, -1)


func _field_has(b: Battle, tower_id: String) -> bool:
	for cell in b.field.keys():
		var t: Tower = b.field[cell]
		if is_instance_valid(t) and str(t.def.get("id", "")) == tower_id:
			return true
	return false


func _process(_delta: float) -> void:
	if _busy:
		return
	_busy = true
	match _step:
		0:
			_step = 1
			_busy = false
		1:
			var b: Battle = _battle
			_check(_same_set(_ids(b._build_list), ["1-A", "1-D"]),
				"battle: {1-A,1-D} -> build list [1-A, 1-D] (got %s)" % str(_ids(b._build_list)))
			# Place a 1-A on the field before any higher unlock.
			_placed_cell = _first_free_slot(b)
			_check(_placed_cell != Vector2i(-1, -1), "battle: free slot found for 1-A")
			if _placed_cell != Vector2i(-1, -1):
				b.placing_def = b.data.tower("1-A")
				b._build_placing = true
				b._build_selected_id = "1-A"
				_check(b._place_tower_at(_placed_cell), "battle: 1-A placed at %s" % str(_placed_cell))
				_check(_field_has(b, "1-A"), "battle: field holds the placed 1-A")
			# Now unlock 2-A (same chain, higher tier) and rebuild.
			_gs.skill_unlocked["2-A"] = true
			_gs.save_game()
			b._rebuild_build_list()
			b._refresh_build_list()
			_check(_same_set(_ids(b._build_list), ["1-A", "2-A", "1-D"]),
				"battle: after 2-A unlock -> build list [1-A, 2-A, 1-D] (got %s)" % str(_ids(b._build_list)))
			_check(_field_has(b, "1-A"),
				"battle: placed 1-A STAYS on the field after 2-A unlock")
			_check(b._build_card_nodes.size() == 3,
				"battle: 3 build cards rendered (got %d)" % b._build_card_nodes.size())
			# Pressing the lower tower's card still arms it (ban lifted).
			# The direct placement above left 1-A as the selected
			# placing tower, so cancel that first — otherwise the
			# press would toggle placing OFF instead of arming it.
			b._cancel_placing()
			b._on_build_card_pressed("1-A")
			_check(not b.placing_def.is_empty() and b._build_selected_id == "1-A",
				"battle: pressing 1-A arms placing (ban lifted)")
			_step = 2
			_busy = false
		2:
			# Let the refreshed build list render, then capture.
			_step = 3
			_busy = false
		3:
			_check(_capture(OUT_DIR + "/lower_tower_build_list.png"), "render captured")
			_finish()
			_busy = false
