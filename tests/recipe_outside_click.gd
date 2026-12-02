extends Node
## Recipe-book outside-click probe (2026-12-02).
## Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/recipe_outside_click.tscn
## Checks:
##   1. outside click closes the book AND does not select the tower
##      under the click point (no leak to the field).
##   2. inside click does NOT close the book.
##   3. Esc closes the book.
##   4. the 닫기 button still closes the book.
## Prints RECIPE_CLICK_OK / RECIPE_CLICK_FAIL and quits.
## The GameState save is snapshotted and restored on exit.

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("RECIPE_CLICK_FAIL: GameState autoload missing")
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
	var ok: bool = await _run()
	_restore()
	if ok:
		print("RECIPE_CLICK_OK")
		get_tree().quit(0)
	else:
		print("RECIPE_CLICK_FAIL")
		get_tree().quit(1)


func _run() -> bool:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("RECIPE_CLICK_FAIL: main scene failed to load")
		return false
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var b: Battle = _battle
	b.debug_simulate()
	b._bench_add(b.data.tower("1-B"), 0)
	b._refresh_bench()
	# Place a tower on the cell under screen point (60, 300), so an
	# outside click that leaked to the field would SELECT it.
	var ground: Vector3 = b._ray_to_ground(Vector2(60, 300))
	if ground == Vector3.INF:
		print("RECIPE_CLICK_FAIL: ray missed the ground at (60,300)")
		return false
	var cell: Vector2i = b.world_to_cell(ground)
	print("[probe] click cell=%s (ground %s)" % [str(cell), str(ground)])
	if not b.is_slot_cell(cell):
		# Pick the slot cell nearest the click point (the point may
		# be off the path grid in this camera framing).
		var best_d: float = 1e9
		for sx in range(-14, 15):
			for sz in range(-12, 13):
				var c2 := Vector2i(sx, sz)
				if not b.is_slot_cell(c2):
					continue
				var d: float = b.cell_to_world(c2).distance_to(ground)
				if d < best_d:
					best_d = d
					cell = c2
		print("[probe] nearest slot cell %s (dist %.2f)" % [str(cell), best_d])
	b.call("_hotkey_place", 0)
	if not b._place_tower_at(cell):
		print("RECIPE_CLICK_FAIL: could not place the probe tower")
		return false
	var field_n: int = b.field.size()
	var bench_n: int = b.bench.size()
	print("[probe] field=%d bench=%d" % [field_n, bench_n])

	# 1. Open the book, click OUTSIDE it — on the placed tower's
	# screen position if that is outside the panel (a leaked click
	# would SELECT that tower), else the field point (60,300).
	b._open_battle_recipe_book()
	await get_tree().process_frame
	await get_tree().process_frame
	if not _book_open(b):
		print("RECIPE_CLICK_FAIL: book did not open")
		return false
	var panel_rect: Rect2 = _panel_rect(b)
	var tower_sp: Vector2 = b.camera.unproject_position(b.cell_to_world(cell) + Vector3(0, 0.5, 0))
	var click_pos: Vector2 = Vector2(60, 300)
	if not panel_rect.has_point(tower_sp):
		click_pos = tower_sp
		print("[probe] outside click on the tower at %s (panel %s)" % [str(click_pos), str(panel_rect)])
	else:
		print("[probe] tower screen pos %s is inside the panel %s, using (60,300)" % [str(tower_sp), str(panel_rect)])
	_click(click_pos)
	await get_tree().process_frame
	await get_tree().process_frame
	if _book_open(b):
		print("RECIPE_CLICK_FAIL: outside click did not close the book")
		return false
	if b.selected_tower != null:
		print("RECIPE_CLICK_FAIL: outside click leaked — tower selected: %s" % str(b.selected_tower.def.get("name", "?")))
		return false
	if b.field.size() != field_n or b.bench.size() != bench_n:
		print("RECIPE_CLICK_FAIL: outside click changed field/bench (%d/%d -> %d/%d)" % [field_n, bench_n, b.field.size(), b.bench.size()])
		return false
	print("[probe] outside click: closed, no leak")

	# 2. Reopen, click INSIDE the panel (center) — must stay open.
	b._open_battle_recipe_book()
	await get_tree().process_frame
	await get_tree().process_frame
	_click(Vector2(640, 360))
	await get_tree().process_frame
	await get_tree().process_frame
	if not _book_open(b):
		print("RECIPE_CLICK_FAIL: inside click closed the book")
		return false
	print("[probe] inside click: still open")

	# 3. Esc closes it.
	_key(Key.KEY_ESCAPE)
	await get_tree().process_frame
	await get_tree().process_frame
	if _book_open(b):
		print("RECIPE_CLICK_FAIL: Esc did not close the book")
		return false
	print("[probe] Esc: closed")

	# 4. Reopen, 닫기 button closes it.
	b._open_battle_recipe_book()
	await get_tree().process_frame
	await get_tree().process_frame
	var close_btn: Button = _find_close_button(b)
	if close_btn == null:
		print("RECIPE_CLICK_FAIL: 닫기 button not found")
		return false
	close_btn.pressed.emit()
	await get_tree().process_frame
	if _book_open(b):
		print("RECIPE_CLICK_FAIL: 닫기 button did not close the book")
		return false
	print("[probe] 닫기 button: closed")
	# Capture the open book for the visual check.
	b._open_battle_recipe_book()
	await get_tree().process_frame
	await get_tree().process_frame
	var tex: Texture2D = get_viewport().get_texture()
	var img: Image = tex.get_image()
	var err: int = img.save_png("/home/hatch/workspace/hud-frame/recipe_book.png")
	print("[probe] recipe_book.png err=%d" % err)
	b._close_battle_recipe_book()
	_battle.queue_free()
	_battle = null
	await get_tree().process_frame
	await get_tree().process_frame
	return true


func _book_open(b: Battle) -> bool:
	var p: Control = b.get("_recipe_panel") as Control
	var d: Control = b.get("_recipe_dim") as Control
	return p != null and p.visible and (d == null or d.visible)


## Global rect of the centered recipe panel (the child PanelContainer
## of the full-rect root). Clicks inside it must NOT close the book.
func _panel_rect(b: Battle) -> Rect2:
	var root: Control = b.get("_recipe_panel") as Control
	if root == null or root.get_child_count() == 0:
		return Rect2()
	var panel: Control = root.get_child(0) as Control
	if panel == null:
		return Rect2()
	return panel.get_global_rect()


func _click(pos: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	Input.parse_input_event(press)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	Input.parse_input_event(release)


func _key(code: Key) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	Input.parse_input_event(k)
	var k2 := InputEventKey.new()
	k2.keycode = code
	k2.pressed = false
	Input.parse_input_event(k2)


func _find_close_button(b: Battle) -> Button:
	var root: Control = b.get("_recipe_panel") as Control
	if root == null:
		return null
	for node in root.get_children():
		for child in node.get_children():
			for grand in child.get_children():
				if grand is Button and (grand as Button).text == "닫기":
					return grand as Button
	return null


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
