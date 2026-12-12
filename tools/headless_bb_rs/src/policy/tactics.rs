//! Tactical actions for melee specialists, support and companions.

use super::defense::shield_bash_fat;
use crate::combat::{AttackProfile, calc_hitchance, execute_attack, expected_damage_against};
use crate::hex::zoc_count_at;
use crate::state::*;

pub(super) fn puncture_profile(a: &FlatActor) -> AttackProfile {
    let mut profile = AttackProfile::primary_of(a);
    let (p_ap, p_fat) = a.slot_ap_fat(SSID_PUNCTURE, i16::from(a.puncture_ap), i16::from(a.puncture_fat));
    let (p_rmin, p_rmax) = a.slot_range(SSID_PUNCTURE, 1, 1);
    profile.is_puncture = true;
    profile.is_ranged = false;
    profile.min_r = p_rmin;
    profile.max_r = p_rmax;
    profile.ap_cost = p_ap;
    profile.fat_cost = p_fat;
    profile.fat_is_final = true;
    profile.hit_bonus = -15;
    profile.dir_mult = 1.0;
    profile.arm_mult = 0.0;
    profile
}

pub(super) fn can_ally_escape_under_cover(b: &FlatBattleState, au: usize) -> bool {
    let al = &b.actors[au];
    if !al.alive() || al.is_turn_done != 0 || al.is_stunned() || al.is_rooted() || al.morale == MORALE_FLEEING || al.ap < 2 {
        return false;
    }
    let (fw_ap, fw_fat) = al.slot_ap_fat(SSID_FOOTWORK, 3, 20);
    if (al.skills & SK_FOOTWORK) != 0 && al.ap >= fw_ap && (!al.uses_fatigue() || al.fat + fw_fat <= al.fat_max) {
        return false;
    }
    let nb = al.tile;
    b.map.neighbors[nb as usize].iter().any(|&escape| {
        escape >= 0
            && b.occ_actor[escape as usize] < 0
            && b.map.static_blocked[escape as usize] == 0
            && b.map.bad_terrain[escape as usize] == 0
            && (b.map.levels[escape as usize] - b.map.levels[nb as usize]).abs() <= 1
            && zoc_count_at(b, escape, al.side) == 0
    })
}

fn spawn_warhound_companion(b: &mut FlatBattleState, owner_uid: usize, tile: i16) -> bool {
    if b.n_actors >= MAX_ACTORS || tile < 0 || b.occ_actor[tile as usize] >= 0 || b.map.static_blocked[tile as usize] != 0 {
        return false;
    }
    let side = b.actors[owner_uid].side;
    let orig_side = b.actors[owner_uid].orig_side;
    let nu = b.n_actors;
    let mut m = FlatActor::default();
    m.uid = nu as u16;
    m.side = side;
    m.orig_side = orig_side;
    m.faction = 2;
    m.tile = tile;
    m.flags = FL_ALIVE | FL_SUMMON | FL_BEAST;
    m.morale = MORALE_STEADY;
    m.hp_max = 60;
    m.hp = 60;
    m.body_arm_max = 30;
    m.body_arm = 30;
    m.ap_max = 10;
    m.ap = 10;
    m.fat_max = 120;
    m.msk = 55;
    m.r1_msk_unbaked = 55.0;
    m.mdef = 20;
    m.r1_mdef_unbaked = 20.0;
    m.rdef = 15;
    m.r1_rdef_unbaked = 15.0;
    m.init = 125;
    m.dmg_min = 20;
    m.dmg_max = 35;
    m.arm_mult = 0.60;
    m.dir_mult = 0.25;
    m.pri_ap = 3;
    m.pri_fat = 6;
    m.skills = SK_PRIMARY_MELEE;
    b.actors[nu] = m;
    b.occ_actor[tile as usize] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    true
}

