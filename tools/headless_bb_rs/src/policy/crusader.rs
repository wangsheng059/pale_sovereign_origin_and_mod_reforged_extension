//! Crusader skills and their target and resource rules.

use super::actions::*;
use super::control::clear_angler_net_6ap;
use crate::combat::{
    AttackProfile, apply_direct_hp_damage, calc_hit_damage_received, check_morale_dir,
    execute_attack_report_hit,
};
use crate::state::*;

/// Encode a pure corpse-tile target for `CRUS_SUB_SANCTIFY` inside `CandidateAction::target_uid`.
/// Valid actor UIDs are `>= 0`; `-1` means untargeted; `<= -2` decodes to `tile = (-target_uid - 2)`.
#[inline]
pub fn encode_sanctify_corpse_target(tile: i16) -> i16 {
    -tile - 2
}

/// Decode a pure corpse-tile target encoded with `encode_sanctify_corpse_target`.
#[inline]
pub fn decode_sanctify_corpse_target(target_uid: i16) -> Option<usize> {
    if target_uid <= -2 {
        Some((-target_uid - 2) as usize)
    } else {
        None
    }
}

/// True iff actor has any debuff cleansed by `pale_crusader_mercy` (ally branch).
#[inline]
pub fn has_crusader_mercy_debuff(a: &FlatActor) -> bool {
    a.bleed_stacks > 0
        || a.bleed_turns > 0
        || (a.mp_dot_mask & MP_DOT_BLEED) != 0
        || a.spider_poison_turns > 0
        || a.spider_poison_stacks > 0
        || (a.effects2 & EFF2_SPIDER_POISON) != 0
        || a.poison_turns > 0
        || (a.effects & EFF_POISONED) != 0
        || (a.effects2 & EFF2_HAS_GEN_POISON) != 0
        || (a.effects & EFF_SLEEPING) != 0
        || a.daze_turns > 0
        || (a.effects & EFF_DAZED) != 0
        || a.rf_dazed_turns > 0
}

/// True iff actor has any debuff cleansed by `pale_crusader_blessing`.
/// Excludes `effects.bgp_fly_swarm`, `curse_of_ages`, `stunned`, and `charmed`.
#[inline]
pub fn has_crusader_blessing_debuff(a: &FlatActor) -> bool {
    has_crusader_mercy_debuff(a) || (a.effects & (EFF_ROOTED | EFF_NET | EFF_WEB)) != 0
}

/// True iff actor has any debuff cleansed by `pale_crusader_cleanse_ally`.
/// Includes `effects.bgp_fly_swarm` and fear debuffs (`rf_grieving_malaise`, `pale_wail_shaken`, `pale_daunted`);
/// excludes `sleeping`, `curse_of_ages`, `stunned`, and `charmed`.
#[inline]
pub fn has_crusader_cleanse_ally_debuff(a: &FlatActor) -> bool {
    a.bleed_stacks > 0
        || a.bleed_turns > 0
        || (a.mp_dot_mask & MP_DOT_BLEED) != 0
        || a.spider_poison_turns > 0
        || a.spider_poison_stacks > 0
        || (a.effects2 & EFF2_SPIDER_POISON) != 0
        || a.poison_turns > 0
        || (a.effects & EFF_POISONED) != 0
        || (a.effects2 & EFF2_HAS_GEN_POISON) != 0
        || (a.effects2 & EFF2_HAS_FLY_SWARM) != 0
        || a.daze_turns > 0
        || (a.effects & EFF_DAZED) != 0
        || a.rf_dazed_turns > 0
        || (a.effects & (EFF_ROOTED | EFF_NET | EFF_WEB)) != 0
        || a.pale.malaise
        || a.pale.shaken_stacks > 0
        || a.talents.daunted > 0
}

/// Execute `actives.pale_crusader_sanctify` centered on a pure purifiable corpse tile (`#153`).
pub fn execute_crusader_sanctify_tile_rs(b: &mut FlatBattleState, uid: usize, tile: i16) -> bool {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return false;
    }
    execute_sanctify_on_tile(b, uid, tile, false)
}

