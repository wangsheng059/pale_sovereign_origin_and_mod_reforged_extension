//! Tactical actions for melee specialists, support and companions.

use super::defense::shield_bash_fat;
use super::support::spawn_pet_from_profile;
use crate::combat::{AttackProfile, calc_hitchance, execute_attack, expected_damage_against, walk_along};
use crate::hex::zoc_count_at;
use crate::state::*;

pub fn puncture_profile(a: &FlatActor) -> AttackProfile {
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

/// The kraken nobody of the company may stand next to when its turn comes: it devours them, armor and all.
/// One that a blow or two will finish is no longer shunned.
pub(super) fn maw_to_shun(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    let k = b.actors[..b.n_actors].iter().position(|k| k.beast.kind == BeastKind::Kraken && k.alive_on_map() && k.side != a.side)?;
    (b.actors[k].hp > 2 * a.dmg_max && !b.has_own_ai(uid)).then_some(k)
}

/// Steps out of the reach of the maw, to where another foe can be struck if there is such a place.
pub(super) fn leave_the_maw(b: &mut FlatBattleState, uid: usize, kraken: usize) -> bool {
    let a = &b.actors[uid];
    let maw = b.actors[kraken].tile;
    if b.map.tile_dist(a.tile, maw) > 1 || a.is_rooted() {
        return false;
    }
    let grid = crate::hex::compute_reachable(b, uid, a.ap);
    let strikes_from = |t: i16| (0..b.n_actors).any(|f| {
        let f = &b.actors[f];
        f.alive_on_map() && f.side != a.side && f.tile != maw && !f.non_combatant() && b.map.tile_dist(t, f.tile) <= i32::from(a.pri_max_r.max(1))
    });
    let away = grid.reachable[..grid.n_reach].iter().copied().filter(|&t| t != a.tile && b.map.tile_dist(t, maw) > 1);
    match away.min_by_key(|&t| (grid.best_ap[t as usize], !strikes_from(t), t)) {
        Some(tile) => walk_along(b, uid, tile, &grid),
        None => false,
    }
}

pub(super) fn can_ally_escape_under_cover(b: &FlatBattleState, au: usize) -> bool {
    let al = &b.actors[au];
    if !al.alive_on_map() || al.is_turn_done != 0 || al.is_stunned() || al.is_rooted() || al.morale == MORALE_FLEEING || al.ap < 2 {
        return false;
    }
    let (fw_ap, fw_fat) = al.slot_ap_fat(SSID_FOOTWORK, 3, 20);
    if (al.skills & SK_FOOTWORK) != 0 && al.ap >= fw_ap && al.can_afford_skill_fat(fw_fat) {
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

pub(super) fn apply_gen82_tactics(b: &mut FlatBattleState, uid: usize, foes: &[usize], zoc: i32, _nearest: i32) -> Option<u8> {
    let a = b.actors[uid];
    if a.is_rooted() || (a.effects & EFF_COVERED_BY_ALLY) != 0 {
        return None;
    }
    // P10: Companion pet unleash vs Ghost/Banshee (<=2 tiles) or unacted Orc Berserker threatening fragile ally!
    if (a.flags2 & FL2_HAS_UNLEASH_PET) != 0 && b.n_actors < MAX_ACTORS {
        let (pet_ap, pet_fat) = a.slot_ap_fat(SSID_UNLEASH_PET, 3, 15);
        if a.ap >= pet_ap && a.can_afford_skill_fat(pet_fat) {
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
                        al.alive_on_map() && al.side == a.side && !al.has_shield() && (al.flags & FL_SUMMON) == 0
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
                if best_pt >= 0 && spawn_pet_from_profile(b, uid, best_pt) {
                    b.actors[uid].ap -= pet_ap;
                    b.actors[uid].pay_action_fatigue(pet_fat);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].flags2 &= !FL2_HAS_UNLEASH_PET;
                    b.actors[uid].skills &= !SK_UNLEASH_LICH;
                    for si in 0..(b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                        if b.actors[uid].skill_slots[si].ssid == SSID_UNLEASH_PET {
                            b.actors[uid].skill_slots[si].flags &= !SSLOT_FL_USABLE;
                        }
                    }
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
                (profile.ap_cost, profile.fat_cost) = a.slot_ap_fat(SSID_SHIELD_BASH, 4, shield_bash_fat(&a));
                profile.fat_is_final = true;
                profile.hit_bonus = 25;
                let ok_fat = a.ap >= profile.ap_cost && a.can_afford_skill_fat(profile.fat_cost + 22);
                if ok_fat && calc_hitchance(b, uid, target, &profile) >= 50 {
                    execute_attack(b, uid, target, &profile);
                    return Some(1);
                }
            } else if (a.skills & SK_KNOCK_BACK) != 0 && !e.resists_pull() && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0 {
                let (kb_ap, kb_f) = a.slot_ap_fat(SSID_KNOCK_BACK, 4, 20);
                let ok_fat = a.ap >= kb_ap && a.can_afford_skill_fat(kb_f + 22);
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
                        profile.ap_cost = kb_ap;
                        profile.fat_cost = kb_f;
                        profile.fat_is_final = true;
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
