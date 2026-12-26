//! Line breaker, pummel and the holds of the grappling swordmaster.

use super::{blows, payable, wins_draw};
use crate::combat::{execute_attack, execute_attack_report_hit, on_non_free_skill_executed, AttackProfile};
use crate::policy::{
    can_be_moved, execute_line_breaker_rs, execute_sm_tackle_rs, find_knockback_dest, line_breaker_price, shove_and_follow, step_into,
};
use crate::state::*;

const LINE_BREAKER: f32 = 120.0;
const KNOCK_BACK: f32 = 150.0;
/// `BehaviorMult` of both behaviors for the swordmaster who grapples.
const GRAPPLER: f32 = 10.0;
/// Push through and tackle share one behavior.
const HALF: f32 = 0.5;

const WAYS: [u8; 4] = [SSID_LINE_BREAKER, SSID_PUMMEL, SSID_SM_TACKLE, SSID_KNOCK_BACK];

/// Whether this script decides on the skill; a shield's knock back is left to the model.
pub(super) fn is_shove(ssid: u8) -> bool {
    matches!(ssid, SSID_LINE_BREAKER | SSID_PUMMEL | SSID_SM_TACKLE)
}

pub(super) fn shove(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.is_rooted() || a.disarm_turns > 0 {
        return false;
    }
    let near = b.map.neighbors[a.tile as usize].into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0);
    let near: Vec<usize> = near.map(|t| b.occ_actor[t as usize] as usize).filter(|&o| can_be_shoved(b, uid, o)).collect();
    if near.is_empty() {
        return false;
    }
    let mut ways: Vec<(f32, u8, usize)> = Vec::new();
    for ssid in WAYS {
        if is_ready(a, ssid) {
            let scores = near.iter().filter_map(|&t| Some((score(b, uid, t, ssid)?, ssid, t)));
            ways.extend(scores.max_by(|x, y| x.0.total_cmp(&y.0)));
        }
    }
    let all: f32 = ways.iter().map(|w| w.0).sum();
    let attack = blows::best_attack(b, uid);
    if ways.is_empty() || !wins_draw(b, all, attack) {
        return false;
    }
    let mut left = b.rng.next_f32() * all;
    let drawn = ways.iter().find(|w| {
        left -= w.0;
        left < 0.0
    });
    let &(_, ssid, target) = drawn.unwrap_or(&ways[0]);
    match ssid {
        SSID_LINE_BREAKER if b.actors[uid].tac_abil_mask & TAC_SM_TACKLE == 0 => execute_line_breaker_rs(b, uid, target),
        SSID_SM_TACKLE => execute_sm_tackle_rs(b, uid, target),
        SSID_PUMMEL => pummel(b, uid, target),
        _ => push(b, uid, target, ssid),
    }
}

fn is_ready(a: &FlatActor, ssid: u8) -> bool {
    if ssid == SSID_LINE_BREAKER && a.perks2 & PERK2_ONSLAUGHT_TEMP_LB != 0 {
        let (ap, fat) = line_breaker_price(a);
        return a.ap >= ap && a.can_afford_skill_fat(fat);
    }
    payable(a, ssid).is_some() && (ssid != SSID_KNOCK_BACK || a.tac_abil_mask & TAC_SM_KICK != 0)
}

