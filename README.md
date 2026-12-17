# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

A **Battle Brothers** (`1.5.2.3` GOG) mod collection built around the **Pale Sovereign** necromancer origin, **Reforged 0.9.3** extensions, custom artwork, and a universal AlphaZero-style tactical Autopilot AI.

Current release: **V2.6** (2026-12-17) — requires **Reforged 0.9.3**, **MSU**, and **Modern Hooks 0.7.0**. For detailed version-by-version changelogs and full installation steps, see [Readme.txt](Readme.txt) and [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases).

## Highlights

- **Pale Sovereign Origin**: Rebuild a company around a necromancer mentor featuring a **widescreen two-column Undead Camp, Stronghold & Conquered City management UI** (1:1 oil-painted header banners with hanging crest, live hover cost/effect preview, 10 high-density actions per page, and a scrollable campfire follower hire flow eliminating effects/requirements text overlap across all 18 followers), choosing between the **Champion** path (permanent undead promotion across Zombies, Skeletons, Ranged Skeletons, and Unrooted Ghosts with skippable evolution animations and full T1→T2→T3 continuity biographies across all 28 undead backgrounds) and the **Scourge** path (Soulbound champions & corpse warfare), complete with 5 reworked retinue followers, an undead stronghold, 32 original world events, and 9 ambitions.
- **Pale Crusaders Rival Faction (`净世圣教军`)**: Escalating crusade patrols reinforced with 30%–60% Northern Noble & Southern City-State coalition troops, Day 120+ late-game camp/patrol count & resource scaling (with post-HQ reduction), 12 custom enemy & boss types (+5% tuned stats & +10% active skill strength), custom holy-fire tile mechanics and HD skill VFX, desecratable legendary relics, consecrated corpses immune to resurrection, and the unique 33-defender (+3 Champions) endgame headquarters **`净世圣廷`** (*Pale Crusader Sanctum*).
- **Artwork, Late-Game Perf & Cross-Mod Extensions**: 81 2K (`2560×1440`) oil-painted loading screens, bespoke 9-sprite Wight King layered artwork + 24-sprite undead Wardog/Warhound atlas + unified event illustrations + repainted camp followers (10) & castle buildings (24), Day 100+ lag optimizations (`mod_legacy` & world-tick throttling), full fallen companion/wardog/warhound/warwolf/dreadwolf necromancy resurrection, anatomical permanent injury filtering & non-racial starting perk stripping across all 64 undead pet species and tamed beasts, 24 MSU module toggles (including `UI_SeedTool` & BBForge v9.1 full hotkey gating), and curated Reforged, Companions, Black Pyramid, and BBFusion integrations.
- **Universal Tactical Autopilot AI (Gen 90)**: Works on **every campaign origin** (vanilla, Reforged, and custom origins) with a live in-game bottom-left HUD, zero-dependency built-in tactics (Plan A), and a standalone **Gen 90** neural + zero-copy Rust Belief-State IS-MCTS backend (Plan B) featuring the promoted **L1-resident 11-expert MoE opponent brain `enemy_bc_v5.bin`** (24-cand macro coverage `92.63%`, E2E Top-1 `+19.04pp` over `v4.5`, `11/11` family NLL wins, `5.86×` faster `112.7 ns/cand`, `+13.33 pp / ΔCD -1.530` in paired fixed-time PvE blind battles), Gen 90 four-group tactical & Pale Sovereign body-skill fixes (R1 unshielded polearm high-ground discipline, full-HP shieldbearer low-MDef decoy / 1v1 gating, opening/contact zero-risk surround & armor-break sync-Wait + `move_engage -> Wait`, and `pale_heavy_stomp`/`pale_rending_pounce` weapon-durability guard, disarmed chase-stomp & empty-offhand `double_grip` isolation), `68/36` backward-compatible runtime retaining frozen `9.13M` `gen88_afterstate`, low-AP fire-tile escape override, Round 11–12 physical/cursed/disarm alignment, ally pass-through pathfinding, and tiered wide-budget search (`348/348` Rust release lib tests + HTTP ingress tests, `blind_5fam_60` `90.00%`, `blind60_g88` `90.00%`, `5+1` isolated live acceptance `6/6` zero-error with `11:0` `seed=880102` Noble Mirror `PARITY delta=0`).

## Autopilot AI (All Origins)

| Mode | Requirements | How to Launch | Overview |
| --- | --- | --- | --- |
| **Built-in Plan A** | Bundled in `data\zz_local_rules.zip` (pure Squirrel, zero external process) | Run `bb-launcher-gog.exe` | Public-observation squad tactics, high-ground/spearwall cohesion, ranged & caster discipline, and offline micro-rollout (`~1.8 ms` peak). |
| **Plan B AI Backend (Gen 90)** | Standalone `plan_b_server.exe` + `onnxruntime.dll` + frozen Gen 88 ONNX weights (`Model Soup Blend` + `G88H`) + 11-Expert MoE Enemy BC v5 (`enemy_bc_v5.bin`, with `v4.5`/`v4` fallbacks; **no Python, Rust, or PyTorch needed**) | Run `启动战场兄弟_含AI后端.bat` (auto-starts backend and cleans up on exit) | Zero-copy `PublicBoardView` 24-core Rust Belief-State IS-MCTS + `9.13M` antisymmetric True Afterstate neural net + L1-resident 11-expert MoE opponent model + Gen 90 tactical/Pale fixes & Scheme A live coordination + low-AP fire-escape override + ally pass-through pathfinding + default tiered wide budget (`700/1450/2800–3400 ms`, `--standard-budget` opt-out) + live HUD + automatic GPU (**TensorRT FP16 / CUDA**) or **CPU** fallback. |

- **Health check**: Open `http://127.0.0.1:18765/health` after launching Plan B and verify `"ok": true` and `"ranker_ready": true`.

## Downloads & Release Documentation

Prebuilt packages and companion PDFs are published in [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases) (if you find this project useful, a GitHub star is much appreciated):

- **Playable Modpack (`V2.6`)**: Includes all bundled mods, dependencies, Chinese localization (`zdata_cn.zip`), `bb-launcher-gog.exe`, and the standalone Gen 90 `plan_b_ai\` backend (with 11-expert MoE `enemy_bc_v5.bin` + `v4.5`/`v4` fallbacks).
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
