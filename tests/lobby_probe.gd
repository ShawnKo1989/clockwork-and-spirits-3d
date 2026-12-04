extends Node
## Headless lobby load test (2026-11-26, world-map redesign).
## Run: ~/godot/godot --headless --path <project> res://tests/lobby_probe.tscn
## Checks:
##  * scenes/lobby.tscn instantiates headless with no script error, data loads.
##  * 10 stage nodes exist with the correct names/mob counts from
##    data/stages.json (1 푸른 초원 800개체, 2 바람의 계곡 1000개체,
##    3 이끼 고대 유적 1200개체, 4 안개 낀 늪지대 1400개체,
##    5 황금빛 사막 1600개체, 6 메마른 협곡 1800개체,
##    7 잿빛 전장 2000개체, 8 얼어붙은 설원 2200개체,
##    9 불타는 마을 2400개체, 10 군주의 심연 2600개체).
##    Mob count = flood target 800 + 200*(n-1) (2026-12-03, user:
##    preview shows mob count, not waves — the game is flood).
##    Ch.87 (2026-12-04, user): +300 mobs on every stage.
##  * Unlock state on a fresh save: only stage 1 unlocked (GameState +
##    node state text "잠김" on stages 2-10, not on stage 1); selecting a
##    locked stage SHOWS its preview (dimmed art, "잠김") but keeps
##    the launch disabled (2026-12-03); selecting stage 1 works.
##  * Top buttons (recipe / gallery / settings), preview panel
##    (stage-1 art + name + mob count), and the golden launch button
##    ("출전") all exist. NOTE (2026-11-30, Steam): the Soul Bead
##    label and the ad button are gone with the beads/ads removal.
##  * World-map extras (ONLY when the new lobby is present — skipped,
##    not failed, on the old card-grid lobby): 10 island nodes, a
##    dotted-path node, launch button bottom-right.
##  * Island art: all 10 transparent island textures load
##    (assets/art/lobby-islands/), and the 6 converted UI images load
##    (assets/art/lobby-ui/: recipe, gallery, launch frame, logo).
##  * Lobby draw calls < 200 (M1 criterion, same bar as battle).
## Works against BOTH lobbies: the old card-grid lobby exposes its
## stage nodes via _card_panels, the new world-map lobby via
## _island_nodes/_stage_nodes (or a "stage_id" meta on the node).
## Prints LOBBY_PROBE_OK on success, LOBBY_PROBE_FAIL otherwise.
## The GameState save is snapshotted at start and restored on exit.

const EXPECT: Array = [
	["stage-1", "푸른 초원", 800],
	["stage-2", "바람의 계곡", 1000],
	["stage-3", "이끼 고대 유적", 1200],
	["stage-4", "안개 낀 늪지대", 1400],
	["stage-5", "황금빛 사막", 1600],
	["stage-6", "메마른 협곡", 1800],
	["stage-7", "잿빛 전장", 2000],
	["stage-8", "얼어붙은 설원", 2200],
	["stage-9", "불타는 마을", 2400],
	["stage-10", "군주의 심연", 2600],
]

