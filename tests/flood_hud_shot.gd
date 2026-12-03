extends Node
## Real-render Stage-1 flood + no-image HUD screenshots (2026-12-02).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/flood_hud_shot.tscn
## Captures into ~/workspace/battle-verification/:
##   flood_hud_prep.png    prep: build cards, top/bottom bars (no images),
##                         rune bar "핵 HP 20 / 20", clean pilot map
##   flood_hud_wide.png    prep, zoomed out: whole pilot map (path, choke,
##                         core, 6 decor props) in one frame
##   flood_hud_early.png   t~10s: mobs pouring in at the wide entrance
##   flood_hud_choke.png   t~40s: mobs bunching at the choke
##   flood_hud_boss.png    final boss on the field
##   flood_hud_clear.png   clear overlay after the flood is won
## Prints FLOOD_HUD_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit. Field: the lucky-test field
## (3x 1-A power Lv2 + 1-C support), which clears the flood.

const OUT_DIR := "/home/hatch/workspace/battle-verification"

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


func _boss_alive() -> bool:
	for e in _battle.enemies:
		if is_instance_valid(e) and e.alive and bool(e.def.get("isBoss", false)):
			return true
	return false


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
			print("[shot] field: %d towers, lives=%d core_mode=%s" % [b.field.size(), b.lives, str(b._core_bar.core_mode) if b._core_bar != null else "?"])
			_shots["prep"] = await _capture(OUT_DIR + "/flood_hud_prep.png")
			# Wide shot: whole pilot map in one frame (zoom out, then
			# restore the gameplay camera before starting). 2x-long
			# map is 52 world units tall, so ortho 56 frames it.
			var saved_target: Vector3 = b.cam_target
			var saved_ortho: float = b.ortho_size
			b.cam_target = Vector3.ZERO
			b.ortho_size = 56.0
			b._update_camera()
			_shots["wide"] = await _capture(OUT_DIR + "/flood_hud_wide.png")
			b.cam_target = saved_target
			b.ortho_size = saved_ortho
			b._update_camera()
			b.start_wave(0)
			# 1x: at 8x + slow software rendering a tower fires at
			# most once per (long) frame, so its DPS collapses and
			# the flood wins the shot run (headless balance numbers
			# are measured at 60fps small deltas).
			Engine.time_scale = 1.0
			_step = 2
		2:
			var b2: Battle = _battle
			if b2.wave_time >= 10.0 and not _shots.has("early"):
				_shots["early"] = await _capture(OUT_DIR + "/flood_hud_early.png")
				print("[shot] early: alive=%d spawned=%d/%d lives=%d" % [b2.enemies.size(), b2._flood_spawned, b2._flood_total, b2.lives])
			if b2.wave_time >= 40.0 and not _shots.has("choke"):
				# Pan to the mob pack (it bunches at the choke).
				var c: Vector3 = Vector3.ZERO
				var cn: int = 0
				for e in b2.enemies:
					if is_instance_valid(e) and e.alive:
						c += e.global_position
						cn += 1
				if cn > 0:
					b2.cam_target = Vector3(c.x / cn, 0.0, c.z / cn)
					b2._update_camera()
				_shots["choke"] = await _capture(OUT_DIR + "/flood_hud_choke.png")
				print("[shot] choke: alive=%d kills=%d lives=%d" % [b2.enemies.size(), b2.kills, b2.lives])
			if _boss_alive() and not _shots.has("boss"):
				for e in b2.enemies:
					if is_instance_valid(e) and e.alive and bool(e.def.get("isBoss", false)):
						b2.cam_target = Vector3(e.global_position.x, 0.0, e.global_position.z)
						b2._update_camera()
						break
				_shots["boss"] = await _capture(OUT_DIR + "/flood_hud_boss.png")
				print("[shot] boss alive at t=%.0f, lives=%d" % [b2.wave_time, b2.lives])
			if b2.phase != "fighting":
				Engine.time_scale = 1.0
				print("[shot] end: phase=%s t=%.0f kills=%d lives=%d gold=%d evo=%d" % [b2.phase, b2.wave_time, b2.kills, b2.lives, b2.gold, b2.evolution_stones])
				_step = 3
			_frames += 1
			if _frames > 60 * 600:
				Engine.time_scale = 1.0
				print("[shot] TIMEOUT phase=%s" % b2.phase)
				_step = 3
		3:
			var ok: bool = true
			for key in ["prep", "wide", "early", "choke", "boss"]:
				if not bool(_shots.get(key, false)):
					ok = false
					print("[shot] MISSING %s" % key)
			if _battle.phase == "won":
				_shots["clear"] = await _capture(OUT_DIR + "/flood_hud_clear.png")
				if not bool(_shots.get("clear", false)):
					ok = false
			else:
				ok = false
				print("[shot] flood not won (phase=%s)" % _battle.phase)
			_restore()
			if ok:
				print("FLOOD_HUD_SHOT_OK")
				get_tree().quit(0)
			else:
				print("FLOOD_HUD_SHOT_FAIL")
				get_tree().quit(1)
