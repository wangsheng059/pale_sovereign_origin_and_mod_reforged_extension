//! Officer commands, company orders and tactical self buffs.

use super::actions::*;
use super::control::clear_angler_net_6ap;
use crate::combat::{check_morale_dir, on_actor_used_active_skill};
use crate::hex::zoc_count_at;
use crate::state::*;

/// Targeted officer/BGP ally command (`1=rf_command`, `2=rf_encourage`, `3=bgp_discerning`, `4=seal_vanguard`, `5=seal_center`, `6=seal_shadow`).
pub fn execute_officer_cmd_rs(b: &mut FlatBattleState, uid: usize, au: usize, sub: i16) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive() || !b.actors[au].alive() {
        return false;
    }
    let a = b.actors[uid];
    if b.actors[au].side != a.side || b.actors[au].non_combatant() {
        return false;
    }
    let d = b.map.tile_dist(a.tile, b.actors[au].tile);
    match sub {
        OFF_SUB_COMMAND => {
            let (rmin, rmax) = a.slot_range(SSID_RF_COMMAND, 1, 3);
            if (a.tac_abil_mask & TAC_RF_COMMAND) == 0
                || a.is_live_slot_root_unusable(SSID_RF_COMMAND)
                || b.actors[au].is_turn_done != 0
                || b.actors[au].is_stunned()
                || b.actors[au].morale == MORALE_FLEEING
                || (b.actors[au].effects & EFF_RF_COMMANDED) != 0
                || !(rmin..=rmax).contains(&d)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_COMMAND, 5, 20);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            // Exact `rf_command_skill.nut`: recover at most +1 AP capped at target's dynamic AP max (never exceeds max AP!)
            let max_ap = b.actors[au].dynamic_ap_max();
            if b.actors[au].ap < max_ap {
                b.actors[au].ap = (b.actors[au].ap + 1).min(max_ap);
            }
            b.actors[au].effects |= EFF_RF_COMMANDED;
            // Promote `au` to the very front of `turn_queue`!
            let target_u16 = au as u16;
            if let Some(pos) = (b.tq_head..b.tq_tail).find(|&idx| b.turn_queue[idx] == target_u16) {
                for k in (b.tq_head..pos).rev() {
                    b.turn_queue[k + 1] = b.turn_queue[k];
                }
                b.turn_queue[b.tq_head] = target_u16;
            } else if b.tq_head > 0 {
                b.tq_head -= 1;
                b.turn_queue[b.tq_head] = target_u16;
            } else if b.tq_tail < MAX_TQ {
                for k in (b.tq_head..b.tq_tail).rev() {
                    b.turn_queue[k + 1] = b.turn_queue[k];
                }
                b.turn_queue[b.tq_head] = target_u16;
                b.tq_tail += 1;
            }
            true
        }
        OFF_SUB_ENCOURAGE => {
            let (rmin, rmax) = a.slot_range(SSID_RF_ENCOURAGE, 1, 2);
            if (a.tac_abil_mask & TAC_RF_ENCOURAGE) == 0
                || (a.effects & EFF_ENCOURAGE_SPENT) != 0
                || a.is_live_slot_root_unusable(SSID_RF_ENCOURAGE)
                || b.actors[au].is_undead()
                || b.actors[au].is_stunned()
                || b.actors[au].morale == MORALE_FLEEING
                || b.actors[au].morale == MORALE_IGNORE
                || b.actors[au].morale >= MORALE_CONFIDENT
                || !(rmin..=rmax).contains(&d)
                || (a.morale as i32) - (b.actors[au].morale as i32) < d
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_ENCOURAGE, 4, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_ENCOURAGE_SPENT;
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            let brv_bonus = (b.actor_effective_bravery(uid) * 0.50).floor() as i32;
            check_morale_dir(b, au, 1, brv_bonus);
            true
        }
        OFF_SUB_BGP_DISCERNING => {
            let (rmin, rmax) = a.slot_range(SSID_BGP_DISCERNING, 1, 4);
            if (a.tac_abil_mask & TAC_BGP_DISCERNING) == 0
                || a.is_live_slot_root_unusable(SSID_BGP_DISCERNING)
                || ((a.flags2 & FL2_LIVE_SKILLS) != 0 && a.discerning_uses_left == 0)
                || b.actors[au].is_summon()
                || (b.actors[au].flags & FL_BEAST) != 0
                || (b.actors[au].effects & EFF_BGP_VESSEL) != 0
                || !(rmin..=rmax).contains(&d)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_BGP_DISCERNING, 3, 8);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[au].effects |= EFF_BGP_VESSEL;
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            if b.actors[uid].discerning_uses_left > 0 {
                b.actors[uid].discerning_uses_left -= 1;
                if b.actors[uid].discerning_uses_left == 0 {
                    b.actors[uid].tac_abil_mask &= !TAC_BGP_DISCERNING;
                }
            }
            true
        }
        OFF_SUB_BGP_SEAL_VANGUARD | OFF_SUB_BGP_SEAL_CENTER | OFF_SUB_BGP_SEAL_SHADOW => {
            let (tac_bit, seal_ssid, eff_bit) = match sub {
                OFF_SUB_BGP_SEAL_VANGUARD => (TAC_BGP_SEAL_VANGUARD, SSID_BGP_SEAL_VANGUARD, EFF_BGP_SEAL_VANGUARD),
                OFF_SUB_BGP_SEAL_CENTER => (TAC_BGP_SEAL_CENTER, SSID_BGP_SEAL_CENTER, EFF_BGP_SEAL_CENTER),
                _ => (TAC_BGP_SEAL_SHADOW, SSID_BGP_SEAL_SHADOW, EFF_BGP_SEAL_SHADOW),
            };
            let (rmin, rmax) = a.slot_range(seal_ssid, 1, 8);
            if (a.tac_abil_mask & tac_bit) == 0
                || b.round > 1
                || a.is_live_slot_root_unusable(seal_ssid)
                || b.actors[au].is_summon()
                || (b.actors[au].flags & FL_BEAST) != 0
                || (b.actors[au].effects & EFF_BGP_SEAL_ANY) != 0
                || !(rmin..=rmax).contains(&d)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(seal_ssid, 0, 0);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].tac_abil_mask &= !tac_bit;
            b.actors[au].effects |= eff_bit;
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            true
        }
        _ => false,
    }
}

