extends Node
## Probe (2026-12-03): mob click -> info panel.
##  1. Clicking a mob (real _on_click path via the camera ray) opens
##     the panel with the right name / HP / speed / traits / resists /
##     gold for that mob (slime, boar, wasp, boss, shield mob).
##  2. Close button hides it; clicking empty ground hides it.
##  3. Killing the selected mob closes it.
##  4. While a tower is being placed, a mob click does NOT open the
##     panel (build-phase pad click wins).
## Run: godot --headless --path . res://tests/enemy_info_probe.tscn

var _fails: int = 0
var _gs: Node = null


func _check(ok: bool, label: String) -> void:
	if ok:
		print("[enemyinfo] PASS ", label)
	else:
		_fails += 1
		print("[enemyinfo] FAIL ", label)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	_gs.skill_unlocked = {"1-A": true, "2-B": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 2
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.save_game()
	var packed: PackedScene = load("res://scenes/main.tscn")
	var b: Battle = packed.instantiate()
	add_child(b)
	await get_tree().process_frame
	await get_tree().process_frame

	# --- 1. Slime: click the real mob through _on_click. ---
	# Spawned mobs all start at the path origin, so spread them
	# along the path first (10 world units apart — the pick radius
	# is 1.1), or every click would hit the same nearest mob.
	var slime: Enemy = _spawn(b, "e-s1-basic", 5.0)
	_click_enemy(b, slime)
	_check(b.get("_selected_enemy") == slime, "click slime: selected")
	_check(b.get("_enemy_panel").visible, "click slime: panel visible")
	_check(str(b.get("_enemy_name").text) == "초원 슬라임 (기본)", "slime name (got '%s')" % str(b.get("_enemy_name").text))
	var st: String = str(b.get("_enemy_stats").text)
	_check(st.contains("체력: 20 / 20"), "slime HP line (got '%s')" % st)
	_check(st.contains("이동속도: 1.0칸/초"), "slime speed line")
	_check(st.contains("특성: 무리"), "slime traits (got '%s')" % st)
	_check(st.contains("처치 보상: 골드 1"), "slime gold 1")
	_check(not st.contains("저항:"), "slime has no resist line")

	# --- Boar: gold 3, speed 1.6, bulky trait. ---
	var boar: Enemy = _spawn(b, "e-s1-tank", 15.0)
	_click_enemy(b, boar)
	_check(str(b.get("_enemy_name").text) == "초원 멧돼지 (탱커)", "boar name (got '%s')" % str(b.get("_enemy_name").text))
	var st2: String = str(b.get("_enemy_stats").text)
	_check(st2.contains("체력: 100 / 100"), "boar HP 100")
	_check(st2.contains("이동속도: 1.6칸/초"), "boar speed 1.6")
	_check(st2.contains("처치 보상: 골드 3"), "boar gold 3")
	_check(st2.contains("거구"), "boar bulky trait")

	# --- Wasp (winged stand-in): flying trait, gold 3. ---
	var wasp: Enemy = _spawn(b, "e-s1-flying", 25.0)
	_click_enemy(b, wasp)
	var st3: String = str(b.get("_enemy_stats").text)
	_check(st3.contains("비행"), "wasp flying trait")
	_check(st3.contains("처치 보상: 골드 3"), "wasp gold 3")

	# --- Boss: flat armor/magic resist, boss note, gold 2. ---
	var boss: Enemy = _spawn(b, "e-s1-boss-10", 35.0)
	_click_enemy(b, boss)
	_check(str(b.get("_enemy_name").text) == "초원 대장 멧돼지 (보스)", "boss name (got '%s')" % str(b.get("_enemy_name").text))
	var st4: String = str(b.get("_enemy_stats").text)
	_check(st4.contains("물리 방어 3") and st4.contains("마법 방어 3"), "boss flat defences")
	_check(st4.contains("보스 — 핵에 도달하면 즉시 패배"), "boss core note")
	_check(st4.contains("처치 보상: 골드 2"), "boss gold 2")

	# --- Shield mob (S6 special): shield trait + shield pool in HP. ---
	var shielder: Enemy = _spawn(b, "e-s6-special", 45.0)
	_click_enemy(b, shielder)
	var st5: String = str(b.get("_enemy_stats").text)
	_check(st5.contains("보호막"), "shield mob trait/pool (got '%s')" % st5)

	# --- 2. Close button + empty-ground click both hide the panel. ---
	b._deselect_enemy()
	_check(b.get("_selected_enemy") == null and not b.get("_enemy_panel").visible, "close button hides panel")
	_click_enemy(b, slime)
	_check(b.get("_enemy_panel").visible, "re-select works")
	# Live HP: damage the selected mob, wait for the 0.25s refresh.
	slime.take_direct_damage(5.0)
	for i in range(120):
		await get_tree().process_frame
	_check(str(b.get("_enemy_stats").text).contains("체력: 15 / 20"), "live HP refresh (got '%s')" % str(b.get("_enemy_stats").text).split("\n")[1])
	b._on_click(Vector2(4, 4)) # top-left corner: sky / off-field
	_check(b.get("_selected_enemy") == null and not b.get("_enemy_panel").visible, "empty-ground click hides panel")

	# --- 3. Killing the selected mob closes the panel. ---
	_click_enemy(b, boar)
	_check(b.get("_enemy_panel").visible, "boar selected before kill")
	boar.take_direct_damage(999999.0)
	_check(b.get("_selected_enemy") == null and not b.get("_enemy_panel").visible, "death closes panel")

	# --- 4. While placing, a mob click does not open the panel.
	# (Placing stays armed after a failed placement on a path cell
	# — the click shows "여기에는 지을 수 없습니다" and keeps the
	# ghost armed — so the panel must stay closed.)
	b._deselect_enemy()
	b.placing_def = b.data.tower("1-A")
	_click_enemy(b, slime)
	_check(b.get("_selected_enemy") == null and not b.get("_enemy_panel").visible, "placing wins over mob click")
	_check(not b.placing_def.is_empty(), "placing still armed after failed placement")
	b.placing_def = {}

	# --- Tower selection still works and closes the enemy panel. ---
	_click_enemy(b, wasp)
	_check(b.get("_enemy_panel").visible, "wasp selected before tower click")
	var tower: Tower = _place_direct(b, "1-A")
	_check(tower != null, "tower placed for selection test")
	if tower != null:
		b._cancel_placing() # placing stays armed after a build (capacity 3) — disarm before selecting
		b._on_click(b.camera.unproject_position(tower.global_position))
		_check(b.selected_tower == tower, "tower click selects tower")
		_check(b.get("_selected_enemy") == null and not b.get("_enemy_panel").visible, "tower select closes enemy panel")

	_gs.skill_unlocked = {}
	_gs.skill_upgrades = {}
	_gs.save_game()
	print("ENEMY_INFO_PROBE_DONE fails=%d" % _fails)
	get_tree().quit()


func _spawn(b: Battle, enemy_id: String, distance: float) -> Enemy:
	b._spawn_enemy(enemy_id)
	for e in b.enemies:
		if str(e.def.get("id", "")) == enemy_id:
			e.distance = distance
			e._process(0.0) # reposition from the new distance at once
			return e
	return null


func _click_enemy(b: Battle, enemy: Enemy) -> void:
	# Real click path: screen pos from the camera, then _on_click.
	var screen_pos: Vector2 = b.camera.unproject_position(enemy.global_position)
	b._on_click(screen_pos)


func _place_direct(b: Battle, tower_id: String) -> Tower:
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				b.placing_def = b.data.tower(tower_id)
				if b._place_tower_at(cell):
					return b.field[cell]
	return null
