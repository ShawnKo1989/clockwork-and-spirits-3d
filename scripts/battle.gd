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
## truth lives in lobby.gd (TOWER_ART, gallery). The
## build list reads it through this preload (same pattern as SettingsPanel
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
var core_cells: Dictionary = {} # Vector2i -> true; EVERY core in the stage (stages.json "cores"). core_cell is cores[0] (main path end).
var tall_pad_cells: Dictionary = {} # Vector2i -> true; tall hill pads (stages.json "tallPads": S6 squares, S9 corner squares, S10 core ring)
# --- M4: stage gimmicks (GDD 9.6 / 11장) ---
var altar_cells: Dictionary = {} # S3: Vector2i -> true; towers here deal +20% damage
var high_ground_cells: Dictionary = {} # S5: Vector2i -> true; towers here keep full range
var locked_cells: Dictionary = {} # S6: Vector2i -> true while still sealed (rockfall)
var locked_cells_order: Array = [] # Array[Vector2i], fixed MultiMesh instance order for locked rocks
var locked_unlock_cost: int = 2 # S6: evolution stones per sealed slot (2026-12-03, Ch.71, user: was 마력석 30)
var _locked_rocks_mm: MultiMeshInstance3D = null
var frosted_cells: Dictionary = {} # S8: Vector2i -> true while the frost debuff is active
var _frost_markers: Array = [] # Array[MeshInstance3D], ice discs over frosted slots
const FROST_ATK_SPEED_MULT: float = 0.6 # S8 혹한: attack speed x0.6 (-40%) on frosted slots
const FLAT_RANGE_MULT: float = 0.85 # S5 평지: range -15% off high ground
const ALTAR_DAMAGE_MULT: float = 1.2 # S3 제단: +20% damage
const SECONDARY_SPAWN_DELAY: float = 2.5 # GDD 9.6: secondary entrances start 2-3s late

var ether: int = 0
var lives: int = 20
var max_lives: int = 20 # P-HP passives raise the cap (20 -> 25 -> 30 -> 40); lives starts at max_lives
var wave_index: int = 0 # RETIRED counter, kept for test compat: 0 = not started, 1 = flood running. There are no waves anymore.
var phase: String = "prep" # prep | fighting | won | lost
var prep_time_left: float = -1.0 # Lucky Defense: -1 = build phase (no timer); never counts down

var field: Dictionary = {} # Vector2i -> Tower
var enemies: Array = [] # Array[Enemy]
var spawn_events: Array = [] # {time, enemy_id, pathIdx, lane, hpScale, speedScale}
var spawn_timer: float = 0.0
var wave_time: float = 0.0 # combat clock since the flood started (Flutter _waveTime; resets at start, never per wave now)
## No-wave flood state (2026-12-02): one continuous spawn queue
## built at start from every wave def of the stage (mid bosses
## dropped, final boss appended last). Stage totals (2026-12-03,
## user: +200 mobs per stage): S1 800, S2 1000, ... S10 2600
## (see _flood_target_total). Ch.87 (2026-12-04, user): +300 mobs
## on every stage — base 500 -> 800, step stays +200.
const FLOOD_SPAWN_INTERVAL := 0.05 # (2026-12-03, Ch.69, user): one mob every 0.05s, individually — no bursts, no lines. 800 mobs take 40s to pour in at 20/s (same inflow as the old 10/0.5s bursts, but 1-by-1). Kept as ONE constant so the interval is easy to tune later — the user will try 0.05s first and may lower it further. Entrance is wide, so each mob spawns at a random lateral position across the full entrance width.
## STAGE-2 WIDE ROAD (2026-12-03, user: every mob road must be
## 3+ cells wide — was: only the first 5 cells of each entrance
## flared, then the road narrowed back to 1 cell). The 1.9 ribbon
## is capped by the hill-pad slopes (visible ~1.22 half-width),
## so widening the ribbon alone changes nothing — the
## roadbed itself must widen. A wide-road stage's data carries
## `roadbedCells` (flat, non-buildable ground: the full 3-cell
## band flanking every route's centerline; S2 75 cells, S3 60,
## S1 115); here the ribbon stays at 2.9 half-width (≈3 cells,
## TILE 2.0) along the WHOLE route — no taper — and the flood
## lanes stay spread to ±2.4 the whole way, so mobs pour in
## 5-across and stay spread. The choke ribbon pinch is skipped
## on wide-road stages (the road never narrows); the lane choke
## taper in enemy.gd still bunches mobs at the merge — the
## bottleneck is the merge, not a narrow road. Stage-3 joined
## the wide road in Ch.55 (2026-12-03); stage-1 joins it in
## Ch.61 (2026-12-03, user: simple U-shape, every road 3+
## cells): _wide_road_stage covers stages 1-3; the S2_*
## constant names are kept so the stage-2 probes keep passing.
const S2_LANE_FLARE_MAX := 2.4 # mob-center lateral max on S2 (whole route, was: mouth only)
const S2_RIBBON_FLARE_HALF_W := 2.9 # S2 ribbon half-width (whole route, was: mouth only)
## STAGE-1 PILOT size/width tuning (2026-12-02, user final spec):
##  * map 16x17 (2026-12-02, user: "too long, shorten by ~1/3 and
##    make the whole map a bit bigger/wider" — was 10x26; length
##    26 -> 17, width 10 -> 16, area 260 -> 272). Path stays 61
##    cells (3 legs now, 5 bends), so mob travel time — and
##    difficulty — is unchanged; slots 199 -> 211. Entrance +
##    ribbon wider so the flood fills the path side-to-side.
##  * Ch.61 (2026-12-03, user: simple U-shape, every road 3+
##    cells): map 28x13, legs rows 3/9 (6 apart, so a mid tower
##    covers both legs — the serpentine's double-dip), path 58
##    cells, 2 bends, slots 191, roadbed 115. Stage-1 joins the
##    wide road (2.9 ribbon, ±2.4 lanes); flat pads stay.
##  * mobs x0.7 and towers x0.8 — flood stages ONLY (other stages
##    keep their sizes; both scales are applied in _spawn_enemy /
##    _place_tower_at, gated on _is_flood_stage).
const FLOOD_MOB_SCALE := 0.7
const FLOOD_TOWER_SCALE := 0.8
const FLOOD_RIBBON_HALF_W := 1.9 # PREVIEW ONLY (2026-12-02, user feedback): path wider still — was 1.35 (pilot), 0.95 before. Pads are raised above the ribbon (y 0.14) so the wider road never buries them.
## Classic stages (2-10, 2026-12-03): hill-pad top heights. The
## pads are raised hills, clearly above the path ribbon (0.12) and
## the mob waypoints (0.35); tall pads higher still. Stage 1 keeps
## flat pads (pad_top_y returns 0 there).
const PAD_HILL_TOP_Y := 0.5
const PAD_TALL_TOP_Y := 0.85
const FLOOD_BOSS_DELAY := 3.0 # seconds after the last mob before the final boss walks in
const CHOKE_FROM_FRAC := 0.55 # choke window along the main path (ribbon narrows + lanes converge here)
const CHOKE_TO_FRAC := 0.70
## Separation (2026-12-03, Ch.69, user: fluid individual movement):
## neighbours closer than SEP_DIST push apart laterally. Spatial
## hash cell size + max lateral push (world units). O(n) via the
## grid — safe at 800-2600 mobs.
const SEP_DIST: float = 0.9
const SEP_CELL: float = 2.0
const SEP_MAX_PUSH: float = 0.9
## Flood stages (2026-12-02 pilot, 2026-12-03 round 50: stage-2
## joins, Ch.55: stage-3 joins): the no-wave flood runs on
## stages 1-3. Stages 4-10 keep the old wave combat and their
## old maps.
## _is_flood_stage is set in _ready from the stage id; every
## wave/flood branch keys off it. Carryover removal is NOT
## pilot-limited — it is global.
## _flat_pads (stage-1 ONLY): flat disc pads + minimal pilot
## decor stay stage-1-only. Stage-2/3 flood keeps hill pads
## (0.5, blocks 0.85) and the classic procedural scenery.
var _is_flood_stage: bool = false
var _is_stage2: bool = false # stage-2 only: kept for the stage-2 probes
var _wide_road_stage: bool = false # stages 1-3: wide-road flare + roadbed (S2_* constants)
var roadbed_cells: Dictionary = {} # wide-road stage roadbed (flat, non-buildable)
var _flat_pads: bool = true
## S1 pilot flood tuning — PREVIEW ONLY (2026-12-02, user feedback):
##  * 800 mobs (was ~100): the queue cycles the wave-def mix to
##    reach the target (S1 defs hold 185 non-boss).
##  * Ch.69 (2026-12-03, user): ONE mob every 0.05s, individually
##    (was bursts of 10 every 0.5s — 50 bursts, the whole flood out
##    in ~25s at 20/s). Now still ~25s at 20/s, but 1-by-1 — the
##    user tried 0.2s, then 0.1s, and settled on 0.05s first to keep
##    the flood feeling, and may lower it further. Each spawn picks
##    a random lateral position across the full entrance width and
##    the mob order is shuffled, so nothing arrives in a line.
##  * S1 flood speed x1.2 (was x0.7 tutorial pace) — the whole field
##    moves faster; boss x0.5 (was x0.35).
##  * progress HP scale caps at wave 3 (x1.19), boss included
##    (~1071 HP — at full final-wave scale x2.17 / ~1955 HP the
##    boss reached the core with ~1100 HP left even at x0.35
##    walk speed, because towers cover only ~58% of the path).
##    At cap 4 the upgraded test field still leaked out at t=79
##    (70 kills).
const FLOOD_SCALE_CAP_WAVE := 3.0
const FLOOD_SPEED_MULT := 1.2 # PREVIEW ONLY: flood mobs move x1.2 (was x0.7 tutorial pace)
const FLOOD_BOSS_SPEED_MULT := 1.2 # = FLOOD_SPEED_MULT (2026-12-03, user: "보스 이동속도 일반몹이랑 동일하게 하라고 했는데, 왜 이렇게 느려?" — the boss spawned last and alone at 1.0 while the flood ran at 1.2, so it trailed behind by itself; at 1.2 it runs at the flood pace and catches the flood tail instead of trailing alone. Was 1.0, and 0.5 before that on top of the boss def's own 0.5 moveSpeed, so the boss crawled at ~1/4 flood speed; def moveSpeed is 1.0 now)
var _flood_total: int = 0 # non-boss mobs planned for this stage
var _flood_spawned: int = 0 # non-boss mobs actually spawned
var _final_boss_id: String = "" # the stage's last-wave boss (the ONLY boss now)
var _final_boss_spawned: bool = false
var _final_boss_dead: bool = false
## Ch.59: the final boss ESCAPED (reached the core) instead of
## dying — it costs 1 life like any mob now, and the stage can
## still clear at 2 stars when the field empties (see _process).
var _final_boss_escaped: bool = false
var _frost_rerolled: bool = false # S8: frost re-rolls once at 50% flood progress
var kills: int = 0
var _next_instance_id: int = 1

# --- Phase 2 (2026-12-01): splash / zones / summons / auras / resources ---
var _zones: Array = [] # Array[Dictionary] {node, center, radius, whole_field, dps, time_left, tower_def}
var _chasers: Array = [] # Array[Dictionary] {node, tower_key, tower_def, target, time_left, attack_cd}
var _summon_cooldowns: Dictionary = {} # tower instance_id -> wave_time when the next summon is allowed
var _self_accel: Dictionary = {} # tower instance_id -> self-accel stacks (4-D; reset at flood start)
var _curse_pulse: Dictionary = {} # tower instance_id -> next aura-curse pulse wave_time (2-K)
# --- Lucky Defense (2026-12-02): skill-tree build phase ---
## Only towers unlocked in the skill tree can be built, only
## before the start button is pressed, directly from a list
## (no summon, no bench, no random). LOWER-TOWER BAN LIFTED
## (2026-12-04, user — Ch.86): the Ch.60 rule that hid a lower
## tower once a higher tier of its chain was unlocked is gone —
## every unlocked tower is in that list
## (SkillTreeData.is_buildable_tower; already-built
## field towers stay). Skill upgrades apply at
## fire time through the GameState helpers. Kill gold
## (basic/fast/tank/special 1, boss 2 — 2026-12-02, user: ~1 gold
## per mob) is banked per kill
## (GameState.add_gold). Evolution stones come ONLY from the
## one-time stage-clear reward (+1 per stage, first clear only —
## GameState.grant_stage_evolution_stone); boss kills grant
## nothing — evolution stones come only from the one-time
## stage-clear reward (2026-12-03, Ch.71 full removal: 마력석 and
## 강화석 are gone entirely).
## NO-WAVE FLOOD (2026-12-02, combat
## worker B): there are no waves anymore — mobs pour in
## continuously from stage start to the final boss, which spawns
## LAST and alone; killing it clears the stage. Mid bosses are
## GONE (never spawned). Node ids ARE tower
## ids ("1-A"); the 8 NEW* nodes have no tower data and never
## reach the list.
## FRESH-SAVE DEADLOCK — FIXED (2026-12-02, user decision): a new
## save starts with SkillTreeData.STARTING_EVOLUTION_STONES (3)
## evolution stones, and GameState grants the same 3 on load to an
## existing save with 0 unlocks and 0 stones. A new player can now
## unlock a T1 tower and start Stage 1. Battle implements the
## contract as-is (empty list + hint when nothing is unlocked);
## the mirror below defaults to the same starting value.
const SKILL_TREE_JSON_PATH := "res://data/skill_tree.json"
const SKILL_GOLD_BOSS := 2 # boss archetype is not in GOLD_PER_KILL; boss pays 2 (2026-12-02, user: ~1 gold per mob, boss "a bit more")
var gold: int = 0 # mirror of GameState.gold (single source: GameState)
## Run rewards (2026-12-02, gold-on-death): gold / evolution
## stones EARNED THIS RUN. Kill gold is banked into GameState
## (saved) the moment it is earned, so these counters only feed
## the game-over result screen — they are NOT a second source of
## truth. `gold` above is the TOTAL (all runs); _run_gold_earned
## is this run only.
var _run_gold_earned: int = 0
var _run_evo_stones_earned: int = 0
# (2026-12-03 currency cleanup + Ch.71 full removal: 마력석 and
# 강화석 are gone entirely — no variables, no accrual, no display.)
var evolution_stones: int = SkillTreeData.STARTING_EVOLUTION_STONES # mirror of GameState.evolution_stones
var _build_closed: bool = false # true once the start button is pressed; build never reopens
var _skill_nodes: Dictionary = {} # tower id -> {name, tier, line, side, middle_track}
var _build_list: Array = [] # Array[Dictionary] {node_id, tower_id, def, capacity}
var _build_selected_id: String = "" # tower id currently armed for placing
var _build_placing: bool = false # placing_def came from the build list (not a direct/test set)
## Campaign carryover REMOVED (2026-12-02, Lucky Defense §8):
## every stage is a standalone run — field towers / ether
## never carry to the next stage. Only the skill tree (lobby
## unlocks/upgrades) and gold persist. Old saves still load (their
## checkpoint dict is read and then ignored, never restored).
# --- NPC skirt spots (kept as coordinates only): the well /
# merchant 3D objects and panels are REMOVED (Lucky Defense) —
# stage_scenery.gd still reads these via battle.get() to keep
# the skirt areas clear of props, so the vars stay.
var _well_pos: Vector3 = Vector3(-16.5, -0.25, -12.5) # skirt, SW of the entrance pond
var _merchant_spot: Vector3 = Vector3(17.5, -0.25, -11.5) # fixed stall spot, east skirt
# --- M3: GameState autoload (null in bare headless runs) ---
var _gs: Node = null

var selected_tower: Tower = null
var _hovered_tower: Tower = null # mouse-over field tower (hover ring)
var _range_aura: MeshInstance3D = null # selected / placing range disc (1 draw)
var _range_aura_mat: StandardMaterial3D = null
static var _range_aura_tex: Texture2D = null # shared radial-gradient disc texture
static var _range_aura_square_tex: Texture2D = null # shared square-gradient texture (buff area)
var placing_def: Dictionary = {}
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

## Default game speed (2026-12-02, user: "기본 1.5배속 정도로만
## 하자. 너무 빠르다" — 2x was too fast). Play = x1, fast-forward
## cycles x1.5 <-> x3 (max 3x). _ready applies this to
## Engine.time_scale so the battle really starts at x1.5.
var speed_level: float = 1.5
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

# HUD refs (2026-12-03 currency cleanup: _mana_label/_enhance_label
# deleted — HUD shows 금화·진화석 only; see _make_hud_label block)
var _gold_label: Label = null # 금화 (skill-tree meta currency)
var _evo_label: Label = null # 진화석 (skill-tree unlock currency)
var _wave_label: Label = null
# Lives moved to the rune HP bar (2026-12-01) — no top-bar label.
var _prep_label: Label = null
var _message_label: Label = null
var _boss_bar: ProgressBar = null
# Medal start button (2026-12-02, user-approved bottom UI): the
# user-supplied round gold medal
# (assets/art/ui/wave-start-button-new.png — the name says "wave"
# but the function is starting the mob flood; Stage 1 has no
# waves). A Control root (laid out by _layout_bottom_hud) +
# TextureRect visual + transparent Button click target — the
# _make_icon_button pattern. NOT a TextureButton: its minimum
# size IS its 578x561 texture, so it cannot shrink to the 150px
# medal (measured 2026-12-02: the TextureButton rendered
# 578x561 despite 150x146 offsets). Hover brightens it; once the
# flood starts it greys out + disables. _start_hovered tracks the
# hover state so _update_hud can pick the right modulate
# (hover-bright vs idle vs disabled-grey). Replaces the
# code-drawn RoundButton (kept on disk, unused).
var _start_button: Control = null
var _start_button_btn: Button = null
var _start_hovered: bool = false
# Core HP bar (2026-12-02, user-approved bottom UI): the
# user-supplied rune HP bar image
# (assets/art/ui/rune-hp-bar-user-gold.png), centered in the
# bottom gear strip — replaces the code-drawn RuneHpBar (kept on
# disk, unused). Shows "핵 HP n / 20" in core mode (Stage 1).
var _core_bar: CoreHpBar = null
# Bottom gear strip (2026-12-02, user-approved bottom UI): the
# transparent gear frame (assets/art/ui/gear-frame-bottom-
# transparent.png — black bg removed, gold gears only) as the
# bottom strip background, full width, natural aspect. _strip is
# the strip Control; _gear_strip_h caches its height so
# _layout_bottom_hud only re-lays-out when it changes.
# PREVIEW ONLY (2026-12-02, bottom UI 1/3): the frame is TILED at
# natural aspect (gears stay circular) instead of one stretched
# full-width frame (a vertical squash would turn the gears into
# flat ellipses). Tiles are built by _layout_bottom_hud.
var _bottom_strip: Control = null
var _gear_tex: Texture2D = null
var _gear_tiles: Array[TextureRect] = []
var _gear_strip_h: float = -1.0
# Speed controls (HUD rework 2026-11-30): three drawn-icon buttons —
# pause / play (x1) / fast-forward (x1.5/x3, default x1.5). The old "속도 x1" cycle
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
var _quit_button: Button = null # back to lobby (attempt discarded)
# Build list (Lucky Defense, 2026-12-02): the unlocked-tower list
# in the bottom bar — one row, horizontal scroll. _build_box is a
# GridContainer (columns 999 = one row) so _refresh_build_list
# reflows it on its own.
var _build_bottom_panel: PanelContainer = null
# PREVIEW ONLY (2026-12-02): the HUD CanvasLayer, kept so the combat
# status label can be reparented onto it when the build row hides.
var _hud_layer: CanvasLayer = null
var _hud_top_bar: Control = null # transparent top bar (no panel)
var _top_gears: TextureRect = null # meshed 5-gear strip, top center
var _top_gears_w: float = -1.0 # cached gear width for _layout_top_gears
var _build_scroll: ScrollContainer = null
var _build_box: GridContainer = null
var _build_card_nodes: Array = [] # build-list card PanelContainers, parallel to _build_list
var _build_hover_id: String = "" # tower id under the mouse (hover brighten)
var _select_panel: PanelContainer = null
var _select_name: Label = null
var _select_stats: Label = null
# (2026-12-03 currency cleanup: _enhance_button/_sell_button deleted —
# the tower panel is info-only now; upgrades live in the lobby tree.)
var _enemy_panel: PanelContainer = null # mob info panel (2026-12-03): right side, same spot as _select_panel — the two are mutually exclusive
var _enemy_name: Label = null
var _enemy_stats: Label = null
var _selected_enemy: Enemy = null # mob whose info panel is open (null = closed)
var _enemy_info_t: float = 0.0 # live HP refresh timer for the panel (0.25s)
var _overlay: CenterContainer = null
var _overlay_title: Label = null
var _overlay_text: Label = null
var _overlay_celebration: Label = null # stage-clear "축하합니다!" / stage-10 "모든 스테이지 클리어!" banner (hidden on fail)
## Stage-end overlay buttons (2026-12-02): win shows 다시 시작 /
## 로비로; fail shows 업그레이드 / 나가기 only (see _show_overlay).
var _overlay_restart_btn: Button = null
var _overlay_lobby_btn: Button = null
var _overlay_upgrade_btn: Button = null
var _overlay_exit_btn: Button = null
var _overlay_stars: Control = null # stage-end star row (Ch.59): 3 polygon stars, shown on win/fail, hidden otherwise
var _celebration_tween: Tween = null # gentle gold pulse on the celebration label; killed when the overlay hides


