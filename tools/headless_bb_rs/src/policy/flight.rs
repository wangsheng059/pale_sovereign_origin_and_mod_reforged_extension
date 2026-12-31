//! Rollout and scripted policy for flying riders and solo flying beasts (§7.4 / §7.6).
//!
//! Fast-exits immediately with `None` for non-flyers so non-flight boards incur zero overhead
//! and zero RNG perturbation.

use crate::combat::*;
use crate::hex::{can_aim, compute_reachable, zoc_count_at_layer};
use crate::policy::threat::enemy_threat_score;
use crate::state::*;

const SOLO_MIN_CHARGE_VALUE: f32 = 12.0;

/// Execute one scripted step for a flying rider or solo flyer (`0=END`, `1=ACTED`, `2=WAIT`).
/// Returns `None` for non-flyers, or when a flying rider delegates its step to `cavalry::step_rider`.
pub fn step_flyer(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if uid >= b.n_actors || !b.actors[uid].is_flyer() {
        return None;
    }
    let a = b.actors[uid];
    if !a.alive_on_map() || a.is_swallowed() {
        return Some(0);
    }

    // 1. Rider head-stunned while airborne (`rsa = true`): rider weapons/skills are locked;
    //    only mount innate skills (`eagle_mark`, `spit`, `mount_strike`) and `pale_land` are usable!
    if a.is_airborne() && a.flight.is_rider_stunned_aloft() {
        return Some(step_rider_stunned_aloft(b, uid));
    }

    if a.is_solo_flyer() {
        return Some(step_solo_flyer(b, uid));
    }

    // Flying rider (`a.is_flying_rider()`):
    if a.morale == MORALE_FLEEING || a.is_stunned() || a.is_sleeping() {
        return None;
    }

    if (a.is_airborne() || a.front.sky_hunter) && super::nets::intercept(b, uid) { return Some(1); }
    if a.front.sky_hunter && a.is_airborne() && hunt_flyer(b, uid) { return Some(1); }
    if a.is_airborne() {
        // (a) Eagle Mark (`2 AP`, `0` fat) on highest-threat unmarked foe before attacking/diving.
        if try_eagle_mark(b, uid) {
            return Some(1);
        }

        // (b) Pre-exhaustion voluntary landing: if mount fatigue cannot afford next turn's hover upkeep,
        //     land voluntarily (`2 AP`) unless an immediate Dive Charge onto a ground target will land for free!
        let next_hov = crate::combat::hover_cost(&a, b.map.is_night);
        if a.mount.fat + next_hov > a.mount.fat_max && can_land(b, uid) && !has_immediate_dive_charge(b, uid) {
            if execute_land(b, uid) {
                return Some(1);
            }
        }

        // (c0) T5 Bone Dragon `actives.pale_mount_bone_dragon_breath` (`4 AP`, `20` mount fat, 2T CD, 3-tile same-layer cone).
        if can_bone_dragon_breath(b, uid)
            && a.mount.fat_left() >= 20 + next_hov
            && try_bone_dragon_breath(b, uid)
        {
            return Some(1);
        }

        // (c) Wyvern / Vulture ranged spit (`4 AP`, `14` mount fat, r=2..4) when mount fatigue has headroom.
        if !a.flight.shriek && a.flight.has_spit_venom()
            && a.mount.fat_left() >= 14 + next_hov
            && try_flyer_spit(b, uid)
        {
            return Some(1);
        }

        // (d) Delegate to `step_rider` for Dive Charge, Air-to-Air Charge, Airborne Archer Kiting, or Air Melee.
        if let Some(code) = super::step_rider(b, uid) {
            if code != 0 {
                return Some(code);
            }
        }

        // If still airborne after `step_rider` had no action:
        // - Ranged player/mirror flying rider: shoot best target in range (high-angle penalty, unobstructed LOS) or kite.
        // - Melee flying rider (e.g. on takeoff lock `tko == round` or charge cooldown): stage at dive distance `2..=range`
        //   instead of falling through to ground `step_ordinary`!
        if a.flight.shriek && a.mount.fat_left() >= 14 + next_hov && try_flyer_spit(b, uid) {
            return Some(1);
        }
        if b.actors[uid].is_airborne() {
            if b.actors[uid].is_ranged() && try_airborne_ranged_step(b, uid) {
                return Some(1);
            }
            if try_stage_for_dive(b, uid) {
                return Some(1);
            }
            return Some(0);
        }
        return None;
    }

    // Grounded flying rider:
    // (a) Vulture Scavenge (`3 AP`, `10` fat) on standing/adjacent unguarded corpse when mount durability <= 70%.
    if a.flight.can_vulture_scavenge()
        && i32::from(a.mount.dur) * 100 <= i32::from(a.mount.dur_max.max(1)) * 70
        && try_vulture_scavenge(b, uid)
    {
        return Some(1);
    }

    // (b0) Grounded `bone_dragon` rider: break out of ground ZoC with `振翼起飞` (`4 AP`, `26` mount fat, `0` OA, ignores >=3 foes)
    //      when engaged by >= 1 ground enemy, or cast `冥焰龙息` (`1..=2` range) on clustered ground foes!
    let hov = crate::combat::hover_cost(&a, b.map.is_night);
    if can_wing_buffet_takeoff(b, uid)
        && a.mount.fat_left() >= 26 + hov * 2
        && zoc_count_at_layer(b, a.tile, a.side, false) >= 1
        && has_living_foe(b, uid)
        && execute_wing_buffet_takeoff(b, uid)
    {
        return Some(1);
    }
    if can_bone_dragon_breath(b, uid) && a.mount.fat_left() >= 20 && try_bone_dragon_breath(b, uid) {
        return Some(1);
    }

    // (b) Take off when unengaged on ground and mount has enough fatigue for takeoff + 2 turns of hover!
    // A grounded bat can still use its innate skill. Prefer takeoff if a
    // visible air target can be hunted, or keep the paid charge when ready.
    if a.flight.shriek && a.mount.fat_left() >= 14
        && !(a.front.sky_hunter && can_take_off(b, uid) && has_air_target(b, uid))
        && !can_charge(b, uid, false) && try_flyer_spit(b, uid)
    {
        return Some(1);
    }
    let min_fat_room = i16::from(a.flight.takeoff_fat) + hov * 2;
    if can_take_off(b, uid)
        && a.mount.fat_left() >= min_fat_room
        && zoc_count_at_layer(b, a.tile, a.side, false) == 0
        && has_living_foe(b, uid)
        && execute_take_off(b, uid)
    {
        return Some(1);
    }

    // Otherwise let `step_rider` handle grounded cavalry play (`0.50-0.75x` grounded charge, strike, wheel).
    None
}

