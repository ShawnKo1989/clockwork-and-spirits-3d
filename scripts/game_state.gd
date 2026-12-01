extends Node
## M3 meta save (autoload, available everywhere as `GameState`):
## NOTE: no `class_name` here on purpose — the script IS the autoload
## registered as GameState in project.godot, and a class_name with the
## same name would hide/collide with the autoload singleton.
## Stage unlocks, campaign checkpoint (carryover to the next stage),
## discovered recipes.
## Persisted as JSON in user://save.json. A corrupt or missing file
## falls back to defaults and never crashes.

const SAVE_PATH := "user://save.json"

var save_version: int = 1
var cleared_stages: Array = [] # stage ids like "stage-1"
var checkpoint: Dictionary = {} # empty = none; see set_checkpoint() for shape
var discovered_recipes: Dictionary = {} # resultId -> true
var obtained_towers: Dictionary = {} # towerId -> true (summoned or fused at least once)
## Tier upgrades (Dark Merchant, 2026-11-26): per-tier GLOBAL bonus
## levels bought in the merchant's 업그레이드 section — tiers 1-6 x
## two tracks ("attack" +5% damage/level, "speed" +5% attack speed/
## level, applied to ALL towers of that tier). Campaign-wide: they
## persist across stages via the checkpoint and through save/load; a
## new game (non-carryover stage launch) resets them to 0. Battle
## keeps the live copy and syncs it here on every purchase.
var tier_upgrades: Dictionary = {"attack": [0, 0, 0, 0, 0, 0], "speed": [0, 0, 0, 0, 0, 0]}
var selected_stage: String = "stage-1"
var start_with_carryover: bool = false
## Settings (2026-11-26, ch. 33): split audio + HP-bar flags. These are
## the single source of truth, shared by the lobby and battle settings
## panels (scripts/settings_panel.gd) — one panel, two entry points.
## Defaults: everything on (current behavior preserved for existing
## players; the HP-bar toggle defaults ON).
var bgm_on: bool = true # lobby background music
var sfx_on: bool = true # all sound effects (SoundManager.muted = not sfx_on)
var show_enemy_hp_bars: bool = true # small HP bars above NORMAL mobs only; the boss HUD bar is never affected
## Legacy single mute flag — kept ONLY as a computed mirror for old
## saves / old code paths. Getter: muted iff BOTH audio flags are off.
## Setter: muted=true turns both off; muted=false turns both on (the
## old save format only ever stored one bit, so there is nothing finer
## to restore). New code must read/write bgm_on / sfx_on directly and
## never assign `muted` except through this setter (tests do).
## load_save() never assigns `muted` — it sets the two flags, so the
## getter follows without clobbering them.
var muted: bool:
	get:
		return not bgm_on and not sfx_on
	set(v):
		if v:
			bgm_on = false
			sfx_on = false
		else:
			bgm_on = true
			sfx_on = true


func _ready() -> void:
	load_save()


func load_save() -> void:
	# Defaults first; a corrupt/missing file keeps them, never crashes.
	cleared_stages = []
	checkpoint = {}
	discovered_recipes = {}
	obtained_towers = {}
	selected_stage = "stage-1"
	start_with_carryover = false
	bgm_on = true
	sfx_on = true
	show_enemy_hp_bars = true
	tier_upgrades = {"attack": [0, 0, 0, 0, 0, 0], "speed": [0, 0, 0, 0, 0, 0]}
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var text: String = FileAccess.get_file_as_string(SAVE_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary):
		push_warning("GameState: corrupt save file, using defaults")
		return
	var d: Dictionary = parsed
	save_version = int(d.get("save_version", 1))
	# NOTE (2026-11-30, Steam): old saves may still carry "beads" /
	# "bead_updated_at" fields — they are simply never read anymore.
	cleared_stages = []
	for s in d.get("cleared_stages", []):
		cleared_stages.append(str(s))
	var cp: Variant = d.get("checkpoint", {})
	checkpoint = cp if cp is Dictionary else {}
	discovered_recipes = {}
	var dr: Variant = d.get("discovered_recipes", {})
	if dr is Dictionary:
		for k in dr.keys():
			discovered_recipes[str(k)] = true
	obtained_towers = {}
	var ot: Variant = d.get("obtained_towers", {})
	if ot is Dictionary:
		for k in ot.keys():
			obtained_towers[str(k)] = true
	selected_stage = str(d.get("selected_stage", "stage-1"))
	# Settings migration (2026-11-26, ch. 33): new saves carry the
	# three flags; an old save has only `muted` — muted=true stays
	# silent on BOTH BGM and SFX, muted=false keeps both on. Never
	# assign `muted` here: its setter would overwrite the flags.
	if d.has("bgm_on") or d.has("sfx_on"):
		bgm_on = bool(d.get("bgm_on", true))
		sfx_on = bool(d.get("sfx_on", true))
	else:
		var old_muted: bool = bool(d.get("muted", false))
		bgm_on = not old_muted
		sfx_on = not old_muted
	show_enemy_hp_bars = bool(d.get("show_enemy_hp_bars", true))
	# Tier upgrades (2026-11-26): old saves lack the key -> all 0.
	tier_upgrades = _normalize_tier_upgrades(d.get("tierUpgrades", {}))


