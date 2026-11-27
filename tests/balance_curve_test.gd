extends Node
## Balance-curve regression test (2026-11-26, S5 W17-18 spike fix).
## Run: godot --headless --path <project> res://tests/balance_curve_test.tscn
## Pure data test (no scene instantiation): loads data/*.json and checks
## the difficulty curve properties the S5 spike fix established, so a
## future scale/composition change that re-opens the cliff fails loudly:
##  * enemyHpScalePerWave is 1.09 (1.32 compounded to 195x across a
##    20-wave stage while tower DPS grows ~2x; 1.09 compounds to 5.1x).
##  * S5 W18 total HP <= 25,000 (was 736,753; fixed 21,249) and S5 W20
##    total HP <= 40,000 (was 1,626,435; fixed 35,971).
##  * S5 W18 basic/tank effective HP <= 300 / 1,500 (were 7,401 / 37,230;
##    fixed 286 / 1,437). S5 W20 boss effective HP <= 20,000 (was
##    584,024; fixed 15,368).
##  * No non-boss adjacent-wave total-HP jump above 1.6x in any stage
##    (worst before: 6.31x W3->W4; fixed worst 1.56x). Boss-wave pairs
##    (into a wave with isBossWave) are telegraphed spikes and cap at
##    2.0x (fixed worst 1.94x).
##  * S10 W30 total HP in [250,000, 450,000] (was 86,230,466; fixed
##    324,997) -- the winnable band the headless sim
##    (tools/sim_balance.py) established for a full tier-6 field +
##    actives. S1 W10 total HP in [2,500, 4,500] (was 21,194; fixed
##    3,132) so the early game is neither re-spiked nor gutted.
## Prints BALANCE_CURVE_OK on success, BALANCE_CURVE_FAIL otherwise,
## plus a per-stage max-ratio table.
## Effective HP mirrors battle.gd _spawn_enemy / enemy.gd setup:
## (hp + shield) * enemyHpScalePerWave^(wave-1), wave_index per-stage.

const SCALE_EXPECT: float = 1.09
const NONBOSS_RATIO_CAP: float = 1.6
const BOSS_RATIO_CAP: float = 2.0

var _failures: Array = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("[ok] ", label)
	else:
		_failures.append(label)
		print("[FAIL] ", label)


func _load_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		_failures.append("cannot open " + path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		_failures.append("bad JSON: " + path)
		return {}
	return parsed


func _ready() -> void:
	var balance: Dictionary = _load_json("res://data/balance.json")
	var enemies_doc: Dictionary = _load_json("res://data/enemies.json")
	var waves_doc: Dictionary = _load_json("res://data/waves.json")
	if not _failures.is_empty():
		_finish()
		return
	var scale: float = float(balance.get("enemyHpScalePerWave", 0.0))
	_check(is_equal_approx(scale, SCALE_EXPECT),
		"enemyHpScalePerWave == 1.09 (got %s)" % str(scale))
	var enemies: Dictionary = {}
	for e in enemies_doc.get("enemies", []):
		enemies[str(e.get("id", ""))] = e
	# total effective HP per (stage, wave)
	var totals: Dictionary = {}
	var boss_wave: Dictionary = {}
	for w in waves_doc.get("waves", []):
		var key: String = "%s:%d" % [str(w.get("stageId", "")), int(w.get("waveIndex", 0))]
		var tot: float = 0.0
		for s in w.get("spawns", []):
			var edef: Dictionary = enemies.get(str(s.get("enemyId", "")), {})
			if edef.is_empty():
				continue
			var base: float = float(edef.get("hp", 0)) + float(edef.get("shield", 0))
			tot += base * pow(scale, float(int(w.get("waveIndex", 1)) - 1)) * float(int(s.get("count", 0)))
		totals[key] = tot
		boss_wave[key] = bool(w.get("isBossWave", false))
	var tot_s5w18: float = float(totals.get("stage-5:18", -1.0))
	var tot_s5w20: float = float(totals.get("stage-5:20", -1.0))
	var tot_s10w30: float = float(totals.get("stage-10:30", -1.0))
	var tot_s1w10: float = float(totals.get("stage-1:10", -1.0))
	_check(tot_s5w18 > 0.0 and tot_s5w18 <= 25000.0,
		"S5W18 total HP <= 25,000 (got %s)" % str(int(tot_s5w18)))
	_check(tot_s5w20 > 0.0 and tot_s5w20 <= 40000.0,
		"S5W20 total HP <= 40,000 (got %s)" % str(int(tot_s5w20)))
	_check(tot_s10w30 >= 250000.0 and tot_s10w30 <= 450000.0,
		"S10W30 total HP in [250,000, 450,000] (got %s)" % str(int(tot_s10w30)))
	_check(tot_s1w10 >= 2500.0 and tot_s1w10 <= 4500.0,
		"S1W10 total HP in [2,500, 4,500] (got %s)" % str(int(tot_s1w10)))
	# S5 W18 single-mob effective HP.
	var basic18: float = (float(enemies["e-s5-basic"].get("hp", 0))
		* pow(scale, 17.0))
	var tank18: float = (float(enemies["e-s5-tank"].get("hp", 0))
		* pow(scale, 17.0))
	_check(basic18 <= 300.0, "S5W18 basic eff HP <= 300 (got %s)" % str(int(basic18)))
	_check(tank18 <= 1500.0, "S5W18 tank eff HP <= 1,500 (got %s)" % str(int(tank18)))
	var boss20: float = (float(enemies["e-s5-boss-20"].get("hp", 0))
		* pow(scale, 19.0))
	_check(boss20 <= 20000.0, "S5W20 boss eff HP <= 20,000 (got %s)" % str(int(boss20)))
	# The reported cliff, named explicitly: W17 -> W18 in stage 5.
	var tot_s5w17: float = float(totals.get("stage-5:17", -1.0))
	_check(tot_s5w17 > 0.0 and tot_s5w18 / tot_s5w17 <= 1.6,
		"S5 W17->W18 ratio <= 1.6 (got %.2f)" % (tot_s5w18 / tot_s5w17))
	# Adjacent-wave ratios per stage.
	for s in range(1, 11):
		var prev: float = -1.0
		var prev_wave: int = 0
		var max_nb: float = 0.0
		var max_nb_pair: String = ""
		var max_b: float = 0.0
		var max_b_pair: String = ""
		for wv in range(1, 31):
			var key: String = "stage-%d:%d" % [s, wv]
			if not totals.has(key):
				continue
			var tot: float = float(totals[key])
			if prev >= 0.0:
				var ratio: float = tot / prev
				if bool(boss_wave.get(key, false)):
					if ratio > max_b:
						max_b = ratio
						max_b_pair = "W%d->W%d" % [prev_wave, wv]
				else:
					if ratio > max_nb:
						max_nb = ratio
						max_nb_pair = "W%d->W%d" % [prev_wave, wv]
			prev = tot
			prev_wave = wv
		print("  S%d max non-boss ratio %.2fx (%s); max boss-pair ratio %.2fx (%s)"
			% [s, max_nb, max_nb_pair, max_b, max_b_pair])
		_check(max_nb <= NONBOSS_RATIO_CAP,
			"S%d max non-boss adjacent ratio <= 1.6 (got %.2f)" % [s, max_nb])
		_check(max_b <= BOSS_RATIO_CAP,
			"S%d max boss-pair adjacent ratio <= 2.0 (got %.2f)" % [s, max_b])
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("BALANCE_CURVE_OK")
		get_tree().quit(0)
	else:
		print("BALANCE_CURVE_FAIL: %s" % str(_failures))
		get_tree().quit(1)
