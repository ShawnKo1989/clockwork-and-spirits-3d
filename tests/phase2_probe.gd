extends Node
## PHASE2_PROBE (2026-12-01): Phase 2 mechanics + UI.
## Covers: splash falloff + flying exclusion, zone damage + flying
## exclusion + whole-field zone, summon spawn/cap/cooldown, curse,
## defenseDown, maxHpPct/bossMaxHpPct, execute, self-accel (via data),
## timeStop (not reduced by controlResist), controlResist duration
## reduction, burn stacks (결-36), floater sizes 40/56, info-panel
## stats text, fusion hiding (no recipe in the panel), battle recipe
## book (rows + reveal rule), grade field + grade colors.
## Exits 0 on PHASE2_PROBE_OK, 1 on any failure.

var _battle: Battle = null
var _step: int = 0
var _fails: Array = []
var _checks: int = 0


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if cond:
		print("[PHASE2] ok: %s" % label)
	else:
		_fails.append(label)
		print("[PHASE2] FAIL: %s" % label)


func _ready() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)


func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			_run_all()
			if _fails.is_empty():
				print("PHASE2_PROBE_OK %d checks" % _checks)
				get_tree().quit(0)
			else:
				print("PHASE2_PROBE_FAIL %d/%d checks failed: %s" % [_fails.size(), _checks, ", ".join(_fails)])
				get_tree().quit(1)
			_step = 2


func _new_enemy(pos: Vector3, flying: bool = false) -> Enemy:
	var e := Enemy.new()
	e.def = {"flying": flying}
	e.max_hp = 10000.0
	e.hp = 10000.0
	e.base_speed = 1.0
	e.position = pos
	e.set_process(false) # freeze timers/movement: positions stay put
	_battle.add_child(e)
	_battle.enemies.append(e)
	return e


func _place(tid: String) -> Tower:
	var tdef: Dictionary = _battle.data.tower(tid)
	_battle.bench = [tdef]
	_battle.placing_def = tdef
	for y in range(_battle.rows):
		for x in range(_battle.cols):
			var cell: Vector2i = Vector2i(x, y)
			if _battle.is_slot_cell(cell) and not _battle.field.has(cell):
				if _battle._place_tower_at(cell):
					_battle._cancel_placing()
					return _battle.field[cell] as Tower
	_battle._cancel_placing()
	return null


func _count_labels(node: Node, text: String) -> int:
	var n: int = 0
	if node is Label and (node as Label).text == text:
		n += 1
	for ch in node.get_children():
		n += _count_labels(ch, text)
	return n


## Unrevealed recipe results show the pre-rendered "???" name texture
## (n-unknown-b.png), not a Label — count those TextureRects.
func _count_unknown_textures(node: Node) -> int:
	var n: int = 0
	if node is TextureRect:
		var tex: Texture2D = (node as TextureRect).texture
		if tex != null and "n-unknown" in tex.resource_path:
			n += 1
	for ch in node.get_children():
		n += _count_unknown_textures(ch)
	return n


