extends Node
## Skill tree round test (2026-12-02, worker A).
## Run: ~/godot/godot --headless --path <project> res://tests/skill_tree_test.tscn
## Checks:
##  * data/skill_tree.json: 34 nodes, ids match SkillTreeData's lane
##    mapping, prereqs/tiers/middle tracks match the code rules,
##    real tower ids exist in towers.json with matching tier+name.
##  * Economy (2026-12-02 rules: ~1 gold per kill; 2026-12-03
##    prices raised, capacity track 2x; 2026-12-04 base +300):
##    upgrade costs T1 600/720/864, full T1 node 8736 gold;
##    pacing note (Stage 1 full clear ~502 gold vs 8736,
##    ~17.4 runs). Capacity tier caps:
##    T1 max 3 units (cap Lv3), T2+ max 2 units (cap Lv1, Lv2/3
##    blocked); node completion counts capacity at its tier cap.
##  * GameState helpers: unlock (1 evolution stone, prereq-gated),
##    upgrades (gold only, power/middle 3 levels, capacity to its
##    tier cap), completion gating, the merge node 4-I (needs BOTH
##    3-A and 3-B completed), max units T1 0/1/2/3/3 and T2+
##    0/1/2/2, stat multipliers, save/load round-trip,
##    old-save compat (no skill_tree key -> defaults, starting
##    stones granted), deadlock grant (0 unlocks + 0 stones -> 3
##    starting stones on load; no double grant when stones or
##    unlocks already exist).
##  * Lobby UI: skill overlay opens, 34 node buttons, selecting a
##    node shows actions, unlock/upgrade buttons spend through
##    GameState. FIT (2026-12-02): the whole tree fits one screen
##    with no scrolling — the view fills its host and scales the
##    grid to fit. BLIND (2026-12-02, revised same night): ALL 34
##    nodes are always visible — locked ones are BLINDED (dimmed,
##    "잠김"), never hidden (fire-2 visible but blinded until 1-D
##    is completed, then "해금 가능" + unlockable).
## Prints SKILL_TREE_TEST_OK on success, SKILL_TREE_TEST_FAIL
## otherwise. The GameState save is snapshotted and restored.

var _failures: Array = []
var _gs: Node = null
var _snap: Dictionary = {}


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("SKILL_TREE_TEST_OK")
		get_tree().quit(0)
	else:
		print("SKILL_TREE_TEST_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _snapshot() -> void:
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
		"save_text": FileAccess.get_file_as_string(GameState.SAVE_PATH) if FileAccess.file_exists(GameState.SAVE_PATH) else "",
	}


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
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)


func _reset_skill_state() -> void:
	_gs.skill_unlocked = {}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 0
	_gs.gold = 0
	_gs.evo_stone_stages = []


