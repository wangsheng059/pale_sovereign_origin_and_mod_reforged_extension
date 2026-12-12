//! Tactical utility, ally support and consumables.

use super::*;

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
    // (62) `rf_hook_shield`: Gen 88 (#40) r=1..2, reject hooked & linked shieldwall
    if (a.tac_abil_mask & TAC_HOOK_SHIELD) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_HOOK_SHIELD) {
        let (hs_ap, hs_fat) = a.slot_ap_fat(SSID_HOOK_SHIELD, 3, 25);
        let (hs_rmin, hs_rmax) = a.slot_range(SSID_HOOK_SHIELD, 1, (a.pri_max_r as i32).clamp(1, 2));
        if a.ap >= hs_ap && (!a.uses_fatigue() || a.fat + hs_fat <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, None, SSID_HOOK_SHIELD, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if e.has_shield()
                    && (e.effects & EFF_HOOKED_SHIELD) == 0
                    && !has_linked_shieldwall(b, fi)
                    && d >= hs_rmin
                    && d <= hs_rmax
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    let s = (e.sh_mdef as f32) * 2.5 + if (e.effects & EFF_SHIELDWALL) != 0 { 45.0 } else { 15.0 } + enemy_threat_score(e) * 0.35;
                    items.push((s, fi as i16));
                }
            }
            push_top_targets(alts, &mut items, tgt_cap, HOOK_SHIELD_KIND, a.tile, 89, 8);
        }
    }
    // (63) Player `line_breaker` / `rf_line_breaker` / `rf_line_breaker_onslaught` (Gen 88 #26: `PERK2_ONSLAUGHT_TEMP_LB`)
    if ((a.flags2 & FL2_HAS_LINE_BREAKER) != 0 || (a.perks2 & PERK2_ONSLAUGHT_TEMP_LB) != 0) && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_LINE_BREAKER) {
        let (lb_ap, lb_fat) = a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30);
        if a.ap >= lb_ap && (!a.uses_fatigue() || a.fat + lb_fat <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            let mut wide_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, None, SSID_LINE_BREAKER, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                if b.map.tile_dist(a.tile, e.tile) == 1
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
            push_top_targets(alts, &mut items, tgt_cap, LINE_BREAKER_KIND, a.tile, 88, 8);
            if is_wide_enum && !wide_items.is_empty() {
                push_top_targets(alts, &mut wide_items, usize::MAX, LINE_BREAKER_KIND, a.tile, 38, 2);
            }
        }
    }
    // (64) `rf_swordmaster_tackle`
    if (a.tac_abil_mask & TAC_SM_TACKLE) != 0 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_SM_TACKLE) {
        let (tc_ap, tc_fat) = a.slot_ap_fat(SSID_SM_TACKLE, 6, 15);
        if a.ap >= tc_ap && (!a.uses_fatigue() || a.fat + tc_fat <= a.fat_max) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, None, SSID_SM_TACKLE, fi) {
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
            push_top_targets(alts, &mut items, tgt_cap, SM_TACKLE_KIND, a.tile, 91, 8);
        }
    }
    // (65) Swordmaster Stances (`half_swording`, `reverse_grip`, `meisterhau`)
    if (a.tac_abil_mask & (TAC_SM_STANCE_HS | TAC_SM_STANCE_RG | TAC_SM_STANCE_MH)) != 0 {
        if (a.tac_abil_mask & TAC_SM_STANCE_HS) != 0
            && a.sm_stance != SM_STANCE_HALF_SWORD as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_HS)
        {
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_HS, 3, 1);
            if a.ap >= st_ap && (!a.uses_fatigue() || a.fat + st_fat <= a.fat_max) {
                let has_heavy = a.ap >= st_ap + 4 && foes.iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) <= 2 && b.actors[fi].body_arm >= 160);
                if has_heavy {
                    push_cand_dedup(alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_HALF_SWORD, target_uid: -1, prio_q: 84 });
                } else if is_wide_enum {
                    push_cand_dedup(alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_HALF_SWORD, target_uid: -1, prio_q: 34 });
                }
            }
        }
        if (a.tac_abil_mask & TAC_SM_STANCE_RG) != 0
            && a.sm_stance != SM_STANCE_REVERSE_GRIP as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_RG)
        {
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_RG, 3, 1);
            if a.ap >= st_ap && (!a.uses_fatigue() || a.fat + st_fat <= a.fat_max) {
                let has_stun_t = a.ap >= st_ap + 4 && foes.iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) <= 2 && (b.actors[fi].flags & FL_IMM_STUN) == 0 && (b.actors[fi].flags & FL_HVT_ELITE) != 0);
                if has_stun_t {
                    push_cand_dedup(alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_REVERSE_GRIP, target_uid: -1, prio_q: 83 });
                } else if is_wide_enum {
                    push_cand_dedup(alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_REVERSE_GRIP, target_uid: -1, prio_q: 34 });
                }
            }
        }
        if (a.tac_abil_mask & TAC_SM_STANCE_MH) != 0
            && a.sm_stance != SM_STANCE_MEISTERHAU as u8
            && !a.is_live_slot_root_unusable(SSID_SM_STANCE_MH)
        {
            let (st_ap, st_fat) = a.slot_ap_fat(SSID_SM_STANCE_MH, 3, 1);
            if a.ap >= st_ap && (!a.uses_fatigue() || a.fat + st_fat <= a.fat_max) {
                if min_foe_d_pre <= 3 {
                    push_cand_dedup(alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_MEISTERHAU, target_uid: -1, prio_q: 83 });
                } else if is_wide_enum {
                    push_cand_dedup(alts, CandidateAction { kind: SM_STANCE_KIND, dest_tile: SM_STANCE_MEISTERHAU, target_uid: -1, prio_q: 34 });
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
                let (s_ap, s_fat) = a.slot_ap_fat(seal_ssid, 0, 0);
                let (s_rmin, s_rmax) = a.slot_range(seal_ssid, 1, 8);
                if a.ap < s_ap || (a.uses_fatigue() && a.fat + s_fat > a.fat_max) {
                    continue;
                }
                let mut best_seal: Option<(f32, i16)> = None;
                for au in 0..b.n_actors {
                    if au == uid { continue; }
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
                    push_cand_dedup(alts, CandidateAction { kind: OFFICER_CMD_KIND, dest_tile: sub_s, target_uid: au, prio_q: 97 });
                }
            }
        }
        if (a.tac_abil_mask & TAC_RF_COMMAND) != 0 && !a.is_live_slot_root_unusable(SSID_RF_COMMAND) {
            let (c_ap, c_fat) = a.slot_ap_fat(SSID_RF_COMMAND, 5, 20);
            let (c_rmin, c_rmax) = a.slot_range(SSID_RF_COMMAND, 1, 3);
            if a.ap >= c_ap && (!a.uses_fatigue() || a.fat + c_fat <= a.fat_max) {
                let mut cmd_items: Vec<(f32, i16)> = Vec::new();
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, None, SSID_RF_COMMAND, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_summon() && al.is_turn_done == 0
                        && !al.is_stunned() && al.morale != MORALE_FLEEING && (al.effects & EFF_RF_COMMANDED) == 0
                        && al.tile >= 0 && (c_rmin..=c_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        let sc = (al.dmg_max as f32) + if zoc_count_at(b, al.tile, side) >= 1 { 35.0 } else { 0.0 } + if al.is_2h() { 25.0 } else { 0.0 };
                        cmd_items.push((sc, au as i16));
                    }
                }
                push_top_targets(alts, &mut cmd_items, if is_wide_enum { usize::MAX } else { 1 }, OFFICER_CMD_KIND, OFF_SUB_COMMAND, 89, 8);
            }
        }
        if (a.tac_abil_mask & TAC_RF_ENCOURAGE) != 0
            && (a.effects & EFF_ENCOURAGE_SPENT) == 0
            && !a.is_live_slot_root_unusable(SSID_RF_ENCOURAGE)
        {
            let (e_ap, e_fat) = a.slot_ap_fat(SSID_RF_ENCOURAGE, 4, 15);
            let (e_rmin, e_rmax) = a.slot_range(SSID_RF_ENCOURAGE, 1, 2);
            if a.ap >= e_ap && (!a.uses_fatigue() || a.fat + e_fat <= a.fat_max) {
                let mut enc_items: Vec<(f32, i16)> = Vec::new();
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, None, SSID_RF_ENCOURAGE, au) { continue; }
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
                push_top_targets(alts, &mut enc_items, if is_wide_enum { usize::MAX } else { 1 }, OFFICER_CMD_KIND, OFF_SUB_ENCOURAGE, 92, 8);
            }
        }
        if (a.tac_abil_mask & TAC_BGP_DISCERNING) != 0
            && !a.is_live_slot_root_unusable(SSID_BGP_DISCERNING)
            && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || a.discerning_uses_left > 0)
        {
            let (d_ap, d_fat) = a.slot_ap_fat(SSID_BGP_DISCERNING, 3, 8);
            let (d_rmin, d_rmax) = a.slot_range(SSID_BGP_DISCERNING, 1, 4);
            if a.ap >= d_ap && (!a.uses_fatigue() || a.fat + d_fat <= a.fat_max) {
                let mut dis_items: Vec<(f32, i16)> = Vec::new();
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, None, SSID_BGP_DISCERNING, au) { continue; }
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && !al.is_summon() && (al.flags & FL_BEAST) == 0
                        && (al.effects & EFF_BGP_VESSEL) == 0
                        && al.tile >= 0 && (d_rmin..=d_rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        let sc = (al.dmg_max as f32) + if al.is_2h() { 25.0 } else { 15.0 };
                        dis_items.push((sc, au as i16));
                    }
                }
                push_top_targets(alts, &mut dis_items, if is_wide_enum { usize::MAX } else { 1 }, OFFICER_CMD_KIND, OFF_SUB_BGP_DISCERNING, 86, 8);
            }
        }
    }
    // (67) Company-wide Orders / Cries (`rf_blitzkrieg`, `rf_onslaught`, `bgp_hunting_hour`, `voice_of_davkul`, `sb_miracle_skill`)
    if (a.tac_abil_mask & TAC_RF_BLITZKRIEG) != 0 && !a.is_live_slot_root_unusable(SSID_RF_BLITZKRIEG) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_RF_BLITZKRIEG, 7, 30);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) && min_foe_d_pre <= 5 {
            push_cand_dedup(alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_BLITZKRIEG, target_uid: -1, prio_q: 90 });
        }
    }
    if (a.tac_abil_mask & TAC_RF_ONSLAUGHT) != 0 && !a.is_live_slot_root_unusable(SSID_RF_ONSLAUGHT) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_RF_ONSLAUGHT, 7, 30);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) && (engaged_allies_pre >= 2 || min_foe_d_pre <= 3) {
            push_cand_dedup(alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_ONSLAUGHT, target_uid: -1, prio_q: 91 });
        }
    }
    if (a.tac_abil_mask & TAC_BGP_HUNTING_HOUR) != 0 && !a.is_live_slot_root_unusable(SSID_BGP_HUNTING_HOUR) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_BGP_HUNTING_HOUR, 4, 25);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) && (engaged_allies_pre >= 1 || a.fat >= a.fat_max / 2) {
            push_cand_dedup(alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_HUNTING_HOUR, target_uid: -1, prio_q: 92 });
        }
    }
    if (a.tac_abil_mask & TAC_VOICE_DAVKUL) != 0 && !a.is_live_slot_root_unusable(SSID_VOICE_DAVKUL) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_VOICE_DAVKUL, 5, 15);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) {
            let fatigued_n = (0..b.n_actors).filter(|&j| b.actors[j].alive() && b.actors[j].side == side && b.actors[j].tile >= 0 && b.map.tile_dist(a.tile, b.actors[j].tile) <= 4 && b.actors[j].fat >= 40).count();
            if fatigued_n >= 2 {
                push_cand_dedup(alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_VOICE_DAVKUL, target_uid: -1, prio_q: 87 });
            }
        }
    }
    if (a.tac_abil_mask & TAC_SB_MIRACLE) != 0 && !a.is_live_slot_root_unusable(SSID_SB_MIRACLE) {
        let (o_ap, o_fat) = a.slot_ap_fat(SSID_SB_MIRACLE, 4, 15);
        if a.ap >= o_ap && (!a.uses_fatigue() || a.fat + o_fat <= a.fat_max) {
            let needy_n = (0..b.n_actors).filter(|&j| {
                let al = &b.actors[j];
                al.alive() && al.side == side && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= 2 && (al.hp < al.hp_max || al.fat >= 25)
            }).count();
            if needy_n >= 2 {
                push_cand_dedup(alts, CandidateAction { kind: COMPANY_ORDER_KIND, dest_tile: ORD_SUB_SB_MIRACLE, target_uid: -1, prio_q: 92 });
            }
        }
    }
    // (68) Self Tactical Buffs / Consumables / Adjust Dented Armor
    if (a.tac_abil_mask & TAC_BETWEEN_EYES) != 0 && (a.effects & EFF_BETWEEN_THE_EYES) == 0 && !a.is_live_slot_root_unusable(SSID_BETWEEN_EYES) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_BETWEEN_EYES, 2, 10);
        if a.ap >= b_ap + (a.pri_ap as i16).max(4) && my_zoc >= 1 && (!a.uses_fatigue() || a.fat + b_fat + 15 <= a.fat_max) {
            push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_BETWEEN_EYES, target_uid: -1, prio_q: 86 });
        }
    }
    if (a.tac_abil_mask & TAC_CHEAP_TRICK) != 0 && (a.effects & EFF_CHEAP_TRICK) == 0 && a.cheap_trick_spent == 0 && !a.is_live_slot_root_unusable(SSID_CHEAP_TRICK) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_CHEAP_TRICK, 0, 10);
        if my_zoc >= 1 && a.ap >= b_ap + (a.pri_ap as i16).max(4) && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            let low_hp_adj = foes.iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 && b.actors[fi].hp <= 22);
            if low_hp_adj {
                push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_CHEAP_TRICK, target_uid: -1, prio_q: 87 });
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_SPRINT) != 0 && (a.effects & EFF_SPRINT) == 0 && !a.is_live_slot_root_unusable(SSID_RF_SPRINT) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_SPRINT, 0, 10);
        if my_zoc == 0 && !a.is_rooted() && a.ap >= b_ap + 6 && min_foe_d_pre >= 4 && (!a.uses_fatigue() || a.fat + b_fat + 15 <= a.fat_max) {
            push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_SPRINT, target_uid: -1, prio_q: 82 });
        }
    }
    // Gen 88 (A5): Targeted Taunt (r=1..3, |dL|<=4, rejects already-taunted; Reforged adjacent -20%*Resolve defense strip).
    if (a.tac_abil_mask & TAC_TAUNT) != 0 && !a.is_live_slot_root_unusable(SSID_TAUNT) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_TAUNT, 4, 15);
        let (t_rmin, t_rmax) = a.slot_range(SSID_TAUNT, 1, 3);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            let mut t_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, None, SSID_TAUNT, fi) {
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
            push_top_targets(alts, &mut t_items, if is_wide_enum { usize::MAX } else { 3 }, TACTICAL_BUFF_KIND, BUFF_SUB_TAUNT, 85, 4);
        }
    }
    // Gen 88 (#65): Bestial Vigor (0 AP / 0 Fat, 1/battle, halves current fatigue & grants +3 AP / +3 dynamic_ap_max).
    if (a.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0
        && a.bestial_vigor_spent == 0
        && (a.effects2 & EFF2_BESTIAL_VIGOR) == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BESTIAL_VIGOR)
    {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_BESTIAL_VIGOR, 0, 0);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            push_cand_dedup(
                alts,
                CandidateAction {
                    kind: TACTICAL_BUFF_KIND,
                    dest_tile: BUFF_SUB_BESTIAL_VIGOR,
                    target_uid: -1,
                    prio_q: 93,
                },
            );
        }
    }
    if (a.tac_abil_mask & TAC_FALCON) != 0 && !a.is_live_slot_root_unusable(SSID_FALCON) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_FALCON, 3, 15);
        if b.round <= 2 && my_zoc == 0 && a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_FALCON, target_uid: -1, prio_q: 85 });
        }
    }
    if (a.tac_abil_mask & TAC_MUSHROOMS) != 0 && (a.effects & EFF_MUSHROOMS) == 0 && !a.is_live_slot_root_unusable(SSID_MUSHROOMS) {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_MUSHROOMS, 3, 5);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) && min_foe_d_pre <= 5 {
            push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_MUSHROOMS, target_uid: -1, prio_q: 85 });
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
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_ANTIDOTE, 3, 5);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_ANTIDOTE, target_uid: -1, prio_q: 93 });
        }
    }
    if (a.tac_abil_mask & TAC_ADJUST_ARMOR) != 0
        && (a.effects & EFF_DENTED_ARMOR) != 0
        && my_zoc == 0
        && !a.is_live_slot_root_unusable(SSID_ADJUST_ARMOR)
    {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_ADJUST_ARMOR, 7, 30);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) {
            push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_ADJUST_ARMOR, target_uid: -1, prio_q: 88 });
        }
    }
    if (a.tac_abil_mask & TAC_RF_BEARDED_BLADE) != 0
        && (a.effects2 & EFF2_BEARDED_BLADE) == 0
        && a.disarm_turns == 0
        && !a.is_live_slot_root_unusable(SSID_RF_BEARDED_BLADE)
    {
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_BEARDED_BLADE, 3, 15);
        if a.ap >= b_ap
            && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max)
            && (my_zoc >= 1
                || foes.iter().any(|&fi| {
                    let e = &b.actors[fi];
                    !e.is_ranged() && e.pri_is_wep != 0 && b.map.tile_dist(a.tile, e.tile) <= 2
                }))
        {
            push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_BEARDED_BLADE, target_uid: -1, prio_q: 86 });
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
        let (b_ap, b_fat) = a.slot_ap_fat(SSID_RF_FOLLOW_UP, 4, 30);
        if a.ap >= b_ap && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max) && min_foe_d_pre <= 3 {
            push_cand_dedup(alts, CandidateAction { kind: TACTICAL_BUFF_KIND, dest_tile: BUFF_SUB_FOLLOW_UP, target_uid: -1, prio_q: 87 });
        }
    }
    // (69) Ally Rescue & Heals (`break_ally_free`, `wake_ally`, `bandage_ally`, `adjust_dented_armor_ally`, `sb_heal_skill`, `pale_marrow_paste`)
    {
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
            if (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() > 1 { continue; }
            let au = b.occ_actor[nb as usize] as usize;
            let al = &b.actors[au];
            if !al.alive() || al.side != side || al.non_combatant() { continue; }
            let (wk_ap, wk_fat) = a.slot_ap_fat(SSID_WAKE_ALLY, 4, 10);
            let (bf_ap, bf_fat) = a.slot_ap_fat(SSID_BREAK_ALLY_FREE, 4, 15);
            let (bd_ap, bd_fat) = a.slot_ap_fat(SSID_BANDAGE_ALLY, 4, 10);
            let (ad_ap, ad_fat) = a.slot_ap_fat(SSID_ADJUST_ARMOR_ALLY, 7, 20);
            let (mp_ap, mp_fat) = a.slot_ap_fat(SSID_MARROW_PASTE, 4, 10);
            if al.is_sleeping() && a.ap >= wk_ap && !a.is_live_slot_root_unusable(SSID_WAKE_ALLY) && (!a.uses_fatigue() || a.fat + wk_fat <= a.fat_max) {
                push_cand_dedup(alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_WAKE_ALLY, target_uid: au as i16, prio_q: 97 });
            } else if al.is_rooted() && a.ap >= bf_ap && !a.is_live_slot_root_unusable(SSID_BREAK_ALLY_FREE) && (!a.uses_fatigue() || a.fat + bf_fat <= a.fat_max)
                && ((a.tac_abil_mask & TAC_BREAK_ALLY_FREE) != 0 || zoc_count_at(b, al.tile, side) >= 1 || al.hp_pct() < 0.70)
            {
                push_cand_dedup(alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_BREAK_FREE, target_uid: au as i16, prio_q: 95 });
            } else if (a.tac_abil_mask & TAC_BANDAGE_ALLY) != 0 && a.ap >= bd_ap && !a.is_live_slot_root_unusable(SSID_BANDAGE_ALLY) && al.bleed_stacks > 0 && {
                let bdmg = ((al.bleed_stacks as f32) * al.rf_bleeding_mult()).floor() as i16;
                bdmg >= 6 || (bdmg >= 2 && al.hp <= bdmg * 3 + 15)
            } && (!a.uses_fatigue() || a.fat + bd_fat <= a.fat_max) {
                push_cand_dedup(alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_BANDAGE, target_uid: au as i16, prio_q: 96 });
            }
            if (a.tac_abil_mask & TAC_ADJUST_ARMOR_ALLY) != 0
                && (al.effects & EFF_DENTED_ARMOR) != 0
                && my_zoc == 0
                && zoc_count_at(b, al.tile, al.side) == 0
                && a.ap >= ad_ap
                && !a.is_live_slot_root_unusable(SSID_ADJUST_ARMOR_ALLY)
                && (!a.uses_fatigue() || a.fat + ad_fat <= a.fat_max)
            {
                push_cand_dedup(alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_ADJUST_ARMOR_ALLY, target_uid: au as i16, prio_q: 88 });
            }
            if (a.tac_abil_mask & TAC_MARROW_PASTE) != 0
                && al.is_undead()
                && (al.hp_pct() < 0.75 || al.bleed_stacks > 0)
                && a.ap >= mp_ap
                && !a.is_live_slot_root_unusable(SSID_MARROW_PASTE)
                && (!a.uses_fatigue() || a.fat + mp_fat <= a.fat_max)
            {
                push_cand_dedup(alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_MARROW_PASTE, target_uid: au as i16, prio_q: 91 });
            }
        }
        if (a.tac_abil_mask & TAC_BANDAGE_ALLY) != 0 && !a.is_live_slot_root_unusable(SSID_BANDAGE_ALLY) {
            let (bd_ap, bd_fat) = a.slot_ap_fat(SSID_BANDAGE_ALLY, 4, 10);
            let self_bdmg = ((a.bleed_stacks as f32) * a.rf_bleeding_mult()).floor() as i16;
            if a.ap >= bd_ap && a.bleed_stacks > 0 && (self_bdmg >= 6 || (self_bdmg >= 2 && a.hp <= self_bdmg * 3 + 15)) && (!a.uses_fatigue() || a.fat + bd_fat <= a.fat_max) {
                push_cand_dedup(alts, CandidateAction { kind: ALLY_RESCUE_KIND, dest_tile: RESC_SUB_BANDAGE, target_uid: uid as i16, prio_q: 96 });
            }
        }
        if (a.tac_abil_mask & TAC_SB_HEAL) != 0
            && !a.is_live_slot_root_unusable(SSID_SB_HEAL)
            && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || a.sb_heal_charges > 0)
        {
            let (sh_ap, sh_fat) = a.slot_ap_fat(SSID_SB_HEAL, 3, 15);
            let (sh_rmin, sh_rmax) = a.slot_range(SSID_SB_HEAL, 0, 5);
            if a.ap >= sh_ap && (!a.uses_fatigue() || a.fat + sh_fat <= a.fat_max) {
                let mut hl_items: Vec<(f32, i16)> = Vec::new();
                for au in 0..b.n_actors {
                    if !b.is_root_skill_target_ok(uid, None, SSID_SB_HEAL, au) { continue; }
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
                push_top_targets(alts, &mut hl_items, if is_wide_enum { usize::MAX } else { 1 }, ALLY_RESCUE_KIND, RESC_SUB_SB_HEAL, 94, 8);
            }
        }
    }
    // (70) Alchemy Bombs & Flasks (`fire`, `daze`, `smoke`, `acid`, `holy`; equipped, Sling, or Quick Hands bag)
    if (a.bomb_mask & BOMB_ANY_MASK) != 0 {
        for (bit, bsub) in [
            (BOMB_FIRE, BOMB_SUB_FIRE),
            (BOMB_DAZE, BOMB_SUB_DAZE),
            (BOMB_ACID, BOMB_SUB_ACID),
            (BOMB_HOLY, BOMB_SUB_HOLY),
        ] {
            if (a.bomb_mask & bit) == 0 { continue; }
            let b_ssid = bomb_ssid_from_sub(bsub);
            let slot_opt = a.find_skill_slot(b_ssid);
            if slot_opt.is_some() && a.is_live_slot_root_unusable(b_ssid) { continue; }
            let has_sling = (a.bomb_mask & BOMB_SLING_RANGE) != 0
                || slot_opt.map_or(false, |sl| sl.min_r >= 2 || sl.max_r >= 5);
            if has_sling && my_zoc > 0 { continue; }
            let in_bag = slot_opt.is_none() && !has_sling && ((a.bag_bomb_mask & bit) != 0 || (a.bomb_mask & BOMB_IN_BAG) != 0);
            let sw_ap = if in_bag { quick_hands_swap_ap(&a, false, false) } else { 0 };
            let (b_ap, b_fat) = a.slot_ap_fat(b_ssid, 5, if has_sling { 25 } else { 20 });
            let (b_rmin, b_rmax_base) = a.slot_range(b_ssid, if has_sling { 2 } else { 1 }, if has_sling { 6 } else { 3 });
            if a.ap < sw_ap + b_ap || (a.uses_fatigue() && a.fat + b_fat > a.fat_max) { continue; }
            let mut best_b: Option<(f32, i16)> = None;
            for &fi in foes {
                let fe = &b.actors[fi];
                let ft = fe.tile;
                let d = b.map.tile_dist(a.tile, ft);
                let elev_b = if has_sling { (b.map.levels[a.tile as usize] - b.map.levels[ft as usize]).max(0) as i32 } else { 0 };
                if d < b_rmin || d > b_rmax_base + elev_b || !has_los(&b.map, a.tile, ft) { continue; }
                if bsub == BOMB_SUB_HOLY && !fe.is_undead() { continue; }
                let mut n_foe = 0i32;
                let mut n_ally = 0i32;
                let mut arm_sum = 0i32;
                for j in 0..b.n_actors {
                    let o = &b.actors[j];
                    if !o.alive() || o.tile < 0 || b.map.tile_dist(ft, o.tile) > 1 { continue; }
                    if o.side == side {
                        n_ally += 1;
                    } else if bsub != BOMB_SUB_HOLY || o.is_undead() {
                        n_foe += 1;
                        arm_sum += (o.body_arm + o.head_arm) as i32;
                    }
                }
                if n_ally == 0 && (n_foe >= 2 || (bsub == BOMB_SUB_ACID && arm_sum >= 240) || (bsub == BOMB_SUB_HOLY && n_foe >= 1)) {
                    let sc = (n_foe as f32) * 45.0 + (arm_sum as f32) * 0.08 + enemy_threat_score(fe) * 0.4;
                    if best_b.map_or(true, |(bs, _)| sc > bs) { best_b = Some((sc, ft)); }
                }
            }
            if let Some((_, bt)) = best_b {
                push_cand_dedup(alts, CandidateAction { kind: THROW_BOMB_KIND, dest_tile: bt, target_uid: bsub, prio_q: 94 });
            }
        }
        // Smoke Bomb: rescue pinned low-HP ally (or self) from ZoC!
        if (a.bomb_mask & BOMB_SMOKE) != 0 {
            let slot_opt = a.find_skill_slot(SSID_BOMB_SMOKE);
            let has_sling = (a.bomb_mask & BOMB_SLING_RANGE) != 0
                || slot_opt.map_or(false, |sl| sl.min_r >= 2 || sl.max_r >= 5);
            let in_bag = slot_opt.is_none() && !has_sling && ((a.bag_bomb_mask & BOMB_SMOKE) != 0 || (a.bomb_mask & BOMB_IN_BAG) != 0);
            let sw_ap = if in_bag { quick_hands_swap_ap(&a, false, false) } else { 0 };
            let (b_ap, b_fat) = a.slot_ap_fat(SSID_BOMB_SMOKE, 5, if has_sling { 25 } else { 20 });
            let (b_rmin, b_rmax_base) = a.slot_range(SSID_BOMB_SMOKE, if has_sling { 2 } else { 1 }, if has_sling { 6 } else { 3 });
            if !(slot_opt.is_some() && a.is_live_slot_root_unusable(SSID_BOMB_SMOKE))
                && !(has_sling && my_zoc > 0)
                && a.ap >= sw_ap + b_ap
                && (!a.uses_fatigue() || a.fat + b_fat <= a.fat_max)
            {
                let mut best_sm: Option<(f32, i16)> = None;
                for j in 0..b.n_actors {
                    let al = &b.actors[j];
                    if al.alive() && al.side == side && !al.is_summon() && al.tile >= 0
                        && zoc_count_at(b, al.tile, side) >= 1 && al.hp_pct() < 0.50
                    {
                        let d = b.map.tile_dist(a.tile, al.tile);
                        let elev_b = if has_sling { (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).max(0) as i32 } else { 0 };
                        if ((!has_sling && d == 0) || (d >= b_rmin && d <= b_rmax_base + elev_b)) && (al.effects & EFF_COVERED_BY_ALLY) == 0 {
                            let sc = (1.0 - al.hp_pct()) * 90.0 + if al.is_chief() || al.is_ranged() { 40.0 } else { 0.0 };
                            if best_sm.map_or(true, |(bs, _)| sc > bs) { best_sm = Some((sc, al.tile)); }
                        }
                    }
                }
                if let Some((_, st)) = best_sm {
                    push_cand_dedup(alts, CandidateAction { kind: THROW_BOMB_KIND, dest_tile: st, target_uid: BOMB_SUB_SMOKE, prio_q: 93 });
                }
            }
        }
        // Gen 88 (#69 & Round 5.3): Reforged Grave Chill Bomb (`actives.rf_throw_grave_chill_bomb`, 5 AP / 20 Fat, r=1..3, no uphill throw!, bag swap AP aware!)
        if (a.bomb_mask & BOMB_GRAVE_CHILL) != 0 {
            let slot_opt = a.find_skill_slot(SSID_BOMB_GRAVE_CHILL);
            if !(slot_opt.is_some() && a.is_live_slot_root_unusable(SSID_BOMB_GRAVE_CHILL)) {
                let in_bag = slot_opt.is_none() && ((a.bag_bomb_mask & BOMB_GRAVE_CHILL) != 0 || (a.bomb_mask & BOMB_IN_BAG) != 0);
                let sw_ap = if in_bag { quick_hands_swap_ap(&a, false, false) } else { 0 };
                let def_gc_fat = if (a.perks & PERK_MAST_THROWING) != 0 { 15 } else { 20 };
                let (gc_ap, gc_fat) = a.slot_ap_fat(SSID_BOMB_GRAVE_CHILL, 5, def_gc_fat);
                let (gc_rmin, gc_rmax) = a.slot_range(SSID_BOMB_GRAVE_CHILL, 1, 3);
                if a.ap >= sw_ap + gc_ap && (!a.uses_fatigue() || a.fat + gc_fat <= a.fat_max) {
                    let my_lvl = b.map.levels[a.tile as usize];
                    let mut best_gc: Option<(f32, i16)> = None;
                    for &fi in foes {
                        let fe = &b.actors[fi];
                        if !is_grave_chill_valid(fe) {
                            continue;
                        }
                        let ft = fe.tile;
                        let d = b.map.tile_dist(a.tile, ft);
                        let ft_lvl = b.map.levels[ft as usize];
                        if d < gc_rmin || d > gc_rmax || ft_lvl > my_lvl || (my_lvl - ft_lvl).abs() > 3 || !has_los(&b.map, a.tile, ft) {
                            continue;
                        }
                        let mut n_foe_v = 1.0f32;
                        let mut n_ally_v = 0.0f32;
                        for dir in 0..6 {
                            let nb = b.map.neighbors[ft as usize][dir];
                            if nb >= 0 && b.map.levels[nb as usize] <= ft_lvl && b.occ_actor[nb as usize] >= 0 {
                                let ou = b.occ_actor[nb as usize] as usize;
                                let o = &b.actors[ou];
                                if is_grave_chill_valid(o) {
                                    if o.side == side {
                                        n_ally_v += 1.0;
                                    } else {
                                        n_foe_v += 0.33;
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
                        push_cand_dedup(
                            alts,
                            CandidateAction {
                                kind: THROW_BOMB_KIND,
                                dest_tile: bt,
                                target_uid: BOMB_SUB_GRAVE_CHILL,
                                prio_q: 93,
                            },
                        );
                    }
                }
            }
        }
    }
    // Gen 88 (#66): Reforged Sanguine Curse (`actives.rf_sanguine_curse`, 3 AP / 0 Fat, r=1..7, |dL|<=4, single victim lock)
    if (a.tac_abil_mask & TAC_RF_SANGUINE_CURSE) != 0 && !a.is_live_slot_root_unusable(SSID_RF_SANGUINE_CURSE) {
        let has_active_victim = a.sanguine_victim_uid >= 0
            && (a.sanguine_victim_uid as usize) < b.n_actors
            && b.actors[a.sanguine_victim_uid as usize].alive()
            && ((b.actors[a.sanguine_victim_uid as usize].effects2 & EFF2_SANGUINE_CURSE) != 0
                || b.actors[a.sanguine_victim_uid as usize].sanguine_turns > 0);
        if !has_active_victim {
            let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_RF_SANGUINE_CURSE, 3, 0);
            let (sc_rmin, sc_rmax) = a.slot_range(SSID_RF_SANGUINE_CURSE, 1, 7);
            if a.ap >= sc_ap && (!a.uses_fatigue() || a.fat + sc_fat <= a.fat_max) {
                let mut sc_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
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
                push_top_targets(alts, &mut sc_items, 2, RF_SANGUINE_CURSE_KIND, a.tile, 92, 6);
            }
        }
    }
    // Gen 88 (#67): Reforged Wail (`actives.rf_wail`, 6 AP / 0 Fat, caster-centered r=1..6 morale scream)
    if (a.tac_abil_mask & TAC_RF_WAIL) != 0 && !a.is_live_slot_root_unusable(SSID_RF_WAIL) {
        let (w_ap, w_fat) = a.slot_ap_fat(SSID_RF_WAIL, 6, 0);
        let (w_rmin, w_rmax) = a.slot_range(SSID_RF_WAIL, 1, 6);
        if a.ap >= w_ap && (!a.uses_fatigue() || a.fat + w_fat <= a.fat_max) {
            let mut best_w: Option<(f32, i16)> = None;
            let mut n_vuln = 0i32;
            for &fi in foes {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= w_rmin && d <= w_rmax && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4 {
                    if e.morale != MORALE_IGNORE && e.morale != MORALE_FLEEING {
                        n_vuln += 1;
                    }
                    let sc = enemy_threat_score(e) + ((w_rmax + 1 - d) as f32) * 8.0;
                    if best_w.map_or(true, |(bs, _)| sc > bs) {
                        best_w = Some((sc, fi as i16));
                    }
                }
            }
            if n_vuln >= 1 {
                if let Some((_, wt)) = best_w {
                    push_cand_dedup(
                        alts,
                        CandidateAction {
                            kind: RF_WAIL_KIND,
                            dest_tile: a.tile,
                            target_uid: wt,
                            prio_q: 92,
                        },
                    );
                }
            }
        }
    }
    // Gen 88 (#68): Reforged Schrat Sapling Root (`actives.rf_schrat_small_root`, 6 AP / 25 Fat, d=1, self-sacrifice root)
    if (a.tac_abil_mask & TAC_SCHRAT_SMALL_ROOT) != 0 && !a.is_live_slot_root_unusable(SSID_SCHRAT_SMALL_ROOT) {
        let (r_ap, r_fat) = a.slot_ap_fat(SSID_SCHRAT_SMALL_ROOT, 6, 25);
        if a.ap >= r_ap && (!a.uses_fatigue() || a.fat + r_fat <= a.fat_max) {
            let mut r_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                let e = &b.actors[fi];
                if !e.is_rooted()
                    && (e.flags & FL_IMM_ROOT) == 0
                    && b.map.tile_dist(a.tile, e.tile) == 1
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                {
                    r_items.push((enemy_threat_score(e) + 25.0, fi as i16));
                }
            }
            push_top_targets(alts, &mut r_items, 2, MON_SCHRAT_SMALL_ROOT_KIND, a.tile, 91, 6);
        }
    }
    // (93) Standalone Rally the Troops (`actives.rally_the_troops`, 5 AP / 25 Fat, r=4)
    if (a.skills & SK_RALLY) != 0 && !a.is_live_slot_root_unusable(SSID_RALLY) {
        let (ral_ap, ral_fat) = a.slot_ap_fat(SSID_RALLY, 5, 25);
        let (_, ral_rng) = a.slot_range(SSID_RALLY, 0, 4);
        if a.ap >= ral_ap && (!a.uses_fatigue() || a.fat + ral_fat <= a.fat_max) {
            let mut n_break = 0i32;
            let mut n_waver = 0i32;
            let mut n_sleep = 0i32;
            for au in 0..b.n_actors {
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
                push_cand_dedup(alts, CandidateAction { kind: RALLY_KIND, dest_tile: a.tile, target_uid: -1, prio_q: r_prio });
            } else if is_wide_enum {
                push_cand_dedup(alts, CandidateAction { kind: RALLY_KIND, dest_tile: a.tile, target_uid: -1, prio_q: 28 });
            }
        }
    }
    // (79) Full Crusader / Skillbook Cleanse (`sb_puri_skill`) & `rf_ancestral_summons` player-side actives
    if (a.tac_abil_mask & (TAC_CRUS_ANY | TAC_ANCESTRAL_SUMMONS)) != 0 {
        if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_SANCTIFY) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_SANCTIFY, 5, 20);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_SANCTIFY, 1, 3);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for &fi in foes {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d) {
                        push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_SANCTIFY, target_uid: fi as i16, prio_q: 94 });
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INDICTMENT) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_INDICTMENT) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INDICTMENT, 4, 15);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INDICTMENT, 1, 5);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for &fi in foes {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (e.effects & EFF_CRUS_INDICTED) == 0 && (rmin..=rmax).contains(&d) {
                        push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_INDICTMENT, target_uid: fi as i16, prio_q: 93 });
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_CRUS_HOLY_SMITE) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 6, 20);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_HOLY_SMITE, 1, 2);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for &fi in foes {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d) {
                        push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_HOLY_SMITE, target_uid: fi as i16, prio_q: 94 });
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_MERCY) != 0 && a.disarm_turns == 0 && !a.is_live_slot_root_unusable(SSID_CRUS_MERCY) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_MERCY, 4, 15);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_MERCY, 1, 1);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for &fi in foes {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d) {
                        let pq = if e.hp_pct() < 0.50 { 96 } else { 80 };
                        push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_MERCY, target_uid: fi as i16, prio_q: pq });
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_REDEMPTION) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_REDEMPTION) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_REDEMPTION, 4, 15);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_REDEMPTION, 1, 4);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for au in 0..b.n_actors {
                    let al = &b.actors[au];
                    if au != uid && al.alive() && al.side == side && al.tile >= 0 && al.hp_pct() < 0.75
                        && (rmin..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_REDEMPTION, target_uid: au as i16, prio_q: 94 });
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_CLEANSE) {
            let (c_ap, c_fat) = a.slot_ap_fat(SSID_CRUS_CLEANSE, 3, 10);
            let (_, c_rmax) = a.slot_range(SSID_CRUS_CLEANSE, 0, 3);
            if a.ap >= c_ap && (!a.uses_fatigue() || a.fat + c_fat <= a.fat_max) {
                for au in 0..b.n_actors {
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= c_rmax
                        && (al.is_stunned()
                            || al.daze_turns > 0
                            || al.bleed_stacks >= 2
                            || al.poison_turns > 0
                            || al.spider_poison_turns > 0
                            || al.undead_poison_turns > 0
                            || al.corpse_poison_turns > 0
                            || al.curse_turns > 0
                            || (al.effects & EFF_CHARMED) != 0)
                    {
                        push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_CLEANSE, target_uid: au as i16, prio_q: 95 });
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INSPIRATION) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_INSPIRATION) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INSPIRATION, 4, 15);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INSPIRATION, 1, 3);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for au in 0..b.n_actors {
                    let al = &b.actors[au];
                    if au != uid && al.alive() && al.side == side && al.is_turn_done == 0 && al.tile >= 0
                        && (rmin..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                    {
                        push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_INSPIRATION, target_uid: au as i16, prio_q: 92 });
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_BLESSING) != 0 && !a.is_live_slot_root_unusable(SSID_CRUS_BLESSING) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_BLESSING, 4, 15);
            let (_, rmax) = a.slot_range(SSID_CRUS_BLESSING, 0, 3);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                for au in 0..b.n_actors {
                    let al = &b.actors[au];
                    if al.alive() && al.side == side && (al.effects & EFF_CRUS_WARD) == 0 && al.tile >= 0
                        && b.map.tile_dist(a.tile, al.tile) <= rmax
                    {
                        push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_BLESSING, target_uid: au as i16, prio_q: 91 });
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_FLAGELLATE) != 0 && a.hp > 25 && !a.is_live_slot_root_unusable(SSID_CRUS_FLAGELLATE) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_FLAGELLATE, 2, 5);
            if a.ap >= ap_c && (!a.uses_fatigue() || a.fat + fat_c <= a.fat_max) {
                push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_FLAGELLATE, target_uid: -1, prio_q: 89 });
            }
        }
        if (a.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0 && !a.is_live_slot_root_unusable(SSID_ANCESTRAL_SUMMONS) {
            let (s_ap, s_fat) = a.slot_ap_fat(SSID_ANCESTRAL_SUMMONS, 5, 10);
            if a.ap >= s_ap && (!a.uses_fatigue() || a.fat + s_fat <= a.fat_max) && b.n_actors < MAX_ACTORS {
                push_cand_dedup(alts, CandidateAction { kind: MON_CRUSADER_KIND, dest_tile: CRUS_SUB_ANCESTRAL_SUMMONS, target_uid: -1, prio_q: 89 });
            }
        }
    }
    // (71) Unleash Wardog / Wolf / Direwolf
    if (a.flags2 & FL2_HAS_UNLEASH_PET) != 0 && !a.is_chief() && b.n_actors < MAX_ACTORS && a.ap >= 3 && (min_foe_d_pre <= 5 || my_zoc >= 1) {
        let mut best_pt: Option<(f32, i16)> = None;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
            {
                let mut md = 99i32;
                for &fi in foes { md = md.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                let sc = 40.0 - (md as f32) * 5.0;
                if best_pt.map_or(true, |(bs, _)| sc > bs) { best_pt = Some((sc, nb)); }
            }
        }
        if let Some((_, pt)) = best_pt {
            push_cand_dedup(alts, CandidateAction { kind: UNLEASH_PET_KIND, dest_tile: pt, target_uid: -1, prio_q: 84 });
        }
    }
}
