class_name StageScenery
extends RefCounted
## M4 Agent C — per-stage scenery applier.
##
## apply(battle, stage_id) re-themes a Battle scene that _ready()
## already built with the Stage 1 meadow look:
##   1. environment + sun retinted from StageTheme,
##   2. ground / skirt / path-ribbon vertex colors rebuilt in place
##      from the theme (same geometry, same noise — new palette),
##   3. Stage 1 dressing hidden or recolored per the theme flags,
##   4. the stage's own prop set added under one "StageThemeProps"
##      container (MultiMesh / merged meshes only — cheap).
##
## 2026-11-26 visual pass (reference style, see theme.gd): Stage 1
## also gets a DENSIFY step — the battle-built meadow MultiMeshes
## (tufts / flowers / bushes / rocks / mushrooms / clover / trees)
## grow more instances and the fence mesh gains two more runs, so
## the meadow reads as dense as the reference. Densifying EXTENDS
## existing meshes (instance_count grows, no new node): it costs
## ZERO new draw calls, and the M4 probe's "S1 adds 0 draws" still
## holds. Everything still sits on the skirt ring only, clear of
## the path / pads / pond / well / merchant / stream.
##
## NOTHING is ever placed on a path cell or a buildable pad: every
## new prop sits on the skirt ring outside the field slab (the field
## is fully used by path + pads + obstacles), and every retint works
## on nodes battle.gd already built. Safe to call for any stage id
## (unknown -> Stage 1 theme, never a crash) and safe to call twice
## (the old props container is freed first; color rebuilds are
## computed from vertex positions, not from previous colors; the
## densify step is guarded by a battle meta flag so a second call
## adds nothing).
##
## HOOK (coordinator wires this one line; this file never touches
## battle.gd): in Battle._ready(), after _build_scenery(), add:
##     StageScenery.apply(self, stage_id)

const SKIRT_TOP: float = -0.26
const SKIRT_HALF_X: float = 38.0
const SKIRT_HALF_Z: float = 30.0


## Apply a stage theme to a built Battle. Returns a result dict:
## {stage_id, num, name, fallback, theme, props_instances,
##  draws_added, hidden_count, kept_count}.
static func apply(battle: Battle, stage_id: String) -> Dictionary:
	var theme: Dictionary = StageTheme.get_theme(stage_id)
	var result: Dictionary = {
		"stage_id": str(stage_id), "num": int(theme.get("num", 1)),
		"name": str(theme.get("name", "?")), "fallback": bool(theme.get("fallback", false)),
		"theme": theme, "props_instances": 0, "draws_added": 0,
		"hidden_count": 0, "kept_count": 0,
	}
	if battle == null:
		return result
	# Fresh props container (re-apply frees the previous one).
	var old: Node = battle.get_node_or_null("StageThemeProps")
	if old != null:
		old.queue_free()
		# The Stage 1 sprites live in this container, so freeing it
		# invalidates the "already applied" flag — a re-apply must
		# rebuild them (Stage1Sprites.apply is idempotent per
		# container, not per battle lifetime).
		battle.remove_meta("stage1_sprites_applied")
	var container := Node3D.new()
	container.name = "StageThemeProps"
	battle.add_child(container)

	var cat: Dictionary = _catalog(battle)
	_retint_lights(battle, theme)
	_retint_ground(battle, cat, theme)
	_retint_scenery(battle, cat, theme, result)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261125 + int(theme.get("num", 1)) * 101
	# Stage 1 only: densify the meadow to reference density (extends
	# existing meshes — 0 new draw calls; see _densify_meadow).
	# 2026-11-30 editor-decor refactor: when the Stage 1 decor scene
	# is loaded (battle meta stage1_decor_loaded), the densified
	# instances AND the user sprites are already baked into the
	# scene — skip both steps here so nothing doubles. The result
	# still reports the baked sprite counts (read off the decor
	# scene's Sprites group) so the sprites probe keeps working.
	if int(theme.get("num", 1)) == 1:
		if bool(battle.get_meta("stage1_decor_loaded", false)):
			result["stage1_sprites"] = _baked_sprite_report(battle)
		else:
			_densify_meadow(battle, cat, rng, theme, result)
			# Stage 1 only: user-supplied sprite props (textured quads,
			# 6 draws — reported separately under "stage1_sprites", NOT
			# folded into draws_added: the M4 probe asserts S1 theme
			# props cost 0 draws, and the sprites are a different layer
			# from the per-stage theme prop sets).
			result["stage1_sprites"] = Stage1Sprites.apply(battle, container, rng)
	var built: Dictionary = _build_props(battle, container, rng, theme)
	result["props_instances"] = int(built.get("instances", 0))
	result["draws_added"] = int(built.get("draws", 0))
	battle.set_meta("stage_theme_applied", int(theme.get("num", 1)))
	return result


## Sprite report for a baked Stage 1 decor scene (2026-11-30): the
## sprite counts live as metas on the decor scene's Sprites group
## (written there by tools/bake_stage1_decor.gd). Same shape as
## Stage1Sprites.apply()'s result so callers/probes read one format.
static func _baked_sprite_report(battle: Battle) -> Dictionary:
	var report := {
		"applied": false, "decor_scene": true, "sprites": 0, "draws": 0,
		"counts": {}, "river_quads": 0, "missing": [],
	}
	var decor: Node = battle.get_node_or_null("Stage1Decor")
	if decor == null:
		return report
	var sprites: Node = decor.get_node_or_null("Sprites")
	if sprites == null:
		return report
	var origins: PackedVector3Array = sprites.get_meta("stage1_sprite_origins", PackedVector3Array())
	report["sprites"] = origins.size()
	report["draws"] = int(sprites.get_meta("stage1_sprite_draws", 0))
	report["river_quads"] = int(sprites.get_meta("stage1_river_quads", 0))
	var counts: Dictionary = {}
	for key in ["tree", "mushroom", "flowers", "grass", "rock"]:
		counts[key] = int(sprites.get_meta("stage1_sprite_count_" + key, 0))
	report["counts"] = counts
	return report


# ------------------------------------------------------------------ catalog
## Identify the nodes battle.gd built, by geometry signature.
## battle.gd builds everything unnamed, so identification is by
## mesh type + measurements + vertex y-levels (all stable values
## from _build_terrain/_build_scenery/_build_field_dressing).
## Anything unrecognized is left alone (never hidden, never
## recolored) — a wrong guess here must cost nothing.
static func _catalog(battle: Battle) -> Dictionary:
	var cat: Dictionary = {
		"ground_patches": null, "path_ribbon": null, "skirt_plane": null,
		"skirt_box": null, "ground_slab": null, "hills": null, "trunks": null,
		"canopy": null, "pines": null, "clouds": null, "glow": null,
		"pond": null, "pond_foam": null, "tufts": null, "flowers": null,
		"clover": null, "dew": null, "bushes": null, "rocks": null,
		"fence": null, "torches": [], "mush_cap": null, "mush_stem": null,
		"stream_bank": null, "stream_water": null, "stream_foam": null,
		"stream_sparkles": null, "bfly_l": null, "bfly_r": null, "bfly_body": null,
		"edge_tufts": null, "edge_pebbles": null, # M5 terrace-edge dressing
	}
	var half_x: float = float(battle.cols) * Battle.TILE * 0.5 + 1.0
	var half_z: float = float(battle.rows) * Battle.TILE * 0.5 + 1.0
	var torch_spots: Array = _torch_spots(battle, half_x, half_z)
	for child in battle.get_children():
		if child == battle.get_node_or_null("StageThemeProps"):
			continue
		if child is MultiMeshInstance3D:
			_catalog_multimesh(child as MultiMeshInstance3D, cat)
		elif child is MeshInstance3D:
			_catalog_mesh(child as MeshInstance3D, cat, half_x, half_z, torch_spots)
	# Pads are found by member, not by signature (they share the
	# ArrayMesh shape with the fence/statics).
	if battle.get("_pad_mesh") != null:
		cat["pads"] = battle.get("_pad_mesh")
	return cat


static func _torch_spots(battle: Battle, half_x: float, half_z: float) -> Array:
	var spots: Array = []
	if not battle.path_world.is_empty():
		var ent: Vector3 = battle.path_world[0]
		spots.append(ent + Vector3(0, 0, 1.7))
		spots.append(ent + Vector3(0, 0, -1.7))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			spots.append(Vector3(sx * (half_x + 1.2), SKIRT_TOP, sz * (half_z + 1.2)))
	return spots


static func _catalog_multimesh(mmi: MultiMeshInstance3D, cat: Dictionary) -> void:
	var mm: MultiMesh = mmi.multimesh
	if mm == null or mm.mesh == null:
		return
	var mesh: Mesh = mm.mesh
	var count: int = mm.instance_count
	if mesh is SphereMesh:
		var r: float = (mesh as SphereMesh).radius
		if is_equal_approx(r, 1.0) and count == 10:
			cat["hills"] = mmi
		elif is_equal_approx(r, 1.0) and count == 6:
			cat["clouds"] = mmi
		elif is_equal_approx(r, 0.7):
			cat["canopy"] = mmi
		elif is_equal_approx(r, 0.1):
			cat["flowers"] = mmi # count grows with the S1 densify (80 -> 140)
		elif is_equal_approx(r, 0.5):
			cat["clover"] = mmi # count grows with the S1 densify (16 -> 24)
		elif is_equal_approx(r, 0.05) and count == 24:
			cat["dew"] = mmi
		elif is_equal_approx(r, 0.05) and count == 6:
			cat["bfly_body"] = mmi
		elif is_equal_approx(r, 0.6):
			cat["bushes"] = mmi
		elif is_equal_approx(r, 0.3):
			cat["rocks"] = mmi
		elif is_equal_approx(r, 0.22):
			cat["edge_pebbles"] = mmi # M5 terrace-edge pebbles
		elif is_equal_approx(r, 0.28):
			cat["mush_cap"] = mmi # count grows with the S1 densify (14 -> 24)
		elif is_equal_approx(r, 0.09) and count == 24:
			cat["stream_sparkles"] = mmi
	elif mesh is CylinderMesh:
		var cm := mesh as CylinderMesh
		if is_equal_approx(cm.top_radius, 0.14) and is_equal_approx(cm.bottom_radius, 0.2):
			cat["trunks"] = mmi
		elif is_equal_approx(cm.top_radius, 0.0) and is_equal_approx(cm.bottom_radius, 0.85):
			cat["pines"] = mmi
		elif is_equal_approx(cm.top_radius, 0.0) and is_equal_approx(cm.bottom_radius, 0.16):
			cat["tufts"] = mmi
		elif is_equal_approx(cm.top_radius, 0.0) and is_equal_approx(cm.bottom_radius, 0.13):
			cat["edge_tufts"] = mmi # M5 terrace-edge tufts
		elif is_equal_approx(cm.top_radius, 0.09) and is_equal_approx(cm.bottom_radius, 0.11):
			cat["mush_stem"] = mmi
	elif mesh is QuadMesh:
		# Butterfly wings: two QuadMesh MultiMeshes (left/right).
		# They have no per-instance colors in the catalog sense;
		# wing material is shared, so either key hides both.
		if cat.get("bfly_l") == null:
			cat["bfly_l"] = mmi
		else:
			cat["bfly_r"] = mmi


