//! `actives.darkflight`: where vampires land, and when they let others go first (`vampire_agent`).

use super::{foes_of, ready};
use crate::hex::zoc_count_at;
use crate::policy::execute_uc_blood_flight_rs;
use crate::state::*;

/// How much better a target elsewhere must be before a vampire leaves the one it is next to.
/// unmeasured: `ai_darkflight` is vanilla code nobody can read.
const LEAVE_MARGIN: f32 = 30.0;
/// `vampire_agent`: size of the company behind which vampires hide.
const COMPANY: usize = 6;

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
        return (b.round <= 1).then_some(if b.actors[uid].wait_spent == 0 { 2 } else { 0 });
    }
    let flight = best_flight(b, uid)?;
    let left = b.actors[uid].ap - b.actors[uid].slot_ap_fat_by_idx(slot).0;
    if let Some(here) = value_here(b, uid) {
        if left < i16::from(b.actors[uid].pri_ap) || flight.value < here + LEAVE_MARGIN {
            return None;
        }
    }
    execute_uc_blood_flight_rs(b, uid, flight.tile, Some(slot)).then_some(1)
}

fn worth(b: &FlatBattleState, uid: usize, foe: usize, tile: i16) -> f32 {
    let (a, t) = (&b.actors[uid], &b.actors[foe]);
    let soft = if t.is_ranged() || t.is_chief() { 55.0 } else { 20.0 };
    soft + (1.0 - t.hp_pct()) * 30.0 - zoc_count_at(b, tile, a.side) as f32 * 8.0
}

/// What the best foe within reach of a blow is worth, if there is one.
fn value_here(b: &FlatBattleState, uid: usize) -> Option<f32> {
    let tile = b.actors[uid].tile;
    foes_of(b, uid)
        .filter(|&foe| can_strike(b, tile, b.actors[foe].tile))
        .map(|foe| worth(b, uid, foe, tile))
        .max_by(f32::total_cmp)
}

fn can_strike(b: &FlatBattleState, from: i16, to: i16) -> bool {
    b.map.tile_dist(from, to) == 1 && (b.map.levels[from as usize] - b.map.levels[to as usize]).abs() <= 1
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

/// Until the company has met the enemy, a few vampires among many walkers hold back: for the whole of round 1, and
/// later while the enemy is not close. `attackedCount` is not known here; a wound stands for it.
pub fn vampires_wait(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.hp < a.hp_max {
        return false;
    }
    let friends = || b.actors[..b.n_actors].iter().filter(|o| o.alive_on_map() && o.side == a.side && o.uid != a.uid);
    let company = friends().count();
    let flyers = friends().filter(|o| o.has_skill_slot(SSID_UC_BLOOD_FLIGHT)).count();
    if company < COMPANY || flyers + 1 >= company {
        return false;
    }
    let gap = std::iter::once(a).chain(friends())
        .flat_map(|o| foes_of(b, uid).map(|foe| b.map.tile_dist(o.tile, b.actors[foe].tile)))
        .min().unwrap_or(99);
    gap > 1 && (b.round <= 1 || gap >= 3)
}
