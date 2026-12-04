class_name SkillTreeView
extends Control
## Renders the Lucky Defense skill tree (SkillTreeData) as a
## mind-map: center 유저, left 마법·정령, right 현대공학.
## Connection lines are drawn in _draw().
##
## FULLSCREEN UI (2026-12-03, user: "업그레이드창을 팝업창보다는
## 전체화면으로 봤으면 좋겠는데"): the lobby shows this view in a
## FULLSCREEN overlay (no more 1220x672 popup panel) — the view
## fills the tree host and the map is bigger, so nodes are readable
## as icons. The old "whole tree fits one screen, NO scrolling"
## rule (2026-12-02) is SUPERSEDED by this round: the grid is
## 2400x960 design units at a minimum zoom of 0.70 (icons stay
## >= ~45px), and the player pans with RIGHT-CLICK + DRAG when
## the map is larger than the host.
##
## REDESIGN (2026-12-03, user: "지금 스킬트리가 설명글을 방해하고
## 가려버려 가리지 않게 확장형으로 공간 크게 써서 만들고, 마우스
## 우클릭 후 화면 상하좌우 움직일수 있게 만들어야되" + "너무
## 한눈에 보일 필요없어. 공간을 크고 넓게 써" + "너무 크게 넓은
## 감이 있으니까 조금만 줄여서 구현해"): canvas 1800x660 ->
## 2400x960 (preview 2700x1080 x 0.889, user-approved preview
## scaled down slightly). All design positions are the old ones
## scaled around the old canvas center (900,330) to the new center
## (1200,480) by (4/3, 16/11); node sizes stay 64/48px, only the
## whitespace grows. clip_contents = true on this view, so tree
## content can never paint outside its host rect — the hint line,
## info/detail lines and buttons live OUTSIDE the host in the
## lobby's vbox, so with clipping they are structurally unreachable
## at any pan offset. Verified by tests/skill_tree_redesign_shot.gd
## (SKILL_TREE_REDESIGN_SHOT_OK): overlap checks at center + all
## four pan extremes, drag-to-extreme pan, tooltip, recenter,
## close.
##
## ICONS (2026-12-03): nodes are ICONS, not text — each node button
## shows its tower illustration (assets/art/towers/<stem>.webp,
## same stems as the lobby gallery's TOWER_ART). No name text on
## the node at all; only a one-word status label under it
## (잠김 / 해금 가능 / 해금됨 / 완료) and a small tier pip (T1..T5).
## A BLINDED (locked) node shows the black silhouette
## (sil_<stem>.png, same as the gallery's locked cards) instead of
## the color art.
##
## TOOLTIP (2026-12-03): hovering a node shows a floating tooltip
## next to the mouse with the full detail — name, lane · tier,
## status, unlock cost (진화석 1개), next-level upgrade costs
## (gold per track), effects at the current levels, and the unlock
## condition (prereq towers + whether each is completed). The
## bottom info line in the lobby still updates on hover/click.
##
## PANNING (2026-12-03): hold the RIGHT mouse button and drag to
## move the map up/down/left/right. The pan offset is clamped so
## the map can never be dragged completely out of view. Call
## reset_view() to re-center (the lobby does this every time the
## window opens, and the "맵 중앙으로" button does it on demand).
## Left-click still selects nodes (Button pressed) — panning never
## interferes, because it only tracks the right button.
##
## BLIND (2026-12-02, skill-window UI — REVISED same night, user:
## "아예 안보이게 하면 어떡하냐"): ALL 34 nodes are ALWAYS visible
## so the player can see the whole tree and plan. A node whose
## prereqs are not COMPLETED (all 3 tracks 3/3) is BLINDED, not
## hidden: dim grey border + faint bg + silhouette icon + "잠김"
## status, still clickable for its info/prereq detail. Edges to a
## blinded node draw in a dim line color, blinded edge boxes show
## 0/3 dimmed. (The old rule hid locked nodes + their lines/boxes
## entirely — fresh state showed only the 9 lane-first nodes.)

## PASSIVE BRANCHES (2026-12-03, user sketch + all-mob spawn
## skills): two branches above the center 유저 node — 몹 출현
## (13 independent nodes, no chain: S1 per-type x4 + one per
## stage S2..S10), 생명력 강화 (P-HP-25 -> P-HP-30 -> P-HP-40,
## chain). They are 48px monogram nodes (glyph + pip, no tower
## art) in an 8x2 grid (rows y 60 / 150) with fan lines down to
## 유저's top edge; the HP chain links horizontally. Defined in
## SkillTreeData.passive_nodes() (contract: data/skill_tree.json
## "passive_nodes"). They live in their own dicts
## (_passive_buttons etc.) — the 34 tower-node counts in the
## tests are untouched. Purchase / save is NOT implemented yet
## (GameState hook pending): until then the view shows spawn
## nodes + P-HP-25 as "해금 가능" and P-HP-30/40 as "잠김"
## (chain prereq shown in the tooltip); feed real states via
## set_passive_statuses().

signal node_chosen(node: Dictionary)
signal node_hovered(node: Dictionary)

