extends Node
## Real-render starting-stones verification (2026-12-02, deadlock fix).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/starting_stones_shot.tscn
## Flow (the new-save path, end to end):
##   1. Delete the save -> load_save -> fresh save has 3 stones.
##   2. Lobby skill tree open -> capture: 진화석 3 표시.
##   3. Unlock 1-D (불씨 정령) via the lobby button -> capture:
##      1-D unlocked, 2 stones left.
##   4. Battle: build list shows the unlocked 1-D -> capture.
##   5. Place 1-D, start wave 1 -> capture: Stage 1 starts.
## Captures into ~/workspace/skill-tree-verification/ (skill tree)
## and ~/workspace/gallery-verification/ (build list + wave start).
## Prints STARTING_STONES_SHOT_OK on success. The GameState save
## is snapshotted and restored on exit (file included).

const OUT_SKILL := "/home/hatch/workspace/skill-tree-verification"
const OUT_BUILD := "/home/hatch/workspace/gallery-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STARTING_STONES_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
		"save_text": FileAccess.get_file_as_string(GameState.SAVE_PATH) if FileAccess.file_exists(GameState.SAVE_PATH) else "",
	}
	# 1. Fresh save: no file -> load -> 3 starting stones.
	DirAccess.remove_absolute(GameState.SAVE_PATH)
	_gs.load_save()
	print("[state] fresh save: stones=%d unlocked=%d gold=%d" % [_gs.evolution_stones, _gs.skill_unlocked.size(), _gs.gold])
	if _gs.evolution_stones != SkillTreeData.STARTING_EVOLUTION_STONES or not _gs.skill_unlocked.is_empty():
		print("STARTING_STONES_SHOT_FAIL: fresh save is not 3 stones / empty unlocks")
		_restore()
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(OUT_SKILL)
	DirAccess.make_dir_recursive_absolute(OUT_BUILD)

	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("STARTING_STONES_SHOT_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	# 2. Skill tree open with the fresh save (3 stones).
	lobby.call("_open_skill_tree")
	await get_tree().process_frame
	await get_tree().process_frame
	var ok1: bool = _capture(OUT_SKILL + "/starting_stones_skill_tree.png")
	# 3. Unlock 1-D through the lobby button (1 stone spent).
	lobby.call("_on_skill_node_chosen", {"id": "fire-1", "name": "불씨\n정령"})
	lobby.call("_on_skill_unlock_pressed")
	await get_tree().process_frame
	await get_tree().process_frame
	print("[state] after lobby unlock: 1-D=%s stones=%d" % [str(_gs.is_tower_unlocked("1-D")), _gs.evolution_stones])
	var ok2: bool = _capture(OUT_SKILL + "/starting_stones_unlocked.png")
	lobby.queue_free()
	await get_tree().process_frame

	# 4. Battle: the build list must show the unlocked 1-D.
	var battle_packed: PackedScene = load("res://scenes/main.tscn")
	if battle_packed == null:
		print("STARTING_STONES_SHOT_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var battle: Battle = battle_packed.instantiate()
	add_child(battle)
	for i in range(5):
		await get_tree().process_frame
	var ids: Array = []
	for e in battle._build_list:
		ids.append(str(e.get("tower_id", "")))
	print("[state] build list=%s closed=%s" % [str(ids), str(battle._build_closed)])
	if ids != ["1-D"]:
		print("STARTING_STONES_SHOT_FAIL: build list is not [1-D] (got %s)" % str(ids))
		_restore()
		get_tree().quit(1)
		return
	var ok3: bool = _capture(OUT_BUILD + "/starting_stones_build_list.png")
	# 5. Place 1-D and start wave 1 — Stage 1 must start.
	if battle.placing_def.is_empty() or battle._build_selected_id != "1-D":
		battle._on_build_card_pressed("1-D")
	for y in range(battle.rows):
		for x in range(battle.cols):
			var cell: Vector2i = Vector2i(x, y)
			if battle.is_slot_cell(cell) and not battle.field.has(cell):
				battle._place_tower_at(cell)
				break
		if battle.field.size() > 0:
			break
	for i in range(3):
		await get_tree().process_frame
	battle.start_wave(0)
	for i in range(10):
		await get_tree().process_frame
	print("[state] after start: phase=%s wave=%d field=%d" % [battle.phase, battle.wave_index, battle.field.size()])
	var ok4: bool = _capture(OUT_BUILD + "/starting_stones_wave1.png")
	_restore()
	if ok1 and ok2 and ok3 and ok4 and battle.phase == "fighting":
		print("STARTING_STONES_SHOT_OK")
		get_tree().quit(0)
	else:
		print("STARTING_STONES_SHOT_FAIL: captures ok=%s/%s/%s/%s phase=%s" % [str(ok1), str(ok2), str(ok3), str(ok4), battle.phase])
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
	print("[capture] %s %dx%d" % [path, img.get_width(), img.get_height()])
	var err: int = img.save_png(path)
	return err == OK


func _restore() -> void:
	if _snap.is_empty() or _gs == null:
		return
	_gs.skill_unlocked = (_snap["unlocked"] as Dictionary).duplicate()
	_gs.skill_upgrades = (_snap["upgrades"] as Dictionary).duplicate(true)
	_gs.evolution_stones = int(_snap["stones"])
	_gs.gold = int(_snap["gold"])
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.selected_stage = str(_snap["selected"])
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)
