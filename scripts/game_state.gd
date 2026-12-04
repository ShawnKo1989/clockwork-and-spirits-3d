extends Node
## M3 meta save (autoload, available everywhere as `GameState`):
## NOTE: no `class_name` here on purpose — the script IS the autoload
## registered as GameState in project.godot, and a class_name with the
## same name would hide/collide with the autoload singleton.
## Stage unlocks (sequential — clearing a stage unlocks the next),
## discovered recipes. CAMPAIGN CARRYOVER REMOVED (2026-12-02,
## Lucky Defense §8): each stage is a standalone run. The
## "checkpoint" dict is kept ONLY so old saves still load — it is
## never written with field data and never restored. What persists
## across stages is the skill tree (unlocks/upgrades, gold,
## evolution stones) plus cleared_stages.
## Persisted as JSON in user://save.json. A corrupt or missing file
## falls back to defaults and never crashes.

const SAVE_PATH := "user://save.json"

var save_version: int = 1
var cleared_stages: Array = [] # stage ids like "stage-1"
## Stage stars (2026-12-03, Ch.59): best star record per stage
## (stage id -> 0..3; 0 = never recorded, 1 = failed, 2 = clear,
## 3 = perfect clear). Only the BEST result is kept — a later
## failure never lowers it. Saved under "stage_stars".
var stage_stars: Dictionary = {}
var checkpoint: Dictionary = {} # empty = none; see set_checkpoint() for shape
var discovered_recipes: Dictionary = {} # resultId -> true
var obtained_towers: Dictionary = {} # towerId -> true (summoned or fused at least once)
## Tier upgrades (Dark Merchant, 2026-11-26): per-tier GLOBAL bonus
## levels bought in the merchant's 업그레이드 section — tiers 1-6 x
## two tracks ("attack" +5% damage/level, "speed" +5% attack speed/
## level, applied to ALL towers of that tier). They persist across
## stages through save/load (own save key, NOT the checkpoint —
## the checkpoint/carryover is gone since 2026-12-02).
var tier_upgrades: Dictionary = {"attack": [0, 0, 0, 0, 0, 0], "speed": [0, 0, 0, 0, 0, 0]}
## Lucky Defense skill tree (2026-12-02, worker A). Saved under the
## "skill_tree" key: {"unlocked": [tower ids], "upgrades": {tower id:
## {"power": 0..3, "middle": 0..3, "capacity": 0..3}},
## "evolution_stones": int, "gold": int, "evo_stone_stages":
## [stage ids whose one-time stone was already paid],
## "passives": [passive ids]}. Old saves
## lack the key -> defaults (nothing unlocked, 0 gold,
## STARTING_EVOLUTION_STONES stones, no stages claimed). Rules live
## in SkillTreeData (data/skill_tree.json is the shared contract).
## Gold is the lobby meta currency (per-kill income is the combat
## worker's job — see SkillTreeData.GOLD_PER_KILL); evolution
## stones come from the one-time stage-clear reward only (+1 per
## stage, first clear only — re-clearing pays nothing; total from
## stages 10) — plus 3 starting stones (2026-12-02: first 2, then
## 3, reverted to 2, raised back to 3 on 2026-12-03 Round 48).
## Boss kills grant nothing — evolution stones come only from the
## one-time stage-clear reward (2026-12-03, Ch.71: 강화석 removed).
## (2026-12-02, user decision: a new save with 0 stones could
## never unlock a tower or reach a boss — deadlock). A save that
## loads with 0 unlocks AND 0 stones gets the starting stones too
## (see the grant in load_save); saves that already hold stones
## or unlocks are never topped up.
var skill_unlocked: Dictionary = {} # towerId -> true
var skill_upgrades: Dictionary = {} # towerId -> {"power": int, "middle": int, "capacity": int}
## Passive skill unlocks (2026-12-03, skill-reset round):
## passiveId -> true. No code buys passives yet (purchase
## wiring is a later round), but battle.gd already honors this
## dict — and skill_unlocked as a fallback — in
## _passive_unlocked(), so the reset below must clear both,
## and the save must carry this dict.
var passive_unlocked: Dictionary = {} # passiveId -> true
var evolution_stones: int = SkillTreeData.STARTING_EVOLUTION_STONES
var gold: int = 0
## Stages whose one-time evolution stone was already paid
## (2026-12-02, user: 1 per stage, first clear only). Saved in
## the "skill_tree" dict as "evo_stone_stages". Old saves lack it
## -> [] (a stage cleared under the old boss-kill rules can still
## claim its one-time stone once by re-clearing — no migration
## from cleared_stages, by design).
var evo_stone_stages: Array = []
var selected_stage: String = "stage-1"
var start_with_carryover: bool = false
## Transient only (NEVER saved): battle sets this when the player
## picks 업그레이드 on the game-over screen, so the lobby opens
## straight into the upgrade window. The lobby clears it on open.
var open_upgrade_on_lobby: bool = false
## Transient only (NEVER saved): the landing page sets this when
## the player opens the upgrade window from the landing page, so
## closing the skill tree in the lobby returns to the landing page
## instead of staying in the lobby. The lobby clears it on close.
var return_to_landing_after_upgrade: bool = false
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
	stage_stars = {}
	bgm_on = true
	sfx_on = true
	show_enemy_hp_bars = true
	tier_upgrades = {"attack": [0, 0, 0, 0, 0, 0], "speed": [0, 0, 0, 0, 0, 0]}
	# Skill tree (2026-12-02): old saves lack the key -> defaults.
	skill_unlocked = {}
	skill_upgrades = {}
	passive_unlocked = {}
	evolution_stones = SkillTreeData.STARTING_EVOLUTION_STONES
	gold = 0
	evo_stone_stages = []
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
	# Stage stars (2026-12-03, Ch.59): old saves lack the key ->
	# all 0 (never recorded). Keys must look like "stage-N" and
	# values clamp to 0..3; anything else is dropped, never crash.
	stage_stars = {}
	var ss: Variant = d.get("stage_stars", {})
	if ss is Dictionary:
		for k in (ss as Dictionary).keys():
			var key: String = str(k)
			if key.begins_with("stage-") and stage_number(key) >= 1:
				stage_stars[key] = clampi(int((ss as Dictionary)[k]), 0, 3)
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
	# Skill tree (2026-12-02): old saves lack the key -> defaults
	# (nothing unlocked, 0 gold, STARTING_EVOLUTION_STONES stones);
	# corrupt values are clamped by _normalize_skill_tree, never crash.
	var st: Variant = d.get("skill_tree", {})
	if st is Dictionary:
		skill_unlocked = {}
		for tid in (st as Dictionary).get("unlocked", []):
			skill_unlocked[str(tid)] = true
		skill_upgrades = _normalize_skill_upgrades((st as Dictionary).get("upgrades", {}))
		evolution_stones = maxi(0, int((st as Dictionary).get("evolution_stones", 0)))
		gold = maxi(0, int((st as Dictionary).get("gold", 0)))
		evo_stone_stages = []
		for s in (st as Dictionary).get("evo_stone_stages", []):
			evo_stone_stages.append(str(s))
		# Passives (2026-12-03, reset round): only known passive
		# ids survive the load — unknown/corrupt ids are dropped,
		# never crash, never refund.
		passive_unlocked = {}
		for pid in (st as Dictionary).get("passives", []):
			var pid_str: String = str(pid)
			if SkillTreeData.passive_nodes_by_id().has(pid_str):
				passive_unlocked[pid_str] = true
	# Deadlock grant (2026-12-02, user decision — starting stones,
	# 3 since the 2026-12-03 Round 48 raise from 2):
	# a save with NOTHING unlocked and 0 stones can never reach a
	# boss, so it could never unlock a tower. Grant the starting
	# stones on load (in memory; the next save_game persists them).
	# Saves that already hold stones or any unlock are untouched —
	# no double grant. This also covers old saves whose skill_tree
	# key is missing entirely (they load above as 0/0).
	if skill_unlocked.is_empty() and evolution_stones == 0:
		evolution_stones = SkillTreeData.STARTING_EVOLUTION_STONES


