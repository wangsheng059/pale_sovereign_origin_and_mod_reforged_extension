use super::cands::*;
use super::features::*;
use super::model::*;
use crate::combat::*;
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::state::*;
use rayon::prelude::*;
use serde_json::{json, Value};
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;

/// Execute one chosen `EnemyBcCand` cleanly on `b` (`0=END`, `1=ACTED`, `2=WAIT`).
pub fn execute_enemy_bc_cand(b: &mut FlatBattleState, uid: usize, cand: &EnemyBcCand) -> u8 {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return 0;
    }
    let a = b.actors[uid];
    match cand.act_type {
        EACT_WAIT_OR_PASS => {
            if cand.sub_op == ESUB_WAIT && a.wait_spent == 0 { 2 } else { 0 }
        }
        EACT_RECOVER_OR_BREAK => {
            if cand.sub_op == ESUB_RECOVER {
                execute_recover(&mut b.actors[uid]);
                0
            } else if cand.sub_op == ESUB_ADRENALINE {
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_ADRENALINE, 1, 20);
                if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c) {
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_ADRENALINE;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_RF_BESTIAL_VIGOR {
                if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_BESTIAL_VIGOR, -1) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_FLAGELLATE {
                if execute_crusader_skill_rs(b, uid, -1, CRUS_SUB_FLAGELLATE) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MON_FEAST {
                if execute_mon_feast_rs(b, uid, cand.aux_tile) { 1 } else { 0 }
            } else {
                if execute_break_free_rs(b, uid) { 1 } else { 0 }
            }
        }
        EACT_ATTACK_MELEE | EACT_ATTACK_RANGED => {
            let ti = cand.target_uid as usize;
            if ti >= b.n_actors || !b.actors[ti].alive() { return 0; }
            if cand.sub_op == ESUB_VAMPIRE_BITE {
                return if execute_vampire_bite_rs(b, uid, ti) { 1 } else { 0 };
            }
            if cand.sub_op == ESUB_ZOMBIE_ORC_BITE {
                if let Some(idx) = b.actors[uid].find_skill_slot_idx(SSID_ZOMBIE_ORC_BITE) {
                    let p = AttackProfile::from_secondary_slot(&b.actors[uid], b.actors[uid].skill_slots[idx], b.actors[uid].slot_dmg_meta[idx], Some(idx));
                    return if execute_attack(b, uid, ti, &p) { 1 } else { 0 };
                }
                return 0;
            }
            if cand.sub_op == ESUB_HEAVY_CLEAVE || cand.sub_op == ESUB_GREAT_CLEAVE {
                let ssid_c = if cand.sub_op == ESUB_GREAT_CLEAVE { SSID_RF_GREAT_CLEAVE } else { SSID_RF_HEAVY_CLEAVE };
                if let Some(idx) = b.actors[uid].find_skill_slot_idx(ssid_c) {
                    let p = AttackProfile::from_secondary_slot(&b.actors[uid], b.actors[uid].skill_slots[idx], b.actors[uid].slot_dmg_meta[idx], Some(idx));
                    return if execute_attack(b, uid, ti, &p) { 1 } else { 0 };
                }
                return 0;
            }
            if cand.sub_op == ESUB_PUNCTURE {
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_puncture = true;
                p.ap_cost = cand.ap_cost as i16;
                p.fat_cost = cand.fat_cost as i16;
                p.dir_mult = 1.0;
                p.arm_mult = 0.0;
                p.hit_bonus -= 15;
                return if execute_attack(b, uid, ti, &p) { 1 } else { 0 };
            }
            if cand.sub_op == ESUB_DECAPITATE {
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_decap = true;
                p.ap_cost = cand.ap_cost as i16;
                p.fat_cost = cand.fat_cost as i16;
                return if execute_attack(b, uid, ti, &p) { 1 } else { 0 };
            }
            if cand.sub_op == ESUB_SWAP_THROW {
                if execute_qh_swap(b, uid, QH_SUB_BAG_THROW) {
                    if b.actors[uid].alive() && b.actors[ti].alive() {
                        let p = AttackProfile::primary_of(&b.actors[uid]);
                        execute_attack(b, uid, ti, &p);
                    }
                    return 1;
                }
                return 0;
            }
            if cand.sub_op == ESUB_RELOAD_AND_SHOOT {
                let (rel_ap, rel_fat) = b.actors[uid].slot_ap_fat(SSID_RELOAD, 4, 15);
                if b.actors[uid].ap >= rel_ap && b.actors[uid].can_afford_skill_fat(rel_fat) {
                    b.actors[uid].ap -= rel_ap;
                    b.actors[uid].spend_skill_fat(rel_fat);
                    b.actors[uid].flags |= FL_IS_LOADED;
                    b.actors[uid].used_skill = 1;
                    if b.actors[uid].alive() && b.actors[ti].alive() {
                        if (b.actors[uid].flags2 & FL2_HAS_FIREARM) != 0 {
                            let has_ta = (b.actors[uid].effects & EFF_TAKE_AIM) != 0;
                            let (cone, nc) = handgonne_cone_tiles(&b.map, b.actors[uid].tile, b.actors[ti].tile, has_ta);
                            let mut tgts = [0usize; 9];
                            let mut nt = 0usize;
                            for &ct in &cone[..nc] {
                                let occ = b.occ_actor[ct as usize];
                                if occ >= 0 && b.actors[occ as usize].alive() && b.actors[occ as usize].side != a.side {
                                    tgts[nt] = occ as usize;
                                    nt += 1;
                                }
                            }
                            if nt >= 1 && b.actors[uid].ap >= 3 {
                                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                                p.is_ranged = true; p.is_aoe = true; p.is_handgonne = true;
                                p.ap_cost = 3; p.fat_cost = 5; p.min_r = 1; p.max_r = 3;
                                p.hit_bonus += 10; p.dist_pen = -10;
                                execute_attack(b, uid, tgts[0], &p);
                                b.actors[uid].flags &= !FL_IS_LOADED;
                                for &ef in &tgts[1..nt] {
                                    if b.actors[uid].alive() && b.actors[ef].alive() {
                                        let mut pf = p; pf.ap_cost = 0; pf.fat_cost = 0;
                                        execute_attack(b, uid, ef, &pf);
                                    }
                                }
                            }
                        } else {
                            let p = AttackProfile::primary_of(&b.actors[uid]);
                            execute_attack(b, uid, ti, &p);
                        }
                    }
                    return 1;
                }
                return 0;
            }
            let ti = crate::policy::aim(b, uid, ti);
            let mut prof = AttackProfile::primary_of(&b.actors[uid]);
            // The live AI draws one of its shots by what they are worth: an aimed one is only certain out of plain reach.
            let draws = b.has_own_ai(uid) && !b.is_mirror && prof.is_ranged && b.actors[uid].ap >= prof.ap_cost
                && (prof.min_r..=prof.max_r).contains(&b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile));
            if cand.sub_op == ESUB_AIMED_SHOT && draws {
                prof = crate::policy::blow_against(b, uid, ti, prof);
            } else if let Some(aimed) = crate::policy::aimed_shot(&b.actors[uid]).filter(|_| cand.sub_op == ESUB_AIMED_SHOT) {
                prof = aimed;
            } else if cand.sub_op == ESUB_AIMED_SHOT {
                prof.is_aimed = true;
                prof.ap_cost = 7;
                prof.fat_cost = 14;
                prof.hit_bonus += 10;
                prof.dmg_mult *= 1.10;
            } else {
                prof = crate::policy::blow_against(b, uid, ti, prof);
            }
            if execute_attack(b, uid, ti, &prof) { 1 } else { 0 }
        }
        EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT => {
            let dst = cand.dest_tile;
            if cand.sub_op == ESUB_FOOTWORK {
                if dst < 0 || dst == a.tile { return 0; }
                if move_actor_opts(b, uid, dst, (cand.ap_cost as i16).max(2), (cand.fat_cost as i16).max(10), 1, true) {
                    b.actors[uid].used_skill = 1;
                    return 1;
                }
                return 0;
            }
            if cand.sub_op == ESUB_ROTATION {
                let au = cand.target_uid as usize;
                let rot_ap = (cand.ap_cost as i16).max(2);
                let rot_fat = cand.fat_cost as i16;
                if au < b.n_actors && b.actors[au].alive() && b.actors[au].side == a.side
                    && !b.actors[uid].is_rooted() && !b.actors[au].is_rooted()
                    && b.actors[uid].ap >= rot_ap && b.actors[uid].can_afford_skill_fat(rot_fat)
                {
                    let t_me = b.actors[uid].tile;
                    let t_al = b.actors[au].tile;
                    if b.map.tile_dist(t_me, t_al) == 1 {
                        b.actors[uid].ap -= rot_ap;
                        b.actors[uid].spend_skill_fat(rot_fat);
                        b.actors[uid].used_skill = 1;
                        b.actors[uid].tile = t_al;
                        b.actors[au].tile = t_me;
                        b.occ_actor[t_al as usize] = uid as i16;
                        b.occ_actor[t_me as usize] = au as i16;
                        b.actors[uid].last_rot_partner_uid = au as i16;
                        b.refresh_dynamic_auras();
                        return 1;
                    }
                }
                return 0;
            }
            if cand.sub_op == ESUB_DARKFLIGHT {
                return u8::from(fly_towards(b, uid, dst));
            }
            if dst < 0 || dst == a.tile { return 0; }
            let steps = b.map.tile_dist(a.tile, dst).clamp(1, 6) as i8;
            if move_actor(b, uid, dst, (cand.ap_cost as i16).max(2), (cand.fat_cost as i16).max(2), steps) { 1 } else { 0 }
        }
        EACT_SHIELDWALL => {
            if cand.sub_op == ESUB_SPEARWALL {
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_SPEARWALL, 4, 25);
                if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c) {
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_SPEARWALL;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_INDOMITABLE {
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_INDOMITABLE, 5, 25);
                if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c) {
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_INDOMITABLE;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_RIPOSTE {
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_RIPOSTE, 4, 25);
                if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c) {
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_RIPOSTE;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_MON_GROW_SHIELD {
                if execute_mon_grow_shield_rs(b, uid) { 1 } else { 0 }
            } else {
                let (sw_ap, sw_fat) = shieldwall_costs(b, uid);
                if b.actors[uid].ap >= sw_ap && b.actors[uid].can_afford_skill_fat(sw_fat) {
                    b.actors[uid].ap -= sw_ap;
                    b.actors[uid].spend_skill_fat(sw_fat);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects |= EFF_SHIELDWALL;
                    1
                } else {
                    0
                }
            }
        }
        EACT_STEP_AND_ATTACK => {
            let dst = cand.dest_tile;
            let ti = cand.target_uid as usize;
            if cand.sub_op == ESUB_ATK_AND_RETREAT {
                let prof = AttackProfile::primary_of(&b.actors[uid]);
                if ti < b.n_actors && b.actors[ti].alive() {
                    let blow = crate::policy::blow_against(b, uid, ti, prof);
                    execute_attack(b, uid, ti, &blow);
                }
                if b.actors[uid].alive() && dst >= 0 && dst != b.actors[uid].tile {
                    let m_ap = ((cand.ap_cost as i16) - prof.ap_cost).max(2).min(b.actors[uid].ap);
                    let m_fat = ((cand.fat_cost as i16) - prof.fat_cost).max(2);
                    let steps = b.map.tile_dist(b.actors[uid].tile, dst).clamp(1, 3) as i8;
                    if m_ap >= 2 && b.actors[uid].can_afford_skill_fat(m_fat) {
                        move_actor(b, uid, dst, m_ap, m_fat, steps);
                    }
                }
                return 1;
            }
            if cand.sub_op == ESUB_LUNGE {
                if ti < b.n_actors && b.actors[ti].alive() {
                    let slots = &b.actors[uid].skill_slots[..(b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS)];
                    if let Some(si) = slots.iter().position(|s| s.ssid == SSID_SECONDARY_ATTACK && s.sec_flags16() & SEC_FL_LUNGE != 0) {
                        let p = AttackProfile::from_secondary_slot(&b.actors[uid], b.actors[uid].skill_slots[si], b.actors[uid].slot_dmg_meta[si], Some(si));
                        if execute_attack(b, uid, ti, &p) {
                            return 1;
                        }
                    }
                    if dst >= 0 && dst != a.tile {
                        move_actor_opts(b, uid, dst, 0, 0, 1, true);
                    }
                    if b.actors[uid].alive() && b.actors[ti].alive() {
                        let mut p = AttackProfile::primary_of(&b.actors[uid]);
                        p.ap_cost = cand.ap_cost as i16;
                        p.fat_cost = cand.fat_cost as i16;
                        execute_attack(b, uid, ti, &p);
                    }
                    return 1;
                }
                return 0;
            }
            let prof = AttackProfile::primary_of(&b.actors[uid]);
            let m_ap = ((cand.ap_cost as i16) - prof.ap_cost).max(2);
            let m_fat = ((cand.fat_cost as i16) - prof.fat_cost).max(2);
            let steps = b.map.tile_dist(a.tile, dst).clamp(1, 5) as i8;
            if dst >= 0 && dst != a.tile {
                if !move_actor(b, uid, dst, m_ap, m_fat, steps) {
                    return if b.actors[uid].alive() { 1 } else { 0 };
                }
            }
            if b.actors[uid].alive() && ti < b.n_actors && b.actors[ti].alive() {
                let prof2 = AttackProfile::primary_of(&b.actors[uid]);
                let blow = crate::policy::blow_against(b, uid, ti, prof2);
                execute_attack(b, uid, ti, &blow);
            }
            1
        }
        EACT_STEP_AND_SHIELDWALL => {
            let dst = cand.dest_tile;
            let (sw_ap, sw_fat) = shieldwall_costs(b, uid);
            let m_ap = ((cand.ap_cost as i16) - sw_ap).max(2);
            let m_fat = ((cand.fat_cost as i16) - sw_fat).max(2);
            let steps = b.map.tile_dist(a.tile, dst).clamp(1, 5) as i8;
            if dst >= 0 && dst != a.tile {
                if !move_actor(b, uid, dst, m_ap, m_fat, steps) {
                    return if b.actors[uid].alive() { 1 } else { 0 };
                }
            }
            if b.actors[uid].alive() && b.actors[uid].ap >= sw_ap
                && b.actors[uid].can_afford_skill_fat(sw_fat)
            {
                b.actors[uid].ap -= sw_ap;
                b.actors[uid].spend_skill_fat(sw_fat);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
            }
            1
        }
        EACT_CHARGE_OR_LB => {
            if cand.sub_op == ESUB_CHARGE {
                let d_nb = b.map.tile_dist(a.tile, cand.dest_tile).clamp(1, 3) as i8;
                b.actors[uid].used_skill = 1;
                if move_actor_opts(b, uid, cand.dest_tile, cand.ap_cost as i16, cand.fat_cost as i16, d_nb, true) && b.actors[uid].alive() {
                    crate::policy::land_charge(b, uid);
                }
                u8::from(b.actors[uid].alive())
            } else {
                // Line Breaker
                let bu = cand.target_uid as usize;
                let vacated = cand.dest_tile;
                let push_t = cand.aux_tile;
                if bu < b.n_actors && push_t >= 0 && vacated >= 0 {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.occ_actor[vacated as usize] = -1;
                    b.occ_actor[push_t as usize] = bu as i16;
                    b.actors[bu].tile = push_t;
                    b.actors[bu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    let old_t = b.actors[uid].tile;
                    b.occ_actor[old_t as usize] = -1;
                    b.occ_actor[vacated as usize] = uid as i16;
                    b.actors[uid].tile = vacated;
                    b.actors[uid].tiles_moved = b.actors[uid].tiles_moved.saturating_add(1);
                    crate::combat::line_broken(b, uid, bu);
                    1
                } else { 0 }
            }
        }
        EACT_HANDGONNE_MORTAR => {
            if cand.sub_op == ESUB_STEP_AND_RELOAD {
                let dst = cand.dest_tile;
                let m_ap = ((cand.ap_cost as i16) - 4).max(2);
                let m_fat = ((cand.fat_cost as i16) - 15).max(2);
                let steps = b.map.tile_dist(a.tile, dst).clamp(1, 3) as i8;
                if dst >= 0 && dst != a.tile {
                    if !move_actor(b, uid, dst, m_ap, m_fat, steps) {
                        return if b.actors[uid].alive() { 1 } else { 0 };
                    }
                }
                if b.actors[uid].alive() && b.actors[uid].ap >= 4 && b.actors[uid].can_afford_skill_fat(15)
                    && !b.actors[uid].cannot_reload_in_saddle()
                {
                    b.actors[uid].ap -= 4;
                    b.actors[uid].spend_skill_fat(15);
                    b.actors[uid].flags |= FL_IS_LOADED;
                    b.actors[uid].used_skill = 1;
                }
                1
            } else if cand.sub_op == ESUB_RELOAD && !a.cannot_reload_in_saddle() {
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].flags |= FL_IS_LOADED;
                b.actors[uid].used_skill = 1;
                1
            } else if cand.sub_op == ESUB_LOAD_MORTAR && cand.target_uid >= 0 {
                let mu = cand.target_uid as usize;
                if mu < b.n_actors && b.actors[mu].alive() && b.actors[mu].side == a.side {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.actors[mu].mortar_loaded = 1;
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_FIRE_MORTAR && cand.aux_tile >= 0 {
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].used_skill = 1;
                b.actors[uid].mortar_loaded = 0;
                b.actors[uid].mortar_target_tile = cand.aux_tile;
                1
            } else if cand.sub_op == ESUB_FIRE_HANDGONNE && cand.aux_tile >= 0 {
                let has_ta = (b.actors[uid].effects & EFF_TAKE_AIM) != 0;
                let (cone, nc) = handgonne_cone_tiles(&b.map, b.actors[uid].tile, cand.aux_tile, has_ta);
                let mut tgts = [0usize; 9];
                let mut nt = 0usize;
                for &ct in &cone[..nc] {
                    let occ = b.occ_actor[ct as usize];
                    if occ >= 0 && b.actors[occ as usize].alive() && b.actors[occ as usize].side != a.side {
                        tgts[nt] = occ as usize;
                        nt += 1;
                    }
                }
                if nt >= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_ranged = true; p.is_aoe = true; p.is_handgonne = true;
                    p.ap_cost = cand.ap_cost as i16; p.fat_cost = cand.fat_cost as i16;
                    p.min_r = 2; p.max_r = 3; p.hit_bonus += 10; p.dist_pen = -10;
                    execute_attack(b, uid, tgts[0], &p);
                    b.actors[uid].flags &= !FL_IS_LOADED;
                    for &ef in &tgts[1..nt] {
                        if b.actors[uid].alive() && b.actors[ef].alive() {
                            let mut pf = p; pf.ap_cost = 0; pf.fat_cost = 0;
                            execute_attack(b, uid, ef, &pf);
                        }
                    }
                    1
                } else { 0 }
            } else {
                step_ordinary(b, uid, REGIME_ENEMY_AGGRO)
            }
        }
        EACT_NECRO_SUMMON => {
            if cand.sub_op == ESUB_RAISE_UNDEAD && cand.aux_tile >= 0 {
                if execute_raise_undead_skill(b, uid, cand.aux_tile, false) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_POSSESS && cand.target_uid >= 0 {
                if execute_possess_skill(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MIASMA {
                u8::from(raise_miasma(b, uid, cand.aux_tile))
            } else if cand.sub_op == ESUB_CRUS_ANCESTRAL {
                if execute_crusader_skill_rs(b, uid, -1, CRUS_SUB_ANCESTRAL_SUMMONS) { 1 } else { 0 }
            } else { 0 }
        }
        EACT_MORALE_CASTER => {
            if cand.sub_op == ESUB_CRUS_CLEANSE {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_CLEANSE) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_REDEMPTION {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_REDEMPTION) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_BLESSING {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_BLESSING) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_INSPIRATION {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_INSPIRATION) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_WAIL && cand.target_uid >= 0 {
                if execute_rf_wail_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_GOBLIN_WHIP && cand.target_uid >= 0 {
                let au = cand.target_uid as usize;
                if au < b.n_actors && b.actors[au].alive() && b.actors[au].side == a.side && b.actors[uid].ap >= 3 {
                    b.actors[uid].ap -= 3;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    crate::policy::whipped(&mut b.actors[au]);
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_HORRIFIC_SCREAM && cand.target_uid >= 0 {
                u8::from(scream(b, uid, cand.target_uid as usize))
            } else if cand.sub_op == ESUB_HORROR {
                u8::from(horrify(b, uid, cand.aux_tile))
            } else if cand.sub_op == ESUB_WARCRY {
                b.actors[uid].effects |= EFF_WARCRY_USED;
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].used_skill = 1;
                crate::policy::warcry_heard(b, uid);
                1
            } else if cand.sub_op == ESUB_RALLY {
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].used_skill = 1;
                let resolve = (b.actor_effective_bravery(uid) * 0.40).floor() as i32;
                for i in 0..b.n_actors {
                    let t = &b.actors[i];
                    let distance = b.map.tile_dist(a.tile, t.tile);
                    if i == uid || !t.alive_on_map() || t.side != a.side || t.faction != a.faction
                        || t.morale >= MORALE_STEADY || distance > 4
                    {
                        continue;
                    }
                    if t.morale == MORALE_FLEEING {
                        check_morale_dir(b, i, MORALE_WAVERING - MORALE_FLEEING, resolve);
                    } else {
                        check_morale_dir(b, i, 1, resolve - i32::from(distance) * 10);
                    }
                }
                1
            } else { 0 }
        }
        EACT_CC_DEBUFF => {
            if cand.sub_op == ESUB_SWAP_NET && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].ap >= cand.ap_cost as i16 && b.actors[uid].can_afford_skill_fat(cand.fat_cost as i16) {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].flags &= !FL_BAG_NET;
                    if (b.actors[ti].flags & FL_IMM_ROOT) == 0 {
                        b.actors[ti].effects |= EFF_NET;
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_SWAP_WHIP_DISARM && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() && b.actors[uid].ap >= cand.ap_cost as i16 && b.actors[uid].can_afford_skill_fat(cand.fat_cost as i16) {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    let hc = (b.actors[uid].msk as i32 - b.actors[ti].mdef as i32 - 10).clamp(5, 95);
                    if b.rng.randint(1, 100) <= hc {
                        b.disarm(ti, 1);
                    }
                    1
                } else { 0 }
            } else if matches!(cand.sub_op, ESUB_KNOCK_BACK | ESUB_HOOK | ESUB_REPEL | ESUB_DISARM) && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.ap_cost = cand.ap_cost as i16;
                    p.fat_cost = cand.fat_cost as i16;
                    let slot = b.actors[uid].skill_slots.get(cand.aux_tile as usize).filter(|_| cand.aux_tile >= 0);
                    if let Some(sl) = slot.filter(|sl| sl.flags & SSLOT_FL_LIVE_CHECKED != 0) {
                        p.hit_bonus = i32::from(sl.hit_bonus);
                    }
                    match cand.sub_op {
                        ESUB_KNOCK_BACK if slot.is_some_and(|sl| sl.ssid == SSID_SHIELD_BASH) => p.is_shield_bash = true,
                        ESUB_KNOCK_BACK => p.is_knockback = true,
                        ESUB_HOOK => p.is_hook = true,
                        ESUB_REPEL => p.is_repel = true,
                        _ => p.is_disarm = true,
                    }
                    if execute_attack(b, uid, ti, &p) { 1 } else { 0 }
                } else { 0 }
            } else if cand.sub_op == ESUB_THROW_DIRT && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].used_skill = 1;
                b.distract(ti);
                1
            } else if cand.sub_op == ESUB_SHAMAN_ROOT && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                b.actors[uid].ap -= cand.ap_cost as i16;
                b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                b.actors[uid].used_skill = 1;
                crate::policy::take_root(b, uid, ti);
                1
            } else if cand.sub_op == ESUB_THROW_NET && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].skills &= !SK_THROW_NET;
                    if b.actors[uid].flags2 & FL2_HAS_OFFHAND_NET != 0 {
                        b.actors[uid].let_go_of_net();
                        b.actors[uid].lose_offhand();
                    }
                    if (b.actors[ti].flags & FL_IMM_ROOT) == 0 {
                        b.actors[ti].effects |= EFF_NET;
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_INSECTS && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    b.actors[uid].ap -= cand.ap_cost as i16;
                    b.actors[uid].spend_skill_fat(cand.fat_cost as i16);
                    b.actors[uid].used_skill = 1;
                    b.swarm(ti);
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_WEB && cand.target_uid >= 0 {
                u8::from(execute_spider_web(b, uid, cand.target_uid as usize))
            } else if cand.sub_op == ESUB_STUN && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                if ti < b.n_actors && b.actors[ti].alive() {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.ap_cost = cand.ap_cost as i16;
                    p.fat_cost = cand.fat_cost as i16;
                    p.is_stun = true;
                    p.dmg_mult *= if b.actors[uid].is_2h() { 0.75 } else { 0.50 };
                    if execute_attack(b, uid, ti, &p) { 1 } else { 0 }
                } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_INDICTMENT {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_INDICTMENT) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_NET_PULL && cand.target_uid >= 0 {
                if execute_rf_net_pull_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_SANGUINE_CURSE && cand.target_uid >= 0 {
                if execute_rf_sanguine_curse_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_SCHRAT_SMALL_ROOT && cand.target_uid >= 0 {
                if execute_schrat_small_root_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_TAUNT {
                if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_TAUNT, cand.target_uid) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_HOOK_SHIELD && cand.target_uid >= 0 {
                if execute_hook_shield_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MON_HEX && cand.target_uid >= 0 {
                if execute_mon_hex_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MON_CHARM && cand.target_uid >= 0 {
                if execute_mon_charm_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_MON_SERPENT_HOOK && cand.target_uid >= 0 {
                if execute_mon_serpent_hook_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else {
                step_ordinary(b, uid, REGIME_ENEMY_AGGRO)
            }
        }
        EACT_AOE_OR_SPECIAL => {
            if cand.sub_op == ESUB_FLING_BACK && cand.target_uid >= 0 {
                if execute_fling_back(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_SANCTIFY {
                let ok = if cand.target_uid >= 0 {
                    execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_SANCTIFY)
                } else {
                    crate::policy::crusader::execute_crusader_sanctify_tile_rs(b, uid, cand.aux_tile)
                };
                if ok { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_HOLY_SMITE {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_HOLY_SMITE) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_CRUS_MERCY {
                if execute_crusader_skill_rs(b, uid, cand.target_uid, CRUS_SUB_MERCY) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_BEARDED_BLADE {
                if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_BEARDED_BLADE, -1) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_RF_FOLLOW_UP {
                if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_FOLLOW_UP, -1) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_TAIL_SLAM_STD {
                if execute_mon_tail_slam_sub_rs(b, uid, cand.aux_tile, TAIL_SUB_STD) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_TAIL_SLAM_BIG {
                if execute_mon_tail_slam_sub_rs(b, uid, cand.aux_tile, TAIL_SUB_BIG) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_TAIL_SLAM_SPLIT {
                if execute_mon_tail_slam_sub_rs(b, uid, cand.aux_tile, TAIL_SUB_SPLIT) { 1 } else { 0 }
            } else if matches!(
                cand.sub_op,
                ESUB_BOMB_FIRE | ESUB_BOMB_DAZE | ESUB_BOMB_ACID | ESUB_BOMB_HOLY | ESUB_BOMB_GRAVE_CHILL
            ) {
                let bsub = match cand.sub_op {
                    ESUB_BOMB_FIRE => BOMB_SUB_FIRE,
                    ESUB_BOMB_DAZE => BOMB_SUB_DAZE,
                    ESUB_BOMB_ACID => BOMB_SUB_ACID,
                    ESUB_BOMB_HOLY => BOMB_SUB_HOLY,
                    _ => BOMB_SUB_GRAVE_CHILL,
                };
                if execute_throw_bomb_rs(b, uid, cand.aux_tile, bsub) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_SPLIT_SHIELD && cand.target_uid >= 0 {
                let ti = cand.target_uid as usize;
                let (ap_c, fat_c) = b.actors[uid].slot_ap_fat(SSID_SPLIT_SHIELD, 4, 18);
                if ti < b.n_actors && b.actors[ti].alive() && b.actors[ti].has_shield()
                    && b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fat_c)
                {
                    let sh_dmg: i16 = if b.actors[uid].sh_dmg > 0 { b.actors[uid].sh_dmg } else if b.actors[uid].is_2h() { 36 } else { 24 };
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].spend_skill_fat(fat_c);
                    b.actors[uid].used_skill = 1;
                    damage_shield(b, ti, sh_dmg);
                    if !b.actors[ti].is_uc_deathless() && b.actors[ti].uses_fatigue() {
                        b.actors[ti].fat = (b.actors[ti].fat + sh_dmg).min(b.actors[ti].fat_max);
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_MON_SWALLOW && cand.target_uid >= 0 {
                if execute_mon_swallow_rs(b, uid, cand.target_uid as usize) { 1 } else { 0 }
            } else if cand.sub_op == ESUB_SWAP_BOMB && cand.aux_tile >= 0 {
                let bsub = if (a.bag_bomb_mask & BOMB_FIRE) != 0 {
                    BOMB_SUB_FIRE
                } else if (a.bag_bomb_mask & BOMB_DAZE) != 0 {
                    BOMB_SUB_DAZE
                } else if (a.bag_bomb_mask & BOMB_ACID) != 0 {
                    BOMB_SUB_ACID
                } else if (a.bag_bomb_mask & BOMB_HOLY) != 0 {
                    BOMB_SUB_HOLY
                } else {
                    BOMB_SUB_GRAVE_CHILL
                };
                if execute_throw_bomb_bag_rs(b, uid, cand.aux_tile, bsub) { 1 } else { 0 }
            } else if (cand.sub_op == ESUB_AOE_SPLIT || cand.sub_op == ESUB_SCHRAT_UPROOT) && cand.aux_tile >= 0 {
                let (ln, nl) = aoe_split_tiles(&b.map, a.tile, cand.aux_tile);
                let mut tgts = [0usize; 3];
                let mut nt = 0usize;
                for &t in &ln[..nl] {
                    if t >= 0 && (b.map.levels[a.tile as usize] - b.map.levels[t as usize]).abs() <= 1 {
                        let occ = b.occ_actor[t as usize];
                        if occ >= 0 && b.actors[occ as usize].alive() && b.actors[occ as usize].side != a.side && nt < 3 {
                            tgts[nt] = occ as usize;
                            nt += 1;
                        }
                    }
                }
                if nt >= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_aoe = true;
                    p.ap_cost = cand.ap_cost as i16;
                    p.fat_cost = cand.fat_cost as i16;
                    p.hit_bonus += 5;
                    execute_attack(b, uid, tgts[0], &p);
                    for &ef in &tgts[1..nt] {
                        if b.actors[uid].alive() && b.actors[ef].alive() {
                            let mut pf = p; pf.ap_cost = 0; pf.fat_cost = 0; pf.later_hit = true;
                            execute_attack(b, uid, ef, &pf);
                        }
                    }
                    1
                } else { 0 }
            } else if cand.sub_op == ESUB_AOE_SWEEP {
                let mut tgts = [0usize; 6];
                let mut nt = 0usize;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let ou = b.occ_actor[nb as usize] as usize;
                        if b.actors[ou].alive() && b.actors[ou].side != a.side
                            && (b.map.levels[a.tile as usize] - b.map.levels[nb as usize]).abs() <= 1
                        {
                            tgts[nt] = ou;
                            nt += 1;
                            if nt >= 3 { break; }
                        }
                    }
                }
                if nt >= 1 {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_aoe = true;
                    p.ap_cost = cand.ap_cost as i16;
                    p.fat_cost = cand.fat_cost as i16;
                    p.hit_bonus -= 5;
                    execute_attack(b, uid, tgts[0], &p);
                    for &ef in &tgts[1..nt] {
                        if b.actors[uid].alive() && b.actors[ef].alive() {
                            let mut pf = p; pf.ap_cost = 0; pf.fat_cost = 0;
                            execute_attack(b, uid, ef, &pf);
                        }
                    }
                    1
                } else { 0 }
            } else {
                step_ordinary(b, uid, REGIME_ENEMY_AGGRO)
            }
        }
        _ => step_ordinary(b, uid, REGIME_ENEMY_AGGRO),
    }
}

/// Carry out the chosen candidate. An action the rules refuse must not cost the enemy its turn, as the
/// live AI then goes on with its next behavior.
pub fn act_or_improvise(b: &mut FlatBattleState, uid: usize, cand: &EnemyBcCand) -> u8 {
    let before = (b.actors[uid].ap, b.actors[uid].fat, b.actors[uid].tile);
    let result = execute_enemy_bc_cand(b, uid, cand);
    let a = &b.actors[uid];
    let ends_by_choice = cand.act_type == EACT_WAIT_OR_PASS
        || cand.act_type == EACT_RECOVER_OR_BREAK && cand.sub_op == ESUB_RECOVER;
    if result != 0 || ends_by_choice || !a.alive_on_map() {
        return result;
    }
    if (a.ap, a.fat, a.tile) != before {
        // Stopped or thrown back on the way: the turn goes on with what is left.
        return u8::from(a.ap < before.0);
    }
    step_ordinary(b, uid, REGIME_ENEMY_AGGRO)
}

/// The scripts in `policy/enemy` have just refused every rite, the shield, a breather and a pointless spearwall, so the model must not pick
/// one after all.
fn without_refused(b: &FlatBattleState, uid: usize, cands: &mut [EnemyBcCand], n: usize) -> usize {
    let (no_rites, no_wall, no_shield) = (rules_rites(b, uid), wall_is_pointless(b, uid), wall_is_idle(b, uid));
    let drawn = crate::policy::rules_stances(b, uid);
    let mut kept = 0;
    for i in 0..n {
        let rite = matches!(cands[i].sub_op, ESUB_CRUS_CLEANSE | ESUB_CRUS_SANCTIFY | ESUB_CRUS_HOLY_SMITE | ESUB_CRUS_MERCY
            | ESUB_CRUS_INDICTMENT | ESUB_CRUS_REDEMPTION | ESUB_CRUS_BLESSING | ESUB_CRUS_INSPIRATION | ESUB_CRUS_FLAGELLATE);
        let wall = cands[i].act_type == EACT_SHIELDWALL && cands[i].sub_op == ESUB_SPEARWALL;
        let shield = cands[i].act_type == EACT_SHIELDWALL && cands[i].sub_op != ESUB_SPEARWALL;
        let stance = shield && cands[i].sub_op == ESUB_NONE || cands[i].act_type == EACT_RECOVER_OR_BREAK && cands[i].sub_op == ESUB_RECOVER
            || cands[i].sub_op == ESUB_STUN;
        if !(no_rites && rite || no_wall && wall || no_shield && shield || drawn && stance) {
            cands[kept] = cands[i];
            kept += 1;
        }
    }
    kept
}

/// How often a fighter with somebody to strike at thinks of slipping away (`ai_disengage`): 20 of 228 recorded chances.
const SLIPS_AWAY: f32 = 0.09;

/// Of the candidates of a fighter with somebody to strike at: no walking and no waiting, if the list knows a blow at all.
fn blows_only(cands: &mut [EnemyBcCand], n: usize, slips: bool) -> usize {
    let is_blow = |c: &EnemyBcCand| matches!(c.act_type, EACT_ATTACK_MELEE | EACT_AOE_OR_SPECIAL | EACT_CHARGE_OR_LB);
    if !cands[..n].iter().any(is_blow) {
        return n;
    }
    let left = without_steps(cands, n, slips);
    let mut kept = 0;
    for i in 0..left {
        if cands[i].act_type != EACT_WAIT_OR_PASS {
            cands[kept] = cands[i];
            kept += 1;
        }
    }
    kept
}

/// Without walking, and without footwork unless he `slips` away.
fn without_steps(cands: &mut [EnemyBcCand], n: usize, slips: bool) -> usize {
    let mut kept = 0;
    for i in 0..n {
        let step = matches!(cands[i].act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT);
        if !step || cands[i].sub_op != ESUB_NONE && (slips || cands[i].sub_op != ESUB_FOOTWORK) {
            cands[kept] = cands[i];
            kept += 1;
        }
    }
    kept
}

/// Execute one enemy step using Enemy BC (`EBC3`, `EBC5`, or `EBC6` L1d micro-expert MoE with dynamic pruning & PvE/Mirror dual aggro).
pub fn step_enemy_bc_mixed(b: &mut FlatBattleState, uid: usize, model: &EnemyBcModel, temp: f32, aggro_prob: f32) -> u8 {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return 0;
    }
    if let Some(result) = step_by_script(b, uid) {
        return result;
    }
    // Recorded from live enemies, so not for the player's copies in mirror battles.
    let as_live = model.is_v6_moe && b.has_own_ai(uid) && !b.is_mirror;
    if as_live && moves::lets_front_rank_pass(b, uid) {
        return 2;
    }
    if let Some(result) = if as_live { moves::open_turn(b, uid) } else { None } {
        return result;
    }
    match step_by_model(b, uid, model, temp, aggro_prob, as_live) {
        2 if as_live => moves::idle(b, uid),
        result => result,
    }
}

fn step_by_model(b: &mut FlatBattleState, uid: usize, model: &EnemyBcModel, temp: f32, aggro_prob: f32, as_live: bool) -> u8 {
    let (already_acted, is_second_act_sw_choice, can_fast_march, a_wait_spent, a_tile, a_side, a_role) = {
        let a = &b.actors[uid];
        let act = a.used_skill != 0 || a.tiles_moved > 0;
        let sw2 = act
            && a.has_shield()
            && (a.skills & SK_SHIELDWALL) != 0
            && (a.effects & EFF_SHIELDWALL) == 0
            && (4..=5).contains(&a.ap);
        let fm = !a.is_ranged()
            && (a.flags & FL_HVT_CASTER) == 0
            && (a.flags2 & (FL2_HAS_WARCRY | FL2_HAS_BANNER | FL2_HAS_FIREARM)) == 0
            && (a.skills & SK_RALLY) == 0
            && (a.tac_abil_mask & (TAC_CRUS_ANY | TAC_MON_HEX | TAC_MON_CHARM | TAC_RF_SANGUINE_CURSE | TAC_RF_WAIL)) == 0;
        (act, sw2, fm, a.wait_spent, a.tile, a.side, infer_enemy_role(a))
    };
    // EBC6 drives ALL microsteps (s0, s1, s2...); legacy EBC1..5 falls back to AGGRO after first action except 4-5 AP Shieldwall.
    if !model.is_v6_moe && already_acted && !is_second_act_sw_choice {
        return step_ordinary(b, uid, REGIME_ENEMY_AGGRO);
    }
    let mut fam_hint: Option<usize> = None;
    let eff_aggro = if aggro_prob <= 0.0 {
        0.0
    } else if model.is_v6_moe {
        let fh = infer_battle_enemy_family(b, uid);
        fam_hint = Some(fh);
        model
            .expert_v6_runtime_params(fh, a_role, b.is_mirror)
            .map(|(_, ag)| ag.clamp(0.0, 0.40))
            .unwrap_or(aggro_prob)
    } else if model.is_v5_moe {
        if let Some(u_ag) = model.uniform_aggro_v5 {
            u_ag.clamp(0.0, 0.35)
        } else {
            let fh = infer_battle_enemy_family(b, uid);
            fam_hint = Some(fh);
            model
                .expert_v5_runtime_params(fh)
                .map(|(_, ag)| ag.clamp(0.0, 0.35))
                .unwrap_or(aggro_prob)
        }
    } else {
        aggro_prob
    };
    let stays = as_live && moves::stays_put(b, uid);
    if eff_aggro > 0.0 && b.rng.next_f32() < eff_aggro && !stays {
        return step_ordinary(b, uid, REGIME_ENEMY_AGGRO);
    }
    // Fast-path pure distant march BEFORE building EbcTurnCtx (disabled when camp defense is active under EBC6!).
    if can_fast_march && !(model.is_v6_moe && b.is_camp) && (model.is_v5_moe || model.is_v6_moe || a_wait_spent != 0) && a_tile >= 0 {
        let march_thr = if a_wait_spent != 0 { 6 } else { 8 };
        let mut far = true;
        for i in 0..b.n_actors {
            let o = &b.actors[i];
            if o.alive() && !o.non_combatant() && o.side != a_side && o.tile >= 0 {
                if b.map.tile_dist(a_tile, o.tile) < march_thr {
                    far = false;
                    break;
                }
            }
        }
        if far {
            return if as_live && moves::walk(b, uid) { 1 } else { step_ordinary(b, uid, REGIME_ENEMY_AGGRO) };
        }
    }
    let (mut cands, mut nc) = if model.is_v6_moe {
        generate_enemy_bc_cands_v6(b, uid)
    } else {
        generate_enemy_bc_cands_ext(b, uid, model.is_v5_moe)
    };
    nc = without_refused(b, uid, &mut cands, nc);
    if as_live && crate::policy::has_blow_at_hand(b, uid) {
        let slips = b.rng.next_f32() < SLIPS_AWAY;
        nc = blows_only(&mut cands, nc, slips);
    } else if as_live && moves::shoots_from_here(b, uid) {
        nc = without_steps(&mut cands, nc, true);
    }
    if nc == 0 {
        return 0;
    }
    if nc == 1 {
        return act_or_improvise(b, uid, &cands[0]);
    }
    let ctx = EbcTurnCtx::build(b, uid, fam_hint);
    let fam = ctx.fam;
    let role = ctx.role;
    let eff_temp = if temp <= 0.05 {
        temp
    } else if model.is_v6_moe {
        model
            .expert_v6_runtime_params(fam, role, b.is_mirror)
            .map(|(tc, _)| tc.clamp(0.25, 1.5))
            .unwrap_or(temp)
    } else if model.is_v5_moe {
        model
            .expert_v5_runtime_params(fam)
            .map(|(tc, _)| tc.clamp(0.25, 1.5))
            .unwrap_or(temp)
    } else {
        temp
    };
    let mut logits = [0.0f32; MAX_EBC_CANDS];
    let mut max_l = f32::NEG_INFINITY;
    if model.is_v6_moe {
        let base_z = model.precompute_turn_hidden_v6(&ctx.base_f_v6, fam, role);
        let mut tails = [[0.0f32; EBC6_TAIL_DIM]; MAX_EBC_CANDS];
        extract_ebc_tails_v6(b, uid, &ctx, &cands[..nc], &mut tails);
        for i in 0..nc {
            let l = model.score_cand_tail_v6(fam, role, cands[i].act_type as usize, cands[i].sub_op as usize, &base_z, &tails[i]);
            logits[i] = l;
            if l > max_l {
                max_l = l;
            }
        }
    } else if model.is_v5_moe {
        let base_z = model.precompute_turn_hidden_v5(&ctx.base_f_v5, fam);
        for i in 0..nc {
            let tail = extract_ebc_tail_ctx_v5(b, uid, &ctx, &cands[i]);
            let l = model.score_cand_tail_v5(fam, cands[i].act_type as usize, cands[i].sub_op as usize, &base_z, &tail);
            logits[i] = l;
            if l > max_l {
                max_l = l;
            }
        }
    } else {
        let base_z = model.precompute_turn_hidden(&ctx.base_f, fam);
        for i in 0..nc {
            let tail = extract_ebc_tail_ctx(b, uid, &ctx, &cands[i]);
            let l = model.score_cand_tail(fam, cands[i].act_type as usize, &base_z, &tail);
            logits[i] = l;
            if l > max_l {
                max_l = l;
            }
        }
    }
    let chosen = if eff_temp <= 0.05 || nc == 1 {
        let mut bi = 0usize;
        for i in 1..nc {
            if logits[i] > logits[bi] {
                bi = i;
            }
        }
        bi
    } else if model.is_v6_moe {
        // Dynamic nucleus pruning (`cum_prob >= 0.95`, `K_active <= 14`) on stack (zero heap!)
        let inv_t = 1.0 / eff_temp;
        let mut pairs: [(f32, u8); MAX_EBC_CANDS] = [(0.0, 0); MAX_EBC_CANDS];
        let mut sum = 0.0f32;
        for i in 0..nc {
            let p = ((logits[i] - max_l) * inv_t).clamp(-20.0, 0.0).exp();
            pairs[i] = (p, i as u8);
            sum += p;
        }
        // Insertion sort descending on `nc <= 24` elements
        for i in 1..nc {
            let key = pairs[i];
            let mut j = i;
            while j > 0 && pairs[j - 1].0 < key.0 {
                pairs[j] = pairs[j - 1];
                j -= 1;
            }
            pairs[j] = key;
        }
        let thresh = sum * 0.95;
        let mut k_act = 0usize;
        let mut kept_sum = 0.0f32;
        let k_cap = nc.min(14);
        while k_act < k_cap {
            kept_sum += pairs[k_act].0;
            k_act += 1;
            if kept_sum >= thresh {
                break;
            }
        }
        let u = b.rng.next_f32() * kept_sum;
        let mut acc = 0.0f32;
        let mut pick = pairs[k_act - 1].1 as usize;
        for i in 0..k_act {
            acc += pairs[i].0;
            if u <= acc {
                pick = pairs[i].1 as usize;
                break;
            }
        }
        pick
    } else {
        let inv_t = 1.0 / eff_temp;
        let mut probs = [0.0f32; MAX_EBC_CANDS];
        let mut sum = 0.0f32;
        for i in 0..nc {
            let p = ((logits[i] - max_l) * inv_t).clamp(-20.0, 0.0).exp();
            probs[i] = p;
            sum += p;
        }
        let u = b.rng.next_f32() * sum;
        let mut acc = 0.0f32;
        let mut pick = nc - 1;
        for i in 0..nc {
            acc += probs[i];
            if u <= acc {
                pick = i;
                break;
            }
        }
        pick
    };
    let cand = &cands[chosen];
    if as_live {
        match cand.act_type {
            EACT_WAIT_OR_PASS => return moves::idle(b, uid),
            EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT if cand.sub_op == ESUB_NONE && stays => return 0,
            EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT if cand.sub_op == ESUB_NONE && moves::walk(b, uid) => return 1,
            _ => {}
        }
    }
    if cand.act_type == EACT_ATTACK_MELEE && cand.sub_op == ESUB_NONE && strike_by_worth(b, uid) {
        return 1;
    }
    act_or_improvise(b, uid, cand)
}

// =================================================================================================
// Gen 90 Block 1: Exact Shared-Feature Dataset Extraction (`EBCD` v4) & Single-Core Throughput Bench
// =================================================================================================

struct EbcSample {
    bid_hash: u32,
    fam: u8,
    n_cands: u8,
    label_idx: u8,
    hand_idx: u8,
    act_types: [u8; MAX_EBC_CANDS],
    sub_ops: [u8; MAX_EBC_CANDS],
    feats: [[f32; EBC_FEAT_DIM]; MAX_EBC_CANDS],
}

fn hash_str_u32(s: &str) -> u32 {
    let mut h = DefaultHasher::new();
    s.hash(&mut h);
    let v = h.finish();
    ((v ^ (v >> 32)) as u32).max(1)
}

fn camp_str_to_fam(s: &str, fallback: usize) -> usize {
    let low = s.to_ascii_lowercase();
    if low.contains("crusader") || low.starts_with("pale_crus") { EFAM_PALE_CRUSADERS }
    else if low.starts_with("barb") || low.contains("barbarian") { EFAM_BARBARIANS }
    else if low.starts_with("brig") || low.starts_with("bandit") { EFAM_BRIGANDS }
    else if low.starts_with("goblin") { EFAM_GOBLINS }
    else if low.starts_with("orc") { EFAM_ORCS }
    else if low.starts_with("draugr") || low.starts_with("ancient") { EFAM_ANCIENT }
    else if low.starts_with("necro") || low.starts_with("undead") || low.starts_with("zombie") || low.starts_with("vamp") { EFAM_NECRO }
    else if low.starts_with("noble") { EFAM_NOBLES }
    else if low.starts_with("nomad") { EFAM_NOMADS }
    else if low.starts_with("southern") { EFAM_SOUTHERN }
    else if low.starts_with("beast") || low.starts_with("spider") || low.starts_with("unhold")
        || low.starts_with("hexe") || low.starts_with("schrat") || low.starts_with("lindwurm")
        || low.starts_with("serpent") || low.starts_with("ghoul") || low.starts_with("wolf")
        || low.starts_with("hyena")
    { EFAM_BEASTS }
    else { fallback }
}

fn classify_live_turn_target(
    b: &FlatBattleState,
    uid: usize,
    cands: &[EnemyBcCand],
    ext_to_uid: &[(i64, usize)],
    fx: i32,
    fy: i32,
    ex: i32,
    ey: i32,
    _waited: bool,
    acts: &[Value],
) -> Option<usize> {
    if cands.is_empty() {
        return None;
    }
    let width = b.map.width as i32;
    let height = b.map.height as i32;
    let end_tile = if ex >= 0 && ex < width && ey >= 0 && ey < height {
        (ex * height + ey) as i16
    } else {
        b.actors[uid].tile
    };
    let moved = (fx != ex) || (fy != ey);

    // Inspect live skill sequence in chronological order (Gen 90 multi-action sequence fidelity)
    let mut first_ssid = SSID_NONE;
    let mut first_tgt_uid: i16 = -1;
    let mut special_ssid = SSID_NONE;
    let mut special_tgt_uid: i16 = -1;
    let mut live_is_ranged_atk = false;
    let mut live_is_melee_atk = false;
    let mut has_reload = false;
    let mut has_fire_handgonne = false;
    let mut reload_before_shot = false;
    let mut shot_before_reload = false;
    for av in acts {
        let sid = av["sid"].as_str().unwrap_or("");
        let ss = ssid_from_name(sid);
        if ss == SSID_NONE { continue; }
        let mut t_uid: i16 = -1;
        if let Some(tid) = av["tid"].as_i64() {
            if tid >= 0 {
                for &(ext_id, u_idx) in ext_to_uid {
                    if ext_id == tid {
                        t_uid = u_idx as i16;
                        break;
                    }
                }
            }
        }
        if first_ssid == SSID_NONE {
            first_ssid = ss;
            first_tgt_uid = t_uid;
        }
        let is_rel = matches!(ss, SSID_RELOAD | SSID_RELOAD_HANDGONNE);
        let is_r_atk = matches!(ss, SSID_PRIMARY_RANGED | SSID_AIMED_SHOT | SSID_FIRE_HANDGONNE);
        if is_rel {
            if live_is_ranged_atk || has_fire_handgonne {
                shot_before_reload = true;
            }
            has_reload = true;
        }
        if is_r_atk {
            if has_reload && !shot_before_reload {
                reload_before_shot = true;
            }
            live_is_ranged_atk = true;
            if ss == SSID_FIRE_HANDGONNE {
                has_fire_handgonne = true;
            }
        }
        if matches!(ss, SSID_PRIMARY_MELEE | SSID_AOE_SWEEP) {
            live_is_melee_atk = true;
        }
        // Do NOT let a 2nd-action Reload or Shieldwall overwrite a turn-start attack!
        let is_post_atk_followup = (is_rel && (live_is_ranged_atk || has_fire_handgonne))
            || (ss == SSID_SHIELDWALL && live_is_melee_atk);
        if special_ssid == SSID_NONE
            && !matches!(ss, SSID_PRIMARY_MELEE | SSID_PRIMARY_RANGED)
            && !is_post_atk_followup
        {
            special_ssid = ss;
            special_tgt_uid = t_uid;
        }
    }
    let (live_ssid, live_tgt_uid) = if reload_before_shot {
        (first_ssid, if special_tgt_uid >= 0 { special_tgt_uid } else { first_tgt_uid })
    } else if shot_before_reload {
        (first_ssid, first_tgt_uid)
    } else if special_ssid != SSID_NONE {
        (special_ssid, if special_tgt_uid >= 0 { special_tgt_uid } else { first_tgt_uid })
    } else {
        (first_ssid, first_tgt_uid)
    };

    // Score each legal candidate by fidelity to the real live outcome (exact action type + tile + target)
    let mut best_idx = 0usize;
    let mut best_sc = -1e9f32;
    for (ci, c) in cands.iter().enumerate() {
        let mut sc = 0.0f32;
        let d_tile = if c.dest_tile >= 0 && end_tile >= 0 {
            b.map.tile_dist(c.dest_tile, end_tile)
        } else {
            2
        };
        sc -= (d_tile as f32) * 12.0;
        if d_tile == 0 {
            sc += 28.0;
        }
        if live_tgt_uid >= 0 && c.target_uid == live_tgt_uid {
            sc += 24.0;
        }

        // Exact action type / skill alignment bonus
        let act_match = if reload_before_shot {
            c.sub_op == ESUB_RELOAD_AND_SHOOT
                || (c.act_type == EACT_HANDGONNE_MORTAR && matches!(c.sub_op, ESUB_RELOAD | ESUB_STEP_AND_RELOAD))
        } else {
            match live_ssid {
                SSID_NONE => {
                    if moved {
                        matches!(c.act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT)
                    } else {
                        c.act_type == EACT_WAIT_OR_PASS
                    }
                }
                SSID_SHIELDWALL => {
                    if moved { c.act_type == EACT_STEP_AND_SHIELDWALL || c.act_type == EACT_SHIELDWALL }
                    else { c.act_type == EACT_SHIELDWALL }
                }
                SSID_SPEARWALL => c.sub_op == ESUB_SPEARWALL || c.act_type == EACT_SHIELDWALL,
                SSID_INDOMITABLE => c.sub_op == ESUB_INDOMITABLE || c.act_type == EACT_SHIELDWALL,
                SSID_ADRENALINE => c.sub_op == ESUB_ADRENALINE || c.act_type == EACT_RECOVER_OR_BREAK,
                SSID_FOOTWORK => c.sub_op == ESUB_FOOTWORK || matches!(c.act_type, EACT_MOVE_RETREAT | EACT_MOVE_FLANK),
                SSID_ROTATION => c.sub_op == ESUB_ROTATION || c.act_type == EACT_MOVE_FLANK,
                SSID_UC_BLOOD_FLIGHT => c.sub_op == ESUB_DARKFLIGHT || c.act_type == EACT_MOVE_FLANK,
                SSID_CHARGE => c.act_type == EACT_CHARGE_OR_LB && c.sub_op == ESUB_CHARGE,
                SSID_LINE_BREAKER => c.act_type == EACT_CHARGE_OR_LB && c.sub_op == ESUB_LINE_BREAKER,
                SSID_FIRE_HANDGONNE => (c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_FIRE_HANDGONNE)
                    || (moved && c.act_type == EACT_STEP_AND_ATTACK),
                SSID_RELOAD | SSID_RELOAD_HANDGONNE => {
                    c.act_type == EACT_HANDGONNE_MORTAR && (c.sub_op == ESUB_RELOAD || c.sub_op == ESUB_STEP_AND_RELOAD)
                }
                SSID_FIRE_MORTAR => c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_FIRE_MORTAR,
                SSID_LOAD_MORTAR => c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_LOAD_MORTAR,
                SSID_THROW_DIRT => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_THROW_DIRT,
                SSID_THROW_NET => c.act_type == EACT_CC_DEBUFF && matches!(c.sub_op, ESUB_THROW_NET | ESUB_SWAP_NET),
                SSID_INSECTS => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_INSECTS,
                SSID_WEB => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_WEB,
                SSID_SHAMAN_ROOT => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_SHAMAN_ROOT,
                SSID_STUN => c.act_type == EACT_CC_DEBUFF && c.sub_op == ESUB_STUN,
                SSID_KNOCK_BACK | SSID_SHIELD_BASH => c.sub_op == ESUB_KNOCK_BACK,
                SSID_HOOK => c.sub_op == ESUB_HOOK,
                SSID_REPEL => c.sub_op == ESUB_REPEL,
                SSID_DISARM => matches!(c.sub_op, ESUB_DISARM | ESUB_SWAP_WHIP_DISARM),
                SSID_PUNCTURE => c.sub_op == ESUB_PUNCTURE || c.act_type == EACT_ATTACK_MELEE,
                SSID_DECAPITATE => c.sub_op == ESUB_DECAPITATE || c.act_type == EACT_ATTACK_MELEE,
                SSID_RF_COMMAND | SSID_RF_ENCOURAGE | SSID_RF_BLITZKRIEG | SSID_RF_ONSLAUGHT => c.sub_op == ESUB_OFFICER_CMD,
                SSID_GOBLIN_WHIP => c.sub_op == ESUB_GOBLIN_WHIP || c.act_type == EACT_CC_DEBUFF || c.act_type == EACT_MORALE_CASTER,
                SSID_CRUS_SANCTIFY => c.sub_op == ESUB_CRUS_SANCTIFY,
                SSID_CRUS_HOLY_SMITE => c.sub_op == ESUB_CRUS_HOLY_SMITE,
                SSID_CRUS_INDICTMENT => c.sub_op == ESUB_CRUS_INDICTMENT,
                SSID_CRUS_REDEMPTION => c.sub_op == ESUB_CRUS_REDEMPTION,
                SSID_CRUS_BLESSING => c.sub_op == ESUB_CRUS_BLESSING,
                SSID_CRUS_INSPIRATION => c.sub_op == ESUB_CRUS_INSPIRATION,
                SSID_CRUS_MERCY => c.sub_op == ESUB_CRUS_MERCY,
                SSID_CRUS_CLEANSE => c.sub_op == ESUB_CRUS_CLEANSE,
                SSID_CRUS_FLAGELLATE => c.sub_op == ESUB_CRUS_FLAGELLATE,
                SSID_ANCESTRAL_SUMMONS => c.sub_op == ESUB_CRUS_ANCESTRAL,
                SSID_RF_NET_PULL => c.sub_op == ESUB_RF_NET_PULL,
                SSID_RF_BEARDED_BLADE => c.sub_op == ESUB_RF_BEARDED_BLADE,
                SSID_RF_FOLLOW_UP => c.sub_op == ESUB_RF_FOLLOW_UP,
                SSID_TAIL_SLAM => c.sub_op == ESUB_TAIL_SLAM_STD || (moved && matches!(c.act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK)),
                SSID_TAIL_SLAM_BIG => c.sub_op == ESUB_TAIL_SLAM_BIG,
                SSID_TAIL_SLAM_SPLIT => c.sub_op == ESUB_TAIL_SLAM_SPLIT,
                SSID_RF_BESTIAL_VIGOR => c.sub_op == ESUB_RF_BESTIAL_VIGOR,
                SSID_RF_SANGUINE_CURSE => c.sub_op == ESUB_RF_SANGUINE_CURSE,
                SSID_RF_WAIL => c.sub_op == ESUB_RF_WAIL,
                SSID_SCHRAT_SMALL_ROOT => c.sub_op == ESUB_SCHRAT_SMALL_ROOT,
                SSID_BOMB_FIRE => matches!(c.sub_op, ESUB_BOMB_FIRE | ESUB_SWAP_BOMB),
                SSID_BOMB_DAZE => matches!(c.sub_op, ESUB_BOMB_DAZE | ESUB_SWAP_BOMB),
                SSID_BOMB_ACID => matches!(c.sub_op, ESUB_BOMB_ACID | ESUB_SWAP_BOMB),
                SSID_BOMB_HOLY => matches!(c.sub_op, ESUB_BOMB_HOLY | ESUB_SWAP_BOMB),
                SSID_BOMB_GRAVE_CHILL => matches!(c.sub_op, ESUB_BOMB_GRAVE_CHILL | ESUB_SWAP_BOMB),
                SSID_VAMPIRE_BITE => c.sub_op == ESUB_VAMPIRE_BITE,
                SSID_TAUNT => c.sub_op == ESUB_TAUNT,
                SSID_ZOMBIE_ORC_BITE => c.sub_op == ESUB_ZOMBIE_ORC_BITE || c.act_type == EACT_ATTACK_MELEE,
                SSID_RF_HEAVY_CLEAVE => c.sub_op == ESUB_HEAVY_CLEAVE || c.act_type == EACT_ATTACK_MELEE,
                SSID_RF_GREAT_CLEAVE => c.sub_op == ESUB_GREAT_CLEAVE || c.act_type == EACT_ATTACK_MELEE,
                SSID_HOOK_SHIELD => c.sub_op == ESUB_HOOK_SHIELD,
                SSID_RIPOSTE => c.sub_op == ESUB_RIPOSTE,
                SSID_HEX => c.sub_op == ESUB_MON_HEX,
                SSID_CHARM => c.sub_op == ESUB_MON_CHARM,
                SSID_SERPENT_HOOK => c.sub_op == ESUB_MON_SERPENT_HOOK,
                SSID_GROW_SHIELD => c.sub_op == ESUB_MON_GROW_SHIELD,
                SSID_GRUESOME_FEAST => c.sub_op == ESUB_MON_FEAST,
                SSID_SWALLOW_WHOLE => c.sub_op == ESUB_MON_SWALLOW,
                SSID_HORRIFIC_SCREAM => c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_HORRIFIC_SCREAM,
                SSID_HORROR => c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_HORROR,
                SSID_WARCRY => c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_WARCRY,
                SSID_RALLY => c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_RALLY,
                SSID_RAISE_UNDEAD => c.act_type == EACT_NECRO_SUMMON && c.sub_op == ESUB_RAISE_UNDEAD,
                SSID_POSSESS_UNDEAD => c.act_type == EACT_NECRO_SUMMON && c.sub_op == ESUB_POSSESS,
                SSID_MIASMA => c.act_type == EACT_NECRO_SUMMON && c.sub_op == ESUB_MIASMA,
                SSID_FLING_BACK => c.act_type == EACT_AOE_OR_SPECIAL && c.sub_op == ESUB_FLING_BACK,
                SSID_AOE_SPLIT => c.act_type == EACT_AOE_OR_SPECIAL && matches!(c.sub_op, ESUB_AOE_SPLIT | ESUB_AOE_SWEEP | ESUB_SCHRAT_UPROOT),
                SSID_AOE_SWEEP | SSID_AOE_REAP | SSID_AOE_THRESH | SSID_PALE_ARROW_RAIN => {
                    (c.act_type == EACT_AOE_OR_SPECIAL && c.sub_op == ESUB_AOE_SWEEP)
                        || (moved && c.act_type == EACT_STEP_AND_ATTACK)
                }
                SSID_SPLIT_SHIELD => c.sub_op == ESUB_SPLIT_SHIELD || c.act_type == EACT_AOE_OR_SPECIAL,
                SSID_PASSING_STEP | SSID_SECONDARY_ATTACK => {
                    c.sub_op == ESUB_LUNGE || c.act_type == EACT_AOE_OR_SPECIAL || c.act_type == EACT_ATTACK_MELEE || c.act_type == EACT_STEP_AND_ATTACK
                }
                SSID_RECOVER => c.act_type == EACT_RECOVER_OR_BREAK && c.sub_op == ESUB_RECOVER,
                SSID_BREAK_FREE => c.act_type == EACT_RECOVER_OR_BREAK && c.sub_op == ESUB_BREAK_FREE,
                SSID_AIMED_SHOT => c.act_type == EACT_ATTACK_RANGED && c.sub_op == ESUB_AIMED_SHOT,
                SSID_PRIMARY_RANGED => {
                    if moved { c.act_type == EACT_STEP_AND_ATTACK || c.act_type == EACT_ATTACK_RANGED }
                    else { c.act_type == EACT_ATTACK_RANGED }
                }
                SSID_PRIMARY_MELEE | SSID_SPLIT_MAN | SSID_RUPTURE => {
                    if moved { c.act_type == EACT_STEP_AND_ATTACK || c.act_type == EACT_ATTACK_MELEE }
                    else { c.act_type == EACT_ATTACK_MELEE }
                }
                _ => false,
            }
        };
        if act_match {
            sc += 55.0;
        } else if (live_is_melee_atk || live_is_ranged_atk) && matches!(c.act_type, EACT_ATTACK_MELEE | EACT_ATTACK_RANGED | EACT_STEP_AND_ATTACK) {
            sc += 30.0;
        }
        if sc > best_sc {
            best_sc = sc;
            best_idx = ci;
        }
    }
    if best_sc < 5.0 { None } else { Some(best_idx) }
}

/// Simulate one handwritten `REGIME_ENEMY_AGGRO` enemy turn on a fast clone and map its outcome to candidate index.
fn match_handwritten_to_cand(b: &FlatBattleState, uid: usize, cands: &[EnemyBcCand]) -> u8 {
    let mut cl = b.fast_clone(b.rng.state ^ 0x4841_4E44);
    let start_t = cl.actors[uid].tile;
    let start_sw = (cl.actors[uid].effects & EFF_SHIELDWALL) != 0;
    let start_load = (cl.actors[uid].flags & FL_IS_LOADED) != 0;
    let start_wc = (cl.actors[uid].effects & EFF_WARCRY_USED) != 0;
    let mut waited = false;
    let mut safety = 0;
    while cl.actors[uid].alive() && cl.actors[uid].is_turn_done == 0 && cl.actors[uid].can_continue_turn() && safety < 5 {
        safety += 1;
        match step_actor_regime(&mut cl, uid, REGIME_ENEMY_AGGRO) {
            2 => { waited = true; break; }
            0 => break,
            _ => {}
        }
    }
    let end_t = cl.actors[uid].tile;
    let end_sw = (cl.actors[uid].effects & EFF_SHIELDWALL) != 0;
    let end_load = (cl.actors[uid].flags & FL_IS_LOADED) != 0;
    let end_wc = (cl.actors[uid].effects & EFF_WARCRY_USED) != 0;
    let moved = end_t != start_t;
    let did_dmg = cl.e_dmg > b.e_dmg || cl.p_dmg > b.p_dmg;
    let did_sw = !start_sw && end_sw;
    let did_reload = !start_load && end_load;
    let did_fire = start_load && !end_load;
    let did_wc = !start_wc && end_wc;

    let mut best_i = 0usize;
    let mut best_sc = -1e9f32;
    for (ci, c) in cands.iter().enumerate() {
        let mut sc = -((b.map.tile_dist(c.dest_tile, end_t) as f32) * 14.0);
        if c.dest_tile == end_t { sc += 25.0; }
        let m = if waited { c.act_type == EACT_WAIT_OR_PASS }
            else if did_wc { c.act_type == EACT_MORALE_CASTER && c.sub_op == ESUB_WARCRY }
            else if did_reload { c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_RELOAD }
            else if did_fire && (b.actors[uid].skills & SK_FIRE_HANDGONNE) != 0 { c.act_type == EACT_HANDGONNE_MORTAR && c.sub_op == ESUB_FIRE_HANDGONNE }
            else if did_sw && moved { c.act_type == EACT_STEP_AND_SHIELDWALL }
            else if did_sw { c.act_type == EACT_SHIELDWALL }
            else if did_dmg && moved { c.act_type == EACT_STEP_AND_ATTACK || c.act_type == EACT_CHARGE_OR_LB }
            else if did_dmg { matches!(c.act_type, EACT_ATTACK_MELEE | EACT_ATTACK_RANGED | EACT_AOE_OR_SPECIAL) }
            else if moved { matches!(c.act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT | EACT_CHARGE_OR_LB) }
            else { c.act_type == EACT_WAIT_OR_PASS || c.act_type == EACT_RECOVER_OR_BREAK };
        if m { sc += 45.0; }
        if sc > best_sc { best_sc = sc; best_i = ci; }
    }
    best_i as u8
}

/// Gen 91 `EBCD v5` sample with 76-dim features, role ID, tactical subset flags, and Rust-verified `tactical_eq_mask`.
struct EbcSampleV6 {
    bid_hash: u32,
    fam: u8,
    role: u8,
    flags: u8, // bit0=is_camp, bit1=is_ambush, bit2=has_hostile_spearwall, bit3=step_gt_0
    n_cands: u8,
    label_idx: u8,
    hand_idx: u8,
    tactical_eq_mask: u32,
    act_types: [u8; MAX_EBC_CANDS],
    sub_ops: [u8; MAX_EBC_CANDS],
    feats: [[f32; EBC6_FEAT_DIM]; MAX_EBC_CANDS],
}

/// Compute exact tactical-equivalence bitmask for `label_idx` over `cands[..nc]`:
/// same skill/target & symmetric destination elevation / fort cover / ZoC / foe distance.
pub fn compute_tactical_eq_mask(
    b: &FlatBattleState,
    uid: usize,
    ctx: &EbcTurnCtx,
    cands: &[EnemyBcCand],
    label_idx: usize,
) -> u32 {
    let nc = cands.len().min(MAX_EBC_CANDS);
    if label_idx >= nc || uid >= b.n_actors {
        return 1u32 << (label_idx.min(31));
    }
    let mut mask = 1u32 << label_idx;
    let l = &cands[label_idx];
    let side = b.actors[uid].side;
    let l_dst = if l.dest_tile >= 0 && (l.dest_tile as usize) < b.map.n_tiles { l.dest_tile } else { b.actors[uid].tile };
    let l_elev = if l_dst >= 0 { b.map.levels[l_dst as usize] } else { 0 };
    let l_cov = l_dst >= 0 && (l_dst as usize) < b.map.fort_choke_cover.len() && b.map.fort_choke_cover[l_dst as usize] >= 0.45;
    let l_zoc = if l_dst >= 0 { crate::hex::zoc_count_at(b, l_dst, side) } else { 0 };
    let mut l_d = 99i32;
    if l_dst >= 0 {
        for fi in 0..ctx.n_foes {
            l_d = l_d.min(b.map.tile_dist(l_dst, ctx.foe_tiles[fi]));
        }
    }
    let l_is_pure_move = matches!(l.act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT) && l.sub_op == ESUB_NONE;
    for (ci, c) in cands[..nc].iter().enumerate() {
        if ci == label_idx {
            continue;
        }
        let c_is_pure_move = matches!(c.act_type, EACT_MOVE_ADVANCE | EACT_MOVE_FLANK | EACT_MOVE_RETREAT) && c.sub_op == ESUB_NONE;
        if l_is_pure_move {
            if !c_is_pure_move {
                continue;
            }
        } else {
            if c.act_type != l.act_type || c.sub_op != l.sub_op || c.target_uid != l.target_uid {
                continue;
            }
        }
        let c_dst = if c.dest_tile >= 0 && (c.dest_tile as usize) < b.map.n_tiles { c.dest_tile } else { b.actors[uid].tile };
        if c_dst < 0 || l_dst < 0 {
            continue;
        }
        if l_is_pure_move && b.map.tile_dist(c_dst, l_dst) > 2 {
            continue;
        }
        if b.map.levels[c_dst as usize] != l_elev {
            continue;
        }
        let c_cov = (c_dst as usize) < b.map.fort_choke_cover.len() && b.map.fort_choke_cover[c_dst as usize] >= 0.45;
        if c_cov != l_cov {
            continue;
        }
        if crate::hex::zoc_count_at(b, c_dst, side) != l_zoc {
            continue;
        }
        let mut c_d = 99i32;
        for fi in 0..ctx.n_foes {
            c_d = c_d.min(b.map.tile_dist(c_dst, ctx.foe_tiles[fi]));
        }
        if (c_d - l_d).abs() <= 1 {
            mask |= 1u32 << ci;
        }
    }
    mask
}

fn write_ebc_dataset_v5_bin(samples: &[Box<EbcSampleV6>], out_path: &str) -> Result<(), String> {
    let mut buf = Vec::with_capacity(12 + samples.len() * 3400);
    buf.extend_from_slice(b"EBCD");
    buf.extend_from_slice(&5u32.to_le_bytes());
    buf.extend_from_slice(&(samples.len() as u32).to_le_bytes());
    for s in samples {
        buf.extend_from_slice(&s.bid_hash.to_le_bytes());
        buf.push(s.fam);
        buf.push(s.role);
        buf.push(s.flags);
        buf.push(s.n_cands);
        buf.push(s.label_idx);
        buf.push(s.hand_idx);
        buf.extend_from_slice(&0u16.to_le_bytes());
        buf.extend_from_slice(&s.tactical_eq_mask.to_le_bytes());
        let nc = s.n_cands as usize;
        for ci in 0..nc {
            buf.push(s.act_types[ci]);
        }
        for ci in 0..nc {
            buf.push(s.sub_ops[ci]);
        }
        for ci in 0..nc {
            for j in 0..EBC6_FEAT_DIM {
                buf.extend_from_slice(&s.feats[ci][j].to_le_bytes());
            }
        }
    }
    std::fs::write(out_path, &buf).map_err(|e| format!("write {out_path}: {e}"))
}

/// The battle as a recorded enemy saw it, his index, and the game's ids of all units.
/// `v` is one line of the live decision logs.
pub fn board_of_live_record(v: &Value, seed: u64) -> Option<(FlatBattleState, usize, Vec<(i64, usize)>)> {
    let snap_val = v.get("snap")?;
    let snap_str = serde_json::to_string(snap_val).ok()?;
    let (mut b, _) = parse_live_public_json(&snap_str, seed).ok()?;

    let mut ext_to_uid: Vec<(i64, usize)> = Vec::with_capacity(MAX_ACTORS);
    if let Some(arr) = snap_val.get("actors").and_then(|x| x.as_array()) {
        for (i, av) in arr.iter().take(b.n_actors).enumerate() {
            if let Some(eid) = av.get("id").and_then(|x| x.as_i64()) {
                ext_to_uid.push((eid, i));
            }
        }
    }
    let width = b.map.width;
    let height = b.map.height;
    if let Some(harr) = v.get("hid").and_then(|x| x.as_array()) {
        for hv in harr {
            if b.n_actors >= MAX_ACTORS { break; }
            let hid_id = hv.get("id").and_then(|x| x.as_i64()).unwrap_or(-1);
            if hid_id >= 0 && ext_to_uid.iter().any(|&(e, _)| e == hid_id) { continue; }
            let hx = hv.get("x").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (width - 1) as i64) as usize;
            let hy = hv.get("y").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (height - 1) as i64) as usize;
            let ht = (hx * height + hy) as i16;
            if b.occ_actor[ht as usize] >= 0 { continue; }
            let uid = b.n_actors;
            let mut a = FlatActor::default();
            a.uid = uid as u16;
            a.side = 1;
            a.orig_side = 1;
            a.tile = ht;
            a.flags = FL_ALIVE | FL_IS_LOADED;
            a.hp = hv["hp"].as_i64().unwrap_or(80).max(1) as i16;
            a.hp_max = hv["hpMax"].as_i64().unwrap_or(a.hp as i64).max(1) as i16;
            a.body_arm = hv["bArm"].as_i64().unwrap_or(0) as i16;
            a.body_arm_max = a.body_arm.max(1);
            a.head_arm = hv["hArm"].as_i64().unwrap_or(0) as i16;
            a.head_arm_max = a.head_arm.max(1);
            a.fat = hv["fat"].as_i64().unwrap_or(0) as i16;
            a.fat_max = hv["fatMax"].as_i64().unwrap_or(100).max(1) as i16;
            a.ap = hv["ap"].as_i64().unwrap_or(9) as i16;
            a.ap_max = a.ap.max(9);
            a.ammo = 20;
            a.msk = hv["msk"].as_i64().unwrap_or(60) as i16;
            a.rsk = hv["rsk"].as_i64().unwrap_or(40) as i16;
            a.mdef = hv["mdef"].as_i64().unwrap_or(5) as i16;
            a.rdef = hv["rdef"].as_i64().unwrap_or(5) as i16;
            a.init = hv["init"].as_i64().unwrap_or(90) as i16;
            a.dmg_min = hv["dMin"].as_i64().unwrap_or(25) as i16;
            a.dmg_max = hv["dMax"].as_i64().unwrap_or(45) as i16;
            a.morale = hv["mor"].as_i64().unwrap_or(3) as i8;
            a.skills = SK_PRIMARY_MELEE;
            a.hydrate_default_skill_slots();
            b.actors[uid] = a;
            b.occ_actor[ht as usize] = uid as i16;
            b.n_actors += 1;
            if hid_id >= 0 { ext_to_uid.push((hid_id, uid)); }
        }
    }

    let target_eid = v["eid"].as_i64()?;
    let &(_, uid) = ext_to_uid.iter().find(|&&(e, _)| e == target_eid)?;
    if !b.actors[uid].alive() { return None; }

    let src_s = v.get("source").and_then(|x| x.as_str()).unwrap_or("");
    let is_true_microstep = src_s == "g91_microstep_s1";
    if src_s != "g90_direct_s1" && !is_true_microstep {
        b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    }

    b.actors[uid].ap = v["ap0"].as_i64().unwrap_or(b.actors[uid].ap as i64) as i16;
    if b.actors[uid].ap_max < b.actors[uid].ap || b.actors[uid].ap_max <= 0 {
        b.actors[uid].ap_max = b.actors[uid].ap.max(9);
    }
    b.actors[uid].fat = v["fat0"].as_i64().unwrap_or(b.actors[uid].fat as i64) as i16;
    b.actors[uid].morale = v["mor0"].as_i64().unwrap_or(b.actors[uid].morale as i64) as i8;
    b.actors[uid].wait_spent = if v["fw"].as_i64().unwrap_or(0) != 0 { 1 } else { 0 };
    if let Some(tm0) = v.get("tm0").and_then(|x| x.as_i64()) {
        b.actors[uid].tiles_moved = tm0.clamp(0, 127) as i8;
    }
    if let Some(us0) = v.get("us0").and_then(|x| x.as_i64()) {
        b.actors[uid].used_skill = if us0 != 0 { 1 } else { 0 };
    }
    if let Some(ic) = v.get("isCamp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))) {
        b.is_camp = ic;
    }
    if let Some(ia) = v.get("isAmbush").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))) {
        b.is_ambush = ia;
    }
    if let Some(esk) = v.get("esk") {
        if let Some(warr) = esk.get("w").and_then(|x| x.as_array()) {
            if warr.len() >= 4 {
                let wmin = warr[0].as_i64().unwrap_or(0) as i16;
                let wmax = warr[1].as_i64().unwrap_or(0) as i16;
                if wmax > 0 { b.actors[uid].dmg_min = wmin; b.actors[uid].dmg_max = wmax; }
                let warm = warr[2].as_i64().unwrap_or(100) as f32 * 0.01;
                let wdir = warr[3].as_i64().unwrap_or(25) as f32 * 0.01;
                if warm > 0.05 { b.actors[uid].arm_mult = warm; }
                if wdir > 0.0 && wdir <= 1.0 { b.actors[uid].dir_mult = wdir; }
            }
        }
        if let Some(sarr) = esk.get("s").and_then(|x| x.as_array()) {
            let converted: Vec<Value> = sarr.iter().filter_map(|it| {
                let a = it.as_array()?;
                if a.len() < 10 { return None; }
                let fl = (if a[6].as_i64().unwrap_or(0) != 0 { 1 } else { 0 })
                    | (if a[7].as_i64().unwrap_or(0) != 0 { 2 } else { 0 })
                    | (if a[8].as_i64().unwrap_or(0) != 0 { 4 } else { 0 })
                    | (if a[9].as_i64().unwrap_or(0) != 0 { 8 } else { 0 });
                Some(json!([a[0], a[1], a[2], a[3], a[4], a[5], fl]))
            }).collect();
            if !converted.is_empty() {
                b.actors[uid].parse_live_skill_slots(&converted);
                b.actors[uid].hydrate_default_skill_slots();
                let mut has_r_slot = false;
                let mut r_usable = false;
                let mut rel_usable = false;
                let mut best_r_ap = 0i8;
                let mut best_r_fat = 0i8;
                let mut best_r_min = 0i8;
                let mut best_r_max = 0i8;
                let n_sl = (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS);
                for si in 0..n_sl {
                    let sl = b.actors[uid].skill_slots[si];
                    let usable = (sl.flags & SSLOT_FL_USABLE) != 0;
                    match sl.ssid {
                        SSID_PRIMARY_RANGED | SSID_AIMED_SHOT => {
                            has_r_slot = true;
                            if usable { r_usable = true; }
                            if sl.ssid == SSID_PRIMARY_RANGED && sl.max_r > best_r_max {
                                best_r_ap = sl.ap_cost;
                                best_r_fat = sl.fat_cost;
                                best_r_min = sl.min_r;
                                best_r_max = sl.max_r;
                            }
                        }
                        SSID_FIRE_HANDGONNE => {
                            has_r_slot = true;
                            b.actors[uid].flags2 |= FL2_HAS_FIREARM;
                            b.actors[uid].skills |= SK_FIRE_HANDGONNE;
                            if usable { r_usable = true; }
                        }
                        SSID_RELOAD => {
                            b.actors[uid].flags |= FL_IS_XBOW;
                            if usable { rel_usable = true; }
                        }
                        SSID_RELOAD_HANDGONNE => {
                            b.actors[uid].flags2 |= FL2_HAS_FIREARM;
                            if usable { rel_usable = true; }
                        }
                        _ => {}
                    }
                }
                if has_r_slot {
                    b.actors[uid].flags |= FL_IS_RANGED;
                    if b.actors[uid].ammo == 0 && (r_usable || rel_usable) {
                        b.actors[uid].ammo = 12;
                    }
                    if best_r_max > b.actors[uid].pri_max_r {
                        b.actors[uid].pri_ap = best_r_ap.max(2);
                        b.actors[uid].pri_fat = best_r_fat;
                        b.actors[uid].pri_min_r = best_r_min.max(1);
                        b.actors[uid].pri_max_r = best_r_max;
                    }
                    if r_usable {
                        b.actors[uid].flags |= FL_IS_LOADED;
                    } else if rel_usable {
                        b.actors[uid].flags &= !FL_IS_LOADED;
                    }
                }
            }
        }
    }
    Some((b, uid, ext_to_uid))
}

/// Parallel extraction of 76-dim Gen 91 EBC6 gold microstep samples (`EBCD v5`) from live JSONL.
pub fn extract_ebc_dataset_v6_from_live_jsonl(
    jsonl_path: &str,
    out_bin_path: &str,
    require_clean_g88: bool,
) -> Result<String, String> {
    let raw = std::fs::read_to_string(jsonl_path).map_err(|e| format!("read {jsonl_path}: {e}"))?;
    let lines: Vec<&str> = raw.lines().filter(|l| !l.trim().is_empty()).collect();
    let total_lines = lines.len();

    let pool = rayon::ThreadPoolBuilder::new()
        .stack_size(16 * 1024 * 1024)
        .build()
        .map_err(|e| format!("rayon pool: {e}"))?;
    let fam_attempted: [AtomicU32; EBC_NUM_FAMILIES] = std::array::from_fn(|_| AtomicU32::new(0));
    let fam_matched: [AtomicU32; EBC_NUM_FAMILIES] = std::array::from_fn(|_| AtomicU32::new(0));
    let fam_strict_matched: [AtomicU32; EBC_NUM_FAMILIES] = std::array::from_fn(|_| AtomicU32::new(0));
    let samples: Vec<Box<EbcSampleV6>> = pool.install(|| lines
        .par_iter()
        .enumerate()
        .filter_map(|(li, line)| {
            let v = serde_json::from_str::<Value>(line).ok()?;
            let snap_val = v.get("snap")?;
            if require_clean_g88 && !is_clean_g88_live_ebc_record(&v, snap_val) {
                return None;
            }
            let (b, uid, ext_to_uid) = board_of_live_record(&v, 91_000 + li as u64)?;
            let (width, height) = (b.map.width, b.map.height);
            let (cands, nc) = generate_enemy_bc_cands_v6(&b, uid);
            if nc < 2 { return None; }
            let camp = v["camp"].as_str().unwrap_or("");
            let fam = camp_str_to_fam(camp, infer_battle_enemy_family(&b, uid)) as u8;
            let fi_cnt = (fam as usize).min(EBC_NUM_FAMILIES - 1);
            fam_attempted[fi_cnt].fetch_add(1, Ordering::Relaxed);

            let fx = v["fx"].as_i64().unwrap_or(0) as i32;
            let fy = v["fy"].as_i64().unwrap_or(0) as i32;
            let ex = v["ex"].as_i64().unwrap_or(fx as i64) as i32;
            let ey = v["ey"].as_i64().unwrap_or(fy as i64) as i32;
            let waited = v["w"].as_i64().unwrap_or(0) != 0;
            let acts = v.get("acts").and_then(|x| x.as_array()).map(|a| a.as_slice()).unwrap_or(&[]);

            let label_idx = classify_live_turn_target(&b, uid, &cands[..nc], &ext_to_uid, fx, fy, ex, ey, waited, acts)?;
            fam_matched[fi_cnt].fetch_add(1, Ordering::Relaxed);
            let end_tile = if ex >= 0 && ex < width as i32 && ey >= 0 && ey < height as i32 {
                (ex * height as i32 + ey) as i16
            } else {
                b.actors[uid].tile
            };
            let d_lbl = if cands[label_idx].dest_tile >= 0 && end_tile >= 0 {
                b.map.tile_dist(cands[label_idx].dest_tile, end_tile)
            } else {
                0
            };
            if d_lbl <= 1 {
                fam_strict_matched[fi_cnt].fetch_add(1, Ordering::Relaxed);
            }
            let hand_idx = match_handwritten_to_cand(&b, uid, &cands[..nc]);
            let bid = v["bid"].as_str().unwrap_or("unknown");
            let bid_hash = hash_str_u32(bid);

            let ctx = EbcTurnCtx::build(&b, uid, Some(fam as usize));
            let role = ctx.role as u8;
            let mut flags = 0u8;
            if b.is_camp { flags |= 1; }
            if b.is_ambush { flags |= 2; }
            if ctx.n_foe_spearwall > 0 { flags |= 4; }
            if b.actors[uid].tiles_moved > 0 || b.actors[uid].used_skill != 0 { flags |= 8; }
            let tactical_eq_mask = compute_tactical_eq_mask(&b, uid, &ctx, &cands[..nc], label_idx);

            let mut act_types = [0u8; MAX_EBC_CANDS];
            let mut sub_ops = [0u8; MAX_EBC_CANDS];
            let mut feats = [[0.0f32; EBC6_FEAT_DIM]; MAX_EBC_CANDS];
            for ci in 0..nc {
                act_types[ci] = cands[ci].act_type;
                sub_ops[ci] = cands[ci].sub_op;
            }
            extract_ebc_features_v6_all(&b, uid, &ctx, &cands[..nc], &mut feats);

            Some(Box::new(EbcSampleV6 {
                bid_hash,
                fam,
                role,
                flags,
                n_cands: nc as u8,
                label_idx: label_idx as u8,
                hand_idx,
                tactical_eq_mask,
                act_types,
                sub_ops,
                feats,
            }))
        })
        .collect());

    write_ebc_dataset_v5_bin(&samples, out_bin_path)?;

    let mut fam_tot = [0usize; EBC_NUM_FAMILIES];
    let mut fam_hand_ok = [0usize; EBC_NUM_FAMILIES];
    let mut role_tot = [0usize; EBC6_NUM_ROLES];
    let mut n_camp = 0usize;
    let mut n_ambush = 0usize;
    let mut n_spw = 0usize;
    let mut n_mid = 0usize;
    let mut tot_hand_ok = 0usize;
    let mut tot_att = 0usize;
    let mut tot_mat = 0usize;
    let mut tot_strict = 0usize;
    for s in &samples {
        let fi = (s.fam as usize).min(EBC_NUM_FAMILIES - 1);
        fam_tot[fi] += 1;
        role_tot[(s.role as usize).min(EBC6_NUM_ROLES - 1)] += 1;
        if (s.flags & 1) != 0 { n_camp += 1; }
        if (s.flags & 2) != 0 { n_ambush += 1; }
        if (s.flags & 4) != 0 { n_spw += 1; }
        if (s.flags & 8) != 0 { n_mid += 1; }
        if s.hand_idx == s.label_idx {
            fam_hand_ok[fi] += 1;
            tot_hand_ok += 1;
        }
    }
    let fam_names = EBC_FAM_NAMES;
    let mut by_fam = serde_json::Map::new();
    for fi in 0..EBC_NUM_FAMILIES {
        let att = fam_attempted[fi].load(Ordering::Relaxed) as usize;
        let mat = fam_matched[fi].load(Ordering::Relaxed) as usize;
        let smat = fam_strict_matched[fi].load(Ordering::Relaxed) as usize;
        tot_att += att;
        tot_mat += mat;
        tot_strict += smat;
        let mr = if att > 0 { 100.0 * (mat as f64) / (att as f64) } else { 0.0 };
        let smr = if att > 0 { 100.0 * (smat as f64) / (att as f64) } else { 0.0 };
        let acc = if fam_tot[fi] > 0 { 100.0 * (fam_hand_ok[fi] as f64) / (fam_tot[fi] as f64) } else { 0.0 };
        by_fam.insert(fam_names[fi].to_string(), json!({
            "n": fam_tot[fi],
            "attempted": att,
            "matched": mat,
            "match_rate_pct": (mr * 100.0).round() / 100.0,
            "strict_dtile1_pct": (smr * 100.0).round() / 100.0,
            "hand_top1_pct": (acc * 100.0).round() / 100.0,
        }));
    }
    let hand_pct = if !samples.is_empty() { 100.0 * (tot_hand_ok as f64) / (samples.len() as f64) } else { 0.0 };
    let match_pct = if tot_att > 0 { 100.0 * (tot_mat as f64) / (tot_att as f64) } else { 0.0 };
    let strict_pct = if tot_att > 0 { 100.0 * (tot_strict as f64) / (tot_att as f64) } else { 0.0 };
    Ok(json!({
        "ebcd_version": 5,
        "total_lines": total_lines,
        "attempted_turns": tot_att,
        "matched_turns": tot_mat,
        "turn_match_rate_pct": (match_pct * 100.0).round() / 100.0,
        "strict_dtile1_pct": (strict_pct * 100.0).round() / 100.0,
        "extracted_samples": samples.len(),
        "handwritten_top1_pct": (hand_pct * 100.0).round() / 100.0,
        "role_counts": role_tot,
        "subsets": {"camp": n_camp, "ambush": n_ambush, "spearwall": n_spw, "step_gt_0": n_mid},
        "by_family": by_fam,
    })
    .to_string())
}

fn write_ebc_dataset_bin(samples: &[Box<EbcSample>], out_path: &str) -> Result<(), String> {
    let mut buf = Vec::with_capacity(12 + samples.len() * 2600);
    buf.extend_from_slice(b"EBCD");
    buf.extend_from_slice(&4u32.to_le_bytes());
    buf.extend_from_slice(&(samples.len() as u32).to_le_bytes());
    for s in samples {
        buf.extend_from_slice(&s.bid_hash.to_le_bytes());
        buf.push(s.fam);
        buf.push(s.n_cands);
        buf.push(s.label_idx);
        buf.push(s.hand_idx);
        let nc = s.n_cands as usize;
        for ci in 0..nc {
            buf.push(s.act_types[ci]);
        }
        for ci in 0..nc {
            buf.push(s.sub_ops[ci]);
        }
        for ci in 0..nc {
            for j in 0..EBC_FEAT_DIM {
                buf.extend_from_slice(&s.feats[ci][j].to_le_bytes());
            }
        }
    }
    std::fs::write(out_path, &buf).map_err(|e| format!("write {out_path}: {e}"))
}

/// Check whether a live JSONL enemy-turn record satisfies the Gen 88 Round 6 clean telemetry gate
/// (`protocol_version == "gen88.round6.v1"` or `has_base_ap_max == true`).
#[inline]
pub fn is_clean_g88_live_ebc_record(v: &Value, snap_val: &Value) -> bool {
    let pv_ok = v.get("protocol_version").and_then(|x| x.as_str()) == Some(GEN88_PROTOCOL_VERSION)
        || snap_val.get("protocol_version").and_then(|x| x.as_str()) == Some(GEN88_PROTOCOL_VERSION)
        || v.get("pv").and_then(|x| x.as_str()) == Some(GEN88_PROTOCOL_VERSION)
        || snap_val.get("pv").and_then(|x| x.as_str()) == Some(GEN88_PROTOCOL_VERSION);
    if pv_ok {
        return true;
    }
    if v.get("has_base_ap_max").and_then(|x| x.as_bool()) == Some(true)
        || snap_val.get("has_base_ap_max").and_then(|x| x.as_bool()) == Some(true)
    {
        return true;
    }
    false
}

/// Parallel extraction of 64-dim Enemy BC gold samples from live JSONL (`enemy_bc_live_raw.jsonl`).
pub fn extract_ebc_dataset_from_live_jsonl(jsonl_path: &str, out_bin_path: &str) -> Result<String, String> {
    extract_ebc_dataset_from_live_jsonl_opts(jsonl_path, out_bin_path, false)
}

/// Filtered variant enforcing the Gen 88 clean telemetry gate (`protocol_version == "gen88.round6.v1"` or `has_base_ap_max`).
pub fn extract_ebc_dataset_from_live_jsonl_opts(
    jsonl_path: &str,
    out_bin_path: &str,
    require_clean_g88: bool,
) -> Result<String, String> {
    let raw = std::fs::read_to_string(jsonl_path).map_err(|e| format!("read {jsonl_path}: {e}"))?;
    let lines: Vec<&str> = raw.lines().filter(|l| !l.trim().is_empty()).collect();
    let total_lines = lines.len();

    let pool = rayon::ThreadPoolBuilder::new()
        .stack_size(16 * 1024 * 1024)
        .build()
        .map_err(|e| format!("rayon pool: {e}"))?;
    let fam_attempted: [AtomicU32; EBC_NUM_FAMILIES] = std::array::from_fn(|_| AtomicU32::new(0));
    let fam_matched: [AtomicU32; EBC_NUM_FAMILIES] = std::array::from_fn(|_| AtomicU32::new(0));
    let samples: Vec<Box<EbcSample>> = pool.install(|| lines
        .par_iter()
        .enumerate()
        .flat_map(|(li, line)| {
            let mut out_v: Vec<Box<EbcSample>> = Vec::with_capacity(2);
            let Ok(v) = serde_json::from_str::<Value>(line) else { return out_v; };
            let Some(snap_val) = v.get("snap") else { return out_v; };
            if require_clean_g88 && !is_clean_g88_live_ebc_record(&v, snap_val) {
                return out_v;
            }
            let Ok(snap_str) = serde_json::to_string(snap_val) else { return out_v; };
            let Ok((mut b, _)) = parse_live_public_json(&snap_str, 85_000 + li as u64) else { return out_v; };

            // Map external IDs in `snap.actors` to FlatBattleState UIDs
            let mut ext_to_uid: Vec<(i64, usize)> = Vec::with_capacity(MAX_ACTORS);
            if let Some(arr) = snap_val.get("actors").and_then(|x| x.as_array()) {
                for (i, av) in arr.iter().take(b.n_actors).enumerate() {
                    if let Some(eid) = av.get("id").and_then(|x| x.as_i64()) {
                        ext_to_uid.push((eid, i));
                    }
                }
            }
            // Inject FoW-hidden alive enemies from `v["hid"]` so simulator sees true board
            let width = b.map.width;
            let height = b.map.height;
            if let Some(harr) = v.get("hid").and_then(|x| x.as_array()) {
                for hv in harr {
                    if b.n_actors >= MAX_ACTORS { break; }
                    let hid_id = hv.get("id").and_then(|x| x.as_i64()).unwrap_or(-1);
                    if hid_id >= 0 && ext_to_uid.iter().any(|&(e, _)| e == hid_id) { continue; }
                    let hx = hv.get("x").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (width - 1) as i64) as usize;
                    let hy = hv.get("y").and_then(|x| x.as_i64()).unwrap_or(0).clamp(0, (height - 1) as i64) as usize;
                    let ht = (hx * height + hy) as i16;
                    if b.occ_actor[ht as usize] >= 0 { continue; }
                    let uid = b.n_actors;
                    let mut a = FlatActor::default();
                    a.uid = uid as u16;
                    a.side = 1;
                    a.orig_side = 1;
                    a.tile = ht;
                    a.flags = FL_ALIVE | FL_IS_LOADED;
                    a.hp = hv["hp"].as_i64().unwrap_or(80).max(1) as i16;
                    a.hp_max = hv["hpMax"].as_i64().unwrap_or(a.hp as i64).max(1) as i16;
                    a.body_arm = hv["bArm"].as_i64().unwrap_or(0) as i16;
                    a.body_arm_max = a.body_arm.max(1);
                    a.head_arm = hv["hArm"].as_i64().unwrap_or(0) as i16;
                    a.head_arm_max = a.head_arm.max(1);
                    a.fat = hv["fat"].as_i64().unwrap_or(0) as i16;
                    a.fat_max = hv["fatMax"].as_i64().unwrap_or(100).max(1) as i16;
                    a.ap = hv["ap"].as_i64().unwrap_or(9) as i16;
                    a.ap_max = a.ap.max(9);
                    a.ammo = 20;
                    a.msk = hv["msk"].as_i64().unwrap_or(60) as i16;
                    a.rsk = hv["rsk"].as_i64().unwrap_or(40) as i16;
                    a.mdef = hv["mdef"].as_i64().unwrap_or(5) as i16;
                    a.rdef = hv["rdef"].as_i64().unwrap_or(5) as i16;
                    a.init = hv["init"].as_i64().unwrap_or(90) as i16;
                    a.dmg_min = hv["dMin"].as_i64().unwrap_or(25) as i16;
                    a.dmg_max = hv["dMax"].as_i64().unwrap_or(45) as i16;
                    a.morale = hv["mor"].as_i64().unwrap_or(3) as i8;
                    a.skills = SK_PRIMARY_MELEE;
                    a.hydrate_default_skill_slots();
                    b.actors[uid] = a;
                    b.occ_actor[ht as usize] = uid as i16;
                    b.n_actors += 1;
                    if hid_id >= 0 { ext_to_uid.push((hid_id, uid)); }
                }
            }

            let Some(target_eid) = v["eid"].as_i64() else { return out_v; };
            let Some(&(_, uid)) = ext_to_uid.iter().find(|&&(e, _)| e == target_eid) else { return out_v; };
            if !b.actors[uid].alive() { return out_v; }

            // Inferred pre-G90 records snapshot before the acting enemy's own turn-start stance expiration
            let src_s = v.get("source").and_then(|x| x.as_str()).unwrap_or("");
            let is_true_microstep = src_s == "g91_microstep_s1";
            if src_s != "g90_direct_s1" && !is_true_microstep {
                b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
            }

            // Hydrate exact live acting enemy AP/Fat/Morale + mid-turn microstep flags + `esk` weapon/skills!
            b.actors[uid].ap = v["ap0"].as_i64().unwrap_or(b.actors[uid].ap as i64) as i16;
            if b.actors[uid].ap_max < b.actors[uid].ap || b.actors[uid].ap_max <= 0 {
                b.actors[uid].ap_max = b.actors[uid].ap.max(9);
            }
            b.actors[uid].fat = v["fat0"].as_i64().unwrap_or(b.actors[uid].fat as i64) as i16;
            b.actors[uid].morale = v["mor0"].as_i64().unwrap_or(b.actors[uid].morale as i64) as i8;
            b.actors[uid].wait_spent = if v["fw"].as_i64().unwrap_or(0) != 0 { 1 } else { 0 };
            if let Some(tm0) = v.get("tm0").and_then(|x| x.as_i64()) {
                b.actors[uid].tiles_moved = tm0.clamp(0, 127) as i8;
            }
            if let Some(us0) = v.get("us0").and_then(|x| x.as_i64()) {
                b.actors[uid].used_skill = if us0 != 0 { 1 } else { 0 };
            }
            if let Some(ic) = v.get("isCamp").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))) {
                b.is_camp = ic;
            }
            if let Some(ia) = v.get("isAmbush").and_then(|x| x.as_bool().or_else(|| x.as_i64().map(|n| n != 0))) {
                b.is_ambush = ia;
            }
            if let Some(esk) = v.get("esk") {
                if let Some(warr) = esk.get("w").and_then(|x| x.as_array()) {
                    if warr.len() >= 4 {
                        let wmin = warr[0].as_i64().unwrap_or(0) as i16;
                        let wmax = warr[1].as_i64().unwrap_or(0) as i16;
                        if wmax > 0 { b.actors[uid].dmg_min = wmin; b.actors[uid].dmg_max = wmax; }
                        let warm = warr[2].as_i64().unwrap_or(100) as f32 * 0.01;
                        let wdir = warr[3].as_i64().unwrap_or(25) as f32 * 0.01;
                        if warm > 0.05 { b.actors[uid].arm_mult = warm; }
                        if wdir > 0.0 && wdir <= 1.0 { b.actors[uid].dir_mult = wdir; }
                    }
                }
                if let Some(sarr) = esk.get("s").and_then(|x| x.as_array()) {
                    let converted: Vec<Value> = sarr.iter().filter_map(|it| {
                        let a = it.as_array()?;
                        if a.len() < 10 { return None; }
                        let fl = (if a[6].as_i64().unwrap_or(0) != 0 { 1 } else { 0 })
                            | (if a[7].as_i64().unwrap_or(0) != 0 { 2 } else { 0 })
                            | (if a[8].as_i64().unwrap_or(0) != 0 { 4 } else { 0 })
                            | (if a[9].as_i64().unwrap_or(0) != 0 { 8 } else { 0 });
                        Some(json!([a[0], a[1], a[2], a[3], a[4], a[5], fl]))
                    }).collect();
                    if !converted.is_empty() {
                        b.actors[uid].parse_live_skill_slots(&converted);
                        b.actors[uid].hydrate_default_skill_slots();
                        // Hydrate ranged/firearm/loaded flags strictly from turn-start `esk.s` (zero leakage from `acts`!)
                        let mut has_r_slot = false;
                        let mut r_usable = false;
                        let mut rel_usable = false;
                        let mut best_r_ap = 0i8;
                        let mut best_r_fat = 0i8;
                        let mut best_r_min = 0i8;
                        let mut best_r_max = 0i8;
                        let n_sl = (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS);
                        for si in 0..n_sl {
                            let sl = b.actors[uid].skill_slots[si];
                            let usable = (sl.flags & SSLOT_FL_USABLE) != 0;
                            match sl.ssid {
                                SSID_PRIMARY_RANGED | SSID_AIMED_SHOT => {
                                    has_r_slot = true;
                                    if usable { r_usable = true; }
                                    if sl.ssid == SSID_PRIMARY_RANGED && sl.max_r > best_r_max {
                                        best_r_ap = sl.ap_cost;
                                        best_r_fat = sl.fat_cost;
                                        best_r_min = sl.min_r;
                                        best_r_max = sl.max_r;
                                    }
                                }
                                SSID_FIRE_HANDGONNE => {
                                    has_r_slot = true;
                                    b.actors[uid].flags2 |= FL2_HAS_FIREARM;
                                    b.actors[uid].skills |= SK_FIRE_HANDGONNE;
                                    if usable { r_usable = true; }
                                }
                                SSID_RELOAD => {
                                    b.actors[uid].flags |= FL_IS_XBOW;
                                    if usable { rel_usable = true; }
                                }
                                SSID_RELOAD_HANDGONNE => {
                                    b.actors[uid].flags2 |= FL2_HAS_FIREARM;
                                    if usable { rel_usable = true; }
                                }
                                _ => {}
                            }
                        }
                        if has_r_slot {
                            b.actors[uid].flags |= FL_IS_RANGED;
                            if b.actors[uid].ammo == 0 && (r_usable || rel_usable) {
                                b.actors[uid].ammo = 12;
                            }
                            if best_r_max > b.actors[uid].pri_max_r {
                                b.actors[uid].pri_ap = best_r_ap.max(2);
                                b.actors[uid].pri_fat = best_r_fat;
                                b.actors[uid].pri_min_r = best_r_min.max(1);
                                b.actors[uid].pri_max_r = best_r_max;
                            }
                            if r_usable {
                                b.actors[uid].flags |= FL_IS_LOADED;
                            } else if rel_usable {
                                b.actors[uid].flags &= !FL_IS_LOADED;
                            }
                        }
                    }
                }
            }

            let (cands, nc) = generate_enemy_bc_cands(&b, uid);
            if nc < 2 { return out_v; }
            let camp = v["camp"].as_str().unwrap_or("");
            let fam = camp_str_to_fam(camp, infer_battle_enemy_family(&b, uid)) as u8;
            let fi_cnt = (fam as usize).min(EBC_NUM_FAMILIES - 1);
            fam_attempted[fi_cnt].fetch_add(1, Ordering::Relaxed);

            let fx = v["fx"].as_i64().unwrap_or(0) as i32;
            let fy = v["fy"].as_i64().unwrap_or(0) as i32;
            let ex = v["ex"].as_i64().unwrap_or(fx as i64) as i32;
            let ey = v["ey"].as_i64().unwrap_or(fy as i64) as i32;
            let waited = v["w"].as_i64().unwrap_or(0) != 0;
            let acts = v.get("acts").and_then(|x| x.as_array()).map(|a| a.as_slice()).unwrap_or(&[]);

            let Some(label_idx) = classify_live_turn_target(&b, uid, &cands[..nc], &ext_to_uid, fx, fy, ex, ey, waited, acts) else {
                return out_v;
            };
            fam_matched[fi_cnt].fetch_add(1, Ordering::Relaxed);
            let hand_idx = match_handwritten_to_cand(&b, uid, &cands[..nc]);
            let bid = v["bid"].as_str().unwrap_or("unknown");
            let bid_hash = hash_str_u32(bid);

            let ctx = EbcTurnCtx::build(&b, uid, Some(fam as usize));
            let mut act_types = [0u8; MAX_EBC_CANDS];
            let mut sub_ops = [0u8; MAX_EBC_CANDS];
            let mut feats = [[0.0f32; EBC_FEAT_DIM]; MAX_EBC_CANDS];
            for ci in 0..nc {
                act_types[ci] = cands[ci].act_type;
                sub_ops[ci] = cands[ci].sub_op;
                feats[ci] = extract_ebc_features_ctx_v5(&b, uid, &ctx, &cands[ci]);
            }
            out_v.push(Box::new(EbcSample {
                bid_hash,
                fam,
                n_cands: nc as u8,
                label_idx: label_idx as u8,
                hand_idx,
                act_types,
                sub_ops,
                feats,
            }));

            // Gen 87 Pillar 2: Emit 2nd-action remaining 4..5 AP Shieldwall sub-decision sample for legacy whole-turn logs!
            if !is_true_microstep && b.actors[uid].has_shield() && (b.actors[uid].skills & SK_SHIELDWALL) != 0 && !waited {
                let first_act_atk = acts.first().and_then(|av| av["sid"].as_str()).map(|s| {
                    let ss = ssid_from_name(s);
                    ss == SSID_PRIMARY_MELEE || ss == SSID_SPLIT_SHIELD || ss == SSID_STUN
                }).unwrap_or(false);
                let did_second_sw = acts.iter().skip(1).any(|av| {
                    av["sid"].as_str().map(ssid_from_name) == Some(SSID_SHIELDWALL)
                });
                let did_second_atk = acts.iter().skip(1).any(|av| {
                    matches!(av["sid"].as_str().map(ssid_from_name), Some(SSID_PRIMARY_MELEE | SSID_SPLIT_SHIELD | SSID_STUN))
                });
                let first_ap = b.actors[uid].pri_ap.clamp(4, 5) as i16;
                let rem_ap = b.actors[uid].ap - first_ap;
                let end_t = if ex >= 0 && ex < width as i32 && ey >= 0 && ey < height as i32 {
                    (ex * height as i32 + ey) as i16
                } else {
                    b.actors[uid].tile
                };
                if first_act_atk && (4..=5).contains(&rem_ap) && end_t == b.actors[uid].tile {
                    let mut b2 = b.fast_clone(85_500 + li as u64);
                    b2.actors[uid].ap = rem_ap;
                    b2.actors[uid].used_skill = 1;
                    b2.actors[uid].fat = (b2.actors[uid].fat + b2.actors[uid].pri_fat as i16).min(b2.actors[uid].fat_max);
                    let (c2, nc2) = generate_enemy_bc_cands(&b2, uid);
                    if nc2 >= 2 && c2[..nc2].iter().any(|c| c.act_type == EACT_SHIELDWALL) {
                        let lbl2 = if did_second_sw {
                            c2[..nc2].iter().position(|c| c.act_type == EACT_SHIELDWALL)
                        } else if did_second_atk {
                            c2[..nc2].iter().position(|c| c.act_type == EACT_ATTACK_MELEE)
                        } else {
                            c2[..nc2].iter().position(|c| c.act_type == EACT_WAIT_OR_PASS)
                        };
                        if let Some(l2) = lbl2 {
                            let h2 = match_handwritten_to_cand(&b2, uid, &c2[..nc2]);
                            let ctx2 = EbcTurnCtx::build(&b2, uid, Some(fam as usize));
                            let mut at2 = [0u8; MAX_EBC_CANDS];
                            let mut so2 = [0u8; MAX_EBC_CANDS];
                            let mut ft2 = [[0.0f32; EBC_FEAT_DIM]; MAX_EBC_CANDS];
                            for ci in 0..nc2 {
                                at2[ci] = c2[ci].act_type;
                                so2[ci] = c2[ci].sub_op;
                                ft2[ci] = extract_ebc_features_ctx_v5(&b2, uid, &ctx2, &c2[ci]);
                            }
                            out_v.push(Box::new(EbcSample {
                                bid_hash,
                                fam,
                                n_cands: nc2 as u8,
                                label_idx: l2 as u8,
                                hand_idx: h2,
                                act_types: at2,
                                sub_ops: so2,
                                feats: ft2,
                            }));
                        }
                    }
                }
            }
            out_v
        })
        .collect());

    write_ebc_dataset_bin(&samples, out_bin_path)?;

    let mut fam_tot = [0usize; EBC_NUM_FAMILIES];
    let mut fam_hand_ok = [0usize; EBC_NUM_FAMILIES];
    let mut tot_hand_ok = 0usize;
    let mut tot_att = 0usize;
    let mut tot_mat = 0usize;
    for s in &samples {
        let fi = (s.fam as usize).min(EBC_NUM_FAMILIES - 1);
        fam_tot[fi] += 1;
        if s.hand_idx == s.label_idx {
            fam_hand_ok[fi] += 1;
            tot_hand_ok += 1;
        }
    }
    let fam_names = EBC_FAM_NAMES;
    let mut by_fam = serde_json::Map::new();
    for fi in 0..EBC_NUM_FAMILIES {
        let att = fam_attempted[fi].load(Ordering::Relaxed) as usize;
        let mat = fam_matched[fi].load(Ordering::Relaxed) as usize;
        tot_att += att;
        tot_mat += mat;
        let mr = if att > 0 { 100.0 * (mat as f64) / (att as f64) } else { 0.0 };
        let acc = if fam_tot[fi] > 0 { 100.0 * (fam_hand_ok[fi] as f64) / (fam_tot[fi] as f64) } else { 0.0 };
        by_fam.insert(fam_names[fi].to_string(), json!({
            "n": fam_tot[fi],
            "attempted": att,
            "matched": mat,
            "match_rate_pct": (mr * 100.0).round() / 100.0,
            "hand_top1_pct": (acc * 100.0).round() / 100.0,
        }));
    }
    let hand_pct = if !samples.is_empty() { 100.0 * (tot_hand_ok as f64) / (samples.len() as f64) } else { 0.0 };
    let match_pct = if tot_att > 0 { 100.0 * (tot_mat as f64) / (tot_att as f64) } else { 0.0 };
    Ok(json!({
        "total_lines": total_lines,
        "attempted_turns": tot_att,
        "matched_turns": tot_mat,
        "turn_match_rate_pct": (match_pct * 100.0).round() / 100.0,
        "extracted_samples": samples.len(),
        "handwritten_top1_pct": (hand_pct * 100.0).round() / 100.0,
        "by_family": by_fam,
    })
    .to_string())
}

