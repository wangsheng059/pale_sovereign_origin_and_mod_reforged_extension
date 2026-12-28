# Pale Sovereign Origin and Reforged Extension

[中文说明](README.zh-CN.md)

A **Battle Brothers** (`1.5.2.3` GOG) mod collection built around the **Pale Sovereign** necromancer origin, **Reforged 0.10.0** extensions, custom artwork, and a universal AlphaZero-style tactical Autopilot AI.

**V6.0 requires a new campaign.** Use Battle Brothers GOG 1.5.2.3 with Reforged 0.10.0, MSU 1.9.0 and Modern Hooks 0.7.0. Download the complete pack from [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases). [Readme.txt](Readme.txt) contains the Chinese installation guide and changelog.

## Highlights

- **Faction intelligence** lets you track patrols, supplies and reinforcements from the world map. Inspect noble strongholds, southern city-states, the Goblin Court and the Crusader Sanctum. Scout sieges, sabotage facilities or repair them after conquest. Houses use the heraldry assigned in each campaign. Northern and southern patrols draw on available stores. Pegasus scouts ride in the field, while Pegasus knights defend the castles. The map keeps its 140×140 base and the southern expansion. Convoy deadlines account for traversable routes.
- **Town trade and sieges** reward completed caravan deliveries with two points and peasant arrivals with one. Six points earn one prosperity level per town, at most once every ten days. Castle upgrade assaults at tiers two and three gain stronger troops after day 100. The last tier-four wave includes shield breakers and polearms.
- **Paid escorts** from factions and the undead stronghold serve for 15 days by default and share a cooldown of at least 10 days. A successful replacement sends the previous escort home. Early dismissal and losses preserve the cooldown.
- **Pale Sovereign** lets the mentor take the Champion or Scourge oath, raise permanent undead and Soulbound, and run a fortress with a Soul Furnace. Press `B` to manage the undead camp, captives and animal pens. Raising a netted enemy prevents duplicate capture. Recruits roll background-specific perk trees and may lack their former riding perk.
- **Soul binding** now covers 35 soul traits. The seven new fixed bosses resist resurrection but remain eligible for soul binding. City-state eagle archers yield the Giant Eagle soul. A noble Pegasus scout must be a champion riding a Royal Pegasus to yield its rider soul. The undead roster has 95 trait definitions, including 21 additions. Five new stories tie growth to camp events.
- **Cavalry and flight** span 66 mounts in 14 families, 29 bardings and 75 individual mount traits. Ordinary mounts have a 20% / 60% / 20% chance of starting with zero, one or two traits. Training or reforging can remove a marked drawback. A mount earns Veteran after 15 battle victories. Mounted bosses receive Champion Bloodline, while other champion riders roll a 25% chance.
  - Air-to-ground shots from flying mounts now apply −10, or −5 on giant eagles. Mounted Archery and movement penalties retain their previous values. Giant bats are size 5 and retain their ×1.00 dive impact multiplier. Giant spiders and their skeletal counterparts can wear obsidian chitin armor.
  - Mount Preparation has rider, mount and barding tabs. Pick a rider, then a mount or barding, to compare current and new values side by side; nothing changes until you confirm. If a swap takes someone else's mount, the footer names who will fight on foot. Other origins get the same button on the world map once they own a mount or barding.
  - Mounts have their own fatigue, spent by moving and charging. On a rider's turn, a strip at the bottom left shows mount durability, fatigue (with move and skill previews) and charge readiness; hovering any rider shows the same. Charge routes use boot and sword markers in green, yellow and red for safe, risky and dangerous.
  - **Formation charge** is available from Mounted Charge. Select at least three connected, player-controlled riders. Choose ground charge, aerial interception or dive, assign targets and landings, then confirm. Riders charge in initiative order and resume with their remaining action points. If a route fails, reassign the rider or keep their original turn. Formation charges require manual player control. Enemy AI and Autopilot charge individually.
  - **Impact damage** uses the mass of mount, rider and equipment against the defender’s effective mass. Frontal impact scales by the attacker's share of combined effective mass. Equal masses retain 50% of base impact. Large, giant and colossal size classes use base masses of 60, 185 and 270. Battle Forged adds 35% of worn helmet and body armor weight to the unit’s own mass in both directions. Shieldwall or Hold Steady increases defensive mass by 35% once. A 120° flank halves resistance and a 180° rear attack removes it. The weapon attack resolves separately.
