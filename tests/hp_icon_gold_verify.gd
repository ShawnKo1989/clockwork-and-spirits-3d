extends Node
## HP icon + gold description verification (2026-12-03, Ch.75).
## Work 1 — gold descriptions now match the real per-mob goldReward:
##   slime 1, rabbit 2, mushroom 2, boar 3, winged (wasp) 3, boss 2;
##   S1 full-clear gold ~795 (full mix) / ~502 (new player, slime only).
## Work 2 — HP chain nodes (P-HP-25/30/40) show heart icons instead
##   of the "생" glyph: hp-25/30/40.webp color art, sil_hp-*.png
##   silhouette while locked (same convention as tower nodes).
##
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/hp_icon_gold_verify.tscn
## Captures into ~/workspace/hp-icon-verification/:
##   hp_chain.png     default centered view (HP chain visible)
##   hp_tooltip.png   hover P-HP-40 (tooltip + icon)
## Prints HP_ICON_GOLD_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/hp-icon-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _failures: Array = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _load_json(path: String) -> Variant:
	var text: String = FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	var parsed: JSON = JSON.new()
	if parsed.parse(text) != OK:
		return null
	return parsed.data


func _s1_full_clear_gold() -> int:
	# Replicate _build_flood_queue (battle.gd) for stage-1, full mix:
	# non-boss spawns in wave order, elite swap i%12==5, cycle to 500.
	var waves_data: Variant = _load_json("res://data/waves.json")
	var enemies_data: Variant = _load_json("res://data/enemies.json")
	if waves_data == null or enemies_data == null:
		return -1
	var edef: Dictionary = {}
	for x in (enemies_data as Dictionary).get("enemies", []):
		edef[str((x as Dictionary).get("id", ""))] = x
	var ids: Array = []
	var boss_id: String = ""
	var boss_wave: int = -1
	for w in (waves_data as Dictionary).get("waves", []):
		if str((w as Dictionary).get("stageId", "")) != "stage-1":
			continue
		var wi: int = int((w as Dictionary).get("waveIndex", 0))
		for group in (w as Dictionary).get("spawns", []):
			var eid: String = str((group as Dictionary).get("enemyId", ""))
			if eid.is_empty():
				continue
			var def: Dictionary = edef.get(eid, {}) as Dictionary
			if bool(def.get("isBoss", false)):
				if wi > boss_wave:
					boss_wave = wi
					boss_id = eid
				continue
			for i in range(int((group as Dictionary).get("count", 0))):
				ids.append(eid)
	for i in range(ids.size()):
		if i % 12 == 5:
			var elite_id: String = str(ids[i]) + "-elite"
			if edef.has(elite_id):
				ids[i] = elite_id
	var sampled: Array = ids.duplicate()
	var base: Array = sampled.duplicate()
	while sampled.size() < 500 and not sampled.is_empty():
		sampled.append(base[sampled.size() % base.size()])
	var total: int = 0
	for eid in sampled:
		var def: Dictionary = edef.get(str(eid), {}) as Dictionary
		total += int(def.get("goldReward", 1))
	var boss_def: Dictionary = edef.get(boss_id, {}) as Dictionary
	total += int(boss_def.get("goldReward", 2))
	return total


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("HP_ICON_GOLD_FAIL: GameState autoload missing")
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

	# --- Work 1: data checks (no view needed). ---
	var gpk: Dictionary = SkillTreeData.GOLD_PER_KILL
	_check(int(gpk.get("basic", -1)) == 1 and int(gpk.get("fast", -1)) == 2
		and int(gpk.get("tank", -1)) == 3 and int(gpk.get("special", -1)) == 2,
		"GOLD_PER_KILL fallback is basic 1 / fast 2 / tank 3 / special 2 (got %s)" % str(gpk))
	var nodes: Array = SkillTreeData.passive_nodes()
	var by_id: Dictionary = {}
	for n in nodes:
		by_id[str((n as Dictionary).get("id", ""))] = n
	var rabbit: Dictionary = by_id.get("P-SPAWN-RABBIT", {}) as Dictionary
	var mushroom: Dictionary = by_id.get("P-SPAWN-MUSHROOM", {}) as Dictionary
	var boar: Dictionary = by_id.get("P-SPAWN-BOAR", {}) as Dictionary
	var winged: Dictionary = by_id.get("P-SPAWN-WINGED", {}) as Dictionary
	_check("골드 2원" in str(rabbit.get("effect_text", "")), "rabbit effect says 2 gold (got '%s')" % str(rabbit.get("effect_text", "")))
	_check("골드 2원" in str(mushroom.get("effect_text", "")), "mushroom effect says 2 gold (got '%s')" % str(mushroom.get("effect_text", "")))
	_check("골드 3원" in str(boar.get("effect_text", "")), "boar effect says 3 gold (got '%s')" % str(boar.get("effect_text", "")))
	_check("골드 3원" in str(winged.get("effect_text", "")), "winged effect says 3 gold (got '%s')" % str(winged.get("effect_text", "")))
	var bad_plus1: int = 0
	var stage_ok: int = 0
	for pid in by_id.keys():
		var et: String = str((by_id[pid] as Dictionary).get("effect_text", ""))
		if "골드 +1" in et:
			bad_plus1 += 1
		if str(pid).begins_with("P-SPAWN-S") and "골드 2~3원" in et:
			stage_ok += 1
	_check(bad_plus1 == 0, "no P-SPAWN effect_text still says '골드 +1' (%d left)" % bad_plus1)
	_check(stage_ok == 9, "all 9 stage spawn effects say '골드 2~3원' (got %d)" % stage_ok)
	# HP nodes carry icon stems.
	var hp25: Dictionary = by_id.get("P-HP-25", {}) as Dictionary
	var hp30: Dictionary = by_id.get("P-HP-30", {}) as Dictionary
	var hp40: Dictionary = by_id.get("P-HP-40", {}) as Dictionary
	_check(str(hp25.get("icon", "")) == "hp-25", "P-HP-25 icon stem is hp-25")
	_check(str(hp30.get("icon", "")) == "hp-30", "P-HP-30 icon stem is hp-30")
	_check(str(hp40.get("icon", "")) == "hp-40", "P-HP-40 icon stem is hp-40")
	# enemies.json goldReward spot checks (the real payouts).
	var enemies_data: Variant = _load_json("res://data/enemies.json")
	var edef: Dictionary = {}
	for x in (enemies_data as Dictionary).get("enemies", []):
		edef[str((x as Dictionary).get("id", ""))] = x
	_check(int((edef.get("e-s1-basic", {}) as Dictionary).get("goldReward", -1)) == 1, "slime goldReward 1")
	_check(int((edef.get("e-s1-fast", {}) as Dictionary).get("goldReward", -1)) == 2, "rabbit goldReward 2")
	_check(int((edef.get("e-s1-special", {}) as Dictionary).get("goldReward", -1)) == 2, "mushroom goldReward 2")
	_check(int((edef.get("e-s1-tank", {}) as Dictionary).get("goldReward", -1)) == 3, "boar goldReward 3")
	_check(int((edef.get("e-s1-flying", {}) as Dictionary).get("goldReward", -1)) == 3, "wasp/winged goldReward 3")
	# S1 full-clear gold recomputed from the real flood queue.
	var full_clear: int = _s1_full_clear_gold()
	_check(full_clear == 795, "S1 full-clear gold recomputed as 795 (got %d)" % full_clear)
	# skill_tree.json notes + gold_per_kill.
	var tree_json: Variant = _load_json("res://data/skill_tree.json")
	var tj: Dictionary = tree_json as Dictionary
	var notes_text: String = "\n".join((tj.get("_notes", []) as Array).map(func(x: Variant) -> String: return str(x)))
	_check("슬라임 1원" in notes_text and "토끼 2원" in notes_text and "멧돼지 3원" in notes_text
		and "날개달린 버섯(말벌) 3원" in notes_text and "보스 2원" in notes_text,
		"skill_tree.json note lists per-mob gold (slime 1 / rabbit 2 / mushroom 2 / boar 3 / winged 3 / boss 2)")
	_check("골드 +1~2" not in notes_text, "skill_tree.json note no longer says '골드 +1~2'")
	var pacing: String = str((tj.get("economy", {}) as Dictionary).get("pacing_note", ""))
	_check("795" in pacing and "502" in pacing, "pacing note says ~795 full mix / ~502 new player")
	var jgpk: Dictionary = (tj.get("economy", {}) as Dictionary).get("gold_per_kill", {}) as Dictionary
	_check(int(jgpk.get("basic", -1)) == 1 and int(jgpk.get("fast", -1)) == 2
		and int(jgpk.get("tank", -1)) == 3 and int(jgpk.get("special", -1)) == 2,
		"skill_tree.json economy.gold_per_kill matches (got %s)" % str(jgpk))

	# --- Work 2: view checks (real skill tree). ---
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("HP_ICON_GOLD_FAIL: lobby scene failed to load")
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
		print("HP_ICON_GOLD_FAIL: skill view missing")
		_restore()
		get_tree().quit(1)
		return
	var pbtns: Dictionary = view.get("_passive_buttons")
	var b25: Button = pbtns.get("P-HP-25", null) as Button
	var b30: Button = pbtns.get("P-HP-30", null) as Button
	var b40: Button = pbtns.get("P-HP-40", null) as Button
	_check(b25 != null and b30 != null and b40 != null, "HP node buttons found")
	if b25 != null:
		_check(b25.icon != null, "P-HP-25 shows an icon (locked silhouette)")
		_check(b25.text == "", "P-HP-25 shows no '생' text (text='%s')" % b25.text)
	if b30 != null:
		_check(b30.icon != null, "P-HP-30 shows an icon (locked silhouette)")
		_check(b30.text == "", "P-HP-30 shows no '생' text (text='%s')" % b30.text)
	if b40 != null:
		_check(b40.icon != null, "P-HP-40 shows an icon (locked silhouette)")
		_check(b40.text == "", "P-HP-40 shows no '생' text (text='%s')" % b40.text)
	# A non-HP passive keeps its glyph (no regression).
	var mush_btn: Button = pbtns.get("P-SPAWN-MUSHROOM", null) as Button
	if mush_btn != null:
		_check(mush_btn.text == "버", "P-SPAWN-MUSHROOM still shows glyph '버' (text='%s')" % mush_btn.text)
		_check(mush_btn.icon == null, "P-SPAWN-MUSHROOM has no icon (glyph only)")
	# Unlock P-HP-25 -> color art must replace the silhouette, still no text.
	view.call("set_passive_statuses", {"P-HP-25": "unlocked"})
	await get_tree().process_frame
	if b25 != null:
		_check(b25.icon != null, "P-HP-25 still shows an icon after unlock (color art)")
		_check(b25.text == "", "P-HP-25 still shows no '생' text after unlock (text='%s')" % b25.text)
	# Icon files exist on disk with alpha.
	_check(ResourceLoader.exists("res://assets/art/towers/hp-25.webp"), "hp-25.webp exists")
	_check(ResourceLoader.exists("res://assets/art/towers/hp-30.webp"), "hp-30.webp exists")
	_check(ResourceLoader.exists("res://assets/art/towers/hp-40.webp"), "hp-40.webp exists")
	_check(ResourceLoader.exists("res://assets/art/towers/sil_hp-25.png"), "sil_hp-25.png exists")
	_check(ResourceLoader.exists("res://assets/art/towers/sil_hp-30.png"), "sil_hp-30.png exists")
	_check(ResourceLoader.exists("res://assets/art/towers/sil_hp-40.png"), "sil_hp-40.png exists")

	# --- Captures. ---
	var ok1: bool = _capture(OUT_DIR + "/hp_chain.png")
	# Tooltip on P-HP-40.
	if b40 != null:
		Input.warp_mouse(b40.get_global_rect().get_center())
		await get_tree().process_frame
		await get_tree().process_frame
		b40.emit_signal("mouse_entered")
		await get_tree().process_frame
		await get_tree().process_frame
		var tooltip: Control = view.get("_tooltip")
		_check(tooltip != null and tooltip.visible, "tooltip visible on P-HP-40 hover")
		var tip_text: String = str((view.get("_tooltip_label") as Label).text) if tooltip != null else ""
		_check("최대 핵 생명 30" in tip_text, "P-HP-40 tooltip shows the HP effect")
		print("[tooltip] %s" % tip_text.replace("\n", " | "))
	var ok2: bool = _capture(OUT_DIR + "/hp_tooltip.png")

	lobby.call("_close_skill_tree")
	await get_tree().process_frame
	_restore()
	if _failures.is_empty() and ok1 and ok2:
		print("HP_ICON_GOLD_OK")
		get_tree().quit(0)
	else:
		print("HP_ICON_GOLD_FAIL: failures=%s captures=%s/%s" % [str(_failures), str(ok1), str(ok2)])
		get_tree().quit(1)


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
