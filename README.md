# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

The current source builds early development release V1.8.0 (2026-12-05) with Pale Sovereign 1.8.0, Background Perks 1.6.20, Necromancy × Companions 1.6.5, Companions × Pandora 1.2.6, and Autopilot AI Gen 81.

A Battle Brothers mod collection built around the Pale Sovereign origin and extensions for Reforged. The origin follows a necromancer rebuilding a company with permanent undead, branching progression, original events, skills, artwork, and campaign mechanics.

## Features

- Choose between the Champion and Scourge paths, each with its own undead progression and resources. Permanent undead promotion is exclusive to the Champion path.
- Recruit and develop permanent undead — including the new **Unrooted Ghost** spirit unit (`V1.8.0`, Physical Immunity, weapon-only/no-armor/no-offhand, 10 ghost traits, 7-tier `pg.pale_undead_ghost` perk tree, Champion-exclusive 6-branch T2/T3 promotion, right-facing high-opacity custom sprites, and universal undead immunity to Reforged's `rf_naked` penalty) — alongside reworked Pandora-style Pale Sovereign retinue followers (6-level/3-rank progression, family-specific buffs, zero AP reduction), wild-camp named-item-chance drops with automatic post-battle popup events (`遗址古藏`, `营地密藏`, `两把军铲`), Tier-1 Soulbound buffs (`+10 HP / +8 MAtk / +5 MDef` non-blood), `45%` HP + pre-death remaining armor Necro Raise, Scourge Staff `4 AP` Weaken, `12` Preserved Corpse default promotion cost, and BBFusion melee weapon **Reach** affixes (`-1` to `+3`, synced with Reforged's tooltip & combat reach).
- Explore original events, ambitions, artwork, skills, and campaign mechanics, including an undead stronghold.
- Rise of Davkul camps and roaming cultists have separate oil-painted battle entry and return screens for all campaign origins (75 total 2K loading artworks).
- Balanced wild beast & undead companions (V1.6.0+): default max HP of wild beast and undead pets is reduced by 40% vs their enemy templates; pets acquired via Tame or Necro Bind roll 1 random permanent injury (configurable via MSU toggle `PetTamePermanentInjury`, default ON; rendered on a dedicated tooltip row; removable at the Camp of the Dead for 8 Embalmed Corpses; store-bought dogs, crafted Warwolf/Dreadwolf, unique wolf Ghost, and chain-acquired units remain unchanged).
- Use the bundled Autopilot improvements (Gen 81 Value-Leaf RTX 4090 Plan B: `~4.15M` single-track `1B` True Afterstate `HexAfterstateNetGen79(d=256, H=8, L=4, ff=1024)` TensorRT FP16 zero-alloc pinned direct-pack engine [`gen81_afterstate_4m.pt` / `gen81_afterstate_4m.onnx` / `gen81_afterstate_head.bin`, `N=32 B=64 P50=1.15 ms`, `N=64 B=64 P50=2.47 ms`, exact `0.00e+00` GPU antisymmetry, unbiased soft-max `CRN64 ValMAE=0.1442` (`-38.6%` vs Gen 80), `1B-vs-2B MAE=0.0069`, `PyVal4=52.66%`, FoW `4/4 PASS`] with true `leaf_mode=5 / H=8` Value-Head leaf truncation, bit-exact `ParentLosCache`, `N>32` wave caps, complete `2026-12-05` 16-item Reforged 0.9.3 / MV / Pale Sovereign rules-audit alignment (`27/27` Rust+Python probes PASS), strictly zero-sum normalized symmetric `Q_sym` Layer-2 MCTS reward, async non-blocking `--dump-telemetry-dir` + MD5 leakage isolation (`import_live_telemetry.py`), one-click single-GPU launcher `启动战场兄弟_含AI后端.bat`, frozen Plan A pure-Squirrel foundation [five-gate Gen 75 + `G78ShieldBashUnban` + `rf_second_wind` sync], and live CoherentGT HTTP/1.1 `tools/headless_bb/rollout_server.py` coprocessor [7-gate verify: Holdout 162 `50.62%→53.70% (+4.55)`, Track D 72 `+0.38`, Mirror_HO 10 `60.0%/60.08 (+9.56)`, 390ms Stress `Max=340.4 ms <= 380 ms / AvgSims=1,443.0 / maxD=6`; ONE-SHOT 2-way `Blind81` 62 battles `B81_Pale_All36` `50.0%→66.7% (+20.54, +7/-1, z=+2.12, t=+2.15)` with `Scourge_Pale +3/-0`, `B81_All_PvE56` `58.9%→66.1% (+9.17)`, `B81_ALL_62` `59.7%→64.5%`, `Ov%=9.26%`, `Max=169.5 ms`; 10+1 live acceptance `8/10 (80.0%)` online wins incl. unseen `18101` fair 19v19/20v20 mirrors `2/2 (SYNC_AUDIT mismatches=0)` & standalone Beasts `2/2`, `926/926` Plan B hits, `0` timeouts, `0` errors, server `P50=224.8 ms / Max=303.9 ms`, offline Plan A `planB=0 / stepMax=4.488 ms`]) for strictly public-observation Fog-of-War discipline, multi-step cross-round micro-rollout evaluation, Round-1 shield-bait screening, O(1) zero-tempo-loss ranged move-then-shoot, Reach-2 safe pre-surround, flat-ground melee 2-hex opening retreat kite, role-safe Rotation, frontline threat-hotspot summon/raise, smart break-free deferral, stamina-locked Mentor Recover, and faction-specific counter-tactics.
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

## Autopilot AI: Built-in Plan A & Bundled Gen 81 Plan B Backend

**Works with all origins**: both built-in Plan A and the bundled Gen 81 Plan B AI backend work across **every campaign origin** — not just Pale Sovereign — including all **vanilla origins**, **Reforged origins**, and other expansion origins (living companies, Peasant Militia, Gladiators, Lone Wolf, Rise of Davkul, Druid, Swordmaster, etc.).

The V1.8.0 release package includes **both** modes out of the box:

| Mode | Location & Dependencies | How to Launch | Highlights |
| --- | --- | --- | --- |
| **Built-in Plan A** | Bundled inside `data\zz_local_rules.zip` (pure Squirrel, zero external process) | Double-click `bb-launcher-gog.exe` | Frozen five-gate Gen 75 foundation + `G78ShieldBashUnban` + `rf_second_wind` sync + cross-turn micro-rollout |
| **Bundled Gen 81 Plan B** | Bundled inside V1.8.0 ZIP under `plan_b_ai\` (native `plan_b_server.exe` + `onnxruntime.dll` + Gen 81 ONNX/head weights — **no Python, Rust, or PyTorch required**) | Extract `plan_b_ai\` and `启动战场兄弟_含AI后端.bat` to your Battle Brothers root folder, then double-click `启动战场兄弟_含AI后端.bat` | Full Gen 81 Value-Leaf (`leaf_mode=5 / H=8`) 24-core Rust IS-MCTS + 4.15M 1B True Afterstate network; auto-accelerates via **TensorRT FP16 / CUDA** if installed, or seamlessly falls back to bundled **CPU** (`~161 ms` on 38-unit 19v19 battles); auto-shuts down on game exit and seamlessly falls back to Plan A if closed mid-session |

- **Verify Plan B is active**: visit `http://127.0.0.1:18765/health` after launch and confirm `"ok": true`, `"engine": "gen81_rust_4090_afterstate_4m"`, and `"ranker_ready": true` (`"ep"` shows the active execution provider).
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
