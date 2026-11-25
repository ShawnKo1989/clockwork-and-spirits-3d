class_name Battle
extends Node3D
## M1 battle scene: Stage 1 only, placeholder art.
## Real 3D terrain from stages.json: the path is a raised mesh strip,
## slots are real pad tiles, obstacles are real blocking meshes.
## Mobs follow the path waypoints and physically cannot drift off it.
## Placement is raycast -> tile snap. Camera: isometric, pan + zoom.

const TILE: float = 2.0
const PREP_SECONDS: float = 20.0
# Korean UI font. The project setting gui/theme/default_font alone is NOT
# enough: at runtime every Label/Button was still resolving to the built-in
# fallback font (Latin-only, no Hangul -> tofu boxes on iPad Safari).
# So the font is assigned explicitly here (preload + ThemeDB fallback +
# per-control override) instead of relying on the project setting.
const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")

var data: DataLoader = null
var sound: SoundManager = null
var stage: Dictionary = {}
var cols: int = 13
var rows: int = 10
var path_cells: Array = []
var path_world: Array = [] # Array[Vector3], y = path height
var obstacle_cells: Dictionary = {} # Vector2i -> String kind
var core_cell: Vector2i = Vector2i.ZERO

var mana: int = 90
var ether: int = 0
var lives: int = 20
var wave_index: int = 0
var phase: String = "prep" # prep | fighting | won | lost
var prep_time_left: float = PREP_SECONDS

var bench: Array = [] # Array[Dictionary] tower defs
var field: Dictionary = {} # Vector2i -> Tower
var enemies: Array = [] # Array[Enemy]
var spawn_events: Array = [] # {time, enemy_id}
var spawn_timer: float = 0.0
var kills: int = 0
var discovered_recipes: Dictionary = {}

var selected_tower: Tower = null
var placing_def: Dictionary = {}
var ghost: Node3D = null
var ghost_ring: MeshInstance3D = null
var _pad_mesh: MeshInstance3D = null # merged slot pads (hidden unless placing)

var camera: Camera3D = null
var cam_target: Vector3 = Vector3.ZERO
var ortho_size: float = 24.0

var speed_level: int = 1
var _press_pos: Vector2 = Vector2.ZERO
var _pressing: bool = false
var _dragging: bool = false
var _message_timer: float = 0.0
var _effects: Array = [] # {node, time_left, max_time, from_scale}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _butterflies: Array = [] # {center, radius, speed, phase, height, color}
var _bfly_wing_l: MultiMesh = null
var _bfly_wing_r: MultiMesh = null
var _bfly_body: MultiMesh = null
var _bfly_time: float = 0.0
var _stream_sparkles: Array = [] # {t, offset, speed, phase} along the stream spline
var _stream_mm: MultiMesh = null
var _stream_pts: Array = [] # sampled Catmull-Rom stream centerline (Vector3)

# HUD refs
var _mana_label: Label = null
var _ether_label: Label = null
var _wave_label: Label = null
var _lives_label: Label = null
var _prep_label: Label = null
var _message_label: Label = null
var _perf_label: Label = null
var _boss_bar: ProgressBar = null
var _summon_button: Button = null
var _start_button: Button = null
var _speed_button: Button = null
var _mute_button: Button = null
var _bench_box: HBoxContainer = null
var _select_panel: PanelContainer = null
var _select_name: Label = null
var _select_stats: Label = null
var _fusion_box: VBoxContainer = null
var _overlay: CenterContainer = null
var _overlay_title: Label = null
var _overlay_text: Label = null


func _ready() -> void:
	# Apply the Korean font before any HUD control is created.
	ThemeDB.fallback_font = FONT_KR
	_rng.randomize()
	data = DataLoader.new()
	if not data.load_all():
		push_error("Battle: failed to load data")
		return
	var errors: Array = data.validate()
	if not errors.is_empty():
		push_warning("Battle: data validation: %s" % str(errors))
	mana = int(data.balance.get("startManaStone", 90))
	lives = int(data.balance.get("startLife", 20))
	stage = data.stage("stage-1")
	cols = int(stage.get("cols", 13))
	rows = int(stage.get("rows", 10))
	path_cells = DataLoader._stage_path_cells(stage)
	core_cell = Vector2i(int(stage.get("core", [0, 3])[0]), int(stage.get("core", [0, 3])[1]))
	for ob in stage.get("obstacles", []):
		var c: Array = ob.get("cell", [])
		obstacle_cells[Vector2i(int(c[0]), int(c[1]))] = str(ob.get("kind", "rock"))

	sound = SoundManager.new()
	add_child(sound)

	_build_lights()
	_build_terrain()
	_build_scenery()
	_build_camera()
	_build_hud()
	_update_hud()
	_show_message("스테이지 1 — 푸른 초원. 소환해서 타워를 배치하세요!")


# ---------------------------------------------------------------- terrain

func cell_to_world(cell: Vector2i) -> Vector3:
	var x: float = (float(cell.x) - float(cols) / 2.0 + 0.5) * TILE
	var z: float = (float(cell.y) - float(rows) / 2.0 + 0.5) * TILE
	return Vector3(x, 0.0, z)


func world_to_cell(pos: Vector3) -> Vector2i:
	var cx: int = int(floor(pos.x / TILE + float(cols) / 2.0))
	var cz: int = int(floor(pos.z / TILE + float(rows) / 2.0))
	return Vector2i(cx, cz)


func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < cols and cell.y >= 0 and cell.y < rows


func is_path_cell(cell: Vector2i) -> bool:
	for c in path_cells:
		if int(c[0]) == cell.x and int(c[1]) == cell.y:
			return true
	return false


func is_slot_cell(cell: Vector2i) -> bool:
	return is_inside(cell) and not is_path_cell(cell) and not obstacle_cells.has(cell) and cell != core_cell


## Smooth 2D value noise (hash lattice + smoothstep interpolation).
## Everything painterly in the scene is built on this: no cell-aligned
## edges, no hard tile borders — colors flow into each other like paint.
func _hash2(ix: int, iz: int) -> float:
	var h: int = (ix * 374761393 + iz * 668265263) ^ 0x5bf03635
	h = (h ^ (h >> 13)) * 1274126177
	return float((h ^ (h >> 16)) & 0xffffff) / float(0xffffff)


func _vnoise(x: float, z: float) -> float:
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


func _fbm2(x: float, z: float) -> float:
	# 3 octaves of value noise, 0..1 — smooth large patches with fine
	# variation inside them, never a hard edge.
	var v: float = 0.0
	var amp: float = 0.55
	var freq: float = 1.0
	for i in range(3):
		v += amp * _vnoise(x * freq, z * freq)
		amp *= 0.5
		freq *= 2.3
	return clampf(v, 0.0, 1.0)


## Soft painterly grass color at a world position: warm sunlit green
## base, drifting into golden sunlit patches and soft teal-blue
## patches (the 푸른 in 푸른 초원) — all smoothly blended, so the
## ground never reads as tiles or a checkerboard.
func _soft_grass_color(x: float, z: float, base: Color) -> Color:
	var n1: float = _fbm2(x * 0.11 + 7.3, z * 0.11 + 2.1)
	var n2: float = _fbm2(x * 0.31 + 1.7, z * 0.31 + 9.4)
	var col: Color = base
	if n1 < 0.38:
		col = col.lerp(DesignTokens.GRASS_TEAL_DEEP, (0.38 - n1) * 1.6)
	elif n1 > 0.62:
		col = col.lerp(DesignTokens.GRASS_SUNLIT, (n1 - 0.62) * 1.7)
	var v: float = 0.88 + 0.20 * n2
	return Color(clampf(col.r * v, 0.0, 1.0), clampf(col.g * v, 0.0, 1.0), clampf(col.b * v, 0.0, 1.0))


## One subdivided plane with smooth noise vertex colors — the soft
## ground for a rectangle. `step` is the vertex spacing (smaller =
## smoother blends). One mesh, one draw call.
func _build_soft_ground_plane(x0: float, x1: float, z0: float, z1: float, y: float, step: float, base: Color) -> void:
	var nx: int = int(ceil((x1 - x0) / step))
	var nz: int = int(ceil((z1 - z0) / step))
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.0
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# WINDING (hard-won, 2026-11-25): Godot front faces are CLOCKWISE
	# viewed from the front. For a horizontal plane seen from above
	# (x right, z down on screen) the triangles must be ordered
	# [left-top, right-top, right-bottom] / [left-top, right-bottom,
	# left-bottom]. The old order ([a, c2, b] / [a, d, c2]) was
	# counter-clockwise = backface: with CULL_DISABLED the mesh still
	# rendered, but the renderer flipped its normals, so the whole
	# field rendered dark (~44,94,28) despite correct vertex colors.
	st.set_material(mat)
	for j in range(nz):
		for i in range(nx):
			var ax: float = x0 + step * float(i)
			var bx: float = x0 + step * float(i + 1)
			var az: float = z0 + step * float(j)
			var bz: float = z0 + step * float(j + 1)
			var a := Vector3(ax, y, az)
			var b := Vector3(bx, y, az)
			var c2 := Vector3(bx, y, bz)
			var d := Vector3(ax, y, bz)
			var ca: Color = _soft_grass_color(a.x, a.z, base)
			var cb: Color = _soft_grass_color(b.x, b.z, base)
			var cc: Color = _soft_grass_color(c2.x, c2.z, base)
			var cd: Color = _soft_grass_color(d.x, d.z, base)
			for tri in [[a, b, c2, ca, cb, cc], [a, c2, d, ca, cc, cd]]:
				st.set_normal(Vector3.UP)
				st.set_color(tri[3])
				st.add_vertex(tri[0])
				st.set_normal(Vector3.UP)
				st.set_color(tri[4])
				st.add_vertex(tri[1])
				st.set_normal(Vector3.UP)
				st.set_color(tri[5])
				st.add_vertex(tri[2])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Soft ground for the play field: a subdivided noise plane over the
## slab (replaces the old per-cell quads — those hard color steps per
## cell were the dingy checkerboard the player saw). It sits at
## y 0.015 — above the slab top (0.0), below pads (0.03) and the
## path ribbon (0.12), so nothing z-fights.
func _build_ground_patches() -> void:
	var hw: float = float(cols) * TILE * 0.5 + 1.0
	var hd: float = float(rows) * TILE * 0.5 + 1.0
	_build_soft_ground_plane(-hw, hw, -hd, hd, 0.015, 0.5, DesignTokens.GRASS)


func _build_lights() -> void:
	var env: WorldEnvironment = WorldEnvironment.new()
	var environment: Environment = Environment.new()
	# Sun-filled sky (Stage 1 concept "햇살 가득한 시작의 공간"):
	# bright blue top fading to a warm golden horizon, so the field
	# sits under open sunshine instead of a dark void. The sky sun
	# follows the scene's directional light automatically.
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.60, 0.92)
	sky_mat.sky_horizon_color = Color(1.00, 0.82, 0.55)
	sky_mat.ground_bottom_color = Color(0.20, 0.32, 0.22)
	sky_mat.ground_horizon_color = Color(0.85, 0.78, 0.55)
	sky_mat.sun_angle_max = 30.0
	sky_mat.sun_curve = 0.06
	sky.sky_material = sky_mat
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Warm bright ambient (sunlight bounce), not the old cool dim one.
	environment.ambient_light_color = Color(0.62, 0.58, 0.48)
	environment.ambient_light_energy = 0.95
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	# Distance fog: the far hills and the skirt's edge fade into a warm
	# golden haze, so the field never meets a hard void. Depth mode, and
	# the begin (65) sits beyond the farthest field corner from the
	# camera (~57), so the play field itself is never fogged.
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = DesignTokens.FOG_WARM
	environment.fog_depth_begin = 65.0
	environment.fog_depth_end = 150.0
	environment.fog_depth_curve = 1.0
	env.environment = environment
	add_child(env)
	# Warm golden sun (guide ch. 3: warm metal against cold ether light),
	# brighter than before — abundant sunshine is the stage concept.
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_color = Color(1.0, 0.92, 0.78)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.shadow_blur = 2.0 # soft shadows — hard shadow edges were part
	# of the chunky look; blurred shadows read painterly.
	add_child(sun)


