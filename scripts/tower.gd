class_name Tower
extends Node3D
## Multi-part procedural tower models (M1 art pass).
## Each tower id has a DISTINCT readable silhouette built from the 2D
## mockup illustrations (assets t-*.webp): rust clockwork with spring +
## gears, wooden totem, mana crystal cluster, fire brazier, frost
## crystals, spark coil, and tier-2 variants of the same parts.
## 1-A uses a real Blender hero model (tools/build_hero_1a.py ->
## models/tower_1a.obj, smooth lathed body + bevelled gear + helix
## coil); tier 1 (tools/build_heroes_t1.py), tier 2
## (tools/build_heroes_t2.py), tier 3 (tools/build_heroes_t3.py),
## tier 4 (tools/build_heroes_t4.py), tier 5
## (tools/build_heroes_t5.py), tier 6 (tools/build_heroes_t6.py)
## and hidden (tools/build_heroes_hidden.py) are real Blender models
## too, each with a procedural fallback if its .obj is missing.
## (2026-12-02, Lucky Defense worker A: the 8 new towers 2-L/3-I/
## 3-J/4-I/4-J/4-K/5-G/5-H are real Blender models too, from
## tools/build_heroes_new8.py, same split + fallback.)
## (M5: every confirmed tower now has a Blender model; the
## "proposed" towers 3-G/3-H/4-G/5-F stay generic. 4-H/5-E were
## completed 2026-12-03 with dedicated procedural builders
## _build_4h/_build_5e — no Blender model yet, the _hero_body
## attempt stays so a later .obj takes over.)
## Interface stays: `def`, `slot`, `head` rotates to aim, `flash()`,
## `set_selected()`, `hide_label()` (bench preview mode).

# Korean name-label font (Label3D with null font falls back to the
# built-in Latin-only font -> tofu boxes; assign Noto Sans KR explicitly).
const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")

var def: Dictionary = {}
var slot: Vector2i = Vector2i(-1, -1)
var instance_id: int = 0 # stable per-tower id (Battle assigns it); active cooldowns key on it, and fusion transfers it to the upgraded tower
var cooldown: float = 0.0
var head: Node3D = null
var muzzle: Node3D = null
var _flash_timer: float = 0.0
var _flash_mesh: MeshInstance3D = null
var _recoil: float = 0.0 # barrel kick after firing (0..1, decays fast)
var _head_base_pos: Vector3 = Vector3.ZERO # head rest position (recoil returns here)
var _pulse_ring: MeshInstance3D = null # support towers only: expanding buff ring
var _pulse_mat: StandardMaterial3D = null
var _pulse_square: bool = false # true: square outline (tier < 5 buff towers); false: torus ring
static var _pulse_square_tex: Texture2D = null # shared square-outline texture (buff pulse)
var _pulse_timer: float = 1.2 # seconds until the next buff pulse
var _pulse_t: float = -1.0 # >= 0 while a pulse is animating
var _select_ring: MeshInstance3D = null
var _hover_ring: MeshInstance3D = null # thin pale ring while mouse is over the tower
var _is_selected: bool = false
var _bob_phase: float = 0.0
var _muzzle_offset: Vector3 = Vector3(0, 0, 0.95)
var _label: Label3D = null

# Shared material cache: one material per color/params instead of a
# fresh StandardMaterial3D per part (keeps state changes down).
static var _mat_cache: Dictionary = {}

# Per-tower stable ids: every Tower gets a unique instance_id in
# setup() (0 = unassigned; fusion overwrites it with the anchor's id
# afterwards, so a cooldown follows the tower through the upgrade).
# Without this every tower shared id 0 and one shared active cooldown.
static var _next_instance_id: int = 1


static func make_material(color: Color, metallic: float = 0.35, roughness: float = 0.55, emission: float = 0.0) -> StandardMaterial3D:
	var key: String = "%s|%.2f|%.2f|%.2f" % [color.to_html(), metallic, roughness, emission]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m: StandardMaterial3D = DesignTokens.mat(color, metallic, roughness, emission)
	_mat_cache[key] = m
	return m


## Godot's OBJ importer drops the MTL emission (Ke) — every imported
## surface arrives with emission off. The crystal / ice / bolt head
## meshes need their glow back so the merge puts them in the glow
## group: duplicate each surface material, enable emission in its own
## albedo color. Idempotent (skips surfaces that already glow) and
## shared-mesh safe (all towers of the type glow the same way).
static func _boost_hero_emission(mesh: Mesh, energy: float) -> void:
	if mesh == null:
		return
	for si in range(mesh.get_surface_count()):
		var m: StandardMaterial3D = mesh.surface_get_material(si) as StandardMaterial3D
		if m == null or m.emission_enabled:
			continue
		var dup: StandardMaterial3D = m.duplicate() as StandardMaterial3D
		dup.emission_enabled = true
		dup.emission = m.albedo_color
		dup.emission_energy_multiplier = energy
		mesh.surface_set_material(si, dup)


func setup(tower_def: Dictionary, cell: Vector2i) -> void:
	def = tower_def
	slot = cell
	if instance_id == 0:
		instance_id = _next_instance_id
		_next_instance_id += 1
	_build_model()


# ---- part helpers ----