## Stage-end star row (2026-12-03, Ch.59): 3 five-pointed polygon
## stars drawn like lobby.gd's StarRow — NOT the ★ text glyph
## (NotoSansKR coverage is unreliable). Gold up to `stars`, dim
## for the rest. Bigger than the lobby row (outer 20) so it reads
## on the result screen. `stars` -1 hides the row entirely.
class ResultStars:
	extends Control
	var stars: int = -1:
		set(v):
			stars = clampi(v, -1, 3)
			visible = stars >= 0
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(148, 44)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func _draw() -> void:
		if stars < 0:
			return
		var gold := Color(0.98, 0.83, 0.45)
		var dim := Color(0.55, 0.55, 0.58, 0.6)
		for i in range(3):
			var c := Vector2(22.0 + float(i) * 52.0, 22.0)
			_draw_star(c, 20.0, 8.5, gold if i < stars else dim)

	func _draw_star(center: Vector2, outer_r: float, inner_r: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in range(10):
			var r: float = outer_r if i % 2 == 0 else inner_r
			var a: float = -PI / 2.0 + float(i) * PI / 5.0
			pts.append(center + Vector2(cos(a), sin(a)) * r)
		draw_colored_polygon(pts, col)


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
	# Passive HP chain (2026-12-03): the highest unlocked P-HP node
	# raises max core lives (default = balance startLife 20).
	max_lives = _max_lives_from_passives()
	lives = max_lives
	stage = data.stage(stage_id)
	if stage.is_empty():
		push_warning("Battle: unknown stage %s, falling back to stage-1" % stage_id)
		stage = data.stage("stage-1")
	# Flood stages (2026-12-03, round 50 + Ch.55): stages 1-3 run the
	# no-wave flood. Flat disc pads + minimal pilot decor stay
	# stage-1 only (_flat_pads); stages 2-3 keep hill pads and
	# the classic procedural scenery.
	_is_flood_stage = str(stage.get("id", "stage-1")) in ["stage-1", "stage-2", "stage-3"]
	_is_stage2 = str(stage.get("id", "stage-1")) == "stage-2"
	_wide_road_stage = str(stage.get("id", "stage-1")) in ["stage-1", "stage-2", "stage-3"]
	_flat_pads = str(stage.get("id", "stage-1")) == "stage-1"
	# Wide-road stage roadbed (2026-12-03): flat non-buildable ground
	# flanking the entrance mouths (see S2_FLARE constants).
	roadbed_cells.clear()
	for c in stage.get("roadbedCells", []):
		roadbed_cells[Vector2i(int(c[0]), int(c[1]))] = true
	# No carryover (2026-12-02, Lucky Defense §8): every stage
	# starts with an EMPTY field —
	# a checkpoint from an old save is ignored, never restored.
	# (start_with_carryover is always false now; see
	# GameState.launch_stage.)
	# Lucky Defense (2026-12-02): skill-tree nodes + save state,
	# then the build list (needs data + the carryover units).
	_load_skill_tree_nodes()
	_load_skill_state()
	_rebuild_build_list()
	cols = int(stage.get("cols", 13))
	rows = int(stage.get("rows", 10))
	path_cells = DataLoader._stage_path_cells(stage)
	core_cell = Vector2i(int(stage.get("core", [0, 3])[0]), int(stage.get("core", [0, 3])[1]))
	# Multi-core (stages 2-10, 2026-12-03): "cores" is every path's
	# end cell; "core" (kept for compat) is cores[0], the main
	# path's end. Stages with a single core omit "cores".
	core_cells.clear()
	var cores_def: Array = stage.get("cores", [])
	if cores_def.is_empty():
		cores_def = [stage.get("core", [0, 3])]
	for c in cores_def:
		core_cells[Vector2i(int(c[0]), int(c[1]))] = true
	# Tall hill pads (stages.json "tallPads").
	tall_pad_cells.clear()
	for c in stage.get("tallPads", []):
		tall_pad_cells[Vector2i(int(c[0]), int(c[1]))] = true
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
		locked_unlock_cost = int(locked_def.get("unlockCostEvo", 2))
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
	# Default speed x1.5 (see speed_level): apply the real engine
	# rate here, not just the button state — a fresh battle (or a
	# restart after pause) must actually run at x1.5. _update_hud
	# then syncs the speed buttons to match (ff active).
	Engine.time_scale = speed_level
	_update_hud()
	# The build list must render at load: without this, unlocked
	# towers stayed invisible until the first placement.
	_refresh_build_list()
	_show_message("%s — 건설 단계: 해금한 타워를 골라 배치하세요" % str(stage.get("name", "스테이지 1")))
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
		note = "봉인된 바위 %d칸: 클릭해서 진화석 %d개로 해금" % [locked_cells.size(), locked_unlock_cost]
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
	# Stage-2 "block" obstacles ARE build spots (2026-12-03,
	# user sketch: the rectangles are tower build spots, raised
	# hills); every other obstacle kind still blocks building.
	# Stage-2 roadbed cells are road, not build spots (2026-12-03).
	return is_inside(cell) and not is_path_cell(cell) and not core_cells.has(cell) and not locked_cells.has(cell) and not roadbed_cells.has(cell) and (not obstacle_cells.has(cell) or str(obstacle_cells[cell]) == "block")


## Top height of the hill pad under a cell: the ground towers,
## ghosts, frost discs, locked rocks and dummies sit on. Stage-1
## pads are flat (0.0); other stages build on hills (0.5), and
## tall pads + stage-2 "block" build spots are taller still (0.85).
func pad_top_y(cell: Vector2i) -> float:
	if _flat_pads:
		return 0.0
	if tall_pad_cells.has(cell) or str(obstacle_cells.get(cell, "")) == "block":
		return PAD_TALL_TOP_Y
	return PAD_HILL_TOP_Y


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
## y 0.015 — above the slab top (0.0), below pads (0.14) and the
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
	# PREVIEW ONLY (2026-12-02, user feedback): dark deep tone — the
	# bright sunny sky is replaced by a dark dusk sky, dim cool
	# ambient and a dimmer sun, so the whole field reads dark, not
	# green. All stages, shapes untouched.
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.05, 0.06, 0.11)
	sky_mat.sky_horizon_color = Color(0.16, 0.13, 0.18)
	sky_mat.ground_bottom_color = Color(0.05, 0.05, 0.07)
	sky_mat.ground_horizon_color = Color(0.12, 0.11, 0.14)
	sky_mat.sun_angle_max = 30.0
	sky_mat.sun_curve = 0.06
	sky.sky_material = sky_mat
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Dim cool ambient (moonlit bounce), not the old warm bright one.
	environment.ambient_light_color = Color(0.38, 0.39, 0.45)
	environment.ambient_light_energy = 0.75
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
	# Dim cool sun (guide ch. 3: warm metal against cold ether light) —
	# the old warm golden sun (1.35 energy) is dimmed for the dark tone.
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_color = Color(0.72, 0.75, 0.88)
	sun.light_energy = 1.0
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

	# Cores: one glowing crystal + ring per core cell. Stages 2-10
	# have a LINE of cores (stages.json "cores"); any core reached
	# costs 1 life. The core is the CORE (핵) on EVERY stage now —
	# RED crystal + red ring, 20 HP, -1 per leaked mob (see the rune
	# bar's 핵 HP display). Red on all stages (2026-12-03, round 50:
	# the old ether-teal core on classic stages is gone).
	var core_nodes: Array = []
	for core_c in core_cells.keys():
		var core_pos: Vector3 = cell_to_world(core_c)
		var core: MeshInstance3D = MeshInstance3D.new()
		var core_mesh: CylinderMesh = CylinderMesh.new()
		core_mesh.top_radius = 0.35
		core_mesh.bottom_radius = 0.55
		core_mesh.height = 1.6
		core.mesh = core_mesh
		var core_col: Color = DesignTokens.DANGER
		# Low emission (0.25, was 1.8): at 1.8 the red crystal blew
		# out to white in the render and did not read as RED; even
		# 0.9 rendered pink-white under ACES. The red must read RED.
		core.material_override = Tower.make_material(core_col, 0.1, 0.3, 0.25)
		core.position = Vector3(core_pos.x, 0.8, core_pos.z)
		statics.add_child(core)
		var core_ring: MeshInstance3D = MeshInstance3D.new()
		var core_ring_mesh: TorusMesh = TorusMesh.new()
		core_ring_mesh.inner_radius = 0.9
		core_ring_mesh.outer_radius = 1.1
		core_ring.mesh = core_ring_mesh
		core_ring.material_override = Tower.make_material(core_col, 0.0, 0.4, 0.25)
		# TorusMesh already lies flat (ring in the XZ plane) — no
		# rotation; the old 90-degree rotation stood it up vertically.
		core_ring.position = Vector3(core_pos.x, 0.1, core_pos.z)
		statics.add_child(core_ring)
		core_nodes.append(core)
		core_nodes.append(core_ring)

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
	# The core + ring are EXCLUDED from the statics merge on EVERY
	# stage now (2026-12-03, round 50: cores are red everywhere).
	# The merge renders every glowing static with ONE emission
	# color at energy 2.2, and albedo light + 2.2 emission pushes
	# every channel over 1.0, so the red core blew out to a WHITE
	# ball under ACES (red albedo + cyan ETHER glow = white; red
	# albedo + red glow at 2.2 = white too). Unmerged, the core
	# keeps its own material (red albedo + 0.25 emission) and reads
	# RED. Cost: 2 extra draw calls per core (informational only
	# since the Steam switch).
	var exclude_from_merge: Array = core_nodes
	var merged_statics: Dictionary = MeshMerge.merge_groups(statics, exclude_from_merge, [], DesignTokens.ETHER)
	for key in merged_statics:
		var smi: MeshInstance3D = merged_statics[key]
		if smi != null:
			statics.remove_child(smi)
			add_child(smi)
	# The excluded cores + rings must be reparented too — the
	# statics container is freed below, and they are its children.
	for cn in core_nodes:
		statics.remove_child(cn)
		add_child(cn)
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
	# Hill pads (every stage except stage-1): raised hill pads —
	# the build spots read as definite hills above the path ribbon
	# (see _add_pad_hill). Stage-2 flood keeps hills too; only
	# stage-1 keeps the flat semi-transparent discs below.
	if not _flat_pads:
		for y in range(rows):
			for x in range(cols):
				var cell: Vector2i = Vector2i(x, y)
				if not is_slot_cell(cell):
					continue
				var v: float = 0.94 + 0.06 * sin(float(x * 7 + y * 13) * 1.7)
				var base_col := DesignTokens.PAD_WOOD
				var col := Color(base_col.r * v, base_col.g * v, base_col.b * v)
				if tall_pad_cells.has(cell) or str(obstacle_cells.get(cell, "")) == "block":
					col = col * Color(0.82, 0.78, 0.72) # tall pads / stage-2 blocks read warmer/darker
				_add_pad_hill(pst, cell, pad_top_y(cell), col)
		_build_pad_mesh_finish(pst)
		return
	var pad_segments := 12
	for y in range(rows):
		for x in range(cols):
			var cell: Vector2i = Vector2i(x, y)
			if not is_slot_cell(cell):
				continue
			var w: Vector3 = cell_to_world(cell)
			var center := Vector3(w.x, 0.14, w.z) # PREVIEW ONLY (2026-12-02): raised above the path ribbon (0.12) so the wider road (half-width 1.9) never buries the pads next to it.
			# PREVIEW ONLY: pale sand pads at alpha 0.55 — semi-
			# transparent, and light against the dark ground so the
			# build slots read clearly at a glance (light/dark contrast).
			var v: float = 0.94 + 0.06 * sin(float(x * 7 + y * 13) * 1.7)
			var col := Color(DesignTokens.PAD_WOOD.r * v, DesignTokens.PAD_WOOD.g * v, DesignTokens.PAD_WOOD.b * v, 0.55)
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
	_build_pad_mesh_finish(pst, true)


## Shared tail of _build_pad_mesh: commit the SurfaceTool into the
## merged pad mesh. `transparent` = the Stage-1 pilot discs (vertex
## alpha 0.55); hill pads are opaque. Hills are terrain, so they
## stay visible; discs show only while placing a tower.
func _build_pad_mesh_finish(pst: SurfaceTool, transparent: bool = false) -> void:
	var pad_mat2 := StandardMaterial3D.new()
	pad_mat2.vertex_color_use_as_albedo = true
	if transparent:
		pad_mat2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA # PREVIEW ONLY: semi-transparent pads (vertex alpha 0.55)
	pad_mat2.metallic = 0.1
	pad_mat2.roughness = 0.9
	pad_mat2.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pad_mesh.mesh = pst.commit()
	_pad_mesh.material_override = pad_mat2
	_pad_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pad_mesh.visible = (not _flat_pads) or not placing_def.is_empty()
	add_child(_pad_mesh)


## One raised hill pad (classic stages 2-10): a frustum with a
## full-cell base at ground level and a smaller flat top at top_y,
## so the build spots read as definite hills above the path ribbon
## (0.12) and the mob waypoints (0.35). Adjacent pads share edges,
## so a block of pads reads as one raised block of ground.
func _add_pad_hill(pst: SurfaceTool, cell: Vector2i, top_y: float, col: Color) -> void:
	var w: Vector3 = cell_to_world(cell)
	var cx: float = w.x
	var cz: float = w.z
	var b := 1.0 # base half-size: full cell
	var t := 0.72 # top half-size
	var y0 := 0.02
	var y1 := top_y
	var b0 := Vector3(cx - b, y0, cz - b)
	var b1 := Vector3(cx + b, y0, cz - b)
	var b2 := Vector3(cx + b, y0, cz + b)
	var b3 := Vector3(cx - b, y0, cz + b)
	var t0 := Vector3(cx - t, y1, cz - t)
	var t1 := Vector3(cx + t, y1, cz - t)
	var t2 := Vector3(cx + t, y1, cz + t)
	var t3 := Vector3(cx - t, y1, cz + t)
	var run: float = b - t
	var rise: float = y1 - y0
	var k: float = 1.0 / sqrt(run * run + rise * rise)
	_pad_quad(pst, b0, b1, t1, t0, Vector3(0.0, rise * k, -run * k), col) # north
	_pad_quad(pst, b2, b3, t3, t2, Vector3(0.0, rise * k, run * k), col) # south
	_pad_quad(pst, b3, b0, t0, t3, Vector3(-run * k, rise * k, 0.0), col) # west
	_pad_quad(pst, b1, b2, t2, t1, Vector3(run * k, rise * k, 0.0), col) # east
	_pad_quad(pst, t0, t1, t2, t3, Vector3.UP, col) # flat top


func _pad_quad(pst: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, col: Color) -> void:
	_pad_tri(pst, a, b, c, normal, col)
	_pad_tri(pst, a, c, d, normal, col)


func _pad_tri(pst: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3, col: Color) -> void:
	for v in [a, b, c]:
		pst.set_normal(normal)
		pst.set_color(col)
		pst.add_vertex(v)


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
		mm.set_instance_transform(i, Transform3D(yaw.scaled(Vector3(sc, sc * 0.7, sc * 0.9)), w + Vector3(0, pad_top_y(cell) + 0.3, 0)))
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

	# STAGE-1 PILOT minimal decor (2026-12-02, user: <=10 objects):
	# the baked decor scene (1019 instances: trees, rocks, fences,
	# torches, bushes, pond, stream, sprites) is NOT loaded, and the
	# stream / butterflies / pond / field dressing are all skipped.
	# Only _build_pilot_decor()'s 6 props stay (2 pines at the
	# entrance, 2 rocks flanking the choke, 2 torches at the core).
	# With the 2 entrance-gate pillars + core crystal + core ring
	# (gameplay markers, built in _build_terrain) that is 10
	# discrete objects on the map in total. The skirt + ground
	# plane above are terrain, not objects.
	if _flat_pads:
		# Reuse the "decor handled" flag so StageScenery.apply()
		# skips its densify + sprite steps (nothing is baked — the
		# flag here means "S1 dressing is intentionally minimal").
		set_meta("stage1_decor_loaded", true)
		_build_pilot_decor()
		return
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
## Stage-1 pilot minimal decor (2026-12-02, user: <=10 objects).
## Six props under one "PilotDecor" node (one child Node3D per
## prop, so the count is auditable — see the flood test):
##   * 2 pines flanking the WIDE entrance, on the east skirt clear
##     of the path (entrance cell (27,3) -> world (27,-6) on the
##     28x13 map, Ch.61 U-shape).
##   * 2 rocks flanking the CHOKE (bottom leg around cell (5,9),
##     world (-17,6); choke window 55-70% of the 58-cell path
##     runs from the (1,9) bend along the bottom leg), at the
##     ribbon edge (2.9 units off the centerline, the wide-road
##     half-width) so the bottleneck reads as a gate.
##   * 2 torches flanking the CORE (cell (27,9) -> world (27,6)).
## Everything else is gone for the pilot: no decor scene, no
## stream/pond/butterflies/fences/bushes/sprites, no data
## obstacles (stages.json S1 obstacles are empty).
var _pilot_decor_count: int = 0 # logical props under PilotDecor (6)
func _build_pilot_decor() -> void:
	var container := Node3D.new()
	container.name = "PilotDecor"
	add_child(container)
	_pilot_decor_count = 0
	# 2 pines at the entrance (east skirt, y = skirt top -0.26).
	# Unique names: Godot renames same-name siblings (@Node3D@N),
	# which would break the pilot-decor count check.
	# 28x13 map: entrance cell (27,3) -> world (27,-6).
	var pi: int = 0
	for z in [-8.5, -3.5]:
		pi += 1
		var tree := Node3D.new()
		tree.name = "PineEntrance%d" % pi
		tree.position = Vector3(30.5, -0.26, z)
		container.add_child(tree)
		_build_obstacle("tree", Vector3.ZERO, tree)
		_pilot_decor_count += 1
	# 2 rocks flanking the choke (bottom leg, world (-17,6)).
	var ri: int = 0
	for dz in [-2.9, 2.9]:
		ri += 1
		var rock := Node3D.new()
		rock.name = "RockChoke%d" % ri
		rock.position = Vector3(-17.0, 0.0, 6.0 + dz)
		container.add_child(rock)
		_build_obstacle("rock", Vector3.ZERO, rock)
		_pilot_decor_count += 1
	# 2 torches flanking the core (world (27,6) on the 28x13 map).
	var ti: int = 0
	for dx in [-2.0, 2.0]:
		ti += 1
		var torch := Node3D.new()
		torch.name = "TorchCore%d" % ti
		torch.position = Vector3(27.0 + dx, 0.0, 6.0)
		container.add_child(torch)
		var pole := MeshInstance3D.new()
		var pole_mesh := CylinderMesh.new()
		pole_mesh.top_radius = 0.09
		pole_mesh.bottom_radius = 0.12
		pole_mesh.height = 1.6
		pole.mesh = pole_mesh
		pole.material_override = Tower.make_material(DesignTokens.TRUNK, 0.0, 0.9)
		pole.position = Vector3(0, 0.8, 0)
		torch.add_child(pole)
		var flame := MeshInstance3D.new()
		var flame_mesh := SphereMesh.new()
		flame_mesh.radius = 0.22
		flame_mesh.height = 0.44
		flame.mesh = flame_mesh
		# MATTE orange, not emissive: emissive 2.0 blew the flame
		# out to a white ball under ACES (same lesson as the old
		# torch builder below). Matte orange lit by the sun reads
		# as flame.
		flame.material_override = Tower.make_material(Color(1.0, 0.45, 0.10), 0.0, 0.4, 0.0)
		flame.position = Vector3(0, 1.75, 0)
		torch.add_child(flame)
		_pilot_decor_count += 1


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
		# Choke (2026-12-02): the main route's ribbon physically
		# narrows at CHOKE_FROM..TO_FRAC so the bottleneck reads on
		# the ground, not just in the mob lanes. Flood stages: the
		# ribbon is wider on EVERY entrance (FLOOD_RIBBON_HALF_W),
		# so each stream pours in side-to-side. Wide-road stages
		# skip the pinch (2026-12-03, user: every road stays 3+
		# cells wide) — their bottleneck is the merge, not a
		# narrow road.
		_add_path_ribbon(st, pts, 20261126 + pi * 101, pi == 0 and not _wide_road_stage, _is_flood_stage)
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
## narrow_choke (main route only, never on wide-road stages):
## pinch the ribbon to ~55% width across the choke window so the
## bottleneck is visible. Wide-road stages pass narrow_choke=false
## (2026-12-03: every road stays 3+ cells wide, no pinch anywhere).
## wide_ribbon (flood stages): base half-width 1.9 instead of 0.95,
## so the entrance + path read wide and the flood fills the path
## side-to-side; the choke pinch still applies on top (not on
## wide-road stages).
func _add_path_ribbon(st: SurfaceTool, pts: Array[Vector3], seed: int, narrow_choke: bool = false, wide_ribbon: bool = false) -> void:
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
		var half_w: float = (FLOOD_RIBBON_HALF_W if wide_ribbon else 0.95) * (1.0 + 0.05 * sin(float(i) * 1.3 + 0.7)) * mscale
		# Wide-road stages (2026-12-03, S2; Ch.55: S3 joins): the
		# ribbon stays at S2_RIBBON_FLARE_HALF_W along the WHOLE
		# route — no taper (the old mouth-only flare narrowed
		# back after 5 cells). The choke pinch below is skipped
		# on wide-road stages: narrow_choke is passed false
		# for them in _build_path_ribbon, so the road never
		# narrows anywhere.
		if _wide_road_stage:
			half_w = maxf(half_w, S2_RIBBON_FLARE_HALF_W * (1.0 + 0.05 * sin(float(i) * 1.3 + 0.7)))
		if narrow_choke and dists[n - 1] > 0.0:
			var frac2: float = clampf(dists[i] / dists[n - 1], 0.0, 1.0)
			var edge2: float = 0.05
			var inside2: float = clampf((frac2 - CHOKE_FROM_FRAC) / edge2, 0.0, 1.0) * clampf((CHOKE_TO_FRAC - frac2) / edge2, 0.0, 1.0)
			half_w *= lerpf(1.0, 0.55, inside2)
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
		if _wide_road_stage:
			radius = S2_RIBBON_FLARE_HALF_W # wide-road caps match the 2.9-wide ribbon, both ends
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
		"block":
			# Stage-2 build-spot blocks (2026-12-03, user sketch):
			# the tall hill pad (_build_pad_mesh) IS the block — no
			# mesh here, or the pad would be buried under a box.
			pass
		"wall":
			# Stage-2 map-edge walls (2026-12-03, user sketch: the
			# thin bars along the top/bottom edges): a stone block
			# per cell; adjacent cells read as one long wall.
			var wall: MeshInstance3D = MeshInstance3D.new()
			var wall_mesh: BoxMesh = BoxMesh.new()
			wall_mesh.size = Vector3(1.9, 1.4, 1.9)
			wall.mesh = wall_mesh
			wall.material_override = Tower.make_material(DesignTokens.STONE_DARK, 0.0, 0.9)
			wall.position = pos + Vector3(0, 0.7, 0)
			parent.add_child(wall)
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

