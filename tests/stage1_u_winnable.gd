extends Node
## Stage-1 U-shape winnability probe (2026-12-03, Ch.61).
## Question: can the progression-relevant fields clear the 500-mob
## flood on the NEW 28x13 U-shape map, in the REAL game (lanes,
## choke bunching, per-frame firing -- all things the Python sim
## approximates or ignores)?
## Fields (S1U_FIELD env, default "3stone"):
##   3stone: 2-B x2 + 2-L x2 + 1-A x3, all maxed (power 3 / middle
##     3 / capacity 3), 3 starting evolution stones -- the field a
##     new player fields after the starting-stones-3 decision.
##     Sim (tools/sim_flood.py, 3 seeds): 9-12 leaks, boss escapes
##     with 193-260 HP left -- in the real game that is a 2-star
##     clear (Ch.59: boss escape costs 1 life, stage still clears
##     when the field empties), IF the real game agrees.
##   1D2B: 1-D x3 + 2-B x2, all maxed, 2 stones -- the only 2-stone
##     field that cleared the old serpentine in the sim.
##     Sim: CLEAR, 1-2 leaks, boss killed.
## Placement mirrors the sim's greedy best-coverage slots
## (_best_slot, same as flood_winnable_probe.gd). Towers are
## placed before the start button, construction closes on start.
## Time scale: FLOOD_TS env, default 2.0. The known per-frame
## fire-cap bug (tower DPS collapses at low FPS) makes high
## time_scale pessimistic, so 8x is NOT used here; the probe
## prints its average FPS so the result can be judged.
## Run under Xvfb + Mesa, NOT headless:
##   S1U_FIELD=3stone FLOOD_TS=2.0 xvfb-run -a \
##     -s "-screen 0 1280x720x24" ~/godot/godot --path <project> \
##     --resolution 1280x720 res://tests/stage1_u_winnable.tscn
## Prints STAGE1U_WINNABLE phase=... lives=... kills=... stars=...
## boss_dead=... boss_escaped=... fps=... The GameState save is
## snapshotted and restored on exit.

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _t0: int = 0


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


func _best_slot(b: Battle, range_tiles: float) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_n: int = -1
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(cell) or b.field.has(cell):
				continue
			var w: Vector3 = b.cell_to_world(cell)
			var n: int = 0
			for pt in b.path_world:
				if w.distance_to(pt as Vector3) <= range_tiles * Battle.TILE:
					n += 1
			if n > best_n:
				best_n = n
				best = cell
	return best


func _place_via_card(b: Battle, tower_id: String) -> bool:
	if b.placing_def.is_empty() or b._build_selected_id != tower_id:
		b._on_build_card_pressed(tower_id)
	if b.placing_def.is_empty():
		return false
	var cell: Vector2i = _best_slot(b, float(b.data.tower(tower_id).get("range", 3.0)))
	if cell == Vector2i(-1, -1):
		return false
	return b._place_tower_at(cell)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAGE1U_WINNABLE_FAIL: GameState autoload missing")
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
	var field: String = OS.get_environment("S1U_FIELD")
	if field.is_empty():
		field = "3stone"
	var ids: Array = []
	var stones: int = 3
	if field == "1D2B":
		ids = ["1-D", "2-B"]
		stones = 2
	else:
		field = "3stone"
		ids = ["2-B", "2-L", "1-A"]
		stones = 3
	var unlocked: Dictionary = {}
	var upgrades: Dictionary = {}
	for tid in ids:
		unlocked[tid] = true
		upgrades[tid] = {"power": 3, "middle": 3, "capacity": 3}
	_gs.skill_unlocked = unlocked
	_gs.skill_upgrades = upgrades
	_gs.evolution_stones = stones
	_gs.gold = 500
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.save_game()
	print("[probe] field=%s ids=%s stones=%d" % [field, str(ids), stones])
	_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(_battle)
	_step = 0
	_t0 = Time.get_ticks_msec()


func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			var b: Battle = _battle
			var ids: Array = []
			for e in b._build_list:
				ids.append(str(e.get("tower_id", "")))
			print("[probe] build list: %s" % str(ids))
			var placed: int = 0
			for tid in ids:
				while b._build_remaining(tid) > 0:
					if not _place_via_card(b, tid):
						break
					placed += 1
			print("[probe] placed %d towers (field=%d), capacities: %s" % [
				placed, b.field.size(),
				str(ids.map(func(t: String) -> int: return b._build_capacity_of(t)))])
			var cells: Array = []
			for c in b.field.keys():
				cells.append(str(c))
			print("[probe] tower cells: %s" % str(cells))
			b.start_wave(0)
			print("[probe] flood started: total=%d queue=%d" % [b._flood_total, b.spawn_events.size()])
			Engine.time_scale = float(OS.get_environment("FLOOD_TS")) if not OS.get_environment("FLOOD_TS").is_empty() else 2.0
			print("[probe] time_scale=%s" % str(Engine.time_scale))
			_frames = 0
			_t0 = Time.get_ticks_msec()
			_step = 2
		2:
			_frames += 1
			if _frames % 600 == 0:
				print("[probe] t=%d frames phase=%s lives=%d kills=%d gold=%d spawned=%d/%d enemies=%d" % [
					_frames, _battle.phase, _battle.lives, _battle.kills, _battle.gold,
					_battle._flood_spawned, _battle._flood_total, _battle.enemies.size()])
			if _battle.phase != "fighting":
				Engine.time_scale = 1.0
				var wall_s: float = float(Time.get_ticks_msec() - _t0) / 1000.0
				var fps: float = float(_frames) / maxf(wall_s, 0.01)
				var stars: int = -1
				if str(_battle.phase) == "won":
					stars = _battle._compute_stars()
				print("[probe] RESULT phase=%s lives=%d/%d kills=%d gold=%d spawned=%d/%d final_boss_dead=%s final_boss_escaped=%s stars=%d fps=%.1f" % [
					_battle.phase, _battle.lives, _battle.max_lives, _battle.kills, _battle.gold,
					_battle._flood_spawned, _battle._flood_total,
					str(_battle._final_boss_dead), str(_battle._final_boss_escaped), stars, fps])
				_restore()
				print("STAGE1U_WINNABLE phase=%s stars=%d" % [_battle.phase, stars])
				get_tree().quit(0)
			elif _frames > 60 * 300:
				Engine.time_scale = 1.0
				print("[probe] TIMEOUT phase=%s lives=%d kills=%d spawned=%d/%d" % [
					_battle.phase, _battle.lives, _battle.kills, _battle._flood_spawned, _battle._flood_total])
				_restore()
				print("STAGE1U_WINNABLE phase=timeout")
				get_tree().quit(0)
