extends Node
## Landing flow probe (2026-12-03). Spawns the real driver as a
## direct child of the window root and does nothing else: the
## driver survives the scene changes the landing flows perform
## (a probe that IS the current scene would be freed by the first
## change_scene_to_file). Run:
##   ~/godot/godot --headless --path <project> res://tests/landing_probe.tscn
## Prints LANDING_PROBE_OK on success, LANDING_PROBE_FAIL otherwise.
## The GameState save is snapshotted (raw file) and restored on exit.

func _ready() -> void:
	var driver := Node.new()
	driver.name = "LandingProbeDriver"
	driver.set_script(load("res://tests/landing_flow_driver.gd"))
	# Deferred: the probe root is still setting up children in
	# _ready, so an immediate add_child to the window root fails.
	get_tree().root.add_child.call_deferred(driver)
