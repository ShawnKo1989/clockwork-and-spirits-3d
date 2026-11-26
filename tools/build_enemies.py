#!/usr/bin/env python3
"""Build real Blender enemy models, one per archetype, and export
each as text .obj + .mtl (Godot imports OBJ natively; text files
push through the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_enemies.py
Output: models/enemy_basic.obj (slime), enemy_fast.obj (rabbit),
        enemy_tank.obj (boar), enemy_special.obj (mushroom),
        enemy_boss.obj (boss: crown + spikes + red eyes),
        enemy_wing.obj (flapping wing, pivot at the shoulder)

Per-stage variants are NOT separate models: enemy.gd reuses one
model per archetype and varies it by archetype color, boss scale
(1.6x + crown + danger ring) and a deterministic per-enemy-id size
jitter. Flying enemies (any archetype with flying=true) get two
enemy_wing instances that flap in enemy.gd, same as before.

Models face +z (eyes/snout at +z, tail at -z) and stand on y=0.
Each model uses at most 3 materials so a live enemy costs at most
3 body surfaces + 1 HP bar (same as the procedural builders).
"""
import math
import os

import bpy

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")

# Palette matches scripts/theme.gd.
RUST = (0.42, 0.40, 0.38)
BRASS = (0.788, 0.592, 0.247)
BRASS_DARK = (0.541, 0.392, 0.125)
COPPER = (0.722, 0.451, 0.200)
WOOD = (0.45, 0.32, 0.18)
WOOD_DARK = (0.30, 0.20, 0.11)
STONE = (0.55, 0.55, 0.58)
STONE_DARK = (0.29, 0.27, 0.22)
FROST_STONE = (0.62, 0.68, 0.72)
FROST_TOP = (0.85, 0.92, 0.97)
CRYSTAL = (0.62, 0.35, 0.95)
ICE = (0.55, 0.82, 1.0)
FLAME = (1.0, 0.48, 0.16)
PLASMA = (1.0, 0.55, 0.15)
BOLT = (1.0, 0.85, 0.24)
IRON = (0.35, 0.36, 0.40)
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
SLIME = (0.38, 0.70, 0.30)
LEAF = (0.30, 0.60, 0.25)
TAN = (0.80, 0.62, 0.40)
BOAR = (0.48, 0.34, 0.23)
CAPRED = (0.82, 0.28, 0.22)
CREAM = (0.92, 0.88, 0.78)
ETHER = (0.37, 0.84, 0.55)
LAVENDER = (0.55, 0.50, 0.75)
EYE_RED = (1.0, 0.15, 0.15)
PARCHMENT = (0.88, 0.82, 0.68)



def merge_by_material():
    """Join all mesh objects sharing a material into one object.
    Godot's OBJ importer makes one surface per (object x material),
    so an un-joined slime (5 objects, 2 materials) costs 5 draw
    calls; joined it costs 2. Join bakes each object's transform
    into its vertices. Call right before export()."""
    groups = {}
    for obj in list(bpy.context.scene.objects):
        if obj.type != "MESH":
            continue
        mat = obj.data.materials[0].name if obj.data.materials else ""
        groups.setdefault(mat, []).append(obj)
    for mat, objs in groups.items():
        if len(objs) < 2:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.join()


# ---------------------------------------------------------------- basic
# 풀잎 슬라임: squashed dome + white eyes with GREEN iris pupils
# (pupils reuse the body green so the model stays at 2 materials /
# 2 surfaces — enemy bodies are not runtime-merged, so a 3rd
# material would cost +1 draw call per slime on screen) + bigger
# leaf sprout + stem.
def build_basic():
    clear_scene()
    green = make_material("slime", SLIME, metallic=0.0, roughness=0.7)
    white = make_material("eye_white", (0.95, 0.95, 0.90), metallic=0.0,
                          roughness=0.4)
    sphere("dome", 0.55, B(0.0, 0.45, 0.0), green,
           segments=32, rings=16, scale=(1.0, 1.0, 0.75))
    sphere("tail_blob", 0.20, B(0.0, 0.30, -0.45), green,
           segments=16, rings=12, scale=(1.0, 1.0, 0.7))
    for side in (-1.0, 1.0):
        sphere("eye", 0.09, B(0.18 * side, 0.60, 0.48), white,
               segments=16, rings=12)
        sphere("pupil", 0.045, B(0.18 * side, 0.62, 0.55), green,
               segments=12, rings=8)
    leaf = sphere("leaf", 0.20, B(0.10, 0.88, 0.0), green,
                  segments=16, rings=12, scale=(1.0, 0.60, 0.25))
    leaf.rotation_euler = game_euler(0.0, 0.0, 25.0)
    cylinder("stem", 0.03, 0.12, B(0.06, 0.80, 0.0), green, vertices=8)
    merge_by_material()
    export("enemy_basic")


