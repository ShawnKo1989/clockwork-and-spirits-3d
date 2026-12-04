class_name SkillTreeData
## Lucky Defense skill tree — FINAL, 5 tiers only (2026-12-02, user).
## Source of truth: ~/workspace/lucky-defense/skill-tree.html (SVG 3400x960).
## Coordinates below are copied from that diagram (node centers, lane
## labels, upgrade-box midpoints); the in-game view renders the same
## mind-map: center 유저, LEFT 마법·정령 (5 lanes), RIGHT 현대공학
## (4 lanes, 태엽 + 화염 기계 merge at 용광로 발리스타 and never
## branch again). EXCLUDED on purpose (do NOT add as nodes):
## 아스가르드, 라그나로크, 수르트, 요르문간드, 크로노스, 데우스.
## Towers NOT in towers.json (용광로 발리스타, 진동 라인, 전도체
## 코일, 레일건, 궤도포, 블랙홀 포탑) live here as data only —
## towers.json is untouched. [2026-12-02: the 8 are now IN
## towers.json (2-L/3-I/3-J/4-I/4-J/4-K/5-G/5-H) and the node ids
## below use the real tower ids; the "NEW*" placeholder keys are
## gone.] Unlock + upgrade mechanics live in
## GameState (save + helpers) and the lobby overlay; this file
## only holds the tree shape and the pure rules (prereqs, costs).
##
## UNLOCK / ECONOMY (2026-12-02, Lucky Defense round, worker A):
## the rules below live in code AND in data/skill_tree.json (the
## contract file shared with the combat worker) — the two must
## match; tests/skill_tree_test.gd asserts it. All economy numbers
## are TEMPORARY (see the JSON's "temporary": true).
##  * Node id = tower id (e.g. "1-A") — including the 8 towers
##    added to towers.json 2026-12-02 (4-I, 2-L, 3-I, 4-J, 5-G,
##    3-J, 4-K, 5-H), which used to be the diagram generator's
##    CUSTOM keys ("NEW", "NEW-VIB", ... — tower_id null in the
##    JSON) before this round.
##  * Unlock: 1 evolution stone per tower. Stones come from the
##    ONE-TIME stage-clear reward only (2026-12-02, user: each
##    stage pays 1 stone, once — re-clearing pays nothing; total
##    from stages 10 + 3 starting = 13). Boss kills grant NOTHING
##    (2026-12-03, Ch.71: 강화석 removed entirely).
##  * Starting stones (2026-12-02, user): a NEW save starts with 3
##    evolution stones — first decided as 2 (17:28), changed to 3
##    (20:11, "시작 진화석 3개 지급으로 해줘"), then REVERTED to 2
##    (same night, "강화석은 초기에 2개만" — read as starting
##    evolution stones), then RAISED back to 3 (2026-12-03, Round 48
##    progression-wall choice: "시작 진화석 늘리기" — V4 verification
##    showed a new-player 2-stone field loses at the boss threshold
##    while a 3-stone field reaches the clear threshold, so 3 lets a
##    new player unlock 3 tower types from the start). A fresh save
##    used to start with 0 unlocks, 0 gold, 0 stones, and stones
##    only come from boss kills, so a new player could never build
##    a tower or reach a boss (deadlock). GameState also grants the
##    3 starting stones on load to an EXISTING save that has 0
##    unlocks and 0 stones; saves that already hold stones or
##    unlocks get nothing extra.
##  * A node opens only when EVERY prereq node is COMPLETED (power +
##    middle 3/3, capacity at its tier cap — T1 3, T2+ 1; see
##    capacity_max_level). Lane-first nodes have no prereq. The
##    merged 용광로 발리스타 needs BOTH 개틀링 발리스타 (3-A) and
##    플라즈마 용광로 (3-B) completed.
##  * Upgrades per node (gold only): power / middle 1/3 each,
##    capacity up to its tier cap (T1 3, T2+ 1). Middle track is
##    attack_speed on the 태엽 + 번개 lanes, attack_range everywhere
##    else. Cost(level n) = round(base[tier] * 1.2^(n-1)); base
##    T1..T5 = 300/450/650/950/1300 (2026-12-03, user: prices
##    raised; capacity track costs 2x — max buildable units is
##    the strongest effect). Death now keeps run gold and the
##    Stage-1 flood is 500 mobs x ~1 gold, so a full clear pays
##    ~502 gold; T1 full node 4368 gold ≈ 8.7 full clears, T5
##    full node 12064 ≈ 24.0. NOTE: T1 full (4368) is slightly
##    more than T2 full (4176) — T1 capacity 3 levels (2184)
##    vs T2 capacity 1 level (900). Effects unchanged.)
##  * Effects (temporary): power +10% damage/level; middle +10%
##    attack speed or range/level; capacity max units 1 -> 2 -> 3
##    (T1, levels 0..3) or 1 -> 2 (T2+, levels 0..1).