func save_game() -> void:
	var d: Dictionary = {
		"save_version": save_version,
		"cleared_stages": cleared_stages,
		"stage_stars": stage_stars,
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
		"skill_tree": skill_tree_dict(),
	}
	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_error("GameState: could not write save file")
		return
	f.store_string(JSON.stringify(d))
	f.close()


## Does a save file exist on disk? The landing page uses this to
## enable/disable 이어하기 and to decide whether 처음하기 needs
## the reset-confirm popup. A fresh default save written by
## reset_save() counts as existing.
func has_save_file() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


## Full progress reset (2026-12-03, landing page "처음부터"):
## wipes every progress field — cleared stages, skill-tree
## unlocks/upgrades/passives, gold, evolution stones (back to the
## 3 starting stones), one-time stage stones, obtained towers,
## recipes, tier upgrades, selected stage — and writes a fresh
## default save at once. Settings (bgm/sfx/HP bars) are user
## preferences, NOT progress, so they are kept. The transient
## flags are cleared too.
func reset_save() -> void:
	cleared_stages = []
	stage_stars = {}
	checkpoint = {}
	discovered_recipes = {}
	obtained_towers = {}
	selected_stage = "stage-1"
	start_with_carryover = false
	tier_upgrades = {"attack": [0, 0, 0, 0, 0, 0], "speed": [0, 0, 0, 0, 0, 0]}
	skill_unlocked = {}
	skill_upgrades = {}
	passive_unlocked = {}
	evolution_stones = SkillTreeData.STARTING_EVOLUTION_STONES
	gold = 0
	evo_stone_stages = []
	open_upgrade_on_lobby = false
	return_to_landing_after_upgrade = false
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
	selected_stage = id
	# No carryover (2026-12-02): every stage starts empty, even
	# the stage right after a clear. An old save's checkpoint is
	# ignored — start_with_carryover is always false now.
	start_with_carryover = false
	save_game()
	return true