# ---------------------------------------------------------------- fast
# 바람 토끼: round body + long ears + dark dot eyes + dark nose +
# tan tail + leg stubs. 2 materials (tan body, dark face) — the face
# keeps the strong dark eyes/nose and the tail reuses the body tan,
# so the model stays at 2 surfaces (enemy bodies are not
# runtime-merged; a 3rd material would cost +1 draw per rabbit).
def build_fast():
    clear_scene()
    tan = make_material("rabbit", TAN, metallic=0.0, roughness=0.8)
    dark = make_material("face_dark", (0.15, 0.15, 0.12), metallic=0.0,
                         roughness=0.4)
    sphere("body", 0.50, B(0.0, 0.55, 0.0), tan,
           segments=32, rings=16)
    for side in (-1.0, 1.0):
        ear = sphere("ear", 0.13, B(0.20 * side, 1.25, 0.0), tan,
                     segments=16, rings=12, scale=(0.9, 0.9, 2.1))
        ear.rotation_euler = game_euler(0.0, 0.0, -8.0 * side)
        cylinder("leg", 0.09, 0.25, B(0.25 * side, 0.12, 0.15), tan,
                 vertices=12)
        # Dark eye above the nose line.
        sphere("eye", 0.07, B(0.18 * side, 0.75, 0.42), dark,
               segments=12, rings=8)
    sphere("nose", 0.05, B(0.0, 0.62, 0.48), dark,
           segments=12, rings=8)
    sphere("tail", 0.16, B(0.0, 0.60, -0.50), tan,
           segments=16, rings=12)
    merge_by_material()
    export("enemy_fast")


# ---------------------------------------------------------------- tank
# 들판 멧돼지: heavy squashed body + snout + white tusks + legs +
# back spikes + bone eyes + dark back stripe. 3 materials (brown
# body, dark parts, bone tusks/eyes).
def build_tank():
    clear_scene()
    brown = make_material("boar", BOAR, metallic=0.0, roughness=0.85)
    dark = make_material("boar_dark", (0.25, 0.22, 0.19), metallic=0.0,
                         roughness=0.85)
    bone = make_material("tusk", BONE, metallic=0.0, roughness=0.6)
    sphere("body", 0.62, B(0.0, 0.55, 0.0), brown,
           segments=32, rings=16, scale=(0.95, 1.15, 0.68))
    snout = cylinder("snout", 0.19, 0.32, B(0.0, 0.50, 0.80), dark,
                     vertices=16, rot=game_euler(90.0, 0.0, 0.0))
    # Bone eyes above the snout + dark back stripe.
    for side in (-1.0, 1.0):
        sphere("eye", 0.06, B(0.22 * side, 0.78, 0.64), bone,
               segments=12, rings=8)
    stripe = sphere("stripe", 0.30, B(0.0, 0.90, -0.10), dark,
                    segments=24, rings=12, scale=(0.9, 1.3, 0.4))
    for side in (-1.0, 1.0):
        tusk = cone("tusk", 0.06, 0.30, B(0.20 * side, 0.38, 0.85),
                    bone, rot=game_euler(90.0, 0.0, -12.0 * side),
                    vertices=8)
        for fz in (-0.45, 0.45):
            cylinder("leg", 0.10, 0.30, B(0.38 * side, 0.15, fz), dark,
                     vertices=12)
    for i in range(3):
        cone("spike_%d" % i, 0.11, 0.34,
             B(0.0, 1.05, -0.40 + 0.40 * i), dark, vertices=8)
    merge_by_material()
    export("enemy_tank")


# ---------------------------------------------------------------- special
# 포자 버섯: cream stem + red cap + cream cap dots + 3 glowing
# ether dots + red eyes on the stem. 3 materials (cream, cap red,
# ether glow).
def build_special():
    clear_scene()
    cream = make_material("stem", CREAM, metallic=0.0, roughness=0.85)
    cap_m = make_material("cap", CAPRED, metallic=0.0, roughness=0.7)
    ether = make_material("ether", ETHER, metallic=0.0, roughness=0.4,
                          emission=ETHER, emission_strength=1.6)
    cylinder("stem", 0.22, 0.60, B(0.0, 0.30, 0.0), cream, vertices=24)
    sphere("cap", 0.55, B(0.0, 0.85, 0.0), cap_m,
           segments=32, rings=16, scale=(1.0, 1.0, 0.62))
    # Red eyes on the cream stem (face) + bigger cap dots.
    for side in (-1.0, 1.0):
        sphere("eye", 0.05, B(0.12 * side, 0.45, 0.20), cap_m,
               segments=12, rings=8)
    for i in range(3):
        a = 2.0 * math.pi * i / 3.0
        sphere("cap_dot_%d" % i, 0.09,
               B(0.40 * math.cos(a), 1.05, 0.40 * math.sin(a)), cream,
               segments=12, rings=8)
        sphere("glow_dot_%d" % i, 0.06,
               B(0.30 * math.cos(a + 0.6), 1.12,
                 0.30 * math.sin(a + 0.6)),
               ether, segments=12, rings=8)
    merge_by_material()
    export("enemy_special")