fn step_rider_stunned_aloft(b: &mut FlatBattleState, uid: usize) -> u8 {
    if try_eagle_mark(b, uid) {
        return 1;
    }
    if can_bone_dragon_breath(b, uid) && try_bone_dragon_breath(b, uid) {
        return 1;
    }
    let a = b.actors[uid];
    if (a.flight.has_spit_venom() || a.flight.shriek) && a.mount.fat_left() >= 14 && try_flyer_spit(b, uid) {
        return 1;
    }
    if let Some(p) = mount_strike(&a) {
        if a.ap >= p.ap_cost && a.mount.fat_left() >= p.fat_cost {
            if let Some(foe) = nearest_same_layer_foe_in_range(b, uid, p.max_r) {
                if execute_strike(b, uid, foe) {
                    return 1;
                }
            }
        }
    }
    let a = b.actors[uid];
    let hov = crate::combat::hover_cost(&a, b.map.is_night);
    let dur_crit = i32::from(a.mount.dur) * 100 <= i32::from(a.mount.dur_max.max(1)) * 35;
    if (a.mount.fat + hov > a.mount.fat_max || dur_crit) && can_land(b, uid) && execute_land(b, uid) {
        return 1;
    }
    0
}

fn step_solo_flyer(b: &mut FlatBattleState, uid: usize) -> u8 {
    let a = b.actors[uid];
    if a.is_stunned() || a.is_sleeping() {
        return 0;
    }
    if a.morale == MORALE_FLEEING {
        if try_flee_step(b, uid) {
            return 1;
        }
        return 0;
    }
    if a.is_rooted() {
        if super::execute_break_free_rs(b, uid) {
            return 1;
        }
    }
    if !has_living_foe(b, uid) {
        return 0;
    }

    // 1. 3rd-Turn Anti-Kite Rule (§2.4 / §7.4 / §7.6):
    //    After 2 consecutive airborne turns without a melee attack (`no_melee_turns >= 2`),
    //    the solo flyer MUST engage via Dive/Air Charge, air-to-air melee, or land-and-bite!
    if b.actors[uid].is_airborne() && b.actors[uid].flight.no_melee_turns >= 2 {
        if try_best_solo_charge(b, uid, 0.0) {
            return 1;
        }
        if try_same_layer_melee(b, uid) {
            return 1;
        }
        if approach_charge(b,uid,true) || try_fly_and_land_engage(b, uid) {
            return 1;
        }
    }

    // 2. Eagle Mark (`2 AP`, `0` fat).
    if try_eagle_mark(b, uid) {
        return 1;
    }

    // 3. Dive / Air / Ground Beast Charge (`pale_beast_charge`).
    if try_best_solo_charge(b, uid, SOLO_MIN_CHARGE_VALUE) {
        return 1;
    }

    // 4. Same-layer primary melee attack (air-to-air while aloft, ground-to-ground while grounded).
    if try_same_layer_melee(b, uid) {
        return 1;
    }

    // 5. Wyvern / Vulture Spit (`4 AP`, `14` fat) when not forced into anti-kite melee.
    if approach_charge(b, uid, false) || try_flyer_spit(b, uid) {
        return 1;
    }

    // 6. Grounded Vulture Scavenge (`+15% hp_max` + wing injury refresh) when <= 75% HP.
    let a = b.actors[uid];
    if !a.is_airborne()
        && a.flight.can_vulture_scavenge()
        && i32::from(a.hp) * 100 <= i32::from(a.hp_max.max(1)) * 75
        && try_vulture_scavenge(b, uid)
    {
        return 1;
    }

    // 7. Grounded Takeoff: break out via Wing Buffet Takeoff when pinned in ground ZoC, or regular takeoff when unengaged.
    if !a.is_airborne()
        && zoc_count_at_layer(b, a.tile, a.side, false) >= 1
        && can_wing_buffet_takeoff(b, uid)
        && execute_wing_buffet_takeoff(b, uid)
    {
        return 1;
    }
    if !a.is_airborne()
        && can_take_off(b, uid)
        && zoc_count_at_layer(b, a.tile, a.side, false) == 0
        && execute_take_off(b, uid)
    {
        return 1;
    }

    // 8. Reposition / advance toward best backliner or nearest enemy (solo flyers NEVER Wait!).
    if b.actors[uid].is_airborne() {
        if try_stage_for_dive(b, uid) {
            return 1;
        }
    } else if try_ground_advance_and_strike(b, uid) {
        return 1;
    }

    0
}

