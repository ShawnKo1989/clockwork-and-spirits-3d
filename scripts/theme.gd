class_name DesignTokens
extends RefCounted
## Design-guide tokens (design-guide.docx v1.0).
## Single source of truth for colors: no HEX literals in game code
## (guide ch. 5: "색은 토큰 이름으로만 쓴다").
## Chapters cited: 3 art direction, 5 color system, 11 tower
## identification, 12 enemy feedback, 14 stage themes.

# ---- background / surfaces (ch. 5) ----
const BG_DEEP := Color(0.055, 0.078, 0.125) # #0E1420
const BG_BASE := Color(0.086, 0.125, 0.184) # #16202F
const BG_FIELD := Color(0.106, 0.165, 0.239) # #1B2A3D
const SURFACE := Color(0.133, 0.200, 0.290) # #22334A
const SURFACE_RAISED := Color(0.169, 0.251, 0.349) # #2B4059
const OUTLINE := Color(0.227, 0.310, 0.420) # #3A4F6B
const OUTLINE_STRONG := Color(0.329, 0.439, 0.561) # #54708F

# ---- brand metal and light (ch. 5) ----
const BRASS := Color(0.788, 0.592, 0.247) # #C9973F
const BRASS_LIGHT := Color(0.910, 0.737, 0.416) # #E8BC6A
const BRASS_DARK := Color(0.541, 0.392, 0.125) # #8A6420
const COPPER := Color(0.722, 0.451, 0.200) # #B87333
const ETHER := Color(0.176, 0.831, 0.784) # #2DD4C8
const ETHER_LIGHT := Color(0.490, 0.910, 0.875) # #7DE8DF

# ---- currencies (ch. 5) ----
const MANA := Color(0.655, 0.545, 0.980) # #A78BFA
const SOUL := Color(0.608, 0.906, 1.000) # #9BE7FF

# ---- text (ch. 5/6) ----
const TEXT_PRIMARY := Color(0.949, 0.937, 0.902) # #F2EFE6
const TEXT_SECONDARY := Color(0.722, 0.761, 0.812) # #B8C2CF
const TEXT_TERTIARY := Color(0.494, 0.549, 0.627) # #7E8CA0
const TEXT_ON_BRASS := Color(0.102, 0.078, 0.020) # #1A1405
const TEXT_DISABLED := Color(0.353, 0.420, 0.502) # #5A6B80

# ---- elements (ch. 5; battlefield + icons only) ----
const ATTR_FIRE := Color(1.000, 0.478, 0.161) # #FF7A29
const ATTR_FROST := Color(0.431, 0.776, 1.000) # #6EC6FF
const ATTR_SPARK := Color(1.000, 0.847, 0.239) # #FFD83D
const ATTR_PHYSICAL := Color(0.788, 0.804, 0.839) # #C9CDD6
const ATTR_SUPPORT := Color(0.373, 0.839, 0.545) # #5FD68B
const ATTR_HIDDEN := Color(1.000, 0.365, 0.478) # #FF5D7A

# ---- tiers: base-ring border color (ch. 5/11) ----
const TIER_1 := Color(0.557, 0.600, 0.643) # #8E99A4 rusted iron
const TIER_2 := Color(0.769, 0.478, 0.239) # #C47A3D copper
const TIER_3 := Color(0.851, 0.643, 0.255) # #D9A441 brass
const TIER_4 := Color(0.941, 0.780, 0.369) # #F0C75E gold
const TIER_5 := Color(0.310, 0.847, 0.784) # #4FD8C8 ether teal
const TIER_6 := Color(0.780, 0.573, 1.000) # #C792FF mythic violet
const TIER_HIDDEN := Color(1.000, 0.365, 0.478) # #FF5D7A forbidden crimson

