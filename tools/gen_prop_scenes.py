#!/usr/bin/env python3
"""Generate the Stage 1 prop-box scenes (scenes/props/*.tscn).

Each Kenney GLB prop becomes a small .tscn with a root Node3D and one
instanced model child, pre-scaled to match the current Stage 1 look
(measured with tools/probe_kenney_aabb.gd; target heights from the
existing procedural dressing in battle.gd). The torch and the campfire
flame are procedural primitives (no GLB exists for them in the pack).

Run: python3 tools/gen_prop_scenes.py
Output: scenes/props/prop_*.tscn (text, safe for the snapshot push;
the GLB binaries themselves are ZIP-ONLY, like audio/art).
"""
import os

OUT = os.path.expanduser("~/workspace/clockwork-and-spirits-3d/scenes/props")
GLB_DIR = "res://assets/props/kenney-nature-kit"

# name, glb file, scale, z-offset of the instance node (0 unless noted)
PROPS = [
    ("prop_tree_oak", "tree_oak.glb", 2.8, 0.0),
    ("prop_tree_default", "tree_default.glb", 2.0, 0.0),
    ("prop_tree_pine", "tree_pineRoundA.glb", 3.3, 0.0),
    ("prop_tree_small", "tree_small.glb", 1.8, 0.0),
    ("prop_rock_large", "rock_largeA.glb", 1.8, 0.0),
    ("prop_rock_small", "rock_smallA.glb", 1.7, 0.0),
    ("prop_pebble", "stone_smallFlatA.glb", 1.0, 0.0),
    ("prop_flower_red", "flower_redA.glb", 1.0, 0.0),
    ("prop_flower_yellow", "flower_yellowA.glb", 1.2, 0.0),
    ("prop_grass_tuft", "grass_large.glb", 2.0, 0.0),
    ("prop_mushroom", "mushroom_red.glb", 2.0, 0.0),
    ("prop_mushroom_group", "mushroom_redGroup.glb", 1.8, 0.0),
    ("prop_bush", "plant_bush.glb", 2.5, 0.0),
    # fence_simple's geometry sits ~0.47 behind its origin (Kenney
    # tiles fences on the grid edge); recenter it on the node origin.
    ("prop_fence", "fence_simple.glb", 2.0, 0.94),
    ("prop_sign", "sign.glb", 2.2, 0.0),
    ("prop_stump", "stump_round.glb", 2.0, 0.0),
    ("prop_log", "log.glb", 1.7, 0.0),
]

HEADER = "[gd_scene load_steps=2 format=3]\n\n"


def fmt(v: float) -> str:
    s = ("%.2f" % v).rstrip("0").rstrip(".")
    return s if s not in ("", "-0") else "0"


def transform(scale: float, z: float = 0.0) -> str:
    s = fmt(scale)
    return "Transform3D(%s, 0, 0, 0, %s, 0, 0, 0, %s, 0, 0, %s)" % (s, s, s, fmt(z))


def glb_scene(name: str, glb: str, scale: float, zoff: float) -> str:
    root = name.replace("prop_", "Prop").replace("_", " ")
    root = "".join(w.capitalize() for w in name.split("_"))
    lines = [HEADER]
    lines.append('[ext_resource type="PackedScene" path="%s/%s" id="1"]\n' % (GLB_DIR, glb))
    lines.append('\n[node name="%s" type="Node3D"]\n' % root)
    # NOTE: an instanced node must NOT carry type="..." — with a type
    # present Godot creates a plain node and drops the instance.
    lines.append('\n[node name="Model" parent="." instance=ExtResource("1")]\n')
    lines.append("transform = %s\n" % transform(scale, zoff))
    return "".join(lines)


def torch_scene() -> str:
    # Matches the existing code torches in battle.gd (_build_meadow_props):
    # post 1.3 tall, flame at y 1.45, pale core at y 1.42.
    return """[gd_scene load_steps=7 format=3]

[sub_resource type="CylinderMesh" id="CylinderMesh_post"]
top_radius = 0.07
bottom_radius = 0.09
height = 1.3
radial_segments = 8

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_trunk"]
albedo_color = Color(0.42, 0.29, 0.16, 1)
roughness = 0.9

[sub_resource type="SphereMesh" id="SphereMesh_flame"]
radius = 0.22
height = 0.55

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_flame"]
albedo_color = Color(1, 0.45, 0.1, 1)
roughness = 0.4

[sub_resource type="SphereMesh" id="SphereMesh_core"]
radius = 0.11
height = 0.28

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_core"]
albedo_color = Color(1, 0.85, 0.4, 1)
roughness = 0.4

[node name="PropTorch" type="Node3D"]

[node name="Post" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.65, 0)
mesh = SubResource("CylinderMesh_post")
material_override = SubResource("StandardMaterial3D_trunk")

[node name="Flame" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1.3, 0, 0, 0, 1, 0, 1.45, 0)
mesh = SubResource("SphereMesh_flame")
material_override = SubResource("StandardMaterial3D_flame")

[node name="FlameCore" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1.3, 0, 0, 0, 1, 0, 1.42, 0)
mesh = SubResource("SphereMesh_core")
material_override = SubResource("StandardMaterial3D_core")
"""


def campfire_scene() -> str:
    # Kenney campfire_logs (the log teepee) + a procedural flame on top.
    return """[gd_scene load_steps=4 format=3]

[ext_resource type="PackedScene" path="res://assets/props/kenney-nature-kit/campfire_logs.glb" id="1"]

[sub_resource type="SphereMesh" id="SphereMesh_flame"]
radius = 0.16
height = 0.4

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_flame"]
albedo_color = Color(1, 0.45, 0.1, 1)
roughness = 0.4

[node name="PropCampfire" type="Node3D"]

[node name="Model" parent="." instance=ExtResource("1")]
transform = Transform3D(1.8, 0, 0, 0, 1.8, 0, 0, 0, 1.8, 0, 0, 0)

[node name="Flame" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1.3, 0, 0, 0, 1, 0, 0.22, 0)
mesh = SubResource("SphereMesh_flame")
material_override = SubResource("StandardMaterial3D_flame")
"""


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    for name, glb, scale, zoff in PROPS:
        path = os.path.join(OUT, name + ".tscn")
        with open(path, "w", encoding="utf-8") as f:
            f.write(glb_scene(name, glb, scale, zoff))
        print("wrote", path)
    with open(os.path.join(OUT, "prop_torch.tscn"), "w", encoding="utf-8") as f:
        f.write(torch_scene())
    print("wrote", os.path.join(OUT, "prop_torch.tscn"))
    with open(os.path.join(OUT, "prop_campfire.tscn"), "w", encoding="utf-8") as f:
        f.write(campfire_scene())
    print("wrote", os.path.join(OUT, "prop_campfire.tscn"))


if __name__ == "__main__":
    main()