fn has_living_foe(b: &FlatBattleState, uid: usize) -> bool {
    (0..b.n_actors).any(|i| {
        let e = &b.actors[i];
        e.alive_on_map() && !e.non_combatant() && e.side != b.actors[uid].side && b.tracks_foe(uid, i)
    })
}

fn nearest_same_layer_foe_in_range(b: &FlatBattleState, uid: usize, max_r: i32) -> Option<usize> {
    let a = &b.actors[uid];
    (0..b.n_actors)
        .filter(|&i| {
            let e = &b.actors[i];
            e.alive_on_map()
                && !e.non_combatant()
                && e.side != a.side
                && a.same_layer(e)
                && b.can_pinpoint(uid, a.tile, i)
                && b.map.tile_dist(a.tile, e.tile) <= max_r
                && (a.is_airborne()
                    || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
        })
        .min_by_key(|&i| b.actors[i].hp)
}

fn has_immediate_dive_charge(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if !a.is_airborne() { return false; }
    // Eligibility depends on the launch state, not on the target.
    let ordinary = can_charge(b, uid, false);
    let spectral = can_charge(b, uid, true);
    if !ordinary && !spectral { return false; }
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive_on_map() || e.non_combatant() || e.side == a.side || e.is_airborne() {
            continue;
        }
        for (is_spectral, allowed) in [(false, ordinary), (true, spectral)] {
            if allowed {
                if let Some(plan) = best_charge(b, uid, i, is_spectral) {
                    if plan.mode == ChargeMode::Dive && charge_value(b, uid, &plan) >= 12.0 {
                        return true;
                    }
                }
            }
        }
    }
    false
}

/// Eagle Mark (`actives.pale_eagle_mark`, `2 AP`, `0` fat, range `1..=8`): marks highest-threat enemy (`+10` ranged/net hit vs target).
fn try_eagle_mark(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = b.actors[uid];
    if !a.flight.can_eagle_mark() || a.ap < 2 {
        return false;
    }
    if a.flight.marked_target_uid >= 0 {
        let mu = a.flight.marked_target_uid as usize;
        if mu < b.n_actors && b.actors[mu].alive_on_map() && b.actors[mu].flight.is_eagle_marked() {
            return false;
        }
    }
    let mut best: Option<(f32, usize)> = None;
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive_on_map() || e.non_combatant() || e.side == a.side || e.flight.is_eagle_marked() {
            continue;
        }
        let d = b.map.tile_dist(a.tile, e.tile);
        if (1..=i32::from(a.vision.max(8))).contains(&d) && can_aim(b, uid, a.tile, e.tile) {
            let sc = enemy_threat_score(e) + if e.is_airborne() { 25.0 } else { 0.0 };
            if best.is_none_or(|(bs, _)| sc > bs) {
                best = Some((sc, i));
            }
        }
    }
    let Some((_, ti)) = best else { return false };
    super::rider_actions::mark(b,uid,ti)
}