## Preview-panel overlay expectations (redesign 2026-11-26): per stage,
## [stage id, entrance count (from paths in stages.json), gimmick keyword].
## Entrance counts updated 2026-12-03 (Ch.63): paths changed in the
## Stage 2/3 flood rounds — S2 3, S3 2, S4 6, S5 3, S6 5, S9 4, S10 4.
## S3 gimmick is "기믹 없음" — the old altar was removed in Round 55.
const EXPECT_OVERLAY: Array = [
	["stage-1", 1, "기믹 없음"], ["stage-2", 3, "기믹 없음"],
	["stage-3", 2, "기믹 없음"], ["stage-4", 6, "기믹 없음"],
	["stage-5", 3, "고지대"], ["stage-6", 5, "봉인"],
	["stage-7", 2, "기믹 없음"], ["stage-8", 3, "서리"],
	["stage-9", 4, "기믹 없음"], ["stage-10", 4, "기믹 없음"],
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
		# Restore the three settings flags exactly (ch. 33): the old
		# single `muted` cannot represent a split state (e.g. BGM off
		# with SFX on), so restoring through it would clobber one flag.
		_gs.set("bgm_on", bool(_snap.get("bgm_on", true)))
		_gs.set("sfx_on", bool(_snap.get("sfx_on", true)))
		_gs.set("show_enemy_hp_bars", bool(_snap.get("show_enemy_hp_bars", true)))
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
		"muted": bool(_gs.muted),
		"bgm_on": bool(_gs.bgm_on),
		"sfx_on": bool(_gs.sfx_on),
		"show_enemy_hp_bars": bool(_gs.show_enemy_hp_bars),
	}
	# Fresh save: nothing cleared, stage 1 selected.
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"

	var data: DataLoader = DataLoader.new()
	_check(data.load_all(), "data loads (towers/enemies/waves/stages)")
	_check(data.stages.size() == 10, "10 stages in data (got %d)" % data.stages.size())
	for e in EXPECT:
		var s: Dictionary = data.stage(str(e[0]))
		_check(not s.is_empty(), "%s exists in data" % str(e[0]))
		if s.is_empty():
			continue
		_check(str(s.get("name", "")) == str(e[1]), "%s name '%s' (got '%s')" % [str(e[0]), str(e[1]), str(s.get("name", ""))])
		# Mob count (2026-12-03): EXPECT's third column is the flood
		# target 800 + 200*(n-1) — the count the preview shows.
		var n: int = int(str(e[0]).trim_prefix("stage-"))
		_check(800 + 200 * maxi(0, n - 1) == int(e[2]), "%s mob count %d matches flood target 800+200*(n-1)" % [str(e[0]), int(e[2])])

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
		# Island nodes show name + state badge only — no mob count on
		# the island itself (same as the reference image: the mob
		# count lives in the preview panel, checked per-stage below).
		if sid == "stage-1":
			_check(not text.contains("잠김"), "stage-1 node is NOT locked")
		else:
			_check(text.contains("잠김"), "%s node shows locked (잠김)" % sid)

	# --- Mob counts per stage, via the preview panel: unlock everything
	# temporarily, select each stage, check preview name + mob count.
	# Also checks the redesigned preview overlay (2026-11-26): drawn
	# stars + difficulty label, mob count / entrances / gimmick lines.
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
			# The preview crossfades (polish round 2026-11-26):
			# the text swaps ~0.13s after the call, so wait out
			# the ~0.31s fade before asserting the new content.
			await get_tree().create_timer(0.45).timeout
			_check(pv_n != null and str(pv_n.text).contains(str(e[1])), "preview name for %s is '%s'" % [str(e[0]), str(e[1])])
			# Mob count (2026-12-03, user): the preview shows
			# "%d개체" (flood target 800 + 200*(n-1)), not waves.
			var _want: String = "%d개체" % int(e[2])
			_check(pv_i != null and str(pv_i.text).contains(_want), "preview info for %s shows '%s'" % [str(e[0]), _want])
			_check(pv_i != null and not str(pv_i.text).contains("웨이브"), "preview info for %s has no wave text" % str(e[0]))
			# Overlay count line (first line) must not say waves either.
			# The gimmick line below it may still mention waves (S8
			# frost "5웨이브마다" is a mechanic description, accurate
			# while S8 is classic — see GDD Ch.63).
			var _ov_first: String = str(pv_ov.text).split("\n")[0] if pv_ov != null else ""
			_check(not _ov_first.contains("웨이브"), "preview overlay count line for %s has no wave text" % str(e[0]))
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

	# --- Selecting a locked stage SHOWS its preview but keeps the
	# launch disabled (2026-12-03, user); stage 1 selects fine.
	if lobby.has_method("_select_stage"):
		lobby.call("_select_stage", "stage-2")
		_check(str(lobby.get("_selected_stage")) == "stage-2", "locked stage-2 select selects it (preview shows)")
		# The preview crossfades (~0.31s): wait for the swap
		# before asserting its contents.
		await get_tree().create_timer(0.5).timeout
		var pv_name: Label = lobby.get("_preview_name")
		var pv_info: Label = lobby.get("_preview_info")
		var pv_art: TextureRect = lobby.get("_preview_art")
		_check(pv_name != null and str(pv_name.text) == "2. 바람의 계곡", "locked preview name is stage-2 (got '%s')" % str(pv_name.text if pv_name != null else "?"))
		_check(pv_info != null and str(pv_info.text).contains("잠김"), "locked preview info shows '잠김' (got '%s')" % str(pv_info.text if pv_info != null else "?"))
		_check(pv_art != null and pv_art.modulate == Color(0.70, 0.70, 0.74), "locked preview art is dimmed (LOCKED_DIM)")
		# Locked launch swap (bug fix 2026-11-26): a locked click
		# hides the whole launch control and shows the locked
		# message centered in its 296x98 slot; an unlocked select
		# restores the button. The old message label below the wrap
		# is cleared so the text never appears twice.
		var lw: Control = lobby.get("_launch_wrap")
		var lm: Label = lobby.get("_locked_message_label")
		var ml: Label = lobby.get("_message_label")
		_check(lw != null and not lw.visible, "locked select hides launch wrap")
		_check(lm != null and lm.visible, "locked select shows locked message")
		_check(lm != null and str(lm.text) == "이전 스테이지를 클리어해야 합니다", "locked message text (got '%s')" % str(lm.text if lm != null else "?"))
		_check(lm != null and lm.custom_minimum_size == Vector2(296, 98), "locked message slot is 296x98 like the launch wrap")
		# Container re-layout runs on the next frame: wait for it
		# before comparing rects.
		await get_tree().process_frame
		_check(lw != null and lm != null and lm.position == lw.position, "locked message sits exactly in the launch slot")
		_check(ml != null and str(ml.text) == "", "locked select clears the message label below")
		lobby.call("_select_stage", "stage-1")
		_check(str(lobby.get("_selected_stage")) == "stage-1", "stage-1 select works")
		_check(lw != null and lw.visible, "unlocked select restores launch wrap")
		_check(lm != null and not lm.visible, "unlocked select hides locked message")
		await get_tree().create_timer(0.5).timeout
		_check(pv_name != null and str(pv_name.text) == "1. 푸른 초원", "unlocked preview name is back to stage-1 (got '%s')" % str(pv_name.text if pv_name != null else "?"))
		_check(pv_art != null and pv_art.modulate == Color.WHITE, "unlocked preview art is undimmed")
	else:
		_failures.append("lobby has no _select_stage method")
		print("[FAIL] lobby has no _select_stage method")

	# --- Top buttons, preview panel, launch button.
	# NOTE (2026-11-30, Steam): the beads label and ad button are
	# gone — assert their ABSENCE, not presence.
	var all_text: String = _subtree_text(lobby)
	_check(not all_text.contains("영혼구슬"), "no beads label anywhere (영혼구슬 absent)")
	_check(not all_text.contains("광고"), "no ad text anywhere (광고 absent)")
	var buttons: Array = _collect_buttons(lobby)
	var btn_text: String = " | ".join(buttons)
	_check(not btn_text.contains("광고"), "no ad button (got: %s)" % btn_text)
	_check(not btn_text.contains("조합식"), "no recipe button (조합식 absent — old system dropped 2026-12-02)")
	_check(btn_text.contains("업그레이드"), "upgrade button present (업그레이드 — renamed from 스킬창 2026-12-02)")
	_check(btn_text.contains("타워 도감"), "gallery button present (타워 도감)")
	_check(btn_text.contains("출전"), "launch button present (출전)")

	var pv_name: Label = lobby.get("_preview_name")
	var pv_info: Label = lobby.get("_preview_info")
	var pv_art: TextureRect = lobby.get("_preview_art")
	_check(pv_name != null and str(pv_name.text).contains("푸른 초원"), "preview name shows stage 1 (푸른 초원)")
	_check(pv_info != null and str(pv_info.text).contains("800개체"), "preview info shows 800개체 (mob count, stage 1)")
	_check(pv_art != null, "preview art node exists")
	_check(pv_art != null and pv_art.texture != null, "preview art texture loads (stage-1 concept or bg art)")
	var pv_path: String = str(pv_art.texture.resource_path) if pv_art != null and pv_art.texture != null else "none"
	# Concept art wins when present (polish round 2026-11-26);
	# bg-stage1.webp is the fallback while it is still generating.
	_check(pv_path.contains("bg-stage1.webp") or pv_path.contains("concept-stage1.webp"), "preview art is concept- or bg-stage1.webp (got %s)" % pv_path)
	_check(pv_art != null and pv_art.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED, "preview art is cover-fit (no letterboxing)")
	var pv_ov2: Label = lobby.get("_preview_overlay_info")
	_check(pv_ov2 != null and str(pv_ov2.text).contains("800개체") and str(pv_ov2.text).contains("입구 1개"), "preview overlay shows mob count + entrances (got '%s')" % str(pv_ov2.text if pv_ov2 != null else "none"))

	# --- Island + UI art textures all load.
	var card_art: Dictionary = lobby.get("_card_art")
	_check(card_art is Dictionary and card_art.size() == 10, "10 island art nodes (got %s)" % str(card_art.size() if card_art is Dictionary else "n/a"))
	if card_art is Dictionary:
		for e in EXPECT:
			var art: TextureRect = card_art.get(str(e[0]))
			_check(art != null and art.texture != null, "island texture loads: %s" % str(e[0]))
	var ui_paths: Array = [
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

	# --- Polish round 2026-11-26: logo size, concept art +
	# fallback, feather shader, hover/press, preview crossfade.
	await _run_polish_checks(lobby)

	# --- Frame assembly + blue aura + black-square fix + strong
	# press (2026-11-26, see _run_frame_checks).
	await _run_frame_checks(lobby)

	# --- Info chip centered above the name banner (final lobby
	# change 2026-11-26, see _run_chip_checks).
	await _run_chip_checks(lobby)

	# --- Lobby BGM (2026-11-26, see _run_bgm_checks).
	await _run_bgm_checks(lobby)

	# --- Tower gallery redesign (2026-11-26, see
	# _run_gallery_checks): 45 cards (39 illustrated + 6 new without art yet), no BenchPreview.
	await _run_gallery_checks(lobby)

	# --- Scrollbar fix + dark-plaque gallery 닫기 (2026-11-26,
	# see _run_scrollbar_checks): no scrollbar renders on either
	# overlay, wheel/drag scrolling still moves the content, and
	# the gallery 닫기 is the same dark plaque as the recipe's.
	await _run_scrollbar_checks(lobby)

	# --- Draw calls (M1 bar: < 200, same as battle).
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] lobby draw calls in frame: %d" % draws)
	_check(draws < 200, "lobby draw calls < 200 (got %d)" % draws)