- **Campaign scaling** starts after day 30 for the Pale Sovereign. The default curve accelerates on day 50. Normal enemy spawn budgets gain 95%, 133% and 164% on days 100, 200 and 350. Contracts use 75% of the increase. The soft cap moves from 900 to 1,188, with 40% of the excess retained. Factions draw on real supplies to strengthen the infantry line. Camps replenish local patrols towards a world target of 126 active parties by day 100.
- **Art and interface** include revised cavalry, airborne beasts, barding and wrecks. The mentor, permanent undead and Soulbound now appear in origin-specific scenes. The archive includes 111 loading screens and 210 event banners. The MSU settings pages have expanded Chinese localization.
- **Bosses and pets**. Northern and southern commanders now have distinct battlefield orders. Watch for Flamewing’s adjacent burn and second phase. Tamed and soulbound pets keep their innate actions and earned traits while losing enemy perks.
- **Tactical autopilot** supports every origin. Choose the built-in Plan A or the optional Plan B server. V6.0 keeps the Gen 92 model weights and updates simulation parameters for mount traits, wing injuries and aerial attacks. Earlier benchmark results apply to their original rulesets.

## Autopilot AI (All Origins)

| Mode | Requirements | How to Launch | Overview |
| --- | --- | --- | --- |
| **Built-in Plan A** | Bundled in `data\zz_local_rules.zip` (23 modular Squirrel scripts, zero external process) | Run `bb-launcher-gog.exe` | Public-observation squad tactics, high-ground/spearwall cohesion, ranged & caster discipline, and offline micro-rollout (`~1.8 ms` peak). |
| **Plan B AI Backend (Gen 92)** | Standalone `plan_b_server.exe` + `onnxruntime.dll` + frozen Gen 88 ONNX weights (`Model Soup Blend` + `G88H`) + 45-Expert 2L MoE Enemy BC v6.1 (`enemy_bc_v6.1.bin`; **no Python, Rust, or PyTorch needed**) | Run `启动战场兄弟_含AI后端.bat` (auto-starts backend and cleans up on exit) | Zero-copy `PublicBoardView` 24-core Rust Belief-State IS-MCTS + `9.13M` antisymmetric True Afterstate neural net + L1d-resident 45-expert MoE opponent model + Gen 91 fort-choke/spearwall/elevation/safe-pet/Riposte/reach-2 LOS & Round 14 `#148–#163` parity + Scheme A live coordination + default tiered wide budget (`700/1450/2800–3400 ms`, `--standard-budget` opt-out) + live HUD + automatic GPU (**TensorRT FP16 / CUDA**) or **CPU** fallback. |

- **Health check**: Open `http://127.0.0.1:18765/health` after launching Plan B and verify `"ok": true`, `"enemy_bc_loaded": true`, and `"ranker_ready": true`.
### Earlier versions

For current values, see the V6.0 highlights above. The following notes describe earlier releases.