/// T5 Bone Dragon `actives.pale_mount_bone_dragon_breath` (`4 AP`, `20` mount fat, 2T CD, 3-tile same-layer cone).
/// Avoids hitting friendly living allies while freely sweeping over friendly undead (`0` friendly fire on undead).
fn try_bone_dragon_breath(b: &mut FlatBattleState, uid: usize) -> bool {
    if !can_bone_dragon_breath(b, uid) {
        return false;
    }
    let a = b.actors[uid];
    let origin = a.tile;
    let user_air = a.is_airborne();
    let max_r = if user_air { 3 } else { 2 };
    let mut best: Option<(f32, i16)> = None;
    for t in 0..b.map.n_tiles {
        let aim = t as i16;
        let d = b.map.tile_dist(origin, aim);
        if !(1..=max_r).contains(&d) {
            continue;
        }
        if b.occ_actor[t]>=0 && b.actors[b.occ_actor[t] as usize].is_airborne()!=user_air {continue;}
        if !user_air && (b.map.levels[t] - b.map.levels[origin as usize]).abs() > 4 {
            continue;
        }
        let (cone, nc) = bone_dragon_cone_tiles(&b.map, origin, aim);
        let mut score = 0.0f32;
        let mut foe_cnt = 0usize;
        let mut hit_living_ally = false;
        for &ct in &cone[..nc] {
            if ct < 0 {
                continue;
            }
            let occ = b.occ_actor[ct as usize];
            if occ < 0 || (occ as usize) == uid {
                continue;
            }
            let ou = occ as usize;
            let o = &b.actors[ou];
            if !o.alive_on_map() || o.non_combatant() || o.is_airborne() != user_air {
                continue;
            }
            if o.side == a.side {
                if !o.is_undead() {
                    hit_living_ally = true;
                    break;
                }
            } else {
                foe_cnt += 1;
                score += enemy_threat_score(o) + if !o.is_undead() { 10.0 } else { 0.0 };
            }
        }
        if !hit_living_ally && foe_cnt > 0 && best.is_none_or(|(bs, _)| score > bs) {
            best = Some((score, aim));
        }
    }
    best.is_some_and(|(_, aim)| execute_bone_dragon_breath(b, uid, aim))
}

fn try_flyer_spit(b: &mut FlatBattleState, uid: usize) -> bool {
    super::innate::step(b, uid)
}

/// Vulture Scavenge (`actives.pale_vulture_scavenge`, grounded only, `3 AP`, `10` fat, max 2/battle):
/// consumes standing or adjacent unguarded corpse to restore `15%` mount durability (or `15%` solo HP)
/// and re-evaluates wing injury (`> 35%` / `> 30%` clears `FL_FLIGHT_WING_INJ`).
fn try_vulture_scavenge(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = b.actors[uid];
    if a.is_airborne() || !a.flight.can_vulture_scavenge() || a.ap < 3 || !a.can_afford_skill_fat(10) {
        return false;
    }
    let own_t = a.tile;
    if own_t < 0 || (own_t as usize) >= b.map.n_tiles {
        return false;
    }
    let own_lvl = b.map.levels[own_t as usize];
    let is_edible = |tu: usize| -> bool {
        let cf = b.corpse_tile[tu];
        (cf & CORPSE_PRESENT) != 0 && (cf & CORPSE_GUARD) == 0 && (b.occ_actor[tu] < 0 || b.occ_actor[tu] == uid as i16)
    };
    let mut target_tile: Option<usize> = is_edible(own_t as usize).then_some(own_t as usize);
    if target_tile.is_none() {
        for dir in 0..6 {
            let nb = b.map.neighbors[own_t as usize][dir];
            if nb >= 0
                && (nb as usize) < b.map.n_tiles
                && (b.map.levels[nb as usize] - own_lvl).abs() <= 1
                && is_edible(nb as usize)
            {
                target_tile = Some(nb as usize);
                break;
            }
        }
    }
    let Some(ct) = target_tile else { return false };
    scavenge_at(b, uid, ct)
}

pub(super) fn scavenge_at(b:&mut FlatBattleState,uid:usize,ct:usize)->bool {
    #[cfg(feature="decision-trace")]
    super::observation::mark(b,uid,None,RiderAction::Scavenge.sid(),-1,ct as i16);
    b.corpse_tile[ct] = 0;
    b.corpse_armor[ct] = 0;
    b.corpse_max_hp[ct] = 0;
    b.actors[uid].ap -= 3;
    b.actors[uid].pay_action_fatigue(10);
    b.actors[uid].used_skill = 1;
    b.actors[uid].flight.scavenge_left = b.actors[uid].flight.scavenge_left.saturating_sub(1);
    if b.actors[uid].is_flying_rider() {
        let heal = ((i32::from(b.actors[uid].mount.dur_max) * 15) / 100).max(1) as i16;
        b.actors[uid].mount.dur = (b.actors[uid].mount.dur + heal).min(b.actors[uid].mount.dur_max);
    } else {
        let heal = ((i32::from(b.actors[uid].hp_max) * 15) / 100).max(1) as i16;
        b.actors[uid].heal_hp_uc_aware(heal);
    }
    refresh_wing_injury_after_heal(&mut b.actors[uid]);
    true
}