/// Self-centered company-wide order / cry (`1=rf_blitzkrieg`, `2=rf_onslaught`, `3=bgp_hunting_hour`, `4=voice_of_davkul`, `5=sb_miracle_skill`).
pub fn execute_company_order_rs(b: &mut FlatBattleState, uid: usize, sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    let side = a.side;
    let fac = a.faction;
    match sub {
        ORD_SUB_BLITZKRIEG => {
            if (a.tac_abil_mask & TAC_RF_BLITZKRIEG) == 0
                || a.is_live_slot_root_unusable(SSID_RF_BLITZKRIEG)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_BLITZKRIEG, 7, 30);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            on_actor_used_active_skill(b, uid, false);
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            // Gen 88 (#16): Exact `rf_blitzkrieg_skill.nut:387-397` spent sync (player roster if PC; self-only for AI/non-PC!)
            b.mark_blitzkrieg_spent_for(uid);
            // Caster gains Adrenaline only (no extra +/-10 fatigue)
            b.actors[uid].effects |= EFF_ADRENALINE;
            b.actors[uid].adrenaline_turns = b.actors[uid].adrenaline_turns.max(1);
            // Nearby same-faction allies within 4 hexes (alive, combatant, non-fleeing, non-stunned/sleeping)
            // require `fat_max - fat >= 10` (if using fatigue), then gain +10 Fatigue and Adrenaline!
            for i in 0..b.n_actors {
                if i == uid {
                    continue;
                }
                let al = b.actors[i];
                if !al.alive()
                    || al.side != side
                    || al.faction != fac
                    || al.non_combatant()
                    || al.morale == MORALE_FLEEING
                    || al.is_stunned()
                    || al.is_sleeping()
                    || al.tile < 0
                    || b.map.tile_dist(a.tile, al.tile) > 4
                {
                    continue;
                }
                if al.uses_fatigue() {
                    if al.fat_max - al.fat < 10 {
                        continue;
                    }
                    b.actors[i].fat = (al.fat + 10).min(al.fat_max);
                }
                b.actors[i].effects |= EFF_ADRENALINE;
                let adr_t = if al.is_turn_done == 0 && al.used_skill == 0 && al.tiles_moved == 0 {
                    2
                } else {
                    1
                };
                b.actors[i].adrenaline_turns = b.actors[i].adrenaline_turns.max(adr_t);
            }
            true
        }
        ORD_SUB_ONSLAUGHT => {
            if (a.tac_abil_mask & TAC_RF_ONSLAUGHT) == 0
                || a.is_live_slot_root_unusable(SSID_RF_ONSLAUGHT)
            {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_RF_ONSLAUGHT, 7, 30);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            on_actor_used_active_skill(b, uid, false);
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            // Gen 88 (#26): Exact `rf_onslaught_skill.nut:618-628` spent sync (player roster if PC; self-only for AI/non-PC!), 2-round duration, temp LB
            b.mark_onslaught_spent_for(uid);
            for i in 0..b.n_actors {
                let al = b.actors[i];
                if al.alive()
                    && al.side == side
                    && al.faction == fac
                    && !al.non_combatant()
                    && al.morale != MORALE_FLEEING
                    && !al.is_stunned()
                    && !al.is_sleeping()
                    && al.tile >= 0
                    && b.map.tile_dist(a.tile, al.tile) <= 4
                {
                    b.actors[i].effects |= EFF_ONSLAUGHT;
                    b.actors[i].onslaught_rounds = b.actors[i].onslaught_rounds.max(2);
                    b.actors[i].perks2 |= PERK2_ONSLAUGHT_TEMP_LB;
                }
            }
            true
        }
        ORD_SUB_HUNTING_HOUR => {
            if (a.tac_abil_mask & TAC_BGP_HUNTING_HOUR) == 0 || a.is_live_slot_root_unusable(SSID_BGP_HUNTING_HOUR) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_BGP_HUNTING_HOUR, 4, 25);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_BGP_HUNTING_HOUR;
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            for i in 0..b.n_actors {
                if b.actors[i].alive() && b.actors[i].side == side && (i == uid || (b.actors[i].flags & FL_BEAST) != 0) {
                    b.actors[i].effects &= !(EFF_STUNNED | EFF_NET | EFF_WEB | EFF_DAZED | EFF_STAGGERED | EFF_DISTRACTED);
                    clear_angler_net_6ap(&mut b.actors[i]);
                    b.actors[i].stun_turns = 0;
                    b.actors[i].daze_turns = 0;
                    b.actors[i].stagger_turns = 0;
                    b.actors[i].distracted_turns = 0;
                    let rec = b.actors[i].fat_max / 2;
                    b.actors[i].fat = (b.actors[i].fat - rec).max(0);
                    b.actors[i].r1_init_base += 50;
                    if !b.actors[i].is_undead() && b.actors[i].morale != MORALE_IGNORE {
                        b.actors[i].morale = MORALE_CONFIDENT;
                    }
                }
            }
            true
        }
        ORD_SUB_VOICE_DAVKUL => {
            if (a.tac_abil_mask & TAC_VOICE_DAVKUL) == 0 || a.is_live_slot_root_unusable(SSID_VOICE_DAVKUL) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_VOICE_DAVKUL, 5, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            for i in 0..b.n_actors {
                if b.actors[i].alive() && b.actors[i].side == side && b.actors[i].uses_fatigue()
                    && b.actors[i].tile >= 0 && b.map.tile_dist(a.tile, b.actors[i].tile) <= 4
                {
                    b.actors[i].fat = (b.actors[i].fat - 20).max(0);
                }
            }
            true
        }
        ORD_SUB_SB_MIRACLE => {
            if (a.tac_abil_mask & TAC_SB_MIRACLE) == 0 || a.is_live_slot_root_unusable(SSID_SB_MIRACLE) {
                return false;
            }
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_SB_MIRACLE, 4, 15);
            if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
            }
            b.actors[uid].used_skill = 1;
            b.actors[uid].tac_abil_mask &= !TAC_SB_MIRACLE;
            crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
            for i in 0..b.n_actors {
                if b.actors[i].alive() && b.actors[i].side == side && b.actors[i].tile >= 0 && b.map.tile_dist(a.tile, b.actors[i].tile) <= 2 {
                    b.actors[i].hp = (b.actors[i].hp + 20).min(b.actors[i].hp_max);
                    if b.actors[i].uses_fatigue() {
                        b.actors[i].fat = (b.actors[i].fat - 20).max(0);
                    }
                }
            }
            true
        }
        _ => false,
    }
}

