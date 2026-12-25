//! Vampires and ghosts: `actives.darkflight`, `actives.rf_sanguine_curse`, and when they let others go first.

use super::{can_strike, foes_of, ready};
use crate::combat::scream_target;
use crate::policy::enemy::humans::wins_draw;
use crate::policy::enemy::moves;
use crate::policy::{execute_rf_sanguine_curse_rs, execute_uc_blood_flight_rs};
use crate::state::*;

/// `DarkflightStayOnTileBonus`: how much better a target elsewhere must be before a vampire leaves the one it is next to.
const STAY_BONUS: f32 = 2.5;
/// Share of a turn a man needs to walk a tile (2 of 9 points).
const TURN_PER_TILE: f32 = 0.22;
/// `vampire_agent` and `ghost_agent`: size of the company behind which they hide.
const COMPANY: usize = 6;
/// `ai_engage_melee` (some 200) against `ai_darkflight` (400) for the last step.
const WALKS: f32 = 0.35;
/// Recorded scores of a vampire lord's curse, of flying to a foe, of striking two at once and one.
const CURSE: f32 = 250.0;
const FLIGHT: f32 = 450.0;
const SWEEP: f32 = 900.0;
const BLOW: f32 = 100.0;

/// A landing tile and the foe it is meant for.
#[derive(Copy, Clone, Debug)]
pub struct Flight {
    pub tile: i16,
    pub target: usize,
    value: f32,
}

pub(super) fn step(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.is_rooted() || !ready(a, slot) {
        return None;
    }
    if vampires_wait(b, uid) {
        return if b.round <= 1 { curse_strongest(b, uid).or(Some(hold_back(b, uid))) } else { None };
    }
    if swings_first(b, uid) {
        return None;
    }
    let flight = best_flight(b, uid)?;
    // It only flies to land beside a foe; farther away the others go first, and then it walks.
    if flight.value == f32::NEG_INFINITY {
        return (moves::idle(b, uid) == 2).then_some(2);
    }
    // Next door it may as well walk.
    if b.map.tile_dist(b.actors[uid].tile, flight.tile) == 1 && b.rng.next_f32() < WALKS {
        return None;
    }
    if value_here(b, uid).is_some_and(|here| flight.value < here + STAY_BONUS) {
        return None;
    }
    execute_uc_blood_flight_rs(b, uid, flight.tile, Some(slot)).then_some(1)
}

fn hold_back(b: &FlatBattleState, uid: usize) -> u8 {
    if b.actors[uid].wait_spent == 0 { 2 } else { 0 }
}

/// Ghosts among many walkers let them go first, unless somebody is close enough to scream at.
pub(super) fn haunt(b: &FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.flags2 & FL2_IS_ENEMY_GHOST == 0 || !company_goes_first(b, uid, |o| o.flags2 & FL2_IS_ENEMY_GHOST != 0)
        || ready(a, slot) && scream_target(b, uid).is_some() {
        return None;
    }
    (b.round <= 1 || a.wait_spent == 0).then(|| hold_back(b, uid))
}

fn swings_first(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    a.has_skill_slot(SSID_RF_SANGUINE_CURSE) && a.used_skill == 0 && a.tiles_moved == 0 && strikes_two(b, uid)
}

/// The curse by its score against a flight, a sweep or a blow.
pub(super) fn curse(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let here = b.actors[uid].tile;
    let contact = foes_of(b, uid).any(|foe| can_strike(b, here, b.actors[foe].tile));
    let other = match b.actors[uid].find_skill_slot_idx(SSID_UC_BLOOD_FLIGHT).filter(|&slot| ready(&b.actors[uid], slot)) {
        _ if strikes_two(b, uid) => SWEEP,
        Some(_) if !contact && best_flight(b, uid).is_some_and(|f| f.value > f32::NEG_INFINITY) => FLIGHT,
        _ => BLOW,
    };
    if wins_draw(b, CURSE, other) {
        if let Some(done) = curse_strongest(b, uid) {
            return Some(done);
        }
    }
    if let Some(done) = b.actors[uid].find_skill_slot_idx(SSID_UC_BLOOD_FLIGHT).and_then(|flight| step(b, uid, flight)) {
        return Some(done);
    }
    None
}

