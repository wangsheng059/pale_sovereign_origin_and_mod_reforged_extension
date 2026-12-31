//! Scripted play of riders inside a rollout.
//!
//! The live game never asks the search to move a rider (`mounts_ai_autopilot.nut`). Riders of the enemy plan
//! their turn in `enemy/riders.rs`; the others follow this short version of `mounts_ai*.nut`: charge, bite, web,
//! eat, wheel about. Whatever is left of the turn belongs to the ordinary policy.

use crate::combat::{
    best_charge, calc_hitchance, can_charge, can_web, charge_value, execute_attack, execute_charge, execute_devour,
    execute_strike, execute_web, execute_wheel, expected_damage_against, expected_hit_against, move_actor, mount_strike, wheel_tiles,
    AttackProfile, ChargePlan,
};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

/// A charge worth less than this is not worth its cooldown.
const MIN_CHARGE_VALUE: f32 = 16.0;
const MAX_TARGETS: usize = 5;
/// Changing the weapon in hand without quick hands.
const ITEM_SWAP_AP: i16 = 4;
const MAX_LAUNCH_TILES: usize = 14;

/// One step of a rider, or of a walker who can slay a mount, with the codes of `step_actor_regime`;
/// `None` leaves the step to the ordinary policy.
pub fn step_rider(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.mount.riding && b.has_own_ai(uid) && !b.is_mirror {
        return super::enemy::riders::step(b, uid);
    }
    ride(b, uid).then_some(1)
}

fn ride(b: &mut FlatBattleState, uid: usize) -> bool {
    if prefer_exchange(b, uid) {
        return true;
    }
    let a = &b.actors[uid];
    if !a.mount.riding && a.alive_on_map() {
        return step_slayer(b, uid);
    }
    if !a.alive_on_map() || a.morale == MORALE_FLEEING || a.is_stunned() {
        return false;
    }
    if a.mount.free_bite && strike(b, uid) {
        return true;
    }
    if can_charge(b, uid, false) || can_charge(b, uid, true) {
        if let Some((plan, value)) = pick_charge(b, uid) {
            if value >= MIN_CHARGE_VALUE {
                return execute_charge(b, uid, &plan);
            }
        } else if ride_to_launch(b, uid) {
            return true;
        }
    }
    let a = &b.actors[uid];
    let weapon_ap = AttackProfile::primary_of(a).ap_cost;
    let spare = |cost: i16| a.ap < weapon_ap || a.ap - cost >= weapon_ap;
    if mount_strike(a).is_some_and(|p| spare(p.ap_cost)) && strike(b, uid) {
        return true;
    }
    if web(b, uid) {
        return true;
    }
    let a = &b.actors[uid];
    let m = &a.mount;
    if m.family == MountFamily::Hyena && i32::from(m.dur) * 10 < i32::from(m.dur_max) * 6
        && (a.ap < weapon_ap || zoc_count_at(b, a.tile, a.side) == 0) && execute_devour(b, uid)
    {
        return true;
    }
    jab(b, uid) || b.actors[uid].ap < weapon_ap && wheel(b, uid)
}

/// `AI.evaluateLanceSwitch`, once a round: the lance goes into the bag where it is of no use, and comes back for a charge.
pub(super) fn switch_cost(b: &FlatBattleState, uid: usize) -> Option<i16> {
    let a = &b.actors[uid];
    let m = &a.mount;
    let pair = &a.spare;
    if !pair.known
        || a.swapped_round == b.round
        || !a.alive_on_map()
        || a.morale == MORALE_FLEEING
        || a.is_stunned()
        || a.is_sleeping()
        || a.is_swallowed()
        || a.is_captive()
        || a.disarm_turns > 0
        || a.lance.held == pair.lance.held
        || pair.two_handed && a.has_offhand()
    {
        return None;
    }
    let cost = if a.perks & PERK_QUICK_HANDS != 0 && a.quick_hands_spent == 0 {
        0
    } else {
        ITEM_SWAP_AP
    };
    let left = a.ap - cost;
    if left < 0 {
        return None;
    }
    let engaged = crate::hex::actor_zoc_count_at(b, uid, a.tile) > 0;
    if !a.lance.held {
        return (!pair.lance.is_broken()
            && m.riding
            && !engaged
            && left >= 5
            && can_couch(b, uid, left))
        .then_some(cost);
    }
    if a.lance.is_broken() || !m.riding {
        return Some(cost);
    }
    if !engaged || can_charge(b, uid, false) {
        return None;
    }
    // Friendly autopilot compares against the reduced one-tile stab. Enemy riders use full base damage.
    let friendly = pair.friendly.unwrap_or(a.side == 0 && !a.enemy_reply);
    let mean = if pair.main_damage_sum > 0 {
        f32::from(pair.main_damage_sum) * 0.5
    } else {
        (f32::from(a.dmg_min) + f32::from(a.dmg_max)) * 0.5
    };
    let gain = pair.damage_gain()
        + if friendly {
            mean * (1.0 - b.lance_rules.close_damage)
        } else {
            0.0
        };
    if gain <= 4.0 {
        return None;
    }
    let wheel = m.has_perk(HORSE_WHEEL) && !a.is_rooted();
    let can_wheel = wheel && m.can_wheel() && a.ap >= m.wheel_cost().0;
    let stuck = friendly
        && !super::enemy::charge_ready_after_recovery(
            b,
            uid,
            if wheel { m.wheel_cost().1 } else { 0 },
        );
    (stuck || !can_wheel && (cost == 0 || left >= 4)).then_some(cost)
}

