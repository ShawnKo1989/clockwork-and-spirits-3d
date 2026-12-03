extends Node
## Fullscreen upgrade-window verification (2026-12-03).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/skill_tree_fullscreen_shot.tscn
## Captures into ~/workspace/skill-tree-verification/:
##   skill_tree_fullscreen_fresh.png   fullscreen overlay, fresh
##       state (icons: color art on available nodes, silhouettes
##       on blinded ones; "로비로 돌아가기" button top-right)
##   skill_tree_fullscreen_tooltip.png hover fire-1 (불씨 정령)
##       with the floating tooltip (name / cost / effect / prereq)
##   skill_tree_fullscreen_panned.png  after a right-click drag —
##       the map must be visibly shifted (_pan_offset != 0)
##   skill_tree_fullscreen_unlocked.png 1-D unlocked + power Lv1
##       (color icon replaces the silhouette)
## Prints SKILL_TREE_FULLSCREEN_SHOT_OK on success. The GameState
## save is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/skill-tree-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _failures: Array = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("SKILL_TREE_FULLSCREEN_SHOT_FAIL: GameState autoload missing")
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
		print("SKILL_TREE_FULLSCREEN_SHOT_FAIL: lobby scene failed to load")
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
	var overlay: Control = lobby.get("_skill_overlay")
	# --- Fullscreen: overlay covers the whole viewport, the view
	# fills a large host (not a 1220x672 popup centered on dim). ---
	var vp: Vector2 = get_viewport().get_visible_rect().size
	_check(overlay != null and overlay.visible, "skill overlay opens")
	_check(overlay.size.x >= vp.x - 2.0 and overlay.size.y >= vp.y - 2.0,
		"overlay is fullscreen (%s vs viewport %s)" % [str(overlay.size), str(vp)])
	_check(view != null and view.size.x >= 1100 and view.size.y >= 300,
		"tree host is fullscreen-sized (%s)" % str(view.size))
	_check(float(view.get("_scale")) >= 0.70 and float(view.get("_scale")) <= 1.0,
		"zoom clamped to [0.70, 1.0] (got %.2f)" % float(view.get("_scale")))
	var close_btn: Button = _find_button(lobby, "로비로 돌아가기")
	_check(close_btn != null and close_btn.visible,
		"'로비로 돌아가기' close button visible (found=%s)" % str(close_btn != null))
	var recenter_btn: Button = _find_button(lobby, "맵 중앙으로")
	_check(recenter_btn != null and recenter_btn.visible, "'맵 중앙으로' button visible")
	# --- Icons: 32 nodes with art, 2 monogram fallbacks (4-H/5-E),
	# no node button carries a name as its text. ---
	var btns: Dictionary = view.get("_node_buttons")
	var icon_count: int = 0
	var text_count: int = 0
	var mono_count: int = 0
	for b in btns.values():
		var btn: Button = b as Button
		if btn.icon != null:
			icon_count += 1
		elif btn.text != "":
			mono_count += 1
			text_count += 1
	_check(btns.size() == 34, "34 node buttons (got %d)" % btns.size())
	_check(icon_count == 32, "32 icon nodes (got %d)" % icon_count)
	_check(mono_count == 2, "2 monogram fallbacks for art-less towers (got %d)" % mono_count)
	var fire1: Button = btns.get("fire-1", null) as Button
	_check(fire1 != null and fire1.icon != null, "fire-1 (available) shows color art")
	var fire2: Button = btns.get("fire-2", null) as Button
	_check(fire2 != null and fire2.icon != null, "fire-2 (blinded) shows silhouette art")
	# --- Passive nodes: 16 in a dedicated top band (spawn 13 + HP
	# chain 3, redesign 2026-12-03) — all above 유저's center. ---
	var pbtns: Dictionary = view.get("_passive_buttons")
	_check(pbtns.size() == 16, "16 passive nodes (got %d)" % pbtns.size())
	var hp40: Button = pbtns.get("P-HP-40", null) as Button
	var hp30: Button = pbtns.get("P-HP-30", null) as Button
	var hp25: Button = pbtns.get("P-HP-25", null) as Button
	_check(hp40 != null and hp30 != null and hp25 != null, "HP chain nodes exist")
	var user_box: Control = view.get("_user_box") as Control
	var user_mid_y: float = user_box.get_global_rect().get_center().y if user_box != null else view.get_global_rect().get_center().y
	var all_above: bool = true
	for pb in pbtns.values():
		if (pb as Button).get_global_rect().get_center().y >= user_mid_y:
			all_above = false
	_check(all_above, "all 16 passive nodes sit above 유저 (center y %.0f)" % user_mid_y)
	if hp40 != null and hp25 != null:
		_check(hp25.get_global_rect().get_center().y < hp40.get_global_rect().get_center().y,
			"HP-25 sits above HP-40 (chain descends downward)")
	var hp30_label: Label = (view.get("_passive_status_labels") as Dictionary).get("P-HP-30", null) as Label
	_check(hp30_label != null and str(hp30_label.text).begins_with("잠김"),
		"HP-30 is locked until HP-25 (got '%s')" % str(hp30_label.text if hp30_label != null else "?"))
	# --- Line cleanup (2026-12-03, user: lines must not cross
	# icons): every line is clipped to the empty space between
	# occluders — no segment crosses an icon or a label. ---
	var occ: Array = view.get("_occluders")
	var circles: int = 0
	var rects: int = 0
	for o in occ:
		if str((o as Dictionary).get("kind", "")) == "circle":
			circles += 1
		else:
			rects += 1
	_check(circles == 53, "53 circle occluders (34 tower + 16 passive + 3 hubs, got %d)" % circles)
	_check(rects == 48, "48 rect occluders (1 user box + 34 tower labels + 13 spawn labels, got %d)" % rects)
	_check(bool(view.call("_verify_lines_clipped")), "no line segment crosses an icon or label (clip verify)")
	var ok1: bool = _capture(OUT_DIR + "/skill_tree_fullscreen_fresh.png")

	# --- Tooltip: warp the mouse onto fire-1 and hover it. ---
	if fire1 != null:
		var target: Vector2 = fire1.get_global_rect().get_center()
		Input.warp_mouse(target)
		await get_tree().process_frame
		await get_tree().process_frame
		fire1.emit_signal("mouse_entered")
		await get_tree().process_frame
		await get_tree().process_frame
		var tooltip: Control = view.get("_tooltip")
		_check(tooltip != null and tooltip.visible, "tooltip visible on hover")
		var tip_text: String = str((view.get("_tooltip_label") as Label).text) if tooltip != null else ""
		_check("불씨 정령" in tip_text, "tooltip shows node name (got '%s')" % tip_text.left(40))
		_check("진화석 1개" in tip_text, "tooltip shows unlock cost")
		_check("금화" in tip_text, "tooltip shows upgrade costs")
		_check("피해" in tip_text, "tooltip shows effects")
		_check("해금 조건" in tip_text, "tooltip shows unlock condition")
		print("[tooltip] %s" % tip_text.replace("\n", " | "))
	var ok2: bool = _capture(OUT_DIR + "/skill_tree_fullscreen_tooltip.png")

	# --- Passive tooltip: hover P-HP-30 (chain prereq must show). ---
	var hp30b: Button = (view.get("_passive_buttons") as Dictionary).get("P-HP-30", null) as Button
	if hp30b != null:
		Input.warp_mouse(hp30b.get_global_rect().get_center())
		await get_tree().process_frame
		await get_tree().process_frame
		hp30b.emit_signal("mouse_entered")
		await get_tree().process_frame
		await get_tree().process_frame
		var ptip: Control = view.get("_tooltip")
		_check(ptip != null and ptip.visible, "passive tooltip visible on hover")
		var ptip_text: String = str((view.get("_tooltip_label") as Label).text) if ptip != null else ""
		_check("생명력 강화(25 -> 30)" in ptip_text, "passive tooltip shows node name")
		_check("1500금화" in ptip_text, "passive tooltip shows gold cost")
		_check("최대 핵 생명 25 → 30" in ptip_text, "passive tooltip shows effect")
		_check("생명력 강화(20 -> 25)" in ptip_text and "해금 조건" in ptip_text, "passive tooltip shows chain prereq (P-HP-25 by name)")
		print("[passive tooltip] %s" % ptip_text.replace("\n", " | "))
		hp30b.emit_signal("mouse_exited")
	var ok2b: bool = _capture(OUT_DIR + "/skill_tree_fullscreen_passive.png")

	# --- Pan: right-click drag on the map, then verify the offset
	# moved and the view re-rendered shifted. ---
	if fire1 != null:
		fire1.emit_signal("mouse_exited")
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
	var ok3: bool = _capture(OUT_DIR + "/skill_tree_fullscreen_panned.png")
	# Recenter returns to zero pan.
	view.call("reset_view")
	await get_tree().process_frame
	_check(view.get("_pan_offset") == Vector2.ZERO, "reset_view re-centers (pan=%s)" % str(view.get("_pan_offset")))

	# --- Unlock 1-D + power Lv1: silhouette -> color icon. ---
	lobby.call("_on_skill_node_chosen", {"id": "fire-1", "name": "불씨\n정령"})
	lobby.call("_on_skill_unlock_pressed")
	lobby.call("_on_skill_upgrade_pressed", "power")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_gs.is_tower_unlocked("1-D"), "1-D unlocked via lobby button")
	var ok4: bool = _capture(OUT_DIR + "/skill_tree_fullscreen_unlocked.png")

	# --- Close returns to the lobby. ---
	lobby.call("_close_skill_tree")
	await get_tree().process_frame
	_check(not bool(overlay.visible), "close button path hides the overlay")
	var ok5: bool = _capture(OUT_DIR + "/skill_tree_fullscreen_closed.png")

	_restore()
	if _failures.is_empty() and ok1 and ok2 and ok2b and ok3 and ok4 and ok5:
		print("SKILL_TREE_FULLSCREEN_SHOT_OK")
		get_tree().quit(0)
	else:
		print("SKILL_TREE_FULLSCREEN_SHOT_FAIL: failures=%s captures=%s/%s/%s/%s/%s/%s" % [
			str(_failures), str(ok1), str(ok2), str(ok2b), str(ok3), str(ok4), str(ok5),
		])
		get_tree().quit(1)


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