func _build_terrain() -> void:
	# Stage 1 — 푸른 초원 (guide ch. 14): bgField + light green tint,
	# dirt path, wood slot borders. Brightness hierarchy (ch. 3): the
	# field stays the darkest layer so towers and enemies read first.
	var grass: StandardMaterial3D = Tower.make_material(DesignTokens.GRASS, 0.0, 0.95)

	# Ground slab (never casts shadows — it is the shadow receiver).
	var ground: MeshInstance3D = MeshInstance3D.new()
	var ground_mesh: BoxMesh = BoxMesh.new()
	ground_mesh.size = Vector3(cols * TILE + 2.0, 0.4, rows * TILE + 2.0)
	ground.mesh = ground_mesh
	ground.material_override = grass
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.position = Vector3(0, -0.2, 0)
	add_child(ground)

	_build_ground_patches()

	# Path: a continuous dirt ribbon (not discrete square tiles), so the
	# road reads as one natural road. Same route/cells as before —
	# path_world waypoints are unchanged, so mobs and gameplay are
	# untouched; only the visuals change.
	path_world.clear()
	for c in path_cells:
		var cell: Vector2i = Vector2i(int(c[0]), int(c[1]))
		var w: Vector3 = cell_to_world(cell)
		path_world.append(Vector3(w.x, 0.35, w.z))
	_build_path_ribbon()

	# Slot pads: ONE merged flat-disc mesh for every buildable cell
	# (was 76 separate cylinders = 228 draw calls + 228 shadow draws).
	# Hidden by default — the field reads as a normal map, not a
	# checkerboard. Shown only while placing a tower
	# (see _update_pad_visibility).
	_pad_mesh = MeshInstance3D.new()
	var pst := SurfaceTool.new()
	pst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pad_segments := 12
	for y in range(rows):
		for x in range(cols):
			var cell: Vector2i = Vector2i(x, y)
			if not is_slot_cell(cell):
				continue
			var w: Vector3 = cell_to_world(cell)
			var center := Vector3(w.x, 0.03, w.z)
			# Subtle per-pad brightness variation so the merged mesh
			# does not read as one flat sheet.
			var v: float = 0.94 + 0.06 * sin(float(x * 7 + y * 13) * 1.7)
			var col := Color(DesignTokens.PAD_WOOD.r * v, DesignTokens.PAD_WOOD.g * v, DesignTokens.PAD_WOOD.b * v)
			for i in range(pad_segments):
				var a0: float = TAU * float(i) / float(pad_segments)
				var a1: float = TAU * float(i + 1) / float(pad_segments)
				var p0 := center + Vector3(cos(a0) * 0.62, 0, sin(a0) * 0.62)
				var p1 := center + Vector3(cos(a1) * 0.62, 0, sin(a1) * 0.62)
				# Winding: clockwise viewed from above (see
				# _build_soft_ground_plane) — center -> p0 -> p1.
				pst.set_normal(Vector3.UP)
				pst.set_color(col)
				pst.add_vertex(center)
				pst.set_normal(Vector3.UP)
				pst.set_color(col)
				pst.add_vertex(p0)
				pst.set_normal(Vector3.UP)
				pst.set_color(col)
				pst.add_vertex(p1)
	var pad_mat2 := StandardMaterial3D.new()
	pad_mat2.vertex_color_use_as_albedo = true
	pad_mat2.metallic = 0.1
	pad_mat2.roughness = 0.9
	pad_mat2.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pad_mesh.mesh = pst.commit()
	_pad_mesh.material_override = pad_mat2
	_pad_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pad_mesh.visible = false
	add_child(_pad_mesh)

	# Obstacles + core + entrance pillars: built into a temp container
	# and merged into at most two meshes (matte + ether glow), so the
	# whole static dressing costs 2 draw calls instead of ~18.
	var statics := Node3D.new()
	add_child(statics)
	for cell in obstacle_cells.keys():
		var kind: String = obstacle_cells[cell]
		var w2: Vector3 = cell_to_world(cell)
		_build_obstacle(kind, Vector3(w2.x, 0.0, w2.z), statics)

	# Core: glowing crystal at the path end.
	var core_pos: Vector3 = cell_to_world(core_cell)
	var core: MeshInstance3D = MeshInstance3D.new()
	var core_mesh: CylinderMesh = CylinderMesh.new()
	core_mesh.top_radius = 0.35
	core_mesh.bottom_radius = 0.55
	core_mesh.height = 1.6
	core.mesh = core_mesh
	core.material_override = Tower.make_material(DesignTokens.ETHER, 0.1, 0.3, 1.8)
	core.position = Vector3(core_pos.x, 0.8, core_pos.z)
	statics.add_child(core)
	var core_ring: MeshInstance3D = MeshInstance3D.new()
	var core_ring_mesh: TorusMesh = TorusMesh.new()
	core_ring_mesh.inner_radius = 0.9
	core_ring_mesh.outer_radius = 1.1
	core_ring.mesh = core_ring_mesh
	core_ring.material_override = Tower.make_material(DesignTokens.ETHER, 0.0, 0.4, 1.2)
	# TorusMesh already lies flat (ring in the XZ plane) — no
	# rotation; the old 90-degree rotation stood it up vertically.
	core_ring.position = Vector3(core_pos.x, 0.1, core_pos.z)
	statics.add_child(core_ring)

	# Entrance gate at the path start.
	var ent: Vector3 = path_world[0]
	for side in [-1.0, 1.0]:
		var pillar: MeshInstance3D = MeshInstance3D.new()
		var pillar_mesh: BoxMesh = BoxMesh.new()
		pillar_mesh.size = Vector3(0.35, 2.2, 0.35)
		pillar.mesh = pillar_mesh
		pillar.material_override = Tower.make_material(DesignTokens.BRASS, 0.7, 0.4) # brass gate posts
		var perp: Vector3 = Vector3(0, 0, 1)
		pillar.position = ent + perp * side * 1.1 + Vector3(0, 1.1, 0)
		statics.add_child(pillar)
	var merged_statics: Dictionary = MeshMerge.merge_groups(statics, [], [], DesignTokens.ETHER)
	for key in merged_statics:
		var smi: MeshInstance3D = merged_statics[key]
		if smi != null:
			statics.remove_child(smi)
			add_child(smi)
	statics.queue_free()


func _build_scenery() -> void:
	# The play field is a raised meadow platform sitting in a wider
	# landscape — no dark void outside the grid (Stage 1, guide ch. 14).
	# Cheap by design: 11 extra draw calls total (1 skirt + 1 hills +
	# 1 trunks + 1 round canopies + 1 pine canopies + 1 clouds +
	# 5 meadow dressing), all single meshes / MultiMesh.
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261125

	# Outer ground skirt: hugs the field (76x60) instead of the old
	# 180x140 lawn — the field used to read as a small island in a big
	# empty yard. Top sits just below the field slab, so the field
	# reads as a raised terrace and the horizon fades into fog.
	var skirt: MeshInstance3D = MeshInstance3D.new()
	var skirt_mesh: BoxMesh = BoxMesh.new()
	skirt_mesh.size = Vector3(76.0, 0.4, 60.0)
	skirt.mesh = skirt_mesh
	skirt.material_override = Tower.make_material(DesignTokens.GRASS_OUTER, 0.0, 0.95)
	skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	skirt.position = Vector3(0, -0.46, 0)
	add_child(skirt)
	# Soft noise ground over the skirt top (same painterly treatment
	# as the field — the old flat green box top read as a hard slab).
	_build_soft_ground_plane(-38.0, 38.0, -30.0, 30.0, -0.25, 2.0, DesignTokens.GRASS_OUTER)

	# Far hills: one MultiMesh of flattened spheres ringing the field.
	# Shapes vary — some wide and low, some tall and narrow — so the
	# skyline is not a row of identical domes.
	var hill_mesh: SphereMesh = SphereMesh.new()
	hill_mesh.radius = 1.0
	hill_mesh.height = 2.0
	var hill_transforms: Array[Transform3D] = []
	var hill_cols: Array = []
	for i in range(10):
		var a: float = TAU * float(i) / 10.0 + rng.randf_range(-0.18, 0.18)
		var r: float = rng.randf_range(33.0, 40.0)
		var hr: float = rng.randf_range(5.0, 9.0)
		var hh: float = rng.randf_range(1.6, 3.8)
		hill_transforms.append(Transform3D(
			Basis().scaled(Vector3(hr, hh, hr * rng.randf_range(0.55, 1.1))),
			Vector3(cos(a) * r, -0.2, sin(a) * r)))
		# Soft color variation so the skyline is not one flat green.
		hill_cols.append(DesignTokens.HILL.lerp(DesignTokens.GRASS_SUNLIT, rng.randf_range(0.0, 0.25)))
	_add_multimesh(hill_mesh, _vertex_color_material(0.0, 0.95), hill_transforms, hill_cols)

	# Tree line: one MultiMesh of trunks + one of round canopies +
	# one of pine (cone) canopies, sharing the same per-tree
	# transform, ringing the field just outside the play area
	# (radius 20-25, pulled in from 24-29 so the field isn't lost
	# in a wide empty lawn). No tree ever sits on a slot or the path.
	# Trunks are tapered cylinders (12 segments) rather than boxes;
	# canopies are clusters of overlapping spheres; pines are three
	# stacked cones — layered, not a single cone on a stick.
	var trunk_mesh: CylinderMesh = CylinderMesh.new()
	trunk_mesh.top_radius = 0.14
	trunk_mesh.bottom_radius = 0.2
	trunk_mesh.height = 0.9
	trunk_mesh.radial_segments = 12
	var canopy_mesh: SphereMesh = SphereMesh.new()
	canopy_mesh.radius = 0.7
	canopy_mesh.height = 1.4
	var pine_mesh: CylinderMesh = CylinderMesh.new()
	pine_mesh.top_radius = 0.0
	pine_mesh.bottom_radius = 0.85
	pine_mesh.height = 1.9
	pine_mesh.radial_segments = 16
	var trunk_transforms: Array[Transform3D] = []
	var canopy_transforms: Array[Transform3D] = []
	var canopy_colors: Array = []
	var pine_transforms: Array[Transform3D] = []
	var pine_colors: Array = []
	for i in range(26):
		var a: float = TAU * float(i) / 26.0 + rng.randf_range(-0.09, 0.09)
		var r: float = rng.randf_range(19.0, 24.0)
		var s: float = rng.randf_range(1.2, 2.2)
		var pos := Vector3(cos(a) * r, 0.0, sin(a) * r)
		var green: Color = DesignTokens.CANOPY.lerp(Color(0.35, 0.55, 0.2), rng.randf_range(0.0, 0.5))
		if i % 3 == 2:
			# Pine: taller trunk, three stacked cone layers.
			trunk_transforms.append(Transform3D(Basis().scaled(Vector3(s, s * 1.7, s)), pos + Vector3(0, 0.45 * s * 1.7, 0)))
			for layer in range(3):
				var ls: float = [1.1, 0.8, 0.55][layer] * s
				var ly: float = [1.5, 2.1, 2.6][layer] * s
				pine_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * ls), pos + Vector3(0, ly, 0)))
				pine_colors.append(green * (0.85 + 0.07 * float(layer)))
		else:
			trunk_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * s), pos + Vector3(0, 0.45 * s, 0)))
			# Round canopy: one big sphere + two smaller satellites.
			canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * s), pos + Vector3(0, 1.3 * s, 0)))
			canopy_colors.append(green)
			canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * s * 0.6), pos + Vector3(0.5 * s, 1.0 * s, 0.25 * s)))
			canopy_colors.append(green * 0.9)
			canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * s * 0.55), pos + Vector3(-0.45 * s, 1.05 * s, -0.3 * s)))
			canopy_colors.append(green * 0.95)
	# Four hero trees at the field's corners — big round canopies like
	# the reference's framing trees. They sit on the skirt, clear of
	# the field, the stream, and the pond.
	for hp in [Vector3(-24.0, 0.0, -16.0), Vector3(24.0, 0.0, -16.0), Vector3(-24.0, 0.0, 16.0), Vector3(24.0, 0.0, 16.0)]:
		var hs: float = rng.randf_range(2.4, 3.0)
		var hgreen: Color = DesignTokens.CANOPY.lerp(Color(0.35, 0.55, 0.2), rng.randf_range(0.0, 0.4))
		trunk_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * hs), hp + Vector3(0, 0.45 * hs, 0)))
		canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * hs), hp + Vector3(0, 1.3 * hs, 0)))
		canopy_colors.append(hgreen)
		canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * hs * 0.6), hp + Vector3(0.5 * hs, 1.0 * hs, 0.25 * hs)))
		canopy_colors.append(hgreen * 0.9)
		canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * hs * 0.55), hp + Vector3(-0.45 * hs, 1.05 * hs, -0.3 * hs)))
		canopy_colors.append(hgreen * 0.95)
	_add_multimesh(trunk_mesh, DesignTokens.mat(DesignTokens.TRUNK, 0.0, 0.9), trunk_transforms)
	_add_multimesh(canopy_mesh, _vertex_color_material(0.0, 0.9), canopy_transforms, canopy_colors)
	_add_multimesh(pine_mesh, _vertex_color_material(0.0, 0.9), pine_transforms, pine_colors)

	# Clouds: a few big soft flattened spheres, high up and kept to the
	# far half of the scene (opposite the camera), so they never drift
	# between the camera and the field. Unshaded so they read as sky.
	var cloud_mesh: SphereMesh = SphereMesh.new()
	cloud_mesh.radius = 1.0
	cloud_mesh.height = 2.0
	var cloud_mat: StandardMaterial3D = StandardMaterial3D.new()
	cloud_mat.albedo_color = Color(DesignTokens.CLOUD, 0.85)
	cloud_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var cloud_transforms: Array[Transform3D] = []
	for i in range(6):
		var pos := Vector3(rng.randf_range(-32.0, 0.0), rng.randf_range(22.0, 28.0), rng.randf_range(-32.0, 0.0))
		var sc := Vector3(rng.randf_range(5.0, 8.0), rng.randf_range(1.4, 2.0), rng.randf_range(3.0, 4.5))
		cloud_transforms.append(Transform3D(Basis().scaled(sc), pos))
	_add_multimesh(cloud_mesh, cloud_mat, cloud_transforms)

	# Sun glow: a big soft warm disc high in the far sky (sun side),
	# so the sunshine has a visible source. Unshaded, translucent.
	var glow := MeshInstance3D.new()
	var glow_mesh := SphereMesh.new()
	glow_mesh.radius = 1.0
	glow_mesh.height = 2.0
	glow.mesh = glow_mesh
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(DesignTokens.SUN_GLOW, 0.45)
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.material_override = glow_mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.position = Vector3(-34.0, 26.0, -34.0)
	glow.scale = Vector3(9.0, 4.0, 9.0)
	add_child(glow)

	_build_field_dressing()


## Random meadow spot for field dressing: on the skirt ring around
## the raised platform — outside the slab, inside the tree line,
## clear of the pond. Never on the field itself.
func _random_meadow_spot(rng: RandomNumberGenerator, half_x: float, half_z: float, pond_pos: Vector3) -> Vector3:
	for tries in range(40):
		var p := Vector3(rng.randf_range(-20.0, 20.0), 0.0, rng.randf_range(-17.0, 17.0))
		if absf(p.x) < half_x + 0.6 and absf(p.z) < half_z + 0.6:
			continue # on the slab — never decorate the field itself
		if Vector2(p.x, p.z).distance_to(Vector2(pond_pos.x, pond_pos.z)) < 3.8:
			continue # keep the pond clear
		return p
	return Vector3(20.0, 0.0, 15.0)


