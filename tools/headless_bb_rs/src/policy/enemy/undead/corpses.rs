//! Cultists and skulls: `ai_explode_corpse`, `flesh_pull` and the skull that lives to explode. `ai_wither` too.

use super::{can_strike, foes_of, ready};
use crate::combat::{blow_up, burst_corpse, held_in_saddle, move_actor, pay, settle_push};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

/// `PullRange` of `actives.flesh_pull`.
const PULL_RANGE: i32 = 3;

/// Fly next to the closest foe and explode there.
pub(super) fn skull(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let here = b.actors[uid].tile;
    if foes_of(b, uid).any(|foe| can_strike(b, here, b.actors[foe].tile)) {
        if !ready(&b.actors[uid], slot) {
            return Some(0);
        }
        blow_up(b, uid);
        return Some(1);
    }
    // One flight a turn: it does not use up what is left when it falls short.
    if b.actors[uid].tiles_moved > 0 {
        return Some(0);
    }
    let grid = compute_reachable(b, uid, b.actors[uid].ap);
    let gap = |tile: i16| foes_of(b, uid).map(|foe| {
        let there = b.actors[foe].tile;
        b.map.tile_dist(tile, there) + i32::from((b.map.levels[tile as usize] - b.map.levels[there as usize]).abs() > 1)
    }).min().unwrap_or(99);
    let tile = grid.reachable[..grid.n_reach].iter().copied().min_by_key(|&t| (gap(t), grid.best_ap[t as usize]))
        .filter(|&t| gap(t) < gap(here));
    let Some(t) = tile else { return Some(0) };
    let i = t as usize;
    Some(u8::from(move_actor(b, uid, t, grid.best_ap[i], grid.best_fat[i], grid.best_steps[i])))
}

/// What an explosion on `tile` is worth: foes count for two, friends one against.
fn blast_value(b: &FlatBattleState, uid: usize, tile: i16) -> i32 {
    std::iter::once(tile).chain(b.map.neighbors[tile as usize])
        .filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0)
        .map(|t| {
            let hit = b.occ_actor[t as usize] as usize;
            if hit == uid { -500 } else if b.actors[hit].side == b.actors[uid].side { -5 } else { 10 }
        }).sum()
}

fn corpses(b: &FlatBattleState) -> impl Iterator<Item = i16> + '_ {
    (0..b.map.n_tiles).filter(|&t| b.corpse_tile[t] & CORPSE_PRESENT != 0).map(|t| t as i16)
}

/// Blow up the corpse amid the most foes, unless engaged.
pub(super) fn explode(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !ready(a, slot) || zoc_count_at(b, a.tile, a.side) > 0 {
        return None;
    }
    let (min, max) = a.slot_range_by_idx(slot, 1, 99);
    let (value, tile) = corpses(b)
        .filter(|&t| (min..=max).contains(&b.map.tile_dist(a.tile, t)))
        .map(|t| (blast_value(b, uid, t), t))
        .max_by_key(|&(value, _)| value)?;
    if value <= 0 || !pay(b, uid, SSID_BURST_CORPSE, 8, 10) {
        return None;
    }
    burst_corpse(b, uid, tile);
    Some(1)
}

/// `actives.flesh_pull`: drag a foe to a corpse or a flesh golem of one's own. The behaviour behind it
/// (`ai_defend_knock_back`) is decompiled beyond recognition: here it takes the free man it can bring next to most
/// enemies of his, or into the blast of a corpse.
pub(super) fn pull(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    if !ready(&b.actors[uid], slot) {
        return None;
    }
    let side = b.actors[uid].side;
    let count = |around: i16, but: usize, own: bool| b.map.neighbors[around as usize].iter()
        .filter(|&&n| n >= 0 && b.occ_actor[n as usize] >= 0 && b.occ_actor[n as usize] as usize != but)
        .filter(|&&n| (b.actors[b.occ_actor[n as usize] as usize].side == side) == own).count() as i32;
    let anchors: Vec<(i16, bool)> = corpses(b).map(|t| (t, true))
        .chain(b.actors[..b.n_actors].iter().filter(|o| o.side == side && o.alive_on_map() && o.talents.has(Talent::FleshGolem))
            .map(|o| (o.tile, false)))
        .collect();
    let spots: Vec<(i16, i16, bool)> = anchors.iter()
        .flat_map(|&(at, corpse)| std::iter::once(at).chain(b.map.neighbors[at as usize]).map(move |t| (t, at, corpse)))
        .filter(|&(t, ..)| t >= 0 && b.occ_actor[t as usize] < 0 && b.map.static_blocked[t as usize] == 0)
        .collect();
    let mut best: Option<(i32, usize, i16)> = None;
    for foe in foes_of(b, uid) {
        let t = &b.actors[foe];
        if t.flags & FL_IMM_KB != 0 || t.is_rooted() || t.morale == MORALE_FLEEING {
            continue;
        }
        let bound = zoc_count_at(b, t.tile, t.side) as i32;
        for &(spot, anchor, corpse) in &spots {
            if b.map.tile_dist(spot, t.tile) > PULL_RANGE {
                continue;
            }
            let blast = if corpse && b.map.tile_dist(anchor, t.tile) > 1 { 1 + count(anchor, foe, false) } else { 0 };
            let value = 3 * (count(spot, foe, true) - bound) + blast;
            if value > 0 && best.is_none_or(|(v, ..)| value > v) {
                best = Some((value, foe, spot));
            }
        }
    }
    let (_, foe, spot) = best?;
    if !pay(b, uid, SSID_FLESH_PULL, 6, 20) {
        return None;
    }
    if !held_in_saddle(b, foe) {
        b.occ_actor[b.actors[foe].tile as usize] = -1;
        b.occ_actor[spot as usize] = foe as i16;
        b.actors[foe].tile = spot;
    }
    b.actors[foe].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.stagger(foe);
    b.refresh_dynamic_auras();
    settle_push(b, foe);
    Some(1)
}

/// `ai_wither`: the most skilled foe, rather one who is engaged or close to one's own side.
pub(super) fn wither(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !ready(a, slot) {
        return None;
    }
    let (min, max) = a.slot_range_by_idx(slot, 1, 7);
    let worth = |t: usize| {
        let foe = &b.actors[t];
        let close: i32 = b.actors[..b.n_actors].iter().filter(|o| o.side == a.side && o.alive_on_map())
            .map(|o| (5 - b.map.tile_dist(o.tile, foe.tile)).max(0)).sum();
        let skill = f32::from(foe.msk) + f32::from(foe.rsk) + f32::from(foe.mdef) + f32::from(foe.rdef) + close as f32;
        skill * 1.1f32.powi(zoc_count_at(b, foe.tile, foe.side) as i32) * foe.effective_tgt_attr()
            * if foe.withered_turns == 1 { 0.25 } else { 1.0 }
    };
    let target = foes_of(b, uid)
        .filter(|&t| b.actors[t].withered_turns < 2 && b.actors[t].morale != MORALE_FLEEING)
        .filter(|&t| (min..=max).contains(&b.map.tile_dist(a.tile, b.actors[t].tile)))
        .max_by(|&x, &y| worth(x).total_cmp(&worth(y)))?;
    if !pay(b, uid, SSID_WITHER, 3, 0) {
        return None;
    }
    if !b.resists_status(target, true) {
        b.actors[target].wither();
    }
    Some(1)
}
