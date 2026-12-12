//! Gen 80 Phase 1 Upgraded Procedural Random Map, Elevation, Obstacle, Night, Cross-Roster & Multi-Mirror Generator.
//! Eliminates snapshot overfitting during RTX 4090 training while keeping 0 overlap with frozen Three-Track,
//! Living Track B, Track D, and Blind65..80 benchmarks.
//!
//! Gen 80 upgrades:
//!   - Player roles: solidified `p_style=3` Heavy 2H Frontline, explicit Bannerman (`SK_RALLY + FL_BAG_WHIP + SK_DISARM`),
//!     Javelin/Thrower Hybrid (`FL_IS_THROW + PERK_QUICK_HANDS + PERK_DUELIST`), and authentic low-armor `tier=0` (65-110 armor + Spearwall + Net).
//!   - Enemy families (`0..=9`, scheduled via `GEN80_ENEMY_SCHED`):
//!       * Beasts 25% split 3 ways: `4` Pure Unholds (`SK_FLING_BACK`), `5` Spider+Direwolf Swarm, `6` Unhold+Hyena Mix.
//!       * Goblins 10% (`7`): Shaman (`SK_WEB` root) + Overseer (Heavy Xbow) + Net Skirmishers + Poison Ambushers.
//!       * Southern High-Ranged / Assassins + `tier=2` 2-4 Champion High-Pressure 20% (`8`).
//!       * Nomad (`0`), Necro (`1`), Noble (`2`), Orc/Barbarian (`3`), Ancient (`9`) = 45%.
//!   - Self-play modes:
//!       * `p_style=5`: Real Camp Template Mirrors (`Noble19 / Nomad20 / Barbarian18 / Southern19 / Orc17`, symmetric!).
//!       * `p_style=6`: Cross-Archetype Pure-Living Civil War (e.g., HeavyFront2H vs RangedSkirmish, Balanced vs Anatomist).
//!       * `p_style=7`: Pale Sovereign Champion (`oath=1`) vs Scourge (`oath=2`) Civil War.

use crate::state::*;
use std::sync::Arc;

/// Exact Gen 80 Enemy Family Schedule (length 20):
/// Beasts 25% (`4,4,5,5,6`), Goblins 10% (`7,7`), Southern/High-Ranged/Multi-Champ 20% (`8,8,8,8`),
/// Nomad/Necro/Noble/Orc-Barb/Ancient 45% (`0,0,1,1,2,2,3,3,9`).
pub const GEN80_ENEMY_SCHED: [u8; 20] = [
    4, 0, 8, 1, 5, 2, 7, 3, 4, 8,
    0, 6, 9, 8, 5, 1, 7, 2, 8, 3,
];

/// Gen 81 Expanded Enemy Family Schedule (length 24):
/// Adds family `10` (18+ Heavy Armored Orc Warriors Assault) and `11` (Multi-Champion Brawl / Ghoul-Nomad Ambush)
/// while keeping Beasts ~21%, Goblins ~8%, Southern+Champs ~17%, and core human/undead/orc/ancient camps balanced.
pub const GEN81_ENEMY_SCHED: [u8; 24] = [
    4, 0, 8, 10, 5, 2, 7, 11, 4, 8, 1, 6,
    9, 10, 5, 3, 7, 2, 8, 11, 0, 4, 1, 8,
];

/// Gen 84 6-Origin Balanced + 2.0x Orcs (`3`, `10`) & Undead (`1`, `9`) Oversampled Enemy Schedule (length 24):
/// Orcs = 8/24 (33.3%), Undead = 6/24 (25.0%), Nobles/Nomads/Southern/Beasts/Goblins = 10/24 (41.7%).
pub const GEN84_ENEMY_SCHED: [u8; 24] = [
    10, 1, 3, 9, 0, 10, 2, 1, 10, 8, 3, 9,
    4, 10, 1, 0, 3, 9, 2, 10, 7, 1, 8, 5,
];

/// Build a randomized Battle Brothers axial/offset hex map (`width x height`) with hills, obstacles, and bushes.
pub fn generate_procedural_map(rng: &mut FastRng, width: usize, height: usize, night_prob: f32) -> FlatMap {
    let n_tiles = (width * height).min(MAX_TILES);
    let mut fmap = FlatMap {
        width,
        height,
        n_tiles,
        is_night: rng.next_f32() < night_prob,
        pos_x: [0; MAX_TILES],
        pos_y: [0; MAX_TILES],
        levels: [0; MAX_TILES],
        tile_types: [0; MAX_TILES],
        bad_terrain: [0; MAX_TILES],
        static_blocked: [0; MAX_TILES],
        blocks_los: [0; MAX_TILES],
        hides_entity: [0; MAX_TILES],
        neighbors: [[-1; 6]; MAX_TILES],
        dist_mat: Vec::new(),
    };

    let n_hills = rng.randint(1, 3) as usize;
    let mut hill_x = [0i32; 3];
    let mut hill_y = [0i32; 3];
    let mut hill_r = [0i32; 3];
    let mut hill_h = [1i8; 3];
    for h in 0..n_hills {
        hill_x[h] = rng.randint(4, (width as i32) - 5);
        hill_y[h] = rng.randint(3, (height as i32) - 4);
        hill_r[h] = rng.randint(2, 4);
        hill_h[h] = rng.randint(1, 2) as i8;
    }

    let terrain_theme = rng.randint(0, 4); // 0=plains, 1=desert_hills, 2=forest_chokepoint, 3=swamp_ridge, 4=rocky_pass
    let choke_y1 = rng.randint(4, (height as i32) - 5);
    let choke_y2 = rng.randint(4, (height as i32) - 5);
    for x in 0..width {
        for y in 0..height {
            let idx = x * height + y;
            if idx >= n_tiles {
                continue;
            }
            fmap.pos_x[idx] = x as i16;
            fmap.pos_y[idx] = y as i16;
            let mut lvl = 0i8;
            for h in 0..n_hills {
                let d2 = (x as i32 - hill_x[h]).pow(2) + (y as i32 - hill_y[h]).pow(2);
                if d2 <= hill_r[h] * hill_r[h] {
                    lvl = lvl.max(hill_h[h]);
                } else if d2 <= (hill_r[h] + 2) * (hill_r[h] + 2) && hill_h[h] > 1 {
                    lvl = lvl.max(1);
                }
            }
            fmap.levels[idx] = lvl;

            let in_mid = x >= 8 && x <= width.saturating_sub(9) && y >= 2 && y <= height.saturating_sub(3);
            let r = rng.next_f32();
            if in_mid {
                let mid_band = x >= (width / 2).saturating_sub(2) && x <= (width / 2) + 2;
                let in_gap = ((y as i32 - choke_y1).abs() <= 1) || ((y as i32 - choke_y2).abs() <= 1);
                match terrain_theme {
                    1 => {
                        if r < 0.14 { fmap.bad_terrain[idx] = 1; }
                        else if r < 0.18 { fmap.static_blocked[idx] = 1; fmap.blocks_los[idx] = 1; }
                    }
                    2 => {
                        // Forest chokepoint: dense mid-band trees leaving 2-3 tile narrow passes + hiding bushes
                        if mid_band && !in_gap && r < 0.34 {
                            fmap.static_blocked[idx] = 1;
                            fmap.blocks_los[idx] = 1;
                        } else if r < 0.09 {
                            fmap.static_blocked[idx] = 1;
                            fmap.blocks_los[idx] = 1;
                        } else if r < 0.22 {
                            fmap.hides_entity[idx] = 1;
                            fmap.bad_terrain[idx] = 1;
                        }
                    }
                    3 => {
                        // Swamp ridge: heavy mud with dry hill/ridge paths
                        if lvl == 0 && r < 0.32 { fmap.bad_terrain[idx] = 1; }
                        else if r < 0.06 { fmap.static_blocked[idx] = 1; }
                    }
                    4 => {
                        // Rocky ridge pass with narrow chokepoints
                        if mid_band && !in_gap && r < 0.26 {
                            fmap.static_blocked[idx] = 1;
                            fmap.blocks_los[idx] = 1;
                        } else if r < 0.10 {
                            fmap.bad_terrain[idx] = 1;
                        }
                    }
                    _ => {
                        if r < 0.05 { fmap.bad_terrain[idx] = 1; }
                        else if r < 0.08 { fmap.static_blocked[idx] = 1; fmap.blocks_los[idx] = 1; }
                        else if r < 0.11 { fmap.hides_entity[idx] = 1; }
                    }
                }
            }
        }
    }

    let even_dirs: [(i32, i32); 6] = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)];
    let odd_dirs: [(i32, i32); 6] = [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)];
    for x in 0..width {
        let dirs = if x % 2 == 0 { &even_dirs } else { &odd_dirs };
        for y in 0..height {
            let idx = x * height + y;
            if idx >= n_tiles { continue; }
            for d in 0..6 {
                let nx = (x as i32) + dirs[d].0;
                let ny = (y as i32) + dirs[d].1;
                if nx >= 0 && ny >= 0 && (nx as usize) < width && (ny as usize) < height {
                    fmap.neighbors[idx][d] = ((nx as usize) * height + (ny as usize)) as i16;
                }
            }
        }
    }
    fmap.precompute_dist_mat();
    fmap
}

fn finalize_proc_actor(a: &mut FlatActor, is_night: bool) {
    a.hp = a.hp_max;
    a.body_arm = a.body_arm_max;
    a.head_arm = a.head_arm_max;
    a.base_mdef = a.mdef;
    a.base_rdef = a.rdef;
    a.base_init = a.init;
    a.r1_init_base = a.init;
    a.aff_reach = 1;
    a.surr_bonus = 5.0;
    a.dmg_reg_mult = 1.0;
    a.dmg_tot_mult = 1.0;
    a.melee_mult = 1.0;
    a.ranged_mult = 1.0;
    a.recv_tot = 1.0;
    a.recv_reg = 1.0;
    a.recv_arm = 1.0;
    a.recv_melee = 1.0;
    a.recv_ranged = 1.0;
    if a.head_chance == 0 {
        a.head_chance = 25;
    }
    a.head_mult = 1.5;
    if is_night && !a.is_undead() {
        a.effects |= EFF_SPECIAL_NIGHT;
        a.vision = (a.vision - 2).max(1);
    }
    if (a.perks & PERK_NIMBLE) != 0 {
        a.nimble_hp = 0.52;
        a.nimble_arm = 0.77;
    }
    if (a.perks & PERK_POISE) != 0 {
        a.poise_hp = 0.72;
        a.poise_arm = 0.82;
    }
    let (shm, shr) = a.shield_live_def();
    a.r1_sh_mdef = shm as i16;
    a.r1_sh_rdef = shr as i16;
    a.r1_dodge_bonus = a.dodge_bonus() as i16;
    a.r1_msk_unbaked = a.msk as f32;
    a.r1_rsk_unbaked = a.rsk as f32;
    a.r1_mdef_unbaked = (a.mdef + a.r1_sh_mdef + a.r1_dodge_bonus) as f32;
    a.r1_rdef_unbaked = (a.rdef + a.r1_sh_rdef + a.r1_dodge_bonus) as f32;
}

