extends Node
## Landing page end-to-end flow driver (2026-12-03). A direct child
## of the window root (spawned by tests/landing_probe.gd), so it
## survives the scene changes the flows perform. Runs headless.
## Verifies, in order:
##  1. no save -> landing: 이어하기 disabled, no-save hint, popup
##     + settings hidden; settings opens and closes.
##  2. 업그레이드 -> lobby with the fullscreen skill tree open and
##     the close button retitled "랜딩으로 돌아가기"; closing the
##     tree returns to the landing page (flag cleared).
##  3. save with progress -> landing: 이어하기 enabled; 처음하기
##     opens the reset popup with the EXACT user wording and the
##     "처음부터" / "닫기" buttons, without leaving the landing.
##  4. 닫기 -> popup closes, save untouched, user can re-pick.
##  5. 처음부터 -> save fully reset (gold 0, stones 2, no clears,
##     no unlocks) and the lobby opens.
##  6. no save again -> 처음하기 writes a fresh default save and
##     opens the lobby.
## Prints LANDING_PROBE_OK / LANDING_PROBE_FAIL. The real save file
## is snapshotted (raw bytes) and restored on exit.

const SAVE_PATH := "user://save.json"
const RESET_TEXT := "이전파일이 모두 초기화 됩니다 계속 진행하시겠습니까?"

var _failures: Array = []
var _gs: Node = null
var _save_existed: bool = false
var _save_backup: String = ""


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _go_landing() -> void:
	get_tree().change_scene_to_file("res://scenes/landing.tscn")
	await _frames(3)


func _landing() -> Node:
	var cur: Node = get_tree().current_scene
	_check(cur != null and cur.name == "Landing", "current scene is Landing (got %s)" % (str(cur.name) if cur != null else "null"))
	return cur


func _lobby() -> Node:
	var cur: Node = get_tree().current_scene
	_check(cur != null and cur.name == "Lobby", "current scene is Lobby (got %s)" % (str(cur.name) if cur != null else "null"))
	return cur


