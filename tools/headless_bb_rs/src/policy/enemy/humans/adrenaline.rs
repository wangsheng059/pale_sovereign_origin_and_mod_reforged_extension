//! `ai_adrenaline`: with too few points left for a blow, a slow man makes sure that he acts early in the next round.

use super::{pay, payable};
use crate::policy::enemy::moves::can_wait;
use crate::state::*;

/// `_entity.getActionPoints() >= 4`: he can still strike.
const ENOUGH_POINTS: i16 = 4;
/// Fatigue that has to be left at the start of the next turn.
const BREATH: i16 = 30;
/// How often recorded men of whom all this is true took it.
const SHARE: f32 = 0.6;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !(1..ENOUGH_POINTS).contains(&a.ap) || a.ap >= a.ap_max || a.effects & EFF_ADRENALINE != 0 {
        return None;
    }
    let price = payable(a, SSID_ADRENALINE)?;
    let speed = a.effective_initiative();
    let foes = || b.actors[..b.n_actors].iter().filter(|o| o.side != a.side && o.alive_on_map() && !o.non_combatant());
    if a.fat_max - a.fat - price.1 + a.fat_rec < BREATH || !foes().any(|o| b.map.tile_dist(a.tile, o.tile) <= 2)
        || foes().filter(|o| o.effective_initiative() > speed).count() < 2
    {
        return None;
    }
    // He decides once a round, and takes it as late as he can.
    if can_wait(b, uid) {
        return (b.rng.next_f32() < SHARE).then_some(2);
    }
    pay(b, uid, price);
    b.actors[uid].effects |= EFF_ADRENALINE;
    Some(1)
}
