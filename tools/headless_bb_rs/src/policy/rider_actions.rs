//! Explicit mounted and aerial choices, shared by the action enumerator and
//! the offline replay path. Never trust a queued aim after another unit acts.
use super::CandidateAction;
use crate::combat::*;
use crate::hex::{can_aim, zoc_count_at_layer};
use crate::state::RiderAction as R;
use crate::state::*;

fn mobile(a: &FlatActor) -> bool {
    a.alive_on_map()
        && (a.mount.riding || a.is_flyer())
        && !a.is_swallowed()
        && !a.is_sleeping()
        && !a.is_stunned()
        && !a.is_captive()
}

fn target_ok(b: &FlatBattleState, uid: usize, foe: usize) -> bool {
    if foe >= b.n_actors {
        return false;
    }
    let (a, t) = (&b.actors[uid], &b.actors[foe]);
    t.alive_on_map() && a.side != t.side && !t.non_combatant() && b.can_pinpoint(uid, a.tile, foe)
}

fn markable(b: &FlatBattleState, uid: usize, foe: usize) -> bool {
    let (a, t) = (&b.actors[uid], &b.actors[foe]);
    let prev = a.flight.marked_target_uid;
    if prev >= 0
        && (prev as usize) < b.n_actors
        && b.actors[prev as usize].alive_on_map()
        && b.actors[prev as usize].flight.is_eagle_marked()
    {
        return false;
    }
    a.is_airborne()
        && a.flight.can_eagle_mark()
        && a.ap >= 2
        && !t.flight.is_eagle_marked()
        && b.map.tile_dist(a.tile, t.tile) <= i32::from(a.vision.max(8))
        && can_aim(b, uid, a.tile, t.tile)
}

pub(super) fn mark(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if !R::Mark.ready(&b.actors[uid]) || !target_ok(b, uid, ti) || !markable(b, uid, ti) {
        return false;
    }
    #[cfg(feature = "decision-trace")]
    super::observation::mark(b, uid, None, R::Mark.sid(), ti as i16, b.actors[ti].tile);
    b.actors[uid].ap -= 2;
    b.actors[uid].used_skill = 1;
    b.actors[uid].flight.marked_target_uid = ti as i8;
    b.actors[ti].flight.flags |= FL_FLIGHT_EAGLE_MARKED;
    true
}

fn edible(b: &FlatBattleState, uid: usize, tile: i16) -> bool {
    let a = &b.actors[uid];
    if tile < 0
        || tile as usize >= b.map.n_tiles
        || a.is_airborne()
        || !a.flight.can_vulture_scavenge()
        || a.ap < 3
        || !a.can_afford_skill_fat(10)
    {
        return false;
    }
    let tu = tile as usize;
    b.map.tile_dist(a.tile, tile) <= 1
        && (b.map.levels[tu] - b.map.levels[a.tile as usize]).abs() <= 1
        && b.corpse_tile[tu] & (CORPSE_PRESENT | CORPSE_GUARD) == CORPSE_PRESENT
        && (b.occ_actor[tu] < 0 || b.occ_actor[tu] == uid as i16)
}

fn can_bite(b: &FlatBattleState, uid: usize, t: usize, p: &AttackProfile) -> bool {
    let (a, f) = (&b.actors[uid], &b.actors[t]);
    a.same_layer(f)
        && b.map.tile_dist(a.tile, f.tile) <= p.max_r
        && (a.is_airborne()
            || (b.map.levels[a.tile as usize] - b.map.levels[f.tile as usize]).abs() <= 1)
}

// Native fly-over is one straight segment. Curved paths from the reach
// grid cannot be sent to the game as a single skill. Transit and hover have
// different occupancy rules, in particular over ground units and water.
pub(super) fn flights(b: &FlatBattleState, uid: usize, mut emit: impl FnMut(i16, i8, i16, i16)) {
    let a = &b.actors[uid];
    if !a.is_airborne() || a.is_rooted() || !R::Over.ready(a) {
        return;
    }
    for dir in 0..6 {
        let mut t = a.tile;
        for d in 1..=4i8 {
            t = b.map.neighbors[t as usize][dir];
            if t < 0 || !can_fly_through(b, uid, t) {
                break;
            }
            let (ap, fat) = a.fly_cost(d);
            if ap > a.ap || fat > a.move_fatigue_left() {
                break;
            }
            if can_hover_at(b, t) {
                emit(t, d, ap, fat);
            }
        }
    }
}

