extends Node
## Bench auto-stacking + stage-clear celebration tests (2026-11-26).
## Run: ~/godot/godot --headless --path <project> res://tests/bench_stack_test.tscn
## Prints BENCH_STACK_TEST_OK on success, BENCH_STACK_TEST_FAIL otherwise.
## The GameState save file (user://save.json) is snapshotted on entry
## and restored on exit — the carryover/save checks write it for real.

var _failures: Array = []
var _step: int = 0
var _frames: int = 0
var _b: Battle = null
var _b2: Battle = null
var _gs: Node = null
var _save_existed: bool = false
var _save_text: String = ""
var _clear_bench_total: int = 0
var _clear_bench_1a: int = 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore_save()
	if _failures.is_empty():
		print("BENCH_STACK_TEST_OK")
		get_tree().quit(0)
	else:
		print("BENCH_STACK_TEST_FAIL: %s" % str(_failures))
		get_tree().quit(1)


func _snapshot_save() -> void:
	_save_existed = FileAccess.file_exists("user://save.json")
	if _save_existed:
		_save_text = FileAccess.get_file_as_string("user://save.json")


func _restore_save() -> void:
	if _gs != null:
		if _save_existed:
			var f: FileAccess = FileAccess.open("user://save.json", FileAccess.WRITE)
			if f != null:
				f.store_string(_save_text)
				f.close()
			_gs.load_save()
		else:
			DirAccess.remove_absolute("user://save.json")
			_gs.load_save()


func _reset_bench(b: Battle) -> void:
	b.bench.clear()
	b.bench_enhance.clear()
	b.bench_count.clear()
	b._cancel_placing()
	b._refresh_bench()


func _first_free_slot(b: Battle) -> Vector2i:
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				return cell
	return Vector2i(-1, -1)


## Bench card texts (2026-11-30, beads round — bench items are mini
## gallery cards now, no name button): "name [×N]" per stack, so the
## stack-badge assertions keep reading the same strings.
func _bench_card_texts(b: Battle) -> Array:
	var out: Array = []
	for item in b._bench_box.get_children():
		# _refresh_bench queue_frees the old items; they linger in the
		# tree until end of frame, so skip pending-deletion ones.
		if item.is_queued_for_deletion():
			continue
		if item is PanelContainer:
			var name_text: String = ""
			var badge_text: String = ""
			for lbl in item.find_children("*", "Label", true, false):
				var t: String = str((lbl as Label).text)
				if t.begins_with("×"):
					badge_text = t
				elif t.contains(" · "):
					continue
				else:
					name_text = t
			out.append((name_text + (" " + badge_text if badge_text != "" else "")).strip_edges())
	return out


func _ready() -> void:
	_snapshot_save()
	_gs = get_tree().root.get_node_or_null("GameState")
	_check(_gs != null, "GameState autoload present")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_b = packed.instantiate()
	add_child(_b)
	_step = 0


func _process(_delta: float) -> void:
	match _step:
		0:
			_frames += 1
			if _frames >= 2:
				_step_item2_basics()
				_step = 1
				_frames = 0
		1:
			_frames += 1
			if _frames >= 2:
				_step_item3_clear()
				_step = 2
				_frames = 0
		2:
			# Fresh battle with carryover + muted set BEFORE _ready runs.
			_gs.set("start_with_carryover", true)
			_gs.set("muted", true)
			var packed: PackedScene = load("res://scenes/main.tscn")
			_b2 = packed.instantiate()
			add_child(_b2)
			_step = 3
			_frames = 0
		3:
			_frames += 1
			if _frames >= 2:
				_step_carryover_and_save()
				_step_scroll_setup()
				_step = 4
				_frames = 0
		4:
			_frames += 1
			if _frames >= 3:
				_step_scroll_checks()
				_step = 5
				_frames = 0
		5:
			_frames += 1
			if _frames >= 2:
				_step_scroll_last()
				_step = 6
				_frames = 0
		6:
			_frames += 1
			if _frames >= 2:
				_step_scroll_first()
				_finish()


