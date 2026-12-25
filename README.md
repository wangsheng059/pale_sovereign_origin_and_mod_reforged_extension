# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

A **Battle Brothers** (`1.5.2.3` GOG) mod collection built around the **Pale Sovereign** necromancer origin, **Reforged 0.9.3** extensions, custom artwork, and a universal AlphaZero-style tactical Autopilot AI.

Current release: **V4.1** (2026-12-24) — requires **Reforged 0.9.3**, **MSU**, and **Modern Hooks 0.7.0**. For detailed version-by-version changelogs and full installation steps, see [Readme.txt](Readme.txt) and [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases).

## Highlights

- **Pale Sovereign Origin**: Rebuild a company around a necromancer mentor featuring a **widescreen two-column Undead Camp, Stronghold & Conquered City management UI** (carved wood and iron frame with skeleton statues, an always-visible resource bar, a "tonight's tasks" list, an undead roster, before/after promotion comparison, a registered-site list that jumps to the map, `B` to open or close it on the world map, and scrollable campfire hire UI across all 18 followers), choosing between the **Champion** path (permanent undead promotion across Zombies, Skeletons, Ranged Skeletons, and Unrooted Ghosts with Marrow Reforge capped at 3 stacks and skippable evolution animations) and the **Scourge** path (3-stage **Necrotic Refinement** granting Stage-3 Zombies **AP 7 → 8**, uncapped live **Undead Tide Formation**, buffed **Jade Leaders** cap 3/5 supporting Unrooted Ghosts with a 2-tile shared aura, buffed Scourge Ascension, 5 **Soulbound** classes with innate vanilla **Darkflight** on Blood Soulbound, and Scourge Lich promotion); includes **100 origins × 24 bespoke traits (5.0× binding weight) × linked titles × 38 original world events**, Noble contract access, live perk status-bar icons, 9 ambitions (Day 80 gate for castle construction & castle-conquest ambition), **origin-exclusive Day 31+ escalating difficulty** (up to `+30%/+65%/+100%` enemy resources at Days 100/200/350+, 75% contract scaling, max-not-stacked Crusader integration, 900+ soft cap converting overflow into champion chance and Tier 1–5 late-game non-boss stat tempering via MSU), and an **Undead Stronghold & Undead City system featuring progressive Tier 1–4 visuals, biome-themed undead garrisons (with guaranteed Tier-4 T5 Champions), world-map `Ctrl+K` patrol requisition, tier-scaled siege armies, a 5-day 1–4-slot Soul Furnace (ticks off-castle), Salt Cellar salt output & 5-battle Embalming Rite salt costs, and 8+3 bespoke Netherworld Order contracts**.
- **Cavalry System**: Mounted combat for every origin, with 8 mount families (including forward-gliding Serpents — Serpent, Necroserpent, and Gilded Necroserpent with **Venomous Fang Lunge**), 37 mounts expanded to **151 persistent visual variants** (4 appearances per mount + 3 for the Spectral Warhorse, randomly rolled and saved across battlefield, camp preview, 70×70 icons, injured state, and 144 per-variant death wrecks, plus a bold long-horned Unicorn whose golden horn remains visible through barding), 16 bardings, 5 horsemanship perks, and 4 Tier-3 permanent undead cavalry promotions (**Death Knight**, **Necropolis Knight**, **Headless Rider**, and **Spectral Knight**, each granting guaranteed Horsemanship, updated cavalry biographies, and a zero-loss bare mount). Covers two-stage charges that cost the main weapon's first skill + 1 AP (5–7) (uncapped load-weight ram + weapon), mount durability and barding damage sharing (`−25%` ranged mount damage on undead serpents), dismounting, flank and rear charges, braced spears, a mount-slaying attack, and net rules. Living mounts eat 2 food a day, undead mounts in the Pale Sovereign origin use 1 embalmed corpse every 2 days, and most undead mounts take 150% fire damage. Enemies field 69 cavalry unit types (169 mounted variants) including Southern and Ancient Empire serpent riders; riders and anti-cavalry infantry on both sides use a dedicated heuristic AI (riders weigh strikes, bites, wheeling away and the next charge as one whole turn), **which also drives mounted brothers under autopilot**. The Plan B engine simulates mounts, lances, charges, unseating, nets and mount slaying with the live rules, so brothers on foot plan around riders on either side.
  - Mount Preparation has rider, mount and barding tabs. Pick a rider, then a mount or barding, to compare current and new values side by side; nothing changes until you confirm. If a swap takes someone else's mount, the footer names who will fight on foot. Other origins get the same button on the world map once they own a mount or barding.
  - Mounts have their own fatigue, spent by moving and charging. On a rider's turn, a strip at the bottom left shows mount durability, fatigue (with move and skill previews) and charge readiness; hovering any rider shows the same. Charge routes use boot and sword markers in green, yellow and red for safe, risky and dangerous.
