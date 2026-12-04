extends Node
## Star system verification (2026-12-03, Ch.59).
## Run headless:
##   ~/godot/godot --headless --path <project> res://tests/star_system_verify.tscn
## Asserts (printed, STAR_SYSTEM_VERIFY_OK/FAIL):
##   * _compute_stars: full lives + boss dead -> 3; boss dead +
##     leaked lives -> 2; boss escaped + lives left -> 2; lives 0
##     -> 1; lives left, no boss kill -> 2.
##   * 3-star clear path (_stage_cleared): title "완벽한 클리어!",
##     overlay shows 3 stars, stage recorded 3, next unlocked.
##   * Boss-escape real path (_on_enemy_reached_core with a boss):
##     lives -1 only (not instant loss), _final_boss_escaped set,
##     then _process with an empty field clears at 2 stars.
##   * 1-star failure path (boss leak at lives 1): game over,
##     overlay shows 1 star, 1 star recorded, NO unlock.
##   * Best-record only: recording 1 after a 3 keeps 3.
##   * Unlock rule: mark_stage_cleared(..., 1) does NOT unlock the
##     next stage; (..., 2) does.
##   * Save/load round-trip: stage_stars persist in save.json and
##     reload (old saves without the key load as all 0).
## Prints STAR_SYSTEM_VERIFY_OK on success. The GameState save is
## snapshotted and restored on exit.

const SAVE_PATH := "user://save.json"

