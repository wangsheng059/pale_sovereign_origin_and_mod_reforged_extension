//! Changing between a shooter's weapon and his sidearm, or between a fighter's weapon and what he throws.

use crate::combat::AttackProfile;
use crate::hex::{has_los, zoc_count_at};
use crate::policy::{has_usable_ammo, is_ranged_ammo_depleted};
use crate::state::*;

/// Changing the weapon in hand without a perk that makes it free.
const ITEM_SWAP_AP: i16 = 4;
/// `ai_switchto_ranged` looks for danger this far (`SwitchToRangedMaxDangerDist`) and passes over
/// enemies whom a zone of control holds back (`SwitchToRangedIgnoreDangerMinZones`).
const DANGER_DISTANCE: i32 = 4;
const HELD_BACK_ZONES: i32 = 1;

pub(super) fn change(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.disarm_turns > 0 {
        return false;
    }
    let engaged = zoc_count_at(b, a.tile, a.side) > 0;
    let wanted = if a.is_ranged() { sidearm(b, uid, engaged) } else { missiles(b, uid, engaged) };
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
/// A thrower also readies it with points too few for another throw when the enemy is about to arrive.
fn sidearm(b: &FlatBattleState, uid: usize, engaged: bool) -> Option<(usize, i16)> {
    let a = &b.actors[uid];
    // Whoever can slip away does so instead, and shoots.
    let slips = engaged && has_usable_ammo(a) && can_pay(a, SSID_FOOTWORK, 3, 20) && !a.is_rooted();
    let idle = a.flags & FL_IS_THROW != 0 && a.ap < AttackProfile::primary_of(a).ap_cost && threatened(b, uid);
    if slips || !(engaged || idle || is_ranged_ammo_depleted(a)) {
        return None;
    }
    bagged(a, BagWeaponSlot::is_melee)
}

fn can_pay(a: &FlatActor, ssid: u8, ap: i16, fat: i16) -> bool {
    let (ap, fat) = a.slot_ap_fat(ssid, ap, fat);
    a.has_skill_slot(ssid) && !a.is_live_slot_root_unusable(ssid) && a.ap >= ap && a.can_afford_skill_fat(fat)
}

/// Thrown weapons come out for a target in range, unless a fighter can reach the thrower within a turn.
fn missiles(b: &FlatBattleState, uid: usize, engaged: bool) -> Option<(usize, i16)> {
    let a = &b.actors[uid];
    if engaged {
        return None;
    }
    let (i, cost) = bagged(a, |w| w.kind == BAG_WEP_THROWING && w.can_shoot())?;
    let w = &a.bag_weapons[i];
    let range = i32::from(w.min_r)..=i32::from(w.max_r);
    let in_range = |o: &FlatActor| range.contains(&b.map.tile_dist(a.tile, o.tile)) && has_los(&b.map, a.tile, o.tile);
    let affordable = a.ap - cost >= i16::from(w.ap_cost) && a.can_afford_skill_fat(w.fat_cost.into());
    (affordable && foes(b, uid).any(in_range) && !threatened(b, uid)).then_some((i, cost))
}

fn foes(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = &FlatActor> {
    let side = b.actors[uid].side;
    b.actors[..b.n_actors].iter().filter(move |o| o.side != side && o.alive_on_map() && !o.non_combatant())
}

/// A fighter whom nobody holds back can be here within a turn. Two points a tile, as on open ground.
fn threatened(b: &FlatBattleState, uid: usize) -> bool {
    let tile = b.actors[uid].tile;
    foes(b, uid).any(|o| {
        let distance = b.map.tile_dist(o.tile, tile);
        !o.is_ranged() && o.morale != MORALE_FLEEING && !o.is_stunned() && !o.is_rooted()
            && distance <= DANGER_DISTANCE && (distance - 1) * 2 <= i32::from(o.dynamic_ap_max())
            && zoc_count_at(b, o.tile, o.side) < HELD_BACK_ZONES
    })
}
