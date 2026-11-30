class_name Stage1Sprites
extends RefCounted
## Stage 1 sprite props from the user-supplied RGBA renders
## (assets/art/stage1/*.png, 2026-11-26).
##
## WHAT IT BUILDS
##   140 textured quads in 5 MultiMeshes (tree 14 / mushroom 18 /
##   flowers 38 / grass 56 / rock 14) + 3 flat river-tile quads in
##   1 MultiMesh at the stream's north end = 6 draw calls total.
##   Skirt props live on the skirt ring only, clear of the path/pads/
##   pond/well/merchant/stream, like the StageScenery densify step.
##   FIX ROUND 2026-11-26: +54 instances for interior density — rim
##   band (slab edge, y=0.02) + small corner tufts on pad corners
##   beside the path (0.6 scale, never on a pad center / path).
##   Same 5 MultiMeshes, so still 6 draws total.
##
## DRAW-CALL TRADEOFF (why MultiMesh quads, not Sprite3D nodes)
##   76 Sprite3D nodes would cost 76 draw calls against the <200
##   budget (Stage 1 busy was 164-185 before this change). One
##   MultiMesh per texture costs 1 draw per texture = 6 draws total,
##   so the MultiMesh-quad approach wins outright. The quads are
##   NOT true billboards: they are vertical quads pre-yawed to face
##   the camera (yaw PI/4, see below). That is exact, not an
##   approximation, because Battle's camera never orbits: it sits
##   at a fixed offset direction (1, 1.25, 1) from its target and
##   only pans/zooms (_update_camera in battle.gd). A vertical quad
##   whose +Z normal is (0.707, 0, 0.707) faces that camera dead-on
##   from every pan/zoom. The cost: if the camera ever gained orbit
##   controls, the sprites would go edge-on — they are flat cards,
##   and they read as such from any other angle. The fixed
##   isometric camera makes that a non-issue for this game.
##
## ALPHA (no black boxes)
##   The PNGs have real alpha (opaque fraction only 5-23% of the
##   frame; the rest is transparent margin, cropped off at asset
##   prep — see the crop note below). Every material uses
##   TRANSPARENCY_ALPHA_SCISSOR with threshold 0.5: fully
##   transparent texels are discarded, semi-transparent edge texels
##   either pass or fail cleanly, so there is no black halo and no
##   sorting artifact against the ground. Alpha blend was rejected:
##   overlapping transparent quads would sort against each other
##   and against the water, and the renders have hard cutout edges
##   that scissor reproduces exactly.
##
## SHADING (unshaded, on purpose)
##   The supplied images are renders with lighting/shadow already
##   baked in. A shaded material would light them a second time
##   (double shading: dark sides go near-black under the scene sun).
##   Unshaded preserves the baked look; the scene fog still applies
##   (default), so distant sprites haze like the rest of the meadow.
##
## ASSET PREP (cropping)
##   The source PNGs are 677x369 frames whose content occupies only
##   the central ~1/3 (measured alpha bboxes). The files in
##   assets/art/stage1/ are cropped to the alpha bbox + 8 px pad, so
##   the quad aspect matches the visible content and the sizes below
##   are meaningful (tree 247x281, mushroom 189x200, flowers
##   188x138, grass 250x258, rock 235x224, river 440x272). Aspect
##   ratios are read from the loaded textures at runtime, not
##   hardcoded, so a re-export only needs the same crop rule.
##
## RIVER (best-effort overlay, existing water untouched)
##   StreamWater is built in battle.gd via SurfaceTool with vertex
##   colors only — it has NO UVs, so a texture cannot be pasted
##   onto it without rebuilding the carved channel mesh (rejected:
##   too risky for a cosmetic gain). Instead, 3 flat river-tile
##   quads (the river.png slab, alpha-scissored to its diamond)
##   are laid at y=-0.22 over the stream's north half, just south
##   of the pond (the stream's north end IS the pond outflow),
##   yaw-aligned to the local stream direction. They sit just above
##   the water edges (-0.30) and just above skirt level (-0.26), so
##   they read as the river's source pools without z-fighting. The existing
##   StreamWater / StreamFoam / sparkles keep working underneath;
##   if a quad ever looks wrong it can be removed without touching
##   the stream. Known seams: the tile's grass green differs
##   slightly from the skirt grass, and the tile's blue channel runs
##   ~22 deg off the quad's long axis, so the channel meets the
##   carved water at a slight angle.
##
## IDEMPOTENCY
##   Guarded by battle meta "stage1_sprites_applied": a second
##   apply() on the same battle adds nothing. NOTE: StageScenery
##   frees the StageThemeProps container on re-apply, which would
##   orphan the flag (sprites gone, flag still set) — so
##   StageScenery.apply() clears the flag whenever it frees the old
##   container, and a re-apply rebuilds the sprites identically
##   (deterministic seed 20261126).

