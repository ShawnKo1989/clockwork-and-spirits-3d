extends Node
## Real-render skill tree screenshots (2026-12-02, worker A).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/skill_tree_shot.tscn
## Captures into ~/workspace/skill-tree-verification/:
##   skill_tree_open.png      overlay open, left (magic) lanes
##   skill_tree_center.png    scrolled to the center (유저 + hubs)
##   skill_tree_unlocked.png  1-D unlocked + power Lv1 bought
## Prints SKILL_TREE_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/skill-tree-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("SKILL_TREE_SHOT_FAIL: GameState autoload missing")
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
	}
	_gs.skill_unlocked = {}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 500
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("SKILL_TREE_SHOT_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	lobby.call("_open_skill_tree")
	await get_tree().process_frame
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] skill tree open draw calls in frame: %d" % draws)
	var ok1: bool = _capture(OUT_DIR + "/skill_tree_open.png")

	# Scroll to the center of the 3400-wide tree (유저 + hubs).
	var view: Control = lobby.get("_skill_view")
	var scroll: ScrollContainer = null
	if view != null and view.get_parent() is ScrollContainer:
		scroll = view.get_parent() as ScrollContainer
		scroll.scroll_horizontal = 1100
	await get_tree().process_frame
	await get_tree().process_frame
	var ok2: bool = _capture(OUT_DIR + "/skill_tree_center.png")

	# Select 1-D, unlock it, buy power Lv1 — states must update.
	lobby.call("_on_skill_node_chosen", {"id": "fire-1", "name": "불씨\n정령"})
	lobby.call("_on_skill_unlock_pressed")
	lobby.call("_on_skill_upgrade_pressed", "power")
	if scroll != null:
		scroll.scroll_horizontal = 0
	await get_tree().process_frame
	await get_tree().process_frame
	var ok3: bool = _capture(OUT_DIR + "/skill_tree_unlocked.png")
	print("[state] 1-D unlocked=%s power=%d gold=%d stones=%d" % [
		str(_gs.is_tower_unlocked("1-D")), _gs.skill_upgrade_level("1-D", "power"), _gs.gold, _gs.evolution_stones,
	])
	_restore()
	if ok1 and ok2 and ok3:
		print("SKILL_TREE_SHOT_OK")
		get_tree().quit(0)
	else:
		print("SKILL_TREE_SHOT_FAIL: captures ok=%s/%s/%s" % [str(ok1), str(ok2), str(ok3)])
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
