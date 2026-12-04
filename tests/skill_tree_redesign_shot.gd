extends Node
## Skill tree REDESIGN — IMPLEMENTATION verification (2026-12-03).
## The redesign is now REAL in scripts/skill_tree_view.gd (the
## preview round only applied a runtime transform; this probe
## verifies the shipped layout, no transform applied here).
##
## Implemented layout (user: "너무 크게 넓은감이 있으니까 조금만
## 줄여서 구현해" — preview 2700x1080 x 0.889):
##   BASE_SIZE 2400x960; every design position is the old 1800x660
##   position scaled around the old canvas center (900,330) to the
##   new center (1200,480) by (4/3, 16/11). Row pitch 92 -> 133.8,
##   magic pitch 180 -> 240, eng pitch 150 -> 200, passive pitch
##   135 -> 180. Node sizes stay 64/48px. clip_contents = true on
##   the view, so tree content can never paint outside its host.
##
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/skill_tree_redesign_shot.tscn
## Captures into ~/workspace/skill-tree-redesign/ (impl_* — the
## preview redesign_* files are NOT overwritten):
##   impl_center.png        default centered view (유저 + hubs)
##   impl_top_left.png      panned to the passive band (top-left)
##   impl_bottom_right.png  panned to the last rows + footer
##   impl_top_right.png     panned to passive right + eng top
##   impl_tooltip.png       hover fire-1 (tooltip still works)
## Prints SKILL_TREE_REDESIGN_SHOT_OK on success. The GameState
## save is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/skill-tree-redesign"
const OLD_CENTER := Vector2(900, 330)
const NEW_CENTER := Vector2(1200, 480)
const FACTOR := Vector2(4.0 / 3.0, 16.0 / 11.0)
const NEW_SIZE := Vector2(2400, 960)
const PREVIEW_ZOOM := 0.70

var _gs: Node = null
var _snap: Dictionary = {}
var _failures: Array = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


## Expected final design position of an old-canvas point.
func _map_pos(p: Vector2) -> Vector2:
	return NEW_CENTER + (p - OLD_CENTER) * FACTOR


## Design coords of a positioned child (inverse of _layout_items).
func _design_pos(view: Control, c: Control) -> Vector2:
	var scale: float = float(view.get("_scale"))
	return (c.position - view.get("_offset") - view.get("_pan_offset")) / scale


