extends Node
## Headless REAL-CLICK test for the lobby top-right icon buttons
## (bug 1, 2026-11-26): the recipe book (조합식) and tower gallery
## (타워 도감) buttons did nothing when the ICON was pressed in the
## shipped web build, while the TEXT LABEL underneath opened them.
## The fix (see Lobby._make_icon_button) makes the whole column —
## icon AND label — one invisible Button. This test pushes REAL
## InputEventMouseButton press+release at BOTH the icon center and
## the label center of all three buttons (광고 / 조합식 / 타워 도감)
## via Viewport.push_input and asserts the corresponding overlay opens.
## NOTE: push_input defaults to GLOBAL (screen) coordinates, which
## the headless dummy display server does not map onto the canvas at
## all (mouse stays at 0,0, nothing fires) — the events must be
## pushed with local_coords=true, i.e. canvas coordinates, which is
## what the viewport's own gui rects are measured in.
## Run: ~/godot/godot --headless --path <project> res://tests/lobby_click_test.tscn
## If a click fails, it bisects: it prints
## Viewport.gui_get_hovered_control() at the point and EVERY Control
## whose global rect contains the point (topmost last), so the
## control that eats the click is identified.
## Prints LOBBY_CLICK_OK on success, LOBBY_CLICK_FAIL otherwise.
## The GameState save is snapshotted at start and restored on exit.

