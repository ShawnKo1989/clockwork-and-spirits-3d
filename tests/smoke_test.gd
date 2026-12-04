extends Node
## Headless smoke test for M0/M1 (Lucky Defense, 2026-12-02).
## Run: godot --headless --path <project> res://tests/smoke_test.tscn
## Checks: data loads + validates, Stage 1 path is continuous,
## the battle scene instantiates, the build list shows unlocked
## towers, capacity is enforced, the start button closes build,
## the Stage-1 flood (~100 mobs + final boss, no waves) spawns and
## clears in fast-forward, no crash. Stages 2-10 keep wave combat;
## the flood assertions here are Stage-1 only.
## Prints SMOKE_TEST_OK on success, SMOKE_TEST_FAIL otherwise.

var _failures: Array = []
var _step: int = 0
var _battle: Battle = null
var _frames: int = 0
var _max_draw: int = 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	if _failures.is_empty():
		print("SMOKE_TEST_OK")
		get_tree().quit(0)
	else:
		print("SMOKE_TEST_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	# --- M0: data loads and validates (no scene tree needed) ---
	var data: DataLoader = DataLoader.new()
	_check(data.load_all(), "data loads (towers/enemies/waves/stages)")
	# Sheet patch Phase 1 (2026-11-30): 45 -> 51 towers, 84 -> 121 enemies,
	# 6 -> 8 tier-1 towers (new seeds 1-G/1-H).
	# Lucky Defense round (2026-12-02): 51 -> 59 towers (8 new).
	_check(data.towers.size() == 59, "59 towers (got %d)" % data.towers.size())
	_check(data.enemies.size() == 121, "121 enemies (got %d)" % data.enemies.size())
	_check(data.waves.size() == 220, "220 waves (got %d)" % data.waves.size())
	_check(data.stages.size() == 10, "10 stages (got %d)" % data.stages.size())
	var errors: Array = data.validate()
	_check(errors.is_empty(), "data validation clean: %s" % str(errors))

	var stage1: Dictionary = data.stage("stage-1")
	_check(int(stage1.get("cols", 0)) == 16 and int(stage1.get("rows", 0)) == 17, "stage 1 grid 16x17 (pilot map, length cut ~1/3, widened)")
	var cells: Array = DataLoader._stage_path_cells(stage1)
	_check(cells.size() == 61, "stage 1 path length 61 (got %d)" % cells.size())
	_check(int(cells[0][0]) == 0 and int(cells[0][1]) == 1, "stage 1 path starts at entrance [0,1]")
	_check(int(cells[cells.size() - 1][0]) == int(stage1.get("core", [0, 0])[0]) and int(cells[cells.size() - 1][1]) == int(stage1.get("core", [0, 0])[1]), "stage 1 path ends at core")

	var t1: Array = data.tier1_ids()
	_check(t1.size() == 8, "8 tier-1 towers (got %d)" % t1.size())
	var recipes: Array = data.recipes_with_ingredient("1-A")
	_check(recipes.size() >= 3, "1-A has fusion recipes in data (legacy data, unused in battle) (got %d)" % recipes.size())
	var s1waves: Array = data.waves_for_stage("stage-1")
	_check(s1waves.size() == 10, "stage 1 has 10 waves (got %d)" % s1waves.size())

	# --- M1: battle scene instantiates ---
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	_step = 0


func _process(_delta: float) -> void:
	match _step:
		0:
			# One frame for battle _ready() to run.
			_step = 1
		1:
			_check(_battle.data != null and _battle.data.loaded, "battle data loaded")
			_check(_battle.path_world.size() == 61, "battle path waypoints 61 (got %d)" % _battle.path_world.size())
			_check(_battle.field.is_empty(), "field starts empty")
			_check(_battle.get("mana") == null, "mana var removed (Ch.71)")
			_check(_battle.get("enhance_stones") == null, "enhance_stones var removed (Ch.71)")
			_check(_battle.lives == 20, "start lives 20 (got %d)" % _battle.lives)
			# Build phase (Lucky Defense): the list shows unlocked
			# towers only. On a fresh save nothing is unlocked, so the
			# test-only T1 grant fills the list (never saved).
			if _battle._build_list.is_empty():
				_battle._debug_grant_tier1()
			_check(not _battle._build_list.is_empty(), "build list non-empty (got %d entries)" % _battle._build_list.size())
			var list_defs_ok: bool = true
			for e in _battle._build_list:
				if (e.get("def", {}) as Dictionary).is_empty():
					list_defs_ok = false
			_check(list_defs_ok, "every build-list entry has a tower def")
			_check(not _battle._build_closed, "build open before start")
			# Capacity: the first entry at Lv 0 allows exactly 1 unit.
			var cap_tid: String = str(_battle._build_list[0].get("tower_id", ""))
			var cap_max: int = _battle._build_capacity_of(cap_tid)
			_check(cap_max >= 1, "first entry capacity >= 1 (got %d for %s)" % [cap_max, cap_tid])
			while _battle._build_remaining(cap_tid) > 0:
				_battle._on_build_card_pressed(cap_tid)
				var placed_cap: bool = false
				for y in range(_battle.rows):
					for x in range(_battle.cols):
						var cell: Vector2i = Vector2i(x, y)
						if _battle.is_slot_cell(cell) and not _battle.field.has(cell):
							if _battle._place_tower_at(cell):
								placed_cap = true
								break
					if placed_cap:
						break
				if not placed_cap:
					break
			_check(_battle._field_count_of(cap_tid) == cap_max, "capacity reached: %d x %s on field" % [cap_max, cap_tid])
			_check(_battle._build_remaining(cap_tid) == 0, "no remaining capacity for %s" % cap_tid)
			_battle._on_build_card_pressed(cap_tid)
			_check(_battle.placing_def.is_empty(), "card press at capacity refuses (nothing armed)")
			var sim: Dictionary = _battle.debug_simulate()
			_check(int(sim["field"]) >= 1, "towers placed (got %d)" % int(sim["field"]))
			_check(_battle.phase == "prep", "phase is prep before start")
			_battle.start_wave(0)
			_check(_battle._build_closed, "start button closes build")
			_check(_battle.phase == "fighting", "flood started")
			_check(_battle._is_flood_stage, "stage 1 runs the flood (no waves)")
			_check(_battle._flood_total == 100, "flood total 100 mobs (got %d)" % _battle._flood_total)
			Engine.time_scale = 8.0
			_frames = 0
			_step = 2
		2:
			_frames += 1
			if _frames % 30 == 0:
				_check_path_drift()
				_sample_draw_calls()
			if _battle.phase != "fighting":
				Engine.time_scale = 1.0
				_check(_battle.phase == "won", "flood cleared, stage won (phase=%s, lives=%d, kills=%d)" % [_battle.phase, _battle.lives, _battle.kills])
				_check(_battle.kills >= 100, "all flood mobs + boss killed (kills=%d)" % _battle.kills)
				_check(_battle.gold > 0, "kill gold earned in the flood (gold=%d)" % _battle.gold)
				_check(_battle.lives > 0, "core survived the flood (lives=%d)" % _battle.lives)
				_step = 3
			elif _frames > 60 * 300:
				Engine.time_scale = 1.0
				_check(false, "flood did not finish in 300s of frames (phase=%s, enemies=%d, lives=%d, spawned=%d/%d)" % [_battle.phase, _battle.enemies.size(), _battle.lives, _battle._flood_spawned, _battle._flood_total])
				_finish()
		3:
			# Lucky Defense: build stays closed after the flood; the
			# card refuses, a build placement is refused, and the
			# removed systems have no methods left. (No wave 2 on
			# Stage 1 — the flood IS the stage; wave combat lives
			# on in stages 2-10 only.)
			var b: Battle = _battle
			_check(b._build_closed, "build still closed after the flood")
			b._on_build_card_pressed(str(b._build_list[0].get("tower_id", "")))
			_check(b.placing_def.is_empty(), "card press after start refuses")
			b.placing_def = b.data.tower("1-A")
			b._build_placing = true
			b._build_selected_id = "1-A"
			var free_cell: Vector2i = Vector2i(-1, -1)
			for y in range(b.rows):
				for x in range(b.cols):
					var cell: Vector2i = Vector2i(x, y)
					if b.is_slot_cell(cell) and not b.field.has(cell):
						free_cell = cell
						break
				if free_cell != Vector2i(-1, -1):
					break
			_check(free_cell != Vector2i(-1, -1), "a free slot exists for the refused-placement check")
			_check(not b._place_tower_at(free_cell), "placement refused after start")
			b._cancel_placing()
			_check(not b.has_method("_on_summon_pressed"), "no summon button handler")
			_check(not b.has_method("_fuse_selected"), "no fusion handler")
			_check(not b.has_method("_roll_merchant"), "no merchant roll")
			_check(not b.has_method("_on_well_bet"), "no well bet handler")
			_check(not b.has_method("_open_battle_recipe_book"), "no battle recipe book")
			_check(not b.has_method("_build_well"), "no well builder")
			_check(not b.has_method("_build_merchant"), "no merchant builder")
			_check(b.gold > 0, "gold survived the flood (gold=%d)" % b.gold)
			# Draw calls are informational only since the Steam switch
			# (2026-11-30): the mobile <200 ceiling is retired as a
			# pass/fail gate. Sampled live max during the flood:
			print("[drawcalls] sampled live max during the flood: %d (informational)" % _max_draw)
			_step = 5
		5:
			# --- M2: combat systems (deterministic unit checks) ---
			var b: Battle = _battle
			# Tower data: all 59 have combat stats; proposed excluded.
			var all_stats: bool = true
			for tid in b.data.towers.keys():
				var td: Dictionary = b.data.tower(tid)
				if not td.has("damage") or not td.has("attackSpeed") or not td.has("range"):
					all_stats = false
			_check(all_stats, "all 59 towers have damage/attackSpeed/range")
			_check(str(b.data.tower("3-G").get("status", "")) == "proposed", "3-G stays proposed")
			var has_proposed_recipe: bool = false
			for r in b.data.recipes_with_ingredient("1-A"):
				if str(b.data.tower(str(r.get("resultId", ""))).get("status", "")) == "proposed":
					has_proposed_recipe = true
			_check(not has_proposed_recipe, "no proposed result in recipe data")
			# Enemy traits: fast mobs dodge 15-25%, bosses don't.
			var dodge: float = float(b.data.enemy("e-s1-fast").get("dodgeChance", 0.0))
			_check(dodge >= 0.15 and dodge <= 0.25, "fast mob dodge %.2f in 15-25%%" % dodge)
			_check(float(b.data.enemy("e-s1-boss-10").get("dodgeChance", 0.0)) == 0.0, "boss dodge 0")
			# Wave variety: wave 3 is a fast rush (data).
			var w3: Dictionary = b.data.waves_for_stage("stage-1")[2]
			var has_fast: bool = false
			for g in w3.get("spawns", []):
				if str(g.get("enemyId", "")).contains("fast"):
					has_fast = true
			_check(has_fast, "wave 3 includes fast enemies (variety)")
			# --- Lucky Defense economy (2026-12-02): kill gold +
			# boss evolution stones, saved via GameState helpers.
			# Snapshot the skill state first; restore it at the end
			# of step 5 so the smoke run leaves the save as found.
			var gs: Node = b._gs
			_check(gs != null, "GameState reachable from battle")
			var saved_unlocked: Dictionary = (gs.get("skill_unlocked") as Dictionary).duplicate(true) if gs != null else {}
			var saved_upgrades: Dictionary = (gs.get("skill_upgrades") as Dictionary).duplicate(true) if gs != null else {}
			var saved_gold: int = int(gs.get("gold")) if gs != null else 0
			var saved_evo: int = int(gs.get("evolution_stones")) if gs != null else 0
			# Kill gold: basic 2, tank 3 (contract values).
			var gold0: int = b.gold
			b._spawn_enemy("e-s1-basic")
			var e_basic: Enemy = null
			for e in b.enemies:
				if str(e.def.get("id", "")) == "e-s1-basic":
					e_basic = e
					break
			_check(e_basic != null, "basic spawns for gold test")
			e_basic.take_direct_damage(999999.0)
			_check(b.gold == gold0 + 1, "basic kill gold +1 (gold=%d, was %d)" % [b.gold, gold0])
			b._spawn_enemy("e-s1-tank")
			var e_tank: Enemy = null
			for e in b.enemies:
				if str(e.def.get("id", "")) == "e-s1-tank":
					e_tank = e
					break
			_check(e_tank != null, "tank spawns for gold test")
			e_tank.take_direct_damage(999999.0)
			_check(b.gold == gold0 + 2, "tank kill gold +1 (gold=%d)" % b.gold)
			# Boss kills grant NOTHING (2026-12-03, Ch.71: 강화석
			# removed entirely — no evolution stones either; evo
			# comes only from the one-time stage-clear reward.
			# Only the _final_boss_dead star flag survives).
			var evo0: int = b.evolution_stones
			b._spawn_enemy("e-s1-boss-5")
			var e_mid: Enemy = null
			for e in b.enemies:
				if str(e.def.get("id", "")) == "e-s1-boss-5":
					e_mid = e
					break
			_check(e_mid != null, "mid boss spawns for evo test")
			e_mid.take_direct_damage(999999.0)
			_check(b.evolution_stones == evo0, "mid boss evo stone +0 on the flood stage (evo=%d)" % b.evolution_stones)
			b._spawn_enemy("e-s1-boss-10")
			var e_fin: Enemy = null
			for e in b.enemies:
				if str(e.def.get("id", "")) == "e-s1-boss-10":
					e_fin = e
					break
			_check(e_fin != null, "final boss spawns for evo test")
			e_fin.take_direct_damage(999999.0)
			_check(b.evolution_stones == evo0, "final boss evo stone +0 (evo is clear-only, evo=%d)" % b.evolution_stones)
			_check(b._final_boss_dead, "final boss kill sets _final_boss_dead (no 강화석 anymore)")
			# Skill multipliers: power +10%/level, middle +10%/level.
			# 1-A is an attack_speed middle lane; 1-C is attack_range.
			if gs != null:
				gs.set("skill_upgrades", {"1-A": {"power": 2, "middle": 1, "capacity": 2}, "1-C": {"power": 0, "middle": 1, "capacity": 0}})
			var t1a: Tower = Tower.new()
			t1a.setup(b.data.tower("1-A"), Vector2i(0, 0))
			_check(absf(b._skill_damage_mult(t1a) - 1.2) < 0.001, "battle power Lv2 = x1.2 damage (got %.2f)" % b._skill_damage_mult(t1a))
			_check(absf(b._skill_speed_mult(t1a) - 1.1) < 0.001, "battle speed Lv1 = x1.1 (got %.2f)" % b._skill_speed_mult(t1a))
			_check(absf(b._skill_range_mult(t1a) - 1.0) < 0.001, "battle range 1.0 for speed lane (got %.2f)" % b._skill_range_mult(t1a))
			var t1c: Tower = Tower.new()
			t1c.setup(b.data.tower("1-C"), Vector2i(0, 0))
			_check(absf(b._skill_range_mult(t1c) - 1.1) < 0.001, "battle range Lv1 = x1.1 (got %.2f)" % b._skill_range_mult(t1c))
			_check(b._skill_max_units("1-A") == 3, "battle capacity Lv2 = 3 units (got %d)" % b._skill_max_units("1-A"))
			# 6-A active: dummies spawn in empty slots, cooldown recorded.
			var cell6a: Vector2i = _place_direct(b, "6-A")
			_check(cell6a != Vector2i(-1, -1), "6-A placed for active test")
			var tower6a: Tower = b.field[cell6a]
			b._select_tower(tower6a)
			b.phase = "fighting"
			b.wave_time = 0.0
			b._activate_selected_active()
			_check(b._dummy_cells.size() > 0, "6-A dummies spawned (%d)" % b._dummy_cells.size())
			_check(b._active_remaining(tower6a.instance_id) > 0.0, "6-A cooldown recorded")
			b._clear_dummies()
			_check(b._dummy_cells.is_empty(), "dummies cleared")
			# H-1 scrapStorm: no bench to consume (Lucky Defense) —
			# the active refuses and spends no cooldown.
			var cell_h1: Vector2i = _place_direct(b, "H-1")
			var tower_h1: Tower = b.field[cell_h1]
			b._select_tower(tower_h1)
			b._on_active_pressed()
			_check(b._active_remaining(tower_h1.instance_id) == 0.0, "H-1 no cooldown spent without a bench tower")
			# Regression: every field tower needs a unique non-zero
			# instance_id, or all actives share one cooldown slot.
			var seen_ids: Dictionary = {}
			var ids_unique: bool = true
			for cell in b.field.keys():
				var iid: int = b.field[cell].instance_id
				if iid == 0 or seen_ids.has(iid):
					ids_unique = false
				seen_ids[iid] = true
			_check(ids_unique, "field towers have unique non-zero instance_ids (%d towers)" % b.field.size())
			# --- Balance pass 2026-11-25: boss every 5 waves, weaker
			# bosses, 강화석 reinforcement, loosened Stage-1 economy ---
			# Economy numbers (loosened, not back to pre-rebalance).
			# (2026-12-03, Ch.71: 마력석 economy removed — the
			# startManaStone / clearBonus keys are gone from balance.)
			_check(not b.data.balance.has("startManaStone"), "startManaStone key removed from balance")
			_check(not b.data.balance.has("clearBonusBase"), "clearBonusBase key removed from balance")
			_check(int(b.data.enemy("e-s1-basic").get("reward", 0)) == 2, "basic kill reward 2 (was 1)")
			_check(int(b.data.enemy("e-s1-tank").get("reward", 0)) == 3, "tank kill reward 3 (was 2)")
			# Boss every 5 waves: stage-1 wave 5 is a boss wave now.
			var w5: Dictionary = b.data.waves_for_stage("stage-1")[4]
			_check(bool(w5.get("isBossWave", false)), "stage-1 wave 5 is a boss wave")
			var w5_boss: bool = false
			for g in w5.get("spawns", []):
				if str(g.get("enemyId", "")) == "e-s1-boss-5":
					w5_boss = true
			_check(w5_boss, "wave 5 spawns e-s1-boss-5")
			var boss_waves_ok: bool = true
			for s in b.data.stages:
				var total: int = int(s.get("totalWaves", 0))
				for w in b.data.waves_for_stage(str(s.get("id", ""))):
					var wi: int = int(w.get("waveIndex", 0))
					if bool(w.get("isBossWave", false)) != (wi % 5 == 0):
						boss_waves_ok = false
					if wi == total and not bool(w.get("isBossWave", false)):
						boss_waves_ok = false
			_check(boss_waves_ok, "every 5th wave is a boss wave in all 10 stages")
			# Bosses weaker: final 1600 -> 900 (x80 -> x45 of normal),
			# mid 540 (x27), armor/magicResist 5 -> 3.
			_check(int(b.data.enemy("e-s1-boss-10").get("hp", 0)) == 900, "final boss hp 900 (was 1600)")
			_check(int(b.data.enemy("e-s1-boss-5").get("hp", 0)) == 540, "mid boss hp 540 (60% of final)")
			_check(int(b.data.enemy("e-s1-boss-10").get("armor", 0)) == 3, "boss armor 3 (was 5)")
			_check(int(b.data.enemy("e-s1-boss-10").get("magicResist", 0)) == 3, "boss magicResist 3 (was 5)")
			_check(int(b.data.enemy("e-s1-boss-5").get("stoneDrop", 0)) == 1, "mid boss drops 1 강화석")
			_check(int(b.data.enemy("e-s1-boss-10").get("stoneDrop", 0)) == 2, "final boss drops 2 강화석")
			_check(int(b.data.enemy("e-s3-boss-10").get("shield", 0)) == 295, "S3 mid boss shield scaled 480 -> 295 (stage factor 1.35^2)")
			# --- Difficulty tuning 2026-11-25 (M5): steeper curve, real
			# per-stage gap. Stage 1 is (nearly) untouched so a new player
			# can still clear it; stages 2+ bake a 1.35^(s-1) factor
			# (capped x6) into base HP, and the wave curve is 1.09.
			# Effective HP = base hp x 1.09^(wave-1) (battle.gd applies
			# only this per-wave factor; no stage multiplier in code).
			# 2026-11-26 rebalance (Ch.33): 1.32 -> 1.09 — the 1.32 curve
			# compounded to 195x across a stage and outgrew tower DPS
			# (S5W18 was unwinnable with 6+ tier-6 towers).
			_check(absf(float(b.data.balance.get("enemyHpScalePerWave", 0.0)) - 1.09) < 0.001, "wave HP factor 1.09 (was 1.32)")
			# Basic-mob base HP rises every stage (20 -> 49 by S4, 144 by S10).
			var basic_hp: Array = []
			for n in range(1, 11):
				basic_hp.append(int(b.data.enemy("e-s%d-basic" % n).get("hp", 0)))
			var hp_mono: bool = true
			for n in range(1, 10):
				if basic_hp[n] < basic_hp[n - 1]:
					hp_mono = false
			_check(hp_mono, "basic HP non-decreasing across stages %s" % str(basic_hp))
			_check(basic_hp[3] == 49, "S4 basic HP 49 (2.45x S1, was 20)")
			_check(basic_hp[9] == 144, "S10 basic HP 144 (7.2x S1, was 24)")
			# Boss armor/magicResist ramp 3 + (s-1)//2; slow resist and
			# speed ramp on later bosses.
			_check(int(b.data.enemy("e-s4-boss-20").get("armor", 0)) == 4, "S4 final boss armor 4 (was 3)")
			_check(int(b.data.enemy("e-s10-boss-30").get("armor", 0)) == 7, "S10 final boss armor 7 (was 3)")
			_check(int(b.data.enemy("e-s10-boss-30").get("magicResist", 0)) == 7, "S10 final boss magicResist 7 (was 3)")
			_check(absf(float(b.data.enemy("e-s4-boss-20").get("slowResist", 0.0)) - 0.25) < 0.001, "S4 boss slowResist 0.25 (was 0)")
			_check(absf(float(b.data.enemy("e-s10-boss-30").get("slowResist", 0.0)) - 0.5) < 0.001, "S10 boss slowResist 0.5 (was 0)")
			_check(absf(float(b.data.enemy("e-s5-boss-20").get("moveSpeed", 0.0)) - 1.0) < 0.001, "S5 boss speed 1.0 (was 0.55 — flood pace, 2026-12-02)")
			_check(absf(float(b.data.enemy("e-s10-boss-30").get("moveSpeed", 0.0)) - 1.0) < 0.001, "S10 boss speed 1.0 (was 0.6 — flood pace, 2026-12-02)")
			# Boss effective-HP spot checks (base x 1.09^(wave-1)).
			# 2026-11-26 rebalance values (1.32 -> 1.09).
			var wave_f: float = float(b.data.balance.get("enemyHpScalePerWave", 1.09))
			var eff_s1w5: float = float(b.data.enemy("e-s1-boss-5").get("hp", 0)) * pow(wave_f, 4.0)
			var eff_s1w10: float = float(b.data.enemy("e-s1-boss-10").get("hp", 0)) * pow(wave_f, 9.0)
			var eff_s4w10: float = float(b.data.enemy("e-s4-boss-10").get("hp", 0)) * pow(wave_f, 9.0)
			var eff_s10w30: float = float(b.data.enemy("e-s10-boss-30").get("hp", 0)) * pow(wave_f, 29.0)
			_check(absf(eff_s1w5 - 762.0) / 762.0 < 0.02, "S1W5 mid boss eff HP ~762 (got %.0f)" % eff_s1w5)
			_check(absf(eff_s1w10 - 1955.0) / 1955.0 < 0.02, "S1W10 final boss eff HP ~1955 (got %.0f)" % eff_s1w10)
			_check(absf(eff_s4w10 - 2886.0) / 2886.0 < 0.02, "S4W10 mid boss eff HP ~2886 (got %.0f)" % eff_s4w10)
			_check(absf(eff_s10w30 - 98595.0) / 98595.0 < 0.02, "S10W30 final boss eff HP ~98595 (got %.0f)" % eff_s10w30)
			_check(eff_s4w10 > eff_s1w10, "S4 mid boss tougher than S1 final boss (%.0f > %.0f)" % [eff_s4w10, eff_s1w10])
			# Killability vs reference builds (time-to-kill at 100% uptime
			# vs the boss's full path walk; towers only need a fraction
			# of the walk in range, so S1/S4 must clear with big margin).
			# 6x 2-A = 6 x 11.0 dmg x 2.15 aspd = 142 DPS (balance patch
			# 2026-12-02: was 13.1 dmg); S1 path 61 cells (pilot map,
			# 16x17 — same length as the old 10x26). Note: the flood
			# boss itself uses the capped scale (x1.19, ~1071 HP),
			# not the full-wave 1955 — the 1955 figure below is the
			# data-math value only.
			var ttk_s1w5: float = eff_s1w5 / 141.9
			var walk_s1w5: float = 61.0 / (0.5 * (1.0 + 4.0 * 0.045))
			_check(ttk_s1w5 < walk_s1w5 * 0.25, "S1W5 boss killable by 6x 2-tier (TTK %.1fs < 25%% of %.0fs walk)" % [ttk_s1w5, walk_s1w5])
			# 6x 3-A = 6 x 15.5 dmg x 3.26 aspd = 303 DPS (balance patch
			# 2026-12-02: was 18.3 dmg); S4 path 60 cells.
			var ttk_s4w10: float = eff_s4w10 / 303.2
			var walk_s4w10: float = 60.0 / (0.5 * (1.0 + 9.0 * 0.045))
			_check(ttk_s4w10 < walk_s4w10 * 0.5, "S4W10 boss killable by 6x 3-tier (TTK %.1fs < 50%% of %.0fs walk)" % [ttk_s4w10, walk_s4w10])
			# S10 final is raw-DPS killable since the 2026-11-26 rebalance
			# (1.32 -> 1.09): a full tier-6 field clears it, and the
			# tier-6 actives are headroom, not a requirement. The old
			# "needs actives, not raw DPS" rule died with the 1.32 curve.
			# 6x 6-A = 6 x 119.2 dmg x 3.45 aspd = 2467 DPS; S10 path 106.
			var ttk_s10w30: float = eff_s10w30 / 2467.4
			var walk_s10w30: float = 106.0 / (0.6 * (1.0 + 29.0 * 0.045))
			_check(ttk_s10w30 < walk_s10w30, "S10W30 final killable by 6x tier-6 raw DPS (TTK %.1fs < %.0fs walk)" % [ttk_s10w30, walk_s10w30])
			# Economy untouched by the tuning: boss reward and stone drops.
			_check(int(b.data.enemy("e-s4-boss-20").get("reward", 0)) == 80, "S4 final boss reward still 80")
			_check(int(b.data.enemy("e-s10-boss-30").get("stoneDrop", 0)) == 2, "S10 final boss stoneDrop still 2 in data (dead field, Ch.71)")
			# Boss kill grants nothing — flood stage: the mid boss
			# does not set the final-boss flag (only the final boss does).
			b._final_boss_dead = false
			b._spawn_enemy("e-s1-boss-5")
			var boss_enemy: Enemy = null
			for e in b.enemies:
				if str(e.def.get("id", "")) == "e-s1-boss-5":
					boss_enemy = e
					break
			_check(boss_enemy != null, "mid boss spawns for stone test")
			boss_enemy.take_direct_damage(999999.0)
			_check(not b._final_boss_dead, "mid boss does not set _final_boss_dead on the flood stage")
			# Enhance-level system REMOVED (2026-12-03, Ch.72, user
			# decision "삭제해줘"): enhance_level var, the
			# _enhance_damage_mult multiplier, the panel 강화 +N
			# suffix and the balance enhance section are all gone.
			# Tower damage now comes only from its def + the lobby
			# skill-tree power track.
			var cell_e: Vector2i = _place_direct(b, "1-A")
			_check(cell_e != Vector2i(-1, -1), "1-A placed for info-panel test")
			var tower_e: Tower = b.field[cell_e]
			b._select_tower(tower_e)
			_check(tower_e.get("enhance_level") == null, "enhance_level var removed (Ch.72)")
			_check(not b.has_method("_enhance_damage_mult"), "enhance mult func removed (Ch.72)")
			_check(not str(b._select_name.text).contains("강화"), "panel name has no 강화 suffix (got '%s')" % str(b._select_name.text))
			var panel_btns: Array = []
			for btn in b._select_panel.find_children("*", "Button", true, false):
				panel_btns.append(str((btn as Button).text))
			_check(panel_btns == ["닫기"], "tower panel has only 닫기 (got %s)" % str(panel_btns))
			# Restore the skill state snapshotted at the start of
			# step 5 (gold was persisted per kill by add_gold, so
			# save the restored values back).
			if gs != null:
				gs.set("skill_unlocked", saved_unlocked)
				gs.set("skill_upgrades", saved_upgrades)
				gs.set("gold", saved_gold)
				gs.set("evolution_stones", saved_evo)
				gs.call("save_game")
			b.gold = saved_gold
			b.evolution_stones = saved_evo
			_busy_snapshot()
			_finish()


## Places the tower with `tower_id` on the first free slot (direct
## test placement: placing_def set without the build list, so no
## capacity check). Returns the cell, or Vector2i(-1, -1).
func _place_direct(b: Battle, tower_id: String) -> Vector2i:
	b.placing_def = b.data.tower(tower_id)
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				if b._place_tower_at(cell):
					return cell
				return Vector2i(-1, -1)
	return Vector2i(-1, -1)


## Every live enemy must stay on the path polyline (the core M1 promise).
## Horizontal (XZ) distance only: flying mobs hover at Y ~1.1 by
## design, and flood lanes spread sideways — a 3D distance would
## flag every flying mob (~1.1-1.22) as "drifted". Tolerance 1.0 =
## max lane 0.85 + corner margin; the Stage-1 pilot's wide lanes
## go to 1.2, so its tolerance is 1.35 (max lane + corner margin).
func _check_path_drift() -> void:
	var pts: Array = _battle.path_world
	var tol: float = 1.35 if bool(_battle.get("_is_flood_stage")) else 1.0
	for e in _battle.enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		var ep: Vector2 = Vector2(e.global_position.x, e.global_position.z)
		var best: float = 1e9
		for i in range(pts.size() - 1):
			var a: Vector2 = Vector2((pts[i] as Vector3).x, (pts[i] as Vector3).z)
			var b: Vector2 = Vector2((pts[i + 1] as Vector3).x, (pts[i + 1] as Vector3).z)
			var ab: Vector2 = b - a
			var t: float = clampf((ep - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var closest: Vector2 = a + ab * t
			best = minf(best, ep.distance_to(closest))
		if best > tol:
			_failures.append("enemy drifted %.2f off path" % best)
			print("[FAIL] enemy drifted %.2f off path" % best)
			return


## Tracks the worst static draw-call estimate seen while waves run.
func _sample_draw_calls() -> void:
	var est: Dictionary = _battle.estimate_draw_calls()
	_max_draw = maxi(_max_draw, int(est["total"]))


## Busy-combat projection: 12 towers on the field + 20 live enemies.
## The M1 pass criterion is <200 draw calls in Stage 1 combat.
func _busy_snapshot() -> void:
	var b: Battle = _battle
	while b.field.size() < 12:
		b.placing_def = b.data.tower("1-A")
		var done: bool = false
		for y in range(b.rows):
			for x in range(b.cols):
				var cell: Vector2i = Vector2i(x, y)
				if b.is_slot_cell(cell) and not b.field.has(cell):
					if b._place_tower_at(cell):
						done = true
						break
			if done:
				break
		b._cancel_placing()
		if not done:
			break
	for i in range(20):
		b._spawn_enemy("e-s1-basic")
	var est: Dictionary = b.estimate_draw_calls()
	print("[drawcalls] busy snapshot (towers=%d enemies=%d): base=%d shadow=%d total~%d" % [b.field.size(), b.enemies.size(), int(est["base"]), int(est["shadow"]), int(est["total"])])
	# Informational only since the Steam switch (2026-11-30):
	# the mobile <200 draw-call ceiling is retired as a gate.
	print("[drawcalls] sampled live max during the flood: %d (informational)" % _max_draw)
