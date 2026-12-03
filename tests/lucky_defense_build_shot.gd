extends Node
## Real-render Lucky Defense build-phase screenshots (2026-12-02).
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/lucky_defense_build_shot.tscn
## Captures into ~/workspace/gallery-verification/:
##   lucky-defense-build.png         build list (six T1 unlocked)
##   lucky-defense-build-placed.png  2 towers placed, counts updated
## Prints LUCKY_DEFENSE_BUILD_SHOT_OK on success. The GameState
## save is snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/gallery-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("LUCKY_DEFENSE_BUILD_SHOT_FAIL: GameState autoload missing")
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
	# Six T1 towers unlocked so the build list is full.
	_gs.skill_unlocked = {"1-A": true, "1-C": true, "1-D": true, "1-E": true, "1-F": true, "1-H": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 500
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("LUCKY_DEFENSE_BUILD_SHOT_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var battle: Battle = packed.instantiate()
	add_child(battle)
	for i in range(5):
		await get_tree().process_frame
	print("[state] build list entries=%d closed=%s" % [battle._build_list.size(), str(battle._build_closed)])
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] build phase draw calls in frame: %d" % draws)
	var ok1: bool = _capture(OUT_DIR + "/lucky-defense-build.png")

	# Place 1-A and 1-C via card + slot, then capture again.
	_place_via_card(battle, "1-A")
	_place_via_card(battle, "1-C")
	for i in range(5):
		await get_tree().process_frame
	print("[state] field=%d remaining 1-A=%d 1-C=%d" % [battle.field.size(), battle._build_remaining("1-A"), battle._build_remaining("1-C")])
	var ok2: bool = _capture(OUT_DIR + "/lucky-defense-build-placed.png")
	_restore()
	if ok1 and ok2:
		print("LUCKY_DEFENSE_BUILD_SHOT_OK")
		get_tree().quit(0)
	else:
		print("LUCKY_DEFENSE_BUILD_SHOT_FAIL: captures ok=%s/%s" % [str(ok1), str(ok2)])
		get_tree().quit(1)


func _place_via_card(b: Battle, tower_id: String) -> void:
	if b.placing_def.is_empty() or b._build_selected_id != tower_id:
		b._on_build_card_pressed(tower_id)
	if b.placing_def.is_empty():
		return
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				b._place_tower_at(cell)
				return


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
