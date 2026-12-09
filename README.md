# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

The current source builds early development release V1.9.0 (updated 2026-12-09) with Pale Sovereign 1.9.0, Background Perks 1.6.20, Necromancy × Companions 1.6.5, Companions × Pandora 1.2.6, and Autopilot AI Gen 84.

A Battle Brothers mod collection built around the Pale Sovereign origin and extensions for Reforged. The origin follows a necromancer rebuilding a company with permanent undead, branching progression, original events, skills, artwork, and campaign mechanics.

## Features

- Choose between the Champion and Scourge paths, each with its own undead progression and resources. Permanent undead promotion is exclusive to the Champion path.
- Recruit and develop permanent undead — including the **Unrooted Ghost** spirit unit (`V1.8.0`, Physical Immunity, weapon-only/no-armor/no-offhand, 10 ghost traits, 7-tier `pg.pale_undead_ghost` perk tree, Champion-exclusive 6-branch T2/T3 promotion, right-facing high-opacity custom sprites, and universal undead immunity to Reforged's `rf_naked` penalty) — alongside reworked Pandora-style Pale Sovereign retinue followers (6-level/3-rank progression, family-specific buffs, zero AP reduction), wild-camp named-item-chance drops with automatic post-battle popup events (`遗址古藏`, `营地密藏`, `两把军铲`), Tier-1 Soulbound buffs (`+10 HP / +8 MAtk / +5 MDef` non-blood), `45%` HP + death-remaining armor Necro Raise, `2`-point Embalmed Corpse renewal cost for Mentor Zombie/Skeleton summons (reduced from `3`), Scourge Staff `4 AP` Weaken, `12` Preserved Corpse default promotion cost, and BBFusion melee weapon **Reach** affixes (`-1` to `+3`, synced with Reforged's tooltip & combat reach).
- Face the **Pale Crusaders (`净世圣教军`)** hostile faction and conquer their unique non-respawning legendary headquarters **`净世圣廷` (`Pale Crusader Sanctum`, `V1.9.0`)** — exclusively active during Pale Sovereign campaigns after taking your path oath, featuring 6 escalating crusade patrol tiers (`150–500` resources), 11 custom Crusader troop types (including High Inquisitor Aurelius and Paladin Champions), `pale_holy_fire` tactical tile effects, 12 custom Crusader skills, 10 legendary/named Crusader weapons, shields & armors (with undead-equip restrictions & Desecration ritual), and 4 new Soul-Devour traits.
- Explore original events, ambitions, artwork, skills, and campaign mechanics, including an undead stronghold and **79** total 2K (`2560×1440`) oil-painted loading screens (covering Pale Sovereign scenes, Rise of Davkul camps/roamers across all origins, and V1.9.0 Crusader patrols & Sanctum battles).
- Balanced wild beast & undead companions (V1.6.0+): default max HP of wild beast and undead pets is reduced by 40% vs their enemy templates; pets acquired via Tame or Necro Bind roll 1 random permanent injury (configurable via MSU toggle `PetTamePermanentInjury`, default ON; rendered on a dedicated tooltip row; removable at the Camp of the Dead for 8 Embalmed Corpses; store-bought dogs, crafted Warwolf/Dreadwolf, unique wolf Ghost, and chain-acquired units remain unchanged).
- Use the bundled Autopilot improvements (**Gen 83 Cross-Origin `500 ms` RTX 4090 Plan B**: `8.87M` single-track `1B` True Afterstate `HexAfterstateNetGen82(d=320, H=8, L=6, ff=1280)` TensorRT FP16 zero-alloc pinned direct-pack engine [`gen83_afterstate_9m.pt` / `gen83_afterstate_9m.onnx` / `gen83_afterstate_head.bin`, exact `0.00e+00` GPU antisymmetry, FoW `4/4 PASS`] with end-to-end public turn-queue `tq`/`tqPart` ordering [`150/150` permutation invariance, `90/90` Wait parity], unified Quick Hands `kind=45` [`-2..-6`] 3-end decoding [`0/26` mismatch], relative PUCT horizon aligned to `32R` PvE / `40R` Mirror, live `cPool` + remaining per-battle auto-corpse-shot quota `csRem` + explicit `is_mirror` transmission, odd-q cube-coordinate `hex::has_los`, `+20%–32%` higher search throughput via `extract_public_cands_meta_only` + zero-copy board batching + static/decision-local Python geometry & `hc`/`ed` caches [`10/10` SHA-256 parity], `Dev-48`-promoted `strict_lcb` non-Pale PvE opening macro, complete V1.9.0 + Reforged 0.9.3 3-end rules sync [`53/53` Rust probes + `27` Python rule audits PASS], async `--dump-telemetry-dir` + MD5 leakage isolation [`import_live_telemetry.py` protecting `Train + Holdout + Dev + Blind`], one-click single-GPU launcher `启动战场兄弟_含AI后端.bat`, promoted Plan A pure-Squirrel foundation [`G82LivingTactics = true`], and live CoherentGT HTTP/1.1 `plan_b_server.exe` / `rollout_server.py` coprocessor [historical gates: Holdout 162 `57.41%→60.49% (+4.76, CD 5.69→5.12, TrackC EarlyPale 56.25%)`, Track D 72 `44.44%→47.22% (+4.02, CD 5.18→4.93)`, Sealed Blind82 `67.65% (Scourge 77.78%, AvgSims 904.3 [+31.6%])`, 500ms Stress `P95=442.0 ms / Max=445.9 ms <= 500 ms / AvgSims=2,004.2 / maxD=8`; ONE-SHOT `blind300` 300 unseen cross-origin PvE battles (`6 origins × 50`, `36` clusters, `overlap=0` across 44 files, `500 ms`): `67.33%` (`202/300`, `Cluster95 [60.58%, 73.96%]`, non-Orc `75.10%` [`187/249`]), reducing permanent brother deaths `CoreDead 4.540→4.152 (-0.388/battle)`, lifting weakest-origin floor `54.0%→60.0% (+6.0pp)` (`Mercenaries 54%→60%`, `PaleSovereign 58%→62%`, `Gladiators 72% [CD 2.88]`, `PeasantMilitia 70% [CD 5.00]`, `DavkulCultists 80%`), and increasing `AvgSims` `1,265.7→1,545.4 (+22.1%)` at `Max=480.4 ms <= 500 ms`; `24+1` live final verification `19/24 (79.17%)` natural online wins across all 6 origins (`Mercenaries 4/4`, `PeasantMilitia 16-man 4/4`, `DavkulCultists 4/4`, `LoneWolf 3/4`), `2,659/2,659` (`100%`) Plan B hits, `0` timeouts, `0` local mod/AI script errors, server `P50=235.6 ms / P95=466.0 ms / Max=482.3 ms <= 500 ms`, offline Plan A `planB=0 / stepMax=1.604 ms`]) for strictly public-observation Fog-of-War discipline, multi-step cross-round micro-rollout evaluation, Round-1 shield-bait screening, O(1) zero-tempo-loss ranged move-then-shoot, Reach-2 safe pre-surround, flat-ground melee 2-hex opening retreat kite, role-safe Rotation, frontline threat-hotspot summon/raise, smart break-free deferral, stamina-locked Mentor Recover, and faction-specific counter-tactics.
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

