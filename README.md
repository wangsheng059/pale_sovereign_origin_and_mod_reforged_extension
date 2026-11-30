# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

The current source builds on early development release V1.5.0 (2026-11-29) with Pale Sovereign 1.7.16, Background Perks 1.6.20, and Companions × Pandora 1.2.5.

A Battle Brothers mod collection built around the Pale Sovereign origin and extensions for Reforged. The origin follows a necromancer rebuilding a company with permanent undead, branching progression, original events, skills, artwork, and campaign mechanics.

## Features

- Choose between the Champion and Scourge paths, each with its own undead progression and resources. Permanent undead promotion is exclusive to the Champion path.
- Recruit and develop permanent undead, with dedicated perks, traits, stories, and promotion branches.
- Explore original events, ambitions, artwork, skills, and campaign mechanics, including an undead stronghold.
- Rise of Davkul camps and roaming cultists have separate oil-painted battle entry and return screens for all campaign origins.
- Use the bundled Autopilot improvements (through Gen 64) for multi-step cross-round micro-rollout evaluation, distance-gated frontline & Fog-of-War HoldLine discipline, two-sided morale & dynamic combat-power regime assessment, role-safe Rotation (including Bound Triarius rescue & Scourge mortal-pet protection), frontline threat-hotspot summon/raise & 7-AP Bound Fallen Knight placement, Ancient phalanx seam breach & pure-skeleton Corpse Explosion combo, Nomad sand-blinded 100%-hit net & dodge-elite focus lock, anti-Adrenaline next-round turn-order crossover & stamina discipline, counterfactual skill EV, and fast endgame cleanup.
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

The prebuilt V1.5.0 distribution packages are published in [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases) and documented in [Readme.txt](Readme.txt), with two variants: the recommended launcher edition uses the bundled launcher and `zdata_cn.zip`; the launcher-free variant uses a customized Chinese localization ZIP and runs the game's native Win32 client. These prebuilt packages and their third-party dependencies are not stored in the Git tree itself, but are uploaded to Releases alongside source updates. Refer to `Readme.txt` for the full V1.4.0 → V1.5.0 changelog, requirements, and installation steps for each variant.

## Source layout

- `integration/`, `rules/`, `campaign/`, and `interface/`: maintained mod modules and integrations (including modular Autopilot scripts under `rules/perks/mod_bg_unique_perks/autopilot/`).
- `patches/`: patches applied by the build.
- `art/`: artwork and reference material.
- `tools/`: AI benchmark observers and the `headless_bb/` headless Battle Brothers + Reforged tactical simulator (with modular tactical policies under `tools/headless_bb/policies/`).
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
