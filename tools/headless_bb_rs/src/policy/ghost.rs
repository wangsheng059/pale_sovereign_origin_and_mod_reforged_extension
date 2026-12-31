//! Pale ghost skills, targeting and movement.

use super::actions::{
    BANSHEE_WAIL_KIND, CandidateAction, GHOST_TOUCH_KIND, HORRIFIC_WAIL_KIND, NETHER_STEP_KIND,
};
use crate::combat::{
    AttackProfile, apply_direct_hp_damage, check_morale, execute_attack, low_morale,
};
use crate::state::*;

fn ghost_attack_profile(actor: &FlatActor, kind: u8) -> AttackProfile {
    let mut prof = AttackProfile::primary_of(actor);
    prof.min_r = 1;
    prof.max_r = 1;
    prof.is_ranged = false;
    prof.ap_cost = 4;
    prof.fat_cost = match kind {
        NETHER_STEP_KIND => { prof.nether_step = true; 18 }
        _ => {
            prof.ghost_touch = true;
            prof.dir_mult = 1.0;
            prof.arm_mult = 0.0;
            10
        }
    };
    prof
}

pub(super) fn nether_landing(b: &FlatBattleState, from: i16, target: i16) -> Option<i16> {
    let distance = b.map.tile_dist(from, target);
    if distance == 1 { return Some(from); }
    if distance != 2 {
        return None;
    }
    let origin = target as usize;
    b.map.neighbors[origin].iter().copied()
        .filter(|&t| t >= 0 && b.occ_actor[t as usize] < 0 && b.map.static_blocked[t as usize] == 0
            && (b.map.levels[t as usize] - b.map.levels[origin]).abs() <= 3)
        .min_by_key(|&t| b.map.tile_dist(from, t))
}

pub(super) fn ghost_can_act(a: &FlatActor, flag: u64, ap: i16, fatigue: i16) -> bool {
    a.alive() && !a.is_stunned() && a.skills & flag != 0 && a.ap >= ap
        && a.can_afford_skill_fat(a.active_skill_fat_cost(fatigue))
}

pub(super) fn is_morale_target(a: &FlatActor) -> bool {
    a.alive() && !a.is_undead() && a.morale > MORALE_FLEEING
}

pub(super) fn ghost_wail_targets(b: &FlatBattleState, caster: usize, range: i32) -> impl Iterator<Item = usize> + '_ {
    let a = &b.actors[caster];
    (0..b.n_actors).filter(move |&idx| {
        let enemy = &b.actors[idx];
        is_morale_target(enemy) && enemy.side != a.side && b.map.tile_dist(a.tile, enemy.tile) <= range
    })
}

pub fn spread_ghost_grief(b: &mut FlatBattleState, uid: usize) {
    if b.actors[uid].pale.traits & GHOST_GRIEF_ECHO == 0 {
        return;
    }
    let caster = b.actors[uid];
    for t in &mut b.actors[..b.n_actors] {
        if t.alive() && t.side != caster.side && low_morale(t) && t.crus_zeal_turns == 0 && b.map.tile_dist(caster.tile, t.tile) <= 3 {
            t.pale.malaise = true;
        }
    }
}