fn make_player_unit(uid: u16, side: u8, role: u8, tier: u8, rng: &mut FastRng, is_night: bool) -> FlatActor {
    let mut a = FlatActor::default();
    a.uid = uid;
    a.side = side;
    a.orig_side = side;
    a.flags = FL_ALIVE;
    a.ap = 9;
    a.ap_max = 9;
    a.vision = 7;
    a.morale = MORALE_STEADY;
    a.fat_rec = 15;

    let t = tier as i16; // 0=Early low-armor (65-110), 1=Mid, 2=Late
    match role {
        0 => {
            // Shield Tank / Shield-Sergeant (tier=0: authentic low-armor 75-105 + Spearwall + Net!)
            a.hp_max = 66 + t * 20 + rng.randint(-4, 7) as i16;
            a.fat_max = 82 + t * 12;
            a.msk = 56 + t * 12;
            a.mdef = 11 + t * 12;
            a.rdef = 6 + t * 5;
            a.brav = 50 + t * 12;
            a.init = 94;
            a.body_arm_max = if t == 0 { 85 + rng.randint(-12, 20) as i16 } else { 145 + (t - 1) * 125 };
            a.head_arm_max = if t == 0 { 75 + rng.randint(-10, 18) as i16 } else { 130 + (t - 1) * 115 };
            a.dmg_min = 30 + t * 9;
            a.dmg_max = 42 + t * 11;
            a.arm_mult = 1.02;
            a.dir_mult = 0.25;
            a.pri_ap = 4;
            a.pri_fat = 10;
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.pri_hit_b = 12;
            a.flags |= FL_HAS_SHIELD | FL_BAG_NET;
            a.sh_cond = if t == 0 { 24 } else { 38 + (t - 1) * 14 };
            a.sh_mdef = if t == 0 { 15 } else { 18 + (t - 1) * 3 };
            a.sh_rdef = if t == 0 { 15 } else { 18 + (t - 1) * 4 };
            a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL | SK_RECOVER | SK_KNOCK_BACK
                | if t >= 1 { SK_INDOMITABLE } else { 0 }
                | if t == 0 || rng.randint(0, 2) == 0 { SK_SPEARWALL } else { 0 }
                | if rng.randint(0, 1) == 0 { SK_ROTATION } else { SK_COVER_ALLY };
            a.perks = PERK_RECOVER | if t == 0 { PERK_FAST_ADAPTION } else { PERK_SHIELD_MASTERY | PERK_UNDERDOG | PERK_BATTLE_FORGED | PERK_SHIELD_SERGEANT | PERK_INDOMITABLE | PERK_QUICK_HANDS };
        }
        1 => {
            // 2H Heavy Frontliner (Greatsword / 2H Mace / 2H Hammer / Greataxe; tier=0: low armor 85-110!)
            a.hp_max = 74 + t * 18 + rng.randint(-4, 8) as i16;
            a.fat_max = 78 + t * 12;
            a.msk = 64 + t * 14;
            a.mdef = 10 + t * 12;
            a.rdef = 6 + t * 4;
            a.brav = 50 + t * 10;
            a.init = 96;
            a.body_arm_max = if t == 0 { 95 + rng.randint(-12, 16) as i16 } else { 185 + (t - 1) * 95 };
            a.head_arm_max = if t == 0 { 85 + rng.randint(-10, 15) as i16 } else { 165 + (t - 1) * 90 };
            a.dmg_min = 52 + t * 18;
            a.dmg_max = 72 + t * 20;
            a.arm_mult = 1.28;
            a.dir_mult = 0.40;
            a.pri_ap = 6;
            a.pri_fat = 15;
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.pri_hit_b = 5;
            a.reach = 7;
            a.flags |= FL_IS_2H;
            a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_STUN | SK_RECOVER | SK_ADRENALINE;
            a.perks = PERK_RECOVER | PERK_PATHFINDER
                | if t >= 1 { PERK_BATTLE_FORGED | PERK_BERSERK | PERK_KILLING_FRENZY | PERK_REACH_ADV | PERK_UNDERDOG | PERK_STEEL_BROW } else { PERK_DODGE | PERK_FAST_ADAPTION }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_SECOND_WIND } else { 0 }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_DECISIVE } else { 0 };
        }
        2 => {
            // Nimble Cleaver / Duelist + Whip Disarm + Net
            a.hp_max = 78 + t * 16;
            a.fat_max = 95 + t * 10;
            a.msk = 64 + t * 14;
            a.mdef = 11 + t * 12;
            a.rdef = 10 + t * 6;
            a.brav = 50 + t * 10;
            a.init = 116 + t * 6;
            a.body_arm_max = if t == 0 { 82 + rng.randint(-10, 14) as i16 } else { 105 + t * 12 };
            a.head_arm_max = if t == 0 { 74 + rng.randint(-10, 14) as i16 } else { 95 + t * 12 };
            a.dmg_min = 40 + t * 12;
            a.dmg_max = 58 + t * 14;
            a.arm_mult = 1.05;
            a.dir_mult = 0.30;
            a.pri_ap = 4;
            a.pri_fat = 11;
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.flags |= FL_HAS_CLEAVER_WEP | FL_BAG_WHIP | FL_BAG_NET;
            a.skills = SK_PRIMARY_MELEE | SK_DECAPITATE | SK_RECOVER | SK_ADRENALINE
                | if rng.randint(0, 1) == 0 { SK_FOOTWORK } else { 0 };
            a.perks = PERK_NIMBLE | PERK_DODGE | PERK_RELENTLESS | PERK_QUICK_HANDS | PERK_RECOVER | PERK_MAST_CLEAVER
                | if t >= 1 { PERK_BERSERK | PERK_KILLING_FRENZY | PERK_DUELIST } else { 0 }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_SECOND_WIND } else { 0 }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_DECISIVE } else { 0 };
        }
        3 => {
            // Backline Polearm (Pitchfork/Pike -> Billhook)
            a.hp_max = 66 + t * 12;
            a.fat_max = 88 + t * 8;
            a.msk = 64 + t * 13;
            a.rsk = 45 + t * 8;
            a.mdef = 6 + t * 7;
            a.rdef = 8 + t * 6;
            a.brav = 52 + t * 8;
            a.init = 104;
            a.body_arm_max = if t == 0 { 72 + rng.randint(-8, 16) as i16 } else { 110 + t * 20 };
            a.head_arm_max = if t == 0 { 65 + rng.randint(-8, 14) as i16 } else { 95 + t * 18 };
            a.dmg_min = 42 + t * 14;
            a.dmg_max = 60 + t * 16;
            a.arm_mult = 1.20;
            a.dir_mult = 0.30;
            a.pri_ap = 5;
            a.pri_fat = 14;
            a.pri_min_r = 1;
            a.pri_max_r = 2;
            a.ideal_range = 2;
            a.reach = 8;
            a.flags |= FL_IS_2H | FL_HAS_POLEARM_WEP | FL_BAG_NET;
            a.skills = SK_PRIMARY_MELEE | SK_HOOK | SK_RECOVER;
            a.perks = PERK_MAST_POLEARM | PERK_NIMBLE | PERK_QUICK_HANDS | PERK_RECOVER
                | if t >= 1 { PERK_BERSERK | PERK_KILLING_FRENZY } else { PERK_PATHFINDER }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_SECOND_WIND } else { 0 }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_DECISIVE } else { 0 };
        }
        4 => {
            // Ranged Crossbow / Bow Specialist
            let is_xbow = rng.randint(0, 1) == 0;
            a.hp_max = 60 + t * 10;
            a.fat_max = 88 + t * 8;
            a.msk = 46 + t * 6;
            a.rsk = 64 + t * 14;
            a.mdef = 4 + t * 5;
            a.rdef = 12 + t * 8;
            a.brav = 46 + t * 8;
            a.init = 108;
            a.body_arm_max = if t == 0 { 65 + rng.randint(-6, 15) as i16 } else { 95 + t * 16 };
            a.head_arm_max = if t == 0 { 58 + rng.randint(-6, 12) as i16 } else { 85 + t * 15 };
            a.ammo = 14;
            if is_xbow {
                a.dmg_min = 44 + t * 13;
                a.dmg_max = 64 + t * 14;
                a.arm_mult = 0.80;
                a.dir_mult = 0.50;
                a.pri_ap = 3;
                a.pri_fat = 6;
                a.pri_min_r = 1;
                a.pri_max_r = 6;
                a.pri_hit_b = 15;
                a.pri_dist_pen = -3;
                a.ideal_range = 5;
                a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED | FL_BAG_JAVELIN;
                a.skills = SK_PRIMARY_RANGED | SK_RELOAD | SK_TAKE_AIM | SK_RECOVER;
                a.perks = PERK_MAST_XBOW | PERK_NIMBLE | PERK_BULLSEYE | PERK_STEADY_BRACE | PERK_QUICK_HANDS | if t >= 1 { PERK_BERSERK | PERK_KILLING_FRENZY } else { 0 };
            } else {
                a.dmg_min = 36 + t * 10;
                a.dmg_max = 54 + t * 12;
                a.arm_mult = 0.70;
                a.dir_mult = 0.40;
                a.pri_ap = 4;
                a.pri_fat = 10;
                a.pri_min_r = 2;
                a.pri_max_r = 7;
                a.pri_hit_b = 0;
                a.pri_dist_pen = -4;
                a.ideal_range = 6;
                a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_BOW | FL_BAG_NET;
                a.skills = SK_PRIMARY_RANGED | SK_AIMED_SHOT | SK_ARROW_KNEE | SK_RECOVER
                    | if rng.randint(0, 1) == 0 { SK_FOOTWORK } else { 0 };
                a.perks = PERK_MAST_BOW | PERK_NIMBLE | PERK_BULLSEYE | PERK_TARGET_PRACTICE | PERK_QUICK_HANDS | if t >= 1 { PERK_BERSERK | PERK_KILLING_FRENZY } else { 0 };
            }
        }
        6 => {
            // Gen 80 NEW: Dedicated Bannerman Sergeant (`SK_RALLY` + Bag Whip `SK_DISARM` + Quick Hands + High Bravery!)
            a.hp_max = 72 + t * 10;
            a.fat_max = 94 + t * 10;
            a.msk = 62 + t * 8;
            a.mdef = 8 + t * 5;
            a.rdef = 10 + t * 4;
            a.brav = 76 + t * 16;
            a.init = 106;
            a.body_arm_max = if t == 0 { 85 + rng.randint(-8, 14) as i16 } else { 125 + t * 20 };
            a.head_arm_max = if t == 0 { 75 + rng.randint(-8, 12) as i16 } else { 110 + t * 18 };
            a.dmg_min = 46 + t * 8;
            a.dmg_max = 64 + t * 10;
            a.arm_mult = 1.00;
            a.dir_mult = 0.30;
            a.pri_ap = 5;
            a.pri_fat = 14;
            a.pri_min_r = 1;
            a.pri_max_r = 2;
            a.ideal_range = 2;
            a.reach = 7;
            a.flags |= FL_IS_2H | FL_HAS_POLEARM_WEP | FL_BAG_WHIP | FL_BAG_NET;
            a.flags2 |= FL2_HAS_BANNER;
            a.skills = SK_PRIMARY_MELEE | SK_RALLY | SK_DISARM | SK_ROTATION | SK_RECOVER;
            a.perks = PERK_QUICK_HANDS | PERK_NIMBLE | PERK_PATHFINDER | PERK_RECOVER | if t >= 1 { PERK_MAST_POLEARM } else { 0 };
        }
        7 => {
            // Gen 80 NEW: Javelin / Thrower Hybrid (`FL_IS_THROW` + `PERK_QUICK_HANDS` + `PERK_DUELIST` + Bag 1H/Jav/Net!)
            a.hp_max = 64 + t * 9;
            a.fat_max = 92 + t * 10;
            a.msk = 56 + t * 10;
            a.rsk = 68 + t * 12;
            a.mdef = 8 + t * 5;
            a.rdef = 12 + t * 4;
            a.brav = 48 + t * 6;
            a.init = 114 + t * 4;
            a.body_arm_max = if t == 0 { 72 + rng.randint(-8, 12) as i16 } else { 102 + t * 12 };
            a.head_arm_max = if t == 0 { 64 + rng.randint(-8, 12) as i16 } else { 92 + t * 12 };
            a.dmg_min = 32 + t * 7;
            a.dmg_max = 46 + t * 8;
            a.arm_mult = 0.80;
            a.dir_mult = 0.50;
            a.pri_ap = 4;
            a.pri_fat = 12;
            a.pri_min_r = 2;
            a.pri_max_r = 4;
            a.pri_hit_b = 18;
            a.pri_dist_pen = -14;
            a.ideal_range = 3;
            a.ammo = 5;
            a.flags |= FL_IS_RANGED | FL_IS_THROW | FL_BAG_JAVELIN | FL_BAG_1H_MELEE | FL_BAG_NET;
            a.flags2 |= FL2_BAG_THROW_AXE;
            a.skills = SK_PRIMARY_RANGED | SK_RECOVER;
            a.perks = PERK_QUICK_HANDS | PERK_MAST_THROWING | PERK_NIMBLE | PERK_RECOVER
                | if t >= 1 { PERK_DUELIST | PERK_BERSERK | PERK_KILLING_FRENZY } else { PERK_FAST_ADAPTION };
        }
        8 => {
            // Gen 81 NEW: Handgonne Morale-Shock Hybrid (Peasant16 double-gunner archetype: Fearsome + Overwhelm + Quick Hands + Bag Polearm)
            a.hp_max = 66 + t * 10;
            a.fat_max = 90 + t * 10;
            a.msk = 54 + t * 9;
            a.rsk = 66 + t * 12;
            a.mdef = 6 + t * 5;
            a.rdef = 12 + t * 5;
            a.brav = 54 + t * 10;
            a.init = 112 + t * 4;
            a.body_arm_max = if t == 0 { 74 + rng.randint(-8, 12) as i16 } else { 108 + t * 16 };
            a.head_arm_max = if t == 0 { 66 + rng.randint(-8, 12) as i16 } else { 96 + t * 14 };
            a.dmg_min = 38 + t * 10;
            a.dmg_max = 62 + t * 12;
            a.arm_mult = 0.90;
            a.dir_mult = 0.30;
            a.pri_ap = 3;
            a.pri_fat = 6;
            a.pri_min_r = 1;
            a.pri_max_r = 2;
            a.pri_hit_b = 10;
            a.ideal_range = 2;
            a.ammo = 12;
            a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_LOADED | FL_BAG_POLEARM | FL_BAG_NET;
            a.flags2 |= FL2_HAS_FIREARM | if t >= 1 { FL2_BAG_HANDGONNE } else { 0 };
            a.skills = SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE | SK_RELOAD | SK_RECOVER;
            a.perks = PERK_FEARSOME | PERK_OVERWHELM | PERK_QUICK_HANDS | PERK_NIMBLE | PERK_RECOVER
                | if t >= 1 { PERK_MAST_XBOW | PERK_PATHFINDER } else { PERK_FAST_ADAPTION };
        }
        9 => {
            // Gen 81 NEW: Headshot Flail / Long-Flail Specialist (Head Hunter + Whirling Death + From All Sides!)
            let is_2h = rng.randint(0, 1) == 0;
            a.hp_max = 76 + t * 14;
            a.fat_max = 94 + t * 10;
            a.msk = 66 + t * 12;
            a.mdef = 11 + t * 10;
            a.rdef = 8 + t * 4;
            a.brav = 52 + t * 10;
            a.init = 112 + t * 4;
            a.body_arm_max = if t == 0 { 82 + rng.randint(-10, 14) as i16 } else { 125 + t * 45 };
            a.head_arm_max = if t == 0 { 74 + rng.randint(-10, 14) as i16 } else { 112 + t * 40 };
            a.dmg_min = if is_2h { 46 + t * 14 } else { 34 + t * 11 };
            a.dmg_max = if is_2h { 76 + t * 18 } else { 60 + t * 15 };
            a.arm_mult = 1.08;
            a.dir_mult = 0.35;
            a.head_chance = 48;
            a.pri_ap = if is_2h { 6 } else { 4 };
            a.pri_fat = if is_2h { 15 } else { 11 };
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.flags |= (if is_2h { FL_IS_2H } else { 0 }) | FL_BAG_NET;
            a.flags2 |= FL2_HAS_FLAIL_WEP;
            a.skills = SK_PRIMARY_MELEE | SK_RECOVER | if is_2h { SK_AOE_THRESH_REAP } else { 0 };
            a.perks = PERK_HEAD_HUNTER | PERK_RECOVER | PERK_PATHFINDER
                | if is_2h { PERK_BATTLE_FORGED } else { PERK_NIMBLE | PERK_DUELIST | PERK_DODGE }
                | if t >= 1 { PERK_BERSERK | PERK_KILLING_FRENZY } else { PERK_FAST_ADAPTION };
            a.perks2 |= PERK2_WHIRLING_DEATH | PERK2_FROM_ALL_SIDES;
        }
        10 => {
            // Gen 81 NEW: 0-AP Mace + Dagger Duelist (Gladiator elite high-tempo stun/armor-puncture finisher!)
            a.hp_max = 80 + t * 15;
            a.fat_max = 96 + t * 10;
            a.msk = 68 + t * 13;
            a.mdef = 14 + t * 11;
            a.rdef = 10 + t * 5;
            a.brav = 54 + t * 10;
            a.init = 124 + t * 6;
            a.body_arm_max = if t == 0 { 84 + rng.randint(-8, 12) as i16 } else { 108 + t * 14 };
            a.head_arm_max = if t == 0 { 76 + rng.randint(-8, 12) as i16 } else { 98 + t * 14 };
            a.dmg_min = 38 + t * 11;
            a.dmg_max = 56 + t * 13;
            a.arm_mult = 1.12;
            a.dir_mult = 0.45;
            a.pri_ap = 4;
            a.pri_fat = 10;
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.flags |= FL_BAG_1H_MELEE | FL_BAG_NET;
            a.flags2 |= FL2_HAS_MACE_WEP | FL2_BAG_DAGGER;
            a.skills = SK_PRIMARY_MELEE | SK_STUN | SK_RECOVER | SK_ADRENALINE;
            a.puncture_ap = 3;
            a.puncture_fat = 15;
            a.perks = PERK_MAST_MACE | PERK_QUICK_HANDS | PERK_NIMBLE | PERK_DODGE | PERK_RELENTLESS | PERK_RECOVER
                | if t >= 1 { PERK_DUELIST | PERK_BERSERK | PERK_KILLING_FRENZY | PERK_OVERWHELM } else { PERK_FAST_ADAPTION };
            a.perks2 |= PERK2_MAST_DAGGER;
        }
        11 => {
            // Gen 81 NEW: Active Battle-Forged Greatsword Sweeper (High INI/FAT Adrenaline + Sweep frontline!)
            a.hp_max = 80 + t * 18;
            a.fat_max = 94 + t * 14;
            a.msk = 66 + t * 13;
            a.mdef = 11 + t * 11;
            a.rdef = 6 + t * 4;
            a.brav = 52 + t * 10;
            a.init = 108 + t * 4;
            a.body_arm_max = if t == 0 { 95 + rng.randint(-10, 16) as i16 } else { 190 + (t - 1) * 90 };
            a.head_arm_max = if t == 0 { 85 + rng.randint(-10, 14) as i16 } else { 170 + (t - 1) * 85 };
            a.dmg_min = 56 + t * 17;
            a.dmg_max = 78 + t * 19;
            a.arm_mult = 1.12;
            a.dir_mult = 0.34;
            a.pri_ap = 6;
            a.pri_fat = 14;
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.pri_hit_b = 10;
            a.reach = 7;
            a.flags |= FL_IS_2H;
            a.flags2 |= FL2_HAS_SWORD_WEP;
            a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_AOE_SPLIT | SK_ADRENALINE | SK_RECOVER
                | if t >= 1 { SK_JUGGERNAUT_CHARGE } else { 0 };
            if t >= 1 {
                a.perks2 |= PERK2_JUGGERNAUT;
            }
            a.perks = PERK_MAST_SWORD | PERK_ADRENALINE | PERK_RECOVER | PERK_PATHFINDER
                | if t >= 1 { PERK_BATTLE_FORGED | PERK_BERSERK | PERK_KILLING_FRENZY | PERK_REACH_ADV | PERK_UNDERDOG } else { PERK_DODGE | PERK_FAST_ADAPTION };
        }
        _ => {
            // Pale Undead Permanent Frontline Guardian (`role == 5`)
            a.hp_max = 95 + t * 22;
            a.fat_max = 90 + t * 10;
            a.msk = 62 + t * 12;
            a.mdef = 10 + t * 10;
            a.rdef = 8 + t * 6;
            a.brav = 90;
            a.morale = MORALE_IGNORE;
            a.init = 78;
            a.body_arm_max = 150 + t * 85;
            a.head_arm_max = 130 + t * 80;
            a.dmg_min = 48 + t * 14;
            a.dmg_max = 68 + t * 16;
            a.arm_mult = 1.20;
            a.dir_mult = 0.35;
            a.pri_ap = 6;
            a.pri_fat = 14;
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.flags |= FL_UNDEAD | FL_IS_2H | FL_IMM_BLEED;
            a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP;
            a.perks = PERK_BATTLE_FORGED | PERK_PALE_REGEN | PERK_SOFTEN_BLOWS | PERK_UNDERDOG;
        }
    }
    finalize_proc_actor(&mut a, is_night);
    a
}