## Meadow dressing for Stage 1. The grid is fully used (49 path +
## 77 pads + 4 obstacles = 130 cells), so there is NO free cell
## inside the field — the dressing lives on the skirt ring around
## the raised platform, where it can never cover the path, a pad,
## a tower, or a mob, and can never be mistaken for a buildable
## pad. Cost: 4 MultiMesh draws (tufts/flowers/bushes/rocks) + 1 pond.
func _build_field_dressing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261127
	var pond_pos := Vector3(-16.5, -0.21, -7.0)
	# Small pond at the field's edge, beside the entrance: a sunken
	# blue disc on the skirt (its top sits below the field top, so it
	# reads as water beside the raised terrace, never as a pad).
	# Wide and bright like the river's source lake in the reference.
	var pond := MeshInstance3D.new()
	var pond_mesh := CylinderMesh.new()
	pond_mesh.top_radius = 3.2
	pond_mesh.bottom_radius = 3.2
	pond_mesh.height = 0.1
	pond.mesh = pond_mesh
	pond.material_override = Tower.make_material(Color(0.30, 0.60, 0.88), 0.1, 0.15)
	pond.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pond.position = pond_pos
	pond.scale = Vector3(1.0, 1.0, 0.75)
	add_child(pond)
	# White foam ring lapping the pond's rim, so the pond reads as
	# water, not a blue disc. TorusMesh already lies flat (ring in
	# the XZ plane) — no rotation. Squashed to the pond's ellipse
	# (z 0.75) and flattened (y 0.5) so it hugs the water instead of
	# standing up like a halo (the old 90-degree rotation did that).
	var pond_foam := MeshInstance3D.new()
	var pond_foam_mesh := TorusMesh.new()
	pond_foam_mesh.inner_radius = 3.1
	pond_foam_mesh.outer_radius = 3.42
	pond_foam.mesh = pond_foam_mesh
	var pond_foam_mat := StandardMaterial3D.new()
	pond_foam_mat.albedo_color = DesignTokens.FOAM
	pond_foam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pond_foam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pond_foam_mat.albedo_color = Color(1, 1, 1, 0.7)
	pond_foam.material_override = pond_foam_mat
	pond_foam.scale = Vector3(1.0, 0.5, 0.75)
	pond_foam.position = pond_pos + Vector3(0, 0.03, 0)
	pond_foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pond_foam)

	var half_x: float = float(cols) * TILE * 0.5 + 1.0 # slab half-width
	var half_z: float = float(rows) * TILE * 0.5 + 1.0 # slab half-depth
	var skirt_top: float = -0.26

	# Grass tufts: small cones, varied greens, slightly tilted so
	# the blades bend instead of standing like spikes. Some grow tall
	# (sunlit meadow grass) — heights vary 0.8x-1.8x. Dark green like
	# the reference tufts, so they read against the light grass.
	# Dense (180): the reference meadow is thick with tufts.
	var tuft_mesh := CylinderMesh.new()
	tuft_mesh.top_radius = 0.0
	tuft_mesh.bottom_radius = 0.16
	tuft_mesh.height = 0.55
	tuft_mesh.radial_segments = 8
	var tuft_t: Array[Transform3D] = []
	var tuft_c: Array = []
	for i in range(180):
		var p: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		var s: float = rng.randf_range(0.8, 1.8) if rng.randf() < 0.25 else rng.randf_range(0.8, 1.3)
		var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.22, 0.22)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		tuft_t.append(Transform3D(tilt.scaled(Vector3.ONE * s), p + Vector3(0, skirt_top + 0.27 * s, 0)))
		tuft_c.append(DesignTokens.TUFT_DARK.lerp(DesignTokens.GRASS, rng.randf_range(0.0, 0.45)))
	_add_multimesh(tuft_mesh, _vertex_color_material(0.0, 0.9), tuft_t, tuft_c)

	# Blue wildflowers: cornflower / sky-blue / bluebell clusters are
	# the meadow's signature — the 푸른 (blue) reads at a glance.
	# A few white and yellow dots keep it cheerful, not monochrome.
	var flower_mesh := SphereMesh.new()
	flower_mesh.radius = 0.1
	flower_mesh.height = 0.2
	var flower_cols: Array = [
		DesignTokens.FLOWER_BLUE, DesignTokens.FLOWER_BLUE,
		DesignTokens.FLOWER_SKY, DesignTokens.FLOWER_SKY,
		DesignTokens.FLOWER_BLUEBELL, DesignTokens.FLOWER_BLUEBELL,
		DesignTokens.FLOWER_PINK, DesignTokens.FLOWER_PINK,
		Color(1.0, 1.0, 1.0), Color(1.0, 0.85, 0.3),
	]
	var flower_t: Array[Transform3D] = []
	var flower_c: Array = []
	var flower_spots: Array = []
	for i in range(80):
		var p2: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		# Bluebells grow in little clusters: some flowers share a spot.
		var sc: float = rng.randf_range(0.9, 1.6)
		flower_t.append(Transform3D(Basis().scaled(Vector3.ONE * sc), p2 + Vector3(0, skirt_top + 0.1 * sc, 0)))
		flower_c.append(flower_cols[rng.randi_range(0, flower_cols.size() - 1)])
		flower_spots.append(p2)
	_add_multimesh(flower_mesh, _vertex_color_material(0.0, 0.6), flower_t, flower_c)

	# Clover patches: flat dark-green discs pressed into the grass.
	var clover_mesh := SphereMesh.new()
	clover_mesh.radius = 0.5
	clover_mesh.height = 1.0
	var clover_t: Array[Transform3D] = []
	var clover_c: Array = []
	for i in range(16):
		var p5: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		var s5: float = rng.randf_range(0.7, 1.4)
		clover_t.append(Transform3D(Basis().scaled(Vector3(s5, s5 * 0.12, s5)), p5 + Vector3(0, skirt_top + 0.03, 0)))
		clover_c.append(DesignTokens.CLOVER.lerp(Color(0.22, 0.55, 0.28), rng.randf()))
	_add_multimesh(clover_mesh, _vertex_color_material(0.0, 0.95), clover_t, clover_c)

	# Dew sparkles: tiny bright dots among the flowers, catching the
	# sun — unshaded so they glint even in shade.
	var dew_mesh := SphereMesh.new()
	dew_mesh.radius = 0.05
	dew_mesh.height = 0.1
	var dew_mat := StandardMaterial3D.new()
	dew_mat.albedo_color = DesignTokens.DEW
	dew_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var dew_t: Array[Transform3D] = []
	for i in range(24):
		var fs: Vector3 = flower_spots[rng.randi_range(0, flower_spots.size() - 1)]
		dew_t.append(Transform3D(Basis(), fs + Vector3(rng.randf_range(-0.4, 0.4), skirt_top + 0.08, rng.randf_range(-0.4, 0.4))))
	_add_multimesh(dew_mesh, dew_mat, dew_t)

	# Stream: a winding brook running down the skirt's left edge from
	# the pond — one ribbon mesh (vertex colors: deeper blue at the
	# banks, bright sparkle in the middle). It sits on the skirt,
	# clear of the field, so it never reads as a pad or a path.
	_build_stream()

	# Butterflies drifting over the meadow (animated in _process).
	_build_butterflies(rng)

	# Bushes: squashed dark-green spheres in pairs (one big + one
	# smaller satellite), so they read as shrubs, not bowling balls.
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.6
	bush_mesh.height = 1.2
	var bush_t: Array[Transform3D] = []
	var bush_c: Array = []
	for i in range(16):
		var p3: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		var s3: float = rng.randf_range(0.8, 1.3)
		var bc: Color = Color(0.2, 0.42, 0.18).lerp(Color(0.3, 0.5, 0.22), rng.randf())
		bush_t.append(Transform3D(Basis().scaled(Vector3(s3, s3 * 0.55, s3)), p3 + Vector3(0, skirt_top + 0.33 * s3, 0)))
		bush_c.append(bc)
		bush_t.append(Transform3D(Basis().scaled(Vector3(s3 * 0.55, s3 * 0.4, s3 * 0.55)), p3 + Vector3(0.5 * s3, skirt_top + 0.22 * s3, 0.2 * s3)))
		bush_c.append(bc * 0.92)
	_add_multimesh(bush_mesh, _vertex_color_material(0.0, 0.95), bush_t, bush_c)

	# Rocks: irregular squashed spheres with random non-uniform
	# scale and yaw — no more gray boxes. Plus two at the pond's rim.
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.3
	rock_mesh.height = 0.6
	var rock_t: Array[Transform3D] = []
	var rock_c: Array = []
	for i in range(14):
		var p4: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		var s4: float = rng.randf_range(0.8, 1.8)
		var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		rock_t.append(Transform3D(yaw.scaled(Vector3(s4, s4 * 0.6, s4 * rng.randf_range(0.7, 1.0))), p4 + Vector3(0, skirt_top + 0.12 * s4, 0)))
		var g: float = rng.randf_range(0.45, 0.65)
		rock_c.append(Color(g, g, g))
	rock_t.append(Transform3D(Basis(Vector3.UP, 0.6).scaled(Vector3(1.1, 0.66, 0.9)), Vector3(-14.4, skirt_top + 0.13, -5.1)))
	rock_c.append(Color(0.55, 0.55, 0.55))
	rock_t.append(Transform3D(Basis(Vector3.UP, 2.1).scaled(Vector3(0.9, 0.54, 0.75)), Vector3(-18.4, skirt_top + 0.11, -8.9)))
	rock_c.append(Color(0.5, 0.5, 0.5))
	# Two big boulders framing the field's far corners, like the
	# reference's smooth grey boulders along the path.
	rock_t.append(Transform3D(Basis(Vector3.UP, 0.4).scaled(Vector3(2.2, 1.3, 1.8)), Vector3(15.5, skirt_top + 0.26, -12.5)))
	rock_c.append(Color(0.58, 0.58, 0.58))
	rock_t.append(Transform3D(Basis(Vector3.UP, 2.6).scaled(Vector3(1.9, 1.15, 1.6)), Vector3(-15.0, skirt_top + 0.23, 12.8)))
	rock_c.append(Color(0.52, 0.52, 0.52))
	_add_multimesh(rock_mesh, _vertex_color_material(0.0, 0.95), rock_t, rock_c)

	# Reference-style props on the skirt ring: wooden fences, torches,
	# mushrooms. Never on the field — they frame the meadow like the
	# reference scene does.
	_build_meadow_props(rng, pond_pos)


## Adds one box (correct per-face normals) to a SurfaceTool.
func _st_box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z),
		center + Vector3(h.x, h.y, -h.z), center + Vector3(-h.x, h.y, -h.z),
		center + Vector3(-h.x, -h.y, h.z), center + Vector3(h.x, -h.y, h.z),
		center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z),
	]
	# Faces as (a, b, c, d, normal) quads, wound counter-clockwise.
	var faces: Array = [
		[4, 5, 6, 7, Vector3(0, 0, 1)], [1, 0, 3, 2, Vector3(0, 0, -1)],
		[3, 7, 6, 2, Vector3(0, 1, 0)], [0, 1, 5, 4, Vector3(0, -1, 0)],
		[1, 2, 6, 5, Vector3(1, 0, 0)], [0, 4, 7, 3, Vector3(-1, 0, 0)],
	]
	for f in faces:
		var n: Vector3 = f[4]
		for tri in [[f[0], f[1], f[2]], [f[0], f[2], f[3]]]:
			for vi in tri:
				st.set_normal(n)
				st.set_color(col)
				st.add_vertex(c[vi])


