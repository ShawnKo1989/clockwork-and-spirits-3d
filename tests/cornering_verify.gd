extends Node
## Cornering + death-presentation probe (2026-12-03, Ch.78).
## Verifies the user's complaints:
##  (1) cornering: mobs turn corners as a rigid line (heading is a
##      pure function of path distance — every mob at the same
##      distance has the same heading). After the fix each mob
##      corners on its own (per-mob corner-cut arc + per-mob
##      heading lag), so headings at the same distance vary.
##  (2) line formation dissolved: wider speed spread + slow lane
##      sway spread the stream along the path.
##  (3) death: green/blue goo burst on death (NOT red blood —
##      all-ages), corpse stays ~3s (was ~1s), corpse budget
##      still caps simultaneous corpses.
##  (4) safety: mobs never leave the road (raw-centerline
##      lateral, same reference as the Ch.69 flood probe).
## Run headless (numeric checks only):
##   ~/godot/godot --headless --path <project> \
##     res://tests/cornering_verify.tscn
## Prints CORNERING_OK or CORNERING_FAIL with metrics.
## The GameState save is snapshotted and restored on exit.
## No towers: mobs walk unimpeded so the movement is observed
## cleanly. Ends at spawn_timer 26s (before the first leak).

const BEND_DIST: float = 52.0 # S1 U-map first bend (26 cells along row 3)
const BEND_POINT := Vector2(-25.0, -6.0) # cell (1,3) in world XZ
const MID_TURN: float = -0.785 # -45 deg: incoming -90 deg -> outgoing 0 deg
const WIN_LO: float = 44.0
const WIN_HI: float = 60.0
const BIN_W: float = 0.2
const BIN_N: int = 80 # (60-44)/0.2

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _checks_ok: int = 0
var _checks_fail: int = 0
var _fails: Array = []

var _bin_sum: Array = []
var _bin_sumsq: Array = []
var _bin_count: Array = []
var _max_abs_lat: float = 0.0
var _last_heading: Dictionary = {} # iid -> last rotation.y
var _cross_times: Array = [] # spawn_timer at mid-turn crossing
var _cross_apex: Array = [] # distance from bend point at crossing
var _spread_at_bend: float = -1.0 # along-path std when first mob hits 52
var _spread_done: bool = false
var _killed: Array = [] # enemy refs killed for the death test
var _kill_time: float = -1.0
var _kill_done: bool = false
var _goo_max: int = 0
var _goo_window_until: float = -1.0
var _corpse_at_2s: int = -1
var _corpse_at_3s: int = -1
var _max_dying: int = 0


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
		print("CORNERING_FAIL: GameState autoload missing")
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
	for i in range(BIN_N):
		_bin_sum.append(0.0)
		_bin_sumsq.append(0.0)
		_bin_count.append(0)
	_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(_battle)
	_step = 0


func _lateral_of(e) -> float:
	# Lateral offset from the RAW path centerline (_pos_at is the
	# raw polyline — the ground truth for containment).
	var center: Vector3 = e._pos_at(e.distance)
	var dir: Vector3 = Vector3(sin(e.rotation.y), 0.0, cos(e.rotation.y))
	var perp: Vector3 = Vector3(-dir.z, 0.0, dir.x)
	return (e.global_position - center).dot(perp)


func _count_goo() -> int:
	# Goo bursts are green (g>r, g>b) or blue (b>r, b>g) in the
	# battle effect list. The old death burst was brass (r~g>b).
	var n: int = 0
	for ef in _battle._effects:
		var mat: StandardMaterial3D = ef.get("mat", null) as StandardMaterial3D
		if mat == null:
			continue
		var c: Color = mat.albedo_color
		if (c.g > c.r and c.g > c.b and c.g > 0.45) or (c.b > c.r and c.b > c.g and c.b > 0.45):
			n += 1
	return n


func _count_dying() -> int:
	var n: int = 0
	for child in _battle.get_children():
		if child is Enemy and bool(child._dying):
			n += 1
	return n


