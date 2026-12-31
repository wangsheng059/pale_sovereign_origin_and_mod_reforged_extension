//! Attacks, focus targets and specialist weapon actions.

use super::*;

pub(super) fn add_special_attacks(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
) {
    let CandidateContext { b, uid, a, my_zoc, foes, n_active_foes, has_necro, is_wide_enum, .. } = *ctx;

    // 5. Decapitate / Take Aim / Aimed Shot / Arrow to the Knee (per-slot concrete binding!)
    let (dec_slots, n_dec_slots) = a.matching_skill_slot_indices(&[SSID_DECAPITATE]);
    if a.disarm_turns == 0 && (n_dec_slots > 0 || ((a.skills & SK_DECAPITATE) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
        let iter_n = if n_dec_slots > 0 { n_dec_slots } else { 1 };
        let dec_cap = if is_wide_enum { usize::MAX } else { 2 };
        for k in 0..iter_n {
            let slot_opt = if n_dec_slots > 0 { Some(dec_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (dec_ap_c, dec_fat_c) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_DECAPITATE, a.pri_ap as i16, 20),
            };
            let (dec_rmin_c, dec_rmax_c) = match slot_opt {
                Some(si) => a.slot_range_by_idx(si, 1, 1),
                None => a.slot_range(SSID_DECAPITATE, 1, 1),
            };
            if a.ap >= dec_ap_c && a.can_afford_skill_fat(dec_fat_c) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                let mut wide_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_DECAPITATE, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !a.same_layer(e) {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    let self_res_z = (e.flags & FL_IS_ZOMBIE) != 0 && (e.flags2 & FL2_HAS_SELF_RES) == 0 && e.hp_pct() <= 0.85;
                    if d >= dec_rmin_c && d <= dec_rmax_c
                        && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                    {
                        let mut dec_p = AttackProfile::primary_of(&a);
                        dec_p.ap_cost = dec_ap_c;
                        dec_p.fat_cost = dec_fat_c;
                        let (rv_dc, rp_dc) = riposte_counter_risk_rs(b, uid, fi, a.tile, &dec_p);
                        if rv_dc {
                            continue;
                        }
                        let s = enemy_threat_score(e)
                            + (1.0 - e.hp_pct()) * 80.0
                            + if self_res_z { 45.0 } else { 0.0 }
                            + if self_res_z && (e.is_2h() || (e.flags2 & FL2_ZOMBIE_HERO) != 0) { 25.0 } else { 0.0 }
                            + if has_necro && e.is_undead() { 35.0 } else { 0.0 }
                            - rp_dc;
                        if e.hp_pct() <= 0.65 || self_res_z || (has_necro && e.is_undead()) {
                            items.push((s, fi as i16));
                        } else if is_wide_enum {
                            wide_items.push((s, fi as i16));
                        }
                    }
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                push_top_targets_slot(alts, &mut items, dec_cap, 11, s_idx, a.tile, 91, 8);
                if is_wide_enum && !wide_items.is_empty() {
                    push_top_targets_slot(alts, &mut wide_items, usize::MAX, 11, s_idx, a.tile, 42, 2);
                }
            }
        }
    }
    let ta_slot = a.find_skill_slot_idx(SSID_TAKE_AIM).map_or(-1, |i| i as i8);
    let (ta_ap_c, ta_fat_c) = a.slot_ap_fat(SSID_TAKE_AIM, 2, 25);
    if (a.skills & SK_TAKE_AIM) != 0
        && (a.effects & EFF_TAKE_AIM) == 0
        && ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) != 0
        && my_zoc == 0
    {
        let is_fa_ta = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let pri_ta = AttackProfile::primary_of(&a);
        let (fire_ap_ta, fire_fat_ta) = if is_fa_ta {
            a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 12)
        } else {
            (pri_ta.ap_cost, pri_ta.fat_cost)
        };
        let fat_headroom_ta = if is_fa_ta { 0 } else { 10 };
        let (rl_ap_ta, rl_fat_ta) = a.slot_ap_fat(SSID_RELOAD, 4, if a.side == 1 { 15 } else { 20 });
        let xbow_can_shoot_and_rl = !is_fa_ta
            && (a.flags & FL_IS_XBOW) != 0
            && (a.skills & SK_RELOAD) != 0
            && a.ammo > 0
            && a.ap >= fire_ap_ta + rl_ap_ta
            && a.can_afford_skill_fat(fire_fat_ta + rl_fat_ta);
        let ta_ap_fat_ok = if xbow_can_shoot_and_rl {
            a.ap >= ta_ap_c + fire_ap_ta + rl_ap_ta
                && a.can_afford_skill_fat(ta_fat_c + fire_fat_ta + rl_fat_ta)
        } else {
            a.ap >= ta_ap_c + fire_ap_ta
                && a.can_afford_skill_fat(ta_fat_c + fire_fat_ta + fat_headroom_ta)
        };
        if ta_ap_fat_ok {
            let (f_min_r, f_max_r) = if is_fa_ta { (1, 3) } else { (pri_ta.min_r, pri_ta.max_r) };
            let cur_lvl_ta = b.map.levels[a.tile as usize];
            let mut has_ta_target = false;
            let mut has_ta_hvt = false;
            for &fi in foes {
                let fe = &b.actors[fi];
                if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                    continue;
                }
                let d = b.map.tile_dist(a.tile, fe.tile);
                let elev_b = if is_fa_ta { 0 } else { ((cur_lvl_ta - b.map.levels[fe.tile as usize]) as i32).max(0) };
                if d >= f_min_r
                    && d <= f_max_r + elev_b
                    && crate::hex::can_aim(b, uid, a.tile, fe.tile)
                    && (is_fa_ta || find_ranged_cover_blocker(b, uid, fi).is_some())
                {
                    has_ta_target = true;
                    if fe.is_ranged()
                        || (fe.flags & FL_HVT_CASTER) != 0
                        || (!fe.has_shield() && (fe.is_2h() || fe.pri_max_r >= 2 || (fe.flags2 & FL2_IS_ORC_BERSERKER) != 0))
                    {
                        has_ta_hvt = true;
                    }
                }
            }
            if has_ta_target {
                push_cand_dedup(alts, CandidateAction::with_slot(12, ta_slot, a.tile, -1, if has_ta_hvt { 92 } else { 83 }));
            }
        }
    }
    let (as_slots, n_as_slots) = a.matching_skill_slot_indices(&[SSID_AIMED_SHOT]);
    if my_zoc == 0 && has_usable_ammo(&a) && (n_as_slots > 0 || ((a.skills & SK_AIMED_SHOT) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
        let iter_n = if n_as_slots > 0 { n_as_slots } else { 1 };
        for k in 0..iter_n {
            let slot_opt = if n_as_slots > 0 { Some(as_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (as_ap_c, as_fat_c) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_AIMED_SHOT, 7, 20),
            };
            let (as_rmin_c, as_rmax_c) = match slot_opt {
                Some(si) => a.slot_range_by_idx(si, 2, 8),
                None => a.slot_range(SSID_AIMED_SHOT, 2, 8),
            };
            if a.ap >= as_ap_c && a.can_afford_skill_fat(as_fat_c) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                let mut wide_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_AIMED_SHOT, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    let elev_b = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).max(0) as i32;
                    let worthy_aim = e.hp_max >= 80 || (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 || e.is_airborne() || d >= 6;
                    if d >= as_rmin_c && d <= as_rmax_c + elev_b && crate::hex::can_aim(b, uid, a.tile, e.tile) {
                        let sc = enemy_threat_score(e) + (1.0 - e.hp_pct()) * 30.0;
                        if worthy_aim {
                            items.push((sc, fi as i16));
                        } else if is_wide_enum {
                            wide_items.push((sc, fi as i16));
                        }
                    }
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                push_top_targets_slot(alts, &mut items, if is_wide_enum { usize::MAX } else { 2 }, 13, s_idx, a.tile, 85, 8);
                if is_wide_enum && !wide_items.is_empty() {
                    push_top_targets_slot(alts, &mut wide_items, usize::MAX, 13, s_idx, a.tile, 44, 2);
                }
            }
        }
    }
    let (ak_slots, n_ak_slots) = a.matching_skill_slot_indices(&[SSID_ARROW_KNEE]);
    if my_zoc == 0 && has_usable_ammo(&a) && (n_ak_slots > 0 || ((a.skills & SK_ARROW_KNEE) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
        let iter_n = if n_ak_slots > 0 { n_ak_slots } else { 1 };
        for k in 0..iter_n {
            let slot_opt = if n_ak_slots > 0 { Some(ak_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (ak_ap_c, ak_fat_c) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_ARROW_KNEE, 4, 20),
            };
            let (ak_rmin_c, ak_rmax_c) = match slot_opt {
                Some(si) => a.slot_range_by_idx(si, 2, 7),
                None => a.slot_range(SSID_ARROW_KNEE, 2, 7),
            };
            if a.ap >= ak_ap_c && a.can_afford_skill_fat(ak_fat_c) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_ARROW_KNEE, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    let elev_b = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).max(0) as i32;
                    if e.uses_fatigue() && (e.perks2 & PERK2_IMM_LEG) == 0 && !e.is_ranged() && e.knee_arrow_turns == 0 && d >= ak_rmin_c && d <= ak_rmax_c + elev_b && crate::hex::can_aim(b, uid, a.tile, e.tile) {
                        items.push((enemy_threat_score(e) + if e.is_2h() { 30.0 } else { 0.0 }, fi as i16));
                    }
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                push_top_targets_slot(alts, &mut items, if is_wide_enum { usize::MAX } else { 2 }, 17, s_idx, a.tile, 88, 9);
            }
        }
    }
}

