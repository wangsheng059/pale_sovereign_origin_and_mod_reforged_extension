//! Tactical utility, ally support and consumables.

use super::*;
use crate::policy::support::BombAction;

pub(super) fn add_support_and_items(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
) {
    let CandidateContext {
        b,
        uid,
        a,
        side,
        my_zoc,
        foes,
        min_foe_d_pre,
        engaged_allies_pre,
        is_wide_enum,
        ..
    } = *ctx;
    let tgt_cap = if is_wide_enum { usize::MAX } else { 2 };

    // 8c. Category 2 & 3 Tactical Actives, Ally Rescue, Alchemy Bombs & Unleash Pets (`62..=71`)
    // (62) `rf_hook_shield`: Gen 88 (#40) r=1..2, reject hooked & linked shieldwall (per-slot concrete binding!)
    let (hks_slots, n_hks_slots) = a.matching_skill_slot_indices(&[SSID_HOOK_SHIELD]);
    if a.disarm_turns == 0 && (n_hks_slots > 0 || ((a.tac_abil_mask & TAC_HOOK_SHIELD) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
        let iter_n = if n_hks_slots > 0 { n_hks_slots } else { 1 };
        for k in 0..iter_n {
            let slot_opt = if n_hks_slots > 0 { Some(hks_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (hs_ap, hs_fat) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_HOOK_SHIELD, 3, 25),
            };
            let (hs_rmin, hs_rmax) = match slot_opt {
                Some(si) => a.slot_range_by_idx(si, 1, (a.pri_max_r as i32).clamp(1, 2)),
                None => a.slot_range(SSID_HOOK_SHIELD, 1, (a.pri_max_r as i32).clamp(1, 2)),
            };
            if a.ap >= hs_ap && a.can_afford_skill_fat(hs_fat) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_HOOK_SHIELD, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !a.same_layer(e) {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if e.has_shield()
                        && (e.effects & EFF_HOOKED_SHIELD) == 0
                        && !has_linked_shieldwall(b, fi)
                        && d >= hs_rmin
                        && d <= hs_rmax
                        && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                    {
                        let s = (e.sh_mdef as f32) * 2.5 + if (e.effects & EFF_SHIELDWALL) != 0 { 45.0 } else { 15.0 } + enemy_threat_score(e) * 0.35;
                        items.push((s, fi as i16));
                    }
                }
                push_top_targets_slot(alts, &mut items, tgt_cap, HOOK_SHIELD_KIND, slot_opt.map_or(-1, |i| i as i8), a.tile, 89, 8);
            }
        }
    }
    // (63) Player `line_breaker` / `rf_line_breaker` / `rf_line_breaker_onslaught` (per-slot concrete binding!)
    let (lb_slots, n_lb_slots) = a.matching_skill_slot_indices(&[SSID_LINE_BREAKER]);
    if !a.is_airborne() && !a.is_rooted() && (n_lb_slots > 0 || (((a.flags2 & FL2_HAS_LINE_BREAKER) != 0 || (a.perks2 & PERK2_ONSLAUGHT_TEMP_LB) != 0) && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
        let iter_n = if n_lb_slots > 0 { n_lb_slots } else { 1 };
        for k in 0..iter_n {
            let slot_opt = if n_lb_slots > 0 { Some(lb_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (lb_ap, lb_fat) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30),
            };
            if a.ap >= lb_ap && a.can_afford_skill_fat(lb_fat) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                let mut wide_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_LINE_BREAKER, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !e.is_airborne()
                        && b.map.tile_dist(a.tile, e.tile) == 1
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                        && (e.flags & FL_IMM_KB) == 0 && !e.is_rooted()
                        && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                        && has_valid_knockback_dest(b, a.tile, e.tile)
                    {
                        let breaks = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
                        let s = enemy_threat_score(e) + if breaks { 45.0 } else { 15.0 };
                        if breaks || b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize] || e.has_shield() {
                            items.push((s, fi as i16));
                        } else if is_wide_enum {
                            wide_items.push((s, fi as i16));
                        }
                    }
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                push_top_targets_slot(alts, &mut items, tgt_cap, LINE_BREAKER_KIND, s_idx, a.tile, 88, 8);
                if is_wide_enum && !wide_items.is_empty() {
                    push_top_targets_slot(alts, &mut wide_items, usize::MAX, LINE_BREAKER_KIND, s_idx, a.tile, 38, 2);
                }
            }
        }
    }
    // (64) `rf_swordmaster_tackle`
    if !a.is_airborne() && (a.tac_abil_mask & TAC_SM_TACKLE) != 0 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_SM_TACKLE) {
        let tc_slot_opt = a.find_skill_slot_idx(SSID_SM_TACKLE);
        let (tc_ap, tc_fat) = a.slot_ap_fat(SSID_SM_TACKLE, 6, 15);
        if a.ap >= tc_ap && a.can_afford_skill_fat(tc_fat) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, tc_slot_opt, SSID_SM_TACKLE, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    && !e.is_rooted()
                {
                    let s = enemy_threat_score(e)
                        + if !e.is_stunned() && (e.flags & FL_IMM_STUN) == 0 { 35.0 } else { 0.0 };
                    items.push((s, fi as i16));
                }
            }
            push_top_targets_slot(alts, &mut items, tgt_cap, SM_TACKLE_KIND, tc_slot_opt.map_or(-1, |i| i as i8), a.tile, 91, 8);
        }
    }
    // (65) Swordmaster Stances (`half_swording`, `reverse_grip`, `meisterhau`)
    if (a.tac_abil_mask & (TAC_SM_STANCE_HS | TAC_SM_STANCE_RG | TAC_SM_STANCE_MH)) != 0 {
        if (a.tac_abil_mask & TAC_SM_STANCE_HS) != 0
            && a.sm_stance != SM_STANCE_HALF_SWORD as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_HS)
        {
            let st_slot = a.find_skill_slot_idx(SSID_SM_STANCE_HS).map_or(-1, |i| i as i8);
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_HS, 3, 1);
            if a.ap >= st_ap && a.can_afford_skill_fat(st_fat) {
                let has_heavy = a.ap >= st_ap + 4 && foes.iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) <= 2 && b.actors[fi].body_arm >= 160);
                if has_heavy {
                    push_cand_dedup(alts, CandidateAction::with_slot(SM_STANCE_KIND, st_slot, SM_STANCE_HALF_SWORD, -1, 84));
                } else if is_wide_enum {
                    push_cand_dedup(alts, CandidateAction::with_slot(SM_STANCE_KIND, st_slot, SM_STANCE_HALF_SWORD, -1, 34));
                }
            }
        }
        if (a.tac_abil_mask & TAC_SM_STANCE_RG) != 0
            && a.sm_stance != SM_STANCE_REVERSE_GRIP as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_RG)
        {
            let st_slot = a.find_skill_slot_idx(SSID_SM_STANCE_RG).map_or(-1, |i| i as i8);
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_RG, 3, 1);
            if a.ap >= st_ap && a.can_afford_skill_fat(st_fat) {
                let has_stun_t = a.ap >= st_ap + 4 && foes.iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) <= 2 && (b.actors[fi].flags & FL_IMM_STUN) == 0 && (b.actors[fi].flags & FL_HVT_ELITE) != 0);
                if has_stun_t {
                    push_cand_dedup(alts, CandidateAction::with_slot(SM_STANCE_KIND, st_slot, SM_STANCE_REVERSE_GRIP, -1, 83));
                } else if is_wide_enum {
                    push_cand_dedup(alts, CandidateAction::with_slot(SM_STANCE_KIND, st_slot, SM_STANCE_REVERSE_GRIP, -1, 34));
                }
            }
        }
        if (a.tac_abil_mask & TAC_SM_STANCE_MH) != 0
            && a.sm_stance != SM_STANCE_MEISTERHAU as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_MH)
        {
            let st_slot = a.find_skill_slot_idx(SSID_SM_STANCE_MH).map_or(-1, |i| i as i8);
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_MH, 3, 1);
            if a.ap >= st_ap && a.can_afford_skill_fat(st_fat) {
                if min_foe_d_pre <= 3 {
                    push_cand_dedup(alts, CandidateAction::with_slot(SM_STANCE_KIND, st_slot, SM_STANCE_MEISTERHAU, -1, 83));
                } else if is_wide_enum {
                    push_cand_dedup(alts, CandidateAction::with_slot(SM_STANCE_KIND, st_slot, SM_STANCE_MEISTERHAU, -1, 34));
                }
            }
        }
    }
    // (66) Officer & BGP Targeted Ally Commands (`rf_command`, `rf_encourage`, `bgp_discerning`, 3 independent `bgp_seal_*`)
    if (a.tac_abil_mask & (TAC_RF_COMMAND | TAC_RF_ENCOURAGE | TAC_BGP_DISCERNING | TAC_BGP_SEAL_ANY)) != 0 {
        if b.round <= 1 && (a.tac_abil_mask & TAC_BGP_SEAL_ANY) != 0 {
            for (sub_s, tac_b, seal_ssid) in [
                (OFF_SUB_BGP_SEAL_VANGUARD, TAC_BGP_SEAL_VANGUARD, SSID_BGP_SEAL_VANGUARD),
                (OFF_SUB_BGP_SEAL_CENTER, TAC_BGP_SEAL_CENTER, SSID_BGP_SEAL_CENTER),
                (OFF_SUB_BGP_SEAL_SHADOW, TAC_BGP_SEAL_SHADOW, SSID_BGP_SEAL_SHADOW),
            ] {
                if (a.tac_abil_mask & tac_b) == 0 || a.is_live_slot_root_unusable(seal_ssid) {
                    continue;
                }
                let s_slot_opt = a.find_skill_slot_idx(seal_ssid);
                let (s_ap, s_fat) = a.slot_ap_fat(seal_ssid, 0, 0);
                let (s_rmin, s_rmax) = a.slot_range(seal_ssid, 1, 8);
                if a.ap < s_ap || !a.can_afford_skill_fat(s_fat) {
                    continue;
                }
                let mut best_seal: Option<(f32, i16)> = None;
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, s_slot_opt, seal_ssid, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_summon() && (al.flags & FL_BEAST) == 0
                        && (al.effects & EFF_BGP_SEAL_ANY) == 0 && al.tile >= 0
                        && (s_rmin..=s_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        let sc = match sub_s {
                            OFF_SUB_BGP_SEAL_VANGUARD => (al.dmg_max as f32) + if !al.has_shield() && !al.is_ranged() { 45.0 } else { 0.0 } + if al.is_2h() { 25.0 } else { 0.0 },
                            OFF_SUB_BGP_SEAL_CENTER => (al.mdef as f32) * 2.0 + if al.has_shield() { 45.0 } else { 0.0 } + (al.body_arm as f32) * 0.1,
                            _ => (al.init as f32) * 0.5 + (al.msk.max(al.rsk) as f32) + if (al.perks & PERK_DUELIST) != 0 || al.is_ranged() { 25.0 } else { 0.0 },
                        };
                        if best_seal.map_or(true, |(bs, _)| sc > bs) { best_seal = Some((sc, au as i16)); }
                    }
                }
                if let Some((_, au)) = best_seal {
                    push_cand_dedup(alts, CandidateAction::with_slot(OFFICER_CMD_KIND, s_slot_opt.map_or(-1, |i| i as i8), sub_s, au, 97));
                }
            }
        }
        if (a.tac_abil_mask & TAC_RF_COMMAND) != 0 && !a.is_live_slot_root_unusable(SSID_RF_COMMAND) {
            let c_slot_opt = a.find_skill_slot_idx(SSID_RF_COMMAND);
            let (c_ap, c_fat) = a.slot_ap_fat(SSID_RF_COMMAND, 5, 20);
            let (c_rmin, c_rmax) = a.slot_range(SSID_RF_COMMAND, 1, 3);
            if a.ap >= c_ap && a.can_afford_skill_fat(c_fat) {
                let mut cmd_items: Vec<(f32, i16)> = Vec::new();
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, c_slot_opt, SSID_RF_COMMAND, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_summon() && al.is_turn_done == 0
                        && !al.is_stunned() && al.morale != MORALE_FLEEING && (al.effects & EFF_RF_COMMANDED) == 0
                        && al.tile >= 0 && (c_rmin..=c_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        let sc = (al.dmg_max as f32) + if zoc_count_at(b, al.tile, side) >= 1 { 35.0 } else { 0.0 } + if al.is_2h() { 25.0 } else { 0.0 };
                        cmd_items.push((sc, au as i16));
                    }
                }
                push_top_targets_slot(alts, &mut cmd_items, if is_wide_enum { usize::MAX } else { 1 }, OFFICER_CMD_KIND, c_slot_opt.map_or(-1, |i| i as i8), OFF_SUB_COMMAND, 89, 8);
            }
        }
        if (a.tac_abil_mask & TAC_RF_ENCOURAGE) != 0
            && (a.effects & EFF_ENCOURAGE_SPENT) == 0
            && !a.is_live_slot_root_unusable(SSID_RF_ENCOURAGE)
        {
            let e_slot_opt = a.find_skill_slot_idx(SSID_RF_ENCOURAGE);
            let (e_ap, e_fat) = a.slot_ap_fat(SSID_RF_ENCOURAGE, 4, 15);
            let (e_rmin, e_rmax) = a.slot_range(SSID_RF_ENCOURAGE, 1, 2);
            if a.ap >= e_ap && a.can_afford_skill_fat(e_fat) {
                let mut enc_items: Vec<(f32, i16)> = Vec::new();
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, e_slot_opt, SSID_RF_ENCOURAGE, au) { continue; }
                    let al = &b.actors[au];
                    let dist_e = if al.tile >= 0 { b.map.tile_dist(a.tile, al.tile) } else { 99 };
                    if al.alive() && al.side == side && !al.is_undead() && !al.is_stunned()
                        && al.morale != MORALE_FLEEING && al.morale != MORALE_IGNORE && al.morale < MORALE_CONFIDENT
                        && (al.morale <= MORALE_WAVERING || is_wide_enum)
                        && (e_rmin..=e_rmax).contains(&dist_e)
                        && (a.morale as i32) - (al.morale as i32) >= dist_e
                    {
                        let sc = (MORALE_STEADY - al.morale) as f32 * 40.0 + (al.dmg_max as f32) * 0.5;
                        enc_items.push((sc, au as i16));
                    }
                }
                push_top_targets_slot(alts, &mut enc_items, if is_wide_enum { usize::MAX } else { 1 }, OFFICER_CMD_KIND, e_slot_opt.map_or(-1, |i| i as i8), OFF_SUB_ENCOURAGE, 92, 8);
            }
        }
        if (a.tac_abil_mask & TAC_BGP_DISCERNING) != 0
            && !a.is_live_slot_root_unusable(SSID_BGP_DISCERNING)
            && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || a.discerning_uses_left > 0)
        {
            let d_slot_opt = a.find_skill_slot_idx(SSID_BGP_DISCERNING);
            let (d_ap, d_fat) = a.slot_ap_fat(SSID_BGP_DISCERNING, 3, 8);
            let (d_rmin, d_rmax) = a.slot_range(SSID_BGP_DISCERNING, 1, 4);
            if a.ap >= d_ap && a.can_afford_skill_fat(d_fat) {
                let mut dis_items: Vec<(f32, i16)> = Vec::new();
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, d_slot_opt, SSID_BGP_DISCERNING, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_summon() && (al.flags & FL_BEAST) == 0
                        && (al.effects & EFF_BGP_VESSEL) == 0
                        && al.tile >= 0 && (d_rmin..=d_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        let sc = (al.dmg_max as f32) + if al.is_2h() { 25.0 } else { 15.0 };
                        dis_items.push((sc, au as i16));
                    }
                }
                push_top_targets_slot(alts, &mut dis_items, if is_wide_enum { usize::MAX } else { 1 }, OFFICER_CMD_KIND, d_slot_opt.map_or(-1, |i| i as i8), OFF_SUB_BGP_DISCERNING, 86, 8);
            }
        }
    }
    // (67) Company-wide Orders / Cries (`rf_blitzkrieg`, `rf_onslaught`, `bgp_hunting_hour`, `voice_of_davkul`, `sb_miracle_skill`)
    if (a.tac_abil_mask & TAC_RF_BLITZKRIEG) != 0 && !a.is_live_slot_root_unusable(SSID_RF_BLITZKRIEG) {
        let s_idx = a.find_skill_slot_idx(SSID_RF_BLITZKRIEG).map_or(-1, |i| i as i8);
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_RF_BLITZKRIEG, 7, 30);
        if a.ap >= o_ap && a.can_afford_skill_fat(o_fat) && min_foe_d_pre <= 5 {
            push_cand_dedup(alts, CandidateAction::with_slot(COMPANY_ORDER_KIND, s_idx, ORD_SUB_BLITZKRIEG, -1, 90));
        }
    }
    if (a.tac_abil_mask & TAC_RF_ONSLAUGHT) != 0 && !a.is_live_slot_root_unusable(SSID_RF_ONSLAUGHT) {
        let s_idx = a.find_skill_slot_idx(SSID_RF_ONSLAUGHT).map_or(-1, |i| i as i8);
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_RF_ONSLAUGHT, 7, 30);
        if a.ap >= o_ap && a.can_afford_skill_fat(o_fat) && (engaged_allies_pre >= 2 || min_foe_d_pre <= 3) {
            push_cand_dedup(alts, CandidateAction::with_slot(COMPANY_ORDER_KIND, s_idx, ORD_SUB_ONSLAUGHT, -1, 91));
        }
    }
    if (a.tac_abil_mask & TAC_BGP_HUNTING_HOUR) != 0 && !a.is_live_slot_root_unusable(SSID_BGP_HUNTING_HOUR) {
        let s_idx = a.find_skill_slot_idx(SSID_BGP_HUNTING_HOUR).map_or(-1, |i| i as i8);
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_BGP_HUNTING_HOUR, 4, 25);
        if a.ap >= o_ap && a.can_afford_skill_fat(o_fat) && (engaged_allies_pre >= 1 || a.fat >= a.fat_max / 2) {
            push_cand_dedup(alts, CandidateAction::with_slot(COMPANY_ORDER_KIND, s_idx, ORD_SUB_HUNTING_HOUR, -1, 92));
        }
    }
    if (a.tac_abil_mask & TAC_VOICE_DAVKUL) != 0 && !a.is_live_slot_root_unusable(SSID_VOICE_DAVKUL) {
        let s_idx = a.find_skill_slot_idx(SSID_VOICE_DAVKUL).map_or(-1, |i| i as i8);
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_VOICE_DAVKUL, 5, 15);
        if a.ap >= o_ap && a.can_afford_skill_fat(o_fat) {
            let fatigued_n = (0..b.n_actors).filter(|&j| b.actors[j].alive() && b.actors[j].side == side && b.actors[j].tile >= 0 && b.map.tile_dist(a.tile, b.actors[j].tile) <= 4 && b.actors[j].fat >= 40).count();
            if fatigued_n >= 2 {
                push_cand_dedup(alts, CandidateAction::with_slot(COMPANY_ORDER_KIND, s_idx, ORD_SUB_VOICE_DAVKUL, -1, 87));
            }
        }
    }
    if (a.tac_abil_mask & TAC_SB_MIRACLE) != 0 && !a.is_live_slot_root_unusable(SSID_SB_MIRACLE) {
        let s_idx = a.find_skill_slot_idx(SSID_SB_MIRACLE).map_or(-1, |i| i as i8);
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_SB_MIRACLE, 4, 15);
        if a.ap >= o_ap && a.can_afford_skill_fat(o_fat) {
            let needy_n = (0..b.n_actors).filter(|&j| {
                let al = &b.actors[j];
                al.alive() && al.side == side && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= 2 && (al.hp < al.hp_max || al.fat >= 25)
            }).count();
            if needy_n >= 2 {
                push_cand_dedup(alts, CandidateAction::with_slot(COMPANY_ORDER_KIND, s_idx, ORD_SUB_SB_MIRACLE, -1, 92));
            }
        }
    }
    // (68) Self Tactical Buffs / Consumables / Adjust Dented Armor
    if (a.tac_abil_mask & TAC_BETWEEN_EYES) != 0 && (a.effects & EFF_BETWEEN_THE_EYES) == 0 && !a.is_live_slot_root_unusable(SSID_BETWEEN_EYES) {
        let s_idx = a.find_skill_slot_idx(SSID_BETWEEN_EYES).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_BETWEEN_EYES, 2, 10);
        if a.ap >= b_ap + (a.pri_ap as i16).max(4) && my_zoc >= 1 && a.can_afford_skill_fat(b_fat + 15) {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_BETWEEN_EYES, -1, 86));
        }
    }
    if (a.tac_abil_mask & TAC_CHEAP_TRICK) != 0 && (a.effects & EFF_CHEAP_TRICK) == 0 && a.cheap_trick_spent == 0 && !a.is_live_slot_root_unusable(SSID_CHEAP_TRICK) {
        let s_idx = a.find_skill_slot_idx(SSID_CHEAP_TRICK).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_CHEAP_TRICK, 0, 10);
        if my_zoc >= 1 && a.ap >= b_ap + (a.pri_ap as i16).max(4) && a.can_afford_skill_fat(b_fat) {
            let low_hp_adj = foes.iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 && b.actors[fi].hp <= 22);
            if low_hp_adj {
                push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_CHEAP_TRICK, -1, 87));
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_SPRINT) != 0 && (a.effects & EFF_SPRINT) == 0 && !a.is_live_slot_root_unusable(SSID_RF_SPRINT) {
        let s_idx = a.find_skill_slot_idx(SSID_RF_SPRINT).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_SPRINT, 0, 10);
        if my_zoc == 0 && !a.is_rooted() && a.ap >= b_ap + 6 && min_foe_d_pre >= 4 && a.can_afford_skill_fat(b_fat + 15) {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_SPRINT, -1, 82));
        }
    }
    // Gen 88 (A5): Targeted Taunt (r=1..3, |dL|<=4, rejects already-taunted; Reforged adjacent -20%*Resolve defense strip).
    if (a.tac_abil_mask & TAC_TAUNT) != 0 && !a.is_live_slot_root_unusable(SSID_TAUNT) {
        let t_slot_opt = a.find_skill_slot_idx(SSID_TAUNT);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_TAUNT, 4, 15);
        let (t_rmin, t_rmax) = a.slot_range(SSID_TAUNT, 1, 3);
        if a.ap >= b_ap && a.can_afford_skill_fat(b_fat) {
            let mut t_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, t_slot_opt, SSID_TAUNT, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (e.effects2 & EFF2_TAUNTED) == 0
                    && e.morale != MORALE_FLEEING
                    && d >= t_rmin
                    && d <= t_rmax
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                {
                    let adj_def_strip = if d == 1 { 42.0 + (a.brav as f32) * 0.20 } else { 0.0 };
                    let sc = adj_def_strip + enemy_threat_score(e) * 0.60 - (d as f32) * 8.0;
                    t_items.push((sc, fi as i16));
                }
            }
            push_top_targets_slot(alts, &mut t_items, if is_wide_enum { usize::MAX } else { 3 }, TACTICAL_BUFF_KIND, t_slot_opt.map_or(-1, |i| i as i8), BUFF_SUB_TAUNT, 85, 4);
        }
    }
    // Gen 88 (#65): Bestial Vigor (0 AP / 0 Fat, 1/battle, halves current fatigue & grants +3 AP / +3 dynamic_ap_max).
    if (a.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0
        && a.bestial_vigor_spent == 0
        && (a.effects2 & EFF2_BESTIAL_VIGOR) == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BESTIAL_VIGOR)
    {
        let s_idx = a.find_skill_slot_idx(SSID_RF_BESTIAL_VIGOR).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_BESTIAL_VIGOR, 0, 0);
        if a.ap >= b_ap && a.can_afford_skill_fat(b_fat) {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_BESTIAL_VIGOR, -1, 93));
        }
    }
    if (a.tac_abil_mask & TAC_FALCON) != 0 && !a.is_live_slot_root_unusable(SSID_FALCON) {
        let s_idx = a.find_skill_slot_idx(SSID_FALCON).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_FALCON, 3, 15);
        if b.round <= 2 && my_zoc == 0 && a.ap >= b_ap && a.can_afford_skill_fat(b_fat) {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_FALCON, -1, 85));
        }
    }
    if (a.tac_abil_mask & TAC_MUSHROOMS) != 0 && (a.effects & EFF_MUSHROOMS) == 0 && !a.is_live_slot_root_unusable(SSID_MUSHROOMS) {
        let s_idx = a.find_skill_slot_idx(SSID_MUSHROOMS).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_MUSHROOMS, 3, 5);
        if a.ap >= b_ap && a.can_afford_skill_fat(b_fat) && min_foe_d_pre <= 5 {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_MUSHROOMS, -1, 85));
        }
    }
    if (a.tac_abil_mask & TAC_ANTIDOTE) != 0
        && (a.poison_turns > 0
            || (a.effects & EFF_POISONED) != 0
            || a.spider_poison_turns > 0
            || (a.effects2 & EFF2_SPIDER_POISON) != 0
            || a.undead_poison_turns > 0
            || a.corpse_poison_turns > 0)
        && !a.is_live_slot_root_unusable(SSID_ANTIDOTE)
    {
        let s_idx = a.find_skill_slot_idx(SSID_ANTIDOTE).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_ANTIDOTE, 3, 5);
        if a.ap >= b_ap && a.can_afford_skill_fat(b_fat) {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_ANTIDOTE, -1, 93));
        }
    }
    if (a.tac_abil_mask & TAC_ADJUST_ARMOR) != 0
        && (a.effects & EFF_DENTED_ARMOR) != 0
        && my_zoc == 0
        && !a.is_live_slot_root_unusable(SSID_ADJUST_ARMOR)
    {
        let s_idx = a.find_skill_slot_idx(SSID_ADJUST_ARMOR).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_ADJUST_ARMOR, 7, 30);
        if a.ap >= b_ap && a.can_afford_skill_fat(b_fat) {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_ADJUST_ARMOR, -1, 88));
        }
    }
    if (a.tac_abil_mask & TAC_RF_BEARDED_BLADE) != 0
        && (a.effects2 & EFF2_BEARDED_BLADE) == 0
        && a.disarm_turns == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BEARDED_BLADE)
    {
        let s_idx = a.find_skill_slot_idx(SSID_RF_BEARDED_BLADE).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_BEARDED_BLADE, 3, 15);
        if a.ap >= b_ap
            && a.can_afford_skill_fat(b_fat)
            && (my_zoc >= 1
                || foes.iter().any(|&fi| {
                    let e = &b.actors[fi];
                    !e.is_ranged() && e.pri_is_wep != 0 && b.map.tile_dist(a.tile, e.tile) <= 2
                }))
        {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_BEARDED_BLADE, -1, 86));
        }
    }
    if (a.tac_abil_mask & TAC_RF_FOLLOW_UP) != 0
        && (a.effects2 & EFF2_FOLLOW_UP) == 0
        && a.disarm_turns == 0
        && a.is_2h()
        && !a.is_ranged()
        && a.pri_is_wep != 0
        && my_zoc == 0
        && !a.is_live_slot_root_unusable(SSID_RF_FOLLOW_UP)
    {
        let s_idx = a.find_skill_slot_idx(SSID_RF_FOLLOW_UP).map_or(-1, |i| i as i8);
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_FOLLOW_UP, 4, 30);
        if a.ap >= b_ap && a.can_afford_skill_fat(b_fat) && min_foe_d_pre <= 3 {
            push_cand_dedup(alts, CandidateAction::with_slot(TACTICAL_BUFF_KIND, s_idx, BUFF_SUB_FOLLOW_UP, -1, 87));
        }
    }
    // Vanilla poison coatings (`actives.coat_poison`, `actives.coat_spider_poison`, 3 AP / 5 Fat, 4 attacks; bound via SkillSlot)
    for (coat_ssid, coat_sub) in [
        (SSID_COAT_POISON, BUFF_SUB_COAT_POISON),
        (SSID_COAT_SPIDER_POISON, BUFF_SUB_COAT_SPIDER_POISON),
    ] {
        if let Some(si) = a.find_skill_slot_idx(coat_ssid) {
            let sl = a.skill_slots[si];
            if (sl.flags & SSLOT_FL_USABLE) != 0
                && !a.is_live_slot_idx_root_unusable(si)
                && a.disarm_turns == 0
                && a.pri_is_wep != 0
                && a.goblin_coat_attacks == 0
                && a.spider_coat_attacks == 0
                && (a.perks2 & PERK2_GOBLIN_POISONER) == 0
            {
                let (b_ap, b_fat) = a.slot_ap_fat_by_idx(si);
                let has_poisonable_foe = foes.iter().any(|&fi| {
                    let e = &b.actors[fi];
                    !e.is_undead() && (e.perks2 & PERK2_IMM_POISON) == 0
                });
                if a.ap >= b_ap
                    && a.can_afford_skill_fat(b_fat)
                    && (has_poisonable_foe || is_wide_enum)
                    && (min_foe_d_pre <= 6 || a.is_ranged() || is_wide_enum)
                {
                    push_cand_dedup(
                        alts,
                        CandidateAction::with_slot(TACTICAL_BUFF_KIND, si as i8, coat_sub, -1, 84),
                    );
                }
            }
        }
    }
    // (69) Ally Rescue & Heals (`break_ally_free`, `wake_ally`, `bandage_ally`, `adjust_dented_armor_ally`, `sb_heal_skill`, `pale_marrow_paste`)
    {
        let wk_slot = a.find_skill_slot_idx(SSID_WAKE_ALLY).map_or(-1, |i| i as i8);
        let bf_slot = a.find_skill_slot_idx(SSID_BREAK_ALLY_FREE).map_or(-1, |i| i as i8);
        let bd_slot = a.find_skill_slot_idx(SSID_BANDAGE_ALLY).map_or(-1, |i| i as i8);
        let ad_slot = a.find_skill_slot_idx(SSID_ADJUST_ARMOR_ALLY).map_or(-1, |i| i as i8);
        let mp_slot = a.find_skill_slot_idx(SSID_MARROW_PASTE).map_or(-1, |i| i as i8);
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
            if (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() > 1 { continue; }
            let au = b.occ_actor[nb as usize] as usize;
            let al = &b.actors[au];
            if !al.alive() || al.side != side || al.non_combatant() || !a.same_layer(al) { continue; }
            let (wk_ap, wk_fat) = a.slot_ap_fat(SSID_WAKE_ALLY, 4, 10);
            let (bf_ap, bf_fat) = a.slot_ap_fat(SSID_BREAK_ALLY_FREE, 4, 15);
            let (bd_ap, bd_fat) = a.slot_ap_fat(SSID_BANDAGE_ALLY, 4, 10);
            let (ad_ap, ad_fat) = a.slot_ap_fat(SSID_ADJUST_ARMOR_ALLY, 7, 20);
            let (mp_ap, mp_fat) = a.slot_ap_fat(
                SSID_MARROW_PASTE,
                if a.is_pale_necro_handler() { 3 } else { 4 },
                10,
            );
            if al.is_sleeping() && a.ap >= wk_ap && !a.is_live_slot_root_unusable(SSID_WAKE_ALLY) && a.can_afford_skill_fat(wk_fat) {
                push_cand_dedup(alts, CandidateAction::with_slot(ALLY_RESCUE_KIND, wk_slot, RESC_SUB_WAKE_ALLY, au as i16, 97));
            } else if al.is_rooted() && a.ap >= bf_ap && !a.is_live_slot_root_unusable(SSID_BREAK_ALLY_FREE) && a.can_afford_skill_fat(bf_fat)
                && ((a.tac_abil_mask & TAC_BREAK_ALLY_FREE) != 0 || zoc_count_at(b, al.tile, side) >= 1 || al.hp_pct() < 0.70)
            {
                push_cand_dedup(alts, CandidateAction::with_slot(ALLY_RESCUE_KIND, bf_slot, RESC_SUB_BREAK_FREE, au as i16, 95));
            } else if (a.tac_abil_mask & TAC_BANDAGE_ALLY) != 0 && a.ap >= bd_ap && !a.is_live_slot_root_unusable(SSID_BANDAGE_ALLY) && al.bleed_stacks > 0 && {
                let bdmg = ((al.bleed_stacks as f32) * al.rf_bleeding_mult()).floor() as i16;
                bdmg >= 6 || (bdmg >= 2 && al.hp <= bdmg * 3 + 15)
            } && a.can_afford_skill_fat(bd_fat) {
                push_cand_dedup(alts, CandidateAction::with_slot(ALLY_RESCUE_KIND, bd_slot, RESC_SUB_BANDAGE, au as i16, 96));
            }
            if (a.tac_abil_mask & TAC_ADJUST_ARMOR_ALLY) != 0
                && (al.effects & EFF_DENTED_ARMOR) != 0
                && my_zoc == 0
                && zoc_count_at(b, al.tile, al.side) == 0
                && a.ap >= ad_ap
                && !a.is_live_slot_root_unusable(SSID_ADJUST_ARMOR_ALLY)
                && a.can_afford_skill_fat(ad_fat)
            {
                push_cand_dedup(alts, CandidateAction::with_slot(ALLY_RESCUE_KIND, ad_slot, RESC_SUB_ADJUST_ARMOR_ALLY, au as i16, 88));
            }
            if (a.tac_abil_mask & TAC_MARROW_PASTE) != 0
                && al.can_receive_marrow_paste()
                && a.ap >= mp_ap
                && !a.is_live_slot_root_unusable(SSID_MARROW_PASTE)
                && a.can_afford_skill_fat(mp_fat)
            {
                push_cand_dedup(alts, CandidateAction::with_slot(ALLY_RESCUE_KIND, mp_slot, RESC_SUB_MARROW_PASTE, au as i16, 91));
            }
        }
        if (a.tac_abil_mask & TAC_BANDAGE_ALLY) != 0 && !a.is_live_slot_root_unusable(SSID_BANDAGE_ALLY) {
            let (bd_ap, bd_fat) = a.slot_ap_fat(SSID_BANDAGE_ALLY, 4, 10);
            let self_bdmg = ((a.bleed_stacks as f32) * a.rf_bleeding_mult()).floor() as i16;
            if a.ap >= bd_ap && a.bleed_stacks > 0 && (self_bdmg >= 6 || (self_bdmg >= 2 && a.hp <= self_bdmg * 3 + 15)) && a.can_afford_skill_fat(bd_fat) {
                push_cand_dedup(alts, CandidateAction::with_slot(ALLY_RESCUE_KIND, bd_slot, RESC_SUB_BANDAGE, uid as i16, 96));
            }
        }
        if (a.tac_abil_mask & TAC_SB_HEAL) != 0
            && !a.is_live_slot_root_unusable(SSID_SB_HEAL)
            && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || a.sb_heal_charges > 0)
        {
            let sh_slot_opt = a.find_skill_slot_idx(SSID_SB_HEAL);
            let (sh_ap, sh_fat) = a.slot_ap_fat(SSID_SB_HEAL, 3, 15);
            let (sh_rmin, sh_rmax) = a.slot_range(SSID_SB_HEAL, 0, 5);
            if a.ap >= sh_ap && a.can_afford_skill_fat(sh_fat) {
                let mut hl_items: Vec<(f32, i16)> = Vec::new();
                for au in 0..b.n_actors {
                    if !b.is_root_skill_target_ok(uid, sh_slot_opt, SSID_SB_HEAL, au) { continue; }
                    let al = &b.actors[au];
                    if !al.alive() || al.side != side || al.non_combatant() || al.tile < 0 { continue; }
                    let dist_h = b.map.tile_dist(a.tile, al.tile);
                    if dist_h > sh_rmax || (dist_h > 0 && dist_h < sh_rmin) { continue; }
                    if dist_h == 0 && sh_rmin > 0 && a.find_skill_slot(SSID_SB_HEAL).map_or(false, |sl| sl.min_r > 0) { continue; }
                    let hp_miss = (al.hp_max - al.hp).max(0) as f32;
                    let arm_miss = ((al.body_arm_max - al.body_arm).max(0) + (al.head_arm_max - al.head_arm).max(0)) as f32;
                    if hp_miss >= 15.0 || arm_miss >= 60.0 || al.bleed_stacks >= 2 || (is_wide_enum && (hp_miss > 0.0 || arm_miss > 0.0)) {
                        let sc = hp_miss * 2.5 + arm_miss * 0.4 + if al.hp_pct() < 0.50 { 60.0 } else { 0.0 };
                        hl_items.push((sc, au as i16));
                    }
                }
                push_top_targets_slot(alts, &mut hl_items, if is_wide_enum { usize::MAX } else { 1 }, ALLY_RESCUE_KIND, sh_slot_opt.map_or(-1, |i| i as i8), RESC_SUB_SB_HEAL, 94, 8);
            }
        }
    }
    // (70) Alchemy Bombs & Flasks (`fire`, `daze`, `smoke`, `acid`, `holy`; equipped hand 1-3 AND sling 2-6 coexist cleanly!)
    if (a.bomb_mask & BOMB_ANY_MASK) != 0 {
        for bsub in [BOMB_SUB_FIRE, BOMB_SUB_DAZE, BOMB_SUB_ACID, BOMB_SUB_HOLY] {
            let (actions, n_act) = BombAction::prepare_all(b, uid, bsub);
            for action in actions[..n_act].iter().flatten() {
                let slot = if action.in_bag { SLOT_IDX_BAG } else { action.slot_idx.map_or(-1, |i| i as i8) };
                let mut centers = Vec::new();
                let mut seen = [0u64; MAX_TILES.div_ceil(64)];
                for &fi in foes {
                    let enemy = &b.actors[fi];
                    let tiles = &b.map.neighbors[enemy.tile as usize];
                    // A ground blast may be centered in a gap to catch two enemies without hitting a friend.
                    let gap = matches!(bsub, BOMB_SUB_FIRE | BOMB_SUB_DAZE);
                    for tile in std::iter::once(enemy.tile).chain(tiles.iter().copied().take(if gap { 6 } else { 0 })) {
                        if tile < 0 { continue; }
                        let t = tile as usize;
                        let bit = 1u64 << (t % 64);
                        if seen[t/64] & bit != 0 || !action.can_target(b, uid, tile) { continue; }
                        seen[t/64] |= bit;
                        let occupant = b.occ_actor[t];
                        if !gap && bsub == BOMB_SUB_HOLY && !enemy.is_undead() { continue; }
                        let single_air = !gap && occupant >= 0 && b.actors[occupant as usize].is_airborne();
                        let mut n = 0;
                        let mut armor = 0;
                        let mut risk = 0.0f32;
                        let mut friendly = false;
                        for at in std::iter::once(tile).chain(b.map.neighbors[t].iter().copied()) {
                            if at < 0 || single_air && at != tile { continue; }
                            let Ok(j) = usize::try_from(b.occ_actor[at as usize]) else { continue; };
                            let o = &b.actors[j];
                            if !o.alive_on_map() || o.is_airborne() && !single_air && bsub != BOMB_SUB_DAZE { continue; }
                            if o.side == side { friendly = true; break; }
                            if bsub == BOMB_SUB_HOLY && !o.is_undead() || !b.tracks_foe(uid, j) { continue; }
                            n += 1;
                            armor += i32::from(o.body_arm) + i32::from(o.head_arm);
                            risk = risk.max(enemy_threat_score(o));
                        }
                        if friendly || n == 0 { continue; }
                        if n >= 2 || bsub == BOMB_SUB_ACID && armor >= 240 || bsub == BOMB_SUB_HOLY {
                            let score = n as f32 * 45.0 + armor as f32 * 0.08 + risk * 0.4 + if occupant >= 0 { 1.0 } else { 0.0 };
                            centers.push((score, tile));
                        }
                    }
                }
                centers.sort_by(|a, b| b.0.total_cmp(&a.0));
                let cap = if ctx.is_unpruned_audit { usize::MAX } else if is_wide_enum { 3 } else { 1 };
                for (rank, &(_, tile)) in centers.iter().take(cap).enumerate() {
                    push_cand_dedup(alts, CandidateAction::with_slot(THROW_BOMB_KIND, slot, tile, bsub, 94 - rank as i16 * 8));
                }
            }
        }
        // Smoke Bomb: rescue pinned low-HP ally (or self) from ZoC!
        {
            let (actions, n_act) = BombAction::prepare_all(b, uid, BOMB_SUB_SMOKE);
            for action in actions[..n_act].iter().flatten() {
                let mut best_sm: Option<(f32, i16)> = None;
                for j in 0..b.n_actors {
                    let al = &b.actors[j];
                    if al.alive() && !al.is_airborne() && al.side == side && !al.is_summon() && al.tile >= 0
                        && zoc_count_at(b, al.tile, side) >= 1 && al.hp_pct() < 0.50
                    {
                        if action.can_target(b, uid, al.tile) && (al.effects & EFF_COVERED_BY_ALLY) == 0 {
                            let sc = (1.0 - al.hp_pct()) * 90.0 + if al.is_chief() || al.is_ranged() { 40.0 } else { 0.0 };
                            if best_sm.map_or(true, |(bs, _)| sc > bs) { best_sm = Some((sc, al.tile)); }
                        }
                    }
                }
                if let Some((_, st)) = best_sm {
                    let b_slot = if action.in_bag { SLOT_IDX_BAG } else { action.slot_idx.map_or(-1, |i| i as i8) };
                    push_cand_dedup(alts, CandidateAction::with_slot(THROW_BOMB_KIND, b_slot, st, BOMB_SUB_SMOKE, 93));
                }
            }
        }
        // Gen 88 (#69 & Round 5.3): Reforged Grave Chill Bomb (`actives.rf_throw_grave_chill_bomb`, 5 AP / 20 Fat, r=1..3, no uphill throw!, bag swap AP aware!)
        {
            let (actions, n_act) = BombAction::prepare_all(b, uid, BOMB_SUB_GRAVE_CHILL);
            for action in actions[..n_act].iter().flatten() {
                let mut best_gc: Option<(f32, i16)> = None;
                for &fi in foes {
                    let fe = &b.actors[fi];
                    let ft = fe.tile;
                    if !action.can_target(b, uid, ft) { continue; }
                    let ft_lvl = b.map.levels[ft as usize];
                    let mut n_foe_v = 1.0f32;
                    let mut n_ally_v = 0.0f32;
                    if !fe.is_airborne() {
                        for dir in 0..6 {
                            let nb = b.map.neighbors[ft as usize][dir];
                            if nb >= 0 && b.map.levels[nb as usize] <= ft_lvl && b.occ_actor[nb as usize] >= 0 {
                                let ou = b.occ_actor[nb as usize] as usize;
                                let o = &b.actors[ou];
                                if !o.is_airborne() && is_grave_chill_valid(o) {
                                    if o.side == side {
                                        n_ally_v += 1.0;
                                    } else {
                                        n_foe_v += 0.33;
                                    }
                                }
                            }
                        }
                    }
                    let sc = n_foe_v * 48.0 - n_ally_v * 32.0 + enemy_threat_score(fe) * 0.45;
                    if sc > 15.0 && best_gc.map_or(true, |(bs, _)| sc > bs) {
                        best_gc = Some((sc, ft));
                    }
                }
                if let Some((_, bt)) = best_gc {
                    let b_slot = if action.in_bag { SLOT_IDX_BAG } else { action.slot_idx.map_or(-1, |i| i as i8) };
                    push_cand_dedup(alts, CandidateAction::with_slot(THROW_BOMB_KIND, b_slot, bt, BOMB_SUB_GRAVE_CHILL, 93));
                }
            }
        }
    }
    // Gen 88 (#66): Reforged Sanguine Curse (`actives.rf_sanguine_curse`, 3 AP / 0 Fat, r=1..7, |dL|<=4, single victim lock)
    if (a.tac_abil_mask & TAC_RF_SANGUINE_CURSE) != 0 && !a.is_live_slot_root_unusable(SSID_RF_SANGUINE_CURSE) {
        let sc_slot_opt = a.find_skill_slot_idx(SSID_RF_SANGUINE_CURSE);
        let has_active_victim = a.sanguine_victim_uid >= 0
            && (a.sanguine_victim_uid as usize) < b.n_actors
            && b.actors[a.sanguine_victim_uid as usize].alive()
            && ((b.actors[a.sanguine_victim_uid as usize].effects2 & EFF2_SANGUINE_CURSE) != 0
                || b.actors[a.sanguine_victim_uid as usize].sanguine_turns > 0);
        if !has_active_victim {
            let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_RF_SANGUINE_CURSE, 3, 0);
            let (sc_rmin, sc_rmax) = a.slot_range(SSID_RF_SANGUINE_CURSE, 1, 7);
            if a.ap >= sc_ap && a.can_afford_skill_fat(sc_fat) {
                let mut sc_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, sc_slot_opt, SSID_RF_SANGUINE_CURSE, fi) { continue; }
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (e.effects2 & EFF2_SANGUINE_CURSE) == 0
                        && e.sanguine_turns <= 0
                        && d >= sc_rmin
                        && d <= sc_rmax
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                    {
                        let sc = enemy_threat_score(e) + (if e.uses_fatigue() { 25.0 } else { 5.0 }) + if a.hp < a.hp_max { 20.0 } else { 0.0 };
                        sc_items.push((sc, fi as i16));
                    }
                }
                push_top_targets_slot(alts, &mut sc_items, tgt_cap, RF_SANGUINE_CURSE_KIND, sc_slot_opt.map_or(-1, |i| i as i8), a.tile, 92, 6);
            }
        }
    }
    // Gen 88 (#67): Reforged Wail (`actives.rf_wail`, 6 AP / 0 Fat, caster-centered r=1..6 morale scream)
    if (a.tac_abil_mask & TAC_RF_WAIL) != 0 && !a.is_live_slot_root_unusable(SSID_RF_WAIL) {
        let w_slot_opt = a.find_skill_slot_idx(SSID_RF_WAIL);
        let (w_ap, w_fat) = a.slot_ap_fat(SSID_RF_WAIL, 6, 0);
        let (w_rmin, w_rmax) = a.slot_range(SSID_RF_WAIL, 1, 6);
        if a.ap >= w_ap && a.can_afford_skill_fat(w_fat) {
            let mut best_w: Option<(f32, i16)> = None;
            let mut n_vuln = 0i32;
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, w_slot_opt, SSID_RF_WAIL, fi) { continue; }
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= w_rmin && d <= w_rmax && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4 {
                    if e.morale != MORALE_IGNORE && e.morale != MORALE_FLEEING {
                        n_vuln += 1;
                    }
                    // All anchors lead to the same caster-centered effect. Avoid duplicate
                    // search branches, but expose each legal binding to the exhaustive audit.
                    if ctx.is_unpruned_audit && b.can_pinpoint(uid,a.tile,fi) {
                        push_cand_dedup(alts,CandidateAction::with_slot(RF_WAIL_KIND,w_slot_opt.map_or(-1,|i| i as i8),a.tile,fi as i16,92));
                    }
                    if !b.can_pinpoint(uid,a.tile,fi) {continue;}
                    let sc = enemy_threat_score(e) + ((w_rmax + 1 - d) as f32) * 8.0;
                    if best_w.map_or(true, |(bs, _)| sc > bs) {
                        best_w = Some((sc, fi as i16));
                    }
                }
            }
            if n_vuln >= 1 {
                if let Some((_, wt)) = best_w {
                    push_cand_dedup(alts, CandidateAction::with_slot(RF_WAIL_KIND, w_slot_opt.map_or(-1, |i| i as i8), a.tile, wt, 92));
                }
            }
        }
    }
    // Gen 88 (#68): Reforged Schrat Sapling Root (`actives.rf_schrat_small_root`, 6 AP / 25 Fat, d=1, self-sacrifice root)
    if !a.is_airborne() && (a.tac_abil_mask & TAC_SCHRAT_SMALL_ROOT) != 0 && !a.is_live_slot_root_unusable(SSID_SCHRAT_SMALL_ROOT) {
        let r_slot_opt = a.find_skill_slot_idx(SSID_SCHRAT_SMALL_ROOT);
        let (r_ap, r_fat) = a.slot_ap_fat(SSID_SCHRAT_SMALL_ROOT, 6, 25);
        if a.ap >= r_ap && a.can_afford_skill_fat(r_fat) {
            let mut r_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, r_slot_opt, SSID_SCHRAT_SMALL_ROOT, fi) { continue; }
                let e = &b.actors[fi];
                if !e.is_rooted()
                    && (e.flags & FL_IMM_ROOT) == 0
                    && b.map.tile_dist(a.tile, e.tile) == 1
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    r_items.push((enemy_threat_score(e) + 25.0, fi as i16));
                }
            }
            push_top_targets_slot(alts, &mut r_items, 2, MON_SCHRAT_SMALL_ROOT_KIND, r_slot_opt.map_or(-1, |i| i as i8), a.tile, 91, 6);
        }
    }
    // (93) Standalone Rally the Troops (`actives.rally_the_troops`, 5 AP / 25 Fat, r=4)
    if (a.skills & SK_RALLY) != 0 && !a.is_live_slot_root_unusable(SSID_RALLY) {
        let ral_slot = a.find_skill_slot_idx(SSID_RALLY).map_or(-1, |i| i as i8);
        let (ral_ap, ral_fat) = a.slot_ap_fat(SSID_RALLY, 5, 25);
        let (_, ral_rng) = a.slot_range(SSID_RALLY, 0, 4);
        if a.ap >= ral_ap && a.can_afford_skill_fat(ral_fat) {
            let mut n_break = 0i32;
            let mut n_waver = 0i32;
            let mut n_sleep = 0i32;
            for au in 0..b.n_actors {
                if au == uid {
                    continue;
                }
                let al = &b.actors[au];
                if al.alive() && al.side == side && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= ral_rng {
                    if al.is_sleeping() {
                        n_sleep += 1;
                    }
                    if !al.is_undead() && al.morale != MORALE_IGNORE {
                        if al.morale <= MORALE_BREAKING {
                            n_break += 1;
                        } else if al.morale == MORALE_WAVERING {
                            n_waver += 1;
                        }
                    }
                }
            }
            if n_break >= 1 || n_waver >= 1 || n_sleep >= 1 {
                let r_prio = if n_break >= 1 || n_sleep >= 1 { 95 } else if n_waver >= 2 { 92 } else { 84 };
                push_cand_dedup(alts, CandidateAction::with_slot(RALLY_KIND, ral_slot, a.tile, -1, r_prio));
            } else if ctx.is_unpruned_audit {
                push_cand_dedup(alts, CandidateAction::with_slot(RALLY_KIND, ral_slot, a.tile, -1, 28));
            }
        }
    }
    // (79) Full Crusader / Skillbook Cleanse (`sb_puri_skill`) & `rf_ancestral_summons` player-side actives
    if (a.tac_abil_mask & (TAC_CRUS_ANY | TAC_ANCESTRAL_SUMMONS)) != 0 {
        if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) != 0
            && a.crus_sanctify_cd == 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_SANCTIFY)
        {
            let s_opt = a.find_skill_slot_idx(SSID_CRUS_SANCTIFY);
            let s_idx = s_opt.map_or(-1, |i| i as i8);
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_SANCTIFY, 5, 22);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_SANCTIFY, 2, 6);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let is_hp = a.is_crusader_high_priest();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_SANCTIFY, fi) { continue; }
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                    {
                        let mut pq = if e.is_crusader_undead_target() { 95 } else { 93 };
                        if b.can_sanctify_corpse_tile(e.tile as usize) {
                            pq += 1;
                        }
                        push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_SANCTIFY, fi as i16, pq));
                    }
                }
                let mut corpse_items: Vec<(f32, i16)> = Vec::new();
                for t in 0..b.map.n_tiles {
                    if b.occ_actor[t] >= 0 || !b.can_sanctify_corpse_tile(t) {
                        continue;
                    }
                    let ct = t as i16;
                    let d = b.map.tile_dist(a.tile, ct);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[t]).abs() <= 4
                        && b.is_root_skill_tile_ok(uid, SSID_CRUS_SANCTIFY, ct)
                    {
                        let mut n_corpses = 1.0f32;
                        if is_hp {
                            for dir in 0..6 {
                                let nb = b.map.neighbors[t][dir];
                                if nb >= 0 && b.can_sanctify_corpse_tile(nb as usize) {
                                    n_corpses = 2.0;
                                    break;
                                }
                            }
                        }
                        let sc = n_corpses * 30.0 + (b.corpse_max_hp[t] as f32) * 0.1 - (d as f32);
                        corpse_items.push((sc, crate::policy::crusader::encode_sanctify_corpse_target(ct)));
                    }
                }
                let c_cap = if is_wide_enum { corpse_items.len() } else { 2 };
                push_top_targets_slot(alts, &mut corpse_items, c_cap, MON_CRUSADER_KIND, s_idx, CRUS_SUB_SANCTIFY, 91, 2);
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INDICTMENT) != 0
            && a.crus_indict_uses > 0
            && a.crus_indict_last_round != b.round as i16
            && (!a.is_crusader_indict_xbow() || a.hp > 4)
            && ((a.crus_indict_last_round >= 0 && a.crus_indict_last_round != b.round as i16)
                || !a.is_live_slot_root_unusable(SSID_CRUS_INDICTMENT))
        {
            let s_opt = a.find_skill_slot_idx(SSID_CRUS_INDICTMENT);
            let s_idx = s_opt.map_or(-1, |i| i as i8);
            let def_fat = if a.is_crusader_indict_xbow() { 20 } else { 8 };
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INDICTMENT, 0, def_fat);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INDICTMENT, 1, 8);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_INDICTMENT, fi) { continue; }
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                    {
                        let pq = if e.crus_indicted_turns == 0 && (e.effects & EFF_CRUS_INDICTED) == 0 { 93 } else { 85 };
                        push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_INDICTMENT, fi as i16, pq));
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0
            && a.disarm_turns == 0
            && a.can_use_holy_smite_wrath()
            && (a.holy_wrath_known || !a.is_live_slot_root_unusable(SSID_CRUS_HOLY_SMITE))
        {
            let s_opt = a.find_skill_slot_idx(SSID_CRUS_HOLY_SMITE);
            let s_idx = s_opt.map_or(-1, |i| i as i8);
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_HOLY_SMITE, 1, 1);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for &fi in foes {
                    if !a.holy_wrath_known && !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_HOLY_SMITE, fi) { continue; }
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    {
                        let pq = if e.is_crusader_undead_target() { 95 } else { 93 };
                        push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_HOLY_SMITE, fi as i16, pq));
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_MERCY) != 0
            && a.crus_mercy_cd == 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_MERCY)
        {
            let s_opt = a.find_skill_slot_idx(SSID_CRUS_MERCY);
            let s_idx = s_opt.map_or(-1, |i| i as i8);
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_MERCY, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_MERCY, 1, 2);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_MERCY, fi) { continue; }
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if e.is_crusader_undead_target()
                        && (rmin.max(1)..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                    {
                        let pq = if e.hp_pct() < 0.50 { 95 } else { 88 };
                        push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_MERCY, fi as i16, pq));
                    }
                }
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_MERCY, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        let needs_cln = crate::policy::crusader::has_crusader_mercy_debuff(al);
                        if needs_cln || al.crus_light_shield_turns == 0 || is_wide_enum {
                            let pq = if needs_cln { 95 } else if al.hp_pct() < 0.65 { 90 } else { 82 };
                            push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_MERCY, au as i16, pq));
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_REDEMPTION) != 0
            && a.crus_redemption_cd == 0
            && a.crus_redemption_uses > 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_REDEMPTION)
        {
            let s_opt = a.find_skill_slot_idx(SSID_CRUS_REDEMPTION);
            let s_idx = s_opt.map_or(-1, |i| i as i8);
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_REDEMPTION, 5, 25);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_REDEMPTION, 1, 5);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_REDEMPTION, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && al.tile >= 0 && al.hp_max > 0
                        && (al.hp as i32) * 100 < (al.hp_max as i32) * 65
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_REDEMPTION, au as i16, 94));
                    }
                }
            }
        }
        let (cln_slots, n_cln_slots) = a.matching_skill_slot_indices(&[SSID_CRUS_CLEANSE]);
        if a.crus_cleanse_cd == 0
            && (n_cln_slots > 0 || ((a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0))
        {
            let self_dirty = crate::policy::crusader::has_crusader_cleanse_ally_debuff(&a);
            let iter_n = if n_cln_slots > 0 { n_cln_slots } else { 1 };
            for k in 0..iter_n {
                let s_opt = if n_cln_slots > 0 { Some(cln_slots[k]) } else { None };
                if let Some(si) = s_opt {
                    if a.is_live_slot_idx_root_unusable(si) { continue; }
                }
                let (c_ap, c_fat) = match s_opt {
                    Some(si) => a.slot_ap_fat_by_idx(si),
                    None => a.slot_ap_fat(SSID_CRUS_CLEANSE, 4, 14),
                };
                let (c_rmin, c_rmax) = match s_opt {
                    Some(si) => a.slot_range_by_idx(si, 1, 1),
                    None => a.slot_range(SSID_CRUS_CLEANSE, 1, 1),
                };
                let s_idx = s_opt.map_or(-1, |i| i as i8);
                if a.ap >= c_ap && a.can_afford_skill_fat(c_fat) {
                    for au in 0..b.n_actors {
                        if au == uid || !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_CLEANSE, au) { continue; }
                        let al = &b.actors[au];
                        if al.alive() && al.side == side && al.tile >= 0
                            && (c_rmin.max(1)..=c_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                            && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                            && (self_dirty || crate::policy::crusader::has_crusader_cleanse_ally_debuff(al))
                        {
                            push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_CLEANSE, au as i16, 95));
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INSPIRATION) != 0
            && a.crus_inspiration_uses > 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_INSPIRATION)
        {
            let s_opt = a.find_skill_slot_idx(SSID_CRUS_INSPIRATION);
            let s_idx = s_opt.map_or(-1, |i| i as i8);
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INSPIRATION, 4, 20);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INSPIRATION, 1, 2);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_INSPIRATION, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        let pq = if al.fat >= 22 || al.crus_prayer_turns == 0 { 92 } else { 84 };
                        push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_INSPIRATION, au as i16, pq));
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_BLESSING) != 0
            && a.crus_blessing_cd == 0
            && !a.is_live_slot_root_unusable(SSID_CRUS_BLESSING)
        {
            let s_opt = a.find_skill_slot_idx(SSID_CRUS_BLESSING);
            let s_idx = s_opt.map_or(-1, |i| i as i8);
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_BLESSING, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_BLESSING, 1, 5);
            let my_msk = if a.is_crusader_high_priest() { 20i16 } else { 15i16 };
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, s_opt, SSID_CRUS_BLESSING, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        let needs_cln = crate::policy::crusader::has_crusader_blessing_debuff(al);
                        let unblessed_or_upg = al.crus_blessed_turns == 0 || al.effective_blessed_msk() < my_msk;
                        if needs_cln || unblessed_or_upg || is_wide_enum {
                            let pq = if needs_cln { 94 } else if unblessed_or_upg { 91 } else { 80 };
                            push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_BLESSING, au as i16, pq));
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_FLAGELLATE) != 0
            && a.crus_flagellate_cd == 0
            && a.hp > 15
            && !a.is_live_slot_root_unusable(SSID_CRUS_FLAGELLATE)
        {
            let s_idx = a.find_skill_slot_idx(SSID_CRUS_FLAGELLATE).map_or(-1, |i| i as i8);
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_FLAGELLATE, 2, 0);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_FLAGELLATE, -1, 89));
            }
        }
        if (a.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0 && !a.is_live_slot_root_unusable(SSID_ANCESTRAL_SUMMONS) {
            let s_idx = a.find_skill_slot_idx(SSID_ANCESTRAL_SUMMONS).map_or(-1, |i| i as i8);
            let (s_ap, s_fat) = a.slot_ap_fat(SSID_ANCESTRAL_SUMMONS, 5, 10);
            if a.ap >= s_ap && a.can_afford_skill_fat(s_fat) && b.n_actors < MAX_ACTORS {
                push_cand_dedup(alts, CandidateAction::with_slot(MON_CRUSADER_KIND, s_idx, CRUS_SUB_ANCESTRAL_SUMMONS, -1, 89));
            }
        }
    }
    // (71) Unleash Living / Undead Pet (`actives.unleash_*` & `actives.unleash_companion`, concrete slot binding!)
    add_unleash_pet_candidates(b, uid, foes, my_zoc, min_foe_d_pre, is_wide_enum, alts);
}

