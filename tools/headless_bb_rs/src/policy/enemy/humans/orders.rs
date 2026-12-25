//! Officers: onslaught, hold steady, blitzkrieg and command, each when its own AI behavior would use it.

use super::{blows, wins_draw};
use crate::combat::{foreseen_hitchance, move_actor, AttackProfile};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::policy::{
    execute_company_order_rs, execute_hold_steady_rs, execute_officer_cmd_rs, OFF_SUB_COMMAND, ORD_SUB_BLITZKRIEG, ORD_SUB_ONSLAUGHT,
};
use crate::state::*;

const ORDER_RADIUS: i32 = 4;
/// `ai_rf_onslaught` and `ai_rf_hold_steady`: this many men must be hard pressed.
const MIN_PRESSED: usize = 3;
/// `ai_rf_command` weighs an ally's contacts and the foes within three tiles of him with vanilla's
/// `PossessUndeadZOCMult` and `PossessUndeadOpponentValue`.
const CONTACT_WEIGHT: f32 = 1.5;
const FOE_WEIGHT: f32 = 2.0;

/// `Const.AI.Behavior.Score`, less what the fatigue of the skill takes off.
const COMMAND: f32 = 230.0;
const BLITZKRIEG: f32 = 13.0;
const HEARTEN: f32 = 40.0;
/// A usual score of `ai_engage_melee` with the enemy a few steps away.
const ENGAGE: f32 = 400.0;

/// Whether an order of this score is given instead of a blow, or of walking on.
fn comes_first(b: &mut FlatBattleState, uid: usize, score: f32) -> bool {
    let other = blows::attack_scores(b, uid).map_or(ENGAGE, |(all, _)| all);
    wins_draw(b, score, other)
}

pub(super) fn give(b: &mut FlatBattleState, uid: usize) -> bool {
    hearten(b, uid) || blitz(b, uid) || command(b, uid)
}

fn ready(a: &FlatActor, ssid: u8) -> bool {
    super::payable(a, ssid).is_some()
}

/// Men of the officer's faction his voice reaches, himself included.
fn in_earshot(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = usize> + '_ {
    let a = &b.actors[uid];
    (0..b.n_actors).filter(move |&i| {
        let o = &b.actors[i];
        o.alive_on_map() && o.side == a.side && o.faction == a.faction && b.map.tile_dist(a.tile, o.tile) <= ORDER_RADIUS
    })
}

fn chance(b: &FlatBattleState, uid: usize, target: usize) -> i32 {
    foreseen_hitchance(b, uid, target, &AttackProfile::reaction_of(&b.actors[uid]))
}

/// Onslaught where the pressed men strike well enough, hold steady where they are struck much more easily.
fn hearten(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let (attack, hold) = (ready(a, SSID_RF_ONSLAUGHT), ready(a, SSID_HOLD_STEADY));
    if !attack && !hold {
        return false;
    }
    let (mut winning, mut losing) = ((0, 0), (0, 0));
    for i in in_earshot(b, uid) {
        let o = &b.actors[i];
        let contacts = zoc_count_at(b, o.tile, o.side);
        if contacts < 2 || !o.has_zoc() {
            continue;
        }
        let odds: Vec<(i32, i32)> = adjacent_foes(b, i).map(|foe| (chance(b, i, foe), chance(b, foe, i))).collect();
        if o.effects & EFF_ONSLAUGHT == 0 && odds.iter().any(|&(ours, theirs)| ours >= 20 && ours * 10 > theirs * 7) {
            winning = (winning.0 + 1, winning.1 + contacts);
        }
        if o.effects & EFF_HOLD_STEADY == 0 && odds.iter().any(|&(ours, theirs)| theirs >= 20 && ours * 10 < theirs * 7) {
            losing = (losing.0 + 1, losing.1 + contacts);
        }
    }
    let attack = attack && winning.0 >= MIN_PRESSED;
    let hold = hold && losing.0 >= MIN_PRESSED;
    if attack && (!hold || winning.1 >= losing.1) {
        comes_first(b, uid, HEARTEN * winning.1 as f32) && execute_company_order_rs(b, uid, ORD_SUB_ONSLAUGHT)
    } else {
        hold && comes_first(b, uid, HEARTEN * losing.1 as f32) && execute_hold_steady_rs(b, uid)
    }
}

fn adjacent_foes(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = usize> + '_ {
    let a = &b.actors[uid];
    b.map.neighbors[a.tile as usize].iter().filter_map(move |&t| {
        let foe = usize::try_from(if t < 0 { -1 } else { b.occ_actor[t as usize] }).ok()?;
        let e = &b.actors[foe];
        (e.side != a.side && e.has_zoc() && (b.map.levels[t as usize] - b.map.levels[a.tile as usize]).abs() <= 1).then_some(foe)
    })
}

/// Where the man will stand in the next turn order, once he has spent his points on attacks.
fn predicted_initiative(a: &FlatActor) -> f32 {
    let mut value = a.effective_initiative();
    if a.turn_started == 0 && a.is_turn_done == 0 {
        let blow = AttackProfile::reaction_of(a);
        if blow.ap_cost > 0 {
            value -= f32::from(blow.fat_cost * (a.dynamic_ap_max() / blow.ap_cost)) * a.fatigue_to_initiative();
        }
    }
    value
}

