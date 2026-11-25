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
| Left-click placed tower | Select (fusion / sell) |
| Drag empty ground | Pan camera |
| Mouse wheel | Zoom |
| 소환 | Summon random Tier-1 tower (30 mana) |
| 웨이브 시작 | Start wave (early-start bonus: +2 per 5s left, cap +8) |
| 속도 | 1x / 2x / 3x game speed |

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
  sound_manager.gd     Pooled SFX (27 WAVs, attack throttle)
data/                  towers/recipes/enemies/waves/stages/balance/monetization
audio/                 27 synthesized WAV SFX (see tools/gen_sfx.py)
fonts/                 Noto Sans KR (Regular/Bold, OFL)
tests/smoke_test.gd    Headless smoke test
```

## Design source

Game design document (36 pp, Korean): `../clockwork-and-spirits`
is the Flutter project; the GDD docx lives in the shared workspace
under `merge-tower-defense-gdd/`. Migration plan:
`../clockwork-and-spirits/3D-MIGRATION-PLAN.md`.

## Known M1 limitations

- Placeholder primitive models only (no walk-cycle legs, no glTF art yet).
- Stage 1 only; stages 2–10, Dark Merchant, Well of Desire, campaign
  carryover, Soul Beads/ads, lobby, and recipe book are M2–M3.
- No BGM yet (SFX only).
- Initial camera frames the main entrance; no minimap yet.
- Balance numbers are the Flutter placeholders.

## After cloning (binary assets)

The GitHub snapshot push is text-only, so the binary assets are **not**
in the repo. After cloning, restore them (then open the project once so
Godot re-imports):

```sh
# 1. Sound effects (27 WAVs, regenerated from the included script)
python3 tools/gen_sfx.py        # writes audio/*.wav
# 2. Korean font (Noto Sans KR, OFL) — download into fonts/
curl -sL -o fonts/NotoSansKR-Regular.otf \
  "https://github.com/googlefonts/noto-cjk/raw/main/Sans/SubsetOTF/KR/NotoSansKR-Regular.otf"
curl -sL -o fonts/NotoSansKR-Bold.otf \
  "https://github.com/googlefonts/noto-cjk/raw/main/Sans/SubsetOTF/KR/NotoSansKR-Bold.otf"
```
