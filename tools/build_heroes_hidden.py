#!/usr/bin/env python3
"""Build Hidden tower hero models H-1..H-4 and export each as text
.obj + .mtl (Godot imports OBJ natively; text files push through
the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_heroes_hidden.py
Output: models/tower_h1.obj (+ tower_h1_glow.obj: ember rivets),
        tower_h2.obj (+ tower_h2_glow.obj: violet stitch runes),
        tower_h3.obj (+ tower_h3_glow.obj: tri-element chest orbs),
        tower_h4.obj (+ tower_h4_glow.obj: rift disc + orbs)

Split rule (same as Tier 1/2/3): the BODY is one static mesh; the
rotating head stays procedural in tower.gd. Hidden towers are tier 6
in data/towers.json, so tower.gd scales them by 1.0 + 0.14 * 5 = 1.7.
H-3's three heads live in the PROCEDURAL head (they aim together);
the Blender body is torso + wings + legs + tail only.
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


# ---------------------------------------------------------------- H-1
# 폭주하는 고철 수집가 (physical): junk heap — rust lathe pile,
# stuck-on boxes, tilted pipes, a front gear, magnet disc on top.
# Ember rivets are a separate glow export. Head: magnet claw.
def build_h1_body():
    clear_scene()
    rust = make_material("rust", RUST, metallic=0.25, roughness=0.85)
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    dark = make_material("darksteel", DARKSTEEL, metallic=0.55,
                         roughness=0.5)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    copper = make_material("copper", COPPER, metallic=0.8, roughness=0.35)
    lathe("heap", [
        (0.70, 0.18), (0.68, 0.40), (0.50, 0.70), (0.35, 0.85),
    ], segments=48, mat=rust)
    # Junk boxes stuck on the heap at odd angles.
    box_game("junk_a", (0.35, 0.30, 0.30), B(0.30, 0.90, 0.20), steel,
             rot=game_euler(20.0, 30.0, 10.0), bevel=0.02)
    box_game("junk_b", (0.30, 0.25, 0.35), B(-0.35, 0.75, -0.10), dark,
             rot=game_euler(-15.0, -20.0, 25.0), bevel=0.02)
    box_game("junk_c", (0.25, 0.20, 0.25), B(0.10, 1.00, -0.25), copper,
             rot=game_euler(10.0, 40.0, -15.0), bevel=0.015)
    # Tilted pipes + a gear stuck on the front.
    for side in (-1.0, 1.0):
        cylinder("pipe", 0.07, 0.60, B(0.40 * side, 0.80, 0.20),
                 copper if side < 0 else steel, vertices=12,
                 rot=game_euler(15.0 * side, 0.0, -20.0 * side))
    gear = flat_gear("front_gear", 0.25, 8, 0.08, (0.0, 0.55, 0.55),
                     brass_dark)
    gear.rotation_euler = game_euler(90.0, 0.0, 0.0)
    # Magnet disc on top + loose spring coil on the side (coil() builds
    # around the origin, so shift it after creation).
    cylinder("magnet", 0.24, 0.10, B(0.0, 1.15, 0.0), dark, vertices=24)
    torus("magnet_ring", 0.22, 0.025, B(0.0, 1.20, 0.0), steel)
    side_coil = coil("coil", 2, 0.16, 0.45, 0.75, 0.035, brass_dark)
    if side_coil is not None:
        side_coil.location = B(0.55, 0.0, 0.30)
    # Brass trim ring at the heap foot.
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    torus("trim_foot", 0.68, 0.03, B(0.0, 0.20, 0.0), brass)
    export("tower_h1")


def build_h1_glow():
    clear_scene()
    ember = make_material("ember", EMBER, metallic=0.0, roughness=0.4,
                          emission=EMBER, emission_strength=1.8)
    # Ember rivets glowing through the scrap + a crack on the heap
    # (6 rivets now, wider crack).
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0 + math.pi / 6.0
        sphere("rivet_%d" % i, 0.055,
               B(0.55 * math.cos(a), 0.45, 0.55 * math.sin(a)), ember,
               segments=12, rings=8)
    box_game("crack", (0.08, 0.40, 0.02), B(-0.15, 0.65, 0.62), ember,
             bevel=0.008)
    export("tower_h1_glow")


# ---------------------------------------------------------------- H-2
# 저주받은 인형술사 (frost): cursed dollmaker — dark violet dress,
# pale torso + arms, stitch seams. The doll HEAD is procedural
# (it turns to aim, fittingly creepy); violet stitch runes are a
# separate glow export. Head: doll head + button eyes + strings.
def build_h2_body():
    clear_scene()
    dark = make_material("darkviolet", DARKVIOLET, metallic=0.15,
                         roughness=0.8)
    pale = make_material("pale", PALE, metallic=0.05, roughness=0.6)
    stone = make_material("stone_dark", STONE_DARK, metallic=0.1,
                          roughness=0.9)
    lathe("dress", [
        (0.55, 0.18), (0.50, 0.50), (0.38, 0.95), (0.30, 1.10),
    ], segments=48, mat=dark)
    torus("hem", 0.53, 0.03, B(0.0, 0.28, 0.0), stone)
    sphere("torso", 0.22, B(0.0, 1.20, 0.0), pale,
           segments=24, rings=16)
    # Thin jointed arms + hands.
    for side in (-1.0, 1.0):
        cylinder("arm", 0.05, 0.50, B(0.35 * side, 0.95, 0.10), pale,
                 vertices=12, rot=game_euler(0.0, 0.0, -18.0 * side))
        sphere("hand", 0.06, B(0.44 * side, 0.70, 0.10), pale,
               segments=12, rings=8)
    # Stitch seams down the dress front.
    for x in (-0.12, 0.12):
        box_game("seam", (0.03, 0.60, 0.02), B(x, 0.65, 0.42), stone,
                 bevel=0.005)
    # Pale collar at the torso + gold trim ring at the hem.
    torus("collar", 0.24, 0.03, B(0.0, 1.12, 0.0), pale)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    torus("trim_hem", 0.53, 0.03, B(0.0, 0.20, 0.0), brass)
    export("tower_h2")


def build_h2_glow():
    clear_scene()
    vio = make_material("violet", VIOLET, metallic=0.1, roughness=0.3,
                        emission=VIOLET, emission_strength=1.6)
    # Violet stitch runes: a ring of small stitches + chest cross
    # (8 stitches now, bigger cross).
    for i in range(8):
        a = 2.0 * math.pi * i / 8.0
        sphere("stitch_%d" % i, 0.04,
               B(0.40 * math.cos(a), 0.45, 0.40 * math.sin(a)), vio,
               segments=8, rings=6)
    box_game("cross_v", (0.05, 0.26, 0.02), B(0.0, 1.20, 0.24), vio,
             bevel=0.005)
    box_game("cross_h", (0.20, 0.05, 0.02), B(0.0, 1.20, 0.24), vio,
             bevel=0.005)
    export("tower_h2_glow")


# ---------------------------------------------------------------- H-3
# 원소 융합의 키메라 (fire): torso + wings + legs + tail only — the
# THREE HEADS live in the procedural head (they aim together).
# Tri-element chest orbs are a separate glow export.
def build_h3_body():
    clear_scene()
    fur = make_material("fur", FUR, metallic=0.05, roughness=0.9)
    dark = make_material("darkfur", (0.25, 0.20, 0.30), metallic=0.05,
                         roughness=0.9)
    lathe("torso", [
        (0.68, 0.18), (0.70, 0.50), (0.55, 0.95), (0.42, 1.10),
    ], segments=48, mat=fur)
    # Wings: dark membrane, splayed back (bigger now).
    for side in (-1.0, 1.0):
        w = sphere("wing", 0.40, B(0.52 * side, 1.05, -0.20), dark,
                   segments=24, rings=16, scale=(0.30, 0.50, 1.00))
        w.rotation_euler = game_euler(0.0, 0.0, -28.0 * side)
    # Legs + tail with tuft.
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            cylinder("leg", 0.10, 0.35, B(0.35 * sx, 0.30, 0.30 * sz),
                     dark, vertices=12)
    tail = cylinder("tail", 0.09, 0.55, B(0.0, 0.50, -0.55), fur,
                    vertices=12, rot=game_euler(55.0, 0.0, 0.0))
    sphere("tuft", 0.14, B(0.0, 0.66, -0.78), dark,
           segments=16, rings=12)
    # Gold collar ring at the torso top.
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    torus("collar", 0.44, 0.03, B(0.0, 1.10, 0.0), gold)
    export("tower_h3")


def build_h3_glow():
    clear_scene()
    ember = make_material("ember", EMBER, metallic=0.0, roughness=0.4,
                          emission=EMBER, emission_strength=2.0)
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25,
                        emission=ICE, emission_strength=2.0)
    bolt = make_material("bolt", BOLT, metallic=0.1, roughness=0.3,
                         emission=BOLT, emission_strength=2.0)
    # Tri-element orbs on the chest: fire / frost / spark (bigger)
    # + a fourth orb above the center one.
    sphere("orb_fire", 0.11, B(-0.22, 0.75, 0.55), ember,
           segments=12, rings=8)
    sphere("orb_frost", 0.11, B(0.0, 0.82, 0.58), ice,
           segments=12, rings=8)
    sphere("orb_spark", 0.11, B(0.22, 0.75, 0.55), bolt,
           segments=12, rings=8)
    sphere("orb_top", 0.09, B(0.0, 1.00, 0.55), bolt,
           segments=12, rings=8)
    export("tower_h3_glow")


# ---------------------------------------------------------------- H-4
# 차원 균열의 방주 (frost): dimensional ark — dark hull with bow,
# mast + sail, deck rails, big rift portal ring at the bow. The
# glowing rift disc is a separate glow export. Head: rift cannon.
def build_h4_body():
    clear_scene()
    wood = make_material("wood_dark", WOOD_DARK, metallic=0.05,
                         roughness=0.9)
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    dark = make_material("darksteel", DARKSTEEL, metallic=0.55,
                         roughness=0.5)
    pale = make_material("pale", PALE, metallic=0.05, roughness=0.6)
    box_game("hull", (0.70, 0.50, 1.40), B(0.0, 0.45, 0.0), wood,
             bevel=0.03)
    bow = cone("bow", 0.35, 0.40, B(0.0, 0.45, 0.75), wood,
               rot=game_euler(90.0, 0.0, 0.0), vertices=16)
    # Mast + sail + deck rails + brass mast top + gold sail emblem.
    cylinder("mast", 0.06, 1.00, B(0.0, 1.10, -0.20), wood, vertices=12)
    sphere("mast_top", 0.07, B(0.0, 1.62, -0.20), steel,
           segments=12, rings=8)
    box_game("sail", (0.70, 0.60, 0.03), B(0.0, 1.20, -0.20), pale,
             rot=game_euler(0.0, 0.0, 8.0), bevel=0.01)
    cylinder("sail_emblem", 0.12, 0.04, B(0.0, 1.20, -0.17), steel,
             vertices=20, rot=game_euler(90.0, 0.0, 0.0))
    for side in (-1.0, 1.0):
        box_game("rail", (0.05, 0.12, 1.30), B(0.33 * side, 0.75, 0.0),
                 steel, bevel=0.01)
    # Gold trim band around the hull.
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    box_game("hull_trim", (0.74, 0.06, 1.44), B(0.0, 0.70, 0.0), gold,
             bevel=0.015)
    # Rift portal ring at the bow (facing +z).
    ring = torus("rift_ring", 0.45, 0.05, B(0.0, 1.00, 0.45), dark)
    ring.rotation_euler = game_euler(90.0, 0.0, 0.0)
    export("tower_h4")


def build_h4_glow():
    clear_scene()
    vio = make_material("violet", VIOLET, metallic=0.1, roughness=0.3,
                        emission=VIOLET, emission_strength=2.2)
    ether = make_material("ether", ETHER, metallic=0.05, roughness=0.3,
                          emission=ETHER, emission_strength=1.8)
    disc = cylinder("rift", 0.44, 0.06, B(0.0, 1.00, 0.45), vio,
                    vertices=32, rot=game_euler(90.0, 0.0, 0.0))
    swirl = torus("swirl", 0.25, 0.03, B(0.0, 1.00, 0.50), ether)
    swirl.rotation_euler = game_euler(90.0, 0.0, 0.0)
    for side in (-1.0, 1.0):
        sphere("hull_orb", 0.08, B(0.30 * side, 0.70, 0.55), ether,
               segments=12, rings=8)
    export("tower_h4_glow")


if __name__ == "__main__":
    build_h1_body()
    build_h1_glow()
    build_h2_body()
    build_h2_glow()
    build_h3_body()
    build_h3_glow()
    build_h4_body()
    build_h4_glow()
    print("HEROES_HIDDEN_DONE")
