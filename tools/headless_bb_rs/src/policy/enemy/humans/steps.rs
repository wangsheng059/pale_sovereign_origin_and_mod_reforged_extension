//! Steps past a zone of control, and the shield that covers a friend's step.
//!
//! `ai_rf_passing_step` and `ai_rf_cover_ally` compare tiles; only the large terms of their sums are kept here:
//! the best target in reach, height, enemies around, bad ground.

use super::{blows, payable, wins_draw};
use crate::combat::AttackProfile;
use crate::hex::{has_los, zoc_count_at};
use crate::policy::{execute_cover_ally_rs, has_adjacent_hostile_within_lvl1, take_passing_step};
use crate::state::*;

const PASSING_STEP: f32 = 60.0;
const COVER_ALLY: f32 = 60.0;
/// `EngageTargetValueMult`, `EngageTerrainLevelBonus`, `EngageMultipleOpponentsPenalty` at an agent's usual 1.25,
/// `EngageBadTerrainPenalty`, `EngageBadTerrainEffectPenalty`.
const TARGET: f32 = 20.0;
const LEVEL: f32 = 9.0;
const OPPONENT: f32 = 2.5;
const BAD_GROUND: f32 = 4.0;
const FIRE: f32 = 12.0;
/// What the terms left out here add up to about: with them a small gain is no reason to leave (5 of 51 recorded chances).
const REST: f32 = 10.0;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> bool {
    pass(b, uid) || cover(b, uid)
}

/// How good it is to fight from a tile, and how good its best target. `None`: nobody to strike from there.
fn stand(b: &mut FlatBattleState, uid: usize, tile: i16) -> Option<(f32, f32)> {
    let own = std::mem::replace(&mut b.actors[uid].tile, tile);
    let a = &b.actors[uid];
    let p = AttackProfile::primary_of(a);
    let level = |t: i16| f32::from(b.map.levels[t as usize]);
    let reaches = |o: &FlatActor| {
        o.side != a.side && o.alive_on_map() && (p.min_r..=p.max_r).contains(&b.map.tile_dist(tile, o.tile))
            && (level(tile) - level(o.tile)).abs() <= 1.0 && has_los(&b.map, tile, o.tile)
    };
    let best = (0..b.n_actors).filter(|&i| reaches(&b.actors[i])).map(|i| {
        let value = blows::value(b, uid, i, &p);
        (TARGET * value + LEVEL * (level(tile) - level(b.actors[i].tile)), value)
    });
    let best = best.max_by(|x, y| x.0.total_cmp(&y.0));
    let mut ground = OPPONENT * zoc_count_at(b, tile, a.side) as f32;
    if b.map.bad_terrain[tile as usize] != 0 {
        ground += BAD_GROUND;
    }
    if b.fire_tile_turns[tile as usize] > 0 {
        ground += FIRE;
    }
    b.actors[uid].tile = own;
    best.map(|(score, value)| (score - ground, value))
}

/// The best tile one step away, with what `stand` says of it. A passing step has to end next to an enemy.
fn best_step(b: &mut FlatBattleState, uid: usize, passing: bool) -> Option<(i16, f32, f32)> {
    let from = b.actors[uid].tile;
    let level = b.map.levels[from as usize];
    let mut best: Option<(i16, f32, f32)> = None;
    for tile in b.map.neighbors[from as usize].into_iter().filter(|&t| t >= 0) {
        let t = tile as usize;
        if b.occ_actor[t] >= 0 || b.map.static_blocked[t] != 0 || (b.map.levels[t] - level).abs() > 1 {
            continue;
        }
        if passing && !has_adjacent_hostile_within_lvl1(b, tile, b.actors[uid].side) {
            continue;
        }
        if let Some((score, value)) = stand(b, uid, tile) {
            if best.map_or(true, |(_, s, _)| score > s) {
                best = Some((tile, score, value));
            }
        }
    }
    best
}

fn pass(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let ready = a.passing_step_ready != 0 && a.skills & SK_PASSING_STEP != 0 && !a.has_shield()
        || a.move_under_cover_ready != 0 || a.n_gain_ground_tiles > 0;
    if !ready || a.is_rooted() || a.is_ranged() {
        return false;
    }
    let Some((tile, there, _)) = best_step(b, uid, b.actors[uid].move_under_cover_ready == 0) else { return false };
    let here = stand(b, uid, b.actors[uid].tile).map_or(1.0, |s| s.0.max(1.0));
    let fatigue = f32::from(b.actors[uid].passing_step_mode_ap_fat(b.map.movement_key(b.actors[uid].tile as usize), 2).1);
    // He would rather stay unless there is a good reason.
    if there + REST <= (here + REST) * (1.25 + 0.01 * fatigue) {
        return false;
    }
    let attack = blows::best_attack(b, uid);
    wins_draw(b, PASSING_STEP * there / fatigue.max(1.0), attack) && take_passing_step(b, uid, tile)
}

fn cover(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let shambles = a.is_undead() && a.flags & FL_SKELETON == 0;
    if shambles || !a.has_shield() || a.is_rooted() || a.effects2 & EFF2_COVERING_ALLY != 0
        || payable(a, SSID_COVER_ALLY).is_none() || zoc_count_at(b, a.tile, a.side) == 0
    {
        return false;
    }
    let near = b.map.neighbors[a.tile as usize].into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0);
    let near: Vec<usize> = near.map(|t| b.occ_actor[t as usize] as usize).filter(|&i| wants_cover(b, uid, i)).collect();
    let mut best = (0.0, uid);
    for ally in near {
        let score = cover_score(b, ally);
        if score > best.0 {
            best = (score, ally);
        }
    }
    let attack = blows::best_attack(b, uid);
    best.0 > 0.0 && wins_draw(b, best.0, attack) && execute_cover_ally_rs(b, uid, best.1)
}

/// Those with a way out of their own are left alone, and archers have no better place to strike from.
fn wants_cover(b: &FlatBattleState, uid: usize, ally: usize) -> bool {
    let (a, o) = (&b.actors[uid], &b.actors[ally]);
    o.side == a.side && o.alive_on_map() && !o.non_combatant() && !o.is_ranged()
        && o.morale != MORALE_FLEEING && !o.is_stunned() && !o.is_rooted()
        && o.effects & EFF_COVERED_BY_ALLY == 0 && o.effects2 & EFF2_COVERING_ALLY == 0
        && o.skills & SK_FOOTWORK == 0 && o.perks2 & PERK2_EN_GARDE == 0
        && zoc_count_at(b, o.tile, o.side) > 0
}

fn cover_score(b: &mut FlatBattleState, ally: usize) -> f32 {
    let here = stand(b, ally, b.actors[ally].tile).map_or(f32::MIN, |s| s.0);
    let Some((tile, there, value)) = best_step(b, ally, false) else { return 0.0 };
    if there - 1.0 <= here {
        return 0.0;
    }
    let o = &b.actors[ally];
    let crowd = zoc_count_at(b, tile, o.side);
    let mut score = COVER_ALLY * (1.0 + value);
    if crowd > 1 {
        score *= (1.0f32 / (1.1 * 1.25)).powi(crowd as i32);
    }
    if o.is_2h() || o.perks & PERK_DUELIST != 0 {
        score *= 2.0;
    }
    if o.hp_pct() < 0.5 {
        score *= 0.5;
    }
    if o.hp_pct() < 0.33 {
        score *= 0.5;
    }
    score
}