## Lane-node id (the layout ids in lanes(), e.g. "fire-1") ->
## skill-tree node id (tower id, e.g. "1-D"). From
## ~/workspace/lucky-defense/gen_skill_tree.py (the diagram's
## tower ids) — the layout keeps lane ids, the state/save layer
## keys everything by tower id.
const LANE_NODE_TO_TOWER: Dictionary = {
	"fire-1": "1-D", "fire-2": "2-F", "fire-3": "4-B", "fire-4": "5-B",
	"ice-1": "1-E", "ice-2": "3-C", "ice-3": "4-C", "ice-4": "5-C",
	"lightning-1": "1-F", "lightning-2": "3-D", "lightning-3": "4-H", "lightning-4": "5-E",
	"shadow-1": "1-H", "shadow-2": "2-K", "shadow-3": "3-F",
	"mana-1": "1-C", "mana-2": "2-G", "mana-3": "3-E", "mana-4": "5-D",
	"clockwork-1": "1-A", "clockwork-2": "2-A", "clockwork-3": "3-A",
	"clockwork-4": "4-I", "clockwork-5": "5-A",
	"flame-1": "2-B", "flame-2": "3-B",
	"vibration-1": "2-L", "vibration-2": "3-I",
	"vibration-3": "4-J", "vibration-4": "5-G",
	"gear-1": "2-J", "gear-2": "3-J", "gear-3": "4-K", "gear-4": "5-H",
}

const UNLOCK_COST_EVOLUTION_STONES := 1
## Starting evolution stones for a new save (2026-12-02, user
## decision — new-save deadlock fix; 2 -> 3 -> back to 2 -> 3 again
## (2026-12-03, Round 48 progression-wall choice), see the header
## note). Must match
## data/skill_tree.json economy.starting_evolution_stones (the
## skill-tree test asserts the two agree).
const STARTING_EVOLUTION_STONES := 3
## Evolution stones: ONE per stage, paid on its FIRST clear only
## (2026-12-02, user — re-clearing pays nothing; total from
## stages 10 + 3 starting = 13). Boss kills grant no stones
## anymore (2026-12-03, Ch.71: 강화석 removed entirely).
const STAGE_EVOLUTION_STONES := 1
## Gold per kill fallback (2026-12-03, Ch.75: archetype table now
## matches the per-mob goldReward in enemies.json — basic 1,
## fast 2, tank 3, special 2 (mushroom; wasp pays 3 via its own
## goldReward); the boss pays 2 (SKILL_GOLD_BOSS in battle.gd).
## Only used when an enemy def has no goldReward field; the
## def's goldReward wins when present. Elites pay their def
## value, no doubling.
const GOLD_PER_KILL: Dictionary = {"basic": 1, "fast": 2, "tank": 3, "special": 2}
## Upgrade base cost by tier (2026-12-03, user: prices raised;
## capacity track costs 2x — it raises max buildable units
## 1 -> 2 -> 3, the strongest effect). Per-level: T1 300/360/432
## (track 1092, node 4368); T2 450/540/648 (1638, node 4176
## with the capacity cap); T3 650/780/936 (2366, node 6032);
## T4 950/1140/1368 (3458, node 8816); T5 1300/1560/1872
## (4732, node 12064). Capacity (2x): T1 600/720/864 (2184);
## T2 900, T3 1300, T4 1900, T5 2600 (1 level each). Node
## totals count capacity only to its tier cap (T1 3 levels,
## T2+ 1). NOTE: T1 full (4368) costs slightly MORE than T2
## full (4176) — T1 has 3 capacity levels (2184) vs T2's 1
## (900). Honest quirk of the 2x capacity multiplier.
const UPGRADE_BASE_COST: Dictionary = {1: 300, 2: 450, 3: 650, 4: 950, 5: 1300}
const UPGRADE_COST_GROWTH := 1.2
## Capacity-track cost multiplier (2026-12-03, user: capacity
## prices were too low). Applied in upgrade_cost() when the
## track is TRACK_CAPACITY.
const CAPACITY_COST_MULT := 2.0
const UPGRADE_MAX_LEVEL := 3
## Effect per level (temporary): +10% each.
const POWER_DAMAGE_PER_LEVEL := 0.10
const MIDDLE_STAT_PER_LEVEL := 0.10
## Max buildable units by capacity level (0..4): 1 -> 2 -> 3 -> 3 -> 4.
## Level 4 exists only for 1-A (see CAPACITY_1A_* below); every other
## tower caps at its tier cap before reaching it.
const CAPACITY_MAX_UNITS: Array = [1, 2, 3, 3, 4]
## 1-A exception (2026-12-03, user): 녹슨 태엽만 개체수 4기까지
## 올릴 수 있다. 4레벨 가격은 비싸게 (2000금화) 책정했다.
## 4레벨은 완료 조건이 아니다 — 노드 완료는 개체수 3/3 그대로라
## 다음 타워(2-A) 해금이 2000금화에 묶이지 않는다. 4레벨은
## 완료 이후의 선택적 추가 구매다.
const CAPACITY_1A_TOWER_ID := "1-A"
const CAPACITY_1A_MAX_LEVEL := 4
const CAPACITY_1A_LEVEL4_COST := 2000
## Capacity tier caps (2026-12-02, user): the capacity skill can
## be upgraded 3 times in total, but only T1 (basic) towers may
## reach 3 units. T2+ towers cap at 2 units, so their capacity
## track stops at level 1 — levels 2/3 are blocked outright.
## (Open question for the user: whether the highest tier should
## cap at 1 unit instead — T1 3 / T2+ 2 is the explicit rule.)
static func capacity_max_level(tier: int) -> int:
	return 3 if tier <= 1 else 1
