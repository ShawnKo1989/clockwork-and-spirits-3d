extends Node
## Real-render new-8 build-phase screenshots (2026-12-02, worker A).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/new8_shot.tscn
## Captures into ~/workspace/gallery-verification/:
##   new8-build-list.png  build list with exactly the 8 new towers
##   new8-placed.png      all 8 placed on path-near slots
## Prints NEW8_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/gallery-verification"
const NEW8: Array = ["2-L", "3-I", "3-J", "4-I", "4-J", "4-K", "5-G", "5-H"]

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("NEW8_SHOT_FAIL: GameState autoload missing")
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
	var unlocked: Dictionary = {}
	for tid in NEW8:
		unlocked[tid] = true
	_gs.skill_unlocked = unlocked
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 0
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("NEW8_SHOT_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var battle: Battle = packed.instantiate()
	add_child(battle)
	for i in range(5):
		await get_tree().process_frame
	print("[state] build list entries=%d" % battle._build_list.size())
	var ok1: bool = _capture(OUT_DIR + "/new8-build-list.png")

	# Place all 8 on the path-nearest slots (same order as
	# tests/new8_verify.gd), then capture the field.
	var slots: Array = _slots_near_path(battle, 8)
	for i in range(mini(8, slots.size())):
		_place_at(battle, NEW8[i], slots[i] as Vector2i)
	for i in range(5):
		await get_tree().process_frame
	print("[state] field=%d" % battle.field.size())
	var ok2: bool = _capture(OUT_DIR + "/new8-placed.png")
	_restore()
	if ok1 and ok2:
		print("NEW8_SHOT_OK")
		get_tree().quit(0)
	else:
		print("NEW8_SHOT_FAIL: captures ok=%s/%s" % [str(ok1), str(ok2)])
		get_tree().quit(1)


func _slots_near_path(b: Battle, n: int) -> Array:
	var stage: Dictionary = b.data.stage("stage-1")
	var cells: Array = DataLoader._stage_path_cells(stage)
	var scored: Array = []
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(cell):
				continue
			var best: int = 99
			for c in cells:
				var d: int = abs(int(c[0]) - x) + abs(int(c[1]) - y)
				best = mini(best, d)
			scored.append([best, cell])
	scored.sort_custom(func(a: Array, c: Array) -> bool: return int(a[0]) < int(c[0]))
	var out: Array = []
	for s in scored:
		out.append(s[1])
		if out.size() >= n:
			break
	return out


func _place_at(b: Battle, tower_id: String, cell: Vector2i) -> void:
	if b.placing_def.is_empty() or b._build_selected_id != tower_id:
		b._on_build_card_pressed(tower_id)
	if b.placing_def.is_empty():
		return
	b._place_tower_at(cell)


func _capture(path: String) -> bool:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		print("[capture] no viewport texture for ", path)
		return false
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d" % [path, img.get_width(), img.get_height()])
	var err: int = img.save_png(path)
	return err == OK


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
