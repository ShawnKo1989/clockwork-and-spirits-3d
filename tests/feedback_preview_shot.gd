extends Node
## PREVIEW ONLY (2026-12-02, feedback round): real-render preview of
## the user's feedback batch — NOT an image composite. Runs under
## Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/feedback_preview_shot.tscn
## Captures into ~/workspace/feedback-preview/:
##   feedback_prep.png   prep: semi-transparent pale pads (placing
##                         armed) + dark tone + wide path + 1/3 UI
##   feedback_wide.png   prep, zoomed out: whole dark map, wide
##                         path, pads across the field
##   feedback_fight.png  t~12s: 500-mob flood pouring in (bursts of
##                         10 every 0.5s), fast movement, dark tone,
##                         build row gone, 1/3 bottom UI
## Prints FEEDBACK_PREVIEW_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit. No commit, no push, no GDD,
## no web build — preview only. The user said this preview is NOT
## final ("확정은 아니고 추후에 수정할수도 있어").

const OUT_DIR := "/home/hatch/workspace/feedback-preview"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _shots: Dictionary = {}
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
	print("[shot] %s -> %s" % [path, "OK" if err == OK else "ERR %d" % err])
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
		# 1-A capacity 2 (max 3 units; CAPACITY_MAX_UNITS = [1,2,3,3])
		# — place 2, keep 1 in reserve so it can stay armed for the
		# pad shot; 1-C capacity 0 (1 unit).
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
			for i in range(2):
				_place(b, "1-A")
			_place(b, "1-C")
			# Arm 1-A once more (1 unit of capacity left) so the
			# slot pads are visible for the prep/wide shots.
			b._on_build_card_pressed("1-A")
			print("[shot] field: %d towers, lives=%d pads_visible=%s flood_total=%d" % [b.field.size(), b.lives, str(b._pad_mesh.visible) if b._pad_mesh != null else "?", b._flood_total])
			_shots["prep"] = await _capture(OUT_DIR + "/feedback_prep.png")
			# Wide shot: whole pilot map in one frame (zoom out, then
			# restore the gameplay camera before starting). The 2x-long
			# map is 52 world units tall, so ortho 56 frames it.
			var saved_target: Vector3 = b.cam_target
			var saved_ortho: float = b.ortho_size
			b.cam_target = Vector3.ZERO
			b.ortho_size = 56.0
			b._update_camera()
			_shots["wide"] = await _capture(OUT_DIR + "/feedback_wide.png")
			b.cam_target = saved_target
			b.ortho_size = saved_ortho
			b._update_camera()
			b._cancel_placing()
			b.start_wave(0)
			Engine.time_scale = 1.0
			_step = 2
		2:
			var b2: Battle = _battle
			if b2.wave_time >= 12.0 and not _shots.has("fight"):
				_shots["fight"] = await _capture(OUT_DIR + "/feedback_fight.png")
				print("[shot] fight: alive=%d spawned=%d/%d lives=%d kills=%d" % [b2.enemies.size(), b2._flood_spawned, b2._flood_total, b2.lives, b2.kills])
				_step = 3
			_frames += 1
			if _frames > 60 * 300:
				Engine.time_scale = 1.0
				print("[shot] TIMEOUT phase=%s wave_time=%.1f" % [b2.phase, b2.wave_time])
				_step = 3
		3:
			var ok: bool = true
			for key in ["prep", "wide", "fight"]:
				if not bool(_shots.get(key, false)):
					ok = false
					print("[shot] MISSING %s" % key)
			_restore()
			if ok:
				print("FEEDBACK_PREVIEW_SHOT_OK")
				get_tree().quit(0)
			else:
				print("FEEDBACK_PREVIEW_SHOT_FAIL")
				get_tree().quit(1)
