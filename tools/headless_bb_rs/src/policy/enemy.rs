//! Scripted moves of enemies, and of allies the player does not steer, that the trained enemy model has no action for.
//!
//! A script goes before the model and takes the whole step. It copies the behavior the live AI follows for
//! one skill, and leaves everything else (marching, plain attacks, stances) to the ordinary policy.

mod archers;
mod beasts;
mod charges;
pub(crate) use charges::resume as resume_charge;
mod company;
mod crusaders;
mod cult;
mod footmen;
mod humans;
pub mod moves;
pub(super) mod riders;
mod rites;
mod rout;
mod strike;
pub(super) use strike::kill_share;
mod survey;

pub(super) fn charge_ready_after_recovery(b: &crate::state::FlatBattleState, uid: usize, extra_mount: i16) -> bool {
    survey::Outlook::of(b, uid, 0, extra_mount).ready
}
mod undead;

pub use undead::{
    barrow_to_open, best_flight, can_raise_in_peace, corpse_to_raise, fly_towards, open_barrow, vampires_wait, zombie_to_possess,
};
pub(crate) use humans::{
    aim, aimed_shot, blow_against, can_charge_to, has_blow_at_hand, is_scripted, land_charge, rules_stances, take_root, warcry_heard, whipped,
};

use crate::state::*;

pub(crate) use company::wall_is_idle;
pub(crate) use crusaders::rules_rites;
pub(crate) use footmen::{cavalry_weight, strike_by_worth, wall_is_pointless};

/// One scripted step with the codes of `step_actor_regime`; `None` leaves the step to the ordinary policy.
pub fn step_by_script(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if b.actors[uid].is_captive() {
        return Some(u8::from(super::execute_break_free_rs(b, uid)));
    }
    if b.actors[uid].mount.pending_charge.is_some() && resume_charge(b, uid) {
        return Some(1);
    }
    if b.actors[uid].front.has_actions && b.has_own_ai(uid) && !b.is_mirror {
        if let Some(code) = super::frontier_skills::step(b,uid) {return Some(code);}
        if let Some(code) = super::frontier_skills::position::step(b,uid) {return Some(code);}
        if let Some(code) = super::frontier_skills::finish(b,uid) {return Some(code);}
    }
    if b.actors[uid].flags & FL_IS_XBOW!=0 && b.has_own_ai(uid) && !b.is_mirror
        && b.actors[uid].alive_on_map() && archers::pinned_bolt(b,uid) {return Some(1);}
    if let Some(code) = super::flight::step_flyer(b, uid) {
        return Some(code);
    }
    let ridden = super::step_rider(b, uid);
    if ridden.is_some_and(|code| code != 0) {
        return ridden;
    }
    let a = &b.actors[uid];
    if !b.has_own_ai(uid) || b.is_mirror || !a.alive_on_map() || a.morale == MORALE_FLEEING || a.is_stunned() || a.is_sleeping() {
        return ridden;
    }
    // A rider whose own plan is done may still have an order to give.
    rout::step(b, uid)
        .or_else(|| company::step(b, uid))
        .or_else(|| footmen::step(b, uid))
        .or_else(|| beasts::step(b, uid))
        .or_else(|| cult::step(b, uid))
        .or_else(|| undead::step(b, uid))
        .or_else(|| humans::step(b, uid))
        .or_else(|| crusaders::step(b, uid))
        .or_else(|| archers::burn(b, uid))
        .or_else(|| company::advance(b, uid))
        .or(ridden)
}
