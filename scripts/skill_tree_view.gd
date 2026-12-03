class_name SkillTreeView
extends Control
## Renders the Lucky Defense skill tree (SkillTreeData) as a wide
## scrollable mind-map: center 유저, left 마법·정령, right 현대공학.
## Connection lines are drawn in _draw(); tower nodes are circular
## Buttons (hover AND click show the info line — PC-first, Steam).
## Upgrade boxes (파워+ / 공격속도+ or 공격범위+ / 용량+, each 1/3)
## sit on the midpoint of every tower-to-tower edge, including the
## 화염 기계 merge edge. STATE (2026-12-02, worker A): the lobby
## calls apply_state() with the GameState snapshot, and the view
## recolors every node (locked / available / unlocked / completed),
## shows the real upgrade levels in the edge boxes, and a status
## label under each node. The view itself never spends anything —
## unlocks/upgrades go through GameState from the lobby.

signal node_chosen(node: Dictionary)
signal node_hovered(node: Dictionary)

const NODE_SIZE := 96.0
const NODE_R := NODE_SIZE * 0.5
const LINE_COLOR := Color(0.62, 0.62, 0.62)
const HUB_SIZE := 90.0

var _lines: Array = [] # Array of [from: Vector2, to: Vector2]
var _nodes: Dictionary = {} # id -> node dict (SkillTreeData)
var _node_buttons: Dictionary = {} # lane node id -> Button
var _node_colors: Dictionary = {} # lane node id -> Color (lane color)
var _node_status_labels: Dictionary = {} # lane node id -> Label
var _upgrade_labels: Dictionary = {} # from lane node id -> Label (edge box text)


func _ready() -> void:
	custom_minimum_size = SkillTreeData.CONTENT_SIZE
	size = SkillTreeData.CONTENT_SIZE
	_nodes = SkillTreeData.nodes_by_id()
	_build()
	queue_redraw()


func _draw() -> void:
	for ln in _lines:
		draw_line(ln[0], ln[1], LINE_COLOR, 1.5)


func _build() -> void:
	var lanes: Array = SkillTreeData.lanes()
	# --- Center: 유저 square + the two hub circles. ---
	_add_center_box()
	_add_hub(SkillTreeData.MAGIC_HUB_POS, "마법·정령", Color(0.478, 0.353, 0.878))
	_add_hub(SkillTreeData.ENG_HUB_POS, "현대공학", Color(0.784, 0.588, 0.157))
	_lines.append([SkillTreeData.USER_POS + Vector2(-50, 0), SkillTreeData.MAGIC_HUB_POS + Vector2(HUB_SIZE * 0.5, 0)])
	_lines.append([SkillTreeData.USER_POS + Vector2(50, 0), SkillTreeData.ENG_HUB_POS + Vector2(-HUB_SIZE * 0.5, 0)])
	# --- Lanes: header label, nodes, edges + upgrade boxes. ---
	for lane in lanes:
		var header := Label.new()
		header.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
		header.add_theme_font_size_override("font_size", 14)
		header.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
		header.text = "%s · %s" % [str(lane["name"]), str(lane["track"])]
		header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var lp: Vector2 = lane["label_pos"]
		header.position = Vector2(lp.x - 160, lp.y - 14)
		header.size = Vector2(320, 22)
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(header)
		var nodes: Array = lane["nodes"]
		# Hub -> first node of the lane.
		var hub: Vector2 = SkillTreeData.MAGIC_HUB_POS if str(lane["side"]) == "magic" else SkillTreeData.ENG_HUB_POS
		var first_pos: Vector2 = (nodes[0] as Dictionary)["pos"]
		if str(lane["side"]) == "magic":
			_lines.append([hub + Vector2(-HUB_SIZE * 0.5, 0), first_pos + Vector2(NODE_R, 0)])
		else:
			_lines.append([hub + Vector2(HUB_SIZE * 0.5, 0), first_pos + Vector2(-NODE_R, 0)])
		for i in range(nodes.size()):
			var n: Dictionary = nodes[i]
			_add_node(n)
			if i + 1 < nodes.size():
				var nxt: Dictionary = nodes[i + 1]
				_lines.append([(n as Dictionary)["pos"], (nxt as Dictionary)["pos"]])
				_add_upgrade_box(((n as Dictionary)["pos"] + (nxt as Dictionary)["pos"]) * 0.5, str(lane["track"]), str(n["id"]))
	# --- Merge edge: 플라즈마 용광로 -> 용광로 발리스타. ---
	for e in SkillTreeData.merge_edges():
		var from_n: Dictionary = _nodes[str(e["from"])]
		var to_n: Dictionary = _nodes[str(e["to"])]
		_lines.append([from_n["pos"], to_n["pos"]])
		# The merge edge belongs to the 화염 기계 lane (공격범위 track);
		# its upgrade box shows 플라즈마 용광로's levels.
		_add_upgrade_box(e["mid"], "공격범위", str(e["from"]))
	# --- Merge note + footer lines (from the diagram). ---
	var merge_note := Label.new()
	merge_note.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	merge_note.add_theme_font_size_override("font_size", 11)
	merge_note.add_theme_color_override("font_color", Color(0.784, 0.588, 0.157))
	merge_note.text = "합류 후 분기 없음"
	merge_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	merge_note.position = Vector2(2860 - 100, 350)
	merge_note.size = Vector2(200, 18)
	merge_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(merge_note)
	_add_footer_label(SkillTreeData.FOOTER_LINE_1, 912)
	_add_footer_label(SkillTreeData.FOOTER_LINE_2, 936)