# ---------------------------------------------------------------- wing
# Flapping wing for flying enemies (any archetype with flying=true).
# Extends +x from the shoulder pivot at the origin; enemy.gd mirrors
# it for the left wing. Feather cones on the trailing edge + a
# shoulder bump. 1 material.
def build_wing():
    clear_scene()
    wing_m = make_material("wing", LAVENDER, metallic=0.0, roughness=0.7)
    sphere("wing_main", 0.35, B(0.35, 0.0, 0.0), wing_m,
           segments=24, rings=12, scale=(1.0, 0.60, 0.08))
    tip = cone("wing_tip", 0.12, 0.30, B(0.75, 0.0, 0.0), wing_m,
               rot=game_euler(0.0, 0.0, -90.0), vertices=12)
    sphere("wing_edge", 0.10, B(0.20, 0.0, 0.20), wing_m,
           segments=12, rings=8, scale=(1.0, 1.0, 0.08))
    # Feather cones along the trailing edge (-z).
    for i, fx in enumerate((0.30, 0.48, 0.64)):
        cone("feather_%d" % i, 0.06, 0.22, B(fx, 0.0, -0.22), wing_m,
             rot=game_euler(90.0, 0.0, 0.0), vertices=8)
    sphere("shoulder", 0.12, B(0.05, 0.0, 0.0), wing_m,
           segments=12, rings=8)
    merge_by_material()
    export("enemy_wing")


# ---------------------------------------------------------------- boss
# Boss: big dark sphere + spikes + gold crown + red glowing eyes +
# gold chest emblem + gold fangs. 3 materials (dark body, gold crown,
# red eyes). Scaled 1.6x by enemy.gd; danger ring + name label stay
# procedural there.
def build_boss():
    clear_scene()
    dark = make_material("boss_dark", (0.20, 0.16, 0.26), metallic=0.0,
                         roughness=0.85)
    gold = make_material("gold", GOLD, metallic=0.8, roughness=0.3)
    eye = make_material("eye_red", EYE_RED, metallic=0.0, roughness=0.4,
                        emission=EYE_RED, emission_strength=1.8)
    sphere("body", 0.62, B(0.0, 0.62, 0.0), dark,
           segments=32, rings=16)
    for i in range(7):
        a = 2.0 * math.pi * i / 7.0
        cone("spike_%d" % i, 0.11, 0.50,
             B(0.50 * math.cos(a), 1.05, 0.50 * math.sin(a)), dark,
             vertices=8)
    # Crown: shorter band + 7 taller points so it reads as a crown,
    # not a bucket.
    cylinder("crown", 0.48, 0.30, B(0.0, 1.42, 0.0), gold, vertices=24)
    torus("crown_rim", 0.47, 0.03, B(0.0, 1.28, 0.0), gold)
    for i in range(7):
        a = 2.0 * math.pi * i / 7.0
        cone("crown_point_%d" % i, 0.07, 0.30,
             B(0.42 * math.cos(a), 1.70, 0.42 * math.sin(a)), gold,
             vertices=8)
    # Gold chest emblem + fangs on the front.
    emblem = cylinder("emblem", 0.18, 0.06, B(0.0, 0.75, 0.60), gold,
                      vertices=24, rot=game_euler(90.0, 0.0, 0.0))
    for side in (-1.0, 1.0):
        fang = cone("fang", 0.05, 0.18, B(0.15 * side, 0.32, 0.56),
                    gold, rot=game_euler(180.0, 0.0, 0.0), vertices=8)
        sphere("eye", 0.10, B(0.20 * side, 0.75, 0.56), eye,
               segments=12, rings=8)
    merge_by_material()
    export("enemy_boss")


if __name__ == "__main__":
    build_basic()
    build_fast()
    build_tank()
    build_special()
    build_wing()
    build_boss()
    print("ENEMIES_DONE")
