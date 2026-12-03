extends Node
## Minimal probe (2026-12-03): skill-upgrade multipliers as the battle
## reads them from GameState. The smoke test reported power Lv2 = 1.00
## (expected 1.2); this isolates whether the wiring works at all.
## Run: godot --headless --path . res://tests/skill_mult_probe.tscn

var _fails: int = 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("[mult] PASS ", label)
	else:
		_fails += 1
		print("[mult] FAIL ", label)


func _ready() -> void:
	var gs: Node = get_tree().root.get_node_or_null("GameState")
	_check(gs != null, "GameState autoload present")
	if gs == null:
		print("MULT_PROBE_DONE fails=%d" % _fails)
		get_tree().quit()
		return
	gs.set("skill_unlocked", {"1-A": true, "1-C": true})
	gs.set("skill_upgrades", {"1-A": {"power": 2, "middle": 1, "capacity": 2}, "1-C": {"power": 0, "middle": 1, "capacity": 0}})
	gs.set("selected_stage", "stage-1")
	gs.set("evolution_stones", 2)
	gs.set("gold", 0)
	gs.set("cleared_stages", [])
	gs.set("evo_stone_stages", [])
	gs.set("checkpoint", {})
	gs.call("save_game")
	var packed: PackedScene = load("res://scenes/main.tscn")
	var b: Node = packed.instantiate()
	add_child(b)
	await get_tree().process_frame
	_check(b.get("_gs") == gs, "battle._gs is the same GameState instance")
	var t1a: Tower = Tower.new()
	t1a.setup(b.data.tower("1-A"), Vector2i(0, 0))
	_check(absf(b._skill_damage_mult(t1a) - 1.2) < 0.001, "power Lv2 = x1.2 (got %.2f)" % b._skill_damage_mult(t1a))
	_check(absf(b._skill_speed_mult(t1a) - 1.1) < 0.001, "speed Lv1 = x1.1 (got %.2f)" % b._skill_speed_mult(t1a))
	_check(absf(b._skill_range_mult(t1a) - 1.0) < 0.001, "range 1.0 for speed lane (got %.2f)" % b._skill_range_mult(t1a))
	var t1c: Tower = Tower.new()
	t1c.setup(b.data.tower("1-C"), Vector2i(0, 0))
	_check(absf(b._skill_range_mult(t1c) - 1.1) < 0.001, "range Lv1 = x1.1 (got %.2f)" % b._skill_range_mult(t1c))
	_check(b._skill_max_units("1-A") == 3, "capacity Lv2 = 3 units (got %d)" % b._skill_max_units("1-A"))
	print("MULT_PROBE_DONE fails=%d" % _fails)
	get_tree().quit()