## Polish round 2026-11-26 checks (see the task): logo ~255x83,
## concept-art path with fallback, feather shader on the art only,
## hover wired on all lobby buttons + islands (plus a functional
## lift check), press plays the click sound, _select_stage starts
## a fade tween and the panel ends fully visible (incl. rapid
## re-clicks).
func _run_polish_checks(lobby: Control) -> void:
	# 1. Logo display size ~255x83 (shrunk ~15% from 300x98).
	var logo: TextureRect = lobby.get("_logo")
	_check(logo != null, "polish: logo node registered (_logo)")
	if logo != null:
		var lsz: Vector2 = logo.custom_minimum_size
		_check(absf(lsz.x - 255.0) < 1.0 and absf(lsz.y - 83.0) < 1.0, "polish: logo display size ~255x83 (got %s)" % str(lsz))

	# 2. Concept-art path format with graceful fallback.
	_check(str(Lobby.PREVIEW_CONCEPT_FMT).contains("concept-stage%d"), "polish: concept art format is concept-stage%%d (got %s)" % str(Lobby.PREVIEW_CONCEPT_FMT))
	var concept_exists: bool = ResourceLoader.exists("res://assets/art/concept/concept-stage1.webp")
	var resolved: String = str(lobby.call("_resolve_preview_art_path", 1))
	if concept_exists:
		_check(resolved.contains("concept-stage1.webp"), "polish: concept art exists and resolver picks it (got %s)" % resolved)
	else:
		print("[polish] concept art not present yet — fallback path exercised")
		_check(resolved.contains("bg-stage1.webp"), "polish: no concept art yet, resolver falls back to bg-stage1.webp (got %s)" % resolved)
		_check(not resolved.contains("concept-stage"), "polish: fallback path is a file that exists (no missing texture)")

	# 3. Feather shader on the preview art; chip untouched.
	var pv_art: TextureRect = lobby.get("_preview_art")
	_check(pv_art != null and pv_art.material is ShaderMaterial, "polish: preview art has a feather shader material")
	if pv_art != null and pv_art.material is ShaderMaterial:
		var code: String = (pv_art.material as ShaderMaterial).shader.code
		_check(code.contains("smoothstep") and code.contains("shader_type canvas_item"), "polish: preview shader is a canvas_item smoothstep edge fade")
	var chip: PanelContainer = lobby.get("_preview_overlay")
	_check(chip != null and chip.material == null, "polish: info chip has NO shader (stays opaque)")
	_check(chip != null and chip.modulate.a >= 0.99, "polish: info chip fully opaque (modulate.a %s)" % str(chip.modulate.a if chip != null else -1))

	# 4. Hover wired on every lobby button + island (connections),
	# and functionally lifting on one island + the launch wrap.
	var hover_targets: Array = []
	var icon_btns: Array = lobby.get("_icon_buttons")
	_check(icon_btns.size() == 3, "polish: 3 top-right icon buttons registered (got %d)" % icon_btns.size())
	for ib in icon_btns:
		hover_targets.append(["icon button", ib])
	var launch_wrap: Control = lobby.get("_launch_wrap")
	if launch_wrap != null:
		hover_targets.append(["launch wrap", launch_wrap])
	var card_panels: Dictionary = lobby.get("_card_panels")
	for sid in card_panels.keys():
		hover_targets.append(["island %s" % str(sid), card_panels[sid]])
	for ht in hover_targets:
		var node: Control = ht[1]
		_check(node.get_signal_connection_list("mouse_entered").size() >= 1, "polish: hover enter connected on %s" % str(ht[0]))
		_check(node.get_signal_connection_list("mouse_exited").size() >= 1, "polish: hover exit connected on %s" % str(ht[0]))
	var island1: Control = card_panels.get("stage-1")
	if island1 != null:
		island1.mouse_entered.emit()
		await get_tree().create_timer(0.25).timeout
		_check(island1.scale.x > 1.02, "polish: island hover lifts scale (got %.3f)" % island1.scale.x)
		island1.mouse_exited.emit()
		await get_tree().create_timer(0.25).timeout
		_check(absf(island1.scale.x - 1.0) < 0.02, "polish: island hover exit restores scale (got %.3f)" % island1.scale.x)
	if launch_wrap != null:
		launch_wrap.mouse_entered.emit()
		await get_tree().create_timer(0.25).timeout
		_check(launch_wrap.scale.x > 1.02, "polish: launch hover lifts scale (got %.3f)" % launch_wrap.scale.x)
		launch_wrap.mouse_exited.emit()
		await get_tree().create_timer(0.25).timeout
		_check(absf(launch_wrap.scale.x - 1.0) < 0.02, "polish: launch hover exit restores scale (got %.3f)" % launch_wrap.scale.x)

	# 5. Press plays the click sound (audio/click.wav) + press
	# effect is wired on the launch + icon buttons.
	var snd = lobby.get("_sound")
	_check(snd != null, "polish: lobby has a SoundManager (_sound)")
	if snd != null:
		_check(snd.has_stream("click"), "polish: click.wav stream loaded in SoundManager")
	var before_clicks: int = int(lobby.get("_click_plays"))
	lobby.call("_play_click")
	_check(int(lobby.get("_click_plays")) == before_clicks + 1, "polish: _play_click increments _click_plays")
	var launch_btn: Button = lobby.get("_launch_button")
	_check(launch_btn != null and _has_pressed_handler(launch_btn, "_on_lobby_button_pressed"), "polish: launch button pressed -> click + press effect")
	for ib in icon_btns:
		var b: Button = _find_button_in(ib)
		_check(b != null and _has_pressed_handler(b, "_on_lobby_button_pressed"), "polish: icon button pressed -> click + press effect")
	if launch_wrap != null:
		var before_press: int = int(lobby.get("_click_plays"))
		lobby.call("_press_feedback", launch_wrap)
		_check(int(lobby.get("_click_plays")) == before_press + 1, "polish: _press_feedback plays the click sound")
		var tweens: Dictionary = lobby.get("_hover_tweens")
		_check(tweens.has(launch_wrap), "polish: _press_feedback registers a tween on the control")

	# 6. Stage-select crossfade: a fade tween starts, the panel
	# ends fully visible on the new content; rapid re-clicks
	# restart the tween and still end visible on the LAST stage.
	_gs.cleared_stages = ["stage-1", "stage-2", "stage-3", "stage-4", "stage-5", "stage-6", "stage-7", "stage-8", "stage-9"]
	lobby.call("_select_stage", "stage-2")
	var ft = lobby.get("_preview_fade_tween")
	_check(ft is Tween and (ft as Tween).is_running(), "polish: _select_stage starts a running preview fade tween")
	await get_tree().create_timer(0.6).timeout
	var pv_name2: Label = lobby.get("_preview_name")
	_check(pv_art != null and pv_art.self_modulate.a > 0.99, "polish: preview ends fully visible after fade (alpha %.2f)" % pv_art.self_modulate.a)
	_check(pv_name2 != null and str(pv_name2.text).contains("바람의 계곡"), "polish: preview content swapped to stage-2 after fade")
	lobby.call("_select_stage", "stage-3")
	lobby.call("_select_stage", "stage-4")
	await get_tree().create_timer(0.6).timeout
	_check(pv_art.self_modulate.a > 0.99, "polish: rapid re-click leaves preview fully visible (alpha %.2f)" % pv_art.self_modulate.a)
	_check(str(pv_name2.text).contains("안개 낀 늪지대"), "polish: rapid re-click ends on stage-4 content")
	var ft2 = lobby.get("_preview_fade_tween")
	_check(not (ft2 is Tween and (ft2 as Tween).is_running()), "polish: no fade tween left running after the transition")


func _has_pressed_handler(btn: Button, method: String) -> bool:
	for conn in btn.get_signal_connection_list("pressed"):
		var c: Callable = conn.get("callable", Callable())
		if c.is_valid() and str(c.get_method()) == method:
			return true
	return false


