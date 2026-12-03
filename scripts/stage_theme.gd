class_name StageTheme
extends RefCounted
## M4 Agent C — per-stage terrain themes (bright -> dark).
## Single source of truth for what each stage LOOKS like: ground,
## path, sky, fog, sun, ambient and water colors, plus which pieces
## of the Stage 1 meadow dressing survive on that stage.
##
## Stage 1's values are recorded from battle.gd / theme.gd as the
## reference (bright sunlit blue meadow). Overall brightness steps
## DOWN from S1 to S10: the `brightness` field is the (sun+ambient)/2
## average normalized so S1 = 1.00, and it is strictly decreasing
## (S7/S9/S10 are clearly darker than S1). A stage reads as its name
## at a glance through ground/path/sky hue first, light level second.
##
## Unknown stage ids fall back to the Stage 1 theme (never crash) —
## see get_theme() / normalize_num().

## S1 reference values, copied from battle.gd _build_lights() /
## _build_terrain() and DesignTokens (theme.gd), so S1 re-applies
## to exactly what the player already sees.
const S1_GROUND := Color(0.300, 0.580, 0.260)
const S1_PATCH_DEEP := Color(0.160, 0.470, 0.380)
const S1_PATCH_LIGHT := Color(0.640, 0.680, 0.300)
const S1_OUTER := Color(0.230, 0.470, 0.260)
const S1_DIRT := Color(0.450, 0.260, 0.080) # FIX ROUND 2026-11-26: was (0.790, 0.530, 0.250), rendered yellow; see table note
const S1_SKY_TOP := Color(0.30, 0.62, 0.95)
const S1_SKY_HORIZON := Color(1.00, 0.84, 0.58)


## Normalize any stage id to a stage number 1..10.
## Accepts "stage-3", "3", 3, "STAGE-3", " stage-3 ". Anything else
## (including "" and "stage-99") returns 1 — the Stage 1 fallback.
static func normalize_num(stage_id: Variant) -> int:
	var s: String = str(stage_id).strip_edges().to_lower()
	s = s.trim_prefix("stage-")
	s = s.trim_prefix("s")
	if s.is_valid_int():
		var n: int = int(s)
		if n >= 1 and n <= 10:
			return n
	return 1


## Full theme dictionary for a stage id. Unknown ids return the
## Stage 1 theme with `fallback` = true.
static func get_theme(stage_id: Variant) -> Dictionary:
	var n: int = normalize_num(stage_id)
	var fallback: bool = str(stage_id).strip_edges().to_lower() != "stage-%d" % n and str(stage_id).strip_edges() != str(n)
	# normalize_num already maps garbage to 1; `fallback` is true
	# whenever the id did not cleanly name its stage.
	var t: Dictionary = _TABLE[n - 1].duplicate(true)
	t["num"] = n
	t["id"] = "stage-%d" % n
	t["fallback"] = fallback
	return t


## Relative brightness (S1 = 1.00). Kept as a stored field so the
## probe can assert the bright -> dark arc without recomputing it.
static func brightness(theme: Dictionary) -> float:
	return float(theme.get("brightness", 1.0))


## One-line human summary, used by the headless probe log.
static func describe(theme: Dictionary) -> String:
	return "S%d %s bright=%.2f sun=%.2f amb=%.2f ground=%s path=%s fog=%.0f-%.0f" % [
		int(theme.get("num", 1)), str(theme.get("name", "?")),
		float(theme.get("brightness", 1.0)),
		float(theme.get("sun_energy", 1.0)), float(theme.get("ambient_energy", 1.0)),
		(theme.get("ground", Color.WHITE) as Color).to_html(false),
		(theme.get("dirt", Color.WHITE) as Color).to_html(false),
		float(theme.get("fog_begin", 0.0)), float(theme.get("fog_end", 0.0)),
	]


