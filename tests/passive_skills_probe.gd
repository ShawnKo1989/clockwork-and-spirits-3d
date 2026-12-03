extends Node
## Passive-skills probe (2026-12-03, verification only, NOT a pass/fail test).
## Run headless:
##   ~/godot/godot --headless --path <project> res://tests/passive_skills_probe.tscn
## Checks the 2026-12-03 passive-skill gameplay wiring:
##  1. Spawn gating (all-mob spawn skills): with NO P-SPAWN node
##     unlocked, the Stage-1 flood queue is slimes only (the
##     rabbit is gated by P-SPAWN-RABBIT now). With all four S1
##     P-SPAWN nodes unlocked, rabbit / mushroom / boar / winged
##     all appear. Stage 2: no skill -> basics only (iguana +
##     wind slime); P-SPAWN-S2 -> wolf / crab / wyvern. Bosses
##     are never gated.
##  2. Max core lives: P-HP-25 -> 25, P-HP-30 -> 30, P-HP-40 -> 40
##     (default 20). The battle's lives + max_lives follow the node.
##  3. Mob gold/speed values (enemies.json): slime 1g/1.0, mushroom
##     2g/1.3, boar 3g/1.6, winged 3g/2.0; new spawn-skill mobs
##     (fast/special 2g, tank/flying 3g). Spawn-skill nodes exist
##     in skill_tree.json + SkillTreeData (16 total).
##  4. Death animation: a killed mob stays in the tree as a corpse
##     (_dying, squashed) at 0.5s and is freed by ~1.1s.
##  5. Boss nameplate: a boss Enemy has no Label3D child.
##  6. Actives gone: towers.json has no "active" dict on any tower;
##     Battle has no _active_button and no _on_active_pressed.
## Prints PASSIVE_PROBE lines + PASSIVE_PROBE_DONE.
## The GameState save is snapshotted and restored on exit.

