extends Node
## Headless smoke test for M0/M1.
## Run: godot --headless --path <project> res://tests/smoke_test.tscn
## Checks: data loads + validates, Stage 1 path is continuous,
## the battle scene instantiates, towers can be summoned/placed,
## wave 1 spawns and clears in fast-forward, no crash.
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
	_check(data.towers.size() == 51, "51 towers (got %d)" % data.towers.size())
	_check(data.enemies.size() == 121, "121 enemies (got %d)" % data.enemies.size())
	_check(data.waves.size() == 220, "220 waves (got %d)" % data.waves.size())
	_check(data.stages.size() == 10, "10 stages (got %d)" % data.stages.size())
	var errors: Array = data.validate()
	_check(errors.is_empty(), "data validation clean: %s" % str(errors))

	var stage1: Dictionary = data.stage("stage-1")
	_check(int(stage1.get("cols", 0)) == 13 and int(stage1.get("rows", 0)) == 10, "stage 1 grid 13x10")
	var cells: Array = DataLoader._stage_path_cells(stage1)
	_check(cells.size() == 49, "stage 1 path length 49 (got %d)" % cells.size())
	_check(int(cells[0][0]) == 0 and int(cells[0][1]) == 1, "stage 1 path starts at entrance [0,1]")
	_check(int(cells[cells.size() - 1][0]) == int(stage1.get("core", [0, 0])[0]) and int(cells[cells.size() - 1][1]) == int(stage1.get("core", [0, 0])[1]), "stage 1 path ends at core")

	var t1: Array = data.tier1_ids()
	_check(t1.size() == 8, "8 tier-1 towers (got %d)" % t1.size())
	var recipes: Array = data.recipes_with_ingredient("1-A")
	_check(recipes.size() >= 3, "1-A has fusion recipes (got %d)" % recipes.size())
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
			_check(_battle.path_world.size() == 49, "battle path waypoints 49 (got %d)" % _battle.path_world.size())
			_check(_battle.field.is_empty(), "field starts empty")
			_check(_battle.mana == 105, "start mana 105 (got %d)" % _battle.mana)
			_check(_battle.lives == 20, "start lives 20 (got %d)" % _battle.lives)
			var sim: Dictionary = _battle.debug_simulate()
			_check(int(sim["field"]) >= 1, "towers placed (got %d)" % int(sim["field"]))
			_check(int(sim["mana"]) < 105, "mana spent on summons (now %d)" % int(sim["mana"]))
			_check(_battle.phase == "prep", "phase is prep before wave start")
			_battle.start_wave(0)
			_check(_battle.phase == "fighting", "wave 1 started")
			_check(_battle.wave_index == 1, "wave index 1")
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
				_check(_battle.phase == "prep", "wave 1 cleared, back to prep (phase=%s, wave=%d, lives=%d, kills=%d)" % [_battle.phase, _battle.wave_index, _battle.lives, _battle.kills])
				_check(_battle.kills > 0, "enemies killed in wave 1 (got %d)" % _battle.kills)
				_check(_battle.lives == 20, "no lives lost in wave 1 (lives=%d)" % _battle.lives)
				_step = 3
			elif _frames > 60 * 180:
				Engine.time_scale = 1.0
				_check(false, "wave 1 did not finish in 180s of frames (phase=%s, enemies=%d, lives=%d)" % [_battle.phase, _battle.enemies.size(), _battle.lives])
				_finish()
		3:
			# Fusion: force two 1-A towers into the bench, place them,
			# fuse the first into 2-A in place.
			var b: Battle = _battle
			b.bench.append(b.data.tower("1-A"))
			b.bench.append(b.data.tower("1-A"))
			var placed: Array = []
			for i in range(2):
				b.placing_def = b.bench[b.bench.size() - 1]
				var done: bool = false
				for y in range(b.rows):
					for x in range(b.cols):
						var cell: Vector2i = Vector2i(x, y)
						if b.is_slot_cell(cell) and not b.field.has(cell):
							if b._place_tower_at(cell):
								placed.append(cell)
								done = true
								break
					if done:
						break
				b._cancel_placing()
			_check(placed.size() == 2, "two 1-A towers placed for fusion (got %d)" % placed.size())
			var anchor: Tower = b.field[placed[0]]
			b._select_tower(anchor)
			var recipe_2a: Dictionary = {}
			for r in b.data.recipes_with_ingredient("1-A"):
				if str(r.get("resultId", "")) == "2-A":
					recipe_2a = r
					break
			_check(not recipe_2a.is_empty(), "2-A recipe found")
			b._fuse_selected(recipe_2a)
			_check(str(b.field[placed[0]].def.get("id", "")) == "2-A", "anchor upgraded in place to 2-A (got %s)" % str(b.field[placed[0]].def.get("id", "")))
			_check(b.field.size() >= 4, "fusion consumed the partner (field=%d)" % b.field.size())
			# Wave 2 (fast enemies with dodge) must also clear.
			b.start_wave(0)
			_check(b.phase == "fighting", "wave 2 started")
			Engine.time_scale = 8.0
			_frames = 0
			_step = 4
		4:
			_frames += 1
			if _frames % 30 == 0:
				_check_path_drift()
				_sample_draw_calls()
			if _battle.phase != "fighting":
				Engine.time_scale = 1.0
				_check(_battle.wave_index == 2, "wave 2 cleared (wave=%d, lives=%d, kills=%d)" % [_battle.wave_index, _battle.lives, _battle.kills])
				_check(_battle.lives == 20, "no lives lost through wave 2 (lives=%d)" % _battle.lives)
				_check(_max_draw < 200, "sampled live draw calls < 200 (max %d)" % _max_draw)
				_step = 5
			elif _frames > 60 * 180:
				Engine.time_scale = 1.0
				_check(false, "wave 2 did not finish (phase=%s, enemies=%d, lives=%d)" % [_battle.phase, _battle.enemies.size(), _battle.lives])
				_finish()
		5:
			# --- M2: combat systems (deterministic unit checks) ---
			var b: Battle = _battle
			# Tower data: all 51 have combat stats; proposed excluded.
			var all_stats: bool = true
			for tid in b.data.towers.keys():
				var td: Dictionary = b.data.tower(tid)
				if not td.has("damage") or not td.has("attackSpeed") or not td.has("range"):
					all_stats = false
			_check(all_stats, "all 51 towers have damage/attackSpeed/range")
			_check(str(b.data.tower("3-G").get("status", "")) == "proposed", "3-G stays proposed")
			var has_proposed_recipe: bool = false
			for r in b.data.recipes_with_ingredient("1-A"):
				if str(b.data.tower(str(r.get("resultId", ""))).get("status", "")) == "proposed":
					has_proposed_recipe = true
			_check(not has_proposed_recipe, "no proposed result in fusion panel")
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
			# Well odds sum to exactly 1.00; bets fixed 10/30/50.
			# (JSON numbers arrive as floats — normalize before comparing.)
			var well: Dictionary = b.data.balance.get("well", {})
			var odds: float = float(well.get("jackpot", 0)) + float(well.get("big", 0)) + float(well.get("small", 0)) + float(well.get("miss", 0))
			_check(absf(odds - 1.0) < 0.001, "well odds sum 1.00 (got %.2f)" % odds)
			var bets_int: Array = []
			for bet_v in well.get("bets", []):
				bets_int.append(int(bet_v))
			_check(bets_int == [10, 30, 50], "well bets fixed 10/30/50 (got %s)" % str(bets_int))
			# Merchant exchange: 20 mana -> 1 ether and back, limit 3.
			b.merchant_available = true
			b.merchant_purchases = 0
			b.mana = 100
			b.ether = 0
			b._on_merchant_exchange_ether(1)
			_check(b.ether == 1 and b.mana == 80, "merchant 20 mana -> 1 ether (mana=%d ether=%d)" % [b.mana, b.ether])
			b._on_merchant_exchange_mana(1)
			_check(b.ether == 0 and b.mana == 100, "merchant 1 ether -> 20 mana (mana=%d ether=%d)" % [b.mana, b.ether])
			b.merchant_purchases = 3
			b._on_merchant_exchange_ether(1)
			_check(b.mana == 100 and b.ether == 0, "merchant purchase limit 3 enforced")
			# Well bet: payout must be one of the four legal outcomes.
			b.mana = 100
			b._on_well_bet(10)
			_check(b.mana == 90 or b.mana == 110 or b.mana == 120 or b.mana == 160, "well bet 10 -> legal payout (mana=%d)" % b.mana)
			# 6-A active: dummies spawn in empty slots, cooldown recorded.
			b.bench.append(b.data.tower("6-A"))
			var cell6a: Vector2i = _place_bench_tower(b, "6-A")
			_check(cell6a != Vector2i(-1, -1), "6-A placed for active test")
			var tower6a: Tower = b.field[cell6a]
			b._select_tower(tower6a)
			b.phase = "fighting"
			b.wave_time = 0.0
			b._activate_selected_active(-1)
			_check(b._dummy_cells.size() > 0, "6-A dummies spawned (%d)" % b._dummy_cells.size())
			_check(b._active_remaining(tower6a.instance_id) > 0.0, "6-A cooldown recorded")
			b._clear_dummies()
			_check(b._dummy_cells.is_empty(), "dummies cleared")
			# H-1 picker: with >1 bench tower the picker opens and no
			# cooldown is spent without a choice.
			b.bench.append(b.data.tower("H-1"))
			var cell_h1: Vector2i = _place_bench_tower(b, "H-1")
			var tower_h1: Tower = b.field[cell_h1]
			b.bench.append(b.data.tower("1-A"))
			b.bench.append(b.data.tower("1-B"))
			b._select_tower(tower_h1)
			b._on_active_pressed()
			_check(b._scrap_panel.visible, "H-1 opens bench picker with >1 bench tower")
			_check(b._active_remaining(tower_h1.instance_id) == 0.0, "H-1 no cooldown spent without a choice")
			b._scrap_panel.visible = false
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
			# --- 3D NPCs: well (permanent, always usable) + merchant (slides) ---
			_check(b._well_node != null and b._well_node.visible, "well 3D object exists in the map")
			_check(b._well_panel != null and not b._well_panel.visible, "well panel starts closed (never auto-opens)")
			# Click the well (project its world pos to screen, feed _on_click).
			var well_screen: Vector2 = b.camera.unproject_position(b._well_pos)
			b._on_click(well_screen)
			_check(b._well_panel.visible, "clicking the well opens the betting panel")
			b._on_click(well_screen)
			_check(not b._well_panel.visible, "clicking the well again closes the panel")
			# Well usable during combat too (not prep-gated, never pauses).
			b.phase = "fighting"
			b.mana = 100
			b._on_well_bet(10)
			_check(b.mana == 90 or b.mana == 110 or b.mana == 120 or b.mana == 160, "well bet works during combat (mana=%d)" % b.mana)
			b.phase = "prep"
			# Merchant: force appearance (threshold 1 always rolls >= 1).
			b.merchant_threshold = 1
			b._roll_merchant()
			_check(b.merchant_available, "merchant roll with threshold 1 appears")
			_check(b._merchant_state == 1, "merchant starts sliding in (state=%d)" % b._merchant_state)
			_check(b._merchant_panel != null and not b._merchant_panel.visible, "merchant panel does NOT auto-open on arrival")
			_check(b.sound.has_stream("merchant_laugh"), "merchant laugh SFX loaded")
			b._tick_merchant(2.0)
			_check(b._merchant_state == 2, "merchant slide-in completes (state=%d)" % b._merchant_state)
			var merch_screen: Vector2 = b.camera.unproject_position(b._merchant_root.position)
			b._on_click(merch_screen)
			_check(b._merchant_panel.visible, "clicking the merchant opens the shop")
			b._merchant_panel.visible = false
			# Merchant leaves (slides out) when the next wave starts.
			b.start_wave(0)
			_check(b._merchant_state == 3, "merchant slides out on wave start (state=%d)" % b._merchant_state)
			b._tick_merchant(2.0)
			_check(b._merchant_state == 0 and not b._merchant_root.visible, "merchant gone after slide-out")
			# --- Balance pass 2026-11-25: boss every 5 waves, weaker
			# bosses, 강화석 reinforcement, loosened Stage-1 economy ---
			# Economy numbers (loosened, not back to pre-rebalance).
			_check(int(b.data.balance.get("startManaStone", 0)) == 105, "start mana 105 in balance")
			_check(int(b.data.balance.get("clearBonusBase", 0)) == 18, "clear bonus base 18 in balance")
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
			_check(absf(float(b.data.enemy("e-s5-boss-20").get("moveSpeed", 0.0)) - 0.55) < 0.001, "S5 boss speed 0.55 (was 0.5)")
			_check(absf(float(b.data.enemy("e-s10-boss-30").get("moveSpeed", 0.0)) - 0.6) < 0.001, "S10 boss speed 0.6 (was 0.5)")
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
			# 6x 2-A = 6 x 14 dmg x 3.0 aspd = 252 DPS; S1 path 49 cells.
			var ttk_s1w5: float = eff_s1w5 / 252.0
			var walk_s1w5: float = 49.0 / (0.5 * (1.0 + 4.0 * 0.045))
			_check(ttk_s1w5 < walk_s1w5 * 0.25, "S1W5 boss killable by 6x 2-tier (TTK %.1fs < 25%% of %.0fs walk)" % [ttk_s1w5, walk_s1w5])
			# 6x 3-A = 6 x 42 dmg x 3.5 aspd = 882 DPS; S4 path 60 cells.
			var ttk_s4w10: float = eff_s4w10 / 882.0
			var walk_s4w10: float = 60.0 / (0.5 * (1.0 + 9.0 * 0.045))
			_check(ttk_s4w10 < walk_s4w10 * 0.5, "S4W10 boss killable by 6x 3-tier (TTK %.1fs < 50%% of %.0fs walk)" % [ttk_s4w10, walk_s4w10])
			# S10 final is raw-DPS killable since the 2026-11-26 rebalance
			# (1.32 -> 1.09): a full tier-6 field clears it, and the
			# tier-6 actives are headroom, not a requirement. The old
			# "needs actives, not raw DPS" rule died with the 1.32 curve.
			# 6x 6-A = 6 x 1500 dmg x 1.2 aspd = 10800 DPS; S10 path 106.
			var ttk_s10w30: float = eff_s10w30 / 10800.0
			var walk_s10w30: float = 106.0 / (0.6 * (1.0 + 29.0 * 0.045))
			_check(ttk_s10w30 < walk_s10w30, "S10W30 final killable by 6x tier-6 raw DPS (TTK %.1fs < %.0fs walk)" % [ttk_s10w30, walk_s10w30])
			# Economy untouched by the tuning: boss reward and stone drops.
			_check(int(b.data.enemy("e-s4-boss-20").get("reward", 0)) == 80, "S4 final boss reward still 80")
			_check(int(b.data.enemy("e-s10-boss-30").get("stoneDrop", 0)) == 2, "S10 final boss still drops 2 강화석")
			# Boss kill drops 강화석 (mid boss 1 stone).
			b.enhance_stones = 0
			b._spawn_enemy("e-s1-boss-5")
			var boss_enemy: Enemy = null
			for e in b.enemies:
				if str(e.def.get("id", "")) == "e-s1-boss-5":
					boss_enemy = e
					break
			_check(boss_enemy != null, "mid boss spawns for stone test")
			boss_enemy.take_direct_damage(999999.0)
			_check(b.enhance_stones == 1, "boss kill grants 1 강화석 (got %d)" % b.enhance_stones)
			# Reinforcement: 1 stone = +1 level (+10% damage, max +5).
			b.bench.append(b.data.tower("1-A"))
			var cell_e: Vector2i = _place_bench_tower(b, "1-A")
			_check(cell_e != Vector2i(-1, -1), "1-A placed for enhance test")
			var tower_e: Tower = b.field[cell_e]
			b._select_tower(tower_e)
			b.enhance_stones = 2
			b._on_enhance_pressed()
			_check(tower_e.enhance_level == 1 and b.enhance_stones == 1, "enhance +1 costs 1 stone (lv=%d stones=%d)" % [tower_e.enhance_level, b.enhance_stones])
			b._on_enhance_pressed()
			_check(tower_e.enhance_level == 2 and b.enhance_stones == 0, "enhance +2, stones spent (lv=%d stones=%d)" % [tower_e.enhance_level, b.enhance_stones])
			b._on_enhance_pressed()
			_check(tower_e.enhance_level == 2, "no enhance without a stone (lv=%d)" % tower_e.enhance_level)
			_check(absf(b._enhance_damage_mult(tower_e) - 1.2) < 0.001, "enhance +2 = x1.2 damage (got %.2f)" % b._enhance_damage_mult(tower_e))
			_check(str(b._select_name.text).contains("강화 +2"), "panel shows 강화 +2 (got '%s')" % str(b._select_name.text))
			# Fusion keeps the HIGHER reinforcement level of the two.
			b.bench.append(b.data.tower("1-A"))
			var cell_p: Vector2i = _place_bench_tower(b, "1-A")
			_check(cell_p != Vector2i(-1, -1), "partner 1-A placed for fusion-keep test")
			b.field[cell_p].enhance_level = 1
			b._select_tower(tower_e)
			var recipe_2a2: Dictionary = {}
			for r in b.data.recipes_with_ingredient("1-A"):
				if str(r.get("resultId", "")) == "2-A":
					recipe_2a2 = r
					break
			b._fuse_selected(recipe_2a2)
			_check(str(b.field[cell_e].def.get("id", "")) == "2-A", "fusion to 2-A for keep test")
			_check(int(b.field[cell_e].enhance_level) == 2, "fusion keeps higher enhance level (got %d, anchor 2 vs partner 1)" % int(b.field[cell_e].enhance_level))
			# Boss scroll triggers on the next boss wave (wave 5, not 10).
			b.wave_index = 4
			b.phase = "prep"
			b.boss_scrolls = 1
			b.start_wave(0)
			var scroll_bosses: int = 0
			for ev in b.spawn_events:
				if str(ev.get("enemyId", "")) == "e-s1-boss-5":
					scroll_bosses += 1
			_check(b.wave_index == 5 and scroll_bosses == 2, "scroll adds a 2nd boss at wave 5 (spawn entries=%d)" % scroll_bosses)
			_check(b.boss_scrolls == 0, "scroll consumed (left %d)" % b.boss_scrolls)
			_busy_snapshot()
			_finish()