- **Town recruitment**. New recruits now batch skill updates during setup and initial equipment selection. Recruitment multipliers and refresh intervals stay the same.
- **V5.0 Formation Charges and Impact Damage**. Ground and flying riders can coordinate attacks through the existing Mounted Charge skill. Mounted and independent flyers of size 8 or greater retain their landing tile when a spearwall hits during a dive or grounded charge. They still take reaction damage. Plan B uses the same mass and stance rules.
- **V4.5 Flight & Flying Cavalry Expansion, UI Polish & Plan B Flight Sync**:
  - **27 Flying Mounts (Incl. T5 Abyssal Bone Dragon & Bespoke Bretonnian Pegasi) & 19 New Tactical Units**: Adds 6 flying mount families (`giant_bat`, `pegasus`, `gryphon`, `raptor`, `vulture`, `wyvern` + T5 `bone_dragon`), 12 wing bardings, 8 new enemy riders/shaman (Orc Shaman with 3 sorceries, Orc Sky Raider & Orc Wyvern Rider with craftable/famed **Wyvern Bone Javelin**, Goblin Bat Rider & Sky-Hunter, Noble Pegasus Scout/Knight & Royal Gryphon Knight), 11 solo flying beasts (incl. **Flamewing Wyvern Boss**), 12 `bgp_undead_*` resurrections (with same-hit rider+mount paired raise), 15 flight champions, 11 beast loot materials + 12+2 Taxidermist blueprints, 43 world-map events with oil banners, and **30 Pale Sovereign Souls (`#1–#30`)**.
  - **`Lv 7+` Pet Saddle Step-Up & Universal `★ Champion Bloodline`**: Raises pet-to-mount `+1` tier upgrade threshold from `Lv 5` to `Lv 7` across all ground and flying pets; tamed or raised+bound Champion beasts convert into `★ Champion` mounts (`+20%` max durability, `+20` mount max fatigue & `+2` ground recovery, `+5` MSk / `+3` MDef & RDef / `+5` Resolve, losslessly preserved across unsaddling).
  - **Tactical Tooltip, Overhead Bar Lift, Camp UI & BBFusion Polish**: Upgrades `mod_maxi_tooltips` to Scheme B/1 (marginal vs conditional lethality + 6-column body/head breakdown + 20 custom `30×30` icons); shifts global tactical overhead HP/armor bars and all `IconMini` status icons upward by **`+30 px`** to reduce helmet overlap, 10 pixels above the first adjustment; fixes two-click confirmation for Lich King old-steed recall (`冢王归鞍`) in Mount Preparation; fixes resurrected Undead Unhold friendly-fire on 3-tile sweeps; fixes BBFusion body-armor `setUpgrade` durability/stamina loss and adds eager one-shot stat baking (`EnsureBakedOnce` + `BBF_BakedKey`) eliminating stale 1st-hover tooltips.
  - **Expanded Art Archive & Plan B P0–P3 Flight Engine (`4c13c57e`)**: Expands `pale_sovereign` to **88 `.brush` files (7,098 entries including the UI override and local aliases)** and refreshes the **127-page / 2,980-asset Art Archive PDF**; merges Rust Plan B P0–P3 optimizations + full flight simulation into `plan_b_server.exe` (`693 + 3` Rust unit tests passing).
- **V4.4 Mount Durability & Upkeep Tiers, Spearwall Anti-Cav, Event Filters & Undead Rebalance**:
  - **Mount Durability Tiers, Skeletal Piercing Resistance & `+2` Fatigue Recovery**: Raises durability on all 17 living mounts by `+17%` and on 7 pure-flesh rotten undead mounts by `+8%–10%`; grants all 13 skeletal undead mounts Reforged skeleton piercing resistance (`−50%` melee / `−66%` ranged piercing); adds `+2` base mount fatigue recovery per turn across all 8 ground mount families.
  - **Anti-Cavalry Spearwall & Mounted Lunge Block (with Updated `plan_b_server.exe`)**: Spearwall intercepts against all cavalry (including vanilla Goblin Wolfriders) cancel the out-of-turn `×0.5` damage penalty and double mount-split bracing bonus (`+35% → +70%`, with live anti-cavalry tooltips); disables fencing `actives.lunge` while mounted across both live combat and the Rust Plan B backend.
  - **Tiered Daily Mount Upkeep & Higher Corpse Output**: Living mounts consume `2 / 4 / 6` daily food by tier (T1–2 / T3 / T4) and undead mounts in Pale Sovereign consume `0.5 / 1.0 / 1.5 / 2.0` embalmed corpses per day (T1–2 / T3 / T4 / T5 bone dragon) via a half-unit accumulator; conquered-town Cemeteries yield `+4` corpses/day (up from `+2`) and Castle Sacrifice Pits passively seal `+2` corpses/day.
  - **32 Vanilla Event Filters & Permanent Undead / Soulbound Rebalance**: Blocks 16 immersion-clashing vanilla/DLC/Reforged events in Pale Sovereign, filters permanent undead & Soulbound out of 13 living-biology/habit events (across candidate selection, screens, and option callbacks), and requires `≥ 3` living brothers for 3 food-morale events; rebalances T1 Skeletons, all 27 T2/T3 permanent undead branches (unifying Death/Necropolis/Headless Knights at `100–125` Stamina and `110` base Initiative), and all 5 Soulbound classes, synced across Netherworld Codex and camp panels.
  - **Mentor 100% Horsemanship, Single-Roll Fix & Stash Mount Eligibility Hint**: Raises Necromancer Mentor innate *Horsemanship* perk-group rate from `50%` to **`100%`** (auto-backfilling Mentors on existing saves); eliminates a premature `3%` throwaway-tree double-roll on newly created permanent undead and Soulbound (`17.55% → 15.0%`); hovering a Stash mount in `CharacterScreen` now shows a red warning with exact reason when the selected brother cannot ride it and clarifies that `PerkTree` Horsemanship is innate/taught rather than equipment-granted.
