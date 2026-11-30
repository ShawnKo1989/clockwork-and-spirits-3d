extends SceneTree
## Verify the baked decor scene loads standalone with the expected
## groups, nodes, and instance counts.
## Run: ~/godot/godot --headless --path . --script res://tools/verify_stage1_decor.gd
## Prints DECOR_LOAD_OK or DECOR_LOAD_FAIL.

# Expected MultiMesh instance counts from the procedural build
# (baked 2026-11-30; densify included).
const EXPECT := {
	"Trunks": 33, "Canopies": 72, "Pines": 27, "Hills": 10, "Clouds": 6,
	"Tufts": 300, "Flowers": 140, "Clover": 24, "Dew": 24,
	"Bushes": 48, "Rocks": 26, "MushroomCaps": 24, "MushroomStems": 24,
	"EdgePebbles": 58, "EdgeTufts": 60,
	"SpriteTree": 14, "SpriteMushroom": 18, "SpriteFlowers": 38,
	"SpriteGrass": 56, "SpriteRock": 14, "SpriteRiver": 3,
}

const EXPECT_GROUPS := ["Trees", "Hills", "Clouds", "SunGlow", "Pond",
	"Meadow", "Mushrooms", "Fence", "Torches", "EdgeDressing", "Sprites"]


func _init() -> void:
	var packed: PackedScene = load("res://scenes/stages/stage1_decor.tscn") as PackedScene
	if packed == null:
		print("DECOR_LOAD_FAIL: scene did not load")
		quit(1)
		return
	var decor: Node = packed.instantiate()
	root.add_child(decor)
	var bad: int = 0
	if decor.name != "Stage1Decor":
		print("DECOR_LOAD_FAIL: root name is %s" % decor.name)
		bad += 1
	for g in EXPECT_GROUPS:
		if decor.get_node_or_null(g) == null:
			print("DECOR_LOAD_FAIL: missing group %s" % g)
			bad += 1
	var total: int = 0
	for node_name in EXPECT.keys():
		var n: Node = _find(decor, node_name)
		if n == null:
			print("DECOR_LOAD_FAIL: missing node %s" % node_name)
			bad += 1
			continue
		if not (n is MultiMeshInstance3D):
			print("DECOR_LOAD_FAIL: %s is not a MultiMeshInstance3D" % node_name)
			bad += 1
			continue
		var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
		var got: int = mm.instance_count if mm != null else -1
		total += maxi(got, 0)
		if got != int(EXPECT[node_name]):
			print("DECOR_LOAD_FAIL: %s instances %d, expected %d" % [node_name, got, int(EXPECT[node_name])])
			bad += 1
		else:
			print("DECOR_LOAD_OK %s instances=%d" % [node_name, got])
	# Sprite bookkeeping metas carried onto the Sprites group.
	var sg: Node = decor.get_node_or_null("Sprites")
	if sg == null:
		print("DECOR_LOAD_FAIL: no Sprites group")
		bad += 1
	else:
		var origins: PackedVector3Array = sg.get_meta("stage1_sprite_origins", PackedVector3Array())
		if origins.size() != 140:
			print("DECOR_LOAD_FAIL: sprite origins %d, expected 140" % origins.size())
			bad += 1
		if int(sg.get_meta("stage1_sprite_draws", -1)) != 6:
			print("DECOR_LOAD_FAIL: sprite draws != 6")
			bad += 1
		if int(sg.get_meta("stage1_river_quads", -1)) != 3:
			print("DECOR_LOAD_FAIL: river quads != 3")
			bad += 1
	print("DECOR_LOAD total instances=%d (expected 1019)" % total)
	if total != 1019:
		print("DECOR_LOAD_FAIL: total mismatch")
		bad += 1
	if bad == 0:
		print("DECOR_LOAD_OK")
	else:
		print("DECOR_LOAD_FAIL bad=%d" % bad)
	quit(0 if bad == 0 else 1)


func _find(n: Node, node_name: String) -> Node:
	# Groups share names with their mesh child ("Hills" group holds a
	# "Hills" MultiMesh) — only match MultiMeshInstance3D nodes here.
	if n is MultiMeshInstance3D and n.name == node_name:
		return n
	for c in n.get_children():
		var hit: Node = _find(c, node_name)
		if hit != null:
			return hit
	return null
