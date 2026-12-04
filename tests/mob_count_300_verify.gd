extends Node
## Mob-count +300 verification probe (2026-12-04, Ch.87).
## User: +300 mobs on every stage — S1 800, S2 1000, S3 1200,
## S4 1400, S5 1600, S6 1800, S7 2000, S8 2200, S9 2400, S10 2600.
## Checks:
##  * DATA: waves.json per-stage non-boss totals — S1 185 (composition
##    source only, flood cycles it up), S2 700, S3 900, S4 1400,
##    S5 1600, S6 1800, S7 2000, S8 2200, S9 2400, S10 2600;
##    boss spawn counts unchanged (2/3/3/4/4/5/5/6/6/6);
##    _flood_target_total(n) == 800 + 200*(n-1) for n = 1..10.
##  * LIVE (flood stages S1-S3, all spawn skills unlocked):
##    _flood_total 800/1000/1200, queue size total+1, exactly one
##    boss (the final boss) queued LAST and alone, archetype mix
##    matches the cycled composition, S1 spawn times step 0.05s.
## Run headless (numeric checks only):
##   ~/godot/godot --headless --path <project> \
##     res://tests/mob_count_300_verify.tscn
## Prints MOB_COUNT_300_OK or MOB_COUNT_300_FAIL with check counts.
## The GameState save is snapshotted and restored on exit.

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _checks_ok: int = 0
var _checks_fail: int = 0
var _fails: Array = []

const EXPECT_WAVES_NONBOSS: Dictionary = {
	"stage-1": 185, "stage-2": 700, "stage-3": 900, "stage-4": 1400,
	"stage-5": 1600, "stage-6": 1800, "stage-7": 2000, "stage-8": 2200,
	"stage-9": 2400, "stage-10": 2600,
}
const EXPECT_BOSS_SPAWNS: Dictionary = {
	"stage-1": 2, "stage-2": 3, "stage-3": 3, "stage-4": 4,
	"stage-5": 4, "stage-6": 5, "stage-7": 5, "stage-8": 6,
	"stage-9": 6, "stage-10": 6,
}
const EXPECT_FLOOD_TOTAL: Dictionary = {
	"stage-1": 800, "stage-2": 1000, "stage-3": 1200,
}
# Cycled composition mix (all spawn skills unlocked) — simulated
# from _build_flood_queue logic (see /tmp/flood_gold_sim.py).
const EXPECT_MIX: Dictionary = {
	"stage-1": {"e-s1-basic": 460, "e-s1-fast": 162, "e-s1-tank": 94, "e-s1-special": 52, "e-s1-flying": 32},
	"stage-2": {"e-s2-basic": 490, "e-s2-fast": 277, "e-s2-tank": 97, "e-s2-special": 87, "e-s2-variant-slime-wind": 49},
	"stage-3": {"e-s3-basic": 707, "e-s3-fast": 246, "e-s3-tank": 154, "e-s3-special": 93},
}
const EXPECT_BOSS: Dictionary = {
	"stage-1": "e-s1-boss-10", "stage-2": "e-s2-boss-15", "stage-3": "e-s3-boss-15",
}


func _check(ok: bool, label: String, detail: String = "") -> void:
	if ok:
		_checks_ok += 1
	else:
		_checks_fail += 1
		_fails.append(label + (" " + detail if not detail.is_empty() else ""))
		print("[probe] FAIL: %s %s" % [label, detail])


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


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("MOB_COUNT_300_FAIL: GameState autoload missing")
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
	# Unlock every spawn passive so the flood uses the full mix.
	var unlocked: Dictionary = {}
	for pid in ["P-SPAWN-WINGED", "P-SPAWN-MUSHROOM", "P-SPAWN-BOAR", "P-SPAWN-RABBIT",
			"P-SPAWN-S2", "P-SPAWN-S3", "P-SPAWN-S4", "P-SPAWN-S5", "P-SPAWN-S6",
			"P-SPAWN-S7", "P-SPAWN-S8", "P-SPAWN-S9", "P-SPAWN-S10"]:
		unlocked[pid] = true
	_gs.skill_unlocked = unlocked
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 500
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.save_game()
	_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(_battle)
	_step = 0


func _base_id(eid: String) -> String:
	if eid.ends_with("-elite"):
		return eid.substr(0, eid.length() - 6)
	return eid


func _check_data() -> void:
	var b: Battle = _battle
	for n in range(1, 11):
		var sid: String = "stage-%d" % n
		var nonboss: int = 0
		var boss_n: int = 0
		for w in b.data.waves_for_stage(sid):
			for g in w.get("spawns", []):
				if bool(b.data.enemy(str(g.get("enemyId", ""))).get("isBoss", false)):
					boss_n += int(g.get("count", 0))
				else:
					nonboss += int(g.get("count", 0))
		_check(nonboss == int(EXPECT_WAVES_NONBOSS[sid]),
			"%s waves non-boss %d" % [sid, int(EXPECT_WAVES_NONBOSS[sid])], "got %d" % nonboss)
		_check(boss_n == int(EXPECT_BOSS_SPAWNS[sid]),
			"%s boss spawns %d" % [sid, int(EXPECT_BOSS_SPAWNS[sid])], "got %d" % boss_n)
		var want_target: int = 800 + 200 * (n - 1)
		_check(b._flood_target_total(n, nonboss) == want_target,
			"%s flood target %d" % [sid, want_target], "got %d" % b._flood_target_total(n, nonboss))


