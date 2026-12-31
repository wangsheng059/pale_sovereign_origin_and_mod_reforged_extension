//! Tactical timing of faction skills. The Squirrel rules in faction_magic.nut
//! and frontier_skills.nut compare their bid with other behaviors. Keep all
//! legal actions in search even when the scripted policy would defer a call.
use super::*;

fn active(t: &FlatActor) -> bool {
    t.alive_on_map() && !t.is_stunned() && !t.is_sleeping() && t.morale != MORALE_FLEEING
}
fn back(t: &FlatActor) -> bool {
    t.is_ranged() || t.flags & FL_HVT_CASTER != 0 || t.pri_max_r >= 2
}

pub(super) fn call(b: &FlatBattleState, uid: usize, mv: Move, targets: Targets) -> i16 {
    let a = &b.actors[uid];
    let left = a.ap - mv.ap;
    let sid = mv.id;
    let mut urgent = 0;
    let mut count = 0;
    let mut weight = 0;
    let mut extra = 0;
    let order = matches!(sid, MarshalRally | VizierDecree);
    let north = sid == MarshalRally;
    let status = call_status(sid);
    for k in targets.indices() {
        let u = &b.actors[k];
        if u.is_stunned()
            || u.front.active(status)
            || (u.morale == MORALE_FLEEING && !north)
            || sid == VizierDecree && u.is_ranged()
        {
            continue;
        }
        let mut dist = 99;
        let mut threat = false;
        let mut near = false;
        let mut imminent = false;
        for (fi, f) in b.actors[..b.n_actors].iter().enumerate() {
            if !active(f) || !hostile(b, uid, fi) {
                continue;
            }
            let d = b.map.tile_dist(u.tile, f.tile);
            dist = dist.min(d);
            threat |=
                f.is_turn_done == 0 && (d <= 2 || f.mount.riding && d <= 5 || back(f) && d <= 6);
            near |= d <= 2
                || d <= 4
                    && if north {
                        f.mount.riding
                    } else {
                        u.mount.riding
                    };
            imminent |= d <= 2
                && if north {
                    f.is_turn_done == 0
                } else {
                    u.is_turn_done == 0
                };
        }
        if order {
            let shaken = north && u.morale < MORALE_STEADY;
            if !near && !shaken {
                continue;
            }
            count += 1;
            urgent += i16::from(shaken);
            weight += if imminent { 37 } else { 19 };
            if north && u.hp_pct() < 0.4 {
                weight += 12;
            }
            continue;
        }
        if dist > 5 && !threat {
            continue;
        }
        let own = k == uid;
        let ready = if own { left >= 4 } else { u.is_turn_done == 0 };
        let mut gain = 12 + 12 * i16::from(ready) + 19 * i16::from(dist <= 2);
        match sid {
            ConquerorImperialEdict if threat && u.effects & EFF_SHIELDWALL == 0 => {
                urgent += 1;
                gain += 35;
            }
            SkaldSong => {
                if !ready && u.fat < 6 {
                    continue;
                }
                gain +=
                    14 * i16::from(u.fat >= 6) - 15 * i16::from(own && u.front.active(AXE_CHILL));
            }
            KhanWarcry
                if (own
                    || extra < 2
                        && u.front.has(NORD_CHOSEN)
                        && b.map.tile_dist(a.tile, u.tile) == 1)
                    && u.effects & EFF_ADRENALINE == 0
                    && !u.front.active(PRIORITY) =>
            {
                if !own {
                    extra += 1;
                }
                gain += 28;
            }
            BloodRoar if dist <= 2 => gain += 14,
            WyvernHowl if ready && dist <= 4 => gain += 15,
            ScarRoar if own && dist <= 1 && !a.front.crush_ready => {
                if let Some(si) = a.find_skill_slot_idx(SkullCrush as u8) {
                    let (ap, fat) = a.slot_ap_fat_by_idx(si);
                    if left >= ap
                        && a.can_afford_skill_fat(fat + 18)
                        && !a.is_live_slot_idx_root_unusable(si)
                    {
                        gain += 85;
                        urgent += 1;
                    }
                }
            }
            _ => {}
        }
        if gain > 0 {
            count += 1;
            weight += gain;
        }
    }
    if order {
        return if urgent == 0 && count < 2 {
            0
        } else {
            102 + weight.min(152) + (urgent * 35).min(75)
        };
    }
    if count == 0
        || urgent == 0
            && (count == 1 && weight < 58
                || left < 4
                    && count < 4
                    && zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) > 0)
    {
        return 0;
    }
    115 + weight.min(170) + 42 * i16::from(urgent > 0)
}

