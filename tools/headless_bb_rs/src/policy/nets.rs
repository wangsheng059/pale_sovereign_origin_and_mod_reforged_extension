//! Use the same hand, layer and resource checks in candidate generation and execution.
use super::{control::apply_angler_net_6ap_if_eligible, CandidateAction};
use crate::{combat::*, hex::has_los_actors, state::*};

#[derive(Copy, Clone)]
pub(super) struct Throw {
    slot: Option<usize>,
    hand: bool,
    swap: i16,
    ap: i16,
    fat: i16,
    min: i32,
    max: i32,
}

pub(super) fn quote(a: &FlatActor, requested: i8) -> Option<Throw> {
    if !a.alive_on_map()
        || a.is_stunned()
        || a.is_rider_stunned_aloft()
        || a.is_sleeping()
        || a.is_captive()
        || a.is_swallowed()
        || a.kingfisher_trapped_uid >= 0
    {
        return None;
    }
    let slot = if requested >= 0 {
        let i = requested as usize;
        if i >= usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)
            || a.skill_slots[i].ssid != SSID_THROW_NET
        {
            return None;
        }
        Some(i)
    } else {
        a.find_skill_slot_idx(SSID_THROW_NET)
    };
    let hand = slot.is_some() || a.skills & SK_THROW_NET != 0;
    let r = if a.perks2 & PERK2_ANGLER != 0 { 3 } else { 2 };
    let q = if let Some(i) = slot {
        if a.is_live_slot_idx_root_unusable(i) {
            return None;
        }
        let (ap, fat) = a.slot_ap_fat_by_idx(i);
        let (min, max) = a.slot_range_by_idx(i, 1, r);
        Throw {
            slot,
            hand,
            swap: 0,
            ap,
            fat,
            min,
            max,
        }
    } else if hand {
        if a.flags2 & FL2_LIVE_SKILLS != 0 {
            return None;
        }
        let (ap, fat) = a.slot_ap_fat(
            SSID_THROW_NET,
            5,
            if a.perks & PERK_MAST_THROWING != 0 {
                19
            } else {
                25
            },
        );
        Throw {
            slot,
            hand,
            swap: 0,
            ap,
            fat,
            min: 1,
            max: r,
        }
    } else {
        if a.flags & FL_BAG_NET == 0
            || a.has_shield()
            || (a.is_2h() && a.perks & PERK_QUICK_HANDS == 0 && a.bag_net_cost[0] < 0)
        {
            return None;
        }
        let (swap, ap, fat) = a.bag_net_ap_fat();
        Throw {
            slot,
            hand,
            swap,
            ap,
            fat,
            min: 1,
            max: r,
        }
    };
    (q.ap >= 0 && q.swap >= 0 && a.ap >= q.swap + q.ap && a.can_afford_skill_fat(q.fat))
        .then_some(q)
}

impl Throw {
    pub(super) fn valid(&self, b: &FlatBattleState, uid: usize, ti: usize) -> bool {
        if ti >= b.n_actors {
            return false;
        }
        let (a, t) = (&b.actors[uid], &b.actors[ti]);
        if a.side == t.side
            || t.non_combatant()
            || !can_net_target(t)
            || !b.can_pinpoint(uid, a.tile, ti)
            || !(self.min..=self.max).contains(&b.map.tile_dist(a.tile, t.tile))
        {
            return false;
        }
        let limit = if a.is_airborne() || t.is_airborne() {
            2
        } else {
            1
        };
        (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() <= limit
            && (!self.hand || b.is_root_skill_target_ok(uid, self.slot, SSID_THROW_NET, ti))
            && (!t.is_airborne() || has_los_actors(b, uid, a.tile, ti, t.tile))
    }

    pub(super) fn pay(&self, b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
        if !self.valid(b, uid, ti) {
            return false;
        }
        let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
        #[cfg(feature = "decision-trace")]
        super::observation::mark(
            b,
            uid,
            self.slot,
            "actives.throw_net",
            ti as i16,
            b.actors[ti].tile,
        );
        let a = &mut b.actors[uid];
        if !self.hand {
            if self.swap == 0 {
                consume_free_item_swap(a, false, false);
            }
            a.sim_swapped_in_turn = 1;
            a.deep_cuts_target_uid = -1;
            a.bag_nets = a.bag_nets.saturating_sub(1);
            if a.bag_nets == 0 {
                a.flags &= !FL_BAG_NET;
            }
        }
        a.ap -= self.swap + self.ap;
        a.spend_skill_fat(self.fat);
        a.used_skill = 1;
        a.effects2 |= EFF2_STEADY_BRACE_BROKEN;
        if self.hand {
            a.let_go_of_net();
            a.lose_offhand();
        }
        if resolve_net_or_web_hit(b, uid, ti, false) && b.actors[ti].alive() {
            apply_angler_net_6ap_if_eligible(b, uid, ti, d);
        }
        consume_offhand_training_if_active(b, uid);
        on_non_free_skill_executed(b, uid, self.ap, false, false, false, false, false);
        true
    }
}

pub(super) fn execute(b: &mut FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    quote(&b.actors[uid], c.slot_idx).is_some_and(|q| q.pay(b, uid, c.target_uid as usize))
}

// Bat riders evaluate a held net before spending the same AP on a mount attack.
pub(super) fn intercept(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if !a.mount.riding || a.skills & SK_THROW_NET == 0 {
        return false;
    }
    let Some(q) = quote(a, -1) else {
        return false;
    };
    let mut best = None;
    for i in 0..b.n_actors {
        let t = &b.actors[i];
        if t.morale == MORALE_FLEEING || !q.valid(b, uid, i) {
            continue;
        }
        let air = t.is_airborne();
        let ready = t.is_turn_done == 0 && !t.is_stunned();
        if !air && (t.hp <= 16 || !ready || !t.mount.riding || !can_charge(b, i, false)) {
            continue;
        }
        let chance = net_hitchance_vs_airborne(b, uid, i);
        if chance < 20 {
            continue;
        }
        let score = chance
            * (if air {
                195 + 38 * i32::from(a.flight.giant_bat())
                    + 35 * i32::from(t.flight.marked_target_uid >= 0)
            } else {
                128
            } + 37 * i32::from(ready));
        if best.is_none_or(|(old, _)| score > old) {
            best = Some((score, i));
        }
    }
    best.is_some_and(|(_, ti)| q.pay(b, uid, ti))
}