- **V4.3 Balance, Fixes & Enemy AI Calibration**:
  - **Cavalry Pacing, Anti-Cavalry Throwing & Town Shops**: Day 1–49 enemy cavalry rate multiplier raised from `0.0×` to `0.25×` (Day 50–99 `0.5×`, Day 100+ `1.0×`, and Day 50+ themed cavalry parties unchanged); throwing javelins (`throw_javelin`) and throwing spears (`throw_spear`) gain **`+25%` damage** (and **`+25%` shield damage** on `throw_spear`, `32 → 40` + `40` fatigue) against cavalry across live combat, player MCTS policy priors, Quick Hands `bagSlots` swaps, and enemy AI; fixes northern & southern armorsmith/weaponsmith barding and lance spawning on resizable shop stashes via `building.fillStash`.
  - **Black Pyramid Skill & Crash Fixes**: Fixes *Laying on Hands* failing to heal/cleanse after spending AP & fatigue; *Monastery Training*, *Energy of Qi*, and *Two-Weapon Fighter* free follow-up blows now wait for knockback/travel landing with full `!isDying()` / `isPlacedOnMap()` / `isUsableOn()` safety guards, eliminating off-screen knockback-kill CTDs and wasted empty-tile swings.
  - **Plan B Enemy AI Passes 2–4 & Leader Auras**: Updated standalone `plan_b_server.exe` adds unarmed `hand_to_hand`, dual-wield & monk kick repeat rules, wolf-rider free bites, score-weighted lich terrain/mirrors & Crusader rites, obstructed ranged hit-chance target weights, `TargetAttractionMult` (`tgtA`) morale rules, Davkul sacrifice **Enlightenment** & **Abyssal Resonance** aura, and **Draugr / Champion leader inspiration, FoW Shaman Barrow Chant, Barrow Dread, Druid Beast Aura, Direwolf Boss Resolve, and dedicated undead VIP bodyguards** (`88%` holdout decision match, turn-damage RMSE `97.4 → 49.8`).
  - **Tooltip & Codex Sync**: Syncs 15 in-game tooltips, Netherworld Codex entries (including Radiant Scepter `-12` Fatigue summary), and MSU setting descriptions.
