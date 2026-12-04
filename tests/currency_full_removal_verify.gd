extends Node
## Currency full-removal verification (2026-12-03, Ch.71).
## Run headless for the assertions:
##   ~/godot/godot --headless --path <project> res://tests/currency_full_removal_verify.tscn
## Checks:
##  * 마력석/강화석 variables are gone from Battle (mana, enhance_stones,
##    _note_direct_kill) — b.get() returns null / has_method false.
##  * balance.json has none of the dead mana-economy keys
##    (startManaStone, clearBonusBase/PerWave, summonCost,
##    earlyStartBonusPer5s/Cap, killRewardMultiplier,
##    exchangeRateManaToEther).
##  * S6 sealed slots cost 진화석 2개 (data unlockCostEvo == 2, 16 cells,
##    no unlockCostMana key; lobby gimmick text says 진화석 2개).
##  * S6 unlock flow: 1 stone fails, 3 stones unlocks one slot for 2 —
##    battle mirror AND GameState both deducted.
##  * Final-boss kill grants nothing (no enhance_stones) but still sets
##    _final_boss_dead.
##  * GameState.spend_evolution_stones works; set_checkpoint takes the
##    new (mana/강화석-free) signature.
## Prints CURRENCY_FULL_REMOVAL_OK / FAIL. GameState save is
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
		print("CURRENCY_FULL_REMOVAL_OK")
		get_tree().quit(0)
	else:
		print("CURRENCY_FULL_REMOVAL_FAIL: %s" % str(_failures))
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


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("CURRENCY_FULL_REMOVAL_FAIL: GameState autoload missing")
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

	# --- Stage-1 battle: vars gone, balance keys gone, boss grants nothing ---
	_load_battle("stage-1")
	await get_tree().process_frame
	await get_tree().process_frame
	var b: Battle = _battle
	_check(b.data != null and b.data.loaded, "battle data loaded")
	_check(b.get("mana") == null, "mana var removed")
	_check(b.get("enhance_stones") == null, "enhance_stones var removed")
	_check(not b.has_method("_note_direct_kill"), "_note_direct_kill deleted")
	_check(not b.has_method("_on_enhance_pressed"), "_on_enhance_pressed still gone")
	_check(not b.has_method("_on_sell_pressed"), "_on_sell_pressed still gone")
	for key in ["startManaStone", "clearBonusBase", "clearBonusPerWave", "summonCost", "earlyStartBonusPer5s", "earlyStartBonusCap", "killRewardMultiplier", "exchangeRateManaToEther"]:
		_check(not b.data.balance.has(key), "balance key %s removed" % key)
	_check(not b.data.balance.has("enhance"), "balance enhance section removed (Ch.72)")

	# Final-boss kill: no grant, only the flag.
	b._final_boss_dead = false
	var boss := Enemy.new()
	boss.setup(b.data.enemy("e-s1-boss-10"), b.path_world, 1.0, 1.0)
	b._on_enemy_died(boss)
	_check(b._final_boss_dead, "final boss kill sets _final_boss_dead")
	_check(b.get("enhance_stones") == null, "no enhance_stones after boss kill")
	_check(not str(b._message_label.text).contains("강화석"), "no 강화석 message after boss kill")
	boss.queue_free()
	_free_battle()
	await get_tree().process_frame

	# --- Stage-6 battle: sealed slots cost 진화석 2개 ---
	_load_battle("stage-6")
	await get_tree().process_frame
	await get_tree().process_frame
	b = _battle
	var lk: Dictionary = (b.stage.get("lockedSlots", {}) as Dictionary)
	_check((lk.get("cells", []) as Array).size() == 16, "S6 lockedSlots 16 cells")
	_check(int(lk.get("unlockCostEvo", 0)) == 2, "S6 unlockCostEvo == 2 (got %s)" % str(lk.get("unlockCostEvo", "?")))
	_check(not lk.has("unlockCostMana"), "S6 unlockCostMana key gone")
	_check(b.locked_unlock_cost == 2, "battle locked_unlock_cost == 2")
	_check(b.locked_cells.size() == 16, "16 sealed slots at start")
	var gim: String = Lobby.stage_gimmick_text(b.stage)
	_check(gim.contains("진화석 2개"), "lobby gimmick text says 진화석 2개 (got '%s')" % gim)
	_check(not gim.contains("마력석"), "lobby gimmick text has no 마력석")

	var cell: Vector2i = b.locked_cells_order[0]
	_gs.evolution_stones = 1
	b.evolution_stones = 1
	_check(not b.try_unlock_locked_slot(cell), "S6 unlock fails with 1 evo stone")
	_check(b.locked_cells.has(cell), "S6 cell stays locked with 1 evo stone")
	_gs.evolution_stones = 3
	b.evolution_stones = 3
	_check(b.try_unlock_locked_slot(cell), "S6 unlock succeeds with 3 evo stones")
	_check(not b.locked_cells.has(cell), "S6 cell unlocked")
	_check(b.evolution_stones == 1, "S6 unlock costs 2 evo stones (mirror evo=%d)" % b.evolution_stones)
	_check(_gs.evolution_stones == 1, "S6 unlock deducts 2 evo stones from GameState (gs evo=%d)" % _gs.evolution_stones)
	_check(b.locked_cells.size() == 15, "15 sealed slots remain")
	_free_battle()
	await get_tree().process_frame

	# --- GameState: spend + set_checkpoint new signature ---
	_gs.evolution_stones = 1
	_check(not _gs.spend_evolution_stones(2), "spend_evolution_stones(2) fails with 1 stone")
	_check(_gs.evolution_stones == 1, "failed spend leaves stones untouched")
	_gs.evolution_stones = 3
	_check(_gs.spend_evolution_stones(2), "spend_evolution_stones(2) succeeds with 3 stones")
	_check(_gs.evolution_stones == 1, "spend deducts 2 (gs evo=%d)" % _gs.evolution_stones)
	_gs.set_checkpoint("stage-1")
	_check(_gs.cleared_stages.has("stage-1"), "set_checkpoint (new signature) records the clear")
	_finish()