## Max level of one track for a tower of this tier (capacity is
## tier-capped; power/middle always go to 3).
static func track_max_level(tier: int, track: String) -> int:
	if track == TRACK_CAPACITY:
		return capacity_max_level(tier)
	return UPGRADE_MAX_LEVEL
## Max buildable units of a tower of this tier at a capacity
## level: the level table, clamped to the tier unit cap.
static func capacity_max_units(tier: int, cap_level: int) -> int:
	var by_level: int = int(CAPACITY_MAX_UNITS[clampi(cap_level, 0, UPGRADE_MAX_LEVEL)])
	return mini(by_level, 3 if tier <= 1 else 2)


## Purchase cap for the capacity track of one tower: 4 for 1-A
## (the exception above), else the tier cap (T1 3, T2+ 1).
## This is the PURCHASE cap (what the player may buy); the
## COMPLETION cap stays capacity_max_level() so 1-A's node still
## completes at 3/3.
static func capacity_purchase_max_level_for(tower_id: String) -> int:
	if tower_id == CAPACITY_1A_TOWER_ID:
		return CAPACITY_1A_MAX_LEVEL
	return capacity_max_level(tier_for(tower_id))


## Purchase cap of one track for one tower: capacity uses the
## 1-A-aware purchase cap, power/middle always go to 3.
static func track_purchase_max_level(tower_id: String, track: String) -> int:
	if track == TRACK_CAPACITY:
		return capacity_purchase_max_level_for(tower_id)
	return UPGRADE_MAX_LEVEL


## Max buildable units of one tower at a capacity level (1-A-aware:
## 1-A Lv4 -> 4 units; every other tower keeps its tier cap).
static func capacity_max_units_for(tower_id: String, cap_level: int) -> int:
	var by_level: int = int(CAPACITY_MAX_UNITS[clampi(cap_level, 0, CAPACITY_1A_MAX_LEVEL)])
	if tower_id == CAPACITY_1A_TOWER_ID:
		return mini(by_level, CAPACITY_1A_MAX_LEVEL)
	return mini(by_level, 3 if tier_for(tower_id) <= 1 else 2)
## Upgrade track keys (state dicts use these): "power", "middle"
## (attack_speed or attack_range per lane), "capacity".
const TRACK_POWER := "power"
const TRACK_MIDDLE := "middle"
const TRACK_CAPACITY := "capacity"
const TRACKS: Array = [TRACK_POWER, TRACK_MIDDLE, TRACK_CAPACITY]


static func tower_id_for_lane_node(lane_node_id: String) -> String:
	return str(LANE_NODE_TO_TOWER.get(lane_node_id, ""))


## Prereqs for a tower id, derived from the lane order: the previous
## node in the same lane, except the merged 용광로 발리스타 ("4-I"),
## which needs both 3-A and 3-B completed. Lane-first nodes: [].
## Must match data/skill_tree.json (test asserts it).
static func prereqs_for(tower_id: String) -> Array:
	if tower_id == "4-I":
		return ["3-A", "3-B"]
	for lane in lanes():
		var nodes: Array = lane["nodes"]
		for i in range(nodes.size()):
			var lane_id: String = str((nodes[i] as Dictionary)["id"])
			if tower_id_for_lane_node(lane_id) == tower_id:
				if i == 0:
					return []
				return [tower_id_for_lane_node(str((nodes[i - 1] as Dictionary)["id"]))]
	return []