- **V4.2 Balance, Fixes & Enemy AI Simulation**:
  - **Undead Mount Economy & Drops**: Tier-2 Bone Warhorse direct craft and Bone Nag/Camel upgrades moved to Castle Lv1 Soul Furnace (5-day craft; Camp Workshop stays on 5-day cooldown); higher Crown pricing across Workshop/Forge/Bone-Binding/Saddle/Value with Tier-1 Salt Seal opened (`4 + 700 + 1 salt`); enemy mount capture/wreck drops tuned to `50%` (non-champion) and `75%` (champion).
  - **Pet Balance Overhaul**: Restores wild/undead pet HP to `100%` and replaces the flat HP nerf with dynamic combat restraint (`-15%` default on the 7 non-HP positive stats, configurable `0%–30%` via MSU slider `PetTameStatPenaltyPct`; HP, Armor, DamageTotalMult, negative defense, store dogs, crafted wolves, `NE_Ghost`, and Pale Sovereign Barrow Guard/Lich King untouched); caps Black Pyramid beast boss AP/direct armor pen; moves `bgp_quirk_unlife` out of ordinary undead pet random pools (no double-stack with Undying Champion) and tunes `bgp_quirk_plague` to `-1 AP / -10% dmg`.
  - **HSC Duel of Champions Victor & 1-HP Ghost Soul Chain**: Fair-duel winner carrying Tarnished Champion awakens once (doubled positive bonuses `+10% / +4 FatRec / +10% pen`, `0%` Resolve penalty); Champion-path Soul Chain now directly marks 1-HP ghostly elites (such as `#22 rf_banshee`) while keeping `-10 MDef` Chain Hold and exempting `ghost` enemies from decapitation/smash head-loss checks.
  - **Plan B Enemy AI Simulation**: Updated standalone `plan_b_server.exe` simulates enemies using vanilla and Reforged AI rules fitted to live recordings (unit skills, disengaging, weapon switches, bombs, shield splitting, ripostes, rallies, swaps, and archer protection) alongside expanded client telemetry. Only affects Autopilot planning; live enemies in-game are unchanged.

## Downloads & Release Documentation