- **Pale Crusaders Rival Faction (`净世圣教军`)**: +3 camps and patrols across all stages, 10%–25% Crusader detachments embedded into town garrisons and patrols spawned near Crusader camps, 30%–60% Northern Noble & Southern City-State coalition patrols with Day 120+ late-game scaling, **+25% undead bane damage**, buffed high-tier armor/shields and 13 weapons (synced to the Rust engine, with **Radiant Scepter** enabled as loot), custom holy-fire tile mechanics and HD skill VFX, consecrated corpses immune to resurrection, and the unique 33-defender (+3 Champions) endgame headquarters **`净世圣廷`** (*Pale Crusader Sanctum*).
- **Artwork, Balance & Cross-Mod Extensions**: 81 2K (`2560×1440`) oil-painted loading screens, repainted vanilla level-gaze 3/4 two-eyed undead heads & 3/4 two-shoulder bodies with enlarged Unrooted Ghosts and T2/T3 tiers + aligned 318 injured overlays, 9-sprite Wight King layered artwork, 24-sprite undead Wardog/Warhound atlas, full v4 3/4 dual-eye tabletop-base cavalry & T3 knight atlases (**921 cavalry brushes across 8 atlases** covering 151 persistent mount variants, 144 per-variant death wrecks, front-turned dual-eye horses/chanfrons, long-horned Unicorn piercing barding, synchronized combat & camp tiered socket scaling up to 1.32x across 4 variant camp sheets, 3D curved barding with dual eye openings and zero-durability auto-hide, 165 inventory icons + 10 icon brushes + 7 Headless/Necropolis Knight brushes), classical oil event banners, repainted camp followers (10) & castle buildings (24), and an expanded **103-page / 1,282-asset Art Archive PDF**; `-10` Max Fatigue per deployed Soulbound (0 in reserve) & per equipped pet, captive recruit cap Lv 5 with Crusader captives blocked from living recruitment (convertible to zombies), rebalanced Tarnished Champion (`+5%` stats / `+2` FatRec / `+5%` armor pen / `-25%` Resolve, no Resolve penalty on converted zombies), Day 100+ lag optimizations, 24 MSU module toggles (including `UI_SeedTool` & BBForge v9.1 full hotkey gating), and Reforged/Companions/Black Pyramid/BBFusion integrations.
- **Universal Tactical Autopilot AI (Gen 92)**: Works on **every campaign origin** (vanilla, Reforged, and custom origins) with a live bottom-left HUD, a **24-module Squirrel client** (built-in Plan A), and a standalone **Gen 91** neural + zero-copy Rust Belief-State IS-MCTS backend (Plan B) pairing the frozen optimal `9.13M gen88_afterstate` + `G88H` with the promoted **45-expert 2-layer L1d-resident MoE opponent brain `enemy_bc_v6.bin`** (`322,065` params, `76d` relative features, `98.67%` holdout coverage, NLL **`0.8138`** vs `v5 1.1824`, `11/11` family & camp/spearwall wins, `215.2 ns/cand`, `86.11% (+2.78pp, TO 3→1)` in paired fixed-time battles); adds spearwall/5-tier elevation/push-to-seize discipline, Bannerman `+3 AP` max-ally anchoring, 3-window safe dog unleash (`faction=2` + dog death morale), `Riposte`/Indicted `-22`/`fort_choke_cover`/exact `blos` & reach-2 melee LOS parity (`440` Rust tests, 360-game exam `156g 82.05%` [`camp_blind36` `97.22%`, `spearwall_synergy24` `91.67%`], `dev120` `84.17%`, `blind60` `91.67%`, `24g` Mirror `52.08% PASS`, zero AI errors/timeouts in isolated live tests).

