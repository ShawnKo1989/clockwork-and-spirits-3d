extends Node
## Flamethrower jet + element-colored projectiles verification
## (2026-12-03, Ch.82).
## Run headless:
##   ~/godot/godot --headless --path <project> res://tests/flame_jet_verify.tscn
## User: "화염방사기의 경우는 뭔가를 발사하기 보다는 불을 뿜는 이펙트로
## 교체가 되었으면 하는데 가능해? 그리고 하얀색 덩어리 발사하는 타워들
## 전부 각자 속성에 맞는 색깔이 발사되게 해줘. 이상해."
## Checks:
##   A. projectile_color() returns saturated element colors
##      (fire #FF7A29, frost #6EC6FF, spark #FFD83D, physical #C9CDD6)
##      — the old pastels x emission 2.5 clipped to white.
##   B. 2-B data untouched (V4: damage 8.0, burnDps 8.0, zoneDps 3.5,
##      zoneRadius 2.2, burnMaxStacks 3, attackSpeed 2.1, range 2.5).
##   C. Manual 2-B fire: no Projectile spawned, a "jet" effect exists,
##      target takes damage + burn, zone spawned (dps 3.5).
##   D. Live projectiles (1-A/1-D/1-E/1-F) carry element-colored
##      albedo and emission 1.2 (not white, not 2.5).
## Prints FLAME_JET_OK / FAIL. The GameState save is snapshotted
## and restored on exit.

const SAVE_PATH := "user://save.json"
const TOWERS_JSON := "res://data/towers.json"

var _gs: Node = null
var _snap_text: String = ""
var _snap_had_file: bool = false
var _failures: Array = []
var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _tower_2b: Tower = null
var _seen_proj_types: Dictionary = {}
var _manual_done: bool = false
var _forced_done: bool = false
var _jet_seen: bool = false


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[flame-jet] PASS: ", label)
	else:
		_failures.append(label)
		print("[flame-jet] FAIL: ", label)


func _col_close(a: Color, b: Color, tol: float = 0.03) -> bool:
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


func _restore() -> void:
	Engine.time_scale = 1.0
	if not _snap_had_file:
		DirAccess.remove_absolute(SAVE_PATH)
	else:
		FileAccess.open(SAVE_PATH, FileAccess.WRITE).store_string(_snap_text)


