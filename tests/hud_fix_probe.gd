extends Node
## Fix-round HUD probe (2026-12-01).
## Run: godot --headless --path <project> res://tests/hud_fix_probe.tscn
## Checks: round summon/wave-start buttons (titles, ring drain),
## rune HP bar (lives -> "체력 P% · HP / 1000", prep plaque),
## corner gear tiles behind the bars (2 per bar, mouse-ignore,
## move with the bench), portrait bench cards (~104x136, art
## 84x84, name/sub fit inside the frame), no top-bar lives label,
## floater fix (floaters on a dead enemy tick without errors and
## keep rising from the last position).
## Prints HUD_FIX_PROBE_OK or HUD_FIX_PROBE_FAIL.

var _failures: Array = []
var _battle: Battle = null
var _gs: Node = null
var _snap: Dictionary = {}


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	Engine.time_scale = 1.0
	if _gs != null and not _snap.is_empty():
		_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
		_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
		_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
		_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
		_gs.selected_stage = str(_snap["selected"])
		_gs.start_with_carryover = false
		_gs.save_game()
	if _failures.is_empty():
		print("HUD_FIX_PROBE_OK")
		get_tree().quit(0)
	else:
		print("HUD_FIX_PROBE_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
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
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await _run_checks()
	_finish()


func _cards(b: Battle) -> Array:
	var items: Array = []
	for item in b._bench_box.get_children():
		if item is PanelContainer and not item.is_queued_for_deletion():
			items.append(item)
	return items


func _card_texts(card: PanelContainer) -> Dictionary:
	var out := {"name": "", "sub": "", "name_size": 0, "sub_size": 0, "art": null, "art_box": Vector2.ZERO}
	for n in card.find_children("*", "TextureRect", true, false):
		if (n as TextureRect).texture != null:
			out["art"] = n as TextureRect
	for lbl in card.find_children("*", "Label", true, false):
		var t: String = str((lbl as Label).text)
		if t.contains(" · "):
			out["sub"] = t
			out["sub_size"] = (lbl as Label).get_theme_font_size("font_size")
		elif not t.begins_with("×"):
			out["name"] = t
			out["name_size"] = (lbl as Label).get_theme_font_size("font_size")
	for n in card.find_children("*", "Control", true, false):
		if (n as Control).custom_minimum_size == Vector2(84, 84):
			out["art_box"] = Vector2(84, 84)
	return out


func _run_checks() -> void:
	var b: Battle = _battle
	# 1. Round buttons.
	_check(b._summon_button != null and b._summon_button is RoundButton, "summon button is a RoundButton")
	_check(b._start_button != null and b._start_button is RoundButton, "wave-start button is a RoundButton")
	if b._summon_button != null:
		_check(b._summon_button.title == "소환", "summon title is 소환 (got '%s')" % b._summon_button.title)
		_check(b._summon_button.subtitle == "30 마력석", "summon subtitle is 30 마력석 (got '%s')" % b._summon_button.subtitle)
		_check(b._summon_button.icon_kind == "gear", "summon icon is the gear")
		_check(b._summon_button.ring_fraction < 0.0, "summon ring is full/static (got %.2f)" % b._summon_button.ring_fraction)
		_check(b._summon_button.custom_minimum_size == Vector2(128, 128), "summon button is 128x128 (got %s)" % str(b._summon_button.custom_minimum_size))
	if b._start_button != null:
		_check(b._start_button.title == "웨이브 시작", "start title is 웨이브 시작 (got '%s')" % b._start_button.title)
		_check(b._start_button.icon_kind == "play", "start icon is the play triangle")
	# Ring drains with the prep timer (prep 20s -> full ring, 10s -> half).
	b.prep_time_left = 20.0
	b.phase = "prep"
	b._update_hud()
	_check(is_equal_approx(b._start_button.ring_fraction, 1.0), "start ring full at prep 20s (got %.2f)" % b._start_button.ring_fraction)
	_check(b._start_button.subtitle == "100%", "start subtitle is 100%% at prep 20s (got '%s')" % b._start_button.subtitle)
	b.prep_time_left = 10.0
	b._update_hud()
	_check(is_equal_approx(b._start_button.ring_fraction, 0.5), "start ring half at prep 10s (got %.2f)" % b._start_button.ring_fraction)
	_check(b._start_button.subtitle == "50%", "start subtitle is 50%% at prep 10s (got '%s')" % b._start_button.subtitle)
	b.prep_time_left = 20.0
	b._update_hud()
	# Round buttons are clickable: summon adds a tower to the bench.
	var bench_before: int = b.bench.size()
	b._summon_button.pressed.emit()
	_check(b.bench.size() == bench_before + 1, "round summon button summons (bench %d -> %d)" % [bench_before, b.bench.size()])
	# 2. Rune HP bar.
	_check(b._rune_bar != null and b._rune_bar is RuneHpBar, "rune HP bar exists above the bottom bar")
	if b._rune_bar != null:
		b.lives = 20
		b._update_hud()
		var hp20: String = ""
		var prep20: String = ""
		for lbl in b._rune_bar.find_children("*", "Label", true, false):
			var t: String = str((lbl as Label).text)
			if t.contains("체력"):
				hp20 = t
			elif t.contains("준비"):
				prep20 = t
		_check(hp20 == "체력 100% · 1000 / 1000", "rune bar shows 100%% · 1000 / 1000 at 20 lives (got '%s')" % hp20)
		_check(prep20 == "준비 20초", "rune bar prep plaque shows 준비 20초 (got '%s')" % prep20)
		b.lives = 9
		b._update_hud()
		var hp9: String = ""
		for lbl in b._rune_bar.find_children("*", "Label", true, false):
			if str((lbl as Label).text).contains("체력"):
				hp9 = str((lbl as Label).text)
		_check(hp9 == "체력 45% · 450 / 1000", "rune bar shows 45%% · 450 / 1000 at 9 lives (got '%s')" % hp9)
		b.lives = 20
		b._update_hud()
		_check(b._rune_bar.offset_top == -148.0 - 58.0 and b._rune_bar.offset_bottom == -148.0 + 8.0,
			"rune bar sits just above the 148px bar, overlapping 8px (got %.0f/%.0f)" % [b._rune_bar.offset_top, b._rune_bar.offset_bottom])
	# 3. No top-bar lives label (lives moved to the rune bar).
	var lives_found: bool = false
	for lbl in b._hud_top_panel.find_children("*", "Label", true, false):
		if str((lbl as Label).text).begins_with("생명"):
			lives_found = true
	_check(not lives_found, "no 생명 label left in the top bar")
	# Gold readout is the first top-bar readout now (2026-12-03
	# currency cleanup: 마력석/강화석 labels removed, 금화·진화석 only).
	_check(b._gold_label != null and str(b._gold_label.text).begins_with("금화"), "gold readout present in top bar (got '%s')" % ("" if b._gold_label == null else str(b._gold_label.text)))
	var stray_currency: bool = false
	for lbl in b._hud_top_bar.find_children("*", "Label", true, false):
		if str((lbl as Label).text).contains("마력석") or str((lbl as Label).text).contains("강화석"):
			stray_currency = true
	_check(not stray_currency, "no 마력석/강화석 label left in the top bar")
	# 4. Corner tiles: 2 per bar, top_level, mouse-ignore, textures loaded.
	# (Use the arrays battle.gd keeps — find_children would also
	# catch the bench art and the round buttons' gear icons.)
	var top_tiles: Array = b._top_bar_gears
	var bot_tiles: Array = b._bottom_bar_gears
	_check(top_tiles.size() == 2, "top bar has 2 corner tiles (got %d)" % top_tiles.size())
	_check(bot_tiles.size() == 2, "bottom bar has 2 corner tiles (got %d)" % bot_tiles.size())
	var tiles_ok: bool = true
	for g in top_tiles + bot_tiles:
		var gr: TextureRect = g as TextureRect
		if gr == null or not gr.top_level or gr.mouse_filter != Control.MOUSE_FILTER_IGNORE or gr.texture == null:
			tiles_ok = false
	_check(tiles_ok, "corner tiles are top_level, mouse-ignore, with textures")
	_check(b._bench_bottom_panel.offset_top == -148.0, "bottom bar is 148px collapsed (got %.0f)" % b._bench_bottom_panel.offset_top)
	_check(b._npc_shortcut_box.offset_top == -234.0 and b._npc_shortcut_box.offset_bottom == -156.0,
		"NPC box sits above the 148px bar (got %.0f/%.0f)" % [b._npc_shortcut_box.offset_top, b._npc_shortcut_box.offset_bottom])
	# Bottom tiles follow the bar edge when it expands.
	b._bench_expand_button.pressed.emit()
	_check(b._bench_bottom_panel.offset_top == -288.0, "bench bar grows to 288px (got %.0f)" % b._bench_bottom_panel.offset_top)
	var tiles_moved: bool = true
	for g in bot_tiles:
		if absf((g as TextureRect).offset_top - (-288.0 - 48.0)) > 0.5:
			tiles_moved = false
	_check(tiles_moved, "bottom tiles move to the expanded bar edge")
	_check(b._rune_bar.offset_top == -288.0 - 58.0, "rune bar moves up with the expanded bar (got %.0f)" % b._rune_bar.offset_top)
	b._bench_expand_button.pressed.emit()
	# 5. Portrait bench cards.
	b.bench.clear()
	b.bench_enhance.clear()
	b.bench_count.clear()
	for tid in ["1-A", "1-C", "1-E", "1-G", "1-B", "1-D", "1-F", "1-H", "2-A", "2-B", "2-J", "2-K", "3-A", "3-B"]:
		b._bench_add(b.data.tower(tid), 0)
	b._bench_add(b.data.tower("1-C"), 0) # x2 stack badge (same stack, still 14 items)
	b._refresh_bench()
	var items: Array = _cards(b)
	_check(items.size() == 14, "bench shows 14 stack items (got %d)" % items.size())
	var geo_ok: bool = true
	var art_ok: bool = true
	var text_ok: bool = true
	var detail: String = ""
	for item in items:
		var card: PanelContainer = item as PanelContainer
		var min_sz: Vector2 = card.get_combined_minimum_size()
		# NOTE: headless font metrics are fiction (the dummy
		# renderer inflates NotoSansKR lines ~3x), so the height
		# is only range-checked here; the REAL geometry (label
		# rects, no name/sub overlap) is verified under Xvfb by
		# the shot run + bench_geo_probe.
		if absf(min_sz.x - 100.0) > 1.5 or min_sz.y < 100.0 or min_sz.y > 175.0:
			geo_ok = false
			detail = "card min %s" % str(min_sz)
		var ct: Dictionary = _card_texts(card)
		if ct["art"] == null:
			art_ok = false
			detail = "no art on " + str(ct["name"])
		if ct["art_box"] != Vector2(84, 84):
			geo_ok = false
			detail = "art box not 84x84 on " + str(ct["name"])
		# Name/sub labels must fit the 84px inner width.
		for lbl in card.find_children("*", "Label", true, false):
			var t: String = str((lbl as Label).text)
			if t.begins_with("×"):
				continue
			if (lbl as Label).get_minimum_size().x > 84.5:
				text_ok = false
				detail = "label '%s' min width %.0f > 84" % [t, (lbl as Label).get_minimum_size().x]
	_check(geo_ok, "bench cards are portrait ~100 wide with 84x84 art, height in range (%s)" % detail)
	_check(art_ok, "every bench card shows its illustration (incl. new 1-G/1-H/2-J/2-K)")
	_check(text_ok, "name/sub text fits inside the card frame (%s)" % detail)
	# The four cards from the user's screenshot, by name.
	var want := {"마력 수정": false, "서리 정령": false, "강철 톱니": false, "녹슨 태엽": false}
	for item in items:
		var ct: Dictionary = _card_texts(item as PanelContainer)
		if want.has(str(ct["name"])):
			want[str(ct["name"])] = ct["art"] != null
	var missing: Array = []
	for k in want.keys():
		if not want[k]:
			missing.append(k)
	_check(missing.is_empty(), "screenshot cards 1-C/1-E/1-G/1-A all show art (missing: %s)" % str(missing))
	# 6. Floater fix: enemy dies with floaters attached, then tick.
	b._spawn_enemy("e-s1-tank")
	await get_tree().process_frame
	var target: Enemy = null
	for e in b.enemies:
		if is_instance_valid(e) and e.alive:
			target = e
			break
	_check(target != null, "tank spawns for floater-death test")
	if target != null:
		target.take_damage(10.0, "physical", b.data.tower("1-A"), true)
		var fcount: int = b._floaters.size()
		_check(fcount > 0, "damage spawns a floater (got %d)" % fcount)
		var fnode: Node = null
		var fy: float = 0.0
		if fcount > 0:
			fnode = b._floaters[0]["node"] as Node
			fy = (fnode as Label3D).position.y if fnode is Label3D else 0.0
		target.take_damage(99999.0, "physical", b.data.tower("1-A"), true)
		_check(not target.alive, "tank dies from the lethal hit")
		# Tick floaters 30 times past the death — the old code threw
		# "Trying to cast a freed object" every frame here.
		for i in range(30):
			b._tick_floaters(0.1)
		_check(b._floaters.size() <= fcount, "floaters tick after death without stalling (left %d of %d)" % [b._floaters.size(), fcount])
		if fnode != null and is_instance_valid(fnode):
			_check((fnode as Label3D).position.y > fy, "floater keeps rising from the last position after death")
	# Draw calls: informational only (Steam — no mobile 200 gate).
	var est: Dictionary = b.estimate_draw_calls()
	print("[drawcalls] fix-round probe estimate: base=%d shadow=%d total=%d" % [int(est["base"]), int(est["shadow"]), int(est["total"])])
