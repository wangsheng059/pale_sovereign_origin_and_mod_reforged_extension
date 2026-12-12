//! Enemy family templates and role-specific attributes.

use super::finalize_proc_actor;
use crate::state::*;

/// Baseline raw Reforged/mod HP at tier=0 with explicit difficulty tier scaling kept separate.
#[inline]
fn scale_enemy_hp(base_hp: i16, tier: i16, per_tier: i16) -> i16 {
    (base_hp + tier * per_tier).max(1)
}

pub(super) fn make_enemy_unit(uid: u16, side: u8, family: u8, sub: u8, tier: u8, make_champ: bool, rng: &mut FastRng, is_night: bool) -> FlatActor {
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
                    a.hp_max = scale_enemy_hp(75, t, 14); a.fat_max = 100; a.msk = 56 + t * 10; a.mdef = 10 + t * 7; a.rdef = 12 + t * 5;
                    a.body_arm_max = 95 + t * 42; a.head_arm_max = 85 + t * 38; a.init = 112;
                    a.dmg_min = 32 + t * 8; a.dmg_max = 48 + t * 10; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_HAS_SHIELD | FL_BAG_NET; a.sh_cond = 32; a.sh_mdef = 15; a.sh_rdef = 15;
                    a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL | SK_POCKET_SAND; a.pocket_sand_uses = 2; a.perks = PERK_DODGE | PERK_NIMBLE;
                }
                1 => {
                    a.hp_max = scale_enemy_hp(60, t, 10); a.fat_max = 95; a.rsk = 58 + t * 11; a.mdef = 6 + t * 4; a.rdef = 14 + t * 5;
                    a.body_arm_max = 70 + t * 25; a.head_arm_max = 60 + t * 20; a.init = 115; a.ammo = 12;
                    a.dmg_min = 32 + t * 9; a.dmg_max = 50 + t * 11; a.arm_mult = 0.65; a.dir_mult = 0.35;
                    a.pri_ap = 4; a.pri_fat = 10; a.pri_min_r = 2; a.pri_max_r = 7; a.pri_dist_pen = -4; a.ideal_range = 6;
                    a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_BOW; a.skills = SK_PRIMARY_RANGED | SK_AIMED_SHOT; a.perks = PERK_DODGE | PERK_BULLSEYE;
                    if make_champ { a.perks2 |= PERK2_FRESH_AND_FURIOUS; }
                }
                _ => {
                    a.hp_max = scale_enemy_hp(115, t, 24); a.fat_max = 115; a.msk = 70 + t * 9; a.mdef = 16 + t * 6; a.rdef = 14 + t * 5;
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
                    a.hp_max = scale_enemy_hp(100, t, 22); a.fat_max = 100; a.ap = 6; a.ap_max = 6; a.msk = 52 + t * 8; a.mdef = 2 + t * 4; a.morale = MORALE_IGNORE; a.init = 45;
                    a.body_arm_max = 80 + t * 42; a.head_arm_max = 70 + t * 38;
                    a.dmg_min = 32 + t * 9; a.dmg_max = 48 + t * 10; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_UNDEAD | FL_IS_ZOMBIE | FL_IMM_BLEED; a.skills = SK_PRIMARY_MELEE;
                    a.perks2 |= PERK2_WEAR_THEM_DOWN;
                }
                1 => {
                    a.hp_max = scale_enemy_hp(180, t, 32); a.fat_max = 120; a.ap = 7; a.ap_max = 7; a.msk = 68 + t * 10; a.mdef = 8 + t * 6; a.morale = MORALE_IGNORE; a.init = 50;
                    a.body_arm_max = 210 + t * 55; a.head_arm_max = 190 + t * 50;
                    a.dmg_min = 58 + t * 13; a.dmg_max = 82 + t * 15; a.arm_mult = 1.32; a.dir_mult = 0.40; a.pri_ap = 6; a.pri_fat = 15;
                    a.flags |= FL_UNDEAD | FL_IS_ZOMBIE | FL_IS_2H | FL_HVT_ELITE | FL_IMM_BLEED; a.perks = PERK_BATTLE_FORGED | PERK_STEEL_BROW;
                    a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP;
                }
                _ => {
                    a.hp_max = scale_enemy_hp(91, t, 15); a.fat_max = 110; a.msk = 42; a.mdef = 14 + t * 4; a.rdef = 18 + t * 5; a.init = 90;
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
                    a.hp_max = scale_enemy_hp(75, t, 16); a.fat_max = 100; a.msk = 58 + t * 10; a.mdef = 11 + t * 8; a.rdef = 10 + t * 5; a.init = 96;
                    a.body_arm_max = 120 + t * 60; a.head_arm_max = 105 + t * 55;
                    a.dmg_min = 36 + t * 9; a.dmg_max = 52 + t * 11; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_HAS_SHIELD; a.sh_cond = 38; a.sh_mdef = 18; a.sh_rdef = 18;
                    a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL | SK_ROTATION; a.perks = PERK_BATTLE_FORGED | PERK_SHIELD_MASTERY;
                }
                1 => {
                    if rng.randint(0, 1) == 0 {
                        // Arbalester
                        a.hp_max = scale_enemy_hp(60, t, 12); a.fat_max = 95; a.rsk = 60 + t * 11; a.mdef = 6 + t * 4; a.rdef = 12 + t * 5; a.init = 102; a.ammo = 12;
                        a.body_arm_max = 90 + t * 28; a.head_arm_max = 80 + t * 24;
                        a.dmg_min = 42 + t * 11; a.dmg_max = 62 + t * 13; a.arm_mult = 0.80; a.dir_mult = 0.50;
                        a.pri_ap = 3; a.pri_fat = 6; a.pri_min_r = 1; a.pri_max_r = 6; a.pri_hit_b = 15; a.pri_dist_pen = -3; a.ideal_range = 5;
                        a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED; a.skills = SK_PRIMARY_RANGED | SK_RELOAD;
                    } else {
                        // Billman
                        a.hp_max = scale_enemy_hp(70, t, 14); a.fat_max = 100; a.msk = 62 + t * 11; a.mdef = 8 + t * 6; a.rdef = 8 + t * 4; a.init = 98;
                        a.body_arm_max = 110 + t * 35; a.head_arm_max = 95 + t * 30;
                        a.dmg_min = 48 + t * 12; a.dmg_max = 70 + t * 14; a.arm_mult = 1.35; a.dir_mult = 0.30;
                        a.pri_ap = 5; a.pri_fat = 14; a.pri_min_r = 1; a.pri_max_r = 2; a.ideal_range = 2; a.reach = 7;
                        a.flags |= FL_IS_2H | FL_HAS_POLEARM_WEP; a.skills = SK_PRIMARY_MELEE | SK_HOOK; a.perks = PERK_MAST_POLEARM;
                    }
                }
                _ => {
                    a.hp_max = scale_enemy_hp(135, t, 30); a.fat_max = 115; a.msk = 74 + t * 11; a.mdef = 18 + t * 9; a.rdef = 14 + t * 5; a.init = 95;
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
            a.hp_max = if is_heavy { scale_enemy_hp(155, t, 40) } else { scale_enemy_hp(110, t, 22) };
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
            a.hp_max = if is_arm { scale_enemy_hp(500, t, 65) } else { scale_enemy_hp(500, t, 56) };
            a.fat_max = 400; a.fat_rec = 30; a.msk = 63 + t * 7 + if is_arm { 4 } else { 0 };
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
            a.perks2 |= PERK2_RATTLE | PERK2_RATTLE_ANY_WEP | PERK2_DISMANTLE;
            a.effects2 |= EFF2_DISMANTLE_ANY_WEP;
        }
        5 => {
            // Gen 80 Beasts Sub-type B: Webknecht Spider + Frenzied Direwolf Swarm
            if sub == 0 {
                // Frenzied Direwolf (12 AP, 20 FatRec, 3-bite + Overwhelm)
                a.hp_max = scale_enemy_hp(150, t, 32); a.fat_max = 160; a.ap = 12; a.ap_max = 12; a.fat_rec = 20; a.msk = 65 + t * 8; a.mdef = 11 + t * 4; a.init = 148;
                a.body_arm_max = 28 + t * 18; a.head_arm_max = 28 + t * 18;
                a.dmg_min = 32 + t * 9; a.dmg_max = 48 + t * 10; a.arm_mult = 0.82; a.dir_mult = 0.29; a.pri_ap = 4; a.pri_fat = 8;
                a.flags |= FL_BEAST | FL_IMM_DISARM; a.skills = SK_PRIMARY_MELEE; a.perks = PERK_OVERWHELM | PERK_PATHFINDER | if t >= 1 { PERK_NIMBLE } else { 0 };
            } else {
                // Webknecht Spider (11 AP, 20 FatRec, Web Root + Poison Bite)
                a.hp_max = scale_enemy_hp(60, t, 20); a.fat_max = 150; a.ap = 11; a.ap_max = 11; a.fat_rec = 20; a.msk = 63 + t * 8; a.mdef = 15 + t * 4; a.rdef = 16; a.init = 140;
                a.body_arm_max = 22 + t * 10; a.head_arm_max = 22 + t * 10;
                a.dmg_min = 28 + t * 8; a.dmg_max = 42 + t * 9; a.arm_mult = 0.78; a.dir_mult = 0.30; a.pri_ap = 4; a.pri_fat = 8;
                a.flags |= FL_BEAST | FL_IMM_DISARM; a.skills = SK_PRIMARY_MELEE | SK_WEB | SK_SPIDER_BITE | SK_FOOTWORK;
                a.perks = PERK_PATHFINDER | PERK_BACKSTABBER;
                a.perks2 |= PERK2_STRENGTH_IN_NUMBERS; a.sin_root_adj = 0;
            }
        }
        6 => {
            // Gen 80 Beasts Sub-type C: Unhold (`SK_FLING_BACK`) + Frenzied Hyena Mix
            if sub >= 2 {
                let is_arm = t >= 1;
                a.hp_max = if is_arm { scale_enemy_hp(500, (t - 1).max(0), 62) } else { scale_enemy_hp(500, t, 55) };
                a.fat_max = 400; a.fat_rec = 30; a.msk = 63 + t * 7; a.mdef = 9 + t * 3; a.brav = 120; a.init = 80;
                a.body_arm_max = if is_arm { 195 + t * 65 } else { 0 };
                a.head_arm_max = if is_arm { 175 + t * 60 } else { 0 };
                a.dmg_min = 44 + t * 11; a.dmg_max = 66 + t * 12; a.arm_mult = 1.15; a.dir_mult = 0.41; a.pri_ap = 4; a.pri_fat = 16;
                a.flags |= FL_BEAST | FL_HVT_ELITE | FL_IMM_KB | FL_IMM_STUN | FL_IMM_DISARM | if is_arm { FL_IS_ARMORED_UNHOLD } else { 0 };
                a.effects |= EFF_UNHOLD_RACIAL; a.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_FLING_BACK; a.perks = PERK_STEEL_BROW | PERK_PATHFINDER;
                a.perks2 |= PERK2_RATTLE | PERK2_RATTLE_ANY_WEP | PERK2_DISMANTLE;
                a.effects2 |= EFF2_DISMANTLE_ANY_WEP;
            } else {
                // Frenzied Hyena (14 AP, 20 FatRec, high-Init bleed + Overwhelm)
                a.hp_max = scale_enemy_hp(140, t, 26); a.fat_max = 160; a.ap = 14; a.ap_max = 14; a.fat_rec = 20; a.msk = 64 + t * 8; a.mdef = 12 + t * 4; a.rdef = 10; a.init = 156;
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
                    // Goblin Skirmisher (Spear + Shield + Throw Net + Footwork, 20 FatRec)
                    a.hp_max = scale_enemy_hp(40, t, 11); a.fat_max = 98; a.fat_rec = 20; a.msk = 60 + t * 9; a.mdef = 15 + t * 6; a.rdef = 18 + t * 6; a.init = 130;
                    a.body_arm_max = 70 + t * 24; a.head_arm_max = 60 + t * 22;
                    a.dmg_min = 30 + t * 7; a.dmg_max = 45 + t * 9; a.arm_mult = 0.86; a.dir_mult = 0.32; a.pri_ap = 4; a.pri_fat = 10;
                    a.flags |= FL_IS_GOBLIN | FL_HAS_SHIELD | FL_BAG_NET; a.sh_cond = 24; a.sh_mdef = 15; a.sh_rdef = 20;
                    a.skills = SK_PRIMARY_MELEE | SK_THROW_NET | SK_FOOTWORK | SK_SHIELDWALL;
                    a.perks = PERK_DODGE | PERK_QUICK_HANDS | PERK_PATHFINDER;
                    a.perks2 |= PERK2_STRENGTH_IN_NUMBERS; a.sin_root_adj = 0;
                }
                1 => {
                    // Goblin Ambusher (Poison Bow + Footwork + Bullseye)
                    a.hp_max = scale_enemy_hp(40, t, 9); a.fat_max = 95; a.rsk = 64 + t * 11; a.mdef = 13 + t * 5; a.rdef = 20 + t * 6; a.init = 136; a.ammo = 15;
                    a.body_arm_max = 50 + t * 18; a.head_arm_max = 44 + t * 16;
                    a.dmg_min = 30 + t * 8; a.dmg_max = 47 + t * 10; a.arm_mult = 0.60; a.dir_mult = 0.40;
                    a.pri_ap = 4; a.pri_fat = 10; a.pri_min_r = 2; a.pri_max_r = 7; a.pri_dist_pen = -4; a.ideal_range = 6;
                    a.flags |= FL_IS_GOBLIN | FL_IS_2H | FL_IS_RANGED | FL_IS_BOW;
                    a.skills = SK_PRIMARY_RANGED | SK_AIMED_SHOT | SK_FOOTWORK;
                    a.perks = PERK_DODGE | PERK_BULLSEYE | PERK_PATHFINDER;
                    a.perks2 |= PERK2_GOBLIN_POISONER | PERK2_STRENGTH_IN_NUMBERS; a.sin_root_adj = 0;
                }
                _ => {
                    if rng.randint(0, 1) == 0 {
                        // Goblin Shaman (`FL_HVT_CASTER` + `SK_WEB` root control!)
                        a.hp_max = scale_enemy_hp(70, t, 12); a.fat_max = 110; a.msk = 45; a.mdef = 14 + t * 5; a.rdef = 20 + t * 6; a.init = 118;
                        a.body_arm_max = 45; a.head_arm_max = 45; a.ideal_range = 7;
                        a.dmg_min = 20; a.dmg_max = 30; a.pri_ap = 4; a.pri_fat = 8;
                        a.flags |= FL_IS_GOBLIN | FL_HVT_CASTER;
                        a.skills = SK_PRIMARY_MELEE | SK_WEB | SK_FOOTWORK;
                        a.perks = PERK_NIMBLE | PERK_DODGE | PERK_PATHFINDER;
                        a.perks2 |= PERK2_STRENGTH_IN_NUMBERS; a.sin_root_adj = 0;
                    } else {
                        // Goblin Overseer (`FL_HVT_ELITE` Heavy Xbow knockback sniper!)
                        a.hp_max = scale_enemy_hp(70, t, 18); a.fat_max = 115; a.rsk = 72 + t * 10; a.mdef = 16 + t * 6; a.rdef = 20 + t * 6; a.init = 122; a.ammo = 14;
                        a.body_arm_max = 110 + t * 35; a.head_arm_max = 95 + t * 30;
                        a.dmg_min = 50 + t * 12; a.dmg_max = 72 + t * 14; a.arm_mult = 0.85; a.dir_mult = 0.55;
                        a.pri_ap = 3; a.pri_fat = 6; a.pri_min_r = 1; a.pri_max_r = 6; a.pri_hit_b = 15; a.pri_dist_pen = -3; a.ideal_range = 5;
                        a.flags |= FL_IS_GOBLIN | FL_HVT_ELITE | FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED;
                        a.skills = SK_PRIMARY_RANGED | SK_RELOAD | SK_FOOTWORK;
                        a.perks = PERK_NIMBLE | PERK_BULLSEYE | PERK_OVERWHELM;
                        a.perks2 |= PERK2_STRENGTH_IN_NUMBERS; a.sin_root_adj = 0;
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
                    a.hp_max = scale_enemy_hp(55, t, 14); a.fat_max = 100; a.msk = 58 + t * 10; a.mdef = 10 + t * 7; a.rdef = 10 + t * 5; a.init = 108;
                    a.body_arm_max = 105 + t * 40; a.head_arm_max = 95 + t * 35;
                    if is_pole {
                        a.dmg_min = 44 + t * 11; a.dmg_max = 64 + t * 13; a.arm_mult = 1.25; a.dir_mult = 0.30;
                        a.pri_ap = 5; a.pri_fat = 14; a.pri_min_r = 1; a.pri_max_r = 2; a.wep_max_r = 2; a.ideal_range = 2; a.reach = 7;
                        a.flags |= FL_IS_2H | FL_HAS_POLEARM_WEP; a.skills = SK_PRIMARY_MELEE; a.perks = PERK_NIMBLE | PERK_DODGE;
                        a.perks2 |= PERK2_LEVERAGE;
                    } else {
                        a.dmg_min = 34 + t * 9; a.dmg_max = 50 + t * 11; a.pri_ap = 4; a.pri_fat = 10;
                        a.flags |= FL_HAS_SHIELD; a.sh_cond = 32; a.sh_mdef = 15; a.sh_rdef = 15;
                        a.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL; a.perks = PERK_NIMBLE | PERK_DODGE;
                    }
                }
                1 => {
                    // Southern High-Ranged Gunner / Stalker
                    a.hp_max = scale_enemy_hp(60, t, 12); a.fat_max = 100; a.rsk = 66 + t * 11; a.mdef = 8 + t * 5; a.rdef = 14 + t * 6; a.init = 114; a.ammo = 14;
                    a.body_arm_max = 80 + t * 25; a.head_arm_max = 70 + t * 22;
                    a.dmg_min = 42 + t * 11; a.dmg_max = 64 + t * 13; a.arm_mult = 0.90; a.dir_mult = 0.42;
                    a.pri_ap = 3; a.pri_fat = 8; a.pri_min_r = 1; a.pri_max_r = 5; a.pri_hit_b = 12; a.pri_dist_pen = -3; a.ideal_range = 4;
                    a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED;
                    a.skills = SK_PRIMARY_RANGED | SK_RELOAD; a.perks = PERK_OVERWHELM | PERK_FEARSOME | PERK_NIMBLE;
                }
                _ => {
                    if rng.randint(0, 1) == 0 {
                        // Southern Assassin (`SK_POCKET_SAND + SK_THROW_NET + Overwhelm + Dodge + Nimble`)
                        a.hp_max = scale_enemy_hp(80, t, 24); a.fat_max = 115; a.msk = 74 + t * 11; a.mdef = 24 + t * 8; a.rdef = 22 + t * 6; a.init = 142;
                        a.body_arm_max = 110 + t * 25; a.head_arm_max = 100 + t * 22;
                        a.dmg_min = 44 + t * 11; a.dmg_max = 66 + t * 13; a.arm_mult = 0.95; a.dir_mult = 0.42; a.pri_ap = 4; a.pri_fat = 10;
                        a.flags |= FL_HVT_ELITE | FL_BAG_NET;
                        a.skills = SK_PRIMARY_MELEE | SK_POCKET_SAND | SK_THROW_NET | SK_FOOTWORK;
                        a.pocket_sand_uses = 2;
                        a.perks = PERK_NIMBLE | PERK_DODGE | PERK_RELENTLESS | PERK_OVERWHELM | PERK_DUELIST;
                    } else {
                        // Southern Officer (`FL_HVT_ELITE`, Champion-eligible!)
                        a.hp_max = scale_enemy_hp(110, t, 30); a.fat_max = 120; a.msk = 76 + t * 10; a.mdef = 22 + t * 8; a.rdef = 16 + t * 5; a.init = 112;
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
            a.hp_max = if is_hg { scale_enemy_hp(75, t, 22) } else { scale_enemy_hp(55, t, 14) }; a.fat_max = 100; a.morale = MORALE_IGNORE;
            a.msk = 60 + t * 10 + if is_hg { 10 } else { 0 }; a.mdef = 12 + t * 6 + if is_hg { 6 } else { 0 }; a.init = 60;
            a.body_arm_max = if is_hg { 205 + t * 50 } else { 125 + t * 38 };
            a.head_arm_max = if is_hg { 185 + t * 45 } else { 110 + t * 34 };
            a.dmg_min = if is_hg { 50 + t * 12 } else { 36 + t * 9 };
            a.dmg_max = if is_hg { 70 + t * 14 } else { 52 + t * 11 };
            a.arm_mult = 1.20; a.dir_mult = 0.35;
            a.pri_ap = if is_pike { 5 } else if is_hg { 6 } else { 4 };
            a.pri_min_r = 1; a.pri_max_r = if is_pike { 2 } else { 1 }; a.wep_max_r = a.pri_max_r as u8; a.ideal_range = a.pri_max_r;
            a.flags |= FL_UNDEAD | FL_SKELETON | FL_IMM_BLEED | if is_pike || is_hg { FL_IS_2H } else { FL_HAS_SHIELD };
            if !is_pike && !is_hg { a.sh_cond = 38; a.sh_mdef = 18; a.sh_rdef = 18; }
            a.skills = SK_PRIMARY_MELEE | if !is_pike && !is_hg { SK_SHIELDWALL } else { 0 };
            a.perks = PERK_BATTLE_FORGED | PERK_SHIELD_MASTERY;
            if is_pike { a.perks2 |= PERK2_LEVERAGE; }
        }
        10 => {
            // Gen 81 NEW: Heavy Armored Orc Assault Camp (Orc Warlord + Heavy Orc Warriors + Berserkers + Young!)
            match sub {
                0 => {
                    // Orc Young Charger (9 AP, 25 FatRec, authentic `actives.charge` leap + stun!)
                    a.hp_max = scale_enemy_hp(125, t, 18); a.fat_max = 135; a.fat_rec = 25; a.msk = 56 + t * 8; a.mdef = 4 + t * 4; a.init = 96;
                    a.body_arm_max = 75 + t * 35; a.head_arm_max = 65 + t * 30;
                    a.dmg_min = 38 + t * 9; a.dmg_max = 56 + t * 11; a.arm_mult = 1.15; a.dir_mult = 0.35;
                    a.pri_ap = 4; a.pri_fat = 12; a.flags |= FL_HAS_SHIELD; a.flags2 |= FL2_HAS_CHARGE; a.sh_cond = 30; a.sh_mdef = 14; a.sh_rdef = 14;
                    a.skills = SK_PRIMARY_MELEE | SK_STUN; a.perks = PERK_PATHFINDER;
                }
                1 => {
                    // Heavy Armored Orc Warrior (8 AP, 30 FatRec, High armor + Split Shield + Line Breaker!)
                    a.hp_max = scale_enemy_hp(200, t, 30); a.fat_max = 150; a.ap = 8; a.ap_max = 8; a.fat_rec = 30; a.msk = 66 + t * 8; a.mdef = 8 + t * 5; a.init = 76;
                    a.body_arm_max = 220 + t * 65; a.head_arm_max = 195 + t * 60;
                    a.dmg_min = 52 + t * 12; a.dmg_max = 74 + t * 14; a.arm_mult = 1.35; a.dir_mult = 0.36;
                    a.pri_ap = 4; a.pri_fat = 14; a.flags |= FL_HAS_SHIELD | FL_HVT_ELITE; a.flags2 |= FL2_HAS_LINE_BREAKER; a.sh_cond = 48; a.sh_mdef = 16; a.sh_rdef = 16;
                    a.skills = SK_PRIMARY_MELEE | SK_SPLIT_SHIELD | SK_SHIELDWALL;
                    a.perks = PERK_BATTLE_FORGED | PERK_STEEL_BROW | PERK_PATHFINDER;
                }
                _ => {
                    // Orc Berserker (9 AP / 35 FatRec) / Orc Warlord (8 AP / 30 FatRec)
                    let is_wl = t >= 1 && rng.randint(0, 2) == 0;
                    a.hp_max = if is_wl { scale_enemy_hp(300, (t - 1).max(0), 40) } else { scale_enemy_hp(250, t, 35) };
                    a.ap = if is_wl { 8 } else { 9 };
                    a.ap_max = a.ap;
                    a.fat_rec = if is_wl { 30 } else { 35 };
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
                    a.hp_max = scale_enemy_hp(90, t, 26); a.fat_max = 150; a.ap = 10; a.ap_max = 10; a.msk = 62 + t * 9; a.mdef = 10 + t * 4; a.init = 138;
                    a.body_arm_max = 18 + t * 14; a.head_arm_max = 18 + t * 14;
                    a.dmg_min = 34 + t * 9; a.dmg_max = 52 + t * 11; a.arm_mult = 0.78; a.dir_mult = 0.36; a.pri_ap = 4; a.pri_fat = 8;
                    a.flags |= FL_BEAST | FL_IMM_DISARM; a.skills = SK_PRIMARY_MELEE;
                    a.perks = PERK_OVERWHELM | PERK_PATHFINDER | PERK_FAST_ADAPTION;
                }
                1 => {
                    // Bandit Marksman / Nomad Stalker Sniper
                    a.hp_max = scale_enemy_hp(60, t, 12); a.fat_max = 100; a.rsk = 64 + t * 12; a.mdef = 8 + t * 5; a.rdef = 14 + t * 5; a.init = 116; a.ammo = 14;
                    a.body_arm_max = 82 + t * 28; a.head_arm_max = 72 + t * 24;
                    a.dmg_min = 38 + t * 10; a.dmg_max = 58 + t * 12; a.arm_mult = 0.80; a.dir_mult = 0.44;
                    a.pri_ap = 3; a.pri_fat = 7; a.pri_min_r = 1; a.pri_max_r = 6; a.pri_hit_b = 12; a.pri_dist_pen = -3; a.ideal_range = 5;
                    a.flags |= FL_IS_2H | FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED; a.skills = SK_PRIMARY_RANGED | SK_RELOAD;
                    a.perks = PERK_BULLSEYE | PERK_NIMBLE | PERK_DODGE;
                }
                _ => {
                    // Multi-Champion Boss (Barbarian King / Hedge Knight / Bandit Leader)
                    a.hp_max = scale_enemy_hp(148, t, 34); a.fat_max = 135; a.msk = 76 + t * 10; a.mdef = 20 + t * 8; a.rdef = 14 + t * 5; a.brav = 85; a.init = 106;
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