## Frame assembly + blue aura + black-square fix + strong press
## (2026-11-26). Border / name banner / gears load and sit in the
## right order with the right tints; a null-texture apply falls back
## to the unframed panel with no crash; the selected island wears
## the pulsing blue aura + 3 orbs (no gold glow, no backing panel,
## elliptical shadow only); the launch button sinks on button_down
## and springs back on release.
func _run_frame_checks(lobby: Control) -> void:
	var panel: PanelContainer = lobby.get("_preview_panel")
	_check(panel != null, "frame: preview panel registered (_preview_panel)")

	# 1. The three frame textures exist and load.
	var frame_paths: Array = [
		"res://assets/art/lobby-ui/panel-border-frame.png",
		"res://assets/art/lobby-ui/name-banner-frame.png",
		"res://assets/art/lobby-ui/launch-gears.png",
	]
	for p in frame_paths:
		_check(ResourceLoader.exists(p), "frame: art exists: %s" % p)
		if ResourceLoader.exists(p):
			var t: Texture2D = load(p) as Texture2D
			_check(t != null, "frame: art loads: %s" % p)

	# 2. Border: whole-panel NinePatchRect (frame fix 2026-11-26,
	# supersedes the old width-fit TextureRect), mouse-transparent,
	# warm tint, expanded outward from the panel's rect by the
	# thin gold line's insets so the line sits on the panel edge
	# at any window size (thin-line refinement 2026-11-26),
	# above the panel subtree but below the info chip.
	var border: NinePatchRect = lobby.get("_preview_border")
	_check(border != null, "frame: border node exists (_preview_border)")
	if border != null:
		_check(border.texture != null, "frame: border texture loads")
		_check(border.mouse_filter == Control.MOUSE_FILTER_IGNORE, "frame: border is mouse-transparent (never blocks clicks)")
		_check(border.modulate == Lobby.BORDER_TINT, "frame: border harmony tint %s" % str(border.modulate))
		_check(border.get_parent() == lobby, "frame: border is a root child (above the panel subtree)")
		_check(border.patch_margin_left == Lobby.FRAME_PATCH_MARGIN_SIDE and border.patch_margin_right == Lobby.FRAME_PATCH_MARGIN_SIDE, "frame: border patch side margins keep the corner gears undistorted (got %d/%d)" % [border.patch_margin_left, border.patch_margin_right])
		_check(border.patch_margin_top == Lobby.FRAME_PATCH_MARGIN_TOP_BOTTOM and border.patch_margin_bottom == Lobby.FRAME_PATCH_MARGIN_TOP_BOTTOM, "frame: border patch top/bottom margins keep the bands undistorted (got %d/%d)" % [border.patch_margin_top, border.patch_margin_bottom])
		if border.texture != null:
			# Cropped to the opaque bbox (262x647 measured off the
			# PNG): the raw 353x707 has transparent margins, so an
			# uncropped texture could never hug the panel edge.
			_check(border.texture.get_width() < 353 and border.texture.get_height() < 707, "frame: border texture is cropped to its opaque bbox (got %dx%d, raw is 353x707)" % [border.texture.get_width(), border.texture.get_height()])
		if panel != null:
			var pr: Rect2 = panel.get_global_rect()
			var want: Rect2 = Rect2(pr.position - Lobby.FRAME_LINE_INSET_TOP_LEFT, pr.size + Lobby.FRAME_LINE_INSET_TOP_LEFT + Lobby.FRAME_LINE_INSET_BOTTOM_RIGHT)
			_check(border.get_global_rect() == want, "frame: border expanded so the thin gold line sits ON the panel edge (border %s vs want %s)" % [str(border.get_global_rect()), str(want)])
			_check(panel.clip_contents, "frame: panel clips so the oversized gears are cut at its edges")
	# Final lobby change 2026-11-26: the info chip is NO LONGER a
	# root child overlaid top-left on the art — it lives in the
	# preview vbox, centered in the panel directly above the name
	# banner. The border is the only root-level frame node now;
	# the chip sits 12px clear of the panel edges, so the frame's
	# thin gold line never crosses it. Geometry is asserted in
	# _run_chip_checks below (stage 1 + stage 6).
	var chip: PanelContainer = lobby.get("_preview_overlay")
	_check(chip != null, "frame: info chip exists (_preview_overlay)")
	if chip != null:
		_check(chip.get_parent() != lobby, "frame: info chip is NOT a root child anymore (it lives in the preview vbox)")
		_check(chip.material == null, "frame: info chip has NO shader (stays opaque)")

	# 3. Name banner: label is a child on top of the banner image,
	# 20px gold, banner tinted.
	var wrap: Control = lobby.get("_name_banner_wrap")
	var banner: TextureRect = lobby.get("_name_banner")
	var pv_name: Label = lobby.get("_preview_name")
	_check(wrap != null, "frame: name banner wrap exists")
	_check(banner != null and banner.texture != null, "frame: name banner texture loads")
	if wrap != null and banner != null and pv_name != null:
		_check(pv_name.get_parent() == wrap, "frame: name label is a child of the banner wrap (on top of the image)")
		_check(banner.get_index() < pv_name.get_index(), "frame: banner draws BELOW the name text (z-order)")
		_check(banner.modulate == Lobby.BANNER_TINT, "frame: banner harmony tint %s" % str(banner.modulate))
		var fsz: int = pv_name.get_theme_font_size("font_size")
		_check(fsz == 20, "frame: name on banner is 20px (got %d)" % fsz)
		_check(absf(wrap.custom_minimum_size.x - 296.0) < 1.0 and absf(wrap.custom_minimum_size.y - 98.0) < 1.0, "frame: banner wrap is 296x98 (got %s)" % str(wrap.custom_minimum_size))

	# 4. Gears: behind the plaque (index 0), plaque shrunk so the
	# end gears peek out, gears tinted dark/desaturated, launch
	# text still on top. Frame fix 2026-11-26: the gears are now
	# 470x156 — wider than the 320 panel — so their outer halves
	# are cut off by the panel edges (the gears rect extends past
	# the panel on both sides and the panel clips); the panel
	# background is the warm brown gradient, not navy.
	var gears: TextureRect = lobby.get("_launch_gears")
	var launch_wrap: Control = lobby.get("_launch_wrap")
	var launch_frame: TextureRect = lobby.get("_launch_frame")
	var launch_btn: Button = lobby.get("_launch_button")
	_check(gears != null and gears.texture != null, "frame: gears texture loads")
	if gears != null and launch_wrap != null and launch_frame != null:
		_check(gears.get_parent() == launch_wrap, "frame: gears live in the launch wrap")
		_check(gears.get_index() == 0, "frame: gears are index 0 (behind the plaque)")
		_check(launch_frame.get_index() > gears.get_index(), "frame: plaque draws above the gears")
		_check(gears.modulate == Lobby.GEARS_TINT, "frame: gears harmony tint %s" % str(gears.modulate))
		_check(gears.size == Vector2(470, 156), "frame: gears are 470x156, larger than the panel (got %s)" % str(gears.size))
		_check(launch_frame.size == Vector2(260, 86), "frame: plaque shrunk to 260x86 so gears peek out (got %s)" % str(launch_frame.size))
		_check(gears.mouse_filter == Control.MOUSE_FILTER_IGNORE, "frame: gears are mouse-transparent")
		if panel != null:
			var gr: Rect2 = gears.get_global_rect()
			var pr2: Rect2 = panel.get_global_rect()
			_check(gr.position.x < pr2.position.x - 10.0 and gr.end.x > pr2.end.x + 10.0, "frame: gears overflow the panel on both sides, so the panel edge crops them (gears %s vs panel %s)" % [str(gr), str(pr2)])
	if panel != null:
		var psb: StyleBox = panel.get_theme_stylebox("panel")
		_check(psb is StyleBoxTexture, "frame: panel background is a gradient StyleBoxTexture, not the navy flat stylebox")
		var pv_info: Label = lobby.get("_preview_info")
		if pv_info != null:
			_check(pv_info.get_theme_color("font_color") == DesignTokens.TEXT_PRIMARY, "frame: mob-count line is cream (readable on the warm brown)")
	if launch_btn != null and launch_frame != null:
		_check(launch_btn.get_index() > launch_frame.get_index(), "frame: launch button is above the plaque (text never covered)")

	# 5. Fallback: missing textures -> unframed panel, no crash;
	# then restore the framed panel.
	if lobby.has_method("_apply_preview_frames"):
		# Whatever stage is selected now (the polish checks end on
		# stage-4), the preview must keep showing it through the
		# fallback — no crash, no blank panel.
		var expect_name: String = str(lobby.get("_preview_name").text)
		lobby.call("_apply_preview_frames", null, null, null)
		await get_tree().process_frame
		await get_tree().process_frame
		_check(lobby.get("_preview_border") == null, "frame fallback: no border node when its texture is missing")
		_check(lobby.get("_name_banner_wrap") == null, "frame fallback: no banner wrap when its texture is missing")
		_check(lobby.get("_launch_gears") == null, "frame fallback: no gears when their texture is missing")
		var plain_name: Label = lobby.get("_preview_name")
		var lower: VBoxContainer = lobby.get("_preview_lower_vbox")
		_check(plain_name != null and plain_name.get_parent() == lower, "frame fallback: name label back in the lower vbox (plain, unframed)")
		_check(plain_name != null and plain_name.get_theme_font_size("font_size") == 24, "frame fallback: plain name is 24px again")
		var lf: TextureRect = lobby.get("_launch_frame")
		_check(lf != null and lf.anchor_right == 1.0, "frame fallback: plaque back to full-rect without gears")
		_check(plain_name != null and str(plain_name.text) == expect_name, "frame fallback: preview still shows '%s' (no crash, no blank panel)" % expect_name)
		# Restore the framed panel for the remaining checks.
		lobby.call("_apply_preview_frames", load("res://assets/art/lobby-ui/panel-border-frame.png"), load("res://assets/art/lobby-ui/name-banner-frame.png"), load("res://assets/art/lobby-ui/launch-gears.png"))
		await get_tree().process_frame
		await get_tree().process_frame
		_check(lobby.get("_preview_border") != null, "frame fallback: border restores after re-apply")
		_check(lobby.get("_name_banner_wrap") != null, "frame fallback: banner restores after re-apply")
		_check(lobby.get("_launch_gears") != null, "frame fallback: gears restore after re-apply")
	else:
		_failures.append("lobby has no _apply_preview_frames method")
		print("[FAIL] lobby has no _apply_preview_frames method")

	# 6. Blue aura: 270x200 texture, visible only on the selected
	# island, 3 orbs in front of the art, gentle pulse running.
	var glows: Dictionary = lobby.get("_card_glow")
	var dots_map: Dictionary = lobby.get("_card_dots")
	_check(dots_map.size() == 10, "aura: 3-orb sets registered for 10 islands (got %d)" % dots_map.size())
	for sid in glows.keys():
		var g: TextureRect = glows[sid]
		_check(g != null and g.texture != null, "aura: glow texture loads: %s" % sid)
		if g != null and g.texture != null:
			_check(g.texture.get_width() == 270 and g.texture.get_height() == 200, "aura: glow texture is 270x200, larger than the node (%s)" % str(sid))
		_check(g != null and g.visible == (sid == str(lobby.get("_selected_stage"))), "aura: glow visible only on selected island (%s)" % sid)
		var dots: Array = dots_map.get(sid, [])
		_check(dots.size() == 3, "aura: 3 orbs on %s (got %d)" % [sid, dots.size()])
		for d in dots:
			var dot: TextureRect = d as TextureRect
			_check(dot != null and dot.texture != null, "aura: orb texture loads on %s" % sid)
			_check(dot != null and dot.visible == (sid == str(lobby.get("_selected_stage"))), "aura: orb visible only on selected island (%s)" % sid)
	# Pulse: sample the selected glow's alpha over half a period —
	# it must breathe (range > 0.05), proving the pulse runs.
	var sel_glow: TextureRect = glows.get(str(lobby.get("_selected_stage")))
	if sel_glow != null:
		var samples: Array = []
		for i in range(4):
			samples.append(float(sel_glow.modulate.a))
			await get_tree().create_timer(0.4).timeout
		var lo: float = samples.min()
		var hi: float = samples.max()
		_check(hi - lo > 0.05, "aura: pulse breathes (alpha range %.2f-%.2f over 1.2s)" % [lo, hi])
		_check(sel_glow.scale.x > 0.96 and sel_glow.scale.x < 1.05, "aura: pulse scale stays near 1.0 (got %.3f)" % sel_glow.scale.x)

	# 7. Black-square fix: island panels draw NOTHING (empty
	# stylebox — no rectangular shadow), each island has a soft
	# elliptical shadow texture behind its art.
	var card_panels: Dictionary = lobby.get("_card_panels")
	var shadows: Dictionary = lobby.get("_card_shadow")
	_check(shadows.size() == 10, "shadow: elliptical shadows registered for 10 islands (got %d)" % shadows.size())
	for sid in card_panels.keys():
		var p: PanelContainer = card_panels[sid]
		var sb: StyleBox = p.get_theme_stylebox("panel")
		_check(sb is StyleBoxEmpty, "shadow: %s island panel draws nothing (StyleBoxEmpty, no black square)" % sid)
		var sh: TextureRect = shadows.get(sid)
		_check(sh != null and sh.texture != null, "shadow: elliptical shadow texture on %s" % sid)
		if sh != null:
			var art: TextureRect = lobby.get("_card_art").get(sid)
			_check(art != null and sh.get_index() < art.get_index(), "shadow: shadow sits BEHIND the art on %s" % sid)
			# Flat ellipse sized to the art: a little wider than the
			# art, ~0.38x the art's height (square islands are
			# narrower than wide ones — compare to the art, not a
			# fixed width).
			_check(art != null and absf(sh.size.x - (art.size.x + 20.0)) < 2.0 and absf(sh.size.y - (art.size.y * 0.38 + 10.0)) < 2.0, "shadow: %s shadow is a flat ellipse sized to its art (%s vs art %s)" % [sid, str(sh.size), str(art.size if art != null else Vector2.ZERO)])
			_check(sh.size.y < sh.size.x * 0.5, "shadow: %s shadow is flat (h %.1f < w/2 %.1f)" % [sid, sh.size.y, sh.size.x * 0.5])

	# 8. Strong press: the launch button is wired for sink (down)
	# + spring (up) + click (pressed); pressing it actually sinks
	# to ~0.88 and 3px down, then springs back to 1.0.
	_check(launch_btn != null and _has_signal_handler(launch_btn, "button_down", "_sink_feedback"), "press: launch button_down -> sink")
	_check(launch_btn != null and _has_signal_handler(launch_btn, "button_up", "_release_feedback"), "press: launch button_up -> spring back")
	_check(launch_btn != null and _has_pressed_handler(launch_btn, "_on_lobby_button_pressed"), "press: launch pressed -> click + spring (handler wired)")
	var icon_btns: Array = lobby.get("_icon_buttons")
	for ib in icon_btns:
		var b: Button = _find_button_in(ib)
		_check(b != null and _has_signal_handler(b, "button_down", "_sink_feedback"), "press: icon button_down -> sink")
		_check(b != null and _has_signal_handler(b, "button_up", "_release_feedback"), "press: icon button_up -> spring back")
	if launch_btn != null and launch_wrap != null:
		var base_pos: Vector2 = launch_wrap.position
		var base_scale: float = launch_wrap.scale.x
		launch_btn.button_down.emit()
		await get_tree().create_timer(0.15).timeout
		_check(absf(launch_wrap.scale.x - 0.88) < 0.03, "press: launch sinks to ~0.88 on button_down (got %.3f, was %.3f)" % [launch_wrap.scale.x, base_scale])
		_check(absf(launch_wrap.position.y - (base_pos.y + 3.0)) < 1.5, "press: launch moves down 3px on button_down (got %.1f, want %.1f)" % [launch_wrap.position.y, base_pos.y + 3.0])
		launch_btn.button_up.emit()
		await get_tree().create_timer(0.4).timeout
		_check(absf(launch_wrap.scale.x - 1.0) < 0.03, "press: launch springs back to 1.0 on release (got %.3f)" % launch_wrap.scale.x)
		_check(launch_wrap.position.distance_to(base_pos) < 1.5, "press: launch returns to its layout position on release (got %s, want %s)" % [str(launch_wrap.position), str(base_pos)])
		var prof: Array = lobby.get("_press_profile").get(launch_wrap, [])
		_check(prof.size() == 3 and absf(float(prof[0]) - 0.88) < 0.001 and absf(float(prof[1]) - 3.0) < 0.001, "press: launch uses the deepest profile (0.88 / 3px, got %s)" % str(prof))