## --- Item 2: stacking basics, place-out, fusion, H-1 ---
func _step_item2_basics() -> void:
	var b: Battle = _b
	# Fanfare stream exists and respects mute (fresh SoundManager).
	var sm: SoundManager = SoundManager.new()
	add_child(sm)
	_check(sm.has_stream("clear_fanfare"), "SoundManager has clear_fanfare stream")
	sm.set_muted(true)
	sm.play("clear_fanfare")
	var played_muted: bool = false
	for p in sm._players:
		if p.stream != null:
			played_muted = true
	_check(not played_muted, "clear_fanfare plays nothing while muted")
	sm.set_muted(false)
	sm.play("clear_fanfare")
	var played: bool = false
	for p in sm._players:
		if p.stream == sm._streams.get("clear_fanfare", null):
			played = true
	_check(played, "clear_fanfare stream assigned to a player when unmuted")
	sm.queue_free()

	# Summon 10x the same tower -> ONE stack showing "x10".
	_reset_bench(b)
	for i in range(10):
		b._bench_add(b.data.tower("1-A"), 0)
	b._refresh_bench()
	_check(b.bench.size() == 1, "10x 1-A -> 1 stack (got %d)" % b.bench.size())
	_check(b._bench_count_at(0) == 10, "stack count 10 (got %d)" % b._bench_count_at(0))
	_check(b._bench_total_count() == 10, "bench total 10 (got %d)" % b._bench_total_count())
	var texts: Array = _bench_card_texts(b)
	_check(texts.size() == 1 and str(texts[0]).contains("×10"), "stack button shows ×10 (got %s)" % str(texts))

	# Mixed types -> separate stacks; N==1 shows no badge.
	_reset_bench(b)
	for i in range(3):
		b._bench_add(b.data.tower("1-A"), 0)
	for i in range(2):
		b._bench_add(b.data.tower("1-B"), 0)
	b._bench_add(b.data.tower("1-C"), 0)
	b._refresh_bench()
	_check(b.bench.size() == 3, "mixed types -> 3 stacks (got %d)" % b.bench.size())
	_check(b._bench_count_at(0) == 3 and b._bench_count_at(1) == 2 and b._bench_count_at(2) == 1,
		"stack counts 3/2/1 (got %d/%d/%d)" % [b._bench_count_at(0), b._bench_count_at(1), b._bench_count_at(2)])
	texts = _bench_card_texts(b)
	_check(str(texts[0]).contains("×3") and str(texts[1]).contains("×2") and not str(texts[2]).contains("×"),
		"badges ×3/×2, none on single (got %s)" % str(texts))

	# Same id at different enhancement levels -> separate stacks.
	b._bench_add(b.data.tower("1-A"), 3)
	b._bench_add(b.data.tower("1-A"), 3)
	b._refresh_bench()
	_check(b.bench.size() == 4, "1-A +0 and +3 are separate stacks (got %d)" % b.bench.size())
	_check(b._bench_find_stack("1-A", 0) == 0 and b._bench_find_stack("1-A", 3) == 3,
		"find_stack resolves +0->0 and +3->3 (got %d/%d)" % [b._bench_find_stack("1-A", 0), b._bench_find_stack("1-A", 3)])
	_check(b._bench_count_at(3) == 2, "+3 stack count 2 (got %d)" % b._bench_count_at(3))

	# Drag one out (place) -> "x9" style decrement; stack stays.
	_reset_bench(b)
	for i in range(10):
		b._bench_add(b.data.tower("1-A"), 0)
	b._refresh_bench()
	b._on_bench_pressed(0)
	_check(b._select_panel.visible and b._selected_bench_idx == 0, "bench click opens info panel for stack 0")
	b._on_bench_place_pressed()
	var cell: Vector2i = _first_free_slot(b)
	_check(cell != Vector2i(-1, -1), "free slot found for place-out")
	_check(b._place_tower_at(cell), "placed one tower out of the stack")
	_check(b.bench.size() == 1 and b._bench_count_at(0) == 9, "stack decremented to ×9 (got %d stacks, count %d)" % [b.bench.size(), b._bench_count_at(0)])
	_check(b.field.has(cell) and str(b.field[cell].def.get("id", "")) == "1-A", "placed tower is 1-A on the field")
	texts = _bench_card_texts(b)
	_check(str(texts[0]).contains("×9"), "button now shows ×9 (got %s)" % str(texts))

	# Fusion consuming a bench tower decrements the stack.
	_reset_bench(b)
	for i in range(3):
		b._bench_add(b.data.tower("1-A"), 0)
	b._refresh_bench()
	b._on_bench_pressed(0)
	b._on_bench_place_pressed()
	var acell: Vector2i = _first_free_slot(b)
	_check(b._place_tower_at(acell), "anchor 1-A placed for fusion")
	_check(b._bench_count_at(0) == 2, "bench 1-A now ×2 after placing anchor (got %d)" % b._bench_count_at(0))
	var anchor: Tower = b.field[acell]
	b._select_tower(anchor)
	var recipe_2a: Dictionary = {}
	for r in b.data.recipes_with_ingredient("1-A"):
		if str(r.get("resultId", "")) == "2-A":
			recipe_2a = r
			break
	_check(not recipe_2a.is_empty(), "2-A recipe found")
	b._fuse_selected(recipe_2a)
	_check(str(b.field[acell].def.get("id", "")) == "2-A", "anchor fused to 2-A (got %s)" % str(b.field[acell].def.get("id", "")))
	_check(b.bench.size() == 1 and b._bench_count_at(0) == 1, "fusion consumed one bench 1-A: ×2 -> ×1 (got %d stacks, count %d)" % [b.bench.size(), b._bench_count_at(0)])
	# Give the fused tower a reinforcement level so the carryover
	# test can prove levels survive the checkpoint round-trip.
	b.field[acell].enhance_level = 2

	# H-1 scrap picker: stacks listed once with counts; consuming
	# decrements the stack.
	_reset_bench(b)
	for i in range(3):
		b._bench_add(b.data.tower("1-A"), 0)
	b._bench_add(b.data.tower("1-B"), 0)
	b._bench_add(b.data.tower("H-1"), 0)
	b._refresh_bench()
	b._on_bench_pressed(2)
	b._on_bench_place_pressed()
	var hcell: Vector2i = _first_free_slot(b)
	_check(b._place_tower_at(hcell), "H-1 placed for scrap test")
	var tower_h1: Tower = b.field[hcell]
	b.phase = "fighting"
	b.wave_time = 0.0
	b._select_tower(tower_h1)
	b._on_active_pressed()
	_check(b._scrap_panel.visible, "H-1 opens bench picker with 2 stacks")
	var picker_texts: Array = []
	for ch in b._scrap_box.get_children():
		if ch is Button and not str(ch.text).contains("취소"):
			picker_texts.append(str(ch.text))
	_check(picker_texts.size() == 2, "picker lists 2 stacks, not duplicates (got %d: %s)" % [picker_texts.size(), str(picker_texts)])
	var has_x3: bool = false
	for t in picker_texts:
		if str(t).contains("×3"):
			has_x3 = true
	_check(has_x3, "picker shows ×3 on the 1-A stack (got %s)" % str(picker_texts))
	b._activate_selected_active(0)
	_check(b._bench_count_at(0) == 2, "H-1 consumed one 1-A: ×3 -> ×2 (got %d)" % b._bench_count_at(0))
	b._scrap_panel.visible = false
	b.phase = "prep"