## ---- 3D primitive part helper ----
## Builds one primitive part under `parent` (merged later by the
## caller). (Lucky Defense: the Well of Desire / Dark Merchant 3D
## objects are gone; the helper now serves the remaining scenery.)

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


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = ortho_size
	camera.far = 200.0
	add_child(camera)
	# PREVIEW ONLY (2026-12-02, bottom UI 1/3 + expanded field of
	# view): frame on the MAP CENTER, not the entrance. The old
	# entrance-biased target (ent.lerp(center, 0.35)) left the
	# map's southern edge mid-screen and a black void below it —
	# shrinking the bottom UI only revealed more void. Centering
	# on the map lets the field fill the viewport above the thin
	# bottom strip (verified by tests/cam_frame_test.gd: B).
	var center: Vector3 = Vector3.ZERO
	cam_target = center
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
## touch-friendly. Panels (selection) keep 16; only the
## always-visible bars shrink.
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
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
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


## Settings button (HUD rework 2026-11-30; gear icon restored
## 2026-12-02 with the top frame): the user-supplied gear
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
	# Floating HUD labels never block field clicks (the transparent
	# top bar has no panel behind them anymore).
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Bold HUD number label (guide ch. 6: combat numbers min 14sp Bold).
## HUD shrink 2026-11-30: 14px for the top-bar readouts.
func _make_hud_label() -> Label:
	var l: Label = _make_label()
	l.add_theme_font_override("font", FONT_KR_BOLD)
	l.add_theme_font_size_override("font_size", HUD_FONT_SIZE)
	return l


## HUD bars — SPLIT design, FINAL (2026-12-02, user-approved;
## supersedes ALL earlier HUD instructions — the no-image round,
## the bottom-only round, and the top-frame restore):
## * TOP bar: FULLY TRANSPARENT — no black bar, no border, no
##   gold trim. Resource texts (left, 8px below the top) and
##   buttons (right, 12px below the top — 4px lower than the
##   text, alignment matched) float over the map, and the meshed
##   5-gear strip (bottom halves only, bg removed) hangs from the
##   top edge at the center. No FPS / draw-call display. Buttons
##   and text are complete (never clipped at the top) with no
##   backing or shadow. The old ornate frame tab
##   (hud-top-tab.png) stays retired.
## * BOTTOM bar: the user-approved preview design —
##   the transparent gear frame
##   (assets/art/ui/gear-frame-bottom-transparent.png — black bg
##   removed, gold gears only) as the bottom strip, the rune HP
##   bar image (assets/art/ui/rune-hp-bar-user-gold.png) centered
##   in it, and the gold medal start button
##   (assets/art/ui/wave-start-button-new.png) overlapping the
##   bar's center. The old bottom frame (hud-bottom-bar.png) stays
##   retired. Build-list cards keep their tower illustrations
##   (content art, not decoration) on a code-drawn black +
##   brass-dark card.
const HUD_BAR_FILL := Color(0.08, 0.08, 0.08) # near-black bar fill
## ---- Top meshed gears (2026-12-02, final design) ----
## assets/art/ui/meshed-gears-half-bottom.png: 5 meshed gears,
## bottom halves only, transparent bg, 1835x280. Shown 320px wide
## at 1090px viewport width (ratio kept), centered at the top edge.
## Measured in the approved preview: the cluster spans x 386-702
## at 1090w (316px) around the center.
const TOP_GEARS_TEX := "res://assets/art/ui/meshed-gears-half-bottom.png"
const TOP_GEARS_W_FRAC: float = 320.0 / 1090.0
const TOP_GEARS_ASPECT: float = 280.0 / 1835.0
## Top text/buttons sit 8px / 12px below the top edge (final
## design: buttons 4px lower than the text, alignment matched).
const TOP_TEXT_TOP: float = 8.0
const TOP_BUTTONS_TOP: float = 12.0


## Bottom build-row background: solid near-black fill + ONE 2px
## brass rule on its field-facing (top) edge. Radius 0.
func _bottom_bar_stylebox() -> StyleBoxFlat:
	var sb: StyleBoxFlat = DesignTokens.stylebox(HUD_BAR_FILL, DesignTokens.BRASS, 0, 0)
	sb.border_width_top = 2
	return sb


## Top gears layout: centered at the top edge, width follows the
## viewport (320px at 1090w). Cached on the width, so the resize
## signal stays cheap. The gears are added to the layer BEFORE the
## top bar, so the floating texts/buttons draw above them (the
## long flood label's tail may reach the gears' left edge, as in
## the approved preview — the text stays on top and legible).
func _layout_top_gears() -> void:
	if _top_gears == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var w: float = vp.x * TOP_GEARS_W_FRAC
	if _top_gears_w > 0.0 and is_equal_approx(w, _top_gears_w):
		return
	_top_gears_w = w
	var h: float = w * TOP_GEARS_ASPECT
	_top_gears.offset_left = -w * 0.5
	_top_gears.offset_right = w * 0.5
	_top_gears.offset_top = 0.0
	_top_gears.offset_bottom = h


func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	_hud_layer = layer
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

	# Top bar — FINAL design (2026-12-02): FULLY TRANSPARENT.
	# No panel, no border, no trim: a bare Control holds two
	# floating rows over the map — resource texts left, 8px below
	# the top; buttons right, 12px below the top (4px lower than
	# the text). The meshed 5-gear strip hangs from the top edge
	# at the center (added to the layer FIRST, so the texts and
	# buttons draw above it). The whole top is mouse-ignore
	# except the buttons themselves, so field clicks pass through
	# the empty top area.
	_top_gears = TextureRect.new()
	_top_gears.texture = load(TOP_GEARS_TEX) as Texture2D
	_top_gears.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_top_gears.stretch_mode = TextureRect.STRETCH_SCALE
	_top_gears.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_top_gears.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_top_gears)
	_layout_top_gears()
	get_viewport().size_changed.connect(_layout_top_gears)
	var top := Control.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 48
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(top)
	_hud_top_bar = top
	# Left row: resource texts, 8px below the top. The 76px
	# spacer stays (original layout: mana readout at x=104) —
	# "원본 그대로": positions are frozen, only the bar is gone.
	var top_left := HBoxContainer.new()
	top_left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_left.offset_top = TOP_TEXT_TOP
	top_left.offset_bottom = TOP_TEXT_TOP + 28
	top_left.offset_right = 900
	top_left.add_theme_constant_override("separation", 16)
	top_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(top_left)
	var gear_clear: Control = Control.new()
	gear_clear.custom_minimum_size = Vector2(76, 1)
	gear_clear.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_left.add_child(gear_clear)
	# 마력석/강화석 removed entirely 2026-12-03 (Ch.71 full removal):
	# no variables, no accrual, no display — gold and 진화석 are
	# the only currencies. (Display removal was the Ch.70 currency
	# cleanup; Ch.71 deleted the variables and grants too.)
	# Ether display removed 2026-12-02 (Lucky Defense): the merchant is
	# gone, so ether has nowhere to be spent; the variable still
	# accumulates (etherReward) and saves, but no longer shows.
	_gold_label = _make_hud_label()
	_gold_label.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_evo_label = _make_hud_label()
	_evo_label.add_theme_color_override("font_color", DesignTokens.ETHER)
	_wave_label = _make_hud_label()
	top_left.add_child(_gold_label)
	top_left.add_child(_evo_label)
	top_left.add_child(_wave_label)
	# Right row: buttons, 12px below the top (4px lower than the
	# text). Right-aligned (ALIGNMENT_END) so they hug the right
	# edge at any viewport width; the row is 420px wide, which
	# fits the five buttons (~324px) with room to spare.
	var top_right := HBoxContainer.new()
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -420
	top_right.offset_top = TOP_BUTTONS_TOP
	top_right.offset_bottom = TOP_BUTTONS_TOP + 32
	top_right.alignment = BoxContainer.ALIGNMENT_END
	top_right.add_theme_constant_override("separation", 16)
	top_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(top_right)
	# Speed controls (HUD rework 2026-11-30): pause / play (x1) /
	# fast-forward (x1.5/x3, default x1.5) as drawn icons — no font glyphs involved.
	# Replaces the old "속도 x1" cycle button; pause is new.
	_pause_btn = _make_speed_button("pause", "일시정지", _on_pause_pressed)
	_pause_icon = _pause_btn.get_meta("icon") as HudIcon
	top_right.add_child(_pause_btn)
	_play_btn = _make_speed_button("play", "재생 (x1)", _on_play_pressed)
	_play_icon = _play_btn.get_meta("icon") as HudIcon
	top_right.add_child(_play_btn)
	_ff_btn = _make_speed_button("ff", "빨리감기 (x1.5)", _on_ff_pressed)
	_ff_icon = _ff_btn.get_meta("icon") as HudIcon
	top_right.add_child(_ff_btn)
	# Settings (HUD rework 2026-11-30): the gear emblem as the icon
	# of a REAL button with a REAL "설정" text label — the baked text
	# in the 36px emblem was illegible, so the label carries it now.
	_settings_button = _make_settings_button()
	top_right.add_child(_settings_button)
	# M3: quit to lobby (the attempt is discarded).
	_quit_button = _make_button("나가기", false, HUD_FONT_SIZE)
	_quit_button.pressed.connect(_on_quit_pressed)
	top_right.add_child(_quit_button)

	# Boss HP bar (guide ch. 10.2/12: boss waves add a large HP bar
	# under the HUD). Hidden unless a boss is alive on the field.
	# Sits just under the floating top row (was: follows the 40px
	# top bar before the final transparent design).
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

	# Bottom bar (2026-12-02, user-approved split design): TWO
	# tiers. Upper tier: the build row — a 148px black panel with
	# a 2px brass rule on its field-facing (top) edge, holding the
	# prep label + the unlocked-tower build list (horizontal
	# scroll, one row). Lower tier: the gear strip — the
	# transparent gear frame (gold gears only, no black bg) full
	# width at the very bottom, natural aspect, with the image
	# core-HP bar centered in it and the gold medal start button
	# overlapping the bar's center. The ONLY button in the bottom
	# is the medal (no "준비 완료" / "업그레이드" buttons — both
	# died with the code-drawn RuneHpBar; the build cards stay —
	# the game cannot be played without them). All four pieces
	# are laid out by _layout_bottom_hud (follows the viewport).
	var bottom: PanelContainer = PanelContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.add_theme_stylebox_override("panel", _bottom_bar_stylebox())
	layer.add_child(bottom)
	_build_bottom_panel = bottom
	var bottom_box: HBoxContainer = HBoxContainer.new()
	bottom_box.add_theme_constant_override("separation", 9)
	bottom.add_child(bottom_box)
	_prep_label = _make_label()
	_prep_label.add_theme_font_size_override("font_size", HUD_FONT_SIZE)
	bottom_box.add_child(_prep_label)
	# Build list (Lucky Defense): unlocked towers live in a
	# ScrollContainer — one row, horizontal scroll — so every
	# unlocked tower stays reachable and clickable instead of
	# overflowing off the bottom bar. _refresh_build_list rebuilds
	# the cards; the list hides once the start button closes build.
	_build_scroll = ScrollContainer.new()
	_build_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_build_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_build_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_scroll.size_flags_vertical = Control.SIZE_FILL
	_build_scroll.custom_minimum_size = Vector2(120, 136)
	bottom_box.add_child(_build_scroll)
	_build_box = GridContainer.new()
	_build_box.columns = 999
	_build_box.add_theme_constant_override("h_separation", 6)
	_build_box.add_theme_constant_override("v_separation", 6)
	_build_scroll.add_child(_build_box)

	# Gear strip (bottom tier): black backing — the frame is
	# transparent between the gears, so without it the field
	# would show through the gaps — + the transparent gear frame
	# itself, full width. Both mouse-ignore: the strip never
	# blocks build-list clicks.
	_bottom_strip = Control.new()
	_bottom_strip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bottom_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_bottom_strip)
	var strip_bg := ColorRect.new()
	strip_bg.color = Color(0.03, 0.03, 0.03)
	strip_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	strip_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom_strip.add_child(strip_bg)
	# PREVIEW ONLY (2026-12-02, bottom UI 1/3): the gear frame is
	# tiled at natural aspect (gears stay circular) instead of one
	# full-width stretch. The texture is cached here; the tiles
	# themselves are built by _layout_bottom_hud. The strip clips,
	# so a trailing partial tile never spills past the right edge.
	_gear_tex = load("res://assets/art/ui/gear-frame-bottom-transparent.png") as Texture2D
	_bottom_strip.clip_contents = true

	# Image core-HP bar, centered in the gear strip (positioned
	# by _layout_bottom_hud). Mouse-ignore, so it never blocks
	# build-list clicks.
	_core_bar = CoreHpBar.new()
	_core_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_core_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_core_bar)

	# Gold medal start button, centered on the HP bar (positioned
	# by _layout_bottom_hud). Control root + TextureRect visual +
	# transparent Button click target (see the var comment: a
	# TextureButton cannot shrink below its 578x561 texture).
	# The medal image is the whole button (play triangle +
	# "웨이브 시작" baked in).
	# NOTE: the baked "60%" is a leftover from the prep-timer
	# mockup — the button carries no percentage anymore, and the
	# medal is only enabled during prep.
	_start_button = Control.new()
	_start_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_start_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var medal_tex := TextureRect.new()
	medal_tex.texture = load("res://assets/art/ui/wave-start-button-new.png") as Texture2D
	medal_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	medal_tex.stretch_mode = TextureRect.STRETCH_SCALE
	medal_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	medal_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_button.add_child(medal_tex)
	_start_button_btn = Button.new()
	var medal_empty_sb := StyleBoxEmpty.new()
	_start_button_btn.add_theme_stylebox_override("normal", medal_empty_sb)
	_start_button_btn.add_theme_stylebox_override("hover", medal_empty_sb)
	_start_button_btn.add_theme_stylebox_override("pressed", medal_empty_sb)
	_start_button_btn.add_theme_stylebox_override("focus", medal_empty_sb)
	_start_button_btn.add_theme_stylebox_override("disabled", medal_empty_sb)
	_start_button_btn.tooltip_text = "전투 시작"
	_start_button_btn.focus_mode = Control.FOCUS_NONE
	_start_button_btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	_start_button_btn.pressed.connect(_on_start_wave_pressed)
	_start_button_btn.mouse_entered.connect(func() -> void: _start_hovered = true)
	_start_button_btn.mouse_exited.connect(func() -> void: _start_hovered = false)
	_start_button.add_child(_start_button_btn)
	layer.add_child(_start_button)
	_layout_bottom_hud()
	get_viewport().size_changed.connect(_layout_bottom_hud)

	# Selection panel (right side, hidden until a tower is selected).
	# Responsive: width follows the viewport (30%, clamped 320-460)
	# and the panel is clipped to it, so it can never spill past the
	# right edge — the old fixed 248px panel let its long
	# buttons overflow off-screen. Re-laid out on window resize.
	_select_panel = PanelContainer.new()
	_select_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_select_panel.clip_contents = true
	# z 2: above the bar content (z 1) — the panel's bottom edge
	# reaches y ~598, overlapping the build cards, so it must win.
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
	# (Lucky Defense, 2026-12-02) No fusion anymore — the panel is
	# info-only now (2026-12-03 currency cleanup): tower upgrades
	# live in the lobby skill tree, and selling is gone, so the
	# panel shows name + stats and nothing else. (Actives removed
	# 2026-12-03, user: "이젠 필요없어".)
	var close_btn: Button = _make_button("닫기")
	close_btn.pressed.connect(_deselect)
	sel_box.add_child(close_btn)

	# Mob info panel (2026-12-03, user: click a mob to see what it
	# is). Same right-side spot + style as the tower panel; the two
	# are mutually exclusive (selecting one closes the other), so
	# they can never overlap. HP refreshes live (0.25s in _process).
	_enemy_panel = PanelContainer.new()
	_enemy_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_enemy_panel.clip_contents = true
	_enemy_panel.z_index = 2
	_enemy_panel.visible = false
	_enemy_panel.add_theme_stylebox_override("panel", DesignTokens.stylebox(DesignTokens.SURFACE_RAISED, DesignTokens.OUTLINE_STRONG, 1, 12))
	layer.add_child(_enemy_panel)
	_layout_enemy_panel()
	get_viewport().size_changed.connect(_layout_enemy_panel)
	var en_box: VBoxContainer = VBoxContainer.new()
	en_box.add_theme_constant_override("separation", 8)
	_enemy_panel.add_child(en_box)
	_enemy_name = _make_label()
	_enemy_name.add_theme_font_override("font", FONT_KR_BOLD)
	_enemy_name.add_theme_font_size_override("font_size", 18)
	_enemy_name.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	_enemy_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	en_box.add_child(_enemy_name)
	_enemy_stats = _make_label()
	_enemy_stats.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	_enemy_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	en_box.add_child(_enemy_stats)
	var en_close_btn: Button = _make_button("닫기")
	en_close_btn.pressed.connect(_deselect_enemy)
	en_box.add_child(en_close_btn)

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
	# Stage-end stars (2026-12-03, Ch.59): 3 polygon stars under
	# the title, centered by the VBox (a centered HBox wrapper —
	# the row's own min size is wider than the panel's content,
	# so it centers itself). Hidden until _show_overlay sets it.
	var stars_wrap := HBoxContainer.new()
	stars_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	stars_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over_box.add_child(stars_wrap)
	_overlay_stars = ResultStars.new()
	stars_wrap.add_child(_overlay_stars)
	_overlay_text = _make_label()
	_overlay_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_text.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	over_box.add_child(_overlay_text)
	var restart_btn: Button = _make_button("다시 시작", true)
	restart_btn.pressed.connect(func() -> void: get_tree().reload_current_scene())
	over_box.add_child(restart_btn)
	_overlay_restart_btn = restart_btn
	# M3: back to the lobby (gold/stones earned in the run are
	# already banked per kill — a fail or quit keeps them; on a
	# win the clear was already saved).
	var lobby_btn: Button = _make_button("로비로")
	lobby_btn.pressed.connect(_on_quit_pressed)
	over_box.add_child(lobby_btn)
	_overlay_lobby_btn = lobby_btn
	# Game over (2026-12-02, user): on a FAIL the stage-end screen
	# offers 업그레이드 (open the upgrade window in the lobby with
	# the kept run gold) and 나가기 (exit to the lobby) instead of
	# the win buttons. Hidden on win — see _show_overlay.
	_overlay_upgrade_btn = _make_button("업그레이드", true)
	_overlay_upgrade_btn.pressed.connect(_on_gameover_upgrade_pressed)
	over_box.add_child(_overlay_upgrade_btn)
	_overlay_exit_btn = _make_button("나가기")
	_overlay_exit_btn.pressed.connect(_on_quit_pressed)
	over_box.add_child(_overlay_exit_btn)

	# Settings panel (2026-11-26, ch. 33): same panel as the lobby —
	# built last in the HUD layer so it draws above everything else.
	# (Lucky Defense: merchant / well / recipe-book popups are gone.)
	_build_settings_panel(layer)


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
## Play = x1, fast-forward cycles x1.5 <-> x3 (max 3x; default
## x1.5 — see speed_level). _sync_speed_buttons runs from _update_hud (cheap: only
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
	speed_level = 1.0
	Engine.time_scale = 1.0
	sound.play("click")
	_sync_speed_buttons()