func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			_battle.start_wave(0)
			Engine.time_scale = 4.0
			_frames = 0
			_step = 2
		2:
			_frames += 1
			var b: Battle = _battle
			if b.phase != "fighting":
				_check(false, "still fighting at sample end", "phase=%s" % str(b.phase))
				_finish()
				return
			# Death test: kill 12 mobs once at spawn_timer >= 15.
			if not _kill_done and b.spawn_timer >= 15.0:
				_kill_done = true
				_kill_time = float(b.spawn_timer)
				_goo_window_until = _kill_time + 1.0
				var picked: int = 0
				for e in b.enemies:
					if picked >= 12:
						break
					if e == null or not is_instance_valid(e) or not e.alive:
						continue
					if bool(e.def.get("isBoss", false)):
						continue
					if float(e.distance) < 10.0 or float(e.distance) > 40.0:
						continue
					_killed.append(e)
					e.take_damage(99999.0, "physical", {}, false)
					picked += 1
				print("[probe] death test: killed %d at t=%.1f" % [picked, _kill_time])
			# Goo window: max goo bursts in the 1s after the kills.
			if _kill_done and float(b.spawn_timer) <= _goo_window_until:
				_goo_max = maxi(_goo_max, _count_goo())
			# Corpse presence checks.
			if _kill_done and _corpse_at_2s < 0 and float(b.spawn_timer) >= _kill_time + 2.0:
				var alive_n: int = 0
				for e in _killed:
					if is_instance_valid(e):
						alive_n += 1
				_corpse_at_2s = alive_n
				print("[probe] corpses at +2.0s: %d/%d" % [_corpse_at_2s, _killed.size()])
			if _kill_done and _corpse_at_3s < 0 and float(b.spawn_timer) >= _kill_time + 3.2:
				var alive_n2: int = 0
				for e in _killed:
					if is_instance_valid(e):
						alive_n2 += 1
				_corpse_at_3s = alive_n2
				print("[probe] corpses at +3.2s: %d/%d" % [_corpse_at_3s, _killed.size()])
			_max_dying = maxi(_max_dying, _count_dying())
			# Corner sampling: bend-1 window.
			var win_dists: Array = []
			for e in b.enemies:
				if e == null or not is_instance_valid(e) or not e.alive:
					continue
				if bool(e.def.get("isBoss", false)):
					continue
				var d: float = float(e.distance)
				if d < WIN_LO or d > WIN_HI:
					continue
				win_dists.append(d)
				var lat: float = _lateral_of(e)
				_max_abs_lat = maxf(_max_abs_lat, absf(lat))
				var h: float = float(e.rotation.y)
				var bi: int = clampi(int((d - WIN_LO) / BIN_W), 0, BIN_N - 1)
				_bin_sum[bi] = float(_bin_sum[bi]) + h
				_bin_sumsq[bi] = float(_bin_sumsq[bi]) + h * h
				_bin_count[bi] = int(_bin_count[bi]) + 1
				# Mid-turn crossing: heading rises through -45 deg.
				var iid: int = e.get_instance_id()
				if _last_heading.has(iid):
					var prev: float = float(_last_heading[iid])
					if prev < MID_TURN and h >= MID_TURN:
						_cross_times.append(float(b.spawn_timer))
						var p: Vector2 = Vector2(e.global_position.x, e.global_position.z)
						_cross_apex.append(p.distance_to(BEND_POINT))
				_last_heading[iid] = h
			# Along-path spread the first time a mob reaches the bend.
			if not _spread_done and not win_dists.is_empty():
				var hit: bool = false
				for d2 in win_dists:
					if float(d2) >= BEND_DIST:
						hit = true
				if hit:
					_spread_done = true
					var mean: float = 0.0
					for d3 in win_dists:
						mean += float(d3)
					mean /= float(win_dists.size())
					var vs: float = 0.0
					for d4 in win_dists:
						var dd: float = float(d4) - mean
						vs += dd * dd
					_spread_at_bend = sqrt(vs / float(win_dists.size()))
					print("[probe] along-path spread at bend: std=%.2f n=%d" % [_spread_at_bend, win_dists.size()])
			if b.spawn_timer >= 26.0 or b._flood_spawned >= 800:
				_step = 3
			elif _frames > 60 * 180:
				_check(false, "sample timeout", "spawn_timer=%.1f" % b.spawn_timer)
				_finish()
				return
		3:
			# Heading variation within a 0.2-distance bin: the core
			# cornering check. Before the fix heading is a pure
			# function of distance (std ~0.07 from the chord slope
			# across the bin). After the fix per-mob arcs + heading
			# lag spread headings at the same distance.
			var max_std: float = 0.0
			var bins_used: int = 0
			for bi in range(BIN_N):
				var n: int = int(_bin_count[bi])
				if n < 5:
					continue
				bins_used += 1
				var mean: float = float(_bin_sum[bi]) / float(n)
				var var_sum: float = float(_bin_sumsq[bi]) / float(n) - mean * mean
				var std: float = sqrt(maxf(var_sum, 0.0))
				max_std = maxf(max_std, std)
			print("[probe] heading in-bin std: max=%.3f bins=%d crossings=%d" % [max_std, bins_used, _cross_times.size()])
			_check(max_std > 0.18, "heading varies per mob", "max_std=%.3f" % max_std)
			_check(_max_abs_lat <= 2.5, "mobs stay on road", "max|lateral|=%.2f" % _max_abs_lat)
			_check(_goo_max >= 6, "goo bursts on death", "goo_max=%d" % _goo_max)
			_check(_corpse_at_2s == _killed.size() and _killed.size() >= 10, "corpses present at +2.0s", "got %d/%d" % [_corpse_at_2s, _killed.size()])
			_check(_corpse_at_3s == 0, "corpses freed by +3.2s", "got %d" % _corpse_at_3s)
			_check(_max_dying <= 40, "corpse budget holds", "max_dying=%d" % _max_dying)
			# Report-only: turn-time spread, apex scatter, path spread.
			if _cross_times.size() >= 5:
				var m: float = 0.0
				for t in _cross_times:
					m += float(t)
				m /= float(_cross_times.size())
				var vs2: float = 0.0
				for t2 in _cross_times:
					var dd2: float = float(t2) - m
					vs2 += dd2 * dd2
				print("[probe] turn-time spread: std=%.2f n=%d" % [sqrt(vs2 / float(_cross_times.size())), _cross_times.size()])
			if _cross_apex.size() >= 5:
				var ma: float = 0.0
				for a in _cross_apex:
					ma += float(a)
				ma /= float(_cross_apex.size())
				var vs3: float = 0.0
				for a2 in _cross_apex:
					var dd3: float = float(a2) - ma
					vs3 += dd3 * dd3
				print("[probe] apex distance-from-bend: mean=%.2f std=%.2f n=%d" % [ma, sqrt(vs3 / float(_cross_apex.size())), _cross_apex.size()])
			if _spread_at_bend >= 0.0:
				print("[probe] along-path spread at bend: std=%.2f" % _spread_at_bend)
			_finish()


func _finish() -> void:
	Engine.time_scale = 1.0
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_restore()
	if _checks_fail == 0:
		print("CORNERING_OK checks=%d" % _checks_ok)
		get_tree().quit(0)
	else:
		print("CORNERING_FAIL ok=%d fail=%d fails=%s" % [_checks_ok, _checks_fail, str(_fails)])
		get_tree().quit(1)