## Wooden fences along the field's skirt edges, torches at the
## entrance and field corners, mushrooms scattered on the skirt.
## Cost: 1 fence mesh + 2 torch meshes (matte + glow) + 2 mushroom
## MultiMeshes = 5 draw calls.
func _build_meadow_props(rng: RandomNumberGenerator, pond_pos: Vector3) -> void:
	var skirt_top: float = -0.26
	var hw: float = float(cols) * TILE * 0.5 + 1.0
	var hd: float = float(rows) * TILE * 0.5 + 1.0
	# --- fences: runs hugging the field's skirt edges, plus a run
	# along the stream's east bank (between field and river, like the
	# reference's fences beside the water) ---
	var fst := SurfaceTool.new()
	fst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := DesignTokens.FENCE_WOOD
	var runs: Array = [
		[Vector3(-11.0, skirt_top, hd + 1.6), Vector3(1, 0, 0), 11], # south edge
		[Vector3(-12.0, skirt_top, -hd - 1.6), Vector3(1, 0, 0), 10], # north edge
		[Vector3(hw + 1.6, skirt_top, -6.0), Vector3(0, 0, 1), 5], # east edge
		[Vector3(-14.2, skirt_top, -1.0), Vector3(0, 0, 1), 5], # stream bank
	]
	for run in runs:
		var start: Vector3 = run[0]
		var dir: Vector3 = run[1]
		var count: int = run[2]
		for i in range(count):
			var base: Vector3 = start + dir * float(i) * 2.0
			var v: float = rng.randf_range(0.92, 1.06)
			var col := Color(clampf(wood.r * v, 0.0, 1.0), clampf(wood.g * v, 0.0, 1.0), clampf(wood.b * v, 0.0, 1.0))
			# Two posts per segment.
			for end in [0.0, 2.0]:
				var pc: Vector3 = base + dir * end + Vector3(0, 0.38, 0)
				_st_box(fst, pc, Vector3(0.12, 0.76, 0.12), col * 0.85)
			# Two rails.
			for rh in [0.30, 0.58]:
				var rc: Vector3 = base + dir * 1.0 + Vector3(0, rh, 0)
				var sz := Vector3(2.0, 0.09, 0.06) if dir.x != 0.0 else Vector3(0.06, 0.09, 2.0)
				_st_box(fst, rc, sz, col)
	# Wooden signpost by the south fence, like the reference's little
	# sign beside the path: a post + a tilted board.
	var sign_c := Vector3(2.0, skirt_top, hd + 1.6)
	_st_box(fst, sign_c + Vector3(0, 0.45, 0), Vector3(0.12, 0.9, 0.12), wood * 0.85)
	_st_box(fst, sign_c + Vector3(0, 0.95, 0), Vector3(0.9, 0.5, 0.06), wood)
	var fence_mat := StandardMaterial3D.new()
	fence_mat.vertex_color_use_as_albedo = true
	fence_mat.metallic = 0.0
	fence_mat.roughness = 0.9
	var fence_mi := MeshInstance3D.new()
	fence_mi.mesh = fst.commit()
	fence_mi.material_override = fence_mat
	fence_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fence_mi)

	# --- torches: flanking the entrance gate + all four field corners ---
	var torches := Node3D.new()
	add_child(torches)
	var ent: Vector3 = path_world[0]
	var torch_spots: Array = [
		ent + Vector3(0, 0.0, 1.7), ent + Vector3(0, 0.0, -1.7),
		Vector3(-hw - 1.2, skirt_top, hd + 1.2), Vector3(hw + 1.2, skirt_top, -hd - 1.2),
		Vector3(-hw - 1.2, skirt_top, -hd - 1.2), Vector3(hw + 1.2, skirt_top, hd + 1.2),
	]
	for spot in torch_spots:
		var post := MeshInstance3D.new()
		var post_mesh := CylinderMesh.new()
		post_mesh.top_radius = 0.07
		post_mesh.bottom_radius = 0.09
		post_mesh.height = 1.3
		post_mesh.radial_segments = 8
		post.mesh = post_mesh
		post.material_override = Tower.make_material(DesignTokens.TRUNK, 0.0, 0.9)
		post.position = spot + Vector3(0, 0.65, 0)
		torches.add_child(post)
		var flame := MeshInstance3D.new()
		var flame_mesh := SphereMesh.new()
		flame_mesh.radius = 0.22
		flame_mesh.height = 0.55
		flame.mesh = flame_mesh
		# MATTE orange, not emissive: the merge puts emissive parts
		# in the glow group with energy 2.2, which blew the flame
		# out to a white ball under ACES. Matte orange lit by the
		# sun reads as flame; a pale-yellow core gives it a hot
		# center. Both stay in the matte merge group (1 draw call).
		flame.material_override = Tower.make_material(Color(1.0, 0.45, 0.10), 0.0, 0.4, 0.0)
		flame.position = spot + Vector3(0, 1.45, 0)
		flame.scale = Vector3(1.0, 1.3, 1.0)
		torches.add_child(flame)
		var flame_core := MeshInstance3D.new()
		var core_mesh := SphereMesh.new()
		core_mesh.radius = 0.11
		core_mesh.height = 0.28
		flame_core.mesh = core_mesh
		flame_core.material_override = Tower.make_material(Color(1.0, 0.85, 0.40), 0.0, 0.4, 0.0)
		flame_core.position = spot + Vector3(0, 1.42, 0)
		flame_core.scale = Vector3(1.0, 1.3, 1.0)
		torches.add_child(flame_core)
	var merged_t: Dictionary = MeshMerge.merge_groups(torches, [], [], Color(1.0, 0.6, 0.2))
	for key in merged_t:
		var tmi: MeshInstance3D = merged_t[key]
		if tmi != null:
			torches.remove_child(tmi)
			add_child(tmi)
	torches.queue_free()

	# --- mushrooms: red caps + cream stems, scattered on the skirt ---
	var cap_mesh := SphereMesh.new()
	cap_mesh.radius = 0.28
	cap_mesh.height = 0.56
	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.09
	stem_mesh.bottom_radius = 0.11
	stem_mesh.height = 0.28
	stem_mesh.radial_segments = 8
	var cap_t: Array[Transform3D] = []
	var stem_t: Array[Transform3D] = []
	for i in range(14):
		var p: Vector3 = _random_meadow_spot(rng, hw, hd, pond_pos)
		var s: float = rng.randf_range(0.8, 1.5)
		cap_t.append(Transform3D(Basis().scaled(Vector3(s, s * 0.55, s)), p + Vector3(0, skirt_top + 0.28 * s, 0)))
		stem_t.append(Transform3D(Basis().scaled(Vector3.ONE * s), p + Vector3(0, skirt_top + 0.14 * s, 0)))
	_add_multimesh(cap_mesh, DesignTokens.mat(DesignTokens.MUSHROOM_RED, 0.0, 0.7), cap_t)
	_add_multimesh(stem_mesh, DesignTokens.mat(DesignTokens.MUSHROOM_STEM, 0.0, 0.8), stem_t)


## Stream: a real winding brook down the skirt's left edge, flowing
## out of the pond — NOT stacked blue blocks. One smooth Catmull-Rom
## spline sampled densely, built as three ribbons on the skirt, clear
## of the field, never a pad/path:
##   1. sand banks — a wider soft ribbon underneath, fading to grass
##      at its edges, so the water sits in a bed, not on flat grass;
##   2. water — semi-transparent sky blue, deep at the banks, bright
##      sunlit in the middle, gentle width variation along its length;
##   3. foam — thin white ribbons hugging both banks + drifting
##      sparkle dots (animated in _process), so it reads as flowing
##      water at a glance.
func _build_stream() -> void:
	var ctrl: Array = [
		Vector2(-16.5, -6.0), Vector2(-18.5, -2.5), Vector2(-16.8, 1.0),
		Vector2(-18.8, 4.5), Vector2(-17.2, 8.0), Vector2(-15.5, 11.5),
		Vector2(-16.5, 14.5),
	]
	# Catmull-Rom sampling: ~10 samples per segment, smooth curves.
	_stream_pts.clear()
	for i in range(ctrl.size() - 1):
		var p0: Vector2 = ctrl[maxi(i - 1, 0)]
		var p1: Vector2 = ctrl[i]
		var p2: Vector2 = ctrl[i + 1]
		var p3: Vector2 = ctrl[mini(i + 2, ctrl.size() - 1)]
		for k in range(10):
			var t: float = float(k) / 10.0
			var t2: float = t * t
			var t3: float = t2 * t
			var x: float = 0.5 * ((2.0 * p1.x) + (-p0.x + p2.x) * t + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2 + (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3)
			var z: float = 0.5 * ((2.0 * p1.y) + (-p0.y + p2.y) * t + (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * t2 + (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * t3)
			_stream_pts.append(Vector3(x, -0.20, z))
	_stream_pts.append(Vector3(ctrl[ctrl.size() - 1].x, -0.20, ctrl[ctrl.size() - 1].y))
	var n: int = _stream_pts.size()

	# Widths along the spline: gentle variation, wider in the middle.
	# Wide like the reference river (about 2 units across), not a
	# narrow brook — white water needs room to read.
	var widths: Array[float] = []
	for i in range(n):
		widths.append(0.95 + 0.20 * sin(float(i) * 0.35 + 0.8))

	# --- sand banks (under the water, wider, fading to grass) ---
	# 5-point cross-section (outer grass -> sand mix -> sand -> mix ->
	# outer grass): the old 3-point section put a single diagonal
	# crease across each half of the bank, and the color gradient
	# kinked along it — the sawtooth the player saw. Four narrow
	# strips with a smooth gradient have no visible crease. Triangles
	# are wound clockwise viewed from above (see
	# _build_soft_ground_plane).
	var bank := SurfaceTool.new()
	bank.begin(Mesh.PRIMITIVE_TRIANGLES)
	bank.set_normal(Vector3.UP)
	for i in range(n - 1):
		var w0: float = widths[i] + 0.55
		var w1: float = widths[i + 1] + 0.55
		var d0: Vector3 = (_stream_pts[i + 1] - _stream_pts[i]).normalized()
		var d1: Vector3 = (_stream_pts[mini(i + 2, n - 1)] - _stream_pts[i]).normalized()
		var n0 := Vector3(-d0.z, 0.0, d0.x)
		var n1v := Vector3(-d1.z, 0.0, d1.x)
		var y: float = -0.23
		var sand := DesignTokens.SAND
		var grass_edge: Color = DesignTokens.GRASS_OUTER
		var mix_c: Color = grass_edge.lerp(sand, 0.45)
		var offs: Array[float] = [-1.0, -0.55, 0.0, 0.55, 1.0]
		var cols: Array[Color] = [grass_edge, mix_c, sand, mix_c, grass_edge]
		var a_pts: Array[Vector3] = []
		var b_pts: Array[Vector3] = []
		for k in range(5):
			a_pts.append(Vector3(_stream_pts[i].x + n0.x * offs[k] * w0, y, _stream_pts[i].z + n0.z * offs[k] * w0))
			b_pts.append(Vector3(_stream_pts[i + 1].x + n1v.x * offs[k] * w1, y, _stream_pts[i + 1].z + n1v.z * offs[k] * w1))
		for k in range(4):
			_ribbon_tri(bank, a_pts[k + 1], a_pts[k], b_pts[k], cols[k + 1], cols[k], cols[k])
			_ribbon_tri(bank, a_pts[k + 1], b_pts[k], b_pts[k + 1], cols[k + 1], cols[k], cols[k + 1])
	var bank_mat := StandardMaterial3D.new()
	bank_mat.vertex_color_use_as_albedo = true
	bank_mat.metallic = 0.0
	bank_mat.roughness = 0.95
	bank_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var bank_mi := MeshInstance3D.new()
	bank_mi.mesh = bank.commit()
	bank_mi.material_override = bank_mat
	bank_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bank_mi)

	# --- water (semi-transparent, deep at banks, bright in middle) ---
	# Same 5-point cross-section as the banks, so the water's color
	# gradient is smooth instead of creased along a diagonal.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in range(n - 1):
		var d0: Vector3 = (_stream_pts[i + 1] - _stream_pts[i]).normalized()
		var d1: Vector3 = (_stream_pts[mini(i + 2, n - 1)] - _stream_pts[i]).normalized()
		var n0 := Vector3(-d0.z, 0.0, d0.x)
		var n1v := Vector3(-d1.z, 0.0, d1.x)
		var y: float = -0.20
		var sparkle: float = 0.5 + 0.5 * sin(float(i) * 0.9)
		var mid: Color = DesignTokens.STREAM.lerp(Color(0.65, 0.88, 1.0), 0.5 * sparkle)
		var edge: Color = DesignTokens.STREAM * 0.6
		var mid_mix: Color = edge.lerp(mid, 0.55)
		var offs: Array[float] = [-1.0, -0.55, 0.0, 0.55, 1.0]
		var cols: Array[Color] = [edge, mid_mix, mid, mid_mix, edge]
		var a_pts: Array[Vector3] = []
		var b_pts: Array[Vector3] = []
		for k in range(5):
			a_pts.append(Vector3(_stream_pts[i].x + n0.x * offs[k] * widths[i], y, _stream_pts[i].z + n0.z * offs[k] * widths[i]))
			b_pts.append(Vector3(_stream_pts[i + 1].x + n1v.x * offs[k] * widths[i + 1], y, _stream_pts[i + 1].z + n1v.z * offs[k] * widths[i + 1]))
		for k in range(4):
			_ribbon_tri(st, a_pts[k + 1], a_pts[k], b_pts[k], cols[k + 1], cols[k], cols[k])
			_ribbon_tri(st, a_pts[k + 1], b_pts[k], b_pts[k + 1], cols[k + 1], cols[k], cols[k + 1])
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.1
	mat.roughness = 0.12
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.88)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	# --- foam ribbons along both banks (thin white strips) ---
	var foam := SurfaceTool.new()
	foam.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(n - 1):
		var d0: Vector3 = (_stream_pts[i + 1] - _stream_pts[i]).normalized()
		var d1: Vector3 = (_stream_pts[mini(i + 2, n - 1)] - _stream_pts[i]).normalized()
		var n0 := Vector3(-d0.z, 0.0, d0.x)
		var n1v := Vector3(-d1.z, 0.0, d1.x)
		var y: float = -0.185
		for side in [1.0, -1.0]:
			# Wide foam band (the reference river is mostly white
			# water at the banks): from 0.42 inside the edge to just
			# inside the water's edge.
			var w_in0: float = widths[i] - 0.42
			var w_out0: float = widths[i] - 0.06
			var w_in1: float = widths[i + 1] - 0.42
			var w_out1: float = widths[i + 1] - 0.06
			var a_in := Vector3(_stream_pts[i].x + n0.x * w_in0 * side, y, _stream_pts[i].z + n0.z * w_in0 * side)
			var a_out := Vector3(_stream_pts[i].x + n0.x * w_out0 * side, y, _stream_pts[i].z + n0.z * w_out0 * side)
			var b_in := Vector3(_stream_pts[i + 1].x + n1v.x * w_in1 * side, y, _stream_pts[i + 1].z + n1v.z * w_in1 * side)
			var b_out := Vector3(_stream_pts[i + 1].x + n1v.x * w_out1 * side, y, _stream_pts[i + 1].z + n1v.z * w_out1 * side)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(a_in)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(b_in)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(b_out)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(a_in)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(b_out)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(a_out)
	# --- center foam streak: a broken white ribbon down the middle
	# (the reference river is white water through the middle, not
	# just at the banks). Width pinches to almost nothing and widens
	# again along the length, so it reads as rapids, not a line. ---
	for i in range(n - 1):
		var d0: Vector3 = (_stream_pts[i + 1] - _stream_pts[i]).normalized()
		var d1: Vector3 = (_stream_pts[mini(i + 2, n - 1)] - _stream_pts[i]).normalized()
		var n0 := Vector3(-d0.z, 0.0, d0.x)
		var n1v := Vector3(-d1.z, 0.0, d1.x)
		var y: float = -0.182
		var wc0: float = 0.10 + 0.10 * sin(float(i) * 0.7 + 1.0)
		var wc1: float = 0.10 + 0.10 * sin(float(i + 1) * 0.7 + 1.0)
		var a_l := Vector3(_stream_pts[i].x - n0.x * wc0, y, _stream_pts[i].z - n0.z * wc0)
		var a_r := Vector3(_stream_pts[i].x + n0.x * wc0, y, _stream_pts[i].z + n0.z * wc0)
		var b_l := Vector3(_stream_pts[i + 1].x - n1v.x * wc1, y, _stream_pts[i + 1].z - n1v.z * wc1)
		var b_r := Vector3(_stream_pts[i + 1].x + n1v.x * wc1, y, _stream_pts[i + 1].z + n1v.z * wc1)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(a_l)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(b_l)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(b_r)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(a_l)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(b_r)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(a_r)
	var foam_mat := StandardMaterial3D.new()
	foam_mat.vertex_color_use_as_albedo = true
	foam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	foam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foam_mat.albedo_color = Color(1, 1, 1, 0.85)
	foam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var foam_mi := MeshInstance3D.new()
	foam_mi.mesh = foam.commit()
	foam_mi.material_override = foam_mat
	foam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(foam_mi)

	# --- drifting foam sparkles (animated in _process) ---
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.09
	spark_mesh.height = 0.18
	var spark_mat := StandardMaterial3D.new()
	spark_mat.albedo_color = DesignTokens.FOAM
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_stream_mm = MultiMesh.new()
	_stream_mm.transform_format = MultiMesh.TRANSFORM_3D
	_stream_mm.mesh = spark_mesh
	_stream_mm.instance_count = 24
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261128
	for i in range(24):
		_stream_sparkles.append({
			"t": rng.randf(),
			"offset": rng.randf_range(-0.4, 0.4),
			"speed": rng.randf_range(0.008, 0.02),
			"phase": rng.randf_range(0.0, TAU),
		})
	var spark_mmi := MultiMeshInstance3D.new()
	spark_mmi.multimesh = _stream_mm
	spark_mmi.material_override = spark_mat
	spark_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spark_mmi)


