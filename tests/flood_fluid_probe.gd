extends Node
## Flood fluid-motion probe (2026-12-03, Ch.65).
## Verifies the user's two complaints are fixed:
##  (1) individual spawns — 1 mob per FLOOD_SPAWN_INTERVAL (0.05s),
##      random lateral position across the full entrance width,
##      shuffled type order, total 800, boss last alone;
##  (2) individual fluid movement — per-mob speed jitter, lateral
##      drift, neighbour separation, lateral spread at the first
##      bend, no perfect stacking, mobs never leave the road.
##  (3) S2/S3 queue regression (1000/1200, boss last, exact shares).
## Run headless (numeric checks only):
##   FLOOD_TS=4 ~/godot/godot --headless --path <project> \
##     res://tests/flood_fluid_probe.tscn
## Prints FLOOD_FLUID_OK or FLOOD_FLUID_FAIL with check counts.
## The GameState save is snapshotted and restored on exit.
## No towers: mobs walk unimpeded so the movement is observed
## cleanly. The probe ends sampling at spawn_timer 26s (before
## the first leak at ~48s), so the stage never ends mid-probe.

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _checks_ok: int = 0
var _checks_fail: int = 0
var _fails: Array = []

var _bend_lats: Array = [] # lateral offsets sampled near bend 1
var _bend_positions: Array = [] # Vector2 x/z of bend mobs, last sample frame
var _jitters: Array = []
var _drift_amps: Array = []
var _seen_mobs: Dictionary = {} # instance_id -> true (sample each mob once)
var _sep_active_max: float = 0.0
var _max_abs_lat: float = 0.0
var _sampled_bend_mobs: int = 0
var _min_pair_frames: Array = [] # per-frame min pairwise distance at the bend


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
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("FLOOD_FLUID_FAIL: GameState autoload missing")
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
	# Full S1 mix: unlock the spawn skills so rabbit / boar /
	# mushroom / winged mobs join the flood (otherwise slimes only
	# and the type-shuffle check is meaningless).
	var unlocked: Dictionary = {}
	for pid in ["P-SPAWN-WINGED", "P-SPAWN-MUSHROOM", "P-SPAWN-BOAR", "P-SPAWN-RABBIT"]:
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


func _lateral_of(e) -> float:
	# Lateral offset of an enemy from the path centerline, using its
	# own rotation (rotation.y = atan2(dir.x, dir.z)).
	var center: Vector3 = e._pos_at(e.distance)
	var dir: Vector3 = Vector3(sin(e.rotation.y), 0.0, cos(e.rotation.y))
	var perp: Vector3 = Vector3(-dir.z, 0.0, dir.x)
	return (e.global_position - center).dot(perp)


func _check_spawn_queue(b: Battle, total: int, label: String) -> void:
	var evs: Array = b.spawn_events
	var mobs: Array = []
	var bosses: Array = []
	for ev in evs:
		var edef: Dictionary = b.data.enemy(str(ev["enemyId"]))
		if bool(edef.get("isBoss", false)):
			bosses.append(ev)
		else:
			mobs.append(ev)
	_check(mobs.size() == total, label + " total", "got %d want %d" % [mobs.size(), total])
	_check(bosses.size() == 1, label + " one boss", "got %d" % bosses.size())
	if bosses.size() == 1:
		var bt: float = float(bosses[0]["time"])
		var max_mob_t: float = 0.0
		for ev in mobs:
			max_mob_t = maxf(max_mob_t, float(ev["time"]))
		_check(bt > max_mob_t, label + " boss last", "boss_t=%.2f max_mob_t=%.2f" % [bt, max_mob_t])
		_check(str(bosses[0]["enemyId"]) == str(b._final_boss_id), label + " boss id", str(bosses[0]["enemyId"]))
	# Boss event must be the last one in the sorted queue.
	if not evs.is_empty():
		_check(bool(b.data.enemy(str(evs[evs.size() - 1]["enemyId"])).get("isBoss", false)), label + " boss is last event", "")
	# Entrance shares: exact counts per pathIdx.
	var counts: Dictionary = {}
	for ev in mobs:
		var pi: int = int(ev.get("pathIdx", 0))
		counts[pi] = int(counts.get(pi, 0)) + 1
	var want: Array = b._split_spawn_count(total, maxi(1, b.path_worlds.size()))
	var shares_ok: bool = counts.size() == want.size()
	if shares_ok:
		for pi in range(want.size()):
			if int(counts.get(pi, 0)) != int(want[pi]):
				shares_ok = false
	_check(shares_ok, label + " entrance shares", "got %s want %s" % [str(counts), str(want)])


