class_name SkillTreeView
extends Control
## Renders the Lucky Defense skill tree (SkillTreeData) as a compact
## mind-map: center 유저, left 마법·정령, right 현대공학.
## Connection lines are drawn in _draw(); tower nodes are circular
## Buttons (hover AND click show the info line — PC-first, Steam).
## Upgrade boxes (파워 / 공격속도 or 공격범위 / 용량, each 1/3)
## sit on the midpoint of every tower-to-tower edge, including the
## 화염 기계 merge edge. STATE (2026-12-02, worker A): the lobby
## calls apply_state() with the GameState snapshot, and the view
## recolors every node (locked / available / unlocked / completed),
## shows the real upgrade levels in the edge boxes, and a status
## label under each node. The view itself never spends anything —
## unlocks/upgrades go through GameState from the lobby.
##
## FIT (2026-12-02, skill-window UI): the whole 34-node tree fits
## one screen with NO scrolling. The layout is a compact grid
## (BASE_SIZE 1100x288, node 40px, magic pitch 128 / eng pitch
## 100, row pitch 54) derived from the lane ORDER only — the
## diagram's 3400x960 coordinates are not used here (they live in
## SkillTreeData for the reference diagram). The grid is sized to
## the panel's real tree area (measured 1128x278 at 1280x720 —
## the panel chrome takes the rest), and on resize the view scales
## the grid down to fit its rect (scale <= 1, centered), so the
## tree never clips even when the lobby's detail line grows to 3
## lines. Lane headers were dropped in the compact layout (no
## room between the 54px rows); the lane name + track still show
## in the info line on hover/click. The two footer lines are
## joined into one 8px line for the same reason.
##
## BLIND (2026-12-02, skill-window UI — REVISED same night, user:
## "아예 안보이게 하면 어떡하냐"): ALL 34 nodes are ALWAYS visible
## so the player can see the whole tree and plan. A node whose
## prereqs are not COMPLETED (all 3 tracks 3/3) is BLINDED, not
## hidden: dim grey border + faint bg + dim name + "잠김" status,
## still clickable for its info/prereq detail. Edges to a blinded
## node draw in a dim line color, blinded edge boxes show 0/3
## dimmed. (The old rule hid locked nodes + their lines/boxes
## entirely — fresh state showed only the 9 lane-first nodes.)

signal node_chosen(node: Dictionary)
signal node_hovered(node: Dictionary)

## Compact grid (design units — see _relayout for the fit scale).
const BASE_SIZE := Vector2(1100, 288)
const NODE_SIZE := 40.0
const NODE_R := NODE_SIZE * 0.5
const LINE_COLOR := Color(0.62, 0.62, 0.62)
const BLIND_LINE_COLOR := Color(0.32, 0.32, 0.34) # edges touching a blinded (locked) node
const HUB_SIZE := 48.0
const USER_SIZE := 64.0
const MAGIC_PITCH := 128.0
const ENG_PITCH := 100.0
const ROW_PITCH := 54.0
const TOP_Y := 24.0
const ENG_ROW_OFFSET := 26.0
const CENTER_X := 550.0
const CENTER_Y := 132.0
const MAGIC_HUB_X := 486.0
const ENG_HUB_X := 614.0
const MAGIC_COL0_X := 434.0
const ENG_COL0_X := 666.0
## Eng lanes fan out: each lane's first node sits 18px further
## right than the one above it. Without the fan, the hub -> first
## node lines to the lower eng lanes would be nearly vertical and
## cross the first nodes of the lanes above (all eng first nodes
## share one column, only ~38px from the hub).
const ENG_LANE_DX := 16.0

var _lines: Array = [] # Array of {a, b, from_tower, to_tower, visible}
var _nodes: Dictionary = {} # id -> node dict (SkillTreeData)
var _node_buttons: Dictionary = {} # lane node id -> Button
var _node_colors: Dictionary = {} # lane node id -> Color (lane color)
var _node_status_labels: Dictionary = {} # lane node id -> Label
var _node_flags: Dictionary = {} # lane node id -> flag string
var _upgrade_labels: Dictionary = {} # from lane node id -> Label (edge box text)
var _upgrade_panels: Dictionary = {} # from lane node id -> PanelContainer (edge box)
var _upgrade_edge_to: Dictionary = {} # from lane node id -> to tower id
var _merge_note: Label = null
var _fit_items: Array = [] # {c, pos, size, font} — base rects, scaled in _relayout
var _scale: float = 1.0
var _offset: Vector2 = Vector2.ZERO
var _statuses: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(200, 100)
	_nodes = SkillTreeData.nodes_by_id()
	_build()
	_update_visibility()
	_relayout()
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_relayout()
		queue_redraw()


