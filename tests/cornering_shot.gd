extends Node
## Cornering render shots (2026-12-03, Ch.78).
## Real-game renders (not composites) of the Stage-1 first bend:
##  (1) wide bend shot (same framing as fluid_bend.png);
##  (2) tight shot centred on the bend point itself.
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   CORNER_TAG=before xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/cornering_shot.tscn
## Captures into ~/workspace/cornering-verification/:
##   corner_bend_<tag>.png, corner_tight_<tag>.png
## Prints CORNERING_SHOT_OK on success. No towers (mobs walk
## unimpeded). The GameState save is snapshotted and restored.

const OUT_DIR := "/home/hatch/workspace/cornering-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _busy: bool = false
var _tag: String = "before"


func _capture(path: String) -> bool:
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		return false
	var err: Error = img.save_png(path)
	print("[shot] %s -> %s" % [path, "OK" if err == OK else "ERR %d" % err])
	return err == OK


func _fit_camera(b: Battle, target: Vector3, ortho: float) -> void:
	b.cam_target = target
	b.ortho_size = ortho
	b._update_camera()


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
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if _gs == null:
		print("CORNERING_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_tag = OS.get_environment("CORNER_TAG") if not OS.get_environment("CORNER_TAG").is_empty() else "before"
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
	var unlocked: Dictionary = {}
	for pid in ["P-SPAWN-WINGED", "P-SPAWN-MUSHROOM", "P-SPAWN-BOAR", "P-SPAWN-RABBIT"]:
		unlocked[pid] = true
	_gs.skill_unlocked = unlocked
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 500
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.save_game()
	_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(_battle)
	_step = 0


func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			_battle.start_wave(0)
			Engine.time_scale = 2.0
			_step = 2
		2:
			# First bend at t~20s (first mobs rounding bend 1).
			if _busy or _battle == null:
				pass
			elif _battle.spawn_timer >= 20.0:
				_busy = true
				_fit_camera(_battle, Vector3(-20, 0, -6), 16.0)
				if await _capture(OUT_DIR + "/corner_bend_" + _tag + ".png"):
					_step = 3
				else:
					_finish(false)
				_busy = false
		3:
			if _busy or _battle == null:
				pass
			elif _battle.spawn_timer >= 20.5:
				_busy = true
				_fit_camera(_battle, Vector3(-25, 0, -6), 10.0)
				if await _capture(OUT_DIR + "/corner_tight_" + _tag + ".png"):
					_finish(true)
				else:
					_finish(false)
				_busy = false
			elif _frames > 60 * 120:
				_finish(false)
		_:
			pass
	_frames += 1


func _finish(ok: bool) -> void:
	Engine.time_scale = 1.0
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_restore()
	if ok:
		print("CORNERING_SHOT_OK")
		get_tree().quit(0)
	else:
		print("CORNERING_SHOT_FAIL")
		get_tree().quit(1)
