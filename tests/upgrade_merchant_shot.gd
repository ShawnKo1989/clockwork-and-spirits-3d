extends Node
## Real-render Dark Merchant shop screenshot with the Upgrade Merchant
## section (2026-11-26).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/upgrade_merchant_shot.tscn
## (see tools/upgrade_merchant_shot.sh.)
## Captures into ~/workspace/battle-verification/:
##   upgrade_merchant_shop.png   merchant shop with the 업그레이드
##                               section: mixed levels (T1 공격력 Lv2,
##                               T3 공속 Lv1, T6 공격력 Lv1), mixed
##                               affordability at mana 40 (some rows
##                               enabled, some greyed out).
## Prints UPGRADE_MERCHANT_SHOT_OK on success. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/battle-verification"

var _gs: Node = null
var _snap: Dictionary = {}


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("UPGRADE_MERCHANT_SHOT_FAIL: GameState autoload missing")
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
		"upgrades": _gs.tier_upgrades.duplicate(true),
	}
	_gs.cleared_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.beads = 5
	_gs.bead_updated_at = 0
	_gs.set("start_with_carryover", false)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		print("UPGRADE_MERCHANT_SHOT_FAIL: main scene failed to load")
		_restore()
		get_tree().quit(1)
		return
	var battle: Battle = packed.instantiate()
	add_child(battle)
	await get_tree().process_frame
	await get_tree().process_frame
	# Buy a mixed set so the rows show varied levels and prices.
	battle.mana = 5000
	battle.merchant_available = true
	battle._on_upgrade_buy(1, "attack")
	battle._on_upgrade_buy(1, "attack")
	battle._on_upgrade_buy(3, "speed")
	battle._on_upgrade_buy(6, "attack")
	print("[shop] levels attack=%s speed=%s" % [str(battle.tier_upgrades.get("attack", [])), str(battle.tier_upgrades.get("speed", []))])
	# Mana 40: T1 speed (30) still affordable, T1 attack next (43)
	# and everything else greyed out — mixed affordability in shot.
	battle.mana = 40
	battle._show_merchant_panel()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] merchant shop frame: %d" % draws)
	print("[shop] panel visible=%s rows=%d" % [str(battle._merchant_panel.visible), battle._upgrade_rows.size()])
	for row in battle._upgrade_rows:
		var label: Label = row.get("label") as Label
		var button: Button = row.get("button") as Button
		print("[row] %s | %s | disabled=%s" % [label.text, button.text, str(button.disabled)])
	var ok: bool = _capture(OUT_DIR + "/upgrade_merchant_shop.png")

	_restore()
	if ok and battle._merchant_panel.visible and battle._upgrade_rows.size() == 12:
		print("UPGRADE_MERCHANT_SHOT_OK")
		get_tree().quit(0)
	else:
		print("UPGRADE_MERCHANT_SHOT_FAIL: ok=%s" % str(ok))
		get_tree().quit(1)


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
	_gs.tier_upgrades = (_snap["upgrades"] as Dictionary).duplicate(true)
	_gs.start_with_carryover = false
	_gs.save_game()
