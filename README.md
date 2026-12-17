# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

A **Battle Brothers** (`1.5.2.3` GOG) mod collection built around the **Pale Sovereign** necromancer origin, **Reforged 0.9.3** extensions, custom artwork, and a universal AlphaZero-style tactical Autopilot AI.

Current release: **V2.5** (2026-12-16) — requires **Reforged 0.9.3**, **MSU**, and **Modern Hooks 0.7.0**. For detailed version-by-version changelogs and full installation steps, see [Readme.txt](Readme.txt) and [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases).

## Highlights

- **Pale Sovereign Origin**: Rebuild a company around a necromancer mentor featuring a **widescreen two-column Undead Camp, Stronghold & Conquered City management UI** (1:1 oil-painted header banners with hanging crest, live hover cost/effect preview, and 10 high-density actions per page), choosing between the **Champion** path (permanent undead promotion across Zombies, Skeletons, Ranged Skeletons, and Unrooted Ghosts with skippable evolution animations and full T1→T2→T3 continuity biographies across all 28 undead backgrounds) and the **Scourge** path (Soulbound champions & corpse warfare), complete with 5 reworked retinue followers, an undead stronghold, 32 original world events, and 9 ambitions.
- **Pale Crusaders Rival Faction (`净世圣教军`)**: Escalating crusade patrols reinforced with 30%–60% Northern Noble & Southern City-State coalition troops, Day 120+ late-game camp/patrol count & resource scaling (with post-HQ reduction), 12 custom enemy & boss types (+5% tuned stats & +10% active skill strength), custom holy-fire tile mechanics and HD skill VFX, desecratable legendary relics, consecrated corpses immune to resurrection, and the unique 33-defender (+3 Champions) endgame headquarters **`净世圣廷`** (*Pale Crusader Sanctum*).
- **Artwork, Late-Game Perf & Cross-Mod Extensions**: 81 2K (`2560×1440`) oil-painted loading screens, bespoke 9-sprite Wight King layered artwork + 24-sprite undead Wardog/Warhound atlas + unified event illustrations + repainted camp followers (10) & castle buildings (24), Day 100+ lag optimizations (`mod_legacy` & world-tick throttling), full fallen companion/wardog/warhound/warwolf/dreadwolf necromancy resurrection, anatomical permanent injury filtering & non-racial starting perk stripping across all 64 undead pet species and tamed beasts, 24 MSU module toggles (including `UI_SeedTool` & BBForge v9.1 full hotkey gating), and curated Reforged, Companions, Black Pyramid, and BBFusion integrations.
- **Universal Tactical Autopilot AI (Gen 89)**: Works on **every campaign origin** (vanilla, Reforged, and custom origins) with a live in-game bottom-left HUD, zero-dependency built-in tactics (Plan A), and a standalone **Gen 89** neural + zero-copy Rust Belief-State IS-MCTS backend (Plan B) with `enemy_bc_v4.5.bin`, low-AP fire-tile escape override (including localized `zdata_cn.zip` `"火焰"`/`"瘴气"`/`Timeout` tile parity), Pale Sovereign non-threat corpse guard, exact 3-tile AoE swing sector & Unhold `sweep_zoc` separation, `mod_undead_curse` 8-skill/shared-pool & negative-initiative alignment, Round 12 (`#129–#138`) `move_partial` receipt parity & `planBWhipFatigue` Reforged bag whip disarm gating, ally pass-through pathfinding, Row-2 shoulder-shoot & Mentor positioning, and tiered wide-budget search (`337/337` Rust release lib tests + HTTP ingress tests, `0/692` rejections in 6+1 isolated live acceptance + 3/3 multi-terrain live wins across Hills/Swamp/Forest + 5/5 targeted live tactical checks with `0` script errors).

## Autopilot AI (All Origins)