## Info chip position (final lobby change 2026-11-26): the chip
## (stars + difficulty + mob count/entrances/gimmick) is centered in
## the 320px preview panel DIRECTLY ABOVE the stage name banner,
## between the art and the banner — never overlaying the art. The
## art is fully uncovered; the chip fits the panel width; nothing
## overlaps; the panel does not overflow (lower block ends inside
## the panel). Checked for stage 1 and for stage 6, whose gimmick
## line ("봉인된 슬롯 16개 (마력석 30에 해제)") is the longest.
func _run_chip_checks(lobby: Control) -> void:
	var panel: PanelContainer = lobby.get("_preview_panel")
	var art: TextureRect = lobby.get("_preview_art")
	var chip: PanelContainer = lobby.get("_preview_overlay")
	var info: Label = lobby.get("_preview_overlay_info")
	var banner: Control = lobby.get("_name_banner_wrap")
	var lower: VBoxContainer = lobby.get("_preview_lower_vbox")
	_check(panel != null and art != null and chip != null and info != null and banner != null and lower != null, "chip: panel/art/chip/info/banner/lower nodes all registered")
	if panel == null or art == null or chip == null or info == null or banner == null or lower == null:
		return
	# Same dark-translucent style, same content, fully opaque.
	var sb: StyleBox = chip.get_theme_stylebox("panel")
	_check(sb is StyleBoxFlat, "chip: stylebox is the dark-translucent StyleBoxFlat (unchanged style)")
	if sb is StyleBoxFlat:
		var c: Color = (sb as StyleBoxFlat).bg_color
		_check(c.a > 0.75 and c.a < 0.9, "chip: dark-translucent fill (alpha %.2f, want ~0.82)" % c.a)
	_check(chip.modulate.a >= 0.99, "chip: fully opaque (modulate.a %.2f)" % chip.modulate.a)
	_check(chip.size.x <= panel.size.x + 0.5, "chip: width %.0f fits the %.0f panel (no overflow)" % [chip.size.x, panel.size.x])
	# Stage 6 first (longest gimmick), then stage 1.
	_gs.cleared_stages = ["stage-1", "stage-2", "stage-3", "stage-4", "stage-5"]
	for sid in ["stage-6", "stage-1"]:
		lobby.call("_select_stage", sid)
		await get_tree().create_timer(0.6).timeout
		await get_tree().process_frame
		await get_tree().process_frame
		var pr: Rect2 = panel.get_global_rect()
		var ar: Rect2 = art.get_global_rect()
		var cr: Rect2 = chip.get_global_rect()
		var br: Rect2 = banner.get_global_rect()
		var lr: Rect2 = lower.get_global_rect()
		_check(absf(cr.get_center().x - pr.get_center().x) < 2.0, "chip %s: horizontally centered in the panel (chip cx %.1f vs panel cx %.1f)" % [sid, cr.get_center().x, pr.get_center().x])
		_check(cr.position.x >= pr.position.x - 0.5 and cr.end.x <= pr.end.x + 0.5, "chip %s: inside the panel horizontally (%s vs %s)" % [sid, str(cr), str(pr)])
		_check(cr.position.y >= ar.end.y - 0.5, "chip %s: starts at/below the art bottom (chip y %.1f, art bottom %.1f) — no overlay on the art" % [sid, cr.position.y, ar.end.y])
		_check(not cr.intersects(ar), "chip %s: does NOT overlap the art (%s vs %s)" % [sid, str(cr), str(ar)])
		_check(cr.end.y <= br.position.y - 0.5, "chip %s: ends above the name banner (chip bottom %.1f, banner top %.1f)" % [sid, cr.end.y, br.position.y])
		_check(not cr.intersects(br), "chip %s: does NOT overlap the name banner" % sid)
		_check(lr.end.y <= pr.end.y + 0.5, "chip %s: lower block ends inside the panel (lower bottom %.1f, panel bottom %.1f) — no overflow" % [sid, lr.end.y, pr.end.y])
		_check(info.get_line_count() <= 3, "chip %s: info label fits in <=3 lines (got %d, gimmick wraps rather than overflows)" % [sid, info.get_line_count()])
		var info_min: Vector2 = info.get_combined_minimum_size()
		_check(info_min.x <= cr.size.x, "chip %s: info min width %.0f fits the %.0f chip (no horizontal overflow)" % [sid, info_min.x, cr.size.x])
		if sid == "stage-6":
			_check(str(info.text).contains("봉인된 슬롯 16개"), "chip stage-6: long gimmick line present ('%s')" % str(info.text).replace("\n", " | "))
	# Back to the fresh state.
	_gs.cleared_stages = []
	_gs.selected_stage = "stage-1"
	lobby.call("_select_stage", "stage-1")
	await get_tree().create_timer(0.6).timeout