fn make_pale_mentor(uid: u16, side: u8, tier: u8, oath: u8, is_night: bool) -> FlatActor {
    let mut a = FlatActor::default();
    a.uid = uid;
    a.side = side;
    a.orig_side = side;
    a.flags = FL_ALIVE | FL_CHIEF | FL_UNDEAD | FL_IMM_BLEED;
    a.ap = 9;
    a.ap_max = 9;
    a.vision = 7;
    a.morale = MORALE_IGNORE;
    a.fat_rec = 15;
    let t = tier as i16;
    a.hp_max = 105 + t * 15;
    a.fat_max = 110;
    a.will = 70 + t * 12;
    a.brav = 95;
    a.msk = 55 + t * 6;
    a.mdef = 14 + t * 5;
    a.rdef = 14 + t * 4;
    a.init = 96;
    a.body_arm_max = 140 + t * 40;
    a.head_arm_max = 130 + t * 35;
    a.dmg_min = 32;
    a.dmg_max = 46;
    a.arm_mult = 0.90;
    a.dir_mult = 0.30;
    a.pri_ap = 4;
    a.pri_fat = 10;
    a.pri_min_r = 1;
    a.pri_max_r = 1;
    a.ideal_range = 6;
    a.weaken_aoe = oath >= 2;
    a.weaken_ap = if a.weaken_aoe { 4 } else { 5 };
    a.weaken_range = if a.weaken_aoe { 6 } else { 5 };
    a.skills = SK_PRIMARY_MELEE | SK_UNLEASH_LICH | SK_PALE_WEAKEN | SK_BGP_RAISE
        | SK_CURSE_AGES | SK_INFUSE | SK_POSSESS | SK_FLESH_REFORGE
        | SK_SUMMON_SKEL | SK_SUMMON_ZOMBIE | SK_RECOVER
        | if oath >= 2 { SK_CORPSE_EXP } else { 0 };
    a.perks = PERK_NIMBLE | PERK_RECOVER | PERK_NECRO_GRANDMASTER;
    finalize_proc_actor(&mut a, is_night);
    a.nimble_hp = 0.55;
    a.nimble_arm = 0.78;
    a
}

