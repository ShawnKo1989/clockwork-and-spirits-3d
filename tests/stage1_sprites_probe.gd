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
	_check(int(res2.get("stage1_sprites", {}).get("sprites", -1)) == 76, "re-apply still reports 76 sprites")
	_check(bool(_battle.get_meta("stage1_sprites_applied", false)), "flag set after re-apply")
	var c2: Node = _battle.get_node_or_null("StageThemeProps")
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
	_check(bool(b.get_meta("stage1_sprites_applied", false)), "stage1_sprites_applied flag set")
	var container: Node = b.get_node_or_null("StageThemeProps")
	_check(container != null, "StageThemeProps container exists")
	if container == null:
		return
	var origins: PackedVector3Array = container.get_meta("stage1_sprite_origins", PackedVector3Array())
	_check(origins.size() == 76, "76 sprite origins (got %d)" % origins.size())
	_check(int(container.get_meta("stage1_sprite_count_tree", -1)) == 14, "trees 14")
	_check(int(container.get_meta("stage1_sprite_count_mushroom", -1)) == 12, "mushrooms 12")
	_check(int(container.get_meta("stage1_sprite_count_flowers", -1)) == 16, "flowers 16")
	_check(int(container.get_meta("stage1_sprite_count_grass", -1)) == 24, "grass 24")
	_check(int(container.get_meta("stage1_sprite_count_rock", -1)) == 10, "rocks 10")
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
	# Placement: every sprite origin on the skirt and clear of the
	# pond/well/merchant (>=4.0) and the stream (>=2.0). River
	# origins are the exception BY DESIGN: they overlay the stream,
	# so they must be ON it (within 1.0 of a stream point) instead
	# of clear of it; pond/well/merchant clearance still applies.
	var half_x: float = float(b.cols) * Battle.TILE * 0.5 + 1.0
	var half_z: float = float(b.rows) * Battle.TILE * 0.5 + 1.0
	var pond := Vector2(-(half_x + 2.5), -half_z * 0.6)
	var well_pos: Vector3 = b.get("_well_pos")
	var merch_spot: Vector3 = b.get("_merchant_spot")
	var stream_pts: Array = b.get("_stream_pts")
	var place_ok: bool = true
	for p in origins:
		var v: Vector3 = p
		if absf(v.x) < half_x + 0.8 and absf(v.z) < half_z + 0.8:
			place_ok = false
			print("[FAIL] sprite on field slab: ", v)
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
	_check(place_ok, "all %d sprite origins on skirt and clear" % origins.size())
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
