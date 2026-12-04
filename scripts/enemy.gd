class_name Enemy
extends Node3D
## Enemy built from a real Blender hero model per archetype (M5,
## tools/build_enemies.py -> models/enemy_<archetype>.obj), with the
## procedural primitive builders as fallback when a file is missing.
## Walks the real 3D path (waypoints from stages.json) — it physically
## cannot drift off the path. Walk bob + squash animation, HP bar,
## dodge / resists / armor / shield / burn / slow / stun / regen.
## Per-stage variants reuse the archetype model: archetype color,
## boss scale (1.6x + crown + danger ring) and a deterministic
## per-enemy-id size jitter — no per-stage unique models.
## Flying enemies (any archetype with flying=true) get two
## enemy_wing.obj wings that flap in _process.

signal died(enemy: Enemy)
## Floating combat text (2026-11-30 HUD rework): emitted from
## take_damage() for EVERY hit outcome — damage, crit, dodge, shield
## absorb — so the battle can float the number/text above the mob.
## amount = HP damage after shield (0 on dodge / full absorb);
## absorbed = damage eaten by the shield pool (0 when no shield).
signal damage_dealt(enemy: Enemy, amount: float, was_crit: bool, was_dodged: bool, absorbed: float)

const TILE: float = 2.0
# Korean boss-name label font (see tower.gd: Label3D null font = tofu).
const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")

var def: Dictionary = {}
var max_hp: float = 10.0
var hp: float = 10.0
var shield_pool: float = 0.0
var base_speed: float = 1.0 # cells per second
var distance: float = 0.0 # distance travelled along the path, in world units
## Lucky Defense flood (2026-12-02): lateral lane offset from the
## path centerline, so a burst does not march single-file — mobs
## pour in across the ribbon's width (pilot: max |1.2| on the wide
## 1.35 half-width ribbon; other stages max |0.85|). At the choke
## the lanes converge (choke_taper, default 0.25) so the flood
## bunches there.
var lane_offset: float = 0.0
var choke_from_frac: float = 0.55 # fraction of path_total: choke starts
var choke_to_frac: float = 0.70 # fraction of path_total: choke ends
var choke_taper: float = 0.25 # lane-offset multiplier inside the choke
var lane_max: float = 1.2 # hard cap on |lateral offset| past the flare (flood 1.2, classic 0.85; set at spawn in battle.gd)
var flare_to_frac: float = 0.0 # 0 = no flare; stage-2: lanes widen to flare_lane_max at the mouth, tapering to lane_max here
var flare_lane_max: float = 1.2 # lateral max at the mouth when the flare is on
## Individual fluid motion (2026-12-03, Ch.69, user: no more
## clumps at bends — each slime finds its own way instead of
## marching single-file): per-mob lateral drift (a distance-based
## sine weave), per-mob speed jitter, and a lateral separation
## push written by Battle's spatial hash. All three fold into the
## SAME hard lateral clamp as the lane, so a mob can never leave
## the road however it weaves.
var speed_jitter: float = 1.0 # per-mob speed multiplier, 0.9-1.1 (boss: 1.0)
var drift_amp: float = 0.0 # lateral weave amplitude, world units (boss: 0)
var drift_freq: float = 0.2 # weave cycles per world unit of travel
var drift_phase: float = 0.0 # per-mob weave phase (radians)
var sep_push: Vector2 = Vector2.ZERO # world-XZ separation push from neighbours (Battle writes it)
## Individual cornering (2026-12-03, Ch.78, user: no rigid line —
## each mob corners on its own; line formation may go entirely):
## per-mob corner-cut radius (the shared centerline kink is replaced
## by a quadratic Bezier arc of this radius at each bend), per-mob
## heading lag (the facing turns toward the path at its own rate
## instead of snapping), and a slow lane sway so no mob holds one
## lane for the whole run.
var corner_cut: float = 0.0 # Bezier cut radius at bends, world units (boss: 0)
var turn_rate: float = 5.0 # rad/s the facing turns toward the path (boss: snap)
var heading: float = 0.0 # current facing (rotation.y), lags the path dir
var lane_sway_amp: float = 0.0 # slow lane-sway amplitude, world units
var lane_sway_freq: float = 0.04 # sway cycles per world unit of travel
var lane_sway_phase: float = 0.0
var _bends: Array = [] # per-bend {dist, point, in_dir, out_dir} for corner smoothing
var _death_tip_sign: float = 1.0 # corpse tip-over direction (+/-1)
var _death_tip_axis: int = 0 # 0 = pitch (rotation.x), 1 = roll (rotation.z)
var path_points: Array = [] # Array[Vector3]
var path_lengths: Array = [] # cumulative distances per waypoint
var path_total: float = 0.0
var alive: bool = true
var reached_core: bool = false

var _burn_time: float = 0.0 # summary: longest remaining burn stack time
var _burn_dps: float = 0.0 # summary: total burn DPS across stacks
var _burn_stacks: Array = [] # Array[Dictionary] {dps, time} — Phase 2 burn stacks (결-36)
var _slow_time: float = 0.0
var _slow_pct: float = 0.5 # current slow strength (fraction); per-tower slowPct overrides (Phase 2)
var _stun_time: float = 0.0
var _defense_down_time: float = 0.0
var _defense_down_pct: float = 0.25 # current taken-damage bonus (fraction); per-tower defenseDownPct overrides (Phase 2)
var _curse_time: float = 0.0
var _curse_pct: float = 0.0 # taken-damage-up fraction (Phase 2 curse)
var speed_scale: float = 1.0 # per-wave speed scale (Flutter: 1 + (wave-1)*0.045)
var burn_dps: float = 3.0 # balance burnDps (tower attacks)
var burn_seconds: float = 3.0 # balance burnSeconds
var slow_seconds: float = 2.0 # balance slowSeconds
var stun_seconds: float = 1.0 # balance stunSeconds
var _regen_accum: float = 0.0 # reserved for heal-aura ticks (M2)
var _bob_phase: float = 0.0
var _flash_time: float = 0.0
# Death animation + corpse (2026-12-03, user): the mob stays visible
# as a simplified corpse — falls flat in ~0.3s, holds, sinks below
# the ground in the last 0.2s, frees at ~1.0s (see _process / _die).
const CORPSE_MAX: int = 40 # max simultaneous corpses (flood safety valve)
static var _corpse_count: int = 0 # corpses currently on the floor
var _dying: bool = false # death animation running (corpse on the floor)
var _death_t: float = 0.0 # seconds since death (corpse frees at ~3.0s)
var _corpse_counted: bool = false # this corpse holds one budget slot
var _jolt: Vector3 = Vector3.ZERO # visual-only hit knockback (no gameplay effect)
var _jolt_time: float = 0.0
var _body: MeshInstance3D = null
var _body_mat: StandardMaterial3D = null
var _hero_body: bool = false # true when _body is a Blender hero model
var _body_base_scale: Vector3 = Vector3.ONE # per-archetype rest shape; squash multiplies it
var _wing_l: MeshInstance3D = null
var _wing_r: MeshInstance3D = null
var _wing_mirrored: bool = false # true when wings are the Blender model (left one is mirrored with rotation.y = PI, so its flap sign differs)
var _hp_fg: Sprite3D = null
var _hp_mat: ShaderMaterial = null
var _hp_bar_wanted: bool = true # last set_hp_bar_visible request (default ON, like the toggle)