## Stage stars (2026-12-03, Ch.59): best record for one stage
## (0 = never recorded). Unknown ids read as 0.
func stage_stars_for(id: String) -> int:
	return clampi(int(stage_stars.get(id, 0)), 0, 3)


## Record a stage result's stars, keeping ONLY the best (a later
## failure never lowers a 2- or 3-star record). Saves at once.
func record_stage_stars(id: String, stars: int) -> void:
	if id.is_empty():
		return
	var s: int = clampi(stars, 0, 3)
	if s > stage_stars_for(id):
		stage_stars[id] = s
		save_game()


## Record a stage clear (sequential unlock only). Called by battle
## when the final boss dies. No field/ether is recorded —
## nothing carries to the next stage.
## Stars (2026-12-03, Ch.59): 1 = failed (lives 0) — records the
## star but does NOT unlock; 2/3 = clear — unlocks the next stage.
## Every call records the best star, whatever the result.
func mark_stage_cleared(cleared_stage_id: String, stars: int = 2) -> void:
	if cleared_stage_id.is_empty():
		return
	if stars >= 2 and not cleared_stages.has(cleared_stage_id):
		cleared_stages.append(cleared_stage_id)
	checkpoint = {}
	record_stage_stars(cleared_stage_id, stars)
	save_game()


## DEPRECATED (carryover removed 2026-12-02): kept only so old
## callers/tests keep compiling. It now records the clear and
## DISCARDS the field/bench arguments — nothing is carried to the
## next stage. New code calls mark_stage_cleared. (2026-12-03,
## Ch.71: the 마력석/강화석 params are gone with the currencies.)
func set_checkpoint(cleared_stage_id: String, field_ids: Array = [], bench_ids: Array = [], ether: int = 0, recipes: Dictionary = {}) -> void:
	mark_stage_cleared(cleared_stage_id)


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