## Design grid (design units — see _relayout for the zoom + pan).
## 2400x960: 64px icon nodes, magic pitch 240 / eng pitch 200,
## row pitch 133.8. The top band is a dedicated passive zone: 13
## spawn nodes in one row at y=101.8 feeding a "패시브" hub at
## (1173.3,203.6), HP chain down the center spine to 유저. Tower
## rows start at TOP_Y=290.9 so the passive fan never collides
## with lane nodes or upgrade boxes (redesign 2026-12-03: the old
## 2-row passive band above 유저 made 13 lines converge into a
## spiderweb). Spacing widened 2026-12-03 (user: nodes too
## cramped): row pitch 80 -> 92 -> 133.8, passive pitch 125 ->
## 135 -> 180, canvas 600 -> 660 -> 960 tall. At 1280x720 the
## fullscreen host is ~1168x396, so the fit zoom is ~0.41 —
## MIN_ZOOM 0.70 keeps icons >= 45px on screen and the rest is
## reached by panning.
const BASE_SIZE := Vector2(2400, 960)
const MIN_ZOOM := 0.70
const NODE_SIZE := 64.0
const NODE_R := NODE_SIZE * 0.5
const PASSIVE_SIZE := 48.0
const PASSIVE_R := PASSIVE_SIZE * 0.5
const LINE_COLOR := Color(0.62, 0.62, 0.62)
const BLIND_LINE_COLOR := Color(0.32, 0.32, 0.34) # edges touching a blinded (locked) node
const HUB_SIZE := 56.0
const USER_SIZE := 72.0
const MAGIC_PITCH := 240.0
const ENG_PITCH := 200.0
const ROW_PITCH := 133.8
const TOP_Y := 290.9
const ENG_ROW_OFFSET := 69.8
const CENTER_X := 1173.3
const CENTER_Y := 625.5
const MAGIC_HUB_X := 1066.7
const ENG_HUB_X := 1280.0
const MAGIC_COL0_X := 973.3
const ENG_COL0_X := 1373.3
## Eng lanes fan out: each lane's first node sits 26.7px further
## right than the one above it. Without the fan, the hub -> first
## node lines to the lower eng lanes would be nearly vertical and
## cross the first nodes of the lanes above (all eng first nodes
## share one column, only ~33px from the hub).
const ENG_LANE_DX := 26.7
## Lane-name labels: magic names sit left of the leftmost node,
## eng names right of the rightmost node (clockwork-5's right edge
## is 2205.3, so the eng labels start at 2240).
const MAGIC_LABEL_RECT := Rect2(10.7, 0, 189.3, 18)
const ENG_LABEL_X := 2240.0
const ENG_LABEL_W := 149.3

## Tower id -> illustration stem (mirrors the lobby gallery's
## TOWER_ART for the 34 tree towers; keep in sync when art is
## added).
const TOWER_ICON: Dictionary = {
	"1-A": "t-rust", "1-C": "t-crystal", "1-D": "t-fire",
	"1-E": "t-frost", "1-F": "t-spark", "1-H": "t-shadow",
	"2-A": "t-cannon", "2-B": "t-flamespray", "2-F": "t-magma",
	"2-G": "t-amplifier", "2-J": "t-gearcrusher",
	"2-K": "t-abyssaltar", "2-L": "t-vibmortar",
	"3-A": "t-ballista", "3-B": "t-furnace",
	"3-C": "t-snowtower", "3-D": "t-golem", "3-E": "t-obelisk",
	"3-F": "t-stele", "3-I": "t-gravlauncher", "3-J": "t-coil",
	"4-B": "t-ifrit", "4-C": "t-zeroguardian",
	"4-H": "t-storm",
	"4-I": "t-furnaceballista", "4-J": "t-gravbombard",
	"4-K": "t-railgun",
	"5-A": "t-omega", "5-B": "t-ra", "5-C": "t-skadi",
	"5-D": "t-akashic", "5-E": "t-tempest", "5-G": "t-blackhole",
	"5-H": "t-orbitcannon",
}

var _lines: Array = [] # Array of {a, b, from_tower, to_tower, visible}
var _nodes: Dictionary = {} # id -> node dict (SkillTreeData)
var _node_buttons: Dictionary = {} # lane node id -> Button
var _node_colors: Dictionary = {} # lane node id -> Color (lane color)
var _node_status_labels: Dictionary = {} # lane node id -> Label
var _node_flags: Dictionary = {} # lane node id -> flag string
var _upgrade_labels: Dictionary = {} # from lane node id -> Label (edge box text)
var _upgrade_panels: Dictionary = {} # from lane node id -> PanelContainer (edge box)
var _upgrade_edge_to: Dictionary = {} # from lane node id -> to tower id
var _user_box: PanelContainer = null # center 유저 panel (test anchor)
var _passive_buttons: Dictionary = {} # passive id -> Button
var _passive_status_labels: Dictionary = {} # passive id -> Label
var _passive_pos: Dictionary = {} # passive id -> Vector2 (design coords)
var _passive_statuses: Dictionary = {} # passive id -> "locked"|"available"|"unlocked"|"completed"
var _fit_items: Array = [] # {c, pos, size, font} — base rects, scaled in _relayout
var _scale: float = 1.0
var _offset: Vector2 = Vector2.ZERO # centered base offset (no pan)
var _pan_offset: Vector2 = Vector2.ZERO # right-drag pan (clamped)
var _panning: bool = false
var _statuses: Dictionary = {}
var _icon_cache: Dictionary = {} # path -> Texture2D (or null when missing)
var _tooltip: PanelContainer = null
var _tooltip_label: Label = null
var _tooltip_node: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(200, 100)
	# REDESIGN 2026-12-03: clip tree content to this view's rect —
	# nodes, lines, labels and upgrade boxes can never paint
	# outside the host onto the lobby's hint/info/detail lines or
	# buttons (those live outside the host in the lobby's vbox).
	clip_contents = true
	_nodes = SkillTreeData.nodes_by_id()
	_build()
	_build_tooltip()
	_update_visibility()
	_relayout()
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_relayout()
		queue_redraw()
	elif what == NOTIFICATION_VISIBILITY_CHANGED:
		if not visible:
			_hide_tooltip()
			_panning = false


func _draw() -> void:
	for ln in _lines:
		if not bool(ln.get("visible", true)):
			continue
		var col: Color = BLIND_LINE_COLOR if bool(ln.get("blind", false)) else LINE_COLOR
		for seg in _clipped_segments(ln["a"], ln["b"]):
			draw_line(_xform(seg[0]), _xform(seg[1]), col, maxf(1.0, 1.5 * _scale))


