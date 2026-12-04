extends Node
## Passive-purchase probe (2026-12-03, Ch.49 round, verification only).
## Run headless:
##   ~/godot/godot --headless --path <project> res://tests/passive_purchase_probe.tscn
## Checks the Ch.49 passive purchase wiring (GameState +
## lobby upgrade window), which the combat/UI rounds left
## unwired ("purchase in a later round"):
##  1. GameState: passive_cost_for / can_unlock_passive /
##     unlock_passive — gold-only, prereq chain enforced
##     (P-HP-30 needs P-HP-25, P-HP-40 needs P-HP-30),
##     unknown ids + insufficient gold rejected, double
##     purchase rejected, save/load round trip keeps passives.
##  2. Lobby: selecting a passive node shows the unlock button
##     with its gold price ("해금하기 (1100금화)"), disabled
##     when prereqs are unmet or gold is short; pressing it
##     spends the gold, marks the node unlocked, hides the
##     button, and the view's passive status label reads 해금됨.
##  3. Tooltip no longer says the purchase comes in a later round.
## Prints PASSIVE_PURCHASE_PROBE_OK / FAIL. The GameState save
## is snapshotted and restored on exit.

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
		print("PASSIVE_PURCHASE_PROBE_FAIL: GameState autoload missing")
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

	# --- Seed: 5000 gold, 2 stones, no passives ---
	_gs.skill_unlocked = {}
	_gs.skill_upgrades = {}
	_gs.passive_unlocked = {}
	_gs.evolution_stones = 2
	_gs.gold = 5000
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.save_game()

	# --- GameState: costs + basic purchase ---
	_check(_gs.passive_cost_for("P-SPAWN-RABBIT") == 1100, "cost RABBIT 1100 (got %d)" % _gs.passive_cost_for("P-SPAWN-RABBIT"))
	_check(_gs.passive_cost_for("P-SPAWN-S10") == 2700, "cost S10 2700 (got %d)" % _gs.passive_cost_for("P-SPAWN-S10"))
	_check(_gs.passive_cost_for("P-HP-40") == 2300, "cost HP-40 2300 (got %d)" % _gs.passive_cost_for("P-HP-40"))
	_check(_gs.passive_cost_for("P-NOPE") == 0, "cost unknown id 0 (got %d)" % _gs.passive_cost_for("P-NOPE"))
	_check(_gs.can_unlock_passive("P-SPAWN-RABBIT"), "can unlock RABBIT (no prereq, gold 5000)")
	_check(not _gs.can_unlock_passive("P-NOPE"), "cannot unlock unknown id")
	_check(_gs.unlock_passive("P-SPAWN-RABBIT"), "buy RABBIT")
	_check(int(_gs.gold) == 3900, "gold 5000 - 1100 = 3900 (got %d)" % int(_gs.gold))
	_check(_gs.is_passive_unlocked("P-SPAWN-RABBIT"), "RABBIT reads unlocked")
	_check(not _gs.can_unlock_passive("P-SPAWN-RABBIT"), "cannot re-buy RABBIT")
	_check(not _gs.unlock_passive("P-SPAWN-RABBIT"), "re-buy RABBIT returns false")
	_check(int(_gs.gold) == 3900, "re-buy spends nothing (gold still 3900)")

	# --- GameState: insufficient gold ---
	_gs.gold = 100
	_check(not _gs.can_unlock_passive("P-SPAWN-S10"), "cannot buy S10 with 100 gold")
	_check(not _gs.unlock_passive("P-SPAWN-S10"), "buy S10 with 100 gold returns false")
	_check(int(_gs.gold) == 100, "failed buy spends nothing (gold still 100)")
	_gs.gold = 3900

	# --- GameState: HP prereq chain ---
	_check(not _gs.can_unlock_passive("P-HP-30"), "HP-30 locked without HP-25")
	_check(not _gs.unlock_passive("P-HP-30"), "buy HP-30 without HP-25 returns false")
	_check(not _gs.can_unlock_passive("P-HP-40"), "HP-40 locked without HP-30")
	_check(_gs.unlock_passive("P-HP-25"), "buy HP-25 (1300)")
	_check(int(_gs.gold) == 2600, "gold 3900 - 1300 = 2600 (got %d)" % int(_gs.gold))
	_check(_gs.can_unlock_passive("P-HP-30"), "HP-30 available after HP-25")
	_check(_gs.unlock_passive("P-HP-30"), "buy HP-30 (1800)")
	_check(int(_gs.gold) == 800, "gold 2600 - 1800 = 800 (got %d)" % int(_gs.gold))
	_check(not _gs.can_unlock_passive("P-HP-40"), "HP-40 blocked by gold (800 < 2300)")
	_gs.gold = 5000
	_check(_gs.unlock_passive("P-HP-40"), "buy HP-40 (2300) with 5000 gold")
	_check(int(_gs.gold) == 2700, "gold 5000 - 2300 = 2700 (got %d)" % int(_gs.gold))

	# --- GameState: save/load round trip + refund counts passives ---
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GameState.SAVE_PATH)) as Dictionary
	var st: Dictionary = saved.get("skill_tree", {}) as Dictionary
	var saved_passives: Array = st.get("passives", []) as Array
	_check(saved_passives.has("P-SPAWN-RABBIT") and saved_passives.has("P-HP-25") and saved_passives.has("P-HP-30") and saved_passives.has("P-HP-40"),
		"save file passives %s" % str(saved_passives))
	_gs.passive_unlocked = {}
	_gs.load_save()
	_check(_gs.is_passive_unlocked("P-SPAWN-RABBIT") and _gs.is_passive_unlocked("P-HP-40"),
		"load_save round trip keeps passives")
	var refund: Dictionary = _gs.skill_reset_refund()
	_check(int(refund["passives"]) == 4, "refund counts 4 passives (got %d)" % int(refund["passives"]))
	_check(int(refund["gold"]) == 6500, "refund gold 1100+1300+1800+2300 = 6500 (got %d)" % int(refund["gold"]))

	# --- Lobby UI: select a passive, buy it with the button ---
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("PASSIVE_PURCHASE_PROBE_FAIL: lobby scene failed to load")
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
	var overlay: Control = lobby.get("_skill_overlay")
	_check(overlay != null and overlay.visible, "skill overlay opens")
	var unlock_btn: Button = lobby.get("_skill_unlock_button")
	_check(unlock_btn != null, "unlock button exists")
	# Select BOAR (1100 gold, no prereq): button shows the price, enabled.
	lobby.call("_on_skill_node_chosen", {"passive": true, "id": "P-SPAWN-BOAR"})
	await get_tree().process_frame
	_check(unlock_btn != null and unlock_btn.visible, "unlock button visible for selected passive")
	_check(unlock_btn != null and str(unlock_btn.text).contains("1100금화"), "unlock button reads gold price (got '%s')" % str(unlock_btn.text if unlock_btn != null else "?"))
	_check(unlock_btn != null and not unlock_btn.disabled, "unlock button enabled (gold 2700 >= 1100)")
	# Press it: gold spent, node unlocked, button hides.
	lobby.call("_on_skill_unlock_pressed")
	await get_tree().process_frame
	_check(int(_gs.gold) == 1600, "button buy: gold 2700 - 1100 = 1600 (got %d)" % int(_gs.gold))
	_check(_gs.is_passive_unlocked("P-SPAWN-BOAR"), "button buy: BOAR unlocked")
	_check(unlock_btn != null and not unlock_btn.visible, "unlock button hides after purchase")
	var view: Control = lobby.get("_skill_view")
	if view != null:
		var plabels: Dictionary = view.get("_passive_status_labels")
		var boar_label: Label = plabels.get("P-SPAWN-BOAR", null) as Label
		_check(boar_label != null and str(boar_label.text).contains("해금됨"),
			"view status label reads 해금됨 (got '%s')" % str(boar_label.text if boar_label != null else "?"))
		# Tooltip no longer defers the purchase to a later round.
		if view.has_method("_passive_tooltip_text"):
			var tip: String = str(view.call("_passive_tooltip_text", {"passive": true, "id": "P-SPAWN-BOAR"}))
			_check(not tip.contains("후속 라운드"), "passive tooltip drops the 'later round' note")
	# Locked-by-prereq node: button visible but disabled.
	_gs.passive_unlocked.erase("P-HP-25")
	_gs.passive_unlocked.erase("P-HP-30")
	_gs.passive_unlocked.erase("P-HP-40")
	_gs.save_game()
	lobby.call("_refresh_skill_panel")
	lobby.call("_on_skill_node_chosen", {"passive": true, "id": "P-HP-30"})
	await get_tree().process_frame
	_check(unlock_btn != null and unlock_btn.visible, "unlock button visible for locked-by-prereq passive")
	_check(unlock_btn != null and unlock_btn.disabled, "unlock button disabled while prereq unmet")
	lobby.call("_on_skill_unlock_pressed")
	await get_tree().process_frame
	_check(not _gs.is_passive_unlocked("P-HP-30"), "disabled press buys nothing")
	# Insufficient gold: button disabled.
	_gs.gold = 100
	lobby.call("_on_skill_node_chosen", {"passive": true, "id": "P-SPAWN-S10"})
	await get_tree().process_frame
	_check(unlock_btn != null and unlock_btn.visible and unlock_btn.disabled,
		"unlock button disabled with 100 gold for a 2700-gold node")
	# Tower flow untouched: selecting a tower still shows the stone price.
	lobby.call("_on_skill_node_chosen", {"id": "fire-1"})
	await get_tree().process_frame
	_check(unlock_btn != null and unlock_btn.visible and str(unlock_btn.text).contains("진화석 1개"),
		"tower select still shows stone price (got '%s')" % str(unlock_btn.text if unlock_btn != null else "?"))
	lobby.call("_close_skill_tree")
	lobby.queue_free()

	_restore()
	if _failures.is_empty():
		print("PASSIVE_PURCHASE_PROBE_OK")
		get_tree().quit(0)
	else:
		print("PASSIVE_PURCHASE_PROBE_FAIL: failures=%s" % str(_failures))
		get_tree().quit(1)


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