pub(super) fn change_weapon(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(cost) = switch_cost(b, uid) else {
        return false;
    };
    let a = &mut b.actors[uid];
    a.ap -= cost;
    a.draw_spare(&b.lance_rules);
    a.swapped_round = b.round;
    b.refresh_dynamic_auras();
    true
}

fn can_couch(b: &FlatBattleState, uid: usize, left: i16) -> bool {
    let a = &b.actors[uid];
    let Some((ap, fat, _)) = crate::combat::charge_price(b, uid, false) else {
        return false;
    };
    if left < ap || !a.can_afford_skill_fat(fat.max(24)) || !can_charge(b, uid, false) {
        return false;
    }
    let reach = i32::from(crate::combat::charge_range(a)) + 1;
    enemies(b, uid)
        .into_iter()
        .filter(|&o| (2..=reach).contains(&b.map.tile_dist(a.tile, b.actors[o].tile)))
        .any(|o| best_charge(b, uid, o, false).is_some())
}

/// The native switch is an option, not a mandatory order. For an intact lance
/// compare paid strikes from the current position, including each weapon's
/// accuracy, armor damage, elemental damage and any AP lost to the exchange.
pub(super) fn prefer_exchange(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(cost) = switch_cost(b, uid) else {
        return false;
    };
    let a = &b.actors[uid];
    if a.lance.held && !a.lance.is_broken() && a.mount.riding {
        let strikes = |b: &FlatBattleState, spare: bool| -> f32 {
            let a = &b.actors[uid];
            let slots = if spare {
                [a.primary_attack_slot_idx(), None]
            } else {
                [a.lance_thrust_slot(), a.lance_poke_slot()]
            };
            let mut top = 0.0_f32;
            for si in slots.into_iter().flatten() {
                if a.is_live_slot_idx_root_unusable(si) {
                    continue;
                }
                let p = AttackProfile::primary_slot_of(a, si as i8);
                if a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
                    continue;
                }
                let repeat = a.ap >= p.ap_cost * 2
                    && p.ap_cost > 0
                    && a.can_afford_skill_fat(p.fat_cost * 2);
                for i in 0..b.n_actors {
                    let t = &b.actors[i];
                    if t.side == a.side
                        || !t.alive_on_map()
                        || t.non_combatant()
                        || !t.same_layer(a)
                        || !b.tracks_foe(uid, i)
                        || !b.can_pinpoint(uid, a.tile, i)
                        || !(p.min_r..=p.max_r).contains(&b.map.tile_dist(a.tile, t.tile))
                        || !a.is_airborne()
                            && (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs()
                                > 1
                    {
                        continue;
                    }
                    let (hp, wear, extra) = crate::combat::scored_damage(b, uid, i, &p);
                    let hit = calc_hitchance(b, uid, i, &p) as f32 * 0.01;
                    let direct = (hp + extra).min(f32::from(t.hp));
                    let mut score = hit * (direct + 0.35 * wear);
                    if repeat {
                        score += 0.9
                            * hit
                            * ((f32::from(t.hp) - hit * direct).max(0.0).min(direct) + 0.35 * wear);
                    }
                    top = top.max(score);
                }
            }
            top
        };
        let now = strikes(b, false);
        if now > 0.0 {
            let old = b.actors[uid];
            b.actors[uid].ap -= cost;
            b.actors[uid].draw_spare(&b.lance_rules);
            let after = strikes(b, true);
            b.actors[uid] = old;
            if after <= now + 4.0 {
                return false;
            }
        }
    }
    change_weapon(b, uid)
}

