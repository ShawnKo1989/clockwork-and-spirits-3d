#!/usr/bin/env python3
"""Headless DPS-vs-HP balance simulation for 태엽과 정령 (Clockwork and Spirits).

Mirrors the real combat math in scripts/battle.gd + scripts/enemy.gd:
  * effective HP = (hp + shield) * enemyHpScalePerWave^(wave-1), wave_index
    is PER-STAGE (battle.gd _spawn_enemy). Speed = moveSpeed * TILE(2.0)
    * (1 + (wave-1) * enemySpeedScalePerWave).
  * damage pipeline (enemy.gd take_damage): dodge roll -> flat reduction
    (armor physical / magicResist otherwise, min 1) -> fractional element
    resist -> defenseDown x1.25 -> crit x2 -> shield first, then HP.
  * burn 3 dps / 3 s, slow 2 s at factor 1 - 0.5*(1-slowResist),
    stun 1 s on stunChance, defenseDown 3 s (x1.25).
  * regen = regenPerSec * max_hp / s; heal aura = sum(healPerSec) flat HP/s
    to all allies (negligible by design, still modeled).
  * targeting: furthest-along-path mob in range; melee/ground towers skip
    flying; stealthed mobs untargetable while wave_time % 6 < 2.
  * chain lightning hits chainTargets TOTAL (primary + nearest others,
    chained at 50%). Support auras (1-C/2-G/3-E/5-D/6-D) buff nearby
    dealers. Split trait spawns 2 x e-s1-basic on death (non-boss only).
  * multi-entrance: wave split 60:40 (2 paths) / 50:30:20 (3 paths) /
    40:30:20:10 (4) / 30:25:20:15:10 (5) / 25:20:20:15:10:10 (6+),
    same table as battle.gd _split_spawn_count; secondary entrances
    start 2.5 s late; boss always main entrance.
  * whole-field actives (6-A 1200 spark, 6-B 1600 fire + burn 20x5s,
    6-C freeze 3 s + slow 8 s, 6-D AS x2 10 s, H-3 1400 fire) fire at
    t=10 s and again on cooldown. 6-A dummy towers are EXCLUDED
    (headroom, not baseline). H-1/H-2/H-4 actives excluded (bench /
    charm / pushback all help the player; conservative to omit).
  * Phase 2 mechanics (patch-plan §2-4/§3-2/§4-3; all gated on the
    tower/enemy field being present -- absent field = old behavior):
    splash (linear 100%->50% falloff, no dodge, ground only), ground
    zones (refresh on attack, no dodge, ground only, per-mob cap =
    max zoneMaxStacks of overlapping zones), summons (burst-fill to
    summonMax on cooldown, 1.0/s, summonDamage through take_damage),
    curse (taken damage x(1+curseTakenDamageUp), refresh), per-tower
    defenseDownPct (x(1+pct); auraRadius = aura on all mobs in radius,
    else on hit), per-tower burn/slow/stun (stack cap = refresh-only
    at cap; slow strength slowPct mitigated by slowResist;
    controlResist scales stun/freeze/slow durations), max-HP%
    bonus damage (boss uses bossMaxHpPct else maxHpPct/2), execute
    (non-boss HP <= executeHpPct x max HP = instant kill), self-accel
    (+selfAccelPct per shot, cap +selfAccelMax, reset each wave),
    time stop (6-E active: enemy movement frozen timeStopSeconds),
    slow aura (6-E: move speed x(1-slowAuraPct) in slowAuraRadius),
    kill resources (H-1: floor(credited kills / killResourceEvery) x
    killResourceAmount, reported only -- NOT added to economy),
    resourcePerWave reported only. H-4 pushback is NOT modeled
    (pushbackResist read but unused -- sim has no pushback).
    Approximations are marked PHASE2-APPROX in comments below.
  * NO tier-upgrade merchant levels: the simulation baseline assumes
    zero upgrades (balance must be winnable without any purchase).

Fields are realistic per-stage fields from the campaign pacing
(S1-3: T1-T3, S4-5: T4-based, S6-7: T5-based, S8-10: T6-based),
with enhancement levels budgeted from boss Enhancement Stones
(mid boss 1, final boss 2 per stage; see FIELDS notes).

Usage:
  python3 tools/sim_balance.py [--scale X] [--waves PATH]
      [--table] [--sim STAGE:WAVE ...] [--margin STAGE:WAVE ...]
      [--seeds N] [--json-out PATH]
Run from the project root. Reads data/*.json live.
"""
import argparse
import json
import math
import random
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TILE = 2.0
DT = 0.1
SIM_CAP = 400.0
SECONDARY_DELAY = 2.5


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


class Data:
    def __init__(self, scale=None, waves_path=None):
        self.balance = load_json(ROOT / "data" / "balance.json")
        self.enemies = {e["id"]: e for e in load_json(ROOT / "data" / "enemies.json")["enemies"]}
        self.stages = {s["id"]: s for s in load_json(ROOT / "data" / "stages.json")["stages"]}
        self.towers = {t["id"]: t for t in load_json(ROOT / "data" / "towers.json")["towers"]}
        self.waves = load_json(waves_path or (ROOT / "data" / "waves.json"))["waves"]
        self.scale = float(scale if scale is not None else self.balance["enemyHpScalePerWave"])
        self.speed_per_wave = float(self.balance.get("enemySpeedScalePerWave", 0.045))
        self.burn_dps = float(self.balance.get("burnDps", 3.0))
        self.burn_seconds = float(self.balance.get("burnSeconds", 3.0))
        self.slow_seconds = float(self.balance.get("slowSeconds", 2.0))
        self.stun_seconds = float(self.balance.get("stunSeconds", 1.0))

    def eff_hp(self, enemy_id, wave):
        e = self.enemies[enemy_id]
        return (float(e["hp"]) + float(e.get("shield", 0))) * self.scale ** (wave - 1)

    def wave_total(self, stage_id, wave):
        total = 0.0
        breakdown = defaultdict(float)
        for w in self.waves:
            if w["stageId"] == stage_id and w["waveIndex"] == wave:
                for s in w["spawns"]:
                    h = self.eff_hp(s["enemyId"], wave) * int(s["count"])
                    total += h
                    breakdown[s["enemyId"]] += h
        return total, dict(breakdown)

    def wave_base_total(self, stage_id, wave):
        """Unscaled (hp+shield) sum -- scale-independent composition size."""
        total = 0.0
        for w in self.waves:
            if w["stageId"] == stage_id and w["waveIndex"] == wave:
                for s in w["spawns"]:
                    e = self.enemies[s["enemyId"]]
                    total += (float(e["hp"]) + float(e.get("shield", 0))) * int(s["count"])
        return total


