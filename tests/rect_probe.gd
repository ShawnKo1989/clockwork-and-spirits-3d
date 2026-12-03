extends Node
func _ready() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	var b: Battle = packed.instantiate()
	add_child(b)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	b.debug_simulate()
	for tid in ["1-B", "1-C", "1-D", "1-E", "2-A", "2-B", "3-A"]:
		b._bench_add(b.data.tower(tid), 0)
	b._refresh_bench()
	await get_tree().process_frame
	await get_tree().process_frame
	_print(b, "collapsed")
	(b.get("_bench_expand_button") as Button).pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	_print(b, "expanded")
	get_tree().quit(0)

func _print(b: Battle, tag: String) -> void:
	for n in ["_bench_bottom_panel", "_summon_button", "_start_button", "_prep_label", "_bench_expand_button", "_bench_scroll", "_rune_bar", "_npc_shortcut_box"]:
		var c: Control = b.get(n) as Control
		var r: Rect2 = c.get_global_rect()
		print("[rect:%s] %s pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [tag, n, r.position.x, r.position.y, r.size.x, r.size.y])
	var box: Container = b.get("_bench_box") as Container
	for i in range(box.get_child_count()):
		var ch: Control = box.get_child(i) as Control
		if ch != null and ch is PanelContainer:
			var r2: Rect2 = ch.get_global_rect()
			print("[rect:%s] bench_card[%d] pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [tag, i, r2.position.x, r2.position.y, r2.size.x, r2.size.y])
