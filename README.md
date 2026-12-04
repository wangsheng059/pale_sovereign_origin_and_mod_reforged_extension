# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

The current source builds early development release V1.7.0 (2026-12-03) with Pale Sovereign 1.7.16, Background Perks 1.6.20, Necromancy × Companions 1.6.5, Companions × Pandora 1.2.6, and Autopilot AI Gen 78.

A Battle Brothers mod collection built around the Pale Sovereign origin and extensions for Reforged. The origin follows a necromancer rebuilding a company with permanent undead, branching progression, original events, skills, artwork, and campaign mechanics.

## Features

- Choose between the Champion and Scourge paths, each with its own undead progression and resources. Permanent undead promotion is exclusive to the Champion path.
- Recruit and develop permanent undead, with dedicated perks, traits, stories, and promotion branches.
- Explore original events, ambitions, artwork, skills, and campaign mechanics, including an undead stronghold.
- Rise of Davkul camps and roaming cultists have separate oil-painted battle entry and return screens for all campaign origins (75 total 2K loading artworks).
- Balanced wild beast & undead companions (V1.6.0+): default max HP of wild beast and undead pets is reduced by 40% vs their enemy templates; pets acquired via Tame or Necro Bind roll 1 random permanent injury (configurable via MSU toggle `PetTamePermanentInjury`, default ON; rendered on a dedicated tooltip row; removable at the Camp of the Dead for 8 Embalmed Corpses; store-bought dogs, crafted Warwolf/Dreadwolf, unique wolf Ghost, and chain-acquired units remain unchanged).
- Use the bundled Autopilot improvements (Gen 78 Paired-CRN LCB Macro/Atomic PUCT + 64-token `HexEntityRankerNet v3` single-track ONNX [Target-Token Gather + dest geometry, `1.10M` nodes, exact `0.00e+00` antisymmetric value head, `1.32–1.56 ms` CPU EP policy inference, frozen `gen78_ranker_4090.pt` / `gen78_ranker_v3.onnx` / `gen78_value_v3.onnx`] + Rust PyO3 24-core engine `tools/headless_bb_rs/` [64-actor capacity, balanced two-sided quota with enemy HVT preservation, $O(1)$ exact `even-q` axial distance, `ort` ONNX Runtime CUDA/CPU integration, `0.00%` hit-chance MAE] + frozen Plan A pure-Squirrel foundation [five-gate Gen 75 + `G78ShieldBashUnban` unbanning `actives.rf_shield_bash` for undead/high-fatigue shieldbearers vs heavy 2H elites] + live CoherentGT HTTP/1.1 `tools/headless_bb/rollout_server.py` Plan B coprocessor [live `350–400 ms` budget w/ simple-step early-stop under `550 ms` HTTP timeout; OOD Pale `Blind78` `regSw 3.12→0.06/game` & `-9.41→+1.17`; 10-battle full-ecosystem live acceptance `9/10` wins incl. first live Champion `13101 Nomad20` win, `945/945` Plan B hits, `0` timeouts, `Max=348.7 ms`; offline Plan A fallback `planBCalls=0`, `stepMax=7.18 ms`]) for strictly public-observation Fog-of-War discipline, multi-step cross-round micro-rollout evaluation, Round-1 shield-bait screening, O(1) zero-tempo-loss ranged move-then-shoot, Reach-2 safe pre-surround, flat-ground melee 2-hex opening retreat kite, role-safe Rotation, frontline threat-hotspot summon/raise, smart break-free deferral, stamina-locked Mentor Recover, and faction-specific counter-tactics.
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