# ---------------------------------------------------------------- fields
# (tower_id, enhance_level). Stone budgets: cumulative boss stones
# (mid 1, final 2 per stage) -- S1:3, S2:7, S3:11, S4:16, S5:19 (by W17),
# S6:24 (by W20), S7:36, S8:43, S9:50, S10:55 (by W30). Enhance totals
# below never exceed the stones available at that point. No merchant
# tier-upgrades (zero-upgrade baseline).
FIELDS = {
    # S1 W10: user cleared S1 -- calibration anchor (must CLEAR).
    "stage-1:10": [("2-A", 1), ("2-B", 0), ("2-D", 0), ("2-F", 0), ("2-I", 0),
                   ("2-C", 0), ("3-A", 1), ("3-B", 0), ("1-A", 0), ("1-B", 0),
                   ("1-D", 0), ("1-E", 0), ("1-F", 0), ("1-C", 0)],
    # S2: user reached tier 3 during S1, so a S2-final field has T3s.
    "stage-2:15": [("3-A", 1), ("3-B", 1), ("3-C", 0), ("2-A", 1), ("2-B", 0),
                   ("2-D", 0), ("2-F", 0), ("2-I", 0), ("2-C", 0), ("2-G", 0)],
    # S3: one T4 fused by W15 (stones: 4 of 9 available).
    "stage-3:15": [("4-A", 2), ("3-A", 1), ("3-B", 1), ("3-C", 0), ("3-D", 0),
                   ("3-F", 0), ("2-A", 0), ("2-B", 0), ("2-D", 0), ("2-G", 0)],
    "stage-4:20": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-E", 2),
                   ("4-F", 2), ("3-A", 1), ("3-B", 1), ("3-C", 1), ("3-D", 1),
                   ("2-A", 0), ("2-G", 0)],
    "stage-5:16": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-E", 2),
                   ("4-F", 2), ("4-A", 2), ("4-B", 2), ("5-A", 1), ("5-B", 1),
                   ("3-A", 0), ("3-B", 0)],
    "stage-5:17": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-E", 2),
                   ("4-F", 2), ("4-A", 2), ("4-B", 2), ("5-A", 1), ("5-B", 1),
                   ("3-A", 0), ("3-B", 0)],
    "stage-5:18": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-E", 2),
                   ("4-F", 2), ("4-A", 2), ("4-B", 2), ("5-A", 1), ("5-B", 1),
                   ("3-A", 0), ("3-B", 0)],
    "stage-5:19": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-E", 2),
                   ("4-F", 2), ("4-A", 2), ("4-B", 2), ("5-A", 1), ("5-B", 1),
                   ("3-A", 0), ("3-B", 0)],
    "stage-5:20": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-E", 2),
                   ("4-F", 2), ("4-A", 2), ("4-B", 2), ("5-A", 1), ("5-B", 1),
                   ("3-A", 0), ("3-B", 0)],
    # S5 strong field: same tower count, two T5s (fused during S5).
    "stage-5:17s": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-F", 2),
                    ("4-A", 2), ("5-A", 2), ("5-B", 2), ("5-A", 1), ("5-B", 1),
                    ("3-A", 1), ("3-B", 1)],
    "stage-5:18s": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-F", 2),
                    ("4-A", 2), ("5-A", 2), ("5-B", 2), ("5-A", 1), ("5-B", 1),
                    ("3-A", 1), ("3-B", 1)],
    "stage-5:19s": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-F", 2),
                    ("4-A", 2), ("5-A", 2), ("5-B", 2), ("5-A", 1), ("5-B", 1),
                    ("3-A", 1), ("3-B", 1)],
    "stage-5:20s": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-F", 2),
                    ("4-A", 2), ("5-A", 2), ("5-B", 2), ("5-A", 1), ("5-B", 1),
                    ("3-A", 1), ("3-B", 1)],
    "stage-6:1": [("4-A", 2), ("4-B", 2), ("4-C", 2), ("4-D", 2), ("4-E", 2),
                  ("4-F", 2), ("4-A", 2), ("4-B", 2), ("5-A", 1), ("5-B", 1),
                  ("3-A", 0), ("3-B", 0)],
    "stage-6:20": [("5-A", 3), ("5-B", 3), ("5-C", 3), ("5-A", 3), ("5-B", 3),
                   ("5-C", 3), ("4-A", 1), ("4-B", 1), ("4-C", 1), ("4-D", 1),
                   ("3-A", 0), ("3-B", 0), ("3-C", 0)],
    "stage-6:25": [("5-A", 3), ("5-B", 3), ("5-C", 3), ("5-A", 3), ("5-B", 3),
                   ("5-C", 3), ("4-A", 1), ("4-B", 1), ("4-C", 1), ("4-D", 1),
                   ("3-A", 0), ("3-B", 0), ("3-C", 0)],
    "stage-7:25": [("5-A", 3), ("5-B", 3), ("5-C", 3), ("5-A", 3), ("5-B", 3),
                   ("5-C", 3), ("5-A", 3), ("5-B", 3), ("4-A", 2), ("4-B", 2),
                   ("4-C", 2), ("4-D", 2)],
    "stage-8:30": [("6-A", 4), ("6-B", 4), ("6-C", 4), ("6-D", 0),
                   ("5-A", 3), ("5-B", 3), ("5-C", 3), ("5-A", 3), ("5-B", 3),
                   ("5-C", 3), ("5-A", 3), ("5-B", 3), ("4-A", 1), ("4-D", 1)],
    "stage-9:30": [("6-A", 4), ("6-B", 4), ("6-C", 4), ("6-D", 0), ("H-1", 4),
                   ("H-3", 4), ("5-A", 3), ("5-B", 3), ("5-C", 3), ("5-A", 3),
                   ("5-B", 3), ("5-C", 3), ("4-A", 1), ("4-D", 1)],
    "stage-10:30": [("6-A", 5), ("6-B", 5), ("6-C", 5), ("6-D", 0), ("H-1", 5),
                    ("H-2", 5), ("H-3", 5), ("H-4", 5), ("5-A", 3), ("5-B", 3),
                    ("5-C", 3), ("5-A", 3), ("5-B", 3), ("5-C", 3), ("4-A", 0),
                    ("4-D", 0)],
    "stage-10:30m": [("6-A", 3), ("6-B", 3), ("6-C", 3), ("6-D", 0),
                     ("5-A", 2), ("5-B", 2), ("5-C", 2), ("5-A", 2), ("5-B", 2),
                     ("5-C", 2), ("4-A", 0), ("4-D", 0)],
}


