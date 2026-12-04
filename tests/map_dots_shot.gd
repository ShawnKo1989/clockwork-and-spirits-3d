extends Node
## Map-dot 4:3 render (Ch.90): capture the lobby after resizing the
## window to 1024x768 (4:3, iPad-like aspect) so the dotted route can
## be seen passing through the island centers at a non-16:9 aspect.
## Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1100x850x24" ~/godot/godot --path . \
##     --resolution 1280x720 res://tests/map_dots_shot.tscn
## Output: ~/workspace/map-dots-verification/lobby_4x3.png
## Prints MAP_DOTS_SHOT_OK on success.

const OUT_DIR := "/home/hatch/workspace/map-dots-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("MAP_DOTS_SHOT_FAIL: GameState autoload missing")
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
		print("MAP_DOTS_SHOT_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	for i in range(4):
		await get_tree().process_frame
	# Resize to 4:3 (iPad-like aspect) and let layout + re-bake settle.
	DisplayServer.window_set_size(Vector2i(1024, 768))
	get_window().size = Vector2i(1024, 768)
	for i in range(8):
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	await get_tree().process_frame
	await get_tree().process_frame
	var ok: bool = _capture(OUT_DIR + "/lobby_4x3.png")
	_restore()
	if ok:
		print("MAP_DOTS_SHOT_OK")
		get_tree().quit(0)
	else:
		print("MAP_DOTS_SHOT_FAIL")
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
	if _gs != null:
		_gs.cleared_stages = _snap.get("cleared", [])
		_gs.checkpoint = _snap.get("checkpoint", {})
		_gs.discovered_recipes = _snap.get("recipes", [])
		_gs.obtained_towers = _snap.get("obtained", [])
		_gs.selected_stage = _snap.get("selected", "stage-1")