func _run_bgm_checks(lobby: Control) -> void:
	# Lobby BGM (2026-11-26): soft cheerful music-box loop, autoplay
	# at -18 dB, looped, silent when muted. File is OGG (tools/gen_bgm.py
	# is the source of truth — the .ogg binary is not on GitHub).
	_check(ResourceLoader.exists(Lobby.BGM_PATH), "bgm: file exists: %s" % Lobby.BGM_PATH)
	var base: AudioStreamOggVorbis = load(Lobby.BGM_PATH) as AudioStreamOggVorbis
	_check(base != null, "bgm: loads as AudioStreamOggVorbis")
	if base != null:
		_check(absf(base.get_length() - 32.0) < 0.5, "bgm: length ~32s (got %.2f)" % base.get_length())
	var player: AudioStreamPlayer = lobby.get("_bgm_player")
	_check(player != null, "bgm: player started with the lobby (_bgm_player)")
	if player != null:
		_check(player.playing, "bgm: player is playing")
		_check(player.stream is AudioStreamOggVorbis, "bgm: player stream is the OGG loop")
		var s: AudioStreamOggVorbis = player.stream as AudioStreamOggVorbis
		if s != null:
			_check(s.loop, "bgm: loop enabled on the player stream")
		_check(absf(player.volume_db - Lobby.BGM_VOLUME_DB) < 0.01, "bgm: volume %.1f dB (want %.1f)" % [player.volume_db, Lobby.BGM_VOLUME_DB])
		_check(player.get_parent() == lobby, "bgm: player is a lobby child (stops on scene change)")
	# BGM-off path (ch. 33: BGM and SFX are separate flags now — the
	# old single `muted` is split into bgm_on / sfx_on): no player may
	# start while bgm_on is off, and it must start again once back on.
	var snd: SoundManager = lobby.get("_sound")
	if player != null:
		_gs.set("bgm_on", false)
		player.queue_free()
		lobby.set("_bgm_player", null)
		await get_tree().process_frame
		lobby.call("_start_bgm")
		_check(lobby.get("_bgm_player") == null, "bgm: silent while bgm_on is off (no player started)")
		_gs.set("bgm_on", true)
		lobby.call("_start_bgm")
		_check(lobby.get("_bgm_player") != null, "bgm: restarts after bgm_on returns")
	# SFX mute is separate: muting SFX must NOT stop the BGM.
	if snd != null and lobby.get("_bgm_player") != null:
		snd.set_muted(true)
		_check((lobby.get("_bgm_player") as AudioStreamPlayer).playing, "bgm: keeps playing while SFX muted")
		snd.set_muted(false)
	# Mute persists through GameState save/load (battle toggle writes it).
	var orig_muted: bool = bool(_gs.muted)
	_gs.set("muted", true)
	_gs.save_game()
	_gs.load_save()
	_check(_gs.muted == true, "bgm: muted persists through save/load")
	_gs.set("muted", orig_muted)
	_gs.save_game()


