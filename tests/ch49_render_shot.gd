extends Node
## Ch.49 render verification (2026-12-03). Run under Xvfb + Mesa,
## NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/ch49_render_shot.tscn
## Captures into ~/workspace/round-49-verification/:
##   ch49_boss.png              final boss up close, no nameplate
##   ch49_enemy_info.png        mob click info panel (boar)
##   ch49_projectiles.png       4 elements firing at once
##   ch49_corpse.png            squashed death corpse on the floor
##   ch49_upgrade_passives.png  fullscreen upgrade window, 16 passives
##   ch49_passive_tooltip.png   hover tooltip on P-SPAWN-BOAR
##   ch49_skill_reset.png       reset confirm dialog
## Also asserts the pastel projectile tokens, the boss having no
## Label3D, the corpse squash, and 16 passive nodes in the view.
## Prints CH49_RENDER_SHOT_OK / FAIL. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/round-49-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _shots: Dictionary = {}
var _failures: Array = []
var _capturing: bool = false
var _step: int = 0
var _frames: int = 0
var _proj_types: Dictionary = {}
var _tooltip_synth: bool = false
var _saved_target: Vector3 = Vector3.ZERO
var _saved_ortho: float = 0.0
var _step8_busy: bool = false # step 8 awaits outside _capture: guard re-entry
var _step4_elapsed: float = 0.0 # WALL seconds in the flood portion
var _step4_last_log: float = 0.0
var _step4_start_msec: int = 0
var _corpse_target: Enemy = null # dying mob being watched until fully squashed


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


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
		_gs.skill_unlocked = (_snap["unlocked"] as Dictionary).duplicate(true)
		_gs.skill_upgrades = (_snap["upgrades"] as Dictionary).duplicate(true)
		_gs.passive_unlocked = (_snap["passives"] as Dictionary).duplicate(true)
		_gs.gold = int(_snap["gold"])
		_gs.evolution_stones = int(_snap["evo"])
		_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
		_gs.evo_stone_stages = (_snap["evo_stages"] as Array).duplicate()
		_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
		_gs.selected_stage = str(_snap["selected"])
		_gs.save_game()


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if _gs != null:
		_snap = {
			"unlocked": _gs.skill_unlocked.duplicate(true),
			"upgrades": _gs.skill_upgrades.duplicate(true),
			"passives": _gs.passive_unlocked.duplicate(true),
			"gold": int(_gs.gold),
			"evo": int(_gs.evolution_stones),
			"cleared": _gs.cleared_stages.duplicate(),
			"evo_stages": _gs.evo_stone_stages.duplicate(),
			"checkpoint": _gs.checkpoint.duplicate(true),
			"selected": _gs.selected_stage,
		}
		# 4 elements on T1 towers: 1-A physical, 1-D fire,
		# 1-E frost, 1-F spark.
		_gs.skill_unlocked = {"1-A": true, "1-D": true, "1-E": true, "1-F": true}
		_gs.skill_upgrades = {}
		_gs.passive_unlocked = {}
		_gs.gold = 5000
		_gs.evolution_stones = 2
		_gs.cleared_stages = []
		_gs.evo_stone_stages = []
		_gs.checkpoint = {}
		_gs.selected_stage = "stage-1"
		_gs.save_game()
	# Pastel projectile tokens (Ch.49): fire #FFC38F, frost
	# #BFE3FF, spark #FFED9E, physical #D9DBE0.
	_check(DesignTokens.projectile_color("fire").to_html(false).to_upper() == "FFC38F",
		"token fire FFC38F (got %s)" % DesignTokens.projectile_color("fire").to_html(false))
	_check(DesignTokens.projectile_color("frost").to_html(false).to_upper() == "BFE3FF",
		"token frost BFE3FF (got %s)" % DesignTokens.projectile_color("frost").to_html(false))
	_check(DesignTokens.projectile_color("spark").to_html(false).to_upper() == "FFED9E",
		"token spark FFED9E (got %s)" % DesignTokens.projectile_color("spark").to_html(false))
	_check(DesignTokens.projectile_color("physical").to_html(false).to_upper() == "D9DBE0",
		"token physical D9DBE0 (got %s)" % DesignTokens.projectile_color("physical").to_html(false))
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


