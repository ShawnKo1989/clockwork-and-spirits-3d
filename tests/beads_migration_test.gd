extends Node
## Beads/ads removal migration test (2026-11-30, Steam).
## Run: ~/godot/godot --headless --path <project> res://tests/beads_migration_test.tscn
## Prints BEADS_MIGRATION_OK on success, ..._FAIL otherwise.
## Writes a fake OLD save (with "beads" / "bead_updated_at" fields,
## as a pre-removal build would have written), loads it, and checks
## that unlocks / checkpoint / recipes / obtained towers / tier
## upgrades survive, that the bead API is gone, and that re-saving
## drops the bead fields. The real save file is snapshotted on
## entry and restored on exit.

var _failures: Array = []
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
		print("BEADS_MIGRATION_OK")
		get_tree().quit(0)
	else:
		print("BEADS_MIGRATION_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _snapshot_save() -> void:
	_save_existed = FileAccess.file_exists("user://save.json")
	if _save_existed:
		_save_text = FileAccess.get_file_as_string("user://save.json")


func _restore_save() -> void:
	if _save_existed:
		var f: FileAccess = FileAccess.open("user://save.json", FileAccess.WRITE)
		if f != null:
			f.store_string(_save_text)
			f.close()
	else:
		DirAccess.remove_absolute("user://save.json")
	GameState.load_save()


func _write_save_text(text: String) -> void:
	var f: FileAccess = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _ready() -> void:
	_snapshot_save()
	var old_save: Dictionary = {
		"save_version": 1,
		"beads": 3,
		"bead_updated_at": 1764500000,
		"cleared_stages": ["stage-1", "stage-2"],
		"checkpoint": {
			"clearedStageId": "stage-2",
			"field": ["1-a", "1-b"],
			"bench": ["1-c"],
			"mana": 120,
			"ether": 45,
			"recipes": {"2-a": true},
		},
		"discovered_recipes": {"2-a": true, "2-b": true},
		"obtained_towers": {"1-a": true, "1-b": true, "1-c": true, "2-a": true},
		"selected_stage": "stage-3",
		"bgm_on": true,
		"sfx_on": false,
		"show_enemy_hp_bars": true,
		"muted": false,
		"tierUpgrades": {"attack": [2, 0, 0, 0, 0, 0], "speed": [0, 1, 0, 0, 0, 0]},
	}
	_write_save_text(JSON.stringify(old_save))
	GameState.load_save()

	_check(GameState.cleared_stages == ["stage-1", "stage-2"],
		"old save: cleared stages kept (got %s)" % str(GameState.cleared_stages))
	_check(str(GameState.checkpoint.get("clearedStageId", "")) == "stage-2",
		"old save: checkpoint stage kept")
	_check(int(GameState.checkpoint.get("mana", 0)) == 120,
		"old save: checkpoint mana kept (got %s)" % str(GameState.checkpoint.get("mana", 0)))
	_check(int(GameState.checkpoint.get("ether", 0)) == 45,
		"old save: checkpoint ether kept")
	_check(GameState.discovered_recipes.has("2-a") and GameState.discovered_recipes.has("2-b"),
		"old save: discovered recipes kept")
	_check(GameState.obtained_towers.has("1-a") and GameState.obtained_towers.has("2-a"),
		"old save: obtained towers kept")
	_check(GameState.selected_stage == "stage-3", "old save: selected stage kept")
	_check(int(GameState.tier_upgrades["attack"][0]) == 2 and int(GameState.tier_upgrades["speed"][1]) == 1,
		"old save: tier upgrades kept")
	_check(GameState.is_stage_unlocked(3), "old save: stage 3 unlocked by stage-2 clear")
	_check(not GameState.has_method("consume_bead"), "no bead API: consume_bead gone")
	_check(not GameState.has_method("beads_now"), "no bead API: beads_now gone")
	_check(not GameState.has_method("settle_beads"), "no bead API: settle_beads gone")
	_check(not GameState.has_method("grant_bead_ad"), "no bead API: grant_bead_ad gone")
	_check(not GameState.has_method("minutes_to_next_bead"), "no bead API: minutes_to_next_bead gone")

	# Launching the next stage costs nothing now — and carries
	# NOTHING over (carryover removed 2026-12-02). The old save's
	# checkpoint dict still loads (migration-safe, read but never
	# consulted), but launch_stage never sets start_with_carryover.
	_check(GameState.launch_stage("stage-3"), "launch stage-3 succeeds with no bead cost")
	_check(not GameState.start_with_carryover, "no carryover on launch (checkpoint stage-2 ignored)")
	var resaved: String = FileAccess.get_file_as_string("user://save.json")
	_check(not resaved.contains("beads"), "re-saved file has no beads field")
	_check(not resaved.contains("bead_updated_at"), "re-saved file has no bead_updated_at field")
	_finish()