func _run_all() -> void:
	var data: DataLoader = _battle.data
	# ---- Grades: field on all 51 towers + distribution. ----
	_check(data.towers.size() == 51, "51 towers in data")
	var counts: Dictionary = {}
	var missing_grade: int = 0
	for tid in data.towers.keys():
		var g: String = str(data.towers[tid].get("grade", ""))
		if g == "":
			missing_grade += 1
		counts[g] = int(counts.get(g, 0)) + 1
	_check(missing_grade == 0, "grade field present on all 51 towers (missing=%d)" % missing_grade)
	_check(int(counts.get("커먼", 0)) == 8, "grade 커먼 x8 (got %d)" % int(counts.get("커먼", 0)))
	_check(int(counts.get("노말", 0)) == 11, "grade 노말 x11 (got %d)" % int(counts.get("노말", 0)))
	_check(int(counts.get("레어", 0)) == 10, "grade 레어 x10 (got %d)" % int(counts.get("레어", 0)))
	_check(int(counts.get("슈페리어", 0)) == 9, "grade 슈페리어 x9 (got %d)" % int(counts.get("슈페리어", 0)))
	_check(int(counts.get("유니크", 0)) == 6, "grade 유니크 x6 (got %d)" % int(counts.get("유니크", 0)))
	_check(int(counts.get("에픽", 0)) == 6, "grade 에픽 x6 (got %d)" % int(counts.get("에픽", 0)))
	_check(int(counts.get("레전더리", 0)) == 1, "grade 레전더리 x1 (got %d)" % int(counts.get("레전더리", 0)))
	_check(DesignTokens.grade_name(data.tower("6-A")) == "에픽", "game T6 (6-A) displays as 에픽")
	_check(DesignTokens.grade_name(data.tower("H-4")) == "레전더리", "H-4 displays as 레전더리 (only one)")
	_check(DesignTokens.grade_name(data.tower("H-1")) == "레어", "H-1 displays as 레어")
	_check(DesignTokens.grade_color_for(data.tower("1-A")).to_html(false) == "c0c0c0", "커먼 color #C0C0C0")
	_check(DesignTokens.grade_color_for(data.tower("3-A")).to_html(false) == "4a90e2", "레어 color #4A90E2")
	_check(DesignTokens.grade_color_for(data.tower("6-A")).to_html(false) == "a78bfa", "에픽 color #A78BFA")

	# ---- Info-panel stats text (numbers from towers.json). ----
	var t1e: String = _battle._tower_stats_text(data.tower("1-E"), 0)
	_check("공격력 8.7" in t1e, "1-E stats show damage 8.7: %s" % t1e.replace("\n", " | "))
	_check("적 이동속도 -11.8% (2초)" in t1e, "1-E stats show slow 11.8%/2.0s (NOT 20%%)")
	_check(not ("20%" in t1e), "1-E stats contain no 20%% (user's example was format-only)")
	var t1d: String = _battle._tower_stats_text(data.tower("1-D"), 0)
	_check("장판 초당 2.5" in t1d and "화상 초당 2.7" in t1d and "최대 3중첩" in t1d, "1-D stats show zone 2.5 + burn 2.7 max 3")
	var t2k: String = _battle._tower_stats_text(data.tower("2-K"), 0)
	_check("범위 피해 (반경 2.2칸, 외곽 50%)" in t2k, "2-K stats show splash 2.2")
	_check("저주: 받는 피해 +5.8% (3초)" in t2k, "2-K stats show curse +5.8%%/3s")
	_check("주변 아군 공속 +5.6% (반경 3칸)" in t2k, "2-K stats show aura +5.6%% r3 (not rounded to 6%%)")
	var t6c: String = _battle._tower_stats_text(data.tower("6-C"), 0)
	_check("체력 15% 이하 일반몹 즉사" in t6c, "6-C stats show execute 15%%")
	var t6e: String = _battle._tower_stats_text(data.tower("6-E"), 0)
	_check("상시 적 이속 -60% 오라" in t6e, "6-E stats show slow aura -60%%")
	_check("액티브: 타임 루프 (재사용 45초 · 적 시간정지 1.5초)" in t6e, "6-E stats show timeStop active 1.5s")
	var th5: String = _battle._tower_stats_text(data.tower("H-5"), 0)
	_check("액티브: 어비스 커널 (재사용 45초 · 전장 최대체력 8% 피해)" in th5, "H-5 stats show abyssKernel active 8%% max-HP")
	var t1c: String = _battle._tower_stats_text(data.tower("1-C"), 0)
	_check("주변 아군 공속 +15%" in t1c, "1-C stats show DATA truth +15%% (plan says 7%% — gap, data not changed)")

	# ---- Enemy mechanics, direct Enemy instances. ----
	var e := Enemy.new()
	e.def = {}
	e.max_hp = 10000.0
	e.hp = 10000.0
	e.apply_burn(2.7, 3.0, 3)
	e.apply_burn(2.7, 3.0, 3)
	e.apply_burn(2.7, 3.0, 3)
	_check(e._burn_stacks.size() == 3 and is_equal_approx(e._burn_dps, 8.1), "burn stacks: 3 stacks, total dps 8.1 (결-36)")
	e.apply_burn(2.7, 3.0, 3)
	_check(e._burn_stacks.size() == 3 and is_equal_approx(e._burn_dps, 8.1), "burn stacks: 4th apply refreshes, still 3 stacks")
	e.queue_free()
	# Slow + stun duration reduced by controlResist (결-34).
	var e2 := Enemy.new()
	e2.def = {"controlResist": 0.5, "slowResist": 0.5}
	e2.max_hp = 10000.0
	e2.hp = 10000.0
	var s_unslowed: float = e2.speed_now()
	e2.apply_slow(2.0, 0.118)
	_check(is_equal_approx(e2._slow_time, 1.0) and is_equal_approx(e2._slow_pct, 0.118), "controlResist 0.5 halves slow DURATION (2.0s -> 1.0s), strength kept 11.8%%")
	var s_slowed: float = e2.speed_now()
	_check(s_unslowed > 0.0 and is_equal_approx(s_slowed / s_unslowed, 1.0 - 0.118 * 0.5), "slowResist 0.5 halves slow STRENGTH (11.8%% slow -> 5.9%% effective, ratio 0.941, got %s)" % str(s_slowed / s_unslowed))
	e2.apply_stun(1.0)
	_check(is_equal_approx(e2._stun_time, 0.5), "controlResist 0.5 halves stun duration (1.0s -> 0.5s)")
	e2.queue_free()
	# Curse: next hit takes +5.8%.
	var e3 := Enemy.new()
	e3.def = {}
	e3.max_hp = 10000.0
	e3.hp = 10000.0
	e3.take_damage(100.0, "physical", {"curseTakenDamageUp": 5.8, "curseSeconds": 3.0, "critChance": 0.0}, false)
	_check(is_equal_approx(e3.hp, 9900.0), "curse: first hit un-cursed (hp 9900)")
	e3.take_damage(100.0, "physical", {"critChance": 0.0}, false)
	_check(is_equal_approx(e3.hp, 9794.2), "curse: second hit x1.058 (hp 9794.2, got %s)" % str(e3.hp))
	e3.queue_free()
	# DefenseDown per-tower pct (5-A 36.2%).
	var e4 := Enemy.new()
	e4.def = {}
	e4.max_hp = 10000.0
	e4.hp = 10000.0
	e4.take_damage(100.0, "physical", {"defenseDownPct": 36.2, "defenseDownSeconds": 3.0, "critChance": 0.0}, false)
	e4.take_damage(100.0, "physical", {"critChance": 0.0}, false)
	_check(is_equal_approx(e4.hp, 9763.8), "defenseDown: second hit x1.362 (hp 9763.8, got %s)" % str(e4.hp))
	e4.queue_free()
	# Max-HP% damage: normal 3.9%, boss 1.95% (4-A).
	var e5 := Enemy.new()
	e5.def = {}
	e5.max_hp = 10000.0
	e5.hp = 10000.0
	e5.take_damage(100.0, "physical", {"maxHpPct": 3.9, "bossMaxHpPct": 1.95, "critChance": 0.0}, false)
	_check(is_equal_approx(e5.hp, 9510.0), "maxHpPct: 100 + 390 (hp 9510, got %s)" % str(e5.hp))
	var e5b := Enemy.new()
	e5b.def = {"isBoss": true}
	e5b.max_hp = 10000.0
	e5b.hp = 10000.0
	e5b.take_damage(100.0, "physical", {"maxHpPct": 3.9, "bossMaxHpPct": 1.95, "critChance": 0.0}, false)
	_check(is_equal_approx(e5b.hp, 9705.0), "bossMaxHpPct: 100 + 195 (hp 9705, got %s)" % str(e5b.hp))
	e5.queue_free()
	e5b.queue_free()
	# Execute (6-C): non-boss at <=15% dies; boss does not.
	var e6 := Enemy.new()
	e6.def = {}
	e6.max_hp = 10000.0
	e6.hp = 1400.0
	e6.take_damage(1.0, "physical", {"executeHpPct": 15.0, "critChance": 0.0}, false)
	_check(not e6.alive, "execute: non-boss at 14%% hp dies on hit")
	var e6b := Enemy.new()
	e6b.def = {"isBoss": true}
	e6b.max_hp = 10000.0
	e6b.hp = 1400.0
	e6b.take_damage(1.0, "physical", {"executeHpPct": 15.0, "critChance": 0.0}, false)
	_check(e6b.alive and is_equal_approx(e6b.hp, 1399.0), "execute: boss at 14%% hp does NOT die")
	e6.queue_free()
	e6b.queue_free()
	# Time stop: NOT reduced by controlResist.
	var e7 := Enemy.new()
	e7.def = {"controlResist": 0.65}
	e7.max_hp = 10000.0
	e7.hp = 10000.0
	e7.apply_time_stop(1.5)
	_check(is_equal_approx(e7._time_stop_time, 1.5) and e7.speed_now() == 0.0, "timeStop 1.5s NOT reduced by controlResist 0.65, speed 0")
	e7.queue_free()

	# ---- Floater sizes (40 normal / 56 crit). ----
	var fe := Enemy.new()
	fe.def = {}
	fe.max_hp = 10000.0
	fe.hp = 10000.0
	fe.set_process(false)
	_battle.add_child(fe)
	_battle._spawn_floater(fe, "123", Color.WHITE, false)
	var fl: Dictionary = _battle._floaters[_battle._floaters.size() - 1]
	_check((fl["node"] as Label3D).font_size == 40, "floater normal font_size 40 (was 64)")
	_battle._spawn_floater(fe, "246", Color(1, 0.84, 0), true)
	var fl2: Dictionary = _battle._floaters[_battle._floaters.size() - 1]
	_check((fl2["node"] as Label3D).font_size == 56, "floater crit font_size 56 (was 88)")
	fe.queue_free()

	# ---- Field tower: grade-colored name + fusion hiding. ----
	var tower1a: Tower = _place("1-A")
	_check(tower1a != null, "placed 1-A on the field")
	if tower1a != null:
		var gc: Color = DesignTokens.grade_color_for(data.tower("1-A"))
		var lm: Color = tower1a._label.modulate
		_check(is_equal_approx(lm.r, gc.r) and is_equal_approx(lm.g, gc.g) and is_equal_approx(lm.b, gc.b) and is_equal_approx(lm.a, 0.9), "field tower name label uses grade color (커먼 #C0C0C0, alpha 0.9)")
		_battle.bench = [data.tower("1-G")]
		_battle._select_tower(tower1a)
		_check("공격력 7.7" in _battle._select_stats.text, "info panel shows 1-A stats via helper")
		var fusion_btns: Array = []
		for ch in _battle._fusion_box.get_children():
			if ch is Button:
				fusion_btns.append(ch)
		_check(fusion_btns.size() >= 2, "fusion buttons for 1-A: 2-A + 2-J (got %d)" % fusion_btns.size())
		var hidden_ok: bool = true
		var found_2j: bool = false
		for b in fusion_btns:
			var t: String = (b as Button).text
			if "(" in t or "강철 톱니" in t or "녹슨 태엽" in t:
				hidden_ok = false
			if t == "융합 → 톱니 분쇄기":
				found_2j = true
		_check(hidden_ok, "fusion buttons show NO recipe/ingredients (no parentheses, no ingredient names)")
		_check(found_2j, "2-J fusion button reads exactly '융합 → 톱니 분쇄기' (1-G in bench, available)")

	# ---- Battle recipe book. ----
	_battle.discovered_recipes["2-J"] = true
	_check(not _battle._recipe_panel.visible, "recipe book hidden before opening")
	_battle._open_battle_recipe_book()
	_check(_battle._recipe_panel.visible, "recipe book opens from 조합식 button")
	var expected_rows: int = 0
	for r in data.recipes:
		if str(data.tower(str(r.get("resultId", ""))).get("status", "")) != "proposed":
			expected_rows += 1
	_check(_battle._recipe_vbox.get_child_count() == expected_rows, "recipe book rows = %d non-proposed recipes (got %d)" % [expected_rows, _battle._recipe_vbox.get_child_count()])
	_check(_count_unknown_textures(_battle._recipe_vbox) == expected_rows - 1, "reveal rule: only discovered 2-J shown, rest '???' texture (%d of %d)" % [_count_unknown_textures(_battle._recipe_vbox), expected_rows])
	_battle._recipe_panel.visible = false

	# ---- Splash: linear falloff 100%->50%, flying excluded, primary excluded. ----
	var splash_def: Dictionary = {"splashRadius": 1.8, "damageType": "physical", "critChance": 0.0, "statusEffects": []}
	var sp_primary: Enemy = _new_enemy(Vector3(0, 0, 0))
	var sp_near: Enemy = _new_enemy(Vector3(2, 0, 0)) # 1 cell inside r1.8
	var sp_far: Enemy = _new_enemy(Vector3(5, 0, 0)) # 2.5 cells outside
	var sp_fly: Enemy = _new_enemy(Vector3(2, 0, 2), true) # 1.41 cells, flying
	_battle._fire_splash(Vector3.ZERO, splash_def, 100.0, sp_primary)
	_check(absf(sp_near.hp - (10000.0 - 100.0 * (1.0 - 0.5 * (1.0 / 1.8)))) < 0.01, "splash falloff: 1-cell target takes ~72.2 (hp %s)" % str(sp_near.hp))
	_check(is_equal_approx(sp_far.hp, 10000.0), "splash: 2.5-cell target untouched")
	_check(is_equal_approx(sp_fly.hp, 10000.0), "splash: flying target excluded")
	_check(is_equal_approx(sp_primary.hp, 10000.0), "splash: primary (exclude) untouched")

	# ---- Zone: ground DoT, flying excluded, whole-field when no radius. ----
	var zone_def: Dictionary = {"zoneDps": 10.0, "zoneSeconds": 2.0, "zoneRadius": 2.0, "damageType": "fire", "slowPct": 0.0}
	_battle._maybe_spawn_zone(Vector3.ZERO, zone_def)
	_check(_battle._zones.size() == 1 and not bool(_battle._zones[0].get("whole_field", true)), "zone spawned with radius 2.0 (not whole-field)")
	_battle._tick_zones(0.5)
	_check(absf(sp_near.hp - (10000.0 - 100.0 * (1.0 - 0.5 * (1.0 / 1.8)) - 5.0)) < 0.01, "zone: inside ground target takes 5 dps*0.5s (hp %s)" % str(sp_near.hp))
	_check(is_equal_approx(sp_far.hp, 10000.0), "zone: outside target untouched")
	_check(is_equal_approx(sp_fly.hp, 10000.0), "zone: flying target excluded")
	_battle._maybe_spawn_zone(Vector3.ZERO, {"zoneDps": 10.0, "zoneSeconds": 2.0, "damageType": "fire", "slowPct": 0.0})
	_check(bool(_battle._zones[1].get("whole_field", false)), "zone without radius = whole-field")
	_battle._tick_zones(0.5)
	_check(is_equal_approx(sp_far.hp, 9995.0), "whole-field zone: far ground target takes damage (hp %s)" % str(sp_far.hp))
	_check(is_equal_approx(sp_fly.hp, 10000.0), "whole-field zone: flying still excluded")

	# ---- Summon: spawn, cooldown, cap 2 (3-F). ----
	var tower3f: Tower = _place("3-F")
	_check(tower3f != null, "placed 3-F on the field")
	if tower3f != null:
		_battle._summon_cooldowns.clear()
		_battle._chasers.clear()
		_battle._try_summon(tower3f)
		_check(_battle._chasers.size() == 1, "summon: first call spawns 1 chaser")
		_battle._try_summon(tower3f)
		_check(_battle._chasers.size() == 1, "summon: immediate second call blocked by cooldown (10.2s)")
		_battle._summon_cooldowns.clear()
		_battle._try_summon(tower3f)
		_check(_battle._chasers.size() == 2, "summon: after cooldown, second chaser spawns")
		_battle._summon_cooldowns.clear()
		_battle._try_summon(tower3f)
		_check(_battle._chasers.size() == 2, "summon: cap 2 enforced (summonMax)")
		_check(is_equal_approx(float(_battle._chasers[0].get("time_left", 0.0)), 6.0), "summon: chaser lifetime 6.0s")
