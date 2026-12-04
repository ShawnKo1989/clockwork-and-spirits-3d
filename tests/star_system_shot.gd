extends Node
## Star system real-render shots (2026-12-03, Ch.59).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/star_system_shot.tscn
## Captures into ~/workspace/star-verification/:
##   stars_3.png   stage-1 perfect clear: "완벽한 클리어!" + 3 gold stars
##   stars_2.png   boss escape, lives left: "스테이지 클리어!" + 2 stars
##   stars_1.png   failure: "게임결과 실패" + 1 star
##   stars_lobby.png  lobby islands with earned stars (S1 3, S2 2, S3 1)
## All four go through the real code paths (_stage_cleared /
## _on_enemy_reached_core + _process / _show_game_over / lobby
## _refresh_island_states). Prints STAR_SYSTEM_SHOT_OK on success.
## The GameState save is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/star-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAR_SYSTEM_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"cleared": _gs.cleared_stages.duplicate(),
		"stars": _gs.stage_stars.duplicate(),
		"evo_stages": _gs.evo_stone_stages.duplicate(),
		"selected": _gs.selected_stage,
		"save_text": FileAccess.get_file_as_string(GameState.SAVE_PATH) if FileAccess.file_exists(GameState.SAVE_PATH) else "",
	}
	_gs.cleared_stages = []
	_gs.stage_stars = {}
	_gs.evo_stone_stages = []
	_gs.selected_stage = "stage-1"
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("STAR_SYSTEM_SHOT_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var battle: Battle = packed.instantiate()
	add_child(battle)
	await get_tree().process_frame
	await get_tree().process_frame

	# (1) 3 stars: full lives + boss dead -> _stage_cleared.
	battle.stage["id"] = "stage-1"
	battle.lives = battle.max_lives
	battle._final_boss_dead = true
	battle._final_boss_escaped = false
	battle.phase = "fighting"
	battle._stage_cleared()
	await get_tree().process_frame
	await get_tree().process_frame
	print("[shot] 3-star title='%s' stars=%s" % [battle._overlay_title.text, str(battle._overlay_stars.stars)])
	var ok1: bool = _capture(OUT_DIR + "/stars_3.png")

	# (2) 2 stars, boss escape: boss leaks at lives 19/20, then the
	# field empties and _process clears at 2 stars.
	battle.stage["id"] = "stage-2"
	battle.lives = battle.max_lives
	battle._final_boss_dead = false
	battle._final_boss_escaped = false
	battle.phase = "fighting"
	battle.spawn_events.clear()
	battle.enemies.clear()
	var boss := Enemy.new()
	boss.def = {"isBoss": true, "id": "e-s2-boss-15"}
	boss.alive = true
	battle.enemies.append(boss)
	battle._on_enemy_reached_core(boss)
	await get_tree().process_frame
	battle._process(0.016)
	await get_tree().process_frame
	await get_tree().process_frame
	print("[shot] 2-star title='%s' stars=%s lives=%d escaped=%s" % [battle._overlay_title.text, str(battle._overlay_stars.stars), battle.lives, str(battle._final_boss_escaped)])
	var ok2: bool = _capture(OUT_DIR + "/stars_2.png")

	# (3) 1 star: boss leaks at lives 1 -> game over.
	battle.stage["id"] = "stage-3"
	battle.lives = 1
	battle._final_boss_dead = false
	battle._final_boss_escaped = false
	battle.phase = "fighting"
	battle.spawn_events.clear()
	battle.enemies.clear()
	var boss2 := Enemy.new()
	boss2.def = {"isBoss": true, "id": "e-s3-boss-15"}
	boss2.alive = true
	battle.enemies.append(boss2)
	battle._on_enemy_reached_core(boss2)
	await get_tree().process_frame
	await get_tree().process_frame
	print("[shot] 1-star title='%s' stars=%s" % [battle._overlay_title.text, str(battle._overlay_stars.stars)])
	var ok3: bool = _capture(OUT_DIR + "/stars_1.png")

	battle.queue_free()
	await get_tree().process_frame

	# (4) Lobby: islands show earned stars (S1 3, S2 2, S3 1).
	_gs.cleared_stages = ["stage-1", "stage-2", "stage-3"]
	_gs.stage_stars = {"stage-1": 3, "stage-2": 2, "stage-3": 1}
	_gs.selected_stage = "stage-1"
	var lobby_packed: PackedScene = load("res://scenes/lobby.tscn")
	if lobby_packed == null:
		print("STAR_SYSTEM_SHOT_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Node = lobby_packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var s1: int = -1
	var s2: int = -1
	var s3: int = -1
	if lobby.has_method("get") or true:
		var rows: Dictionary = lobby.get("_card_stars")
		if rows is Dictionary:
			s1 = int((rows.get("stage-1") as Control).get("stars")) if rows.has("stage-1") else -1
			s2 = int((rows.get("stage-2") as Control).get("stars")) if rows.has("stage-2") else -1
			s3 = int((rows.get("stage-3") as Control).get("stars")) if rows.has("stage-3") else -1
	print("[shot] lobby stars: S1=%d S2=%d S3=%d" % [s1, s2, s3])
	var ok4: bool = _capture(OUT_DIR + "/stars_lobby.png")

	_restore()
	if ok1 and ok2 and ok3 and ok4 and s1 == 3 and s2 == 2 and s3 == 1:
		print("STAR_SYSTEM_SHOT_OK")
		get_tree().quit(0)
	else:
		print("STAR_SYSTEM_SHOT_FAIL: shots=%s,%s,%s,%s lobby_stars=%d,%d,%d" % [str(ok1), str(ok2), str(ok3), str(ok4), s1, s2, s3])
		get_tree().quit(1)


func _capture(path: String) -> bool:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		print("[capture] no viewport texture for ", path)
		return false
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d format=%s" % [path, img.get_width(), img.get_height(), str(img.get_format())])
	var err: int = img.save_png(path)
	print("[capture] saved %s err=%d" % [path, err])
	return err == OK


func _restore() -> void:
	if _gs == null or _snap.is_empty():
		return
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.stage_stars = (_snap["stars"] as Dictionary).duplicate()
	_gs.evo_stone_stages = (_snap["evo_stages"] as Array).duplicate()
	_gs.selected_stage = str(_snap["selected"])
	var save_text: String = str(_snap.get("save_text", ""))
	if save_text.is_empty():
		if FileAccess.file_exists(GameState.SAVE_PATH):
			DirAccess.remove_absolute(GameState.SAVE_PATH)
	else:
		var f: FileAccess = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(save_text)
			f.close()
	_gs.load_save()