pub(super) fn add_weapon_attacks(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
    pri: AttackProfile,
    arm_breaker_c: bool,
) -> bool {
    let CandidateContext { b, uid, a, side, my_zoc, foes, n_active_foes, is_wide_enum, .. } = *ctx;

    let mut has_ranged_shot_now = false;
    let wait_for_surround_synergy = my_zoc >= 1
        && b.round <= 2
        && a.wait_spent == 0
        && b.tq_head < b.tq_tail
        && !pri.is_ranged
        && crate::policy::can_zero_risk_surround_wait_rs(b, uid, a.tile, a.ap, foes);
    let pri_slot_idx = a.primary_attack_slot_idx();
    let pri_ssid = pri_slot_idx
        .map(|si| a.skill_slots[si].ssid)
        .unwrap_or_else(|| {
            if pri.is_ranged {
                SSID_PRIMARY_RANGED
            } else if pri.is_zombie_orc_bite {
                SSID_ZOMBIE_ORC_BITE
            } else if pri.is_great_cleave {
                SSID_RF_GREAT_CLEAVE
            } else if pri.is_heavy_cleave {
                SSID_RF_HEAVY_CLEAVE
            } else {
                SSID_PRIMARY_MELEE
            }
        });
    if (a.skills & (SK_PRIMARY_MELEE | SK_PRIMARY_RANGED)) != 0
        && (pri_slot_idx.is_some() || (a.flags2 & FL2_LIVE_SKILLS) == 0)
        && pri_slot_idx.map_or(true, |si| !a.is_live_slot_idx_root_unusable(si))
        && (a.disarm_turns == 0 || pri.is_zombie_orc_bite)
        && a.ap >= pri.ap_cost
        && a.can_afford_skill_fat(pri.fat_cost)
        && (!pri.is_ranged || (a.may_fire_primary(my_zoc) && has_usable_ammo(&a)))
    {
        let any_unsh_or_hvt_c = pri.is_ranged
            && foes.iter().any(|&fi| {
                let e = &b.actors[fi];
                if e.morale == MORALE_FLEEING {
                    return false;
                }
                let d = b.map.tile_dist(a.tile, e.tile);
                let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
                let max_r_eff = pri.max_r + dl.max(0);
                d >= pri.min_r
                    && d <= max_r_eff
                    && crate::hex::can_aim(b, uid, a.tile, e.tile)
                    && (!e.has_shield() || e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0)
            });
        let used_ta_rng = pri.is_ranged && (a.effects & EFF_TAKE_AIM) != 0 && (a.flags & FL_IS_XBOW) != 0;
        let has_clean_ranged_shot = pri.is_ranged
            && !used_ta_rng
            && foes.iter().any(|&fi| {
                if !b.is_root_skill_target_ok(uid, pri_slot_idx, pri_ssid, fi) {
                    return false;
                }
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
                let max_r_eff = pri.max_r + dl.max(0);
                if d < pri.min_r || d > max_r_eff || !crate::hex::can_aim(b, uid, a.tile, e.tile) {
                    return false;
                }
                match find_ranged_cover_blocker(b, uid, fi) {
                    Some(bu) => b.actors[bu].side != side,
                    None => true,
                }
            });
        let mut atk_items: Vec<(f32, i16)> = Vec::new();
        let mut best_rng_caster_hvt: Option<(f32, i16)> = None;
        let mut best_unsh_2h_hvt: Option<(f32, i16)> = None;
        for &fi in foes {
            if !b.is_root_skill_target_ok(uid, pri_slot_idx, pri_ssid, fi) {
                continue;
            }
            let e = &b.actors[fi];
            if !pri.is_ranged && !a.same_layer(e) {
                continue;
            }
            let d = b.map.tile_dist(a.tile, e.tile);
            let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
            let max_r_eff = pri.max_r + if pri.is_ranged { dl.max(0) } else { 0 };
            let lvl_ok = if pri.is_ranged {
                a.is_airborne() || e.is_airborne() || dl.abs() <= 4
            } else {
                a.is_airborne() || dl.abs() <= 1
            };
            if d >= pri.min_r && d <= max_r_eff && lvl_ok && crate::hex::can_aim(b, uid, a.tile, e.tile) {
                if pri.is_ranged { has_ranged_shot_now = true; }
                let (rip_veto_p, rip_pen_p) = riposte_counter_risk_rs(b, uid, fi, a.tile, &pri);
                if rip_veto_p {
                    continue;
                }
                let raw_blocker = if pri.is_ranged && !used_ta_rng {
                    find_ranged_cover_blocker(b, uid, fi)
                } else {
                    None
                };
                let is_ally_obstructed = raw_blocker.map_or(false, |bu| b.actors[bu].side == side);
                let hc_raw = calc_hitchance(b, uid, fi, &pri) as f32 * 0.01;
                let hc = if raw_blocker.is_some() {
                    let div_frac = crate::combat::blocked_share(b, uid, fi);
                    hc_raw * (1.0 - div_frac)
                } else {
                    hc_raw
                };
                let lodges_sh = pri.lodges_in_shield_of(e);
                let (ehp, earm, followup) = crate::combat::scored_damage(b, uid, fi, &pri);
                let is_lethal = !lodges_sh && if a.elem.enabled() || e.elem.enabled() {
                    ehp*1.15>=f32::from(e.hp)
                } else {(e.hp as f32) <= 0.70 * ((a.dmg_min + a.dmg_max) as f32)};
                let is_unsh_2h_c = !e.has_shield() && (e.is_2h() || e.pri_max_r >= 2);
                let is_hvt = (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 || e.is_ranged() || (e.effects & EFF_CHAMPION) != 0 || is_unsh_2h_c;
                let is_berserker = (e.flags2 & FL2_IS_ORC_BERSERKER) != 0;
                let is_morale_vuln = !e.is_undead() && (e.morale == MORALE_WAVERING || e.morale == MORALE_BREAKING);
                let is_regen_injured = ((e.effects & EFF_UNHOLD_RACIAL) != 0 || (e.perks & PERK_PALE_REGEN) != 0) && e.hp < e.hp_max;
                let is_focus = is_side_focus_target(b, side, fi);
                let (is_rc_hvt, is_2h_hvt, raw_rng_adj) = if pri.is_ranged {
                    ranged_snipe_adjust(&a, e, is_lethal, any_unsh_or_hvt_c)
                } else {
                    (false, false, 0.0)
                };
                let rng_adj = if lodges_sh { raw_rng_adj.max(0.0) } else { raw_rng_adj };
                let anti_cav_b = if e.mount.is_cavalry() && crate::combat::anti_cavalry(&a, &pri).0 >= 1.25 {
                    16.0 * hc
                } else {
                    0.0
                };
                let dmg_term = if lodges_sh {
                    hc * throw_spear_shield_worth(&a, e) * 0.75
                } else {
                    hc * (ehp + 0.35 * earm + followup) * 0.55
                };
                let arm_brk_b = if !pri.is_ranged && arm_breaker_c && e.morale != MORALE_FLEEING && (e.body_arm + e.head_arm) >= 180 {
                    28.0
                } else {
                    0.0
                };
                let flee_pen_c = if n_active_foes > 0 && e.morale == MORALE_FLEEING && !is_lethal {
                    55.0
                } else {
                    0.0
                };
                // Stray-shot friendly-fire penalty whenever shooting through a non-adjacent allied brother
                // (never deletes candidates -> zero loss of ranged output when no clean shot or move exists,
                // while allowing unobstructed targets and Row-2 step_and_attack / move_cover to outrank FF shots).
                let ff_ally_pen = if is_ally_obstructed {
                    if let Some(bu) = raw_blocker {
                        let al = &b.actors[bu];
                        let al_tot_arm = (al.body_arm as i32) + (al.head_arm as i32);
                        let is_fragile_hvt = (al.perks & PERK_NIMBLE) != 0
                            || al_tot_arm < 220
                            || al.is_chief()
                            || (al.flags2 & FL2_HAS_BANNER) != 0
                            || al.hp_pct() < 0.65;
                        let mut pen = if is_fragile_hvt { 68.0f32 } else { 36.0f32 };
                        if (a.perks2 & PERK2_THROUGH_THE_RANKS) != 0 {
                            pen *= 0.50;
                        }
                        if (a.perks & PERK_BULLSEYE) != 0 {
                            pen *= 0.70;
                        }
                        if !has_clean_ranged_shot {
                            pen *= 0.75;
                        }
                        pen
                    } else {
                        0.0
                    }
                } else {
                    0.0
                };
                let s = enemy_threat_score(e)
                    + if is_lethal { 70.0 } else { 0.0 }
                    + if is_hvt { 24.0 } else { 0.0 }
                    + if is_berserker { 35.0 } else { 0.0 }
                    + if is_morale_vuln { 30.0 } else { 0.0 }
                    + if is_focus { 28.0 } else { 0.0 }
                    + if is_regen_injured { (1.0 - e.hp_pct()) * 65.0 + 25.0 } else { 0.0 }
                    + (1.0 - e.hp_pct()) * 42.0
                    + dmg_term
                    + rng_adj
                    + anti_cav_b
                    + arm_brk_b
                    - flee_pen_c
                    - rip_pen_p
                    - ff_ally_pen;
                let fu = fi as i16;
                atk_items.push((s, fu));
                if pri.is_ranged {
                    if is_rc_hvt && best_rng_caster_hvt.map_or(true, |(bs, _)| s > bs) {
                        best_rng_caster_hvt = Some((s, fu));
                    }
                    if is_2h_hvt && best_unsh_2h_hvt.map_or(true, |(bs, _)| s > bs) {
                        best_unsh_2h_hvt = Some((s, fu));
                    }
                }
            }
        }
        if !atk_items.is_empty() {
            atk_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            // Gen 88 Round 5.2: Wide root enumeration keeps all legal primary targets before sorting (zero pre-sort drop!).
            let cap_pri = if is_wide_enum { atk_items.len() } else { atk_items.len().min(6) };
            let mut picked_pri: Vec<i16> = Vec::with_capacity(cap_pri);
            if pri.is_ranged {
                for &(_, tu) in atk_items.iter().take(2) {
                    if !picked_pri.contains(&tu) {
                        picked_pri.push(tu);
                    }
                }
                if let Some((_, tu)) = best_unsh_2h_hvt {
                    if picked_pri.len() < cap_pri && !picked_pri.contains(&tu) {
                        picked_pri.push(tu);
                    }
                }
                if let Some((_, tu)) = best_rng_caster_hvt {
                    if picked_pri.len() < cap_pri && !picked_pri.contains(&tu) {
                        picked_pri.push(tu);
                    }
                }
            }
            for &(_, tu) in &atk_items {
                if picked_pri.len() >= cap_pri {
                    break;
                }
                if !picked_pri.contains(&tu) {
                    picked_pri.push(tu);
                }
            }
            let pri_slot_i8 = pri_slot_idx.map_or(-1, |i| i as i8);
            for (idx, tu) in picked_pri.into_iter().enumerate() {
                let ally_blk_prio_pen = if pri.is_ranged
                    && !used_ta_rng
                    && (tu as usize) < b.n_actors
                    && find_ranged_cover_blocker(b, uid, tu as usize)
                        .map_or(false, |bu| b.actors[bu].side == side)
                {
                    8i16
                } else {
                    0i16
                };
                let surr_wait_prio_pen = if wait_for_surround_synergy
                    && (tu as usize) < b.n_actors
                    && zoc_count_at(b, b.actors[tu as usize].tile, b.actors[tu as usize].side) <= 1
                    && b.actors[tu as usize].hp > 22
                    && expected_damage_against(b, uid, tu as usize, &pri).0 < b.actors[tu as usize].hp as f32
                {
                    12i16
                } else {
                    0i16
                };
                push_cand_dedup(alts, CandidateAction::with_slot(
                    ATTACK_PRIMARY_KIND,
                    pri_slot_i8,
                    a.tile,
                    tu,
                    (91 - (idx as i16) * 4 - ally_blk_prio_pen - surr_wait_prio_pen).max(40),
                ));
            }
        }
    }
    // 8b. Universal Secondary Single-Target Attacks (`kind = 10`, `"attack_alt"`):
    //     Gen 88 (A3 & #87): Iterate ALL distinct secondary attack slots (`dest_tile = slot_idx >= 0`),
    //     allow natural `SSID_ZOMBIE_ORC_BITE` even when disarmed, and emit a lower baseline score when bonus triggers do not fire.
    {
        let (mut sec_idxs, mut sec_cnt) = a.secondary_attack_slot_indices();
        if let Some(slay) = a.slay_mount_slot_idx().filter(|_| sec_cnt < sec_idxs.len()) {
            sec_idxs[sec_cnt] = slay;
            sec_cnt += 1;
        }
        let n_sec_iter = if sec_cnt > 0 { sec_cnt } else if AttackProfile::secondary_of(&a).is_some() { 1 } else { 0 };
        for si in 0..n_sec_iter {
            let slot_dest: i16 = if sec_cnt > 0 { sec_idxs[si] as i16 } else { -1 };
            let Some(alt_p) = AttackProfile::secondary_slot_of(&a, slot_dest) else {
                continue;
            };
            if a.disarm_turns != 0 && !alt_p.is_zombie_orc_bite && !alt_p.is_rending_pounce {
                continue;
            }
            let slot_unusable = if slot_dest >= 0 {
                a.is_live_slot_idx_root_unusable(slot_dest as usize)
            } else {
                let alt_sl_id = a.secondary_attack_slot().map(|s| s.ssid).unwrap_or(SSID_SECONDARY_ATTACK);
                a.is_live_slot_root_unusable(alt_sl_id)
            };
            let ranged_ok = !alt_p.is_ranged || (my_zoc == 0 && has_usable_ammo(&a));
            let lunge_ok = (!alt_p.is_lunge && !alt_p.is_rending_pounce) || !a.is_rooted();
            let pounce_cd_ok = !alt_p.is_rending_pounce || b.round != a.pounce_used_round;
            let dev_cd_ok = (alt_p.sec_flags & SEC_FL_DEVASTATING_BLOW) == 0 || b.round > a.devastating_cd_until;
            if !slot_unusable
                && ranged_ok
                && lunge_ok
                && pounce_cd_ok
                && dev_cd_ok
                && a.ap >= alt_p.ap_cost
                && a.can_afford_skill_fat(alt_p.fat_cost)
            {
                let sf = alt_p.sec_flags;
                let mut alt_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    let sec_slot_opt = if slot_dest >= 0 { Some(slot_dest as usize) } else { None };
                    let sec_ssid = if slot_dest >= 0 && (slot_dest as usize) < MAX_SKILL_SLOTS {
                        a.skill_slots[slot_dest as usize].ssid
                    } else {
                        SSID_SECONDARY_ATTACK
                    };
                    if !b.is_root_skill_target_ok(uid, sec_slot_opt, sec_ssid, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !alt_p.is_ranged && !a.same_layer(e) {
                        continue;
                    }
                    if (alt_p.slot_wep_meta & SWEP_SLAY_MOUNT) != 0 && (!e.mount.is_solid() || e.is_airborne()) {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    let dl_s = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
                    let max_r_eff = alt_p.max_r + if alt_p.is_ranged { dl_s.max(0) } else { 0 };
                    if d < alt_p.min_r || d > max_r_eff {
                        continue;
                    }
                    let alt_atk_tile = if alt_p.is_rending_pounce {
                        if a.is_airborne() {
                            continue;
                        }
                        let pdest = find_pounce_dest(b, a.tile, e.tile);
                        if pdest < 0 || zoc_count_at(b, pdest, side) >= 3 {
                            continue;
                        }
                        pdest
                    } else if alt_p.is_lunge {
                        if a.mount.riding || a.is_airborne() {
                            continue;
                        }
                        let ldest = find_lunge_dest(b, a.tile, e.tile, alt_p.max_r);
                        if ldest < 0 || zoc_count_at(b, ldest, side) >= 3 {
                            continue;
                        }
                        ldest
                    } else {
                        if alt_p.is_ranged {
                            if !(a.is_airborne() || e.is_airborne() || dl_s.abs() <= 4) || !crate::hex::can_aim(b, uid, a.tile, e.tile) {
                                continue;
                            }
                        } else if (!a.is_airborne() && dl_s.abs() > 1) || !crate::hex::can_aim(b, uid, a.tile, e.tile) {
                            continue;
                        }
                        a.tile
                    };
                    let (rip_veto_a, rip_pen_a) = riposte_counter_risk_rs(b, uid, fi, alt_atk_tile, &alt_p);
                    if rip_veto_a {
                        continue;
                    }
                    let hc = calc_hitchance(b, uid, fi, &alt_p) as f32 * 0.01;
                    let (ehp, earm, followup) = crate::combat::scored_damage(b, uid, fi, &alt_p);
                    let focus_b = if is_side_focus_target(b, side, fi) { 24.0 } else { 0.0 };
                    let fallback_sc = hc * (ehp + 0.30 * earm) * 0.72 + enemy_threat_score(e) * 0.35 + focus_b * 0.5;
                    let sc = if (sf & SEC_FL_MIN10_ARMOR_ONLY) != 0 {
                        if e.body_arm >= 90 || e.head_arm >= 90 {
                            hc * earm * 0.85 + (e.body_arm.max(e.head_arm) as f32) * 0.22 + enemy_threat_score(e) * 0.45 + focus_b
                        } else {
                            fallback_sc
                        }
                    } else if (sf & SEC_FL_DEATHBLOW) != 0 {
                        if deathblow_applies(e) {
                            hc * (ehp + 0.35 * earm) * 1.15 + 45.0 + enemy_threat_score(e) * 0.50 + focus_b
                        } else {
                            fallback_sc
                        }
                    } else if (sf & SEC_FL_FORCE_HEAD) != 0 {
                        let soft_head = e.head_arm + 25 < e.body_arm || e.head_arm <= 55;
                        let sh_bypass = e.has_shield() && (e.effects & EFF_SHIELDWALL) == 0;
                        if soft_head || sh_bypass {
                            hc * (ehp + 0.30 * earm) * 0.90
                                + if e.head_arm <= 40 { 45.0 } else { 0.0 }
                                + if sh_bypass { 28.0 } else { 0.0 }
                                + enemy_threat_score(e) * 0.45
                                + focus_b
                        } else {
                            fallback_sc
                        }
                    } else if (sf & SEC_FL_BLEED_GASH) != 0 || alt_p.is_rupture {
                        if !e.is_undead() && e.body_arm <= 85 {
                            let bl_w = if alt_p.is_rupture { 18.0 } else { 32.0 };
                            hc * ehp * 0.90 + if (e.flags & FL_IMM_BLEED) == 0 { bl_w } else { 0.0 } + enemy_threat_score(e) * 0.45 + focus_b
                        } else {
                            fallback_sc
                        }
                    } else if (sf & SEC_FL_LUNGE) != 0 {
                        hc * (ehp + 0.30 * earm) * 0.85
                            + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 45.0 } else { 0.0 }
                            + enemy_threat_score(e) * 0.45
                            + focus_b
                    } else if (sf & SEC_FL_SHIELD_BREAK) != 0 {
                        let worth = if e.has_shield() {
                            hc * throw_spear_shield_worth(&a, e)
                        } else {
                            hc * (ehp + 0.45 * earm) * 0.92 + if e.mount.is_cavalry() { 14.0 * hc } else { 0.0 }
                        };
                        worth + enemy_threat_score(e) * 0.45 + focus_b
                    } else if (sf & SEC_FL_DEVASTATING_BLOW) != 0 {
                        hc * (ehp + 0.45 * earm) * 1.10 + 48.0 + enemy_threat_score(e) * 0.50 + focus_b
                    } else if (sf & SEC_FL_GOUGE) != 0 {
                        let bl_b = if !e.is_undead() && (e.flags & FL_IMM_BLEED) == 0 { 36.0 } else { 0.0 };
                        hc * (ehp + 0.35 * earm) * 0.92 + bl_b + enemy_threat_score(e) * 0.45 + focus_b
                    } else if (sf & SEC_FL_DEEP_IMPACT) != 0 {
                        let deb_b = if e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 { 38.0 } else { 14.0 };
                        hc * (ehp + 0.40 * earm) * 0.92 + deb_b + enemy_threat_score(e) * 0.45 + focus_b
                    } else if (sf & SEC_FL_FLAMING_ARROWS) != 0 {
                        let mor_b = if !e.is_undead() && e.morale != MORALE_IGNORE { 34.0 } else { 8.0 };
                        hc * (ehp + 0.35 * earm) * 0.90 + mor_b + enemy_threat_score(e) * 0.45 + focus_b
                    } else if (sf & SEC_FL_DEEP_OR_POUND) != 0 {
                        let deb_b = if e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 { 32.0 } else { 10.0 };
                        hc * (ehp + 0.40 * earm) * 0.90 + deb_b + enemy_threat_score(e) * 0.45 + focus_b
                    } else {
                        hc * (ehp + 0.45 * earm) * 0.88 + enemy_threat_score(e) * 0.45 + focus_b
                    };
                    alt_items.push((sc + hc*followup - rip_pen_a, fi as i16));
                }
                let out_dest = if slot_dest >= 0 { slot_dest } else { a.tile };
                let out_slot = if slot_dest >= 0 { slot_dest as i8 } else { -1 };
                let sec_cap = if is_wide_enum { usize::MAX } else { 4 };
                if wait_for_surround_synergy && !alt_p.is_ranged && !alt_p.is_lunge && !alt_p.is_rending_pounce {
                    alt_items.sort_by(|x, y| {
                        y.0.partial_cmp(&x.0)
                            .unwrap_or(std::cmp::Ordering::Equal)
                            .then(x.1.cmp(&y.1))
                    });
                    for (idx, &(_, tu)) in alt_items.iter().take(sec_cap).enumerate() {
                        let fi = tu as usize;
                        let surr_wait_sec_pen = if fi < b.n_actors
                            && zoc_count_at(b, b.actors[fi].tile, b.actors[fi].side) <= 1
                            && b.actors[fi].hp > 22
                            && expected_damage_against(b, uid, fi, &alt_p).0 < b.actors[fi].hp as f32
                        {
                            12i16
                        } else {
                            0i16
                        };
                        let p = (91 - (idx as i16) * 5 - surr_wait_sec_pen).max(40);
                        push_cand_dedup(alts, CandidateAction {
                            kind: 10,
                            slot_idx: out_slot,
                            dest_tile: out_dest,
                            target_uid: tu,
                            prio_q: p,
                        });
                    }
                } else {
                    push_top_targets_slot(alts, &mut alt_items, sec_cap, 10, out_slot, out_dest, 91, 5);
                }
            }
        }
    }
    // 8b1. Gen 88 (#70): Reforged Vampire Bite (`VAMPIRE_BITE_KIND = 89`, unarmed or disarmed only, 4 AP / 10 Fat, d=1)
    if (a.tac_abil_mask & TAC_VAMPIRE_BITE) != 0
        && (a.pri_is_wep == 0 || a.disarm_turns > 0)
        && !a.is_live_slot_root_unusable(SSID_VAMPIRE_BITE)
    {
        let vb_slot_opt = a.find_skill_slot_idx(SSID_VAMPIRE_BITE);
        let vb_p = AttackProfile::vampire_bite_of(&a);
        if a.ap >= vb_p.ap_cost && a.can_afford_skill_fat(vb_p.fat_cost) {
            let mut vb_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, vb_slot_opt, SSID_VAMPIRE_BITE, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                if !a.same_layer(e) {
                    continue;
                }
                let d = b.map.tile_dist(a.tile, e.tile);
                if d == 1 && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1) {
                    let hc = calc_hitchance(b, uid, fi, &vb_p) as f32 * 0.01;
                    let (ehp, earm) = expected_damage_against(b, uid, fi, &vb_p);
                    let sc = hc * (ehp + 0.25 * earm) + enemy_threat_score(e) * 0.40;
                    vb_items.push((sc, fi as i16));
                }
            }
            push_top_targets_slot(alts, &mut vb_items, if is_wide_enum { usize::MAX } else { 4 }, VAMPIRE_BITE_KIND, vb_slot_opt.map_or(-1, |i| i as i8), a.tile, 91, 5);
        }
    }

    // 8b2. Gen 88 (#29 & #30): Standalone Pale Soul Strike (80), Soul Chain (81), Soul Bind (82) for non-mentor frontline holders
    // (Pale Mentor already emits these with concrete slot binding in `mentor.rs`; avoid duplicate candidates!)
    if !a.is_pale_mentor() {
        let ss_slot_opt = a.find_skill_slot_idx(SSID_PALE_SOUL_STRIKE);
        if (a.skills & SK_PALE_SOUL_STRIKE) != 0
            && a.disarm_turns == 0
            && (ss_slot_opt.is_some() || (a.flags2 & FL2_LIVE_SKILLS) == 0)
            && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_STRIKE)
        {
            let (ss_ap, ss_fat) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
            let (ss_rmin, ss_rmax) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
            if a.ap >= ss_ap && a.can_afford_skill_fat(ss_fat) {
                let mut ss_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, ss_slot_opt, SSID_PALE_SOUL_STRIKE, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !a.same_layer(e) {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= ss_rmin && d <= ss_rmax && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1) {
                        ss_items.push((enemy_threat_score(e) + if e.prey_turns == 0 { 28.0 } else { 0.0 }, fi as i16));
                    }
                }
                push_top_targets_slot(alts, &mut ss_items, if is_wide_enum { usize::MAX } else { 2 }, PALE_SOUL_STRIKE_KIND, ss_slot_opt.map_or(-1, |i| i as i8), a.tile, 92, 8);
            }
        }
        let sc_slot_opt = a.find_skill_slot_idx(SSID_PALE_SOUL_CHAIN);
        if (a.skills & SK_PALE_SOUL_CHAIN) != 0
            && b.soul_chain_avail != 0
            && b.soul_chain_marked_uid < 0
            && (sc_slot_opt.is_some() || (a.flags2 & FL2_LIVE_SKILLS) == 0)
            && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_CHAIN)
        {
            let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_PALE_SOUL_CHAIN, 4, 16);
            let (sc_rmin, sc_rmax) = a.slot_range(SSID_PALE_SOUL_CHAIN, 1, 6);
            if a.ap >= sc_ap && a.can_afford_skill_fat(sc_fat) {
                let mut sc_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, sc_slot_opt, SSID_PALE_SOUL_CHAIN, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if b.may_chain_soul(e) && d >= sc_rmin && d <= sc_rmax {
                        sc_items.push((enemy_threat_score(e) + 40.0, fi as i16));
                    }
                }
                push_top_targets_slot(alts, &mut sc_items, if is_wide_enum { usize::MAX } else { 2 }, PALE_SOUL_CHAIN_KIND, sc_slot_opt.map_or(-1, |i| i as i8), a.tile, 95, 8);
            }
        }
        let sb_slot_opt = a.find_skill_slot_idx(SSID_PALE_SOUL_BIND);
        if (a.skills & SK_PALE_SOUL_BIND) != 0
            && b.soul_bind_avail != 0
            && b.soul_bind_used == 0
            && b.n_actors < MAX_ACTORS
            && (sb_slot_opt.is_some() || (a.flags2 & FL2_LIVE_SKILLS) == 0)
            && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_BIND)
        {
            let sb_slot = sb_slot_opt.map_or(-1, |i| i as i8);
            let (sb_ap, sb_fat) = a.slot_ap_fat(SSID_PALE_SOUL_BIND, 4, 20);
            let (sb_rmin, sb_rmax) = a.slot_range(SSID_PALE_SOUL_BIND, 1, 99);
            if a.ap >= sb_ap && a.can_afford_skill_fat(sb_fat) {
                let mut sb_items: Vec<(f32, i16)> = Vec::new();
                for t in 0..b.map.n_tiles {
                    let cf = b.corpse_tile[t];
                    let d = b.map.tile_dist(a.tile, t as i16);
                    if (cf & CORPSE_PRESENT) != 0
                        && (cf & CORPSE_GUARD) == 0
                        && (cf & CORPSE_SOULBIND) != 0
                        && b.occ_actor[t] < 0
                        && d >= sb_rmin
                        && d <= sb_rmax
                        && b.is_root_skill_tile_ok(uid, SSID_PALE_SOUL_BIND, t as i16)
                    {
                        sb_items.push(((b.corpse_max_hp[t] as f32) + (b.corpse_armor[t] as f32), t as i16));
                    }
                }
                push_top_tiles_slot(alts, &mut sb_items, 2, PALE_SOUL_BIND_KIND, sb_slot, 96, 8);
            }
        }
    }
    has_ranged_shot_now
}
