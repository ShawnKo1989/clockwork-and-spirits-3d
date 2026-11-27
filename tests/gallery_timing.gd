extends Node
## Temporary timing probe: measures first-open gallery build cost
## (the ~5s freeze the user reported). Prints GALLERY_TIME_MS.
## Run headless: ~/godot/godot --headless --path . res://tests/gallery_timing.tscn
## Deleted before push (kept only for the before/after measurement).

func _ready() -> void:
	var gs: Node = get_tree().root.get_node_or_null("GameState")
	if gs == null:
		print("GALLERY_TIME_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	# Unlock a spread of towers so both illustrated and 3D-preview
	# cards render as unlocked (mix of art + BenchPreview paths).
	gs.obtained_towers = {"1-A": true, "1-B": true, "1-C": true, "1-D": true, "1-E": true, "1-F": true, "2-A": true, "2-B": true, "3-A": true, "4-A": true, "5-A": true, "6-A": true, "H-1": true}
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("GALLERY_TIME_FAIL: lobby scene failed to load")
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	var t0: int = Time.get_ticks_msec()
	lobby.call("_open_gallery")
	var t1: int = Time.get_ticks_msec()
	print("GALLERY_TIME_MS first_open_build=%d" % (t1 - t0))
	await get_tree().process_frame
	var t2: int = Time.get_ticks_msec()
	lobby.call("_open_gallery")
	var t3: int = Time.get_ticks_msec()
	print("GALLERY_TIME_MS second_open_refresh=%d" % (t3 - t2))
	print("GALLERY_TIME_OK")
	get_tree().quit(0)