func _check_live_queue(sid: String) -> void:
	var b: Battle = _battle
	var total: int = int(EXPECT_FLOOD_TOTAL[sid])
	_check(b.phase == "fighting", "%s flood started" % sid, "phase=%s" % str(b.phase))
	_check(b._flood_total == total, "%s _flood_total %d" % [sid, total], "got %d" % b._flood_total)
	_check(b.spawn_events.size() == total + 1, "%s queue %d" % [sid, total + 1], "got %d" % b.spawn_events.size())
	var mobs: Array = []
	var bosses: Array = []
	for ev in b.spawn_events:
		if bool(b.data.enemy(str(ev["enemyId"])).get("isBoss", false)):
			bosses.append(ev)
		else:
			mobs.append(ev)
	_check(mobs.size() == total, "%s non-boss events %d" % [sid, total], "got %d" % mobs.size())
	_check(bosses.size() == 1, "%s exactly one boss" % sid, "got %d" % bosses.size())
	if bosses.size() == 1:
		_check(str(bosses[0]["enemyId"]) == str(EXPECT_BOSS[sid]),
			"%s final boss %s" % [sid, str(EXPECT_BOSS[sid])], "got %s" % str(bosses[0]["enemyId"]))
		var max_mob_t: float = 0.0
		for ev in mobs:
			max_mob_t = maxf(max_mob_t, float(ev["time"]))
		_check(float(bosses[0]["time"]) > max_mob_t,
			"%s boss last" % sid, "boss_t=%.2f max_mob_t=%.2f" % [float(bosses[0]["time"]), max_mob_t])
	if not b.spawn_events.is_empty():
		_check(bool(b.data.enemy(str(b.spawn_events[b.spawn_events.size() - 1]["enemyId"])).get("isBoss", false)),
			"%s boss is last event" % sid, "")
	# Archetype mix matches the cycled composition.
	var mix: Dictionary = {}
	for ev in mobs:
		var base: String = _base_id(str(ev["enemyId"]))
		mix[base] = int(mix.get(base, 0)) + 1
	var want_mix: Dictionary = EXPECT_MIX[sid]
	for k in want_mix.keys():
		_check(int(mix.get(k, 0)) == int(want_mix[k]),
			"%s mix %s %d" % [sid, k, int(want_mix[k])], "got %d" % int(mix.get(k, 0)))
	_check(mix.size() == want_mix.size(), "%s mix keys %d" % [sid, want_mix.size()], "got %d" % mix.size())
	# S1 has one entrance: spawn times step exactly 0.05s.
	if sid == "stage-1":
		var times: Array = []
		for ev in mobs:
			times.append(float(ev["time"]))
		times.sort()
		var gaps_ok: bool = true
		var min_gap: float = 999.0
		var max_gap: float = 0.0
		for i in range(1, times.size()):
			var gap: float = float(times[i]) - float(times[i - 1])
			min_gap = minf(min_gap, gap)
			max_gap = maxf(max_gap, gap)
			if gap < 0.04 or gap > 0.06:
				gaps_ok = false
		_check(gaps_ok, "S1 spawn steps 0.05s", "min=%.3f max=%.3f" % [min_gap, max_gap])
		_check(is_equal_approx(float(times[times.size() - 1]), (total - 1) * 0.05),
			"S1 last mob at %.2fs" % ((total - 1) * 0.05), "got %.2f" % float(times[times.size() - 1]))


func _rebuild_battle(sid: String) -> void:
	_battle.queue_free()
	_battle = null
	_gs.selected_stage = sid
	_gs.save_game()
	_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(_battle)


func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			_check_data()
			_battle.start_wave(0)
			_check_live_queue("stage-1")
			_step = 2
		2:
			_rebuild_battle("stage-2")
			_step = 3
		3:
			_battle.start_wave(0)
			_check_live_queue("stage-2")
			_step = 4
		4:
			_rebuild_battle("stage-3")
			_step = 5
		5:
			_battle.start_wave(0)
			_check_live_queue("stage-3")
			_finish()


func _finish() -> void:
	Engine.time_scale = 1.0
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_restore()
	if _checks_fail == 0:
		print("MOB_COUNT_300_OK checks=%d" % _checks_ok)
		get_tree().quit(0)
	else:
		print("MOB_COUNT_300_FAIL ok=%d fail=%d fails=%s" % [_checks_ok, _checks_fail, str(_fails)])
		get_tree().quit(1)
