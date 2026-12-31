//! Attack selection, holding the line and movement.

use super::*;

pub(super) fn try_attacks_and_walls(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
    pri: AttackProfile,
    living_tactics: bool,
    adj_unhold_fling: bool,
    sw_ap_s: i16,
    sw_fat_s: i16,
) -> Option<u8> {
    let StepContext { uid, regime, a, side, my_zoc, foes, n_active_foes, min_ed, .. } = *ctx;

    let pri_eff_fat = pri.priced_fatigue(&a);
    // Gen 88 Round 6 (#87): `rf_zombie_orc_bite` stays legal even when disarmed or weaponless!
    let zob_slot_prof: Option<AttackProfile> = a.find_skill_slot_idx(SSID_ZOMBIE_ORC_BITE).and_then(|idx| {
        if a.is_live_slot_root_unusable(SSID_ZOMBIE_ORC_BITE) {
            return None;
        }
        let p_z = AttackProfile::from_secondary_slot(&a, a.skill_slots[idx], a.slot_dmg_meta[idx], Some(idx));
        let f_z = p_z.priced_fatigue(&a);
        if a.ap >= p_z.ap_cost && a.can_afford_skill_fat(f_z) {
            Some(p_z)
        } else {
            None
        }
    });
    // Gen 88 Round 6 (#88): `rf_heavy_cleave` / `rf_great_cleave` secondary slot execution upgrade
    let r6_cleave_prof: Option<AttackProfile> = if a.disarm_turns == 0 {
        a.find_skill_slot_idx(SSID_RF_GREAT_CLEAVE)
            .or_else(|| a.find_skill_slot_idx(SSID_RF_HEAVY_CLEAVE))
            .and_then(|idx| {
                let sl = a.skill_slots[idx];
                if a.is_live_slot_root_unusable(sl.ssid) {
                    return None;
                }
                let p_c = AttackProfile::from_secondary_slot(&a, sl, a.slot_dmg_meta[idx], Some(idx));
                let f_c = p_c.priced_fatigue(&a);
                if a.ap >= p_c.ap_cost && a.can_afford_skill_fat(f_c) {
                    Some(p_c)
                } else {
                    None
                }
            })
    } else {
        None
    };
    let use_zob_fallback = zob_slot_prof.is_some()
        && (a.disarm_turns > 0 || (a.skills & (SK_PRIMARY_MELEE | SK_PRIMARY_RANGED)) == 0);
    let active_pri = if use_zob_fallback {
        zob_slot_prof.unwrap()
    } else {
        pri
    };
    let active_pri_eff_fat = if use_zob_fallback {
        active_pri.priced_fatigue(&a)
    } else {
        pri_eff_fat
    };
    let can_use_pri = if use_zob_fallback {
        true
    } else {
        (a.skills & (SK_PRIMARY_MELEE | SK_PRIMARY_RANGED)) != 0
            && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || a.primary_attack_slot_idx().is_some())
            && (a.disarm_turns == 0 || pri.is_zombie_orc_bite)
            && a.ap >= pri.ap_cost
            && a.can_afford_skill_fat(pri_eff_fat)
            && (!pri.is_ranged || (a.may_fire_primary(my_zoc) && has_usable_ammo(&a)))
    };
    let pri = active_pri;
    let pri_eff_fat = active_pri_eff_fat;
    // 8a-Pre. Reach-2 Polearm 1-hex zero-attack-loss AoE sidestep off an enemy Split/Reap ray before striking!
    if can_use_pri
        && !pri.is_ranged
        && !a.has_shield()
        && !a.is_chief()
        && pri.max_r >= 2
        && my_zoc == 0
        && !a.is_rooted()
        && (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0
        && a.ap >= pri.ap_cost + 2
    {
        let cur_aoe_p = enemy_aoe_reach2_exposure_penalty(b, uid, a.tile, foes);
        if cur_aoe_p >= 34.0 {
            let has_tgt_here = foes.iter().any(|&fi| {
                let fe = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, fe.tile);
                d >= pri.min_r && d <= pri.max_r && (b.map.levels[a.tile as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
            });
            if has_tgt_here {
                let rg_s = compute_reachable(b, uid, (a.ap - pri.ap_cost).min(4));
                let mut best_st: i16 = -1;
                let mut best_ssc = -1e9f32;
                for ri in 0..rg_s.n_reach {
                    let t = rg_s.reachable[ri];
                    let tu = t as usize;
                    if t == a.tile || rg_s.best_steps[tu] != 1 || zoc_count_at(b, t, side) > 0 {
                        continue;
                    }
                    if !a.can_afford_skill_fat(rg_s.best_fat[tu] + pri_eff_fat) {
                        continue;
                    }
                    let t_lvl_s = b.map.levels[tu];
                    let has_tgt_t = foes.iter().any(|&fi| {
                        let fe = &b.actors[fi];
                        if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                            return false;
                        }
                        let d = b.map.tile_dist(t, fe.tile);
                        d >= pri.min_r && d <= pri.max_r && (t_lvl_s - b.map.levels[fe.tile as usize]).abs() <= 1
                    });
                    if !has_tgt_t {
                        continue;
                    }
                    let (unact_s, _) = reach2_tile_turn_exposure(b, uid, t, foes);
                    if unact_s > 0 {
                        continue;
                    }
                    let dst_aoe_p = enemy_aoe_reach2_exposure_penalty(b, uid, t, foes);
                    if cur_aoe_p - dst_aoe_p < 25.0 {
                        continue;
                    }
                    let sc = (cur_aoe_p - dst_aoe_p) + (t_lvl_s as f32) * 6.0 - (rg_s.best_ap[tu] as f32) * 1.0;
                    if sc > best_ssc {
                        best_ssc = sc;
                        best_st = t;
                    }
                }
                if best_st >= 0 {
                    if walk_along(b, uid, best_st, &rg_s) {
                        return Some(1);
                    }
                }
            }
        }
    }
    if can_use_pri
        && pri.is_ranged
        && !a.is_chief()
        && my_zoc == 0
        && !a.is_rooted()
        && (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0
        && a.ap >= pri.ap_cost + 2
    {
        let has_adj_eng_ally_e = |tile: i16| -> bool {
            if tile < 0 {
                return false;
            }
            for d0 in 0..6 {
                let nb = b.map.neighbors[tile as usize][d0];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let au = b.occ_actor[nb as usize] as usize;
                    if au != uid {
                        let al = &b.actors[au];
                        if al.alive()
                            && !al.non_combatant()
                            && al.side == side
                            && !al.is_ranged()
                            && !al.is_chief()
                            && al.morale != MORALE_FLEEING
                            && ctx.actor_zoc(b, au) > 0
                        {
                            return true;
                        }
                    }
                }
            }
            false
        };
        let front = ctx.front_line(b);
        let front_melee_d_e = front.nearest_foe;
        if front.engaged && !has_adj_eng_ally_e(a.tile) {
            let used_ta_pre = (a.effects & EFF_TAKE_AIM) != 0 && (a.flags & FL_IS_XBOW) != 0;
            let cur_lvl_e = b.map.levels[a.tile as usize] as i32;
            let mut cur_clear_cnt_e = 0usize;
            let mut cur_ally_blk_cnt_e = 0usize;
            for &fi in foes {
                let fe = &b.actors[fi];
                if n_active_foes > 0 && fe.morale == MORALE_FLEEING { continue; }
                let df = b.map.tile_dist(a.tile, fe.tile);
                let dl = (cur_lvl_e - b.map.levels[fe.tile as usize] as i32).max(0);
                if df >= pri.min_r && df <= pri.max_r + dl && can_aim(b, uid, a.tile, fe.tile) {
                    if used_ta_pre {
                        cur_clear_cnt_e += 1;
                    } else {
                        match find_ranged_cover_blocker(b, uid, fi) {
                            None => cur_clear_cnt_e += 1,
                            Some(bu) if b.actors[bu].side == side => cur_ally_blk_cnt_e += 1,
                            Some(_) => {}
                        }
                    }
                }
            }
            let is_xbow_rl_e = (a.flags & FL_IS_XBOW) != 0 && (a.skills & SK_RELOAD) != 0 && a.ammo > 0;
            let rl_ap_e = if is_xbow_rl_e { a.bolt_reload_cost().0 } else { 0 };
            let all_obstructed_by_allies = cur_clear_cnt_e == 0 && cur_ally_blk_cnt_e > 0;
            let max_pre_mv_ap = if all_obstructed_by_allies {
                (a.ap - pri.ap_cost).min(5)
            } else if is_xbow_rl_e && a.ap >= pri.ap_cost + rl_ap_e + 2 {
                (a.ap - pri.ap_cost - rl_ap_e).min(4)
            } else if !is_xbow_rl_e {
                (a.ap - pri.ap_cost).min(4)
            } else {
                0
            };
            if max_pre_mv_ap >= 2 {
                let rng_tm_e = crate::policy::RangedPinThreatMap::compute(b, uid, foes);
                if !rng_tm_e.any_threat(a.tile) {
                    let rg_r2 = compute_reachable(b, uid, max_pre_mv_ap);
                    let mut best_rt: i16 = -1;
                    let mut best_rsc = 12.0f32;
                    for ri in 0..rg_r2.n_reach {
                        let t = rg_r2.reachable[ri];
                        let tu = t as usize;
                        if t == a.tile || zoc_count_at(b, t, side) > 0 || rng_tm_e.any_threat(t) {
                            continue;
                        }
                        if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[tu] > 0 {
                            continue;
                        }
                        let (p_ap_t, p_fat_t) = pri.cost_after_move(&a, rg_r2.best_steps[tu]);
                        if a.ap - rg_r2.best_ap[tu] < p_ap_t {
                            continue;
                        }
                        if !a.can_afford_skill_fat(rg_r2.best_fat[tu] + a.active_skill_fat_cost(p_fat_t)) {
                            continue;
                        }
                        let t_adj_eng = has_adj_eng_ally_e(t);
                        if !t_adj_eng && !all_obstructed_by_allies {
                            continue;
                        }
                        let mut safe_dm = true;
                        let mut t_min_m = 99i32;
                        for &fi in foes {
                            let fe = &b.actors[fi];
                            if !fe.is_ranged() && !fe.is_stunned() && fe.morale != MORALE_FLEEING {
                                let dm = b.map.tile_dist(t, fe.tile);
                                t_min_m = t_min_m.min(dm);
                                if dm <= 1
                                    || (dm == 2
                                        && (!t_adj_eng
                                            || (fe.flags2 & FL2_HAS_LINE_BREAKER) != 0
                                            || (fe.pri_max_r >= 2 && fe.disarm_turns == 0)))
                                {
                                    safe_dm = false;
                                    break;
                                }
                            }
                        }
                        if !safe_dm || (front_melee_d_e < 99 && t_min_m <= front_melee_d_e) {
                            continue;
                        }
                        let tl_e = b.map.levels[tu] as i32;
                        let mut dst_clear_e = 0usize;
                        let mut best_clear_df = 99i32;
                        for &fi in foes {
                            let fe = &b.actors[fi];
                            if n_active_foes > 0 && fe.morale == MORALE_FLEEING { continue; }
                            let df = b.map.tile_dist(t, fe.tile);
                            let dl = (tl_e - b.map.levels[fe.tile as usize] as i32).max(0);
                            if df >= pri.min_r && df <= pri.max_r + dl && can_aim(b, uid, t, fe.tile) {
                                if find_ranged_cover_blocker_from(b, uid, t, fi).is_none() {
                                    dst_clear_e += 1;
                                    best_clear_df = best_clear_df.min(df);
                                }
                            }
                        }
                        if dst_clear_e == 0 || (dst_clear_e <= cur_clear_cnt_e && !t_adj_eng) {
                            continue;
                        }
                        let sc_r2 = (if t_adj_eng { 24.0 } else { 0.0 })
                            + (if all_obstructed_by_allies { 26.0 } else { 0.0 })
                            + ((min_ed - best_clear_df).clamp(0, 4) as f32) * 5.0
                            - (rg_r2.best_ap[tu] as f32) * 1.2;
                        if sc_r2 > best_rsc {
                            best_rsc = sc_r2;
                            best_rt = t;
                        }
                    }
                    if best_rt >= 0 {
                        if walk_along(b, uid, best_rt, &rg_r2) {
                            return Some(1);
                        }
                    }
                }
            }
        }
    }
    // Standalone active `SSID_AOE_SWEEP` outside `can_use_pri` (#121/#122/#123):
    // Unholds with only `actives.sweep` (no primary melee slot) sweep >= 1 foe,
    // while 2H melee actors with a primary melee attack require >= 2 foes in a 0-ally arc.
    if a.disarm_turns == 0 && !a.is_ranged() {
        let (sw_slots, n_sw_slots) = a.matching_skill_slot_indices(&[SSID_AOE_SWEEP]);
        let sw_legacy = n_sw_slots == 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0 && (a.skills & SK_AOE_SWEEP) != 0;
        if n_sw_slots > 0 || sw_legacy {
            let min_hits: usize = if can_use_pri { 2 } else { 1 };
            let iter_n = if n_sw_slots > 0 { n_sw_slots } else { 1 };
            let mut best_sweep: Option<(usize, f32, i16, i16, i8)> = None;
            for k in 0..iter_n {
                let slot_opt = if n_sw_slots > 0 { Some(sw_slots[k]) } else { None };
                if let Some(si) = slot_opt {
                    if a.is_live_slot_idx_root_unusable(si) {
                        continue;
                    }
                }
                let (aoe_ap, aoe_fat) = match slot_opt {
                    Some(si) => a.slot_ap_fat_by_idx(si),
                    None => a.slot_ap_fat(SSID_AOE_SWEEP, 6, 28),
                };
                if a.ap < aoe_ap || !a.can_afford_skill_fat(aoe_fat) {
                    continue;
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                for d0 in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][d0];
                    if aim < 0
                        || b.occ_actor[aim as usize] < 0
                        || (b.map.levels[a.tile as usize] - b.map.levels[aim as usize]).abs() > 1
                    {
                        continue;
                    }
                    let aim_occ = b.occ_actor[aim as usize] as usize;
                    let aim_a = &b.actors[aim_occ];
                    if !aim_a.alive() || aim_a.non_combatant() || aim_a.side == side {
                        continue;
                    }
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_AOE_SWEEP, aim_occ) {
                        continue;
                    }
                    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                    let monster = slot_opt.is_some_and(|si| crate::policy::beast_skills::is_sweep(&a, si));
                    if !a.same_layer(aim_a) { continue; }
                    let (nf_hit, nal_hit, p_foe, tsc) = crate::policy::eval_aoe_tiles_layer(b, side, &arc[..na], Some(a.is_airborne()));
                    let p_foe = if monster { aim_occ as i16 } else { p_foe };
                    if nf_hit < (if monster { 1 } else { min_hits })
                        || (!monster && nal_hit > 0)
                        || aoe_has_unsafe_riposte_rs(b, uid, &arc[..na], aoe_ap, aoe_fat)
                    {
                        continue;
                    }
                    let better = match best_sweep {
                        None => true,
                        Some((bn, btsc, baim, _, _)) => {
                            nf_hit > bn
                                || (nf_hit == bn
                                    && match tsc.total_cmp(&btsc) {
                                        std::cmp::Ordering::Greater => true,
                                        std::cmp::Ordering::Less => false,
                                        std::cmp::Ordering::Equal => aim < baim,
                                    })
                        }
                    };
                    if better {
                        best_sweep = Some((nf_hit, tsc, aim, p_foe, s_idx));
                    }
                }
            }
            if let Some((_, _, best_aim, best_p_foe, s_idx)) = best_sweep {
                super::record_regime_probe(CandidateAction::with_slot(
                    AOE_SWING_KIND,
                    s_idx,
                    best_aim,
                    best_p_foe,
                    100,
                ));
                if crate::policy::execution::try_execute_aoe_kind(b, uid, AOE_SWING_KIND, s_idx, best_aim) {
                    return Some(1);
                }
            }
        }
    }
    let skip_sw_vs_unhold = adj_unhold_fling && my_zoc == 1 && (a.effects & EFF_INDOMITABLE) == 0;
    let low_val_sw = crate::policy::rules_stances(b, uid) || !b.has_own_ai(uid) && crate::policy::is_low_value_shieldwall_rs(b, uid, foes, my_zoc);
    let mut has_adj_uphill_melee = false;
    let mut unacted_melee_within_3 = 0i32;
    if !b.has_own_ai(uid) && my_zoc >= 1 && a.tile >= 0 {
        let a_lvl_eng = b.map.levels[a.tile as usize];
        for &fi in foes {
            let fe = &b.actors[fi];
            if !fe.alive()
                || fe.tile < 0
                || fe.morale == MORALE_FLEEING
                || fe.is_stunned()
                || fe.disarm_turns > 0
                || fe.is_ranged()
            {
                continue;
            }
            let df = b.map.tile_dist(a.tile, fe.tile);
            let fe_lvl = b.map.levels[fe.tile as usize];
            if df == 1 && fe_lvl > a_lvl_eng && (fe_lvl - a_lvl_eng).abs() <= 1 {
                has_adj_uphill_melee = true;
            }
            if fe.is_turn_done == 0
                && df <= 3
                && (df == 1 || ctx.actor_zoc(b, fi) == 0 || fe.pri_max_r >= 2)
            {
                unacted_melee_within_3 += 1;
            }
        }
    }
    if can_use_pri {
        // Under heavy multi-source or uphill ZoC pressure, raise Shieldwall before the primary melee swing
        // whenever AP and fatigue still support 1 swing afterwards.
        if !b.has_own_ai(uid)
            && !pri.is_ranged
            && a.has_shield()
            && (a.skills & SK_SHIELDWALL) != 0
            && (a.effects & EFF_SHIELDWALL) == 0
            && !a.is_live_slot_root_unusable(SSID_SHIELDWALL)
            && !skip_sw_vs_unhold
            && !low_val_sw
            && a.ap >= sw_ap_s + pri.ap_cost
            && a.can_afford_skill_fat(sw_fat_s + pri_eff_fat + 12)
            && (my_zoc >= 3 || (my_zoc >= 2 && (a.hp_pct() < 0.85 || has_adj_uphill_melee)))
        {
            b.actors[uid].ap -= sw_ap_s;
            b.actors[uid].pay_action_fatigue(sw_fat_s);
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SHIELDWALL;
            return Some(1);
        }
        // Gen 90 Step 0.1(C): Under REGIME_DEFAULT, if engaged in zero-risk surround / armor-shred synergy window
        // (target enemy already finished turn, zero pre-slot hit risk, zero initiative crossover, unacted melee ally ready),
        // yield Wait (`Some(2)`) so allies close surround / shred armor before our Phase-2 strike.
        if regime == REGIME_DEFAULT
            && my_zoc >= 1
            && !pri.is_ranged
            && crate::policy::can_zero_risk_surround_wait_rs(b, uid, a.tile, a.ap, foes)
        {
            return Some(2);
        }
        let arm_breaker_s = is_armor_breaker_melee(&a);
        let any_unsh_or_hvt_in_rng = pri.is_ranged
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
                    && can_aim(b, uid, a.tile, e.tile)
                    && (!e.has_shield() || e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0)
            });
        let mut best_ti: Option<usize> = None;
        let mut best_ev = -1e9f32;
        let mut riposte_vetoed_any_s = false;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
            let max_r_eff = pri.max_r + if pri.is_ranged { dl.max(0) } else { 0 };
            if d < pri.min_r || d > max_r_eff || (!pri.is_ranged && dl.abs() > 1) {
                continue;
            }
            if pri.is_ranged && !can_aim(b, uid, a.tile, e.tile) {
                continue;
            }
            let (rip_veto_s, rip_pen_s) = riposte_counter_risk_rs(b, uid, fi, a.tile, &pri);
            if rip_veto_s {
                riposte_vetoed_any_s = true;
                continue;
            }
            let used_ta_s = pri.is_ranged && (a.effects & EFF_TAKE_AIM) != 0 && (a.flags & FL_IS_XBOW) != 0;
            let raw_blk_s = if pri.is_ranged && !used_ta_s {
                find_ranged_cover_blocker(b, uid, fi)
            } else {
                None
            };
            let hc_raw_s = calc_hitchance(b, uid, fi, &pri) as f32 * 0.01;
            let hc = if raw_blk_s.is_some() {
                let div_frac = crate::combat::blocked_share(b, uid, fi);
                hc_raw_s * (1.0 - div_frac)
            } else {
                hc_raw_s
            };
            let ff_ally_pen_s = if let Some(bu) = raw_blk_s {
                let al = &b.actors[bu];
                if al.side == side {
                    let al_tot_arm = (al.body_arm as i32) + (al.head_arm as i32);
                    let is_frag = (al.perks & PERK_NIMBLE) != 0
                        || al_tot_arm < 220
                        || al.is_chief()
                        || (al.flags2 & FL2_HAS_BANNER) != 0
                        || al.hp_pct() < 0.65;
                    let mut pen = if is_frag { 45.0f32 } else { 24.0f32 };
                    if (a.perks2 & PERK2_THROUGH_THE_RANKS) != 0 {
                        pen *= 0.50;
                    }
                    if (a.perks & PERK_BULLSEYE) != 0 {
                        pen *= 0.70;
                    }
                    pen
                } else {
                    0.0
                }
            } else {
                0.0
            };
            let lodges_sh = pri.lodges_in_shield_of(e);
            let (ehp, earm, followup) = crate::combat::scored_damage(b, uid, fi, &pri);
            let is_regen_injured = ((e.effects & EFF_UNHOLD_RACIAL) != 0 || (e.perks & PERK_PALE_REGEN) != 0) && e.hp < e.hp_max;
            let base_kill_pts = if regime == REGIME_ENEMY_AGGRO { 85.0 } else { 55.0 };
            let is_kill_s = !lodges_sh && ehp * 1.15 >= (e.hp as f32);
            let kill_b = if is_kill_s {
                base_kill_pts + if is_regen_injured { 45.0 } else { 0.0 }
            } else if is_regen_injured && ehp * 1.45 >= (e.hp as f32) {
                45.0
            } else {
                0.0
            };
            // Unhold/Troll regeneration suppression: strictly focus-fire an injured regenerative foe to prevent 15%/turn HP stall!
            let regen_focus_b = if is_regen_injured {
                (1.0 - e.hp_pct()) * 78.0 + 28.0
            } else {
                0.0
            };
            let hvt_m = if regime == REGIME_AGGRESSIVE_HVT && (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1.45 } else { 1.0 };
            let net_m = if e.is_rooted() { 1.30 } else { 1.0 };
            let aggro_focus_b = if regime == REGIME_ENEMY_AGGRO {
                let wounded_b = (1.0 - e.hp_pct()) * 54.0;
                let cracked_b = if e.body_arm < 45 || e.head_arm < 35 { 24.0 } else { 0.0 };
                let soft_hvt_b = if e.is_ranged() || e.is_chief() || (e.flags & FL_HVT_CASTER) != 0 {
                    36.0
                } else if !e.has_shield() {
                    18.0
                } else {
                    0.0
                };
                // 2-tile polearms aggressively snipe exposed backliners / low-MDef targets behind shields!
                let pole_snipe_b = if !pri.is_ranged && pri.max_r >= 2 && (!e.has_shield() || e.hp_pct() < 0.72) {
                    36.0
                } else {
                    0.0
                };
                (wounded_b + cracked_b + soft_hvt_b + pole_snipe_b) * hc.max(0.25)
            } else {
                0.0
            };
            let ranged_hvt_b = if pri.is_ranged {
                let (_, _, adj) = ranged_snipe_adjust(&a, e, is_kill_s, any_unsh_or_hvt_in_rng);
                (if lodges_sh { adj.max(0.0) } else { adj }) * hc.max(0.30)
            } else {
                0.0
            };
            let arm_break_b = if !pri.is_ranged && arm_breaker_s && e.morale != MORALE_FLEEING && (e.body_arm + e.head_arm) >= 180 {
                24.0 * hc.max(0.30)
            } else {
                0.0
            };
            let flee_pen = if n_active_foes > 0 && e.morale == MORALE_FLEEING && ehp < (e.hp as f32) {
                45.0
            } else {
                0.0
            };
            let focus_b = if living_tactics && is_side_focus_target(b, side, fi) {
                18.0 * hc.max(0.25)
            } else {
                0.0
            };
            let g83_crack_b = if (b.g83_tac_mask & 1) != 0 && regime != REGIME_ENEMY_AGGRO && a.faction == 1 {
                let is_crk = (e.body_arm_max > 50 && e.body_arm <= 55)
                    || (e.body_arm_max >= 130 && (e.body_arm as i32) * 100 <= (e.body_arm_max as i32) * 45);
                if is_crk {
                    (20.0 + if e.hp_pct() <= 0.80 && !e.is_stunned() { 10.0 } else { 0.0 }) * hc.max(0.25)
                } else {
                    0.0
                }
            } else {
                0.0
            };
            let sh_lodge_b = if lodges_sh { throw_spear_shield_worth(&a, e) * hc } else { 0.0 };
            let ev = (ehp + earm * 0.32 + kill_b + followup) * hc * hvt_m * net_m
                + sh_lodge_b
                + enemy_threat_score(e) * 0.45
                + regen_focus_b * hc.max(0.25)
                + aggro_focus_b
                + ranged_hvt_b
                + arm_break_b
                + focus_b
                + g83_crack_b
                - flee_pen
                - rip_pen_s
                - ff_ally_pen_s;
            let cav_w = if b.has_own_ai(uid) {
                crate::policy::cavalry_weight(b, uid, fi, &pri)
            } else if !b.is_mirror && e.mount.is_cavalry() && crate::combat::anti_cavalry(&a, &pri).0 >= 1.25 {
                1.12
            } else {
                1.0
            };
            let ev = if ev > 0.0 { ev * cav_w } else { ev };
            if ev > best_ev {
                best_ev = ev;
                best_ti = Some(fi);
            }
        }
        if pri.is_ranged && my_zoc == 0 && a.skills & SK_AIMED_SHOT != 0 && !b.has_own_ai(uid) && !b.is_mirror && !a.enemy_reply {
            if let Some(c) = crate::policy::bow::choose(b,uid,foes,best_ti,&pri) {
                super::record_regime_probe(c);
                if crate::policy::execute_candidate_rs(b,uid,&c,REGIME_NO_FALLBACK) == 1 {return Some(1);}
            }
        }
        if let Some(ti) = best_ti {
            if crate::policy::strike_by_worth(b, uid) {
                return Some(1);
            }
            // Gen 88 Round 6 (#88): prefer `rf_great_cleave` / `rf_heavy_cleave` when it deals strictly higher damage or bleed execution!
            if let Some(p_clv) = r6_cleave_prof {
                let d_ti = b.map.tile_dist(a.tile, b.actors[ti].tile);
                if d_ti >= p_clv.min_r && d_ti <= p_clv.max_r && !pri.is_ranged {
                    let (ehp_p, earm_p) = expected_damage_against(b, uid, ti, &pri);
                    let (ehp_c, earm_c) = expected_damage_against(b, uid, ti, &p_clv);
                    let bleed_b = if (b.actors[ti].flags & FL_IMM_BLEED) == 0 && b.actors[ti].body_arm <= 80 { 8.0 } else { 0.0 };
                    if ehp_c + earm_c * 0.35 + bleed_b > ehp_p + earm_p * 0.35 {
                        execute_attack(b, uid, ti, &p_clv);
                        return Some(1);
                    }
                }
            }
            if !pri.is_zombie_orc_bite {
                let atk_slot = a.primary_attack_slot_idx().map_or(-1, |i| i as i8);
                super::record_regime_probe(CandidateAction::with_slot(
                    ATTACK_PRIMARY_KIND,
                    atk_slot,
                    b.actors[ti].tile,
                    ti as i16,
                    100,
                ));
            }
            let ti = crate::policy::aim(b, uid, ti);
            let blow = crate::policy::blow_against(b, uid, ti, pri);
            execute_attack(b, uid, ti, &blow);
            return Some(1);
        }
        if my_zoc >= 1 && !pri.is_ranged && riposte_vetoed_any_s {
            // All reachable melee targets are active Riposte threats at unsafe hit chance:
            // raise Shieldwall if shielded & affordable, otherwise Wait (Phase 1) or cleanly Hold/Pass (Phase 2).
            let skip_sw_rip = adj_unhold_fling && my_zoc == 1 && (a.effects & EFF_INDOMITABLE) == 0;
            if !skip_sw_rip && a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0
                && a.ap >= sw_ap_s && a.can_afford_skill_fat(sw_fat_s)
            {
                b.actors[uid].ap -= sw_ap_s;
                b.actors[uid].pay_action_fatigue(sw_fat_s);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
                return Some(1);
            }
            if a.wait_spent == 0 && (a.perks & PERK_DECISIVE) == 0 && b.tq_head < b.tq_tail {
                return Some(2);
            }
            b.actors[uid].ap = 0;
            b.actors[uid].is_turn_done = 1;
            on_actor_turn_end(b, uid);
            return Some(0);
        }
    }

    // 9. Shieldwall / Spearwall aligned with Gen 84 Live-Replay Diff (#08/#09/#10/#11/#15):
    // - Never waste AP on Shieldwall in a 1v1 against an adjacent Unhold (SK_FLING_BACK strips Shieldwall)
    // - Enemy Ancient Undead & shielded frontline infantry proactively phalanx-Shieldwall when closing (min_ed <= 3)
    // - Player base_plan_a Spearwall uses exact 30 Fat and conservative R<=3 multi-foe trigger (eliminates 98/106 spam!)
    let skip_sw_g83_eg = (b.g83_tac_mask & 4) != 0 && regime != REGIME_ENEMY_AGGRO && a.faction == 1
        && (foes.len() <= 2 || (b.round >= 16 && foes.len() <= 3)) && a.hp_pct() >= 0.48
        && a.uses_fatigue() && a.fat + sw_fat_s + 18 > a.fat_max;
    if !skip_sw_vs_unhold && !skip_sw_g83_eg && a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0 && a.ap >= sw_ap_s && a.can_afford_skill_fat(sw_fat_s) {
        let (sw_imm_m, sw_in_rng_s) = if !b.has_own_ai(uid) && my_zoc == 0 {
            shieldwall_precontact_threat(b, uid, foes)
        } else {
            (false, 0)
        };
        let enemy_phalanx_sw = b.has_own_ai(uid) && (
            ((a.flags & FL_SKELETON) != 0 && min_ed <= 4)
            || ((a.flags & FL_SKELETON) == 0
                && (my_zoc >= 1 || min_ed == 3 || (min_ed == 2 && a.ap < 2 + pri.ap_cost))
                && a.can_afford_skill_fat(sw_fat_s + 12))
        );
        let healthy_1v1_sw_spam = !b.has_own_ai(uid) && crate::policy::is_healthy_1v1_nonburst_shieldwall_spam(b, uid, foes, my_zoc);
        let starves_atk_sw = crate::policy::shieldwall_starves_valuable_attack_rs(b, uid, foes, my_zoc, sw_ap_s, sw_fat_s);
        let player_live_sw = !b.has_own_ai(uid) && !low_val_sw && (
            my_zoc >= 2
            || (my_zoc == 1
                && !healthy_1v1_sw_spam
                && !(starves_atk_sw && !has_adj_uphill_melee)
                && (a.hp_pct() < 0.72
                    || a.ap < pri.ap_cost
                    || has_adj_uphill_melee
                    || unacted_melee_within_3 >= 2))
            || (my_zoc == 0
                && (sw_in_rng_s >= 3 || (b.round >= 2 && sw_imm_m && a.hp_pct() < 0.80))
                && a.can_afford_skill_fat(sw_fat_s + 20))
        );
        if enemy_phalanx_sw || player_live_sw || (b.has_own_ai(uid) && my_zoc >= 1) {
            b.actors[uid].ap -= sw_ap_s;
            b.actors[uid].pay_action_fatigue(sw_fat_s);
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SHIELDWALL;
            return Some(1);
        }
    }
    let (spw_ap, spw_fat) = a.slot_ap_fat(SSID_SPEARWALL, 4, 30);
    if (a.skills & SK_SPEARWALL) != 0 && !crate::policy::wall_is_pointless(b, uid)
        && (a.effects & EFF_SPEARWALL) == 0 && my_zoc == 0 && a.ap >= spw_ap
        && a.can_afford_skill_fat(spw_fat)
    {
        let spw = evaluate_spearwall_potential_rs(b, uid);
        let spw_ok = if !b.has_own_ai(uid) {
            // In open-field squad battles, intelligent humanoids/skeletons route around Spearwall rather than charging into it;
            // only auto-cast default `base` Spearwall vs rushers (Zombies/Beasts/Chargers), on chokes/high ground, or in <=2-man stands.
            let has_spw_val_ctx = spw.unscreened_rusher_total >= 1
                || spw.on_choke_or_high_ground
                || spw.n_living_allies <= 2;
            spw.valid_for_cand
                && has_spw_val_ctx
                && b.round <= 3
                && min_ed >= 2
                && min_ed <= 3
                && (spw.unscreened_total >= 2
                    || (spw.engaged_allies_pre == 0 && spw.unscreened_dist2 >= 1 && spw.has_charger_or_beast_threat))
                && a.can_afford_skill_fat(spw_fat + 10)
        } else {
            spw.open_facing_hexes >= 1
                && spw.unscreened_total >= 1
                && (spw.engaged_allies_pre == 0 || spw.unscreened_dist2 >= 1 || spw.unscreened_charger_dist3 >= 1)
                && min_ed >= 2
                && min_ed <= 3
        };
        if spw_ok {
            b.actors[uid].ap -= spw_ap;
            b.actors[uid].pay_action_fatigue(spw_fat);
            b.actors[uid].used_skill = 1;
            b.actors[uid].effects |= EFF_SPEARWALL;
            return Some(1);
        }
    }
    None
}
