//! What fighters on foot do about riders of the other side: pull them down, brace a spearwall, and pick their blows
//! by what they are worth (`mounts_ai_tactics.nut`, `mounts_ai_strike.nut`).

use super::company;
use super::riders::{is_lethal, standing_score};
use super::strike::{best_blow, can_couch_a_charge, main_hand_skill, DAMAGE_VALUE};
use super::survey::{acts_before, is_bad_tile, is_held};
use crate::combat::{anti_cavalry, calc_hitchance, execute_attack, move_actor, AttackProfile};
use crate::hex::{compute_reachable, zoc_count_at, zoc_count_at_layer};
use crate::policy::cavalry::dismount_worth;
use crate::policy::{execute_candidate_rs, execute_rf_net_pull_rs, CandidateAction, MON_SERPENT_HOOK_KIND, REGIME_NO_FALLBACK};
use crate::state::*;

/// `AI.findBestUnhorseOption`.
const UNHORSE: f32 = 0.35;
const UNHORSE_HIT: i32 = 30;
/// `CandidateAction::kind` of a push, a spearwall and a hook.
const PUSH_KIND: u8 = 9;
const SPEARWALL_KIND: u8 = 35;
const HOOK_KIND: u8 = 37;

/// `AI.WallGuard`.
const GUARD_POLEARM: f32 = 0.35;
const GUARD_RANGED: f32 = 0.08;
const GUARD_OTHER: f32 = 0.04;
/// A wall worth less than this gives way to the ordinary policy. The live AI compares it with vanilla's encrypted
/// `ai_engage_melee`, so the bar is unmeasured; it lets three walls in a row wait for nobody.
const WALL_BAR: f32 = 0.50;

/// One of ours on foot, while the other side has riders.
fn faces_riders(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    b.has_own_ai(uid) && !b.is_mirror && !a.mount.is_cavalry() && !a.is_airborne()
        && b.actors[..b.n_actors].iter().any(|t| t.side != a.side && (t.mount.riding || (t.is_solo_flyer() && t.is_airborne())) && t.alive_on_map())
}

/// One of ours on foot where anybody has ridden to battle (`M.Battle.HasRiders`): he compares his blows himself.
fn beside_riders(b: &FlatBattleState, uid: usize) -> bool {
    b.has_own_ai(uid) && !b.is_mirror && !b.actors[uid].mount.is_cavalry() && !b.actors[uid].is_airborne() && !b.actors[uid].is_ranged()
        && b.actors[..b.n_actors].iter().any(|t| t.mount.riding)
}

/// Such a man's score for the blow at hand; nothing that scores less is considered then (`AI.resolvePick`).
pub(super) fn own_blow(b: &FlatBattleState, uid: usize) -> Option<f32> {
    if !beside_riders(b, uid) {
        return None;
    }
    best_blow(b, uid).map(|(blow, _)| 130.0 * standing_score(b, &blow))
}

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let wall = a.skills & SK_SPEARWALL != 0 && !a.is_ranged() && a.disarm_turns == 0;
    let pull = a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)]
        .iter().any(|s| can_unhorse(s.ssid));
    if !(wall || pull) || !faces_riders(b, uid) {
        return None;
    }
    if pull {
        if let Some(action) = unhorse(b, uid) { return Some(action); }
    }
    if wall { brace(b, uid) } else { None }
}

/// `AI.findBestStrikeOption` in place of a plain attack somebody else has decided on. False: he strikes as before.
pub(crate) fn strike_by_worth(b: &mut FlatBattleState, uid: usize) -> bool {
    if company::strike(b, uid) {
        return true;
    }
    if !beside_riders(b, uid) {
        return false;
    }
    let Some((blow, _)) = best_blow(b, uid) else { return false };
    execute_attack(b, uid, blow.target, &blow.profile)
}

/// `queryTargetValue` for a walker with a spear, polearm, long weapon, or anti-cavalry throwing weapon against cavalry.
pub(crate) fn cavalry_weight(b: &FlatBattleState, uid: usize, foe: usize, p: &AttackProfile) -> f32 {
    let (a, t) = (&b.actors[uid], &b.actors[foe]);
    if !b.has_own_ai(uid) || b.is_mirror || a.mount.is_cavalry() || !t.mount.is_cavalry() {
        return 1.0;
    }
    let (mult, polearm) = anti_cavalry(a, p);
    let weight = match mult {
        m if m >= 1.50 => 1.25,
        m if m >= 1.25 => 1.12,
        _ => 1.0,
    };
    weight * if polearm && t.mount.exposed { 1.15 } else { 1.0 }
}

fn can_unhorse(ssid: u8) -> bool {
    matches!(ssid, SSID_HOOK | SSID_REPEL | SSID_KNOCK_BACK | SSID_SERPENT_HOOK | SSID_RF_NET_PULL)
}

