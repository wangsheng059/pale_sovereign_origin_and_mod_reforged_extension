//! `ai_disengage`: who has a skill to slip away with leaves the men around him for a better place.

use super::{blows, payable, wins_draw};
use crate::combat::{move_actor_opts, AttackProfile};
use crate::hex::{compute_reachable, has_los, zoc_count_at};
use crate::state::*;

/// `Score.Disengage` and its factors.
const DISENGAGE: f32 = 60.0;
const WRONG_RANGE: f32 = 1.25;
const BETTER_TARGET: f32 = 1.4;
const BY_TARGET: f32 = 0.25;
const PER_TILE: f32 = 0.1;
/// `DisengageMinBetterTargetPct`.
const MUCH_BETTER: f32 = 1.5;
/// How far away he looks for somebody better, how crowded that man may be, and what else the turn must have room for.
const SIGHT: i32 = 4;
const CROWD: i32 = 2;
const ROOM: i16 = 2;

/// `getFatigueScoreMult` of a skill for 20 fatigue, by the share of his fatigue already spent (fitted to 40 recorded scores).
pub(super) fn freshness(a: &FlatActor) -> f32 {
    let spent = f32::from(a.fat) / f32::from(a.fat_max.max(1));
    0.91 - 0.1 * spent - 0.3 * spent.powi(3)
}

/// What the best target within `reach` of a tile is worth to him.
fn best_from(b: &mut FlatBattleState, uid: usize, tile: i16, p: &AttackProfile) -> f32 {
    let own = std::mem::replace(&mut b.actors[uid].tile, tile);
    let a = &b.actors[uid];
    let level = |t: i16| b.map.levels[t as usize];
    let near = |o: &FlatActor| o.side != a.side && o.alive_on_map() && (1..=p.max_r).contains(&b.map.tile_dist(tile, o.tile))
        && (level(tile) - level(o.tile)).abs() <= 1 && has_los(&b.map, tile, o.tile);
    let best = (0..b.n_actors).filter(|&i| near(&b.actors[i])).map(|i| blows::value(b, uid, i, p)).fold(0.0, f32::max);
    b.actors[uid].tile = own;
    best
}

/// How many steps from `tile` the closest man is who is worth much more than those at hand, and his worth.
fn better_prey(b: &mut FlatBattleState, uid: usize, tile: i16, ap: i16, here: f32, p: &AttackProfile) -> Option<(f32, f32)> {
    let side = b.actors[uid].side;
    let most = zoc_count_at(b, b.actors[uid].tile, side);
    let preys: Vec<(usize, f32)> = (0..b.n_actors).filter(|&i| {
        let o = &b.actors[i];
        o.side != side && o.alive_on_map() && b.map.tile_dist(tile, o.tile) < SIGHT && zoc_count_at(b, o.tile, o.side) <= CROWD
    }).map(|i| (i, blows::value(b, uid, i, p))).filter(|x| x.1 >= here * MUCH_BETTER).collect();
    if preys.is_empty() {
        return None;
    }
    let own = b.actors[uid].tile;
    b.occ_actor[own as usize] = -1;
    b.actors[uid].tile = tile;
    let grid = compute_reachable(b, uid, ap);
    b.actors[uid].tile = own;
    b.occ_actor[own as usize] = uid as i16;
    let mut best: Option<(f32, f32)> = None;
    for (i, worth) in preys {
        let foe = b.actors[i].tile;
        let steps = grid.reachable[..grid.n_reach].iter().copied()
            .filter(|&t| b.map.tile_dist(t, foe) == 1 && zoc_count_at(b, t, side) <= most)
            .map(|t| grid.best_steps[t as usize]).min();
        if let Some(steps) = steps {
            let score = 1.0 - PER_TILE * f32::from(steps) + BY_TARGET * worth;
            if best.map_or(true, |x| score > x.0) {
                best = Some((score, worth));
            }
        }
    }
    best
}

/// The tile to slip to and the score of doing so.
pub(super) fn best_slip(b: &mut FlatBattleState, uid: usize) -> Option<(i16, f32)> {
    let a = b.actors[uid];
    let (ap, _) = payable(&a, SSID_FOOTWORK)?;
    let from = a.tile;
    let zoc = zoc_count_at(b, from, a.side);
    if zoc == 0 || !a.taste.slips() || a.is_rooted() || a.is_ranged() || a.primary_attack_slot_idx().is_none() {
        return None;
    }
    let p = AttackProfile::primary_of(&a);
    let here = best_from(b, uid, from, &p);
    let mut best: Option<(i16, f32)> = None;
    for t in b.map.neighbors[from as usize].into_iter().filter(|&t| t >= 0) {
        let i = t as usize;
        if b.occ_actor[i] >= 0 || b.map.static_blocked[i] != 0 || (b.map.levels[i] - b.map.levels[from as usize]).abs() > 1 {
            continue;
        }
        let fewer = zoc - zoc_count_at(b, t, a.side);
        if fewer < 0 {
            continue;
        }
        let there = best_from(b, uid, t, &p);
        let worth = if p.max_r > 1 {
            // A long weapon wants room.
            if fewer > 0 && there > 0.0 { WRONG_RANGE * fewer as f32 } else { continue }
        } else if there > 0.0 && there >= here * MUCH_BETTER {
            1.0 + BETTER_TARGET * there
        } else if a.ap >= ap + ROOM {
            let Some((score, _)) = better_prey(b, uid, t, a.ap - ap, here, &p) else { continue };
            score
        } else {
            continue;
        };
        if best.map_or(true, |x| worth > x.1) {
            best = Some((t, worth));
        }
    }
    best.map(|(t, worth)| (t, DISENGAGE * f32::from(a.taste.slip) / 100.0 * worth * freshness(&a)))
}

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some((tile, score)) = best_slip(b, uid) else { return false };
    let other = blows::attack_scores(b, uid).map_or(1.0, |(all, _)| all);
    wins_draw(b, score, other) && slip(b, uid, tile)
}

pub(super) fn slip(b: &mut FlatBattleState, uid: usize, tile: i16) -> bool {
    let Some((ap, fat)) = payable(&b.actors[uid], SSID_FOOTWORK) else { return false };
    let moved = move_actor_opts(b, uid, tile, ap, fat, 1, true);
    if moved {
        b.actors[uid].used_skill = 1;
    }
    moved
}
