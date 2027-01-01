//! Charge and weapon swap execution, including changes to skill slots.

use super::actions::{
    QH_SUB_BAG_DAGGER, QH_SUB_BAG_HANDGONNE, QH_SUB_BAG_POLEARM, QH_SUB_BAG_THROW,
    QH_SUB_STOW_NET,
};
use super::threat::enemy_threat_score;
use crate::combat::{AttackProfile, execute_attack};
use crate::hex::zoc_count_at;
use crate::state::*;

/// Firing discharges the weapon. Reloading spends exactly one reserve
/// round, including on a miss and regardless of the size of a gun volley.
pub(crate) fn reload_weapon(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some((ap, fatigue)) = a.reload_quote() else { return false };
    if !a.alive_on_map() || a.is_stunned() || a.is_sleeping() || a.is_captive() || a.is_swallowed()
        || a.ap < ap || !a.can_afford_skill_fat(fatigue) || crate::hex::actor_zoc_count_at(b, uid, a.tile) > 0 {
        return false;
    }
    #[cfg(feature = "decision-trace")]
    super::observation::mark(b, uid, None,
        if a.flags2 & FL2_HAS_FIREARM != 0 { "actives.reload_handgonne" } else { "actives.reload_bolt" },
        uid as i16, a.tile);
    let a = &mut b.actors[uid];
    a.ap -= ap;
    a.spend_skill_fat(fatigue);
    a.flags |= FL_IS_LOADED;
    a.ammo -= 1;
    a.used_skill = 1;
    crate::combat::on_non_free_skill_executed(b, uid, ap, false, false, false, false, false);
    true
}

/// Validate Reforged `actives.rf_swordmaster_charge` (`Juggernaut Charge`) from `uid` onto empty `dest_tile` (`dist 1..=2`).
pub fn juggernaut_charge_info(b: &FlatBattleState, uid: usize, dest_tile: i16) -> Option<(usize, usize)> {
    if uid >= b.n_actors || dest_tile < 0 || (dest_tile as usize) >= b.map.n_tiles {
        return None;
    }
    let a = &b.actors[uid];
    let (jc_ap, jc_fat) = a.slot_ap_fat(SSID_SWORDMASTER_CHARGE, 5, 25);
    let (jc_rmin, jc_rmax) = a.slot_range(SSID_SWORDMASTER_CHARGE, 1, 2);
    if !a.alive()
        || a.is_airborne()
        || a.mount.is_cavalry()
        || a.tile < 0
        || (a.skills & SK_JUGGERNAUT_CHARGE) == 0
        || !a.is_2h()
        || (a.flags2 & FL2_HAS_SWORD_WEP) == 0
        || (a.flags2 & FL2_FENCING_SWORD) != 0
        || a.disarm_turns > 0
        || a.is_rooted()
        || a.ap < jc_ap
        || !a.can_afford_skill_fat(jc_fat)
        || zoc_count_at(b, a.tile, a.side) > 0
    {
        return None;
    }
    let du = dest_tile as usize;
    if b.occ_actor[du] >= 0 || b.map.static_blocked[du] != 0 {
        return None;
    }
    let orig = a.tile;
    let dist = b.map.tile_dist(orig, dest_tile);
    if dist < jc_rmin || dist > jc_rmax || (b.map.levels[du] - b.map.levels[orig as usize]).abs() > 1 {
        return None;
    }
    if dist == 2 {
        let mut clear_mid = false;
        for d in 0..6 {
            let mid = b.map.neighbors[orig as usize][d];
            if mid < 0 || b.map.tile_dist(mid, dest_tile) != 1 {
                continue;
            }
            let mu = mid as usize;
            if b.map.static_blocked[mu] == 0
                && (b.map.levels[mu] - b.map.levels[orig as usize]).abs() <= 1
                && zoc_count_at(b, mid, a.side) == 0
            {
                clear_mid = true;
                break;
            }
        }
        if !clear_mid {
            return None;
        }
    }
    let mut best_foe: Option<usize> = None;
    let mut best_sc = -1e9f32;
    let mut n_adj = 0usize;
    for d in 0..6 {
        let nb = b.map.neighbors[du][d];
        if nb < 0 || b.occ_actor[nb as usize] < 0 {
            continue;
        }
        let eu = b.occ_actor[nb as usize] as usize;
        let e = &b.actors[eu];
        if e.alive() && !e.non_combatant() && e.side != a.side && (b.map.levels[nb as usize] - b.map.levels[du]).abs() <= 1 {
            n_adj += 1;
            let s = enemy_threat_score(e) + (1.0 - e.hp_pct()) * 35.0;
            if s > best_sc {
                best_sc = s;
                best_foe = Some(eu);
            }
        }
    }
    best_foe.map(|fu| (fu, n_adj))
}

