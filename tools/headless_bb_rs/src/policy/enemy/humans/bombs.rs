//! The bombs of assassins (`ai_throw_bomb`): they make one up as soon as it is worth throwing, and throw it later.

use super::{blows, wins_draw};
use crate::state::*;

/// A tile this far away can be hit.
const RANGE: std::ops::RangeInclusive<i32> = 2..=3;
/// So many more enemies than friends have to stand around it.
const WORTH: i32 = 2;
const THROW_AP: i16 = 5;
/// What recorded assassins gave a bomb, and walking up to somebody when they had the points for it.
const BOMB: f32 = 250.0;
const ENGAGE: f32 = 600.0;
const WALK_AP: i16 = 4;

/// Takes a bomb in the empty hand, which costs an assassin nothing.
pub(super) fn take(b: &mut FlatBattleState, uid: usize) -> bool {
    if !wanted(b, uid) {
        return false;
    }
    let walks = if b.actors[uid].ap >= WALK_AP { ENGAGE } else { 0.0 };
    let other = blows::attack_scores(b, uid).map_or(walks, |(all, _)| all);
    if !wins_draw(b, BOMB, other) {
        return false;
    }
    let a = &mut b.actors[uid];
    // The first is a daze bomb, the second a fire pot.
    let fire = a.bombs_up_sleeve == 1 && !a.has_skill_slot(SSID_BOMB_FIRE) || a.has_skill_slot(SSID_BOMB_DAZE);
    a.bombs_up_sleeve -= 1;
    a.bomb_mask |= if fire { BOMB_FIRE } else { BOMB_DAZE };
    a.set_double_grip(false);
    true
}

fn wanted(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    // With an enemy at hand he spends the last action points on a blow first.
    let busy = (a.pri_ap.into()..THROW_AP).contains(&a.ap)
        && b.map.neighbors[a.tile as usize].into_iter().any(|t| gain_on(b, a.side, t) > 0);
    a.bombs_up_sleeve > 0 && a.bomb_mask & BOMB_ANY_MASK == 0 && a.ap > 0 && !a.has_offhand() && !busy
        && (0..b.map.n_tiles as i16).any(|t| RANGE.contains(&b.map.tile_dist(a.tile, t)) && gain(b, a.side, t) >= WORTH)
}

/// Enemies less friends on a tile and around it.
fn gain(b: &FlatBattleState, side: u8, tile: i16) -> i32 {
    gain_on(b, side, tile) + b.map.neighbors[tile as usize].into_iter().map(|t| gain_on(b, side, t)).sum::<i32>()
}

fn gain_on(b: &FlatBattleState, side: u8, tile: i16) -> i32 {
    match if tile < 0 { -1 } else { b.occ_actor[tile as usize] } {
        ..0 => 0,
        uid if b.actors[uid as usize].side == side => -1,
        _ => 1,
    }
}
