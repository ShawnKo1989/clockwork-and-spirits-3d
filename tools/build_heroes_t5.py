#!/usr/bin/env python3
"""Build Tier-5 tower hero models 5-A..5-D and export each as text
.obj + .mtl (Godot imports OBJ natively; text files push through
the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_heroes_t5.py
Output: models/tower_5a.obj (siege engine, no glow),
        tower_5b.obj (+ tower_5b_glow.obj: sun disc + ray tips),
        tower_5c.obj (+ tower_5c_glow.obj: crown jewel + chest gem),
        tower_5d.obj (+ tower_5d_glow.obj: akashic core crystal)

5-E / 5-F are EXCLUDED (status "proposed" in data/towers.json).

Split rule (same as Tier 1/2/3): the BODY is one static mesh; the
rotating head stays procedural in tower.gd (5-D is a support tower:
floating orb + halo head, like 3-E/3-F). Scale matches the
procedural builders exactly (tier-1 s = 1.0; tower.gd scales by
1.0 + 0.14 * (tier - 1)).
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


# NOTE: `scale` is in BLENDER axes (x, y, z) = game (X, Z, Y):
# to squash a sphere vertically (game Y) use scale=(1, 1, k);
# to flatten it in depth (game Z) use scale=(1, k, 1).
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



# Extra palette for the M5 models (base palette comes from T3).
GOLD = (0.85, 0.65, 0.20)
GOLD_DARK = (0.60, 0.44, 0.14)
VIOLET = (0.65, 0.55, 0.98)
DARKVIOLET = (0.16, 0.13, 0.25)
EMBER = (1.0, 0.45, 0.10)
OBSIDIAN = (0.10, 0.09, 0.11)
PALE = (0.88, 0.86, 0.80)
STEEL = (0.55, 0.58, 0.62)
DARKSTEEL = (0.22, 0.23, 0.26)
SUN = (1.0, 0.75, 0.25)
RED = (0.72, 0.20, 0.18)
BONE = (0.90, 0.88, 0.80)
FUR = (0.45, 0.35, 0.25)
SLIME = (0.45, 0.75, 0.35)
LEAF = (0.30, 0.60, 0.25)
TAN = (0.78, 0.62, 0.42)
BOAR = (0.42, 0.32, 0.24)
CAPRED = (0.75, 0.25, 0.25)
CREAM = (0.92, 0.88, 0.78)
ETHER = (0.37, 0.84, 0.55)
LAVENDER = (0.55, 0.50, 0.75)
EYE_RED = (1.0, 0.15, 0.15)
PARCHMENT = (0.88, 0.82, 0.68)


# ---------------------------------------------------------------- 5-A
# 오메가 공성 병기 (physical): huge siege engine — chassis, 4 big
# wheels, triple cannon barrels, ammo rack. No glow export.
# Head: triple cannon (bigger than the 3-A gatling head).
def build_5a_body():
    clear_scene()
    dark = make_material("darksteel", DARKSTEEL, metallic=0.55,
                         roughness=0.5)
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    box_game("chassis", (1.30, 0.30, 0.90), B(0.0, 0.25, 0.0), dark,
             bevel=0.03)
    box_game("hull", (1.10, 0.45, 0.80), B(0.0, 0.65, 0.0), steel,
             bevel=0.03)
    box_game("hull_band", (1.14, 0.08, 0.84), B(0.0, 0.65, 0.0),
             brass_dark, bevel=0.015)
    # 4 big wheels (facing +/-x) + brass hubs.
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            wheel = cylinder("wheel", 0.28, 0.12,
                             B(0.55 * sx, 0.28, 0.32 * sz), dark,
                             vertices=24, rot=game_euler(0.0, 0.0, 90.0))
            hub = cylinder("hub", 0.10, 0.14,
                           B(0.55 * sx, 0.28, 0.32 * sz), brass,
                           vertices=16, rot=game_euler(0.0, 0.0, 90.0))
    # Triple cannon barrels pointing +z + muzzle rings.
    for x in (-0.30, 0.0, 0.30):
        barrel = cylinder("barrel", 0.11, 0.90, B(x, 1.05, 0.25), dark,
                          vertices=20, rot=game_euler(90.0, 0.0, 0.0))
        ring = torus("muzzle_ring", 0.11, 0.025, B(x, 1.05, 0.68),
                     brass)
        ring.rotation_euler = game_euler(90.0, 0.0, 0.0)
    # Ammo rack + top hatch.
    box_game("ammo", (0.50, 0.30, 0.30), B(-0.35, 1.00, -0.35),
             brass_dark, bevel=0.02)
    cylinder("hatch", 0.20, 0.08, B(0.30, 0.95, -0.20), brass,
             vertices=20)
    # Gold trim ring on the chassis + rivets on the hull band +
    # brass front bumper.
    box_game("chassis_trim", (1.34, 0.06, 0.94), B(0.0, 0.40, 0.0),
             brass, bevel=0.015)
    for x in (-0.40, 0.0, 0.40):
        sphere("hull_rivet", 0.04, B(x, 0.65, 0.42), brass,
               segments=12, rings=8)
    box_game("bumper", (1.00, 0.12, 0.08), B(0.0, 0.25, 0.46), brass,
             bevel=0.02)
    export("tower_5a")


# ---------------------------------------------------------------- 5-B
# 태양의 화신 라 (fire): golden sun disc with ray spikes on a brass
# pedestal. Inner disc + ray tips are a separate glow export.
# Head: flame orb.
def build_5b_body():
    clear_scene()
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    lathe("pedestal", [
        (0.60, 0.18), (0.64, 0.35), (0.50, 0.70), (0.42, 0.85),
    ], segments=48, mat=brass)
    torus("pedestal_ring", 0.55, 0.035, B(0.0, 0.70, 0.0), gold)
    # Sun disc facing +z + 8 ray spikes in the disc plane + 4 short
    # rays between them so the sun reads fuller.
    disc = cylinder("disc", 0.45, 0.10, B(0.0, 1.05, 0.15), gold,
                    vertices=48, rot=game_euler(90.0, 0.0, 0.0))
    disc_rim = torus("disc_rim", 0.44, 0.03, B(0.0, 1.05, 0.15), brass)
    disc_rim.rotation_euler = game_euler(90.0, 0.0, 0.0)
    for i in range(8):
        a = 2.0 * math.pi * i / 8.0
        ray = cone("ray_%d" % i, 0.07, 0.30,
                   B(0.58 * math.cos(a), 1.05 + 0.58 * math.sin(a),
                     0.15),
                   gold, rot=game_euler(0.0, 0.0, math.degrees(a) - 90.0),
                   vertices=8)
    for i in range(4):
        a = 2.0 * math.pi * i / 4.0 + math.pi / 4.0
        ray = cone("ray_short_%d" % i, 0.05, 0.20,
                   B(0.52 * math.cos(a), 1.05 + 0.52 * math.sin(a),
                     0.15),
                   gold, rot=game_euler(0.0, 0.0, math.degrees(a) - 90.0),
                   vertices=8)
    # Gold trim ring at the pedestal foot.
    torus("trim_foot", 0.63, 0.03, B(0.0, 0.20, 0.0), gold)
    export("tower_5b")


def build_5b_glow():
    clear_scene()
    sun = make_material("sun", SUN, metallic=0.0, roughness=0.4,
                        emission=SUN, emission_strength=2.4)
    disc = cylinder("inner_disc", 0.34, 0.12, B(0.0, 1.05, 0.22), sun,
                    vertices=32, rot=game_euler(90.0, 0.0, 0.0))
    for i in range(8):
        a = 2.0 * math.pi * i / 8.0
        sphere("ray_tip_%d" % i, 0.06,
               B(0.72 * math.cos(a), 1.05 + 0.72 * math.sin(a), 0.15),
               sun, segments=12, rings=8)
    export("tower_5b_glow")


# ---------------------------------------------------------------- 5-C
# 빙하의 여왕 스카디 (frost): elegant ice-queen statue — pale gown,
# cape shoulders, crown, scepter, base shards. Crown jewel + chest
# gem + scepter tip are a separate glow export. Head: ice crown.
def build_5c_body():
    clear_scene()
    frost = make_material("frost_stone", FROST_STONE, metallic=0.05,
                          roughness=0.9)
    top = make_material("frost_top", FROST_TOP, metallic=0.0,
                        roughness=0.5)
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25)
    pale = make_material("pale", PALE, metallic=0.05, roughness=0.6)
    lathe("gown", [
        (0.62, 0.18), (0.58, 0.50), (0.42, 1.00), (0.32, 1.30),
        (0.24, 1.35),
    ], segments=48, mat=frost)
    torus("hem", 0.60, 0.03, B(0.0, 0.30, 0.0), top)
    # Gold trim ring at the gown hem + gold belt + bigger crown.
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    torus("trim_hem", 0.62, 0.03, B(0.0, 0.22, 0.0), gold)
    torus("belt", 0.46, 0.025, B(0.0, 0.95, 0.0), gold)
    # Cape shoulders + head + crown ring.
    for side in (-1.0, 1.0):
        sphere("cape", 0.28, B(0.32 * side, 1.32, 0.0), top,
               segments=24, rings=16, scale=(1.0, 1.0, 0.6))
    sphere("head", 0.20, B(0.0, 1.48, 0.0), pale,
           segments=24, rings=16)
    torus("crown_ring", 0.16, 0.03, B(0.0, 1.62, 0.0), top)
    for i in range(5):
        a = 2.0 * math.pi * i / 5.0
        cone("crown_point_%d" % i, 0.05, 0.17,
             B(0.14 * math.cos(a), 1.70, 0.14 * math.sin(a)), ice,
             vertices=8)
    # Scepter (right side) + base shards.
    scepter = cylinder("scepter", 0.04, 1.10, B(0.45, 0.90, 0.10), ice,
                       vertices=12, rot=game_euler(0.0, 0.0, -10.0))
    for i in range(5):
        a = 2.0 * math.pi * i / 5.0 + math.pi / 5.0
        crystal_shard("base_shard_%d" % i, 0.08, 0.32,
                      (0.56 * math.cos(a), 0.20, 0.56 * math.sin(a)),
                      (12.0 * math.cos(a), 0.0, 12.0 * math.sin(a)), ice)
    export("tower_5c")


def build_5c_glow():
    clear_scene()
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25,
                        emission=ICE, emission_strength=1.8)
    sphere("crown_jewel", 0.09, B(0.0, 1.64, 0.18), ice,
           segments=12, rings=8)
    crystal_shard("chest_gem", 0.12, 0.32, (0.0, 1.00, 0.30),
                  (12.0, 0.0, 0.0), ice)
    sphere("scepter_tip", 0.09, B(0.55, 1.45, 0.10), ice,
           segments=12, rings=8)
    export("tower_5c_glow")


# ---------------------------------------------------------------- 5-D
# 아카식 레코드 코어 (support, damageType none): floating archive —
# stone pedestal, open book, tilted orbiting rings, floating pages.
# Core crystal is a separate glow export. Head: floating orb + halo.
def build_5d_body():
    clear_scene()
    stone = make_material("stone", STONE, metallic=0.1, roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    parchment = make_material("parchment", PARCHMENT, metallic=0.05,
                              roughness=0.8)
    box_game("base", (0.90, 0.25, 0.90), B(0.0, 0.12, 0.0), stone,
             bevel=0.03)
    lathe("column", [
        (0.40, 0.25), (0.35, 0.60), (0.30, 0.80),
    ], segments=32, mat=stone)
    # Open book: two angled leaves + gold spine + gold clasps.
    for side in (-1.0, 1.0):
        box_game("page", (0.45, 0.06, 0.60), B(0.22 * side, 0.95, 0.0),
                 parchment, rot=game_euler(0.0, 0.0, 18.0 * side),
                 bevel=0.01)
    box_game("spine", (0.10, 0.08, 0.60), B(0.0, 0.92, 0.0), brass,
             bevel=0.01)
    for side in (-1.0, 1.0):
        box_game("clasp", (0.08, 0.04, 0.10), B(0.44 * side, 0.98, 0.0),
                 brass, bevel=0.008)
    # Tilted orbiting rings + floating pages.
    r1 = torus("orbit_a", 0.55, 0.025, B(0.0, 1.20, 0.0), brass)
    r1.rotation_euler = game_euler(25.0, 0.0, 0.0)
    r2 = torus("orbit_b", 0.65, 0.025, B(0.0, 1.20, 0.0), brass)
    r2.rotation_euler = game_euler(-20.0, 0.0, 30.0)
    for i, (x, y, z) in enumerate([(0.45, 1.45, 0.15), (-0.40, 1.55, -0.10),
                                   (0.10, 1.70, -0.30)]):
        box_game("float_page_%d" % i, (0.16, 0.02, 0.22), B(x, y, z),
                 parchment, rot=game_euler(10.0 * i, 25.0 * i, 0.0),
                 bevel=0.005)
    # Brass trim ring on the base slab.
    torus("trim_base", 0.46, 0.03, B(0.0, 0.25, 0.0), brass)
    export("tower_5d")


def build_5d_glow():
    clear_scene()
    cry = make_material("crystal", CRYSTAL, metallic=0.1, roughness=0.3,
                        emission=CRYSTAL, emission_strength=1.8)
    crystal_shard("core", 0.21, 0.60, (0.0, 1.05, 0.0),
                  (0.0, 0.0, 0.0), cry)
    for side in (-1.0, 1.0):
        sphere("orb", 0.07, B(0.45 * side, 1.20, 0.0), cry,
               segments=12, rings=8)
        sphere("orb_low", 0.06, B(0.55 * side, 0.95, 0.15), cry,
               segments=12, rings=8)
    export("tower_5d_glow")


if __name__ == "__main__":
    build_5a_body()
    build_5b_body()
    build_5b_glow()
    build_5c_body()
    build_5c_glow()
    build_5d_body()
    build_5d_glow()
    print("HEROES_T5_DONE")