func _on_ff_pressed() -> void:
	_paused = false
	# From x1 (play) or below x1.5 -> x1.5 (the default); x1.5 -> x3
	# (the max); x3 -> back to x1.5. Never above x3.
	speed_level = 1.5 if speed_level < 1.5 else (3.0 if speed_level < 3.0 else 1.5)
	Engine.time_scale = speed_level
	sound.play("click")
	_sync_speed_buttons()


func _sync_speed_buttons() -> void:
	var state: String = "pause" if _paused else ("play" if speed_level <= 1.0 else "ff")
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
			ff_btn.tooltip_text = "빨리감기 (x%.1f)" % speed_level


## Build bar (Lucky Defense, 2026-12-02): one fixed height — the
## build list is a single row, no expand/collapse anymore.
const BUILD_BAR_HEIGHT: float = 148.0


## Bottom HUD layout (2026-12-02, approved split design): the
## build row (148px) sits directly above the gear strip; the
## strip height follows the viewport width (gear frame natural
## aspect 3264x260); the image HP bar (60% of the width) is
## centered in the strip; the gold medal start button (150px at
## 1280w) is centered on the bar, its bottom 4px above the
## viewport edge. Cached on the strip height, so the resize signal
## + the per-frame _update_hud call both stay cheap (a width
## change moves the strip height too, so the cache covers it).
const GEAR_FRAME_ASPECT: float = 260.0 / 3264.0
const CORE_BAR_WIDTH_FRAC: float = 0.60
const CORE_BAR_ASPECT: float = 273.0 / 2609.0 # cropped content
const MEDAL_WIDTH_FRAC: float = 0.117
const MEDAL_ASPECT: float = 561.0 / 578.0

## PREVIEW ONLY (2026-12-02, bottom UI 1/3): rebuild the gear-strip
## tiles at natural aspect. One tile is strip_h tall and
## strip_h / GEAR_FRAME_ASPECT wide (the frame's own 3264x260
## ratio), so the gears stay circular; enough tiles are laid side
## by side to span the viewport width. Called only when the strip
## height changes (same cache as _layout_bottom_hud).
func _rebuild_gear_tiles(vp_w: float, strip_h: float) -> void:
	for t in _gear_tiles:
		if is_instance_valid(t):
			t.queue_free()
	_gear_tiles.clear()
	if _gear_tex == null or _bottom_strip == null:
		return
	var tile_w: float = strip_h / GEAR_FRAME_ASPECT
	var count: int = int(ceil(vp_w / tile_w))
	for i in range(count):
		var tile := TextureRect.new()
		tile.texture = _gear_tex
		tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tile.stretch_mode = TextureRect.STRETCH_SCALE
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.position = Vector2(float(i) * tile_w, 0.0)
		tile.size = Vector2(tile_w, strip_h)
		_bottom_strip.add_child(tile)
		_gear_tiles.append(tile)


func _layout_bottom_hud() -> void:
	if _bottom_strip == null or _core_bar == null or _start_button == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	# PREVIEW ONLY (2026-12-02, bottom UI 1/3): the strip is 1/3
	# the height; the gears keep their circles by tiling the frame
	# at natural aspect (see _rebuild_gear_tiles). The 3D field
	# renders behind the HUD, so the freed strip area shows more
	# of the field automatically (no camera change needed).
	var strip_h: float = vp.x * GEAR_FRAME_ASPECT / 3.0
	if _gear_strip_h > 0.0 and is_equal_approx(strip_h, _gear_strip_h):
		return
	_gear_strip_h = strip_h
	_rebuild_gear_tiles(vp.x, strip_h)
	# Gear strip: bottom strip_h px, full width.
	_bottom_strip.offset_top = -strip_h
	_bottom_strip.offset_bottom = 0.0
	# Build row: 148px directly above the strip.
	if _build_bottom_panel != null:
		_build_bottom_panel.offset_top = -(BUILD_BAR_HEIGHT + strip_h)
		_build_bottom_panel.offset_bottom = -strip_h
	# Image HP bar: 60% wide, centered in the strip, 1/3 height.
	var bar_w: float = vp.x * CORE_BAR_WIDTH_FRAC
	var bar_h: float = bar_w * CORE_BAR_ASPECT / 3.0
	_core_bar.offset_left = -bar_w * 0.5
	_core_bar.offset_right = bar_w * 0.5
	_core_bar.offset_top = -(strip_h * 0.5 + bar_h * 0.5)
	_core_bar.offset_bottom = -(strip_h * 0.5 - bar_h * 0.5)
	# Medal: centered on the bar, bottom 4px above the edge, 1/3 size.
	var medal_w: float = clampf(vp.x * MEDAL_WIDTH_FRAC / 3.0, 37.0, 57.0)
	var medal_h: float = medal_w * MEDAL_ASPECT
	_start_button.offset_left = -medal_w * 0.5
	_start_button.offset_right = medal_w * 0.5
	_start_button.offset_top = -(medal_h + 4.0)
	_start_button.offset_bottom = -4.0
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


## Mob info panel layout (2026-12-03): same right-side spot as the
## tower panel (mutually exclusive, so they never overlap).
func _layout_enemy_panel() -> void:
	if _enemy_panel == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var w: float = clampf(vp.x * 0.30, 320.0, 460.0)
	var h: float = clampf(vp.y * 0.66, 300.0, 620.0)
	_enemy_panel.offset_left = -w - 12.0
	_enemy_panel.offset_right = -12.0
	_enemy_panel.offset_top = -h * 0.5
	_enemy_panel.offset_bottom = h * 0.5


func _update_hud() -> void:
	if _gold_label == null:
		return
	if _gold_label != null:
		_gold_label.text = "금화 %d" % gold
	if _evo_label != null:
		_evo_label.text = "진화석 %d" % evolution_stones
	# Flood stages: the top label shows flood progress (no wave
	# numbers exist). Stages 3-10 keep the wave label.
	if _is_flood_stage:
		if _flood_total > 0:
			var boss_txt: String = " · 보스 처치" if _final_boss_dead else (" · 보스 도망" if _final_boss_escaped else (" · 보스 등장" if _final_boss_spawned else " · 보스 대기"))
			_wave_label.text = "몹 %d / %d%s" % [_flood_spawned, _flood_total, boss_txt]
		elif phase == "prep":
			_wave_label.text = "건설 단계"
		else:
			_wave_label.text = ""
	else:
		var total_waves: int = int(stage.get("totalWaves", 10))
		_wave_label.text = "웨이브 %d / %d" % [maxi(wave_index, 1), total_waves] if wave_index > 0 else "웨이브 - / %d" % total_waves
	# Lives live on the image core-HP bar now (2026-12-02): it sits
	# in the bottom gear strip and shows "핵 HP n / 20" in core
	# mode (Stage 1), "체력 P% · HP / 1000" on classic stages.
	if _core_bar != null:
		# Flood stages: the image bar shows the CORE's HP (핵 HP
		# 20/20) instead of the old lives-as-1000 display.
		_core_bar.core_mode = _is_flood_stage
		_core_bar.set_state(lives, max_lives)
		_layout_bottom_hud()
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
		if _is_flood_stage:
			_prep_label.text = "건설 단계 — 타워를 골라 배치하세요" if not _build_closed else "시작 버튼을 누르세요"
		else:
			_prep_label.text = "건설 단계 — 타워를 골라 배치하세요" if not _build_closed else "다음 웨이브 — 시작 버튼을 누르세요"
	elif phase == "fighting":
		if _is_flood_stage:
			# Remaining = still queued + still alive. (Old formula
			# double-counted: (_flood_total - _flood_spawned) IS
			# spawn_events.size() for non-boss mobs, so it showed
			# 169 remaining out of 100 — fixed 2026-12-02.)
			_prep_label.text = "전투 중 — 적 %d · 남은 몹 %d" % [enemies.size(), spawn_events.size() + enemies.size()]
		else:
			_prep_label.text = "전투 중 — 적 %d" % enemies.size()
	else:
		_prep_label.text = ""
	# Gold medal start button: enabled only in prep; greyed out
	# once the flood starts (hover brightens, see _start_hovered).
	if _start_button != null and _start_button_btn != null:
		_start_button_btn.disabled = phase != "prep"
		if _start_button_btn.disabled:
			_start_button.modulate = Color(0.45, 0.45, 0.45)
		elif _start_hovered:
			_start_button.modulate = Color(1.15, 1.12, 1.05)
		else:
			_start_button.modulate = Color.WHITE
	# Speed buttons: active state follows pause / speed_level.
	_sync_speed_buttons()


## Bench mini-card text fit (2026-12-01): shrink the font from
## base_size down to min_size until the text fits max_width (the
## card's 84px inner width), so long names ("게틀링 발리스타",
## "강철 톱니 강화 +5") never overflow the gold frame. Measured
## with the actual font — no guessing from character counts.
func _fit_card_font_size(font: Font, text: String, base_size: int, min_size: int, max_width: float) -> int:
	var size: int = base_size
	while size > min_size and font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, size).x > max_width:
		size -= 1
	return size



func _show_message(text: String) -> void:
	if _message_label == null:
		return
	_message_label.text = text
	_message_timer = 2.5


# ---------------------------------------------------------------- game flow

func _process(delta: float) -> void:
	_tick_butterflies(delta)
	_tick_stream(delta)
	# Tower hover lives on mouse motion; when the cursor moves over a
	# HUD control (top/bottom bar, build list, a popup) the motion never
	# reaches the field, so clear the ring here instead — otherwise
	# it would stay lit while the player reads the panel.
	if _hovered_tower != null and get_viewport().gui_get_hovered_control() != null:
		_clear_tower_hover()
	# No FPS / draw-call display (final HUD design 2026-12-02):
	# the perf overlay was removed with the top bar.
	if phase == "won" or phase == "lost":
		_deselect_enemy()
		_tick_effects(delta)
		_tick_floaters(delta)
		return
	# Mob info panel (2026-12-03): live HP refresh while open; close
	# it if the mob is gone (freed, or dead without _on_enemy_died —
	# e.g. a corpse that was freed after its ~1s).
	if _selected_enemy != null:
		if not is_instance_valid(_selected_enemy) or not _selected_enemy.alive:
			_deselect_enemy()
		else:
			_enemy_info_t += delta
			if _enemy_info_t >= 0.25:
				_enemy_info_t = 0.0
				_refresh_enemy_info()
	if _message_timer > 0.0:
		_message_timer -= delta
		if _message_timer <= 0.0 and _message_label != null:
			_message_label.text = ""
	if phase == "prep":
		# Lucky Defense (2026-12-02): NO prep timer, NO auto-start —
		# the player starts the wave with the start button.
		_update_hud()
	elif phase == "fighting":
		_tick_spawns(delta)
		_tick_separation(delta)
		_tick_combat(delta)
		_update_hud()
		if spawn_events.is_empty() and enemies.is_empty():
			if _is_flood_stage:
				# Flood over + field empty: the stage clears when
				# the final boss is dead OR escaped (Ch.59: a leaked
				# boss costs 1 life like any mob now — it no longer
				# ends the stage as an instant loss in
				# _on_enemy_reached_core — so the clear is a 2-star
				# clear unless lives are full AND the boss died).
				if _final_boss_dead or _final_boss_escaped:
					_stage_cleared()
			else:
				# Classic wave clear (stages 2-10, unchanged).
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
		if kind == "jet":
			# Flame jet: width flickers, every layer fades (mats +
			# alphas are parallel arrays from _spawn_flame_jet).
			var wob: float = 1.0 + 0.18 * sin(float(e.get("seed", 0.0)) + (1.0 - frac) * 22.0)
			node.scale = Vector3(wob, wob, 1.0)
			var jmats: Array = e.get("mats", [])
			var jal: Array = e.get("alphas", [])
			for mi in range(jmats.size()):
				var mm: StandardMaterial3D = jmats[mi] as StandardMaterial3D
				if mm == null:
					continue
				var cc: Color = mm.albedo_color
				var ba: float = float(jal[mi]) if mi < jal.size() else 0.55
				cc.a = frac * ba
				mm.albedo_color = cc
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
## Deliberately NOT shown: DoT ticks (they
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


## Tower illustration path (HUD rework 2026-11-30, build list): the
## gallery art for a tower id, or "" when it has none. The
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
		_spawn_enemy(str(ev["enemyId"]), int(ev.get("pathIdx", 0)), float(ev.get("lane", 0.0)), float(ev.get("hpScale", 1.0)), float(ev.get("speedScale", 1.0)))
	# S8 frost (flood stage only): the old "every 5th wave" re-roll
	# has no waves to hang on — re-roll once at 50% flood progress
	# instead. Wave stages re-roll in _start_wave_classic.
	if _is_flood_stage and stage.get("modifiers", []).has("frostDebuff") and not _frost_rerolled and _flood_total > 0 and _flood_spawned * 2 >= _flood_total:
		_frost_rerolled = true
		_roll_frost_debuff()


## Separation (2026-12-03, Ch.69, user: fluid individual movement):
## a spatial hash over live enemies; each mob is pushed laterally
## away from neighbours closer than SEP_DIST. Battle writes the
## smoothed world-XZ push into enemy.sep_push; Enemy projects it
## onto its travel perpendicular inside the road clamp, so the push
## can never shove a mob off the road. O(n) via the grid — safe at
## 800-2600 mobs. Bosses are skipped (they walk alone). Runs for
## flood AND classic stages (shared movement code).
func _tick_separation(delta: float) -> void:
	var grid: Dictionary = {}
	for e in enemies:
		if e == null or not is_instance_valid(e) or not e.alive:
			continue
		if bool(e.def.get("isBoss", false)):
			continue
		var p: Vector3 = e.global_position
		var key: Vector2i = Vector2i(int(floor(p.x / SEP_CELL)), int(floor(p.z / SEP_CELL)))
		if not grid.has(key):
			grid[key] = []
		(grid[key] as Array).append(e)
	if grid.is_empty():
		return
	var smooth: float = clampf(delta * 5.0, 0.0, 1.0)
	for e in enemies:
		if e == null or not is_instance_valid(e) or not e.alive:
			continue
		if bool(e.def.get("isBoss", false)):
			e.sep_push = e.sep_push.lerp(Vector2.ZERO, smooth)
			continue
		var p: Vector3 = e.global_position
		var cx: int = int(floor(p.x / SEP_CELL))
		var cz: int = int(floor(p.z / SEP_CELL))
		var push: Vector2 = Vector2.ZERO
		for ox in range(-1, 2):
			for oz in range(-1, 2):
				var cell: Array = grid.get(Vector2i(cx + ox, cz + oz), [])
				for nb in cell:
					if nb == e:
						continue
					var d: Vector2 = Vector2(p.x - nb.global_position.x, p.z - nb.global_position.z)
					var dist: float = d.length()
					if dist <= 0.01 or dist >= SEP_DIST:
						continue
					push += d / dist * (1.0 - dist / SEP_DIST)
		if push.length() > 1.0:
			push = push.normalized()
		push *= SEP_MAX_PUSH
		e.sep_push = e.sep_push.lerp(push, smooth)


## Flood spawn: lane + hp/speed scales come from the flood event
## (progress-based, see _flood_scale_at); direct callers (tests,
## split children) fall back to the current flood progress.
func _spawn_enemy(enemy_id: String, path_idx: int = 0, lane: float = 0.0, hp_scale: float = -1.0, speed_scale: float = -1.0) -> void:
	var edef: Dictionary = data.enemy(enemy_id)
	if edef.is_empty():
		return
	if hp_scale < 0.0 or speed_scale < 0.0:
		var sc: Vector2 = _current_scale()
		hp_scale = sc.x
		speed_scale = sc.y
	var wpts: Array = path_world
	if path_idx >= 0 and path_idx < path_worlds.size():
		wpts = path_worlds[path_idx]
	var enemy: Enemy = Enemy.new()
	# Flood lane clamp: the wide ribbon takes lanes to ±1.2;
	# other stages keep the old ±0.85 clamp. Wide-road stages
	# keep the wide lanes to ±2.4 along the WHOLE route
	# (2026-12-03, user: every road 3+ cells wide — no funnel
	# back to ±1.2), so mobs stay spread and never leave the
	# road. flare_to_frac 0.0 = no taper in enemy.gd (eff_max
	# stays lane_max).
	if _wide_road_stage:
		enemy.lane_offset = clampf(lane, -S2_LANE_FLARE_MAX, S2_LANE_FLARE_MAX)
		enemy.lane_max = S2_LANE_FLARE_MAX
		enemy.flare_to_frac = 0.0
		enemy.flare_lane_max = S2_LANE_FLARE_MAX
	elif _is_flood_stage:
		enemy.lane_offset = clampf(lane, -1.2, 1.2)
		enemy.lane_max = 1.2
	else:
		enemy.lane_offset = clampf(lane, -0.85, 0.85)
		enemy.lane_max = 0.85
	enemy.choke_from_frac = CHOKE_FROM_FRAC
	enemy.choke_to_frac = CHOKE_TO_FRAC
	enemy.setup(edef, wpts, hp_scale, speed_scale)
	if _is_flood_stage:
		if bool(edef.get("isBoss", false)):
			_final_boss_spawned = true
		else:
			_flood_spawned += 1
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
	# Flood stages (2026-12-02, user): mobs x0.7 so ~100 of them
	# fill the wide path side-to-side instead of one big file.
	# Node scale only — HP/speed/range math is untouched.
	if _is_flood_stage:
		enemy.scale = Vector3.ONE * FLOOD_MOB_SCALE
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
	# Main entrance takes the biggest share; the rest split down.
	# 4-6 paths (2026-12-03, stages 2-10 maps): the old table only
	# covered 2-3 paths, and 5+ paths indexed past its end.
	var ratios: Array = [0.6, 0.4]
	if n_paths == 3:
		ratios = [0.5, 0.3, 0.2]
	elif n_paths == 4:
		ratios = [0.4, 0.3, 0.2, 0.1]
	elif n_paths == 5:
		ratios = [0.3, 0.25, 0.2, 0.15, 0.1]
	elif n_paths >= 6:
		ratios = [0.25, 0.2, 0.2, 0.15, 0.1, 0.1]
	while ratios.size() < n_paths:
		ratios.append(0.1)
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


## Start button: flood stages (1-2) start the FLOOD; stages 3-10
## start the next WAVE (classic flow, unchanged from 0078fde).
func start_wave(early_bonus: int = -1) -> void:
	if phase != "prep":
		return
	# PREVIEW ONLY (2026-12-02): the build row (tower waiting
	# area) disappears when the wave starts, so the map view
	# expands into the freed space instead of leaving an empty
	# black bar. The combat status label (_prep_label, "전투 중 —
	# 적 N · 남은 몹 N") is reparented onto the HUD layer, floating
	# just above the thin bottom strip, so the status stays visible.
	if _build_bottom_panel != null:
		_build_bottom_panel.visible = false
	if _prep_label != null and _hud_layer != null and _prep_label.get_parent() != _hud_layer:
		var old_parent: Node = _prep_label.get_parent()
		if old_parent != null:
			old_parent.remove_child(_prep_label)
		_hud_layer.add_child(_prep_label)
		_prep_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		_prep_label.offset_left = 8.0
		_prep_label.offset_right = 620.0
		_prep_label.offset_top = -(_gear_strip_h + 28.0)
		_prep_label.offset_bottom = -(_gear_strip_h + 4.0)
	if _is_flood_stage:
		_start_flood()
	else:
		_start_wave_classic(early_bonus)


