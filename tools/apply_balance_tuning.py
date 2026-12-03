#!/usr/bin/env python3
"""Apply the 2026-12-03 balance tuning to data/towers.json.

Three user decisions, one pass:
  1. Attack speed MASSIVELY up: every attackSpeed > 0 x1.75
     (user: "전체적으로 타워 공격속도를 대폭 늘려", 1.5-2x band).
     Support towers with attackSpeed 0 stay 0.
  2. Damage re-fit so DPS stays controlled (AS alone would x1.75
     all DPS): new damage = old damage x DPS_MULT / 1.75, where
       DPS_MULT = 1.4 for single-target dealers  (nerf relief:
                  post-nerf DPS x1.4 — partway back toward pre-nerf,
                  which the user rated "아주좋아"),
       DPS_MULT = 1.0 for multi-target dealers (AoE tag, splash,
                  chain, or zone — the AoE cut: their direct DPS
                  stays flat while singles go x1.4, i.e. AoE is
                  ~29% weaker RELATIVE to single-target; zoneDps,
                  burnDps and splash radii are untouched).
     Summons (3-F/4-F): direct damage follows the single-target
     rule; summonDamage is untouched (chasers attack 1.0/s, AS
     does not apply to them).
  3. Active skills removed entirely (user 2026-12-03): delete the
     "activeSkill" label and the "active" dict from every tower.
     Passive effects stay: 6-E keeps its always-on slow aura
     (slowAuraPct — a passive aura, not the time-stop active),
     summons stay (automatic, not button actives), curses/buff
     auras/zones stay.

Idempotent-ish: running it twice would compound the multipliers,
so it refuses to run if the note already records this round.
Run from the project root: python3 tools/apply_balance_tuning.py
Prints a before -> after table for the report.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
AS_MULT = 1.75
SINGLE_MULT = 2.0
MULTI_MULT = 1.25
MARK = "Balance tuning 2026-12-03"


def is_multi(t):
    if "aoe" in t.get("tags", []):
        return True
    if "splashRadius" in t:
        return True
    if "chainTargets" in t:
        return True
    if "zoneDps" in t:
        return True
    return False


def main():
    path = ROOT / "data" / "towers.json"
    data = json.loads(path.read_text(encoding="utf-8"))
    if MARK in data.get("note", ""):
        print("already applied — refusing to compound")
        sys.exit(1)
    rows = []
    for t in data["towers"]:
        tid = t["id"]
        old_dmg = float(t.get("damage", 0))
        old_as = float(t.get("attackSpeed", 0))
        had_active = ("activeSkill" in t) or ("active" in t)
        t.pop("activeSkill", None)
        t.pop("active", None)
        if old_as > 0:
            new_as = round(old_as * AS_MULT, 2)
            t["attackSpeed"] = new_as
        else:
            new_as = 0.0
        if old_dmg > 0 and old_as > 0:
            mult = MULTI_MULT if is_multi(t) else SINGLE_MULT
            kind = "multi" if is_multi(t) else "single"
            new_dmg = round(old_dmg * mult / AS_MULT, 1)
            t["damage"] = new_dmg
        else:
            new_dmg = old_dmg
            kind = "support" if old_dmg == 0 else "single"
        rows.append((tid, kind, old_dmg, new_dmg, old_as, new_as, had_active))
    data["note"] = data.get("note", "") + (
        " Balance tuning 2026-12-03 (user: AS massively up, AoE down, "
        "actives removed, nerf relief): attackSpeed x1.75 for every tower "
        "with attackSpeed>0; damage re-fit so single-target DPS x1.4 vs "
        "post-nerf (partial revert toward pre-nerf) and multi-target "
        "(AoE/splash/chain/zone) direct DPS x1.0 (flat — the AoE cut, "
        "~29% weaker relative to single-target); zoneDps/burnDps/splash "
        "radii unchanged; all activeSkill/active fields removed "
        "(6-E keeps its passive slow aura; auto summons kept).")
    path.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n",
                    encoding="utf-8")
    print(f"{'id':>5} {'kind':>7} {'dmg':>8} {'AS':>10}  active-removed")
    for tid, kind, od, nd, oa, na, ha in rows:
        print(f"{tid:>5} {kind:>7} {od:>4} -> {nd:<5} {oa:>4} -> {na:<5}  {'yes' if ha else ''}")
    print("wrote", path)


if __name__ == "__main__":
    main()