| Mode | Requirements | How to Launch | Overview |
| --- | --- | --- | --- |
| **Built-in Plan A** | Bundled in `data\zz_local_rules.zip` (pure Squirrel, zero external process) | Run `bb-launcher-gog.exe` | Public-observation squad tactics, high-ground/spearwall cohesion, ranged & caster discipline, and offline micro-rollout (`~1.8 ms` peak). |
| **Plan B AI Backend (Gen 89)** | Standalone `plan_b_server.exe` + `onnxruntime.dll` + frozen Gen 88 ONNX weights (`Model Soup Blend` + `G88H`) + Enemy BC v4.5 (`enemy_bc_v4.5.bin`, v4 fallback; **no Python, Rust, or PyTorch needed**) | Run `启动战场兄弟_含AI后端.bat` (auto-starts backend and cleans up on exit) | Zero-copy `PublicBoardView` 24-core Rust Belief-State IS-MCTS + `9.13M` antisymmetric True Afterstate neural net + Scheme A live coordination & conditional follow-up re-judgment + low-AP fire-escape override + ally pass-through pathfinding + default tiered wide budget (`700/1450/2800–3400 ms`, `--standard-budget` opt-out) + live HUD + automatic GPU (**TensorRT FP16 / CUDA**) or **CPU** fallback. |

- **Health check**: Open `http://127.0.0.1:18765/health` after launching Plan B and verify `"ok": true` and `"ranker_ready": true`.

## Downloads & Release Documentation

Prebuilt packages and companion PDFs are published in [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases) (if you find this project useful, a GitHub star is much appreciated):

- **Playable Modpack (`V2.5`)**: Includes all bundled mods, dependencies, Chinese localization (`zdata_cn.zip`), `bb-launcher-gog.exe`, and the standalone Gen 89 `plan_b_ai\` backend (with `enemy_bc_v4.5.bin`).
- **AI Technical Report — English (PDF)**: *Battle Brothers Auto-Battle AI Panorama & Architecture Technical Report (Gen 88)*.
- **AI Technical Report — Chinese (PDF)**: *战场兄弟自动战斗 AI 全景导览与架构技术报告（Gen 88）*.
- **Art Archive (PDF)**: *Pale Sovereign Origin & Reforged Extension Art Archive* (`亡灵主宰起源和重铸扩展美术总档案.pdf`, 81 pages / 798 in-game art assets).

## Repository Layout

| Bundle / Directory | Contents |
| --- | --- |
| `integration/` → `zz_local_integration.zip` | Pale Sovereign origin and cross-mod integrations |
| `rules/` → `zz_local_rules.zip` | Gameplay rules, background perks, necromancy, and Autopilot client |
| `campaign/` → `zz_local_campaign.zip` | Campaign extensions, siege content, Legacy, and Black Pyramid patches |
| `interface/` → `zz_local_interface.zip` | UI helpers, tooltips, and quality-of-life utilities |
| `tools/headless_bb/` & `tools/headless_bb_rs/` | Headless tactical simulator, training pipeline, and standalone Rust Plan B server |
| `patches/`, `art/`, `manifest.json`, `build.py`, `deploy.py` | Build patches, artwork sources, and modular build/deploy tooling |

## Building from Source

- **Mod bundles**: Requires Python 3.11+ and the third-party source ZIPs referenced by `manifest.json` under `../data_removed_mods/整合前_20261120/packages/` (not stored in this repository):
  ```bash
  python build.py audit --profile modular
  python build.py build --profile modular
  python build.py verify --profile modular
  ```
- **Standalone Plan B server**: Run inside `tools/headless_bb_rs/`:
  ```bash
  cargo build --release --no-default-features --bin plan_b_server
  ```

## License and Third-Party Material

Original material owned by the repository author is licensed under the [MIT License](LICENSE). Third-party mods and modified third-party assets remain subject to their respective authors' terms; see [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt) and `manifest.json`.

*Battle Brothers* and *Reforged* are the property of their respective owners. This is an unofficial fan project.
