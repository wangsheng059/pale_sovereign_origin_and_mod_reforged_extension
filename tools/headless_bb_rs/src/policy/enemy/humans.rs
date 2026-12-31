//! Human soldiers, outlaws, orcs and goblins.

mod adrenaline;
mod blows;
mod follow;
mod greenskins;
mod guard;
mod guards;
mod lunge;
mod mortar;
mod nets;
mod orders;
mod shoves;
mod bombs;
mod places;
mod shields;
mod slips;
mod stances;
mod steps;
mod sweeps;
mod wards;
mod weapons;

pub(super) use blows::attack_scores;
pub(crate) use blows::{aim, aimed_shot, blow_against, has_blow_at_hand};
pub(crate) use stances::rules_stances;
pub(crate) use greenskins::{can_charge_to, land_charge, take_root, warcry_heard, whipped};

use crate::state::*;

const ORDERS: u16 = 1;
const SWEEPS: u16 = 2;
const GREENSKINS: u16 = 4;
const SHOVES: u16 = 8;
const STEPS: u16 = 16;
const LUNGE: u16 = 32;
const SHIELDS: u16 = 64;
const PLACES: u16 = 128;
const GUARDS: u16 = 256;
const FOLLOW: u16 = 512;

/// `ConsiderBehaviorsCutoff`: the live AI draws among its behaviors by score, without those below this part of the best.
const CUTOFF: f32 = 0.25;

fn script_for(slot: &SkillSlot) -> u16 {
    if lunge::is_lunge(slot) { LUNGE } else { script_of(slot.ssid) }
}

/// The script that knows what to do with a skill.
fn script_of(ssid: u8) -> u16 {
    match ssid {
        SSID_RF_ONSLAUGHT | SSID_HOLD_STEADY | SSID_RF_BLITZKRIEG | SSID_RF_COMMAND => ORDERS,
        SSID_WARCRY | SSID_DRUMS_OF_WAR | SSID_CRACK_THE_WHIP | SSID_GOBLIN_WHIP | SSID_SHAMAN_ROOT | SSID_INSECTS => GREENSKINS,
        SSID_PASSING_STEP | SSID_GAIN_GROUND | SSID_COVER_ALLY | SSID_FOOTWORK => STEPS,
        SSID_SPLIT_SHIELD => SHIELDS,
        SSID_HOOK_SHIELD => SHIELDS,
        SSID_ROTATION => PLACES,
        SSID_RF_FOLLOW_UP => FOLLOW,
        SSID_RIPOSTE | SSID_RF_BEARDED_BLADE | SSID_RALLY => GUARDS,
        _ if sweeps::is_area_attack(ssid) => SWEEPS,
        _ if shoves::is_shove(ssid) => SHOVES,
        _ => 0,
    }
}

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if b.actors[uid].vip_uid >= 0 {
        if let Some(result) = guard::act(b, uid) {
            return Some(result);
        }
    }
    if let Some(result) = wards::act(b, uid) {
        return Some(result);
    }
    let a = &b.actors[uid];
    if a.skills & (SK_FIRE_MORTAR | SK_LOAD_MORTAR) != 0 {
        if let Some(result) = mortar::act(b, uid) {
            return Some(result);
        }
    }
    if nets::throw(b, uid) || blows::bite(b, uid) {
        return Some(1);
    }
    if b.actors[uid].bombs_up_sleeve > 0 && bombs::take(b, uid) {
        return Some(1);
    }
    let a = &b.actors[uid];
    if a.n_bag_weapons > 0 && weapons::change(b, uid) {
        return Some(1);
    }
    // Read the current loadout after the equipment branch. The flags do not
    // survive a step and do not suppress actions lent by effects in special().
    let a = &b.actors[uid];
    let mut options = 0;
    for slot in &a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)] {
        options |= match slot.ssid {
            SSID_ROTATION => PLACES,
            SSID_SPLIT_SHIELD | SSID_HOOK_SHIELD => SHIELDS,
            _ => 0,
        };
    }
    if options & PLACES != 0 && places::change(b, uid)
        || blows::throw(b, uid)
        || options & SHIELDS != 0 && (shields::split(b, uid) || shields::hook(b, uid))
        || b.actors[uid].disarm_turns > 0 && blows::punch(b, uid)
    {
        return Some(1);
    }
    if let Some(result) = stances::act(b, uid).or_else(|| adrenaline::act(b, uid)) {
        return Some(result);
    }
    special(b, uid).then_some(1)
}