// V1.8.0 base ghost plus the six promotion branches from tier_data.nut.
fn make_pale_ghost(uid: u16, branch: usize) -> FlatActor {
    let (hp, msk, mdef, init, brav, talent, active) = match branch {
        1 => (60, 72, 30, 105, 145, GHOST_GRIEF_ECHO, 0),
        2 => (55, 80, 35, 120, 130, GHOST_COLD_PIERCE, 0),
        3 => (75, 70, 40, 115, 130, GHOST_MIST_WARD, 0),
        4 => (75, 82, 35, 120, 160, 0, SK_PALE_BANSHEE_WAIL),
        5 => (70, 90, 40, 135, 140, 0, SK_PALE_NETHER_STEP),
        6 => (95, 85, 45, 130, 140, GHOST_VOID_DUALITY, 0),
        _ => (52, 65, 25, 105, 120, 0, 0),
    };
    let mut actor = FlatActor::default();
    actor.uid = uid;
    actor.flags = FL_ALIVE | FL_UNDEAD | FL_IMM_ROOT | FL_IMM_STUN | FL_IMM_BLEED | FL_IMM_DISARM | FL_IMM_KB;
    actor.flags2 = FL2_PALE_GHOST;
    actor.effects = EFF_GHOST_RACIAL;
    actor.morale = MORALE_IGNORE;
    actor.hp_max = hp;
    actor.msk = msk;
    actor.mdef = mdef;
    actor.rdef = 999;
    actor.init = init;
    actor.brav = brav;
    actor.ap = 9;
    actor.ap_max = 9;
    actor.head_arm_max = 0;
    actor.body_arm_max = 0;
    actor.skills = SK_PRIMARY_MELEE | SK_PALE_HORRIFIC_WAIL | active;
    actor.pale.traits = talent;
    actor.pale.ward = if talent == GHOST_VOID_DUALITY { 2 } else { 1 };
    actor.pale.mist_round = 1;
    actor.dmg_min = 38;
    actor.dmg_max = 43;
    actor.pri_ap = 4;
    actor.pri_fat = 9;
    actor.pri_is_wep = 1;
    actor.dir_mult = 0.20;
    actor.arm_mult = 0.80;
    finalize_proc_actor(&mut actor, false);
    actor
}