## --- Item 3: stage clear shows the celebration + fanfare ---
func _step_item3_clear() -> void:
	var b: Battle = _b
	_clear_bench_total = b._bench_total_count()
	_clear_bench_1a = 0
	for i in range(b.bench.size()):
		if str(b.bench[i].get("id", "")) == "1-A":
			_clear_bench_1a += b._bench_count_at(i)
	# Sanity: the H-1 step left 1-A x2 + 1-B x1 on the bench.
	_check(_clear_bench_total == 3, "bench holds 3 towers at clear time (got %d)" % _clear_bench_total)
	b.wave_index = int(b.stage.get("totalWaves", 10))
	b.phase = "fighting"
	b._wave_cleared()
	_check(b.phase == "won", "stage clear sets phase won (got %s)" % b.phase)
	_check(b._overlay.visible, "clear overlay visible")
	_check(b._overlay_celebration.visible and b._overlay_celebration.text == "축하합니다!",
		"celebration shows 축하합니다! (got '%s', visible=%s)" % [b._overlay_celebration.text, str(b._overlay_celebration.visible)])
	_check(b._overlay_title.text == "스테이지 클리어!", "overlay title kept (got '%s')" % b._overlay_title.text)
	var fanfare_played: bool = false
	for p in b.sound._players:
		if p.stream == b.sound._streams.get("clear_fanfare", null):
			fanfare_played = true
	_check(fanfare_played, "clear_fanfare stream assigned by _wave_cleared (not stage_clear)")
	# Checkpoint: bench saved EXPANDED (id repeated per tower) with a
	# parallel enhance array, so restore re-stacks exactly.
	var cp: Dictionary = _gs.checkpoint
	var ids: Array = cp.get("benchTowerIds", [])
	var enh: Array = cp.get("benchTowerEnhance", [])
	_check(ids.size() == _clear_bench_total, "checkpoint bench ids expanded to %d (got %d: %s)" % [_clear_bench_total, ids.size(), str(ids)])
	var count_1a: int = 0
	for tid in ids:
		if str(tid) == "1-A":
			count_1a += 1
	_check(count_1a == _clear_bench_1a, "checkpoint repeats 1-A %d times (got %d)" % [_clear_bench_1a, count_1a])
	_check(enh.size() == ids.size(), "checkpoint benchTowerEnhance parallels ids (got %d vs %d)" % [enh.size(), ids.size()])
	var field_enh: Array = cp.get("fieldTowerEnhance", [])
	_check(field_enh.has(2), "checkpoint keeps the +2 field tower level (got %s)" % str(field_enh))
	# Stage 10 gets the grander message; failure hides the banner.
	b.stage["id"] = "stage-10"
	b._show_overlay(true, "스테이지 클리어!", "x")
	_check(b._overlay_celebration.text == "모든 스테이지 클리어!", "stage-10 celebration is grander (got '%s')" % b._overlay_celebration.text)
	b.stage["id"] = "stage-1"
	b._show_overlay(false, "스테이지 실패", "x")
	_check(not b._overlay_celebration.visible, "celebration hidden on failure overlay")
	b._show_overlay(true, "스테이지 클리어!", "x") # leave the win overlay up


