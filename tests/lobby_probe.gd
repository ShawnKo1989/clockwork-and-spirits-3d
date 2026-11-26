extends Node
## Headless lobby load test (2026-11-26, world-map redesign).
## Run: ~/godot/godot --headless --path <project> res://tests/lobby_probe.tscn
## Checks:
##  * scenes/lobby.tscn instantiates headless with no script error, data loads.
##  * 10 stage nodes exist with the correct names/waves from data/stages.json
##    (1 푸른 초원 10W, 2 바람의 계곡 15W, 3 이끼 고대 유적 15W,
##     4 안개 낀 늪지대 20W, 5 황금빛 사막 20W, 6 메마른 협곡 25W,
##     7 잿빛 전장 25W, 8 얼어붙은 설원 30W, 9 불타는 마을 30W,
##     10 군주의 심연 30W).
##  * Unlock state on a fresh save: only stage 1 unlocked (GameState +
##    node state text "잠김" on stages 2-10, not on stage 1); selecting a
##    locked stage is refused, selecting stage 1 works.
##  * Beads label ("영혼구슬 5 / 5" on a fresh save), ad / recipe /
##    gallery buttons, preview panel (stage-1 art + name + waves),
##    and the golden launch button ("출전") all exist.
##  * World-map extras (ONLY when the new lobby is present — skipped,
##    not failed, on the old card-grid lobby): 10 island nodes, a
##    dotted-path node, launch button bottom-right.
##  * Island art: all 10 transparent island textures load
##    (assets/art/lobby-islands/), and the 6 converted UI images load
##    (assets/art/lobby-ui/: orb, ad, recipe, gallery, launch frame, logo).
##  * Lobby draw calls < 200 (M1 criterion, same bar as battle).
## Works against BOTH lobbies: the old card-grid lobby exposes its
## stage nodes via _card_panels, the new world-map lobby via
## _island_nodes/_stage_nodes (or a "stage_id" meta on the node).
## Prints LOBBY_PROBE_OK on success, LOBBY_PROBE_FAIL otherwise.
## The GameState save is snapshotted at start and restored on exit.

const EXPECT: Array = [
	["stage-1", "푸른 초원", 10],
	["stage-2", "바람의 계곡", 15],
	["stage-3", "이끼 고대 유적", 15],
	["stage-4", "안개 낀 늪지대", 20],
	["stage-5", "황금빛 사막", 20],
	["stage-6", "메마른 협곡", 25],
	["stage-7", "잿빛 전장", 25],
	["stage-8", "얼어붙은 설원", 30],
	["stage-9", "불타는 마을", 30],
	["stage-10", "군주의 심연", 30],
]

## Preview-panel overlay expectations (redesign 2026-11-26): per stage,
## [stage id, entrance count (from paths in stages.json), gimmick keyword].
const EXPECT_OVERLAY: Array = [
	["stage-1", 1, "기믹 없음"], ["stage-2", 1, "기믹 없음"],
	["stage-3", 1, "제단"], ["stage-4", 1, "기믹 없음"],
	["stage-5", 2, "고지대"], ["stage-6", 2, "봉인"],
	["stage-7", 2, "기믹 없음"], ["stage-8", 3, "서리"],
	["stage-9", 3, "기믹 없음"], ["stage-10", 3, "기믹 없음"],
]

## Difficulty ratings (PROPOSAL — must match Lobby.STAGE_DIFFICULTY).
const EXPECT_DIFF: Array = [
	[1, "가장 쉬움"], [1, "쉬움"], [2, "보통"], [2, "보통"],
	[3, "어려움"], [3, "어려움"], [4, "매우 어려움"], [4, "매우 어려움"],
	[5, "가장 어려움"], [5, "가장 어려움"],
]

