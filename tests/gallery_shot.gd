extends Node
## Real-render gallery screenshots (2026-11-26, tower gallery redesign).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/gallery_shot.tscn
## (see tools/gallery_shot.sh — same pattern as tests/lobby_shot.gd.)
## Captures frames into ~/workspace/gallery-verification/:
##   gallery_shot.png      13 unlocked (tiers 1/2/3/4/5/6 + H-1) +
##                         26 locked (silhouette + chains + padlock)
##   gallery_shot_all.png  all 39 unlocked (tier splendor, all rows)
##   gallery_shot_all_scrolled.png  all 39, scrolled to tiers 3-5
## Prints GALLERY_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/gallery-verification"

## Same 13-tower mix as tests/gallery_timing.gd / lobby_probe.gd.
const MIX_OBTAINED := {
	"1-A": true, "1-B": true, "1-C": true, "1-D": true,
	"1-E": true, "1-F": true, "2-B": true, "2-C": true,
	"3-A": true, "4-A": true, "5-A": true, "6-A": true,
	"H-1": true,
}

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("GALLERY_SHOT_FAIL: GameState autoload missing")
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

	# Shot 1: the 13-tower mix (illustrated unlocked cards AND
	# locked silhouette + chain + padlock cards in one grid).
	_gs.obtained_towers = MIX_OBTAINED.duplicate()
	var lobby: Control = await _instantiate_lobby()
	if lobby == null:
		_restore()
		get_tree().quit(1)
		return
	lobby.call("_open_gallery")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] gallery real-render draw calls in frame (mix): %d" % draws)
	var ok1: bool = _capture(OUT_DIR + "/gallery_shot.png")

	# Shot 2: all 39 unlocked. Cards bake their art at build time,
	# so this needs a FRESH lobby — re-opening the same one would
	# only refresh the count label, not the card art. (Collect the
	# ids BEFORE freeing the first lobby.)
	var all_ids: Array = lobby.call("_gallery_tower_ids")
	lobby.queue_free()
	await get_tree().process_frame
	_gs.obtained_towers = {}
	for tid in all_ids:
		_gs.obtained_towers[str(tid)] = true
	var lobby2: Control = await _instantiate_lobby()
	if lobby2 == null:
		_restore()
		get_tree().quit(1)
		return
	lobby2.call("_open_gallery")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var draws2: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] gallery real-render draw calls in frame (all 39): %d" % draws2)
	var ok2: bool = _capture(OUT_DIR + "/gallery_shot_all.png")

	# Shot 3: same all-39 lobby, scrolled down so tiers 4-6 show
	# (the top of the grid only reaches tier 2 — tier splendor
	# needs a tier 4/5 card next to a tier 2 one; 480 only reached
	# tier 3, so scroll deeper).
	var scroll: ScrollContainer = lobby2.get("_gallery_grid").get_parent() as ScrollContainer
	if scroll != null:
		scroll.scroll_vertical = 850
		await get_tree().process_frame
		await get_tree().process_frame
	var draws3: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] gallery real-render draw calls in frame (all 39, scrolled): %d" % draws3)
	var ok3: bool = _capture(OUT_DIR + "/gallery_shot_all_scrolled.png")

	_restore()
	if ok1 and ok2 and ok3:
		print("GALLERY_SHOT_OK")
		get_tree().quit(0)
	else:
		print("GALLERY_SHOT_FAIL: shot1=%s shot2=%s shot3=%s" % [str(ok1), str(ok2), str(ok3)])
		get_tree().quit(1)


func _instantiate_lobby() -> Control:
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("GALLERY_SHOT_FAIL: lobby scene failed to load")
		return null
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	return lobby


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