static var _white_tex: Texture2D = null
static var _hp_shader_res: Shader = null
static var _flash_mats: Dictionary = {} # damage_type -> shared flash material


## Shared hit-flash materials, one per damage type (2026-12-04,
## Ch.83, user: hit flash in the damage element's color, not white).
## Same saturated element colors as the projectiles (Ch.82): fire
## #FF7A29, frost #6EC6FF, spark #FFD83D, physical #C9CDD6.
## Duration (0.12s) and emission energy (1.4) are unchanged — only
## the color changed, so the flash stays just as readable.
static func _flash_mat(damage_type: String) -> StandardMaterial3D:
	if _flash_mats.has(damage_type):
		return _flash_mats[damage_type]
	var col: Color = DesignTokens.element_color(damage_type)
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 1.4
	_flash_mats[damage_type] = m
	return m


## Hit flash: with a Blender hero body the whole model flashes in the
## damage element's color via a material override (0.12s); with the
## procedural fallback the archetype body material's emission is
## toggled instead (same element color).
func _set_flash(on: bool, damage_type: String = "physical") -> void:
	if _hero_body:
		_body.material_override = _flash_mat(damage_type) if on else null
	elif _body_mat != null:
		_body_mat.emission_enabled = on
		if on:
			_body_mat.emission = DesignTokens.element_color(damage_type)
			_body_mat.emission_energy_multiplier = 1.4


