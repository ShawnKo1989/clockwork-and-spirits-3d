extends Node
## Real-render verification for the 2026-12-03 stages 2-10 maps
## (user-drawn S2-7 + approved S8-10 proposal).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/stage_maps_shot.tscn
## Captures into ~/workspace/stage-maps-verification/:
##   stage-N.png  (N = 2..10) — full map, camera fitted, 3 towers
##   placed (one on a normal hill pad, one on a tall pad when the
##   stage has one, one next to a core) so the hill pads + towers
##   on them render.
## Also asserts per stage (printed, and STAGE_MAPS_SHOT_OK/FAIL):
##   * battle loads: grid, entrances, main path length, cores
##   * slot cells == slotCount - locked; cores are not slots
##   * hill pads visible (always on classic stages), pad_top_y 0.5
##     (0.85 on tall pads)
##   * towers placed on hills stand at the hilltop y
## Prints STAGE_MAPS_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/stage-maps-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _failures: Array = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("STAGE_MAPS_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
	}
	_gs.skill_unlocked = {"1-A": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 500
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	# Optional: shoot a single stage, e.g. `godot ... res://tests/stage_maps_shot.tscn -- 5`
	var only: int = -1
	for a in OS.get_cmdline_user_args():
		if a.is_valid_int() and int(a) >= 2 and int(a) <= 10:
			only = int(a)
	for n in range(2, 11):
		if only >= 0 and n != only:
			continue
		await _shoot_stage(n)
	_restore()
	if _failures.is_empty():
		print("STAGE_MAPS_SHOT_OK")
		get_tree().quit(0)
	else:
		print("STAGE_MAPS_SHOT_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _shoot_stage(n: int) -> void:
	_gs.selected_stage = "stage-%d" % n
	_gs.start_with_carryover = false
	var packed: PackedScene = load("res://scenes/main.tscn")
	var battle: Battle = packed.instantiate()
	add_child(battle)
	for i in range(5):
		await get_tree().process_frame
	var st: Dictionary = battle.stage
	_check(battle.cols == int(st.get("cols", 0)) and battle.rows == int(st.get("rows", 0)),
		"S%d battle grid %dx%d" % [n, battle.cols, battle.rows])
	_check(battle.path_worlds.size() == (st.get("paths", []) as Array).size(),
		"S%d path_worlds %d == entrances" % [n, battle.path_worlds.size()])
	var cores: Array = st.get("cores", [st.get("core", [])])
	_check(battle.core_cells.size() == cores.size(),
		"S%d core_cells %d == cores %d" % [n, battle.core_cells.size(), cores.size()])
	for cc in cores:
		_check(battle.core_cells.has(Vector2i(int(cc[0]), int(cc[1]))),
			"S%d core %s loaded" % [n, str(cc)])
	# Every path ends at a core cell.
	for pi in range(battle.path_worlds.size()):
		var wpts: Array = battle.path_worlds[pi]
		var end_cell: Vector2i = battle.world_to_cell(Vector3((wpts[wpts.size() - 1] as Vector3).x, 0, (wpts[wpts.size() - 1] as Vector3).z))
		_check(battle.core_cells.has(end_cell),
			"S%d path %d ends at core %s" % [n, pi, str(end_cell)])
	# Slot accounting.
	var counted: int = 0
	for y in range(battle.rows):
		for x in range(battle.cols):
			if battle.is_slot_cell(Vector2i(x, y)):
				counted += 1
	_check(counted == int(st.get("slotCount", 0)) - battle.locked_cells.size(),
		"S%d slots %d == slotCount-locked %d" % [n, counted, int(st.get("slotCount", 0)) - battle.locked_cells.size()])
	for cc in cores:
		_check(not battle.is_slot_cell(Vector2i(int(cc[0]), int(cc[1]))),
			"S%d core %s is not a slot" % [n, str(cc)])
	# Hill pads: always visible, tops at 0.5 / 0.85.
	_check(battle._pad_mesh != null and battle._pad_mesh.visible,
		"S%d hill pads visible" % n)
	var probe: Vector2i = Vector2i(-1, -1)
	for y in range(battle.rows):
		for x in range(battle.cols):
			var cell: Vector2i = Vector2i(x, y)
			if battle.is_slot_cell(cell) and not battle.tall_pad_cells.has(cell):
				probe = cell
				break
		if probe.x >= 0:
			break
	_check(probe.x >= 0 and is_equal_approx(battle.pad_top_y(probe), 0.5),
		"S%d hill pad top y 0.5" % n)
	for tc in battle.tall_pad_cells.keys():
		_check(is_equal_approx(battle.pad_top_y(tc), 0.85),
			"S%d tall pad %s top y 0.85" % [n, str(tc)])
	# Place demo towers: first normal hill pad, first tall pad,
	# and a slot next to the first core — they must stand on the
	# hilltop, not sink into it.
	var tower_def: Dictionary = battle.data.tower("1-A")
	var placed: Array = []
	if probe.x >= 0:
		battle.placing_def = tower_def
		if battle._place_tower_at(probe):
			placed.append(probe)
	battle._cancel_placing()
	if not battle.tall_pad_cells.is_empty():
		var tp: Vector2i = battle.tall_pad_cells.keys()[0]
		battle.placing_def = tower_def
		if battle._place_tower_at(tp):
			placed.append(tp)
		battle._cancel_placing()
	var near_core: Vector2i = Vector2i(-1, -1)
	var c0: Vector2i = Vector2i(int(cores[0][0]), int(cores[0][1]))
	for d in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(2, 0), Vector2i(0, 2)]:
		var cand: Vector2i = c0 + d
		if battle.is_slot_cell(cand) and not battle.field.has(cand):
			near_core = cand
			break
	if near_core.x >= 0:
		battle.placing_def = tower_def
		if battle._place_tower_at(near_core):
			placed.append(near_core)
		battle._cancel_placing()
	for cell in placed:
		var t: Tower = battle.field[cell]
		_check(is_equal_approx(t.position.y, battle.pad_top_y(cell)),
			"S%d tower on %s stands at hilltop y %.2f" % [n, str(cell), t.position.y])
	# Fit the whole map in frame: ortho height covers rows, width
	# covers cols at 1280x720 (aspect 16:9).
	var aspect: float = 1280.0 / 720.0
	battle.ortho_size = maxf(float(battle.rows) * Battle.TILE * 1.12,
		float(battle.cols) * Battle.TILE / aspect * 1.12)
	battle.cam_target = Vector3.ZERO
	battle._update_camera()
	for i in range(3):
		await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] S%d frame draw calls: %d (towers=%d)" % [n, draws, battle.field.size()])
	var ok: bool = await _capture(OUT_DIR + "/stage-%d.png" % n)
	_check(ok, "S%d screenshot saved" % n)
	battle.queue_free()
	for i in range(2):
		await get_tree().process_frame


func _capture(path: String) -> bool:
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d" % [path, img.get_width(), img.get_height()])
	return img.save_png(path) == OK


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