func _delete_save_file() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("LANDING_PROBE_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_save_existed = FileAccess.file_exists(SAVE_PATH)
	if _save_existed:
		_save_backup = FileAccess.get_file_as_string(SAVE_PATH)
	# --- start clean: no save file, defaults in memory.
	_delete_save_file()
	_gs.load_save()
	await _run()
	_restore()
	if _failures.is_empty():
		print("LANDING_PROBE_OK")
		get_tree().quit(0)
	else:
		print("LANDING_PROBE_FAIL: %d failures: %s" % [_failures.size(), str(_failures)])
		get_tree().quit(1)


func _run() -> void:
	# --- 1. No save -> landing.
	await _go_landing()
	var landing: Node = _landing()
	if landing == null:
		return
	_check((landing.get("_continue_button") as Button).disabled, "continue button disabled (no save)")
	_check(str((landing.get("_save_hint_label") as Label).text) == "저장 파일이 없습니다 — 처음하기부터 시작하세요", "no-save hint text")
	_check(not (landing.get("_popup") as Control).visible, "reset popup hidden at start")
	_check(not (landing.get("_settings_panel") as Control).visible, "settings panel hidden at start")
	_check(str((landing.get("_new_button") as Button).text) == "처음하기", "new button text")
	_check(str((landing.get("_upgrade_button") as Button).text) == "업그레이드", "upgrade button text")
	_check(str((landing.get("_settings_button") as Button).text) == "설정", "settings button text")
	# Settings opens (and closes again).
	landing.call("_on_settings_pressed")
	await _frames(2)
	_check((landing.get("_settings_panel") as Control).visible, "settings panel opens from landing")
	(landing.get("_settings_panel") as Control).call("hide_panel")
	await _frames(1)
	_check(not (landing.get("_settings_panel") as Control).visible, "settings panel closes")

	# --- 2. 업그레이드 -> lobby skill tree, close -> landing.
	landing.call("_on_upgrade_pressed")
	await _frames(3)
	var lobby: Node = _lobby()
	if lobby == null:
		return
	_check((lobby.get("_skill_overlay") as Control).visible, "skill tree auto-opens from landing upgrade")
	_check(str((lobby.get("_skill_close_button") as Button).text) == "랜딩으로 돌아가기", "skill close button retitled to landing")
	_check(bool(_gs.return_to_landing_after_upgrade), "return-to-landing flag set")
	lobby.call("_close_skill_tree")
	await _frames(3)
	landing = _landing()
	if landing == null:
		return
	_check(not bool(_gs.return_to_landing_after_upgrade), "return-to-landing flag cleared after close")

	# --- 3. Save with progress -> landing: continue enabled, popup flow.
	_gs.gold = 500
	_gs.cleared_stages = ["stage-1"]
	_gs.skill_unlocked = {"1-A": true}
	_gs.evolution_stones = 1
	_gs.save_game()
	_check(FileAccess.file_exists(SAVE_PATH), "save file written for with-save case")
	await _go_landing()
	landing = _landing()
	if landing == null:
		return
	_check(not (landing.get("_continue_button") as Button).disabled, "continue enabled with save")
	_check(str((landing.get("_save_hint_label") as Label).text) == "저장된 기록이 있습니다", "has-save hint text")
	landing.call("_on_new_pressed")
	await _frames(2)
	_check((landing.get("_popup") as Control).visible, "reset popup opens on new-game with save")
	_check(str((landing.get("_popup_message") as Label).text) == RESET_TEXT, "popup message is the exact user wording")
	_check(str((landing.get("_popup_new_button") as Button).text) == "처음부터", "popup restart button text")
	_check(str((landing.get("_popup_close_button") as Button).text) == "닫기", "popup close button text")
	_check(get_tree().current_scene != null and get_tree().current_scene.name == "Landing", "still on landing while popup open")

	# --- 4. 닫기 -> popup closes, save untouched, re-pick possible.
	landing.call("_on_popup_close_pressed")
	await _frames(1)
	_check(not (landing.get("_popup") as Control).visible, "popup closes on 닫기")
	_check(int(_gs.gold) == 500 and _gs.cleared_stages == ["stage-1"], "save untouched after 닫기 (gold 500, stage-1 cleared)")
	landing.call("_on_new_pressed")
	await _frames(2)
	_check((landing.get("_popup") as Control).visible, "popup re-opens on second 처음하기 (re-pick works)")

	# --- 5. 처음부터 -> save reset + lobby opens.
	landing.call("_on_popup_new_pressed")
	await _frames(3)
	lobby = _lobby()
	if lobby == null:
		return
	_check(int(_gs.gold) == 0, "gold reset to 0 after 처음부터")
	_check(int(_gs.evolution_stones) == 3, "evolution stones reset to 3 starting stones")
	_check((_gs.cleared_stages as Array).is_empty(), "cleared stages reset after 처음부터")
	_check((_gs.skill_unlocked as Dictionary).is_empty(), "skill unlocks reset after 처음부터")
	_check(FileAccess.file_exists(SAVE_PATH), "fresh save file exists after 처음부터")

	# --- 6. No save again -> 처음하기 writes fresh save + lobby.
	_delete_save_file()
	_gs.load_save()
	await _go_landing()
	landing = _landing()
	if landing == null:
		return
	_check((landing.get("_continue_button") as Button).disabled, "continue disabled again with no save")
	landing.call("_on_new_pressed")
	await _frames(3)
	lobby = _lobby()
	if lobby == null:
		return
	_check(FileAccess.file_exists(SAVE_PATH), "fresh default save written by 처음하기 with no save")
	_check(int(_gs.gold) == 0 and int(_gs.evolution_stones) == 3, "fresh save holds defaults (gold 0, stones 3)")


func _restore() -> void:
	if _save_existed:
		var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_save_backup)
			f.close()
	else:
		_delete_save_file()
	if _gs != null:
		_gs.load_save()
