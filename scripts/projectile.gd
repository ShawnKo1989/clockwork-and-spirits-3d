class_name Projectile
extends Node3D
## Visible projectile: a glowing sphere that flies to the target enemy
## and applies damage on arrival. Chain lightning reuses this with
## instant jumps (see Battle._fire_chain).

var target: Enemy = null
var damage: float = 0.0
var damage_type: String = "physical"
var attacker_def: Dictionary = {}
var speed: float = 20.0
var battle: Node = null
var _done: bool = false
var _mesh: MeshInstance3D = null
var _arc_height: float = 0.0 # fireballs fly a lobbed arc (visual only)
var _flown: float = 0.0
var _total_dist: float = 1.0
var _embers: Array = [] # fire only: small trailing ember spheres
var _ember_phase: float = 0.0


func setup(from_pos: Vector3, target_enemy: Enemy, dmg: float, dtype: String, atk_def: Dictionary, owner_battle: Node) -> void:
	# Position is set before add_child; battle is at the origin so
	# local == global here.
	position = from_pos
	target = target_enemy
	damage = dmg
	damage_type = dtype
	attacker_def = atk_def
	battle = owner_battle
	_total_dist = maxf(0.5, from_pos.distance_to(target_enemy.global_position))
	var color: Color = DesignTokens.projectile_color(dtype)
	# M5 tier scaling: higher tiers throw bigger projectiles with
	# longer trails (element coloring unchanged). scale = 1.0 (T1)
	# -> 2.10 (T6) via Battle.tier_visual_scale; the streak (trail)
	# grows a little slower than the core so T6 reads big, not long.
	var tier_scale: float = Battle.tier_visual_scale(int(atk_def.get("tier", 1)))
	var radius: float = 0.16
	var streak: Vector3 = Vector3(0.7, 0.7, 2.4)
	# Per-element flight character (visual only — damage/speed of the
	# game logic is unchanged; speed here is flight speed only).
	match dtype:
		"fire":
			# Lobbed fireball: big, slow, arcing, with an ember trail.
			radius = 0.22
			streak = Vector3(0.9, 0.9, 3.0)
			speed = 16.0
			_arc_height = 0.9
		"frost":
			# Crystal shard: small pale needle, fast and straight.
			radius = 0.13
			streak = Vector3(0.45, 0.45, 3.2)
			speed = 24.0
		"spark":
			# Lightning bolt: thin, near-white, fastest.
			radius = 0.12
			streak = Vector3(0.35, 0.35, 3.8)
			speed = 30.0
		"physical":
			radius = 0.16
			streak = Vector3(0.7, 0.7, 2.4)
			speed = 20.0
		_:
			radius = 0.15
			streak = Vector3(0.7, 0.7, 2.6)
			speed = 20.0
	# M5: apply the tier scale on top of the per-element base size.
	radius *= tier_scale
	streak = Vector3(streak.x * tier_scale, streak.y * tier_scale, streak.z * (1.0 + 0.6 * (tier_scale - 1.0)))
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	mesh.mesh = sphere
	# Ch.82: emission 0.6, not 2.5 — the old 2.5 clipped the pastel
	# albedo above 1.0 on every channel, so every tower fired a
	# WHITE blob. The color is now the saturated element color
	# (DesignTokens.projectile_color); 0.6 keeps the hue after the
	# emission is added to the lit albedo (1.2 still clipped the
	# red/green channels to yellow-white in renders).
	mesh.material_override = Tower.make_material(color, 0.0, 0.3, 0.6)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Streak: elongated along the flight axis (guide ch. 13 — a line +
	# a core point). Same single mesh, no extra draw calls.
	mesh.scale = streak
	_mesh = mesh
	add_child(mesh)
	if dtype == "fire":
		# Two ember spheres trailing behind the fireball (look_at
		# points -Z at the target, so "behind" is +Z). Two extra
		# draws only while a fireball is flying.
		for i in range(2):
			var ember := MeshInstance3D.new()
			var es: SphereMesh = SphereMesh.new()
			es.radius = (0.09 - 0.03 * float(i)) * tier_scale
			es.height = es.radius * 2.0
			ember.mesh = es
			# Ch.82: fire-element orange, emission 0.8 — the old
			# (1.0, 0.76, 0.5) x 2.2 ember read white.
			ember.material_override = Tower.make_material(DesignTokens.element_color("fire"), 0.0, 0.4, 0.8)
			ember.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ember.position = Vector3(0, 0, (0.45 + 0.4 * float(i)) * tier_scale)
			add_child(ember)
			_embers.append(ember)


func _process(delta: float) -> void:
	if _done:
		return
	if target == null or not is_instance_valid(target) or not target.alive:
		_done = true
		queue_free()
		return
	var target_pos: Vector3 = target.global_position + Vector3(0, 0.6, 0)
	var to_target: Vector3 = target_pos - global_position
	# Face the flight direction so the streak lies along the path.
	if to_target.length() > 0.01:
		look_at(target_pos, Vector3.UP)
	var step: float = speed * delta
	_flown += step
	# Lobbed arc (fire only): the visual mesh rises mid-flight while
	# the node itself homes straight at the target.
	if _arc_height > 0.0 and _mesh != null:
		var frac: float = clampf(_flown / _total_dist, 0.0, 1.0)
		var arc: float = sin(frac * PI) * _arc_height
		_mesh.position.y = arc
		_ember_phase += delta * 20.0
		for i in range(_embers.size()):
			var ember: MeshInstance3D = _embers[i]
			ember.position.y = arc * (0.9 - 0.1 * float(i))
			var es: float = 1.0 + 0.25 * sin(_ember_phase + float(i) * 2.0)
			ember.scale = Vector3.ONE * es
	if to_target.length() <= step + 0.1:
		_done = true
		if battle != null and battle.has_method("_on_projectile_hit"):
			battle._on_projectile_hit(self, target)
		queue_free()
		return
	global_position += to_target.normalized() * step
