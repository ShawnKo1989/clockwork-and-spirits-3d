class_name BenchPreview
extends SubViewportContainer
## Live 3D preview of a tower for the bench: the SAME Tower builder
## as the field, in its own small viewport, slowly rotating — so the
## bench tower and the field tower are recognizably the same model.
## No text: the model IS the identity (the name sits below it).

var _tower: Tower = null
var _spin: float = 0.0
var _spin_enabled: bool = true
var _silhouette: bool = false

# Shared black unshaded material for silhouette previews (one instance
# for every silhouette, so 30+ hidden recipes stay cheap).
static var _silhouette_mat: StandardMaterial3D = null


static func _get_silhouette_material() -> StandardMaterial3D:
	if _silhouette_mat == null:
		_silhouette_mat = StandardMaterial3D.new()
		_silhouette_mat.albedo_color = Color.BLACK
		_silhouette_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _silhouette_mat


## Spinning live preview (bench): the original behavior, unchanged.
## `preview_size` is the viewport in pixels (default 96x84); the
## bench uses 64x56 for towers without an illustration so every
## bench item stays the same height as the illustration items.
func setup(tdef: Dictionary, preview_size: Vector2i = Vector2i(96, 84)) -> void:
	_build_preview(tdef, SubViewport.UPDATE_ALWAYS, true, preview_size)


## Static preview (recipe book, revealed result): one render, no spin.
func setup_static(tdef: Dictionary) -> void:
	_build_preview(tdef, SubViewport.UPDATE_ONCE, false)


## Silhouette preview (recipe book, undiscovered result): static, and
## every mesh renders as a flat black shape; the name label is hidden.
func setup_silhouette(tdef: Dictionary) -> void:
	_silhouette = true
	_build_preview(tdef, SubViewport.UPDATE_ONCE, false)
	if _tower != null:
		_tower.hide_label()
		var mat: StandardMaterial3D = _get_silhouette_material()
		for mesh_node in _tower.find_children("*", "MeshInstance3D", true, false):
			(mesh_node as MeshInstance3D).material_override = mat


func _build_preview(tdef: Dictionary, update_mode: int, spin: bool, preview_size: Vector2i = Vector2i(96, 84)) -> void:
	_spin_enabled = spin
	custom_minimum_size = Vector2(preview_size)
	var vp := SubViewport.new()
	vp.size = preview_size
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.render_target_update_mode = update_mode
	add_child(vp)
	# Ambient light so the model never renders pitch black on one side.
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.72, 0.74, 0.8)
	e.ambient_light_energy = 1.0
	env.environment = e
	vp.add_child(env)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -30, 0)
	light.light_energy = 1.1
	# Draw-call audit (2026-11-26): shadows OFF in the preview
	# viewport. There is no ground plane for a shadow to fall on, so
	# the shadow pass was pure waste — one extra shadow draw per
	# bench item, scaling with bench size (30+ items before stacking).
	light.shadow_enabled = false
	vp.add_child(light)
	var cam := Camera3D.new()
	cam.position = Vector3(2.6, 2.3, 2.6)
	cam.fov = 32.0
	cam.current = true
	vp.add_child(cam)
	# setup() runs before this preview enters the tree, so use
	# look_at_from_position() (plain look_at() errors outside the tree).
	cam.look_at_from_position(Vector3(2.6, 2.3, 2.6), Vector3(0, 0.85, 0), Vector3.UP)
	_tower = Tower.new()
	vp.add_child(_tower)
	_tower.setup(tdef, Vector2i(-1, -1))
	_tower.hide_label()
	_tower.set_selected(false)


func _process(delta: float) -> void:
	# Slow turntable so the silhouette reads from every angle.
	# Static / silhouette previews never spin.
	if _spin_enabled and _tower != null:
		_spin += delta * 0.5
		_tower.rotation.y = _spin