/// Pulls a rider off a mount that is nearly spent, when that beats a blow.
fn unhorse(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let shaky = |o: usize| {
        let (t, m) = (&b.actors[o], &b.actors[o].mount);
        t.side != a.side && t.alive_on_map() && a.same_layer(t) && m.is_solid()
            && (i32::from(m.dur) * 100 < i32::from(m.pull_threshold) * i32::from(m.dur_max) || m.dur <= m.pull_loss)
    };
    let weak: Vec<usize> = (0..b.n_actors).filter(|&o| shaky(o)).collect();
    if weak.is_empty() {
        return None;
    }
    let blow = best_blow(b, uid).map(|(x, _)| x);
    let bar = blow.as_ref().map_or(0.0, |x| standing_score(b, x));
    let mut best: Option<(f32, usize, usize)> = None;
    for i in 0..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS) {
        let ssid = a.skill_slots[i].ssid;
        if !can_unhorse(ssid)
            || a.is_live_slot_idx_root_unusable(i) || a.disarm_turns != 0 && ssid != SSID_KNOCK_BACK
        {
            continue;
        }
        let mut p = main_hand_skill(a, i);
        match ssid {
            SSID_HOOK => p.is_hook = true,
            SSID_REPEL => p.is_repel = true,
            _ => p.is_knockback = true,
        }
        if a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
            continue;
        }
        for &foe in &weak {
            if !super::strike::in_reach(b, a.tile, b.actors[foe].tile, &p)
                || blow.as_ref().is_some_and(|x| x.target == foe && is_lethal(b, x) && x.hurt.hit >= 0.60)
            {
                continue;
            }
            // The net and the serpent's coil never miss.
            let hit = if matches!(ssid, SSID_RF_NET_PULL | SSID_SERPENT_HOOK) { 100 } else { calc_hitchance(b, uid, foe, &p) };
            if hit < UNHORSE_HIT {
                continue;
            }
            let score = UNHORSE + dismount_worth(&b.actors[foe]) * DAMAGE_VALUE * hit as f32 * 0.01;
            if score > bar && best.is_none_or(|x| score > x.0) {
                best = Some((score, foe, i));
            }
        }
    }
    let (_, foe, i) = best?;
    let kind = match b.actors[uid].skill_slots[i].ssid {
        SSID_RF_NET_PULL => return execute_rf_net_pull_rs(b, uid, foe).then_some(1),
        SSID_HOOK => HOOK_KIND,
        SSID_SERPENT_HOOK => MON_SERPENT_HOOK_KIND,
        _ => PUSH_KIND,
    };
    let tile = b.actors[uid].tile;
    Some(execute_candidate_rs(b, uid, &CandidateAction::with_slot(kind, i as i8, tile, foe as i16, 0), REGIME_NO_FALLBACK))
}

/// `AI.collectWallThreats`: riders (or airborne solo divers) who can charge to about here before his next turn and mind a spearwall.
fn chargers(b: &FlatBattleState, uid: usize) -> Vec<usize> {
    let a = &b.actors[uid];
    (0..b.n_actors).filter(|&o| {
        let (t, m) = (&b.actors[o], &b.actors[o].mount);
        let can_ch = (can_couch_a_charge(t) && m.charge.flags & CHARGE_IGNORE_SPEARWALL == 0 && m.cooldown <= 1)
            || (t.is_solo_flyer() && t.is_airborne() && !t.is_ranged());
        let range = if t.is_solo_flyer() {
            if t.flight.has_wing_injury() { 3 } else { 4 }
        } else {
            i32::from(m.charge.range)
        };
        t.side != a.side && t.alive_on_map() && can_ch
            && t.morale != MORALE_FLEEING && !t.is_rooted()
            && zoc_count_at_layer(b, t.tile, t.side, t.is_airborne()) == 0
            && b.map.tile_dist(a.tile, t.tile) <= range + 3 && acts_before(b, o, uid)
    }).collect()
}

/// `AI.getStandingReach`.
fn standing_reach(a: &FlatActor) -> i32 {
    if a.is_ranged() { 1 } else { i32::from(a.wep_max_r).max(i32::from(a.pri_max_r)).max(1) }
}

/// A tile on the plane of regular hexagons.
fn plane(b: &FlatBattleState, tile: i16) -> (f32, f32) {
    let (x, y) = (i32::from(b.map.pos_x[tile as usize]), i32::from(b.map.pos_y[tile as usize]));
    let r = y - (x >> 1);
    (x as f32 * 1.5, 3f32.sqrt() * (r as f32 + x as f32 * 0.5))
}

