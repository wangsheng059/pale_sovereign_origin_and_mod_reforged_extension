use super::config_and_gates::*;
use crate::combat::*;
use crate::policy::*;
use crate::search::{
    eval_afterstate_single_node_with_view, ismcts_search, planb_profile_record_decision,
    ISMCTSResult,
};
use crate::state::*;
use std::time::Instant;

pub fn decide_plan_b_on_state(
    state: &FlatBattleState,
    root_uid: usize,
    cfg: &PlanBDecisionConfig,
) -> PlanBDecisionOutput {
    let t0 = Instant::now();
    let fallback_regime = cfg.fallback_regime.min(3);
    if state.n_actors == 0
        || state.actors.is_empty()
        || (!cfg.mode_macro && (root_uid >= state.n_actors || root_uid >= state.actors.len()))
    {
        let n_slots = if cfg.mode_macro { 4 } else { 1 };
        let best_idx = if cfg.mode_macro { fallback_regime } else { 0 };
        return PlanBDecisionOutput {
            mode_macro: cfg.mode_macro,
            regime_idx: fallback_regime,
            active_regime: ALL_REGIMES[fallback_regime],
            switched: false,
            override_active: false,
            consensus_top1: false,
            fast_screened: false,
            best_idx,
            best_cand: CandidateAction {
                kind: 0,
                slot_idx: -1,
                dest_tile: -1,
                target_uid: -1,
                prio_q: 0,
            },
            gap: 0.0,
            combined: vec![0.0; n_slots],
            cand_q: vec![0.0; n_slots],
            cand_visits: vec![0; n_slots],
            nn_probs: None,
            nn_val: 0.0,
            nn_ms: 0.0,
            total_sims: 0,
            max_depth_reached: 0,
            min_nodes_expanded: 0,
            critical_ext: false,
            elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
            eff_budget_ms: 0,
            pre_prune_cands: Vec::new(),
            search_cands: Vec::new(),
            base_materialized: false,
            materialized_cand: None,
            park_after_move: false,
            follow_up: None,
            follow_up_meta: FollowUpPlanMeta::default(),
        };
    }
    let cur_round = state.round as i64;

    // Zero-copy strictly public observation view for ALL decision statistics (zero FoW leakage!)
    let pub_view = PublicBoardView::from_state(state);
    let is_pale_co = is_pale_company_view(&pub_view, 0);

    // Fast exits for macro mode (1:1 parity with `plan_b_server.rs`)
    if cfg.mode_macro
        && (cur_round > 2
            || state.is_mirror
            || (!is_pale_co && cfg.non_pale_macro_mode == "off"))
    {
        return PlanBDecisionOutput {
            mode_macro: true,
            regime_idx: fallback_regime,
            active_regime: ALL_REGIMES[fallback_regime],
            switched: false,
            override_active: false,
            consensus_top1: false,
            fast_screened: false,
            best_idx: fallback_regime,
            best_cand: CandidateAction {
                kind: 0, slot_idx: -1,
                dest_tile: -1,
                target_uid: -1,
                prio_q: 0,
            },
            gap: 0.0,
            combined: vec![0.0; 4],
            cand_q: vec![0.0; 4],
            cand_visits: vec![0; 4],
            nn_probs: None,
            nn_val: 0.0,
            nn_ms: 0.0,
            total_sims: 0,
            max_depth_reached: 0,
            min_nodes_expanded: 0,
            critical_ext: false,
            elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
            eff_budget_ms: 0,
            pre_prune_cands: Vec::new(),
            search_cands: Vec::new(),
            base_materialized: false,
            materialized_cand: None,
            park_after_move: false,
            follow_up: None,
            follow_up_meta: FollowUpPlanMeta::default(),
        };
    }

    // Gather public actor statistics once from `pub_view` (1:1 with `plan_b_server.rs` lines 487-585)
    let mut n_alive_public = 0usize;
    let mut n_vis_foes = 0usize;
    let mut n_vis_ranged = 0usize;
    let mut n_vis_beasts = 0usize;
    let mut n_my_shields = 0usize;
    let mut n_my_ranged = 0usize;
    for i in 0..state.n_actors {
        if !pub_view.is_alive_public(i) {
            continue;
        }
        let a = &state.actors[i];
        if a.non_combatant() {
            continue;
        }
        n_alive_public += 1;
        if a.side == 1 {
            n_vis_foes += 1;
            if a.is_ranged() {
                n_vis_ranged += 1;
            }
            if (a.flags & (FL_BEAST | FL_IS_ARMORED_UNHOLD)) != 0
                || (a.effects & EFF_UNHOLD_RACIAL) != 0
            {
                n_vis_beasts += 1;
            }
        } else {
            if a.has_shield() && !a.is_summon() {
                n_my_shields += 1;
            }
            if a.is_ranged() && !a.is_summon() {
                n_my_ranged += 1;
            }
        }
    }
    let heavy_beast_rush = n_vis_beasts >= 4 && n_vis_ranged == 0 && n_my_shields >= 2;

    let (is_root_chief, is_root_mentor, banner_morale_emergency, r_hp_pct, adj_foes, adj_unhold, min_ally_hp_pct) =
        if root_uid < state.n_actors && !pub_view.is_stripped_enemy(root_uid) {
            let ra = &state.actors[root_uid];
            let hp_pct = (ra.hp as f64) / (ra.hp_max.max(1) as f64);
            let mut af = 0usize;
            let mut au = false;
            let mut min_ahp = 1.0f64;
            let mut ban_em = false;
            let is_ban = (ra.skills & SK_RALLY) != 0;
            for ai in 0..state.n_actors {
                if !pub_view.is_actor_visible(ai) {
                    continue;
                }
                let al = &state.actors[ai];
                if al.side == 0 && !al.is_summon() {
                    let ahp = (al.hp as f64) / (al.hp_max.max(1) as f64);
                    if ahp < min_ahp {
                        min_ahp = ahp;
                    }
                    if is_ban
                        && !al.is_undead()
                        && al.morale <= MORALE_WAVERING
                        && ra.tile >= 0
                        && state.map.tile_dist(ra.tile, al.tile) <= 4
                    {
                        ban_em = true;
                    }
                } else if al.side == 1 && ra.tile >= 0 && state.map.tile_dist(ra.tile, al.tile) == 1 {
                    af += 1;
                    if (al.effects & EFF_UNHOLD_RACIAL) != 0
                        || (al.flags & FL_IS_ARMORED_UNHOLD) != 0
                        || ((al.flags & FL_BEAST) != 0 && al.hp_max >= 350)
                    {
                        au = true;
                    }
                }
            }
            (is_pale_actor_rs(ra), is_pale_mentor_rs(ra), ban_em, hp_pct, af, au, min_ahp)
        } else {
            (false, false, false, 1.0, 0, false, 1.0)
        };

    // Dynamic budget scaling (1:1 with `plan_b_server.rs`; Track 2 wide-budget lifts 1050ms cap to tiered 260..3400ms)
    let is_core_high_risk = is_root_chief
        || r_hp_pct <= 0.55
        || min_ally_hp_pct <= 0.45
        || banner_morale_emergency
        || cfg.is_crisis_override
        || (is_root_mentor && adj_foes >= 1);
    let (mut budget_ms, mut wide_crit_override): (i64, Option<u16>) = if cfg.wide_budget {
        let raw_b = cfg.budget_ms.clamp(15, 4000);
        if cfg.scale_dynamic_budget && !cfg.mode_macro && raw_b >= 220 {
            let (b_tier, c_tier) =
                resolve_tiered_wide_budget(raw_b, n_alive_public, n_vis_foes, is_core_high_risk);
            (b_tier, Some(c_tier))
        } else if cfg.mode_macro || (cfg.scale_dynamic_budget && raw_b < 220) {
            (raw_b, Some(0))
        } else {
            (raw_b, None)
        }
    } else {
        let mut b_ms = cfg.budget_ms.clamp(15, 1050);
        if cfg.scale_dynamic_budget && !cfg.mode_macro && b_ms >= 220 {
            let is_chief_or_crisis = is_root_chief || r_hp_pct <= 0.55 || cfg.is_crisis_override;
            if !is_chief_or_crisis {
                if n_vis_foes <= 4 {
                    b_ms = b_ms.min(180);
                } else if n_vis_foes <= 7 {
                    b_ms = b_ms.min(280);
                }
            }
        }
        (b_ms, None)
    };

    // Gen 88 Stage 2: Ensure BOTH root prior fast-screen AND internal tree priors share the exact same expected-afterstate setting!
    let _exp_guard = ExpectedAfterstateGuard::new(cfg.expected_afterstate);

    let mut nn_probs: Option<Vec<f32>> = None;
    let pre_prune_cands = if !cfg.mode_macro && cfg.capture_4table && root_uid < state.n_actors {
        let cs = pub_view.as_public_state_for_cands();
        generate_candidates_unpruned_rs(cs.as_ref(), root_uid)
    } else {
        Vec::new()
    };
    let mut nn_val: f64 = 0.0;
    let mut nn_ms: f64 = 0.0;
    // Gen 86 §2 Pre-Search ~1 ms Root Afterstate Fast-Screen (zero double-eval: `nn_probs` is reused by `ismcts_search` if search proceeds!)
    let want_root_screen = !cfg.mode_macro && cfg.enable_fast_screen && cfg.ranker_ready;
    // B5: In wide-budget live mode (`max_sims == 0`), when `<= 5` visible enemies remain and root isn't in crisis/high-risk,
    // reuse the ~1 ms root afterstate pass to check if win probability is already decisive (`>= 0.90`).
    let want_wide_win_screen = cfg.wide_budget
        && !cfg.mode_macro
        && cfg.scale_dynamic_budget
        && cfg.ranker_ready
        && cfg.max_sims == 0
        && n_vis_foes <= 5
        && !cfg.is_crisis_override
        && !is_root_chief
        && r_hp_pct >= 0.55;
    if cfg.ranker_ready && (want_root_screen || want_wide_win_screen || !cfg.use_internal_nn_priors) {
        let t_nn = Instant::now();
        if let Ok((logits, probs, v_pre, _vp, _ap, cands_fs, _nent)) =
            eval_afterstate_single_node_with_view(&pub_view, root_uid, None, fallback_regime as u8, cfg.mode_macro, 1.15)
        {
            nn_val = v_pre as f64;
            nn_ms = t_nn.elapsed().as_secs_f64() * 1000.0;
            let cand0_kind = cands_fs.first().map(|c| c.kind).unwrap_or(0);
            // Fast-screen uses calibrated sharp temperature `T = 0.14` on raw logits (empirical P50/P80 gap
            // 0.097/0.381 on true-armor val_crn64 -> maps p0_skip in {0.65,0.72,0.80} to ~35%-50% skip),
            // while `ismcts_search` keeps smooth `probs` (`T = 1.15`) for PUCT exploration!
            let screen_probs: Vec<f32> = if !logits.is_empty() {
                let inv_t = 1.0f32 / 0.14f32;
                let mx = logits.iter().copied().fold(f32::NEG_INFINITY, f32::max) * inv_t;
                let mut sp: Vec<f32> = logits.iter().map(|&l| (l * inv_t - mx).exp()).collect();
                let sm: f32 = sp.iter().sum::<f32>().max(1e-9);
                for x in &mut sp {
                    *x /= sm;
                }
                sp
            } else {
                probs.clone()
            };
            if want_root_screen && !state.may_defer(root_uid)
                && check_fast_screen_eligible(
                    &screen_probs,
                    nn_val,
                    cand0_kind,
                    r_hp_pct,
                    adj_foes,
                    cfg.is_crisis_override,
                    is_root_mentor,
                    banner_morale_emergency,
                    min_ally_hp_pct,
                    cfg.fast_screen_p0,
                    cfg.fast_screen_p2_max,
                    cfg.fast_screen_v_win,
                )
            {
                let k_fs = probs.len();
                let mut fs_best_idx = 0usize;
                let mut fs_cand = CandidateAction {
                    kind: 0, slot_idx: -1,
                    dest_tile: -1,
                    target_uid: -1,
                    prio_q: 0,
                };
                let mut fs_override_active = false;
                let mut fs_consensus_top1 = true;
                let fs_pub = pub_view.as_public_state_for_cands();
                let (mut fs_mat, mut fs_mat_c, mut fs_park, mut fs_fu, mut fs_fu_meta) = resolve_scheme_a_plan(
                    fs_pub.as_ref(),
                    root_uid,
                    fallback_regime,
                    false,
                    fs_cand,
                    None,
                    cfg.rng_seed,
                );
                if let Some(esc_idx) = try_low_ap_fire_escape_override(
                    fs_pub.as_ref(),
                    &pub_view,
                    root_uid,
                    fs_mat_c.unwrap_or(fs_cand),
                    &cands_fs,
                    &[],
                    &[],
                ) {
                    fs_best_idx = esc_idx;
                    fs_cand = cands_fs[esc_idx];
                    fs_override_active = true;
                    fs_consensus_top1 = false;
                    let (m, mc, pk, fu, fum) = resolve_scheme_a_plan(
                        fs_pub.as_ref(),
                        root_uid,
                        fallback_regime,
                        true,
                        fs_cand,
                        None,
                        cfg.rng_seed,
                    );
                    fs_mat = m;
                    fs_mat_c = mc;
                    fs_park = pk;
                    fs_fu = fu;
                    fs_fu_meta = fum;
                }
                return PlanBDecisionOutput {
                    mode_macro: false,
                    regime_idx: fallback_regime,
                    active_regime: ALL_REGIMES[fallback_regime],
                    switched: false,
                    override_active: fs_override_active,
                    consensus_top1: fs_consensus_top1,
                    fast_screened: true,
                    best_idx: fs_best_idx,
                    best_cand: fs_cand,
                    gap: 0.0,
                    combined: vec![0.0; k_fs],
                    cand_q: vec![0.0; k_fs],
                    cand_visits: vec![0; k_fs],
                    nn_probs: Some(probs),
                    nn_val,
                    nn_ms,
                    total_sims: 0,
                    max_depth_reached: 0,
                    min_nodes_expanded: 0,
                    critical_ext: false,
                    elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
                    eff_budget_ms: budget_ms,
                    pre_prune_cands,
                    search_cands: cands_fs,
                    base_materialized: fs_mat,
                    materialized_cand: fs_mat_c,
                    park_after_move: fs_park,
                    follow_up: fs_fu,
                    follow_up_meta: fs_fu_meta,
                };
            }
            if want_wide_win_screen && nn_val >= 0.90 {
                budget_ms = budget_ms.min(300);
                wide_crit_override = Some(0);
            }
            nn_probs = Some(probs);
        }
    }
    let rem_cap = if cfg.wide_budget { 3900 } else { 960 };
    let rem_budget = ((budget_ms as f64 - nn_ms) as i64).clamp(15, rem_cap) as u64;

    let res: ISMCTSResult = {
        let _cap_guard = SimCapGuard::new(cfg.max_sims);
        let _s2_guard = S2AllocGuard::new(
            cfg.s2_brake_slot,
            cfg.s2_halving,
            cfg.s2_contact_coverage,
            cfg.s2_sym_crn,
            cfg.s2_var_ucb,
        );
        let _wide_guard = WideBudgetGuard::new(cfg.wide_budget, wide_crit_override, is_core_high_risk);
        ismcts_search(
            state,
            root_uid,
            rem_budget,
            cfg.n_beliefs.clamp(2, 16),
            nn_probs.as_deref(),
            fallback_regime as u8,
            cfg.rng_seed,
            cfg.mode_macro,
            cfg.leaf_blend_w,
            cfg.leaf_horizon,
            cfg.puct_max_depth,
            cfg.leaf_mode,
            cfg.use_internal_nn_priors,
            cfg.enable_enemy_min_nodes,
            0,
            cfg.enemy_aggro_mode,
        )
    };
    if nn_probs.is_none() && res.root_priors.is_some() {
        nn_val = res.root_v_pre as f64;
        nn_ms = res.root_nn_ms;
    }
    if res.root_priors.is_some() { nn_probs = res.root_priors.clone(); }

    let mut best_idx = res.best_idx;
    let mut best_cand = res.best_cand;

    let cand_q: Vec<f64> = res.cand_q.iter().map(|&x| x as f64).collect();
    let cand_diff: Vec<f64> = res.cand_diff.iter().map(|&x| x as f64).collect();
    let cand_se: Vec<f64> = res.cand_se.iter().map(|&x| x as f64).collect();
    let cand_visits = res.cand_visits.clone();

    let mut regime_idx = fallback_regime;
    let mut active_regime = ALL_REGIMES[regime_idx];
    let mut switched = false;
    let mut override_active = false;
    let mut gap = 0.0f64;
    let mut combined = cand_diff.clone();

    if cfg.mode_macro && cand_diff.len() == 4 && cur_round <= 2 {
        let mut best_blend = fallback_regime;
        let mut best_eff = -1e9f64;
        for i in 0..4 {
            if i == fallback_regime {
                continue;
            }
            if is_pale_co {
                if i == 2 || i == 3 {
                    continue;
                }
                if i == 0 && fallback_regime != 0 {
                    let lcb_0 = cand_diff[0] - 0.90 * cand_se[0];
                    if lcb_0 >= 2.0 && lcb_0 > best_eff {
                        best_eff = lcb_0;
                        best_blend = 0;
                    }
                    continue;
                }
                if i == 1 {
                    if n_vis_ranged >= 2 {
                        let lcb_1 = cand_diff[1] - 0.90 * cand_se[1];
                        if lcb_1 <= 0.0 {
                            continue;
                        }
                        combined[1] = lcb_1;
                        if lcb_1 >= 10.0 && lcb_1 > best_eff {
                            best_eff = lcb_1;
                            best_blend = 1;
                        }
                    } else if heavy_beast_rush {
                        let lcb_1 = cand_diff[1] - 0.85 * cand_se[1];
                        combined[1] = lcb_1;
                        if lcb_1 >= 4.0 && lcb_1 > best_eff {
                            best_eff = lcb_1;
                            best_blend = 1;
                        }
                    }
                }
            } else if cfg.non_pale_macro_mode == "strict_lcb" {
                if i == 2 {
                    continue;
                }
                if i == 1 {
                    if n_vis_ranged < 3 || n_vis_ranged <= n_my_ranged {
                        continue;
                    }
                    let lcb_1 = cand_diff[1] - 0.85 * cand_se[1];
                    combined[1] = lcb_1;
                    if lcb_1 >= 4.0 && lcb_1 > best_eff {
                        best_eff = lcb_1;
                        best_blend = 1;
                    }
                } else if i == 3 {
                    let lcb_3 = cand_diff[3] - 0.95 * cand_se[3];
                    combined[3] = lcb_3;
                    if lcb_3 >= 6.0 && lcb_3 > best_eff {
                        best_eff = lcb_3;
                        best_blend = 3;
                    }
                } else if i == 0 && fallback_regime != 0 {
                    let lcb_0 = cand_diff[0] - 1.10 * cand_se[0];
                    combined[0] = lcb_0;
                    if lcb_0 >= 14.0 && lcb_0 > best_eff {
                        best_eff = lcb_0;
                        best_blend = 0;
                    }
                }
            }
        }
        best_idx = best_blend;
        if best_blend != fallback_regime {
            gap = best_eff;
            regime_idx = best_blend;
            active_regime = ALL_REGIMES[regime_idx];
            switched = true;
        }
    } else if !cfg.mode_macro && cand_diff.len() >= 2 && cfg.pure_plan_b_mode && res.total_sims >= 64 {
        let k = cand_diff.len();
        let m_tested = (1..k)
            .filter(|&j| cand_visits.get(j).copied().unwrap_or(0) >= 8)
            .count()
            .max(1) as f64;
        let z_pb = (if matches!(cfg.leaf_mode, 3 | 5 | 6) { 0.95 } else { 0.90 }) + 0.08 * m_tested.ln();
        let tau_sq = 64.0f64;
        let mut best_p_idx = 0usize;
        let mut best_p_score = 0.0f64;
        for i in 1..k {
            let v_cnt = cand_visits.get(i).copied().unwrap_or(0);
            if v_cnt < 8 {
                continue;
            }
            let d_i = cand_diff[i];
            let se_i = cand_se.get(i).copied().unwrap_or(0.0).max(0.5);
            let lcb_i = d_i - z_pb * se_i;
            if lcb_i <= cfg.tie_eps {
                continue;
            }
            let nf = v_cnt as f64;
            let eb_i = d_i * (tau_sq / (tau_sq + se_i * se_i)) * (nf / (nf + 4.0));
            if eb_i > best_p_score + 1e-9 {
                best_p_score = eb_i;
                best_p_idx = i;
            }
        }
        if best_p_idx > 0 {
            best_idx = best_p_idx;
            gap = best_p_score;
            if let Some(c) = res.cands.get(best_idx) {
                best_cand = *c;
            }
            if best_cand.kind != 0 {
                override_active = true;
            }
        } else {
            best_idx = 0;
            gap = best_p_score;
            best_cand = CandidateAction {
                kind: 0, slot_idx: -1,
                dest_tile: -1,
                target_uid: -1,
                prio_q: 0,
            };
        }
    } else if !cfg.mode_macro
        && cand_diff.len() >= 2
        && !cfg.pure_plan_b_mode
        && cfg.gate_mode.eq_ignore_ascii_case("eb")
        && res.total_sims >= 32
    {
        // Gen 86 §2 Pure-Q_sym Empirical-Bayes Low-Threshold Gate + Gen 87/88 Phase-Adaptive EB modulation
        // Preserves opening protection (`eb_z >= 1.05, tie_eps >= 1.00, eb_min_adv >= 1.00` at `go == 1.0`)
        // even when engaged thresholds (`go < 0.25`) are lowered in Stage 3.2 ablation!
        let (eff_eb_z, eff_tie_eps, eff_eb_min_adv) = if cfg.phase_eb {
            let go = effective_phase_eb_g_open_view(&pub_view, root_uid);
            let open_z = (cfg.eb_z + 0.30).max(1.05);
            let open_tie = (cfg.tie_eps + 0.50).max(1.00);
            let open_min = (cfg.eb_min_adv + 0.50).max(1.00);
            (
                cfg.eb_z + (open_z - cfg.eb_z) * go,
                cfg.tie_eps + (open_tie - cfg.tie_eps) * go,
                cfg.eb_min_adv + (open_min - cfg.eb_min_adv) * go,
            )
        } else {
            (cfg.eb_z, cfg.tie_eps, cfg.eb_min_adv)
        };
        let cand_kinds: Vec<u8> = (0..cand_diff.len())
            .map(|i| res.cands.get(i).map(|c| c.kind).unwrap_or(0))
            .collect();
        let (eb_idx, eb_score) = if cfg.core_tiebreak && !state.is_mirror {
            let cand_dwin: Vec<f64> = res.cand_dwin.iter().map(|&x| x as f64).collect();
            let cand_dcd: Vec<f64> = res.cand_dcd.iter().map(|&x| x as f64).collect();
            let cand_dcd_se: Vec<f64> = res.cand_dcd_se.iter().map(|&x| x as f64).collect();
            select_eb_contender_with_core_tiebreak(
                &cand_diff,
                &cand_se,
                &cand_visits,
                &cand_kinds,
                &cand_dwin,
                &cand_dcd,
                &cand_dcd_se,
                adj_unhold,
                eff_eb_z,
                eff_tie_eps,
                eff_eb_min_adv,
            )
        } else {
            select_eb_contender(
                &cand_diff,
                &cand_se,
                &cand_visits,
                &cand_kinds,
                adj_unhold,
                eff_eb_z,
                eff_tie_eps,
                eff_eb_min_adv,
            )
        };
        best_idx = eb_idx;
        gap = eb_score;
        if eb_idx > 0 {
            if let Some(c) = res.cands.get(best_idx) {
                best_cand = *c;
            }
            if best_cand.kind != 0 {
                override_active = true;
            }
        } else {
            best_cand = CandidateAction {
                kind: 0, slot_idx: -1,
                dest_tile: -1,
                target_uid: -1,
                prio_q: 0,
            };
        }
    } else if !cfg.mode_macro && cand_diff.len() >= 2 {
        // Gen 82/84/85 Universal Adaptive Margin (1:1 shared by live `plan_b_server.rs` & offline pure Rust eval!)
        let k = cand_diff.len();
        let m_tested = (1..k.min(cand_visits.len()))
            .filter(|&j| cand_visits[j] >= 8)
            .count()
            .max(1);
        let z_base = if cfg.leaf_mode == 1 {
            1.35
        } else if cfg.leaf_mode == 3 || cfg.leaf_mode == 5 {
            1.18
        } else {
            1.06
        };
        let z_conf = z_base + 0.09 * (m_tested as f64).ln();
        let se_floor = if rem_budget >= 250 {
            1.60
        } else if rem_budget >= 155 {
            1.35
        } else {
            1.00
        };
        let tot_alt_vis: u32 = (1..k.min(cand_visits.len()))
            .map(|j| cand_visits[j])
            .sum::<u32>()
            .max(1);
        let board_mult = (0.88 + 0.009 * ((n_alive_public as f64 - 14.0).max(0.0))).clamp(0.88, 1.15);
        let nn_slice = nn_probs.as_deref();
        let has_nn = nn_slice.map(|s| s.len() >= k).unwrap_or(false);
        let p0 = if has_nn {
            (nn_slice.unwrap()[0] as f64).max(1e-4)
        } else {
            0.25
        };

        let healthy_solo_sw = adj_foes <= 1 && r_hp_pct >= 0.65;

        let mut best_pass_idx = 0usize;
        let mut best_pass_lcb = -1e9f64;
        let mut best_pass_req = 1e9f64;
        let mut max_any_lcb = -1e9f64;

        for i in 1..k {
            let v_cnt = cand_visits.get(i).copied().unwrap_or(0);
            if v_cnt < 8 {
                continue;
            }
            let se_i = cand_se.get(i).copied().unwrap_or(99.0);
            let lcb_i = cand_diff[i] - z_conf * se_i.hypot(se_floor);
            if lcb_i > max_any_lcb {
                max_any_lcb = lcb_i;
            }
            if lcb_i <= 0.0 {
                continue;
            }
            let cand_k = res.cands.get(i).map(|c| c.kind).unwrap_or(0);
            let prior_mult: f64 = if has_nn {
                let pr = nn_slice.unwrap();
                let pi = pr[i] as f64;
                let nn_rank = (0..k).filter(|&j| (pr[j] as f64) > pi + 1e-7).count();
                let base_pm: f64 = if nn_rank <= 1 || pi >= p0 {
                    0.55
                } else if nn_rank <= 3 || pi >= 0.55 * p0 {
                    0.85
                } else {
                    1.35
                };
                if matches!(cand_k, 1 | 15 | 16 | 45 | 46 | 47 | 48) {
                    base_pm.max(if nn_rank == 0 { 1.0 } else { 1.18 })
                } else {
                    base_pm
                }
            } else {
                1.0
            };
            let vis_share = (v_cnt as f64) / (tot_alt_vis as f64);
            let vis_mult = if v_cnt >= 16 && vis_share >= 0.32 {
                0.82
            } else if v_cnt < 10 {
                1.12
            } else {
                1.00
            };
            let unit_mult = if is_root_chief {
                cfg.mentor_k_mult
            } else if cand_k == 5 {
                if adj_unhold {
                    3.5
                } else if healthy_solo_sw {
                    1.65
                } else {
                    1.0
                }
            } else {
                1.0
            };
            let req_i = (cfg.accept_margin * board_mult * vis_mult * prior_mult * unit_mult).max(0.10);
            if lcb_i >= req_i {
                if lcb_i > best_pass_lcb + 1e-9
                    || ((lcb_i - best_pass_lcb).abs() <= 1e-9 && req_i < best_pass_req)
                {
                    best_pass_idx = i;
                    best_pass_lcb = lcb_i;
                    best_pass_req = req_i;
                }
            }
        }
        best_idx = best_pass_idx;
        if best_pass_idx > 0 {
            gap = best_pass_lcb;
            if let Some(c) = res.cands.get(best_idx) {
                best_cand = *c;
            }
            if best_cand.kind != 0 {
                override_active = true;
            }
        } else {
            gap = if max_any_lcb < -1e8 { 0.0 } else { max_any_lcb };
            best_cand = CandidateAction {
                kind: 0, slot_idx: -1,
                dest_tile: -1,
                target_uid: -1,
                prio_q: 0,
            };
        }
    }

    // Sim-to-Real Paired-CRN tiebreak guard: when no active (non-fleeing) foe is in standing melee range
    // and an explicit standing ATTACK_PRIMARY_KIND against a ZoC-pinned fleeing roadblock foe tied or
    // matched Rust's simulated Plan A baseline, emit explicit `attack_primary` so client Plan A
    // (TargetPriorityFleeingMult) cannot drop the strike and wander.
    if !cfg.mode_macro
        && !override_active
        && best_idx == 0
        && root_uid < state.n_actors
        && !pub_view.is_stripped_enemy(root_uid)
        && res.cands.len() >= 2
    {
        let ra = &state.actors[root_uid];
        if ra.alive() && !ra.is_ranged() && !ra.is_chief() && ra.tile >= 0 {
            let pri_r = AttackProfile::primary_of(ra);
            let mut has_active_standing = false;
            for j in 0..state.n_actors {
                if !pub_view.is_actor_visible(j) {
                    continue;
                }
                let fe = &state.actors[j];
                if !fe.is_immobile_mortar()
                    && fe.side != ra.side
                    && fe.morale != MORALE_FLEEING
                {
                    let d = state.map.tile_dist(ra.tile, fe.tile);
                    let dl = (state.map.levels[ra.tile as usize] - state.map.levels[fe.tile as usize]).abs();
                    if d >= pri_r.min_r && d <= pri_r.max_r && dl <= 1 {
                        has_active_standing = true;
                        break;
                    }
                }
            }
            if !has_active_standing {
                let max_vis_q = (0..cand_q.len().min(cand_visits.len()))
                    .filter(|&j| j == 0 || cand_visits[j] >= 8)
                    .map(|j| cand_q[j])
                    .fold(f64::NEG_INFINITY, f64::max);
                let mut pick_i = 0usize;
                let mut pick_q = f64::NEG_INFINITY;
                for i in 1..res.cands.len().min(cand_diff.len()).min(cand_visits.len()) {
                    let c = res.cands[i];
                    if c.kind != ATTACK_PRIMARY_KIND || cand_visits[i] < 8 {
                        continue;
                    }
                    let tu = c.target_uid as usize;
                    if tu >= state.n_actors || !pub_view.is_alive_public(tu) || state.actors[tu].tile < 0 {
                        continue;
                    }
                    let fe = &state.actors[tu];
                    if fe.morale != MORALE_FLEEING || pub_view.zoc_count_at(fe.tile, fe.side) < 1 {
                        continue;
                    }
                    if cand_diff[i] >= -0.05 && cand_q[i] + 0.10 >= max_vis_q && cand_q[i] > pick_q {
                        pick_q = cand_q[i];
                        pick_i = i;
                    }
                }
                if pick_i > 0 {
                    best_idx = pick_i;
                    best_cand = res.cands[pick_i];
                    override_active = true;
                    gap = cand_diff[pick_i].max(0.0);
                }
            }
        }
    }

    // Gen 88 §1.1 / §3.3 `consensus_top1`: Plan B & Plan A independently agree `cand 0 (base)` is optimal
    // (never force a suboptimal override just to inflate override rate!).
    let mut consensus_top1 = if !cfg.mode_macro && !override_active && best_idx == 0 && !cand_q.is_empty() {
        let q0 = cand_q[0];
        let mut best_alt_q = f64::NEG_INFINITY;
        for i in 1..cand_q.len().min(cand_visits.len()) {
            if cand_visits[i] >= 8 && cand_q[i] > best_alt_q {
                best_alt_q = cand_q[i];
            }
        }
        best_alt_q <= q0 + 0.15
    } else {
        false
    };

    let (base_materialized, materialized_cand, park_after_move, follow_up, follow_up_meta) = if !cfg.mode_macro {
        let tree_fu = res.root_follow_ups.get(best_idx).copied().flatten();
        let sa_pub = pub_view.as_public_state_for_cands();
        let mut plan = resolve_scheme_a_plan(
            sa_pub.as_ref(),
            root_uid,
            regime_idx,
            override_active,
            best_cand,
            tree_fu,
            cfg.rng_seed,
        );
        let eff_cand = plan.1.unwrap_or(best_cand);
        if let Some(esc_idx) = try_low_ap_fire_escape_override(
            sa_pub.as_ref(),
            &pub_view,
            root_uid,
            eff_cand,
            &res.cands,
            &cand_visits,
            &cand_q,
        ) {
            best_idx = esc_idx;
            best_cand = res.cands[esc_idx];
            override_active = true;
            consensus_top1 = false;
            let tree_fu_esc = res.root_follow_ups.get(esc_idx).copied().flatten();
            plan = resolve_scheme_a_plan(
                sa_pub.as_ref(),
                root_uid,
                fallback_regime,
                true,
                best_cand,
                tree_fu_esc,
                cfg.rng_seed,
            );
        }
        plan
    } else {
        (false, None, false, None, FollowUpPlanMeta::default())
    };

    planb_profile_record_decision(
        t0.elapsed().as_nanos() as u64,
        (nn_ms.max(0.0) * 1e6) as u64,
    );

    PlanBDecisionOutput {
        mode_macro: cfg.mode_macro,
        regime_idx,
        active_regime,
        switched,
        override_active,
        consensus_top1,
        fast_screened: false,
        best_idx,
        best_cand,
        gap,
        combined,
        cand_q,
        cand_visits,
        nn_probs,
        nn_val,
        nn_ms,
        total_sims: res.total_sims,
        max_depth_reached: res.max_depth_reached,
        min_nodes_expanded: res.min_nodes_expanded,
        critical_ext: res.critical_ext,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        eff_budget_ms: budget_ms,
        pre_prune_cands,
        search_cands: if cfg.capture_4table { res.cands } else { Vec::new() },
        base_materialized,
        materialized_cand,
        park_after_move,
        follow_up,
        follow_up_meta,
    }
}
