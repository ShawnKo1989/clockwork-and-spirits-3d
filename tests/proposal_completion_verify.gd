extends Node
## Proposal completion verification (2026-12-03): 4-H 뇌우의 거상
## and 5-E 기후 거신 템페스트 are no longer [제안] — flags removed
## from towers.json / skill_tree.json / skill_tree_data.gd, dedicated
## procedural 3D builders (_build_4h/_build_5e) with tier-grade
## colors (T4 superior cyan #37C8D6, T5 unique gold #FFD700),
## illustrations t-storm/t-tempest + silhouettes, bigger muzzle
## flashes (4-H 2.08x, 5-E 2.6x). Stats unchanged (4-H 92.9,
## 5-E 321.4 — already in tier band).
##
## Run under Xvfb + Mesa, NOT headless (headless has no GL):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/proposal_completion_verify.tscn
## Captures into ~/workspace/proposal-completion/:
##   skill_tree_lightning.png  center view (lightning line visible)
##   battle_prep.png           4-H + 5-E placed on Stage-1 field
##   battle_combat.png         flood running, towers firing
## Prints PROPOSAL_COMPLETION_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/proposal-completion"
const SAVE_PATH := "user://save.json"
const TOWERS_JSON := "res://data/towers.json"
const SKILL_JSON := "res://data/skill_tree.json"