## --- Item 2: carryover restore + save/load round-trip ---
func _step_carryover_and_save() -> void:
	var b2: Battle = _b2
	_check(b2.sound.muted, "battle SoundManager starts muted from GameState.muted")
	# b1's checkpoint: bench 1-A x2 + 1-B x1, field 1-A(+0) + 2-A(+2)
	# + H-1(+0). The field 1-A merges into the bench 1-A stack, so
	# restore gives 4 stacks / 6 towers: 1-A x3, 1-B x1, 2-A(+2) x1, H-1 x1.
	_check(b2.bench.size() == 4, "carryover bench restores 4 stacks (got %d)" % b2.bench.size())
	_check(b2._bench_total_count() == 6, "carryover bench total 6 towers (got %d)" % b2._bench_total_count())
	var idx_1a: int = b2._bench_find_stack("1-A", 0)
	_check(idx_1a >= 0 and b2._bench_count_at(idx_1a) == 3, "carryover 1-A stack ×3 (field 1-A merged in) (idx %d, count %d)" % [idx_1a, b2._bench_count_at(idx_1a) if idx_1a >= 0 else -1])
	var idx_2a: int = b2._bench_find_stack("2-A", 2)
	_check(idx_2a >= 0 and b2._bench_count_at(idx_2a) == 1, "carryover field 2-A returns as +2 stack (idx %d)" % idx_2a)
	var idx_h1: int = b2._bench_find_stack("H-1", 0)
	_check(idx_h1 >= 0, "carryover field H-1 returns to bench (idx %d)" % idx_h1)
	# The restored stacks render at load with no manual refresh
	# (bench_stack fix: _ready calls _refresh_bench()).
	var ui_items: int = 0
	for item in b2._bench_box.get_children():
		if item is PanelContainer and not item.is_queued_for_deletion():
			ui_items += 1
	_check(ui_items == 4, "carryover bench UI shows 4 stack items at load (got %d)" % ui_items)
	# Save + reload: the checkpoint round-trips the expanded format.
	# (The saved checkpoint is b1's: bench 1-A x2 + 1-B x1 = 3 ids;
	# b2 never cleared a stage, so no newer checkpoint exists.)
	_gs.save_game()
	_gs.load_save()
	var ids: Array = _gs.checkpoint.get("benchTowerIds", [])
	_check(ids.size() == 3, "save/load keeps expanded bench ids (got %d: %s)" % [ids.size(), str(ids)])
	var c1a: int = 0
	for tid in ids:
		if str(tid) == "1-A":
			c1a += 1
	_check(c1a == 2, "save/load keeps 1-A repeated twice (got %d)" % c1a)
	# Mute flag restored to unmuted for the rest of the run.
	_gs.set("muted", false)