## Per-frame stream sparkle drift: foam dots float downstream along
## the spline and loop back — cheap (24 instance transforms).
func _tick_stream(delta: float) -> void:
	if _stream_mm == null or _stream_pts.is_empty():
		return
	for i in range(_stream_sparkles.size()):
		var s: Dictionary = _stream_sparkles[i]
		var t: float = float(s["t"]) + float(s["speed"]) * delta
		if t > 1.0:
			t -= 1.0
		s["t"] = t
		var f: float = t * float(_stream_pts.size() - 1)
		var idx: int = mini(int(f), _stream_pts.size() - 2)
		var frac: float = f - float(idx)
		var p: Vector3 = (_stream_pts[idx] as Vector3).lerp(_stream_pts[idx + 1] as Vector3, frac)
		var dir: Vector3 = ((_stream_pts[idx + 1] as Vector3) - (_stream_pts[idx] as Vector3)).normalized()
		var perp := Vector3(-dir.z, 0.0, dir.x)
		var bob: float = 0.02 * sin(_bfly_time * 2.0 + float(s["phase"]))
		_stream_mm.set_instance_transform(i, Transform3D(Basis(), p + perp * float(s["offset"]) + Vector3(0, 0.03 + bob, 0)))


## Butterflies: 6 of them, each two flat quads (left/right wing) + a
## tiny body, all in 3 MultiMeshes (3 draw calls total). Wing flap and
## wandering are updated per frame in _tick_butterflies().
func _build_butterflies(rng: RandomNumberGenerator) -> void:
	var wing := QuadMesh.new()
	wing.size = Vector2(0.26, 0.18)
	var wing_mat := StandardMaterial3D.new()
	wing_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wing_mat.vertex_color_use_as_albedo = true
	_bfly_wing_l = MultiMesh.new()
	_bfly_wing_l.transform_format = MultiMesh.TRANSFORM_3D
	_bfly_wing_l.use_colors = true
	_bfly_wing_l.mesh = wing
	_bfly_wing_r = MultiMesh.new()
	_bfly_wing_r.transform_format = MultiMesh.TRANSFORM_3D
	_bfly_wing_r.use_colors = true
	_bfly_wing_r.mesh = wing
	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.05
	body_mesh.height = 0.1
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.15, 0.12, 0.10)
	_bfly_body = MultiMesh.new()
	_bfly_body.transform_format = MultiMesh.TRANSFORM_3D
	_bfly_body.mesh = body_mesh
	var wing_cols: Array = [
		Color(1.0, 1.0, 1.0), Color(1.0, 0.88, 0.45), Color(0.55, 0.75, 1.0),
		Color(0.75, 0.6, 1.0), Color(1.0, 0.65, 0.35), Color(1.0, 1.0, 1.0),
	]
	for i in range(6):
		_bfly_wing_l.instance_count = i + 1
		_bfly_wing_r.instance_count = i + 1
		_bfly_body.instance_count = i + 1
		_bfly_wing_l.set_instance_color(i, wing_cols[i])
		_bfly_wing_r.set_instance_color(i, wing_cols[i])
		_butterflies.append({
			"center": Vector3(rng.randf_range(-20.0, 20.0), rng.randf_range(1.4, 2.4), rng.randf_range(-16.0, 16.0)),
			"radius": rng.randf_range(1.5, 3.5),
			"speed": rng.randf_range(0.25, 0.5),
			"phase": rng.randf_range(0.0, TAU),
		})
	var wl := MultiMeshInstance3D.new()
	wl.multimesh = _bfly_wing_l
	wl.material_override = wing_mat
	wl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wl)
	var wr := MultiMeshInstance3D.new()
	wr.multimesh = _bfly_wing_r
	wr.material_override = wing_mat
	wr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wr)
	var bd := MultiMeshInstance3D.new()
	bd.multimesh = _bfly_body
	bd.material_override = body_mat
	bd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bd)


## Per-frame butterfly motion: each one wanders a small loop over the
## meadow while its wings flap. Cheap: 18 instance transforms.
func _tick_butterflies(delta: float) -> void:
	if _bfly_wing_l == null:
		return
	_bfly_time += delta
	var lay := Basis(Vector3.RIGHT, -PI * 0.5) # quad XY -> flat XZ
	for i in range(_butterflies.size()):
		var b: Dictionary = _butterflies[i]
		var center: Vector3 = b["center"]
		var a: float = float(b["phase"]) + _bfly_time * float(b["speed"])
		var r: float = float(b["radius"])
		var pos := center + Vector3(cos(a) * r, sin(_bfly_time * 0.9 + float(b["phase"])) * 0.35, sin(a) * r * 0.7)
		var fwd := Vector3(-sin(a) * r, 0.0, cos(a) * r * 0.7).normalized()
		var yaw := Basis(Vector3.UP, atan2(fwd.x, fwd.z))
		var flap: float = sin(_bfly_time * 9.0 + float(b["phase"]) * 3.0) * 0.85
		var flap_l := Basis(Vector3.FORWARD, flap)
		var flap_r := Basis(Vector3.FORWARD, -flap)
		var off_l: Vector3 = yaw * flap_l * Vector3(-0.13, 0.0, 0.0)
		var off_r: Vector3 = yaw * flap_r * Vector3(0.13, 0.0, 0.0)
		_bfly_wing_l.set_instance_transform(i, Transform3D(yaw * flap_l * lay, pos + off_l))
		_bfly_wing_r.set_instance_transform(i, Transform3D(yaw * flap_r * lay, pos + off_r))
		_bfly_body.set_instance_transform(i, Transform3D(yaw.scaled(Vector3(0.7, 0.7, 2.4)), pos))


func _build_path_ribbon() -> void:
	# Continuous ribbon along the path centerline: 3 vertices per point
	# (left edge / center / right edge), mitered joins at the 90-degree
	# turns, subtle width variation, vertex-color dirt variation along
	# its length, and edges tinted toward grass so the road blends
	# softly into the meadow. Rounded end caps at both ends. One mesh,
	# one draw call — and it replaces 49 separate tile meshes.
	var pts: Array[Vector3] = []
	for w in path_world:
		pts.append(Vector3(w.x, 0.12, w.z))
	var n: int = pts.size()
	if n < 2:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261126
	# Per-point colors: dirt with subtle length variation; edges are
	# tinted toward grass for a soft blend.
	var center_cols: Array[Color] = []
	var edge_cols: Array[Color] = []
	for i in n:
		var v: float = clampf(0.92 + 0.08 * sin(float(i) * 0.9 + 0.4) + rng.randf_range(-0.03, 0.03), 0.88, 1.0)
		var dirt_c := Color(DesignTokens.DIRT.r * v, DesignTokens.DIRT.g * v, DesignTokens.DIRT.b * v)
		center_cols.append(dirt_c)
		edge_cols.append(dirt_c.lerp(DesignTokens.GRASS, 0.6)) # soft edge
	# Mitered cross-sections.
	var lefts: Array[Vector3] = []
	var centers: Array[Vector3] = []
	var rights: Array[Vector3] = []
	for i in n:
		var dir_in: Vector3
		var dir_out: Vector3
		if i == 0:
			dir_in = (pts[1] - pts[0]).normalized()
			dir_out = dir_in
		elif i == n - 1:
			dir_out = (pts[n - 1] - pts[n - 2]).normalized()
			dir_in = dir_out
		else:
			dir_in = (pts[i] - pts[i - 1]).normalized()
			dir_out = (pts[i + 1] - pts[i]).normalized()
		var n_in := Vector3(-dir_in.z, 0.0, dir_in.x)
		var n_out := Vector3(-dir_out.z, 0.0, dir_out.x)
		var miter: Vector3 = (n_in + n_out).normalized()
		var mscale: float = clampf(1.0 / maxf(0.5, miter.dot(n_out)), 1.0, 2.0)
		var half_w: float = 0.95 * (1.0 + 0.05 * sin(float(i) * 1.3 + 0.7)) * mscale
		centers.append(pts[i])
		lefts.append(pts[i] + miter * half_w)
		rights.append(pts[i] - miter * half_w)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in range(n - 1):
		# Left quad (edge-center strip).
		_ribbon_tri(st, lefts[i], centers[i], lefts[i + 1], edge_cols[i], center_cols[i], edge_cols[i + 1])
		_ribbon_tri(st, centers[i], centers[i + 1], lefts[i + 1], center_cols[i], center_cols[i + 1], edge_cols[i + 1])
		# Right quad (center-edge strip).
		_ribbon_tri(st, centers[i], rights[i], centers[i + 1], center_cols[i], edge_cols[i], center_cols[i + 1])
		_ribbon_tri(st, rights[i], rights[i + 1], centers[i + 1], edge_cols[i], edge_cols[i + 1], center_cols[i + 1])
	# Rounded end caps: half-disc fans at the entrance and the core.
	var cap_steps := 6
	for end in [0, 1]:
		var ci: int = 0 if end == 0 else n - 1
		var dir: Vector3
		if end == 0:
			dir = (pts[1] - pts[0]).normalized()
		else:
			dir = (pts[n - 1] - pts[n - 2]).normalized()
		var outward: Vector3 = -dir if end == 0 else dir
		var perp := Vector3(-dir.z, 0.0, dir.x)
		var radius: float = 0.95 * (1.0 + 0.05 * sin(float(ci) * 1.3 + 0.7))
		var arc: Array[Vector3] = []
		for k in range(cap_steps + 1):
			var a: float = -PI * 0.5 + PI * float(k) / float(cap_steps)
			arc.append(centers[ci] + outward * cos(a) * radius + perp * sin(a) * radius)
		for k in range(cap_steps):
			_ribbon_tri(st, centers[ci], arc[k], arc[k + 1], center_cols[ci], edge_cols[ci], edge_cols[ci])
	var ribbon_mat := StandardMaterial3D.new()
	ribbon_mat.vertex_color_use_as_albedo = true
	ribbon_mat.metallic = 0.0
	ribbon_mat.roughness = 0.95
	ribbon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ribbon := MeshInstance3D.new()
	ribbon.mesh = st.commit()
	ribbon.material_override = ribbon_mat
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ribbon)


func _ribbon_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)


func _add_multimesh(mesh: Mesh, material: Material, transforms: Array[Transform3D], colors: Array = []) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	if not colors.is_empty():
		# Per-instance colors ride in COLOR (needs a vertex-color
		# material to multiply the albedo); one draw call either way.
		# NOTE: use_colors must be set BEFORE instance_count —
		# setting it after is rejected and the colors stay white.
		mm.use_colors = true
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		if not colors.is_empty() and i < colors.size():
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


