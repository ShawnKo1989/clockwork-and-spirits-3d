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


func setup(from_pos: Vector3, target_enemy: Enemy, dmg: float, dtype: String, atk_def: Dictionary, owner_battle: Node) -> void:
	# Position is set before add_child; battle is at the origin so
	# local == global here.
	position = from_pos
	target = target_enemy
	damage = dmg
	damage_type = dtype
	attacker_def = atk_def
	battle = owner_battle
	var color: Color = Color(1, 0.9, 0.4)
	match dtype:
		"fire":
			color = Color(1.0, 0.45, 0.15)
		"frost":
			color = Color(0.45, 0.75, 1.0)
		"spark":
			color = Color(1.0, 0.85, 0.25)
		"physical":
			color = Color(0.8, 0.8, 0.85)
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	mesh.mesh = sphere
	mesh.material_override = Tower.make_material(color, 0.0, 0.3, 2.5)
	add_child(mesh)


func _process(delta: float) -> void:
	if _done:
		return
	if target == null or not is_instance_valid(target) or not target.alive:
		_done = true
		queue_free()
		return
	var target_pos: Vector3 = target.global_position + Vector3(0, 0.6, 0)
	var to_target: Vector3 = target_pos - global_position
	var step: float = speed * delta
	if to_target.length() <= step + 0.1:
		_done = true
		if battle != null and battle.has_method("_on_projectile_hit"):
			battle._on_projectile_hit(self, target)
		queue_free()
		return
	global_position += to_target.normalized() * step