var _failures: Array = []
var _gs: Node = null
var _lobby: Control = null
var _snap: Dictionary = {}


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	if _lobby != null and is_instance_valid(_lobby):
		_lobby.queue_free()
		_lobby = null
	if _gs != null and not _snap.is_empty():
		_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
		_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
		_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
		_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
		_gs.selected_stage = str(_snap["selected"])
		_gs.beads = int(_snap["beads"])
		_gs.bead_updated_at = int(_snap["bead_at"])
		_gs.start_with_carryover = false
		_gs.save_game()
	if _failures.is_empty():
		print("LOBBY_PROBE_OK")
		get_tree().quit(0)
	else:
		print("LOBBY_PROBE_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		_failures.append("GameState autoload missing")
		_finish()
		return
	_snap = {
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"recipes": _gs.discovered_recipes.duplicate(),
		"obtained": _gs.obtained_towers.duplicate(),
		"selected": _gs.selected_stage,
		"beads": _gs.beads_now(),
		"bead_at": _gs.bead_updated_at,
	}
	# Fresh save: nothing cleared, full beads, stage 1 selected.
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.beads = 5
	_gs.bead_updated_at = 0

	var data: DataLoader = DataLoader.new()
	_check(data.load_all(), "data loads (towers/enemies/waves/stages)")
	_check(data.stages.size() == 10, "10 stages in data (got %d)" % data.stages.size())
	for e in EXPECT:
		var s: Dictionary = data.stage(str(e[0]))
		_check(not s.is_empty(), "%s exists in data" % str(e[0]))
		if s.is_empty():
			continue
		_check(str(s.get("name", "")) == str(e[1]), "%s name '%s' (got '%s')" % [str(e[0]), str(e[1]), str(s.get("name", ""))])
		_check(int(s.get("totalWaves", 0)) == int(e[2]), "%s waves %d (got %d)" % [str(e[0]), int(e[2]), int(s.get("totalWaves", 0))])

	var packed: PackedScene = load("res://scenes/lobby.tscn")
	_check(packed != null, "lobby scene loads")
	if packed == null:
		_finish()
		return
	_lobby = packed.instantiate()
	add_child(_lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	await _run_checks()
	_finish()


func _run_checks() -> void:
	var lobby: Control = _lobby
	_check(lobby != null, "lobby instantiated")
	if lobby == null:
		return
	_check(lobby.data != null and lobby.data.loaded, "lobby data loaded")
	_check(str(lobby.get("_selected_stage")) == "stage-1", "fresh lobby selects stage-1 (got '%s')" % str(lobby.get("_selected_stage")))

	# --- Stage nodes: script dict first, then meta walk, then name walk.
	var stage_nodes: Dictionary = _find_stage_nodes(lobby)
	_check(stage_nodes.size() == 10, "10 stage nodes found (got %d)" % stage_nodes.size())
	for e in EXPECT:
		var sid: String = str(e[0])
		var node: Node = stage_nodes.get(sid)
		_check(node != null, "stage node exists: %s" % sid)
		if node == null:
			continue
		var text: String = _subtree_text(node)
		_check(text.contains(str(e[1])), "%s node shows name '%s'" % [sid, str(e[1])])
		# Island nodes show name + state badge only — no wave count on
		# the island itself (same as the reference image: waves live in
		# the preview panel, checked per-stage below).
		if sid == "stage-1":
			_check(not text.contains("잠김"), "stage-1 node is NOT locked")
		else:
			_check(text.contains("잠김"), "%s node shows locked (잠김)" % sid)

	# --- Waves per stage, via the preview panel: unlock everything
	# temporarily, select each stage, check preview name + waves.
	# Also checks the redesigned preview overlay (2026-11-26): drawn
	# stars + difficulty label, waves / entrances / gimmick lines.
	if lobby.has_method("_select_stage"):
		_gs.cleared_stages = ["stage-1", "stage-2", "stage-3", "stage-4", "stage-5", "stage-6", "stage-7", "stage-8", "stage-9"]
		var pv_n: Label = lobby.get("_preview_name")
		var pv_i: Label = lobby.get("_preview_info")
		var pv_ov: Label = lobby.get("_preview_overlay_info")
		var pv_stars = lobby.get("_preview_stars")
		var pv_diff: Label = lobby.get("_preview_diff_label")
		for ei in range(EXPECT.size()):
			var e: Array = EXPECT[ei]
			var eo: Array = EXPECT_OVERLAY[ei]
			var ed: Array = EXPECT_DIFF[ei]
			lobby.call("_select_stage", str(e[0]))
			_check(pv_n != null and str(pv_n.text).contains(str(e[1])), "preview name for %s is '%s'" % [str(e[0]), str(e[1])])
			_check(pv_i != null and str(pv_i.text).contains("%d웨이브" % int(e[2])), "preview info for %s shows '%d웨이브'" % [str(e[0]), int(e[2])])
			_check(pv_ov != null and str(pv_ov.text).contains("입구 %d개" % int(eo[1])), "preview overlay for %s shows '입구 %d개'" % [str(e[0]), int(eo[1])])
			_check(pv_ov != null and str(pv_ov.text).contains(str(eo[2])), "preview overlay for %s shows gimmick '%s'" % [str(e[0]), str(eo[2])])
			_check(pv_stars != null and int(pv_stars.get("stars")) == int(ed[0]), "preview stars for %s is %d" % [str(e[0]), int(ed[0])])
			_check(pv_diff != null and str(pv_diff.text) == str(ed[1]), "preview difficulty for %s is '%s'" % [str(e[0]), str(ed[1])])
		# Back to the fresh state for the remaining checks.
		_gs.cleared_stages = []
		_gs.selected_stage = "stage-1"
		lobby.call("_select_stage", "stage-1")
		if lobby.has_method("_refresh_stage_rows"):
			lobby.call("_refresh_stage_rows")

	# --- Unlock state via GameState (fresh save: only stage 1).
	var unlock_ok: bool = true
	for n in range(1, 11):
		if _gs.is_stage_unlocked(n) != (n == 1):
			unlock_ok = false
			print("[FAIL] is_stage_unlocked(%d) = %s on fresh save" % [n, str(_gs.is_stage_unlocked(n))])
	_check(unlock_ok, "fresh save: only stage 1 unlocked (GameState)")

	# --- Selecting a locked stage is refused; stage 1 selects fine.
	if lobby.has_method("_select_stage"):
		lobby.call("_select_stage", "stage-2")
		_check(str(lobby.get("_selected_stage")) == "stage-1", "locked stage-2 select refused (still stage-1)")
		lobby.call("_select_stage", "stage-1")
		_check(str(lobby.get("_selected_stage")) == "stage-1", "stage-1 select works")
	else:
		_failures.append("lobby has no _select_stage method")
		print("[FAIL] lobby has no _select_stage method")

	# --- Beads label, top buttons, preview panel, launch button.
	var all_text: String = _subtree_text(lobby)
	_check(all_text.contains("영혼구슬"), "beads label present (영혼구슬)")
	_check(all_text.contains("5 / 5") or all_text.contains("5/5"), "beads label shows 5 / 5 on fresh save")
	var buttons: Array = _collect_buttons(lobby)
	var btn_text: String = " | ".join(buttons)
	_check(btn_text.contains("광고"), "ad button present (got: %s)" % btn_text)
	_check(btn_text.contains("조합식"), "recipe button present (조합식)")
	_check(btn_text.contains("타워 도감"), "gallery button present (타워 도감)")
	_check(btn_text.contains("출전"), "launch button present (출전)")

	var pv_name: Label = lobby.get("_preview_name")
	var pv_info: Label = lobby.get("_preview_info")
	var pv_art: TextureRect = lobby.get("_preview_art")
	_check(pv_name != null and str(pv_name.text).contains("푸른 초원"), "preview name shows stage 1 (푸른 초원)")
	_check(pv_info != null and str(pv_info.text).contains("10웨이브"), "preview info shows 10웨이브")
	_check(pv_art != null, "preview art node exists")
	_check(pv_art != null and pv_art.texture != null, "preview art texture loads (stage-1 bg art)")
	_check(pv_art != null and pv_art.texture != null and str(pv_art.texture.resource_path).contains("bg-stage1.webp"), "preview art is bg-stage1.webp (got %s)" % str(pv_art.texture.resource_path if pv_art != null and pv_art.texture != null else "none"))
	_check(pv_art != null and pv_art.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED, "preview art is cover-fit (no letterboxing)")
	var pv_ov2: Label = lobby.get("_preview_overlay_info")
	_check(pv_ov2 != null and str(pv_ov2.text).contains("10웨이브") and str(pv_ov2.text).contains("입구 1개"), "preview overlay shows waves + entrances (got '%s')" % str(pv_ov2.text if pv_ov2 != null else "none"))

	# --- Island + UI art textures all load.
	var card_art: Dictionary = lobby.get("_card_art")
	_check(card_art is Dictionary and card_art.size() == 10, "10 island art nodes (got %s)" % str(card_art.size() if card_art is Dictionary else "n/a"))
	if card_art is Dictionary:
		for e in EXPECT:
			var art: TextureRect = card_art.get(str(e[0]))
			_check(art != null and art.texture != null, "island texture loads: %s" % str(e[0]))
	var ui_paths: Array = [
		"res://assets/art/lobby-ui/soul-bead-orb.png",
		"res://assets/art/lobby-ui/ad-play.png",
		"res://assets/art/lobby-ui/recipe-flask.png",
		"res://assets/art/lobby-ui/gallery-book.png",
		"res://assets/art/lobby-ui/launch-frame.png",
		"res://assets/art/lobby-ui/game-logo.png",
	]
	for p in ui_paths:
		_check(ResourceLoader.exists(p), "UI art exists: %s" % p)
		if ResourceLoader.exists(p):
			var t: Texture2D = load(p) as Texture2D
			_check(t != null, "UI art loads: %s" % p)

	# --- World-map extras: only asserted when the new lobby is present.
	var worldmap: bool = _detect_worldmap(lobby)
	if worldmap:
		print("[worldmap] world-map lobby detected — asserting islands + dotted path")
		_check(stage_nodes.size() == 10, "world-map: 10 island nodes")
		var path_node: Node = _find_dotted_path(lobby)
		_check(path_node != null, "world-map: dotted-path node exists")
		if path_node != null:
			var pts: Variant = path_node.get("points")
			_check(pts is PackedVector2Array and (pts as PackedVector2Array).size() == 10, "world-map: dotted path has 10 island centers (got %s)" % str(pts))
			_check(path_node.has_method("set_points"), "world-map: dotted path is the MapPath control")
		var launch_btn: Button = _find_button(lobby, "출전")
		if launch_btn != null:
			var pos: Vector2 = launch_btn.get_global_rect().get_center()
			var vp: Vector2 = get_viewport().get_visible_rect().size
			_check(pos.x > vp.x * 0.6 and pos.y > vp.y * 0.6, "world-map: launch button bottom-right (at %s of %s)" % [str(pos), str(vp)])
		else:
			_check(false, "world-map: launch button not found for position check")
	else:
		print("[worldmap] not present — old card-grid lobby, world-map checks skipped")

	# --- Draw calls (M1 bar: < 200, same as battle).
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] lobby draw calls in frame: %d" % draws)
	_check(draws < 200, "lobby draw calls < 200 (got %d)" % draws)


## Stage nodes from the lobby script's own dicts if present
## (_card_panels old, _island_nodes/_stage_nodes new), else any node
## carrying a "stage_id" meta, else nodes named "stage-N".
func _find_stage_nodes(lobby: Control) -> Dictionary:
	for key in ["_card_panels", "_island_nodes", "_stage_nodes", "_stage_panels"]:
		var v: Variant = lobby.get(key)
		if v is Dictionary and (v as Dictionary).size() == 10:
			return v
	var found: Dictionary = {}
	var all: Array = []
	_collect(lobby, all)
	for n in all:
		var sid: String = str(n.get_meta("stage_id", ""))
		if sid != "" and sid.begins_with("stage-"):
			found[sid] = n
	if found.size() == 10:
		return found
	for n in all:
		var nm: String = str(n.name)
		if nm.begins_with("stage-") and nm.length() <= 9:
			found[nm] = n
	return found


func _detect_worldmap(lobby: Control) -> bool:
	for key in ["_world_map", "_islands", "_island_nodes", "_dotted_path", "_map_path"]:
		var v: Variant = lobby.get(key)
		if v != null:
			return true
	var all: Array = []
	_collect(lobby, all)
	for n in all:
		var nm: String = str(n.name).to_lower()
		if nm.contains("worldmap") or nm.contains("world_map") or nm.contains("island") or nm.contains("dotted") or nm.contains("mappath") or nm.contains("map_path"):
			return true
		if n is Line2D:
			return true
	return false


func _find_dotted_path(lobby: Control) -> Node:
	# Primary: the lobby's own _map_path (MapPath inner class, a
	# TextureRect showing the dots baked into one ImageTexture).
	# Its runtime node name is not "MapPath", so a name walk alone
	# misses it.
	var mp: Variant = lobby.get("_map_path")
	if mp is Node:
		return mp
	var all: Array = []
	_collect(lobby, all)
	for n in all:
		var nm: String = str(n.name).to_lower()
		if nm.contains("dotted") or nm.contains("mappath") or nm.contains("map_path") or nm.contains("pathline") or nm.contains("path_line"):
			return n
		if n is Line2D:
			return n
	return null


func _collect(node: Node, out: Array) -> void:
	out.append(node)
	for ch in node.get_children():
		_collect(ch, out)


func _subtree_text(node: Node) -> String:
	var parts: Array = []
	var all: Array = []
	_collect(node, all)
	for n in all:
		if n is Label:
			parts.append((n as Label).text)
		elif n is Button:
			parts.append((n as Button).text)
	return " ".join(parts)


func _collect_buttons(node: Node) -> Array:
	var out: Array = []
	var all: Array = []
	_collect(node, all)
	for n in all:
		if n is Button:
			var b := n as Button
			# Icon buttons are textless Buttons over an image; their
			# label text lives in tooltip_text (see
			# lobby._make_icon_button).
			out.append(b.text if b.text != "" else b.tooltip_text)
		elif n is TextureButton:
			out.append((n as TextureButton).tooltip_text)
	return out


func _find_button(node: Node, needle: String) -> Button:
	var all: Array = []
	_collect(node, all)
	for n in all:
		if n is Button and (n as Button).text.contains(needle):
			return n
	return null
