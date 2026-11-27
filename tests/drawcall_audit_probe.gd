extends Node
## Draw-call audit probe (2026-11-26, draw-call worker).
## Run: ~/godot/godot --headless --path <project> res://tests/drawcall_audit_probe.tscn
## For every stage 1..10: prep estimate, busy estimate
## (12 towers + 20 enemies + placing mode + merchant present + well),
## busy + 6-A dummies, busy + combat FX (10 hit effects + 5 projectiles),
## each with a per-category breakdown that mirrors
## Battle.estimate_draw_calls() (1 draw per visible mesh surface +
## 1 more per surface for shadow casters; Label3D with an outline
## costs 2; visibility is hierarchical via is_visible_in_tree();
## HUD CanvasLayer excluded).
## NOTE: do NOT call StageScenery.apply() here — Battle._ready
## already applies it for GameState.selected_stage, and a second
## apply() queue-frees the first StageThemeProps container, so the
## rebuilt one gets an auto-generated name and the theme_props
## bucket below stops matching. Prints DRAWCALL_AUDIT_OK. Read-only:
## never mutates balance data.

const CATS: Array = ["towers", "enemies", "pads", "ghost", "dummies", "well", "merchant", "theme_props", "stream", "other_static"]


func _bucket(b: Battle, n: Node) -> String:
	var cur: Node = n
	while cur != null:
		if cur is Tower:
			return "towers"
		if cur is Enemy:
			return "enemies"
		if cur == b.get("_well_node"):
			return "well"
		if cur == b.get("_merchant_root") or cur == b.get("_merchant_stall"):
			return "merchant"
		if cur != null and cur.name == "StageThemeProps":
			return "theme_props"
		if cur == b:
			break
		cur = cur.get_parent()
	if n == b.get("_pad_mesh"):
		return "pads"
	if n == b.get("ghost") or n == b.get("ghost_ring"):
		return "ghost"
	if n == b.get("_dummy_mm_node") or n == b.get("_dummy_glow_mm_node"):
		return "dummies"
	if n.name == "StreamWater" or n.name == "StreamBank" or n.name == "StreamFoam":
		return "stream"
	return "other_static"


func _breakdown(b: Battle) -> Dictionary:
	var out: Dictionary = {}
	for c in CATS:
		out[c] = 0
	var in_tree: bool = b.is_inside_tree()
	var stack: Array = [b]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		var cost: int = 0
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if (mi.is_visible_in_tree() if in_tree else mi.visible) and mi.mesh != null:
				cost = mi.mesh.get_surface_count()
				if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					cost += mi.mesh.get_surface_count()
		elif n is MultiMeshInstance3D:
			var mmi := n as MultiMeshInstance3D
			if (mmi.is_visible_in_tree() if in_tree else mmi.visible) and mmi.multimesh != null and mmi.multimesh.mesh != null:
				cost = mmi.multimesh.mesh.get_surface_count()
				if mmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					cost += mmi.multimesh.mesh.get_surface_count()
		elif n is Sprite3D:
			var sp := n as Sprite3D
			if (sp.is_visible_in_tree() if in_tree else sp.visible):
				cost = 1
				if sp.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					cost += 1
		elif n is Label3D:
			var lb := n as Label3D
			if (lb.is_visible_in_tree() if in_tree else lb.visible):
				cost = 2 if lb.outline_size > 0 else 1
		if cost > 0:
			out[_bucket(b, n)] = int(out[_bucket(b, n)]) + cost
		for c in n.get_children():
			stack.append(c)
	return out


func _fmt(d: Dictionary) -> String:
	var parts: Array = []
	for c in CATS:
		parts.append("%s=%d" % [c, int(d.get(c, 0))])
	return ", ".join(parts)


func _place_12(b: Battle) -> void:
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


func _spawn_20(b: Battle, stage_num: int) -> void:
	var eid: String = "e-s%d-basic" % stage_num
	if b.data.enemy(eid).is_empty():
		eid = "e-s1-basic"
	for i in range(20):
		b._spawn_enemy(eid)


