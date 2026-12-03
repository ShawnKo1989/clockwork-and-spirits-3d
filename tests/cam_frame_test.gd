extends Node
## PREVIEW ONLY (2026-12-02, camera framing test): find the camera
## framing that lets the map fill the viewport above the 1/3 bottom
## UI. Loads Stage 1 once, places towers, then captures the prep
## view under several camera settings. No commit, no push.
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/cam_frame_test.tscn

const OUT_DIR := "/home/hatch/workspace/bottom-ui-preview"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _capturing: bool = false


func _capture(path: String) -> bool:
	_capturing = true
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		_capturing = false
		return false
	var err: Error = img.save_png(path)
	print("[cam] %s -> %s" % [path, "OK" if err == OK else "ERR %d" % err])
	_capturing = false
	return err == OK


func _restore() -> void:
	if _gs != null and not _snap.is_empty():
		_gs.set("skill_unlocked", (_snap["unlocked"] as Dictionary).duplicate(true))
		_gs.set("skill_upgrades", (_snap["upgrades"] as Dictionary).duplicate(true))
		_gs.set("gold", int(_snap["gold"]))
		_gs.set("evolution_stones", int(_snap["evo"]))
		_gs.set("cleared_stages", (_snap["cleared"] as Array).duplicate())
		_gs.set("checkpoint", (_snap["checkpoint"] as Dictionary).duplicate(true))
		_gs.call("save_game")


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if _gs != null:
		_snap = {
			"unlocked": (_gs.get("skill_unlocked") as Dictionary).duplicate(true),
			"upgrades": (_gs.get("skill_upgrades") as Dictionary).duplicate(true),
			"gold": int(_gs.get("gold")),
			"evo": int(_gs.get("evolution_stones")),
			"cleared": (_gs.cleared_stages as Array).duplicate(),
			"checkpoint": (_gs.checkpoint as Dictionary).duplicate(true),
		}
		_gs.set("skill_unlocked", {"1-A": true, "1-C": true})
		_gs.set("skill_upgrades", {"1-A": {"power": 2, "middle": 1, "capacity": 2}, "1-C": {"power": 0, "middle": 1, "capacity": 0}})
		_gs.set("gold", 0)
		_gs.set("evolution_stones", 0)
		_gs.set("cleared_stages", [])
		_gs.set("checkpoint", {})
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)


func _place(b: Battle, tower_id: String) -> void:
	if b.placing_def.is_empty() or b._build_selected_id != tower_id:
		b._on_build_card_pressed(tower_id)
	if b.placing_def.is_empty():
		return
	var cell: Vector2i = b._best_coverage_slot(float(b.data.tower(tower_id).get("range", 3.0)))
	if cell != Vector2i(-1, -1):
		b._place_tower_at(cell)


func _process(_delta: float) -> void:
	if _capturing:
		return
	match _step:
		0:
			_step = 1
		1:
			var b: Battle = _battle
			for i in range(3):
				_place(b, "1-A")
			_place(b, "1-C")
			# A: default gameplay camera (ortho 24, entrance-biased).
			print("[cam] A default ortho=%.1f target=%s" % [b.ortho_size, str(b.cam_target)])
			await _capture(OUT_DIR + "/cam_a_default.png")
			# B: recenter on the map center, same zoom.
			b.cam_target = Vector3.ZERO
			b._update_camera()
			print("[cam] B center ortho=%.1f target=%s" % [b.ortho_size, str(b.cam_target)])
			await _capture(OUT_DIR + "/cam_b_center.png")
			# C: zoom in (ortho 18), map center.
			b.ortho_size = 18.0
			b._update_camera()
			print("[cam] C zoom-in ortho=%.1f target=%s" % [b.ortho_size, str(b.cam_target)])
			await _capture(OUT_DIR + "/cam_c_zoomin.png")
			# D: zoom out (ortho 32), map center.
			b.ortho_size = 32.0
			b._update_camera()
			print("[cam] D zoom-out ortho=%.1f target=%s" % [b.ortho_size, str(b.cam_target)])
			await _capture(OUT_DIR + "/cam_d_zoomout.png")
			_step = 2
		2:
			_restore()
			print("CAM_FRAME_TEST_OK")
			get_tree().quit(0)
