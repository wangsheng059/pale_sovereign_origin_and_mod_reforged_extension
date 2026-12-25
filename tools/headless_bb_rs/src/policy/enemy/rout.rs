//! `ai_retreat`: with few of them left and outnumbered, enemies who are free to go leave the field.

use crate::combat::run_away;
use crate::hex::zoc_count_at;
use crate::state::*;

/// `RetreatMinAllyRatio`: the part of those who began the battle that keeps the rest in it.
const ENOUGH: f32 = 0.35;

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.taste.leave == 0 || a.side != 1 || b.enemies_at_start == 0 || a.is_rooted() || zoc_count_at(b, a.tile, a.side) > 0 {
        return None;
    }
    let count = |side: u8| b.actors[..b.n_actors].iter().filter(|o| o.side == side && o.alive_on_map() && !o.non_combatant()).count();
    let left = count(1);
    if left as f32 >= ENOUGH * f32::from(b.enemies_at_start) || left >= count(0) {
        return None;
    }
    b.actors[uid].leaving = true;
    run_away(b, uid);
    Some(0)
}
