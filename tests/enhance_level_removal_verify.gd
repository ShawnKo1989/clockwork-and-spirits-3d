extends Node
## Enhance-level system removal verification (2026-12-03, Ch.72).
## Run headless for the assertions:
##   ~/godot/godot --headless --path <project> res://tests/enhance_level_removal_verify.tscn
## Checks:
##  * balance.json has no "enhance" section.
##  * Battle has no _enhance_damage_mult method; Tower has no
##    enhance_level var; _on_enhance_pressed still gone.
##  * Placed 1-A fires through the edited path: the spawned Projectile
##    carries exactly base damage (8.8) with no enhance multiplier,
##    and the skill-tree power track (_skill_damage_mult) is intact
##    at x1.0 with no upgrades.
##  * Tower panel shows no 강화 text (name + stats).
##  * Old-save safety: a checkpoint dict in the old shape
##    (field_enhance / mana / enhance_stones) still loads and a
##    stage launches with an empty field — nothing reads the dead fields.
## Prints ENHANCE_LEVEL_REMOVAL_OK / FAIL. GameState save is
## snapshotted and restored on exit.

var _failures: Array = []
var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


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


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("ENHANCE_LEVEL_REMOVAL_OK")
		get_tree().quit(0)
	else:
		print("ENHANCE_LEVEL_REMOVAL_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _load_battle(stage_id: String) -> void:
	_gs.selected_stage = stage_id
	_gs.start_with_carryover = false
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)


func _free_battle() -> void:
	if _battle != null and is_instance_valid(_battle):
		_battle.queue_free()
	_battle = null


func _place_direct(b: Battle, tower_id: String) -> Vector2i:
	b.placing_def = b.data.tower(tower_id)
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				if b._place_tower_at(cell):
					return cell
				return Vector2i(-1, -1)
	return Vector2i(-1, -1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("ENHANCE_LEVEL_REMOVAL_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snapshot()
	_gs.skill_unlocked = {"1-A": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 100
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.open_upgrade_on_lobby = false
	_gs.save_game()

	# --- Stage-1 battle: system removed, fire path intact ---
	_load_battle("stage-1")
	await get_tree().process_frame
	await get_tree().process_frame
	var b: Battle = _battle
	_check(b.data != null and b.data.loaded, "battle data loaded")
	_check(not b.data.balance.has("enhance"), "balance enhance section removed")
	_check(not b.has_method("_enhance_damage_mult"), "_enhance_damage_mult removed")
	_check(not b.has_method("_on_enhance_pressed"), "_on_enhance_pressed still gone")
	_check(b.has_method("_skill_damage_mult"), "skill-tree damage mult intact")

	var cell: Vector2i = _place_direct(b, "1-A")
	_check(cell != Vector2i(-1, -1), "1-A placed for enhance-removal test")
	var tower: Tower = b.field[cell]
	_check(tower.get("enhance_level") == null, "enhance_level var removed from Tower")
	_check(absf(b._skill_damage_mult(tower) - 1.0) < 0.001, "skill damage mult x1.0 with no upgrades (got %.3f)" % b._skill_damage_mult(tower))

	b._select_tower(tower)
	_check(not str(b._select_name.text).contains("강화"), "panel name has no 강화 suffix (got '%s')" % str(b._select_name.text))
	_check(not str(b._select_stats.text).contains("강화"), "panel stats have no 강화 line (got '%s')" % str(b._select_stats.text))

	# Fire once at a spawned slime: the projectile must carry exactly
	# base damage (1-A: 8.8) — no enhance multiplier anywhere.
	b._spawn_enemy("e-s1-basic")
	await get_tree().process_frame
	var enemy: Enemy = null
	for e in b.enemies:
		if str(e.def.get("id", "")) == "e-s1-basic":
			enemy = e
			break
	_check(enemy != null, "slime spawns for fire test")
	var hp_before: float = enemy.hp
	b._fire_tower(tower, enemy, 1.0)
	var proj: Projectile = null
	for c in b.get_children():
		if c is Projectile and (c as Projectile).target == enemy:
			proj = c as Projectile
			break
	_check(proj != null, "fire spawns a Projectile")
	if proj != null:
		_check(absf(proj.damage - 8.8) < 0.01, "projectile damage is base 8.8, no enhance mult (got %.2f)" % proj.damage)
	var hit: bool = false
	for i in range(600):
		await get_tree().process_frame
		if not is_instance_valid(enemy) or not enemy.alive or enemy.hp < hp_before:
			hit = true
			break
		# Projectile freed on arrival even if the target walked away.
		if proj != null and not is_instance_valid(proj):
			hit = enemy.hp < hp_before or not is_instance_valid(enemy) or not enemy.alive
			break
	_check(hit, "tower shot damages the slime (hp %.1f -> %s)" % [hp_before, ("dead" if not is_instance_valid(enemy) or not enemy.alive else str(enemy.hp))])
	_free_battle()
	await get_tree().process_frame

	# --- Old-save safety: checkpoint in the old shape ---
	_gs.checkpoint = {
		"field_enhance": [{"id": "1-A", "level": 3}],
		"bench_enhance": [],
		"mana": 105,
		"enhance_stones": 4,
	}
	_gs.save_game()
	_load_battle("stage-1")
	await get_tree().process_frame
	await get_tree().process_frame
	var b2: Battle = _battle
	_check(b2.data != null and b2.data.loaded, "old-shape checkpoint save still loads a battle")
	_check(b2.field.is_empty(), "old-shape checkpoint: field starts empty")
	_check(b2.get("enhance_level") == null, "no enhance_level on Battle either")
	_free_battle()
	await get_tree().process_frame
	_finish()
