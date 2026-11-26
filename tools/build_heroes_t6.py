#!/usr/bin/env python3
"""Build Tier-6 tower hero models 6-A..6-D and export each as text
.obj + .mtl (Godot imports OBJ natively; text files push through
the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_heroes_t6.py
Output: models/tower_6a.obj (+ tower_6a_glow.obj: lightning core),
        tower_6b.obj (+ tower_6b_glow.obj: lava cracks + sword),
        tower_6c.obj (+ tower_6c_glow.obj: frost runes + ice orbs),
        tower_6d.obj (+ tower_6d_glow.obj: god-machine core disc)

Split rule (same as Tier 1/2/3): the BODY is one static mesh; the
rotating head stays procedural in tower.gd (6-D is a support tower:
floating orb + halo head, like 3-E/3-F). Scale matches the
procedural builders exactly (tier-1 s = 1.0; tower.gd scales by
1.0 + 0.14 * (tier - 1)). Tier-6 bodies stay WIDE rather than tall
(top <= ~1.6) so the name label (1.9 * s) still clears them.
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


# ---------------------------------------------------------------- 6-A
# 천공의 요새 아스가르드 (physical): wide sky fortress — stone
# base, walls with battlements, 4 corner towers with gold cone
# roofs, central keep, gate, banners. Lightning core is a separate
# glow export. Head: fortress cannon + lightning orb.
def build_6a_body():
    clear_scene()
    stone = make_material("stone", STONE, metallic=0.1, roughness=0.9)
    stone_d = make_material("stone_dark", STONE_DARK, metallic=0.1,
                            roughness=0.9)
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    red = make_material("red", RED, metallic=0.1, roughness=0.7)
    obs = make_material("obsidian", OBSIDIAN, metallic=0.15,
                        roughness=0.85)
    cylinder("base", 0.72, 0.18, B(0.0, 0.20, 0.0), stone_d,
             vertices=48)
    box_game("walls", (1.30, 0.50, 1.00), B(0.0, 0.55, 0.0), stone,
             bevel=0.03)
    # Battlements along the top edges.
    for x in (-0.55, -0.18, 0.18, 0.55):
        for z in (-0.44, 0.44):
            box_game("battlement", (0.12, 0.15, 0.12),
                     B(x, 0.85, z), stone, bevel=0.01)
    # 4 corner towers + gold cone roofs + red banners (bigger now).
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            cylinder("corner", 0.16, 0.70,
                     B(0.55 * sx, 0.85, 0.40 * sz), stone, vertices=20)
            cone("roof", 0.20, 0.30, B(0.55 * sx, 1.32, 0.40 * sz),
                 gold, vertices=16)
            box_game("banner", (0.12, 0.42, 0.02),
                     B(0.55 * sx, 1.05, 0.40 * sz + 0.17 * sz), red,
                     bevel=0.005)
    # Central keep + roof + gate + gold trim band on the walls.
    box_game("keep", (0.50, 0.60, 0.50), B(0.0, 1.00, 0.0), stone,
             bevel=0.03)
    cone("keep_roof", 0.35, 0.25, B(0.0, 1.40, 0.0), gold, vertices=16)
    box_game("gate", (0.30, 0.40, 0.05), B(0.0, 0.45, 0.51), obs,
             bevel=0.01)
    box_game("walls_trim", (1.34, 0.06, 1.04), B(0.0, 0.82, 0.0), gold,
             bevel=0.015)
    box_game("gate_trim", (0.36, 0.46, 0.03), B(0.0, 0.45, 0.50), gold,
             bevel=0.01)
    export("tower_6a")


def build_6a_glow():
    clear_scene()
    bolt = make_material("bolt", BOLT, metallic=0.1, roughness=0.3,
                         emission=BOLT, emission_strength=2.2)
    # Lightning core on the keep front + bolt orbs on all 4 towers.
    sphere("core", 0.18, B(0.0, 1.05, 0.52), bolt,
           segments=16, rings=12)
    for side in (-1.0, 1.0):
        sphere("tower_orb", 0.10, B(0.55 * side, 1.15, 0.45), bolt,
               segments=12, rings=8)
        sphere("tower_orb_back", 0.08, B(0.55 * side, 1.15, -0.45),
               bolt, segments=12, rings=8)
    export("tower_6a_glow")


# ---------------------------------------------------------------- 6-B
# 창세의 불꽃 수르트 (fire): giant obsidian fire demon — wide
# torso, pauldrons, horned helmet, flaming sword at the side.
# Lava cracks + chest core + sword glow are a separate glow export.
# Head: flame + horns.
def build_6b_body():
    clear_scene()
    obs = make_material("obsidian", OBSIDIAN, metallic=0.15,
                        roughness=0.85)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    lathe("torso", [
        (0.70, 0.18), (0.72, 0.45), (0.58, 0.95), (0.50, 1.20),
        (0.38, 1.30),
    ], segments=48, mat=obs)
    torus("belt", 0.60, 0.04, B(0.0, 0.60, 0.0), brass_dark)
    # Pauldrons + arms + horned helmet (bigger horns).
    for side in (-1.0, 1.0):
        sphere("pauldron", 0.28, B(0.58 * side, 1.22, 0.0), obs,
               segments=24, rings=16, scale=(1.0, 1.0, 0.70))
        cylinder("arm", 0.14, 0.60, B(0.66 * side, 0.75, 0.05), obs,
                 vertices=16)
        cone("horn", 0.16, 0.46, B(0.30 * side, 1.42, 0.0), brass,
             rot=game_euler(0.0, 0.0, -35.0 * side), vertices=12)
    # Flaming sword held at the right side + gold guard.
    box_game("sword", (0.12, 1.20, 0.04), B(0.74, 0.85, 0.15), steel,
             rot=game_euler(0.0, 0.0, -15.0), bevel=0.01)
    cone("sword_tip", 0.10, 0.30, B(0.90, 1.48, 0.15), steel,
         rot=game_euler(0.0, 0.0, -15.0), vertices=12)
    box_game("sword_guard", (0.30, 0.06, 0.06), B(0.60, 0.30, 0.15),
             brass, rot=game_euler(0.0, 0.0, -15.0), bevel=0.01)
    # Gold trim ring at the torso foot.
    torus("trim_foot", 0.72, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_6b")


def build_6b_glow():
    clear_scene()
    lava = make_material("lava", EMBER, metallic=0.0, roughness=0.4,
                         emission=EMBER, emission_strength=2.2)
    # Lava cracks + chest core + glowing sword blade (wider).
    for i, x in enumerate((-0.24, 0.0, 0.24)):
        crack = box_game("crack_%d" % i, (0.08, 0.60, 0.02),
                         B(x, 0.80, 0.60), lava, bevel=0.008)
        crack.rotation_euler = game_euler(0.0, 0.0, 10.0 * (i - 1))
    sphere("chest", 0.26, B(0.0, 1.05, 0.50), lava,
           segments=24, rings=16, scale=(1.0, 0.55, 1.0))
    box_game("sword_glow", (0.10, 1.00, 0.02), B(0.74, 0.85, 0.18),
             lava, rot=game_euler(0.0, 0.0, -15.0), bevel=0.008)
    export("tower_6b_glow")


# ---------------------------------------------------------------- 6-C
# 영원의 빙벽 요르문간드 (frost): ice wall with crenellations, a
# coiled serpent (flat torus) in front, spine crystals on top.
# Frost runes + ice orbs are a separate glow export.
# Head: serpent head (sphere + jaws + fangs).
def build_6c_body():
    clear_scene()
    frost = make_material("frost_stone", FROST_STONE, metallic=0.05,
                          roughness=0.9)
    top = make_material("frost_top", FROST_TOP, metallic=0.0,
                        roughness=0.5)
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25)
    box_game("wall", (1.35, 0.90, 0.40), B(0.0, 0.60, 0.0), frost,
             bevel=0.03)
    # Crenellations on the wall top.
    for i in range(5):
        x = -0.56 + 0.28 * i
        box_game("cren_%d" % i, (0.14, 0.16, 0.14), B(x, 1.12, 0.0),
                 top, bevel=0.01)
    # Coiled serpent body (flat torus, bigger) + tapering tail.
    torus("coil", 0.46, 0.16, B(0.0, 0.30, 0.35), ice)
    tail = cone("tail", 0.14, 0.55, B(-0.55, 0.45, 0.35), ice,
                rot=game_euler(0.0, 0.0, 55.0), vertices=12)
    # Spine crystals along the wall top (7 now).
    for i in range(7):
        x = -0.60 + 0.20 * i
        crystal_shard("spine_%d" % i, 0.09, 0.30 + 0.05 * (i % 2),
                      (x, 1.05, 0.0), (8.0, 0.0, 0.0), ice)
    # Gold trim band on the wall top.
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    box_game("wall_trim", (1.39, 0.06, 0.44), B(0.0, 1.06, 0.0), gold,
             bevel=0.015)
    export("tower_6c")


def build_6c_glow():
    clear_scene()
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25,
                        emission=ICE, emission_strength=1.6)
    # Frost rune circle on the wall front + ice orbs in the coil
    # (bigger ring and orbs).
    rune = torus("rune_ring", 0.34, 0.025, B(0.0, 0.70, 0.22), ice)
    rune.rotation_euler = game_euler(90.0, 0.0, 0.0)
    for i, (x, y) in enumerate([(-0.30, 0.30), (0.30, 0.30),
                                (0.0, 0.55), (-0.15, 0.48),
                                (0.15, 0.48)]):
        sphere("orb_%d" % i, 0.09, B(x, y, 0.55), ice,
               segments=12, rings=8)
    export("tower_6c_glow")


# ---------------------------------------------------------------- 6-D
# 데우스 엑스 마키나 (support, damageType none): god machine — big
# gold gear facing forward, tilted halo rings, side pistons, base
# gears. Core disc is a separate glow export.
# Head: floating orb + halo.
def build_6d_body():
    clear_scene()
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    cylinder("pedestal", 0.55, 0.20, B(0.0, 0.20, 0.0), brass_dark,
             vertices=48)
    lathe("column", [
        (0.40, 0.30), (0.34, 0.60), (0.28, 0.80),
    ], segments=32, mat=brass_dark)
    # Giant gear facing +z + hub + gold rim ring on the gear face.
    gear = flat_gear("great_gear", 0.55, 12, 0.10, (0.0, 1.00, 0.0),
                     gold)
    gear.rotation_euler = game_euler(90.0, 0.0, 0.0)
    cylinder("hub", 0.18, 0.16, B(0.0, 1.00, 0.05), brass_dark,
             vertices=20, rot=game_euler(90.0, 0.0, 0.0))
    gear_rim = torus("gear_rim", 0.42, 0.025, B(0.0, 1.00, 0.06), gold)
    gear_rim.rotation_euler = game_euler(90.0, 0.0, 0.0)
    for i in range(4):
        a = 2.0 * math.pi * i / 4.0
        sphere("hub_rivet", 0.04,
               B(0.30 * math.cos(a), 1.00 + 0.30 * math.sin(a), 0.06),
               brass_dark, segments=12, rings=8)
    # Tilted halo rings + side pistons + base gears.
    r1 = torus("halo_a", 0.70, 0.03, B(0.0, 1.00, 0.0), gold)
    r1.rotation_euler = game_euler(25.0, 0.0, 0.0)
    r2 = torus("halo_b", 0.80, 0.03, B(0.0, 1.00, 0.0), gold)
    r2.rotation_euler = game_euler(-22.0, 0.0, 28.0)
    for side in (-1.0, 1.0):
        cylinder("piston", 0.06, 0.50, B(0.50 * side, 0.60, -0.20),
                 steel, vertices=12)
        side_gear("base_gear", 0.20, 8, 0.07,
                  (0.60 * side, 0.35, 0.10), brass_dark)
    # Brass trim ring on the pedestal.
    torus("trim_pedestal", 0.55, 0.03, B(0.0, 0.30, 0.0), brass_dark)
    export("tower_6d")


def build_6d_glow():
    clear_scene()
    bolt = make_material("bolt", BOLT, metallic=0.1, roughness=0.3,
                         emission=BOLT, emission_strength=2.4)
    disc = cylinder("core", 0.22, 0.12, B(0.0, 1.00, 0.12), bolt,
                    vertices=24, rot=game_euler(90.0, 0.0, 0.0))
    for i in range(8):
        a = 2.0 * math.pi * i / 8.0
        sphere("ring_dot_%d" % i, 0.06,
               B(0.70 * math.cos(a), 1.00 + 0.70 * math.sin(a), 0.0),
               bolt, segments=12, rings=8)
    export("tower_6d_glow")


if __name__ == "__main__":
    build_6a_body()
    build_6a_glow()
    build_6b_body()
    build_6b_glow()
    build_6c_body()
    build_6c_glow()
    build_6d_body()
    build_6d_glow()
    print("HEROES_T6_DONE")
