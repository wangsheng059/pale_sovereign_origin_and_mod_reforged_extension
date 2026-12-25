//! Human soldiers, outlaws, orcs and goblins.

mod blows;
mod orders;
mod sweeps;
mod weapons;

pub(crate) use blows::blow_against;

use crate::state::*;

const ORDERS: u8 = 1;
const SWEEPS: u8 = 2;

/// The script that knows what to do with a skill.
fn script_of(ssid: u8) -> u8 {
    match ssid {
        SSID_RF_ONSLAUGHT | SSID_HOLD_STEADY | SSID_RF_BLITZKRIEG | SSID_RF_COMMAND => ORDERS,
        _ if sweeps::is_area_attack(ssid) => SWEEPS,
        _ => 0,
    }
}

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.n_bag_weapons > 0 && weapons::change(b, uid) {
        return Some(1);
    }
    let a = &b.actors[uid];
    let slots = &a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)];
    let scripts = slots.iter().filter(|s| i16::from(s.ap_cost) <= a.ap).fold(0, |all, s| all | script_of(s.ssid));
    let acted = scripts & SWEEPS != 0 && sweeps::strike(b, uid) || scripts & ORDERS != 0 && orders::give(b, uid);
    acted.then_some(1)
}