static func _catalog_mesh(mi: MeshInstance3D, cat: Dictionary, half_x: float, half_z: float, torch_spots: Array) -> void:
	var mesh: Mesh = mi.mesh
	if mesh == null:
		return
	# M5: the carved stream meshes are NAMED in battle.gd (their
	# multi-level geometry no longer matches the old flat-y
	# signatures below) — names win over signatures.
	if mi.name == "StreamBank":
		cat["stream_bank"] = mi
		return
	if mi.name == "StreamWater":
		cat["stream_water"] = mi
		return
	if mi.name == "StreamFoam":
		cat["stream_foam"] = mi
		return
	if mesh is BoxMesh:
		var sz: Vector3 = (mesh as BoxMesh).size
		if is_equal_approx(sz.x, 76.0) and is_equal_approx(sz.z, 60.0):
			cat["skirt_box"] = mi
		elif is_equal_approx(sz.y, 0.4) and sz.x > 10.0:
			cat["ground_slab"] = mi
		return
	if mesh is CylinderMesh:
		var cm := mesh as CylinderMesh
		if is_equal_approx(cm.top_radius, 3.2) and is_equal_approx(cm.bottom_radius, 3.2):
			cat["pond"] = mi
		return
	if mesh is TorusMesh:
		var tm := mesh as TorusMesh
		if tm.inner_radius > 3.0:
			cat["pond_foam"] = mi
		return
	if mesh is SphereMesh:
		# Sun glow: big sphere high in the far sky.
		if mi.position.y > 20.0:
			cat["glow"] = mi
		return
	if mesh is ArrayMesh:
		_catalog_array_mesh(mi, cat, half_x, half_z, torch_spots)


static func _catalog_array_mesh(mi: MeshInstance3D, cat: Dictionary, half_x: float, half_z: float, torch_spots: Array) -> void:
	var arrays: Array = (mi.mesh as ArrayMesh).surface_get_arrays(0)
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
		return
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		return
	var ymin: float = 1e9
	var ymax: float = -1e9
	var all_inside: bool = true
	var near_torch: bool = false
	for v in verts:
		ymin = minf(ymin, v.y)
		ymax = maxf(ymax, v.y)
		if absf(v.x) > half_x + 0.01 or absf(v.z) > half_z + 0.01:
			all_inside = false
		for s in torch_spots:
			var sp: Vector3 = s
			if Vector2(v.x - sp.x, v.z - sp.z).length() < 1.0 and v.y < 1.8:
				near_torch = true
	# Single-level horizontal sheets, identified by their y.
	if is_equal_approx(ymax, ymin):
		var y: float = ymin
		if is_equal_approx(y, 0.015):
			cat["ground_patches"] = mi
		elif is_equal_approx(y, 0.12):
			cat["path_ribbon"] = mi
		elif is_equal_approx(y, -0.25):
			cat["skirt_plane"] = mi
		elif is_equal_approx(y, -0.23):
			cat["stream_bank"] = mi
		elif is_equal_approx(y, -0.20):
			cat["stream_water"] = mi
		elif y > -0.19 and y < -0.17:
			cat["stream_foam"] = mi
		return
	# Multi-level meshes: fence (skirt edge, low) vs torches (tall,
	# at the torch spots) vs statics (inside the field — keep).
	if all_inside:
		return # obstacles / core / gate — never touch
	if near_torch and ymax > 1.3:
		(cat["torches"] as Array).append(mi)
	elif ymin < -0.2 and ymax < 1.3:
		cat["fence"] = mi


# ------------------------------------------------------------------ lights
static func _retint_lights(battle: Battle, theme: Dictionary) -> void:
	for child in battle.get_children():
		if child is WorldEnvironment:
			var env: Environment = (child as WorldEnvironment).environment
			if env == null:
				continue
			if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
				var sm := env.sky.sky_material as ProceduralSkyMaterial
				sm.sky_top_color = theme.get("sky_top", Color(0.32, 0.60, 0.92))
				sm.sky_horizon_color = theme.get("sky_horizon", Color(1.0, 0.82, 0.55))
				sm.ground_bottom_color = theme.get("sky_ground_bottom", Color(0.2, 0.32, 0.22))
				sm.ground_horizon_color = theme.get("sky_ground_horizon", Color(0.85, 0.78, 0.55))
			env.ambient_light_color = theme.get("ambient_color", Color(0.62, 0.58, 0.48))
			env.ambient_light_energy = float(theme.get("ambient_energy", 0.95))
			env.fog_light_color = theme.get("fog_color", Color(0.78, 0.76, 0.62))
			env.fog_depth_begin = float(theme.get("fog_begin", 65.0))
			env.fog_depth_end = float(theme.get("fog_end", 150.0))
		elif child is DirectionalLight3D:
			var sun := child as DirectionalLight3D
			sun.light_color = theme.get("sun_color", Color(1, 0.92, 0.78))
			sun.light_energy = float(theme.get("sun_energy", 1.35))
			sun.rotation_degrees = theme.get("sun_rotation", Vector3(-55, -35, 0))


# ------------------------------------------------------------------ ground
## Soft painterly ground color at a world position (same hash/fbm
## construction as Battle._soft_grass_color, re-implemented here so
## the rebuild does not depend on battle's private helpers).
static func _hash2(ix: int, iz: int) -> float:
	var h: int = (ix * 374761393 + iz * 668265263) ^ 0x5bf03635
	h = (h ^ (h >> 13)) * 1274126177
	return float((h ^ (h >> 16)) & 0xffffff) / float(0xffffff)


static func _vnoise(x: float, z: float) -> float:
	var ix: int = int(floor(x))
	var iz: int = int(floor(z))
	var fx: float = x - float(ix)
	var fz: float = z - float(iz)
	var sx: float = fx * fx * (3.0 - 2.0 * fx)
	var sz: float = fz * fz * (3.0 - 2.0 * fz)
	var a: float = _hash2(ix, iz)
	var b: float = _hash2(ix + 1, iz)
	var c: float = _hash2(ix, iz + 1)
	var d: float = _hash2(ix + 1, iz + 1)
	return lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sz)


static func _fbm2(x: float, z: float) -> float:
	var v: float = 0.0
	var amp: float = 0.55
	var freq: float = 1.0
	for i in range(3):
		v += amp * _vnoise(x * freq, z * freq)
		amp *= 0.5
		freq *= 2.3
	return clampf(v, 0.0, 1.0)


static func _soft_ground_color(x: float, z: float, base: Color, deep: Color, light: Color) -> Color:
	var n1: float = _fbm2(x * 0.11 + 7.3, z * 0.11 + 2.1)
	var n2: float = _fbm2(x * 0.31 + 1.7, z * 0.31 + 9.4)
	var col: Color = base
	if n1 < 0.38:
		col = col.lerp(deep, (0.38 - n1) * 1.6)
	elif n1 > 0.62:
		col = col.lerp(light, (n1 - 0.62) * 1.7)
	var v: float = 0.88 + 0.20 * n2
	return Color(clampf(col.r * v, 0.0, 1.0), clampf(col.g * v, 0.0, 1.0), clampf(col.b * v, 0.0, 1.0))


## Rebuild one vertex-colored mesh in place: same vertices and
## normals, new colors from `color_fn` (a Callable taking a
## Vector3 and returning a Color). Returns false if not rebuildable.
static func _rebuild_colors(mi: MeshInstance3D, color_fn: Callable) -> bool:
	if mi == null or mi.mesh == null or not (mi.mesh is ArrayMesh):
		return false
	var am := mi.mesh as ArrayMesh
	if am.get_surface_count() < 1:
		return false
	var arrays: Array = am.surface_get_arrays(0)
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
		return false
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var cols := PackedColorArray()
	cols.resize(verts.size())
	for i in range(verts.size()):
		cols[i] = color_fn.call(verts[i])
	arrays[Mesh.ARRAY_COLOR] = cols
	var nm := ArrayMesh.new()
	nm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	nm.surface_set_material(0, am.surface_get_material(0))
	mi.mesh = nm
	return true


