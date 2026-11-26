#!/usr/bin/env python3
"""Build Tier-1 tower hero models 1-B..1-F (1-A already exists) and
export each as text .obj + .mtl (Godot imports OBJ natively; text
files push through the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_heroes_t1.py
Output: models/tower_1b.obj, tower_1c_body.obj, tower_1c_head.obj,
        tower_1d.obj, tower_1e_body.obj, tower_1e_head.obj,
        tower_1f_body.obj, tower_1f_head.obj (+ .mtl each)

Split rule (same as 1-A): the BODY is one static mesh; the rotating
head stays procedural in tower.gd (aim / recoil / muzzle flash) —
except 1-C / 1-E / 1-F, whose signature visual IS the head
(crystal cluster / ice cluster / lightning bolt): for those the
Blender mesh is added to the head node in tower.gd instead.
Scale matches the procedural builders exactly (tier-1 s = 1.0).

Shared techniques: lathed profiles, bevelled boxes, flat gears,
hexagonal crystal shards (flat facets), true helix coils.
"""
import math
import os

import bpy

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")

# Palette matches scripts/theme.gd — warmed up for the visual pass:
# rust/stone/wood were reading as flat grey in-game (the merge flattens
# metallic/roughness, so albedo warmth is the only lever).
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
BOLT = (1.0, 0.85, 0.24)


def B(x, y, z):
    """Game coords (x right, y up, z forward) -> Blender coords
    (x right, y forward, z up)."""
    return (x, -z, y)


def game_euler(rx_deg, ry_deg, rz_deg):
    """Godot rotation_degrees (rx, ry, rz) -> Blender rotation_euler.
    Derived from B(): game Rx -> Blender Rx, game Ry -> Blender Rz,
    game Rz -> Blender Ry(-angle). Fine for the small tilts used here."""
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
    """Surface of revolution from [(radius, y), ...] bottom -> top,
    in LOCAL coords (base at profile y values, centered on origin)."""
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
    """Bevelled box placed in the world with a GAME-coordinate size
    (x right, y up, z forward). Blender dimensions are (x, y, z) in
    Blender space = (game x, game z, game y), so y/z must swap —
    passing game sizes straight to box_beveled silently builds a
    0.9-tall pedestal out of a 0.5-tall one (caught by the probe)."""
    return box_beveled(name, (size[0], size[2], size[1]), pos, mat,
                       rot=rot, bevel=bevel)


