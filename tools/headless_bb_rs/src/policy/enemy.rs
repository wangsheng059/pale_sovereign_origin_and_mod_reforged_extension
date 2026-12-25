//! Scripted moves of enemies that the trained enemy model has no action for.
//!
//! A script goes before the model and takes the whole step. It copies the behavior the live AI follows for
//! one skill, and leaves everything else (marching, plain attacks, stances) to the ordinary policy.

mod beasts;
mod crusaders;
mod humans;
mod undead;

pub(crate) use humans::{aimed_shot, any_blow_against, blow_against, can_charge_to, is_scripted, land_charge, take_root, warcry_heard, whipped};

use crate::state::*;

/// One scripted step with the codes of `step_actor_regime`; `None` leaves the step to the ordinary policy.
pub fn step_by_script(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if let Some(result) = super::step_rider(b, uid) {
        return Some(result);
    }
    let a = &b.actors[uid];
    if a.side != 1 || b.is_mirror || !a.alive_on_map() || a.morale == MORALE_FLEEING || a.is_stunned() || a.is_sleeping() {
        return None;
    }
    beasts::step(b, uid)
        .or_else(|| undead::step(b, uid))
        .or_else(|| humans::step(b, uid))
        .or_else(|| crusaders::step(b, uid))
}