fn can_be_shoved(b: &FlatBattleState, uid: usize, target: usize) -> bool {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    !a.is_airborne() && !o.is_airborne() && o.side != a.side && o.alive_on_map() && can_be_moved(o)
        && (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= 1
}

fn score(b: &FlatBattleState, uid: usize, target: usize, ssid: u8) -> Option<f32> {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    let keen = if a.tac_abil_mask & TAC_SM_TACKLE != 0 { GRAPPLER } else { 1.0 };
    let dest = if ssid == SSID_SM_TACKLE { o.tile } else { find_knockback_dest(b, a.tile, o.tile) };
    let holds = a.is_2h() || a.flags & FL_HAS_SHIELD == 0;
    if dest < 0 || ssid == SSID_SM_TACKLE && (o.flags & FL_IMM_STUN != 0 || !holds) {
        return None;
    }
    if ssid == SSID_KNOCK_BACK {
        let stunned = if o.is_stunned() { 0.5 } else { 1.0 };
        let staggers = 1.25;
        return Some(KNOCK_BACK * keen * worth(b, uid, target) * o.hp_pct() * stunned * staggers);
    }
    let share = if keen > 1.0 { HALF } else { 1.0 };
    if a.has_skill_slot(SSID_WOLF_HOWL) {
        // `direwolf_champion_agent`: 12 to the 9 of an attack; `ai_bp_direwolf_escape`: 600 to its 130 times 9 with four around.
        let around = b.map.neighbors[a.tile as usize].into_iter().filter(|&n| n >= 0 && b.occ_actor[n as usize] >= 0);
        let foes = around.filter(|&n| b.actors[b.occ_actor[n as usize] as usize].side != a.side).count();
        let escape = if foes >= 4 { 600.0 / 9.0 } else { 0.0 };
        let score = LINE_BREAKER * 12.0 / 9.0 * reason(b, uid, target, dest).unwrap_or(0.0) + escape;
        return Some(score).filter(|&s| s > 0.0);
    }
    Some(LINE_BREAKER * keen * share * reason(b, uid, target, dest)?)
}

/// Why `ai_line_breaker` would take this man's place, as the factor of its score.
fn reason(b: &FlatBattleState, uid: usize, target: usize, dest: i16) -> Option<f32> {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    if o.is_ranged() {
        return None;
    }
    let level = |t: i16| b.map.levels[t as usize];
    let around = |t: i16| b.map.neighbors[t as usize].into_iter().filter(|&n| n >= 0 && b.occ_actor[n as usize] >= 0);
    let waiting = around(dest).map(|n| b.occ_actor[n as usize] as usize)
        .filter(|&i| i != uid && b.actors[i].side == a.side && b.actors[i].has_zoc() && (level(b.actors[i].tile) - level(dest)).abs() <= 1)
        .count();
    let own = worth(b, uid, target);
    let behind = around(o.tile).filter(|&n| b.map.tile_dist(a.tile, n) > 1).map(|n| b.occ_actor[n as usize] as usize)
        .filter(|&i| b.actors[i].side != a.side && b.actors[i].alive_on_map())
        .map(|i| worth(b, uid, i) * if b.actors[i].skills & SK_RALLY != 0 { 1.25 } else { 1.0 })
        .fold(0.0, f32::max);
    // Friends who would get at him are a reason only where they outnumber the enemies around by two.
    let facing = around(a.tile).map(|n| &b.actors[b.occ_actor[n as usize] as usize]).filter(|f| f.side != a.side && f.alive_on_map()).count();
    let mut mult = 1.0 + 0.1 * waiting as f32;
    let mut has_reason = waiting > facing + 1;
    if o.effects & EFF_RIPOSTE != 0 {
        (mult, has_reason) = (mult * 1.35, true);
    }
    if behind > own + 0.06 {
        (mult, has_reason) = (mult * (1.0 + behind - own), true);
    }
    if !has_reason {
        // For the higher ground alone.
        if level(o.tile) <= level(a.tile) {
            return None;
        }
        mult *= 0.75;
    }
    if o.effects & EFF_SHIELDWALL != 0 {
        mult *= 1.1;
    }
    if level(dest) > level(o.tile) {
        mult *= 0.5;
    }
    Some(mult)
}

fn worth(b: &FlatBattleState, uid: usize, target: usize) -> f32 {
    blows::value(b, uid, target, &AttackProfile::primary_of(&b.actors[uid]))
}

/// A full blow that takes the man's place, dead or alive.
fn pummel(b: &mut FlatBattleState, uid: usize, target: usize) -> bool {
    let a = &b.actors[uid];
    let Some(slot) = a.find_skill_slot_idx(SSID_PUMMEL) else { return false };
    let mut p = AttackProfile::from_secondary_slot(a, a.skill_slots[slot], a.slot_dmg_meta[slot], Some(slot));
    p.is_pummel = true;
    let place = b.actors[target].tile;
    let struck = execute_attack(b, uid, target, &p);
    if struck && !b.actors[target].alive() {
        step_into(b, uid, place);
    }
    struck
}

/// Push through and kick: they stagger, strike for free, and shove a man who was hit.
fn push(b: &mut FlatBattleState, uid: usize, target: usize, ssid: u8) -> bool {
    let Some(price) = payable(&b.actors[uid], ssid) else { return false };
    super::pay(b, uid, price);
    on_non_free_skill_executed(b, uid, price.0, false, false, false, false, false);
    b.stagger(target);
    let place = b.actors[target].tile;
    let mut p = AttackProfile::reaction_of(&b.actors[uid]);
    (p.ap_cost, p.fat_cost, p.fat_is_final) = (0, 0, true);
    let hit = execute_attack_report_hit(b, uid, target, &p).1;
    if hit && ssid == SSID_LINE_BREAKER {
        if b.actors[target].alive() {
            shove_and_follow(b, uid, target, true);
        } else {
            step_into(b, uid, place);
        }
    } else if hit && b.actors[target].alive() {
        shove_and_follow(b, uid, target, false);
    }
    true
}