## Classic wave start (stages 3-10, unchanged from 0078fde):
## one wave def at a time, split across entrances, S8 frost
## re-roll every 5th wave. Build still closes at the first start
## (Lucky Defense) and never reopens.
## ---- Passive skills (2026-12-03, user) ----
## P-SPAWN-* gates mob spawns; P-HP-* raises max core lives.
## Unlocks live in GameState.passive_unlocked (bought in the
## lobby upgrade window for gold — Ch.49 wired the purchase:
## GameState.unlock_passive + the lobby unlock button); the
## tower skill_unlocked dict is also honored as a fallback.
## (2026-12-03, user: all non-slime mobs are spawn skills.)
## Only archetype-"basic" mobs spawn without a skill — they are
## each stage's filler (S1's happens to be a slime; S2's is an
## iguana, S5's a scorpion, ...). Gating the basics too would
## leave stages 3/5/6/7/9/10 with NO ungated mob at all (they
## have no slime in their wave defs) — an empty flood + boss
## only. basic-archetype defs are therefore NOT in this map:
## e-s1-basic, e-s2-basic, e-s2-variant-slime-wind, e-s3-basic,
## e-s4-basic, e-s4-flying-swarm, e-s4-variant-slime-mist,
## e-s5-basic, e-s5-variant-iguana-heat, e-s6-basic,
## e-s6-basic-raider, e-s7-basic, e-s7-variant-wanderer,
## e-s8-basic, e-s8-variant-slime-frost, e-s9-basic, e-s10-basic,
## e-s10-basic-elite (18 defs). Bosses are never gated either.
## S1 has per-type nodes (rabbit/mushroom/boar/winged); S2..S10
## have one node per stage. "날개달린 버섯" has no enemy def of
## its own — the S1 wasp (e-s1-flying, 초원 말벌) is the only
## flying S1 mob, so it is gated by P-SPAWN-WINGED as its
## stand-in (flagged in report).
const SPAWN_GATE: Dictionary = {
	"e-s1-fast": "P-SPAWN-RABBIT",
	"e-s1-flying": "P-SPAWN-WINGED",
	"e-s1-flying-elite": "P-SPAWN-WINGED",
	"e-s1-special": "P-SPAWN-MUSHROOM",
	"e-s1-tank": "P-SPAWN-BOAR",
	"e-s1-tank-elite": "P-SPAWN-BOAR",
	"e-s2-fast": "P-SPAWN-S2",
	"e-s2-fast-elite": "P-SPAWN-S2",
	"e-s2-special": "P-SPAWN-S2",
	"e-s2-special-elite": "P-SPAWN-S2",
	"e-s2-tank": "P-SPAWN-S2",
	"e-s3-fast": "P-SPAWN-S3",
	"e-s3-special": "P-SPAWN-S3",
	"e-s3-tank": "P-SPAWN-S3",
	"e-s3-tank-elite": "P-SPAWN-S3",
	"e-s3-flying-elite": "P-SPAWN-S3",
	"e-s4-fast": "P-SPAWN-S4",
	"e-s4-special": "P-SPAWN-S4",
	"e-s4-tank": "P-SPAWN-S4",
	"e-s4-tank-elite": "P-SPAWN-S4",
	"e-s5-fast": "P-SPAWN-S5",
	"e-s5-special": "P-SPAWN-S5",
	"e-s5-tank": "P-SPAWN-S5",
	"e-s5-tank-elite": "P-SPAWN-S5",
	"e-s5-flying": "P-SPAWN-S5",
	"e-s5-flying-elite": "P-SPAWN-S5",
	"e-s6-fast": "P-SPAWN-S6",
	"e-s6-fast-elite": "P-SPAWN-S6",
	"e-s6-special": "P-SPAWN-S6",
	"e-s6-tank": "P-SPAWN-S6",
	"e-s6-tank-golem-rock": "P-SPAWN-S6",
	"e-s6-elite-whelp": "P-SPAWN-S6",
	"e-s7-fast": "P-SPAWN-S7",
	"e-s7-special": "P-SPAWN-S7",
	"e-s7-tank": "P-SPAWN-S7",
	"e-s7-tank-elite": "P-SPAWN-S7",
	"e-s7-flying-elite": "P-SPAWN-S7",
	"e-s8-fast": "P-SPAWN-S8",
	"e-s8-fast-elite": "P-SPAWN-S8",
	"e-s8-special": "P-SPAWN-S8",
	"e-s8-tank": "P-SPAWN-S8",
	"e-s8-tank-elite": "P-SPAWN-S8",
	"e-s8-flying": "P-SPAWN-S8",
	"e-s8-flying-elite": "P-SPAWN-S8",
	"e-s9-fast": "P-SPAWN-S9",
	"e-s9-fast-elite": "P-SPAWN-S9",
	"e-s9-special": "P-SPAWN-S9",
	"e-s9-tank": "P-SPAWN-S9",
	"e-s9-tank-golem-fire": "P-SPAWN-S9",
	"e-s9-flying": "P-SPAWN-S9",
	"e-s9-flying-elite": "P-SPAWN-S9",
	"e-s9-elite-dragon": "P-SPAWN-S9",
	"e-s10-fast": "P-SPAWN-S10",
	"e-s10-special": "P-SPAWN-S10",
	"e-s10-special-elite": "P-SPAWN-S10",
	"e-s10-tank": "P-SPAWN-S10",
	"e-s10-tank-golem-abyss": "P-SPAWN-S10",
	"e-s10-flying": "P-SPAWN-S10",
	"e-s10-flying-elite": "P-SPAWN-S10",
}


func _passive_unlocked(passive_id: String) -> bool:
	if _gs == null:
		return false
	if _gs.has_method("is_tower_unlocked") and bool(_gs.call("is_tower_unlocked", passive_id)):
		return true
	var pu: Variant = _gs.get("passive_unlocked") if "passive_unlocked" in _gs else null
	if pu is Dictionary:
		return bool((pu as Dictionary).get(passive_id, false))
	return false


## Highest unlocked P-HP node wins (chain 25 -> 30 -> 40).
func _max_lives_from_passives() -> int:
	if _passive_unlocked("P-HP-40"):
		return 40
	if _passive_unlocked("P-HP-30"):
		return 30
	if _passive_unlocked("P-HP-25"):
		return 25
	return int(data.balance.get("startLife", 20))


## True when this enemy id may spawn (bosses are never gated).
func _mob_spawn_allowed(enemy_id: String) -> bool:
	var gate: String = str(SPAWN_GATE.get(enemy_id, ""))
	if gate.is_empty():
		return true
	return _passive_unlocked(gate)


func _start_wave_classic(early_bonus: int = -1) -> void:
	# Lucky Defense (2026-12-02): no early-start bonus anymore —
	# there is no prep timer to be early against. The parameter
	# stays so existing callers (tests) keep compiling.
	# Pressing start CLOSES the build phase for the rest of the
	# stage — no more construction after this, even between waves.
	_build_closed = true
	_cancel_placing()
	_refresh_build_list()
	wave_index += 1
	phase = "fighting"
	spawn_timer = 0.0
	wave_time = 0.0 # Flutter _waveTime resets per wave (cooldowns/buffs are wave-relative)
	# Phase 2: wave-relative per-tower state resets (self-accel stacks,
	# summon cooldowns, curse-pulse timers are all wave_time-based).
	_self_accel.clear()
	_summon_cooldowns.clear()
	_curse_pulse.clear()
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
		# Passive spawn gate (2026-12-03): mushroom / boar / winged
		# mobs spawn only for players who unlocked the node.
		if not _mob_spawn_allowed(eid):
			continue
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
	spawn_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time"]) < float(b["time"]))
	sound.play("wave_start")
	_update_hud()


func _start_flood() -> void:
	# Lucky Defense (2026-12-02): no early-start bonus anymore —
	# there is no prep timer to be early against.
	# Pressing start CLOSES the build phase for the rest of the
	# stage — no more construction after this. One start per stage.
	# NO WAVES: this starts the FLOOD (see _build_flood_queue) —
	# mobs pour in continuously until the final boss, who walks in
	# last and alone. wave_index is set to 1 only as a "started"
	# marker for old callers; nothing counts waves anymore.
	_build_closed = true
	_cancel_placing()
	_refresh_build_list()
	wave_index = 1
	phase = "fighting"
	spawn_timer = 0.0
	wave_time = 0.0 # combat clock (cooldowns/buffs are wave_time-based)
	# Phase 2: per-tower state resets (self-accel stacks,
	# summon cooldowns, curse-pulse timers are all wave_time-based).
	_self_accel.clear()
	_summon_cooldowns.clear()
	_curse_pulse.clear()
	_flood_spawned = 0
	_final_boss_spawned = false
	_final_boss_dead = false
	_final_boss_escaped = false
	_frost_rerolled = false
	_build_flood_queue()
	# S8 frost: roll at flood start (the old wave-5 roll is gone);
	# it re-rolls once more at 50% progress (see _tick_spawns).
	if stage.get("modifiers", []).has("frostDebuff"):
		_roll_frost_debuff()
	sound.play("wave_start")
	_update_hud()


## Flood progress (0..1): non-boss mobs spawned / planned.
func _flood_progress() -> float:
	if _flood_total <= 0:
		return 0.0
	return clampf(float(_flood_spawned) / float(_flood_total), 0.0, 1.0)


## HP/speed scale at a flood progress: the old per-wave scale
## (enemyHpScalePerWave^(wave-1), speed 1+(wave-1)*0.045) with the
## wave number replaced by progress across the stage — early mobs
## are wave-1 weak, the final boss is final-wave strong. Returns
## Vector2(hp_scale, speed_scale). Flood stages: flood mobs AND the
## final boss cap at FLOOD_SCALE_CAP_WAVE (x1.19) — a full 1.09^9
## (x2.17) flood is not clearable by T1 towers (measured: the
## upgraded test field lost with 70 kills at cap 4, and the boss
## reached the core with ~1100 HP left at full scale even walking
## at x0.35 speed).
func _flood_scale_at(progress: float, cap_wave: float = FLOOD_SCALE_CAP_WAVE) -> Vector2:
	var total_waves: float = float(maxi(1, int(stage.get("totalWaves", 10))))
	var eff_wave: float = minf(1.0 + clampf(progress, 0.0, 1.0) * (total_waves - 1.0), cap_wave)
	var hp_scale: float = pow(float(data.balance.get("enemyHpScalePerWave", 1.09)), eff_wave - 1.0)
	var speed_scale: float = (1.0 + (eff_wave - 1.0) * float(data.balance.get("enemySpeedScalePerWave", 0.045))) * FLOOD_SPEED_MULT
	return Vector2(hp_scale, speed_scale)


## Current scale for a direct spawn (tests, split children):
## flood progress scale on a flood stage, wave scale elsewhere.
func _current_scale() -> Vector2:
	if _is_flood_stage:
		return _flood_scale_at(_flood_progress())
	var hp: float = pow(float(data.balance.get("enemyHpScalePerWave", 1.09)), float(maxi(0, wave_index - 1)))
	var spd: float = 1.0 + float(maxi(0, wave_index - 1)) * float(data.balance.get("enemySpeedScalePerWave", 0.045))
	return Vector2(hp, spd)


## Flood target (2026-12-03, user): +200 mobs per stage — S1 800,
## S2 1000, S3 1200, ... S10 2600 (800 + 200*(n-1)). Ch.87
## (2026-12-04, user): +300 mobs on every stage (base 500 -> 800).
## The raw wave defs hold the composition; the queue is
## stride-sampled (or cycled, when the defs hold fewer) to the
## target, so the mix of archetypes is preserved, nothing invented.
func _flood_target_total(stage_n: int, nonboss_total: int) -> int:
	return 800 + 200 * maxi(0, stage_n - 1)


## Build the flood queue from the stage's wave defs (waves.json
## is kept as the composition source — no new data file):
##  * every non-boss spawn, in wave order (weak first), is one
##    queue entry; the queue is then stride-sampled to the target.
##  * every stage mixes in elite variants (~1 in 12, deterministic):
##    an existing "<id>-elite" def replaces the base mob — the
##    sheet-patch elite numbers (hp x2.4, reward x2) are reused,
##    no new elite system. Stage 1 included since 2026-12-02
##    (user: captains/bosses must come mixed with regular mobs) —
##    S1 elite defs exist (e-s1-flying-elite, e-s1-tank-elite) and
##    share their anchor's moveSpeed, so they move at flood pace.
##  * mid bosses are DROPPED (never spawned, never grant stones).
##  * the final boss (highest waveIndex boss def) is appended
##    LAST, alone, after a short delay.
##  * Ch.69 (2026-12-03, user): spawns are ONE mob every 0.05s,
##    individually — no bursts, because a burst IS a line. The mob
##    order is shuffled (no weak-first runs of one type), each spawn
##    picks a random lateral position across the full entrance
##    width, and entrances take exact shares (same 60:40 / 50:30:20
##    shares as the old wave split; secondary entrances start 2.5s
##    late). 800 mobs take ~40s at 20/s (same inflow as the old
##    bursts, but 1-by-1). Interval is one constant
##    (FLOOD_SPAWN_INTERVAL) so it is easy to tune later.
func _build_flood_queue() -> void:
	spawn_events.clear()
	var stage_id: String = str(stage.get("id", "stage-1"))
	var stage_n: int = int(str(stage_id).trim_prefix("stage-"))
	var wdefs: Array = data.waves_for_stage(stage_id)
	var ids: Array = []
	var boss_id: String = ""
	var boss_wave: int = -1
	for w in wdefs:
		var wi: int = int(w.get("waveIndex", 0))
		for group in w.get("spawns", []):
			var eid: String = str(group.get("enemyId", ""))
			if eid.is_empty():
				continue
			if bool(data.enemy(eid).get("isBoss", false)):
				if wi > boss_wave:
					boss_wave = wi
					boss_id = eid
				continue # mid bosses (and the final boss here) are not flood mobs
			# Passive spawn gate (2026-12-03): mushroom / boar /
			# winged mobs enter the flood only when unlocked.
			# (Elite swaps below derive from these ids, so gated
			# elites are excluded automatically.)
			if not _mob_spawn_allowed(eid):
				continue
			for i in range(int(group.get("count", 0))):
				ids.append(eid)
	_final_boss_id = boss_id
	# Elite mixing (all stages since 2026-12-02, user: captains must
	# come mixed with regular mobs — was stage 2+ only): deterministic
	# ~1-in-12 swap to the existing "-elite" def of the same anchor,
	# when one exists.
	for i in range(ids.size()):
		if i % 12 == 5:
			var elite_id: String = str(ids[i]) + "-elite"
			if not data.enemy(elite_id).is_empty():
				ids[i] = elite_id
	var target: int = _flood_target_total(stage_n, ids.size())
	var sampled: Array = []
	if ids.size() <= target:
		sampled = ids.duplicate()
	else:
		for j in range(target):
			sampled.append(ids[int(float(j) * float(ids.size()) / float(target))])
	# PREVIEW ONLY (800-mob flood): when the defs hold fewer than
	# the target (S1: 185 < 800), cycle the sampled mix in order
	# until the target is reached — same archetype mix, repeated.
	if sampled.size() < target and not sampled.is_empty():
		var base: Array = sampled.duplicate()
		while sampled.size() < target:
			sampled.append(base[sampled.size() % base.size()])
	_flood_total = sampled.size()
	var n_paths: int = maxi(1, path_worlds.size())
	# Individual spawns (2026-12-03, Ch.69, user: "한줄씩 나오는거
	# 자체가 문제" — a burst IS a line, so bursts are gone): the
	# mob order is shuffled (no more weak-first runs of one type),
	# entrances are assigned in exact shares then shuffled too, and
	# each mob spawns ALONE every FLOOD_SPAWN_INTERVAL (0.05s) at a
	# random lateral position across the full entrance width.
	# 800 mobs take ~40s at 20/s (same inflow as the old bursts).
	for i in range(sampled.size() - 1, 0, -1):
		var j: int = randi_range(0, i)
		var tmp = sampled[i]
		sampled[i] = sampled[j]
		sampled[j] = tmp
	var shares_total: Array = _split_spawn_count(sampled.size(), n_paths) if n_paths > 1 else [sampled.size()]
	var path_list: Array = []
	for pi in range(n_paths):
		var share: int = int(shares_total[pi]) if pi < shares_total.size() else 0
		for k in range(share):
			path_list.append(pi)
	for i in range(path_list.size() - 1, 0, -1):
		var j2: int = randi_range(0, i)
		var tmp2 = path_list[i]
		path_list[i] = path_list[j2]
		path_list[j2] = tmp2
	var max_lane: float = S2_LANE_FLARE_MAX if _wide_road_stage else 1.2
	var last_t: float = 0.0
	for i in range(sampled.size()):
		var pi: int = int(path_list[i]) if i < path_list.size() else 0
		var pdelay: float = 0.0 if pi == 0 else SECONDARY_SPAWN_DELAY
		var t_spawn: float = float(i) * FLOOD_SPAWN_INTERVAL + pdelay
		last_t = maxf(last_t, t_spawn)
		var prog: float = float(i) / float(maxi(1, sampled.size()))
		var sc: Vector2 = _flood_scale_at(prog)
		spawn_events.append({"time": t_spawn, "enemyId": str(sampled[i]), "pathIdx": pi, "lane": randf_range(-max_lane, max_lane), "hpScale": sc.x, "speedScale": sc.y})
	# Final boss: LAST, alone, on the main entrance — kept as the
	# stage finale (2026-12-02 decision: the user asked captains/
	# bosses to come mixed in AND at the same speed, but the final
	# boss stays the finale — mixing it mid-flood would let a leak
	# end the stage instantly mid-run. What changed is its SPEED:
	# it now walks at full flood pace (FLOOD_BOSS_SPEED_MULT 1.0,
	# def moveSpeed 1.0) instead of trailing alone at ~1/4 pace.
	# Elites (대장) ARE mixed into the flood on every stage now.
	if not _final_boss_id.is_empty():
		var boss_sc: Vector2 = _flood_scale_at(1.0) # capped like the flood (x1.19): a T1 field cannot kill the full-scale boss (x2.17, ~1955 HP) inside one walk
		spawn_events.append({"time": last_t + FLOOD_BOSS_DELAY, "enemyId": _final_boss_id, "pathIdx": 0, "lane": 0.0, "hpScale": boss_sc.x, "speedScale": boss_sc.y * FLOOD_BOSS_SPEED_MULT})
	spawn_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time"]) < float(b["time"]))


## One-time stage stone (2026-12-02, user): the stage's single
## evolution stone, paid on its FIRST clear only. Returns true
## when granted, false when this stage already paid (repeat
## clear, or a double call — idempotent via GameState).
func _grant_stage_evo_stone() -> bool:
	if _gs == null or not _gs.has_method("grant_stage_evolution_stone"):
		return false
	var stage_id: String = str(stage.get("id", "stage-1"))
	if not bool(_gs.call("grant_stage_evolution_stone", stage_id)):
		return false
	evolution_stones = int(_gs.get("evolution_stones"))
	_run_evo_stones_earned += SkillTreeData.STAGE_EVOLUTION_STONES
	return true


## Stage stars (2026-12-03, Ch.59 — user rule):
##   1 star = failed (lives 0). Next stage stays locked.
##   3 stars = perfect clear: the final boss died AND lives are
##   still full (no leak at all).
##   2 stars = every other clear with lives left (boss died but
##   something leaked, or the boss escaped with lives to spare).
func _compute_stars() -> int:
	if lives <= 0:
		return 1
	if _final_boss_dead and lives >= max_lives:
		return 3
	return 2


## Stage clear (no-wave flood): the final
## boss is dead and the field is empty. There is NO wave-clear
## bonus anymore (no waves) and NO campaign checkpoint — the stage is a standalone run. What
## persists is the skill tree (gold was banked per kill) + the
## cleared-stage unlock. The overlay reports the run's kills and gold.
func _stage_cleared() -> void:
	_clear_zones()
	_clear_chasers()
	phase = "won"
	sound.play("clear_fanfare")
	var stone_txt: String = " · 진화석 +1" if _grant_stage_evo_stone() else ""
	var stars: int = _compute_stars()
	var clear_title: String = "완벽한 클리어!" if stars >= 3 else "스테이지 클리어!"
	_show_overlay(true, clear_title, "모든 몹을 처치했습니다. 처치 %d · 금화 %d%s" % [kills, gold, stone_txt], stars)
	# Sequential unlock stays: clearing records the stage so the
	# next one opens. No field/ether is carried anywhere.
	# (Ch.59: the star count rides along — 2/3 stars unlock, a
	# 1-star record never reaches here.)
	if _gs != null and _gs.has_method("mark_stage_cleared"):
		_gs.call("mark_stage_cleared", str(stage.get("id", "stage-1")), stars)
	_update_hud()


## Wave clear (stages 3-10, classic flow from 0078fde): back to prep
## between waves; on the final wave the stage is won. The ONLY change from 0078fde is the checkpoint:
## carryover is removed globally, so a final-wave clear records
## the unlock (mark_stage_cleared) and carries NOTHING.
## On a flood stage this just forwards to _stage_cleared
## (scripted-clear callers use it to force a clear).
func _wave_cleared() -> void:
	if _is_flood_stage:
		_final_boss_dead = true
		_stage_cleared()
		return
	# Phase 2: zones and chasers are wave-scoped.
	_clear_zones()
	_clear_chasers()
	sound.play("wave_clear")
	if wave_index >= int(stage.get("totalWaves", 10)):
		phase = "won"
		# Stage-clear fanfare (2026-11-26) REPLACES stage_clear here:
		# one triumphant sound, not two at once. stage_clear stays
		# Stage-clear fanfare.
		sound.play("clear_fanfare")
		var stone_txt2: String = " · 진화석 +1" if _grant_stage_evo_stone() else ""
		var stars2: int = _compute_stars()
		var clear_title2: String = "완벽한 클리어!" if stars2 >= 3 else "스테이지 클리어!"
		_show_overlay(true, clear_title2, "%d웨이브를 모두 막아냈습니다.%s" % [int(stage.get("totalWaves", 10)), stone_txt2], stars2)
		# Carryover REMOVED (2026-12-02, global): the clear only
		# records the unlock — no field/ether is carried.
		# (Ch.59: the star count rides along — 2/3 stars unlock.)
		if _gs != null and _gs.has_method("mark_stage_cleared"):
			_gs.call("mark_stage_cleared", str(stage.get("id", "stage-1")), stars2)
	else:
		phase = "prep"
		prep_time_left = 0.0 # ready between waves (no timer)
		_show_message("웨이브 %d 클리어!" % wave_index)
	_update_hud()


