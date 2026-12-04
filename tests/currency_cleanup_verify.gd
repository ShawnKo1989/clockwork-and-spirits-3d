extends Node
## Currency-cleanup verification (2026-12-03).
## Run headless for the assertions:
##   ~/godot/godot --headless --path <project> res://tests/currency_cleanup_verify.tscn
## Run under Xvfb for the real-game renders (same run also asserts):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/currency_cleanup_verify.tscn
## Checks:
##  * HUD shows 금화 + 진화석 only — no 마력석/강화석 label anywhere
##    in the top bar; the deleted _mana_label/_enhance_label vars
##    are gone (b.get() returns null).
##  * Tower panel is info-only: selecting a placed tower shows
##    name "(grade)" with no 강화 suffix and only a 닫기 button
##    (no 강화, no 판매).
##  * Game-over screen shows 금화 (+진화석 when earned) and NO
##    강화석 line, while enhance_stones still accrues silently
##    on a final-boss kill (+2) with no message.
##  * Mob info panel reward line is gold-only.
##  * 마력석 grant still accrues silently (_note_direct_kill) with
##    no message; tower tooltip lines carry no 마력석.
## Captures (Xvfb only; skipped silently when headless):
##   ~/workspace/currency-cleanup-verification/
##     hud_top_bar.png, tower_panel_info_only.png, gameover.png
## Prints CURRENCY_CLEANUP_VERIFY_OK / FAIL. GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/currency-cleanup-verification"

var _failures: Array = []
var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("CURRENCY_CLEANUP_VERIFY_OK")
		get_tree().quit(0)
	else:
		print("CURRENCY_CLEANUP_VERIFY_FAIL: %s" % str(_failures))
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