## Vertex-color material (white albedo) for colored MultiMeshes.
func _vertex_color_material(metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color.WHITE
	m.metallic = metallic
	m.roughness = roughness
	return m


func _build_obstacle(kind: String, pos: Vector3, parent: Node3D) -> void:
	match kind:
		"tree":
			var trunk: MeshInstance3D = MeshInstance3D.new()
			var trunk_mesh: CylinderMesh = CylinderMesh.new()
			trunk_mesh.top_radius = 0.18
			trunk_mesh.bottom_radius = 0.25
			trunk_mesh.height = 0.9
			trunk.mesh = trunk_mesh
			trunk.material_override = Tower.make_material(DesignTokens.TRUNK, 0.0, 0.9)
			trunk.position = pos + Vector3(0, 0.45, 0)
			parent.add_child(trunk)
			var canopy: MeshInstance3D = MeshInstance3D.new()
			var canopy_mesh: SphereMesh = SphereMesh.new()
			canopy_mesh.radius = 0.7
			canopy_mesh.height = 1.4
			canopy.mesh = canopy_mesh
			canopy.material_override = Tower.make_material(DesignTokens.CANOPY, 0.0, 0.9)
			canopy.position = pos + Vector3(0, 1.3, 0)
			parent.add_child(canopy)
		"rock":
			var rock: MeshInstance3D = MeshInstance3D.new()
			var rock_mesh: SphereMesh = SphereMesh.new()
			rock_mesh.radius = 0.65
			rock_mesh.height = 1.0
			rock.mesh = rock_mesh
			rock.material_override = Tower.make_material(DesignTokens.ROCK, 0.0, 0.95)
			rock.position = pos + Vector3(0, 0.4, 0)
			rock.scale = Vector3(1.2, 0.8, 1.0)
			parent.add_child(rock)
		"pit":
			var pit: MeshInstance3D = MeshInstance3D.new()
			var pit_mesh: CylinderMesh = CylinderMesh.new()
			pit_mesh.top_radius = 0.75
			pit_mesh.bottom_radius = 0.5
			pit_mesh.height = 0.2
			pit.mesh = pit_mesh
			pit.material_override = Tower.make_material(Color(0.08, 0.07, 0.07), 0.0, 1.0)
			pit.position = pos + Vector3(0, 0.02, 0)
			parent.add_child(pit)
			# Stone rim so the pit reads as a deliberate hole, not a
			# black rendering blob: a flat torus hugging its edge.
			var rim: MeshInstance3D = MeshInstance3D.new()
			var rim_mesh: TorusMesh = TorusMesh.new()
			rim_mesh.inner_radius = 0.72
			rim_mesh.outer_radius = 0.98
			rim.mesh = rim_mesh
			rim.material_override = Tower.make_material(DesignTokens.STONE_DARK, 0.0, 0.9)
			rim.position = pos + Vector3(0, 0.06, 0)
			parent.add_child(rim)
		_:
			var block: MeshInstance3D = MeshInstance3D.new()
			var block_mesh: BoxMesh = BoxMesh.new()
			block_mesh.size = Vector3(1.0, 1.0, 1.0)
			block.mesh = block_mesh
			block.material_override = Tower.make_material(DesignTokens.STONE_DARK, 0.0, 0.9)
			block.position = pos + Vector3(0, 0.5, 0)
			parent.add_child(block)


# ---------------------------------------------------------------- camera

func _build_camera() -> void:
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = ortho_size
	camera.far = 200.0
	add_child(camera)
	# Start framed on the main entrance.
	var ent: Vector3 = path_world[0]
	var center: Vector3 = Vector3.ZERO
	cam_target = ent.lerp(center, 0.35)
	_update_camera()


func _update_camera() -> void:
	var offset: Vector3 = Vector3(1.0, 1.25, 1.0).normalized() * 40.0
	camera.global_position = cam_target + offset
	camera.look_at(cam_target, Vector3.UP)
	camera.size = ortho_size


func _clamp_camera() -> void:
	# Tight pan limits (field half-size + 2): the camera can look
	# just past the field edge, not wander into empty lawn.
	var half_w: float = float(cols) * TILE * 0.5 + 2.0
	var half_h: float = float(rows) * TILE * 0.5 + 2.0
	cam_target.x = clampf(cam_target.x, -half_w, half_w)
	cam_target.z = clampf(cam_target.z, -half_h, half_h)

# ---------------------------------------------------------------- HUD

func _make_button(text: String, primary: bool = false) -> Button:
	var b: Button = Button.new()
	b.add_theme_font_override("font", FONT_KR)
	if primary:
		DesignTokens.style_button_primary(b)
	else:
		DesignTokens.style_button_secondary(b)
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b


func _make_label() -> Label:
	var l: Label = Label.new()
	l.add_theme_font_override("font", FONT_KR)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	return l


## Bold HUD number label (guide ch. 6: combat numbers min 14sp Bold).
func _make_hud_label() -> Label:
	var l: Label = _make_label()
	l.add_theme_font_override("font", FONT_KR_BOLD)
	l.add_theme_font_size_override("font_size", 16)
	return l


func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)

	# Top bar (guide ch. 9/10: surface panel, outline border).
	var top: PanelContainer = PanelContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 44
	top.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 0))
	layer.add_child(top)
	var top_box: HBoxContainer = HBoxContainer.new()
	top_box.add_theme_constant_override("separation", 18)
	top.add_child(top_box)
	_mana_label = _make_hud_label()
	_mana_label.add_theme_color_override("font_color", DesignTokens.MANA)
	_ether_label = _make_hud_label()
	_ether_label.add_theme_color_override("font_color", DesignTokens.ETHER)
	_wave_label = _make_hud_label()
	_lives_label = _make_hud_label()
	top_box.add_child(_mana_label)
	top_box.add_child(_ether_label)
	top_box.add_child(_wave_label)
	top_box.add_child(_lives_label)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_box.add_child(spacer)
	_speed_button = _make_button("속도 x1")
	_speed_button.pressed.connect(_on_speed_pressed)
	top_box.add_child(_speed_button)
	_mute_button = _make_button("🔊 소리")
	_mute_button.pressed.connect(_on_mute_pressed)
	top_box.add_child(_mute_button)

	# Boss HP bar (guide ch. 10.2/12: boss waves add a large HP bar
	# under the HUD). Hidden unless a boss is alive on the field.
	_boss_bar = ProgressBar.new()
	_boss_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_boss_bar.offset_top = 46
	_boss_bar.offset_bottom = 54
	_boss_bar.offset_left = 260
	_boss_bar.offset_right = -260
	_boss_bar.min_value = 0.0
	_boss_bar.max_value = 100.0
	_boss_bar.show_percentage = false
	_boss_bar.add_theme_stylebox_override("background", DesignTokens.stylebox(DesignTokens.BG_DEEP, DesignTokens.OUTLINE, 1, 4))
	_boss_bar.add_theme_stylebox_override("fill", DesignTokens.stylebox(DesignTokens.DANGER, DesignTokens.DANGER, 0, 4))
	_boss_bar.visible = false
	layer.add_child(_boss_bar)

	# Message label.
	_message_label = _make_label()
	_message_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message_label.position = Vector2(-300, 54)
	_message_label.size = Vector2(600, 30)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# NOTE: canvas font SHADOW costs ~1.5 draw calls per character in
	# the Compatibility renderer (measured: a 50-char label = 75
	# draws with shadow vs 1 plain). Use a cheap outline instead
	# (4 draws total, any length) for the same readability.
	_message_label.add_theme_constant_override("outline_size", 4)
	_message_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	layer.add_child(_message_label)

	# Perf overlay (M1 pass criteria: draw calls < 200, FPS 30+ on low-end Android).
	_perf_label = _make_label()
	_perf_label.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_perf_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_perf_label.position = Vector2(-260, 54)
	_perf_label.size = Vector2(250, 30)
	_perf_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_perf_label.add_theme_constant_override("outline_size", 4)
	_perf_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	layer.add_child(_perf_label)

	# Bottom bar: summon / start wave / prep / bench.
	# Height 118: room for the 84px 3D bench previews + name buttons.
	var bottom: PanelContainer = PanelContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -118
	bottom.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE, DesignTokens.OUTLINE, 1, 0))
	layer.add_child(bottom)
	var bottom_box: HBoxContainer = HBoxContainer.new()
	bottom_box.add_theme_constant_override("separation", 10)
	bottom.add_child(bottom_box)
	_summon_button = _make_button("소환 (30 마력석)")
	_summon_button.pressed.connect(_on_summon_pressed)
	bottom_box.add_child(_summon_button)
	_start_button = _make_button("웨이브 시작", true) # primary: brass
	_start_button.pressed.connect(_on_start_wave_pressed)
	bottom_box.add_child(_start_button)
	_prep_label = _make_label()
	bottom_box.add_child(_prep_label)
	_bench_box = HBoxContainer.new()
	_bench_box.add_theme_constant_override("separation", 6)
	bottom_box.add_child(_bench_box)

	# Selection panel (right side, hidden until a tower is selected).
	# Responsive: width follows the viewport (30%, clamped 320-460)
	# and the panel is clipped to it, so it can never spill past the
	# right edge — the old fixed 248px panel let its long fusion
	# buttons overflow off-screen. Re-laid out on window resize.
	_select_panel = PanelContainer.new()
	_select_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_select_panel.clip_contents = true
	_select_panel.visible = false
	_select_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE_STRONG, 1, 12))
	layer.add_child(_select_panel)
	_layout_select_panel()
	get_viewport().size_changed.connect(_layout_select_panel)
	var sel_box: VBoxContainer = VBoxContainer.new()
	sel_box.add_theme_constant_override("separation", 8)
	_select_panel.add_child(sel_box)
	_select_name = _make_label()
	_select_name.add_theme_font_override("font", FONT_KR_BOLD)
	_select_name.add_theme_font_size_override("font_size", 18)
	_select_name.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_select_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sel_box.add_child(_select_name)
	_select_stats = _make_label()
	_select_stats.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_select_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sel_box.add_child(_select_stats)
	_fusion_box = VBoxContainer.new()
	_fusion_box.add_theme_constant_override("separation", 6)
	sel_box.add_child(_fusion_box)
	var sell_btn: Button = _make_button("판매 (+10 마력석)")
	sell_btn.pressed.connect(_on_sell_pressed)
	sel_box.add_child(sell_btn)
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(_deselect)
	sel_box.add_child(close_btn)

	# Win / lose overlay.
	_overlay = CenterContainer.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	layer.add_child(_overlay)
	var over_panel: PanelContainer = PanelContainer.new()
	over_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE_STRONG, 1, 16))
	_overlay.add_child(over_panel)
	var over_box: VBoxContainer = VBoxContainer.new()
	over_box.add_theme_constant_override("separation", 12)
	over_panel.add_child(over_box)
	_overlay_title = _make_label()
	_overlay_title.add_theme_font_override("font", FONT_KR_BOLD)
	_overlay_title.add_theme_font_size_override("font_size", 28)
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	over_box.add_child(_overlay_title)
	_overlay_text = _make_label()
	_overlay_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_text.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	over_box.add_child(_overlay_text)
	var restart_btn: Button = _make_button("다시 시작", true)
	restart_btn.pressed.connect(func() -> void: get_tree().reload_current_scene())
	over_box.add_child(restart_btn)


## Selection-panel geometry: width 30% of the viewport (clamped
## 320-460px), height 66% (clamped 300-620px), anchored to the right
## edge with a 12px margin — fully inside the viewport at any size.
func _layout_select_panel() -> void:
	if _select_panel == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var w: float = clampf(vp.x * 0.30, 320.0, 460.0)
	var h: float = clampf(vp.y * 0.66, 300.0, 620.0)
	_select_panel.offset_left = -w - 12.0
	_select_panel.offset_right = -12.0
	_select_panel.offset_top = -h * 0.5
	_select_panel.offset_bottom = h * 0.5


func _update_hud() -> void:
	if _mana_label == null:
		return
	_mana_label.text = "마력석 %d" % mana
	_ether_label.text = "에테르 %d" % ether
	_wave_label.text = "웨이브 %d / 10" % maxi(wave_index, 1) if wave_index > 0 else "웨이브 - / 10"
	_lives_label.text = "생명 %d" % lives
	# Lives turn danger when low (guide ch. 5 meaning colors).
	_lives_label.add_theme_color_override("font_color", DesignTokens.DANGER if lives <= 5 else DesignTokens.TEXT_PRIMARY)
	# Boss HP bar (ch. 10.2/12): shown while a boss is alive.
	if _boss_bar != null:
		var boss: Enemy = null
		for e in enemies:
			if is_instance_valid(e) and e.alive and bool(e.def.get("isBoss", false)):
				boss = e
				break
		if boss != null:
			_boss_bar.visible = true
			_boss_bar.value = 100.0 * clampf(boss.hp / boss.max_hp, 0.0, 1.0)
		else:
			_boss_bar.visible = false
	if phase == "prep":
		_prep_label.text = "준비 %.0f초" % prep_time_left
	elif phase == "fighting":
		_prep_label.text = "전투 중 — 적 %d" % enemies.size()
	else:
		_prep_label.text = ""
	_summon_button.disabled = mana < int(data.balance.get("summonCost", 30)) or phase == "won" or phase == "lost"
	_start_button.disabled = phase != "prep"
	_start_button.text = "웨이브 시작" if phase == "prep" else ("전투 중" if phase == "fighting" else "—")


func _refresh_bench() -> void:
	if _bench_box == null:
		return
	for child in _bench_box.get_children():
		child.queue_free()
	for i in range(bench.size()):
		var tdef: Dictionary = bench[i]
		var idx: int = i
		# Bench item: live 3D model preview on top, name button below.
		# The model is the identity — same builder as the field tower.
		var item := VBoxContainer.new()
		item.add_theme_constant_override("separation", 2)
		var preview := BenchPreview.new()
		preview.setup(tdef)
		preview.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				_on_bench_pressed(idx))
		item.add_child(preview)
		var b: Button = _make_button(str(tdef.get("name", "?")))
		# Bench button border reads the tower's tier color (ch. 11).
		DesignTokens.style_button(b, DesignTokens.SURFACE,
			DesignTokens.tier_color(int(tdef.get("tier", 1)), str(tdef.get("id", ""))),
			DesignTokens.TEXT_PRIMARY, DesignTokens.SURFACE_RAISED, DesignTokens.BG_FIELD)
		b.pressed.connect(func() -> void: _on_bench_pressed(idx))
		item.add_child(b)
		_bench_box.add_child(item)
	if bench.is_empty():
		var hint: Label = _make_label()
		hint.text = "대기석 비어 있음 — 소환하세요"
		_bench_box.add_child(hint)