fn jab(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let mut best: Option<(usize, AttackProfile, f32)> = None;
    for slot in [a.lance_thrust_slot(), a.lance_poke_slot()].into_iter().flatten() {
        let p = AttackProfile::primary_slot_of(a, slot as i8);
        if a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
            continue;
        }
        for o in enemies(b, uid) {
            let t = &b.actors[o];
            if b.map.tile_dist(a.tile, t.tile) > p.max_r {
                break;
            }
            if !a.same_layer(t) {
                continue;
            }
            if !a.is_airborne() && (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1 {
                continue;
            }
            let (hp, wear) = expected_damage_against(b, uid, o, &p);
            let value = calc_hitchance(b, uid, o, &p) as f32 * (hp + wear * 0.35);
            if best.as_ref().is_none_or(|(_, _, v)| value > *v) {
                best = Some((o, p, value));
            }
        }
    }
    best.is_some_and(|(o, p, _)| execute_attack(b, uid, o, &p))
}

/// `AI.getDismountWorth`: what throwing this rider off is worth, in points of damage.
pub(super) fn dismount_worth(foe: &FlatActor) -> f32 {
    let m = &foe.mount;
    let mut worth = 45.0 + f32::from(m.tier) * 8.0;
    if m.charge.ram_len != 0 && !foe.is_ranged() && m.cooldown <= 1 {
        worth += 15.0;
    }
    if foe.is_turn_done == 0 && !m.keep_ap {
        worth += 30.0;
    }
    worth
}

/// `AI.hasPullerNear`: an ally that can still pull the weakened rider down this round.
fn puller_near(b: &FlatBattleState, uid: usize, foe: usize) -> bool {
    let side = b.actors[uid].side;
    (0..b.n_actors).any(|o| {
        let a = &b.actors[o];
        o != uid && a.side == side && a.alive_on_map() && a.is_turn_done == 0 && !a.mount.is_cavalry()
            && a.skills & (SK_HOOK | SK_REPEL | SK_KNOCK_BACK) != 0
            && b.map.tile_dist(a.tile, b.actors[foe].tile) <= 3
    })
}

/// `AI.findBestSlayMountOption`: weighs cutting the mount down against a plain swing at its rider.
fn slay_value(b: &FlatBattleState, uid: usize, foe: usize, p: &AttackProfile) -> Option<f32> {
    let t = &b.actors[foe];
    let hit = calc_hitchance(b, uid, foe, p);
    if hit < 25 {
        return None;
    }
    let slay = expected_hit_against(b, uid, foe, p);
    let out = slay.split?;
    let throws_off = out.durability_loss >= i32::from(t.mount.dur);
    let raw_hp = slay.unshared.0;
    let swing = AttackProfile::primary_of(&b.actors[uid]);
    let in_reach = (swing.min_r..=swing.max_r).contains(&b.map.tile_dist(b.actors[uid].tile, t.tile));
    let plain = expected_hit_against(b, uid, foe, &swing);
    let swing_hit = calc_hitchance(b, uid, foe, &swing);
    let hp = f32::from(t.hp);
    if in_reach && swing_hit >= 45 && plain.unshared.0 >= hp || !throws_off && hp <= raw_hp * 0.85 {
        return None;
    }
    let worth = dismount_worth(t);
    let left = i32::from(t.mount.dur) - out.durability_loss;
    let mut dealt = out.rider_hp as f32 + out.rider_wear as f32 * 0.35;
    if throws_off {
        dealt += worth;
    } else {
        dealt += worth * 0.55 * out.durability_loss as f32 / f32::from(t.mount.dur.max(1));
        if left * 100 < i32::from(t.mount.pull_threshold) * i32::from(t.mount.dur_max) && puller_near(b, uid, foe) {
            dealt += worth * 0.35;
        }
    }
    let hurt = (plain.unshared.0 + plain.unshared.1 * 0.35) * swing_hit as f32 * 0.01;
    let value = dealt * hit as f32 * 0.01 / hurt.max(5.0);
    (throws_off || value > 1.02).then_some(value)
}

/// Cut the mount down when that beats a plain swing.
fn step_slayer(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.is_airborne() {
        return false;
    }
    let Some(slot) = a.slay_mount_slot_idx().filter(|_| a.disarm_turns == 0) else { return false };
    let Some(p) = AttackProfile::secondary_slot_of(a, slot as i16) else { return false };
    if a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
        return false;
    }
    let (from, side) = (a.tile, a.side);
    let target = (0..b.n_actors).filter(|&o| {
        let t = &b.actors[o];
        t.side != side && t.alive_on_map() && !t.is_airborne() && t.mount.is_solid()
            && (p.min_r..=p.max_r).contains(&b.map.tile_dist(from, t.tile))
            && (b.map.levels[from as usize] - b.map.levels[t.tile as usize]).abs() <= 1
    }).filter_map(|o| slay_value(b, uid, o, &p).map(|v| (o, v))).max_by(|x, y| x.1.total_cmp(&y.1));
    target.is_some_and(|(o, _)| execute_attack(b, uid, o, &p))
}