## Recolor the stream bank mesh: the baked Stage 1 colors run
## grass-green at the outer edge to pale sand at the bed. Map that
## gradient by luminance onto the theme (ground_outer -> sand), so
## the brook's bed reads in the stage palette on every stage.
static func _recolor_bank(mi: MeshInstance3D, theme: Dictionary) -> void:
	if mi == null or mi.mesh == null or not (mi.mesh is ArrayMesh):
		return
	var am := mi.mesh as ArrayMesh
	var arrays: Array = am.surface_get_arrays(0)
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or arrays[Mesh.ARRAY_COLOR] == null:
		return
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var lmin: float = 1e9
	var lmax: float = -1e9
	var lums: Array[float] = []
	for c in cols:
		var l: float = 0.3 * c.r + 0.5 * c.g + 0.2 * c.b
		lums.append(l)
		lmin = minf(lmin, l)
		lmax = maxf(lmax, l)
	var edge: Color = theme.get("ground_outer", Color(0.23, 0.47, 0.26))
	var sand: Color = theme.get("sand", Color(0.86, 0.77, 0.56))
	var out := PackedColorArray()
	out.resize(cols.size())
	for i in range(cols.size()):
		var f: float = 0.5 if lmax <= lmin else clampf((lums[i] - lmin) / (lmax - lmin), 0.0, 1.0)
		out[i] = edge.lerp(sand, f)
	arrays[Mesh.ARRAY_COLOR] = out
	var nm := ArrayMesh.new()
	nm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	nm.surface_set_material(0, am.surface_get_material(0))
	mi.mesh = nm