fn execute_sanctify_on_tile(
    b: &mut FlatBattleState,
    uid: usize,
    ct: i16,
    require_enemy_on_tile: bool,
) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || b.actors[uid].is_stunned() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) == 0
        || a.is_live_slot_root_unusable(SSID_CRUS_SANCTIFY)
        || a.crus_sanctify_cd > 0
    {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_SANCTIFY, 5, 22);
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    let (rmin, rmax) = a.slot_range(SSID_CRUS_SANCTIFY, 2, 6);
    if ct < 0 || (ct as usize) >= b.map.n_tiles {
        return false;
    }
    let d = b.map.tile_dist(a.tile, ct);
    if !(rmin..=rmax).contains(&d)
        || (b.map.levels[a.tile as usize] - b.map.levels[ct as usize]).abs() > 4
    {
        return false;
    }
    let occ = b.occ_actor[ct as usize];
    let enemy_tu = if occ >= 0 && (occ as usize) < b.n_actors {
        let ou = occ as usize;
        if b.actors[ou].alive_on_map() && b.actors[ou].side != a.side {
            Some(ou)
        } else {
            return false;
        }
    } else if require_enemy_on_tile {
        return false;
    } else {
        if !b.can_sanctify_corpse_tile(ct as usize) {
            return false;
        }
        None
    };

    let is_hp = a.is_crusader_high_priest();
    b.actors[uid].ap -= ap_c;
    b.actors[uid].pay_action_fatigue(fat_c);
    b.actors[uid].used_skill = 1;
    b.actors[uid].crus_sanctify_cd = 2;

    // Purify center tile first, then adjacent directions 0..6 (High Priest max 2, normal max 1).
    b.purify_corpses_for_sanctify(ct as usize, is_hp);

    // Center-only torso damage (0.70 direct, zero splash to neighbors).
    if let Some(tu) = enemy_tu {
        let lo = if is_hp { 27 } else { 23 };
        let hi = if is_hp { 38 } else { 34 };
        let mut mult = b.actors[uid].dmg_tot_mult;
        if b.actors[uid].crus_fervor_turns > 0 {
            mult *= 1.13;
        }
        if b.actors[tu].is_crusader_undead_target()
            && (b.actors[uid].effects2 & EFF2_CRUS_BANE_UNDEAD) != 0
        {
            mult *= 1.25;
        }
        let raw = ((b.rng.randint(lo, hi) as f32) * mult).round().max(1.0);
        if a.elem.enabled() || b.actors[tu].elem.enabled() {
            let seq=crate::combat::elements::begin_action(b);
            crate::combat::elements::direct(b,uid,tu,HOLY,raw,seq);
            if b.actors[tu].alive(){b.actors[tu].crus_sanctified_turns=2;}
            return true;
        }
        let mut prof = AttackProfile::primary_of(&b.actors[uid]);
        prof.is_ranged = false;
        prof.no_hitchance = true;
        prof.arm_mult = 1.0;
        prof.dir_mult = 0.70;
        let (hp_d, arm_d) = calc_hit_damage_received(
            &b.actors[tu],
            &b.actors[uid],
            &prof,
            false,
            raw,
            raw,
            0.70,
        );
        if arm_d > 0 {
            if b.actors[tu].is_uc_mummy_part_covered(false) {
                b.actors[tu].uc_mummy_shell[0] =
                    (b.actors[tu].uc_mummy_shell[0] - arm_d as i16).max(0);
            } else {
                b.actors[tu].body_arm = (b.actors[tu].body_arm - arm_d as i16).max(0);
            }
        }
        if hp_d > 0 {
            apply_direct_hp_damage(b, uid, tu, hp_d as i16);
        }
        if b.actors[tu].alive() {
            b.actors[tu].crus_sanctified_turns = 2;
        }
    }
    true
}

