//! The greater flesh golem: `ai_attack_flurry`, `ai_attack_spike` and `ai_attack_corpse_hurl`. Its plain blow, which stuns,
//! is a main attack like any other.

use super::{can_strike, foes_of, ready};
use crate::combat::{corpse_lands, execute_attack, pay, AttackProfile};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

/// unmeasured: `MinTargets` of both behaviours; other agents lower the same field of `ai_attack_swing` to 1.
const MIN_TARGETS: usize = 2;
const FLURRY_HITS: usize = 6;
const SPIKE_TILES: usize = 3;
/// `onAnySkillUsed` of the spike adds 80 to 90 damage, more than the client's percentage can say.
const SPIKE_EXTRA: f32 = 85.0;

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let near: Vec<usize> = foes_of(b, uid).filter(|&foe| can_strike(b, b.actors[uid].tile, b.actors[foe].tile)).collect();
    if let Some(slot) = slot_of(b, uid, SSID_FLESH_FLURRY).filter(|_| near.len() >= MIN_TARGETS) {
        return flurry(b, uid, slot, &near);
    }
    if let Some(slot) = slot_of(b, uid, SSID_BONE_SPIKE).filter(|_| !near.is_empty()) {
        if let Some(line) = best_line(b, uid) {
            return strike_all(b, uid, slot, &line);
        }
    }
    // Closing in is worth 2000 to 37,000 to it, a throw 280 to 840.
    let slot = slot_of(b, uid, SSID_CORPSE_HURL).filter(|_| near.is_empty() && !can_close_in(b, uid))?;
    let center = hurl_spot(b, uid, slot)?;
    hurl(b, uid, slot, center)
}

fn can_close_in(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.is_rooted() {
        return false;
    }
    let grid = compute_reachable(b, uid, a.ap);
    grid.reachable[..grid.n_reach].iter().any(|&t| t != a.tile && foes_of(b, uid).any(|foe| can_strike(b, t, b.actors[foe].tile)))
}

fn slot_of(b: &FlatBattleState, uid: usize, ssid: u8) -> Option<usize> {
    b.actors[uid].find_skill_slot_idx(ssid).filter(|&slot| ready(&b.actors[uid], slot))
}

/// The attack of a slot whose price is already paid.
fn paid(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<AttackProfile> {
    let a = &b.actors[uid];
    let mut p = AttackProfile::from_secondary_slot(a, a.skill_slots[slot], a.slot_dmg_meta[slot], Some(slot));
    (p.ap_cost, p.fat_cost, p.is_aoe) = (0, 0, true);
    let row = a.skill_slots[slot];
    if row.ssid == SSID_BONE_SPIKE {
        let plain = f32::from(a.dmg_min + a.dmg_max) * 0.5;
        p.dmg_mult = (plain + SPIKE_EXTRA) / plain.max(1.0);
    }
    pay(b, uid, row.ssid, row.ap_cost.into(), row.fat_cost.into()).then_some(p)
}

fn strike_all(b: &mut FlatBattleState, uid: usize, slot: usize, targets: &[usize]) -> Option<u8> {
    let p = paid(b, uid, slot)?;
    for &t in targets {
        if b.actors[uid].alive() && b.actors[t].alive_on_map() {
            execute_attack(b, uid, t, &p);
        }
    }
    Some(1)
}

/// Six blows dealt round among those still standing.
fn flurry(b: &mut FlatBattleState, uid: usize, slot: usize, near: &[usize]) -> Option<u8> {
    let p = paid(b, uid, slot)?;
    let mut left = near.to_vec();
    for i in 0..FLURRY_HITS {
        left.retain(|&t| b.actors[t].alive_on_map());
        if left.is_empty() || !b.actors[uid].alive() {
            break;
        }
        execute_attack(b, uid, left[i % left.len()], &p);
    }
    Some(1)
}

/// Whoever stands on the three tiles in a row that hold the most foes.
fn best_line(b: &FlatBattleState, uid: usize) -> Option<Vec<usize>> {
    let (from, side) = (b.actors[uid].tile, b.actors[uid].side);
    (0..6).filter_map(|dir| {
        let mut line = Vec::new();
        let mut tile = from;
        for _ in 0..SPIKE_TILES {
            tile = b.map.neighbors[tile as usize][dir];
            if tile < 0 {
                break;
            }
            if b.occ_actor[tile as usize] >= 0 && (b.map.levels[tile as usize] - b.map.levels[from as usize]).abs() <= 1 {
                line.push(b.occ_actor[tile as usize] as usize);
            }
        }
        let foes = line.iter().filter(|&&t| b.actors[t].side != side).count();
        let first_is_foe = line.first().is_some_and(|&t| b.actors[t].side != side && b.map.tile_dist(from, b.actors[t].tile) == 1);
        (first_is_foe && foes >= MIN_TARGETS && 2 * foes > line.len()).then_some((foes, line))
    }).max_by_key(|(foes, _)| *foes).map(|(_, line)| line)
}

/// The tile whose surroundings hold more foes, the engaged counting for more, than friends.
fn hurl_spot(b: &FlatBattleState, uid: usize, slot: usize) -> Option<i16> {
    let (here, side) = (b.actors[uid].tile, b.actors[uid].side);
    let (min, max) = b.actors[uid].slot_range_by_idx(slot, 2, 4);
    let worth = |center: i16| -> i32 {
        std::iter::once(center).chain(b.map.neighbors[center as usize])
            .filter(|&tile| tile >= 0 && b.occ_actor[tile as usize] >= 0)
            .map(|tile| {
                let t = &b.actors[b.occ_actor[tile as usize] as usize];
                if t.side == side { -3 } else { 2 + i32::from(zoc_count_at(b, tile, t.side) > 0) }
            }).sum()
    };
    foes_of(b, uid)
        .map(|foe| b.actors[foe].tile)
        .filter(|&tile| (min..=max).contains(&b.map.tile_dist(here, tile)))
        .map(|tile| (worth(tile), tile))
        .filter(|&(value, _)| value > 0)
        .max_by_key(|&(value, _)| value).map(|(_, tile)| tile)
}

fn hurl(b: &mut FlatBattleState, uid: usize, slot: usize, center: i16) -> Option<u8> {
    let target = b.occ_actor[center as usize];
    let p = paid(b, uid, slot)?;
    if target >= 0 {
        execute_attack(b, uid, target as usize, &p);
    }
    if b.actors[uid].alive() {
        corpse_lands(b, uid, center);
    }
    Some(1)
}