## LINE CLEANUP (2026-12-03, user: "스킬아이콘 위에 선이 지나가면
## 안되지. 안보이게 바꿔줘"): connection lines are drawn ONLY in
## the empty space between icons — never over an icon or a status
## label. Root cause: node buttons use a nearly transparent
## background (alpha 0.05-0.45), so the center-to-center lines
## drawn in _draw() showed THROUGH the discs — and the passive
## fan (13 nearly-horizontal lines from one row to a hub 70px
## below) crossed every intermediate spawn icon. Fix: every line
## is clipped against all occluders (node discs, hub discs, the
## 유저 box, status-label rects) with a 3px gap, so a line stops
## just short of an icon edge and resumes after it. The HP chain
## is the one place the geometry collides: its status labels sit
## exactly in the 12px gap between discs, so the HP labels moved
## to the LEFT of their nodes (right-aligned) and are NOT
## occluders — no line passes through their text.
const LINE_GAP := 3.0 # design px of clearance around every icon/label
var _occluders: Array = [] # {kind:"circle", c:Vector2, r:float} | {kind:"rect", rect:Rect2}


func _occlude_circle(c: Vector2, r: float) -> void:
	_occluders.append({"kind": "circle", "c": c, "r": r + LINE_GAP})


func _occlude_rect(rect: Rect2) -> void:
	_occluders.append({"kind": "rect", "rect": rect.grow(LINE_GAP)})


func _clamp_interval(t0: float, t1: float) -> Array:
	if t1 < 0.0 or t0 > 1.0:
		return []
	return [maxf(t0, 0.0), minf(t1, 1.0)]


## Covered parameter interval [t0,t1] (clamped to [0,1]) of the
## segment a -> a + d for one occluder; [] when it never covers.
func _occluder_interval(a: Vector2, d: Vector2, len2: float, occ: Dictionary) -> Array:
	if str(occ.get("kind", "")) == "circle":
		var c: Vector2 = occ["c"]
		var r: float = float(occ["r"])
		var oc: Vector2 = a - c
		var bq: float = 2.0 * d.dot(oc)
		var cq: float = oc.length_squared() - r * r
		var disc: float = bq * bq - 4.0 * len2 * cq
		if disc < 0.0:
			return []
		var sq: float = sqrt(disc)
		return _clamp_interval((-bq - sq) / (2.0 * len2), (-bq + sq) / (2.0 * len2))
	var rect: Rect2 = occ["rect"]
	var tmin: float = 0.0
	var tmax: float = 1.0
	for axis in range(2):
		var o: float = a[axis]
		var dv: float = d[axis]
		var lo: float = rect.position[axis]
		var hi: float = rect.position[axis] + rect.size[axis]
		if absf(dv) < 0.000001:
			if o < lo or o > hi:
				return []
		else:
			var ta: float = (lo - o) / dv
			var tb: float = (hi - o) / dv
			if ta > tb:
				var tmp: float = ta
				ta = tb
				tb = tmp
			tmin = maxf(tmin, ta)
			tmax = minf(tmax, tb)
			if tmin > tmax:
				return []
	return _clamp_interval(tmin, tmax)


## Visible sub-segments of line a->b (design coords) after
## removing every occluded part. Returns an Array of [p0, p1].
func _clipped_segments(a: Vector2, b: Vector2) -> Array:
	var d: Vector2 = b - a
	var len2: float = d.length_squared()
	if len2 < 0.001:
		return []
	var covered: Array = []
	for occ in _occluders:
		var iv: Array = _occluder_interval(a, d, len2, occ)
		if not iv.is_empty():
			covered.append(iv)
	covered.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	var merged: Array = []
	for iv in covered:
		if merged.is_empty() or float(iv[0]) > float(merged[merged.size() - 1][1]):
			merged.append([float(iv[0]), float(iv[1])])
		else:
			merged[merged.size() - 1][1] = maxf(float(merged[merged.size() - 1][1]), float(iv[1]))
	var out: Array = []
	var cursor: float = 0.0
	for iv in merged:
		if float(iv[0]) > cursor:
			out.append([a + d * cursor, a + d * float(iv[0])])
		cursor = maxf(cursor, float(iv[1]))
	if cursor < 1.0:
		out.append([a + d * cursor, b])
	return out


func _point_in_occluder(p: Vector2, occ: Dictionary, tol: float) -> bool:
	if str(occ.get("kind", "")) == "circle":
		return p.distance_to(occ["c"]) < float(occ["r"]) - tol
	var rect: Rect2 = (occ["rect"] as Rect2).grow(-tol)
	return rect.has_point(p)


## Self-check for the line cleanup: every visible sub-segment
## of every line must lie outside every occluder (sampled at
## 2%/25%/50%/75%/98% of the segment, 1px tolerance). Returns
## false + prints the first offender when a line still crosses
## an icon or a label.
func _verify_lines_clipped() -> bool:
	for ln in _lines:
		if not bool(ln.get("visible", true)):
			continue
		for seg in _clipped_segments(ln["a"], ln["b"]):
			var p0: Vector2 = seg[0]
			var p1: Vector2 = seg[1]
			for f in [0.02, 0.25, 0.5, 0.75, 0.98]:
				var p: Vector2 = p0.lerp(p1, f)
				for occ in _occluders:
					if _point_in_occluder(p, occ, 1.0):
						print("[line-clip] line ", ln["a"], " -> ", ln["b"], " crosses occluder at ", p)
						return false
	return true


func _xform(p: Vector2) -> Vector2:
	return _offset + _pan_offset + p * _scale


## Right-click + drag pans the map. Left-click is untouched (node
## Buttons handle it), so panning never steals a node click.
## Handled in _input, NOT _gui_input: a Button's mouse_filter
## STOP consumes right-clicks inside its rect, so a drag that
## starts on a node would never reach _gui_input (the 2026-12-03
## redesign put the HP chain at the view center, so the natural
## drag start point was blocked). _input runs before GUI delivery,
## so the view grabs the right-button first — but only when the
## press lands inside this view's rect and the overlay is visible.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if get_global_rect().has_point(mb.position):
					_panning = true
					_hide_tooltip()
					accept_event()
			else:
				if _panning:
					_panning = false
					accept_event()
	elif event is InputEventMouseMotion and _panning:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_pan_offset += mm.relative
		_clamp_pan()
		_layout_items()
		queue_redraw()
		accept_event()


