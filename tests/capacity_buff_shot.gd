extends Node
## Square buff-aura render shots (2026-12-03, Ch.73).
## Real-game renders (not composites):
##   (1) buff_square_1c.png — 1-C 마력 수정 selected; the buff area is a
##       green SQUARE (9x9 tiles) on the floor, with attacker towers
##       inside the square;
##   (2) buff_ellipse_1a.png — 1-A 녹슨 태엽 selected; attack range stays
##       the gold 2:1 ELLIPSE (contrast: only buff towers < T5 are square).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot \
##     --path <project> --resolution 1280x720 \
##     res://tests/capacity_buff_shot.tscn
## Captures into ~/workspace/capacity-buff-verification/:
##   buff_square_1c.png, buff_ellipse_1a.png
## Prints CAPACITY_BUFF_SHOT_OK on success. The GameState save is
## snapshotted and restored.

const OUT_DIR := "/home/hatch/workspace/capacity-buff-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _base: Vector2i = Vector2i(-1, -1)
var _atk_cell: Vector2i = Vector2i(-1, -1)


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


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if _gs == null:
		print("CAPACITY_BUFF_SHOT_FAIL: GameState autoload missing")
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
	_gs.skill_unlocked = {"1-A": true, "1-B": true, "1-C": true, "1-D": true, "1-E": true}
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


func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			# Find a base slot near the map center with free slots inside
			# Chebyshev 4 (so the 9x9 square is visibly populated).
			var b: Battle = _battle
			var best: Vector2i = Vector2i(-1, -1)
			var best_score: int = -1
			for y in range(b.rows):
				for x in range(b.cols):
					var c: Vector2i = Vector2i(x, y)
					if not b.is_slot_cell(c) or b.field.has(c):
						continue
					var score: int = 0
					for dy in range(-4, 5):
						for dx in range(-4, 5):
							var t: Vector2i = c + Vector2i(dx, dy)
							if b.is_slot_cell(t) and not b.field.has(t):
								score += 1
					# Prefer the central band (near the middle of the map).
					var center_dist: int = absi(x - b.cols / 2) + absi(y - b.rows / 2)
					score -= center_dist
					if score > best_score:
						best_score = score
						best = c
			if best == Vector2i(-1, -1):
				_finish(false)
				return
			_base = best
			b._on_build_card_pressed("1-C")
			if not b._place_tower_at(_base):
				_finish(false)
				return
			# Fill a few slots inside the 9x9 square with attackers.
			var fills: Array = [Vector2i(4, 0), Vector2i(-4, 0), Vector2i(0, 4), Vector2i(0, -4), Vector2i(4, 4), Vector2i(-4, -4)]
			var fill_ids: Array = ["1-A", "1-B", "1-D", "1-E", "1-A", "1-B"]
			for i in range(fills.size()):
				var cell: Vector2i = _base + (fills[i] as Vector2i)
				if not b.is_slot_cell(cell) or b.field.has(cell):
					continue
				b._on_build_card_pressed(str(fill_ids[i]))
				if b.placing_def.is_empty():
					continue
				if not b._place_tower_at(cell):
					continue
				if _atk_cell == Vector2i(-1, -1) and str(fill_ids[i]) == "1-A":
					_atk_cell = cell
			b._cancel_placing()
			var sup: Tower = b.field.get(_base, null)
			if sup == null:
				_finish(false)
				return
			b._select_tower(sup)
			b._update_range_aura()
			print("[shot] base=%s world=%s aura_visible=%s aura_scale=%s" % [str(_base), str(b.cell_to_world(_base)), str(b._range_aura.visible), str(b._range_aura.scale)])
			_fit_camera(b, b.cell_to_world(_base), 12.0)
			print("[shot] cam_target=%s ortho=%s" % [str(b.cam_target), str(b.ortho_size)])
			_step = 2
		2:
			# Shot 1: 1-C selected — green square 9x9.
			# Re-fit right before capture (the camera is only moved by
			# input, but re-fitting is cheap insurance).
			_battle._select_tower(_battle.field.get(_base, null))
			_battle._update_range_aura()
			_fit_camera(_battle, _battle.cell_to_world(_base), 12.0)
			if await _capture(OUT_DIR + "/buff_square_1c.png"):
				_step = 3
			else:
				_finish(false)
		3:
			# Shot 2: 1-A selected — gold ellipse (contrast).
			var b: Battle = _battle
			var atk: Tower = b.field.get(_atk_cell, null)
			if atk == null:
				_finish(false)
				return
			b._select_tower(atk)
			b._update_range_aura()
			_fit_camera(b, b.cell_to_world(_atk_cell), 12.0)
			print("[shot] atk=%s world=%s aura_visible=%s aura_scale=%s" % [str(_atk_cell), str(b.cell_to_world(_atk_cell)), str(b._range_aura.visible), str(b._range_aura.scale)])
			_step = 4
		4:
			_battle._select_tower(_battle.field.get(_atk_cell, null))
			_battle._update_range_aura()
			_fit_camera(_battle, _battle.cell_to_world(_atk_cell), 12.0)
			if await _capture(OUT_DIR + "/buff_ellipse_1a.png"):
				_finish(true)
			else:
				_finish(false)
		_:
			pass
	_frames += 1
	if _frames > 60 * 60:
		_finish(false)


func _finish(ok: bool) -> void:
	Engine.time_scale = 1.0
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_restore()
	if ok:
		print("CAPACITY_BUFF_SHOT_OK")
		get_tree().quit(0)
	else:
		print("CAPACITY_BUFF_SHOT_FAIL")
		get_tree().quit(1)