/// Enemies on the map, nearest first.
fn enemies(b: &FlatBattleState, uid: usize) -> Vec<usize> {
    let (side, tile) = (b.actors[uid].side, b.actors[uid].tile);
    let mut out: Vec<usize> = (0..b.n_actors)
        .filter(|&o| b.actors[o].side != side && b.actors[o].alive_on_map() && !b.actors[o].non_combatant())
        .collect();
    out.sort_by_key(|&o| b.map.tile_dist(tile, b.actors[o].tile));
    out
}

fn pick_charge(b: &FlatBattleState, uid: usize) -> Option<(ChargePlan, f32)> {
    let reach = i32::from(b.actors[uid].mount.charge.range) + 1;
    enemies(b, uid).into_iter()
        .take_while(|&o| b.map.tile_dist(b.actors[uid].tile, b.actors[o].tile) <= reach)
        .take(MAX_TARGETS)
        .flat_map(|o| [false, true].into_iter().filter(|&s| can_charge(b, uid, s)).filter_map(move |s| best_charge(b, uid, o, s)))
        .map(|plan| (plan, charge_value(b, uid, &plan)))
        .max_by(|x, y| x.1.total_cmp(&y.1))
}

/// Rides to a tile from which a good charge still fits into this turn.
fn ride_to_launch(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(&foe) = enemies(b, uid).first() else { return false };
    let grid = compute_reachable(b, uid, b.actors[uid].ap - 5);
    let foe_tile = b.actors[foe].tile;
    let reach = i32::from(b.actors[uid].mount.charge.range) + 1;
    let mut tiles: Vec<i16> = grid.reachable[..grid.n_reach].iter().copied()
        .filter(|&t| (2..=reach).contains(&b.map.tile_dist(t, foe_tile))).collect();
    tiles.sort_by_key(|&t| grid.best_ap[t as usize]);
    let mut best: Option<(i16, f32)> = None;
    for &tile in tiles.iter().take(MAX_LAUNCH_TILES) {
        let t = tile as usize;
        let mut probe = b.fast_clone(1);
        if !move_actor(&mut probe, uid, tile, grid.best_ap[t], grid.best_fat[t], grid.best_steps[t]) {
            continue;
        }
        if let Some((_, value)) = pick_charge(&probe, uid) {
            let value = value - f32::from(grid.best_ap[t]);
            if value >= MIN_CHARGE_VALUE && best.is_none_or(|(_, v)| value > v) {
                best = Some((tile, value));
            }
        }
    }
    let Some((tile, _)) = best else { return false };
    let t = tile as usize;
    move_actor(b, uid, tile, grid.best_ap[t], grid.best_fat[t], grid.best_steps[t])
}

fn strike(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some(p) = mount_strike(a) else { return false };
    let target = enemies(b, uid).into_iter()
        .take_while(|&o| b.map.tile_dist(a.tile, b.actors[o].tile) <= p.max_r)
        .filter(|&o| a.same_layer(&b.actors[o]))
        .min_by_key(|&o| b.actors[o].hp);
    target.is_some_and(|o| execute_strike(b, uid, o))
}

fn web(b: &mut FlatBattleState, uid: usize) -> bool {
    let target = enemies(b, uid).into_iter().take(MAX_TARGETS).filter(|&o| can_web(b, uid, o))
        .max_by_key(|&o| i32::from(b.actors[o].dmg_max) + i32::from(b.actors[o].hp) / 2);
    target.is_some_and(|o| execute_web(b, uid, o))
}

/// Breaks contact at the end of the turn when the next charge is near.
fn wheel(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.mount.cooldown > 1 || zoc_count_at(b, a.tile, a.side) == 0 {
        return false;
    }
    let foes = enemies(b, uid);
    let reach = i32::from(a.mount.charge.range) + 1;
    let gap = |t: i16| foes.iter().map(|&o| b.map.tile_dist(t, b.actors[o].tile)).min().unwrap_or(99);
    let best = wheel_tiles(b, uid).into_iter().map(|t| (gap(t), t)).filter(|&(d, _)| d >= 2 && d <= reach).max();
    best.is_some_and(|(_, tile)| execute_wheel(b, uid, tile))
}