/// Self tactical buff / toggle / consumable (`1=between_eyes`, `2=cheap_trick`, `3=sprint`, `4=taunt`, `5=falcon`, `6=mushrooms`, `7=antidote`, `8=adjust_armor`, `9=rf_bearded_blade`, `10=rf_follow_up`, `11=rf_bestial_vigor`).
pub fn execute_tactical_buff_rs(b: &mut FlatBattleState, uid: usize, sub: i16) -> bool {
    execute_tactical_buff_targeted_rs(b, uid, sub, -1)
}

/// Targeted variant supporting `BUFF_SUB_TAUNT` (`target_uid >= 0`, A5) and `#65` `BUFF_SUB_BESTIAL_VIGOR`.
pub fn execute_tactical_buff_targeted_rs(b: &mut FlatBattleState, uid: usize, sub: i16, target_uid: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    let (req_bit, sub_ssid, def_ap, def_fat) = match sub {
        BUFF_SUB_BETWEEN_EYES => (TAC_BETWEEN_EYES, SSID_BETWEEN_EYES, 2i16, 10i16),
        BUFF_SUB_CHEAP_TRICK => (TAC_CHEAP_TRICK, SSID_CHEAP_TRICK, 0, 10),
        BUFF_SUB_SPRINT => (TAC_RF_SPRINT, SSID_RF_SPRINT, 0, 10),
        BUFF_SUB_TAUNT => (TAC_TAUNT, SSID_TAUNT, 4, 15),
        BUFF_SUB_FALCON => (TAC_FALCON, SSID_FALCON, 3, 15),
        BUFF_SUB_MUSHROOMS => (TAC_MUSHROOMS, SSID_MUSHROOMS, 3, 5),
        BUFF_SUB_ANTIDOTE => (TAC_ANTIDOTE, SSID_ANTIDOTE, 3, 5),
        BUFF_SUB_ADJUST_ARMOR => (TAC_ADJUST_ARMOR, SSID_ADJUST_ARMOR, 7, 30),
        BUFF_SUB_BEARDED_BLADE => (TAC_RF_BEARDED_BLADE, SSID_RF_BEARDED_BLADE, 3, 15),
        BUFF_SUB_FOLLOW_UP => (TAC_RF_FOLLOW_UP, SSID_RF_FOLLOW_UP, 4, 30),
        BUFF_SUB_BESTIAL_VIGOR => (TAC_RF_BESTIAL_VIGOR, SSID_RF_BESTIAL_VIGOR, 0, 0),
        BUFF_SUB_COAT_POISON => (0, SSID_COAT_POISON, 3, 5),
        BUFF_SUB_COAT_SPIDER_POISON => (0, SSID_COAT_SPIDER_POISON, 3, 5),
        _ => return false,
    };
    let has_cap = if req_bit != 0 {
        (a.tac_abil_mask & req_bit) != 0
    } else {
        a.find_skill_slot(sub_ssid).map_or(false, |sl| (sl.flags & SSLOT_FL_USABLE) != 0)
    };
    if !has_cap || a.is_live_slot_root_unusable(sub_ssid) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(sub_ssid, def_ap, def_fat);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    let mut taunt_ti: Option<(usize, i32)> = None;
    match sub {
        BUFF_SUB_BETWEEN_EYES if (a.effects & EFF_BETWEEN_THE_EYES) != 0 => return false,
        BUFF_SUB_CHEAP_TRICK if (a.effects & EFF_CHEAP_TRICK) != 0 || a.cheap_trick_spent != 0 => return false,
        BUFF_SUB_SPRINT if (a.effects & EFF_SPRINT) != 0 => return false,
        BUFF_SUB_TAUNT => {
            let (t_rmin, t_rmax) = a.slot_range(SSID_TAUNT, 1, 3);
            if target_uid >= 0 {
                let ti = target_uid as usize;
                if ti >= b.n_actors || !b.actors[ti].alive_on_map() || b.actors[ti].side == a.side || (b.actors[ti].effects2 & EFF2_TAUNTED) != 0 {
                    return false;
                }
                let d = b.map.tile_dist(a.tile, b.actors[ti].tile);
                if d < t_rmin || d > t_rmax || (b.map.levels[a.tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() > 4 {
                    return false;
                }
                taunt_ti = Some((ti, d));
            } else {
                // Legacy untargeted fallback: bind closest eligible enemy within range if present
                for j in 0..b.n_actors {
                    if b.actors[j].alive() && b.actors[j].side != a.side && (b.actors[j].effects2 & EFF2_TAUNTED) == 0 && b.actors[j].tile >= 0 {
                        let d = b.map.tile_dist(a.tile, b.actors[j].tile);
                        if d >= t_rmin && d <= t_rmax && (b.map.levels[a.tile as usize] - b.map.levels[b.actors[j].tile as usize]).abs() <= 4 {
                            if taunt_ti.map_or(true, |(_, bd)| d < bd) {
                                taunt_ti = Some((j, d));
                            }
                        }
                    }
                }
            }
        }
        BUFF_SUB_MUSHROOMS if (a.effects & EFF_MUSHROOMS) != 0 => return false,
        BUFF_SUB_ANTIDOTE
            if a.poison_turns == 0
                && (a.effects & EFF_POISONED) == 0
                && a.spider_poison_turns == 0
                && (a.effects2 & EFF2_SPIDER_POISON) == 0
                && a.undead_poison_turns == 0
                && a.corpse_poison_turns == 0 =>
        {
            return false;
        }
        BUFF_SUB_ADJUST_ARMOR if (a.effects & EFF_DENTED_ARMOR) == 0 || zoc_count_at(b, a.tile, a.side) > 0 => return false,
        BUFF_SUB_BEARDED_BLADE if (a.effects2 & EFF2_BEARDED_BLADE) != 0 || a.disarm_turns > 0 => return false,
        BUFF_SUB_FOLLOW_UP
            if (a.effects2 & EFF2_FOLLOW_UP) != 0
                || a.disarm_turns > 0
                || !a.is_2h()
                || a.is_ranged()
                || a.pri_is_wep == 0
                || zoc_count_at(b, a.tile, a.side) > 0 =>
        {
            return false;
        }
        BUFF_SUB_BESTIAL_VIGOR if a.bestial_vigor_spent != 0 => return false,
        BUFF_SUB_COAT_POISON | BUFF_SUB_COAT_SPIDER_POISON
            if a.disarm_turns > 0
                || a.pri_is_wep == 0
                || a.goblin_coat_attacks > 0
                || a.spider_coat_attacks > 0
                || (a.perks2 & PERK2_GOBLIN_POISONER) != 0 =>
        {
            return false;
        }
        _ => {}
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    match sub {
        BUFF_SUB_BETWEEN_EYES => b.actors[uid].effects |= EFF_BETWEEN_THE_EYES,
        BUFF_SUB_CHEAP_TRICK => {
            b.actors[uid].effects |= EFF_CHEAP_TRICK;
            b.actors[uid].cheap_trick_spent = 1;
        }
        BUFF_SUB_SPRINT => b.actors[uid].effects |= EFF_SPRINT,
        BUFF_SUB_TAUNT => {
            b.actors[uid].tgt_attr = b.actors[uid].tgt_attr.max(3.0);
            if let Some((ti, d)) = taunt_ti {
                let def_pen = if d <= 1 {
                    (0.20 * b.actor_effective_bravery(uid)).floor().max(0.0) as i16
                } else {
                    0
                };
                b.actors[ti].effects2 |= EFF2_TAUNTED;
                b.actors[ti].taunted_by_uid = uid as i16;
                b.actors[ti].taunt_def_pen = def_pen;
            }
        }
        BUFF_SUB_FALCON => {
            b.actors[uid].tac_abil_mask &= !TAC_FALCON;
            b.actors[uid].r1_init_base += 20;
        }
        BUFF_SUB_MUSHROOMS => {
            b.actors[uid].tac_abil_mask &= !TAC_MUSHROOMS;
            b.actors[uid].effects |= EFF_MUSHROOMS;
        }
        BUFF_SUB_ANTIDOTE => {
            b.actors[uid].tac_abil_mask &= !TAC_ANTIDOTE;
            b.actors[uid].poison_turns = 0;
            b.actors[uid].spider_poison_turns = 0;
            b.actors[uid].spider_poison_stacks = 0;
            b.actors[uid].spider_poison_unticked = 0;
            b.actors[uid].undead_poison_turns = 0;
            b.actors[uid].corpse_poison_turns = 0;
            b.actors[uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
            b.actors[uid].effects2 &= !(EFF2_SPIDER_POISON | EFF2_PALE_CORPSE_POISON);
        }
        BUFF_SUB_ADJUST_ARMOR => {
            // Exact `rf_adjust_dented_armor_skill.nut`: ONLY removes `effects.rf_dented_armor` (-10% skill / -20% dmg); NEVER adds armor durability!
            b.actors[uid].effects &= !EFF_DENTED_ARMOR;
            b.actors[uid].tac_abil_mask &= !TAC_ADJUST_ARMOR;
        }
        BUFF_SUB_BEARDED_BLADE => {
            b.actors[uid].effects2 |= EFF2_BEARDED_BLADE;
        }
        BUFF_SUB_FOLLOW_UP => {
            b.actors[uid].effects2 |= EFF2_FOLLOW_UP;
            b.actors[uid].follow_up_procs = 0;
        }
        BUFF_SUB_BESTIAL_VIGOR => {
            // Gen 88 (#65): `actives.rf_bestial_vigor` (0 AP / 0 Fat, 1/battle): halves fatigue, +3 AP & +3 max AP for this turn!
            b.actors[uid].bestial_vigor_spent = 1;
            b.actors[uid].effects2 |= EFF2_BESTIAL_VIGOR;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = ((b.actors[uid].fat as f32) * 0.5).floor().max(0.0) as i16;
            }
            b.actors[uid].ap += 3;
        }
        BUFF_SUB_COAT_POISON => {
            b.actors[uid].goblin_coat_attacks = 4;
            if let Some(si) = b.actors[uid].find_skill_slot_idx(SSID_COAT_POISON) {
                b.actors[uid].skill_slots[si].flags &= !SSLOT_FL_USABLE;
            }
        }
        BUFF_SUB_COAT_SPIDER_POISON => {
            b.actors[uid].spider_coat_attacks = 4;
            if let Some(si) = b.actors[uid].find_skill_slot_idx(SSID_COAT_SPIDER_POISON) {
                b.actors[uid].skill_slots[si].flags &= !SSLOT_FL_USABLE;
            }
        }
        _ => {}
    }
    true
}