## Re-center the map (lobby calls this on open + the "맵 중앙으로"
## button). Also hides any open tooltip.
func reset_view() -> void:
	_pan_offset = Vector2.ZERO
	_panning = false
	_hide_tooltip()
	_layout_items()
	queue_redraw()


## Keep the map covering the host: when the scaled content is
## larger than the host, the pan range is [host - content, 0]
## (in total-offset terms); when it fits, the pan locks to 0 so
## the map stays centered.
func _clamp_pan() -> void:
	var content: Vector2 = BASE_SIZE * _scale
	var total: Vector2 = _offset + _pan_offset
	if content.x <= size.x:
		total.x = _offset.x
	else:
		total.x = clampf(total.x, size.x - content.x, 0.0)
	if content.y <= size.y:
		total.y = _offset.y
	else:
		total.y = clampf(total.y, size.y - content.y, 0.0)
	_pan_offset = total - _offset


## Zoom: fit the grid into the view's rect, but never below
## MIN_ZOOM — below that, icons get too small to read, so the
## map stays at 0.70 and the player pans instead. Never above
## 1.0 (no upscaling blur). Called on resize and after _build.
func _relayout() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var fit: float = minf(size.x / BASE_SIZE.x, size.y / BASE_SIZE.y)
	_scale = clampf(fit, MIN_ZOOM, 1.0)
	_offset = (size - BASE_SIZE * _scale) * 0.5
	_clamp_pan()
	_layout_items()


## Apply the current scale + offsets to every positioned child.
## (Lines use _xform directly in _draw, so they only need
## queue_redraw — called by the pan / resize paths.)
func _layout_items() -> void:
	for it in _fit_items:
		var c: Control = it["c"] as Control
		if c == null:
			continue
		c.position = _offset + _pan_offset + (it["pos"] as Vector2) * _scale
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
	# --- Lanes: lane-name labels, nodes, edges + upgrade boxes. ---
	var magic_i: int = 0
	var eng_i: int = 0
	for lane in SkillTreeData.lanes():
		var side: String = str(lane["side"])
		var side_i: int = magic_i if side == "magic" else eng_i
		if side == "magic":
			magic_i += 1
		else:
			eng_i += 1
		_add_lane_label(lane, side, side_i)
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
		# 개틀링 발리스타 -> 용광로 발리스타 box above it.
		_add_upgrade_box((from_pos + to_pos) * 0.5, "공격범위", str(e["from"]), to_tower, "eng", 14.0)
	# --- Passive branches above 유저 (2026-12-03). ---
	_build_passives()
	# --- Footer line (the merge note is folded into it: FOOTER_LINE_1
	# already says "합류한 트리는 다시 갈라지지 않는다", so the separate
	# "합류 후 분기 없음" label is gone — it collided with the eng lanes).
	# Footer: y=887.3 sits inside the 960-tall canvas, and
	# clip_contents = true keeps it inside the host — it can never
	# spill onto the lobby's info label below the host.
	_add_footer_label(SkillTreeData.FOOTER_LINE_1 + " " + SkillTreeData.FOOTER_LINE_2, 887.3)


## Passive branches (redesign 2026-12-03): a dedicated top band.
## 13 spawn nodes in ONE row at y=101.8 (180px pitch, no overlap)
## fan down to a "패시브" hub at (1173.3,203.6); the HP chain hangs
## down the center spine (25 -> 30 -> 40 -> 유저). The hub links
## straight down to 유저's top edge. Lines are clipped at every
## icon/label edge (see LINE CLEANUP above _draw) so no line ever
## crosses an icon or a status label — the old 2-row band above
## 유저 made 13 lines converge into a spiderweb.
##
## Passive positions in SkillTreeData are still written on the
## OLD 1800x660 grid (the data file is untouched — only layout
## moves). They are mapped to the 2400x960 grid here with
## _map_design_pos(), the same scale the lane constants use:
## old center (900,330) -> new center (1200,480) by (4/3, 16/11).
## Sizes (48px nodes) are NOT scaled, only positions.
const OLD_CENTER := Vector2(900, 330)
const NEW_CENTER := Vector2(1200, 480)
const LAYOUT_FACTOR := Vector2(4.0 / 3.0, 16.0 / 11.0)
const PASSIVE_HUB_POS := Vector2(1173.3, 203.6)


func _map_design_pos(p: Vector2) -> Vector2:
	return NEW_CENTER + (p - OLD_CENTER) * LAYOUT_FACTOR


func _build_passives() -> void:
	_add_branch_label("몹 출현", Vector2(1113.3, 36.4), Color(0.910, 0.737, 0.416))
	_add_branch_label("생명력 강화", Vector2(1220.0, 334.5), Color(1.000, 0.365, 0.478))
	_add_hub(PASSIVE_HUB_POS, "패시브", Color(0.910, 0.737, 0.416))
	_lines.append({"a": PASSIVE_HUB_POS + Vector2(0, HUB_SIZE * 0.5), "b": Vector2(CENTER_X, CENTER_Y - USER_SIZE * 0.5), "from_tower": "", "to_tower": "", "visible": true})
	for n in SkillTreeData.passive_nodes():
		var d: Dictionary = n as Dictionary
		var pid: String = str(d["id"])
		var pos: Vector2 = _map_design_pos(d["pos"])
		_passive_pos[pid] = pos
		_passive_statuses[pid] = _passive_default_status(pid)
		var link_to: String = str(d.get("link_to", ""))
		if link_to == "user":
			_lines.append({"a": pos, "b": _map_design_pos(d["user_point"]), "from_tower": pid, "to_tower": "user", "visible": true})
		elif not link_to.is_empty():
			_lines.append({"a": pos, "b": _passive_pos.get(link_to, pos), "from_tower": pid, "to_tower": link_to, "visible": true})
		_add_passive_node(d, pos)
	_refresh_passive_styles()