const SEED: int = 20261126
const SKIRT_TOP: float = -0.26
const CAM_YAW: float = PI * 0.25 # quad +Z -> (0.707, 0, 0.707), faces the fixed camera
const RIVER_Y: float = -0.22
const RIVER_W: float = 4.4

const TARGET_TREE: int = 14
const TARGET_MUSHROOM: int = 12
const TARGET_FLOWERS: int = 16
const TARGET_GRASS: int = 24
const TARGET_ROCK: int = 10
const RIVER_QUADS: int = 3
const FIELD_TOP: float = 0.02 # slab top (ground patches sit at 0.015)
# FIX ROUND 2026-11-26 interior density (same MultiMeshes, 0 draws):
# rim band on the slab edge + corner tufts on pads beside the path.
const RIM_MUSHROOM: int = 6
const RIM_FLOWERS: int = 8
const RIM_GRASS: int = 12
const RIM_ROCK: int = 4
const TUFT_GRASS: int = 20
const TUFT_FLOWERS: int = 14


## Build the Stage 1 sprites under `container`. Returns a result
## dict: {applied, sprites, draws, counts, river_quads, missing}.
## `rng` is accepted for signature symmetry with StageScenery and
## is left untouched — placement uses its own RNG seeded SEED so a
## re-apply (which re-seeds the shared rng differently) rebuilds
## the identical layout.
static func apply(battle: Battle, container: Node3D, _rng: RandomNumberGenerator) -> Dictionary:
	var result: Dictionary = {
		"applied": false, "sprites": 0, "draws": 0,
		"counts": {}, "river_quads": 0, "missing": [],
	}
	if battle == null or container == null:
		return result
	# Stage 1 prototype (2026-11-27): sprites off means the painted
	# image carries the dressing alone — no doubled trees / flowers /
	# rocks against the painted ones. Normal game (mode 0) unaffected.
	if battle.prototype_mode != Battle.PROTO_OFF and not battle.prototype_sprites:
		return result
	if bool(battle.get_meta("stage1_sprites_applied", false)):
		return result
	battle.set_meta("stage1_sprites_applied", true)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED

	var tree_origins: Array = _tree_origins(rng, battle)
	var mush_origins: Array = _mushroom_origins(rng, battle, tree_origins)

	# Placement sources per texture. Each entry is [origin, size_scale]:
	# skirt origins scale 1.0, rim origins 0.8, corner tufts 0.6.
	# One MultiMesh per texture still (1 draw each) — the extra
	# instances cost 0 draw calls.
	var by_key: Dictionary = {
		"tree": [], "mushroom": [], "flowers": [], "grass": [], "rock": [],
	}
	_append_entries(by_key["tree"], tree_origins, 1.0)
	_append_entries(by_key["mushroom"], mush_origins, 1.0)
	_append_entries(by_key["flowers"], _near_edge_origins(rng, battle, TARGET_FLOWERS), 1.0)
	_append_entries(by_key["grass"], _near_edge_origins(rng, battle, TARGET_GRASS), 1.0)
	_append_entries(by_key["rock"], _rock_origins(rng, battle), 1.0)
	# FIX ROUND 2026-11-26: field interior density — the field read
	# empty because props were skirt-only. Rim band (slab edge) +
	# corner tufts (pad corners beside the path) fill the interior
	# like the reference, without covering any pad center / path.
	var rim: Dictionary = _rim_origins(rng, battle)
	_append_entries(by_key["mushroom"], rim["mushroom"], 0.8)
	_append_entries(by_key["flowers"], rim["flowers"], 0.8)
	_append_entries(by_key["grass"], rim["grass"], 0.8)
	_append_entries(by_key["rock"], rim["rock"], 0.8)
	var tufts: Dictionary = _corner_tuft_origins(rng, battle)
	_append_entries(by_key["grass"], tufts["grass"], 0.6)
	_append_entries(by_key["flowers"], tufts["flowers"], 0.6)

	var specs: Array = [
		{"file": "tree.png", "key": "tree", "mode": "height", "base": 2.2},
		{"file": "mushroom.png", "key": "mushroom", "mode": "height", "base": 0.9},
		{"file": "flowers.png", "key": "flowers", "mode": "width", "base": 1.1},
		{"file": "grass.png", "key": "grass", "mode": "width", "base": 1.2},
		{"file": "rock.png", "key": "rock", "mode": "width", "base": 1.2},
	]
	var all_origins := PackedVector3Array()
	var counts: Dictionary = {}
	var draws: int = 0
	for spec in specs:
		var tex: Texture2D = load("res://assets/art/stage1/" + str(spec["file"])) as Texture2D
		if tex == null:
			(result["missing"] as Array).append(str(spec["file"]))
			continue
		var entries: Array = by_key[str(spec["key"])]
		var transforms: Array = []
		var aspect: float = float(tex.get_width()) / float(maxi(tex.get_height(), 1))
		for e in entries:
			var p: Vector3 = e[0]
			var s: float = float(e[1]) * rng.randf_range(0.75, 1.25)
			var w: float
			var h: float
			if str(spec["mode"]) == "height":
				h = float(spec["base"]) * s
				w = h * aspect
			else:
				w = float(spec["base"]) * s
				h = w / aspect
			var basis := Basis(Vector3.UP, CAM_YAW).scaled(Vector3(w, h, 1.0))
			transforms.append(Transform3D(basis, p + Vector3(0, h * 0.5, 0)))
		draws += _add_quad_mm(container, tex, transforms)
		counts[str(spec["key"])] = entries.size()
		for e in entries:
			all_origins.append(e[0])
	# River source pools (flat, yaw-aligned to the stream).
	var river_tex: Texture2D = load("res://assets/art/stage1/river.png") as Texture2D
	var river_origins := PackedVector3Array()
	if river_tex != null:
		var rts: Array = _river_transforms(battle, river_tex)
		draws += _add_quad_mm(container, river_tex, rts, true)
		for t in rts:
			river_origins.append((t as Transform3D).origin)
	else:
		(result["missing"] as Array).append("river.png")

	container.set_meta("stage1_sprite_origins", all_origins)
	container.set_meta("stage1_river_origins", river_origins)
	container.set_meta("stage1_river_quads", river_origins.size())
	for k in counts.keys():
		container.set_meta("stage1_sprite_count_" + str(k), int(counts[k]))
	container.set_meta("stage1_sprite_draws", draws)
	result["applied"] = true
	result["sprites"] = all_origins.size()
	result["draws"] = draws
	result["counts"] = counts
	result["river_quads"] = river_origins.size()
	return result