func _draw() -> void:
	for ln in _lines:
		if not bool(ln.get("visible", true)):
			continue
		var col: Color = BLIND_LINE_COLOR if bool(ln.get("blind", false)) else LINE_COLOR
		draw_line(_xform(ln["a"]), _xform(ln["b"]), col, maxf(1.0, 1.5 * _scale))


func _xform(p: Vector2) -> Vector2:
	return _offset + p * _scale


## Fit the compact grid into the view's rect: scale down (never
## up) and center. Called on resize and after _build.
func _relayout() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var s: float = minf(size.x / BASE_SIZE.x, size.y / BASE_SIZE.y)
	_scale = minf(s, 1.0)
	_offset = (size - BASE_SIZE * _scale) * 0.5
	for it in _fit_items:
		var c: Control = it["c"] as Control
		if c == null:
			continue
		c.position = _offset + (it["pos"] as Vector2) * _scale
		c.size = (it["size"] as Vector2) * _scale
		var fs: int = int(it["font"])
		if fs > 0:
			c.add_theme_font_size_override("font_size", maxi(7, int(round(fs * _scale))))


func _fit_add(c: Control, pos: Vector2, sz: Vector2, font_size: int) -> void:
	_fit_items.append({"c": c, "pos": pos, "size": sz, "font": font_size})
	c.position = pos
	c.size = sz
	if font_size > 0:
		c.add_theme_font_size_override("font_size", font_size)


## Compact node position from lane order only (never the diagram's
## 3400x960 coordinates). Magic lanes stack top-to-bottom on the
## left, eng lanes on the right; the 태엽 lane bends down at its
## 4th node (용광로 발리스타) onto the 화염 기계 row, like the
## diagram. `magic_i` / `eng_i` are the lane's index within its side.
func _node_pos(side: String, side_i: int, i: int) -> Vector2:
	var y: float = TOP_Y + float(side_i) * ROW_PITCH
	if side == "eng":
		y += ENG_ROW_OFFSET
		if side_i == 0 and i >= 3:
			y += ROW_PITCH # 태엽 lane bend at 용광로 발리스타
		return Vector2(ENG_COL0_X + float(side_i) * ENG_LANE_DX + float(i) * ENG_PITCH, y)
	return Vector2(MAGIC_COL0_X - float(i) * MAGIC_PITCH, y)


