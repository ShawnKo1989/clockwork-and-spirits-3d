# 태엽과 정령 (Clockwork and Spirits) — Godot 4

Merge tower defense, rebuilt in real 3D with Godot 4.4 (GDScript).
This is the 3D migration of the Flutter game at `../clockwork-and-spirits`
(kept as reference / data source — do not delete it).

## Status

- **M0 — setup:** Godot 4.4 project, JSON data + 27 WAV SFX carried over,
  data loader + validation, Korean font bundled (Noto Sans KR).
- **M1 — Stage 1 3D prototype (placeholder art):** isometric camera
  (pan + zoom), real 3D terrain from `stages.json`, path as a real mesh
  strip, slots as real tiles, obstacles as blocking meshes, summon →
  bench → place, waves 1–10 + boss, anchored fusion, HUD, SFX.
  All tower/enemy models are low-poly primitives built in code.
  Final glTF art comes in M4.
- **M2+M3 — combat loop + meta (done):** all 45 towers with stats /
  patterns / actives, Dark Merchant, Well of Desire, wave variety,
  lobby (stage select + unlock), Soul Beads + regen, campaign carryover
  + checkpoint save, visual recipe book. Stages 2–10 listed but locked
  (M4).
- **Balance pass (2026-11-25, Stage-1 playtest feedback):** economy
  loosened — start mana 90 → 105, wave-clear bonus base 14 → 18, kill
  rewards basic/fast 1 → 2, tank/special 2 → 3 (first fusion ~waves
  3–4 and no 3-tier before wave 2 are kept). **Boss every 5 waves**
  (was 10): 44 boss waves across 220; the stage-final boss is the
  "true" boss, other boss waves spawn the same boss type at 60% HP.
  **Bosses weaker:** final boss HP ×80 → ×45 of normal (S10 final
  ×120 → ×67.5), mid boss ×27; boss armor/magicResist 5 → 3, shields
  scaled to the new HP at the same %. **강화석 (Enhancement Stone):**
  boss kills drop it (mid 1, final 2); spend 1 in the tower info panel
  to reinforce a tower +1 level (+10% damage, max +5); fusion keeps
  the higher level of the ingredients; levels persist through campaign
  carryover. The merchant's boss scroll (25 ether) is how you get
  more stones — it summons an extra boss on the next boss wave.