## One-quad HP bar shader: a single Sprite3D draws both the dark
## background and the red fill (split by UV.x < frac), so each enemy's
## HP bar costs 1 draw call instead of 2. A dark border around the
## quad keeps it readable at the isometric camera distance.
static func _hp_shader() -> Shader:
	if _hp_shader_res == null:
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float frac : hint_range(0.0, 1.0) = 1.0;
uniform vec4 col_fg : source_color = vec4(1.0, 0.25, 0.25, 0.95);
uniform vec4 col_bg : source_color = vec4(0.05, 0.05, 0.05, 0.9);
uniform vec4 col_border : source_color = vec4(0.02, 0.02, 0.02, 0.95);
void fragment() {
	if (UV.x < 0.04 || UV.x > 0.96 || UV.y < 0.14 || UV.y > 0.86) {
		ALBEDO = col_border.rgb;
	} else {
		ALBEDO = UV.x < frac ? col_fg.rgb : col_bg.rgb;
	}
}
"""
		_hp_shader_res = sh
	return _hp_shader_res


## 1x1 white texture for the HP bar quad (2026-11-26, ch. 33 fix):
## Sprite3D sizes its quad as texture pixels x pixel_size, so with
## the old 4x4 texture at pixel_size 0.01 the "1.35 wide" bar was
## really 4*0.01*1.35 = 0.054 world units — ~2 screen pixels,
## invisible in every render. With a 1x1 texture at pixel_size 1.0
## the quad is exactly 1x1 world units, and the scale below makes it
## bar_w x bar_h as the comments always claimed.
static func white_texture() -> Texture2D:
	if _white_tex == null:
		var img: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 1, 1, 1))
		_white_tex = ImageTexture.create_from_image(img)
	return _white_tex


func setup(enemy_def: Dictionary, waypoints: Array, hp_scale: float, p_speed_scale: float = 1.0) -> void:
	def = enemy_def
	path_points = waypoints
	max_hp = float(def.get("hp", 10)) * hp_scale
	hp = max_hp
	# Flutter: shield scales with the same HP scale as the boss wave.
	shield_pool = float(def.get("shield", 0)) * hp_scale
	base_speed = float(def.get("moveSpeed", 1.0))
	speed_scale = p_speed_scale
	# Per-mob individuality (2026-12-03, Ch.69): the boss walks
	# alone at exact speed with no weave; every other mob gets its
	# own speed jitter and weave so no two mobs trace the same line.
	# Ch.78: wider speed spread (0.85-1.15) + slow lane sway + its
	# own corner arc and turn rate, so the line formation dissolves
	# entirely — a crowd of individuals, not a single-file column.
	if bool(def.get("isBoss", false)):
		speed_jitter = 1.0
		drift_amp = 0.0
		drift_freq = 0.2
		drift_phase = 0.0
		corner_cut = 0.0
		turn_rate = 99.0 # boss snaps (unchanged facing behaviour)
		lane_sway_amp = 0.0
	else:
		speed_jitter = randf_range(0.85, 1.15)
		drift_amp = randf_range(0.25, 0.55)
		drift_freq = randf_range(0.12, 0.28)
		drift_phase = randf_range(0.0, TAU)
		corner_cut = randf_range(0.3, 1.4)
		turn_rate = randf_range(2.5, 7.0)
		lane_sway_amp = randf_range(0.4, 0.8)
		lane_sway_freq = randf_range(0.03, 0.06)
		lane_sway_phase = randf_range(0.0, TAU)
	sep_push = Vector2.ZERO
	# Cumulative path distances.
	path_lengths.clear()
	var total: float = 0.0
	path_lengths.append(0.0)
	for i in range(1, path_points.size()):
		total += (path_points[i] as Vector3).distance_to(path_points[i - 1] as Vector3)
		path_lengths.append(total)
	path_total = total
	# Facing starts along the first leg (the heading lag then turns
	# it toward the path instead of snapping from 0).
	if path_points.size() >= 2:
		var d0: Vector3 = (path_points[1] as Vector3) - (path_points[0] as Vector3)
		heading = atan2(d0.x, d0.z)
	# Corner-smoothing bends (Ch.78): interior waypoints where the
	# direction changes. Corner-cut is clamped so two bend windows
	# never overlap (0.45 x the gap to the nearest neighbour bend).
	_bends.clear()
	for i in range(1, path_points.size() - 1):
		var a: Vector3 = path_points[i - 1] as Vector3
		var b: Vector3 = path_points[i] as Vector3
		var c: Vector3 = path_points[i + 1] as Vector3
		var in_d: Vector3 = (b - a).normalized()
		var out_d: Vector3 = (c - b).normalized()
		if in_d.dot(out_d) < 0.999:
			_bends.append({"dist": float(path_lengths[i]), "point": b, "in_dir": in_d, "out_dir": out_d})
	if not _bends.is_empty() and corner_cut > 0.0:
		var min_gap: float = 1e9
		var prev: float = 0.0
		for bd in _bends:
			min_gap = minf(min_gap, float(bd["dist"]) - prev)
			prev = float(bd["dist"])
		min_gap = minf(min_gap, path_total - prev)
		corner_cut = minf(corner_cut, 0.45 * min_gap)
	_build_model()
	_build_hp_bar()


func _build_model() -> void:
	# Distinct silhouette per archetype (no more identical blobs):
	# basic = slime with eyes + leaf, fast = rabbit with long ears,
	# tank = boar with snout + tusks + legs, special = mushroom with
	# glow dots (flying ones get flapping wings), boss = bigger +
	# crown + spikes. Guide ch. 12: dark, matte, no metallic gloss.
	var archetype: String = str(def.get("archetype", "basic"))
	var scale_f: float = 1.6 if bool(def.get("isBoss", false)) else 1.0
	var color: Color = DesignTokens.ENEMY_BASIC
	match archetype:
		"fast":
			color = DesignTokens.ENEMY_FAST
		"tank":
			color = DesignTokens.ENEMY_TANK
		"special":
			color = DesignTokens.ENEMY_SPECIAL
		"boss":
			color = DesignTokens.ENEMY_BOSS
	var s: float = scale_f
	var dark := Tower.make_material(Color(0.12, 0.12, 0.10), 0.0, 0.85)

	# The body material must be unique per enemy: the cached shared
	# material would make a hit flash EVERY mob of the same archetype
	# color at once. (Detail parts are vertex-colored after the merge,
	# so this material is effectively body-only.)
	_body_mat = Tower.make_material(color, 0.0, 0.85).duplicate() as StandardMaterial3D
	_body = MeshInstance3D.new()

	# M5: real Blender hero model per archetype
	# (tools/build_enemies.py). When it loads, it replaces the whole
	# procedural build below (details included); flying enemies of
	# ANY archetype get wings. Falls back to the procedural builders
	# when the file is missing.
	var hero_path: String = ""
	match archetype:
		"fast":
			hero_path = "res://models/enemy_fast.obj"
		"tank":
			hero_path = "res://models/enemy_tank.obj"
		"special":
			hero_path = "res://models/enemy_special.obj"
		"boss":
			hero_path = "res://models/enemy_boss.obj"
		_:
			hero_path = "res://models/enemy_basic.obj"
	var hero: Mesh = load(hero_path) as Mesh
	if hero != null:
		_body.mesh = hero
		_body.position = Vector3.ZERO
		# Deterministic per-enemy-id size jitter (±4%): same-archetype
		# mobs from different stages read as variants, not clones.
		var id_hash: int = abs(hash(str(def.get("id", "")))) % 100
		var jitter: float = 1.0 + 0.04 * sin(float(id_hash) * 0.61)
		_body_base_scale = Vector3.ONE * s * jitter
		_body.scale = _body_base_scale
		_hero_body = true
		if bool(def.get("flying", false)):
			_wing_l = _make_wing(s, -1.0)
			_wing_r = _make_wing(s, 1.0)
		# Only bosses cast shadows (1 draw in the shadow pass); small
		# mobs do not — their shadows cost more than they add.
		_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(def.get("isBoss", false)) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_body)
		return

	match archetype:
		"fast":
			# Rabbit: round body + long ears + tail + leg stubs.
			var sphere := SphereMesh.new()
			sphere.radius = 0.5 * s
			sphere.height = 1.0 * s
			_body.mesh = sphere
			_body.position = Vector3(0, 0.55 * s, 0)
			for side in [-1.0, 1.0]:
				# Ears: stretched spheres, not boxes — rounded tips.
				var ear := MeshInstance3D.new()
				var ear_mesh := SphereMesh.new()
				ear_mesh.radius = 0.13 * s
				ear_mesh.height = 0.26 * s
				ear.mesh = ear_mesh
				ear.scale = Vector3(0.9, 2.1, 0.9)
				ear.material_override = _body_mat
				ear.position = Vector3(0.2 * side * s, 1.25 * s, 0)
				ear.rotation_degrees = Vector3(0, 0, -8.0 * side)
				add_child(ear)
				# Legs: short rounded cylinders.
				var leg := MeshInstance3D.new()
				var leg_mesh := CylinderMesh.new()
				leg_mesh.top_radius = 0.09 * s
				leg_mesh.bottom_radius = 0.11 * s
				leg_mesh.height = 0.25 * s
				leg_mesh.radial_segments = 12
				leg.mesh = leg_mesh
				leg.material_override = _body_mat
				leg.position = Vector3(0.25 * side * s, 0.12 * s, 0.15 * s)
				add_child(leg)
			var tail := MeshInstance3D.new()
			var tail_mesh := SphereMesh.new()
			tail_mesh.radius = 0.16 * s
			tail_mesh.height = 0.32 * s
			tail.mesh = tail_mesh
			tail.material_override = Tower.make_material(Color(0.85, 0.82, 0.75), 0.0, 0.9)
			tail.position = Vector3(0, 0.6 * s, -0.5 * s)
			add_child(tail)
		"tank":
			# Boar: heavy rounded body (squashed sphere, not a box) +
			# snout + tusks + legs + back spikes.
			var sphere_t := SphereMesh.new()
			sphere_t.radius = 0.62 * s
			sphere_t.height = 1.24 * s
			_body.mesh = sphere_t
			_body_base_scale = Vector3(0.95, 0.68, 1.15)
			_body.position = Vector3(0, 0.55 * s, 0)
			var snout := MeshInstance3D.new()
			var snout_mesh := CylinderMesh.new()
			snout_mesh.top_radius = 0.19 * s
			snout_mesh.bottom_radius = 0.22 * s
			snout_mesh.height = 0.32 * s
			snout_mesh.radial_segments = 16
			snout.mesh = snout_mesh
			snout.material_override = Tower.make_material(Color(0.25, 0.22, 0.19), 0.0, 0.85)
			snout.rotation_degrees = Vector3(90, 0, 0)
			snout.position = Vector3(0, 0.5 * s, 0.8 * s)
			add_child(snout)
			for side in [-1.0, 1.0]:
				var tusk := MeshInstance3D.new()
				var tusk_mesh := CylinderMesh.new()
				tusk_mesh.top_radius = 0.0
				tusk_mesh.bottom_radius = 0.05 * s
				tusk_mesh.height = 0.3 * s
				tusk_mesh.radial_segments = 8
				tusk.mesh = tusk_mesh
				tusk.material_override = Tower.make_material(Color(0.9, 0.88, 0.8), 0.0, 0.6)
				tusk.rotation_degrees = Vector3(90, 0, -12.0 * side)
				tusk.position = Vector3(0.2 * side * s, 0.38 * s, 0.95 * s)
				add_child(tusk)
				for fz in [-0.45, 0.45]:
					var leg := MeshInstance3D.new()
					var leg_mesh := CylinderMesh.new()
					leg_mesh.top_radius = 0.1 * s
					leg_mesh.bottom_radius = 0.12 * s
					leg_mesh.height = 0.3 * s
					leg_mesh.radial_segments = 12
					leg.mesh = leg_mesh
					leg.material_override = dark
					leg.position = Vector3(0.38 * side * s, 0.15 * s, fz * s)
					add_child(leg)
			for i in range(3):
				var spike := MeshInstance3D.new()
				var spike_mesh := CylinderMesh.new()
				spike_mesh.top_radius = 0.0
				spike_mesh.bottom_radius = 0.09 * s
				spike_mesh.height = 0.3 * s
				spike_mesh.radial_segments = 8
				spike.mesh = spike_mesh
				spike.material_override = dark
				spike.position = Vector3(0, 1.05 * s, (-0.4 + 0.4 * float(i)) * s)
				add_child(spike)
		"special":
			# Mushroom: stem + cap + glow dots; flying ones get wings.
			var cap := MeshInstance3D.new()
			var cap_mesh := SphereMesh.new()
			cap_mesh.radius = 0.55 * s
			cap_mesh.height = 0.7 * s
			cap.mesh = cap_mesh
			cap.material_override = _body_mat
			cap.scale = Vector3(1.0, 0.62, 1.0)
			cap.position = Vector3(0, 0.85 * s, 0)
			add_child(cap)
			var stem_mesh := CylinderMesh.new()
			stem_mesh.top_radius = 0.22 * s
			stem_mesh.bottom_radius = 0.3 * s
			stem_mesh.height = 0.6 * s
			_body.mesh = stem_mesh
			_body.material_override = Tower.make_material(Color(0.45, 0.42, 0.36), 0.0, 0.85)
			_body.position = Vector3(0, 0.3 * s, 0)
			for i in range(3):
				var a: float = TAU * float(i) / 3.0
				var dot := MeshInstance3D.new()
				var dot_mesh := SphereMesh.new()
				dot_mesh.radius = 0.07 * s
				dot_mesh.height = 0.14 * s
				dot.mesh = dot_mesh
				dot.material_override = Tower.make_material(DesignTokens.ETHER, 0.0, 0.4, 1.6)
				dot.position = Vector3(cos(a) * 0.4 * s, 1.05 * s, sin(a) * 0.4 * s)
				add_child(dot)
			if bool(def.get("flying", false)):
				_wing_l = _make_wing(s, -1.0)
				_wing_r = _make_wing(s, 1.0)
		"boss":
			# Boss: big dark sphere + spikes + gold crown + danger ring.
			var sphere := SphereMesh.new()
			sphere.radius = 0.62 * s
			sphere.height = 1.24 * s
			_body.mesh = sphere
			_body.position = Vector3(0, 0.62 * s, 0)
			for i in range(5):
				var a: float = TAU * float(i) / 5.0
				var spike := MeshInstance3D.new()
				var spike_mesh := CylinderMesh.new()
				spike_mesh.top_radius = 0.0
				spike_mesh.bottom_radius = 0.1 * s
				spike_mesh.height = 0.45 * s
				spike_mesh.radial_segments = 8
				spike.mesh = spike_mesh
				spike.material_override = dark
				spike.position = Vector3(cos(a) * 0.5 * s, 1.05 * s, sin(a) * 0.5 * s)
				add_child(spike)
			var crown := MeshInstance3D.new()
			var crown_mesh := CylinderMesh.new()
			crown_mesh.top_radius = 0.45 * s
			crown_mesh.bottom_radius = 0.55 * s
			crown_mesh.height = 0.35 * s
			crown.mesh = crown_mesh
			crown.material_override = Tower.make_material(DesignTokens.TIER_4, 0.8, 0.3, 0.6)
			crown.position = Vector3(0, 1.45 * s, 0)
			add_child(crown)
		_:
			# Basic slime: squashed blob + eyes + leaf sprout.
			var sphere := SphereMesh.new()
			sphere.radius = 0.55 * s
			sphere.height = 0.8 * s
			_body.mesh = sphere
			_body_base_scale = Vector3(1.0, 0.75, 1.0)
			_body.position = Vector3(0, 0.45 * s, 0)
			for side in [-1.0, 1.0]:
				var eye := MeshInstance3D.new()
				var eye_mesh := SphereMesh.new()
				eye_mesh.radius = 0.09 * s
				eye_mesh.height = 0.18 * s
				eye.mesh = eye_mesh
				eye.material_override = Tower.make_material(Color(0.95, 0.95, 0.9), 0.0, 0.4)
				eye.position = Vector3(0.18 * side * s, 0.6 * s, 0.48 * s)
				add_child(eye)
			var leaf := MeshInstance3D.new()
			var leaf_mesh := SphereMesh.new()
			leaf_mesh.radius = 0.16 * s
			leaf_mesh.height = 0.32 * s
			leaf.mesh = leaf_mesh
			leaf.scale = Vector3(1.0, 0.25, 0.6)
			leaf.material_override = Tower.make_material(Color(0.35, 0.65, 0.25), 0.0, 0.85)
			leaf.position = Vector3(0.1 * s, 0.85 * s, 0)
			leaf.rotation_degrees = Vector3(0, 0, 25)
			add_child(leaf)

	if _body.mesh != null:
		# Special keeps its own stem material (cream); others take the
		# archetype color.
		if archetype != "special":
			_body.material_override = _body_mat
		# Only bosses cast shadows (1 draw in the shadow pass); small
		# mobs do not — their shadows cost more than they add.
		_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(def.get("isBoss", false)) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_body)

	# Draw-call optimization: merge the small static detail parts
	# (ears, legs, snout, tusks, spikes, cap, dots, crown, eyes,
	# leaf) into at most two meshes (matte + ether-glow). The body
	# stays separate (squash animation + hit flash) and the wings
	# stay separate (flap animation).
	var _merged: Dictionary = MeshMerge.merge_groups(self, [_body, _wing_l, _wing_r], [], DesignTokens.ETHER)


func _make_wing(s: float, side: float) -> MeshInstance3D:
	# Blender wing model (tools/build_enemies.py): a tapered wing
	# extending +x from the shoulder pivot. The left wing is mirrored
	# with rotation.y = PI (see _wing_mirrored in _process).
	var wing := MeshInstance3D.new()
	var hero_wing: Mesh = load("res://models/enemy_wing.obj") as Mesh
	if hero_wing != null:
		wing.mesh = hero_wing
		# The Blender wing is built at s=1: scale the node (bosses
		# fly at s=1.6, like their bodies).
		wing.scale = Vector3.ONE * s
		_wing_mirrored = true
	else:
		# Rounded wing: flattened sphere, not a flat box.
		var wing_mesh := SphereMesh.new()
		wing_mesh.radius = 0.35 * s
		wing_mesh.height = 0.7 * s
		wing.mesh = wing_mesh
		wing.scale = Vector3(1.0, 0.08, 0.6)
		wing.material_override = Tower.make_material(Color(0.55, 0.5, 0.75, 0.85), 0.0, 0.7)
	wing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wing.position = Vector3(0.55 * side * s, 0.95 * s, 0)
	if side < 0.0 and _wing_mirrored:
		wing.rotation.y = PI
	add_child(wing)
	return wing


func _build_hp_bar() -> void:
	# One quad, one draw call: the shader splits it into dark
	# background + red fill by UV.x (see _hp_shader). Bigger than
	# before (1.35 wide) with a dark border, and the boss bar sits
	# above the crown (model crown top 1.85 x 1.6 = 2.96) instead of
	# inside the body (the old fixed y 1.7 was hidden by the boss).
	var is_boss: bool = bool(def.get("isBoss", false))
	var bar_y: float = 3.15 if is_boss else 1.7
	var bar_w: float = 1.9 if is_boss else 1.35
	var bar_h: float = 0.18 if is_boss else 0.15
	_hp_fg = Sprite3D.new()
	_hp_fg.texture = white_texture()
	_hp_fg.pixel_size = 1.0 # see white_texture(): 1x1 tex -> quad is exactly scale-sized
	_hp_fg.position = Vector3(0, bar_y, 0.01)
	_hp_fg.scale = Vector3(bar_w, bar_h, 1)
	var sm := ShaderMaterial.new()
	sm.shader = _hp_shader()
	_hp_fg.material_override = sm
	_hp_mat = sm
	# Draw-call audit (2026-11-26): a billboard HP bar must never cast
	# a shadow — live measurement showed each bar cost 2 shadow draws
	# (PSSM splits) on top of its 1 base draw, i.e. 40 wasted draws
	# with 20 enemies, plus a phantom dark quad on the ground under
	# every mob. No visual change (the bar floats; its shadow was
	# never a readable feature).
	_hp_fg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_hp_fg)
	# HP-bar toggle (2026-11-26, ch. 33): the settings toggle hides
	# NORMAL mobs' bars only. A boss's own 3D bar is part of the boss
	# presentation (like the separate HUD boss bar in battle.gd) and
	# is NEVER hidden by this toggle, so set_hp_bar_visible ignores
	# bosses entirely. _hp_bar_wanted remembers the last request so
	# the bar state survives a rebuild.
	_hp_fg.visible = _hp_bar_wanted or is_boss
	if bool(def.get("isBoss", false)):
		# Boss danger ring at the base — bosses read first (ch. 3).
		var boss_ring: MeshInstance3D = MeshInstance3D.new()
		var boss_ring_mesh: TorusMesh = TorusMesh.new()
		boss_ring_mesh.inner_radius = 0.85
		boss_ring_mesh.outer_radius = 1.0
		boss_ring.mesh = boss_ring_mesh
		boss_ring.material_override = Tower.make_material(DesignTokens.DANGER, 0.0, 0.5, 0.8)
		boss_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		boss_ring.rotation_degrees = Vector3(90, 0, 0)
		boss_ring.scale = Vector3(1.0, 1.0, 0.5)
		boss_ring.position = Vector3(0, 0.06, 0)
		add_child(boss_ring)


## HP-bar toggle (2026-11-26, ch. 33): show/hide this enemy's small
## 3D HP bar. NORMAL mobs only — a boss's bar is never hidden (its
## boss presentation, like the separate HUD boss bar, stays). Called
## by Battle when the toggle flips (live enemies) and at spawn time.
func set_hp_bar_visible(v: bool) -> void:
	_hp_bar_wanted = v
	if bool(def.get("isBoss", false)):
		return
	if _hp_fg != null:
		_hp_fg.visible = v


func speed_now() -> float:
	# Flutter WaveService.scaledSpeed + CombatService.slowFactorAfterResist:
	# slow resist moves the slow factor toward 1.0 (never to 0 speed).
	# Ch.69: per-mob speed jitter multiplies on top (0.9-1.1), so a
	# burst spreads out along the path instead of marching in lockstep.
	var s: float = base_speed * TILE * speed_scale * speed_jitter
	# Ch.69: longitudinal separation — a mob pushed back by the crowd
	# slows, one pushed forward speeds up, so a follower cannot ride
	# on the leader's tail forever. Lateral-only separation could not
	# split two mobs in the same lane one behind the other. Bounded
	# to ±30% so the flood pace stays readable. Bosses never get a
	# push (Battle skips them), so boss speed is untouched.
	if sep_push.length_squared() > 0.0001 and path_total > 0.0:
		var ahead: Vector3 = _smooth_pos_at(minf(distance + 0.6, path_total))
		var behind: Vector3 = _smooth_pos_at(maxf(distance - 0.6, 0.0))
		var d: Vector3 = ahead - behind
		if d.length() > 0.01:
			var dn: Vector3 = d.normalized()
			var sep_long: float = sep_push.dot(Vector2(dn.x, dn.z))
			s *= clampf(1.0 + sep_long * 0.6, 0.7, 1.3)
	if _slow_time > 0.0:
		s *= 1.0 - _slow_pct * (1.0 - float(def.get("slowResist", 0.0)))
	if _stun_time > 0.0:
		s = 0.0
	return s


## Direct damage: shield first, then HP. No dodge, no defense math —
## used for zone DoT ticks (Flutter applies shield only). The zone's
## damage type is passed so the hit flash shows the element color
## (2026-12-04, Ch.83) — zones are fire, frost and physical (H-5).
func take_direct_damage(amount: float, damage_type: String = "fire") -> void:
	if not alive or amount <= 0.0:
		return
	var dmg: float = amount
	if shield_pool > 0.0:
		var absorbed: float = minf(shield_pool, dmg)
		shield_pool -= absorbed
		dmg -= absorbed
	hp -= dmg
	_flash_time = 0.12
	_set_flash(true, damage_type)
	if hp <= 0.0:
		_die()


func heal(amount: float) -> void:
	# Heal-aura tick (healer enemies); capped at max HP like regen.
	if alive and amount > 0.0:
		hp = minf(max_hp, hp + amount)


## Phase 2 burn stacks (결-36, plan §3-2 rule 11b): under the cap a new
## stack is added; at the cap the shortest-lived stack is refreshed
## (duration + strength overwritten by the latest application, per
## rule 11a). max_stacks 1 = single stack, refresh on re-apply.
func apply_burn(dps: float, seconds: float, max_stacks: int = 1) -> void:
	if max_stacks <= 1:
		_burn_stacks = [{"dps": dps, "time": seconds}]
	else:
		if _burn_stacks.size() < max_stacks:
			_burn_stacks.append({"dps": dps, "time": seconds})
		else:
			var shortest: int = 0
			for i in range(_burn_stacks.size()):
				if float(_burn_stacks[i]["time"]) < float(_burn_stacks[shortest]["time"]):
					shortest = i
			_burn_stacks[shortest] = {"dps": dps, "time": seconds}
	_sync_burn_summary()


func _sync_burn_summary() -> void:
	_burn_dps = 0.0
	_burn_time = 0.0
	for st in _burn_stacks:
		_burn_dps += float(st["dps"])
		_burn_time = maxf(_burn_time, float(st["time"]))


func apply_slow(seconds: float, pct: float = 0.5) -> void:
	# controlResist reduces DURATION (결-34); slowResist reduces
	# STRENGTH in speed_now — the two are separate by design.
	_slow_time = seconds * (1.0 - float(def.get("controlResist", 0.0)))
	_slow_pct = pct


func apply_stun(seconds: float) -> void:
	_stun_time = seconds * (1.0 - float(def.get("controlResist", 0.0)))


## Phase 2 curse: taken-damage-up debuff (1-H/2-K/H-2/H-5/5-B/6-D).
func apply_curse(pct: float, seconds: float) -> void:
	_curse_pct = pct
	_curse_time = seconds


func _process(delta: float) -> void:
	# Death animation (corpse): fall flat in ~0.3s, hold, sink in
	# the last 0.2s, free at ~1.0s. Runs while not alive — the
	# normal branch below returns early for dead mobs.
	if _dying:
		_death_t += delta
		var k: float = clampf(_death_t / 0.3, 0.0, 1.0)
		if _body != null:
			_body.scale = Vector3(_body_base_scale.x * (1.0 + 0.25 * k), _body_base_scale.y * (1.0 - 0.75 * k), _body_base_scale.z * (1.0 + 0.25 * k))
		# Tip over (2026-12-03, Ch.78, user: the death motion was
		# weak): the corpse falls to one side — random axis and
		# direction per mob — instead of every corpse squashing
		# identically flat. The node origin is at the feet, so the
		# rotation tips the body around its base.
		var tilt: float = 1.25 * k
		if _death_tip_axis == 0:
			rotation.x = _death_tip_sign * tilt
		else:
			rotation.z = _death_tip_sign * tilt
		# Drop flying corpses to the ground, hold the corpse on the
		# floor for ~2.5s, then sink below it in the last 0.5s.
		# Total ~3.0s (was ~1.0s). CORPSE_MAX still caps pile-ups.
		if _death_t < 2.5:
			global_position.y = move_toward(global_position.y, 0.0, delta * 4.0)
		else:
			global_position.y = -((_death_t - 2.5) / 0.5) * 0.6
		if _death_t >= 3.0:
			queue_free()
		return
	if not alive:
		return
	# Status timers.
	if not _burn_stacks.is_empty():
		var total_dps: float = 0.0
		for i in range(_burn_stacks.size() - 1, -1, -1):
			var st: Dictionary = _burn_stacks[i]
			st["time"] = float(st["time"]) - delta
			if float(st["time"]) <= 0.0:
				_burn_stacks.remove_at(i)
			else:
				total_dps += float(st["dps"])
		if total_dps > 0.0:
			hp -= total_dps * delta
			if hp <= 0.0:
				_die()
				return
		_sync_burn_summary()
	if _slow_time > 0.0:
		_slow_time -= delta
	if _stun_time > 0.0:
		_stun_time -= delta
	if _curse_time > 0.0:
		_curse_time -= delta
	if _defense_down_time > 0.0:
		_defense_down_time -= delta
	var regen: float = float(def.get("regenPerSec", 0.0))
	if regen > 0.0:
		hp = minf(max_hp, hp + regen * max_hp * delta)
	# Move along the path.
	distance += speed_now() * delta
	if distance >= path_total:
		distance = path_total
		reached_core = true
		alive = false
		return
	# Ch.78: the base position is the per-mob SMOOTHED centerline
	# (_smooth_pos_at), not the shared kinked polyline — each mob
	# cuts every bend on its own Bezier arc, so the line formation
	# dissolves at corners instead of pivoting as one rigid ribbon.
	var pos: Vector3 = _smooth_pos_at(distance)
	# Travel direction: a SYMMETRIC chord (0.6 behind -> 0.6
	# ahead) on the smoothed path, not a 0.5 look-ahead. The old
	# look-ahead rotated the lane perpendicular 0.5 units BEFORE a
	# 90-degree bend, shoving the mob diagonally across the
	# inner-corner cell — through the wall / onto the pad beside
	# the bend. The chord centers the rotation ON the bend, so the
	# offset swings around the corner point and the mob stays
	# inside the mitered ribbon, like the road mesh itself.
	var ahead: Vector3 = _smooth_pos_at(minf(distance + 0.6, path_total))
	var behind: Vector3 = _smooth_pos_at(maxf(distance - 0.6, 0.0))
	var dir: Vector3 = ahead - behind
	# Corner-cut deviation from the raw centerline at this distance
	# (0 away from bends). It eats into the lateral budget below so
	# the cut + the lateral offset together can never exceed the
	# road half-width — the hard containment rule is unchanged.
	var cut_dev: float = _cut_dev_at(distance)
	# Flood lanes: offset perpendicular to the direction of travel.
	# The offset tapers to choke_taper inside the choke window
	# (smooth 0.05-fraction ramps at both ends) so the burst
	# visibly bunches at the bottleneck instead of staying spread.
	# HARD LATERAL CLAMP (2026-12-03, user: mobs must NEVER leave
	# the road): after the choke taper, |lane| is clamped to the
	# road half-width at this point — flare_lane_max at the
	# (stage-2) mouth tapering to lane_max — so a mob center can
	# never sit outside the ribbon, however wide its assigned
	# lane is. The hit jolt folds into the same clamp instead of
	# being added after it, so a hit can never shove a mob off
	# the road either.
	var lane: float = lane_offset
	var frac: float = clampf(distance / path_total, 0.0, 1.0) if path_total > 0.0 else 0.0
	if path_total > 0.0 and lane_offset != 0.0:
		var edge: float = 0.05
		var inside: float = clampf((frac - choke_from_frac) / edge, 0.0, 1.0) * clampf((choke_to_frac - frac) / edge, 0.0, 1.0)
		lane = lerpf(lane_offset, lane_offset * choke_taper, inside)
	var eff_max: float = lane_max
	if flare_to_frac > 0.0 and path_total > 0.0:
		eff_max = lerpf(flare_lane_max, lane_max, smoothstep(0.0, flare_to_frac, frac))
	lane = clampf(lane, -eff_max, eff_max)
	var perp: Vector3 = Vector3.ZERO
	if dir.length() > 0.01:
		perp = Vector3(-dir.z, 0.0, dir.x).normalized()
	# Hit jolt: a brief sideways shove that decays to zero. Visual
	# only — `distance` (path progress) is never touched.
	var jolt_lat: float = 0.0
	if _jolt_time > 0.0:
		_jolt_time -= delta
		jolt_lat = _jolt.dot(perp) * clampf(_jolt_time / 0.12, 0.0, 1.0) if perp != Vector3.ZERO else 0.0
	# Individual fluid motion (2026-12-03, Ch.69): the drift weaves
	# each mob side-to-side — distance-based, so it is frame-rate
	# independent and survives slows/stuns — and sep_push shoves it
	# laterally away from close neighbours. Both fold into the SAME
	# hard lateral clamp as the lane and the hit jolt, so a mob can
	# never leave the road however it weaves. Ch.78 adds a slow lane
	# sway (long wavelength, per-mob phase) so no mob holds one lane
	# for the whole run — the line formation dissolves entirely and
	# each mob wanders the road on its own.
	var drift: float = drift_amp * sin(distance * drift_freq + drift_phase)
	var sway: float = lane_sway_amp * sin(distance * lane_sway_freq + lane_sway_phase)
	var sep_lat: float = sep_push.dot(Vector2(perp.x, perp.z)) if perp != Vector3.ZERO else 0.0
	if perp != Vector3.ZERO:
		var lat_max: float = maxf(0.0, eff_max - cut_dev)
		pos += perp * clampf(lane + drift + sway + sep_lat + jolt_lat, -lat_max, lat_max)
	# Walking bob + squash (ground mobs); flying mobs hover.
	var hover: float = 1.1 if bool(def.get("flying", false)) else 0.0
	_bob_phase += delta * (6.0 + base_speed * 3.0)
	var bob: float = absf(sin(_bob_phase)) * 0.12
	global_position = Vector3(pos.x, hover + bob, pos.z)
	# Ch.78: the facing LAGS the path instead of snapping to it —
	# each mob turns toward the chord direction at its own turn
	# rate, so no two mobs rotate through a corner in lockstep.
	# (The boss snaps: turn_rate 99 makes the lerp factor 1.)
	if dir.length() > 0.01:
		var target_heading: float = atan2(dir.x, dir.z)
		heading = lerp_angle(heading, target_heading, minf(1.0, turn_rate * delta))
		rotation.y = heading
	if _body != null:
		var squash: float = 1.0 + 0.08 * sin(_bob_phase * 2.0)
		_body.scale = Vector3(_body_base_scale.x, _body_base_scale.y * squash, _body_base_scale.z)
	# Flying mobs flap their wings. With the Blender wing the left
	# one is mirrored (rotation.y = PI), so both wings take the same
	# flap sign; the symmetric procedural wings take opposite signs.
	if _wing_l != null and _wing_r != null:
		var flap: float = 0.35 + 0.45 * sin(_bob_phase * 1.5)
		_wing_l.rotation.z = flap
		_wing_r.rotation.z = flap if _wing_mirrored else -flap
	if _flash_time > 0.0:
		_flash_time -= delta
		if _flash_time <= 0.0:
			_set_flash(false)
	# HP bar (shader split: dark background + danger-red fill).
	if _hp_mat != null:
		_hp_mat.set_shader_parameter("frac", clampf(hp / max_hp, 0.0, 1.0))


func _pos_at(dist: float) -> Vector3:
	if path_points.is_empty():
		return Vector3.ZERO
	if dist <= 0.0:
		return path_points[0] as Vector3
	for i in range(1, path_points.size()):
		if dist <= path_lengths[i]:
			var a: Vector3 = path_points[i - 1] as Vector3
			var b: Vector3 = path_points[i] as Vector3
			var seg: float = path_lengths[i] - path_lengths[i - 1]
			if seg <= 0.0:
				return b
			var t: float = (dist - path_lengths[i - 1]) / seg
			return a.lerp(b, t)
	return path_points[path_points.size() - 1] as Vector3


## Per-mob smoothed centerline (2026-12-03, Ch.78, user: each mob
## corners on its own — no rigid line, no connected ribbon).
## Each bend is replaced by a quadratic Bezier arc of radius
## corner_cut (control point = the bend itself), so no two mobs
## trace the same kink: different cut radii give different apexes
## and different turn timing. The arc meets the raw polyline exactly
## at both window ends and is tangent-continuous there, so the path
## is C1-smooth. _pos_at stays the RAW centerline — it is the ground
## truth for containment checks (probes measure lateral from it).
func _smooth_pos_at(dist: float) -> Vector3:
	var base: Vector3 = _pos_at(dist)
	if corner_cut <= 0.01 or _bends.is_empty():
		return base
	for b in _bends:
		var bd: float = float(b["dist"])
		if dist < bd - corner_cut or dist > bd + corner_cut:
			continue
		var bp: Vector3 = b["point"] as Vector3
		var p0: Vector3 = bp - (b["in_dir"] as Vector3) * corner_cut
		var p2: Vector3 = bp + (b["out_dir"] as Vector3) * corner_cut
		var t: float = (dist - (bd - corner_cut)) / (2.0 * corner_cut)
		var u: float = 1.0 - t
		return u * u * p0 + 2.0 * u * t * bp + t * t * p2
	return base


## Deviation of the smoothed centerline from the raw polyline at this
## distance (0 away from bends). Exact: |B(t) - raw| = cut * |out-in|
## * min(t, 1-t)^2, peaking at 0.25*cut*|out-in| at the apex. The
## lateral budget in _process is reduced by this amount, so the cut
## + the lateral offset together never exceed the road half-width.
func _cut_dev_at(dist: float) -> float:
	if corner_cut <= 0.01 or _bends.is_empty():
		return 0.0
	for b in _bends:
		var bd: float = float(b["dist"])
		if dist < bd - corner_cut or dist > bd + corner_cut:
			continue
		var t: float = (dist - (bd - corner_cut)) / (2.0 * corner_cut)
		var side: float = ((b["out_dir"] as Vector3) - (b["in_dir"] as Vector3)).length()
		var m: float = minf(t, 1.0 - t)
		return corner_cut * side * m * m
	return 0.0


## Damage pipeline: dodge -> resist/armor -> shield -> hp. Returns damage dealt.
## Matches Flutter CombatService.damageAfterDefense exactly: flat
## reduction first (armor for physical, magicResist otherwise, min 1),
## then the fractional element resist (physical/fire/frost; spark has
## none). Ground DoT zones and already-applied DoTs pass
## allow_dodge=false (GDD: they cannot be dodged).
func take_damage(amount: float, damage_type: String, attacker_def: Dictionary = {}, allow_dodge: bool = true) -> float:
	if not alive:
		return 0.0
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	if allow_dodge and rng.randf() < float(def.get("dodgeChance", 0.0)):
		damage_dealt.emit(self, 0.0, false, true, 0.0)
		return 0.0 # dodged — no damage and no status effect
	var dmg: float = amount
	var reduction: float = float(def.get("armor", 0)) if damage_type == "physical" else float(def.get("magicResist", 0))
	dmg -= reduction
	if dmg < 1.0:
		dmg = 1.0
	var frac: float = 0.0
	match damage_type:
		"physical":
			frac = float(def.get("physicalResist", 0.0))
		"fire":
			frac = float(def.get("fireResist", 0.0))
		"frost":
			frac = float(def.get("frostResist", 0.0))
	dmg *= 1.0 - clampf(frac, 0.0, 0.9)
	if dmg < 1.0:
		dmg = 1.0
	if _defense_down_time > 0.0:
		dmg *= 1.0 + _defense_down_pct
	if _curse_time > 0.0:
		dmg *= 1.0 + _curse_pct
	# Crit.
	var was_crit: bool = false
	var crit_chance: float = float(attacker_def.get("critChance", 0.0))
	if crit_chance > 0.0 and rng.randf() < crit_chance:
		dmg *= 2.0
		was_crit = true
	# Shield absorbs first.
	var absorbed: float = 0.0
	if shield_pool > 0.0:
		absorbed = minf(shield_pool, dmg)
		shield_pool -= absorbed
		dmg -= absorbed
	hp -= dmg
	damage_dealt.emit(self, dmg, was_crit, false, absorbed)
	_flash_time = 0.12
	_set_flash(true, damage_type)
	# Phase 2 max-HP% damage (4-A): direct HP damage, ignores shield.
	if hp > 0.0:
		var mhp_pct: float = float(attacker_def.get("maxHpPct", 0.0))
		if bool(def.get("isBoss", false)):
			mhp_pct = float(attacker_def.get("bossMaxHpPct", mhp_pct))
		if mhp_pct > 0.0:
			hp -= max_hp * mhp_pct / 100.0
	# Visual-only jolt: a brief sideways shove (perpendicular to the
	# facing direction, random side). Path progress is untouched.
	if hp > 0.0:
		var perp := Vector3(cos(rotation.y), 0.0, -sin(rotation.y))
		var side_sign: float = 1.0 if rng.randf() < 0.5 else -1.0
		_jolt = perp * 0.22 * side_sign
		_jolt_time = 0.12
	# Status effects from the attacker's tower (Phase 2: per-tower
	# values from towers.json override the balance globals; a field's
	# presence alone triggers its effect, so towers whose sheet row
	# gives a value but no statusEffects entry still apply it).
	# Slow resist affects the slow FACTOR in speed_now, never a
	# resist chance — Flutter applies slow unconditionally.
	var effects: Array = attacker_def.get("statusEffects", [])
	if "burn" in effects or float(attacker_def.get("burnDps", 0.0)) > 0.0:
		apply_burn(float(attacker_def.get("burnDps", burn_dps)), float(attacker_def.get("burnSeconds", burn_seconds)), int(attacker_def.get("burnMaxStacks", 1)))
	if "slow" in effects or float(attacker_def.get("slowPct", 0.0)) > 0.0:
		apply_slow(float(attacker_def.get("slowSeconds", slow_seconds)), float(attacker_def.get("slowPct", 50.0)) / 100.0)
	if "stun" in effects:
		if rng.randf() < float(attacker_def.get("stunChance", 0.15)):
			apply_stun(float(attacker_def.get("stunSeconds", stun_seconds)))
	if "defenseDown" in effects or float(attacker_def.get("defenseDownPct", 0.0)) > 0.0:
		# No per-tower value = legacy behavior (x1.25, 3s).
		_defense_down_pct = float(attacker_def.get("defenseDownPct", 25.0)) / 100.0
		_defense_down_time = float(attacker_def.get("defenseDownSeconds", 3.0))
	if float(attacker_def.get("curseTakenDamageUp", 0.0)) > 0.0:
		apply_curse(float(attacker_def.get("curseTakenDamageUp", 0.0)) / 100.0, float(attacker_def.get("curseSeconds", 3.0)))
	# Phase 2 execute (6-C): non-boss only, checked after the hit.
	if hp > 0.0 and not bool(def.get("isBoss", false)):
		var ex_pct: float = float(attacker_def.get("executeHpPct", 0.0))
		if ex_pct > 0.0 and hp <= max_hp * ex_pct / 100.0:
			hp = 0.0
	if hp <= 0.0:
		_die()
	return dmg


func _notification(what: int) -> void:
	# Return the corpse budget slot even if the node is freed by a
	# scene change before the 1.0s death timer runs out.
	if what == NOTIFICATION_PREDELETE and _corpse_counted:
		_corpse_count -= 1
		_corpse_counted = false


func _die() -> void:
	if not alive:
		return
	alive = false
	died.emit(self)
	# Death animation + corpse (2026-12-03, user): the mob stays
	# visible as a simplified corpse instead of vanishing at once
	# (see _process death branch). The HP bar and wings hide at
	# once — a corpse has neither. Corpse budget (CORPSE_MAX)
	# keeps a 500-mob flood from piling up corpses; over budget
	# the mob frees at once like before. Leaks never reach _die
	# (they queue_free() directly in _on_enemy_reached_core),
	# so the core path shows no corpse.
	if _corpse_count >= CORPSE_MAX:
		visible = false
		queue_free()
		return
	_corpse_count += 1
	_corpse_counted = true
	_dying = true
	_death_t = 0.0
	# Corpse tip-over (Ch.78): random axis + direction per mob.
	_death_tip_sign = 1.0 if randf() < 0.5 else -1.0
	_death_tip_axis = randi() % 2
	# Clear the hit flash: the death branch never reaches the
	# _flash_time countdown below, so a mob killed mid-flash would
	# otherwise stay white for its whole 3s corpse.
	_flash_time = 0.0
	_set_flash(false)
	if _hp_fg != null:
		_hp_fg.visible = false
	if _wing_l != null:
		_wing_l.visible = false
	if _wing_r != null:
		_wing_r.visible = false
