extends Node
## Independent render verification (2026-12-02, gold-on-death round).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/gold_death_verify.tscn
## Verifies the end-to-end death flow with REAL renders:
##  * battle starts at 1.5x (FF cycles 1.5 -> 3 -> 1.5, play = 1x)
##  * S1 map 16x17, path 61, core (15,16), 211 slot cells
##  * flood queue 500 + 1 final boss last, elites mixed in, boss
##    moveSpeed 1.0 = basic 1.0
##  * kill gold banks per kill (7 basic + 1 boss = 9 gold)
##  * a mob reaching the core with lives=1 triggers the real
##    _show_game_over: title "게임결과 실패", text
##    "얻은 금화: 9" (강화석은 조용히 +2 쌓이지만 화면에 안 보임,
##    2026-12-03 currency cleanup), fail buttons 업그레이드/나가기
##  * the game-over 업그레이드 flag path opens the lobby straight
##    into the 업그레이드 (skill-tree) window showing "금화: 109"
##    (= 100 baseline + 9 run gold, == saved GameState.gold)
##  * fresh-state skill tree: 34 node buttons visible, locked ones
##    blinded ("잠김")
##  * T2 capacity cap via GameState: 2-A max 2 units, capacity Lv2 blocked
## Captures into ~/workspace/battle-verification/:
##   gold_death_gameover.png, gold_death_lobby_upgrade.png,
##   gold_death_skill_tree_blind.png
## Prints GOLD_DEATH_VERIFY_OK / FAIL. The GameState save is
## snapshotted and restored on exit.
## NOTE: the literal change_scene_to_file call inside
## _on_gameover_upgrade_pressed is NOT executed here (it would free
## this probe scene); instead the flag it sets
## (GameState.open_upgrade_on_lobby) is set exactly as the handler
## does and the lobby is instantiated directly, exercising the
## lobby's real _ready auto-open path.

const OUT_DIR := "/home/hatch/workspace/battle-verification"

var _failures: Array = []
var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _busy: bool = false # _process re-enters while a step awaits; guard it


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("GOLD_DEATH_VERIFY_OK")
		get_tree().quit(0)
	else:
		print("GOLD_DEATH_VERIFY_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _snapshot() -> void:
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(true),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"evo_stages": _gs.evo_stone_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
		"save_text": FileAccess.get_file_as_string(GameState.SAVE_PATH) if FileAccess.file_exists(GameState.SAVE_PATH) else "",
	}


func _restore() -> void:
	if _snap.is_empty() or _gs == null:
		return
	Engine.time_scale = 1.0
	_gs.skill_unlocked = (_snap["unlocked"] as Dictionary).duplicate(true)
	_gs.skill_upgrades = (_snap["upgrades"] as Dictionary).duplicate(true)
	_gs.evolution_stones = int(_snap["stones"])
	_gs.gold = int(_snap["gold"])
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.evo_stone_stages = (_snap["evo_stages"] as Array).duplicate()
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.selected_stage = str(_snap["selected"])
	_gs.open_upgrade_on_lobby = false
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)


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
	print("[capture] saved %s err=%d" % [path, err])
	return err == OK


func _kill_direct(b: Battle, enemy_id: String) -> void:
	var e := Enemy.new()
	e.setup(b.data.enemy(enemy_id), b.path_world, 1.0, 1.0)
	b._on_enemy_died(e)


func _find_button_text(root: Node, text: String) -> Button:
	for n in root.get_children():
		if n is Button and (n as Button).text == text:
			return n as Button
		var found: Button = _find_button_text(n, text)
		if found != null:
			return found
	return null


