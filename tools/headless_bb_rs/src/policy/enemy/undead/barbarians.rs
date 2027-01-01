//! The barbarians' drummer and beastmaster: `ai_boost_stamina` and `crack_the_whip`.

use super::ready;
use crate::combat::pay;
use crate::hex::zoc_count_at;
use crate::state::*;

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
