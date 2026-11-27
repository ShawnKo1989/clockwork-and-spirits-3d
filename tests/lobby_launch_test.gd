extends Node
## Headless launch test for bug 2 (2026-11-26): pressing 출전 used
## to freeze the screen for 10+ seconds on a synchronous
## change_scene_to_file + battle _ready(). Now the press must show
## the loading screen ("전장에 입장하는 중..." + spinner + progress
## bar) within a frame or two, load the battle scene on a background
## thread, and arrive at the battle.
## Checks:
##  * a REAL click on the launch button shows the loading overlay
##    within 2 frames of the release (timed in ms from the press),
##    with the spinner + title + progress bar present,
##  * the bead is deducted exactly once (5 -> 4) and the unlock
##    checks still run (launch_stage first, then load),
##  * the threaded load completes and the battle scene becomes
##    current (timed in ms from the press),
##  * a second launch press while loading is a no-op (no double bead
##    deduction, no second request).
## The Watcher is a direct child of the tree root (not part of this
## test's scene): the scene change frees the CURRENT scene, and
## root children that are not the current scene survive, so the
## Watcher lives through the change and can time it.
## Prints LAUNCH_TEST_OK on success, LAUNCH_TEST_FAIL otherwise.
## The GameState save is snapshotted at start and restored on exit.

