//! Changing between a shooter's weapon and his sidearm, or between a fighter's weapon and what he throws.

use crate::hex::{can_aim, zoc_count_at};
use crate::policy::{has_usable_ammo, is_ranged_ammo_depleted};
use crate::state::*;

/// Changing the weapon in hand without a perk that makes it free.
const ITEM_SWAP_AP: i16 = 4;
/// `ai_switchto_ranged` looks for danger this far (`SwitchToRangedMaxDangerDist`).
const DANGER_DISTANCE: i32 = 4;

pub(super) fn change(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.disarm_turns > 0 {
        return false;
    }
    let engaged = zoc_count_at(b, a.tile, a.side) > 0;
    let wanted = if a.is_ranged() { sidearm(a, engaged) } else { missiles(b, uid, engaged) };
    let Some((i, cost)) = wanted else { return false };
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

/// The sidearm comes out in the melee, where nobody can shoot, and when the last missile is gone.
fn sidearm(a: &FlatActor, engaged: bool) -> Option<(usize, i16)> {
    // Whoever can slip away does so instead, and shoots.
    let slips = engaged && has_usable_ammo(a) && super::payable(a, SSID_FOOTWORK).is_some() && !a.is_rooted();
    if slips || !(engaged || is_ranged_ammo_depleted(a)) {
        return None;
    }
    bagged(a, BagWeaponSlot::is_melee)
}

/// Thrown weapons come out for a target in range, unless a fighter can reach the thrower within a turn.
fn missiles(b: &FlatBattleState, uid: usize, engaged: bool) -> Option<(usize, i16)> {
    let a = &b.actors[uid];
    if engaged {
        return None;
    }
    // He looks no further than the first he finds, empty or not.
    let (i, cost) = bagged(a, |w| w.kind == BAG_WEP_THROWING).filter(|&(i, _)| a.bag_weapons[i].can_shoot())?;
    let w = &a.bag_weapons[i];
    let range = i32::from(w.min_r)..=i32::from(w.max_r);
    let in_range = |o: &FlatActor| range.contains(&b.map.tile_dist(a.tile, o.tile)) && can_aim(b, uid, a.tile, o.tile);
    let affordable = a.ap - cost >= i16::from(w.ap_cost) && a.can_afford_skill_fat(w.fat_cost.into());
    (affordable && foes(b, uid).any(in_range) && !threatened(b, uid)).then_some((i, cost))
}

fn foes(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = &FlatActor> {
    let side = b.actors[uid].side;
    b.actors[..b.n_actors].iter().filter(move |o| o.side != side && o.alive_on_map() && !o.non_combatant())
}

/// A fighter who still has his turn, or who will be here at once when the next round begins.
fn threatened(b: &FlatBattleState, uid: usize) -> bool {
    let tile = b.actors[uid].tile;
    foes(b, uid).any(|o| {
        let distance = b.map.tile_dist(o.tile, tile);
        let arrives = o.is_turn_done == 0 || distance <= 2 || distance == 3 && zoc_count_at(b, o.tile, o.side) == 0;
        !o.is_ranged() && o.morale != MORALE_FLEEING && !o.is_stunned() && !o.is_rooted() && distance <= DANGER_DISTANCE && arrives
    })
}