## Autopilot AI (All Origins)

| Mode | Requirements | How to Launch | Overview |
| --- | --- | --- | --- |
| **Built-in Plan A** | Bundled in `data\zz_local_rules.zip` (23 modular Squirrel scripts, zero external process) | Run `bb-launcher-gog.exe` | Public-observation squad tactics, high-ground/spearwall cohesion, ranged & caster discipline, and offline micro-rollout (`~1.8 ms` peak). |
| **Plan B AI Backend (Gen 92)** | Standalone `plan_b_server.exe` + `onnxruntime.dll` + frozen Gen 88 ONNX weights (`Model Soup Blend` + `G88H`) + 45-Expert 2L MoE Enemy BC v6.1 (`enemy_bc_v6.1.bin`; **no Python, Rust, or PyTorch needed**) | Run `启动战场兄弟_含AI后端.bat` (auto-starts backend and cleans up on exit) | Zero-copy `PublicBoardView` 24-core Rust Belief-State IS-MCTS + `9.13M` antisymmetric True Afterstate neural net + L1d-resident 45-expert MoE opponent model + Gen 91 fort-choke/spearwall/elevation/safe-pet/Riposte/reach-2 LOS & Round 14 `#148–#163` parity + Scheme A live coordination + default tiered wide budget (`700/1450/2800–3400 ms`, `--standard-budget` opt-out) + live HUD + automatic GPU (**TensorRT FP16 / CUDA**) or **CPU** fallback. |

- **Health check**: Open `http://127.0.0.1:18765/health` after launching Plan B and verify `"ok": true`, `"enemy_bc_loaded": true`, and `"ranker_ready": true`.
- **New on `main` (not yet released)**: when Plan B simulates enemies, they now follow vanilla and Reforged AI rules fitted to live recordings: unit skills, disengaging, weapon changes, bombs, shield splitting, ripostes, rallies, swaps and guarding archers. This only changes what the autopilot expects; enemies in the game itself are unchanged.

## Downloads & Release Documentation

Prebuilt packages and the Art Archive PDF are published in [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases) (if you find this project useful, a GitHub star is much appreciated):

- **Playable Modpack (`V4.1`)**: Includes all bundled mods, dependencies, Chinese localization (`zdata_cn.zip`), `bb-launcher-gog.exe`, and the standalone Gen 92 `plan_b_ai\` backend (with 45-expert MoE `enemy_bc_v6.1.bin`).
- **Art Archive (PDF)**: *Pale Sovereign Origin & Reforged Extension Art Archive* (`亡灵主宰起源和重铸扩展美术总档案.pdf`, 106 pages / 1,323 in-game art assets).
- **AI Technical Reports (PDF)**: Earlier technical report PDFs remain available in previous GitHub Releases.

## Repository Layout

| Bundle / Directory | Contents |
| --- | --- |
| `integration/` → `zz_local_integration.zip` | Pale Sovereign origin and cross-mod integrations |
| `rules/` → `zz_local_rules.zip` | Gameplay rules, background perks, necromancy, and Autopilot client |
| `campaign/` → `zz_local_campaign.zip` | Campaign extensions, siege content, Legacy, and Black Pyramid patches |
| `interface/` → `zz_local_interface.zip` | UI helpers, tooltips, and quality-of-life utilities |
| `tools/headless_bb/` & `tools/headless_bb_rs/` | Headless tactical simulator, training pipeline, and standalone Rust Plan B server |
| `patches/`, `art/`, `manifest.json`, `build.py`, `candidate.py`, `deploy.py` | Build patches, artwork sources, and modular build/deploy tooling; `deploy.py modular --build` builds a commit and installs it only after the live tests pass in a mirrored game folder |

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
