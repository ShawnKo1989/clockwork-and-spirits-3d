extends Node
## Build-card count probe (2026-12-03, user — GDD Ch.63).
## "웨이브 시작전에 타워대기석에 타워카드 위에 숫자는 뭐야?
## 의미 없는 숫자같은데 없애버리고, 몇개체 지을수 있는지 X2
## 이런식으로 표시되어야되."
## Run under Xvfb + Mesa, NOT headless (headless has no GL to capture):
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     ~/godot/godot --path <project> --resolution 1280x720 \
##     res://tests/build_card_count_probe.tscn
## Verifies in a real Stage 1 battle (prep phase, build open):
##  * No hotkey number (1-0) label on any build card — the old
##    top-left digit is gone; every card label is either the tower
##    name or an "X<n>" count.
##  * Count shows REMAINING buildable units (max 개체수 minus
##    already-built units) as "X<n>": 1-A with 개체수 Lv2 (T1 max
##    3) starts at X3, 1-D with no upgrade (T1 max 1) at X1.
##  * Placing a 1-A drops its count X3 -> X2 -> X1 -> X0, one per
##    placed unit; 1-D stays X1.
##  * At X0 the card is dimmed (exhausted stylebox) and pressing
##    it / placing a 4th unit is refused.
##  * The 1-0 hotkeys still select cards (only the on-card number
##    was removed, not the key binding).
## Captures into ~/workspace/battle-verification/:
##   build_card_count_initial.png (X3 / X1, real render)
##   build_card_count_exhausted.png (1-A at X0, dimmed, real render)
## Prints BUILD_CARD_COUNT_OK / FAIL. The GameState save is
## snapshotted and restored on exit.

const OUT_DIR := "/home/hatch/workspace/battle-verification"

