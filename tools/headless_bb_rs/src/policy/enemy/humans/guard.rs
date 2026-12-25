//! `ai_rf_bodyguard`: a guard stays by his charge, on the side the danger comes from.

use super::blows;
use crate::combat::move_actor;
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

/// `ProtectAllyDirectionMult`, `ProtectAllyEngagedBonus`, `ProtectAllyTileEffectPenalty`, `ProtectAllyAPCostMult`.
const DIRECTION: f32 = 10.0;
const ENGAGED: f32 = 8.0;
const FIRE: f32 = 4.0;
const STEP: f32 = 0.5;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let vip = usize::try_from(a.vip_uid).ok().filter(|&v| v < b.n_actors && b.actors[v].alive_on_map())?;
    if a.is_rooted() || b.is_camp || zoc_count_at(b, a.tile, a.side) > 0 {
        return None;
    }
    let (own, v) = (a.tile, &b.actors[vip]);
    let is_near = b.map.tile_dist(own, v.tile) <= i32::from(a.vip_radius);
    if is_near && a.wait_spent == 0 && v.is_turn_done == 0 && !v.is_stunned() && !v.is_rooted() {
        return Some(2);
    }
    let grid = compute_reachable(b, uid, a.ap);
    let tile = post(b, uid, vip, i32::from(a.vip_radius), &grid.best_ap).or_else(|| {
        // Too far away: as close as this turn allows.
        let away = |&t: &i16| b.map.tile_dist(t, v.tile);
        grid.reachable[..grid.n_reach].iter().copied().min_by_key(away).filter(|t| away(t) < away(&own))
    });
    if let Some(t) = tile.filter(|&t| t != own) {
        let i = t as usize;
        if move_actor(b, uid, t, grid.best_ap[i], grid.best_fat[i], grid.best_steps[i]) {
            return Some(1);
        }
    }
    // He holds his post, but strikes whoever comes within reach of a long weapon.
    Some(u8::from(blows::strike_from_here(b, uid)))
}

/// The best tile within `radius` of `vip` that he can walk to.
pub(super) fn post(b: &FlatBattleState, uid: usize, vip: usize, radius: i32, ap_to: &[i16; MAX_TILES]) -> Option<i16> {
    let (a, v) = (&b.actors[uid], &b.actors[vip]);
    let foes = || b.actors[..b.n_actors].iter().filter(|o| o.side != a.side && o.alive_on_map());
    let mut threat = [0.0f32; 6];
    let mut nearest = i32::MAX;
    for o in foes() {
        let dist = b.map.tile_dist(v.tile, o.tile);
        nearest = nearest.min(dist);
        let weight = if dist <= 11 && o.is_ranged() { 1.0 } else { (1.0 - dist as f32 / 6.0).max(0.0) };
        let dir = b.map.direction_to(v.tile, o.tile);
        threat[dir] += 4.0 * weight;
        threat[(dir + 1) % 6] += 3.0 * weight;
        threat[(dir + 5) % 6] += 3.0 * weight;
    }
    let mut best: Option<(f32, i32, i16)> = None;
    for t in 0..b.map.n_tiles as i16 {
        let dist = b.map.tile_dist(t, v.tile);
        let ap = if t == a.tile { 0 } else { ap_to[t as usize] };
        if dist == 0 || dist > radius.min(nearest) || ap > a.ap {
            continue;
        }
        let mut bonus = threat[b.map.direction_to(v.tile, t)];
        for o in foes().filter(|o| b.map.tile_dist(t, o.tile) == 1 && (b.map.levels[t as usize] - b.map.levels[o.tile as usize]).abs() <= 1) {
            bonus += if zoc_count_at(b, o.tile, o.side) == 0 { 2.0 * ENGAGED } else { ENGAGED };
        }
        if b.fire_tile_turns[t as usize] > 0 {
            bonus -= FIRE;
        }
        // Between equals, the one closer to the enemy.
        let front = foes().map(|o| b.map.tile_dist(t, o.tile)).min().unwrap_or(0);
        let score = DIRECTION * bonus - STEP * f32::from(ap);
        if best.map_or(true, |(s, f, _)| score > s || score == s && front < f) {
            best = Some((score, front, t));
        }
    }
    best.map(|(_, _, t)| t)
}
