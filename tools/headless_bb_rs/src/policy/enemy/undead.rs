//! Undead, cultists and barbarians.

mod barbarians;
mod corpses;
mod flight;
mod golem;
mod lich;
mod raisers;
pub(super) mod ranks;

pub use flight::{best_flight, fly_towards, vampires_wait};
pub use raisers::{barrow_to_open, can_raise_in_peace, corpse_to_raise, open_barrow, zombie_to_possess};

use crate::hex::zoc_count_at;
use crate::state::*;

/// Asks the script of each skill the unit has; most units have none.
pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    ranks::drop_unused_skills(&mut b.actors[uid]);
    for slot in 0..usize::from(b.actors[uid].n_skill_slots).min(MAX_SKILL_SLOTS) {
        let result = match b.actors[uid].skill_slots[slot].ssid {
            SSID_UC_BLOOD_FLIGHT => flight::step(b, uid, slot),
            SSID_RF_SANGUINE_CURSE => flight::curse(b, uid),
            SSID_HORRIFIC_SCREAM => flight::haunt(b, uid, slot),
            SSID_FLESH_FLURRY => golem::step(b, uid),
            SSID_EXPLODE => corpses::skull(b, uid, slot),
            SSID_BURST_CORPSE => corpses::explode(b, uid, slot),
            SSID_FLESH_PULL => corpses::pull(b, uid, slot),
            SSID_WITHER => corpses::wither(b, uid, slot),
            // The lich himself; his images only know the storm.
            SSID_LIGHTNING_STORM | SSID_FLYING_SKULLS | SSID_RAISE_ALL if b.actors[uid].hp_max > 1 => lich::step(b, uid),
            SSID_LIGHTNING_STORM => lich::storm(b, uid),
            SSID_RAISE_UNDEAD => raisers::raise(b, uid, slot),
            SSID_POSSESS_UNDEAD => raisers::possess(b, uid, slot),
            SSID_ANCESTRAL_SUMMONS => raisers::summon(b, uid, slot),
            SSID_DRUMS_OF_WAR => crate::policy::incantations::try_drum(b, uid).then_some(1),
            SSID_CRACK_THE_WHIP => barbarians::crack_whip(b, uid, slot),
            SSID_ROTATION => ranks::take_the_front(b, uid, slot),
            _ => None,
        };
        if result.is_some() {
            return result;
        }
    }
    stands_back(b, uid).then_some(0)
}

/// The fault finder has no behaviour that walks, and the drummer keeps out of a fight his side has joined. Both still
/// fight whoever reaches them.
fn stands_back(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let waits = a.has_skill_slot(SSID_FLESH_PULL) || a.has_skill_slot(SSID_DRUMS_OF_WAR) && b.actors[..b.n_actors].iter()
        .any(|o| o.side == a.side && o.alive_on_map() && b.map.tile_dist(a.tile, o.tile) <= crate::policy::incantations::DRUM_HEARING
            && zoc_count_at(b, o.tile, o.side) > 0);
    waits && zoc_count_at(b, a.tile, a.side) == 0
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
        o.side != side && o.alive_on_map() && !o.non_combatant() && b.tracks_foe(uid, i)
    })
}

fn can_strike(b: &FlatBattleState, from: i16, to: i16) -> bool {
    b.map.tile_dist(from, to) == 1 && (b.map.levels[from as usize] - b.map.levels[to as usize]).abs() <= 1
}
