class_name MeshMerge
extends RefCounted
## Merges many small primitive MeshInstance3D parts into a few meshes
## with vertex colors, so a tower/enemy costs a handful of draw calls
## instead of one per part per surface (+ a shadow pass per surface).
## Visuals are preserved: same geometry, same transforms, same albedo
## colors (albedo goes into vertex colors). Metallic/roughness/emission
## are per-group compromises, not per-part:
##   - matte group: one material (metallic 0.35, roughness 0.6)
##   - glow group: one material, element-colored emission (energy 2.2
##     by default: bright sunlit meadow needs a stronger core glow to
##     read; callers may pass a lower energy for light crystals/ice)
## Transparent parts are never merged (their alpha needs its own draw)
## and keep their own node (with shadows off). Animated nodes
## (tower head, enemy body/wings, muzzle flash) are excluded by the
## caller and keep working exactly as before.
## Static cost of the merge itself is one-time at setup; the merged
## meshes are plain ArrayMesh resources, reproducible as text.

static var _mat_cache: Dictionary = {}


static func vertex_material(metallic: float, roughness: float, emission: Color, emission_energy: float) -> StandardMaterial3D:
	var key: String = "%.2f|%.2f|%s|%.2f" % [metallic, roughness, emission.to_html(), emission_energy]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.metallic = metallic
	m.roughness = roughness
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	_mat_cache[key] = m
	return m


## Transform of `node` relative to `ancestor`, composed by walking up
## the local transforms. Works whether or not the nodes are in the
## scene tree yet (towers are built in setup() before add_child).
static func _relative_xform(node: Node3D, ancestor: Node3D) -> Transform3D:
	var t: Transform3D = node.transform
	var p: Node = node.get_parent()
	while p != null and p != ancestor:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


## Collects mergeable parts under `ancestor` (not descending into
## `skip_subtrees`). One part per (MeshInstance3D, surface): imported
## meshes (Blender OBJ hero models) carry one material per surface,
## while primitives carry one material per node — per-surface parts
## handle both. Returns Array of Dictionaries:
## {mesh, surface, xform, color, emission_energy, emission_color,
## transparent, node}
static func _collect(ancestor: Node3D, exclude: Array, skip_subtrees: Array) -> Array:
	var parts: Array = []
	var stack: Array = []
	for c in ancestor.get_children():
		stack.append(c)
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if skip_subtrees.has(n):
			continue
		if n is MeshInstance3D and not exclude.has(n):
			var mi := n as MeshInstance3D
			var mesh: Mesh = mi.mesh
			if mesh == null:
				continue
			for si in range(mesh.get_surface_count()):
				# Node-level override wins; otherwise the surface's own
				# material (imported OBJ/MTL materials live here).
				var mat: StandardMaterial3D = mi.material_override as StandardMaterial3D
				if mat == null:
					mat = mesh.surface_get_material(si) as StandardMaterial3D
				var col: Color = Color.WHITE
				var emission_energy: float = 0.0
				var emission_col: Color = Color.WHITE
				var transparent: bool = false
				if mat != null:
					col = mat.albedo_color
					if mat.emission_enabled:
						emission_energy = mat.emission_energy_multiplier
						emission_col = mat.emission
					if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or col.a < 1.0:
						transparent = true
				if transparent:
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					continue
				parts.append({
					"mesh": mesh,
					"surface": si,
					"xform": _relative_xform(mi, ancestor),
					"color": col,
					"emission_energy": emission_energy,
					"emission_color": emission_col,
					# Instance id, not the Node: one node owns several
					# surfaces, and a freed Node reference errors on
					# any access — the id stays a plain int.
					"node_id": mi.get_instance_id(),
				})
		for c in n.get_children():
			stack.append(c)
	return parts