func _add_branch_label(text: String, pos: Vector2, color: Color) -> void:
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	l.add_theme_color_override("font_color", color)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, pos, Vector2(90, 14), 10)


## Default passive status until the purchase round feeds real
## states via set_passive_statuses(): no-prereq nodes are
## available, chained nodes are locked.
func _passive_default_status(passive_id: String) -> String:
	return "available" if SkillTreeData.passive_prereqs_for(passive_id).is_empty() else "locked"


## Feed real passive unlock states (purchase round): id ->
## "locked"|"available"|"unlocked"|"completed". Missing ids keep
## their current display state.
func set_passive_statuses(statuses: Dictionary) -> void:
	for pid in statuses.keys():
		_passive_statuses[str(pid)] = str(statuses[pid])
	_refresh_passive_styles()
	_update_visibility()
	queue_redraw()


func _refresh_passive_styles() -> void:
	for n in SkillTreeData.passive_nodes():
		var d: Dictionary = n as Dictionary
		var pid: String = str(d["id"])
		var status: String = str(_passive_statuses.get(pid, _passive_default_status(pid)))
		var b: Button = _passive_buttons.get(pid, null) as Button
		if b != null:
			_apply_node_style(b, d["color"], status, false)
			_apply_passive_icon(b, d, status)
		var sl: Label = _passive_status_labels.get(pid, null) as Label
		if sl != null:
			sl.text = _status_text(status, "")
			sl.add_theme_color_override("font_color", _status_color(status))


## Passive node: a 48px circular Button with the kind glyph as
## its text (no tower art for passives) + a pip at the bottom-
## right corner ("+1" gold bonus, or the target max lives
## 25/30/40) + a one-word status label underneath. Hover shows
## the passive tooltip; click selects it (lobby shows the passive
## info line — no tower actions).
func _add_passive_node(n: Dictionary, pos: Vector2) -> void:
	var col: Color = n["color"]
	var b := Button.new()
	b.text = str(n.get("glyph", "?"))
	b.focus_mode = Control.FOCUS_NONE
	b.expand_icon = true
	b.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_apply_node_style(b, col, "locked", false)
	_apply_passive_icon(b, n, "locked")
	var node_copy: Dictionary = n
	b.pressed.connect(func() -> void:
		_hide_tooltip()
		node_chosen.emit(node_copy)
	)
	b.mouse_entered.connect(func() -> void:
		node_hovered.emit(node_copy)
		_show_tooltip(node_copy)
	)
	b.mouse_exited.connect(func() -> void: _hide_tooltip())
	add_child(b)
	_fit_add(b, pos - Vector2(PASSIVE_R, PASSIVE_R), Vector2(PASSIVE_SIZE, PASSIVE_SIZE), 20)
	_occlude_circle(pos, PASSIVE_R)
	var pip := Label.new()
	pip.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	pip.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	pip.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	pip.add_theme_constant_override("shadow_offset_x", 1)
	pip.add_theme_constant_override("shadow_offset_y", 1)
	pip.text = str(n.get("pip", ""))
	pip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip.anchor_left = 1.0
	pip.anchor_right = 1.0
	pip.anchor_top = 1.0
	pip.anchor_bottom = 1.0
	pip.offset_left = -24.0
	pip.offset_right = -3.0
	pip.offset_top = -14.0
	pip.offset_bottom = -1.0
	pip.add_theme_font_size_override("font_size", 9)
	b.add_child(pip)
	_passive_buttons[str(n["id"])] = b
	var sl := Label.new()
	sl.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	sl.add_theme_color_override("font_color", Color(0.55, 0.58, 0.62))
	sl.text = "잠김"
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sl)
	# HP chain labels sit LEFT of their nodes (right-aligned):
	# under-node labels would sit exactly in the 12px gap the
	# chain lines pass through, so the line would cross the text
	# (see LINE CLEANUP). Moved labels are NOT occluders — no
	# line passes through their text (chain is at x=880, labels
	# end at x=840; the magic hub->fire-1 line passes left of
	# the glyphs).
	if str(n["id"]).begins_with("P-HP-"):
		sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_fit_add(sl, pos + Vector2(-136, -6), Vector2(96, 12), 9)
	else:
		sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_fit_add(sl, pos + Vector2(-48, PASSIVE_R + 2), Vector2(96, 12), 9)
		_occlude_rect(Rect2(pos + Vector2(-48, PASSIVE_R + 2), Vector2(96, 12)))
	_passive_status_labels[str(n["id"])] = sl


## Lane-name label at the outer edge of its row (magic: left,
## eng: right). The fullscreen grid has room for them — the old
## compact layout dropped them for space.
func _add_lane_label(lane: Dictionary, side: String, side_i: int) -> void:
	var y: float = TOP_Y + float(side_i) * ROW_PITCH
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	l.add_theme_color_override("font_color", Color(0.72, 0.76, 0.81))
	l.text = str(lane["name"])
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	if side == "magic":
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_fit_add(l, Vector2(MAGIC_LABEL_RECT.position.x, y - 9), Vector2(MAGIC_LABEL_RECT.size.x, MAGIC_LABEL_RECT.size.y), 11)
	else:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_fit_add(l, Vector2(ENG_LABEL_X, y + ENG_ROW_OFFSET - 9), Vector2(ENG_LABEL_W, 18), 11)