// Charge is paid only on the next action. Recheck it after movement reactions.
pub(super) fn launch_tile(
    b: &FlatBattleState,
    uid: usize,
    grid: &crate::hex::ReachGrid,
    urgent: bool,
) -> Option<i16> {
    let a = &b.actors[uid];
    if !a.is_solo_flyer() || !RiderAction::Beast.ready(a) || !can_charge(b, uid, false) {
        return None;
    }
    let (ap, fat, _) = charge_price(b, uid, false)?;
    let steps = ((a.ap - ap) / 2).min(2);
    if steps < 1 || !a.can_afford_skill_fat(fat + 3) {
        return None;
    }
    let mut best: Option<(f32, i16)> = None;
    let max_dist = i32::from(charge_range(a)) + 1;
    for &tile in &grid.reachable[..grid.n_reach] {
        let k = tile as usize;
        if tile == a.tile
            || grid.best_steps[k] as i16 > steps
            || super::frontier_skills::exposure::harmful_ground(b, a, tile)
        {
            continue;
        }
        let start = Launch {
            tile,
            ap: grid.best_ap[k],
            fat: grid.best_fat[k],
        };
        if !can_charge_from(b, uid, &start, false) {
            continue;
        }
        for i in 0..b.n_actors {
            let e = &b.actors[i];
            if !e.alive_on_map()
                || e.side == a.side
                || e.non_combatant()
                || !b.can_pinpoint(uid, tile, i)
                || !(2..=max_dist).contains(&b.map.tile_dist(tile, e.tile))
            {
                continue;
            }
            each_charge(b, uid, &start, i, false, |plan| {
                let score = charge_value(b, uid, &plan)
                    + if e.is_ranged() || e.flags & FL_HVT_CASTER != 0 {
                        12.0
                    } else {
                        0.0
                    }
                    - f32::from(start.ap) * 0.8;
                if score >= if urgent { 0.0 } else { SOLO_MIN_CHARGE_VALUE }
                    && best.is_none_or(|(old, _)| score > old)
                {
                    best = Some((score, tile));
                }
            });
        }
    }
    best.map(|(_, tile)| tile)
}

fn approach_charge(b: &mut FlatBattleState, uid: usize, urgent: bool) -> bool {
    let a = &b.actors[uid];
    if a.ap < if a.is_airborne() { 9 } else { 8 } || !can_charge(b, uid, false) {
        return false;
    }
    let Some((ap, _, _)) = charge_price(b, uid, false) else {
        return false;
    };
    let grid = compute_reachable(b, uid, a.ap - ap);
    launch_tile(b, uid, &grid, urgent).is_some_and(|tile| walk_along(b, uid, tile, &grid))
}

fn try_best_solo_charge(b: &mut FlatBattleState, uid: usize, min_val: f32) -> bool {
    if !can_charge(b, uid, false) || !RiderAction::Beast.ready(&b.actors[uid]) {
        return false;
    }
    let a = b.actors[uid];
    let mut best: Option<(ChargePlan, f32)> = None;
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive_on_map() || e.non_combatant() || e.side == a.side {
            continue;
        }
        if let Some(plan) = best_charge(b, uid, i, false) {
            let val = charge_value(b, uid, &plan) + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 12.0 } else { 0.0 };
            if val >= min_val && best.as_ref().is_none_or(|(_, bv)| val > *bv) {
                best = Some((plan, val));
            }
        }
    }
    best.is_some_and(|(plan, _)| execute_charge(b, uid, &plan))
}

fn try_same_layer_melee(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = b.actors[uid];
    if a.is_ranged() || a.disarm_turns > 0 && a.pri_is_wep != 0 {
        return false;
    }
    let pri = AttackProfile::primary_of(&a);
    if a.ap < pri.ap_cost || !a.can_afford_skill_fat(pri.fat_cost) {
        return false;
    }
    let mut best: Option<(f32, usize)> = None;
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive_on_map() || e.non_combatant() || e.side == a.side || !a.same_layer(e) || !b.can_pinpoint(uid, a.tile, i) {
            continue;
        }
        let d = b.map.tile_dist(a.tile, e.tile);
        if d < pri.min_r.max(1) || d > pri.max_r {
            continue;
        }
        if !a.is_airborne() && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() > 1 {
            continue;
        }
        let (ehp, earm) = expected_damage_against(b, uid, i, &pri);
        let hc = calc_hitchance(b, uid, i, &pri) as f32 * 0.01;
        let sc = hc * (ehp + earm * 0.35) + enemy_threat_score(e) * 0.35 + if ehp >= f32::from(e.hp) { 45.0 } else { 0.0 };
        if best.is_none_or(|(bs, _)| sc > bs) {
            best = Some((sc, i));
        }
    }
    if let Some((_, ti)) = best {
        if execute_attack(b, uid, ti, &pri) {
            b.actors[uid].flight.no_melee_turns = 0;
            return true;
        }
    }
    false
}