- **NPC presentation (2026-11-25):** the merchant and the well are real
  3D objects in the battle map, not text buttons — see
  [NPC presentation](#npc-presentation) below.
- **Design pass (on M1):** design-guide tokens applied — `scripts/theme.gd`
  holds the guide's color tokens (ch. 5); towers follow the triple-coding
  rules (tier = base-ring count + border color, element = core light,
  role = silhouette, ch. 11); enemies are dark with danger HP bars and a
  boss ring (ch. 12); HUD is dark surface + brass primary / ether
  selection (ch. 9/10); warm sun + Stage 1 meadow palette (ch. 3/14).

## How to run

Requires Godot 4.4 stable.

```sh
# Play (editor or CLI)
godot --path . scenes/main.tscn

# Headless smoke test (no graphics — logic + data checks)
godot --headless --path . -s tests/smoke_test.gd
```

On PC: open the project in the Godot editor and press Play, or run the
command above. Drag empty ground to pan, mouse wheel to zoom, click a
bench tower then click a pad to place it, click a placed tower for
fusion / sell.

## Web export (M1 verification on iPad Safari)

No Mac, so iOS export is impossible — the web build is how the user
plays M1 on iPad. The preset is `export_presets.cfg` ("Web", regular
variant, **thread support OFF** — Safari needs the non-threaded build).

```sh
# Requires Godot 4.4 export templates installed.
godot --headless --path . --export-release "Web" ../web-export/index.html

# Serve over local Wi-Fi from a PC and open on iPad Safari:
cd ../web-export && python3 -m http.server 8000
# iPad Safari -> http://<PC-IP>:8000/ (same Wi-Fi)
```

The top-right overlay shows live `FPS | 드로우콜` — the M1 pass check
is FPS 30+ and draw calls < 200 in busy Stage 1 combat. Web numbers
are indicative only; final on-device iOS measurement needs a Mac/Xcode.

## Controls

| Input | Action |
|---|---|
| Left-click bench tower, then click a pad | Place tower |
| Left-click placed tower | Select (fusion / sell / reinforce) |
| Drag empty ground | Pan camera |
| Mouse wheel | Zoom |
| 소환 | Summon random Tier-1 tower (30 mana) |
| 웨이브 시작 | Start wave (early-start bonus: +2 per 5s left, cap +8) |
| 강화 (tower panel) | Spend 1 강화석: +1 level, +10% damage (max +5); boss kills drop 강화석 (mid 1, final 2) |
| Click the well (stone well by the entrance pond) | Open Well of Desire betting (10 / 30 / 50, anytime) |
| Click the merchant (when present) | Open merchant shop (exchange 20:1, boss scroll 25 ether — extra boss = extra 강화석, 3/stage) |

## NPC presentation

**Well of Desire** — a permanent 3D object in the battle map, not a
button: stone well + wooden roof/beam + bucket + rope, glowing ether
water, at the field edge near the entrance pond (`Vector3(-16.5, -0.25,
-12.5)`), never on a path or pad. Click/touch it at **any** time — prep
or combat — to open the betting UI (10 / 30 / 50; jackpot 4% 7x, big
12% 3x, small 18% 2x, miss 66%, EV 1.00, unlimited uses). Opening it
does **not** pause combat. Clicking empty ground closes it.

**Dark Merchant** — a 3D hooded character (dark violet cloak, glowing
amber eyes, brass clasp, lantern, goods cart) that appears per the GDD
d6 rule: at the end of every wave roll d6, appears on 4+ (threshold −1
on a miss, min 2, reset to 4 on appearance). When he appears he
**slides in** from the map edge (1.2 s smoothstep) to a random spot
near the field edge and a laugh-like SFX (`merchant_laugh`, synthesized
chuckle tones, not a recorded laugh) plays **on slide-in only**. The
shop window **never auto-opens** — it opens only on player click/touch.
When the next wave starts he **slides out** the same way; he never
pops in or out. Both NPCs are picked via the same raycast/tap picking
as towers; `project.godot` sets `pointing/emulate_mouse_from_touch`
so iPad Safari taps arrive as mouse events. The old HUD text buttons
(🎩 상인 / 🌀 우물) were removed — the 3D objects are the only access.

## Project layout

```
project.godot          Godot 4.4, GL Compatibility renderer, landscape
scenes/main.tscn       Battle scene (Stage 1)
scripts/
  data_loader.gd       JSON data loading + validation
  battle.gd            Terrain gen, camera, game loop, combat, HUD
  tower.gd             Placeholder tower models (primitives)
  enemy.gd             Placeholder enemy models + path following
  projectile.gd        Projectiles + hit
  sound_manager.gd     Pooled SFX (28 WAVs, attack throttle)
data/                  towers/recipes/enemies/waves/stages/balance/monetization
audio/                 28 synthesized WAV SFX (see tools/gen_sfx.py)
fonts/                 Noto Sans KR (Regular/Bold, OFL)
tests/smoke_test.gd    Headless smoke test
```

## Design source

Game design document (38 pp, Korean): `../clockwork-and-spirits`
is the Flutter project; the GDD docx lives in the shared workspace
under `merge-tower-defense-gdd/`. Migration plan:
`../clockwork-and-spirits/3D-MIGRATION-PLAN.md`.

## Known M1 limitations

- Placeholder primitive models only (no walk-cycle legs, no glTF art yet).
- Stage 1 only; stages 2–10 are listed but locked (M4). Lobby, Soul
  Beads, campaign carryover, recipe book, Dark Merchant, and Well of
  Desire are built (M2–M3 + NPC presentation).
- No BGM yet (SFX only).
- Initial camera frames the main entrance; no minimap yet.
- Balance numbers are the Flutter placeholders.

## After cloning (binary assets)

The GitHub snapshot push is text-only, so the binary assets are **not**
in the repo. After cloning, restore them (then open the project once so
Godot re-imports):

```sh
# 1. Sound effects (28 WAVs, regenerated from the included script)
python3 tools/gen_sfx.py        # writes audio/*.wav (incl. merchant_laugh)
# 2. Korean font (Noto Sans KR, OFL) — download into fonts/
curl -sL -o fonts/NotoSansKR-Regular.otf \
  "https://github.com/googlefonts/noto-cjk/raw/main/Sans/SubsetOTF/KR/NotoSansKR-Regular.otf"
curl -sL -o fonts/NotoSansKR-Bold.otf \
  "https://github.com/googlefonts/noto-cjk/raw/main/Sans/SubsetOTF/KR/NotoSansKR-Bold.otf"
```