func _show_message(text: String) -> void:
	if _message_label == null:
		return
	_message_label.text = text
	_message_timer = 2.5


# ---------------------------------------------------------------- game flow

func _process(delta: float) -> void:
	_tick_butterflies(delta)
	_tick_stream(delta)
	if _perf_label != null:
		var calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var fps: int = int(Performance.get_monitor(Performance.TIME_FPS))
		_perf_label.text = "FPS %d | 드로우콜 %d" % [fps, calls]
	if phase == "won" or phase == "lost":
		_tick_effects(delta)
		return
	if _message_timer > 0.0:
		_message_timer -= delta
		if _message_timer <= 0.0 and _message_label != null:
			_message_label.text = ""
	if phase == "prep":
		prep_time_left -= delta
		if prep_time_left <= 0.0:
			start_wave(0)
		_update_hud()
	elif phase == "fighting":
		_tick_spawns(delta)
		_tick_combat(delta)
		_update_hud()
		if spawn_events.is_empty() and enemies.is_empty():
			_wave_cleared()
	_tick_effects(delta)


func _tick_effects(delta: float) -> void:
	for i in range(_effects.size() - 1, -1, -1):
		var e: Dictionary = _effects[i]
		e["time_left"] = float(e["time_left"]) - delta
		var node: Node3D = e["node"]
		if not is_instance_valid(node):
			_effects.remove_at(i)
			continue
		var frac: float = clampf(float(e["time_left"]) / float(e["max_time"]), 0.0, 1.0)
		var kind: String = str(e.get("kind", "burst"))
		if kind == "burst":
			var s: float = float(e["from_scale"]) + (1.0 - frac) * 1.6
			if bool(e.get("flat", false)):
				node.scale = Vector3(s, s * 0.45, s)
			else:
				node.scale = Vector3.ONE * s
		# "bolt" keeps its length — it only fades.
		if e.has("mat"):
			var mat: StandardMaterial3D = e["mat"]
			var c: Color = mat.albedo_color
			c.a = frac * 0.85
			mat.albedo_color = c
		if float(e["time_left"]) <= 0.0:
			node.queue_free()
			_effects.remove_at(i)


func _tick_spawns(delta: float) -> void:
	spawn_timer += delta
	while not spawn_events.is_empty() and float(spawn_events[0]["time"]) <= spawn_timer:
		var ev: Dictionary = spawn_events.pop_front()
		_spawn_enemy(str(ev["enemyId"]))


func _spawn_enemy(enemy_id: String) -> void:
	var edef: Dictionary = data.enemy(enemy_id)
	if edef.is_empty():
		return
	var hp_scale: float = pow(float(data.balance.get("enemyHpScalePerWave", 1.31)), float(wave_index - 1))
	var enemy: Enemy = Enemy.new()
	enemy.setup(edef, path_world, hp_scale)
	enemy.died.connect(_on_enemy_died)
	add_child(enemy)
	enemy.position = path_world[0]
	enemies.append(enemy)
	if bool(edef.get("isBoss", false)):
		sound.play("boss_spawn")
		_show_message("보스 등장! %s" % str(edef.get("name", "")))


func start_wave(early_bonus: int = -1) -> void:
	if phase != "prep":
		return
	var bonus: int = 0
	if early_bonus < 0:
		# Auto-start at timer end: no bonus. Manual start: early bonus.
		bonus = 0
	else:
		bonus = early_bonus
	if bonus > 0:
		mana += bonus
		_show_message("조기 시작 보너스 +%d 마력석" % bonus)
	wave_index += 1
	phase = "fighting"
	spawn_timer = 0.0
	spawn_events.clear()
	var wdefs: Array = data.waves_for_stage("stage-1")
	var wdef: Dictionary = {}
	for w in wdefs:
		if int(w.get("waveIndex", 0)) == wave_index:
			wdef = w
			break
	for group in wdef.get("spawns", []):
		var delay: float = float(group.get("delay", 0.0))
		var interval: float = float(group.get("interval", 1.0))
		for i in range(int(group.get("count", 0))):
			spawn_events.append({"time": delay + float(i) * interval, "enemyId": str(group.get("enemyId", ""))})
	spawn_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time"]) < float(b["time"]))
	sound.play("wave_start")
	_update_hud()


func _wave_cleared() -> void:
	var bonus: int = int(data.balance.get("clearBonusBase", 14)) + int(data.balance.get("clearBonusPerWave", 2)) * wave_index
	mana += bonus
	sound.play("wave_clear")
	if wave_index >= 10:
		phase = "won"
		sound.play("stage_clear")
		_show_overlay(true, "스테이지 클리어!", "10웨이브를 모두 막아냈습니다. 보너스 +%d 마력석" % bonus)
	else:
		phase = "prep"
		prep_time_left = PREP_SECONDS
		_show_message("웨이브 %d 클리어! 보너스 +%d 마력석" % [wave_index, bonus])
	_update_hud()


func _show_overlay(won: bool, title: String, text: String) -> void:
	_overlay_title.text = title
	_overlay_text.text = text
	_overlay.visible = true


func _on_enemy_died(enemy: Enemy) -> void:
	enemies.erase(enemy)
	kills += 1
	var reward: int = int(enemy.def.get("reward", 1))
	var ether_reward: int = int(enemy.def.get("etherReward", 0))
	mana += reward
	ether += ether_reward
	sound.play_death(bool(enemy.def.get("isBoss", false)), bool(enemy.def.get("flying", false)), str(enemy.def.get("archetype", "basic")))
	_spawn_hit_effect(enemy.global_position + Vector3(0, 0.6, 0), DesignTokens.BRASS_LIGHT, 1.0 if not bool(enemy.def.get("isBoss", false)) else 2.2)
	# Split trait: spawn 2 basic slimes at the same path position.
	if "split" in enemy.def.get("traits", []) and not bool(enemy.def.get("isBoss", false)):
		for i in range(2):
			var edef: Dictionary = data.enemy("e-s1-basic")
			var hp_scale: float = pow(float(data.balance.get("enemyHpScalePerWave", 1.31)), float(wave_index - 1))
			var child: Enemy = Enemy.new()
			child.setup(edef, path_world, hp_scale)
			child.distance = enemy.distance
			child.died.connect(_on_enemy_died)
			add_child(child)
			child.position = enemy.position
			enemies.append(child)
	_update_hud()


func _on_enemy_reached_core(enemy: Enemy) -> void:
	enemies.erase(enemy)
	var loss: int = 5 if bool(enemy.def.get("isBoss", false)) else 1
	lives -= loss
	sound.play("life_lost")
	_show_message("핵이 공격받았다! 생명 -%d" % loss)
	enemy.queue_free()
	if lives <= 0:
		lives = 0
		phase = "lost"
		sound.play("stage_fail")
		_show_overlay(false, "스테이지 실패", "핵이 함락되었습니다. 웨이브 %d에서 패배" % wave_index)
	_update_hud()


# ---------------------------------------------------------------- combat

func _support_multipliers(tower: Tower) -> Vector2:
	# Returns (attack_speed_mult, damage_mult) from nearby support towers.
	var aspd: float = 1.0
	var dmg: float = 1.0
	var tpos: Vector3 = tower.global_position
	for cell in field.keys():
		var other: Tower = field[cell]
		if other == tower:
			continue
		if str(other.def.get("damageType", "")) != "none":
			continue
		var dist_tiles: float = tpos.distance_to(other.global_position) / TILE
		if dist_tiles <= float(other.def.get("range", 2.0)):
			aspd += float(other.def.get("buffAttackSpeed", 0.0))
			dmg += float(other.def.get("buffDamage", 0.0))
	return Vector2(aspd, dmg)


func _tick_combat(delta: float) -> void:
	# Move enemies, check core arrival.
	for i in range(enemies.size() - 1, -1, -1):
		var e: Enemy = enemies[i]
		if not is_instance_valid(e):
			enemies.remove_at(i)
			continue
		if e.reached_core:
			_on_enemy_reached_core(e)
			continue
	# Towers fire.
	for cell in field.keys():
		var tower: Tower = field[cell]
		if not is_instance_valid(tower):
			continue
		var atk_speed: float = float(tower.def.get("attackSpeed", 0.0))
		if atk_speed <= 0.0:
			continue
		tower.cooldown -= delta
		var target: Enemy = _find_target(tower)
		if target != null:
			tower.aim_at(target.global_position)
			if tower.cooldown <= 0.0:
				var mult: Vector2 = _support_multipliers(tower)
				tower.cooldown = 1.0 / (atk_speed * mult.x)
				_fire_tower(tower, target, mult.y)


func _find_target(tower: Tower) -> Enemy:
	var best: Enemy = null
	var best_progress: float = -1.0
	var range_tiles: float = float(tower.def.get("range", 3.0))
	for e in enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		var dist_tiles: float = tower.global_position.distance_to(e.global_position) / TILE
		if dist_tiles > range_tiles:
			continue
		if e.distance > best_progress:
			best_progress = e.distance
			best = e
	return best


func _fire_tower(tower: Tower, target: Enemy, damage_mult: float) -> void:
	tower.flash()
	sound.play_attack(str(tower.def.get("damageType", "physical")))
	var chain: int = int(tower.def.get("chainTargets", 0))
	if chain > 0:
		# Chain lightning: instant hits on the target + nearest others.
		var hits: Array = [target]
		var others: Array = []
		for e in enemies:
			if e != target and is_instance_valid(e) and e.alive:
				others.append(e)
		others.sort_custom(func(a: Enemy, b: Enemy) -> bool: return target.global_position.distance_to(a.global_position) < target.global_position.distance_to(b.global_position))
		for i in range(mini(chain, others.size())):
			hits.append(others[i])
		for h in hits:
			_apply_hit(h, tower, damage_mult, h != target)
		_spawn_hit_effect(target.global_position + Vector3(0, 0.8, 0), DesignTokens.ATTR_SPARK, 0.9, "spark")
		# Lightning arcs: one bolt from the muzzle to every chained target.
		var muzzle_pos: Vector3 = tower.muzzle_world_position()
		for h in hits:
			_spawn_bolt(muzzle_pos, h.global_position + Vector3(0, 0.8, 0))
		return
	var proj: Projectile = Projectile.new()
	proj.setup(tower.muzzle_world_position(), target, float(tower.def.get("damage", 0)) * damage_mult, str(tower.def.get("damageType", "physical")), tower.def, self)
	add_child(proj)


func _apply_hit(enemy: Enemy, tower: Tower, damage_mult: float, chained: bool) -> void:
	var base: float = float(tower.def.get("damage", 0)) * damage_mult
	if chained:
		base *= 0.5
	enemy.take_damage(base, str(tower.def.get("damageType", "physical")), tower.def)


func _on_projectile_hit(proj: Projectile, target: Enemy) -> void:
	if not is_instance_valid(target) or not target.alive:
		return
	var tower_def: Dictionary = proj.attacker_def
	var dmg: float = proj.damage
	# Recompute with the projectile's stored damage (already includes mult).
	target.take_damage(dmg, proj.damage_type, tower_def)
	var color: Color = DesignTokens.element_color(proj.damage_type)
	_spawn_hit_effect(target.global_position + Vector3(0, 0.7, 0), color, 0.55, proj.damage_type)


## Per-element impact burst. Fire: big + long + bright core.
## Frost: pale burst + flat shatter ring. Spark: bright white core +
## fast outer flash. Physical: single burst. Capped at 24 concurrent
## effects so a busy fight cannot blow the draw budget (each burst
## is 1 draw while alive).
func _spawn_hit_effect(pos: Vector3, color: Color, size: float, damage_type: String = "physical") -> void:
	if _effects.size() >= 24:
		return
	match damage_type:
		"fire":
			_spawn_burst(pos, color, size * 1.35, 0.35)
			_spawn_burst(pos, Color(1.0, 0.85, 0.4), size * 0.6, 0.20)
		"frost":
			_spawn_burst(pos, Color(0.75, 0.9, 1.0), size, 0.30)
			_spawn_burst(pos, color, size * 1.5, 0.30, true)
		"spark":
			_spawn_burst(pos, Color(1.0, 0.98, 0.85), size * 0.55, 0.15, false, 3.5)
			_spawn_burst(pos, color, size, 0.22)
		_:
			_spawn_burst(pos, color, size, 0.25)


func _spawn_burst(pos: Vector3, color: Color, size: float, life: float, flat: bool = false, emission: float = 2.0) -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = emission
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.3 * size
	sphere.height = 0.6 * size
	mesh.mesh = sphere
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.position = pos
	add_child(mesh)
	_effects.append({"node": mesh, "time_left": life, "max_time": life, "from_scale": 1.0, "mat": mat, "kind": "burst", "flat": flat})


## Lightning arc between two points: a thin emissive box that only
## fades (it never scales — its length IS the distance). 1 draw.
func _spawn_bolt(from_pos: Vector3, to_pos: Vector3) -> void:
	if _effects.size() >= 24:
		return
	var dist: float = from_pos.distance_to(to_pos)
	if dist < 0.2:
		return
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.98, 0.85, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.95, 0.6)
	mat.emission_energy_multiplier = 3.0
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(0.08, 0.08, 1.0)
	mesh.mesh = box
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	mesh.global_position = (from_pos + to_pos) * 0.5
	mesh.scale = Vector3(1.0, 1.0, dist)
	mesh.look_at(to_pos, Vector3.UP)
	_effects.append({"node": mesh, "time_left": 0.12, "max_time": 0.12, "mat": mat, "kind": "bolt"})


