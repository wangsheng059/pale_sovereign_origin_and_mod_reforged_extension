# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

The current source builds early development release V2.0.0 (updated 2026-12-10) with Pale Sovereign 2.0.0, Background Perks 1.6.20, Necromancy × Companions 1.6.5, Companions × Pandora 1.2.6, and Autopilot AI Gen 86.

A Battle Brothers mod collection built around the Pale Sovereign origin and extensions for Reforged. The origin follows a necromancer rebuilding a company with permanent undead, branching progression, original events, skills, artwork, and campaign mechanics.

## Features

- Choose between the Champion and Scourge paths, each with its own undead progression and resources. Permanent undead promotion is exclusive to the Champion path.
- Recruit and develop permanent undead — including the **Unrooted Ghost** spirit unit (Physical Immunity, weapon-only/no-armor/no-offhand, 10 ghost traits, 7-tier `pg.pale_undead_ghost` perk tree, Champion-exclusive 6-branch T2/T3 promotion, **7 distinct pure-spirit visual silhouettes across T1 → T2 → T3 with 10 heads × 5 armorless/robeless pure-ectoplasm bodies per unit [105 sprites / 350 combinations]** in `pale_ghost_bodies.brush` + `pale_ghost_heads.brush`, **mist dissipation on death with zero corpse and non-resurrectable guarantee**, and universal undead immunity to Reforged's `rf_naked` penalty) — with **full unhalved level-up attribute & talent-star growth** after Tier-2/3 promotion, **unified promotion level-deduction & XP-fraction preservation across all 4 families including Ranged Skeletons** (`Lv − 6`, or `Lv − 4` with Rank-3 Embalmer), a **3-second skippable Plan-A promotion evolution animation** (real-time pre/post portrait morph, hand-painted rotating bone-rune sigil `pale_promo_sigil.png`, GPU Canvas `source-atop` white-silhouette cadence, family/tier color palettes & shockwave burst, synced SFX, click/`Esc`/`Space` skip), a unified permanent-undead Bravery ladder (**80 / 90 / 100**, raised corpse zombies fixed at **80** Bravery), rebalanced Tier-1/2/3 unit stats, reworked Pandora-style Pale Sovereign retinue followers (6-level/3-rank progression, family-specific buffs, zero AP reduction, painterly-softened & resized campfire sprites with `free_slot z-index:20`, and immediate+catchup Gravedigger Chief XP & leveling), **318 custom undead `*_injured` torso damage overlays** (`pale_undead_injured.brush`), wild-camp named-item-chance drops with automatic post-battle popup events (`遗址古藏`, `营地密藏`, `两把军铲`), Tier-1 Soulbound buffs (`+10 HP / +8 MAtk / +5 MDef` non-blood), `45%` HP + death-remaining armor Necro Raise, `2`-point Embalmed Corpse renewal cost for Mentor Zombie/Skeleton summons, Scourge Staff `4 AP` Weaken, `12` Preserved Corpse default promotion cost, and BBFusion melee weapon **Reach** affixes (`-1` to `+3`, synced with Reforged's tooltip & combat reach).
- Face the **Pale Crusaders (`净世圣教军`)** hostile faction and conquer their unique non-respawning legendary headquarters **`净世圣廷` (`Pale Crusader Sanctum`)** — active during Pale Sovereign campaigns after taking your path oath (configurable via MSU `圣教军扩展`), featuring 6 escalating crusade patrol tiers (`150–500` resources), 11 custom Crusader troop types (including High Inquisitor Aurelius and Paladin Champions), `pale_holy_fire` tactical tile effects, 12 custom Crusader skills, 10 legendary/named Crusader weapons, shields & armors (with undead-equip restrictions & Desecration ritual), 4 new Soul-Devour traits, and the Day-100+ endgame ambition **「报仇雪恨」 (`avenge_sanctum`)** granting 500 renown, crowns/gold/relics, +15 reserve cap & reserve, halved Desecration costs, +10% damage vs Crusaders, and −15% holy damage taken.
- Explore original events, 9 original ambitions, oil-painted event banners, skills, and campaign mechanics, including an undead stronghold and **79** total 2K (`2560×1440`) oil-painted loading screens (covering Pale Sovereign scenes, Rise of Davkul camps/roamers across all origins, and Crusader patrols & Sanctum battles).
- Stability & cross-mod fixes: fixes post-battle combat-result softlock (Reforged 0.9.3 `rf_draugr_fane_location` missing `loot/` prefix + EIMO smart loot null guard), fixes unresponsive roster after recruiting multiple jars/captives (`PlaceInFormation == 255` self-healing in `asset_manager.getFormation()` + HSC formation fix), prevents Day-1 world-map beast/vampire champions from downgrading in combat, and adds dedicated undead sprites (`bgp_necro_bp_champions.brush`, 23 entries), wrappers, Accessories Companions pets, variant-preserving raise/coffin routing, and soul/soulbound support for Black Pyramid Direwolf Champions (`04/05`) and Mummy Champions (`08–13`).
- Balanced wild beast & undead companions (V1.6.0+): default max HP of wild beast and undead pets is reduced by 40% vs their enemy templates; pets acquired via Tame or Necro Bind roll 1 random permanent injury (configurable via MSU toggle `PetTamePermanentInjury`, default ON; rendered on a dedicated tooltip row; removable at the Camp of the Dead for 8 Embalmed Corpses; store-bought dogs, crafted Warwolf/Dreadwolf, unique wolf Ghost, and chain-acquired units remain unchanged).
- Use the bundled Autopilot improvements (**Gen 86 True-Armor & Empirical-Bayes Autonomous Plan B**: `10.0M` dual-head antisymmetric True Afterstate `HexAfterstateNetGen84(F_ENT=54)` TensorRT FP16 engine trained via 4-round True-Armor Bootstrap [`EI-1 → EI-4`, `gen86_soup55 = 0.55*EI-1 + 0.45*EI-4`: `gen86_afterstate.pt` / `gen86_afterstate.onnx` / `gen86_afterstate_head.bin`, exact `0.00e+00` 5-ecology GPU antisymmetry, `B=64 P50=4.168 ms`, `B=128 P50=5.718 ms`, PyTorch FP32 vs TRT FP16 `max_val_err=0.00052`], pure-CPU 16-candidate Enemy Behavior Cloning v2 `enemy_bc_v2.bin` [`6,860 B`, `MAX_EBC_CANDS=16`, Holdout NLL `0.9363` vs v1 `0.9624`, Top-1 `62.55%` (`+20.73 pp` vs hand-written), Top-3 `92.58%`, single-core overhead `11.21% < 15%`], Top-6 Paired-CRN + Empirical-Bayes shrinkage gate `EB(z=0.75, tie=0.50, min_adv=0.50)` [`DEFAULT_ENABLE_FAST_SCREEN = false`, lifting effective override rate from `~5.9%` to `20.8%–27.3%` while suppressing Winner's Curse], 12-worker concurrent `eval_battles_batch_rs` [`4.15×` speedup, `37/37` Rust tests PASS], 7 P0–P2 live/Rust physics & UX fixes [`tq` inheritance fix lifting real-game `nonempty_tq` `0%→99.12%`, `HOLD_PASS` `kind=57`, `spearwall` `2..=4` hexes (`0` empty 5–6 hex overrides), `slot_ap_fat` unification, pure-melee `HoldLine` + `0-AP` solo `move_engage` block (`0` violations), `planb_stow_offhand` `WeaponToEquip` + per-round repeat guard, top-level `AfterHooks` Reforged `TimeUnit.Virtual` schedule/teleport arity guard, and decoupling online Plan B from `bgpMicroRollout` so online Plan B activates whenever `ServerOnline && bgpSmartFrontline` while `bgpMicroRollout` strictly controls offline Squirrel micro-rollout]; true-armor `dev96_gen86` `88.54% (85/96, CD=3.236, TO=0, +8.33 pp / -1.283 CD vs Frozen G85)`; ONE-SHOT true-armor `blind300_gen86` `78.00% (234/300, CD=4.375, Weakest=76.0% [+8.0 pp floor], +32.00 pp / -47.3% CD vs Plan A, -17.0% CD vs G85)`; pure-`aggro` `dev96` `83.33% (80/96, +4 wins / -1.211 CD vs G85)`; Home+Away Fair Mirror `21W-2D-13L (61.1%, AvgAlive 4.28 vs 1.78)`; serial `435 ms` latency `P50=280.4 ms, P95=440.4 ms, Max=446.6 ms <= 500 ms`; real-game `24+1` verification `18/24 (75.0%, 24/24 completed)` online wins [`14/20` across 5 living origins with `micro=0` + `4/4` PaleSovereign, `3,207/3,207 = 100.0%` HTTP hits, `0` timeouts, `0` mod/AI script errors; offline Plan A `1/1`, `stepMax=3.468 ms`; Clean 19-ZIP smoke `0` errors]; and Bidirectional Live-Replay Diff over `3,183` live frames with `enemy_bc_v2.bin` achieving `55.1% (+1.8 pp)` exact enemy tile match, `0.90 (-0.05)` avg hex error, and `135 (-1)` special-skill mismatches) alongside the pure-Squirrel Plan A foundation (`G82LivingTactics = true`, strictly public-observation Fog-of-War discipline, multi-step cross-round micro-rollout evaluation, Round-1 shield-bait screening, O(1) zero-tempo-loss ranged move-then-shoot, Reach-2 safe pre-surround, flat-ground melee 2-hex opening retreat kite, role-safe Rotation, frontline threat-hotspot summon/raise, smart break-free deferral, stamina-locked Mentor Recover, and faction-specific counter-tactics).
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

The prebuilt V2.0.0 distribution package is published in [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases) (if you find this project interesting, a GitHub star is much appreciated — 觉得有意思的话，希望大家能点一个 GitHub star) and documented in [Readme.txt](Readme.txt). It bundles the `bb-launcher-gog.exe` launcher, `zdata_cn.zip`, **and the zero-dependency standalone Gen 86 Plan B AI backend (`plan_b_ai\` + one-click `启动战场兄弟_含AI后端.bat`)**. These prebuilt packages and their third-party dependencies are not stored in the Git tree itself, but are uploaded to Releases alongside source updates. Refer to `Readme.txt` for the full changelog, requirements, and installation steps.

## Autopilot AI: Built-in Plan A & Gen 86 Plan B Backend

**Works with all origins**: both built-in Plan A and the Gen 86 Plan B AI backend work across **every campaign origin** — not just Pale Sovereign — including all **vanilla origins**, **Reforged origins**, and other expansion origins (Mercenaries, Peasant Militia, Gladiators, Lone Wolf, Rise of Davkul, Druid, Swordmaster, etc.).

| Mode | Location & Dependencies | How to Launch | Highlights |
| --- | --- | --- | --- |
| **Built-in Plan A (Gen 82–86.3)** | Bundled inside `data\zz_local_rules.zip` (pure Squirrel, zero external process) | Double-click `bb-launcher-gog.exe` | Promoted living/squad tactics (`G82LivingTactics = true`) + five-gate Gen 75 foundation + `G78ShieldBashUnban` + `rf_second_wind` sync + public `Squad Focus Blackboard` + Gen 86.1–86.3 opening, fog-memory, high-ground & Mentor squad-cohesion hotfix (disables R1 flat retreat when Plan B is online / latches once when offline, wires `ObsEnemies` memory into `HoldLine`, `HoldingHighGroundDef`, `FALLBACK_REAR`, high-ground regroup & `shouldSuppressEngageRanged` so Mentor and teammates never rush into fog when enemies slip out of sight, anchors high-ground elevation baseline to enemy/remembered levels when 100% of squad climbs `Level=1`, unified passive-camp fog stall-break, full-speed Mentor advancing-melee centroid follow `2–3` hexes behind the marching line in both visible & fog phases, direction-invariant `StallBroken`, `±6/±5` sparse terrain box + `minFoeDist <= 10` Plan B coverage, and dual-engine Mentor & High-Ground Line Lock) + decoupled MSU toggles (`bgpSmartFrontline` enables smart frontline & online Plan B whenever `plan_b_server.exe` is online; `bgpMicroRollout` strictly controls offline Squirrel micro-rollout; `stepMax ~3.5 ms` offline) |
| **Gen 86 Plan B Backend** | Native `plan_b_server.exe` + `onnxruntime.dll` + `gen86_afterstate.onnx` / `gen86_afterstate_head.bin` + `enemy_bc_v2.bin` (**no Python, Rust, or PyTorch required** for standalone binary) | Launch via `启动战场兄弟_含AI后端.bat` (or run `plan_b_server.exe --port 18765`) | Gen 86 `K=32` 24-core Rust IS-MCTS (`[SkillSlot; 8]` live direct pass + 4-hex Banner aura + pure-CPU 16-candidate Enemy BC v2 `enemy_bc_v2.bin`, Top-6 Paired-CRN + Empirical-Bayes shrinkage gate `EB(z=0.75, tie=0.50, min_adv=0.50)`, `DEFAULT_ENABLE_FAST_SCREEN = false`, `435/780 ms` dynamic budget, opt-in default-OFF `--dump-live-diff` audit hook) + `10.0M` True-Armor `gen86_soup55` dual-head antisymmetric True Afterstate network (`B=64 P50=4.168 ms` TRT FP16, true-armor `dev96_gen86` `88.54% (85/96, CD=3.236)`, ONE-SHOT true-armor `blind300_gen86` `78.00% (234/300, CD=4.375, Weakest=76.0%, +32.00 pp / -47.3% CD vs Plan A)`, Fair Mirror `21W-2D-13L (61.1%)`, real-game `24+1` `18/24` wins [`14/20` living + `4/4` Pale], `3,207/3,207` hits, `0` timeouts / `0` script errors); auto-accelerates via **TensorRT FP16 / CUDA** or falls back to **CPU** |

- **Verify Plan B is active**: visit `http://127.0.0.1:18765/health` after launch and confirm `"ok": true`, `"engine": "gen86_rust_4090_afterstate_10m"`, `"enemy_bc_loaded": true`, `"protocol_version": "gen85.skillslot8_ebc.v1"`, and `"ranker_ready": true` (`"ep"` shows the active execution provider).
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