/// `AI.isBehindAlly`: an ally within two tiles stands roughly between the two and is met first.
fn is_behind_ally(b: &FlatBattleState, uid: usize, tile: i16, foe: i16) -> bool {
    let (here, to) = (plane(b, tile), plane(b, foe));
    let (fx, fy) = (to.0 - here.0, to.1 - here.1);
    let far = b.map.tile_dist(tile, foe);
    allies(b, uid).any(|o| {
        let spot = b.actors[o].tile;
        if !(1..=2).contains(&b.map.tile_dist(spot, tile)) || b.map.tile_dist(spot, foe) >= far {
            return false;
        }
        let at = plane(b, spot);
        let (ax, ay) = (at.0 - here.0, at.1 - here.1);
        let along = ax * fx + ay * fy;
        // Within 45 degrees.
        along > 0.0 && along * along >= 0.49 * (ax * ax + ay * ay) * (fx * fx + fy * fy)
    })
}

/// Allies who are not running away.
fn allies(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = usize> + '_ {
    let side = b.actors[uid].side;
    (0..b.n_actors).filter(move |&o| {
        let a = &b.actors[o];
        o != uid && a.side == side && a.alive_on_map() && a.morale != MORALE_FLEEING
    })
}

/// `AI.isWallUseful`: the enemy has to step next to him, and meets nobody of ours before.
fn stops(b: &FlatBattleState, uid: usize, tile: i16, foe: usize) -> bool {
    let distance = b.map.tile_dist(tile, b.actors[foe].tile);
    distance >= 2 && distance > standing_reach(&b.actors[foe]) && !is_behind_ally(b, uid, tile, b.actors[foe].tile)
}

/// Someone a spearwall can cover.
struct Ward {
    tile: i16,
    pole: bool,
    weight: f32,
}

fn wards(b: &FlatBattleState, uid: usize, threats: &[usize]) -> Vec<Ward> {
    allies(b, uid).filter(|&o| {
        let a = &b.actors[o];
        !a.mount.riding && threats.iter().any(|&f| {
            b.map.tile_dist(a.tile, b.actors[f].tile) <= i32::from(b.actors[f].mount.charge.range) + 3
        })
    }).map(|o| {
        let a = &b.actors[o];
        let pole = !a.is_ranged() && standing_reach(a) >= 2;
        Ward { tile: a.tile, pole, weight: if pole { GUARD_POLEARM } else if a.is_ranged() { GUARD_RANGED } else { GUARD_OTHER } }
    }).collect()
}

#[derive(Copy, Clone)]
struct Spot {
    tile: i16,
    value: f32,
    guard: f32,
    poles: i32,
}

/// `AI.rateWallSpot`: how many riders a wall on this tile stops and whom it covers; `None` when it stops nobody.
fn rate(b: &FlatBattleState, uid: usize, tile: i16, threats: &[usize], wards: &[Ward]) -> Option<Spot> {
    let stopped = threats.iter().filter(|&&f| stops(b, uid, tile, f)).count();
    if stopped == 0 {
        return None;
    }
    let (mut guard, mut poles) = (0.0, 0);
    for w in wards {
        let gap = b.map.tile_dist(w.tile, tile);
        if !(1..=2).contains(&gap) {
            continue;
        }
        let share = threats.iter().map(|&f| {
            // How much nearer to the rider than the ward he stands.
            let lead = b.map.tile_dist(w.tile, b.actors[f].tile) - b.map.tile_dist(tile, b.actors[f].tile);
            match (gap, lead) {
                (1, 0..) => 1.0,
                (1, _) => 0.4,
                (_, 1..) => 0.6,
                _ => 0.0,
            }
        }).fold(0.0, f32::max);
        guard += w.weight * share;
        poles += i32::from(w.pole && share >= 0.6);
    }
    Some(Spot { tile, value: 0.95 + 0.20 * stopped.min(3) as f32 + guard.min(0.60), guard, poles })
}

