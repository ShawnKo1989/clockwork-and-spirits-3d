extends Node
## Real-render recipe-book screenshots (2026-11-26, recipe redesign).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/recipe_shot.tscn
## (see tools/recipe_shot.sh — same pattern as tests/gallery_shot.gd.)
## Captures frames into ~/workspace/gallery-verification/:
##   recipe_shot.png            mix: 6 discovered (revealed rows with
##                              illustrations + gold names) + 27
##                              unrevealed (silhouette + ???)
##   recipe_shot_hidden.png     same lobby, scrolled to the bottom:
##                              H-1–H-4 rows (silhouette-only results)
##                              + 6-tier 4-ingredient rows
##   recipe_shot_all.png        all 33 discovered: every row revealed
## Prints RECIPE_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/gallery-verification"

## Same 6-tower mix as tests/recipe_timing.gd.
const MIX_DISCOVERED := {
	"2-A": true, "2-B": true, "3-A": true, "4-A": true,
	"5-A": true, "6-A": true,
}

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("RECIPE_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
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
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.beads = 5
	_gs.bead_updated_at = 0
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	# Shot 1: the 6-discovered mix (revealed + unrevealed in one list).
	_gs.discovered_recipes = MIX_DISCOVERED.duplicate()
	var lobby: Control = await _instantiate_lobby()
	if lobby == null:
		_restore()
		get_tree().quit(1)
		return
	_check_tree(lobby, "mix")
	lobby.call("_open_recipe_book")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] recipe real-render draw calls in frame (mix, top): %d" % draws)
	var ok1: bool = _capture(OUT_DIR + "/recipe_shot.png")

	# Shot 2: same lobby, scrolled to the bottom — H-1–H-4 rows
	# (silhouette-only results) + the 6-tier 4-ingredient rows.
	var scroll: ScrollContainer = (lobby.get("_recipe_vbox") as VBoxContainer).get_parent() as ScrollContainer
	if scroll != null:
		scroll.scroll_vertical = 4000
		await get_tree().process_frame
		await get_tree().process_frame
	var draws2: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] recipe real-render draw calls in frame (mix, bottom): %d" % draws2)
	var ok2: bool = _capture(OUT_DIR + "/recipe_shot_hidden.png")

	# Shot 3: all 33 discovered — every row revealed. Rows bake at
	# build time, so this needs a FRESH lobby.
	lobby.queue_free()
	await get_tree().process_frame
	_gs.discovered_recipes = {}
	# Discover every non-proposed result id via the data loader.
	var dl: RefCounted = load("res://scripts/data_loader.gd").new()
	dl.load_all()
	for r in dl.recipes:
		var rid: String = str(r.get("resultId", ""))
		var rdef: Dictionary = dl.tower(rid)
		if str(rdef.get("status", "")) == "proposed":
			continue
		_gs.discovered_recipes[rid] = true
	print("[discovered] all=%d" % _gs.discovered_recipes.size())
	var lobby2: Control = await _instantiate_lobby()
	if lobby2 == null:
		_restore()
		get_tree().quit(1)
		return
	_check_tree(lobby2, "all")
	lobby2.call("_open_recipe_book")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var draws3: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] recipe real-render draw calls in frame (all 33): %d" % draws3)
	var ok3: bool = _capture(OUT_DIR + "/recipe_shot_all.png")

	# Shot 4: same all-39 lobby, scrolled to the 5-/6-tier rows —
	# checks the 5-A result (t-omega: the strip worker flagged its
	# soft golden halo as faintly rectangular — if it reads as a box
	# here, that must be reported, not fixed in code) and the
	# 6-tier results (t-surtr / t-deus: glow touching the frame
	# corners, inherent to the art).
	var scroll2: ScrollContainer = (lobby2.get("_recipe_vbox") as VBoxContainer).get_parent() as ScrollContainer
	if scroll2 != null:
		scroll2.scroll_vertical = 1800
		await get_tree().process_frame
		await get_tree().process_frame
	var draws4: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] recipe real-render draw calls in frame (all 33, mid): %d" % draws4)
	var ok4: bool = _capture(OUT_DIR + "/recipe_shot_all_mid.png")

	_restore()
	if ok1 and ok2 and ok3 and ok4:
		print("RECIPE_SHOT_OK")
		get_tree().quit(0)
	else:
		print("RECIPE_SHOT_FAIL: shot1=%s shot2=%s shot3=%s shot4=%s" % [str(ok1), str(ok2), str(ok3), str(ok4)])
		get_tree().quit(1)