## MeshDataTool only accepts ArrayMesh, but our parts are primitives
## (CylinderMesh/BoxMesh/SphereMesh) — so read the triangles straight
## from the mesh with surface_get_arrays(), which works on any Mesh.
## Only the part's own surface is read (imported meshes have many).
static func _append_mesh(st: SurfaceTool, mesh: Mesh, surface: int, xform: Transform3D, color: Color) -> void:
	var nbasis: Basis = xform.basis.orthonormalized()
	var arrays: Array = mesh.surface_get_arrays(surface)
	if arrays.is_empty():
		return
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if verts.is_empty():
		return
	if indices.is_empty():
		# Non-indexed: vertices are already a triangle soup.
		for vi in range(verts.size()):
			var nrm: Vector3 = Vector3.UP
			if vi < normals.size():
				nrm = (nbasis * normals[vi]).normalized()
			st.set_normal(nrm)
			st.set_color(color)
			st.add_vertex(xform * verts[vi])
	else:
		for ii in range(indices.size()):
			var vi: int = indices[ii]
			var nrm2: Vector3 = Vector3.UP
			if vi < normals.size():
				nrm2 = (nbasis * normals[vi]).normalized()
			st.set_normal(nrm2)
			st.set_color(color)
			st.add_vertex(xform * verts[vi])


static func _merge_group(parts: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(parts.size()):
		var p: Dictionary = parts[i]
		# Subtle per-part brightness variation (±3.5%, deterministic
		# by part index): flat uniform colors are a big part of the
		# "Lego block" look; this breaks it up for free.
		var c: Color = p["color"] as Color
		var jitter: float = 1.0 + 0.035 * sin(float(i) * 2.39 + 0.7)
		c = Color(c.r * jitter, c.g * jitter, c.b * jitter, c.a)
		_append_mesh(st, p["mesh"] as Mesh, int(p["surface"]), p["xform"] as Transform3D, c)
	var m: ArrayMesh = st.commit()
	if m == null or m.get_surface_count() == 0:
		return null
	return m


## Merges all mergeable MeshInstance3D descendants of `ancestor` into
## at most two meshes (matte + glow) and frees the original part nodes.
## `glow_energy` is the merged glow mesh's emission energy (default
## 2.2 — bright sunlit meadow needs a stronger core glow to read).
## Light-colored crystals/ice blow out to white at 2.2, so the frost
## and magic lines pass 1.0 (Ch.78 white-tower fix) — the glow still
## reads, but the crystal keeps its blue instead of washing white.
## Created meshes have shadows OFF; the caller turns shadows on for the
## one mesh that should cast (tower base). Returns {"matte": mi|null,
## "glow": mi|null}. Originals are freed IMMEDIATELY (not queue_free):
## the merge runs during setup, before anything references the parts,
## and an immediate free keeps draw-call estimates correct in the same
## frame a tower/enemy is created (a deferred free would double-count
## old parts + new merged mesh for a frame).
static func merge_groups(ancestor: Node3D, exclude: Array, skip_subtrees: Array, element_color: Color, glow_energy: float = 2.2) -> Dictionary:
	var parts: Array = _collect(ancestor, exclude, skip_subtrees)
	var matte: Array = []
	var glow: Array = []
	for p in parts:
		if float(p["emission_energy"]) > 0.0:
			glow.append(p)
		else:
			matte.append(p)
	var out: Dictionary = {"matte": null, "glow": null}
	# Instance ids of nodes already freed (one node can own several
	# surfaces, so it appears in several parts).
	var freed: Dictionary = {}
	if not matte.is_empty():
		var merged: ArrayMesh = _merge_group(matte)
		if merged != null:
			var mi := MeshInstance3D.new()
			mi.mesh = merged
			mi.material_override = vertex_material(0.35, 0.6, Color.WHITE, 0.0)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ancestor.add_child(mi)
			out["matte"] = mi
			for p in matte:
				_free_part_node(p, freed)
		# Merge failed: keep the original parts (never assign a null mesh).
	if not glow.is_empty():
		var merged2: ArrayMesh = _merge_group(glow)
		if merged2 != null:
			var gi := MeshInstance3D.new()
			gi.mesh = merged2
			gi.material_override = vertex_material(0.1, 0.4, element_color, glow_energy)
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ancestor.add_child(gi)
			out["glow"] = gi
			for p in glow:
				_free_part_node(p, freed)
	return out


## Frees a merged part's original node exactly once. instance_from_id
## is safe to call even if the node was already freed (returns null).
static func _free_part_node(p: Dictionary, freed: Dictionary) -> void:
	var nid: int = int(p["node_id"])
	if freed.has(nid):
		return
	freed[nid] = true
	var node: Object = instance_from_id(nid)
	if node != null and node is Node:
		(node as Node).free()