# ------------------------------------------------------------------ helpers
## One textured-quad MultiMesh under `container`. `flat` lays the
## quads on the ground (river tiles) instead of standing them up.
## Returns 1 (one draw call). Stores "prop_origins" on the node so
## the M4 probe can verify placement (MultiMesh transforms do not
## round-trip in headless Godot 4.4).
static func _add_quad_mm(container: Node3D, tex: Texture2D, transforms: Array, flat: bool = false) -> int:
	if transforms.is_empty():
		return 0
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = transforms.size()
	var origins := PackedVector3Array()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		origins.append((transforms[i] as Transform3D).origin)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _sprite_mat(tex)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.set_meta("prop_origins", origins)
	mmi.set_meta("stage1_sprite_flat", flat)
	container.add_child(mmi)
	return 1


static func _sprite_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	# Unshaded: the renders carry baked lighting; shading them
	# again would double-darken them under the scene sun.
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Scissor, not blend: hard cutout edges, no sorting artifacts.
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Clearance check mirroring StageScenery._meadow_spot: outside the
## field slab, >=4.0 from the pond, >= npc_clear from the well and
## merchant plazas, >= stream_clear from every stream point.
static func _spot_clear(battle: Battle, p: Vector3, npc_clear: float, stream_clear: float) -> bool:
	var half_x: float = float(battle.cols) * Battle.TILE * 0.5 + 1.0
	var half_z: float = float(battle.rows) * Battle.TILE * 0.5 + 1.0
	if absf(p.x) < half_x + 0.8 and absf(p.z) < half_z + 0.8:
		return false
	var pond := Vector2(-(half_x + 2.5), -half_z * 0.6)
	if Vector2(p.x, p.z).distance_to(pond) < 4.0:
		return false
	var well_pos: Vector3 = battle.get("_well_pos")
	if Vector2(p.x, p.z).distance_to(Vector2(well_pos.x, well_pos.z)) < npc_clear:
		return false
	var merch_spot: Vector3 = battle.get("_merchant_spot")
	if Vector2(p.x, p.z).distance_to(Vector2(merch_spot.x, merch_spot.z)) < npc_clear:
		return false
	var stream_pts: Array = battle.get("_stream_pts")
	if stream_pts != null:
		for sp in stream_pts:
			var sv: Vector3 = sp
			if Vector2(p.x - sv.x, p.z - sv.z).length() < stream_clear:
				return false
	return true