func _instantiate_lobby() -> Control:
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("RECIPE_SHOT_FAIL: lobby scene failed to load")
		return null
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	return lobby


## Structural checks on the built recipe tree (run BEFORE opening,
## so a failure is visible even if the render looks fine).
func _check_tree(lobby: Control, tag: String) -> void:
	var vbox: VBoxContainer = lobby.get("_recipe_vbox") as VBoxContainer
	# Rows are built lazily on first open; build them here so the
	# checks see the real tree (the shot opens right after, and
	# _open_recipe_book will reuse the built rows).
	lobby.call("_open_recipe_book")
	var rows: Array = vbox.get_children()
	print("[check %s] rows=%d (expect 33)" % [tag, rows.size()])
	var bench: int = 0
	var bars: int = 0
	var art_rects: int = 0
	var name_tex: int = 0
	var labels: int = 0
	var sil_results: int = 0
	var revealed_results: int = 0
	var all_nodes: Array = []
	_collect(lobby.get("_recipe_overlay"), all_nodes)
	for n in all_nodes:
		if n is BenchPreview:
			bench += 1
		if n is TextureRect:
			var tr := n as TextureRect
			if tr.texture != null and "recipe-row-bar" in str(tr.texture.resource_path):
				bars += 1
			elif tr.texture != null and ("assets/art/towers/" in str(tr.texture.resource_path)):
				art_rects += 1
			elif tr.texture != null and ("assets/art/recipe/names/" in str(tr.texture.resource_path)):
				name_tex += 1
		if n is Label:
			labels += 1
	print("[check %s] BenchPreview=%d bars=%d tower_art_rects=%d name_tex_rects=%d labels=%d" % [tag, bench, bars, art_rects, name_tex, labels])
	# Per-row: last art TextureRect is the result slot; its texture
	# path tells revealed (t-*.webp) vs silhouette (sil_*.png).
	for row in rows:
		var arts: Array = []
		var row_nodes: Array = []
		_collect(row, row_nodes)
		for n in row_nodes:
			if n is TextureRect:
				var tr := n as TextureRect
				if tr.texture != null and "assets/art/towers/" in str(tr.texture.resource_path):
					arts.append(str(tr.texture.resource_path))
		if arts.is_empty():
			continue
		var last_art: String = str(arts[arts.size() - 1])
		if "sil_" in last_art:
			sil_results += 1
		else:
			revealed_results += 1
	print("[check %s] result slots: revealed=%d silhouette=%d" % [tag, revealed_results, sil_results])


func _collect(node: Node, out: Array) -> void:
	out.append(node)
	for ch in node.get_children():
		_collect(ch, out)


func _capture(path: String) -> bool:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		print("[capture] no viewport texture for ", path)
		return false
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d format=%s" % [path, img.get_width(), img.get_height(), str(img.get_format())])
	var err: int = img.save_png(path)
	print("[capture] saved %s err=%d" % [path, err])
	return err == OK


func _restore() -> void:
	if _gs == null or _snap.is_empty():
		return
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.discovered_recipes = (_snap["recipes"] as Dictionary).duplicate()
	_gs.obtained_towers = (_snap["obtained"] as Dictionary).duplicate()
	_gs.selected_stage = str(_snap["selected"])
	_gs.beads = int(_snap["beads"])
	_gs.bead_updated_at = int(_snap["bead_at"])
	_gs.start_with_carryover = false
	_gs.save_game()