static func _retint_ground(battle: Battle, cat: Dictionary, theme: Dictionary) -> void:
	var ground: Color = theme.get("ground", Color(0.31, 0.54, 0.29))
	var deep: Color = theme.get("patch_deep", ground * 0.6)
	var light: Color = theme.get("patch_light", ground)
	var outer: Color = theme.get("ground_outer", ground * 0.8)
	var dirt: Color = theme.get("dirt", Color(0.74, 0.5, 0.27))
	# Slab sides (the terrace edge) + skirt box: solid albedo.
	if cat.get("ground_slab") != null:
		var slab := cat["ground_slab"] as MeshInstance3D
		if slab.material_override is StandardMaterial3D:
			(slab.material_override as StandardMaterial3D).albedo_color = ground * 0.85
	if cat.get("skirt_box") != null:
		var skirt := cat["skirt_box"] as MeshInstance3D
		if skirt.material_override is StandardMaterial3D:
			(skirt.material_override as StandardMaterial3D).albedo_color = outer
	# Field ground patches: painterly noise in the theme palette.
	_rebuild_colors(cat.get("ground_patches"), func(v: Vector3) -> Color:
		return _soft_ground_color(v.x, v.z, ground, deep, light))
	# Skirt plane: same treatment in the outer palette.
	_rebuild_colors(cat.get("skirt_plane"), func(v: Vector3) -> Color:
		return _soft_ground_color(v.x, v.z, outer, outer.lerp(deep, 0.5), outer.lerp(light, 0.4)))
	# Path ribbon: warm dirt in the middle, blending to ground at the
	# edges — distance to the real path centerline, so the rebuild
	# is identical in shape to the Stage 1 ribbon. The very center
	# is sun-bleached (PATH_WORN) like a much-walked road, the
	# middle band is the theme dirt, and the edge fades softly into
	# the grass over a wider blend zone than before.
	var path_pts: Array = battle.path_world
	# Sun-bleached worn center: the theme dirt lightened, so every
	# stage's road gets the same dry walked center in its own hue.
	# FIX ROUND 2026-11-26 (S1 only): the old wash (0.28 mix, 0.45
	# center) lifted the S1 dirt toward pale cream (1.0,0.95,0.85)
	# and the path clipped to bright yellow (255,255,120) under the
	# S1 sun + ACES. S1 keeps a faint worn center (0.12 / 0.30);
	# other stages keep the established wash (untouched).
	var is_s1: bool = int(theme.get("num", 1)) == 1
	var worn_mix: float = 0.12 if is_s1 else 0.28
	var center_mix: float = 0.30 if is_s1 else 0.45
	var worn: Color = dirt.lerp(Color(1.0, 0.95, 0.85), worn_mix)
	_rebuild_colors(cat.get("path_ribbon"), func(v: Vector3) -> Color:
		var best: float = 1e9
		for i in range(path_pts.size() - 1):
			var a: Vector3 = path_pts[i]
			var b: Vector3 = path_pts[i + 1]
			var ab: Vector3 = b - a
			var t: float = clampf((v - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
			best = minf(best, (v - (a + ab * t)).length())
		var edge: float = clampf(best / 1.05, 0.0, 1.0)
		var col: Color = dirt.lerp(worn, clampf(1.0 - best / 0.45, 0.0, 1.0) * center_mix)
		col = col.lerp(col.lerp(ground, 0.6), edge)
		var vv: float = 0.93 + 0.07 * _vnoise(v.x * 0.5 + 3.1, v.z * 0.5 + 8.2)
		return Color(clampf(col.r * vv, 0.0, 1.0), clampf(col.g * vv, 0.0, 1.0), clampf(col.b * vv, 0.0, 1.0)))
	# Stream banks: the carved sand bed is recolored from the theme
	# (grass edge -> sand) so the brook reads in the stage palette
	# instead of keeping Stage 1's green/sand on every stage.
	_recolor_bank(cat.get("stream_bank"), theme)
	# Slot pads: tint the wood toward the theme pad color.
	# PREVIEW ONLY (2026-12-02): keep the pads semi-transparent
	# (alpha 0.55) — the old opaque rebuild wiped the alpha the
	# pad mesh was built with, so the slots read as solid discs.
	if cat.get("pads") != null:
		var pads := cat["pads"] as MeshInstance3D
		var pad_col: Color = theme.get("pad", Color(0.55, 0.44, 0.28))
		_rebuild_colors(pads, func(v: Vector3) -> Color:
			var c: Color = Color(0.55, 0.44, 0.28).lerp(pad_col, 0.55)
			return Color(c.r, c.g, c.b, 0.55))


# ------------------------------------------------------------------ scenery
## Retint / hide the Stage 1 scenery per the theme flags.
static func _retint_scenery(battle: Battle, cat: Dictionary, theme: Dictionary, result: Dictionary) -> void:
	# Hills: keep everywhere, recolored to the theme.
	_recolor_instances(cat.get("hills"), theme.get("hill", Color(0.32, 0.52, 0.36)), 0.25)
	# Tree line: canopy / pines / trunks shown per theme.
	_set_visible(cat.get("canopy"), bool(theme.get("show_canopy", true)), result)
	_set_visible(cat.get("pines"), bool(theme.get("show_pines", true)), result)
	_set_visible(cat.get("trunks"), bool(theme.get("show_trunks", true)), result)
	if bool(theme.get("show_canopy", true)):
		_recolor_instances(cat.get("canopy"), theme.get("canopy", Color(0.16, 0.38, 0.18)), 0.5)
	if bool(theme.get("show_pines", true)):
		_recolor_instances(cat.get("pines"), (theme.get("canopy", Color(0.16, 0.38, 0.18)) as Color) * 0.85, 0.3)
	if bool(theme.get("show_trunks", true)) and cat.get("trunks") != null:
		var trunks := cat["trunks"] as MultiMeshInstance3D
		trunks.material_override = DesignTokens.mat(theme.get("trunk", Color(0.42, 0.29, 0.16)), 0.0, 0.9)
	# Clouds: recolored; S10 hides them (no sky to cloud over).
	# S9 reuses them as dark smoke (cloud_color is smoke-grey).
	var clouds := cat.get("clouds") as MultiMeshInstance3D
	if clouds != null:
		if int(theme.get("num", 1)) == 10:
			clouds.visible = false
			result["hidden_count"] = int(result["hidden_count"]) + 1
		elif clouds.material_override is StandardMaterial3D:
			var cm := clouds.material_override as StandardMaterial3D
			var cc: Color = theme.get("cloud_color", Color(0.92, 0.95, 0.97))
			cm.albedo_color = Color(cc.r, cc.g, cc.b, 0.85)
	# Sun glow: recolored, hidden when the theme has no glow (S10).
	var glow := cat.get("glow") as MeshInstance3D
	if glow != null:
		var gc: Color = theme.get("glow_color", Color(1, 0.85, 0.55))
		if gc.a <= 0.01 and gc.r <= 0.01 and gc.g <= 0.01 and gc.b <= 0.01:
			glow.visible = false
			result["hidden_count"] = int(result["hidden_count"]) + 1
		elif glow.material_override is StandardMaterial3D:
			(glow.material_override as StandardMaterial3D).albedo_color = Color(gc.r, gc.g, gc.b, 0.45)
	# Water: pond + stream keep / recolor / hide per theme.
	var keep_pond: bool = bool(theme.get("keep_pond", false))
	var keep_stream: bool = bool(theme.get("keep_stream", false))
	_set_visible(cat.get("pond"), keep_pond, result)
	_set_visible(cat.get("pond_foam"), keep_pond, result)
	if keep_pond and cat.get("pond") != null:
		var pond := cat["pond"] as MeshInstance3D
		pond.material_override = Tower.make_material(theme.get("water", Color(0.3, 0.6, 0.88)), 0.1, 0.15)
	_set_visible(cat.get("stream_bank"), keep_stream, result)
	_set_visible(cat.get("stream_water"), keep_stream, result)
	# Foam + sparkles only on flowing water — a frozen stream (S8)
	# keeps the ice ribbon but loses the white water.
	var flowing: bool = keep_stream and int(theme.get("num", 1)) != 8
	_set_visible(cat.get("stream_foam"), flowing, result)
	_set_visible(cat.get("stream_sparkles"), flowing, result)
	if keep_stream and cat.get("stream_water") != null:
		var water: Color = theme.get("water", Color(0.3, 0.6, 0.88))
		var frozen: bool = int(theme.get("num", 1)) == 8
		_recolor_water(cat.get("stream_water"), water, frozen)
	# Meadow dressing, per theme flags (recolored when kept).
	_set_visible(cat.get("tufts"), bool(theme.get("keep_tufts", false)), result)
	_set_visible(cat.get("flowers"), bool(theme.get("keep_flowers", false)), result)
	_set_visible(cat.get("bushes"), bool(theme.get("keep_bushes", false)), result)
	_set_visible(cat.get("rocks"), bool(theme.get("keep_rocks", false)), result)
	_set_visible(cat.get("clover"), bool(theme.get("keep_clover_dew", false)), result)
	_set_visible(cat.get("dew"), bool(theme.get("keep_clover_dew", false)), result)
	_set_visible(cat.get("mush_cap"), bool(theme.get("keep_mushrooms", false)), result)
	_set_visible(cat.get("mush_stem"), bool(theme.get("keep_mushrooms", false)), result)
	_set_visible(cat.get("fence"), bool(theme.get("keep_fence", false)), result)
	_set_visible(cat.get("bfly_l"), bool(theme.get("keep_butterflies", false)), result)
	_set_visible(cat.get("bfly_r"), bool(theme.get("keep_butterflies", false)), result)
	_set_visible(cat.get("bfly_body"), bool(theme.get("keep_butterflies", false)), result)
	for t in (cat.get("torches", []) as Array):
		_set_visible(t, bool(theme.get("keep_torches", false)), result)
	if bool(theme.get("keep_tufts", false)):
		_recolor_instances(cat.get("tufts"), (theme.get("ground", Color(0.31, 0.54, 0.29)) as Color) * 0.55, 0.45)
		_recolor_instances(cat.get("edge_tufts"), (theme.get("ground", Color(0.31, 0.54, 0.29)) as Color) * 0.55, 0.45)
	if bool(theme.get("keep_bushes", false)):
		_recolor_instances(cat.get("bushes"), (theme.get("canopy", Color(0.16, 0.38, 0.18)) as Color) * 1.1, 0.4)
	if bool(theme.get("keep_rocks", false)):
		_recolor_instances(cat.get("rocks"), _rock_color(theme), 0.3)
		_recolor_instances(cat.get("edge_pebbles"), _rock_color(theme), 0.3)
	# M5: terrace-edge dressing follows the same theme flags as the
	# meadow dressing it extends (tufts / rocks).
	_set_visible(cat.get("edge_tufts"), bool(theme.get("keep_tufts", false)), result)
	_set_visible(cat.get("edge_pebbles"), bool(theme.get("keep_rocks", false)), result)


## Rock grey for a theme: derived from its ground (sand -> warm
## grey, snow -> pale, ash/abyss -> dark).
static func _rock_color(theme: Dictionary) -> Color:
	var g: Color = theme.get("ground", Color(0.5, 0.5, 0.5))
	var lum: float = 0.3 * g.r + 0.5 * g.g + 0.2 * g.b
	if lum > 0.75:
		return Color(0.80, 0.84, 0.90)
	if lum > 0.55:
		return Color(0.62, 0.58, 0.52)
	if lum > 0.30:
		return Color(0.45, 0.42, 0.38)
	return Color(0.25, 0.24, 0.28)


static func _set_visible(node: Node, show: bool, result: Dictionary) -> void:
	if node == null:
		return
	if node is Node3D:
		(node as Node3D).visible = show
	if show:
		result["kept_count"] = int(result["kept_count"]) + 1
	else:
		result["hidden_count"] = int(result["hidden_count"]) + 1


## Recolor a colored MultiMesh's instances around `base`, with
## deterministic per-instance variation (hash of the index, so a
## re-apply produces the same colors).
static func _recolor_instances(mmi: MultiMeshInstance3D, base: Color, spread: float) -> void:
	if mmi == null or mmi.multimesh == null or not mmi.multimesh.use_colors:
		return
	var mm: MultiMesh = mmi.multimesh
	for i in range(mm.instance_count):
		var h: float = _hash2(i * 7 + 3, 11)
		var v: float = 1.0 - spread * 0.5 + spread * h
		mm.set_instance_color(i, Color(clampf(base.r * v, 0.0, 1.0), clampf(base.g * v, 0.0, 1.0), clampf(base.b * v, 0.0, 1.0)))


## Recolor the stream water ribbon: brighter original vertices were
## the sunlit middle, darker ones the banks — preserve that
## gradient in the theme's water colors. Frozen (S8): flat pale ice.
static func _recolor_water(mi: MeshInstance3D, water: Color, frozen: bool) -> void:
	if mi == null or mi.mesh == null or not (mi.mesh is ArrayMesh):
		return
	var am := mi.mesh as ArrayMesh
	var arrays: Array = am.surface_get_arrays(0)
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or arrays[Mesh.ARRAY_COLOR] == null:
		return
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var lmin: float = 1e9
	var lmax: float = -1e9
	var lums: Array[float] = []
	for c in cols:
		var l: float = 0.3 * c.r + 0.5 * c.g + 0.2 * c.b
		lums.append(l)
		lmin = minf(lmin, l)
		lmax = maxf(lmax, l)
	var edge: Color = water * 0.6
	var mid: Color = water.lerp(Color(0.72, 0.90, 1.0), 0.55) if not frozen else water
	var out := PackedColorArray()
	out.resize(cols.size())
	for i in range(cols.size()):
		if frozen:
			out[i] = water
		else:
			var f: float = 0.5 if lmax <= lmin else clampf((lums[i] - lmin) / (lmax - lmin), 0.0, 1.0)
			out[i] = edge.lerp(mid, f)
	arrays[Mesh.ARRAY_COLOR] = out
	var nm := ArrayMesh.new()
	nm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	nm.surface_set_material(0, am.surface_get_material(0))
	mi.mesh = nm


# ------------------------------------------------------------------ densify
## Skirt spot for the densify step: like _skirt_spot, but also clear
## of the stream (the brook winds down the west skirt — a tuft or a
## tree standing in the water would read as a bug). `npc_clear` /
## `stream_clear` tighten for big props (trees).
static func _meadow_spot(rng: RandomNumberGenerator, battle: Battle, npc_clear: float = 4.0, stream_clear: float = 2.0) -> Vector3:
	var half_x: float = float(battle.cols) * Battle.TILE * 0.5 + 1.0
	var half_z: float = float(battle.rows) * Battle.TILE * 0.5 + 1.0
	var stream_pts: Array = battle.get("_stream_pts")
	if stream_pts == null:
		stream_pts = []
	var well_pos: Vector3 = battle.get("_well_pos")
	var merch_spot: Vector3 = battle.get("_merchant_spot")
	var pond_x: float = -(half_x + 2.5)
	var pond_z: float = -half_z * 0.6
	for tries in range(40):
		var p := Vector3(rng.randf_range(-36.0, 36.0), 0.0, rng.randf_range(-28.0, 28.0))
		if absf(p.x) < half_x + 0.8 and absf(p.z) < half_z + 0.8:
			continue # on the slab — never decorate the field itself
		if Vector2(p.x, p.z).distance_to(Vector2(pond_x, pond_z)) < 4.0:
			continue # keep the pond clear
		if Vector2(p.x, p.z).distance_to(Vector2(well_pos.x, well_pos.z)) < npc_clear:
			continue # keep the well plaza clear
		if Vector2(p.x, p.z).distance_to(Vector2(merch_spot.x, merch_spot.z)) < npc_clear:
			continue # keep the merchant stall clear
		var on_stream: bool = false
		for sp in stream_pts:
			var sv: Vector3 = sp
			if Vector2(p.x - sv.x, p.z - sv.z).length() < stream_clear:
				on_stream = true
				break
		if on_stream:
			continue # keep the brook clear
		return Vector3(p.x, SKIRT_TOP, p.z)
	return Vector3(34.0, SKIRT_TOP, 26.0)


## Grow an existing MultiMesh with more instances (0 new draw
## calls). Returns the number of instances added. Growing
## instance_count preserves the existing instances; the new ones
## are written at the tail.
static func _extend_mm(mmi: MultiMeshInstance3D, transforms: Array, colors: Array = []) -> int:
	if mmi == null or mmi.multimesh == null or transforms.is_empty():
		return 0
	var mm: MultiMesh = mmi.multimesh
	var old: int = mm.instance_count
	mm.instance_count = old + transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(old + i, transforms[i])
		if not colors.is_empty() and i < colors.size() and mm.use_colors:
			mm.set_instance_color(old + i, colors[i])
	# Stored origins: MultiMesh.get_instance_transform() does NOT
	# round-trip in headless Godot 4.4 (reads back (0,0,0)), so the
	# probe verifies placement from these metas instead.
	var stored: PackedVector3Array = mmi.get_meta("densified_origins", PackedVector3Array())
	for t in transforms:
		stored.append((t as Transform3D).origin)
	mmi.set_meta("densified_origins", stored)
	return transforms.size()


## Stage 1 densify (visual pass): grow the battle-built meadow
## MultiMeshes with more instances and add two more fence runs, so
## the meadow reads as dense as the reference. ZERO new draw calls
## (instance_count grows on meshes that already exist; the fence
## stays one merged mesh), so the M4 probe's "S1 adds 0 draws"
## still holds. Guarded by battle meta "stage1_densified" so a
## second apply() adds nothing. Counts land in result as
## "densified_instances".
static func _densify_meadow(battle: Battle, cat: Dictionary, rng: RandomNumberGenerator, theme: Dictionary, result: Dictionary) -> void:
	if bool(battle.get_meta("stage1_densified", false)):
		return
	battle.set_meta("stage1_densified", true)
	var added: int = 0
	var ground: Color = theme.get("ground", Color(0.30, 0.58, 0.26))
	var tuft_base := Color(0.14, 0.40, 0.15)
	# Grass tufts: 180 -> 300. Spiky clusters, tilted, varied greens.
	var tt: Array = []
	var tc: Array = []
	for i in range(120):
		var p: Vector3 = _meadow_spot(rng, battle)
		var s: float = rng.randf_range(0.8, 1.8) if rng.randf() < 0.25 else rng.randf_range(0.8, 1.3)
		var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.22, 0.22)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		tt.append(Transform3D(tilt.scaled(Vector3.ONE * s), p + Vector3(0, 0.27 * s, 0)))
		tc.append(tuft_base.lerp(ground, rng.randf_range(0.0, 0.45)))
	added += _extend_mm(cat.get("tufts"), tt, tc)
	# Wildflowers: 80 -> 140. Blue still leads (the 푸른 reads at a
	# glance), but pink / white / yellow dots keep it cheerful like
	# the reference's flower patches.
	var flower_cols: Array = [
		DesignTokens.FLOWER_BLUE, DesignTokens.FLOWER_BLUE,
		DesignTokens.FLOWER_SKY, DesignTokens.FLOWER_SKY,
		DesignTokens.FLOWER_BLUEBELL, DesignTokens.FLOWER_BLUEBELL,
		DesignTokens.FLOWER_PINK, DesignTokens.FLOWER_PINK,
		DesignTokens.FLOWER_YELLOW, DesignTokens.FLOWER_YELLOW,
		DesignTokens.FLOWER_WHITE,
	]
	var ft: Array = []
	var fc: Array = []
	for i in range(60):
		var p2: Vector3 = _meadow_spot(rng, battle)
		var sc: float = rng.randf_range(0.9, 1.6)
		ft.append(Transform3D(Basis().scaled(Vector3.ONE * sc), p2 + Vector3(0, 0.1 * sc, 0)))
		fc.append(flower_cols[rng.randi_range(0, flower_cols.size() - 1)])
	added += _extend_mm(cat.get("flowers"), ft, fc)
	# Bushes: 16 pairs -> 24 pairs (one big + one satellite each).
	var bt: Array = []
	var bc: Array = []
	for i in range(8):
		var p3: Vector3 = _meadow_spot(rng, battle)
		var s3: float = rng.randf_range(0.8, 1.3)
		var bcol: Color = Color(0.2, 0.42, 0.18).lerp(Color(0.3, 0.5, 0.22), rng.randf())
		bt.append(Transform3D(Basis().scaled(Vector3(s3, s3 * 0.55, s3)), p3 + Vector3(0, 0.33 * s3, 0)))
		bc.append(bcol)
		bt.append(Transform3D(Basis().scaled(Vector3(s3 * 0.55, s3 * 0.4, s3 * 0.55)), p3 + Vector3(0.5 * s3, 0.22 * s3, 0.2 * s3)))
		bc.append(bcol * 0.92)
	added += _extend_mm(cat.get("bushes"), bt, bc)
	# Rocks: 18 -> 26, including two big smooth boulders like the
	# reference's grey boulders along the path.
	var rt: Array = []
	var rc: Array = []
	for i in range(6):
		var p4: Vector3 = _meadow_spot(rng, battle)
		var s4: float = rng.randf_range(0.8, 1.8)
		var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		rt.append(Transform3D(yaw.scaled(Vector3(s4, s4 * 0.6, s4 * rng.randf_range(0.7, 1.0))), p4 + Vector3(0, 0.12 * s4, 0)))
		var g: float = rng.randf_range(0.45, 0.65)
		rc.append(Color(g, g, g))
	for big in [Vector3(2.2, 1.3, 1.8), Vector3(1.9, 1.15, 1.6)]:
		var p5: Vector3 = _meadow_spot(rng, battle, 4.0, 2.5)
		rt.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(big), p5 + Vector3(0, 0.13 * big.y, 0)))
		rc.append(Color(0.55, 0.55, 0.55))
	added += _extend_mm(cat.get("rocks"), rt, rc)
	# Mushrooms: 14 -> 24 (red caps + cream stems, no per-instance
	# colors — the materials carry the colors).
	var cap_t: Array = []
	var stem_t: Array = []
	for i in range(10):
		var p6: Vector3 = _meadow_spot(rng, battle)
		var s6: float = rng.randf_range(0.8, 1.5)
		cap_t.append(Transform3D(Basis().scaled(Vector3(s6, s6 * 0.55, s6)), p6 + Vector3(0, 0.28 * s6, 0)))
		stem_t.append(Transform3D(Basis().scaled(Vector3.ONE * s6), p6 + Vector3(0, 0.14 * s6, 0)))
	added += _extend_mm(cat.get("mush_cap"), cap_t)
	added += _extend_mm(cat.get("mush_stem"), stem_t)
	# Clover patches: 16 -> 24.
	var cl_t: Array = []
	var cl_c: Array = []
	for i in range(8):
		var p7: Vector3 = _meadow_spot(rng, battle)
		var s7: float = rng.randf_range(0.7, 1.4)
		cl_t.append(Transform3D(Basis().scaled(Vector3(s7, s7 * 0.12, s7)), p7 + Vector3(0, 0.03, 0)))
		cl_c.append(DesignTokens.CLOVER.lerp(Color(0.22, 0.55, 0.28), rng.randf()))
	added += _extend_mm(cat.get("clover"), cl_t, cl_c)
	# Terrace-edge dressing: pebbles 42 -> 58, short tufts 36 -> 60.
	var peb_t: Array = []
	var peb_c: Array = []
	for i in range(16):
		var p8: Vector3 = _meadow_spot(rng, battle)
		var s8: float = rng.randf_range(0.7, 1.5)
		var yaw2 := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		peb_t.append(Transform3D(yaw2.scaled(Vector3(s8, s8 * 0.55, s8 * rng.randf_range(0.8, 1.2))), p8 + Vector3(0, 0.10 * s8, 0)))
		var g2: float = rng.randf_range(0.42, 0.62)
		peb_c.append(Color(g2, g2 * 0.98, g2 * 0.95))
	added += _extend_mm(cat.get("edge_pebbles"), peb_t, peb_c)
	var et_t: Array = []
	var et_c: Array = []
	for i in range(24):
		var p9: Vector3 = _meadow_spot(rng, battle)
		var s9: float = rng.randf_range(0.7, 1.2)
		var tilt2 := Basis(Vector3.RIGHT, rng.randf_range(-0.2, 0.2)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		et_t.append(Transform3D(tilt2.scaled(Vector3.ONE * s9), p9 + Vector3(0, 0.21 * s9, 0)))
		et_c.append(tuft_base.lerp(ground, rng.randf_range(0.0, 0.4)))
	added += _extend_mm(cat.get("edge_tufts"), et_t, et_c)
	# Four more big round trees + two more pines on the skirt, like
	# the reference's framing trees. Wider clearance (big canopies).
	var canopy: Color = theme.get("canopy", Color(0.15, 0.42, 0.17))
	var trunk_t: Array = []
	var canopy_t: Array = []
	var canopy_c: Array = []
	for i in range(4):
		var hp: Vector3 = _meadow_spot(rng, battle, 5.0, 3.0)
		var hs: float = rng.randf_range(2.0, 2.6)
		var hgreen: Color = canopy.lerp(Color(0.35, 0.55, 0.2), rng.randf_range(0.0, 0.4))
		trunk_t.append(Transform3D(Basis().scaled(Vector3.ONE * hs), hp + Vector3(0, 0.45 * hs, 0)))
		canopy_t.append(Transform3D(Basis().scaled(Vector3.ONE * hs), hp + Vector3(0, 1.3 * hs, 0)))
		canopy_c.append(hgreen)
		canopy_t.append(Transform3D(Basis().scaled(Vector3.ONE * hs * 0.6), hp + Vector3(0.5 * hs, 1.0 * hs, 0.25 * hs)))
		canopy_c.append(hgreen * 0.9)
		canopy_t.append(Transform3D(Basis().scaled(Vector3.ONE * hs * 0.55), hp + Vector3(-0.45 * hs, 1.05 * hs, -0.3 * hs)))
		canopy_c.append(hgreen * 0.95)
	var pine_t: Array = []
	var pine_c: Array = []
	for i in range(2):
		var pp: Vector3 = _meadow_spot(rng, battle, 5.0, 3.0)
		var ps: float = rng.randf_range(1.4, 2.0)
		var pgreen: Color = canopy.lerp(Color(0.35, 0.55, 0.2), rng.randf_range(0.0, 0.5))
		trunk_t.append(Transform3D(Basis().scaled(Vector3(ps, ps * 1.7, ps)), pp + Vector3(0, 0.45 * ps * 1.7, 0)))
		for layer in range(3):
			var ls: float = [1.1, 0.8, 0.55][layer] * ps
			var ly: float = [1.5, 2.1, 2.6][layer] * ps
			pine_t.append(Transform3D(Basis().scaled(Vector3.ONE * ls), pp + Vector3(0, ly, 0)))
			pine_c.append(pgreen * (0.85 + 0.07 * float(layer)))
	added += _extend_mm(cat.get("trunks"), trunk_t)
	added += _extend_mm(cat.get("canopy"), canopy_t, canopy_c)
	added += _extend_mm(cat.get("pines"), pine_t, pine_c)
	# Two more fence runs (north + south edges, east halves) on the
	# existing merged fence mesh — still 1 draw call.
	if _extend_fence(battle, cat, rng):
		result["fence_extended"] = true
	result["densified_instances"] = added


## Append two fence runs to the existing merged fence mesh (still
## one draw call). Runs sit on the skirt at the slab's north/south
## edges, clear of the merchant stall (north run ends at x=16, the
## stall is at x~17.5, z -11.5). Guarded by node meta so a second
## apply() does not double the runs. Returns true if extended.
static func _extend_fence(battle: Battle, cat: Dictionary, rng: RandomNumberGenerator) -> bool:
	var fence := cat.get("fence") as MeshInstance3D
	if fence == null or fence.mesh == null or not (fence.mesh is ArrayMesh):
		return false
	if bool(fence.get_meta("scenery_fence_extended", false)):
		return false
	var hd: float = float(battle.rows) * Battle.TILE * 0.5 + 1.0
	# Append the new runs by array surgery: the existing fence
	# vertices/normals/colors are read off the mesh, the new boxes
	# are built into a fresh (begun) SurfaceTool, and the two
	# triangle soups are concatenated into one ArrayMesh. (Tried
	# SurfaceTool.create_from first: in Godot 4.4 it leaves the
	# tool un-begun, so every add after it errors with "!begun".)
	var arrays: Array = (fence.mesh as ArrayMesh).surface_get_arrays(0)
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or arrays[Mesh.ARRAY_COLOR] == null:
		return false
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := DesignTokens.FENCE_WOOD
	var runs: Array = [
		[Vector3(10.0, SKIRT_TOP, -hd - 1.6), Vector3(1, 0, 0), 3], # north edge, east half
		[Vector3(12.0, SKIRT_TOP, hd + 1.6), Vector3(1, 0, 0), 4], # south edge, east half
	]
	for run in runs:
		var start: Vector3 = run[0]
		var dir: Vector3 = run[1]
		var count: int = run[2]
		for i in range(count):
			var base: Vector3 = start + dir * float(i) * 2.0
			var v: float = rng.randf_range(0.92, 1.06)
			var col := Color(clampf(wood.r * v, 0.0, 1.0), clampf(wood.g * v, 0.0, 1.0), clampf(wood.b * v, 0.0, 1.0))
			for end in [0.0, 2.0]:
				var pc: Vector3 = base + dir * end + Vector3(0, 0.38, 0)
				battle._st_box(st, pc, Vector3(0.12, 0.76, 0.12), col * 0.85)
			for rh in [0.30, 0.58]:
				var rc: Vector3 = base + dir * 1.0 + Vector3(0, rh, 0)
				var sz := Vector3(2.0, 0.09, 0.06) if dir.x != 0.0 else Vector3(0.06, 0.09, 2.0)
				battle._st_box(st, rc, sz, col)
	var runs_mesh: ArrayMesh = st.commit()
	if runs_mesh == null or runs_mesh.get_surface_count() == 0:
		return false
	var runs_arrays: Array = runs_mesh.surface_get_arrays(0)
	if runs_arrays.is_empty() or runs_arrays[Mesh.ARRAY_VERTEX] == null:
		return false
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	# SurfaceTool.commit() auto-generates a tangent array (4 floats
	# per vertex); it must grow with the rest or the rebuild fails
	# validation ("array.size() != p_vertex_array_len * 4").
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	verts.append_array(runs_arrays[Mesh.ARRAY_VERTEX])
	normals.append_array(runs_arrays[Mesh.ARRAY_NORMAL])
	colors.append_array(runs_arrays[Mesh.ARRAY_COLOR])
	if tangents != null and runs_arrays[Mesh.ARRAY_TANGENT] != null:
		tangents.append_array(runs_arrays[Mesh.ARRAY_TANGENT])
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TANGENT] = tangents
	var nm := ArrayMesh.new()
	nm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	fence.mesh = nm
	# Only mark extended AFTER a successful commit, so a failed
	# attempt does not poison a later re-apply.
	fence.set_meta("scenery_fence_extended", true)
	return true


