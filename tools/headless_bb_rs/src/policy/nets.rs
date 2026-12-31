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

/// Score an equipped net at the player's frontline priority, after immediate
/// rescues. Spare inventory and native enemy agents follow their own rules.
pub(super) fn equipped_frontline(b: &mut FlatBattleState, uid: usize, foes: &[usize]) -> bool {
    let a = &b.actors[uid];
    if b.has_own_ai(uid)
        || b.is_mirror
        || a.enemy_reply
        || a.mount.riding
        || a.is_airborne()
        || !b
            .auto_equipped_net
            .unwrap_or(a.elem.enabled() && b.smart_mentor != Some(false))
    {
        return false;
    }
    let Some(q) = quote(a, -1).filter(|q| q.hand) else {
        return false;
    };
    let mut best: Option<(f32, usize)> = None;
    for &i in foes {
        let t = &b.actors[i];
        if !q.valid(b, uid, i) || t.is_stunned() || t.morale == MORALE_FLEEING {
            continue;
        }
        let elite = t.flags & (FL_HVT_ELITE | FL_HVT_CASTER) != 0
            || t.effects & EFF_CHAMPION != 0
            || t.flags2 & FL2_IS_ORC_BERSERKER != 0
            || t.weaken_duelist
            || t.hp_max >= 130;
        if t.hp <= 22 && !elite {
            continue;
        }
        let can_act = t.is_turn_done == 0 && t.ap >= 4;
        let urgent = can_act
            && b.turn_queue[b.tq_head..b.tq_tail]
                .iter()
                .take(4)
                .any(|&u| u as usize == i);
        let air = t.is_airborne();
        let odds = net_hitchance_vs_airborne(b, uid, i);
        if odds < 20 {
            continue;
        }
        let charge = (t.mount.riding || t.is_solo_flyer())
            && can_act
            && can_charge(b, i, false)
            && best_charge(b, i, uid, false).is_some();
        let mut factor = 1.0f32;
        if air || t.mount.riding {
            if !can_act {
                factor = 0.60;
            }
            if charge {
                factor += 0.35;
            }
            if air {
                let fall = full_crash_fall_base(t);
                let share = if t.mount.riding { fall / 2 } else { fall };
                if i32::from(t.hp) <= share {
                    factor += 0.72;
                }
                if t.mount.riding && i32::from(t.mount.dur) <= share {
                    factor += 0.50;
                }
                if can_act && t.flight.marked_target_uid >= 0 {
                    factor += 0.20;
                }
                if can_act && t.skills & SK_THROW_NET != 0 && quote(t, -1).is_some() {
                    factor += 0.24;
                }
                if factor < 1.30 && odds < 28 {
                    continue;
                }
                factor = factor.min(1.95) * odds as f32 * if charge { 0.018 } else { 0.014 };
            }
        }
        let adj = crate::hex::actor_zoc_count_at(b, i, t.tile);
        let surround = if t.perks & PERK_UNDERDOG != 0 {
            0
        } else {
            (adj - 1).max(0) * 5
        };
        let mut near_chief = false;
        let mut min_hit = 95;
        let mut max_hit = 0;
        let mut follow = false;
        let mut exposed = false;
        let mdef = t.effective_mdef(0);
        let offense = if t.is_ranged() {
            t.effective_rsk()
        } else {
            t.effective_msk()
        };
        for (j, u) in b.actors[..b.n_actors].iter().enumerate() {
            if u.side != a.side || !u.alive_on_map() || u.non_combatant() {
                continue;
            }
            let d = b.map.tile_dist(u.tile, t.tile);
            let caster = u.is_chief() || u.flags & FL_HVT_CASTER != 0;
            near_chief |= caster && d <= 3;
            if !t.is_ranged() && !air && !u.same_layer(t) {
                continue;
            }
            let def = if t.is_ranged() {
                u.effective_rdef(0)
            } else {
                u.effective_mdef(0)
            };
            if d <= if t.is_ranged() {
                8
            } else {
                (i32::from(t.ideal_range) + 1).max(2)
            } {
                max_hit = max_hit.max(
                    offense - def
                        + if caster || u.is_ranged() || u.hp_pct() <= 0.5 {
                            10
                        } else {
                            0
                        },
                );
            }
            if !caster && !u.is_ranged() && d <= 2 {
                min_hit = min_hit.min(u.effective_msk() - mdef + surround);
            }
            exposed |= d == 1 && !u.has_shield() && !b.is_ai_ally(j);
            follow |= j != uid
                && u.is_turn_done == 0
                && !u.is_stunned()
                && !caster
                && d <= if u.is_ranged() {
                    6
                } else {
                    i32::from(u.ideal_range) + 2
                };
        }
        let mut score = 15.0;
        if elite {
            score += 24.0;
        }
        if near_chief {
            score += 22.0;
        }
        if adj == 0 {
            score += 14.0;
        }
        score += if min_hit <= 38 {
            24.0
        } else if min_hit <= 55 {
            14.0
        } else {
            0.0
        };
        if max_hit >= 55 {
            score += 14.0;
        }
        if can_act {
            score += if urgent { 14.0 } else { 8.0 };
            if follow {
                score += 14.0;
            }
        } else if !near_chief {
            score -= 10.0;
        }
        if t.perks & PERK_DODGE != 0 || t.weaken_duelist || t.flags2 & FL2_IS_ORC_BERSERKER != 0 {
            score += 22.0;
        }
        if t.effects & EFF_ADRENALINE != 0 {
            score += 16.0;
        }
        if a.effects & EFF_DISTRACTED != 0 {
            score += 16.0;
        }
        if !near_chief
            && t.fat_max >= 50
            && t.fat >= 25
            && (t.fat_max - t.fat <= 18 || i32::from(t.fat) * 100 >= 85 * i32::from(t.fat_max))
        {
            score -= 14.0;
        }
        if t.hp_pct() >= 0.60 {
            score += 8.0;
        }
        if t.body_arm >= 70 {
            score += 6.0;
        }
        if exposed {
            score += 10.0;
        }
        score *= factor;
        if score > 0.0 && best.is_none_or(|(v, _)| score > v) {
            best = Some((score, i));
        }
    }
    let Some((_, ti)) = best else {
        return false;
    };
    let foe = &b.actors[ti];
    // If the foe has spent its turn and the net can still be paid afterwards,
    // use an available thrust before consuming the offhand. Against shields,
    // prefer the immediate defense penalty from a net.
    if !foe.has_shield()
        && (foe.is_turn_done != 0 || foe.ap < 3)
        && a.perks & PERK_MAST_SPEAR != 0
        && a.flags2 & FL2_HAS_SPEAR_WEP != 0
        && !a.is_ranged()
        && a.disarm_turns == 0
        && a.same_layer(foe)
        && foe.effects & EFF_RIPOSTE == 0
        && b.map.tile_dist(a.tile, foe.tile) == 1
        && (b.map.levels[a.tile as usize] - b.map.levels[foe.tile as usize]).abs() <= 1
    {
        if let Some(i) = a
            .primary_attack_slot_idx()
            .filter(|&i| !a.is_live_slot_idx_root_unusable(i))
        {
            let p = AttackProfile::primary_slot_of(a, i as i8);
            if p.min_r <= 1
                && a.ap >= q.ap + p.ap_cost
                && a.can_afford_skill_fat(q.fat + p.priced_fatigue(a))
                && b.is_root_skill_target_ok(uid, Some(i), a.skill_slots[i].ssid, ti)
                && calc_hitchance(b, uid, ti, &p) >= 45
            {
                return execute_attack(b, uid, ti, &p);
            }
        }
    }
    q.pay(b, uid, ti)
}