## Autopilot AI: Built-in Plan A & Gen 84 Plan B Backend

**Works with all origins**: both built-in Plan A and the Gen 84 Plan B AI backend work across **every campaign origin** — not just Pale Sovereign — including all **vanilla origins**, **Reforged origins**, and other expansion origins (Mercenaries, Peasant Militia, Gladiators, Lone Wolf, Rise of Davkul, Druid, Swordmaster, etc.).

*(Note: the earlier prebuilt `V1.8.0` archive on GitHub Releases shipped with Gen 81 weights; building from current `main` upgrades the mod collection to V1.9.0 and Autopilot AI to Gen 84.)*

| Mode | Location & Dependencies | How to Launch | Highlights |
| --- | --- | --- | --- |
| **Built-in Plan A (Gen 82–84)** | Bundled inside `data\zz_local_rules.zip` (pure Squirrel, zero external process) | Double-click `bb-launcher-gog.exe` | Promoted living/squad tactics (`G82LivingTactics = true`) + five-gate Gen 75 foundation + `G78ShieldBashUnban` + `rf_second_wind` sync + public `Squad Focus Blackboard` |
| **Gen 84 Plan B Backend** | Native `plan_b_server.exe` + `onnxruntime.dll` + `gen84_afterstate_10m.onnx` / `gen84_afterstate_head.bin` (**no Python, Rust, or PyTorch required** for standalone binary) | Launch via `启动战场兄弟_含AI后端.bat` (or run `plan_b_server.exe --port 18765`) | Gen 84 `K=32` 24-core Rust IS-MCTS (`Q_sym`, `leaf_mode=4`, `m=7.6`, `500/780 ms` dynamic budget, opt-in default-OFF `--dump-live-diff` audit hook) + `10.0M` dual-head antisymmetric True Afterstate network (`1.69M` EI-1+EI-2 nodes, `B=64 P50=3.228 ms` TRT FP16, `21/24 = 87.5%` live cross-origin natural wins, `0` timeouts / `0` script errors); auto-accelerates via **TensorRT FP16 / CUDA** or falls back to **CPU** |

- **Verify Plan B is active**: visit `http://127.0.0.1:18765/health` after launch and confirm `"ok": true`, `"engine": "gen84_rust_4090_afterstate_10m"`, `"model": "gen84_afterstate_10m.onnx"`, and `"ranker_ready": true` (`"ep"` shows the active execution provider).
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
