extends Node
## 2-K curse radius split + element-colored hit flash verification
## (2026-12-04, Ch.83).
## Run headless:
##   ~/godot/godot --headless --path <project> res://tests/curse_flash_verify.tscn
## User: "추천대로 둘 다 해줘 (저주 4칸 복원 + 플래시 속성색)"
## Task 1 — 2-K curse radius split (curse 4 tiles, buff stays 3x3):
##   81장 put the buff AND the curse on the same auraRadius, so the
##   buff 3x3 shrink also shrank the curse to 3x3. The user had
##   decided "저주 범위 4칸 그대로" — so the curse gets its own
##   curseRadius 4.0 while the buff stays auraRadius 1.0 (3x3).
##   Curse pulse uses curseRadius (Chebyshev, square, like Ch.81);
##   buff judgment still uses auraRadius. Info text shows both:
##   curse "반경 4칸", buff "반경 1칸".
## Task 2 — hit flash in the damage element's color, not white:
##   The shared white flash material made every hit (and every
##   zone-DoT tick on every mob in the zone) flash white — the
##   "하얀 덩어리" the user saw. Flash is now per-element, same
##   saturated colors as the projectiles (Ch.82): fire #FF7A29,
##   frost #6EC6FF, spark #FFD83D, physical #C9CDD6. Duration
##   (0.12s) and emission energy (1.4) are unchanged.
## Prints CURSE_FLASH_OK / FAIL. The GameState save is snapshotted
## and restored on exit.

const SAVE_PATH := "user://save.json"
const TOWERS_JSON := "res://data/towers.json"

var _gs: Node = null
var _snap_text: String = ""
var _snap_had_file: bool = false
var _failures: Array = []
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[curse-flash] PASS: ", label)
	else:
		_failures.append(label)
		print("[curse-flash] FAIL: ", label)


