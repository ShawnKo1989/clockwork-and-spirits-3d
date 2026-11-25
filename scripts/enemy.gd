class_name Enemy
extends Node3D
## Placeholder low-poly enemy built from primitives (M1).
## Walks the real 3D path (waypoints from stages.json) — it physically
## cannot drift off the path. Walk bob + squash animation, HP bar,
## dodge / resists / armor / shield / burn / slow / stun / regen.

signal died(enemy: Enemy)

const TILE: float = 2.0
# Korean boss-name label font (see tower.gd: Label3D null font = tofu).
const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")

var def: Dictionary = {}
var max_hp: float = 10.0
var hp: float = 10.0
var shield_pool: float = 0.0
var base_speed: float = 1.0 # cells per second
var distance: float = 0.0 # distance travelled along the path, in world units
var path_points: Array = [] # Array[Vector3]
var path_lengths: Array = [] # cumulative distances per waypoint
var path_total: float = 0.0
var alive: bool = true
var reached_core: bool = false

var _burn_time: float = 0.0
var _burn_dps: float = 0.0
var _slow_time: float = 0.0
var _stun_time: float = 0.0
var _defense_down_time: float = 0.0
var _regen_accum: float = 0.0 # reserved for heal-aura ticks (M2)
var _bob_phase: float = 0.0
var _flash_time: float = 0.0
var _body: MeshInstance3D = null
var _body_mat: StandardMaterial3D = null
var _hp_bg: Sprite3D = null
var _hp_fg: Sprite3D = null

static var _white_tex: Texture2D = null


static func white_texture() -> Texture2D:
	if _white_tex == null:
		var img: Image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 1, 1, 1))
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex


func setup(enemy_def: Dictionary, waypoints: Array, hp_scale: float) -> void:
	def = enemy_def
	path_points = waypoints
	max_hp = float(def.get("hp", 10)) * hp_scale
	hp = max_hp
	shield_pool = float(def.get("shield", 0))
	base_speed = float(def.get("moveSpeed", 1.0))
	# Cumulative path distances.
	path_lengths.clear()
	var total: float = 0.0
	path_lengths.append(0.0)
	for i in range(1, path_points.size()):
		total += (path_points[i] as Vector3).distance_to(path_points[i - 1] as Vector3)
		path_lengths.append(total)
	path_total = total
	_build_model()
	_build_hp_bar()


func _build_model() -> void:
	var archetype: String = str(def.get("archetype", "basic"))
	var scale_f: float = 1.6 if bool(def.get("isBoss", false)) else 1.0
	# Guide ch. 12: enemies are dark, spiky, no metallic gloss — the
	# opposite impression of the allies' brass + glow.
	var color: Color = DesignTokens.ENEMY_BASIC
	match archetype:
		"fast":
			color = DesignTokens.ENEMY_FAST
		"tank":
			color = DesignTokens.ENEMY_TANK
		"special":
			color = DesignTokens.ENEMY_SPECIAL
		"boss":
			color = DesignTokens.ENEMY_BOSS

	_body_mat = Tower.make_material(color, 0.0, 0.85)
	_body = MeshInstance3D.new()

	if archetype == "tank":
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(1.1, 0.8, 1.4) * scale_f
		_body.mesh = box
		_body.position = Vector3(0, 0.5 * scale_f, 0)
		# Snout.
		var snout: MeshInstance3D = MeshInstance3D.new()
		var snout_mesh: BoxMesh = BoxMesh.new()
		snout_mesh.size = Vector3(0.4, 0.3, 0.3) * scale_f
		snout.mesh = snout_mesh
		snout.material_override = Tower.make_material(Color(0.25, 0.22, 0.19), 0.0, 0.85)
		snout.position = Vector3(0, 0.45 * scale_f, 0.8 * scale_f)
		add_child(snout)
	elif archetype == "special":
		var cap: MeshInstance3D = MeshInstance3D.new()
		var cap_mesh: SphereMesh = SphereMesh.new()
		cap_mesh.radius = 0.55 * scale_f
		cap_mesh.height = 0.7 * scale_f
		cap.mesh = cap_mesh
		cap.material_override = _body_mat
		cap.position = Vector3(0, 0.75 * scale_f, 0)
		add_child(cap)
		var stem_mesh: CylinderMesh = CylinderMesh.new()
		stem_mesh.top_radius = 0.22 * scale_f
		stem_mesh.bottom_radius = 0.3 * scale_f
		stem_mesh.height = 0.6 * scale_f
		_body.mesh = stem_mesh
		_body.material_override = Tower.make_material(Color(0.45, 0.42, 0.36), 0.0, 0.85)
		_body.position = Vector3(0, 0.3 * scale_f, 0)
	else:
		var sphere: SphereMesh = SphereMesh.new()
		sphere.radius = 0.55 * scale_f
		sphere.height = 1.1 * scale_f
		_body.mesh = sphere
		_body.position = Vector3(0, 0.55 * scale_f, 0)
		if archetype == "fast":
			# Rabbit ears.
			for side in [-1.0, 1.0]:
				var ear: MeshInstance3D = MeshInstance3D.new()
				var ear_mesh: BoxMesh = BoxMesh.new()
				ear_mesh.size = Vector3(0.12, 0.5, 0.12)
				ear.mesh = ear_mesh
				ear.material_override = _body_mat
				ear.position = Vector3(0.2 * side, 1.25, 0)
				add_child(ear)
		if bool(def.get("isBoss", false)):
			var crown: MeshInstance3D = MeshInstance3D.new()
			var crown_mesh: CylinderMesh = CylinderMesh.new()
			crown_mesh.top_radius = 0.45
			crown_mesh.bottom_radius = 0.55
			crown_mesh.height = 0.35
			crown.mesh = crown_mesh
			crown.material_override = Tower.make_material(DesignTokens.TIER_4, 0.8, 0.3, 0.6)
			crown.position = Vector3(0, 1.35, 0)
			add_child(crown)

	if _body.mesh != null:
		_body.material_override = _body_mat
		add_child(_body)

	# Name label (bosses only, to keep the field clean).
	if bool(def.get("isBoss", false)):
		var label: Label3D = Label3D.new()
		label.font = FONT_KR
		label.text = str(def.get("name", ""))
		label.font_size = 72
		label.pixel_size = 0.014
		label.modulate = Color(DesignTokens.BRASS_LIGHT, 0.95)
		label.outline_size = 14
		label.outline_modulate = Color(0, 0, 0, 0.9)
		label.position = Vector3(0, 2.4, 0)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		add_child(label)