/// Execute `actives.rf_swordmaster_charge`: grants `EFF_INDOMITABLE`, moves to `dest_tile`, staggers all adjacent enemies, and strikes at `1.5x` damage!
pub fn execute_juggernaut_charge(b: &mut FlatBattleState, uid: usize, dest_tile: i16, pref_tgt: i16) -> bool {
    let Some((fallback_foe, _)) = juggernaut_charge_info(b, uid, dest_tile) else {
        return false;
    };
    let old_tile = b.actors[uid].tile;
    let dist = b.map.tile_dist(old_tile, dest_tile).clamp(1, 2) as i8;
    let (jc_ap, jc_fat) = b.actors[uid].slot_ap_fat(SSID_SWORDMASTER_CHARGE, 5, 25);
    b.actors[uid].ap -= jc_ap;
    b.actors[uid].spend_skill_fat(jc_fat);
    b.actors[uid].used_skill = 1;
    b.actors[uid].effects = (b.actors[uid].effects & !EFF_COVERED_BY_ALLY) | EFF_INDOMITABLE;
    b.occ_actor[old_tile as usize] = -1;
    b.occ_actor[dest_tile as usize] = uid as i16;
    b.actors[uid].tile = dest_tile;
    b.actors[uid].tiles_moved = b.actors[uid].tiles_moved.saturating_add(dist);
    b.actors[uid].deep_cuts_target_uid = -1;
    b.refresh_dynamic_auras();
    crate::combat::on_non_free_skill_executed(b, uid, jc_ap, true, false, false, false, false);

    let side = b.actors[uid].side;
    let du = dest_tile as usize;
    let mut strike_uid = fallback_foe;
    for d in 0..6 {
        let nb = b.map.neighbors[du][d];
        if nb < 0 || b.occ_actor[nb as usize] < 0 {
            continue;
        }
        let eu = b.occ_actor[nb as usize] as usize;
        if b.actors[eu].alive() && !b.actors[eu].non_combatant() && b.actors[eu].side != side
            && (b.map.levels[nb as usize] - b.map.levels[du]).abs() <= 1
        {
            b.stagger(eu);
            if eu as i16 == pref_tgt {
                strike_uid = eu;
            }
        }
    }
    if b.actors[uid].alive() && b.actors[strike_uid].alive() {
        let mut p = AttackProfile::primary_of(&b.actors[uid]);
        p.ap_cost = 0;
        p.fat_cost = 0;
        p.min_r = 1;
        p.max_r = 1;
        p.dmg_mult *= 1.5;
        execute_attack(b, uid, strike_uid, &p);
    }
    true
}

