extends Node
## World-map lobby layout test (2026-11-26 redesign).
## Run: godot --headless --path <project> res://tests/lobby_worldmap_test.tscn
## Prints LOBBY_PROBE_OK on success, LOBBY_PROBE_FAIL otherwise.

var _failures: Array = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	if _failures.is_empty():
		print("LOBBY_PROBE_OK")
		get_tree().quit(0)
	else:
		print("LOBBY_PROBE_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _find(node: Node, cls: String) -> Array:
	var out: Array = []
	for c in node.get_children():
		if c.get_class() == cls:
			out.append(c)
		out.append_array(_find(c, cls))
	return out


func _ready() -> void:
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	_check(packed != null, "lobby scene loads")
	var lobby: Control = packed.instantiate() as Control
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame

	var data: DataLoader = DataLoader.new()
	_check(data.load_all(), "data loads")
	# Island panels: 10, at the ISLAND_POS spots, at the current
	# ISLAND_SIZE, no overlaps. (Was a hardcoded 152x165 from an
	# earlier layout — now reads the constant so the layout and the
	# test stay in sync. NOTE: this check only holds under real GL;
	# headless font metrics inflate label heights and grow the
	# panels, so run this test under Xvfb for the size/overlap
	# checks — see tools/lobby_shot.sh pattern.)
	# Simpler robust check: count islands via the lobby's own registry.
	var card_panels: Dictionary = lobby.get("_card_panels")
	_check(card_panels.size() == 10, "10 island panels registered (got %d)" % card_panels.size())
	var rects: Array = []
	for sid in card_panels.keys():
		var p: PanelContainer = card_panels[sid]
		_check(p.size == Lobby.ISLAND_SIZE, "%s island size %s (got %s)" % [sid, str(Lobby.ISLAND_SIZE), str(p.size)])
		var expect: Vector2 = Lobby.ISLAND_POS.get(sid, Vector2(-1, -1))
		_check(p.position == expect, "%s island at %s (got %s)" % [sid, str(expect), str(p.position)])
		rects.append(Rect2(p.position, p.size))
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			_check(not rects[i].intersects(rects[j]), "islands %d and %d do not overlap" % [i + 1, j + 1])
	# Row layout 3,4,3 (2026-11-26, was 3,3,4): top row (y 22) holds
	# stages 8-10, middle row (y 222) holds 4-7, bottom row (y 422)
	# holds 1-3; the 3-island rows are centered (x 115/345/575).
	var row_counts: Dictionary = {22.0: [], 222.0: [], 422.0: []}
	for sid in card_panels.keys():
		var p2: PanelContainer = card_panels[sid]
		row_counts[p2.position.y].append(int(str(sid).trim_prefix("stage-")))
	_check((row_counts[422.0] as Array).size() == 3, "bottom row holds 3 islands (got %s)" % str(row_counts[422.0]))
	_check((row_counts[222.0] as Array).size() == 4, "middle row holds 4 islands (got %s)" % str(row_counts[222.0]))
	_check((row_counts[22.0] as Array).size() == 3, "top row holds 3 islands (got %s)" % str(row_counts[22.0]))
	(row_counts[422.0] as Array).sort()
	(row_counts[222.0] as Array).sort()
	(row_counts[22.0] as Array).sort()
	_check(row_counts[422.0] == [1, 2, 3], "bottom row is stages 1-3 (got %s)" % str(row_counts[422.0]))
	_check(row_counts[222.0] == [4, 5, 6, 7], "middle row is stages 4-7 (got %s)" % str(row_counts[222.0]))
	_check(row_counts[22.0] == [8, 9, 10], "top row is stages 8-10 (got %s)" % str(row_counts[22.0]))
	# Snake order along the rows: bottom left->right, middle
	# right->left, top left->right (stage 7 sits above stage 1's
	# column end, stage 8 straight above stage 7).
	_check((card_panels["stage-7"] as PanelContainer).position.x == 0.0, "stage-7 is the middle row's left end (snake turn)")
	_check((card_panels["stage-8"] as PanelContainer).position.x == (card_panels["stage-7"] as PanelContainer).position.x + 115.0, "stage-8 sits one half-pitch right of stage-7 (centered top row)")
	# Names come from data (not the garbled reference image).
	var names: Dictionary = lobby.get("_card_name_labels")
	_check(str(names["stage-1"].text) == "1. 푸른 초원", "stage-1 name from data: %s" % names["stage-1"].text)
	_check(str(names["stage-3"].text) == "3. 이끼 고대 유적", "stage-3 name from data: %s" % names["stage-3"].text)
	_check(str(names["stage-4"].text) == "4. 안개 낀 늪지대", "stage-4 name from data: %s" % names["stage-4"].text)
	_check(str(names["stage-5"].text) == "5. 황금빛 사막", "stage-5 name from data: %s" % names["stage-5"].text)
	_check(str(names["stage-8"].text) == "8. 얼어붙은 설원", "stage-8 name from data: %s" % names["stage-8"].text)
	_check(str(names["stage-10"].text) == "10. 군주의 심연", "stage-10 name from data: %s" % names["stage-10"].text)
	# Dotted path: 10 centers, stage-10 top-right (highest, rightmost).
	var path = lobby.get("_map_path")
	_check(path != null, "MapPath node exists")
	_check(path.points.size() == 10, "path has 10 points (got %d)" % path.points.size())
	if path.points.size() == 10:
		var last: Vector2 = path.points[9]
		var first: Vector2 = path.points[0]
		_check(last.y < first.y and last.x > first.x, "stage-10 center is up-right of stage-1 (%s vs %s)" % [str(last), str(first)])
	# Badge text always matches the state text (locked/cleared/available).
	var states: Dictionary = lobby.get("_card_state_labels")
	for sid in states.keys():
		var n: int = int(str(sid).trim_prefix("stage-"))
		_check(str(states[sid].text) == lobby._stage_state_text(sid, n), "%s badge matches state (%s)" % [sid, str(states[sid].text)])
	# Selection: stage-1 selectable; a locked stage refuses with a message.
	var gs: Node = get_tree().root.get_node_or_null("GameState")
	var locked_sid: String = ""
	for i in range(2, 11):
		if not gs.is_stage_unlocked(i):
			locked_sid = "stage-%d" % i
			break
	lobby._select_stage("stage-1")
	_check(lobby.get("_selected_stage") == "stage-1", "stage-1 selects")
	if locked_sid != "":
		lobby._select_stage(locked_sid)
		_check(lobby.get("_selected_stage") == "stage-1", "locked %s refuses selection" % locked_sid)
		# Locked message moved (bug fix 2026-11-26): it now shows in
		# place of the launch button (_locked_message_label), and the
		# old message label below the wrap is cleared.
		_check(str(lobby.get("_locked_message_label").text) != "" and (lobby.get("_locked_message_label") as Control).visible, "locked select shows a message")
		_check(str(lobby.get("_message_label").text) == "", "locked select clears the message label below")
	# Selected island has the soft elliptical glow behind the art
	# (fix round 2026-11-26 — the old 3px rectangular brass frame
	# is gone); no other island glows.
	var glows: Dictionary = lobby.get("_card_glow")
	_check(glows.size() == 10, "10 selection-glow nodes registered (got %d)" % glows.size())
	for sid in glows.keys():
		var g: TextureRect = glows[sid]
		_check(g.visible == (sid == "stage-1"), "%s glow visible=%s (selected is stage-1)" % [sid, str(g.visible)])
	var sel_panel: PanelContainer = card_panels["stage-1"]
	# Black-square fix (2026-11-26): the island panel draws NOTHING
	# (StyleBoxEmpty) — the old transparent StyleBoxFlat still drew
	# a rectangular drop shadow that read as a black square behind
	# the island. The only shadow is the soft elliptical texture.
	var sb: StyleBox = sel_panel.get_theme_stylebox("panel")
	_check(sb is StyleBoxEmpty, "selected island has NO backing panel at all (StyleBoxEmpty, got %s)" % str(sb.get_class() if sb != null else "none"))
	var shadows: Dictionary = lobby.get("_card_shadow")
	_check(shadows.size() == 10, "10 elliptical island shadows registered (got %d)" % shadows.size())
	for sid in shadows.keys():
		var sh: TextureRect = shadows[sid]
		_check(sh != null and sh.texture != null, "%s has an elliptical ground shadow" % sid)
	# Visual-size normalization: every island's art covers the same
	# display AREA (equal-area sizing, not a common bounding box),
	# stage 10 deliberately ~1.21x area (10% larger per dimension),
	# and no art is wider than the 230px column pitch.
	var arts: Dictionary = lobby.get("_card_art")
	var areas: Array = []
	for sid in arts.keys():
		var a: TextureRect = arts[sid]
		_check(a.size.x <= 230.0 and a.size.y <= 146.0, "%s art %s fits the column/art zone" % [sid, str(a.size)])
		if sid != "stage-10":
			areas.append(a.size.x * a.size.y)
	areas.sort()
	var median_area: float = float(areas[areas.size() / 2])
	for sid in arts.keys():
		var a2: TextureRect = arts[sid]
		var area: float = a2.size.x * a2.size.y
		if sid == "stage-10":
			_check(absf(area / median_area - 1.21) < 0.03, "stage-10 art area is 1.21x median (got %.2fx)" % (area / median_area))
		else:
			_check(absf(area / median_area - 1.0) < 0.02, "%s art area equals median (got %.3fx)" % [sid, area / median_area])
	# Dotted path is a baked texture now (1 draw call), not _draw
	# circles: the node is a TextureRect with a texture.
	_check(path is TextureRect and path.texture != null, "dotted path is a baked texture (got %s)" % str(path.texture != null if path != null else "no path"))
	# Preview + launch button live in the right panel.
	_check(str(lobby.get("_preview_name").text) == "1. 푸른 초원", "preview shows selected stage")
	var buttons: Array = _find(lobby, "Button")
	var launch_found: bool = false
	for b in buttons:
		if b.text == "출전":
			launch_found = true
	_check(launch_found, "출전 button exists")
	_finish()
