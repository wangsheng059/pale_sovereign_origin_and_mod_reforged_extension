//! Changing between a shooter's weapon and his sidearm, or between a fighter's weapon and what he throws.

use crate::hex::{can_aim, compute_reachable, zoc_count_at};
use crate::policy::is_ranged_ammo_depleted;
use crate::state::*;

/// Changing the weapon in hand without a perk that makes it free.
const ITEM_SWAP_AP: i16 = 4;
/// How far he looks for a target when missiles are still in the bag, where the live AI never minded one at four tiles.
const THROW_DISTANCE: i32 = 3;
/// So many enemies within `DANGER_DISTANCE` are worth it even when the first is two tiles away (fitted to 48 chances).
const CROWD: usize = 4;
/// `ai_switchto_ranged` looks for danger this far (`SwitchToRangedMaxDangerDist`).
const DANGER_DISTANCE: i32 = 4;

/// Which weapon he takes out of his bag, and for how many action points.
fn wanted(b: &FlatBattleState, uid: usize) -> Option<(usize, i16)> {
    let a = &b.actors[uid];
    if a.disarm_turns > 0 {
        return None;
    }
    let engaged = zoc_count_at(b, a.tile, a.side) > 0;
    if a.is_ranged() {
        sidearm(b, uid, engaged)
    } else if a.pri_is_wep == 0 {
        bagged(a, BagWeaponSlot::is_melee)
    } else if !engaged && a.sim_swapped_in_turn == 0 && a.pri_max_r < 2 && !a.has_shield() {
        missiles(b, uid)
    } else {
        None
    }
}

pub(super) fn change(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some((i, cost)) = wanted(b, uid) else { return false };
    let a = &mut b.actors[uid];
    a.ap -= cost;
    a.draw_from_bag(i);
    b.refresh_dynamic_auras();
    true
}

fn bagged(a: &FlatActor, fits: impl Fn(&BagWeaponSlot) -> bool) -> Option<(usize, i16)> {
    let i = a.bag_weapons[..usize::from(a.n_bag_weapons).min(MAX_BAG_WEAPON_SLOTS)].iter()
        .position(|w| fits(w) && (w.flags & BAG_FL_2H == 0 || !a.has_offhand()))?;
    let cost = swap_cost(a, &a.bag_weapons[i]);
    (a.ap >= cost).then_some((i, cost))
}

/// Free once a turn: any pair but two two-handed melee weapons with quick hands, thrown weapons with hybridization,
/// and daggers for everybody (`rf_free_dagger_swap`).
fn swap_cost(a: &FlatActor, w: &BagWeaponSlot) -> i16 {
    let two_handed = a.is_2h() && !a.is_ranged() && w.flags & BAG_FL_2H != 0 && w.is_melee();
    let free = a.perks & PERK_QUICK_HANDS != 0 && !two_handed
        || a.perks & PERK_HYBRIDIZATION != 0 && (a.flags & FL_IS_THROW != 0 || w.kind == BAG_WEP_THROWING)
        || a.flags2 & FL2_HAS_DAGGER_WEP != 0 || w.kind == BAG_WEP_DAGGER;
    if free && a.quick_hands_spent == 0 { 0 } else { ITEM_SWAP_AP }
}

/// The sidearm comes out in the melee, where nobody can shoot, when the last missile is gone, and for a fighter
/// whose throw nobody is near enough for.
fn sidearm(b: &FlatBattleState, uid: usize, engaged: bool) -> Option<(usize, i16)> {
    let a = &b.actors[uid];
    let idle = a.flags & FL_IS_THROW != 0 && !a.taste.archer && !has_target(b, uid, i32::from(a.pri_min_r)..=i32::from(a.pri_max_r));
    if !(engaged || is_ranged_ammo_depleted(a) || idle) {
        return None;
    }
    bagged(a, BagWeaponSlot::is_melee)
}

/// Missiles come out once a turn for a target in range, unless a fighter can reach the thrower within a turn. Nobody
/// puts a shield or a polearm away for them.
fn missiles(b: &FlatBattleState, uid: usize) -> Option<(usize, i16)> {
    let a = &b.actors[uid];
    // He looks no further than the first he finds, empty or not.
    let (i, cost) = bagged(a, |w| w.flags & BAG_FL_RANGED != 0).filter(|&(i, _)| a.bag_weapons[i].can_shoot())?;
    let w = &a.bag_weapons[i];
    let affordable = a.ap - cost >= i16::from(w.ap_cost) && a.can_afford_skill_fat(w.fat_cost.into());
    let range = i32::from(w.min_r)..=if w.kind == BAG_WEP_THROWING { THROW_DISTANCE } else { w.max_r.into() };
    // He would rather walk up to one or two enemies who are almost here.
    let crowd = foes(b, uid).filter(|o| b.map.tile_dist(a.tile, o.tile) <= DANGER_DISTANCE).count() >= CROWD;
    let worth = crowd || !has_target(b, uid, 1..=2);
    (affordable && worth && has_target(b, uid, range) && !threatened(b, uid)).then_some((i, cost))
}

fn has_target(b: &FlatBattleState, uid: usize, range: std::ops::RangeInclusive<i32>) -> bool {
    let tile = b.actors[uid].tile;
    foes(b, uid).any(|o| range.contains(&b.map.tile_dist(tile, o.tile)) && can_aim(b, uid, tile, o.tile))
}

fn foes(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = &FlatActor> {
    let side = b.actors[uid].side;
    b.actors[..b.n_actors].iter().filter(move |o| o.side != side && o.alive_on_map() && !o.non_combatant() && b.tracks_foe(uid, o.uid as usize))
}

/// A fighter nobody holds, who gets here within a turn (`queryActorTurnsNearTarget`).
fn threatened(b: &FlatBattleState, uid: usize) -> bool {
    let tile = b.actors[uid].tile;
    (0..b.n_actors).any(|i| {
        let o = &b.actors[i];
        let near = o.side != b.actors[uid].side && o.alive_on_map() && !o.non_combatant()
            && b.map.tile_dist(o.tile, tile) <= DANGER_DISTANCE;
        near && !o.is_ranged() && o.morale != MORALE_FLEEING && zoc_count_at(b, o.tile, o.side) == 0 && {
            let reach = compute_reachable(b, i, o.ap_max.into());
            b.map.neighbors[tile as usize].into_iter().any(|t| t >= 0 && (t == o.tile || reach.best_ap[t as usize] < 999))
        }
    })
}