def flat_gear(name, radius, teeth, thickness, pos, mat,
              hub_frac=0.8, tooth_radial=0.16, tooth_tang=0.14):
    """Gear lying flat (axis = game Y): hub cylinder + bevelled teeth
    arranged radially in the local XY plane of a parent empty."""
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
    FLAT shaded so the facets read as crystal. Built in local coords
    (base at y=0), placed at pos with a small tilt."""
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


# ---------------------------------------------------------------- 1-B
def build_1b():
    clear_scene()
    wood = make_material("wood", WOOD, metallic=0.05, roughness=0.9)
    wood_dark = make_material("wood_dark", WOOD_DARK, metallic=0.05,
                              roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    # Big flat gear base (procedural: r 0.62, 8 teeth, y 0.22).
    flat_gear("gear_base", 0.62, 8, 0.10, (0.0, 0.22, 0.0), brass,
              tooth_radial=0.16, tooth_tang=0.14)
    # Dark base block + tall totem pillar (bevelled, carved feel).
    box_game("base_block", (0.5, 0.25, 0.5), B(0.0, 0.35, 0.0),
             wood_dark, bevel=0.02)
    box_game("pillar", (0.42, 1.0, 0.42), B(0.0, 0.78, 0.0),
             wood, bevel=0.03)
    # Brass bands around the pillar.
    cylinder("band_low", 0.27, 0.07, B(0.0, 0.50, 0.0), brass, vertices=32)
    cylinder("band_high", 0.27, 0.07, B(0.0, 1.08, 0.0), brass, vertices=32)
    # Bevelled cap block where the pillar meets the head (y ~1.24).
    box_game("cap", (0.5, 0.12, 0.5), B(0.0, 1.24, 0.0), wood_dark,
             bevel=0.02)
    # Brass trim ring at the pillar foot + rivet studs on the cap face.
    torus("trim_foot", 0.30, 0.03, B(0.0, 0.42, 0.0), brass)
    for cx in (-0.15, 0.15):
        sphere("cap_rivet", 0.035, B(cx, 1.24, 0.26), brass,
               segments=12, rings=8)
    export("tower_1b")


# ---------------------------------------------------------------- 1-C
def build_1c_body():
    clear_scene()
    stone = make_material("stone", STONE, metallic=0.1, roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    # Stone base slab (bevelled) + 4 brass corner studs.
    box_game("base", (1.05, 0.28, 1.05), B(0.0, 0.14, 0.0), stone,
             bevel=0.03)
    for cx in (-0.42, 0.42):
        for cz in (-0.42, 0.42):
            cylinder("stud", 0.09, 0.30, B(cx, 0.30, cz), brass,
                     vertices=16)
    # Brass trim ring around the slab's top edge.
    torus("trim", 0.52, 0.03, B(0.0, 0.28, 0.0), brass)
    # Front gear facing +z (procedural: r 0.2, 7 teeth, (0, 0.32, 0.55)).
    gear = bpy.data.objects.new("gear_front", None)
    bpy.context.collection.objects.link(gear)
    gear.location = B(0.0, 0.32, 0.55)
    gear.rotation_euler = (math.pi / 2.0, 0.0, 0.0)
    hub = cylinder("gear_front_hub", 0.16, 0.07, (0.0, 0.0, 0.0), brass,
                   vertices=24)
    hub.parent = gear
    for i in range(7):
        a = 2.0 * math.pi * i / 7.0
        tooth = box_beveled(
            "gear_front_tooth", (0.07, 0.06, 0.06),
            (math.cos(a) * 0.20, math.sin(a) * 0.20, 0.0), brass,
            bevel=0.01)
        tooth.rotation_euler = (0.0, 0.0, -a)
        tooth.parent = gear
    export("tower_1c_body")


def build_1c_head():
    clear_scene()
    cry = make_material("crystal", CRYSTAL, metallic=0.1, roughness=0.3,
                        emission=CRYSTAL, emission_strength=1.4)
    # 5-shard cluster (procedural table, head-local coords) + 2 small
    # satellite shards at the front base so the cluster reads wider.
    shards = [
        ((0.0, 0.55, 0.0), 0.25, 1.30, (0.0, 0.0, 0.0)),
        ((-0.30, 0.40, 0.12), 0.17, 0.85, (12.0, 0.0, 6.0)),
        ((0.30, 0.42, 0.10), 0.17, 0.90, (-12.0, 0.0, -6.0)),
        ((0.10, 0.35, -0.28), 0.14, 0.70, (8.0, 0.0, 4.0)),
        ((-0.12, 0.32, -0.26), 0.13, 0.62, (-8.0, 0.0, -4.0)),
        ((0.22, 0.28, 0.30), 0.09, 0.45, (10.0, 0.0, 5.0)),
        ((-0.22, 0.28, 0.30), 0.09, 0.45, (-10.0, 0.0, -5.0)),
    ]
    for i, (pos, r, h, tilt) in enumerate(shards):
        crystal_shard("shard_%d" % i, r, h, pos, tilt, cry)
    export("tower_1c_head")


# ---------------------------------------------------------------- 1-D
def build_1d():
    clear_scene()
    stone = make_material("stone_dark", STONE_DARK, metallic=0.1,
                          roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    # Stone foot + brass ring + lathed brazier bowl with rim.
    cylinder("foot", 0.64, 0.30, B(0.0, 0.15, 0.0), stone, vertices=48)
    torus("ring_low", 0.50, 0.035, B(0.0, 0.32, 0.0), brass)
    # Brass trim ring on the foot's top edge + rivets on the bowl.
    torus("trim_foot", 0.60, 0.03, B(0.0, 0.30, 0.0), brass)
    for i, ang in enumerate((-30.0, 0.0, 30.0)):
        a = math.radians(ang)
        sphere("bowl_rivet_%d" % i, 0.04,
               B(0.52 * math.sin(a), 0.55, 0.52 * math.cos(a)), brass,
               segments=12, rings=8)
    bowl = lathe("bowl", [
        (0.34, 0.32), (0.48, 0.38), (0.55, 0.52), (0.53, 0.62),
        (0.50, 0.68),
    ], segments=48, mat=brass)
    bowl.location = B(0.0, 0.0, 0.0)
    torus("rim", 0.48, 0.035, B(0.0, 0.68, 0.0), brass_dark)
    # Brass-dark mid band breaks up the big smooth bowl.
    torus("band_mid", 0.54, 0.03, B(0.0, 0.52, 0.0), brass_dark)
    # Dragon-handle horns, tilted outward +-35 deg (thicker now).
    for side in (-1.0, 1.0):
        horn = bpy.ops.mesh.primitive_cone_add(
            vertices=12, radius1=0.11, radius2=0.0, depth=0.36,
            location=B(0.62 * side, 0.62, 0.0))
        obj = bpy.context.active_object
        obj.name = "horn"
        obj.rotation_euler = game_euler(0.0, 0.0, -35.0 * side)
        shade_smooth(obj)
        obj.data.materials.append(brass)
    export("tower_1d")


# ---------------------------------------------------------------- 1-E
def build_1e_body():
    clear_scene()
    frost = make_material("frost_stone", FROST_STONE, metallic=0.05,
                          roughness=0.9)
    top = make_material("frost_top", FROST_TOP, metallic=0.0,
                        roughness=0.5)
    # Frosty pedestal (bevelled) + pale top slab + ice trim ring +
    # small ice shards at the slab corners.
    box_game("pedestal", (0.9, 0.5, 0.9), B(0.0, 0.25, 0.0), frost,
             bevel=0.03)
    box_game("top_slab", (0.96, 0.07, 0.96), B(0.0, 0.52, 0.0), top,
             bevel=0.015)
    ice_m = make_material("ice_trim", ICE, metallic=0.05, roughness=0.25)
    torus("trim", 0.48, 0.03, B(0.0, 0.50, 0.0), ice_m)
    for cx in (-0.40, 0.40):
        for cz in (-0.40, 0.40):
            crystal_shard("corner_shard", 0.07, 0.30, (cx, 0.55, cz),
                          (8.0, 0.0, 8.0), ice_m)
    export("tower_1e_body")


def build_1e_head():
    clear_scene()
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25,
                        emission=ICE, emission_strength=1.0)
    shards = [
        ((0.0, 0.50, 0.0), 0.23, 1.20, (0.0, 0.0, 0.0)),
        ((-0.28, 0.35, 0.10), 0.15, 0.75, (14.0, 0.0, 7.0)),
        ((0.28, 0.38, 0.08), 0.15, 0.80, (-14.0, 0.0, -7.0)),
        ((0.08, 0.30, -0.26), 0.12, 0.60, (10.0, 0.0, 5.0)),
        ((-0.10, 0.28, -0.24), 0.11, 0.55, (-10.0, 0.0, -5.0)),
        ((0.20, 0.28, 0.28), 0.09, 0.45, (10.0, 0.0, 5.0)),
        ((-0.20, 0.28, 0.28), 0.09, 0.45, (-10.0, 0.0, -5.0)),
    ]
    for i, (pos, r, h, tilt) in enumerate(shards):
        crystal_shard("shard_%d" % i, r, h, pos, tilt, ice)
    export("tower_1e_head")


# ---------------------------------------------------------------- 1-F
def build_1f_body():
    clear_scene()
    copper = make_material("copper", COPPER, metallic=0.8, roughness=0.35)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    # Copper helix coil (3 turns, thicker tube) + center brass rod +
    # brass base disc + stone insulator ring.
    cylinder("base_disc", 0.50, 0.10, B(0.0, 0.05, 0.0), brass,
             vertices=48)
    coil("coil", 3, 0.50, 0.25, 0.85, 0.08, copper)
    cylinder("rod", 0.10, 0.80, B(0.0, 0.50, 0.0), brass, vertices=16)
    stone_m = make_material("stone_dark", STONE_DARK, metallic=0.1,
                            roughness=0.9)
    torus("insulator", 0.12, 0.03, B(0.0, 0.55, 0.0), stone_m)
    export("tower_1f_body")


def build_1f_head():
    clear_scene()
    bolt = make_material("bolt", BOLT, metallic=0.1, roughness=0.3,
                         emission=BOLT, emission_strength=2.6)
    # Zigzag bolt: 3 bevelled segments + tip spark (head-local).
    segs = [
        ((0.10, 0.35, 0.0), (0.14, 0.70, 0.06), 25.0),
        ((-0.08, 0.85, 0.0), (0.14, 0.60, 0.06), -30.0),
        ((0.05, 1.25, 0.0), (0.12, 0.50, 0.06), 20.0),
    ]
    for i, (pos, size, rot_z) in enumerate(segs):
        obj = box_game("bolt_%d" % i, size, B(*pos), bolt,
                       rot=game_euler(0.0, 0.0, rot_z), bevel=0.02)
    sphere("tip", 0.13, B(0.10, 1.50, 0.0), bolt, segments=24, rings=12)
    # 3 orbiting spark orbs around the bolt.
    for i in range(3):
        a = 2.0 * math.pi * i / 3.0
        sphere("orb_%d" % i, 0.07,
               B(0.35 * math.cos(a), 0.90, 0.35 * math.sin(a)), bolt,
               segments=16, rings=8)
    export("tower_1f_head")


if __name__ == "__main__":
    build_1b()
    build_1c_body()
    build_1c_head()
    build_1d()
    build_1e_body()
    build_1e_head()
    build_1f_body()
    build_1f_head()
    print("HEROES_T1_DONE")