## Jittered spot around `center` (radius `r`) that passes
## _spot_clear; falls back to a fresh meadow spot after 8 tries.
static func _jitter_clear(rng: RandomNumberGenerator, battle: Battle, center: Vector3, r: float, npc_clear: float, stream_clear: float) -> Vector3:
	for i in range(8):
		var q := Vector3(
			center.x + rng.randf_range(-r, r), SKIRT_TOP,
			center.z + rng.randf_range(-r, r))
		if _spot_clear(battle, q, npc_clear, stream_clear):
			return q
	return StageScenery._meadow_spot(rng, battle, npc_clear, stream_clear)


## Trees: clusters of 2-4 at skirt corners and along the north /
## south skirt edges (NOT a ring). Anchors prefer the corners and
## the N/S bands and keep 5.0 apart from each other.
static func _tree_origins(rng: RandomNumberGenerator, battle: Battle) -> Array:
	var out: Array = []
	var anchors: Array = []
	while out.size() < TARGET_TREE:
		var anchor := Vector3(34.0, SKIRT_TOP, 26.0)
		for i in range(20):
			var cand: Vector3 = StageScenery._meadow_spot(rng, battle, 5.0, 3.0)
			var near_other: bool = false
			for a in anchors:
				if Vector2(cand.x - (a as Vector3).x, cand.z - (a as Vector3).z).length() < 5.0:
					near_other = true
					break
			if not near_other and (absf(cand.x) > 24.0 or absf(cand.z) > 20.0):
				anchor = cand
				break
			anchor = cand
		anchors.append(anchor)
		var want: int = mini(rng.randi_range(2, 4), TARGET_TREE - out.size())
		for k in range(want):
			out.append(_jitter_clear(rng, battle, anchor, 1.8, 4.0, 2.5))
	return out


## Mushrooms: small groups of 2-3, half near a tree, half on the
## river bank (offset perpendicular to the stream, field side
## avoided — the bank's east side is the slab edge).
static func _mushroom_origins(rng: RandomNumberGenerator, battle: Battle, tree_origins: Array) -> Array:
	var out: Array = []
	while out.size() < TARGET_MUSHROOM:
		var anchor: Vector3
		if not tree_origins.is_empty() and rng.randf() < 0.5:
			var t: Vector3 = tree_origins[rng.randi_range(0, tree_origins.size() - 1)]
			var ang: float = rng.randf_range(0.0, TAU)
			var d: float = rng.randf_range(1.2, 2.4)
			anchor = Vector3(t.x + cos(ang) * d, SKIRT_TOP, t.z + sin(ang) * d)
			if not _spot_clear(battle, anchor, 4.0, 2.0):
				anchor = _bank_spot(rng, battle, 2.2, 3.5)
		else:
			anchor = _bank_spot(rng, battle, 2.2, 3.5)
		var want: int = mini(rng.randi_range(2, 3), TARGET_MUSHROOM - out.size())
		for k in range(want):
			out.append(_jitter_clear(rng, battle, anchor, 0.6, 4.0, 2.0))
	return out


## Spot beside the stream: a random stream point offset
## perpendicular to the local stream direction, on the side away
## from the field (negative-x side). Retried until clear.
static func _bank_spot(rng: RandomNumberGenerator, battle: Battle, dmin: float, dmax: float) -> Vector3:
	var stream_pts: Array = battle.get("_stream_pts")
	if stream_pts == null or stream_pts.is_empty():
		return StageScenery._meadow_spot(rng, battle, 4.0, 2.0)
	for i in range(12):
		var idx: int = rng.randi_range(0, stream_pts.size() - 1)
		var a: Vector3 = stream_pts[maxi(idx - 2, 0)]
		var b: Vector3 = stream_pts[mini(idx + 2, stream_pts.size() - 1)]
		var dir: Vector3 = (b - a)
		dir.y = 0.0
		if dir.length() < 0.01:
			continue
		dir = dir.normalized()
		var nrm := Vector3(-dir.z, 0.0, dir.x)
		if nrm.x > 0.0:
			nrm = -nrm
		var q: Vector3 = (stream_pts[idx] as Vector3) + nrm * rng.randf_range(dmin, dmax)
		q.y = SKIRT_TOP
		if _spot_clear(battle, q, 4.0, 2.0):
			return q
	return StageScenery._meadow_spot(rng, battle, 4.0, 2.0)