/// Blitzkrieg when four men, or three quarters of the company, have faster enemies within two tiles.
fn blitz(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if !ready(a, SSID_RF_BLITZKRIEG) {
        return false;
    }
    let foes: Vec<(i16, f32)> = b.actors[..b.n_actors].iter()
        .filter(|e| e.alive_on_map() && e.side != a.side && !e.is_stunned() && e.morale != MORALE_FLEEING)
        .map(|e| (e.tile, predicted_initiative(e)))
        .collect();
    let answered = b.actors[..b.n_actors].iter().any(|e| {
        e.alive() && e.side != a.side && e.effects & EFF_ADRENALINE != 0
            && e.has_skill_slot(SSID_RF_BLITZKRIEG) && e.tac_abil_mask & TAC_RF_BLITZKRIEG == 0
    });
    let late: Vec<usize> = in_earshot(b, uid).filter(|&i| {
        let o = &b.actors[i];
        i != uid && !o.is_stunned() && o.morale != MORALE_FLEEING && o.effects & EFF_ADRENALINE == 0
    }).map(|i| {
        let o = &b.actors[i];
        let own = predicted_initiative(o);
        foes.iter().filter(|&&(tile, speed)| speed > own && b.map.tile_dist(tile, o.tile) <= 2).count()
    }).filter(|&faster| faster > 0).collect();
    let company = b.actors[..b.n_actors].iter().filter(|o| o.alive_on_map() && o.side == a.side && o.faction == a.faction).count();
    let faster: usize = late.iter().sum();
    !answered && (late.len() >= 4 || !late.is_empty() && late.len() * 4 >= company * 3)
        && comes_first(b, uid, BLITZKRIEG * faster as f32) && execute_company_order_rs(b, uid, ORD_SUB_BLITZKRIEG)
}

/// Command from outside the melee: the man who gains most by acting before the next enemy.
fn command(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if !ready(a, SSID_RF_COMMAND) || zoc_count_at(b, a.tile, a.side) > 0 {
        return false;
    }
    let queue = &b.turn_queue[b.tq_head..b.tq_tail];
    let next_enemy = queue.iter().position(|&i| b.actors[usize::from(i)].alive() && b.actors[usize::from(i)].side != a.side).unwrap_or(0);
    let mut men: Vec<(f32, usize)> = queue[next_enemy..].iter()
        .map(|&i| usize::from(i))
        .filter_map(|i| Some((worth_of_command(b, uid, i)?, i)))
        .collect();
    men.sort_by(|x, y| y.0.total_cmp(&x.0));
    let (_, range) = a.slot_range(SSID_RF_COMMAND, 1, 3);
    let near = men.iter().find(|&&(_, i)| b.map.tile_dist(a.tile, b.actors[i].tile) <= range);
    if let Some(&(_, man)) = near {
        return comes_first(b, uid, COMMAND) && execute_officer_cmd_rs(b, uid, man, OFF_SUB_COMMAND);
    }
    men.first().is_some_and(|&(_, man)| walk_into_range(b, uid, man, range))
}

fn worth_of_command(b: &FlatBattleState, uid: usize, man: usize) -> Option<f32> {
    let (a, o) = (&b.actors[uid], &b.actors[man]);
    if man == uid || !o.alive_on_map() || o.side != a.side || o.faction != a.faction || o.non_combatant() || o.turn_started != 0
        || o.is_turn_done != 0 || o.is_stunned() || o.is_rooted() || o.morale == MORALE_FLEEING || o.effects & EFF_RF_COMMANDED != 0
    {
        return None;
    }
    let (mut near, mut engaged, mut closeness) = (0.0f32, 0.0f32, 0.0f32);
    for e in b.actors[..b.n_actors].iter().filter(|e| e.alive_on_map() && e.side != a.side && e.morale != MORALE_FLEEING) {
        let distance = b.map.tile_dist(e.tile, o.tile);
        if distance <= 3 {
            near += 1.0;
            closeness += 1.0 - (distance - 1) as f32 / 3.0;
            engaged += f32::from(zoc_count_at(b, e.tile, e.side) > 0);
        }
    }
    (near > 0.0).then(|| {
        let contacts = zoc_count_at(b, o.tile, o.side) as f32;
        let pressure = contacts * CONTACT_WEIGHT + closeness * (1.0 - engaged / near).max(0.5) * FOE_WEIGHT;
        pressure * (0.25 + 0.75 * o.hp_pct().max(0.33)) * (0.5 + f32::from(o.xp_val) * 0.005)
    })
}

/// Close enough to give the command this turn, without entering a zone of control.
fn walk_into_range(b: &mut FlatBattleState, uid: usize, man: usize, range: i32) -> bool {
    let a = &b.actors[uid];
    let (ap, fat) = a.slot_ap_fat(SSID_RF_COMMAND, 5, 20);
    let target = b.actors[man].tile;
    let grid = compute_reachable(b, uid, a.ap - ap);
    let best = grid.reachable[..grid.n_reach].iter().copied()
        .filter(|&t| t != a.tile && b.map.tile_dist(t, target) <= range && zoc_count_at(b, t, a.side) == 0)
        .filter(|&t| a.can_afford_skill_fat(fat + grid.best_fat[t as usize]))
        .min_by_key(|&t| (grid.best_ap[t as usize], grid.best_fat[t as usize]));
    best.is_some_and(|t| {
        let i = t as usize;
        move_actor(b, uid, t, grid.best_ap[i], grid.best_fat[i], grid.best_steps[i])
    })
}