# ------------------------------------------------------------------ props
## One MultiMesh under `parent`. Returns 1 (one draw call).
static func _add_mm(parent: Node3D, mesh: Mesh, mat: Material, transforms: Array, colors: Array = []) -> int:
	if transforms.is_empty():
		return 0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	if not colors.is_empty():
		mm.use_colors = true
	mm.instance_count = transforms.size()
	var origins := PackedVector3Array()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		origins.append((transforms[i] as Transform3D).origin)
		if not colors.is_empty() and i < colors.size():
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# NOTE (Godot 4.4 headless): MultiMesh.get_instance_transform()
	# does NOT round-trip here — it reads back (0,0,0) for every
	# instance even immediately after set_instance_transform()
	# (verified with a minimal repro; Battle's identical
	# _add_multimesh pattern still renders correctly in-game, so
	# the write works and only the read-back is unreliable). The
	# probe therefore verifies placement from these stored origins.
	mmi.set_meta("prop_origins", origins)
	parent.add_child(mmi)
	return 1


static func _vc_mat(metallic: float, roughness: float) -> StandardMaterial3D:
	return DesignTokens.vc_mat(metallic, roughness)


## Skirt spot: outside the field slab, inside the skirt, clear of
## the pond (and of the well, which sits SW of the pond). Returns
## y = SKIRT_TOP; callers add their own half-height.
static func _skirt_spot(rng: RandomNumberGenerator, battle: Battle) -> Vector3:
	var half_x: float = float(battle.cols) * Battle.TILE * 0.5 + 1.0
	var half_z: float = float(battle.rows) * Battle.TILE * 0.5 + 1.0
	for tries in range(40):
		var p := Vector3(rng.randf_range(-36.0, 36.0), 0.0, rng.randf_range(-28.0, 28.0))
		if absf(p.x) < half_x + 0.8 and absf(p.z) < half_z + 0.8:
			continue # on the slab — never decorate the field itself
		# M5: keep the pond AND both NPC plazas clear, using the
		# battle's real grid-relative spots (the old hardcoded
		# (-16.5,-7) was the Stage-1 pond and missed the well and
		# the merchant stall entirely on later stages).
		var pond_x: float = -(half_x + 2.5)
		var pond_z: float = -half_z * 0.6
		if Vector2(p.x, p.z).distance_to(Vector2(pond_x, pond_z)) < 4.0:
			continue # keep the pond clear
		var well_pos: Vector3 = battle.get("_well_pos")
		if Vector2(p.x, p.z).distance_to(Vector2(well_pos.x, well_pos.z)) < 4.0:
			continue # keep the well plaza clear
		var merch_spot: Vector3 = battle.get("_merchant_spot")
		if Vector2(p.x, p.z).distance_to(Vector2(merch_spot.x, merch_spot.z)) < 4.0:
			continue # keep the merchant stall clear
		return Vector3(p.x, SKIRT_TOP, p.z)
	return Vector3(34.0, SKIRT_TOP, 26.0)