/// `AI.findBestSpearwallOption` and `AI.findWallStep`.
fn brace(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.skills & SK_SPEARWALL == 0 || a.is_ranged() || a.disarm_turns != 0 {
        return None;
    }
    let threats = chargers(b, uid);
    if a.effects & EFF_SPEARWALL != 0 {
        // Walking off would lower the wall again.
        return (!threats.is_empty()).then_some(0);
    }
    let (ap, fatigue) = a.slot_ap_fat(SSID_SPEARWALL, 4, 30);
    if threats.is_empty() || a.ap < ap || !a.can_afford_skill_fat(fatigue) || a.is_live_slot_root_unusable(SSID_SPEARWALL)
        || zoc_count_at(b, a.tile, a.side) > 0
    {
        return None;
    }
    let swing = AttackProfile::reaction_of(a);
    let stride = i32::from((a.ap - swing.ap_cost).max(0) / 2) + swing.max_r;
    let foes: Vec<usize> = (0..b.n_actors).filter(|&o| {
        let t = &b.actors[o];
        t.side != a.side && t.alive_on_map() && !t.non_combatant() && t.morale != MORALE_FLEEING
    }).collect();
    // Whom he can stab this turn he does not wait for: a rider in contact cannot charge.
    if foes.iter().any(|&o| b.map.tile_dist(a.tile, b.actors[o].tile) <= stride) {
        return None;
    }
    let (spot, cost, fat, steps) = plan_wall(b, uid, &threats, ap, fatigue)?;
    let (tile, round) = (b.actors[uid].tile, b.round);
    if spot.tile != tile {
        return move_actor(b, uid, spot.tile, cost, fat, steps).then_some(1);
    }
    let joined = spot.guard < GUARD_RANGED
        && foes.iter().any(|&o| b.map.tile_dist(tile, b.actors[o].tile) <= 6 && is_held(b, o, uid));
    let m = &mut b.actors[uid].mount;
    let idle = if m.stage_round > 0 && m.stage_round + 1 == round { m.stage_count + 1 } else { 0 };
    if spot.value - if joined { 0.40 } else { 0.0 } - 0.25 * f32::from(idle.min(3)) < WALL_BAR {
        return None;
    }
    m.note_idle(round);
    Some(execute_candidate_rs(b, uid, &CandidateAction::new(SPEARWALL_KIND, tile, -1, 0), REGIME_NO_FALLBACK))
}

/// `AI.planWall`: the best tile for the wall within reach, or a tile beside a polearm who stands uncovered.
/// Returns the spot with the action points, fatigue and steps of the way there.
fn plan_wall(b: &FlatBattleState, uid: usize, threats: &[usize], ap: i16, fatigue: i16) -> Option<(Spot, i16, i16, i8)> {
    let a = &b.actors[uid];
    let wards = wards(b, uid, threats);
    let mut best = rate(b, uid, a.tile, threats, &wards).map(|s| (s, 0, 0, 0));
    let grid = compute_reachable(b, uid, a.ap);
    let spots = || grid.reachable[..grid.n_reach].iter().copied().filter(|&t| zoc_count_at(b, t, a.side) == 0 && !is_bad_tile(b, uid, t));
    let way = |t: i16| (grid.best_ap[t as usize], grid.best_fat[t as usize], grid.best_steps[t as usize]);
    let room = if a.uses_fatigue() { a.fat_max - a.fat - fatigue } else { i16::MAX };
    for tile in spots() {
        let (cost, fat, steps) = way(tile);
        if steps > 3 || cost > a.ap - ap || fat > room {
            continue;
        }
        let Some(mut spot) = rate(b, uid, tile, threats, &wards) else { continue };
        spot.value -= 0.06 + 0.02 * f32::from(cost);
        if best.as_ref().is_none_or(|x| spot.value > x.0.value) {
            best = Some((spot, cost, fat, steps));
        }
    }
    if best.as_ref().is_some_and(|x| x.0.poles > 0) || !wards.iter().any(|w| w.pole && b.map.tile_dist(w.tile, a.tile) <= 6) {
        return best;
    }
    // This turn he only gets there, but he still braces, and nobody is out in front alone.
    let mut beside: Option<(Spot, i16, i16, i8)> = None;
    for tile in spots() {
        let (cost, fat, steps) = way(tile);
        let Some(mut spot) = rate(b, uid, tile, threats, &wards).filter(|s| s.poles > 0 && steps <= 4) else { continue };
        spot.value -= 0.02 * f32::from(cost);
        if beside.as_ref().is_none_or(|x| spot.value > x.0.value) {
            beside = Some((spot, cost, fat, steps));
        }
    }
    beside
}

/// The hook on `ai_defend_spearwall`: against riders a wall is pointless where nobody has to step next to him, or
/// where only mounted archers are about.
pub(crate) fn wall_is_pointless(b: &FlatBattleState, uid: usize) -> bool {
    if !faces_riders(b, uid) {
        return false;
    }
    let a = &b.actors[uid];
    let (mut useful, mut comers, mut kited) = (false, false, false);
    for (o, t) in b.actors[..b.n_actors].iter().enumerate() {
        if t.side == a.side || !t.alive_on_map() || t.non_combatant() || t.morale == MORALE_FLEEING {
            continue;
        }
        if t.is_ranged() {
            kited |= t.mount.riding;
            continue;
        }
        comers |= b.map.tile_dist(a.tile, t.tile) <= 5;
        useful |= stops(b, uid, a.tile, o);
    }
    !useful || kited && !comers && chargers(b, uid).is_empty()
}
