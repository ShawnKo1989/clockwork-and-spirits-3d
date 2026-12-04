#!/usr/bin/env python3
"""Stage-1 no-wave flood simulator (Lucky Defense, 2026-12-02).

Mirrors scripts/battle.gd flood math, NOT the wave model in
sim_balance.py:
  * 800 mobs: S1 wave defs' non-boss ids (185), elite swap every
    12th (i % 12 == 5, when a "-elite" def exists), cycled in order
    up to 800. Bursts of 10 every 0.5 s (20/s, all out in 40 s).
    Ch.87 (2026-12-04, user): +300 mobs on every stage (500 -> 800).
  * progress HP/speed scale: eff_wave = min(1 + prog*9, 3.0),
    hp = 1.09^(eff_wave-1), speed = (1 + (eff_wave-1)*0.045) * 1.2.
  * final boss e-s1-boss-10 last, alone, 3 s after the last burst,
    hp scale capped like the flood (x1.19), full flood speed.
  * lives 20: every leak -1; 20 leaks = lost at once; boss reaching
    the core = instant loss. Clear = boss dead + field empty with
    lives left.
  * split (non-boss only): 2 x e-s1-basic at the parent's distance,
    at the current flood scale.
  * skill upgrades (maxed baseline): power 3 = damage x1.3,
    middle 3 = attack speed x1.3 (clockwork/lightning lanes) or
    range x1.3 (all other lanes); capacity max units T1 3 / T2+ 2.
  * support auras (1-C etc.) buff nearby dealers, as in battle.gd
    _support_multipliers (auraRadius, damageType "none" gate).
  * combat math (dodge/armor/resist/crit/chain/splash/zones/burn/
    slow/stun/defenseDown/curse/summons/maxHpPct/execute/self-accel)
    follows sim_balance.py, which mirrors enemy.gd take_damage.
  * NO actives (removed 2026-12-03): S1 fields never had any, so
    calibration against the pre-removal Godot probe is unaffected.
  * Approximations (same as sim_balance.py): instant hits (the real
    game has no projectile travel time for damage), no lane offsets,
    no choke taper, no per-frame fire cap (the real game fires at
    most once per frame per tower, so the Godot probe is the final
    arbiter and this sim is optimistic at high time_scale).

Usage:
  python3 tools/sim_flood.py [--field KEY ...] [--all] [--seeds N]
      [--no-upgrades] [--json-out PATH]
Run from the project root. Reads data/*.json live.
"""
import argparse
import json
import math
import random
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sim_balance import Data, Mob, Tower, TILE, DT  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
BURST = 10
BURST_INTERVAL = 0.5
TARGET_TOTAL = 800
LIVES = 20
SIM_CAP = 400.0
# Attack-speed middle-track lanes (skill_tree_data.gd): clockwork +
# lightning. Every other lane's middle track is attack_range.
AS_LANES = {"1-A", "2-A", "3-A", "4-I", "5-A",
            "1-F", "3-D", "4-H", "5-E"}
BOSS_ID = "e-s1-boss-10"
# Passive spawn gating (2026-12-03, all-mob spawn skills): these mobs
# only spawn when the matching passive node is unlocked. Bosses are
# never gated. Basic-archetype mobs are never gated (stage filler).
GATED_IDS = {
    "P-SPAWN-RABBIT": {"e-s1-fast"},
    "P-SPAWN-MUSHROOM": {"e-s1-special"},
    "P-SPAWN-BOAR": {"e-s1-tank", "e-s1-tank-elite"},
    # No enemy literally named "winged mushroom" exists; the only
    # flying S1 mob is the meadow wasp — applied here (see report).
    "P-SPAWN-WINGED": {"e-s1-flying", "e-s1-flying-elite"},
}


def max_units(tower_id):
    tier = int(tower_id.split("-")[0]) if tower_id[0].isdigit() else 6
    return 3 if tier <= 1 else 2


