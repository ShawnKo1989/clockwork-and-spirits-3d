extends Node
## M4 Agent C headless probe — per-stage terrain themes.
## Run: ~/godot/godot --headless --path <project> res://tests/m4_theme_probe.tscn
## For every stage 1..10 (plus unknown ids): instantiates the real
## Battle scene, applies StageScenery.apply(), prints the theme
## values + prop counts + prep and busy draw-call estimates, and
## asserts: theme applied (sun/fog match), brightness steps down,
## S7/S9/S10 clearly darker than S1, no prop on the path/pads,
## busy-scene estimate < 200. Prints M4_THEME_PROBE_OK or
## M4_THEME_PROBE_FAIL. Does NOT touch battle.gd or the smoke test.

var _failures: Array = []
var _prev_brightness: float = 999.0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	if _failures.is_empty():
		print("M4_THEME_PROBE_OK")
		get_tree().quit(0)
	else:
		print("M4_THEME_PROBE_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	_run()


func _run() -> void:
	var gs: Node = get_tree().root.get_node_or_null("GameState")
	# --- unknown ids must fall back to Stage 1, never crash ---
	var bad1: Dictionary = StageTheme.get_theme("stage-99")
	_check(int(bad1.get("num", 0)) == 1 and bool(bad1.get("fallback", false)), "stage-99 falls back to stage-1 theme")
	var bad2: Dictionary = StageTheme.get_theme("")
	_check(int(bad2.get("num", 0)) == 1 and bool(bad2.get("fallback", false)), "empty id falls back to stage-1 theme")
	var bad3: Dictionary = StageTheme.get_theme("bogus")
	_check(int(bad3.get("num", 0)) == 1 and bool(bad3.get("fallback", false)), "'bogus' falls back to stage-1 theme")
	var ok3: Dictionary = StageTheme.get_theme("STAGE-3")
	_check(int(ok3.get("num", 0)) == 3 and not bool(ok3.get("fallback", false)), "'STAGE-3' normalizes to stage 3")

	for n in range(1, 11):
		var sid: String = "stage-%d" % n
		if gs != null:
			gs.set("selected_stage", sid)
		var battle: Battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
		add_child(battle)
		await get_tree().process_frame
		var res: Dictionary = StageScenery.apply(battle, sid)
		var theme: Dictionary = res["theme"]
		_check(int(res.get("num", 0)) == n, "%s applied as stage %d" % [sid, n])
		_check(not bool(res.get("fallback", true)), "%s is not a fallback" % sid)
		# Theme actually landed on the scene: sun + fog match.
		var sun_ok: bool = false
		var fog_ok: bool = false
		for child in battle.get_children():
			if child is DirectionalLight3D:
				sun_ok = is_equal_approx((child as DirectionalLight3D).light_energy, float(theme.get("sun_energy", 0.0)))
			if child is WorldEnvironment:
				var env: Environment = (child as WorldEnvironment).environment
				if env != null:
					fog_ok = env.fog_light_color.is_equal_approx(theme.get("fog_color", Color.WHITE))
		_check(sun_ok, "%s sun energy %.2f applied" % [sid, float(theme.get("sun_energy", 0.0))])
		_check(fog_ok, "%s fog color applied" % sid)
		# Brightness steps down from S1 to S10.
		var b: float = float(theme.get("brightness", 1.0))
		_check(b <= _prev_brightness + 0.001, "%s brightness %.2f <= prev %.2f" % [sid, b, _prev_brightness])
		_prev_brightness = b
		if n == 7 or n == 9 or n == 10:
			_check(b <= 0.6, "%s clearly darker than S1 (bright=%.2f)" % [sid, b])
		# Props: stages 2..10 add their own set; S1 adds none (keeps meadow).
		if n >= 2:
			_check(int(res.get("props_instances", 0)) > 0, "%s has theme props (%d instances)" % [sid, int(res.get("props_instances", 0))])
			_check(int(res.get("draws_added", 0)) <= 4, "%s theme props cost <= 4 draws (got %d)" % [sid, int(res.get("draws_added", 0))])
		else:
			_check(int(res.get("draws_added", 0)) == 0, "S1 adds no new props (keeps meadow)")
		# No new prop sits on the path or a buildable pad: every
		# prop instance / merged mesh lives outside the field slab.
		_check(_props_off_field(battle), "%s all theme props off-field (skirt only)" % sid)
		# Draw calls: prep (empty field) and busy (12 towers + 20 enemies).
		var prep: Dictionary = battle.estimate_draw_calls()
		_busy(battle, n)
		var busy: Dictionary = battle.estimate_draw_calls()
		print("[theme] %s | %s | props=%d inst/%d draws hidden=%d | prep base=%d shadow=%d total=%d | busy base=%d shadow=%d total=%d" % [
			sid, StageTheme.describe(theme),
			int(res.get("props_instances", 0)), int(res.get("draws_added", 0)), int(res.get("hidden_count", 0)),
			int(prep["base"]), int(prep["shadow"]), int(prep["total"]),
			int(busy["base"]), int(busy["shadow"]), int(busy["total"])])
		_check(int(prep["total"]) < 200, "%s prep draw calls < 200 (got %d)" % [sid, int(prep["total"])])
		_check(int(busy["total"]) < 200, "%s busy draw calls < 200 (got %d)" % [sid, int(busy["total"])])
		battle.queue_free()
		await get_tree().process_frame

	# --- apply() with an unknown id on a real battle: no crash, S1 theme ---
	if gs != null:
		gs.set("selected_stage", "stage-1")
	var b1: Battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(b1)
	await get_tree().process_frame
	var rbad: Dictionary = StageScenery.apply(b1, "stage-99")
	_check(int(rbad.get("num", 0)) == 1 and bool(rbad.get("fallback", false)), "apply('stage-99') falls back to S1 on a live battle")
	_check(int(b1.estimate_draw_calls()["total"]) < 200, "fallback battle draw calls < 200")
	b1.queue_free()
	await get_tree().process_frame
	_finish()


## Every prop the applier added must be outside the field slab
## (|x| > half-width or |z| > half-depth). MultiMesh instances are
## checked individually; merged meshes by their AABB center.
## Exception (FIX ROUND 2026-11-26): the Stage 1 user-sprite
## MultiMeshes are skipped here — their rim/tuft instances are on
## the field by design and are covered by stage1_sprites_probe.
func _props_off_field(battle: Battle) -> bool:
	var container: Node = battle.get_node_or_null("StageThemeProps")
	if container == null:
		return true
	var half_x: float = float(battle.cols) * Battle.TILE * 0.5 + 1.0
	var half_z: float = float(battle.rows) * Battle.TILE * 0.5 + 1.0
	for child in container.get_children():
		if child is MultiMeshInstance3D:
			# FIX ROUND 2026-11-26: Stage 1 user sprites live in this
			# container too, and their rim/corner-tuft instances are
			# ON the field by design (slab rim + pad corners beside
			# the path). They are verified by the dedicated
			# stage1_sprites_probe (three-class placement rules), so
			# this off-field check skips them: identify by the
			# stage1 texture on the material.
			var mmi := child as MultiMeshInstance3D
			var mat: Material = mmi.material_override
			if mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_texture != null:
				var tp: String = (mat as StandardMaterial3D).albedo_texture.resource_path
				if tp.begins_with("res://assets/art/stage1/"):
					continue
			# Placement is verified from the stored origins (see
			# _add_mm): get_instance_transform() does not round-trip
			# in headless Godot 4.4 and reads back (0,0,0).
			var origins: PackedVector3Array = child.get_meta("prop_origins", PackedVector3Array())
			for p in origins:
				if absf(p.x) <= half_x + 0.01 and absf(p.z) <= half_z + 0.01:
					print("[FAIL] prop instance on field: child=", child, " at ", p, " (half ", half_x, "x", half_z, ")")
					return false
			# The stored origins must cover every instance.
			var mm: MultiMesh = (child as MultiMeshInstance3D).multimesh
			if mm != null and origins.size() != mm.instance_count:
				print("[FAIL] prop origins mismatch: child=", child, " stored=", origins.size(), " instances=", mm.instance_count)
				return false
		elif child is MeshInstance3D:
			var mi := child as MeshInstance3D
			# Merged multi-part meshes (pillars, barricades, ruins):
			# their AABB center sits over the field because the parts
			# ring it, so check every VERTEX instead of the center.
			if mi.mesh is ArrayMesh:
				var arrays: Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)
				if not arrays.is_empty() and arrays[Mesh.ARRAY_VERTEX] != null:
					for v in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
						if absf(v.x) <= half_x + 0.01 and absf(v.z) <= half_z + 0.01:
							print("[FAIL] merged prop vertex on field: child=", child, " at ", v)
							return false
	return true


## Busy-combat projection (same shape as the smoke test): 12 towers
## on the field + 20 live basic enemies of this stage.
func _busy(battle: Battle, stage_num: int) -> void:
	while battle.field.size() < 12:
		battle.bench.append(battle.data.tower("1-A"))
		battle.placing_def = battle.bench[battle.bench.size() - 1]
		var done: bool = false
		for y in range(battle.rows):
			for x in range(battle.cols):
				var cell: Vector2i = Vector2i(x, y)
				if battle.is_slot_cell(cell) and not battle.field.has(cell):
					if battle._place_tower_at(cell):
						done = true
						break
			if done:
				break
		battle._cancel_placing()
		if not done:
			break
	var eid: String = "e-s%d-basic" % stage_num
	if battle.data.enemy(eid).is_empty():
		eid = "e-s1-basic"
	for i in range(20):
		battle._spawn_enemy(eid)
