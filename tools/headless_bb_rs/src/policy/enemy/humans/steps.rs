//! Steps past a zone of control, and the shield that covers a friend's step.
//!
//! `ai_rf_passing_step` and `ai_rf_cover_ally` compare tiles; only the large terms of their sums are kept here:
//! the best target in reach, height, enemies around, bad ground.

use super::{blows, payable, slips, wins_draw};
use crate::combat::AttackProfile;
use crate::hex::{has_los, zoc_count_at};
use crate::policy::{execute_cover_ally_rs, has_adjacent_hostile_within_lvl1, take_passing_step};
use crate::state::*;

const PASSING_STEP: f32 = 60.0;
const COVER_ALLY: f32 = 60.0;
/// `EngageTargetValueMult`, `EngageTerrainLevelBonus`, `EngageMultipleOpponentsPenalty`, `EngageBadTerrainPenalty`,
/// `EngageBadTerrainEffectPenalty`.
const TARGET: f32 = 20.0;
const LEVEL: f32 = 9.0;
const OPPONENT: f32 = 2.0;
const BAD_GROUND: f32 = 4.0;
const FIRE: f32 = 12.0;
/// The tactical value of the ground, which the engine does not know, raises both sides of the comparison by about this much,
/// and recorded scores are that much higher than the terms known here (87 of 494 recorded chances were scored).
const REST: f32 = 8.0;
const RECORDED: f32 = 2.6;
/// `EngageFormationBonus`, for friends within `EngageAllyFormationMaxDistance`.
const FORMATION: f32 = 8.0;
const FRIENDS: i32 = 3;
/// How far ahead he looks.
const STEPS: usize = 2;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> bool {
    pass(b, uid) || slips::act(b, uid) || cover(b, uid)
}

/// What the friends around a tile are worth to him (`queryAllyMagnitude`).
fn formation(b: &FlatBattleState, uid: usize, tile: i16) -> f32 {
    let a = &b.actors[uid];
    let near = b.actors[..b.n_actors].iter().enumerate().filter(|&(i, o)| i != uid && o.side == a.side && o.alive_on_map() && o.morale != MORALE_FLEEING)
        .map(|(_, o)| b.map.tile_dist(tile, o.tile)).filter(|d| (1..=FRIENDS).contains(d));
    let near: f32 = near.map(|d| 1.0 - (d - 1) as f32 / FRIENDS as f32).sum();
    let liking = f32::from(a.taste.formation) / 100.0 * 0.5;
    if near <= 0.0 || liking <= 0.0 { 0.0 } else { FORMATION * (near * liking).powf(liking) }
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
    let mut ground = OPPONENT * f32::from(a.taste.crowd) / 100.0 * zoc_count_at(b, tile, a.side) as f32 - formation(b, uid, tile);
    if b.map.bad_terrain[tile as usize] != 0 {
        ground += BAD_GROUND;
    }
    if b.fire_tile_turns[tile as usize] > 0 {
        ground += FIRE;
    }
    b.actors[uid].tile = own;
    best.map(|(score, value)| (score - ground, value))
}

/// The best tile one step away, with what `stand` says of it.
fn best_step(b: &mut FlatBattleState, uid: usize) -> Option<(i16, f32, f32)> {
    let mut best: Option<(i16, f32, f32)> = None;
    for tile in open_tiles(b, uid, b.actors[uid].tile, false) {
        if let Some((score, value)) = stand(b, uid, tile) {
            if best.map_or(true, |(_, s, _)| score > s) {
                best = Some((tile, score, value));
            }
        }
    }
    best
}

/// Where a step may end. A passing step has to end next to an enemy.
fn open_tiles(b: &FlatBattleState, uid: usize, from: i16, passing: bool) -> Vec<i16> {
    let level = b.map.levels[from as usize];
    let is_open = |&tile: &i16| {
        let t = tile as usize;
        tile >= 0 && b.occ_actor[t] < 0 && b.map.static_blocked[t] == 0 && (b.map.levels[t] - level).abs() <= 1
            && (!passing || has_adjacent_hostile_within_lvl1(b, tile, b.actors[uid].side))
    };
    b.map.neighbors[from as usize].into_iter().filter(is_open).collect()
}