pub fn execute_ghost_skill(b: &mut FlatBattleState, uid: usize, kind: u8, target: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = b.actors[uid];
    if kind == BANSHEE_WAIL_KIND {
        if a.pale.banshee_used || !ghost_can_act(&a, SK_PALE_BANSHEE_WAIL, 6, 22) {
            return false;
        }
        b.actors[uid].pale.banshee_used = true;
        b.actors[uid].ap -= 6;
        b.actors[uid].pay_action_fatigue(a.active_skill_fat_cost(22));
        b.actors[uid].used_skill = 1;
        let extra = if a.perks & PERK_FEARSOME != 0 { ((b.actor_effective_bravery(uid) - 15.0) * 0.15).floor().max(0.0) as i32 } else { 0 }
            + if a.pale.traits & GHOST_WAILING != 0 { 3 } else { 0 };
        for ti in 0..b.n_actors {
            let e = b.actors[ti];
            if !is_morale_target(&e) || e.side == a.side || e.crus_zeal_turns > 0 { continue; }
            let distance = b.map.tile_dist(a.tile, e.tile);
            if distance <= 4 {
                check_morale(b, ti, -((25 - 5 * distance).max(5) + extra));
                if b.actors[ti].morale < e.morale {
                    b.actors[ti].pale.malaise = true;
                    if a.pale.traits & GHOST_GRIEF_ECHO != 0 {
                        apply_direct_hp_damage(b, uid, ti, 12);
                    }
                }
            }
        }
        spread_ghost_grief(b, uid);
        return true;
    }
    if target >= b.n_actors || !b.actors[target].alive_on_map() || !a.alive_on_map() || b.actors[target].side == a.side {
        return false;
    }
    let t = b.actors[target];
    let distance = b.map.tile_dist(a.tile, t.tile);
    let elevation = (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs();
    match kind {
        NETHER_STEP_KIND => {
            if !ghost_can_act(&a, SK_PALE_NETHER_STEP, 4, 18) || a.is_rooted()
                || a.pale.nether_round == b.round as i16 || elevation > 1 {
                return false;
            }
            let Some(landing) = nether_landing(b, a.tile, t.tile) else { return false; };
            if landing != a.tile {
                b.occ_actor[a.tile as usize] = -1;
                b.occ_actor[landing as usize] = uid as i16;
                b.actors[uid].tile = landing;
                b.refresh_dynamic_auras();
            }
            b.actors[uid].pale.nether_round = b.round as i16;
            let prof = ghost_attack_profile(&a, kind);
            execute_attack(b, uid, target, &prof);
            if !b.actors[target].alive() {
                b.actors[uid].pale.ward = b.actors[uid].pale.ward.max(1);
            }
            true
        }
        HORRIFIC_WAIL_KIND => {
            if !ghost_can_act(&a, SK_PALE_HORRIFIC_WAIL, 5, 18) || !(1..=3).contains(&distance) || elevation > 4 {
                return false;
            }
            b.actors[uid].ap -= 5;
            b.actors[uid].pay_action_fatigue(a.active_skill_fat_cost(18));
            b.actors[uid].used_skill = 1;
            let brav = b.actor_effective_bravery(uid);
            let extra = if a.perks & PERK_FEARSOME != 0 {
                ((brav - 15.0) * 0.20).floor().max(0.0) as i32
            } else { ((brav - 100.0) * 0.15).floor().max(0.0) as i32 }
                + if a.pale.traits & GHOST_WAILING != 0 { 3 } else { 0 };
            for _ in 0..2 {
                if !b.actors[target].alive() || b.actors[target].crus_zeal_turns > 0 { break; }
                let previous = b.actors[target].morale;
                check_morale(b, target, -extra);
                if b.actors[target].morale < previous {
                    b.actors[target].pale.shaken_stacks = b.actors[target].pale.shaken_stacks.saturating_add(1);
                    if a.pale.traits & GHOST_GRIEF_ECHO != 0 {
                        apply_direct_hp_damage(b, uid, target, 12);
                    }
                }
            }
            spread_ghost_grief(b, uid);
            true
        }
        GHOST_TOUCH_KIND => {
            if !ghost_can_act(&a, SK_PALE_GHOST_TOUCH, 4, 10) || distance != 1 || elevation > 1 {
                return false;
            }
            execute_attack(b, uid, target, &ghost_attack_profile(&a, kind));
            true
        }
        _ => false,
    }
}

pub(super) fn ghost_policy_action(b: &FlatBattleState, uid: usize, foes: &[usize]) -> Option<CandidateAction> {
    let a = &b.actors[uid];
    if !a.pale.banshee_used && ghost_can_act(a, SK_PALE_BANSHEE_WAIL, 6, 22)
        && ghost_wail_targets(b, uid, 4).take(3).count() >= 3 {
        return Some(CandidateAction { kind: BANSHEE_WAIL_KIND, slot_idx: -1, dest_tile: a.tile, target_uid: -1, prio_q: 135 });
    }
    let mut best: Option<CandidateAction> = None;
    for &target in foes {
        let t = &b.actors[target];
        let distance = b.map.tile_dist(a.tile, t.tile);
        let height = (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs();
        let candidate = if ghost_can_act(a, SK_PALE_NETHER_STEP, 4, 18) && !a.is_rooted()
            && a.pale.nether_round != b.round as i16 && height <= 1 && nether_landing(b, a.tile, t.tile).is_some()
            && (distance == 2 || a.pale.ward == 0 || t.hp <= 25) {
            Some((NETHER_STEP_KIND, 105 + if t.hp <= 25 { 25 } else { 0 } + if t.is_ranged() { 10 } else { 0 }))
        } else if ghost_can_act(a, SK_PALE_HORRIFIC_WAIL, 5, 18) && is_morale_target(t)
            && (1..=3).contains(&distance) && height <= 4 && (t.mdef >= 15 || t.ap_max > 8 || t.is_2h()) {
            Some((HORRIFIC_WAIL_KIND, 90 + t.mdef.clamp(0, 30)))
        } else if ghost_can_act(a, SK_PALE_GHOST_TOUCH, 4, 10) && distance == 1 && height <= 1 {
            Some((GHOST_TOUCH_KIND, 80 + if t.hp <= 25 { 20 } else { 0 }))
        } else { None };
        if let Some((kind, prio_q)) = candidate {
            if best.is_none_or(|prior| prio_q > prior.prio_q) {
                best = Some(CandidateAction { slot_idx: -1, kind, dest_tile: a.tile, target_uid: target as i16, prio_q });
            }
        }
    }
    best
}