static func _build_props(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	match str(theme.get("prop_set", "meadow")):
		"valley":
			return _props_valley(battle, container, rng, theme)
		"ruins":
			return _props_ruins(battle, container, rng, theme)
		"swamp":
			return _props_swamp(battle, container, rng, theme)
		"desert":
			return _props_desert(battle, container, rng, theme)
		"canyon":
			return _props_canyon(battle, container, rng, theme)
		"battlefield":
			return _props_battlefield(battle, container, rng, theme)
		"snow":
			return _props_snow(battle, container, rng, theme)
		"burning":
			return _props_burning(battle, container, rng, theme)
		"abyss":
			return _props_abyss(battle, container, rng, theme)
	return {"instances": 0, "draws": 0}


# -- S2 바람의 계곡: tall wind-bent grass, valley boulders, pale flowers.
static func _props_valley(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var tuft := CylinderMesh.new()
	tuft.top_radius = 0.0
	tuft.bottom_radius = 0.16
	tuft.height = 0.55
	tuft.radial_segments = 8
	var tt: Array = []
	var tc: Array = []
	for i in range(180):
		var p: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(1.2, 2.0)
		var tilt := Basis(Vector3.RIGHT, rng.randf_range(0.15, 0.35)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		tt.append(Transform3D(tilt.scaled(Vector3.ONE * s), p + Vector3(0, 0.27 * s, 0)))
		tc.append(Color(0.45, 0.62, 0.30).lerp(Color(0.65, 0.70, 0.40), rng.randf()))
		count += 1
	draws += _add_mm(container, tuft, _vc_mat(0.0, 0.9), tt, tc)
	var rock := SphereMesh.new()
	rock.radius = 0.3
	rock.height = 0.6
	var rt: Array = []
	var rc: Array = []
	for i in range(18):
		var p2: Vector3 = _skirt_spot(rng, battle)
		var s2: float = rng.randf_range(1.2, 2.6)
		rt.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s2, s2 * 0.6, s2 * rng.randf_range(0.7, 1.0))), p2 + Vector3(0, 0.12 * s2, 0)))
		var g: float = rng.randf_range(0.5, 0.68)
		rc.append(Color(g, g, g * 0.95))
		count += 1
	draws += _add_mm(container, rock, _vc_mat(0.0, 0.95), rt, rc)
	var flower := SphereMesh.new()
	flower.radius = 0.1
	flower.height = 0.2
	var ft: Array = []
	var fc: Array = []
	var cols: Array = [Color(1, 1, 1), Color(1, 0.85, 0.3), Color(0.75, 0.85, 1.0)]
	for i in range(60):
		var p3: Vector3 = _skirt_spot(rng, battle)
		var s3: float = rng.randf_range(0.9, 1.5)
		ft.append(Transform3D(Basis().scaled(Vector3.ONE * s3), p3 + Vector3(0, 0.1 * s3, 0)))
		fc.append(cols[rng.randi_range(0, cols.size() - 1)])
		count += 1
	draws += _add_mm(container, flower, _vc_mat(0.0, 0.6), ft, fc)
	return {"instances": count, "draws": draws}


