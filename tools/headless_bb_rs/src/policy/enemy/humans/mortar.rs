//! `ai_mortar` and the engineers who serve it.

use super::{blows, pay, payable};
use crate::combat::move_actor;
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if b.actors[uid].skills & SK_FIRE_MORTAR != 0 {
        Some(u8::from(fire(b, uid)))
    } else {
        serve(b, uid)
    }
}

/// A shot marks its tiles; the shell comes down at the start of the mortar's next turn, which it takes up.
fn fire(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some(price) = payable(a, SSID_FIRE_MORTAR).filter(|_| a.mortar_target_tile < 0) else { return false };
    let serves = |t: i16| {
        t >= 0 && b.occ_actor[t as usize] >= 0 && {
            let o = &b.actors[b.occ_actor[t as usize] as usize];
            o.alive() && o.side == a.side && o.skills & SK_LOAD_MORTAR != 0 && zoc_count_at(b, t, o.side) == 0
        }
    };
    if !b.map.neighbors[a.tile as usize].into_iter().any(serves) {
        return false;
    }
    let Some(tile) = best_mark(b, uid) else { return false };
    pay(b, uid, price);
    let a = &mut b.actors[uid];
    a.mortar_loaded = 0;
    a.mortar_target_tile = tile;
    true
}

/// The tile that catches the most enemies with the fewest of its own side.
fn best_mark(b: &FlatBattleState, uid: usize) -> Option<i16> {
    const MIN_RANGE: i32 = 3;
    let a = &b.actors[uid];
    let others = || b.actors[..b.n_actors].iter().filter(|o| o.alive_on_map() && !o.is_immobile_mortar());
    let worth = |t: i16| -> i32 {
        let caught = others().filter(|o| b.map.tile_dist(t, o.tile) <= 1);
        caught.map(|o| match (o.side == a.side, zoc_count_at(b, o.tile, o.side) > 0) {
            (true, _) => -20,
            // Whoever is held in a fight cannot walk away from the shell.
            (false, true) => 15,
            (false, false) => 10,
        }).sum()
    };
    let mut best = (0, None);
    for o in others().filter(|o| o.side != a.side) {
        for t in std::iter::once(o.tile).chain(b.map.neighbors[o.tile as usize]) {
            if t >= 0 && b.map.tile_dist(a.tile, t) >= MIN_RANGE {
                let score = worth(t);
                if score > best.0 {
                    best = (score, Some(t));
                }
            }
        }
    }
    best.1
}

/// An engineer has no behavior for marching: he loads, strikes who comes close and stays with his mortar.
fn serve(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let is_mortar = |o: &FlatActor| o.alive_on_map() && o.side == a.side && o.skills & SK_FIRE_MORTAR != 0;
    let mortar = (0..b.n_actors).filter(|&i| is_mortar(&b.actors[i])).min_by_key(|&i| b.map.tile_dist(a.tile, b.actors[i].tile))?;
    let place = b.actors[mortar].tile;
    let is_free = zoc_count_at(b, a.tile, a.side) == 0;
    if b.map.tile_dist(a.tile, place) == 1 {
        if let Some(price) = payable(a, SSID_LOAD_MORTAR).filter(|_| is_free) {
            pay(b, uid, price);
            b.actors[mortar].mortar_loaded = 1;
            return Some(1);
        }
    } else if is_free && !a.is_rooted() {
        let grid = compute_reachable(b, uid, a.ap);
        let away = |&t: &i16| (b.map.tile_dist(t, place), grid.best_ap[t as usize]);
        let near = grid.reachable[..grid.n_reach].iter().copied().min_by_key(away);
        if let Some(t) = near.filter(|&t| b.map.tile_dist(t, place) < b.map.tile_dist(a.tile, place)) {
            let i = t as usize;
            if move_actor(b, uid, t, grid.best_ap[i], grid.best_fat[i], grid.best_steps[i]) {
                return Some(1);
            }
        }
    }
    Some(u8::from(blows::strike_from_here(b, uid)))
}
