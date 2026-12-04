extends Node
## White-tower render shots (2026-12-03, Ch.78).
## Real-game renders (not composites): places the towers that render
## white (frost line 1-E/2-C/2-H/3-C/4-C/5-C/6-C + mana crystal 1-C,
## plus magic-line 2-G/3-E/5-D for comparison) and captures a wide shot
## and a closeup, BEFORE and AFTER the color fix.
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot \
##     --path <project> --resolution 1280x720 \
##     res://tests/white_tower_shot.tscn
## Captures into ~/workspace/white-tower-verification/:
##   white_after_wide.png, white_after_close.png
##   (after the fix, re-run with OUT_SUFFIX="_after" via -- <suffix>
##   or by editing OUT_DIR; the probe prints WHITE_TOWER_SHOT_OK).
## The GameState save is snapshotted and restored.

const OUT_DIR := "/home/hatch/workspace/white-tower-verification"

var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _cells: Array = []
var _center: Vector3 = Vector3.ZERO
var _wait: int = 0


func _capture(path: String) -> bool:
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
		print("WHITE_TOWER_SHOT_FAIL: GameState autoload missing")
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
	# Unlock every tower we want to photograph (bypass chain rules:
	# the shot only needs the models, not the skill tree).
	var ids: Array = ["1-C", "1-E", "2-C", "2-G", "2-H", "3-C", "3-E", "4-C", "5-C", "5-D", "6-C", "1-A"]
	var unlocked: Dictionary = {}
	for tid in ids:
		unlocked[str(tid)] = true
	_gs.skill_unlocked = unlocked
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 10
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
	if _battle == null:
		return
	match _step:
		0:
			_step = 1
		1:
			var b: Battle = _battle
			# Place the towers in a row across the central band so one
			# wide shot shows them all side by side. Place ONE tower at
			# a time with ONLY that tower unlocked, then rebuild the
			# build list — otherwise the lower-tower construction ban
			# (chain-highest only) hides 1-E/1-C/3-C/4-C when their
			# higher chain members are unlocked too.
			var order: Array = ["1-E", "2-C", "2-H", "3-C", "4-C", "5-C", "6-C", "1-C", "2-G", "3-E", "5-D", "6-D", "1-A"]
			# Collect free slot cells, sorted by row then column.
			var slots: Array = []
			for y in range(b.rows):
				for x in range(b.cols):
					var c: Vector2i = Vector2i(x, y)
					if b.is_slot_cell(c) and not b.field.has(c):
						slots.append(c)
			slots.sort_custom(func(a: Vector2i, c: Vector2i) -> bool:
				if a.y != c.y:
					return a.y < c.y
				return a.x < c.x
			)
			# Prefer the middle rows (y 5..7) so the row is central.
			var mid: Array = []
			var rest: Array = []
			for c in slots:
				if c.y >= 5 and c.y <= 7:
					mid.append(c)
				else:
					rest.append(c)
			var pool: Array = mid + rest
			var placed: int = 0
			for i in range(order.size()):
				if placed >= pool.size():
					break
				var tid: String = str(order[i])
				_gs.skill_unlocked = {tid: true}
				b._rebuild_build_list()
				var cell: Vector2i = pool[placed]
				b._on_build_card_pressed(tid)
				if b.placing_def.is_empty():
					print("[shot] card %s not placeable, skip" % tid)
					continue
				if b._place_tower_at(cell):
					_cells.append(cell)
					print("[shot] placed %s at %s" % [tid, str(cell)])
					placed += 1
				else:
					print("[shot] place %s at %s FAILED" % [tid, str(cell)])
			b._cancel_placing()
			if _cells.is_empty():
				_finish(false)
				return
			var sum: Vector3 = Vector3.ZERO
			for c in _cells:
				sum += b.cell_to_world(c)
			_center = sum / float(_cells.size())
			_fit_camera(b, _center, 16.0)
			_step = 2
		2:
			# Wide shot of the whole row (ortho 24 covers x 3..14).
			_fit_camera(_battle, _center, 24.0)
			_wait = 0
			_step = 3
		3:
			# Wait 3 frames for the camera to settle, then capture
			# synchronously (no await inside _process — re-entrant
			# awaits made the wide/closeup captures identical).
			_wait += 1
			if _wait >= 3:
				if _capture(OUT_DIR + "/white_after_wide.png"):
					_step = 4
				else:
					_finish(false)
		4:
			# Closeup on the left half: 1-E + 2-C.
			var b: Battle = _battle
			var c0: Vector3 = b.cell_to_world(_cells[0])
			var c1: Vector3 = b.cell_to_world(_cells[1])
			var mid3: Vector3 = (c0 + c1) * 0.5
			_fit_camera(b, mid3, 7.0)
			_wait = 0
			_step = 5
		5:
			_wait += 1
			if _wait >= 3:
				if _capture(OUT_DIR + "/white_after_close.png"):
					_step = 6
				else:
					_finish(false)
		6:
			# Closeup on the right half: 1-C + 2-G + 3-E + 5-D + 6-D.
			var b2: Battle = _battle
			var d0: Vector3 = b2.cell_to_world(_cells[7])
			var d1: Vector3 = b2.cell_to_world(_cells[11])
			var midR: Vector3 = (d0 + d1) * 0.5
			_fit_camera(b2, midR, 8.0)
			_wait = 0
			_step = 7
		7:
			_wait += 1
			if _wait >= 3:
				if _capture(OUT_DIR + "/white_after_magic.png"):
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
		print("WHITE_TOWER_SHOT_OK")
		get_tree().quit(0)
	else:
		print("WHITE_TOWER_SHOT_FAIL")
		get_tree().quit(1)
