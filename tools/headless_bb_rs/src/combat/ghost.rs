//! Pale Sovereign ghost damage, protection and reform.

use super::profile::AttackProfile;
use super::morale::{low_morale, passing_streak, roll_morale_check};
use super::soul::soul_attack_mult;
use super::talents;
use crate::state::*;

pub(super) fn pale_attack_mult(b: &FlatBattleState, uid: usize, target: usize, prof: &AttackProfile) -> f32 {
    let a = &b.actors[uid];
    let ranged = prof.is_ranged;
    let victim = &b.actors[target];
    let mut mult = 1.0 + 0.08 * f32::from(b.soul_fear_count(uid));
    if a.soul.has(SOUL_EAGLE) && (victim.is_airborne() ||
        (a.tile >= 0 && victim.tile >= 0 && b.map.levels[a.tile as usize] > b.map.levels[victim.tile as usize])) {
        mult *= 1.10;
    }
    if !ranged && a.pale.phase_turns > 0 { mult *= 1.15; }
    if a.pale.followers & FOLLOWER_BANSHEE_DREAD != 0 && low_morale(&b.actors[target]) { mult *= 1.10; }
    if a.pale.numb_turns > 0 { mult *= 0.75; }
    if a.effects & EFF_WEB != 0 { mult *= 0.50; }
    if (a.effects2 & EFF2_CRUS_BANE_UNDEAD) != 0 && b.actors[target].is_crusader_undead_target() { mult *= 1.25; }
    mult * soul_attack_mult(a, &b.actors[target], prof) * talents::attack_mult(b, a, &b.actors[target], prof)
}

pub(super) fn pale_direct_bonus(b: &FlatBattleState, a: &FlatActor, target: &FlatActor, profile: &AttackProfile) -> f32 {
    let mut bonus = talents::direct_bonus(b, a, target, profile) + if profile.nether_step { 0.35 } else { 0.0 };
    if a.pale.traits & GHOST_SOUL_REND != 0 && low_morale(target) { bonus += 0.15; }
    if a.soul.has(SOUL_ARCH_SHAMAN) && super::soul::has_negative_effect(target) { bonus += 0.10; }
    if !profile.is_ranged {
        if a.pale.traits & GHOST_COLD_PIERCE != 0 { bonus += 0.20; }
        if a.pale.followers & FOLLOWER_BANSHEE != 0 { bonus += 0.05; }
    }
    bonus
}

pub(super) fn try_ghost_reform(actor: &mut FlatActor) {
    if actor.hp <= 0 && actor.pale.traits & GHOST_REFORM != 0 && !actor.pale.reform_spent {
        actor.pale.reform_spent = true;
        actor.hp = (i32::from(actor.hp_max) * 30 / 100).max(1) as i16;
        actor.bleed_stacks = 0;
        actor.poison_turns = 0;
        actor.undead_poison_turns = 0;
        actor.corpse_poison_turns = 0;
        actor.spider_poison_turns = 0;
        actor.spider_poison_stacks = 0;
        actor.spider_poison_unticked = 0;
        actor.effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        actor.effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
        actor.pale.ward = (actor.pale.ward + 1).min(9);
    }
}

/// `Const.Morale.RallyBaseDifficulty`.
const RALLY_DIFFICULTY: i32 = 0;

/// `effects.rf_whimpering_veil`: checks a melee attacker has to pass, lest his blow does nothing. One for each step of
/// morale below Confident, one for his malaise.
fn veil_checks(b: &FlatBattleState, attacker: usize, target: usize, profile: &AttackProfile) -> i32 {
    let a = &b.actors[attacker];
    if profile.is_ranged || a.morale == MORALE_IGNORE || !b.actors[target].talents.has(Talent::WhimperingVeil) {
        return 0;
    }
    i32::from(MORALE_CONFIDENT - a.morale) + i32::from(a.pale.malaise)
}

/// Share of the damage that gets through the veil on average.
pub(super) fn veil_share(b: &FlatBattleState, attacker: usize, target: usize, profile: &AttackProfile) -> f32 {
    match veil_checks(b, attacker, target, profile) {
        0 => 1.0,
        tries => passing_streak(b, attacker, RALLY_DIFFICULTY, tries),
    }
}

pub(super) fn block_ghost_hit(b: &mut FlatBattleState, uid: usize, target: usize, profile: &AttackProfile, damaging: bool) -> bool {
    if !damaging {
        return false;
    }
    let a = &mut b.actors[target];
    if a.pale.ward > 0 && profile.is_physical_for_ghost_ward() {
        if !profile.later_hit {
            a.pale.ward -= 1;
            return true;
        }
        return false;
    }
    for _ in 0..veil_checks(b, uid, target, profile) {
        if !roll_morale_check(b, uid, RALLY_DIFFICULTY) {
            return true;
        }
    }
    let a = &b.actors[target];
    if profile.is_ranged || a.skills & SK_PALE_BANSHEE_WAIL == 0
        || a.pale.banshee_veil_round == b.round as i16 || !low_morale(&b.actors[uid]) {
        return false;
    }
    let difficulty = if b.actors[target].pale.traits & GHOST_WAILING != 0 { -5 } else { 0 };
    b.actors[target].pale.banshee_veil_round = b.round as i16;
    !roll_morale_check(b, uid, difficulty)
}
