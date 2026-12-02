class_name Battle
extends Node3D
## M1 battle scene: Stage 1 only, placeholder art.
## Real 3D terrain from stages.json: the path is a raised mesh strip,
## slots are real pad tiles, obstacles are real blocking meshes.
## Mobs follow the path waypoints and physically cannot drift off it.
## Placement is raycast -> tile snap. Camera: isometric, pan + zoom.

const TILE: float = 2.0
# M5 carved stream channel: 5-point cross-section heights. The water
# no longer lies flat on the skirt — its edges sit at -0.30, its
# center dips to -0.48, and the sand bed dips a touch deeper (-0.50)
# so the water sits IN the ground, in a real (if shallow) channel.
# The banks meet the skirt at -0.25 at their outer edge.
const STREAM_OFFS: Array[float] = [-1.0, -0.55, 0.0, 0.55, 1.0]
const STREAM_WATER_YS: Array[float] = [-0.30, -0.38, -0.48, -0.38, -0.30]
const STREAM_BANK_YS: Array[float] = [-0.25, -0.32, -0.50, -0.32, -0.25]
const PREP_SECONDS: float = 20.0
# Korean UI font. The project setting gui/theme/default_font alone is NOT
# enough: at runtime every Label/Button was still resolving to the built-in
# fallback font (Latin-only, no Hangul -> tofu boxes on iPad Safari).
# So the font is assigned explicitly here (preload + ThemeDB fallback +
# per-control override) instead of relying on the project setting.
const FONT_KR: Font = preload("res://fonts/NotoSansKR-Regular.otf")
const FONT_KR_BOLD: Font = preload("res://fonts/NotoSansKR-Bold.otf")
# Shared settings panel (2026-11-26, ch. 33): one implementation for
# the lobby and the battle — see scripts/settings_panel.gd. Preloaded
# (not the bare class name) so headless runs resolve it reliably.
const SettingsPanel = preload("res://scripts/settings_panel.gd")
## Tower illustration map (tower id -> art stem): the single source of
## truth lives in lobby.gd (TOWER_ART, gallery + recipe book). The
## bench reads it through this preload (same pattern as SettingsPanel
## above — the bare class name does not resolve reliably headless).
## 45 of 51 towers have art (2026-11-30: the 6 sheet-patch towers
## 1-G/1-H/2-J/2-K/6-E/H-5 got illustrations); only the 6 proposed
## ones do not (open item, see _tower_art_path).
const LobbyScript = preload("res://scripts/lobby.gd")

var data: DataLoader = null
var sound: SoundManager = null
var stage: Dictionary = {}
var cols: int = 13
var rows: int = 10
var path_cells: Array = []
var path_world: Array = [] # Array[Vector3], y = path height (MAIN entrance route)
var path_worlds: Array = [] # Array[Array[Vector3]] — one per entrance (paths[0] = main)
var path_union: Dictionary = {} # Vector2i -> true, union of ALL path cells (slots exclude these)
var obstacle_cells: Dictionary = {} # Vector2i -> String kind
var core_cell: Vector2i = Vector2i.ZERO
# --- M4: stage gimmicks (GDD 9.6 / 11장) ---
var altar_cells: Dictionary = {} # S3: Vector2i -> true; towers here deal +20% damage
var high_ground_cells: Dictionary = {} # S5: Vector2i -> true; towers here keep full range
var locked_cells: Dictionary = {} # S6: Vector2i -> true while still sealed (rockfall)
var locked_cells_order: Array = [] # Array[Vector2i], fixed MultiMesh instance order for locked rocks
var locked_unlock_cost: int = 30 # S6: mana stones per sealed slot (GDD gives no number; = 1 summon)
var _locked_rocks_mm: MultiMeshInstance3D = null
var frosted_cells: Dictionary = {} # S8: Vector2i -> true while the frost debuff is active
var _frost_markers: Array = [] # Array[MeshInstance3D], ice discs over frosted slots
const FROST_ATK_SPEED_MULT: float = 0.6 # S8 혹한: attack speed x0.6 (-40%) on frosted slots
const FLAT_RANGE_MULT: float = 0.85 # S5 평지: range -15% off high ground
const ALTAR_DAMAGE_MULT: float = 1.2 # S3 제단: +20% damage
const SECONDARY_SPAWN_DELAY: float = 2.5 # GDD 9.6: secondary entrances start 2-3s late

var mana: int = 105 # startManaStone (balance.json; loosened 90 -> 105 on 2026-11-25)
var ether: int = 0
var enhance_stones: int = 0 # 강화석: boss kills only (mid boss 1, final boss 2)
var lives: int = 20
var wave_index: int = 0
var phase: String = "prep" # prep | fighting | won | lost
var prep_time_left: float = PREP_SECONDS

var bench: Array = [] # Array[Dictionary] tower defs — ONE entry per STACK, not per tower (2026-11-26 bench stacking)
var bench_enhance: Array = [] # parallel to bench: carried reinforcement level per bench STACK (0 unless it came from campaign carryover); defensive reads only — direct bench.append callers (tests) may leave it shorter
var bench_count: Array = [] # parallel to bench: how many identical towers sit in each stack (1 unless stacked). STACK KEY = tower id + enhancement level: same id at different levels are different stacks.
var _bench_scroll: ScrollContainer = null # horizontal scroll around _bench_box so 30+ stacks stay reachable
var field: Dictionary = {} # Vector2i -> Tower
var enemies: Array = [] # Array[Enemy]
var spawn_events: Array = [] # {time, enemy_id}
var spawn_timer: float = 0.0
var wave_time: float = 0.0 # combat time within the current wave (Flutter _waveTime; resets per wave)
var kills: int = 0
var discovered_recipes: Dictionary = {}
var _next_instance_id: int = 1

# --- M2: field-wide actives (6-tier / hidden, per-tower cooldowns) ---
var _active_cooldowns: Dictionary = {} # instance_id -> wave_time when ready again
var _atk_buff_until: float = 0.0 # 6-D: attack speed x2 while wave_time < this
var _dummies_until: float = 0.0 # 6-A: dummy window end (wave time)
var _dummy_cells: Array = [] # Array[Vector2i] empty slots holding Asgard dummies
var _dummy_cooldowns: Dictionary = {} # Vector2i cell -> seconds until next dummy shot
var _dummy_mm: MultiMesh = null # one instanced draw for ALL dummy bodies
var _dummy_glow_mm: MultiMesh = null
var _dummy_mesh: Mesh = null
var _dummy_glow_mesh: Mesh = null
var _dummy_mm_node: MultiMeshInstance3D = null
var _dummy_glow_mm_node: MultiMeshInstance3D = null
# --- Phase 2 (2026-12-01): splash / zones / summons / auras / resources ---
var _zones: Array = [] # Array[Dictionary] {node, center, radius, whole_field, dps, time_left, tower_def}
var _chasers: Array = [] # Array[Dictionary] {node, tower_key, tower_def, target, time_left, attack_cd}
var _summon_cooldowns: Dictionary = {} # tower instance_id -> wave_time when the next summon is allowed
var _self_accel: Dictionary = {} # tower instance_id -> self-accel stacks (4-D; reset each wave)
var _kill_resource: Dictionary = {} # tower id -> direct-kill count toward killResourceEvery (H-1)
var _curse_pulse: Dictionary = {} # tower instance_id -> next aura-curse pulse wave_time (2-K)
# --- Battle recipe book (2026-11-30, user request) ---
var _recipe_panel: Control = null # recipe-book popup (조합식 button, now in the top bar)
var _recipe_dim: ColorRect = null # full-screen dim + outside-click catcher for the recipe book
var _recipe_vbox: VBoxContainer = null
var _recipe_built: bool = false
var _recipe_row_bar_texture: Texture2D = null
# --- M2: Dark Merchant / Well of Desire ---
var merchant_threshold: int = 4
var merchant_available: bool = false
var merchant_purchases: int = 0
var boss_scrolls: int = 0
# --- Upgrade Merchant (2026-11-26): per-tier GLOBAL bonus tracks sold
# through the Dark Merchant's shop (업그레이드 section — no new NPC,
# no new appearance rule). Tiers 1-6 x two tracks (attack / speed) =
# 12 tracks; each level is +5% to ALL towers of that tier. Cost in
# 마력석: round(base[tier] * 1.2^level). No hard level cap, no
# purchase-count limit (the 3-per-stage limit covers the merchant's
# special goods ONLY). All numbers are balance PLACEHOLDERS — see the
# GDD chapter; the difficulty worker simulates on a no-upgrade
# baseline and these are tuned at the balancing stage.
const TIER_UPGRADE_ATK_PER_LEVEL: float = 0.05 # +5% damage per attack-track level
const TIER_UPGRADE_SPD_PER_LEVEL: float = 0.05 # +5% attack speed per speed-track level
const TIER_UPGRADE_COST_GROWTH: float = 1.2 # next price x1.2 per level already bought
const TIER_UPGRADE_BASE_COST: Dictionary = {1: 30, 2: 50, 3: 80, 4: 120, 5: 180, 6: 250} # 마력석, placeholder
# Live copy of the campaign tier upgrades (GameState.tier_upgrades is
# the persisted one — synced on purchase and on stage start). Shape:
# {"attack": [6 ints], "speed": [6 ints]}, index tier-1.
var tier_upgrades: Dictionary = {"attack": [0, 0, 0, 0, 0, 0], "speed": [0, 0, 0, 0, 0, 0]}
var _upgrade_rows: Array = [] # Array[Dictionary] {tier, track, label, button} in the merchant panel
var _upgrade_box: VBoxContainer = null # rows live inside a ScrollContainer in the merchant panel
# --- 3D presentation (2026-11-25): the well is a permanent object in
# the map; the merchant is a 3D character that slides in/out. Neither
# ever opens its panel by itself — only a player click/touch does.
# M5 (2026-11-25): FIXED, PROMINENT spots for both NPCs — the old
# random merchant spots and the bare well were too hard to spot.
#   * Well plaza: west skirt, north end, just north of the entrance
#     pond: (-hw - 2.5, -(hd + 1.5)) — a stone plaza + lantern +
#     signpost + pulsing glow ring, so the eye lands on it.
#   * Merchant stall: east skirt, north end, mirrored across the
#     field's north edge: (hw + 3.5, -(hd + 0.5)) — a permanent
#     awning stall + lantern + glow ring; the merchant always slides
#     to THIS spot (same 1.2s slide, same d6 rule, same slide-out).
# Both spots are grid-relative (hw/hd from the stage grid), sit on
# the skirt OUTSIDE the field, and are kept clear of trees, dressing
# and stage props — see _build_scenery / _random_meadow_spot /
# StageScenery._skirt_spot. Behavior rules are unchanged; only the
# destination and the visibility markers are new.
var _well_pos: Vector3 = Vector3(-16.5, -0.25, -12.5) # skirt, SW of the entrance pond
var _well_node: Node3D = null
var _well_ring: MeshInstance3D = null # pulsing ether glow ring (separate draw)
var _well_ring_mat: StandardMaterial3D = null
var _merchant_spot: Vector3 = Vector3(17.5, -0.25, -11.5) # fixed stall spot, east skirt
var _merchant_stall: Node3D = null # permanent awning stall (visible even while he is away)
var _merchant_ring: MeshInstance3D = null # pulsing amber glow ring on the stall
var _merchant_ring_mat: StandardMaterial3D = null
var _npc_pulse_t: float = 0.0 # drives both glow-ring pulses
var _merchant_root: Node3D = null # slide-animated root (hidden while away)
var _merchant_body: Node3D = null # bobbing child (slide moves the root)
var _merchant_state: int = 0 # 0 hidden, 1 sliding in, 2 present, 3 sliding out
var _merchant_t: float = 0.0
var _merchant_from: Vector3 = Vector3.ZERO
var _merchant_to: Vector3 = Vector3.ZERO
var _merchant_bob_t: float = 0.0
const MERCHANT_SLIDE_SECONDS: float = 1.2
# --- M3: GameState autoload (null in bare headless runs) ---
var _gs: Node = null

var selected_tower: Tower = null
var _hovered_tower: Tower = null # mouse-over field tower (hover ring)
var _range_aura: MeshInstance3D = null # selected / placing range disc (1 draw)
var _range_aura_mat: StandardMaterial3D = null
static var _range_aura_tex: Texture2D = null # shared radial-gradient disc texture
var placing_def: Dictionary = {}
var _placing_idx: int = -1 # bench index of placing_def (-1 when set directly, e.g. debug_simulate / tests)
var ghost: Node3D = null
var ghost_ring: MeshInstance3D = null
var _pad_mesh: MeshInstance3D = null # merged slot pads (hidden unless placing)

var camera: Camera3D = null
var cam_target: Vector3 = Vector3.ZERO
var ortho_size: float = 24.0

# --- Stage 1 battlefield prototype (2026-11-27) ---
# Switchable prototype, Stage 1 only; 0 = normal game (default).
# 1 = ground-plane texture: the cropped reference image on the ground.
# 2 = fixed-camera backdrop: the cropped image on a camera-facing
# plane behind the 3D scene, camera locked to the image viewpoint.
# Set BEFORE the battle enters the tree (shot tests set it on the
# instance pre-add_child); _ready() reads it while building terrain.
const PROTO_OFF: int = 0
const PROTO_GROUND: int = 1
const PROTO_BACKDROP: int = 2
const PROTO_GRASS: int = 3 # forensics fallback: pathless grass texture
# in the image's palette (river/hill painted out) + data ribbon on top
# Stage 1 decor scene (2026-11-30, editor-decor refactor): the Stage 1
# dressing (trees, meadow, fence, torches, sprites) lives in this
# scene file so the user can arrange it in the Godot editor — the
# battle loads it instead of building the procedural dressing.
# Stages 2-10 still use the procedural build below.
const STAGE1_DECOR_SCENE: String = "res://scenes/stages/stage1_decor.tscn"
var prototype_mode: int = 0
var prototype_sprites: bool = true # Stage 1 billboard sprites on/off
var prototype_scenery: bool = true # _build_scenery dressing on/off
# Ground-texture affine fit: the cropped reference is an orthographic
# isometric render, so a ground point (x, z) maps to image px as
#   px = origin_px + s * (0.7071*(x-z), -sin(elev)*0.7071*(x+z))
# with azimuth fixed at 45 deg (same as the game camera). First-pass
# fit from the painted-road bbox vs the data-path screen bbox
# (s=29, origin=(714,365)); the pixel-forensics result refines it.
var proto_elev_deg: float = 41.4
var proto_px_per_unit: float = 29.0
var proto_origin_px: Vector2 = Vector2(714.0, 365.0)
var proto_img_size: Vector2 = Vector2(1489.0, 551.0)
var _proto_backdrop: MeshInstance3D = null

var speed_level: int = 1
var _paused: bool = false # pause = Engine.time_scale 0 (HUD rework 2026-11-30); restored on play/ff/quit
var _press_pos: Vector2 = Vector2.ZERO
var _pressing: bool = false
var _dragging: bool = false
var _message_timer: float = 0.0
var _effects: Array = [] # {node, time_left, max_time, from_scale}
var _floaters: Array = [] # floating combat text: {node, target, time_left, max_time, base_y, x_off}
const FLOATER_MAX: int = 24 # global cap (same as _effects); plain damage numbers are skipped at the cap, dodge/crit/shield always show
const FLOATER_PER_ENEMY_MAX: int = 3 # oldest popup on one enemy is freed first
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _butterflies: Array = [] # {center, radius, speed, phase, height, color}
var _bfly_wing_l: MultiMesh = null
var _bfly_wing_r: MultiMesh = null
var _bfly_body: MultiMesh = null
var _bfly_time: float = 0.0
var _stream_sparkles: Array = [] # {t, offset, speed, phase} along the stream spline
var _stream_mm: MultiMesh = null
var _stream_pts: Array = [] # sampled Catmull-Rom stream centerline (Vector3)

# HUD refs
var _mana_label: Label = null
var _ether_label: Label = null
var _enhance_label: Label = null # 강화석 count (boss-kill currency)
var _wave_label: Label = null
# Lives moved to the rune HP bar (2026-12-01) — no top-bar label.
var _prep_label: Label = null
var _message_label: Label = null
var _perf_label: Label = null
var _boss_bar: ProgressBar = null
# Round buttons (2026-12-01): Summon (gear icon + full rune ring)
# and Wave Start (play triangle + ring that drains with the prep
# timer). RoundButton is a custom Control, not a Button.
var _summon_button: RoundButton = null
var _start_button: RoundButton = null
# Rune HP bar (2026-12-01): the core lives bar above the bottom
# bar, centered. _rune_bar_height caches the bench bar height the
# rune bar was last positioned for, so _position_rune_bar only
# moves it when the bench expands/collapses.
var _rune_bar: RuneHpBar = null
var _rune_bar_height: float = -1.0
# Speed controls (HUD rework 2026-11-30): three drawn-icon buttons —
# pause / play (x1) / fast-forward (x2/x3). The old "속도 x1" cycle
# button and the mute button are gone (mute lives in the settings
# panel only). Active button reads gold, idle reads primary.
var _pause_btn: Control = null
var _pause_icon: HudIcon = null
var _play_btn: Control = null
var _play_icon: HudIcon = null
var _ff_btn: Control = null
var _ff_icon: HudIcon = null
var _speed_ui_state: String = "" # cached "pause"/"play"/"ff" so _sync_speed_buttons only redraws on change
# Settings (2026-11-26, ch. 33): the SAME panel the lobby opens from
# its gear button. Gear icon + a REAL "설정" text label (HUD rework
# 2026-11-30: the baked text in the 36px emblem was illegible).
var _settings_button: Button = null
var _settings_panel: SettingsPanel = null
# Recipe book button (2026-12-02): moved out of the tower selection
# panel into the top bar, immediately left of 설정. Same overlay,
# same reveal rules — only the position changed.
var _recipe_button: Button = null
# NPC shortcut buttons (HUD rework 2026-11-30): bottom-right, above
# the bench bar. Well is always enabled; merchant is disabled until
# the merchant is on the map. They only OPEN the panels on click —
# never auto-open (same rule as clicking the 3D objects).
var _well_button: Button = null
var _merchant_button: Button = null
var _well_plaque: TextureRect = null # detached-plaque backing behind the Well button
var _merchant_plaque: TextureRect = null # detached-plaque backing behind the Merchant button
var _well_hovering: bool = false
var _merchant_hovering: bool = false
var _npc_shortcut_box: VBoxContainer = null # holds the two NPC buttons; moves up when the bench expands
var _quit_button: Button = null # back to lobby (attempt discarded)
# Expandable bench (HUD rework 2026-11-30): collapsed = one row with
# horizontal scroll (as before); expanded = 2 rows with vertical
# scroll. _bench_box is a GridContainer in both modes (columns 999
# = one row, 8 = two rows of 7-8) so _refresh_bench is unchanged.
var _bench_bottom_panel: PanelContainer = null
var _hud_top_panel: PanelContainer = null # top bar
var _hud_top_frame: TextureRect = null # top-bar frame tab (user-supplied frame)
var _hud_bottom_frame: TextureRect = null # bottom-bar frame panel
var _npc_plaques: Array = [] # detached-plaque backings behind the Well/Merchant buttons
var _bench_expand_button: Button = null
var _bench_expanded: bool = false
var _bench_box: GridContainer = null
var _select_panel: PanelContainer = null
var _select_name: Label = null
var _select_stats: Label = null
var _fusion_box: VBoxContainer = null
var _active_button: Button = null # 6-tier / hidden active (selection panel)
var _active_name: String = ""
var _enhance_button: Button = null # 강화: +10% damage per level, max +5, costs 1 강화석
# Bench selection (2026-11-26, ch. 33): clicking a bench stack opens
# the SAME selection panel as a field tower. _selected_bench_idx >= 0
# means the panel shows a BENCH stack (selected_tower is null then);
# -1 means field mode / nothing selected. The place button arms
# placing for the bench stack; the sell button sells ONE from it.
var _selected_bench_idx: int = -1
var _bench_hover_idx: int = -1 # mouse-over bench card (hover style)
var _bench_card_nodes: Array = [] # bench card PanelContainers, parallel to bench
var _bench_place_button: Button = null # "배치하기", bench mode only
var _sell_button: Button = null # shared field/bench sell button (label carries the refund)
var _merchant_panel: CenterContainer = null # Dark Merchant popup
var _well_panel: CenterContainer = null # Well of Desire popup
var _well_result: Label = null
var _scrap_panel: CenterContainer = null # H-1 bench picker popup
var _scrap_box: VBoxContainer = null
var _scrap_cancel: Button = null # kept at the bottom of the picker list
var _overlay: CenterContainer = null
var _overlay_title: Label = null
var _overlay_text: Label = null
var _overlay_celebration: Label = null # stage-clear "축하합니다!" / stage-10 "모든 스테이지 클리어!" banner (hidden on fail)
var _celebration_tween: Tween = null # gentle gold pulse on the celebration label; killed when the overlay hides


func _ready() -> void:
	# Apply the Korean font before any HUD control is created.
	ThemeDB.fallback_font = FONT_KR
	_rng.randomize()
	data = DataLoader.new()
	if not data.load_all():
		push_error("Battle: failed to load data")
		return
	var errors: Array = data.validate()
	if not errors.is_empty():
		push_warning("Battle: data validation: %s" % str(errors))
	# M3: the lobby picks the stage (and whether the campaign
	# checkpoint carries over). Defensive access: GameState is an
	# autoload, but a bare headless run may not have it.
	_gs = get_tree().root.get_node_or_null("GameState")
	var stage_id: String = "stage-1"
	if _gs != null:
		stage_id = str(_gs.get("selected_stage") if _gs.get("selected_stage") != null else "stage-1")
	mana = int(data.balance.get("startManaStone", 90))
	lives = int(data.balance.get("startLife", 20))
	stage = data.stage(stage_id)
	if stage.is_empty():
		push_warning("Battle: unknown stage %s, falling back to stage-1" % stage_id)
		stage = data.stage("stage-1")
	# M3 campaign carryover: carried towers return to the bench
	# (placement coordinates reset); currency and recipe unlocks carry.
	# Reinforcement levels ride along: field towers keep their level
	# in the parallel fieldTowerEnhance array, bench towers are +0.
	if _gs != null and bool(_gs.get("start_with_carryover")):
		var cp: Variant = _gs.get("checkpoint")
		if cp is Dictionary and not (cp as Dictionary).is_empty():
			var cpd: Dictionary = cp
			mana = int(cpd.get("manaStone", mana))
			ether = int(cpd.get("ether", ether))
			enhance_stones = int(cpd.get("enhanceStone", 0))
			# Bench towers restore stacked (repeat ids in the save
			# expand back into counts); bench enhance levels ride
			# in benchTowerEnhance (older saves lack it -> +0).
			var bench_enh: Array = cpd.get("benchTowerEnhance", [])
			var bench_ids: Array = cpd.get("benchTowerIds", [])
			for bi in range(bench_ids.size()):
				_bench_add(data.tower(str(bench_ids[bi])), int(bench_enh[bi]) if bi < bench_enh.size() else 0)
			var field_enh: Array = cpd.get("fieldTowerEnhance", [])
			var fi: int = 0
			for tid in cpd.get("fieldTowerIds", []):
				_bench_add(data.tower(str(tid)), int(field_enh[fi]) if fi < field_enh.size() else 0)
				fi += 1
			for rid in cpd.get("discoveredRecipes", []):
				discovered_recipes[str(rid)] = true
			# Tier upgrades (Upgrade Merchant): the checkpoint is the
			# campaign record — restore its levels here (older
			# checkpoints lack the key -> all 0).
			tier_upgrades = _normalize_tier_upgrades(cpd.get("tierUpgrades", {}))
		_gs.set("tier_upgrades", tier_upgrades.duplicate(true))
		_gs.set("start_with_carryover", false)
	elif _gs != null:
		# Fresh stage, no carryover: a new campaign run starts, so
		# tier upgrades reset to 0 (like towers / currency — a
		# discarded attempt keeps nothing).
		tier_upgrades = _normalize_tier_upgrades({})
		_gs.set("tier_upgrades", tier_upgrades.duplicate(true))
	cols = int(stage.get("cols", 13))
	rows = int(stage.get("rows", 10))
	path_cells = DataLoader._stage_path_cells(stage)
	core_cell = Vector2i(int(stage.get("core", [0, 3])[0]), int(stage.get("core", [0, 3])[1]))
	for ob in stage.get("obstacles", []):
		var c: Array = ob.get("cell", [])
		obstacle_cells[Vector2i(int(c[0]), int(c[1]))] = str(ob.get("kind", "rock"))
	# M4: every entrance route (paths[0] = main). path_cells stays
	# the main route (path_world, camera start, entrance gates); the
	# union drives slot/path checks so secondary routes are real
	# paths, not buildable grass.
	path_worlds.clear()
	path_union.clear()
	var stage_paths: Array = stage.get("paths", [])
	if stage_paths.is_empty():
		stage_paths = [{"id": "main", "cells": stage.get("path", [])}]
	for p in stage_paths:
		var wpts: Array = []
		for c in p.get("cells", []):
			var cell: Vector2i = Vector2i(int(c[0]), int(c[1]))
			path_union[cell] = true
			var w: Vector3 = cell_to_world(cell)
			wpts.append(Vector3(w.x, 0.35, w.z))
		path_worlds.append(wpts)
	# M4 gimmicks (data-driven, see stages.json).
	for c in stage.get("altarSlots", []):
		altar_cells[Vector2i(int(c[0]), int(c[1]))] = true
	for c in stage.get("highGround", []):
		high_ground_cells[Vector2i(int(c[0]), int(c[1]))] = true
	var locked_def: Dictionary = stage.get("lockedSlots", {})
	if locked_def is Dictionary and not locked_def.is_empty():
		locked_unlock_cost = int(locked_def.get("unlockCostMana", 30))
		for c in locked_def.get("cells", []):
			var lc: Vector2i = Vector2i(int(c[0]), int(c[1]))
			locked_cells[lc] = true
			locked_cells_order.append(lc)
	# NPC spots are stage-relative: the Stage-1 fixed coordinates
	# (-16.5, -12.5 etc.) sit INSIDE the field from Stage 2 on, so
	# the well / merchant / pond live on the skirt outside the field.
	# M5: both NPCs have ONE fixed spot per stage (grid-relative):
	# the well plaza on the west skirt north of the pond, the
	# merchant stall on the east skirt, mirrored across the field's
	# north edge — always the same place, every stage, every visit.
	var hw: float = float(cols) * TILE * 0.5 + 1.0
	var hd: float = float(rows) * TILE * 0.5 + 1.0
	_well_pos = Vector3(-hw - 2.5, -0.25, -(hd + 1.5))
	_merchant_spot = Vector3(hw + 3.5, -0.25, -(hd + 0.5))

	sound = SoundManager.new()
	add_child(sound)
	# SFX setting (2026-11-26, ch. 33): GameState.sfx_on is the
	# persisted setting — apply it here so a mute from the lobby
	# carries into the battle. (The old single `muted` is now a
	# computed mirror of both audio flags; reading sfx_on directly
	# keeps the BGM flag out of it.)
	if _gs != null:
		# NOTE (upgrade-merchant worker, 2026-11-26): `_gs.sfx_on`
		# does not compile — `_gs` is Node-typed, so the settings
		# flag must be read with the file's usual _gs.get() accessor
		# (same value, no behavior change). Settings worker to confirm.
		sound.set_muted(not bool(_gs.get("sfx_on")))

	_build_lights()
	_build_terrain()
	_build_scenery()
	StageScenery.apply(self, stage_id)
	_build_well()
	_build_merchant_stall()
	_build_merchant()
	_build_locked_rocks()
	_build_frost_markers()
	_build_camera()
	if prototype_mode == PROTO_BACKDROP:
		# Locked viewpoint (derived from the affine fit, fit-width
		# framing — see _build_prototype_backdrop): the 3D ribbon
		# must project onto the painted road, so the camera cannot
		# pan or zoom (guarded in _unhandled_input too).
		ortho_size = 28.88
		cam_target = Vector3(-0.70, 2.31, -2.19)
		_update_camera()
		_build_prototype_backdrop()
	_build_hud()
	_update_hud()
	# Bench stacks must render at load: without this, a campaign
	# carryover bench stayed invisible until the first summon/place
	# (and an empty bench never showed its hint label).
	_refresh_bench()
	_show_message("%s — 소환해서 타워를 배치하세요!" % str(stage.get("name", "스테이지 1")))
	_show_gimmick_intro()


## M4: one-line stage-gimmick briefing at battle start (replaces
## the generic message on gimmick stages only).
func _show_gimmick_intro() -> void:
	var mods: Array = stage.get("modifiers", [])
	var note: String = ""
	if mods.has("altar"):
		note = "고대 제단 4칸: 그 위 타워 공격력 +20%"
	elif mods.has("flatRangePenalty"):
		note = "사막 평지 타워 사거리 −15% — 고지대 12칸은 정상"
	elif mods.has("unlockableSlots"):
		note = "봉인된 바위 %d칸: 클릭해서 마력석 %d개로 해금" % [locked_cells.size(), locked_unlock_cost]
	elif mods.has("frostDebuff"):
		note = "5웨이브마다 무작위 6칸 혹한: 그 위 타워 공속 −40%"
	if note != "":
		_show_message("%s — %s" % [str(stage.get("name", "스테이지")), note])


# ---------------------------------------------------------------- terrain

func cell_to_world(cell: Vector2i) -> Vector3:
	var x: float = (float(cell.x) - float(cols) / 2.0 + 0.5) * TILE
	var z: float = (float(cell.y) - float(rows) / 2.0 + 0.5) * TILE
	return Vector3(x, 0.0, z)


func world_to_cell(pos: Vector3) -> Vector2i:
	var cx: int = int(floor(pos.x / TILE + float(cols) / 2.0))
	var cz: int = int(floor(pos.z / TILE + float(rows) / 2.0))
	return Vector2i(cx, cz)


func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < cols and cell.y >= 0 and cell.y < rows


func is_path_cell(cell: Vector2i) -> bool:
	# Union of ALL entrance routes (M4): secondary paths are real
	# paths, not buildable grass.
	return path_union.has(cell)


func is_slot_cell(cell: Vector2i) -> bool:
	return is_inside(cell) and not is_path_cell(cell) and not obstacle_cells.has(cell) and cell != core_cell and not locked_cells.has(cell)


## Smooth 2D value noise (hash lattice + smoothstep interpolation).
## Everything painterly in the scene is built on this: no cell-aligned
## edges, no hard tile borders — colors flow into each other like paint.
func _hash2(ix: int, iz: int) -> float:
	var h: int = (ix * 374761393 + iz * 668265263) ^ 0x5bf03635
	h = (h ^ (h >> 13)) * 1274126177
	return float((h ^ (h >> 16)) & 0xffffff) / float(0xffffff)


func _vnoise(x: float, z: float) -> float:
	var ix: int = int(floor(x))
	var iz: int = int(floor(z))
	var fx: float = x - float(ix)
	var fz: float = z - float(iz)
	var sx: float = fx * fx * (3.0 - 2.0 * fx)
	var sz: float = fz * fz * (3.0 - 2.0 * fz)
	var a: float = _hash2(ix, iz)
	var b: float = _hash2(ix + 1, iz)
	var c: float = _hash2(ix, iz + 1)
	var d: float = _hash2(ix + 1, iz + 1)
	return lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sz)


func _fbm2(x: float, z: float) -> float:
	# 3 octaves of value noise, 0..1 — smooth large patches with fine
	# variation inside them, never a hard edge.
	var v: float = 0.0
	var amp: float = 0.55
	var freq: float = 1.0
	for i in range(3):
		v += amp * _vnoise(x * freq, z * freq)
		amp *= 0.5
		freq *= 2.3
	return clampf(v, 0.0, 1.0)


## Soft painterly grass color at a world position: warm sunlit green
## base, drifting into golden sunlit patches and soft teal-blue
## patches (the 푸른 in 푸른 초원) — all smoothly blended, so the
## ground never reads as tiles or a checkerboard.
func _soft_grass_color(x: float, z: float, base: Color) -> Color:
	var n1: float = _fbm2(x * 0.11 + 7.3, z * 0.11 + 2.1)
	var n2: float = _fbm2(x * 0.31 + 1.7, z * 0.31 + 9.4)
	var col: Color = base
	if n1 < 0.38:
		col = col.lerp(DesignTokens.GRASS_TEAL_DEEP, (0.38 - n1) * 1.6)
	elif n1 > 0.62:
		col = col.lerp(DesignTokens.GRASS_SUNLIT, (n1 - 0.62) * 1.7)
	var v: float = 0.88 + 0.20 * n2
	return Color(clampf(col.r * v, 0.0, 1.0), clampf(col.g * v, 0.0, 1.0), clampf(col.b * v, 0.0, 1.0))


## One subdivided plane with smooth noise vertex colors — the soft
## ground for a rectangle. `step` is the vertex spacing (smaller =
## smoother blends). One mesh, one draw call.
func _build_soft_ground_plane(x0: float, x1: float, z0: float, z1: float, y: float, step: float, base: Color) -> void:
	var nx: int = int(ceil((x1 - x0) / step))
	var nz: int = int(ceil((z1 - z0) / step))
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.0
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# WINDING (hard-won, 2026-11-25): Godot front faces are CLOCKWISE
	# viewed from the front. For a horizontal plane seen from above
	# (x right, z down on screen) the triangles must be ordered
	# [left-top, right-top, right-bottom] / [left-top, right-bottom,
	# left-bottom]. The old order ([a, c2, b] / [a, d, c2]) was
	# counter-clockwise = backface: with CULL_DISABLED the mesh still
	# rendered, but the renderer flipped its normals, so the whole
	# field rendered dark (~44,94,28) despite correct vertex colors.
	st.set_material(mat)
	for j in range(nz):
		for i in range(nx):
			var ax: float = x0 + step * float(i)
			var bx: float = x0 + step * float(i + 1)
			var az: float = z0 + step * float(j)
			var bz: float = z0 + step * float(j + 1)
			var a := Vector3(ax, y, az)
			var b := Vector3(bx, y, az)
			var c2 := Vector3(bx, y, bz)
			var d := Vector3(ax, y, bz)
			var ca: Color = _soft_grass_color(a.x, a.z, base)
			var cb: Color = _soft_grass_color(b.x, b.z, base)
			var cc: Color = _soft_grass_color(c2.x, c2.z, base)
			var cd: Color = _soft_grass_color(d.x, d.z, base)
			for tri in [[a, b, c2, ca, cb, cc], [a, c2, d, ca, cc, cd]]:
				st.set_normal(Vector3.UP)
				st.set_color(tri[3])
				st.add_vertex(tri[0])
				st.set_normal(Vector3.UP)
				st.set_color(tri[4])
				st.add_vertex(tri[1])
				st.set_normal(Vector3.UP)
				st.set_color(tri[5])
				st.add_vertex(tri[2])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Soft ground for the play field: a subdivided noise plane over the
## slab (replaces the old per-cell quads — those hard color steps per
## cell were the dingy checkerboard the player saw). It sits at
## y 0.015 — above the slab top (0.0), below pads (0.03) and the
## path ribbon (0.12), so nothing z-fights.
func _build_ground_patches() -> void:
	# Stage 1 prototype: backdrop mode has no 3D ground at all (the
	# image IS the ground); ground mode replaces the soft noise plane
	# with the textured planes (see _build_prototype_ground); grass
	# mode replaces it with the pathless palette grass instead.
	if prototype_mode == PROTO_BACKDROP:
		return
	var hw: float = float(cols) * TILE * 0.5 + 1.0
	var hd: float = float(rows) * TILE * 0.5 + 1.0
	if prototype_mode == PROTO_GROUND:
		_build_prototype_ground()
		return
	if prototype_mode == PROTO_GRASS:
		_build_prototype_grass()
		return
	_build_soft_ground_plane(-hw, hw, -hd, hd, 0.015, 0.5, DesignTokens.GRASS)


## Stage 1 prototype, grass-fallback mode: a pathless grass texture
## in the reference's palette (light #79A350 / mid #598B47 / dark
## #49733A, forensics §5) with the data ribbon on top — the image
## used as art reference only. Unlike ground mode this is a TILING
## texture (UV = world/8, one tile per 8 world units), the 3D
## scenery/sprites/stream stay ON (nothing painted to double with),
## and the material is SHADED so tower shadows land on the grass.
func _build_prototype_grass() -> void:
	var tex: Texture2D = load("res://assets/art/stage1/grass-field.png")
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.metallic = 0.0
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hw: float = float(cols) * TILE * 0.5 + 1.0
	var hd: float = float(rows) * TILE * 0.5 + 1.0
	_build_prototype_ground_plane(-hw, hw, -hd, hd, 0.015, 0.5, mat, true)
	_build_prototype_ground_plane(-38.0, 38.0, -30.0, 30.0, -0.235, 2.0, mat, true)


## Stage 1 prototype, ground mode: the cropped reference image as the
## ground texture. Two planes, both sampling the image through the
## affine fit (_proto_uv): the slab plane (28x22 at y=0.015, the
## soft ground plane's slot) and the skirt plane (76x60 at y=-0.235,
## 0.015 above the skirt noise plane). Same image, same UV map, so
## the painted meadow reads continuous across the terrace step.
## Unshaded on purpose (same reason as the Stage 1 sprites): the
## image has lighting baked in, and a shaded material would light it
## a second time. Cost: tower shadows do not show on the textured
## ground (they have nowhere to land) — a known prototype gap.
func _build_prototype_ground() -> void:
	var tex: Texture2D = load("res://assets/art/stage1/reference-ground-cropped.jpg")
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.metallic = 0.0
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hw: float = float(cols) * TILE * 0.5 + 1.0
	var hd: float = float(rows) * TILE * 0.5 + 1.0
	_build_prototype_ground_plane(-hw, hw, -hd, hd, 0.015, 0.5, mat)
	_build_prototype_ground_plane(-38.0, 38.0, -30.0, 30.0, -0.235, 2.0, mat)


## One textured ground plane: a subdivided grid like
## _build_soft_ground_plane, but every vertex carries a texture UV
## instead of a vertex color. Same clockwise-from-above winding.
## `tiled` = false: the affine-fit UV into the cropped reference
## (ground mode, clamped at the image edge). `tiled` = true: plain
## world/8 tiling UVs (grass-fallback mode, texture repeats).
func _build_prototype_ground_plane(x0: float, x1: float, z0: float, z1: float, y: float, step: float, mat: Material, tiled: bool = false) -> void:
	var nx: int = int(ceil((x1 - x0) / step))
	var nz: int = int(ceil((z1 - z0) / step))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for j in range(nz):
		for i in range(nx):
			var ax: float = x0 + step * float(i)
			var bx: float = x0 + step * float(i + 1)
			var az: float = z0 + step * float(j)
			var bz: float = z0 + step * float(j + 1)
			var a := Vector3(ax, y, az)
			var b := Vector3(bx, y, az)
			var c2 := Vector3(bx, y, bz)
			var d := Vector3(ax, y, bz)
			for tri in [[a, b, c2], [a, c2, d]]:
				for v in tri:
					var vv := v as Vector3
					st.set_normal(Vector3.UP)
					if tiled:
						st.set_uv(Vector2(vv.x / 8.0, vv.z / 8.0))
					else:
						st.set_uv(_proto_uv(vv.x, vv.z))
					st.add_vertex(vv)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Affine map from a ground-plane point (x, z) to UV in the cropped
## reference image (see the prototype vars above for the derivation).
## UVs clamp at the image edge: the slab's south-east corner falls
## outside the frame, so its edge pixels smear there (known gap).
func _proto_uv(x: float, z: float) -> Vector2:
	var sin_e: float = sin(deg_to_rad(proto_elev_deg))
	var sx: float = 0.7071 * (x - z)
	var sy: float = -sin_e * 0.7071 * (x + z)
	var px: float = proto_origin_px.x + proto_px_per_unit * sx
	var py: float = proto_origin_px.y - proto_px_per_unit * sy
	var uv := Vector2(px / proto_img_size.x, py / proto_img_size.y)
	return uv.clamp(Vector2.ZERO, Vector2.ONE)


## M5 tier-scaled attack visuals: higher tiers read bigger.
## scale(tier) = 1.0 + 0.22 * (tier - 1): T1 1.00, T2 1.22, T3 1.44,
## T4 1.66, T5 1.88, T6 2.10 (hidden towers count as T6). Element
## coloring is unchanged — only size / trail length / burst size
## scale. Applied to projectiles (Projectile.setup), hit bursts
## (_spawn_hit_effect) and chain bolts (_spawn_bolt).
static func tier_visual_scale(tier: int) -> float:
	return 1.0 + 0.22 * float(clampi(tier, 1, 6) - 1)


func _build_lights() -> void:
	var env: WorldEnvironment = WorldEnvironment.new()
	var environment: Environment = Environment.new()
	# Sun-filled sky (Stage 1 concept "햇살 가득한 시작의 공간"):
	# bright blue top fading to a warm golden horizon, so the field
	# sits under open sunshine instead of a dark void. The sky sun
	# follows the scene's directional light automatically.
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.60, 0.92)
	sky_mat.sky_horizon_color = Color(1.00, 0.82, 0.55)
	sky_mat.ground_bottom_color = Color(0.20, 0.32, 0.22)
	sky_mat.ground_horizon_color = Color(0.85, 0.78, 0.55)
	sky_mat.sun_angle_max = 30.0
	sky_mat.sun_curve = 0.06
	sky.sky_material = sky_mat
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Warm bright ambient (sunlight bounce), not the old cool dim one.
	environment.ambient_light_color = Color(0.62, 0.58, 0.48)
	environment.ambient_light_energy = 0.95
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	# Distance fog: the far hills and the skirt's edge fade into a warm
	# golden haze, so the field never meets a hard void. Depth mode, and
	# the begin (65) sits beyond the farthest field corner from the
	# camera (~57), so the play field itself is never fogged.
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = DesignTokens.FOG_WARM
	environment.fog_depth_begin = 65.0
	environment.fog_depth_end = 150.0
	environment.fog_depth_curve = 1.0
	env.environment = environment
	add_child(env)
	# Warm golden sun (guide ch. 3: warm metal against cold ether light),
	# brighter than before — abundant sunshine is the stage concept.
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_color = Color(1.0, 0.92, 0.78)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	# Draw-call audit (2026-11-26): single orthogonal shadow map, NOT
	# the default PSSM splits. Live measurement (Xvfb, Stage 1 busy:
	# 12 towers + 20 enemies) showed PSSM re-drawing every caster
	# ~2.25x in the shadow pass (27 shadow draws for 12 tower bases,
	# 67 total with the HP-bar quads) — orthogonal draws each caster
	# exactly once (12), saving ~35 live draws, and the screenshot
	# comparison (PSSM vs orthogonal, same busy scene) shows no
	# visible difference at 1280x720: the soft blurred tower shadows
	# read identically. This also makes estimate_draw_calls() exact
	# for shadows (1 per caster) instead of undercounting ~2.25x.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_blur = 3.0 # soft shadows — hard shadow edges were part
	# of the chunky look; blurred shadows read painterly. (M5: 2.0 ->
	# 3.0 — softer still, so tower/terrain edges shade instead of
	# stamping a hard dark outline.)
	add_child(sun)


func _build_terrain() -> void:
	# Stage 1 — 푸른 초원 (guide ch. 14): bgField + light green tint,
	# dirt path, wood slot borders. Brightness hierarchy (ch. 3): the
	# field stays the darkest layer so towers and enemies read first.
	var grass: StandardMaterial3D = Tower.make_material(DesignTokens.GRASS, 0.0, 0.95)

	# Ground slab (never casts shadows — it is the shadow receiver).
	# Stage 1 prototype, backdrop mode: no slab — its flat top would
	# cover the painted ground in the image.
	if prototype_mode != PROTO_BACKDROP:
		var ground: MeshInstance3D = MeshInstance3D.new()
		var ground_mesh: BoxMesh = BoxMesh.new()
		ground_mesh.size = Vector3(cols * TILE + 2.0, 0.4, rows * TILE + 2.0)
		ground.mesh = ground_mesh
		ground.material_override = grass
		ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ground.position = Vector3(0, -0.2, 0)
		add_child(ground)

	_build_ground_patches()

	# Path: a continuous dirt ribbon (not discrete square tiles), so the
	# road reads as one natural road. Same route/cells as before —
	# path_world waypoints are unchanged, so mobs and gameplay are
	# untouched; only the visuals change.
	path_world.clear()
	for c in path_cells:
		var cell: Vector2i = Vector2i(int(c[0]), int(c[1]))
		var w: Vector3 = cell_to_world(cell)
		path_world.append(Vector3(w.x, 0.35, w.z))
	_build_path_ribbon()

	# Slot pads: ONE merged flat-disc mesh for every buildable cell
	# (was 76 separate cylinders = 228 draw calls + 228 shadow draws).
	# Hidden by default — the field reads as a normal map, not a
	# checkerboard. Shown only while placing a tower
	# (see _update_pad_visibility).
	_build_pad_mesh()

	# Obstacles + core + entrance pillars: built into a temp container
	# and merged into at most two meshes (matte + ether glow), so the
	# whole static dressing costs 2 draw calls instead of ~18.
	var statics := Node3D.new()
	add_child(statics)
	for cell in obstacle_cells.keys():
		var kind: String = obstacle_cells[cell]
		var w2: Vector3 = cell_to_world(cell)
		_build_obstacle(kind, Vector3(w2.x, 0.0, w2.z), statics)

	# Core: glowing crystal at the path end.
	var core_pos: Vector3 = cell_to_world(core_cell)
	var core: MeshInstance3D = MeshInstance3D.new()
	var core_mesh: CylinderMesh = CylinderMesh.new()
	core_mesh.top_radius = 0.35
	core_mesh.bottom_radius = 0.55
	core_mesh.height = 1.6
	core.mesh = core_mesh
	core.material_override = Tower.make_material(DesignTokens.ETHER, 0.1, 0.3, 1.8)
	core.position = Vector3(core_pos.x, 0.8, core_pos.z)
	statics.add_child(core)
	var core_ring: MeshInstance3D = MeshInstance3D.new()
	var core_ring_mesh: TorusMesh = TorusMesh.new()
	core_ring_mesh.inner_radius = 0.9
	core_ring_mesh.outer_radius = 1.1
	core_ring.mesh = core_ring_mesh
	core_ring.material_override = Tower.make_material(DesignTokens.ETHER, 0.0, 0.4, 1.2)
	# TorusMesh already lies flat (ring in the XZ plane) — no
	# rotation; the old 90-degree rotation stood it up vertically.
	core_ring.position = Vector3(core_pos.x, 0.1, core_pos.z)
	statics.add_child(core_ring)

	# Entrance gates at every path start (GDD 9.6: a portal visual
	# per entrance). The posts flank the route, perpendicular to its
	# first step, so a south-facing entrance gets east/west posts.
	for pi in range(path_worlds.size()):
		var wpts: Array = path_worlds[pi]
		if wpts.size() < 2:
			continue
		var ent: Vector3 = wpts[0]
		var edir: Vector3 = (wpts[1] as Vector3) - ent
		edir.y = 0.0
		edir = edir.normalized()
		var perp: Vector3 = Vector3(-edir.z, 0.0, edir.x)
		for side in [-1.0, 1.0]:
			var pillar: MeshInstance3D = MeshInstance3D.new()
			var pillar_mesh: BoxMesh = BoxMesh.new()
			pillar_mesh.size = Vector3(0.35, 2.2, 0.35)
			pillar.mesh = pillar_mesh
			pillar.material_override = Tower.make_material(DesignTokens.BRASS, 0.7, 0.4) # brass gate posts
			pillar.position = ent + perp * side * 1.1 + Vector3(0, 1.1, 0)
			statics.add_child(pillar)
	var merged_statics: Dictionary = MeshMerge.merge_groups(statics, [], [], DesignTokens.ETHER)
	for key in merged_statics:
		var smi: MeshInstance3D = merged_statics[key]
		if smi != null:
			statics.remove_child(smi)
			add_child(smi)
	statics.queue_free()


## (Re)builds the merged slot-pad mesh from the current slot set.
## Sealed (S6) cells are excluded until unlocked; unlocking calls
## this again so the freed cell gains its pad.
func _build_pad_mesh() -> void:
	if _pad_mesh != null and is_instance_valid(_pad_mesh):
		_pad_mesh.queue_free()
	_pad_mesh = MeshInstance3D.new()
	var pst := SurfaceTool.new()
	pst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pad_segments := 12
	for y in range(rows):
		for x in range(cols):
			var cell: Vector2i = Vector2i(x, y)
			if not is_slot_cell(cell):
				continue
			var w: Vector3 = cell_to_world(cell)
			var center := Vector3(w.x, 0.03, w.z)
			# Subtle per-pad brightness variation so the merged mesh
			# does not read as one flat sheet.
			var v: float = 0.94 + 0.06 * sin(float(x * 7 + y * 13) * 1.7)
			var col := Color(DesignTokens.PAD_WOOD.r * v, DesignTokens.PAD_WOOD.g * v, DesignTokens.PAD_WOOD.b * v)
			for i in range(pad_segments):
				var a0: float = TAU * float(i) / float(pad_segments)
				var a1: float = TAU * float(i + 1) / float(pad_segments)
				var p0 := center + Vector3(cos(a0) * 0.62, 0, sin(a0) * 0.62)
				var p1 := center + Vector3(cos(a1) * 0.62, 0, sin(a1) * 0.62)
				# Winding: clockwise viewed from above (see
				# _build_soft_ground_plane) — center -> p0 -> p1.
				pst.set_normal(Vector3.UP)
				pst.set_color(col)
				pst.add_vertex(center)
				pst.set_normal(Vector3.UP)
				pst.set_color(col)
				pst.add_vertex(p0)
				pst.set_normal(Vector3.UP)
				pst.set_color(col)
				pst.add_vertex(p1)
	var pad_mat2 := StandardMaterial3D.new()
	pad_mat2.vertex_color_use_as_albedo = true
	pad_mat2.metallic = 0.1
	pad_mat2.roughness = 0.9
	pad_mat2.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pad_mesh.mesh = pst.commit()
	_pad_mesh.material_override = pad_mat2
	_pad_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pad_mesh.visible = not placing_def.is_empty()
	add_child(_pad_mesh)


## S6 sealed rockfall: one MultiMesh of cracked boulders over the
## locked slots (1 draw call). Unlocking hides that instance.
func _build_locked_rocks() -> void:
	if locked_cells.is_empty():
		return
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.55
	rock_mesh.height = 1.1
	rock_mesh.radial_segments = 12
	var rock_mat := Tower.make_material(Color(0.42, 0.40, 0.44), 0.0, 0.95)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = rock_mesh
	mm.instance_count = locked_cells_order.size()
	var rr := RandomNumberGenerator.new()
	rr.seed = 20261125
	for i in range(locked_cells_order.size()):
		var cell: Vector2i = locked_cells_order[i]
		var w: Vector3 = cell_to_world(cell)
		var yaw := Basis(Vector3.UP, rr.randf_range(0.0, TAU))
		var sc: float = rr.randf_range(0.9, 1.2)
		mm.set_instance_transform(i, Transform3D(yaw.scaled(Vector3(sc, sc * 0.7, sc * 0.9)), w + Vector3(0, 0.3, 0)))
	_locked_rocks_mm = MultiMeshInstance3D.new()
	_locked_rocks_mm.multimesh = mm
	_locked_rocks_mm.material_override = rock_mat
	_locked_rocks_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_locked_rocks_mm)


## S8 frost: 6 reusable ice discs, repositioned on every re-roll.
func _build_frost_markers() -> void:
	if not stage.get("modifiers", []).has("frostDebuff"):
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.6, 0.85, 1.0, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in range(6):
		var disc := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.85
		cyl.bottom_radius = 0.85
		cyl.height = 0.06
		cyl.radial_segments = 16
		disc.mesh = cyl
		disc.material_override = mat
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		disc.visible = false
		add_child(disc)
		_frost_markers.append(disc)


func _build_scenery() -> void:
	# Stage 1 prototype: backdrop mode always drops the 3D dressing
	# (the image IS the meadow — skirt, stream, pond, hills, fences
	# and trees would all double the painted ones); ground mode drops
	# it only when prototype_scenery is off (the sprites/scenery
	# on-vs-off comparison). Note the stream water sits BELOW the
	# textured skirt plane (-0.30 vs -0.235), so in ground mode with
	# scenery ON the painted river shows and the 3D stream hides;
	# the pond disc (-0.16 top) still pokes through — see the report.
	if prototype_mode == PROTO_BACKDROP or (prototype_mode != PROTO_OFF and not prototype_scenery):
		return
	# The play field is a raised meadow platform sitting in a wider
	# landscape — no dark void outside the grid (Stage 1, guide ch. 14).
	# Cheap by design: 11 extra draw calls total (1 skirt + 1 hills +
	# 1 trunks + 1 round canopies + 1 pine canopies + 1 clouds +
	# 5 meadow dressing), all single meshes / MultiMesh.
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261125
	# M4: field half-extents — the tree ring must stay OUTSIDE the
	# field rectangle on every stage (a fixed 19-24 circle lands on
	# the field once the field grows past it).
	var fhw: float = float(cols) * TILE * 0.5 + 1.0
	var fhd: float = float(rows) * TILE * 0.5 + 1.0

	# Outer ground skirt: hugs the field (76x60) instead of the old
	# 180x140 lawn — the field used to read as a small island in a big
	# empty yard. Top sits just below the field slab, so the field
	# reads as a raised terrace and the horizon fades into fog.
	var skirt: MeshInstance3D = MeshInstance3D.new()
	var skirt_mesh: BoxMesh = BoxMesh.new()
	skirt_mesh.size = Vector3(76.0, 0.4, 60.0)
	skirt.mesh = skirt_mesh
	skirt.material_override = Tower.make_material(DesignTokens.GRASS_OUTER, 0.0, 0.95)
	skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	skirt.position = Vector3(0, -0.46, 0)
	add_child(skirt)
	# Soft noise ground over the skirt top (same painterly treatment
	# as the field — the old flat green box top read as a hard slab).
	_build_soft_ground_plane(-38.0, 38.0, -30.0, 30.0, -0.25, 2.0, DesignTokens.GRASS_OUTER)

	# Stage 1 (2026-11-30, editor-decor refactor): the dressing lives
	# in scenes/stages/stage1_decor.tscn, baked from this exact
	# procedural build — load it instead of rebuilding it. The stream
	# and the butterflies stay code-built (they animate every frame),
	# and the terrain base above (skirt + ground plane) stays too.
	# If the scene file is missing, fall through to the procedural
	# build so the game never breaks.
	if str(stage.get("id", "")) == "stage-1" and _load_stage1_decor():
		_build_stream()
		var brng := RandomNumberGenerator.new()
		brng.seed = 20261127
		_build_butterflies(brng)
		return

	# Far hills: one MultiMesh of flattened spheres ringing the field.
	# Shapes vary — some wide and low, some tall and narrow — so the
	# skyline is not a row of identical domes.
	var hill_mesh: SphereMesh = SphereMesh.new()
	hill_mesh.radius = 1.0
	hill_mesh.height = 2.0
	var hill_transforms: Array[Transform3D] = []
	var hill_cols: Array = []
	for i in range(10):
		var a: float = TAU * float(i) / 10.0 + rng.randf_range(-0.18, 0.18)
		var r: float = rng.randf_range(33.0, 40.0)
		var hr: float = rng.randf_range(5.0, 9.0)
		var hh: float = rng.randf_range(1.6, 3.8)
		hill_transforms.append(Transform3D(
			Basis().scaled(Vector3(hr, hh, hr * rng.randf_range(0.55, 1.1))),
			Vector3(cos(a) * r, -0.2, sin(a) * r)))
		# Soft color variation so the skyline is not one flat green.
		hill_cols.append(DesignTokens.HILL.lerp(DesignTokens.GRASS_SUNLIT, rng.randf_range(0.0, 0.25)))
	_add_multimesh(hill_mesh, _vertex_color_material(0.0, 0.95), hill_transforms, hill_cols)

	# Tree line: one MultiMesh of trunks + one of round canopies +
	# one of pine (cone) canopies, sharing the same per-tree
	# transform, ringing the field just outside the play area
	# (radius 20-25, pulled in from 24-29 so the field isn't lost
	# in a wide empty lawn). No tree ever sits on a slot or the path.
	# Trunks are tapered cylinders (12 segments) rather than boxes;
	# canopies are clusters of overlapping spheres; pines are three
	# stacked cones — layered, not a single cone on a stick.
	var trunk_mesh: CylinderMesh = CylinderMesh.new()
	trunk_mesh.top_radius = 0.14
	trunk_mesh.bottom_radius = 0.2
	trunk_mesh.height = 0.9
	trunk_mesh.radial_segments = 12
	var canopy_mesh: SphereMesh = SphereMesh.new()
	canopy_mesh.radius = 0.7
	canopy_mesh.height = 1.4
	var pine_mesh: CylinderMesh = CylinderMesh.new()
	pine_mesh.top_radius = 0.0
	pine_mesh.bottom_radius = 0.85
	pine_mesh.height = 1.9
	pine_mesh.radial_segments = 16
	var trunk_transforms: Array[Transform3D] = []
	var canopy_transforms: Array[Transform3D] = []
	var canopy_colors: Array = []
	var pine_transforms: Array[Transform3D] = []
	var pine_colors: Array = []
	for i in range(26):
		var a: float = TAU * float(i) / 26.0 + rng.randf_range(-0.09, 0.09)
		# Distance to the field rectangle's edge in this direction,
		# plus a 2-6 margin — the ring hugs wide fields instead of
		# standing on them (Stage 1: same 19-24 as before).
		var edge: float = minf(fhw / maxf(absf(cos(a)), 0.001), fhd / maxf(absf(sin(a)), 0.001))
		var r: float = edge + rng.randf_range(2.0, 6.0)
		var s: float = rng.randf_range(1.2, 2.2)
		# Visual pass: tree bases sit on the skirt top (y=-0.26), not
		# at y=0 — the old value floated trunks ~0.25 above the ground.
		var pos := Vector3(cos(a) * r, -0.26, sin(a) * r)
		# M5: keep the NPC plazas clear — a tree on the well plaza or
		# the merchant stall would hide the marker the player is
		# meant to notice. The gap reads as a clearing, not a bug.
		if Vector2(pos.x - _well_pos.x, pos.z - _well_pos.z).length() < 4.0:
			continue
		if Vector2(pos.x - _merchant_spot.x, pos.z - _merchant_spot.z).length() < 4.0:
			continue
		var green: Color = DesignTokens.CANOPY.lerp(Color(0.35, 0.55, 0.2), rng.randf_range(0.0, 0.5))
		if i % 3 == 2:
			# Pine: taller trunk, three stacked cone layers.
			trunk_transforms.append(Transform3D(Basis().scaled(Vector3(s, s * 1.7, s)), pos + Vector3(0, 0.45 * s * 1.7, 0)))
			for layer in range(3):
				var ls: float = [1.1, 0.8, 0.55][layer] * s
				var ly: float = [1.5, 2.1, 2.6][layer] * s
				pine_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * ls), pos + Vector3(0, ly, 0)))
				pine_colors.append(green * (0.85 + 0.07 * float(layer)))
		else:
			trunk_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * s), pos + Vector3(0, 0.45 * s, 0)))
			# Round canopy: one big sphere + two smaller satellites.
			canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * s), pos + Vector3(0, 1.3 * s, 0)))
			canopy_colors.append(green)
			canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * s * 0.6), pos + Vector3(0.5 * s, 1.0 * s, 0.25 * s)))
			canopy_colors.append(green * 0.9)
			canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * s * 0.55), pos + Vector3(-0.45 * s, 1.05 * s, -0.3 * s)))
			canopy_colors.append(green * 0.95)
	# Four hero trees at the field's corners — big round canopies like
	# the reference's framing trees. They sit on the skirt, clear of
	# the field, the stream, and the pond.
	for hp in [Vector3(-24.0, -0.26, -16.0), Vector3(24.0, -0.26, -16.0), Vector3(-24.0, -0.26, 16.0), Vector3(24.0, -0.26, 16.0)]:
		# M5: a hero tree on an NPC plaza (wide later fields push the
		# well close to the NW hero tree) is skipped, same as the ring.
		if Vector2(hp.x - _well_pos.x, hp.z - _well_pos.z).length() < 5.0:
			continue
		if Vector2(hp.x - _merchant_spot.x, hp.z - _merchant_spot.z).length() < 5.0:
			continue
		var hs: float = rng.randf_range(2.4, 3.0)
		var hgreen: Color = DesignTokens.CANOPY.lerp(Color(0.35, 0.55, 0.2), rng.randf_range(0.0, 0.4))
		trunk_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * hs), hp + Vector3(0, 0.45 * hs, 0)))
		canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * hs), hp + Vector3(0, 1.3 * hs, 0)))
		canopy_colors.append(hgreen)
		canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * hs * 0.6), hp + Vector3(0.5 * hs, 1.0 * hs, 0.25 * hs)))
		canopy_colors.append(hgreen * 0.9)
		canopy_transforms.append(Transform3D(Basis().scaled(Vector3.ONE * hs * 0.55), hp + Vector3(-0.45 * hs, 1.05 * hs, -0.3 * hs)))
		canopy_colors.append(hgreen * 0.95)
	_add_multimesh(trunk_mesh, DesignTokens.mat(DesignTokens.TRUNK, 0.0, 0.9), trunk_transforms)
	_add_multimesh(canopy_mesh, _vertex_color_material(0.0, 0.9), canopy_transforms, canopy_colors)
	_add_multimesh(pine_mesh, _vertex_color_material(0.0, 0.9), pine_transforms, pine_colors)

	# Clouds: a few big soft flattened spheres, high up and kept to the
	# far half of the scene (opposite the camera), so they never drift
	# between the camera and the field. Unshaded so they read as sky.
	var cloud_mesh: SphereMesh = SphereMesh.new()
	cloud_mesh.radius = 1.0
	cloud_mesh.height = 2.0
	var cloud_mat: StandardMaterial3D = StandardMaterial3D.new()
	cloud_mat.albedo_color = Color(DesignTokens.CLOUD, 0.85)
	cloud_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var cloud_transforms: Array[Transform3D] = []
	for i in range(6):
		var pos := Vector3(rng.randf_range(-32.0, 0.0), rng.randf_range(22.0, 28.0), rng.randf_range(-32.0, 0.0))
		var sc := Vector3(rng.randf_range(5.0, 8.0), rng.randf_range(1.4, 2.0), rng.randf_range(3.0, 4.5))
		cloud_transforms.append(Transform3D(Basis().scaled(sc), pos))
	_add_multimesh(cloud_mesh, cloud_mat, cloud_transforms)

	# Sun glow: a big soft warm disc high in the far sky (sun side),
	# so the sunshine has a visible source. Unshaded, translucent.
	var glow := MeshInstance3D.new()
	var glow_mesh := SphereMesh.new()
	glow_mesh.radius = 1.0
	glow_mesh.height = 2.0
	glow.mesh = glow_mesh
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(DesignTokens.SUN_GLOW, 0.45)
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.material_override = glow_mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.position = Vector3(-34.0, 26.0, -34.0)
	glow.scale = Vector3(9.0, 4.0, 9.0)
	add_child(glow)

	_build_field_dressing()


## Stage 1 decor scene (2026-11-30, editor-decor refactor): instance
## scenes/stages/stage1_decor.tscn under a "Stage1Decor" node and
## mark it with the stage1_decor_loaded meta (StageScenery uses it
## to skip the densify step and the sprite apply — both are already
## baked into the scene). Returns false if the file is missing, so
## the caller falls back to the procedural build.
func _load_stage1_decor() -> bool:
	var packed: PackedScene = load(STAGE1_DECOR_SCENE) as PackedScene
	if packed == null:
		push_warning("Battle: stage1 decor scene missing (%s), using procedural dressing" % STAGE1_DECOR_SCENE)
		return false
	var decor: Node = packed.instantiate()
	decor.name = "Stage1Decor"
	add_child(decor)
	set_meta("stage1_decor_loaded", true)
	return true


## Random meadow spot for field dressing: on the skirt ring around
## the raised platform — outside the slab, inside the tree line,
## clear of the pond. Never on the field itself.
func _random_meadow_spot(rng: RandomNumberGenerator, half_x: float, half_z: float, pond_pos: Vector3) -> Vector3:
	for tries in range(40):
		var p := Vector3(rng.randf_range(-half_x - 10.0, half_x + 10.0), 0.0, rng.randf_range(-half_z - 10.0, half_z + 10.0))
		if absf(p.x) < half_x + 0.6 and absf(p.z) < half_z + 0.6:
			continue # on the slab — never decorate the field itself
		if Vector2(p.x, p.z).distance_to(Vector2(pond_pos.x, pond_pos.z)) < 3.8:
			continue # keep the pond clear
		# M5: keep the NPC plazas clear too — dressing on the well
		# plaza or the merchant stall would bury the markers.
		if Vector2(p.x, p.z).distance_to(Vector2(_well_pos.x, _well_pos.z)) < 3.5:
			continue
		if Vector2(p.x, p.z).distance_to(Vector2(_merchant_spot.x, _merchant_spot.z)) < 3.5:
			continue
		return p
	return Vector3(half_x + 5.0, 0.0, half_z + 5.0)


## Meadow dressing for Stage 1. The grid is fully used (49 path +
## 77 pads + 4 obstacles = 130 cells), so there is NO free cell
## inside the field — the dressing lives on the skirt ring around
## the raised platform, where it can never cover the path, a pad,
## a tower, or a mob, and can never be mistaken for a buildable
## pad. Cost: 4 MultiMesh draws (tufts/flowers/bushes/rocks) + 1 pond.
func _build_field_dressing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261127
	# M4: stage-relative — the Stage-1 fixed spot (-16.5, -7) sits
	# INSIDE the field from Stage 2 on. West of the field, mid-height.
	var pond_pos := Vector3(-(float(cols) * TILE * 0.5 + 3.5), -0.21, -(float(rows) * TILE * 0.5 + 1.0) * 0.6)
	# Small pond at the field's edge, beside the entrance: a sunken
	# blue disc on the skirt (its top sits below the field top, so it
	# reads as water beside the raised terrace, never as a pad).
	# Wide and bright like the river's source lake in the reference.
	var pond := MeshInstance3D.new()
	var pond_mesh := CylinderMesh.new()
	pond_mesh.top_radius = 3.2
	pond_mesh.bottom_radius = 3.2
	pond_mesh.height = 0.1
	pond.mesh = pond_mesh
	pond.material_override = Tower.make_material(Color(0.30, 0.60, 0.88), 0.1, 0.15)
	pond.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pond.position = pond_pos
	pond.scale = Vector3(1.0, 1.0, 0.75)
	add_child(pond)
	# White foam ring lapping the pond's rim, so the pond reads as
	# water, not a blue disc. TorusMesh already lies flat (ring in
	# the XZ plane) — no rotation. Squashed to the pond's ellipse
	# (z 0.75) and flattened (y 0.5) so it hugs the water instead of
	# standing up like a halo (the old 90-degree rotation did that).
	var pond_foam := MeshInstance3D.new()
	var pond_foam_mesh := TorusMesh.new()
	pond_foam_mesh.inner_radius = 3.1
	pond_foam_mesh.outer_radius = 3.42
	pond_foam.mesh = pond_foam_mesh
	var pond_foam_mat := StandardMaterial3D.new()
	pond_foam_mat.albedo_color = DesignTokens.FOAM
	pond_foam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pond_foam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pond_foam_mat.albedo_color = Color(1, 1, 1, 0.7)
	pond_foam.material_override = pond_foam_mat
	pond_foam.scale = Vector3(1.0, 0.5, 0.75)
	pond_foam.position = pond_pos + Vector3(0, 0.03, 0)
	pond_foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pond_foam)

	var half_x: float = float(cols) * TILE * 0.5 + 1.0 # slab half-width
	var half_z: float = float(rows) * TILE * 0.5 + 1.0 # slab half-depth
	var skirt_top: float = -0.26

	# Grass tufts: small cones, varied greens, slightly tilted so
	# the blades bend instead of standing like spikes. Some grow tall
	# (sunlit meadow grass) — heights vary 0.8x-1.8x. Dark green like
	# the reference tufts, so they read against the light grass.
	# Dense (180): the reference meadow is thick with tufts.
	var tuft_mesh := CylinderMesh.new()
	tuft_mesh.top_radius = 0.0
	tuft_mesh.bottom_radius = 0.16
	tuft_mesh.height = 0.55
	tuft_mesh.radial_segments = 8
	var tuft_t: Array[Transform3D] = []
	var tuft_c: Array = []
	for i in range(180):
		var p: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		var s: float = rng.randf_range(0.8, 1.8) if rng.randf() < 0.25 else rng.randf_range(0.8, 1.3)
		var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.22, 0.22)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		tuft_t.append(Transform3D(tilt.scaled(Vector3.ONE * s), p + Vector3(0, skirt_top + 0.27 * s, 0)))
		tuft_c.append(DesignTokens.TUFT_DARK.lerp(DesignTokens.GRASS, rng.randf_range(0.0, 0.45)))
	_add_multimesh(tuft_mesh, _vertex_color_material(0.0, 0.9), tuft_t, tuft_c)

	# Blue wildflowers: cornflower / sky-blue / bluebell clusters are
	# the meadow's signature — the 푸른 (blue) reads at a glance.
	# A few white and yellow dots keep it cheerful, not monochrome.
	var flower_mesh := SphereMesh.new()
	flower_mesh.radius = 0.1
	flower_mesh.height = 0.2
	var flower_cols: Array = [
		DesignTokens.FLOWER_BLUE, DesignTokens.FLOWER_BLUE,
		DesignTokens.FLOWER_SKY, DesignTokens.FLOWER_SKY,
		DesignTokens.FLOWER_BLUEBELL, DesignTokens.FLOWER_BLUEBELL,
		DesignTokens.FLOWER_PINK, DesignTokens.FLOWER_PINK,
		Color(1.0, 1.0, 1.0), Color(1.0, 0.85, 0.3),
	]
	var flower_t: Array[Transform3D] = []
	var flower_c: Array = []
	var flower_spots: Array = []
	for i in range(80):
		var p2: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		# Bluebells grow in little clusters: some flowers share a spot.
		var sc: float = rng.randf_range(0.9, 1.6)
		flower_t.append(Transform3D(Basis().scaled(Vector3.ONE * sc), p2 + Vector3(0, skirt_top + 0.1 * sc, 0)))
		flower_c.append(flower_cols[rng.randi_range(0, flower_cols.size() - 1)])
		flower_spots.append(p2)
	_add_multimesh(flower_mesh, _vertex_color_material(0.0, 0.6), flower_t, flower_c)

	# Clover patches: flat dark-green discs pressed into the grass.
	var clover_mesh := SphereMesh.new()
	clover_mesh.radius = 0.5
	clover_mesh.height = 1.0
	var clover_t: Array[Transform3D] = []
	var clover_c: Array = []
	for i in range(16):
		var p5: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		var s5: float = rng.randf_range(0.7, 1.4)
		clover_t.append(Transform3D(Basis().scaled(Vector3(s5, s5 * 0.12, s5)), p5 + Vector3(0, skirt_top + 0.03, 0)))
		clover_c.append(DesignTokens.CLOVER.lerp(Color(0.22, 0.55, 0.28), rng.randf()))
	_add_multimesh(clover_mesh, _vertex_color_material(0.0, 0.95), clover_t, clover_c)

	# Dew sparkles: tiny bright dots among the flowers, catching the
	# sun — unshaded so they glint even in shade.
	var dew_mesh := SphereMesh.new()
	dew_mesh.radius = 0.05
	dew_mesh.height = 0.1
	var dew_mat := StandardMaterial3D.new()
	dew_mat.albedo_color = DesignTokens.DEW
	dew_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var dew_t: Array[Transform3D] = []
	for i in range(24):
		var fs: Vector3 = flower_spots[rng.randi_range(0, flower_spots.size() - 1)]
		dew_t.append(Transform3D(Basis(), fs + Vector3(rng.randf_range(-0.4, 0.4), skirt_top + 0.08, rng.randf_range(-0.4, 0.4))))
	_add_multimesh(dew_mesh, dew_mat, dew_t)

	# Stream: a winding brook running down the skirt's left edge from
	# the pond — one ribbon mesh (vertex colors: deeper blue at the
	# banks, bright sparkle in the middle). It sits on the skirt,
	# clear of the field, so it never reads as a pad or a path.
	_build_stream()

	# Butterflies drifting over the meadow (animated in _process).
	_build_butterflies(rng)

	# Bushes: squashed dark-green spheres in pairs (one big + one
	# smaller satellite), so they read as shrubs, not bowling balls.
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.6
	bush_mesh.height = 1.2
	var bush_t: Array[Transform3D] = []
	var bush_c: Array = []
	for i in range(16):
		var p3: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		var s3: float = rng.randf_range(0.8, 1.3)
		var bc: Color = Color(0.2, 0.42, 0.18).lerp(Color(0.3, 0.5, 0.22), rng.randf())
		bush_t.append(Transform3D(Basis().scaled(Vector3(s3, s3 * 0.55, s3)), p3 + Vector3(0, skirt_top + 0.33 * s3, 0)))
		bush_c.append(bc)
		bush_t.append(Transform3D(Basis().scaled(Vector3(s3 * 0.55, s3 * 0.4, s3 * 0.55)), p3 + Vector3(0.5 * s3, skirt_top + 0.22 * s3, 0.2 * s3)))
		bush_c.append(bc * 0.92)
	_add_multimesh(bush_mesh, _vertex_color_material(0.0, 0.95), bush_t, bush_c)

	# Rocks: irregular squashed spheres with random non-uniform
	# scale and yaw — no more gray boxes. Plus two at the pond's rim.
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.3
	rock_mesh.height = 0.6
	var rock_t: Array[Transform3D] = []
	var rock_c: Array = []
	for i in range(14):
		var p4: Vector3 = _random_meadow_spot(rng, half_x, half_z, pond_pos)
		var s4: float = rng.randf_range(0.8, 1.8)
		var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		rock_t.append(Transform3D(yaw.scaled(Vector3(s4, s4 * 0.6, s4 * rng.randf_range(0.7, 1.0))), p4 + Vector3(0, skirt_top + 0.12 * s4, 0)))
		var g: float = rng.randf_range(0.45, 0.65)
		rock_c.append(Color(g, g, g))
	rock_t.append(Transform3D(Basis(Vector3.UP, 0.6).scaled(Vector3(1.1, 0.66, 0.9)), Vector3(-14.4, skirt_top + 0.13, -5.1)))
	rock_c.append(Color(0.55, 0.55, 0.55))
	rock_t.append(Transform3D(Basis(Vector3.UP, 2.1).scaled(Vector3(0.9, 0.54, 0.75)), Vector3(-18.4, skirt_top + 0.11, -8.9)))
	rock_c.append(Color(0.5, 0.5, 0.5))
	# Two big boulders framing the field's far corners, like the
	# reference's smooth grey boulders along the path.
	rock_t.append(Transform3D(Basis(Vector3.UP, 0.4).scaled(Vector3(2.2, 1.3, 1.8)), Vector3(15.5, skirt_top + 0.26, -12.5)))
	rock_c.append(Color(0.58, 0.58, 0.58))
	rock_t.append(Transform3D(Basis(Vector3.UP, 2.6).scaled(Vector3(1.9, 1.15, 1.6)), Vector3(-15.0, skirt_top + 0.23, 12.8)))
	rock_c.append(Color(0.52, 0.52, 0.52))
	_add_multimesh(rock_mesh, _vertex_color_material(0.0, 0.95), rock_t, rock_c)

	# M5 skirt-edge life: pebbles + short tufts hugging the terrace
	# edge (the skirt ring just outside the slab), so the seam where
	# the raised field meets the lawn reads as a lived-in edge instead
	# of a hard step. They sit OUTSIDE the slab by 0.8-1.8 units, so
	# they can never cover a pad, the path, or a tower — and they
	# keep clear of the stream, the pond, and both NPC plazas.
	# Cost: 2 MultiMesh draws. Distinct mesh signatures (pebble
	# radius 0.22, edge-tuft bottom 0.13) so StageScenery's catalog
	# never confuses them with the meadow rocks/tufts.
	_build_edge_dressing(rng, pond_pos)

	# Reference-style props on the skirt ring: wooden fences, torches,
	# mushrooms. Never on the field — they frame the meadow like the
	# reference scene does.
	_build_meadow_props(rng, pond_pos)


## M5: pebbles + short tufts along the terrace edge (called from
## _build_field_dressing). The skirt band just outside the slab gets
## its own dressing, so the seam where the raised field meets the
## lawn reads as a lived-in edge instead of a hard step.
func _build_edge_dressing(rng: RandomNumberGenerator, pond_pos: Vector3) -> void:
	var skirt_top: float = -0.26
	var hw: float = float(cols) * TILE * 0.5 + 1.0
	var hd: float = float(rows) * TILE * 0.5 + 1.0
	# A candidate spot is usable only if it is clear of the stream,
	# the pond, and both NPC plazas.
	var clear_of := func(p: Vector3) -> bool:
		if Vector2(p.x, p.z).distance_to(Vector2(pond_pos.x, pond_pos.z)) < 4.0:
			return false
		if Vector2(p.x, p.z).distance_to(Vector2(_well_pos.x, _well_pos.z)) < 3.5:
			return false
		if Vector2(p.x, p.z).distance_to(Vector2(_merchant_spot.x, _merchant_spot.z)) < 3.5:
			return false
		for sp in _stream_pts:
			if Vector2(p.x - (sp as Vector3).x, p.z - (sp as Vector3).z).length() < 2.2:
				return false
		return true
	var edge_spot := func() -> Vector3:
		for tries in range(30):
			var side: int = rng.randi_range(0, 3)
			var p := Vector3.ZERO
			if side == 0: # north edge
				p = Vector3(rng.randf_range(-hw, hw), 0.0, -(hd + rng.randf_range(0.8, 1.8)))
			elif side == 1: # south edge
				p = Vector3(rng.randf_range(-hw, hw), 0.0, hd + rng.randf_range(0.8, 1.8))
			elif side == 2: # west edge
				p = Vector3(-(hw + rng.randf_range(0.8, 1.8)), 0.0, rng.randf_range(-hd, hd))
			else: # east edge
				p = Vector3(hw + rng.randf_range(0.8, 1.8), 0.0, rng.randf_range(-hd, hd))
			if clear_of.call(p):
				return p
		return Vector3.INF
	# Pebbles: small flattened spheres, grey with per-instance jitter.
	var peb_mesh := SphereMesh.new()
	peb_mesh.radius = 0.22
	peb_mesh.height = 0.44
	var peb_t: Array[Transform3D] = []
	var peb_c: Array = []
	for i in range(42):
		var p: Vector3 = edge_spot.call()
		if p == Vector3.INF:
			continue
		var s: float = rng.randf_range(0.7, 1.5)
		var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		peb_t.append(Transform3D(yaw.scaled(Vector3(s, s * 0.55, s * rng.randf_range(0.8, 1.2))), p + Vector3(0, skirt_top + 0.10 * s, 0)))
		var g: float = rng.randf_range(0.42, 0.62)
		peb_c.append(Color(g, g * 0.98, g * 0.95))
	_add_multimesh(peb_mesh, _vertex_color_material(0.0, 0.95), peb_t, peb_c)
	# Edge tufts: shorter, squatter cones than the meadow tufts
	# (bottom radius 0.13 — a distinct signature for the catalog).
	var etuft_mesh := CylinderMesh.new()
	etuft_mesh.top_radius = 0.0
	etuft_mesh.bottom_radius = 0.13
	etuft_mesh.height = 0.42
	etuft_mesh.radial_segments = 8
	var et_t: Array[Transform3D] = []
	var et_c: Array = []
	for i in range(36):
		var p2: Vector3 = edge_spot.call()
		if p2 == Vector3.INF:
			continue
		var s2: float = rng.randf_range(0.7, 1.2)
		var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.2, 0.2)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		et_t.append(Transform3D(tilt.scaled(Vector3.ONE * s2), p2 + Vector3(0, skirt_top + 0.21 * s2, 0)))
		et_c.append(DesignTokens.TUFT_DARK.lerp(DesignTokens.GRASS, rng.randf_range(0.0, 0.4)))
	_add_multimesh(etuft_mesh, _vertex_color_material(0.0, 0.9), et_t, et_c)


## Adds one box (correct per-face normals) to a SurfaceTool.
func _st_box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z),
		center + Vector3(h.x, h.y, -h.z), center + Vector3(-h.x, h.y, -h.z),
		center + Vector3(-h.x, -h.y, h.z), center + Vector3(h.x, -h.y, h.z),
		center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z),
	]
	# Faces as (a, b, c, d, normal) quads, wound counter-clockwise.
	var faces: Array = [
		[4, 5, 6, 7, Vector3(0, 0, 1)], [1, 0, 3, 2, Vector3(0, 0, -1)],
		[3, 7, 6, 2, Vector3(0, 1, 0)], [0, 1, 5, 4, Vector3(0, -1, 0)],
		[1, 2, 6, 5, Vector3(1, 0, 0)], [0, 4, 7, 3, Vector3(-1, 0, 0)],
	]
	for f in faces:
		var n: Vector3 = f[4]
		for tri in [[f[0], f[1], f[2]], [f[0], f[2], f[3]]]:
			for vi in tri:
				st.set_normal(n)
				st.set_color(col)
				st.add_vertex(c[vi])


## Wooden fences along the field's skirt edges, torches at the
## entrance and field corners, mushrooms scattered on the skirt.
## Cost: 1 fence mesh + 2 torch meshes (matte + glow) + 2 mushroom
## MultiMeshes = 5 draw calls.
func _build_meadow_props(rng: RandomNumberGenerator, pond_pos: Vector3) -> void:
	var skirt_top: float = -0.26
	var hw: float = float(cols) * TILE * 0.5 + 1.0
	var hd: float = float(rows) * TILE * 0.5 + 1.0
	# --- fences: runs hugging the field's skirt edges, plus a run
	# along the stream's east bank (between field and river, like the
	# reference's fences beside the water) ---
	var fst := SurfaceTool.new()
	fst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := DesignTokens.FENCE_WOOD
	var runs: Array = [
		[Vector3(-11.0, skirt_top, hd + 1.6), Vector3(1, 0, 0), 11], # south edge
		[Vector3(-12.0, skirt_top, -hd - 1.6), Vector3(1, 0, 0), 10], # north edge
		[Vector3(hw + 1.6, skirt_top, -6.0), Vector3(0, 0, 1), 5], # east edge
		# M4: stream-bank run shifts west with the field (Stage-1 x
		# is the zero point); the fixed -14.2 stood inside wide fields.
		[Vector3(-14.2 - (hw - 14.0), skirt_top, -1.0), Vector3(0, 0, 1), 5], # stream bank
	]
	for run in runs:
		var start: Vector3 = run[0]
		var dir: Vector3 = run[1]
		var count: int = run[2]
		for i in range(count):
			var base: Vector3 = start + dir * float(i) * 2.0
			var v: float = rng.randf_range(0.92, 1.06)
			var col := Color(clampf(wood.r * v, 0.0, 1.0), clampf(wood.g * v, 0.0, 1.0), clampf(wood.b * v, 0.0, 1.0))
			# Two posts per segment.
			for end in [0.0, 2.0]:
				var pc: Vector3 = base + dir * end + Vector3(0, 0.38, 0)
				_st_box(fst, pc, Vector3(0.12, 0.76, 0.12), col * 0.85)
			# Two rails.
			for rh in [0.30, 0.58]:
				var rc: Vector3 = base + dir * 1.0 + Vector3(0, rh, 0)
				var sz := Vector3(2.0, 0.09, 0.06) if dir.x != 0.0 else Vector3(0.06, 0.09, 2.0)
				_st_box(fst, rc, sz, col)
	# Wooden signpost by the south fence, like the reference's little
	# sign beside the path: a post + a tilted board.
	var sign_c := Vector3(2.0, skirt_top, hd + 1.6)
	_st_box(fst, sign_c + Vector3(0, 0.45, 0), Vector3(0.12, 0.9, 0.12), wood * 0.85)
	_st_box(fst, sign_c + Vector3(0, 0.95, 0), Vector3(0.9, 0.5, 0.06), wood)
	var fence_mat := StandardMaterial3D.new()
	fence_mat.vertex_color_use_as_albedo = true
	fence_mat.metallic = 0.0
	fence_mat.roughness = 0.9
	var fence_mi := MeshInstance3D.new()
	fence_mi.mesh = fst.commit()
	fence_mi.material_override = fence_mat
	fence_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fence_mi)

	# --- torches: flanking the entrance gate + all four field corners ---
	var torches := Node3D.new()
	add_child(torches)
	var ent: Vector3 = path_world[0]
	var torch_spots: Array = [
		ent + Vector3(0, 0.0, 1.7), ent + Vector3(0, 0.0, -1.7),
		Vector3(-hw - 1.2, skirt_top, hd + 1.2), Vector3(hw + 1.2, skirt_top, -hd - 1.2),
		Vector3(-hw - 1.2, skirt_top, -hd - 1.2), Vector3(hw + 1.2, skirt_top, hd + 1.2),
	]
	for spot in torch_spots:
		var post := MeshInstance3D.new()
		var post_mesh := CylinderMesh.new()
		post_mesh.top_radius = 0.07
		post_mesh.bottom_radius = 0.09
		post_mesh.height = 1.3
		post_mesh.radial_segments = 8
		post.mesh = post_mesh
		post.material_override = Tower.make_material(DesignTokens.TRUNK, 0.0, 0.9)
		post.position = spot + Vector3(0, 0.65, 0)
		torches.add_child(post)
		var flame := MeshInstance3D.new()
		var flame_mesh := SphereMesh.new()
		flame_mesh.radius = 0.22
		flame_mesh.height = 0.55
		# 2026-11-30: low segments on purpose. The default 64x32
		# sphere de-indexes to ~12k verts per flame when MeshMerge
		# merges the torches (6 torches = 153k verts, 4.1MB in the
		# baked decor scene). A 0.22-radius flame ball reads the
		# same at game distance with 16x8.
		flame_mesh.radial_segments = 16
		flame_mesh.rings = 8
		flame.mesh = flame_mesh
		# MATTE orange, not emissive: the merge puts emissive parts
		# in the glow group with energy 2.2, which blew the flame
		# out to a white ball under ACES. Matte orange lit by the
		# sun reads as flame; a pale-yellow core gives it a hot
		# center. Both stay in the matte merge group (1 draw call).
		flame.material_override = Tower.make_material(Color(1.0, 0.45, 0.10), 0.0, 0.4, 0.0)
		flame.position = spot + Vector3(0, 1.45, 0)
		flame.scale = Vector3(1.0, 1.3, 1.0)
		torches.add_child(flame)
		var flame_core := MeshInstance3D.new()
		var core_mesh := SphereMesh.new()
		core_mesh.radius = 0.11
		core_mesh.height = 0.28
		core_mesh.radial_segments = 12
		core_mesh.rings = 6
		flame_core.mesh = core_mesh
		flame_core.material_override = Tower.make_material(Color(1.0, 0.85, 0.40), 0.0, 0.4, 0.0)
		flame_core.position = spot + Vector3(0, 1.42, 0)
		flame_core.scale = Vector3(1.0, 1.3, 1.0)
		torches.add_child(flame_core)
	var merged_t: Dictionary = MeshMerge.merge_groups(torches, [], [], Color(1.0, 0.6, 0.2))
	for key in merged_t:
		var tmi: MeshInstance3D = merged_t[key]
		if tmi != null:
			torches.remove_child(tmi)
			add_child(tmi)
	torches.queue_free()

	# --- mushrooms: red caps + cream stems, scattered on the skirt ---
	var cap_mesh := SphereMesh.new()
	cap_mesh.radius = 0.28
	cap_mesh.height = 0.56
	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.09
	stem_mesh.bottom_radius = 0.11
	stem_mesh.height = 0.28
	stem_mesh.radial_segments = 8
	var cap_t: Array[Transform3D] = []
	var stem_t: Array[Transform3D] = []
	for i in range(14):
		var p: Vector3 = _random_meadow_spot(rng, hw, hd, pond_pos)
		var s: float = rng.randf_range(0.8, 1.5)
		cap_t.append(Transform3D(Basis().scaled(Vector3(s, s * 0.55, s)), p + Vector3(0, skirt_top + 0.28 * s, 0)))
		stem_t.append(Transform3D(Basis().scaled(Vector3.ONE * s), p + Vector3(0, skirt_top + 0.14 * s, 0)))
	_add_multimesh(cap_mesh, DesignTokens.mat(DesignTokens.MUSHROOM_RED, 0.0, 0.7), cap_t)
	_add_multimesh(stem_mesh, DesignTokens.mat(DesignTokens.MUSHROOM_STEM, 0.0, 0.8), stem_t)


## Triangle with per-vertex normals (for the carved channel — the
## flat _ribbon_tri leaves every vertex pointing UP, which would
## shade the channel walls as if they were flat ground).
func _channel_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	st.set_normal(na)
	st.set_color(ca)
	st.add_vertex(a)
	st.set_normal(nb)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_normal(nc)
	st.set_color(cc)
	st.add_vertex(c)


## Channel-wall normal at profile point k: the surface tilts with
## the profile slope, so the walls shade differently from the flat
## lawn. `lat` is the ribbon's in-plane lateral unit vector.
func _channel_normal(lat: Vector3, ys: Array, w: float, k: int) -> Vector3:
	var k0: int = maxi(k - 1, 0)
	var k1: int = mini(k + 1, ys.size() - 1)
	var du: float = (STREAM_OFFS[k1] - STREAM_OFFS[k0]) * w
	var slope: float = 0.0
	if absf(du) > 0.001:
		slope = (float(ys[k1]) - float(ys[k0])) / du
	return (Vector3.UP - lat * slope).normalized()


## Height of the carved water surface at cross-section fraction
## `frac` (-1..1, 0 = centerline), piecewise-linear over the
## 5-point profile. Used by the foam ribbons + sparkles so they
## ride the carved surface instead of the old flat y.
func _stream_water_y(frac: float) -> float:
	var f: float = clampf(frac, -1.0, 1.0)
	for k in range(4):
		if f <= STREAM_OFFS[k + 1]:
			var t: float = (f - STREAM_OFFS[k]) / (STREAM_OFFS[k + 1] - STREAM_OFFS[k])
			return lerpf(STREAM_WATER_YS[k], STREAM_WATER_YS[k + 1], t)
	return STREAM_WATER_YS[4]


## Stream: a real winding brook down the skirt's left edge, flowing
## out of the pond — NOT stacked blue blocks. One smooth Catmull-Rom
## spline sampled densely, built as three ribbons on the skirt, clear
## of the field, never a pad/path:
##   1. sand banks — a wider soft ribbon underneath, fading to grass
##      at its edges, so the water sits in a bed, not on flat grass;
##   2. water — semi-transparent sky blue, deep at the banks, bright
##      sunlit in the middle, gentle width variation along its length;
##   3. foam — thin white ribbons hugging both banks + drifting
##      sparkle dots (animated in _process), so it reads as flowing
##      water at a glance.
func _build_stream() -> void:
	# M4: the whole brook shifts west with the field (Stage-1 x is
	# the zero point); otherwise it runs across wide later fields.
	var x_shift: float = -(float(cols) * TILE * 0.5 + 1.0 - 14.0)
	var ctrl: Array = [
		Vector2(-16.5, -6.0), Vector2(-18.5, -2.5), Vector2(-16.8, 1.0),
		Vector2(-18.8, 4.5), Vector2(-17.2, 8.0), Vector2(-15.5, 11.5),
		Vector2(-16.5, 14.5),
	]
	for i in range(ctrl.size()):
		ctrl[i] = Vector2(ctrl[i].x + x_shift, ctrl[i].y)
	# Catmull-Rom sampling: ~10 samples per segment, smooth curves.
	_stream_pts.clear()
	for i in range(ctrl.size() - 1):
		var p0: Vector2 = ctrl[maxi(i - 1, 0)]
		var p1: Vector2 = ctrl[i]
		var p2: Vector2 = ctrl[i + 1]
		var p3: Vector2 = ctrl[mini(i + 2, ctrl.size() - 1)]
		for k in range(10):
			var t: float = float(k) / 10.0
			var t2: float = t * t
			var t3: float = t2 * t
			var x: float = 0.5 * ((2.0 * p1.x) + (-p0.x + p2.x) * t + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2 + (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3)
			var z: float = 0.5 * ((2.0 * p1.y) + (-p0.y + p2.y) * t + (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * t2 + (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * t3)
			# M5: the centerline rides at the carved water's center
			# depth (-0.48), so the drifting sparkles sit ON the
			# water instead of floating 0.28 above it.
			_stream_pts.append(Vector3(x, STREAM_WATER_YS[2], z))
	_stream_pts.append(Vector3(ctrl[ctrl.size() - 1].x, STREAM_WATER_YS[2], ctrl[ctrl.size() - 1].y))
	var n: int = _stream_pts.size()

	# Widths along the spline: gentle variation, wider in the middle.
	# Wide like the reference river (about 2 units across), not a
	# narrow brook — white water needs room to read.
	var widths: Array[float] = []
	for i in range(n):
		widths.append(0.95 + 0.20 * sin(float(i) * 0.35 + 0.8))

	# --- sand banks (under the water, wider, fading to grass) ---
	# 5-point cross-section (outer grass -> sand mix -> sand -> mix ->
	# outer grass): the old 3-point section put a single diagonal
	# crease across each half of the bank, and the color gradient
	# kinked along it — the sawtooth the player saw. Four narrow
	# strips with a smooth gradient have no visible crease. Triangles
	# are wound clockwise viewed from above (see
	# _build_soft_ground_plane).
	# M5: the banks are CARVED, not flat — they dip from the skirt
	# level (-0.25) at the outer edge to -0.50 at the bed, with
	# per-vertex normals tilted to the profile slope, so the channel
	# walls catch the sun. The bed sits just under the water (-0.48)
	# so it reads as a sandy bottom through the semi-transparent
	# water instead of z-fighting with it.
	var bank := SurfaceTool.new()
	bank.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(n - 1):
		var w0: float = widths[i] + 0.55
		var w1: float = widths[i + 1] + 0.55
		var d0: Vector3 = (_stream_pts[i + 1] - _stream_pts[i]).normalized()
		var d1: Vector3 = (_stream_pts[mini(i + 2, n - 1)] - _stream_pts[i]).normalized()
		var n0 := Vector3(-d0.z, 0.0, d0.x)
		var n1v := Vector3(-d1.z, 0.0, d1.x)
		var sand := DesignTokens.SAND
		var grass_edge: Color = DesignTokens.GRASS_OUTER
		var mix_c: Color = grass_edge.lerp(sand, 0.45)
		var offs: Array[float] = [-1.0, -0.55, 0.0, 0.55, 1.0]
		var cols: Array[Color] = [grass_edge, mix_c, sand, mix_c, grass_edge]
		var a_pts: Array[Vector3] = []
		var b_pts: Array[Vector3] = []
		var a_nrm: Array[Vector3] = []
		var b_nrm: Array[Vector3] = []
		for k in range(5):
			a_pts.append(Vector3(_stream_pts[i].x + n0.x * offs[k] * w0, STREAM_BANK_YS[k], _stream_pts[i].z + n0.z * offs[k] * w0))
			b_pts.append(Vector3(_stream_pts[i + 1].x + n1v.x * offs[k] * w1, STREAM_BANK_YS[k], _stream_pts[i + 1].z + n1v.z * offs[k] * w1))
			a_nrm.append(_channel_normal(n0, STREAM_BANK_YS, w0, k))
			b_nrm.append(_channel_normal(n1v, STREAM_BANK_YS, w1, k))
		for k in range(4):
			_channel_tri(bank, a_pts[k + 1], a_pts[k], b_pts[k], cols[k + 1], cols[k], cols[k], a_nrm[k + 1], a_nrm[k], b_nrm[k])
			_channel_tri(bank, a_pts[k + 1], b_pts[k], b_pts[k + 1], cols[k + 1], cols[k], cols[k + 1], a_nrm[k + 1], b_nrm[k], b_nrm[k + 1])
	var bank_mat := StandardMaterial3D.new()
	bank_mat.vertex_color_use_as_albedo = true
	bank_mat.metallic = 0.0
	bank_mat.roughness = 0.95
	bank_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var bank_mi := MeshInstance3D.new()
	bank_mi.mesh = bank.commit()
	bank_mi.material_override = bank_mat
	bank_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bank_mi.name = "StreamBank" # M5: named so StageScenery can find
	# the carved (multi-level) mesh — the old flat-y signature no
	# longer applies.
	add_child(bank_mi)

	# --- water (semi-transparent, deep at banks, bright in middle) ---
	# Same 5-point cross-section as the banks, so the water's color
	# gradient is smooth instead of creased along a diagonal.
	# M5: the water surface itself is carved — edges -0.30, center
	# -0.48 — with tilted normals, so the channel reads as a dip in
	# the ground with light playing across it, not a blue sticker.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(n - 1):
		var d0: Vector3 = (_stream_pts[i + 1] - _stream_pts[i]).normalized()
		var d1: Vector3 = (_stream_pts[mini(i + 2, n - 1)] - _stream_pts[i]).normalized()
		var n0 := Vector3(-d0.z, 0.0, d0.x)
		var n1v := Vector3(-d1.z, 0.0, d1.x)
		var sparkle: float = 0.5 + 0.5 * sin(float(i) * 0.9)
		var mid: Color = DesignTokens.STREAM.lerp(Color(0.65, 0.88, 1.0), 0.5 * sparkle)
		var edge: Color = DesignTokens.STREAM * 0.6
		var mid_mix: Color = edge.lerp(mid, 0.55)
		var offs: Array[float] = [-1.0, -0.55, 0.0, 0.55, 1.0]
		var cols: Array[Color] = [edge, mid_mix, mid, mid_mix, edge]
		var a_pts: Array[Vector3] = []
		var b_pts: Array[Vector3] = []
		var a_nrm: Array[Vector3] = []
		var b_nrm: Array[Vector3] = []
		for k in range(5):
			a_pts.append(Vector3(_stream_pts[i].x + n0.x * offs[k] * widths[i], STREAM_WATER_YS[k], _stream_pts[i].z + n0.z * offs[k] * widths[i]))
			b_pts.append(Vector3(_stream_pts[i + 1].x + n1v.x * offs[k] * widths[i + 1], STREAM_WATER_YS[k], _stream_pts[i + 1].z + n1v.z * offs[k] * widths[i + 1]))
			a_nrm.append(_channel_normal(n0, STREAM_WATER_YS, widths[i], k))
			b_nrm.append(_channel_normal(n1v, STREAM_WATER_YS, widths[i + 1], k))
		for k in range(4):
			_channel_tri(st, a_pts[k + 1], a_pts[k], b_pts[k], cols[k + 1], cols[k], cols[k], a_nrm[k + 1], a_nrm[k], b_nrm[k])
			_channel_tri(st, a_pts[k + 1], b_pts[k], b_pts[k + 1], cols[k + 1], cols[k], cols[k + 1], a_nrm[k + 1], b_nrm[k], b_nrm[k + 1])
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.1
	mat.roughness = 0.12
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.88)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "StreamWater" # M5: named for the StageScenery catalog.
	add_child(mi)

	# --- foam ribbons along both banks (thin white strips) ---
	# M5: the foam rides the carved water surface — each corner's y
	# comes from _stream_water_y at its own cross-section fraction,
	# so the white water hugs the dip instead of floating flat
	# above it (the old single y = -0.185).
	var foam := SurfaceTool.new()
	foam.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(n - 1):
		var d0: Vector3 = (_stream_pts[i + 1] - _stream_pts[i]).normalized()
		var d1: Vector3 = (_stream_pts[mini(i + 2, n - 1)] - _stream_pts[i]).normalized()
		var n0 := Vector3(-d0.z, 0.0, d0.x)
		var n1v := Vector3(-d1.z, 0.0, d1.x)
		for side in [1.0, -1.0]:
			# Wide foam band (the reference river is mostly white
			# water at the banks): from 0.42 inside the edge to just
			# inside the water's edge.
			var w_in0: float = widths[i] - 0.42
			var w_out0: float = widths[i] - 0.06
			var w_in1: float = widths[i + 1] - 0.42
			var w_out1: float = widths[i + 1] - 0.06
			var y_in0: float = _stream_water_y(w_in0 / widths[i]) + 0.015
			var y_out0: float = _stream_water_y(w_out0 / widths[i]) + 0.015
			var y_in1: float = _stream_water_y(w_in1 / widths[i + 1]) + 0.015
			var y_out1: float = _stream_water_y(w_out1 / widths[i + 1]) + 0.015
			var a_in := Vector3(_stream_pts[i].x + n0.x * w_in0 * side, y_in0, _stream_pts[i].z + n0.z * w_in0 * side)
			var a_out := Vector3(_stream_pts[i].x + n0.x * w_out0 * side, y_out0, _stream_pts[i].z + n0.z * w_out0 * side)
			var b_in := Vector3(_stream_pts[i + 1].x + n1v.x * w_in1 * side, y_in1, _stream_pts[i + 1].z + n1v.z * w_in1 * side)
			var b_out := Vector3(_stream_pts[i + 1].x + n1v.x * w_out1 * side, y_out1, _stream_pts[i + 1].z + n1v.z * w_out1 * side)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(a_in)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(b_in)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(b_out)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(a_in)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(b_out)
			foam.set_normal(Vector3.UP)
			foam.set_color(DesignTokens.FOAM)
			foam.add_vertex(a_out)
	# --- center foam streak: a broken white ribbon down the middle
	# (the reference river is white water through the middle, not
	# just at the banks). Width pinches to almost nothing and widens
	# again along the length, so it reads as rapids, not a line. ---
	# M5: rides the carved center depth (-0.48) + 0.015.
	for i in range(n - 1):
		var d0: Vector3 = (_stream_pts[i + 1] - _stream_pts[i]).normalized()
		var d1: Vector3 = (_stream_pts[mini(i + 2, n - 1)] - _stream_pts[i]).normalized()
		var n0 := Vector3(-d0.z, 0.0, d0.x)
		var n1v := Vector3(-d1.z, 0.0, d1.x)
		var y: float = STREAM_WATER_YS[2] + 0.015
		var wc0: float = 0.10 + 0.10 * sin(float(i) * 0.7 + 1.0)
		var wc1: float = 0.10 + 0.10 * sin(float(i + 1) * 0.7 + 1.0)
		var a_l := Vector3(_stream_pts[i].x - n0.x * wc0, y, _stream_pts[i].z - n0.z * wc0)
		var a_r := Vector3(_stream_pts[i].x + n0.x * wc0, y, _stream_pts[i].z + n0.z * wc0)
		var b_l := Vector3(_stream_pts[i + 1].x - n1v.x * wc1, y, _stream_pts[i + 1].z - n1v.z * wc1)
		var b_r := Vector3(_stream_pts[i + 1].x + n1v.x * wc1, y, _stream_pts[i + 1].z + n1v.z * wc1)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(a_l)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(b_l)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(b_r)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(a_l)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(b_r)
		foam.set_normal(Vector3.UP)
		foam.set_color(DesignTokens.FOAM)
		foam.add_vertex(a_r)
	var foam_mat := StandardMaterial3D.new()
	foam_mat.vertex_color_use_as_albedo = true
	foam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	foam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foam_mat.albedo_color = Color(1, 1, 1, 0.85)
	foam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var foam_mi := MeshInstance3D.new()
	foam_mi.mesh = foam.commit()
	foam_mi.material_override = foam_mat
	foam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	foam_mi.name = "StreamFoam" # M5: named for the StageScenery catalog.
	add_child(foam_mi)

	# --- drifting foam sparkles (animated in _process) ---
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.09
	spark_mesh.height = 0.18
	var spark_mat := StandardMaterial3D.new()
	spark_mat.albedo_color = DesignTokens.FOAM
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_stream_mm = MultiMesh.new()
	_stream_mm.transform_format = MultiMesh.TRANSFORM_3D
	_stream_mm.mesh = spark_mesh
	_stream_mm.instance_count = 24
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261128
	for i in range(24):
		_stream_sparkles.append({
			"t": rng.randf(),
			"offset": rng.randf_range(-0.4, 0.4),
			"speed": rng.randf_range(0.008, 0.02),
			"phase": rng.randf_range(0.0, TAU),
		})
	var spark_mmi := MultiMeshInstance3D.new()
	spark_mmi.multimesh = _stream_mm
	spark_mmi.material_override = spark_mat
	spark_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(spark_mmi)


## Per-frame stream sparkle drift: foam dots float downstream along
## the spline and loop back — cheap (24 instance transforms).
func _tick_stream(delta: float) -> void:
	if _stream_mm == null or _stream_pts.is_empty():
		return
	for i in range(_stream_sparkles.size()):
		var s: Dictionary = _stream_sparkles[i]
		var t: float = float(s["t"]) + float(s["speed"]) * delta
		if t > 1.0:
			t -= 1.0
		s["t"] = t
		var f: float = t * float(_stream_pts.size() - 1)
		var idx: int = mini(int(f), _stream_pts.size() - 2)
		var frac: float = f - float(idx)
		var p: Vector3 = (_stream_pts[idx] as Vector3).lerp(_stream_pts[idx + 1] as Vector3, frac)
		var dir: Vector3 = ((_stream_pts[idx + 1] as Vector3) - (_stream_pts[idx] as Vector3)).normalized()
		var perp := Vector3(-dir.z, 0.0, dir.x)
		var bob: float = 0.02 * sin(_bfly_time * 2.0 + float(s["phase"]))
		_stream_mm.set_instance_transform(i, Transform3D(Basis(), p + perp * float(s["offset"]) + Vector3(0, 0.03 + bob, 0)))


## Butterflies: 6 of them, each two flat quads (left/right wing) + a
## tiny body, all in 3 MultiMeshes (3 draw calls total). Wing flap and
## wandering are updated per frame in _tick_butterflies().
func _build_butterflies(rng: RandomNumberGenerator) -> void:
	var wing := QuadMesh.new()
	wing.size = Vector2(0.26, 0.18)
	var wing_mat := StandardMaterial3D.new()
	wing_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wing_mat.vertex_color_use_as_albedo = true
	_bfly_wing_l = MultiMesh.new()
	_bfly_wing_l.transform_format = MultiMesh.TRANSFORM_3D
	_bfly_wing_l.use_colors = true
	_bfly_wing_l.mesh = wing
	_bfly_wing_r = MultiMesh.new()
	_bfly_wing_r.transform_format = MultiMesh.TRANSFORM_3D
	_bfly_wing_r.use_colors = true
	_bfly_wing_r.mesh = wing
	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.05
	body_mesh.height = 0.1
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.15, 0.12, 0.10)
	_bfly_body = MultiMesh.new()
	_bfly_body.transform_format = MultiMesh.TRANSFORM_3D
	_bfly_body.mesh = body_mesh
	var wing_cols: Array = [
		Color(1.0, 1.0, 1.0), Color(1.0, 0.88, 0.45), Color(0.55, 0.75, 1.0),
		Color(0.75, 0.6, 1.0), Color(1.0, 0.65, 0.35), Color(1.0, 1.0, 1.0),
	]
	for i in range(6):
		_bfly_wing_l.instance_count = i + 1
		_bfly_wing_r.instance_count = i + 1
		_bfly_body.instance_count = i + 1
		_bfly_wing_l.set_instance_color(i, wing_cols[i])
		_bfly_wing_r.set_instance_color(i, wing_cols[i])
		_butterflies.append({
			"center": Vector3(rng.randf_range(-20.0, 20.0), rng.randf_range(1.4, 2.4), rng.randf_range(-16.0, 16.0)),
			"radius": rng.randf_range(1.5, 3.5),
			"speed": rng.randf_range(0.25, 0.5),
			"phase": rng.randf_range(0.0, TAU),
		})
	var wl := MultiMeshInstance3D.new()
	wl.multimesh = _bfly_wing_l
	wl.material_override = wing_mat
	wl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wl)
	var wr := MultiMeshInstance3D.new()
	wr.multimesh = _bfly_wing_r
	wr.material_override = wing_mat
	wr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wr)
	var bd := MultiMeshInstance3D.new()
	bd.multimesh = _bfly_body
	bd.material_override = body_mat
	bd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bd)


## Per-frame butterfly motion: each one wanders a small loop over the
## meadow while its wings flap. Cheap: 18 instance transforms.
func _tick_butterflies(delta: float) -> void:
	if _bfly_wing_l == null:
		return
	_bfly_time += delta
	var lay := Basis(Vector3.RIGHT, -PI * 0.5) # quad XY -> flat XZ
	for i in range(_butterflies.size()):
		var b: Dictionary = _butterflies[i]
		var center: Vector3 = b["center"]
		var a: float = float(b["phase"]) + _bfly_time * float(b["speed"])
		var r: float = float(b["radius"])
		var pos := center + Vector3(cos(a) * r, sin(_bfly_time * 0.9 + float(b["phase"])) * 0.35, sin(a) * r * 0.7)
		var fwd := Vector3(-sin(a) * r, 0.0, cos(a) * r * 0.7).normalized()
		var yaw := Basis(Vector3.UP, atan2(fwd.x, fwd.z))
		var flap: float = sin(_bfly_time * 9.0 + float(b["phase"]) * 3.0) * 0.85
		var flap_l := Basis(Vector3.FORWARD, flap)
		var flap_r := Basis(Vector3.FORWARD, -flap)
		var off_l: Vector3 = yaw * flap_l * Vector3(-0.13, 0.0, 0.0)
		var off_r: Vector3 = yaw * flap_r * Vector3(0.13, 0.0, 0.0)
		_bfly_wing_l.set_instance_transform(i, Transform3D(yaw * flap_l * lay, pos + off_l))
		_bfly_wing_r.set_instance_transform(i, Transform3D(yaw * flap_r * lay, pos + off_r))
		_bfly_body.set_instance_transform(i, Transform3D(yaw.scaled(Vector3(0.7, 0.7, 2.4)), pos))


func _build_path_ribbon() -> void:
	# Continuous ribbon along the path centerline: 3 vertices per point
	# (left edge / center / right edge), mitered joins at the 90-degree
	# turns, subtle width variation, vertex-color dirt variation along
	# its length, and edges tinted toward grass so the road blends
	# softly into the meadow. Rounded end caps at both ends. One mesh,
	# one draw call — and it replaces 49 separate tile meshes.
	# One mesh for ALL entrance routes (M4): every route is drawn
	# into the same SurfaceTool, so multi-entrance stages still cost
	# a single draw call for the road.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for pi in range(path_worlds.size()):
		var pts: Array[Vector3] = []
		for w in path_worlds[pi]:
			pts.append(Vector3(w.x, 0.12, w.z))
		_add_path_ribbon(st, pts, 20261126 + pi * 101)
	var ribbon_mat := StandardMaterial3D.new()
	ribbon_mat.vertex_color_use_as_albedo = true
	ribbon_mat.metallic = 0.0
	ribbon_mat.roughness = 0.95
	ribbon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if prototype_mode != PROTO_OFF:
		# Stage 1 prototype: dirt-road texture sampled from the
		# reference's warm dirt (forensics median #DE9E51; tile = 2
		# world units along the path). Vertex colors are NOT multiplied in
		# (the theme retint's dark dirt colors would double-darken
		# the texture to rust — the retint rebuilds the COLOR array
		# but it is ignored with vertex_color_use_as_albedo off).
		# Cost: the soft grass-tinted edge fade is lost; the ribbon
		# edge is the texture edge instead.
		ribbon_mat.vertex_color_use_as_albedo = false
		ribbon_mat.albedo_texture = load("res://assets/art/stage1/dirt-road.png")
	var ribbon := MeshInstance3D.new()
	ribbon.mesh = st.commit()
	ribbon.material_override = ribbon_mat
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ribbon)


## One entrance route's ribbon, appended to the shared SurfaceTool.
func _add_path_ribbon(st: SurfaceTool, pts: Array[Vector3], seed: int) -> void:
	var n: int = pts.size()
	if n < 2:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# Per-point colors: dirt with subtle length variation; edges are
	# tinted toward grass for a soft blend.
	var center_cols: Array[Color] = []
	var edge_cols: Array[Color] = []
	for i in n:
		var v: float = clampf(0.92 + 0.08 * sin(float(i) * 0.9 + 0.4) + rng.randf_range(-0.03, 0.03), 0.88, 1.0)
		var dirt_c := Color(DesignTokens.DIRT.r * v, DesignTokens.DIRT.g * v, DesignTokens.DIRT.b * v)
		center_cols.append(dirt_c)
		edge_cols.append(dirt_c.lerp(DesignTokens.GRASS, 0.6)) # soft edge
	# Distance along the centerline (for the dirt texture's U: one
	# tile per 2 world units). V runs 0 (left edge) - 0.5 (center) -
	# 1 (right edge) across the ribbon.
	var dists: Array[float] = [0.0]
	for i in range(1, n):
		dists.append(dists[i - 1] + pts[i].distance_to(pts[i - 1]))
	var u_left: Array[Vector2] = []
	var u_center: Array[Vector2] = []
	var u_right: Array[Vector2] = []
	for i in n:
		var uu: float = dists[i] / 2.0
		u_left.append(Vector2(uu, 0.0))
		u_center.append(Vector2(uu, 0.5))
		u_right.append(Vector2(uu, 1.0))
	# Mitered cross-sections.
	var lefts: Array[Vector3] = []
	var centers: Array[Vector3] = []
	var rights: Array[Vector3] = []
	for i in n:
		var dir_in: Vector3
		var dir_out: Vector3
		if i == 0:
			dir_in = (pts[1] - pts[0]).normalized()
			dir_out = dir_in
		elif i == n - 1:
			dir_out = (pts[n - 1] - pts[n - 2]).normalized()
			dir_in = dir_out
		else:
			dir_in = (pts[i] - pts[i - 1]).normalized()
			dir_out = (pts[i + 1] - pts[i]).normalized()
		var n_in := Vector3(-dir_in.z, 0.0, dir_in.x)
		var n_out := Vector3(-dir_out.z, 0.0, dir_out.x)
		var miter: Vector3 = (n_in + n_out).normalized()
		var mscale: float = clampf(1.0 / maxf(0.5, miter.dot(n_out)), 1.0, 2.0)
		var half_w: float = 0.95 * (1.0 + 0.05 * sin(float(i) * 1.3 + 0.7)) * mscale
		centers.append(pts[i])
		lefts.append(pts[i] + miter * half_w)
		rights.append(pts[i] - miter * half_w)
	for i in range(n - 1):
		# Left quad (edge-center strip).
		_ribbon_tri(st, lefts[i], centers[i], lefts[i + 1], edge_cols[i], center_cols[i], edge_cols[i + 1], u_left[i], u_center[i], u_left[i + 1])
		_ribbon_tri(st, centers[i], centers[i + 1], lefts[i + 1], center_cols[i], center_cols[i + 1], edge_cols[i + 1], u_center[i], u_center[i + 1], u_left[i + 1])
		# Right quad (center-edge strip).
		_ribbon_tri(st, centers[i], rights[i], centers[i + 1], center_cols[i], edge_cols[i], center_cols[i + 1], u_center[i], u_right[i], u_center[i + 1])
		_ribbon_tri(st, rights[i], rights[i + 1], centers[i + 1], edge_cols[i], edge_cols[i + 1], center_cols[i + 1], u_right[i], u_right[i + 1], u_center[i + 1])
	# Rounded end caps: half-disc fans at the entrance and the core.
	var cap_steps := 6
	for end in [0, 1]:
		var ci: int = 0 if end == 0 else n - 1
		var dir: Vector3
		if end == 0:
			dir = (pts[1] - pts[0]).normalized()
		else:
			dir = (pts[n - 1] - pts[n - 2]).normalized()
		var outward: Vector3 = -dir if end == 0 else dir
		var perp := Vector3(-dir.z, 0.0, dir.x)
		var radius: float = 0.95 * (1.0 + 0.05 * sin(float(ci) * 1.3 + 0.7))
		var arc: Array[Vector3] = []
		for k in range(cap_steps + 1):
			var a: float = -PI * 0.5 + PI * float(k) / float(cap_steps)
			arc.append(centers[ci] + outward * cos(a) * radius + perp * sin(a) * radius)
		for k in range(cap_steps):
			var av: float = -PI * 0.5 + PI * float(k) / float(cap_steps)
			var bv: float = -PI * 0.5 + PI * float(k + 1) / float(cap_steps)
			var uc: float = dists[ci] / 2.0
			_ribbon_tri(st, centers[ci], arc[k], arc[k + 1], center_cols[ci], edge_cols[ci], edge_cols[ci],
				Vector2(uc, 0.5), Vector2(uc + cos(av) * radius / 2.0, 0.5 + 0.5 * sin(av)), Vector2(uc + cos(bv) * radius / 2.0, 0.5 + 0.5 * sin(bv)))


func _ribbon_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color, uva: Vector2 = Vector2.ZERO, uvb: Vector2 = Vector2.ZERO, uvc: Vector2 = Vector2.ZERO) -> void:
	st.set_color(ca)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_color(cb)
	st.set_uv(uvb)
	st.add_vertex(b)
	st.set_color(cc)
	st.set_uv(uvc)
	st.add_vertex(c)


func _add_multimesh(mesh: Mesh, material: Material, transforms: Array[Transform3D], colors: Array = []) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	if not colors.is_empty():
		# Per-instance colors ride in COLOR (needs a vertex-color
		# material to multiply the albedo); one draw call either way.
		# NOTE: use_colors must be set BEFORE instance_count —
		# setting it after is rejected and the colors stay white.
		mm.use_colors = true
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		if not colors.is_empty() and i < colors.size():
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


## Vertex-color material (white albedo) for colored MultiMeshes.
func _vertex_color_material(metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color.WHITE
	m.metallic = metallic
	m.roughness = roughness
	return m


func _build_obstacle(kind: String, pos: Vector3, parent: Node3D) -> void:
	match kind:
		"tree":
			var trunk: MeshInstance3D = MeshInstance3D.new()
			var trunk_mesh: CylinderMesh = CylinderMesh.new()
			trunk_mesh.top_radius = 0.18
			trunk_mesh.bottom_radius = 0.25
			trunk_mesh.height = 0.9
			trunk.mesh = trunk_mesh
			trunk.material_override = Tower.make_material(DesignTokens.TRUNK, 0.0, 0.9)
			trunk.position = pos + Vector3(0, 0.45, 0)
			parent.add_child(trunk)
			var canopy: MeshInstance3D = MeshInstance3D.new()
			var canopy_mesh: SphereMesh = SphereMesh.new()
			canopy_mesh.radius = 0.7
			canopy_mesh.height = 1.4
			canopy.mesh = canopy_mesh
			canopy.material_override = Tower.make_material(DesignTokens.CANOPY, 0.0, 0.9)
			canopy.position = pos + Vector3(0, 1.3, 0)
			parent.add_child(canopy)
		"rock":
			var rock: MeshInstance3D = MeshInstance3D.new()
			var rock_mesh: SphereMesh = SphereMesh.new()
			rock_mesh.radius = 0.65
			rock_mesh.height = 1.0
			rock.mesh = rock_mesh
			rock.material_override = Tower.make_material(DesignTokens.ROCK, 0.0, 0.95)
			rock.position = pos + Vector3(0, 0.4, 0)
			rock.scale = Vector3(1.2, 0.8, 1.0)
			parent.add_child(rock)
		"pit":
			var pit: MeshInstance3D = MeshInstance3D.new()
			var pit_mesh: CylinderMesh = CylinderMesh.new()
			pit_mesh.top_radius = 0.75
			pit_mesh.bottom_radius = 0.5
			pit_mesh.height = 0.2
			pit.mesh = pit_mesh
			pit.material_override = Tower.make_material(Color(0.08, 0.07, 0.07), 0.0, 1.0)
			pit.position = pos + Vector3(0, 0.02, 0)
			parent.add_child(pit)
			# Stone rim so the pit reads as a deliberate hole, not a
			# black rendering blob: a flat torus hugging its edge.
			var rim: MeshInstance3D = MeshInstance3D.new()
			var rim_mesh: TorusMesh = TorusMesh.new()
			rim_mesh.inner_radius = 0.72
			rim_mesh.outer_radius = 0.98
			rim.mesh = rim_mesh
			rim.material_override = Tower.make_material(DesignTokens.STONE_DARK, 0.0, 0.9)
			rim.position = pos + Vector3(0, 0.06, 0)
			parent.add_child(rim)
		_:
			var block: MeshInstance3D = MeshInstance3D.new()
			var block_mesh: BoxMesh = BoxMesh.new()
			block_mesh.size = Vector3(1.0, 1.0, 1.0)
			block.mesh = block_mesh
			block.material_override = Tower.make_material(DesignTokens.STONE_DARK, 0.0, 0.9)
			block.position = pos + Vector3(0, 0.5, 0)
			parent.add_child(block)


# ---------------------------------------------------------------- camera

## ---- 3D NPCs: Well of Desire + Dark Merchant (2026-11-25) ----
## Both are real objects in the map, built from primitives and merged
## (MeshMerge: 1 matte + 1 glow draw each, + 1 Label3D each).
## The well is permanent; the merchant slides in/out and is only
## clickable while present. Neither opens a panel by itself.

## One primitive part under `parent` (merged later by the caller).
func _npc_part(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _npc_cyl(top_r: float, bot_r: float, height: float, mat: Material, pos: Vector3, parent: Node3D, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bot_r
	m.height = height
	m.radial_segments = 20
	return _npc_part(m, mat, pos, parent, rot, scl)


func _npc_box(size: Vector3, mat: Material, pos: Vector3, parent: Node3D, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _npc_part(m, mat, pos, parent, rot)


func _npc_sphere(radius: float, mat: Material, pos: Vector3, parent: Node3D, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 16
	m.rings = 8
	return _npc_part(m, mat, pos, parent, Vector3.ZERO, scl)


func _npc_label(text: String, color: Color, pos: Vector3, parent: Node3D) -> Label3D:
	var l := Label3D.new()
	l.font = FONT_KR
	l.text = text
	l.font_size = 64
	l.pixel_size = 0.012
	l.modulate = color
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.position = pos
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(l)
	return l


## Permanent well on the skirt, SW of the entrance pond: stone base,
## glowing ether water, wooden posts + gabled roof, hanging bucket.
## M5: the well now sits on a proper stone PLAZA (two-tone disc, so
## it reads as a place, not a stray prop) with a lantern post, a
## signpost pointing at the field, and a pulsing ether glow ring —
## first-time players must notice it without a tutorial. The plaza,
## lantern, and signpost merge into the well's matte/glow meshes
## (0 extra draws); the ring stays its own node so it can pulse,
## and the lantern light is a real (shadowless) OmniLight.
func _build_well() -> void:
	var root := Node3D.new()
	root.position = _well_pos
	add_child(root)
	_well_node = root
	var stone := Tower.make_material(Color(0.45, 0.44, 0.46), 0.1, 0.9)
	var stone_dark := Tower.make_material(Color(0.34, 0.33, 0.35), 0.1, 0.9)
	var wood := Tower.make_material(DesignTokens.TRUNK, 0.1, 0.85)
	var wood_dark := Tower.make_material(Color(0.32, 0.21, 0.11), 0.1, 0.85)
	var water_mat := Tower.make_material(DesignTokens.ETHER, 0.0, 0.25, 1.6)
	var lamp_mat := Tower.make_material(Color(1.0, 0.65, 0.2), 0.0, 0.4, 2.2)
	# Stone plaza: two-tone disc the well sits in (outer dark ring,
	# inner lighter slab — the well base sinks a finger's width
	# into it, which reads as seated, not floating).
	_npc_cyl(2.6, 2.7, 0.06, stone_dark, Vector3(0, 0.04, 0), root)
	_npc_cyl(2.35, 2.35, 0.06, stone, Vector3(0, 0.07, 0), root)
	_npc_cyl(1.05, 1.15, 0.55, stone, Vector3(0, 0.28, 0), root)
	var rim := TorusMesh.new()
	rim.inner_radius = 0.92
	rim.outer_radius = 1.15
	_npc_part(rim, stone_dark, Vector3(0, 0.55, 0), root)
	_npc_cyl(0.9, 0.9, 0.06, water_mat, Vector3(0, 0.42, 0), root)
	_npc_cyl(0.09, 0.09, 1.35, wood, Vector3(-0.95, 1.2, 0), root)
	_npc_cyl(0.09, 0.09, 1.35, wood, Vector3(0.95, 1.2, 0), root)
	# Gabled roof: two sloped panels, ridge along X.
	_npc_box(Vector3(2.7, 0.09, 1.05), wood_dark, Vector3(0, 1.9, 0.42), root, Vector3(0.6, 0, 0))
	_npc_box(Vector3(2.7, 0.09, 1.05), wood_dark, Vector3(0, 1.9, -0.42), root, Vector3(-0.6, 0, 0))
	_npc_box(Vector3(2.8, 0.1, 0.18), wood, Vector3(0, 2.12, 0), root)
	# Crossbeam + rope + hanging bucket.
	_npc_box(Vector3(2.0, 0.09, 0.09), wood, Vector3(0, 1.72, 0), root)
	_npc_cyl(0.025, 0.025, 0.55, wood_dark, Vector3(0, 1.42, 0), root)
	_npc_cyl(0.24, 0.19, 0.32, wood, Vector3(0, 1.12, 0), root)
	# Lantern post on the plaza's field-side edge, warm glass.
	_npc_cyl(0.06, 0.07, 1.7, wood_dark, Vector3(2.0, 1.0, 1.1), root)
	_npc_box(Vector3(0.24, 0.32, 0.24), wood_dark, Vector3(2.0, 1.95, 1.1), root)
	_npc_sphere(0.1, lamp_mat, Vector3(2.0, 1.95, 1.1), root)
	# Signpost on the opposite edge, board angled toward the field.
	_npc_cyl(0.06, 0.07, 1.1, wood_dark, Vector3(-2.0, 0.7, 1.2), root)
	_npc_box(Vector3(0.9, 0.45, 0.06), wood, Vector3(-2.0, 1.25, 1.2), root, Vector3(0, -0.6, 0))
	_npc_label("욕망의 우물", DesignTokens.ETHER_LIGHT, Vector3(0, 2.6, 0), root)
	# Merge: matte + glow (water, lantern glass). Label stays its own node.
	MeshMerge.merge_groups(root, [], [], DesignTokens.ETHER)
	# Pulsing glow ring (own node — the merge would freeze it) +
	# warm lantern light (shadowless OmniLight, no draw calls).
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 2.05
	torus.outer_radius = 2.35
	ring.mesh = torus
	_well_ring_mat = StandardMaterial3D.new()
	_well_ring_mat.albedo_color = Color(DesignTokens.ETHER_LIGHT, 0.55)
	_well_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_well_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = _well_ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(0, 0.12, 0)
	root.add_child(ring)
	_well_ring = ring
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.72, 0.38)
	lamp.light_energy = 0.6
	lamp.omni_range = 6.0
	lamp.shadow_enabled = false
	lamp.position = Vector3(2.0, 2.1, 1.1)
	root.add_child(lamp)


## M5 permanent merchant stall: the ONE fixed spot the merchant
## always slides to. An empty market stall — stone pad, striped
## awning on four posts, counter with crates + sacks, a lantern,
## and a pulsing amber glow ring — so the spot reads as "someone
## trades here" even while he is away. The merchant himself stands
## in front of it (his own cart sits behind-left of him, the stall
## counter behind-right, so nothing overlaps). Built facing -Z
## (look_at the field center), like the merchant.
func _build_merchant_stall() -> void:
	var root := Node3D.new()
	root.position = _merchant_spot
	add_child(root)
	_merchant_stall = root
	var stone := Tower.make_material(Color(0.45, 0.44, 0.46), 0.1, 0.9)
	var stone_dark := Tower.make_material(Color(0.34, 0.33, 0.35), 0.1, 0.9)
	var wood := Tower.make_material(DesignTokens.TRUNK, 0.1, 0.85)
	var wood_dark := Tower.make_material(Color(0.32, 0.21, 0.11), 0.1, 0.85)
	var cloth := Tower.make_material(Color(0.45, 0.12, 0.28), 0.0, 0.85) # deep merchant red
	var cloth_dark := Tower.make_material(Color(0.30, 0.08, 0.20), 0.0, 0.9)
	var brass := Tower.make_material(DesignTokens.BRASS, 0.8, 0.35)
	var sack := Tower.make_material(Color(0.55, 0.45, 0.28), 0.0, 0.95)
	var lamp_mat := Tower.make_material(Color(1.0, 0.65, 0.2), 0.0, 0.4, 2.2)
	# Stone pad (two-tone, like the well plaza).
	_npc_cyl(2.6, 2.7, 0.06, stone_dark, Vector3(0, 0.04, 0), root)
	_npc_cyl(2.35, 2.35, 0.06, stone, Vector3(0, 0.07, 0), root)
	# Counter behind the merchant's standing point (local +Z is his
	# back — he faces -Z toward the field) + crates + a sack.
	_npc_box(Vector3(1.6, 0.5, 0.7), wood, Vector3(0.9, 0.35, 1.3), root)
	_npc_box(Vector3(1.7, 0.08, 0.8), wood_dark, Vector3(0.9, 0.64, 1.3), root)
	_npc_box(Vector3(0.45, 0.45, 0.45), wood, Vector3(0.5, 0.9, 1.3), root)
	_npc_box(Vector3(0.4, 0.4, 0.4), wood_dark, Vector3(1.35, 0.88, 1.3), root)
	_npc_sphere(0.3, sack, Vector3(-0.9, 0.32, 1.5), root, Vector3(1.0, 0.7, 1.0))
	# Awning: four posts + two sloped cloth panels, ridge along X.
	# Posts sit at x ±1.7 so the merchant's own cart (x -1.5..-0.4)
	# never touches one.
	for px in [-1.7, 1.7]:
		for pz in [0.5, 1.9]:
			_npc_cyl(0.06, 0.06, 1.9, wood_dark, Vector3(px, 1.0, pz), root)
	_npc_box(Vector3(3.8, 0.08, 1.15), cloth, Vector3(0, 2.1, 0.85), root, Vector3(0.55, 0, 0))
	_npc_box(Vector3(3.8, 0.08, 1.15), cloth_dark, Vector3(0, 2.1, 1.55), root, Vector3(-0.55, 0, 0))
	_npc_box(Vector3(3.9, 0.09, 0.16), brass, Vector3(0, 2.32, 1.2), root)
	# Lantern on the left front post + hanging sign on the right one
	# (a plain board — the shape marks the stall; the merchant's own
	# label names him when he arrives).
	_npc_box(Vector3(0.22, 0.3, 0.22), brass, Vector3(-1.7, 2.0, 0.5), root)
	_npc_sphere(0.1, lamp_mat, Vector3(-1.7, 2.0, 0.5), root)
	_npc_cyl(0.04, 0.04, 0.5, wood_dark, Vector3(1.7, 1.75, 0.5), root)
	_npc_box(Vector3(0.5, 0.35, 0.05), wood, Vector3(1.7, 1.45, 0.5), root)
	root.look_at(Vector3(0.0, _merchant_spot.y, 0.0), Vector3.UP)
	MeshMerge.merge_groups(root, [], [], Color(1.0, 0.65, 0.2))
	# Pulsing amber glow ring + warm lantern light (same pattern as
	# the well: ring stays its own node so it can pulse).
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 2.05
	torus.outer_radius = 2.35
	ring.mesh = torus
	_merchant_ring_mat = StandardMaterial3D.new()
	_merchant_ring_mat.albedo_color = Color(1.0, 0.72, 0.25, 0.55)
	_merchant_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_merchant_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = _merchant_ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(0, 0.12, 0)
	root.add_child(ring)
	_merchant_ring = ring
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.72, 0.38)
	lamp.light_energy = 0.6
	lamp.omni_range = 6.0
	lamp.shadow_enabled = false
	lamp.position = Vector3(-1.7, 2.1, 0.5)
	root.add_child(lamp)


## Hooded merchant with a lantern and a goods cart behind him.
## Built facing -Z (Godot forward), so look_at() faces the field.
func _build_merchant() -> void:
	var root := Node3D.new()
	root.visible = false
	add_child(root)
	_merchant_root = root
	var body := Node3D.new()
	root.add_child(body)
	_merchant_body = body
	var cloak := Tower.make_material(Color(0.10, 0.07, 0.16), 0.0, 0.9)
	var cloak_dark := Tower.make_material(Color(0.05, 0.04, 0.09), 0.0, 0.95)
	var face := Tower.make_material(Color(0.02, 0.02, 0.03), 0.0, 1.0)
	var brass := Tower.make_material(DesignTokens.BRASS, 0.8, 0.35)
	var brass_dark := Tower.make_material(DesignTokens.BRASS_DARK, 0.6, 0.5)
	var wood := Tower.make_material(DesignTokens.TRUNK, 0.1, 0.85)
	var sack := Tower.make_material(Color(0.55, 0.45, 0.28), 0.0, 0.95)
	var eye_mat := Tower.make_material(Color(1.0, 0.65, 0.2), 0.0, 0.4, 2.5)
	var lamp_mat := Tower.make_material(Color(1.0, 0.65, 0.2), 0.0, 0.4, 2.2)
	# Cloak: long cone + flared hem.
	_npc_cyl(0.16, 0.6, 1.5, cloak, Vector3(0, 0.75, 0), body)
	_npc_cyl(0.55, 0.68, 0.25, cloak_dark, Vector3(0, 0.12, 0), body)
	# Hood + shadowed face + glowing eyes (the only visible face).
	_npc_sphere(0.34, cloak, Vector3(0, 1.62, 0), body, Vector3(1.0, 0.95, 1.0))
	_npc_sphere(0.24, face, Vector3(0, 1.56, -0.12), body, Vector3(1.0, 0.85, 0.7))
	_npc_sphere(0.045, eye_mat, Vector3(-0.09, 1.6, -0.3), body)
	_npc_sphere(0.045, eye_mat, Vector3(0.09, 1.6, -0.3), body)
	# Brass clasp at the chest.
	_npc_sphere(0.07, brass, Vector3(0, 1.12, -0.5), body)
	# Lantern on a short pole at his side.
	_npc_cyl(0.03, 0.03, 0.9, wood, Vector3(0.62, 0.75, -0.15), body)
	_npc_box(Vector3(0.22, 0.3, 0.22), brass_dark, Vector3(0.62, 1.28, -0.15), body)
	_npc_sphere(0.09, lamp_mat, Vector3(0.62, 1.28, -0.15), body)
	# Goods cart behind him: wooden box, two wheels, two sacks.
	_npc_box(Vector3(1.1, 0.45, 0.65), wood, Vector3(-0.95, 0.45, 0.55), body)
	_npc_cyl(0.28, 0.28, 0.08, wood, Vector3(-0.95, 0.28, 0.17), body, Vector3(PI / 2.0, 0, 0))
	_npc_cyl(0.28, 0.28, 0.08, wood, Vector3(-0.95, 0.28, 0.93), body, Vector3(PI / 2.0, 0, 0))
	_npc_sphere(0.3, sack, Vector3(-1.15, 0.78, 0.55), body, Vector3(1.0, 0.7, 1.0))
	_npc_sphere(0.28, sack, Vector3(-0.75, 0.8, 0.5), body, Vector3(1.0, 0.7, 1.0))
	_npc_label("어둠의 상인", DesignTokens.BRASS_LIGHT, Vector3(0, 2.5, 0), root)
	MeshMerge.merge_groups(body, [], [], Color(1.0, 0.65, 0.2))


## Merchant slide-in: glides to the FIXED stall spot from the map
## edge (smoothstep, 1.2s). M5: no more random skirt spots — he
## always comes to the same stall, so the player learns where to
## look. Laugh SFX plays on arrival ONLY; the shop panel NEVER
## opens by itself.
func _merchant_arrive() -> void:
	if _merchant_state != 0 or _merchant_root == null:
		return
	var spot: Vector3 = _merchant_spot
	var dir: Vector3 = spot - Vector3(0.0, spot.y, 0.0)
	dir.y = 0.0
	dir = dir.normalized()
	_merchant_from = spot + dir * 13.0
	_merchant_to = spot
	_merchant_root.position = _merchant_from
	_merchant_root.look_at(Vector3(0.0, _merchant_from.y, 0.0), Vector3.UP)
	_merchant_root.visible = true
	_merchant_state = 1
	_merchant_t = 0.0
	sound.play("merchant_laugh")


## Merchant slide-out: glides back toward the edge he came from.
## Also closes the shop panel (he is gone — nothing to buy).
func _merchant_leave() -> void:
	if _merchant_state == 0 or _merchant_state == 3 or _merchant_root == null:
		return
	_merchant_from = _merchant_root.position
	var dir: Vector3 = _merchant_to - Vector3(0.0, _merchant_to.y, 0.0)
	dir.y = 0.0
	dir = dir.normalized()
	_merchant_to = _merchant_to + dir * 13.0
	_merchant_state = 3
	_merchant_t = 0.0
	if _merchant_panel != null:
		_merchant_panel.visible = false


func _tick_merchant(delta: float) -> void:
	if _merchant_state == 1 or _merchant_state == 3:
		_merchant_t += delta / MERCHANT_SLIDE_SECONDS
		var k: float = clampf(_merchant_t, 0.0, 1.0)
		var s: float = k * k * (3.0 - 2.0 * k) # smoothstep ease
		_merchant_root.position = _merchant_from.lerp(_merchant_to, s)
		if _merchant_t >= 1.0:
			if _merchant_state == 1:
				_merchant_state = 2
			else:
				_merchant_state = 0
				_merchant_root.visible = false
	if _merchant_state == 2 and _merchant_body != null:
		_merchant_bob_t += delta
		_merchant_body.position.y = 0.04 * sin(_merchant_bob_t * 2.0)


## M5: slow pulse on both NPC glow rings (scale + alpha), so the
## well plaza and the merchant stall keep catching the eye without
## a tutorial. Cheap: two node scales + two material alphas.
func _tick_npc_markers(delta: float) -> void:
	_npc_pulse_t += delta
	var k: float = 0.5 + 0.5 * sin(_npc_pulse_t * 2.0)
	var s: float = 1.0 + 0.05 * sin(_npc_pulse_t * 2.0)
	if _well_ring != null and is_instance_valid(_well_ring):
		_well_ring.scale = Vector3(s, 1.0, s)
		if _well_ring_mat != null:
			var c: Color = _well_ring_mat.albedo_color
			c.a = 0.4 + 0.25 * k
			_well_ring_mat.albedo_color = c
	if _merchant_ring != null and is_instance_valid(_merchant_ring):
		_merchant_ring.scale = Vector3(s, 1.0, s)
		if _merchant_ring_mat != null:
			var c2: Color = _merchant_ring_mat.albedo_color
			c2.a = 0.4 + 0.25 * k
			_merchant_ring_mat.albedo_color = c2


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = ortho_size
	camera.far = 200.0
	add_child(camera)
	# Start framed on the main entrance.
	var ent: Vector3 = path_world[0]
	var center: Vector3 = Vector3.ZERO
	cam_target = ent.lerp(center, 0.35)
	_update_camera()


func _update_camera() -> void:
	var offset: Vector3 = Vector3(1.0, 1.25, 1.0).normalized() * 40.0
	camera.global_position = cam_target + offset
	camera.look_at(cam_target, Vector3.UP)
	camera.size = ortho_size


## Stage 1 prototype, backdrop mode: the cropped reference image on
## a camera-facing plane behind the 3D scene. Fit-width framing: the
## image fills the viewport width (1489 image px -> 1280 screen px)
## and centers vertically, leaving ~123px sky bands top/bottom
## (image aspect 2.70 vs viewport 1.78). The camera lock in _ready
## (ortho 28.88, target (-0.70, 2.31, -2.19)) is derived from the
## affine fit so the 3D ribbon projects onto the painted road:
## horizontal: 720/ortho = (1280/1489)*s; vertical: the target's
## up-screen component t_u satisfies 360 + (720/ortho)*t_u =
## 123.15 + 0.8596*oy. If the fit numbers change, this lock must be
## re-derived (the shot test prints the projected ribbon polyline
## for the overlay check).
func _build_prototype_backdrop() -> void:
	var tex: Texture2D = load("res://assets/art/stage1/reference-ground-cropped.jpg")
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.disable_fog = true
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	var aspect: float = 1280.0 / 720.0
	qm.size = Vector2(ortho_size * aspect, ortho_size * aspect / (proto_img_size.x / proto_img_size.y))
	quad.mesh = qm
	quad.material_override = mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.add_child(quad)
	# 60 units in front of the camera: behind the ground (~40) and
	# inside the far plane (200); ortho size is distance-independent.
	quad.position = Vector3(0, 0, -60)
	_proto_backdrop = quad


func _clamp_camera() -> void:
	# Tight pan limits (field half-size + 2): the camera can look
	# just past the field edge, not wander into empty lawn.
	var half_w: float = float(cols) * TILE * 0.5 + 2.0
	var half_h: float = float(rows) * TILE * 0.5 + 2.0
	cam_target.x = clampf(cam_target.x, -half_w, half_w)
	cam_target.z = clampf(cam_target.z, -half_h, half_h)

# ---------------------------------------------------------------- HUD
## HUD text size (2026-11-30 shrink): the top/bottom bars use 14px
## instead of the default 16 — ~12% smaller, still readable and
## touch-friendly. Panels (selection / merchant / well / picker)
## keep 16; only the always-visible bars shrink.
const HUD_FONT_SIZE: int = 14


func _make_button(text: String, primary: bool = false, font_size: int = 16) -> Button:
	var b: Button = Button.new()
	b.add_theme_font_override("font", FONT_KR)
	if font_size != 16:
		b.add_theme_font_size_override("font_size", font_size)
	if primary:
		DesignTokens.style_button_primary(b)
	else:
		DesignTokens.style_button_secondary(b)
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b


## Round icon button (2026-11-27, settings gear emblem): the same
## whole-icon click target as the lobby's _make_icon_button — a plain
## Control root sized to the icon, the TextureRect visual only
## (mouse-ignore), and ONE transparent Button over the entire rect,
## added last so it draws (and picks) on top. NOT a TextureButton:
## its minimum size is its 500px texture and it would blow the 44px
## top bar up. Hover/press feel: battle buttons have no sink/spring
## wiring, so the icon brightens on hover and dims while held
## (modulate only — the click itself is unchanged).
func _make_icon_button(tex_path: String, tooltip_text: String, on_pressed: Callable, icon_size: float = 36.0) -> Control:
	var root := Control.new()
	root.custom_minimum_size = Vector2(icon_size, icon_size)
	root.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var icon := TextureRect.new()
	if ResourceLoader.exists(tex_path):
		icon.texture = load(tex_path) as Texture2D
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(icon)
	var btn := Button.new()
	var empty_sb := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)
	btn.add_theme_stylebox_override("focus", empty_sb)
	btn.add_theme_stylebox_override("disabled", empty_sb)
	btn.tooltip_text = tooltip_text
	btn.focus_mode = Control.FOCUS_NONE
	root.add_child(btn)
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(on_pressed)
	btn.mouse_entered.connect(func() -> void: icon.modulate = Color(1.15, 1.12, 1.05))
	btn.mouse_exited.connect(func() -> void: icon.modulate = Color.WHITE)
	btn.button_down.connect(func() -> void: icon.modulate = Color(0.85, 0.85, 0.85))
	btn.button_up.connect(func() -> void: icon.modulate = Color(1.15, 1.12, 1.05))
	return root


## Drawn-icon button (HUD rework 2026-11-30, speed controls): the same
## whole-icon click target as _make_icon_button, but the visual is a
## HudIcon (procedurally drawn pause/play/ff glyph) instead of a
## texture — the Korean font has no ▶ ⏸ ⏩ glyphs. The HudIcon node
## is stored in the root's "icon" meta so _sync_speed_buttons can
## recolor it for the active state. Active = brass icon + brass
## outline; idle = primary icon, no outline.
func _make_speed_button(kind: String, tooltip_text: String, on_pressed: Callable) -> Control:
	var root := Control.new()
	root.custom_minimum_size = Vector2(32, 32)
	root.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var icon := HudIcon.new()
	icon.set_kind(kind)
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(icon)
	root.set_meta("icon", icon)
	var btn := Button.new()
	var empty_sb := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)
	btn.add_theme_stylebox_override("focus", empty_sb)
	btn.add_theme_stylebox_override("disabled", empty_sb)
	btn.tooltip_text = tooltip_text
	btn.focus_mode = Control.FOCUS_NONE
	root.add_child(btn)
	root.set_meta("button", btn)
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(on_pressed)
	btn.mouse_entered.connect(func() -> void: icon.modulate = Color(1.15, 1.12, 1.05))
	btn.mouse_exited.connect(func() -> void: icon.modulate = Color.WHITE)
	btn.button_down.connect(func() -> void: icon.modulate = Color(0.85, 0.85, 0.85))
	btn.button_up.connect(func() -> void: icon.modulate = Color(1.15, 1.12, 1.05))
	return root


## Recipe book button (2026-12-02): same shape as the settings button
## (icon + REAL text label, 94x32, 14px bold) so the top bar reads as
## one row. The flask icon is the lobby recipe-book icon, reused.
func _make_recipe_button() -> Button:
	var b: Button = _make_button("조합식", false, HUD_FONT_SIZE)
	b.icon = load("res://assets/art/lobby-ui/recipe-flask.png") as Texture2D
	b.expand_icon = true
	b.add_theme_font_override("font", FONT_KR_BOLD)
	b.add_theme_font_size_override("font_size", HUD_FONT_SIZE)
	b.custom_minimum_size = Vector2(94, 32)
	b.tooltip_text = "조합식"
	b.pressed.connect(_open_battle_recipe_book)
	return b


## Settings button (HUD rework 2026-11-30): the user-supplied gear
## medallion as a Button icon + a REAL "설정" text label in the
## button itself. The medallion's baked "설정" is illegible at 36px,
## so the label — not the image — carries the word now. The icon is
## small enough that the baked text reads as ornament, not text.
func _make_settings_button() -> Button:
	var b: Button = _make_button("설정", false, HUD_FONT_SIZE)
	b.icon = load("res://assets/art/lobby-ui/settings-gear-button.png") as Texture2D
	b.expand_icon = true
	b.add_theme_font_override("font", FONT_KR_BOLD)
	b.add_theme_font_size_override("font_size", HUD_FONT_SIZE)
	b.custom_minimum_size = Vector2(94, 32)
	b.tooltip_text = "설정"
	b.pressed.connect(_on_settings_pressed)
	return b


func _make_label() -> Label:
	var l: Label = Label.new()
	l.add_theme_font_override("font", FONT_KR)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	return l


## Bold HUD number label (guide ch. 6: combat numbers min 14sp Bold).
## HUD shrink 2026-11-30: 14px for the top-bar readouts.
func _make_hud_label() -> Label:
	var l: Label = _make_label()
	l.add_theme_font_override("font", FONT_KR_BOLD)
	l.add_theme_font_size_override("font_size", HUD_FONT_SIZE)
	return l


## HUD bar background (2026-12-02, user-supplied frame — supersedes the
## 2026-11-30 gear-tile treatment, removed: the gears hid the UI).
## BOTH bars use EXACTLY the same background: the sampled frame
## interior (#1F1F1F) + 1px BRASS edge line, with the sliced frame
## textures laid over it (top tab / bottom panel, see below).
## ---- HUD frame skin (2026-12-02, user-supplied frame) ----
## The battle bars wear the ornate black/gold frame the user supplied
## (assets/art/hud/, sliced from Gemini_Generated_Image_ruxzq0ruxzq0ruxz.png
## 2064x512 — see GDD Ch.44 for the measurement table). Layout is
## UNCHANGED — skin only. The old gear corner tiles are GONE (the user
## said the gears hid the UI): BAR_CORNER_TILES / _add_bar_gears /
## _position_*_bar_gears were removed 2026-12-02. The gear-bg-*.png
## files stay on disk (unused by battle now; grep shows no other refs).
## The new frame's own gears were cut out of the slices (top tab: clean
## cut through dark interior; bottom: only the far-right gears remain,
## behind the opaque bench cards / empty bench area) so no gear ever
## sits under a button or a text label. Both frame textures are
## top_level TextureRects (mouse-filter IGNORE, added as the bar's
## FIRST child so every button/label draws above them).
const HUD_FRAME_TOP_TEX := "res://assets/art/hud/hud-top-tab.png"
const HUD_FRAME_BOTTOM_TEX := "res://assets/art/hud/hud-bottom-bar.png"
const HUD_FRAME_FILL := Color(0.1216, 0.1216, 0.1216) # #1F1F1F, sampled panel interior
# Bottom slice geometry (measured 2026-12-02): the frame circles were
# drawn for the round buttons — circle centers (119,325)/(382,327),
# 263px apart; button centers 137px apart -> scale 137/263 = 0.5209.
# The 1280x148 composite is bottom-anchored in the collapsed bar
# (circles on the buttons) and shifted up 70px when expanded (the
# buttons move up 70px: center 646 -> 576).
const HUD_BOTTOM_TEX_H := 148.0
# Top tab geometry: the tab crop is 1087x118 (clean cut x 486-1573);
# shown 424x46, 15px left of center so its plaques (x 416-496 /
# 750-833) clear the wave label (ends x=397) and the speed controls
# (pause starts x=841). The plaques sit in the empty spacer zone —
# no text or button is ever on top of them.
const HUD_TOP_TAB_W := 424.0
const HUD_TOP_TAB_H := 46.0
const HUD_TOP_TAB_CENTER_DX := -15.0


func _hud_bar_stylebox() -> StyleBoxFlat:
	return DesignTokens.stylebox(HUD_FRAME_FILL, DesignTokens.BRASS, 1, 0)


## Add a frame TextureRect as the bar's first child (behind content).
## Top-level like the old gear tiles were: the container layout skips
## it and its viewport-relative anchors hold. NOTE: a top-level child
## of a PanelContainer draws ABOVE the panel's other children (the
## old gear tiles never overlapped content, so it never showed) — so
## the bar's content boxes carry z_index 1 (see _build_hud) and the
## z-layers are: bars/frames 0, bar content 1, select panel 2,
## popups 3, stage-end overlay 4.
func _add_hud_frame(panel: PanelContainer, tex_path: String) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load(tex_path) as Texture2D
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.top_level = true
	panel.add_child(t)
	return t


## Top tab: centered (15px left, see HUD_TOP_TAB_CENTER_DX), 424x46.
func _position_top_frame() -> void:
	if _hud_top_frame == null or not is_instance_valid(_hud_top_frame):
		return
	var cx: float = 640.0 + HUD_TOP_TAB_CENTER_DX
	_hud_top_frame.anchor_left = 0.0
	_hud_top_frame.anchor_right = 0.0
	_hud_top_frame.anchor_top = 0.0
	_hud_top_frame.anchor_bottom = 0.0
	_hud_top_frame.offset_left = cx - HUD_TOP_TAB_W * 0.5
	_hud_top_frame.offset_right = cx + HUD_TOP_TAB_W * 0.5
	_hud_top_frame.offset_top = 0.0
	_hud_top_frame.offset_bottom = HUD_TOP_TAB_H


## Bottom frame: full width, 148 tall; follows the buttons, which sit
## 70px higher when the bench is expanded. Called from
## _set_bench_expanded (and once at build).
func _position_bottom_frame() -> void:
	if _hud_bottom_frame == null or not is_instance_valid(_hud_bottom_frame):
		return
	var top: float = -HUD_BOTTOM_TEX_H if not _bench_expanded else -(HUD_BOTTOM_TEX_H + 70.0)
	_hud_bottom_frame.anchor_left = 0.0
	_hud_bottom_frame.anchor_right = 1.0
	_hud_bottom_frame.anchor_top = 1.0
	_hud_bottom_frame.anchor_bottom = 1.0
	_hud_bottom_frame.offset_left = 0.0
	_hud_bottom_frame.offset_right = 0.0
	_hud_bottom_frame.offset_top = top
	_hud_bottom_frame.offset_bottom = top + HUD_BOTTOM_TEX_H


## Detached-plaque backing for an NPC shortcut button: a top-level
## TextureRect in the HUD layer (same bottom-right anchors as the
## shortcut box), positioned by _position_npc_plaques; mouse-ignore.
func _make_npc_plaque(layer: CanvasLayer, tex_path: String) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load(tex_path) as Texture2D
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.top_level = true
	t.anchor_left = 1.0
	t.anchor_right = 1.0
	t.anchor_top = 1.0
	t.anchor_bottom = 1.0
	layer.add_child(t)
	_npc_plaques.append(t)
	return t


## Keep the two plaques on the Well / Merchant button rects. The box
## is 160 wide (offsets -172..-12), two 34px buttons with 6px between,
## sitting NPC_BOX_GAP above the bench bar. Called from
## _set_bench_expanded (and once at build).
func _position_npc_plaques() -> void:
	var bar: float = BENCH_BAR_EXPANDED if _bench_expanded else BENCH_BAR_COLLAPSED
	var box_top: float = -bar - NPC_BOX_GAP - NPC_BOX_HEIGHT
	var tops: Array = [box_top, box_top + 40.0]
	for i in range(_npc_plaques.size()):
		var p: TextureRect = _npc_plaques[i]
		if p == null or not is_instance_valid(p):
			continue
		p.offset_left = -172.0
		p.offset_right = -12.0
		p.offset_top = tops[i]
		p.offset_bottom = tops[i] + 34.0


## Strip a button's own background/border so the plaque behind it
## shows through. Font colors (from style_button_secondary) stay.
func _make_button_transparent(b: Button) -> void:
	var empty_sb := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, empty_sb)


## Plaque brightness: factor < 0 means "recompute from the button
## state" (hover brighten 1.15, disabled grey 0.55, else 1.0).
## Called from the button signals and from _update_hud.
func _sync_npc_plaque(plaque: TextureRect, factor: float = -1.0) -> void:
	if plaque == null or not is_instance_valid(plaque):
		return
	var btn: Button = _well_button if plaque == _well_plaque else _merchant_button
	var hovering: bool = _well_hovering if plaque == _well_plaque else _merchant_hovering
	if factor < 0.0:
		if btn != null and btn.disabled:
			factor = 0.55
		elif hovering:
			factor = 1.15
		else:
			factor = 1.0
	plaque.modulate = Color(factor, factor, factor)


## Bench mini gallery card frame (2026-11-30): same colors as the
## gallery card (dark warm interior, 2px BRASS border, 6px radius),
## tighter content margins (8/4) so the card fits the 106px bar.
func _bench_card_stylebox() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.09, 0.08)
	sb.border_color = DesignTokens.BRASS
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


## Bench card hover style (2026-12-02): same 2px BRASS border, but a
## brighter fill — clearly lighter than the base card, clearly weaker
## than the selected frame.
func _bench_card_stylebox_hover() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.20, 0.18, 0.13)
	sb.border_color = DesignTokens.BRASS
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


## Bench card selected style (2026-12-02): 3px BRASS_LIGHT border +
## the lightest fill, so a picked stack (or the one being placed)
## reads at a glance. Layout and the ×N badge are untouched — skin
## only, same corner radius and content margins as the base card.
func _bench_card_stylebox_selected() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.26, 0.22, 0.13)
	sb.border_color = DesignTokens.BRASS_LIGHT
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


## Apply the right stylebox to one bench card: selected wins over
## hover (a picked card keeps its gold frame while the mouse sits on
## it). Guarded: _refresh_bench rebuilds the nodes, so a stale idx
## or a freed card is simply skipped.
func _apply_bench_card_style(idx: int) -> void:
	if idx < 0 or idx >= _bench_card_nodes.size():
		return
	var card: PanelContainer = _bench_card_nodes[idx]
	if card == null or not is_instance_valid(card):
		return
	if idx == _selected_bench_idx or idx == _placing_idx:
		card.add_theme_stylebox_override("panel", _bench_card_stylebox_selected())
	elif idx == _bench_hover_idx:
		card.add_theme_stylebox_override("panel", _bench_card_stylebox_hover())
	else:
		card.add_theme_stylebox_override("panel", _bench_card_stylebox())


## Re-apply styles to every bench card (called after any selection /
## placing change; the rebuild in _refresh_bench applies them per card).
func _refresh_bench_card_styles() -> void:
	for i in range(_bench_card_nodes.size()):
		_apply_bench_card_style(i)


## Hover tracking for bench cards (connected per card in
## _refresh_bench). mouse_exited only clears when it is the same
## card — the mouse can re-enter a rebuilt card under the same idx.
func _set_bench_hover(idx: int, hovering: bool = true) -> void:
	if hovering:
		_bench_hover_idx = idx
	elif _bench_hover_idx == idx:
		_bench_hover_idx = -1
	_apply_bench_card_style(idx)


func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	# Bench mini-card fonts (2026-12-01): the labels use PLAIN
	# fonts at their natural lines (~21px name / ~18px sub on the
	# real renderer). An earlier FontVariation leading trim
	# (-10/-7/-6, from the 2026-11-30 HUD shrink) is GONE: the
	# trims shrank the labels to 7/6px under the real renderer —
	# below the ~12/10px glyph extent — so the name/sub lines
	# collided in the render. (Headless probes reported 22/18px
	# lines only because the dummy renderer inflates NotoSansKR
	# line heights ~3x; the 48px-at-16px figure in the old comment
	# was the same headless artifact.) The card is ~135px tall
	# and still fits the 148px bar. Do not re-add a negative trim
	# without checking the REAL render, not the headless numbers.

	# Top bar — the SAME shared bar background as the bottom bar
	# (2026-11-30, beads round): one stylebox instance + the same
	# three gear ornaments. HUD shrink 2026-11-30: 44 -> 40px.
	var bar_sb: StyleBoxFlat = _hud_bar_stylebox()
	var top: PanelContainer = PanelContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 40
	top.add_theme_stylebox_override("panel", bar_sb)
	layer.add_child(top)
	_hud_top_panel = top
	# Frame tab (2026-12-02): first child, so it draws behind the
	# labels and buttons; mouse-filter IGNORE so it never eats a click.
	_hud_top_frame = _add_hud_frame(top, HUD_FRAME_TOP_TEX)
	_position_top_frame()
	var top_box: HBoxContainer = HBoxContainer.new()
	top_box.add_theme_constant_override("separation", 16)
	# z 1: above the top-level frame tab (which draws over the bar's
	# other children — see _add_hud_frame). The tab sits in the empty
	# middle zone, so nothing overlaps it today; this keeps it true.
	top_box.z_index = 1
	top.add_child(top_box)
	# Gear-clearance spacer (illustration round 2026-11-30, widened
	# 2026-12-01): 76px at the start of the top_box, so the mana
	# readout starts at x=104. The gear tiles it was clearing are
	# gone (2026-12-02 frame round), but the spacer STAYS: removing
	# it would shift every top-bar label 76px left, and the layout
	# (mana at x=104) is frozen. The centered frame tab starts at
	# x=413, so it never meets the labels either way.
	var gear_clear: Control = Control.new()
	gear_clear.custom_minimum_size = Vector2(76, 1)
	top_box.add_child(gear_clear)
	_mana_label = _make_hud_label()
	_mana_label.add_theme_color_override("font_color", DesignTokens.MANA)
	_ether_label = _make_hud_label()
	_ether_label.add_theme_color_override("font_color", DesignTokens.ETHER)
	_enhance_label = _make_hud_label()
	_enhance_label.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_wave_label = _make_hud_label()
	top_box.add_child(_mana_label)
	top_box.add_child(_ether_label)
	top_box.add_child(_enhance_label)
	top_box.add_child(_wave_label)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_box.add_child(spacer)
	# Speed controls (HUD rework 2026-11-30): pause / play (x1) /
	# fast-forward (x2/x3) as drawn icons — no font glyphs involved.
	# Replaces the old "속도 x1" cycle button; pause is new.
	_pause_btn = _make_speed_button("pause", "일시정지", _on_pause_pressed)
	_pause_icon = _pause_btn.get_meta("icon") as HudIcon
	top_box.add_child(_pause_btn)
	_play_btn = _make_speed_button("play", "재생 (x1)", _on_play_pressed)
	_play_icon = _play_btn.get_meta("icon") as HudIcon
	top_box.add_child(_play_btn)
	_ff_btn = _make_speed_button("ff", "빨리감기 (x2)", _on_ff_pressed)
	_ff_icon = _ff_btn.get_meta("icon") as HudIcon
	top_box.add_child(_ff_btn)
	# Recipe book (2026-12-02): moved out of the tower selection panel
	# into the top bar, immediately left of 설정 — new right-side order
	# is pause / play / ff / 조합식 / 설정 / 나가기. Same overlay and
	# reveal rules as before; only the button moved.
	_recipe_button = _make_recipe_button()
	top_box.add_child(_recipe_button)
	# Settings (HUD rework 2026-11-30): the gear emblem as the icon
	# of a REAL button with a REAL "설정" text label — the baked text
	# in the 36px emblem was illegible, so the label carries it now.
	_settings_button = _make_settings_button()
	top_box.add_child(_settings_button)
	# M3: quit to lobby (the attempt is discarded).
	_quit_button = _make_button("나가기", false, HUD_FONT_SIZE)
	_quit_button.pressed.connect(_on_quit_pressed)
	top_box.add_child(_quit_button)

	# Boss HP bar (guide ch. 10.2/12: boss waves add a large HP bar
	# under the HUD). Hidden unless a boss is alive on the field.
	# HUD shrink 2026-11-30: follows the 40px top bar (was 46/54).
	_boss_bar = ProgressBar.new()
	_boss_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_boss_bar.offset_top = 42
	_boss_bar.offset_bottom = 50
	_boss_bar.offset_left = 260
	_boss_bar.offset_right = -260
	_boss_bar.min_value = 0.0
	_boss_bar.max_value = 100.0
	_boss_bar.show_percentage = false
	_boss_bar.add_theme_stylebox_override("background", DesignTokens.stylebox(DesignTokens.BG_DEEP, DesignTokens.OUTLINE, 1, 4))
	_boss_bar.add_theme_stylebox_override("fill", DesignTokens.stylebox(DesignTokens.DANGER, DesignTokens.DANGER, 0, 4))
	_boss_bar.visible = false
	layer.add_child(_boss_bar)

	# Message label.
	_message_label = _make_label()
	_message_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message_label.position = Vector2(-300, 50)
	_message_label.size = Vector2(600, 30)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# NOTE: canvas font SHADOW costs ~1.5 draw calls per character in
	# the Compatibility renderer (measured: a 50-char label = 75
	# draws with shadow vs 1 plain). Use a cheap outline instead
	# (4 draws total, any length) for the same readability.
	_message_label.add_theme_constant_override("outline_size", 4)
	_message_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	layer.add_child(_message_label)

	# Perf overlay (M1 pass criteria: draw calls < 200, FPS 30+ on low-end Android).
	_perf_label = _make_label()
	_perf_label.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_perf_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_perf_label.position = Vector2(-260, 50)
	_perf_label.size = Vector2(250, 30)
	_perf_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_perf_label.add_theme_constant_override("outline_size", 4)
	_perf_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	layer.add_child(_perf_label)

	# Bottom bar: summon / start wave / prep / bench.
	# Height 148 (2026-12-01, was 106): room for the portrait mini
	# gallery cards (~136px tall: 84px art + name + tier line).
	var bottom: PanelContainer = PanelContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -BENCH_BAR_COLLAPSED
	# Bottom bar — the SAME shared bar background as the top bar
	# (one stylebox instance). Frame panel first child, behind content.
	bottom.add_theme_stylebox_override("panel", bar_sb)
	layer.add_child(bottom)
	_hud_bottom_frame = _add_hud_frame(bottom, HUD_FRAME_BOTTOM_TEX)
	_position_bottom_frame()
	_bench_bottom_panel = bottom
	var bottom_box: HBoxContainer = HBoxContainer.new()
	bottom_box.add_theme_constant_override("separation", 9)
	# z 1: above the top-level frame panel (see _add_hud_frame) — the
	# round buttons, bench cards and labels must draw OVER the frame.
	bottom_box.z_index = 1
	bottom.add_child(bottom_box)
	# Round buttons (2026-12-01, user-approved designs): Summon is
	# a brass circle with a gear + "소환" + "30 마력석" and a full
	# glowing rune ring; Wave Start is the same circle with a play
	# triangle + "웨이브 시작" and a ring that drains with the prep
	# timer (ring_fraction is set in _update_hud). They stay
	# circular — SHRINK_CENTER in both bench modes.
	_summon_button = RoundButton.new()
	_summon_button.title = "소환"
	_summon_button.subtitle = "30 마력석"
	_summon_button.icon_kind = "gear"
	_summon_button.ring_fraction = -1.0
	_summon_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_summon_button.pressed.connect(_on_summon_pressed)
	bottom_box.add_child(_summon_button)
	_start_button = RoundButton.new()
	_start_button.title = "웨이브 시작"
	_start_button.subtitle = ""
	_start_button.icon_kind = "play"
	_start_button.ring_fraction = 1.0
	_start_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_start_button.pressed.connect(_on_start_wave_pressed)
	bottom_box.add_child(_start_button)
	_prep_label = _make_label()
	_prep_label.add_theme_font_size_override("font_size", HUD_FONT_SIZE)
	bottom_box.add_child(_prep_label)
	# Bench expand toggle (HUD rework 2026-11-30): one button that
	# grows the bench bar to 2 rows with vertical scroll. Collapsed
	# it is the old one-row horizontal bench.
	_bench_expand_button = _make_button("펼치기 ▲", false, HUD_FONT_SIZE)
	_bench_expand_button.tooltip_text = "대기석 펼치기"
	_bench_expand_button.pressed.connect(_on_bench_expand_pressed)
	bottom_box.add_child(_bench_expand_button)
	# Bench stacks live in a ScrollContainer (2026-11-26): stacking
	# shrinks the bench, but 30+ towers can still mean many stacks —
	# the scroll keeps every stack reachable and clickable instead of
	# overflowing off the bottom bar. Wheel / drag / the scrollbar
	# all scroll it; the bar only shows when it overflows.
	# HUD rework 2026-11-30: the child is a GridContainer — columns
	# 999 = one row (collapsed, horizontal scroll), 7 = two rows
	# (expanded, vertical scroll). _refresh_bench just adds items.
	_bench_scroll = ScrollContainer.new()
	_bench_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_bench_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_bench_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bench_scroll.size_flags_vertical = Control.SIZE_FILL
	_bench_scroll.custom_minimum_size = Vector2(120, 136)
	bottom_box.add_child(_bench_scroll)
	_bench_box = GridContainer.new()
	_bench_box.columns = 999
	_bench_box.add_theme_constant_override("h_separation", 6)
	_bench_box.add_theme_constant_override("v_separation", 6)
	_bench_scroll.add_child(_bench_box)

	# NPC shortcut buttons (HUD rework 2026-11-30): bottom-right,
	# just above the bench bar — the empty space in the user's
	# screenshot. Well is always on; merchant is greyed out until
	# the merchant is on the map (refreshed in _update_hud). They
	# move up with the bench bar when it expands (_set_bench_expanded).
	# Plaque backings (2026-12-02): the two detached plaques from the
	# frame image sit BEHIND the buttons (same rects, mouse-ignore,
	# added to the layer before the box so they draw under it). The
	# buttons themselves are transparent (StyleBoxEmpty) so the plaque
	# shows through; hover/press feedback is a plaque brighten/dim
	# (same pattern as _make_icon_button), and the merchant plaque
	# greys out with the button (synced in _update_hud). Size and
	# position of the buttons are unchanged — skin only.
	_well_plaque = _make_npc_plaque(layer, "res://assets/art/hud/hud-plaque-well.png")
	_merchant_plaque = _make_npc_plaque(layer, "res://assets/art/hud/hud-plaque-merchant.png")
	_position_npc_plaques()
	_npc_shortcut_box = VBoxContainer.new()
	_npc_shortcut_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_npc_shortcut_box.offset_left = -172
	_npc_shortcut_box.offset_right = -12
	_npc_shortcut_box.offset_top = -BENCH_BAR_COLLAPSED - NPC_BOX_GAP - NPC_BOX_HEIGHT
	_npc_shortcut_box.offset_bottom = -BENCH_BAR_COLLAPSED - NPC_BOX_GAP
	_npc_shortcut_box.add_theme_constant_override("separation", 6)
	layer.add_child(_npc_shortcut_box)
	_well_button = _make_button("욕망의 우물", false, HUD_FONT_SIZE)
	_make_button_transparent(_well_button)
	# The empty stylebox removes the button's own padding, so pin the
	# size explicitly — 160x34, exactly the baseline rect, so the
	# text stays centered on its plaque.
	_well_button.custom_minimum_size = Vector2(160, 34)
	_well_button.pressed.connect(_on_well_button_pressed)
	_well_button.mouse_entered.connect(func() -> void: _well_hovering = true)
	_well_button.mouse_exited.connect(func() -> void: _well_hovering = false)
	_well_button.button_down.connect(func() -> void: _sync_npc_plaque(_well_plaque, 0.8))
	_well_button.button_up.connect(func() -> void: _sync_npc_plaque(_well_plaque, -1.0))
	_npc_shortcut_box.add_child(_well_button)
	_merchant_button = _make_button("어둠의 상인", false, HUD_FONT_SIZE)
	_make_button_transparent(_merchant_button)
	_merchant_button.custom_minimum_size = Vector2(160, 34)
	_merchant_button.pressed.connect(_on_merchant_button_pressed)
	_merchant_button.mouse_entered.connect(func() -> void: _merchant_hovering = true)
	_merchant_button.mouse_exited.connect(func() -> void: _merchant_hovering = false)
	_merchant_button.button_down.connect(func() -> void: _sync_npc_plaque(_merchant_plaque, 0.8))
	_merchant_button.button_up.connect(func() -> void: _sync_npc_plaque(_merchant_plaque, -1.0))
	_npc_shortcut_box.add_child(_merchant_button)

	# Rune HP bar (2026-12-01, user-approved design): the core lives
	# bar, centered just above the bottom bar and slightly
	# overlapping its top edge. It takes over the lives display
	# that used to be a number in the top bar. Mouse-ignore, so it
	# never blocks bench clicks. Positioned by _position_rune_bar
	# (follows the bench bar height on expand/collapse).
	_rune_bar = RuneHpBar.new()
	_rune_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_rune_bar.offset_left = -430
	_rune_bar.offset_right = 430
	_rune_bar.offset_top = -BENCH_BAR_COLLAPSED - 58
	_rune_bar.offset_bottom = -BENCH_BAR_COLLAPSED + 8
	layer.add_child(_rune_bar)
	_rune_bar_height = BENCH_BAR_COLLAPSED

	# Selection panel (right side, hidden until a tower is selected).
	# Responsive: width follows the viewport (30%, clamped 320-460)
	# and the panel is clipped to it, so it can never spill past the
	# right edge — the old fixed 248px panel let its long fusion
	# buttons overflow off-screen. Re-laid out on window resize.
	_select_panel = PanelContainer.new()
	_select_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_select_panel.clip_contents = true
	# z 2: above the bar content (z 1) — the panel's bottom edge
	# reaches y ~598, overlapping the bench cards, so it must win.
	_select_panel.z_index = 2
	_select_panel.visible = false
	_select_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE_STRONG, 1, 12))
	layer.add_child(_select_panel)
	_layout_select_panel()
	get_viewport().size_changed.connect(_layout_select_panel)
	var sel_box: VBoxContainer = VBoxContainer.new()
	sel_box.add_theme_constant_override("separation", 8)
	_select_panel.add_child(sel_box)
	_select_name = _make_label()
	_select_name.add_theme_font_override("font", FONT_KR_BOLD)
	_select_name.add_theme_font_size_override("font_size", 18)
	_select_name.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_select_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sel_box.add_child(_select_name)
	_select_stats = _make_label()
	_select_stats.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_select_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sel_box.add_child(_select_stats)
	_fusion_box = VBoxContainer.new()
	_fusion_box.add_theme_constant_override("separation", 6)
	sel_box.add_child(_fusion_box)
	# (2026-12-02) The gold 조합식 button lived here (Phase 2) — it
	# moved to the top bar, immediately left of 설정. The panel now
	# goes straight from the fusion buttons to 액티브 / 강화 / 판매.
	# M2: active button — only for towers that have an active (6-tier
	# and hidden); its label/cooldown are refreshed in _update_hud.
	_active_button = _make_button("액티브", true)
	_active_button.pressed.connect(_on_active_pressed)
	sel_box.add_child(_active_button)
	# 강화 button — 1 강화석 for +1 level (+10% damage, max +5).
	# Label/disabled state refresh in _refresh_selection.
	_enhance_button = _make_button("강화", true)
	_enhance_button.pressed.connect(_on_enhance_pressed)
	sel_box.add_child(_enhance_button)
	# Bench mode: "배치하기" arms placing for the selected bench stack
	# (ch. 33 — clicking a bench stack opens this panel instead of
	# placing at once). Hidden for field towers.
	_bench_place_button = _make_button("배치하기", true)
	_bench_place_button.pressed.connect(_on_bench_place_pressed)
	_bench_place_button.visible = false
	sel_box.add_child(_bench_place_button)
	_sell_button = _make_button("판매 (+%d 마력석)" % _sell_refund())
	_sell_button.pressed.connect(_on_sell_pressed)
	sel_box.add_child(_sell_button)
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(_deselect)
	sel_box.add_child(close_btn)

	# Win / lose overlay.
	_overlay = CenterContainer.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	# z 4: the stage-end screen sits above every popup and panel.
	_overlay.z_index = 4
	layer.add_child(_overlay)
	var over_panel: PanelContainer = PanelContainer.new()
	over_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE_STRONG, 1, 16))
	_overlay.add_child(over_panel)
	var over_box: VBoxContainer = VBoxContainer.new()
	over_box.add_theme_constant_override("separation", 12)
	over_panel.add_child(over_box)
	# Stage-clear celebration banner (2026-11-26): a prominent gold
	# "축하합니다!" above the title on wins (stage 10: the grander
	# "모든 스테이지 클리어!"); hidden on failure. The gentle pulse
	# tween in _show_overlay is the whole flourish — no confetti
	# nodes, so the overlay costs no extra draw calls.
	_overlay_celebration = _make_label()
	_overlay_celebration.add_theme_font_override("font", FONT_KR_BOLD)
	_overlay_celebration.add_theme_font_size_override("font_size", 40)
	_overlay_celebration.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_celebration.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_overlay_celebration.add_theme_color_override("font_outline_color", Color(0.45, 0.28, 0.05, 1.0))
	_overlay_celebration.add_theme_constant_override("outline_size", 8)
	_overlay_celebration.visible = false
	over_box.add_child(_overlay_celebration)
	_overlay_title = _make_label()
	_overlay_title.add_theme_font_override("font", FONT_KR_BOLD)
	_overlay_title.add_theme_font_size_override("font_size", 28)
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	over_box.add_child(_overlay_title)
	_overlay_text = _make_label()
	_overlay_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_text.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	over_box.add_child(_overlay_text)
	var restart_btn: Button = _make_button("다시 시작", true)
	restart_btn.pressed.connect(func() -> void: get_tree().reload_current_scene())
	over_box.add_child(restart_btn)
	# M3: back to the lobby (the attempt is discarded on fail/quit;
	# on a win the checkpoint was already saved).
	var lobby_btn: Button = _make_button("로비로")
	lobby_btn.pressed.connect(_on_quit_pressed)
	over_box.add_child(lobby_btn)

	# M2 popups: Dark Merchant, Well of Desire, H-1 scrap picker.
	_build_merchant_panel(layer)
	_build_well_panel(layer)
	_build_scrap_panel(layer)
	# Settings panel (2026-11-26, ch. 33): same panel as the lobby —
	# built last in the HUD layer so it draws above the popups.
	_build_settings_panel(layer)
	# Battle recipe book (2026-11-30): same popup pattern as the
	# merchant / well — built last so it draws above everything.
	_build_recipe_book_panel(layer)


## ---- M2 popups ----

func _popup_panel(layer: CanvasLayer, title_text: String) -> Dictionary:
	# Returns {root, box}: a hidden full-rect CenterContainer with a
	# raised panel inside. Callers fill `box` with their controls.
	var root: CenterContainer = CenterContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.visible = false
	# z 3: above the select panel (z 2) — a popup is modal, so its
	# centered panel must win wherever the two overlap.
	root.z_index = 3
	layer.add_child(root)
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE_STRONG, 1, 16))
	root.add_child(panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var title: Label = _make_label()
	title.add_theme_font_override("font", FONT_KR_BOLD)
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	title.text = title_text
	box.add_child(title)
	return {"root": root, "box": box}


## ---- Battle recipe book (2026-11-30, user request) ----
## The tower panel no longer shows recipes inline; this popup shows
## the same 43 recipes as the lobby book, with the same reveal rule
## (only self-fused results are revealed, the rest silhouette +
## "???"). Row layout mirrors lobby.gd _build_recipe_rows (same bar
## texture, art size, name textures, grade colors).
func _build_recipe_book_panel(layer: CanvasLayer) -> void:
	var built: Dictionary = _popup_panel(layer, "조합식")
	_recipe_panel = built["root"]
	# Outside-click close (2026-12-02): the panel root itself is the
	# catcher — it is a full-rect CenterContainer, so any click that
	# lands outside the centered PanelContainer child arrives here
	# (the panel child consumes clicks inside it first). The catcher
	# also stops the click reaching the field (no tower selection /
	# placement behind the book). A separate dim sibling darkens the
	# field behind the book; it is mouse-ignore so it never blocks
	# the catcher. Both hide with the book.
	_recipe_panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_close_battle_recipe_book())
	_recipe_dim = ColorRect.new()
	_recipe_dim.color = Color(0, 0, 0, 0.55)
	_recipe_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_recipe_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recipe_dim.visible = false
	# z 3, same as the recipe panel root (added after the dim, so the
	# panel draws above it) — the dim must darken the select panel
	# and the bar content, not just the field.
	_recipe_dim.z_index = 3
	layer.add_child(_recipe_dim)
	# The panel was added last by _popup_panel; move it after the dim
	# so the dim sits directly behind it — and above the field and the
	# HUD, so it darkens them while the book is open.
	layer.move_child(_recipe_panel, layer.get_child_count() - 1)
	var box: VBoxContainer = built["box"]
	var info: Label = _make_label()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "직접 융합해본 조합만 공개됩니다 — 나머지는 실루엣으로 표시됩니다"
	box.add_child(info)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.custom_minimum_size = Vector2(1000, 460)
	box.add_child(scroll)
	_recipe_vbox = VBoxContainer.new()
	_recipe_vbox.add_theme_constant_override("separation", 8)
	_recipe_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_recipe_vbox)
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(_close_battle_recipe_book)
	box.add_child(close_btn)


## Close the recipe book (button, outside click, or Esc): the dim
## hides with it, so the field is fully interactive again.
func _close_battle_recipe_book() -> void:
	if _recipe_panel != null:
		_recipe_panel.visible = false
	if _recipe_dim != null:
		_recipe_dim.visible = false


func _open_battle_recipe_book() -> void:
	if _recipe_panel == null:
		return
	_recipe_panel.visible = true
	if _recipe_dim != null:
		_recipe_dim.visible = true
	if not _recipe_built:
		_build_battle_recipe_rows()
		_recipe_built = true


func _build_battle_recipe_rows() -> void:
	if _recipe_row_bar_texture == null:
		_recipe_row_bar_texture = load("res://assets/art/recipe/recipe-row-bar.png") as Texture2D
	for r in data.recipes:
		var result_id: String = str(r.get("resultId", ""))
		var result_def: Dictionary = data.tower(result_id)
		if str(result_def.get("status", "")) == "proposed":
			continue
		var row := Control.new()
		row.custom_minimum_size = Vector2(0, 86)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bar := TextureRect.new()
		bar.texture = _recipe_row_bar_texture
		bar.set_anchors_preset(Control.PRESET_FULL_RECT)
		bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bar.stretch_mode = TextureRect.STRETCH_SCALE
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(bar)
		var hbox := HBoxContainer.new()
		hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
		hbox.offset_left = 26.0
		hbox.offset_right = -26.0
		hbox.add_theme_constant_override("separation", 8)
		hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(hbox)
		var first_slot: bool = true
		for ing in r.get("ingredients", []):
			var ing_def: Dictionary = data.tower(str(ing.get("towerId", "")))
			if ing_def.is_empty():
				continue
			var count: int = int(ing.get("count", 1))
			for i in range(count):
				if not first_slot:
					hbox.add_child(_battle_recipe_symbol("+"))
				first_slot = false
				hbox.add_child(_battle_recipe_art(str(ing.get("towerId", "")), false))
				hbox.add_child(_battle_recipe_name_tex(str(ing.get("towerId", "")), str(ing_def.get("name", "")), DesignTokens.grade_color_for(ing_def), false))
		hbox.add_child(_battle_recipe_symbol("="))
		# Reveal rule (hard): the result is shown ONLY if the player
		# fused it themselves — otherwise silhouette + "???" only.
		if discovered_recipes.has(result_id):
			hbox.add_child(_battle_recipe_art(result_id, false))
			hbox.add_child(_battle_recipe_name_tex(result_id, str(result_def.get("name", result_id)), DesignTokens.grade_color_for(result_def), true))
		else:
			hbox.add_child(_battle_recipe_art(result_id, true))
			hbox.add_child(_battle_recipe_name_tex("", "???", DesignTokens.TEXT_SECONDARY, true))
		_recipe_vbox.add_child(row)


func _battle_recipe_art(tid: String, silhouette: bool) -> TextureRect:
	var art_stem: String = str(LobbyScript.TOWER_ART.get(tid, ""))
	var tex_path: String = ""
	if art_stem != "":
		if silhouette:
			tex_path = "res://assets/art/towers/sil_%s.png" % art_stem
		else:
			tex_path = "res://assets/art/towers/%s.webp" % art_stem
	var art := TextureRect.new()
	if tex_path != "" and ResourceLoader.exists(tex_path):
		art.texture = load(tex_path) as Texture2D
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(72, 72)
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return art


## One tower name in a recipe row, as a pre-rendered texture (same
## assets as the lobby book). White text tinted with modulate — the
## tower's grade color for ingredients / revealed results, grey for
## "???". Falls back to a Label if the texture file is missing.
func _battle_recipe_name_tex(tid: String, text: String, color: Color, bold: bool) -> Control:
	var stem: String = tid.to_lower() if tid != "" else "unknown"
	var suffix: String = "-b" if bold else ""
	var tex_path: String = "res://assets/art/recipe/names/n-%s%s.png" % [stem, suffix]
	if ResourceLoader.exists(tex_path):
		var tex: Texture2D = load(tex_path) as Texture2D
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = tex.get_size() * 0.5
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tr.modulate = color
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return tr
	var l: Label = _make_label()
	if bold:
		l.add_theme_font_override("font", FONT_KR_BOLD)
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", color)
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _battle_recipe_symbol(text: String) -> Label:
	var l: Label = _make_label()
	l.add_theme_font_override("font", FONT_KR_BOLD)
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _build_merchant_panel(layer: CanvasLayer) -> void:
	# Dark Merchant (GDD ch.5): appears after a wave-clear d6 roll.
	# Exchange 20 마력석 : 1 에테르 (and back), boss summon scroll for
	# 25 ether. Purchases per stage limited to 3 (balance).
	var built: Dictionary = _popup_panel(layer, "어둠의 상인")
	_merchant_panel = built["root"]
	var box: VBoxContainer = built["box"]
	var info: Label = _make_label()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "환율: 마력석 20 ↔ 에테르 1\n이번 스테이지 구매 한도: 3회 (남은 횟수는 구매 시 차감)\n보스 소환 스크롤: 다음 보스 웨이브(5웨이브마다)에 보스 1기 추가 — 처치하면 강화석을 얻습니다"
	box.add_child(info)
	var b1: Button = _make_button("마력석 20 → 에테르 1")
	b1.pressed.connect(func() -> void: _on_merchant_exchange_ether(1))
	box.add_child(b1)
	var b2: Button = _make_button("에테르 1 → 마력석 20")
	b2.pressed.connect(func() -> void: _on_merchant_exchange_mana(1))
	box.add_child(b2)
	var b3: Button = _make_button("보스 소환 스크롤 (에테르 25) — 처치 시 강화석 획득")
	b3.pressed.connect(_on_merchant_buy_scroll)
	box.add_child(b3)
	# Upgrade Merchant (2026-11-26): a section INSIDE this same shop
	# window — same d6 appearance rule, no new NPC. 12 tracks (tiers
	# 1-6 x 공격력/공속), each a GLOBAL +5%/level for all towers of
	# that tier. The 3-per-stage limit above does NOT apply here.
	var up_title: Label = _make_label()
	up_title.add_theme_font_size_override("font_size", 17)
	up_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	up_title.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	up_title.text = "— 업그레이드 —"
	box.add_child(up_title)
	var up_info: Label = _make_label()
	up_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	up_info.text = "티어별 전역 강화: 공격력·공속 +5%/레벨 — 같은 티어 타워 전체 적용 (횟수 제한 없음 · 스테이지/저장 유지)"
	box.add_child(up_info)
	var up_scroll: ScrollContainer = ScrollContainer.new()
	up_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	up_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	# 200px keeps the whole shop (exchange + upgrades + 닫기) inside
	# a 720px viewport — taller scroll areas push 닫기 off-screen.
	up_scroll.custom_minimum_size = Vector2(430, 200)
	box.add_child(up_scroll)
	_upgrade_box = VBoxContainer.new()
	_upgrade_box.add_theme_constant_override("separation", 6)
	up_scroll.add_child(_upgrade_box)
	_upgrade_rows.clear()
	for tier in range(1, 7):
		for track in ["attack", "speed"]:
			var row: HBoxContainer = HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var row_label: Label = _make_label()
			row_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(row_label)
			var buy_btn: Button = _make_button("구매")
			var buy_tier: int = tier
			var buy_track: String = track
			buy_btn.pressed.connect(func() -> void: _on_upgrade_buy(buy_tier, buy_track))
			row.add_child(buy_btn)
			_upgrade_box.add_child(row)
			_upgrade_rows.append({"tier": tier, "track": track, "label": row_label, "button": buy_btn})
	_refresh_upgrade_rows()
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(func() -> void: _merchant_panel.visible = false)
	box.add_child(close_btn)


func _build_well_panel(layer: CanvasLayer) -> void:
	# Well of Desire (GDD ch.12): fixed bets 10/30/50 only, unlimited
	# uses, odds jackpot 4% (7x) / big 12% (3x) / small 18% (2x) /
	# miss 66% (0x) — expected multiplier exactly 1.00.
	var built: Dictionary = _popup_panel(layer, "욕망의 우물")
	_well_panel = built["root"]
	var box: VBoxContainer = built["box"]
	var info: Label = _make_label()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "마력석을 던지세요. 잭팟 4% (7배) · 대박 12% (3배) · 소박 18% (2배) · 꽝 66%\n횟수 제한 없음 — 베팅은 10 / 30 / 50 중 하나만"
	box.add_child(info)
	for bet in [10, 30, 50]:
		var b: Button = _make_button("베팅 %d 마력석" % bet)
		var bet_value: int = bet
		b.pressed.connect(func() -> void: _on_well_bet(bet_value))
		box.add_child(b)
	_well_result = _make_label()
	_well_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_well_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_well_result)
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(func() -> void: _well_panel.visible = false)
	box.add_child(close_btn)


func _build_scrap_panel(layer: CanvasLayer) -> void:
	# H-1 Scrap Collector: the PLAYER chooses which bench tower to
	# consume. Cancel costs nothing and no cooldown is spent without
	# a choice — the buttons are filled in _show_scrap_picker().
	var built: Dictionary = _popup_panel(layer, "소모할 대기석 타워 선택")
	_scrap_panel = built["root"]
	_scrap_box = built["box"]
	_scrap_cancel = _make_button("취소 (소모 없음)")
	_scrap_cancel.pressed.connect(func() -> void: _scrap_panel.visible = false)
	_scrap_box.add_child(_scrap_cancel)


## Settings panel (2026-11-26, ch. 33): the SAME panel the lobby
## opens — one shared implementation, not a second copy. The panel
## persists the three flags itself; the signals below apply the
## immediate in-battle effects. bgm_changed is NOT connected: the
## battle has no BGM, the flag only persists and applies back in the
## lobby. The panel also does NOT pause the battle (no pause was
## requested) — combat keeps running behind it.
func _build_settings_panel(layer: CanvasLayer) -> void:
	_settings_panel = SettingsPanel.new()
	layer.add_child(_settings_panel)
	_settings_panel.sfx_changed.connect(_on_settings_sfx_changed)
	_settings_panel.hp_bars_changed.connect(_on_settings_hp_changed)


func _on_settings_pressed() -> void:
	if _settings_panel == null:
		return
	sound.play("click")
	_settings_panel.show_panel()


func _on_settings_sfx_changed(on: bool) -> void:
	sound.set_muted(not on)


func _on_settings_hp_changed(_on: bool) -> void:
	_apply_hp_bar_setting()


## ---- Speed controls (HUD rework 2026-11-30) ----
## Pause freezes the world via Engine.time_scale = 0 (no tree pause,
## so the HUD buttons keep working; _process gets delta 0 and every
## timer/combat tick freezes — there is no `/ delta` in the loop).
## Play = x1, fast-forward cycles x2 <-> x3. The active button reads
## gold; _sync_speed_buttons runs from _update_hud (cheap: only
## redraws when the state string changes).
func _on_pause_pressed() -> void:
	if phase == "won" or phase == "lost":
		return
	_paused = true
	Engine.time_scale = 0.0
	sound.play("click")
	_sync_speed_buttons()


func _on_play_pressed() -> void:
	_paused = false
	speed_level = 1
	Engine.time_scale = 1.0
	sound.play("click")
	_sync_speed_buttons()


func _on_ff_pressed() -> void:
	_paused = false
	speed_level = 2 if speed_level < 2 else (3 if speed_level == 2 else 2)
	Engine.time_scale = float(speed_level)
	sound.play("click")
	_sync_speed_buttons()


func _sync_speed_buttons() -> void:
	var state: String = "pause" if _paused else ("play" if speed_level <= 1 else "ff")
	if state == _speed_ui_state:
		return
	_speed_ui_state = state
	for data in [
		{"icon": _pause_icon, "active": state == "pause"},
		{"icon": _play_icon, "active": state == "play"},
		{"icon": _ff_icon, "active": state == "ff"},
	]:
		var icon: HudIcon = data["icon"] as HudIcon
		if icon != null:
			icon.set_icon_color(DesignTokens.BRASS_LIGHT if bool(data["active"]) else DesignTokens.TEXT_PRIMARY)
	if _ff_btn != null:
		var ff_btn: Button = _ff_btn.get_meta("button") as Button
		if ff_btn != null:
			ff_btn.tooltip_text = "빨리감기 (x%d)" % speed_level


## ---- NPC shortcut buttons (HUD rework 2026-11-30) ----
## Same behavior as clicking the 3D objects (_on_click): toggle the
## panel, cancel placement, click sound on open. The well is always
## usable (prep + combat); the merchant button is disabled unless
## the merchant is on the map, and _show_merchant_panel guards too.
func _on_well_button_pressed() -> void:
	if phase != "prep" and phase != "fighting":
		return
	_cancel_placing()
	if _well_panel != null:
		_well_panel.visible = not _well_panel.visible
		if _well_panel.visible:
			sound.play("click")


func _on_merchant_button_pressed() -> void:
	if not merchant_available:
		return
	_cancel_placing()
	if _merchant_panel != null:
		if _merchant_panel.visible:
			_merchant_panel.visible = false
		else:
			_show_merchant_panel()
			if _merchant_panel.visible:
				sound.play("click")


## ---- Expandable bench (HUD rework 2026-11-30) ----
## Collapsed: bar 148px, one row, horizontal scroll (the old layout).
## Expanded: bar 288px, two rows of 7, vertical scroll. The NPC
## shortcut buttons move up by the same 140px so the bar never covers
## them. GridContainer reflows on its own — no bench rebuild needed.
## (2026-12-01: 106/204 -> 148/288 — the mini gallery cards are now
## portrait at the gallery-card ratio, ~136px tall each.)
const BENCH_BAR_COLLAPSED: float = 148.0
const BENCH_BAR_EXPANDED: float = 288.0
## NPC shortcut box geometry (HUD shrink 2026-11-30): two 36px
## buttons + 6px separation = 78px tall, 8px above the bench bar.
const NPC_BOX_HEIGHT: float = 78.0
const NPC_BOX_GAP: float = 8.0


func _on_bench_expand_pressed() -> void:
	_set_bench_expanded(not _bench_expanded)
	sound.play("click")


func _set_bench_expanded(expanded: bool) -> void:
	_bench_expanded = expanded
	_position_bottom_frame()
	_position_npc_plaques()
	_position_rune_bar()
	if _bench_bottom_panel != null:
		_bench_bottom_panel.offset_top = -BENCH_BAR_EXPANDED if expanded else -BENCH_BAR_COLLAPSED
	if _bench_expand_button != null:
		_bench_expand_button.text = "접기 ▼" if expanded else "펼치기 ▲"
		_bench_expand_button.tooltip_text = "대기석 접기" if expanded else "대기석 펼치기"
	if _bench_scroll != null:
		if expanded:
			_bench_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			_bench_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
			_bench_scroll.scroll_horizontal = 0
		else:
			_bench_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
			_bench_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			_bench_scroll.scroll_vertical = 0
	if _bench_box != null:
		_bench_box.columns = 7 if expanded else 999
	if _npc_shortcut_box != null:
		# Keep the NPC buttons just above the bench bar in both modes.
		var bar: float = BENCH_BAR_EXPANDED if expanded else BENCH_BAR_COLLAPSED
		_npc_shortcut_box.offset_top = -bar - NPC_BOX_GAP - NPC_BOX_HEIGHT
		_npc_shortcut_box.offset_bottom = -bar - NPC_BOX_GAP
	# Side controls keep their collapsed height when the bar grows:
	# otherwise the expand button / prep label stretch to the full
	# 288px and look broken. SHRINK_CENTER + a 148px minimum keeps
	# them exactly as tall as in the collapsed bar, centered
	# vertically. (The round summon/start buttons are NOT in this
	# loop — they are circular and stay SHRINK_CENTER in both modes.)
	for c in [_bench_expand_button, _prep_label]:
		if c == null:
			continue
		if expanded:
			c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			c.custom_minimum_size = Vector2(c.custom_minimum_size.x, BENCH_BAR_COLLAPSED)
		else:
			c.size_flags_vertical = Control.SIZE_FILL
			c.custom_minimum_size = Vector2(c.custom_minimum_size.x, 0)


## Rune HP bar position (2026-12-01): centered above the bottom
## bar, overlapping its top edge by 8px. Called from
## _set_bench_expanded and from _update_hud (the cached height
## makes the per-frame call a no-op unless the bar moved).
func _position_rune_bar() -> void:
	if _rune_bar == null:
		return
	var bar: float = BENCH_BAR_EXPANDED if _bench_expanded else BENCH_BAR_COLLAPSED
	if is_equal_approx(bar, _rune_bar_height):
		return
	_rune_bar_height = bar
	_rune_bar.offset_top = -bar - 58
	_rune_bar.offset_bottom = -bar + 8


## HP-bar toggle, read live from GameState (default ON when there
## is no save yet). Applied to new spawns and to live enemies.
func _hp_bars_on() -> bool:
	if _gs == null:
		return true
	# NOTE (upgrade-merchant worker, 2026-11-26): `_gs.show_enemy_hp_bars`
	# does not compile on the Node-typed `_gs` — read with _gs.get()
	# (same value, no behavior change; Object.get takes 1 argument).
	# Settings worker to confirm.
	return bool(_gs.get("show_enemy_hp_bars"))


func _apply_hp_bar_setting() -> void:
	var show: bool = _hp_bars_on()
	for e in enemies:
		if is_instance_valid(e):
			e.set_hp_bar_visible(show)


## Field-sell refund rule (balance.json "sellRefund": 10) — FLAT +10
## 마력석 per tower, NO tier/level scaling: _on_sell_pressed adds
## exactly sellRefund whatever the tower is. Bench sales mirror it
## exactly (ch. 33): same helper, same amount, one tower per sale.
## (balance.json itself is owned by the difficulty worker — this only
## reads the value, and the sell-button label follows it.)
func _sell_refund() -> int:
	if data == null:
		return 10
	return int(data.balance.get("sellRefund", 10))


## Selection-panel geometry: width 30% of the viewport (clamped
## 320-460px), height 66% (clamped 300-620px), anchored to the right
## edge with a 12px margin — fully inside the viewport at any size.
func _layout_select_panel() -> void:
	if _select_panel == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var w: float = clampf(vp.x * 0.30, 320.0, 460.0)
	var h: float = clampf(vp.y * 0.66, 300.0, 620.0)
	_select_panel.offset_left = -w - 12.0
	_select_panel.offset_right = -12.0
	_select_panel.offset_top = -h * 0.5
	_select_panel.offset_bottom = h * 0.5


func _update_hud() -> void:
	if _mana_label == null:
		return
	_mana_label.text = "마력석 %d" % mana
	_ether_label.text = "에테르 %d" % ether
	if _enhance_label != null:
		_enhance_label.text = "강화석 %d" % enhance_stones
	var total_waves: int = int(stage.get("totalWaves", 10))
	_wave_label.text = "웨이브 %d / %d" % [maxi(wave_index, 1), total_waves] if wave_index > 0 else "웨이브 - / %d" % total_waves
	# Lives live on the rune HP bar now (2026-12-01): it sits just
	# above the bottom bar and shows "체력 P% · HP / 1000".
	if _rune_bar != null:
		_rune_bar.set_state(lives, 20, prep_time_left, phase)
		_position_rune_bar()
	# Boss HP bar (ch. 10.2/12): shown while a boss is alive.
	if _boss_bar != null:
		var boss: Enemy = null
		for e in enemies:
			if is_instance_valid(e) and e.alive and bool(e.def.get("isBoss", false)):
				boss = e
				break
		if boss != null:
			_boss_bar.visible = true
			_boss_bar.value = 100.0 * clampf(boss.hp / boss.max_hp, 0.0, 1.0)
		else:
			_boss_bar.visible = false
	if phase == "prep":
		_prep_label.text = "준비 %.0f초" % prep_time_left
	elif phase == "fighting":
		_prep_label.text = "전투 중 — 적 %d" % enemies.size()
	else:
		_prep_label.text = ""
	_summon_button.disabled = mana < int(data.balance.get("summonCost", 30)) or phase == "won" or phase == "lost"
	_start_button.disabled = phase != "prep"
	# Round Wave Start button (2026-12-01): the rune ring drains
	# with the prep timer (clockwise from the top); the subtitle
	# shows the remaining time as a percentage, matching the design.
	if phase == "prep":
		var frac: float = clampf(prep_time_left / PREP_SECONDS, 0.0, 1.0)
		_start_button.ring_fraction = frac
		_start_button.subtitle = "%d%%" % int(round(100.0 * frac))
	elif phase == "fighting":
		_start_button.ring_fraction = 0.0
		_start_button.subtitle = "전투 중"
	else:
		_start_button.ring_fraction = 0.0
		_start_button.subtitle = ""
	# NPC shortcut buttons (HUD rework 2026-11-30): the merchant button
	# is greyed out until the merchant is on the map; the well is
	# always usable. _update_hud runs every frame in prep/fighting,
	# so the merchant button lights up the moment he arrives.
	if _merchant_button != null:
		_merchant_button.disabled = not merchant_available
	# NPC plaque brightness follows the buttons (merchant greys out
	# with its button; hover brightens — see _sync_npc_plaque).
	_sync_npc_plaque(_well_plaque)
	_sync_npc_plaque(_merchant_plaque)
	# Speed buttons: active state follows pause / speed_level.
	_sync_speed_buttons()
	# M2: active button cooldown (selection panel, 6-tier / hidden only).
	if _active_button != null and selected_tower != null and is_instance_valid(selected_tower):
		var left: float = _active_remaining(selected_tower.instance_id)
		if left > 0.0:
			_active_button.text = "액티브: %s (%.0f초)" % [_active_name, left]
			_active_button.disabled = true
		else:
			_active_button.text = "액티브: %s" % _active_name
			_active_button.disabled = phase != "fighting"


## Bench mini-card text fit (2026-12-01): shrink the font from
## base_size down to min_size until the text fits max_width (the
## card's 84px inner width), so long names ("게틀링 발리스타",
## "강철 톱니 강화 +5") never overflow the gold frame. Measured
## with the actual font — no guessing from character counts.
func _fit_bench_font_size(font: Font, text: String, base_size: int, min_size: int, max_width: float) -> int:
	var size: int = base_size
	while size > min_size and font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, size).x > max_width:
		size -= 1
	return size


func _refresh_bench() -> void:
	if _bench_box == null:
		return
	_bench_normalize()
	_bench_card_nodes.clear()
	# A rebuild drops the hovered card node, so the hover state resets
	# with it (the mouse re-enters the new card if it is still over it).
	_bench_hover_idx = -1
	for child in _bench_box.get_children():
		child.queue_free()
	for i in range(bench.size()):
		var tdef: Dictionary = bench[i]
		var idx: int = i
		# Bench item: a MINI GALLERY CARD (2026-11-30, beads round —
		# user request): the gallery card format as-is — gold frame +
		# illustration + name + "등급 · 원소 · 역할" — with only
		# the ×N stack badge added. The old separate name button is
		# gone; the card's own name text carries the name (no
		# duplicates). The whole card is clickable (gui_input on the
		# panel; every child is mouse-filter IGNORE) so click (info
		# panel) / placing / selling all work exactly as before.
		# The illustration is fit/contain (KEEP_ASPECT_CENTERED) —
		# the full 600x600 artwork shows, nothing cropped.
		# PORTRAIT ratio (2026-12-01, user: the expanded bench
		# squeezed the landscape cards): the card keeps the gallery
		# card's own portrait ratio, only smaller — 84px square art
		# + name + tier line, ~100px wide / ~135px tall. The bar
		# grew to 148px (collapsed) / 288px (expanded) so the cards
		# fit without squishing. Name/sub fonts auto-shrink
		# (_fit_bench_font_size) so long names never overflow the
		# gold frame. Plain fonts, no leading trim: the old -7/-6
		# FontVariation trim shrank the labels below the glyph
		# extent under the real renderer and the two lines
		# collided (see the name/sub code below).
		# Size: 84 art + 2 + ~21 name + 2 + ~18 sub + 8 frame
		# margins = ~135px, inside the 148px bar (136 inner); two
		# rows = 276px inside the expanded 288px bar (276 inner).
		var item := PanelContainer.new()
		item.add_theme_stylebox_override("panel", _bench_card_stylebox())
		item.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				_on_bench_pressed(idx))
		# Hover / selection (2026-12-02): the card brightens on
		# mouse-over and keeps a gold selected frame while its stack
		# is picked or being placed. Styles re-apply from the state
		# vars, so a rebuild never leaves a stale frame.
		item.mouse_entered.connect(func() -> void: _set_bench_hover(idx, true))
		item.mouse_exited.connect(func() -> void: _set_bench_hover(idx, false))
		_bench_card_nodes.append(item)
		_apply_bench_card_style(idx)
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 2)
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(vbox)
		# Art area (near-black, like the gallery image area).
		# Square 84x84: the tower art is square, so the portrait
		# card shows it undistorted at full width.
		var img_box := Control.new()
		img_box.custom_minimum_size = Vector2(84, 84)
		img_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(img_box)
		var img_bg := PanelContainer.new()
		img_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		img_bg.add_theme_stylebox_override("panel", DesignTokens.stylebox(Color(0.02, 0.02, 0.03), DesignTokens.BRASS_DARK, 1, 4))
		img_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		img_box.add_child(img_bg)
		var art_path: String = _tower_art_path(str(tdef.get("id", "")))
		if not art_path.is_empty():
			var art := TextureRect.new()
			art.set_anchors_preset(Control.PRESET_FULL_RECT)
			art.texture = load(art_path) as Texture2D
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			img_box.add_child(art)
		else:
			var preview := BenchPreview.new()
			preview.setup(tdef, Vector2i(84, 84))
			preview.set_anchors_preset(Control.PRESET_CENTER)
			preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
			img_box.add_child(preview)
		# Placement hotkey hint (2026-12-02): keys 1-0 pick bench stacks
		# in order (1 = first stack ... 9 = ninth, 0 = tenth). Stacks
		# past the tenth have no key and show no hint. Top-left, so
		# it never meets the ×N badge (top-right) or the name lines.
		if idx < 10:
			var hint := Label.new()
			hint.text = str(idx + 1) if idx < 9 else "0"
			hint.add_theme_font_override("font", FONT_KR_BOLD)
			hint.add_theme_font_size_override("font_size", 12)
			hint.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
			hint.add_theme_constant_override("outline_size", 4)
			hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			hint.anchor_left = 0.0
			hint.anchor_right = 0.0
			hint.offset_left = 5.0
			hint.offset_right = 25.0
			hint.offset_top = 1.0
			hint.offset_bottom = 18.0
			hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
			img_box.add_child(hint)
		# ×N stack badge (only when N > 1), top-right over the art.
		if _bench_count_at(i) > 1:
			var badge := Label.new()
			badge.text = "×%d" % _bench_count_at(i)
			badge.add_theme_font_override("font", FONT_KR_BOLD)
			badge.add_theme_font_size_override("font_size", 12)
			badge.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
			badge.add_theme_constant_override("outline_size", 4)
			badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			badge.anchor_left = 1.0
			badge.anchor_right = 1.0
			badge.offset_left = -34.0
			badge.offset_right = -4.0
			badge.offset_top = 1.0
			badge.offset_bottom = 17.0
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			img_box.add_child(badge)
		# Name (gallery: 16px bold grade color; mini card: 12px bold
		# grade color) + enhancement level, like the old name button did.
		# Auto-shrink so long names fit the 84px card width.
		# PLAIN fonts, no leading trim (2026-12-01): the -7/-6
		# FontVariation trim shrank the labels to 7/6px under the
		# real renderer — below the ~12/10px glyph extent — so the
		# name/sub glyphs collided in the render. (The trim looked
		# right in headless probes only because the dummy renderer
		# reports NotoSansKR line heights ~3x the real ones.)
		# Natural lines are ~21/18px on the real renderer, so the
		# card is ~135px tall and still fits the 148px bar.
		var name_text: String = str(tdef.get("name", "?"))
		if _bench_enhance_at(i) > 0:
			name_text += " 강화 +%d" % _bench_enhance_at(i)
		var name_l := _make_label()
		name_l.add_theme_font_override("font", FONT_KR_BOLD)
		name_l.add_theme_font_size_override("font_size", _fit_bench_font_size(FONT_KR_BOLD, name_text, 12, 10, 84.0))
		name_l.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_l.text = name_text
		vbox.add_child(name_l)
		# Grade / element / role line, exactly like the gallery card.
		var dt: String = str(LobbyScript.DAMAGE_TYPE_KR.get(str(tdef.get("damageType", "none")), "보조"))
		var role: String = str(LobbyScript.ROLE_KR.get(str(tdef.get("role", "dealer")), "공격"))
		var sub_text: String = "%s · %s · %s" % [DesignTokens.grade_name(tdef), dt, role]
		var sub_l := _make_label()
		sub_l.add_theme_font_override("font", FONT_KR)
		sub_l.add_theme_font_size_override("font_size", _fit_bench_font_size(FONT_KR, sub_text, 10, 8, 84.0))
		sub_l.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
		sub_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_l.text = sub_text
		vbox.add_child(sub_l)
		_bench_box.add_child(item)
	if bench.is_empty():
		var hint: Label = _make_label()
		hint.text = "대기석 비어 있음 — 소환하세요"
		_bench_box.add_child(hint)


## ---- Bench stacking helpers (2026-11-26) ----
## Every bench mutation goes through these; no raw bench.append /
## bench.remove_at call sites remain in battle.gd. STACK KEY = tower
## id + enhancement level. Tests (and old code paths) may still
## bench.append directly — _bench_normalize() backfills the parallel
## arrays with level 0 / count 1 so a raw append never desyncs them.

func _bench_normalize() -> void:
	while bench_enhance.size() < bench.size():
		bench_enhance.append(0)
	while bench_count.size() < bench.size():
		bench_count.append(1)
	while bench_enhance.size() > bench.size():
		bench_enhance.remove_at(bench_enhance.size() - 1)
	while bench_count.size() > bench.size():
		bench_count.remove_at(bench_count.size() - 1)


func _bench_count_at(i: int) -> int:
	if i >= 0 and i < bench_count.size():
		return maxi(1, int(bench_count[i]))
	return 1


func _bench_find_stack(tower_id: String, level: int) -> int:
	_bench_normalize()
	for i in range(bench.size()):
		if str(bench[i].get("id", "")) == tower_id and _bench_enhance_at(i) == level:
			return i
	return -1


## Add one tower to the bench, stacking onto the matching stack.
func _bench_add(tdef: Dictionary, level: int = 0) -> void:
	if tdef.is_empty():
		return
	var idx: int = _bench_find_stack(str(tdef.get("id", "")), level)
	if idx >= 0:
		bench_count[idx] = _bench_count_at(idx) + 1
	else:
		bench.append(tdef)
		bench_enhance.append(level)
		bench_count.append(1)


## Take ONE tower out of the stack at `idx` (count decrements; the
## stack vanishes at 0). Returns the tower def, or {} if invalid.
func _bench_take_at(idx: int) -> Dictionary:
	if idx < 0 or idx >= bench.size():
		return {}
	_bench_normalize()
	var tdef: Dictionary = bench[idx]
	if _bench_count_at(idx) > 1:
		bench_count[idx] = _bench_count_at(idx) - 1
	else:
		bench.remove_at(idx)
		bench_enhance.remove_at(idx)
		bench_count.remove_at(idx)
	return tdef


## Take ONE tower with `tower_id` (any stack; `level` >= 0 pins the
## level). Returns {"def": ..., "enhance": ...} or {} if none.
func _bench_take_id(tower_id: String, level: int = -1) -> Dictionary:
	_bench_normalize()
	for i in range(bench.size()):
		if str(bench[i].get("id", "")) == tower_id and (level < 0 or _bench_enhance_at(i) == level):
			var enh: int = _bench_enhance_at(i)
			var tdef: Dictionary = _bench_take_at(i)
			if tdef.is_empty():
				return {}
			return {"def": tdef, "enhance": enh}
	return {}


## Total towers on the bench (sum of stack counts), for HUD/debug.
func _bench_total_count() -> int:
	var total: int = 0
	for i in range(bench.size()):
		total += _bench_count_at(i)
	return total


func _show_message(text: String) -> void:
	if _message_label == null:
		return
	_message_label.text = text
	_message_timer = 2.5


# ---------------------------------------------------------------- game flow

func _process(delta: float) -> void:
	_tick_butterflies(delta)
	_tick_stream(delta)
	_tick_merchant(delta)
	_tick_npc_markers(delta)
	# Tower hover lives on mouse motion; when the cursor moves over a
	# HUD control (top/bottom bar, bench, a popup) the motion never
	# reaches the field, so clear the ring here instead — otherwise
	# it would stay lit while the player reads the panel.
	if _hovered_tower != null and get_viewport().gui_get_hovered_control() != null:
		_clear_tower_hover()
	if _perf_label != null:
		var calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var fps: int = int(Performance.get_monitor(Performance.TIME_FPS))
		_perf_label.text = "FPS %d | 드로우콜 %d" % [fps, calls]
	if phase == "won" or phase == "lost":
		_tick_effects(delta)
		_tick_floaters(delta)
		return
	if _message_timer > 0.0:
		_message_timer -= delta
		if _message_timer <= 0.0 and _message_label != null:
			_message_label.text = ""
	if phase == "prep":
		prep_time_left -= delta
		if prep_time_left <= 0.0:
			start_wave(0)
		_update_hud()
	elif phase == "fighting":
		_tick_spawns(delta)
		_tick_combat(delta)
		_update_hud()
		if spawn_events.is_empty() and enemies.is_empty():
			_wave_cleared()
	_tick_effects(delta)
	_tick_floaters(delta)


func _tick_effects(delta: float) -> void:
	for i in range(_effects.size() - 1, -1, -1):
		var e: Dictionary = _effects[i]
		e["time_left"] = float(e["time_left"]) - delta
		var node: Node3D = e["node"]
		if not is_instance_valid(node):
			_effects.remove_at(i)
			continue
		var frac: float = clampf(float(e["time_left"]) / float(e["max_time"]), 0.0, 1.0)
		var kind: String = str(e.get("kind", "burst"))
		if kind == "burst":
			var s: float = float(e["from_scale"]) + (1.0 - frac) * 1.6
			if bool(e.get("flat", false)):
				node.scale = Vector3(s, s * 0.45, s)
			else:
				node.scale = Vector3.ONE * s
		# "bolt" keeps its length — it only fades.
		if e.has("mat"):
			var mat: StandardMaterial3D = e["mat"]
			var c: Color = mat.albedo_color
			c.a = frac * 0.85
			mat.albedo_color = c
		if float(e["time_left"]) <= 0.0:
			node.queue_free()
			_effects.remove_at(i)


## ---- Floating combat text (HUD rework 2026-11-30) ----
## Enemy.damage_dealt (enemy.gd) reports every hit outcome; this
## floats the number/text above the mob for ~0.9s, then it is gone.
## Popups are battle children (NOT enemy children) so a killing blow
## still shows: the popup follows its target while alive, then keeps
## rising from the last position. Label3D with the Korean bold font
## (boss-label pattern) + no_depth_test so it reads over the mob.
## What shows (all real events from take_damage):
##   damage number (white; crit = gold + bigger), "회피" (dodge,
##   blue), "보호막" (shield absorbed everything, teal).
## Deliberately NOT shown: DoT ticks and charmed-enemy hits (they
## bypass take_damage and would spam every frame), and "면역/저항" —
## no such roll exists in code (slowResist only weakens the slow
## factor; controlResist is Phase 2, not implemented), so there is
## no trigger to connect. Caps: 3 per enemy, 24 total; at the cap
## plain damage numbers are skipped, dodge/crit/shield always show.
func _on_enemy_damage_dealt(enemy: Enemy, amount: float, was_crit: bool, was_dodged: bool, absorbed: float) -> void:
	if was_dodged:
		_spawn_floater(enemy, "회피", DesignTokens.INFO, false)
	elif absorbed > 0.0 and amount <= 0.0:
		_spawn_floater(enemy, "보호막", DesignTokens.ETHER, false)
	elif amount > 0.0:
		_spawn_floater(enemy, "%d" % int(round(amount)), DesignTokens.ATTR_SPARK if was_crit else DesignTokens.TEXT_PRIMARY, was_crit)


func _spawn_floater(enemy: Enemy, text: String, color: Color, big: bool) -> void:
	if not is_instance_valid(enemy):
		return
	if _floaters.size() >= FLOATER_MAX and not big and text != "회피" and text != "보호막":
		return # at cap: skip plain damage numbers, keep reactions
	# Per-enemy cap: drop the oldest popup on this enemy first.
	# FREEZE FIX (2026-12-01): `f["target"] as Enemy` on a FREED
	# enemy prints "Trying to cast a freed object" EVERY frame for
	# every floater whose mob already died — measured 6071 errors
	# in a 43s headless wave run (~140/s). On the web build that
	# error spam stalls the tab the moment damage numbers appear
	# (user: no tower = no freeze; tower hits = freeze). ALWAYS
	# is_instance_valid-check the target BEFORE casting it.
	var mine: int = 0
	for f in _floaters:
		if is_instance_valid(f["node"]) and is_instance_valid(f["target"]) and (f["target"] as Enemy) == enemy:
			mine += 1
	if mine >= FLOATER_PER_ENEMY_MAX:
		for i in range(_floaters.size()):
			if is_instance_valid(_floaters[i]["node"]) and is_instance_valid(_floaters[i]["target"]) and (_floaters[i]["target"] as Enemy) == enemy:
				(_floaters[i]["node"] as Node).queue_free()
				_floaters.remove_at(i)
				break
	var label := Label3D.new()
	label.font = FONT_KR_BOLD
	label.text = text
	label.font_size = 56 if big else 40 # 2026-12-01: floater too big per user (was 88/64); crit keeps the bigger ratio (56/40 = 1.4x vs 88/64 = 1.375x)
	label.pixel_size = 0.013 if big else 0.011
	label.modulate = Color(color, 1.0)
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	var x_off: float = _rng.randf_range(-0.4, 0.4)
	label.position = enemy.global_position + Vector3(x_off, 2.0, 0)
	add_child(label)
	_floaters.append({
		"node": label, "target": enemy, "time_left": 0.9, "max_time": 0.9,
		"base_y": label.position.y, "x_off": x_off,
	})


func _tick_floaters(delta: float) -> void:
	for i in range(_floaters.size() - 1, -1, -1):
		var f: Dictionary = _floaters[i]
		var node: Label3D = f["node"] as Label3D
		if not is_instance_valid(node):
			_floaters.remove_at(i)
			continue
		f["time_left"] = float(f["time_left"]) - delta
		var frac: float = clampf(float(f["time_left"]) / float(f["max_time"]), 0.0, 1.0)
		var risen: float = (1.0 - frac) * 1.0
		# FREEZE FIX (2026-12-01): never `as`-cast a possibly-freed
		# target — is_instance_valid first (see _spawn_floater).
		var target: Enemy = null
		if is_instance_valid(f["target"]):
			target = f["target"] as Enemy
		if target != null and target.alive:
			# Follow the mob (it walks) and rise above it.
			node.position = target.global_position + Vector3(float(f.get("x_off", 0.0)), 2.0 + risen, 0)
		else:
			# Target dead/gone: keep rising from the last spot.
			var pos: Vector3 = node.position
			pos.y = float(f["base_y"]) + risen
			node.position = pos
		var c: Color = node.modulate
		c.a = clampf(frac / 0.33, 0.0, 1.0)
		node.modulate = c
		if float(f["time_left"]) <= 0.0:
			node.queue_free()
			_floaters.remove_at(i)


## Tower illustration path (HUD rework 2026-11-30, bench): the
## gallery/recipe art for a tower id, or "" when it has none. The
## map lives in lobby.gd (TOWER_ART) — 45 of 51 towers have art;
## only the 6 proposed ones do not. Callers keep the 3D preview for
## those (no behavior change) — the art gap is an open item, not
## decided here.
func _tower_art_path(tower_id: String) -> String:
	var stem: String = str(LobbyScript.TOWER_ART.get(tower_id, ""))
	if stem.is_empty():
		return ""
	var path: String = "res://assets/art/towers/%s.webp" % stem
	if not ResourceLoader.exists(path):
		return ""
	return path


func _tick_spawns(delta: float) -> void:
	spawn_timer += delta
	while not spawn_events.is_empty() and float(spawn_events[0]["time"]) <= spawn_timer:
		var ev: Dictionary = spawn_events.pop_front()
		_spawn_enemy(str(ev["enemyId"]), int(ev.get("pathIdx", 0)))


func _spawn_enemy(enemy_id: String, path_idx: int = 0) -> void:
	var edef: Dictionary = data.enemy(enemy_id)
	if edef.is_empty():
		return
	var hp_scale: float = pow(float(data.balance.get("enemyHpScalePerWave", 1.31)), float(wave_index - 1))
	# Flutter WaveService.scaledSpeed: 1 + (wave-1) * 0.045.
	var speed_scale: float = 1.0 + float(wave_index - 1) * float(data.balance.get("enemySpeedScalePerWave", 0.045))
	var wpts: Array = path_world
	if path_idx >= 0 and path_idx < path_worlds.size():
		wpts = path_worlds[path_idx]
	var enemy: Enemy = Enemy.new()
	enemy.setup(edef, wpts, hp_scale, speed_scale)
	# HP-bar toggle (ch. 33): a spawn while the toggle is off starts
	# with its bar hidden (normal mobs only — bosses never hide).
	enemy.set_hp_bar_visible(_hp_bars_on())
	enemy.burn_dps = float(data.balance.get("burnDps", 3.0))
	enemy.burn_seconds = float(data.balance.get("burnSeconds", 3.0))
	enemy.slow_seconds = float(data.balance.get("slowSeconds", 2.0))
	enemy.stun_seconds = float(data.balance.get("stunSeconds", 1.0))
	enemy.died.connect(_on_enemy_died)
	enemy.damage_dealt.connect(_on_enemy_damage_dealt)
	add_child(enemy)
	enemy.position = wpts[0]
	enemies.append(enemy)
	if bool(edef.get("isBoss", false)):
		sound.play("boss_spawn")
		_show_message("보스 등장! %s" % str(edef.get("name", "")))


## M4 multi-entrance split (GDD 9.6): 2 entrances 60:40, 3 entrances
## 50:30:20 (balance placeholders). The shares always sum to `count`
## (never multiplied), and when count >= entrances no entrance gets
## 0 — otherwise the first `count` entrances get one each.
func _split_spawn_count(count: int, n_paths: int) -> Array:
	var ratios: Array = [0.6, 0.4] if n_paths == 2 else [0.5, 0.3, 0.2]
	var shares: Array = []
	var assigned: int = 0
	for i in range(n_paths):
		var s: int = 0
		if i < n_paths - 1:
			s = int(round(float(count) * float(ratios[i])))
		else:
			s = count - assigned
		shares.append(s)
		assigned += s
	if count >= n_paths:
		for i in range(n_paths):
			if int(shares[i]) == 0:
				var big: int = 0
				for j in range(n_paths):
					if int(shares[j]) > int(shares[big]):
						big = j
				shares[big] = int(shares[big]) - 1
				shares[i] = 1
	else:
		for i in range(n_paths):
			shares[i] = 1 if i < count else 0
	return shares


func start_wave(early_bonus: int = -1) -> void:
	if phase != "prep":
		return
	var bonus: int = 0
	if early_bonus < 0:
		# Auto-start at timer end: no bonus. Manual start: early bonus.
		bonus = 0
	else:
		bonus = early_bonus
	if bonus > 0:
		mana += bonus
		_show_message("조기 시작 보너스 +%d 마력석" % bonus)
	wave_index += 1
	phase = "fighting"
	spawn_timer = 0.0
	wave_time = 0.0 # Flutter _waveTime resets per wave (cooldowns/buffs are wave-relative)
	_atk_buff_until = 0.0
	# Phase 2: wave-relative per-tower state resets (self-accel stacks,
	# summon cooldowns, curse-pulse timers are all wave_time-based).
	_self_accel.clear()
	_summon_cooldowns.clear()
	_curse_pulse.clear()
	merchant_available = false # the merchant leaves when the next wave starts
	_merchant_leave() # slides out (no-op if he was never here)
	spawn_events.clear()
	var wdefs: Array = data.waves_for_stage(str(stage.get("id", "stage-1")))
	var wdef: Dictionary = {}
	for w in wdefs:
		if int(w.get("waveIndex", 0)) == wave_index:
			wdef = w
			break
	# M4 multi-entrance (GDD 9.6): the wave total is SPLIT across
	# entrances, never multiplied — 60:40 for 2, 50:30:20 for 3.
	# Secondary entrances start 2.5s late; the boss always walks
	# the main entrance alone (escorts split like everything else).
	var n_paths: int = maxi(1, path_worlds.size())
	for group in wdef.get("spawns", []):
		var delay: float = float(group.get("delay", 0.0))
		var interval: float = float(group.get("interval", 1.0))
		var eid: String = str(group.get("enemyId", ""))
		var count: int = int(group.get("count", 0))
		var is_boss: bool = bool(data.enemy(eid).get("isBoss", false))
		if n_paths <= 1 or is_boss:
			for i in range(count):
				spawn_events.append({"time": delay + float(i) * interval, "enemyId": eid, "pathIdx": 0})
		else:
			var shares: Array = _split_spawn_count(count, n_paths)
			for pi in range(n_paths):
				var pdelay: float = delay + (0.0 if pi == 0 else SECONDARY_SPAWN_DELAY)
				for i in range(int(shares[pi])):
					spawn_events.append({"time": pdelay + float(i) * interval, "enemyId": eid, "pathIdx": pi})
	# S8 frost: re-roll the 6 frosted slots at the start of every
	# 5th wave (5, 10, 15, ...).
	if stage.get("modifiers", []).has("frostDebuff") and wave_index % 5 == 0:
		_roll_frost_debuff()
	# Boss scroll (merchant): auto-used at the next boss wave — one
	# extra boss at 12s, always through the main entrance. Bosses now
	# come every 5 waves (2026-11-25), so the scroll triggers on any
	# wave % 5 == 0 and summons that wave's boss (mid or final).
	if boss_scrolls > 0 and wave_index % 5 == 0:
		var stage_num: int = int(str(stage.get("id", "stage-1")).trim_prefix("stage-"))
		var boss_id: String = "e-s%d-boss-%d" % [stage_num, wave_index]
		if not data.enemy(boss_id).is_empty():
			spawn_events.append({"time": 12.0, "enemyId": boss_id, "pathIdx": 0})
			boss_scrolls -= 1
			_show_message("스크롤 발동: 추가 보스 등장!")
	spawn_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time"]) < float(b["time"]))
	sound.play("wave_start")
	_update_hud()


func _wave_cleared() -> void:
	# 6-A dummies never survive the wave — clean them here (and on
	# stage clear) so they can't leak into the checkpoint.
	_clear_dummies()
	# Phase 2: zones and chasers are wave-scoped; per-wave resource
	# (resourcePerWave on field towers — 5-D's was deleted per 결-12,
	# so this is a no-op until a tower carries the field again).
	_clear_zones()
	_clear_chasers()
	var res_mana: int = 0
	for cell in field.keys():
		var t: Tower = field[cell]
		if is_instance_valid(t):
			res_mana += int(t.def.get("resourcePerWave", 0))
	if res_mana > 0:
		mana += res_mana
		_show_message("웨이브 자원 +%d 마력석" % res_mana)
	var bonus: int = int(data.balance.get("clearBonusBase", 14)) + int(data.balance.get("clearBonusPerWave", 2)) * wave_index
	mana += bonus
	sound.play("wave_clear")
	if wave_index >= int(stage.get("totalWaves", 10)):
		phase = "won"
		# Stage-clear fanfare (2026-11-26) REPLACES stage_clear here:
		# one triumphant sound, not two at once. stage_clear stays
		# the Well of Desire jackpot sound (line ~3409).
		sound.play("clear_fanfare")
		_show_overlay(true, "스테이지 클리어!", "%d웨이브를 모두 막아냈습니다. 보너스 +%d 마력석" % [int(stage.get("totalWaves", 10)), bonus])
		# M3: save the campaign checkpoint (field + bench towers,
		# currency, recipe unlocks) — the next stage carries over.
		# Reinforcement levels ride along in a parallel array so a
		# +N tower stays +N after carryover (bench keeps the level).
		# Bench stacks are EXPANDED when saved (the id repeats N
		# times, once per tower in the stack) alongside a parallel
		# benchTowerEnhance array, so restore re-stacks them exactly
		# — including levels, which used to be lost for bench towers
		# that had carried over from a previous stage.
		if _gs != null and _gs.has_method("set_checkpoint"):
			var field_ids: Array = []
			var field_enh: Array = []
			for cell in field.keys():
				field_ids.append(str(field[cell].def.get("id", "")))
				field_enh.append(int(field[cell].enhance_level))
			var bench_ids: Array = []
			var bench_enh: Array = []
			for i in range(bench.size()):
				for _k in range(_bench_count_at(i)):
					bench_ids.append(str(bench[i].get("id", "")))
					bench_enh.append(_bench_enhance_at(i))
			_gs.call("set_checkpoint", str(stage.get("id", "stage-1")), field_ids, bench_ids, mana, ether, discovered_recipes, field_enh, enhance_stones, bench_enh)
	else:
		phase = "prep"
		prep_time_left = PREP_SECONDS
		_show_message("웨이브 %d 클리어! 보너스 +%d 마력석" % [wave_index, bonus])
		_roll_merchant()
	_update_hud()


func _show_overlay(won: bool, title: String, text: String) -> void:
	_overlay_title.text = title
	_overlay_text.text = text
	# Stage-clear celebration (2026-11-26): a glowing gold banner
	# above the title on wins. Final stage gets the grander message
	# ("모든 스테이지 클리어!") since it ends the whole campaign;
	# every other stage gets "축하합니다!". Hidden on failure.
	if _celebration_tween != null and _celebration_tween.is_valid():
		_celebration_tween.kill()
		_celebration_tween = null
	if _overlay_celebration != null:
		if won:
			_overlay_celebration.text = "모든 스테이지 클리어!" if str(stage.get("id", "")) == "stage-10" else "축하합니다!"
			_overlay_celebration.visible = true
			_overlay_celebration.modulate = Color(1, 1, 1, 1)
			# Cheap flourish: a gentle gold pulse (alpha 1.0 <-> 0.8,
			# looping). No extra nodes, no extra draw calls.
			_celebration_tween = create_tween().set_loops()
			_celebration_tween.tween_property(_overlay_celebration, "modulate:a", 0.8, 0.7).set_trans(Tween.TRANS_SINE)
			_celebration_tween.tween_property(_overlay_celebration, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)
		else:
			_overlay_celebration.visible = false
	_overlay.visible = true


func _on_enemy_died(enemy: Enemy) -> void:
	enemies.erase(enemy)
	kills += 1
	var reward: int = int(enemy.def.get("reward", 1))
	var ether_reward: int = int(enemy.def.get("etherReward", 0))
	mana += reward
	ether += ether_reward
	# 강화석 (2026-11-25): boss kills only — mid boss 1, stage-final
	# boss 2 (def stoneDrop). This is also what the merchant's boss
	# scroll buys: an extra boss = extra 강화석.
	if bool(enemy.def.get("isBoss", false)):
		var stones: int = int(enemy.def.get("stoneDrop", 1))
		enhance_stones += stones
		_show_message("보스 처치! 강화석 +%d" % stones)
	sound.play_death(bool(enemy.def.get("isBoss", false)), bool(enemy.def.get("flying", false)), str(enemy.def.get("archetype", "basic")))
	_spawn_hit_effect(enemy.global_position + Vector3(0, 0.6, 0), DesignTokens.BRASS_LIGHT, 1.0 if not bool(enemy.def.get("isBoss", false)) else 2.2)
	# Split trait: spawn 2 basic slimes at the same path position.
	if "split" in enemy.def.get("traits", []) and not bool(enemy.def.get("isBoss", false)):
		for i in range(2):
			var edef: Dictionary = data.enemy("e-s1-basic")
			var hp_scale: float = pow(float(data.balance.get("enemyHpScalePerWave", 1.31)), float(wave_index - 1))
			var speed_scale: float = 1.0 + float(wave_index - 1) * float(data.balance.get("enemySpeedScalePerWave", 0.045))
			var child: Enemy = Enemy.new()
			# M4: split children keep the PARENT's route — a slime
			# splitting on entrance 2 must not teleport to the main path.
			child.setup(edef, enemy.path_points, hp_scale, speed_scale)
			child.burn_dps = float(data.balance.get("burnDps", 3.0))
			child.burn_seconds = float(data.balance.get("burnSeconds", 3.0))
			child.slow_seconds = float(data.balance.get("slowSeconds", 2.0))
			child.stun_seconds = float(data.balance.get("stunSeconds", 1.0))
			child.distance = enemy.distance
			child.died.connect(_on_enemy_died)
			add_child(child)
			child.position = enemy.position
			enemies.append(child)
	_update_hud()


func _on_enemy_reached_core(enemy: Enemy) -> void:
	enemies.erase(enemy)
	# Flutter: every enemy that reaches the core costs exactly 1 life
	# (the old boss=5 rule is gone with the 6-A shield rework).
	lives -= 1
	sound.play("life_lost")
	_show_message("핵이 공격받았다! 생명 -1")
	enemy.queue_free()
	if lives <= 0:
		lives = 0
		phase = "lost"
		sound.play("stage_fail")
		_show_overlay(false, "스테이지 실패", "핵이 함락되었습니다. 웨이브 %d에서 패배" % wave_index)
	_update_hud()


# ---------------------------------------------------------------- combat

func _support_multipliers(tower: Tower) -> Vector2:
	# Returns (attack_speed_mult, damage_mult) from nearby support towers.
	var aspd: float = 1.0
	var dmg: float = 1.0
	var tpos: Vector3 = tower.global_position
	for cell in field.keys():
		var other: Tower = field[cell]
		if other == tower:
			continue
		if str(other.def.get("damageType", "")) != "none":
			continue
		var dist_tiles: float = tpos.distance_to(other.global_position) / TILE
		# Phase 2: auraRadius (when present) is the buff radius; else
		# the tower's range, as before. (The damageType gate stays:
		# every buff tower today is damageType "none", so plan item
		# 10's gate removal is not needed — 결-18.)
		if dist_tiles <= float(other.def.get("auraRadius", other.def.get("range", 2.0))):
			aspd += float(other.def.get("buffAttackSpeed", 0.0))
			dmg += float(other.def.get("buffDamage", 0.0))
	return Vector2(aspd, dmg)


## ---- M4: stage gimmicks (GDD 9.6 / 11장) ----

## S3 altar: +20% damage for towers on the 4 altar cells.
## (GDD 11장 says 공속·범위 보너스; the M4 spec fixes +20% damage —
## if the design ever changes, change ALTAR_DAMAGE_MULT only.)
func _gimmick_damage_mult(cell: Vector2i) -> float:
	if not altar_cells.is_empty() and altar_cells.has(cell):
		return ALTAR_DAMAGE_MULT
	return 1.0


## S5 range: full range on the 12 high-ground cells, -15% on flat
## desert everywhere else (GDD 11장: 평지 사거리 -15%).
func _gimmick_range(tower: Tower, cell: Vector2i) -> float:
	var r: float = float(tower.def.get("range", 3.0))
	if not high_ground_cells.is_empty() and not high_ground_cells.has(cell):
		return r * FLAT_RANGE_MULT
	return r


## S8 frost: attack-speed x0.6 (-40%) on frosted slots.
func _gimmick_attack_speed_mult(cell: Vector2i) -> float:
	if frosted_cells.has(cell):
		return FROST_ATK_SPEED_MULT
	return 1.0


## S8: pick 6 random buildable slots for the frost debuff. Empty
## slots can be frosted too — a tower built there later is slowed
## until the next re-roll (every 5th wave).
func _roll_frost_debuff() -> void:
	frosted_cells.clear()
	var slots: Array = []
	for y in range(rows):
		for x in range(cols):
			var cell: Vector2i = Vector2i(x, y)
			if is_slot_cell(cell):
				slots.append(cell)
	slots.shuffle()
	for i in range(mini(6, slots.size())):
		frosted_cells[slots[i]] = true
	for i in range(_frost_markers.size()):
		var marker: MeshInstance3D = _frost_markers[i]
		if i < frosted_cells.size():
			var cell: Vector2i = frosted_cells.keys()[i]
			var w: Vector3 = cell_to_world(cell)
			marker.position = Vector3(w.x, 0.06, w.z)
			marker.visible = true
		else:
			marker.visible = false
	_show_message("혹한! 무작위 6칸의 타워 공격속도 −40%")
	_update_hud()


## S6: click a sealed slot to break the rockfall open for mana
## stones. Returns true if the slot was unlocked.
## (GDD 11장: 16칸 해금 가능, 마력석으로 바위를 부순다 — 비용은
## 기획서에 없어 마력석 30개(= 소환 1회)로 정했다.)
func try_unlock_locked_slot(cell: Vector2i) -> bool:
	if not locked_cells.has(cell):
		return false
	if mana < locked_unlock_cost:
		_show_message("봉인 해금에 마력석 %d개가 필요합니다 (보유 %d개)" % [locked_unlock_cost, mana])
		return false
	mana -= locked_unlock_cost
	locked_cells.erase(cell)
	# locked_cells_order stays fixed (MultiMesh instance indices
	# must not shift); hide this instance below the ground.
	if _locked_rocks_mm != null and _locked_rocks_mm.multimesh != null:
		var idx: int = locked_cells_order.find(cell)
		if idx >= 0:
			_locked_rocks_mm.multimesh.set_instance_transform(idx, Transform3D(Basis(), Vector3(0, -100, 0)))
	_build_pad_mesh()
	sound.play("click")
	_show_message("봉인 해제! 설치 칸이 열렸습니다 (남은 봉인 %d칸)" % locked_cells.size())
	_update_hud()
	return true


func _field_cell_of(tower: Tower) -> Vector2i:
	for cell in field.keys():
		if field[cell] == tower:
			return cell
	return Vector2i(-1, -1)


func _tick_combat(delta: float) -> void:
	wave_time += delta
	# 6-A Asgard dummies expire after their window (also cleaned on
	# wave/stage clear); their attack cooldowns go with them.
	if _dummies_until > 0.0 and wave_time >= _dummies_until:
		_clear_dummies()
	# Move enemies, check core arrival.
	for i in range(enemies.size() - 1, -1, -1):
		var e: Enemy = enemies[i]
		if not is_instance_valid(e):
			enemies.remove_at(i)
			continue
		if e.reached_core:
			_on_enemy_reached_core(e)
			continue
	# Healers (GDD: 잿불 사제 / 심연 사제) heal ALL allies each tick.
	var heal_rate: float = 0.0
	for e in enemies:
		if is_instance_valid(e) and e.alive:
			heal_rate += float(e.def.get("healPerSec", 0.0))
	if heal_rate > 0.0:
		for e in enemies:
			if is_instance_valid(e) and e.alive:
				e.heal(heal_rate * delta)
	# H-2 Dollmaker: charmed enemies attack the nearest other enemy
	# (10% of their max HP per second, shield only, no dodge — Flutter
	# applies shield directly).
	for c in enemies.duplicate():
		if not is_instance_valid(c) or not c.alive or not c.charmed:
			continue
		var victim: Enemy = null
		var best_dist: float = 1e9
		for o in enemies:
			if o == c or not is_instance_valid(o) or not o.alive or o.charmed:
				continue
			var d: float = absf(o.distance - c.distance)
			if d < best_dist:
				best_dist = d
				victim = o
		if victim != null:
			victim.take_direct_damage(c.max_hp * 0.10 * delta)
	# Towers fire.
	for cell in field.keys():
		var tower: Tower = field[cell]
		if not is_instance_valid(tower):
			continue
		var atk_speed: float = float(tower.def.get("attackSpeed", 0.0))
		if atk_speed <= 0.0:
			continue
		tower.cooldown -= delta
		var target: Enemy = _find_target_at(tower.global_position, _gimmick_range(tower, cell), tower.def.get("tags", []))
		if target != null:
			tower.aim_at(target.global_position)
			if tower.cooldown <= 0.0:
				var mult: Vector2 = _support_multipliers(tower)
				# 6-D Deus Ex Machina: attack speed x2 during the buff window.
				# S8 frost: x0.6 on frosted slots.
				# Upgrade Merchant: +5% attack speed per speed-track
				# level of the tower's CURRENT tier (fusion results
				# pick up their new tier automatically — the tier is
				# read from the tower def at fire time, not stored).
				var spd_mul: float = mult.x * _gimmick_attack_speed_mult(cell) * _tier_upgrade_speed_mult(tower) * _self_accel_mult(tower)
				if wave_time < _atk_buff_until:
					spd_mul *= 2.0
				tower.cooldown = 1.0 / (atk_speed * spd_mul)
				# S3 altar: +20% damage on altar cells.
				_fire_tower(tower, target, mult.y * _gimmick_damage_mult(cell))
				# Phase 2: summon attempt + self-accel stack, once per attack.
				_try_summon(tower)
				_note_self_accel(tower)
	# 6-A Asgard dummies fire with the real 6-A stats (data-driven,
	# rendered by one MultiMesh — see _spawn_asgard_dummies).
	if not _dummy_cells.is_empty():
		var def6a: Dictionary = data.tower("6-A")
		for cell in _dummy_cells.duplicate():
			var cd: float = float(_dummy_cooldowns.get(cell, 0.0)) - delta
			if cd > 0.0:
				_dummy_cooldowns[cell] = cd
				continue
			var pos: Vector3 = cell_to_world(cell)
			var target: Enemy = _find_target_at(pos, float(def6a.get("range", 5.0)), def6a.get("tags", []))
			if target == null:
				_dummy_cooldowns[cell] = 0.0
				continue
			# 6-A dummies have "identical stats to real Asgard", so the
			# tier-6 upgrade tracks apply to them as well.
			_dummy_cooldowns[cell] = 1.0 / (float(def6a.get("attackSpeed", 1.2)) * _tier_upgrade_speed_mult_for_tier(6))
			_fire_at(pos + Vector3(0, 1.5, 0), target, def6a, _tier_upgrade_damage_mult_for_tier(6))
	# Phase 2 ticks: zones, chasers, aura pulses.
	_tick_zones(delta)
	_tick_chasers(delta)
	_tick_auras(delta)


## Targeting (Flutter CombatService.targetIndex + _findTarget rules):
## highest path progress inside range; flying enemies are skipped by
## melee/ground towers; stealthed enemies are untargetable during the
## first 2s of every 6s cycle (wave-time based).
func _find_target(tower: Tower) -> Enemy:
	return _find_target_at(tower.global_position, float(tower.def.get("range", 3.0)), tower.def.get("tags", []))


func _find_target_at(pos: Vector3, range_tiles: float, tags: Array) -> Enemy:
	var best: Enemy = null
	var best_progress: float = -1.0
	var can_hit_flying: bool = not ("melee" in tags or "ground" in tags)
	for e in enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		if bool(e.def.get("flying", false)) and not can_hit_flying:
			continue
		if bool(e.def.get("stealth", false)) and fmod(wave_time, 6.0) < 2.0:
			continue
		var dist_tiles: float = pos.distance_to(e.global_position) / TILE
		if dist_tiles > range_tiles:
			continue
		if e.distance > best_progress:
			best_progress = e.distance
			best = e
	return best


## Chain-lightning extra targets: nearest others in range of the
## tower, same flying/stealth filters as the primary target.
func _chain_targets(muzzle_pos: Vector3, target: Enemy, range_tiles: float, tags: Array, count: int) -> Array:
	var out: Array = []
	var scored: Array = []
	var can_hit_flying: bool = not ("melee" in tags or "ground" in tags)
	for e in enemies:
		if e == target or not is_instance_valid(e) or not e.alive:
			continue
		if bool(e.def.get("flying", false)) and not can_hit_flying:
			continue
		if bool(e.def.get("stealth", false)) and fmod(wave_time, 6.0) < 2.0:
			continue
		var d: float = muzzle_pos.distance_to(e.global_position)
		if d / TILE > range_tiles:
			continue
		scored.append({"enemy": e, "dist": d})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["dist"]) < float(b["dist"]))
	for i in range(mini(count, scored.size())):
		out.append(scored[i]["enemy"])
	return out


func _fire_tower(tower: Tower, target: Enemy, damage_mult: float) -> void:
	tower.flash()
	sound.play_attack(str(tower.def.get("damageType", "physical")))
	# Reinforcement: +10% damage per enhance level (max +5 = +50%).
	# Upgrade Merchant: +5% per attack-track level of the tower's
	# CURRENT tier, multiplicative with the enhance bonus.
	_fire_at(tower.muzzle_world_position(), target, tower.def, damage_mult * _enhance_damage_mult(tower) * _tier_upgrade_damage_mult(tower))


## Reinforcement damage multiplier for one tower instance
## (balance.enhance.damagePerLevel, default 0.10/level).
func _enhance_damage_mult(tower: Tower) -> float:
	var enh: Dictionary = data.balance.get("enhance", {})
	var per_level: float = float(enh.get("damagePerLevel", 0.10))
	return 1.0 + per_level * float(tower.enhance_level)


## ---- Upgrade Merchant: tier bonus multipliers (2026-11-26) ----
## The tier is read from the tower def AT USE TIME, so a fusion result
## automatically picks up its new tier's bonus (no stored tier).
## Stacking (multiplicative with enhancement):
##   damage = base * (1 + 0.10 * enhanceLevel) * (1 + 0.05 * tierAtkLevel)
##   attack speed the same way with the speed track.
## Support towers (damageType "none") deal no damage, so the attack
## track does nothing for them; their buffs are passive auras with no
## tick rate (attackSpeed 0.0 — the combat loop skips them), so the
## speed track does nothing for them either.
func _tier_upgrade_level(tier: int, track: String) -> int:
	var arr: Array = tier_upgrades.get(track, [])
	if tier >= 1 and tier <= 6 and tier - 1 < arr.size():
		return maxi(0, int(arr[tier - 1]))
	return 0


func _tier_upgrade_cost(tier: int, track: String) -> int:
	var base: int = int(TIER_UPGRADE_BASE_COST.get(clampi(tier, 1, 6), 30))
	return int(round(float(base) * pow(TIER_UPGRADE_COST_GROWTH, float(_tier_upgrade_level(tier, track)))))


func _tier_upgrade_damage_mult_for_tier(tier: int) -> float:
	return 1.0 + TIER_UPGRADE_ATK_PER_LEVEL * float(_tier_upgrade_level(tier, "attack"))


func _tier_upgrade_speed_mult_for_tier(tier: int) -> float:
	return 1.0 + TIER_UPGRADE_SPD_PER_LEVEL * float(_tier_upgrade_level(tier, "speed"))


func _tier_upgrade_damage_mult(tower: Tower) -> float:
	if str(tower.def.get("damageType", "")) == "none":
		return 1.0
	return _tier_upgrade_damage_mult_for_tier(int(tower.def.get("tier", 1)))


func _tier_upgrade_speed_mult(tower: Tower) -> float:
	return _tier_upgrade_speed_mult_for_tier(int(tower.def.get("tier", 1)))


func _normalize_tier_upgrades(v: Variant) -> Dictionary:
	var out: Dictionary = {"attack": [0, 0, 0, 0, 0, 0], "speed": [0, 0, 0, 0, 0, 0]}
	if v is Dictionary:
		for track in ["attack", "speed"]:
			var arr: Variant = (v as Dictionary).get(track, [])
			if arr is Array:
				var norm: Array = []
				for i in range(6):
					norm.append(maxi(0, int(arr[i])) if i < arr.size() else 0)
				out[track] = norm
	return out


## Shared fire path for real towers and 6-A dummies. Chain lightning
## hits chainTargets enemies TOTAL (primary + nearest others) — the
## old code added chainTargets extras on top of the primary.
func _fire_at(muzzle_pos: Vector3, target: Enemy, tower_def: Dictionary, damage_mult: float) -> void:
	var chain: int = int(tower_def.get("chainTargets", 0))
	if chain > 0:
		var hits: Array = [target]
		hits.append_array(_chain_targets(muzzle_pos, target, float(tower_def.get("range", 3.0)), tower_def.get("tags", []), chain - 1))
		for h in hits:
			_apply_hit(h, tower_def, damage_mult, h != target)
		_spawn_hit_effect(target.global_position + Vector3(0, 0.8, 0), DesignTokens.ATTR_SPARK, 0.9, "spark", int(tower_def.get("tier", 1)))
		for h in hits:
			_spawn_bolt(muzzle_pos, h.global_position + Vector3(0, 0.8, 0), int(tower_def.get("tier", 1)))
		# Phase 2: one splash + one zone per attack, centered on the primary target.
		_fire_splash(target.global_position, tower_def, float(tower_def.get("damage", 0)) * damage_mult, target)
		_maybe_spawn_zone(target.global_position, tower_def)
		return
	var proj: Projectile = Projectile.new()
	proj.setup(muzzle_pos, target, float(tower_def.get("damage", 0)) * damage_mult, str(tower_def.get("damageType", "physical")), tower_def, self)
	add_child(proj)


func _apply_hit(enemy: Enemy, tower_def: Dictionary, damage_mult: float, chained: bool) -> void:
	var base: float = float(tower_def.get("damage", 0)) * damage_mult
	if chained:
		base *= 0.5
	enemy.take_damage(base, str(tower_def.get("damageType", "physical")), tower_def)
	_note_direct_kill(tower_def, enemy)


func _on_projectile_hit(proj: Projectile, target: Enemy) -> void:
	if not is_instance_valid(target) or not target.alive:
		return
	var tower_def: Dictionary = proj.attacker_def
	var dmg: float = proj.damage
	# Recompute with the projectile's stored damage (already includes mult).
	target.take_damage(dmg, proj.damage_type, tower_def)
	_note_direct_kill(tower_def, target)
	var color: Color = DesignTokens.element_color(proj.damage_type)
	_spawn_hit_effect(target.global_position + Vector3(0, 0.7, 0), color, 0.55, proj.damage_type, int(proj.attacker_def.get("tier", 1)))
	# Phase 2: splash + zone from the impact point.
	_fire_splash(target.global_position, tower_def, dmg, target)
	_maybe_spawn_zone(target.global_position, tower_def)


# ---------------------------------------------------------------- Phase 2 systems
## Splash (결-26) / zones / summons (결-22) / self-accel / kill
## resource / aura pulses. All values are data-driven from
## towers.json; missing fields mean the system does not trigger.

## ---- Splash: linear falloff 100% -> 50% at the edge, flying excluded.
func _fire_splash(center: Vector3, tower_def: Dictionary, base_damage: float, exclude: Enemy) -> void:
	var radius: float = float(tower_def.get("splashRadius", 0.0))
	if radius <= 0.0 or base_damage <= 0.0:
		return
	for e in enemies.duplicate():
		if e == exclude or not is_instance_valid(e) or not e.alive:
			continue
		if bool(e.def.get("flying", false)):
			continue # splash excludes flying (결-26)
		var d: float = center.distance_to(e.global_position) / TILE
		if d > radius:
			continue
		var falloff: float = 1.0 - 0.5 * (d / radius)
		e.take_damage(base_damage * falloff, str(tower_def.get("damageType", "physical")), tower_def)
		_note_direct_kill(tower_def, e)


## ---- Zones: ground DoT at the impact point, ticked in _tick_combat.
## Damage is direct (no dodge, no armor — like other ground DoT);
## flying enemies are excluded (결-26). A missing zoneRadius means a
## whole-field zone (sheet says 광역/전장). Zones are independent
## instances; zoneMaxStacks has no sheet value anywhere, so no cap
## is enforced (미결, GDD Ch.43).
func _maybe_spawn_zone(center: Vector3, tower_def: Dictionary) -> void:
	var dps: float = float(tower_def.get("zoneDps", 0.0))
	if dps <= 0.0:
		return
	var seconds: float = float(tower_def.get("zoneSeconds", 0.0))
	if seconds <= 0.0:
		return
	var radius: float = float(tower_def.get("zoneRadius", -1.0))
	var whole_field: bool = radius < 0.0
	var node := Node3D.new()
	var world_r: float = 30.0 if whole_field else radius * TILE
	if whole_field:
		# Center the disc on the field, not the impact point.
		node.position = Vector3(float(cols) * TILE / 2.0, 0.08, float(rows) * TILE / 2.0)
	else:
		node.position = Vector3(center.x, 0.08, center.z)
	var disc := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = world_r
	mesh.bottom_radius = world_r
	mesh.height = 0.05
	disc.mesh = mesh
	var mat := StandardMaterial3D.new()
	var col: Color = DesignTokens.element_color(str(tower_def.get("damageType", "fire")))
	mat.albedo_color = Color(col.r, col.g, col.b, 0.28)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 0.6
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(disc)
	add_child(node)
	_zones.append({"node": node, "center": center, "radius": radius, "whole_field": whole_field, "dps": dps, "time_left": seconds, "tower_def": tower_def})


func _tick_zones(delta: float) -> void:
	for i in range(_zones.size() - 1, -1, -1):
		var z: Dictionary = _zones[i]
		z["time_left"] = float(z["time_left"]) - delta
		if float(z["time_left"]) <= 0.0:
			(z["node"] as Node).queue_free()
			_zones.remove_at(i)
			continue
		var tdef: Dictionary = z["tower_def"]
		var slow_pct: float = float(tdef.get("slowPct", 0.0))
		var slow_seconds: float = float(tdef.get("slowSeconds", 2.0))
		for e in enemies.duplicate():
			if not is_instance_valid(e) or not e.alive:
				continue
			if bool(e.def.get("flying", false)):
				continue
			if not bool(z["whole_field"]):
				var d: float = (e.global_position - (z["center"] as Vector3)).length() / TILE
				if d > float(z["radius"]):
					continue
			e.take_direct_damage(float(z["dps"]) * delta)
			if slow_pct > 0.0 and e.alive:
				e.apply_slow(slow_seconds, slow_pct / 100.0)


func _clear_zones() -> void:
	for z in _zones:
		(z["node"] as Node).queue_free()
	_zones.clear()


## ---- Summons (결-22): chasers spawn when the tower fires, up to
## summonMax, one per summonCooldownSeconds. Attack 1.0/s (the sheet
## gives no chaser attack speed — plan §2-5 default); move 3 cells/s
## (implementation default, GDD Ch.43). Retarget nearest on death.
func _try_summon(tower: Tower) -> void:
	var tdef: Dictionary = tower.def
	if not tdef.has("summonMax"):
		return
	var key: int = tower.instance_id
	if wave_time < float(_summon_cooldowns.get(key, 0.0)):
		return
	var live: int = 0
	for c in _chasers:
		if int(c.get("tower_key", -1)) == key:
			live += 1
	if live >= int(tdef.get("summonMax", 2)):
		return
	_spawn_chaser(tower)
	_summon_cooldowns[key] = wave_time + float(tdef.get("summonCooldownSeconds", 10.0))


func _spawn_chaser(tower: Tower) -> void:
	var tdef: Dictionary = tower.def
	var node := Node3D.new()
	var mesh_inst := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.35
	sphere.height = 0.7
	mesh_inst.mesh = sphere
	var mat := StandardMaterial3D.new()
	var col: Color = DesignTokens.element_color(str(tdef.get("damageType", "physical")))
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 1.6
	mesh_inst.material_override = mat
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mesh_inst)
	node.position = tower.global_position + Vector3(0.5, 1.0, 0.5)
	add_child(node)
	_chasers.append({"node": node, "tower_key": tower.instance_id, "tower_def": tdef, "target": null, "time_left": float(tdef.get("summonDurationSeconds", 6.0)), "attack_cd": 0.0})
	# 4-F landing stun: stun nearby ground enemies on arrival (radius
	# 1.5 cells is an implementation default — the sheet gives none).
	if "stun" in tdef.get("statusEffects", []):
		for e in enemies:
			if is_instance_valid(e) and e.alive and not bool(e.def.get("flying", false)):
				if node.global_position.distance_to(e.global_position) / TILE <= 1.5:
					e.apply_stun(float(tdef.get("stunSeconds", 0.75)))


func _nearest_enemy_to(pos: Vector3, tags: Array) -> Enemy:
	var best: Enemy = null
	var best_d: float = 1e9
	var can_hit_flying: bool = not ("melee" in tags or "ground" in tags)
	for e in enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		if bool(e.def.get("flying", false)) and not can_hit_flying:
			continue
		if bool(e.def.get("stealth", false)) and fmod(wave_time, 6.0) < 2.0:
			continue
		var d: float = pos.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


func _tick_chasers(delta: float) -> void:
	for i in range(_chasers.size() - 1, -1, -1):
		var c: Dictionary = _chasers[i]
		var node: Node3D = c["node"] as Node3D
		c["time_left"] = float(c["time_left"]) - delta
		if float(c["time_left"]) <= 0.0 or node == null or not is_instance_valid(node):
			if node != null and is_instance_valid(node):
				node.queue_free()
			_chasers.remove_at(i)
			continue
		var tdef: Dictionary = c["tower_def"]
		var target: Enemy = c.get("target", null) as Enemy
		if target == null or not is_instance_valid(target) or not target.alive:
			target = _nearest_enemy_to(node.global_position, tdef.get("tags", []))
			c["target"] = target
		if target == null:
			continue
		var to: Vector3 = target.global_position - node.global_position
		to.y = 0.0
		var dist: float = to.length()
		if dist > 1.2 * TILE:
			node.global_position += to.normalized() * 3.0 * TILE * delta
		else:
			c["attack_cd"] = float(c.get("attack_cd", 0.0)) - delta
			if float(c["attack_cd"]) <= 0.0:
				c["attack_cd"] = 1.0
				# No summonDamage in the data (4-F) = the tower's own damage.
				var dmg: float = float(tdef.get("summonDamage", tdef.get("damage", 0)))
				target.take_damage(dmg, str(tdef.get("damageType", "physical")), tdef)
				_note_direct_kill(tdef, target)


func _clear_chasers() -> void:
	for c in _chasers:
		var node: Node3D = c["node"] as Node3D
		if node != null and is_instance_valid(node):
			node.queue_free()
	_chasers.clear()


## ---- Self-accel (4-D): +selfAccelPct attack speed per attack, up to
## +selfAccelMax. Stacks live on the tower instance and reset each wave.
func _self_accel_mult(tower: Tower) -> float:
	var pct: float = float(tower.def.get("selfAccelPct", 0.0))
	if pct <= 0.0:
		return 1.0
	var stacks: int = int(_self_accel.get(tower.instance_id, 0))
	var bonus: float = pct * float(stacks)
	var cap: float = float(tower.def.get("selfAccelMax", 0.0))
	if cap > 0.0:
		bonus = minf(bonus, cap)
	return 1.0 + bonus / 100.0


func _note_self_accel(tower: Tower) -> void:
	var pct: float = float(tower.def.get("selfAccelPct", 0.0))
	if pct <= 0.0:
		return
	var stacks: int = int(_self_accel.get(tower.instance_id, 0))
	var cap: float = float(tower.def.get("selfAccelMax", 0.0))
	var max_stacks: int = 1000000
	if pct > 0.0 and cap > 0.0:
		max_stacks = int(ceil(cap / pct))
	_self_accel[tower.instance_id] = mini(stacks + 1, max_stacks)


## ---- H-1 kill resource: every killResourceEvery direct-tower kills
## (hit sites only — zone / charmed / active kills do not count) grant
## killResourceAmount mana stones. Counter is shared per tower id.
func _note_direct_kill(tower_def: Dictionary, victim: Enemy) -> void:
	if victim == null or not is_instance_valid(victim) or victim.alive:
		return
	var every: int = int(tower_def.get("killResourceEvery", 0))
	var amount: int = int(tower_def.get("killResourceAmount", 0))
	if every <= 0 or amount <= 0:
		return
	var tid: String = str(tower_def.get("id", ""))
	var n: int = int(_kill_resource.get(tid, 0)) + 1
	if n >= every:
		mana += amount
		_show_message("%s: 처치 보상 +%d 마력석" % [str(tower_def.get("name", tid)), amount])
		n -= every
		_update_hud()
	_kill_resource[tid] = n


## ---- Aura pulses (tick): 2-K curse aura + 6-E slow aura. Both are
## passive fields that need a tick because their towers never fire a
## projectile (2-K damage 0; 6-E attackSpeed 0).
func _tick_auras(_delta: float) -> void:
	for cell in field.keys():
		var tower: Tower = field[cell]
		if not is_instance_valid(tower):
			continue
		var tdef: Dictionary = tower.def
		# 2-K: curse pulse every ~1s (plan §2-4: 공속 = 저주 적용 주기)
		# to every enemy inside auraRadius. Direct-hit curse towers
		# (damage > 0) apply their curse on hit instead.
		if float(tdef.get("curseTakenDamageUp", 0.0)) > 0.0 and float(tdef.get("damage", 0.0)) <= 0.0:
			var key: int = tower.instance_id
			if wave_time >= float(_curse_pulse.get(key, 0.0)):
				_curse_pulse[key] = wave_time + 1.0
				var radius: float = float(tdef.get("auraRadius", tdef.get("range", 3.0)))
				var dur: float = float(tdef.get("curseSeconds", 3.0))
				for e in enemies:
					if not is_instance_valid(e) or not e.alive:
						continue
					if tower.global_position.distance_to(e.global_position) / TILE <= radius:
						e.apply_curse(float(tdef.get("curseTakenDamageUp", 0.0)) / 100.0, dur)
		# 6-E: slow aura — enemies inside range move -slowAuraPct%.
		# Radius defaults to the tower's range (slowAuraRadius is not
		# in the sheet). Re-applied every tick (0.5s) while inside.
		var slow_aura: float = float(tdef.get("slowAuraPct", 0.0))
		if slow_aura > 0.0:
			var radius: float = float(tdef.get("slowAuraRadius", tdef.get("range", 5.0)))
			for e in enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				if tower.global_position.distance_to(e.global_position) / TILE <= radius:
					e.apply_slow(0.5, slow_aura / 100.0)


# ---------------------------------------------------------------- M2 systems

## ---- Dark Merchant (GDD ch.5) ----

## Roll after a wave clears (Flutter MerchantService): d6, appears on
## the threshold or higher; if absent the next threshold drops by 1
## (min 2); on appearance it resets to 4.
func _roll_merchant() -> void:
	var m: Dictionary = data.balance.get("merchant", {})
	var rolled: int = _rng.randi_range(1, int(m.get("dieSides", 6)))
	if rolled >= merchant_threshold:
		merchant_available = true
		merchant_threshold = int(m.get("appearThreshold", 4))
		_show_message("어둠의 상인이 나타났다! 상인을 눌러보세요 (주사위 %d)" % rolled)
		# 3D arrival: he slides in from the map edge (with the laugh).
		# The shop panel NEVER opens by itself — only a click does that.
		_merchant_arrive()
	else:
		merchant_available = false
		merchant_threshold = maxi(2, merchant_threshold - int(m.get("thresholdStepDown", 1)))
		_show_message("상인은 오지 않았다... (주사위 %d, 다음 목표 %d)" % [rolled, merchant_threshold])


func _merchant_limit() -> int:
	var m: Dictionary = data.balance.get("merchant", {})
	return int(m.get("purchaseLimitPerStage", int(data.balance.get("merchantPurchaseLimitPerStage", 3))))


func _show_merchant_panel() -> void:
	if _merchant_panel != null and merchant_available:
		_refresh_upgrade_rows()
		_merchant_panel.visible = true


## ---- Upgrade Merchant (2026-11-26) ----
## Buy one level of a tier track. The merchant's 3-per-stage purchase
## limit covers the special goods (exchange / boss scroll) ONLY and
## deliberately does NOT apply here; cost escalation (+20%/level) is
## the limiter instead. The level, price and displayed bonus refresh
## immediately, and the purchase is persisted at once (GameState +
## save) so a mid-stage quit keeps it; the stage-clear checkpoint
## carries it to the next stage.
func _on_upgrade_buy(tier: int, track: String) -> void:
	if not merchant_available:
		return
	if tier < 1 or tier > 6 or (track != "attack" and track != "speed"):
		return
	var cost: int = _tier_upgrade_cost(tier, track)
	if mana < cost:
		_show_message("마력석이 부족합니다")
		return
	mana -= cost
	var arr: Array = tier_upgrades.get(track, [])
	while arr.size() < 6:
		arr.append(0)
	arr[tier - 1] = int(arr[tier - 1]) + 1
	tier_upgrades[track] = arr
	if _gs != null:
		_gs.set("tier_upgrades", tier_upgrades.duplicate(true))
		_gs.save_game()
	var track_name: String = "공격력" if track == "attack" else "공속"
	var pct: int = int(round(100.0 * (0.05 * float(arr[tier - 1]))))
	sound.play("click")
	_show_message("T%d %s 업그레이드 Lv %d (+%d%%)" % [tier, track_name, int(arr[tier - 1]), pct])
	_refresh_upgrade_rows()
	_update_hud()


func _refresh_upgrade_rows() -> void:
	for row in _upgrade_rows:
		var tier: int = int(row.get("tier", 1))
		var track: String = str(row.get("track", "attack"))
		var lv: int = _tier_upgrade_level(tier, track)
		var pct: int = int(round(100.0 * (0.05 * float(lv))))
		var track_name: String = "공격력" if track == "attack" else "공속"
		var label: Label = row.get("label") as Label
		var button: Button = row.get("button") as Button
		if label != null:
			label.text = "T%d %s · Lv %d (+%d%%)" % [tier, track_name, lv, pct]
		if button != null:
			var cost: int = _tier_upgrade_cost(tier, track)
			button.text = "구매 · 마력석 %d" % cost
			button.disabled = mana < cost


func _on_merchant_exchange_ether(amount: int) -> void:
	if not merchant_available:
		return
	if merchant_purchases >= _merchant_limit():
		_show_message("이번 스테이지 구매 한도에 도달했습니다")
		return
	var rate: int = int(data.balance.get("exchangeRateManaToEther", 20))
	var cost: int = amount * rate
	if mana < cost:
		_show_message("마력석이 부족합니다")
		return
	mana -= cost
	ether += amount
	merchant_purchases += 1
	sound.play("click")
	_show_message("환전 완료: 마력석 %d → 에테르 %d" % [cost, amount])
	_update_hud()


func _on_merchant_exchange_mana(amount: int) -> void:
	if not merchant_available:
		return
	if merchant_purchases >= _merchant_limit():
		_show_message("이번 스테이지 구매 한도에 도달했습니다")
		return
	if ether < amount:
		_show_message("에테르가 부족합니다")
		return
	var rate: int = int(data.balance.get("exchangeRateManaToEther", 20))
	ether -= amount
	mana += amount * rate
	merchant_purchases += 1
	sound.play("click")
	_show_message("환전 완료: 에테르 %d → 마력석 %d" % [amount, amount * rate])
	_update_hud()


func _on_merchant_buy_scroll() -> void:
	if not merchant_available:
		return
	if merchant_purchases >= _merchant_limit():
		_show_message("이번 스테이지 구매 한도에 도달했습니다")
		return
	var cost: int = int(data.balance.get("bossScrollEtherCost", 25))
	if ether < cost:
		_show_message("에테르가 부족합니다")
		return
	ether -= cost
	boss_scrolls += 1
	merchant_purchases += 1
	sound.play("merchant")
	_show_message("보스 소환 스크롤 구매! 다음 보스 웨이브에 추가 보스 등장")
	_update_hud()


## ---- Well of Desire (GDD ch.12) ----

func _show_well_panel() -> void:
	# The well is ALWAYS usable — prep AND combat, unlimited uses
	# (user clarification 2026-11-25). Opening it never pauses battle.
	if _well_panel != null and (phase == "prep" or phase == "fighting"):
		_well_panel.visible = true


func _on_well_bet(bet: int) -> void:
	if phase != "prep" and phase != "fighting":
		return
	var well: Dictionary = data.balance.get("well", {})
	# Godot's JSON parser returns every number as a float, so the
	# bets array is [10.0, 30.0, 50.0] — normalize to ints before
	# the membership check (bets.has(10) is false against 10.0).
	var bets: Array = []
	for b in well.get("bets", [10, 30, 50]):
		bets.append(int(b))
	if not bets.has(bet):
		return
	if mana < bet:
		_show_message("마력석이 부족합니다")
		return
	# Fixed odds (EV exactly 1.00): jackpot 4% (7x), big 12% (3x),
	# small 18% (2x), miss 66% (0x).
	var draw: float = _rng.randf()
	var outcome: String = "miss"
	var mult: int = 0
	var acc: float = float(well.get("jackpot", 0.04))
	if draw < acc:
		outcome = "jackpot"
		mult = 7
	else:
		acc += float(well.get("big", 0.12))
		if draw < acc:
			outcome = "big"
			mult = 3
		else:
			acc += float(well.get("small", 0.18))
			if draw < acc:
				outcome = "small"
				mult = 2
	var payout: int = bet * mult
	mana += payout - bet
	var label: String = {"jackpot": "잭팟 7배!", "big": "대박 3배!", "small": "소박 2배", "miss": "꽝... 우물이 마력석을 삼켰다"}[outcome]
	_show_message("욕망의 우물: %s (+%d 마력석)" % [label, payout])
	if _well_result != null:
		_well_result.text = "욕망의 우물: %s (+%d 마력석)" % [label, payout]
	sound.play("stage_clear" if outcome == "jackpot" else ("wave_clear" if mult > 0 else "click"))
	_update_hud()


## ---- M3: quit to lobby ----

func _on_quit_pressed() -> void:
	# The attempt is discarded (no checkpoint write). Reset the
	# speed scale first.
	_paused = false
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file("res://scenes/lobby.tscn")


## ---- M2: field-wide actives (6-tier / hidden) ----

## Remaining cooldown (seconds) for a tower instance's active; 0 = ready.
func _active_remaining(instance_id: int) -> float:
	var ready: float = float(_active_cooldowns.get(instance_id, 0.0))
	return maxf(0.0, ready - wave_time)


func _on_active_pressed() -> void:
	if selected_tower == null or not is_instance_valid(selected_tower):
		return
	if phase != "fighting":
		_show_message("전투 중에만 발동할 수 있습니다")
		return
	var active: Dictionary = selected_tower.def.get("active", {})
	if active.is_empty():
		return
	if _active_remaining(selected_tower.instance_id) > 0.0:
		_show_message("%s 재사용 대기 중입니다" % str(active.get("name", "")))
		return
	# H-1: with several bench towers the PLAYER chooses which one to
	# consume — open the picker; no cooldown is spent without a choice.
	if str(active.get("kind", "")) == "scrapStorm" and bench.size() > 1:
		_show_scrap_picker()
		return
	_activate_selected_active(-1)


func _show_scrap_picker() -> void:
	if _scrap_panel == null or _scrap_box == null:
		return
	# Rebuild the list: keep the panel title (first child) and the
	# cancel button; drop any tower buttons from a previous opening.
	# Free IMMEDIATELY, not queue_free: a same-frame re-open (e.g.
	# the rebuild after a bench sale while the picker is open, ch.
	# 33) must not leave the old buttons listed alongside the new
	# ones — queued-for-deletion children still count as children
	# until the frame ends. These are sibling buttons, never the one
	# emitting the current signal, so immediate free is safe.
	for child in _scrap_box.get_children():
		if child != _scrap_cancel and child != _scrap_box.get_child(0):
			child.free()
	for i in range(bench.size()):
		var tdef: Dictionary = bench[i]
		var idx: int = i
		# Picker lists STACKS, not duplicate entries: a stack of N
		# shows "×N" and consuming it decrements the stack by one.
		var picker_text: String = "%s (%s)" % [str(tdef.get("name", "?")), DesignTokens.grade_name(tdef)]
		if _bench_enhance_at(i) > 0:
			picker_text += " 강화 +%d" % _bench_enhance_at(i)
		if _bench_count_at(i) > 1:
			picker_text += " ×%d" % _bench_count_at(i)
		var b: Button = _make_button(picker_text)
		b.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
		b.pressed.connect(func() -> void:
			_scrap_panel.visible = false
			_activate_selected_active(idx))
		_scrap_box.add_child(b)
		_scrap_box.move_child(_scrap_cancel, -1)
	_scrap_panel.visible = true


## Whole-field damage that cannot be dodged (GDD: whole-field actives,
## like ground DoT zones and applied DoTs, are never dodged).
## Optional status riders apply after the hit, only to survivors.
func _damage_all_enemies(amount: float, damage_type: String, burn_dps: float = 0.0, burn_seconds: float = 0.0, stun_seconds: float = 0.0, slow_seconds: float = 0.0) -> void:
	var color: Color = DesignTokens.element_color(damage_type)
	for e in enemies.duplicate():
		if not is_instance_valid(e) or not e.alive:
			continue
		e.take_damage(amount, damage_type, {}, false)
		if not e.alive:
			continue
		if burn_seconds > 0.0:
			e.apply_burn(burn_dps, burn_seconds)
		if stun_seconds > 0.0:
			e.apply_stun(stun_seconds)
		if slow_seconds > 0.0:
			e.apply_slow(slow_seconds)
		# M5: whole-field actives are T6/H ultimates — tier 6 bursts.
		_spawn_hit_effect(e.global_position + Vector3(0, 0.8, 0), color, 1.2, damage_type, 6)


func _activate_selected_active(bench_idx: int) -> void:
	if selected_tower == null or not is_instance_valid(selected_tower):
		return
	if phase != "fighting":
		return
	var tower_def: Dictionary = selected_tower.def
	var active: Dictionary = tower_def.get("active", {})
	if active.is_empty():
		return
	if _active_remaining(selected_tower.instance_id) > 0.0:
		return
	var kind: String = str(active.get("kind", ""))
	var message: String = "%s 발동! %s" % [str(tower_def.get("name", "")), str(active.get("name", ""))]
	match kind:
		"asgardLegion":
			# 6-A Asgard (reworked 2026-11-25): whole-field lightning
			# damage + a temporary Asgard dummy in EVERY empty
			# buildable slot for [durationSeconds]. Dummies share the
			# real 6-A stats; the original towers are untouched.
			_damage_all_enemies(float(active.get("damage", 1200)), "spark")
			_spawn_asgard_dummies()
			_dummies_until = wave_time + float(active.get("durationSeconds", 5))
			message += " (전격 + 아스가르드 %d기 소환)" % _dummy_cells.size()
		"fireBurst":
			# 6-B Surtr: whole-field fire damage + 5s burn.
			_damage_all_enemies(float(active.get("damage", 1600)), "fire", float(active.get("burnDps", 20)), float(active.get("burnSeconds", 5)))
		"freeze":
			# 6-C Jormungandr: freeze 3s, then slow 5s after the thaw.
			for e in enemies.duplicate():
				if is_instance_valid(e) and e.alive:
					e.apply_stun(float(active.get("freezeSeconds", 3)))
					e.apply_slow(float(active.get("freezeSeconds", 3)) + float(active.get("slowSeconds", 5)))
					_spawn_hit_effect(e.global_position + Vector3(0, 0.8, 0), DesignTokens.ATTR_FROST, 1.0, "frost", 6) # 6-C: tier 6 burst
		"timeWarp":
			# 6-D Deus Ex Machina: reset all tower cooldowns + attack
			# speed x2 for [durationSeconds].
			for cell in field.keys():
				var t: Tower = field[cell]
				if is_instance_valid(t):
					t.cooldown = 0.0
			for cell in _dummy_cooldowns.keys():
				_dummy_cooldowns[cell] = 0.0
			_atk_buff_until = wave_time + float(active.get("durationSeconds", 10))
		"scrapStorm":
			# H-1: consume the bench tower the player chose (bench_idx).
			# No choice + several bench towers is refused by the picker
			# before this is reached; a single bench tower is consumed
			# directly. Cancel costs nothing and spends no cooldown.
			if bench.is_empty():
				_show_message("대기석에 소모할 타워가 없습니다")
				return
			var consumed: Dictionary = {}
			if bench_idx >= 0 and bench_idx < bench.size():
				# Stack-aware: takes ONE tower out of the stack.
				consumed = _bench_take_at(bench_idx)
			elif bench.size() == 1:
				# One stack left (any count): no choice to make, take one.
				consumed = _bench_take_at(0)
			else:
				_show_message("소모할 대기석 타워를 선택하세요")
				return
			var consumed_tier: int = int(data.tower(str(consumed.get("id", ""))).get("tier", 1))
			var dmg: float = float(consumed_tier) * float(active.get("damagePerTier", 400))
			_damage_all_enemies(dmg, "physical")
			_refresh_bench()
			message += " (%s 소모)" % str(consumed.get("name", "?"))
		"charm":
			# H-2 Dollmaker: charm the furthest-progress enemy for 5s.
			var target: Enemy = null
			var best: float = -1.0
			for e in enemies:
				if is_instance_valid(e) and e.alive and e.distance > best:
					best = e.distance
					target = e
			if target == null:
				_show_message("매혹할 적이 없습니다")
				return
			target.apply_charm(float(active.get("durationSeconds", 5)), target.max_hp * 0.10)
		"chimera":
			# H-3 Chimera: one random element per activation.
			# fire -> burn 5s; frost -> freeze 2s + slow 3s;
			# spark -> stun 1s (no chain target for a whole-field hit).
			var element: String = ["fire", "frost", "spark"][_rng.randi_range(0, 2)]
			match element:
				"fire":
					_damage_all_enemies(float(active.get("damage", 1400)), "fire", float(active.get("burnDps", 20)), float(active.get("burnSeconds", 5)))
					message += " (화염)"
				"frost":
					_damage_all_enemies(float(active.get("damage", 1400)), "frost", 0.0, 0.0, float(active.get("freezeSeconds", 2)), float(active.get("freezeSeconds", 2)) + float(active.get("slowSeconds", 3)))
					message += " (서리)"
				"spark":
					_damage_all_enemies(float(active.get("damage", 1400)), "spark", 0.0, 0.0, 1.0)
					message += " (번개)"
		"pushback":
			# H-4 Dimensional Rift Ark: push every enemy back toward
			# its entrance; pushbackResist reduces it (결-34/35:
			# elite 0.5x, mid-boss 0.3x, final boss immune 0x).
			# Missing field = old behavior (boss 0.5x, others 1.0x).
			# Progress never drops below 0.
			var frac: float = float(active.get("pushbackFraction", 0.25))
			for e in enemies:
				if not is_instance_valid(e) or not e.alive:
					continue
				var resist: float = float(e.def.get("pushbackResist", 0.5 if bool(e.def.get("isBoss", false)) else 0.0))
				var back: float = e.path_total * frac * (1.0 - resist)
				e.distance = maxf(0.0, e.distance - back)
		"timeStop":
			# 6-E Chronos: freeze ALL enemies for timeStopSeconds.
			# Time stop is not a stun — controlResist does not reduce it.
			for e in enemies:
				if is_instance_valid(e) and e.alive:
					e.apply_time_stop(float(active.get("timeStopSeconds", 1.5)))
		"abyssKernel":
			# H-5 Belphegor: whole-field damage = maxHpPct of max HP.
			for e in enemies.duplicate():
				if not is_instance_valid(e) or not e.alive:
					continue
				e.take_direct_damage(e.max_hp * float(active.get("maxHpPct", 0.08)))
		_:
			return
	_active_cooldowns[selected_tower.instance_id] = wave_time + float(active.get("cooldownSeconds", 45))
	sound.play_active(kind)
	_show_message(message)
	_update_hud()


## ---- 6-A Asgard dummies ----

## One simple Asgard totem mesh (stacked boxes, vertex colors) + one
## glow-core mesh, rendered as two MultiMeshes — 2 draw calls TOTAL
## no matter how many dummies (a full Tower node per dummy would be
## ~5 draws each and blow the <200 budget with 70+ empty slots).
func _build_dummy_meshes() -> void:
	if _dummy_mesh != null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_box(st, Vector3(0, 0.7, 0), Vector3(0.9, 1.2, 0.9), Color(0.45, 0.3, 0.75)) # violet body
	_st_box(st, Vector3(0, 0.25, 0), Vector3(1.0, 0.12, 1.0), Color(0.8, 0.65, 0.25)) # gold base band
	_st_box(st, Vector3(0, 1.35, 0), Vector3(0.7, 0.25, 0.7), Color(0.8, 0.65, 0.25)) # gold cap
	_dummy_mesh = st.commit()
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_box(st2, Vector3(0, 0.85, 0), Vector3(0.4, 0.5, 0.4), Color(0.7, 0.85, 1.0)) # bright core
	_dummy_glow_mesh = st2.commit()
	_dummy_mm = MultiMesh.new()
	_dummy_mm.transform_format = MultiMesh.TRANSFORM_3D
	_dummy_mm.mesh = _dummy_mesh
	_dummy_glow_mm = MultiMesh.new()
	_dummy_glow_mm.transform_format = MultiMesh.TRANSFORM_3D
	_dummy_glow_mm.mesh = _dummy_glow_mesh
	_dummy_mm_node = MultiMeshInstance3D.new()
	_dummy_mm_node.multimesh = _dummy_mm
	_dummy_mm_node.material_override = _vertex_color_material(0.35, 0.55)
	_dummy_mm_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dummy_mm_node.visible = false
	add_child(_dummy_mm_node)
	_dummy_glow_mm_node = MultiMeshInstance3D.new()
	_dummy_glow_mm_node.multimesh = _dummy_glow_mm
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(0.7, 0.85, 1.0)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(0.7, 0.85, 1.0)
	glow_mat.emission_energy_multiplier = 2.0
	_dummy_glow_mm_node.material_override = glow_mat
	_dummy_glow_mm_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dummy_glow_mm_node.visible = false
	add_child(_dummy_glow_mm_node)


func _update_dummy_multimesh() -> void:
	if _dummy_mm == null or _dummy_mm_node == null:
		return
	var n: int = _dummy_cells.size()
	_dummy_mm.instance_count = n
	_dummy_glow_mm.instance_count = n
	for i in range(n):
		var t := Transform3D(Basis(), cell_to_world(_dummy_cells[i]))
		_dummy_mm.set_instance_transform(i, t)
		_dummy_glow_mm.set_instance_transform(i, t)
	_dummy_mm_node.visible = n > 0
	_dummy_glow_mm_node.visible = n > 0


func _spawn_asgard_dummies() -> void:
	_clear_dummies()
	_build_dummy_meshes()
	for y in range(rows):
		for x in range(cols):
			var cell: Vector2i = Vector2i(x, y)
			if is_slot_cell(cell) and not field.has(cell):
				_dummy_cells.append(cell)
				_dummy_cooldowns[cell] = 0.0
	_update_dummy_multimesh()


func _clear_dummies() -> void:
	_dummy_cells.clear()
	_dummy_cooldowns.clear()
	_dummies_until = 0.0
	_update_dummy_multimesh()


## Per-element impact burst. Fire: big + long + bright core.
## Frost: pale burst + flat shatter ring. Spark: bright white core +
## fast outer flash. Physical: single burst. Capped at 24 concurrent
## effects so a busy fight cannot blow the draw budget (each burst
## is 1 draw while alive).
func _spawn_hit_effect(pos: Vector3, color: Color, size: float, damage_type: String = "physical", tier: int = 1) -> void:
	if _effects.size() >= 24:
		return
	# M5 tier scaling: higher tiers burst bigger (element coloring
	# unchanged). Callers pass the attacking tower's tier; whole-
	# field actives pass 6, enemy death bursts stay tier 1.
	var s: float = size * tier_visual_scale(tier)
	match damage_type:
		"fire":
			_spawn_burst(pos, color, s * 1.35, 0.35)
			_spawn_burst(pos, Color(1.0, 0.85, 0.4), s * 0.6, 0.20)
		"frost":
			_spawn_burst(pos, Color(0.75, 0.9, 1.0), s, 0.30)
			_spawn_burst(pos, color, s * 1.5, 0.30, true)
		"spark":
			_spawn_burst(pos, Color(1.0, 0.98, 0.85), s * 0.55, 0.15, false, 3.5)
			_spawn_burst(pos, color, s, 0.22)
		_:
			_spawn_burst(pos, color, s, 0.25)


func _spawn_burst(pos: Vector3, color: Color, size: float, life: float, flat: bool = false, emission: float = 2.0) -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = emission
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.3 * size
	sphere.height = 0.6 * size
	mesh.mesh = sphere
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.position = pos
	add_child(mesh)
	_effects.append({"node": mesh, "time_left": life, "max_time": life, "from_scale": 1.0, "mat": mat, "kind": "burst", "flat": flat})


## Lightning arc between two points: a thin emissive box that only
## fades (it never scales — its length IS the distance). 1 draw.
## M5: the bolt's THICKNESS scales with the attacking tower's tier.
func _spawn_bolt(from_pos: Vector3, to_pos: Vector3, tier: int = 1) -> void:
	if _effects.size() >= 24:
		return
	var dist: float = from_pos.distance_to(to_pos)
	if dist < 0.2:
		return
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.98, 0.85, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.95, 0.6)
	mat.emission_energy_multiplier = 3.0
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	var thick: float = 0.08 * tier_visual_scale(tier)
	box.size = Vector3(thick, thick, 1.0)
	mesh.mesh = box
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	mesh.global_position = (from_pos + to_pos) * 0.5
	mesh.scale = Vector3(1.0, 1.0, dist)
	mesh.look_at(to_pos, Vector3.UP)
	_effects.append({"node": mesh, "time_left": 0.12, "max_time": 0.12, "mat": mat, "kind": "bolt"})


# ---------------------------------------------------------------- summon / bench / placement

func _on_summon_pressed() -> void:
	var cost: int = int(data.balance.get("summonCost", 30))
	if mana < cost:
		_show_message("마력석이 부족합니다")
		return
	mana -= cost
	var ids: Array = data.tier1_ids()
	var picked: String = ids[_rng.randi_range(0, ids.size() - 1)]
	_bench_add(data.tower(picked), 0) # fresh summons are never reinforced; identical summons stack
	# Gallery unlock: a summoned tower counts as obtained.
	if _gs != null and _gs.has_method("mark_tower_obtained"):
		_gs.call("mark_tower_obtained", picked)
	sound.play("summon")
	_show_message("소환! %s (대기석으로)" % str(data.tower(picked).get("name", "?")))
	_refresh_bench()
	_update_hud()


func _on_bench_pressed(idx: int) -> void:
	if idx < 0 or idx >= bench.size():
		return
	# Toggle off only when re-clicking the SAME stack while placing
	# it: two stacks can share one def (same id, different
	# enhancement level), so the stack index — not def equality —
	# disambiguates them.
	if not placing_def.is_empty() and placing_def == bench[idx] and _placing_idx == idx:
		_cancel_placing()
		return
	# Otherwise the click opens the bench tower's info panel (ch. 33)
	# — the SAME selection panel as a field tower, with 배치하기 +
	# 판매. Placing starts from the panel's 배치하기 button.
	_select_bench(idx)


## Open the selection panel for a BENCH stack (ch. 33). Any placing
## in progress is cancelled first — one active intent at a time —
## so the ghost never lingers behind the panel.
func _select_bench(idx: int) -> void:
	_cancel_placing()
	_deselect()
	_selected_bench_idx = idx
	_refresh_bench_selection()
	_select_panel.visible = true
	_refresh_bench_card_styles()


## Fill the selection panel for the selected bench stack: same name
## + stats lines as a field tower (plus the ×N count), but no fusion
## (fusion anchors on a FIELD tower), no active, no enhance — those
## need a placed tower. 배치하기 + 판매 stay.
## ---- Tower info-panel stat block (2026-11-30, user request) ----
## Base stats + crit + one effect line per mechanic the tower has.
## Every number comes straight from towers.json (Phase 2 fields
## included) — the panel never invents values. Used by both the
## field-tower and bench-stack selection refreshes.
func _fmt_num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return str(snappedf(v, 0.01))


func _tower_stats_text(tdef: Dictionary, enh_lv: int) -> String:
	var lines: Array = []
	var dmg: float = float(tdef.get("damage", 0))
	var aspd: float = float(tdef.get("attackSpeed", 0.0))
	var rng: float = float(tdef.get("range", 0.0))
	var crit: float = float(tdef.get("critChance", 0.0))
	var base: String = "공격력 %s · 공격속도 %s · 사거리 %s" % [_fmt_num(dmg), _fmt_num(aspd), _fmt_num(rng)]
	if crit > 0.0:
		base += " · 치명타 %d%%" % int(round(crit * 100.0))
	lines.append(base)
	var dt: String = str(LobbyScript.DAMAGE_TYPE_KR.get(str(tdef.get("damageType", "none")), "보조"))
	var role: String = str(LobbyScript.ROLE_KR.get(str(tdef.get("role", "dealer")), "공격"))
	var sub: String = "속성 %s · 역할 %s" % [dt, role]
	if enh_lv > 0:
		sub += " · 강화 +%d (공격력 +%d%%)" % [enh_lv, enh_lv * 10]
	lines.append(sub)
	var chain: int = int(tdef.get("chainTargets", 0))
	if chain > 0:
		lines.append("연쇄 %d대상" % chain)
	if float(tdef.get("splashRadius", 0.0)) > 0.0:
		lines.append("범위 피해 (반경 %s칸, 외곽 50%%)" % _fmt_num(float(tdef.get("splashRadius", 0.0))))
	if float(tdef.get("zoneDps", 0.0)) > 0.0:
		if tdef.has("zoneRadius"):
			lines.append("장판 초당 %s (지속 %s초, 반경 %s칸)" % [_fmt_num(float(tdef.get("zoneDps", 0.0))), _fmt_num(float(tdef.get("zoneSeconds", 0.0))), _fmt_num(float(tdef.get("zoneRadius", 0.0)))])
		else:
			lines.append("장판 초당 %s (지속 %s초, 전장 전체)" % [_fmt_num(float(tdef.get("zoneDps", 0.0))), _fmt_num(float(tdef.get("zoneSeconds", 0.0)))])
	if float(tdef.get("burnDps", 0.0)) > 0.0 or "burn" in tdef.get("statusEffects", []):
		var bdps: float = float(tdef.get("burnDps", data.balance.get("burnDps", 3.0)))
		var bsec: float = float(tdef.get("burnSeconds", data.balance.get("burnSeconds", 3.0)))
		var bmax: int = int(tdef.get("burnMaxStacks", 1))
		lines.append("화상 초당 %s (%s초, 최대 %d중첩)" % [_fmt_num(bdps), _fmt_num(bsec), bmax])
	if "slow" in tdef.get("statusEffects", []) or float(tdef.get("slowPct", 0.0)) > 0.0:
		var spct: float = float(tdef.get("slowPct", 50.0))
		var ssec: float = float(tdef.get("slowSeconds", data.balance.get("slowSeconds", 2.0)))
		lines.append("적 이동속도 -%s%% (%s초)" % [_fmt_num(spct), _fmt_num(ssec)])
	if "stun" in tdef.get("statusEffects", []):
		var schance: float = float(tdef.get("stunChance", 0.15))
		var ssec2: float = float(tdef.get("stunSeconds", data.balance.get("stunSeconds", 1.0)))
		lines.append("스턴 %d%% 확률 (%s초)" % [int(round(schance * 100.0)), _fmt_num(ssec2)])
	if float(tdef.get("curseTakenDamageUp", 0.0)) > 0.0:
		lines.append("저주: 받는 피해 +%s%% (%s초)" % [_fmt_num(float(tdef.get("curseTakenDamageUp", 0.0))), _fmt_num(float(tdef.get("curseSeconds", 3.0)))])
	if "defenseDown" in tdef.get("statusEffects", []) or float(tdef.get("defenseDownPct", 0.0)) > 0.0:
		lines.append("방어 -%s%% (%s초)" % [_fmt_num(float(tdef.get("defenseDownPct", 25.0))), _fmt_num(float(tdef.get("defenseDownSeconds", 3.0)))])
	if tdef.has("summonMax"):
		var sdam: float = float(tdef.get("summonDamage", dmg))
		lines.append("소환: %d기 (%s초, 타당 %s)" % [int(tdef.get("summonMax", 2)), _fmt_num(float(tdef.get("summonDurationSeconds", 6.0))), _fmt_num(sdam)])
	var aura_r: String = _fmt_num(float(tdef.get("auraRadius", rng)))
	if float(tdef.get("buffAttackSpeed", 0.0)) > 0.0:
		lines.append("주변 아군 공속 +%s%% (반경 %s칸)" % [_fmt_num(float(tdef.get("buffAttackSpeed", 0.0)) * 100.0), aura_r])
	if float(tdef.get("buffDamage", 0.0)) > 0.0:
		lines.append("주변 아군 공격력 +%s%% (반경 %s칸)" % [_fmt_num(float(tdef.get("buffDamage", 0.0)) * 100.0), aura_r])
	if float(tdef.get("maxHpPct", 0.0)) > 0.0:
		var mline: String = "타격당 최대체력 %s%% 피해" % _fmt_num(float(tdef.get("maxHpPct", 0.0)))
		if float(tdef.get("bossMaxHpPct", 0.0)) > 0.0:
			mline += " (보스 %s%%)" % _fmt_num(float(tdef.get("bossMaxHpPct", 0.0)))
		lines.append(mline)
	if float(tdef.get("executeHpPct", 0.0)) > 0.0:
		lines.append("체력 %s%% 이하 일반몹 즉사" % _fmt_num(float(tdef.get("executeHpPct", 0.0))))
	if int(tdef.get("killResourceEvery", 0)) > 0:
		lines.append("처치 %d기당 마력석 +%d" % [int(tdef.get("killResourceEvery", 0)), int(tdef.get("killResourceAmount", 0))])
	if float(tdef.get("selfAccelPct", 0.0)) > 0.0:
		lines.append("타격당 공속 +%s%% (최대 +%s%%)" % [_fmt_num(float(tdef.get("selfAccelPct", 0.0))), _fmt_num(float(tdef.get("selfAccelMax", 0.0)))])
	if int(tdef.get("resourcePerWave", 0)) > 0:
		lines.append("웨이브당 마력석 +%d" % int(tdef.get("resourcePerWave", 0)))
	if float(tdef.get("slowAuraPct", 0.0)) > 0.0:
		lines.append("상시 적 이속 -%d%% 오라 (반경 %s칸)" % [int(round(float(tdef.get("slowAuraPct", 0.0)))), aura_r])
	var active: Dictionary = tdef.get("active", {})
	if not active.is_empty():
		var aline: String = "액티브: %s (재사용 %d초" % [str(active.get("name", "")), int(active.get("cooldownSeconds", 45))]
		if float(active.get("timeStopSeconds", 0.0)) > 0.0:
			aline += " · 적 시간정지 %s초" % _fmt_num(float(active.get("timeStopSeconds", 0.0)))
		if float(active.get("maxHpPct", 0.0)) > 0.0:
			aline += " · 전장 최대체력 %s%% 피해" % _fmt_num(float(active.get("maxHpPct", 0.0)) * 100.0)
		if float(active.get("damage", 0.0)) > 0.0:
			aline += " · 전장 피해 %s" % _fmt_num(float(active.get("damage", 0.0)))
		if float(active.get("freezeSeconds", 0.0)) > 0.0:
			aline += " · 빙결 %s초" % _fmt_num(float(active.get("freezeSeconds", 0.0)))
		if float(active.get("durationSeconds", 0.0)) > 0.0:
			aline += " · 지속 %s초" % _fmt_num(float(active.get("durationSeconds", 0.0)))
		aline += ")"
		lines.append(aline)
	return "\n".join(lines)


func _refresh_bench_selection() -> void:
	if _selected_bench_idx < 0 or _selected_bench_idx >= bench.size() or _select_name == null:
		return
	var tdef: Dictionary = bench[_selected_bench_idx]
	var enh_lv: int = _bench_enhance_at(_selected_bench_idx)
	var count: int = _bench_count_at(_selected_bench_idx)
	_select_name.text = "%s (%s)%s%s" % [str(tdef.get("name", "?")), DesignTokens.grade_name(tdef), (" 강화 +%d" % enh_lv) if enh_lv > 0 else "", (" ×%d" % count) if count > 1 else ""]
	_select_name.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
	_select_stats.text = _tower_stats_text(tdef, enh_lv)
	if _enhance_button != null:
		_enhance_button.visible = false
	if _active_button != null:
		_active_button.visible = false
	if _bench_place_button != null:
		_bench_place_button.visible = true
	if _sell_button != null:
		_sell_button.text = "판매 (+%d 마력석)" % _sell_refund()
	for child in _fusion_box.get_children():
		child.queue_free()
	var note: Label = _make_label()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.text = "융합·강화는 필드에 배치한 뒤 가능합니다"
	_fusion_box.add_child(note)


## Panel's 배치하기: arm placing for the selected bench stack (the
## old _on_bench_pressed body, now behind one explicit tap) and close
## the panel — the ghost + pads show where the tower will go. The
## bench card stays highlighted while placing (the selection index is
## kept — _deselect() clears it, so it is set again right after).
func _on_bench_place_pressed() -> void:
	if _selected_bench_idx < 0 or _selected_bench_idx >= bench.size():
		return
	var idx: int = _selected_bench_idx
	placing_def = bench[idx]
	_placing_idx = idx
	_deselect()
	_selected_bench_idx = idx
	_show_message("%s 배치 중 — 빈 패드를 클릭하세요" % str(placing_def.get("name", "?")))
	_show_ghost()
	_update_pad_visibility()
	_update_range_aura()
	_refresh_bench_card_styles()


func _cancel_placing() -> void:
	placing_def = {}
	_placing_idx = -1
	_hide_ghost()
	_update_pad_visibility()
	_update_range_aura()


func _show_ghost() -> void:
	_hide_ghost()
	ghost = Node3D.new()
	var cyl: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.7
	mesh.bottom_radius = 0.8
	mesh.height = 1.0
	cyl.mesh = mesh
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(DesignTokens.ETHER, 0.45) # ether ghost
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyl.material_override = mat
	cyl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.add_child(cyl)
	add_child(ghost)


func _update_pad_visibility() -> void:
	# Slot pads are hidden by default (the field reads as a normal
	# map, not a checkerboard) and appear only while placing a tower.
	if _pad_mesh != null:
		_pad_mesh.visible = not placing_def.is_empty()


func _hide_ghost() -> void:
	if ghost != null and is_instance_valid(ghost):
		ghost.queue_free()
	ghost = null


func _place_tower_at(cell: Vector2i) -> bool:
	if placing_def.is_empty():
		return false
	if locked_cells.has(cell):
		_show_message("봉인된 칸입니다 — 먼저 클릭해서 마력석 %d개로 해금하세요" % locked_unlock_cost)
		return false
	if not is_slot_cell(cell) or field.has(cell):
		_show_message("여기에는 지을 수 없습니다")
		return false
	var tower: Tower = Tower.new()
	tower.setup(placing_def, cell)
	# The placed tower inherits the bench entry's carried reinforcement
	# level (campaign carryover). Removal is stack-aware: _bench_take_at
	# takes ONE tower out of the stack at place_idx.
	var place_idx: int = _placing_idx if (_placing_idx >= 0 and _placing_idx < bench.size() and bench[_placing_idx] == placing_def) else bench.find(placing_def)
	tower.enhance_level = _bench_enhance_at(place_idx)
	add_child(tower)
	tower.position = cell_to_world(cell)
	field[cell] = tower
	if place_idx >= 0:
		# Stack-aware: takes ONE tower out of the stack (the stack
		# stays, count -1, until the last one is placed).
		_bench_take_at(place_idx)
	else:
		bench.erase(placing_def)
	_cancel_placing()
	# The placed stack may have vanished (count 0) and the indices
	# shift — nothing stays picked after a placement.
	_selected_bench_idx = -1
	sound.play("click")
	_refresh_bench()
	_update_hud()
	return true


# ---------------------------------------------------------------- selection / fusion / sell

func _select_tower(tower: Tower) -> void:
	_deselect()
	selected_tower = tower
	tower.set_selected(true)
	_refresh_selection()
	_select_panel.visible = true
	_update_range_aura()


func _deselect() -> void:
	if selected_tower != null and is_instance_valid(selected_tower):
		selected_tower.set_selected(false)
	selected_tower = null
	_selected_bench_idx = -1
	if _select_panel != null:
		_select_panel.visible = false
	_update_range_aura()
	_refresh_bench_card_styles()


func _refresh_selection() -> void:
	if selected_tower == null or _select_name == null:
		return
	# Field mode: no 배치하기 button, and the sell label carries the
	# live refund (follows balance.json if it ever changes).
	if _bench_place_button != null:
		_bench_place_button.visible = false
	if _sell_button != null:
		_sell_button.text = "판매 (+%d 마력석)" % _sell_refund()
	var tdef: Dictionary = selected_tower.def
	var enh_lv: int = int(selected_tower.enhance_level)
	_select_name.text = "%s (%s)%s" % [str(tdef.get("name", "?")), DesignTokens.grade_name(tdef), (" 강화 +%d" % enh_lv) if enh_lv > 0 else ""]
	_select_name.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
	_select_stats.text = _tower_stats_text(tdef, enh_lv)
	# M4 gimmick note for the selected tower's cell.
	var sel_cell: Vector2i = _field_cell_of(selected_tower)
	var gimmick_note: String = ""
	if altar_cells.has(sel_cell):
		gimmick_note = "\n고대 제단: 공격력 +20%"
	elif not high_ground_cells.is_empty() and not high_ground_cells.has(sel_cell):
		gimmick_note = "\n사막 평지: 사거리 −15% (고지대는 정상)"
	elif high_ground_cells.has(sel_cell):
		gimmick_note = "\n모래 언덕 고지대: 사거리 정상"
	if frosted_cells.has(sel_cell):
		gimmick_note += "\n혹한: 공격속도 −40%"
	if gimmick_note != "":
		_select_stats.text += gimmick_note
	# 강화 button: attack towers only (support towers deal no damage,
	# so +10% damage would do nothing); disabled without a stone or
	# at max level.
	if _enhance_button != null:
		var enh: Dictionary = data.balance.get("enhance", {})
		var max_level: int = int(enh.get("maxLevel", 5))
		var is_support: bool = str(tdef.get("damageType", "")) == "none"
		_enhance_button.visible = not is_support
		if is_support:
			pass
		elif enh_lv >= max_level:
			_enhance_button.text = "강화 MAX (+%d)" % enh_lv
			_enhance_button.disabled = true
		else:
			_enhance_button.text = "강화 +%d → +%d (강화석 1)" % [enh_lv, enh_lv + 1]
			_enhance_button.disabled = enhance_stones < int(enh.get("stoneCost", 1))
	# M2: active button — visible only for towers with an active
	# (6-tier and hidden). Its label/cooldown refresh in _update_hud.
	if _active_button != null:
		var active: Dictionary = tdef.get("active", {})
		_active_button.visible = not active.is_empty()
		if not active.is_empty():
			_active_name = str(active.get("name", ""))
			_active_button.text = "액티브: %s" % _active_name
	for child in _fusion_box.get_children():
		child.queue_free()
	var anchor_id: String = str(tdef.get("id", ""))
	var any_recipe: bool = false
	for recipe in data.recipes_with_ingredient(anchor_id):
		any_recipe = true
		var result_def: Dictionary = data.tower(str(recipe.get("resultId", "")))
		var needs: Array = []
		for ing in recipe.get("ingredients", []):
			var need_id: String = str(ing.get("towerId", ""))
			var need_count: int = int(ing.get("count", 1))
			if need_id == anchor_id:
				need_count -= 1
			if need_count > 0:
				needs.append({"id": need_id, "count": need_count})
		var available: bool = _can_fuse(needs)
		# One-line label: measured in the Compatibility renderer,
		# every extra text line on a Button costs ~3 draw calls
		# (10 two-line buttons pushed the open panel to ~210 draws;
		# one line reads ~180). 2026-11-30 (user): NO recipe is
		# shown here — only the result name, with " · 부족" when
		# the ingredients are missing. What the recipe needs lives
		# in the recipe book (the 조합식 button under this box).
		# Availability is also shown by the ether border / dim state.
		var label_text: String = "융합 → %s" % str(result_def.get("name", "?"))
		if not available:
			label_text += " · 부족"
		var b: Button = _make_button(label_text)
		b.clip_text = true
		b.disabled = not available
		if available:
			# Fusion-ready recipes read ether (guide ch. 10.3).
			DesignTokens.style_button(b, DesignTokens.SURFACE_RAISED, DesignTokens.ETHER,
				DesignTokens.TEXT_PRIMARY, DesignTokens.SURFACE_RAISED, DesignTokens.BG_FIELD)
		var rec: Dictionary = recipe
		b.pressed.connect(func() -> void: _fuse_selected(rec))
		_fusion_box.add_child(b)
	if not any_recipe:
		var none_label: Label = _make_label()
		none_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none_label.text = "이 타워로는 융합할 수 없습니다"
		_fusion_box.add_child(none_label)


## Defensive read of the parallel bench_enhance array: direct
## bench.append callers (tests) may leave it shorter than bench.
func _bench_enhance_at(i: int) -> int:
	if i >= 0 and i < bench_enhance.size():
		return int(bench_enhance[i])
	return 0


func _count_available(tower_id: String) -> int:
	var count: int = 0
	for i in range(bench.size()):
		if str(bench[i].get("id", "")) == tower_id:
			count += _bench_count_at(i) # stacks count N, not 1
	for cell in field.keys():
		var t: Tower = field[cell]
		if t != selected_tower and is_instance_valid(t) and str(t.def.get("id", "")) == tower_id:
			count += 1
	return count


func _can_fuse(needs: Array) -> bool:
	for n in needs:
		if _count_available(str(n["id"])) < int(n["count"]):
			return false
	return true


func _fuse_selected(recipe: Dictionary) -> void:
	if selected_tower == null:
		return
	var anchor_id: String = str(selected_tower.def.get("id", ""))
	var needs: Array = []
	for ing in recipe.get("ingredients", []):
		var need_id: String = str(ing.get("towerId", ""))
		var need_count: int = int(ing.get("count", 1))
		if need_id == anchor_id:
			need_count -= 1
		if need_count > 0:
			needs.append({"id": need_id, "count": need_count})
	if not _can_fuse(needs):
		_show_message("재료가 부족합니다")
		return
	# Consume partners: bench first, then field. The result keeps the
	# HIGHER reinforcement level of the anchor and every consumed
	# partner (bench partners carry their carried-over level too).
	var kept_enh: int = int(selected_tower.enhance_level)
	for n in needs:
		var remaining: int = int(n["count"])
		# Bench first (stack-aware: each take removes ONE tower
		# from a matching stack, keeping the highest level seen).
		while remaining > 0:
			var taken: Dictionary = _bench_take_id(str(n["id"]))
			if taken.is_empty():
				break
			kept_enh = maxi(kept_enh, int(taken.get("enhance", 0)))
			remaining -= 1
		if remaining > 0:
			for cell in field.keys():
				if remaining <= 0:
					break
				var t: Tower = field[cell]
				if t != selected_tower and is_instance_valid(t) and str(t.def.get("id", "")) == str(n["id"]):
					kept_enh = maxi(kept_enh, int(t.enhance_level))
					field.erase(cell)
					t.queue_free()
					remaining -= 1
	# Upgrade the anchor in place.
	var result_def: Dictionary = data.tower(str(recipe.get("resultId", "")))
	# Proposed ([제안]) towers are never fusable (defense in depth —
	# recipes_with_ingredient already filters them from the panel).
	if str(result_def.get("status", "")) == "proposed":
		_show_message("아직 확정되지 않은 조합입니다")
		return
	var cell: Vector2i = selected_tower.slot
	var pos: Vector3 = selected_tower.global_position
	var old_instance_id: int = selected_tower.instance_id
	selected_tower.queue_free()
	field.erase(cell)
	var upgraded: Tower = Tower.new()
	upgraded.setup(result_def, cell)
	# The upgraded tower keeps the anchor's instance id, so an
	# in-flight active cooldown follows the tower, not the slot.
	upgraded.instance_id = old_instance_id
	# ...and the higher reinforcement level of anchor / partners.
	upgraded.enhance_level = kept_enh
	add_child(upgraded)
	upgraded.position = pos
	field[cell] = upgraded
	discovered_recipes[str(recipe.get("resultId", ""))] = true
	# M3: persist the recipe unlock (GameState, if present).
	if _gs != null and _gs.has_method("unlock_recipe"):
		_gs.call("unlock_recipe", str(recipe.get("resultId", "")))
	# Gallery unlock: a fused tower counts as obtained.
	if _gs != null and _gs.has_method("mark_tower_obtained"):
		_gs.call("mark_tower_obtained", str(recipe.get("resultId", "")))
	sound.play("fusion")
	_spawn_hit_effect(pos + Vector3(0, 1.0, 0), DesignTokens.ETHER_LIGHT, 1.4) # fusion reads ether (ch. 10.3)
	_show_message("융합 성공! %s" % str(result_def.get("name", "?")))
	_select_tower(upgraded)
	_refresh_bench()
	_update_hud()


## Reinforcement (2026-11-25): 1 강화석 raises the selected tower
## +1 level (+10% damage, max +5). Stones come only from boss kills
## (mid 1, final 2) — the merchant's boss scroll is how you get more.
func _on_enhance_pressed() -> void:
	if selected_tower == null or not is_instance_valid(selected_tower):
		return
	# NOTE: no is_temporary guard — Tower has no such property, and
	# 6-A dummies live in the MultiMesh, never in the field dict, so a
	# selected tower is always a real tower. (The old sell guard had
	# the same latent crash; removed there too.)
	var enh: Dictionary = data.balance.get("enhance", {})
	var max_level: int = int(enh.get("maxLevel", 5))
	var cost: int = int(enh.get("stoneCost", 1))
	if str(selected_tower.def.get("damageType", "")) == "none":
		_show_message("지원 타워는 강화할 수 없습니다")
		return
	if selected_tower.enhance_level >= max_level:
		_show_message("이미 최대 강화입니다")
		return
	if enhance_stones < cost:
		_show_message("강화석이 부족합니다 (보스를 처치하세요)")
		return
	enhance_stones -= cost
	selected_tower.enhance_level += 1
	sound.play("fusion")
	_show_message("%s 강화 +%d!" % [str(selected_tower.def.get("name", "?")), selected_tower.enhance_level])
	_refresh_selection()
	_update_hud()


func _on_sell_pressed() -> void:
	# Bench mode (ch. 33): the panel shows a bench stack, so the
	# sale comes out of the bench, not the field.
	if _selected_bench_idx >= 0:
		_sell_bench_selected()
		return
	if selected_tower == null:
		return
	# NOTE: 6-A Asgard dummies live in the MultiMesh, never in the
	# field dict, so a selected tower is always a real tower. (The old
	# `is_temporary` guard was removed: Tower has no such property and
	# selling any tower crashed on it.)
	var cell: Vector2i = selected_tower.slot
	field.erase(cell)
	selected_tower.queue_free()
	mana += _sell_refund()
	_deselect()
	sound.play("click")
	_show_message("판매 완료 (+%d 마력석)" % _sell_refund())
	_update_hud()


## Sell ONE tower out of the selected bench stack (ch. 33): the
## refund mirrors the field sale EXACTLY — flat sellRefund, no
## tier/level scaling (see _sell_refund). Count decrements; the
## stack vanishes at 0 and the panel closes instead of showing a
## ghost entry. If the stack survives, the panel refreshes with the
## new ×N count. The H-1 scrap picker (which lists bench stacks)
## is rebuilt if it is open, so it never shows a stale count.
func _sell_bench_selected() -> void:
	var idx: int = _selected_bench_idx
	if idx < 0 or idx >= bench.size():
		_deselect()
		return
	var tid: String = str(bench[idx].get("id", ""))
	var level: int = _bench_enhance_at(idx)
	var refund: int = _sell_refund()
	_bench_take_at(idx) # one tower out of the stack; stack vanishes at 0
	mana += refund
	sound.play("click")
	_show_message("판매 완료 (+%d 마력석)" % refund)
	_refresh_bench()
	_update_hud()
	if _scrap_panel != null and _scrap_panel.visible:
		_show_scrap_picker()
	var rest_idx: int = _bench_find_stack(tid, level)
	if rest_idx >= 0:
		_selected_bench_idx = rest_idx
		_refresh_bench_selection()
		_refresh_bench_card_styles()
	else:
		_deselect()


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	# Stage 1 prototype, backdrop mode: the camera is locked to the
	# image viewpoint — wheel zoom is ignored here (clicks still
	# work: well / merchant / towers must stay playable).
	if prototype_mode == PROTO_BACKDROP and event is InputEventMouseButton:
		var mb0: InputEventMouseButton = event
		if mb0.button_index == MOUSE_BUTTON_WHEEL_UP or mb0.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			ortho_size = clampf(ortho_size - 2.0, 12.0, 30.0) # max zoom-out 30, not 40: the field must never shrink to an island in empty lawn
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			ortho_size = clampf(ortho_size + 2.0, 12.0, 30.0)
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pressing = true
				_dragging = false
				_press_pos = mb.position
			else:
				if _pressing and not _dragging:
					_on_click(mb.position)
				_pressing = false
				_dragging = false
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _pressing:
			if mm.position.distance_to(_press_pos) > 8.0:
				_dragging = true
			if _dragging and prototype_mode != PROTO_BACKDROP:
				# Pan the camera with the drag (grab-the-world: the
				# content follows the cursor). Horizontal used
				# dx = -relative.x; vertical must use the same sign
				# convention — dy = +relative.y — because the
				# camera's up vector already points up-screen.
				# (Was dy = -relative.y, which inverted up/down.)
				var dx: float = -mm.relative.x
				var dy: float = mm.relative.y
				var scale_f: float = ortho_size / 720.0
				var right: Vector3 = camera.global_transform.basis.x
				var up: Vector3 = camera.global_transform.basis.y
				var move: Vector3 = (right * dx + up * dy) * scale_f
				move.y = 0.0
				cam_target += move
				_clamp_camera()
				_update_camera()
		_update_ghost_hover(mm.position)
		_update_tower_hover(mm.position)


## Placement hotkeys (2026-12-02): number keys 1-0 pick bench stacks
## in order (1 = first stack ... 9 = ninth, 0 = tenth); Esc cancels
## placing, then deselects. No pre-existing key bindings were found
## in battle.gd / lobby.gd / game_state.gd or project.godot, so
## nothing collides. Echo (key repeat) is ignored; the keys do
## nothing while the stage is won/lost.
func _unhandled_key_input(event: InputEvent) -> void:
	if phase == "won" or phase == "lost":
		return
	var k: InputEventKey = event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
			_hotkey_place(k.keycode - KEY_1)
		KEY_0:
			_hotkey_place(9)
		KEY_ESCAPE:
			_on_escape_pressed()


## Any battle popup open? Hotkeys refuse while one is (the recipe
## book, merchant, well and scrap picker all cover the screen and
## swallow clicks — a hotkey arming a placement behind them would
## be invisible). The recipe book's outside-click catcher is NOT
## in this list: it closes on the click itself, it is not a panel.
func _any_battle_popup_open() -> bool:
	if _recipe_panel != null and _recipe_panel.visible:
		return true
	if _merchant_panel != null and _merchant_panel.visible:
		return true
	if _well_panel != null and _well_panel.visible:
		return true
	if _scrap_panel != null and _scrap_panel.visible:
		return true
	return false


## Arm placing for bench stack `idx` (or toggle it off if that stack
## is already being placed). Same end state as clicking the card and
## then 배치하기: the ghost + pads show, the panel closes, the card
## stays highlighted until the tower lands or placing is cancelled.
func _hotkey_place(idx: int) -> void:
	if _any_battle_popup_open():
		return
	if idx < 0 or idx >= bench.size():
		return
	if not placing_def.is_empty() and _placing_idx == idx:
		_cancel_placing()
		_deselect()
		_refresh_bench_card_styles()
		return
	_deselect()
	placing_def = bench[idx]
	_placing_idx = idx
	_selected_bench_idx = idx
	_show_message("%s 배치 중 — 빈 패드를 클릭하세요" % str(placing_def.get("name", "?")))
	_show_ghost()
	_update_pad_visibility()
	_update_range_aura()
	_refresh_bench_card_styles()


## Esc priority: close the recipe book first (it covers the screen),
## then cancel a placement in progress, then deselect whatever is
## picked. NPC panels keep their own close paths (their X buttons);
## Esc does not touch them.
func _on_escape_pressed() -> void:
	if _recipe_panel != null and _recipe_panel.visible:
		_close_battle_recipe_book()
		return
	if not placing_def.is_empty():
		_cancel_placing()
		_deselect()
		_refresh_bench_card_styles()
		return
	_deselect()


func _ray_to_ground(screen_pos: Vector2) -> Vector3:
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var dir: Vector3 = camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return Vector3.INF
	var t: float = -origin.y / dir.y
	if t < 0.0:
		return Vector3.INF
	return origin + dir * t


func _update_ghost_hover(screen_pos: Vector2) -> void:
	if ghost == null or placing_def.is_empty():
		return
	var ground: Vector3 = _ray_to_ground(screen_pos)
	if ground == Vector3.INF:
		ghost.visible = false
		return
	ghost.visible = true
	var cell: Vector2i = world_to_cell(ground)
	if is_slot_cell(cell) and not field.has(cell):
		ghost.global_position = cell_to_world(cell)
	else:
		ghost.global_position = Vector3(ground.x, 0.0, ground.z)
	_update_range_aura()


## ---- Tower hover / selection / range aura (2026-12-02) ----
## Field towers only; bench cards have their own hover/selection
## (see _refresh_bench_card_styles). The click picking below reuses
## the same 1.1-world-unit radius _on_click uses, so hover and click
## always agree about which tower the cursor means.

## The tower whose ground point is within 1.1 of `ground`, or null.
func _tower_at_ground(ground: Vector3) -> Tower:
	for key in field.keys():
		var t: Tower = field[key]
		if is_instance_valid(t) and t.global_position.distance_to(ground) < 1.1:
			return t
	return null


## Mouse-over highlight: thin pale ring on the tower under the cursor.
## Called from _unhandled_input on mouse motion; cleared when the
## cursor moves over any HUD control (see _process) or leaves the
## field. While placing, the hover ring still works — it marks a
## placed tower, not the ghost.
func _update_tower_hover(screen_pos: Vector2) -> void:
	if phase == "won" or phase == "lost":
		_clear_tower_hover()
		return
	var ground: Vector3 = _ray_to_ground(screen_pos)
	if ground == Vector3.INF:
		_clear_tower_hover()
		return
	var t: Tower = _tower_at_ground(ground)
	if t == _hovered_tower:
		return
	_clear_tower_hover()
	_hovered_tower = t
	if _hovered_tower != null:
		_hovered_tower.set_hovered(true)


func _clear_tower_hover() -> void:
	if _hovered_tower != null and is_instance_valid(_hovered_tower):
		_hovered_tower.set_hovered(false)
	_hovered_tower = null


## Range aura: ONE reusable flat disc (1 draw call when visible) that
## shows the selected tower's attack range on the ground — or the
## placing ghost's range while a bench tower is being placed.
## Shape follows the floor-ring convention: a 2:1 ellipse lying on the
## ground (PlaneMesh scaled x=radius, z=radius*0.5). Radius is the
## tower's EFFECTIVE range in world units: range cells x TILE (2.0),
## with the S5 flat-ground -15% applied through _gimmick_range, so
## the aura always matches what targeting actually uses (identical
## to the raw range on Stage 1, which has no gimmick).
func _range_aura_radius(tower: Tower) -> float:
	return _gimmick_range(tower, _field_cell_of(tower)) * TILE


func _range_cells_for_def(tdef: Dictionary, cell: Vector2i) -> float:
	var r: float = float(tdef.get("range", 3.0))
	if not high_ground_cells.is_empty() and not high_ground_cells.has(cell):
		return r * FLAT_RANGE_MULT
	return r


func _range_aura_texture() -> Texture2D:
	if _range_aura_tex != null:
		return _range_aura_tex
	# 128x128 radial gradient, white: solid-ish center fading to
	# transparent at the edge, with a slightly brighter rim (r 0.86)
	# so the range boundary reads.
	var size: int = 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c: float = float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var d: float = Vector2(float(x) + 0.5 - c, float(y) + 0.5 - c).length() / c
			var a: float = 0.0
			if d < 1.0:
				a = 0.65 * (1.0 - d * d)
				if d > 0.84 and d < 0.97:
					a = maxf(a, 0.9)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_range_aura_tex = ImageTexture.create_from_image(img)
	return _range_aura_tex


func _build_range_aura() -> void:
	if _range_aura != null:
		return
	_range_aura = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	_range_aura.mesh = plane
	_range_aura_mat = StandardMaterial3D.new()
	_range_aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_range_aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_range_aura_mat.albedo_color = Color(1.0, 0.85, 0.4, 0.75)
	_range_aura_mat.albedo_texture = _range_aura_texture()
	_range_aura.material_override = _range_aura_mat
	_range_aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_range_aura.visible = false
	add_child(_range_aura)


## Reposition / show / hide the aura for the current state. Priority:
## placing ghost > selected tower > hidden.
func _update_range_aura() -> void:
	_build_range_aura()
	if _range_aura == null:
		return
	if not placing_def.is_empty() and ghost != null and is_instance_valid(ghost) and ghost.visible:
		var cell: Vector2i = world_to_cell(ghost.global_position)
		var r: float = _range_cells_for_def(placing_def, cell) * TILE
		_range_aura.global_position = Vector3(ghost.global_position.x, 0.05, ghost.global_position.z)
		_range_aura.scale = Vector3(r, 1.0, r * 0.5)
		_range_aura.visible = true
		return
	if selected_tower != null and is_instance_valid(selected_tower):
		var r2: float = _range_aura_radius(selected_tower)
		_range_aura.global_position = selected_tower.global_position + Vector3(0, 0.05, 0)
		_range_aura.scale = Vector3(r2, 1.0, r2 * 0.5)
		_range_aura.visible = true
		return
	_range_aura.visible = false


func _on_click(screen_pos: Vector2) -> void:
	if phase == "won" or phase == "lost":
		return
	var ground: Vector3 = _ray_to_ground(screen_pos)
	if ground == Vector3.INF:
		return
	# 3D NPCs first (works for mouse AND touch — taps arrive here via
	# emulate_mouse_from_touch): the well is always clickable, the
	# merchant only while he is present. A click toggles the panel and
	# cancels placement; the panel never opens by itself.
	# M5: click radii match the new plazas (well plaza r 2.6,
	# merchant stall r 2.6) instead of the bare objects.
	if _well_node != null and _well_node.visible and ground.distance_to(_well_pos) < 2.6:
		_cancel_placing()
		if _well_panel != null:
			_well_panel.visible = not _well_panel.visible
			if _well_panel.visible:
				sound.play("click")
		return
	if _merchant_state == 2 and _merchant_root != null and ground.distance_to(_merchant_root.position) < 2.2:
		_cancel_placing()
		if _merchant_panel != null:
			_merchant_panel.visible = not _merchant_panel.visible
			if _merchant_panel.visible:
				sound.play("click")
		return
	# M5: tapping the empty stall (he is away) says when he comes
	# back — the stall is a landmark now, so a tap on it should
	# answer instead of silently doing nothing.
	if _merchant_state != 2 and _merchant_stall != null and ground.distance_to(_merchant_spot) < 2.6:
		_show_message("어둠의 상인은 웨이브가 끝나면 찾아옵니다")
		return
	var cell: Vector2i = world_to_cell(ground)
	# S6 sealed slot: clicking it (while not placing a tower) spends
	# mana to break the rockfall open. Placing on it stays blocked.
	if locked_cells.has(cell) and placing_def.is_empty():
		try_unlock_locked_slot(cell)
		return
	# Clicked a placed tower? Select it.
	var clicked_tower: Tower = _tower_at_ground(ground)
	if clicked_tower != null:
		if not placing_def.is_empty():
			return
		_select_tower(clicked_tower)
		sound.play("click")
		return
	if not placing_def.is_empty():
		_place_tower_at(cell)
		return
	# Clicked empty ground: deselect (and close any NPC panel).
	_deselect()
	if _merchant_panel != null:
		_merchant_panel.visible = false
	if _well_panel != null:
		_well_panel.visible = false


func _on_start_wave_pressed() -> void:
	if phase != "prep":
		return
	sound.play("click")
	var bonus: int = mini(8, 2 * int(prep_time_left / 5.0))
	start_wave(bonus)


# ---------------------------------------------------------------- headless smoke-test helpers

## Fast-forwards the battle for testing: places starter towers and
## auto-starts waves. Returns a stats dictionary.
## Static draw-call estimate for the M1 <200 budget, mirroring what
## the perf overlay's RENDER_TOTAL_DRAW_CALLS_IN_FRAME counts: one
## draw per visible mesh surface, plus one more per surface for every
## shadow-casting mesh (the sun's shadow pass re-draws casters).
## Excludes bench-preview SubViewports (their own viewports) and the
## 2D HUD CanvasLayer, so the live overlay reads a little higher.
## Accuracy notes (draw-call audit 2026-11-26, verified live under
## Xvfb against Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME):
##  * A Label3D with an outline costs TWO draws (text + outline),
##    not one — every tower/NPC name label has outline_size 8.
##  * A Sprite3D that casts shadows (the enemy HP bar used to) costs
##    one extra shadow draw; HP bars now have cast_shadow OFF.
##  * Visibility is hierarchical: a node under a hidden parent (e.g.
##    the merchant's body while he is away) renders nothing, so the
##    estimate uses is_visible_in_tree() when the battle is in the
##    tree and falls back to the node's own flag when it is not.
##  * The sun uses one orthogonal shadow map (see _build_lights), so
##    each caster costs exactly 1 shadow draw. Remaining known gap:
##    the live renderer frustum-culls ~3 off-screen meshes the
##    estimate still counts, and the sky background (+1 live) is not
##    counted — net accuracy is about +/-3 in the busy states.
## Returns {"base": n, "shadow": n, "total": n}.
func estimate_draw_calls() -> Dictionary:
	var base: int = 0
	var shadow: int = 0
	var in_tree: bool = is_inside_tree()
	var stack: Array = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if _est_visible(mi, in_tree) and mi.mesh != null:
				var surfaces: int = mi.mesh.get_surface_count()
				base += surfaces
				if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					shadow += surfaces
		elif n is MultiMeshInstance3D:
			var mmi := n as MultiMeshInstance3D
			if _est_visible(mmi, in_tree) and mmi.multimesh != null and mmi.multimesh.mesh != null:
				# A MultiMesh draws all its instances in ONE instanced
				# draw call per surface — do NOT multiply by instance_count.
				var s2: int = mmi.multimesh.mesh.get_surface_count()
				base += s2
				if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					shadow += s2
		elif n is Sprite3D:
			var sp := n as Sprite3D
			if _est_visible(sp, in_tree):
				base += 1
				if sp.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					shadow += 1
		elif n is Label3D:
			var lb := n as Label3D
			if _est_visible(lb, in_tree):
				# Outline is a second draw (text + outline).
				base += 2 if lb.outline_size > 0 else 1
		for c in n.get_children():
			stack.append(c)
	return {"base": base, "shadow": shadow, "total": base + shadow}


## Hierarchical visibility for the estimator: nodes hidden only by
## an ancestor render nothing, but a lone `visible` flag is all we
## have when the battle is not inside the tree yet.
func _est_visible(n: Node3D, in_tree: bool) -> bool:
	if in_tree:
		return n.is_visible_in_tree()
	return n.visible


func debug_simulate() -> Dictionary:
	# Place 3 summoned towers on the first free slots.
	for i in range(3):
		if mana < int(data.balance.get("summonCost", 30)):
			break
		_on_summon_pressed()
		if bench.is_empty():
			break
		placing_def = bench[0]
		for y in range(rows):
			var placed: bool = false
			for x in range(cols):
				var cell: Vector2i = Vector2i(x, y)
				if is_slot_cell(cell) and not field.has(cell):
					_place_tower_at(cell)
					placed = true
					break
			if placed:
				break
		_cancel_placing()
	return {"mana": mana, "bench": _bench_total_count(), "field": field.size(), "wave": wave_index, "phase": phase}
