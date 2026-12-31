//! What the voices of the dead do: `horrific_scream`, `horror` and `miasma`.

use super::morale::{check_mental, fails_mental_check};
use super::uc_cloud;
use crate::hex::zoc_count_at;
use crate::state::*;

const MIASMA_ROUNDS: u8 = 3;
/// `Const.AI.Behavior.RootNumAffectedPOW`: how much each further victim adds.
const CROWD: f32 = 1.1;

/// Somebody a mental attack can still shake.
pub(crate) fn can_be_scared(t: &FlatActor) -> bool {
    t.alive_on_map() && !t.is_undead() && t.morale != MORALE_IGNORE && t.morale != MORALE_FLEEING && !t.is_stunned()
}

/// Take the price of a skill from the unit, unless it cannot pay.
pub(crate) fn pay(b: &mut FlatBattleState, uid: usize, ssid: u8, ap: i16, fat: i16) -> bool {
    let (ap, fat) = b.actors[uid].slot_ap_fat(ssid, ap, fat);
    let a = &mut b.actors[uid];
    if a.ap < ap || !a.can_afford_skill_fat(fat) {
        return false;
    }
    a.ap -= ap;
    a.pay_action_fatigue(fat);
    a.used_skill = 1;
    true
}

/// `actives.horrific_scream`: four checks in a row.
pub(crate) fn scream(b: &mut FlatBattleState, uid: usize, target: usize) -> bool {
    let reach = b.actors[uid].slot_range(SSID_HORRIFIC_SCREAM, 1, 3).1;
    if target >= b.n_actors || !can_be_scared(&b.actors[target])
        || b.map.tile_dist(b.actors[uid].tile, b.actors[target].tile) > reach || !pay(b, uid, SSID_HORRIFIC_SCREAM, 6, 0)
    {
        return false;
    }
    if b.actors[uid].talents.has(Talent::GhostChampion) {
        champion_scream(b, uid);
        return true;
    }
    for _ in 0..4 {
        check_mental(b, target, -1, 0);
    }
    true
}

/// `actives.ph_champ_horrific_scream`: everybody around him, and an echo from each tile around him.
fn champion_scream(b: &mut FlatBattleState, uid: usize) {
    let (here, side) = (b.actors[uid].tile, b.actors[uid].side);
    let near = |b: &FlatBattleState, center: i16, t: usize| {
        let foe = &b.actors[t];
        foe.side != side && can_be_scared(foe) && b.map.tile_dist(center, foe.tile) == 1
    };
    for tile in b.map.neighbors[here as usize] {
        if tile < 0 {
            continue;
        }
        for t in 0..b.n_actors {
            if b.actors[t].tile == tile && near(b, here, t) {
                check_mental(b, t, -1, -3);
            }
        }
        for t in 0..b.n_actors {
            if near(b, tile, t) {
                check_mental(b, t, -1, -1);
            }
        }
    }
}

fn in_reach(b: &FlatBattleState, uid: usize, ssid: u8, reach: i32, center: i16) -> bool {
    center >= 0 && (center as usize) < b.map.n_tiles
        && b.map.tile_dist(b.actors[uid].tile, center) <= b.actors[uid].slot_range(ssid, 1, reach).1
}

/// `actives.horror`: the target tile and all around it lose heart, and who fails a second check loses a turn.
pub(crate) fn horrify(b: &mut FlatBattleState, uid: usize, center: i16) -> bool {
    if b.actors[uid].is_live_slot_root_unusable(SSID_HORROR) || !in_reach(b, uid, SSID_HORROR, 7, center) || !pay(b, uid, SSID_HORROR, 6, 0) {
        return false;
    }
    #[cfg(feature="decision-trace")]
    crate::policy::observation::mark(b,uid,None,"actives.horror",b.occ_actor[center as usize],center);
    let side = b.actors[uid].side;
    for t in 0..b.n_actors {
        let foe = &b.actors[t];
        if foe.side == side || !can_be_scared(foe) || b.map.tile_dist(center, foe.tile) > 1 {
            continue;
        }
        check_mental(b, t, -1, -15);
        if fails_mental_check(b, t, -5) && b.actors[t].flags & FL_IMM_STUN == 0 {
            b.stun(t, 1);
        }
    }
    true
}

/// `actives.miasma`: a cloud that hurts the living who end their turn in it.
pub(crate) fn raise_miasma(b: &mut FlatBattleState, uid: usize, center: i16) -> bool {
    if b.actors[uid].is_airborne() || b.actors[uid].is_live_slot_root_unusable(SSID_MIASMA) || !in_reach(b, uid, SSID_MIASMA, 8, center) || !pay(b, uid, SSID_MIASMA, 6, 0) {
        return false;
    }
    #[cfg(feature="decision-trace")]
    crate::policy::observation::mark(b,uid,None,"actives.miasma",b.occ_actor[center as usize],center);
    uc_cloud::spawn(b, center, MIASMA_ROUNDS, -1);
    true
}

