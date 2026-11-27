class_name SoundManager
extends Node
## Pooled SFX player. Reuses the 27 synthesized WAVs from the Flutter project.
## Attack sounds are throttled (max ~8/sec) so a full field of towers
## does not turn into noise — same rule as the Flutter SoundService.

const POOL_SIZE: int = 8
const ATTACK_MIN_INTERVAL: float = 0.12

var _players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _next_player: int = 0
var _last_attack_time: float = -10.0
# SFX mute only (2026-11-26, ch. 33): `muted` now means "sound effects
# off" (GameState.sfx_on = not muted). The lobby BGM is a separate
# player gated by GameState.bgm_on in lobby.gd, not by this flag.
var muted: bool = false
var volume: float = 0.8


func _ready() -> void:
	for i in range(POOL_SIZE):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)
	_load_streams()


func _load_streams() -> void:
	var names: Array[String] = [
		"attack_fire", "attack_frost", "attack_lightning", "attack_magic",
		"attack_physical", "boss_spawn", "clear_fanfare", "click", "death_boss", "death_flying",
		"death_golem", "death_slime", "fusion", "life_lost", "merchant",
		"merchant_laugh",
		"skill_asgardLegion", "skill_charm", "skill_chimera", "skill_fireBurst",
		"skill_freeze", "skill_pushback", "skill_scrapStorm", "skill_timeWarp",
		"stage_clear", "stage_fail", "summon", "wave_clear", "wave_start",
	]
	for n in names:
		var path: String = "res://audio/%s.wav" % n
		if ResourceLoader.exists(path):
			_streams[n] = load(path)


func play(stream_name: String) -> void:
	if muted:
		return
	var stream: AudioStream = _streams.get(stream_name, null)
	if stream == null:
		return
	var p: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % POOL_SIZE
	p.stream = stream
	p.volume_db = linear_to_db(clampf(volume, 0.0, 1.0))
	p.play()


## Throttled attack sound; returns true if actually played.
func play_attack(damage_type: String) -> bool:
	var now: float = Time.get_ticks_msec() / 1000.0
	if now - _last_attack_time < ATTACK_MIN_INTERVAL:
		return false
	_last_attack_time = now
	match damage_type:
		"fire":
			play("attack_fire")
		"frost":
			play("attack_frost")
		"spark":
			play("attack_lightning")
		"physical":
			play("attack_physical")
		_:
			play("attack_magic")
	return true


func play_death(is_boss: bool, flying: bool, archetype: String) -> void:
	if is_boss:
		play("death_boss")
	elif flying:
		play("death_flying")
	elif archetype == "tank":
		play("death_golem")
	else:
		play("death_slime")


## Field-wide active skill sound (Flutter SoundService.playActive:
## 'skill_<kind>'). Kinds: asgardLegion, fireBurst, freeze, timeWarp,
## scrapStorm, charm, chimera, pushback.
func play_active(kind: String) -> void:
	play("skill_" + kind)


func set_muted(value: bool) -> void:
	muted = value


func has_stream(stream_name: String) -> bool:
	return _streams.has(stream_name)
