extends SceneTree
## Bake the current Stage 1 procedural decoration into the editor-
## editable scene scenes/stages/stage1_decor.tscn (2026-11-30).
##
## Run: ~/godot/godot --headless --path . --script res://tools/bake_stage1_decor.gd
##
## HOW IT WORKS
##   Instantiates the real Battle (stage-1) and lets _ready() build
##   everything (terrain, procedural scenery, StageScenery densify +
##   user sprites). Then it moves the DECORATION nodes — tree line,
##   hills, clouds, sun glow, pond, meadow dressing, mushrooms,
##   fence, torches, edge dressing, sprite quads — under a new
##   "Stage1Decor" root (grouped + renamed for the editor) and saves
##   it as a PackedScene. All placements are deterministic (fixed
##   RNG seeds), so the baked scene IS the current look.
##
## NOT BAKED (stays code-built, gameplay/terrain):
##   ground slab + patches, path ribbon, slot pads, stream
##   (animated), butterflies (animated), well, merchant, obstacles,
##   core, entrance gates, lights, camera, HUD.
##
## Prints DECOR_BAKE_OK with per-group counts, or DECOR_BAKE_FAIL.

const OUT_PATH := "res://scenes/stages/stage1_decor.tscn"

# group name -> [catalog keys...] ("torches" is an Array in the catalog;
# "sprites" is special: the StageThemeProps container children)
const GROUPS := {
	"Trees": ["trunks", "canopy", "pines"],
	"Hills": ["hills"],
	"Clouds": ["clouds"],
	"SunGlow": ["glow"],
	"Pond": ["pond", "pond_foam"],
	"Meadow": ["tufts", "flowers", "clover", "dew", "bushes", "rocks"],
	"Mushrooms": ["mush_cap", "mush_stem"],
	"Fence": ["fence"],
	"Torches": ["torches"],
	"EdgeDressing": ["edge_pebbles", "edge_tufts"],
}

const NAMES := {
	"trunks": "Trunks", "canopy": "Canopies", "pines": "Pines",
	"hills": "Hills", "clouds": "Clouds", "glow": "SunGlow",
	"pond": "Pond", "pond_foam": "PondFoam",
	"tufts": "Tufts", "flowers": "Flowers", "clover": "Clover",
	"dew": "Dew", "bushes": "Bushes", "rocks": "Rocks",
	"mush_cap": "MushroomCaps", "mush_stem": "MushroomStems",
	"fence": "Fence",
	"edge_pebbles": "EdgePebbles", "edge_tufts": "EdgeTufts",
}

var _battle: Battle = null
var _step: int = 0


func _initialize() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	if gs != null:
		gs.set("selected_stage", "stage-1")
		gs.set("start_with_carryover", false)
	_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_battle)


func _process(_delta: float) -> bool:
	_step += 1
	if _step < 3:
		return false
	_bake()
	return true


