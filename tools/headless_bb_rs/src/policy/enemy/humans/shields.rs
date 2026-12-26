//! Splitting a shield (`ai_attack_split_shield`) or tearing it aside (`ai_attack_knock_out` with the hook of an axe).

use super::blows::{attack_scores, stun, LEAST};
use super::{payable, wins_draw, CUTOFF};
use crate::policy::{execute_candidate_rs, execute_hook_shield_rs, CandidateAction, REGIME_NO_FALLBACK};
use crate::state::*;

const SPLIT_SHIELD_KIND: u8 = 33;

/// Whoever can split a shield thinks of it, but never much: 211 of 212 recorded chances scored the least a behavior can.
pub(super) fn split(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(target) = target(b, uid) else { return false };
    let (all, best) = attack_scores(b, uid).unwrap_or((1.0, 1.0));
    let stun = stun(b, uid).map_or(0.0, |(score, ..)| score) + super::steps::pending(b, uid);
    if LEAST < best.max(stun) * CUTOFF || b.rng.next_f32() * (LEAST + all + stun) >= LEAST {
        return false;
    }
    let split = CandidateAction::new(SPLIT_SHIELD_KIND, b.actors[uid].tile, target as i16, 0);
    execute_candidate_rs(b, uid, &split, REGIME_NO_FALLBACK) == 1
}

/// Whether the game thinks of the hook turns on how much fight the man has left: 50 of 58 recorded chances against somebody
/// fresh, 9 of 48 against somebody spent.
const SPENT: f32 = 0.8;
/// The median of 59 recorded scores, which run from 10 to 161.
const HOOK: f32 = 38.0;

pub(super) fn hook(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if payable(a, SSID_HOOK_SHIELD).is_none() || a.disarm_turns > 0 {
        return false;
    }
    let (min, max) = a.slot_range(SSID_HOOK_SHIELD, 1, 1);
    let worth_it = |o: &FlatActor| {
        o.side != a.side && o.alive_on_map() && a.same_layer(o) && o.has_shield() && o.effects & EFF_HOOKED_SHIELD == 0
            && o.morale != MORALE_FLEEING && f32::from(o.fat) <= SPENT * f32::from(o.fat_max)
            && (min..=max).contains(&b.map.tile_dist(a.tile, o.tile))
            && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= 1)
    };
    let Some(target) = (0..b.n_actors).filter(|&i| worth_it(&b.actors[i])).max_by_key(|&i| b.actors[i].mdef) else { return false };
    let other = attack_scores(b, uid).map_or(1.0, |(all, _)| all) + stun(b, uid).map_or(0.0, |(score, ..)| score) + super::steps::pending(b, uid);
    wins_draw(b, HOOK, other) && execute_hook_shield_rs(b, uid, target)
}

/// The shield in reach nearest to breaking.
fn target(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    payable(a, SSID_SPLIT_SHIELD).filter(|_| a.disarm_turns == 0)?;
    let (min, max) = a.slot_range(SSID_SPLIT_SHIELD, 1, 1);
    let near = |o: &FlatActor| {
        o.side != a.side && o.alive_on_map() && a.same_layer(o) && o.has_shield() && o.sh_cond > 0
            && (min..=max).contains(&b.map.tile_dist(a.tile, o.tile))
            && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= 1)
    };
    (0..b.n_actors).filter(|&i| near(&b.actors[i])).min_by_key(|&i| b.actors[i].sh_cond)
}