## LOWER-TOWER CONSTRUCTION BAN (2026-12-03, user: "업그레이드 되고
## 나면, 하위타워는 건설에 쓰이지 못하게 해야되" — Ch.60).
## Once a higher-tier tower in the same chain is unlocked, the lower
## towers of that chain can no longer be BUILT — only the highest
## unlocked tower per chain is buildable. Unlock / upgrade state and
## the skill-tree nodes themselves are untouched; already-built field
## towers stay as they are. The rule is derived from the prereq
## links (prereqs_for, which mirrors skill_tree.json), never from a
## hardcoded table: a tower is superseded iff some OTHER unlocked
## tower has it among its (transitive) prereqs. The merge is handled
## by the links themselves — 4-I's prereqs are BOTH 3-A and 3-B, so
## unlocking 용광로 발리스타 supersedes the 태엽 line (3-A -> 2-A
## -> 1-A) AND the 화염 기계 line (3-B -> 2-B) at once, and 5-A
## supersedes 4-I and everything below it in both lines. A tower
## with no unlocked descendant (chain tip, or a lane whose next
## node is not unlocked yet) stays buildable.
static func _all_prereq_ancestors(tower_id: String) -> Dictionary:
	var out: Dictionary = {}
	var stack: Array = prereqs_for(tower_id).duplicate()
	while not stack.is_empty():
		var cur: String = str(stack.pop_back())
		if out.has(cur):
			continue
		out[cur] = true
		for p in prereqs_for(cur):
			stack.append(str(p))
	return out


