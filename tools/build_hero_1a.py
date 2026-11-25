#!/usr/bin/env python3
"""Build the 1-A rusted clockwork tower hero model and export it as
text .obj + .mtl (Godot imports OBJ natively; text files push through
the snapshot route, unlike binary .glb).

Run:  ~/blender/blender --background --python tools/build_hero_1a.py
Output: models/tower_1a.obj + models/tower_1a.mtl

The model is the BODY ONLY (base plinth, tier rings and the rotating
head with barrel/muzzle stay procedural in tower.gd, so aim / recoil /
muzzle flash keep working). Scale matches the procedural 1-A exactly:
body spans y 0.18..1.08, gear on the +X flank, spring coil on top.

Techniques (vs the old faceted primitives): lathed body profile with
rounded transitions, bevelled gear teeth, a true helix spring coil,
48-segment lathe / smooth shading everywhere.
"""
import math
import os
import sys

import bpy

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")
OUT_OBJ = os.path.join(OUT_DIR, "tower_1a.obj")

# Palette matches scripts/theme.gd (linear-ish sRGB values as stored).
RUST = (0.42, 0.40, 0.38)
BRASS = (0.788, 0.592, 0.247)
BRASS_DARK = (0.541, 0.392, 0.125)


def B(x, y, z):
    """Game coords (x right, y up, z forward) -> Blender coords
    (x right, y forward, z up). Blender is Z-up; the game is Y-up."""
    return (x, -z, y)


def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for coll in (bpy.data.meshes, bpy.data.curves, bpy.data.materials):
        for block in list(coll):
            if block.users == 0:
                coll.remove(block)


def make_material(name, rgb, metallic=0.3, roughness=0.6):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def shade_smooth(obj):
    for poly in obj.data.polygons:
        poly.use_smooth = True


def lathe(name, profile, segments=48, mat=None):
    """Surface of revolution from [(radius, y), ...] bottom -> top.
    Side faces smooth-shaded; end caps flat-shaded."""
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
    # Caps: fan to a center vertex (only if the profile radius > 0).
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
    # Flat caps: first/last fans are the last faces added.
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


def cylinder(name, radius, depth, pos, mat, vertices=32, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=pos,
        rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    shade_smooth(obj)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def sphere(name, radius, pos, mat, segments=32, rings=16, scale=(1.0, 1.0, 1.0)):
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


def build():
    clear_scene()
    rust = make_material("rust", RUST, metallic=0.25, roughness=0.85)
    brass = make_material("brass", BRASS, metallic=0.8, roughness=0.35)
    brass_dark = make_material("brass_dark", BRASS_DARK, metallic=0.6, roughness=0.5)

    # --- Body: lathed profile, rounded shoulder and belly, y 0.18..1.08.
    # Profile is sampled with extra points at the transitions so the
    # silhouette reads as cast metal, not a straight pipe.
    profile = [
        (0.40, 0.00), (0.52, 0.02), (0.55, 0.08), (0.55, 0.45),
        (0.52, 0.60), (0.47, 0.72), (0.42, 0.80), (0.40, 0.85),
        (0.38, 0.88), (0.30, 0.90),
    ]
    body = lathe("body", profile, segments=48, mat=rust)
    body.location = B(0.0, 0.18, 0.0)

    # --- Rivet bands (torus rings, smooth) at the procedural band heights.
    torus("band_low", 0.56, 0.035, B(0.0, 0.32, 0.0), brass_dark)
    torus("band_high", 0.51, 0.035, B(0.0, 0.88, 0.0), brass_dark)

    # --- Rivets: small domed spheres around the lower band.
    for i in range(4):
        a = 2.0 * math.pi * i / 4.0
        sphere("rivet", 0.05,
               B(math.cos(a) * 0.56, 0.32, math.sin(a) * 0.56), brass,
               segments=24, rings=12)

    # --- Side gear on the +X flank: hub + 6 bevelled teeth + pin.
    gear = bpy.data.objects.new("gear", None)
    bpy.context.collection.objects.link(gear)
    gear.location = B(0.52, 0.60, 0.10)
    gear.rotation_euler = (0.0, math.pi / 2.0, 0.0)
    hub = cylinder("gear_hub", 0.26, 0.08, (0.0, 0.0, 0.0), brass, vertices=32)
    hub.parent = gear
    for i in range(6):
        a = 2.0 * math.pi * i / 6.0
        tooth = box_beveled(
            "gear_tooth", (0.075, 0.07, 0.055),
            (math.cos(a) * 0.27, math.sin(a) * 0.27, 0.0), brass, bevel=0.015)
        tooth.rotation_euler = (0.0, 0.0, -a)
        tooth.parent = gear
    pin = cylinder("gear_pin", 0.08, 0.13, (0.0, 0.0, 0.0), brass, vertices=16)
    pin.parent = gear

    # --- Spring coil: true helix tube (curve bevel), 4 turns.
    turns, radius, y0, y1, tube = 4, 0.32, 1.02, 1.38, 0.05
    pts = []
    steps = turns * 16
    for i in range(steps + 1):
        t = i / steps
        a = 2.0 * math.pi * turns * t
        pts.append(B(radius * math.cos(a), y0 + (y1 - y0) * t,
                     radius * math.sin(a)))
    curve = bpy.data.curves.new("coil_curve", "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = tube
    curve.bevel_resolution = 3
    curve.resolution_u = 4
    spline = curve.splines.new("POLY")
    spline.points.add(len(pts) - 1)
    for p, co in zip(spline.points, pts):
        p.co = (*co, 1.0)
    coil_obj = bpy.data.objects.new("coil", curve)
    bpy.context.collection.objects.link(coil_obj)
    coil_obj.data.materials.append(brass)
    # Convert the curve to a real mesh so the OBJ export is geometry.
    bpy.ops.object.select_all(action="DESELECT")
    coil_obj.select_set(True)
    bpy.context.view_layer.objects.active = coil_obj
    bpy.ops.object.convert(target="MESH")
    converted = bpy.context.active_object
    if converted is not None and converted.type == "MESH":
        shade_smooth(converted)

    # --- Small brass cap where the coil meets the head disc.
    cylinder("coil_cap", 0.34, 0.05, B(0.0, 1.40, 0.0), brass_dark, vertices=32)

    os.makedirs(OUT_DIR, exist_ok=True)
    bpy.ops.wm.obj_export(
        filepath=OUT_OBJ,
        export_materials=True,
        export_smooth_groups=True,
        apply_modifiers=True,
        forward_axis="NEGATIVE_Z",
        up_axis="Y",
    )
    print("HERO_1A_OK", OUT_OBJ)


if __name__ == "__main__":
    build()