/// Generate `50k-100k` pretraining enemy decision samples across all 6 enemy families from procedural battles.
pub fn extract_ebc_pretrain_from_procgen(n_battles: usize, seed_base: u64, out_bin_path: &str) -> Result<String, String> {
    let fams: [u8; 7] = [0, 1, 2, 3, 4, 8, 10]; // Nomads, Ancient, Nobles, Orcs, Necro, Southern, Heavy Orcs/Beasts
    let pool = rayon::ThreadPoolBuilder::new()
        .stack_size(16 * 1024 * 1024)
        .build()
        .map_err(|e| format!("rayon pool: {e}"))?;
    let samples: Vec<Box<EbcSample>> = pool.install(|| (0..n_battles)
        .into_par_iter()
        .flat_map(|bi| {
            let seed = seed_base + bi as u64 * 17 + 1;
            let ef = fams[bi % fams.len()];
            let tier = ((bi / 7) % 3) as u8;
            let p_style = ((bi / 21) % 5) as u8;
            let mut b = generate_procedural_battle(seed, tier, p_style, ef);
            let bid_hash = ((seed ^ 0xA1B2_C3D4) as u32).max(1);
            let mut out = Vec::with_capacity(140);
            while b.round < 18 {
                let (ended, _) = is_battle_over(&b);
                if ended { break; }
                start_new_round(&mut b);
                while let Some(u16_id) = b.pop_tq() {
                    let (e2, _) = is_battle_over(&b);
                    if e2 { break; }
                    let uid = u16_id as usize;
                    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 { continue; }
                    if b.actors[uid].wait_spent == 0 && !on_actor_turn_start(&mut b, uid) { continue; }
                    if b.actors[uid].side == 1 && b.actors[uid].ap >= 4 {
                        let (cands, nc) = generate_enemy_bc_cands(&b, uid);
                        if nc >= 2 {
                            let teacher_idx = match_handwritten_to_cand(&b, uid, &cands[..nc]);
                            let fam = infer_battle_enemy_family(&b, uid) as u8;
                            let ctx = EbcTurnCtx::build(&b, uid, Some(fam as usize));
                            let mut act_types = [0u8; MAX_EBC_CANDS];
                            let mut sub_ops = [0u8; MAX_EBC_CANDS];
                            let mut feats = [[0.0f32; EBC_FEAT_DIM]; MAX_EBC_CANDS];
                            for ci in 0..nc {
                                act_types[ci] = cands[ci].act_type;
                                sub_ops[ci] = cands[ci].sub_op;
                                feats[ci] = extract_ebc_features_ctx_v5(&b, uid, &ctx, &cands[ci]);
                            }
                            out.push(Box::new(EbcSample {
                                bid_hash,
                                fam,
                                n_cands: nc as u8,
                                label_idx: teacher_idx,
                                hand_idx: teacher_idx,
                                act_types,
                                sub_ops,
                                feats,
                            }));
                        }
                    }
                    let rg = if b.actors[uid].side == 0 { REGIME_DEFAULT } else { REGIME_ENEMY_AGGRO };
                    let mut safety = 0;
                    let mut did_wait = false;
                    while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && safety < 8 {
                        safety += 1;
                        match step_actor_regime(&mut b, uid, rg) {
                            2 => { wait_actor_turn(&mut b, uid); did_wait = true; break; }
                            0 => { b.actors[uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                        b.actors[uid].is_turn_done = 1;
                    }
                    if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                        on_actor_turn_end(&mut b, uid);
                    }
                }
            }
            out
        })
        .collect());

    write_ebc_dataset_bin(&samples, out_bin_path)?;
    Ok(json!({"n_battles": n_battles, "extracted_samples": samples.len()}).to_string())
}

/// Measure exact single-core Rust playout throughput: Pure Aggro vs 80% Enemy BC + 20% Aggro (gate: degradation < 15%).
/// Uses 1 warmup pass + 5 interleaved paired passes and reports the median pair to eliminate cold-start/OS clock jitter.
pub fn bench_ebc_single_core_throughput(n_battles: usize, seed_base: u64) -> String {
    let fams: [u8; 6] = [0, 1, 2, 3, 4, 8];
    let states: Vec<FlatBattleState> = (0..n_battles)
        .map(|i| generate_procedural_battle(seed_base + i as u64 * 31, (i % 3) as u8, (i % 4) as u8, fams[i % 6]))
        .collect();

    let run_pass = |enemy_regime: u8| -> (f64, u64) {
        let t0 = std::time::Instant::now();
        let mut sum_r = 0u64;
        for (i, st) in states.iter().enumerate() {
            let mut b = st.fast_clone(seed_base + 1000 + i as u64);
            let (_, _, r) = playout_battle(&mut b, REGIME_DEFAULT, enemy_regime, 24, seed_base + 1000 + i as u64);
            sum_r += r as u64;
        }
        (t0.elapsed().as_secs_f64() * 1000.0, sum_r)
    };

    // Warmup both code paths so caches and CPU boost state settle before timing
    let _ = run_pass(REGIME_ENEMY_AGGRO_PURE);
    let _ = run_pass(REGIME_ENEMY_BC);

    // 9 interleaved paired passes (alternating order eliminates directional bias).
    // Filter to the 3 pairs with lowest total elapsed time (`ms_p + ms_b`) to reject OS thread preemption spikes
    // under parallel `cargo test`, then take the median `degradation_pct` of those 3 cleanest pairs.
    let mut samples: Vec<(f64, f64, f64, u64, u64)> = Vec::with_capacity(9);
    for rep in 0..9usize {
        let ((ms_p, rp), (ms_b, rb)) = if rep % 2 == 0 {
            (run_pass(REGIME_ENEMY_AGGRO_PURE), run_pass(REGIME_ENEMY_BC))
        } else {
            let b_res = run_pass(REGIME_ENEMY_BC);
            let p_res = run_pass(REGIME_ENEMY_AGGRO_PURE);
            (p_res, b_res)
        };
        let mpr_p = ms_p / rp.max(1) as f64;
        let mpr_b = ms_b / rb.max(1) as f64;
        let deg = (mpr_b / mpr_p.max(1e-6) - 1.0) * 100.0;
        samples.push((deg, ms_p, ms_b, rp, rb));
    }
    samples.sort_by(|a, b| (a.1 + a.2).partial_cmp(&(b.1 + b.2)).unwrap_or(std::cmp::Ordering::Equal));
    let cleanest = &mut samples[..3];
    cleanest.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    let (deg_pct, ms_pure, ms_bc, sum_r_pure, sum_r_bc) = cleanest[1];

    // Also micro-benchmark pure MLP score_cand latency over 100,000 candidates (amortizing base_z once per 16 cands for EBC6!)
    let model = get_enemy_bc_model().unwrap_or_else(|| Arc::new(EnemyBcModel::default()));
    let tm = std::time::Instant::now();
    let mut acc = 0.0f32;
    if model.is_v6_moe {
        let base_f = [0.25f32; EBC6_BASE_DIM];
        let tail_f = [0.25f32; EBC6_TAIL_DIM];
        let mut bz = model.precompute_turn_hidden_v6(&base_f, 0, 0);
        for k in 0..100_000usize {
            let fam = (k >> 4) % EBC_NUM_FAMILIES;
            let role = (k >> 4) % EBC6_NUM_ROLES;
            if (k & 15) == 0 {
                bz = model.precompute_turn_hidden_v6(&base_f, fam, role);
            }
            acc += model.score_cand_tail_v6(fam, role, k % EBC_NUM_ACT_TYPES, k % EBC5_NUM_SUB_OPS, &bz, &tail_f);
        }
    } else {
        let feat = [0.25f32; EBC_FEAT_DIM];
        for k in 0..100_000usize {
            acc += model.score_cand_v5(k % EBC_NUM_FAMILIES, k % EBC_NUM_ACT_TYPES, k % EBC5_NUM_SUB_OPS, &feat);
        }
    }
    let ns_per_cand = tm.elapsed().as_nanos() as f64 / 100_000.0;
    let ms_per_round_pure = ms_pure / sum_r_pure.max(1) as f64;
    let ms_per_round_bc = ms_bc / sum_r_bc.max(1) as f64;

    json!({
        "n_battles": n_battles,
        "ms_pure": (ms_pure * 100.0).round() / 100.0,
        "ms_bc": (ms_bc * 100.0).round() / 100.0,
        "rounds_pure": sum_r_pure,
        "rounds_bc": sum_r_bc,
        "ms_per_round_pure": (ms_per_round_pure * 1000.0).round() / 1000.0,
        "ms_per_round_bc": (ms_per_round_bc * 1000.0).round() / 1000.0,
        "degradation_pct": (deg_pct * 100.0).round() / 100.0,
        "ns_per_cand": (ns_per_cand * 10.0).round() / 10.0,
        "sink": acc,
        "ebc_loaded": get_enemy_bc_model().is_some(),
    })
    .to_string()
}