## Icon button (_make_icon_button): a Control root holding a
## TextureRect icon, a Label with the text, and a transparent
## Button (the Button itself carries no text).
func _find_icon_button(root: Node, text: String) -> Control:
	for n in root.get_children():
		if n is Control:
			var has_label: bool = false
			var has_btn: bool = false
			for c in n.get_children():
				if c is Label and (c as Label).text == text:
					has_label = true
				if c is Button:
					has_btn = true
			if has_label and has_btn:
				return n as Control
		var found: Control = _find_icon_button(n, text)
		if found != null:
			return found
	return null


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("GOLD_DEATH_VERIFY_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snapshot()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	# Known baseline: 100 gold, 2 stones, only 1-A unlocked.
	_gs.skill_unlocked = {"1-A": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 2
	_gs.gold = 100
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.open_upgrade_on_lobby = false
	_gs.save_game()

	# --- Capacity tier cap (GameState level, no battle needed) ---
	_gs.skill_unlocked["2-A"] = true
	_gs.skill_upgrades["2-A"] = {"power": 3, "middle": 3, "capacity": 1}
	_check(_gs.tower_max_units("2-A") == 2, "T2 cap: 2-A max 2 units (got %d)" % _gs.tower_max_units("2-A"))
	_check(not _gs.can_upgrade_track("2-A", "capacity"), "T2 cap: 2-A capacity Lv2 blocked")
	_gs.skill_upgrades["1-A"] = {"power": 0, "middle": 0, "capacity": 3}
	_check(_gs.tower_max_units("1-A") == 3, "T1 cap: 1-A max 3 units (got %d)" % _gs.tower_max_units("1-A"))
	# Back to the battle baseline (1-A unlocked, no upgrades).
	_gs.skill_unlocked = {"1-A": true}
	_gs.skill_upgrades = {}
	_gs.save_game()

	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	_step = 0


func _process(_delta: float) -> void:
	if _busy:
		return
	_busy = true
	match _step:
		0:
			_step = 1
			_busy = false
		1:
			var b: Battle = _battle
			# --- Speed: default 1.5x, FF cycles 1.5 -> 3 -> 1.5, play = 1x ---
			_check(is_equal_approx(b.speed_level, 1.5), "default speed 1.5x (got %.2f)" % b.speed_level)
			_check(is_equal_approx(Engine.time_scale, 1.5), "Engine.time_scale 1.5 at battle start (got %.2f)" % Engine.time_scale)
			b._on_ff_pressed()
			_check(is_equal_approx(b.speed_level, 3.0) and is_equal_approx(Engine.time_scale, 3.0), "FF: 1.5 -> 3.0 (max)")
			b._on_ff_pressed()
			_check(is_equal_approx(b.speed_level, 1.5), "FF: 3.0 -> 1.5 (cycles back, never above 3)")
			b._on_play_pressed()
			_check(is_equal_approx(b.speed_level, 1.0), "play = 1.0x")
			b._on_ff_pressed()
			_check(is_equal_approx(b.speed_level, 1.5), "FF from 1.0 -> 1.5 (default)")
			# --- Map: 16x17, path 61, core (15,16), slots 211 ---
			_check(b.cols == 16 and b.rows == 17, "S1 grid 16x17 (got %dx%d)" % [b.cols, b.rows])
			_check(b.path_world.size() == 61, "S1 path 61 cells (got %d)" % b.path_world.size())
			_check(b.core_cell == Vector2i(15, 16), "S1 core at (15,16) (got %s)" % str(b.core_cell))
			var slots: int = 0
			for y in range(b.rows):
				for x in range(b.cols):
					if b.is_slot_cell(Vector2i(x, y)):
						slots += 1
			_check(slots == 211, "S1 slots 211 (counted %d)" % slots)
			_check(int(b.stage.get("slotCount", 0)) == 211, "stages.json slotCount 211")
			# --- Boss speed: def moveSpeed 1.0 = basic 1.0 ---
			_check(is_equal_approx(float(b.data.enemy("e-s1-boss-10").get("moveSpeed", 0.0)), 1.0), "boss def moveSpeed 1.0")
			_check(is_equal_approx(float(b.data.enemy("e-s1-basic").get("moveSpeed", 0.0)), 1.0), "basic def moveSpeed 1.0")
			# --- Flood queue: start, then inspect ---
			b.start_wave(0)
			_check(b.phase == "fighting", "flood started")
			_check(b._build_closed, "start closes build")
			_check(b._flood_total == 500, "flood total 500 (got %d)" % b._flood_total)
			_check(b.spawn_events.size() == 501, "flood queue 500 mobs + 1 boss (got %d)" % b.spawn_events.size())
			var elites: int = 0
			for ev in b.spawn_events:
				if str(ev.get("enemyId", "")).contains("elite"):
					elites += 1
			_check(elites > 0, "elites mixed into the flood (got %d elite events)" % elites)
			print("[flood] elites in queue: %d / 500" % elites)
			var last_ev: Dictionary = b.spawn_events[b.spawn_events.size() - 1]
			_check(str(last_ev.get("enemyId", "")) == "e-s1-boss-10", "boss is the LAST spawn (got %s)" % str(last_ev.get("enemyId", "")))
			# --- Kill gold: 7 basic + 1 final boss = 9 gold banked ---
			var gold_before: int = int(_gs.gold)
			for i in range(7):
				_kill_direct(b, "e-s1-basic")
			_kill_direct(b, "e-s1-boss-10")
			_check(b._run_gold_earned == 9, "run gold earned 9 (got %d)" % b._run_gold_earned)
			_check(int(_gs.gold) == gold_before + 9, "GameState gold banked per kill: %d -> %d" % [gold_before, int(_gs.gold)])
			_check(b.enhance_stones == 2, "final boss still grants 2 강화석 silently (got %d)" % b.enhance_stones)
			_check(b._run_evo_stones_earned == 0, "run evo stones 0 on a failed run (got %d)" % b._run_evo_stones_earned)
			# --- Death via the real path: a mob reaches the core at lives=1 ---
			b.lives = 1
			b._spawn_enemy("e-s1-basic")
			var leaker: Enemy = null
			for e in b.enemies:
				if str(e.def.get("id", "")) == "e-s1-basic":
					leaker = e
					break
			_check(leaker != null, "leaker spawned for the death trigger")
			if leaker != null:
				b._on_enemy_reached_core(leaker)
			_check(b.phase == "lost", "phase lost after core falls (got %s)" % b.phase)
			_check(b._overlay.visible, "game-over overlay visible")
			_check(str(b._overlay_title.text) == "게임결과 실패", "game-over title '게임결과 실패' (got '%s')" % str(b._overlay_title.text))
			_check(str(b._overlay_text.text).contains("얻은 금화: 9"), "game-over text shows 얻은 금화: 9 (got '%s')" % str(b._overlay_text.text).replace("\n", " / "))
			_check(not str(b._overlay_text.text).contains("강화석"), "game-over text shows NO 강화석 line (got '%s')" % str(b._overlay_text.text).replace("\n", " / "))
			_check(not str(b._overlay_text.text).contains("진화석"), "game-over text shows NO 진화석 line (0 earned)")
			_check(b._overlay_upgrade_btn != null and b._overlay_upgrade_btn.visible and str(b._overlay_upgrade_btn.text) == "업그레이드", "fail button 업그레이드 visible")
			_check(b._overlay_exit_btn != null and b._overlay_exit_btn.visible and str(b._overlay_exit_btn.text) == "나가기", "fail button 나가기 visible")
			_check(b._overlay_restart_btn == null or not b._overlay_restart_btn.visible, "win button 다시 시작 hidden on fail")
			_check(b._overlay_lobby_btn == null or not b._overlay_lobby_btn.visible, "win button 로비로 hidden on fail")
			_step = 2
			_busy = false
		2:
			# Let the overlay render a few frames, then capture.
			await get_tree().process_frame
			await get_tree().process_frame
			await get_tree().process_frame
			_check(_capture(OUT_DIR + "/gold_death_gameover.png"), "captured gold_death_gameover.png")
			print("[gameover] title='%s' text='%s' | GameState gold=%d (baseline 100 + run 9 = 109)" % [
				_battle._overlay_title.text, str(_battle._overlay_text.text).replace("\n", " / "), int(_gs.gold)])
			_check(int(_gs.gold) == 109, "saved gold after death = 109 (got %d)" % int(_gs.gold))
			# Game-over 업그레이드 path: set the flag exactly as
			# _on_gameover_upgrade_pressed does, then instantiate
			# the lobby (its _ready auto-opens the upgrade window).
			_gs.open_upgrade_on_lobby = true
			_battle.queue_free()
			_battle = null
			var packed_l: PackedScene = load("res://scenes/lobby.tscn")
			_check(packed_l != null, "lobby scene loads")
			var lobby: Control = packed_l.instantiate()
			add_child(lobby)
			set_meta("lobby", lobby)
			_step = 3
			_busy = false
		3:
			await get_tree().process_frame
			await get_tree().process_frame
			await get_tree().process_frame
			var lobby: Control = get_meta("lobby") as Control
			_check(lobby != null, "lobby instantiated")
			if lobby == null:
				_finish()
				return
			_check(bool(lobby.get("_skill_overlay").visible), "lobby auto-opened the upgrade window (flag path)")
			var gold_label: Label = lobby.get("_skill_gold_label")
			_check(gold_label != null and str(gold_label.text) == "금화: 109", "upgrade window shows 금화: 109 (got '%s')" % str(gold_label.text if gold_label != null else "?"))
			var title_l: Label = null
			for n in (lobby.get("_skill_overlay") as Control).get_children():
				if n is Label and (n as Label).text == "업그레이드":
					title_l = n as Label
			# Title lives deeper in the overlay tree; search recursively.
			if title_l == null:
				title_l = _find_label_text(lobby.get("_skill_overlay"), "업그레이드")
			_check(title_l != null, "skill window title is 업그레이드")
			var top_btn: Control = _find_icon_button(lobby, "업그레이드")
			_check(top_btn != null, "lobby top icon button 업그레이드 exists (gear icon + label)")
			_check(_capture(OUT_DIR + "/gold_death_lobby_upgrade.png"), "captured gold_death_lobby_upgrade.png")
			print("[lobby] skill gold label='%s' | GameState gold=%d" % [str(gold_label.text if gold_label != null else "?"), int(_gs.gold)])
			# --- Blind tree, fresh state ---
			lobby.queue_free()
			_gs.skill_unlocked = {}
			_gs.skill_upgrades = {}
			_gs.evolution_stones = 2
			_gs.gold = 0
			_gs.save_game()
			var lobby2: Control = (load("res://scenes/lobby.tscn") as PackedScene).instantiate()
			add_child(lobby2)
			set_meta("lobby2", lobby2)
			_step = 4
			_busy = false
		4:
			await get_tree().process_frame
			await get_tree().process_frame
			var lobby2: Control = get_meta("lobby2") as Control
			lobby2.call("_open_skill_tree")
			await get_tree().process_frame
			await get_tree().process_frame
			var view: Control = lobby2.get("_skill_view")
			_check(view != null, "skill view exists (fresh state)")
			if view != null:
				var btns: Dictionary = view.get("_node_buttons")
				var visible_btns: int = 0
				for b in btns.values():
					if (b as Button).visible:
						visible_btns += 1
				_check(btns.size() == 34, "fresh skill tree has 34 nodes (got %d)" % btns.size())
				_check(visible_btns == 34, "fresh: all 34 nodes VISIBLE (got %d)" % visible_btns)
				var labels: Dictionary = view.get("_node_status_labels")
				var blinded: int = 0
				for l in labels.values():
					if (l as Label).visible and str((l as Label).text).begins_with("잠김"):
						blinded += 1
				_check(blinded > 0, "fresh: locked nodes blinded 잠김 (got %d blinded)" % blinded)
				print("[blind] visible=%d/34 blinded(잠김)=%d" % [visible_btns, blinded])
			_check(_capture(OUT_DIR + "/gold_death_skill_tree_blind.png"), "captured gold_death_skill_tree_blind.png")
			lobby2.queue_free()
			_finish()


func _find_label_text(root: Node, text: String) -> Label:
	for n in root.get_children():
		if n is Label and (n as Label).text == text:
			return n as Label
		var found: Label = _find_label_text(n, text)
		if found != null:
			return found
	return null