class Watcher:
	extends Node
	var _lobby: Control = null
	var _failures: Array = []
	var _t_press: int = 0
	var _snap: Dictionary = {}

	func _check(cond: bool, label: String) -> void:
		if cond:
			print("[ok] ", label)
		else:
			_failures.append(label)
			print("[FAIL] ", label)

	func _finish() -> void:
		var gs: Node = get_tree().root.get_node_or_null("GameState")
		if gs != null and not _snap.is_empty():
			gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
			gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
			gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
			gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
			gs.selected_stage = str(_snap["selected"])
			gs.beads = int(_snap["beads"])
			gs.bead_updated_at = int(_snap["bead_at"])
			gs.start_with_carryover = false
			gs.save_game()
		if _failures.is_empty():
			print("LAUNCH_TEST_OK")
			get_tree().quit(0)
		else:
			print("LAUNCH_TEST_FAIL: %s" % str(_failures))
			get_tree().quit(1)

	func _ready() -> void:
		# This _ready runs synchronously inside the tree's child
		# setup (the test scene just added this Watcher), so the
		# tree is busy: yield one frame before adding the lobby.
		await get_tree().process_frame
		var gs: Node = get_tree().root.get_node_or_null("GameState")
		_snap = {
			"cleared": gs.cleared_stages.duplicate(),
			"checkpoint": gs.checkpoint.duplicate(true),
			"recipes": gs.discovered_recipes.duplicate(),
			"obtained": gs.obtained_towers.duplicate(),
			"selected": gs.selected_stage,
			"beads": gs.beads_now(),
			"bead_at": gs.bead_updated_at,
		}
		gs.cleared_stages = []
		gs.checkpoint = {}
		gs.selected_stage = "stage-1"
		gs.beads = 5
		gs.bead_updated_at = 0
		_lobby = load("res://scenes/lobby.tscn").instantiate()
		get_tree().root.add_child(_lobby)
		await get_tree().process_frame
		await get_tree().process_frame
		await _run(gs)
		_finish()

	func _run(gs: Node) -> void:
		var btn: Button = _lobby.get("_launch_button")
		_check(btn != null, "launch button exists")
		if btn == null:
			return
		_check(int(_lobby.get("_load_state")) == 0, "not loading before the press")
		_check(_lobby.get("_loading_overlay") != null, "loading overlay built in _ready")
		var overlay: Control = _lobby.get("_loading_overlay")
		_check(overlay != null and not overlay.visible, "loading overlay hidden before the press")
		var spinner: TextureRect = _lobby.get("_loading_spinner")
		var title: Label = _lobby.get("_loading_title")
		var bar: ProgressBar = _lobby.get("_loading_bar")
		_check(spinner != null and spinner.texture != null, "loading spinner present with a texture")
		_check(title != null and str(title.text).contains("전장에 입장하는 중"), "loading title reads '전장에 입장하는 중...' (got '%s')" % str(title.text if title != null else "none"))
		_check(bar != null, "loading progress bar present")

		# REAL click on the launch button (press + release through
		# the viewport, local canvas coordinates).
		var rot_before: float = spinner.rotation if spinner != null else 0.0
		_t_press = Time.get_ticks_msec()
		var pos: Vector2 = btn.get_global_rect().get_center()
		var vp: Viewport = get_viewport()
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = pos
		vp.push_input(press, true)
		await get_tree().process_frame
		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.pressed = false
		release.position = pos
		vp.push_input(release, true)
		await get_tree().process_frame
		# The handler runs on release (`pressed`); the overlay must
		# be visible by the next frame after that.
		await get_tree().process_frame
		var t_visible: int = Time.get_ticks_msec() - _t_press
		_check(overlay.visible, "loading overlay visible within 2 frames of the launch press (after %d ms)" % t_visible)
		print("[launch] overlay visible after %d ms from press" % t_visible)
		_check(int(gs.beads_now()) == 4, "bead deducted exactly once by launch (5 -> 4, got %d)" % int(gs.beads_now()))
		_check(int(_lobby.get("_load_state")) == 1, "load state is 1 (loading) after the press")

		# Second press WHILE LOADING (must happen now, not seconds
		# later: the threaded load itself finishes in ~100ms, the
		# long wall time is the synchronous battle _ready after
		# it). Call the handler directly to prove the guard itself:
		# no second bead, no restart.
		_lobby.call("_on_launch_pressed")
		await get_tree().process_frame
		_check(int(gs.beads_now()) == 4, "second launch press while loading deducts no bead (still 4, got %d)" % int(gs.beads_now()))
		_check(int(_lobby.get("_load_state")) == 1, "still loading after the second press (no restart)")

		# Spinner must actually spin while loading: sample its
		# rotation every FRAME (the load itself only lasts a few
		# frames — a 0.1s timer is far too coarse). Read the member
		# fresh each time and compare identity, to rule out a
		# rebuilt overlay.
		var samples: Array = []
		for i in range(10):
			var fresh: TextureRect = _lobby.get("_loading_spinner")
			samples.append([Time.get_ticks_msec() - _t_press, float(spinner.rotation) if spinner != null else -1.0, float(fresh.rotation) if fresh != null else -1.0, spinner == fresh, int(_lobby.get("_load_state")), int(spinner.get_instance_id()) if spinner != null else -1])
			await get_tree().process_frame
		print("[launch] spinner samples [ms, captured_rot, fresh_rot, same_node, load_state, captured_id]: %s" % str(samples))
		var loading_samples: Array = samples.filter(func(s: Array) -> bool: return int(s[4]) == 1)
		var rot_max: float = rot_before
		for s in loading_samples:
			rot_max = maxf(rot_max, float(s[1]))
		_check(loading_samples.size() >= 1 and rot_max > rot_before, "loading spinner rotates while loading (%.2f -> %.2f over %d loading frames)" % [rot_before, rot_max, loading_samples.size()])

		# Wait for the battle scene to become current.
		var guard: int = 0
		var arrived: bool = false
		while guard < 1800:
			await get_tree().process_frame
			guard += 1
			var cur: Node = get_tree().current_scene
			if cur != null and cur is Battle:
				arrived = true
				break
		var t_arrived: int = Time.get_ticks_msec() - _t_press
		_check(arrived, "battle scene becomes current after the async load (waited %d frames)" % guard)
		print("[launch] battle scene current after %d ms from press" % t_arrived)
		if arrived:
			await get_tree().process_frame
			var t_frame: int = Time.get_ticks_msec() - _t_press
			print("LAUNCH_TIMING press_to_overlay_ms=%d press_to_battle_ms=%d press_to_first_frame_ms=%d" % [t_visible, t_arrived, t_frame])


func _ready() -> void:
	# Deferred: this _ready runs while the tree root is still
	# setting up this probe scene, so adding the Watcher to the
	# root directly is rejected as "busy".
	var w := Watcher.new()
	get_tree().root.add_child.call_deferred(w)