fn make_enemy_unit(uid: u16, side: u8, family: u8, sub: u8, tier: u8, make_champ: bool, rng: &mut FastRng, is_night: bool) -> FlatActor {
    let mut a = FlatActor::default();
    a.uid = uid;
    a.side = side;
    a.orig_side = side;
    a.flags = FL_ALIVE;
    a.ap = 9;
    a.ap_max = 9;
    a.vision = 7;
    a.morale = MORALE_STEADY;
    a.fat_rec = 15;
    a.brav = 55;
    let t = tier as i16;

    match family {
        0 => {
            // Nomad Camp (Outlaw / Archer / Executioner-DesertDevil)
            match sub {
                0 => {
                    a.hp_max = 72 + t * 14; a.fat_max = 100; a.msk = 56 + t * 10; a.mdef = 10 + t * 7; a.rdef = 12 + t * 5;
                    a.body_arm_max = 95 + t * 42; a.head_arm_max = 85 + t * 38; a.init = 112;
                    a.dmg_min = 32 + t * 8; a.dmg_max = 48 + t * 10; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_HAS_SHIELD | FL_BAG_NET; a.sh_cond = 32; a.sh_mdef = 15; a.sh_rdef = 15;
                    a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL | SK_POCKET_SAND; a.pocket_sand_uses = 2; a.perks = PERK_DODGE | PERK_NIMBLE;
                }
                1 => {
                    a.hp_max = 58 + t * 10; a.fat_max = 95; a.rsk = 58 + t * 11; a.mdef = 6 + t * 4; a.rdef = 14 + t * 5;
                    a.body_arm_max = 70 + t * 25; a.head_arm_max = 60 + t * 20; a.init = 115; a.ammo = 12;
                    a.dmg_min = 32 + t * 9; a.dmg_max = 50 + t * 11; a.arm_mult = 0.65; a.dir_mult = 0.35;
                    a.pri_ap = 4; a.pri_fat = 10; a.pri_min_r = 2; a.pri_max_r = 7; a.pri_dist_pen = -4; a.ideal_range = 6;
                    a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_BOW; a.skills = SK_PRIMARY_RANGED | SK_AIMED_SHOT; a.perks = PERK_DODGE | PERK_BULLSEYE;
                }
                _ => {
                    a.hp_max = 112 + t * 24; a.fat_max = 115; a.msk = 70 + t * 9; a.mdef = 16 + t * 6; a.rdef = 14 + t * 5;
                    a.body_arm_max = 160 + t * 48; a.head_arm_max = 145 + t * 42; a.init = 120;
                    a.dmg_min = 48 + t * 11; a.dmg_max = 68 + t * 13; a.arm_mult = 1.15; a.dir_mult = 0.38; a.pri_ap = 6; a.pri_fat = 14;
                    a.flags |= FL_IS_2H | FL_HVT_ELITE;
                    a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP; a.perks = PERK_NIMBLE | PERK_DODGE | PERK_OVERWHELM | PERK_UNDERDOG;
                }
            }
        }
        1 => {
            // Undead Necro Camp (Zombie / Fallen Hero / Necromancer)
            match sub {
                0 => {
                    a.hp_max = 92 + t * 22; a.fat_max = 100; a.msk = 52 + t * 8; a.mdef = 2 + t * 4; a.morale = MORALE_IGNORE; a.init = 45;
                    a.body_arm_max = 80 + t * 42; a.head_arm_max = 70 + t * 38;
                    a.dmg_min = 32 + t * 9; a.dmg_max = 48 + t * 10; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_UNDEAD | FL_IS_ZOMBIE | FL_IMM_BLEED; a.skills = SK_PRIMARY_MELEE;
                }
                1 => {
                    a.hp_max = 155 + t * 32; a.fat_max = 120; a.msk = 68 + t * 10; a.mdef = 8 + t * 6; a.morale = MORALE_IGNORE; a.init = 50;
                    a.body_arm_max = 210 + t * 55; a.head_arm_max = 190 + t * 50;
                    a.dmg_min = 58 + t * 13; a.dmg_max = 82 + t * 15; a.arm_mult = 1.32; a.dir_mult = 0.40; a.pri_ap = 6; a.pri_fat = 15;
                    a.flags |= FL_UNDEAD | FL_IS_ZOMBIE | FL_IS_2H | FL_HVT_ELITE | FL_IMM_BLEED; a.perks = PERK_BATTLE_FORGED | PERK_STEEL_BROW;
                    a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP;
                }
                _ => {
                    a.hp_max = 85 + t * 15; a.fat_max = 110; a.msk = 42; a.mdef = 14 + t * 4; a.rdef = 18 + t * 5; a.init = 90;
                    a.body_arm_max = 60; a.head_arm_max = 50; a.ideal_range = 8;
                    a.dmg_min = 20; a.dmg_max = 30; a.pri_ap = 4; a.pri_fat = 8;
                    a.flags |= FL_HVT_CASTER; a.skills = SK_PRIMARY_MELEE | SK_RAISE_UNDEAD;
                }
            }
        }
        2 => {
            // Noble Army (Footman / Billman-Arbalester / Greatsword-Knight)
            match sub {
                0 => {
                    a.hp_max = 72 + t * 16; a.fat_max = 100; a.msk = 58 + t * 10; a.mdef = 11 + t * 8; a.rdef = 10 + t * 5; a.init = 96;
                    a.body_arm_max = 120 + t * 60; a.head_arm_max = 105 + t * 55;
                    a.dmg_min = 36 + t * 9; a.dmg_max = 52 + t * 11; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_HAS_SHIELD; a.sh_cond = 38; a.sh_mdef = 18; a.sh_rdef = 18;
                    a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL | SK_ROTATION; a.perks = PERK_BATTLE_FORGED | PERK_SHIELD_MASTERY;
                }
                1 => {
                    if rng.randint(0, 1) == 0 {
                        // Arbalester
                        a.hp_max = 62 + t * 12; a.fat_max = 95; a.rsk = 60 + t * 11; a.mdef = 6 + t * 4; a.rdef = 12 + t * 5; a.init = 102; a.ammo = 12;
                        a.body_arm_max = 90 + t * 28; a.head_arm_max = 80 + t * 24;
                        a.dmg_min = 42 + t * 11; a.dmg_max = 62 + t * 13; a.arm_mult = 0.80; a.dir_mult = 0.50;
                        a.pri_ap = 3; a.pri_fat = 6; a.pri_min_r = 1; a.pri_max_r = 6; a.pri_hit_b = 15; a.pri_dist_pen = -3; a.ideal_range = 5;
                        a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED; a.skills = SK_PRIMARY_RANGED | SK_RELOAD;
                    } else {
                        // Billman
                        a.hp_max = 70 + t * 14; a.fat_max = 100; a.msk = 62 + t * 11; a.mdef = 8 + t * 6; a.rdef = 8 + t * 4; a.init = 98;
                        a.body_arm_max = 110 + t * 35; a.head_arm_max = 95 + t * 30;
                        a.dmg_min = 48 + t * 12; a.dmg_max = 70 + t * 14; a.arm_mult = 1.35; a.dir_mult = 0.30;
                        a.pri_ap = 5; a.pri_fat = 14; a.pri_min_r = 1; a.pri_max_r = 2; a.ideal_range = 2; a.reach = 7;
                        a.flags |= FL_IS_2H | FL_HAS_POLEARM_WEP; a.skills = SK_PRIMARY_MELEE | SK_HOOK; a.perks = PERK_MAST_POLEARM;
                    }
                }
                _ => {
                    a.hp_max = 120 + t * 32; a.fat_max = 115; a.msk = 74 + t * 11; a.mdef = 18 + t * 9; a.rdef = 14 + t * 5; a.init = 95;
                    a.body_arm_max = 210 + t * 70; a.head_arm_max = 190 + t * 65;
                    a.dmg_min = 58 + t * 14; a.dmg_max = 82 + t * 15; a.arm_mult = 1.30; a.dir_mult = 0.42; a.pri_ap = 6; a.pri_fat = 14;
                    a.flags |= FL_IS_2H | FL_HVT_ELITE; a.perks = PERK_BATTLE_FORGED | PERK_BERSERK | PERK_UNDERDOG;
                    a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_STUN;
                }
            }
        }
        3 => {
            // Orc / Barbarian Heavy Chargers (+ occasional Armored Unhold with real `SK_FLING_BACK`!)
            let is_heavy = sub >= 1;
            a.hp_max = if is_heavy { 155 + t * 40 } else { 110 + t * 22 };
            a.fat_max = 125; a.msk = 62 + t * 10 + if is_heavy { 8 } else { 0 };
            a.mdef = 8 + t * 6 + if is_heavy { 6 } else { 0 }; a.init = 92;
            a.body_arm_max = if is_heavy { 195 + t * 65 } else { 100 + t * 38 };
            a.head_arm_max = if is_heavy { 175 + t * 60 } else { 88 + t * 32 };
            a.dmg_min = if is_heavy { 58 + t * 13 } else { 44 + t * 10 };
            a.dmg_max = if is_heavy { 82 + t * 15 } else { 62 + t * 12 };
            a.arm_mult = 1.35; a.dir_mult = 0.42; a.pri_ap = if is_heavy { 6 } else { 4 }; a.pri_fat = 14;
            a.flags |= if is_heavy { FL_IS_2H | FL_HVT_ELITE } else { 0 };
            a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | if is_heavy { SK_SPLIT_SHIELD } else { 0 };
            a.perks = PERK_BERSERK | PERK_PATHFINDER | if is_heavy { PERK_BATTLE_FORGED | PERK_STEEL_BROW } else { PERK_NIMBLE };
        }
        4 => {
            // Gen 80 Beasts Sub-type A: Pure Unholds (Normal + Armored Unholds WITH REAL `SK_FLING_BACK`!)
            let is_arm = sub >= 2;
            a.hp_max = if is_arm { 398 + t * 65 } else { 330 + t * 56 };
            a.fat_max = 220; a.msk = 63 + t * 7 + if is_arm { 4 } else { 0 };
            a.mdef = 8 + t * 3; a.brav = 120; a.init = 78;
            a.body_arm_max = if is_arm { 205 + t * 70 } else { 0 };
            a.head_arm_max = if is_arm { 185 + t * 65 } else { 0 };
            a.dmg_min = if is_arm { 48 + t * 10 } else { 40 + t * 9 };
            a.dmg_max = if is_arm { 71 + t * 12 } else { 61 + t * 11 };
            a.arm_mult = 1.15; a.dir_mult = 0.41; a.pri_ap = 4; a.pri_fat = 16;
            a.flags |= FL_BEAST | FL_HVT_ELITE | FL_IMM_KB | FL_IMM_STUN | FL_IMM_DISARM | if is_arm { FL_IS_ARMORED_UNHOLD } else { 0 };
            a.effects |= EFF_UNHOLD_RACIAL;
            a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_FLING_BACK;
            a.perks = PERK_STEEL_BROW | PERK_PATHFINDER | PERK_CRIPPLING;
            a.perks2 |= PERK2_RATTLE | PERK2_RATTLE_ANY_WEP;
        }
        5 => {
            // Gen 80 Beasts Sub-type B: Webknecht Spider + Frenzied Direwolf Swarm
            if sub == 0 {
                // Frenzied Direwolf (12 AP, 3-bite + Overwhelm)
                a.hp_max = 120 + t * 32; a.fat_max = 160; a.ap = 12; a.ap_max = 12; a.msk = 65 + t * 8; a.mdef = 11 + t * 4; a.init = 148;
                a.body_arm_max = 28 + t * 18; a.head_arm_max = 28 + t * 18;
                a.dmg_min = 32 + t * 9; a.dmg_max = 48 + t * 10; a.arm_mult = 0.82; a.dir_mult = 0.29; a.pri_ap = 4; a.pri_fat = 8;
                a.flags |= FL_BEAST | FL_IMM_DISARM; a.skills = SK_PRIMARY_MELEE; a.perks = PERK_OVERWHELM | PERK_PATHFINDER | if t >= 1 { PERK_NIMBLE } else { 0 };
            } else {
                // Webknecht Spider (Web Root + Poison Bite)
                a.hp_max = 76 + t * 20; a.fat_max = 150; a.ap = 10; a.ap_max = 10; a.msk = 63 + t * 8; a.mdef = 15 + t * 4; a.rdef = 16; a.init = 140;
                a.body_arm_max = 22 + t * 10; a.head_arm_max = 22 + t * 10;
                a.dmg_min = 28 + t * 8; a.dmg_max = 42 + t * 9; a.arm_mult = 0.78; a.dir_mult = 0.30; a.pri_ap = 4; a.pri_fat = 8;
                a.flags |= FL_BEAST | FL_IMM_DISARM; a.skills = SK_PRIMARY_MELEE | SK_WEB | SK_SPIDER_BITE | SK_FOOTWORK;
                a.perks = PERK_PATHFINDER | PERK_BACKSTABBER;
            }
        }
        6 => {
            // Gen 80 Beasts Sub-type C: Unhold (`SK_FLING_BACK`) + Frenzied Hyena Mix
            if sub >= 2 {
                let is_arm = t >= 1;
                a.hp_max = if is_arm { 392 + t * 62 } else { 328 + t * 55 };
                a.fat_max = 220; a.msk = 63 + t * 7; a.mdef = 9 + t * 3; a.brav = 120; a.init = 80;
                a.body_arm_max = if is_arm { 195 + t * 65 } else { 0 };
                a.head_arm_max = if is_arm { 175 + t * 60 } else { 0 };
                a.dmg_min = 44 + t * 11; a.dmg_max = 66 + t * 12; a.arm_mult = 1.15; a.dir_mult = 0.41; a.pri_ap = 4; a.pri_fat = 16;
                a.flags |= FL_BEAST | FL_HVT_ELITE | FL_IMM_KB | FL_IMM_STUN | FL_IMM_DISARM | if is_arm { FL_IS_ARMORED_UNHOLD } else { 0 };
                a.effects |= EFF_UNHOLD_RACIAL; a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_FLING_BACK; a.perks = PERK_STEEL_BROW | PERK_PATHFINDER;
                a.perks2 |= PERK2_RATTLE | PERK2_RATTLE_ANY_WEP;
            } else {
                // Frenzied Hyena (12 AP high-Init bleed + Overwhelm)
                a.hp_max = 108 + t * 26; a.fat_max = 160; a.ap = 12; a.ap_max = 12; a.msk = 64 + t * 8; a.mdef = 12 + t * 4; a.rdef = 10; a.init = 156;
                a.body_arm_max = 20 + t * 12; a.head_arm_max = 20 + t * 12;
                a.dmg_min = 28 + t * 8; a.dmg_max = 44 + t * 10; a.arm_mult = 0.80; a.dir_mult = 0.32; a.pri_ap = 4; a.pri_fat = 8;
                a.flags |= FL_BEAST | FL_IMM_DISARM; a.skills = SK_PRIMARY_MELEE | SK_HYENA_BITE;
                a.perks = PERK_OVERWHELM | PERK_FAST_ADAPTION | PERK_PATHFINDER | if t >= 1 { PERK_NIMBLE } else { 0 };
            }
        }
        7 => {
            // Gen 80 NEW: Goblins (Skirmisher w/ Net + Ambusher Poison Bow + Shaman Root + Overseer Heavy Xbow!)
            match sub {
                0 => {
                    // Goblin Skirmisher (Spear + Shield + Throw Net + Footwork)
                    a.hp_max = 52 + t * 11; a.fat_max = 98; a.msk = 60 + t * 9; a.mdef = 15 + t * 6; a.rdef = 18 + t * 6; a.init = 130;
                    a.body_arm_max = 70 + t * 24; a.head_arm_max = 60 + t * 22;
                    a.dmg_min = 30 + t * 7; a.dmg_max = 45 + t * 9; a.arm_mult = 0.86; a.dir_mult = 0.32; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_IS_GOBLIN | FL_HAS_SHIELD | FL_BAG_NET; a.sh_cond = 24; a.sh_mdef = 15; a.sh_rdef = 20;
                    a.skills = SK_PRIMARY_MELEE | SK_THROW_NET | SK_FOOTWORK | SK_SHIELDWALL;
                    a.perks = PERK_DODGE | PERK_QUICK_HANDS | PERK_PATHFINDER;
                }
                1 => {
                    // Goblin Ambusher (Poison Bow + Footwork + Bullseye)
                    a.hp_max = 46 + t * 9; a.fat_max = 95; a.rsk = 64 + t * 11; a.mdef = 13 + t * 5; a.rdef = 20 + t * 6; a.init = 136; a.ammo = 15;
                    a.body_arm_max = 50 + t * 18; a.head_arm_max = 44 + t * 16;
                    a.dmg_min = 30 + t * 8; a.dmg_max = 47 + t * 10; a.arm_mult = 0.60; a.dir_mult = 0.40;
                    a.pri_ap = 4; a.pri_fat = 10; a.pri_min_r = 2; a.pri_max_r = 7; a.pri_dist_pen = -4; a.ideal_range = 6;
                    a.flags |= FL_IS_GOBLIN | FL_IS_2H | FL_IS_RANGED | FL_IS_BOW;
                    a.skills = SK_PRIMARY_RANGED | SK_AIMED_SHOT | SK_FOOTWORK;
                    a.perks = PERK_DODGE | PERK_BULLSEYE | PERK_PATHFINDER;
                    a.perks2 |= PERK2_GOBLIN_POISONER;
                }
                _ => {
                    if rng.randint(0, 1) == 0 {
                        // Goblin Shaman (`FL_HVT_CASTER` + `SK_WEB` root control!)
                        a.hp_max = 68 + t * 12; a.fat_max = 110; a.msk = 45; a.mdef = 14 + t * 5; a.rdef = 20 + t * 6; a.init = 118;
                        a.body_arm_max = 45; a.head_arm_max = 45; a.ideal_range = 7;
                        a.dmg_min = 20; a.dmg_max = 30; a.pri_ap = 4; a.pri_fat = 8;
                        a.flags |= FL_IS_GOBLIN | FL_HVT_CASTER;
                        a.skills = SK_PRIMARY_MELEE | SK_WEB | SK_FOOTWORK;
                        a.perks = PERK_NIMBLE | PERK_DODGE | PERK_PATHFINDER;
                    } else {
                        // Goblin Overseer (`FL_HVT_ELITE` Heavy Xbow knockback sniper!)
                        a.hp_max = 88 + t * 18; a.fat_max = 115; a.rsk = 72 + t * 10; a.mdef = 16 + t * 6; a.rdef = 20 + t * 6; a.init = 122; a.ammo = 14;
                        a.body_arm_max = 110 + t * 35; a.head_arm_max = 95 + t * 30;
                        a.dmg_min = 50 + t * 12; a.dmg_max = 72 + t * 14; a.arm_mult = 0.85; a.dir_mult = 0.55;
                        a.pri_ap = 3; a.pri_fat = 6; a.pri_min_r = 1; a.pri_max_r = 6; a.pri_hit_b = 15; a.pri_dist_pen = -3; a.ideal_range = 5;
                        a.flags |= FL_IS_GOBLIN | FL_HVT_ELITE | FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED;
                        a.skills = SK_PRIMARY_RANGED | SK_RELOAD | SK_FOOTWORK;
                        a.perks = PERK_NIMBLE | PERK_BULLSEYE | PERK_OVERWHELM;
                    }
                }
            }
        }
        8 => {
            // Gen 80 NEW: Southern High-Ranged / Assassins + Multi-Champion High-Pressure!
            match sub {
                0 => {
                    // Conscript / Conscript Polearm
                    let is_pole = rng.randint(0, 2) == 0;
                    a.hp_max = 68 + t * 14; a.fat_max = 100; a.msk = 58 + t * 10; a.mdef = 10 + t * 7; a.rdef = 10 + t * 5; a.init = 108;
                    a.body_arm_max = 105 + t * 40; a.head_arm_max = 95 + t * 35;
                    if is_pole {
                        a.dmg_min = 44 + t * 11; a.dmg_max = 64 + t * 13; a.arm_mult = 1.25; a.dir_mult = 0.30;
                        a.pri_ap = 5; a.pri_fat = 14; a.pri_min_r = 1; a.pri_max_r = 2; a.ideal_range = 2; a.reach = 7;
                        a.flags |= FL_IS_2H | FL_HAS_POLEARM_WEP; a.skills = SK_PRIMARY_MELEE; a.perks = PERK_NIMBLE | PERK_DODGE;
                    } else {
                        a.dmg_min = 34 + t * 9; a.dmg_max = 50 + t * 11; a.pri_ap = 4; a.pri_fat = 10;
                        a.flags |= FL_HAS_SHIELD; a.sh_cond = 32; a.sh_mdef = 15; a.sh_rdef = 15;
                        a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL; a.perks = PERK_NIMBLE | PERK_DODGE;
                    }
                }
                1 => {
                    // Southern High-Ranged Gunner / Stalker
                    a.hp_max = 64 + t * 12; a.fat_max = 100; a.rsk = 66 + t * 11; a.mdef = 8 + t * 5; a.rdef = 14 + t * 6; a.init = 114; a.ammo = 14;
                    a.body_arm_max = 80 + t * 25; a.head_arm_max = 70 + t * 22;
                    a.dmg_min = 42 + t * 11; a.dmg_max = 64 + t * 13; a.arm_mult = 0.90; a.dir_mult = 0.42;
                    a.pri_ap = 3; a.pri_fat = 8; a.pri_min_r = 1; a.pri_max_r = 5; a.pri_hit_b = 12; a.pri_dist_pen = -3; a.ideal_range = 4;
                    a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED;
                    a.skills = SK_PRIMARY_RANGED | SK_RELOAD; a.perks = PERK_OVERWHELM | PERK_FEARSOME | PERK_NIMBLE;
                }
                _ => {
                    if rng.randint(0, 1) == 0 {
                        // Southern Assassin (`SK_POCKET_SAND + SK_THROW_NET + Overwhelm + Dodge + Nimble`)
                        a.hp_max = 95 + t * 24; a.fat_max = 115; a.msk = 74 + t * 11; a.mdef = 24 + t * 8; a.rdef = 22 + t * 6; a.init = 142;
                        a.body_arm_max = 110 + t * 25; a.head_arm_max = 100 + t * 22;
                        a.dmg_min = 44 + t * 11; a.dmg_max = 66 + t * 13; a.arm_mult = 0.95; a.dir_mult = 0.42; a.pri_ap = 4; a.pri_fat = 10;
                        a.flags |= FL_HVT_ELITE | FL_BAG_NET;
                        a.skills = SK_PRIMARY_MELEE | SK_POCKET_SAND | SK_THROW_NET | SK_FOOTWORK;
                        a.pocket_sand_uses = 2;
                        a.perks = PERK_NIMBLE | PERK_DODGE | PERK_RELENTLESS | PERK_OVERWHELM | PERK_DUELIST;
                    } else {
                        // Southern Officer (`FL_HVT_ELITE`, Champion-eligible!)
                        a.hp_max = 125 + t * 30; a.fat_max = 120; a.msk = 76 + t * 10; a.mdef = 22 + t * 8; a.rdef = 16 + t * 5; a.init = 112;
                        a.body_arm_max = 210 + t * 60; a.head_arm_max = 195 + t * 55;
                        a.dmg_min = 56 + t * 13; a.dmg_max = 80 + t * 15; a.arm_mult = 1.25; a.dir_mult = 0.42; a.pri_ap = 6; a.pri_fat = 14;
                        a.flags |= FL_IS_2H | FL_HVT_ELITE;
                        a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_ROTATION;
                        a.perks = PERK_BATTLE_FORGED | PERK_UNDERDOG | PERK_BERSERK;
                    }
                }
            }
        }
        9 => {
            // Ancient Undead Legion (`family == 9`)
            let is_hg = sub >= 2;
            let is_pike = sub == 1;
            a.hp_max = if is_hg { 102 + t * 22 } else { 66 + t * 14 }; a.fat_max = 100; a.morale = MORALE_IGNORE;
            a.msk = 60 + t * 10 + if is_hg { 10 } else { 0 }; a.mdef = 12 + t * 6 + if is_hg { 6 } else { 0 }; a.init = 60;
            a.body_arm_max = if is_hg { 205 + t * 50 } else { 125 + t * 38 };
            a.head_arm_max = if is_hg { 185 + t * 45 } else { 110 + t * 34 };
            a.dmg_min = if is_hg { 50 + t * 12 } else { 36 + t * 9 };
            a.dmg_max = if is_hg { 70 + t * 14 } else { 52 + t * 11 };
            a.arm_mult = 1.20; a.dir_mult = 0.35;
            a.pri_ap = if is_pike { 5 } else if is_hg { 6 } else { 4 };
            a.pri_min_r = 1; a.pri_max_r = if is_pike { 2 } else { 1 }; a.ideal_range = a.pri_max_r;
            a.flags |= FL_UNDEAD | FL_SKELETON | FL_IMM_BLEED | if is_pike || is_hg { FL_IS_2H } else { FL_HAS_SHIELD };
            if !is_pike && !is_hg { a.sh_cond = 38; a.sh_mdef = 18; a.sh_rdef = 18; }
            a.skills = SK_PRIMARY_MELEE | if !is_pike && !is_hg { SK_SHIELDWALL } else { 0 };
            a.perks = PERK_BATTLE_FORGED | PERK_SHIELD_MASTERY;
        }
        10 => {
            // Gen 81 NEW: Heavy Armored Orc Assault Camp (Orc Warlord + Heavy Orc Warriors + Berserkers + Young!)
            match sub {
                0 => {
                    // Orc Young Charger (authentic `actives.charge` leap + stun!)
                    a.hp_max = 115 + t * 18; a.fat_max = 135; a.msk = 56 + t * 8; a.mdef = 4 + t * 4; a.init = 96;
                    a.body_arm_max = 75 + t * 35; a.head_arm_max = 65 + t * 30;
                    a.dmg_min = 38 + t * 9; a.dmg_max = 56 + t * 11; a.arm_mult = 1.15; a.dir_mult = 0.35;
                    a.pri_ap = 4; a.pri_fat = 12; a.flags |= FL_HAS_SHIELD; a.flags2 |= FL2_HAS_CHARGE; a.sh_cond = 30; a.sh_mdef = 14; a.sh_rdef = 14;
                    a.skills = SK_PRIMARY_MELEE | SK_STUN; a.perks = PERK_PATHFINDER;
                }
                1 => {
                    // Heavy Armored Orc Warrior (High armor + Split Shield + Line Breaker!)
                    a.hp_max = 185 + t * 30; a.fat_max = 150; a.msk = 66 + t * 8; a.mdef = 8 + t * 5; a.init = 76;
                    a.body_arm_max = 220 + t * 65; a.head_arm_max = 195 + t * 60;
                    a.dmg_min = 52 + t * 12; a.dmg_max = 74 + t * 14; a.arm_mult = 1.35; a.dir_mult = 0.36;
                    a.pri_ap = 4; a.pri_fat = 14; a.flags |= FL_HAS_SHIELD | FL_HVT_ELITE; a.flags2 |= FL2_HAS_LINE_BREAKER; a.sh_cond = 48; a.sh_mdef = 16; a.sh_rdef = 16;
                    a.skills = SK_PRIMARY_MELEE | SK_SPLIT_SHIELD | SK_SHIELDWALL;
                    a.perks = PERK_BATTLE_FORGED | PERK_STEEL_BROW | PERK_PATHFINDER;
                }
                _ => {
                    // Orc Berserker / Orc Warlord (Heavy 2H armor-crushing elite + Charge/Rage or Warcry/Line Breaker!)
                    let is_wl = t >= 1 && rng.randint(0, 2) == 0;
                    a.hp_max = if is_wl { 290 + t * 40 } else { 205 + t * 35 };
                    a.fat_max = 175; a.msk = 70 + t * 8; a.mdef = 10 + t * 5; a.brav = 90; a.init = 88;
                    a.body_arm_max = if is_wl { 290 + t * 65 } else { 85 + t * 35 };
                    a.head_arm_max = if is_wl { 260 + t * 60 } else { 75 + t * 30 };
                    a.dmg_min = 66 + t * 14; a.dmg_max = 94 + t * 16; a.arm_mult = 1.45; a.dir_mult = 0.44;
                    a.pri_ap = 6; a.pri_fat = 16; a.flags |= FL_IS_2H | FL_HVT_ELITE | FL_IMM_KB;
                    if is_wl {
                        a.flags2 |= FL2_HAS_WARCRY | FL2_HAS_LINE_BREAKER;
                    } else {
                        a.flags2 |= FL2_IS_ORC_BERSERKER | FL2_HAS_CHARGE;
                    }
                    a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_SPLIT_SHIELD;
                    a.perks = PERK_BERSERK | PERK_BATTLE_FORGED | PERK_STEEL_BROW | PERK_KILLING_FRENZY;
                }
            }
        }
        _ => {
            // Gen 81 NEW (`family == 11`): Multi-Champion Elite Brawl & Ghoul-Nomad Ambush!
            match sub {
                0 => {
                    // Nachzehrer Ghoul / Fast Swarm Skirmisher
                    a.hp_max = 96 + t * 26; a.fat_max = 150; a.ap = 10; a.ap_max = 10; a.msk = 62 + t * 9; a.mdef = 10 + t * 4; a.init = 138;
                    a.body_arm_max = 18 + t * 14; a.head_arm_max = 18 + t * 14;
                    a.dmg_min = 34 + t * 9; a.dmg_max = 52 + t * 11; a.arm_mult = 0.78; a.dir_mult = 0.36; a.pri_ap = 4; a.pri_fat = 8;
                    a.flags |= FL_BEAST | FL_IMM_DISARM; a.skills = SK_PRIMARY_MELEE;
                    a.perks = PERK_OVERWHELM | PERK_PATHFINDER | PERK_FAST_ADAPTION;
                }
                1 => {
                    // Bandit Marksman / Nomad Stalker Sniper
                    a.hp_max = 64 + t * 12; a.fat_max = 100; a.rsk = 64 + t * 12; a.mdef = 8 + t * 5; a.rdef = 14 + t * 5; a.init = 116; a.ammo = 14;
                    a.body_arm_max = 82 + t * 28; a.head_arm_max = 72 + t * 24;
                    a.dmg_min = 38 + t * 10; a.dmg_max = 58 + t * 12; a.arm_mult = 0.80; a.dir_mult = 0.44;
                    a.pri_ap = 3; a.pri_fat = 7; a.pri_min_r = 1; a.pri_max_r = 6; a.pri_hit_b = 12; a.pri_dist_pen = -3; a.ideal_range = 5;
                    a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED; a.skills = SK_PRIMARY_RANGED | SK_RELOAD;
                    a.perks = PERK_BULLSEYE | PERK_NIMBLE | PERK_DODGE;
                }
                _ => {
                    // Multi-Champion Boss (Barbarian King / Hedge Knight / Bandit Leader)
                    a.hp_max = 148 + t * 34; a.fat_max = 135; a.msk = 76 + t * 10; a.mdef = 20 + t * 8; a.rdef = 14 + t * 5; a.brav = 85; a.init = 106;
                    a.body_arm_max = 225 + t * 65; a.head_arm_max = 205 + t * 60;
                    a.dmg_min = 60 + t * 14; a.dmg_max = 86 + t * 16; a.arm_mult = 1.32; a.dir_mult = 0.42;
                    a.pri_ap = 6; a.pri_fat = 14; a.flags |= FL_IS_2H | FL_HVT_ELITE;
                    a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_STUN | SK_ADRENALINE;
                    a.perks = PERK_BATTLE_FORGED | PERK_BERSERK | PERK_KILLING_FRENZY | PERK_UNDERDOG | PERK_STEEL_BROW;
                }
            }
        }
    }

    // Tier=2 High-Pressure Champion Promotion (2-4 Champions per late-game camp!)
    if make_champ && (a.flags & FL_HVT_CASTER) == 0 {
        a.effects |= EFF_CHAMPION;
        a.flags |= FL_HVT_ELITE;
        a.hp_max = ((a.hp_max as f32) * 1.25) as i16;
        a.msk += 8;
        a.mdef += 6;
        a.rdef += 5;
        a.dmg_min = ((a.dmg_min as f32) * 1.12) as i16;
        a.dmg_max = ((a.dmg_max as f32) * 1.12) as i16;
    }

    finalize_proc_actor(&mut a, is_night);
    a
}