var _gs: Node = null
var _snap: Dictionary = {}
var _snap_had_file: bool = false
var _snap_text: String = ""
var _failures: Array = []
var _battle: Battle = null


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _capture(path: String) -> bool:
	var tex: Texture2D = get_viewport().get_texture()
	if tex == null:
		print("[capture] no viewport texture for ", path)
		return false
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		print("[capture] viewport image empty for ", path)
		return false
	print("[capture] %s %dx%d" % [path, img.get_width(), img.get_height()])
	return img.save_png(path) == OK


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("PROPOSAL_COMPLETION_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
	}
	_snap_had_file = FileAccess.file_exists(SAVE_PATH)
	if _snap_had_file:
		_snap_text = FileAccess.get_file_as_string(SAVE_PATH)

	# --- Data checks (towers.json / skill_tree.json as loaded) ---
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TOWERS_JSON))
	_check(parsed is Dictionary, "towers.json parses")
	var towers: Array = (parsed as Dictionary).get("towers", [])
	_check(towers.size() == 59, "towers.json still has 59 towers (got %d)" % towers.size())
	var by_id: Dictionary = {}
	for tw in towers:
		by_id[str(tw.get("id", ""))] = tw
	var t4h: Dictionary = by_id.get("4-H", {})
	var t5e: Dictionary = by_id.get("5-E", {})
	_check(not t4h.is_empty() and not t5e.is_empty(), "4-H and 5-E exist in towers.json")
	_check(not t4h.has("status"), "4-H has no status field (proposal removed)")
	_check(not t5e.has("status"), "5-E has no status field (proposal removed)")
	_check(is_equal_approx(float(t4h.get("damage", -1.0)), 92.9), "4-H damage unchanged at 92.9")
	_check(is_equal_approx(float(t5e.get("damage", -1.0)), 321.4), "5-E damage unchanged at 321.4")
	# The other four proposed towers are untouched (out of scope).
	for tid in ["3-G", "3-H", "4-G", "5-F"]:
		_check(str(by_id.get(tid, {}).get("status", "")) == "proposed",
			"%s still proposed (untouched)" % tid)
	var sk: Variant = JSON.parse_string(FileAccess.get_file_as_string(SKILL_JSON))
	_check(sk is Dictionary, "skill_tree.json parses")
	var proposal_nodes: Array = []
	for n in (sk as Dictionary).get("nodes", []):
		if str(n.get("flag", "")) == "proposal":
			proposal_nodes.append(str(n.get("id", "?")))
	_check(proposal_nodes.is_empty(), "no proposal flags left in skill_tree.json (got %s)" % str(proposal_nodes))
	# Illustrations exist (color + silhouette).
	for p in ["res://assets/art/towers/t-storm.webp", "res://assets/art/towers/t-tempest.webp",
			"res://assets/art/towers/sil_t-storm.png", "res://assets/art/towers/sil_t-tempest.png"]:
		_check(ResourceLoader.exists(p), "illustration exists: %s" % p)

	# --- Skill tree checks (real lobby + skill tree view) ---
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		_failures.append("lobby scene failed to load")
		_finish()
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await get_tree().process_frame
	await get_tree().process_frame
	lobby.call("_open_skill_tree")
	await get_tree().process_frame
	await get_tree().process_frame
	var view: Control = lobby.get("_skill_view")
	if view == null:
		_failures.append("skill view missing")
		_finish()
		return
	var flags: Dictionary = view.get("_node_flags")
	_check(str(flags.get("lightning-3", "?")) == "", "lightning-3 flag is empty (was proposal)")
	_check(str(flags.get("lightning-4", "?")) == "", "lightning-4 flag is empty (was proposal)")
	var cols: Dictionary = view.get("_node_colors")
	var c3: Color = cols.get("lightning-3", Color.BLACK)
	var c4: Color = cols.get("lightning-4", Color.BLACK)
	_check(c3.is_equal_approx(Color(0.216, 0.784, 0.839)), "lightning-3 node color is superior cyan #37C8D6 (got %s)" % str(c3))
	_check(c4.is_equal_approx(Color(1.0, 0.843, 0.0)), "lightning-4 node color is unique gold #FFD700 (got %s)" % str(c4))
	var btns: Dictionary = view.get("_node_buttons")
	var b3: Button = btns.get("lightning-3", null)
	var b4: Button = btns.get("lightning-4", null)
	_check(b3 != null and b4 != null, "lightning-3/4 node buttons exist")
	if b3 != null:
		_check(b3.icon != null, "lightning-3 shows a real icon (not monogram)")
		_check(b3.text == "", "lightning-3 has no monogram text")
	if b4 != null:
		_check(b4.icon != null, "lightning-4 shows a real icon (not monogram)")
		_check(b4.text == "", "lightning-4 has no monogram text")
	var labels: Dictionary = view.get("_node_status_labels")
	for lid in ["lightning-3", "lightning-4"]:
		var lab: Label = labels.get(lid, null)
		if lab != null:
			_check(not ("제안" in lab.text), "%s status has no 제안 (got '%s')" % [lid, lab.text])
	# Lightning line is in the default centered view (y 490 ~ center 480).
	var ok_cap: bool = _capture(OUT_DIR + "/skill_tree_lightning.png")
	_check(ok_cap, "skill tree lightning render captured")
	lobby.call("_close_skill_tree")
	await get_tree().process_frame
	lobby.queue_free()
	await get_tree().process_frame

	# --- Battle checks (real Stage-1 battle, 4-H then 5-E) ---
	_gs.skill_unlocked = {"1-F": true, "3-D": true, "4-H": true}
	_gs.skill_upgrades = {}
	_gs.evolution_stones = 3
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	var bpacked: PackedScene = load("res://scenes/main.tscn")
	if bpacked == null:
		_failures.append("main scene failed to load")
		_finish()
		return
	_battle = bpacked.instantiate() as Battle
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	var b: Battle = _battle
	# Place 4-H (chain-highest while 5-E is locked) on a CENTRAL slot
	# so the towers sit where the camera looks, not at a map corner.
	var cell4: Vector2i = _central_free_slot(b)
	_check(cell4 != Vector2i(-1, -1), "a central free slot exists for 4-H")
	if cell4 != Vector2i(-1, -1):
		b._on_build_card_pressed("4-H")
		_check(not b.placing_def.is_empty(), "4-H card equips (buildable, proposal gone)")
		_check(b._place_tower_at(cell4), "4-H placed on slot %s" % str(cell4))
		var t4: Tower = b.field.get(cell4, null)
		_check(t4 != null and str(t4.def.get("id", "")) == "4-H", "placed tower is 4-H")
		if t4 != null:
			t4.flash()
			var fs: float = t4.get("_flash_mesh").scale.x if t4.get("_flash_mesh") != null else -1.0
			_check(is_equal_approx(fs, 2.08), "4-H muzzle flash scale is 2.08x (got %.2f)" % fs)
	# Unlock 5-E (4-H becomes superseded but stays on the field).
	_gs.skill_unlocked["5-E"] = true
	b._rebuild_build_list()
	var cell5: Vector2i = _central_free_slot(b)
	_check(cell5 != Vector2i(-1, -1), "a central free slot exists for 5-E")
	if cell5 != Vector2i(-1, -1):
		b._on_build_card_pressed("5-E")
		_check(not b.placing_def.is_empty(), "5-E card equips (buildable, proposal gone)")
		_check(b._place_tower_at(cell5), "5-E placed on slot %s" % str(cell5))
		var t5: Tower = b.field.get(cell5, null)
		_check(t5 != null and str(t5.def.get("id", "")) == "5-E", "placed tower is 5-E")
		if t5 != null:
			t5.flash()
			var fs5: float = t5.get("_flash_mesh").scale.x if t5.get("_flash_mesh") != null else -1.0
			_check(is_equal_approx(fs5, 2.6), "5-E muzzle flash scale is 2.6x (got %.2f)" % fs5)
	# Targeting: an enemy in range of each tower is found.
	for cell in [cell4, cell5]:
		if cell == Vector2i(-1, -1):
			continue
		var tw: Tower = b.field.get(cell, null)
		if tw == null:
			continue
		var e := Enemy.new()
		e.def = {"id": "test-slime"}
		e.alive = true
		e.distance = 100.0
		e.position = tw.global_position + Vector3(2.0 * Battle.TILE, 0, 0)
		b.add_child(e)
		b.enemies.append(e)
		var found: Enemy = b._find_target_at(tw.global_position, float(tw.def.get("range", 3.5)), ["spark"])
		_check(found == e, "%s targets an enemy at 2.0 tiles" % str(tw.def.get("id", "?")))
		e.queue_free()
		b.enemies.erase(e)
	# Prep render with both towers on the field, then a close-up on
	# the two models (camera target = midpoint, ortho 10).
	_check(_capture(OUT_DIR + "/battle_prep.png"), "battle prep render captured")
	var t4c: Tower = b.field.get(cell4, null)
	var t5c: Tower = b.field.get(cell5, null)
	if t4c != null and t5c != null:
		var mid: Vector3 = (t4c.global_position + t5c.global_position) * 0.5
		b.cam_target = mid
		b.ortho_size = 10.0
		b._update_camera()
		await get_tree().process_frame
		await get_tree().process_frame
		_check(_capture(OUT_DIR + "/battle_closeup.png"), "battle close-up render captured")
		# Restore the default framing before the flood.
		b.cam_target = Vector3.ZERO
		b.ortho_size = 28.88
		b._update_camera()
		await get_tree().process_frame
	# Start the flood; both towers must fire (kills > 0 within 600 frames).
	b.start_wave(0)
	_frames = 0
	_waiting_flood = true