## Unlocked towers that are superseded (a higher-tier tower of the
## same chain is also unlocked). Keys are tower ids, values true.
static func superseded_towers(unlocked: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for uid in unlocked.keys():
		var uid_s: String = str(uid)
		for anc in _all_prereq_ancestors(uid_s).keys():
			var anc_s: String = str(anc)
			if unlocked.has(anc_s):
				out[anc_s] = true
	return out


## True when this tower may be built: unlocked AND no higher-tier
## tower of the same chain is unlocked. Unknown / locked ids are
## never buildable.
static func is_buildable_tower(tower_id: String, unlocked: Dictionary) -> bool:
	if not unlocked.has(tower_id):
		return false
	return not superseded_towers(unlocked).has(tower_id)


## The unlocked towers that may be built, in unlocked-dict order
## (battle's _rebuild_build_list keeps that order for its cards).
static func buildable_towers(unlocked: Dictionary) -> Array:
	var sup: Dictionary = superseded_towers(unlocked)
	var out: Array = []
	for uid in unlocked.keys():
		if not sup.has(str(uid)):
			out.append(str(uid))
	return out


## Middle upgrade track of a node: "attack_speed" (태엽 + 번개
## lanes) or "attack_range" (all other lanes). "" when unknown.
static func middle_track_for(tower_id: String) -> String:
	for lane in lanes():
		for n in lane["nodes"]:
			if tower_id_for_lane_node(str((n as Dictionary)["id"])) == tower_id:
				return "attack_speed" if str(lane["track"]) == "공격속도" else "attack_range"
	return ""


## Tier of a node = the tower's real tier, parsed from its id
## ("N-X" -> N). NOTE: the lane position is NOT the tier — the fire
## lane's 3rd node is 4-B (tier 4), the flame line starts at tier 2,
## and so on — so this never uses the position index.
static func tier_for(tower_id: String) -> int:
	return _tier_from_id(tower_id)


static func _tier_from_id(tower_id: String) -> int:
	if tower_id.length() >= 2 and tower_id[1] == "-":
		return int(tower_id[0])
	return 0


## Gold cost to raise one track to `to_level` (1..3, plus 1-A
## capacity Lv4). 0 when the level is out of range. `track`
## defaults to "" (backwards compatible: no multiplier); the
## capacity track costs 2x (CAPACITY_COST_MULT) — max buildable
## units is the strongest upgrade effect. 1-A capacity Lv4 costs
## CAPACITY_1A_LEVEL4_COST (2000) — deliberately expensive, per
## the user's "금액만 좀 비싸게". `tower_id` defaults to ""
## (backwards compatible: no 1-A special case).
static func upgrade_cost(tier: int, to_level: int, track: String = "", tower_id: String = "") -> int:
	if tower_id == CAPACITY_1A_TOWER_ID and track == TRACK_CAPACITY and to_level == CAPACITY_1A_MAX_LEVEL:
		return CAPACITY_1A_LEVEL4_COST
	if to_level < 1 or to_level > UPGRADE_MAX_LEVEL:
		return 0
	var base: int = int(UPGRADE_BASE_COST.get(tier, 0))
	var cost: float = float(base) * pow(UPGRADE_COST_GROWTH, float(to_level - 1))
	if track == TRACK_CAPACITY:
		cost *= CAPACITY_COST_MULT
	return int(round(cost))


## Gold cost of ALL upgrades of one node (power + middle 3/3,
## capacity only to its tier cap — T1 9 levels, T2+ 7 levels).
static func total_upgrade_cost(tier: int) -> int:
	var total: int = 0
	for track in TRACKS:
		for lv in range(1, track_max_level(tier, track) + 1):
			total += upgrade_cost(tier, lv, track)
	return total


const CONTENT_SIZE := Vector2(3400, 960)
const USER_POS := Vector2(1800, 490)
const MAGIC_HUB_POS := Vector2(1530, 490)
const ENG_HUB_POS := Vector2(2070, 490)

const RULE_LINE_1 := "타워 오픈에는 진화석 필요 (스테이지 클리어 시 1개, 스테이지당 1회성). 업그레이드는 금화로. 개체수 최대 3기(1티어)/2기(2티어 이상) · 녹슨 태엽만 4기까지."
const RULE_LINE_2 := "타워를 찍으면 건설 가능 → 파워/공격속도·범위/개체수 완료 → 다음 타워 해금 · 합류한 트리는 다시 갈라지지 않는다"
const FOOTER_LINE_1 := "합류한 트리는 다시 갈라지지 않는다 — 용광로 발리스타 이후는 오메가 공성 병기 한 줄기."
const FOOTER_LINE_2 := "트리는 5티어까지. 6티어 이상(아스가르드·수르트·요르문간드·크로노스·데우스)과 라그나로크는 일단 제외."

## Node flags.
const FLAG_NEW := "new" # 신규 타워 (gold "신규" tag under the node)
const FLAG_PROPOSAL := "proposal" # [제안] 타워 (gold "제안" tag under the node)


## One lane: name, its upgrade track (the middle of the 3 upgrade
## boxes), side ("magic" left / "eng" right), header label position,
## and its towers in order (each: id, display name with \n, position,
## border color, flag). Tier = index in the lane (1-based); the merged
## 용광로 발리스타 / 오메가 공성 병기 are tiers 4/5 of the 태엽 lane.
static func lanes() -> Array:
	return [
		{
			"id": "fire", "name": "화염 마법", "track": "공격범위", "side": "magic",
			"label_pos": Vector2(1400, 68),
			"nodes": [
				{"id": "fire-1", "name": "불씨\n정령", "pos": Vector2(1400, 130), "color": Color(0.878, 0.396, 0.227), "flag": ""},
				{"id": "fire-2", "name": "마그마\n토템", "pos": Vector2(1180, 130), "color": Color(0.878, 0.396, 0.227), "flag": ""},
				{"id": "fire-3", "name": "이프리트\n용암 거신", "pos": Vector2(740, 130), "color": Color(0.878, 0.396, 0.227), "flag": ""},
				{"id": "fire-4", "name": "태양의\n화신 라", "pos": Vector2(520, 130), "color": Color(0.878, 0.396, 0.227), "flag": ""},
			],
		},
		{
			"id": "ice", "name": "빙결 마법", "track": "공격범위", "side": "magic",
			"label_pos": Vector2(1400, 248),
			"nodes": [
				{"id": "ice-1", "name": "서리\n정령", "pos": Vector2(1400, 310), "color": Color(0.353, 0.663, 0.878), "flag": ""},
				{"id": "ice-2", "name": "만년설\n기상탑", "pos": Vector2(960, 310), "color": Color(0.353, 0.663, 0.878), "flag": ""},
				{"id": "ice-3", "name": "절대영도\n수호상", "pos": Vector2(740, 310), "color": Color(0.353, 0.663, 0.878), "flag": ""},
				{"id": "ice-4", "name": "빙하의\n여왕 스카디", "pos": Vector2(520, 310), "color": Color(0.353, 0.663, 0.878), "flag": ""},
			],
		},
		{
			"id": "lightning", "name": "번개 마법", "track": "공격속도", "side": "magic",
			"label_pos": Vector2(1400, 428),
			"nodes": [
				{"id": "lightning-1", "name": "스파크\n정령", "pos": Vector2(1400, 490), "color": Color(0.788, 0.678, 0.180), "flag": ""},
				{"id": "lightning-2", "name": "뇌전\n골렘", "pos": Vector2(960, 490), "color": Color(0.788, 0.678, 0.180), "flag": ""},
				{"id": "lightning-3", "name": "뇌우의\n거상", "pos": Vector2(740, 490), "color": Color(0.216, 0.784, 0.839), "flag": ""},
				{"id": "lightning-4", "name": "기후 거신\n템페스트", "pos": Vector2(520, 490), "color": Color(1.0, 0.843, 0.0), "flag": ""},
			],
		},
		{
			"id": "shadow", "name": "그림자", "track": "공격범위", "side": "magic",
			"label_pos": Vector2(1400, 608),
			"nodes": [
				{"id": "shadow-1", "name": "그림자\n정령", "pos": Vector2(1400, 670), "color": Color(0.353, 0.663, 0.878), "flag": ""},
				{"id": "shadow-2", "name": "심연의\n제단", "pos": Vector2(1180, 670), "color": Color(0.604, 0.478, 0.878), "flag": ""},
				{"id": "shadow-3", "name": "망령\n소환비", "pos": Vector2(960, 670), "color": Color(0.353, 0.663, 0.878), "flag": ""},
			],
		},
		{
			"id": "mana", "name": "마력", "track": "공격범위", "side": "magic",
			"label_pos": Vector2(1400, 788),
			"nodes": [
				{"id": "mana-1", "name": "마력\n수정", "pos": Vector2(1400, 850), "color": Color(0.604, 0.478, 0.878), "flag": ""},
				{"id": "mana-2", "name": "마력\n증폭탑", "pos": Vector2(1180, 850), "color": Color(0.604, 0.478, 0.878), "flag": ""},
				{"id": "mana-3", "name": "공명하는\n오벨리스크", "pos": Vector2(960, 850), "color": Color(0.604, 0.478, 0.878), "flag": ""},
				{"id": "mana-4", "name": "아카식\n레코드 코어", "pos": Vector2(520, 850), "color": Color(0.604, 0.478, 0.878), "flag": ""},
			],
		},
		{
			"id": "clockwork", "name": "태엽 라인", "track": "공격속도", "side": "eng",
			"label_pos": Vector2(2200, 128),
			"nodes": [
				{"id": "clockwork-1", "name": "녹슨\n태엽", "pos": Vector2(2200, 190), "color": Color(0.604, 0.627, 0.651), "flag": ""},
				{"id": "clockwork-2", "name": "태엽\n연사포", "pos": Vector2(2420, 190), "color": Color(0.604, 0.627, 0.651), "flag": ""},
				{"id": "clockwork-3", "name": "개틀링\n발리스타", "pos": Vector2(2640, 190), "color": Color(0.604, 0.627, 0.651), "flag": ""},
				{"id": "clockwork-4", "name": "용광로\n발리스타", "pos": Vector2(2860, 290), "color": Color(0.784, 0.588, 0.157), "flag": FLAG_NEW},
				{"id": "clockwork-5", "name": "오메가\n공성 병기", "pos": Vector2(3080, 290), "color": Color(0.604, 0.627, 0.651), "flag": ""},
			],
		},
		{
			"id": "flame-machine", "name": "화염 기계", "track": "공격범위", "side": "eng",
			"label_pos": Vector2(2420, 328),
			"nodes": [
				{"id": "flame-1", "name": "화염\n방사기", "pos": Vector2(2420, 390), "color": Color(0.878, 0.396, 0.227), "flag": ""},
				{"id": "flame-2", "name": "플라즈마\n용광로", "pos": Vector2(2640, 390), "color": Color(0.878, 0.396, 0.227), "flag": ""},
			],
		},
		{
			"id": "vibration", "name": "진동 라인", "track": "공격범위", "side": "eng",
			"label_pos": Vector2(2420, 528),
			"nodes": [
				{"id": "vibration-1", "name": "진동\n박격포", "pos": Vector2(2420, 590), "color": Color(0.604, 0.627, 0.651), "flag": FLAG_NEW},
				{"id": "vibration-2", "name": "중력자\n발사기", "pos": Vector2(2640, 590), "color": Color(0.604, 0.627, 0.651), "flag": FLAG_NEW},
				{"id": "vibration-3", "name": "중력폭격기", "pos": Vector2(2860, 590), "color": Color(0.604, 0.627, 0.651), "flag": FLAG_NEW},
				{"id": "vibration-4", "name": "블랙홀\n포탑", "pos": Vector2(3080, 590), "color": Color(0.604, 0.478, 0.878), "flag": FLAG_NEW},
			],
		},
		{
			"id": "gear", "name": "톱니 라인", "track": "공격범위", "side": "eng",
			"label_pos": Vector2(2420, 728),
			"nodes": [
				{"id": "gear-1", "name": "톱니\n분쇄기", "pos": Vector2(2420, 790), "color": Color(0.604, 0.627, 0.651), "flag": ""},
				{"id": "gear-2", "name": "전도체\n코일", "pos": Vector2(2640, 790), "color": Color(0.788, 0.678, 0.180), "flag": FLAG_NEW},
				{"id": "gear-3", "name": "레일건", "pos": Vector2(2860, 790), "color": Color(0.788, 0.678, 0.180), "flag": FLAG_NEW},
				{"id": "gear-4", "name": "궤도포", "pos": Vector2(3080, 790), "color": Color(0.788, 0.678, 0.180), "flag": FLAG_NEW},
			],
		},
	]


## Extra edges beyond consecutive lane nodes: the 화염 기계 merge
## (플라즈마 용광로 -> 용광로 발리스타). The 태엽 lane's own
## 개틀링 발리스타 -> 용광로 발리스타 edge is a normal consecutive
## edge of the 태엽 lane. Each edge carries its upgrade-box midpoint.
static func merge_edges() -> Array:
	return [
		{"from": "flame-2", "to": "clockwork-4", "mid": Vector2(2750, 340)},
	]


## All nodes flat, keyed by id, each enriched with lane name/track/
## tier/side for the info line. Built once per call (cheap: 34 nodes).
static func nodes_by_id() -> Dictionary:
	var out: Dictionary = {}
	for lane in lanes():
		var tier: int = 0
		for n in lane["nodes"]:
			tier += 1
			var d: Dictionary = (n as Dictionary).duplicate()
			d["lane"] = str(lane["name"])
			d["track"] = str(lane["track"])
			d["tier"] = tier
			d["side"] = str(lane["side"])
			out[str(n["id"])] = d
	return out


## One-line info for a node (hover / click): name, lane, tier, open
## rule, upgrade tracks. Display only — no spending happens.
## NOTE: the view emits the raw lane dict (no "lane"/"tier"/
## "track" keys — those are added by nodes_by_id()), so enrich
## here before reading them; otherwise the lane shows "?" and
## the tier falls back to 1.
static func info_text(node: Dictionary) -> String:
	var full: Dictionary = node
	if not node.has("lane"):
		var found: Variant = nodes_by_id().get(str(node.get("id", "")), null)
		if found is Dictionary:
			full = found
	var flag_note: String = ""
	if str(full.get("flag", "")) == FLAG_PROPOSAL:
		flag_note = " [제안 타워]"
	elif str(full.get("flag", "")) == FLAG_NEW:
		flag_note = " [신규 타워]"
	var single_name: String = str(full.get("name", "?")).replace("\n", " ")
	# nodes_by_id()'s "tier" is the lane POSITION, not the tower's
	# real tier (fire-3 is 4-B, tier 4) — use tier_for() instead.
	var tower_id: String = tower_id_for_lane_node(str(full.get("id", "")))
	var tier: int = tier_for(tower_id) if not tower_id.is_empty() else int(full.get("tier", 1))
	return "%s%s — %s · %d티어\n타워 오픈: 진화석 1개 (스테이지 클리어 시 1개·1회성) · 업그레이드: 파워+ / %s+ / 개체수+ (각 1/3, 금화) · 찍으면 1기 건설 가능" % [
		single_name, flag_note, str(full.get("lane", "?")), tier, str(full.get("track", "?")),
	]


## Passive nodes (2026-12-03, user sketch + all-mob spawn skills):
## two branches above the center 유저 node — 몹 출현 (13
## independent nodes, no chain: S1 per-type x4 + one per stage
## S2..S10) and 생명력 강화 (chain 25 -> 30 -> 40). Source of
## truth for the shape is data/skill_tree.json "passive_nodes"
## (same ids, prereqs, gold costs, effects); this function adds
## the VIEW data only (design position, glyph, pip, color, link).
## Positions are design units on the view's 1800x660 grid
## (SkillTreeView.BASE_SIZE) — redesign 2026-12-03: the 13 spawn
## nodes sit in ONE row at y=70 (135px pitch, x 140..1760) and
## fan down to a "패시브" hub at (880,140); the HP chain hangs
## down the center spine (25 -> 30 -> 40 -> 유저). Spawn links
## go to the hub (user_point (880,140)); only P-HP-25 links up
## to the hub, the rest of the chain links node-to-node. Costs
## are gold (stones stay tower-only — see the JSON notes). Purchase / save lives in GameState
## (can_unlock_passive / unlock_passive, Ch.49) and the lobby
## feeds real states via set_passive_statuses().
static func passive_nodes() -> Array:
	var gold_col := Color(0.910, 0.737, 0.416)
	var hp_col := Color(1.000, 0.365, 0.478)
	return [
		{"id": "P-SPAWN-RABBIT", "passive": true, "name": "토끼 출현", "kind_label": "몹 출현", "glyph": "토", "pip": "+1", "color": gold_col, "pos": Vector2(140, 70), "prereqs": [], "cost_gold": 800, "effect_text": "초원 토끼 출현 — 처치 시 골드 2원", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-MUSHROOM", "passive": true, "name": "버섯 출현", "kind_label": "몹 출현", "glyph": "버", "pip": "+1", "color": gold_col, "pos": Vector2(275, 70), "prereqs": [], "cost_gold": 800, "effect_text": "버섯 처치 시 골드 2원", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-BOAR", "passive": true, "name": "멧돼지 출현", "kind_label": "몹 출현", "glyph": "멧", "pip": "+1", "color": gold_col, "pos": Vector2(410, 70), "prereqs": [], "cost_gold": 800, "effect_text": "멧돼지 처치 시 골드 3원", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-WINGED", "passive": true, "name": "날개달린 버섯", "kind_label": "몹 출현", "glyph": "날", "pip": "+1", "color": gold_col, "pos": Vector2(545, 70), "prereqs": [], "cost_gold": 800, "effect_text": "날개달린 버섯 처치 시 골드 3원", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S2", "passive": true, "name": "2스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "2", "pip": "+1", "color": gold_col, "pos": Vector2(680, 70), "prereqs": [], "cost_gold": 800, "effect_text": "2스테이지 몹 출현 — 늑대, 바위게, 와이번, 하피 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S3", "passive": true, "name": "3스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "3", "pip": "+1", "color": gold_col, "pos": Vector2(815, 70), "prereqs": [], "cost_gold": 1000, "effect_text": "3스테이지 몹 출현 — 거미, 골렘, 가고일, 거신병 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S4", "passive": true, "name": "4스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "4", "pip": "+1", "color": gold_col, "pos": Vector2(950, 70), "prereqs": [], "cost_gold": 1200, "effect_text": "4스테이지 몹 출현 — 도마뱀, 거북이, 유령 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S5", "passive": true, "name": "5스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "5", "pip": "+1", "color": gold_col, "pos": Vector2(1085, 70), "prereqs": [], "cost_gold": 1400, "effect_text": "5스테이지 몹 출현 — 여우, 모래괴물, 전갈, 독수리, 드레이크 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S6", "passive": true, "name": "6스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "6", "pip": "+1", "color": gold_col, "pos": Vector2(1220, 70), "prereqs": [], "cost_gold": 1600, "effect_text": "6스테이지 몹 출현 — 그리핀, 오우거, 수호병, 새끼용, 익룡 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S7", "passive": true, "name": "7스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "7", "pip": "+1", "color": gold_col, "pos": Vector2(1355, 70), "prereqs": [], "cost_gold": 1800, "effect_text": "7스테이지 몹 출현 — 군견, 망치병, 기사, 드론 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S8", "passive": true, "name": "8스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "8", "pip": "+1", "color": gold_col, "pos": Vector2(1490, 70), "prereqs": [], "cost_gold": 2000, "effect_text": "8스테이지 몹 출현 — 눈표범, 매머드, 정령병, 올빼미, 서리요정 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S9", "passive": true, "name": "9스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "9", "pip": "+1", "color": gold_col, "pos": Vector2(1625, 70), "prereqs": [], "cost_gold": 2200, "effect_text": "9스테이지 몹 출현 — 사냥개, 골렘, 사제, 불사조, 성체용 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-SPAWN-S10", "passive": true, "name": "10스테이지 몹 출현", "kind_label": "몹 출현", "glyph": "10", "pip": "+1", "color": gold_col, "pos": Vector2(1760, 70), "prereqs": [], "cost_gold": 2400, "effect_text": "10스테이지 몹 출현 — 사냥개, 거신병, 사제, 가고일, 악마, 드레이크 (처치 시 골드 2~3원)", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-HP-25", "passive": true, "name": "생명력 강화(20 -> 25)", "kind_label": "생명력 강화", "glyph": "생", "icon": "hp-25", "pip": "25", "color": hp_col, "pos": Vector2(880, 230), "prereqs": [], "cost_gold": 1000, "effect_text": "최대 핵 생명 20 → 25", "link_to": "user", "user_point": Vector2(880, 140)},
		{"id": "P-HP-30", "passive": true, "name": "생명력 강화(25 -> 30)", "kind_label": "생명력 강화", "glyph": "생", "icon": "hp-30", "pip": "30", "color": hp_col, "pos": Vector2(880, 290), "prereqs": ["P-HP-25"], "cost_gold": 1500, "effect_text": "최대 핵 생명 25 → 30", "link_to": "P-HP-25", "user_point": Vector2.ZERO},
		{"id": "P-HP-40", "passive": true, "name": "생명력 강화(30 -> 40)", "kind_label": "생명력 강화", "glyph": "생", "icon": "hp-40", "pip": "40", "color": hp_col, "pos": Vector2(880, 350), "prereqs": ["P-HP-30"], "cost_gold": 2000, "effect_text": "최대 핵 생명 30 → 40", "link_to": "P-HP-30", "user_point": Vector2.ZERO},
	]


static func passive_nodes_by_id() -> Dictionary:
	var out: Dictionary = {}
	for n in passive_nodes():
		out[str((n as Dictionary)["id"])] = n
	return out


static func passive_prereqs_for(passive_id: String) -> Array:
	var found: Variant = passive_nodes_by_id().get(passive_id, null)
	if found is Dictionary:
		return (found as Dictionary).get("prereqs", []) as Array
	return []


## One-line info for a passive node (hover / click in the lobby):
## name, kind, gold cost, effect, prereq note.
static func passive_info_text(node: Dictionary) -> String:
	var full: Dictionary = node
	if not node.has("cost_gold"):
		var found: Variant = passive_nodes_by_id().get(str(node.get("id", "")), null)
		if found is Dictionary:
			full = found
	var prereqs: Array = full.get("prereqs", []) as Array
	var prereq_note: String = "선행 조건 없음 — 바로 해금 가능" if prereqs.is_empty() else "선행 조건: %s 해금 필요" % " · ".join(prereqs)
	return "%s — 패시브 스킬 · %s\n비용: %d금화 · 효과: %s · %s" % [
		str(full.get("name", "?")), str(full.get("kind_label", "?")),
		int(full.get("cost_gold", 0)), str(full.get("effect_text", "?")), prereq_note,
	]
