//! Throwing a net (`ai_attack_throw_net`).

use super::payable;
use crate::combat::can_net_target;
use crate::policy::{execute_candidate_rs, CandidateAction, REGIME_NO_FALLBACK, THROW_NET_KIND};
use crate::state::*;

/// How often the net flies when he could close in instead, by the scores of recorded enemies. No blow comes near them.
const NET_OVER_STEP: f32 = 0.6;
/// `ThrowNetMinHitpoints`.
const MIN_HITPOINTS: i16 = 15;

pub(super) fn throw(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(target) = target(b, uid) else { return false };
    let a = &b.actors[uid];
    let contact = b.actors[..b.n_actors].iter().any(|o| o.side != a.side && o.alive_on_map() && b.map.tile_dist(a.tile, o.tile) == 1);
    if !contact && !a.is_ranged() && b.rng.next_f32() >= NET_OVER_STEP {
        return false;
    }
    let net = CandidateAction::new(THROW_NET_KIND, b.actors[uid].tile, target as i16, 0);
    execute_candidate_rs(b, uid, &net, REGIME_NO_FALLBACK) == 1
}

/// The best fighter in range who still walks freely.
fn target(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    if a.is_airborne() {
        return None;
    }
    payable(a, SSID_THROW_NET)?;
    let (min, max) = a.slot_range(SSID_THROW_NET, 1, 2);
    let caught = |o: &FlatActor| {
        let max_lvl = if o.is_airborne() { 2 } else { 1 };
        o.side != a.side && can_net_target(o) && !o.non_combatant()
            && o.hp > MIN_HITPOINTS && (min..=max).contains(&b.map.tile_dist(a.tile, o.tile))
            && (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= max_lvl
    };
    (0..b.n_actors).filter(|&i| caught(&b.actors[i])).max_by_key(|&i| b.actors[i].msk)
}