func _bake() -> void:
	if _battle == null:
		print("DECOR_BAKE_FAIL: no battle")
		quit(1)
		return
	if str(_battle.stage.get("id", "")) != "stage-1":
		print("DECOR_BAKE_FAIL: battle is not stage-1 (got %s)" % str(_battle.stage.get("id", "")))
		quit(1)
		return
	var cat: Dictionary = StageScenery._catalog(_battle)
	var decor := Node3D.new()
	decor.name = "Stage1Decor"
	var total_instances: int = 0
	var total_nodes: int = 0
	for group_name in GROUPS.keys():
		var group := Node3D.new()
		group.name = group_name
		decor.add_child(group)
		for key in (GROUPS[group_name] as Array):
			if key == "torches":
				var ti: int = 0
				for t in (cat.get("torches", []) as Array):
					ti += 1
					# MeshMerge leaves auto names (@MeshInstance3D@N);
					# give the editor a readable one.
					(t as Node3D).name = "TorchMerged" if ti == 1 else "TorchMerged%d" % ti
					_move(t, group)
					total_nodes += 1
				continue
			var node: Node = cat.get(key)
			if node == null:
				print("DECOR_BAKE_FAIL: catalog missing '%s'" % key)
				quit(1)
				return
			(node as Node3D).name = str(NAMES.get(key, key))
			_move(node, group)
			total_nodes += 1
			total_instances += _instances(node)
	# Sprites: the 6 textured-quad MultiMeshes in StageThemeProps.
	var sprites_group: Node3D = decor.get_node("Sprites") as Node3D
	if sprites_group == null:
		sprites_group = Node3D.new()
		sprites_group.name = "Sprites"
		decor.add_child(sprites_group)
	var container: Node = _battle.get_node_or_null("StageThemeProps")
	if container == null:
		print("DECOR_BAKE_FAIL: no StageThemeProps container (sprites missing)")
		quit(1)
		return
	var sprite_names := {}
	for ch in container.get_children():
		if ch is MultiMeshInstance3D:
			var mmi := ch as MultiMeshInstance3D
			var mat: Material = mmi.material_override
			var tex_path: String = ""
			if mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_texture != null:
				tex_path = (mat as StandardMaterial3D).albedo_texture.resource_path
			var sname: String = "Sprite"
			if tex_path.ends_with("tree.png"):
				sname = "SpriteTree"
			elif tex_path.ends_with("mushroom.png"):
				sname = "SpriteMushroom"
			elif tex_path.ends_with("flowers.png"):
				sname = "SpriteFlowers"
			elif tex_path.ends_with("grass.png"):
				sname = "SpriteGrass"
			elif tex_path.ends_with("rock.png"):
				sname = "SpriteRock"
			elif tex_path.ends_with("river.png"):
				sname = "SpriteRiver"
			else:
				sname = "Sprite_" + tex_path.get_file().get_basename()
			mmi.name = sname
			_move(mmi, sprites_group)
			total_nodes += 1
			total_instances += _instances(mmi)
	# Carry the sprite bookkeeping metas onto the Sprites group so the
	# sprites probe can read them from the decor scene.
	for meta_key in ["stage1_sprite_origins", "stage1_sprite_count_tree",
			"stage1_sprite_count_mushroom", "stage1_sprite_count_flowers",
			"stage1_sprite_count_grass", "stage1_sprite_count_rock",
			"stage1_sprite_draws", "stage1_river_origins", "stage1_river_quads"]:
		if container.has_meta(meta_key):
			sprites_group.set_meta(meta_key, container.get_meta(meta_key))
	decor.set_meta("decor_baked_from", "procedural stage-1, 2026-11-30")
	decor.set_meta("decor_instance_total", total_instances)
	# PackedScene.pack() only includes nodes whose owner is the scene
	# root — runtime-built nodes have owner == null, so set it here
	# (recursively) or the saved scene comes out empty.
	_set_owners(decor, decor)
	var packed := PackedScene.new()
	var err: int = packed.pack(decor)
	if err != OK:
		print("DECOR_BAKE_FAIL: pack failed err=%d" % err)
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute("res://scenes/stages")
	err = ResourceSaver.save(packed, OUT_PATH)
	if err != OK:
		print("DECOR_BAKE_FAIL: save failed err=%d" % err)
		quit(1)
		return
	var f := FileAccess.open(OUT_PATH, FileAccess.READ)
	var size: int = int(f.get_length()) if f != null else -1
	print("DECOR_BAKE_OK nodes=%d instances=%d file_bytes=%d path=%s" % [
		total_nodes, total_instances, size, OUT_PATH])
	for group_name in GROUPS.keys():
		var g: Node = decor.get_node_or_null(group_name)
		if g != null:
			print("  [decor] %s: %d nodes" % [group_name, g.get_child_count()])
	var sg: Node = decor.get_node_or_null("Sprites")
	if sg != null:
		print("  [decor] Sprites: %d nodes" % sg.get_child_count())
	quit(0)


func _move(node: Node, group: Node) -> void:
	var parent: Node = node.get_parent()
	if parent != null:
		parent.remove_child(node)
	group.add_child(node)


func _set_owners(n: Node, owner_node: Node) -> void:
	for c in n.get_children():
		c.owner = owner_node
		_set_owners(c, owner_node)


func _instances(node: Node) -> int:
	if node is MultiMeshInstance3D:
		var mm: MultiMesh = (node as MultiMeshInstance3D).multimesh
		if mm != null:
			return mm.instance_count
	return 0