func _show_overlay(won: bool, title: String, text: String, stars: int = -1) -> void:
	_overlay_title.text = title
	_overlay_text.text = text
	# Stage-end stars (2026-12-03, Ch.59): the ResultStars row
	# shows 1-3 stars on a stage result, hidden (-1) for any
	# overlay that is not a stage result.
	if _overlay_stars != null:
		_overlay_stars.stars = stars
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
	# Win keeps 다시 시작 / 로비로; fail shows 업그레이드 / 나가기
	# only (clear flow untouched — the win buttons are simply
	# hidden on fail, not removed).
	if _overlay_restart_btn != null:
		_overlay_restart_btn.visible = won
	if _overlay_lobby_btn != null:
		_overlay_lobby_btn.visible = won
	if _overlay_upgrade_btn != null:
		_overlay_upgrade_btn.visible = not won
	if _overlay_exit_btn != null:
		_overlay_exit_btn.visible = not won
	_overlay.visible = true


func _on_enemy_died(enemy: Enemy) -> void:
	enemies.erase(enemy)
	if enemy == _selected_enemy:
		_deselect_enemy()
	kills += 1
	var ether_reward: int = int(enemy.def.get("etherReward", 0))
	ether += ether_reward
	# Lucky Defense (2026-12-02): kill gold — the enemy def's
	# goldReward wins when present (2026-12-03: slime 1, mushroom
	# 2, boar 3, winged 3); defs without one fall back to the
	# archetype table (every mob 1, boss 2). Elites pay their def
	# value, no doubling. GameState.add_gold persists at once.
	var arch: String = str(enemy.def.get("archetype", "basic"))
	var gold_gain: int = int(enemy.def.get("goldReward", int(SkillTreeData.GOLD_PER_KILL.get(arch, SKILL_GOLD_BOSS))))
	# Run counter first: the game-over screen reports exactly what
	# this run earned, from the same number that gets banked below.
	_run_gold_earned += gold_gain
	if _gs != null and _gs.has_method("add_gold"):
		_gs.call("add_gold", gold_gain)
		gold = int(_gs.get("gold"))
	else:
		gold += gold_gain
	# Boss kills grant NOTHING anymore (2026-12-03, Ch.71 full
	# removal: 강화석 are gone — no grant, no variable). Only the
	# star-system flag survives: a final-boss kill marks the stage
	# for 3-star purposes. Evolution stones come only from the
	# one-time stage-clear reward, see _grant_stage_evo_stone.
	if bool(enemy.def.get("isBoss", false)):
		if _is_flood_stage:
			var is_final: bool = str(enemy.def.get("id", "")) == _final_boss_id or (int(enemy.def.get("stoneDrop", 0)) == 2 and _final_boss_id.is_empty())
			if is_final:
				_final_boss_dead = true
		else:
			# Classic stages (Ch.59): a boss dying on the final
			# wave is the final boss for star purposes — a full-
			# lives final-wave boss kill is a 3-star clear.
			if wave_index >= int(stage.get("totalWaves", 10)):
				_final_boss_dead = true
	sound.play_death(bool(enemy.def.get("isBoss", false)), bool(enemy.def.get("flying", false)), str(enemy.def.get("archetype", "basic")))
	# Death goo (2026-12-03, Ch.78): green/blue slime burst instead
	# of the old brass flash — the kill still reads, all-ages.
	_spawn_hit_effect(enemy.global_position + Vector3(0, 0.6, 0), _goo_color_for(enemy), 1.0 if not bool(enemy.def.get("isBoss", false)) else 2.2, "goo")
	# Split trait: spawn 2 basic slimes at the same path position.
	if "split" in enemy.def.get("traits", []) and not bool(enemy.def.get("isBoss", false)):
		for i in range(2):
			var edef: Dictionary = data.enemy("e-s1-basic")
			var sc2: Vector2 = _current_scale()
			var hp_scale: float = sc2.x
			var speed_scale: float = sc2.y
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


## Game over (2026-12-02, gold-on-death): the run's earned gold
## is ALREADY banked — every kill called GameState.add_gold,
## which saves at once — so nothing earned is lost when the core
## falls. (Evolution stones come only from the one-time
## stage-clear reward, so a failed run earns none.) This makes one
## explicit save_game() call as a belt-and-braces (e.g. if a
## future change batches saves), then shows the result screen with
## THIS RUN's rewards only (non-zero lines only): "게임결과 실패"
## + "얻은 금화: N" + "얻은 진화석: N". The
## numbers come from the run counters, which count exactly what
## was banked — the screen and the lobby save agree by
## construction. (2026-12-03 currency cleanup + Ch.71: the old
## "얻은 강화석: N" line is gone — 강화석 no longer exist at all.)
func _show_game_over(reason: String) -> void:
	phase = "lost"
	sound.play("stage_fail")
	# Ch.59: a failure records 1 star (best-record only, so it
	# never lowers a 2/3-star record) and unlocks nothing.
	if _gs != null and _gs.has_method("record_stage_stars"):
		_gs.call("record_stage_stars", str(stage.get("id", "stage-1")), 1)
	if _gs != null and _gs.has_method("save_game"):
		_gs.call("save_game")
	var lines: Array = [reason]
	if _run_gold_earned > 0:
		lines.append("얻은 금화: %d" % _run_gold_earned)
	if _run_evo_stones_earned > 0:
		lines.append("얻은 진화석: %d" % _run_evo_stones_earned)
	_show_overlay(false, "게임결과 실패", "\n".join(lines), 1)


func _on_enemy_reached_core(enemy: Enemy) -> void:
	enemies.erase(enemy)
	if enemy == _selected_enemy:
		_deselect_enemy()
	# Flood stages, final boss (Ch.59 rule change — the old instant
	# loss is gone): the boss leaks like any mob now — 1 life, and
	# the escape flag is set. If lives are left, the stage still
	# ends in a 2-star clear once the field empties (see _process);
	# if the remaining mobs drain the last life, it is a 1-star
	# failure instead. Classic stages keep -1 life for every mob,
	# boss included.
	if _is_flood_stage and bool(enemy.def.get("isBoss", false)):
		_final_boss_escaped = true
		lives -= 1
		sound.play("life_lost")
		_show_message("최종 보스가 핵을 공격했다! 생명 -1 · 보스가 도망갔다")
		enemy.queue_free()
		if lives <= 0:
			lives = 0
			_show_game_over("핵이 함락되었습니다")
		_update_hud()
		return
	# Flutter: every enemy that reaches the core costs exactly 1 life
	# (the old boss=5 rule is gone with the 6-A shield rework).
	lives -= 1
	sound.play("life_lost")
	_show_message("핵이 공격받았다! 생명 -1")
	enemy.queue_free()
	if lives <= 0:
		lives = 0
		_show_game_over("핵이 함락되었습니다")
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
		var aura_r: float = float(other.def.get("auraRadius", other.def.get("range", 2.0)))
		# Buff coverage shape (2026-12-03, Ch.77; radius 3x3 since
		# Ch.81): standardized buff towers (tier < 5) cover a 3x3-tile
		# SQUARE (Chebyshev distance <= auraRadius), so the square
		# floor display is exactly true. Top-tier buff towers (5-D/6-D)
		# keep the old circular coverage.
		var inside: bool = false
		if _is_square_aura_def(other.def):
			var d: Vector3 = tpos - other.global_position
			inside = maxf(absf(d.x), absf(d.z)) / TILE <= aura_r
		else:
			inside = tpos.distance_to(other.global_position) / TILE <= aura_r
		if inside:
			aspd += float(other.def.get("buffAttackSpeed", 0.0))
			dmg += float(other.def.get("buffDamage", 0.0))
	return Vector2(aspd, dmg)


## Square-aura buff towers (2026-12-03, Ch.77; radius 3x3 since
## Ch.81): support towers (damageType "none") below the top tier
## (T5+) cover a square area — 3x3 tiles at auraRadius 1 — instead
## of a circle, so the floor display reads in tiles. Top-tier buff
## towers (5-D, 6-D) keep their old circular coverage (their range
## display is the same gold square as other towers).
func _is_square_aura_def(tdef: Dictionary) -> bool:
	return str(tdef.get("damageType", "")) == "none" and int(tdef.get("tier", 0)) < 5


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
	# Lucky Defense skill tree: +10% range per middle-track level,
	# but only on attack_range lanes (GameState.tower_range_mult).
	var r: float = float(tower.def.get("range", 3.0)) * _skill_range_mult(tower)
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
			marker.position = Vector3(w.x, pad_top_y(cell) + 0.06, w.z)
			marker.visible = true
		else:
			marker.visible = false
	_show_message("혹한! 무작위 6칸의 타워 공격속도 −40%")
	_update_hud()


## S6: click a sealed slot to break the rockfall open for evolution
## stones. Returns true if the slot was unlocked.
## (GDD 11장: 16칸 해금 가능. Cost was 마력석 30 (no GDD number —
## = old summon cost); 2026-12-03, Ch.71, user: 진화석 2개 per slot.
## NOTE: 16 slots x 2 = 32 stones, but only 13 evolution stones exist
## in the whole game (3 starting + 10 stage clears) and towers compete
## for the same stones — all 16 slots can never be unlocked. Recorded
## honestly in GDD Ch.71; user may retune later.)
func try_unlock_locked_slot(cell: Vector2i) -> bool:
	if not locked_cells.has(cell):
		return false
	if evolution_stones < locked_unlock_cost:
		_show_message("봉인 해금에 진화석 %d개가 필요합니다 (보유 %d개)" % [locked_unlock_cost, evolution_stones])
		return false
	# Spend through GameState (persisted) when present; mirror only
	# in bare headless runs without the autoload.
	if _gs != null and _gs.has_method("spend_evolution_stones"):
		if not bool(_gs.call("spend_evolution_stones", locked_unlock_cost)):
			return false
		evolution_stones = int(_gs.get("evolution_stones"))
	else:
		evolution_stones -= locked_unlock_cost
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
				# S8 frost: x0.6 on frosted slots.
				# (6-D active AS x2 buff removed 2026-12-03 with all
				# actives; the 6-D passive slow aura is untouched.)
				# Lucky Defense skill tree: +10% attack speed per middle-
				# track level, but only on attack_speed lanes
				# (GameState.tower_attack_speed_mult).
				var spd_mul: float = mult.x * _gimmick_attack_speed_mult(cell) * _skill_speed_mult(tower) * _self_accel_mult(tower)
				tower.cooldown = 1.0 / (atk_speed * spd_mul)
				# S3 altar: +20% damage on altar cells.
				_fire_tower(tower, target, mult.y * _gimmick_damage_mult(cell))
				# Phase 2: summon attempt + self-accel stack, once per attack.
				_try_summon(tower)
				_note_self_accel(tower)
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
		# Range is Chebyshev (square, 2026-12-03, Ch.81) so the
		# tile-aligned square range display is exactly true.
		var dv: Vector3 = pos - e.global_position
		var dist_tiles: float = maxf(absf(dv.x), absf(dv.z)) / TILE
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
		# Chebyshev (square) range, like _find_target_at (Ch.81).
		var dv: Vector3 = muzzle_pos - e.global_position
		var d: float = maxf(absf(dv.x), absf(dv.z))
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
	# Lucky Defense skill tree: +10% per power-track level of the
	# tower (GameState.tower_damage_mult).
	_fire_at(tower.muzzle_world_position(), target, tower.def, damage_mult * _skill_damage_mult(tower))


## ---- Upgrade Merchant: tier bonus multipliers (2026-11-26) ----
## Shared fire path for all towers. Chain lightning
## hits chainTargets enemies TOTAL (primary + nearest others) — the
## old code added chainTargets extras on top of the primary.
func _fire_at(muzzle_pos: Vector3, target: Enemy, tower_def: Dictionary, damage_mult: float) -> void:
	var chain: int = int(tower_def.get("chainTargets", 0))
	if chain > 0:
		var hits: Array = [target]
		hits.append_array(_chain_targets(muzzle_pos, target, float(tower_def.get("range", 3.0)), tower_def.get("tags", []), chain - 1))
		for h in hits:
			_apply_hit(h, tower_def, damage_mult, h != target)
		# Chain hit effect + bolts use the tower's pastel element
		# color (2026-12-03: light pastel tones, never dark).
		var bolt_color: Color = DesignTokens.projectile_color(str(tower_def.get("damageType", "physical")))
		_spawn_hit_effect(target.global_position + Vector3(0, 0.8, 0), bolt_color, 0.9, str(tower_def.get("damageType", "physical")), int(tower_def.get("tier", 1)))
		for h in hits:
			_spawn_bolt(muzzle_pos, h.global_position + Vector3(0, 0.8, 0), int(tower_def.get("tier", 1)), bolt_color)
		# Phase 2: one splash + one zone per attack, centered on the primary target.
		_fire_splash(target.global_position, tower_def, float(tower_def.get("damage", 0)) * damage_mult, target)
		_maybe_spawn_zone(target.global_position, tower_def)
		return
	# 2-B Flamethrower (2026-12-03, Ch.82, user: "불을 뿜는 이펙트로
	# 교체"): no projectile — it spews a flame jet from the nozzle
	# toward the target. Damage (direct + burn + zone) is applied
	# immediately, exactly as the projectile hit did; only the
	# visual changes. Numbers untouched (V4: direct 8.0, burnDps
	# 8.0, zoneDps 3.5, zoneRadius 2.2).
	if str(tower_def.get("id", "")) == "2-B":
		_apply_hit(target, tower_def, damage_mult, false)
		var jet_color: Color = DesignTokens.projectile_color("fire")
		_spawn_hit_effect(target.global_position + Vector3(0, 0.7, 0), jet_color, 0.55, "fire", int(tower_def.get("tier", 1)))
		_fire_splash(target.global_position, tower_def, float(tower_def.get("damage", 0)) * damage_mult, target)
		_maybe_spawn_zone(target.global_position, tower_def)
		_spawn_flame_jet(muzzle_pos, target.global_position + Vector3(0, 0.7, 0), int(tower_def.get("tier", 1)))
		return
	var proj: Projectile = Projectile.new()
	proj.setup(muzzle_pos, target, float(tower_def.get("damage", 0)) * damage_mult, str(tower_def.get("damageType", "physical")), tower_def, self)
	add_child(proj)


func _apply_hit(enemy: Enemy, tower_def: Dictionary, damage_mult: float, chained: bool) -> void:
	var base: float = float(tower_def.get("damage", 0)) * damage_mult
	if chained:
		base *= 0.5
	enemy.take_damage(base, str(tower_def.get("damageType", "physical")), tower_def)


func _on_projectile_hit(proj: Projectile, target: Enemy) -> void:
	if not is_instance_valid(target) or not target.alive:
		return
	var tower_def: Dictionary = proj.attacker_def
	var dmg: float = proj.damage
	# Recompute with the projectile's stored damage (already includes mult).
	target.take_damage(dmg, proj.damage_type, tower_def)
	var color: Color = DesignTokens.projectile_color(proj.damage_type)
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
			e.take_direct_damage(float(z["dps"]) * delta, str(tdef.get("damageType", "fire")))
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
		# to every enemy inside the curse radius. The curse radius is
		# separate from the buff auraRadius (2026-12-04, Ch.83): the
		# buff is 3x3 (radius 1) while the curse covers 4 tiles.
		# Direct-hit curse towers (damage > 0) apply their curse on
		# hit instead.
		if float(tdef.get("curseTakenDamageUp", 0.0)) > 0.0 and float(tdef.get("damage", 0.0)) <= 0.0:
			var key: int = tower.instance_id
			if wave_time >= float(_curse_pulse.get(key, 0.0)):
				_curse_pulse[key] = wave_time + 1.0
				var radius: float = float(tdef.get("curseRadius", tdef.get("auraRadius", tdef.get("range", 3.0))))
				var dur: float = float(tdef.get("curseSeconds", 3.0))
				for e in enemies:
					if not is_instance_valid(e) or not e.alive:
						continue
					# Curse coverage follows the square display for
					# square-aura defs (Chebyshev), circular otherwise
					# (2026-12-03, Ch.81). Only 2-K uses this pulse
					# (damage 0); other curse towers apply on hit.
					var inside: bool = false
					if _is_square_aura_def(tdef):
						var dv: Vector3 = tower.global_position - e.global_position
						inside = maxf(absf(dv.x), absf(dv.z)) / TILE <= radius
					else:
						inside = tower.global_position.distance_to(e.global_position) / TILE <= radius
					if inside:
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

## ---- Upgrade Merchant (2026-11-26) ----
## ---- Well of Desire (GDD ch.12) ----

## ---- M3: quit to lobby ----

func _on_quit_pressed() -> void:
	# No checkpoint write (carryover is gone); gold/stones earned
	# so far are already banked per kill. Reset the speed scale first.
	_paused = false
	Engine.time_scale = 1.0
	get_tree().change_scene_to_file("res://scenes/lobby.tscn")


## Game-over -> 업그레이드 (2026-12-02, user): the lobby opens
## straight into the upgrade (skill-tree) window so the kept run
## gold can be spent at once. The flag is transient (never
## saved); the lobby clears it when it opens the window.
func _on_gameover_upgrade_pressed() -> void:
	_paused = false
	Engine.time_scale = 1.0
	if _gs != null:
		_gs.set("open_upgrade_on_lobby", true)
	get_tree().change_scene_to_file("res://scenes/lobby.tscn")


## Actives removed 2026-12-03 (user: "액티브 스킬은 전부 제거해줘. 이젠 필요없어").
## Removed: _active_remaining / _on_active_pressed / _damage_all_enemies /
## _activate_selected_active (6-A asgardLegion, 6-B fireBurst, 6-C freeze,
## 6-D timeWarp, 6-E timeStop, H-1 scrapStorm, H-2 charm, H-3 chimera,
## H-4 pushback, H-5 abyssKernel) + the 6-A Asgard dummy system
## (_build_dummy_meshes / _update_dummy_multimesh / _spawn_asgard_dummies /
## _clear_dummies). Passive effects (debuffs, buff auras — incl. the 6-E
## slow aura) and auto summons (3-F/4-F) are untouched.



## Per-element impact burst. Fire: big + long + bright core.
## Frost: pale burst + flat shatter ring. Spark: bright white core +
## fast outer flash. Physical: single burst. Capped at 24 concurrent
## effects so a busy fight cannot blow the draw budget (each burst
## is 1 draw while alive).
## Death-goo color (2026-12-03, Ch.78, user: green/blue slime, NOT
## red blood — all-ages): ice/frost mobs pop blue, everything else
## pops slime green.
func _goo_color_for(enemy: Enemy) -> Color:
	var id: String = str(enemy.def.get("id", ""))
	var nm: String = str(enemy.def.get("name", ""))
	if "ice" in id or "frost" in id or "snow" in id or "빙결" in nm or "얼음" in nm or "눈" in nm or "서리" in nm:
		return Color(0.35, 0.65, 1.0)
	return Color(0.45, 0.85, 0.25)


func _spawn_hit_effect(pos: Vector3, color: Color, size: float, damage_type: String = "physical", tier: int = 1) -> void:
	if _effects.size() >= 24:
		return
	# M5 tier scaling: higher tiers burst bigger (element coloring
	# unchanged). Callers pass the attacking tower's tier; enemy
	# death bursts stay tier 1.
	var s: float = size * tier_visual_scale(tier)
	match damage_type:
		"fire":
			_spawn_burst(pos, color, s * 1.35, 0.35)
			# Ch.82: deep orange core — the old (1.0, 0.85, 0.4)
			# x 2.0 read yellow-white.
			_spawn_burst(pos, Color(1.0, 0.62, 0.2), s * 0.6, 0.20)
		"frost":
			# Ch.82: saturated frost blue — the old (0.75, 0.9, 1.0)
			# x 2.0 read pale white-blue.
			_spawn_burst(pos, DesignTokens.element_color("frost"), s, 0.30)
			_spawn_burst(pos, color, s * 1.5, 0.30, true)
		"spark":
			# Ch.82: saturated spark yellow — the old (1.0, 0.98,
			# 0.85) x 3.5 was pure white. Default emission 1.0.
			_spawn_burst(pos, DesignTokens.element_color("spark"), s * 0.55, 0.15)
			_spawn_burst(pos, color, s, 0.22)
		"goo":
			# Death goo (2026-12-03, Ch.78, user: green/blue slime,
			# all-ages — NOT red blood): a glossy blob + a flat ground
			# puddle, low emission so it reads as wet slime, not a
			# glowing burst.
			_spawn_burst(pos, color, s, 0.40, false, 0.35)
			_spawn_burst(pos + Vector3(0, -0.45, 0), color, s * 1.5, 0.55, true, 0.35)
		_:
			_spawn_burst(pos, color, s, 0.25)


func _spawn_burst(pos: Vector3, color: Color, size: float, life: float, flat: bool = false, emission: float = 1.0) -> void:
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
## Chain bolt: a thin glowing box between two points. Color is the
## firing tower's pastel element color (default: pale-yellow spark).
func _spawn_bolt(from_pos: Vector3, to_pos: Vector3, tier: int = 1, color: Color = Color(1.0, 0.93, 0.62)) -> void:
	if _effects.size() >= 24:
		return
	var dist: float = from_pos.distance_to(to_pos)
	if dist < 0.2:
		return
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = color
	# Ch.82: emission 1.0, not 3.0 — the old 3.0 clipped the pale
	# yellow bolt to white. The bolt color is now the saturated
	# spark element color (DesignTokens.projectile_color).
	mat.emission_energy_multiplier = 1.0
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


