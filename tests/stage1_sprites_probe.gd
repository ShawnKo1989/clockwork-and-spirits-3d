extends Node
## Headless probe for Stage 1 user-supplied sprites (2026-11-26).
## Run: ~/godot/godot --headless --path <project> res://tests/stage1_sprites_probe.tscn
## Checks: sprite counts per asset, materials (alpha scissor 0.5,
## unshaded, texture with real alpha), every origin on the skirt
## and clear of path/pads/pond/well/merchant/stream, prop_origins
## cover every MultiMesh instance (M4 probe reads these), draw-call
## estimate, and idempotency of a second StageScenery.apply().
## Also attempts a viewport capture to /tmp/stage1_capture.png so
## the pixels around a sprite can be inspected (headless rendering
## may return a blank image — that is reported, not fatal).
## Prints STAGE1_SPRITES_PROBE_OK or STAGE1_SPRITES_PROBE_FAIL.
##
## 2026-11-30 editor-decor refactor: the sprites are baked into
## scenes/stages/stage1_decor.tscn (Sprites group), so this probe
## reads the counts/metas from Stage1Decor/Sprites instead of the
## old StageThemeProps container. The placement rules are unchanged.

var _failures: Array = []
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	if _failures.is_empty():
		print("STAGE1_SPRITES_PROBE_OK")
		get_tree().quit(0)
	else:
		print("STAGE1_SPRITES_PROBE_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	_run_checks()
	_capture()
	# Second apply(): must rebuild identically, not double.
	var res2: Dictionary = StageScenery.apply(_battle, "stage-1")
	_check(int(res2.get("stage1_sprites", {}).get("draws", -1)) == 6, "re-apply still reports 6 sprite draws")
	_check(int(res2.get("stage1_sprites", {}).get("sprites", -1)) == 140, "re-apply still reports 140 sprites")
	_check(bool(_battle.get_meta("stage1_decor_loaded", false)), "decor scene still loaded after re-apply")
	var c2: Node = _battle.get_node_or_null("Stage1Decor/Sprites")
	var mmis2: int = 0
	if c2 != null:
		for ch in c2.get_children():
			if ch is MultiMeshInstance3D:
				mmis2 += 1
	_check(mmis2 == 6, "re-apply keeps exactly 6 sprite MultiMeshes (got %d)" % mmis2)
	_finish()


func _run_checks() -> void:
	var b: Battle = _battle
	_check(b != null, "battle instantiated")
	_check(bool(b.get_meta("stage1_decor_loaded", false)), "stage1 decor scene loaded")
	var container: Node = b.get_node_or_null("Stage1Decor/Sprites")
	_check(container != null, "Stage1Decor/Sprites group exists")
	if container == null:
		return
	var origins: PackedVector3Array = container.get_meta("stage1_sprite_origins", PackedVector3Array())
	_check(origins.size() == 140, "140 sprite origins (got %d)" % origins.size())
	_check(int(container.get_meta("stage1_sprite_count_tree", -1)) == 14, "trees 14")
	_check(int(container.get_meta("stage1_sprite_count_mushroom", -1)) == 18, "mushrooms 18 (12 skirt + 6 rim)")
	_check(int(container.get_meta("stage1_sprite_count_flowers", -1)) == 38, "flowers 38 (16 skirt + 8 rim + 14 tufts)")
	_check(int(container.get_meta("stage1_sprite_count_grass", -1)) == 56, "grass 56 (24 skirt + 12 rim + 20 tufts)")
	_check(int(container.get_meta("stage1_sprite_count_rock", -1)) == 14, "rocks 14 (10 skirt + 4 rim)")
	_check(int(container.get_meta("stage1_sprite_draws", -1)) == 6, "sprite draws 6")
	_check(int(container.get_meta("stage1_river_quads", -1)) == 3, "river quads 3")
	var river_origins: PackedVector3Array = container.get_meta("stage1_river_origins", PackedVector3Array())
	_check(river_origins.size() == 3, "3 river origins stored")
	# Materials: every sprite MultiMesh must be alpha-scissor 0.5,
	# unshaded, with a texture that has real alpha.
	var mmis: int = 0
	var mats_ok: bool = true
	for ch in container.get_children():
		if ch is MultiMeshInstance3D:
			var mmi := ch as MultiMeshInstance3D
			var mat: Material = mmi.material_override
			# Stage 1 has no theme prop set, so every textured
			# MultiMesh in the container is a sprite mesh.
			if mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_texture != null:
				var tex_path: String = (mat as StandardMaterial3D).albedo_texture.resource_path
				if tex_path.begins_with("res://assets/art/stage1/"):
					mmis += 1
					var sm := mat as StandardMaterial3D
					if sm.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
						mats_ok = false
						print("[FAIL] material not alpha-scissor: ", tex_path)
					if not is_equal_approx(sm.alpha_scissor_threshold, 0.5):
						mats_ok = false
						print("[FAIL] scissor threshold != 0.5: ", tex_path)
					if sm.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
						mats_ok = false
						print("[FAIL] material not unshaded: ", tex_path)
					# prop_origins must cover every instance (M4 probe).
					var stored: PackedVector3Array = mmi.get_meta("prop_origins", PackedVector3Array())
					if stored.size() != mmi.multimesh.instance_count:
						mats_ok = false
						print("[FAIL] prop_origins mismatch: ", tex_path, " stored=", stored.size(), " instances=", mmi.multimesh.instance_count)
	_check(mmis == 6, "6 sprite MultiMeshes with stage1 textures (got %d)" % mmis)
	_check(mats_ok, "all sprite materials alpha-scissor 0.5 + unshaded + origins cover instances")
	# Source images really have alpha.
	var alpha_ok: bool = true
	for f in ["tree.png", "mushroom.png", "flowers.png", "grass.png", "rock.png", "river.png"]:
		var img: Image = Image.load_from_file("res://assets/art/stage1/" + f)
		if img == null or img.detect_alpha() == Image.ALPHA_NONE:
			alpha_ok = false
			print("[FAIL] no alpha in source: ", f)
	_check(alpha_ok, "all 6 source PNGs have real alpha")
	# Placement (FIX ROUND 2026-11-26: three origin classes now):
	#  * skirt (y ~ -0.26): outside the slab, clear of the pond/well/
	#    merchant (>= 4.0) and the stream (>= 2.0);
	#  * rim (y ~ 0.02, on the slab rim band): clear of the entrance
	#    gate (>= 3.0) and the core (>= 2.0);
	#  * corner tuft (y ~ 0.02, inside the grid): on a slot cell,
	#    >= 0.6 from the cell center (never covers the pad).
	# River origins are the exception BY DESIGN: they overlay the
	# stream, so they must be ON it (within 1.0 of a stream point)
	# instead of clear of it; pond/well/merchant clearance applies.
	var half_x: float = float(b.cols) * Battle.TILE * 0.5 + 1.0
	var half_z: float = float(b.rows) * Battle.TILE * 0.5 + 1.0
	var grid_x: float = float(b.cols) * Battle.TILE * 0.5
	var grid_z: float = float(b.rows) * Battle.TILE * 0.5
	var pond := Vector2(-(half_x + 2.5), -half_z * 0.6)
	var well_pos: Vector3 = b.get("_well_pos")
	var merch_spot: Vector3 = b.get("_merchant_spot")
	var stream_pts: Array = b.get("_stream_pts")
	var gate: Vector3 = (b.path_world[0] as Vector3) if not b.path_world.is_empty() else Vector3.ZERO
	var core_w: Vector3 = (b.path_world[b.path_world.size() - 1] as Vector3) if not b.path_world.is_empty() else Vector3.ZERO
	var place_ok: bool = true
	var n_skirt: int = 0
	var n_rim: int = 0
	var n_tuft: int = 0
	for p in origins:
		var v: Vector3 = p
		if v.y < -0.1:
			# Skirt class.
			n_skirt += 1
			if absf(v.x) < half_x + 0.8 and absf(v.z) < half_z + 0.8:
				place_ok = false
				print("[FAIL] skirt sprite on field slab: ", v)
			if Vector2(v.x, v.z).distance_to(pond) < 4.0:
				place_ok = false
				print("[FAIL] sprite too close to pond: ", v)
			if Vector2(v.x, v.z).distance_to(Vector2(well_pos.x, well_pos.z)) < 4.0:
				place_ok = false
				print("[FAIL] sprite too close to well: ", v)
			if Vector2(v.x, v.z).distance_to(Vector2(merch_spot.x, merch_spot.z)) < 4.0:
				place_ok = false
				print("[FAIL] sprite too close to merchant: ", v)
			for sp in stream_pts:
				var sv: Vector3 = sp
				if Vector2(v.x - sv.x, v.z - sv.z).length() < 2.0:
					place_ok = false
					print("[FAIL] sprite too close to stream: ", v, " near ", sv)
					break
		elif absf(v.x) <= grid_x and absf(v.z) <= grid_z:
			# Corner-tuft class: inside the grid.
			n_tuft += 1
			var cell: Vector2i = b.world_to_cell(v)
			if not b.is_slot_cell(cell):
				place_ok = false
				print("[FAIL] tuft not on a slot cell: ", v, " cell ", cell)
			else:
				var c: Vector3 = b.cell_to_world(cell)
				if Vector2(v.x - c.x, v.z - c.z).length() < 0.6:
					place_ok = false
					print("[FAIL] tuft too close to pad center: ", v)
			if Vector2(v.x - gate.x, v.z - gate.z).length() < 2.5:
				place_ok = false
				print("[FAIL] tuft too close to entrance gate: ", v)
			if Vector2(v.x - core_w.x, v.z - core_w.z).length() < 2.0:
				place_ok = false
				print("[FAIL] tuft too close to core: ", v)
		else:
			# Rim class: on the slab rim band.
			n_rim += 1
			var on_rim: bool = (absf(v.x) > grid_x and absf(v.x) <= grid_x + 1.0 and absf(v.z) <= grid_z + 1.0) or (absf(v.z) > grid_z and absf(v.z) <= grid_z + 1.0 and absf(v.x) <= grid_x + 1.0)
			if not on_rim:
				place_ok = false
				print("[FAIL] rim sprite off the rim band: ", v)
			if Vector2(v.x - gate.x, v.z - gate.z).length() < 3.0:
				place_ok = false
				print("[FAIL] rim sprite too close to entrance gate: ", v)
			if Vector2(v.x - core_w.x, v.z - core_w.z).length() < 2.0:
				place_ok = false
				print("[FAIL] rim sprite too close to core: ", v)
	_check(place_ok, "all %d sprite origins placed (skirt %d / rim %d / tuft %d)" % [origins.size(), n_skirt, n_rim, n_tuft])
	_check(n_skirt == 76, "skirt origins still 76 (got %d)" % n_skirt)
	_check(n_rim == 30, "rim origins 30 (got %d)" % n_rim)
	_check(n_tuft == 34, "corner tufts 34 (got %d)" % n_tuft)
	var river_ok: bool = true
	for p in river_origins:
		var v: Vector3 = p
		if absf(v.x) < half_x + 0.8 and absf(v.z) < half_z + 0.8:
			river_ok = false
			print("[FAIL] river quad on field slab: ", v)
		if Vector2(v.x, v.z).distance_to(pond) < 4.0:
			river_ok = false
			print("[FAIL] river quad too close to pond: ", v)
		var near_stream: bool = false
		for sp in stream_pts:
			var sv: Vector3 = sp
			if Vector2(v.x - sv.x, v.z - sv.z).length() < 1.0:
				near_stream = true
				break
		if not near_stream:
			river_ok = false
			print("[FAIL] river quad not on the stream: ", v)
	_check(river_ok, "all %d river quads on the stream, off-field, clear of pond" % river_origins.size())
	# Stream meshes untouched and visible.
	var water: Node = b.get_node_or_null("StreamWater")
	var foam: Node = b.get_node_or_null("StreamFoam")
	_check(water != null and (water as Node3D).visible, "StreamWater exists and visible")
	_check(foam != null and (foam as Node3D).visible, "StreamFoam exists and visible")
	# Draw-call estimate.
	var est: Dictionary = b.estimate_draw_calls()
	print("[drawcalls] stage-1 prep estimate: base=%d shadow=%d total=%d" % [int(est["base"]), int(est["shadow"]), int(est["total"])])


func _capture() -> void:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		print("[capture] no viewport texture (headless render unavailable)")
		return
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty (headless render unavailable)")
		return
	print("[capture] viewport image %dx%d format=%s" % [img.get_width(), img.get_height(), str(img.get_format())])
	var err: int = img.save_png("/tmp/stage1_capture.png")
	print("[capture] saved /tmp/stage1_capture.png err=%d" % err)