func _build_hp_bar() -> void:
	_hp_bg = Sprite3D.new()
	_hp_bg.texture = white_texture()
	_hp_bg.modulate = Color(0.1, 0.1, 0.1, 0.9)
	_hp_bg.pixel_size = 0.01
	_hp_bg.position = Vector3(0, 1.7, 0)
	_hp_bg.scale = Vector3(1.2, 0.12, 1)
	add_child(_hp_bg)
	_hp_fg = Sprite3D.new()
	_hp_fg.texture = white_texture()
	_hp_fg.modulate = Color(1.0, 0.322, 0.322, 0.95) # danger fill (ch. 12)
	_hp_fg.pixel_size = 0.01
	_hp_fg.position = Vector3(0, 1.7, 0.01)
	_hp_fg.scale = Vector3(1.2, 0.12, 1)
	add_child(_hp_fg)
	if bool(def.get("isBoss", false)):
		# Boss danger ring at the base — bosses read first (ch. 3).
		var boss_ring: MeshInstance3D = MeshInstance3D.new()
		var boss_ring_mesh: TorusMesh = TorusMesh.new()
		boss_ring_mesh.inner_radius = 0.85
		boss_ring_mesh.outer_radius = 1.0
		boss_ring.mesh = boss_ring_mesh
		boss_ring.material_override = Tower.make_material(DesignTokens.DANGER, 0.0, 0.5, 0.8)
		boss_ring.rotation_degrees = Vector3(90, 0, 0)
		boss_ring.scale = Vector3(1.0, 1.0, 0.5)
		boss_ring.position = Vector3(0, 0.06, 0)
		add_child(boss_ring)


func speed_now() -> float:
	var s: float = base_speed * TILE
	if _slow_time > 0.0:
		s *= 0.5 * (1.0 - float(def.get("slowResist", 0.0)))
	if _stun_time > 0.0:
		s = 0.0
	return s


