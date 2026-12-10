# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

The current source builds early development release V1.9.0 (updated 2026-12-09) with Pale Sovereign 1.9.0, Background Perks 1.6.20, Necromancy × Companions 1.6.5, Companions × Pandora 1.2.6, and Autopilot AI Gen 85.

A Battle Brothers mod collection built around the Pale Sovereign origin and extensions for Reforged. The origin follows a necromancer rebuilding a company with permanent undead, branching progression, original events, skills, artwork, and campaign mechanics.

## Features

- Choose between the Champion and Scourge paths, each with its own undead progression and resources. Permanent undead promotion is exclusive to the Champion path.
- Recruit and develop permanent undead — including the **Unrooted Ghost** spirit unit (`V1.8.0`, Physical Immunity, weapon-only/no-armor/no-offhand, 10 ghost traits, 7-tier `pg.pale_undead_ghost` perk tree, Champion-exclusive 6-branch T2/T3 promotion, **7 distinct pure-spirit visual silhouettes across T1 → T2 → T3 with 10 heads × 5 armorless/robeless pure-ectoplasm bodies per unit [105 sprites / 350 combinations]** in `pale_ghost_bodies.brush` + `pale_ghost_heads.brush`, and universal undead immunity to Reforged's `rf_naked` penalty) — with **full unhalved level-up attribute & talent-star growth** after Tier-2/3 promotion, **unified promotion level-deduction & XP-fraction preservation across all 4 families including Ranged Skeletons** (`Lv − 6`, or `Lv − 4` with Rank-3 Embalmer), a **3-second skippable Plan-A promotion evolution animation** (real-time pre/post portrait morph, hand-painted rotating bone-rune sigil `pale_promo_sigil.png`, GPU Canvas `source-atop` white-silhouette cadence, family/tier color palettes & shockwave burst, synced SFX, click/`Esc`/`Space` skip), a unified permanent-undead Bravery ladder (**80 / 90 / 100**, raised corpse zombies fixed at **80** Bravery), rebalanced Tier-1/2/3 unit stats, reworked Pandora-style Pale Sovereign retinue followers (6-level/3-rank progression, family-specific buffs, zero AP reduction), wild-camp named-item-chance drops with automatic post-battle popup events (`遗址古藏`, `营地密藏`, `两把军铲`), Tier-1 Soulbound buffs (`+10 HP / +8 MAtk / +5 MDef` non-blood), `45%` HP + death-remaining armor Necro Raise, `2`-point Embalmed Corpse renewal cost for Mentor Zombie/Skeleton summons (reduced from `3`), Scourge Staff `4 AP` Weaken, `12` Preserved Corpse default promotion cost, and BBFusion melee weapon **Reach** affixes (`-1` to `+3`, synced with Reforged's tooltip & combat reach).
- Face the **Pale Crusaders (`净世圣教军`)** hostile faction and conquer their unique non-respawning legendary headquarters **`净世圣廷` (`Pale Crusader Sanctum`, `V1.9.0`)** — exclusively active during Pale Sovereign campaigns after taking your path oath, featuring 6 escalating crusade patrol tiers (`150–500` resources), 11 custom Crusader troop types (including High Inquisitor Aurelius and Paladin Champions), `pale_holy_fire` tactical tile effects, 12 custom Crusader skills, 10 legendary/named Crusader weapons, shields & armors (with undead-equip restrictions & Desecration ritual), 4 new Soul-Devour traits, and the Day-100+ endgame ambition **「报仇雪恨」 (`avenge_sanctum`)** granting 500 renown, crowns/gold/relics, +15 reserve cap & reserve, halved Desecration costs, +10% damage vs Crusaders, and −15% holy damage taken.
- Explore original events, ambitions, artwork, skills, and campaign mechanics, including an undead stronghold, oil-painted event banners, and **79** total 2K (`2560×1440`) oil-painted loading screens (covering Pale Sovereign scenes, Rise of Davkul camps/roamers across all origins, and V1.9.0 Crusader patrols & Sanctum battles).
- Balanced wild beast & undead companions (V1.6.0+): default max HP of wild beast and undead pets is reduced by 40% vs their enemy templates; pets acquired via Tame or Necro Bind roll 1 random permanent injury (configurable via MSU toggle `PetTamePermanentInjury`, default ON; rendered on a dedicated tooltip row; removable at the Camp of the Dead for 8 Embalmed Corpses; store-bought dogs, crafted Warwolf/Dreadwolf, unique wolf Ghost, and chain-acquired units remain unchanged).
- Use the bundled Autopilot improvements (**Gen 85 Real-Physics & Enemy-BC RTX 4090 Plan B**: `10.0M` dual-head antisymmetric True Afterstate `HexAfterstateNetGen84(F_ENT=54)` TensorRT FP16 engine [`gen85_afterstate.pt` / `gen85_afterstate.onnx` / `gen85_afterstate_head.bin`, exact `0.00e+00` GPU antisymmetry, `B=64 P50=4.326 ms`, PyTorch vs TRT FP16 `max_val_err=0.00020`] paired with live `micro_rollout.nut` `[SkillSlot; 8]` + 4-hex living Banner `+10% Resolve` aura + weapon multiplier direct pass [`protocol_version="gen85.skillslot8_ebc.v1"`], mandatory pure-CPU Enemy Behavior Cloning `enemy_bc_v1.bin` trained on 80 live battles [`9,438` enemy turns, Holdout Top-1 `+18.6 pp`, `10.6%` single-core overhead], lockless `GpuBatcher` zero-bias sampler [`186.5 nodes/s`], unified pure-Rust decision & full-battle evaluator `plan_b_eval.rs` [`K=32`, `Q_sym`, `leaf_mode=4`, `m=7.6/7.2`, `30/30` Rust tests PASS], ONE-SHOT pure-Rust `blind300_gen85` `292/300 = 97.33%` [`+5` net wins and `-0.160` CoreDead vs Frozen Gen 84, `Pale +4.0pp`, `Beasts +7.5pp`, `TO=0`], `24+1` live verification `18/24 (75.0%)` online natural wins [`16/20 = 80.0%` across 5 living origins, `2,978/2,978` Plan B hits, `0` HTTP timeouts, `0` local mod/AI script errors; offline Plan A `1/1`, `stepMax=1.303 ms`], and dual Live-Replay Diff over `2,991` live `skSlots` frames eliminating `Orcs_Enemy_Warcry` OOS [`106→0`], cutting special-skill mismatches by `-44.5%`, and lifting `Southern` `21.1%→44.0%` & `AncientUndead` `29.8%→45.5%`) alongside the pure-Squirrel Plan A foundation (`G82LivingTactics = true`, strictly public-observation Fog-of-War discipline, multi-step cross-round micro-rollout evaluation, Round-1 shield-bait screening, O(1) zero-tempo-loss ranged move-then-shoot, Reach-2 safe pre-surround, flat-ground melee 2-hex opening retreat kite, role-safe Rotation, frontline threat-hotspot summon/raise, smart break-free deferral, stamina-locked Mentor Recover, and faction-specific counter-tactics).
- World-map beast/vampire champions (`Spider`, `Serpent`, `Vampire`, `DirewolfHIGH`, `GhoulHIGH`, `Lindwurm`) now always spawn as true champions in combat from Day 1 (Black Pyramid Day-200 and stack downgrade gates removed).
- Configure 22 built-in MSU module switches and 4 per-terrain world vision sliders to tune rules, UI helpers, and campaign mechanics.

