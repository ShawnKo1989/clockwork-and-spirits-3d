extends Node
## Real-render skill tree screenshots (2026-12-02, worker A).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/skill_tree_shot.tscn
## Captures into ~/workspace/skill-tree-verification/:
##   skill_tree_fresh.png   overlay open, fresh state (blind: all
##                          34 nodes visible, locked ones dimmed)
##   skill_tree_unlocked.png  1-D unlocked + power Lv1 bought
##   skill_tree_revealed.png  1-D completed -> fire-2 unblinded
##   (no scrolling anymore — the compact tree fits one screen)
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
	_gs.evolution_stones = 2
	_gs.gold = 2500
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
	var view: Control = lobby.get("_skill_view")
	print("[fit] view size=%s scale=%.2f" % [str(view.size), float(view.get("_scale"))])
	var ok1: bool = _capture(OUT_DIR + "/skill_tree_fresh.png")

	# Select 1-D, unlock it, buy power Lv1 — states must update.
	lobby.call("_on_skill_node_chosen", {"id": "fire-1", "name": "불씨\n정령"})
	lobby.call("_on_skill_unlock_pressed")
	lobby.call("_on_skill_upgrade_pressed", "power")
	await get_tree().process_frame
	await get_tree().process_frame
	var ok2: bool = _capture(OUT_DIR + "/skill_tree_unlocked.png")

	# Complete 1-D (remaining 8 upgrades = 4068 gold at the
	# 2026-12-03 prices) -> fire-2 is unblinded.
	_gs.gold = 5000
	for track in SkillTreeData.TRACKS:
		while _gs.skill_upgrade_level("1-D", str(track)) < SkillTreeData.UPGRADE_MAX_LEVEL:
			_gs.upgrade_track("1-D", str(track))
	lobby.call("_refresh_skill_panel")
	await get_tree().process_frame
	await get_tree().process_frame
	var btns: Dictionary = view.get("_node_buttons")
	var fire2: Button = btns.get("fire-2", null) as Button
	print("[state] 1-D completed=%s fire-2 visible=%s gold=%d stones=%d" % [
		str(_gs.is_node_completed("1-D")), str(fire2.visible if fire2 != null else false), _gs.gold, _gs.evolution_stones,
	])
	var ok3: bool = _capture(OUT_DIR + "/skill_tree_revealed.png")

	# Full tree: complete every node (prereq order, repeat until
	# no progress) — the densest state, all 34 nodes + 26 boxes.
	# (Full-tree cost is ~241,040 gold with the 2026-12-03 prices
	# + capacity caps, so the fixture needs 300,000.)
	_gs.gold = 300000
	_gs.evolution_stones = 100
	for _pass in range(6):
		var progressed: bool = false
		for lane_id in SkillTreeData.LANE_NODE_TO_TOWER.keys():
			var tid: String = SkillTreeData.tower_id_for_lane_node(str(lane_id))
			if _gs.is_node_completed(tid):
				continue
			if not _gs.is_tower_unlocked(tid):
				if _gs.unlock_tower(tid):
					progressed = true
				else:
					continue
			var bought: bool = true
			for track in SkillTreeData.TRACKS:
				# Capacity stops at its tier cap (T1 3, T2+ 1).
				var track_max: int = SkillTreeData.track_max_level(SkillTreeData.tier_for(tid), str(track))
				while _gs.skill_upgrade_level(tid, str(track)) < track_max:
					if not _gs.upgrade_track(tid, str(track)):
						bought = false
						break
				if not bought:
					break
			if bought and _gs.is_node_completed(tid):
				progressed = true
		if not progressed:
			break
	lobby.call("_refresh_skill_panel")
	await get_tree().process_frame
	await get_tree().process_frame
	var done: int = 0
	for lane_id in SkillTreeData.LANE_NODE_TO_TOWER.keys():
		if _gs.is_node_completed(SkillTreeData.tower_id_for_lane_node(str(lane_id))):
			done += 1
	print("[state] full tree completed=%d/34 scale=%.2f" % [done, float(view.get("_scale"))])
	var ok4: bool = _capture(OUT_DIR + "/skill_tree_full.png")
	_restore()
	if ok1 and ok2 and ok3 and ok4:
		print("SKILL_TREE_SHOT_OK")
		get_tree().quit(0)
	else:
		print("SKILL_TREE_SHOT_FAIL: captures ok=%s/%s/%s/%s" % [str(ok1), str(ok2), str(ok3), str(ok4)])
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
