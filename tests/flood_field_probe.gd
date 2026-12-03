extends Node
## Two-stone flood probe (2026-12-03, verification only).
## Run headless:
##   FLOOD_FIELD="2-B,2-L" FLOOD_TS=1.0 ~/godot/godot --headless --path <project> res://tests/flood_field_probe.tscn
## Unlocks the named towers (comma-separated, 2 ids for a 2-stone
## field), maxes their upgrades (power 3 / middle 3 / capacity at
## the tier cap: T1 -> 3 units, T2+ -> 2 units), places them on
## best-coverage slots, starts the Stage-1 flood, and reports the
## outcome. FLOOD_TS defaults to 1.0 (real-time ground truth; the
## known per-frame fire-cap bug understates DPS at 8x, so 1x is
## the arbiter). Prints FLOOD_FIELD_PROBE_DONE phase=...
## The GameState save is snapshotted and restored on exit.

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("FLOOD_FIELD_PROBE_FAIL: GameState autoload missing")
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
	var field_spec: String = OS.get_environment("FLOOD_FIELD")
	if field_spec.is_empty():
		field_spec = "2-B,2-L"
	var ids: Array = []
	for part in field_spec.split(","):
		var tid: String = str(part).strip_edges()
		if not tid.is_empty():
			ids.append(tid)
	var unlocked: Dictionary = {}
	var upgrades: Dictionary = {}
	for tid in ids:
		unlocked[tid] = true
		var tier: int = int(str(tid).split("-")[0])
		upgrades[tid] = {"power": 3, "middle": 3, "capacity": 3 if tier <= 1 else 1}
	# Spawn skills for the flood mix (comma-separated P-SPAWN-* ids;
	# empty = no spawn skills, so the flood is basic mobs only).
	for part in OS.get_environment("FLOOD_SPAWNS").split(","):
		var pid: String = str(part).strip_edges()
		if not pid.is_empty():
			unlocked[pid] = true
	_gs.skill_unlocked = unlocked
	_gs.skill_upgrades = upgrades
	_gs.evolution_stones = 2
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.save_game()
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)
	_step = 0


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
			print("[probe] placed %d towers (field=%d)" % [placed, b.field.size()])
			b.start_wave(0)
			print("[probe] flood started: total=%d queue=%d" % [b._flood_total, b.spawn_events.size()])
			Engine.time_scale = float(OS.get_environment("FLOOD_TS")) if not OS.get_environment("FLOOD_TS").is_empty() else 1.0
			print("[probe] time_scale=%s" % str(Engine.time_scale))
			_frames = 0
			_step = 2
		2:
			_frames += 1
			if _frames % 600 == 0:
				print("[probe] t=%d frames phase=%s lives=%d kills=%d gold=%d spawned=%d/%d enemies=%d" % [
					_frames, _battle.phase, _battle.lives, _battle.kills, _battle.gold,
					_battle._flood_spawned, _battle._flood_total, _battle.enemies.size()])
			if _battle.phase != "fighting":
				Engine.time_scale = 1.0
				print("[probe] RESULT phase=%s lives=%d kills=%d gold=%d evo=%d spawned=%d/%d final_boss_dead=%s" % [
					_battle.phase, _battle.lives, _battle.kills, _battle.gold,
					_battle.evolution_stones, _battle._flood_spawned, _battle._flood_total,
					str(_battle._final_boss_dead)])
				_restore()
				print("FLOOD_FIELD_PROBE_DONE phase=%s" % _battle.phase)
				get_tree().quit(0)
			elif _frames > 60 * 300:
				Engine.time_scale = 1.0
				print("[probe] TIMEOUT phase=%s lives=%d kills=%d spawned=%d/%d" % [
					_battle.phase, _battle.lives, _battle.kills, _battle._flood_spawned, _battle._flood_total])
				_restore()
				print("FLOOD_FIELD_PROBE_DONE phase=timeout")
				get_tree().quit(0)
