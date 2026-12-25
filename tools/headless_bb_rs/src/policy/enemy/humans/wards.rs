//! `ai_protect`: one man with a shield stays with the archers instead of closing in, and dedicated undead bodyguards
//! (`rf_draugr_bodyguard_agent`, necromancer bodyguards) guard their shaman or necromancer VIP.

use super::{blows, guard, stances};
use crate::combat::move_actor;
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

/// It is the one closest to them, if nobody holds him: 26 of 97 recorded turns within two tiles, 2 of 32 farther away.
const NEAR: i32 = 2;
const VIP_NEAR: i32 = 4;
const VIP_POST_RADIUS: i32 = 2;
const STAYS: f32 = 0.27;
/// `actives.shieldwall` goes up if somebody can get here soon.
const DANGER: i32 = 6;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if let Some(vip) = vip_charge(b, uid) {
        let a = &b.actors[uid];
        if zoc_count_at(b, a.tile, a.side) > 0 {
            return None;
        }
        let v = &b.actors[vip];
        if b.map.tile_dist(a.tile, v.tile) <= VIP_POST_RADIUS
            && a.wait_spent == 0
            && v.is_turn_done == 0
            && !v.is_stunned()
            && !v.is_rooted()
        {
            return Some(2);
        }
        let grid = compute_reachable(b, uid, a.ap);
        if let Some(t) = guard::post(b, uid, vip, VIP_POST_RADIUS, &grid.best_ap).filter(|&t| t != a.tile) {
            let i = t as usize;
            if move_actor(b, uid, t, grid.best_ap[i], grid.best_fat[i], grid.best_steps[i]) {
                return Some(1);
            }
        }
        if blows::strike_from_here(b, uid) {
            return Some(1);
        }
        let a = &b.actors[uid];
        let near = b.actors[..b.n_actors]
            .iter()
            .filter(|o| o.side != a.side && o.alive_on_map())
            .map(|o| b.map.tile_dist(a.tile, o.tile))
            .min()?;
        if near <= 1 {
            return None;
        }
        if near <= DANGER && (a.skills & SK_SHIELDWALL) != 0 && stances::can_shield(b, uid) {
            return Some(stances::raise_shield(b, uid));
        }
        return Some(0);
    }

    let a = &b.actors[uid];
    if a.ward_round != b.round {
        let fresh = a.taste.wards && a.tiles_moved == 0 && a.used_skill == 0 && a.wait_spent == 0;
        if !fresh || !is_warden(b, uid) || b.rng.next_f32() >= STAYS {
            return None;
        }
        b.actors[uid].ward_round = b.round;
        if let Some(archer) = charge(b, uid) {
            let a = &b.actors[uid];
            let grid = compute_reachable(b, uid, a.ap);
            if let Some(t) = guard::post(b, uid, archer, 1, &grid.best_ap).filter(|&t| t != a.tile) {
                let i = t as usize;
                if move_actor(b, uid, t, grid.best_ap[i], grid.best_fat[i], grid.best_steps[i]) {
                    return Some(1);
                }
            }
        }
    }
    let a = &b.actors[uid];
    let near = b.actors[..b.n_actors].iter().filter(|o| o.side != a.side && o.alive_on_map()).map(|o| b.map.tile_dist(a.tile, o.tile)).min()?;
    if near <= 1 {
        return None;
    }
    if near <= DANGER && (a.skills & SK_SHIELDWALL) != 0 && stances::can_shield(b, uid) {
        return Some(stances::raise_shield(b, uid));
    }
    Some(0)
}

/// Dedicated undead bodyguards (`rf_draugr_bodyguard_agent` / zombie bodyguards, shield or 2H) protecting an allied
/// high-value non-ranged VIP (`rf_draugr_shaman` / `necromancer`, `tgt_attr >= 1.5`) within 4 tiles.
fn vip_charge(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    if !a.taste.wards
        || !a.alive_on_map()
        || !(a.talents.has(Talent::Draugr) || (a.flags & FL_IS_ZOMBIE) != 0)
        || a.is_ranged()
        || a.is_rooted()
    {
        return None;
    }
    let away = |i: usize| b.map.tile_dist(a.tile, b.actors[i].tile);
    (0..b.n_actors)
        .filter(|&i| {
            let o = &b.actors[i];
            i != uid && o.side == a.side && o.alive_on_map() && !o.is_ranged() && o.tgt_attr >= 1.5 && away(i) <= VIP_NEAR
        })
        .min_by_key(|&i| away(i))
}

fn can_ward(b: &FlatBattleState, o: &FlatActor) -> bool {
    o.taste.wards && o.alive_on_map() && o.has_shield() && !o.is_ranged() && !o.is_rooted() && zoc_count_at(b, o.tile, o.side) == 0
}

/// The closest of his archers within two tiles.
fn charge(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    let away = |i: usize| b.map.tile_dist(a.tile, b.actors[i].tile);
    (0..b.n_actors).filter(|&i| {
        let o = &b.actors[i];
        i != uid && o.side == a.side && o.alive_on_map() && o.is_ranged()
    }).min_by_key(|&i| away(i)).filter(|&i| away(i) <= NEAR)
}

fn is_warden(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let distance = |u: usize| charge(b, u).map(|i| b.map.tile_dist(b.actors[u].tile, b.actors[i].tile));
    let Some(mine) = distance(uid).filter(|_| can_ward(b, a)) else { return false };
    !(0..b.n_actors).any(|u| {
        let o = &b.actors[u];
        u != uid && o.side == a.side && can_ward(b, o) && distance(u).is_some_and(|d| (d, u) < (mine, uid))
    })
}