var _failures: Array = []
var _gs: Node = null
var _lobby: Control = null
var _snap: Dictionary = {}


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	if _lobby != null and is_instance_valid(_lobby):
		_lobby.queue_free()
		_lobby = null
	if _gs != null and not _snap.is_empty():
		_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
		_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
		_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
		_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
		_gs.selected_stage = str(_snap["selected"])
		_gs.beads = int(_snap["beads"])
		_gs.bead_updated_at = int(_snap["bead_at"])
		_gs.start_with_carryover = false
		_gs.save_game()
	if _failures.is_empty():
		print("LOBBY_CLICK_OK")
		get_tree().quit(0)
	else:
		print("LOBBY_CLICK_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		_failures.append("GameState autoload missing")
		_finish()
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

	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		_failures.append("lobby scene fails to load")
		_finish()
		return
	_lobby = packed.instantiate()
	add_child(_lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await _run_click_checks()
	_finish()


func _find_icon_button(tooltip_needle: String) -> Button:
	# Substring match: the ad button's tooltip is the full
	# AdService text ("광고 보고 구슬 +1 (웹 테스트용)"), not "광고".
	var icon_btns: Array = _lobby.get("_icon_buttons")
	for root in icon_btns:
		var b: Button = _find_button_in(root)
		if b != null and str(b.tooltip_text).contains(tooltip_needle):
			return b
	return null


func _find_button_in(node: Node) -> Button:
	for ch in node.get_children():
		if ch is Button:
			return ch as Button
		var found: Button = _find_button_in(ch)
		if found != null:
			return found
	return null


func _find_label_in(node: Node) -> Label:
	for ch in node.get_children():
		if ch is Label:
			return ch as Label
		var found: Label = _find_label_in(ch)
		if found != null:
			return found
	return null


## Push a real mouse click (press + release) at `pos` through the
## viewport, exactly as the OS would deliver it. local_coords=true:
## `pos` is in canvas coordinates (the same space the controls'
## get_global_rect() is measured in); the default global-coordinate
## path does not reach the gui at all in headless.
func _click_at(pos: Vector2) -> void:
	var vp: Viewport = get_viewport()
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	vp.push_input(motion, true)
	await get_tree().process_frame
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	vp.push_input(press, true)
	# A real tap holds the press briefly: long enough for the sink
	# tween (0.07s) to apply, so a shrink-away regression would show.
	await get_tree().create_timer(0.12).timeout
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	vp.push_input(release, true)
	await get_tree().process_frame
	await get_tree().process_frame
	# Let the spring-back tween settle before the next tap.
	await get_tree().create_timer(0.3).timeout


## Bisect a dead click: what is hovered at `pos`, and which Controls
## contain it (tree order — the LAST STOP control in this list is
## the topmost candidate eating the click). Only controls actually
## visible in the tree count (a hidden overlay's children report
## visible=true individually).
func _bisect(pos: Vector2, label: String) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	get_viewport().push_input(motion, true)
	await get_tree().process_frame
	var hovered: Control = get_viewport().gui_get_hovered_control()
	print("[bisect %s] hovered at %s: %s" % [label, str(pos), _describe(hovered)])
	var all: Array = []
	_collect(_lobby, all)
	print("[bisect %s] controls containing %s (tree order):" % [label, str(pos)])
	for n in all:
		if n is Control:
			var c: Control = n as Control
			if not c.is_visible_in_tree():
				continue
			if c.get_global_rect().has_point(pos):
				print("    %s filter=%s" % [_describe(c), _filter_name(c.mouse_filter)])


func _describe(c: Control) -> String:
	if c == null:
		return "<none>"
	var extra: String = ""
	if c is Button:
		extra = " text='%s' tooltip='%s'" % [(c as Button).text, (c as Button).tooltip_text]
	return "%s (%s) rect=%s%s" % [c.name, c.get_class(), str(c.get_global_rect()), extra]


func _filter_name(f: Control.MouseFilter) -> String:
	match f:
		Control.MOUSE_FILTER_STOP:
			return "STOP"
		Control.MOUSE_FILTER_PASS:
			return "PASS"
		Control.MOUSE_FILTER_IGNORE:
			return "IGNORE"
	return str(f)


func _collect(node: Node, out: Array) -> void:
	out.append(node)
	for ch in node.get_children():
		_collect(ch, out)


func _overlay_for(tooltip: String) -> Control:
	match tooltip:
		"광고":
			return _lobby.get("_ad_dialog")
		"조합식":
			return _lobby.get("_recipe_overlay")
		"타워 도감":
			return _lobby.get("_gallery_overlay")
		"설정":
			return _lobby.get("_settings_panel")
	return null


func _run_click_checks() -> void:
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	print("[viewport] %s (headless window is square; layout is top-anchored, same as 1280x720)" % str(vp_size))

	# The click target must be the WHOLE column: the Button's rect
	# must equal the root's rect (icon + label), not just the icon.
	var icon_btns: Array = _lobby.get("_icon_buttons")
	_check(icon_btns.size() == 4, "4 top-right icon buttons registered (got %d)" % icon_btns.size())
	for root in icon_btns:
		var b: Button = _find_button_in(root)
		_check(b != null, "icon button has a Button child")
		if b != null:
			var root_rect: Rect2 = (root as Control).get_global_rect()
			var btn_rect: Rect2 = b.get_global_rect()
			_check(btn_rect == root_rect, "Button covers the whole column for '%s' (btn %s vs root %s)" % [b.tooltip_text, str(btn_rect), str(root_rect)])
			_check(b.get_index() == (root as Control).get_child_count() - 1, "Button is the topmost child for '%s' (draws above icon + label)" % b.tooltip_text)

	for tooltip in ["광고", "조합식", "타워 도감", "설정"]:
		var btn: Button = _find_icon_button(tooltip)
		_check(btn != null, "%s icon button found" % tooltip)
		if btn == null:
			continue
		var root: Control = null
		for r in icon_btns:
			if _find_button_in(r) == btn:
				root = r
		var icon_center: Vector2 = btn.get_global_rect().get_center()
		# Icon center = the Button's center is the column's center
		# only if the label is centered; compute the icon rect from
		# the root instead: the icon is the top 56px of the column.
		var root_rect: Rect2 = root.get_global_rect()
		var icon_rect := Rect2(root_rect.position, Vector2(root_rect.size.x, 56.0))
		icon_center = icon_rect.get_center()
		var label: Label = _find_label_in(root)
		var label_center: Vector2 = label.get_global_rect().get_center() if label != null else Vector2.ZERO
		print("[click] %s: root %s icon %s label %s" % [tooltip, str(root_rect), str(icon_rect), str(label.get_global_rect()) if label != null else "none"])
		# --- Icon center.
		await _click_at(icon_center)
		var overlay: Control = _overlay_for(tooltip)
		_check(overlay != null and overlay.visible, "click on %s ICON center opens its overlay" % tooltip)
		if overlay == null or not overlay.visible:
			await _bisect(icon_center, "%s icon" % tooltip)
		if overlay != null:
			overlay.visible = false
			await get_tree().process_frame
		# --- Label center.
		if label != null:
			await _click_at(label_center)
			overlay = _overlay_for(tooltip)
			_check(overlay != null and overlay.visible, "click on %s LABEL center opens its overlay" % tooltip)
			if overlay == null or not overlay.visible:
				await _bisect(label_center, "%s label" % tooltip)
			if overlay != null:
				overlay.visible = false
				await get_tree().process_frame

	# --- Overlay close buttons still work (click 닫기 inside each
	# overlay after opening it via a simulated click).
	for tooltip in ["조합식", "타워 도감", "설정"]:
		var btn: Button = _find_icon_button(tooltip)
		if btn == null:
			continue
		var root: Control = null
		for r in icon_btns:
			if _find_button_in(r) == btn:
				root = r
		await _click_at(root.get_global_rect().get_center())
		var overlay: Control = _overlay_for(tooltip)
		if overlay != null and overlay.visible:
			var close_btn: Button = null
			var all: Array = []
			_collect(overlay, all)
			for n in all:
				if n is Button and (n as Button).text == "닫기":
					close_btn = n as Button
					break
			_check(close_btn != null, "%s overlay has a 닫기 button" % tooltip)
			if close_btn != null:
				await _click_at(close_btn.get_global_rect().get_center())
				_check(not overlay.visible, "simulated click on %s 닫기 closes the overlay" % tooltip)