fn place_unit_column(state: &mut FlatBattleState, mut a: FlatActor, col_x: usize, row_y: usize) {
    let uid = state.n_actors;
    if uid >= MAX_ACTORS {
        return;
    }
    let width = state.map.width;
    let height = state.map.height;
    let n_tiles = state.map.n_tiles;
    let cx0 = col_x.clamp(1, width - 2);
    let cy0 = row_y.clamp(1, height - 2);
    let mut t_idx = (cx0 * height + cy0) as i16;
    if state.occ_actor[t_idx as usize] >= 0 || state.map.static_blocked[t_idx as usize] != 0 {
        'search: for dx_step in 0..4usize {
            let cx = if a.side == 0 {
                cx0.saturating_sub(dx_step).max(1)
            } else {
                (cx0 + dx_step).min(width - 2)
            };
            for dy in 0..height {
                let cy = ((cy0 + dy) % (height - 2)) + 1;
                let cand = (cx * height + cy) as i16;
                if (cand as usize) < n_tiles && state.occ_actor[cand as usize] < 0 && state.map.static_blocked[cand as usize] == 0 {
                    t_idx = cand;
                    break 'search;
                }
            }
        }
    }
    a.uid = uid as u16;
    a.tile = t_idx;
    a.hydrate_default_skill_slots();
    state.actors[uid] = a;
    state.occ_actor[t_idx as usize] = uid as i16;
    state.n_actors += 1;
}