# ---------------------------------------------------------------- skill tree
# Lucky Defense (2026-12-02, worker A). The lobby overlay and the
# combat worker (battle.gd) both read these helpers — never the raw
# dicts. Node ids are tower ids (SkillTreeData: "1-A", plus the
# "NEW*" keys for the 8 towers not in towers.json yet).

## Serializable skill-tree state (the "skill_tree" save key).
func skill_tree_dict() -> Dictionary:
	var unlocked: Array = skill_unlocked.keys()
	unlocked.sort()
	var passives: Array = passive_unlocked.keys()
	passives.sort()
	return {
		"unlocked": unlocked,
		"upgrades": skill_upgrades.duplicate(true),
		"passives": passives,
		"evolution_stones": evolution_stones,
		"gold": gold,
		"evo_stone_stages": evo_stone_stages.duplicate(),
	}


## Normalize saved upgrades: {tower id -> {power/middle/capacity:
## 0..3}} — unknown towers/tracks are dropped, levels clamped.
func _normalize_skill_upgrades(v: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (v is Dictionary):
		return out
	for tid in (v as Dictionary).keys():
		var entry: Variant = (v as Dictionary)[tid]
		if not (entry is Dictionary):
			continue
		var norm: Dictionary = {}
		for track in SkillTreeData.TRACKS:
			norm[track] = clampi(int((entry as Dictionary).get(track, 0)), 0, SkillTreeData.UPGRADE_MAX_LEVEL)
		out[str(tid)] = norm
	return out


func is_tower_unlocked(tower_id: String) -> bool:
	return skill_unlocked.has(tower_id)


## BUILDABLE RULE (Ch.60 ban LIFTED 2026-12-04, user — Ch.86):
## every unlocked tower is buildable again, lower tiers included
## (see SkillTreeData). Unlock / upgrade state is untouched —
## this only gates construction. Already-built field towers are
## unaffected.
func is_tower_buildable(tower_id: String) -> bool:
	return SkillTreeData.is_buildable_tower(tower_id, skill_unlocked)


## The unlocked towers that may be built (all of them since Ch.86).
func buildable_tower_ids() -> Array:
	return SkillTreeData.buildable_towers(skill_unlocked)


## Upgrade level (0..3) of one track of one node; 0 when locked or
## never upgraded. Track keys: "power" / "middle" / "capacity".
func skill_upgrade_level(tower_id: String, track: String) -> int:
	var entry: Variant = skill_upgrades.get(tower_id, {})
	if entry is Dictionary:
		# Clamp to the PURCHASE cap (not the global 3): 1-A capacity may
		# reach level 4, so a flat UPGRADE_MAX_LEVEL clamp would hide it.
		return clampi(int((entry as Dictionary).get(track, 0)), 0, SkillTreeData.track_purchase_max_level(tower_id, track))
	return 0


## A node is COMPLETED when unlocked AND power + middle are 3/3
## and capacity is at its tier cap (T1 3, T2+ 1 — see
## SkillTreeData.capacity_max_level). Only a completed node
## unlocks the next node in its lane.
func is_node_completed(tower_id: String) -> bool:
	if not is_tower_unlocked(tower_id):
		return false
	var tier: int = SkillTreeData.tier_for(tower_id)
	for track in SkillTreeData.TRACKS:
		if skill_upgrade_level(tower_id, track) < SkillTreeData.track_max_level(tier, track):
			return false
	return true


## Capacity-track cap for one tower (T1 3, T2+ 1 — 1-A 4).
## Purchase cap (what the UI shows and what may be bought);
## node COMPLETION still uses the tier cap (see is_node_completed).
func capacity_max_level(tower_id: String) -> int:
	return SkillTreeData.capacity_purchase_max_level_for(tower_id)


## Node state for the UI: "locked" (a prereq is not completed),
## "available" (all prereqs completed, not unlocked yet),
## "unlocked" (unlocked, tracks unfinished), "completed".
func node_status(tower_id: String) -> String:
	if is_node_completed(tower_id):
		return "completed"
	if is_tower_unlocked(tower_id):
		return "unlocked"
	for pre in SkillTreeData.prereqs_for(tower_id):
		if not is_node_completed(str(pre)):
			return "locked"
	return "available"


func can_unlock_tower(tower_id: String) -> bool:
	if tower_id.is_empty() or is_tower_unlocked(tower_id):
		return false
	if node_status(tower_id) != "available":
		return false
	return evolution_stones >= SkillTreeData.UNLOCK_COST_EVOLUTION_STONES


## Unlock a node: spends 1 evolution stone. Returns false when the
## prereqs are not completed or there are not enough stones.
func unlock_tower(tower_id: String) -> bool:
	if not can_unlock_tower(tower_id):
		return false
	evolution_stones -= SkillTreeData.UNLOCK_COST_EVOLUTION_STONES
	skill_unlocked[tower_id] = true
	save_game()
	return true


## Spend N evolution stones (S6 sealed-slot unlock, 2026-12-03,
## Ch.71 — same currency as tower unlocks). Returns false when
## there are not enough stones; nothing is spent.
func spend_evolution_stones(amount: int) -> bool:
	if amount <= 0:
		return true
	if evolution_stones < amount:
		return false
	evolution_stones -= amount
	save_game()
	return true


## Passive purchase (2026-12-03, Ch.49 round): gold-only unlock,
## reusing the tower-unlock flow. Cost + prereqs come from
## SkillTreeData.passive_nodes_by_id() (contract: data/skill_tree.json
## "passive_nodes"); evolution stones stay tower-only.
func passive_cost_for(passive_id: String) -> int:
	var found: Variant = SkillTreeData.passive_nodes_by_id().get(passive_id, null)
	if found is Dictionary:
		return int((found as Dictionary).get("cost_gold", 0))
	return 0


func can_unlock_passive(passive_id: String) -> bool:
	if passive_id.is_empty() or is_passive_unlocked(passive_id):
		return false
	if not SkillTreeData.passive_nodes_by_id().has(passive_id):
		return false
	for pre in SkillTreeData.passive_prereqs_for(passive_id):
		if not is_passive_unlocked(str(pre)):
			return false
	return gold >= passive_cost_for(passive_id)


## Buy a passive node: spends gold, marks it unlocked, saves.
## Returns false when the node is unknown, prereqs are unmet,
## or gold is short.
func unlock_passive(passive_id: String) -> bool:
	if not can_unlock_passive(passive_id):
		return false
	gold -= passive_cost_for(passive_id)
	passive_unlocked[passive_id] = true
	save_game()
	return true


## Gold cost of the NEXT level of one track (0 when already maxed
## or the node is locked). Level n cost = round(base[tier] *
## 1.2^(n-1)); base T1..T5 = 600/750/950/1250/1600 (2026-12-03:
## prices raised; 2026-12-04: +300 to every base cost). Capacity
## costs 2x (CAPACITY_COST_MULT) — it raises max buildable
## units. Capacity maxes at its tier cap (T1 3, T2+ 1), so a
## T2+ tower's capacity Lv2 costs 0 (blocked).
func upgrade_cost_for(tower_id: String, track: String) -> int:
	if not is_tower_unlocked(tower_id):
		return 0
	var level: int = skill_upgrade_level(tower_id, track)
	if level >= SkillTreeData.track_purchase_max_level(tower_id, track):
		return 0
	return SkillTreeData.upgrade_cost(SkillTreeData.tier_for(tower_id), level + 1, track, tower_id)


func can_upgrade_track(tower_id: String, track: String) -> bool:
	if not is_tower_unlocked(tower_id):
		return false
	if skill_upgrade_level(tower_id, track) >= SkillTreeData.track_purchase_max_level(tower_id, track):
		return false
	return gold >= upgrade_cost_for(tower_id, track)


## Buy one upgrade level (gold only — upgrades never need evolution
## stones). Returns false when locked, maxed, or not enough gold.
func upgrade_track(tower_id: String, track: String) -> bool:
	if not can_upgrade_track(tower_id, track):
		return false
	gold -= upgrade_cost_for(tower_id, track)
	var entry: Dictionary = (skill_upgrades.get(tower_id, {}) as Dictionary).duplicate()
	for t in SkillTreeData.TRACKS:
		entry[t] = skill_upgrade_level(tower_id, str(t))
	entry[track] = skill_upgrade_level(tower_id, track) + 1
	skill_upgrades[tower_id] = entry
	save_game()
	return true


## Max buildable units of a tower: 0 when locked, else the capacity
## track clamped to the tier cap — T1: Lv 0 -> 1, Lv 1 -> 2,
## Lv 2/3 -> 3; T2+: Lv 0 -> 1, Lv 1 -> 2 (Lv 2/3 blocked, so a
## T2+ tower never reaches 3). Battle reads this at build time
## (construction is only open before the start button).
func tower_max_units(tower_id: String) -> int:
	if not is_tower_unlocked(tower_id):
		return 0
	var cap: int = skill_upgrade_level(tower_id, SkillTreeData.TRACK_CAPACITY)
	return SkillTreeData.capacity_max_units_for(tower_id, cap)


## Passive unlock state (2026-12-03, reset round): battle.gd
## reads this via _passive_unlocked() — it ALSO checks
## skill_unlocked as a fallback, so a passive id stored in
## either dict counts as unlocked (and the refund below covers
## both, without ever double-counting one id).
func is_passive_unlocked(passive_id: String) -> bool:
	return passive_unlocked.has(passive_id) or skill_unlocked.has(passive_id)


## Refund for a full skill-tree reset (2026-12-03, reset round).
## Pure computation — changes nothing. Every tower unlock refunds
## its 1 evolution stone; every upgrade level refunds exactly
## what that level cost when bought (round(base[tier] *
## 1.2^(n-1)) per level, x2 on the capacity track, summed over
## the levels actually bought); every passive refunds its gold
## passive id is refunded once even if it sits in both dicts.
## Returns {"gold": int, "stones": int, "towers": int,
## "upgrade_levels": int, "passives": int}.
func skill_reset_refund() -> Dictionary:
	var passives_by_id: Dictionary = SkillTreeData.passive_nodes_by_id()
	var gold_refund: int = 0
	var stone_refund: int = 0
	var tower_count: int = 0
	var upgrade_levels: int = 0
	var passive_count: int = 0
	var seen_passives: Dictionary = {}
	for tid in skill_unlocked.keys():
		var id_str: String = str(tid)
		if passives_by_id.has(id_str):
			if not seen_passives.has(id_str):
				seen_passives[id_str] = true
				passive_count += 1
				gold_refund += int((passives_by_id[id_str] as Dictionary).get("cost_gold", 0))
			continue
		tower_count += 1
		stone_refund += SkillTreeData.UNLOCK_COST_EVOLUTION_STONES
	for tid in skill_upgrades.keys():
		var up_id: String = str(tid)
		if passives_by_id.has(up_id):
			continue
		var tier: int = SkillTreeData.tier_for(up_id)
		var entry: Variant = skill_upgrades[tid]
		if not (entry is Dictionary):
			continue
		for track in SkillTreeData.TRACKS:
			var lv: int = clampi(int((entry as Dictionary).get(track, 0)), 0, SkillTreeData.track_purchase_max_level(up_id, track))
			for n in range(1, lv + 1):
				gold_refund += SkillTreeData.upgrade_cost(tier, n, str(track), up_id)
			upgrade_levels += lv
	for pid in passive_unlocked.keys():
		var pid_str: String = str(pid)
		if seen_passives.has(pid_str) or not passives_by_id.has(pid_str):
			continue
		seen_passives[pid_str] = true
		passive_count += 1
		gold_refund += int((passives_by_id[pid_str] as Dictionary).get("cost_gold", 0))
	return {"gold": gold_refund, "stones": stone_refund, "towers": tower_count, "upgrade_levels": upgrade_levels, "passives": passive_count}


## Full skill-tree reset (2026-12-03, user): clears every tower
## unlock + upgrade level + passive unlock, refunds everything
## spent (see skill_reset_refund), and saves at once. ONLY the
## skill-tree state is touched: the gold / evolution-stone
## BALANCES grow by the refund, but cleared_stages,
## evo_stone_stages (one-time stage stones already claimed),
## tier_upgrades, obtained_towers, discovered_recipes and the
## settings are never modified. The starting stones are NOT
## re-granted — the refund already returns every stone spent,
## so a reset field always holds at least the 3 starting stones
## (a fresh save starts with 3 and every unlock is refunded).
## Returns the refund dict (same shape as skill_reset_refund).
func reset_skill_tree() -> Dictionary:
	var refund: Dictionary = skill_reset_refund()
	gold += int(refund["gold"])
	evolution_stones += int(refund["stones"])
	skill_unlocked = {}
	skill_upgrades = {}
	passive_unlocked = {}
	save_game()
	return refund


## Stat multipliers from upgrades (temporary +10%/level each).
## Damage uses the power track; attack speed / range use the middle
## track, but only the one that matches the node's middle_track
## (attack_speed lanes: 태엽 + 번개; attack_range: the rest).
func tower_damage_mult(tower_id: String) -> float:
	if not is_tower_unlocked(tower_id):
		return 1.0
	return 1.0 + SkillTreeData.POWER_DAMAGE_PER_LEVEL * float(skill_upgrade_level(tower_id, SkillTreeData.TRACK_POWER))


func tower_attack_speed_mult(tower_id: String) -> float:
	if not is_tower_unlocked(tower_id):
		return 1.0
	if SkillTreeData.middle_track_for(tower_id) != "attack_speed":
		return 1.0
	return 1.0 + SkillTreeData.MIDDLE_STAT_PER_LEVEL * float(skill_upgrade_level(tower_id, SkillTreeData.TRACK_MIDDLE))


func tower_range_mult(tower_id: String) -> float:
	if not is_tower_unlocked(tower_id):
		return 1.0
	if SkillTreeData.middle_track_for(tower_id) != "attack_range":
		return 1.0
	return 1.0 + SkillTreeData.MIDDLE_STAT_PER_LEVEL * float(skill_upgrade_level(tower_id, SkillTreeData.TRACK_MIDDLE))


## Currency income (called from battle on kill / boss kill — the
## combat worker wires the calls; these only add and save).
func add_gold(amount: int) -> void:
	if amount <= 0:
		return
	gold += amount
	save_game()


func add_evolution_stones(amount: int) -> void:
	if amount <= 0:
		return
	evolution_stones += amount
	save_game()


## One-time stage stone (2026-12-02, user): each stage pays 1
## evolution stone on its FIRST clear only — re-clearing pays
## nothing. Total from stages: 10 + 3 starting = 13.
func has_stage_evolution_stone(stage_id: String) -> bool:
	return evo_stone_stages.has(stage_id)


## Grant the stage's one-time stone on clear. Returns true when
## granted, false when this stage already paid (idempotent — a
## second clear, or a double call, pays nothing). Saves at once
## (via add_evolution_stones).
func grant_stage_evolution_stone(stage_id: String) -> bool:
	if stage_id.is_empty() or evo_stone_stages.has(stage_id):
		return false
	evo_stone_stages.append(stage_id)
	add_evolution_stones(SkillTreeData.STAGE_EVOLUTION_STONES)
	return true