fn charge_action(a: &FlatActor, spectral: bool) -> R {
    if spectral {
        R::Spectral
    } else if a.is_solo_flyer() {
        R::Beast
    } else {
        R::Charge
    }
}

fn charge_plan(b: &FlatBattleState, uid: usize, ti: usize, r: R) -> Option<ChargePlan> {
    let a = &b.actors[uid];
    let spectral = r == R::Spectral;
    if charge_action(a, spectral) != r
        || !r.ready(a)
        || !can_charge(b, uid, spectral)
        || !target_ok(b, uid, ti)
    {
        return None;
    }
    best_charge(b, uid, ti, spectral)
}

pub(super) fn candidates(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    out: &mut Vec<CandidateAction>,
) {
    let a = &b.actors[uid];
    if !mobile(a) {
        return;
    }
    let mut offer = |r: R, aim: i16, foe: i16, prio: i16| {
        if r.ready(a) {
            out.push(CandidateAction::new(r as u8, aim, foe, prio));
        }
    };
    if a.mount.riding {
        if R::Wheel.ready(a) {
            for t in wheel_tiles(b, uid) {
                offer(R::Wheel, t, -1, 69);
            }
        }
        if let Some(t) = corpse_to_devour(b, uid) {
            offer(R::Devour, t, -1, 68);
        }
    }
    if a.is_flyer() {
        if can_take_off(b, uid) {
            offer(R::Rise, a.tile, -1, 72);
        }
        if can_land(b, uid) {
            offer(R::Land, a.tile, -1, 73);
        }
        if can_wing_buffet_takeoff(b, uid) {
            offer(R::Buffet, a.tile, -1, 85);
        }
        if a.flight.can_vulture_scavenge() {
            for t in std::iter::once(a.tile).chain(b.map.neighbors[a.tile as usize]) {
                if edible(b, uid, t) {
                    offer(R::Scavenge, t, -1, 66);
                }
            }
        }
        flights(b, uid, |t, _, ap, _| {
            let advance = foes
                .iter()
                .map(|&fi| {
                    b.map.tile_dist(a.tile, b.actors[fi].tile)
                        - b.map.tile_dist(t, b.actors[fi].tile)
                })
                .max()
                .unwrap_or(0);
            let exposed = zoc_count_at_layer(b, t, a.side, true);
            offer(R::Over, t, -1, 44 + (advance * 4 - exposed * 2) as i16 - ap);
        });
    }
    let p = mount_strike(a);
    let normal = charge_action(a, false);
    let charges = normal.ready(a) && can_charge(b, uid, false);
    let spectral =
        a.mount.rider == RiderKind::Spectral && R::Spectral.ready(a) && can_charge(b, uid, true);
    let bone = R::Bone.ready(a) && can_bone_dragon_breath(b, uid);
    for &ti in foes {
        if !target_ok(b, uid, ti) {
            continue;
        }
        let t = b.actors[ti].tile;
        let dist = b.map.tile_dist(a.tile, t);
        for (r, allowed) in [(normal, charges), (R::Spectral, spectral)] {
            if !allowed || dist < 2 || dist > i32::from(charge_range(a)) + 1 {
                continue;
            }
            if let Some(plan) = best_charge(b, uid, ti, r == R::Spectral) {
                let score = charge_value(b, uid, &plan);
                offer(
                    r,
                    t,
                    ti as i16,
                    if score >= 12.0 {
                        99
                    } else if score > 0.0 {
                        71
                    } else {
                        32
                    },
                );
            }
        }
        if let Some(p) = &p {
            if can_bite(b, uid, ti, p) {
                offer(
                    if p.mount_strike == MountStrike::Venom {
                        R::Venom
                    } else {
                        R::Bite
                    },
                    t,
                    ti as i16,
                    if p.ap_cost == 0 { 101 } else { 82 },
                );
            }
        }
        if a.mount.riding && can_web(b, uid, ti) {
            offer(R::Web, t, ti as i16, 82);
        }
        if a.flight.can_eagle_mark() && markable(b, uid, ti) {
            offer(R::Mark, t, ti as i16, 84);
        }
        if bone && a.same_layer(&b.actors[ti])
            && dist <= if a.is_airborne() { 3 } else { 2 }
            && (a.is_airborne()
                || (b.map.levels[a.tile as usize] - b.map.levels[t as usize]).abs() <= 4)
        {
            let (cone, n) = bone_dragon_cone_tiles(&b.map, a.tile, t);
            let mut allies = false;
            for &ct in &cone[..n] {
                if ct >= 0 && b.occ_actor[ct as usize] >= 0 {
                    let o = &b.actors[b.occ_actor[ct as usize] as usize];
                    allies |= o.side == a.side && o.alive_on_map() && a.same_layer(o) && !o.is_undead();
                }
            }
            if !allies {
                offer(R::Bone, t, ti as i16, 93);
            }
        }
    }
}

