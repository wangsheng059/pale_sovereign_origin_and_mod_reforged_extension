//! The barbarians' drummer and beastmaster: `ai_boost_stamina` and `crack_the_whip`.

use super::ready;
use crate::combat::pay;
use crate::hex::zoc_count_at;
use crate::state::*;

const DRUM_RELIEF: i16 = 15;
/// `ai_boost_stamina` looks at allies this close who are at least this tired.
pub(super) const HEARING: i32 = 8;
const TIRED: i16 = 20;

/// `actives.drums_of_war`: 15 fatigue off every ally on the field and off the drummer.
pub(super) fn drum(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let (side, here) = (b.actors[uid].side, b.actors[uid].tile);
    let hears = |o: &FlatActor| o.side == side && o.alive_on_map() && o.uses_fatigue() && !o.talents.has(Talent::Drummed);
    let useful = ready(&b.actors[uid], slot) && b.actors[..b.n_actors].iter().enumerate().any(|(i, o)| {
        i != uid && hears(o) && o.fat > TIRED && o.morale != MORALE_FLEEING && b.map.tile_dist(here, o.tile) <= HEARING
    });
    if !useful || !pay(b, uid, SSID_DRUMS_OF_WAR, 6, 15) {
        return None;
    }
    for i in 0..b.n_actors {
        if hears(&b.actors[i]) && (i == uid || b.actors[i].fat > 0) {
            b.actors[i].shed_fatigue(DRUM_RELIEF);
            b.actors[i].talents.learn(Talent::Drummed);
        }
    }
    Some(1)
}

/// `actives.crack_the_whip`: the price of keeping the unholds in line, first thing every turn. What happens without it, a third of
/// them turning on everybody each turn, needs a third side, which a playout does not have.
pub(super) fn crack_whip(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let known = a.skill_slots[slot].flags;
    if a.has_used_skill() || known & SSLOT_FL_LIVE_CHECKED != 0 && known & SSLOT_FL_USABLE == 0 || !ready(a, slot) || zoc_count_at(b, a.tile, a.side) > 0
        || !b.actors[..b.n_actors].iter().any(|o| o.side == a.side && o.alive_on_map() && o.effects & EFF_UNHOLD_RACIAL != 0)
    {
        return None;
    }
    pay(b, uid, SSID_CRACK_THE_WHIP, 4, 10).then_some(1)
}