## Grass + flowers: scattered along the skirt near the field edge
## (close to the path, never on it) — a meadow spot inside the
## band just outside the slab.
static func _near_edge_origins(rng: RandomNumberGenerator, battle: Battle, count: int) -> Array:
	var half_x: float = float(battle.cols) * Battle.TILE * 0.5 + 1.0
	var half_z: float = float(battle.rows) * Battle.TILE * 0.5 + 1.0
	var out: Array = []
	while out.size() < count:
		var picked := Vector3(34.0, SKIRT_TOP, 26.0)
		for i in range(30):
			var p: Vector3 = StageScenery._meadow_spot(rng, battle, 4.0, 2.0)
			picked = p
			if absf(p.x) < half_x + 4.5 or absf(p.z) < half_z + 4.5:
				break
		out.append(picked)
	return out


## Rocks: half on the river's west bank, half at skirt corners.
static func _rock_origins(rng: RandomNumberGenerator, battle: Battle) -> Array:
	var out: Array = []
	var half: int = TARGET_ROCK / 2
	for i in range(half):
		out.append(_bank_spot(rng, battle, 2.4, 3.8))
	while out.size() < TARGET_ROCK:
		var picked := Vector3(34.0, SKIRT_TOP, 26.0)
		for i in range(40):
			var p: Vector3 = StageScenery._meadow_spot(rng, battle, 4.0, 2.0)
			picked = p
			if absf(p.x) > 28.0 and absf(p.z) > 20.0:
				break
		out.append(picked)
	return out


## Append [origin, size_scale] entries to a per-texture list.
static func _append_entries(list: Array, origins: Array, scale: float) -> void:
	for p in origins:
		list.append([p as Vector3, scale])


## Rim band: props on the slab rim (the 1-unit border inside the
## fence, y = FIELD_TOP) — the field's own edge reads dressed
## without touching any pad or the path. Clear of the entrance
## gate (path start) and the core (path end).
static func _rim_origins(rng: RandomNumberGenerator, battle: Battle) -> Dictionary:
	var out := {"mushroom": [], "flowers": [], "grass": [], "rock": []}
	var half_x: float = float(battle.cols) * Battle.TILE * 0.5
	var half_z: float = float(battle.rows) * Battle.TILE * 0.5
	var gate: Vector3 = (battle.path_world[0] as Vector3) if not battle.path_world.is_empty() else Vector3.ZERO
	var core: Vector3 = (battle.path_world[battle.path_world.size() - 1] as Vector3) if not battle.path_world.is_empty() else Vector3.ZERO
	var want := {"mushroom": RIM_MUSHROOM, "flowers": RIM_FLOWERS, "grass": RIM_GRASS, "rock": RIM_ROCK}
	for key in want.keys():
		var guard := 0
		while (out[key] as Array).size() < int(want[key]) and guard < 80:
			guard += 1
			var p := Vector3.ZERO
			if rng.randf() < 0.5:
				p = Vector3(rng.randf_range(-half_x, half_x), FIELD_TOP, (half_z + 0.5) * (1.0 if rng.randf() < 0.5 else -1.0))
			else:
				p = Vector3((half_x + 0.5) * (1.0 if rng.randf() < 0.5 else -1.0), FIELD_TOP, rng.randf_range(-half_z, half_z))
			if Vector2(p.x - gate.x, p.z - gate.z).length() < 3.0:
				continue
			if Vector2(p.x - core.x, p.z - core.z).length() < 2.0:
				continue
			(out[key] as Array).append(p)
	return out