/// `ai_rf_sanguine_curse`: whoever has the most hitpoints, if more than 10.
fn curse_strongest(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let slot = b.actors[uid].find_skill_slot_idx(SSID_RF_SANGUINE_CURSE).filter(|&slot| ready(&b.actors[uid], slot))?;
    let a = &b.actors[uid];
    let (near, far) = a.slot_range_by_idx(slot, 1, 7);
    let victim = foes_of(b, uid)
        .filter(|&foe| {
            let t = &b.actors[foe];
            t.hp > 10 && t.effects2 & EFF2_SANGUINE_CURSE == 0 && (near..=far).contains(&b.map.tile_dist(a.tile, t.tile))
                && (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() <= 4
        })
        .max_by_key(|&foe| b.actors[foe].hp)?;
    execute_rf_sanguine_curse_rs(b, uid, victim).then_some(1)
}

/// `rf_vampire_lord_agent`: with fresh points and two foes in one swing or behind each other, he stays.
fn strikes_two(b: &FlatBattleState, uid: usize) -> bool {
    let foe_at = |tile: i16| tile >= 0 && b.occ_actor[tile as usize] >= 0
        && b.actors[b.occ_actor[tile as usize] as usize].side != b.actors[uid].side;
    let around = b.map.neighbors[b.actors[uid].tile as usize];
    let (mut gap, mut in_swing) = (0, 0);
    for (dir, &tile) in around.iter().enumerate() {
        if !foe_at(tile) {
            gap += 1;
            continue;
        }
        if foe_at(b.map.neighbors[tile as usize][dir]) {
            return true;
        }
        if gap <= 1 {
            gap = 0;
            in_swing += 1;
        }
    }
    in_swing >= 2
}

/// `ai_darkflight`: archers, the wounded, those with little armor or skill at defending, from higher ground, and not in
/// a crowd.
fn worth(b: &FlatBattleState, uid: usize, foe: usize, tile: i16) -> f32 {
    let t = &b.actors[foe];
    let (hp, armor) = (f32::from(t.hp), f32::from(t.body_arm) + f32::from(t.head_arm));
    let whole = f32::from(t.hp_max) + f32::from(t.body_arm_max) + f32::from(t.head_arm_max);
    let rise = b.map.levels[tile as usize] - b.map.levels[t.tile as usize];
    let danger: f32 = foes_of(b, uid)
        .filter(|&i| i != foe && !b.actors[i].is_ranged() && !b.actors[i].is_stunned())
        .map(|i| (1.0 - (b.map.tile_dist(tile, b.actors[i].tile) - 1) as f32 * TURN_PER_TILE).max(0.0))
        .sum();
    -4.0 * (hp + armor) / whole.max(1.0) - 0.01 * armor - 0.1 * f32::from(t.mdef) + 2.0 * f32::from(rise)
        + if t.is_ranged() { 3.0 } else { 0.0 }
        + if t.morale == MORALE_FLEEING || t.is_stunned() { 2.0 } else { 0.0 }
        - 1.5 * danger
}

/// What the best foe within reach of a blow is worth, if there is one.
fn value_here(b: &FlatBattleState, uid: usize) -> Option<f32> {
    let tile = b.actors[uid].tile;
    foes_of(b, uid)
        .filter(|&foe| can_strike(b, tile, b.actors[foe].tile))
        .map(|foe| worth(b, uid, foe, tile))
        .max_by(f32::total_cmp)
}

/// The best tile next to a foe, else the one closest to a foe, always within the range of the skill.
pub fn best_flight(b: &FlatBattleState, uid: usize) -> Option<Flight> {
    let a = &b.actors[uid];
    let slot = a.find_skill_slot_idx(SSID_UC_BLOOD_FLIGHT)?;
    let mut best: Option<Flight> = None;
    for foe in foes_of(b, uid) {
        let there = b.actors[foe].tile;
        for tile in b.map.neighbors[there as usize] {
            if !can_land(b, uid, slot, tile) || !can_strike(b, tile, there) {
                continue;
            }
            let value = worth(b, uid, foe, tile);
            if best.is_none_or(|f| value > f.value) {
                best = Some(Flight { tile, target: foe, value });
            }
        }
    }
    best.or_else(|| {
        let foe = foes_of(b, uid).min_by_key(|&foe| b.map.tile_dist(a.tile, b.actors[foe].tile))?;
        let tile = closest_landing(b, uid, slot, b.actors[foe].tile)?;
        Some(Flight { tile, target: foe, value: f32::NEG_INFINITY })
    })
}

fn can_land(b: &FlatBattleState, uid: usize, slot: usize, tile: i16) -> bool {
    if tile < 0 || b.occ_actor[tile as usize] >= 0 || b.map.static_blocked[tile as usize] != 0 {
        return false;
    }
    let (near, far) = b.actors[uid].slot_range_by_idx(slot, 1, 6);
    (near.max(1)..=far).contains(&b.map.tile_dist(b.actors[uid].tile, tile))
}

/// The tile within range that brings the unit closest to `goal`, if any brings it closer.
fn closest_landing(b: &FlatBattleState, uid: usize, slot: usize, goal: i16) -> Option<i16> {
    let gap = |tile: i16| b.map.tile_dist(tile, goal);
    (0..b.map.n_tiles as i16)
        .filter(|&tile| gap(tile) < gap(b.actors[uid].tile) && can_land(b, uid, slot, tile))
        .min_by_key(|&tile| gap(tile))
}

/// Fly to `goal`, or towards it when it is too far away or taken.
pub fn fly_towards(b: &mut FlatBattleState, uid: usize, goal: i16) -> bool {
    let Some(slot) = b.actors[uid].find_skill_slot_idx(SSID_UC_BLOOD_FLIGHT) else { return false };
    if goal < 0 || goal as usize >= b.map.n_tiles {
        return false;
    }
    let tile = if can_land(b, uid, slot, goal) { Some(goal) } else { closest_landing(b, uid, slot, goal) };
    tile.is_some_and(|tile| execute_uc_blood_flight_rs(b, uid, tile, Some(slot)))
}

/// `attackedCount` is not known here; a wound stands for it.
pub fn vampires_wait(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    a.hp >= a.hp_max && company_goes_first(b, uid, |o| o.has_skill_slot(SSID_UC_BLOOD_FLIGHT))
}

/// Until the company has met the enemy, a few of a kind among many others hold back: for the whole of round 1, and
/// later while the enemy is not close.
fn company_goes_first(b: &FlatBattleState, uid: usize, kind: impl Fn(&FlatActor) -> bool) -> bool {
    let a = &b.actors[uid];
    let friends = || b.actors[..b.n_actors].iter().filter(|o| o.alive_on_map() && o.side == a.side && o.uid != a.uid);
    let company = friends().count();
    let alike = friends().filter(|o| kind(o)).count();
    if company < COMPANY || alike + 1 >= company {
        return false;
    }
    let gap = std::iter::once(a).chain(friends())
        .flat_map(|o| foes_of(b, uid).map(|foe| b.map.tile_dist(o.tile, b.actors[foe].tile)))
        .min().unwrap_or(99);
    gap > 1 && (b.round <= 1 || gap >= 3)
}