/// Pale Crusader 9 actives + `actives.rf_ancestral_summons` / `actives.sb_puri_skill` executor.
pub fn execute_crusader_skill_rs(b: &mut FlatBattleState, uid: usize, target_uid: i16, sub: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || b.actors[uid].is_stunned() {
        return false;
    }
    let a = b.actors[uid];
    if sub == CRUS_SUB_SANCTIFY {
        if let Some(tile) = decode_sanctify_corpse_target(target_uid) {
            return execute_sanctify_on_tile(b, uid, tile as i16, false);
        }
        if target_uid < 0 || (target_uid as usize) >= b.n_actors {
            return false;
        }
        let tu = target_uid as usize;
        if !b.actors[tu].alive_on_map() || b.actors[tu].side == a.side {
            return false;
        }
        return execute_sanctify_on_tile(b, uid, b.actors[tu].tile, true);
    }

    let is_indict_xbow = a.is_crusader_indict_xbow();
    let (req_bit, sub_ssid, def_ap, def_fat, def_rmin, def_rmax) = match sub {
        CRUS_SUB_HOLY_SMITE => (TAC_CRUS_HOLY_SMITE, SSID_CRUS_HOLY_SMITE, 4i16, 18i16, 1i32, 1i32),
        CRUS_SUB_INDICTMENT => (
            TAC_CRUS_INDICTMENT,
            SSID_CRUS_INDICTMENT,
            0,
            if is_indict_xbow { 20 } else { 8 },
            1,
            8,
        ),
        CRUS_SUB_REDEMPTION => (TAC_CRUS_REDEMPTION, SSID_CRUS_REDEMPTION, 5, 25, 1, 5),
        CRUS_SUB_BLESSING => (TAC_CRUS_BLESSING, SSID_CRUS_BLESSING, 4, 18, 1, 5),
        CRUS_SUB_INSPIRATION => (TAC_CRUS_INSPIRATION, SSID_CRUS_INSPIRATION, 4, 20, 1, 2),
        CRUS_SUB_MERCY => (TAC_CRUS_MERCY, SSID_CRUS_MERCY, 4, 18, 1, 2),
        CRUS_SUB_CLEANSE => (TAC_CRUS_CLEANSE, SSID_CRUS_CLEANSE, 4, 14, 1, 1),
        CRUS_SUB_FLAGELLATE => (TAC_CRUS_FLAGELLATE, SSID_CRUS_FLAGELLATE, 2, 0, 0, 0),
        CRUS_SUB_ANCESTRAL_SUMMONS => (TAC_ANCESTRAL_SUMMONS, SSID_ANCESTRAL_SUMMONS, 5, 10, 0, 3),
        _ => return false,
    };
    if (a.tac_abil_mask & req_bit) == 0 {
        return false;
    }
    // Do not permanently lock holy_smite or next-round indictment behind stale root slot flags.
    let skip_root_unusable = (sub == CRUS_SUB_HOLY_SMITE && a.holy_wrath_known)
        || (sub == CRUS_SUB_INDICTMENT
            && a.crus_indict_last_round >= 0
            && a.crus_indict_last_round != b.round as i16);
    if !skip_root_unusable && a.is_live_slot_root_unusable(sub_ssid) {
        return false;
    }
    if sub == CRUS_SUB_ANCESTRAL_SUMMONS && b.graves.barrows.is_some() {
        return super::open_barrow(b, uid);
    }
    let (ap_c, fat_c) = a.slot_ap_fat(sub_ssid, def_ap, def_fat);
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    let (rmin, rmax) = a.slot_range(sub_ssid, def_rmin, def_rmax);
    let side = a.side;
    match sub {
        CRUS_SUB_FLAGELLATE => {
            if a.crus_flagellate_cd > 0 || a.hp <= 15 {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            b.actors[uid].pay_action_fatigue(fat_c);
            b.actors[uid].used_skill = 1;
            b.actors[uid].crus_flagellate_cd = 3;
            b.actors[uid].apply_hp_damage_uc_aware(6);
            b.actors[uid].shed_fatigue(20);
            b.actors[uid].cleanse_flagellate();
            b.actors[uid].crus_fervor_turns = 2;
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
            b.actors[uid].pay_action_fatigue(fat_c);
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
                sp.set_init_base(85.0);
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
                b.refresh_dynamic_auras();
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
        CRUS_SUB_HOLY_SMITE => {
            if a.disarm_turns > 0 || !a.can_use_holy_smite_wrath() {
                return false;
            }
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if !b.actors[tu].alive_on_map() || b.actors[tu].side == side {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[tu].tile);
            if !(rmin..=rmax).contains(&d)
                || (b.map.levels[a.tile as usize] - b.map.levels[b.actors[tu].tile as usize]).abs() > 1
            {
                return false;
            }
            // Spend 2 Holy Wrath stacks BEFORE the weapon attack (even on miss).
            b.actors[uid].holy_wrath = b.actors[uid].holy_wrath.saturating_sub(2);
            let mut p = AttackProfile::primary_of(&a);
            p.ap_cost = ap_c;
            p.fat_cost = fat_c;
            p.fat_is_final = true;
            p.min_r = rmin;
            p.max_r = rmax.max(1);
            p.dmg_mult = 1.0;
            p.bypasses_ghost_ward = true;
            p.channel=ChannelRule::HolySmite;
            let (executed, landed_hit) = execute_attack_report_hit(b, uid, tu, &p);
            if !executed {
                return false;
            }
            if landed_hit && b.actors[tu].alive() {
                let holy_dmg = if b.actors[tu].is_crusader_undead_target() { 35 } else { 28 };
                if !a.elem.enabled() && !b.actors[tu].elem.enabled(){apply_direct_hp_damage(b, uid, tu, holy_dmg);}
                if b.actors[tu].alive() {
                    if b.actors[tu].crus_baptism_burn_turns <= 0 {
                        b.actors[tu].crus_baptism_burn_turns = 2;
                    }
                    if b.actors[tu].stagger_turns <= 0 && (b.actors[tu].effects & EFF_STAGGERED) == 0 {
                        b.stagger(tu);
                    }
                }
            }
            true
        }
        CRUS_SUB_MERCY => {
            if a.crus_mercy_cd > 0 || target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if tu == uid || !b.actors[tu].alive_on_map() {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[tu].tile);
            if !(rmin.max(1)..=rmax).contains(&d)
                || (b.map.levels[a.tile as usize] - b.map.levels[b.actors[tu].tile as usize]).abs() > 4
            {
                return false;
            }
            if b.actors[tu].side == side {
                b.actors[uid].ap -= ap_c;
                b.actors[uid].pay_action_fatigue(fat_c);
                b.actors[uid].used_skill = 1;
                b.actors[uid].crus_mercy_cd = 3;
                b.actors[tu].cleanse_mercy();
                b.actors[tu].crus_light_shield_turns = 1;
                true
            } else {
                if !b.actors[tu].is_crusader_undead_target() {
                    return false;
                }
                b.actors[uid].ap -= ap_c;
                b.actors[uid].pay_action_fatigue(fat_c);
                b.actors[uid].used_skill = 1;
                b.actors[uid].crus_mercy_cd = 3;
                if a.elem.enabled() || b.actors[tu].elem.enabled() {
                    let seq=crate::combat::elements::begin_action(b);
                    crate::combat::elements::deal(b,Some(uid),tu,HOLY,13.0,0,crate::combat::elements::Mode::Direct,true,false,false,seq);
                } else {apply_direct_hp_damage(b, uid, tu, 13);}
                if b.actors[tu].alive() {
                    b.actors[tu].crus_baptism_burn_turns = 2;
                }
                true
            }
        }
        CRUS_SUB_INDICTMENT => {
            if a.crus_indict_uses == 0
                || a.crus_indict_last_round == b.round as i16
                || (is_indict_xbow && a.hp <= 4)
            {
                return false;
            }
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let tu = target_uid as usize;
            if !b.actors[tu].alive_on_map() || b.actors[tu].side == side {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[tu].tile);
            if !(rmin..=rmax).contains(&d)
                || (b.map.levels[a.tile as usize] - b.map.levels[b.actors[tu].tile as usize]).abs() > 4
            {
                return false;
            }
            b.actors[uid].ap -= ap_c;
            b.actors[uid].pay_action_fatigue(fat_c);
            b.actors[uid].used_skill = 1;
            b.actors[uid].crus_indict_uses = b.actors[uid].crus_indict_uses.saturating_sub(1);
            b.actors[uid].crus_indict_last_round = b.round as i16;
            b.actors[tu].effects |= EFF_CRUS_INDICTED;
            b.actors[tu].crus_indicted_turns = b.actors[tu].crus_indicted_turns.max(2);
            if is_indict_xbow && b.actors[uid].hp > 4 {
                b.actors[uid].apply_hp_damage_uc_aware(4);
            }
            true
        }
        CRUS_SUB_REDEMPTION | CRUS_SUB_BLESSING | CRUS_SUB_INSPIRATION | CRUS_SUB_CLEANSE => {
            if target_uid < 0 || (target_uid as usize) >= b.n_actors {
                return false;
            }
            let au = target_uid as usize;
            if au == uid || !b.actors[au].alive_on_map() || b.actors[au].side != side {
                return false;
            }
            let d = b.map.tile_dist(a.tile, b.actors[au].tile);
            if !(rmin.max(1)..=rmax).contains(&d)
                || (b.map.levels[a.tile as usize] - b.map.levels[b.actors[au].tile as usize]).abs() > 4
            {
                return false;
            }
            match sub {
                CRUS_SUB_REDEMPTION => {
                    if a.crus_redemption_cd > 0
                        || a.crus_redemption_uses == 0
                        || b.actors[au].hp_max <= 0
                        || (b.actors[au].hp as i32) * 100 >= (b.actors[au].hp_max as i32) * 65
                    {
                        return false;
                    }
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].pay_action_fatigue(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].crus_redemption_uses =
                        b.actors[uid].crus_redemption_uses.saturating_sub(1);
                    b.actors[uid].crus_redemption_cd = 3;
                    let raw_heal = b.rng.randint(55, 72) as i16;
                    let miss = (b.actors[au].hp_max - b.actors[au].hp).max(0);
                    let heal = raw_heal.min(miss);
                    if heal > 0 {
                        b.actors[au].heal_hp_uc_aware(heal);
                    }
                    b.actors[au].shed_fatigue(20);
                    b.actors[au].cleanse_redemption();
                }
                CRUS_SUB_BLESSING => {
                    if a.crus_blessing_cd > 0 {
                        return false;
                    }
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].pay_action_fatigue(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].crus_blessing_cd = 2;
                    let had_net = (b.actors[au].effects & EFF_NET) != 0;
                    b.actors[au].cleanse_blessing();
                    if had_net {
                        clear_angler_net_6ap(&mut b.actors[au]);
                    }
                    let msk_b = if a.is_crusader_high_priest() { 20u8 } else { 15u8 };
                    if b.actors[au].crus_blessed_turns > 0 {
                        b.actors[au].crus_blessed_msk_bonus =
                            b.actors[au].crus_blessed_msk_bonus.max(msk_b);
                    } else {
                        b.actors[au].crus_blessed_msk_bonus = msk_b;
                    }
                    b.actors[au].crus_blessed_turns = 2;
                }
                CRUS_SUB_INSPIRATION => {
                    if a.crus_inspiration_uses == 0 {
                        return false;
                    }
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].pay_action_fatigue(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].crus_inspiration_uses =
                        b.actors[uid].crus_inspiration_uses.saturating_sub(1);
                    b.actors[au].shed_fatigue(22);
                    if !b.actors[au].is_undead() && b.actors[au].morale != MORALE_IGNORE {
                        check_morale_dir(b, au, 1, 17);
                    }
                    let had_prayer = b.actors[au].crus_prayer_turns > 0;
                    b.actors[au].crus_prayer_turns = 2;
                    if !had_prayer && b.actors[au].is_turn_done == 0 {
                        let ap_cap = b.actors[au].dynamic_ap_max();
                        b.actors[au].ap = (b.actors[au].ap + 3).min(ap_cap);
                    }
                }
                _ => {
                    if a.crus_cleanse_cd > 0 {
                        return false;
                    }
                    b.actors[uid].ap -= ap_c;
                    b.actors[uid].pay_action_fatigue(fat_c);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].crus_cleanse_cd = 3;
                    for &one in &[uid, au] {
                        let had_net = (b.actors[one].effects & EFF_NET) != 0;
                        b.actors[one].cleanse_cleanse_ally();
                        if had_net {
                            clear_angler_net_6ap(&mut b.actors[one]);
                        }
                        b.actors[one].crus_zeal_turns = 2;
                    }
                }
            }
            true
        }
        _ => false,
    }
}