# -- S3 이끼 고대 유적: broken stone pillars + lintels (merged, 1
# draw) with hanging vines, and moss clumps at their feet.
static func _props_ruins(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stone := Color(0.55, 0.54, 0.48)
	var moss := Color(0.25, 0.45, 0.22)
	var vine := Color(0.20, 0.42, 0.18)
	for i in range(7):
		var p: Vector3 = _skirt_spot(rng, battle)
		var h: float = rng.randf_range(1.6, 2.8)
		var tilt: float = rng.randf_range(-0.06, 0.06)
		# Pillar (slightly tilted, broken top reads via uneven height).
		battle._st_box(st, p + Vector3(0, h * 0.5, 0), Vector3(0.8, h, 0.8), stone * rng.randf_range(0.9, 1.05))
		# Moss cap on top + a moss stripe down one face.
		battle._st_box(st, p + Vector3(0, h + 0.06, 0), Vector3(0.86, 0.12, 0.86), moss)
		battle._st_box(st, p + Vector3(0.42, h * 0.55, 0), Vector3(0.06, h * 0.7, 0.5), moss * 0.9)
		# Hanging vine: thin green strand beside the pillar.
		battle._st_box(st, p + Vector3(0.55, h * 0.45, 0.2), Vector3(0.08, h * 0.75, 0.08), vine)
		count += 4
	# Two fallen lintels lying on the ground between pillars.
	for i in range(2):
		var p2: Vector3 = _skirt_spot(rng, battle)
		battle._st_box(st, p2 + Vector3(0, 0.25, 0), Vector3(2.4, 0.5, 0.9), stone * 0.95)
		count += 1
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.0
	mat.roughness = 0.95
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	container.add_child(mi)
	draws += 1
	var clump := SphereMesh.new()
	clump.radius = 0.5
	clump.height = 1.0
	var ct: Array = []
	var cc: Array = []
	for i in range(20):
		var p3: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(0.7, 1.4)
		ct.append(Transform3D(Basis().scaled(Vector3(s, s * 0.14, s)), p3 + Vector3(0, 0.04, 0)))
		cc.append(Color(0.20, 0.42, 0.20).lerp(Color(0.30, 0.50, 0.25), rng.randf()))
		count += 1
	draws += _add_mm(container, clump, _vc_mat(0.0, 0.95), ct, cc)
	return {"instances": count, "draws": draws}


# -- S4 안개 낀 늪지대: drifting mist blobs, dead trees, murky pools.
static func _props_swamp(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var mist := SphereMesh.new()
	mist.radius = 1.0
	mist.height = 2.0
	var mist_mat := StandardMaterial3D.new()
	mist_mat.albedo_color = Color(0.75, 0.80, 0.72, 0.32)
	mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mt: Array = []
	for i in range(10):
		var p: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(2.0, 3.5)
		mt.append(Transform3D(Basis().scaled(Vector3(s, s * 0.45, s * 0.8)), p + Vector3(0, 0.5, 0)))
		count += 1
	draws += _add_mm(container, mist, mist_mat, mt)
	# Dead trees: tall bare trunks, tilted, no canopy.
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.08
	trunk.bottom_radius = 0.20
	trunk.height = 2.2
	trunk.radial_segments = 8
	var tt: Array = []
	var tc: Array = []
	for i in range(12):
		var p2: Vector3 = _skirt_spot(rng, battle)
		var s2: float = rng.randf_range(0.9, 1.5)
		var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.12, 0.12)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		tt.append(Transform3D(tilt.scaled(Vector3.ONE * s2), p2 + Vector3(0, 1.1 * s2, 0)))
		var g: float = rng.randf_range(0.30, 0.42)
		tc.append(Color(g, g * 0.95, g * 0.85))
		count += 1
	draws += _add_mm(container, trunk, _vc_mat(0.0, 0.95), tt, tc)
	# Murky pools: flat dark-green discs on the skirt.
	var pool := CylinderMesh.new()
	pool.top_radius = 1.0
	pool.bottom_radius = 1.0
	pool.height = 0.06
	pool.radial_segments = 20
	var pt: Array = []
	var pc: Array = []
	for i in range(8):
		var p3: Vector3 = _skirt_spot(rng, battle)
		var s3: float = rng.randf_range(1.2, 2.2)
		pt.append(Transform3D(Basis().scaled(Vector3(s3, 1.0, s3 * 0.75)), p3 + Vector3(0, 0.02, 0)))
		pc.append(Color(0.22, 0.34, 0.24).lerp(Color(0.30, 0.42, 0.28), rng.randf()))
		count += 1
	draws += _add_mm(container, pool, _vc_mat(0.1, 0.3), pt, pc)
	return {"instances": count, "draws": draws}


# -- S5 황금빛 사막: palms around the oasis, dunes, cacti.
static func _props_desert(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.12
	trunk.bottom_radius = 0.20
	trunk.height = 1.8
	trunk.radial_segments = 8
	var frond := SphereMesh.new()
	frond.radius = 0.5
	frond.height = 1.0
	var tt: Array = []
	var tc: Array = []
	var ft: Array = []
	var fc: Array = []
	for i in range(8):
		var p: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(1.0, 1.5)
		var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.10, 0.10)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		tt.append(Transform3D(tilt.scaled(Vector3.ONE * s), p + Vector3(0, 0.9 * s, 0)))
		tc.append(Color(0.48, 0.34, 0.18).lerp(Color(0.55, 0.40, 0.22), rng.randf()))
		var top: Vector3 = p + Vector3(0, 1.85 * s, 0)
		for k in range(5):
			var a: float = TAU * float(k) / 5.0 + rng.randf_range(-0.2, 0.2)
			var dir := Vector3(cos(a), 0, sin(a))
			var fpos: Vector3 = top + dir * 0.75 * s + Vector3(0, -0.15 * s, 0)
			var fbasis := Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, 0.5)
			ft.append(Transform3D(fbasis.scaled(Vector3(1.7 * s, 0.22 * s, 0.7 * s)), fpos))
			fc.append(Color(0.25, 0.50, 0.18).lerp(Color(0.35, 0.58, 0.22), rng.randf()))
			count += 1
		count += 1
	draws += _add_mm(container, trunk, _vc_mat(0.0, 0.9), tt, tc)
	draws += _add_mm(container, frond, _vc_mat(0.0, 0.9), ft, fc)
	var dune := SphereMesh.new()
	dune.radius = 1.0
	dune.height = 2.0
	var dt: Array = []
	var dc: Array = []
	for i in range(10):
		var p2: Vector3 = _skirt_spot(rng, battle)
		var s2: float = rng.randf_range(1.8, 3.2)
		dt.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s2, s2 * 0.28, s2 * 0.7)), p2 + Vector3(0, 0.02, 0)))
		dc.append(Color(0.88, 0.74, 0.46).lerp(Color(0.95, 0.83, 0.58), rng.randf()))
		count += 1
	draws += _add_mm(container, dune, _vc_mat(0.0, 0.95), dt, dc)
	var cactus := CylinderMesh.new()
	cactus.top_radius = 0.14
	cactus.bottom_radius = 0.16
	cactus.height = 1.0
	cactus.radial_segments = 8
	var ct2: Array = []
	var cc2: Array = []
	for i in range(12):
		var p3: Vector3 = _skirt_spot(rng, battle)
		var s3: float = rng.randf_range(0.8, 1.4)
		ct2.append(Transform3D(Basis().scaled(Vector3.ONE * s3), p3 + Vector3(0, 0.5 * s3, 0)))
		cc2.append(Color(0.22, 0.48, 0.22).lerp(Color(0.30, 0.55, 0.26), rng.randf()))
		count += 1
	draws += _add_mm(container, cactus, _vc_mat(0.0, 0.9), ct2, cc2)
	return {"instances": count, "draws": draws}


# -- S6 메마른 협곡: big ochre boulders, dry bushes, cliff slabs.
static func _props_canyon(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var rock := SphereMesh.new()
	rock.radius = 0.3
	rock.height = 0.6
	var rt: Array = []
	var rc: Array = []
	for i in range(20):
		var p: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(1.6, 3.4)
		rt.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * 0.55, s * rng.randf_range(0.7, 1.0))), p + Vector3(0, 0.12 * s, 0)))
		rc.append(Color(0.62, 0.45, 0.28).lerp(Color(0.72, 0.54, 0.34), rng.randf()))
		count += 1
	draws += _add_mm(container, rock, _vc_mat(0.0, 0.95), rt, rc)
	var bush := CylinderMesh.new()
	bush.top_radius = 0.0
	bush.bottom_radius = 0.30
	bush.height = 0.6
	bush.radial_segments = 8
	var bt: Array = []
	var bc: Array = []
	for i in range(28):
		var p2: Vector3 = _skirt_spot(rng, battle)
		var s2: float = rng.randf_range(0.8, 1.6)
		bt.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * s2), p2 + Vector3(0, 0.3 * s2, 0)))
		bc.append(Color(0.45, 0.32, 0.16).lerp(Color(0.55, 0.40, 0.20), rng.randf()))
		count += 1
	draws += _add_mm(container, bush, _vc_mat(0.0, 0.95), bt, bc)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var slab_col := Color(0.58, 0.40, 0.26)
	for i in range(6):
		var p3: Vector3 = _skirt_spot(rng, battle)
		var w: float = rng.randf_range(2.0, 3.5)
		var h: float = rng.randf_range(1.2, 2.4)
		battle._st_box(st, p3 + Vector3(0, h * 0.5, 0), Vector3(w, h, 0.7), slab_col * rng.randf_range(0.9, 1.05))
		count += 1
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.0
	mat.roughness = 0.95
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	container.add_child(mi)
	draws += 1
	return {"instances": count, "draws": draws}