# (tower_id, units) — maxed upgrades assumed unless --no-upgrades.
# 2-stone fields = 2 lane-start tower types (1 stone each).
FIELDS = {
    "2B+2L": [("2-B", 2), ("2-L", 2)],
    "1A+2L": [("1-A", 3), ("2-L", 2)],
    "1A+2B": [("1-A", 3), ("2-B", 2)],
    "1D+1F": [("1-D", 3), ("1-F", 3)],
    "1A+1D": [("1-A", 3), ("1-D", 3)],
    "1F+2L": [("1-F", 3), ("2-L", 2)],
    "1H+2L": [("1-H", 3), ("2-L", 2)],
    "2B+2J": [("2-B", 2), ("2-J", 2)],
    "2J+2L": [("2-J", 2), ("2-L", 2)],
    "1A+2J": [("1-A", 3), ("2-J", 2)],
    "1D+2B": [("1-D", 3), ("2-B", 2)],
    "1F+2B": [("1-F", 3), ("2-B", 2)],
    # Reference: 6 lane-start T1 types maxed (18 towers) — far beyond
    # a fresh player; bounds the problem, not a 2-stone field.
    "6xT1": [("1-A", 3), ("1-C", 3), ("1-D", 3),
             ("1-E", 3), ("1-F", 3), ("1-H", 3)],
    # Reference: 3-stone headroom (what the player can field after
    # clearing S1 once and unlocking a 3rd tower).
    "3stone": [("2-B", 2), ("2-L", 2), ("1-A", 3)],
}


def build_flood_queue(data, unlocked_passives=None):
    """(events, total_hp) — mirrors battle.gd _build_flood_queue.
    unlocked_passives: set of P-SPAWN-* node ids the player has;
    None = all unlocked (full mix)."""
    if unlocked_passives is None:
        unlocked_passives = set(GATED_IDS)
    locked = set()
    for node, eids in GATED_IDS.items():
        if node not in unlocked_passives:
            locked |= eids
    ids = []
    for w in data.waves:
        if w["stageId"] != "stage-1":
            continue
        for g in w["spawns"]:
            eid = str(g["enemyId"])
            if not eid or data.enemies[eid].get("isBoss", False):
                continue
            if eid in locked:
                continue
            ids.extend([eid] * int(g["count"]))
    for i in range(len(ids)):
        if i % 12 == 5:
            elite = ids[i] + "-elite"
            if elite in data.enemies:
                ids[i] = elite
    sampled = ids[:]
    while len(sampled) < TARGET_TOTAL:
        sampled.append(ids[len(sampled) % len(ids)])
    sampled = sampled[:TARGET_TOTAL]

    def scale_at(prog):
        eff = min(1.0 + prog * 9.0, 3.0)
        hp = data.scale ** (eff - 1.0)
        spd = (1.0 + (eff - 1.0) * data.speed_per_wave) * 1.2
        return hp, spd

    events = []
    n_bursts = (len(sampled) + BURST - 1) // BURST
    for bi in range(n_bursts):
        group = sampled[bi * BURST:(bi + 1) * BURST]
        for j, eid in enumerate(group):
            idx = bi * BURST + j
            prog = idx / float(max(1, len(sampled)))
            hp_s, spd_s = scale_at(prog)
            events.append({"time": bi * BURST_INTERVAL, "enemyId": eid,
                           "hpScale": hp_s, "speedScale": spd_s,
                           "isBoss": False})
    last_t = (n_bursts - 1) * BURST_INTERVAL
    hp_s, spd_s = scale_at(1.0)
    events.append({"time": last_t + 3.0, "enemyId": BOSS_ID,
                   "hpScale": hp_s, "speedScale": spd_s, "isBoss": True})
    events.sort(key=lambda e: e["time"])
    total_hp = 0.0
    for ev in events:
        e = data.enemies[ev["enemyId"]]
        total_hp += (float(e["hp"]) + float(e.get("shield", 0))) * ev["hpScale"]
    return events, total_hp


def _cell_center(stage, cx, cy):
    return ((cx - stage["cols"] / 2.0 + 0.5) * TILE,
            (cy - stage["rows"] / 2.0 + 0.5) * TILE)