func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			# Start the S1 flood (no towers) and check the static queue.
			_battle.start_wave(0)
			Engine.time_scale = float(OS.get_environment("FLOOD_TS")) if not OS.get_environment("FLOOD_TS").is_empty() else 4.0
			print("[probe] flood started: total=%d queue=%d time_scale=%s" % [_battle._flood_total, _battle.spawn_events.size(), str(Engine.time_scale)])
			_check_spawn_queue(_battle, 800, "S1")
			# S1 has ONE entrance: mob times must step by exactly the
			# spawn interval, one mob per step, no shared times.
			var evs: Array = _battle.spawn_events
			var mobs: Array = []
			for ev in evs:
				if not bool(_battle.data.enemy(str(ev["enemyId"])).get("isBoss", false)):
					mobs.append(ev)
			var gaps_ok: bool = true
			var min_gap: float = 999.0
			for i in range(1, mobs.size()):
				var gap: float = float(mobs[i]["time"]) - float(mobs[i - 1]["time"])
				min_gap = minf(min_gap, gap)
				if gap < 0.04 or gap > 0.06:
					gaps_ok = false
			_check(gaps_ok, "S1 one-per-0.05s", "min_gap=%.4f" % min_gap)
			# Lanes: continuous random across the full wide-road width.
			var lanes: Array = []
			for ev in mobs:
				lanes.append(float(ev["lane"]))
			var distinct: Dictionary = {}
			var lmin: float = 999.0
			var lmax: float = -999.0
			for l in lanes:
				distinct[snappedf(float(l), 0.01)] = true
				lmin = minf(lmin, float(l))
				lmax = maxf(lmax, float(l))
			_check(distinct.size() >= 100, "S1 lanes continuous", "distinct=%d" % distinct.size())
			_check(lmin < -2.0 and lmax > 2.0, "S1 lanes cover width", "min=%.2f max=%.2f" % [lmin, lmax])
			# Type order: shuffled — no long runs of one type. S1 is
			# 56% slime, so random shuffling still gives runs up to
			# ~12; the unshuffled wave order gives runs up to 34 and
			# an all-slime opening. Both checks discriminate.
			var max_run: int = 1
			var run: int = 1
			for i in range(1, mobs.size()):
				if str(mobs[i]["enemyId"]) == str(mobs[i - 1]["enemyId"]):
					run += 1
					max_run = maxi(max_run, run)
				else:
					run = 1
			_check(max_run <= 15, "S1 types shuffled", "max_run=%d" % max_run)
			var first50: Array = mobs.slice(0, 50)
			var first_types: Dictionary = {}
			var first_nonbasic: int = 0
			for ev in first50:
				first_types[str(ev["enemyId"])] = true
				if str(ev["enemyId"]) != "e-s1-basic":
					first_nonbasic += 1
			_check(first_types.size() >= 3 and first_nonbasic >= 10, "S1 opening mixed", "types=%d nonbasic=%d/50" % [first_types.size(), first_nonbasic])
			_frames = 0
			_step = 2
		2:
			_frames += 1
			# Sample live mobs every frame while the flood runs.
			var b: Battle = _battle
			if b.phase != "fighting":
				_check(false, "S1 still fighting at sample end", "phase=%s" % str(b.phase))
				_finish()
				return
			# Per-mob params: sample each mob ONCE (by instance id) —
			# sampling only the first frame would see 1-2 mobs.
			for e in b.enemies:
				if e == null or not is_instance_valid(e) or not e.alive:
					continue
				if bool(e.def.get("isBoss", false)):
					continue
				var iid: int = e.get_instance_id()
				if _seen_mobs.has(iid):
					continue
				_seen_mobs[iid] = true
				_jitters.append(float(e.speed_jitter))
				_drift_amps.append(float(e.drift_amp))
			# Bend-1 region: S1 U-map first bend at distance ~52
			# (26 cells along row 3). Sample laterals + positions.
			var bend_now: Array = []
			for e in b.enemies:
				if e == null or not is_instance_valid(e) or not e.alive:
					continue
				if bool(e.def.get("isBoss", false)):
					continue
				if float(e.distance) >= 44.0 and float(e.distance) <= 60.0:
					var lat: float = _lateral_of(e)
					_bend_lats.append(lat)
					bend_now.append(Vector2(e.global_position.x, e.global_position.z))
					_max_abs_lat = maxf(_max_abs_lat, absf(lat))
			if not bend_now.is_empty():
				_bend_positions = bend_now
				_sampled_bend_mobs = bend_now.size()
				# Per-frame closest pair at the bend: a single frame can
				# catch two mobs mid-crossing, so the verdict uses the
				# MEDIAN over frames (persistent stacking), not the min.
				if bend_now.size() >= 5:
					var mp: float = 999.0
					for i in range(bend_now.size()):
						for k in range(i + 1, bend_now.size()):
							mp = minf(mp, (bend_now[i] as Vector2).distance_to(bend_now[k] as Vector2))
					_min_pair_frames.append(mp)
			# Separation activity: fraction of live mobs with a
			# nonzero push, tracked at its maximum over the run.
			var active: int = 0
			var total_live: int = 0
			for e in b.enemies:
				if e == null or not is_instance_valid(e) or not e.alive:
					continue
				if bool(e.def.get("isBoss", false)):
					continue
				total_live += 1
				if (e.sep_push as Vector2).length() > 0.01:
					active += 1
			if total_live > 0:
				_sep_active_max = maxf(_sep_active_max, float(active) / float(total_live))
			if b.spawn_timer >= 26.0 or b._flood_spawned >= 800:
				_step = 3
			elif _frames > 60 * 120:
				_check(false, "S1 sample timeout", "spawn_timer=%.1f" % b.spawn_timer)
				_finish()
				return
		3:
			# Live-movement checks from the accumulated samples.
			var jitter_ok: bool = not _jitters.is_empty()
			var jitter_distinct: Dictionary = {}
			for j in _jitters:
				if float(j) < 0.85 or float(j) > 1.15:
					jitter_ok = false
				jitter_distinct[snappedf(float(j), 0.01)] = true
			_check(jitter_ok, "jitter in [0.85,1.15]", "n=%d" % _jitters.size())
			_check(jitter_distinct.size() >= 10, "jitter varies", "distinct=%d" % jitter_distinct.size())
			var drift_ok: bool = not _drift_amps.is_empty()
			for d in _drift_amps:
				if float(d) < 0.25 or float(d) > 0.55:
					drift_ok = false
			_check(drift_ok, "drift_amp in [0.25,0.55]", "n=%d" % _drift_amps.size())
			_check(_bend_lats.size() >= 20, "bend samples", "n=%d" % _bend_lats.size())
			if _bend_lats.size() >= 20:
				var mean: float = 0.0
				for l in _bend_lats:
					mean += float(l)
				mean /= float(_bend_lats.size())
				var var_sum: float = 0.0
				var lmin2: float = 999.0
				var lmax2: float = -999.0
				for l in _bend_lats:
					var dd: float = float(l) - mean
					var_sum += dd * dd
					lmin2 = minf(lmin2, float(l))
					lmax2 = maxf(lmax2, float(l))
				var std: float = sqrt(var_sum / float(_bend_lats.size()))
				_check(std > 0.3, "bend lateral spread", "std=%.2f n=%d" % [std, _bend_lats.size()])
				_check(lmax2 - lmin2 > 0.8, "bend lateral range", "range=%.2f" % (lmax2 - lmin2))
			_check(_max_abs_lat <= 2.5, "mobs stay on road", "max|lateral|=%.2f" % _max_abs_lat)
			# Pairwise spacing on the last bend sample frame: a single
			# frame may catch two mobs mid-crossing, so the binding
			# check is the MEDIAN per-frame closest pair (persistent
			# stacking), with the last-frame min kept as a soft signal.
			if _bend_positions.size() >= 5:
				var min_pair: float = 999.0
				var close_pairs: int = 0
				var total_pairs: int = 0
				for i in range(_bend_positions.size()):
					for k in range(i + 1, _bend_positions.size()):
						var d: float = (_bend_positions[i] as Vector2).distance_to(_bend_positions[k] as Vector2)
						total_pairs += 1
						min_pair = minf(min_pair, d)
						if d < 0.3:
							close_pairs += 1
				_check(total_pairs == 0 or float(close_pairs) / float(total_pairs) < 0.25, "few close pairs", "%d/%d < 0.3" % [close_pairs, total_pairs])
			if not _min_pair_frames.is_empty():
				var sorted_mp: Array = _min_pair_frames.duplicate()
				sorted_mp.sort()
				var med: float = float(sorted_mp[sorted_mp.size() / 2])
				_check(med > 0.15, "no persistent stacking", "median min_pair=%.2f frames=%d" % [med, sorted_mp.size()])
			_check(_sep_active_max >= 0.1, "separation active", "max_active_frac=%.2f" % _sep_active_max)
			_step = 4
		4:
			# S2 queue regression: rebuild the battle for stage-2.
			_battle.queue_free()
			_battle = null
			_gs.selected_stage = "stage-2"
			_gs.save_game()
			_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
			add_child(_battle)
			_step = 5
		5:
			_battle.start_wave(0)
			_check_spawn_queue(_battle, 1000, "S2")
			_step = 6
		6:
			_battle.queue_free()
			_battle = null
			_gs.selected_stage = "stage-3"
			_gs.save_game()
			_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
			add_child(_battle)
			_step = 7
		7:
			_battle.start_wave(0)
			_check_spawn_queue(_battle, 1200, "S3")
			_finish()


func _finish() -> void:
	Engine.time_scale = 1.0
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_restore()
	if _checks_fail == 0:
		print("FLOOD_FLUID_OK checks=%d bend_samples=%d sep_active=%.2f" % [_checks_ok, _bend_lats.size(), _sep_active_max])
		get_tree().quit(0)
	else:
		print("FLOOD_FLUID_FAIL ok=%d fail=%d fails=%s" % [_checks_ok, _checks_fail, str(_fails)])
		get_tree().quit(1)