## Apply a GameState snapshot: statuses maps tower id ->
## {"status": "locked"|"available"|"unlocked"|"completed",
## "power": int, "middle": int, "capacity": int, "selected": bool}.
## Missing entries default to locked / 0 (except lane-first nodes,
## which are available). Recolors every node, swaps the icon
## (silhouette while locked, color art once open), rewrites every
## edge upgrade box with the real levels, updates the status label
## under each node, and applies the blind styling (locked nodes
## dimmed, never hidden).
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
				_apply_node_icon(b, tower_id, status, str(n.get("name", "")))
			var sl: Label = _node_status_labels.get(lane_id, null) as Label
			if sl != null:
				sl.text = _status_text(status, str(_node_flags.get(lane_id, "")))
				sl.add_theme_color_override("font_color", _status_color(status))
			# The edge box after this node shows THIS node's levels
			# (the merge edge box is keyed by "flame-2" the same
			# way; nodes with no outgoing box simply have no label).
			var ul: Label = _upgrade_labels.get(lane_id, null) as Label
			if ul != null:
				# Capacity denominator is the purchase cap (T1 3, T2+ 1;
				# 1-A 4) so a capped T2+ box reads "개체수 1/1", not "1/3".
				var cap_max: int = SkillTreeData.capacity_purchase_max_level_for(tower_id)
				ul.text = "파워 %d/3\n%s %d/3\n개체수 %d/%d" % [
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
## _apply_node_style (faint bg, grey border, dim name) + silhouette
## icon + "잠김" status, still clickable for info. Edges touching
## a blinded node draw dim (see _draw); blinded edge boxes show
## 0/3 dimmed. Center lines (user <-> hubs) and hub -> first-node
## lines are never blinded — first nodes have no prereqs.
func _update_visibility() -> void:
	var blind: Dictionary = {}
	for lane in SkillTreeData.lanes():
		for n in lane["nodes"]:
			var lane_id: String = str((n as Dictionary)["id"])
			var tower_id: String = SkillTreeData.tower_id_for_lane_node(lane_id)
			var st: Dictionary = _statuses.get(tower_id, {}) as Dictionary
			var status: String = str(st.get("status", _default_status(tower_id)))
			blind[tower_id] = status == "locked"
	# Passive nodes share the blind rule: a chained node whose
	# prereq is not unlocked yet draws its link dimmed.
	for pid in _passive_statuses.keys():
		blind[str(pid)] = str(_passive_statuses[pid]) == "locked"
	for lane in SkillTreeData.lanes():
		for n in lane["nodes"]:
			var lane_id: String = str((n as Dictionary)["id"])
			var b: Button = _node_buttons.get(lane_id, null) as Button
			if b != null:
				b.visible = true
			var sl: Label = _node_status_labels.get(lane_id, null) as Label
			if sl != null:
				sl.visible = true
	for pid in _passive_buttons.keys():
		var pb: Button = _passive_buttons[pid] as Button
		if pb != null:
			pb.visible = true
		var psl: Label = _passive_status_labels.get(pid, null) as Label
		if psl != null:
			psl.visible = true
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
	# The merge note was removed in the 2026-12-03 redesign (the
	# footer already carries the merge sentence).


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
## blind look — faint bg, grey border — so the whole tree stays
## visible while locked nodes read as "not yet".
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


## Icon for one node: color illustration when the node is open,
## black silhouette while blinded (locked). A tower with no
## illustration entry falls back to a monogram — first glyph of
## the name as button text. Textures are cached per path; a
## missing file caches null.
func _apply_node_icon(b: Button, tower_id: String, status: String, node_name: String) -> void:
	var stem: String = str(TOWER_ICON.get(tower_id, ""))
	if stem.is_empty():
		b.icon = null
		b.text = str(node_name).replace("\n", " ").strip_edges().left(1)
		return
	var path: String = "res://assets/art/towers/%s.webp" % stem
	if status == "locked":
		path = "res://assets/art/towers/sil_%s.png" % stem
	b.text = ""
	b.icon = _load_icon(path)


func _load_icon(path: String) -> Texture2D:
	if _icon_cache.has(path):
		return _icon_cache[path] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_icon_cache[path] = tex
	return tex


## Passive icon: nodes with an "icon" stem (HP chain: hp-25/30/40)
## show heart art instead of the glyph letter; other passives keep
## their glyph text. Locked shows the black silhouette, open shows
## the color art (same convention as _apply_node_icon). A missing
## file falls back to the glyph (text left untouched).
func _apply_passive_icon(b: Button, node: Dictionary, status: String) -> void:
	var stem: String = str(node.get("icon", ""))
	if stem.is_empty():
		return
	var path: String = "res://assets/art/towers/%s.webp" % stem
	if status == "locked":
		path = "res://assets/art/towers/sil_%s.png" % stem
	var tex: Texture2D = _load_icon(path)
	if tex == null:
		return
	b.text = ""
	b.icon = tex


func _add_footer_label(text: String, y: float) -> void:
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Regular.otf") as Font)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_SECONDARY)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, Vector2(0, y), Vector2(BASE_SIZE.x, 12), 9)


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
	_user_box = panel
	_fit_add(panel, Vector2(CENTER_X - USER_SIZE * 0.5, CENTER_Y - USER_SIZE * 0.5), Vector2(USER_SIZE, USER_SIZE), 0)
	_occlude_rect(Rect2(Vector2(CENTER_X - USER_SIZE * 0.5, CENTER_Y - USER_SIZE * 0.5), Vector2(USER_SIZE, USER_SIZE)))
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.text = "유저"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, Vector2(CENTER_X - USER_SIZE * 0.5, CENTER_Y - USER_SIZE * 0.5), Vector2(USER_SIZE, USER_SIZE), 12)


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
	_occlude_circle(pos, HUB_SIZE * 0.5)
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, pos - Vector2(HUB_SIZE * 0.5, HUB_SIZE * 0.5), Vector2(HUB_SIZE, HUB_SIZE), 10)