fn mirror_side0_to_side1(state: &mut FlatBattleState, n_side0: usize) {
    let width = state.map.width;
    let height = state.map.height;
    let n_tiles = state.map.n_tiles;
    for i in 0..n_side0 {
        let uid = state.n_actors;
        if uid >= MAX_ACTORS {
            break;
        }
        let mut e = state.actors[i];
        e.uid = uid as u16;
        e.side = 1;
        e.orig_side = 1;
        let px = state.map.pos_x[e.tile as usize] as usize;
        let py = state.map.pos_y[e.tile as usize] as usize;
        let ex = (width - 1).saturating_sub(px).clamp(1, width - 2);
        let mut t_idx = (ex * height + py) as i16;
        if state.occ_actor[t_idx as usize] >= 0 || state.map.static_blocked[t_idx as usize] != 0 {
            for dy in 0..height {
                let cand = (ex * height + ((py + dy) % (height - 2) + 1)) as i16;
                if (cand as usize) < n_tiles && state.occ_actor[cand as usize] < 0 && state.map.static_blocked[cand as usize] == 0 {
                    t_idx = cand;
                    break;
                }
            }
        }
        e.tile = t_idx;
        state.actors[uid] = e;
        state.occ_actor[t_idx as usize] = uid as i16;
        state.n_actors += 1;
    }
}

