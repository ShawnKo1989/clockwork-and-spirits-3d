extends Node
## Map-dot alignment probe (Ch.90): the yellow dotted route behind the
## stage islands must pass through the island art centers in map-area
## coords on EVERY screen size. The old fixed 920x610 bake stretched
## (STRETCH_SCALE) over the map area drifted off the islands whenever
## the window was not 1280x720; the fix re-bakes at the map area's
## real size on every resize. Run at two resolutions, e.g.:
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot --path . \
##     --resolution 1280x720 res://tests/map_dots_verify.tscn
##   xvfb-run -a -s "-screen 0 1600x900x24" ~/godot/godot --path . \
##     --resolution 1600x900 res://tests/map_dots_verify.tscn
## Prints MAP_DOTS_OK on success, MAP_DOTS_FAIL otherwise.

var _gs: Node = null
var _snap: Dictionary = {}
var _failures: Array = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _restore() -> void:
	if _gs != null:
		_gs.cleared_stages = _snap.get("cleared", [])
		_gs.checkpoint = _snap.get("checkpoint", {})
		_gs.discovered_recipes = _snap.get("recipes", [])
		_gs.obtained_towers = _snap.get("obtained", [])
		_gs.selected_stage = _snap.get("selected", "stage-1")


func _is_core(px: Color) -> bool:
	# Baked dot core (0.98, 0.83, 0.45, 1.0), RGBA8-quantized.
	return px.a > 0.9 and px.r > 0.9 and px.g > 0.75 and px.b > 0.35 and px.b < 0.55


func _gold_near(img: Image, c: Vector2, radius: float) -> bool:
	var r_i: int = int(ceil(radius))
	for y in range(maxi(0, int(c.y) - r_i), mini(img.get_height() - 1, int(c.y) + r_i) + 1):
		for x in range(maxi(0, int(c.x) - r_i), mini(img.get_width() - 1, int(c.x) + r_i) + 1):
			if Vector2(x - c.x, y - c.y).length() <= radius and _is_core(img.get_pixel(x, y)):
				return true
	return false


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("MAP_DOTS_FAIL: GameState autoload missing")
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
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("MAP_DOTS_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	var vp: Vector2 = get_viewport().get_visible_rect().size
	print("[measure] viewport=%s" % str(vp))
	var map_path: TextureRect = lobby.get("_map_path")
	_check(map_path != null, "map path node exists")
	if map_path == null:
		_restore()
		get_tree().quit(1)
		return
	_measure(map_path, lobby, "initial")
	# Resize the window in-process (Xvfb real window) to a DIFFERENT
	# ASPECT RATIO (4:3): with stretch canvas_items + expand, the
	# viewport grows in canvas coords (1280x720 -> 1280x960), the
	# map area grows taller, the MapPath must re-bake, and the dots
	# must STAY on the (fixed) island centers. This is the core of
	# the Ch.90 fix — a same-aspect resize only scales uniformly
	# and cannot misalign anything.
	var win: Window = get_window()
	print("[measure] before resize: win.size=%s display=%s mode=%d" % [str(win.size), str(DisplayServer.window_get_size()), win.mode])
	DisplayServer.window_set_size(Vector2i(1024, 768))
	win.size = Vector2i(1024, 768)
	for i in range(8):
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	await get_tree().process_frame
	print("[measure] after resize: win.size=%s display=%s mode=%d" % [str(win.size), str(DisplayServer.window_get_size()), win.mode])
	print("[measure] viewport after resize=%s" % str(get_viewport().get_visible_rect().size))
	_measure(map_path, lobby, "resized-1024x768-4x3")

	_restore()
	if _failures.is_empty():
		print("MAP_DOTS_OK")
		get_tree().quit(0)
	else:
		print("MAP_DOTS_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _measure(map_path: TextureRect, lobby: Control, tag: String) -> void:
	print("[measure] %s: map_path rect=%s size=%s" % [tag, str(map_path.get_global_rect()), str(map_path.size)])
	var tex: Texture2D = map_path.texture
	_check(tex != null, "%s: map path has a baked texture" % tag)
	if tex == null:
		return
	var img: Image = tex.get_image()
	print("[measure] %s: baked texture size=%s" % [tag, str(Vector2i(img.get_width(), img.get_height()))])
	# The bake must be at the control's real size (1:1, no stretch).
	_check(img.get_width() == int(round(map_path.size.x)) and img.get_height() == int(round(map_path.size.y)),
		"%s: baked texture size == map area size (no stretch)" % tag)

	# Island centers in map-area coords = ISLAND_POS + center offset.
	var island_pos: Dictionary = lobby.get("ISLAND_POS")
	var center_off: Vector2 = lobby.get("ISLAND_CENTER_OFFSET")
	var centers: Array = []
	for s in lobby.get("data").stages:
		var sid: String = str(s.get("id", ""))
		centers.append(Vector2(island_pos.get(sid, Vector2.ZERO)) + center_off)
	_check(centers.size() == 10, "%s: 10 island centers" % tag)
	for i in range(centers.size()):
		var c: Vector2 = centers[i]
		var px: Color = img.get_pixel(int(c.x), int(c.y))
		_check(_is_core(px), "%s: stage-%d center %s is a gold dot core (got %s)" % [tag, i + 1, str(c), str(px)])
	# Segment midpoints: a dot must be within 8px (dots every 15px).
	for i in range(centers.size() - 1):
		var mid: Vector2 = (centers[i] + centers[i + 1]) * 0.5
		_check(_gold_near(img, mid, 8.0), "%s: segment %d-%d midpoint %s has gold nearby" % [tag, i + 1, i + 2, str(mid)])
	# Off-path control point: far from every segment, must be empty.
	var off := Vector2(880, 550)
	var off_px: Color = img.get_pixel(int(off.x), int(off.y))
	_check(off_px.a < 0.05, "%s: off-path point %s is empty (alpha %s)" % [tag, str(off), str(off_px.a)])
	# Old-behavior reference: where the fixed 920x610 bake stretched
	# to this map area would have put the stage-10 dot.
	var old_scale := Vector2(map_path.size.x / 920.0, map_path.size.y / 610.0)
	var old_s10: Vector2 = Vector2(centers[9].x * old_scale.x, centers[9].y * old_scale.y)
	print("[measure] %s: old stretched stage-10 dot would be at %s vs island %s (drift %s)" % [tag, str(old_s10), str(centers[9]), str(old_s10 - centers[9])])
