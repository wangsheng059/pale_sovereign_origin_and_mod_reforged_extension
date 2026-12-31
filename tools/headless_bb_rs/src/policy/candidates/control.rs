//! Defensive actions, positioning skills and control options.

use super::*;

pub(super) fn break_free_candidate(a: &FlatActor) -> Option<CandidateAction> {
    if !a.is_rooted() || a.is_live_slot_root_unusable(SSID_BREAK_FREE) {
        return None;
    }
    let slot = a.find_skill_slot_idx(SSID_BREAK_FREE).map_or(-1, |i| i as i8);
    let (ap, fat) = a.slot_ap_fat(SSID_BREAK_FREE, if a.effects2 & EFF2_ANGLER_NET_6AP != 0 { 6 } else { 4 }, 15);
    (a.ap >= ap && a.can_afford_skill_fat(fat)).then(|| CandidateAction::with_slot(BREAK_FREE_KIND, slot, a.tile, -1, 90))
}

pub(super) fn add_defensive_actions(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
) -> i16 {
    let CandidateContext {
        b,
        uid,
        a,
        side,
        my_zoc,
        foes,
        n_active_foes,
        has_orc_charger_threat,
        has_beast_rush_threat,
        min_charger_d,
        is_wide_enum,
        ..
    } = *ctx;

    // 2. Indomitable / Adrenaline / Shieldwall / Spearwall (all unified on `slot_ap_fat`!)
    let ind_slot = a.find_skill_slot_idx(SSID_INDOMITABLE).map_or(-1, |i| i as i8);
    let (ind_ap_c, ind_fat_c) = a.slot_ap_fat(SSID_INDOMITABLE, 5, 25);
    if (a.skills & SK_INDOMITABLE) != 0 && (a.effects & EFF_INDOMITABLE) == 0 && !a.is_live_slot_root_unusable(SSID_INDOMITABLE)
        && a.ap >= ind_ap_c && a.can_afford_skill_fat(ind_fat_c)
    {
        let pre_charge_brace = my_zoc == 0 && min_charger_d >= 2 && min_charger_d <= 5;
        if my_zoc >= 1 || a.berserk_spent != 0 || a.hp_pct() < 0.75 || pre_charge_brace {
            push_cand_dedup(alts, CandidateAction::with_slot(
                3,
                ind_slot,
                a.tile,
                -1,
                if a.berserk_spent != 0 || my_zoc >= 2 || pre_charge_brace { 92 } else { 76 },
            ));
        } else if is_wide_enum {
            push_cand_dedup(alts, CandidateAction::with_slot(3, ind_slot, a.tile, -1, 32));
        }
    }
    let adr_slot = a.find_skill_slot_idx(SSID_ADRENALINE).map_or(-1, |i| i as i8);
    let (adr_ap_c, adr_fat_c) = a.slot_ap_fat(SSID_ADRENALINE, 1, 20);
    if (a.skills & SK_ADRENALINE) != 0 && (a.effects & EFF_ADRENALINE) == 0 && !a.is_live_slot_root_unusable(SSID_ADRENALINE)
        && a.ap >= adr_ap_c && a.can_afford_skill_fat(adr_fat_c)
    {
        let pri_adr = AttackProfile::primary_of(&a);
        let can_atk_now = a.ap >= pri_adr.ap_cost && a.can_afford_skill_fat(pri_adr.fat_cost);
        let adr_starves_atk = can_atk_now
            && (my_zoc >= 1 || foes.iter().any(|&fi| {
                let fe = &b.actors[fi];
                fe.alive() && fe.tile >= 0 && b.map.tile_dist(a.tile, fe.tile) <= pri_adr.max_r
            }))
            && (a.ap - adr_ap_c < pri_adr.ap_cost || !a.can_afford_skill_fat(adr_fat_c + pri_adr.fat_cost));
        // Snow / swamp aware next-turn initiative & step-plus-attack window check for d == 2 pre-contact Adrenaline.
        let my_next_init = a.stat_initiative() + (a.fat.min(a.fat_rec.max(0)) as f32) * if (a.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
        let mut d2_window_ok = false;
        let mut d2_blocked_by_terrain = false;
        if my_zoc == 0 && a.ap <= 3 && a.tile >= 0 {
            let a_lvl = b.map.levels[a.tile as usize];
            for &fi in foes {
                let fe = &b.actors[fi];
                if !fe.alive() || fe.tile < 0 || fe.morale == MORALE_FLEEING || fe.is_ranged() {
                    continue;
                }
                if b.map.tile_dist(a.tile, fe.tile) != 2 {
                    continue;
                }
                let foe_next_init = fe.stat_initiative() + (fe.fat.min(fe.fat_rec.max(0)) as f32) * if (fe.perks & PERK_RELENTLESS) != 0 { 0.5 } else { 1.0 };
                let mut best_step_ap = 99i16;
                let mut best_step_fat = 99i16;
                for dir in 0..6 {
                    let mid = b.map.neighbors[a.tile as usize][dir];
                    if mid < 0 || b.map.static_blocked[mid as usize] != 0 || b.occ_actor[mid as usize] >= 0 {
                        continue;
                    }
                    if b.map.tile_dist(mid, fe.tile) == 1 && (b.map.levels[mid as usize] - a_lvl).abs() <= 1 && (b.map.levels[fe.tile as usize] - b.map.levels[mid as usize]).abs() <= 1 {
                        let (sap, sfat) = b.front_step_cost(&a,a.tile,mid,a.step_ap_fat(b.map.bad_terrain[mid as usize], b.map.levels[mid as usize] - a_lvl));
                        if sap < best_step_ap || (sap == best_step_ap && sfat < best_step_fat) {
                            best_step_ap = sap;
                            best_step_fat = sfat;
                        }
                    }
                }
                if best_step_ap < 99 {
                    let fat_next = (a.fat_max - a.fat).max(0) - adr_fat_c + a.fat_rec.max(0);
                    if best_step_ap + pri_adr.ap_cost <= a.ap_max && fat_next >= best_step_fat + pri_adr.fat_cost {
                        if foe_next_init >= my_next_init - 5.0 {
                            d2_window_ok = true;
                        }
                    } else {
                        d2_blocked_by_terrain = true;
                    }
                }
            }
        }
        if a.berserk_spent != 0 && !adr_starves_atk {
            push_cand_dedup(alts, CandidateAction::with_slot(4, adr_slot, a.tile, -1, 86));
        } else if my_zoc >= 1 && !adr_starves_atk {
            push_cand_dedup(alts, CandidateAction::with_slot(4, adr_slot, a.tile, -1, 70));
        } else if d2_window_ok && !adr_starves_atk {
            push_cand_dedup(alts, CandidateAction::with_slot(4, adr_slot, a.tile, -1, 74));
        } else if is_wide_enum && !d2_blocked_by_terrain && !adr_starves_atk {
            push_cand_dedup(alts, CandidateAction::with_slot(4, adr_slot, a.tile, -1, 34));
        }
    }
    let sw_slot = a.find_skill_slot_idx(SSID_SHIELDWALL).map_or(-1, |i| i as i8);
    let (sw_ap_c, sw_fat_c) = shieldwall_costs(b, uid);
    if a.has_shield() && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0
        && a.ap >= sw_ap_c && a.can_afford_skill_fat(sw_fat_c)
    {
        let (sw_imm_m, sw_in_rng_s) = if my_zoc == 0 {
            shieldwall_precontact_threat(b, uid, foes)
        } else {
            (false, 0)
        };
        let sw_precontact_ok = sw_imm_m
            || sw_in_rng_s >= 3
            || (sw_in_rng_s >= 2 && (a.hp_pct() < 0.80 || a.sh_rdef < 15 || b.squad_line_anchor == 2));
        let low_val_sw_c = crate::policy::is_low_value_shieldwall_rs(b, uid, foes, my_zoc);
        let pri_ap_sw_c = AttackProfile::primary_of(&a).ap_cost;
        let healthy_1v1_sw_spam = a.ap >= pri_ap_sw_c
            && crate::policy::is_healthy_1v1_nonburst_shieldwall_spam(b, uid, foes, my_zoc);
        let starves_atk_sw_c = crate::policy::shieldwall_starves_valuable_attack_rs(
            b,
            uid,
            foes,
            my_zoc,
            sw_ap_c,
            sw_fat_c,
        );
        if !low_val_sw_c && !healthy_1v1_sw_spam && (my_zoc >= 1 || sw_precontact_ok) {
            let sw_high_pressure = my_zoc >= 2
                || (my_zoc == 1 && a.tile >= 0 && {
                    let a_lvl_sw = b.map.levels[a.tile as usize];
                    foes.iter().any(|&fi| {
                        let fe = &b.actors[fi];
                        if !fe.alive()
                            || fe.tile < 0
                            || fe.morale == MORALE_FLEEING
                            || fe.is_stunned()
                            || fe.disarm_turns > 0
                            || fe.is_ranged()
                        {
                            return false;
                        }
                        let df = b.map.tile_dist(a.tile, fe.tile);
                        let fe_lvl = b.map.levels[fe.tile as usize];
                        let adj_uphill = df == 1 && fe_lvl > a_lvl_sw && (fe_lvl - a_lvl_sw).abs() <= 1;
                        let reach2_pole = df == 2
                            && (fe_lvl - a_lvl_sw).abs() <= 1
                            && (fe.pri_max_r >= 2 || AttackProfile::primary_of(fe).max_r >= 2);
                        adj_uphill || reach2_pole
                    })
                });
            if !sw_high_pressure && starves_atk_sw_c {
                if ctx.is_unpruned_audit {
                    push_cand_dedup(alts, CandidateAction::with_slot(5, sw_slot, a.tile, -1, 30));
                }
            } else {
                let sw_prio = if my_zoc >= 1 {
                    if sw_high_pressure { 93 } else { 88 }
                } else if sw_imm_m {
                    85
                } else {
                    73
                };
                push_cand_dedup(alts, CandidateAction::with_slot(5, sw_slot, a.tile, -1, sw_prio));
            }
        }
    }
    // 2b. Gen 87 Pillar 0 #5: 1:1 Spearwall (`kind=35`) geometric parity with Squirrel `evaluateSpearwallPotential`
    // (ally screening exclusion, open facing neighbor, and post-contact tightening when `engaged_allies_pre > 0`).
    let spw_slot = a.find_skill_slot_idx(SSID_SPEARWALL).map_or(-1, |i| i as i8);
    let (spw_ap_c, spw_fat_c) = a.slot_ap_fat(SSID_SPEARWALL, 4, 30);
    if (a.skills & SK_SPEARWALL) != 0 && (a.effects & EFF_SPEARWALL) == 0 && my_zoc == 0
        && a.ap >= spw_ap_c && a.can_afford_skill_fat(spw_fat_c)
    {
        let spw_pot = evaluate_spearwall_potential_rs(b, uid);
        if spw_pot.valid_for_cand {
            let spw_prio = if has_orc_charger_threat || has_beast_rush_threat || spw_pot.has_charger_or_beast_threat || spw_pot.unscreened_rusher_total >= 1 || b.squad_line_anchor == 2 {
                93
            } else if spw_pot.on_choke_or_high_ground {
                82
            } else {
                64
            };
            push_cand_dedup(alts, CandidateAction::with_slot(35, spw_slot, a.tile, -1, spw_prio));
        }
    }
    // 2c. Standalone Atomic Candidates for Break Free (61), Reload (58), Passing Step (59), and Hold Steady (60)
    if let Some(break_free) = break_free_candidate(&a) {
        push_cand_dedup(alts, break_free);
    }
    if (a.skills & SK_RELOAD) != 0
        && (a.flags & FL_IS_LOADED) == 0
        && !is_ranged_ammo_depleted(&a)
        && my_zoc == 0
    {
        let is_fa_rl = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let rl_ssid = if is_fa_rl { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD };
        if !a.is_live_slot_root_unusable(rl_ssid) {
            let rl_slot = a.find_skill_slot_idx(rl_ssid).map_or(-1, |i| i as i8);
            let (rl_ap_c, rl_fat_c) = if is_fa_rl {
                a.slot_ap_fat(SSID_RELOAD_HANDGONNE, 6, 15)
            } else {
                a.slot_ap_fat(SSID_RELOAD, 4, 15)
            };
            if a.ap >= rl_ap_c && a.can_afford_skill_fat(rl_fat_c) {
                push_cand_dedup(alts, CandidateAction::with_slot(RELOAD_KIND, rl_slot, a.tile, -1, 92));
            }
        }
    }
    // Gen 88 (#38 & #39): standing-tile cost (dl=0) & strict frontline dispatch order: gain_ground -> passing_step -> move_under_cover
    let has_gg_skill = (a.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0
        && !a.is_rooted()
        && a.n_gain_ground_tiles > 0
        && !a.is_live_slot_root_unusable(SSID_GAIN_GROUND);
    let has_ps_skill = a.passing_step_ready != 0
        && (a.skills & SK_PASSING_STEP) != 0
        && !a.is_rooted()
        && !a.has_shield()
        && !a.is_live_slot_root_unusable(SSID_PASSING_STEP);
    let has_mc_skill = !a.is_rooted()
        && (a.move_under_cover_ready != 0
            || ((a.tac_abil_mask & TAC_RF_MOVE_UNDER_COVER) != 0 && (a.effects & EFF_COVERED_BY_ALLY) != 0))
        && !a.is_live_slot_root_unusable(SSID_MOVE_UNDER_COVER);
    if has_gg_skill || has_ps_skill || has_mc_skill {
        let overwhelming_ps = is_overwhelming_endgame_mopup(b, side, foes, n_active_foes);
        let mut ps_items: Vec<(f32, i16, i8, i16)> = Vec::new();
        let gg_slot = a.find_skill_slot_idx(SSID_GAIN_GROUND).map_or(-1, |i| i as i8);
        let ps_slot = a.find_skill_slot_idx(SSID_PASSING_STEP).map_or(-1, |i| i as i8);
        let mc_slot = a.find_skill_slot_idx(SSID_MOVE_UNDER_COVER).map_or(-1, |i| i as i8);
        let cur_lvl_ps = b.map.levels[a.tile as usize];
        let a_pri_ps = AttackProfile::primary_of(&a);
        let pri_ap_ps = if a_pri_ps.is_ranged { (a.pri_ap as i16).max(4) } else { a_pri_ps.ap_cost.max(1) };
        let cur_bad_ps = b.map.movement_key(a.tile as usize);
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb < 0
                || b.occ_actor[nb as usize] >= 0
                || b.map.static_blocked[nb as usize] != 0
                || (b.map.levels[nb as usize] - cur_lvl_ps).abs() > 1
            {
                continue;
            }
            let mode: u8 = if has_gg_skill && a.has_gain_ground_tile(nb) {
                1
            } else if has_ps_skill && has_adjacent_hostile_within_lvl1(b, nb, side) {
                2
            } else if has_mc_skill {
                3
            } else {
                0
            };
            if mode == 0 {
                continue;
            }
            let (ps_ap, ps_fat) = a.passing_step_mode_ap_fat(cur_bad_ps, mode);
            let mode_slot = match mode {
                1 => gg_slot,
                2 => ps_slot,
                _ => mc_slot,
            };
            if a.ap >= ps_ap && a.can_afford_skill_fat(ps_fat) {
                let nz = zoc_count_at(b, nb, side);
                let rem_ap = a.ap - ps_ap;
                let rem_fat = if a.is_uc_deathless() {
                    (a.fat_max - (a.fat + ps_fat) - 1).max(0)
                } else if a.uses_fatigue() {
                    (a.fat_max - (a.fat + ps_fat)).max(0)
                } else {
                    999
                };
                let risky = (nz>=3 && rem_ap<pri_ap_ps) || (mode==1 || mode==2)
                    && is_unshielded_encirclement_pocket_rs(b, uid, nb, rem_ap, rem_fat, pri_ap_ps, foes, overwhelming_ps);
                // A native enemy can choose a risky step. Preserve the player
                // safety rule and leave the dangerous option last for the enemy.
                if risky && (!b.has_own_ai(uid) || b.is_mirror) { continue; }
                let nb_lvl = b.map.levels[nb as usize];
                let mut reach2_threats = 0i32;
                for &fi in foes {
                    let e = &b.actors[fi];
                    if !e.is_ranged()
                        && e.morale != MORALE_FLEEING
                        && !e.is_stunned()
                        && e.disarm_turns == 0
                        && b.map.tile_dist(nb, e.tile) == 2
                        && (b.map.levels[e.tile as usize] - nb_lvl).abs() <= 1
                        && (e.pri_max_r >= 2 || (e.skills & (SK_HOOK | SK_REPEL)) != 0 || AttackProfile::primary_of(e).max_r >= 2)
                    {
                        reach2_threats += 1;
                    }
                }
                let mut sc = ((nb_lvl - cur_lvl_ps) as f32) * 18.0;
                if mode == 1 {
                    sc += 28.0;
                }
                if my_zoc >= 2 && nz < my_zoc {
                    sc += ((my_zoc - nz) as f32) * 32.0;
                }
                if rem_ap >= pri_ap_ps && a.can_afford_skill_fat(ps_fat + a_pri_ps.fat_cost) {
                    for &fi in foes {
                        let e = &b.actors[fi];
                        if b.map.tile_dist(nb, e.tile) == 1
                            && (nb_lvl - b.map.levels[e.tile as usize]).abs() <= 1
                        {
                            let hvt_b = if e.is_ranged() || (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 36.0 } else { 0.0 };
                            let kill_b = if !a_pri_ps.is_ranged && can_one_shot_kill_from_tile_rs(b, uid, nb, fi, &a_pri_ps) {
                                42.0
                            } else {
                                0.0
                            };
                            sc += (1.0 - e.hp_pct()) * 35.0 + hvt_b + kill_b;
                        }
                    }
                }
                sc -= (nz as f32) * 10.0 + (reach2_threats as f32) * 14.0;
                let base_prio: i16 = if rem_ap >= pri_ap_ps || (my_zoc >= 2 && nz < my_zoc) || mode == 3 {
                    91
                } else {
                    74
                };
                ps_items.push((sc-if risky {180.}else{0.}, nb, mode_slot, if risky{30}else{base_prio}));
            }
        }
        ps_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
        for (idx, &(_, tile, mslot, bprio)) in ps_items.iter().take(2).enumerate() {
            push_cand_dedup(alts, CandidateAction::with_slot(PASSING_STEP_KIND, mslot, tile, -1, bprio - (idx as i16) * 7));
        }
    }
    if (a.skills & SK_HOLD_STEADY) != 0
        && (a.effects & EFF_HOLD_STEADY) == 0
        && !a.is_live_slot_root_unusable(SSID_HOLD_STEADY)
    {
        let hs_slot = a.find_skill_slot_idx(SSID_HOLD_STEADY).map_or(-1, |i| i as i8);
        let (hs_ap_c, hs_fat_c) = a.slot_ap_fat(SSID_HOLD_STEADY, 7, 30);
        if a.ap >= hs_ap_c && a.can_afford_skill_fat(hs_fat_c) {
            let mut n_eligible = 0i32;
            let mut n_threatened = 0i32;
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && al.morale != MORALE_FLEEING
                    && !al.is_stunned()
                    && al.tile >= 0
                    && b.map.tile_dist(a.tile, al.tile) <= 4
                {
                    n_eligible += 1;
                    let az = zoc_count_at(b, al.tile, side);
                    let near_cc_or_chg = foes.iter().any(|&fi| {
                        let e = &b.actors[fi];
                        let df = b.map.tile_dist(al.tile, e.tile);
                        df <= 3
                            && ((e.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
                                || (e.effects & EFF_UNHOLD_RACIAL) != 0
                                || (e.skills & (SK_STUN | SK_KNOCK_BACK | SK_HOOK | SK_FLING_BACK)) != 0)
                    });
                    if az >= 1 || (!al.is_undead() && al.morale <= MORALE_WAVERING) || near_cc_or_chg {
                        n_threatened += 1;
                    }
                }
            }
            if n_eligible >= 2 && n_threatened >= 1 {
                push_cand_dedup(alts, CandidateAction::with_slot(
                    HOLD_STEADY_KIND,
                    hs_slot,
                    a.tile,
                    -1,
                    if n_threatened >= 3 { 92 } else { 86 },
                ));
            }
        }
    }
    sw_ap_c
}

pub(super) fn add_control_actions(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
) {
    let CandidateContext {
        b, uid, a, side, my_zoc, foes, n_active_foes, is_wide_enum, is_unpruned_audit, ..
    } = *ctx;
    let tgt_cap = if is_wide_enum { usize::MAX } else { 2 };
    let overwhelming_mopup = is_overwhelming_endgame_mopup(b, side, foes, n_active_foes);

    // 3. Throw Net (per-slot concrete binding when equipped; bag fallback keeps slot_idx = -1)
    let def_net_rmax = if (a.perks2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
    let (net_slots, n_net_slots) = a.matching_skill_slot_indices(&[SSID_THROW_NET]);
    let can_bag_net = (a.flags & FL_BAG_NET) != 0
        && !a.has_shield()
        && (!a.is_2h() || (a.perks & PERK_QUICK_HANDS) != 0 || a.bag_net_cost[0] >= 0);
    if n_net_slots > 0 {
        for &si in &net_slots[..n_net_slots] {
            if a.is_live_slot_idx_root_unusable(si) {
                continue;
            }
            let (net_ap, net_fat) = a.slot_ap_fat_by_idx(si);
            let (net_rmin, net_rmax) = a.slot_range_by_idx(si, 1, def_net_rmax);
            if a.ap >= net_ap && a.can_afford_skill_fat(net_fat) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                let mut wide_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, Some(si), SSID_THROW_NET, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    let is_swarm_fodder = !e.is_airborne() && e.hp_max <= 70 && (e.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) == 0 && (e.effects & EFF_CHAMPION) == 0;
                    if can_net_target(e) {
                        let d = b.map.tile_dist(a.tile, e.tile);
                        let max_dl = if e.is_airborne() { 2 } else { 1 };
                        let los_ok = !e.is_airborne() || has_los_actors(b, uid, a.tile, fi, e.tile);
                        if d >= net_rmin && d <= net_rmax && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= max_dl && los_ok {
                            let bsk_b = if (e.flags2 & FL2_IS_ORC_BERSERKER) != 0 { 45.0 } else { 0.0 };
                            let sc = if e.is_airborne() {
                                let hc = net_hitchance_vs_airborne(b, uid, fi) as f32 * 0.01;
                                hc * (enemy_threat_score(e) + 75.0)
                            } else {
                                enemy_threat_score(e) + bsk_b
                            };
                            if !is_swarm_fodder {
                                items.push((sc, fi as i16));
                            } else if is_wide_enum {
                                wide_items.push((sc, fi as i16));
                            }
                        }
                    }
                }
                push_top_targets_slot(alts, &mut items, tgt_cap, 6, si as i8, a.tile, 96, 10);
                if is_wide_enum && !wide_items.is_empty() {
                    push_top_targets_slot(alts, &mut wide_items, usize::MAX, 6, si as i8, a.tile, 40, 2);
                }
            }
        }
    } else if ((a.skills & SK_THROW_NET) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0) || can_bag_net {
        let eq_net = (a.skills & SK_THROW_NET) != 0;
        let (sw_ap, net_ap, net_fat) = if eq_net {
            let def_nf = if (a.perks & PERK_MAST_THROWING) != 0 { 19 } else { 25 };
            let (na, nf) = a.slot_ap_fat(SSID_THROW_NET, 5, def_nf);
            (0i16, na, nf)
        } else {
            a.bag_net_ap_fat()
        };
        let (net_rmin, net_rmax) = a.slot_range(SSID_THROW_NET, 1, def_net_rmax);
        if a.ap >= sw_ap + net_ap && a.can_afford_skill_fat(net_fat) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            let mut wide_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if eq_net && !b.is_root_skill_target_ok(uid, None, SSID_THROW_NET, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                let is_swarm_fodder = !e.is_airborne() && e.hp_max <= 70 && (e.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) == 0 && (e.effects & EFF_CHAMPION) == 0;
                if can_net_target(e) {
                    let d = b.map.tile_dist(a.tile, e.tile);
                    let max_dl = if e.is_airborne() { 2 } else { 1 };
                    let los_ok = !e.is_airborne() || has_los_actors(b, uid, a.tile, fi, e.tile);
                    if d >= net_rmin && d <= net_rmax && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= max_dl && los_ok {
                        let bsk_b = if (e.flags2 & FL2_IS_ORC_BERSERKER) != 0 { 45.0 } else { 0.0 };
                        let sc = if e.is_airborne() {
                            let hc = net_hitchance_vs_airborne(b, uid, fi) as f32 * 0.01;
                            hc * (enemy_threat_score(e) + 75.0)
                        } else {
                            enemy_threat_score(e) + bsk_b
                        };
                        if !is_swarm_fodder {
                            items.push((sc, fi as i16));
                        } else if is_wide_enum {
                            wide_items.push((sc, fi as i16));
                        }
                    }
                }
            }
            push_top_targets(alts, &mut items, tgt_cap, 6, a.tile, 96, 10);
            if is_wide_enum && !wide_items.is_empty() {
                push_top_targets(alts, &mut wide_items, usize::MAX, 6, a.tile, 40, 2);
            }
        }
    }
    // 3b. Gen 88 (#56): Reforged `actives.rf_net_pull` (`RF_NET_PULL_KIND = 85`, 6/25, exact d=2, auto-hit pull + 6 AP net + Stagger)
    let (np_slots, n_np_slots) = a.matching_skill_slot_indices(&[SSID_RF_NET_PULL]);
    if n_np_slots > 0 || ((a.tac_abil_mask & TAC_RF_NET_PULL) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0) {
        let iter_n = if n_np_slots > 0 { n_np_slots } else { 1 };
        let user_lvl = b.map.levels[a.tile as usize];
        for k in 0..iter_n {
            let slot_opt = if n_np_slots > 0 { Some(np_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) {
                    continue;
                }
            }
            let (np_ap, np_fat) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_RF_NET_PULL, 6, 25),
            };
            let (np_rmin, np_rmax) = match slot_opt {
                Some(si) => a.slot_range_by_idx(si, 2, 2),
                None => a.slot_range(SSID_RF_NET_PULL, 2, 2),
            };
            if a.ap >= np_ap && a.can_afford_skill_fat(np_fat) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_RF_NET_PULL, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if a.is_airborne() || e.is_airborne() {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if !e.is_rooted()
                        && (e.flags & FL_IMM_ROOT) == 0 && !e.resists_pull()
                        && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                        && e.base_reach < 9
                        && d >= np_rmin
                        && d <= np_rmax
                        && (user_lvl - b.map.levels[e.tile as usize]).abs() <= 1
                    {
                        let has_pull = (0..6).any(|dir| {
                            let nb = b.map.neighbors[a.tile as usize][dir];
                            nb >= 0
                                && (nb as usize) < b.map.n_tiles
                                && b.occ_actor[nb as usize] < 0
                                && b.map.static_blocked[nb as usize] == 0
                                && b.map.levels[nb as usize] <= user_lvl
                                && b.map.tile_dist(nb, e.tile) == 1
                        });
                        if has_pull {
                            let s = enemy_threat_score(e) + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 40.0 } else { 15.0 };
                            items.push((s, fi as i16));
                        }
                    }
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                push_top_targets_slot(alts, &mut items, tgt_cap, RF_NET_PULL_KIND, s_idx, a.tile, 95, 9);
            }
        }
    }
    // 4. Stun (`kind=8`): iterate EVERY concrete `SSID_STUN` / `SSID_PALE_HEAVY_STOMP` slot independently so
    //    `knock_out`, `strike_down`, and `pale_heavy_stomp` never cross-pollinate costs, damage, or skill IDs!
    {
        let (st_slots, n_st_slots) = a.matching_skill_slot_indices(&[SSID_STUN, SSID_PALE_HEAVY_STOMP]);
        if n_st_slots > 0 {
            for &si in &st_slots[..n_st_slots] {
                let sl_ssid = a.skill_slots[si].ssid;
                let is_stomp = sl_ssid == SSID_PALE_HEAVY_STOMP;
                if !is_stomp && a.disarm_turns != 0 {
                    continue;
                }
                if a.is_live_slot_idx_root_unusable(si) {
                    continue;
                }
                let (ap_st, fat_st) = a.slot_ap_fat_by_idx(si);
                let (rmin_st, rmax_st) = a.slot_range_by_idx(si, 1, 1);
                if a.ap >= ap_st && a.can_afford_skill_fat(fat_st) {
                    let mut items: Vec<(f32, i16)> = Vec::new();
                    for &fi in foes {
                        if !b.is_root_skill_target_ok(uid, Some(si), sl_ssid, fi) {
                            continue;
                        }
                        let e = &b.actors[fi];
                        if !a.same_layer(e) || (is_stomp && e.is_airborne()) {
                            continue;
                        }
                        let d = b.map.tile_dist(a.tile, e.tile);
                        let can_stun_tgt = !e.is_stunned()
                            && (e.flags & FL_IMM_STUN) == 0
                            && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0;
                        if (can_stun_tgt || is_stomp)
                            && d >= rmin_st
                            && d <= rmax_st
                            && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                        {
                            let st_p = if is_stomp {
                                AttackProfile::pale_heavy_stomp_of(&a, si as i8)
                            } else {
                                let mut p = AttackProfile::primary_of(&a);
                                p.ap_cost = ap_st;
                                p.fat_cost = fat_st;
                                p.dmg_mult *= 0.50;
                                p
                            };
                            let (rv_st, rp_st) = riposte_counter_risk_rs(b, uid, fi, a.tile, &st_p);
                            if rv_st {
                                continue;
                            }
                            let mut sc = enemy_threat_score(e) - rp_st;
                            if is_stomp {
                                let has_adj_splash = (0..6).any(|dir| {
                                    let nb = b.map.neighbors[e.tile as usize][dir];
                                    nb >= 0 && b.occ_actor[nb as usize] >= 0 && {
                                        let ou = b.occ_actor[nb as usize] as usize;
                                        ou != fi && b.actors[ou].alive() && b.actors[ou].side != a.side
                                    }
                                });
                                if can_stun_tgt { sc += 30.0; }
                                if has_adj_splash { sc += 22.0; }
                            }
                            items.push((sc, fi as i16));
                        }
                    }
                    push_top_targets_slot(alts, &mut items, tgt_cap, 8, si as i8, a.tile, 91, 9);
                }
            }
        } else if a.disarm_turns == 0 && (a.skills & SK_STUN) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0 {
            let (ap_st, fat_st) = a.slot_ap_fat(SSID_STUN, if a.is_2h() { 6 } else { 4 }, 25);
            let (rmin_st, rmax_st) = a.slot_range(SSID_STUN, 1, 1);
            if a.ap >= ap_st && a.can_afford_skill_fat(fat_st) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, None, SSID_STUN, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !a.same_layer(e) {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if !e.is_stunned()
                        && (e.flags & FL_IMM_STUN) == 0
                        && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                        && d >= rmin_st
                        && d <= rmax_st
                        && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                    {
                        let mut st_p = AttackProfile::primary_of(&a);
                        st_p.ap_cost = ap_st;
                        st_p.fat_cost = fat_st;
                        st_p.dmg_mult *= 0.50;
                        let (rv_st, rp_st) = riposte_counter_risk_rs(b, uid, fi, a.tile, &st_p);
                        if rv_st {
                            continue;
                        }
                        items.push((enemy_threat_score(e) - rp_st, fi as i16));
                    }
                }
                push_top_targets(alts, &mut items, tgt_cap, 8, a.tile, 91, 9);
            }
        }
    }
    let can_bag_whip = (a.flags & FL_BAG_WHIP) != 0
        && ((!a.is_2h() && !a.has_shield()) || a.bag_dis_cost[0] >= 0);
    if a.disarm_turns == 0 {
        let (dis_slots, n_dis_slots) = a.matching_skill_slot_indices(&[SSID_DISARM]);
        if n_dis_slots > 0 {
            for &si in &dis_slots[..n_dis_slots] {
                if a.is_live_slot_idx_root_unusable(si) {
                    continue;
                }
                let (dis_ap, dis_fat) = a.slot_ap_fat_by_idx(si);
                let (dis_rmin, dis_rmax) = a.slot_range_by_idx(si, 1, 3);
                if a.ap >= dis_ap && a.can_afford_skill_fat(dis_fat) {
                    let mut items: Vec<(f32, i16)> = Vec::new();
                    for &fi in foes {
                        if !b.is_root_skill_target_ok(uid, Some(si), SSID_DISARM, fi) {
                            continue;
                        }
                        let e = &b.actors[fi];
                        if a.same_layer(e) && e.disarm_turns == 0 && (e.flags & FL_IMM_DISARM) == 0 && !e.is_ranged() && e.pri_is_wep != 0 {
                            let d = b.map.tile_dist(a.tile, e.tile);
                            if d >= dis_rmin
                                && d <= dis_rmax
                                && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                                && has_los_actors(b, uid, a.tile, fi, e.tile)
                            {
                                items.push((enemy_threat_score(e), fi as i16));
                            }
                        }
                    }
                    push_top_targets_slot(alts, &mut items, tgt_cap, 7, si as i8, a.tile, 94, 10);
                }
            }
        } else if ((a.skills & SK_DISARM) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0) || can_bag_whip {
            let eq_dis = (a.skills & SK_DISARM) != 0;
            let (sw_ap, dis_ap, dis_fat) = if eq_dis {
                let def_df = if (a.perks & PERK_MAST_CLEAVER) != 0 { 23 } else { 30 };
                let (da, df) = a.slot_ap_fat(SSID_DISARM, 5, def_df);
                (0i16, da, df)
            } else {
                a.bag_disarm_ap_fat()
            };
            let (dis_rmin, dis_rmax) = a.slot_range(SSID_DISARM, 1, 3);
            if a.ap >= sw_ap + dis_ap && a.can_afford_skill_fat(dis_fat) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !eq_dis && !b.bag_disarm_target_ok(uid, fi) { continue; }
                    if eq_dis && !b.is_root_skill_target_ok(uid, None, SSID_DISARM, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if a.same_layer(e) && e.disarm_turns == 0 && (e.flags & FL_IMM_DISARM) == 0 && !e.is_ranged() && e.pri_is_wep != 0 {
                        let d = b.map.tile_dist(a.tile, e.tile);
                        if d >= dis_rmin
                            && d <= dis_rmax
                            && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                            && has_los_actors(b, uid, a.tile, fi, e.tile)
                        {
                            items.push((enemy_threat_score(e), fi as i16));
                        }
                    }
                }
                push_top_targets(alts, &mut items, tgt_cap, 7, a.tile, 94, 10);
            }
        }
    }
    // Shield Bash (`actives.rf_shield_bash`, kind=32): +25% hitchance, 2-turn Daze (-25% dmg/init/fat_max).
    // Never lock heavy Battle Forged shieldbearers out with a 40-fatigue threshold: allow any affordable bash
    // against high-output/dangerous foes, and `fat_rem >= sb_fat_c + 12` against regular foes.
    let (sb_slots, n_sb_slots) = a.matching_skill_slot_indices(&[SSID_SHIELD_BASH]);
    if a.has_shield()
        && (n_sb_slots > 0 || ((a.skills & SK_SHIELD_BASH) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0))
    {
        let iter_n = if n_sb_slots > 0 { n_sb_slots } else { 1 };
        for k in 0..iter_n {
            let slot_opt = if n_sb_slots > 0 { Some(sb_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (sb_ap_c, sb_fat_c) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_SHIELD_BASH, 4, shield_bash_fat(&a)),
            };
            let (sb_rmin_c, sb_rmax_c) = match slot_opt {
                Some(si) => a.slot_range_by_idx(si, 1, 1),
                None => a.slot_range(SSID_SHIELD_BASH, 1, 1),
            };
            if a.ap >= sb_ap_c && a.can_afford_skill_fat(sb_fat_c) {
                let mut hi_items: Vec<(f32, i16)> = Vec::new();
                let mut std_items: Vec<(f32, i16)> = Vec::new();
                let mut wide_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_SHIELD_BASH, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !a.same_layer(e) {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    // Exact Reforged `rf_shield_bash_skill.nut`: filters strictly by `!imm_daze` & `|ΔLevel| <= 1`
                    if d >= sb_rmin_c && d <= sb_rmax_c
                        && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                        && !e.is_stunned() && (e.flags2 & FL2_IMM_DAZE) == 0 && e.daze_turns == 0 && (e.effects & EFF_DAZED) == 0
                    {
                        let is_high_output = e.is_2h()
                            || (e.flags & FL_HVT_ELITE) != 0
                            || (e.effects & EFF_CHAMPION) != 0
                            || (e.dmg_min + e.dmg_max) >= 90;
                        let s = ((e.dmg_min + e.dmg_max) as f32)
                            + if e.is_2h() { 45.0 } else { 0.0 }
                            + if (e.flags & FL_HVT_ELITE) != 0 { 50.0 } else { 0.0 }
                            + if (e.effects & EFF_CHAMPION) != 0 { 40.0 } else { 0.0 }
                            + if e.is_turn_done == 0 { 45.0 } else { 0.0 };
                        if is_high_output {
                            hi_items.push((s, fi as i16));
                        } else if a.can_afford_skill_fat(sb_fat_c + 12) {
                            std_items.push((s, fi as i16));
                        } else if is_unpruned_audit {
                            wide_items.push((s, fi as i16));
                        }
                    }
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                if !hi_items.is_empty() {
                    push_top_targets_slot(alts, &mut hi_items, tgt_cap, 32, s_idx, a.tile, 92, 8);
                }
                if !std_items.is_empty() {
                    push_top_targets_slot(alts, &mut std_items, tgt_cap, 32, s_idx, a.tile, 84, 8);
                }
                if is_unpruned_audit && !wide_items.is_empty() {
                    push_top_targets_slot(alts, &mut wide_items, usize::MAX, 32, s_idx, a.tile, 40, 2);
                }
            }
        }
    }
    let (ss_slots, n_ss_slots) = a.matching_skill_slot_indices(&[SSID_SPLIT_SHIELD]);
    if a.disarm_turns == 0 && (n_ss_slots > 0 || ((a.skills & SK_SPLIT_SHIELD) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
        let iter_n = if n_ss_slots > 0 { n_ss_slots } else { 1 };
        let eff_sh_dmg = if a.sh_dmg > 0 { a.sh_dmg } else if a.is_2h() { 36 } else { 24 };
        let sh_prio = if foes.iter().any(|&fi| (b.actors[fi].flags & FL_SKELETON) != 0 && (b.actors[fi].effects & EFF_SHIELDWALL) != 0) { 88 } else { 80 };
        for k in 0..iter_n {
            let slot_opt = if n_ss_slots > 0 { Some(ss_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (ss_ap_c, ss_fat_c) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_SPLIT_SHIELD, if a.is_2h() { 6 } else { 4 }, 18),
            };
            let (ss_rmin_c, ss_rmax_c) = match slot_opt {
                Some(si) => a.slot_range_by_idx(si, 1, 1),
                None => a.slot_range(SSID_SPLIT_SHIELD, 1, 1),
            };
            if a.ap >= ss_ap_c && a.can_afford_skill_fat(ss_fat_c) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                let mut wide_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_SPLIT_SHIELD, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !a.same_layer(e) {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= ss_rmin_c && d <= ss_rmax_c
                        && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                        && e.has_shield() && e.sh_cond > 0
                    {
                        let high_sh = e.sh_mdef >= 15 || (e.effects & EFF_SHIELDWALL) != 0 || (e.flags & FL_HVT_ELITE) != 0 || (e.effects & EFF_CHAMPION) != 0;
                        let s = (e.sh_mdef as f32) * 2.0
                            + if (e.effects & EFF_SHIELDWALL) != 0 { 30.0 } else { 0.0 }
                            + if (e.flags & FL_SKELETON) != 0 { 35.0 } else { 0.0 }
                            + if (e.effects & EFF_CHAMPION) != 0 { 40.0 } else { 0.0 }
                            + if e.sh_cond <= eff_sh_dmg { 35.0 } else { 0.0 };
                        if high_sh {
                            items.push((s, fi as i16));
                        } else if is_wide_enum {
                            wide_items.push((s, fi as i16));
                        }
                    }
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                push_top_targets_slot(alts, &mut items, tgt_cap, 33, s_idx, a.tile, sh_prio, 8);
                if is_wide_enum && !wide_items.is_empty() {
                    push_top_targets_slot(alts, &mut wide_items, usize::MAX, 33, s_idx, a.tile, 38, 2);
                }
            }
        }
    }
    let (sand_slots, n_sand_slots) = a.matching_skill_slot_indices(&[SSID_POCKET_SAND, SSID_THROW_DIRT]);
    if n_sand_slots > 0 {
        for &si in &sand_slots[..n_sand_slots] {
            let sl_ssid = a.skill_slots[si].ssid;
            if a.is_live_slot_idx_root_unusable(si) || (sl_ssid == SSID_POCKET_SAND && a.pocket_sand_uses == 0) {
                continue;
            }
            let (td_ap_c, td_fat_c) = a.slot_ap_fat_by_idx(si);
            let (td_rmin_c, td_rmax_c) = a.slot_range_by_idx(si, 1, 1);
            if a.ap >= td_ap_c && a.can_afford_skill_fat(td_fat_c) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, Some(si), sl_ssid, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if a.is_airborne() || e.is_airborne() {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= td_rmin_c && d <= td_rmax_c
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                        && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 && !e.is_ranged()
                    {
                        let s = enemy_threat_score(e)
                            + if a.hp_pct() < 0.60 || my_zoc >= 2 { 35.0 } else { 0.0 }
                            + if e.is_2h() { 25.0 } else { 0.0 };
                        items.push((s, fi as i16));
                    }
                }
                push_top_targets_slot(alts, &mut items, tgt_cap, 34, si as i8, a.tile, 89, 9);
            }
        }
    } else if (a.flags2 & FL2_LIVE_SKILLS) == 0 {
        let use_ps_cand = (a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses > 0;
        let use_td_cand = !use_ps_cand && (a.skills & SK_THROW_DIRT) != 0;
        let sand_ssid_c = if use_ps_cand { SSID_POCKET_SAND } else { SSID_THROW_DIRT };
        let (td_ap_c, td_fat_c) = a.slot_ap_fat(sand_ssid_c, 3, 5);
        let (td_rmin_c, td_rmax_c) = a.slot_range(sand_ssid_c, 1, 1);
        if (use_ps_cand || use_td_cand) && a.ap >= td_ap_c && a.can_afford_skill_fat(td_fat_c) {
            let mut items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, None, sand_ssid_c, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                if a.is_airborne() || e.is_airborne() {
                    continue;
                }
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= td_rmin_c && d <= td_rmax_c
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 && !e.is_ranged()
                {
                    let s = enemy_threat_score(e)
                        + if a.hp_pct() < 0.60 || my_zoc >= 2 { 35.0 } else { 0.0 }
                        + if e.is_2h() { 25.0 } else { 0.0 };
                    items.push((s, fi as i16));
                }
            }
            push_top_targets(alts, &mut items, tgt_cap, 34, a.tile, 89, 9);
        }
    }
    let (hk_slots, n_hk_slots) = a.matching_skill_slot_indices(&[SSID_HOOK]);
    if a.disarm_turns == 0 && (n_hk_slots > 0 || ((a.skills & SK_HOOK) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
        let iter_n = if n_hk_slots > 0 { n_hk_slots } else { 1 };
        for k in 0..iter_n {
            let slot_opt = if n_hk_slots > 0 { Some(hk_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (hk_ap_c, hk_fat_c) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_HOOK, (a.hook_ap as i16).clamp(1, 9), (a.hook_fat as i16).max(0)),
            };
            let (hk_rmin_c, hk_rmax_c) = match slot_opt {
                Some(si) => a.slot_range_by_idx(si, 2, 2),
                None => a.slot_range(SSID_HOOK, 2, 2),
            };
            if a.ap >= hk_ap_c && a.can_afford_skill_fat(hk_fat_c) {
                let mut items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, slot_opt, SSID_HOOK, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !a.same_layer(e) || a.is_airborne() {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d >= hk_rmin_c && d <= hk_rmax_c
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                        && !e.resists_pull() && !e.is_rooted() && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    {
                        let mut has_pull = false;
                        for dir in 0..6 {
                            let nb = b.map.neighbors[e.tile as usize][dir];
                            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                                && b.map.tile_dist(a.tile, nb) == 1 && (b.map.levels[nb as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                            {
                                has_pull = true; break;
                            }
                        }
                        if has_pull {
                            let s = enemy_threat_score(e)
                                + if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 { 45.0 } else { 0.0 }
                                + if b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize] { 35.0 } else { 0.0 };
                            items.push((s, fi as i16));
                        }
                    }
                }
                let s_idx = slot_opt.map_or(-1, |i| i as i8);
                push_top_targets_slot(alts, &mut items, tgt_cap, 37, s_idx, a.tile, 88, 9);
            }
        }
    }
    // Push (`kind=9`): iterate EVERY concrete push slot (`pummel`, `repel`, `knock_back`, `rf_swordmaster_kick`)
    // independently so each slot uses its exact AP/Fat, range, target legality mask, and returned `skill_id`!
    // For shield `knock_back`, prevent meaningless pushes that break allied surrounds or waste AP in endgame mop-up.
    let eval_shield_knockback = |fi: usize, e: &FlatActor, is_kick: bool| -> (bool, f32, bool) {
        let on_hg = b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize];
        let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
        let has_spear_or_riposte = (e.effects & (EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
        let push_t = crate::policy::find_knockback_dest(b, a.tile, e.tile);
        let cliff_drop = if push_t >= 0 {
            (b.map.levels[e.tile as usize] - b.map.levels[push_t as usize]) as i32
        } else {
            0
        };
        let mut other_allies_at_push = 0i32;
        if push_t >= 0 {
            let pt_lvl = b.map.levels[push_t as usize];
            for d0 in 0..6 {
                let nb = b.map.neighbors[push_t as usize][d0];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - pt_lvl).abs() <= 1 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if ou != uid {
                        let o = &b.actors[ou];
                        if o.alive() && !o.non_combatant() && o.side == side && o.has_zoc() {
                            other_allies_at_push += 1;
                        }
                    }
                }
            }
        }
        let mut adj_allies_on_foe = 0i32;
        let mut peels_fragile = false;
        let e_lvl = b.map.levels[e.tile as usize];
        for d0 in 0..6 {
            let nb = b.map.neighbors[e.tile as usize][d0];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - e_lvl).abs() <= 1 {
                let ou = b.occ_actor[nb as usize] as usize;
                let o = &b.actors[ou];
                if o.alive() && !o.non_combatant() && o.side == side {
                    adj_allies_on_foe += 1;
                    if ou != uid
                        && (o.is_ranged()
                            || o.is_chief()
                            || (o.flags2 & FL2_HAS_BANNER) != 0
                            || o.hp_pct() <= 0.45)
                    {
                        peels_fragile = true;
                    }
                }
            }
        }
        let emergency_self = a.hp_pct() <= 0.45 || (my_zoc >= 3 && a.hp_pct() <= 0.65);
        let mut s = enemy_threat_score(e)
            + if on_hg { 45.0 } else { 0.0 }
            + if cliff_drop >= 2 { 55.0 } else { 0.0 }
            + if peels_fragile { 40.0 } else { 0.0 }
            + if has_stance { 35.0 } else { 0.0 };
        if e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 || e.is_chief() {
            return (false, s, false);
        }
        let (kb_dislodge, kb_self_climb, kb_ally_seize) = if !is_kick {
            crate::policy::eval_shield_uphill_dislodge_and_seize_rs(
                b,
                uid,
                a.tile,
                a.ap,
                0,
                fi,
                n_active_foes,
                overwhelming_mopup,
            )
        } else {
            (false, false, false)
        };
        let is_hg_seize = kb_dislodge && (kb_self_climb || kb_ally_seize);
        if kb_dislodge && kb_self_climb {
            s += 36.0;
        } else if kb_dislodge && kb_ally_seize {
            s += 24.0;
        }
        let stance_val = has_spear_or_riposte
            || ((e.effects & EFF_SHIELDWALL) != 0
                && !overwhelming_mopup
                && (adj_allies_on_foe <= 1 || other_allies_at_push >= 1));
        let tempo_delay_1v1 = !overwhelming_mopup
            && adj_allies_on_foe <= 1
            && e.is_turn_done == 0
            && (e.is_2h() || (e.flags & FL_HVT_ELITE) != 0)
            && a.has_shield()
            && push_t >= 0
            && zoc_count_at(b, push_t, e.side) == 0;
        let keep_normal = on_hg
            || is_hg_seize
            || cliff_drop >= 2
            || peels_fragile
            || stance_val
            || (emergency_self && adj_allies_on_foe <= 1)
            || (is_kick && !overwhelming_mopup && adj_allies_on_foe <= 1)
            || tempo_delay_1v1;
        (keep_normal, s, is_hg_seize)
    };
    let (kb_slots, n_kb_slots) = a.matching_skill_slot_indices(&[SSID_PUMMEL, SSID_REPEL, SSID_KNOCK_BACK]);
    if n_kb_slots > 0 {
        for &si in &kb_slots[..n_kb_slots] {
            if a.is_live_slot_idx_root_unusable(si) {
                continue;
            }
            let sl = a.skill_slots[si];
            let kb_ssid = sl.ssid;
            let is_kick = kb_ssid == SSID_KNOCK_BACK && (sl.sec_flags & 1) != 0;
            let kb_weapon_ok = kb_ssid == SSID_KNOCK_BACK || a.disarm_turns == 0;
            let pummel_root_ok = kb_ssid != SSID_PUMMEL || !a.is_rooted();
            let sh_ok = kb_ssid != SSID_KNOCK_BACK || a.has_shield() || is_kick;
            let (kb_ap_c, kb_fat_c) = a.slot_ap_fat_by_idx(si);
            let def_r = if kb_ssid == SSID_REPEL { 2 } else { 1 };
            let (kb_rmin_c, kb_rmax_c) = a.slot_range_by_idx(si, def_r, def_r);
            if kb_weapon_ok && pummel_root_ok && sh_ok && a.ap >= kb_ap_c && a.can_afford_skill_fat(kb_fat_c) {
                let mut seize_items: Vec<(f32, i16)> = Vec::new();
                let mut items: Vec<(f32, i16)> = Vec::new();
                let mut low_items: Vec<(f32, i16)> = Vec::new();
                let mut wide_items: Vec<(f32, i16)> = Vec::new();
                for &fi in foes {
                    if !b.is_root_skill_target_ok(uid, Some(si), kb_ssid, fi) {
                        continue;
                    }
                    let e = &b.actors[fi];
                    if !a.same_layer(e) {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if d < kb_rmin_c || d > kb_rmax_c || (!a.is_airborne() && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() > 1) {
                        continue;
                    }
                    if kb_ssid == SSID_PUMMEL {
                        let has_kb = (e.flags & FL_IMM_KB) == 0
                            && !e.is_rooted()
                            && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                            && has_valid_knockback_dest(b, a.tile, e.tile);
                        let on_hg = b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize];
                        let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
                        let s = enemy_threat_score(e)
                            + if has_kb { 22.0 } else { 12.0 }
                            + if on_hg { 35.0 } else { 0.0 }
                            + if has_stance { 30.0 } else { 0.0 }
                            + if e.stagger_turns == 0 { 16.0 } else { 0.0 };
                        items.push((s, fi as i16));
                    } else if kb_ssid == SSID_REPEL {
                        // Align with `SSID_PUMMEL`: Repel still applies `EFF_STAGGERED` on hit even when knockback is blocked,
                        // so retain unknockbackable legal targets at lower priority while knockbackable targets score higher.
                        let has_kb = (e.flags & FL_IMM_KB) == 0
                            && !e.is_rooted()
                            && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                            && has_valid_knockback_dest(b, a.tile, e.tile);
                        let on_hg = b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize];
                        let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
                        if has_kb {
                            let s = enemy_threat_score(e)
                                + 25.0
                                + if on_hg { 45.0 } else { 0.0 }
                                + if has_stance { 35.0 } else { 0.0 }
                                + if e.stagger_turns == 0 { 12.0 } else { 0.0 };
                            if !e.is_ranged() && (on_hg || has_stance || (e.flags & FL_HVT_ELITE) != 0) {
                                items.push((s, fi as i16));
                            } else if is_wide_enum {
                                wide_items.push((s, fi as i16));
                            } else {
                                low_items.push((s, fi as i16));
                            }
                        } else {
                            let s = enemy_threat_score(e) + if e.stagger_turns == 0 { 12.0 } else { 0.0 };
                            low_items.push((s, fi as i16));
                        }
                    } else if !e.resists_pull()
                        && !e.is_rooted()
                        && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                        && has_valid_knockback_dest(b, a.tile, e.tile)
                    {
                        let (keep_kb, s, is_hg_seize) = eval_shield_knockback(fi, e, is_kick);
                        if is_hg_seize {
                            seize_items.push((s, fi as i16));
                        } else if keep_kb {
                            items.push((s, fi as i16));
                        } else if is_unpruned_audit {
                            wide_items.push((s, fi as i16));
                        }
                    }
                }
                if !seize_items.is_empty() {
                    push_top_targets_slot(alts, &mut seize_items, tgt_cap, 9, si as i8, a.tile, 94, 4);
                }
                push_top_targets_slot(alts, &mut items, tgt_cap, 9, si as i8, a.tile, 87, 10);
                if !low_items.is_empty() {
                    push_top_targets_slot(
                        alts,
                        &mut low_items,
                        if is_wide_enum { usize::MAX } else { 1 },
                        9,
                        si as i8,
                        a.tile,
                        48,
                        4,
                    );
                }
                if !wide_items.is_empty() {
                    push_top_targets_slot(alts, &mut wide_items, usize::MAX, 9, si as i8, a.tile, 56, 2);
                }
            }
        }
    } else if (a.flags2 & FL2_LIVE_SKILLS) == 0 {
        let kb_ssid = if (a.skills & SK_PUMMEL) != 0 {
            SSID_PUMMEL
        } else if (a.skills & SK_REPEL) != 0 {
            SSID_REPEL
        } else {
            SSID_KNOCK_BACK
        };
        let (def_kb_ap, def_kb_fat) = if kb_ssid == SSID_PUMMEL {
            (6, 25)
        } else if kb_ssid == SSID_REPEL {
            (5, 20)
        } else {
            (4, 20)
        };
        let (kb_ap_c, kb_fat_c) = a.slot_ap_fat(kb_ssid, def_kb_ap, def_kb_fat);
        let (kb_rmin_c, kb_rmax_c) = a.slot_range(kb_ssid, if kb_ssid == SSID_REPEL { 2 } else { 1 }, if kb_ssid == SSID_REPEL { 2 } else { 1 });
        let kb_weapon_ok = kb_ssid == SSID_KNOCK_BACK || a.disarm_turns == 0;
        let has_sm_kick = (a.tac_abil_mask & TAC_SM_KICK) != 0;
        let pummel_root_ok = kb_ssid != SSID_PUMMEL || !a.is_rooted();
        if ((a.skills & (SK_KNOCK_BACK | SK_REPEL | SK_PUMMEL)) != 0 || has_sm_kick)
            && kb_weapon_ok
            && pummel_root_ok
            && (kb_ssid != SSID_KNOCK_BACK || a.has_shield() || has_sm_kick)
            && a.ap >= kb_ap_c && a.can_afford_skill_fat(kb_fat_c)
        {
            let mut seize_items: Vec<(f32, i16)> = Vec::new();
            let mut items: Vec<(f32, i16)> = Vec::new();
            let mut low_items: Vec<(f32, i16)> = Vec::new();
            let mut wide_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, None, kb_ssid, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                if !a.same_layer(e) {
                    continue;
                }
                let d = b.map.tile_dist(a.tile, e.tile);
                if d < kb_rmin_c || d > kb_rmax_c || (!a.is_airborne() && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() > 1) {
                    continue;
                }
                if kb_ssid == SSID_PUMMEL {
                    let has_kb = (e.flags & FL_IMM_KB) == 0
                        && !e.is_rooted()
                        && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                        && has_valid_knockback_dest(b, a.tile, e.tile);
                    let on_hg = b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize];
                    let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
                    let s = enemy_threat_score(e)
                        + if has_kb { 22.0 } else { 12.0 }
                        + if on_hg { 35.0 } else { 0.0 }
                        + if has_stance { 30.0 } else { 0.0 }
                        + if e.stagger_turns == 0 { 16.0 } else { 0.0 };
                    items.push((s, fi as i16));
                } else if kb_ssid == SSID_REPEL {
                    let has_kb = (e.flags & FL_IMM_KB) == 0
                        && !e.is_rooted()
                        && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                        && has_valid_knockback_dest(b, a.tile, e.tile);
                    let on_hg = b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize];
                    let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
                    if has_kb {
                        let s = enemy_threat_score(e)
                            + 25.0
                            + if on_hg { 45.0 } else { 0.0 }
                            + if has_stance { 35.0 } else { 0.0 }
                            + if e.stagger_turns == 0 { 12.0 } else { 0.0 };
                        if !e.is_ranged() && (on_hg || has_stance || (e.flags & FL_HVT_ELITE) != 0) {
                            items.push((s, fi as i16));
                        } else if is_wide_enum {
                            wide_items.push((s, fi as i16));
                        } else {
                            low_items.push((s, fi as i16));
                        }
                    } else {
                        let s = enemy_threat_score(e) + if e.stagger_turns == 0 { 12.0 } else { 0.0 };
                        low_items.push((s, fi as i16));
                    }
                } else if !e.resists_pull()
                    && !e.is_rooted()
                    && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                    && has_valid_knockback_dest(b, a.tile, e.tile)
                {
                    let (keep_kb, s, is_hg_seize) = eval_shield_knockback(fi, e, has_sm_kick);
                    if is_hg_seize {
                        seize_items.push((s, fi as i16));
                    } else if keep_kb {
                        items.push((s, fi as i16));
                    } else if is_unpruned_audit {
                        wide_items.push((s, fi as i16));
                    }
                }
            }
            if !seize_items.is_empty() {
                push_top_targets(alts, &mut seize_items, tgt_cap, 9, a.tile, 94, 4);
            }
            push_top_targets(alts, &mut items, tgt_cap, 9, a.tile, 87, 10);
            if !low_items.is_empty() {
                push_top_targets(
                    alts,
                    &mut low_items,
                    if is_wide_enum { usize::MAX } else { 1 },
                    9,
                    a.tile,
                    48,
                    4,
                );
            }
            if !wide_items.is_empty() {
                push_top_targets(alts, &mut wide_items, usize::MAX, 9, a.tile, 56, 2);
            }
        }
    }
}