def field_raw_dps(data, field):
    total = 0.0
    for tid, enh in field:
        t = data.towers[tid]
        dps = float(t.get("damage", 0)) * float(t.get("attackSpeed", 0))
        dps *= 1.0 + float(t.get("critChance", 0.0))  # expected crit
        dps *= 1.0 + 0.10 * enh
        total += dps
    return total


# ---------------------------------------------------------------- spawns
# Same split table as battle.gd _split_spawn_count (2026-12-03:
# 4-6 entrances added for the new stages 2-10 maps).
def split_count(count, n_paths):
    ratios = [0.6, 0.4]
    if n_paths == 3:
        ratios = [0.5, 0.3, 0.2]
    elif n_paths == 4:
        ratios = [0.4, 0.3, 0.2, 0.1]
    elif n_paths == 5:
        ratios = [0.3, 0.25, 0.2, 0.15, 0.1]
    elif n_paths >= 6:
        ratios = [0.25, 0.2, 0.2, 0.15, 0.1, 0.1]
    while len(ratios) < n_paths:
        ratios.append(0.1)
    shares, assigned = [], 0
    for i in range(n_paths):
        s = int(round(count * ratios[i])) if i < n_paths - 1 else count - assigned
        shares.append(s)
        assigned += s
    if count >= n_paths:
        for i in range(n_paths):
            if shares[i] == 0:
                big = max(range(n_paths), key=lambda j: shares[j])
                shares[big] -= 1
                shares[i] = 1
    return shares


def build_spawns(data, stage_id, wave):
    stage = data.stages[stage_id]
    n_paths = max(1, len(stage.get("paths", [1])))
    events = []
    for w in data.waves:
        if w["stageId"] == stage_id and w["waveIndex"] == wave:
            for g in w["spawns"]:
                delay, interval = float(g.get("delay", 0.0)), float(g.get("interval", 1.0))
                eid, count = str(g["enemyId"]), int(g["count"])
                is_boss = bool(data.enemies[eid].get("isBoss", False))
                if n_paths <= 1 or is_boss:
                    for i in range(count):
                        events.append({"time": delay + i * interval, "enemyId": eid, "pathIdx": 0})
                else:
                    for pi, share in enumerate(split_count(count, n_paths)):
                        pd = delay + (0.0 if pi == 0 else SECONDARY_DELAY)
                        for i in range(share):
                            events.append({"time": pd + i * interval, "enemyId": eid, "pathIdx": pi})
    events.sort(key=lambda e: e["time"])
    return events


# ---------------------------------------------------------------- sim
class Mob:
    __slots__ = ("def_", "path_idx", "distance", "path_total", "max_hp", "hp_max",
                 "hp", "shield", "spawn_time", "burn_t", "burn_dps", "slow_t",
                 "stun_t", "def_down", "alive", "leaked", "speed_scale",
                 "dmg_taken", "leak_time",
                 # Phase 2 state (defaults = pre-Phase-2 behavior).
                 "burn_stacks", "burn_src", "slow_pct",
                 "curse_t", "curse_pct", "def_down_pct", "def_down_pct_t")

    def __init__(self, data, enemy_id, wave, path_idx, hp_mult, distance=0.0):
        e = data.enemies[enemy_id]
        self.def_ = e
        self.path_idx = path_idx
        self.distance = distance
        self.path_total = 0.0  # set by caller
        self.max_hp = (float(e["hp"]) + float(e.get("shield", 0))) * data.scale ** (wave - 1) * hp_mult
        self.hp_max = float(e["hp"]) * data.scale ** (wave - 1) * hp_mult
        # shield scales with the same factor (enemy.gd setup).
        self.shield = float(e.get("shield", 0)) * data.scale ** (wave - 1) * hp_mult
        self.hp = self.hp_max
        self.spawn_time = 0.0
        self.burn_t = 0.0
        self.burn_dps = 0.0
        self.slow_t = 0.0
        self.stun_t = 0.0
        self.def_down = 0.0
        self.alive = True
        self.leaked = False
        self.speed_scale = 1.0 + (wave - 1) * data.speed_per_wave
        self.dmg_taken = 0.0
        self.leak_time = None
        self.burn_stacks = 0
        self.burn_src = None  # tower def dict that applied the burn (kill credit)
        self.slow_pct = 0.5  # pre-Phase-2 global slow strength (balance.json slowFactor)
        self.curse_t = 0.0
        self.curse_pct = 0.0
        self.def_down_pct = 0.0
        self.def_down_pct_t = 0.0

    def control_resist(self):
        return float(self.def_.get("controlResist", 0.0))

    def speed_now(self):
        s = float(self.def_.get("moveSpeed", 1.0)) * TILE * self.speed_scale
        if self.slow_t > 0.0:
            # Phase 2: slow strength is per-tower slowPct (default 0.5),
            # mitigated by slowResist exactly as before.
            s *= 1.0 - self.slow_pct * (1.0 - float(self.def_.get("slowResist", 0.0)))
        if self.stun_t > 0.0:
            s = 0.0
        return s