func _check_design_pos(view: Control, c: Control, expected: Vector2, label: String) -> void:
	var got: Vector2 = _design_pos(view, c)
	_check(got.distance_to(expected) < 2.0, "%s design pos %s (expected %s)" % [label, str(got), str(expected)])


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("SKILL_TREE_REDESIGN_SHOT_FAIL: GameState autoload missing")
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
		print("SKILL_TREE_REDESIGN_SHOT_FAIL: lobby scene failed to load")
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

	var view: Control = lobby.get("_skill_view")
	if view == null:
		print("SKILL_TREE_REDESIGN_SHOT_FAIL: skill view missing")
		_restore()
		get_tree().quit(1)
		return

	# --- Baseline geometry (implemented layout). ---
	var host_size: Vector2 = view.size
	var base_scale: float = float(view.get("_scale"))
	print("[baseline] host=%s scale=%.2f" % [str(host_size), base_scale])
	_check(host_size.x >= 1100 and host_size.y >= 300,
		"tree host is fullscreen-sized (%s)" % str(host_size))

	# --- Pan MECHANISM on the real view (right-drag must move
	# the map). ---
	var pan_before: Vector2 = view.get("_pan_offset")
	var drag_center: Vector2 = view.get_global_rect().get_center()
	_send_mouse_button(MOUSE_BUTTON_RIGHT, true, drag_center)
	await get_tree().process_frame
	for i in range(5):
		_send_mouse_motion(drag_center + Vector2(-40.0 * (i + 1), -12.0 * (i + 1)), Vector2(-40, -12))
		await get_tree().process_frame
	_send_mouse_button(MOUSE_BUTTON_RIGHT, false, drag_center + Vector2(-200, -60))
	await get_tree().process_frame
	await get_tree().process_frame
	var pan_after: Vector2 = view.get("_pan_offset")
	_check(pan_after != pan_before, "right-drag pans the map (%s -> %s)" % [str(pan_before), str(pan_after)])
	_check(not bool(view.get("_panning")), "pan ends on right-button release")
	view.call("reset_view")
	await get_tree().process_frame

	# --- Implemented-layout checks (no runtime transform). ---
	_check(bool(view.clip_contents), "clip_contents=true on the tree view (nodes can never paint outside the host)")
	_check(int((view.get("_node_buttons") as Dictionary).size()) == 34, "34 node buttons")
	_check(int((view.get("_passive_buttons") as Dictionary).size()) == 16, "16 passive nodes")
	_check(bool(view.call("_verify_lines_clipped")), "no line segment crosses an icon or label (clip verify)")
	var new_scale: float = float(view.get("_scale"))
	_check(is_equal_approx(new_scale, PREVIEW_ZOOM), "redesign zoom is 0.70 (got %.2f)" % new_scale)
	# Implied BASE_SIZE from _offset/_scale must be 2400x960.
	var implied_base: Vector2 = (host_size - 2.0 * (view.get("_offset") as Vector2)) / new_scale
	_check(implied_base.distance_to(NEW_SIZE) < 2.0, "BASE_SIZE is 2400x960 (implied %s)" % str(implied_base))
	var content: Vector2 = NEW_SIZE * new_scale
	print("[redesign] canvas=%s content=%.0fx%.0f host=%s (content bigger than host -> pan required, as designed)" % [
		str(NEW_SIZE), content.x, content.y, str(host_size)])
	_check(content.x > host_size.x and content.y > host_size.y,
		"redesign content (%.0fx%.0f) is bigger than the host (%s) — one screen does NOT fit it all" % [content.x, content.y, str(host_size)])

	# Pitches + absolute design positions (old coords mapped by
	# (4/3, 16/11) around (900,330) -> (1200,480)).
	var btns: Dictionary = view.get("_node_buttons")
	var pbtns: Dictionary = view.get("_passive_buttons")
	var fire1: Button = btns.get("fire-1", null) as Button
	var fire2: Button = btns.get("fire-2", null) as Button
	var ice1: Button = btns.get("ice-1", null) as Button
	var clock1: Button = btns.get("clockwork-1", null) as Button
	var clock2: Button = btns.get("clockwork-2", null) as Button
	var rabbit: Button = pbtns.get("P-SPAWN-RABBIT", null) as Button
	var mushroom: Button = pbtns.get("P-SPAWN-MUSHROOM", null) as Button
	var hp25: Button = pbtns.get("P-HP-25", null) as Button
	_check(fire1 != null and fire2 != null and ice1 != null and clock1 != null and clock2 != null and rabbit != null and mushroom != null and hp25 != null, "pitch probe nodes found")
	if fire1 != null and fire2 != null:
		_check_design_pos(view, fire1, _map_pos(Vector2(730, 200)) - Vector2(32, 32), "fire-1")
		var d: Vector2 = _design_pos(view, fire2) - _design_pos(view, fire1)
		_check(is_equal_approx(absf(d.x), 240.0) and is_equal_approx(d.y, 0.0), "magic pitch 240 (got %s; magic lanes run left, so dx is -240)" % str(d))
	if fire1 != null and ice1 != null:
		var d2: Vector2 = _design_pos(view, ice1) - _design_pos(view, fire1)
		_check(is_equal_approx(d2.y, 133.8) and is_equal_approx(d2.x, 0.0), "row pitch 133.8 (got %s)" % str(d2))
	if clock1 != null and clock2 != null:
		var d3: Vector2 = _design_pos(view, clock2) - _design_pos(view, clock1)
		_check(is_equal_approx(d3.x, 200.0) and is_equal_approx(d3.y, 0.0), "eng pitch 200 (got %s)" % str(d3))
	if rabbit != null and mushroom != null:
		var d4: Vector2 = _design_pos(view, mushroom) - _design_pos(view, rabbit)
		_check(is_equal_approx(d4.x, 180.0) and is_equal_approx(d4.y, 0.0), "passive pitch 180 (got %s)" % str(d4))
		_check_design_pos(view, rabbit, _map_pos(Vector2(140, 70)) - Vector2(24, 24), "P-SPAWN-RABBIT")
	if hp25 != null:
		_check_design_pos(view, hp25, _map_pos(Vector2(880, 230)) - Vector2(24, 24), "P-HP-25")
	var user_box: Control = view.get("_user_box") as Control
	if user_box != null:
		_check_design_pos(view, user_box, _map_pos(Vector2(880, 430)) - Vector2(36, 36), "유저 box")
	if fire1 != null:
		_check(is_equal_approx(fire1.size.x / new_scale, 64.0), "node size stays 64px (got %.1f)" % (fire1.size.x / new_scale))
	if rabbit != null:
		_check(is_equal_approx(rabbit.size.x / new_scale, 48.0), "passive size stays 48px (got %.1f)" % (rabbit.size.x / new_scale))

	# Text/button zones that must never be covered (lobby vbox
	# rows outside the tree host).
	var zones: Array = _text_zones(lobby)
	_check(zones.size() >= 5, "found %d text/button zones (hint/info/detail/recenter/close)" % zones.size())
	var host_rect: Rect2 = view.get_global_rect()
	for z in zones:
		var zr: Rect2 = z["rect"]
		_check(not zr.intersects(host_rect), "zone '%s' sits outside the tree host rect (no structural overlap possible)" % str(z["name"]))

	# Overlap check at pan (0,0) and at all four pan extremes.
	await _set_pan(view, Vector2.ZERO)
	_check_no_overlap(view, zones, "center pan (0,0)")
	var pan_max: Vector2 = _pan_range(view)
	for corner in [Vector2(pan_max.x, pan_max.y), Vector2(-pan_max.x, -pan_max.y),
			Vector2(-pan_max.x, pan_max.y), Vector2(pan_max.x, -pan_max.y)]:
		await _set_pan(view, corner)
		_check_no_overlap(view, zones, "extreme pan %s" % str(corner))
	await _set_pan(view, Vector2.ZERO)

	# --- Drag TO the extremes: with BASE_SIZE now 2400x960,
	# _clamp_pan() must let a real drag reach the full pan range
	# (the preview probe could only set _pan_offset directly).
	for dir in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		view.call("reset_view")
		await get_tree().process_frame
		await _drag(view, dir * 600.0)
		var pan: Vector2 = view.get("_pan_offset")
		# The expected clamp follows the LIVE host size: hovering
		# nodes during the drag updates the lobby info/detail
		# labels, which can shrink the tree host a few px (the
		# vertical range grew 138 -> 151 mid-drag) — so recompute
		# the limit from the live size instead of the stale pan_max.
		var live_max: Vector2 = (NEW_SIZE * float(view.get("_scale")) - view.size) * 0.5
		var want: Vector2 = Vector2(live_max.x * dir.x, live_max.y * dir.y)
		_check(pan.distance_to(want) < 3.0, "drag %s reaches pan extreme %s (got %s, host %s)" % [str(dir), str(want), str(pan), str(view.size)])
	view.call("reset_view")
	await get_tree().process_frame

	# --- Captures (full viewport so the text zones are visible). ---
	var ok1: bool = _capture(OUT_DIR + "/impl_center.png")
	await _set_pan(view, Vector2(pan_max.x, pan_max.y))
	var ok2: bool = _capture(OUT_DIR + "/impl_top_left.png")
	await _set_pan(view, Vector2(-pan_max.x, -pan_max.y))
	var ok3: bool = _capture(OUT_DIR + "/impl_bottom_right.png")
	await _set_pan(view, Vector2(-pan_max.x, pan_max.y))
	var ok4: bool = _capture(OUT_DIR + "/impl_top_right.png")
	# Tooltip on fire-1 (back to center first).
	await _set_pan(view, Vector2.ZERO)
	if fire1 != null:
		Input.warp_mouse(fire1.get_global_rect().get_center())
		await get_tree().process_frame
		await get_tree().process_frame
		fire1.emit_signal("mouse_entered")
		await get_tree().process_frame
		await get_tree().process_frame
		var tooltip: Control = view.get("_tooltip")
		_check(tooltip != null and tooltip.visible, "tooltip visible on hover after redesign")
		var tip_text: String = str((view.get("_tooltip_label") as Label).text) if tooltip != null else ""
		_check("불씨 정령" in tip_text, "tooltip shows node name after redesign")
		print("[tooltip] %s" % tip_text.replace("\n", " | "))
	var ok5: bool = _capture(OUT_DIR + "/impl_tooltip.png")
	# Recenter returns to zero pan.
	view.call("reset_view")
	await get_tree().process_frame
	_check(view.get("_pan_offset") == Vector2.ZERO, "'맵 중앙으로' reset_view re-centers (pan=%s)" % str(view.get("_pan_offset")))

	# --- Close returns to the lobby. ---
	lobby.call("_close_skill_tree")
	await get_tree().process_frame
	var overlay: Control = lobby.get("_skill_overlay")
	_check(overlay == null or not bool(overlay.visible), "close button path hides the overlay")

	_restore()
	if _failures.is_empty() and ok1 and ok2 and ok3 and ok4 and ok5:
		print("SKILL_TREE_REDESIGN_SHOT_OK")
		get_tree().quit(0)
	else:
		print("SKILL_TREE_REDESIGN_SHOT_FAIL: failures=%s captures=%s/%s/%s/%s/%s" % [
			str(_failures), str(ok1), str(ok2), str(ok3), str(ok4), str(ok5),
		])
		get_tree().quit(1)