func _process(delta: float) -> void:
	if not alive:
		return
	# Status timers.
	if _burn_time > 0.0:
		_burn_time -= delta
		hp -= _burn_dps * delta
		if hp <= 0.0:
			_die()
			return
	if _slow_time > 0.0:
		_slow_time -= delta
	if _stun_time > 0.0:
		_stun_time -= delta
	if _defense_down_time > 0.0:
		_defense_down_time -= delta
	var regen: float = float(def.get("regenPerSec", 0.0))
	if regen > 0.0:
		hp = minf(max_hp, hp + regen * max_hp * delta)
	# Move along the path.
	distance += speed_now() * delta
	if distance >= path_total:
		distance = path_total
		reached_core = true
		alive = false
		return
	var pos: Vector3 = _pos_at(distance)
	var next_pos: Vector3 = _pos_at(minf(distance + 0.5, path_total))
	var dir: Vector3 = next_pos - pos
	# Walking bob + squash (ground mobs); flying mobs hover.
	var hover: float = 1.1 if bool(def.get("flying", false)) else 0.0
	_bob_phase += delta * (6.0 + base_speed * 3.0)
	var bob: float = absf(sin(_bob_phase)) * 0.12
	global_position = Vector3(pos.x, hover + bob, pos.z)
	if dir.length() > 0.01:
		rotation.y = atan2(dir.x, dir.z)
	if _body != null:
		var squash: float = 1.0 + 0.08 * sin(_bob_phase * 2.0)
		_body.scale = Vector3(1.0, squash, 1.0)
	if _flash_time > 0.0:
		_flash_time -= delta
		if _flash_time <= 0.0 and _body_mat != null:
			_body_mat.emission_enabled = false
	# HP bar.
	if _hp_fg != null:
		var frac: float = clampf(hp / max_hp, 0.0, 1.0)
		_hp_fg.scale = Vector3(1.2 * frac, 0.12, 1)
		_hp_fg.position.x = -0.6 * (1.0 - frac)
		_hp_fg.modulate = Color(1.0, 0.322, 0.322, 0.95) # danger fill (ch. 12)


func _pos_at(dist: float) -> Vector3:
	if path_points.is_empty():
		return Vector3.ZERO
	if dist <= 0.0:
		return path_points[0] as Vector3
	for i in range(1, path_points.size()):
		if dist <= path_lengths[i]:
			var a: Vector3 = path_points[i - 1] as Vector3
			var b: Vector3 = path_points[i] as Vector3
			var seg: float = path_lengths[i] - path_lengths[i - 1]
			if seg <= 0.0:
				return b
			var t: float = (dist - path_lengths[i - 1]) / seg
			return a.lerp(b, t)
	return path_points[path_points.size() - 1] as Vector3


## Damage pipeline: dodge -> resist/armor -> shield -> hp. Returns damage dealt.
func take_damage(amount: float, damage_type: String, attacker_def: Dictionary = {}) -> float:
	if not alive:
		return 0.0
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	if rng.randf() < float(def.get("dodgeChance", 0.0)):
		return 0.0 # dodged
	var dmg: float = amount
	match damage_type:
		"physical":
			dmg *= 1.0 - float(def.get("physicalResist", 0.0))
			dmg -= float(def.get("armor", 0))
		"fire":
			dmg *= 1.0 - float(def.get("fireResist", 0.0))
		"frost":
			dmg *= 1.0 - float(def.get("frostResist", 0.0))
		"spark":
			dmg *= 1.0 - float(def.get("magicResist", 0.0))
	dmg = maxf(dmg, 1.0 if amount > 0.0 else 0.0)
	if _defense_down_time > 0.0:
		dmg *= 1.25
	# Crit.
	var crit_chance: float = float(attacker_def.get("critChance", 0.0))
	if crit_chance > 0.0 and rng.randf() < crit_chance:
		dmg *= 2.0
	# Shield absorbs first.
	if shield_pool > 0.0:
		var absorbed: float = minf(shield_pool, dmg)
		shield_pool -= absorbed
		dmg -= absorbed
	hp -= dmg
	_flash_time = 0.08
	if _body_mat != null:
		_body_mat.emission_enabled = true
		_body_mat.emission = Color(1, 1, 1)
		_body_mat.emission_energy_multiplier = 0.9
	# Status effects from the attacker's tower.
	var effects: Array = attacker_def.get("statusEffects", [])
	if "burn" in effects:
		_burn_time = 3.0
		_burn_dps = 3.0
	if "slow" in effects:
		if rng.randf() >= float(def.get("slowResist", 0.0)):
			_slow_time = 2.0
	if "stun" in effects:
		if rng.randf() < float(attacker_def.get("stunChance", 0.15)):
			_stun_time = 1.0
	if "defenseDown" in effects:
		_defense_down_time = 3.0
	if hp <= 0.0:
		_die()
	return dmg


func _die() -> void:
	if not alive:
		return
	alive = false
	died.emit(self)
	queue_free()
