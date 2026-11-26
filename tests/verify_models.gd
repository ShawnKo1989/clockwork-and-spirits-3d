extends Node
## Visual-quality-pass model probe (Agent B).
## Run: godot --headless --path <project> res://tests/verify_models.tscn
## Loads every models/*.obj, reports surface/triangle counts and the
## AABB footprint, and fails when a model is missing, empty, or
## wider than the 2.0 tile (half-extent > 1.0 in x or z, unscaled —
## tower.gd scales up to 1.7x on top, so the unscaled model must fit).
## Prints VERIFY_MODELS_OK on success, VERIFY_MODELS_FAIL otherwise.

var _failures: Array = []


func _ready() -> void:
	var dir: DirAccess = DirAccess.open("res://models")
	if dir == null:
		_failures.append("models dir missing")
		_finish()
		return
	var files: PackedStringArray = dir.get_files()
	var objs: Array = []
	for f in files:
		if f.ends_with(".obj"):
			objs.append(f)
	objs.sort()
	print("models: %d .obj files" % objs.size())
	var total_tris: int = 0
	for f in objs:
		var path: String = "res://models/" + f
		var mesh: Mesh = load(path) as Mesh
		if mesh == null:
			_failures.append("%s failed to load" % f)
			print("[FAIL] %s failed to load" % f)
			continue
		var surfaces: int = mesh.get_surface_count()
		var tris: int = 0
		for si in range(surfaces):
			var arrays: Array = mesh.surface_get_arrays(si)
			if arrays.is_empty():
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			tris += (idx.size() / 3) if not idx.is_empty() else (verts.size() / 3)
		total_tris += tris
		var aabb: AABB = mesh.get_aabb()
		var hx: float = maxf(absf(aabb.position.x), absf(aabb.end.x))
		var hz: float = maxf(absf(aabb.position.z), absf(aabb.end.z))
		var flag: String = ""
		if hx > 1.0 or hz > 1.0:
			_failures.append("%s footprint x=%.2f z=%.2f over 2.0 tile" % [f, hx, hz])
			flag = " [FAIL footprint]"
		print("%-28s surfaces=%d tris=%d size=(%.2f, %.2f, %.2f) half=(%.2f, %.2f)%s" % [
			f, surfaces, tris, aabb.size.x, aabb.size.y, aabb.size.z, hx, hz, flag])
	print("total triangles: %d" % total_tris)
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("VERIFY_MODELS_OK")
		get_tree().quit(0)
	else:
		print("VERIFY_MODELS_FAIL: %s" % str(_failures))
		get_tree().quit(1)