/// Generate a balanced, non-trivial procedural battle state (`0` overlap with frozen snapshots!).
/// - `p_style`:
///     `0` = Balanced Living (w/ Bannerman + Javelin Thrower)
///     `1` = Anatomist / Late Tempo Meta
///     `2` = Ranged-Heavy Skirmish
///     `3` = Solidified Heavy 2H Frontline (p_style=3!)
///     `4` = Pale Sovereign (Champion/Scourge Mentor + Guards)
///     `5` = Real Camp Template Mirror (`Noble19 / Nomad20 / Barbarian18 / Southern19 / Orc17`, symmetric!)
///     `6` = Cross-Archetype Pure-Living Civil War (incl. Peasant16 & GladElite12!)
///     `7` = Pale Champion (`oath=1`) vs Pale Scourge (`oath=2`) Civil War
///     `8` = Gen 81 `Peasant16` (14-16 man Peasant Militia + Handgonne + Headshot Flail + Active BF Greatsword)
///     `9` = Gen 81 `GladElite12` (10-12 man Elite Gladiators + 0-AP Mace/Dagger + Flail Duelist + High-MDef Tanks)
///     `10` = explicit V1.8.0 rules/strategy fixture with the base ghost and all six promotion branches.
/// - `e_family`: `0..=11` (see `GEN81_ENEMY_SCHED`).
pub fn generate_procedural_battle(seed: u64, tier: u8, p_style: u8, e_family: u8) -> FlatBattleState {
    let mut rng = FastRng::new(seed ^ 0xA5A5_1337_CAFE_BABE);
    let ghost_fixture = p_style == 10;
    let ps = if ghost_fixture { 10 } else { p_style % 10 };
    let is_camp_mirror = ps == 5;
    let is_large_line = is_camp_mirror || ps == 8 || (e_family % 12) == 10;
    let width = if is_large_line { 28usize } else { 26usize };
    let height = if is_large_line { 20usize } else { 18usize };
    let fmap = generate_procedural_map(&mut rng, width, height, 0.22);
    let is_night = fmap.is_night;

    let mut state = FlatBattleState {
        map: Arc::new(fmap),
        actors: [FlatActor::default(); MAX_ACTORS],
        n_actors: 0,
        init_actor_count: 0,
        occ_actor: [-1; MAX_TILES],
        corpse_tile: [0; MAX_TILES],
        corpse_max_hp: [0; MAX_TILES],
        corpse_armor: [0; MAX_TILES],
        corpse_armor_parts: [[-1; 4]; MAX_TILES],
        turn_queue: [0; MAX_TQ],
        tq_head: 0,
        tq_tail: 0,
        round: 0,
        oath: if ps == 4 { if rng.randint(0, 1) == 0 { 1 } else { 2 } } else if ps == 7 || ghost_fixture { 1 } else { 0 },
        gen82_living_tactics: false,
        g83_tac_mask: 0,
        skel_free: if ps == 4 || ps == 7 { 2 } else { 0 },
        zombie_free: if ps == 4 || ps == 7 { 2 } else { 0 },
        corpse_pool: if ps == 4 { 3 } else { 0 },
        cshot_rem: 3,
        lich_deployed: 0,
        rng: FastRng::new(seed),
        p_dmg: 0,
        e_dmg: 0,
        p_kills: 0,
        e_kills: 0,
        soul_chain_marked_uid: -1,
        soul_bind_used: 0,
        hold_steady_used: [0, 0],
        self_res: [(0, -1, -1, 0); 16],
        n_self_res: 0,
        focus_targets: [[-1, -1], [-1, -1]],
        active_uid: -1,
        tq_partial: false,
        is_mirror: is_camp_mirror || ps == 6 || ps == 7,
        legacy_g82: false,
        use_u_pve: !(is_camp_mirror || ps == 6 || ps == 7),
        max_cands_override: 0,
        squad_focus_uid: -1,
        squad_line_anchor: 0,
        critical_budget_ms: 0,
        recent_kill_tile: -1,
        fire_tile_turns: [0; MAX_TILES],
        blitzkrieg_used: [0, 0],
        onslaught_used: [0, 0],
        soul_chain_avail: 1,
        soul_chain_thr: 30,
        soul_bind_avail: 1,
        skill_exec_seq: 1,
        pending_death_bursts: [(0, -1, 0, 0, 0, 0, 0); 8],
        n_pending_death_bursts: 0,
        death_burst_defer_depth: 0,
    };

    // === MODE 5: Real Camp Template Symmetric Mirrors (`Noble19 / Nomad20 / Barbarian18 / Southern19 / Orc17`) ===
    if is_camp_mirror {
        let tmpl = e_family % 5; // 0=Noble19, 1=Nomad20, 2=Barbarian18, 3=Southern19, 4=Orc17
        let (fam_id, n_side, subs): (u8, usize, &[u8]) = match tmpl {
            0 => (2, 16, &[0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2]), // Noble19-style
            1 => (0, 16, &[0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2]), // Nomad20-style
            2 => (3, 15, &[0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2]),    // Barbarian18-style
            3 => (8, 16, &[0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2]), // Southern19-style
            _ => (3, 15, &[0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2]),    // Orc17-style
        };
        let eff_t = tier.max(1);
        for i in 0..n_side {
            let sub = subs[i % subs.len()];
            let is_ch = sub == 2 && i >= n_side.saturating_sub(2);
            let mut u = make_enemy_unit(state.n_actors as u16, 0, fam_id, sub, eff_t, is_ch, &mut rng, is_night);
            // Add Bannerman (`SK_RALLY`) to Noble/Southern camp mirrors for authentic morale dynamics
            if (tmpl == 0 || tmpl == 3) && i == n_side - 3 {
                u.skills |= SK_RALLY;
                u.flags2 |= FL2_HAS_BANNER;
                u.brav = 95;
            }
            let is_back = u.is_ranged() || (u.flags & FL_HVT_CASTER) != 0 || u.pri_max_r >= 2;
            let px = if is_back { 6 } else { 8 };
            let py = 2 + (i * (height - 4)) / n_side.max(1);
            place_unit_column(&mut state, u, px, py);
        }
        let n0 = state.n_actors;
        mirror_side0_to_side1(&mut state, n0);
        state.init_actor_count = state.n_actors;
        return state;
    }

    // === Player Role Rosters (all living styles include Bannerman `6`, Thrower `7`, plus Gen 81 Peasant16 & GladElite12!) ===
    let roster_for = |st: u8| -> [u8; 16] {
        match st {
            0 => [0, 0, 0, 1, 1, 2, 3, 6, 7, 4, 1, 2, 0, 1, 3, 4],     // Balanced Living + Banner + Thrower
            1 => [0, 0, 1, 1, 2, 2, 3, 6, 7, 4, 10, 9, 1, 2, 3, 7],    // Anatomist / High-Tempo Duelist + Thrower
            2 => [0, 0, 0, 3, 3, 6, 7, 8, 4, 4, 2, 4, 0, 3, 7, 8],     // Ranged-Heavy Skirmish + Handgonne + Thrower
            3 => [0, 0, 0, 1, 1, 11, 6, 1, 2, 1, 3, 7, 0, 1, 11, 3],   // Solidified p_style=3 Heavy 2H Frontline (Bannerman inside top 8!)
            8 => [0, 0, 0, 0, 11, 11, 6, 9, 9, 2, 3, 3, 8, 8, 7, 4],   // Gen 81 Peasant16 (14-16 Militia + Bannerman + Handgonne + Flail + BF GS!)
            9 => [0, 0, 1, 1, 11, 10, 6, 9, 9, 2, 10, 7, 1, 10, 9, 3], // Gen 85 GladElite12 (Bannerman at idx 6 so 9-man squads never lose Bannerman!)
            _ => [5, 5, 5, 0, 0, 1, 6, 2, 3, 7, 4, 5, 5, 0, 1, 5],     // Pale Sovereign Champion/Scourge (living Bannerman inside 9-man squad!)
        }
    };

    // Apply authentic Peasant16 / GladElite12 origin stat flavor cleanly before placement
    let apply_origin_flavor = |a: &mut FlatActor, style: u8| {
        if style == 8 {
            // Peasant Militia: lower individual MSk/MDef offset by 14-16 headcount!
            a.msk = (a.msk - 5).max(40);
            a.mdef = (a.mdef - 3).max(0);
            a.r1_msk_unbaked = a.msk as f32;
            a.r1_mdef_unbaked = (a.mdef + a.r1_sh_mdef + a.r1_dodge_bonus) as f32;
        } else if style == 9 {
            // Elite Gladiators: crisp INI/MSk/MDef tempo edge!
            a.msk += 3;
            a.mdef += 2;
            a.init += 5;
            a.base_init = a.init;
            a.r1_init_base = a.init;
            a.r1_msk_unbaked = a.msk as f32;
            a.r1_mdef_unbaked = (a.mdef + a.r1_sh_mdef + a.r1_dodge_bonus) as f32;
        }
    };

    // === MODE 6: Cross-Archetype Pure-Living Civil War (includes Peasant16 & GladElite12!) ===
    if ps == 6 {
        const LIV_STYLES: [u8; 6] = [0, 1, 2, 3, 8, 9];
        let idx0 = (e_family as usize) % LIV_STYLES.len();
        let idx1 = (idx0 + 1 + ((rng.next_u64() as usize) % (LIV_STYLES.len() - 1))) % LIV_STYLES.len();
        let s0 = LIV_STYLES[idx0];
        let s1 = LIV_STYLES[idx1];
        let n_for = |st: u8| -> usize {
            if st == 8 {
                if tier == 0 { 12 } else if tier == 1 { 14 } else { 15 }
            } else if tier == 0 {
                9
            } else if tier == 1 {
                10
            } else {
                12
            }
        };
        let n0 = n_for(s0);
        let n1 = n_for(s1);
        let r0 = roster_for(s0);
        let r1 = roster_for(s1);
        for i in 0..n0 {
            let role = r0[i];
            let mut a = make_player_unit(state.n_actors as u16, 0, role, tier, &mut rng, is_night);
            apply_origin_flavor(&mut a, s0);
            let is_back = matches!(role, 3 | 4 | 6 | 7 | 8);
            place_unit_column(&mut state, a, if is_back { 4 } else { 6 }, 2 + (i * (height - 4)) / n0.max(1));
        }
        for i in 0..n1 {
            let role = r1[i];
            let mut a = make_player_unit(state.n_actors as u16, 1, role, tier, &mut rng, is_night);
            apply_origin_flavor(&mut a, s1);
            let is_back = matches!(role, 3 | 4 | 6 | 7 | 8);
            place_unit_column(&mut state, a, if is_back { width - 5 } else { width - 7 }, 2 + (i * (height - 4)) / n1.max(1));
        }
        state.init_actor_count = state.n_actors;
        return state;
    }

    // === MODE 7: Pale Champion (`oath=1`) vs Pale Scourge (`oath=2`) Civil War ===
    if ps == 7 {
        let n_p: usize = if tier == 0 { 8 } else if tier == 1 { 10 } else { 11 };
        let r_pale = roster_for(4);
        for side in 0..2u8 {
            let oath_s = if side == 0 { 1u8 } else { 2u8 };
            for i in 0..n_p {
                let u = if i == n_p - 1 {
                    make_pale_mentor(state.n_actors as u16, side, tier, oath_s, is_night)
                } else {
                    make_player_unit(state.n_actors as u16, side, r_pale[i], tier, &mut rng, is_night)
                };
                let is_back = u.is_chief() || matches!(r_pale[i], 3 | 4 | 6 | 7);
                let cx = if side == 0 {
                    if is_back { 4 } else { 6 }
                } else if is_back {
                    width - 5
                } else {
                    width - 7
                };
                place_unit_column(&mut state, u, cx, 3 + (i * 11) / n_p.max(1));
            }
        }
        state.init_actor_count = state.n_actors;
        return state;
    }

    // === STANDARD PvE (`p_style` 0..=4, 8=Peasant16, 9=GladElite12 vs Enemy Family `0..=11`) ===
    let p_roles = roster_for(ps);
    let n_player: usize = if ps == 8 {
        if tier == 0 { 14 } else if tier == 1 { 15 } else { 16 }
    } else if ps == 9 {
        if tier == 0 { 9 } else if tier == 1 { 10 } else { 12 }
    } else if tier == 0 {
        9
    } else if tier == 1 {
        11
    } else {
        12
    };
    let wounded_early = tier == 0 && rng.next_f32() < 0.22;
    for i in 0..n_player {
        let role = p_roles[i];
        let mut a = if ghost_fixture && i < 7 {
            make_pale_ghost(state.n_actors as u16, i)
        } else if (ps == 4 || ghost_fixture) && i == n_player - 1 {
            make_pale_mentor(state.n_actors as u16, 0, tier, state.oath, is_night)
        } else {
            let mut u = make_player_unit(state.n_actors as u16, 0, role, tier, &mut rng, is_night);
            apply_origin_flavor(&mut u, ps);
            if ghost_fixture && i == 7 {
                // Non-blood Soulbound post-roll adjustments (V1.8.0).
                u.hp_max += 10;
                u.hp += 10;
                u.msk += 8;
                u.r1_msk_unbaked += 8.0;
                u.mdef += 5;
                u.base_mdef += 5;
                u.r1_mdef_unbaked += 5.0;
            }
            u
        };
        // Authentic early-game long-tail: back-to-back contract wounded/damaged-armor start (~22% of tier=0)
        if wounded_early && !a.is_chief() && rng.next_f32() < 0.45 {
            let keep_frac = 0.68 + rng.next_f32() * 0.20;
            a.hp = ((a.hp_max as f32) * keep_frac).round().max(18.0) as i16;
            a.body_arm = ((a.body_arm_max as f32) * keep_frac).round() as i16;
            a.head_arm = ((a.head_arm_max as f32) * keep_frac).round() as i16;
        }
        let is_back = a.is_chief() || matches!(role, 3 | 4 | 6 | 7 | 8);
        place_unit_column(&mut state, a, if is_back { 4 } else { 6 }, 2 + (i * (height - 4)) / n_player.max(1));
    }

    let ef = e_family % 12;
    // Calibrated enemy headcounts across all 12 families so Plan A WR sits cleanly in 25%-68% across every family!
    let base_enemy: usize = match (ef, tier) {
        (0, 0) => 8,  (0, 1) => 10, (0, _) => 12, // Nomad
        (1, 0) => 12, (1, 1) => 15, (1, _) => 18, // Necro
        (2, 0) => 10, (2, 1) => 13, (2, _) => 16, // Noble
        (3, 0) => 7,  (3, 1) => 9,  (3, _) => 11, // Orc/Barbarian
        (4, 0) => 3,  (4, 1) => 4,  (4, _) => 5,  // Beasts A: Pure Unholds (SK_FLING_BACK!)
        (5, 0) => 11, (5, 1) => 14, (5, _) => 17, // Beasts B: Spider + Direwolf Swarm
        (6, 0) => 8,  (6, 1) => 11, (6, _) => 13, // Beasts C: Unhold + Hyena Mix
        (7, 0) => 13, (7, 1) => 17, (7, _) => 20, // Goblins (Shaman + Overseer + Net + Ambushers)
        (8, 0) => 8,  (8, 1) => 11, (8, _) => 13, // Southern High-Ranged / Assassins + Multi-Champ
        (9, 0) => 9,  (9, 1) => 12, (9, _) => 15, // Ancient Legion
        (10, 0) => 8, (10, 1) => 12, (10, _) => 15, // Gen 81: Heavy Armored Orc Assault (18+ vs Peasant16!)
        (_, 0) => 10, (_, 1) => 13, (_, _) => 15, // Gen 81: Multi-Champion Brawl / Ghoul-Nomad Ambush!
    };
    let scaled_enemy = if ps == 8 {
        ((base_enemy as f32) * 1.24).round() as usize
    } else if ps == 9 {
        ((base_enemy as f32) * 1.18).round() as usize
    } else {
        base_enemy
    };
    let n_enemy = scaled_enemy.min(MAX_ACTORS - state.n_actors);

    // Tier=2 high-pressure: promote 2-4 Champions on elite human/orc/nomad/southern/boss camps!
    let n_champs: usize = if ef == 11 {
        if tier == 0 { 1 } else if tier == 1 { 2 } else { 3 }
    } else if tier >= 2 && matches!(ef, 0 | 2 | 3 | 8 | 10) {
        rng.randint(2, 4) as usize
    } else if tier == 1 && matches!(ef, 0 | 2 | 3 | 8 | 10) {
        1
    } else {
        0
    };
    let mut champs_placed = 0usize;

    for i in 0..n_enemy {
        let sub = match ef {
            1 => {
                if i == n_enemy - 1 { 2 } else if i % 4 == 3 { 1 } else { 0 }
            }
            4 => {
                if i < (n_enemy / 2).max(1) { 0 } else { 2 }
            }
            5 => {
                if i % 2 == 0 { 0 } else { 1 }
            }
            6 => {
                let n_u = if tier == 0 { 1 } else if tier == 1 { 2 } else { 3 };
                if i < n_u { 2 } else { 0 }
            }
            7 => {
                if i >= n_enemy.saturating_sub(2) { 2 } else if i % 2 == 1 { 1 } else { 0 }
            }
            8 => {
                if i % 4 == 3 { 2 } else if i % 3 == 2 { 1 } else { 0 }
            }
            10 => {
                // Heavy Orc Assault: 2-3 Warlord/Berserkers + ~50% Heavy Armored Warriors + Young chargers
                if i >= n_enemy.saturating_sub(3) { 2 } else if i % 2 == 0 { 1 } else { 0 }
            }
            11 => {
                // Multi-Champ Brawl + Ghoul/Marksman mix: top 3 slots are Champion bosses, rest Ghouls + Snipers
                if i >= n_enemy.saturating_sub(3) { 2 } else if i % 3 == 2 { 1 } else { 0 }
            }
            _ => {
                if i % 4 == 3 { 2 } else if i % 3 == 2 { 1 } else { 0 }
            }
        };
        let make_ch = sub == 2 && champs_placed < n_champs;
        if make_ch {
            champs_placed += 1;
        }
        let e = make_enemy_unit(state.n_actors as u16, 1, ef, sub, tier, make_ch, &mut rng, is_night);
        let is_back = e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0;
        place_unit_column(&mut state, e, if is_back { width - 5 } else { width - 7 }, 2 + (i * (height - 4)) / n_enemy.max(1));
    }

    state.init_actor_count = state.n_actors;
    crate::policy::refresh_public_focus_blackboard(&mut state);
    state
}
