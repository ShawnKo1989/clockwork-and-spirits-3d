extends Node
## Real-render lobby screenshot (2026-11-26, world-map redesign).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/lobby_shot.tscn
## (see tools/lobby_shot.sh — same pattern as the Stage 1 sprite
## verification, which captured the battle viewport this way.)
## Captures frames into ~/workspace/lobby-verification/:
##   lobby_shot.png          fresh save, stage 1 selected
##   lobby_shot_cleared.png  stages 1-2 cleared, stage 3 selected
##     (shows 클리어 banners + selection glow + a locked node)
##   lobby_shot_stage10.png  stage 10 selected (dark concept art +
##     chip readability)
##   lobby_shot_stage6.png   stage 6 selected (final lobby change
##     2026-11-26: the longest gimmick line, "봉인된 슬롯 16개
##     (마력석 30에 해제)", proves the centered chip fits)
## Prints LOBBY_SHOT_OK on success. The GameState save is snapshotted
## and restored on exit.

const OUT_DIR := "/home/hatch/workspace/lobby-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("LOBBY_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"recipes": _gs.discovered_recipes.duplicate(),
		"obtained": _gs.obtained_towers.duplicate(),
		"selected": _gs.selected_stage,
		"beads": _gs.beads_now(),
		"bead_at": _gs.bead_updated_at,
	}
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.beads = 5
	_gs.bead_updated_at = 0
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("LOBBY_SHOT_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] lobby real-render draw calls in frame: %d" % draws)
	var ok1: bool = _capture(OUT_DIR + "/lobby_shot.png")

	# Second shot: cleared banners + a later selection.
	_gs.cleared_stages = ["stage-1", "stage-2"]
	_gs.selected_stage = "stage-3"
	if lobby.has_method("_refresh_stage_rows"):
		lobby.call("_refresh_stage_rows")
	if lobby.has_method("_select_stage"):
		lobby.call("_select_stage", "stage-3")
	# The preview crossfades on select (polish round 2026-11-26,
	# ~0.31s): wait it out or the shot catches the panel mid-fade.
	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame
	await get_tree().process_frame
	var draws2: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] lobby real-render draw calls, cleared-state frame: %d" % draws2)
	var ok2: bool = _capture(OUT_DIR + "/lobby_shot_cleared.png")

	# Third shot: stage 10 selected (dark concept art + chip readability).
	_gs.cleared_stages = ["stage-1", "stage-2", "stage-3", "stage-4", "stage-5", "stage-6", "stage-7", "stage-8", "stage-9"]
	_gs.selected_stage = "stage-10"
	if lobby.has_method("_refresh_stage_rows"):
		lobby.call("_refresh_stage_rows")
	if lobby.has_method("_select_stage"):
		lobby.call("_select_stage", "stage-10")
	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame
	await get_tree().process_frame
	var ok3: bool = _capture(OUT_DIR + "/lobby_shot_stage10.png")

	# Fourth shot: stage 6 selected (longest gimmick line — the
	# centered chip's wrap/fit proof for the final lobby change).
	_gs.cleared_stages = ["stage-1", "stage-2", "stage-3", "stage-4", "stage-5"]
	_gs.selected_stage = "stage-6"
	if lobby.has_method("_refresh_stage_rows"):
		lobby.call("_refresh_stage_rows")
	if lobby.has_method("_select_stage"):
		lobby.call("_select_stage", "stage-6")
	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame
	await get_tree().process_frame
	var ok4: bool = _capture(OUT_DIR + "/lobby_shot_stage6.png")

	_restore()
	if ok1 and ok2 and ok3 and ok4:
		print("LOBBY_SHOT_OK")
		get_tree().quit(0)
	else:
		print("LOBBY_SHOT_FAIL: shot1=%s shot2=%s shot3=%s shot4=%s" % [str(ok1), str(ok2), str(ok3), str(ok4)])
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
	_gs.beads = int(_snap["beads"])
	_gs.bead_updated_at = int(_snap["bead_at"])
	_gs.start_with_carryover = false
	_gs.save_game()
