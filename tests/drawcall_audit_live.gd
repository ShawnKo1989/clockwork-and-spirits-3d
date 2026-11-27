extends Node
## Live-render draw-call audit (2026-11-26, draw-call worker).
## Run under Xvfb + Mesa, NOT headless:
##   xvfb-run -a -s "-screen 0 1280x720x24" ~/godot/godot --path <project> \
##     --resolution 1280x720 res://tests/drawcall_audit_live.tscn -- stage=1
## Measures the REAL rendered frame (Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME,
## the same number the in-game perf overlay shows) for one stage:
## prep, busy (12 towers + 20 enemies + placing + merchant present),
## busy + merchant panel open, busy + well panel open. Saves screenshots
## to ~/workspace/battle-verification/drawcall_audit_*.png.
## Prints DRAWCALL_LIVE_OK. Read-only.

const OUT_DIR := "/home/hatch/workspace/battle-verification"


func _stage_arg() -> int:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("stage="):
			return int(str(a).trim_prefix("stage="))
	return 1


func _reads(tag: String) -> int:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print("[live] %s real-render draw calls: %d (overlay: %s)" % [tag, calls, str(_battle.get("_perf_label").text) if _battle != null and _battle.get("_perf_label") != null else "?"])
	return calls


var _battle: Battle = null


func _collect(b: Battle, cls: String) -> Array:
	var out: Array = []
	var stack: Array = [b]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			continue
		if cls == "Label3D" and n is Label3D:
			out.append(n)
		elif cls == "Sprite3D" and n is Sprite3D:
			out.append(n)
		elif cls == "MultiMeshInstance3D" and n is MultiMeshInstance3D:
			out.append(n)
		elif cls == "Tower" and n is Tower:
			out.append(n)
		elif cls == "Enemy" and n is Enemy:
			out.append(n)
		for c in n.get_children():
			stack.append(c)
	return out


func _diag_prep(sid: String) -> void:
	var layers: Array = []
	for ch in _battle.get_children():
		if ch is CanvasLayer:
			layers.append(ch)
			(ch as CanvasLayer).visible = false
	await get_tree().process_frame
	await get_tree().process_frame
	var base: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print("[diag-live] %s PREP-NOHUD base=%d" % [sid, base])
	var labels: Array = _collect(_battle, "Label3D")
	var saved: Array = []
	for n in labels:
		saved.append((n as Node3D).visible)
		(n as Node3D).visible = false
	await get_tree().process_frame
	await get_tree().process_frame
	var v: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print("[diag-live] %s PREP hide Label3D (n=%d): %d (delta=%+d)" % [sid, labels.size(), v, v - base])
	for i in range(labels.size()):
		(labels[i] as Node3D).visible = bool(saved[i])
	var sun: DirectionalLight3D = null
	for ch in _battle.get_children():
		if ch is DirectionalLight3D:
			sun = ch
	if sun != null:
		sun.shadow_enabled = false
		await get_tree().process_frame
		await get_tree().process_frame
		var v2: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		print("[diag-live] %s PREP sun shadows OFF: %d (delta=%+d)" % [sid, v2, v2 - base])
		sun.shadow_enabled = true
	# Bench preview subviewports: hide the bench bar's preview containers.
	var previews: int = 0
	var stack: Array = [_battle]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is SubViewport:
			previews += 1
		for c in n.get_children():
			stack.append(c)
	print("[diag-live] %s SubViewports in battle tree: %d" % [sid, previews])
	for l in layers:
		(l as CanvasLayer).visible = true
	await get_tree().process_frame