func _build() -> void:
	# --- Center: 유저 square + the two hub circles. ---
	_add_center_box()
	_add_hub(Vector2(MAGIC_HUB_X, CENTER_Y), "마법·정령", Color(0.478, 0.353, 0.878))
	_add_hub(Vector2(ENG_HUB_X, CENTER_Y), "현대공학", Color(0.784, 0.588, 0.157))
	_lines.append({"a": Vector2(CENTER_X - USER_SIZE * 0.5, CENTER_Y), "b": Vector2(MAGIC_HUB_X + HUB_SIZE * 0.5, CENTER_Y), "from_tower": "", "to_tower": "", "visible": true})
	_lines.append({"a": Vector2(CENTER_X + USER_SIZE * 0.5, CENTER_Y), "b": Vector2(ENG_HUB_X - HUB_SIZE * 0.5, CENTER_Y), "from_tower": "", "to_tower": "", "visible": true})
	# --- Lanes: nodes, edges + upgrade boxes. ---
	var magic_i: int = 0
	var eng_i: int = 0
	for lane in SkillTreeData.lanes():
		var side: String = str(lane["side"])
		var side_i: int = magic_i if side == "magic" else eng_i
		if side == "magic":
			magic_i += 1
		else:
			eng_i += 1
		var hub := Vector2(MAGIC_HUB_X, CENTER_Y) if side == "magic" else Vector2(ENG_HUB_X, CENTER_Y)
		var nodes: Array = lane["nodes"]
		var first_pos: Vector2 = _node_pos(side, side_i, 0)
		var first_tower: String = SkillTreeData.tower_id_for_lane_node(str((nodes[0] as Dictionary)["id"]))
		if side == "magic":
			_lines.append({"a": hub + Vector2(-HUB_SIZE * 0.5, 0), "b": first_pos + Vector2(NODE_R, 0), "from_tower": "", "to_tower": first_tower, "visible": true})
		else:
			_lines.append({"a": hub + Vector2(HUB_SIZE * 0.5, 0), "b": first_pos + Vector2(-NODE_R, 0), "from_tower": "", "to_tower": first_tower, "visible": true})
		for i in range(nodes.size()):
			var n: Dictionary = nodes[i]
			var pos: Vector2 = _node_pos(side, side_i, i)
			_add_node(n, pos)
			if i + 1 < nodes.size():
				var nxt: Dictionary = nodes[i + 1]
				var nxt_pos: Vector2 = _node_pos(side, side_i, i + 1)
				var from_tower: String = SkillTreeData.tower_id_for_lane_node(str(n["id"]))
				var to_tower: String = SkillTreeData.tower_id_for_lane_node(str(nxt["id"]))
				_lines.append({"a": pos, "b": nxt_pos, "from_tower": from_tower, "to_tower": to_tower, "visible": true})
				_add_upgrade_box((pos + nxt_pos) * 0.5, str(lane["track"]), str(n["id"]), to_tower, side, 0.0)
	# --- Merge edge: 플라즈마 용광로 -> 용광로 발리스타. ---
	for e in SkillTreeData.merge_edges():
		var from_pos: Vector2 = _node_pos("eng", 1, 1) # flame-2
		var to_pos: Vector2 = _node_pos("eng", 0, 3) # clockwork-4
		var from_tower: String = SkillTreeData.tower_id_for_lane_node(str(e["from"]))
		var to_tower: String = SkillTreeData.tower_id_for_lane_node(str(e["to"]))
		_lines.append({"a": from_pos, "b": to_pos, "from_tower": from_tower, "to_tower": to_tower, "visible": true})
		# The merge edge belongs to the 화염 기계 lane (공격범위 track);
		# its upgrade box shows 플라즈마 용광로's levels. Dropped 14px
		# below the edge midpoint so it never overlaps the
		# 개틀링 발리스타 -> 용광로 발리스타 box above it or the
		# 진동 lane's nodes below it.
		_add_upgrade_box((from_pos + to_pos) * 0.5, "공격범위", str(e["from"]), to_tower, "eng", 14.0)
	# --- Merge note + footer line (from the diagram, joined). ---
	var merge_note := Label.new()
	merge_note.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	merge_note.add_theme_color_override("font_color", Color(0.784, 0.588, 0.157))
	merge_note.text = "합류 후 분기 없음"
	merge_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	merge_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(merge_note)
	_merge_note = merge_note
	_fit_add(merge_note, Vector2(990, 126), Vector2(100, 16), 9)
	_add_footer_label(SkillTreeData.FOOTER_LINE_1 + " " + SkillTreeData.FOOTER_LINE_2, 276)


## Apply a GameState snapshot: statuses maps tower id ->
## {"status": "locked"|"available"|"unlocked"|"completed",
## "power": int, "middle": int, "capacity": int, "selected": bool}.
## Missing entries default to locked / 0 (except lane-first nodes,
## which are available). Recolors every node, rewrites every edge
## upgrade box with the real levels, updates the status label under
## each node, and applies the blind styling (locked nodes dimmed,
## never hidden).
func apply_state(statuses: Dictionary) -> void:
	_statuses = statuses
	for lane in SkillTreeData.lanes():
		var nodes: Array = lane["nodes"]
		for i in range(nodes.size()):
			var n: Dictionary = nodes[i]
			var lane_id: String = str(n["id"])
			var tower_id: String = SkillTreeData.tower_id_for_lane_node(lane_id)
			var st: Dictionary = statuses.get(tower_id, {}) as Dictionary
			var status: String = str(st.get("status", _default_status(tower_id)))
			var selected: bool = bool(st.get("selected", false))
			var b: Button = _node_buttons.get(lane_id, null) as Button
			if b != null:
				_apply_node_style(b, _node_colors.get(lane_id, Color(0.6, 0.6, 0.6)) as Color, status, selected)
			var sl: Label = _node_status_labels.get(lane_id, null) as Label
			if sl != null:
				sl.text = _status_text(status, str(_node_flags.get(lane_id, "")))
				sl.add_theme_color_override("font_color", _status_color(status))
			# The edge box after this node shows THIS node's levels
			# (the merge edge box is keyed by "flame-2" the same
			# way; nodes with no outgoing box simply have no label).
			var ul: Label = _upgrade_labels.get(lane_id, null) as Label
			if ul != null:
				# Capacity denominator is the tier cap (T1 3, T2+ 1)
				# so a capped T2+ box reads "용량 1/1", not "1/3".
				var cap_max: int = SkillTreeData.capacity_max_level(SkillTreeData.tier_for(tower_id))
				ul.text = "파워 %d/3\n%s %d/3\n용량 %d/%d" % [
					int(st.get("power", 0)), _short_track(str(lane["track"])), int(st.get("middle", 0)), int(st.get("capacity", 0)), cap_max,
				]
	_update_visibility()
	queue_redraw()


