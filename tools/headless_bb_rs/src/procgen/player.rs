//! Player archetypes and tier-specific loadouts.

use super::finalize_proc_actor;
use crate::state::*;

pub(super) fn make_player_unit(uid: u16, side: u8, role: u8, tier: u8, rng: &mut FastRng, is_night: bool) -> FlatActor {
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
