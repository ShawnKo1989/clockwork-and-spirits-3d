extends Node
## TEMP shot: Stage-1 core closeup (verify the red crystal reads red).
## Run under Xvfb: xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot
## --path <project> --resolution 1280x720 res://tests/core_closeup_shot.tscn
## Captures ~/workspace/battle-verification/core_closeup.png.

const OUT_DIR := "/home/hatch/workspace/battle-verification"


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var packed: PackedScene = load("res://scenes/main.tscn")
	var battle: Battle = packed.instantiate()
	add_child(battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	# Core cell (0,25) -> world (-9,25) on the 2x-long pilot map. Pan + zoom in on it.
	battle.cam_target = Vector3(-9.0, 0.0, 25.0)
	battle.ortho_size = 14.0
	battle._update_camera()
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	var err: Error = img.save_png(OUT_DIR + "/core_closeup.png")
	print("[shot] core_closeup -> %s" % ("OK" if err == OK else "ERR %d" % err))
	get_tree().quit(0 if err == OK else 1)