/// 3rd-turn anti-kite fallback when dive is blocked/unavailable: land adjacent to a ground foe (flying adjacent first if needed)
/// so the solo flyer immediately engages in ground melee!
fn try_fly_and_land_engage(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = b.actors[uid];
    if !a.is_airborne() {
        return false;
    }
    let adj_ground_foe = |tile: i16| -> bool {
        let tl = b.map.levels[tile as usize];
        (0..6).any(|dir| {
            let nb = b.map.neighbors[tile as usize][dir];
            if nb >= 0 && (b.map.levels[nb as usize] - tl).abs() <= 1 && b.occ_actor[nb as usize] >= 0 {
                let ou = b.occ_actor[nb as usize] as usize;
                let o = &b.actors[ou];
                o.alive_on_map() && !o.non_combatant() && o.side != a.side && !o.is_airborne()
            } else {
                false
            }
        })
    };
    if adj_ground_foe(a.tile) && can_land(b, uid) {
        return execute_land(b, uid);
    }
    let land_locked = !a.flight.stance_unlocked(b.round)
        || (a.flight.takeoff_round >= 0 && (b.round as i32) < i32::from(a.flight.takeoff_round) + 2);
    if a.ap < 4 || land_locked {
        return false;
    }
    let rg = compute_reachable(b, uid, a.ap - 2);
    let mut best_t: Option<(f32, i16)> = None;
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        // Air reachability exposes only hoverable destinations.
        if t == a.tile || !adj_ground_foe(t) {
            continue;
        }
        let sc = -f32::from(rg.best_ap[t as usize]);
        if best_t.is_none_or(|(bs, _)| sc > bs) {
            best_t = Some((sc, t));
        }
    }
    if let Some((_, t)) = best_t {
        let tu = t as usize;
        if move_actor(b, uid, t, rg.best_ap[tu], rg.best_fat[tu], rg.best_steps[tu]) {
            let _ = execute_land(b, uid);
            return true;
        }
    }
    false
}

// Keep only positions for one immutable movement decision. Each policy retains
// its own filters (notably noncombatants, altitude, and giant net immunity).
struct ThreatTiles {
    positions: [i16; MAX_ACTORS],
    len: usize,
}

impl ThreatTiles {
    fn new() -> Self {
        Self { positions: [0; MAX_ACTORS], len: 0 }
    }

    fn push(&mut self, tile: i16) {
        self.positions[self.len] = tile;
        self.len += 1;
    }

    fn nearest(&self, map: &FlatMap, from: i16) -> Option<i32> {
        self.positions[..self.len].iter().map(|&tile| map.tile_dist(from, tile)).min()
    }

    fn near(&self, map: &FlatMap, from: i16) -> bool {
        self.positions[..self.len].iter().any(|&tile| map.tile_dist(from, tile) <= 2)
    }
}

#[inline]
fn carries_net(a: &FlatActor) -> bool {
    a.skills & SK_THROW_NET != 0 || a.flags & FL_BAG_NET != 0
}

fn try_airborne_ranged_step(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = b.actors[uid];
    if zoc_count_at_layer(b, a.tile, a.side, true) > 0 {
        return false;
    }
    let pri = AttackProfile::primary_of(&a);
    if pri.is_ranged && a.disarm_turns == 0 && super::has_usable_ammo(&a) && a.ap >= pri.ap_cost && a.can_afford_skill_fat(pri.fat_cost) {
        let mut best: Option<(f32, usize)> = None;
        for i in 0..b.n_actors {
            let e = &b.actors[i];
            if !e.alive_on_map() || e.non_combatant() || e.side == a.side {
                continue;
            }
            let d = b.map.tile_dist(a.tile, e.tile);
            let dl = (i32::from(b.map.levels[a.tile as usize]) - i32::from(b.map.levels[e.tile as usize])).max(0);
            if d >= pri.min_r.max(1) && d <= pri.max_r + dl && can_aim(b, uid, a.tile, e.tile) {
                let hc = calc_hitchance(b, uid, i, &pri) as f32 * 0.01;
                let (ehp, earm) = expected_damage_against(b, uid, i, &pri);
                let sc = hc * (ehp + earm * 0.35) + enemy_threat_score(e) * 0.45;
                if best.is_none_or(|(bs, _)| sc > bs) {
                    best = Some((sc, i));
                }
            }
        }
        if let Some((_, ti)) = best {
            return execute_attack(b, uid, ti, &pri);
        }
    }
    if (a.skills & SK_RELOAD) != 0 && (a.flags & FL_IS_LOADED) == 0 && !super::is_ranged_ammo_depleted(&a) {
        let (rl_ap, rl_fat) = a.bolt_reload_cost();
        if a.ap >= rl_ap && a.can_afford_skill_fat(rl_fat) {
            let cand = super::CandidateAction::new(super::RELOAD_KIND, a.tile, -1, 0);
            return super::execute_candidate_rs(b, uid, &cand, super::REGIME_NO_FALLBACK) != 0;
        }
    }
    // Kite into/at optimal shooting band (`3..=max_r`), staying >= 3 hexes away from enemy netters when possible.
    if a.ap < 2 || a.is_rooted() {
        return false;
    }
    let rg = compute_reachable(b, uid, a.ap);
    let max_r = pri.max_r.max(5);
    let mut foes = ThreatTiles::new();
    let mut netters = ThreatTiles::new();
    let vulnerable = !a.is_giant_net_immune();
    for (i, e) in b.actors[..b.n_actors].iter().enumerate() {
        if !b.tracks_foe(uid, i) { continue; }
        if e.alive_on_map() && !e.non_combatant() && e.side != a.side {
            foes.push(e.tile);
            if vulnerable && carries_net(e) { netters.push(e.tile); }
        }
    }
    let mut best_t: Option<(f32, i16)> = None;
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile || zoc_count_at_layer(b, t, a.side, true) > 0 {
            continue;
        }
        let nearest = foes.nearest(&b.map, t).unwrap_or(99).min(99);
        let netter_near = netters.near(&b.map, t);
        if nearest == 99 {
            continue;
        }
        let band_b = if (3..=max_r).contains(&nearest) { 30.0 } else { -((nearest - max_r).abs() as f32) * 8.0 };
        let sc = band_b - if netter_near { 35.0 } else { 0.0 } - f32::from(rg.best_ap[t as usize]) * 0.5;
        if best_t.is_none_or(|(bs, _)| sc > bs) {
            best_t = Some((sc, t));
        }
    }
    if let Some((sc, t)) = best_t {
        let cur_d = foes.nearest(&b.map, a.tile).unwrap_or(99);
        let cur_in_band = (3..=max_r).contains(&cur_d);
        if !cur_in_band || sc > 26.0 {
            let tu = t as usize;
            return move_actor(b, uid, t, rg.best_ap[tu], rg.best_fat[tu], rg.best_steps[tu]);
        }
    }
    false
}

