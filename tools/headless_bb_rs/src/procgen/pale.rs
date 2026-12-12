//! Pale Sovereign mentors and ghosts.

use super::finalize_proc_actor;
use crate::state::*;

pub(super) fn make_pale_mentor(uid: u16, side: u8, tier: u8, oath: u8, is_night: bool) -> FlatActor {
    let mut a = FlatActor::default();
    a.uid = uid;
    a.side = side;
    a.orig_side = side;
    // Living human `pale_necromancer_background`: consumes fatigue, has morale, +3 FatRec (`18`).
    a.flags = FL_ALIVE | FL_CHIEF;
    a.ap = 9;
    a.ap_max = 9;
    a.vision = 7;
    a.morale = MORALE_STEADY;
    a.fat_rec = 18;
    let t = tier as i16;
    a.hp_max = 72 + t * 10;
    a.fat_max = 88 + t * 6;
    a.will = 70 + t * 12;
    a.brav = 65 + t * 8;
    a.msk = 55 + t * 6;
    a.mdef = 14 + t * 5;
    a.rdef = 14 + t * 4;
    a.init = 100;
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
    a.pet_profile = PetSpawnProfile::from_kind(PetTemplateKind::UndeadLichGuard);
    a.perks = PERK_NIMBLE | PERK_RECOVER | PERK_NECRO_GRANDMASTER;
    finalize_proc_actor(&mut a, is_night);
    a.nimble_hp = 0.55;
    a.nimble_arm = 0.78;
    a
}

// V2.0 base ghost plus the six promotion branches from `pale_sovereign/tier_data.nut`.
pub(super) fn make_pale_ghost(uid: u16, branch: usize) -> FlatActor {
    let (hp, msk, mdef, init, brav, talent, active) = match branch {
        1 => (55, 53, 8, 105, 90, GHOST_GRIEF_ECHO, 0),
        2 => (50, 61, 13, 120, 90, GHOST_COLD_PIERCE, 0),
        3 => (70, 51, 18, 115, 90, GHOST_MIST_WARD, 0),
        4 => (75, 65, 13, 120, 100, 0, SK_PALE_BANSHEE_WAIL),
        5 => (70, 73, 18, 135, 100, 0, SK_PALE_NETHER_STEP),
        6 => (95, 68, 23, 130, 100, GHOST_VOID_DUALITY, 0),
        _ => (40, 51, 7, 90, 80, 0, 0),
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