func save_game() -> void:
	var d: Dictionary = {
		"save_version": save_version,
		"cleared_stages": cleared_stages,
		"checkpoint": checkpoint,
		"discovered_recipes": discovered_recipes,
		"obtained_towers": obtained_towers,
		"selected_stage": selected_stage,
		"bgm_on": bgm_on,
		"sfx_on": sfx_on,
		"show_enemy_hp_bars": show_enemy_hp_bars,
		# Legacy mirror for old builds: true iff both audio flags off.
		"muted": muted,
		"tierUpgrades": tier_upgrades,
	}
	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_error("GameState: could not write save file")
		return
	f.store_string(JSON.stringify(d))
	f.close()


func stage_number(id: String) -> int:
	if id.begins_with("stage-"):
		return int(id.substr(6))
	return 0


func is_stage_unlocked(n: int) -> bool:
	if n <= 1:
		return true
	return cleared_stages.has("stage-%d" % (n - 1))


## M4: all 10 stages have battlefields now (stages.json paths +
## battle.gd multi-entrance/gimmick support). A stage is "built"
## when its battlefield exists; unlocks are still sequential
## (is_stage_unlocked).
func is_stage_built(id: String) -> bool:
	return stage_number(id) >= 1 and stage_number(id) <= 10


func launch_stage(id: String) -> bool:
	var n: int = stage_number(id)
	if not is_stage_unlocked(n):
		return false
	if not is_stage_built(id):
		return false
	selected_stage = id
	start_with_carryover = false
	if not checkpoint.is_empty():
		var cleared_id: String = str(checkpoint.get("clearedStageId", ""))
		var next_n: int = stage_number(cleared_id) + 1
		if id == "stage-%d" % next_n:
			start_with_carryover = true
	save_game()
	return true


func set_checkpoint(cleared_stage_id: String, field_ids: Array, bench_ids: Array, mana: int, ether: int, recipes: Dictionary, field_enhance: Array = [], enhance_stones: int = 0, bench_enhance: Array = []) -> void:
	var next_cleared: Array = cleared_stages.duplicate()
	if not next_cleared.has(cleared_stage_id):
		next_cleared.append(cleared_stage_id)
	cleared_stages = next_cleared
	checkpoint = {
		"clearedStageId": cleared_stage_id,
		"fieldTowerIds": field_ids.duplicate(),
		"fieldTowerEnhance": field_enhance.duplicate(),
		"benchTowerIds": bench_ids.duplicate(),
		# Bench stacks are saved EXPANDED (id repeated N times) with
		# a parallel level array, so restore re-stacks them exactly.
		# Older saves lack this key -> bench restores at +0.
		"benchTowerEnhance": bench_enhance.duplicate(),
		"manaStone": mana,
		"ether": ether,
		"enhanceStone": enhance_stones,
		# Tier upgrades ride the checkpoint (read from this node's
		# own member — battle syncs it here on every purchase and
		# on stage start, so no new parameter is needed).
		"tierUpgrades": tier_upgrades.duplicate(true),
		"discoveredRecipes": recipes.keys(),
		"clearedStages": cleared_stages.duplicate(),
	}
	save_game()


func unlock_recipe(result_id: String) -> void:
	discovered_recipes[result_id] = true
	save_game()


## Gallery unlock: a tower is revealed once the player has obtained it
## at least once (summoned to the bench or fused). Called from battle.
func mark_tower_obtained(tower_id: String) -> void:
	if tower_id.is_empty():
		return
	if not obtained_towers.has(tower_id):
		obtained_towers[tower_id] = true
		save_game()


## Tier upgrades: normalize any saved value to {"attack": [6 ints],
## "speed": [6 ints]} — missing keys, short arrays and negatives all
## become 0, so old/corrupt saves can never break the merchant.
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