# ---------------------------------------------------------------- summon / bench / placement

func _on_summon_pressed() -> void:
	var cost: int = int(data.balance.get("summonCost", 30))
	if mana < cost:
		_show_message("마력석이 부족합니다")
		return
	mana -= cost
	var ids: Array = data.tier1_ids()
	var picked: String = ids[_rng.randi_range(0, ids.size() - 1)]
	bench.append(data.tower(picked))
	sound.play("summon")
	_show_message("소환! %s (대기석으로)" % str(data.tower(picked).get("name", "?")))
	_refresh_bench()
	_update_hud()


func _on_bench_pressed(idx: int) -> void:
	if idx < 0 or idx >= bench.size():
		return
	if not placing_def.is_empty() and placing_def == bench[idx]:
		_cancel_placing()
		return
	placing_def = bench[idx]
	_deselect()
	_show_message("%s 배치 중 — 빈 패드를 클릭하세요" % str(placing_def.get("name", "?")))
	_show_ghost()
	_update_pad_visibility()


func _cancel_placing() -> void:
	placing_def = {}
	_hide_ghost()
	_update_pad_visibility()


func _show_ghost() -> void:
	_hide_ghost()
	ghost = Node3D.new()
	var cyl: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.7
	mesh.bottom_radius = 0.8
	mesh.height = 1.0
	cyl.mesh = mesh
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(DesignTokens.ETHER, 0.45) # ether ghost
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyl.material_override = mat
	cyl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.add_child(cyl)
	add_child(ghost)


func _update_pad_visibility() -> void:
	# Slot pads are hidden by default (the field reads as a normal
	# map, not a checkerboard) and appear only while placing a tower.
	if _pad_mesh != null:
		_pad_mesh.visible = not placing_def.is_empty()


func _hide_ghost() -> void:
	if ghost != null and is_instance_valid(ghost):
		ghost.queue_free()
	ghost = null


func _place_tower_at(cell: Vector2i) -> bool:
	if placing_def.is_empty():
		return false
	if not is_slot_cell(cell) or field.has(cell):
		_show_message("여기에는 지을 수 없습니다")
		return false
	var tower: Tower = Tower.new()
	tower.setup(placing_def, cell)
	add_child(tower)
	tower.position = cell_to_world(cell)
	field[cell] = tower
	bench.erase(placing_def)
	_cancel_placing()
	sound.play("click")
	_refresh_bench()
	_update_hud()
	return true


# ---------------------------------------------------------------- selection / fusion / sell

func _select_tower(tower: Tower) -> void:
	_deselect()
	selected_tower = tower
	tower.set_selected(true)
	_refresh_selection()
	_select_panel.visible = true


func _deselect() -> void:
	if selected_tower != null and is_instance_valid(selected_tower):
		selected_tower.set_selected(false)
	selected_tower = null
	if _select_panel != null:
		_select_panel.visible = false


func _refresh_selection() -> void:
	if selected_tower == null or _select_name == null:
		return
	var tdef: Dictionary = selected_tower.def
	_select_name.text = "%s (T%d)" % [str(tdef.get("name", "?")), int(tdef.get("tier", 1))]
	_select_stats.text = "공격력 %s · 공격속도 %s · 사거리 %s\n속성 %s · 역할 %s" % [
		str(tdef.get("damage", "-")), str(tdef.get("attackSpeed", "-")),
		str(tdef.get("range", "-")), str(tdef.get("damageType", "-")),
		str(tdef.get("role", "-")),
	]
	for child in _fusion_box.get_children():
		child.queue_free()
	var anchor_id: String = str(tdef.get("id", ""))
	var any_recipe: bool = false
	for recipe in data.recipes_with_ingredient(anchor_id):
		any_recipe = true
		var result_def: Dictionary = data.tower(str(recipe.get("resultId", "")))
		var needs: Array = []
		for ing in recipe.get("ingredients", []):
			var need_id: String = str(ing.get("towerId", ""))
			var need_count: int = int(ing.get("count", 1))
			if need_id == anchor_id:
				need_count -= 1
			if need_count > 0:
				needs.append({"id": need_id, "count": need_count})
		var available: bool = _can_fuse(needs)
		# One-line label: measured in the Compatibility renderer,
		# every extra text line on a Button costs ~3 draw calls
		# (10 two-line buttons pushed the open panel to ~210 draws;
		# one line reads ~180). The requirement stays in the same
		# line in parentheses, with " · 부족" when it is missing —
		# availability is also shown by the ether border / dim state.
		var label_text: String = "융합 → %s" % str(result_def.get("name", "?"))
		if not needs.is_empty():
			var parts: Array = []
			for n in needs:
				parts.append("%s%s" % [str(data.tower(n["id"]).get("name", n["id"])), " x%d" % int(n["count"]) if int(n["count"]) > 1 else ""])
			label_text += " (%s%s)" % [", ".join(parts), " · 부족" if not available else ""]
		var b: Button = _make_button(label_text)
		b.clip_text = true
		b.disabled = not available
		if available:
			# Fusion-ready recipes read ether (guide ch. 10.3).
			DesignTokens.style_button(b, DesignTokens.SURFACE_RAISED, DesignTokens.ETHER,
				DesignTokens.TEXT_PRIMARY, DesignTokens.SURFACE_RAISED, DesignTokens.BG_FIELD)
		var rec: Dictionary = recipe
		b.pressed.connect(func() -> void: _fuse_selected(rec))
		_fusion_box.add_child(b)
	if not any_recipe:
		var none_label: Label = _make_label()
		none_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none_label.text = "이 타워로는 융합할 수 없습니다"
		_fusion_box.add_child(none_label)


func _count_available(tower_id: String) -> int:
	var count: int = 0
	for tdef in bench:
		if str(tdef.get("id", "")) == tower_id:
			count += 1
	for cell in field.keys():
		var t: Tower = field[cell]
		if t != selected_tower and is_instance_valid(t) and str(t.def.get("id", "")) == tower_id:
			count += 1
	return count


func _can_fuse(needs: Array) -> bool:
	for n in needs:
		if _count_available(str(n["id"])) < int(n["count"]):
			return false
	return true


func _fuse_selected(recipe: Dictionary) -> void:
	if selected_tower == null:
		return
	var anchor_id: String = str(selected_tower.def.get("id", ""))
	var needs: Array = []
	for ing in recipe.get("ingredients", []):
		var need_id: String = str(ing.get("towerId", ""))
		var need_count: int = int(ing.get("count", 1))
		if need_id == anchor_id:
			need_count -= 1
		if need_count > 0:
			needs.append({"id": need_id, "count": need_count})
	if not _can_fuse(needs):
		_show_message("재료가 부족합니다")
		return
	# Consume partners: bench first, then field.
	for n in needs:
		var remaining: int = int(n["count"])
		for i in range(bench.size() - 1, -1, -1):
			if remaining <= 0:
				break
			if str(bench[i].get("id", "")) == str(n["id"]):
				bench.remove_at(i)
				remaining -= 1
		if remaining > 0:
			for cell in field.keys():
				if remaining <= 0:
					break
				var t: Tower = field[cell]
				if t != selected_tower and is_instance_valid(t) and str(t.def.get("id", "")) == str(n["id"]):
					field.erase(cell)
					t.queue_free()
					remaining -= 1
	# Upgrade the anchor in place.
	var result_def: Dictionary = data.tower(str(recipe.get("resultId", "")))
	var cell: Vector2i = selected_tower.slot
	var pos: Vector3 = selected_tower.global_position
	selected_tower.queue_free()
	field.erase(cell)
	var upgraded: Tower = Tower.new()
	upgraded.setup(result_def, cell)
	add_child(upgraded)
	upgraded.position = pos
	field[cell] = upgraded
	discovered_recipes[str(recipe.get("resultId", ""))] = true
	sound.play("fusion")
	_spawn_hit_effect(pos + Vector3(0, 1.0, 0), DesignTokens.ETHER_LIGHT, 1.4) # fusion reads ether (ch. 10.3)
	_show_message("융합 성공! %s" % str(result_def.get("name", "?")))
	_select_tower(upgraded)
	_refresh_bench()
	_update_hud()


func _on_sell_pressed() -> void:
	if selected_tower == null:
		return
	var cell: Vector2i = selected_tower.slot
	field.erase(cell)
	selected_tower.queue_free()
	mana += int(data.balance.get("sellRefund", 10))
	_deselect()
	sound.play("click")
	_show_message("판매 완료 (+%d 마력석)" % int(data.balance.get("sellRefund", 10)))
	_update_hud()


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			ortho_size = clampf(ortho_size - 2.0, 12.0, 30.0) # max zoom-out 30, not 40: the field must never shrink to an island in empty lawn
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			ortho_size = clampf(ortho_size + 2.0, 12.0, 30.0)
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pressing = true
				_dragging = false
				_press_pos = mb.position
			else:
				if _pressing and not _dragging:
					_on_click(mb.position)
				_pressing = false
				_dragging = false
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _pressing:
			if mm.position.distance_to(_press_pos) > 8.0:
				_dragging = true
			if _dragging:
				# Pan the camera with the drag.
				var dx: float = -mm.relative.x
				var dy: float = -mm.relative.y
				var scale_f: float = ortho_size / 720.0
				var right: Vector3 = camera.global_transform.basis.x
				var up: Vector3 = camera.global_transform.basis.y
				var move: Vector3 = (right * dx + up * dy) * scale_f
				move.y = 0.0
				cam_target += move
				_clamp_camera()
				_update_camera()
		_update_ghost_hover(mm.position)


func _ray_to_ground(screen_pos: Vector2) -> Vector3:
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var dir: Vector3 = camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return Vector3.INF
	var t: float = -origin.y / dir.y
	if t < 0.0:
		return Vector3.INF
	return origin + dir * t


func _update_ghost_hover(screen_pos: Vector2) -> void:
	if ghost == null or placing_def.is_empty():
		return
	var ground: Vector3 = _ray_to_ground(screen_pos)
	if ground == Vector3.INF:
		ghost.visible = false
		return
	ghost.visible = true
	var cell: Vector2i = world_to_cell(ground)
	if is_slot_cell(cell) and not field.has(cell):
		ghost.global_position = cell_to_world(cell)
	else:
		ghost.global_position = Vector3(ground.x, 0.0, ground.z)


func _on_click(screen_pos: Vector2) -> void:
	if phase == "won" or phase == "lost":
		return
	var ground: Vector3 = _ray_to_ground(screen_pos)
	if ground == Vector3.INF:
		return
	var cell: Vector2i = world_to_cell(ground)
	# Clicked a placed tower? Select it.
	for key in field.keys():
		var t: Tower = field[key]
		if is_instance_valid(t) and t.global_position.distance_to(ground) < 1.1:
			if not placing_def.is_empty():
				return
			_select_tower(t)
			sound.play("click")
			return
	if not placing_def.is_empty():
		_place_tower_at(cell)
		return
	# Clicked empty ground: deselect.
	_deselect()


func _on_speed_pressed() -> void:
	speed_level = speed_level % 3 + 1
	Engine.time_scale = float(speed_level)
	_speed_button.text = "속도 x%d" % speed_level


func _on_mute_pressed() -> void:
	sound.set_muted(not sound.muted)
	_mute_button.text = "🔇 음소거" if sound.muted else "🔊 소리"


func _on_start_wave_pressed() -> void:
	if phase != "prep":
		return
	var bonus: int = mini(8, 2 * int(prep_time_left / 5.0))
	start_wave(bonus)


# ---------------------------------------------------------------- headless smoke-test helpers

## Fast-forwards the battle for testing: places starter towers and
## auto-starts waves. Returns a stats dictionary.
## Static draw-call estimate for the M1 <200 budget, mirroring what
## the perf overlay's RENDER_TOTAL_DRAW_CALLS_IN_FRAME counts: one
## draw per visible mesh surface, plus one more per surface for every
## shadow-casting mesh (the sun's shadow pass re-draws casters).
## Excludes bench-preview SubViewports (their own viewports) and the
## 2D HUD CanvasLayer, so the live overlay reads a little higher.
## Returns {"base": n, "shadow": n, "total": n}.
func estimate_draw_calls() -> Dictionary:
	var base: int = 0
	var shadow: int = 0
	var stack: Array = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.visible and mi.mesh != null:
				var surfaces: int = mi.mesh.get_surface_count()
				base += surfaces
				if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					shadow += surfaces
		elif n is MultiMeshInstance3D:
			var mmi := n as MultiMeshInstance3D
			if mmi.visible and mmi.multimesh != null and mmi.multimesh.mesh != null:
				# A MultiMesh draws all its instances in ONE instanced
				# draw call per surface — do NOT multiply by instance_count.
				var s2: int = mmi.multimesh.mesh.get_surface_count()
				base += s2
				if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					shadow += s2
		elif n is Sprite3D:
			if (n as Sprite3D).visible:
				base += 1
		elif n is Label3D:
			if (n as Label3D).visible:
				base += 1
		for c in n.get_children():
			stack.append(c)
	return {"base": base, "shadow": shadow, "total": base + shadow}


func debug_simulate() -> Dictionary:
	# Place 3 summoned towers on the first free slots.
	for i in range(3):
		if mana < int(data.balance.get("summonCost", 30)):
			break
		_on_summon_pressed()
		if bench.is_empty():
			break
		placing_def = bench[0]
		for y in range(rows):
			var placed: bool = false
			for x in range(cols):
				var cell: Vector2i = Vector2i(x, y)
				if is_slot_cell(cell) and not field.has(cell):
					_place_tower_at(cell)
					placed = true
					break
			if placed:
				break
		_cancel_placing()
	return {"mana": mana, "bench": bench.size(), "field": field.size(), "wave": wave_index, "phase": phase}
