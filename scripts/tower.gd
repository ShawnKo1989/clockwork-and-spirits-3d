class_name Tower
extends Node3D
## Placeholder low-poly tower built from primitives (M1).
## Final art will replace these with glTF models; the interface stays:
## `def` (tower JSON), `slot` (grid cell), `head` rotates to aim,
## `flash()` shows the muzzle flash, `set_selected()` shows the ring.

# Korean name-label font (Label3D with null font falls back to the
# built-in Latin-only font -> tofu boxes; assign Noto Sans KR explicitly).
const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")

var def: Dictionary = {}
var slot: Vector2i = Vector2i(-1, -1)
var cooldown: float = 0.0
var head: Node3D = null
var muzzle: Node3D = null
var _flash_timer: float = 0.0
var _flash_mesh: MeshInstance3D = null
var _select_ring: MeshInstance3D = null
var _bob_phase: float = 0.0


static func make_material(color: Color, metallic: float = 0.35, roughness: float = 0.55, emission: float = 0.0) -> StandardMaterial3D:
	return DesignTokens.mat(color, metallic, roughness, emission)


func setup(tower_def: Dictionary, cell: Vector2i) -> void:
	def = tower_def
	slot = cell
	_build_model()


func _build_model() -> void:
	var tier: int = int(def.get("tier", 1))
	var tower_id: String = str(def.get("id", ""))
	var damage_type: String = str(def.get("damageType", "physical"))
	var faction: String = str(def.get("faction", "clockwork"))
	var element: Color = DataLoader.color_from_hex(str(def.get("color", "#8E99A4")))
	var tier_col: Color = DesignTokens.tier_color(tier, tower_id)
	var scale_f: float = 1.0 + 0.14 * float(tier - 1)

	# Stone base pad (dark warm stone; the tier rings sit on it).
	var base: MeshInstance3D = MeshInstance3D.new()
	var base_mesh: CylinderMesh = CylinderMesh.new()
	base_mesh.top_radius = 0.72
	base_mesh.bottom_radius = 0.8
	base_mesh.height = 0.18
	base.mesh = base_mesh
	base.material_override = make_material(DesignTokens.STONE_DARK, 0.1, 0.9)
	base.position = Vector3(0, 0.09, 0)
	add_child(base)

	# Tier rings on the base (guide ch. 11: ring count = tier - 1,
	# ring color = tier color). 1-tier has no rings — it reads as
	# rusted iron instead. Ring radius scales with the tier so the
	# rings stay outside the (also tier-scaled) body.
	for i in range(maxi(tier - 1, 0)):
		var ring: MeshInstance3D = MeshInstance3D.new()
		var ring_mesh: CylinderMesh = CylinderMesh.new()
		ring_mesh.top_radius = 0.74 * scale_f
		ring_mesh.bottom_radius = 0.74 * scale_f
		ring_mesh.height = 0.05
		ring.mesh = ring_mesh
		ring.material_override = make_material(tier_col, 0.6, 0.4, 0.4 if tier >= 5 else 0.0)
		ring.position = Vector3(0, 0.2 + 0.07 * i, 0)
		add_child(ring)

	# Body column. Clockwork towers wear their tier's material
	# (rust -> copper -> brass -> gold -> ether -> myth, ch. 2/11);
	# spirit towers keep a dark vessel so the glowing element core
	# reads first (ch. 3: spirit = light, vessel = brass).
	var body_mat: StandardMaterial3D
	if damage_type == "physical" and faction == "clockwork":
		body_mat = DesignTokens.tier_body_material(tier, tower_id)
	else:
		# Spirit / elemental / support: dark vessel, the element glow
		# on the head carries the identity (ch. 3).
		body_mat = make_material(Color(0.16, 0.18, 0.22), 0.4, 0.6)
	var body: MeshInstance3D = MeshInstance3D.new()
	var body_mesh: CylinderMesh = CylinderMesh.new()
	body_mesh.top_radius = 0.42 * scale_f
	body_mesh.bottom_radius = 0.55 * scale_f
	body_mesh.height = 0.85 * scale_f
	body.mesh = body_mesh
	body.material_override = body_mat
	body.position = Vector3(0, 0.6 * scale_f, 0)
	add_child(body)

	# Rotating turret head (aims at the target = attack motion).
	head = Node3D.new()
	head.position = Vector3(0, 1.1 * scale_f, 0)
	add_child(head)

	if damage_type == "none":
		# Support tower: glowing crystal core, no barrel.
		var core: MeshInstance3D = MeshInstance3D.new()
		var core_mesh: SphereMesh = SphereMesh.new()
		core_mesh.radius = 0.34 * scale_f
		core_mesh.height = 0.68 * scale_f
		core.mesh = core_mesh
		core.material_override = make_material(element, 0.1, 0.3, 1.6)
		head.add_child(core)
		var halo: MeshInstance3D = MeshInstance3D.new()
		var halo_mesh: TorusMesh = TorusMesh.new()
		halo_mesh.inner_radius = 0.42 * scale_f
		halo_mesh.outer_radius = 0.52 * scale_f
		halo.mesh = halo_mesh
		halo.material_override = make_material(element, 0.2, 0.4, 0.8)
		halo.rotation_degrees = Vector3(90, 0, 0)
		head.add_child(halo)
	else:
		# Barrel (aims) + glowing tip.
		var barrel: MeshInstance3D = MeshInstance3D.new()
		var barrel_mesh: BoxMesh = BoxMesh.new()
		barrel_mesh.size = Vector3(0.22 * scale_f, 0.22 * scale_f, 0.85 * scale_f)
		barrel.mesh = barrel_mesh
		barrel.material_override = body_mat
		barrel.position = Vector3(0, 0, 0.35 * scale_f)
		head.add_child(barrel)
		var tip: MeshInstance3D = MeshInstance3D.new()
		var tip_mesh: SphereMesh = SphereMesh.new()
		tip_mesh.radius = 0.16 * scale_f
		tip_mesh.height = 0.32 * scale_f
		tip.mesh = tip_mesh
		tip.material_override = make_material(element, 0.1, 0.3, 2.0)
		tip.position = Vector3(0, 0, 0.8 * scale_f)
		head.add_child(tip)

	# Muzzle flash (hidden until fired).
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0, 0.95 * scale_f)
	head.add_child(muzzle)
	_flash_mesh = MeshInstance3D.new()
	var flash_mesh: SphereMesh = SphereMesh.new()
	flash_mesh.radius = 0.22
	flash_mesh.height = 0.44
	_flash_mesh.mesh = flash_mesh
	_flash_mesh.material_override = make_material(element, 0.0, 0.4, 3.0) # element color flash
	_flash_mesh.visible = false
	muzzle.add_child(_flash_mesh)

	# Selection ring (elliptical on the ground plane, shown when selected).
	_select_ring = MeshInstance3D.new()
	var ring_mesh2: TorusMesh = TorusMesh.new()
	ring_mesh2.inner_radius = 0.8
	ring_mesh2.outer_radius = 0.95
	_select_ring.mesh = ring_mesh2
	_select_ring.material_override = make_material(DesignTokens.ETHER, 0.0, 0.5, 1.2) # selection reads ether (ch. 11)
	_select_ring.rotation_degrees = Vector3(90, 0, 0)
	_select_ring.scale = Vector3(1.0, 1.0, 0.5)
	_select_ring.position = Vector3(0, 0.06, 0)
	_select_ring.visible = false
	add_child(_select_ring)

	# Name label above the tower (small, subtle — no tier text badges).
	var label: Label3D = Label3D.new()
	label.font = FONT_KR
	label.text = str(def.get("name", ""))
	label.font_size = 64
	label.pixel_size = 0.012
	label.modulate = Color(0.949, 0.937, 0.902, 0.9) # textPrimary
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.position = Vector3(0, 1.9 * scale_f, 0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)


func aim_at(world_pos: Vector3) -> void:
	if head == null:
		return
	var dir: Vector3 = world_pos - global_position
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	head.rotation.y = atan2(dir.x, dir.z)


func flash() -> void:
	_flash_timer = 0.09
	if _flash_mesh != null:
		_flash_mesh.visible = true


func set_selected(selected: bool) -> void:
	if _select_ring != null:
		_select_ring.visible = selected


func _process(delta: float) -> void:
	_bob_phase += delta
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _flash_mesh != null:
			_flash_mesh.visible = false
	# Support towers gently pulse their core.
	if str(def.get("damageType", "")) == "none" and head != null:
		var s: float = 1.0 + 0.06 * sin(_bob_phase * 2.0)
		head.scale = Vector3(s, s, s)


func muzzle_world_position() -> Vector3:
	if muzzle == null:
		return global_position + Vector3(0, 1.2, 0)
	return muzzle.global_position
