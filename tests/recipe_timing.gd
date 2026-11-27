extends Node
## Temporary timing probe: measures first-open recipe-book build cost
## (the ~5s freeze — BenchPreview SubViewports, one per tower slot).
## Run headless: ~/godot/godot --headless --path . res://tests/recipe_timing.tscn
## Deleted before push (kept only for the before/after measurement;
## modeled on tests/gallery_timing.gd).

func _ready() -> void:
	var gs: Node = get_tree().root.get_node_or_null("GameState")
	if gs == null:
		print("RECIPE_TIME_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	# Mix: some recipes discovered (revealed result), most not,
	# hidden H-1/H-3 unfused — exercises both result branches.
	gs.discovered_recipes = {"2-A": true, "2-B": true, "3-A": true, "4-A": true, "5-A": true, "6-A": true}
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("RECIPE_TIME_FAIL: lobby scene failed to load")
		get_tree().quit(1)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	var t0: int = Time.get_ticks_msec()
	lobby.call("_open_recipe_book")
	var t1: int = Time.get_ticks_msec()
	print("RECIPE_TIME_MS first_open_build=%d" % (t1 - t0))
	var rows: int = (lobby.get("_recipe_vbox") as VBoxContainer).get_child_count() if lobby.get("_recipe_vbox") != null else -1
	print("RECIPE_TIME_MS rows=%d" % rows)
	await get_tree().process_frame
	var t2: int = Time.get_ticks_msec()
	lobby.call("_open_recipe_book")
	var t3: int = Time.get_ticks_msec()
	print("RECIPE_TIME_MS second_open=%d" % (t3 - t2))
	print("RECIPE_TIME_OK")
	get_tree().quit(0)
