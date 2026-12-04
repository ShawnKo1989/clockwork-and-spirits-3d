extends Node
## Real-render landing screenshots (2026-12-03).
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/landing_shot.tscn
## (see tools/landing_shot.sh — same pattern as tools/lobby_shot.sh.)
## Captures frames into ~/workspace/landing-verification/:
##   landing_no_save.png      fresh — 이어하기 dimmed, no-save hint
##   landing_with_save.png    save exists — 이어하기 enabled
##   landing_reset_popup.png  처음하기 with a save — the reset popup
##     with the exact user wording + 처음부터 / 닫기
##   landing_settings.png     settings panel open from the landing
##   landing_upgrade.png      lobby fullscreen skill tree opened
##     from the landing page (close button "랜딩으로 돌아가기")
## Prints LANDING_SHOT_OK on success. The GameState save is
## snapshotted (raw file) and restored on exit.

const OUT_DIR := "/home/hatch/workspace/landing-verification"
const SAVE_PATH := "user://save.json"

var _gs: Node = null
var _save_existed: bool = false
var _save_backup: String = ""


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("LANDING_SHOT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_save_existed = FileAccess.file_exists(SAVE_PATH)
	if _save_existed:
		_save_backup = FileAccess.get_file_as_string(SAVE_PATH)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	await _run()
	_restore()
	get_tree().quit(0)


func _run() -> void:
	# --- (a) No save: fresh landing, 이어하기 dimmed.
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	_gs.load_save()
	var landing: Control = _instantiate_landing()
	if landing == null:
		return
	await _frames(3)
	_print_draws("landing no-save")
	var ok1: bool = _capture(OUT_DIR + "/landing_no_save.png")
	landing.queue_free()
	await _frames(2)

	# --- (a2) With save: 이어하기 enabled.
	_gs.gold = 500
	_gs.cleared_stages = ["stage-1"]
	_gs.skill_unlocked = {"1-A": true}
	_gs.evolution_stones = 1
	_gs.save_game()
	landing = _instantiate_landing()
	if landing == null:
		return
	await _frames(3)
	_print_draws("landing with-save")
	var ok2: bool = _capture(OUT_DIR + "/landing_with_save.png")

	# --- (b) 처음하기 with a save: the reset popup.
	landing.call("_on_new_pressed")
	await _frames(2)
	var popup_visible: bool = (landing.get("_popup") as Control).visible
	print("[shot] reset popup visible: %s" % str(popup_visible))
	var ok3: bool = _capture(OUT_DIR + "/landing_reset_popup.png") and popup_visible
	landing.call("_on_popup_close_pressed")
	await _frames(1)

	# --- (c) Settings panel open from the landing.
	landing.call("_on_settings_pressed")
	await _frames(3)
	var settings_visible: bool = (landing.get("_settings_panel") as Control).visible
	print("[shot] settings visible: %s" % str(settings_visible))
	var ok4: bool = _capture(OUT_DIR + "/landing_settings.png") and settings_visible
	(landing.get("_settings_panel") as Control).call("hide_panel")
	landing.queue_free()
	await _frames(2)

	# --- (d) Upgrade from the landing: lobby fullscreen skill tree.
	_gs.open_upgrade_on_lobby = true
	_gs.return_to_landing_after_upgrade = true
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	if packed == null:
		print("LANDING_SHOT_FAIL: lobby scene failed to load")
		_finish(false, false, false, false, false)
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await _frames(3)
	await get_tree().create_timer(0.4).timeout
	await _frames(2)
	var skill_open: bool = (lobby.get("_skill_overlay") as Control).visible
	var close_text: String = str((lobby.get("_skill_close_button") as Button).text)
	print("[shot] skill open: %s close text: %s" % [str(skill_open), close_text])
	_print_draws("lobby skill tree from landing")
	var ok5: bool = _capture(OUT_DIR + "/landing_upgrade.png") and skill_open and close_text == "랜딩으로 돌아가기"

	_finish(ok1, ok2, ok3, ok4, ok5)


func _finish(ok1: bool, ok2: bool, ok3: bool, ok4: bool, ok5: bool) -> void:
	_restore()
	if ok1 and ok2 and ok3 and ok4 and ok5:
		print("LANDING_SHOT_OK")
	else:
		print("LANDING_SHOT_FAIL: no_save=%s with_save=%s popup=%s settings=%s upgrade=%s" % [str(ok1), str(ok2), str(ok3), str(ok4), str(ok5)])
		get_tree().quit(1)


func _instantiate_landing() -> Control:
	var packed: PackedScene = load("res://scenes/landing.tscn")
	if packed == null:
		print("LANDING_SHOT_FAIL: landing scene failed to load")
		return null
	var landing: Control = packed.instantiate()
	add_child(landing)
	return landing


func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _print_draws(label: String) -> void:
	var draws: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	print("[drawcalls] %s real-render draw calls in frame: %d" % [label, draws])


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
	if _save_existed:
		var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_save_backup)
			f.close()
	else:
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(SAVE_PATH)
	if _gs != null:
		_gs.open_upgrade_on_lobby = false
		_gs.return_to_landing_after_upgrade = false
		_gs.load_save()
