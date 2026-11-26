#!/usr/bin/env python3
"""Build Tier-2 tower hero models 2-A..2-I and export each as text
.obj + .mtl (Godot imports OBJ natively; text files push through
the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_heroes_t2.py
Output: models/tower_2a.obj, tower_2b.obj, tower_2c.obj, tower_2d.obj,
        tower_2e.obj, tower_2f.obj (+ tower_2f_lava.obj: glowing lava
        cracks, separate file so tower.gd can boost ONLY its emission),
        tower_2g.obj (+ tower_2g_head.obj: crystal cluster),
        tower_2h.obj (+ tower_2h_head.obj: ice cluster),
        tower_2i.obj (+ tower_2i_head.obj: lightning bolt + spark orbs)

Split rule (same as Tier 1): the BODY is one static mesh; the rotating
head stays procedural in tower.gd (aim / recoil / muzzle flash) —
except 2-G / 2-H / 2-I, whose signature visual IS the head (crystal
cluster / ice cluster / lightning bolt): for those the Blender mesh
is added to the head node in tower.gd instead. Scale matches the
procedural builders exactly (tier-1 s = 1.0; tower.gd scales by
1.0 + 0.14 * (tier - 1)).

Parents (data/recipes.json): 2-A = 1-A x2, 2-B = 1-A + 1-D,
2-C = 1-A + 1-E, 2-D = 1-B x2, 2-E = 1-B + 1-F, 2-F = 1-B + 1-D,
2-G = 1-C x2, 2-H = 1-C + 1-E, 2-I = 1-C + 1-F. Each Tier-2 reuses
its parents' parts (lathed clockwork bodies, wooden totem pillars,
stone + brass, coils, crystal shards) but is visually distinct:
bigger / doubled / combined parts, extra bands, tanks, shields.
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
LAVA = (1.0, 0.35, 0.10)
BOLT = (1.0, 0.85, 0.24)
IRON = (0.42, 0.44, 0.50)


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


# ---------------------------------------------------------------- 2-A
# 태엽 연사포 (1-A x2): bigger lathed rust body, TWO flank gears,
# double coil, rivet band. Head stays procedural (double barrel).
def build_2a():
    clear_scene()
    rust = make_material("rust", RUST, metallic=0.25, roughness=0.85)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    lathe("body", [
        (0.58, 0.18), (0.60, 0.30), (0.52, 0.55), (0.55, 0.85),
        (0.48, 1.05), (0.40, 1.10),
    ], segments=48, mat=rust)
    cylinder("band_low", 0.60, 0.06, B(0.0, 0.32, 0.0), brass_dark,
             vertices=48)
    cylinder("band_high", 0.55, 0.06, B(0.0, 0.88, 0.0), brass_dark,
             vertices=48)
    # Brass trim ring at the body foot + rivets on the upper band.
    torus("trim_foot", 0.58, 0.03, B(0.0, 0.20, 0.0), brass)
    # Rivets around the lower band.
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0
        sphere("rivet", 0.045, B(0.60 * math.cos(a), 0.32,
                                  0.60 * math.sin(a)), brass,
               segments=12, rings=8)
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0 + math.pi / 6.0
        sphere("rivet_high", 0.04, B(0.55 * math.cos(a), 0.88,
                                      0.55 * math.sin(a)), brass,
               segments=12, rings=8)
    # Two flank gears (1-A had one): bigger, 8 teeth each.
    side_gear("gear_l", 0.34, 8, 0.09, (-0.58, 0.65, 0.10), brass)
    side_gear("gear_r", 0.30, 8, 0.09, (0.58, 0.65, -0.10), brass)
    # Double coil on top (1-A had a single 4-turn coil).
    coil("coil", 2, 0.30, 1.08, 1.28, 0.05, brass)
    coil("coil2", 2, 0.18, 1.08, 1.28, 0.04, brass_dark)
    export("tower_2a")


# ---------------------------------------------------------------- 2-B
# 화염 방사기 (1-A + 1-D): copper lathed body, brass rings, side fuel
# tank with feed pipe, brazier rim. Head stays procedural (nozzle).
def build_2b():
    clear_scene()
    copper = make_material("copper", COPPER, metallic=0.8, roughness=0.35)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    lathe("body", [
        (0.55, 0.18), (0.58, 0.35), (0.50, 0.70), (0.52, 0.95),
        (0.44, 1.05),
    ], segments=48, mat=copper)
    torus("ring_low", 0.52, 0.035, B(0.0, 0.32, 0.0), brass)
    torus("ring_high", 0.50, 0.035, B(0.0, 0.95, 0.0), brass)
    torus("rim", 0.42, 0.035, B(0.0, 1.05, 0.0), brass_dark)
    # Side fuel tank (vertical, brass-dark) + cap + feed pipe.
    cylinder("tank", 0.22, 0.70, B(-0.58, 0.72, -0.15), brass_dark,
             vertices=32)
    sphere("tank_cap", 0.22, B(-0.58, 1.07, -0.15), brass,
           segments=24, rings=12, scale=(1.0, 0.5, 1.0))
    pipe = cylinder("pipe", 0.05, 0.42, B(-0.38, 0.95, -0.15), brass,
                    vertices=12, rot=game_euler(0.0, 0.0, 90.0))
    # Brass rivet band on the tank.
    cylinder("tank_band", 0.23, 0.05, B(-0.58, 0.72, -0.15), brass,
             vertices=32)
    # Brass trim ring at the body foot + rivets around the tank cap.
    torus("trim_foot", 0.55, 0.03, B(0.0, 0.20, 0.0), brass)
    for i in range(4):
        a = 2.0 * math.pi * i / 4.0
        sphere("tank_rivet", 0.035,
               B(-0.58 + 0.20 * math.cos(a), 1.00,
                 -0.15 + 0.20 * math.sin(a)), brass,
               segments=12, rings=8)
    export("tower_2b")


# ---------------------------------------------------------------- 2-C
# 냉각 분사기 (1-A + 1-E): brass lathed body, frost ring, coolant
# tank with ice shard. Head stays procedural (nozzle + shard).
def build_2c():
    clear_scene()
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6,
                               roughness=0.5)
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25)
    frost_top = make_material("frost_top", FROST_TOP, metallic=0.0,
                              roughness=0.5)
    lathe("body", [
        (0.52, 0.18), (0.55, 0.35), (0.48, 0.70), (0.50, 0.95),
        (0.42, 1.02),
    ], segments=48, mat=brass)
    cylinder("band_low", 0.55, 0.06, B(0.0, 0.32, 0.0), brass_dark,
             vertices=48)
    torus("frost_ring", 0.50, 0.04, B(0.0, 0.55, 0.0), ice)
    cylinder("cap", 0.44, 0.08, B(0.0, 1.02, 0.0), brass_dark,
             vertices=32)
    # Coolant tank (pale frost) + ice shard on top.
    cylinder("tank", 0.20, 0.60, B(0.52, 0.68, -0.12), frost_top,
             vertices=32)
    cylinder("tank_band", 0.21, 0.05, B(0.52, 0.68, -0.12), brass,
             vertices=32)
    crystal_shard("tank_shard", 0.10, 0.35, (0.52, 0.98, -0.12),
                  (0.0, 0.0, 0.0), ice)
    # Frost trim ring at the body foot + ice shard cluster on the cap.
    torus("trim_foot", 0.52, 0.03, B(0.0, 0.20, 0.0), ice)
    for i, dx in enumerate((-0.15, 0.0, 0.15)):
        crystal_shard("cap_shard_%d" % i, 0.08, 0.30,
                      (dx, 1.06, 0.0), (6.0 * (i - 1), 0.0, 0.0), ice)
    export("tower_2c")


# ---------------------------------------------------------------- 2-D
# 목각 수호병 (1-B x2): bigger totem pillar, 10-tooth gear base,
# round shield on the front, spear on the flank. Head stays
# procedural (totem face + spike).
def build_2d():
    clear_scene()
    wood = make_material("wood", WOOD, metallic=0.05, roughness=0.9)
    wood_dark = make_material("wood_dark", WOOD_DARK, metallic=0.05,
                              roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    flat_gear("gear_base", 0.66, 10, 0.10, (0.0, 0.22, 0.0), brass,
              tooth_radial=0.16, tooth_tang=0.13)
    box_game("base_block", (0.55, 0.28, 0.55), B(0.0, 0.36, 0.0),
             wood_dark, bevel=0.02)
    box_game("pillar", (0.46, 1.05, 0.46), B(0.0, 0.80, 0.0),
             wood, bevel=0.03)
    cylinder("band_low", 0.29, 0.07, B(0.0, 0.52, 0.0), brass, vertices=32)
    cylinder("band_high", 0.29, 0.07, B(0.0, 1.10, 0.0), brass, vertices=32)
    box_game("cap", (0.52, 0.12, 0.52), B(0.0, 1.28, 0.0), wood_dark,
             bevel=0.02)
    # Round shield on the front (+z): disc + boss, facing forward.
    shield = cylinder("shield", 0.42, 0.06, B(0.0, 0.78, 0.30), brass,
                      vertices=32, rot=game_euler(90.0, 0.0, 0.0))
    sphere("shield_boss", 0.12, B(0.0, 0.78, 0.35), brass,
           segments=24, rings=12)
    # Shield rim ring + brass trim ring at the pillar foot.
    rim = torus("shield_rim", 0.40, 0.03, B(0.0, 0.78, 0.33), brass)
    rim.rotation_euler = game_euler(90.0, 0.0, 0.0)
    torus("trim_foot", 0.32, 0.03, B(0.0, 0.44, 0.0), brass)
    # Spear on the right flank: shaft + brass tip.
    cylinder("spear", 0.045, 1.50, B(0.55, 0.85, -0.12), wood,
             vertices=12)
    cone("spear_tip", 0.08, 0.25, B(0.55, 1.68, -0.12), brass,
         vertices=12)
    export("tower_2d")


# ---------------------------------------------------------------- 2-E
# 전격 철퇴병 (1-B + 1-F): dark iron lathed column, riveted copper
# bands, heavy foot, top socket. Head stays procedural (spiked mace).
def build_2e():
    clear_scene()
    iron = make_material("iron", IRON, metallic=0.5, roughness=0.5)
    copper = make_material("copper", COPPER, metallic=0.8, roughness=0.35)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    cylinder("foot", 0.62, 0.25, B(0.0, 0.12, 0.0), iron, vertices=48)
    lathe("body", [
        (0.50, 0.25), (0.52, 0.45), (0.44, 0.85), (0.46, 1.05),
        (0.38, 1.12),
    ], segments=48, mat=iron)
    torus("band_low", 0.50, 0.04, B(0.0, 0.45, 0.0), copper)
    torus("band_high", 0.44, 0.04, B(0.0, 0.95, 0.0), copper)
    # Rivets around the lower band.
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0
        sphere("rivet", 0.04, B(0.50 * math.cos(a), 0.45,
                                 0.50 * math.sin(a)), brass,
               segments=12, rings=8)
    # Copper trim ring at the foot + rivets on the upper band +
    # brass finial spike on the socket.
    torus("trim_foot", 0.50, 0.03, B(0.0, 0.27, 0.0), copper)
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0 + math.pi / 6.0
        sphere("rivet_high", 0.035, B(0.44 * math.cos(a), 0.95,
                                       0.44 * math.sin(a)), brass,
               segments=12, rings=8)
    cone("finial", 0.08, 0.22, B(0.0, 1.26, 0.0), brass, vertices=12)
    cylinder("socket", 0.30, 0.10, B(0.0, 1.12, 0.0), copper,
             vertices=32)
    export("tower_2e")


# ---------------------------------------------------------------- 2-F
# 마그마 토템 (1-B + 1-D): stone totem, base slab, top slab, dragon
# horns. Lava cracks are a SEPARATE export (tower_2f_lava.obj) so
# tower.gd can boost only the lava emission.
def build_2f_body():
    clear_scene()
    stone = make_material("stone_dark", STONE_DARK, metallic=0.1,
                          roughness=0.9)
    box_game("base", (0.95, 0.25, 0.95), B(0.0, 0.12, 0.0), stone,
             bevel=0.03)
    box_game("totem", (0.55, 1.05, 0.55), B(0.0, 0.72, 0.0), stone,
             bevel=0.03)
    box_game("top_slab", (0.60, 0.10, 0.60), B(0.0, 1.28, 0.0), stone,
             bevel=0.02)
    # Dragon horns, tilted outward +-35 deg (like 1-D).
    for side in (-1.0, 1.0):
        cone("horn", 0.09, 0.30, B(0.62 * side, 0.90, 0.0), stone,
             rot=game_euler(0.0, 0.0, -35.0 * side), vertices=12)
    # Brass trim ring on the base slab + corner studs on the top slab.
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    torus("trim_base", 0.48, 0.03, B(0.0, 0.25, 0.0), brass)
    for cx in (-0.24, 0.24):
        for cz in (-0.24, 0.24):
            cylinder("top_stud", 0.05, 0.12, B(cx, 1.33, cz), brass,
                     vertices=12)
    export("tower_2f")


def build_2f_lava():
    clear_scene()
    lava = make_material("lava", LAVA, metallic=0.0, roughness=0.4,
                         emission=LAVA, emission_strength=2.0)
    # 3 glowing crack strips on the front face (z = 0.285, just
    # proud of the 0.55-wide totem face at z = 0.275) — wider now so
    # the lava reads at the isometric camera distance.
    for i in range(3):
        x = -0.15 + 0.15 * i
        box_game("crack_%d" % i, (0.09, 0.55, 0.02), B(x, 0.72, 0.285),
                 lava, rot=game_euler(0.0, 0.0, 12.0 * (i - 1)),
                 bevel=0.008)
    # Glowing lava pool on the top slab.
    cylinder("pool", 0.18, 0.04, B(0.0, 1.34, 0.0), lava, vertices=24)
    export("tower_2f_lava")


# ---------------------------------------------------------------- 2-G
def build_2g_body():
    clear_scene()
    stone = make_material("stone", STONE, metallic=0.1, roughness=0.9)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    # Wider stone base slab + 4 brass corner studs + front gear
    # (1-C body, scaled up for the Tier-2 amplifier).
    box_game("base", (1.10, 0.28, 1.10), B(0.0, 0.14, 0.0), stone,
             bevel=0.03)
    for cx in (-0.45, 0.45):
        for cz in (-0.45, 0.45):
            cylinder("stud", 0.09, 0.30, B(cx, 0.30, cz), brass,
                     vertices=16)
    gear = bpy.data.objects.new("gear_front", None)
    bpy.context.collection.objects.link(gear)
    gear.location = B(0.0, 0.32, 0.58)
    gear.rotation_euler = (math.pi / 2.0, 0.0, 0.0)
    hub = cylinder("gear_front_hub", 0.17, 0.07, (0.0, 0.0, 0.0), brass,
                   vertices=24)
    hub.parent = gear
    for i in range(7):
        a = 2.0 * math.pi * i / 7.0
        tooth = box_beveled(
            "gear_front_tooth", (0.07, 0.06, 0.06),
            (math.cos(a) * 0.21, math.sin(a) * 0.21, 0.0), brass,
            bevel=0.01)
        tooth.rotation_euler = (0.0, 0.0, -a)
        tooth.parent = gear
    # Brass trim ring around the slab's top edge.
    torus("trim", 0.55, 0.03, B(0.0, 0.28, 0.0), brass)
    export("tower_2g")


def build_2g_head():
    clear_scene()
    cry = make_material("crystal", CRYSTAL, metallic=0.1, roughness=0.3,
                        emission=CRYSTAL, emission_strength=1.4)
    # Taller 3-shard cluster than 1-C (head-local coords, head at
    # y 0.4 in tower.gd): central shard + 2 flanking + 2 small base
    # + 2 satellite shards so the cluster reads wider.
    shards = [
        ((0.0, 0.55, 0.0), 0.27, 1.45, (0.0, 0.0, 0.0)),
        ((-0.32, 0.40, 0.12), 0.15, 0.85, (12.0, 0.0, 6.0)),
        ((0.32, 0.42, 0.10), 0.15, 0.90, (-12.0, 0.0, -6.0)),
        ((0.12, 0.28, -0.28), 0.11, 0.55, (8.0, 0.0, 4.0)),
        ((-0.12, 0.28, -0.26), 0.11, 0.55, (-8.0, 0.0, -4.0)),
        ((0.24, 0.28, 0.30), 0.10, 0.50, (10.0, 0.0, 5.0)),
        ((-0.24, 0.28, 0.30), 0.10, 0.50, (-10.0, 0.0, -5.0)),
    ]
    for i, (pos, r, h, tilt) in enumerate(shards):
        crystal_shard("shard_%d" % i, r, h, pos, tilt, cry)
    export("tower_2g_head")


# ---------------------------------------------------------------- 2-H
def build_2h_body():
    clear_scene()
    frost = make_material("frost_stone", FROST_STONE, metallic=0.05,
                          roughness=0.9)
    top = make_material("frost_top", FROST_TOP, metallic=0.0,
                        roughness=0.5)
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25)
    # Frosty pedestal + pale snow cap + ice ring (1-E body, bigger).
    box_game("pedestal", (0.95, 0.55, 0.95), B(0.0, 0.27, 0.0), frost,
             bevel=0.03)
    box_game("top_slab", (1.00, 0.07, 1.00), B(0.0, 0.56, 0.0), top,
             bevel=0.015)
    torus("ice_ring", 0.52, 0.035, B(0.0, 0.30, 0.0), ice)
    # Ice trim ring on the pedestal foot + corner shards on the slab.
    torus("trim", 0.50, 0.03, B(0.0, 0.54, 0.0), ice)
    for cx in (-0.42, 0.42):
        for cz in (-0.42, 0.42):
            crystal_shard("corner_shard", 0.07, 0.32, (cx, 0.59, cz),
                          (8.0, 0.0, 8.0), ice)
    export("tower_2h")


def build_2h_head():
    clear_scene()
    ice = make_material("ice", ICE, metallic=0.05, roughness=0.25,
                        emission=ICE, emission_strength=1.0)
    # Bigger 3-shard ice cluster than 1-E (head-local, head at y 0.6)
    # + 2 satellite shards so the cluster reads wider.
    shards = [
        ((0.0, 0.50, 0.0), 0.25, 1.35, (0.0, 0.0, 0.0)),
        ((-0.30, 0.35, 0.10), 0.15, 0.85, (14.0, 0.0, 7.0)),
        ((0.30, 0.38, 0.08), 0.15, 0.90, (-14.0, 0.0, -7.0)),
        ((0.22, 0.28, 0.28), 0.10, 0.50, (10.0, 0.0, 5.0)),
        ((-0.22, 0.28, 0.28), 0.10, 0.50, (-10.0, 0.0, -5.0)),
    ]
    for i, (pos, r, h, tilt) in enumerate(shards):
        crystal_shard("shard_%d" % i, r, h, pos, tilt, ice)
    export("tower_2h_head")


# ---------------------------------------------------------------- 2-I
def build_2i_body():
    clear_scene()
    copper = make_material("copper", COPPER, metallic=0.8, roughness=0.35)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    stone = make_material("stone_dark", STONE_DARK, metallic=0.1,
                          roughness=0.9)
    # Taller coil than 1-F (4 turns) + brass rod + base disc +
    # stone insulator rings around the rod + brass trim on the disc.
    cylinder("base_disc", 0.50, 0.12, B(0.0, 0.06, 0.0), brass,
             vertices=48)
    torus("trim_disc", 0.48, 0.03, B(0.0, 0.12, 0.0), brass)
    coil("coil", 4, 0.45, 0.25, 1.05, 0.07, copper)
    cylinder("rod", 0.08, 1.20, B(0.0, 0.90, 0.0), brass, vertices=16)
    torus("insulator_low", 0.12, 0.03, B(0.0, 0.50, 0.0), stone)
    torus("insulator_high", 0.12, 0.03, B(0.0, 0.90, 0.0), stone)
    torus("insulator_top", 0.12, 0.03, B(0.0, 1.25, 0.0), stone)
    export("tower_2i")


def build_2i_head():
    clear_scene()
    bolt = make_material("bolt", BOLT, metallic=0.1, roughness=0.3,
                         emission=BOLT, emission_strength=2.6)
    # Bigger zigzag bolt than 1-F + tip spark + 3 orbiting spark orbs
    # (head-local, head at y 1.5 in tower.gd).
    segs = [
        ((0.10, 0.35, 0.0), (0.14, 0.65, 0.06), 25.0),
        ((-0.08, 0.85, 0.0), (0.14, 0.55, 0.06), -30.0),
        ((0.05, 1.25, 0.0), (0.12, 0.50, 0.06), 20.0),
    ]
    for i, (pos, size, rot_z) in enumerate(segs):
        box_game("bolt_%d" % i, size, B(*pos), bolt,
                 rot=game_euler(0.0, 0.0, rot_z), bevel=0.02)
    sphere("tip", 0.14, B(0.10, 1.55, 0.0), bolt, segments=24, rings=12)
    for i in range(4):
        a = 2.0 * math.pi * i / 4.0
        sphere("orb_%d" % i, 0.08,
               B(0.45 * math.cos(a), 0.40, 0.45 * math.sin(a)), bolt,
               segments=16, rings=8)
    export("tower_2i_head")


if __name__ == "__main__":
    build_2a()
    build_2b()
    build_2c()
    build_2d()
    build_2e()
    build_2f_body()
    build_2f_lava()
    build_2g_body()
    build_2g_head()
    build_2h_body()
    build_2h_head()
    build_2i_body()
    build_2i_head()
    print("HEROES_T2_DONE")
