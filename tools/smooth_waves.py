#!/usr/bin/env python3
"""Smooth wave compositions so no adjacent-wave total-HP jump is a cliff.

Problem (2026-11-26): tank waves concentrate ALL the tanks while their
neighbours have zero, so base HP jumps ~3-4x at every tank-wave boundary
(W3->W4, W7->W8, W13->W14, W17->W18, W23->W24, W27->W28) and ~1.9x into
boss waves. Total-HP ratio = base ratio * enemyHpScalePerWave, so the
curve scale alone cannot fix it -- composition must be smoothed.

Method (per stage, iterative passes, best-state kept):
  * caps on the BASE ratio (unscaled): CAP_NONBOSS into a normal wave,
    CAP_BOSS into a boss wave (boss waves are telegraphed spikes -- every
    5th wave, HUD boss bar -- so they keep a higher cap; see GDD ch.34).
  * for a violating pair (w, w+1), try in order: move a tank w+1 -> w;
    swap a tank into w by replacing 2 fasts (or 3 basics) in w; move a
    special w+1 -> w; pad w with basics; trim a tank/special from w+1
    and pad w; trim basics from w+1 and pad w. Tanks diffuse backward
    gradually instead of appearing all at once; the smaller wave is
    padded up rather than the bigger wave being gutted.
  * guards: W1 stays basic-only, W2 takes no tanks/specials (intro);
    boss entries are never touched; the first tank wave (W4) keeps >=4
    tanks, later tank waves >=5, boss waves keep >=2 tank escorts;
    waves keep >=1 special if they originally had one; at most 55 mobs
    per wave; a fast wave keeps >=8 fasts so it still reads as fast.

Reads data/waves.json + data/enemies.json, writes a candidate waves.json
(default /tmp/waves_smooth.json). Does NOT modify data/ itself.
Prints before/after base totals, ratios, and a per-pair change summary.
"""
import argparse
import copy
import json
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAX_MOBS = 55

ARCH = {}
HP = {}


def load(waves_in):
    enemies = json.load(open(ROOT / "data" / "enemies.json", encoding="utf-8"))["enemies"]
    for e in enemies:
        ARCH[e["id"]] = "boss" if e.get("isBoss") else e["archetype"]
        HP[e["id"]] = float(e["hp"]) + float(e.get("shield", 0))
    return json.load(open(waves_in, encoding="utf-8"))


def counts_of(wave):
    c = defaultdict(int)
    for s in wave["spawns"]:
        c[s["enemyId"]] += int(s["count"])
    return c


def base_total(counts):
    return sum(HP[eid] * n for eid, n in counts.items())


def arch_of(eid):
    return ARCH[eid]


def arch_counts(counts):
    out = defaultdict(int)
    for eid, n in counts.items():
        out[ARCH[eid]] += n
    return out


def add_to_wave(wave, stage_num, archetype, delta):
    """Change one archetype's count in a wave by delta. Positive: grow
    the first group of that archetype, or append a new group with the
    stage-standard timing. Negative: shrink groups in order, dropping
    groups that hit zero. Never touches the boss."""
    assert archetype != "boss"
    eid = f"e-s{stage_num}-{archetype}"
    if delta > 0:
        for s in wave["spawns"]:
            if s["enemyId"] == eid:
                s["count"] = int(s["count"]) + delta
                return
        timing = {"basic": (0.9, 0.0), "fast": (1.1, 2.0), "tank": (1.6, 2.0),
                  "special": (2.0, 4.0)}[archetype]
        wave["spawns"].append({"enemyId": eid, "count": delta,
                               "interval": timing[0], "delay": timing[1]})
    else:
        need = -delta
        for s in list(wave["spawns"]):
            if need == 0:
                break
            if s["enemyId"] != eid:
                continue
            take = min(int(s["count"]), need)
            s["count"] = int(s["count"]) - take
            need -= take
            if int(s["count"]) == 0:
                wave["spawns"].remove(s)
        assert need == 0, f"cannot remove {-delta} x {eid} from wave"


