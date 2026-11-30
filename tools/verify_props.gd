extends SceneTree
## Verify every prop-box scene loads and has a sane AABB.
## Run: ~/godot/godot --headless --path . --script res://tools/verify_props.gd
## Prints PROP_OK / PROP_FAIL per scene, then PROP_VERIFY_OK / FAIL.

const DIR := "res://scenes/props"


func _init() -> void:
	var files: Array = [
		"prop_tree_oak", "prop_tree_default", "prop_tree_pine", "prop_tree_small",
		"prop_rock_large", "prop_rock_small", "prop_pebble",
		"prop_flower_red", "prop_flower_yellow", "prop_grass_tuft",
		"prop_mushroom", "prop_mushroom_group", "prop_bush",
		"prop_fence", "prop_sign", "prop_stump", "prop_log",
		"prop_torch", "prop_campfire",
	]
	var bad: int = 0
	for f in files:
		var packed: PackedScene = load(DIR + "/" + f + ".tscn") as PackedScene
		if packed == null:
			print("PROP_FAIL %s load" % f)
			bad += 1
			continue
		var inst: Node = packed.instantiate()
		root.add_child(inst)
		var box := AABB()
		var first: bool = true
		for mi in _collect_meshes(inst):
			# global_transform is not propagated yet in a SceneTree
			# script's _init — compose the local chain manually.
			var t: Transform3D = (mi as MeshInstance3D).transform
			var p: Node = (mi as Node).get_parent()
			while p != null and p != inst:
				if p is Node3D:
					t = (p as Node3D).transform * t
				p = p.get_parent()
			if inst is Node3D:
				t = (inst as Node3D).transform * t
			var ab: AABB = t * (mi as MeshInstance3D).get_aabb()
			if first:
				box = ab
				first = false
			else:
				box = box.merge(ab)
		if first or box.size.y <= 0.0:
			print("PROP_FAIL %s empty aabb" % f)
			bad += 1
		else:
			print("PROP_OK %s size=(%.2f, %.2f, %.2f) center=(%.2f, %.2f, %.2f)" % [
				f, box.size.x, box.size.y, box.size.z,
				box.position.x + box.size.x * 0.5,
				box.position.y + box.size.y * 0.5,
				box.position.z + box.size.z * 0.5])
		inst.queue_free()
	if bad == 0:
		print("PROP_VERIFY_OK")
	else:
		print("PROP_VERIFY_FAIL bad=%d" % bad)
	quit(0 if bad == 0 else 1)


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