pub(super) fn add_unleash_pet_candidates(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    my_zoc: i32,
    min_foe_d_pre: i32,
    _is_wide_enum: bool,
    alts: &mut Vec<CandidateAction>,
) {
    let a = b.actors[uid];
    let (pet_slots, n_pet_slots) = a.matching_skill_slot_indices(&[SSID_UNLEASH_PET]);
    let pet_slot_opt = (0..n_pet_slots)
        .map(|k| pet_slots[k])
        .find(|&si| (a.skill_slots[si].flags & SSLOT_FL_USABLE) != 0 && !a.is_live_slot_idx_root_unusable(si));
    let has_usable_pet_slot = if (a.flags2 & FL2_LIVE_SKILLS) != 0 {
        pet_slot_opt.is_some()
    } else {
        true
    };
    let can_pet_flag = (a.flags2 & FL2_HAS_UNLEASH_PET) != 0
        || (a.is_chief() && (a.skills & SK_UNLEASH_LICH) != 0 && b.lich_deployed == 0);
    let (pet_ap_c, pet_fat_c) = match pet_slot_opt {
        Some(si) => a.slot_ap_fat_by_idx(si),
        None => a.slot_ap_fat(SSID_UNLEASH_PET, 3, 0),
    };
    if a.is_airborne()
        || !can_pet_flag
        || !has_usable_pet_slot
        || b.n_actors >= MAX_ACTORS
        || a.ap < pet_ap_c
        || !a.can_afford_skill_fat(pet_fat_c)
    {
        return;
    }

    // Distinguish Pale Sovereign Lich King (allowed early opening deployment) from Wardogs & regular pets.
    let is_lich = (a.pet_profile.pflags & PFLAG_LICH) != 0
        || (a.is_chief() && (a.skills & SK_UNLEASH_LICH) != 0 && b.lich_deployed == 0);

    let mut n_active_foes = 0usize;
    let mut n_fleeing_foes = 0usize;
    let mut has_urgent_spirit_or_zerker = false;
    let mut has_exposed_caster_7 = false;
    for &fi in foes {
        let e = &b.actors[fi];
        if !e.alive() || e.tile < 0 {
            continue;
        }
        if e.morale == MORALE_FLEEING {
            n_fleeing_foes += 1;
        } else {
            n_active_foes += 1;
            let df = b.map.tile_dist(a.tile, e.tile);
            if df <= 2 && ((e.effects & EFF_GHOST_RACIAL) != 0 || ((e.effects & EFF_BERSERKER_RAGE) != 0 && e.is_turn_done == 0)) {
                has_urgent_spirit_or_zerker = true;
            }
            if df <= 7
                && ((e.flags & FL_HVT_CASTER) != 0 || (e.effects & EFF_CHAMPION) != 0 && e.is_ranged())
                && zoc_count_at(b, e.tile, e.side) == 0
            {
                has_exposed_caster_7 = true;
            }
        }
    }

    let mut engaged_allies_pre = 0usize;
    let mut threatened_backliner_near = false;
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if !al.alive() || al.non_combatant() || al.side != a.side || al.tile < 0 {
            continue;
        }
        let az = zoc_count_at(b, al.tile, a.side);
        if az > 0 {
            engaged_allies_pre += 1;
            if j != uid
                && b.map.tile_dist(a.tile, al.tile) <= 2
                && (al.is_ranged() || al.is_chief() || (!al.has_shield() && al.effective_mdef(0) <= 12))
            {
                threatened_backliner_near = true;
            }
        }
    }

    let emergency_window = my_zoc >= 3
        || (!a.has_shield() && my_zoc >= 2)
        || (my_zoc >= 1 && a.hp_pct() <= 0.50)
        || threatened_backliner_near
        || has_urgent_spirit_or_zerker;
    let surround_window = b.round >= 2
        && my_zoc >= 1
        && engaged_allies_pre >= 1
        && !(n_active_foes >= 8 && b.round <= 4)
        && ((a.ap - pet_ap_c) >= i16::from(a.pri_ap) || b.round >= 3);
    let overwhelming_mopup = super::is_overwhelming_endgame_mopup(b, a.side, foes, n_active_foes);
    let cleanup_window = overwhelming_mopup
        || (n_fleeing_foes >= 2 && n_fleeing_foes >= n_active_foes)
        || (b.round >= 5 && n_active_foes <= 5 && engaged_allies_pre >= 1)
        || (b.round >= 6 && has_exposed_caster_7);

    let engage_window = if is_lich {
        b.round <= 2 || min_foe_d_pre <= 11 || my_zoc >= 1
    } else {
        // Strictly remove unconditional `|| is_wide_enum` bypass for non-Lich pets to prevent R1/R2 dog feeding.
        emergency_window || surround_window || cleanup_window
    };
    if !engage_window {
        return;
    }

    let my_lvl = b.map.levels[a.tile as usize];
    let is_undead_pet = (a.pet_profile.pflags & PFLAG_UNDEAD) != 0 || is_lich;
    let mut best_pt: Option<(f32, i16)> = None;
    for d in 0..6 {
        let nb = b.map.neighbors[a.tile as usize][d];
        if nb < 0 || (nb as usize) >= b.map.n_tiles {
            continue;
        }
        let nbu = nb as usize;
        if b.occ_actor[nbu] >= 0
            || b.map.static_blocked[nbu] != 0
            || (b.map.levels[nbu] - my_lvl).abs() > 1
            || !b.is_root_skill_tile_ok(uid, SSID_UNLEASH_PET, nb)
        {
            continue;
        }
        // Reject fire/miasma death traps for non-emergency living pets.
        if !emergency_window && !is_lich {
            if b.fire_tile_turns[nbu] > 0 {
                continue;
            }
            if !is_undead_pet && b.miasma.iter().any(|&(mt, rem, _)| mt == nb && rem > 0) {
                continue;
            }
        }

        let nb_lvl = b.map.levels[nbu];
        let mut md = 99i32;
        let mut adj_foes = 0i32;
        let mut adj_dang = 0i32;
        for &fi in foes {
            let fe = &b.actors[fi];
            if !fe.alive() || fe.tile < 0 {
                continue;
            }
            let df = b.map.tile_dist(nb, fe.tile);
            md = md.min(df);
            if df == 1 && (nb_lvl - b.map.levels[fe.tile as usize]).abs() <= 1 {
                adj_foes += 1;
                if fe.morale != MORALE_FLEEING && !fe.is_stunned() && fe.disarm_turns == 0 && !fe.is_ranged() {
                    adj_dang += 1;
                }
            }
        }
        // Non-emergency windows forbid dropping non-Lich pets into >= 3 active melee enemy meatgrinders.
        if !is_lich && !emergency_window && adj_dang >= 3 {
            continue;
        }
        // Pure surround window requires real flanking contact (`adj_foes >= 1`) unless screening a threatened squishy.
        let mut adj_allies = 0i32;
        let mut screens_backliner = false;
        for dir2 in 0..6 {
            let nb2 = b.map.neighbors[nbu][dir2];
            if nb2 >= 0 && b.occ_actor[nb2 as usize] >= 0 {
                let au = b.occ_actor[nb2 as usize] as usize;
                if au < b.n_actors && b.actors[au].alive() && b.actors[au].side == a.side {
                    adj_allies += 1;
                    if au != uid
                        && (b.actors[au].is_ranged() || b.actors[au].is_chief() || !b.actors[au].has_shield())
                        && zoc_count_at(b, b.actors[au].tile, a.side) > 0
                    {
                        screens_backliner = true;
                    }
                }
            }
        }
        if !is_lich && !emergency_window && !cleanup_window && adj_foes == 0 && !screens_backliner {
            continue;
        }

        let mut sc = if is_lich {
            40.0 - (md as f32) * 5.0 + (adj_allies.min(3) as f32) * 4.0
        } else {
            let mut s = 20.0 - (md as f32) * 3.0;
            if adj_foes >= 1 {
                s += 40.0;
            }
            if screens_backliner {
                s += 28.0;
            }
            s += (adj_allies.min(3) as f32) * 6.0;
            if adj_dang == 2 {
                s -= 8.0;
            }
            if b.map.bad_terrain[nbu] != 0 {
                s -= 8.0;
            }
            s
        };
        if nb_lvl > my_lvl {
            sc += 4.0;
        }
        if best_pt.map_or(true, |(bs, _)| sc > bs) {
            best_pt = Some((sc, nb));
        }
    }
    if let Some((_, pt)) = best_pt {
        let prio = a.pet_profile.combat_power_prio();
        push_cand_dedup(
            alts,
            CandidateAction::with_slot(UNLEASH_PET_KIND, pet_slot_opt.map_or(-1, |i| i as i8), pt, -1, prio),
        );
    }
}