## --- Item 2: 30+ towers stay reachable and clickable ---
func _step_scroll_setup() -> void:
	var b2: Battle = _b2
	_reset_bench(b2)
	var ids: Array = ["1-A", "1-B", "1-C", "1-D", "1-E", "1-F", "2-A", "2-B", "2-C", "2-D", "2-E", "2-F"]
	for tid in ids:
		for i in range(3):
			b2._bench_add(b2.data.tower(str(tid)), 0)
	b2._refresh_bench()
	_check(b2.bench.size() == 12, "36 towers in 12 stacks (got %d stacks)" % b2.bench.size())
	_check(b2._bench_total_count() == 36, "36 total bench towers (got %d)" % b2._bench_total_count())
	_check(b2._bench_scroll != null, "bench ScrollContainer exists")


var _scroll_buttons: Array = []


func _step_scroll_checks() -> void:
	var b2: Battle = _b2
	var scroll: ScrollContainer = b2._bench_scroll
	var bar: HScrollBar = scroll.get_h_scroll_bar()
	_check(bar.max_value > 0.0, "bench overflows -> horizontal scrollbar active (max %.0f)" % bar.max_value)
	# Every stack has a visible card (mini gallery card, 2026-11-30 —
	# the old name button is gone; the card itself is clickable).
	_scroll_buttons.clear()
	for item in b2._bench_box.get_children():
		if item.is_queued_for_deletion():
			continue
		if item is PanelContainer:
			_scroll_buttons.append(item)
	_check(_scroll_buttons.size() == 12, "12 stack cards present (got %d)" % _scroll_buttons.size())
	var all_clickable: bool = true
	for btn in _scroll_buttons:
		if not (btn as Control).visible:
			all_clickable = false
	_check(all_clickable, "every stack card visible")
	# Scroll to the end: the last stack must come into view.
	scroll.scroll_horizontal = int(bar.max_value)


func _step_scroll_last() -> void:
	var b2: Battle = _b2
	var last_btn: Control = _scroll_buttons[_scroll_buttons.size() - 1]
	_check(last_btn.get_global_rect().intersects(b2._bench_scroll.get_global_rect()),
		"last stack reachable after scrolling to max (btn %s vs scroll %s)" % [str(last_btn.get_global_rect()), str(b2._bench_scroll.get_global_rect())])
	b2._bench_scroll.scroll_horizontal = 0


func _step_scroll_first() -> void:
	var b2: Battle = _b2
	var first_btn: Control = _scroll_buttons[0]
	_check(first_btn.get_global_rect().intersects(b2._bench_scroll.get_global_rect()),
		"first stack reachable at scroll 0")
