extends Node
## 2-K curse info + element-colored hit flash render shots
## (2026-12-04, Ch.83). Real-game renders (not composites):
##   (1) curse_info_2k.png — 2-K 심연의 제단 selected; info panel
##       shows curse "반경 4칸" and buff "반경 1칸" (curse split
##       from the buff auraRadius in Ch.83);
##   (2) flash_fire.png — a slime mid-flash in orange after a fire hit;
##   (3) flash_frost.png — a slime mid-flash in blue after a frost hit.
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot \
##     --path <project> --resolution 1280x720 \
##     res://tests/curse_flash_shot.tscn
## Captures into ~/workspace/curse-flash-verification/.
## Prints CURSE_FLASH_SHOT_OK on success. The GameState save is
## snapshotted and restored.
## NOTE: the sequence runs in _ready with explicit awaits (NOT a
## _process step machine — awaiting inside _process re-enters the same
## step on the next frame and captures the wrong selection).

const OUT_DIR := "/home/hatch/workspace/curse-flash-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null


func _capture(path: String) -> bool:
	await get_tree().process_frame
	await get_tree().process_frame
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


func _finish(ok: bool) -> void:
	_restore()
	print("CURSE_FLASH_SHOT_%s" % ("OK" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if _gs == null:
		print("CURSE_FLASH_SHOT_FAIL: GameState autoload missing")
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
	_gs.skill_unlocked = {"1-A": true, "1-B": true, "1-D": true, "1-E": true, "2-K": true}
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
	await get_tree().process_frame
	await get_tree().process_frame
	_run()


func _run() -> void:
	var b: Battle = _battle
	# Central base slot with free neighbours (so the 3x3 buff square
	# reads populated, like the Ch.81 shot).
	var best: Vector2i = Vector2i(-1, -1)
	var best_score: int = -1
	for y in range(b.rows):
		for x in range(b.cols):
			var c: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(c) or b.field.has(c):
				continue
			var score: int = 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var t: Vector2i = c + Vector2i(dx, dy)
					if b.is_slot_cell(t) and not b.field.has(t):
						score += 1
			var center_dist: int = absi(x - b.cols / 2) + absi(y - b.rows / 2)
			score -= center_dist
			if score > best_score:
				best_score = score
				best = c
	if best == Vector2i(-1, -1):
		_finish(false)
		return
	b._on_build_card_pressed("2-K")
	if not b._place_tower_at(best):
		_finish(false)
		return
	var fills: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var fill_ids: Array = ["1-A", "1-B", "1-D", "1-E"]
	for i in range(fills.size()):
		var cell: Vector2i = best + (fills[i] as Vector2i)
		if not b.is_slot_cell(cell) or b.field.has(cell):
			continue
		b._on_build_card_pressed(str(fill_ids[i]))
		if b.placing_def.is_empty():
			continue
		b._place_tower_at(cell)
	b._cancel_placing()
	var altar: Tower = b.field.get(best, null)
	if altar == null:
		_finish(false)
		return
	# Shot 1: 2-K selected — info panel with curse 반경 4칸 + buff 반경 1칸.
	var k2def: Dictionary = b.data.towers.get("2-K", {})
	print("[shot] 2-K stats text: %s" % b._tower_stats_text(k2def).replace("\n", " / "))
	b._select_tower(altar)
	b._update_range_aura()
	_fit_camera(b, b.cell_to_world(best), 8.0)
	var ok1: bool = await _capture(OUT_DIR + "/curse_info_2k.png")
	if not ok1:
		_finish(false)
		return
	# Shots 2-3: one slime next to the 1-D (fire) tower, one next to
	# the 1-E (frost) tower; hit each manually and capture 2 frames
	# later — well inside the 0.12s flash window. No wave is started,
	# so the teleported mobs stay put.
	var ok2: bool = await _flash_shot(b, "1-D", "fire", OUT_DIR + "/flash_fire.png")
	if not ok2:
		_finish(false)
		return
	var ok3: bool = await _flash_shot(b, "1-E", "frost", OUT_DIR + "/flash_frost.png")
	_finish(ok1 and ok2 and ok3)


func _flash_shot(b: Battle, tower_id: String, damage_type: String, path: String) -> bool:
	var tower: Tower = null
	for cell in b.field.keys():
		var t: Tower = b.field[cell]
		if str(t.def.get("id", "")) == tower_id:
			tower = t
			break
	if tower == null:
		print("[shot] tower %s not on field" % tower_id)
		return false
	b._spawn_enemy("e-s1-basic")
	if b.enemies.is_empty():
		print("[shot] no enemy spawned for %s" % damage_type)
		return false
	var e: Enemy = b.enemies[b.enemies.size() - 1] as Enemy
	# Teleporting global_position does NOT stick: _process recomputes
	# it from _smooth_pos_at(distance) every frame. Instead, park the
	# mob ON the path at the point nearest the tower and freeze it
	# (speed_scale 0) so it stays in frame for the capture.
	var best_d: float = 0.0
	var best_dist: float = 1e9
	var d: float = 0.0
	while d <= e.path_total:
		var pd: float = e._smooth_pos_at(d).distance_to(tower.global_position)
		if pd < best_dist:
			best_dist = pd
			best_d = d
		d += 0.5
	e.distance = best_d
	e.speed_scale = 0.0
	e.lane_offset = 0.0
	await get_tree().process_frame
	print("[shot] %s mob parked at path distance %.1f, %.2f tiles from %s (pos %s)" % [damage_type, best_d, best_dist / Battle.TILE, tower_id, str(e.global_position)])
	_fit_camera(b, (tower.global_position + e.global_position) * 0.5, 7.0)
	await get_tree().process_frame
	# Hit twice: the flash lasts only 0.12s, and _capture awaits 2
	# more frames before grabbing the viewport — the second hit
	# refreshes the flash right before that wait, so the capture is
	# at most 2 frames after a hit (inside 0.12s at >= 20 FPS).
	# Two 5.0 hits (10 total) cannot kill a 22-HP slime.
	e.take_damage(5.0, damage_type, {}, false)
	print("[shot] %s hit 1: flash_time=%.3f hero=%s" % [damage_type, e._flash_time, str(e._hero_body)])
	await get_tree().process_frame
	e.take_damage(5.0, damage_type, {}, false)
	print("[shot] %s hit 2: flash_time=%.3f" % [damage_type, e._flash_time])
	# TEST-ONLY hold: the real flash lasts 0.12s, but Xvfb/Mesa runs
	# so few FPS that the 2-frame capture wait can outlast it. Hold
	# the flash on for the capture (game code untouched — the probe
	# verifies the real 0.12s duration programmatically).
	e._flash_time = 1.0
	_fit_camera(b, (tower.global_position + e.global_position) * 0.5, 6.0)
	var ok: bool = await _capture(path)
	return ok