## Flame jet (2-B flamethrower, Ch.82): a cone of fire from the
## nozzle toward the target — nothing is thrown. Outer orange cone
## (narrow at the nozzle, widening toward the target) + inner
## yellow cone + ember spheres near the muzzle. Flickers and fades
## over ~0.35s. Visual only; the caller applies the damage.
func _spawn_flame_jet(from_pos: Vector3, to_pos: Vector3, tier: int = 1) -> void:
	if _effects.size() >= 24:
		return
	var dist: float = from_pos.distance_to(to_pos)
	if dist < 0.3:
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var node := Node3D.new()
	add_child(node)
	node.global_position = from_pos
	node.look_at(to_pos, Vector3.UP)
	var ts: float = tier_visual_scale(tier)
	var fire_col: Color = DesignTokens.element_color("fire")
	var mats: Array = []
	var alphas: Array = []
	# Outer cone: CylinderMesh runs along +Y (top = small radius);
	# rotated +90 deg about X so +Y maps to +Z (nozzle side) and the
	# wide base ends up at -Z (target side). Scaled along its axis
	# to the full muzzle->target distance.
	var outer := MeshInstance3D.new()
	var oc := CylinderMesh.new()
	oc.top_radius = 0.10 * ts
	oc.bottom_radius = 0.55 * ts
	oc.height = 1.0
	outer.mesh = oc
	var om := StandardMaterial3D.new()
	# Ch.82: alpha 0.85 + emission 0.7 — opaque enough that the
	# orange reads over the bright ground disc instead of washing
	# out to pale yellow.
	om.albedo_color = Color(fire_col.r, fire_col.g, fire_col.b, 0.85)
	om.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	om.emission_enabled = true
	om.emission = fire_col
	om.emission_energy_multiplier = 0.7
	outer.material_override = om
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	outer.rotation_degrees.x = 90.0
	outer.position = Vector3(0, 0, -dist * 0.5)
	outer.scale = Vector3(1.0, dist, 1.0)
	node.add_child(outer)
	mats.append(om)
	alphas.append(0.85)
	# Inner cone: hotter yellow core, shorter and slimmer.
	var inner := MeshInstance3D.new()
	var ic := CylinderMesh.new()
	ic.top_radius = 0.06 * ts
	ic.bottom_radius = 0.30 * ts
	ic.height = 1.0
	inner.mesh = ic
	var im := StandardMaterial3D.new()
	# Ch.82: deep orange core (1.0, 0.55, 0.15), emission 0.6 —
	# the earlier (1.0, 0.85, 0.35) x 1.4 core clipped to pale
	# yellow-white and dominated the cone.
	im.albedo_color = Color(1.0, 0.55, 0.15, 0.9)
	im.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	im.emission_enabled = true
	im.emission = Color(1.0, 0.55, 0.15)
	im.emission_energy_multiplier = 0.6
	inner.material_override = im
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inner.rotation_degrees.x = 90.0
	inner.position = Vector3(0, 0, -dist * 0.45)
	inner.scale = Vector3(1.0, dist * 0.9, 1.0)
	node.add_child(inner)
	mats.append(im)
	alphas.append(0.9)
	# Embers: a few small orange spheres drifting along the jet.
	for i in range(3):
		var ember := MeshInstance3D.new()
		var es := SphereMesh.new()
		es.radius = (0.07 + 0.03 * rng.randf()) * ts
		es.height = es.radius * 2.0
		ember.mesh = es
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(fire_col.r, fire_col.g, fire_col.b, 0.9)
		em.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		em.emission_enabled = true
		em.emission = fire_col
		em.emission_energy_multiplier = 0.8
		ember.material_override = em
		ember.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ember.position = Vector3(rng.randf_range(-0.25, 0.25) * ts, rng.randf_range(-0.2, 0.2) * ts, -dist * rng.randf_range(0.15, 0.6))
		node.add_child(ember)
		mats.append(em)
		alphas.append(0.9)
	_effects.append({"node": node, "time_left": 0.35, "max_time": 0.35, "mats": mats, "alphas": alphas, "seed": rng.randf() * 10.0, "kind": "jet"})


# ---------------------------------------------------------------- placement

## ---- Tower info-panel stat block (2026-11-30, user request) ----
## Base stats + crit + one effect line per mechanic the tower has.
## Every number comes straight from towers.json (Phase 2 fields
## included) — the panel never invents values. Used by both the
## field-tower and bench-stack selection refreshes.
func _fmt_num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return str(snappedf(v, 0.01))


func _tower_stats_text(tdef: Dictionary) -> String:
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
		if float(tdef.get("damage", 0.0)) <= 0.0:
			# Aura curse (2-K, 2026-12-04 Ch.83): the curse radius is
			# separate from the buff auraRadius — show it (buff "반경
			# 1칸" is on the buff line below).
			var curse_r: float = float(tdef.get("curseRadius", tdef.get("auraRadius", rng)))
			lines.append("저주: 받는 피해 +%s%% (%s초, 반경 %s칸)" % [_fmt_num(float(tdef.get("curseTakenDamageUp", 0.0))), _fmt_num(float(tdef.get("curseSeconds", 3.0))), _fmt_num(curse_r)])
		else:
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
	# 2026-12-03 currency cleanup: the "처치 N기당 마력석 +N" tooltip
	# line is gone (the grant is gone too — _note_direct_kill deleted
	# in Ch.71; H-1's kill resource granted 마력석, which no longer exist).
	if float(tdef.get("selfAccelPct", 0.0)) > 0.0:
		lines.append("타격당 공속 +%s%% (최대 +%s%%)" % [_fmt_num(float(tdef.get("selfAccelPct", 0.0))), _fmt_num(float(tdef.get("selfAccelMax", 0.0)))])
	# 2026-12-03 currency cleanup: the "웨이브당 마력석 +N" tooltip
	# line is gone (the grant in _wave_cleared is gone too — Ch.71).
	if float(tdef.get("slowAuraPct", 0.0)) > 0.0:
		lines.append("상시 적 이속 -%d%% 오라 (반경 %s칸)" % [int(round(float(tdef.get("slowAuraPct", 0.0)))), aura_r])
	var skill_note2: String = _skill_bonus_text(tdef)
	if skill_note2 != "":
		lines.append(skill_note2)
	return "\n".join(lines)


func _cancel_placing() -> void:
	placing_def = {}
	_build_placing = false
	_build_selected_id = ""
	_hide_ghost()
	_update_pad_visibility()
	_update_range_aura()
	_refresh_build_list()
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
	# Stage-1: slot pads are hidden by default (the field reads
	# as a normal map, not a checkerboard) and appear only while
	# placing a tower. Other stages: hill pads ARE the terrain —
	# always visible.
	if _pad_mesh != null:
		_pad_mesh.visible = (not _flat_pads) or not placing_def.is_empty()


func _hide_ghost() -> void:
	if ghost != null and is_instance_valid(ghost):
		ghost.queue_free()
	ghost = null


## Place the armed tower on a slot. Build-list placements enforce
## capacity (max units per tower); direct/test placements
## (placing_def set without _build_placing) skip the cap.
## A placed tower keeps a carried reinforcement level when the
## unit came from the campaign checkpoint. The tower stays armed
## while it still has capacity left, so the next unit lands at
## once; it disarms at the cap.
func _place_tower_at(cell: Vector2i) -> bool:
	if placing_def.is_empty():
		return false
	if _build_closed and _build_placing:
		_show_message("건설이 종료되었습니다 — 시작 버튼을 누른 뒤에는 지을 수 없습니다")
		return false
	if locked_cells.has(cell):
		_show_message("봉인된 칸입니다 — 먼저 클릭해서 진화석 %d개로 해금하세요" % locked_unlock_cost)
		return false
	if not is_slot_cell(cell) or field.has(cell):
		_show_message("여기에는 지을 수 없습니다")
		return false
	var tid: String = str(placing_def.get("id", ""))
	if _build_placing and _build_remaining(tid) <= 0:
		_show_message("이 타워는 최대 수량에 도달했습니다")
		return false
	var tower: Tower = Tower.new()
	tower.setup(placing_def, cell)
	add_child(tower)
	# Flood stages (2026-12-02, user): towers x0.8.
	# Node scale only — range/damage math is untouched.
	if _is_flood_stage:
		tower.scale = Vector3.ONE * FLOOD_TOWER_SCALE
	tower.position = cell_to_world(cell) + Vector3(0, pad_top_y(cell), 0) # hill pads (classic stages): the tower stands on the hilltop
	field[cell] = tower
	# Gallery unlock: a built tower counts as obtained.
	if _gs != null and _gs.has_method("mark_tower_obtained"):
		_gs.call("mark_tower_obtained", tid)
	sound.play("click")
	_refresh_build_list()
	_update_hud()
	if _build_placing and _build_remaining(tid) <= 0:
		_cancel_placing()
	return true
# ---------------------------------------------------------------- Lucky Defense helpers (2026-12-02)
## Skill-tree node table, build list, capacity and upgrade effects.
## GameState is the single source of truth for unlocks / upgrades /
## gold / evolution stones; battle only mirrors gold/stones locally
## for the HUD. Node ids ARE tower ids ("1-A"); the 8 NEW* nodes have
## no tower data and never reach the build list.

## Load the skill-tree node table: data/skill_tree.json first (the
## shared contract), SkillTreeData as fallback (same 34 nodes).
func _load_skill_tree_nodes() -> void:
	_skill_nodes.clear()
	if FileAccess.file_exists(SKILL_TREE_JSON_PATH):
		var text: String = FileAccess.get_file_as_string(SKILL_TREE_JSON_PATH)
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			var nodes: Variant = (parsed as Dictionary).get("nodes", [])
			if nodes is Array:
				for raw in nodes:
					if not (raw is Dictionary):
						continue
					var tid: Variant = (raw as Dictionary).get("tower_id", null)
					if tid == null or str(tid).is_empty():
						continue # NEW* nodes: no tower data yet
					_skill_nodes[str(tid)] = {
						"name": str(raw.get("name", tid)),
						"tier": int(raw.get("tier", 0)),
						"line": str(raw.get("line", "?")),
						"side": str(raw.get("side", "?")),
						"middle_track": str(raw.get("middle_track", "attack_range")),
					}
	if not _skill_nodes.is_empty():
		return
	# Fallback: the in-code tree (lane ids -> tower ids).
	for lane in SkillTreeData.lanes():
		for n in lane["nodes"]:
			var tid2: String = SkillTreeData.tower_id_for_lane_node(str((n as Dictionary).get("id", "")))
			if tid2.is_empty() or tid2.begins_with("NEW"):
				continue
			_skill_nodes[tid2] = {
				"name": str((n as Dictionary).get("name", tid2)).replace("
", " "),
				"tier": SkillTreeData.tier_for(tid2),
				"line": str(lane.get("name", "?")),
				"side": str(lane.get("side", "?")),
				"middle_track": SkillTreeData.middle_track_for(tid2),
			}


## Mirror the GameState skill economy into battle locals (HUD/debug
## read these; the save is the single source of truth).
func _load_skill_state() -> void:
	gold = int(_gs.get("gold")) if _gs != null and _gs_has("gold") else 0
	evolution_stones = int(_gs.get("evolution_stones")) if _gs != null and _gs_has("evolution_stones") else SkillTreeData.STARTING_EVOLUTION_STONES


## Defensive property check for the Node-typed _gs (a bare _gs.get()
## on a missing property is an error in some builds).
func _gs_has(prop: String) -> bool:
	if _gs == null:
		return false
	for p in _gs.get_property_list():
		if str(p.get("name", "")) == prop:
			return true
	return false


## Max buildable units of a tower (GameState.tower_max_units; 0 when
## locked). Local fallback mirrors it from SkillTreeData.
func _skill_max_units(tower_id: String) -> int:
	if _gs != null and _gs.has_method("tower_max_units"):
		return int(_gs.call("tower_max_units", tower_id))
	if _gs == null or not _gs_has("skill_unlocked"):
		return 0
	if not bool((_gs.get("skill_unlocked") as Dictionary).has(tower_id)):
		return 0
	var cap: int = _skill_upgrade_level_local(tower_id, SkillTreeData.TRACK_CAPACITY)
	return int(SkillTreeData.capacity_max_units_for(tower_id, cap))


func _skill_upgrade_level_local(tower_id: String, track: String) -> int:
	if _gs != null and _gs.has_method("skill_upgrade_level"):
		return int(_gs.call("skill_upgrade_level", tower_id, track))
	if _gs == null or not _gs_has("skill_upgrades"):
		return 0
	var entry: Variant = (_gs.get("skill_upgrades") as Dictionary).get(tower_id, {})
	if entry is Dictionary:
		return clampi(int((entry as Dictionary).get(track, 0)), 0, SkillTreeData.UPGRADE_MAX_LEVEL)
	return 0


## Skill damage multiplier for one tower (+10%/power level).
func _skill_damage_mult(tower: Tower) -> float:
	var tid: String = str(tower.def.get("id", ""))
	if _gs != null and _gs.has_method("tower_damage_mult"):
		return float(_gs.call("tower_damage_mult", tid))
	return 1.0 + SkillTreeData.POWER_DAMAGE_PER_LEVEL * float(_skill_upgrade_level_local(tid, SkillTreeData.TRACK_POWER))


## Skill attack-speed multiplier (+10%/middle level, attack_speed lanes only).
func _skill_speed_mult(tower: Tower) -> float:
	var tid: String = str(tower.def.get("id", ""))
	if _gs != null and _gs.has_method("tower_attack_speed_mult"):
		return float(_gs.call("tower_attack_speed_mult", tid))
	if SkillTreeData.middle_track_for(tid) != "attack_speed":
		return 1.0
	return 1.0 + SkillTreeData.MIDDLE_STAT_PER_LEVEL * float(_skill_upgrade_level_local(tid, SkillTreeData.TRACK_MIDDLE))


## Skill range multiplier (+10%/middle level, attack_range lanes only).
func _skill_range_mult(tower: Tower) -> float:
	var tid: String = str(tower.def.get("id", ""))
	if _gs != null and _gs.has_method("tower_range_mult"):
		return float(_gs.call("tower_range_mult", tid))
	if SkillTreeData.middle_track_for(tid) != "attack_range":
		return 1.0
	return 1.0 + SkillTreeData.MIDDLE_STAT_PER_LEVEL * float(_skill_upgrade_level_local(tid, SkillTreeData.TRACK_MIDDLE))


func _skill_range_mult_for_def(tdef: Dictionary) -> float:
	var tid: String = str(tdef.get("id", ""))
	if _gs != null and _gs.has_method("tower_range_mult"):
		return float(_gs.call("tower_range_mult", tid))
	if SkillTreeData.middle_track_for(tid) != "attack_range":
		return 1.0
	return 1.0 + SkillTreeData.MIDDLE_STAT_PER_LEVEL * float(_skill_upgrade_level_local(tid, SkillTreeData.TRACK_MIDDLE))


## One-line skill bonus for the selection panel / stat text.
func _skill_bonus_text(tdef: Dictionary) -> String:
	var tid: String = str(tdef.get("id", ""))
	var power: int = _skill_upgrade_level_local(tid, SkillTreeData.TRACK_POWER)
	var middle: int = _skill_upgrade_level_local(tid, SkillTreeData.TRACK_MIDDLE)
	var parts: Array = []
	if power > 0:
		parts.append("파워 +%d%%" % (power * 10))
	if middle > 0:
		var track_name: String = "공속" if SkillTreeData.middle_track_for(tid) == "attack_speed" else "사거리"
		parts.append("%s +%d%%" % [track_name, middle * 10])
	if parts.is_empty():
		return ""
	return "스킬 보너스: " + " · ".join(parts)


## Field count / capacity bookkeeping (capacity counts field towers).
func _field_count_of(tower_id: String) -> int:
	var n: int = 0
	for cell in field.keys():
		var t: Tower = field[cell]
		if is_instance_valid(t) and str(t.def.get("id", "")) == tower_id:
			n += 1
	return n


func _build_capacity_of(tower_id: String) -> int:
	for e in _build_list:
		if str(e.get("tower_id", "")) == tower_id:
			return int(e.get("capacity", 1))
	return _skill_max_units(tower_id)


func _build_remaining(tower_id: String) -> int:
	return maxi(0, _build_capacity_of(tower_id) - _field_count_of(tower_id))


## Rebuild the build-list data from the save's unlocked set.
## BAN LIFTED (2026-12-04, user — Ch.86): every unlocked tower is
## buildable — no chain-maximum filter anymore. Skill-tree nodes
## themselves are untouched, and towers already on the field stay
## (this only gates new construction). The list is the pure
## SkillTreeData rule (unlocked = buildable).
func _rebuild_build_list() -> void:
	_build_list.clear()
	if data == null:
		return
	var unlocked: Dictionary = {}
	if _gs != null and _gs_has("skill_unlocked"):
		unlocked = _gs.get("skill_unlocked")
	var buildable: Dictionary = {}
	for tid in SkillTreeData.buildable_towers(unlocked):
		buildable[str(tid)] = true
	for tid in unlocked.keys():
		var tid_s: String = str(tid)
		if not buildable.has(tid_s):
			continue # not in buildable_towers (Ch.86: unlocked = buildable)
		var tdef: Dictionary = data.tower(tid_s)
		if tdef.is_empty():
			continue # NEW* nodes and unknown ids have no tower data
		_build_list.append({
			"node_id": tid_s, "tower_id": tid_s, "def": tdef,
			"capacity": _skill_max_units(tid_s),
		})
	# No carryover: the list is exactly the skill-tree unlocks.


## Build-list card frame: selected (gold) / exhausted (dim) / normal.
func _build_card_stylebox(selected: bool, exhausted: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if selected:
		sb.bg_color = Color(0.26, 0.22, 0.13)
		sb.border_color = DesignTokens.BRASS_LIGHT
		sb.set_border_width_all(3)
	elif exhausted:
		sb.bg_color = Color(0.07, 0.07, 0.08)
		sb.border_color = DesignTokens.OUTLINE
		sb.set_border_width_all(2)
	else:
		sb.bg_color = Color(0.10, 0.09, 0.08)
		sb.border_color = DesignTokens.BRASS
		sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


## Render the build list into the bottom bar (same mini gallery card
## format as the old bench: gold frame + illustration + name + an
## "X<n>" remaining-count line, X = max units minus built units.
## Hidden once build closes.
func _refresh_build_list() -> void:
	if _build_box == null:
		return
	_build_card_nodes.clear()
	_build_hover_id = ""
	for child in _build_box.get_children():
		child.queue_free()
	for i in range(_build_list.size()):
		var entry: Dictionary = _build_list[i]
		var tdef: Dictionary = entry.get("def", {})
		var tid: String = str(entry.get("tower_id", ""))
		var remaining: int = _build_remaining(tid)
		var item := PanelContainer.new()
		item.add_theme_stylebox_override("panel", _build_card_stylebox(tid == _build_selected_id, remaining <= 0))
		var tid_copy: String = tid
		item.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				_on_build_card_pressed(tid_copy))
		item.mouse_entered.connect(func() -> void:
			_build_hover_id = tid_copy
			item.modulate = Color(1.15, 1.15, 1.15))
		item.mouse_exited.connect(func() -> void:
			if _build_hover_id == tid_copy:
				_build_hover_id = ""
			item.modulate = Color.WHITE)
		_build_card_nodes.append(item)
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 2)
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(vbox)
		var img_box := Control.new()
		img_box.custom_minimum_size = Vector2(84, 84)
		img_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(img_box)
		var img_bg := PanelContainer.new()
		img_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		img_bg.add_theme_stylebox_override("panel", DesignTokens.stylebox(Color(0.02, 0.02, 0.03), DesignTokens.BRASS_DARK, 1, 4))
		img_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		img_box.add_child(img_bg)
		var art_path: String = _tower_art_path(tid)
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
		# Hotkey hint REMOVED (2026-12-03, user — the 1-0 number on the
		# card looked meaningless). The 1-0 keys still select cards
		# (_unhandled_key_input / _hotkey_place); only the on-card
		# number is gone. Remaining buildable count is shown as
		# "X<n>" on the count line below the name instead.
		var name_l := _make_label()
		name_l.add_theme_font_override("font", FONT_KR_BOLD)
		name_l.add_theme_font_size_override("font_size", _fit_card_font_size(FONT_KR_BOLD, str(tdef.get("name", "?")), 12, 10, 84.0))
		name_l.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_l.text = str(tdef.get("name", "?"))
		vbox.add_child(name_l)
		var count_l := _make_label()
		count_l.add_theme_font_override("font", FONT_KR_BOLD)
		count_l.add_theme_font_size_override("font_size", 12)
		count_l.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT if remaining > 0 else DesignTokens.TEXT_SECONDARY)
		count_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Remaining buildable count as "X<n>" (2026-12-03, user):
		# max units (개체수) minus already-built units. "X0" at
		# capacity — the card is dimmed (exhausted stylebox) and
		# pressing it refuses with "최대 수량에 도달했습니다".
		count_l.text = "X%d" % remaining
		vbox.add_child(count_l)
		_build_box.add_child(item)
	if _build_list.is_empty():
		var hint2: Label = _make_label()
		hint2.text = "해금한 타워가 없습니다 — 로비 업그레이드에서 타워를 해금하세요"
		_build_box.add_child(hint2)
	if _build_scroll != null:
		_build_scroll.visible = not _build_closed