## Corner tufts: small grass/flower quads at the corners of
## buildable (pad) cells directly beside the path — the reference
## lines its dirt road with tufts, and the field interior otherwise
## stays empty green (the grid is fully used: 49 path + 77 pads + 4
## obstacles, so there is no free interior grass). A tuft sits at a
## pad corner >= 0.65 from the cell center at 0.6 scale, so it never
## covers the slot: towers still place on the pad center and the pad
## disc reads in place mode. NEVER on a path / obstacle / core /
## locked cell, never near the entrance gate or the core.
static func _corner_tuft_origins(rng: RandomNumberGenerator, battle: Battle) -> Dictionary:
	var out := {"grass": [], "flowers": []}
	var path_cells: Array = battle.path_cells
	if path_cells.is_empty():
		return out
	var gate: Vector3 = (battle.path_world[0] as Vector3) if not battle.path_world.is_empty() else Vector3.ZERO
	var core: Vector3 = (battle.path_world[battle.path_world.size() - 1] as Vector3) if not battle.path_world.is_empty() else Vector3.ZERO
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var seen: Dictionary = {}
	var guard := 0
	while ((out["grass"] as Array).size() < TUFT_GRASS or (out["flowers"] as Array).size() < TUFT_FLOWERS) and guard < 500:
		guard += 1
		var raw = path_cells[rng.randi_range(0, path_cells.size() - 1)]
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var d: Vector2i = dirs[rng.randi_range(0, 3)]
		var n: Vector2i = c + d
		if not battle.is_slot_cell(n):
			continue
		if seen.has(n):
			continue
		seen[n] = true
		var w: Vector3 = battle.cell_to_world(n)
		if Vector2(w.x - gate.x, w.z - gate.z).length() < 2.5:
			continue
		if Vector2(w.x - core.x, w.z - core.z).length() < 2.0:
			continue
		# Corner farthest from the path cell: away along the shared
		# axis, random side on the other axis.
		var sx: float = -float(d.x) * 0.7 if d.x != 0 else (0.7 if rng.randf() < 0.5 else -0.7)
		var sz: float = -float(d.y) * 0.7 if d.y != 0 else (0.7 if rng.randf() < 0.5 else -0.7)
		var p := Vector3(w.x + sx, FIELD_TOP, w.z + sz)
		if (out["grass"] as Array).size() < TUFT_GRASS:
			(out["grass"] as Array).append(p)
		else:
			(out["flowers"] as Array).append(p)
	return out


## River source pools: RIVER_QUADS flat quads over the stream's
## north half, each yaw-aligned so the tile's long axis follows
## the local stream direction. y = RIVER_Y sits just above the
## water edges (-0.30) and the skirt (-0.26).
## NOTE: the stream's very north end is the pond outflow — sample
## 0 sits 0.6 from the pond center, inside the pond disc (r=3.2)
## — so the tiles start at sample 14, just south of the pond,
## instead of covering the pond with a grass slab.
static func _river_transforms(battle: Battle, tex: Texture2D) -> Array:
	var out: Array = []
	var stream_pts: Array = battle.get("_stream_pts")
	if stream_pts == null or stream_pts.size() < 8:
		return out
	# FIX ROUND 2026-11-26: river.png was rotated 27 deg in asset
	# prep so its channel is horizontal (was 27 deg off the quad's
	# long axis) and its grass recolored to the skirt grass; the
	# texture is now 516x444 (aspect 1.16), so deriving h from aspect
	# would stretch the quad to 3.78 tall. Keep the original tile
	# footprint (4.4 x 2.72) — the texture squashes slightly
	# vertically, the horizontal channel stays aligned with the
	# stream. Dark slab-side strips were erased to alpha in prep.
	var h: float = 2.72
	var picks: Array[int] = [14, 24, 34]
	for idx in picks:
		var i: int = mini(idx, stream_pts.size() - 3)
		var a: Vector3 = stream_pts[maxi(i - 2, 0)]
		var b: Vector3 = stream_pts[mini(i + 2, stream_pts.size() - 1)]
		var dir: Vector3 = (b - a)
		dir.y = 0.0
		if dir.length() < 0.01:
			continue
		dir = dir.normalized()
		# Yaw that maps local +X onto the stream direction:
		# Basis(UP, yaw) sends +X to (cos yaw, 0, -sin yaw).
		var yaw: float = atan2(-dir.z, dir.x)
		var basis := (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -PI * 0.5)).scaled(Vector3(RIVER_W, h, 1.0))
		var c: Vector3 = stream_pts[i]
		out.append(Transform3D(basis, Vector3(c.x, RIVER_Y, c.z)))
		if out.size() >= RIVER_QUADS:
			break
	return out