# ---- rarity grades (2026-11-30, user-approved; original planning doc) ----
# Display grade names replace "N티어" everywhere a tower's grade is
# shown (gallery, bench, recipe book, field name label, info panel).
# Game tiers map: 1 커먼 / 2 노말 / 3 레어 / 4 슈페리어 / 5 유니크 /
# 6 에픽 (game T6 towers were originally 7-tier, so they read 에픽;
# 레전더리 belongs to H-4 only). Hidden by 체급: H-1/H-2 레어,
# H-3 슈페리어, H-4 레전더리, H-5 에픽. The per-tower grade lives
# in data/towers.json ("grade" field); the helpers below only fall
# back to the tier map when the field is missing.
const GRADE_COMMON := Color(0.753, 0.753, 0.753) # #C0C0C0
const GRADE_NORMAL := Color(0.494, 0.851, 0.341) # #7ED957
const GRADE_RARE := Color(0.290, 0.565, 0.886) # #4A90E2
const GRADE_SUPERIOR := Color(0.216, 0.784, 0.839) # #37C8D6
const GRADE_UNIQUE := Color(1.000, 0.843, 0.000) # #FFD700
const GRADE_LEGENDARY := Color(1.000, 0.549, 0.000) # #FF8C00
const GRADE_EPIC := Color(0.655, 0.545, 0.980) # #A78BFA

# ---- meaning colors (ch. 5) ----
const SUCCESS := Color(0.243, 0.812, 0.431) # #3ECF6E
const WARNING := Color(1.000, 0.690, 0.125) # #FFB020
const DANGER := Color(1.000, 0.322, 0.322) # #FF5252
const INFO := Color(0.302, 0.639, 1.000) # #4DA3FF
const DISABLED_BG := Color(0.165, 0.212, 0.282) # #2A3648

# ---- Stage 1 terrain (ch. 14: 푸른 초원, bgField + light green tint,
# dirt path, wood slot borders) ----
# 푸른 초원: blue-green meadow, not plain green — teal-leaning grass
# with deep blue-green patches, lit by warm golden sun (the stage
# concept is "햇살 가득한 시작의 공간": warm light over a blue meadow).
# Soft painterly palette (reference: light warm sunlit grass, never a
# dark dingy green) — the field floor is the brightest layer now.
#
# REFERENCE STYLE (2026-11-26 visual pass, ref:
# user/media_library/image/Gemini_Generated_Image_7988o7988o7988o7.jpg):
# a polished vibrant low-poly 3D TD scene. The style system below is
# the shared vocabulary every stage derives from — same finish
# quality, different palette per stage name (bright -> dark arc):
#   * saturated greens in several shades (vivid mid + teal deep +
#     golden sunlit), never one flat green;
#   * warm orange-brown dirt path with soft rounded edges, a
#     sun-bleached worn center (PATH_WORN);
#   * blue river with white foam/rapids (RIVER_* gradient + FOAM);
#   * dense skirt-ring props — wooden fences, torches with orange
#     flames, red-white mushrooms, pink/white/yellow flowers, spiky
#     grass tufts, round trees, smooth grey rocks;
#   * bright warm sun, soft shadows, sunny sky.
# Props are always merged meshes / MultiMesh (mesh_merge.gd,
# StageScenery._add_mm): density costs instances, never draw calls.
const GRASS := Color(0.125, 0.135, 0.165) # PREVIEW ONLY (2026-12-02, user feedback): dark deep tone, NOT green — was vivid green (0.30, 0.58, 0.26). All stages, shapes untouched.
const GRASS_VIVID := Color(0.140, 0.150, 0.180) # dark slate variation
const GRASS_TEAL_DEEP := Color(0.100, 0.130, 0.160)
const GRASS_SUNLIT := Color(0.200, 0.190, 0.160) # dark warm patches (was golden sunlit)
const TUFT_DARK := Color(0.090, 0.110, 0.100) # dark spiky grass tufts
const CLOVER := Color(0.110, 0.130, 0.150)
const FLOWER_BLUE := Color(0.200, 0.280, 0.450) # muted cornflower (dark tone)
const FLOWER_SKY := Color(0.220, 0.320, 0.450)
const FLOWER_BLUEBELL := Color(0.280, 0.250, 0.450)
const FLOWER_PINK := Color(0.450, 0.280, 0.320)
const FLOWER_YELLOW := Color(0.450, 0.380, 0.180)
const FLOWER_WHITE := Color(0.550, 0.550, 0.550)
const STREAM := Color(0.100, 0.180, 0.300) # dark slate-blue river
const RIVER_DEEP := Color(0.080, 0.140, 0.240) # river color at the banks
const RIVER_MID := Color(0.100, 0.180, 0.300) # river color mid-channel
const RIVER_SPARKLE := Color(0.250, 0.350, 0.450) # dim water glint
const SUN_GLOW := Color(0.450, 0.400, 0.300)
const DEW := Color(0.500, 0.480, 0.400)
const SAND := Color(0.450, 0.400, 0.300) # dark stream banks
const FOAM := Color(0.600, 0.620, 0.650) # grey foam
# ---- Stage 1 surroundings (ch. 14): the field sits in a meadow, not a
# void — deeper grass skirt, hazy far hills, tree line, soft clouds. ----
const GRASS_OUTER := Color(0.085, 0.095, 0.125) # dark outer ground
const HILL := Color(0.110, 0.120, 0.150)
const CLOUD := Color(0.300, 0.320, 0.380) # dark clouds
const FOG_WARM := Color(0.250, 0.240, 0.280) # dark haze
const FOG_SAGE := Color(0.220, 0.250, 0.260)
const DIRT := Color(0.320, 0.220, 0.140) # dark umber dirt path
const PATH_WORN := Color(0.400, 0.300, 0.190) # worn path center, still dark
const PAD_WOOD := Color(0.850, 0.800, 0.620) # PREVIEW ONLY: pale sand pads — light/dark contrast vs the dark ground so build slots read clearly
const TRUNK := Color(0.300, 0.200, 0.120)
const CANOPY := Color(0.100, 0.140, 0.110) # dark round-tree green
const ROCK := Color(0.420, 0.430, 0.480)
const BOULDER := Color(0.550, 0.550, 0.550) # smooth grey boulder
const STONE_DARK := Color(0.290, 0.270, 0.220)
const FENCE_WOOD := Color(0.300, 0.210, 0.120) # dark weathered fence rails
const TORCH_FLAME := Color(1.000, 0.450, 0.100) # torch flame orange
const TORCH_CORE := Color(1.000, 0.850, 0.400) # hot flame center
const MUSHROOM_RED := Color(0.450, 0.180, 0.150)
const MUSHROOM_STEM := Color(0.500, 0.470, 0.400)