## Max pan offset (positive) for the new canvas at the preview
## zoom: total offset range is [host - content, 0], offset is the
## centered base, so pan_max = -(host - content) / 2 per axis.
func _pan_range(view: Control) -> Vector2:
	var content: Vector2 = NEW_SIZE * float(view.get("_scale"))
	return (content - view.size) * 0.5


## Set the pan offset directly, then re-layout and redraw.
func _set_pan(view: Control, pan: Vector2) -> void:
	view.set("_pan_offset", pan)
	view.call("_layout_items")
	view.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame


## Right-drag by `total` screen px from the view center, in 8
## steps, through the real drag handler (not _pan_offset).
func _drag(view: Control, total: Vector2) -> void:
	var c: Vector2 = view.get_global_rect().get_center()
	_send_mouse_button(MOUSE_BUTTON_RIGHT, true, c)
	await get_tree().process_frame
	var step: Vector2 = total / 8.0
	var pos: Vector2 = c
	for i in range(8):
		pos += step
		_send_mouse_motion(pos, step)
		await get_tree().process_frame
	_send_mouse_button(MOUSE_BUTTON_RIGHT, false, pos)
	await get_tree().process_frame
	await get_tree().process_frame


## Lobby text/button zones that the tree must never cover: the
## hint line + recenter button (above the host) and the info /
## detail / action rows (below the host). Found by walking the
## lobby for the known labels/buttons.
func _text_zones(lobby: Control) -> Array:
	var zones: Array = []
	var hint: Label = _find_label_starting_with(lobby, "우클릭 드래그")
	if hint != null:
		zones.append({"name": "hint line", "rect": hint.get_global_rect()})
	var info: Label = lobby.get("_skill_info_label") as Label
	if info != null:
		zones.append({"name": "info line", "rect": info.get_global_rect()})
	var detail: Label = lobby.get("_skill_detail_label") as Label
	if detail != null:
		zones.append({"name": "detail line", "rect": detail.get_global_rect()})
	var recenter: Button = _find_button(lobby, "맵 중앙으로")
	if recenter != null:
		zones.append({"name": "recenter button", "rect": recenter.get_global_rect()})
	var close_btn: Button = _find_button(lobby, "로비로 돌아가기")
	if close_btn != null:
		zones.append({"name": "close button", "rect": close_btn.get_global_rect()})
	var reset_btn: Button = _find_button(lobby, "스킬 초기화")
	if reset_btn != null:
		zones.append({"name": "reset button", "rect": reset_btn.get_global_rect()})
	for z in zones:
		print("[zone] %s: %s" % [str(z["name"]), str(z["rect"])])
	return zones


