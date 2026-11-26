#!/usr/bin/env python3
"""Build Tier-4 tower hero models 4-A..4-F and export each as text
.obj + .mtl (Godot imports OBJ natively; text files push through
the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_heroes_t4.py
Output: models/tower_4a.obj (+ tower_4a_glow.obj: steel-heart core),
        tower_4b.obj (+ tower_4b_glow.obj: lava cracks + chest core),
        tower_4c.obj (+ tower_4c_glow.obj: halo + chest crystal),
        tower_4d.obj (no glow: brass/steel reads on its own),
        tower_4e.obj (+ tower_4e_glow.obj: violet rune strips),
        tower_4f.obj (+ tower_4f_glow.obj: halo + chest gem)

4-G / 4-H are EXCLUDED (status "proposed" in data/towers.json).

Split rule (same as Tier 1/2/3): the BODY is one static mesh; the
rotating head stays procedural in tower.gd. Scale matches the
procedural builders exactly (tier-1 s = 1.0; tower.gd scales by
1.0 + 0.14 * (tier - 1)). Body tops stay below the head height so
the procedural head never sinks into the Blender body.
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


# ---------------------------------------------------------------- 4-A
# 강철 심장 파쇄기 (physical, heavy/bossKiller): massive dark-steel
# anvil body, brass piston on top, side hammer arms, glowing
# steel-heart core (separate glow export). Head: heavy hammer.
def build_4a_body():
    clear_scene()
    steel = make_material("darksteel", DARKSTEEL, metallic=0.55,
                          roughness=0.5)
    steel_l = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    lathe("body", [
        (0.66, 0.18), (0.68, 0.35), (0.58, 0.75), (0.55, 1.00),
        (0.45, 1.10),
    ], segments=48, mat=steel)
    torus("band_low", 0.66, 0.04, B(0.0, 0.38, 0.0), brass_dark)
    cylinder("band_high", 0.58, 0.06, B(0.0, 0.95, 0.0), brass_dark,
             vertices=48)
    # Rivets around the lower band.
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0
        sphere("rivet_%d" % i, 0.045,
               B(0.66 * math.cos(a), 0.38, 0.66 * math.sin(a)), brass,
               segments=12, rings=8)
    # Anvil block + brass piston on top.
    box_game("anvil", (0.70, 0.28, 0.50), B(0.0, 1.22, 0.0), steel_l,
             bevel=0.03)
    box_game("anvil_trim", (0.74, 0.06, 0.54), B(0.0, 1.30, 0.0), brass,
             bevel=0.015)
    cylinder("piston", 0.16, 0.30, B(0.0, 1.38, 0.0), brass,
             vertices=24)
    cylinder("piston_cap", 0.20, 0.06, B(0.0, 1.52, 0.0), brass_dark,
             vertices=24)
    # Side hammer arms (angled) + hammer heads with brass bands.
    for side in (-1.0, 1.0):
        box_game("arm", (0.12, 0.80, 0.12), B(0.60 * side, 0.85, 0.10),
                 steel, rot=game_euler(0.0, 0.0, -25.0 * side),
                 bevel=0.015)
        box_game("hammer", (0.28, 0.28, 0.28),
                 B(0.80 * side, 1.18, 0.10), steel_l, bevel=0.03)
        box_game("hammer_band", (0.30, 0.07, 0.30),
                 B(0.80 * side, 1.18, 0.10), brass, bevel=0.01)
    # Gold trim ring at the body foot (outside the 0.68 body radius).
    torus("trim_foot", 0.70, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_4a")


def build_4a_glow():
    clear_scene()
    ember = make_material("ember", EMBER, metallic=0.0, roughness=0.4,
                          emission=EMBER, emission_strength=2.2)
    # Glowing steel-heart core on the front + ember studs (bigger).
    sphere("heart", 0.32, B(0.0, 0.72, 0.48), ember,
           segments=32, rings=16, scale=(1.0, 0.55, 1.0))
    for side in (-1.0, 1.0):
        sphere("stud", 0.07, B(0.36 * side, 0.72, 0.50), ember,
               segments=12, rings=8)
        sphere("stud_up", 0.06, B(0.22 * side, 0.95, 0.50), ember,
               segments=12, rings=8)
    export("tower_4a_glow")


# ---------------------------------------------------------------- 4-B
# 이프리트 용암 거신 (fire): bulky obsidian lava golem, horned
# shoulders, lava cracks + chest core (separate glow export).
# Head: fireball nozzle.
def build_4b_body():
    clear_scene()
    obs = make_material("obsidian", OBSIDIAN, metallic=0.15,
                        roughness=0.85)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    stone = make_material("stone_dark", STONE_DARK, metallic=0.1,
                          roughness=0.9)
    cylinder("base_slab", 0.70, 0.12, B(0.0, 0.20, 0.0), stone,
             vertices=48)
    lathe("torso", [
        (0.68, 0.18), (0.72, 0.40), (0.60, 0.90), (0.52, 1.15),
        (0.40, 1.25),
    ], segments=48, mat=obs)
    torus("belt", 0.70, 0.04, B(0.0, 0.55, 0.0), brass_dark)
    # Gold belt buckle on the front + trim ring on the base slab.
    box_game("buckle", (0.20, 0.14, 0.05), B(0.0, 0.55, 0.70),
             brass, bevel=0.01)
    torus("trim_base", 0.70, 0.03, B(0.0, 0.26, 0.0), brass_dark)
    # Shoulder pauldrons + arms + fists.
    for side in (-1.0, 1.0):
        sphere("pauldron", 0.26, B(0.55 * side, 1.18, 0.0), obs,
               segments=24, rings=16, scale=(1.0, 1.0, 0.75))
        cylinder("arm", 0.13, 0.70, B(0.62 * side, 0.70, 0.05), obs,
                 vertices=16)
        sphere("fist", 0.16, B(0.62 * side, 0.32, 0.05), obs,
               segments=16, rings=12)
        # Horns tilted outward.
        cone("horn", 0.10, 0.35, B(0.42 * side, 1.35, 0.0), obs,
             rot=game_euler(0.0, 0.0, -30.0 * side), vertices=12)
    export("tower_4b")


def build_4b_glow():
    clear_scene()
    lava = make_material("lava", EMBER, metallic=0.0, roughness=0.4,
                         emission=EMBER, emission_strength=2.2)
    # Lava cracks on the front + chest lava pool + shoulder dots
    # (wider cracks, bigger chest core).
    for i, x in enumerate((-0.22, 0.0, 0.22)):
        crack = box_game("crack_%d" % i, (0.08, 0.55, 0.02),
                         B(x, 0.75, 0.63), lava, bevel=0.008)
        crack.rotation_euler = game_euler(0.0, 0.0, 10.0 * (i - 1))
    sphere("chest", 0.24, B(0.0, 1.05, 0.48), lava,
           segments=24, rings=16, scale=(1.0, 0.55, 1.0))
    for side in (-1.0, 1.0):
        sphere("shoulder_dot", 0.10, B(0.55 * side, 1.30, 0.10), lava,
               segments=12, rings=8)
    export("tower_4b_glow")


# ---------------------------------------------------------------- 4-C
# 절대영도 수호상 (frost): tall robed frost guardian statue with
# hood, snow rings, base ice shards. Halo + chest crystal are a
# separate glow export. Head: ice crown.
def build_4c_body():
    clear_scene()
    frost = make_material("frost_stone", FROST_STONE, metallic=0.05,
                          roughness=0.9)
    top = make_material("frost_top", FROST_TOP, metallic=0.0,
                        roughness=0.5)
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25)
    lathe("robe", [
        (0.66, 0.18), (0.62, 0.45), (0.48, 0.85), (0.40, 1.10),
        (0.30, 1.22),
    ], segments=48, mat=frost)
    box_game("shoulders", (0.95, 0.22, 0.50), B(0.0, 1.12, 0.0), top,
             bevel=0.03)
    sphere("hood", 0.22, B(0.0, 1.30, 0.0), frost,
           segments=24, rings=16, scale=(1.0, 1.0, 1.1))
    cone("hood_tip", 0.18, 0.28, B(0.0, 1.50, 0.0), top, vertices=24)
    # Arms (thin, folded forward) + snow ring + base shards.
    for side in (-1.0, 1.0):
        cyl = cylinder("arm", 0.08, 0.60, B(0.45 * side, 0.85, 0.15),
                       frost, vertices=12,
                       rot=game_euler(12.0, 0.0, -8.0 * side))
    torus("snow_ring", 0.50, 0.035, B(0.0, 0.90, 0.0), top)
    for i in range(4):
        a = 2.0 * math.pi * i / 4.0 + math.pi / 4.0
        crystal_shard("base_shard_%d" % i, 0.08, 0.35,
                      (0.58 * math.cos(a), 0.20, 0.58 * math.sin(a)),
                      (10.0 * math.cos(a), 0.0, 10.0 * math.sin(a)), ice)
    # Gold trim ring at the robe foot + ice trim on the shoulders.
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    torus("trim_foot", 0.64, 0.03, B(0.0, 0.20, 0.0), brass)
    torus("shoulder_trim", 0.24, 0.025, B(0.0, 1.24, 0.0), ice)
    export("tower_4c")


def build_4c_glow():
    clear_scene()
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25,
                        emission=ICE, emission_strength=1.6)
    # Halo ring above the hood + chest crystal + glowing eyes
    # (bigger halo and crystal).
    torus("halo", 0.34, 0.035, B(0.0, 1.62, 0.0), ice)
    crystal_shard("chest", 0.14, 0.38, (0.0, 0.90, 0.44),
                  (12.0, 0.0, 0.0), ice)
    for side in (-1.0, 1.0):
        sphere("eye", 0.05, B(0.08 * side, 1.32, 0.20), ice,
               segments=12, rings=8)
    export("tower_4c_glow")


# ---------------------------------------------------------------- 4-D
# 영구기관 집행자 (physical): brass clockwork executor — big front
# flywheel, flank gears, tilted perpetual rings, top gear.
# No glow export (brass/steel reads on its own). Head: gear barrel.
def build_4d_body():
    clear_scene()
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    lathe("body", [
        (0.60, 0.18), (0.64, 0.40), (0.52, 0.85), (0.48, 1.05),
        (0.38, 1.15),
    ], segments=48, mat=brass)
    torus("band", 0.58, 0.04, B(0.0, 0.45, 0.0), brass_dark)
    # Big front flywheel (gear facing +z) + hub + gold hub ring +
    # 4 spokes so the wheel reads as a wheel, not a disc.
    wheel = flat_gear("flywheel", 0.42, 12, 0.08, (0.0, 0.75, 0.55),
                      steel)
    wheel.rotation_euler = game_euler(90.0, 0.0, 0.0)
    cylinder("hub", 0.12, 0.14, B(0.0, 0.75, 0.58), brass_dark,
             vertices=16, rot=game_euler(90.0, 0.0, 0.0))
    hub_ring = torus("hub_ring", 0.20, 0.025, B(0.0, 0.75, 0.60), brass)
    hub_ring.rotation_euler = game_euler(90.0, 0.0, 0.0)
    for i in range(4):
        spoke = box_game("spoke_%d" % i, (0.06, 0.62, 0.03),
                         B(0.0, 0.75, 0.60), brass,
                         rot=game_euler(0.0, 0.0, 45.0 * i), bevel=0.008)
    # Flank gears + top gear.
    side_gear("gear_l", 0.26, 8, 0.08, (-0.62, 0.60, 0.0), brass_dark)
    side_gear("gear_r", 0.26, 8, 0.08, (0.62, 0.60, 0.0), brass_dark)
    flat_gear("gear_top", 0.30, 8, 0.07, (0.0, 1.18, 0.0), brass_dark)
    # Tilted perpetual rings around the body.
    r1 = torus("ring_a", 0.62, 0.03, B(0.0, 0.55, 0.0), steel)
    r1.rotation_euler = game_euler(20.0, 0.0, 0.0)
    r2 = torus("ring_b", 0.70, 0.03, B(0.0, 0.95, 0.0), steel)
    r2.rotation_euler = game_euler(-18.0, 0.0, 12.0)
    # Piston rods at the back.
    for side in (-1.0, 1.0):
        cylinder("rod", 0.05, 0.60, B(0.30 * side, 0.90, -0.45), steel,
                 vertices=12)
    # Brass trim ring at the body foot.
    torus("trim_foot", 0.60, 0.03, B(0.0, 0.20, 0.0), brass)
    export("tower_4d")


# ---------------------------------------------------------------- 4-E
# 황혼의 심판관 (spark): dark violet obelisk judge with brass bands,
# a balance scale on the front and a hooded top. Rune strips are a
# separate glow export. Head: violet orb + halo.
def build_4e_body():
    clear_scene()
    dark = make_material("darkviolet", DARKVIOLET, metallic=0.15,
                         roughness=0.8)
    stone = make_material("stone_dark", STONE_DARK, metallic=0.1,
                          roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    box_game("base", (1.05, 0.25, 1.05), B(0.0, 0.12, 0.0), stone,
             bevel=0.03)
    ob = lathe("obelisk", [
        (0.58, 0.18), (0.52, 0.50), (0.40, 1.10), (0.30, 1.40),
        (0.02, 1.45),
    ], segments=4, mat=dark)
    ob.rotation_euler = game_euler(0.0, 45.0, 0.0)
    shade_flat(ob)
    box_game("band_low", (0.75, 0.07, 0.75), B(0.0, 0.50, 0.0), brass,
             bevel=0.015)
    box_game("band_high", (0.55, 0.07, 0.55), B(0.0, 1.05, 0.0), brass,
             bevel=0.015)
    # Balance scale on the front face.
    box_game("scale_bar", (0.90, 0.06, 0.06), B(0.0, 1.30, 0.42), brass,
             bevel=0.01)
    for side in (-1.0, 1.0):
        cylinder("chain", 0.015, 0.25, B(0.38 * side, 1.15, 0.42),
                 brass, vertices=8)
        cylinder("pan", 0.14, 0.03, B(0.38 * side, 1.00, 0.42), brass,
                 vertices=20)
    # Hooded top + brass ring at the hood base.
    cone("hood", 0.22, 0.30, B(0.0, 1.55, 0.0), dark, vertices=24)
    torus("hood_ring", 0.24, 0.025, B(0.0, 1.42, 0.0), brass)
    # Gold trim ring on the base slab.
    torus("trim_base", 0.55, 0.03, B(0.0, 0.25, 0.0), brass)
    export("tower_4e")


def build_4e_glow():
    clear_scene()
    vio = make_material("violet", VIOLET, metallic=0.1, roughness=0.3,
                        emission=VIOLET, emission_strength=1.6)
    # 3 violet rune strips on the front face (face at z ~0.31) —
    # wider strips, bigger eyes.
    for i, y in enumerate((0.70, 0.95, 1.20)):
        box_game("rune_%d" % i, (0.40, 0.06, 0.02), B(0.0, y, 0.33),
                 vio, bevel=0.008)
    # Glowing eyes under the hood.
    for side in (-1.0, 1.0):
        sphere("eye", 0.06, B(0.09 * side, 1.52, 0.20), vio,
               segments=12, rings=8)
    export("tower_4e_glow")


# ---------------------------------------------------------------- 4-F
# 발키리 수호대 (spark): armored valkyrie — steel torso, gold
# breastplate, white-gold wings, spear + shield, helmet crest.
# Halo + chest gem are a separate glow export. Head: winged helm.
def build_4f_body():
    clear_scene()
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    wing_m = make_material("wing", (0.92, 0.88, 0.75), metallic=0.2,
                           roughness=0.6)
    lathe("torso", [
        (0.55, 0.18), (0.58, 0.40), (0.45, 0.85), (0.40, 1.05),
        (0.32, 1.15),
    ], segments=48, mat=steel)
    sphere("breastplate", 0.35, B(0.0, 0.85, 0.15), gold,
           segments=24, rings=16, scale=(1.0, 0.6, 0.9))
    # Wings: flattened spheres splayed outward.
    for side in (-1.0, 1.0):
        w = sphere("wing", 0.40, B(0.50 * side, 1.15, -0.15), wing_m,
                   segments=24, rings=16, scale=(0.30, 0.50, 1.10))
        w.rotation_euler = game_euler(0.0, 0.0, -30.0 * side)
    # Spear (right side) + tip, shield (left front), helmet crest.
    spear = cylinder("spear", 0.045, 1.30, B(0.58, 0.95, 0.10), steel,
                     vertices=12, rot=game_euler(0.0, 0.0, -12.0))
    cone("spear_tip", 0.09, 0.30, B(0.72, 1.62, 0.10), steel,
         rot=game_euler(0.0, 0.0, -12.0), vertices=12)
    shield = cylinder("shield", 0.30, 0.06, B(-0.38, 0.75, 0.45), gold,
                      vertices=32, rot=game_euler(90.0, 0.0, 0.0))
    shield_rim = torus("shield_rim", 0.28, 0.03, B(-0.38, 0.75, 0.48),
                       steel)
    shield_rim.rotation_euler = game_euler(90.0, 0.0, 0.0)
    sphere("shield_boss", 0.09, B(-0.38, 0.75, 0.50), gold,
           segments=16, rings=12)
    box_game("crest", (0.06, 0.30, 0.35), B(0.0, 1.32, 0.0), gold,
             bevel=0.01)
    # Gold belt band on the torso + trim ring at the foot.
    torus("belt", 0.56, 0.03, B(0.0, 0.55, 0.0), gold)
    torus("trim_foot", 0.56, 0.03, B(0.0, 0.20, 0.0), gold)
    export("tower_4f")


def build_4f_glow():
    clear_scene()
    bolt = make_material("bolt", BOLT, metallic=0.1, roughness=0.3,
                         emission=BOLT, emission_strength=1.6)
    gold_g = make_material("gold_glow", GOLD, metallic=0.2,
                           roughness=0.4, emission=GOLD,
                           emission_strength=1.4)
    torus("halo", 0.34, 0.035, B(0.0, 1.48, 0.0), gold_g)
    sphere("gem", 0.10, B(0.0, 0.95, 0.42), bolt,
           segments=12, rings=8)
    for side in (-1.0, 1.0):
        sphere("gem_side", 0.06, B(0.24 * side, 0.88, 0.38), bolt,
               segments=12, rings=8)
    sphere("spear_glow", 0.06, B(0.72, 1.66, 0.10), bolt,
           segments=12, rings=8)
    export("tower_4f_glow")


if __name__ == "__main__":
    build_4a_body()
    build_4a_glow()
    build_4b_body()
    build_4b_glow()
    build_4c_body()
    build_4c_glow()
    build_4d_body()
    build_4e_body()
    build_4e_glow()
    build_4f_body()
    build_4f_glow()
    print("HEROES_T4_DONE")