## Click a build-list card: arm placing for that tower (toggle off
## when re-clicking the armed one). Build phase only; at capacity
## the card refuses with a message.
func _on_build_card_pressed(tower_id: String) -> void:
	if _build_closed or phase != "prep":
		_show_message("건설이 종료되었습니다")
		return
	if _build_remaining(tower_id) <= 0:
		_show_message("이 타워는 최대 수량에 도달했습니다")
		return
	if not placing_def.is_empty() and _build_selected_id == tower_id:
		_cancel_placing()
		return
	var entry: Dictionary = {}
	for e in _build_list:
		if str(e.get("tower_id", "")) == tower_id:
			entry = e
			break
	if entry.is_empty():
		return
	_deselect()
	placing_def = entry.get("def", {})
	_build_placing = true
	_build_selected_id = tower_id
	_show_message("%s 배치 중 — 빈 패드를 클릭하세요" % str(placing_def.get("name", "?")))
	_show_ghost()
	_update_pad_visibility()
	_update_range_aura()
	_refresh_build_list()



## TEST ONLY: grant the six T1 tree towers in memory (never saved)
## so debug_simulate / shot probes can exercise combat on a fresh
## save, where the contract default is "nothing unlocked".
func _debug_grant_tier1() -> void:
	if _gs != null and _gs_has("skill_unlocked"):
		var unlocked: Dictionary = _gs.get("skill_unlocked")
		for tid in ["1-A", "1-C", "1-D", "1-E", "1-F", "1-H"]:
			unlocked[tid] = true
	_rebuild_build_list()
	_refresh_build_list()


# ---------------------------------------------------------------- selection / sell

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
	if _select_panel != null:
		_select_panel.visible = false
	_deselect_enemy()
	_update_range_aura()


## Mob info (2026-12-03, user: click a mob to see what it is).
## Selecting a mob closes the tower panel (mutual exclusion — see
## _deselect), and vice versa. The panel shows live HP (refreshed
## every 0.25s in _process) and closes itself when the mob dies,
## leaks, or the stage ends.
func _select_enemy(enemy: Enemy) -> void:
	_deselect()
	_selected_enemy = enemy
	_enemy_info_t = 0.0
	_refresh_enemy_info()
	if _enemy_panel != null:
		_enemy_panel.visible = true


func _deselect_enemy() -> void:
	_selected_enemy = null
	if _enemy_panel != null:
		_enemy_panel.visible = false


## Nearest alive mob to a screen point, by SCREEN distance (36px).
## Screen-space, not ground-space: flying mobs hover at y~1.1, so
## a click on their visible body raycasts to a ground point ~1.2
## units away from their XZ — outside any sane ground radius. The
## body center is what the player actually clicks, so project it
## and compare on screen. Corpses are not in `enemies` (erased at
## death in _on_enemy_died), so they can never be picked.
func _enemy_at_screen(screen_pos: Vector2) -> Enemy:
	if camera == null:
		return null
	var best: Enemy = null
	var best_d: float = 36.0
	for e in enemies:
		if e == null or not is_instance_valid(e) or not e.alive:
			continue
		var d: float = camera.unproject_position(e.global_position).distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = e
	return best


const _ENEMY_ARCH_KO: Dictionary = {"basic": "기본", "fast": "신속", "tank": "탱커", "special": "특수", "boss": "보스"}
const _ENEMY_TRAIT_KO: Dictionary = {
	"swarm": "무리", "fast": "신속", "dodge": "회피", "bulky": "거구",
	"split": "분열", "armored": "장갑", "flying": "비행", "regen": "재생",
	"stealth": "은신", "fireResist": "화염 저항", "shield": "보호막",
	"heavyArmor": "중장갑", "frostResist": "빙결 저항", "slowResist": "둔화 저항",
	"heal": "치유", "resilient": "강인", "boss": "보스", "burrow": "굴착",
	"enrage": "격노", "aura": "오라", "seal": "봉인", "freeze": "빙결", "elite": "정예",
}


func _enemy_trait_labels(enemy: Enemy) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for t in (enemy.def.get("traits", []) as Array):
		var label: String = str(_ENEMY_TRAIT_KO.get(str(t), str(t)))
		if not seen.has(label):
			seen[label] = true
			out.append(label)
	# Derived flags (defs are inconsistent about listing these in
	# `traits`, so derive them too — duplicates are skipped above).
	if bool(enemy.def.get("flying", false)) and not seen.has("비행"):
		out.append("비행")
	if bool(enemy.def.get("stealth", false)) and not seen.has("은신"):
		out.append("은신")
	if float(enemy.def.get("shield", 0)) > 0.0 and not seen.has("보호막"):
		out.append("보호막")
	if float(enemy.def.get("regenPerSec", 0.0)) > 0.0 and not seen.has("재생"):
		out.append("재생")
	if float(enemy.def.get("healPerSec", 0.0)) > 0.0 and not seen.has("치유"):
		out.append("치유")
	if float(enemy.def.get("dodgeChance", 0.0)) > 0.0 and not seen.has("회피"):
		out.append("회피")
	if float(enemy.def.get("armor", 0)) > 0.0 and not seen.has("장갑"):
		out.append("장갑")
	return out


func _enemy_gold(enemy: Enemy) -> int:
	var arch: String = str(enemy.def.get("archetype", "basic"))
	return int(enemy.def.get("goldReward", int(SkillTreeData.GOLD_PER_KILL.get(arch, SKILL_GOLD_BOSS))))


func _refresh_enemy_info() -> void:
	if _selected_enemy == null or not is_instance_valid(_selected_enemy) or _enemy_name == null or _enemy_stats == null:
		return
	var enemy: Enemy = _selected_enemy
	var def: Dictionary = enemy.def
	var arch: String = str(def.get("archetype", "basic"))
	_enemy_name.text = "%s (%s)" % [str(def.get("name", "?")), str(_ENEMY_ARCH_KO.get(arch, arch))]
	var lines: Array = []
	lines.append("종류: %s · %d스테이지" % [str(_ENEMY_ARCH_KO.get(arch, arch)), int(def.get("stage", 0))])
	# Live HP + shield (refreshed every 0.25s while the panel is open).
	var hp_line: String = "체력: %d / %d" % [maxi(0, int(ceil(enemy.hp))), maxi(1, int(ceil(enemy.max_hp)))]
	if enemy.shield_pool > 0.0:
		hp_line += "  (보호막 %d)" % maxi(0, int(ceil(enemy.shield_pool)))
	lines.append(hp_line)
	# Speed: base from the def, plus the live value when a slow or
	# stun is changing it (speed_now is world units/sec — /TILE for
	# cells/sec, the same unit as moveSpeed).
	var base_spd: float = float(def.get("moveSpeed", 0.0))
	var cur_spd: float = enemy.speed_now() / TILE
	var spd_line: String = "이동속도: %.1f칸/초" % base_spd
	if absf(cur_spd - base_spd) > 0.05:
		spd_line += "  (현재 %.1f%s)" % [cur_spd, ", 기절" if cur_spd <= 0.0 else ", 둔화 중"]
	lines.append(spd_line)
	# Flat reduction (armor vs physical, magicResist vs everything
	# else — see enemy.take_damage) + dodge.
	var def_line: String = ""
	var armor: float = float(def.get("armor", 0))
	var mres: float = float(def.get("magicResist", 0))
	if armor > 0.0:
		def_line += "물리 방어 %d" % int(armor)
	if mres > 0.0:
		def_line += (" · " if def_line != "" else "") + "마법 방어 %d" % int(mres)
	var dodge: float = float(def.get("dodgeChance", 0.0))
	if dodge > 0.0:
		def_line += (" · " if def_line != "" else "") + "회피 %d%%" % int(round(dodge * 100.0))
	if def_line != "":
		lines.append("방어: " + def_line)
	# Fractional resists — only the nonzero ones (max 90% in code).
	var res_parts: Array = []
	for key in ["fireResist", "frostResist", "physicalResist"]:
		var v: float = float(def.get(key, 0.0))
		if v > 0.0:
			var ko: String = {"fireResist": "화염", "frostResist": "빙결", "physicalResist": "물리"}[key]
			res_parts.append("%s %d%%" % [ko, int(round(v * 100.0))])
	if not res_parts.is_empty():
		lines.append("저항: " + " · ".join(res_parts))
	var traits: Array = _enemy_trait_labels(enemy)
	if not traits.is_empty():
		lines.append("특성: " + " · ".join(traits))
	# Rewards: gold only (2026-12-03 currency cleanup + Ch.71:
	# the old "· 마력석 N · 강화석 N" tail is gone; reward/stoneDrop
	# data fields are dead now — nothing reads them — but left in
	# enemies.json; see GDD Ch.71.)
	var reward_line: String = "처치 보상: 골드 %d" % _enemy_gold(enemy)
	lines.append(reward_line)
	if bool(def.get("isBoss", false)):
		lines.append("보스 — 핵에 도달하면 생명 -1, 보스가 도망가면 2성 클리어")
	_enemy_stats.text = "\n".join(lines)
func _refresh_selection() -> void:
	if selected_tower == null or _select_name == null:
		return
	var tdef: Dictionary = selected_tower.def
	_select_name.text = "%s (%s)" % [str(tdef.get("name", "?")), DesignTokens.grade_name(tdef)]
	_select_name.add_theme_color_override("font_color", DesignTokens.grade_color_for(tdef))
	_select_stats.text = _tower_stats_text(tdef)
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
	# Lucky Defense: no fusion anymore. Show the skill-tree upgrade
	# bonus for this tower instead (power / middle, +10%/level).
	var skill_note: String = _skill_bonus_text(tdef)
	if skill_note != "":
		_select_stats.text += "\n" + skill_note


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


## Placement hotkeys (2026-12-02): number keys 1-0 pick build-list
## towers in order (1 = first entry ... 9 = ninth, 0 = tenth); Esc
## cancels placing, then deselects. No pre-existing key bindings
## were found in battle.gd / lobby.gd / game_state.gd or
## project.godot, so nothing collides. Echo (key repeat) is
## ignored; the keys do nothing while the stage is won/lost.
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


## Placement hotkeys (2026-12-02): number keys 1-0 pick build-list
## towers in order (1 = first entry ... 9 = ninth, 0 = tenth); Esc
## cancels placing, then deselects. Build phase only — after the
## start button the keys do nothing. No pre-existing key bindings
## were found in battle.gd / lobby.gd / game_state.gd or
## project.godot, so nothing collides. Echo (key repeat) is
## ignored; the keys do nothing while the stage is won/lost.
func _hotkey_place(idx: int) -> void:
	if _build_closed or phase != "prep":
		return
	if idx < 0 or idx >= _build_list.size():
		return
	var tid: String = str(_build_list[idx].get("tower_id", ""))
	if not placing_def.is_empty() and _build_selected_id == tid:
		_cancel_placing()
		return
	_on_build_card_pressed(tid)
## Esc priority: cancel a placement in progress, then deselect
## whatever is picked. (Lucky Defense: no recipe book anymore.)
func _on_escape_pressed() -> void:
	if not placing_def.is_empty():
		_cancel_placing()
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
		ghost.global_position = cell_to_world(cell) + Vector3(0, pad_top_y(cell), 0)
	else:
		ghost.global_position = Vector3(ground.x, 0.0, ground.z)
	_update_range_aura()


## ---- Tower hover / selection / range aura (2026-12-02) ----
## Field towers only. The click picking below reuses
## the same 1.1-world-unit radius _on_click uses, so hover and click
## always agree about which tower the cursor means.

## The tower whose ground point is within 1.1 of `ground`, or null.
## XZ distance only: on hill pads the tower stands 0.5 above the
## ground plane, and a 3D distance would miss clicks at the pad edge.
func _tower_at_ground(ground: Vector3) -> Tower:
	for key in field.keys():
		var t: Tower = field[key]
		if is_instance_valid(t) and Vector2(t.global_position.x, t.global_position.z).distance_to(Vector2(ground.x, ground.z)) < 1.1:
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


## Range aura: ONE reusable flat square (1 draw call when visible)
## that shows the selected tower's attack range on the ground — or
## the placing ghost's range while a build-list tower is being
## placed. Shape is a tile-aligned SQUARE (2026-12-03, Ch.81): the
## old 2:1 ellipse did not read on screen, so the display is a
## square whose half-side is the range in world units (PlaneMesh
## scaled x=radius, z=radius). Radius is the tower's EFFECTIVE
## range in world units: range cells x TILE (2.0), with the S5
## flat-ground -15% applied through _gimmick_range, so the aura
## always matches what targeting actually uses (identical to the raw
## range on Stage 1, which has no gimmick). Targeting uses the same
## Chebyshev (square) range, so display and judgment match exactly.
func _range_aura_radius(tower: Tower) -> float:
	return _gimmick_range(tower, _field_cell_of(tower)) * TILE


func _range_cells_for_def(tdef: Dictionary, cell: Vector2i) -> float:
	# Ghost range aura while placing: same skill range mult as combat.
	var r: float = float(tdef.get("range", 3.0)) * _skill_range_mult_for_def(tdef)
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


func _range_aura_square_texture() -> Texture2D:
	if _range_aura_square_tex != null:
		return _range_aura_square_tex
	# 128x128 square gradient, white: solid-ish center fading to
	# transparent at the edges (Chebyshev distance, like the disc
	# texture but square), with a slightly brighter rim (d 0.84-0.97)
	# so the square boundary reads in tiles.
	var size: int = 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c: float = float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var d: float = maxf(absf(float(x) + 0.5 - c), absf(float(y) + 0.5 - c)) / c
			var a: float = 0.0
			if d < 1.0:
				a = 0.65 * (1.0 - d * d)
				if d > 0.84 and d < 0.97:
					a = maxf(a, 0.9)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_range_aura_square_tex = ImageTexture.create_from_image(img)
	return _range_aura_square_tex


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
	_range_aura_mat.albedo_texture = _range_aura_square_texture()
	_range_aura.material_override = _range_aura_mat
	_range_aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_range_aura.visible = false
	add_child(_range_aura)


## Reposition / show / hide the aura for the current state. Priority:
## placing ghost > selected tower > hidden. Buff towers below the top
## tier show a SQUARE (3x3 tiles at auraRadius 1, green) instead of
## the gold attack-range square, so the buff coverage reads in tiles.
## Attack range is also a SQUARE (2026-12-03, Ch.81): the old 2:1
## ellipse did not read on screen.
func _update_range_aura() -> void:
	_build_range_aura()
	if _range_aura == null:
		return
	if not placing_def.is_empty() and ghost != null and is_instance_valid(ghost) and ghost.visible:
		if _is_square_aura_def(placing_def):
			_show_square_aura(ghost.global_position, placing_def)
			return
		var cell: Vector2i = world_to_cell(ghost.global_position)
		var r: float = _range_cells_for_def(placing_def, cell) * TILE
		_range_aura.global_position = Vector3(ghost.global_position.x, ghost.global_position.y + 0.05, ghost.global_position.z)
		_range_aura.scale = Vector3(r, 1.0, r)
		_range_aura_mat.albedo_texture = _range_aura_square_texture()
		_range_aura_mat.albedo_color = Color(1.0, 0.85, 0.4, 0.75)
		_range_aura.visible = true
		return
	if selected_tower != null and is_instance_valid(selected_tower):
		if _is_square_aura_def(selected_tower.def):
			_show_square_aura(selected_tower.global_position, selected_tower.def)
			return
		var r2: float = _range_aura_radius(selected_tower)
		_range_aura.global_position = selected_tower.global_position + Vector3(0, 0.05, 0)
		_range_aura.scale = Vector3(r2, 1.0, r2)
		_range_aura_mat.albedo_texture = _range_aura_square_texture()
		_range_aura_mat.albedo_color = Color(1.0, 0.85, 0.4, 0.75)
		_range_aura.visible = true
		return
	_range_aura.visible = false


## Square buff-area display (2026-12-03, Ch.77; radius 3x3 since
## Ch.81): a square on the ground, side = 2 x auraRadius tiles (3x3
## at radius 1), so the buff coverage reads in tiles. Green
## (support) to tell it apart from the gold attack-range square.
func _show_square_aura(pos: Vector3, tdef: Dictionary) -> void:
	# half-width in world units: the 3x3 tile block (Chebyshev radius 1)
	# spans 1.5 tiles from the center — the edge CELLS extend half a
	# tile past their centers, so the square must be 3 tiles wide
	# (6 world units), not 2 (the center-to-center span).
	var half: float = (float(tdef.get("auraRadius", tdef.get("range", 2.0))) + 0.5) * TILE
	_range_aura.global_position = Vector3(pos.x, pos.y + 0.05, pos.z)
	_range_aura.scale = Vector3(half, 1.0, half)
	_range_aura_mat.albedo_texture = _range_aura_square_texture()
	_range_aura_mat.albedo_color = Color(0.373, 0.839, 0.545, 0.75)
	_range_aura.visible = true


func _on_click(screen_pos: Vector2) -> void:
	if phase == "won" or phase == "lost":
		return
	var ground: Vector3 = _ray_to_ground(screen_pos)
	if ground == Vector3.INF:
		return
	# (Lucky Defense: the well / merchant 3D objects are gone —
	# clicks here only ever touch slots and towers now.)
	var cell: Vector2i = world_to_cell(ground)
	# S6 sealed slot: clicking it (while not placing a tower) spends
	# evolution stones to break the rockfall open. Placing on it stays blocked.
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
	# Clicked a mob? Show its info (2026-12-03). Placing wins over
	# mob clicks (handled above), so in the build phase a click
	# always places — mob info is a combat-phase action.
	var clicked_enemy: Enemy = _enemy_at_screen(screen_pos)
	if clicked_enemy != null:
		_select_enemy(clicked_enemy)
		sound.play("click")
		return
	# Clicked empty ground: deselect.
	_deselect()
func _on_start_wave_pressed() -> void:
	if phase != "prep":
		return
	sound.play("click")
	start_wave()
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


## Fast-forwards the battle for testing: places unlocked
## build-list towers and auto-starts waves. Returns a stats
## dictionary. When nothing is unlocked (fresh save — the
## contract default), the six T1 tree towers are granted
## IN-MEMORY ONLY for the test run (never saved): without them
## no wave could ever be played, and the smoke test could not
## exercise combat at all. Real play still starts locked —
## see the FRESH-SAVE GAP note in the Lucky Defense block.
## Best-coverage free slot for a tower of the given range: the
## slot whose range covers the most main-path waypoints NOT already
## covered by a placed tower — so towers SPREAD along the path
## (entrance leg included) instead of clustering on the single
## best slot. A slot wedged between two legs of a serpentine
## covers both. First-free-slot placement clusters every tower
## at the entrance and cannot hold a flood — tests and
## debug_simulate use this.
func _best_coverage_slot(range_tiles: float) -> Vector2i:
	var covered: Dictionary = {}
	for cell in field.keys():
		var t: Tower = field[cell]
		if not is_instance_valid(t):
			continue
		var tw: Vector3 = cell_to_world(cell)
		var tr: float = float(t.def.get("range", 3.0)) * TILE
		for i in range(path_world.size()):
			# Chebyshev (square) coverage, like targeting (Ch.81).
			var dw: Vector3 = tw - (path_world[i] as Vector3)
			if maxf(absf(dw.x), absf(dw.z)) <= tr:
				covered[i] = true
	var best: Vector2i = Vector2i(-1, -1)
	var best_new: int = -1
	var best_total: int = -1
	for y in range(rows):
		for x in range(cols):
			var cell: Vector2i = Vector2i(x, y)
			if not is_slot_cell(cell) or field.has(cell):
				continue
			var w: Vector3 = cell_to_world(cell)
			var n_new: int = 0
			var n_total: int = 0
			for i in range(path_world.size()):
				if w.distance_to(path_world[i] as Vector3) <= range_tiles * TILE:
					n_total += 1
					if not covered.has(i):
						n_new += 1
			if n_new > best_new or (n_new == best_new and n_total > best_total):
				best_new = n_new
				best_total = n_total
				best = cell
	return best


func debug_simulate() -> Dictionary:
	if _build_list.is_empty():
		_debug_grant_tier1()
	# Place one of each unlocked tower (capacity 1 each at Lv 0),
	# up to 3 towers, on best-coverage slots (see
	# _best_coverage_slot — first-free-slot clusters at the
	# entrance and cannot hold a flood).
	var placed_n: int = 0
	for entry in _build_list.duplicate():
		if placed_n >= 3:
			break
		var tid: String = str(entry.get("tower_id", ""))
		if _build_remaining(tid) <= 0:
			continue
		placing_def = entry.get("def", {})
		_build_placing = true
		_build_selected_id = tid
		var cell: Vector2i = _best_coverage_slot(float((entry.get("def", {}) as Dictionary).get("range", 3.0)))
		if cell != Vector2i(-1, -1) and _place_tower_at(cell):
			placed_n += 1
	_cancel_placing()
	return {"bench": 0, "field": field.size(), "wave": wave_index, "phase": phase, "gold": gold, "evolution_stones": evolution_stones}