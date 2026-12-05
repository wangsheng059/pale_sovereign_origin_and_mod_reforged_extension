# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

The current source builds early development release V1.7.0 (2026-12-05) with Pale Sovereign 1.7.16, Background Perks 1.6.20, Necromancy × Companions 1.6.5, Companions × Pandora 1.2.6, and Autopilot AI Gen 80.

A Battle Brothers mod collection built around the Pale Sovereign origin and extensions for Reforged. The origin follows a necromancer rebuilding a company with permanent undead, branching progression, original events, skills, artwork, and campaign mechanics.

## Features

- Choose between the Champion and Scourge paths, each with its own undead progression and resources. Permanent undead promotion is exclusive to the Champion path.
- Recruit and develop permanent undead, with dedicated perks, traits, stories, and promotion branches.
- Explore original events, ambitions, artwork, skills, and campaign mechanics, including an undead stronghold.
- Rise of Davkul camps and roaming cultists have separate oil-painted battle entry and return screens for all campaign origins (75 total 2K loading artworks).
- Balanced wild beast & undead companions (V1.6.0+): default max HP of wild beast and undead pets is reduced by 40% vs their enemy templates; pets acquired via Tame or Necro Bind roll 1 random permanent injury (configurable via MSU toggle `PetTamePermanentInjury`, default ON; rendered on a dedicated tooltip row; removable at the Camp of the Dead for 8 Embalmed Corpses; store-bought dogs, crafted Warwolf/Dreadwolf, unique wolf Ghost, and chain-acquired units remain unchanged).
- Use the bundled Autopilot improvements (Gen 80 Unified RTX 4090 Full-Ecosystem Plan B: `~4.15M` single-track `1B` True Afterstate `HexAfterstateNetGen79(d=256, H=8, L=4, ff=1024)` TensorRT FP16 8-bucket engine [`gen80_afterstate_4m.pt` / `gen80_afterstate_4m.onnx` / `gen80_afterstate_head.bin`, `N=32 B=64 Min=1.28 ms`, `N=64 B=64 Min=2.75 ms`, exact `0.00e+00` GPU antisymmetry, `CRN64 PairAUC=67.22%`, `CRN32=59.76%`, `ValMAE=0.2008`, `1B-vs-2B MAE=0.0111`] with zero ecosystem special cases and unified full-depth 2–6 ply visit-gated internal NN priors across Pale/Pure-Living/Beasts/19v19 Mirrors + strictly zero-sum normalized symmetric `Q_sym` Layer-2 MCTS reward + complete Reforged 0.9.3 / MV / Pale Sovereign rules-audit alignment across Python, Rust PyO3 24-core engine `tools/headless_bb_rs/`, and Squirrel live bridge [mid-battle stat unbaking, archer melee sidearm swap, exact `shM/shR/shC` serialization] + retired `Player 1` replaced by representative Pure-Living Track B [`snapshots_living_track_b_v1.json`, 100 maps] + frozen Plan A pure-Squirrel foundation [five-gate Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` sync] + live CoherentGT HTTP/1.1 `tools/headless_bb/rollout_server.py` coprocessor [Holdout 162 `50.62%→58.02% (+9.19)`, Track D 72 `+0.27` 0 flip losses, Mirror_HO 10 `60.0%/59.74 (+9.22)`, 390ms Stress `Max=366.2 ms <= 400 ms / 860 sims`; ONE-SHOT `Blind80` 62 battles PvE56 `60.7%→66.1% (+5.76 vs Plan A, +2.30 vs Gen 79)`, Living+Beasts20 `75.0%→85.0% (+10.78 vs Plan A, +17.46 vs Gen 79)`; 10+1 live acceptance `1,007/1,007` Plan B hits, server `Max=286.5 ms / AvgSims=834.0`, live fair 19v19/20v20 mirrors `4/4 (100% WIN)`, standalone Beasts `2/2 (0 dead)`, offline Plan A `planB=0 / stepMax=4.28 ms`]) for strictly public-observation Fog-of-War discipline, multi-step cross-round micro-rollout evaluation, Round-1 shield-bait screening, O(1) zero-tempo-loss ranged move-then-shoot, Reach-2 safe pre-surround, flat-ground melee 2-hex opening retreat kite, role-safe Rotation, frontline threat-hotspot summon/raise, smart break-free deferral, stamina-locked Mentor Recover, and faction-specific counter-tactics.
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

The prebuilt V1.7.0 distribution package is published in [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases) (if you find this project interesting, a GitHub star is much appreciated — 觉得有意思的话，希望大家能点一个 GitHub star) and documented in [Readme.txt](Readme.txt). The recommended launcher edition uses the bundled launcher and `zdata_cn.zip`. These prebuilt packages and their third-party dependencies are not stored in the Git tree itself, but are uploaded to Releases alongside source updates. Refer to `Readme.txt` for the full V1.6.0 → V1.7.0 changelog, requirements, and installation steps.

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