/// The first step towards the best tile within `STEPS`, and how good that tile is.
fn best_way(b: &mut FlatBattleState, uid: usize, passing: bool) -> Option<(i16, f32)> {
    // Every tile keeps the first step of the shortest way to it.
    let mut ways: Vec<(i16, i16)> = open_tiles(b, uid, b.actors[uid].tile, passing).into_iter().map(|t| (t, t)).collect();
    let mut edge = 0;
    for _ in 1..STEPS {
        let end = ways.len();
        for i in edge..end {
            let (tile, first) = ways[i];
            for next in open_tiles(b, uid, tile, passing) {
                if ways.iter().all(|w| w.0 != next) {
                    ways.push((next, first));
                }
            }
        }
        edge = end;
    }
    let scored = ways.into_iter().filter_map(|(tile, first)| stand(b, uid, tile).map(|s| (first, s.0)));
    scored.fold(None, |best: Option<(i16, f32)>, way| if best.map_or(true, |x| way.1 > x.1) { Some(way) } else { best })
}

/// The first step and the score of `ai_rf_passing_step`, and whether it goes by footwork.
fn best_pass(b: &mut FlatBattleState, uid: usize) -> Option<(i16, f32, bool)> {
    let a = &b.actors[uid];
    let ready = a.passing_step_ready != 0 && a.skills & SK_PASSING_STEP != 0 && !a.has_shield()
        || a.move_under_cover_ready != 0 || a.n_gain_ground_tiles > 0;
    // Without a cheaper skill he takes the same step by footwork.
    let by_foot = if ready || zoc_count_at(b, a.tile, a.side) == 0 { None } else { payable(a, SSID_FOOTWORK) };
    if !ready && by_foot.is_none() || a.is_rooted() || a.is_ranged() {
        return None;
    }
    let fatigue = by_foot.unwrap_or_else(|| a.passing_step_mode_ap_fat(b.map.movement_key(a.tile as usize), 2)).1;
    let passing = by_foot.is_none() && a.move_under_cover_ready == 0;
    let (tile, there) = best_way(b, uid, passing)?;
    let here = stand(b, uid, b.actors[uid].tile).map_or(1.0, |s| s.0.max(1.0));
    let fatigue = f32::from(fatigue);
    // He would rather stay unless there is a good reason.
    if there + REST <= (here + REST) * (1.25 + 0.01 * fatigue) {
        return None;
    }
    let taste = &b.actors[uid].taste;
    let keen = f32::from(taste.step) / 100.0 * (f32::from(taste.bold) / 100.0).min(2.0);
    Some((tile, PASSING_STEP * keen * RECORDED * there * slips::freshness(&b.actors[uid]) / fatigue.max(1.0), by_foot.is_some()))
}

/// What the steps still to be drawn for score together, for whatever is drawn before them.
pub(super) fn pending(b: &mut FlatBattleState, uid: usize) -> f32 {
    if b.actors[uid].is_rooted() || b.actors[uid].disarm_turns > 0 {
        return 0.0;
    }
    best_pass(b, uid).map_or(0.0, |x| x.1) + slips::best_slip(b, uid).map_or(0.0, |x| x.1)
}

fn pass(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some((tile, score, by_foot)) = best_pass(b, uid) else { return false };
    let other = blows::attack_scores(b, uid).map_or(1.0, |(all, _)| all) + slips::best_slip(b, uid).map_or(0.0, |x| x.1);
    wins_draw(b, score, other) && if by_foot { slips::slip(b, uid, tile) } else { take_passing_step(b, uid, tile) }
}

/// A rider's step, where it scores more than his own plan (`AI.resolvePick`). After a charge he stays where it has brought him.
pub(super) fn from_saddle(b: &mut FlatBattleState, uid: usize, own: f32) -> bool {
    let a = &b.actors[uid];
    if a.mount.charged || a.is_rooted() || a.disarm_turns > 0 {
        return false;
    }
    let pass = best_pass(b, uid);
    let slip = slips::best_slip(b, uid);
    let (passing, slipping) = (pass.map_or(0.0, |x| x.1), slip.map_or(0.0, |x| x.1));
    if passing.max(slipping) <= own || !wins_draw(b, passing + slipping, own) {
        return false;
    }
    match (pass, slip) {
        (Some((tile, _, by_foot)), None) => if by_foot { slips::slip(b, uid, tile) } else { take_passing_step(b, uid, tile) },
        (Some((tile, _, by_foot)), Some(_)) if wins_draw(b, passing, slipping) => {
            if by_foot { slips::slip(b, uid, tile) } else { take_passing_step(b, uid, tile) }
        }
        (_, Some((tile, _))) => slips::slip(b, uid, tile),
        _ => false,
    }
}

pub(super) fn cover(b: &mut FlatBattleState, uid: usize) -> bool {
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
    let Some((tile, there, value)) = best_step(b, ally) else { return 0.0 };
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

