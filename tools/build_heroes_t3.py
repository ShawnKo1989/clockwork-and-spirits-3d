#!/usr/bin/env python3
"""Build Tier-3 tower hero models 3-A..3-F and export each as text
.obj + .mtl (Godot imports OBJ natively; text files push through
the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_heroes_t3.py
Output: models/tower_3a.obj, tower_3b.obj (+ tower_3b_glow.obj:
        plasma core + vents, separate so tower.gd boosts ONLY its
        emission), tower_3c.obj (+ tower_3c_head.obj: ice cluster),
        tower_3d.obj (+ tower_3d_glow.obj: chest core),
        tower_3e.obj (+ tower_3e_glow.obj: crystal inlay strips),
        tower_3f.obj (+ tower_3f_glow.obj: rune strips + eyes)

3-G / 3-H are EXCLUDED (status "proposed" in data/towers.json).

Split rule (same as Tier 1/2): the BODY is one static mesh; the
rotating head stays procedural in tower.gd — except 3-C, whose
signature visual IS the head (ice cluster): its Blender mesh is
added to the head node in tower.gd instead. Scale matches the
procedural builders exactly (tier-1 s = 1.0; tower.gd scales by
1.0 + 0.14 * (tier - 1)).

Parents (data/recipes.json): 3-A = 2-A + 2-D + 1-A, 3-B = 2-B + 2-F
+ 1-D, 3-C = 2-C + 2-H + 1-E, 3-D = 2-E + 2-I + 1-F,
3-E = 2-G + 2-H + 1-C, 3-F = 2-D + 2-H + 1-E.
"""
import math
import os

import bpy

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")

# Palette matches scripts/theme.gd — warmed up for the visual pass
# (rust/stone/wood were reading as flat grey in-game; the merge
# flattens metallic/roughness, so albedo warmth is the only lever).
RUST = (0.48, 0.38, 0.28)
BRASS = (0.788, 0.592, 0.247)
BRASS_DARK = (0.541, 0.392, 0.125)
COPPER = (0.722, 0.451, 0.200)
WOOD = (0.50, 0.35, 0.18)
WOOD_DARK = (0.34, 0.22, 0.12)
STONE = (0.58, 0.55, 0.50)
STONE_DARK = (0.35, 0.30, 0.23)
FROST_STONE = (0.62, 0.68, 0.72)
FROST_TOP = (0.85, 0.92, 0.97)
CRYSTAL = (0.62, 0.35, 0.95)
ICE = (0.55, 0.82, 1.0)
FLAME = (1.0, 0.48, 0.16)
PLASMA = (1.0, 0.55, 0.15)
BOLT = (1.0, 0.85, 0.24)
IRON = (0.42, 0.44, 0.50)
WRAITH = (0.60, 0.85, 1.0)


def B(x, y, z):
    """Game coords (x right, y up, z forward) -> Blender coords
    (x right, y forward, z up)."""
    return (x, -z, y)


def game_euler(rx_deg, ry_deg, rz_deg):
    """Godot rotation_degrees (rx, ry, rz) -> Blender rotation_euler."""
    return (math.radians(rx_deg), math.radians(-rz_deg),
            math.radians(ry_deg))


def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for coll in (bpy.data.meshes, bpy.data.curves, bpy.data.materials):
        for block in list(coll):
            if block.users == 0:
                coll.remove(block)