## Apply a GameState snapshot: statuses maps tower id ->
## {"status": "locked"|"available"|"unlocked"|"completed",
## "power": int, "middle": int, "capacity": int, "selected": bool}.
## Missing entries default to locked / 0. Recolors every node,
## rewrites every edge upgrade box with the real levels, and
## updates the status label under each node.
func apply_state(statuses: Dictionary) -> void:
	for lane in SkillTreeData.lanes():
		var nodes: Array = lane["nodes"]
		for i in range(nodes.size()):
			var n: Dictionary = nodes[i]
			var lane_id: String = str(n["id"])
			var tower_id: String = SkillTreeData.tower_id_for_lane_node(lane_id)
			var st: Dictionary = statuses.get(tower_id, {}) as Dictionary
			var status: String = str(st.get("status", "locked"))
			var selected: bool = bool(st.get("selected", false))
			var b: Button = _node_buttons.get(lane_id, null) as Button
			if b != null:
				_apply_node_style(b, _node_colors.get(lane_id, Color(0.6, 0.6, 0.6)) as Color, status, selected)
			var sl: Label = _node_status_labels.get(lane_id, null) as Label
			if sl != null:
				sl.text = _status_text(status)
				sl.add_theme_color_override("font_color", _status_color(status))
			# The edge box after this node shows THIS node's levels
			# (the merge edge box is keyed by "flame-2" the same
			# way; nodes with no outgoing box simply have no label).
			var ul: Label = _upgrade_labels.get(lane_id, null) as Label
			if ul != null:
				ul.text = "파워+ · %d/3\n%s+ · %d/3\n용량+ · %d/3" % [
					int(st.get("power", 0)), str(lane["track"]), int(st.get("middle", 0)), int(st.get("capacity", 0)),
				]


func _status_text(status: String) -> String:
	return {"locked": "잠김", "available": "해금 가능", "unlocked": "해금됨", "completed": "완료"}.get(status, "잠김")


func _status_color(status: String) -> Color:
	match status:
		"available":
			return DesignTokens.BRASS_LIGHT
		"unlocked":
			return DesignTokens.TEXT_PRIMARY
		"completed":
			return DesignTokens.ETHER
		_:
			return Color(0.55, 0.58, 0.62)


## Node button style for one state. Locked nodes stay clickable
## (clicking shows WHY they are locked) — they only look dim.
func _apply_node_style(b: Button, col: Color, status: String, selected: bool) -> void:
	var bg_a: float = 0.16
	var border: Color = col
	var border_w: int = 2
	match status:
		"locked":
			bg_a = 0.05
			border = Color(0.45, 0.46, 0.50)
		"available":
			bg_a = 0.30
			border = DesignTokens.BRASS_LIGHT
		"completed":
			bg_a = 0.45
			border = Color(0.98, 0.83, 0.45)
	if selected:
		border = DesignTokens.BRASS_LIGHT
		border_w = 3
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(col.r, col.g, col.b, bg_a)
	normal.border_color = border
	normal.set_border_width_all(border_w)
	normal.set_corner_radius_all(int(NODE_R))
	b.add_theme_stylebox_override("normal", normal)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(col.r, col.g, col.b, minf(bg_a + 0.16, 0.55))
	hover.border_color = DesignTokens.BRASS_LIGHT
	hover.set_border_width_all(border_w)
	hover.set_corner_radius_all(int(NODE_R))
	b.add_theme_stylebox_override("hover", hover)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(col.r, col.g, col.b, minf(bg_a + 0.29, 0.65))
	pressed.border_color = DesignTokens.BRASS_LIGHT
	pressed.set_border_width_all(border_w)
	pressed.set_corner_radius_all(int(NODE_R))
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", normal)
	b.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY if status != "locked" else Color(0.62, 0.65, 0.70))
	b.add_theme_color_override("font_hover_color", DesignTokens.TEXT_PRIMARY)
	b.add_theme_color_override("font_pressed_color", DesignTokens.TEXT_PRIMARY)