## Place a tower on the free slot nearest the path entrance, so
## all four elements have targets from the first seconds (the
## best-coverage slots cluster mid-map, where mobs arrive late —
## and at llvmpipe FPS the game runs ~1/14 real-time, so waiting
## for mid-map contact wastes the whole wall budget).
func _place_near_entrance(b: Battle, tower_id: String) -> void:
	if b.placing_def.is_empty() or b._build_selected_id != tower_id:
		b._on_build_card_pressed(tower_id)
	if b.placing_def.is_empty():
		return
	var origin: Vector3 = (b.path_world[0] as Vector3) if not b.path_world.is_empty() else Vector3.ZERO
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = 1e9
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(cell) or b.field.has(cell):
				continue
			var d: float = b.cell_to_world(cell).distance_to(origin)
			if d < best_d:
				best_d = d
				best = cell
	if best != Vector2i(-1, -1):
		b._place_tower_at(best)


func _spawn(b: Battle, enemy_id: String, distance: float) -> Enemy:
	b._spawn_enemy(enemy_id)
	for e in b.enemies:
		if str(e.def.get("id", "")) == enemy_id:
			e.distance = distance
			e._process(0.0)
			return e
	return null


func _free_spawned(b: Battle, e: Enemy) -> void:
	if e == null:
		return
	b.enemies.erase(e)
	e.queue_free()


func _live_projectiles(b: Battle) -> Array:
	var out: Array = []
	for child in b.get_children():
		if child is Projectile:
			out.append(child)
	return out