pub(super) fn bless(b: &FlatBattleState, uid: usize, ti: usize) -> i16 {
    let t = &b.actors[ti];
    if uid == ti || t.hp <= 36 || t.hp_pct() < 0.28 || !active(t) || t.front.active(BOILING) {
        return 0;
    }
    let best = (0..b.n_actors)
        .filter_map(|fi| {
            let f = &b.actors[fi];
            if !active(f) || !hostile(b, uid, fi) || !t.same_layer(f) {
                return None;
            }
            let d = b.map.tile_dist(t.tile, f.tile);
            if d > 3 && !(t.mount.riding && d <= 5) {
                return None;
            }
            Some(
                (if d <= 1 {
                    46
                } else if d == 2 {
                    25
                } else {
                    10
                }) + 12 * i16::from(f.is_turn_done == 0),
            )
        })
        .max()
        .unwrap_or(0);
    if best == 0 {
        return 0;
    }
    96 + best
        + 26 * i16::from(t.is_turn_done == 0)
        + 21 * i16::from(t.front.has(IRONSCAR))
        + 28 * i16::from(
            t.front
                .has(KHAN | BLOODFANG | MIREFANG | SCAR_LORD | EMPEROR),
        )
}

pub(super) fn chant(b: &FlatBattleState, uid: usize, list: Targets) -> i16 {
    let mut weight = 0.0f32;
    for i in list.indices() {
        let t = &b.actors[i];
        if i == uid || !active(t) || t.front.active(ERE_WE_GO) {
            continue;
        }
        let d = (0..b.n_actors)
            .filter(|&f| hostile(b, uid, f))
            .map(|f| b.map.tile_dist(t.tile, b.actors[f].tile))
            .min()
            .unwrap_or(99);
        let mut part = if t.is_ranged() { 0.30 } else { 1.0 };
        if t.mount.riding || t.is_flyer() {
            part += 0.45;
        }
        if t.is_turn_done == 0 {
            part += 0.30;
        }
        if d <= 4 {
            part += 0.25;
        }
        if d > 8 {
            part *= 0.45;
        }
        weight += part;
    }
    if weight < 1.4 {
        0
    } else {
        (100.0 * (0.85 + weight.min(5.0f32) * 0.41)) as i16
    }
}

pub(super) fn shaman(b: &FlatBattleState, uid: usize, mv: Move, ti: usize) -> i16 {
    let t = &b.actors[ti];
    let ready = t.is_turn_done == 0 && !t.is_stunned();
    let mut value = if back(t) { 0.30 } else { 0.0 };
    if ready {
        value += 0.15;
    }
    if mv.id == OrcShamanSkullCrack {
        let scale = (1.2 - 0.007 * b.actor_effective_bravery(ti)).clamp(0.5, 1.);
        let damage = (35. * scale * if t.head_arm > 0 { 0.85 } else { 1. }
            - t.head_arm as f32 * 0.10)
            .max(1.);
        value += 0.60 + damage * 0.030;
        if t.hp as f32 <= damage {
            value += 1.95;
        }
        if t.effects & EFF_DAZED == 0 {
            value += if ready { 0.50 } else { 0.19 };
        }
        if b.map.tile_dist(b.actors[uid].tile, t.tile) == 1 {
            value += 0.45;
        }
    } else {
        let p = profile(&b.actors[uid], mv);
        let hit = calc_hitchance(b, uid, ti, &p) as f32 * 0.01;
        let raw = scored_damage(b, uid, ti, &p).0;
        value += 0.5 + 1.55 * hit;
        if ready && t.stagger_turns <= 0 {
            value += 0.26 * hit;
        }
        if t.hp as f32 <= 2. * raw {
            value += 0.70 * hit * hit;
        }
        if t.hp as f32 <= raw {
            let dir = b.map.direction_to(b.actors[uid].tile, t.tile);
            let next = b.map.neighbors[t.tile as usize][dir];
            if next >= 0 && b.occ_actor[next as usize] >= 0 {
                let other = &b.actors[b.occ_actor[next as usize] as usize];
                if other.side == b.actors[uid].side {
                    return 0;
                }
                if other.alive_on_map() {
                    value += 0.45 * hit;
                }
            }
        }
    }
    (value
        * if t.morale == MORALE_FLEEING {
            35.
        } else {
            100.
        }) as i16
}

// The candidates share the same ordering scale as other search actions.
// A zero bid means a legal but presently unattractive command.
pub(super) fn rank(value: i16) -> i16 {
    if value <= 0 {
        12
    } else {
        (23 + value / 3).clamp(24, 122)
    }
}

pub(super) fn hostile_count(b: &FlatBattleState, uid: usize, at: i16) -> usize {
    let a = &b.actors[uid];
    b.map.neighbors[at as usize]
        .iter()
        .filter(|&&t| {
            if t < 0 || b.occ_actor[t as usize] < 0 {
                return false;
            }
            let i = b.occ_actor[t as usize] as usize;
            let f = &b.actors[i];
            f.same_layer(a)
                && !f.non_combatant()
                && active(f)
                && f.side != a.side
                && (a.is_airborne()
                    || (b.map.levels[t as usize] - b.map.levels[at as usize]).abs() <= 1)
        })
        .count()
}