func _mi(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	(parent if parent != null else self).add_child(mi)
	return mi


func _cyl(r_top: float, r_bot: float, h: float, seg: int = 24) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bot
	m.height = h
	m.radial_segments = seg
	return m


func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


## Stepped box: full-width middle + slightly narrower cap boxes top
## and bottom. Once merged it reads as a chamfered edge instead of a
## sharp Lego brick. Same draw cost (merged), 3 parts instead of 1.
func _box_soft(size: Vector3, mat: Material, pos: Vector3, parent: Node3D = null) -> void:
	_mi(_box(size), mat, pos, parent)
	var cap := Vector3(size.x * 0.86, 0.08, size.z * 0.86)
	_mi(_box(cap), mat, pos + Vector3(0, size.y * 0.5 - 0.04, 0), parent)
	_mi(_box(cap), mat, pos + Vector3(0, -size.y * 0.5 + 0.04, 0), parent)


func _sph(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	return m


func _torus(inner: float, outer: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	return m


func _cone(r: float, h: float, seg: int = 24) -> CylinderMesh:
	return _cyl(0.0, r, h, seg)


func _shard(r: float, h: float) -> CylinderMesh:
	# Crystal shard: 5-sided tapered prism.
	return _cyl(r * 0.12, r, h, 5)


func _gear(radius: float, teeth: int, thick: float, mat: Material, pos: Vector3, parent: Node3D = null, facing_x: bool = true) -> Node3D:
	var g := Node3D.new()
	g.position = pos
	(parent if parent != null else self).add_child(g)
	var hub := MeshInstance3D.new()
	hub.mesh = _cyl(radius, radius, thick, 24)
	hub.material_override = mat
	g.add_child(hub)
	for i in range(teeth):
		var a: float = TAU * float(i) / float(teeth)
		var tooth := MeshInstance3D.new()
		tooth.mesh = _box(Vector3(radius * 0.28, thick * 0.9, radius * 0.22))
		tooth.material_override = mat
		tooth.position = Vector3(cos(a) * radius * 1.05, 0, sin(a) * radius * 1.05)
		tooth.rotation.y = -a
		g.add_child(tooth)
	var pin := MeshInstance3D.new()
	pin.mesh = _cyl(radius * 0.3, radius * 0.3, thick * 1.6, 16)
	pin.material_override = mat
	g.add_child(pin)
	if facing_x:
		g.rotation_degrees = Vector3(0, 0, 90)
	return g


func _coil(rings: int, radius: float, tube: float, y0: float, step: float, mat: Material, parent: Node3D = null) -> void:
	for i in range(rings):
		var t := _mi(_torus(radius - tube, radius + tube), mat, Vector3(0, y0 + step * float(i), 0), parent)
		t.rotation_degrees = Vector3(90, 0, 0)


# ---- model build ----

func _build_model() -> void:
	var tier: int = int(def.get("tier", 1))
	var tower_id: String = str(def.get("id", ""))
	var damage_type: String = str(def.get("damageType", "physical"))
	var element: Color = DataLoader.color_from_hex(str(def.get("color", "#8E99A4")))
	var tier_col: Color = DesignTokens.tier_color(tier, tower_id)
	var s: float = 1.0 + 0.14 * float(tier - 1)

	# Stone base pad (dark warm stone; the tier rings sit on it).
	_mi(_cyl(0.72, 0.8, 0.18), make_material(DesignTokens.STONE_DARK, 0.1, 0.9), Vector3(0, 0.09, 0))
	# Brass trim ring on the pad's bottom rim + rivet studs around
	# the pad side (merged into the base matte mesh: no extra draws).
	# Lifts every tower's base, including 1-A and the generics.
	var _trim := _mi(_torus(0.76, 0.84), make_material(DesignTokens.BRASS, 0.8, 0.35), Vector3(0, 0.03, 0))
	_trim.rotation_degrees = Vector3(90, 0, 0)
	for i in range(8):
		var a: float = TAU * float(i) / 8.0
		_mi(_sph(0.035), make_material(DesignTokens.BRASS, 0.8, 0.35), Vector3(cos(a) * 0.79, 0.09, sin(a) * 0.79))

	# Tier rings on the base (guide ch. 11: ring count = tier - 1,
	# ring color = tier color). 1-tier has no rings — it reads as
	# rusted iron instead. Ring radius scales with the tier so the
	# rings stay outside the (also tier-scaled) body.
	for i in range(maxi(tier - 1, 0)):
		_mi(_cyl(0.74 * s, 0.74 * s, 0.05), make_material(tier_col, 0.6, 0.4, 0.4 if tier >= 5 else 0.0), Vector3(0, 0.2 + 0.07 * float(i), 0))

	match tower_id:
		"1-A":
			_build_1a(s, element)
		"1-B":
			_build_1b(s, element)
		"1-C":
			_build_1c(s, element)
		"1-D":
			_build_1d(s, element)
		"1-E":
			_build_1e(s, element)
		"1-F":
			_build_1f(s, element)
		"2-A":
			_build_2a(s, element)
		"2-B":
			_build_2b(s, element)
		"2-C":
			_build_2c(s, element)
		"2-D":
			_build_2d(s, element)
		"2-E":
			_build_2e(s, element)
		"2-F":
			_build_2f(s, element)
		"2-G":
			_build_2g(s, element)
		"2-H":
			_build_2h(s, element)
		"2-I":
			_build_2i(s, element)
		"2-L":
			_build_2l(s, element)
		"3-A":
			_build_3a(s, element)
		"3-B":
			_build_3b(s, element)
		"3-C":
			_build_3c(s, element)
		"3-D":
			_build_3d(s, element)
		"3-E":
			_build_3e(s, element)
		"3-F":
			_build_3f(s, element)
		"3-I":
			_build_3i(s, element)
		"3-J":
			_build_3j(s, element)
		"4-A":
			_build_4a(s, element)
		"4-B":
			_build_4b(s, element)
		"4-C":
			_build_4c(s, element)
		"4-D":
			_build_4d(s, element)
		"4-E":
			_build_4e(s, element)
		"4-F":
			_build_4f(s, element)
		"4-H":
			_build_4h(s, element)
		"4-I":
			_build_4i(s, element)
		"4-J":
			_build_4j(s, element)
		"4-K":
			_build_4k(s, element)
		"5-A":
			_build_5a(s, element)
		"5-B":
			_build_5b(s, element)
		"5-C":
			_build_5c(s, element)
		"5-D":
			_build_5d(s, element)
		"5-E":
			_build_5e(s, element)
		"5-G":
			_build_5g(s, element)
		"5-H":
			_build_5h(s, element)
		"6-A":
			_build_6a(s, element)
		"6-B":
			_build_6b(s, element)
		"6-C":
			_build_6c(s, element)
		"6-D":
			_build_6d(s, element)
		"H-1":
			_build_h1(s, element)
		"H-2":
			_build_h2(s, element)
		"H-3":
			_build_h3(s, element)
		"H-4":
			_build_h4(s, element)
		_:
			_build_generic(s, element, damage_type, tower_id, tier)

	# Muzzle flash (hidden until fired), at the builder's muzzle offset.
	muzzle = Node3D.new()
	muzzle.position = _muzzle_offset
	head.add_child(muzzle)
	_flash_mesh = MeshInstance3D.new()
	_flash_mesh.mesh = _sph(0.22)
	# Ch.82: emission 1.5, not 3.0 — the old 3.0 clipped frost/spark
	# flashes (light element colors) to white.
	_flash_mesh.material_override = make_material(element, 0.0, 0.4, 1.5) # element color flash
	_flash_mesh.visible = false
	muzzle.add_child(_flash_mesh)

	# Selection ring (2026-12-02 HUD frame round): a thick GOLD ring,
	# flat on the ground as a 2:1 ellipse (scale z 0.5 — the floor-ring
	# convention), shown while the tower is selected. Gold + thicker +
	# larger radius so it never reads as the tier rings on the base.
	# BUG FIX: the old code rotated the torus 90 deg about X — but
	# TorusMesh already lies flat in XZ, so the rotation stood the
	# ring up VERTICALLY around the tower instead of laying it on the
	# ground. Rotation removed; scale (1,1,0.5) alone makes the 2:1
	# ground ellipse.
	_select_ring = MeshInstance3D.new()
	_select_ring.mesh = _torus(0.76, 1.0)
	_select_ring.material_override = make_material(DesignTokens.BRASS_LIGHT, 0.0, 0.5, 1.6)
	_select_ring.scale = Vector3(1.0, 1.0, 0.5)
	_select_ring.position = Vector3(0, 0.06, 0)
	_select_ring.visible = false
	_select_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_select_ring)
	# Hover ring (2026-12-02): thin pale ring, same 2:1 ground ellipse,
	# shown while the mouse is over the tower (and it is not selected —
	# the gold selection ring already marks a selected tower).
	_hover_ring = MeshInstance3D.new()
	_hover_ring.mesh = _torus(0.86, 0.93)
	_hover_ring.material_override = make_material(Color(1.0, 1.0, 1.0), 0.0, 0.5, 1.0)
	_hover_ring.scale = Vector3(1.0, 1.0, 0.5)
	_hover_ring.position = Vector3(0, 0.05, 0)
	_hover_ring.visible = false
	_hover_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_hover_ring)

	# Name label above the tower (small, subtle — no tier text badges).
	# Grade-colored (2026-11-30 rarity grades): the name reads in the
	# tower's grade color, like the gallery / bench cards.
	# FIX ROUND 2026-11-26: labels of adjacent towers overlapped
	# ("녹슨 태엽" / "고대 목각" stacked) — the old 64/0.012 type was
	# ~3.5 units wide against 2.0 slot spacing. Smaller type (48 /
	# 0.009, ~1.9 wide) plus a checkerboard Y stagger by slot parity
	# so neighbours never share a label height.
	_label = Label3D.new()
	_label.font = FONT_KR
	_label.text = str(def.get("name", ""))
	_label.font_size = 48
	_label.pixel_size = 0.009
	var _gc: Color = DesignTokens.grade_color_for(def)
	_label.modulate = Color(_gc.r, _gc.g, _gc.b, 0.9)
	_label.outline_size = 8
	_label.outline_modulate = Color(0, 0, 0, 0.9)
	var stagger: float = 0.55 if (slot.x + slot.y) % 2 != 0 else 0.0
	_label.position = Vector3(0, 1.9 * s + stagger, 0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(_label)

	# Draw-call optimization: merge the model's many small parts into
	# at most two meshes per section (matte + glow, vertex colors).
	# The head stays its own node (it rotates to aim, and support
	# towers pulse it); flash mesh, selection ring and name label stay
	# separate. Only the base matte mesh casts a shadow (1 draw).
	# Ch.78 white-tower fix: frost + magic lines blow out to white
	# at the default glow energy 2.2 (light blue/lavender element
	# emission clips to white in the bright meadow). They merge at
	# 1.0 instead — the glow still reads, but the crystal keeps its
	# blue. Every other tower keeps 2.2.
	var glow_e: float = 1.0 if tower_id in ["1-E", "2-C", "2-H", "3-C", "4-C", "5-C", "6-C", "1-C", "2-G", "3-E", "5-D", "6-D"] else 2.2
	var base_merged: Dictionary = MeshMerge.merge_groups(self, [_flash_mesh, _select_ring, _hover_ring], [head], element, glow_e)
	if base_merged["matte"] != null:
		(base_merged["matte"] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var _head_merged: Dictionary = MeshMerge.merge_groups(head, [_flash_mesh], [], element, glow_e)

	# Head rest position for the recoil animation.
	if head != null:
		_head_base_pos = head.position
	# Support towers (damageType "none") emit a slow expanding buff
	# ring so their aura reads even though they never shoot.
	# Created AFTER the merge so it stays its own (animated) node.
	# Shape (2026-12-03, Ch.73): buff towers below the top tier
	# (T5+) pulse a SQUARE outline to their auraRadius (9x9 tiles
	# at radius 4), so the buff area reads in tiles; top-tier buff
	# towers keep the old expanding torus ring.
	if str(def.get("damageType", "")) == "none":
		_pulse_mat = StandardMaterial3D.new()
		_pulse_mat.albedo_color = Color(0.373, 0.839, 0.545, 0.0)
		_pulse_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_pulse_mat.emission_enabled = true
		_pulse_mat.emission = DesignTokens.ATTR_SUPPORT
		_pulse_mat.emission_energy_multiplier = 1.2
		_pulse_ring = MeshInstance3D.new()
		_pulse_square = int(def.get("tier", 0)) < 5
		if _pulse_square:
			var plane := PlaneMesh.new()
			plane.size = Vector2(2.0, 2.0)
			_pulse_ring.mesh = plane
			_pulse_mat.albedo_texture = _pulse_square_texture()
		else:
			_pulse_ring.mesh = _torus(0.42, 0.52)
		_pulse_ring.material_override = _pulse_mat
		# No rotation: TorusMesh already lies flat in XZ, so this ring
		# expands on the GROUND to the buff range (the old 90-deg X
		# rotation stood it up vertically — same bug as the selection
		# ring had; fixed 2026-12-02 with the selection-ring rework).
		# The square plane lies flat in XZ the same way.
		_pulse_ring.position = Vector3(0, 0.09, 0)
		_pulse_ring.visible = false
		_pulse_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_pulse_ring)


func hide_label() -> void:
	if _label != null:
		_label.visible = false


func _new_head(y: float) -> Node3D:
	head = Node3D.new()
	head.position = Vector3(0, y, 0)
	add_child(head)
	return head


func _body_column(mat: Material, s: float, h: float = 0.85, y: float = 0.6) -> void:
	_mi(_cyl(0.42 * s, 0.55 * s, h * s), mat, Vector3(0, y * s, 0))
	# Soft dome cap: the flat cylinder top is the single most
	# "Lego block" read in the old models.
	var dome := _mi(_sph(0.42 * s), mat, Vector3(0, (y + h * 0.5) * s, 0))
	dome.scale = Vector3(1.0, 0.45, 1.0)


## Loads a Blender hero body (models/tower_<id>.obj) as one scaled
## MeshInstance3D. Returns false when the file is missing so the
## caller can fall back to _build_generic. The mesh is merged into
## the matte/glow groups by _build_model afterwards, so a
## multi-material body still costs at most 2 draw calls.
func _hero_body(path: String, s: float) -> bool:
	var hero: Mesh = load(path) as Mesh
	if hero == null:
		return false
	var mi := MeshInstance3D.new()
	mi.mesh = hero
	mi.scale = Vector3.ONE * s
	add_child(mi)
	return true


## Loads a Blender glow part (models/tower_<id>_glow.obj) and boosts
## its emission the way _boost_hero_emission does for the T1-T3 glow
## exports. No-op when the file is missing.
func _hero_glow(path: String, s: float, energy: float) -> void:
	var glow: Mesh = load(path) as Mesh
	if glow == null:
		return
	_boost_hero_emission(glow, energy)
	var gmi := MeshInstance3D.new()
	gmi.mesh = glow
	gmi.scale = Vector3.ONE * s
	add_child(gmi)


# ---- tier 1 (reference: mockup illustrations t-*.webp) ----

func _build_1a(s: float, element: Color) -> void:
	# 녹슨 태엽: real Blender hero model (tools/build_hero_1a.py ->
	# models/tower_1a.obj): lathed rounded body, bevelled gear, true
	# helix spring coil. The rotating head stays procedural (aim /
	# recoil / muzzle flash). Falls back to the old procedural body
	# if the model is missing.
	var rust := make_material(Color(0.42, 0.40, 0.38), 0.25, 0.85)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	var hero: Mesh = load("res://models/tower_1a.obj") as Mesh
	var head_y: float = 1.45 * s
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
		# The Blender coil reaches y 1.43; lift the head so its disc
		# clears the coil instead of intersecting it.
		head_y = 1.52 * s
	else:
		_body_column(rust, s)
		_mi(_cyl(0.56 * s, 0.56 * s, 0.06), make_material(DesignTokens.BRASS_DARK, 0.6, 0.5), Vector3(0, 0.32 * s, 0))
		_mi(_cyl(0.50 * s, 0.50 * s, 0.06), make_material(DesignTokens.BRASS_DARK, 0.6, 0.5), Vector3(0, 0.88 * s, 0))
		# Rivets around the lower band.
		for i in range(4):
			var a: float = TAU * float(i) / 4.0
			_mi(_sph(0.045 * s), brass, Vector3(cos(a) * 0.55 * s, 0.32 * s, sin(a) * 0.55 * s))
		# Side gear (art: big gear on the body flank).
		_gear(0.26 * s, 6, 0.08, brass, Vector3(0.52 * s, 0.6 * s, 0.1 * s))
		# Brass spring coil on top of the body.
		_coil(4, 0.32 * s, 0.05, 1.02 * s, 0.09 * s, brass)
	# Head: top disc + side cannon barrel.
	var h := _new_head(head_y)
	_mi(_cyl(0.45 * s, 0.45 * s, 0.06), rust, Vector3(0, -0.08 * s, 0), h)
	_mi(_box(Vector3(0.22 * s, 0.22 * s, 0.85 * s)), rust, Vector3(0, 0.02 * s, 0.35 * s), h)
	_mi(_sph(0.16 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0.02 * s, 0.8 * s), h)
	_muzzle_offset = Vector3(0, 0.02 * s, 0.95 * s)


func _build_1b(s: float, _element: Color) -> void:
	# 고대 목각: real Blender model (tools/build_heroes_t1.py ->
	# models/tower_1b.obj): flat 8-tooth gear base, bevelled wooden
	# totem pillar, brass bands, cap block. The rotating head (totem
	# face block) stays procedural. Falls back to procedural if missing.
	var wood := make_material(Color(0.45, 0.32, 0.18), 0.05, 0.9)
	var wood_dark := make_material(Color(0.30, 0.20, 0.11), 0.05, 0.9)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	var hero: Mesh = load("res://models/tower_1b.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		# Big gear base (flat).
		_gear(0.62 * s, 8, 0.1, brass, Vector3(0, 0.22 * s, 0), self, false)
		_box_soft(Vector3(0.42 * s, 1.0 * s, 0.42 * s), wood, Vector3(0, 0.78 * s, 0))
		_mi(_box(Vector3(0.5 * s, 0.25 * s, 0.5 * s)), wood_dark, Vector3(0, 0.35 * s, 0))
		_mi(_cyl(0.27 * s, 0.27 * s, 0.07), brass, Vector3(0, 0.5 * s, 0))
		_mi(_cyl(0.27 * s, 0.27 * s, 0.07), brass, Vector3(0, 1.08 * s, 0))
	# Head: totem head block + carved face (brow, eyes, nose, mouth).
	var h := _new_head(1.3 * s)
	_box_soft(Vector3(0.42 * s, 0.38 * s, 0.42 * s), wood, Vector3(0, 0.05 * s, 0), h)
	_mi(_box(Vector3(0.3 * s, 0.07 * s, 0.06)), wood_dark, Vector3(0, 0.2 * s, 0.22 * s), h)
	_mi(_box(Vector3(0.07 * s, 0.1 * s, 0.04)), wood_dark, Vector3(-0.09 * s, 0.12 * s, 0.23 * s), h)
	_mi(_box(Vector3(0.07 * s, 0.1 * s, 0.04)), wood_dark, Vector3(0.09 * s, 0.12 * s, 0.23 * s), h)
	_mi(_box(Vector3(0.06 * s, 0.16 * s, 0.05)), wood_dark, Vector3(0, 0.02 * s, 0.23 * s), h)
	_mi(_box(Vector3(0.16 * s, 0.05 * s, 0.04)), wood_dark, Vector3(0, -0.1 * s, 0.23 * s), h)
	_muzzle_offset = Vector3(0, 0.05 * s, 0.55 * s)


func _build_1c(s: float, element: Color) -> void:
	# 마력 수정: Blender body (stone base, brass studs, front gear)
	# + Blender head (5-shard hexagonal crystal cluster, flat facets).
	# Support tower: no barrel. Falls back to procedural if missing.
	var stone := make_material(Color(0.55, 0.55, 0.58), 0.1, 0.9)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	var cry := make_material(Color(0.25, 0.55, 1.0), 0.1, 0.3, 1.4)
	var hero_body: Mesh = load("res://models/tower_1c_body.obj") as Mesh
	if hero_body != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero_body
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_mi(_box(Vector3(1.05 * s, 0.28 * s, 1.05 * s)), stone, Vector3(0, 0.14 * s, 0))
		for cx in [-0.42, 0.42]:
			for cz in [-0.42, 0.42]:
				_mi(_cyl(0.09 * s, 0.09 * s, 0.3 * s, 12), brass, Vector3(cx * s, 0.3 * s, cz * s))
		var front_gear := _gear(0.2 * s, 7, 0.07, brass, Vector3(0, 0.32 * s, 0.55 * s), self, false)
		front_gear.rotation_degrees = Vector3(90, 0, 0) # face forward (+z)
	# Head: crystal cluster (5 shards, tallest in the middle).
	var h := _new_head(0.42 * s)
	var hero_head: Mesh = load("res://models/tower_1c_head.obj") as Mesh
	if hero_head != null:
		_boost_hero_emission(hero_head, 1.4)
		var hmi := MeshInstance3D.new()
		hmi.mesh = hero_head
		hmi.scale = Vector3.ONE * s
		h.add_child(hmi)
	else:
		var shards: Array = [
			[Vector3(0, 0.55, 0), 0.22, 1.15, 0.0],
			[Vector3(-0.3, 0.4, 0.12), 0.17, 0.85, 12.0],
			[Vector3(0.3, 0.42, 0.1), 0.17, 0.9, -12.0],
			[Vector3(0.1, 0.35, -0.28), 0.14, 0.7, 8.0],
			[Vector3(-0.12, 0.32, -0.26), 0.13, 0.62, -8.0],
		]
		for sd in shards:
			var sh := _mi(_shard(float(sd[1]) * s, float(sd[2]) * s), cry, (sd[0] as Vector3) * s, h)
			sh.rotation_degrees = Vector3(float(sd[3]), 0, float(sd[3]) * 0.5)
	_muzzle_offset = Vector3(0, 1.1 * s, 0)


func _build_1d(s: float, element: Color) -> void:
	# 불씨 정령: Blender body (stone foot, brass ring, lathed brazier
	# bowl with rim, dragon-handle horns). The flame swirl head stays
	# procedural. Falls back to procedural if the model is missing.
	var stone := make_material(DesignTokens.STONE_DARK, 0.1, 0.9)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	var flame := make_material(Color(1.0, 0.48, 0.16), 0.0, 0.4, 2.2)
	var flame_core := make_material(Color(1.0, 0.85, 0.3), 0.0, 0.4, 2.8)
	var hero: Mesh = load("res://models/tower_1d.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_mi(_cyl(0.6 * s, 0.68 * s, 0.3 * s), stone, Vector3(0, 0.15 * s, 0))
		_mi(_torus(0.5 * s, 0.6 * s), brass, Vector3(0, 0.32 * s, 0)).rotation_degrees = Vector3(90, 0, 0)
		_mi(_cyl(0.55 * s, 0.34 * s, 0.35 * s), brass, Vector3(0, 0.5 * s, 0))
		_mi(_torus(0.48 * s, 0.58 * s), make_material(DesignTokens.BRASS_DARK, 0.7, 0.4), Vector3(0, 0.68 * s, 0)).rotation_degrees = Vector3(90, 0, 0)
		# Dragon-handle horns on both sides.
		for side in [-1.0, 1.0]:
			var horn := _mi(_cone(0.09 * s, 0.3 * s, 12), brass, Vector3(0.62 * side * s, 0.62 * s, 0))
			horn.rotation_degrees = Vector3(0, 0, -35.0 * side)
	# Head: flame swirl (3 stacked cones + bright core).
	var h := _new_head(0.7 * s)
	_mi(_cone(0.3 * s, 0.7 * s), flame, Vector3(0, 0.35 * s, 0), h)
	_mi(_cone(0.2 * s, 0.5 * s), flame, Vector3(0, 0.7 * s, 0), h)
	_mi(_sph(0.12 * s), flame_core, Vector3(0, 0.95 * s, 0), h)
	_muzzle_offset = Vector3(0, 1.0 * s, 0)


func _build_1e(s: float, element: Color) -> void:
	# 서리 정령: Blender body (frosty pedestal + pale top slab) +
	# Blender head (5-shard ice cluster, flat facets). The mist ring
	# stays procedural (transparent, never merged). Support tower.
	var frost_stone := make_material(Color(0.62, 0.68, 0.72), 0.05, 0.9)
	var ice := make_material(Color(0.25, 0.55, 1.0), 0.05, 0.25, 1.0)
	var mist := make_material(Color(0.55, 0.75, 1.0, 0.4), 0.0, 0.6, 0.3)
	var hero_body: Mesh = load("res://models/tower_1e_body.obj") as Mesh
	if hero_body != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero_body
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_mi(_box(Vector3(0.9 * s, 0.5 * s, 0.9 * s)), frost_stone, Vector3(0, 0.25 * s, 0))
		_mi(_box(Vector3(0.96 * s, 0.07 * s, 0.96 * s)), make_material(Color(0.35, 0.65, 1.0), 0.0, 0.5), Vector3(0, 0.52 * s, 0))
	_mi(_torus(0.55 * s, 0.75 * s), mist, Vector3(0, 0.1 * s, 0)).rotation_degrees = Vector3(90, 0, 0)
	# Head: floating ice cluster (5 shards, tallest in the middle).
	var h := _new_head(0.8 * s)
	var hero_head: Mesh = load("res://models/tower_1e_head.obj") as Mesh
	if hero_head != null:
		_boost_hero_emission(hero_head, 1.0)
		var hmi := MeshInstance3D.new()
		hmi.mesh = hero_head
		hmi.scale = Vector3.ONE * s
		h.add_child(hmi)
	else:
		var shards: Array = [
			[Vector3(0, 0.5, 0), 0.2, 1.05, 0.0],
			[Vector3(-0.28, 0.35, 0.1), 0.15, 0.75, 14.0],
			[Vector3(0.28, 0.38, 0.08), 0.15, 0.8, -14.0],
			[Vector3(0.08, 0.3, -0.26), 0.12, 0.6, 10.0],
			[Vector3(-0.1, 0.28, -0.24), 0.11, 0.55, -10.0],
		]
		for sd in shards:
			var sh := _mi(_shard(float(sd[1]) * s, float(sd[2]) * s), ice, (sd[0] as Vector3) * s, h)
			sh.rotation_degrees = Vector3(float(sd[3]), 0, float(sd[3]) * 0.5)
	_muzzle_offset = Vector3(0, 0.95 * s, 0)


func _build_1f(s: float, _element: Color) -> void:
	# 스파크 정령: Blender body (copper helix coil + brass rod) +
	# Blender head (bevelled zigzag lightning bolt + tip spark).
	var copper := make_material(DesignTokens.COPPER, 0.8, 0.35)
	var bolt := make_material(Color(1.0, 0.85, 0.24), 0.1, 0.3, 2.6)
	var hero_body: Mesh = load("res://models/tower_1f_body.obj") as Mesh
	if hero_body != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero_body
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_coil(3, 0.5 * s, 0.07, 0.25 * s, 0.2 * s, copper)
		_mi(_cyl(0.1 * s, 0.1 * s, 0.8 * s, 8), make_material(DesignTokens.BRASS, 0.8, 0.35), Vector3(0, 0.5 * s, 0))
	# Head: zigzag lightning bolt (3 boxes) + tip spark.
	var h := _new_head(1.0 * s)
	var hero_head: Mesh = load("res://models/tower_1f_head.obj") as Mesh
	if hero_head != null:
		_boost_hero_emission(hero_head, 2.6)
		var hmi := MeshInstance3D.new()
		hmi.mesh = hero_head
		hmi.scale = Vector3.ONE * s
		h.add_child(hmi)
	else:
		var b1 := _mi(_box(Vector3(0.14 * s, 0.7 * s, 0.06 * s)), bolt, Vector3(0.1 * s, 0.35 * s, 0), h)
		b1.rotation_degrees = Vector3(0, 0, 25)
		var b2 := _mi(_box(Vector3(0.14 * s, 0.6 * s, 0.06 * s)), bolt, Vector3(-0.08 * s, 0.85 * s, 0), h)
		b2.rotation_degrees = Vector3(0, 0, -30)
		var b3 := _mi(_box(Vector3(0.12 * s, 0.5 * s, 0.06 * s)), bolt, Vector3(0.05 * s, 1.25 * s, 0), h)
		b3.rotation_degrees = Vector3(0, 0, 20)
		_mi(_sph(0.1 * s), bolt, Vector3(0.1 * s, 1.5 * s, 0), h)
	_muzzle_offset = Vector3(0, 1.5 * s, 0)


# ---- tier 2 (variants of the tier-1 part builders) ----

func _build_2a(s: float, element: Color) -> void:
	# 태엽 연사포: real Blender model (tools/build_heroes_t2.py ->
	# models/tower_2a.obj): bigger lathed rust body, TWO flank gears,
	# double coil, rivet band. The double-barrel head stays
	# procedural. Falls back to procedural if the model is missing.
	var rust := make_material(Color(0.42, 0.40, 0.38), 0.25, 0.85)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	var hero: Mesh = load("res://models/tower_2a.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_body_column(rust, s)
		_gear(0.3 * s, 6, 0.09, brass, Vector3(0.55 * s, 0.6 * s, 0.1 * s))
		_coil(2, 0.3 * s, 0.05, 1.05 * s, 0.09 * s, brass)
	var h := _new_head(1.35 * s)
	for x in [-0.16, 0.16]:
		_mi(_box(Vector3(0.18 * s, 0.18 * s, 0.9 * s)), rust, Vector3(x * s, 0, 0.35 * s), h)
		_mi(_sph(0.12 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(x * s, 0, 0.82 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.95 * s)


func _build_2b(s: float, _element: Color) -> void:
	# 화염 방사기: real Blender model (tools/build_heroes_t2.py ->
	# models/tower_2b.obj): copper lathed body, brass rings, side
	# fuel tank with feed pipe, brazier rim. The nozzle head stays
	# procedural. Falls back to procedural if the model is missing.
	var copper := make_material(DesignTokens.COPPER, 0.75, 0.45)
	var flame := make_material(Color(1.0, 0.48, 0.16), 0.0, 0.4, 2.2)
	var hero: Mesh = load("res://models/tower_2b.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_body_column(copper, s)
		_mi(_cyl(0.5 * s, 0.5 * s, 0.06), make_material(DesignTokens.BRASS_DARK, 0.6, 0.5), Vector3(0, 0.9 * s, 0))
	var h := _new_head(1.1 * s)
	var nozzle := _mi(_cyl(0.34 * s, 0.16 * s, 0.7 * s), copper, Vector3(0, 0, 0.4 * s), h)
	nozzle.rotation_degrees = Vector3(90, 0, 0)
	_mi(_cone(0.16 * s, 0.4 * s), flame, Vector3(0, 0, 0.85 * s), h).rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0, 0.95 * s)


func _build_2c(s: float, _element: Color) -> void:
	# 냉각 분사기: real Blender model (tools/build_heroes_t2.py ->
	# models/tower_2c.obj): brass lathed body, frost ring, coolant
	# tank with ice shard. The nozzle head stays procedural. Falls
	# back to procedural if the model is missing.
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	var ice := make_material(Color(0.25, 0.55, 1.0), 0.05, 0.25, 1.0)
	var hero: Mesh = load("res://models/tower_2c.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_body_column(brass, s)
	var h := _new_head(1.1 * s)
	var nozzle := _mi(_cyl(0.2 * s, 0.12 * s, 0.7 * s), brass, Vector3(0, 0, 0.4 * s), h)
	nozzle.rotation_degrees = Vector3(90, 0, 0)
	var sh := _mi(_shard(0.16 * s, 0.5 * s), ice, Vector3(0, 0.35 * s, 0.1 * s), h)
	sh.rotation_degrees = Vector3(15, 0, 0)
	_muzzle_offset = Vector3(0, 0.1 * s, 0.85 * s)


func _build_2d(s: float, _element: Color) -> void:
	# 목각 수호병: real Blender model (tools/build_heroes_t2.py ->
	# models/tower_2d.obj): bigger totem pillar, 10-tooth gear base,
	# round shield on the front, spear on the flank. The totem-face
	# head stays procedural. Falls back to procedural if missing.
	var wood := make_material(Color(0.45, 0.32, 0.18), 0.05, 0.9)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	var hero: Mesh = load("res://models/tower_2d.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_box_soft(Vector3(0.44 * s, 1.0 * s, 0.44 * s), wood, Vector3(0, 0.78 * s, 0))
		_mi(_cyl(0.28 * s, 0.28 * s, 0.07), brass, Vector3(0, 1.08 * s, 0))
		var shield := _mi(_cyl(0.42 * s, 0.42 * s, 0.06), brass, Vector3(0, 0.75 * s, 0.28 * s))
		shield.rotation_degrees = Vector3(90, 0, 0)
		_mi(_cyl(0.12 * s, 0.12 * s, 0.06), make_material(DesignTokens.BRASS_DARK, 0.6, 0.5), Vector3(0, 0.75 * s, 0.33 * s)).rotation_degrees = Vector3(90, 0, 0)
		_mi(_cyl(0.05 * s, 0.05 * s, 1.3 * s, 12), wood, Vector3(0.5 * s, 0.8 * s, -0.1 * s))
	var h := _new_head(1.3 * s)
	_box_soft(Vector3(0.4 * s, 0.34 * s, 0.4 * s), wood, Vector3(0, 0.05 * s, 0), h)
	_mi(_cone(0.08 * s, 0.25 * s, 8), brass, Vector3(0, 0.32 * s, 0), h)
	_muzzle_offset = Vector3(0, 0.05 * s, 0.55 * s)


func _build_2e(s: float, _element: Color) -> void:
	# 전격 철퇴병: real Blender model (tools/build_heroes_t2.py ->
	# models/tower_2e.obj): dark iron lathed column, riveted copper
	# bands, heavy foot, top socket. The spiked-mace head stays
	# procedural. Falls back to procedural if the model is missing.
	var iron := make_material(Color(0.35, 0.36, 0.4), 0.5, 0.5)
	var bolt := make_material(Color(1.0, 0.85, 0.24), 0.1, 0.3, 2.4)
	var hero: Mesh = load("res://models/tower_2e.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_body_column(iron, s)
	var h := _new_head(1.1 * s)
	_mi(_cyl(0.07 * s, 0.07 * s, 0.8 * s, 12), iron, Vector3(0, 0, 0.35 * s), h).rotation_degrees = Vector3(90, 0, 0)
	_mi(_sph(0.24 * s), iron, Vector3(0, 0, 0.8 * s), h)
	for i in range(6):
		var a: float = TAU * float(i) / 6.0
		var spike := _mi(_cone(0.06 * s, 0.22 * s, 8), iron, Vector3(cos(a) * 0.24 * s, 0, 0.8 * s + sin(a) * 0.24 * s), h)
		spike.rotation_degrees = Vector3(90.0 * sin(a), 0, -90.0 * cos(a))
	_mi(_sph(0.1 * s), bolt, Vector3(0, 0.28 * s, 0.8 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.95 * s)


func _build_2f(s: float, _element: Color) -> void:
	# 마그마 토템: real Blender models (tools/build_heroes_t2.py ->
	# models/tower_2f.obj: stone totem + dragon horns;
	# models/tower_2f_lava.obj: glowing lava cracks — separate file
	# so only the lava gets the emission boost). The lava-disc head
	# stays procedural. Falls back to procedural if missing.
	var stone := make_material(Color(0.3, 0.28, 0.26), 0.1, 0.9)
	var lava := make_material(Color(1.0, 0.35, 0.1), 0.0, 0.4, 2.0)
	var hero: Mesh = load("res://models/tower_2f.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
		var lava_mesh: Mesh = load("res://models/tower_2f_lava.obj") as Mesh
		if lava_mesh != null:
			_boost_hero_emission(lava_mesh, 2.0)
			var lmi := MeshInstance3D.new()
			lmi.mesh = lava_mesh
			lmi.scale = Vector3.ONE * s
			add_child(lmi)
	else:
		_box_soft(Vector3(0.5 * s, 1.0 * s, 0.5 * s), stone, Vector3(0, 0.75 * s, 0))
		for i in range(3):
			var crack := _mi(_box(Vector3(0.06 * s, 0.5 * s, 0.02)), lava, Vector3(-0.15 * s + 0.15 * s * float(i), 0.75 * s, 0.26 * s))
			crack.rotation_degrees = Vector3(0, 0, 12.0 * float(i - 1))
	var h := _new_head(1.3 * s)
	_mi(_cyl(0.42 * s, 0.42 * s, 0.08), lava, Vector3(0, 0.05 * s, 0), h)
	_mi(_cone(0.2 * s, 0.4 * s, 12), stone, Vector3(0, 0.3 * s, 0), h)
	_muzzle_offset = Vector3(0, 0.3 * s, 0)


func _build_2g(s: float, element: Color) -> void:
	# 마력 증폭탑: Blender body (stone base, brass studs, front gear)
	# + Blender head (taller 3-shard crystal cluster, flat facets).
	# Support tower: no barrel. Falls back to procedural if missing.
	var cry := make_material(Color(0.25, 0.55, 1.0), 0.1, 0.3, 1.4)
	var hero: Mesh = load("res://models/tower_2g.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_mi(_box(Vector3(1.0 * s, 0.25 * s, 1.0 * s)), make_material(Color(0.55, 0.55, 0.58), 0.1, 0.9), Vector3(0, 0.12 * s, 0))
	var h := _new_head(0.4 * s)
	var hero_head: Mesh = load("res://models/tower_2g_head.obj") as Mesh
	if hero_head != null:
		_boost_hero_emission(hero_head, 1.4)
		var hmi := MeshInstance3D.new()
		hmi.mesh = hero_head
		hmi.scale = Vector3.ONE * s
		h.add_child(hmi)
	else:
		_mi(_shard(0.24 * s, 1.3 * s), cry, Vector3(0, 0.65 * s, 0), h)
		_mi(_shard(0.14 * s, 0.8 * s), cry, Vector3(-0.3 * s, 0.4 * s, 0.12 * s), h)
		_mi(_shard(0.14 * s, 0.85 * s), cry, Vector3(0.3 * s, 0.42 * s, 0.1 * s), h)
	var halo1 := _mi(_torus(0.5 * s, 0.58 * s), make_material(element, 0.2, 0.4, 0.8), Vector3(0, 0.6 * s, 0), h)
	halo1.rotation_degrees = Vector3(90, 0, 0)
	var halo2 := _mi(_torus(0.62 * s, 0.7 * s), make_material(element, 0.2, 0.4, 0.6), Vector3(0, 0.9 * s, 0), h)
	halo2.rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 1.3 * s, 0)


func _build_2h(s: float, _element: Color) -> void:
	# 빙결 수정탑: Blender body (frost pedestal + snow cap + ice
	# ring) + Blender head (bigger 3-shard ice cluster, flat facets).
	# Falls back to procedural if the model is missing.
	var ice := make_material(Color(0.25, 0.55, 1.0), 0.05, 0.25, 1.0)
	var hero: Mesh = load("res://models/tower_2h.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_mi(_box(Vector3(0.95 * s, 0.55 * s, 0.95 * s)), make_material(Color(0.62, 0.68, 0.72), 0.05, 0.9), Vector3(0, 0.27 * s, 0))
		_mi(_cyl(0.5 * s, 0.5 * s, 0.06), make_material(Color(0.35, 0.65, 1.0), 0.0, 0.5), Vector3(0, 0.56 * s, 0))
	var h := _new_head(0.6 * s)
	var hero_head: Mesh = load("res://models/tower_2h_head.obj") as Mesh
	if hero_head != null:
		_boost_hero_emission(hero_head, 1.0)
		var hmi := MeshInstance3D.new()
		hmi.mesh = hero_head
		hmi.scale = Vector3.ONE * s
		h.add_child(hmi)
	else:
		_mi(_shard(0.22 * s, 1.2 * s), ice, Vector3(0, 0.6 * s, 0), h)
		_mi(_shard(0.15 * s, 0.85 * s), ice, Vector3(-0.3 * s, 0.42 * s, 0.1 * s), h)
		_mi(_shard(0.15 * s, 0.9 * s), ice, Vector3(0.3 * s, 0.45 * s, 0.08 * s), h)
	_muzzle_offset = Vector3(0, 1.2 * s, 0)


func _build_2i(s: float, _element: Color) -> void:
	# 과충전 피뢰침: Blender body (taller copper coil + brass rod +
	# base disc + stone insulator rings) + Blender head (bigger
	# zigzag bolt + tip spark + 3 orbiting spark orbs). Falls back
	# to procedural if the model is missing.
	var copper := make_material(DesignTokens.COPPER, 0.8, 0.35)
	var bolt := make_material(Color(1.0, 0.85, 0.24), 0.1, 0.3, 2.6)
	var hero: Mesh = load("res://models/tower_2i.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_coil(4, 0.45 * s, 0.06, 0.25 * s, 0.2 * s, copper)
		_mi(_cyl(0.08 * s, 0.08 * s, 1.2 * s, 12), make_material(DesignTokens.BRASS, 0.8, 0.35), Vector3(0, 0.9 * s, 0))
	var h := _new_head(1.5 * s)
	var hero_head: Mesh = load("res://models/tower_2i_head.obj") as Mesh
	if hero_head != null:
		_boost_hero_emission(hero_head, 2.6)
		var hmi := MeshInstance3D.new()
		hmi.mesh = hero_head
		hmi.scale = Vector3.ONE * s
		h.add_child(hmi)
	else:
		var b1 := _mi(_box(Vector3(0.12 * s, 0.55 * s, 0.05 * s)), bolt, Vector3(0.08 * s, 0.28 * s, 0), h)
		b1.rotation_degrees = Vector3(0, 0, 25)
		var b2 := _mi(_box(Vector3(0.12 * s, 0.45 * s, 0.05 * s)), bolt, Vector3(-0.06 * s, 0.68 * s, 0), h)
		b2.rotation_degrees = Vector3(0, 0, -30)
		for i in range(3):
			var a: float = TAU * float(i) / 3.0
			_mi(_sph(0.07 * s), bolt, Vector3(cos(a) * 0.4 * s, 0.4 * s, sin(a) * 0.4 * s), h)
	_muzzle_offset = Vector3(0, 0.9 * s, 0)


# ---- tier 3 (real Blender models; procedural fallback per tower) ----

func _build_3a(s: float, element: Color) -> void:
	# 개틀링 발리스타: Blender body (heavy rust clockwork + wooden
	# ballista cheeks, big flank gear, forward limbs + bow bar, ammo
	# box). Head: 3-barrel gatling cluster (procedural, spins with
	# aim). Falls back to procedural if the model is missing.
	var rust := make_material(Color(0.42, 0.40, 0.38), 0.25, 0.85)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	var hero: Mesh = load("res://models/tower_3a.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_body_column(rust, s, 1.0, 0.7)
		_gear(0.38 * s, 10, 0.1, brass, Vector3(0.68 * s, 0.7 * s, 0.1 * s))
		_coil(2, 0.2 * s, 0.04, 1.12 * s, 0.09 * s, brass)
	var h := _new_head(1.35 * s)
	_mi(_cyl(0.3 * s, 0.3 * s, 0.25 * s), rust, Vector3(0, 0, 0.1 * s), h)
	for a in [0.0, 120.0, 240.0]:
		var rad: float = deg_to_rad(a)
		var bx: float = cos(rad) * 0.16 * s
		var by: float = sin(rad) * 0.16 * s
		_mi(_box(Vector3(0.13 * s, 0.13 * s, 0.9 * s)), rust, Vector3(bx, by, 0.45 * s), h)
		_mi(_sph(0.09 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(bx, by, 0.9 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.95 * s)


func _build_3b(s: float, _element: Color) -> void:
	# 플라즈마 용광로: Blender body (wide stone/brass furnace,
	# chimney, feed pipes, horns) + Blender glow (plasma core window
	# + vent slits, emission-boosted). Head: big nozzle + flame cone
	# (procedural). Falls back to procedural if missing.
	var stone := make_material(DesignTokens.STONE_DARK, 0.1, 0.9)
	var copper := make_material(DesignTokens.COPPER, 0.75, 0.45)
	var flame := make_material(Color(1.0, 0.48, 0.16), 0.0, 0.4, 2.2)
	var hero: Mesh = load("res://models/tower_3b.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
		var glow: Mesh = load("res://models/tower_3b_glow.obj") as Mesh
		if glow != null:
			_boost_hero_emission(glow, 2.2)
			var gmi := MeshInstance3D.new()
			gmi.mesh = glow
			gmi.scale = Vector3.ONE * s
			add_child(gmi)
	else:
		_body_column(stone, s, 1.0, 0.7)
		_mi(_cyl(0.6 * s, 0.6 * s, 0.06), make_material(DesignTokens.BRASS_DARK, 0.6, 0.5), Vector3(0, 1.0 * s, 0))
		_mi(_sph(0.35 * s), flame, Vector3(0, 0.78 * s, 0.48 * s))
	var h := _new_head(1.25 * s)
	var nozzle := _mi(_cyl(0.4 * s, 0.2 * s, 0.8 * s), copper, Vector3(0, 0, 0.45 * s), h)
	nozzle.rotation_degrees = Vector3(90, 0, 0)
	_mi(_cone(0.2 * s, 0.5 * s), flame, Vector3(0, 0, 0.95 * s), h).rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0, 1.05 * s)


func _build_3c(s: float, element: Color) -> void:
	# 만년설 기상탑: Blender body (tall tapered frost spire, snow
	# rings, base ice shards) + Blender head (5-shard ice cluster).
	# Support tower. Falls back to procedural if missing.
	var frost_stone := make_material(Color(0.62, 0.68, 0.72), 0.05, 0.9)
	var ice := make_material(Color(0.25, 0.55, 1.0), 0.05, 0.25, 1.0)
	var hero: Mesh = load("res://models/tower_3c.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
	else:
		_mi(_cyl(0.6 * s, 0.35 * s, 1.5 * s), frost_stone, Vector3(0, 0.9 * s, 0))
		_mi(_cyl(0.5 * s, 0.5 * s, 0.06), make_material(Color(0.35, 0.65, 1.0), 0.0, 0.5), Vector3(0, 1.55 * s, 0))
	_mi(_torus(0.55 * s, 0.75 * s), make_material(Color(0.55, 0.75, 1.0, 0.4), 0.0, 0.6, 0.3), Vector3(0, 0.1 * s, 0)).rotation_degrees = Vector3(90, 0, 0)
	var h := _new_head(0.8 * s)
	var hero_head: Mesh = load("res://models/tower_3c_head.obj") as Mesh
	if hero_head != null:
		_boost_hero_emission(hero_head, 1.2)
		var hmi := MeshInstance3D.new()
		hmi.mesh = hero_head
		hmi.scale = Vector3.ONE * s
		h.add_child(hmi)
	else:
		var shards: Array = [
			[Vector3(0, 0.55, 0), 0.24, 1.35, 0.0],
			[Vector3(-0.32, 0.4, 0.12), 0.16, 0.9, 12.0],
			[Vector3(0.32, 0.42, 0.1), 0.16, 0.95, -12.0],
			[Vector3(0.1, 0.35, -0.3), 0.14, 0.75, 8.0],
			[Vector3(-0.12, 0.32, -0.28), 0.13, 0.65, -8.0],
		]
		for sd in shards:
			var sh := _mi(_shard(float(sd[1]) * s, float(sd[2]) * s), ice, (sd[0] as Vector3) * s, h)
			sh.rotation_degrees = Vector3(float(sd[3]), 0, float(sd[3]) * 0.5)
	_muzzle_offset = Vector3(0, 1.3 * s, 0)


func _build_3d(s: float, element: Color) -> void:
	# 뇌전 골렘: Blender body (bulky iron torso, copper shoulder
	# pads, arms, leg blocks, brass belt) + Blender glow (chest
	# core disc + studs, emission-boosted). Head: blocky golem head
	# + bolt crown (procedural). Falls back if missing.
	var iron := make_material(Color(0.35, 0.36, 0.4), 0.5, 0.5)
	var bolt := make_material(Color(1.0, 0.85, 0.24), 0.1, 0.3, 2.4)
	var hero: Mesh = load("res://models/tower_3d.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
		var glow: Mesh = load("res://models/tower_3d_glow.obj") as Mesh
		if glow != null:
			_boost_hero_emission(glow, 2.4)
			var gmi := MeshInstance3D.new()
			gmi.mesh = glow
			gmi.scale = Vector3.ONE * s
			add_child(gmi)
	else:
		_box_soft(Vector3(0.95 * s, 1.4 * s, 0.7 * s), iron, Vector3(0, 0.9 * s, 0))
		_mi(_sph(0.22 * s), bolt, Vector3(0, 1.05 * s, 0.38 * s))
	var h := _new_head(1.6 * s)
	_box_soft(Vector3(0.5 * s, 0.4 * s, 0.5 * s), iron, Vector3(0, 0.1 * s, 0), h)
	var c1 := _mi(_box(Vector3(0.12 * s, 0.5 * s, 0.06 * s)), bolt, Vector3(-0.15 * s, 0.45 * s, 0), h)
	c1.rotation_degrees = Vector3(0, 0, -20)
	var c2 := _mi(_box(Vector3(0.12 * s, 0.5 * s, 0.06 * s)), bolt, Vector3(0.15 * s, 0.45 * s, 0), h)
	c2.rotation_degrees = Vector3(0, 0, 20)
	_mi(_sph(0.1 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0.1 * s, 0.3 * s), h)
	_muzzle_offset = Vector3(0, 0.1 * s, 0.6 * s)


func _build_3e(s: float, element: Color) -> void:
	# 공명하는 오벨리스크: Blender body (square tapered stone
	# obelisk, brass bands, stone base) + Blender glow (crystal
	# inlay strips, emission-boosted). Head: floating orb + halo
	# (procedural). Support tower. Falls back if missing.
	var stone := make_material(Color(0.55, 0.55, 0.58), 0.1, 0.9)
	var hero: Mesh = load("res://models/tower_3e.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
		var glow: Mesh = load("res://models/tower_3e_glow.obj") as Mesh
		if glow != null:
			_boost_hero_emission(glow, 1.4)
			var gmi := MeshInstance3D.new()
			gmi.mesh = glow
			gmi.scale = Vector3.ONE * s
			add_child(gmi)
	else:
		_mi(_cyl(0.55 * s, 0.3 * s, 1.6 * s, 4), stone, Vector3(0, 1.0 * s, 0))
		_mi(_box(Vector3(1.1 * s, 0.28 * s, 1.1 * s)), stone, Vector3(0, 0.14 * s, 0))
	# Ch.78 white-tower fix: orb + halo in crystal blue, not the
	# lavender element color (which blew out to white).
	var cry_blue := Color(0.25, 0.55, 1.0)
	var h := _new_head(1.9 * s)
	_mi(_sph(0.34 * s), make_material(cry_blue, 0.1, 0.3, 1.6), Vector3(0, 0, 0), h)
	var halo := _mi(_torus(0.42 * s, 0.52 * s), make_material(cry_blue, 0.2, 0.4, 0.8), Vector3(0, 0, 0), h)
	halo.rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0.4 * s, 0)


func _build_3f(s: float, element: Color) -> void:
	# 망령 소환비: Blender body (dark stone stele, base slab, horned
	# top, pale cap) + Blender glow (rune strips + eyes,
	# emission-boosted). Head: floating wraith orb + halo
	# (procedural). Falls back if missing.
	var stone := make_material(DesignTokens.STONE_DARK, 0.1, 0.9)
	var hero: Mesh = load("res://models/tower_3f.obj") as Mesh
	if hero != null:
		var mi := MeshInstance3D.new()
		mi.mesh = hero
		mi.scale = Vector3.ONE * s
		add_child(mi)
		var glow: Mesh = load("res://models/tower_3f_glow.obj") as Mesh
		if glow != null:
			_boost_hero_emission(glow, 1.6)
			var gmi := MeshInstance3D.new()
			gmi.mesh = glow
			gmi.scale = Vector3.ONE * s
			add_child(gmi)
	else:
		_box_soft(Vector3(0.7 * s, 1.45 * s, 0.35 * s), stone, Vector3(0, 0.95 * s, 0))
		_mi(_box(Vector3(1.0 * s, 0.25 * s, 1.0 * s)), stone, Vector3(0, 0.12 * s, 0))
	var h := _new_head(1.8 * s)
	_mi(_sph(0.3 * s), make_material(element, 0.1, 0.3, 1.8), Vector3(0, 0, 0), h)
	var halo := _mi(_torus(0.38 * s, 0.48 * s), make_material(element, 0.2, 0.4, 0.8), Vector3(0, 0, 0), h)
	halo.rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0.4 * s, 0)


# ---- tier 4 (real Blender models; generic fallback per tower) ----

func _build_4a(s: float, element: Color) -> void:
	# 강철 심장 파쇄기: Blender body (dark-steel anvil + brass piston,
	# side hammer arms) + Blender glow (steel-heart core). Head:
	# heavy hammer block + ram.
	var steel := make_material(Color(0.22, 0.23, 0.26), 0.55, 0.5)
	if not _hero_body("res://models/tower_4a.obj", s):
		_build_generic(s, element, "physical", "4-A", 4)
		return
	_hero_glow("res://models/tower_4a_glow.obj", s, 2.2)
	var h := _new_head(1.55 * s)
	_mi(_box(Vector3(0.34 * s, 0.3 * s, 0.8 * s)), steel, Vector3(0, 0, 0.3 * s), h)
	_mi(_box(Vector3(0.2 * s, 0.2 * s, 0.25 * s)), steel, Vector3(0, 0.05 * s, 0.75 * s), h)
	_mi(_sph(0.14 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0.05 * s, 0.85 * s), h)
	_muzzle_offset = Vector3(0, 0.05 * s, 0.95 * s)


func _build_4b(s: float, _element: Color) -> void:
	# 이프리트 용암 거신: Blender body (obsidian golem, horned
	# pauldrons) + Blender glow (lava cracks + chest core). Head:
	# big nozzle + flame cone.
	var obs := make_material(Color(0.10, 0.09, 0.11), 0.15, 0.85)
	var flame := make_material(Color(1.0, 0.48, 0.16), 0.0, 0.4, 2.2)
	if not _hero_body("res://models/tower_4b.obj", s):
		_build_generic(s, _element, "fire", "4-B", 4)
		return
	_hero_glow("res://models/tower_4b_glow.obj", s, 2.2)
	var h := _new_head(1.55 * s)
	var nozzle := _mi(_cyl(0.4 * s, 0.2 * s, 0.8 * s), obs, Vector3(0, 0, 0.45 * s), h)
	nozzle.rotation_degrees = Vector3(90, 0, 0)
	_mi(_cone(0.2 * s, 0.5 * s), flame, Vector3(0, 0, 0.95 * s), h).rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0, 1.05 * s)


func _build_4c(s: float, _element: Color) -> void:
	# 절대영도 수호상: Blender body (robed frost statue, hood, base
	# shards) + Blender glow (halo + chest crystal). Head: ice crown
	# of 3 shards.
	var ice := make_material(Color(0.25, 0.55, 1.0), 0.05, 0.25, 1.0)
	if not _hero_body("res://models/tower_4c.obj", s):
		_build_generic(s, _element, "frost", "4-C", 4)
		return
	_hero_glow("res://models/tower_4c_glow.obj", s, 1.6)
	var h := _new_head(1.65 * s)
	_mi(_shard(0.2 * s, 1.1 * s), ice, Vector3(0, 0.55 * s, 0), h)
	_mi(_shard(0.13 * s, 0.75 * s), ice, Vector3(-0.26 * s, 0.38 * s, 0.08 * s), h)
	_mi(_shard(0.13 * s, 0.8 * s), ice, Vector3(0.26 * s, 0.4 * s, 0.08 * s), h)
	_muzzle_offset = Vector3(0, 1.1 * s, 0)


func _build_4d(s: float, element: Color) -> void:
	# 영구기관 집행자: Blender body (brass executor, front flywheel,
	# flank gears, tilted perpetual rings). No glow export. Head:
	# gear barrel.
	var steel := make_material(Color(0.55, 0.58, 0.62), 0.6, 0.4)
	if not _hero_body("res://models/tower_4d.obj", s):
		_build_generic(s, element, "physical", "4-D", 4)
		return
	var h := _new_head(1.35 * s)
	var barrel := _mi(_cyl(0.16 * s, 0.16 * s, 0.8 * s, 12), steel, Vector3(0, 0, 0.45 * s), h)
	barrel.rotation_degrees = Vector3(90, 0, 0)
	var disc := _mi(_cyl(0.3 * s, 0.3 * s, 0.08), make_material(DesignTokens.BRASS, 0.8, 0.35), Vector3(0, 0, 0.1 * s), h)
	disc.rotation_degrees = Vector3(90, 0, 0)
	_mi(_sph(0.13 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0, 0.9 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.95 * s)


func _build_4e(s: float, element: Color) -> void:
	# 황혼의 심판관: Blender body (dark violet obelisk, brass bands,
	# balance scale) + Blender glow (violet rune strips + eyes).
	# Head: floating violet orb + halo (judge's verdict).
	if not _hero_body("res://models/tower_4e.obj", s):
		_build_generic(s, element, "spark", "4-E", 4)
		return
	_hero_glow("res://models/tower_4e_glow.obj", s, 1.6)
	var h := _new_head(1.75 * s)
	_mi(_sph(0.34 * s), make_material(element, 0.1, 0.3, 1.6), Vector3(0, 0, 0), h)
	var halo := _mi(_torus(0.42 * s, 0.52 * s), make_material(element, 0.2, 0.4, 0.8), Vector3(0, 0, 0), h)
	halo.rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0.4 * s, 0)


func _build_4f(s: float, element: Color) -> void:
	# 발키리 수호대: Blender body (armored valkyrie, wings, spear,
	# shield, crest) + Blender glow (halo + chest gem + spear tip).
	# Head: winged helm.
	var steel := make_material(Color(0.55, 0.58, 0.62), 0.6, 0.4)
	if not _hero_body("res://models/tower_4f.obj", s):
		_build_generic(s, element, "spark", "4-F", 4)
		return
	_hero_glow("res://models/tower_4f_glow.obj", s, 1.6)
	var h := _new_head(1.6 * s)
	_box_soft(Vector3(0.4 * s, 0.3 * s, 0.4 * s), steel, Vector3(0, 0.05 * s, 0), h)
	for side in [-1.0, 1.0]:
		var w := _mi(_box(Vector3(0.3 * s, 0.06 * s, 0.18 * s)), make_material(Color(0.92, 0.88, 0.75), 0.2, 0.6), Vector3(0.28 * side * s, 0.2 * s, -0.05 * s), h)
		w.rotation_degrees = Vector3(0, 0, 25.0 * side)
	_mi(_sph(0.14 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0.05 * s, 0.35 * s), h)
	_muzzle_offset = Vector3(0, 0.05 * s, 0.55 * s)


func _build_4h(s: float, element: Color) -> void:
	# 뇌우의 거상: storm colossus (T4 슈페리어, cyan #37C8D6).
	# No Blender model yet — fully procedural: dark storm column
	# with brass bands, a cyan lightning coil, glowing cyan chest
	# core, shoulder pads, and a 3-prong bolt crown on the head.
	# If a Blender model is added later it takes over (hero body
	# + glow), the procedural head stays.
	var storm := make_material(Color(0.13, 0.16, 0.22), 0.4, 0.6)
	# Cyan split: MeshMerge.merge_groups puts EVERY emissive part
	# into one glow mesh with the ELEMENT color at energy 2.2 —
	# per-part emission energy is discarded, so large emissive
	# surfaces (coil, prongs) blow out to white-yellow. Only the
	# small core/studs glow; coil + prongs are matte cyan metal.
	var cyan := make_material(Color(0.216, 0.784, 0.839), 0.2, 0.35)
	var cyan_glow := make_material(Color(0.216, 0.784, 0.839), 0.2, 0.35, 2.2)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	if _hero_body("res://models/tower_4h.obj", s):
		_hero_glow("res://models/tower_4h_glow.obj", s, 2.4)
	else:
		_body_column(storm, s, 1.1, 0.6)
		_mi(_cyl(0.58 * s, 0.58 * s, 0.06), brass, Vector3(0, 0.45 * s, 0))
		_mi(_cyl(0.54 * s, 0.54 * s, 0.06), brass, Vector3(0, 0.95 * s, 0))
		_coil(5, 0.58 * s, 0.045, 0.5 * s, 0.12 * s, cyan)
		_mi(_sph(0.2 * s), cyan_glow, Vector3(0, 0.85 * s, 0.42 * s))
		for side in [-1.0, 1.0]:
			_mi(_sph(0.22 * s), storm, Vector3(0.52 * side * s, 1.15 * s, 0))
			_mi(_sph(0.07 * s), cyan_glow, Vector3(0.52 * side * s, 1.15 * s, 0.2 * s))
	var h := _new_head(1.75 * s)
	_box_soft(Vector3(0.5 * s, 0.35 * s, 0.5 * s), storm, Vector3(0, 0.05 * s, 0), h)
	for i in range(3):
		var a: float = -20.0 + 20.0 * float(i)
		var prong := _mi(_box(Vector3(0.1 * s, 0.55 * s, 0.06 * s)), cyan, Vector3((-0.18 + 0.18 * float(i)) * s, 0.45 * s, 0), h)
		prong.rotation_degrees = Vector3(0, 0, -a)
	_mi(_sph(0.13 * s), make_material(element, 0.1, 0.3, 2.4), Vector3(0, 0.05 * s, 0.32 * s), h)
	_muzzle_offset = Vector3(0, 0.05 * s, 0.55 * s)


# ---- tier 5 (real Blender models; generic fallback per tower) ----

func _build_5a(s: float, element: Color) -> void:
	# 오메가 공성 병기: Blender body (siege chassis, 4 wheels, triple
	# cannon barrels). No glow export. Head: triple cannon row.
	var dark := make_material(Color(0.22, 0.23, 0.26), 0.55, 0.5)
	if not _hero_body("res://models/tower_5a.obj", s):
		_build_generic(s, element, "physical", "5-A", 5)
		return
	var h := _new_head(1.3 * s)
	for x in [-0.3, 0.0, 0.3]:
		_mi(_box(Vector3(0.2 * s, 0.2 * s, 0.95 * s)), dark, Vector3(x * s, 0, 0.4 * s), h)
		_mi(_sph(0.11 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(x * s, 0, 0.9 * s), h)
	_muzzle_offset = Vector3(0, 0, 1.0 * s)


func _build_5b(s: float, element: Color) -> void:
	# 태양의 화신 라: Blender body (golden sun disc + rays on a brass
	# pedestal) + Blender glow (inner disc + ray tips). Head: flame
	# orb floating FORWARD of the disc so it never intersects the rays.
	var flame := make_material(Color(1.0, 0.48, 0.16), 0.0, 0.4, 2.2)
	if not _hero_body("res://models/tower_5b.obj", s):
		_build_generic(s, element, "fire", "5-B", 5)
		return
	_hero_glow("res://models/tower_5b_glow.obj", s, 2.4)
	var h := _new_head(1.5 * s)
	_mi(_cone(0.3 * s, 0.7 * s), flame, Vector3(0, 0.35 * s, 0.35 * s), h)
	_mi(_sph(0.14 * s), make_material(Color(1.0, 0.85, 0.3), 0.0, 0.4, 2.8), Vector3(0, 0.75 * s, 0.35 * s), h)
	_muzzle_offset = Vector3(0, 0.8 * s, 0.35 * s)


func _build_5c(s: float, _element: Color) -> void:
	# 빙하의 여왕 스카디: Blender body (ice-queen gown, cape, crown,
	# scepter, base shards) + Blender glow (crown jewel + chest gem
	# + scepter tip). Head: ice crown of 3 shards.
	var ice := make_material(Color(0.25, 0.55, 1.0), 0.05, 0.25, 1.0)
	if not _hero_body("res://models/tower_5c.obj", s):
		_build_generic(s, _element, "frost", "5-C", 5)
		return
	_hero_glow("res://models/tower_5c_glow.obj", s, 1.8)
	var h := _new_head(1.8 * s)
	_mi(_shard(0.22 * s, 1.2 * s), ice, Vector3(0, 0.6 * s, 0), h)
	_mi(_shard(0.14 * s, 0.8 * s), ice, Vector3(-0.28 * s, 0.4 * s, 0.1 * s), h)
	_mi(_shard(0.14 * s, 0.85 * s), ice, Vector3(0.28 * s, 0.42 * s, 0.1 * s), h)
	_muzzle_offset = Vector3(0, 1.2 * s, 0)


func _build_5d(s: float, element: Color) -> void:
	# 아카식 레코드 코어: Blender body (pedestal, open book, tilted
	# orbiting rings, floating pages) + Blender glow (akashic core
	# crystal). Support tower: floating orb + halo head.
	if not _hero_body("res://models/tower_5d.obj", s):
		_build_generic(s, element, "none", "5-D", 5)
		return
	_hero_glow("res://models/tower_5d_glow.obj", s, 1.8)
	# Ch.78 white-tower fix: orb + halo in crystal blue, not the
	# lavender element color (which blew out to white).
	var cry_blue := Color(0.25, 0.55, 1.0)
	var h := _new_head(1.9 * s)
	_mi(_sph(0.34 * s), make_material(cry_blue, 0.1, 0.3, 1.6), Vector3(0, 0, 0), h)
	var halo := _mi(_torus(0.42 * s, 0.52 * s), make_material(cry_blue, 0.2, 0.4, 0.8), Vector3(0, 0, 0), h)
	halo.rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0.4 * s, 0)


func _build_5e(s: float, element: Color) -> void:
	# 기후 거신 템페스트: tempest giant (T5 유니크, gold #FFD700).
	# No Blender model yet — fully procedural, grander than 4-H:
	# taller gold-banded storm column, gold lightning coil, big
	# glowing gold chest core, gold pauldrons, a flat storm halo
	# ring, and a 5-prong bolt crown on the head. If a Blender
	# model is added later it takes over (hero body + glow), the
	# procedural head stays.
	var storm := make_material(Color(0.13, 0.16, 0.22), 0.4, 0.6)
	# Gold split (same merge rule as 4-H): only the small chest
	# core glows; coil, halo, prongs, pauldrons are matte gold so
	# the tower reads gold instead of a white-yellow blob.
	var gold := make_material(Color(1.0, 0.843, 0.0), 0.25, 0.3)
	var gold_glow := make_material(Color(1.0, 0.843, 0.0), 0.25, 0.3, 2.4)
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	if _hero_body("res://models/tower_5e.obj", s):
		_hero_glow("res://models/tower_5e_glow.obj", s, 2.6)
	else:
		_body_column(storm, s, 1.25, 0.6)
		_mi(_cyl(0.6 * s, 0.6 * s, 0.07), brass, Vector3(0, 0.4 * s, 0))
		_mi(_cyl(0.56 * s, 0.56 * s, 0.07), brass, Vector3(0, 0.85 * s, 0))
		_mi(_cyl(0.52 * s, 0.52 * s, 0.07), brass, Vector3(0, 1.25 * s, 0))
		_coil(6, 0.6 * s, 0.05, 0.45 * s, 0.14 * s, gold)
		_mi(_sph(0.26 * s), gold_glow, Vector3(0, 0.9 * s, 0.44 * s))
		for side in [-1.0, 1.0]:
			_mi(_sph(0.26 * s), make_material(Color(1.0, 0.843, 0.0), 0.6, 0.35), Vector3(0.56 * side * s, 1.3 * s, 0))
			_mi(_sph(0.08 * s), gold, Vector3(0.56 * side * s, 1.3 * s, 0.22 * s))
		_mi(_torus(0.52 * s, 0.66 * s), gold, Vector3(0, 1.5 * s, 0))
	var h := _new_head(1.95 * s)
	_box_soft(Vector3(0.55 * s, 0.4 * s, 0.55 * s), storm, Vector3(0, 0.05 * s, 0), h)
	for i in range(5):
		var a: float = -40.0 + 20.0 * float(i)
		var prong := _mi(_box(Vector3(0.1 * s, 0.6 * s, 0.06 * s)), gold, Vector3((-0.36 + 0.18 * float(i)) * s, 0.5 * s, 0), h)
		prong.rotation_degrees = Vector3(0, 0, -a)
	_mi(_sph(0.16 * s), make_material(element, 0.1, 0.3, 2.8), Vector3(0, 0.05 * s, 0.35 * s), h)
	_muzzle_offset = Vector3(0, 0.05 * s, 0.6 * s)


# ---- Lucky Defense new towers (2026-12-02, worker A) ----
# Blender bodies: tools/build_heroes_new8.py. Heads stay procedural
# (aim / recoil / muzzle flash), same split as tiers 1-6.

func _build_2l(s: float, element: Color) -> void:
	# 진동 박격포: Blender body (stubby mortar, vibration rings).
	# No glow export. Head: stubby muzzle + shock orb.
	var brass := make_material(DesignTokens.BRASS, 0.8, 0.35)
	if not _hero_body("res://models/tower_2l.obj", s):
		_build_generic(s, element, "physical", "2-L", 2)
		return
	var h := _new_head(1.15 * s)
	var barrel := _mi(_cyl(0.26 * s, 0.18 * s, 0.5 * s), brass, Vector3(0, 0, 0.3 * s), h)
	barrel.rotation_degrees = Vector3(90, 0, 0)
	_mi(_sph(0.14 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0, 0.6 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.7 * s)


func _build_3i(s: float, element: Color) -> void:
	# 중력자 발사기: Blender body (dark-iron column, projector
	# dishes, emitter ring) + Blender glow (violet core). Head:
	# emitter dish + violet orb.
	var violet := make_material(Color(0.65, 0.55, 0.98), 0.1, 0.3, 2.0)
	if not _hero_body("res://models/tower_3i.obj", s):
		_build_generic(s, element, "physical", "3-I", 3)
		return
	_hero_glow("res://models/tower_3i_glow.obj", s, 2.0)
	var h := _new_head(1.3 * s)
	var dish := _mi(_cone(0.3 * s, 0.4 * s), make_material(DesignTokens.BRASS, 0.8, 0.35), Vector3(0, 0, 0.25 * s), h)
	dish.rotation_degrees = Vector3(90, 0, 0)
	_mi(_sph(0.16 * s), violet, Vector3(0, 0, 0.5 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.6 * s)


func _build_3j(s: float, element: Color) -> void:
	# 전도체 코일: Blender body (stone base, copper helix coil,
	# terminal rod) + Blender glow (terminal orb + arc studs).
	# Head: spark orb stacked on the terminal.
	var bolt := make_material(Color(1.0, 0.85, 0.24), 0.1, 0.3, 2.4)
	if not _hero_body("res://models/tower_3j.obj", s):
		_build_generic(s, element, "spark", "3-J", 3)
		return
	_hero_glow("res://models/tower_3j_glow.obj", s, 2.4)
	var h := _new_head(1.45 * s)
	_mi(_sph(0.13 * s), bolt, Vector3(0, 0.05 * s, 0), h)
	_mi(_sph(0.08 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0.05 * s, 0.3 * s), h)
	_muzzle_offset = Vector3(0, 0.05 * s, 0.4 * s)


func _build_4i(s: float, element: Color) -> void:
	# 용광로 발리스타: Blender body (wide furnace, ballista arms,
	# chimney) + Blender glow (furnace core window + vents). Head:
	# big nozzle + flame cone (like 3-B, bigger).
	var copper := make_material(DesignTokens.COPPER, 0.75, 0.45)
	var flame := make_material(Color(1.0, 0.48, 0.16), 0.0, 0.4, 2.2)
	if not _hero_body("res://models/tower_4i.obj", s):
		_build_generic(s, element, "fire", "4-I", 4)
		return
	_hero_glow("res://models/tower_4i_glow.obj", s, 2.2)
	var h := _new_head(1.45 * s)
	var nozzle := _mi(_cyl(0.42 * s, 0.22 * s, 0.85 * s), copper, Vector3(0, 0, 0.45 * s), h)
	nozzle.rotation_degrees = Vector3(90, 0, 0)
	_mi(_cone(0.22 * s, 0.55 * s), flame, Vector3(0, 0, 1.0 * s), h).rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0, 1.1 * s)


func _build_4j(s: float, element: Color) -> void:
	# 중력폭격기: Blender body (bombard cannon, gravity ring) +
	# Blender glow (muzzle ring + core). Head: muzzle block +
	# violet orb.
	var violet := make_material(Color(0.65, 0.55, 0.98), 0.1, 0.3, 2.0)
	if not _hero_body("res://models/tower_4j.obj", s):
		_build_generic(s, element, "physical", "4-J", 4)
		return
	_hero_glow("res://models/tower_4j_glow.obj", s, 2.0)
	var h := _new_head(1.45 * s)
	_mi(_box(Vector3(0.34 * s, 0.34 * s, 0.7 * s)), make_material(Color(0.22, 0.23, 0.26), 0.55, 0.5), Vector3(0, 0, 0.3 * s), h)
	_mi(_sph(0.15 * s), violet, Vector3(0, 0, 0.7 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.8 * s)


func _build_4k(s: float, element: Color) -> void:
	# 레일건: Blender body (twin-rail cradle, capacitor banks) +
	# Blender glow (blue rail strips). Head: long twin rails +
	# blue tips.
	var steel := make_material(Color(0.55, 0.58, 0.62), 0.6, 0.4)
	if not _hero_body("res://models/tower_4k.obj", s):
		_build_generic(s, element, "physical", "4-K", 4)
		return
	_hero_glow("res://models/tower_4k_glow.obj", s, 2.2)
	var h := _new_head(1.3 * s)
	for x in [-0.16, 0.16]:
		_mi(_box(Vector3(0.09 * s, 0.09 * s, 1.3 * s)), steel, Vector3(x * s, 0, 0.55 * s), h)
		_mi(_sph(0.06 * s), make_material(Color(0.45, 0.75, 1.0), 0.1, 0.3, 2.4), Vector3(x * s, 0, 1.2 * s), h)
	_muzzle_offset = Vector3(0, 0, 1.25 * s)


func _build_5g(s: float, element: Color) -> void:
	# 블랙홀 포탑: Blender body (obsidian, vortex tori, event-horizon
	# disc) + Blender glow (violet core + vortex rings). Head:
	# vortex crown ring + violet orb.
	var violet := make_material(Color(0.65, 0.55, 0.98), 0.1, 0.3, 2.0)
	if not _hero_body("res://models/tower_5g.obj", s):
		_build_generic(s, element, "physical", "5-G", 5)
		return
	_hero_glow("res://models/tower_5g_glow.obj", s, 2.4)
	var h := _new_head(1.6 * s)
	var ring := _mi(_torus(0.34 * s, 0.44 * s), violet, Vector3(0, 0, 0), h)
	ring.rotation_degrees = Vector3(90, 0, 0)
	_mi(_sph(0.18 * s), make_material(Color(0.16, 0.13, 0.25), 0.3, 0.5, 1.2), Vector3(0, 0, 0), h)
	_muzzle_offset = Vector3(0, 0.3 * s, 0)


func _build_5h(s: float, element: Color) -> void:
	# 궤도포: Blender body (gold-trimmed base, giant barrel cradle)
	# + Blender glow (cradle core + ring). Head: long skyward
	# barrel + blue orb.
	var steel := make_material(Color(0.55, 0.58, 0.62), 0.6, 0.4)
	if not _hero_body("res://models/tower_5h.obj", s):
		_build_generic(s, element, "physical", "5-H", 5)
		return
	_hero_glow("res://models/tower_5h_glow.obj", s, 2.0)
	var h := _new_head(1.65 * s)
	var barrel := _mi(_cyl(0.3 * s, 0.34 * s, 1.1 * s), steel, Vector3(0, 0.35 * s, 0.2 * s), h)
	barrel.rotation_degrees = Vector3(35, 0, 0)
	_mi(_sph(0.15 * s), make_material(Color(0.45, 0.75, 1.0), 0.1, 0.3, 2.4), Vector3(0, 0.85 * s, 0.55 * s), h)
	_muzzle_offset = Vector3(0, 0.9 * s, 0.6 * s)


# ---- tier 6 (real Blender models; generic fallback per tower) ----

func _build_6a(s: float, element: Color) -> void:
	# 천공의 요새 아스가르드: Blender body (sky fortress: walls,
	# battlements, 4 corner towers, central keep) + Blender glow
	# (lightning core). Head: fortress cannon + bolt orb.
	var stone := make_material(DesignTokens.STONE_DARK, 0.1, 0.9)
	if not _hero_body("res://models/tower_6a.obj", s):
		_build_generic(s, element, "physical", "6-A", 6)
		return
	_hero_glow("res://models/tower_6a_glow.obj", s, 2.2)
	var h := _new_head(1.6 * s)
	_mi(_box(Vector3(0.3 * s, 0.3 * s, 0.7 * s)), stone, Vector3(0, 0, 0.3 * s), h)
	_mi(_cyl(0.14 * s, 0.14 * s, 0.6 * s, 12), stone, Vector3(0, 0.05 * s, 0.7 * s), h).rotation_degrees = Vector3(90, 0, 0)
	_mi(_sph(0.15 * s), make_material(element, 0.1, 0.3, 2.4), Vector3(0, 0.05 * s, 1.0 * s), h)
	_muzzle_offset = Vector3(0, 0.05 * s, 1.05 * s)


func _build_6b(s: float, _element: Color) -> void:
	# 창세의 불꽃 수르트: Blender body (obsidian fire demon, horned
	# helmet, flaming sword) + Blender glow (lava cracks + chest
	# core + sword blade). Head: flame + horns.
	var obs := make_material(Color(0.10, 0.09, 0.11), 0.15, 0.85)
	var flame := make_material(Color(1.0, 0.48, 0.16), 0.0, 0.4, 2.2)
	if not _hero_body("res://models/tower_6b.obj", s):
		_build_generic(s, _element, "fire", "6-B", 6)
		return
	_hero_glow("res://models/tower_6b_glow.obj", s, 2.2)
	var h := _new_head(1.65 * s)
	_mi(_cone(0.32 * s, 0.75 * s), flame, Vector3(0, 0.35 * s, 0), h)
	_mi(_cone(0.2 * s, 0.5 * s), flame, Vector3(0, 0.75 * s, 0), h)
	for side in [-1.0, 1.0]:
		var horn := _mi(_cone(0.09 * s, 0.35 * s, 12), obs, Vector3(0.3 * side * s, 0.15 * s, 0), h)
		horn.rotation_degrees = Vector3(0, 0, -30.0 * side)
	_mi(_sph(0.13 * s), make_material(Color(1.0, 0.85, 0.3), 0.0, 0.4, 2.8), Vector3(0, 1.0 * s, 0), h)
	_muzzle_offset = Vector3(0, 1.0 * s, 0)


func _build_6c(s: float, _element: Color) -> void:
	# 영원의 빙벽 요르문간드: Blender body (ice wall, coiled serpent,
	# spine crystals) + Blender glow (frost runes + ice orbs). Head:
	# serpent head (sphere + jaws + fangs).
	var ice := make_material(Color(0.25, 0.55, 1.0), 0.05, 0.25, 1.0)
	if not _hero_body("res://models/tower_6c.obj", s):
		_build_generic(s, _element, "frost", "6-C", 6)
		return
	_hero_glow("res://models/tower_6c_glow.obj", s, 1.6)
	var h := _new_head(1.5 * s)
	_mi(_sph(0.34 * s), ice, Vector3(0, 0.1 * s, 0.1 * s), h)
	_mi(_box(Vector3(0.4 * s, 0.1 * s, 0.45 * s)), ice, Vector3(0, -0.05 * s, 0.45 * s), h)
	for side in [-1.0, 1.0]:
		var fang := _mi(_cone(0.05 * s, 0.18 * s, 8), make_material(Color(0.9, 0.88, 0.8), 0.0, 0.6), Vector3(0.12 * side * s, -0.08 * s, 0.55 * s), h)
		fang.rotation_degrees = Vector3(180, 0, 0)
	_mi(_sph(0.07 * s), make_material(Color(1.0, 0.15, 0.15), 0.0, 0.4, 1.8), Vector3(0.2 * s, 0.25 * s, 0.35 * s), h)
	_mi(_sph(0.07 * s), make_material(Color(1.0, 0.15, 0.15), 0.0, 0.4, 1.8), Vector3(-0.2 * s, 0.25 * s, 0.35 * s), h)
	_muzzle_offset = Vector3(0, 0.1 * s, 0.7 * s)


func _build_6d(s: float, element: Color) -> void:
	# 데우스 엑스 마키나: Blender body (god machine: giant gold gear,
	# halo rings, pistons) + Blender glow (core disc). Support tower:
	# floating orb + halo head.
	if not _hero_body("res://models/tower_6d.obj", s):
		_build_generic(s, element, "none", "6-D", 6)
		return
	_hero_glow("res://models/tower_6d_glow.obj", s, 2.4)
	# Ch.78 white-tower fix: orb + halo in crystal blue, not the
	# lavender element color (which blew out to white).
	var cry_blue := Color(0.25, 0.55, 1.0)
	var h := _new_head(1.9 * s)
	_mi(_sph(0.34 * s), make_material(cry_blue, 0.1, 0.3, 1.6), Vector3(0, 0, 0), h)
	var halo := _mi(_torus(0.42 * s, 0.52 * s), make_material(cry_blue, 0.2, 0.4, 0.8), Vector3(0, 0, 0), h)
	halo.rotation_degrees = Vector3(90, 0, 0)
	_muzzle_offset = Vector3(0, 0.4 * s, 0)


# ---- hidden (real Blender models; generic fallback per tower) ----

func _build_h1(s: float, element: Color) -> void:
	# 폭주하는 고철 수집가: Blender body (junk heap, stuck-on boxes,
	# pipes, front gear, magnet disc) + Blender glow (ember rivets).
	# Head: magnet claw.
	var dark := make_material(Color(0.22, 0.23, 0.26), 0.55, 0.5)
	if not _hero_body("res://models/tower_h1.obj", s):
		_build_generic(s, element, "physical", "H-1", 6)
		return
	_hero_glow("res://models/tower_h1_glow.obj", s, 1.8)
	var h := _new_head(1.35 * s)
	_mi(_box(Vector3(0.3 * s, 0.24 * s, 0.5 * s)), dark, Vector3(0, 0, 0.25 * s), h)
	for side in [-1.0, 1.0]:
		var claw := _mi(_box(Vector3(0.1 * s, 0.1 * s, 0.4 * s)), dark, Vector3(0.18 * side * s, -0.05 * s, 0.55 * s), h)
		claw.rotation_degrees = Vector3(0, -20.0 * side, 0)
	_mi(_sph(0.13 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0, 0.6 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.75 * s)


func _build_h2(s: float, element: Color) -> void:
	# 저주받은 인형술사: Blender body (dark violet dress, pale torso
	# + arms, stitch seams) + Blender glow (violet stitch runes).
	# Head: doll head with violet button eyes + hair cap + strings
	# (the head turns to aim — fittingly creepy).
	var pale := make_material(Color(0.88, 0.86, 0.80), 0.05, 0.6)
	var dark := make_material(Color(0.16, 0.13, 0.25), 0.15, 0.8)
	if not _hero_body("res://models/tower_h2.obj", s):
		_build_generic(s, element, "frost", "H-2", 6)
		return
	_hero_glow("res://models/tower_h2_glow.obj", s, 1.6)
	var h := _new_head(1.45 * s)
	_mi(_sph(0.24 * s), pale, Vector3(0, 0.1 * s, 0), h)
	var hair := _mi(_sph(0.25 * s), dark, Vector3(0, 0.18 * s, -0.05 * s), h)
	hair.scale = Vector3(1.0, 0.8, 1.0)
	for side in [-1.0, 1.0]:
		_mi(_sph(0.055 * s), make_material(Color(0.65, 0.55, 0.98), 0.1, 0.3, 1.8), Vector3(0.09 * side * s, 0.12 * s, 0.21 * s), h)
		_mi(_cyl(0.012 * s, 0.012 * s, 0.5 * s, 6), dark, Vector3(0.15 * side * s, 0.55 * s, 0), h)
	_muzzle_offset = Vector3(0, 0.1 * s, 0.4 * s)


func _build_h3(s: float, element: Color) -> void:
	# 원소 융합의 키메라: Blender body (torso, wings, legs, tail) +
	# Blender glow (tri-element chest orbs). The THREE HEADS live in
	# the procedural head so they aim together: lion (center) + goat
	# (left, horned) + serpent (right).
	var fur := make_material(Color(0.45, 0.35, 0.25), 0.05, 0.9)
	var bone := make_material(Color(0.90, 0.88, 0.80), 0.0, 0.6)
	var ice := make_material(Color(0.25, 0.55, 1.0), 0.05, 0.25, 1.0)
	if not _hero_body("res://models/tower_h3.obj", s):
		_build_generic(s, element, "fire", "H-3", 6)
		return
	_hero_glow("res://models/tower_h3_glow.obj", s, 2.0)
	var h := _new_head(1.35 * s)
	_mi(_sph(0.26 * s), fur, Vector3(0, 0.15 * s, 0.1 * s), h)
	var mane := _mi(_torus(0.26 * s, 0.36 * s), make_material(Color(0.25, 0.20, 0.30), 0.05, 0.9), Vector3(0, 0.15 * s, 0.02 * s), h)
	mane.rotation_degrees = Vector3(90, 0, 0)
	_mi(_sph(0.17 * s), fur, Vector3(-0.38 * s, 0.05 * s, 0), h)
	for side in [-1.0, 1.0]:
		var horn := _mi(_cone(0.05 * s, 0.22 * s, 8), bone, Vector3((-0.38 + 0.08 * side) * s, 0.25 * s, 0), h)
		horn.rotation_degrees = Vector3(0, 0, -25.0 * side)
	var serpent := _mi(_cone(0.13 * s, 0.45 * s, 12), ice, Vector3(0.38 * s, 0.15 * s, 0.05 * s), h)
	serpent.rotation_degrees = Vector3(0, 0, -20)
	_mi(_sph(0.12 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0.15 * s, 0.4 * s), h)
	_muzzle_offset = Vector3(0, 0.15 * s, 0.6 * s)


func _build_h4(s: float, element: Color) -> void:
	# 차원 균열의 방주: Blender body (dark hull, bow, mast + sail,
	# rift portal ring) + Blender glow (rift disc + hull orbs).
	# Head: rift cannon.
	var dark := make_material(Color(0.22, 0.23, 0.26), 0.55, 0.5)
	if not _hero_body("res://models/tower_h4.obj", s):
		_build_generic(s, element, "frost", "H-4", 6)
		return
	_hero_glow("res://models/tower_h4_glow.obj", s, 2.2)
	var h := _new_head(1.65 * s)
	_mi(_box(Vector3(0.24 * s, 0.24 * s, 0.7 * s)), dark, Vector3(0, 0, 0.3 * s), h)
	_mi(_sph(0.16 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0, 0.7 * s), h)
	_muzzle_offset = Vector3(0, 0, 0.85 * s)


# ---- generic fallback (proposed towers only: 3-G/3-H/4-G/4-H/5-E/5-F):
# tier material body + barrel ----

func _build_generic(s: float, element: Color, damage_type: String, tower_id: String, tier: int) -> void:
	var body_mat: StandardMaterial3D
	if damage_type == "physical":
		body_mat = DesignTokens.tier_body_material(tier, tower_id)
	else:
		body_mat = make_material(Color(0.16, 0.18, 0.22), 0.4, 0.6)
	_body_column(body_mat, s)
	var h := _new_head(1.1 * s)
	if damage_type == "none":
		_mi(_sph(0.34 * s), make_material(element, 0.1, 0.3, 1.6), Vector3(0, 0, 0), h)
		var halo := _mi(_torus(0.42 * s, 0.52 * s), make_material(element, 0.2, 0.4, 0.8), Vector3(0, 0, 0), h)
		halo.rotation_degrees = Vector3(90, 0, 0)
		_muzzle_offset = Vector3(0, 0.4 * s, 0)
	else:
		_mi(_box(Vector3(0.22 * s, 0.22 * s, 0.85 * s)), body_mat, Vector3(0, 0, 0.35 * s), h)
		_mi(_sph(0.16 * s), make_material(element, 0.1, 0.3, 2.0), Vector3(0, 0, 0.8 * s), h)
		_muzzle_offset = Vector3(0, 0, 0.95 * s)


func aim_at(world_pos: Vector3) -> void:
	if head == null:
		return
	var dir: Vector3 = world_pos - global_position
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	head.rotation.y = atan2(dir.x, dir.z)


func flash() -> void:
	# Muzzle flash size/duration reads per element, and the barrel kicks.
	_recoil = 1.0
	var flash_scale: float = 1.0
	match str(def.get("damageType", "physical")):
		"fire":
			_flash_timer = 0.10
			flash_scale = 1.6
		"spark":
			_flash_timer = 0.12
			flash_scale = 1.3
		"frost":
			_flash_timer = 0.09
			flash_scale = 0.9
		"physical":
			_flash_timer = 0.08
			flash_scale = 1.0
		_:
			_flash_timer = 0.09
			flash_scale = 1.1
	# Storm giants (2026-12-03): 4-H/5-E fire bigger, longer flashes
	# so their attacks read as the tier's showpiece (5-E > 4-H).
	match str(def.get("id", "")):
		"4-H":
			_flash_timer = maxf(_flash_timer, 0.16)
			flash_scale *= 1.6
		"5-E":
			_flash_timer = maxf(_flash_timer, 0.2)
			flash_scale *= 2.0
	if _flash_mesh != null:
		_flash_mesh.scale = Vector3.ONE * flash_scale
		_flash_mesh.visible = true


func set_selected(selected: bool) -> void:
	_is_selected = selected
	if _select_ring != null:
		_select_ring.visible = selected
	if selected:
		set_hovered(false)


## Hover highlight (2026-12-02): the thin pale ring while the mouse is
## over this tower. Suppressed while selected — the gold selection
## ring already marks it, and the two rings would double up.
func set_hovered(hovered: bool) -> void:
	if _hover_ring == null:
		return
	_hover_ring.visible = hovered and not _is_selected


func _process(delta: float) -> void:
	_bob_phase += delta
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _flash_mesh != null:
			_flash_mesh.visible = false
	# Barrel recoil: the head kicks back along its aim direction and
	# springs back (visual only — aim and damage are unchanged).
	if head != null:
		if _recoil > 0.0:
			_recoil = maxf(0.0, _recoil - delta * 5.0)
			var fwd := Vector3(sin(head.rotation.y), 0.0, cos(head.rotation.y))
			head.position = _head_base_pos - fwd * 0.16 * _recoil
		elif head.position != _head_base_pos:
			head.position = _head_base_pos
	# Support towers gently pulse their core.
	if str(def.get("damageType", "")) == "none" and head != null:
		var p: float = 1.0 + 0.06 * sin(_bob_phase * 2.0)
		head.scale = Vector3(p, p, p)
	if _pulse_ring != null:
		_tick_pulse_ring(delta)


## Support-tower buff ring: expands to the tower's buff range over
## 0.7s while fading out, then waits 2.5s. One transient draw call.
## Square pulse (tier < 5 buff towers): expands as a square outline
## to auraRadius (9x9 tiles at radius 4); top-tier keeps the torus
## expanding to range.
func _tick_pulse_ring(delta: float) -> void:
	if _pulse_t >= 0.0:
		_pulse_t += delta
		var life: float = 0.7
		var frac: float = clampf(_pulse_t / life, 0.0, 1.0)
		if _pulse_square:
			var target_s: float = float(def.get("auraRadius", def.get("range", 2.0))) * 2.0 # half-side, world units
			var s2: float = 0.6 + frac * (target_s - 0.6)
			_pulse_ring.scale = Vector3(s2, 1.0, s2)
		else:
			var target_r: float = float(def.get("range", 2.0)) * 2.0 # tiles -> world units
			var s: float = 0.6 + frac * (target_r / 0.52)
			_pulse_ring.scale = Vector3(s, s, 0.5)
		var c: Color = _pulse_mat.albedo_color
		c.a = 0.65 * (1.0 - frac)
		_pulse_mat.albedo_color = c
		if frac >= 1.0:
			_pulse_ring.visible = false
			_pulse_t = -1.0
			_pulse_timer = 2.5
	else:
		_pulse_timer -= delta
		if _pulse_timer <= 0.0:
			_pulse_t = 0.0
			_pulse_ring.visible = true
			_pulse_ring.scale = Vector3(0.6, 0.6, 0.5) if not _pulse_square else Vector3(0.6, 1.0, 0.6)


## Square-outline texture for the buff pulse (shared): a bright
## border band (Chebyshev d 0.86-1.0), transparent inside — the
## square counterpart of the torus ring.
static func _pulse_square_texture() -> Texture2D:
	if _pulse_square_tex != null:
		return _pulse_square_tex
	var size: int = 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c: float = float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var d: float = maxf(absf(float(x) + 0.5 - c), absf(float(y) + 0.5 - c)) / c
			var a: float = 0.0
			if d >= 0.86:
				a = 0.9
			elif d >= 0.80:
				a = 0.35
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_pulse_square_tex = ImageTexture.create_from_image(img)
	return _pulse_square_tex


func muzzle_world_position() -> Vector3:
	if muzzle == null:
		return global_position + Vector3(0, 1.2, 0)
	return muzzle.global_position
