extends Node
## Headless probe for the Stage 1 decor-scene refactor (2026-11-30).
## Run: ~/godot/godot --headless --path . res://tests/stage1_decor_probe.tscn
## Checks: the battle loads scenes/stages/stage1_decor.tscn as
## "Stage1Decor" (11 groups), no procedural decor MultiMesh is left
## as a direct battle child (only the animated stream sparkles +
## butterflies stay in code), path/estimate unchanged vs the
## procedural build (path 49, prep estimate total 48), and the
## StageThemeProps container is empty (sprites are baked).
## Prints STAGE1_DECOR_PROBE_OK or STAGE1_DECOR_PROBE_FAIL.

var _failures: Array = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	if _failures.is_empty():
		print("STAGE1_DECOR_PROBE_OK")
		get_tree().quit(0)
	else:
		print("STAGE1_DECOR_PROBE_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	var gs: Node = get_tree().root.get_node_or_null("GameState")
	if gs != null:
		gs.set("selected_stage", "stage-1")
		gs.set("start_with_carryover", false)
	var battle: Battle = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(battle)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(battle != null, "battle instantiated")
	_check(str(battle.stage.get("id", "")) == "stage-1", "battle is stage-1")
	_check(bool(battle.get_meta("stage1_decor_loaded", false)), "stage1_decor_loaded meta set")
	var decor: Node = battle.get_node_or_null("Stage1Decor")
	_check(decor != null, "Stage1Decor node exists")
	if decor != null:
		for g in ["Trees", "Hills", "Clouds", "SunGlow", "Pond", "Meadow",
				"Mushrooms", "Fence", "Torches", "EdgeDressing", "Sprites"]:
			_check(decor.get_node_or_null(g) != null, "decor group %s exists" % g)
		var mm_total: int = 0
		var stack: Array = [decor]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is MultiMeshInstance3D:
				var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
				if mm != null:
					mm_total += mm.instance_count
			for c in n.get_children():
				stack.append(c)
		_check(mm_total == 1019, "decor instances 1019 (got %d)" % mm_total)
	# No procedural decor left as direct battle children: only the
	# animated stream sparkles + 3 butterfly MultiMeshes stay in code.
	var direct_mm: Array = []
	for ch in battle.get_children():
		if ch is MultiMeshInstance3D:
			direct_mm.append(ch)
	_check(direct_mm.size() == 4, "direct-child MultiMeshes are only stream sparkles + butterflies (got %d)" % direct_mm.size())
	# Gameplay untouched.
	_check(battle.path_world.size() == 49, "path waypoints 49 (got %d)" % battle.path_world.size())
	_check(battle.cols == 13 and battle.rows == 10, "grid 13x10")
	var est: Dictionary = battle.estimate_draw_calls()
	print("[drawcalls] stage-1 prep estimate: base=%d shadow=%d total=%d" % [
		int(est["base"]), int(est["shadow"]), int(est["total"])])
	_check(int(est["total"]) == 48, "prep estimate total 48 (got %d)" % int(est["total"]))
	# Stream + butterflies still code-built and animating.
	_check(battle.get_node_or_null("StreamWater") != null, "StreamWater exists")
	_check(battle.get_node_or_null("StreamFoam") != null, "StreamFoam exists")
	# Sprites are baked: the theme container stays empty.
	var container: Node = battle.get_node_or_null("StageThemeProps")
	_check(container != null, "StageThemeProps container exists")
	if container != null:
		_check(container.get_child_count() == 0, "StageThemeProps empty (sprites baked, got %d children)" % container.get_child_count())
	_finish()