/// Stage an airborne melee flyer at optimal dive launch distance (`2..=dive_range`) from high-value targets,
/// avoiding enemy netters (`d <= 2`) and airborne enemy ZoC when possible.
fn try_stage_for_dive(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = b.actors[uid];
    if a.ap < 2 || a.is_rooted() {
        return false;
    }
    let mut dive_r = if a.is_solo_flyer() {
        4i32
    } else {
        i32::from(a.mount.charge.range).max(3)
    };
    if a.flight.has_heavy_barding() {
        dive_r -= 1;
    }
    if a.flight.has_wing_injury() {
        dive_r -= 1;
    }
    let dive_r = dive_r.max(2);

    // Pick highest-value enemy target (preferring backliners/archers/casters).
    let mut best_foe: Option<(f32, usize)> = None;
    let mut netters = ThreatTiles::new();
    let vulnerable = !a.is_giant_net_immune();
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive_on_map() || e.side == a.side || !b.tracks_foe(uid, i) { continue; }
        // Dive staging considers every opposing net carrier, even noncombatants.
        if vulnerable && carries_net(e) { netters.push(e.tile); }
        if e.non_combatant() { continue; }
        let sc = enemy_threat_score(e)
            + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 25.0 } else { 0.0 }
            - b.map.tile_dist(a.tile, e.tile) as f32 * 2.5;
        if best_foe.is_none_or(|(bs, _)| sc > bs) {
            best_foe = Some((sc, i));
        }
    }
    let Some((_, foe_uid)) = best_foe else { return false };
    let foe_tile = b.actors[foe_uid].tile;
    let cur_d = b.map.tile_dist(a.tile, foe_tile);
    if (2..=dive_r).contains(&cur_d) && zoc_count_at_layer(b, a.tile, a.side, true) == 0 {
        return false;
    }

    // Reserve hover headroom for flying riders so staging does not exhaust the mount!
    let max_ap = if a.is_flying_rider() {
        let room = (a.mount.fat_left() - crate::combat::hover_cost(&a, b.map.is_night)).max(0);
        a.ap.min((room / 3) * 2)
    } else {
        a.ap
    };
    if max_ap < 2 {
        return false;
    }
    let rg = compute_reachable(b, uid, max_ap);
    let mut best_t: Option<(f32, i16)> = None;
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile || zoc_count_at_layer(b, t, a.side, true) > 0 {
            continue;
        }
        let d = b.map.tile_dist(t, foe_tile);
        let in_band = (2..=dive_r).contains(&d);
        let netter_near = netters.near(&b.map, t);
        let sc = if in_band { 50.0 - d as f32 * 2.0 } else { -((d - dive_r).abs() as f32) * 8.0 }
            - if netter_near { 28.0 } else { 0.0 }
            - f32::from(rg.best_ap[t as usize]) * 0.6;
        if best_t.is_none_or(|(bs, _)| sc > bs) {
            best_t = Some((sc, t));
        }
    }
    let Some((_, t)) = best_t else { return false };
    let dst_d = b.map.tile_dist(t, foe_tile);
    if (2..=dive_r).contains(&dst_d) || dst_d < cur_d {
        let tu = t as usize;
        return move_actor(b, uid, t, rg.best_ap[tu], rg.best_fat[tu], rg.best_steps[tu]);
    }
    false
}