func _col_close(a: Color, b: Color, tol: float = 0.03) -> bool:
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("CURSE_FLASH_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap_had_file = FileAccess.file_exists(SAVE_PATH)
	if _snap_had_file:
		_snap_text = FileAccess.get_file_as_string(SAVE_PATH)

	# --- Data checks (Task 1, towers.json as loaded by the game) ---
	var text: String = FileAccess.get_file_as_string(TOWERS_JSON)
	var parsed: Variant = JSON.parse_string(text)
	_check(parsed is Dictionary, "towers.json parses as a Dictionary")
	if not (parsed is Dictionary):
		_finish()
		return
	var towers: Array = (parsed as Dictionary).get("towers", [])
	_check(towers.size() == 59, "towers.json still has 59 towers (got %d)" % towers.size())
	var by_id: Dictionary = {}
	for tw in towers:
		by_id[str(tw.get("id", ""))] = tw
	var k2: Dictionary = by_id.get("2-K", {})
	_check(is_equal_approx(float(k2.get("curseRadius", -1.0)), 4.0), "2-K curseRadius is 4.0 (got %s)" % str(k2.get("curseRadius", "?")))
	_check(is_equal_approx(float(k2.get("auraRadius", -1.0)), 1.0), "2-K auraRadius stays 1.0 (buff 3x3, got %s)" % str(k2.get("auraRadius", "?")))
	_check(is_equal_approx(float(k2.get("buffAttackSpeed", -1.0)), 0.056), "2-K buffAttackSpeed stays 0.056")
	_check(is_equal_approx(float(k2.get("curseTakenDamageUp", -1.0)), 5.8), "2-K curseTakenDamageUp stays 5.8")
	_check(is_equal_approx(float(k2.get("curseSeconds", -1.0)), 3.0), "2-K curseSeconds stays 3.0")
	_check(is_equal_approx(float(k2.get("damage", -1.0)), 0.0), "2-K damage stays 0 (aura curse tower)")
	for tid in ["1-C", "2-G", "3-E"]:
		var tw: Dictionary = by_id.get(tid, {})
		_check(is_equal_approx(float(tw.get("auraRadius", -1.0)), 1.0), "%s auraRadius stays 1.0 (buff 3x3)" % tid)
	_check(not by_id.get("1-C", {}).has("curseRadius"), "1-C has no curseRadius (only 2-K)")
	_check(not by_id.get("2-G", {}).has("curseRadius"), "2-G has no curseRadius (only 2-K)")

	# --- Flash colors (Task 2, static material cache) ---
	_check(_col_close(DesignTokens.element_color("fire"), Color(1.0, 0.478, 0.161)), "element_color fire is #FF7A29")
	_check(_col_close(DesignTokens.element_color("frost"), Color(0.431, 0.776, 1.0)), "element_color frost is #6EC6FF")
	_check(_col_close(DesignTokens.element_color("spark"), Color(1.0, 0.847, 0.239)), "element_color spark is #FFD83D")
	_check(_col_close(DesignTokens.element_color("physical"), Color(0.788, 0.804, 0.839)), "element_color physical is #C9CDD6")
	var fm_fire: StandardMaterial3D = Enemy._flash_mat("fire")
	var fm_frost: StandardMaterial3D = Enemy._flash_mat("frost")
	var fm_spark: StandardMaterial3D = Enemy._flash_mat("spark")
	var fm_phys: StandardMaterial3D = Enemy._flash_mat("physical")
	_check(_col_close(fm_fire.albedo_color, Color(1.0, 0.478, 0.161)), "fire flash albedo is orange #FF7A29 (got %s)" % str(fm_fire.albedo_color))
	_check(_col_close(fm_fire.emission, Color(1.0, 0.478, 0.161)), "fire flash emission is orange #FF7A29")
	_check(_col_close(fm_frost.albedo_color, Color(0.431, 0.776, 1.0)), "frost flash albedo is blue #6EC6FF (got %s)" % str(fm_frost.albedo_color))
	_check(_col_close(fm_spark.albedo_color, Color(1.0, 0.847, 0.239)), "spark flash albedo is yellow #FFD83D (got %s)" % str(fm_spark.albedo_color))
	_check(_col_close(fm_phys.albedo_color, Color(0.788, 0.804, 0.839)), "physical flash albedo is gray #C9CDD6 (got %s)" % str(fm_phys.albedo_color))
	_check(is_equal_approx(fm_fire.emission_energy_multiplier, 1.4), "flash emission energy stays 1.4 (got %.2f)" % fm_fire.emission_energy_multiplier)
	_check(fm_fire != fm_frost and fm_frost != fm_spark and fm_spark != fm_phys, "each element has its own flash material (not one shared white)")
	_check(Enemy._flash_mat("fire") == fm_fire, "flash materials are cached per element")

	# --- GameState: unlock the towers used below BEFORE the battle loads ---
	_gs.skill_unlocked = {"1-A": true, "1-B": true, "2-K": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 20000
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"

	# --- In-game checks (real Stage-1 battle) ---
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		_failures.append("main scene failed to load")
		_finish()
		return
	_battle = packed.instantiate() as Battle
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	_run_battle_checks(by_id)
	_finish()


func _run_battle_checks(by_id: Dictionary) -> void:
	var b: Battle = _battle
	var k2: Dictionary = by_id.get("2-K", {})
	# --- Task 1: curse pulse uses curseRadius 4 (Chebyshev) ---
	var base: Vector2i = _first_free_slot(b)
	_check(base != Vector2i(-1, -1), "a free slot exists for 2-K")
	if base == Vector2i(-1, -1):
		return
	b._on_build_card_pressed("2-K")
	if not b._place_tower_at(base):
		_check(false, "2-K placed at base %s" % str(base))
		return
	_check(true, "2-K placed at base %s" % str(base))
	var altar: Tower = b.field.get(base, null)
	_check(altar != null, "placed 2-K is on the field")
	if altar == null:
		return
	# Buff still 3x3: a 1-A at Chebyshev 1 is buffed, at Chebyshev 2 not.
	var slot_in: Vector2i = Vector2i(-1, -1)
	var slot_out: Vector2i = Vector2i(-1, -1)
	for y in range(b.rows):
		for x in range(b.cols):
			var c: Vector2i = Vector2i(x, y)
			if not b.is_slot_cell(c) or b.field.has(c):
				continue
			var cheb: int = maxi(absi(c.x - base.x), absi(c.y - base.y))
			if cheb == 1 and slot_in == Vector2i(-1, -1):
				slot_in = c
			elif cheb == 2 and slot_out == Vector2i(-1, -1):
				slot_out = c
	_check(slot_in != Vector2i(-1, -1), "a slot at Chebyshev 1 from 2-K exists")
	_check(slot_out != Vector2i(-1, -1), "a slot at Chebyshev 2 from 2-K exists")
	if slot_in == Vector2i(-1, -1) or slot_out == Vector2i(-1, -1):
		return
	b._on_build_card_pressed("1-A")
	if not b._place_tower_at(slot_in):
		_check(false, "1-A placed at Chebyshev 1 (%s)" % str(slot_in))
		return
	var t_in: Tower = b.field.get(slot_in, null)
	# Second buff-test tower must be a different id: 1-A's base
	# capacity is 1 unit with no upgrades, so a second 1-A cannot
	# be placed. 1-B is also T1 and unlocked for this probe.
	b._on_build_card_pressed("1-B")
	if not b._place_tower_at(slot_out):
		_check(false, "1-B placed at Chebyshev 2 (%s)" % str(slot_out))
		return
	var t_out: Tower = b.field.get(slot_out, null)
	var m_in: Vector2 = b._support_multipliers(t_in)
	_check(is_equal_approx(m_in.x, 1.056), "tower at Chebyshev 1 from 2-K is buffed (aspd 1.056, got %.3f)" % m_in.x)
	var m_out: Vector2 = b._support_multipliers(t_out)
	_check(is_equal_approx(m_out.x, 1.0), "tower at Chebyshev 2 from 2-K is NOT buffed (aspd 1.0, got %.3f)" % m_out.x)
	# Info text shows both radii.
	var stats_2k: String = b._tower_stats_text(k2)
	_check("반경 4칸" in stats_2k, "2-K info text says curse 반경 4칸 (got: %s)" % stats_2k.replace("\n", " / "))
	_check("반경 1칸" in stats_2k, "2-K info text says buff 반경 1칸 (got: %s)" % stats_2k.replace("\n", " / "))
	_check("저주: 받는 피해 +5.8% (3초, 반경 4칸)" in stats_2k, "2-K curse line format exact (got: %s)" % stats_2k.replace("\n", " / "))
	# Curse pulse: ONE _tick_auras call (the pulse timer is 1s, so a
	# second call in the same frame would not re-fire). Enemies at
	# Chebyshev 2 / 4 axis / 4 diagonal get cursed; Chebyshev 5 does not.
	var tower_pos: Vector3 = altar.global_position
	var tile: float = 2.0
	var cases: Array = [
		[Vector3(2.0 * tile, 0, 0), true, "Chebyshev 2 axis"],
		[Vector3(4.0 * tile, 0, 0), true, "Chebyshev 4 axis"],
		[Vector3(4.0 * tile, 0, 4.0 * tile), true, "Chebyshev 4 diagonal (square, not circle)"],
		[Vector3(5.0 * tile, 0, 0), false, "Chebyshev 5 axis (outside curse)"],
	]
	var spawned: Array = []
	for c in cases:
		b._spawn_enemy("e-s1-basic")
		var e: Enemy = b.enemies[b.enemies.size() - 1] as Enemy
		e.global_position = tower_pos + (c[0] as Vector3)
		spawned.append([e, bool(c[1]), str(c[2])])
	b._tick_auras(0.0)
	for s in spawned:
		var e: Enemy = s[0] as Enemy
		var want: bool = bool(s[1])
		var label: String = str(s[2])
		if want:
			_check(e._curse_time > 0.0, "enemy at %s is cursed (curse_time %.2f)" % [label, e._curse_time])
			_check(is_equal_approx(e._curse_pct, 0.058), "enemy at %s has curse +5.8%% (got %.4f)" % [label, e._curse_pct])
		else:
			_check(e._curse_time <= 0.0, "enemy at %s is NOT cursed (curse_time %.2f)" % [label, e._curse_time])
		e.queue_free()
		b.enemies.erase(e)

	# --- Task 2: live flash colors ---
	# take_damage with each element: flash time set, and the flash
	# color matches the element (hero body -> material_override,
	# procedural body -> _body_mat emission).
	for dt in ["fire", "frost", "spark", "physical"]:
		b._spawn_enemy("e-s1-basic")
		var e2: Enemy = b.enemies[b.enemies.size() - 1] as Enemy
		var hp_before: float = e2.hp
		e2.take_damage(1.0, dt, {}, false)
		_check(e2.hp < hp_before, "take_damage %s deals damage" % dt)
		_check(e2._flash_time > 0.0, "take_damage %s sets flash time (%.3f)" % [dt, e2._flash_time])
		var want_col: Color = DesignTokens.element_color(dt)
		if e2._hero_body:
			var ov: Material = e2._body.material_override as Material
			_check(ov != null and ov is StandardMaterial3D and _col_close((ov as StandardMaterial3D).albedo_color, want_col),
				"take_damage %s hero flash albedo is element color (got %s)" % [dt, str((ov as StandardMaterial3D).albedo_color) if ov is StandardMaterial3D else "null"])
		else:
			_check(e2._body_mat != null and _col_close(e2._body_mat.emission, want_col),
				"take_damage %s procedural flash emission is element color (got %s)" % [dt, str(e2._body_mat.emission) if e2._body_mat != null else "null"])
		e2.queue_free()
		b.enemies.erase(e2)
	# Zone DoT path: take_direct_damage with the zone's element.
	b._spawn_enemy("e-s1-basic")
	var ez: Enemy = b.enemies[b.enemies.size() - 1] as Enemy
	ez.take_direct_damage(1.0, "frost")
	_check(ez._flash_time > 0.0, "take_direct_damage sets flash time (%.3f)" % ez._flash_time)
	if ez._hero_body:
		var ovz: Material = ez._body.material_override as Material
		_check(ovz != null and ovz is StandardMaterial3D and _col_close((ovz as StandardMaterial3D).albedo_color, DesignTokens.element_color("frost")),
			"take_direct_damage frost hero flash is blue")
	else:
		_check(ez._body_mat != null and _col_close(ez._body_mat.emission, DesignTokens.element_color("frost")),
			"take_direct_damage frost procedural flash emission is blue (got %s)" % str(ez._body_mat.emission) if ez._body_mat != null else "null")
	ez.queue_free()
	b.enemies.erase(ez)


func _first_free_slot(b: Battle) -> Vector2i:
	for y in range(b.rows):
		for x in range(b.cols):
			var c: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(c) and not b.field.has(c):
				return c
	return Vector2i(-1, -1)


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("CURSE_FLASH_OK")
		get_tree().quit(0)
	else:
		print("CURSE_FLASH_FAIL: %d failures: %s" % [_failures.size(), ", ".join(_failures)])
		get_tree().quit(1)


func _restore() -> void:
	if _gs == null:
		return
	if _snap_had_file:
		var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_snap_text)
			f.close()
	else:
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(SAVE_PATH)
	_gs.load_save()