pub(super) fn defer(b: &FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    let a = &b.actors[uid];
    let Some(mv) = able(b, uid, c.slot_idx as usize) else {
        return true;
    };
    let mode = mv.id.data().mode;
    if a.is_rooted()
        && a.find_skill_slot_idx(SSID_BREAK_FREE).is_some_and(|si| {
            !a.is_live_slot_idx_root_unusable(si) && a.ap >= a.slot_ap_fat_by_idx(si).0
        })
    {
        return true;
    }
    if matches!(
        mode,
        FrontMode::Wake
            | FrontMode::Chant
            | FrontMode::Crack
            | FrontMode::Gaze
            | FrontMode::Order
            | FrontMode::Sabotage
    ) {
        return false;
    }
    let adjacent = hostile_count(b, uid, a.tile);
    let buff = matches!(mode, FrontMode::Call | FrontMode::Bless);
    if a.mount.riding && !a.front.crush_ready && mv.id != OrcReaverHookSlash {
        // A high-value immediate charge wins the mounted behavior auction.
        if adjacent == 0
            && RiderAction::Charge.ready(a)
            && can_charge(b, uid, false)
            && (0..b.n_actors).any(|fi| {
                hostile(b, uid, fi)
                    && best_charge(b, uid, fi, false)
                        .is_some_and(|p| charge_value(b, uid, &p) >= 12.)
            })
        {
            return true;
        }
        if adjacent > 0 && (buff || mv.id == MountMammothSweep) && mv.id != ScarRoar {
            let p = AttackProfile::primary_of(a);
            if p.ap_cost > 0
                && a.ap >= p.ap_cost
                && a.can_afford_skill_fat(p.fat_cost)
                && (a.ap / p.ap_cost > (a.ap - mv.ap) / p.ap_cost
                    || !a.can_afford_skill_fat(mv.fat + p.fat_cost))
                && (buff || adjacent == 1)
            {
                return true;
            }
        }
    }
    if buff && adjacent > 0 && mv.id != ScarRoar {
        let p = AttackProfile::primary_of(a);
        if a.ap >= p.ap_cost
            && a.can_afford_skill_fat(p.fat_cost)
            && a.ap - mv.ap < p.ap_cost
            && c.prio_q < 110
        {
            return true;
        }
    }
    if mv.id == BogUnholdMireSlam
        && adjacent >= 2
        && super::super::beast_skills::affordable(a, SSID_AOE_SWEEP).is_some()
    {
        return true;
    }
    if mv.id == AncestorChop
        && adjacent >= 2
        && super::super::beast_skills::affordable(a, SSID_AOE_THRESH).is_some()
    {
        let (ring, n) = super::super::aoe_reap_or_thresh_tiles(&b.map, a.tile, a.tile, false);
        let (opponents, allies, _, _) =
            super::super::eval_aoe_tiles_layer(b, a.side, &ring[..n], Some(a.is_airborne()));
        if opponents >= 2 && allies == 0 {
            return true;
        }
    }
    false
}

/// Use leftover AP only when it cannot buy another ordinary attack. Do not
/// spend the fatigue needed to strike next turn just to gain initiative.
pub(crate) fn finish(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !a.front.has_actions
        || a.ap > 4
        || a.ap <= 0
        || !active(a)
        || a.is_rooted()
        || a.is_swallowed()
        || a.is_captive()
        || a.is_ranged()
        || a.is_airborne()
    {
        return None;
    }
    let p = AttackProfile::primary_of(a);
    if p.ap_cost > 0 && a.ap >= p.ap_cost && a.can_afford_skill_fat(p.fat_cost) {
        return None;
    }
    let danger = (0..b.n_actors).any(|fi| {
        let f = &b.actors[fi];
        active(f) && hostile(b, uid, fi) && f.same_layer(a) && b.map.tile_dist(a.tile, f.tile) <= 2
    });
    if !danger {
        return None;
    }
    if a.effects & EFF_ADRENALINE == 0 && !a.front.active(PRIORITY) {
        if let Some(si) = super::super::beast_skills::affordable(a, SSID_ADRENALINE) {
            let (ap, fat) = a.slot_ap_fat_by_idx(si);
            if ap > 0 && a.can_afford_skill_fat(fat + (p.fat_cost - a.fat_rec).max(0)) {
                let c = CandidateAction::with_slot(4, si as i8, a.tile, -1, 85);
                return (super::super::execute_candidate_rs(
                    b,
                    uid,
                    &c,
                    super::super::REGIME_NO_FALLBACK,
                ) == 1)
                    .then_some(1);
            }
        }
    }
    if a.effects & EFF_WARCRY_USED == 0 {
        if let Some(si) = super::super::beast_skills::affordable(a, SSID_WARCRY) {
            let c = CandidateAction::with_slot(super::super::WARCRY_KIND, si as i8, a.tile, -1, 83);
            return super::super::assault::execute(b, uid, &c).then_some(1);
        }
    }
    None
}