func _diag_isolate(sid: String) -> void:
	var base: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	# Hide HUD again so isolation is 3D-only.
	var layers: Array = []
	for ch in _battle.get_children():
		if ch is CanvasLayer:
			layers.append(ch)
			(ch as CanvasLayer).visible = false
	await get_tree().process_frame
	await get_tree().process_frame
	var nohud: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print("[diag-live] %s NOHUD base=%d (frame-monitor base was %d)" % [sid, nohud, base])
	var steps: Array = [
		["Label3D", "Label3D"],
		["Sprite3D(HP bars)", "Sprite3D"],
		["MultiMeshInstance3D", "MultiMeshInstance3D"],
		["Tower nodes", "Tower"],
		["Enemy nodes", "Enemy"],
	]
	for s in steps:
		var nodes: Array = _collect(_battle, str(s[1]))
		var saved: Array = []
		for n in nodes:
			saved.append((n as Node3D).visible)
			(n as Node3D).visible = false
		await get_tree().process_frame
		await get_tree().process_frame
		var v: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		print("[diag-live] %s hide %s (n=%d): %d (delta=%+d)" % [sid, str(s[0]), nodes.size(), v, v - nohud])
		for i in range(nodes.size()):
			(nodes[i] as Node3D).visible = bool(saved[i])
		await get_tree().process_frame
	# Sun shadows off.
	var sun: DirectionalLight3D = null
	for ch in _battle.get_children():
		if ch is DirectionalLight3D:
			sun = ch
	if sun != null:
		sun.shadow_enabled = false
		await get_tree().process_frame
		await get_tree().process_frame
		var v2: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		print("[diag-live] %s sun shadows OFF: %d (delta=%+d)" % [sid, v2, v2 - nohud])
		sun.shadow_enabled = true
	# Combined: hide labels + HP bars, THEN sun off -> tower-only shadow cost.
	var both: Array = []
	both.append_array(_collect(_battle, "Label3D"))
	both.append_array(_collect(_battle, "Sprite3D"))
	var saved2: Array = []
	for n in both:
		saved2.append((n as Node3D).visible)
		(n as Node3D).visible = false
	await get_tree().process_frame
	await get_tree().process_frame
	var v3: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print("[diag-live] %s hide labels+HP bars: %d (delta=%+d)" % [sid, v3, v3 - nohud])
	if sun != null:
		sun.shadow_enabled = false
		await get_tree().process_frame
		await get_tree().process_frame
		var v4: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		print("[diag-live] %s labels+HP hidden, sun shadows OFF: %d (shadow-only delta=%+d)" % [sid, v4, v4 - v3])
		sun.shadow_enabled = true
	for i in range(both.size()):
		(both[i] as Node3D).visible = bool(saved2[i])
	for l in layers:
		(l as CanvasLayer).visible = true