## Tower gallery redesign (2026-11-26, reference
## Gemini_Generated_Image_mx4hq6mx4hq6mx4h.jpg): 39 of the 45
## towers have illustrations (53 playable after the 2026-12-02
## Lucky Defense round added 8), so the gallery shows art cards
## only — no
## BenchPreview anywhere in the gallery subtree. Unlocked cards
## show the illustration + gold name + "N티어 · 원소 · 역할";
## locked cards show the black silhouette + chains across the top
## + padlock at the bottom and NO text. Panel: dark warm
## near-black brown, double gold border, 4 gear corners, cyan
## title + "해금 X / 53" count, gold 닫기 button.
func _run_gallery_checks(lobby: Control) -> void:
	# A known mix: 13 unlocked spanning tiers 1/2/3/4/5/6 + H-1,
	# so both illustrated and locked cards are exercised.
	_gs.obtained_towers = {
		"1-A": true, "1-B": true, "1-C": true, "1-D": true,
		"1-E": true, "1-F": true, "2-B": true, "2-C": true,
		"3-A": true, "4-A": true, "5-A": true, "6-A": true,
		"H-1": true,
	}
	var ids: Array = lobby.call("_gallery_tower_ids")
	_check(ids.size() == 53, "gallery: 53 playable towers (got %d)" % ids.size())
	_check(not lobby.get("_gallery_built"), "gallery: not built before first open (lazy build)")
	if lobby.has_method("_open_gallery"):
		lobby.call("_open_gallery")
		await get_tree().process_frame
		await get_tree().process_frame
	else:
		_failures.append("lobby has no _open_gallery method")
		print("[FAIL] lobby has no _open_gallery method")
		return
	var overlay: Control = lobby.get("_gallery_overlay")
	_check(overlay != null and overlay.visible, "gallery: overlay visible after _open_gallery")
	_check(lobby.get("_gallery_built"), "gallery: built flag set after first open")
	# Draw-call bar: the lobby content (top bar + map + preview)
	# hides while the gallery is open, so only the dimmed key-art
	# backdrop stays behind the panel — the preview border is a
	# root-level child, so it hides separately.
	var content: Control = lobby.get("_lobby_content")
	_check(content != null and not content.visible, "gallery: lobby content hidden while open (draw-call bar)")
	var border: NinePatchRect = lobby.get("_preview_border")
	_check(border != null and not border.visible, "gallery: preview border hidden while open (root-level child)")
	var grid: GridContainer = lobby.get("_gallery_grid")
	_check(grid != null, "gallery: grid registered (_gallery_grid)")
	if grid == null:
		return
	_check(grid.columns == 5, "gallery: 5-column grid (got %d)" % grid.columns)
	var cards: Array = grid.get_children()
	_check(cards.size() == 53, "gallery: 53 cards in the grid (got %d)" % cards.size())

	# ZERO BenchPreview nodes anywhere in the gallery subtree
	# (script-path check — the bare class name does not reliably
	# resolve in headless runs, see lobby.gd).
	var bench_count: int = 0
	var all: Array = []
	_collect(overlay, all)
	for n in all:
		var sc: Script = n.get_script() as Script
		if sc != null and str(sc.resource_path).ends_with("bench_preview.gd"):
			bench_count += 1
	_check(bench_count == 0, "gallery: ZERO BenchPreview nodes in the gallery subtree (got %d)" % bench_count)

	# Panel: dark warm near-black brown, double gold border,
	# 4 gear corners, cyan title, gold close button.
	var title_l: Label = null
	for n in all:
		if n is Label and (n as Label).text == "타워 도감":
			title_l = n
	_check(title_l != null, "gallery: title '타워 도감' present")
	if title_l != null:
		_check(title_l.get_theme_color("font_color") == DesignTokens.ETHER, "gallery: title is ETHER cyan")
		_check(title_l.get_theme_font_size("font_size") == 24, "gallery: title is 24px (got %d)" % title_l.get_theme_font_size("font_size"))
	var gears: Array = lobby.get("_gallery_gears")
	_check(gears.size() == 4, "gallery: 4 gear corner ornaments (got %d)" % gears.size())
	for g in gears:
		var gr: TextureRect = g as TextureRect
		_check(gr != null and gr.texture != null, "gallery: gear corner texture loads")
		if gr != null and gr.texture != null:
			_check(gr.texture.resource_path.ends_with("gear-corner.png"), "gallery: gear corner is gear-corner.png (got %s)" % gr.texture.resource_path)
		# Clamp bug (first render 2026-11-26): setting the texture
		# before EXPAND_IGNORE_SIZE forced a 120px minimum and the
		# 90px size assignment was clamped up — the top-right gear
		# then covered the 닫기 button. Size must be exactly 64.
		if gr != null:
			_check(gr.size == Vector2(Lobby.GALLERY_GEAR_SIZE, Lobby.GALLERY_GEAR_SIZE), "gallery: gear corner draws at %dpx (got %s)" % [int(Lobby.GALLERY_GEAR_SIZE), str(gr.size)])
	_check(lobby.get("_gallery_close_button") != null, "gallery: close button registered (_gallery_close_button)")
	var close_btn: Button = _find_button(overlay, "닫기")
	_check(close_btn != null, "gallery: dark-plaque '닫기' button present")
	if close_btn != null:
		_check(close_btn == lobby.get("_gallery_close_button"), "gallery: 닫기 button is the registered close button")
		# The button must not intersect any gear corner (same bug).
		for g in gears:
			var gr2: TextureRect = g as TextureRect
			if gr2 != null:
				_check(not close_btn.get_global_rect().intersects(gr2.get_global_rect()), "gallery: 닫기 button does not intersect a gear corner (button %s vs gear %s)" % [str(close_btn.get_global_rect()), str(gr2.get_global_rect())])

	# Count label matches the obtained count (13 / 53).
	var count_l: Label = lobby.get("_gallery_count_label")
	_check(count_l != null and str(count_l.text) == "해금 13 / 53", "gallery: count label '해금 13 / 53' (got '%s')" % str(count_l.text if count_l != null else "none"))

	# Per-card checks.
	var unlocked_seen: int = 0
	var locked_seen: int = 0
	for card in cards:
		var p: PanelContainer = card as PanelContainer
		_check(p != null, "gallery: card is a PanelContainer")
		if p == null:
			continue
		var tid: String = str(p.get_meta("tower_id", ""))
		_check(tid != "", "gallery: card has a tower_id meta")
		var is_unlocked: bool = bool(p.get_meta("unlocked", false))
		var want_unlocked: bool = _gs.obtained_towers.has(tid)
		_check(is_unlocked == want_unlocked, "gallery: card %s unlocked=%s (want %s)" % [tid, str(is_unlocked), str(want_unlocked)])
		# Gold frame: 2px BRASS border, dark interior.
		var sb: StyleBox = p.get_theme_stylebox("panel")
		_check(sb is StyleBoxFlat, "gallery: card %s has a StyleBoxFlat frame" % tid)
		if sb is StyleBoxFlat:
			var f: StyleBoxFlat = sb as StyleBoxFlat
			_check(f.border_width_left == 2 and f.border_width_top == 2, "gallery: card %s frame is 2px (got %d/%d)" % [tid, f.border_width_left, f.border_width_top])
			_check(f.border_color == DesignTokens.BRASS, "gallery: card %s frame is BRASS" % tid)
		var art: TextureRect = p.find_child("Art", true, false) as TextureRect
		_check(art != null, "gallery: card %s has an Art TextureRect" % tid)
		if art == null:
			continue
		# NOTE (2026-11-30): the 6 new towers (1-G/1-H/2-J/2-K/6-E/
		# H-5) have no illustration or silhouette yet — their cards
		# have an empty image area until the illustration round.
		var has_art: bool = str(Lobby.TOWER_ART.get(tid, "")) != ""
		_check(art.texture != null or not has_art, "gallery: card %s art texture loads (no art yet: %s)" % [tid, str(not has_art)])
		# Image-area bg: near-black for unlocked (black-bg art
		# blends), lighter slate for locked (black silhouette
		# must read against it — first render showed it invisible
		# on near-black).
		var img_bg: PanelContainer = p.find_child("ImageBg", true, false) as PanelContainer
		_check(img_bg != null, "gallery: card %s has an ImageBg panel" % tid)
		if img_bg != null:
			var bg_sb: StyleBox = img_bg.get_theme_stylebox("panel")
			if bg_sb is StyleBoxFlat:
				var want_bg: Color = Lobby.GALLERY_IMAGE_BG_LOCKED if not is_unlocked else Lobby.GALLERY_IMAGE_BG
				_check((bg_sb as StyleBoxFlat).bg_color == want_bg, "gallery: card %s image bg is %s (got %s)" % [tid, "slate (locked)" if not is_unlocked else "near-black (unlocked)", str((bg_sb as StyleBoxFlat).bg_color)])
		var art_path: String = str(art.texture.resource_path) if art.texture != null else "none"
		var name_l: Label = p.get_meta("name_label") as Label
		var sub_l: Label = p.get_meta("sub_label") as Label
		if is_unlocked:
			unlocked_seen += 1
			_check(art_path.ends_with(".webp") and not art_path.contains("sil_"), "gallery: unlocked card %s shows its illustration (got %s)" % [tid, art_path])
			_check(name_l != null and str(name_l.text) != "" and str(name_l.text) != "???", "gallery: unlocked card %s shows its name (got '%s')" % [tid, str(name_l.text if name_l != null else "none")])
			if name_l != null:
				_check(name_l.get_theme_color("font_color") == DesignTokens.grade_color_for(lobby.data.tower(tid)), "gallery: unlocked card %s name is its grade color (%s)" % [tid, DesignTokens.grade_name(lobby.data.tower(tid))])
			_check(sub_l != null and str(sub_l.text).begins_with(DesignTokens.grade_name(lobby.data.tower(tid)) + " · "), "gallery: unlocked card %s shows '등급 · 원소 · 역할' (got '%s')" % [tid, str(sub_l.text if sub_l != null else "none")])
			_check(p.find_child("Chain", true, false) == null, "gallery: unlocked card %s has NO chain overlay" % tid)
			_check(p.find_child("Padlock", true, false) == null, "gallery: unlocked card %s has NO padlock overlay" % tid)
		else:
			locked_seen += 1
			if has_art:
				_check(art_path.contains("sil_"), "gallery: locked card %s shows its silhouette (got %s)" % [tid, art_path])
			else:
				_check(art.texture == null, "gallery: locked card %s has an empty image area (no art yet, got %s)" % [tid, art_path])
			var chain: TextureRect = p.find_child("Chain", true, false) as TextureRect
			var padlock: TextureRect = p.find_child("Padlock", true, false) as TextureRect
			_check(chain != null and chain.texture != null, "gallery: locked card %s has a chain overlay" % tid)
			if chain != null and chain.texture != null:
				_check(str(chain.texture.resource_path).ends_with("chain-drape.png"), "gallery: locked card %s chain is chain-drape.png" % tid)
				_check(chain.get_global_rect().position.y <= art.get_global_rect().position.y + 2.0, "gallery: locked card %s chain sits at the TOP of the image area" % tid)
			_check(padlock != null and padlock.texture != null, "gallery: locked card %s has a padlock overlay" % tid)
			if padlock != null and padlock.texture != null:
				_check(str(padlock.texture.resource_path).ends_with("padlock.png"), "gallery: locked card %s padlock is padlock.png" % tid)
				_check(padlock.get_global_rect().get_center().y > art.get_global_rect().get_center().y, "gallery: locked card %s padlock sits at the BOTTOM of the image area" % tid)
			_check(name_l != null and str(name_l.text) == "", "gallery: locked card %s has NO name text (got '%s')" % [tid, str(name_l.text if name_l != null else "none")])
			_check(sub_l != null and str(sub_l.text) == "", "gallery: locked card %s has NO sub text (got '%s')" % [tid, str(sub_l.text if sub_l != null else "none")])
	_check(unlocked_seen == 13, "gallery: 13 unlocked cards in the mix (got %d)" % unlocked_seen)
	_check(locked_seen == 40, "gallery: 40 locked cards in the mix (got %d)" % locked_seen)

	# Close button hides the overlay.
	if close_btn != null:
		close_btn.pressed.emit()
		await get_tree().process_frame
		_check(overlay.visible == false, "gallery: 닫기 hides the overlay")
		_check(content != null and content.visible, "gallery: 닫기 brings the lobby content back")
		_check(border != null and border.visible, "gallery: 닫기 brings the preview border back")
	# Direct-visibility close (the click test closes overlays by
	# setting .visible = false): the content must come back too —
	# the first version only restored it in _close_gallery, so the
	# next click could not reach the gallery button at all.
	if lobby.has_method("_open_gallery"):
		lobby.call("_open_gallery")
		await get_tree().process_frame
		_check(content != null and not content.visible, "gallery: re-open hides the lobby content again")
		overlay.visible = false
		await get_tree().process_frame
		_check(content != null and content.visible, "gallery: direct .visible=false also brings the lobby content back")
		_check(border != null and border.visible, "gallery: direct .visible=false also brings the preview border back")
		# Re-open for the draw-calls check below (it re-opens
		# via _open_gallery anyway); leave it closed here so the
		# lobby draw-call count is not polluted by 45 cards.
	_check(overlay.visible == false, "gallery: overlay left closed after checks")


