extends SceneTree
## Debug: dump the node tree of one prop scene.

func _init() -> void:
	var packed: PackedScene = load("res://scenes/props/prop_tree_oak.tscn") as PackedScene
	print("packed: ", packed)
	var inst: Node = packed.instantiate()
	root.add_child(inst)
	_dump(inst, 0)
	quit(0)


func _dump(n: Node, depth: int) -> void:
	var pad: String = ""
	for i in range(depth):
		pad += "  "
	var extra: String = ""
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		extra = " mesh=%s aabb=%s" % [str(mi.mesh), str(mi.get_aabb())]
	print("%s%s (%s)%s" % [pad, n.name, n.get_class(), extra])
	for c in n.get_children():
		_dump(c, depth + 1)
