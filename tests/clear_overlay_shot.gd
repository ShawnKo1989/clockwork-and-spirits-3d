extends Node
## Real-render stage-clear overlay screenshot (2026-11-26, celebration).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/clear_overlay_shot.tscn
## Captures into ~/workspace/battle-verification/:
##   clear_overlay.png       stage-1 clear: "축하합니다!" + summary
##   clear_overlay_s10.png   stage-10 clear: "모든 스테이지 클리어!"
## Prints CLEAR_OVERLAY_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/battle-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("CLEAR_OVERLAY_SHOT_FAIL: GameState autoload missing")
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
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.beads = 5
	_gs.bead_updated_at = 0
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("CLEAR_OVERLAY_SHOT_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var battle: Battle = packed.instantiate()
	add_child(battle)
	await get_tree().process_frame
	await get_tree().process_frame
	# Force a stage-1 clear through the real code path.
	battle.wave_index = int(battle.stage.get("totalWaves", 10))
	battle.phase = "fighting"
	battle._wave_cleared()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] clear overlay frame: %d" % draws)
	print("[overlay] celebration='%s' title='%s' text='%s'" % [
		battle._overlay_celebration.text, battle._overlay_title.text, battle._overlay_text.text])
	var ok1: bool = _capture(OUT_DIR + "/clear_overlay.png")

	# Stage 10: the grander message.
	battle.stage["id"] = "stage-10"
	battle._show_overlay(true, "스테이지 클리어!", "10웨이브를 모두 막아냈습니다. 보너스 +34 마력석")
	await get_tree().process_frame
	await get_tree().process_frame
	print("[overlay] stage-10 celebration='%s'" % battle._overlay_celebration.text)
	var ok2: bool = _capture(OUT_DIR + "/clear_overlay_s10.png")

	_restore()
	if ok1 and ok2:
		print("CLEAR_OVERLAY_SHOT_OK")
		get_tree().quit(0)
	else:
		print("CLEAR_OVERLAY_SHOT_FAIL: shot1=%s shot2=%s" % [str(ok1), str(ok2)])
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
