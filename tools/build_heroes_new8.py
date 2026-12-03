#!/usr/bin/env python3
"""Build hero models for the 8 Lucky Defense towers added 2026-12-02
(2-L/3-I/3-J/4-I/4-J/4-K/5-G/5-H) and export each as text .obj + .mtl
(Godot imports OBJ natively; text files push through the snapshot
route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_heroes_new8.py
Output: models/tower_2l.obj (no glow),
        tower_3i.obj (+ tower_3i_glow.obj: violet gravity core),
        tower_3j.obj (+ tower_3j_glow.obj: terminal orb),
        tower_4i.obj (+ tower_4i_glow.obj: furnace core window),
        tower_4j.obj (+ tower_4j_glow.obj: muzzle ring),
        tower_4k.obj (+ tower_4k_glow.obj: rail strips),
        tower_5g.obj (+ tower_5g_glow.obj: black-hole core + vortex ring),
        tower_5h.obj (+ tower_5h_glow.obj: cradle core)

Split rule (same as Tiers 1-6): the BODY is one static mesh; the
rotating head stays procedural in tower.gd. Scale matches the
procedural builders exactly (tier-1 s = 1.0; tower.gd scales by
1.0 + 0.14 * (tier - 1)). Body tops stay below the head height so
the procedural head never sinks into the Blender body. Footprint:
half-extent <= 1.0 in x/z (tests/verify_models.gd enforces it).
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





# Extra palette (same values as build_heroes_t4.py).
GOLD = (0.85, 0.65, 0.20)
GOLD_DARK = (0.60, 0.44, 0.14)
VIOLET = (0.65, 0.55, 0.98)
DARKVIOLET = (0.16, 0.13, 0.25)
EMBER = (1.0, 0.45, 0.10)
OBSIDIAN = (0.10, 0.09, 0.11)
PALE = (0.88, 0.86, 0.80)
STEEL = (0.55, 0.58, 0.62)
DARKSTEEL = (0.22, 0.23, 0.26)
RAILBLUE = (0.45, 0.75, 1.0)


# ---------------------------------------------------------------- 2-L
# 진동 박격포 (physical, splash): stubby brass mortar — wide lathed
# base, short fat barrel tilted up, two vibration rings around the
# body. Head: stubby muzzle (procedural, tower.gd).
def build_2l_body():
    clear_scene()
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    iron = make_material("iron", IRON, metallic=0.5, roughness=0.5)
    lathe("body", [
        (0.62, 0.18), (0.64, 0.32), (0.52, 0.55), (0.48, 0.72),
        (0.40, 0.80),
    ], segments=48, mat=iron)
    torus("band_low", 0.62, 0.04, B(0.0, 0.34, 0.0), brass_dark)
    torus("band_high", 0.50, 0.035, B(0.0, 0.68, 0.0), brass_dark)
    # Vibration rings (thin, slightly proud of the body).
    torus("vib_ring1", 0.60, 0.025, B(0.0, 0.48, 0.0), brass)
    torus("vib_ring2", 0.56, 0.025, B(0.0, 0.58, 0.0), brass)
    # Short fat barrel, tilted 30 deg up, pointing +z (game).
    cylinder("barrel", 0.22, 0.55, B(0.0, 0.95, 0.18), brass,
             vertices=24, rot=game_euler(-30.0, 0.0, 0.0))
    cylinder("barrel_lip", 0.26, 0.08, B(0.0, 1.12, 0.33), brass_dark,
             vertices=24, rot=game_euler(-30.0, 0.0, 0.0))
    # Side trunnion caps.
    for side in (-1.0, 1.0):
        cylinder("trunnion", 0.10, 0.10, B(0.52 * side, 0.72, 0.0),
                 brass_dark, vertices=16,
                 rot=game_euler(0.0, 0.0, 90.0))
    torus("trim_foot", 0.66, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_2l")


# ---------------------------------------------------------------- 3-I
# 중력자 발사기 (physical, pull/slow): dark-iron lathed column,
# brass rings, twin side projector dishes, top emitter ring with a
# violet core (separate glow export). Head: emitter dish (procedural).
def build_3i_body():
    clear_scene()
    iron = make_material("iron", IRON, metallic=0.5, roughness=0.5)
    darksteel = make_material("darksteel", DARKSTEEL, metallic=0.55,
                              roughness=0.5)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    lathe("body", [
        (0.60, 0.18), (0.62, 0.35), (0.50, 0.80), (0.46, 1.05),
        (0.38, 1.15),
    ], segments=48, mat=darksteel)
    torus("band_low", 0.60, 0.04, B(0.0, 0.38, 0.0), brass_dark)
    torus("band_mid", 0.52, 0.035, B(0.0, 0.78, 0.0), brass)
    torus("band_high", 0.46, 0.035, B(0.0, 1.02, 0.0), brass_dark)
    # Twin side projector dishes (flattened cones facing outward).
    for side in (-1.0, 1.0):
        cone("dish", 0.22, 0.18, B(0.55 * side, 0.85, 0.0), iron,
             rot=game_euler(0.0, 0.0, -90.0 * side), vertices=24)
        sphere("dish_hub", 0.08, B(0.58 * side, 0.85, 0.0), brass,
               segments=12, rings=8)
    # Top emitter ring.
    torus("emitter_ring", 0.36, 0.05, B(0.0, 1.18, 0.0), brass)
    cylinder("emitter_post", 0.10, 0.22, B(0.0, 1.22, 0.0), iron,
             vertices=16)
    torus("trim_foot", 0.64, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_3i")


def build_3i_glow():
    clear_scene()
    violet = make_material("violet", VIOLET, metallic=0.1, roughness=0.3,
                           emission=VIOLET, emission_strength=2.0)
    sphere("core", 0.20, B(0.0, 1.24, 0.0), violet,
           segments=24, rings=12)
    for side in (-1.0, 1.0):
        sphere("dish_glow", 0.07, B(0.62 * side, 0.85, 0.0), violet,
               segments=12, rings=8)
    export("tower_3i_glow")


# ---------------------------------------------------------------- 3-J
# 전도체 코일 (spark, chain/stun): stone/brass base, copper helix
# coil rising to a terminal orb (separate glow export). Head: small
# spark orb (procedural, tower.gd).
def build_3j_body():
    clear_scene()
    stone_dark = make_material("stone_dark", STONE_DARK, metallic=0.1,
                               roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    copper = make_material("copper", COPPER, metallic=0.75,
                           roughness=0.45)
    lathe("body", [
        (0.58, 0.18), (0.60, 0.32), (0.46, 0.55), (0.40, 0.62),
    ], segments=48, mat=stone_dark)
    torus("band", 0.58, 0.04, B(0.0, 0.34, 0.0), brass)
    cylinder("post", 0.16, 0.55, B(0.0, 0.85, 0.0), copper, vertices=20)
    # Copper helix coil around the post (true helix, like 1-A).
    coil("helix", 4, 0.26, 0.62, 1.08, 0.035, copper)
    # Terminal cap disc + rod.
    cylinder("cap", 0.30, 0.06, B(0.0, 1.14, 0.0), brass, vertices=24)
    cylinder("rod", 0.05, 0.18, B(0.0, 1.24, 0.0), copper, vertices=12)
    torus("trim_foot", 0.62, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_3j")


def build_3j_glow():
    clear_scene()
    bolt = make_material("bolt", BOLT, metallic=0.1, roughness=0.3,
                         emission=BOLT, emission_strength=2.4)
    sphere("orb", 0.16, B(0.0, 1.36, 0.0), bolt,
           segments=24, rings=12)
    for i in range(4):
        a = 2.0 * math.pi * i / 4.0
        sphere("arc_%d" % i, 0.05,
               B(0.26 * math.cos(a), 0.85, 0.26 * math.sin(a)), bolt,
               segments=10, rings=6)
    export("tower_3j_glow")


# ---------------------------------------------------------------- 4-I
# 용광로 발리스타 (fire, burn/zone): wide furnace body like 3-B but
# bigger, with ballista arms on top and a chimney; glowing furnace
# core window (separate glow export). Head: big nozzle (procedural).
def build_4i_body():
    clear_scene()
    stone_dark = make_material("stone_dark", STONE_DARK, metallic=0.1,
                               roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    copper = make_material("copper", COPPER, metallic=0.75,
                           roughness=0.45)
    lathe("body", [
        (0.68, 0.18), (0.70, 0.35), (0.60, 0.80), (0.56, 1.00),
        (0.48, 1.08),
    ], segments=48, mat=stone_dark)
    torus("band_low", 0.68, 0.04, B(0.0, 0.38, 0.0), brass_dark)
    torus("band_high", 0.60, 0.04, B(0.0, 0.78, 0.0), brass)
    # Chimney + feed pipes.
    cylinder("chimney", 0.14, 0.45, B(-0.30, 1.15, -0.15), copper,
             vertices=20)
    cylinder("chimney_cap", 0.18, 0.06, B(-0.30, 1.38, -0.15), brass_dark,
             vertices=20)
    cylinder("pipe", 0.09, 0.50, B(0.35, 1.05, -0.20), copper,
             vertices=16, rot=game_euler(25.0, 0.0, 0.0))
    # Ballista arms on top (angled, static cradle — the head aims).
    for side in (-1.0, 1.0):
        box_game("arm", (0.55, 0.10, 0.10), B(0.42 * side, 1.16, 0.10),
                 brass, rot=game_euler(0.0, 0.0, 18.0 * side),
                 bevel=0.015)
        box_game("arm_tip", (0.10, 0.10, 0.22), B(0.68 * side, 1.30, 0.10),
                 brass_dark, bevel=0.01)
    # Side gear (flank, like 1-A).
    side_gear("flank_gear", 0.24, 6, 0.07, B(0.62, 0.62, 0.0), brass)
    torus("trim_foot", 0.72, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_4i")


def build_4i_glow():
    clear_scene()
    ember = make_material("ember", EMBER, metallic=0.0, roughness=0.4,
                          emission=EMBER, emission_strength=2.2)
    sphere("core", 0.34, B(0.0, 0.70, 0.50), ember,
           segments=32, rings=16, scale=(1.0, 0.55, 1.0))
    for side in (-1.0, 1.0):
        sphere("vent", 0.07, B(0.38 * side, 0.70, 0.48), ember,
               segments=12, rings=8)
        sphere("vent_up", 0.06, B(0.24 * side, 0.95, 0.50), ember,
               segments=12, rings=8)
    export("tower_4i_glow")


# ---------------------------------------------------------------- 4-J
# 중력폭격기 (physical, AoE): mid bombard cannon — lathed body, big
# barrel angled 40 deg up, gravity ring around the barrel base.
# Head: muzzle block (procedural, tower.gd).
def build_4j_body():
    clear_scene()
    darksteel = make_material("darksteel", DARKSTEEL, metallic=0.55,
                              roughness=0.5)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    lathe("body", [
        (0.64, 0.18), (0.66, 0.35), (0.54, 0.75), (0.50, 0.95),
        (0.42, 1.02),
    ], segments=48, mat=darksteel)
    torus("band_low", 0.64, 0.04, B(0.0, 0.38, 0.0), brass_dark)
    torus("band_high", 0.54, 0.035, B(0.0, 0.72, 0.0), brass)
    # Big barrel, 40 deg up, pointing +z.
    cylinder("barrel", 0.24, 0.75, B(0.0, 1.10, 0.22), darksteel,
             vertices=24, rot=game_euler(-40.0, 0.0, 0.0))
    cylinder("barrel_ring", 0.28, 0.08, B(0.0, 1.32, 0.42), brass_dark,
             vertices=24, rot=game_euler(-40.0, 0.0, 0.0))
    # Gravity ring around the barrel base (flat, axis = game Y).
    torus("grav_ring", 0.42, 0.035, B(0.0, 0.92, 0.10), brass)
    # Side stabilizer fins.
    for side in (-1.0, 1.0):
        box_game("fin", (0.10, 0.45, 0.30), B(0.58 * side, 0.60, -0.05),
                 darksteel, bevel=0.015)
    torus("trim_foot", 0.68, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_4j")


def build_4j_glow():
    clear_scene()
    violet = make_material("violet", VIOLET, metallic=0.1, roughness=0.3,
                           emission=VIOLET, emission_strength=2.0)
    torus("muzzle_ring", 0.24, 0.045, B(0.0, 1.42, 0.52), violet)
    sphere("core", 0.14, B(0.0, 0.92, 0.52), violet,
           segments=16, rings=10)
    export("tower_4j_glow")


# ---------------------------------------------------------------- 4-K
# 레일건 (physical, single heavy shot): lathed base + twin-rail
# cradle (two parallel rails, static — the head carries the long
# rails). Glow: blue rail strips (separate glow export).
def build_4k_body():
    clear_scene()
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    darksteel = make_material("darksteel", DARKSTEEL, metallic=0.55,
                              roughness=0.5)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    lathe("body", [
        (0.62, 0.18), (0.64, 0.35), (0.52, 0.70), (0.48, 0.90),
        (0.40, 0.98),
    ], segments=48, mat=darksteel)
    torus("band_low", 0.62, 0.04, B(0.0, 0.38, 0.0), brass_dark)
    torus("band_high", 0.52, 0.035, B(0.0, 0.68, 0.0), brass)
    # Twin-rail cradle: two parallel rails running front-back (+z),
    # held by cross supports.
    for side in (-1.0, 1.0):
        box_game("rail", (0.09, 0.09, 0.85), B(0.16 * side, 1.06, 0.10),
                 steel, bevel=0.01)
        box_game("rail_support", (0.10, 0.22, 0.10),
                 B(0.16 * side, 0.94, -0.20), brass_dark, bevel=0.01)
        box_game("rail_support_f", (0.10, 0.22, 0.10),
                 B(0.16 * side, 0.94, 0.38), brass_dark, bevel=0.01)
    # Capacitor banks on the flanks.
    for side in (-1.0, 1.0):
        box_game("capacitor", (0.16, 0.34, 0.30), B(0.55 * side, 0.62, 0.0),
                 steel, bevel=0.02)
    torus("trim_foot", 0.66, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_4k")


def build_4k_glow():
    clear_scene()
    railblue = make_material("railblue", RAILBLUE, metallic=0.1,
                             roughness=0.3, emission=RAILBLUE,
                             emission_strength=2.2)
    for side in (-1.0, 1.0):
        box_game("rail_strip", (0.05, 0.05, 0.80),
                 B(0.16 * side, 1.06, 0.10), railblue, bevel=0.005)
        sphere("cap_glow", 0.06, B(0.55 * side, 0.62, 0.16), railblue,
               segments=12, rings=8)
    export("tower_4k_glow")


# ---------------------------------------------------------------- 5-G
# 블랙홀 포탑 (physical, AoE+pull): obsidian lathed body, stacked
# vortex tori spiralling up to a dark core (separate glow export).
# Head: vortex crown (procedural, tower.gd).
def build_5g_body():
    clear_scene()
    obsidian = make_material("obsidian", OBSIDIAN, metallic=0.4,
                             roughness=0.4)
    darkviolet = make_material("darkviolet", DARKVIOLET, metallic=0.3,
                               roughness=0.5)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    lathe("body", [
        (0.66, 0.18), (0.68, 0.35), (0.56, 0.80), (0.52, 1.05),
        (0.44, 1.15),
    ], segments=48, mat=obsidian)
    torus("band_low", 0.66, 0.04, B(0.0, 0.38, 0.0), darkviolet)
    # Vortex: stacked tori, shrinking radius, rising — a spiral read.
    for i in range(4):
        r = 0.50 - 0.08 * i
        y = 0.95 + 0.12 * i
        torus("vortex_%d" % i, r, 0.045, B(0.0, y, 0.0), darkviolet)
    # Event-horizon disc (thin dark cylinder) at the top.
    cylinder("horizon", 0.30, 0.05, B(0.0, 1.42, 0.0), obsidian,
             vertices=32)
    torus("horizon_rim", 0.30, 0.03, B(0.0, 1.42, 0.0), brass)
    torus("trim_foot", 0.70, 0.035, B(0.0, 0.20, 0.0), brass)
    export("tower_5g")


def build_5g_glow():
    clear_scene()
    violet = make_material("violet", VIOLET, metallic=0.1, roughness=0.3,
                           emission=VIOLET, emission_strength=2.4)
    sphere("core", 0.22, B(0.0, 1.45, 0.0), violet,
           segments=24, rings=12)
    torus("vortex_ring", 0.42, 0.04, B(0.0, 1.07, 0.0), violet)
    torus("vortex_ring2", 0.34, 0.035, B(0.0, 1.31, 0.0), violet)
    export("tower_5g_glow")


# ---------------------------------------------------------------- 5-H
# 궤도포 (physical, AoE): massive gold-trimmed base, angled giant
# barrel cradle pointing skyward, side stabilizers. Head: long
# barrel (procedural, tower.gd).
def build_5h_body():
    clear_scene()
    steel = make_material("steel", STEEL, metallic=0.6, roughness=0.4)
    darksteel = make_material("darksteel", DARKSTEEL, metallic=0.55,
                              roughness=0.5)
    gold = make_material("gold", GOLD, metallic=0.85, roughness=0.3)
    gold_dark = make_material("gold_dark", GOLD_DARK, metallic=0.6,
                              roughness=0.5)
    lathe("body", [
        (0.70, 0.18), (0.72, 0.35), (0.60, 0.80), (0.56, 1.05),
        (0.46, 1.15),
    ], segments=48, mat=darksteel)
    torus("band_low", 0.70, 0.045, B(0.0, 0.38, 0.0), gold_dark)
    torus("band_high", 0.60, 0.04, B(0.0, 0.78, 0.0), gold)
    # Giant barrel cradle, 55 deg up, pointing +z.
    cylinder("cradle", 0.30, 0.70, B(0.0, 1.28, 0.12), steel,
             vertices=28, rot=game_euler(-55.0, 0.0, 0.0))
    cylinder("cradle_ring", 0.34, 0.08, B(0.0, 1.50, 0.30), gold_dark,
             vertices=28, rot=game_euler(-55.0, 0.0, 0.0))
    # Side stabilizer arms + counterweight blocks.
    for side in (-1.0, 1.0):
        box_game("stab", (0.14, 0.70, 0.14), B(0.66 * side, 0.72, -0.10),
                 steel, rot=game_euler(0.0, 0.0, -20.0 * side),
                 bevel=0.02)
        box_game("weight", (0.26, 0.26, 0.26), B(0.80 * side, 1.02, -0.10),
                 gold_dark, bevel=0.03)
    torus("trim_foot", 0.74, 0.04, B(0.0, 0.20, 0.0), gold)
    export("tower_5h")


def build_5h_glow():
    clear_scene()
    railblue = make_material("railblue", RAILBLUE, metallic=0.1,
                             roughness=0.3, emission=RAILBLUE,
                             emission_strength=2.0)
    gold_g = make_material("gold_glow", GOLD, metallic=0.2,
                           roughness=0.4, emission=GOLD,
                           emission_strength=1.6)
    sphere("core", 0.16, B(0.0, 1.05, 0.46), railblue,
           segments=16, rings=10)
    torus("cradle_glow", 0.30, 0.035, B(0.0, 1.50, 0.30), gold_g)
    export("tower_5h_glow")


if __name__ == "__main__":
    build_2l_body()
    build_3i_body()
    build_3i_glow()
    build_3j_body()
    build_3j_glow()
    build_4i_body()
    build_4i_glow()
    build_4j_body()
    build_4j_glow()
    build_4k_body()
    build_4k_glow()
    build_5g_body()
    build_5g_glow()
    build_5h_body()
    build_5h_glow()
    print("HEROES_NEW8_DONE")