## Unlock + fully upgrade one node (prereqs must already be
## completed). Gives itself 1 stone; gold must be topped up by the
## caller. Returns false (and records a failure) on any refusal.
func _complete_node(tower_id: String) -> bool:
	_gs.evolution_stones += 1
	if not _gs.unlock_tower(tower_id):
		_check(false, "complete %s: unlock refused (status %s)" % [tower_id, _gs.node_status(tower_id)])
		return false
	for track in SkillTreeData.TRACKS:
		# Capacity stops at its tier cap (T1 3, T2+ 1) — buying
		# past it is refused, so the loop uses the track max.
		var track_max: int = SkillTreeData.track_max_level(SkillTreeData.tier_for(tower_id), str(track))
		while _gs.skill_upgrade_level(tower_id, str(track)) < track_max:
			if not _gs.upgrade_track(tower_id, str(track)):
				_check(false, "complete %s: upgrade %s refused at Lv %d (gold %d)" % [
					tower_id, str(track), _gs.skill_upgrade_level(tower_id, str(track)), _gs.gold,
				])
				return false
	return true


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("SKILL_TREE_TEST_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snapshot()

	# --- 1. JSON contract ---
	var json_text: String = FileAccess.get_file_as_string("res://data/skill_tree.json")
	var parsed: Variant = JSON.parse_string(json_text)
	_check(parsed is Dictionary, "skill_tree.json parses")
	var root: Dictionary = parsed as Dictionary
	var nodes: Array = root.get("nodes", [])
	_check(nodes.size() == 34, "skill_tree.json has 34 nodes (got %d)" % nodes.size())
	var data: DataLoader = DataLoader.new()
	_check(data.load_all(), "data loads (towers/enemies/waves/stages)")
	var json_ids: Dictionary = {}
	var json_ok: bool = true
	for n in nodes:
		var nid: String = str(n.get("id", ""))
		json_ids[nid] = n
		if int(n.get("unlock_cost_evolution_stones", -1)) != 1:
			json_ok = false
			print("[FAIL] node %s unlock cost is not 1" % nid)
		if SkillTreeData.prereqs_for(nid) != (n.get("prereqs", []) as Array):
			json_ok = false
			print("[FAIL] node %s prereqs mismatch: code %s vs json %s" % [nid, str(SkillTreeData.prereqs_for(nid)), str(n.get("prereqs", []))])
		if SkillTreeData.tier_for(nid) != int(n.get("tier", 0)):
			json_ok = false
			print("[FAIL] node %s tier mismatch: code %d vs json %d" % [nid, SkillTreeData.tier_for(nid), int(n.get("tier", 0))])
		if SkillTreeData.middle_track_for(nid) != str(n.get("middle_track", "")):
			json_ok = false
			print("[FAIL] node %s middle_track mismatch" % nid)
		var tid: Variant = n.get("tower_id", null)
		if tid == null:
			_check(nid.begins_with("NEW"), "node %s has no tower (NEW-*)" % nid)
		else:
			var tower: Dictionary = data.tower(str(tid))
			if tower.is_empty():
				json_ok = false
				print("[FAIL] node %s tower_id %s not in towers.json" % [nid, str(tid)])
			else:
				if int(tower.get("tier", 0)) != int(n.get("tier", 0)):
					json_ok = false
					print("[FAIL] node %s tier vs towers.json mismatch" % nid)
				if str(tower.get("name", "")) != str(n.get("name", "")):
					json_ok = false
					print("[FAIL] node %s name vs towers.json mismatch: '%s' vs '%s'" % [nid, str(tower.get("name", "")), str(n.get("name", ""))])
	_check(json_ok, "JSON matches SkillTreeData rules (prereqs/tiers/tracks/costs)")
	# Every lane-mapped tower id appears exactly once in the JSON.
	var mapped_ok: bool = true
	for lane_id in SkillTreeData.LANE_NODE_TO_TOWER.keys():
		var tid: String = SkillTreeData.tower_id_for_lane_node(str(lane_id))
		if not json_ids.has(tid):
			mapped_ok = false
			print("[FAIL] mapped tower %s (lane %s) missing from JSON" % [tid, str(lane_id)])
	_check(mapped_ok, "all 34 lane nodes map to JSON nodes")
	_check(SkillTreeData.LANE_NODE_TO_TOWER.size() == 34, "lane mapping has 34 entries")
	# info_text must work on the raw lane dict the view emits (no
	# lane/tier/track keys) and show the REAL tier (4-B is tier 4,
	# not lane position 3).
	var info43: String = SkillTreeData.info_text({"id": "fire-3", "name": "이프리트\n용암 거신"})
	_check(info43.begins_with("이프리트 용암 거신 — 화염 마법 · 4티어"), "info_text enriches lane dict (got first line: '%s')" % info43.split("\n")[0])

	# --- 2. Economy (2026-12-02 rules: ~1 gold/kill; 2026-12-03
	# prices raised, capacity track 2x; 2026-12-04 base costs +300) ---
	_check(SkillTreeData.upgrade_cost(1, 1) == 600, "T1 Lv1 cost 600")
	_check(SkillTreeData.upgrade_cost(1, 2) == 720, "T1 Lv2 cost 720")
	_check(SkillTreeData.upgrade_cost(1, 3) == 864, "T1 Lv3 cost 864")
	_check(SkillTreeData.upgrade_cost(2, 1) == 750, "T2 Lv1 cost 750")
	_check(SkillTreeData.upgrade_cost(5, 1) == 1600, "T5 Lv1 cost 1600")
	_check(SkillTreeData.upgrade_cost(1, 1, "capacity") == 1200, "T1 capacity Lv1 cost 1200 (2x)")
	_check(SkillTreeData.upgrade_cost(1, 3, "capacity") == 1728, "T1 capacity Lv3 cost 1728 (2x)")
	_check(SkillTreeData.upgrade_cost(2, 1, "capacity") == 1500, "T2 capacity Lv1 cost 1500 (2x)")
	_check(SkillTreeData.upgrade_cost(5, 1, "capacity") == 3200, "T5 capacity Lv1 cost 3200 (2x)")
	_check(SkillTreeData.upgrade_cost(1, 1, "power") == 600, "T1 power Lv1 cost 600 (no multiplier)")
	_check(SkillTreeData.total_upgrade_cost(1) == 8736, "T1 full node 8736 gold (got %d)" % SkillTreeData.total_upgrade_cost(1))
	_check(SkillTreeData.total_upgrade_cost(2) == 6960, "T2 full node 6960 gold (capacity capped at Lv1, got %d)" % SkillTreeData.total_upgrade_cost(2))
	_check(SkillTreeData.total_upgrade_cost(5) == 14848, "T5 full node 14848 gold (got %d)" % SkillTreeData.total_upgrade_cost(5))
	# Pacing: Stage 1 full clear 500 kills x 1 gold + boss 2 =
	# ~502, so a T1 node (8736) takes ~17.4 full clears.
	# NOTE: T1 full (8736) costs MORE than T2 full (6960) —
	# T1 has 3 capacity levels (4368) vs T2's 1 (1500).
	print("[pacing] Stage 1 500 kills -> ~502 gold; T1 full node 8736 gold (~17.4 clears); T2 full 6960 (T1 > T2: capacity levels)")
	# Starting stones (2026-12-02, user decision — new-save deadlock
	# fix; 2 -> 3 -> back to 2 the same night): JSON economy and the
	# code constant must agree, and the value is 2 — enough to
	# unlock two T1 towers.
	var econ: Dictionary = root.get("economy", {})
	_check(int(econ.get("starting_evolution_stones", -1)) == SkillTreeData.STARTING_EVOLUTION_STONES, "JSON economy starting_evolution_stones matches SkillTreeData (got %s)" % str(econ.get("starting_evolution_stones", null)))
	_check(SkillTreeData.STARTING_EVOLUTION_STONES == 3, "starting evolution stones = 3")

	# --- 3. GameState helpers ---
	_reset_skill_state()
	_check(_gs.node_status("1-A") == "available", "fresh: 1-A available (lane start)")
	_check(_gs.node_status("2-A") == "locked", "fresh: 2-A locked (prereq 1-A not completed)")
	_check(_gs.node_status("4-I") == "locked", "fresh: 4-I locked (needs 3-A + 3-B)")
	_check(not _gs.unlock_tower("1-A"), "unlock 1-A refused with 0 stones")
	_check(not _gs.unlock_tower("2-A"), "unlock 2-A refused (prereq not completed)")
	_check(_gs.tower_max_units("1-A") == 0, "locked tower max units 0")
	_gs.evolution_stones = 1
	_check(_gs.unlock_tower("1-A"), "unlock 1-A with 1 stone")
	_check(_gs.evolution_stones == 0, "stone spent (0 left)")
	_check(_gs.node_status("1-A") == "unlocked", "1-A unlocked")
	_check(_gs.tower_max_units("1-A") == 1, "unlocked, capacity 0 -> max 1 unit")
	_check(_gs.upgrade_cost_for("1-A", "power") == 600, "1-A power Lv1 cost 600")
	_check(_gs.upgrade_cost_for("1-A", "capacity") == 1200, "1-A capacity Lv1 cost 1200 (2x)")
	_check(not _gs.upgrade_track("1-A", "power"), "upgrade refused with 0 gold")
	_gs.gold = 800
	_check(_gs.upgrade_track("1-A", "power"), "power Lv1 bought for 600")
	_check(_gs.gold == 200, "gold 800 -> 200 after power Lv1 (got %d)" % _gs.gold)
	_check(_gs.skill_upgrade_level("1-A", "power") == 1, "power level 1")
	_check(is_equal_approx(_gs.tower_damage_mult("1-A"), 1.1), "damage x1.1 at power Lv1")
	_check(is_equal_approx(_gs.tower_attack_speed_mult("1-A"), 1.0), "1-A speed x1.0 (middle not bought yet)")
	# Capacity Lv1 costs 1200 (2x) — the 200 left is not enough,
	# so top up before buying it.
	_gs.gold = 1200
	_check(_gs.upgrade_track("1-A", "capacity"), "capacity Lv1 bought for 1200")
	_check(_gs.gold == 0, "gold 1200 -> 0 after capacity Lv1 (got %d)" % _gs.gold)
	_check(_gs.tower_max_units("1-A") == 2, "capacity Lv1 -> max 2 units")
	# Complete 1-A: power L2 720 + L3 864, middle L1 600 + L2 720 + L3 864,
	# capacity L2 1440 + L3 1728 = 6936 more (gold 0 left -> top up).
	_gs.gold = 7000
	for track in SkillTreeData.TRACKS:
		while _gs.skill_upgrade_level("1-A", str(track)) < 3:
			var before: int = _gs.skill_upgrade_level("1-A", str(track))
			var bought: bool = _gs.upgrade_track("1-A", str(track))
			_check(bought, "1-A %s %d->%d" % [str(track), before, _gs.skill_upgrade_level("1-A", str(track))])
	_check(_gs.is_node_completed("1-A"), "1-A completed (all tracks 3/3)")
	_check(_gs.node_status("1-A") == "completed", "1-A status completed")
	_check(_gs.node_status("2-A") == "available", "2-A available after 1-A completed")
	_check(is_equal_approx(_gs.tower_attack_speed_mult("1-A"), 1.3), "1-A (attack_speed lane) speed x1.3 at middle Lv3")
	_check(is_equal_approx(_gs.tower_range_mult("1-A"), 1.0), "1-A range x1.0 (wrong middle track gives no bonus)")
	_check(is_equal_approx(_gs.tower_damage_mult("1-A"), 1.3), "1-A damage x1.3 at power Lv3")
	_check(_gs.tower_max_units("1-A") == 3, "capacity Lv3 -> max 3 units")
	_check(not _gs.upgrade_track("1-A", "power"), "upgrade refused at max level")

	# --- 4. Merge rule: 4-I needs BOTH 3-A and 3-B completed ---
	_reset_skill_state()
	_gs.gold = 70000
	_check(_complete_node("1-A"), "complete 1-A")
	_check(_complete_node("2-A"), "complete 2-A")
	_check(_complete_node("3-A"), "complete 3-A")
	_check(_gs.node_status("4-I") == "locked", "4-I still locked (3-B not completed)")
	_check(not _gs.unlock_tower("4-I"), "4-I unlock refused with only 3-A completed")
	_check(_complete_node("2-B"), "complete 2-B")
	_check(_complete_node("3-B"), "complete 3-B")
	_check(_gs.node_status("4-I") == "available", "4-I available after 3-A + 3-B completed")
	_check(_complete_node("4-I"), "complete 4-I (merge node)")
	_check(_complete_node("5-A"), "complete 5-A after 4-I")
	_check(_gs.node_status("5-A") == "completed", "5-A completed (end of merged chain)")

	# --- 4b. Capacity tier caps (2026-12-02, user): T1 max 3 units
	# (capacity to Lv3), T2+ max 2 units (capacity stops at Lv1;
	# Lv2/3 are blocked outright). Node completion counts capacity
	# at its tier cap, so a T2+ node completes with capacity 1/1.
	_check(SkillTreeData.capacity_max_level(1) == 3, "T1 capacity max level 3")
	_check(SkillTreeData.capacity_max_level(2) == 1, "T2 capacity max level 1")
	_check(SkillTreeData.capacity_max_level(5) == 1, "T5 capacity max level 1")
	_check(SkillTreeData.capacity_max_units(1, 3) == 3, "T1 capacity Lv3 -> 3 units")
	_check(SkillTreeData.capacity_max_units(2, 3) == 2, "T2 capacity Lv3 would still be 2 units")
	_check(SkillTreeData.capacity_max_units(2, 1) == 2, "T2 capacity Lv1 -> 2 units")
	_check(_gs.skill_upgrade_level("2-A", "capacity") == 1, "2-A capacity stopped at Lv1 (got %d)" % _gs.skill_upgrade_level("2-A", "capacity"))
	_check(_gs.tower_max_units("2-A") == 2, "2-A max 2 units (got %d)" % _gs.tower_max_units("2-A"))
	_check(_gs.upgrade_cost_for("2-A", "capacity") == 0, "2-A capacity Lv2 cost 0 (blocked)")
	_check(not _gs.can_upgrade_track("2-A", "capacity"), "2-A capacity Lv2 not upgradeable")
	_check(not _gs.upgrade_track("2-A", "capacity"), "2-A capacity Lv2 purchase refused")
	_check(_gs.is_node_completed("2-A"), "2-A completed with capacity 1/1 (power/middle 3/3)")
	_check(_gs.skill_upgrade_level("5-A", "capacity") == 1, "5-A capacity stopped at Lv1 (got %d)" % _gs.skill_upgrade_level("5-A", "capacity"))
	_check(_gs.tower_max_units("5-A") == 2, "5-A max 2 units (got %d)" % _gs.tower_max_units("5-A"))
	_check(not _gs.can_upgrade_track("5-A", "capacity"), "5-A capacity Lv2 not upgradeable")
	# T1 keeps the full ladder: 1-A capacity Lv3 -> 3 units.
	_check(_gs.skill_upgrade_level("1-A", "capacity") == 3, "1-A capacity reached Lv3")
	_check(_gs.tower_max_units("1-A") == 3, "1-A max 3 units")
	# NOTE (2026-12-04, Ch.88): the old "maxed at Lv3" check used
	# can_upgrade_track, but 1-A has an optional Lv4 purchase
	# (Ch.77, 2000 gold) past the completion cap — so at Lv3 the
	# next capacity purchase is Lv4, not "no upgrade available".
	_check(_gs.upgrade_cost_for("1-A", "capacity") == 2000, "1-A capacity Lv4 (optional) costs 2000 after completion")
	# Range lane middle track: 1-D is attack_range.
	_reset_skill_state()
	_gs.gold = 600
	_gs.evolution_stones = 1
	_check(_gs.unlock_tower("1-D"), "unlock 1-D")
	_check(_gs.upgrade_track("1-D", "middle"), "1-D middle Lv1")
	_check(is_equal_approx(_gs.tower_range_mult("1-D"), 1.1), "1-D (attack_range lane) range x1.1")
	_check(is_equal_approx(_gs.tower_attack_speed_mult("1-D"), 1.0), "1-D speed x1.0")

	# --- 5. Save / load round-trip + old-save compat ---
	_gs.save_game()
	var saved_gold: int = _gs.gold
	var saved_stones: int = _gs.evolution_stones
	_gs.skill_unlocked = {}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 0
	_gs.gold = 0
	_gs.load_save()
	_check(_gs.is_tower_unlocked("1-D"), "save/load: 1-D still unlocked")
	_check(_gs.skill_upgrade_level("1-D", "middle") == 1, "save/load: 1-D middle still Lv1")
	_check(_gs.gold == saved_gold and _gs.evolution_stones == saved_stones, "save/load: gold/stones persist (%d/%d)" % [saved_gold, saved_stones])
	# Old save without the skill_tree key -> defaults, no crash.
	# The deadlock grant applies here too: 0 unlocks + 0 stones
	# loads as the 3 starting stones (a pre-skill-tree save is in
	# exactly the same stuck position as a fresh save).
	var old_save: Dictionary = {"save_version": 1, "cleared_stages": [], "checkpoint": {}, "selected_stage": "stage-1"}
	var f: FileAccess = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(old_save))
	f.close()
	_gs.load_save()
	_check(_gs.skill_unlocked.is_empty() and _gs.gold == 0 and _gs.evolution_stones == SkillTreeData.STARTING_EVOLUTION_STONES, "old save (no skill_tree key) -> defaults + 3 starting stones (got %d)" % _gs.evolution_stones)
	_check(_gs.node_status("1-A") == "available", "old save: 1-A available")
	# Fresh save (no file at all) -> 3 starting stones.
	DirAccess.remove_absolute(GameState.SAVE_PATH)
	_gs.load_save()
	_check(_gs.skill_unlocked.is_empty() and _gs.gold == 0 and _gs.evolution_stones == SkillTreeData.STARTING_EVOLUTION_STONES, "fresh save (no file) -> 3 starting stones (got %d)" % _gs.evolution_stones)
	_check(_gs.can_unlock_tower("1-A"), "fresh save: 1-A unlockable with starting stones")
	# Existing deadlock save (skill_tree key present, 0 unlocks,
	# 0 stones) -> the grant fires on load.
	var deadlock_save: Dictionary = {"save_version": 1, "cleared_stages": [], "checkpoint": {}, "selected_stage": "stage-1", "skill_tree": {"unlocked": [], "upgrades": {}, "evolution_stones": 0, "gold": 0}}
	f = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(deadlock_save))
	f.close()
	_gs.load_save()
	_check(_gs.evolution_stones == SkillTreeData.STARTING_EVOLUTION_STONES, "deadlock save (0 unlocks, 0 stones) -> 3 starting stones on load (got %d)" % _gs.evolution_stones)
	# No double grant: stones already held, or unlocks already made.
	var held_save: Dictionary = {"save_version": 1, "cleared_stages": [], "checkpoint": {}, "selected_stage": "stage-1", "skill_tree": {"unlocked": [], "upgrades": {}, "evolution_stones": 1, "gold": 0}}
	f = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(held_save))
	f.close()
	_gs.load_save()
	_check(_gs.evolution_stones == 1, "save holding 1 stone gets no top-up (got %d)" % _gs.evolution_stones)
	var unlocked_save: Dictionary = {"save_version": 1, "cleared_stages": [], "checkpoint": {}, "selected_stage": "stage-1", "skill_tree": {"unlocked": ["1-A"], "upgrades": {}, "evolution_stones": 0, "gold": 0}}
	f = FileAccess.open(GameState.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(unlocked_save))
	f.close()
	_gs.load_save()
	_check(_gs.evolution_stones == 0 and _gs.is_tower_unlocked("1-A"), "save with an unlock and 0 stones gets no top-up (got %d)" % _gs.evolution_stones)
	# One-time stage stone (2026-12-02, user): first clear +1,
	# repeat clear +0, and the claimed list survives save/load.
	_reset_skill_state()
	_check(_gs.grant_stage_evolution_stone("stage-1"), "first clear of stage-1 grants its stone")
	_check(_gs.evolution_stones == 1, "stage stone +1 (got %d)" % _gs.evolution_stones)
	_check(not _gs.grant_stage_evolution_stone("stage-1"), "repeat clear of stage-1 grants nothing")
	_check(_gs.evolution_stones == 1, "evo unchanged on repeat clear (got %d)" % _gs.evolution_stones)
	_check(_gs.grant_stage_evolution_stone("stage-2"), "first clear of stage-2 grants its stone")
	_check(_gs.evolution_stones == 2, "stage-2 stone +1 (got %d)" % _gs.evolution_stones)
	_gs.save_game()
	_gs.evolution_stones = 0
	_gs.evo_stone_stages = []
	_gs.load_save()
	_check(_gs.evolution_stones == 2 and _gs.has_stage_evolution_stone("stage-1") and _gs.has_stage_evolution_stone("stage-2"), "save/load: claimed stages persist (evo=%d)" % _gs.evolution_stones)
	_check(not _gs.grant_stage_evolution_stone("stage-1"), "loaded save: stage-1 still claimed")
	_reset_skill_state()
	_gs.save_game()

	# --- 6. Lobby UI smoke: fit (no scroll) + blind/reveal ---
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	_check(packed != null, "lobby scene loads")
	if packed == null:
		_finish()
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	_reset_skill_state()
	lobby.call("_open_skill_tree")
	await get_tree().process_frame
	_check(bool(lobby.get("_skill_overlay").visible), "skill overlay opens")
	var view: Control = lobby.get("_skill_view")
	_check(view != null, "skill view exists")
	if view != null:
		var btns: Dictionary = view.get("_node_buttons")
		_check(btns.size() == 34, "skill view has 34 node buttons (got %d)" % btns.size())
		var labels: Dictionary = view.get("_upgrade_labels")
		_check(labels.size() == 26, "skill view has 26 upgrade boxes (got %d)" % labels.size())
		# Blind, fresh state: ALL 34 nodes visible, locked ones
		# blinded (dimmed, "잠김" status) — never hidden.
		var visible_btns: int = 0
		for b in btns.values():
			if (b as Button).visible:
				visible_btns += 1
		_check(visible_btns == 34, "blind fresh: 34 visible node buttons (got %d)" % visible_btns)
		var fire2: Button = btns.get("fire-2", null) as Button
		_check(fire2 != null and fire2.visible, "blind fresh: fire-2 VISIBLE but blinded (prereq 1-D not completed)")
		var fire2_label: Label = (view.get("_node_status_labels") as Dictionary).get("fire-2", null) as Label
		_check(fire2_label != null and fire2_label.visible and str(fire2_label.text).begins_with("잠김"), "blind fresh: fire-2 status is 잠김 (got '%s')" % str(fire2_label.text if fire2_label != null else "?"))
		var visible_boxes: int = 0
		for l in labels.values():
			if (l as Label).visible:
				visible_boxes += 1
		_check(visible_boxes == 26, "blind fresh: 26 visible upgrade boxes (got %d)" % visible_boxes)
		# Fit: the view fills its host (a plain Control now — the
		# ScrollContainer is gone) and scales the grid to fit it.
		var host: Control = view.get_parent() as Control
		_check(host != null and not (host is ScrollContainer), "skill tree host is not a ScrollContainer")
		_check(view.size == host.size, "skill view fills its host (%s vs %s)" % [str(view.size), str(host.size)])
		var fit_scale: float = float(view.get("_scale"))
		_check(fit_scale > 0.8 and fit_scale <= 1.0, "fit scale readable (got %.2f)" % fit_scale)
		_check(view.size.x >= 1100 and view.size.y >= 240, "tree area is full-screen-sized (%s)" % str(view.size))
	# Select 1-A (fresh state: available), unlock via the button.
	_gs.evolution_stones = 1
	_gs.gold = 800
	lobby.call("_refresh_skill_panel")
	lobby.call("_on_skill_node_chosen", {"id": "fire-1", "name": "불씨\n정령"})
	_check(str(lobby.get("_skill_selected_tower")) == "1-D", "click fire-1 selects 1-D (got %s)" % str(lobby.get("_skill_selected_tower")))
	var unlock_btn: Button = lobby.get("_skill_unlock_button")
	_check(unlock_btn != null and unlock_btn.visible and not unlock_btn.disabled, "unlock button visible + enabled for available 1-D")
	lobby.call("_on_skill_unlock_pressed")
	_check(_gs.is_tower_unlocked("1-D"), "lobby unlock button unlocks 1-D")
	_check(_gs.evolution_stones == 0, "lobby unlock spent the stone")
	var up_btns: Dictionary = lobby.get("_skill_upgrade_buttons")
	var power_btn: Button = up_btns.get("power", null) as Button
	_check(power_btn != null and power_btn.visible and not power_btn.disabled, "upgrade buttons visible + enabled after unlock")
	lobby.call("_on_skill_upgrade_pressed", "power")
	_check(_gs.skill_upgrade_level("1-D", "power") == 1, "lobby upgrade button buys power Lv1")
	_check(_gs.gold == 200, "gold 800 -> 200 after lobby power upgrade (got %d)" % _gs.gold)
	# Blind -> available: finish 1-D (remaining 8 upgrades = 8136 gold;
	# _complete_node would re-unlock, so buy the rest directly) ->
	# fire-2 turns from blinded ("잠김") to "해금 가능" + unlockable.
	_gs.gold = 9000
	for track in SkillTreeData.TRACKS:
		while _gs.skill_upgrade_level("1-D", str(track)) < SkillTreeData.UPGRADE_MAX_LEVEL:
			_check(_gs.upgrade_track("1-D", str(track)), "complete 1-D: buy %s Lv %d" % [str(track), _gs.skill_upgrade_level("1-D", str(track)) + 1])
	_check(_gs.is_node_completed("1-D"), "1-D completed (all 3 tracks 3/3)")
	_gs.evolution_stones = 1
	lobby.call("_refresh_skill_panel")
	await get_tree().process_frame
	var btns2: Dictionary = view.get("_node_buttons")
	var fire2b: Button = btns2.get("fire-2", null) as Button
	_check(fire2b != null and fire2b.visible, "blind reveal: fire-2 still visible after 1-D completed")
	var fire2b_label: Label = (view.get("_node_status_labels") as Dictionary).get("fire-2", null) as Label
	_check(fire2b_label != null and str(fire2b_label.text).begins_with("해금 가능"), "blind reveal: fire-2 status is 해금 가능 after 1-D completed (got '%s')" % str(fire2b_label.text if fire2b_label != null else "?"))
	var labels2: Dictionary = view.get("_upgrade_labels")
	var fire1_box: Label = labels2.get("fire-1", null) as Label
	_check(fire1_box != null and fire1_box.visible, "blind reveal: fire-1->fire-2 edge box visible once 1-D completes")
	lobby.call("_on_skill_node_chosen", {"id": "fire-2", "name": "마그마\n토템"})
	_check(str(lobby.get("_skill_selected_tower")) == "2-F", "click fire-2 selects 2-F")
	_check(unlock_btn.visible and not unlock_btn.disabled, "unlock button enabled for revealed 2-F")
	lobby.queue_free()
	_finish()
