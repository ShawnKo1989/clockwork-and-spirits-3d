extends SceneTree
## Probe: print the world-space AABB of each Kenney prop GLB so the
## prop scenes can be scaled to match the current Stage 1 look.
## Run: ~/godot/godot --headless --path . --script res://tools/probe_kenney_aabb.gd
## (SceneTree script; prints PROP_AABB lines, then quits.)

const DIR := "res://assets/props/kenney-nature-kit"


func _init() -> void:
	var files: Array = [
		"tree_oak", "tree_default", "tree_pineRoundA", "tree_small",
		"rock_largeA", "rock_smallA", "stone_smallFlatA",
		"flower_redA", "flower_yellowA", "grass_large",
		"mushroom_red", "mushroom_redGroup", "plant_bush",
		"fence_simple", "sign", "stump_round", "log", "campfire_logs",
	]
	for f in files:
		var path: String = DIR + "/" + f + ".glb"
		var packed: PackedScene = load(path) as PackedScene
		if packed == null:
			print("PROP_AABB %s LOAD_FAIL" % f)
			continue
		var inst: Node = packed.instantiate()
		root.add_child(inst)
		var box := AABB()
		var first: bool = true
		for mi in _collect_meshes(inst):
			var ab: AABB = (mi as MeshInstance3D).get_aabb()
			ab = (mi as MeshInstance3D).global_transform * ab
			if first:
				box = ab
				first = false
			else:
				box = box.merge(ab)
		print("PROP_AABB %s size=(%.2f, %.2f, %.2f) center=(%.2f, %.2f, %.2f)" % [
			f, box.size.x, box.size.y, box.size.z,
			box.position.x + box.size.x * 0.5,
			box.position.y + box.size.y * 0.5,
			box.position.z + box.size.z * 0.5])
		inst.queue_free()
	quit(0)


func _collect_meshes(n: Node) -> Array:
	var out: Array = []
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			out.append(cur)
		for c in cur.get_children():
			stack.append(c)
	return out