var _failures: Array = []
var _gs: Node = null
var _snap: Dictionary = {}
var _battle: Battle = null
var _step: int = 0
var _busy: bool = false


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore()
	if _failures.is_empty():
		print("BUILD_CARD_COUNT_OK")
		get_tree().quit(0)
	else:
		print("BUILD_CARD_COUNT_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _snapshot() -> void:
	_snap = {
		"unlocked": _gs.skill_unlocked.duplicate(true),
		"upgrades": _gs.skill_upgrades.duplicate(true),
		"stones": _gs.evolution_stones,
		"gold": _gs.gold,
		"cleared": _gs.cleared_stages.duplicate(),
		"evo_stages": _gs.evo_stone_stages.duplicate(),
		"checkpoint": _gs.checkpoint.duplicate(true),
		"selected": _gs.selected_stage,
		"save_text": FileAccess.get_file_as_string(GameState.SAVE_PATH) if FileAccess.file_exists(GameState.SAVE_PATH) else "",
	}


func _restore() -> void:
	if _snap.is_empty() or _gs == null:
		return
	Engine.time_scale = 1.0
	_gs.skill_unlocked = (_snap["unlocked"] as Dictionary).duplicate(true)
	_gs.skill_upgrades = (_snap["upgrades"] as Dictionary).duplicate(true)
	_gs.evolution_stones = int(_snap["stones"])
	_gs.gold = int(_snap["gold"])
	_gs.cleared_stages = (_snap["cleared"] as Array).duplicate()
	_gs.evo_stone_stages = (_snap["evo_stages"] as Array).duplicate()
	_gs.checkpoint = (_snap["checkpoint"] as Dictionary).duplicate(true)
	_gs.selected_stage = str(_snap["selected"])
	_gs.open_upgrade_on_lobby = false
	_gs.save_game()
	if str(_snap["save_text"]).is_empty():
		DirAccess.remove_absolute(GameState.SAVE_PATH)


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
	var err: int = img.save_png(path)
	print("[capture] saved %s err=%d" % [path, err])
	return err == OK


func _card_labels(card: Control) -> Array:
	var out: Array = []
	var stack: Array = [card]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label:
			out.append((n as Label).text)
		for c in n.get_children():
			stack.append(c)
	return out


func _count_text(card: Control) -> String:
	for t in _card_labels(card):
		if str(t).begins_with("X"):
			return str(t)
	return ""


func _card_by_id(b: Battle, tower_id: String) -> Control:
	for i in range(b._build_list.size()):
		if str((b._build_list[i] as Dictionary).get("tower_id", "")) == tower_id:
			return b._build_card_nodes[i] as Control
	return null


func _check_cards(b: Battle, expect: Dictionary) -> void:
	# No bare-digit label anywhere on any card (old hotkey hint),
	# and every card's count label is exactly the expected "X<n>".
	for i in range(b._build_list.size()):
		var tid: String = str((b._build_list[i] as Dictionary).get("tower_id", ""))
		var card: Control = b._build_card_nodes[i]
		var labels: Array = _card_labels(card)
		var bare_digit := false
		for t in labels:
			var s := str(t)
			if s.length() == 1 and s >= "0" and s <= "9":
				bare_digit = true
		_check(not bare_digit, "card %s: no bare-digit hotkey label (labels %s)" % [tid, str(labels)])
		var cnt: String = _count_text(card)
		_check(cnt == str(expect.get(tid, "?")),
			"card %s: count %s == expected %s" % [tid, cnt, str(expect.get(tid, "?"))])


func _first_free_slot(b: Battle) -> Vector2i:
	for y in range(b.rows):
		for x in range(b.cols):
			var cell := Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				return cell
	return Vector2i(-1, -1)


func _ready() -> void:
	_gs = get_tree().root.get_node_or_null("GameState")
	if _gs == null:
		print("BUILD_CARD_COUNT_FAIL: GameState autoload missing")
		get_tree().quit(1)
		return
	_snapshot()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	# 1-A (T1) with 개체수 Lv2 -> max 3 units; 1-D (T1) unupgraded -> max 1.
	_gs.skill_unlocked = {"1-A": true, "1-D": true}
	_gs.skill_upgrades = {"1-A": {"capacity": 2}}
	_gs.evolution_stones = 3
	_gs.gold = 0
	_gs.cleared_stages = []
	_gs.evo_stone_stages = []
	_gs.checkpoint = {}
	_gs.selected_stage = "stage-1"
	_gs.open_upgrade_on_lobby = false
	_gs.save_game()
	_check(_gs.tower_max_units("1-A") == 3, "setup: 1-A max units 3 at 개체수 Lv2 (got %d)" % _gs.tower_max_units("1-A"))
	_check(_gs.tower_max_units("1-D") == 1, "setup: 1-D max units 1 unupgraded (got %d)" % _gs.tower_max_units("1-D"))
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_battle = packed.instantiate()
	add_child(_battle)
	_step = 0


func _process(_delta: float) -> void:
	if _busy:
		return
	_busy = true
	match _step:
		0:
			_step = 1
			_busy = false
		1:
			var b: Battle = _battle
			_check(b.phase == "prep", "battle: prep phase (build open)")
			_check(b._build_list.size() == 2, "battle: 2 build cards (got %d)" % b._build_list.size())
			_check(b._build_remaining("1-A") == 3, "remaining: 1-A X3 before any build")
			_check(b._build_remaining("1-D") == 1, "remaining: 1-D X1 before any build")
			_check_cards(b, {"1-A": "X3", "1-D": "X1"})
			# Hotkey still works: key 1 arms the first card (1-A).
			b._hotkey_place(0)
			_check(b._build_selected_id == "1-A" and not b.placing_def.is_empty(),
				"hotkey: key 1 still arms 1-A after hint removal")
			b._cancel_placing()
			_step = 2
			_busy = false
		2:
			# Let the initial cards render, then capture them.
			_step = 3
			_busy = false
		3:
			_check(_capture(OUT_DIR + "/build_card_count_initial.png"), "render captured (initial X3/X1)")
			# Place 1-A three times; the count must fall X3 -> X2 -> X1 -> X0.
			var b: Battle = _battle
			for n in range(3):
				var cell: Vector2i = _first_free_slot(b)
				_check(cell != Vector2i(-1, -1), "place %d: free slot found" % (n + 1))
				if cell == Vector2i(-1, -1):
					break
				b.placing_def = b.data.tower("1-A")
				b._build_placing = true
				b._build_selected_id = "1-A"
				_check(b._place_tower_at(cell), "place %d: 1-A placed at %s" % [n + 1, str(cell)])
				var want := "X%d" % (2 - n)
				_check(b._build_remaining("1-A") == 2 - n,
					"remaining: 1-A %s after place %d" % [want, n + 1])
				_check(_count_text(_card_by_id(b, "1-A")) == want,
					"card: 1-A shows %s after place %d" % [want, n + 1])
				_check(_count_text(_card_by_id(b, "1-D")) == "X1",
					"card: 1-D still X1 after place %d" % (n + 1))
			_check(b._build_remaining("1-A") == 0, "remaining: 1-A X0 at capacity")
			_check(_count_text(_card_by_id(b, "1-A")) == "X0", "card: 1-A shows X0 at capacity")
			# At X0 the card is dimmed (exhausted stylebox, dark bg).
			var card: Control = _card_by_id(b, "1-A")
			var sb: StyleBox = card.get_theme_stylebox("panel") as StyleBox
			var dimmed := sb is StyleBoxFlat and (sb as StyleBoxFlat).bg_color == Color(0.07, 0.07, 0.08)
			_check(dimmed, "card: 1-A dimmed at X0 (exhausted stylebox)")
			# Pressing the X0 card arms nothing, and a 4th placement is refused.
			b._on_build_card_pressed("1-A")
			_check(b.placing_def.is_empty() and b._build_selected_id != "1-A",
				"refusal: pressing X0 1-A card arms nothing")
			var cell4: Vector2i = _first_free_slot(b)
			b.placing_def = b.data.tower("1-A")
			b._build_placing = true
			b._build_selected_id = "1-A"
			_check(not b._place_tower_at(cell4), "refusal: 4th 1-A placement rejected at X0")
			b._cancel_placing()
			_step = 4
			_busy = false
		4:
			# Let the exhausted card render, then capture it.
			_step = 5
			_busy = false
		5:
			_check(_capture(OUT_DIR + "/build_card_count_exhausted.png"), "render captured (1-A X0 dimmed)")
			_finish()
			_busy = false