This repository contains the source and build tooling for four local bundles:

| Bundle | Contents |
| --- | --- |
| `zz_local_integration.zip` | Pale Sovereign origin and cross-mod integrations |
| `zz_local_rules.zip` | Local gameplay rules, including background-specific perks |
| `zz_local_campaign.zip` | Campaign and content mods, including siege content |
| `zz_local_interface.zip` | Interface and utility mods |

The collection was developed for the GOG release of Battle Brothers 1.5.2.3 with Reforged 0.9.3, Modern Hooks 0.7.0, and the other dependencies listed in [Readme.txt](Readme.txt). The existing `Readme.txt` describes a separate prebuilt distribution; its installation instructions and included files do not describe this source repository.

## Distribution versions

The prebuilt V1.8.0 distribution package is published in [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases) (if you find this project interesting, a GitHub star is much appreciated — 觉得有意思的话，希望大家能点一个 GitHub star) and documented in [Readme.txt](Readme.txt). The recommended launcher edition bundles the launcher, `zdata_cn.zip`, **and the zero-dependency standalone Gen 81 Plan B AI backend (`plan_b_ai\` + one-click `启动战场兄弟_含AI后端.bat`)**. These prebuilt packages and their third-party dependencies are not stored in the Git tree itself, but are uploaded to Releases alongside source updates. Refer to `Readme.txt` for the full V1.7.0 → V1.8.0 changelog, requirements, and installation steps.

## Autopilot AI: Built-in Plan A & Gen 85 Plan B Backend

**Works with all origins**: both built-in Plan A and the Gen 85 Plan B AI backend work across **every campaign origin** — not just Pale Sovereign — including all **vanilla origins**, **Reforged origins**, and other expansion origins (Mercenaries, Peasant Militia, Gladiators, Lone Wolf, Rise of Davkul, Druid, Swordmaster, etc.).

*(Note: the earlier prebuilt `V1.8.0` archive on GitHub Releases shipped with Gen 81 weights; building from current `main` upgrades the mod collection to V1.9.0 and Autopilot AI to Gen 85.)*

| Mode | Location & Dependencies | How to Launch | Highlights |
| --- | --- | --- | --- |
| **Built-in Plan A (Gen 82–85)** | Bundled inside `data\zz_local_rules.zip` (pure Squirrel, zero external process) | Double-click `bb-launcher-gog.exe` | Promoted living/squad tactics (`G82LivingTactics = true`) + five-gate Gen 75 foundation + `G78ShieldBashUnban` + `rf_second_wind` sync + public `Squad Focus Blackboard` (`stepMax ~1.3 ms` offline) |
| **Gen 85 Plan B Backend** | Native `plan_b_server.exe` + `onnxruntime.dll` + `gen85_afterstate.onnx` / `gen85_afterstate_head.bin` + `enemy_bc_v1.bin` (**no Python, Rust, or PyTorch required** for standalone binary) | Launch via `启动战场兄弟_含AI后端.bat` (or run `plan_b_server.exe --port 18765`) | Gen 85 `K=32` 24-core Rust IS-MCTS (`[SkillSlot; 8]` live direct pass + 4-hex Banner aura + pure-CPU Enemy BC `enemy_bc_v1.bin`, `Q_sym`, `leaf_mode=4`, `m=7.6/7.2`, `500/780 ms` dynamic budget, opt-in default-OFF `--dump-live-diff` audit hook) + `10.0M` dual-head antisymmetric True Afterstate network (`B=64 P50=4.326 ms` TRT FP16, ONE-SHOT pure-Rust `blind300_gen85` `292/300 = 97.33%` [`+5` net wins / `-0.160` CoreDead vs G84], `18/24` live natural wins [`16/20 = 80.0%` living], `2,978/2,978` hits, `0` timeouts / `0` script errors); auto-accelerates via **TensorRT FP16 / CUDA** or falls back to **CPU** |

- **Verify Plan B is active**: visit `http://127.0.0.1:18765/health` after launch and confirm `"ok": true`, `"engine": "gen85_rust_4090_afterstate_10m"`, `"enemy_bc_loaded": true`, `"protocol_version": "gen85.skillslot8_ebc.v1"`, and `"ranker_ready": true` (`"ep"` shows the active execution provider).
- **Building from source (developers & telemetry)**:
  - Standalone zero-dependency binary: run `cargo build --release --no-default-features --bin plan_b_server` inside `tools/headless_bb_rs`;
  - Python telemetry & benchmark server: install `numpy`, `numba`, `torch`, `onnxruntime-gpu`, `maturin`, run `maturin develop --release` inside `tools/headless_bb_rs`, then run `python -m tools.headless_bb.rollout_server --port 18765 --dump-telemetry-dir tools/headless_bb/data/live_telemetry` from the repo root.

## Source layout

- `integration/`, `rules/`, `campaign/`, and `interface/`: maintained mod modules and integrations (including modular Autopilot scripts under `rules/perks/mod_bg_unique_perks/autopilot/`).
- `patches/`: patches applied by the build.
- `art/`: artwork and reference material.
- `tools/`: AI benchmark observers, the `headless_bb/` Python Battle Brothers + Reforged tactical simulator (`policies/`, `ml/ranker_net.py`, `plan_b_policy.py`, `rollout_server.py`), and the `headless_bb_rs/` Rust (`PyO3`/`maturin`) 24-core Belief-State IS-MCTS & procedural battle generator core.
- `manifest.json`: source archive names, checksums, conflicts, modules, and output bundles.
- `build.py` and `deploy.py`: build and local deployment tools.

## Building

Python 3.11 or later is required. The build also requires the original source ZIP archives listed in `manifest.json`, with matching SHA-256 hashes, in the following path relative to the parent of this repository:

```text
data_removed_mods/整合前_20261120/packages/
```

Those source archives and the game dependencies are **not included** in this repository. The scripts expect the repository to sit alongside that `data_removed_mods` directory; a clone alone is not sufficient to reproduce the bundles. With the required inputs in place, use:

```bash
python build.py audit --profile modular
python build.py build --profile modular
python build.py verify --profile modular
```

Build outputs are written to `dist/modular/`. `deploy.py` is intended for the original local game directory layout and changes installed game files; inspect it and back up saves and existing mods before using it elsewhere.

## License and third-party material

Original material that the copyright holder has the right to license is offered under the [MIT License](LICENSE). This collection also contains third-party mods and modified third-party material; their authors' terms still apply. See [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt) and `manifest.json`. Permission to redistribute or relicense each third-party component has not been verified.

Battle Brothers and Reforged are the property of their respective owners. This is an unofficial fan project.