func _shot(name: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	img.save_png("%s/%s.png" % [OUT_DIR, name])


func _ready() -> void:
	var n: int = _stage_arg()
	var sid: String = "stage-%d" % n
	var gs: Node = get_tree().root.get_node_or_null("GameState")
	if gs != null:
		gs.set("selected_stage", sid)
	_battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(_battle)
	await get_tree().process_frame
	# No explicit StageScenery.apply(): Battle._ready already applied
	# it for GameState.selected_stage (a second apply renames the
	# StageThemeProps container).
	# diag experiment: ortho=1 forces the sun to a single orthogonal
	# shadow map (vs default PSSM splits) to measure the shadow cost.
	for a in OS.get_cmdline_user_args():
		if str(a) == "ortho=1":
			for ch in _battle.get_children():
				if ch is DirectionalLight3D:
					(ch as DirectionalLight3D).directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
					print("[live] sun shadow mode forced ORTHOGONAL")
	_battle.prep_time_left = 999.0
	var prep: int = await _reads("%s PREP" % sid)
	var est_prep: Dictionary = _battle.estimate_draw_calls()
	print("[live] %s PREP estimate=%d live=%d (live-estimate=%+d, HUD+subviewports)" % [sid, int(est_prep["total"]), prep, prep - int(est_prep["total"])])
	await _shot("drawcall_audit_%s_prep" % sid)
	var _diag: bool = false
	for a in OS.get_cmdline_user_args():
		if str(a) == "diag=1":
			_diag = true
	if _diag:
		await _diag_prep(sid)
	# --- busy ---
	while _battle.field.size() < 12:
		_battle.bench.append(_battle.data.tower("1-A"))
		_battle.placing_def = _battle.bench[_battle.bench.size() - 1]
		var done: bool = false
		for y in range(_battle.rows):
			for x in range(_battle.cols):
				var cell: Vector2i = Vector2i(x, y)
				if _battle.is_slot_cell(cell) and not _battle.field.has(cell):
					if _battle._place_tower_at(cell):
						done = true
						break
			if done:
				break
		_battle._cancel_placing()
		if not done:
			break
	var eid: String = "e-s%d-basic" % n
	if _battle.data.enemy(eid).is_empty():
		eid = "e-s1-basic"
	for i in range(20):
		_battle._spawn_enemy(eid)
	_battle.bench.append(_battle.data.tower("1-A"))
	_battle.placing_def = _battle.bench[_battle.bench.size() - 1]
	(_battle.get("_pad_mesh") as MeshInstance3D).visible = true
	_battle._merchant_arrive()
	_battle.set("_merchant_state", 2)
	(_battle.get("_merchant_root") as Node3D).position = _battle.get("_merchant_spot")
	(_battle.get("_merchant_root") as Node3D).visible = true
	var busy: int = await _reads("%s BUSY" % sid)
	var est_busy: Dictionary = _battle.estimate_draw_calls()
	print("[live] %s BUSY estimate=%d live=%d (live-estimate=%+d)" % [sid, int(est_busy["total"]), busy, busy - int(est_busy["total"])])
	await _shot("drawcall_audit_%s_busy" % sid)
	# --- isolate the 3D-only live cost: hide every CanvasLayer ---
	var layers: Array = []
	for ch in _battle.get_children():
		if ch is CanvasLayer:
			layers.append(ch)
			(ch as CanvasLayer).visible = false
	var nohud: int = await _reads("%s BUSY-NOHUD" % sid)
	print("[live] %s BUSY-NOHUD live=%d (vs estimate=%d, delta=%+d; HUD cost=%d)" % [sid, nohud, int(est_busy["total"]), nohud - int(est_busy["total"]), busy - nohud])
	for l in layers:
		(l as CanvasLayer).visible = true
	await _reads("%s BUSY-RESTORED" % sid)
	# --- diag mode: isolate the live-vs-estimate gap ---
	var diag: bool = false
	for a in OS.get_cmdline_user_args():
		if str(a) == "diag=1":
			diag = true
	if diag:
		await _diag_isolate(sid)
	# --- merchant panel open (HUD cost) ---
	_battle.merchant_available = true
	_battle._show_merchant_panel()
	var shop: int = await _reads("%s BUSY+SHOP" % sid)
	print("[live] %s BUSY+SHOP live=%d (panel delta=%+d vs busy)" % [sid, shop, shop - busy])
	await _shot("drawcall_audit_%s_shop" % sid)
	if _battle.get("_merchant_panel") != null:
		(_battle.get("_merchant_panel") as Control).visible = false
	# --- well panel open (HUD cost) ---
	_battle._show_well_panel()
	var well: int = await _reads("%s BUSY+WELL" % sid)
	print("[live] %s BUSY+WELL live=%d (panel delta=%+d vs busy)" % [sid, well, well - busy])
	await _shot("drawcall_audit_%s_well" % sid)
	if _battle.get("_well_panel") != null:
		(_battle.get("_well_panel") as Control).visible = false
	# --- full bench: 30 distinct stacks, each with a live preview ---
	var ids: Array = _battle.data.towers.keys()
	var added: int = 0
	for tid in ids:
		if added >= 30:
			break
		_battle._bench_add(_battle.data.tower(str(tid)), 0)
		added += 1
	_battle._refresh_bench()
	var fullbench: int = await _reads("%s BUSY+BENCH30" % sid)
	print("[live] %s BUSY+BENCH30 live=%d (bench delta=%+d vs busy, stacks=%d)" % [sid, fullbench, fullbench - busy, added])
	await _shot("drawcall_audit_%s_bench30" % sid)
	print("DRAWCALL_LIVE_OK stage=%d prep=%d busy=%d shop=%d well=%d bench30=%d" % [n, prep, busy, shop, well, fullbench])
	get_tree().quit(0)