/// Check the full cost of attacking after drawing a one-handed backup.
pub(super) fn can_draw_sidearm(a: &FlatActor) -> bool {
    if a.flags & FL_BAG_1H_MELEE == 0 || a.n_bag_weapons != 1 || !a.is_ranged()
        || a.perks & PERK_QUICK_HANDS == 0 || a.quick_hands_spent != 0 || a.has_shield()
        || a.sim_swapped_in_turn != 0 || !a.alive_on_map() || a.is_turn_done != 0
        || a.is_stunned() || a.is_sleeping() || a.is_swallowed() || a.disarm_turns > 0 {
        return false;
    }
    let w = &a.bag_weapons[0];
    w.kind == BAG_WEP_OTHER_MELEE && w.flags & (BAG_FL_RANGED | BAG_FL_2H | BAG_FL_BOW | BAG_FL_XBOW) == 0
        && w.min_r == 1 && w.max_r == 1 && w.ap_cost > 0 && a.ap >= w.ap_cost as i16
        && a.can_afford_skill_fat(w.fat_cost as i16)
}

/// Execute a tactical weapon/tool swap (kind 45, sub-mode in dest_tile).
pub fn execute_qh_swap(b: &mut FlatBattleState, uid: usize, sub_mode: i16) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    if sub_mode == super::QH_SUB_LANCE {
        return super::cavalry::change_weapon(b, uid);
    }
    if sub_mode == super::QH_SUB_SIDEARM {
        if !can_draw_sidearm(&b.actors[uid]) { return false; }
        let actor = &mut b.actors[uid];
        actor.draw_from_bag(0);
        actor.flags &= !FL_BAG_1H_MELEE;
        actor.swapped_round = b.round;
        b.refresh_dynamic_auras();
        return true;
    }
    let a = b.actors[uid];
    let has_qh = (a.perks & PERK_QUICK_HANDS) != 0;
    let has_hyb = (a.perks & PERK_HYBRIDIZATION) != 0;
    let hyb_ok = has_hyb
        && (sub_mode == QH_SUB_BAG_THROW
            || (sub_mode != QH_SUB_STOW_NET && (a.flags & FL_IS_THROW) != 0));
    if !a.alive()
        || (!has_qh && !hyb_ok)
        || a.quick_hands_spent != 0
        || a.has_shield()
    {
        return false;
    }
    let swapped = match sub_mode {
        QH_SUB_STOW_NET => {
            if (a.skills & SK_THROW_NET) == 0 || (a.flags2 & FL2_HAS_OFFHAND_NET) == 0 || a.is_2h() {
                return false;
            }
            let act = &mut b.actors[uid];
            act.skills &= !SK_THROW_NET;
            act.bag_nets = act.bag_nets.max(u8::from(act.flags & FL_BAG_NET != 0)).saturating_add(1);
            act.flags |= FL_BAG_NET;
            act.let_go_of_net();
            act.set_double_grip(true);
            act.quick_hands_spent = 1;
            act.sim_swapped_in_turn = 1;
            act.passing_step_ready = 0;
            act.double_strike_active = 0;
            act.break_rhythm();
            act.deep_cuts_target_uid = -1;
            act.opp_primed = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            true
        }
        QH_SUB_BAG_POLEARM => {
            // Reforged Quick Hands: 2H melee <-> 2H melee is 4 AP (forbidden here); 1H / 2H-ranged -> 2H Polearm is 0 AP!
            if (a.flags & FL_BAG_POLEARM) == 0 || (a.is_2h() && !a.is_ranged()) {
                return false;
            }
            let act = &mut b.actors[uid];
            act.stow_lance();
            let slot_idx = (0..(act.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| act.bag_weapons[k].kind == BAG_WEP_REACH_2H);
            let old_bw = BagWeaponSlot {
                kind: if (act.flags2 & FL2_HAS_FIREARM) != 0 {
                    BAG_WEP_HANDGONNE
                } else if (act.flags & FL_IS_THROW) != 0 {
                    BAG_WEP_THROWING
                } else if (act.flags2 & FL2_HAS_DAGGER_WEP) != 0 {
                    BAG_WEP_DAGGER
                } else if (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                    BAG_WEP_REACH_2H
                } else {
                    BAG_WEP_OTHER_MELEE
                },
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r.max(1) as u8,
                max_r: act.pri_max_r.max(1) as u8,
                hit_bonus: act.pri_hit_b,
                dmg_min: act.dmg_min,
                dmg_max: act.dmg_max,
                arm_mult_pct: (act.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                ammo: act.ammo.max(0) as u8,
                flags: (if act.is_2h() { BAG_FL_2H } else { 0 })
                    | (if act.is_ranged() { BAG_FL_RANGED } else { 0 })
                    | (if (act.flags & FL_IS_LOADED) != 0 { BAG_FL_LOADED } else { 0 }),
                make: 0,
            };
            if (act.flags2 & FL2_HAS_FIREARM) != 0 && (act.flags & FL_IS_LOADED) != 0 {
                act.flags2 |= FL2_BAG_HANDGONNE;
            }
            act.flags = (act.flags
                & !(FL_BAG_POLEARM | FL_IS_RANGED | FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW | FL_IS_LOADED | FL_HAS_CLEAVER_WEP))
                | FL_IS_2H
                | FL_HAS_POLEARM_WEP;
            act.flags2 &= !(FL2_HAS_FIREARM
                | FL2_HAS_DAGGER_WEP
                | FL2_HAS_SWORD_WEP
                | FL2_HAS_HAMMER_WEP
                | FL2_HAS_MACE_WEP
                | FL2_HAS_SPEAR_WEP
                | FL2_HAS_FLAIL_WEP
                | FL2_FENCING_SWORD);
            act.pri_is_axe_chop = 0;
            act.pri_is_pierce = 0;
            act.skills = (act.skills & !(SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE | SK_AIMED_SHOT | SK_TAKE_AIM)) | SK_PRIMARY_MELEE;
            act.live_spear_zero_baked = 0;
            if let Some(si) = slot_idx {
                let bw = act.bag_weapons[si];
                act.bag_weapons[si] = old_bw;
                act.pri_ap = bw.ap_cost.max(3);
                act.pri_fat = bw.fat_cost.max(0);
                act.pri_min_r = bw.min_r.max(1) as i8;
                act.pri_max_r = bw.max_r.max(2) as i8;
                act.ideal_range = act.pri_max_r;
                act.pri_hit_b = bw.hit_bonus;
                act.dmg_min = bw.dmg_min.max(10);
                act.dmg_max = bw.dmg_max.max(act.dmg_min);
                act.arm_mult = if bw.arm_mult_pct > 0 { (bw.arm_mult_pct as f32) * 0.01 } else { 1.20 };
                act.dir_mult = if bw.dir_mult_pct > 0 { (bw.dir_mult_pct as f32) * 0.01 } else { 0.30 };
            } else {
                act.pri_ap = if (act.perks & PERK_MAST_POLEARM) != 0 { 5 } else { 6 };
                act.pri_fat = 14;
                act.pri_min_r = 1;
                act.pri_max_r = 2;
                act.ideal_range = 2;
                act.dmg_min = act.dmg_min.max(46);
                act.dmg_max = act.dmg_max.max(66);
                act.arm_mult = act.arm_mult.max(1.20);
                act.dir_mult = 0.30;
            }
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PRIMARY_MELEE,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.quick_hands_spent = 1;
            act.sim_swapped_in_turn = 1;
            act.talents.empty_hands();
            act.passing_step_ready = 0;
            act.double_strike_active = 0;
            act.break_rhythm();
            act.deep_cuts_target_uid = -1;
            act.opp_primed = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            true
        }
        QH_SUB_BAG_DAGGER => {
            if (a.flags2 & FL2_BAG_DAGGER) == 0 {
                return false;
            }
            let act = &mut b.actors[uid];
            act.stow_lance();
            let slot_idx = (0..(act.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| act.bag_weapons[k].kind == BAG_WEP_DAGGER);
            let old_bw = BagWeaponSlot {
                kind: if (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                    BAG_WEP_REACH_2H
                } else if (act.flags2 & FL2_HAS_FIREARM) != 0 {
                    BAG_WEP_HANDGONNE
                } else if (act.flags & FL_IS_THROW) != 0 {
                    BAG_WEP_THROWING
                } else {
                    BAG_WEP_OTHER_MELEE
                },
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r.max(1) as u8,
                max_r: act.pri_max_r.max(1) as u8,
                hit_bonus: act.pri_hit_b,
                dmg_min: act.dmg_min,
                dmg_max: act.dmg_max,
                arm_mult_pct: (act.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                ammo: act.ammo.max(0) as u8,
                flags: (if act.is_2h() { BAG_FL_2H } else { 0 })
                    | (if act.is_ranged() { BAG_FL_RANGED } else { 0 })
                    | (if (act.flags & FL_IS_LOADED) != 0 { BAG_FL_LOADED } else { 0 }),
                make: 0,
            };
            if act.is_2h() && !act.is_ranged() && (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                act.flags |= FL_BAG_POLEARM;
            }
            act.flags &= !(FL_IS_2H | FL_IS_RANGED | FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW | FL_HAS_POLEARM_WEP | FL_HAS_CLEAVER_WEP);
            act.flags2 = (act.flags2
                & !(FL2_BAG_DAGGER
                    | FL2_HAS_FIREARM
                    | FL2_HAS_SWORD_WEP
                    | FL2_HAS_HAMMER_WEP
                    | FL2_HAS_MACE_WEP
                    | FL2_HAS_SPEAR_WEP
                    | FL2_HAS_FLAIL_WEP
                    | FL2_FENCING_SWORD))
                | FL2_HAS_DAGGER_WEP;
            act.pri_is_axe_chop = 0;
            act.pri_is_pierce = 1;
            act.skills = (act.skills & !(SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE)) | SK_PRIMARY_MELEE | SK_PUNCTURE;
            act.live_spear_zero_baked = 0;
            if let Some(si) = slot_idx {
                let bw = act.bag_weapons[si];
                act.bag_weapons[si] = old_bw;
                act.pri_ap = bw.ap_cost.max(3);
                act.pri_fat = bw.fat_cost.max(0);
                act.pri_min_r = bw.min_r.max(1) as i8;
                act.pri_max_r = bw.max_r.max(1) as i8;
                act.ideal_range = act.pri_max_r;
                act.pri_hit_b = bw.hit_bonus;
                act.dmg_min = bw.dmg_min.max(10);
                act.dmg_max = bw.dmg_max.max(act.dmg_min);
                act.arm_mult = if bw.arm_mult_pct > 0 { (bw.arm_mult_pct as f32) * 0.01 } else { 0.70 };
                act.dir_mult = if bw.dir_mult_pct > 0 { (bw.dir_mult_pct as f32) * 0.01 } else { 0.20 };
            } else {
                act.pri_ap = 4;
                act.pri_fat = 8;
                act.pri_min_r = 1;
                act.pri_max_r = 1;
                act.ideal_range = 1;
            }
            act.puncture_ap = if (act.perks2 & PERK2_MAST_DAGGER) != 0 { 3 } else { 4 };
            act.puncture_fat = if (act.perks2 & PERK2_MAST_DAGGER) != 0 { 15 } else { 20 };
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PRIMARY_MELEE,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PUNCTURE,
                ap_cost: act.puncture_ap,
                fat_cost: act.puncture_fat,
                min_r: 1,
                max_r: 1,
                hit_bonus: -15,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
                dir_mult_pct: 100,
                sec_flags: 0,
            });
            if (act.skills & SK_THROW_NET) == 0 && (act.flags2 & FL2_GAINED_DOUBLE_GRIP) == 0 && a.is_2h() {
                act.melee_mult *= 1.25;
                act.flags2 |= FL2_GAINED_DOUBLE_GRIP;
            }
            act.quick_hands_spent = 1;
            act.sim_swapped_in_turn = 1;
            act.talents.empty_hands();
            act.passing_step_ready = 0;
            act.double_strike_active = 0;
            act.break_rhythm();
            act.deep_cuts_target_uid = -1;
            act.opp_primed = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            true
        }
        QH_SUB_BAG_THROW => {
            if (a.flags2 & FL2_BAG_THROW_AXE) == 0 && (a.flags & FL_BAG_JAVELIN) == 0 {
                return false;
            }
            let act = &mut b.actors[uid];
            act.stow_lance();
            let slot_idx = (0..(act.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| act.bag_weapons[k].kind == BAG_WEP_THROWING);
            let is_taxe = slot_idx.map_or((a.flags2 & FL2_BAG_THROW_AXE) != 0, |si| {
                let m = act.bag_weapons[si].make & 0x3FF;
                if m != 0 { (m & (1 << 9)) != 0 } else { (a.flags2 & FL2_BAG_THROW_AXE) != 0 }
            });
            let is_tspear = slot_idx.is_some_and(|si| act.bag_weapons[si].is_throwing_spear());
            let old_sh_break = act.has_equipped_throw_spear();
            let old_bw = BagWeaponSlot {
                kind: if (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                    BAG_WEP_REACH_2H
                } else if (act.flags2 & FL2_HAS_FIREARM) != 0 {
                    BAG_WEP_HANDGONNE
                } else if (act.flags2 & FL2_HAS_DAGGER_WEP) != 0 {
                    BAG_WEP_DAGGER
                } else {
                    BAG_WEP_OTHER_MELEE
                },
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r.max(1) as u8,
                max_r: act.pri_max_r.max(1) as u8,
                hit_bonus: act.pri_hit_b,
                dmg_min: act.dmg_min,
                dmg_max: act.dmg_max,
                arm_mult_pct: (act.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                ammo: act.ammo.max(0) as u8,
                flags: (if act.is_2h() { BAG_FL_2H } else { 0 })
                    | (if act.is_ranged() { BAG_FL_RANGED } else { 0 })
                    | (if (act.flags & FL_IS_LOADED) != 0 { BAG_FL_LOADED } else { 0 })
                    | (if old_sh_break { BAG_FL_SHIELD_BREAK } else { 0 }),
                make: BagWeaponSlot::make_of(act.weapon_types(), Some(act.wep_reach)),
            };
            if act.is_2h() && !act.is_ranged() && (act.flags & FL_HAS_POLEARM_WEP) != 0 {
                act.flags |= FL_BAG_POLEARM;
            }
            act.flags = (act.flags
                & !(FL_IS_2H | FL_IS_BOW | FL_IS_XBOW | FL_BAG_JAVELIN | FL_HAS_POLEARM_WEP | FL_HAS_CLEAVER_WEP))
                | FL_IS_RANGED
                | FL_IS_THROW;
            act.flags2 &= !(FL2_BAG_THROW_AXE
                | FL2_HAS_FIREARM
                | FL2_HAS_DAGGER_WEP
                | FL2_HAS_SWORD_WEP
                | FL2_HAS_HAMMER_WEP
                | FL2_HAS_MACE_WEP
                | FL2_HAS_SPEAR_WEP
                | FL2_HAS_FLAIL_WEP
                | FL2_FENCING_SWORD);
            act.pri_is_axe_chop = 0;
            act.skills = (act.skills & !SK_FIRE_HANDGONNE) | SK_PRIMARY_RANGED;
            act.live_spear_zero_baked = 0;
            let dmeta = if let Some(si) = slot_idx {
                let bw = act.bag_weapons[si];
                act.bag_weapons[si] = old_bw;
                act.pri_ap = bw.ap_cost.max(3);
                act.pri_fat = bw.fat_cost.max(0);
                act.pri_min_r = bw.min_r.max(2) as i8;
                act.pri_max_r = bw.max_r.max(3) as i8;
                act.pri_hit_b = bw.hit();
                act.pri_dist_pen = -15;
                act.ideal_range = act.pri_max_r.min(3);
                act.dmg_min = bw.dmg_min.max(15);
                act.dmg_max = bw.dmg_max.max(act.dmg_min);
                act.ammo = if bw.ammo > 0 { bw.ammo as i8 } else { act.ammo.max(3) };
                act.pri_is_pierce = if is_taxe { 0 } else { 1 };
                act.arm_mult = if bw.arm_mult_pct > 0 { (bw.arm_mult_pct as f32) * 0.01 } else if is_taxe { 1.30 } else { 0.85 };
                act.dir_mult = if bw.dir_mult_pct > 0 { (bw.dir_mult_pct as f32) * 0.01 } else if is_taxe { 0.35 } else { 0.45 };
                bw.damage_meta()
            } else {
                act.pri_ap = 4;
                act.pri_fat = 10;
                act.pri_min_r = 2;
                act.pri_max_r = 4;
                act.pri_hit_b = if is_taxe { 15 } else { 20 };
                act.pri_dist_pen = -15;
                act.ideal_range = 3;
                act.ammo = act.ammo.max(3);
                act.pri_is_pierce = if is_taxe { 0 } else { 1 };
                act.arm_mult = if is_taxe { 1.30 } else { 0.85 };
                act.dir_mult = if is_taxe { 0.35 } else { 0.45 };
                SDMG_KNOWN | SDMG_IS_WEAPON | if is_taxe { SDMG_CUTTING } else { SDMG_PIERCING }
            };
            act.sh_dmg = if is_tspear { 32 } else { 24 };
            act.push_skill_slot_with_meta(
                SkillSlot {
                    ssid: SSID_PRIMARY_RANGED,
                    ap_cost: act.pri_ap,
                    fat_cost: act.pri_fat,
                    min_r: act.pri_min_r,
                    max_r: act.pri_max_r,
                    hit_bonus: act.pri_hit_b,
                    dmg_mult_pct: 100,
                    arm_mult_pct: 0,
                    flags: SSLOT_FL_ATK | SSLOT_FL_RANGED | SSLOT_FL_USABLE,
                    dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                    sec_flags: 0,
                }
                .with_sec_flags16(if is_tspear { SEC_FL_SHIELD_BREAK } else { 0 }),
                dmeta,
            );
            act.quick_hands_spent = 1;
            act.sim_swapped_in_turn = 1;
            act.talents.empty_hands();
            act.passing_step_ready = 0;
            act.double_strike_active = 0;
            act.break_rhythm();
            act.deep_cuts_target_uid = -1;
            act.opp_primed = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            true
        }
        QH_SUB_BAG_HANDGONNE => {
            // Reforged `perk_quick_hands`: 2H Ranged <-> 2H Ranged has `twoHandedItemsCount == 0` -> 0 AP!
            if (a.flags2 & FL2_BAG_HANDGONNE) == 0 || (a.is_2h() && !a.is_ranged()) {
                return false;
            }
            let act = &mut b.actors[uid];
            act.stow_lance();
            let slot_idx = (0..(act.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| act.bag_weapons[k].kind == BAG_WEP_HANDGONNE);
            let old_bw = BagWeaponSlot {
                kind: if (act.flags2 & FL2_HAS_FIREARM) != 0 {
                    BAG_WEP_HANDGONNE
                } else if (act.flags & FL_IS_THROW) != 0 {
                    BAG_WEP_THROWING
                } else if (act.flags2 & FL2_HAS_DAGGER_WEP) != 0 {
                    BAG_WEP_DAGGER
                } else {
                    BAG_WEP_OTHER_MELEE
                },
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r.max(1) as u8,
                max_r: act.pri_max_r.max(1) as u8,
                hit_bonus: act.pri_hit_b,
                dmg_min: act.dmg_min,
                dmg_max: act.dmg_max,
                arm_mult_pct: (act.arm_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                ammo: act.ammo.max(0) as u8,
                flags: (if act.is_2h() { BAG_FL_2H } else { 0 })
                    | (if act.is_ranged() { BAG_FL_RANGED } else { 0 })
                    | (if (act.flags & FL_IS_LOADED) != 0 { BAG_FL_LOADED } else { 0 }),
                make: 0,
            };
            act.flags = (act.flags
                & !(FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW | FL_HAS_POLEARM_WEP | FL_HAS_CLEAVER_WEP))
                | FL_IS_2H
                | FL_IS_RANGED
                | FL_IS_LOADED;
            act.flags2 = (act.flags2
                & !(FL2_BAG_HANDGONNE
                    | FL2_HAS_DAGGER_WEP
                    | FL2_HAS_SWORD_WEP
                    | FL2_HAS_HAMMER_WEP
                    | FL2_HAS_MACE_WEP
                    | FL2_HAS_SPEAR_WEP
                    | FL2_HAS_FLAIL_WEP
                    | FL2_FENCING_SWORD))
                | FL2_HAS_FIREARM;
            act.pri_is_axe_chop = 0;
            act.skills |= SK_PRIMARY_RANGED | SK_FIRE_HANDGONNE | SK_RELOAD;
            act.live_spear_zero_baked = 0;
            if let Some(si) = slot_idx {
                let bw = act.bag_weapons[si];
                act.bag_weapons[si] = old_bw;
                act.pri_ap = bw.ap_cost.max(2);
                act.pri_fat = bw.fat_cost.max(0);
                act.pri_min_r = bw.min_r.max(1) as i8;
                act.pri_max_r = bw.max_r.max(2) as i8;
                act.pri_hit_b = bw.hit_bonus;
                act.dmg_min = bw.dmg_min.max(25);
                act.dmg_max = bw.dmg_max.max(act.dmg_min);
                act.arm_mult = if bw.arm_mult_pct > 0 { (bw.arm_mult_pct as f32) * 0.01 } else { 0.90 };
                act.dir_mult = if bw.dir_mult_pct > 0 { (bw.dir_mult_pct as f32) * 0.01 } else { 0.25 };
                act.ammo = if bw.ammo > 0 { bw.ammo as i8 } else { act.ammo.max(4) };
                if (bw.flags & BAG_FL_LOADED) == 0 {
                    act.flags &= !FL_IS_LOADED;
                }
            } else {
                act.pri_ap = 3;
                act.pri_fat = if act.side == 1 { 4 } else { 5 };
                act.pri_min_r = 2;
                act.pri_max_r = 2;
                act.ammo = act.ammo.max(4);
            }
            act.push_skill_slot(SkillSlot {
                ssid: SSID_FIRE_HANDGONNE,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_AOE | SSLOT_FL_RANGED | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.push_skill_slot(SkillSlot {
                ssid: SSID_PRIMARY_RANGED,
                ap_cost: act.pri_ap,
                fat_cost: act.pri_fat,
                min_r: act.pri_min_r,
                max_r: act.pri_max_r,
                hit_bonus: act.pri_hit_b,
                dmg_mult_pct: 100,
                arm_mult_pct: 0,
                flags: SSLOT_FL_ATK | SSLOT_FL_RANGED | SSLOT_FL_USABLE,
                dir_mult_pct: (act.dir_mult * 100.0).round().clamp(0.0, 255.0) as u8,
                sec_flags: 0,
            });
            act.quick_hands_spent = 1;
            act.sim_swapped_in_turn = 1;
            act.talents.empty_hands();
            act.passing_step_ready = 0;
            act.double_strike_active = 0;
            act.break_rhythm();
            act.deep_cuts_target_uid = -1;
            act.opp_primed = 0;
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            true
        }
        _ => false,
    };
    // Throwing weapon swaps preserve the movement stacks.
    if swapped && (sub_mode == QH_SUB_STOW_NET || (sub_mode != QH_SUB_BAG_THROW && a.flags & FL_IS_THROW == 0)) {
        b.actors[uid].va_tiles = 0;
    }
    swapped
}