## Default status when a snapshot has no entry: lane-first nodes
## (no prereqs) are available, everything else is locked.
func _default_status(tower_id: String) -> String:
	return "available" if SkillTreeData.prereqs_for(tower_id).is_empty() else "locked"


func _short_track(track: String) -> String:
	return "속도" if track == "공격속도" else "범위"


## Blind (not hide): every node, edge line and upgrade box is
## always visible. A "locked" node is BLINDED — dim style from
## _apply_node_style (faint bg, grey border, dim name) + "잠김"
## status, still clickable for info. Edges touching a blinded
## node draw dim (see _draw); blinded edge boxes show 0/3 dimmed.
## Center lines (user <-> hubs) and hub -> first-node lines are
## never blinded — first nodes have no prereqs.
func _update_visibility() -> void:
	var blind: Dictionary = {}
	for lane in SkillTreeData.lanes():
		for n in lane["nodes"]:
			var lane_id: String = str((n as Dictionary)["id"])
			var tower_id: String = SkillTreeData.tower_id_for_lane_node(lane_id)
			var st: Dictionary = _statuses.get(tower_id, {}) as Dictionary
			var status: String = str(st.get("status", _default_status(tower_id)))
			blind[tower_id] = status == "locked"
	for lane in SkillTreeData.lanes():
		for n in lane["nodes"]:
			var lane_id: String = str((n as Dictionary)["id"])
			var b: Button = _node_buttons.get(lane_id, null) as Button
			if b != null:
				b.visible = true
			var sl: Label = _node_status_labels.get(lane_id, null) as Label
			if sl != null:
				sl.visible = true
	for from_lane_id in _upgrade_edge_to.keys():
		var from_tower: String = SkillTreeData.tower_id_for_lane_node(str(from_lane_id))
		var to_tower: String = str(_upgrade_edge_to[from_lane_id])
		var b2: bool = bool(blind.get(from_tower, false)) or bool(blind.get(to_tower, false))
		var dim: Color = Color(0.6, 0.6, 0.6, 0.75) if b2 else Color.WHITE
		var panel: PanelContainer = _upgrade_panels.get(from_lane_id, null) as PanelContainer
		if panel != null:
			panel.visible = true
			panel.modulate = dim
		var ul: Label = _upgrade_labels.get(from_lane_id, null) as Label
		if ul != null:
			ul.visible = true
			ul.modulate = dim
	for ln in _lines:
		var f: String = str(ln.get("from_tower", ""))
		var t: String = str(ln.get("to_tower", ""))
		ln["visible"] = true
		ln["blind"] = (not f.is_empty() and bool(blind.get(f, false))) or (not t.is_empty() and bool(blind.get(t, false)))
	# The merge note is a static hint — always visible.
	if _merge_note != null:
		_merge_note.visible = true


func _status_text(status: String, flag: String) -> String:
	var base: String = {"locked": "잠김", "available": "해금 가능", "unlocked": "해금됨", "completed": "완료"}.get(status, "잠김")
	if flag == SkillTreeData.FLAG_PROPOSAL:
		return base + " · 제안"
	if flag == SkillTreeData.FLAG_NEW:
		return base + " · 신규"
	return base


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