func _ready() -> void:
	var gs: Node = get_tree().root.get_node_or_null("GameState")
	for n in range(1, 11):
		var sid: String = "stage-%d" % n
		if gs != null:
			gs.set("selected_stage", sid)
		var battle: Battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
		add_child(battle)
		await get_tree().process_frame
		# No explicit StageScenery.apply(): Battle._ready already
		# applied it for GameState.selected_stage (a second apply
		# renames the StageThemeProps container — see header note).
		var prep: Dictionary = battle.estimate_draw_calls()
		print("[audit] %s PREP total=%d base=%d shadow=%d | %s" % [sid, int(prep["total"]), int(prep["base"]), int(prep["shadow"]), _fmt(_breakdown(battle))])
		# --- busy: 12 towers + 20 enemies + placing mode + merchant present ---
		_place_12(battle)
		_spawn_20(battle, n)
		battle.bench.append(battle.data.tower("1-A"))
		battle.placing_def = battle.bench[battle.bench.size() - 1]
		if battle.get("_pad_mesh") != null:
			(battle.get("_pad_mesh") as MeshInstance3D).visible = true
		battle._merchant_arrive()
		battle.set("_merchant_state", 2)
		if battle.get("_merchant_root") != null:
			(battle.get("_merchant_root") as Node3D).position = battle.get("_merchant_spot")
			(battle.get("_merchant_root") as Node3D).visible = true
		await get_tree().process_frame
		var busy: Dictionary = battle.estimate_draw_calls()
		var bd: Dictionary = _breakdown(battle)
		print("[audit] %s BUSY total=%d base=%d shadow=%d | %s" % [sid, int(busy["total"]), int(busy["base"]), int(busy["shadow"]), _fmt(bd)])
		if battle.field.size() > 0:
			print("[audit] %s per-tower=%.2f per-enemy=%.2f (field=%d enemies=%d)" % [sid, float(int(bd["towers"])) / float(battle.field.size()), float(int(bd["enemies"])) / float(maxi(1, battle.enemies.size())), battle.field.size(), battle.enemies.size()])
		# --- busy + 6-A dummies (every empty slot gets a dummy) ---
		battle._spawn_asgard_dummies()
		var dum: Dictionary = battle.estimate_draw_calls()
		print("[audit] %s BUSY+DUMMIES total=%d (dummies=%d cells, delta=%+d)" % [sid, int(dum["total"]), battle.get("_dummy_cells").size(), int(dum["total"]) - int(busy["total"])])
		battle._clear_dummies()
		# --- busy + combat FX: 10 hit bursts + 5 projectiles in flight ---
		for i in range(10):
			battle._spawn_hit_effect(Vector3(i * 2.0 - 9.0, 0.8, 0.0), Color(1, 0.6, 0.2), 1.0, "fire", 3)
		if not battle.enemies.is_empty():
			var tgt: Enemy = battle.enemies[0]
			for i in range(5):
				battle._fire_at(Vector3(-8.0 + float(i), 1.0, -4.0), tgt, battle.data.tower("1-A"), 1.0)
		await get_tree().process_frame
		var fx: Dictionary = battle.estimate_draw_calls()
		print("[audit] %s BUSY+FX total=%d (delta vs busy=%+d, effects=%d)" % [sid, int(fx["total"]), int(fx["total"]) - int(busy["total"]), battle.get("_effects").size()])
		battle.queue_free()
		await get_tree().process_frame
	# --- S1 smoke-like snapshot: replicate tests/smoke_test.gd's
	# _busy_snapshot state (mixed tiers + dead boss + merchant away)
	# to decompose its number. Runs once, on a fresh S1 battle.
	if gs != null:
		gs.set("selected_stage", "stage-1")
	var sb: Battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(sb)
	await get_tree().process_frame
	for tid in ["1-A", "1-A", "1-A", "1-A", "1-A", "1-A", "1-A", "1-A", "1-A", "2-A", "6-A", "H-1"]:
		sb.bench.append(sb.data.tower(tid))
		sb.placing_def = sb.bench[sb.bench.size() - 1]
		var done2: bool = false
		for y in range(sb.rows):
			for x in range(sb.cols):
				var cell: Vector2i = Vector2i(x, y)
				if sb.is_slot_cell(cell) and not sb.field.has(cell):
					if sb._place_tower_at(cell):
						done2 = true
						break
			if done2:
				break
		sb._cancel_placing()
	for i in range(20):
		sb._spawn_enemy("e-s1-basic")
	sb._spawn_enemy("e-s1-boss-5")
	var boss_e: Enemy = null
	for e in sb.enemies:
		if str(e.def.get("id", "")) == "e-s1-boss-5":
			boss_e = e
			break
	if boss_e != null:
		boss_e.take_direct_damage(999999.0)
	var sel: Tower = sb.field.values()[0]
	sb._select_tower(sel)
	var smoke_like: Dictionary = sb.estimate_draw_calls()
	print("[audit] S1 SMOKE-LIKE total=%d base=%d shadow=%d | %s" % [int(smoke_like["total"]), int(smoke_like["base"]), int(smoke_like["shadow"]), _fmt(_breakdown(sb))])
	print("[audit] S1 SMOKE-LIKE enemies=%d (boss alive=%s) field=%d" % [sb.enemies.size(), str(boss_e.alive) if boss_e != null else "?", sb.field.size()])
	# Per-tier tower cost: one tower of each tier on a fresh field.
	var tb: Battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(tb)
	await get_tree().process_frame
	for tid in ["1-A", "2-A", "3-A", "4-A", "5-A", "6-A", "H-1"]:
		var before: Dictionary = tb.estimate_draw_calls()
		tb.bench.append(tb.data.tower(tid))
		tb.placing_def = tb.bench[tb.bench.size() - 1]
		var done3: bool = false
		for y in range(tb.rows):
			for x in range(tb.cols):
				var cell: Vector2i = Vector2i(x, y)
				if tb.is_slot_cell(cell) and not tb.field.has(cell):
					if tb._place_tower_at(cell):
						done3 = true
						break
			if done3:
				break
		tb._cancel_placing()
		var after: Dictionary = tb.estimate_draw_calls()
		print("[audit] per-tier %s: +%d draws (field total=%d)" % [tid, int(after["total"]) - int(before["total"]), int(after["total"])])
	tb.queue_free()
	sb.queue_free()
	await get_tree().process_frame
	print("DRAWCALL_AUDIT_OK")
	get_tree().quit(0)