var _gs: Node = null
var _snap_text: String = ""
var _snap_had_file: bool = false
var _failures: Array = []
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[star-verify] PASS: ", label)
	else:
		_failures.append(label)
		print("[star-verify] FAIL: ", label)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAR_SYSTEM_VERIFY_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap_had_file = FileAccess.file_exists(SAVE_PATH)
	if _snap_had_file:
		_snap_text = FileAccess.get_file_as_string(SAVE_PATH)
	# Clean in-memory slate (restored at the end).
	_gs.cleared_stages = []
	_gs.stage_stars = {}
	_gs.evo_stone_stages = []
	_gs.selected_stage = "stage-1"

	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("STAR_SYSTEM_VERIFY_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	_battle = packed.instantiate() as Battle
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	_run_checks()
	_restore()
	if _failures.is_empty():
		print("STAR_SYSTEM_VERIFY_OK")
		get_tree().quit(0)
	else:
		print("STAR_SYSTEM_VERIFY_FAIL: %d failures: %s" % [_failures.size(), ", ".join(_failures)])
		get_tree().quit(1)


func _run_checks() -> void:
	# --- _compute_stars unit checks (stage-1 flood battle) ---
	_battle.lives = _battle.max_lives
	_battle._final_boss_dead = true
	_battle._final_boss_escaped = false
	_check(_battle._compute_stars() == 3, "full lives + boss dead -> 3 stars")
	_battle.lives = _battle.max_lives - 5
	_check(_battle._compute_stars() == 2, "boss dead + leaked lives -> 2 stars")
	_battle.lives = _battle.max_lives
	_battle._final_boss_dead = false
	_battle._final_boss_escaped = true
	_check(_battle._compute_stars() == 2, "boss escaped + full lives -> 2 stars")
	_battle.lives = _battle.max_lives - 3
	_check(_battle._compute_stars() == 2, "boss escaped + leaked lives -> 2 stars")
	_battle._final_boss_dead = false
	_battle._final_boss_escaped = false
	_battle.lives = 5
	_check(_battle._compute_stars() == 2, "lives left, no boss kill -> 2 stars")
	_battle.lives = 0
	_check(_battle._compute_stars() == 1, "lives 0 -> 1 star")

	# --- 3-star clear path (real _stage_cleared) ---
	_battle.stage["id"] = "stage-1"
	_battle.lives = _battle.max_lives
	_battle._final_boss_dead = true
	_battle._final_boss_escaped = false
	_battle.phase = "fighting"
	_battle._stage_cleared()
	_check(_battle.phase == "won", "3-star clear sets phase won")
	_check(_battle._overlay_title.text == "완벽한 클리어!", "3-star clear title is 완벽한 클리어!")
	_check(_battle._overlay_stars != null and _battle._overlay_stars.stars == 3, "3-star clear overlay shows 3 stars")
	_check(_gs.stage_stars_for("stage-1") == 3, "stage-1 recorded 3 stars")
	_check(_gs.cleared_stages.has("stage-1"), "stage-1 in cleared_stages after 3-star clear")
	_check(_gs.is_stage_unlocked(2), "stage-2 unlocked after 3-star clear")

	# --- Best-record only: a later 1-star record must not lower 3 ---
	_gs.record_stage_stars("stage-1", 1)
	_check(_gs.stage_stars_for("stage-1") == 3, "recording 1 after 3 keeps 3 stars")
	_gs.record_stage_stars("stage-1", 3)
	_check(_gs.stage_stars_for("stage-1") == 3, "re-recording 3 keeps 3 stars")

	# --- Unlock rule: 1 star does NOT unlock, 2 stars does ---
	_gs.mark_stage_cleared("stage-2", 1)
	_check(_gs.stage_stars_for("stage-2") == 1, "1-star clear records 1 star")
	_check(not _gs.cleared_stages.has("stage-2"), "1-star clear does NOT add to cleared_stages")
	_check(not _gs.is_stage_unlocked(3), "stage-3 NOT unlocked after 1-star stage-2")
	_gs.mark_stage_cleared("stage-2", 2)
	_check(_gs.stage_stars_for("stage-2") == 2, "2-star clear records 2 stars (best)")
	_check(_gs.cleared_stages.has("stage-2"), "2-star clear adds to cleared_stages")
	_check(_gs.is_stage_unlocked(3), "stage-3 unlocked after 2-star stage-2")

	# --- Boss-escape real path: boss reaches the core at full lives ---
	_battle.stage["id"] = "stage-3"
	_battle.lives = _battle.max_lives
	_battle.max_lives = _battle.max_lives
	_battle._final_boss_dead = false
	_battle._final_boss_escaped = false
	_battle.phase = "fighting"
	_battle.spawn_events.clear()
	_battle.enemies.clear()
	var boss := Enemy.new()
	boss.def = {"isBoss": true, "id": "e-s3-boss-15"}
	boss.alive = true
	_battle.enemies.append(boss)
	var lives_before: int = _battle.lives
	_battle._on_enemy_reached_core(boss)
	_check(_battle.lives == lives_before - 1, "boss leak costs exactly 1 life (not instant loss)")
	_check(_battle._final_boss_escaped, "boss leak sets _final_boss_escaped")
	_check(_battle.phase == "fighting", "boss leak at lives>0 does NOT end the stage")
	# Field is now empty: the next _process tick must 2-star clear.
	_battle._process(0.016)
	_check(_battle.phase == "won", "empty field after boss escape clears the stage")
	_check(_battle._overlay_title.text == "스테이지 클리어!", "boss-escape clear title is 스테이지 클리어! (not perfect)")
	_check(_battle._overlay_stars != null and _battle._overlay_stars.stars == 2, "boss-escape clear overlay shows 2 stars")
	_check(_gs.stage_stars_for("stage-3") == 2, "stage-3 recorded 2 stars after boss escape")
	_check(_gs.cleared_stages.has("stage-3"), "stage-3 in cleared_stages after 2-star clear")
	_check(_gs.is_stage_unlocked(4), "stage-4 unlocked after 2-star stage-3")

	# --- 1-star failure path: boss leak at lives 1 ---
	_battle.stage["id"] = "stage-4"
	_battle.lives = 1
	_battle._final_boss_dead = false
	_battle._final_boss_escaped = false
	_battle.phase = "fighting"
	_battle.spawn_events.clear()
	_battle.enemies.clear()
	var boss2 := Enemy.new()
	boss2.def = {"isBoss": true, "id": "e-s4-boss-15"}
	boss2.alive = true
	_battle.enemies.append(boss2)
	_battle._on_enemy_reached_core(boss2)
	_check(_battle.phase == "lost", "boss leak at lives 1 ends the stage lost")
	_check(_battle._overlay_title.text == "게임결과 실패", "failure overlay title is 게임결과 실패")
	_check(_battle._overlay_stars != null and _battle._overlay_stars.stars == 1, "failure overlay shows 1 star")
	_check(_gs.stage_stars_for("stage-4") == 1, "stage-4 recorded 1 star after failure")
	_check(not _gs.cleared_stages.has("stage-4"), "failed stage-4 NOT in cleared_stages")
	_check(not _gs.is_stage_unlocked(5), "stage-5 NOT unlocked after failed stage-4")

	# --- Save/load round-trip ---
	_gs.save_game()
	var saved_text: String = FileAccess.get_file_as_string(SAVE_PATH)
	_check(saved_text.contains("\"stage_stars\""), "save.json contains stage_stars key")
	_gs.stage_stars = {}
	_gs.cleared_stages = []
	_gs.load_save()
	_check(_gs.stage_stars_for("stage-1") == 3, "reload keeps stage-1 at 3 stars")
	_check(_gs.stage_stars_for("stage-2") == 2, "reload keeps stage-2 at 2 stars")
	_check(_gs.stage_stars_for("stage-3") == 2, "reload keeps stage-3 at 2 stars")
	_check(_gs.stage_stars_for("stage-4") == 1, "reload keeps stage-4 at 1 star")
	_check(_gs.cleared_stages.has("stage-1") and _gs.cleared_stages.has("stage-2") and _gs.cleared_stages.has("stage-3"), "reload keeps cleared stages")
	_check(not _gs.cleared_stages.has("stage-4"), "reload keeps failed stage-4 uncleared")
	# Old save without the key loads as all 0 (never crash).
	_gs.stage_stars = {"stage-9": 99, "bogus": 2, "stage-2": -5}
	_gs.save_game()
	_gs.stage_stars = {}
	_gs.load_save()
	_check(_gs.stage_stars_for("stage-9") == 3, "out-of-range star value clamps to 3 on load")
	_check(_gs.stage_stars_for("stage-2") == 0, "negative star value clamps to 0 on load")
	_check(not _gs.stage_stars.has("bogus"), "non stage-N key dropped on load")


func _restore() -> void:
	# Restore the pre-test save (file + in-memory state).
	if _snap_had_file:
		var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_snap_text)
			f.close()
	else:
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(SAVE_PATH)
	_gs.load_save()
