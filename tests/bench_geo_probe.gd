extends Node
## One-off geometry dump for the bench card overflow (2026-12-01).
## Run: godot --headless --path <project> res://tests/bench_geo_probe.tscn
## Prints panel/scroll/grid/card/label rects, then quits.

var _gs: Node = null
var _battle: Battle = null


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var b: Battle = _battle
	b.debug_simulate()
	for tid in ["1-A", "1-C", "1-E", "1-G"]:
		b._bench_add(b.data.tower(tid), 0)
	b._refresh_bench()
	await get_tree().process_frame
	await get_tree().process_frame
	print("[geo] viewport ", get_viewport().get_visible_rect().size)
	print("[geo] bottom panel size=", b._bench_bottom_panel.size, " offset_top=", b._bench_bottom_panel.offset_top)
	print("[geo] scroll size=", b._bench_scroll.size, " pos=", b._bench_scroll.position)
	print("[geo] grid size=", b._bench_box.size, " pos=", b._bench_box.position)
	for item in b._bench_box.get_children():
		if item is PanelContainer:
			var card: PanelContainer = item as PanelContainer
			print("[geo] card size=", card.size, " pos=", card.position, " global=", card.global_position, " min=", card.get_combined_minimum_size())
			for n in card.find_children("*", "Label", true, false):
				var l: Label = n as Label
				print("[geo]   label '", l.text, "' size=", l.size, " pos=", l.position, " global=", l.global_position, " min=", l.get_minimum_size(), " font=", l.get_theme_font_size("font_size"), " valign=", l.vertical_alignment)
			for n in card.find_children("*", "Control", true, false):
				var c: Control = n as Control
				if c.custom_minimum_size == Vector2(84, 84):
					print("[geo]   img_box size=", c.size, " pos=", c.position)
			break
	get_tree().quit(0)
