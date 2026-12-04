extends Node
## Skill-reset verification (2026-12-03).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/skill_reset_probe.tscn
## Verifies the 스킬 초기화 button end to end:
##  * GameState level: seed a spent state (2 towers unlocked,
##    4 upgrade levels, 2 passives bought) via the real spend
##    APIs; skill_reset_refund() returns exactly what was spent
##    (gold 6120 = upgrades 3720 + passives 2400, stones 2);
##    reset_skill_tree() refunds it, clears unlocks/upgrades/
##    passives, saves, and leaves cleared_stages /
##    evo_stone_stages / tier_upgrades / obtained_towers /
##    discovered_recipes untouched; a save reload (load_save)
##    keeps the reset state; a tower can be unlocked again
##    after the reset.
##  * Render level: the fullscreen upgrade window shows the
##    "스킬 초기화" button in the header left of
##    "로비로 돌아가기"; pressing it opens the confirm dialog
##    with the refund amounts; confirming refunds the gold /
##    stones, clears the tree, hides the dialog and disables
##    the button (nothing left to reset); closing the window
##    hides a still-open dialog.
## Captures into ~/workspace/skill-tree-verification/:
##   skill_reset_button.png   header with 스킬 초기화 (spent state)
##   skill_reset_confirm.png  confirm dialog with refund amounts
## Prints SKILL_RESET_PROBE_OK / FAIL. The GameState save is
## snapshotted and restored on exit.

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
		print("SKILL_RESET_PROBE_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(true),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"passives": _gs.passive_unlocked.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"evo_stages": _gs.evo_stone_stages.duplicate(),
		"tier": _gs.tier_upgrades.duplicate(true),
		"obtained": _gs.obtained_towers.duplicate(true),
		"recipes": _gs.discovered_recipes.duplicate(true),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
		"save_text": FileAccess.get_file_as_string(GameState.SAVE_PATH) if FileAccess.file_exists(GameState.SAVE_PATH) else "",
	}
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	# --- Seed a spent state via the real spend APIs ---
	# Baseline: 5000 gold, 2 stones held, stage-1 cleared
	# (its one-time stone already claimed), a tier upgrade and a
	# gallery/obtained entry that the reset must NOT touch.
	_gs.skill_unlocked = {}
	_gs.skill_upgrades = {}
	_gs.passive_unlocked = {}
	_gs.evolution_stones = 2
	_gs.gold = 5000
	_gs.cleared_stages = ["stage-1"]
	_gs.evo_stone_stages = ["stage-1"]
	_gs.tier_upgrades = {"attack": [2, 0, 0, 0, 0, 0], "speed": [0, 0, 0, 0, 0, 0]}
	_gs.obtained_towers = {"1-A": true}
	_gs.discovered_recipes = {"r-x": true}
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.save_game()
	_check(_gs.unlock_tower("1-D"), "seed: unlock 1-D (T1, lane-first)")
	_check(_gs.unlock_tower("1-A"), "seed: unlock 1-A (T1, lane-first)")
	_check(_gs.upgrade_track("1-D", "power"), "seed: 1-D power Lv1 (600)")
	_check(_gs.upgrade_track("1-D", "power"), "seed: 1-D power Lv2 (720)")
	_check(_gs.upgrade_track("1-D", "middle"), "seed: 1-D middle Lv1 (600)")
	_check(_gs.upgrade_track("1-D", "capacity"), "seed: 1-D capacity Lv1 (1200, 2x)")
	_check(_gs.upgrade_track("1-A", "power"), "seed: 1-A power Lv1 (600)")
	# Passives have no purchase path yet — set the dict directly,
	# exactly as the purchase round will (P-HP-25 1300 + winged 1100).
	_gs.passive_unlocked = {"P-HP-25": true, "P-SPAWN-WINGED": true}
	_gs.save_game()
	_check(int(_gs.gold) == 1280, "seed: gold 5000 - 3720 upgrades = 1280 (got %d)" % int(_gs.gold))
	_check(int(_gs.evolution_stones) == 0, "seed: stones 2 - 2 unlocks = 0 (got %d)" % int(_gs.evolution_stones))

	# --- Refund calculation (pure, changes nothing) ---
	var refund: Dictionary = _gs.skill_reset_refund()
	print("[refund] %s" % str(refund))
	_check(int(refund["gold"]) == 6120, "refund gold 6120 = upgrades 3720 + passives 2400 (got %d)" % int(refund["gold"]))
	_check(int(refund["stones"]) == 2, "refund stones 2 (got %d)" % int(refund["stones"]))
	_check(int(refund["towers"]) == 2, "refund towers 2 (got %d)" % int(refund["towers"]))
	_check(int(refund["upgrade_levels"]) == 5, "refund upgrade levels 5 (got %d)" % int(refund["upgrade_levels"]))
	_check(int(refund["passives"]) == 2, "refund passives 2 (got %d)" % int(refund["passives"]))
	_check(int(_gs.gold) == 1280 and int(_gs.evolution_stones) == 0, "refund calc is pure (no state change)")

	# --- Reset: refund + clear + save, nothing else touched ---
	var done: Dictionary = _gs.reset_skill_tree()
	_check(int(done["gold"]) == 6120 and int(done["stones"]) == 2, "reset returns the same refund")
	_check(int(_gs.gold) == 7400, "reset: gold 1280 + 6120 = 7400 (got %d)" % int(_gs.gold))
	_check(int(_gs.evolution_stones) == 2, "reset: stones 0 + 2 = 2 = seeded stones (got %d)" % int(_gs.evolution_stones))
	_check(_gs.skill_unlocked.is_empty(), "reset: no towers unlocked")
	_check(_gs.skill_upgrades.is_empty(), "reset: no upgrades left")
	_check(_gs.passive_unlocked.is_empty(), "reset: no passives left")
	_check(not _gs.is_tower_unlocked("1-D") and not _gs.is_passive_unlocked("P-HP-25"), "reset: 1-D + P-HP-25 read as locked")
	_check(_gs.cleared_stages == ["stage-1"], "reset keeps cleared_stages %s" % str(_gs.cleared_stages))
	_check(_gs.evo_stone_stages == ["stage-1"], "reset keeps evo_stone_stages %s" % str(_gs.evo_stone_stages))
	_check(int((_gs.tier_upgrades["attack"] as Array)[0]) == 2, "reset keeps tier_upgrades (attack T1 Lv2)")
	_check(_gs.obtained_towers.has("1-A"), "reset keeps obtained_towers")
	_check(_gs.discovered_recipes.has("r-x"), "reset keeps discovered_recipes")
	# Save-file round trip: reload from disk, reset state holds.
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GameState.SAVE_PATH)) as Dictionary
	var st: Dictionary = saved.get("skill_tree", {}) as Dictionary
	_check((st.get("unlocked", []) as Array).is_empty(), "save file: unlocked [] after reset")
	_check((st.get("upgrades", {}) as Dictionary).is_empty(), "save file: upgrades {} after reset")
	_check((st.get("passives", []) as Array).is_empty(), "save file: passives [] after reset")
	_check(int(st.get("gold", -1)) == 7400, "save file: gold 7400 (got %s)" % str(st.get("gold")))
	_check(int(st.get("evolution_stones", -1)) == 2, "save file: stones 2 (got %s)" % str(st.get("evolution_stones")))
	_check((st.get("evo_stone_stages", []) as Array) == ["stage-1"], "save file: evo_stone_stages kept")
	_gs.skill_unlocked = {"X": true}
	_gs.load_save()
	_check(_gs.skill_unlocked.is_empty() and int(_gs.gold) == 7400 and int(_gs.evolution_stones) == 2,
		"load_save round trip keeps the reset state")
	# Re-unlockable after the reset, then reset again to be empty.
	_check(_gs.unlock_tower("1-D"), "re-unlock 1-D after reset works")
	_check(int(_gs.evolution_stones) == 1, "re-unlock spends 1 stone (2 -> 1)")
	var done2: Dictionary = _gs.reset_skill_tree()
	_check(int(done2["stones"]) == 1 and int(_gs.evolution_stones) == 2, "second reset refunds the re-unlock (stones back to 2)")

	# --- Render: spent state again, then open the lobby window ---
	_check(_gs.unlock_tower("1-D"), "render seed: unlock 1-D")
	_check(_gs.upgrade_track("1-D", "power"), "render seed: 1-D power Lv1 (600 gold)")
	_check(int(_gs.gold) == 6800 and int(_gs.evolution_stones) == 1, "render seed: gold 6800, stones 1")
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("SKILL_RESET_PROBE_FAIL: lobby scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	set_meta("lobby", lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	lobby.call("_open_skill_tree")
	await get_tree().process_frame
	await get_tree().process_frame
	var overlay: Control = lobby.get("_skill_overlay")
	_check(overlay != null and overlay.visible, "skill overlay opens")
	var reset_btn: Button = lobby.get("_skill_reset_button")
	var close_btn: Button = _find_button(lobby, "로비로 돌아가기")
	_check(reset_btn != null, "스킬 초기화 button exists in the header")
	_check(reset_btn != null and reset_btn.visible, "스킬 초기화 button visible")
	_check(reset_btn != null and not reset_btn.disabled, "스킬 초기화 button enabled while skills are spent")
	_check(close_btn != null and reset_btn != null and reset_btn.get_global_rect().get_center().x < close_btn.get_global_rect().get_center().x,
		"스킬 초기화 sits left of 로비로 돌아가기 (reset x=%.0f < close x=%.0f)" % [
			reset_btn.get_global_rect().get_center().x if reset_btn != null else -1.0,
			close_btn.get_global_rect().get_center().x if close_btn != null else -1.0,
		])
	_check(reset_btn != null and reset_btn.get_global_rect().get_center().y < 150.0,
		"스킬 초기화 is in the header row (y=%.0f)" % (reset_btn.get_global_rect().get_center().y if reset_btn != null else -1.0))
	var gold_label: Label = lobby.get("_skill_gold_label")
	_check(gold_label != null and str(gold_label.text) == "금화: 6800", "header shows 금화: 6800 (got '%s')" % str(gold_label.text if gold_label != null else "?"))
	var ok1: bool = _capture(OUT_DIR + "/skill_reset_button.png")

	# --- Press 스킬 초기화 -> confirm dialog with the refund ---
	lobby.call("_on_skill_reset_pressed")
	await get_tree().process_frame
	await get_tree().process_frame
	var dialog: Control = lobby.get("_skill_reset_dialog")
	_check(dialog != null and dialog.visible, "confirm dialog opens on 스킬 초기화")
	var dtext: String = str((lobby.get("_skill_reset_dialog_text") as Label).text) if lobby.get("_skill_reset_dialog_text") != null else ""
	print("[dialog] %s" % dtext.replace("\n", " | "))
	_check("돌려받는 금화: 600" in dtext, "dialog shows refund gold 600")
	_check("돌려받는 진화석: 1" in dtext, "dialog shows refund stones 1")
	_check("해금한 타워 1개" in dtext, "dialog shows tower count 1")
	_check("업그레이드 1레벨" in dtext, "dialog shows upgrade levels 1")
	_check("스테이지 클리어 기록" in dtext, "dialog notes cleared stages are kept")
	var confirm_btn: Button = _find_button(dialog, "초기화하기")
	var cancel_btn: Button = _find_button(dialog, "취소")
	_check(confirm_btn != null and confirm_btn.visible, "dialog has 초기화하기 button")
	_check(cancel_btn != null and cancel_btn.visible, "dialog has 취소 button")
	var ok2: bool = _capture(OUT_DIR + "/skill_reset_confirm.png")

	# --- Cancel path: nothing changes, dialog closes ---
	lobby.call("_on_skill_reset_cancelled")
	await get_tree().process_frame
	_check(not bool(dialog.visible), "취소 hides the dialog")
	_check(int(_gs.gold) == 6800 and _gs.is_tower_unlocked("1-D"), "취소 changes nothing (gold 6800, 1-D still unlocked)")
	lobby.call("_on_skill_reset_pressed")
	await get_tree().process_frame
	_check(bool(dialog.visible), "dialog re-opens on second press")
	# Close-the-window path: a still-open dialog must not reappear.
	lobby.call("_close_skill_tree")
	await get_tree().process_frame
	_check(not bool(overlay.visible), "close hides the overlay")
	_check(not bool(dialog.visible), "close hides the still-open dialog")
	lobby.call("_open_skill_tree")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(bool(overlay.visible) and not bool(dialog.visible), "re-open shows the tree, not the dialog")

	# --- Confirm path: refund + clear + button disables ---
	lobby.call("_on_skill_reset_pressed")
	await get_tree().process_frame
	lobby.call("_on_skill_reset_confirmed")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not bool(dialog.visible), "confirm hides the dialog")
	_check(int(_gs.gold) == 7400, "confirm: gold 6800 + 600 = 7400 (got %d)" % int(_gs.gold))
	_check(int(_gs.evolution_stones) == 2, "confirm: stones 1 + 1 = 2 (got %d)" % int(_gs.evolution_stones))
	_check(_gs.skill_unlocked.is_empty() and _gs.skill_upgrades.is_empty(), "confirm: tree cleared")
	_check(reset_btn != null and reset_btn.disabled, "confirm: 스킬 초기화 button disables when nothing is left to reset")
	_check(gold_label != null and str(gold_label.text) == "금화: 7400", "header shows refunded 금화: 7400 (got '%s')" % str(gold_label.text if gold_label != null else "?"))
	var info_label: Label = lobby.get("_skill_info_label")
	_check(info_label != null and "초기화했습니다" in str(info_label.text), "info line reports the reset (got '%s')" % str(info_label.text if info_label != null else "?"))
	var view: Control = lobby.get("_skill_view")
	if view != null:
		var labels: Dictionary = view.get("_node_status_labels")
		var fire1_label: Label = labels.get("fire-1", null) as Label
		_check(fire1_label != null and str(fire1_label.text).begins_with("해금 가능"),
			"after reset fire-1 reads 해금 가능 again (got '%s')" % str(fire1_label.text if fire1_label != null else "?"))
	# Empty-state press: no dialog, info line explains.
	lobby.call("_on_skill_reset_pressed")
	await get_tree().process_frame
	_check(not bool(dialog.visible), "empty-state press opens no dialog")
	_check(info_label != null and "초기화할 스킬이 없습니다" in str(info_label.text), "empty-state press explains on the info line")
	lobby.call("_close_skill_tree")
	lobby.queue_free()

	_restore()
	if _failures.is_empty() and ok1 and ok2:
		print("SKILL_RESET_PROBE_OK")
		get_tree().quit(0)
	else:
		print("SKILL_RESET_PROBE_FAIL: failures=%s captures=%s/%s" % [str(_failures), str(ok1), str(ok2)])
		get_tree().quit(1)


func _find_button(root: Node, text: String) -> Button:
	if root == null:
		return null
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
	_gs.skill_unlocked = (_snap["unlocked"] as Dictionary).duplicate(true)
	_gs.skill_upgrades = (_snap["upgrades"] as Dictionary).duplicate(true)
	_gs.passive_unlocked = (_snap["passives"] as Dictionary).duplicate(true)
	_gs.evolution_stones = int(_snap["stones"])
	_gs.gold = int(_snap["gold"])
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.evo_stone_stages = (_snap["evo_stages"] as Array).duplicate()
	_gs.tier_upgrades = (_snap["tier"] as Dictionary).duplicate(true)
	_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate(true)
	_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate(true)
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.selected_stage = str(_snap["selected"])
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)
