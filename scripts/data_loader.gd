class_name DataLoader
extends RefCounted
## Loads the JSON definition data carried over from the Flutter project.
## All files are plain JSON; Godot parses them natively.
## Towers: 45, Recipes: 39, Enemies: 84 (60 + 24 boss defs: a boss every
## 5 waves, mid + final per stage), Waves: 220, Stages: 10.

var towers: Dictionary = {} # id -> Dictionary
var recipes: Array = [] # Array[Dictionary]
var enemies: Dictionary = {} # id -> Dictionary
var waves: Array = [] # Array[Dictionary]
var stages: Array = [] # Array[Dictionary]
var balance: Dictionary = {}

var loaded: bool = false


func load_all() -> bool:
	towers = _load_dict("res://data/towers.json", "towers")
	recipes = _load_array("res://data/recipes.json", "recipes")
	enemies = _load_dict("res://data/enemies.json", "enemies")
	waves = _load_array("res://data/waves.json", "waves")
	stages = _load_array("res://data/stages.json", "stages")
	balance = _load_file("res://data/balance.json")
	loaded = not towers.is_empty() and not stages.is_empty() and not waves.is_empty()
	return loaded


func _load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("DataLoader: missing file %s" % path)
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary):
		push_error("DataLoader: bad JSON in %s" % path)
		return {}
	return parsed


func _load_dict(path: String, key: String) -> Dictionary:
	var root: Dictionary = _load_file(path)
	if root.has(key) and root[key] is Dictionary:
		return root[key]
	if root.has(key) and root[key] is Array:
		var out: Dictionary = {}
		for item in root[key]:
			if item is Dictionary and item.has("id"):
				out[item["id"]] = item
		return out
	return root


func _load_array(path: String, key: String) -> Array:
	var root: Dictionary = _load_file(path)
	if root.has(key) and root[key] is Array:
		return root[key]
	return []


## ---- accessors ----

func tower(tower_id: String) -> Dictionary:
	return towers.get(tower_id, {})


func enemy(enemy_id: String) -> Dictionary:
	return enemies.get(enemy_id, {})


func stage(stage_id: String) -> Dictionary:
	for s in stages:
		if s.get("id", "") == stage_id:
			return s
	return {}


func waves_for_stage(stage_id: String) -> Array:
	var out: Array = []
	for w in waves:
		if w.get("stageId", "") == stage_id:
			out.append(w)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("waveIndex", 0)) < int(b.get("waveIndex", 0)))
	return out


func tier1_ids() -> Array:
	var out: Array = []
	for tid in towers.keys():
		if int(towers[tid].get("tier", 0)) == 1:
			out.append(tid)
	out.sort()
	return out


## Recipes where `anchor_id` is one of the ingredients. Proposed
## ([제안]) result towers are excluded from play until confirmed
## at the balancing stage — same rule as the Flutter reference.
func recipes_with_ingredient(anchor_id: String) -> Array:
	var out: Array = []
	for r in recipes:
		var result_def: Dictionary = towers.get(str(r.get("resultId", "")), {})
		if str(result_def.get("status", "")) == "proposed":
			continue
		for ing in r.get("ingredients", []):
			if ing.get("towerId", "") == anchor_id:
				out.append(r)
				break
	return out


static func color_from_hex(hex_str: String, fallback: Color = Color(0.8, 0.8, 0.8)) -> Color:
	var s: String = hex_str.strip_edges()
	if s.begins_with("#"):
		s = s.substr(1)
	if s.length() == 6:
		return Color(Color.html(s))
	return fallback


## ---- validation (ports of the Flutter data tests) ----

## Returns an Array of error strings; empty means the data is consistent.
## Sheet patch Phase 1 (2026-11-30): 45 -> 51 towers (6 new: 1-G/1-H/
## 2-J/2-K/6-E/H-5), 84 -> 121 enemies (37 new elite/flying/variant).
## Lucky Defense round (2026-12-02): 51 -> 59 towers (8 new:
## 2-L/3-I/3-J/4-I/4-J/4-K/5-G/5-H).
## These are count guards, not balance: update them whenever the roster
## legitimately grows; the game only warns (battle.gd push_warning).
func validate() -> Array:
	var errors: Array = []
	if towers.size() != 59:
		errors.append("towers: expected 59, got %d" % towers.size())
	if enemies.size() != 121:
		errors.append("enemies: expected 121, got %d" % enemies.size())
	if waves.size() != 220:
		errors.append("waves: expected 220, got %d" % waves.size())
	if stages.size() != 10:
		errors.append("stages: expected 10, got %d" % stages.size())
	for s in stages:
		var cells: Array = _stage_path_cells(s)
		if cells.is_empty():
			errors.append("stage %s: empty path" % s.get("id", "?"))
			continue
		for i in range(1, cells.size()):
			var a: Array = cells[i - 1]
			var b: Array = cells[i]
			var dist: int = abs(int(a[0]) - int(b[0])) + abs(int(a[1]) - int(b[1]))
			if dist != 1:
				errors.append("stage %s: path gap at index %d" % [s.get("id", "?"), i])
				break
		var core: Array = s.get("core", [])
		if not core.is_empty() and cells.back() != core:
			errors.append("stage %s: path does not end at core" % s.get("id", "?"))
	return errors


static func _stage_path_cells(stage: Dictionary) -> Array:
	if stage.has("paths") and stage["paths"] is Array and not stage["paths"].is_empty():
		return stage["paths"][0].get("cells", [])
	return stage.get("path", [])