/// #126: Undead Curse (`mod_undead_curse`) active skill candidates (`UC_*_KIND` 97..=104).
/// Paid-summon ban: `UC_SUMMON_MINION_KIND` (consumable bag item) is never auto-emitted, and
/// `UC_RAISE_DEAD_KIND` is only auto-emitted when `fat_c == 0`.
pub(super) fn add_uc_actions(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
) {
    let CandidateContext {
        b,
        uid,
        a,
        side,
        my_zoc,
        foes,
        min_foe_d_pre,
        is_wide_enum,
        is_unpruned_audit,
        ..
    } = *ctx;
    let tgt_cap = if is_wide_enum { usize::MAX } else { 2 };
    let tile_cap = if is_unpruned_audit { usize::MAX } else if is_wide_enum { 6 } else { 2 };

    // (101) `actives.uc_necrosavant_bite`: 0 physical damage, dual Resolve subjugation check.
    if let Some(si) = a.find_skill_slot_idx(SSID_UC_NECROSAVANT_BITE) {
        if !a.is_live_slot_idx_root_unusable(si) {
            let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
            let (rmin, rmax) = a.slot_range_by_idx(si, 1, 1);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, Some(si), SSID_UC_NECROSAVANT_BITE, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if e.is_undead() || (e.effects & EFF_CHARMED) != 0 || e.morale == MORALE_IGNORE {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    {
                        let brav_vuln = (100.0 - (e.effective_bravery() as f32).clamp(0.0, 100.0)) * 0.8;
                        let elite_b = if e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 { 25.0 } else { 0.0 };
                        let sc = enemy_threat_score(e) + brav_vuln + elite_b;
                        items.push((sc, fi as i16));
                    }
                }
                push_top_targets_slot(
                    alts,
                    &mut items,
                    tgt_cap,
                    UC_NECROSAVANT_BITE_KIND,
                    si as i8,
                    a.tile,
                    93,
                    5,
                );
            }
        }
    }

    // (97) `actives.uc_blood_flight`: ZoC-ignoring teleport `1..=max_r` to empty tile.
    if !a.is_rooted() && !a.is_stunned() {
        if let Some(si) = a.find_skill_slot_idx(SSID_UC_BLOOD_FLIGHT) {
            if !a.is_live_slot_idx_root_unusable(si) {
                let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
                let def_max_r = 2 + if (a.uc_perks & UCPERK_CHILD_OF_NIGHT) != 0
                    && a.body_arm_max == 0
                    && a.head_arm_max == 0
                {
                    1
                } else {
                    0
                };
                let (rmin, rmax) = a.slot_range_by_idx(si, 1, def_max_r);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    let cur_in_fire = (a.effects2 & EFF2_IMM_FIRE) == 0
                        && a.tile >= 0
                        && (a.tile as usize) < b.map.n_tiles
                        && b.fire_tile_turns[a.tile as usize] > 0;
                    let mut bf_items: Vec<(f32, i16)> = Vec::new();
                    for tu in 0..b.map.n_tiles {
                        let t = tu as i16;
                        if t == a.tile || b.occ_actor[tu] >= 0 || b.map.static_blocked[tu] != 0 {
                            continue;
                        }
                        let d = b.map.tile_dist(a.tile, t);
                        if d < rmin || d > rmax || !b.is_root_skill_tile_ok(uid, SSID_UC_BLOOD_FLIGHT, t) {
                            continue;
                        }
                        let dst_in_fire = (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[tu] > 0;
                        if dst_in_fire && !is_wide_enum {
                            continue;
                        }
                        let dst_zoc = zoc_count_at(b, t, side);
                        let mut allies_near_dst = 0i32;
                        if rmax >= 4 {
                            for oi in 0..b.n_actors {
                                if oi == uid {
                                    continue;
                                }
                                let o = &b.actors[oi];
                                if o.alive()
                                    && !o.non_combatant()
                                    && o.side == side
                                    && o.tile >= 0
                                    && b.map.tile_dist(t, o.tile) <= 3
                                {
                                    allies_near_dst += 1;
                                }
                            }
                            // Prevent R1 solo 6-hex Darkflight suicide dives ahead of the company into enemy ZoC.
                            if !is_unpruned_audit
                                && dst_zoc >= 1
                                && allies_near_dst == 0
                                && b.round <= 1
                                && !cur_in_fire
                            {
                                continue;
                            }
                        }
                        let mut dst_min_foe_d = 99i32;
                        let mut adj_hvt = false;
                        for &fi in foes {
                            let fe = &b.actors[fi];
                            let df = b.map.tile_dist(t, fe.tile);
                            if df < dst_min_foe_d {
                                dst_min_foe_d = df;
                            }
                            if df == 1 && (fe.is_ranged() || (fe.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0) {
                                adj_hvt = true;
                            }
                        }
                        let mut sc = (b.map.levels[tu] as f32) * 4.0;
                        if cur_in_fire && !dst_in_fire {
                            sc += 36.0;
                        } else if dst_in_fire {
                            sc -= 40.0;
                        }
                        if a.hp_pct() < 0.45 && my_zoc >= 1 && dst_zoc == 0 {
                            sc += 28.0;
                        } else if my_zoc >= 2 && dst_zoc <= 1 {
                            sc += 18.0;
                        }
                        if dst_min_foe_d < min_foe_d_pre {
                            sc += ((min_foe_d_pre - dst_min_foe_d) as f32) * 10.0;
                        }
                        if adj_hvt {
                            sc += 22.0;
                        }
                        if rmax >= 4 && dst_zoc >= 2 && allies_near_dst == 0 {
                            sc -= 22.0 * (dst_zoc as f32);
                        }
                        if sc > 0.0 || is_wide_enum {
                            bf_items.push((sc, t));
                        }
                    }
                    push_top_tiles_slot(
                        alts,
                        &mut bf_items,
                        tile_cap,
                        UC_BLOOD_FLIGHT_KIND,
                        si as i8,
                        90,
                        5,
                    );
                }
            }
        }
    }

    // (98) `actives.uc_consume_life`: untargeted self buff setting `EFF2_UC_CONSUME_PENDING`.
    if (a.effects2 & (EFF2_UC_CONSUME_PENDING | EFF2_UC_CONSUME_PRIMED)) == 0 {
        if let Some(si) = a.find_skill_slot_idx(SSID_UC_CONSUME_LIFE) {
            if !a.is_live_slot_idx_root_unusable(si) {
                let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
                if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    push_cand_dedup(
                        alts,
                        CandidateAction::with_slot(UC_CONSUME_LIFE_KIND, si as i8, a.tile, -1, 78),
                    );
                }
            }
        }
    }

    // (99) `actives.uc_funeral_shrouds`: untargeted stance toggle (free to turn off; unarmored to turn on).
    if let Some(si) = a.find_skill_slot_idx(SSID_UC_FUNERAL_SHROUDS) {
        if !a.is_live_slot_idx_root_unusable(si) {
            let active = (a.effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0;
            if active {
                push_cand_dedup(
                    alts,
                    CandidateAction::with_slot(UC_FUNERAL_SHROUDS_KIND, si as i8, a.tile, -1, 62),
                );
            } else {
                let sl = a.skill_slots[si];
                let unarmored_ok = if a.armor_weight >= 0 {
                    a.armor_weight == 0
                } else if (sl.flags & (SSLOT_FL_LIVE_CHECKED | SSLOT_FL_USABLE))
                    == (SSLOT_FL_LIVE_CHECKED | SSLOT_FL_USABLE)
                {
                    true
                } else {
                    a.body_arm_max == 0 && a.head_arm_max == 0
                };
                let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
                if unarmored_ok && a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                    let prio = if a.fat > 0 { 82 } else { 62 };
                    push_cand_dedup(
                        alts,
                        CandidateAction::with_slot(UC_FUNERAL_SHROUDS_KIND, si as i8, a.tile, -1, prio),
                    );
                }
            }
        }
    }

    // (100) `actives.uc_infect_corpse`: adjacent empty corpse tile -> miasma / corpse infection.
    if let Some(si) = a.find_skill_slot_idx(SSID_UC_INFECT_CORPSE) {
        if !a.is_live_slot_idx_root_unusable(si) {
            let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
            let (rmin, rmax) = a.slot_range_by_idx(si, 1, 1);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let mut ic_items: Vec<(f32, i16)> = Vec::new();
                for ctu in 0..b.map.n_tiles {
                    if b.occ_actor[ctu] >= 0 || (b.corpse_tile[ctu] & CORPSE_PRESENT) == 0 {
                        continue;
                    }
                    let ct = ctu as i16;
                    let d = b.map.tile_dist(a.tile, ct);
                    if d < rmin || d > rmax || !b.is_root_skill_tile_ok(uid, SSID_UC_INFECT_CORPSE, ct) {
                        continue;
                    }
                    if b.uc_infections.iter().any(|&(tile, _)| tile == ct) { continue; }
                    let mut near_foes = 0i32;
                    for &fi in foes {
                        if b.map.tile_dist(ct, b.actors[fi].tile) <= 1 {
                            near_foes += 1;
                        }
                    }
                    let sc = (near_foes as f32) * 20.0
                        + if (b.corpse_tile[ctu] & CORPSE_SELF_RES) != 0 { 15.0 } else { 0.0 }
                        + 5.0;
                    ic_items.push((sc, ct));
                }
                push_top_tiles_slot(
                    alts,
                    &mut ic_items,
                    tile_cap,
                    UC_INFECT_CORPSE_KIND,
                    si as i8,
                    80,
                    5,
                );
            }
        }
    }

    // (104) `actives.uc_wave_of_terror`: untargeted adjacent living morale check.
    // Only emit if `foes_hit > 0` and either `allies_hit == 0` or `UCPERK_ROT_RESTRAINT` protects allies.
    if let Some(si) = a.find_skill_slot_idx(SSID_UC_WAVE_OF_TERROR) {
        if !a.is_live_slot_idx_root_unusable(si) {
            let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let mut foes_hit = 0i32;
                let mut allies_hit = 0i32;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let tu = b.occ_actor[nb as usize] as usize;
                        let t = &b.actors[tu];
                        if t.alive() && !t.non_combatant() && !t.is_undead() && t.morale != MORALE_IGNORE {
                            if t.side != side {
                                foes_hit += 1;
                            } else {
                                allies_hit += 1;
                            }
                        }
                    }
                }
                if foes_hit > 0 && (allies_hit == 0 || (a.uc_perks & UCPERK_ROT_RESTRAINT) != 0) {
                    let prio = 86 + (foes_hit.min(3) as i16) * 3;
                    push_cand_dedup(
                        alts,
                        CandidateAction::with_slot(UC_WAVE_OF_TERROR_KIND, si as i8, a.tile, -1, prio),
                    );
                }
            }
        }
    }

    // (102) `actives.uc_raise_dead`: strictly enforce paid-summon ban — auto-emit ONLY when `fat_c == 0`.
    if b.n_actors < MAX_ACTORS {
        if let Some(si) = a.find_skill_slot_idx(SSID_UC_RAISE_DEAD) {
            if !a.is_live_slot_idx_root_unusable(si) {
                let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
                let (rmin, rmax) = a.slot_range_by_idx(si, 1, 1);
                if fat_c == 0 && a.ap >= ap_c && a.can_add_uc_minion() && !a.has_shield() {
                    let mut rd_items: Vec<(f32, i16)> = Vec::new();
                    for ctu in 0..b.map.n_tiles {
                        let cf = b.corpse_tile[ctu];
                        if b.occ_actor[ctu] >= 0
                            || (cf & CORPSE_PRESENT) == 0
                            || (cf & CORPSE_GUARD) != 0
                            || (b.corpse_raise_info(ctu).0 & CORPSE_RFLAG_UNRAISABLE) != 0
                        {
                            continue;
                        }
                        let ct = ctu as i16;
                        let d = b.map.tile_dist(a.tile, ct);
                        if d < rmin || d > rmax || !b.is_root_skill_tile_ok(uid, SSID_UC_RAISE_DEAD, ct) {
                            continue;
                        }
                        let sc = (b.corpse_max_hp[ctu] as f32)
                            + (b.corpse_armor[ctu] as f32) * 0.5
                            + if (cf & CORPSE_SELF_RES) != 0 { 60.0 } else { 0.0 };
                        rd_items.push((sc, ct));
                    }
                    push_top_tiles_slot(
                        alts,
                        &mut rd_items,
                        tile_cap,
                        UC_RAISE_DEAD_KIND,
                        si as i8,
                        88,
                        6,
                    );
                }
            }
        }
    }

    // (103) `actives.uc_summon_minion` (consumable bone-sack item): intentionally NEVER auto-emitted.
}