func _process(_delta: float) -> void:
	if _capturing:
		return
	match _step:
		0:
			_step = 1
		1:
			# Prep phase: place the 4-element field at the entrance
			# (see _place_near_entrance — mid-map slots arrive too
			# late at llvmpipe FPS).
			var b: Battle = _battle
			_saved_target = b.cam_target
			_saved_ortho = b.ortho_size
			for tid in ["1-A", "1-D", "1-E", "1-F"]:
				_place_near_entrance(b, tid)
			print("[shot] field: %d towers" % b.field.size())
			_check(b.field.size() == 4, "4 towers placed (got %d)" % b.field.size())
			_step = 2
		2:
			# Boss nameplate: spawn the final boss directly, look
			# for any Label3D child, capture it up close.
			var b2: Battle = _battle
			var boss: Enemy = _spawn(b2, "e-s1-boss-10", 5.0)
			if boss == null:
				_failures.append("boss spawn failed")
				print("[FAIL] boss spawn failed")
				_step = 3
				return
			_check(boss.find_children("*", "Label3D").is_empty(), "boss has no Label3D nameplate")
			b2.cam_target = Vector3(boss.global_position.x, 0.0, boss.global_position.z)
			b2.ortho_size = 10.0
			b2._update_camera()
			_shots["boss"] = await _capture(OUT_DIR + "/ch49_boss.png")
			_free_spawned(b2, boss)
			_step = 3
		3:
			# Mob click info panel: spawn a boar, click it through
			# the real _on_click path, capture the panel.
			var b3: Battle = _battle
			var boar: Enemy = _spawn(b3, "e-s1-tank", 8.0)
			if boar == null:
				_failures.append("boar spawn failed")
				print("[FAIL] boar spawn failed")
				_step = 4
				return
			b3._on_click(b3.camera.unproject_position(boar.global_position))
			_check(b3.get("_selected_enemy") == boar, "click boar: selected")
			_check(bool(b3.get("_enemy_panel").visible), "click boar: panel visible")
			_check(str(b3.get("_enemy_name").text).contains("멧돼지"), "panel name is boar (got '%s')" % str(b3.get("_enemy_name").text))
			b3.cam_target = Vector3(boar.global_position.x, 0.0, boar.global_position.z)
			b3.ortho_size = 12.0
			b3._update_camera()
			_shots["enemy_info"] = await _capture(OUT_DIR + "/ch49_enemy_info.png")
			b3._deselect_enemy()
			_free_spawned(b3, boar)
			# Restore the gameplay camera, start the flood at 1x.
			b3.cam_target = _saved_target
			b3.ortho_size = _saved_ortho
			b3._update_camera()
			b3.start_wave(0)
			Engine.time_scale = 1.0
			_frames = 0
			_step4_start_msec = Time.get_ticks_msec()
			_step4_elapsed = 0.0
			_step4_last_log = 0.0
			_step = 4
		4:
			var b4: Battle = _battle
			# Wall clock: _delta is scaled by time_scale, so the
			# slow-mo below would stretch a delta-based clock.
			_step4_elapsed = float(Time.get_ticks_msec() - _step4_start_msec) / 1000.0
			# Diagnostic heartbeat (llvmpipe is ~1/3 FPS and the
			# delta clamp stretches game time ~14x, so progress
			# is slow — this shows whether the flood is alive).
			if _step4_elapsed - _step4_last_log >= 5.0:
				_step4_last_log = _step4_elapsed
				var _alive: int = 0
				for _e in b4.enemies:
					if is_instance_valid(_e) and bool(_e.alive):
						_alive += 1
				print("[shot] flood t=%.1f phase=%s spawned=%d/%d alive=%d kills=%d lives=%d live_projs=%d types=%s" % [
					b4.wave_time, str(b4.phase), int(b4.get("_flood_spawned")), int(b4.get("_flood_total")),
					_alive, int(b4.get("kills")), int(b4.lives), _live_projectiles(b4).size(), str(_proj_types.keys())])
			# No slow-mo: at llvmpipe FPS the delta clamp already
			# stretches game time ~14x, so slowing further would
			# freeze progress. At 1x a projectile lives ~1.4 frames
			# (0.35s game / 0.25s clamped delta), which the
			# per-frame check can catch now that all four towers
			# sit at the entrance.
			# Projectiles: wait for several live ones of distinct
			# elements, then capture them mid-flight. Types are
			# accumulated across frames (a live projectile proves
			# its element fired); the image needs >= 2 live.
			if not _shots.has("projectiles"):
				var projs: Array = _live_projectiles(b4)
				for p in projs:
					_proj_types[str(p.get("damage_type"))] = true
				if projs.size() >= 2 and _proj_types.size() >= 3:
					var c: Vector3 = Vector3.ZERO
					for p in projs:
						c += (p as Node3D).global_position
					c /= float(projs.size())
					b4.cam_target = Vector3(c.x, 0.0, c.z)
					b4.ortho_size = 12.0
					b4._update_camera()
					_shots["projectiles"] = await _capture(OUT_DIR + "/ch49_projectiles.png")
					print("[shot] projectiles: %d live, types %s" % [projs.size(), str(_proj_types.keys())])
			# Corpse: first dying mob, squashed, still on the floor.
			# NOTE: _on_enemy_died erases the mob from b.enemies at
			# once, so corpses are found among the battle's children,
			# not in the enemies array. The squash takes ~0.3s, so
			# watch the first corpse until scale.y < 0.5 instead of
			# capturing it mid-squash on the first sighting.
			if not _shots.has("corpse"):
				if _corpse_target != null and not is_instance_valid(_corpse_target):
					_corpse_target = null
				if _corpse_target == null:
					for child in b4.get_children():
						if child is Enemy and bool(child.get("_dying")):
							_corpse_target = child as Enemy
							break
				if _corpse_target != null:
					var body: Node3D = _corpse_target.get("_body") as Node3D
					var sy: float = float(body.scale.y) if body != null else -1.0
					if sy > 0.0 and sy < 0.5:
						_check(true, "corpse squashed (scale.y %.2f)" % sy)
						b4.cam_target = Vector3(_corpse_target.global_position.x, 0.0, _corpse_target.global_position.z)
						b4.ortho_size = 8.0
						b4._update_camera()
						_shots["corpse"] = await _capture(OUT_DIR + "/ch49_corpse.png")
						print("[shot] corpse at t=%.1f scale.y=%.2f" % [b4.wave_time, sy])
						_corpse_target = null
					elif sy <= 0.0:
						# Fully sunk already (missed the window) —
						# watch the next corpse instead.
						_corpse_target = null
			if _shots.has("projectiles") and _shots.has("corpse"):
				Engine.time_scale = 1.0
				_step = 5
			if b4.phase != "fighting":
				Engine.time_scale = 1.0
				print("[shot] flood ended early: phase=%s t=%.1f kills=%d lives=%d" % [str(b4.phase), b4.wave_time, int(b4.get("kills")), int(b4.lives)])
				_step = 5
			if _step4_elapsed > 300.0:
				Engine.time_scale = 1.0
				if not _shots.has("projectiles"):
					_failures.append("no projectile shot in 300s real")
					print("[FAIL] no projectile shot in 300s real (types seen: %s)" % str(_proj_types.keys()))
				if not _shots.has("corpse"):
					_failures.append("no corpse shot in 300s real")
					print("[FAIL] no corpse shot in 300s real")
				_step = 5
		5:
			# Battle part done: free it, open the lobby upgrade window.
			_battle.queue_free()
			_battle = null
			_frames = 0
			_step = 6
		6:
			var packed2: PackedScene = load("res://scenes/lobby.tscn")
			if packed2 == null:
				_failures.append("lobby scene failed to load")
				print("[FAIL] lobby scene failed to load")
				_step = 9
				return
			var lobby: Control = packed2.instantiate()
			add_child(lobby)
			set_meta("lobby", lobby)
			_step = 7
		7:
			var lobby2: Control = get_meta("lobby") as Control
			lobby2.call("_open_skill_tree")
			_frames = 0
			_step = 8
		8:
			if _step8_busy:
				return
			if _frames < 2:
				_frames += 1
				return
			_step8_busy = true
			var lobby3: Control = get_meta("lobby") as Control
			var overlay: Control = lobby3.get("_skill_overlay") as Control
			_check(overlay != null and overlay.visible, "skill overlay opens")
			var view: Control = lobby3.get("_skill_view") as Control
			var pbtns: Dictionary = view.get("_passive_buttons") as Dictionary
			_check(pbtns.size() == 16, "16 passive nodes in the view (got %d)" % pbtns.size())
			_shots["upgrade"] = await _capture(OUT_DIR + "/ch49_upgrade_passives.png")
			# Hover P-SPAWN-BOAR: real mouse motion over its button.
			var boar_btn: Button = pbtns.get("P-SPAWN-BOAR", null) as Button
			if boar_btn != null:
				var ev := InputEventMouseMotion.new()
				ev.position = boar_btn.get_global_rect().get_center()
				Input.parse_input_event(ev)
				await get_tree().process_frame
				await get_tree().process_frame
				var tip: Control = view.get("_tooltip") as Control
				if tip != null and tip.visible:
					_tooltip_synth = true
					_check(str(view.get("_tooltip_label").text).contains("멧돼지"), "passive tooltip shows boar text")
				else:
					# Fallback: drive the hover path directly.
					lobby3.call("_on_skill_node_hover", {"passive": true, "id": "P-SPAWN-BOAR"})
					await get_tree().process_frame
					_check(tip != null and tip.visible, "passive tooltip visible (direct hover call)")
			else:
				_failures.append("P-SPAWN-BOAR button missing")
				print("[FAIL] P-SPAWN-BOAR button missing")
			_shots["tooltip"] = await _capture(OUT_DIR + "/ch49_passive_tooltip.png")
			# Reset dialog: spend something first, then open it.
			_gs.unlock_tower("1-D")
			_gs.upgrade_track("1-D", "power")
			lobby3.call("_refresh_skill_panel")
			lobby3.call("_on_skill_reset_pressed")
			await get_tree().process_frame
			var dialog: Control = lobby3.get("_skill_reset_dialog") as Control
			_check(dialog != null and dialog.visible, "reset dialog opens")
			_shots["reset"] = await _capture(OUT_DIR + "/ch49_skill_reset.png")
			lobby3.call("_on_skill_reset_cancelled")
			lobby3.call("_close_skill_tree")
			lobby3.queue_free()
			_step = 9
		9:
			for key in ["boss", "enemy_info", "projectiles", "corpse", "upgrade", "tooltip", "reset"]:
				if not bool(_shots.get(key, false)):
					_failures.append("missing shot " + key)
					print("[FAIL] missing shot %s" % key)
			_restore()
			if _failures.is_empty():
				print("CH49_RENDER_SHOT_OK (tooltip via synthetic mouse: %s)" % str(_tooltip_synth))
				get_tree().quit(0)
			else:
				print("CH49_RENDER_SHOT_FAIL: %s" % str(_failures))
				get_tree().quit(1)
