//! Procedural Random Map, Elevation, Obstacle, Night & Cross-Roster Battle Generator.
//! Eliminates snapshot overfitting during Phase D RTX 4090 training while keeping 0 overlap
//! with frozen Three-Track, Track D, and Blind76 benchmarks.

use crate::state::*;
use std::sync::Arc;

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

    // Hill centers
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

    let terrain_theme = rng.randint(0, 3); // 0=plains, 1=desert_hills, 2=forest_bushes, 3=swamp_ridge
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

            // Keep spawn columns (x <= 6 and x >= width - 7) clear of static blockers
            let in_mid = x >= 7 && x <= width.saturating_sub(8) && y >= 2 && y <= height.saturating_sub(3);
            let r = rng.next_f32();
            if in_mid {
                match terrain_theme {
                    1 => {
                        if r < 0.14 { fmap.bad_terrain[idx] = 1; }
                        else if r < 0.18 { fmap.static_blocked[idx] = 1; fmap.blocks_los[idx] = 1; }
                    }
                    2 => {
                        if r < 0.08 { fmap.static_blocked[idx] = 1; fmap.blocks_los[idx] = 1; }
                        else if r < 0.18 { fmap.hides_entity[idx] = 1; fmap.bad_terrain[idx] = 1; }
                    }
                    3 => {
                        if r < 0.24 { fmap.bad_terrain[idx] = 1; }
                        else if r < 0.28 { fmap.static_blocked[idx] = 1; }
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

    // Exact Battle Brothers even-q hex neighbor topology (6 directions, verified against snapshot maps!)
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
    a.head_chance = 25;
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

fn make_player_unit(uid: u16, role: u8, tier: u8, rng: &mut FastRng, is_night: bool) -> FlatActor {
    let mut a = FlatActor::default();
    a.uid = uid;
    a.side = 0;
    a.orig_side = 0;
    a.flags = FL_ALIVE;
    a.ap = 9;
    a.ap_max = 9;
    a.vision = 7;
    a.morale = MORALE_STEADY;
    a.fat_rec = 15;

    let t = tier as i16; // 0=Early, 1=Mid, 2=Late
    match role {
        0 => {
            // Shield Tank / Shield-Sergeant
            a.hp_max = 70 + t * 20 + rng.randint(-5, 8) as i16;
            a.fat_max = 80 + t * 12;
            a.msk = 58 + t * 12;
            a.mdef = 12 + t * 12;
            a.rdef = 8 + t * 5;
            a.brav = 52 + t * 12;
            a.init = 92;
            a.body_arm_max = 110 + t * 95;
            a.head_arm_max = 95 + t * 90;
            a.dmg_min = 32 + t * 9;
            a.dmg_max = 46 + t * 11;
            a.arm_mult = 1.05;
            a.dir_mult = 0.25;
            a.pri_ap = 4;
            a.pri_fat = 10;
            a.pri_min_r = 1;
            a.pri_max_r = 1;
            a.pri_hit_b = 10;
            a.flags |= FL_HAS_SHIELD | FL_BAG_NET;
            a.sh_cond = 36 + t * 14;
            a.sh_mdef = 18 + t * 3;
            a.sh_rdef = 18 + t * 3;
            a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL | SK_RECOVER | SK_INDOMITABLE | SK_KNOCK_BACK
                | if rng.randint(0, 1) == 0 { SK_ROTATION } else { SK_COVER_ALLY }
                | if rng.randint(0, 2) == 0 { SK_SPEARWALL } else { 0 };
            a.perks = PERK_SHIELD_MASTERY | PERK_RECOVER | PERK_UNDERDOG | if t >= 1 { PERK_BATTLE_FORGED | PERK_SHIELD_SERGEANT | PERK_INDOMITABLE | PERK_QUICK_HANDS } else { 0 };
        }
        1 => {
            // 2H Heavy Frontliner (Greatsword / 2H Mace / 2H Hammer)
            a.hp_max = 78 + t * 18 + rng.randint(-4, 8) as i16;
            a.fat_max = 75 + t * 12;
            a.msk = 66 + t * 14;
            a.mdef = 10 + t * 13;
            a.rdef = 6 + t * 4;
            a.brav = 50 + t * 10;
            a.init = 96;
            a.body_arm_max = 135 + t * 95;
            a.head_arm_max = 115 + t * 90;
            a.dmg_min = 58 + t * 16;
            a.dmg_max = 78 + t * 18;
            a.arm_mult = 1.25;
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
                | if t >= 1 { PERK_BATTLE_FORGED | PERK_BERSERK | PERK_KILLING_FRENZY | PERK_REACH_ADV | PERK_UNDERDOG | PERK_STEEL_BROW } else { PERK_DODGE }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_SECOND_WIND } else { 0 }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_DECISIVE } else { 0 };
        }
        2 => {
            // Nimble Cleaver / Duelist + Whip Disarm + Net
            a.hp_max = 82 + t * 16;
            a.fat_max = 95 + t * 10;
            a.msk = 65 + t * 14;
            a.mdef = 12 + t * 12;
            a.rdef = 10 + t * 6;
            a.brav = 50 + t * 10;
            a.init = 116 + t * 6;
            a.body_arm_max = 95 + t * 20;
            a.head_arm_max = 90 + t * 18;
            a.dmg_min = 42 + t * 11;
            a.dmg_max = 60 + t * 13;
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
            // Backline Polearm / Banner / Crossbow-Polearm Hybrid
            a.hp_max = 68 + t * 12;
            a.fat_max = 88 + t * 8;
            a.msk = 64 + t * 13;
            a.rsk = 55 + t * 12;
            a.mdef = 6 + t * 7;
            a.rdef = 8 + t * 6;
            a.brav = 58 + t * 14;
            a.init = 104;
            a.body_arm_max = 95 + t * 35;
            a.head_arm_max = 85 + t * 30;
            a.dmg_min = 48 + t * 12;
            a.dmg_max = 68 + t * 14;
            a.arm_mult = 1.15;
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
                | if t >= 1 { PERK_BERSERK | PERK_KILLING_FRENZY } else { 0 }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_SECOND_WIND } else { 0 }
                | if t >= 1 && rng.randint(0, 3) == 0 { PERK_DECISIVE } else { 0 };
        }
        4 => {
            // Ranged Crossbow / Thrower / Bow Specialist
            let is_xbow = rng.randint(0, 1) == 0;
            a.hp_max = 62 + t * 10;
            a.fat_max = 88 + t * 8;
            a.msk = 48 + t * 6;
            a.rsk = 64 + t * 14;
            a.mdef = 4 + t * 5;
            a.rdef = 12 + t * 8;
            a.brav = 46 + t * 8;
            a.init = 108;
            a.body_arm_max = 85 + t * 25;
            a.head_arm_max = 75 + t * 25;
            a.ammo = 14;
            if is_xbow {
                a.dmg_min = 46 + t * 13;
                a.dmg_max = 66 + t * 14;
                a.arm_mult = 0.80;
                a.dir_mult = 0.50;
                a.pri_ap = 3;
                a.pri_fat = 6;
                a.pri_min_r = 1;
                a.pri_max_r = 6;
                a.pri_hit_b = 15;
                a.pri_dist_pen = -3;
                a.ideal_range = 5;
                a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED;
                a.skills = SK_PRIMARY_RANGED | SK_RELOAD | SK_TAKE_AIM | SK_RECOVER;
                a.perks = PERK_MAST_XBOW | PERK_NIMBLE | PERK_BULLSEYE | PERK_STEADY_BRACE | PERK_QUICK_HANDS | if t >= 1 { PERK_BERSERK | PERK_KILLING_FRENZY } else { 0 };
            } else {
                a.dmg_min = 38 + t * 10;
                a.dmg_max = 56 + t * 12;
                a.arm_mult = 0.70;
                a.dir_mult = 0.40;
                a.pri_ap = 4;
                a.pri_fat = 10;
                a.pri_min_r = 2;
                a.pri_max_r = 7;
                a.pri_hit_b = 0;
                a.pri_dist_pen = -4;
                a.ideal_range = 6;
                a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_BOW;
                a.skills = SK_PRIMARY_RANGED | SK_AIMED_SHOT | SK_ARROW_KNEE | SK_RECOVER
                    | if rng.randint(0, 1) == 0 { SK_FOOTWORK } else { 0 };
                a.perks = PERK_MAST_BOW | PERK_NIMBLE | PERK_BULLSEYE | PERK_TARGET_PRACTICE | PERK_QUICK_HANDS | if t >= 1 { PERK_BERSERK | PERK_KILLING_FRENZY } else { 0 };
            }
        }
        _ => {
            // Pale Undead Permanent Frontline Guardian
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

fn make_enemy_unit(uid: u16, family: u8, sub: u8, tier: u8, rng: &mut FastRng, is_night: bool) -> FlatActor {
    let mut a = FlatActor::default();
    a.uid = uid;
    a.side = 1;
    a.orig_side = 1;
    a.flags = FL_ALIVE;
    a.ap = 9;
    a.ap_max = 9;
    a.vision = 7;
    a.morale = MORALE_STEADY;
    a.fat_rec = 15;
    let t = tier as i16;

    match family {
        0 => {
            // Nomad Camp (Outlaw / Archer / Executioner-Champ)
            match sub {
                0 => {
                    a.hp_max = 72 + t * 16; a.fat_max = 100; a.msk = 58 + t * 10; a.mdef = 10 + t * 8; a.rdef = 12 + t * 6;
                    a.body_arm_max = 100 + t * 45; a.head_arm_max = 90 + t * 40; a.init = 112;
                    a.dmg_min = 34 + t * 8; a.dmg_max = 50 + t * 10; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_HAS_SHIELD; a.sh_cond = 32; a.sh_mdef = 15; a.sh_rdef = 15;
                    a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL; a.perks = PERK_DODGE | PERK_NIMBLE;
                }
                1 => {
                    a.hp_max = 60 + t * 10; a.fat_max = 95; a.rsk = 60 + t * 12; a.mdef = 6 + t * 4; a.rdef = 14 + t * 6;
                    a.body_arm_max = 75 + t * 25; a.head_arm_max = 65 + t * 20; a.init = 115; a.ammo = 12;
                    a.dmg_min = 34 + t * 9; a.dmg_max = 52 + t * 11; a.arm_mult = 0.65; a.dir_mult = 0.35;
                    a.pri_ap = 4; a.pri_fat = 10; a.pri_min_r = 2; a.pri_max_r = 7; a.pri_dist_pen = -4; a.ideal_range = 6;
                    a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_BOW; a.skills = SK_PRIMARY_RANGED | SK_AIMED_SHOT; a.perks = PERK_DODGE | PERK_BULLSEYE;
                }
                _ => {
                    a.hp_max = 135 + t * 35; a.fat_max = 120; a.msk = 76 + t * 11; a.mdef = 22 + t * 9; a.rdef = 18 + t * 6;
                    a.body_arm_max = 190 + t * 60; a.head_arm_max = 175 + t * 55; a.init = 122;
                    a.dmg_min = 58 + t * 14; a.dmg_max = 82 + t * 16; a.arm_mult = 1.20; a.dir_mult = 0.42; a.pri_ap = 6; a.pri_fat = 14;
                    a.flags |= FL_IS_2H | FL_HVT_ELITE; a.effects |= if t >= 2 { EFF_CHAMPION } else { 0 };
                    a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP; a.perks = PERK_NIMBLE | PERK_DODGE | PERK_OVERWHELM | PERK_UNDERDOG;
                }
            }
        }
        1 => {
            // Undead Necro Camp (Zombie / Fallen Hero / Necromancer)
            match sub {
                0 => {
                    a.hp_max = 95 + t * 25; a.fat_max = 100; a.msk = 54 + t * 8; a.mdef = 2 + t * 4; a.morale = MORALE_IGNORE; a.init = 45;
                    a.body_arm_max = 85 + t * 45; a.head_arm_max = 75 + t * 40;
                    a.dmg_min = 34 + t * 9; a.dmg_max = 50 + t * 10; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_UNDEAD | FL_IS_ZOMBIE | FL_IMM_BLEED; a.skills = SK_PRIMARY_MELEE;
                }
                1 => {
                    a.hp_max = 165 + t * 35; a.fat_max = 120; a.msk = 70 + t * 10; a.mdef = 8 + t * 6; a.morale = MORALE_IGNORE; a.init = 50;
                    a.body_arm_max = 220 + t * 60; a.head_arm_max = 200 + t * 55;
                    a.dmg_min = 62 + t * 14; a.dmg_max = 86 + t * 16; a.arm_mult = 1.35; a.dir_mult = 0.42; a.pri_ap = 6; a.pri_fat = 15;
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
            // Noble / Brigand / Mercenary Mixed Army
            match sub {
                0 => {
                    a.hp_max = 75 + t * 18; a.fat_max = 100; a.msk = 60 + t * 11; a.mdef = 12 + t * 9; a.rdef = 10 + t * 5; a.init = 96;
                    a.body_arm_max = 130 + t * 65; a.head_arm_max = 115 + t * 55;
                    a.dmg_min = 38 + t * 10; a.dmg_max = 54 + t * 12; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_HAS_SHIELD; a.sh_cond = 40; a.sh_mdef = 18; a.sh_rdef = 18;
                    a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL; a.perks = PERK_BATTLE_FORGED | PERK_SHIELD_MASTERY;
                }
                1 => {
                    a.hp_max = 65 + t * 12; a.fat_max = 95; a.rsk = 62 + t * 12; a.mdef = 6 + t * 5; a.rdef = 12 + t * 5; a.init = 102; a.ammo = 12;
                    a.body_arm_max = 95 + t * 30; a.head_arm_max = 85 + t * 25;
                    a.dmg_min = 44 + t * 12; a.dmg_max = 64 + t * 14; a.arm_mult = 0.80; a.dir_mult = 0.50;
                    a.pri_ap = 3; a.pri_fat = 6; a.pri_min_r = 1; a.pri_max_r = 6; a.pri_hit_b = 15; a.pri_dist_pen = -3; a.ideal_range = 5;
                    a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED; a.skills = SK_PRIMARY_RANGED | SK_RELOAD;
                }
                _ => {
                    a.hp_max = 125 + t * 35; a.fat_max = 115; a.msk = 76 + t * 12; a.mdef = 20 + t * 10; a.rdef = 14 + t * 6; a.init = 95;
                    a.body_arm_max = 220 + t * 75; a.head_arm_max = 200 + t * 70;
                    a.dmg_min = 60 + t * 15; a.dmg_max = 84 + t * 16; a.arm_mult = 1.30; a.dir_mult = 0.42; a.pri_ap = 6; a.pri_fat = 14;
                    a.flags |= FL_IS_2H | FL_HVT_ELITE; a.perks = PERK_BATTLE_FORGED | PERK_BERSERK | PERK_UNDERDOG;
                    a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_STUN;
                }
            }
        }
        3 => {
            // Orc / Barbarian Heavy Chargers
            let is_heavy = sub >= 1;
            a.hp_max = if is_heavy { 165 + t * 45 } else { 115 + t * 25 };
            a.fat_max = 125; a.msk = 64 + t * 11 + if is_heavy { 8 } else { 0 };
            a.mdef = 8 + t * 7 + if is_heavy { 6 } else { 0 }; a.init = 92;
            a.body_arm_max = if is_heavy { 210 + t * 70 } else { 110 + t * 40 };
            a.head_arm_max = if is_heavy { 185 + t * 65 } else { 95 + t * 35 };
            a.dmg_min = if is_heavy { 62 + t * 14 } else { 46 + t * 11 };
            a.dmg_max = if is_heavy { 88 + t * 16 } else { 66 + t * 13 };
            a.arm_mult = 1.35; a.dir_mult = 0.42; a.pri_ap = if is_heavy { 6 } else { 4 }; a.pri_fat = 14;
            a.flags |= if is_heavy { FL_IS_2H | FL_HVT_ELITE } else { 0 };
            a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP;
            a.perks = PERK_BERSERK | PERK_PATHFINDER | if is_heavy { PERK_BATTLE_FORGED | PERK_STEEL_BROW } else { PERK_NIMBLE };
        }
        4 => {
            // Audited Beasts (Unhold / Frenzied Direwolf-Hyena / Webknecht Spider)
            match sub {
                0 => {
                    // Frenzied Direwolf / Hyena (12 AP, 3-bite + Overwhelm + Bleed)
                    a.hp_max = 125 + t * 38; a.fat_max = 135; a.ap = 12; a.ap_max = 12; a.msk = 70 + t * 11; a.mdef = 15 + t * 7; a.init = 148;
                    a.dmg_min = 38 + t * 10; a.dmg_max = 56 + t * 12; a.arm_mult = 0.85; a.dir_mult = 0.35; a.pri_ap = 4; a.pri_fat = 8;
                    a.flags |= FL_BEAST; a.skills = SK_PRIMARY_MELEE | SK_HYENA_BITE; a.perks = PERK_OVERWHELM | PERK_PATHFINDER;
                }
                1 => {
                    // Webknecht Spider (Web + Poison Bite)
                    a.hp_max = 90 + t * 28; a.fat_max = 125; a.ap = 10; a.ap_max = 10; a.msk = 68 + t * 11; a.mdef = 18 + t * 7; a.init = 136;
                    a.dmg_min = 34 + t * 10; a.dmg_max = 50 + t * 11; a.arm_mult = 0.80; a.dir_mult = 0.35; a.pri_ap = 4; a.pri_fat = 8;
                    a.flags |= FL_BEAST; a.skills = SK_PRIMARY_MELEE | SK_WEB | SK_SPIDER_BITE; a.perks = PERK_PATHFINDER | PERK_BACKSTABBER;
                }
                _ => {
                    // Armored Unhold (15% regen + bleed-halving + AoE sweep)
                    a.hp_max = 420 + t * 85; a.fat_max = 165; a.msk = 76 + t * 10; a.mdef = 14 + t * 6; a.init = 88;
                    a.body_arm_max = 200 + t * 65; a.head_arm_max = 180 + t * 60;
                    a.dmg_min = 72 + t * 15; a.dmg_max = 104 + t * 18; a.arm_mult = 1.35; a.dir_mult = 0.48; a.pri_ap = 6; a.pri_fat = 14;
                    a.flags |= FL_BEAST | FL_HVT_ELITE | FL_IS_ARMORED_UNHOLD | FL_IMM_KB | FL_IMM_DISARM;
                    a.effects |= EFF_UNHOLD_RACIAL; a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP; a.perks = PERK_STEEL_BROW | PERK_PATHFINDER;
                }
            }
        }
        _ => {
            // Ancient Undead Legion (Skeleton Shieldwall + Pike / Honor Guard)
            let is_hg = sub >= 2;
            let is_pike = sub == 1;
            a.hp_max = if is_hg { 105 + t * 22 } else { 68 + t * 14 }; a.fat_max = 100; a.morale = MORALE_IGNORE;
            a.msk = 62 + t * 10 + if is_hg { 10 } else { 0 }; a.mdef = 12 + t * 6 + if is_hg { 6 } else { 0 }; a.init = 60;
            a.body_arm_max = if is_hg { 210 + t * 50 } else { 130 + t * 40 };
            a.head_arm_max = if is_hg { 190 + t * 45 } else { 115 + t * 35 };
            a.dmg_min = if is_hg { 52 + t * 12 } else { 38 + t * 9 };
            a.dmg_max = if is_hg { 72 + t * 14 } else { 54 + t * 11 };
            a.arm_mult = 1.20; a.dir_mult = 0.35;
            a.pri_ap = if is_pike { 5 } else if is_hg { 6 } else { 4 };
            a.pri_min_r = 1; a.pri_max_r = if is_pike { 2 } else { 1 }; a.ideal_range = a.pri_max_r;
            a.flags |= FL_UNDEAD | FL_SKELETON | FL_IMM_BLEED | if is_pike || is_hg { FL_IS_2H } else { FL_HAS_SHIELD };
            if !is_pike && !is_hg { a.sh_cond = 38; a.sh_mdef = 18; a.sh_rdef = 18; }
            a.skills = SK_PRIMARY_MELEE | if !is_pike && !is_hg { SK_SHIELDWALL } else { 0 };
            a.perks = PERK_BATTLE_FORGED | PERK_SHIELD_MASTERY;
        }
    }
    let _ = rng;
    finalize_proc_actor(&mut a, is_night);
    a
}

/// Generate a balanced, non-trivial procedural battle state (`0` overlap with frozen snapshots!).
pub fn generate_procedural_battle(seed: u64, tier: u8, p_style: u8, e_family: u8) -> FlatBattleState {
    let mut rng = FastRng::new(seed ^ 0xA5A5_1337_CAFE_BABE);
    let width = 26usize;
    let height = 18usize;
    let fmap = generate_procedural_map(&mut rng, width, height, 0.20);
    let is_night = fmap.is_night;
    let n_tiles = fmap.n_tiles;

    let mut state = FlatBattleState {
        map: Arc::new(fmap),
        actors: [FlatActor::default(); MAX_ACTORS],
        n_actors: 0,
        init_actor_count: 0,
        occ_actor: [-1; MAX_TILES],
        corpse_tile: [0; MAX_TILES],
        corpse_max_hp: [0; MAX_TILES],
        corpse_armor: [0; MAX_TILES],
        turn_queue: [0; MAX_TQ],
        tq_head: 0,
        tq_tail: 0,
        round: 0,
        oath: if p_style % 6 == 4 { if rng.randint(0, 1) == 0 { 1 } else { 2 } } else { 0 },
        skel_free: if p_style % 6 == 4 { 2 } else { 0 },
        zombie_free: if p_style % 6 == 4 { 2 } else { 0 },
        lich_deployed: 0,
        rng: FastRng::new(seed),
        p_dmg: 0,
        e_dmg: 0,
        p_kills: 0,
        e_kills: 0,
    };

    let is_mirror_proc = (p_style % 6) == 5;
    let effective_pstyle = if is_mirror_proc { e_family % 5 } else { p_style % 6 };

    // Player composition (9..12 brothers)
    let p_roles: [u8; 12] = match effective_pstyle {
        0 => [0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 3], // Balanced living
        1 => [0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 4, 4], // Anatomist / late meta
        2 => [0, 0, 0, 0, 1, 2, 3, 4, 4, 4, 4, 3], // Ranged-heavy skirmish
        3 => [0, 0, 1, 1, 1, 1, 1, 2, 2, 3, 3, 4], // Heavy frontline bruisers
        _ => [5, 5, 5, 0, 0, 1, 2, 2, 3, 4, 4, 5], // Pale Sovereign Champion/Scourge
    };
    let n_player: usize = if tier == 0 { 9 } else if tier == 1 { 11 } else { 12 };
    for i in 0..n_player {
        let uid = state.n_actors;
        let role = p_roles[i];
        let mut a = make_player_unit(uid as u16, role, tier, &mut rng, is_night);
        if effective_pstyle == 4 && i == n_player - 1 {
            // Full Pale Sovereign Mentor with authentic spell suite!
            a.flags = FL_ALIVE | FL_CHIEF | FL_UNDEAD;
            a.morale = MORALE_IGNORE;
            a.hp_max = 105 + (tier as i16) * 15;
            a.hp = a.hp_max;
            a.fat_max = 110;
            a.fat = 0;
            a.will = 70 + (tier as i16) * 12;
            a.brav = 95;
            a.body_arm_max = 140 + (tier as i16) * 40;
            a.body_arm = a.body_arm_max;
            a.head_arm_max = 130 + (tier as i16) * 35;
            a.head_arm = a.head_arm_max;
            a.skills = SK_PRIMARY_MELEE | SK_UNLEASH_LICH | SK_PALE_WEAKEN | SK_RAISE_UNDEAD
                | SK_CURSE_AGES | SK_INFUSE | SK_POSSESS | SK_FLESH_REFORGE
                | SK_SUMMON_SKEL | SK_SUMMON_ZOMBIE | SK_RECOVER
                | if state.oath >= 2 { SK_CORPSE_EXP } else { 0 };
            a.perks = PERK_NIMBLE | PERK_RECOVER | PERK_NECRO_GRANDMASTER;
            a.nimble_hp = 0.55;
            a.nimble_arm = 0.78;
        }
        let is_back = role == 3 || role == 4 || (a.flags & FL_CHIEF) != 0;
        let px = if is_back { 4 } else { 6 };
        let py = (3 + (i * 11) / n_player.max(1)).clamp(2, height - 3);
        let mut t_idx = (px * height + py) as i16;
        if state.occ_actor[t_idx as usize] >= 0 {
            for dy in 0..height {
                let cand = ((px - if dy >= 6 { 1 } else { 0 }) * height + ((py + dy) % (height - 2) + 1)) as i16;
                if (cand as usize) < n_tiles && state.occ_actor[cand as usize] < 0 && state.map.static_blocked[cand as usize] == 0 {
                    t_idx = cand;
                    break;
                }
            }
        }
        a.tile = t_idx;
        state.actors[uid] = a;
        state.occ_actor[t_idx as usize] = uid as i16;
        state.n_actors += 1;
    }

    if is_mirror_proc {
        // Exact symmetric mirror roster on Side 1 for pure mirror self-play training!
        for i in 0..n_player {
            let uid = state.n_actors;
            if uid >= MAX_ACTORS { break; }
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
        state.init_actor_count = state.n_actors;
        return state;
    }

    // Enemy composition (scaled to produce realistic ~30%-65% competitive battles across all 6 families)
    let n_enemy: usize = match (e_family % 6, tier) {
        (0, 0) => 9,
        (0, 1) => 11,
        (0, _) => 13,
        (4, 0) => 12,
        (4, 1) => 15,
        (4, _) => 17,
        (1, 0) => 12,
        (1, 1) => 15,
        (1, _) => 18,
        (3, 0) => 9,
        (3, 1) => 11,
        (3, _) => 13,
        (_, 0) => 10,
        (_, 1) => 13,
        (_, _) => 16,
    }.min(MAX_ACTORS - state.n_actors);

    for i in 0..n_enemy {
        let uid = state.n_actors;
        let sub = if i == n_enemy - 1 && (e_family % 6 == 1) {
            2 // Necromancer in back
        } else if i < 2 && (e_family % 6 == 4) {
            2 // 2 Unholds
        } else if i % 4 == 3 {
            2 // Elite/Champion
        } else if i % 3 == 2 {
            1 // Ranged / Pike / Spider / Heavy
        } else {
            0 // Frontline core
        };
        let mut e = make_enemy_unit(uid as u16, e_family % 6, sub, tier, &mut rng, is_night);
        let is_back = e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0;
        let ex = if is_back { width - 5 } else { width - 7 };
        let ey = (2 + (i * (height - 4)) / n_enemy.max(1)).clamp(2, height - 3);
        let mut t_idx = (ex * height + ey) as i16;
        if state.occ_actor[t_idx as usize] >= 0 {
            for off in 0..(height * 2) {
                let cx = ex.saturating_add(if off >= height { 1 } else { 0 }).min(width - 2);
                let cy = ((ey + off) % (height - 2)) + 1;
                let cand = (cx * height + cy) as i16;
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

    state.init_actor_count = state.n_actors;
    state
}