/// A rider's duty to his charge or to the archers of his side comes before his own plans.
pub(super) fn stand_guard(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if b.actors[uid].vip_uid >= 0 {
        if let Some(result) = guard::act(b, uid) {
            return Some(result);
        }
    }
    wards::act(b, uid)
}

pub(super) fn cast(b: &mut FlatBattleState, uid: usize) -> bool {
    greenskins::act(b, uid)
}

/// Two enemies struck at once make a sweep worth this much.
const SWEEP: f32 = 400.0;

/// What takes the place of a rider's own plan of this score (`AI.resolvePick`). `blows`: he is about to strike, and then
/// every attack that his plan has not compared goes first if it scores more (`AI.settleStrike`).
pub(super) fn instead_of(b: &mut FlatBattleState, uid: usize, own: f32, blows: bool) -> bool {
    if (blows || own < SWEEP && wins_draw(b, SWEEP, own)) && sweeps::strike(b, uid) || blows && blows::rival(b, uid) {
        return true;
    }
    b.actors[uid].skill_slots.iter().any(lunge::is_lunge) && lunge::from_saddle(b, uid, own) || steps::from_saddle(b, uid, own)
}

/// What a rider does with his weapon and his feet as he would on the ground, before an ordinary blow.
pub(super) fn from_saddle(b: &mut FlatBattleState, uid: usize) -> bool {
    places::change(b, uid) || shields::split(b, uid) || shields::hook(b, uid) || special(b, uid)
}

fn special(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let slots = &a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)];
    let lent = if a.perks2 & PERK2_ONSLAUGHT_TEMP_LB != 0 { SHOVES } else { 0 }
        | if a.move_under_cover_ready != 0 { STEPS } else { 0 };
    let scripts = slots.iter().filter(|s| i16::from(s.ap_cost) <= a.ap).fold(lent, |all, s| all | script_for(s));
    scripts & SWEEPS != 0 && sweeps::strike(b, uid)
        || scripts & FOLLOW != 0 && follow::act(b, uid)
        || scripts & ORDERS != 0 && orders::give(b, uid)
        || scripts & GREENSKINS != 0 && greenskins::act(b, uid)
        || scripts & SHOVES != 0 && shoves::shove(b, uid)
        || scripts & STEPS != 0 && (if b.actors[uid].mount.riding { steps::cover(b, uid) } else { steps::act(b, uid) })
        || scripts & GUARDS != 0 && guards::act(b, uid)
        || scripts & LUNGE != 0 && !b.actors[uid].mount.riding && lunge::act(b, uid)
}

/// Whether a script here decides when the unit uses this skill, so that the model must not.
pub(crate) fn is_scripted(b: &FlatBattleState, a: &FlatActor, ssid: u8) -> bool {
    (a.side == 1 || a.effects2 & EFF2_NON_PLAYER_CTRL != 0) && !b.is_mirror && script_of(ssid) != 0 && a.has_skill_slot(ssid)
}

/// Action points and fatigue of a skill the unit can use right now.
fn payable(a: &FlatActor, ssid: u8) -> Option<(i16, i16)> {
    let slot = a.find_skill_slot_idx(ssid)?;
    let (ap, fat) = a.blow_cost(slot);
    (!a.is_live_slot_idx_root_unusable(slot) && a.ap >= ap && a.can_afford_skill_fat(fat)).then_some((ap, fat))
}

fn pay(b: &mut FlatBattleState, uid: usize, (ap, fat): (i16, i16)) {
    let a = &mut b.actors[uid];
    a.ap -= ap;
    a.pay_action_fatigue(fat);
    a.used_skill = 1;
}

/// Whether a behavior of this score is picked over another one.
pub(super) fn wins_draw(b: &mut FlatBattleState, score: f32, other: f32) -> bool {
    if score < other * CUTOFF {
        return false;
    }
    other < score * CUTOFF || b.rng.next_f32() * (score + other) < score
}