def place_flood_towers(data, field, maxed=True):
    """Greedy max-coverage placement on S1 slot cells (non-path,
    not the core), mirroring the probe's _best_slot: each tower
    covers the most not-yet-covered path cells, ties break toward
    even spacing along the path. Strongest towers first."""
    stage = data.stages["stage-1"]
    cells = stage["paths"][0]["cells"]
    path_set = {(int(c[0]), int(c[1])) for c in cells}
    core = tuple(stage.get("core", [15, 16]))
    # Ch.61: roadbedCells are road, not build spots (battle.gd
    # is_slot_cell) -- without this the sim plants towers on the
    # 3-wide road flanks and overstates coverage on wide-road stages.
    roadbed = {(int(c[0]), int(c[1])) for c in stage.get("roadbedCells", [])}
    buildable = [(x, y) for y in range(stage["rows"])
                 for x in range(stage["cols"])
                 if (x, y) not in path_set and (x, y) != core and (x, y) not in roadbed]
    cell_pos = [_cell_center(stage, int(c[0]), int(c[1])) for c in cells]

    def _dps(entry):
        tid, _n = entry
        t = data.towers[tid]
        dmg = float(t.get("damage", 0)) * (1.3 if maxed else 1.0)
        asp = float(t.get("attackSpeed", 0))
        if maxed and tid in AS_LANES:
            asp *= 1.3
        return dmg * asp

    flat = []
    for tid, n in field:
        flat.extend([(tid, 0)] * n)
    flat.sort(key=_dps, reverse=True)
    towers = []
    used = set()
    covered = set()
    n = len(flat)
    for i, (tid, _enh) in enumerate(flat):
        tdef = data.towers[tid]
        rng_mult = 1.3 if (maxed and tid not in AS_LANES) else 1.0
        range_u = float(tdef.get("range", 3.0)) * TILE * rng_mult
        frac = (i + 0.5) / max(1, n)
        tx, ty = cell_pos[min(int(frac * len(cells)), len(cells) - 1)]
        best, best_key = None, None
        for b in buildable:
            if b in used:
                continue
            bx, by = _cell_center(stage, b[0], b[1])
            new_cover = {j for j, (px, pz) in enumerate(cell_pos)
                         if j not in covered
                         and math.hypot(px - bx, pz - by) <= range_u}
            key = (len(new_cover), -((bx - tx) ** 2 + (by - ty) ** 2))
            if best_key is None or key > best_key:
                best, best_key = b, key
        used.add(best)
        pos = _cell_center(stage, best[0], best[1])
        for j, (px, pz) in enumerate(cell_pos):
            if math.hypot(px - pos[0], pz - pos[1]) <= range_u:
                covered.add(j)
        towers.append(Tower(data, tid, 0, 0, best, pos, range_u))
    for t in towers:
        if str(t.def_.get("damageType", "")) != "none":
            continue
        r = float(t.def_.get("auraRadius", t.def_.get("range", 2.0))) * TILE
        for o in towers:
            if o is t or str(o.def_.get("damageType", "")) == "none":
                continue
            if math.hypot(o.pos[0] - t.pos[0], o.pos[1] - t.pos[1]) <= r:
                o.aura_as += float(t.def_.get("buffAttackSpeed", 0.0))
                o.aura_dmg += float(t.def_.get("buffDamage", 0.0))
    return towers, len(covered), len(cells)


def field_base_dps(data, field, maxed=True):
    total = 0.0
    for tid, n in field:
        t = data.towers[tid]
        dps = float(t.get("damage", 0)) * float(t.get("attackSpeed", 0))
        dps *= 1.0 + float(t.get("critChance", 0.0))
        if maxed:
            dps *= 1.3  # power 3
            if tid in AS_LANES:
                dps *= 1.3  # middle 3 on attack_speed lanes
        total += dps * n
    return total