class Tower:
    __slots__ = ("def_", "enhance", "path_idx", "cell", "pos", "range_u",
                 "cooldown", "aura_as", "aura_dmg",
                 # Phase 2 state.
                 "accel", "zone_pos", "zone_until", "zone_dps",
                 "zone_radius", "zone_max_stacks", "minions", "next_spawn")

    def __init__(self, data, tower_id, enhance, path_idx, cell, pos, range_u):
        self.def_ = data.towers[tower_id]
        self.enhance = enhance
        self.path_idx = path_idx
        self.cell = cell
        self.pos = pos  # (x, z) world units
        self.range_u = range_u
        self.cooldown = 0.0
        self.aura_as = 1.0
        self.aura_dmg = 1.0
        self.accel = 0.0  # self-accel bonus (fraction), reset each wave
        self.zone_pos = None  # (x, z) of this tower's ground zone, if any
        self.zone_until = -1.0
        self.zone_dps = 0.0
        self.zone_radius = 0.0
        self.zone_max_stacks = 0  # 0 = uncapped
        self.minions = []  # [{"until": float, "next_atk": float}]
        self.next_spawn = 0.0


def _cell_center(stage, cx, cy):
    return ((cx - stage["cols"] / 2.0 + 0.5) * TILE,
            (cy - stage["rows"] / 2.0 + 0.5) * TILE)


def place_towers(data, stage_id, field, hp_share):
    """Greedy max-coverage placement: each tower goes on the buildable
    cell covering the most not-yet-covered path cells of its entrance
    (ties break toward even spacing). Models a competent player placing
    at bends, where one tower covers two parallel path runs."""
    stage = data.stages[stage_id]
    paths = stage["paths"]
    path_cells = set()
    for p in paths:
        for c in p["cells"]:
            path_cells.add((int(c[0]), int(c[1])))
    buildable = [(x, y) for y in range(stage["rows"]) for x in range(stage["cols"])
                 if (x, y) not in path_cells]
    # tower counts per entrance, proportional to HP share (min 1 where mobs go)
    n = len(field)
    counts = []
    for pi in range(len(paths)):
        c = int(round(n * hp_share[pi])) if hp_share[pi] > 0 else 0
        counts.append(max(1, c) if hp_share[pi] > 0 else 0)
    while sum(counts) > n:
        pi = max(range(len(counts)), key=lambda i: counts[i])
        if counts[pi] > 1:
            counts[pi] -= 1
        else:
            break
    while sum(counts) < n:
        pi = max(range(len(counts)), key=lambda i: hp_share[i])
        counts[pi] += 1
    # Strength-balanced assignment: a real player puts strong towers on
    # EVERY entrance, not all T5s on main and T3s on secondary. Sort the
    # field by DPS desc and deal towers to the entrance furthest below
    # its target share.
    def _dps(entry):
        tid, enh = entry
        t = data.towers[tid]
        return float(t.get("damage", 0)) * float(t.get("attackSpeed", 0)) * (1.0 + 0.10 * enh)
    ordered = sorted(field, key=_dps, reverse=True)
    per_path = [[] for _ in paths]
    for entry in ordered:
        pi = min((j for j in range(len(paths)) if counts[j] > 0),
                 key=lambda j: len(per_path[j]) / counts[j])
        per_path[pi].append(entry)
    towers = []
    used = set()
    s5_flat = 0.85 if stage_id == "stage-5" else 1.0  # S5 flat range -15%
    for pi, cnt in enumerate(counts):
        if cnt == 0:
            continue
        cells = paths[pi]["cells"]
        cell_pos = [_cell_center(stage, int(c[0]), int(c[1])) for c in cells]
        covered = set()
        for i in range(cnt):
            tid, enh = per_path[pi][i]
            tdef = data.towers[tid]
            range_u = float(tdef.get("range", 3.0)) * TILE * s5_flat
            # target fraction position (tie-break toward even spacing)
            frac = (i + 0.5) / cnt
            tx, ty = cell_pos[min(int(frac * len(cells)), len(cells) - 1)]
            best, best_key = None, None
            for b in buildable:
                if b in used:
                    continue
                bx, by = _cell_center(stage, b[0], b[1])
                new_cover = {j for j, (px, pz) in enumerate(cell_pos)
                             if j not in covered and math.hypot(px - bx, pz - by) <= range_u}
                # maximize new coverage, then closeness to target fraction
                key = (len(new_cover), -((bx - tx) ** 2 + (by - ty) ** 2))
                if best_key is None or key > best_key:
                    best, best_key = b, key
            used.add(best)
            pos = _cell_center(stage, best[0], best[1])
            for j, (px, pz) in enumerate(cell_pos):
                if math.hypot(px - pos[0], pz - pos[1]) <= range_u:
                    covered.add(j)
            towers.append(Tower(data, tid, enh, pi, best, pos, range_u))
    # support auras: damageType "none" towers buff dealers in range
    for t in towers:
        if str(t.def_.get("damageType", "")) != "none":
            continue
        r = float(t.def_.get("range", 2.0)) * TILE
        for o in towers:
            if o is t or str(o.def_.get("damageType", "")) == "none":
                continue
            d = math.hypot(o.pos[0] - t.pos[0], o.pos[1] - t.pos[1])
            if d <= r:
                o.aura_as += float(t.def_.get("buffAttackSpeed", 0.0))
                o.aura_dmg += float(t.def_.get("buffDamage", 0.0))
    return towers


