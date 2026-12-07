# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

The current source builds early development release V1.8.0 (updated 2026-12-06) with Pale Sovereign 1.8.0, Background Perks 1.6.20, Necromancy × Companions 1.6.5, Companions × Pandora 1.2.6, and Autopilot AI Gen 82.

A Battle Brothers mod collection built around the Pale Sovereign origin and extensions for Reforged. The origin follows a necromancer rebuilding a company with permanent undead, branching progression, original events, skills, artwork, and campaign mechanics.

## Features

- Choose between the Champion and Scourge paths, each with its own undead progression and resources. Permanent undead promotion is exclusive to the Champion path.
- Recruit and develop permanent undead — including the new **Unrooted Ghost** spirit unit (`V1.8.0`, Physical Immunity, weapon-only/no-armor/no-offhand, 10 ghost traits, 7-tier `pg.pale_undead_ghost` perk tree, Champion-exclusive 6-branch T2/T3 promotion, right-facing high-opacity custom sprites, and universal undead immunity to Reforged's `rf_naked` penalty) — alongside reworked Pandora-style Pale Sovereign retinue followers (6-level/3-rank progression, family-specific buffs, zero AP reduction), wild-camp named-item-chance drops with automatic post-battle popup events (`遗址古藏`, `营地密藏`, `两把军铲`), Tier-1 Soulbound buffs (`+10 HP / +8 MAtk / +5 MDef` non-blood), `45%` HP + pre-death remaining armor Necro Raise, Scourge Staff `4 AP` Weaken, `12` Preserved Corpse default promotion cost, and BBFusion melee weapon **Reach** affixes (`-1` to `+3`, synced with Reforged's tooltip & combat reach).
- Explore original events, ambitions, artwork, skills, and campaign mechanics, including an undead stronghold.
- Rise of Davkul camps and roaming cultists have separate oil-painted battle entry and return screens for all campaign origins (75 total 2K loading artworks).
- Balanced wild beast & undead companions (V1.6.0+): default max HP of wild beast and undead pets is reduced by 40% vs their enemy templates; pets acquired via Tame or Necro Bind roll 1 random permanent injury (configurable via MSU toggle `PetTamePermanentInjury`, default ON; rendered on a dedicated tooltip row; removable at the Camp of the Dead for 8 Embalmed Corpses; store-bought dogs, crafted Warwolf/Dreadwolf, unique wolf Ghost, and chain-acquired units remain unchanged).
- Use the bundled Autopilot improvements (Gen 82 Adaptive-Margin `K=24` RTX 4090 Plan B: `8.87M` single-track `1B` True Afterstate `HexAfterstateNetGen82(d=320, H=8, L=6, ff=1280)` TensorRT FP16 zero-alloc pinned direct-pack engine [`gen82_afterstate_9m.pt` / `gen82_afterstate_9m.onnx` / `gen82_afterstate_head.bin`, `N=32 B=64 P50=2.65 ms`, `N=64 B=64 P50=3.65 ms`, `N=64 B=128 P50=7.05 ms <= 8.5 ms`, exact `0.00e+00` GPU antisymmetry across all 5 ecosystems, unbiased 34R `CRN64 ValMAE=0.1361`, `PairAUC=65.46% / SNR=69.26%`, `1B-vs-2B MAE=0.0048 <= 0.006`, PyTorch-vs-TRT `max_val_err=0.000078`, FoW `4/4 PASS`] with `K=24` root / `K=6..8` child action pool, loop-proof 2nd-action re-search, 6 public turn-synergy features + public `Squad Focus Blackboard`, Ironman `Q_sym` (`±145 / 130 / 30 / 25`), universal `Adaptive Margin` removing hardcoded `2.5x/2.75x` multipliers (`leaf_mode=4 / H=5 / blend=0.25`), `500 ms` live budget tier (`435 ms` Rust search + `160–260 ms` simple-step early stop + `750 ms` HTTP timeout), complete V1.8.0 + Reforged 0.9.3 3-end rules sync (`53/53` Rust probes PASS incl. Unrooted Ghost & 6 promotion branches), async `--dump-telemetry-dir` + MD5 leakage isolation (`import_live_telemetry.py`), one-click single-GPU launcher `启动战场兄弟_含AI后端.bat`, promoted Plan A Gen 82 pure-Squirrel foundation [`G82LivingTactics = true` on top of five-gate Gen 75 + `G78ShieldBashUnban` + `rf_second_wind`], and live CoherentGT HTTP/1.1 `plan_b_server.exe` / `rollout_server.py` coprocessor [offline gates: Holdout 162 `57.41%→59.88% (+4.09, TrackA_Pale 56.25%→62.50% [+8.94], TrackB_Living 54.00%→66.00% [+15.11])`, Track D 72 `44.44%→45.83% (+1.59)`, Mirror_HO 10 `60.0%/61.39 (+10.87 vs G75)` & `70.0%/71.65 vs G82A`, 500ms Stress `Max=472.1 ms <= 500 ms / AvgSims=1,664.8 / maxD=8`; ONE-SHOT 3-way `Blind82` 68 unseen battles (`seed_base=19101`, `overlap=0` vs Gen 65..81): `B82_ALL_68` `61.0%→68.4% (+8.92 vs G82A, +14/-9)`, `B82_All_PvE62` `61.3%→71.0% (+11.57 vs G82A, +13/-7)`, `B82_Scourge_Pale` `50.0%→77.8% (+32.69, +6/-1, t=+1.96)`, `B82_Pale_All42` `54.8%→66.7% (+13.74)`, `B82_Living_All20` `75.0%→80.0% (+6.99, GladElite12 100% [+31.29])`; `12+1` live final verification `8/12 (66.7%)` online wins incl. unseen `19101` Pale `2/2`, Ghost `V180_Ghost_Test` `2/2 (0 deaths)`, standalone Beasts `2/2`, unseen `19101` fair Mirror `1/2 (SYNC_AUDIT mismatches=0, net +0.50 alive)`, `1,530` server decisions with `0` timeouts, `0` local script errors, server `P50=325.6 ms / Max=486.9 ms <= 500 ms`, offline Plan A `planB=0 / stepMax=4.263 ms`]) for strictly public-observation Fog-of-War discipline, multi-step cross-round micro-rollout evaluation, Round-1 shield-bait screening, O(1) zero-tempo-loss ranged move-then-shoot, Reach-2 safe pre-surround, flat-ground melee 2-hex opening retreat kite, role-safe Rotation, frontline threat-hotspot summon/raise, smart break-free deferral, stamina-locked Mentor Recover, and faction-specific counter-tactics.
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