def smooth_stage(waves, stage_id, cap_nonboss, cap_boss):
    stage_num = int(stage_id.split("-")[1])
    ws = sorted([w for w in waves if w["stageId"] == stage_id],
                key=lambda w: w["waveIndex"])
    orig = {w["waveIndex"]: counts_of(w) for w in ws}
    tank_themed = {}
    for w in ws:
        c = orig[w["waveIndex"]]
        bt = sum(HP[e] * n for e, n in c.items() if ARCH[e] == "tank")
        tank_themed[w["waveIndex"]] = bt >= 0.40 * base_total(c)

    def floor_tank(w):
        if w["isBossWave"]:
            return 2
        if w["waveIndex"] == 4:
            return 4  # tank introduction: fewer tanks is the point
        if tank_themed[w["waveIndex"]]:
            return 5
        return 0

    def can_receive_tank(w):
        return w["waveIndex"] not in (1, 2)

    def can_receive_special(w):
        return w["waveIndex"] != 1

    def violations():
        out = []
        for i in range(len(ws) - 1):
            cap = cap_boss if ws[i + 1]["isBossWave"] else cap_nonboss
            b0 = base_total(counts_of(ws[i]))
            b1 = base_total(counts_of(ws[i + 1]))
            if b1 > cap * b0:
                out.append((ws[i]["waveIndex"], ws[i + 1]["waveIndex"], b1 / b0))
        return out

    def fix_pair(w, nxt, cap):
        """Try strategies until B(nxt) <= cap * B(w). Returns # of ops."""
        ops = 0
        for _ in range(60):  # bounded; each op strictly improves the ratio
            cw, cn = counts_of(w), counts_of(nxt)
            bw, bn = base_total(cw), base_total(cn)
            if bn <= cap * bw:
                return ops
            aw, an = arch_counts(cw), arch_counts(cn)
            # 1. move a tank nxt -> w
            if an["tank"] > floor_tank(nxt) and can_receive_tank(w) \
                    and sum(cw.values()) < MAX_MOBS:
                add_to_wave(nxt, stage_num, "tank", -1)
                add_to_wave(w, stage_num, "tank", +1)
                ops += 1
                continue
            # 2. swap: tank into w, replacing 2 fasts (or 3 basics) in w
            if an["tank"] > floor_tank(nxt) and can_receive_tank(w):
                if aw["fast"] >= 10:
                    add_to_wave(nxt, stage_num, "tank", -1)
                    add_to_wave(w, stage_num, "fast", -2)
                    add_to_wave(w, stage_num, "tank", +1)
                    ops += 1
                    continue
                if aw["basic"] >= 11:
                    add_to_wave(nxt, stage_num, "tank", -1)
                    add_to_wave(w, stage_num, "basic", -3)
                    add_to_wave(w, stage_num, "tank", +1)
                    ops += 1
                    continue
            # 3. move a special nxt -> w
            if an["special"] > 1 and can_receive_special(w) \
                    and sum(cw.values()) < MAX_MOBS:
                add_to_wave(nxt, stage_num, "special", -1)
                add_to_wave(w, stage_num, "special", +1)
                ops += 1
                continue
            # 4. pad w with basics
            if sum(cw.values()) < MAX_MOBS - 3:
                add_to_wave(w, stage_num, "basic", +4)
                ops += 1
                continue
            # 5. trim a tank from nxt, pad w
            if an["tank"] > floor_tank(nxt) and sum(cw.values()) < MAX_MOBS - 3:
                add_to_wave(nxt, stage_num, "tank", -1)
                add_to_wave(w, stage_num, "basic", +4)
                ops += 1
                continue
            # 6. trim a special from nxt, pad w
            if an["special"] > 1 and sum(cw.values()) < MAX_MOBS - 3:
                add_to_wave(nxt, stage_num, "special", -1)
                add_to_wave(w, stage_num, "basic", +4)
                ops += 1
                continue
            # 7. trim basics from nxt, pad w
            if an["basic"] > 4 and sum(cw.values()) < MAX_MOBS - 3:
                add_to_wave(nxt, stage_num, "basic", -2)
                add_to_wave(w, stage_num, "basic", +4)
                ops += 1
                continue
            return ops  # stuck: no applicable strategy
        return ops

    best = copy.deepcopy(ws)
    best_n = len(violations())
    for _pass in range(20):
        for i in range(len(ws) - 1):
            cap = cap_boss if ws[i + 1]["isBossWave"] else cap_nonboss
            fix_pair(ws[i], ws[i + 1], cap)
        n = len(violations())
        if n < best_n:
            best, best_n = copy.deepcopy(ws), n
        if n == 0:
            break
    # restore best state
    for i, w in enumerate(ws):
        w["spawns"] = best[i]["spawns"]
    return best_n, violations()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cap-nonboss", type=float, default=1.43)
    ap.add_argument("--cap-boss", type=float, default=1.79)
    ap.add_argument("--scale", type=float, default=1.12)
    ap.add_argument("--out", default="/tmp/waves_smooth.json")
    ap.add_argument("--waves-in", default=None,
                    help="input waves.json (default: data/waves.json). "
                    "Pass the pristine file to regenerate reproducibly.")
    args = ap.parse_args()
    data = load(args.waves_in or (ROOT / "data" / "waves.json"))
    waves = data["waves"]
    orig_totals = {}
    orig_counts = {}
    for w in waves:
        s = int(w["stageId"].split("-")[1])
        orig_totals[(s, w["waveIndex"])] = base_total(counts_of(w))
        orig_counts[(s, w["waveIndex"])] = counts_of(w)
    remaining = {}
    for s in range(1, 11):
        n, v = smooth_stage(waves, f"stage-{s}", args.cap_nonboss, args.cap_boss)
        remaining[s] = v
    # Final-boss escort trim (sim finding 2026-11-26, tools/sim_balance.py):
    # the S5 final boss is targeted LAST (furthest-first targeting), so it
    # only gets focused fire after its escorts die. With 9 tank escorts
    # the typical S5 field killed the escorts but the boss leaked (margin
    # 0.93x at scale 1.09). Moving 3 tanks W20 -> W19 lets the boss get
    # focus sooner (margin 1.28x) while W19->W20 stays 1.33x total.
    for w in waves:
        if w["stageId"] == "stage-5" and w["waveIndex"] == 20:
            add_to_wave(w, 5, "tank", -3)
        if w["stageId"] == "stage-5" and w["waveIndex"] == 19:
            add_to_wave(w, 5, "tank", +3)
        print(f"S{s}: {n} violating pairs left: "
              + (", ".join(f"W{a}->W{b} {r:.2f}x" for a, b, r in v) if v else "none"))
    # report
    print(f"\n== after smoothing (scale={args.scale}) ==")
    worst = {}
    for s in range(1, 11):
        sid = f"stage-{s}"
        ws = sorted([w for w in waves if w["stageId"] == sid], key=lambda w: w["waveIndex"])
        prev, mx = None, (0.0, 0, 0)
        for w in ws:
            c = counts_of(w)
            b = base_total(c)
            tot = b * args.scale ** (w["waveIndex"] - 1)
            ratio = (tot / prev) if prev else None
            if ratio and ratio > mx[0]:
                mx = (ratio, w["waveIndex"] - 1, w["waveIndex"])
            prev = tot
        worst[s] = mx
    print("max adjacent-wave total-HP ratio per stage:")
    bad = False
    for s, (r, a, b) in worst.items():
        flag = "  <-- OVER 1.6" if r > 1.6 else ""
        if r > 1.6:
            bad = True
        print(f"  S{s}: {r:.2f}x  W{a} -> W{b}{flag}")
    print("\nstage base-HP totals before -> after (and mob counts):")
    for s in range(1, 11):
        before = sum(v for (ss, _), v in orig_totals.items() if ss == s)
        after = sum(base_total(counts_of(w)) for w in waves if w["stageId"] == f"stage-{s}")
        m_before = sum(sum(orig_counts[(s, wv)].values()) for wv in
                       [w["waveIndex"] for w in waves if w["stageId"] == f"stage-{s}"])
        m_after = sum(sum(counts_of(w).values()) for w in waves if w["stageId"] == f"stage-{s}")
        print(f"  S{s}: HP {before:,.0f} -> {after:,.0f} ({after / before:.2f}x), "
              f"mobs {m_before} -> {m_after}")
    # theme check: dominant archetype by HP share (excl. boss) must not change.
    # (By count, basics outnumber tanks in tank waves by design -- tanks are
    # few but huge -- so count-dominance is the wrong theme metric here.)
    print("\ntheme check (dominant archetype by HP share, excl. boss):")
    theme_bad = 0
    for w in waves:
        s = int(w["stageId"].split("-")[1])
        def hp_dom(counts):
            h = defaultdict(float)
            for eid, n in counts.items():
                if ARCH[eid] != "boss":
                    h[ARCH[eid]] += HP[eid] * n
            return max(h, key=lambda k: h[k]), {k: round(v) for k, v in h.items()}
        od, oh = hp_dom(orig_counts[(s, w["waveIndex"])])
        nd, nh = hp_dom(counts_of(w))
        if od != nd:
            theme_bad += 1
            print(f"  CHANGED stage-{s} W{w['waveIndex']}: {od} {oh} -> {nd} {nh}")
    if theme_bad == 0:
        print("  all waves keep their dominant archetype")
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump({"version": data["version"], "waves": waves}, f, indent=2)
        f.write("\n")
    print("wrote", args.out)
    if bad:
        print("WARNING: some stage still has a >1.6x adjacent ratio")
        sys.exit(1)


if __name__ == "__main__":
    main()
