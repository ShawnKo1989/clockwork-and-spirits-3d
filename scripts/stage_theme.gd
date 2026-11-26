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
		"ground": Color(0.300, 0.580, 0.260), "patch_deep": Color(0.160, 0.470, 0.380),
		"patch_light": Color(0.640, 0.680, 0.300), "ground_outer": Color(0.230, 0.470, 0.260),
		"hill": Color(0.300, 0.540, 0.340), "canopy": Color(0.150, 0.420, 0.170),
		"trunk": Color(0.420, 0.290, 0.160), "dirt": Color(0.450, 0.260, 0.080),
		# FIX ROUND 2026-11-26: S1 dirt was (0.790, 0.530, 0.250) — with
		# the worn-center wash it rendered bright YELLOW (255,255,120)
		# under the S1 sun + ACES, not the reference's warm orange-brown
		# dirt (target render ~ (198,153,75)). Deep warm dirt now; the
		# wash is also reduced for S1 only (stage_scenery.gd).
		"pad": Color(0.550, 0.440, 0.280),
		"sky_top": Color(0.30, 0.62, 0.95), "sky_horizon": Color(1.00, 0.84, 0.58),
		"sky_ground_bottom": Color(0.20, 0.32, 0.22), "sky_ground_horizon": Color(0.85, 0.78, 0.55),
		"fog_color": Color(0.780, 0.760, 0.620), "fog_begin": 65.0, "fog_end": 150.0,
		"sun_color": Color(1.0, 0.93, 0.80), "sun_energy": 1.45, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.62, 0.58, 0.48), "ambient_energy": 1.00, "brightness": 1.00,
		"has_water": true, "water": Color(0.26, 0.62, 0.93), "sand": Color(0.86, 0.77, 0.56),
		"cloud_color": Color(0.920, 0.950, 0.970), "glow_color": Color(1.000, 0.850, 0.550),
		"keep_stream": true, "keep_pond": true, "keep_butterflies": true,
		"keep_tufts": true, "keep_flowers": true, "keep_bushes": true, "keep_rocks": true,
		"keep_clover_dew": true, "keep_mushrooms": true, "keep_fence": true, "keep_torches": true,
		"show_canopy": true, "show_pines": true, "show_trunks": true, "prop_set": "meadow",
	},
	{ # S2 바람의 계곡 — windy valley: fresh green, pale sky, river kept.
		"name": "바람의 계곡", "name_en": "Windy Valley",
		"ground": Color(0.360, 0.600, 0.290), "patch_deep": Color(0.200, 0.500, 0.300),
		"patch_light": Color(0.620, 0.680, 0.380), "ground_outer": Color(0.280, 0.480, 0.280),
		"hill": Color(0.360, 0.540, 0.340), "canopy": Color(0.200, 0.420, 0.200),
		"trunk": Color(0.450, 0.320, 0.180), "dirt": Color(0.680, 0.520, 0.320),
		"pad": Color(0.580, 0.470, 0.300),
		"sky_top": Color(0.45, 0.68, 0.90), "sky_horizon": Color(0.95, 0.90, 0.75),
		"sky_ground_bottom": Color(0.24, 0.34, 0.24), "sky_ground_horizon": Color(0.88, 0.82, 0.62),
		"fog_color": Color(0.800, 0.820, 0.740), "fog_begin": 60.0, "fog_end": 140.0,
		"sun_color": Color(1.0, 0.95, 0.85), "sun_energy": 1.28, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.60, 0.58, 0.50), "ambient_energy": 0.88, "brightness": 0.94,
		"has_water": true, "water": Color(0.32, 0.66, 0.88), "sand": Color(0.84, 0.78, 0.58),
		"cloud_color": Color(0.940, 0.960, 0.980), "glow_color": Color(1.000, 0.900, 0.650),
		"keep_stream": true, "keep_pond": true, "keep_butterflies": true,
		"keep_tufts": true, "keep_flowers": true, "keep_bushes": true, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": true, "keep_torches": true,
		"show_canopy": true, "show_pines": true, "show_trunks": true, "prop_set": "valley",
	},
	{ # S3 이끼 고대 유적 — mossy ruins: deep green + grey stone.
		"name": "이끼 고대 유적", "name_en": "Mossy Ancient Ruins",
		"ground": Color(0.220, 0.420, 0.220), "patch_deep": Color(0.140, 0.340, 0.180),
		"patch_light": Color(0.480, 0.480, 0.380), "ground_outer": Color(0.180, 0.360, 0.200),
		"hill": Color(0.260, 0.420, 0.280), "canopy": Color(0.140, 0.320, 0.160),
		"trunk": Color(0.380, 0.300, 0.200), "dirt": Color(0.500, 0.460, 0.380),
		"pad": Color(0.480, 0.450, 0.380),
		"sky_top": Color(0.25, 0.40, 0.35), "sky_horizon": Color(0.70, 0.72, 0.55),
		"sky_ground_bottom": Color(0.16, 0.22, 0.16), "sky_ground_horizon": Color(0.62, 0.60, 0.42),
		"fog_color": Color(0.620, 0.680, 0.580), "fog_begin": 55.0, "fog_end": 130.0,
		"sun_color": Color(0.95, 0.90, 0.70), "sun_energy": 1.12, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.52, 0.54, 0.44), "ambient_energy": 0.78, "brightness": 0.83,
		"has_water": false, "water": Color(0.30, 0.50, 0.45), "sand": Color(0.62, 0.60, 0.50),
		"cloud_color": Color(0.820, 0.850, 0.800), "glow_color": Color(0.950, 0.880, 0.600),
		"keep_stream": false, "keep_pond": false, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": true, "show_pines": true, "show_trunks": true, "prop_set": "ruins",
	},
	{ # S4 안개 낀 늪지대 — misty swamp: muted green-grey, fog closes in.
		"name": "안개 낀 늪지대", "name_en": "Foggy Swamp",
		"ground": Color(0.300, 0.420, 0.300), "patch_deep": Color(0.180, 0.300, 0.220),
		"patch_light": Color(0.420, 0.480, 0.360), "ground_outer": Color(0.240, 0.360, 0.260),
		"hill": Color(0.300, 0.400, 0.320), "canopy": Color(0.160, 0.280, 0.180),
		"trunk": Color(0.380, 0.360, 0.300), "dirt": Color(0.350, 0.320, 0.250),
		"pad": Color(0.420, 0.380, 0.300),
		"sky_top": Color(0.45, 0.52, 0.50), "sky_horizon": Color(0.75, 0.78, 0.70),
		"sky_ground_bottom": Color(0.20, 0.24, 0.20), "sky_ground_horizon": Color(0.68, 0.70, 0.62),
		"fog_color": Color(0.660, 0.700, 0.640), "fog_begin": 40.0, "fog_end": 90.0,
		"sun_color": Color(0.90, 0.92, 0.80), "sun_energy": 1.00, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.52, 0.56, 0.48), "ambient_energy": 0.70, "brightness": 0.74,
		"has_water": true, "water": Color(0.28, 0.42, 0.30), "sand": Color(0.45, 0.44, 0.34),
		"cloud_color": Color(0.780, 0.800, 0.760), "glow_color": Color(0.900, 0.880, 0.700),
		"keep_stream": true, "keep_pond": true, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": true, "prop_set": "swamp",
	},
	{ # S5 황금빛 사막 — golden desert: sand + warm sun, oasis pond kept.
		"name": "황금빛 사막", "name_en": "Golden Desert",
		"ground": Color(0.850, 0.700, 0.420), "patch_deep": Color(0.720, 0.560, 0.300),
		"patch_light": Color(0.950, 0.830, 0.580), "ground_outer": Color(0.780, 0.620, 0.360),
		"hill": Color(0.800, 0.640, 0.380), "canopy": Color(0.200, 0.420, 0.180),
		"trunk": Color(0.480, 0.340, 0.180), "dirt": Color(0.900, 0.780, 0.500),
		"pad": Color(0.760, 0.620, 0.380),
		"sky_top": Color(0.55, 0.68, 0.85), "sky_horizon": Color(1.00, 0.85, 0.55),
		"sky_ground_bottom": Color(0.45, 0.36, 0.22), "sky_ground_horizon": Color(0.95, 0.80, 0.52),
		"fog_color": Color(0.880, 0.780, 0.560), "fog_begin": 60.0, "fog_end": 150.0,
		"sun_color": Color(1.0, 0.85, 0.55), "sun_energy": 1.02, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.58, 0.50, 0.36), "ambient_energy": 0.66, "brightness": 0.73,
		"has_water": true, "water": Color(0.20, 0.68, 0.72), "sand": Color(0.95, 0.83, 0.58),
		"cloud_color": Color(0.960, 0.920, 0.820), "glow_color": Color(1.000, 0.800, 0.450),
		"keep_stream": false, "keep_pond": true, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": false,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": false, "prop_set": "desert",
	},
	{ # S6 메마른 협곡 — dry canyon: ochre rock, dusty light.
		"name": "메마른 협곡", "name_en": "Barren Canyon",
		"ground": Color(0.620, 0.450, 0.280), "patch_deep": Color(0.480, 0.320, 0.200),
		"patch_light": Color(0.760, 0.580, 0.360), "ground_outer": Color(0.540, 0.380, 0.240),
		"hill": Color(0.580, 0.420, 0.260), "canopy": Color(0.300, 0.260, 0.160),
		"trunk": Color(0.420, 0.300, 0.180), "dirt": Color(0.600, 0.380, 0.250),
		"pad": Color(0.560, 0.400, 0.260),
		"sky_top": Color(0.50, 0.55, 0.65), "sky_horizon": Color(0.95, 0.75, 0.50),
		"sky_ground_bottom": Color(0.34, 0.26, 0.18), "sky_ground_horizon": Color(0.85, 0.68, 0.42),
		"fog_color": Color(0.780, 0.660, 0.480), "fog_begin": 55.0, "fog_end": 130.0,
		"sun_color": Color(1.0, 0.80, 0.55), "sun_energy": 0.95, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.54, 0.46, 0.34), "ambient_energy": 0.60, "brightness": 0.67,
		"has_water": false, "water": Color(0.40, 0.50, 0.45), "sand": Color(0.72, 0.56, 0.36),
		"cloud_color": Color(0.900, 0.850, 0.760), "glow_color": Color(1.000, 0.780, 0.450),
		"keep_stream": false, "keep_pond": false, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": false, "prop_set": "canyon",
	},
	{ # S7 잿빛 전장 — ashen battlefield: grey, desaturated, dim.
		"name": "잿빛 전장", "name_en": "Ashen Battlefield",
		"ground": Color(0.380, 0.380, 0.360), "patch_deep": Color(0.220, 0.210, 0.200),
		"patch_light": Color(0.500, 0.500, 0.480), "ground_outer": Color(0.320, 0.320, 0.300),
		"hill": Color(0.360, 0.360, 0.340), "canopy": Color(0.200, 0.200, 0.190),
		"trunk": Color(0.300, 0.280, 0.260), "dirt": Color(0.450, 0.430, 0.400),
		"pad": Color(0.400, 0.390, 0.370),
		"sky_top": Color(0.35, 0.36, 0.38), "sky_horizon": Color(0.60, 0.58, 0.55),
		"sky_ground_bottom": Color(0.16, 0.16, 0.16), "sky_ground_horizon": Color(0.50, 0.48, 0.46),
		"fog_color": Color(0.580, 0.570, 0.550), "fog_begin": 45.0, "fog_end": 100.0,
		"sun_color": Color(0.85, 0.85, 0.85), "sun_energy": 0.80, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.46, 0.46, 0.46), "ambient_energy": 0.50, "brightness": 0.57,
		"has_water": false, "water": Color(0.30, 0.30, 0.30), "sand": Color(0.55, 0.53, 0.50),
		"cloud_color": Color(0.620, 0.620, 0.620), "glow_color": Color(0.700, 0.700, 0.680),
		"keep_stream": false, "keep_pond": false, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": false, "show_trunks": false, "prop_set": "battlefield",
	},
	{ # S8 얼어붙은 설원 — frozen snowfield: pale blue-white, cold light.
		"name": "얼어붙은 설원", "name_en": "Frozen Snowfield",
		"ground": Color(0.880, 0.900, 0.950), "patch_deep": Color(0.700, 0.800, 0.920),
		"patch_light": Color(0.960, 0.970, 1.000), "ground_outer": Color(0.820, 0.860, 0.920),
		"hill": Color(0.840, 0.880, 0.940), "canopy": Color(0.300, 0.450, 0.400),
		"trunk": Color(0.360, 0.300, 0.240), "dirt": Color(0.800, 0.850, 0.920),
		"pad": Color(0.700, 0.720, 0.780),
		"sky_top": Color(0.60, 0.72, 0.88), "sky_horizon": Color(0.90, 0.92, 0.95),
		"sky_ground_bottom": Color(0.55, 0.62, 0.72), "sky_ground_horizon": Color(0.88, 0.90, 0.94),
		"fog_color": Color(0.820, 0.860, 0.920), "fog_begin": 50.0, "fog_end": 120.0,
		"sun_color": Color(0.85, 0.90, 1.00), "sun_energy": 0.78, "sun_rotation": Vector3(-55, -35, 0),
		"ambient_color": Color(0.55, 0.60, 0.68), "ambient_energy": 0.48, "brightness": 0.55,
		"has_water": true, "water": Color(0.72, 0.84, 0.94), "sand": Color(0.88, 0.92, 0.97),
		"cloud_color": Color(0.940, 0.960, 1.000), "glow_color": Color(0.900, 0.940, 1.000),
		"keep_stream": true, "keep_pond": true, "keep_butterflies": false,
		"keep_tufts": false, "keep_flowers": false, "keep_bushes": false, "keep_rocks": true,
		"keep_clover_dew": false, "keep_mushrooms": false, "keep_fence": false, "keep_torches": false,
		"show_canopy": false, "show_pines": true, "show_trunks": true, "prop_set": "snow",
	},
	{ # S9 불타는 마을 — burning village: ember glow, smoke-tinted sky.
		"name": "불타는 마을", "name_en": "Burning Village",
		"ground": Color(0.250, 0.200, 0.170), "patch_deep": Color(0.120, 0.100, 0.090),
		"patch_light": Color(0.600, 0.280, 0.100), "ground_outer": Color(0.200, 0.160, 0.130),
		"hill": Color(0.240, 0.190, 0.160), "canopy": Color(0.150, 0.120, 0.100),
		"trunk": Color(0.080, 0.060, 0.050), "dirt": Color(0.300, 0.220, 0.180),
		"pad": Color(0.320, 0.240, 0.180),
		"sky_top": Color(0.25, 0.18, 0.15), "sky_horizon": Color(0.75, 0.35, 0.15),
		"sky_ground_bottom": Color(0.12, 0.09, 0.08), "sky_ground_horizon": Color(0.55, 0.28, 0.12),
		"fog_color": Color(0.480, 0.340, 0.240), "fog_begin": 35.0, "fog_end": 85.0,
		"sun_color": Color(1.0, 0.55, 0.25), "sun_energy": 0.70, "sun_rotation": Vector3(-45, -20, 0),
		"ambient_color": Color(0.48, 0.34, 0.26), "ambient_energy": 0.42, "brightness": 0.49,
		"has_water": false, "water": Color(0.40, 0.20, 0.10), "sand": Color(0.35, 0.28, 0.22),
		"cloud_color": Color(0.300, 0.240, 0.210), "glow_color": Color(1.000, 0.450, 0.150),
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
