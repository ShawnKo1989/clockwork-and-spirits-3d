extends Node
## Locked-launch render check (bug fix 2026-11-26, preview change
## 2026-12-03): with a LOCKED stage clicked, its preview SHOWS
## (dimmed art, "잠김") while the launch control (plaque + gears +
## 출전) hides and the locked message shows centered in its slot;
## an unlocked select restores the button. Run under Xvfb + Mesa,
## NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/lobby_locked_shot.tscn
## Captures frames into ~/workspace/lobby-verification/:
##   lobby_shot_locked.png    stage-2 clicked (locked): dimmed stage-2
##                            preview + locked message in place of the button
##   lobby_shot_unlocked.png  stage-1 selected: launch button normal
## Prints LOBBY_LOCKED_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit (same pattern as lobby_shot.gd).

const OUT_DIR := "/home/hatch/workspace/lobby-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("LOBBY_LOCKED_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"recipes": _gs.discovered_recipes.duplicate(),
		"obtained": _gs.obtained_towers.duplicate(),
		"selected": _gs.selected_stage,
	}
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("LOBBY_LOCKED_SHOT_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	# Locked click: stage-2 is SELECTED — its (dimmed) preview
	# shows in the panel — but the launch area swaps to the locked
	# message in the button's slot. Wait out the ~0.31s preview
	# crossfade before capturing so the stage-2 art is in place.
	lobby.call("_select_stage", "stage-2")
	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] locked-state frame: %d" % draws)
	var ok1: bool = _capture(OUT_DIR + "/lobby_shot_locked.png")

	# Unlocked select restores the button (crossfade ~0.31s).
	lobby.call("_select_stage", "stage-1")
	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame
	await get_tree().process_frame
	var ok2: bool = _capture(OUT_DIR + "/lobby_shot_unlocked.png")

	_restore()
	if ok1 and ok2:
		print("LOBBY_LOCKED_SHOT_OK")
		get_tree().quit(0)
	else:
		print("LOBBY_LOCKED_SHOT_FAIL: locked=%s unlocked=%s" % [str(ok1), str(ok2)])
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
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
	_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
	_gs.selected_stage = str(_snap["selected"])
	_gs.start_with_carryover = false
	_gs.save_game()