def simulate(data, stage_id, wave, field, seed=7, hp_mult=1.0, use_actives=True,
             trace=False):
    stage = data.stages[stage_id]
    paths = stage["paths"]
    path_totals = [len(p["cells"]) * TILE for p in paths]
    path_centers = [[_cell_center(stage, int(c[0]), int(c[1])) for c in p["cells"]] for p in paths]
    spawns = build_spawns(data, stage_id, wave)
    # HP share per entrance (for tower split) -- escorts ONLY. The boss
    # always walks the main entrance and would otherwise inflate main's
    # share (it is 35% of a boss wave's HP), starving the secondary
    # entrances that a real player still has to cover.
    hp_share = [0.0] * len(paths)
    for ev in spawns:
        if not data.enemies[ev["enemyId"]].get("isBoss", False):
            hp_share[ev["pathIdx"]] += data.eff_hp(ev["enemyId"], wave)
    tot_share = sum(hp_share) or 1.0
    hp_share = [h / tot_share for h in hp_share]
    towers = place_towers(data, stage_id, field, hp_share)
    rng = random.Random(seed)
    # active schedule: (tower, kind, cooldown, next_ready)
    actives = []
    if use_actives:
        for t in towers:
            a = t.def_.get("active", {})
            if a:
                kind = str(a.get("kind", ""))
                # Phase 2: 6-E time stop. The game-code kind name is not
                # fixed yet, so accept any of the plausible kind names
                # plus a tower/active-level timeStopSeconds field.
                if (kind in ("timeStop", "timeFreeze", "chronoStop")
                        or "timeStopSeconds" in a
                        or "timeStopSeconds" in t.def_):
                    kind = "timeStop"
                actives.append({"tower": t, "kind": kind,
                                "cd": float(a.get("cooldownSeconds", 45)), "next": 10.0,
                                "def": a})
    mobs = []
    spawn_idx = 0
    t = 0.0
    leaks = 0
    kills = 0
    dmg_dealt = 0.0
    leaked_ids = []
    boss_spawned = any(bool(data.enemies[ev["enemyId"]].get("isBoss", False)) for ev in spawns)
    boss_killed = False
    atk_buff_until = -1.0
    time_stop_until = -1.0  # Phase 2: 6-E time stop freezes enemy movement
    total_hp = sum(data.eff_hp(ev["enemyId"], wave) for ev in spawns) * hp_mult
    # Phase 2: credited kills per tower id (for H-1 kill resources) and
    # summon stats per tower id. Informational only, never economy.
    kill_credit = defaultdict(int)
    summon_stats = defaultdict(lambda: {"spawned": 0, "attacks": 0, "dmg": 0})
    # Phase 2: towers carrying a slow aura (6-E). Empty in current data.
    slow_aura_towers = [tw for tw in towers if "slowAuraPct" in tw.def_]

    def mob_pos(m):
        cells = path_centers[m.path_idx]
        d = min(m.distance, m.path_total - 1e-6)
        d = max(0.0, d) # distance never goes negative in the game
        j = int(d / TILE)
        j = min(j, len(cells) - 1)
        if j + 1 >= len(cells):
            return cells[j]
        f = (d - j * TILE) / TILE
        return (cells[j][0] + (cells[j + 1][0] - cells[j][0]) * f,
                cells[j][1] + (cells[j + 1][1] - cells[j][1]) * f)

    def maybe_execute(mob, tdef):
        """Phase 2 execute: non-boss mob whose HP fell to
        executeHpPct x max HP dies instantly. Returns True if executed."""
        if tdef is None or mob.def_.get("isBoss", False) or not mob.alive:
            return False
        pct = float(tdef.get("executeHpPct", 0.0))
        if pct > 0.0 and mob.hp <= pct / 100.0 * mob.hp_max:
            kill(mob, credit=tdef)
            return True
        return False

    def apply_hit(mob, tdef, base_dmg, chained, allow_dodge=True,
                  apply_status=True, maxhp_bonus=True):
        """Mirror enemy.gd take_damage. Returns effective damage dealt.
        Phase 2 additions (all gated on the field being present):
        curse x(1+curseTakenDamageUp), per-tower defenseDownPct
        x(1+pct), max-HP% bonus damage, per-tower burn/slow/stun,
        execute. With no Phase 2 fields the math (and the RNG draw
        order) is identical to before."""
        nonlocal dmg_dealt
        if not mob.alive:
            return 0.0
        d = mob.def_
        if allow_dodge and rng.random() < float(d.get("dodgeChance", 0.0)):
            return 0.0
        if base_dmg <= 0.0:
            # Zero-damage hit (e.g. a pure zone tower's trigger shot):
            # no direct damage, but status effects still apply.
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
            # Phase 2 max-HP% bonus: added after crit, before shield.
            # PHASE2-APPROX: flat add-on (no armor/resist on the bonus
            # itself); reference is hp_max (base HP, shield excluded).
            if mob.def_.get("isBoss", False):
                pct = float(tdef.get("bossMaxHpPct",
                                     float(tdef.get("maxHpPct", 0.0)) / 2.0))
            else:
                pct = float(tdef.get("maxHpPct", 0.0))
            if pct > 0.0:
                # Pct fields are 0-100 numbers in towers.json (3.9, not
                # 0.039) — divide by 100. (Sim-extension unit fix,
                # 2026-12-01: the un-divided form added 390% max HP.)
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
        """Phase 2 status application for one hit. Field values win
        over the global defaults; a bare statusEffects entry keeps the
        old global values. Refresh = overwrite timer (and strength,
        per patch-plan rule 11a). No RNG draws here except the stun
        roll, which is drawn exactly as before when no new fields."""
        cr = mob.control_resist()
        fx = tdef.get("statusEffects", [])
        if "burnDps" in tdef:
            # Per-tower burn: stack model, cap = hitting tower's
            # burnMaxStacks; at cap only the timer refreshes
            # (patch-plan rule 11b default policy).
            # PHASE2-APPROX: stacks are per-mob (not per-source); the
            # cap applied is the hitting tower's burnMaxStacks.
            dps = float(tdef.get("burnDps"))
            secs = float(tdef.get("burnSeconds", data.burn_seconds))
            mx = int(tdef.get("burnMaxStacks", 1))
            if mob.burn_stacks < mx:
                mob.burn_stacks += 1
                mob.burn_dps += dps
            mob.burn_t = secs
            mob.burn_src = tdef
        elif "burn" in fx:
            # Legacy global burn: overwrite strength + refresh timer,
            # exactly as before (patch-plan rule 11a: "세기는 최신
            # 적용값으로 덮어씀"). Kept separate so the pre-Phase-2
            # baseline is bit-identical when no burn fields exist.
            mob.burn_t = data.burn_seconds
            mob.burn_dps = data.burn_dps
            mob.burn_stacks = 1
            mob.burn_src = tdef
        if "slowPct" in tdef or "slow" in fx:
            # slowPct is a 0-100 number in towers.json (11.8, not
            # 0.118); the 0.5 default is the old global fraction.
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
        if "defenseDownPct" in tdef:
            # Aura-type towers (auraRadius set) apply via the aura
            # sweep below, not on hit; direct towers apply on hit.
            if "auraRadius" not in tdef:
                # Pct fields are 0-100 numbers in towers.json.
                mob.def_down_pct = float(tdef.get("defenseDownPct", 0.0)) / 100.0
                mob.def_down_pct_t = float(tdef.get("defenseDownSeconds", 3.0))
        if "curseTakenDamageUp" in tdef:
            mob.curse_pct = float(tdef.get("curseTakenDamageUp", 0.0)) / 100.0
            mob.curse_t = float(tdef.get("curseSeconds", 3.0))

    def damage_all(amount, dtype, burn_dps=0.0, burn_s=0.0, stun_s=0.0, slow_s=0.0):
        for m in list(mobs):
            if not m.alive:
                continue
            apply_hit(m, {"damageType": dtype, "statusEffects": []}, amount, False,
                      allow_dodge=False)
            if m.alive:
                cr = m.control_resist()
                if burn_s > 0.0:
                    m.burn_t = burn_s
                    m.burn_dps = burn_dps
                    m.burn_stacks = 1
                    m.burn_src = None
                if stun_s > 0.0:
                    m.stun_t = stun_s * (1.0 - cr)
                if slow_s > 0.0:
                    m.slow_t = slow_s * (1.0 - cr)
                    m.slow_pct = 0.5

    def kill(mob, credit=None):
        nonlocal kills, boss_killed
        if not mob.alive:
            return
        mob.alive = False
        kills += 1
        if credit is not None:
            # Phase 2: attribute the kill to the damaging tower so
            # H-1 kill resources can be counted (informational only).
            cid = credit.get("id")
            if cid is not None and "killResourceEvery" in credit:
                kill_credit[cid] += 1
        if mob.def_.get("isBoss", False):
            boss_killed = True
        # split trait: 2 x e-s1-basic at the same spot (non-boss only).
        if "split" in mob.def_.get("traits", []) and not mob.def_.get("isBoss", False):
            for _ in range(2):
                child = Mob(data, "e-s1-basic", wave, mob.path_idx, hp_mult,
                            distance=mob.distance)
                child.path_total = mob.path_total
                mobs.append(child)

    while t < SIM_CAP:
        # spawn
        while spawn_idx < len(spawns) and spawns[spawn_idx]["time"] <= t:
            ev = spawns[spawn_idx]
            m = Mob(data, ev["enemyId"], wave, ev["pathIdx"], hp_mult)
            m.path_total = path_totals[ev["pathIdx"]]
            m.spawn_time = ev["time"]
            mobs.append(m)
            spawn_idx += 1
        alive = [m for m in mobs if m.alive]
        if spawn_idx >= len(spawns) and not alive:
            break
        # actives
        if actives and alive:
            for a in actives:
                if t < a["next"]:
                    continue
                a["next"] = t + a["cd"]
                kind, ad = a["kind"], a["def"]
                if kind == "asgardLegion":
                    damage_all(float(ad.get("damage", 1200)), "spark")
                elif kind == "fireBurst":
                    damage_all(float(ad.get("damage", 1600)), "fire",
                               float(ad.get("burnDps", 20)), float(ad.get("burnSeconds", 5)))
                elif kind == "freeze":
                    for m in alive:
                        cr = m.control_resist()
                        m.stun_t = float(ad.get("freezeSeconds", 3)) * (1.0 - cr)
                        m.slow_t = (float(ad.get("freezeSeconds", 3))
                                    + float(ad.get("slowSeconds", 5))) * (1.0 - cr)
                        m.slow_pct = 0.5
                elif kind == "timeStop":
                    # Phase 2 (6-E): whole-field time stop -- enemies
                    # stop moving for timeStopSeconds. Towers, DoTs and
                    # spawns keep running (movement freeze only).
                    dur = float(ad.get("timeStopSeconds",
                                       a["tower"].def_.get("timeStopSeconds", 1.5)))
                    time_stop_until = t + dur
                elif kind == "timeWarp":
                    atk_buff_until = t + float(ad.get("durationSeconds", 10))
                    for tw in towers:
                        tw.cooldown = 0.0
                elif kind == "chimera":
                    damage_all(float(ad.get("damage", 1400)), "fire",
                               float(ad.get("burnDps", 20)), float(ad.get("burnSeconds", 5)))
        # towers fire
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
                if m.path_idx != tw.path_idx:
                    continue
                if m.def_.get("flying", False) and not can_fly:
                    continue
                if m.def_.get("stealth", False) and (t % 6.0) < 2.0:
                    continue
                px, pz = mob_pos(m)
                if math.hypot(px - tw.pos[0], pz - tw.pos[1]) > tw.range_u:
                    continue
                if m.distance > best_prog:
                    best, best_prog = m, m.distance
            if best is None:
                continue
            # Phase 2 self-accel: +selfAccelPct per shot, cap +selfAccelMax.
            spd_mul = (tw.aura_as * (2.0 if t < atk_buff_until else 1.0)
                       * (1.0 + tw.accel))
            tw.cooldown = 1.0 / (atk * spd_mul)
            dmg_mult = tw.aura_dmg * (1.0 + 0.10 * tw.enhance)
            base_dmg = float(tw.def_.get("damage", 0)) * dmg_mult
            chain = int(tw.def_.get("chainTargets", 0))
            if chain > 0:
                hits = [best]
                cands = []
                for m in alive:
                    if m is best or m.path_idx != tw.path_idx:
                        continue
                    if m.def_.get("flying", False) and not can_fly:
                        continue
                    if m.def_.get("stealth", False) and (t % 6.0) < 2.0:
                        continue
                    px, pz = mob_pos(m)
                    dd = math.hypot(px - tw.pos[0], pz - tw.pos[1])
                    if dd <= tw.range_u:
                        cands.append((dd, m))
                cands.sort(key=lambda cm: cm[0])
                hits += [m for _, m in cands[:chain - 1]]
                for i, h in enumerate(hits):
                    apply_hit(h, tw.def_, base_dmg, chained=(i > 0))
            else:
                apply_hit(best, tw.def_, base_dmg, False)
            if "selfAccelPct" in tw.def_:
                # Pct fields are 0-100 numbers (+3% per shot, cap +60%).
                tw.accel = min(tw.accel + float(tw.def_.get("selfAccelPct", 0.0)) / 100.0,
                               float(tw.def_.get("selfAccelMax", 0.0)) / 100.0)
            if "zoneDps" in tw.def_:
                # Phase 2 ground zone: created/refreshed at the impact
                # point on every attack (task assumption).
                # PHASE2-APPROX: zone dps scales with the same aura +
                # enhance multiplier as direct damage.
                tw.zone_pos = mob_pos(best)
                tw.zone_until = t + float(tw.def_.get("zoneSeconds", 0.0))
                tw.zone_dps = float(tw.def_.get("zoneDps", 0.0)) * dmg_mult
                tw.zone_radius = float(tw.def_.get("zoneRadius", 0.0)) * TILE
                tw.zone_max_stacks = int(tw.def_.get("zoneMaxStacks", 0))
            if "splashRadius" in tw.def_ and base_dmg > 0.0:
                # Phase 2 splash (dec-26): linear 100% -> 50% falloff,
                # no dodge, ground only. Primary target excluded (it
                # already took the full hit); chained hits do not
                # re-splash. Splash applies no status effects and no
                # max-HP% bonus (secondary damage).
                sr = float(tw.def_.get("splashRadius", 0.0)) * TILE
                if sr > 0.0:
                    bx, bz = mob_pos(best)
                    for m in alive:
                        if m is best or not m.alive:
                            continue
                        if m.def_.get("flying", False):
                            continue
                        px, pz = mob_pos(m)
                        dist = math.hypot(px - bx, pz - bz)
                        if dist <= sr:
                            fall = 1.0 - 0.5 * (dist / sr)
                            apply_hit(m, tw.def_, base_dmg * fall, False,
                                      allow_dodge=False, apply_status=False,
                                      maxhp_bonus=False)
        # Phase 2 summons: burst-fill to summonMax whenever the
        # cooldown is ready; each minion lives summonDurationSeconds
        # and attacks at 1.0/s through the take_damage pipeline.
        # PHASE2-APPROX: burst-fill (all missing minions spawn at
        # once when the cooldown elapses); minions chase anywhere on
        # the field (no tower-range limit) and hit the furthest-along
        # mob, reuse the tower's flying rule, get aura+enhance damage
        # scaling, and apply no status effects (no summonSlow field
        # in the contract). Spawn is cooldown-driven, even with no
        # mobs yet.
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
            sdmg_mult = tw.aura_dmg * (1.0 + 0.10 * tw.enhance)
            sdef = {"id": tw.def_["id"],
                    "damageType": str(tw.def_.get("damageType", "physical")),
                    "critChance": float(tw.def_.get("critChance", 0.0)),
                    "statusEffects": []}
            # PHASE2-APPROX: chasers MOVE to their prey (patch-plan:
            # "다음 가까운 적 자동 추적"), so they are NOT limited
            # to the summoner's tower range -- a range-locked model
            # makes summons worthless whenever greedy placement puts
            # the summoner off-path. Target = furthest-along mob
            # anywhere (tower convention); chaser travel time is not
            # modeled (assumed to reach the target within its life).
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
        # Phase 2 aura defense-down: towers with auraRadius refresh
        # the debuff on every mob in radius each tick.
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
                px, pz = mob_pos(m)
                if math.hypot(px - tw.pos[0], pz - tw.pos[1]) <= ar:
                    m.def_down_pct = pct
                    m.def_down_pct_t = secs
        # Phase 2 ground-zone ticks: direct HP damage (like burn --
        # no dodge, no armor/resist/shield), ground only.
        # PHASE2-APPROX: a mob's overlapping zones are capped at the
        # largest zoneMaxStacks stated among them (0/unstated = no
        # cap); highest-dps zones win the cap.
        live_zones = [tw for tw in towers
                      if tw.zone_pos is not None and t < tw.zone_until
                      and tw.zone_dps > 0.0]
        if live_zones:
            for m in list(mobs):
                if not m.alive or m.def_.get("flying", False):
                    continue
                px, pz = mob_pos(m)
                overlapping = [tw for tw in live_zones
                               if math.hypot(px - tw.zone_pos[0], pz - tw.zone_pos[1])
                               <= tw.zone_radius]
                if not overlapping:
                    continue
                caps = [o.zone_max_stacks for o in overlapping if o.zone_max_stacks > 0]
                if caps:
                    overlapping.sort(key=lambda o: o.zone_dps, reverse=True)
                    overlapping = overlapping[:max(caps)]
                for tw in overlapping:
                    if not m.alive:
                        break
                    m.hp -= tw.zone_dps * DT
                    if m.hp <= 0.0:
                        kill(m, credit=tw.def_)
                    else:
                        maybe_execute(m, tw.def_)
        # mobs step
        heal_rate = sum(float(m.def_.get("healPerSec", 0.0)) for m in alive)
        for m in list(mobs):
            if not m.alive:
                continue
            if m.burn_t > 0.0:
                m.burn_t -= DT
                m.hp -= m.burn_dps * DT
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
            if t < time_stop_until:
                # Phase 2 (6-E): time stop freezes enemy movement.
                pass
            else:
                spd = m.speed_now()
                if slow_aura_towers:
                    # Phase 2 (6-E): slow aura -- move speed
                    # x(1-slowAuraPct) while in radius. Multiplies
                    # with the slow-status factor; no resist applies.
                    px, pz = mob_pos(m)
                    for tw in slow_aura_towers:
                        ar = float(tw.def_.get("slowAuraRadius", 0.0)) * TILE
                        if math.hypot(px - tw.pos[0], pz - tw.pos[1]) <= ar:
                            # slowAuraPct is a 0-100 number (60, not 0.6).
                            spd *= 1.0 - float(tw.def_.get("slowAuraPct", 0.0)) / 100.0
                m.distance += spd * DT
            if m.distance >= m.path_total:
                m.alive = False
                m.leaked = True
                leaks += 1
                m.leak_time = round(t, 1)
                leaked_ids.append(m.def_["id"])
        t += DT
    alive_end = [m for m in mobs if m.alive]
    # Winnable = wave ends with at most 2 leaks (1 life each, 20 lives)
    # and, on a boss wave, the boss dead (stones + progression).
    # "clean" (0 leaks) is reported separately as the stricter bar.
    winnable = (spawn_idx >= len(spawns) and not alive_end and leaks <= 2
                and (not boss_spawned or boss_killed))
    r = {
        "stage": stage_id, "wave": wave, "scale": data.scale, "hp_mult": hp_mult,
        "seed": seed, "total_hp": total_hp, "kills": kills, "leaks": leaks,
        "leaked_ids": leaked_ids, "boss_killed": boss_killed,
        "remaining": len(alive_end), "clear_time": round(t, 1) if not alive_end else None,
        "cleared": spawn_idx >= len(spawns) and not alive_end and leaks == 0,
        "winnable": winnable,
        "dmg_dealt": round(dmg_dealt),
        "field_dps": round(field_raw_dps(data, field)),
        "towers": len(field),
    }
    # Phase 2 informational outputs (only when the mechanics exist in
    # the field; never added to the economy or the clear verdict).
    kill_resources = {}
    for tid, cnt in kill_credit.items():
        tdef = data.towers[tid]
        every = int(tdef.get("killResourceEvery", 0))
        if every > 0:
            kill_resources[tid] = (cnt // every) * int(tdef.get("killResourceAmount", 0))
    if kill_resources:
        r["kill_resources"] = kill_resources
        r["kill_resource_kills"] = {tid: kill_credit[tid] for tid in kill_resources}
    rpw = sum(float(data.towers[tid].get("resourcePerWave", 0.0)) for tid, _ in field)
    if rpw > 0.0:
        r["resource_per_wave"] = rpw
    if summon_stats:
        r["summons"] = {tid: {"spawned": s["spawned"], "attacks": s["attacks"],
                              "dmg": round(s["dmg"])}
                        for tid, s in sorted(summon_stats.items())}
    if trace:
        r["trace"] = {
            "towers": [{"id": tw.def_["id"], "path": tw.path_idx, "cell": tw.cell,
                        "range_u": round(tw.range_u, 1)} for tw in towers],
            "leaked": [{"id": m.def_["id"], "path": m.path_idx,
                        "spawn": m.spawn_time, "leak_t": m.leak_time,
                        "hp_left": round(m.hp + m.shield),
                        "hp_max": round(m.max_hp),
                        "dmg_taken": round(m.dmg_taken)} for m in mobs if m.leaked],
            "path_totals": path_totals,
        }
    return r


def hp_margin(data, stage_id, wave, field, seed=7, use_actives=True):
    """Largest HP multiplier the field still clears with 0 leaks."""
    lo, hi = 0.5, 3.0
    if not simulate(data, stage_id, wave, field, seed=seed, hp_mult=0.5,
                    use_actives=use_actives)["winnable"]:
        return 0.5  # fails even at half HP -- reported as <=0.50x
    for _ in range(6):
        mid = (lo + hi) / 2.0
        r = simulate(data, stage_id, wave, field, seed=seed, hp_mult=mid,
                     use_actives=use_actives)
        if r["winnable"]:
            lo = mid
        else:
            hi = mid
    return round(lo, 2)


# ---------------------------------------------------------------- tables
def hp_table(data):
    rows = []
    for s in range(1, 11):
        sid = f"stage-{s}"
        total_waves = data.stages[sid]["totalWaves"]
        prev = None
        max_ratio = (0.0, 0, 0)
        for w in range(1, total_waves + 1):
            tot, _ = data.wave_total(sid, w)
            basic = data.eff_hp(f"e-s{s}-basic", w)
            tank = data.eff_hp(f"e-s{s}-tank", w)
            ratio = (tot / prev) if prev else None
            if ratio and ratio > max_ratio[0]:
                max_ratio = (ratio, w - 1, w)
            rows.append({"stage": s, "wave": w, "total": round(tot),
                         "basic": round(basic), "tank": round(tank),
                         "ratio": round(ratio, 2) if ratio else None})
            prev = tot
        rows[-1]["_max_ratio"] = max_ratio
    return rows


def main():
    ap = argparse.ArgumentParser(description="DPS-vs-HP balance simulation")
    ap.add_argument("--scale", type=float, default=None)
    ap.add_argument("--waves", default=None)
    ap.add_argument("--table", action="store_true", help="print HP table + ratios")
    ap.add_argument("--sim", nargs="*", default=[], help="stage:wave keys to simulate")
    ap.add_argument("--margin", nargs="*", default=[], help="stage:wave keys for HP margin search")
    ap.add_argument("--seeds", type=int, default=1)
    ap.add_argument("--json-out", default=None)
    args = ap.parse_args()
    data = Data(scale=args.scale, waves_path=args.waves)
    out = {"scale": data.scale, "table": None, "sims": [], "margins": {}}
    if args.table:
        rows = hp_table(data)
        out["table"] = rows
        print(f"== HP table (enemyHpScalePerWave={data.scale}) ==")
        print(f"{'stage':>5} {'wave':>4} {'totalHP':>12} {'basic':>8} {'tank':>8} {'ratio':>6}")
        for r in rows:
            print(f"{r['stage']:>5} {r['wave']:>4} {r['total']:>12,} {r['basic']:>8,} "
                  f"{r['tank']:>8,} {('%5.2f' % r['ratio']) if r['ratio'] else '     -'}")
        print("max adjacent-wave ratio per stage (total HP):")
        for s in range(1, 11):
            mr = [r for r in rows if r["stage"] == s][-1].get("_max_ratio")
            print(f"  S{s}: {mr[0]:.2f}x  W{mr[1]} -> W{mr[2]}")
    for key in args.sim:
        sid, wv = key.split(":")
        wave = int(wv.rstrip("sm"))
        field = FIELDS[key]
        for seed in range(1, args.seeds + 1):
            r = simulate(data, sid, wave, field, seed=seed)
            out["sims"].append(r)
            verdict = "WINNABLE" if r['winnable'] else "FAILED"
            if r['cleared']:
                verdict += " (clean)"
            print(f"SIM {key} seed={seed}: totalHP={r['total_hp']:,.0f} "
                  f"fieldDPS={r['field_dps']:,} kills={r['kills']} leaks={r['leaks']} "
                  f"{r['leaked_ids']} boss_killed={r['boss_killed']} "
                  f"remaining={r['remaining']} clear_t={r['clear_time']} "
                  f"dmg={r['dmg_dealt']:,} {verdict}")
    for key in args.margin:
        sid, wv = key.split(":")
        wave = int(wv.rstrip("sm"))
        m = hp_margin(data, sid, wave, FIELDS[key])
        out["margins"][key] = m
        print(f"MARGIN {key}: max clearing HP multiplier = {m}x")
    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8") as f:
            json.dump(out, f, indent=1)
        print("wrote", args.json_out)


if __name__ == "__main__":
    main()