# ---- enemies (ch. 12: dark, spiky, no metallic gloss — opposite of
# the allies' brass + glow, so friend and foe read apart at a glance) ----
const ENEMY_BASIC := Color(0.230, 0.340, 0.200)
const ENEMY_FAST := Color(0.480, 0.300, 0.130)
const ENEMY_TANK := Color(0.300, 0.280, 0.260)
const ENEMY_SPECIAL := Color(0.300, 0.220, 0.420)
const ENEMY_BOSS := Color(0.220, 0.330, 0.200)


static func mat(color: Color, metallic: float = 0.35, roughness: float = 0.55, emission: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m


## Vertex-color material (white albedo) for colored MultiMeshes /
## merged scenery meshes — the shared material factory of the
## reference style system (stage_scenery.gd uses this so every
## scenery material comes from one place).
static func vc_mat(metallic: float = 0.0, roughness: float = 0.9) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color.WHITE
	m.metallic = metallic
	m.roughness = roughness
	return m


## Tier border color (ch. 11). Hidden towers (H-*) read crimson.
static func tier_color(tier: int, tower_id: String = "") -> Color:
	if tower_id.begins_with("H-"):
		return TIER_HIDDEN
	match tier:
		1:
			return TIER_1
		2:
			return TIER_2
		3:
			return TIER_3
		4:
			return TIER_4
		5:
			return TIER_5
		_:
			return TIER_6


## Rarity grade font color by grade name (see GRADE_* above).
static func grade_color(grade: String) -> Color:
	match grade:
		"커먼":
			return GRADE_COMMON
		"노말":
			return GRADE_NORMAL
		"레어":
			return GRADE_RARE
		"슈페리어":
			return GRADE_SUPERIOR
		"유니크":
			return GRADE_UNIQUE
		"레전더리":
			return GRADE_LEGENDARY
		"에픽":
			return GRADE_EPIC
		_:
			return TEXT_PRIMARY


## Display grade name for a tower def: the data "grade" field when
## present (canonical), else the tier map with the hidden override.
static func grade_name(tdef: Dictionary) -> String:
	var g: String = str(tdef.get("grade", "")).strip_edges()
	if g != "":
		return g
	var tid: String = str(tdef.get("id", ""))
	match tid:
		"H-1", "H-2":
			return "레어"
		"H-3":
			return "슈페리어"
		"H-4":
			return "레전더리"
		"H-5":
			return "에픽"
	match int(tdef.get("tier", 1)):
		1:
			return "커먼"
		2:
			return "노말"
		3:
			return "레어"
		4:
			return "슈페리어"
		5:
			return "유니크"
		_:
			return "에픽"


## Grade font color for a tower def (grade name -> color).
static func grade_color_for(tdef: Dictionary) -> Color:
	return grade_color(grade_name(tdef))


## Element color from damage type (ch. 5 attribute tokens).
## "none" maps to the physical gray (user rule 2026-12-03: physical or
## no-attribute reads gray, not the mana purple).
static func element_color(damage_type: String) -> Color:
	match damage_type:
		"fire":
			return ATTR_FIRE
		"frost":
			return ATTR_FROST
		"spark":
			return ATTR_SPARK
		"physical":
			return ATTR_PHYSICAL
		"none":
			return ATTR_PHYSICAL
		_:
			return ATTR_PHYSICAL


## Pastel projectile color from damage type (user rule 2026-12-03:
## projectiles use LIGHT pastel tones, never dark/saturated colors).
## fire = light apricot #FFC38F, frost = light sky #BFE3FF,
## spark = pale yellow #FFED9E, physical/none = light gray #D9DBE0.
static func projectile_color(damage_type: String) -> Color:
	match damage_type:
		"fire":
			return Color(1.0, 0.765, 0.561)
		"frost":
			return Color(0.75, 0.89, 1.0)
		"spark":
			return Color(1.0, 0.93, 0.62)
		_:
			return Color(0.85, 0.86, 0.88)


## Body material for a clockwork tower: the tier's material story
## (ch. 2/11 — rusted iron -> copper -> brass -> gold -> ether -> myth).
static func tier_body_material(tier: int, tower_id: String = "") -> StandardMaterial3D:
	if tower_id.begins_with("H-"):
		return mat(TIER_HIDDEN, 0.3, 0.45, 0.6)
	match tier:
		1:
			return mat(Color(0.420, 0.400, 0.380), 0.25, 0.85)
		2:
			return mat(COPPER, 0.75, 0.45)
		3:
			return mat(BRASS, 0.8, 0.35)
		4:
			return mat(TIER_4, 0.85, 0.3)
		5:
			return mat(TIER_5, 0.3, 0.4, 0.5)
		_:
			return mat(TIER_6, 0.3, 0.4, 0.7)


## Flat UI panel stylebox (ch. 7/9: radiusMd 12, outline border).
static func stylebox(bg: Color, border: Color, border_width: int = 1, radius: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb


## Full button styling (ch. 9): normal / hover / pressed / disabled.
## Primary buttons use the brass treatment, secondary the surface one.
static func style_button(b: Button, bg: Color, border: Color, font_color: Color, hover_bg: Color, pressed_bg: Color) -> void:
	b.add_theme_stylebox_override("normal", stylebox(bg, border, 1, 8))
	b.add_theme_stylebox_override("hover", stylebox(hover_bg, border, 1, 8))
	b.add_theme_stylebox_override("pressed", stylebox(pressed_bg, border, 1, 8))
	b.add_theme_stylebox_override("disabled", stylebox(DISABLED_BG, OUTLINE, 1, 8))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", font_color)
	b.add_theme_color_override("font_hover_color", font_color)
	b.add_theme_color_override("font_pressed_color", font_color)
	b.add_theme_color_override("font_disabled_color", TEXT_DISABLED)


static func style_button_primary(b: Button) -> void:
	style_button(b, BRASS, BRASS_DARK, TEXT_ON_BRASS, BRASS_LIGHT, BRASS_DARK)


static func style_button_secondary(b: Button) -> void:
	style_button(b, SURFACE, OUTLINE, TEXT_PRIMARY, SURFACE_RAISED, BG_FIELD)