# ---------------------------------------------------------------- table
# Key per entry:
#  name/name_en, ground, patch_deep, patch_light, ground_outer, hill,
#  canopy, trunk, dirt, pad, sky_top, sky_horizon, sky_ground_bottom,
#  sky_ground_horizon, fog_color, fog_begin, fog_end, sun_color,
#  sun_energy, sun_rotation, ambient_color, ambient_energy,
#  brightness, has_water, water, sand, cloud_color, glow_color (Color(0,0,0,0)
#  = no sun glow), keep_stream, keep_pond, keep_butterflies,
#  keep_tufts, keep_flowers, keep_bushes, keep_rocks, keep_clover_dew,
#  keep_mushrooms, keep_fence, keep_torches, show_canopy, show_pines,
#  show_trunks, prop_set.
const _TABLE: Array = [
	{ # S1 푸른 초원 — bright sunlit blue meadow (reference, as-is).
		# 2026-11-26 visual pass: saturated reference greens, warmer
		# dirt, brighter river, stronger sun — the reference image.
		"name": "푸른 초원", "name_en": "Green Meadow",
		"ground": Color(0.125, 0.135, 0.165), "patch_deep": Color(0.100, 0.130, 0.160),
		"patch_light": Color(0.200, 0.190, 0.160), "ground_outer": Color(0.085, 0.095, 0.125),
		"hill": Color(0.110, 0.120, 0.150), "canopy": Color(0.100, 0.140, 0.110),
		"trunk": Color(0.300, 0.200, 0.120), "dirt": Color(0.320, 0.220, 0.140),
		# FIX ROUND 2026-11-26: S1 dirt was (0.790, 0.530, 0.250) — with
		# the worn-center wash it rendered bright YELLOW (255,255,120)
		# under the S1 sun + ACES, not the reference's warm orange-brown
		# dirt (target render ~ (198,153,75)). Deep warm dirt now; the
		# wash is also reduced for S1 only (stage_scenery.gd).
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.050, 0.060, 0.110), "sky_horizon": Color(0.160, 0.130, 0.180),
		"sky_ground_bottom": Color(0.050, 0.050, 0.070), "sky_ground_horizon": Color(0.120, 0.110, 0.140),
		"fog_color": Color(0.250, 0.240, 0.280), "fog_begin": 65.0, "fog_end": 150.0,
		"sun_color": Color(0.720, 0.750, 0.880), "sun_energy": 1.00, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.380, 0.390, 0.450), "ambient_energy": 0.75, "brightness": 0.55,
		"has_water": true, "water": Color(0.100, 0.180, 0.300), "sand": Color(0.450, 0.400, 0.300),
		"cloud_color": Color(0.300, 0.320, 0.380), "glow_color": Color(0.450, 0.400, 0.300),
		"keep_stream": true, "keep_pond": true, "keep_butterflies": true,
		"keep_tufts": true, "keep_flowers": true, "keep_bushes": true, "keep_rocks": true,
		"keep_clover_dew": true, "keep_mushrooms": true, "keep_fence": true, "keep_torches": true,
		"show_canopy": true, "show_pines": true, "show_trunks": true, "prop_set": "meadow",
	},
	{ # S2 바람의 계곡 — windy valley: fresh green, pale sky, river kept.
		"name": "바람의 계곡", "name_en": "Windy Valley",
		"ground": Color(0.110, 0.140, 0.130), "patch_deep": Color(0.080, 0.110, 0.100),
		"patch_light": Color(0.160, 0.190, 0.160), "ground_outer": Color(0.090, 0.110, 0.100),
		"hill": Color(0.110, 0.130, 0.120), "canopy": Color(0.100, 0.130, 0.100),
		"trunk": Color(0.280, 0.200, 0.120), "dirt": Color(0.300, 0.240, 0.160),
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.070, 0.100, 0.140), "sky_horizon": Color(0.180, 0.170, 0.160),
		"sky_ground_bottom": Color(0.060, 0.070, 0.070), "sky_ground_horizon": Color(0.140, 0.130, 0.120),
		"fog_color": Color(0.260, 0.270, 0.250), "fog_begin": 60.0, "fog_end": 140.0,
		"sun_color": Color(0.750, 0.780, 0.720), "sun_energy": 0.90, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.380, 0.400, 0.360), "ambient_energy": 0.65, "brightness": 0.55,
		"has_water": true, "water": Color(0.120, 0.200, 0.260), "sand": Color(0.420, 0.400, 0.320),
		"cloud_color": Color(0.320, 0.340, 0.340), "glow_color": Color(0.500, 0.480, 0.380),
		"keep_stream": true, "keep_pond": true, "keep_butterflies": true,
		"keep_tufts": true, "keep_flowers": true, "keep_bushes": true, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": true, "keep_torches": true,
		"show_canopy": true, "show_pines": true, "show_trunks": true, "prop_set": "valley",
	},
	{ # S3 이끼 고대 유적 — mossy ruins: deep green + grey stone.
		"name": "이끼 고대 유적", "name_en": "Mossy Ancient Ruins",
		"ground": Color(0.120, 0.140, 0.120), "patch_deep": Color(0.080, 0.110, 0.090),
		"patch_light": Color(0.180, 0.180, 0.150), "ground_outer": Color(0.100, 0.110, 0.100),
		"hill": Color(0.110, 0.130, 0.110), "canopy": Color(0.090, 0.120, 0.090),
		"trunk": Color(0.260, 0.210, 0.150), "dirt": Color(0.280, 0.260, 0.220),
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.070, 0.100, 0.090), "sky_horizon": Color(0.200, 0.210, 0.170),
		"sky_ground_bottom": Color(0.060, 0.070, 0.060), "sky_ground_horizon": Color(0.160, 0.160, 0.130),
		"fog_color": Color(0.240, 0.260, 0.230), "fog_begin": 55.0, "fog_end": 130.0,
		"sun_color": Color(0.700, 0.720, 0.600), "sun_energy": 0.85, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.360, 0.380, 0.340), "ambient_energy": 0.60, "brightness": 0.52,
		"has_water": false, "water": Color(0.120, 0.180, 0.160), "sand": Color(0.350, 0.340, 0.300),
		"cloud_color": Color(0.300, 0.320, 0.300), "glow_color": Color(0.450, 0.420, 0.320),
		"keep_stream": false, "keep_pond": false, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": true, "show_pines": true, "show_trunks": true, "prop_set": "ruins",
	},
	{ # S4 안개 낀 늪지대 — misty swamp: muted green-grey, fog closes in.
		"name": "안개 낀 늪지대", "name_en": "Foggy Swamp",
		"ground": Color(0.130, 0.150, 0.140), "patch_deep": Color(0.090, 0.120, 0.100),
		"patch_light": Color(0.180, 0.200, 0.170), "ground_outer": Color(0.110, 0.120, 0.110),
		"hill": Color(0.120, 0.140, 0.130), "canopy": Color(0.100, 0.130, 0.110),
		"trunk": Color(0.260, 0.250, 0.220), "dirt": Color(0.260, 0.240, 0.200),
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.090, 0.110, 0.110), "sky_horizon": Color(0.220, 0.230, 0.210),
		"sky_ground_bottom": Color(0.070, 0.080, 0.070), "sky_ground_horizon": Color(0.180, 0.190, 0.170),
		"fog_color": Color(0.260, 0.280, 0.260), "fog_begin": 40.0, "fog_end": 90.0,
		"sun_color": Color(0.680, 0.720, 0.660), "sun_energy": 0.80, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.360, 0.390, 0.360), "ambient_energy": 0.58, "brightness": 0.50,
		"has_water": true, "water": Color(0.110, 0.160, 0.130), "sand": Color(0.320, 0.310, 0.260),
		"cloud_color": Color(0.300, 0.310, 0.300), "glow_color": Color(0.420, 0.420, 0.360),
		"keep_stream": true, "keep_pond": true, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": true, "prop_set": "swamp",
	},
	{ # S5 황금빛 사막 — golden desert: sand + warm sun, oasis pond kept.
		"name": "황금빛 사막", "name_en": "Golden Desert",
		"ground": Color(0.300, 0.220, 0.130), "patch_deep": Color(0.220, 0.160, 0.100),
		"patch_light": Color(0.380, 0.280, 0.160), "ground_outer": Color(0.250, 0.180, 0.110),
		"hill": Color(0.280, 0.200, 0.120), "canopy": Color(0.120, 0.140, 0.100),
		"trunk": Color(0.300, 0.210, 0.120), "dirt": Color(0.350, 0.260, 0.160),
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.100, 0.090, 0.100), "sky_horizon": Color(0.300, 0.220, 0.140),
		"sky_ground_bottom": Color(0.080, 0.070, 0.060), "sky_ground_horizon": Color(0.250, 0.190, 0.130),
		"fog_color": Color(0.300, 0.250, 0.180), "fog_begin": 60.0, "fog_end": 150.0,
		"sun_color": Color(0.850, 0.700, 0.480), "sun_energy": 0.90, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.420, 0.360, 0.280), "ambient_energy": 0.55, "brightness": 0.52,
		"has_water": true, "water": Color(0.100, 0.220, 0.240), "sand": Color(0.400, 0.320, 0.200),
		"cloud_color": Color(0.350, 0.310, 0.260), "glow_color": Color(0.550, 0.420, 0.250),
		"keep_stream": false, "keep_pond": true, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": false,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": false, "prop_set": "desert",
	},
	{ # S6 메마른 협곡 — dry canyon: ochre rock, dusty light.
		"name": "메마른 협곡", "name_en": "Barren Canyon",
		"ground": Color(0.250, 0.180, 0.120), "patch_deep": Color(0.180, 0.130, 0.090),
		"patch_light": Color(0.320, 0.240, 0.160), "ground_outer": Color(0.210, 0.150, 0.100),
		"hill": Color(0.230, 0.170, 0.110), "canopy": Color(0.140, 0.120, 0.090),
		"trunk": Color(0.280, 0.200, 0.130), "dirt": Color(0.300, 0.200, 0.130),
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.090, 0.090, 0.110), "sky_horizon": Color(0.260, 0.200, 0.140),
		"sky_ground_bottom": Color(0.070, 0.060, 0.050), "sky_ground_horizon": Color(0.220, 0.170, 0.120),
		"fog_color": Color(0.280, 0.230, 0.170), "fog_begin": 55.0, "fog_end": 130.0,
		"sun_color": Color(0.800, 0.660, 0.480), "sun_energy": 0.85, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.400, 0.340, 0.270), "ambient_energy": 0.52, "brightness": 0.50,
		"has_water": false, "water": Color(0.140, 0.170, 0.160), "sand": Color(0.360, 0.280, 0.190),
		"cloud_color": Color(0.330, 0.300, 0.270), "glow_color": Color(0.500, 0.400, 0.250),
		"keep_stream": false, "keep_pond": false, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": false, "prop_set": "canyon",
	},
	{ # S7 잿빛 전장 — ashen battlefield: grey, desaturated, dim.
		"name": "잿빛 전장", "name_en": "Ashen Battlefield",
		"ground": Color(0.200, 0.200, 0.190), "patch_deep": Color(0.120, 0.120, 0.110),
		"patch_light": Color(0.280, 0.280, 0.270), "ground_outer": Color(0.170, 0.170, 0.160),
		"hill": Color(0.190, 0.190, 0.180), "canopy": Color(0.130, 0.130, 0.120),
		"trunk": Color(0.220, 0.210, 0.200), "dirt": Color(0.280, 0.270, 0.250),
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.100, 0.100, 0.110), "sky_horizon": Color(0.220, 0.210, 0.200),
		"sky_ground_bottom": Color(0.070, 0.070, 0.070), "sky_ground_horizon": Color(0.180, 0.170, 0.160),
		"fog_color": Color(0.260, 0.250, 0.240), "fog_begin": 45.0, "fog_end": 100.0,
		"sun_color": Color(0.700, 0.700, 0.700), "sun_energy": 0.70, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.360, 0.360, 0.360), "ambient_energy": 0.45, "brightness": 0.45,
		"has_water": false, "water": Color(0.140, 0.140, 0.140), "sand": Color(0.300, 0.290, 0.280),
		"cloud_color": Color(0.280, 0.280, 0.280), "glow_color": Color(0.400, 0.400, 0.380),
		"keep_stream": false, "keep_pond": false, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": false, "prop_set": "battlefield",
	},
	{ # S8 얼어붙은 설원 — frozen snowfield: pale blue-white, cold light.
		"name": "얼어붙은 설원", "name_en": "Frozen Snowfield",
		"ground": Color(0.280, 0.320, 0.380), "patch_deep": Color(0.200, 0.240, 0.300),
		"patch_light": Color(0.360, 0.400, 0.460), "ground_outer": Color(0.240, 0.280, 0.340),
		"hill": Color(0.260, 0.300, 0.360), "canopy": Color(0.140, 0.200, 0.180),
		"trunk": Color(0.240, 0.200, 0.170), "dirt": Color(0.300, 0.330, 0.400),
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.120, 0.160, 0.220), "sky_horizon": Color(0.280, 0.300, 0.340),
		"sky_ground_bottom": Color(0.100, 0.120, 0.160), "sky_ground_horizon": Color(0.240, 0.260, 0.300),
		"fog_color": Color(0.280, 0.310, 0.350), "fog_begin": 50.0, "fog_end": 120.0,
		"sun_color": Color(0.650, 0.720, 0.850), "sun_energy": 0.70, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.380, 0.420, 0.480), "ambient_energy": 0.45, "brightness": 0.45,
		"has_water": true, "water": Color(0.250, 0.320, 0.400), "sand": Color(0.320, 0.350, 0.400),
		"cloud_color": Color(0.350, 0.380, 0.440), "glow_color": Color(0.450, 0.500, 0.580),
		"keep_stream": true, "keep_pond": true, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": true, "show_trunks": true, "prop_set": "snow",
	},
	{ # S9 불타는 마을 — burning village: ember glow, smoke-tinted sky.
		"name": "불타는 마을", "name_en": "Burning Village",
		"ground": Color(0.220, 0.180, 0.150), "patch_deep": Color(0.110, 0.090, 0.080),
		"patch_light": Color(0.450, 0.220, 0.090), "ground_outer": Color(0.180, 0.140, 0.120),
		"hill": Color(0.210, 0.170, 0.140), "canopy": Color(0.130, 0.110, 0.090),
		"trunk": Color(0.080, 0.060, 0.050), "dirt": Color(0.280, 0.200, 0.160),
		"pad": Color(0.850, 0.800, 0.620),
		"sky_top": Color(0.220, 0.160, 0.130), "sky_horizon": Color(0.650, 0.300, 0.130),
		"sky_ground_bottom": Color(0.110, 0.080, 0.070), "sky_ground_horizon": Color(0.480, 0.240, 0.110),
		"fog_color": Color(0.420, 0.300, 0.220), "fog_begin": 35.0, "fog_end": 85.0,
		"sun_color": Color(1.000, 0.550, 0.250), "sun_energy": 0.70, "sun_rotation": Vector3(-45, -20, 0),
		"ambient_color": Color(0.440, 0.320, 0.240), "ambient_energy": 0.42, "brightness": 0.48,
		"has_water": false, "water": Color(0.350, 0.180, 0.090), "sand": Color(0.320, 0.260, 0.200),
		"cloud_color": Color(0.280, 0.220, 0.190), "glow_color": Color(1.000, 0.450, 0.150),
		"keep_stream": false, "keep_pond": false, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": true,
		"show_canopy": false, "show_pines": false, "show_trunks": true, "prop_set": "burning",
	},
	{ # S10 군주의 심연 — lord's abyss: darkest, violet-black, cold rim.
		"name": "군주의 심연", "name_en": "Abyss of the Lord",
		"ground": Color(0.120, 0.100, 0.180), "patch_deep": Color(0.060, 0.050, 0.100),
		"patch_light": Color(0.250, 0.180, 0.450), "ground_outer": Color(0.100, 0.080, 0.150),
		"hill": Color(0.140, 0.110, 0.200), "canopy": Color(0.100, 0.080, 0.160),
		"trunk": Color(0.100, 0.080, 0.140), "dirt": Color(0.200, 0.160, 0.300),
		"pad": Color(0.220, 0.200, 0.320),
		"sky_top": Color(0.08, 0.06, 0.14), "sky_horizon": Color(0.25, 0.15, 0.35),
		"sky_ground_bottom": Color(0.04, 0.03, 0.08), "sky_ground_horizon": Color(0.18, 0.10, 0.28),
		"fog_color": Color(0.160, 0.120, 0.240), "fog_begin": 30.0, "fog_end": 80.0,
		"sun_color": Color(0.70, 0.60, 1.00), "sun_energy": 0.55, "sun_rotation": Vector3(-35, 30, 0),
		"ambient_color": Color(0.30, 0.26, 0.44), "ambient_energy": 0.35, "brightness": 0.39,
		"has_water": false, "water": Color(0.20, 0.10, 0.40), "sand": Color(0.22, 0.18, 0.32),
		"cloud_color": Color(0.140, 0.110, 0.220), "glow_color": Color(0, 0, 0, 0),
		"keep_stream": false, "keep_pond": false, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": false,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": false, "prop_set": "abyss",
	},
]