pub(super) fn apply_gen82_tactics(b: &mut FlatBattleState, uid: usize, foes: &[usize], zoc: i32, _nearest: i32) -> Option<u8> {
    let a = b.actors[uid];
    if a.is_rooted() || (a.effects & EFF_COVERED_BY_ALLY) != 0 {
        return None;
    }
    // P10: Companion warhound unleash vs Ghost/Banshee (<=2 tiles) or unacted Orc Berserker threatening fragile ally!
    if (a.flags2 & FL2_HAS_UNLEASH_PET) != 0 && b.n_actors < MAX_ACTORS && a.ap >= 3 {
        let pet_fat = a.active_skill_fat_cost(15);
        if !a.uses_fatigue() || a.fat + pet_fat <= a.fat_max {
            let mut urgent_foes: [usize; 8] = [0; 8];
            let mut n_urg = 0usize;
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.morale == MORALE_FLEEING || b.map.tile_dist(a.tile, fe.tile) > 2 || n_urg >= 8 {
                    continue;
                }
                if (fe.flags2 & (FL2_IS_ENEMY_GHOST | FL2_PALE_GHOST)) != 0 {
                    urgent_foes[n_urg] = fi;
                    n_urg += 1;
                } else if (fe.flags2 & FL2_IS_ORC_BERSERKER) != 0 && fe.is_turn_done == 0 && !fe.is_rooted() {
                    let threatens_frag = (0..b.n_actors).any(|ai| {
                        let al = &b.actors[ai];
                        al.alive() && al.side == a.side && !al.has_shield() && (al.flags & FL_SUMMON) == 0
                            && (al.is_ranged() || al.hp_pct() <= 0.55)
                            && b.map.tile_dist(a.tile, al.tile) <= 2 && b.map.tile_dist(al.tile, fe.tile) <= 2
                    });
                    if threatens_frag {
                        urgent_foes[n_urg] = fi;
                        n_urg += 1;
                    }
                }
            }
            if n_urg > 0 {
                let mut best_pt: i16 = -1;
                let mut best_psc = -9999.0f32;
                for d in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][d];
                    if nb < 0 || b.occ_actor[nb as usize] >= 0 || b.map.static_blocked[nb as usize] != 0
                        || (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() > 1
                    {
                        continue;
                    }
                    let mut adj_foes = 0i32;
                    let mut adj_allies = 0i32;
                    for d2 in 0..6 {
                        let n2 = b.map.neighbors[nb as usize][d2];
                        if n2 >= 0 && b.occ_actor[n2 as usize] >= 0 && (b.map.levels[n2 as usize] - b.map.levels[nb as usize]).abs() <= 1 {
                            let occ = &b.actors[b.occ_actor[n2 as usize] as usize];
                            if occ.alive() {
                                if occ.side == a.side { adj_allies += 1; }
                                else if occ.morale != MORALE_FLEEING { adj_foes += 1; }
                            }
                        }
                    }
                    let touches_urg = urgent_foes[..n_urg].iter().any(|&ufi| {
                        let uft = b.actors[ufi].tile;
                        b.map.tile_dist(nb, uft) == 1 && (b.map.levels[nb as usize] - b.map.levels[uft as usize]).abs() <= 1
                    });
                    if !touches_urg || adj_foes >= 3 {
                        continue;
                    }
                    let sc = 60.0 + (adj_allies.min(3) as f32) * 6.0 + if adj_foes == 1 { 28.0 } else { 14.0 };
                    if sc > best_psc {
                        best_psc = sc;
                        best_pt = nb;
                    }
                }
                if best_pt >= 0 && spawn_warhound_companion(b, uid, best_pt) {
                    b.actors[uid].ap -= 3;
                    if b.actors[uid].uses_fatigue() {
                        b.actors[uid].fat = (b.actors[uid].fat + pet_fat).min(b.actors[uid].fat_max);
                    }
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].flags2 &= !FL2_HAS_UNLEASH_PET;
                    return Some(1);
                }
            }
        }
    }

    let primary = AttackProfile::primary_of(&a);
    // P4/P5: Shield Bash / Knock Back vs unacted 2H threat when `zoc == 1`, ample stamina, and not breaking allied melee DPS!
    if zoc == 1 && !a.is_ranged() && a.has_shield() && a.ap >= 4 {
        for &target in foes {
            let e = b.actors[target];
            if b.map.tile_dist(a.tile, e.tile) != 1
                || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() > 1
                || e.is_turn_done != 0 || e.is_stunned() || e.morale == MORALE_FLEEING || !e.is_2h() || e.is_ranged()
            {
                continue;
            }
            let expected_hp = expected_damage_against(b, uid, target, &primary).0;
            if expected_hp * (calc_hitchance(b, uid, target, &primary) as f32 / 100.0) >= 11.0 {
                continue;
            }
            if (a.skills & SK_SHIELD_BASH) != 0 && e.daze_turns == 0 && (e.flags2 & FL2_IMM_DAZE) == 0 {
                let mut profile = primary;
                profile.is_shield_bash = true;
                profile.fat_cost = shield_bash_fat(&a);
                profile.ap_cost = 4;
                profile.hit_bonus = 25;
                let bash_f = a.active_skill_fat_cost(profile.fat_cost);
                let ok_fat = !a.uses_fatigue() || a.fat + bash_f + 22 <= a.fat_max;
                if ok_fat && calc_hitchance(b, uid, target, &profile) >= 50 {
                    execute_attack(b, uid, target, &profile);
                    return Some(1);
                }
            } else if (a.skills & SK_KNOCK_BACK) != 0 && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0 {
                let kb_f = a.active_skill_fat_cost(20);
                let ok_fat = !a.uses_fatigue() || a.fat + kb_f + 22 <= a.fat_max;
                let ally_ready = (0..b.n_actors).any(|ai| {
                    let al = &b.actors[ai];
                    ai != uid && al.alive() && al.side == a.side && al.is_turn_done == 0
                        && !al.is_stunned() && !al.is_ranged() && !al.is_chief()
                        && b.map.tile_dist(al.tile, e.tile) <= (al.pri_max_r.max(1) as i32)
                });
                if ok_fat && !ally_ready {
                    let mut has_push = false;
                    for d_p in 0..6 {
                        if b.map.neighbors[a.tile as usize][d_p] == e.tile {
                            let pt = b.map.neighbors[e.tile as usize][d_p];
                            if pt >= 0 && b.occ_actor[pt as usize] < 0 && b.map.static_blocked[pt as usize] == 0
                                && (b.map.levels[pt as usize] - b.map.levels[e.tile as usize]) <= 1
                            {
                                has_push = true;
                            }
                            break;
                        }
                    }
                    if has_push {
                        let mut profile = primary;
                        profile.is_knockback = true;
                        profile.ap_cost = 4;
                        profile.fat_cost = 20;
                        profile.hit_bonus = 25;
                        profile.dmg_mult = 0.0;
                        if calc_hitchance(b, uid, target, &profile) >= 50 {
                            execute_attack(b, uid, target, &profile);
                            return Some(1);
                        }
                    }
                }
            }
        }
    }
    None
}