## Icon node: a circular Button with the tower illustration as its
## icon (expand_icon scales the art to the button) and NO name
## text — the name lives in the hover tooltip. A small tier pip
## (T1..T5) sits at the button's bottom-right corner, and the
## one-word status label sits under the node.
func _add_node(n: Dictionary, pos: Vector2) -> void:
	var col: Color = n["color"]
	var tower_id: String = SkillTreeData.tower_id_for_lane_node(str(n["id"]))
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.expand_icon = true
	b.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_apply_node_style(b, col, "locked", false)
	_apply_node_icon(b, tower_id, "locked", str(n.get("name", "")))
	var node_copy: Dictionary = n
	b.pressed.connect(func() -> void:
		_hide_tooltip()
		node_chosen.emit(node_copy)
	)
	b.mouse_entered.connect(func() -> void:
		node_hovered.emit(node_copy)
		_show_tooltip(node_copy)
	)
	b.mouse_exited.connect(func() -> void: _hide_tooltip())
	add_child(b)
	_fit_add(b, pos - Vector2(NODE_R, NODE_R), Vector2(NODE_SIZE, NODE_SIZE), 0)
	_occlude_circle(pos, NODE_R)
	# Tier pip, anchored to the button's bottom-right corner so it
	# survives the fit-scale resize (the button's size is scaled).
	var tier := Label.new()
	tier.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	tier.add_theme_color_override("font_color", DesignTokens.BRASS_LIGHT)
	tier.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	tier.add_theme_constant_override("shadow_offset_x", 1)
	tier.add_theme_constant_override("shadow_offset_y", 1)
	tier.text = "T%d" % SkillTreeData.tier_for(tower_id)
	tier.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tier.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tier.anchor_left = 1.0
	tier.anchor_right = 1.0
	tier.anchor_top = 1.0
	tier.anchor_bottom = 1.0
	tier.offset_left = -22.0
	tier.offset_right = -3.0
	tier.offset_top = -15.0
	tier.offset_bottom = -1.0
	tier.add_theme_font_size_override("font_size", 10)
	b.add_child(tier)
	_node_buttons[str(n["id"])] = b
	_node_colors[str(n["id"])] = col
	_node_flags[str(n["id"])] = str(n.get("flag", ""))
	# Status label under the node (apply_state fills the text; the
	# [제안]/신규 flag is appended to the same line).
	var sl := Label.new()
	sl.add_theme_font_override("font", load("res://fonts/NotoSansKR-Bold.otf") as Font)
	sl.add_theme_color_override("font_color", Color(0.55, 0.58, 0.62))
	sl.text = "잠김"
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sl)
	_fit_add(sl, pos + Vector2(-60, NODE_R + 2), Vector2(120, 13), 10)
	_occlude_rect(Rect2(pos + Vector2(-60, NODE_R + 2), Vector2(120, 13)))
	_node_status_labels[str(n["id"])] = sl


## One panel with the 3 upgrade lines for one edge, centered on
## `mid` (the edge midpoint, plus `y_offset` for the merge edge).
## Width follows the side's node pitch (magic 104 / eng 76); the
## text is the short form ("파워 0/3" — no "+" or "·", the detail
## line keeps the full wording). One Label, not three — Korean text
## shaping is ~7ms per Label (see lobby recipe book note), and 26
## edges x 3 labels would cost the first open ~0.5s for nothing.
## `from_lane_id` is the lane node the edge leaves: apply_state()
## writes THAT node's real levels into this label.
func _add_upgrade_box(mid: Vector2, track: String, from_lane_id: String, to_tower: String, side: String, y_offset: float) -> void:
	var box_w: float = 104.0 if side == "magic" else 76.0
	var box_h: float = 46.0 if side == "magic" else 42.0
	var font_size: int = 10 if side == "magic" else 9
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
	l.text = "파워 0/3\n%s 0/3\n개체수 0/%d" % [_short_track(track), SkillTreeData.capacity_purchase_max_level_for(SkillTreeData.tower_id_for_lane_node(from_lane_id))]
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	_fit_add(l, box_pos, Vector2(box_w, box_h), font_size)
	_upgrade_labels[from_lane_id] = l
	_upgrade_panels[from_lane_id] = panel
	_upgrade_edge_to[from_lane_id] = to_tower


# ---------------------------------------------------------------- tooltip

## Floating detail panel, built once and reused: a dark panel with
## a gold border + one wrapped label. Added last in _ready so it
## draws above the nodes; mouse_filter IGNORE so it never blocks
## hover on the node underneath it.
func _build_tooltip() -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.08, 0.07, 0.97)
	sb.border_color = DesignTokens.BRASS
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false
	var l := Label.new()
	l.add_theme_font_override("font", load("res://fonts/NotoSansKR-Regular.otf") as Font)
	l.add_theme_color_override("font_color", DesignTokens.TEXT_PRIMARY)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(l)
	add_child(panel)
	_tooltip = panel
	_tooltip_label = l


func _show_tooltip(node: Dictionary) -> void:
	if _tooltip == null or _tooltip_label == null:
		return
	_tooltip_node = node
	_tooltip_label.text = _tooltip_text(node)
	_tooltip.visible = true
	_tooltip.size = _tooltip.get_combined_minimum_size()
	# Next to the mouse, clamped inside the view so the panel
	# never runs off the right / bottom edge.
	var mp: Vector2 = get_global_mouse_position() - global_position
	var pos: Vector2 = mp + Vector2(18, 20)
	pos.x = clampf(pos.x, 8.0, maxf(8.0, size.x - _tooltip.size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, size.y - _tooltip.size.y - 8.0))
	_tooltip.position = pos


func _hide_tooltip() -> void:
	_tooltip_node = {}
	if _tooltip != null:
		_tooltip.visible = false


