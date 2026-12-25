//! Undead, cultists and barbarians.

mod flight;

pub use flight::{best_flight, fly_towards, vampires_wait};

use crate::state::*;

/// The first skill with a script decides whose turn this is; most units have none.
pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    for slot in 0..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS) {
        match b.actors[uid].skill_slots[slot].ssid {
            SSID_UC_BLOOD_FLIGHT => return flight::step(b, uid, slot),
            _ => {}
        }
    }
    None
}

/// Whether the unit can pay for a skill now and the game does not call it unusable.
fn ready(a: &FlatActor, slot: usize) -> bool {
    let (ap, fat) = a.slot_ap_fat_by_idx(slot);
    a.ap >= ap && a.can_afford_skill_fat(fat) && !a.is_live_slot_idx_root_unusable(slot)
}

fn foes_of(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = usize> + Clone + '_ {
    let side = b.actors[uid].side;
    (0..b.n_actors).filter(move |&i| {
        let o = &b.actors[i];
        o.side != side && o.alive_on_map() && !o.non_combatant()
    })
}