## Scrollbar fix + dark-plaque gallery 닫기 (2026-11-26).
## Both overlays: vertical_scroll_mode SHOW_NEVER (the bar never
## renders) AND the vertical scrollbar node is hidden; scrolling
## still works via real mouse-wheel events (content position
## actually moves, both directions); the gallery 닫기 is the same
## dark plaque as the recipe's (same builder, same size, same
## stylebox), and the recipe 닫기 is unchanged.
func _run_scrollbar_checks(lobby: Control) -> void:
	# --- Gallery.
	_gs.obtained_towers = {
		"1-A": true, "1-B": true, "1-C": true, "1-D": true,
		"1-E": true, "1-F": true, "2-B": true, "2-C": true,
		"3-A": true, "4-A": true, "5-A": true, "6-A": true,
		"H-1": true,
	}
	if lobby.has_method("_open_gallery"):
		lobby.call("_open_gallery")
		await get_tree().process_frame
		await get_tree().process_frame
	else:
		_failures.append("scrollbar: lobby has no _open_gallery method")
		print("[FAIL] scrollbar: lobby has no _open_gallery method")
		return
	var g_overlay: Control = lobby.get("_gallery_overlay")
	_check(g_overlay != null and g_overlay.visible, "scrollbar: gallery overlay open")
	var g_scroll: ScrollContainer = (lobby.get("_gallery_grid") as GridContainer).get_parent() as ScrollContainer
	_check(g_scroll != null, "scrollbar: gallery ScrollContainer found (grid parent)")
	if g_scroll == null:
		return
	_check(g_scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_NEVER, "scrollbar: gallery vertical_scroll_mode is SHOW_NEVER (got %d)" % g_scroll.vertical_scroll_mode)
	_check(g_scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "scrollbar: gallery horizontal_scroll_mode stays DISABLED")
	_check(not g_scroll.get_v_scroll_bar().visible, "scrollbar: gallery VScrollBar node is hidden (bar never renders)")
	_check(not g_scroll.get_h_scroll_bar().visible, "scrollbar: gallery HScrollBar node is hidden")
	# The grid must actually overflow, or the scroll test is vacuous.
	var g_bar: VScrollBar = g_scroll.get_v_scroll_bar()
	_check(g_bar.max_value > g_bar.page, "scrollbar: gallery content overflows (max %.0f > page %.0f) — scroll test is real" % [g_bar.max_value, g_bar.page])
	# Wheel down moves the content; wheel up brings it back.
	var g_before: float = g_scroll.scroll_vertical
	_check(g_before == 0.0, "scrollbar: gallery starts at scroll_vertical 0 (got %.1f)" % g_before)
	await _wheel(g_scroll, true, 5)
	var g_down: float = g_scroll.scroll_vertical
	print("[scrollbar] gallery wheel-down: %.1f -> %.1f" % [g_before, g_down])
	_check(g_down > g_before, "scrollbar: gallery wheel-down moves content (%.1f -> %.1f)" % [g_before, g_down])
	await _wheel(g_scroll, false, 5)
	var g_up: float = g_scroll.scroll_vertical
	print("[scrollbar] gallery wheel-up: %.1f -> %.1f" % [g_down, g_up])
	_check(g_up < g_down, "scrollbar: gallery wheel-up moves content back (%.1f -> %.1f)" % [g_down, g_up])
	_check(g_up <= 0.5, "scrollbar: gallery wheel-up returns to the top (got %.1f)" % g_up)
	# NOTE: mouse-DRAG scrolling is deliberately NOT asserted here.
	# Godot 4.4 ScrollContainer::gui_input returns early on a
	# mouse press unless DisplayServer::is_touchscreen_available()
	# (scene/gui/scroll_container.cpp) — on desktop/headless, mouse
	# drag is not a scroll gesture by engine design; only the wheel
	# (verified above) and touch-drag on touch devices scroll. The
	# gate is touchscreen availability, NOT the scroll mode, so
	# SHOW_NEVER changes nothing about drag on the real target
	# (iPad Safari, where touch is available and the drag path is
	# enabled exactly as before this fix).
	# Gallery 닫기 is the dark plaque (same builder as the recipe).
	var g_close: Button = lobby.get("_gallery_close_button")
	_check_dark_plaque(g_close, "gallery")
	if g_close != null:
		_check(g_close.get_theme_font_size("font_size") == 17, "scrollbar: gallery 닫기 font is 17px (got %d)" % g_close.get_theme_font_size("font_size"))
		_check(g_close.get_theme_color("font_color") == DesignTokens.BRASS_LIGHT, "scrollbar: gallery 닫기 text is BRASS_LIGHT (dark plaque, not gold)")
		# No clipping/overlap in the header: the button stays
		# inside the viewport and clear of the gear corners.
		var g_rect: Rect2 = g_close.get_global_rect()
		var vp: Rect2 = get_viewport().get_visible_rect()
		_check(vp.encloses(g_rect), "scrollbar: gallery 닫기 fully inside the viewport (button %s, viewport %s)" % [str(g_rect), str(vp)])
		var gears: Array = lobby.get("_gallery_gears")
		for g in gears:
			var gr: TextureRect = g as TextureRect
			if gr != null:
				_check(not g_rect.intersects(gr.get_global_rect()), "scrollbar: gallery 닫기 (dark plaque) does not intersect a gear corner")
	if lobby.has_method("_close_gallery"):
		lobby.call("_close_gallery")
		await get_tree().process_frame
	_check(g_overlay != null and not g_overlay.visible, "scrollbar: gallery 닫기 path still closes the overlay")

	# --- Skill tree (2026-12-02, Lucky Defense): replaces the
	# removed recipe book in this slot — the recipe button is gone
	# (old system dropped), 스킬창 opens the skill tree instead.
	# Same dark-plaque 닫기. NO SCROLL (2026-12-02, skill-window
	# UI): the compact tree fits one screen — the view's parent is
	# a plain Control, not a ScrollContainer, and the view scales
	# its grid to fit the host.
	if lobby.has_method("_open_skill_tree"):
		lobby.call("_open_skill_tree")
		await get_tree().process_frame
		await get_tree().process_frame
	else:
		_failures.append("scrollbar: lobby has no _open_skill_tree method")
		print("[FAIL] scrollbar: lobby has no _open_skill_tree method")
		return
	var s_overlay: Control = lobby.get("_skill_overlay")
	_check(s_overlay != null and s_overlay.visible, "scrollbar: skill overlay open")
	var s_view: Control = lobby.get("_skill_view")
	_check(s_view != null, "scrollbar: skill view exists")
	var s_host: Control = s_view.get_parent() as Control if s_view != null else null
	_check(s_host != null and not (s_host is ScrollContainer), "scrollbar: skill host is NOT a ScrollContainer (no scroll)")
	if s_host == null:
		return
	_check(s_view.size == s_host.size, "scrollbar: skill view fills its host (%s vs %s)" % [str(s_view.size), str(s_host.size)])
	var s_scale: float = float(s_view.get("_scale"))
	_check(s_scale > 0.8 and s_scale <= 1.0, "scrollbar: skill fit scale readable (got %.2f)" % s_scale)
	# No scrollbar nodes anywhere under the skill overlay.
	var s_has_bar: bool = false
	for ch in s_overlay.find_children("*", "ScrollBar", true, false):
		s_has_bar = true
	_check(not s_has_bar, "scrollbar: no ScrollBar node under the skill overlay")
	# Skill 닫기: the same dark plaque as the gallery's.
	var s_close: Button = _find_button(s_overlay, "닫기")
	_check_dark_plaque(s_close, "skill")
	if s_close != null and g_close != null:
		_check(s_close.size == g_close.size, "scrollbar: skill 닫기 and gallery 닫기 are the same size (%s vs %s)" % [str(s_close.size), str(g_close.size)])
	if lobby.has_method("_close_skill_tree"):
		lobby.call("_close_skill_tree")
		await get_tree().process_frame
	_check(s_overlay != null and not s_overlay.visible, "scrollbar: skill overlay left closed after checks")


## Dark-plaque style assertions for a 닫기 button: dark warm bg,
## 1px BRASS border, BRASS_LIGHT text — NOT the solid-gold
## primary button (BRASS bg, TEXT_ON_BRASS text).
func _check_dark_plaque(btn: Button, tag: String) -> void:
	_check(btn != null, "scrollbar: %s 닫기 button exists" % tag)
	if btn == null:
		return
	var sb: StyleBox = btn.get_theme_stylebox("normal")
	_check(sb is StyleBoxFlat, "scrollbar: %s 닫기 normal stylebox is StyleBoxFlat" % tag)
	if sb is StyleBoxFlat:
		var f: StyleBoxFlat = sb as StyleBoxFlat
		_check(f.bg_color == Color(0.13, 0.11, 0.09), "scrollbar: %s 닫기 bg is the dark plaque (0.13,0.11,0.09), not solid gold (got %s)" % [tag, str(f.bg_color)])
		_check(f.border_color == DesignTokens.BRASS, "scrollbar: %s 닫기 border is BRASS" % tag)
		_check(f.border_width_left == 1 and f.border_width_top == 1, "scrollbar: %s 닫기 border is 1px (got %d/%d)" % [tag, f.border_width_left, f.border_width_top])
	_check(btn.get_theme_color("font_color") == DesignTokens.BRASS_LIGHT, "scrollbar: %s 닫기 font color is BRASS_LIGHT" % tag)


## Push real mouse-wheel events at the scroll area's center.
## local_coords=true: `pos` is in canvas coordinates (the same
## space the controls' get_global_rect() is measured in); the
## default global-coordinate path does not reach the gui at all
## in headless (see tests/lobby_click_test.gd).
func _wheel(scroll: ScrollContainer, down: bool, count: int) -> void:
	var center: Vector2 = scroll.get_global_rect().get_center()
	for i in range(count):
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.position = center
		get_viewport().push_input(ev, true)
		await get_tree().process_frame


func _has_signal_handler(node: Object, signal_name: String, method: String) -> bool:
	for conn in node.get_signal_connection_list(signal_name):
		var c: Callable = conn.get("callable", Callable())
		if c.is_valid() and str(c.get_method()) == method:
			return true
	return false


func _find_button_in(node: Node) -> Button:
	for ch in node.get_children():
		if ch is Button:
			return ch
		var found: Button = _find_button_in(ch)
		if found != null:
			return found
	return null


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