func _finish() -> void:
	if _battle != null:
		_battle.queue_free()
		_battle = null
	_restore()
	if _failures.is_empty():
		print("FLAME_JET_OK")
		get_tree().quit(0)
	else:
		print("FLAME_JET_FAIL: %d failures" % _failures.size())
		get_tree().quit(1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("FLAME_JET_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap_had_file = FileAccess.file_exists(SAVE_PATH)
	if _snap_had_file:
		_snap_text = FileAccess.get_file_as_string(SAVE_PATH)

	# --- A. projectile colors are saturated element colors ---
	_check(_col_close(DesignTokens.projectile_color("fire"), Color(1.0, 0.478, 0.161)), "fire projectile is saturated orange #FF7A29")
	_check(_col_close(DesignTokens.projectile_color("frost"), Color(0.431, 0.776, 1.0)), "frost projectile is saturated blue #6EC6FF")
	_check(_col_close(DesignTokens.projectile_color("spark"), Color(1.0, 0.847, 0.239)), "spark projectile is saturated yellow #FFD83D")
	_check(_col_close(DesignTokens.projectile_color("physical"), Color(0.788, 0.804, 0.839)), "physical projectile is gray #C9CDD6")

	# --- B. 2-B data untouched ---
	var text: String = FileAccess.get_file_as_string(TOWERS_JSON)
	var parsed: Variant = JSON.parse_string(text)
	var by_id: Dictionary = {}
	if parsed is Dictionary:
		for t in (parsed as Dictionary).get("towers", []):
			by_id[str(t.get("id", ""))] = t
	var d2b: Dictionary = by_id.get("2-B", {})
	_check(is_equal_approx(float(d2b.get("damage", -1.0)), 8.0), "2-B damage still 8.0")
	_check(is_equal_approx(float(d2b.get("burnDps", -1.0)), 8.0), "2-B burnDps still 8.0")
	_check(is_equal_approx(float(d2b.get("zoneDps", -1.0)), 3.5), "2-B zoneDps still 3.5")
	_check(is_equal_approx(float(d2b.get("zoneRadius", -1.0)), 2.2), "2-B zoneRadius still 2.2")
	_check(int(d2b.get("burnMaxStacks", -1)) == 3, "2-B burnMaxStacks still 3")
	_check(is_equal_approx(float(d2b.get("attackSpeed", -1.0)), 2.1), "2-B attackSpeed still 2.1")
	_check(is_equal_approx(float(d2b.get("range", -1.0)), 2.5), "2-B range still 2.5")

	# --- Battle setup: unlock + place 2-B and one dealer per element ---
	_gs.skill_unlocked = {}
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


func _place_one(b: Battle, tid: String, pool: Array) -> Tower:
	_gs.skill_unlocked = {tid: true}
	b._rebuild_build_list()
	b._on_build_card_pressed(tid)
	if b.placing_def.is_empty():
		print("[flame-jet] card %s not placeable" % tid)
		return null
	for cell in pool:
		if b.field.has(cell):
			continue
		if b._place_tower_at(cell):
			print("[flame-jet] placed %s at %s" % [tid, str(cell)])
			return b.field[cell]
	print("[flame-jet] place %s FAILED" % tid)
	return null


func _process(_delta: float) -> void:
	if _battle == null:
		return
	match _step:
		0:
			_step = 1
		1:
			var b: Battle = _battle
			# Free slots, prefer rows 4-5 (within 2-B's 2.5-tile range
			# of the row-3 leg) then rows 6-8.
			var slots: Array = []
			for y in range(b.rows):
				for x in range(b.cols):
					var c: Vector2i = Vector2i(x, y)
					if b.is_slot_cell(c) and not b.field.has(c):
						slots.append(c)
			var pool: Array = []
			for c in slots:
				if c.y >= 4 and c.y <= 5:
					pool.append(c)
			for c in slots:
				if c.y < 4 or c.y > 5:
					pool.append(c)
			_tower_2b = _place_one(b, "2-B", pool)
			_place_one(b, "1-A", pool)
			_place_one(b, "1-D", pool)
			_place_one(b, "1-E", pool)
			# Spark projectile sample uses 2-E, not 1-F: 1-F chains
			# (chainTargets 2) and never spawns a Projectile.
			_place_one(b, "2-E", pool)
			b._cancel_placing()
			if _tower_2b == null:
				_check(false, "2-B placed")
				_finish()
				return
			b.start_wave(0)
			Engine.time_scale = 4.0
			_step = 2
		2:
			_frames += 1
			var b2: Battle = _battle
			if b2.phase != "fighting":
				# Flood over (won/lost) — evaluate what was sampled.
				_step = 3
				return
			# Sample live projectile materials.
			for child in b2.get_children():
				if child is Projectile:
					var p: Projectile = child
					if p._mesh == null:
						continue
					var mat: StandardMaterial3D = p._mesh.material_override as StandardMaterial3D
					if mat == null:
						continue
					var dt: String = str(p.damage_type)
					if not _seen_proj_types.has(dt):
						_seen_proj_types[dt] = true
						var want: Color = DesignTokens.projectile_color(dt)
						_check(_col_close(mat.albedo_color, want, 0.05), "live %s projectile albedo is element color" % dt)
						_check(is_equal_approx(mat.emission_energy_multiplier, 0.6), "live %s projectile emission is 0.6 (got %.2f)" % [dt, mat.emission_energy_multiplier])
			# C. Manual 2-B fire once enemies are in range.
			if not _manual_done and b2.enemies.size() > 0:
				var best: Enemy = null
				var best_d: float = 1e9
				for e in b2.enemies:
					if e == null or not is_instance_valid(e) or not e.alive:
						continue
					if bool(e.def.get("isBoss", false)):
						continue
					var d: float = _tower_2b.global_position.distance_to(e.global_position)
					if d < best_d:
						best_d = d
						best = e
				if best != null and best_d <= 2.5 * Battle.TILE:
					_manual_done = true
					var hp_before: float = best.hp
					var proj_before: int = 0
					for ch in b2.get_children():
						if ch is Projectile:
							proj_before += 1
					var zones_before: int = b2._zones.size()
					var def2b: Dictionary = _tower_2b.def
					b2._fire_at(_tower_2b.muzzle_world_position(), best, def2b, 1.0)
					var proj_after: int = 0
					for ch2 in b2.get_children():
						if ch2 is Projectile:
							proj_after += 1
					_check(proj_after == proj_before, "2-B manual fire spawns no Projectile (%d -> %d)" % [proj_before, proj_after])
					_jet_seen = false
					for ef in b2._effects:
						if str(ef.get("kind", "")) == "jet":
							_jet_seen = true
					_check(_jet_seen, "2-B manual fire spawns a flame jet effect")
					_check(best.hp < hp_before, "2-B manual fire damages target (%.1f -> %.1f)" % [hp_before, best.hp])
					_check(not (best as Enemy)._burn_stacks.is_empty(), "2-B manual fire applies burn")
					_check(b2._zones.size() > zones_before, "2-B manual fire spawns a zone")
			# Force-fire one tower per element once so every projectile
			# type is guaranteed in flight (spark is fast and easy to
			# miss by sampling, and the flood can be won quickly).
			if _manual_done and not _forced_done and b2.enemies.size() > 0:
				_forced_done = true
				for tid in ["1-A", "1-D", "1-E", "2-E"]:
					var t: Tower = null
					for cell in b2.field:
						if str((b2.field[cell] as Tower).def.get("id", "")) == tid:
							t = b2.field[cell]
							break
					if t == null:
						continue
					var rng: float = float(t.def.get("range", 3.0)) * Battle.TILE
					var nb: Enemy = null
					var nd: float = 1e9
					for e2 in b2.enemies:
						if e2 == null or not is_instance_valid(e2) or not e2.alive:
							continue
						var dd: float = t.global_position.distance_to(e2.global_position)
						if dd < nd and dd <= rng:
							nd = dd
							nb = e2
					if nb != null:
						b2._fire_at(t.muzzle_world_position(), nb, t.def, 1.0)
			# Finish once all four projectile types were sampled and
			# the manual 2-B test ran, or on timeout.
			if _manual_done and _forced_done and _seen_proj_types.size() >= 4:
				_step = 3
			elif _frames > 60 * 120:
				_check(false, "sample timeout (manual=%s types=%s)" % [str(_manual_done), str(_seen_proj_types.keys())])
				_finish()
				return
		3:
			_check(_jet_seen, "flame jet seen during run")
			_check(_seen_proj_types.has("fire"), "fire projectile seen live")
			_check(_seen_proj_types.has("frost"), "frost projectile seen live")
			_check(_seen_proj_types.has("spark"), "spark projectile seen live")
			_check(_seen_proj_types.has("physical"), "physical projectile seen live")
			_finish()
