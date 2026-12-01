extends Node
## Settings panel (lobby + battle) + normal-mob HP-bar toggle +
## bench selling tests (2026-11-26, ch. 33).
## Run: ~/godot/godot --headless --path <project> res://tests/settings_bench_sell_test.tscn
## Prints SETTINGS_BENCH_SELL_TEST_OK on success, ..._FAIL otherwise.
## The GameState save file (user://save.json) is snapshotted on entry
## and restored on exit — the migration checks write it for real.

var _failures: Array = []
var _step: int = 0
var _frames: int = 0
var _b: Battle = null
var _lobby: Control = null
var _gs: Node = null
var _save_existed: bool = false
var _save_text: String = ""


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _finish() -> void:
	_restore_save()
	if _failures.is_empty():
		print("SETTINGS_BENCH_SELL_TEST_OK")
		get_tree().quit(0)
	else:
		print("SETTINGS_BENCH_SELL_TEST_FAIL: %s" % str(_failures))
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


func _write_save_text(text: String) -> void:
	var f: FileAccess = FileAccess.open("user://save.json", FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _first_free_slot(b: Battle) -> Vector2i:
	for y in range(b.rows):
		for x in range(b.cols):
			var cell: Vector2i = Vector2i(x, y)
			if b.is_slot_cell(cell) and not b.field.has(cell):
				return cell
	return Vector2i(-1, -1)


func _spawn(b: Battle, enemy_id: String) -> Enemy:
	# _spawn_enemy appends to b.enemies; return the new one.
	var before: int = b.enemies.size()
	b._spawn_enemy(enemy_id, 0)
	if b.enemies.size() > before:
		return b.enemies[b.enemies.size() - 1]
	return null


func _reset_bench(b: Battle) -> void:
	b.bench.clear()
	b.bench_enhance.clear()
	b.bench_count.clear()
	b._cancel_placing()
	b._deselect()
	b._refresh_bench()


func _find_panel_container(n: Node) -> PanelContainer:
	# The redesigned panel (2026-11-27) has a fixed-size wrap Control
	# between the CenterContainer and the PanelContainer (the frame
	# TextureRect straddles the wrap's edges), so search recursively.
	for ch in n.get_children():
		if ch is PanelContainer:
			return ch
		var found: PanelContainer = _find_panel_container(ch)
		if found != null:
			return found
	return null


func _check_icon_button(btn: Control, label: String) -> void:
	# The 2026-11-27 gear emblem: a Control root (whole-icon click
	# target) with the gear TextureRect + a transparent Button whose
	# tooltip is "설정" — the old text button is gone.
	_check(btn != null, label + ": gear button exists")
	if btn == null:
		return
	var tex_ok: bool = false
	var tip_ok: bool = false
	for ch in btn.get_children():
		if ch is TextureRect and (ch as TextureRect).texture != null:
			tex_ok = true
		if ch is Button and str((ch as Button).tooltip_text) == "설정":
			tip_ok = true
	_check(tex_ok, label + ": gear emblem texture loads")
	_check(tip_ok, label + ": gear button tooltip is 설정")


func _check_panel_centered(sp: Control, label: String) -> void:
	# Regression (ch. 33 fix): set_anchors_preset alone, called in
	# the panel's _ready, kept the 0x0 rect as negative offsets, so
	# the panel rendered top-left with no dim. It must cover the
	# viewport and its inner panel must be centered in it.
	var vp: Vector2 = get_viewport().get_visible_rect().size
	_check(sp.size == vp, label + ": panel covers the viewport (got %s, want %s)" % [str(sp.size), str(vp)])
	var inner: PanelContainer = null
	for ch in sp.get_children():
		if ch is CenterContainer:
			inner = _find_panel_container(ch)
	_check(inner != null, label + ": inner panel exists")
	if inner != null:
		var c: Vector2 = inner.get_global_rect().get_center()
		_check(c.distance_to(vp * 0.5) < 2.0, label + ": inner panel centered (center %s, viewport center %s)" % [str(c), str(vp * 0.5)])


func _ready() -> void:
	_snapshot_save()
	_gs = get_tree().root.get_node_or_null("GameState")
	_check(_gs != null, "GameState autoload present")
	_step_migration()
	_step = 0


func _process(_delta: float) -> void:
	match _step:
		0:
			_frames += 1
			if _frames >= 2:
				_step_battle_settings()
				_step = 1
				_frames = 0
		1:
			_frames += 1
			if _frames >= 2:
				_step_hp_bars()
				_step = 2
				_frames = 0
		2:
			_frames += 1
			if _frames >= 2:
				_step_bench_sell()
				_step = 3
				_frames = 0
		3:
			_frames += 1
			if _frames >= 2:
				_step_lobby_settings()
				_step = 4
				_frames = 0
		4:
			_frames += 1
			if _frames >= 2:
				# Lobby centering, deferred a step so the
				# CenterContainer has sorted (same-frame reads see
				# pre-sort rects — and a panel shown+hidden within
				# one frame never sorts at all).
				_check_panel_centered(_lobby._settings_panel, "lobby settings panel")
				_lobby._settings_panel.hide_panel()
				_finish()


## --- Migration + new-format round-trip (GameState only) ---
func _step_migration() -> void:
	# Old save, muted=true -> BOTH flags off (stays silent).
	# NOTE (2026-11-30, Steam): the "beads" field is left in the
	# fake old save on purpose — old saves still carry it and
	# load_save() must ignore it.
	_write_save_text(JSON.stringify({"save_version": 1, "beads": 5, "muted": true}))
	_gs.load_save()
	_check(not bool(_gs.bgm_on) and not bool(_gs.sfx_on),
		"old muted=true migrates to bgm_on=false, sfx_on=false (got bgm=%s sfx=%s)" % [str(_gs.get("bgm_on")), str(_gs.get("sfx_on"))])
	_check(bool(_gs.muted), "legacy muted getter is true when both flags off")
	# Old save, muted=false -> both on.
	_write_save_text(JSON.stringify({"save_version": 1, "beads": 5, "muted": false}))
	_gs.load_save()
	_check(bool(_gs.bgm_on) and bool(_gs.sfx_on),
		"old muted=false migrates to bgm_on=true, sfx_on=true")
	_check(not bool(_gs.muted), "legacy muted getter is false when flags on")
	# New format: mixed flags survive a save/load round-trip, and the
	# legacy `muted` key written alongside stays consistent (false
	# unless BOTH are off).
	_gs.set("bgm_on", false)
	_gs.set("sfx_on", true)
	_gs.set("show_enemy_hp_bars", false)
	_gs.call("save_game")
	_gs.set("bgm_on", true)
	_gs.set("show_enemy_hp_bars", true)
	_gs.load_save()
	_check(not bool(_gs.bgm_on) and bool(_gs.sfx_on) and not bool(_gs.show_enemy_hp_bars),
		"new-format save/load keeps bgm off / sfx on / hp bars off")
	_check(not bool(_gs.muted), "legacy muted stays false when only BGM is off")
	# The `muted` setter (old code paths / old tests) still drives
	# both flags: set true -> both off, set false -> both on.
	_gs.set("muted", true)
	_check(not bool(_gs.bgm_on) and not bool(_gs.sfx_on),
		"setting legacy muted=true turns both flags off")
	_gs.set("muted", false)
	_check(bool(_gs.bgm_on) and bool(_gs.sfx_on),
		"setting legacy muted=false turns both flags on")
	# Leave the flags ON for the battle steps below.
	_gs.set("bgm_on", true)
	_gs.set("sfx_on", true)
	_gs.set("show_enemy_hp_bars", true)
	_gs.call("save_game")


## --- Battle: settings panel opens, SFX + BGM toggles apply ---
func _step_battle_settings() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main scene loads")
	_b = packed.instantiate()
	add_child(_b)
	# The battle must start unmuted from the migrated flags.
	_check(not _b.sound.muted, "battle SoundManager starts unmuted from sfx_on=true")
	# HUD rework 2026-11-30: settings is a real Button — gear icon +
	# a REAL "설정" text label (the old icon-only emblem is gone, and
	# so is the HUD mute button; mute lives in the panel only).
	_check(_b._settings_button != null and _b._settings_button is Button, "battle HUD settings button exists (Button)")
	_check(str(_b._settings_button.text) == "설정", "battle settings button has a real 설정 text label (got '%s')" % str(_b._settings_button.text))
	_check(_b._settings_button.icon != null, "battle settings button shows the gear icon")
	_check(_b._settings_panel != null and not _b._settings_panel.visible,
		"battle settings panel exists and starts hidden")
	_b._on_settings_pressed()
	_check(_b._settings_panel.visible, "settings panel opens from the battle HUD button")
	# Size check is synchronous-safe; the CENTERING check must wait
	# a frame for the CenterContainer to sort — it runs at the start
	# of the next step (see _step_hp_bars).
	_check(_b._settings_panel.size == get_viewport().get_visible_rect().size,
		"battle settings panel covers the viewport (got %s)" % str(_b._settings_panel.size))
	_check(str(_b._settings_panel._bgm_btn.text) == "켜짐" and str(_b._settings_panel._sfx_btn.text) == "켜짐" and str(_b._settings_panel._hp_btn.text) == "켜짐",
		"all three toggles read 켜짐 from the flags (got %s/%s/%s)" % [str(_b._settings_panel._bgm_btn.text), str(_b._settings_panel._sfx_btn.text), str(_b._settings_panel._hp_btn.text)])
	# SFX off: immediate silence + persisted. (HUD rework 2026-11-30:
	# the HUD mute button is gone — mute lives in the panel only, so
	# there is no second button to follow the panel anymore.)
	_b._settings_panel._on_sfx_pressed()
	_check(_b.sound.muted, "SFX toggle off mutes the battle SoundManager at once")
	_check(not bool(_gs.sfx_on), "SFX toggle off persists sfx_on=false")
	_gs.load_save()
	_check(not bool(_gs.sfx_on), "sfx_on=false survives a save/load re-read")
	# SFX back on: sound returns at once.
	_b._settings_panel._on_sfx_pressed()
	_check(not _b.sound.muted and bool(_gs.sfx_on), "SFX toggle on unmutes at once and persists")
	# BGM toggle in battle: persists (no BGM player here — the flag
	# applies when back in the lobby) and does not crash.
	_b._settings_panel._on_bgm_pressed()
	_check(not bool(_gs.bgm_on), "BGM toggle off in battle persists bgm_on=false")
	_b._settings_panel._on_bgm_pressed()
	_check(bool(_gs.bgm_on), "BGM toggle on in battle persists bgm_on=true")
	# Leave the panel OPEN across the step boundary: the centering
	# check (next step) needs it visible for frames so the
	# CenterContainer sorts. It is closed there, after the check.


## --- HP-bar toggle: normal mobs only, boss bar untouched ---
func _step_hp_bars() -> void:
	var b: Battle = _b
	# Centering check for the battle panel, deferred one step so the
	# CenterContainer has sorted (same-frame reads see pre-sort rects
	# — and a panel shown+hidden within one frame never sorts at all).
	_check_panel_centered(b._settings_panel, "battle settings panel")
	b._settings_panel.hide_panel()
	_check(not b._settings_panel.visible, "settings panel closes")
	# Default ON: a normal spawn shows its bar.
	_check(bool(_gs.show_enemy_hp_bars), "HP-bar flag is ON going into the check")
	var mob: Enemy = _spawn(b, "e-s1-basic")
	_check(mob != null and mob._hp_fg != null and mob._hp_fg.visible,
		"normal mob spawns with its HP bar visible (toggle ON)")
	# The bar must be visibly sized, not just visible-flagged (ch. 33
	# fix: the old 4x4 texture at pixel_size 0.01 made the "1.35
	# wide" bar 0.054 world units — ~2 screen pixels, invisible in
	# every render). World width = tex pixels x pixel_size x scale.x.
	var bar_w: float = float(mob._hp_fg.texture.get_width()) * mob._hp_fg.pixel_size * mob._hp_fg.scale.x
	_check(bar_w >= 1.0, "normal mob HP bar is actually 1.35 world units wide (got %.3f)" % bar_w)
	# Toggle OFF: live normal bars hide at once; a NEW normal spawn
	# also starts hidden.
	b._settings_panel.show_panel()
	b._settings_panel._on_hp_pressed()
	_check(not bool(_gs.show_enemy_hp_bars), "HP toggle off persists show_enemy_hp_bars=false")
	_check(not mob._hp_fg.visible, "live normal mob HP bar hides at once when toggled off")
	var mob2: Enemy = _spawn(b, "e-s1-fast")
	_check(mob2 != null and mob2._hp_fg != null and not mob2._hp_fg.visible,
		"normal mob spawned while OFF starts with its HP bar hidden")
	# Boss: its own 3D bar AND the HUD boss bar stay visible.
	var boss: Enemy = _spawn(b, "e-s1-boss-5")
	_check(boss != null and boss._hp_fg != null and boss._hp_fg.visible,
		"boss 3D HP bar stays visible while the toggle is OFF")
	b.phase = "fighting"
	b._update_hud()
	_check(b._boss_bar != null and b._boss_bar.visible,
		"HUD boss bar still shows while the toggle is OFF")
	# Toggle back ON: live normal bars return at once; boss unaffected.
	b._settings_panel._on_hp_pressed()
	_check(mob._hp_fg.visible and mob2._hp_fg.visible,
		"live normal mob HP bars return at once when toggled on")
	_check(boss._hp_fg.visible and b._boss_bar.visible,
		"boss bars still visible after toggling back on")
	b._settings_panel.hide_panel()
	b.phase = "prep"
	# Clean up the spawned enemies so later steps start clean.
	for e in b.enemies.duplicate():
		if is_instance_valid(e):
			e.queue_free()
	b.enemies.clear()


## --- Bench selling: refund mirror, stack decrement, last-one ---
func _step_bench_sell() -> void:
	var b: Battle = _b
	_reset_bench(b)
	var mana0: int = b.mana
	for i in range(3):
		b._bench_add(b.data.tower("1-A"), 0)
	b._bench_add(b.data.tower("1-B"), 0)
	b._refresh_bench()
	# Clicking the stack opens the SAME info panel (not placing).
	b._on_bench_pressed(0)
	_check(b._select_panel.visible and b._selected_bench_idx == 0,
		"bench click opens the info panel for stack 0")
	_check(b._bench_place_button != null and b._bench_place_button.visible,
		"bench panel shows 배치하기")
	_check(b._sell_button != null and str(b._sell_button.text).contains("+10"),
		"bench panel sell button shows the flat refund (got '%s')" % str(b._sell_button.text))
	_check(b.placing_def.is_empty(), "bench click does NOT arm placing by itself")
	# Sell one: mana +10 (flat, same as a field sale), count 3 -> 2,
	# panel stays open on the surviving stack with the new count.
	b._on_sell_pressed()
	_check(b.mana == mana0 + 10, "bench sale refunds +10 mana (got %d, expected %d)" % [b.mana, mana0 + 10])
	_check(b.bench.size() == 2 and b._bench_count_at(0) == 2, "stack decrements 3 -> 2 (got %d stacks, count %d)" % [b.bench.size(), b._bench_count_at(0)])
	_check(b._select_panel.visible and str(b._select_name.text).contains("×2"),
		"panel stays open with the new ×2 count (got '%s')" % str(b._select_name.text))
	# H-1 scrap picker stays consistent: open it, sell from the bench
	# while it is open, and the list rebuilds to the new count.
	b._show_scrap_picker()
	_check(b._scrap_panel.visible, "scrap picker opens")
	b._on_sell_pressed()
	var picker_texts: Array = []
	for ch in b._scrap_box.get_children():
		if ch is Button and not str(ch.text).contains("취소"):
			picker_texts.append(str(ch.text))
	_check(picker_texts.size() == 2, "picker still lists 2 stacks after the bench sale (got %d: %s)" % [picker_texts.size(), str(picker_texts)])
	b._scrap_panel.visible = false
	# Sell the last 1-A: the stack vanishes, the panel closes, no
	# ghost entry (no empty stack, no stale selection).
	_check(b._bench_count_at(0) == 1, "one 1-A left before the last sale (got %d)" % b._bench_count_at(0))
	b._on_sell_pressed()
	_check(b.bench.size() == 1 and str(b.bench[0].get("id", "")) == "1-B",
		"last 1-A sale removes the stack, only 1-B remains (got %d stacks)" % b.bench.size())
	_check(not b._select_panel.visible and b._selected_bench_idx == -1,
		"panel closes after selling the last tower of the stack")
	_check(b.mana == mana0 + 30, "three bench sales refunded +30 total (got %d, expected %d)" % [b.mana, mana0 + 30])
	# Field-sale comparison: the SAME tower sold from the field
	# refunds the same flat +10 (no tier/level scaling either way).
	_reset_bench(b)
	b._bench_add(b.data.tower("1-A"), 0)
	b._refresh_bench()
	b._on_bench_pressed(0)
	b._on_bench_place_pressed()
	var cell: Vector2i = _first_free_slot(b)
	_check(b._place_tower_at(cell), "1-A placed for the field-sale comparison")
	var mana_before_field_sale: int = b.mana
	b._select_tower(b.field[cell])
	_check(b._bench_place_button != null and not b._bench_place_button.visible,
		"field panel hides 배치하기")
	b._on_sell_pressed()
	_check(b.mana == mana_before_field_sale + 10, "field sale of the same tower also refunds +10 (got +%d)" % (b.mana - mana_before_field_sale))
	_check(not b.field.has(cell), "sold field tower leaves its slot")
	# Save/load after a bench sale: sell one more bench tower, clear
	# the stage (writes the checkpoint), and the checkpoint + save
	# round-trip keep the post-sale bench exactly.
	_reset_bench(b)
	for i in range(2):
		b._bench_add(b.data.tower("1-A"), 0)
	b._bench_add(b.data.tower("1-B"), 0)
	b._refresh_bench()
	b._on_bench_pressed(0)
	b._on_sell_pressed()
	_check(b._bench_total_count() == 2, "bench holds 2 towers after the sale (got %d)" % b._bench_total_count())
	b.wave_index = int(b.stage.get("totalWaves", 10))
	b.phase = "fighting"
	b._wave_cleared()
	_check(b.phase == "won", "stage clear writes the checkpoint after the bench sale")
	var ids: Array = _gs.checkpoint.get("benchTowerIds", [])
	var count_1a: int = 0
	for tid in ids:
		if str(tid) == "1-A":
			count_1a += 1
	_check(ids.size() == 2 and count_1a == 1, "checkpoint bench ids are post-sale (2 ids, 1-A once; got %s)" % str(ids))
	_gs.save_game()
	_gs.load_save()
	ids = _gs.checkpoint.get("benchTowerIds", [])
	count_1a = 0
	for tid in ids:
		if str(tid) == "1-A":
			count_1a += 1
	_check(ids.size() == 2 and count_1a == 1, "save/load keeps the post-sale bench (got %s)" % str(ids))


## --- Lobby: same panel, BGM stops/starts at once ---
func _step_lobby_settings() -> void:
	var packed: PackedScene = load("res://scenes/lobby.tscn")
	_check(packed != null, "lobby scene loads")
	_lobby = packed.instantiate()
	add_child(_lobby)
	_check(_lobby._settings_button != null, "lobby top bar has a settings gear button")
	_check_icon_button(_lobby._settings_button, "lobby top bar settings gear button")
	_check(_lobby._settings_panel != null and not _lobby._settings_panel.visible,
		"lobby settings panel exists and starts hidden")
	# BGM starts with the lobby when the flag is on.
	_check(_lobby._bgm_player != null and _lobby._bgm_player.playing,
		"lobby BGM is playing with bgm_on=true")
	_lobby._on_settings_pressed()
	_check(_lobby._settings_panel.visible, "settings panel opens from the lobby button")
	# Size check is synchronous-safe; centering is checked one step
	# later (see step 4), after the CenterContainer has sorted.
	_check(_lobby._settings_panel.size == get_viewport().get_visible_rect().size,
		"lobby settings panel covers the viewport (got %s)" % str(_lobby._settings_panel.size))
	# Same panel instance type / same three toggles as the battle one.
	_check(_lobby._settings_panel._bgm_btn != null and _lobby._settings_panel._sfx_btn != null and _lobby._settings_panel._hp_btn != null,
		"lobby panel has the same three toggles (BGM/SFX/HP bars)")
	# BGM off: the music stops AT ONCE and the flag persists.
	_lobby._settings_panel._on_bgm_pressed()
	_check(_lobby._bgm_player == null or not _lobby._bgm_player.playing,
		"BGM toggle off stops the lobby music at once")
	_check(not bool(_gs.bgm_on), "BGM toggle off persists bgm_on=false")
	# BGM back on: the music starts again at once.
	_lobby._settings_panel._on_bgm_pressed()
	_check(_lobby._bgm_player != null and _lobby._bgm_player.playing,
		"BGM toggle on starts the lobby music at once")
	_check(bool(_gs.bgm_on), "BGM toggle on persists bgm_on=true")
	# SFX off in the lobby: the lobby click sounds go silent at once.
	_lobby._settings_panel._on_sfx_pressed()
	_check(_lobby._sound.muted and not bool(_gs.sfx_on),
		"SFX toggle off mutes the lobby SoundManager at once and persists")
	_lobby._settings_panel._on_sfx_pressed()
	_check(not _lobby._sound.muted and bool(_gs.sfx_on),
		"SFX toggle on restores the lobby SoundManager")
	# A flag flipped in battle is what the lobby reads: set HP bars
	# off, reload, and the lobby panel shows 꺼짐 for it.
	_gs.set("show_enemy_hp_bars", false)
	_gs.call("save_game")
	_gs.load_save()
	_lobby._settings_panel.refresh_from_state()
	_check(str(_lobby._settings_panel._hp_btn.text) == "꺼짐",
		"lobby panel reads the battle-persisted HP flag (got '%s')" % str(_lobby._settings_panel._hp_btn.text))
	_gs.set("show_enemy_hp_bars", true)
	_gs.call("save_game")
	# Leave the panel OPEN across the step boundary: the centering
	# check (step 4) needs it visible for frames so the
	# CenterContainer sorts. It is closed there, after the check.
