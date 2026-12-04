extends Node
## Flamethrower jet + element projectile color render shots
## (2026-12-03, Ch.82). Real-game renders (not composites).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot \
##     --path <project> --resolution 1280x720 \
##     res://tests/flame_jet_shot.tscn
## Captures into ~/workspace/flame-jet-verification/:
##   flame_jet_1.png / flame_jet_2.png (2-B jet mid-fire, closeup)
##   proj_colors.png (fire/frost/spark/physical projectiles in flight)
##   flame_jet_wide.png (wider battle shot)
## Prints FLAME_JET_SHOT_OK. The GameState save is snapshotted
## and restored.

const OUT_DIR := "/home/hatch/workspace/flame-jet-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _wait: int = 0
var _cells: Array = []
var _center: Vector3 = Vector3.ZERO
var _towers: Dictionary = {}


func _capture(path: String) -> bool:
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		return false
	var err: Error = img.save_png(path)
	print("[shot] %s -> %s" % [path, "OK" if err == OK else "ERR %d" % err])
	return err == OK


func _fit_camera(b: Battle, target: Vector3, ortho: float) -> void:
	b.cam_target = target
	b.ortho_size = ortho
	b._update_camera()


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
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if _gs == null:
		print("FLAME_JET_SHOT_FAIL: GameState autoload missing")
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
	_gs.skill_unlocked = {}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 10
	_gs.gold = 500
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.save_game()
	_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(_battle)
	_step = 0


func _place_one(b: Battle, tid: String, pool: Array) -> Tower:
	_gs.skill_unlocked = {tid: true}
	b._rebuild_build_list()
	b._on_build_card_pressed(tid)
	if b.placing_def.is_empty():
		print("[shot] card %s not placeable" % tid)
		return null
	for cell in pool:
		if b.field.has(cell):
			continue
		if b._place_tower_at(cell):
			print("[shot] placed %s at %s" % [tid, str(cell)])
			return b.field[cell]
	print("[shot] place %s FAILED" % tid)
	return null


func _nearest_enemy(b: Battle, from_pos: Vector3, max_d: float) -> Enemy:
	var best: Enemy = null
	var best_d: float = 1e9
	for e in b.enemies:
		if e == null or not is_instance_valid(e) or not e.alive:
			continue
		if bool(e.def.get("isBoss", false)):
			continue
		var d: float = from_pos.distance_to(e.global_position)
		if d < best_d and d <= max_d:
			best_d = d
			best = e
	return best


func _process(_delta: float) -> void:
	if _battle == null:
		return
	match _step:
		0:
			_step = 1
		1:
			var b: Battle = _battle
			var slots: Array = []
			for y in range(b.rows):
				for x in range(b.cols):
					var c: Vector2i = Vector2i(x, y)
					if b.is_slot_cell(c) and not b.field.has(c):
						slots.append(c)
			var pool: Array = []
			for c in slots:
				if c.y >= 4 and c.y <= 5:
					pool.append(c)
			for c in slots:
				if c.y < 4 or c.y > 5:
					pool.append(c)
			for tid in ["2-B", "1-D", "1-E", "2-E", "1-A"]:
				var t: Tower = _place_one(b, tid, pool)
				if t != null:
					_towers[tid] = t
					_cells.append(t.slot)
			b._cancel_placing()
			if _towers.is_empty():
				_finish(false)
				return
			var sum: Vector3 = Vector3.ZERO
			for c in _cells:
				sum += b.cell_to_world(c)
			_center = sum / float(_cells.size())
			_fit_camera(b, _center, 11.0)
			b.start_wave(0)
			Engine.time_scale = 1.0
			_step = 2
		2:
			# Wait for an enemy inside 2-B's range, then fire the jet
			# manually so the capture timing is deterministic.
			# Target choice: most eastward enemy at a similar row, so
			# the jet points right across the screen (a nearest-enemy
			# pick sometimes aims up/back and foreshortens the cone).
			var b2: Battle = _battle
			var t2b: Tower = _towers.get("2-B", null)
			if t2b == null:
				_finish(false)
				return
			var e: Enemy = null
			var best_score: float = -1e9
			for en in b2.enemies:
				if en == null or not is_instance_valid(en) or not en.alive:
					continue
				if bool(en.def.get("isBoss", false)):
					continue
				var d: float = t2b.global_position.distance_to(en.global_position)
				if d > 2.5 * Battle.TILE:
					continue
				var score: float = (en.global_position.x - t2b.global_position.x) - 1.5 * absf(en.global_position.z - t2b.global_position.z)
				if score > best_score:
					best_score = score
					e = en
			if e != null:
				var off: Vector3 = e.global_position - t2b.global_position
				print("[shot] 2-B manual fire at offset %s dist %.2f" % [str(off), off.length()])
				b2._fire_at(t2b.muzzle_world_position(), e, t2b.def, 1.0)
				_wait = 0
				_step = 3
			elif _frames > 60 * 60:
				print("[shot] no enemy in 2-B range in time")
				_finish(false)
				return
		3:
			_wait += 1
			if _wait == 4:
				var jets: int = 0
				for ef in _battle._effects:
					if str(ef.get("kind", "")) == "jet":
						jets += 1
				print("[shot] jet effects alive at capture: %d" % jets)
				_capture(OUT_DIR + "/flame_jet_1.png")
			elif _wait == 12:
				if _capture(OUT_DIR + "/flame_jet_2.png"):
					_step = 4
				else:
					_finish(false)
		4:
			# Force-fire one tower per element so their projectiles
			# are mid-flight together for the color shot.
			var b3: Battle = _battle
			for tid in ["1-D", "1-E", "2-E", "1-A"]:
				var t: Tower = _towers.get(tid, null)
				if t == null:
					continue
				var rng: float = float(t.def.get("range", 3.0)) * Battle.TILE
				var en: Enemy = _nearest_enemy(b3, t.global_position, rng)
				if en != null:
					b3._fire_at(t.muzzle_world_position(), en, t.def, 1.0)
			_wait = 0
			_step = 5
		5:
			_wait += 1
			if _wait == 8:
				if _capture(OUT_DIR + "/proj_colors.png"):
					_step = 6
				else:
					_finish(false)
		6:
			_fit_camera(_battle, _center, 20.0)
			_wait = 0
			_step = 7
		7:
			_wait += 1
			if _wait >= 3:
				if _capture(OUT_DIR + "/flame_jet_wide.png"):
					_finish(true)
				else:
					_finish(false)
		_:
			pass
	_frames += 1
	if _frames > 60 * 180:
		_finish(false)


func _finish(ok: bool) -> void:
	Engine.time_scale = 1.0
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_restore()
	if ok:
		print("FLAME_JET_SHOT_OK")
		get_tree().quit(0)
	else:
		print("FLAME_JET_SHOT_FAIL")
		get_tree().quit(1)