def simulate_flood(data, field, seed=7, maxed=True, events=None,
                   total_hp=None):
    if events is None:
        events, total_hp = build_flood_queue(data)
    stage = data.stages["stage-1"]
    path_total = len(stage["paths"][0]["cells"]) * TILE
    path_centers = [_cell_center(stage, int(c[0]), int(c[1]))
                    for c in stage["paths"][0]["cells"]]
    towers, covered, n_path = place_flood_towers(data, field, maxed)
    rng = random.Random(seed)
    mobs = []
    spawn_idx = 0
    t = 0.0
    leaks = 0
    kills = 0
    dmg_dealt = 0.0
    boss_killed = False
    boss_spawned = False
    kill_credit = defaultdict(int)
    summon_stats = defaultdict(lambda: {"spawned": 0, "attacks": 0, "dmg": 0})
    lost = False
    lost_reason = ""
    zones = []  # independent zone instances (battle.gd _maybe_spawn_zone)

    def mob_pos(m):
        d = min(max(m.distance, 0.0), m.path_total - 1e-6)
        j = min(int(d / TILE), len(path_centers) - 1)
        if j + 1 >= len(path_centers):
            return path_centers[j]
        f = (d - j * TILE) / TILE
        return (path_centers[j][0] + (path_centers[j + 1][0] - path_centers[j][0]) * f,
                path_centers[j][1] + (path_centers[j + 1][1] - path_centers[j][1]) * f)

    def cur_scale():
        prog = min(spawn_idx / float(max(1, len(events) - 1)), 1.0)
        eff = min(1.0 + prog * 9.0, 3.0)
        return (data.scale ** (eff - 1.0),
                (1.0 + (eff - 1.0) * data.speed_per_wave) * 1.2)

    def maybe_execute(mob, tdef):
        if tdef is None or mob.def_.get("isBoss", False) or not mob.alive:
            return False
        pct = float(tdef.get("executeHpPct", 0.0))
        if pct > 0.0 and mob.hp <= pct / 100.0 * mob.hp_max:
            kill(mob, credit=tdef)
            return True
        return False

    def apply_hit(mob, tdef, base_dmg, chained, allow_dodge=True,
                  apply_status=True, maxhp_bonus=True):
        nonlocal dmg_dealt
        if not mob.alive:
            return 0.0
        d = mob.def_
        if allow_dodge and rng.random() < float(d.get("dodgeChance", 0.0)):
            return 0.0
        if base_dmg <= 0.0:
            if apply_status:
                _apply_status(mob, tdef)
            return 0.0
        dtype = str(tdef.get("damageType", "physical"))
        dmg = base_dmg * (0.5 if chained else 1.0)
        red = float(d.get("armor", 0)) if dtype == "physical" else float(d.get("magicResist", 0))
        dmg = max(1.0, dmg - red)
        frac = {"physical": float(d.get("physicalResist", 0.0)),
                "fire": float(d.get("fireResist", 0.0)),
                "frost": float(d.get("frostResist", 0.0))}.get(dtype, 0.0)
        dmg *= 1.0 - min(max(frac, 0.0), 0.9)
        dmg = max(dmg, 1.0)
        if mob.def_down > 0.0:
            dmg *= 1.25
        if mob.def_down_pct_t > 0.0 and mob.def_down_pct > 0.0:
            dmg *= 1.0 + mob.def_down_pct
        if mob.curse_t > 0.0 and mob.curse_pct > 0.0:
            dmg *= 1.0 + mob.curse_pct
        if rng.random() < float(tdef.get("critChance", 0.0)):
            dmg *= 2.0
        if maxhp_bonus:
            if mob.def_.get("isBoss", False):
                pct = float(tdef.get("bossMaxHpPct",
                                     float(tdef.get("maxHpPct", 0.0)) / 2.0))
            else:
                pct = float(tdef.get("maxHpPct", 0.0))
            if pct > 0.0:
                dmg += mob.hp_max * pct / 100.0
        dealt = min(dmg, mob.shield + mob.hp)
        mob.dmg_taken += dealt
        if mob.shield > 0.0:
            absorbed = min(mob.shield, dmg)
            mob.shield -= absorbed
            dmg -= absorbed
        mob.hp -= dmg
        dmg_dealt += dealt
        if apply_status:
            _apply_status(mob, tdef)
        if mob.hp <= 0.0:
            kill(mob, credit=tdef)
        else:
            maybe_execute(mob, tdef)
        return dealt

    def _apply_status(mob, tdef):
        cr = mob.control_resist()
        fx = tdef.get("statusEffects", [])
        if "burnDps" in tdef:
            dps = float(tdef.get("burnDps"))
            secs = float(tdef.get("burnSeconds", data.burn_seconds))
            mx = int(tdef.get("burnMaxStacks", 1))
            if mob.burn_stacks < mx:
                mob.burn_stacks += 1
                mob.burn_dps += dps
            mob.burn_t = secs
            mob.burn_src = tdef
        elif "burn" in fx:
            mob.burn_t = data.burn_seconds
            mob.burn_dps = data.burn_dps
            mob.burn_stacks = 1
            mob.burn_src = tdef
        if "slowPct" in tdef or "slow" in fx:
            pct = float(tdef.get("slowPct", 50.0)) / 100.0
            secs = float(tdef.get("slowSeconds", data.slow_seconds))
            mob.slow_t = secs * (1.0 - cr)
            mob.slow_pct = pct
        if "stun" in fx or "stunSeconds" in tdef:
            if rng.random() < float(tdef.get("stunChance", 0.15)):
                secs = float(tdef.get("stunSeconds", data.stun_seconds))
                mob.stun_t = secs * (1.0 - cr)
        if "defenseDown" in fx:
            mob.def_down = 3.0
        if "defenseDownPct" in tdef and "auraRadius" not in tdef:
            mob.def_down_pct = float(tdef.get("defenseDownPct", 0.0)) / 100.0
            mob.def_down_pct_t = float(tdef.get("defenseDownSeconds", 3.0))
        if "curseTakenDamageUp" in tdef:
            mob.curse_pct = float(tdef.get("curseTakenDamageUp", 0.0)) / 100.0
            mob.curse_t = float(tdef.get("curseSeconds", 3.0))

    def kill(mob, credit=None):
        nonlocal kills, boss_killed
        if not mob.alive:
            return
        mob.alive = False
        kills += 1
        if credit is not None:
            cid = credit.get("id")
            if cid is not None and "killResourceEvery" in credit:
                kill_credit[cid] += 1
        if mob.def_.get("isBoss", False):
            boss_killed = True
        if "split" in mob.def_.get("traits", []) and not mob.def_.get("isBoss", False):
            hp_s, spd_s = cur_scale()
            for _ in range(2):
                child = Mob(data, "e-s1-basic", 1, 0, hp_s, distance=mob.distance)
                child.path_total = mob.path_total
                child.speed_scale = spd_s
                mobs.append(child)

    while t < SIM_CAP and not lost:
        while spawn_idx < len(events) and events[spawn_idx]["time"] <= t:
            ev = events[spawn_idx]
            m = Mob(data, ev["enemyId"], 1, 0, ev["hpScale"])
            m.path_total = path_total
            m.speed_scale = ev["speedScale"]
            m.spawn_time = ev["time"]
            mobs.append(m)
            if ev["isBoss"]:
                boss_spawned = True
            spawn_idx += 1
        alive = [m for m in mobs if m.alive]
        if spawn_idx >= len(events) and not alive:
            break
        positions = {id(m): mob_pos(m) for m in alive}
        # Towers fire.
        for tw in towers:
            atk = float(tw.def_.get("attackSpeed", 0.0))
            if atk <= 0.0:
                continue
            tw.cooldown -= DT
            if tw.cooldown > 0.0:
                continue
            tags = tw.def_.get("tags", [])
            can_fly = not ("melee" in tags or "ground" in tags)
            best, best_prog = None, -1.0
            for m in alive:
                if m.def_.get("flying", False) and not can_fly:
                    continue
                if m.def_.get("stealth", False) and (t % 6.0) < 2.0:
                    continue
                px, pz = positions[id(m)]
                if math.hypot(px - tw.pos[0], pz - tw.pos[1]) > tw.range_u:
                    continue
                if m.distance > best_prog:
                    best, best_prog = m, m.distance
            if best is None:
                continue
            as_skill = 1.3 if (maxed and tw.def_["id"] in AS_LANES) else 1.0
            spd_mul = tw.aura_as * as_skill * (1.0 + tw.accel)
            tw.cooldown = 1.0 / (atk * spd_mul)
            dmg_mult = tw.aura_dmg * (1.3 if maxed else 1.0)
            base_dmg = float(tw.def_.get("damage", 0)) * dmg_mult
            chain = int(tw.def_.get("chainTargets", 0))
            if chain > 0:
                hits = [best]
                cands = []
                for m in alive:
                    if m is best:
                        continue
                    if m.def_.get("flying", False) and not can_fly:
                        continue
                    if m.def_.get("stealth", False) and (t % 6.0) < 2.0:
                        continue
                    px, pz = positions[id(m)]
                    if math.hypot(px - tw.pos[0], pz - tw.pos[1]) <= tw.range_u:
                        cands.append((math.hypot(px - tw.pos[0], pz - tw.pos[1]), m))
                cands.sort(key=lambda cm: cm[0])
                hits += [m for _, m in cands[:chain - 1]]
                for i, h in enumerate(hits):
                    apply_hit(h, tw.def_, base_dmg, chained=(i > 0))
            else:
                apply_hit(best, tw.def_, base_dmg, False)
            if "selfAccelPct" in tw.def_:
                tw.accel = min(tw.accel + float(tw.def_.get("selfAccelPct", 0.0)) / 100.0,
                               float(tw.def_.get("selfAccelMax", 0.0)) / 100.0)
            if "zoneDps" in tw.def_:
                # battle.gd _maybe_spawn_zone: EVERY attack spawns an
                # INDEPENDENT zone instance (no cap, zoneMaxStacks is
                # unenforced); zone dps is the RAW def value (no skill
                # or aura multiplier), ticked by _tick_zones.
                zones.append({"pos": positions[id(best)],
                              "until": t + float(tw.def_.get("zoneSeconds", 0.0)),
                              "dps": float(tw.def_.get("zoneDps", 0.0)),
                              "radius": float(tw.def_.get("zoneRadius", 0.0)) * TILE,
                              "slow_pct": float(tw.def_.get("slowPct", 0.0)) / 100.0,
                              "slow_secs": float(tw.def_.get("slowSeconds", 2.0))})
            if "splashRadius" in tw.def_ and base_dmg > 0.0:
                sr = float(tw.def_.get("splashRadius", 0.0)) * TILE
                if sr > 0.0:
                    bx, bz = positions[id(best)]
                    for m in alive:
                        if m is best or not m.alive:
                            continue
                        if m.def_.get("flying", False):
                            continue
                        px, pz = positions[id(m)]
                        dist = math.hypot(px - bx, pz - bz)
                        if dist <= sr:
                            fall = 1.0 - 0.5 * (dist / sr)
                            # battle.gd _fire_splash calls take_damage
                            # with the tower def, so splash victims DO
                            # get the tower's status effects (burn etc.).
                            apply_hit(m, tw.def_, base_dmg * fall, False,
                                      allow_dodge=False, apply_status=True,
                                      maxhp_bonus=False)
        # Summons (3-F/4-F auto, cooldown-driven).
        for tw in towers:
            if "summonDamage" not in tw.def_:
                continue
            smax = int(tw.def_.get("summonMax", 2))
            sdur = float(tw.def_.get("summonDurationSeconds", 6.0))
            scd = float(tw.def_.get("summonCooldownSeconds", 12.0))
            tw.minions = [mn for mn in tw.minions if mn["until"] > t]
            if len(tw.minions) < smax and t >= tw.next_spawn:
                for _ in range(smax - len(tw.minions)):
                    tw.minions.append({"until": t + sdur, "next_atk": t})
                    summon_stats[tw.def_["id"]]["spawned"] += 1
                tw.next_spawn = t + scd
            if not tw.minions or not alive:
                continue
            tags = tw.def_.get("tags", [])
            can_fly = not ("melee" in tags or "ground" in tags)
            sdmg_mult = tw.aura_dmg * (1.3 if maxed else 1.0)
            sdef = {"id": tw.def_["id"],
                    "damageType": str(tw.def_.get("damageType", "physical")),
                    "critChance": float(tw.def_.get("critChance", 0.0)),
                    "statusEffects": []}
            for mn in tw.minions:
                if mn["next_atk"] > t:
                    continue
                best, best_prog = None, -1.0
                for m in alive:
                    if not m.alive:
                        continue
                    if m.def_.get("flying", False) and not can_fly:
                        continue
                    if m.def_.get("stealth", False) and (t % 6.0) < 2.0:
                        continue
                    if m.distance > best_prog:
                        best, best_prog = m, m.distance
                if best is None:
                    mn["next_atk"] = t + 0.5
                    continue
                dealt = apply_hit(best, sdef,
                                  float(tw.def_.get("summonDamage", 0.0)) * sdmg_mult,
                                  False)
                summon_stats[tw.def_["id"]]["attacks"] += 1
                summon_stats[tw.def_["id"]]["dmg"] += dealt
                mn["next_atk"] = t + 1.0
        # Aura defense-down.
        for tw in towers:
            if "auraRadius" not in tw.def_ or "defenseDownPct" not in tw.def_:
                continue
            tags = tw.def_.get("tags", [])
            can_fly = not ("melee" in tags or "ground" in tags)
            ar = float(tw.def_.get("auraRadius", 0.0)) * TILE
            pct = float(tw.def_.get("defenseDownPct", 0.0)) / 100.0
            secs = float(tw.def_.get("defenseDownSeconds", 3.0))
            for m in alive:
                if m.def_.get("flying", False) and not can_fly:
                    continue
                px, pz = positions[id(m)]
                if math.hypot(px - tw.pos[0], pz - tw.pos[1]) <= ar:
                    m.def_down_pct = pct
                    m.def_down_pct_t = secs
        # Zone ticks (battle.gd _tick_zones): every live zone instance
        # damages every ground mob inside it (direct HP damage, no
        # dodge/armor); zones with slowPct also re-apply slow.
        zones = [z for z in zones if t < z["until"]]
        if zones:
            for m in list(mobs):
                if not m.alive or m.def_.get("flying", False):
                    continue
                if id(m) not in positions:
                    continue
                px, pz = positions[id(m)]
                for z in zones:
                    if not m.alive:
                        break
                    if math.hypot(px - z["pos"][0], pz - z["pos"][1]) > z["radius"]:
                        continue
                    m.hp -= z["dps"] * DT
                    dmg_dealt += z["dps"] * DT
                    if z["slow_pct"] > 0.0:
                        cr = m.control_resist()
                        m.slow_t = z["slow_secs"] * (1.0 - cr)
                        m.slow_pct = z["slow_pct"]
                    if m.hp <= 0.0:
                        kill(m, credit=None)
        # Mobs step.
        heal_rate = sum(float(m.def_.get("healPerSec", 0.0)) for m in alive)
        for m in list(mobs):
            if not m.alive:
                continue
            if m.burn_t > 0.0:
                m.burn_t -= DT
                m.hp -= m.burn_dps * DT
                dmg_dealt += m.burn_dps * DT
                if m.burn_t <= 0.0:
                    m.burn_dps = 0.0
                    m.burn_stacks = 0
                if m.hp <= 0.0:
                    kill(m, credit=m.burn_src)
                    continue
                maybe_execute(m, m.burn_src)
                if not m.alive:
                    continue
            if m.slow_t > 0.0:
                m.slow_t -= DT
            if m.stun_t > 0.0:
                m.stun_t -= DT
            if m.def_down > 0.0:
                m.def_down -= DT
            if m.curse_t > 0.0:
                m.curse_t -= DT
                if m.curse_t <= 0.0:
                    m.curse_pct = 0.0
            if m.def_down_pct_t > 0.0:
                m.def_down_pct_t -= DT
                if m.def_down_pct_t <= 0.0:
                    m.def_down_pct = 0.0
            regen = float(m.def_.get("regenPerSec", 0.0))
            if regen > 0.0:
                m.hp = min(m.hp_max, m.hp + regen * m.max_hp * DT)
            if heal_rate > 0.0:
                m.hp = min(m.hp_max, m.hp + heal_rate * DT)
            m.distance += m.speed_now() * DT
            if m.distance >= m.path_total:
                m.alive = False
                leaks += 1
                if m.def_.get("isBoss", False):
                    lost = True
                    lost_reason = "boss leaked"
                    break
                if leaks >= LIVES:
                    lost = True
                    lost_reason = "20 leaks"
                    break
        t += DT
    alive_end = [m for m in mobs if m.alive]
    cleared = (spawn_idx >= len(events) and not alive_end and not lost
               and boss_killed and leaks < LIVES)
    boss_mob = next((m for m in mobs if m.def_.get("isBoss", False)), None)
    return {
        "boss_hp_left": (round(boss_mob.hp + boss_mob.shield)
                         if boss_mob is not None and not boss_killed else 0),
        "boss_dmg_taken": (round(boss_mob.dmg_taken)
                           if boss_mob is not None else 0),
        "field": None, "seed": seed, "maxed": maxed,
        "total_hp": round(total_hp), "kills": kills, "leaks": leaks,
        "lives_left": max(0, LIVES - leaks),
        "boss_killed": boss_killed, "boss_spawned": boss_spawned,
        "remaining": len(alive_end),
        "clear_time": round(t, 1) if not alive_end and not lost else None,
        "cleared": cleared, "lost_reason": lost_reason,
        "dmg_dealt": round(dmg_dealt),
        "field_dps": round(field_base_dps(data, field, maxed)),
        "towers": sum(n for _tid, n in field),
        "coverage": f"{covered}/{n_path}",
    }