## Autopilot AI: Built-in Plan A & Gen 82 Plan B Backend

**Works with all origins**: both built-in Plan A and the Gen 82 Plan B AI backend work across **every campaign origin** — not just Pale Sovereign — including all **vanilla origins**, **Reforged origins**, and other expansion origins (living companies, Peasant Militia, Gladiators, Lone Wolf, Rise of Davkul, Druid, Swordmaster, etc.).

*(Note: the earlier prebuilt `V1.8.0` archive on GitHub Releases shipped with Gen 81 weights; building from current `main` upgrades both Plan A and Plan B to Gen 82.)*

| Mode | Location & Dependencies | How to Launch | Highlights |
| --- | --- | --- | --- |
| **Built-in Plan A (Gen 82)** | Bundled inside `data\zz_local_rules.zip` (pure Squirrel, zero external process) | Double-click `bb-launcher-gog.exe` | Promoted Gen 82 living/squad tactics (`G82LivingTactics = true`) + five-gate Gen 75 foundation + `G78ShieldBashUnban` + `rf_second_wind` sync + public `Squad Focus Blackboard` |
| **Gen 82 Plan B Backend** | Native `plan_b_server.exe` + `onnxruntime.dll` + `gen82_afterstate_9m.onnx` / `gen82_afterstate_head.bin` (**no Python, Rust, or PyTorch required** for standalone binary) | Launch via `启动战场兄弟_含AI后端.bat` (or run `plan_b_server.exe --port 18765`) | Full Gen 82 `K=24` 24-core Rust IS-MCTS (`maxD=8`, `500 ms` live budget tier with `160–260 ms` early stop) + `8.87M` 1B True Afterstate network + universal `Adaptive Margin`; auto-accelerates via **TensorRT FP16 / CUDA** or falls back to **CPU**; seamlessly falls back to Plan A if closed mid-session |

- **Verify Plan B is active**: visit `http://127.0.0.1:18765/health` after launch and confirm `"ok": true`, `"engine": "gen82_rust_4090_afterstate_9m"`, `"hard_cap_ms": 500`, and `"ranker_ready": true` (`"ep"` shows the active execution provider).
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
