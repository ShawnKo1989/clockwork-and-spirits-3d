extends Node
## M3 meta save (autoload, available everywhere as `GameState`):
## NOTE: no `class_name` here on purpose — the script IS the autoload
## registered as GameState in project.godot, and a class_name with the
## same name would hide/collide with the autoload singleton.
## Soul Beads (regen 15 min each, max 5), stage unlocks, campaign
## checkpoint (carryover to the next stage), discovered recipes.
## Persisted as JSON in user://save.json. A corrupt or missing file
## falls back to defaults and never crashes.

const SAVE_PATH := "user://save.json"
const BEAD_MAX := 5
const BEAD_REGEN_MINUTES := 15
const BEAD_REGEN_SECONDS := 900 # 15 * 60

var save_version: int = 1
var beads: int = 5
var bead_updated_at: int = 0 # unix seconds, last time the bead count was settled
var cleared_stages: Array = [] # stage ids like "stage-1"
var checkpoint: Dictionary = {} # empty = none; see set_checkpoint() for shape
var discovered_recipes: Dictionary = {} # resultId -> true
var obtained_towers: Dictionary = {} # towerId -> true (summoned or fused at least once)
var selected_stage: String = "stage-1"
var start_with_carryover: bool = false
var muted: bool = false # sound muted (battle mute button); lobby BGM respects this


func _ready() -> void:
	load_save()


func load_save() -> void:
	# Defaults first; a corrupt/missing file keeps them, never crashes.
	beads = BEAD_MAX
	bead_updated_at = 0
	cleared_stages = []
	checkpoint = {}
	discovered_recipes = {}
	obtained_towers = {}
	selected_stage = "stage-1"
	start_with_carryover = false
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var text: String = FileAccess.get_file_as_string(SAVE_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary):
		push_warning("GameState: corrupt save file, using defaults")
		return
	var d: Dictionary = parsed
	save_version = int(d.get("save_version", 1))
	beads = clampi(int(d.get("beads", BEAD_MAX)), 0, BEAD_MAX)
	bead_updated_at = int(d.get("bead_updated_at", 0))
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
	muted = bool(d.get("muted", false))


func save_game() -> void:
	settle_beads()
	var d: Dictionary = {
		"save_version": save_version,
		"beads": beads,
		"bead_updated_at": bead_updated_at,
		"cleared_stages": cleared_stages,
		"checkpoint": checkpoint,
		"discovered_recipes": discovered_recipes,
		"obtained_towers": obtained_towers,
		"selected_stage": selected_stage,
		"muted": muted,
	}
	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_error("GameState: could not write save file")
		return
	f.store_string(JSON.stringify(d))
	f.close()


## Regen 15 min per bead, max 5, from bead_updated_at.
## Remainder time is kept (bead_updated_at advances only by whole beads).
func settle_beads() -> void:
	var now: int = int(Time.get_unix_time_from_system())
	if beads >= BEAD_MAX:
		bead_updated_at = now
		return
	if bead_updated_at <= 0:
		# No anchor yet (fresh save): start the regen clock now.
		bead_updated_at = now
		return
	var elapsed: int = now - bead_updated_at
	if elapsed < BEAD_REGEN_SECONDS:
		return
	var gained: int = int(elapsed / BEAD_REGEN_SECONDS)
	beads = mini(BEAD_MAX, beads + gained)
	bead_updated_at += gained * BEAD_REGEN_SECONDS
	if beads >= BEAD_MAX:
		bead_updated_at = now


func beads_now() -> int:
	settle_beads()
	return beads


func minutes_to_next_bead() -> int:
	settle_beads()
	if beads >= BEAD_MAX:
		return 0
	var now: int = int(Time.get_unix_time_from_system())
	var elapsed_min: int = int((now - bead_updated_at) / 60)
	return BEAD_REGEN_MINUTES - (elapsed_min % BEAD_REGEN_MINUTES)


func consume_bead() -> bool:
	settle_beads()
	if beads < 1:
		return false
	var was_full: bool = beads >= BEAD_MAX
	beads -= 1
	if was_full:
		# The regen clock starts the moment we drop below max.
		bead_updated_at = int(Time.get_unix_time_from_system())
	save_game()
	return true


func grant_bead_ad() -> void:
	settle_beads()
	if beads < BEAD_MAX:
		beads += 1
		save_game()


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
	if beads_now() < 1:
		return false
	if not consume_bead():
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