## Tooltip body: name, lane · tier, status, unlock cost, the next
## level's gold cost per track, the effects at the current levels,
## and the unlock condition (prereq towers + completed or not).
## Levels/status come from the last apply_state() snapshot.
func _tooltip_text(node: Dictionary) -> String:
	if bool(node.get("passive", false)):
		return _passive_tooltip_text(node)
	var full: Dictionary = node
	if not node.has("lane"):
		var found: Variant = _nodes.get(str(node.get("id", "")), null)
		if found is Dictionary:
			full = found
	var tower_id: String = SkillTreeData.tower_id_for_lane_node(str(full.get("id", "")))
	var tier: int = SkillTreeData.tier_for(tower_id)
	var single_name: String = str(full.get("name", "?")).replace("\n", " ")
	var flag_note: String = ""
	if str(full.get("flag", "")) == SkillTreeData.FLAG_PROPOSAL:
		flag_note = " [제안 타워]"
	elif str(full.get("flag", "")) == SkillTreeData.FLAG_NEW:
		flag_note = " [신규 타워]"
	var st: Dictionary = _statuses.get(tower_id, {}) as Dictionary
	var status: String = str(st.get("status", _default_status(tower_id)))
	var status_kr: Dictionary = {"locked": "잠김", "available": "해금 가능", "unlocked": "해금됨", "completed": "완료"}
	var power_lv: int = int(st.get("power", 0))
	var middle_lv: int = int(st.get("middle", 0))
	var cap_lv: int = int(st.get("capacity", 0))
	var cap_max: int = SkillTreeData.capacity_purchase_max_level_for(tower_id)
	var mid_name: String = "공격속도" if SkillTreeData.middle_track_for(tower_id) == "attack_speed" else "공격범위"
	var lines: Array = []
	lines.append("%s%s" % [single_name, flag_note])
	lines.append("%s · %d티어 · 상태: %s" % [str(full.get("lane", "?")), tier, str(status_kr.get(status, status))])
	lines.append("타워 오픈: 진화석 1개 (스테이지 첫 클리어 시 1개, 스테이지당 1회성)")
	if status == "locked":
		var missing: Array = []
		for pre in SkillTreeData.prereqs_for(tower_id):
			var pre_st: Dictionary = _statuses.get(str(pre), {}) as Dictionary
			var pre_status: String = str(pre_st.get("status", _default_status(str(pre))))
			missing.append("%s (%s)" % [str(pre), "완료" if pre_status == "completed" else "미완료"])
		if missing.is_empty():
			lines.append("해금 조건: 없음 — 바로 해금할 수 있습니다")
		else:
			lines.append("해금 조건: 선행 타워 완료 필요 — %s" % " · ".join(missing))
	else:
		lines.append("해금 조건: 충족됨 (진화석 1개로 오픈)")
	lines.append("효과: 파워 Lv %d/3 (피해 +%d%%) · %s Lv %d/3 (+%d%%) · 개체수 Lv %d/%d (최대 %d기)" % [
		power_lv, power_lv * 10, mid_name, middle_lv, middle_lv * 10,
		cap_lv, cap_max, SkillTreeData.capacity_max_units_for(tower_id, cap_lv),
	])
	lines.append("다음 업그레이드 비용: %s" % _next_cost_text(tier, power_lv, middle_lv, cap_lv, cap_max, mid_name, tower_id))
	return "\n".join(lines)


## Tooltip body for a passive node: name, kind, status, gold
## cost, effect, and the unlock condition (chain prereqs + whether
## each is unlocked yet, from _passive_statuses).
func _passive_tooltip_text(node: Dictionary) -> String:
	var full: Dictionary = node
	if not node.has("cost_gold"):
		var found: Variant = SkillTreeData.passive_nodes_by_id().get(str(node.get("id", "")), null)
		if found is Dictionary:
			full = found
	var pid: String = str(full.get("id", "?"))
	var status: String = str(_passive_statuses.get(pid, _passive_default_status(pid)))
	var status_kr: Dictionary = {"locked": "잠김", "available": "해금 가능", "unlocked": "해금됨", "completed": "완료"}
	var lines: Array = []
	lines.append(str(full.get("name", "?")))
	lines.append("패시브 스킬 · %s · 상태: %s" % [str(full.get("kind_label", "?")), str(status_kr.get(status, status))])
	lines.append("비용: %d금화" % int(full.get("cost_gold", 0)))
	lines.append("효과: %s" % str(full.get("effect_text", "?")))
	var prereqs: Array = full.get("prereqs", []) as Array
	if prereqs.is_empty():
		lines.append("해금 조건: 없음 — 바로 해금할 수 있습니다")
	else:
		var parts: Array = []
		for pre in prereqs:
			var pre_status: String = str(_passive_statuses.get(str(pre), _passive_default_status(str(pre))))
			var pre_name: String = str((SkillTreeData.passive_nodes_by_id().get(str(pre), {}) as Dictionary).get("name", pre))
			parts.append("%s (%s)" % [pre_name, "해금됨" if pre_status in ["unlocked", "completed"] else "미해금"])
		lines.append("해금 조건: 선행 패시브 필요 — %s" % " · ".join(parts))
	if status == "locked":
		lines.append("선행 패시브를 먼저 해금해야 구매할 수 있습니다")
	elif status == "available":
		lines.append("노드를 클릭하면 아래 해금 버튼으로 구매할 수 있습니다")
	return "\n".join(lines)


func _next_cost_text(tier: int, power_lv: int, middle_lv: int, cap_lv: int, cap_max: int, mid_name: String, tower_id: String = "") -> String:
	var parts: Array = []
	parts.append("파워 %s" % _cost_part(tier, power_lv, SkillTreeData.UPGRADE_MAX_LEVEL, SkillTreeData.TRACK_POWER, tower_id))
	parts.append("%s %s" % [mid_name, _cost_part(tier, middle_lv, SkillTreeData.UPGRADE_MAX_LEVEL, SkillTreeData.TRACK_MIDDLE, tower_id)])
	parts.append("개체수 %s" % _cost_part(tier, cap_lv, cap_max, SkillTreeData.TRACK_CAPACITY, tower_id))
	return " · ".join(parts)


func _cost_part(tier: int, level: int, max_level: int, track: String = "", tower_id: String = "") -> String:
	if level >= max_level:
		return "최대"
	return "%d금화" % SkillTreeData.upgrade_cost(tier, level + 1, track, tower_id)