pub(super) fn execute(b: &mut FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    let a = &b.actors[uid];
    let Some(r) = R::from_kind(c.kind) else {
        return false;
    };
    if !mobile(a) || !r.ready(a) || c.dest_tile < 0 || c.dest_tile as usize >= b.map.n_tiles {
        return false;
    }
    let dest = c.dest_tile;
    if matches!(r, R::Rise | R::Land | R::Buffet) && dest != a.tile {
        return false;
    }
    match r {
        R::Rise => execute_take_off(b, uid),
        R::Land => execute_land(b, uid),
        R::Buffet => execute_wing_buffet_takeoff(b, uid),
        R::Over => {
            let mut step = None;
            flights(b, uid, |tile, d, ap, fat| {
                if tile == dest {
                    step = Some((d, ap, fat))
                }
            });
            let Some((d, ap, fat)) = step else {
                return false;
            };
            move_actor(b, uid, dest, ap, fat, d)
        }
        R::Wheel => execute_wheel(b, uid, dest),
        R::Devour => corpse_to_devour(b, uid) == Some(dest) && execute_devour(b, uid),
        R::Scavenge => edible(b, uid, dest) && super::flight::scavenge_at(b, uid, dest as usize),
        _ => {
            let Ok(ti) = usize::try_from(c.target_uid) else {
                return false;
            };
            if !target_ok(b, uid, ti) || b.actors[ti].tile != dest {
                return false;
            }
            match r {
                R::Charge | R::Spectral | R::Beast => {
                    charge_plan(b, uid, ti, r).is_some_and(|p| execute_charge(b, uid, &p))
                }
                R::Bite | R::Venom => {
                    mount_strike(a).is_some_and(|p| {
                        (p.mount_strike == MountStrike::Venom) == (r == R::Venom)
                            && can_bite(b, uid, ti, &p)
                    }) && execute_strike(b, uid, ti)
                }
                R::Web => execute_web(b, uid, ti),
                R::Mark => mark(b, uid, ti),
                R::Bone => execute_bone_dragon_breath(b, uid, dest),
                R::Spit | R::Ember | R::Shriek => super::innate::execute(b, uid, c),
                _ => false,
            }
        }
    }
}

pub(crate) fn feature_profile(a: &FlatActor, c: &CandidateAction) -> Option<AttackProfile> {
    match R::from_kind(c.kind)? {
        R::Bite | R::Venom => mount_strike(a),
        R::Spit | R::Ember => super::innate::profile(a, c),
        R::Charge | R::Spectral | R::Beast => Some(AttackProfile::primary_of(a)),
        _ => None,
    }
}

pub(crate) fn post_position(
    b: &FlatBattleState,
    uid: usize,
    c: &CandidateAction,
) -> Option<(i16, bool)> {
    let r = R::from_kind(c.kind)?;
    let a = &b.actors[uid];
    match r {
        R::Charge | R::Spectral | R::Beast => {
            charge_plan(b, uid, usize::try_from(c.target_uid).ok()?, r)
                .map(|p| (p.landing(), p.mode == ChargeMode::Air))
        }
        R::Over | R::Wheel => Some((c.dest_tile, a.is_airborne())),
        R::Rise | R::Buffet => Some((a.tile, true)),
        R::Land => Some((a.tile, false)),
        _ => None,
    }
}