## Places the bench tower with `tower_id` on the first free slot.
## Returns the cell, or Vector2i(-1, -1) if it could not be placed.
func _place_bench_tower(b: Battle, tower_id: String) -> Vector2i:
	for i in range(b.bench.size()):
		if str(b.bench[i].get("id", "")) == tower_id:
			b.placing_def = b.bench[i]
			break
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				if b._place_tower_at(cell):
					return cell
				return Vector2i(-1, -1)
	return Vector2i(-1, -1)


## Every live enemy must stay on the path polyline (the core M1 promise).
func _check_path_drift() -> void:
	var pts: Array = _battle.path_world
	for e in _battle.enemies:
		if not is_instance_valid(e) or not e.alive:
			continue
		var best: float = 1e9
		for i in range(pts.size() - 1):
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var ab: Vector3 = b - a
			var t: float = clampf((e.global_position - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var closest: Vector3 = a + ab * t
			best = minf(best, e.global_position.distance_to(closest))
		if best > 1.0:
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
		b.bench.append(b.data.tower("1-A"))
		b.placing_def = b.bench[b.bench.size() - 1]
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
	_check(int(est["total"]) < 200, "busy-scene estimate < 200 (got %d)" % int(est["total"]))
	print("[drawcalls] sampled live max during waves 1-2: %d" % _max_draw)