def make_material(name, rgb, metallic=0.3, roughness=0.6,
                  emission=None, emission_strength=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def shade_smooth(obj):
    for poly in obj.data.polygons:
        poly.use_smooth = True


def shade_flat(obj):
    for poly in obj.data.polygons:
        poly.use_smooth = False


def lathe(name, profile, segments=48, mat=None):
    """Surface of revolution from [(radius, y), ...] bottom -> top."""
    verts = []
    rings = []
    for (r, y) in profile:
        ring = []
        for i in range(segments):
            a = 2.0 * math.pi * i / segments
            bx, by, bz = B(r * math.cos(a), y, r * math.sin(a))
            verts.append((bx, by, bz))
            ring.append(len(verts) - 1)
        rings.append(ring)
    faces = []
    for k in range(len(rings) - 1):
        for i in range(segments):
            j = (i + 1) % segments
            faces.append((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    if profile[0][0] > 0.001:
        c = len(verts)
        verts.append(B(0.0, profile[0][1], 0.0))
        for i in range(segments):
            j = (i + 1) % segments
            faces.append((c, rings[0][j], rings[0][i]))
    if profile[-1][0] > 0.001:
        c = len(verts)
        verts.append(B(0.0, profile[-1][1], 0.0))
        for i in range(segments):
            j = (i + 1) % segments
            faces.append((c, rings[-1][i], rings[-1][j]))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    shade_smooth(obj)
    cap_count = segments * (2 if profile[0][0] > 0.001 and profile[-1][0] > 0.001 else 1)
    for poly in obj.data.polygons[-cap_count:]:
        poly.use_smooth = False
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def torus(name, major, minor, pos, mat, major_seg=48, minor_seg=16):
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major, minor_radius=minor,
        major_segments=major_seg, minor_segments=minor_seg,
        location=pos)
    obj = bpy.context.active_object
    obj.name = name
    shade_smooth(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def cylinder(name, radius, depth, pos, mat, vertices=32,
             rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=pos,
        rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    shade_smooth(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def sphere(name, radius, pos, mat, segments=32, rings=16,
           scale=(1.0, 1.0, 1.0)):
    bpy.ops.mesh.primitive_uv_sphere_add(
        segments=segments, ring_count=rings, radius=radius, location=pos)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    shade_smooth(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def cone(name, radius, depth, pos, mat, rot=(0.0, 0.0, 0.0),
         vertices=12):
    bpy.ops.mesh.primitive_cone_add(
        vertices=vertices, radius1=radius, radius2=0.0, depth=depth,
        location=pos, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    shade_smooth(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def box_beveled(name, size, pos, mat, rot=(0.0, 0.0, 0.0), bevel=0.02):
    bpy.ops.mesh.primitive_cube_add(location=pos, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = obj.modifiers.new("soften", "BEVEL")
    mod.width = bevel
    mod.segments = 2
    bpy.ops.object.modifier_apply(modifier=mod.name)
    shade_smooth(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def box_game(name, size, pos, mat, rot=(0.0, 0.0, 0.0), bevel=0.02):
    """Bevelled box placed with a GAME-coordinate size (x, y up, z)."""
    return box_beveled(name, (size[0], size[2], size[1]), pos, mat,
                       rot=rot, bevel=bevel)


def flat_gear(name, radius, teeth, thickness, pos, mat,
              hub_frac=0.8, tooth_radial=0.16, tooth_tang=0.14):
    """Gear lying flat (axis = game Y): hub cylinder + bevelled teeth."""
    gear = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(gear)
    gear.location = B(*pos)
    hub = cylinder(name + "_hub", radius * hub_frac, thickness,
                   (0.0, 0.0, 0.0), mat, vertices=32)
    hub.parent = gear
    for i in range(teeth):
        a = 2.0 * math.pi * i / teeth
        tooth = box_beveled(
            name + "_tooth", (tooth_radial, tooth_tang, thickness * 0.9),
            (math.cos(a) * radius, math.sin(a) * radius, 0.0), mat,
            bevel=0.012)
        tooth.rotation_euler = (0.0, 0.0, -a)
        tooth.parent = gear
    return gear


def side_gear(name, radius, teeth, thickness, pos, mat, **kw):
    """Flat gear turned to face +x (game), like the 1-A flank gear."""
    gear = flat_gear(name, radius, teeth, thickness, pos, mat, **kw)
    gear.rotation_euler = game_euler(0.0, 0.0, 90.0)
    return gear


def coil(name, turns, radius, y0, y1, tube, mat):
    """True helix tube (curve bevel -> mesh), like the 1-A spring."""
    pts = []
    steps = turns * 16
    for i in range(steps + 1):
        t = i / steps
        a = 2.0 * math.pi * turns * t
        pts.append(B(radius * math.cos(a), y0 + (y1 - y0) * t,
                     radius * math.sin(a)))
    curve = bpy.data.curves.new(name + "_curve", "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = tube
    curve.bevel_resolution = 3
    curve.resolution_u = 4
    spline = curve.splines.new("POLY")
    spline.points.add(len(pts) - 1)
    for p, co in zip(spline.points, pts):
        p.co = (*co, 1.0)
    coil_obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(coil_obj)
    coil_obj.data.materials.append(mat)
    bpy.ops.object.select_all(action="DESELECT")
    coil_obj.select_set(True)
    bpy.context.view_layer.objects.active = coil_obj
    bpy.ops.object.convert(target="MESH")
    converted = bpy.context.active_object
    if converted is not None and converted.type == "MESH":
        converted.name = name
        shade_smooth(converted)
    return converted


def crystal_shard(name, radius, height, pos, tilt=(0.0, 0.0, 0.0), mat=None):
    """Hexagonal crystal shard: 6-gon prism (lower 70%) + pyramid tip,
    FLAT shaded so the facets read as crystal."""
    seg = 6
    y0, y1, y2 = 0.0, height * 0.7, height
    verts = []
    for (r, y) in [(radius, y0), (radius * 0.92, y1)]:
        for i in range(seg):
            a = 2.0 * math.pi * i / seg
            verts.append(B(r * math.cos(a), y, r * math.sin(a)))
    tip = len(verts)
    verts.append(B(0.0, y2, 0.0))
    bottom = len(verts)
    verts.append(B(0.0, y0, 0.0))
    faces = []
    for i in range(seg):
        j = (i + 1) % seg
        faces.append((i, j, seg + j, seg + i))          # prism sides
        faces.append((seg + i, seg + j, tip))           # pyramid tip
        faces.append((bottom, j, i))                    # bottom cap
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    shade_flat(obj)
    obj.location = B(*pos)
    obj.rotation_euler = game_euler(*tilt)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def export(name):
    out = os.path.join(OUT_DIR, name + ".obj")
    os.makedirs(OUT_DIR, exist_ok=True)
    bpy.ops.wm.obj_export(
        filepath=out,
        export_materials=True,
        export_smooth_groups=True,
        apply_modifiers=True,
        forward_axis="NEGATIVE_Z",
        up_axis="Y",
    )
    print("HERO_OK", out)


# ---------------------------------------------------------------- 3-A
# 개틀링 발리스타 (2-A + 2-D + 1-A): heavy rust clockwork body with
# wooden side panels, big flank gear, forward ballista limbs + bow
# bar, top ammo box. Head stays procedural (3-barrel gatling).
def build_3a():
    clear_scene()
    rust = make_material("rust", RUST, metallic=0.25, roughness=0.85)
    wood = make_material("wood", WOOD, metallic=0.05, roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    lathe("body", [
        (0.62, 0.18), (0.64, 0.32), (0.55, 0.60), (0.58, 0.90),
        (0.50, 1.08), (0.42, 1.12),
    ], segments=48, mat=rust)
    cylinder("band_low", 0.64, 0.06, B(0.0, 0.34, 0.0), brass_dark,
             vertices=48)
    cylinder("band_high", 0.58, 0.06, B(0.0, 0.92, 0.0), brass_dark,
             vertices=48)
    # Wooden side panels (ballista frame cheeks) + brass rivets.
    for side in (-1.0, 1.0):
        box_game("panel", (0.10, 0.70, 0.55), B(0.60 * side, 0.70, 0.0),
                 wood, bevel=0.02)
        for dz in (-0.15, 0.15):
            sphere("panel_rivet", 0.035, B(0.66 * side, 0.70, dz),
                   brass, segments=12, rings=8)
    # Brass trim ring at the body foot.
    torus("trim_foot", 0.62, 0.03, B(0.0, 0.20, 0.0), brass)
    # Big flank gear + small counter-gear.
    side_gear("gear_big", 0.38, 10, 0.10, (-0.68, 0.70, 0.10), brass)
    side_gear("gear_small", 0.24, 8, 0.08, (0.66, 0.45, -0.15), brass)
    # Forward ballista limbs, splayed outward so they read as a bow
    # (not a handle) + crossbar at mid-limb + brass-capped bow bar.
    for side in (-1.0, 1.0):
        box_game("limb", (0.14, 0.95, 0.14),
                 B(0.48 * side, 1.05, 0.30), wood,
                 rot=game_euler(28.0, 0.0, -28.0 * side), bevel=0.015)
    box_game("bow_bar", (1.30, 0.10, 0.12), B(0.0, 1.30, 0.52), wood,
             bevel=0.015)
    for side in (-1.0, 1.0):
        sphere("bow_cap", 0.07, B(0.65 * side, 1.30, 0.52), brass,
               segments=12, rings=8)
    # Top ammo box + coil.
    box_game("ammo", (0.45, 0.22, 0.45), B(0.0, 1.22, -0.15), brass_dark,
             bevel=0.02)
    coil("coil", 2, 0.20, 1.12, 1.30, 0.04, brass)
    export("tower_3a")


# ---------------------------------------------------------------- 3-B
# 플라즈마 용광로 (2-B + 2-F + 1-D): wide stone/brass furnace body,
# chimney stack, side pipes. Plasma core + vents are a SEPARATE
# export (tower_3b_glow.obj) so tower.gd boosts ONLY its emission.
def build_3b_body():
    clear_scene()
    stone = make_material("stone_dark", STONE_DARK, metallic=0.1,
                          roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    lathe("body", [
        (0.68, 0.18), (0.72, 0.35), (0.62, 0.75), (0.60, 1.00),
        (0.50, 1.15), (0.42, 1.20),
    ], segments=48, mat=stone)
    torus("ring_low", 0.68, 0.04, B(0.0, 0.38, 0.0), brass)
    torus("ring_high", 0.58, 0.04, B(0.0, 1.00, 0.0), brass)
    torus("rim", 0.40, 0.035, B(0.0, 1.20, 0.0), brass_dark)
    # Chimney stack on the back-left + cap.
    cylinder("chimney", 0.18, 0.70, B(-0.50, 1.30, -0.30), brass_dark,
             vertices=24)
    cylinder("chimney_cap", 0.24, 0.08, B(-0.50, 1.68, -0.30), brass,
             vertices=24)
    # Brass trim ring at the furnace foot + rivets on the rim.
    torus("trim_foot", 0.68, 0.035, B(0.0, 0.20, 0.0), brass)
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0
        sphere("rim_rivet", 0.04, B(0.40 * math.cos(a), 1.20,
                                     0.40 * math.sin(a)), brass,
               segments=12, rings=8)
    # Side feed pipes (horizontal, into the body).
    for z in (-0.30, 0.30):
        pipe = cylinder("pipe", 0.06, 0.50, B(0.62, 0.70, z), brass,
                        vertices=12, rot=game_euler(0.0, 0.0, 90.0))
    # Dragon-handle horns (1-D heritage), tilted outward.
    for side in (-1.0, 1.0):
        cone("horn", 0.10, 0.32, B(0.62 * side, 0.95, 0.0), brass,
             rot=game_euler(0.0, 0.0, -35.0 * side), vertices=12)
    export("tower_3b")


def build_3b_glow():
    clear_scene()
    plasma = make_material("plasma", PLASMA, metallic=0.0, roughness=0.4,
                           emission=PLASMA, emission_strength=2.2)
    # Glowing plasma core window on the front + vent slits below it
    # + glowing top disc (bigger core reads at camera distance).
    sphere("core", 0.40, B(0.0, 0.78, 0.48), plasma,
           segments=32, rings=16, scale=(1.0, 1.0, 0.6))
    for i in range(3):
        x = -0.22 + 0.22 * i
        box_game("vent_%d" % i, (0.10, 0.34, 0.02), B(x, 0.42, 0.62),
                 plasma, bevel=0.008)
    cylinder("top_disc", 0.20, 0.05, B(0.0, 1.22, 0.0), plasma,
             vertices=24)
    export("tower_3b_glow")


# ---------------------------------------------------------------- 3-C
def build_3c_body():
    clear_scene()
    frost = make_material("frost_stone", FROST_STONE, metallic=0.05,
                          roughness=0.9)
    top = make_material("frost_top", FROST_TOP, metallic=0.0,
                        roughness=0.5)
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25)
    # Tall tapered frost spire (2-C + 2-H heritage) with snow rings
    # and small ice shards around the base.
    lathe("spire", [
        (0.62, 0.18), (0.60, 0.40), (0.45, 0.90), (0.35, 1.30),
        (0.22, 1.55), (0.12, 1.65),
    ], segments=48, mat=frost)
    torus("snow_ring_low", 0.44, 0.035, B(0.0, 0.90, 0.0), top)
    torus("snow_ring_high", 0.30, 0.03, B(0.0, 1.30, 0.0), top)
    cylinder("base_slab", 0.62, 0.12, B(0.0, 0.20, 0.0), frost,
             vertices=48)
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0 + math.pi / 6.0
        crystal_shard("base_shard_%d" % i, 0.09, 0.40,
                      (0.55 * math.cos(a), 0.22, 0.55 * math.sin(a)),
                      (10.0 * math.cos(a), 0.0, 10.0 * math.sin(a)), ice)
    # Ice trim ring at the spire foot.
    torus("trim_foot", 0.60, 0.03, B(0.0, 0.22, 0.0), ice)
    export("tower_3c")


def build_3c_head():
    clear_scene()
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25,
                        emission=ICE, emission_strength=1.2)
    # 5-shard ice cluster, bigger than 1-E (head-local, head at y 0.8)
    # + 2 satellite shards so the cluster reads wider.
    shards = [
        ((0.0, 0.55, 0.0), 0.27, 1.50, (0.0, 0.0, 0.0)),
        ((-0.32, 0.40, 0.12), 0.16, 0.90, (12.0, 0.0, 6.0)),
        ((0.32, 0.42, 0.10), 0.16, 0.95, (-12.0, 0.0, -6.0)),
        ((0.10, 0.35, -0.30), 0.14, 0.75, (8.0, 0.0, 4.0)),
        ((-0.12, 0.32, -0.28), 0.13, 0.65, (-8.0, 0.0, -4.0)),
        ((0.24, 0.28, 0.30), 0.10, 0.50, (10.0, 0.0, 5.0)),
        ((-0.24, 0.28, 0.30), 0.10, 0.50, (-10.0, 0.0, -5.0)),
    ]
    for i, (pos, r, h, tilt) in enumerate(shards):
        crystal_shard("shard_%d" % i, r, h, pos, tilt, ice)
    export("tower_3c_head")


# ---------------------------------------------------------------- 3-D
# 뇌전 골렘 (2-E + 2-I + 1-F): bulky iron golem torso, shoulder pads,
# arms, leg blocks. Chest core is a SEPARATE glow export.
def build_3d_body():
    clear_scene()
    iron = make_material("iron", IRON, metallic=0.5, roughness=0.5)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    copper = make_material("copper", COPPER, metallic=0.8, roughness=0.35)
    box_game("base", (1.00, 0.30, 0.90), B(0.0, 0.15, 0.0), iron,
             bevel=0.03)
    for side in (-1.0, 1.0):
        box_game("leg", (0.35, 0.50, 0.50), B(0.25 * side, 0.55, 0.0),
                 iron, bevel=0.03)
    box_game("torso", (0.95, 0.85, 0.70), B(0.0, 1.00, 0.0), iron,
             bevel=0.04)
    # Shoulder pads (flattened spheres) + hanging arms.
    for side in (-1.0, 1.0):
        sphere("shoulder", 0.28, B(0.50 * side, 1.32, 0.0), copper,
               segments=24, rings=16, scale=(1.0, 0.8, 1.0))
        cylinder("arm", 0.12, 0.70, B(0.55 * side, 0.85, 0.10), iron,
                 vertices=16)
        sphere("fist", 0.16, B(0.55 * side, 0.48, 0.10), brass,
               segments=16, rings=12)
    # Brass belt band around the torso + brass trim ring at the base.
    box_game("belt", (0.99, 0.10, 0.74), B(0.0, 0.72, 0.0), brass,
             bevel=0.015)
    torus("trim_base", 0.50, 0.03, B(0.0, 0.30, 0.0), brass)
    for (rx, rz) in [(-0.30, 0.38), (0.30, 0.38), (-0.50, 0.0),
                     (0.50, 0.0)]:
        sphere("belt_rivet", 0.04, B(rx, 0.72, rz), brass,
               segments=12, rings=8)
    export("tower_3d")


def build_3d_glow():
    clear_scene()
    bolt = make_material("bolt", BOLT, metallic=0.1, roughness=0.3,
                         emission=BOLT, emission_strength=2.4)
    # Glowing chest core disc facing +z + four core studs (bigger).
    core = cylinder("core", 0.26, 0.06, B(0.0, 1.05, 0.38), bolt,
                    vertices=32, rot=game_euler(90.0, 0.0, 0.0))
    for side in (-1.0, 1.0):
        sphere("stud", 0.07, B(0.32 * side, 1.05, 0.36), bolt,
               segments=12, rings=8)
        sphere("stud_up", 0.06, B(0.20 * side, 1.28, 0.36), bolt,
               segments=12, rings=8)
    export("tower_3d_glow")


# ---------------------------------------------------------------- 3-E
# 공명하는 오벨리스크 (2-G + 2-H + 1-C): square tapered stone obelisk
# (4-segment lathe, rotated 45 deg so flat faces face +/-x/z), brass
# bands, stone base. Crystal inlay strips are a SEPARATE glow export.
def build_3e_body():
    clear_scene()
    stone = make_material("stone", STONE, metallic=0.1, roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    box_game("base", (1.10, 0.28, 1.10), B(0.0, 0.14, 0.0), stone,
             bevel=0.03)
    ob = lathe("obelisk", [
        (0.55, 0.28), (0.50, 0.60), (0.38, 1.40), (0.30, 1.70),
        (0.02, 1.85),
    ], segments=4, mat=stone)
    ob.rotation_euler = game_euler(0.0, 45.0, 0.0)
    shade_flat(ob)
    # Brass bands (square rings) around the obelisk.
    box_game("band_low", (0.80, 0.08, 0.80), B(0.0, 0.60, 0.0), brass,
             bevel=0.015)
    box_game("band_high", (0.60, 0.08, 0.60), B(0.0, 1.20, 0.0), brass,
             bevel=0.015)
    # Gold trim ring on the base slab + corner studs.
    gold = make_material("gold", (0.85, 0.65, 0.20), metallic=0.85,
                         roughness=0.3)
    torus("trim_base", 0.55, 0.03, B(0.0, 0.28, 0.0), gold)
    for cx in (-0.45, 0.45):
        for cz in (-0.45, 0.45):
            cylinder("base_stud", 0.06, 0.30, B(cx, 0.30, cz), gold,
                     vertices=12)
    export("tower_3e")


def build_3e_glow():
    clear_scene()
    cry = make_material("crystal", CRYSTAL, metallic=0.1, roughness=0.3,
                        emission=CRYSTAL, emission_strength=1.4)
    # Crystal inlay strips on the 4 faces (face plane at ~0.32 from
    # center at mid height; slight inward tilt matches the taper) —
    # wider now so they read at the isometric camera distance.
    for (x, z, ry) in [(0.33, 0.0, 0.0), (-0.33, 0.0, 0.0),
                       (0.0, 0.33, 90.0), (0.0, -0.33, 90.0)]:
        box_game("inlay", (0.08, 1.00, 0.02), B(x, 0.90, z), cry,
                 rot=game_euler(0.0, ry, 0.0), bevel=0.008)
    export("tower_3e_glow")


# ---------------------------------------------------------------- 3-F
# 망령 소환비 (2-D + 2-H + 1-E): dark stone stele slab, base slab,
# horned top. Rune strips + eyes are a SEPARATE glow export.
def build_3f_body():
    clear_scene()
    stone = make_material("stone_dark", STONE_DARK, metallic=0.1,
                          roughness=0.9)
    frost = make_material("frost_stone", FROST_STONE, metallic=0.05,
                          roughness=0.9)
    box_game("base", (1.00, 0.25, 1.00), B(0.0, 0.12, 0.0), stone,
             bevel=0.03)
    box_game("stele", (0.70, 1.45, 0.35), B(0.0, 0.95, 0.0), stone,
             bevel=0.03)
    # Horned top (two tilted cones) + pale cap slab.
    for side in (-1.0, 1.0):
        cone("horn", 0.11, 0.36, B(0.30 * side, 1.78, 0.0), stone,
             rot=game_euler(0.0, 0.0, -30.0 * side), vertices=12)
    box_game("cap", (0.74, 0.08, 0.39), B(0.0, 1.66, 0.0), frost,
             bevel=0.015)
    # Brass trim ring on the base slab.
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    torus("trim_base", 0.50, 0.03, B(0.0, 0.25, 0.0), brass)
    export("tower_3f")


def build_3f_glow():
    clear_scene()
    wraith = make_material("wraith", WRAITH, metallic=0.05,
                           roughness=0.25, emission=WRAITH,
                           emission_strength=1.6)
    # 3 horizontal rune strips on the front face (face at z = 0.175)
    # + 2 glowing eyes above them — wider strips, bigger eyes.
    for i, y in enumerate((0.70, 1.00, 1.30)):
        box_game("rune_%d" % i, (0.46, 0.06, 0.02), B(0.0, y, 0.19),
                 wraith, bevel=0.008)
    for side in (-1.0, 1.0):
        sphere("eye", 0.065, B(0.12 * side, 1.50, 0.19), wraith,
               segments=12, rings=8)
    export("tower_3f_glow")


if __name__ == "__main__":
    build_3a()
    build_3b_body()
    build_3b_glow()
    build_3c_body()
    build_3c_head()
    build_3d_body()
    build_3d_glow()
    build_3e_body()
    build_3e_glow()
    build_3f_body()
    build_3f_glow()
    print("HEROES_T3_DONE")