## Node button style for one state. Locked nodes are BLINDED, not
## hidden (see _update_visibility): the locked style below is the
## blind look — faint bg, grey border, dim name — so the whole
## tree stays visible while locked nodes read as "not yet".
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
	l.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, Vector2(0, y), Vector2(BASE_SIZE.x, 12), 8)


func _add_center_box() -> void:
	var panel := PanelContainer.new()
	var col: Color = DesignTokens.TEXT_PRIMARY
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.15, 0.13)
	sb.border_color = col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	_fit_add(panel, Vector2(CENTER_X - USER_SIZE * 0.5, CENTER_Y - USER_SIZE * 0.5), Vector2(USER_SIZE, USER_SIZE), 0)
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.text = "유저"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, Vector2(CENTER_X - USER_SIZE * 0.5, CENTER_Y - USER_SIZE * 0.5), Vector2(USER_SIZE, USER_SIZE), 11)


func _add_hub(pos: Vector2, text: String, color: Color) -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.16)
	sb.border_color = color
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(int(HUB_SIZE * 0.5))
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	_fit_add(panel, pos - Vector2(HUB_SIZE * 0.5, HUB_SIZE * 0.5), Vector2(HUB_SIZE, HUB_SIZE), 0)
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, pos - Vector2(HUB_SIZE * 0.5, HUB_SIZE * 0.5), Vector2(HUB_SIZE, HUB_SIZE), 9)


func _add_node(n: Dictionary, pos: Vector2) -> void:
	var col: Color = n["color"]
	var b := Button.new()
	b.text = str(n["name"])
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_apply_node_style(b, col, "locked", false)
	var node_copy: Dictionary = n
	b.pressed.connect(func() -> void: node_chosen.emit(node_copy))
	b.mouse_entered.connect(func() -> void: node_hovered.emit(node_copy))
	add_child(b)
	_fit_add(b, pos - Vector2(NODE_R, NODE_R), Vector2(NODE_SIZE, NODE_SIZE), 9)
	_node_buttons[str(n["id"])] = b
	_node_colors[str(n["id"])] = col
	_node_flags[str(n["id"])] = str(n.get("flag", ""))
	# Status label under the node (apply_state fills the text; the
	# [제안]/신규 flag is appended to the same line — there is no
	# room for a second tag row at the 54px row pitch).
	var sl := Label.new()
	sl.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	sl.add_theme_color_override("font_color", Color(0.55, 0.58, 0.62))
	sl.text = "잠김"
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sl)
	_fit_add(sl, pos + Vector2(-48, NODE_R + 2), Vector2(96, 11), 9)
	_node_status_labels[str(n["id"])] = sl


## One panel with the 3 upgrade lines for one edge, centered on
## `mid` (the edge midpoint, plus `y_offset` for the merge edge).
## Width follows the side's node pitch (magic 76 / eng 48); the
## text is the short form ("파워 0/3" — no "+" or "·", the detail
## line keeps the full wording). One Label, not three — Korean text
## shaping is ~7ms per Label (see lobby recipe book note), and 26
## edges x 3 labels would cost the first open ~0.5s for nothing.
## `from_lane_id` is the lane node the edge leaves: apply_state()
## writes THAT node's real levels into this label.
func _add_upgrade_box(mid: Vector2, track: String, from_lane_id: String, to_tower: String, side: String, y_offset: float) -> void:
	var box_w: float = 80.0 if side == "magic" else 56.0
	var box_h: float = 40.0 if side == "magic" else 36.0
	var font_size: int = 9 if side == "magic" else 8
	var box_pos: Vector2 = mid + Vector2(0, y_offset) - Vector2(box_w * 0.5, box_h * 0.5)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = DesignTokens.SURFACE
	sb.border_color = DesignTokens.OUTLINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	_fit_add(panel, box_pos, Vector2(box_w, box_h), 0)
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Regular.otf") as Font)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.text = "파워 0/3\n%s 0/3\n용량 0/%d" % [_short_track(track), SkillTreeData.capacity_max_level(SkillTreeData.tier_for(SkillTreeData.tower_id_for_lane_node(from_lane_id)))]
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, box_pos, Vector2(box_w, box_h), font_size)
	_upgrade_labels[from_lane_id] = l
	_upgrade_panels[from_lane_id] = panel
	_upgrade_edge_to[from_lane_id] = to_tower