var _gs: Node = null
var _snap: Dictionary = {}
var _fails: int = 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("[passive] PASS %s" % label)
	else:
		_fails += 1
		print("[passive] FAIL %s" % label)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("PASSIVE_PROBE_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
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
	# ---- 6. Actives gone (data + code surface). ----
	var towers: Dictionary = {}
	var tfile := FileAccess.open("res://data/towers.json", FileAccess.READ)
	if tfile != null:
		towers = JSON.parse_string(tfile.get_as_text())
	var n_active: int = 0
	for t in (towers.get("towers", []) as Array):
		if (t as Dictionary).has("active") or (t as Dictionary).has("activeSkill"):
			n_active += 1
	_check(n_active == 0, "towers.json: no tower has active/activeSkill (found %d)" % n_active)
	var _probe_battle := Battle.new()
	_check(not _probe_battle.has_method("_on_active_pressed"), "Battle has no _on_active_pressed")
	_probe_battle.free()
	# ---- 3. Mob gold/speed values (enemies.json): slime 1g/1.0,
	# mushroom 2g/1.3, boar 3g/1.6, winged 3g/2.0; new spawn-skill
	# mobs pay more than slime too (fast/special 2g, tank/flying 3g).
	var enemies: Dictionary = {}
	var efile := FileAccess.open("res://data/enemies.json", FileAccess.READ)
	if efile != null:
		enemies = JSON.parse_string(efile.get_as_text())
	var by_id: Dictionary = {}
	for e in (enemies.get("enemies", []) as Array):
		by_id[str((e as Dictionary).get("id", ""))] = e
	_check(int((by_id.get("e-s1-basic", {}) as Dictionary).get("goldReward", -1)) == 1 and is_equal_approx(float((by_id.get("e-s1-basic", {}) as Dictionary).get("moveSpeed", -1.0)), 1.0), "slime: 1 gold, speed 1.0")
	_check(int((by_id.get("e-s1-special", {}) as Dictionary).get("goldReward", -1)) == 2 and is_equal_approx(float((by_id.get("e-s1-special", {}) as Dictionary).get("moveSpeed", -1.0)), 1.3), "mushroom: 2 gold, speed 1.3")
	_check(int((by_id.get("e-s1-tank", {}) as Dictionary).get("goldReward", -1)) == 3 and is_equal_approx(float((by_id.get("e-s1-tank", {}) as Dictionary).get("moveSpeed", -1.0)), 1.6), "boar: 3 gold, speed 1.6")
	_check(int((by_id.get("e-s1-flying", {}) as Dictionary).get("goldReward", -1)) == 3 and is_equal_approx(float((by_id.get("e-s1-flying", {}) as Dictionary).get("moveSpeed", -1.0)), 2.0), "winged (wasp stand-in): 3 gold, speed 2.0")
	_check(int((by_id.get("e-s1-fast", {}) as Dictionary).get("goldReward", -1)) == 2, "rabbit: 2 gold (P-SPAWN-RABBIT)")
	_check(int((by_id.get("e-s2-fast", {}) as Dictionary).get("goldReward", -1)) == 2, "S2 wolf: 2 gold (P-SPAWN-S2)")
	_check(int((by_id.get("e-s2-tank", {}) as Dictionary).get("goldReward", -1)) == 3, "S2 rock crab: 3 gold (P-SPAWN-S2)")
	_check(int((by_id.get("e-s5-fast", {}) as Dictionary).get("goldReward", -1)) == 2, "S5 fox: 2 gold (P-SPAWN-S5)")
	_check(int((by_id.get("e-s2-basic", {}) as Dictionary).get("goldReward", -1)) == -1, "S2 iguana (basic filler): no goldReward, falls back to 1 gold")
	# ---- 3b. Spawn-skill nodes exist in JSON + SkillTreeData (16). ----
	var stree: Dictionary = {}
	var sfile := FileAccess.open("res://data/skill_tree.json", FileAccess.READ)
	if sfile != null:
		stree = JSON.parse_string(sfile.get_as_text())
	var pnodes: Array = (stree.get("passive_nodes", []) as Array)
	var pids: Array = []
	for n in pnodes:
		pids.append(str((n as Dictionary).get("id", "")))
	_check(pnodes.size() == 16, "skill_tree.json passive_nodes: 16 (got %d)" % pnodes.size())
	for want in ["P-SPAWN-RABBIT", "P-SPAWN-S2", "P-SPAWN-S5", "P-SPAWN-S10"]:
		_check(pids.has(want), "skill_tree.json has %s" % want)
	var gd_nodes: Array = SkillTreeData.passive_nodes()
	var gids: Array = []
	for n in gd_nodes:
		gids.append(str((n as Dictionary).get("id", "")))
	_check(gd_nodes.size() == 16, "SkillTreeData.passive_nodes: 16 (got %d)" % gd_nodes.size())
	for want in ["P-SPAWN-RABBIT", "P-SPAWN-S2", "P-SPAWN-S5", "P-SPAWN-S10"]:
		_check(gids.has(want), "SkillTreeData has %s" % want)
	# ---- 1+2. Gating + max lives, one Battle per unlock set. ----
	await _case_no_passives()
	await _case_all_spawns()
	await _case_stage2_gating()
	await _case_hp("P-HP-25", 25)
	await _case_hp("P-HP-30", 30)
	await _case_hp("P-HP-40", 40)
	# ---- 4+5. Death animation + boss label (no Battle needed). ----
	await _case_death_and_label()
	_restore()
	print("PASSIVE_PROBE_DONE fails=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)


func _make_battle(unlocked: Dictionary, stage_id: String = "stage-1") -> Battle:
	_gs.skill_unlocked = unlocked
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 2
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = stage_id
	_gs.save_game()
	var packed: PackedScene = load("res://scenes/main.tscn")
	var b: Battle = packed.instantiate()
	add_child(b)
	return b


func _queue_ids(b: Battle) -> Array:
	b._build_flood_queue()
	var ids: Array = []
	for ev in b.spawn_events:
		ids.append(str((ev as Dictionary).get("enemyId", "")))
	return ids


func _case_no_passives() -> void:
	var b: Battle = _make_battle({"1-A": true, "2-B": true})
	await get_tree().process_frame
	var ids: Array = _queue_ids(b)
	# All-mob spawn skills (2026-12-03): with no spawn skill the
	# flood is basic mobs only — S1 means slimes only (the rabbit
	# is gated by P-SPAWN-RABBIT now).
	var non_basic: Array = []
	for eid in ids:
		if eid != "e-s1-basic" and eid != "e-s1-boss-10":
			non_basic.append(eid)
	_check(non_basic.is_empty(), "gating locked: S1 flood is slimes only (%d events, strays: %s)" % [ids.size(), str(non_basic.slice(0, 5))])
	_check(ids.has("e-s1-basic"), "gating locked: slime still spawns")
	_check(ids.has("e-s1-boss-10"), "gating locked: final boss still spawns (never gated)")
	_check(b.lives == 20 and b.max_lives == 20, "no P-HP: lives/max_lives = 20 (got %d/%d)" % [b.lives, b.max_lives])
	b.queue_free()
	await get_tree().process_frame


func _case_all_spawns() -> void:
	var b: Battle = _make_battle({"1-A": true, "2-B": true, "P-SPAWN-RABBIT": true, "P-SPAWN-WINGED": true, "P-SPAWN-MUSHROOM": true, "P-SPAWN-BOAR": true})
	await get_tree().process_frame
	var ids: Array = _queue_ids(b)
	_check(ids.has("e-s1-fast"), "gating unlocked: rabbit spawns")
	_check(ids.has("e-s1-special"), "gating unlocked: mushroom spawns")
	_check(ids.has("e-s1-tank"), "gating unlocked: boar spawns")
	_check(ids.has("e-s1-flying"), "gating unlocked: winged spawns")
	b.queue_free()
	await get_tree().process_frame


func _case_stage2_gating() -> void:
	# Stage 2: no spawn skill -> basics only (iguana + wind slime);
	# P-SPAWN-S2 -> wolf / crab / wyvern (+ elites) join the flood.
	var b: Battle = _make_battle({"1-A": true, "2-B": true}, "stage-2")
	await get_tree().process_frame
	var ids: Array = _queue_ids(b)
	var non_basic: Array = []
	for eid in ids:
		if eid != "e-s2-basic" and eid != "e-s2-variant-slime-wind" and not str(eid).begins_with("e-s2-boss"):
			non_basic.append(eid)
	_check(non_basic.is_empty(), "S2 gating locked: basics only (%d events, strays: %s)" % [ids.size(), str(non_basic.slice(0, 5))])
	_check(ids.has("e-s2-basic") and ids.has("e-s2-variant-slime-wind"), "S2 gating locked: iguana + wind slime still spawn")
	b.queue_free()
	await get_tree().process_frame
	var b2: Battle = _make_battle({"1-A": true, "2-B": true, "P-SPAWN-S2": true}, "stage-2")
	await get_tree().process_frame
	var ids2: Array = _queue_ids(b2)
	_check(ids2.has("e-s2-fast") and ids2.has("e-s2-tank") and ids2.has("e-s2-special"), "S2 gating unlocked: wolf/crab/wyvern spawn")
	b2.queue_free()
	await get_tree().process_frame


func _case_hp(node_id: String, want: int) -> void:
	var unlocked: Dictionary = {"1-A": true}
	# HP chain prereqs: 30 needs 25, 40 needs 30 + 25.
	if node_id == "P-HP-30":
		unlocked["P-HP-25"] = true
	if node_id == "P-HP-40":
		unlocked["P-HP-25"] = true
		unlocked["P-HP-30"] = true
	unlocked[node_id] = true
	var b: Battle = _make_battle(unlocked)
	await get_tree().process_frame
	_check(b.lives == want and b.max_lives == want, "%s: lives/max_lives = %d (got %d/%d)" % [node_id, want, b.lives, b.max_lives])
	b.queue_free()
	await get_tree().process_frame


func _case_death_and_label() -> void:
	# Death animation: kill a slime, it must stay in the tree as a
	# squashed corpse at 0.5s and be freed by ~1.1s.
	var e := Enemy.new()
	var def: Dictionary = {"id": "e-s1-basic", "archetype": "basic", "hp": 20, "moveSpeed": 1.0}
	e.setup(def, [Vector3.ZERO, Vector3(10, 0, 0)], 1.0, 1.0)
	add_child(e)
	e.take_damage(9999.0, "physical", {}, false)
	_check(e._dying and is_instance_valid(e) and e.is_inside_tree(), "death: mob is a corpse (_dying) right after the killing blow")
	await get_tree().create_timer(0.5).timeout
	_check(is_instance_valid(e) and e.is_inside_tree() and e._dying, "death: corpse still on the floor at 0.5s")
	_check(e._body != null and e._body.scale.y < e._body_base_scale.y * 0.5, "death: corpse is squashed flat (scale.y %.2f)" % e._body.scale.y)
	await get_tree().create_timer(0.7).timeout
	_check(not is_instance_valid(e), "death: corpse freed by ~1.2s")
	# Boss nameplate: a boss has no Label3D child.
	var boss := Enemy.new()
	var bdef: Dictionary = {"id": "e-s1-boss-10", "name": "초원 대장 멧돼지", "archetype": "boss", "isBoss": true, "hp": 900, "moveSpeed": 1.0}
	boss.setup(bdef, [Vector3.ZERO, Vector3(10, 0, 0)], 1.0, 1.0)
	add_child(boss)
	var has_label: bool = false
	for child in boss.get_children():
		if child is Label3D:
			has_label = true
	_check(not has_label, "boss: no Label3D nameplate")
	boss.queue_free()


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
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)