## Visible rects of the tree's direct children, clipped to the
## host rect (what the player can actually see). The tooltip is
## excluded — it floats at the mouse, not part of the tree layout.
func _tree_visible_rects(view: Control) -> Array:
	var host: Rect2 = view.get_global_rect()
	var tooltip: Control = view.get("_tooltip") as Control
	var out: Array = []
	for child in view.get_children():
		var c := child as Control
		if c == null or not c.visible or c == tooltip:
			continue
		var vis: Rect2 = c.get_global_rect().intersection(host)
		if vis.size.x > 0.0 and vis.size.y > 0.0:
			out.append(vis)
	return out


func _check_no_overlap(view: Control, zones: Array, label: String) -> void:
	var vis: Array = _tree_visible_rects(view)
	for z in zones:
		var zr: Rect2 = z["rect"]
		for v in vis:
			if (v as Rect2).intersects(zr):
				_check(false, "%s: tree paints over '%s' (visible rect %s vs zone %s)" % [label, str(z["name"]), str(v), str(zr)])
				return
	_check(true, "%s: no tree content over any text/button zone (%d visible tree rects checked)" % [label, vis.size()])


func _send_mouse_button(button: MouseButton, pressed: bool, pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)


func _send_mouse_motion(pos: Vector2, relative: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	ev.relative = relative
	Input.parse_input_event(ev)


func _find_button(root: Node, text: String) -> Button:
	for child in root.get_children():
		if child is Button and (child as Button).text == text:
			return child as Button
		var found: Button = _find_button(child, text)
		if found != null:
			return found
	return null


func _find_label_starting_with(root: Node, prefix: String) -> Label:
	for child in root.get_children():
		if child is Label and (child as Label).text.begins_with(prefix):
			return child as Label
		var found: Label = _find_label_starting_with(child, prefix)
		if found != null:
			return found
	return null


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