def main():
    ap = argparse.ArgumentParser(description="Stage-1 flood balance simulation")
    ap.add_argument("--field", nargs="*", default=[])
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--seeds", type=int, default=1)
    ap.add_argument("--no-upgrades", action="store_true",
                    help="zero upgrades (power/middle 0) instead of maxed")
    ap.add_argument("--no-passives", action="store_true",
                    help="fresh player: no P-SPAWN-* passives unlocked")
    ap.add_argument("--json-out", default=None)
    args = ap.parse_args()
    data = Data()
    events, total_hp = build_flood_queue(
        data, None if not args.no_passives else set())
    from collections import Counter
    mix = Counter(ev["enemyId"] for ev in events)
    print(f"flood: {len(events)} spawns (800 mobs + boss), totalHP={total_hp:,.0f}")
    print(f"  mix: {dict(sorted(mix.items()))}")
    keys = list(FIELDS) if args.all else (args.field or ["2B+2L", "1A+2L", "6xT1"])
    out = {"total_hp": round(total_hp), "mix": dict(mix), "sims": []}
    for key in keys:
        field = FIELDS[key]
        for seed in range(1, args.seeds + 1):
            r = simulate_flood(data, field, seed=seed,
                               maxed=not args.no_upgrades,
                               events=events, total_hp=total_hp)
            r["field"] = key
            out["sims"].append(r)
            verdict = "CLEAR" if r["cleared"] else ("LOST-" + r["lost_reason"] if r["lost_reason"] else "FAILED")
            print(f"SIM {key} seed={seed} maxed={r['maxed']}: fieldDPS={r['field_dps']} "
                  f"towers={r['towers']} cover={r['coverage']} kills={r['kills']} "
                  f"leaks={r['leaks']} lives={r['lives_left']} boss={r['boss_killed']} "
                  f"bossHpLeft={r['boss_hp_left']} bossDmg={r['boss_dmg_taken']:,} "
                  f"clear_t={r['clear_time']} dmg={r['dmg_dealt']:,} {verdict}")
    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8") as f:
            json.dump(out, f, indent=1)
        print("wrote", args.json_out)


if __name__ == "__main__":
    main()
