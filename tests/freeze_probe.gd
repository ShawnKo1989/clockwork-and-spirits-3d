extends Node
## FREEZE_PROBE (2026-12-01): reproduce "game freezes when towers hit
## mobs and damage numbers appear" (user report, beads build).
## Places 6 towers, runs waves 1-5 at time_scale 4, prints counters
## every 60 frames. Exits 0 when wave 5 clears, 2 on stall.

var _battle: Battle = null
var _step: int = 0
var _frames: int = 0
var _wave_target: int = 5

func _ready() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	_battle = packed.instantiate()
	add_child(_battle)

func _place_one() -> bool:
	if _battle.bench.is_empty():
		return false
	_battle.placing_def = _battle.bench[0]
	for y in range(_battle.rows):
		for x in range(_battle.cols):
			var cell: Vector2i = Vector2i(x, y)
			if _battle.is_slot_cell(cell) and not _battle.field.has(cell):
				if _battle._place_tower_at(cell):
					_battle._cancel_placing()
					return true
	_battle._cancel_placing()
	return false

func _process(_delta: float) -> void:
	match _step:
		0:
			_step = 1
		1:
			_battle.mana = 600
			for i in range(6):
				_battle._on_summon_pressed()
				_place_one()
			print("[FREEZE_PROBE] field=%d mana=%d bench=%d" % [_battle.field.size(), _battle.mana, _battle.bench.size()])
			_battle.start_wave(0)
			Engine.time_scale = 4.0
			_frames = 0
			_step = 2
		2:
			_frames += 1
			if _frames % 60 == 0:
				var projs: int = 0
				for ch in _battle.get_children():
					if ch is Projectile:
						projs += 1
				print("[FREEZE_PROBE] f=%d phase=%s wave=%d enemies=%d floaters=%d effects=%d projs=%d children=%d kills=%d lives=%d ms=%d" % [_frames, _battle.phase, _battle.wave_index, _battle.enemies.size(), _battle._floaters.size(), _battle._effects.size(), projs, _battle.get_child_count(), _battle.kills, _battle.lives, Time.get_ticks_msec()])
			if _battle.phase != "fighting":
				print("[FREEZE_PROBE] wave %d cleared (kills=%d lives=%d)" % [_battle.wave_index, _battle.kills, _battle.lives])
				if _battle.wave_index >= _wave_target:
					Engine.time_scale = 1.0
					print("FREEZE_PROBE_OK waves 1-%d cleared, kills=%d lives=%d" % [_wave_target, _battle.kills, _battle.lives])
					get_tree().quit(0)
				_battle.start_wave(0)
				_frames = 0
			elif _frames > 60 * 240:
				print("FREEZE_PROBE_STALL wave=%d phase=%s enemies=%d floaters=%d effects=%d kills=%d lives=%d" % [_battle.wave_index, _battle.phase, _battle.enemies.size(), _battle._floaters.size(), _battle._effects.size(), _battle.kills, _battle.lives])
				get_tree().quit(2)