var _frames: int = 0
var _waiting_flood: bool = false


func _central_free_slot(b: Battle) -> Vector2i:
	# Free slot closest to the map center (between the two ㄷ arms),
	# so the placed tower sits where the default camera looks.
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: float = 1e9
	var cx: float = float(b.cols) * 0.5
	var cy: float = float(b.rows) * 0.5
	for y in range(b.rows):
		for x in range(b.cols):
			var c: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(c) and not b.field.has(c):
				var d: float = absf(float(x) - cx) + absf(float(y) - cy)
				if d < best_d:
					best_d = d
					best = c
	return best


func _process(_delta: float) -> void:
	if not _waiting_flood or _battle == null:
		return
	_frames += 1
	if _frames == 150:
		_capture(OUT_DIR + "/battle_combat.png")
	if _frames >= 600:
		_waiting_flood = false
		_check(_battle.kills > 0, "flood: towers fired, kills=%d after 600 frames" % _battle.kills)
		# Two towers alone cannot hold a 500-mob flood: 'lost' is the
		# expected outcome here; either phase proves the flood ran.
		_check(_battle.phase == "fighting" or _battle.phase == "lost",
			"battle ran the flood (phase=%s)" % str(_battle.phase))
		_finish()


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("PROPOSAL_COMPLETION_OK")
		get_tree().quit(0)
	else:
		print("PROPOSAL_COMPLETION_FAIL: %d failures: %s" % [_failures.size(), ", ".join(_failures)])
		get_tree().quit(1)


func _restore() -> void:
	if _gs == null:
		return
	_gs.skill_unlocked = _snap.get("unlocked", {})
	_gs.skill_upgrades = _snap.get("upgrades", {})
	_gs.evolution_stones = int(_snap.get("stones", 0))
	_gs.gold = int(_snap.get("gold", 0))
	_gs.cleared_stages = _snap.get("cleared", [])
	_gs.checkpoint = _snap.get("checkpoint", {})
	_gs.selected_stage = str(_snap.get("selected", ""))
	if _snap_had_file:
		var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_snap_text)
			f.close()
	else:
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(SAVE_PATH)
	_gs.load_save()
