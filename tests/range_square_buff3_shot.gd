extends Node
## Attack range square + buff 3x3 render shots (2026-12-03, Ch.81).
## Real-game renders (not composites):
##   (1) buff_square_1c_3x3.png — 1-C 마력 수정 selected; the buff area
##       is a small green SQUARE (3x3 tiles) covering only 1-C and its
##       immediate neighbours (Ch.81: was 9x9 in Ch.73);
##   (2) range_square_1a.png — 1-A 녹슨 태엽 selected; attack range is
##       a gold SQUARE (was the 2:1 ellipse).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot \
##     --path <project> --resolution 1280x720 \
##     res://tests/range_square_buff3_shot.tscn
## Captures into ~/workspace/range-square-verification/:
##   buff_square_1c_3x3.png, range_square_1a.png
## Prints RANGE_SQUARE_BUFF3_SHOT_OK on success. The GameState save is
## snapshotted and restored.
## NOTE: the sequence runs in _ready with explicit awaits (NOT a
## _process step machine — awaiting inside _process re-enters the same
## step on the next frame and captures the wrong selection).
## KNOWN LIMIT: the range aura is a translucent (alpha 0.75) plane and
## does NOT rasterize in Xvfb/Mesa (same as the Ch.73 buff square) —
## the renders show the correct setup/selection, but the square itself
## needs a real-device check. The functional probe
## (range_square_buff3_verify.gd, RANGE_SQUARE_BUFF3_OK) verifies the
## aura scale/texture/color programmatically.

const OUT_DIR := "/home/hatch/workspace/range-square-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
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


func _finish(ok: bool) -> void:
	_restore()
	print("RANGE_SQUARE_BUFF3_SHOT_%s" % ("OK" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if _gs == null:
		print("RANGE_SQUARE_BUFF3_SHOT_FAIL: GameState autoload missing")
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
	await get_tree().process_frame
	await get_tree().process_frame
	_run()


func _run() -> void:
	var b: Battle = _battle
	# Find a base slot near the map center with free slots at
	# Chebyshev 1 (so the 3x3 square is visibly populated).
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
	_base = best
	b._on_build_card_pressed("1-C")
	if not b._place_tower_at(_base):
		_finish(false)
		return
	# Fill the 3x3 neighbours with attackers (inside the square).
	var fills: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1)]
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
	# Shot 1: 1-C selected — small green square 3x3.
	b._select_tower(sup)
	b._update_range_aura()
	print("[shot] base=%s world=%s aura_visible=%s aura_scale=%s" % [str(_base), str(b.cell_to_world(_base)), str(b._range_aura.visible), str(b._range_aura.scale)])
	_fit_camera(b, b.cell_to_world(_base), 8.0)
	var ok1: bool = await _capture(OUT_DIR + "/buff_square_1c_3x3.png")
	if not ok1:
		_finish(false)
		return
	# Shot 2: 1-A selected — gold square (attack range).
	var atk: Tower = b.field.get(_atk_cell, null)
	if atk == null:
		_finish(false)
		return
	b._select_tower(atk)
	b._update_range_aura()
	# Same close camera as shot 1 (ortho 8) to rule out a camera issue.
	_fit_camera(b, b.cell_to_world(_atk_cell), 8.0)
	print("[shot] atk=%s world=%s aura_visible=%s aura_scale=%s" % [str(_atk_cell), str(b.cell_to_world(_atk_cell)), str(b._range_aura.visible), str(b._range_aura.scale)])
	var ok2: bool = await _capture(OUT_DIR + "/range_square_1a.png")
	_finish(ok1 and ok2)
