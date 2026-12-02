extends Node
## HUD rework regression probe (2026-11-30).
## Run: godot --headless --path <project> res://tests/hud_rework_probe.tscn
## Checks: no mute button; pause/play/ff icons + behavior; settings
## Button with a real "설정" label; well/merchant shortcut buttons
## (merchant disabled until available); bench expand/collapse;
## bench illustrations (art -> TextureRect, no art -> small 3D);
## floating combat text (damage number, dodge, shield).
## Prints HUD_REWORK_PROBE_OK or HUD_REWORK_PROBE_FAIL.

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
		print("HUD_REWORK_PROBE_OK")
		get_tree().quit(0)
	else:
		print("HUD_REWORK_PROBE_FAIL: %s" % str(_failures))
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


func _all_buttons(n: Node, out: Array) -> void:
	for ch in n.get_children():
		if ch is Button:
			out.append(ch as Button)
		_all_buttons(ch, out)


func _run_checks() -> void:
	var b: Battle = _battle
	# 1. No mute button anywhere in the HUD.
	var btns: Array = []
	_all_buttons(b, btns)
	var mute_found: bool = false
	for btn in btns:
		if str(btn.text).contains("음소거") or str(btn.text).contains("소리"):
			mute_found = true
	_check(not mute_found, "no mute button in the HUD (checked %d buttons)" % btns.size())
	# 2. Speed icon buttons exist and behave.
	_check(b._pause_btn != null and b._play_btn != null and b._ff_btn != null, "pause/play/ff buttons exist")
	_check(b._pause_icon != null and b._play_icon != null and b._ff_icon != null, "speed icons are HudIcon nodes")
	_check(b._pause_icon.kind == "pause" and b._play_icon.kind == "play" and b._ff_icon.kind == "ff", "speed icon kinds pause/play/ff")
	(b._pause_btn.get_meta("button") as Button).pressed.emit()
	_check(b._paused and Engine.time_scale == 0.0, "pause freezes (time_scale 0)")
	(b._play_btn.get_meta("button") as Button).pressed.emit()
	_check(not b._paused and Engine.time_scale == 1.0 and b.speed_level == 1, "play resumes x1")
	(b._ff_btn.get_meta("button") as Button).pressed.emit()
	_check(Engine.time_scale == 2.0 and b.speed_level == 2, "ff goes x2")
	(b._ff_btn.get_meta("button") as Button).pressed.emit()
	_check(Engine.time_scale == 3.0 and b.speed_level == 3, "ff goes x3")
	(b._ff_btn.get_meta("button") as Button).pressed.emit()
	_check(Engine.time_scale == 2.0 and b.speed_level == 2, "ff cycles back to x2")
	(b._play_btn.get_meta("button") as Button).pressed.emit()
	# 2b. HUD shrink (2026-11-30): bars ~10% smaller, HUD text 14px.
	_check(b._pause_btn.custom_minimum_size == Vector2(32, 32), "speed buttons are 32px (got %s)" % str(b._pause_btn.custom_minimum_size))
	_check(b._settings_button.custom_minimum_size == Vector2(94, 32), "settings button is 94x32 (got %s)" % str(b._settings_button.custom_minimum_size))
	_check(b._settings_button.get_theme_font_size("font_size") == 14, "settings label is 14px")
	_check(b._quit_button.get_theme_font_size("font_size") == 14, "quit button is 14px")
	_check(b._mana_label.get_theme_font_size("font_size") == 14, "top-bar readout is 14px")
	_check(b._bench_bottom_panel.offset_top == -148.0, "bottom bar is 148px (got %.0f)" % b._bench_bottom_panel.offset_top)
	_check(b._npc_shortcut_box.offset_top == -234.0 and b._npc_shortcut_box.offset_bottom == -156.0,
		"NPC box sits just above the 148px bar (got %.0f/%.0f)" % [b._npc_shortcut_box.offset_top, b._npc_shortcut_box.offset_bottom])
	# 2c. Bar backgrounds (2026-12-02 frame round — supersedes the
	# 2026-11-30 gear-tile treatment): top and bottom bars share ONE
	# background — the sampled frame interior (#1F1F1F) + brass edge
	# line — with the sliced user-supplied frame textures laid over
	# it (top tab / bottom panel). The gear corner tiles are GONE
	# (the user said the gears hid the UI).
	var top_sb: StyleBoxFlat = b._hud_top_panel.get_theme_stylebox("panel") as StyleBoxFlat
	var bot_sb: StyleBoxFlat = b._bench_bottom_panel.get_theme_stylebox("panel") as StyleBoxFlat
	_check(top_sb != null and bot_sb != null and top_sb.bg_color == Battle.HUD_FRAME_FILL and bot_sb.bg_color == Battle.HUD_FRAME_FILL,
		"both bars use the frame interior fill (#1F1F1F)")
	_check(top_sb != null and bot_sb != null and top_sb.border_color == DesignTokens.BRASS and bot_sb.border_color == DesignTokens.BRASS,
		"both bars have the brass edge line")
	_check(top_sb == bot_sb, "both bars share the SAME stylebox instance")
	# Frame textures: top-level decoration (never eat clicks), top
	# tab 424x46 centered 15px left, bottom panel full width 148 tall.
	var top_frame: TextureRect = b._hud_top_frame as TextureRect
	var bot_frame: TextureRect = b._hud_bottom_frame as TextureRect
	_check(top_frame != null and bot_frame != null, "frame textures exist (top tab + bottom panel)")
	var frames_ok: bool = true
	for f in [top_frame, bot_frame]:
		if f == null or not f.top_level or f.mouse_filter != Control.MOUSE_FILTER_IGNORE or f.texture == null:
			frames_ok = false
	_check(frames_ok, "frame textures are top_level decoration (never eat clicks)")
	_check(top_frame != null and absf(top_frame.size.x - 424.0) < 1.0 and absf(top_frame.size.y - 46.0) < 1.0,
		"top tab is 424x46")
	_check(bot_frame != null and absf(bot_frame.offset_top - (-148.0)) < 0.5,
		"bottom frame sits on the collapsed bar edge (got %.1f)" % (bot_frame.offset_top if bot_frame != null else -999.0))
	# Bottom frame follows the bar edge when it expands (+70px up).
	b._bench_expand_button.pressed.emit()
	_check(bot_frame != null and absf(bot_frame.offset_top - (-218.0)) < 0.5,
		"bottom frame moves to the expanded bar edge (got %.1f)" % (bot_frame.offset_top if bot_frame != null else -999.0))
	b._bench_expand_button.pressed.emit()
	# 3. Settings button: real Button, real "설정" text label, gear icon.
	_check(b._settings_button != null and b._settings_button is Button, "settings button is a Button")
	_check(str(b._settings_button.text) == "설정", "settings button text is 설정 (got '%s')" % str(b._settings_button.text))
	_check(b._settings_button.icon != null, "settings button has the gear icon")
	b._on_settings_pressed()
	_check(b._settings_panel.visible, "settings panel opens from the settings button")
	b._settings_panel.hide_panel()
	# 4. NPC shortcut buttons.
	_check(b._well_button != null and b._merchant_button != null, "well + merchant shortcut buttons exist")
	_check(not b._well_button.disabled, "well button always enabled")
	_check(b._merchant_button.disabled, "merchant button disabled while merchant is away")
	b.merchant_available = true
	b._update_hud()
	_check(not b._merchant_button.disabled, "merchant button enabled once merchant is available")
	b._merchant_button.pressed.emit()
	_check(b._merchant_panel.visible, "merchant button opens the shop (click only, never auto)")
	b._merchant_panel.visible = false
	b._well_button.pressed.emit()
	_check(b._well_panel.visible, "well button opens the well panel")
	b._well_panel.visible = false
	b.merchant_available = false
	b._update_hud()
	# 5. Bench expand / collapse.
	_check(b._bench_expand_button != null, "bench expand button exists")
	_check(str(b._bench_expand_button.text) == "펼치기 ▲", "expand button reads 펼치기 ▲ (got '%s')" % str(b._bench_expand_button.text))
	_check(not b._bench_expanded and b._bench_box.columns == 999, "bench starts collapsed, one row (columns 999)")
	b._bench_expand_button.pressed.emit()
	_check(b._bench_expanded and b._bench_box.columns == 7, "bench expands to 2 rows of 7 (columns 7)")
	_check(b._bench_bottom_panel.offset_top == -288.0, "bench bar grows to 288px (got %.0f)" % b._bench_bottom_panel.offset_top)
	_check(b._npc_shortcut_box.offset_top == -374.0, "NPC buttons move up with the bar (got %.0f)" % b._npc_shortcut_box.offset_top)
	b._bench_expand_button.pressed.emit()
	_check(not b._bench_expanded and b._bench_box.columns == 999, "bench collapses back to one row")
	_check(b._bench_bottom_panel.offset_top == -148.0, "bench bar back to 148px")
	# 6. Bench illustrations: art -> TextureRect, no art -> small 3D.
	b.bench.clear()
	b.bench_enhance.clear()
	b.bench_count.clear()
	b._bench_add(b.data.tower("1-A"), 0) # has art (t-rust)
	b._bench_add(b.data.tower("1-G"), 0) # new tower, no art yet
	b._refresh_bench()
	var items: Array = []
	for item in b._bench_box.get_children():
		if item is PanelContainer and not item.is_queued_for_deletion():
			items.append(item)
	_check(items.size() == 2, "bench shows 2 stack items (got %d)" % items.size())
	if items.size() == 2:
		# 1-A: mini gallery card — gold frame, illustration TextureRect
		# (full art, fit/contain), name + "N티어 · 원소 · 역할" labels.
		var card0: PanelContainer = items[0] as PanelContainer
		var sb0: StyleBoxFlat = card0.get_theme_stylebox("panel") as StyleBoxFlat
		_check(sb0 != null and sb0.border_color == DesignTokens.BRASS,
			"bench card has the gallery gold frame")
		var art0: TextureRect = null
		var name0: String = ""
		var sub0: String = ""
		for n in card0.find_children("*", "TextureRect", true, false):
			if (n as TextureRect).texture != null:
				art0 = n as TextureRect
		for lbl in card0.find_children("*", "Label", true, false):
			var t: String = str((lbl as Label).text)
			if t.contains(" · "):
				sub0 = t
			elif not t.begins_with("×"):
				name0 = t
		_check(art0 != null, "1-A bench card shows the illustration TextureRect")
		_check(art0 != null and art0.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED,
			"bench illustration is fit/contain (whole artwork visible)")
		_check(name0 == "녹슨 태엽", "bench card name is the tower name (got '%s')" % name0)
		_check(sub0 == "커먼 · 물리 · 공격", "bench card grade/role line matches the gallery (got '%s')" % sub0)
		_check(card0.find_children("*", "Button", true, false).is_empty(),
			"bench card has no separate name button (name lives on the card)")
		# 1-G: the illustration round (2026-11-30) gave it art, so
		# it shows the illustration TextureRect like 1-A now.
		var card1: PanelContainer = items[1] as PanelContainer
		var art1: TextureRect = null
		for n in card1.find_children("*", "TextureRect", true, false):
			if (n as TextureRect).texture != null:
				art1 = n as TextureRect
		_check(art1 != null, "1-G bench card shows its illustration (art added 2026-11-30)")
		for item in items:
			# Mini card: 84 art + 2 + ~18 name + 2 + ~15 sub + 8
			# frame margins = ~129px on the real renderer, inside
			# the 148px bar (136 inner). Headless numbers are
			# fiction (dummy renderer inflates NotoSansKR lines),
			# so this is a range check only; the real geometry is
			# verified under Xvfb by the fix-round shot run.
			_check((item as PanelContainer).get_combined_minimum_size().y <= 175.0,
				"bench card fits the 148px bar (headless min height %.0f)" % (item as PanelContainer).get_combined_minimum_size().y)
	# 7. Floating combat text.
	b._spawn_enemy("e-s1-tank")
	await get_tree().process_frame
	var target: Enemy = null
	for e in b.enemies:
		if is_instance_valid(e) and e.alive:
			target = e
			break
	_check(target != null, "tank spawns for floater test")
	if target != null:
		var before: int = b._floaters.size()
		target.take_damage(10.0, "physical", b.data.tower("1-A"), true)
		_check(b._floaters.size() > before, "damage spawns a floater (was %d, now %d)" % [before, b._floaters.size()])
		var floater_text: String = ""
		if b._floaters.size() > before:
			floater_text = str((b._floaters[b._floaters.size() - 1]["node"] as Label3D).text)
			# 1-A has critChance 0.092: a crit doubles the 10 damage to 20,
		# so the floater reads "20" on ~9% of runs (pre-existing RNG
		# flake — the damage/crit/floater code is untouched by this
		# round). Accept the crit value too.
		_check(floater_text == "10" or floater_text == "20" or floater_text == "회피", "floater shows the damage number or 회피 (got '%s')" % floater_text)
		# Shield: absorb everything -> "보호막" floater.
		target.shield_pool = 50.0
		target.take_damage(10.0, "physical", b.data.tower("1-A"), true)
		var shield_seen: bool = false
		for f in b._floaters:
			if is_instance_valid(f["node"]) and str((f["node"] as Label3D).text) == "보호막":
				shield_seen = true
		_check(shield_seen, "full shield absorb shows 보호막")
		# Dodge: fast enemy, 1-damage hits, heal between hits.
		b._spawn_enemy("e-s1-fast")
		await get_tree().process_frame
		var fast: Enemy = null
		for e in b.enemies:
			if is_instance_valid(e) and e.alive and str(e.def.get("id", "")) == "e-s1-fast":
				fast = e
				break
		var dodge_seen: bool = false
		if fast != null:
			for i in range(40):
				if not is_instance_valid(fast) or not fast.alive:
					break
				fast.hp = fast.max_hp
				fast.take_damage(1.0, "physical", b.data.tower("1-A"), true)
				for f in b._floaters:
					if is_instance_valid(f["node"]) and str((f["node"] as Label3D).text) == "회피":
						dodge_seen = true
				if dodge_seen:
					break
		_check(dodge_seen, "dodge shows 회피 (fast enemy, up to 40 hits)")
		# Lifetime: floaters expire after ~0.9s of game time.
		b._tick_floaters(1.0)
		_check(b._floaters.is_empty(), "floaters expire after their lifetime")
	# Draw calls: informational only (Steam — no mobile 200 gate).
	var est: Dictionary = b.estimate_draw_calls()
	print("[drawcalls] HUD rework probe estimate: base=%d shadow=%d total=%d" % [int(est["base"]), int(est["shadow"]), int(est["total"])])
