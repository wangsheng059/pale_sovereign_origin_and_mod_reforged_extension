//! Crusader skills and their target and resource rules.

use super::actions::*;
use super::control::clear_angler_net_6ap;
use crate::combat::{AttackProfile, execute_attack, on_actor_killed};
use crate::state::*;

/// Pale Crusader 9 actives + `actives.rf_ancestral_summons` / `actives.sb_puri_skill` executor.
pub fn execute_crusader_skill_rs(b: &mut FlatBattleState, uid: usize, target_uid: i16, sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let (req_bit, sub_ssid, def_ap, def_fat, def_rmin, def_rmax) = match sub {
        CRUS_SUB_SANCTIFY => (TAC_CRUS_SANCTIFY, SSID_CRUS_SANCTIFY, 5i16, 20i16, 1i32, 3i32),
        CRUS_SUB_HOLY_SMITE => (TAC_CRUS_HOLY_SMITE, SSID_CRUS_HOLY_SMITE, 6, 20, 1, 2),
        CRUS_SUB_INDICTMENT => (TAC_CRUS_INDICTMENT, SSID_CRUS_INDICTMENT, 4, 15, 1, 5),
        CRUS_SUB_REDEMPTION => (TAC_CRUS_REDEMPTION, SSID_CRUS_REDEMPTION, 4, 15, 1, 4),
        CRUS_SUB_BLESSING => (TAC_CRUS_BLESSING, SSID_CRUS_BLESSING, 4, 15, 0, 3),
        CRUS_SUB_INSPIRATION => (TAC_CRUS_INSPIRATION, SSID_CRUS_INSPIRATION, 4, 15, 1, 3),
        CRUS_SUB_MERCY => (TAC_CRUS_MERCY, SSID_CRUS_MERCY, 4, 15, 1, 1),
        CRUS_SUB_CLEANSE => (TAC_CRUS_CLEANSE, SSID_CRUS_CLEANSE, 3, 10, 0, 3),
        CRUS_SUB_FLAGELLATE => (TAC_CRUS_FLAGELLATE, SSID_CRUS_FLAGELLATE, 2, 5, 0, 0),
        CRUS_SUB_ANCESTRAL_SUMMONS => (TAC_ANCESTRAL_SUMMONS, SSID_ANCESTRAL_SUMMONS, 5, 10, 0, 3),
        _ => return false,
    };
    if (a.tac_abil_mask & req_bit) == 0 || a.is_live_slot_root_unusable(sub_ssid) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(sub_ssid, def_ap, def_fat);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    let (rmin, rmax) = a.slot_range(sub_ssid, def_rmin, def_rmax);
    let side = a.side;
    match sub {
        CRUS_SUB_FLAGELLATE => {
            if a.hp <= 25 {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c - 25).max(0);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].hp -= 10;
            b.actors[uid].kf_turns = b.actors[uid].kf_turns.max(2);
            if !b.actors[uid].is_undead() && b.actors[uid].morale != MORALE_IGNORE {
                b.actors[uid].morale = MORALE_CONFIDENT;
            }
            true
        }
        CRUS_SUB_ANCESTRAL_SUMMONS => {
            let mut spawn_t = -1i16;
            for dir in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                    spawn_t = nb;
                    break;
                }
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_ANCESTRAL_SUMMONS;
            if spawn_t >= 0 && b.n_actors < MAX_ACTORS {
                let nu = b.n_actors;
                let mut sp = FlatActor::default();
                sp.uid = nu as u16;
                sp.side = side;
                sp.orig_side = side;
                sp.faction = a.faction;
                sp.tile = spawn_t;
                sp.flags = FL_ALIVE | FL_SUMMON | FL_UNDEAD;
                sp.effects2 |= EFF2_NON_PLAYER_CTRL;
                sp.morale = MORALE_IGNORE;
                sp.brav = 90;
                sp.hp = 65;
                sp.hp_max = 65;
                sp.body_arm = 90;
                sp.body_arm_max = 90;
                sp.head_arm = 80;
                sp.head_arm_max = 80;
                sp.fat = 0;
                sp.fat_max = 100;
                sp.base_stamina = 100;
                sp.fat_rec = 15;
                sp.ap = 9;
                sp.ap_max = 9;
                sp.init = 85;
                sp.base_init = 85;
                sp.r1_init_base = 85;
                sp.msk = 70;
                sp.r1_msk_unbaked = 70.0;
                sp.mdef = 15;
                sp.base_mdef = 15;
                sp.r1_mdef_unbaked = 15.0;
                sp.rdef = 10;
                sp.base_rdef = 10;
                sp.r1_rdef_unbaked = 10.0;
                sp.dmg_min = 35;
                sp.dmg_max = 50;
                sp.arm_mult = 1.0;
                sp.dir_mult = 0.30;
                sp.reach = 6;
                sp.base_reach = 2;
                sp.vision = 7;
                sp.pri_ap = 4;
                sp.pri_fat = 0;
                sp.pri_min_r = 1;
                sp.pri_max_r = 1;
                sp.ideal_range = 1;
                sp.skills = SK_PRIMARY_MELEE;
                sp.hydrate_default_skill_slots();
                b.actors[nu] = sp;
                b.occ_actor[spawn_t as usize] = nu as i16;
                b.n_actors += 1;
                b.push_tq(nu as u16);
            } else {
                for i in 0..b.n_actors {
                    if b.actors[i].alive_on_map() && b.actors[i].side == side && b.map.tile_dist(a.tile, b.actors[i].tile) <= 3 {
                        b.actors[i].effects |= EFF_CRUS_WARD;
                        b.actors[i].crus_turns = b.actors[i].crus_turns.max(2);
                    }
                }
            }
            true
        }
        CRUS_SUB_SANCTIFY => {
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if !b.actors[tu].alive_on_map() || b.actors[tu].side == side {
                return false;
            }
            let ct = b.actors[tu].tile;
            let d = b.map.tile_dist(a.tile, ct);
            if !(rmin..=rmax).contains(&d) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            for i in 0..b.n_actors {
                if !b.actors[i].alive() || b.actors[i].side == side || b.actors[i].tile < 0 {
                    continue;
                }
                if b.map.tile_dist(ct, b.actors[i].tile) <= 1 {
                    let raw = b.rng.randint(30, 45);
                    let hp_d = if b.actors[i].is_undead() { raw } else { (raw * 2) / 3 };
                    b.actors[i].hp -= hp_d as i16;
                    if side == 0 { b.p_dmg += hp_d; } else { b.e_dmg += hp_d; }
                    if b.actors[i].hp <= 0 {
                        on_actor_killed(b, Some(uid), i, false);
                    }
                }
            }
            true
        }
        CRUS_SUB_HOLY_SMITE | CRUS_SUB_MERCY => {
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if !b.actors[tu].alive_on_map() || b.actors[tu].side == side {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[tu].tile);
            if !(rmin..=rmax).contains(&d) {
                return false;
            }
            let mut p = AttackProfile::primary_of(&a);
            p.ap_cost = ap_c;
            p.fat_cost = fat_c;
            p.fat_is_final = true;
            p.max_r = rmax.max(1);
            p.dmg_mult = if sub == CRUS_SUB_MERCY && b.actors[tu].hp_pct() < 0.50 { 1.50 } else { 1.25 };
            let hp0 = b.actors[tu].hp;
            let hit = execute_attack(b, uid, tu, &p);
            if hit && sub == CRUS_SUB_HOLY_SMITE && b.actors[tu].alive() && b.actors[tu].hp < hp0 {
                if (b.actors[tu].flags2 & FL2_IMM_DAZE) == 0 {
                    b.actors[tu].daze_turns = b.actors[tu].daze_turns.max(1);
                    b.actors[tu].effects |= EFF_DAZED;
                }
            }
            true
        }
        CRUS_SUB_INDICTMENT => {
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if !b.actors[tu].alive_on_map() || b.actors[tu].side == side || (b.actors[tu].effects & EFF_CRUS_INDICTED) != 0 {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[tu].tile);
            if !(rmin..=rmax).contains(&d) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[tu].effects |= EFF_CRUS_INDICTED;
            b.actors[tu].crus_turns = b.actors[tu].crus_turns.max(2);
            true
        }
        CRUS_SUB_REDEMPTION | CRUS_SUB_BLESSING | CRUS_SUB_INSPIRATION | CRUS_SUB_CLEANSE => {
            let au = if target_uid >= 0 { target_uid as usize } else { uid };
            if au >= b.n_actors || !b.actors[au].alive_on_map() || b.actors[au].side != side {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[au].tile);
            if d > rmax || (d < rmin && au != uid) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            match sub {
                CRUS_SUB_REDEMPTION => {
                    b.actors[au].hp = (b.actors[au].hp + 35).min(b.actors[au].hp_max);
                    b.actors[au].effects |= EFF_CRUS_WARD;
                    b.actors[au].crus_turns = b.actors[au].crus_turns.max(2);
                }
                CRUS_SUB_BLESSING => {
                    b.actors[au].effects |= EFF_CRUS_WARD;
                    b.actors[au].crus_turns = b.actors[au].crus_turns.max(2);
                    if !b.actors[au].is_undead() && b.actors[au].morale != MORALE_IGNORE {
                        b.actors[au].morale = (b.actors[au].morale + 1).min(MORALE_CONFIDENT);
                    }
                }
                CRUS_SUB_INSPIRATION => {
                    let max_ap = b.actors[au].dynamic_ap_max();
                    b.actors[au].ap = (b.actors[au].ap + 2).min(max_ap);
                    if b.actors[au].uses_fatigue() {
                        b.actors[au].fat = (b.actors[au].fat - 15).max(0);
                    }
                }
                _ => {
                    b.actors[au].effects &= !(EFF_STUNNED | EFF_DAZED | EFF_POISONED | EFF_UNDEAD_POISON | EFF_CURSED | EFF_CHARMED | EFF_NET | EFF_ROOTED | EFF_WEB | EFF_CRUS_INDICTED);
                    b.actors[au].effects2 &= !(EFF2_SPIDER_POISON | EFF2_PALE_CORPSE_POISON);
                    clear_angler_net_6ap(&mut b.actors[au]);
                    b.actors[au].stun_turns = 0;
                    b.actors[au].daze_turns = 0;
                    b.actors[au].poison_turns = 0;
                    b.actors[au].spider_poison_turns = 0;
                    b.actors[au].spider_poison_stacks = 0;
                    b.actors[au].spider_poison_unticked = 0;
                    b.actors[au].undead_poison_turns = 0;
                    b.actors[au].corpse_poison_turns = 0;
                    b.actors[au].bleed_stacks = 0;
                    b.actors[au].bleed_turns = 0;
                    b.actors[au].curse_turns = 0;
                    b.actors[au].weaken_turns = 0;
                    b.actors[au].weaken_penalty = 0;
                }
            }
            true
        }
        _ => false,
    }
}
