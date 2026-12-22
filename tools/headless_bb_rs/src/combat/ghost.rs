//! Pale Sovereign ghost damage, protection and reform.

use super::profile::AttackProfile;
use super::morale::{low_morale, roll_morale_check};
use crate::state::*;

pub(super) fn ghost_soul_fear_count(b: &FlatBattleState, uid: usize) -> u8 {
    let a = &b.actors[uid];
    if a.pale.traits & GHOST_SOUL_FEAR == 0 {
        return 0;
    }
    b.actors[..b.n_actors].iter()
        .filter(|t| t.alive() && t.side != a.side && low_morale(t) && b.map.tile_dist(a.tile, t.tile) <= 3)
        .take(4).count() as u8
}

pub(super) fn pale_attack_mult(b: &FlatBattleState, uid: usize, target: usize, ranged: bool) -> f32 {
    let a = &b.actors[uid];
    let mut mult = 1.0 + 0.08 * f32::from(ghost_soul_fear_count(b, uid));
    if !ranged && a.pale.phase_turns > 0 { mult *= 1.15; }
    if a.pale.followers & FOLLOWER_BANSHEE != 0 && low_morale(&b.actors[target]) { mult *= 1.10; }
    if a.pale.numb_turns > 0 { mult *= 0.75; }
    if (a.effects2 & EFF2_CRUS_BANE_UNDEAD) != 0 && b.actors[target].is_undead() { mult *= 1.25; }
    mult
}

pub(super) fn pale_direct_bonus(a: &FlatActor, target: &FlatActor, profile: &AttackProfile) -> f32 {
    let mut bonus = if profile.nether_step { 0.35 } else { 0.0 };
    if a.pale.traits & GHOST_SOUL_REND != 0 && low_morale(target) { bonus += 0.15; }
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
        actor.pale.ward = (actor.pale.ward + 1).min(3);
    }
}

pub(super) fn block_ghost_hit(b: &mut FlatBattleState, uid: usize, target: usize, profile: &AttackProfile, damaging: bool) -> bool {
    if !damaging {
        return false;
    }
    let a = &mut b.actors[target];
    if a.pale.ward > 0 {
        if !profile.later_hit {
            a.pale.ward -= 1;
            return true;
        }
        return false;
    }
    if profile.is_ranged || a.skills & SK_PALE_BANSHEE_WAIL == 0
        || a.pale.banshee_veil_round == b.round as i16 || !low_morale(&b.actors[uid]) {
        return false;
    }
    let difficulty = if b.actors[target].pale.traits & GHOST_WAILING != 0 { -5 } else { 0 };
    b.actors[target].pale.banshee_veil_round = b.round as i16;
    !roll_morale_check(b, uid, difficulty)
}