# -- S7 잿빛 전장: broken barricades + spears (merged, 1 draw),
# ash mounds, scorched craters.
static func _props_battlefield(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := Color(0.28, 0.24, 0.20)
	var iron := Color(0.35, 0.35, 0.38)
	for i in range(6):
		var p: Vector3 = _skirt_spot(rng, battle)
		var yaw: float = rng.randf_range(0.0, TAU)
		var rot := Basis(Vector3.UP, yaw)
		# Two crossed planks + a fallen post per barricade.
		battle._st_box(st, p + Vector3(0, 0.35, 0), Vector3(1.8, 0.16, 0.16), wood)
		battle._st_box(st, p + Vector3(0, 0.65, 0), Vector3(1.8, 0.16, 0.16), wood * 0.9)
		var post_c: Vector3 = p + rot * Vector3(-0.8, 0.45, 0)
		battle._st_box(st, post_c, Vector3(0.16, 0.9, 0.16), wood * 0.85)
		# A broken spear leaning on it: thin shaft + iron tip.
		var tip: Vector3 = p + rot * Vector3(0.5, 0.0, 0.3)
		battle._st_box(st, tip + Vector3(0, 0.6, 0), Vector3(0.07, 1.2, 0.07), wood * 1.1)
		battle._st_box(st, tip + Vector3(0, 1.25, 0), Vector3(0.12, 0.25, 0.04), iron)
		count += 5
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.0
	mat.roughness = 0.95
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	container.add_child(mi)
	draws += 1
	var ash := SphereMesh.new()
	ash.radius = 1.0
	ash.height = 2.0
	var at: Array = []
	var ac: Array = []
	for i in range(16):
		var p2: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(1.0, 2.2)
		at.append(Transform3D(Basis().scaled(Vector3(s, s * 0.22, s * 0.8)), p2 + Vector3(0, 0.02, 0)))
		ac.append(Color(0.42, 0.42, 0.40).lerp(Color(0.55, 0.55, 0.52), rng.randf()))
		count += 1
	draws += _add_mm(container, ash, _vc_mat(0.0, 1.0), at, ac)
	var crater := CylinderMesh.new()
	crater.top_radius = 1.0
	crater.bottom_radius = 1.0
	crater.height = 0.05
	crater.radial_segments = 20
	var crt: Array = []
	var crc: Array = []
	for i in range(10):
		var p3: Vector3 = _skirt_spot(rng, battle)
		var s3: float = rng.randf_range(0.9, 1.8)
		crt.append(Transform3D(Basis().scaled(Vector3(s3, 1.0, s3)), p3 + Vector3(0, 0.01, 0)))
		crc.append(Color(0.14, 0.13, 0.13).lerp(Color(0.20, 0.19, 0.18), rng.randf()))
		count += 1
	draws += _add_mm(container, crater, _vc_mat(0.0, 1.0), crt, crc)
	return {"instances": count, "draws": draws}


# -- S8 얼어붙은 설원: ice rocks, snowdrifts, frozen shrubs.
# (Snowy pines are the retinted Stage 1 pine line.)
static func _props_snow(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var ice := SphereMesh.new()
	ice.radius = 0.3
	ice.height = 0.6
	var it: Array = []
	var ic: Array = []
	for i in range(18):
		var p: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(1.0, 2.4)
		it.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * 0.6, s * rng.randf_range(0.7, 1.0))), p + Vector3(0, 0.12 * s, 0)))
		ic.append(Color(0.78, 0.85, 0.94).lerp(Color(0.88, 0.92, 0.98), rng.randf()))
		count += 1
	draws += _add_mm(container, ice, _vc_mat(0.1, 0.25), it, ic)
	var drift := SphereMesh.new()
	drift.radius = 1.0
	drift.height = 2.0
	var dt: Array = []
	var dc: Array = []
	for i in range(12):
		var p2: Vector3 = _skirt_spot(rng, battle)
		var s2: float = rng.randf_range(1.5, 3.0)
		dt.append(Transform3D(Basis().scaled(Vector3(s2, s2 * 0.25, s2 * 0.75)), p2 + Vector3(0, 0.02, 0)))
		dc.append(Color(0.92, 0.94, 0.98).lerp(Color(1.0, 1.0, 1.0), rng.randf()))
		count += 1
	draws += _add_mm(container, drift, _vc_mat(0.0, 0.9), dt, dc)
	var shrub := CylinderMesh.new()
	shrub.top_radius = 0.0
	shrub.bottom_radius = 0.30
	shrub.height = 0.7
	shrub.radial_segments = 8
	var sht: Array = []
	var shc: Array = []
	for i in range(20):
		var p3: Vector3 = _skirt_spot(rng, battle)
		var s3: float = rng.randf_range(0.8, 1.5)
		sht.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * s3), p3 + Vector3(0, 0.35 * s3, 0)))
		shc.append(Color(0.55, 0.68, 0.78).lerp(Color(0.70, 0.80, 0.88), rng.randf()))
		count += 1
	draws += _add_mm(container, shrub, _vc_mat(0.0, 0.9), sht, shc)
	return {"instances": count, "draws": draws}


# -- S9 불타는 마을: burnt house ruins (merged, 1 draw), drifting
# embers, rubble. (Charred trunks + torches are the retinted S1 ones.)
static func _props_burning(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var charred := Color(0.14, 0.11, 0.09)
	var ember_wall := Color(0.45, 0.18, 0.08)
	for i in range(4):
		var p: Vector3 = _skirt_spot(rng, battle)
		# Two standing wall stubs + a collapsed roof beam.
		battle._st_box(st, p + Vector3(-0.9, 0.7, 0), Vector3(0.35, 1.4, 2.2), charred * rng.randf_range(0.9, 1.1))
		battle._st_box(st, p + Vector3(0.9, 0.55, 0), Vector3(0.35, 1.1, 2.2), charred * rng.randf_range(0.9, 1.1))
		battle._st_box(st, p + Vector3(0, 1.15, 0.6), Vector3(2.2, 0.18, 0.35), ember_wall)
		# A still-glowing ember patch on the floor inside.
		battle._st_box(st, p + Vector3(0, 0.06, 0), Vector3(1.2, 0.08, 1.2), ember_wall * 0.8)
		count += 4
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.0
	mat.roughness = 0.95
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	container.add_child(mi)
	draws += 1
	var ember := SphereMesh.new()
	ember.radius = 0.07
	ember.height = 0.14
	var ember_mat := StandardMaterial3D.new()
	ember_mat.albedo_color = Color(1.0, 0.45, 0.10)
	ember_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var et: Array = []
	for i in range(32):
		var p2: Vector3 = _skirt_spot(rng, battle)
		et.append(Transform3D(Basis(), p2 + Vector3(0, rng.randf_range(0.3, 1.6), 0)))
		count += 1
	draws += _add_mm(container, ember, ember_mat, et)
	var rubble := SphereMesh.new()
	rubble.radius = 0.3
	rubble.height = 0.6
	var rt: Array = []
	var rc: Array = []
	for i in range(16):
		var p3: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(0.8, 1.8)
		rt.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * 0.5, s * 0.8)), p3 + Vector3(0, 0.1 * s, 0)))
		var g: float = rng.randf_range(0.16, 0.28)
		rc.append(Color(g, g * 0.9, g * 0.85))
		count += 1
	draws += _add_mm(container, rubble, _vc_mat(0.0, 0.95), rt, rc)
	return {"instances": count, "draws": draws}


# -- S10 군주의 심연: dark spires, glowing violet cracks in the
# ground (merged emissive ribbon, 1 draw), floating void crystals.
static func _props_abyss(battle: Battle, container: Node3D, rng: RandomNumberGenerator, theme: Dictionary) -> Dictionary:
	var draws: int = 0
	var count: int = 0
	var spire := CylinderMesh.new()
	spire.top_radius = 0.0
	spire.bottom_radius = 0.45
	spire.height = 3.0
	spire.radial_segments = 6
	var st2: Array = []
	var sc: Array = []
	for i in range(10):
		var p: Vector3 = _skirt_spot(rng, battle)
		var s: float = rng.randf_range(1.0, 1.9)
		var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.08, 0.08)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		st2.append(Transform3D(tilt.scaled(Vector3(s, s, s)), p + Vector3(0, 1.5 * s, 0)))
		sc.append(Color(0.10, 0.08, 0.16).lerp(Color(0.18, 0.12, 0.30), rng.randf()))
		count += 1
	draws += _add_mm(container, spire, _vc_mat(0.0, 0.7), st2, sc)
	# Glowing cracks: zigzag flat ribbons on the skirt ground.
	var cst := SurfaceTool.new()
	cst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var crack_col := Color(0.65, 0.35, 1.0)
	for i in range(4):
		var start: Vector3 = _skirt_spot(rng, battle)
		var pts: Array[Vector3] = [start]
		var dir: float = rng.randf_range(0.0, TAU)
		for k in range(4):
			dir += rng.randf_range(-0.7, 0.7)
			var prev: Vector3 = pts[pts.size() - 1]
			var np: Vector3 = prev + Vector3(cos(dir) * rng.randf_range(1.2, 2.0), 0, sin(dir) * rng.randf_range(1.2, 2.0))
			# A crack must never wander onto the field slab: push
			# any step that lands inside back out over the edge.
			var hx: float = float(battle.cols) * Battle.TILE * 0.5 + 1.8
			var hz: float = float(battle.rows) * Battle.TILE * 0.5 + 1.8
			if absf(np.x) < hx and absf(np.z) < hz:
				np.x = hx * (1.0 if np.x >= 0.0 else -1.0)
			pts.append(np)
		for k in range(pts.size() - 1):
			var a: Vector3 = pts[k]
			var b: Vector3 = pts[k + 1]
			var d: Vector3 = (b - a).normalized()
			var n := Vector3(-d.z, 0, d.x) * 0.14
			var y: float = SKIRT_TOP + 0.03
			for tri in [
				[Vector3(a.x - n.x, y, a.z - n.z), Vector3(a.x + n.x, y, a.z + n.z), Vector3(b.x + n.x, y, b.z + n.z)],
				[Vector3(a.x - n.x, y, a.z - n.z), Vector3(b.x + n.x, y, b.z + n.z), Vector3(b.x - n.x, y, b.z - n.z)],
			]:
				for vtx in tri:
					cst.set_normal(Vector3.UP)
					cst.set_color(crack_col)
					cst.add_vertex(vtx)
		count += 1
	var crack_mat := StandardMaterial3D.new()
	crack_mat.vertex_color_use_as_albedo = true
	crack_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	crack_mat.emission_enabled = true
	crack_mat.emission = Color(0.65, 0.35, 1.0)
	crack_mat.emission_energy_multiplier = 1.8
	crack_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var cmi := MeshInstance3D.new()
	cmi.mesh = cst.commit()
	cmi.material_override = crack_mat
	cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	container.add_child(cmi)
	draws += 1
	var crystal := SphereMesh.new()
	crystal.radius = 0.16
	crystal.height = 0.32
	var cry_mat := StandardMaterial3D.new()
	cry_mat.albedo_color = Color(0.78, 0.57, 1.0)
	cry_mat.emission_enabled = true
	cry_mat.emission = Color(0.78, 0.57, 1.0)
	cry_mat.emission_energy_multiplier = 1.6
	var crt: Array = []
	for i in range(16):
		var p2: Vector3 = _skirt_spot(rng, battle)
		crt.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), p2 + Vector3(0, rng.randf_range(0.8, 2.2), 0)))
		count += 1
	draws += _add_mm(container, crystal, cry_mat, crt)
	return {"instances": count, "draws": draws}