func _add_footer_label(text: String, y: float) -> void:
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Regular.otf") as Font)
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = Vector2(0, y)
	l.size = Vector2(SkillTreeData.CONTENT_SIZE.x, 20)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)


func _add_center_box() -> void:
	var panel := PanelContainer.new()
	var col: Color = DesignTokens.TEXT_PRIMARY
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.15, 0.13)
	sb.border_color = col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = SkillTreeData.USER_POS - Vector2(50, 50)
	panel.size = Vector2(100, 100)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	l.add_theme_font_size_override("font_size", 17)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.text = "유저"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.position = SkillTreeData.USER_POS - Vector2(50, 50)
	l.size = Vector2(100, 100)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)


func _add_hub(pos: Vector2, text: String, color: Color) -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.16)
	sb.border_color = color
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(int(HUB_SIZE * 0.5))
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = pos - Vector2(HUB_SIZE * 0.5, HUB_SIZE * 0.5)
	panel.size = Vector2(HUB_SIZE, HUB_SIZE)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.position = pos - Vector2(HUB_SIZE * 0.5, HUB_SIZE * 0.5)
	l.size = Vector2(HUB_SIZE, HUB_SIZE)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)


func _add_node(n: Dictionary) -> void:
	var col: Color = n["color"]
	var b := Button.new()
	b.text = str(n["name"])
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_apply_node_style(b, col, "locked", false)
	var pos: Vector2 = n["pos"]
	b.position = pos - Vector2(NODE_R, NODE_R)
	b.size = Vector2(NODE_SIZE, NODE_SIZE)
	var node_copy: Dictionary = n
	b.pressed.connect(func() -> void: node_chosen.emit(node_copy))
	b.mouse_entered.connect(func() -> void: node_hovered.emit(node_copy))
	add_child(b)
	_node_buttons[str(n["id"])] = b
	_node_colors[str(n["id"])] = col
	# Status label under the node (apply_state fills the text).
	var sl := Label.new()
	sl.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	sl.add_theme_font_size_override("font_size", 11)
	sl.add_theme_color_override("font_color", Color(0.55, 0.58, 0.62))
	sl.text = "잠김"
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sl.position = pos + Vector2(-48, NODE_R + 4)
	sl.size = Vector2(96, 16)
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sl)
	_node_status_labels[str(n["id"])] = sl
	# Flag tag under the status label (StyleBoxFlat has no dashed
	# border, so [제안]/신규 is a gold tag instead of a dashed
	# outline).
	var flag: String = str(n.get("flag", ""))
	if flag != "":
		var tag := Label.new()
		tag.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
		tag.add_theme_font_size_override("font_size", 11)
		tag.add_theme_color_override("font_color", Color(0.784, 0.588, 0.157))
		tag.text = "제안" if flag == SkillTreeData.FLAG_PROPOSAL else "신규"
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.position = pos + Vector2(-48, NODE_R + 22)
		tag.size = Vector2(96, 16)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tag)


## One 96x68 panel with the 3 upgrade lines for one edge, centered
## on `mid` (the edge midpoint). One Label, not three — Korean text
## shaping is ~7ms per Label (see lobby recipe book note), and 26
## edges x 3 labels would cost the first open ~0.5s for nothing.
## `from_lane_id` is the lane node the edge leaves: apply_state()
## writes THAT node's real levels into this label.
func _add_upgrade_box(mid: Vector2, track: String, from_lane_id: String) -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = DesignTokens.SURFACE
	sb.border_color = DesignTokens.OUTLINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = mid - Vector2(48, 34)
	panel.size = Vector2(96, 68)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Regular.otf") as Font)
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.text = "파워+ · 0/3\n%s+ · 0/3\n용량+ · 0/3" % track
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.position = mid - Vector2(48, 34)
	l.size = Vector2(96, 68)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_upgrade_labels[from_lane_id] = l