fn try_ground_advance_and_strike(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = b.actors[uid];
    if a.ap < 2 || a.is_rooted() {
        return false;
    }
    let rg = compute_reachable(b, uid, a.ap);
    let mut foes = ThreatTiles::new();
    for (i, e) in b.actors[..b.n_actors].iter().enumerate() {
        if !b.tracks_foe(uid, i) { continue; }
        if e.alive_on_map() && e.side != a.side && !e.non_combatant() && !e.is_airborne() {
            foes.push(e.tile);
        }
    }
    let mut best: Option<(i32, i16)> = None;
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile {
            continue;
        }
        let min_d = foes.nearest(&b.map, t).unwrap_or(99);
        if best.is_none_or(|(bd, _)| min_d < bd) {
            best = Some((min_d, t));
        }
    }
    let Some((dst_d, t)) = best else { return false };
    let cur_d = foes.nearest(&b.map, a.tile).unwrap_or(99);
    if dst_d < cur_d {
        let tu = t as usize;
        return move_actor(b, uid, t, rg.best_ap[tu], rg.best_fat[tu], rg.best_steps[tu]);
    }
    false
}

fn try_flee_step(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = b.actors[uid];
    if a.ap < 2 || a.is_rooted() {
        return false;
    }
    let rg = compute_reachable(b, uid, a.ap);
    let mut foes = ThreatTiles::new();
    for (i, e) in b.actors[..b.n_actors].iter().enumerate() {
        if !b.tracks_foe(uid, i) { continue; }
        if e.alive_on_map() && e.side != a.side {
            foes.push(e.tile);
        }
    }
    let mut best: Option<(i32, i16)> = None;
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile {
            continue;
        }
        let min_d = foes.nearest(&b.map, t).unwrap_or(0);
        if best.is_none_or(|(bd, _)| min_d > bd) {
            best = Some((min_d, t));
        }
    }
    let Some((_, t)) = best else { return false };
    let tu = t as usize;
    move_actor(b, uid, t, rg.best_ap[tu], rg.best_fat[tu], rg.best_steps[tu])
}

fn air_prey(b: &FlatBattleState, uid: usize, i: usize) -> bool {
    let a = &b.actors[uid];
    let f = &b.actors[i];
    f.side != a.side
        && f.is_airborne()
        && f.alive_on_map()
        && !f.non_combatant()
        && f.morale != MORALE_FLEEING
        && b.can_pinpoint(uid, a.tile, i)
}

fn has_air_target(b: &FlatBattleState, uid: usize) -> bool {
    (0..b.n_actors).any(|i| air_prey(b, uid, i))
}

/// Flight.AI.skyHunt handles actual hunters, including raised and companion variants.
/// Reserve hover fatigue before switching from a paid net step to a longer approach.
fn hunt_flyer(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if !a.is_flying_rider() || !has_air_target(b, uid) {
        return false;
    }
    let room = a.mount.fat_left() - hover_cost(a, b.map.is_night);
    if room < 0 || a.flight.has_wing_injury() && room < hover_cost(a, b.map.is_night) {
        return false;
    }
    if let Some((tile, ap, fat, steps)) = super::nets::air_step(b, uid) {
        return move_actor(b, uid, tile, ap, fat, steps);
    }
    if !a.is_ranged() && a.skills & SK_PRIMARY_MELEE != 0 && try_same_layer_melee(b, uid) {
        return true;
    }
    let a = &b.actors[uid];
    if room < 3 || a.is_rooted() || a.is_ranged() || zoc_count_at_layer(b, a.tile, a.side, true) > 0
    {
        return false;
    }
    let range = if a.skills & SK_THROW_NET == 0 {
        2
    } else {
        a.slot_range(SSID_THROW_NET, 1, 2).1.max(2)
    };
    let nettable = a.skills & SK_THROW_NET != 0
        && (0..b.n_actors).any(|i| air_prey(b, uid, i) && can_net_target(&b.actors[i]));
    let mut goal = None;
    for i in 0..b.n_actors {
        if !air_prey(b, uid, i) {
            continue;
        }
        let f = &b.actors[i];
        if nettable && !can_net_target(f) {
            continue;
        }
        let distance = b.map.tile_dist(a.tile, f.tile);
        if distance <= range {
            continue;
        }
        if can_charge(b, uid, false) && can_net_target(f) && best_charge(b, uid, i, false).is_some()
        {
            return false;
        }
        if goal.is_none_or(|(best, _)| distance < best) {
            goal = Some((distance, f.tile));
        }
    }
    let Some((distance, goal)) = goal else {
        return false;
    };
    let mut best = None;
    super::rider_actions::flights(b, uid, |tile, _, ap, fat| {
        if fat > room || zoc_count_at_layer(b, tile, a.side, true) > 0 {
            return;
        }
        let d = b.map.tile_dist(tile, goal);
        if d < 2 || d >= distance {
            return;
        }
        let key = ((d - range).max(0), ap, d);
        if best.is_none_or(|(prior, _)| key < prior) {
            best = Some((key, tile));
        }
    });
    let Some((_, tile)) = best else {
        return false;
    };
    let c = super::CandidateAction::new(RiderAction::Over as u8, tile, -1, 84);
    if !super::rider_actions::execute(b, uid, &c) {
        return false;
    }
    #[cfg(feature = "decision-trace")]
    super::observation::mark(b, uid, None, RiderAction::Over.sid(), -1, tile);
    true
}