Prebuilt packages and the Art Archive PDF are published in [GitHub Releases](https://github.com/wangsheng059/pale_sovereign_origin_and_mod_reforged_extension/releases) (if you find this project useful, a GitHub star is much appreciated):

- **V6.0 playable modpack** includes 18 mod ZIPs, the Chinese localization, launchers and the standalone backend. Move the previous mods aside and install the launchers and the full `plan_b_ai` folder together. Use `启动战场兄弟_含AI后端.bat` to start both programs or `bb-launcher-gog.exe` for the game alone. Start a new campaign.
- **Optional soundtrack** includes 107 tracks. Place `zz_local_soundtrack.zip` intact in the game's `data` folder alongside the 18 V6.0 packages. It works without the older music mod. To return to your previous music, exit the game and remove the soundtrack ZIP.
- **Art Archive PDF** includes 3,552 assets across 273 pages with a clickable table of contents and an embedded file index. Feedback details are in `亡灵主宰mod反馈地址.txt` at the root of the package.
- **AI Technical Reports (PDF)**: Earlier technical report PDFs remain available in previous GitHub Releases.

## Repository Layout

| Bundle / Directory | Contents |
| --- | --- |
| `integration/` → `zz_local_integration.zip` | Pale Sovereign origin and cross-mod integrations |
| `integration/optional_soundtrack/` → `zz_local_soundtrack.zip` | Optional music and scene selection. Original source audio is kept under `audio/masters/` |
| `rules/` → `zz_local_rules.zip` | Gameplay rules, background perks, necromancy, and Autopilot client |
| `campaign/` → `zz_local_campaign.zip` | Campaign extensions, sieges, strongholds, Legacy, Black Pyramid and Davkul Rising modules |
| `interface/` → `zz_local_interface.zip` | UI helpers, tooltips, and quality-of-life utilities |
| `tools/headless_bb/` & `tools/headless_bb_rs/` | Headless tactical simulator, training pipeline, and standalone Rust Plan B server |
| `patches/`, `art/`, `manifest.json`, `build.py`, `candidate.py`, `deploy.py` | Build patches, artwork sources, and modular build/deploy tooling; `deploy.py modular --build` builds a commit and installs it only after the live tests pass in a mirrored game folder |

### Fallen comrades and ghosts

- Only eligible comrades who actually die can be converted. Each death allows one return. The first produces a zombie and every subsequent return produces a skeleton. An injured survivor cannot also return as undead.
- Reforged and Pale Sovereign ghosts retain 50% physical damage resistance after their ward runs out. The multiplier stacks with Nimble and Poise. Spells bypass this resistance.

### Maintaining the integrated campaigns

- Eight modules under `campaign/black_pyramid/` own 355 upstream scripts and interface files. Boss promotion preserves engine setup callbacks. Player garrisons, raised units and companions retain their own controllers and equipment rules. Camouflage reads the actual mount state, and follow-up attacks check the target again after travel.
- `campaign/davkul/` and `campaign/davkul_pace/` own all 107 Davkul Rising scripts. Rescues wait for the map and menu to be ready. Expired offers cannot start on entering town, and accepted contracts retain their return and payment steps.
- Edit these modules at their existing virtual paths. The pinned archives supply the remaining assets. The 26 entries under `migrated_patches` record provenance and are excluded from patch application. The builder checks for missing, unclaimed and duplicate upstream scripts.

## Building from Source

- **Mod bundles**: Requires Python 3.11+ and the third-party source ZIPs referenced by `manifest.json` under `../data_removed_mods/整合前_20261120/packages/` (not stored in this repository):
  ```bash
  python build.py audit --profile modular
  python build.py build --profile modular
  python build.py verify --profile modular
  ```
- Run one build or deployment at a time per checkout. These commands share the exported test scripts and candidate packages. A second writer exits before replacing either. Retry once the first command finishes. The lock is released automatically on exit.
- **Local deployment** builds the committed sources. From `mod_src`, run `python deploy.py modular --build --test-plan` to preview the checks, use `--test-only` to test the candidate, or run `python deploy.py modular --build` to install. Before launching the mirror, the gate compiles the changed Squirrel and JavaScript files directly from the candidate ZIPs. Failed assertions, script errors, and missing cases or mirror battles block installation. Only interrupted or stalled runs retry automatically.
- The default `--tests auto` selects checks from actual member changes. Shared changes and full rebuilds include the 13 `release` groups. The 11 `standard` groups include flight and events. Tactical units, Plan B, campaign upkeep and heuristic AI changes can add `g9`, `g13`, `g16` and `g17` respectively. The nine `g17` battles use mounted undead, walking guards and two coffin companions. They verify combat and companion activity with no solver calls. Davkul and camp changes select `g18` for prisoner rescues, pursuit, payment and post-battle town access. Use `--tests release,g16,g18,g9,g8,g17,g13` for all 19 groups. This includes 12 side-swapped ground battles in `g8` and the local Plan B server in `g13`.
- For a verified install, run `python deploy.py modular --build --verify-install`. The installer checks the live ZIPs and the clean GOG main menu. With `--full`, it also checks every ZIP entry. A failed check rolls back the bundles and both ledgers if the game is closed and no files have changed since installation.
- To inspect an existing installation, run `python tools/cavalry_tests/check_install.py` to verify the ZIPs, both deployment ledgers and the unchanged dependencies. Add `--launch` for a clean GOG main menu and module registration check that restores the previous log. Add `--deep` to decompress and verify every archive.
- **Standalone Plan B server**: Run inside `tools/headless_bb_rs/`:
  ```bash
  cargo build --release --no-default-features --bin plan_b_server
  ```
  For offline regression checks run `python bench_planb_replay.py --output baseline.json` in the same folder. Use `--compare baseline.json --output candidate.json` to check a later build. The runner needs the local Gen 92 captures and TensorRT FP16 models. It feeds JSON lines to `--replay-stdin 448` without opening a port. Use `--cap 0` separately for timed runs.

## License and Third-Party Material

Original material owned by the repository author is licensed under the [MIT License](LICENSE). Third-party mods and modified third-party assets remain subject to their respective authors' terms; see [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt) and `manifest.json`.

*Battle Brothers* and *Reforged* are the property of their respective owners. This is an unofficial fan project.