/// `ai_attack_terror`: whom to scream at. The stout and healthy who still have heart to lose, and those who threaten.
pub(crate) fn scream_target(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    let (near, far) = a.slot_range(SSID_HORRIFIC_SCREAM, 1, 3);
    let worth = |t: usize| {
        let foe = &b.actors[t];
        let zoc = zoc_count_at(b, foe.tile, foe.side);
        let mut v = (120.0 - b.actor_effective_bravery(t)).max(1.0) * foe.hp_pct() * f32::from(foe.morale);
        if foe.effects & EFF_SPEARWALL != 0 { v *= 2.0; }
        if foe.effects & EFF_SHIELDWALL != 0 { v *= 1.5; }
        if foe.effects & EFF_RIPOSTE != 0 { v *= 1.5; }
        if zoc > 0 { v *= zoc as f32 * 1.2; }
        if b.map.tile_dist(a.tile, foe.tile) == 1 { v * 2.0 } else if zoc == 0 { v * 1.5 } else { v }
    };
    (0..b.n_actors)
        .filter(|&t| b.actors[t].side != a.side && can_be_scared(&b.actors[t]))
        .filter(|&t| (near..=far).contains(&b.map.tile_dist(a.tile, b.actors[t].tile)))
        .max_by(|&x, &y| worth(x).total_cmp(&worth(y)))
}

/// Where a skill that takes in a tile and its neighbours does the most, and how much.
#[derive(Copy, Clone, Debug, PartialEq)]
pub(crate) struct Spot {
    pub tile: i16,
    pub value: f32,
}

/// `selectBestTarget` of `ai_horror` and `ai_miasma`: `worth` gives the value of a unit at a distance.
fn best_spot(b: &FlatBattleState, uid: usize, reach: i32, worth: impl Fn(usize, f32) -> Option<f32>) -> Option<Spot> {
    let here = b.actors[uid].tile;
    let victims: Vec<(i16, f32)> = (0..b.n_actors)
        .filter(|&t| b.actors[t].side != b.actors[uid].side && b.actors[t].alive_on_map())
        .filter_map(|t| {
            if !b.tracks_foe(uid,t) || !b.can_pinpoint(uid,here,t) {return None;}
            let gap = b.map.tile_dist(here, b.actors[t].tile);
            (gap <= reach + 1).then(|| worth(t, (reach - gap) as f32)).flatten().map(|v| (b.actors[t].tile, v))
        })
        .collect();
    let mut best: Option<Spot> = None;
    for &(tile, _) in &victims {
        for center in std::iter::once(tile).chain(b.map.neighbors[tile as usize]) {
            if center < 0 || b.map.tile_dist(here, center) > reach {
                continue;
            }
            let (mut value, mut crowd) = (0.0, 1.0 / CROWD);
            for &(_, v) in victims.iter().filter(|(t, _)| b.map.tile_dist(center, *t) <= 1) {
                value += v;
                crowd *= CROWD;
            }
            value *= crowd;
            if best.is_none_or(|s| value > s.value) {
                best = Some(Spot { tile: center, value });
            }
        }
    }
    best
}

/// `ai_horror`.
pub(crate) fn horror_spot(b: &FlatBattleState, uid: usize) -> Option<Spot> {
    let reach = b.actors[uid].slot_range(SSID_HORROR, 1, 7).1;
    best_spot(b, uid, reach, |t, closeness| {
        let foe = &b.actors[t];
        if !can_be_scared(foe) {
            return None;
        }
        let strikes_me = b.map.tile_dist(foe.tile, b.actors[uid].tile) <= i32::from(foe.pri_max_r.max(1));
        let v = closeness + if strikes_me { 7.0 } else { 0.0 } + 2.0 * zoc_count_at(b, foe.tile, foe.side) as f32
            + if foe.morale == MORALE_BREAKING { 4.0 } else { 0.0 };
        let nerve = (b.actor_effective_bravery(t) * 0.01).min(1.0);
        Some(v * (1.0 - nerve) * if foe.is_turn_done == 0 { 1.25 } else { 1.0 })
    })
}

/// `ai_miasma`: tiles whose cloud still lasts gain nothing.
pub(crate) fn miasma_spot(b: &FlatBattleState, uid: usize) -> Option<Spot> {
    let reach = b.actors[uid].slot_range(SSID_MIASMA, 1, 8).1;
    best_spot(b, uid, reach, |t, closeness| {
        let foe = &b.actors[t];
        let left = b.miasma.iter().find(|c| c.0 == foe.tile).map_or(0, |c| c.1);
        if foe.is_undead() || foe.is_airborne() || left >= 2 {
            return None;
        }
        let v = closeness + 2.0 * zoc_count_at(b, foe.tile, foe.side) as f32
            + if foe.hp <= 10 { 4.0 } else { 0.0 }
            + if foe.is_stunned() || foe.is_rooted() { 4.0 } else { 0.0 };
        let free = foe.is_turn_done == 0 && foe.wait_spent == 0;
        Some(v * if left == 1 { 0.5 } else { 1.0 } * if free { 0.5 } else { 1.0 })
    })
}