func _place_direct(b: Battle, tower_id: String) -> Vector2i:
	b.placing_def = b.data.tower(tower_id)
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				if b._place_tower_at(cell):
					return cell
				return Vector2i(-1, -1)
	return Vector2i(-1, -1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("CURRENCY_CLEANUP_VERIFY_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snapshot()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_gs.skill_unlocked = {"1-A": true, "H-1": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 2
	_gs.gold = 100
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.open_upgrade_on_lobby = false
	_gs.save_game()

	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await _run_checks()
	_finish()


func _run_checks() -> void:
	var b: Battle = _battle
	# --- 1. HUD: 금화·진화석 only ---
	b._update_hud()
	_check(b._gold_label != null and str(b._gold_label.text).begins_with("금화"), "HUD gold label present (got '%s')" % ("" if b._gold_label == null else str(b._gold_label.text)))
	_check(b._evo_label != null and str(b._evo_label.text).begins_with("진화석"), "HUD evo label present (got '%s')" % ("" if b._evo_label == null else str(b._evo_label.text)))
	_check(b.get("_mana_label") == null, "deleted _mana_label var is gone")
	_check(b.get("_enhance_label") == null, "deleted _enhance_label var is gone")
	var stray: bool = false
	var stray_text: String = ""
	for lbl in b._hud_top_bar.find_children("*", "Label", true, false):
		var t: String = str((lbl as Label).text)
		if t.contains("마력석") or t.contains("강화석"):
			stray = true
			stray_text = t
	_check(not stray, "no 마력석/강화석 label in the top bar (stray '%s')" % stray_text)
	await get_tree().process_frame
	await get_tree().process_frame
	_capture(OUT_DIR + "/hud_top_bar.png")

	# --- 2. Tower panel: info-only ---
	var cell: Vector2i = _place_direct(b, "1-A")
	_check(cell != Vector2i(-1, -1), "1-A placed for panel test")
	var tower: Tower = b.field[cell]
	b._select_tower(tower)
	_check(b._select_panel != null and b._select_panel.visible, "tower panel visible on select")
	_check(not str(b._select_name.text).contains("강화"), "panel name has no 강화 suffix (got '%s')" % str(b._select_name.text))
	_check(str(b._select_name.text).contains("(") and str(b._select_name.text).contains(")"), "panel name keeps 'Name (grade)' form (got '%s')" % str(b._select_name.text))
	var panel_btns: Array = []
	for btn in b._select_panel.find_children("*", "Button", true, false):
		panel_btns.append(str((btn as Button).text))
	_check(panel_btns == ["닫기"], "tower panel has only 닫기 (got %s)" % str(panel_btns))
	_check(b.get("_enhance_button") == null, "deleted _enhance_button var is gone")
	_check(b.get("_sell_button") == null, "deleted _sell_button var is gone")
	_check(not b.has_method("_on_enhance_pressed"), "deleted _on_enhance_pressed is gone")
	_check(not b.has_method("_on_sell_pressed"), "deleted _on_sell_pressed is gone")
	_check(not b.has_method("_sell_refund"), "deleted _sell_refund is gone")
	await get_tree().process_frame
	await get_tree().process_frame
	_capture(OUT_DIR + "/tower_panel_info_only.png")
	b._deselect()

	# --- 3. Mob info panel: gold-only reward line ---
	var e := Enemy.new()
	e.setup(b.data.enemy("e-s1-basic"), b.path_world, 1.0, 1.0)
	b._selected_enemy = e
	b._refresh_enemy_info()
	var enemy_text: String = str(b._enemy_stats.text)
	_check(enemy_text.contains("처치 보상: 골드"), "mob panel reward line starts with gold (got '%s')" % enemy_text.replace("\n", " / "))
	_check(not enemy_text.contains("마력석") and not enemy_text.contains("강화석"), "mob panel reward line has no 마력석/강화석")
	e.queue_free()
	b._selected_enemy = null

	# --- 4. Silent accrual: 마력석 grant, no message ---
	var mana_before: int = b.mana
	var victim := Enemy.new()
	victim.setup(b.data.enemy("e-s1-basic"), b.path_world, 1.0, 1.0)
	victim.alive = false
	var grant_def: Dictionary = {"id": "probe", "name": "프로브", "killResourceEvery": 1, "killResourceAmount": 5}
	b._note_direct_kill(grant_def, victim)
	_check(b.mana == mana_before + 5, "마력석 still accrues silently (+5: %d -> %d)" % [mana_before, b.mana])
	_check(not str(b._message_label.text).contains("마력석"), "no 마력석 message after silent grant")
	victim.queue_free()

	# --- 5. Tooltip: no 마력석 lines ---
	var h1: Dictionary = b.data.tower("H-1")
	var tip: String = b._tower_stats_text(h1, 0)
	_check(not tip.contains("마력석"), "H-1 tooltip has no 마력석 line")
	var h1_wave: Dictionary = h1.duplicate(true)
	h1_wave["resourcePerWave"] = 3
	_check(not b._tower_stats_text(h1_wave, 0).contains("마력석"), "resourcePerWave tooltip has no 마력석 line")

	# --- 6. Boss kill: 강화석 accrues silently, no message ---
	b.enhance_stones = 0
	b._run_gold_earned = 0
	var boss := Enemy.new()
	boss.setup(b.data.enemy("e-s1-boss-10"), b.path_world, 1.0, 1.0)
	b._on_enemy_died(boss)
	_check(b.enhance_stones == 2, "final boss still grants 2 강화석 silently (got %d)" % b.enhance_stones)
	_check(b._final_boss_dead, "final-boss flag still set (is_final kept)")
	_check(not str(b._message_label.text).contains("강화석"), "no 강화석 message after boss kill")

	# --- 7. Game over: 금화 only, no 강화석 line ---
	b._run_gold_earned = 9
	b._show_game_over("핵이 함락되었습니다")
	_check(b._overlay.visible, "game-over overlay visible")
	_check(str(b._overlay_title.text) == "게임결과 실패", "game-over title (got '%s')" % str(b._overlay_title.text))
	_check(str(b._overlay_text.text).contains("얻은 금화: 9"), "game-over shows 얻은 금화: 9 (got '%s')" % str(b._overlay_text.text).replace("\n", " / "))
	_check(not str(b._overlay_text.text).contains("강화석"), "game-over shows NO 강화석 line")
	await get_tree().process_frame
	await get_tree().process_frame
	_capture(OUT_DIR + "/gameover.png")
