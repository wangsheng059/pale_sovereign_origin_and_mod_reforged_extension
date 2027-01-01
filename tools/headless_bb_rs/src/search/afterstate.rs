use super::board_features::{
    F_CAND, F_ENT, F_GLOBAL, F_PAIR, MAX_NN_CANDS, MAX_NN_ENTITIES,
};
use super::cand_features::{extract_public_cands_meta_from_public, extract_public_cands_meta_view};
use super::compact::{
    compute_afterstate_rs, extract_compact_board, extract_compact_board_cached,
    extract_compact_board_from_public, extract_compact_board_view, f32_to_f16_bits,
    write_pair_from_compact_strided, CompactBoardState,
};
use super::config::{compute_g_open_from_compact, effective_expected_afterstate_prior};
use super::doctrine_router::{
    compute_map_sym_flags_from_board_counts, pack_tac24_from_ent, route_doctrine_state,
    route_regime_state, route_sym_from_counts, route_sym_state,
};
use super::g92_head::{
    active_g92_head_has_value, clean_glob_16, clear_g92_head, load_g92_head_from_bytes,
    swap_glob_16, swap_tac24, with_active_g92_head, G92Head, G92H_TAC_DIM,
};
use super::tree::{
    descend_puct_to_frontier, finish_popped_actor_turn, is_enemy_min_hvt_in_state,
    resolve_enemy_regime, sync_actor_rng, u_pve_from_nn_aux, value_to_bb_score, DescendResult,
    PuctNode,
};
use crate::combat::*;
use crate::ort_eval;
use crate::policy::*;
use crate::procgen::{
    generate_procedural_battle, GEN80_ENEMY_SCHED, GEN81_ENEMY_SCHED, GEN84_ENEMY_SCHED,
};
use crate::state::*;
use rayon::prelude::*;
use std::sync::{Mutex, OnceLock};
use std::time::Instant;

/// Single curated Gen 84 True Afterstate MCTS trajectory record (`.zbin v5` adds `q_sym_vals`, `pve_aux[K*5]`, `z_outcome`, `z_ally_loss`, `z_enemy_clr`).
pub struct AfterstateNodeRecord {
    pub k: u8,
    pub is_macro: u8,
    pub eco_id: u8, // 0=Pale, 1=PureLiving, 2=Beasts, 3=SelfPlayMirror
    pub pre_state: CompactBoardState,
    pub post_states: Vec<CompactBoardState>,
    pub cand_feats: Vec<f32>, // k * F_CAND
    pub q_vals: Vec<f32>,     // k (active utility: U_pve on PvE, Q_sym on Mirror)
    pub pi_vals: Vec<f32>,    // k (sharpened MCTS policy target pi_mcts)
    pub aux_risk: Vec<f32>,   // k * 2: [p_core_dead_next_r, p_morale_collapse_next_r]
    pub se_vals: Vec<f32>,    // k: paired CRN standard error SE(Q_k - Q_0)
    pub sd_vals: Vec<f32>,    // k: per-candidate rollout standard deviation SD(Q_k)
    pub v_root: f32,          // MCTS tree root value (strictly zero-sum Ironman Q_sym scale)
    pub z_sym: f32,           // Independent terminal outcome Z_sym (strictly zero-sum Ironman Q_sym scale)
    pub q_sym_vals: Vec<f32>, // k: strictly zero-sum Ironman Q_sym per candidate
    pub pve_aux: Vec<f32>,    // k * 5: [P_win, P_timeout, P_loss, E_ally_core_loss, E_enemy_cleared]
    pub z_outcome: u8,        // 0=win, 1=timeout, 2=loss
    pub z_ally_loss: f32,     // terminal ally core loss fraction in [0, 1]
    pub z_enemy_clr: f32,     // terminal enemy cleared fraction in [0, 1]
}

#[inline]
fn count_side0_core_and_broken(b: &FlatBattleState) -> (i32, i32) {
    let mut core_alive = 0i32;
    let mut broken = 0i32;
    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if a.alive() && a.side == 0 && !a.non_combatant() && !a.is_summon() {
            core_alive += 1;
            if !a.is_undead() && (a.morale == MORALE_BREAKING || a.morale == MORALE_FLEEING) {
                broken += 1;
            }
        }
    }
    (core_alive, broken)
}

#[inline]
fn classify_eco_id(b: &FlatBattleState) -> u8 {
    let mut p_has_chief = false;
    let mut e_has_chief = false;
    let mut n_beasts = 0i32;
    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if !a.alive() || a.non_combatant() || a.is_summon() {
            continue;
        }
        if a.side == 0 {
            if a.is_pale_mentor() { p_has_chief = true; }
        } else {
            if a.is_pale_mentor() { e_has_chief = true; }
            if (a.flags & FL_BEAST) != 0 || (a.effects & EFF_UNHOLD_RACIAL) != 0 {
                n_beasts += 1;
            }
        }
    }
    // 3 = Self-Play / Fair Mirror (explicit `is_mirror` flag or Pale Civil War; NEVER misclassify 16-man Peasant Militia PvE!)
    if b.is_mirror || (p_has_chief && e_has_chief) {
        return 3;
    }
    if b.oath > 0 || p_has_chief {
        return 0;
    }
    if n_beasts >= 2 { 2 } else { 1 }
}

/// Evaluate `K` candidates with 1-round risk tracking, 50/50 Plan A / Aggro opponent mix,
/// exact paired CRN standard error `SE(Q_k - Q_0)`, per-arm standard deviation `SD(Q_k)`,
/// optional Enemy HVT adversarial Min-node probe, optional batched `B=64/128` `V_6R` hybrid control variate
/// (`(1 - w) * Q_full + w * V_6R`), and optional sample-split Sequential Racing (`n_full_all` on all `K`,
/// extra rollouts `n_full_all..n_rollouts` on `top_subset` including arm `0`)!
#[allow(clippy::too_many_arguments)]
pub fn eval_afterstate_teacher_rollouts(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    fallback_regime: u8,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
    adv_hvt_min: bool,
    enemy_aggro_mode: u8,
    v6r_blend_w: f32,
    n_full_all: usize,
    top_subset: Option<&[bool]>,
) -> (Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>) {
    eval_afterstate_teacher_rollouts_h(
        state,
        root_uid,
        cands,
        fallback_regime,
        n_rollouts,
        max_rounds,
        base_seed,
        adv_hvt_min,
        enemy_aggro_mode,
        v6r_blend_w,
        n_full_all,
        top_subset,
        6,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn eval_afterstate_teacher_rollouts_h(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    fallback_regime: u8,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
    adv_hvt_min: bool,
    enemy_aggro_mode: u8,
    v6r_blend_w: f32,
    n_full_all: usize,
    top_subset: Option<&[bool]>,
    leaf_horizon_r: u16,
) -> (Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>) {
    let (q, r, se, sd, _, _) = eval_afterstate_teacher_rollouts_v5(
        state,
        root_uid,
        cands,
        fallback_regime,
        n_rollouts,
        max_rounds,
        base_seed,
        adv_hvt_min,
        enemy_aggro_mode,
        v6r_blend_w,
        n_full_all,
        top_subset,
        leaf_horizon_r,
    );
    (q, r, se, sd)
}

/// Gen 84 extended teacher rollout evaluator: returns `(q_vals, aux_risk[K*2], se_vals, sd_vals, q_sym_vals, pve_aux[K*5])`.
#[allow(clippy::too_many_arguments)]
pub fn eval_afterstate_teacher_rollouts_v5(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    fallback_regime: u8,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
    adv_hvt_min: bool,
    enemy_aggro_mode: u8,
    v6r_blend_w: f32,
    n_full_all: usize,
    top_subset: Option<&[bool]>,
    leaf_horizon_r: u16,
) -> (Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>) {
    let k = cands.len();
    let n_roll = n_rollouts.max(1);
    let n_all = if top_subset.is_some() { n_full_all.clamp(1, n_roll) } else { n_roll };
    let use_v6r = v6r_blend_w > 1e-4 && ort_eval::has_afterstate_model();
    let blend_w = v6r_blend_w.clamp(0.0, 0.9);
    let (init_core, init_brk) = count_side0_core_and_broken(state);
    let r_next = (state.round + 1).min(max_rounds);
    let r_cut = (state.round + leaf_horizon_r).min(max_rounds);
    let state_use_pve = !state.is_mirror && state.use_u_pve;

    // Store raw per-(ri, ci) active utility (`U_pve` or `Q_sym`) and strict `Q_sym` scores!
    let mut sc_mat = vec![f64::NAN; n_roll * k];
    let mut qsym_mat = vec![f64::NAN; n_roll * k];
    let mut risk_sum = vec![0.0f64; k * 2];
    let mut pve_aux_sum = vec![0.0f64; k * 5]; // [win, timeout, loss, ally_loss, enemy_clr]
    let mut arm_cnt = vec![0usize; k];
    let mut v6r_boards: Vec<CompactBoardState> = Vec::new();
    let mut v6r_slots: Vec<usize> = Vec::new();

    for ri in 0..n_roll {
        let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
        let e_rg = resolve_enemy_regime(enemy_aggro_mode, ri);
        for ci in 0..k {
            if ri >= n_all {
                if let Some(mask) = top_subset {
                    if ci != 0 && !mask.get(ci).copied().unwrap_or(false) {
                        continue;
                    }
                }
            }
            let mut b = state.fast_clone(sync_seed);
            if root_uid < b.n_actors && b.actors[root_uid].alive() {
                sync_actor_rng(&mut b, sync_seed, root_uid);
                let res = execute_candidate_rs(&mut b, root_uid, &cands[ci], fallback_regime);
                if res == 2 {
                    wait_actor_turn(&mut b, root_uid);
                } else if res == 0 {
                    b.actors[root_uid].is_turn_done = 1;
                    on_actor_turn_end(&mut b, root_uid);
                } else {
                    finish_popped_actor_turn(&mut b, root_uid, fallback_regime, sync_seed);
                }
            }
            if adv_hvt_min {
                let mut steps = 0;
                while steps < 10 && b.tq_head < b.tq_tail {
                    let nu = b.turn_queue[b.tq_head] as usize;
                    if nu >= b.n_actors || !b.actors[nu].alive() || b.actors[nu].is_turn_done != 0 {
                        b.tq_head += 1;
                        continue;
                    }
                    if b.actors[nu].side == 1 && b.actors[nu].ap >= 4 && is_enemy_min_hvt_in_state(&b, nu) {
                        b.tq_head += 1;
                        sync_actor_rng(&mut b, sync_seed, nu);
                        if b.actors[nu].wait_spent == 0 && !on_actor_turn_start(&mut b, nu) {
                            break;
                        }
                        let mc = generate_enemy_min_cands_rs(&b, nu, 3);
                        if mc.len() >= 2 {
                            let mut worst_sc = f32::INFINITY;
                            let mut worst_state: Option<FlatBattleState> = None;
                            for m_cand in mc.iter().take(3) {
                                let mut bm = b.fast_clone(sync_seed ^ 0xA11C_E551);
                                let mr = execute_candidate_rs(&mut bm, nu, m_cand, e_rg);
                                if mr == 2 { wait_actor_turn(&mut bm, nu); }
                                else if mr == 0 { bm.actors[nu].is_turn_done = 1; on_actor_turn_end(&mut bm, nu); }
                                else { finish_popped_actor_turn(&mut bm, nu, e_rg, sync_seed); }
                                let mut bm_probe = bm.fast_clone(sync_seed ^ 0xBEEF_0001);
                                let tgt_mr = (bm_probe.round + 2).min(max_rounds);
                                let (_, sc_m, _) = playout_battle(&mut bm_probe, fallback_regime, e_rg, tgt_mr, sync_seed);
                                if sc_m < worst_sc {
                                    worst_sc = sc_m;
                                    worst_state = Some(bm);
                                }
                            }
                            if let Some(ws) = worst_state {
                                b = ws;
                            }
                        } else {
                            finish_popped_actor_turn(&mut b, nu, e_rg, sync_seed);
                        }
                        break;
                    }
                    b.tq_head += 1;
                    sync_actor_rng(&mut b, sync_seed, nu);
                    if b.actors[nu].wait_spent == 0 && !on_actor_turn_start(&mut b, nu) {
                        continue;
                    }
                    let rg = if b.actors[nu].side == 0 { fallback_regime } else { e_rg };
                    finish_popped_actor_turn(&mut b, nu, rg, sync_seed);
                    steps += 1;
                }
            }
            if b.round < r_next {
                let _ = playout_battle(&mut b, fallback_regime, e_rg, r_next, sync_seed);
            }
            let (c_next, b_next) = count_side0_core_and_broken(&b);
            if c_next < init_core {
                risk_sum[ci * 2] += 1.0;
            }
            if b_next > init_brk {
                risk_sum[ci * 2 + 1] += 1.0;
            }
            let slot = ri * k + ci;
            if use_v6r && r_cut < max_rounds {
                if b.round < r_cut && !is_battle_over(&b).0 {
                    let _ = playout_battle(&mut b, fallback_regime, e_rg, r_cut, sync_seed);
                }
                if !is_battle_over(&b).0 {
                    v6r_boards.push(extract_compact_board(&b));
                    v6r_slots.push(slot);
                }
            }
            let (winner, sc, _) = playout_battle(&mut b, fallback_regime, e_rg, max_rounds, sync_seed);
            let q_sym_sc = eval_endgame_score(&b);
            let (ally_loss, enemy_clr) = compute_pve_loss_and_clear_fracs(&b);
            sc_mat[slot] = sc as f64;
            qsym_mat[slot] = q_sym_sc as f64;
            if winner == 0 {
                pve_aux_sum[ci * 5 + 0] += 1.0;
            } else if winner == 1 {
                pve_aux_sum[ci * 5 + 2] += 1.0;
            } else {
                pve_aux_sum[ci * 5 + 1] += 1.0;
            }
            pve_aux_sum[ci * 5 + 3] += ally_loss as f64;
            pve_aux_sum[ci * 5 + 4] += enemy_clr as f64;
            arm_cnt[ci] += 1;
        }
    }

    if use_v6r && !v6r_boards.is_empty() {
        let n_max = v6r_boards.iter().map(|cb| cb.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
        if let Ok((v_preds, aux_flat, aux_dim)) = eval_afterstate_values_and_aux_1b(&v6r_boards, n_max) {
            let wf = blend_w as f64;
            let omw = 1.0 - wf;
            let mut sum_mc = 0.0f64;
            let mut sum_nn = 0.0f64;
            let mut cnt_cv = 0usize;
            let mut nn_scores = Vec::with_capacity(v6r_slots.len());
            for (vi, &slot) in v6r_slots.iter().enumerate() {
                let ns = if vi < v_preds.len() {
                    if state_use_pve && aux_dim >= 6 && (vi + 1) * aux_dim <= aux_flat.len() {
                        u_pve_from_nn_aux(v_preds[vi], &aux_flat[vi * aux_dim..(vi + 1) * aux_dim]) as f64
                    } else {
                        value_to_bb_score(v_preds[vi]) as f64
                    }
                } else {
                    0.0
                };
                nn_scores.push(ns);
                if vi < v_preds.len() && sc_mat[slot].is_finite() {
                    sum_mc += sc_mat[slot];
                    sum_nn += ns;
                    cnt_cv += 1;
                }
            }
            let cv_shift = if cnt_cv > 0 { (sum_mc - sum_nn) / (cnt_cv as f64) } else { 0.0 };
            for (vi, &slot) in v6r_slots.iter().enumerate() {
                if vi < v_preds.len() && sc_mat[slot].is_finite() {
                    sc_mat[slot] = omw * sc_mat[slot] + wf * (nn_scores[vi] + cv_shift);
                }
            }
        }
    }

    let mut q_sum = vec![0.0f64; k];
    let mut q_sq = vec![0.0f64; k];
    let mut d_sum = vec![0.0f64; k];
    let mut d_sq = vec![0.0f64; k];
    let mut qsym_sum = vec![0.0f64; k];
    let mut dsym_sum = vec![0.0f64; k];
    let mut pair_cnt = vec![0usize; k];

    for ri in 0..n_roll {
        let s0 = sc_mat[ri * k];
        let q0_s = qsym_mat[ri * k];
        for ci in 0..k {
            let sv = sc_mat[ri * k + ci];
            let qs = qsym_mat[ri * k + ci];
            if !sv.is_finite() {
                continue;
            }
            q_sum[ci] += sv;
            q_sq[ci] += sv * sv;
            qsym_sum[ci] += qs;
            if s0.is_finite() {
                let diff = sv - s0;
                d_sum[ci] += diff;
                d_sq[ci] += diff * diff;
                dsym_sum[ci] += qs - q0_s;
                pair_cnt[ci] += 1;
            }
        }
    }

    let mut q_out = vec![0.0f32; k];
    let mut qsym_out = vec![0.0f32; k];
    let mut r_out = vec![0.0f32; k * 2];
    let mut pve_aux_out = vec![0.0f32; k * 5];
    let mut se_out = vec![0.0f32; k];
    let mut sd_out = vec![0.0f32; k];
    let q0 = if !q_sum.is_empty() { (q_sum[0] / (arm_cnt[0].max(1) as f64)) as f32 } else { 0.0 };
    let qsym0 = if !qsym_sum.is_empty() { (qsym_sum[0] / (arm_cnt[0].max(1) as f64)) as f32 } else { 0.0 };
    for ci in 0..k {
        let n = arm_cnt[ci].max(1) as f64;
        let mq_marg = q_sum[ci] / n;
        q_out[ci] = if ci == 0 {
            q0
        } else if pair_cnt[ci] > 0 {
            q0 + ((d_sum[ci] / (pair_cnt[ci] as f64)) as f32)
        } else {
            mq_marg as f32
        };
        qsym_out[ci] = if ci == 0 {
            qsym0
        } else if pair_cnt[ci] > 0 {
            qsym0 + ((dsym_sum[ci] / (pair_cnt[ci] as f64)) as f32)
        } else {
            (qsym_sum[ci] / n) as f32
        };
        r_out[ci * 2] = (risk_sum[ci * 2] / n) as f32;
        r_out[ci * 2 + 1] = (risk_sum[ci * 2 + 1] / n) as f32;
        for a in 0..5 {
            pve_aux_out[ci * 5 + a] = (pve_aux_sum[ci * 5 + a] / n) as f32;
        }
        if arm_cnt[ci] > 1 {
            let qv = ((q_sq[ci] - n * mq_marg * mq_marg) / (n - 1.0)).max(0.0);
            sd_out[ci] = qv.sqrt() as f32;
        }
        if ci > 0 && pair_cnt[ci] > 1 {
            let np = pair_cnt[ci] as f64;
            let md = d_sum[ci] / np;
            let var = ((d_sq[ci] - np * md * md) / (np - 1.0)).max(0.0);
            se_out[ci] = (var / np).sqrt() as f32;
        }
    }
    (q_out, r_out, se_out, sd_out, qsym_out, pve_aux_out)
}

/// Fast single-thread multi-ply PUCT MCTS root explorer (`K <= 24`, `depth <= 3`, Enemy HVT Min nodes)
/// using ONE root GPU forward pass + batched `B <= 32` Value-Leaf evaluation per wave!
/// Returns `(puct_visits[0..K], puct_q[0..K])` strictly from public belief `pub_b` (0 FoW leak!).
fn probe_puct_root_visits_g82(
    pub_b: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    leaf_horizon_r: u16,
    n_sims: usize,
    base_seed: u64,
) -> (Vec<u32>, Vec<f32>) {
    let k = cands.len();
    if k == 0 {
        return (Vec::new(), Vec::new());
    }
    let mut priors = vec![1.0f32 / (k as f32); k];
    let mut init_v = 0.0f32;
    if has_afterstate_scorer() {
        if let Ok((_, nn_p, v_pre_anti, _, _, nn_cands, _)) =
            eval_afterstate_single_node(pub_b, root_uid, REGIME_DEFAULT, false, 1.15)
        {
            init_v = value_to_bb_score(v_pre_anti);
            if nn_p.len() == k && nn_cands.len() == k {
                let mut s = 0.0f32;
                for ci in 0..k {
                    let hp = if cands[ci].kind == 0 {
                        0.12f32
                    } else {
                        ((cands[ci].prio_q as f32 - 55.0).max(8.0) / 300.0).clamp(0.025, 0.14)
                    };
                    let p_mix = (0.80 * nn_p[ci] + 0.20 * hp).max(0.025);
                    priors[ci] = p_mix;
                    s += p_mix;
                }
                for p in &mut priors {
                    *p /= s.max(1e-6);
                }
            }
        }
    } else {
        let mut s = 0.0f32;
        for ci in 0..k {
            let hp = if cands[ci].kind == 0 {
                1.35f32
            } else {
                ((cands[ci].prio_q as f32 - 55.0).max(10.0) / 40.0).clamp(0.25, 1.40)
            };
            priors[ci] = hp;
            s += hp;
        }
        for p in &mut priors {
            *p /= s.max(1e-6);
        }
    }

    let nb = 4usize;
    let beliefs: Vec<FlatBattleState> = (0..nb)
        .map(|bi| {
            let bs = base_seed ^ ((bi as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            pub_b.clone_public_belief(bs, true)
        })
        .collect();
    let mut arena: Vec<PuctNode> = Vec::with_capacity(64);
    arena.push(PuctNode::new_with_side(root_uid, cands.to_vec(), Some(&priors), false));

    let sims_tot = n_sims.max(k + 4);
    let wave_sz = 16usize;
    let n_waves = (sims_tot + wave_sz - 1) / wave_sz;
    let t0 = Instant::now();
    let r_cut = (pub_b.round + leaf_horizon_r).min(34);
    let use_nn_leaf = ort_eval::has_afterstate_model();

    for w in 0..n_waves {
        let cur_w = (sims_tot - w * wave_sz).min(wave_sz);
        if cur_w == 0 {
            break;
        }
        let mut vloss = vec![0u32; k];
        let mut desc_batch: Vec<(DescendResult, u64, u8)> = Vec::with_capacity(cur_w);
        for si in 0..cur_w {
            let g_idx = w * wave_sz + si;
            let tot_n = (arena[0].total_visits.max(1) as f64 + si as f64).sqrt();
            let mut best_a = 0usize;
            let mut best_u = f64::NEG_INFINITY;
            for ci in 0..k {
                let vn = arena[0].visits[ci] + vloss[ci];
                let q_mean = if arena[0].visits[ci] > 0 {
                    arena[0].q_sum[ci] / (arena[0].visits[ci] as f64)
                } else {
                    init_v as f64
                };
                let u = 42.0 * (priors[ci] as f64) * tot_n / (1.0 + vn as f64);
                if q_mean + u > best_u {
                    best_u = q_mean + u;
                    best_a = ci;
                }
            }
            vloss[best_a] += 1;
            let sync_seed = base_seed ^ ((g_idx as u64 + 1).wrapping_mul(104_729));
            let e_rg = resolve_enemy_regime(1, g_idx);
            let mut d = descend_puct_to_frontier(
                None,
                &arena,
                &beliefs[g_idx % nb],
                best_a,
                REGIME_DEFAULT,
                e_rg,
                sync_seed,
                32.0,
                3,
                false,
                true,
                true,
                true,
                t0,
                5000,
            );
            if !d.is_terminal {
                if let Some((pn, pa, nu, is_min, child_cands)) = d.pending_expand.take() {
                    if arena.len() < 96 && arena[pn].children[pa].is_none() {
                        let c_use: Vec<CandidateAction> = if is_min && child_cands.len() > 3 {
                            child_cands.into_iter().take(3).collect()
                        } else {
                            child_cands
                        };
                        let idx = arena.len();
                        arena.push(PuctNode::new_with_side(nu, c_use, None, is_min));
                        arena[pn].children[pa] = Some(idx);
                    }
                    if let Some(cidx) = arena[pn].children[pa] {
                        let c_arm = g_idx % arena[cidx].cands.len();
                        let cc = arena[cidx].cands[c_arm];
                        d.path.push((cidx, c_arm));
                        let rg = if is_min { e_rg } else { REGIME_DEFAULT };
                        let r_c = execute_candidate_rs(&mut d.state, nu, &cc, rg);
                        if r_c == 2 {
                            wait_actor_turn(&mut d.state, nu);
                        } else if r_c == 0 {
                            d.state.actors[nu].is_turn_done = 1;
                            on_actor_turn_end(&mut d.state, nu);
                        } else {
                            finish_popped_actor_turn(&mut d.state, nu, rg, sync_seed);
                        }
                    } else {
                        let rg = if is_min { e_rg } else { REGIME_DEFAULT };
                        finish_popped_actor_turn(&mut d.state, nu, rg, sync_seed);
                    }
                }
                if d.state.round < r_cut && !is_battle_over(&d.state).0 {
                    let _ = playout_battle(&mut d.state, REGIME_DEFAULT, e_rg, r_cut, sync_seed);
                }
                let (ended_now, _) = is_battle_over(&d.state);
                if ended_now {
                    d.is_terminal = true;
                    d.term_score = eval_battle_utility(&d.state, false);
                }
            }
            desc_batch.push((d, sync_seed, e_rg));
        }

        let mut leaf_boards: Vec<CompactBoardState> = Vec::with_capacity(cur_w);
        let mut leaf_idxs: Vec<usize> = Vec::with_capacity(cur_w);
        let use_pve_leaf = !pub_b.is_mirror && pub_b.use_u_pve;
        for (bi, (d, _, _)) in desc_batch.iter().enumerate() {
            if !d.is_terminal && use_nn_leaf {
                leaf_boards.push(extract_compact_board(&d.state));
                leaf_idxs.push(bi);
            }
        }
        let mut scores = vec![0.0f32; cur_w];
        let mut got_nn = vec![false; cur_w];
        if !leaf_boards.is_empty() {
            let n_max = leaf_boards.iter().map(|cb| cb.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
            if let Ok((vp, aux_f, aux_d)) = eval_afterstate_values_and_aux_1b(&leaf_boards, n_max) {
                for (vi, &bi) in leaf_idxs.iter().enumerate() {
                    if vi < vp.len() {
                        scores[bi] = if use_pve_leaf && aux_d >= 6 && (vi + 1) * aux_d <= aux_f.len() {
                            u_pve_from_nn_aux(vp[vi], &aux_f[vi * aux_d..(vi + 1) * aux_d])
                        } else {
                            value_to_bb_score(vp[vi])
                        };
                        got_nn[bi] = true;
                    }
                }
            }
        }
        for (bi, (mut d, sync_seed, e_rg)) in desc_batch.into_iter().enumerate() {
            let sc = if d.is_terminal {
                d.term_score
            } else if got_nn[bi] {
                scores[bi]
            } else {
                let (_, sc_f, _) = playout_battle(&mut d.state, REGIME_DEFAULT, e_rg, 34, sync_seed);
                sc_f
            };
            let v = sc as f64;
            for &(ni, ai) in &d.path {
                arena[ni].q_sum[ai] += v;
                arena[ni].q_sq[ai] += v * v;
                arena[ni].visits[ai] += 1;
                arena[ni].total_visits += 1;
            }
        }
    }

    let visits = arena[0].visits.clone();
    let q_est: Vec<f32> = (0..k)
        .map(|ci| {
            if visits[ci] > 0 {
                (arena[0].q_sum[ci] / (visits[ci] as f64)) as f32
            } else {
                init_v
            }
        })
        .collect();
    (visits, q_est)
}

/// Gen 81 Phase 1: Independent Sample-Split 3-Stage Sequential Racing + Batched V_6R Control Variate + Lightweight DAgger!
/// - Strictly Train-only snapshots (`>= 40%` real pool) + Gen 81 ProcGen (`eco_mode=3`: Peasant16 + GladElite12 + Heavy Orcs + Multi-Champ, exact 40/35/25 mix!).
/// - `n_screen == 0`: STRICT UNBIASED VALIDATION MODE (`val_crn32` / `val_crn64`: ZERO pre-screening, ZERO V_6R blend, ZERO DAgger -> 100% pure 34R real terminal!).
/// - `n_screen > 0`: Stage A (`n_screen` CPU-only) strictly routes nodes -> INDEPENDENT Stage B (`n_refine` clear / `n_tight` tight Top-3 subset + arm 0) with batched `B=64/128` `V_6R` control variate!
/// - Writes exact `se_vals` and `sd_vals` into `.zbin v2` (`<= +48B/node`).
#[allow(clippy::too_many_arguments)]
pub fn generate_afterstate_records(
    train_states: &[FlatBattleState],
    n_procgen: usize,
    nodes_per_battle: usize,
    n_screen: usize,
    n_refine: usize,
    hard_delta: f32,
    quiet_keep_prob: f32,
    base_seed: u64,
    adv_hvt_min: bool,
    q_abs_max: f32,
    eco_mode: u8,
    n_tight: usize,
    v6r_blend_w: f32,
    dagger_prob: f32,
) -> (Vec<AfterstateNodeRecord>, usize) {
    generate_afterstate_records_ext(
        train_states,
        n_procgen,
        nodes_per_battle,
        n_screen,
        n_refine,
        hard_delta,
        quiet_keep_prob,
        base_seed,
        adv_hvt_min,
        q_abs_max,
        eco_mode,
        n_tight,
        v6r_blend_w,
        dagger_prob,
        6,
        32,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn generate_afterstate_records_ext(
    train_states: &[FlatBattleState],
    n_procgen: usize,
    nodes_per_battle: usize,
    n_screen: usize,
    n_refine: usize,
    hard_delta: f32,
    quiet_keep_prob: f32,
    base_seed: u64,
    adv_hvt_min: bool,
    q_abs_max: f32,
    eco_mode: u8,
    n_tight: usize,
    v6r_blend_w: f32,
    dagger_prob: f32,
    leaf_horizon_r: u16,
    mcts_sims: usize,
) -> (Vec<AfterstateNodeRecord>, usize) {
    let total_jobs = train_states.len() + n_procgen;
    let can_dagger = n_screen > 0 && dagger_prob > 1e-4 && has_afterstate_scorer();
    let eff_v6r = if n_screen == 0 { 0.0 } else { v6r_blend_w };
    let use_gen82_mcts = eco_mode >= 4;
    let use_gen84_ei = eco_mode >= 5;
    let per_job: Vec<(Vec<AfterstateNodeRecord>, usize)> = (0..total_jobs)
        .into_par_iter()
        .map(|job_i| {
            let jseed = base_seed ^ ((job_i as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
            let mut proc_eco_override: Option<u8> = None;
            let mut b = if job_i < train_states.len() {
                let mut cl = train_states[job_i].fast_clone(jseed);
                if use_gen82_mcts {
                    cl.gen82_living_tactics = true;
                }
                if use_gen84_ei {
                    cl.use_u_pve = !cl.is_mirror;
                }
                cl
            } else {
                let pi = job_i - train_states.len();
                let tier = (pi % 3) as u8;
                let (p_style, e_family) = if eco_mode >= 4 {
                    const G82_P_SCHED: [u8; 20] = [
                        3, 5, 8, 4, 6, 9, 10, 0, 7, 3,
                        0, 8, 4, 6, 9, 5, 1, 10, 7, 2,
                    ];
                    let slot = pi / 3;
                    let ps = G82_P_SCHED[slot % G82_P_SCHED.len()];
                    let ef = if ps == 5 {
                        ((slot / 5 + (pi % 3)) % 5) as u8
                    } else if eco_mode >= 5 {
                        GEN84_ENEMY_SCHED[(slot * 7 + slot / 20) % GEN84_ENEMY_SCHED.len()]
                    } else {
                        GEN81_ENEMY_SCHED[(slot * 7 + slot / 20) % GEN81_ENEMY_SCHED.len()]
                    };
                    proc_eco_override = Some(if matches!(ps, 5 | 6 | 7) {
                        3
                    } else if ps == 4 || ps == 10 {
                        0
                    } else if matches!(ef % 12, 4 | 5 | 6) {
                        2
                    } else {
                        1
                    });
                    (ps, ef)
                } else if eco_mode == 3 {
                    // Gen 81 Unified ProcGen Schedule (combined with 42% real snaps -> exact 40% Living / 35% Pale / 25% Self-Play Mirror!):
                    //   Pure-Living PvE (10/20 = 50%): Heavy2H(3)x2, Peasant16(8)x2, GladElite12(9)x2, Balanced(0)x2, Anatomist(1), Skirmish(2)
                    //   Pale PvE        (4/20 = 20%): Pale(4)x4
                    //   Self-Play       (6/20 = 30%): CampMirror(5)x2, CrossLivingCW(6, incl. Peasant16/GladElite12)x2, PaleCW(7)x2
                    const G81_P_SCHED: [u8; 20] = [
                        3, 5, 8, 4, 6, 9, 4, 0, 7, 3,
                        0, 8, 4, 6, 9, 5, 1, 4, 7, 2,
                    ];
                    let slot = pi / 3;
                    let ps = G81_P_SCHED[slot % G81_P_SCHED.len()];
                    let ef = if ps == 5 {
                        ((slot / 5 + (pi % 3)) % 5) as u8
                    } else {
                        GEN81_ENEMY_SCHED[(slot * 7 + slot / 20) % GEN81_ENEMY_SCHED.len()]
                    };
                    proc_eco_override = Some(if matches!(ps, 5 | 6 | 7) {
                        3
                    } else if ps == 4 {
                        0
                    } else if matches!(ef % 12, 4 | 5 | 6) {
                        2
                    } else {
                        1
                    });
                    (ps, ef)
                } else if eco_mode == 2 {
                    const G80_P_SCHED: [u8; 20] = [
                        3, 5, 0, 4, 6, 3, 4, 1, 7, 3,
                        5, 2, 4, 6, 3, 5, 0, 4, 7, 1,
                    ];
                    let slot = pi / 3;
                    let ps = G80_P_SCHED[slot % G80_P_SCHED.len()];
                    if matches!(ps, 5 | 6 | 7) {
                        proc_eco_override = Some(3);
                    }
                    let ef = if ps == 5 {
                        ((slot / 5 + (pi % 3)) % 5) as u8
                    } else {
                        GEN80_ENEMY_SCHED[(slot * 7 + slot / 20) % GEN80_ENEMY_SCHED.len()]
                    };
                    (ps, ef)
                } else if eco_mode == 1 {
                    const P_SCHED: [u8; 8] = [0, 1, 2, 3, 3, 3, 5, 4];
                    const E_SCHED: [u8; 8] = [4, 4, 0, 1, 2, 3, 4, 5];
                    let ps = P_SCHED[(pi / 3) % P_SCHED.len()];
                    let ef = if ps == 4 { 4 } else { E_SCHED[(pi / 24) % E_SCHED.len()] };
                    (ps, ef)
                } else {
                    let ps = ((pi / 3) % 6) as u8;
                    let ef = GEN80_ENEMY_SCHED[(pi / 18) % GEN80_ENEMY_SCHED.len()];
                    (ps, ef)
                };
                let mut pb = generate_procedural_battle(jseed, tier, p_style, e_family);
                if use_gen82_mcts {
                    pb.gen82_living_tactics = true;
                }
                if use_gen84_ei {
                    pb.use_u_pve = !pb.is_mirror;
                }
                pb
            };

            let mut rng = FastRng::new(jseed ^ 0x1234_5678);
            let mut local_recs = Vec::with_capacity(nodes_per_battle);
            let mut scanned = 0usize;
            let explore_reg = (rng.next_u64() % 4) as u8;
            let traj_enemy_reg = resolve_enemy_regime(1, job_i); // 50% Plan A + 50% REGIME_ENEMY_AGGRO trajectory diversity!
            let use_dagger_job = can_dagger && rng.next_f32() < dagger_prob;
            let eco_id = proc_eco_override.unwrap_or_else(|| classify_eco_id(&b));
            let term_max_r: u16 = if use_gen84_ei {
                if b.is_mirror { 40 } else { 32 }
            } else {
                34
            };
            let max_traj_steps: usize = if use_gen84_ei { 26 } else { 18 };

            let max_per_round: usize = if use_gen82_mcts || nodes_per_battle <= 4 { 1 } else { 2 };
            let early_cap_g82: usize = (nodes_per_battle + 1) / 2;
            let mut early_kept_g82 = 0usize;
            for _step_round in 0..max_traj_steps {
                let (ended, _) = is_battle_over(&b);
                if ended || local_recs.len() >= nodes_per_battle {
                    break;
                }
                start_new_round(&mut b);
                let mut round_kept = 0usize;
                while let Some(u16_id) = b.pop_tq() {
                    let (e2, _) = is_battle_over(&b);
                    if e2 || local_recs.len() >= nodes_per_battle {
                        break;
                    }
                    let uid = u16_id as usize;
                    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
                        continue;
                    }
                    if b.actors[uid].wait_spent == 0 && !on_actor_turn_start(&mut b, uid) {
                        continue;
                    }

                    let mut took_custom_action = false;
                    if b.actors[uid].side == 0 && !b.is_ai_ally(uid) && (b.actors[uid].ap >= 4 || b.actors[uid].can_second_wind_wait()) {
                        // Zero-copy public view first so rejected/uncontacted turns NEVER clone `FlatBattleState`!
                        let view_b = PublicBoardView::from_state(&b);
                        let n_vis_e = view_b.n_vis_enemies as usize;
                        let mut n_tot_e = 0usize;
                        for ei in 0..b.n_actors {
                            let ea = &b.actors[ei];
                            if ea.alive() && ea.side == 1 && !ea.non_combatant() {
                                n_tot_e += 1;
                            }
                        }
                        let active_contact = n_vis_e >= 2 || (n_vis_e >= 1 && n_tot_e <= 2);
                        let round_eligible = if !use_gen82_mcts {
                            true
                        } else if n_screen == 0 {
                            ((b.round as usize + job_i) % 2 == 1) || b.round >= 9
                        } else {
                            b.round > 6 || early_kept_g82 < early_cap_g82
                        };

                        if round_kept < max_per_round && active_contact && round_eligible {
                            let c_state = view_b.as_public_state_for_cands();
                            let cands = generate_candidates_rs(c_state.as_ref(), uid, MAX_NN_CANDS);
                            let sample_p = if use_gen82_mcts {
                                if n_screen == 0 {
                                    0.32f32
                                } else if b.round <= 6 {
                                    0.42f32
                                } else {
                                    0.48f32
                                }
                            } else if b.round <= 6 {
                                0.50f32
                            } else {
                                0.28f32
                            };
                            if cands.len() >= 2 && rng.next_f32() < sample_p {
                                let pub_b = c_state.as_ref();
                                scanned += 1;
                                let nseed = jseed ^ ((b.round as u64) * 1009 + (uid as u64) * 37 + (scanned as u64) * 13);

                                let (q_vals, aux_risk, se_vals, sd_vals, q_sym_vals, pve_aux, puct_visits_opt, keep) = if n_screen == 0 {
                                    // STRICT UNBIASED VALIDATION MODE (`val_crn32` / `val_crn64_g82`): ZERO pre-screening, ZERO V_H blend!
                                    let (qv, rv, sev, sdv, qsv, pav) = eval_afterstate_teacher_rollouts_v5(
                                        &b, uid, &cands, REGIME_DEFAULT, n_refine.max(8), term_max_r, nseed, adv_hvt_min, 1, 0.0, n_refine.max(8), None, leaf_horizon_r,
                                    );
                                    (qv, rv, sev, sdv, qsv, pav, None, true)
                                } else {
                                    // Stage A: fast CPU screen-only (NEVER mixed into output labels -> ZERO winner's curse!)
                                    let (qa, _, _, _, _, _) = eval_afterstate_teacher_rollouts_v5(
                                        &b, uid, &cands, REGIME_DEFAULT, n_screen.max(4), term_max_r, nseed, false, 1, 0.0, n_screen.max(4), None, leaf_horizon_r,
                                    );
                                    let is_contested = q_abs_max <= 0.0 || qa[0].abs() <= q_abs_max;
                                    let mut q_min = f32::INFINITY;
                                    let mut q_max = f32::NEG_INFINITY;
                                    let mut top1_a = f32::NEG_INFINITY;
                                    let mut top2_a = f32::NEG_INFINITY;
                                    for &x in &qa {
                                        if x < q_min { q_min = x; }
                                        if x > q_max { q_max = x; }
                                        if x >= top1_a {
                                            top2_a = top1_a;
                                            top1_a = x;
                                        } else if x > top2_a {
                                            top2_a = x;
                                        }
                                    }
                                    let spread_a = q_max - q_min;
                                    let gap12_a = (top1_a - top2_a).max(0.0);
                                    let is_clutch = !is_contested && qa[0].abs() <= 245.0 && spread_a >= 45.0 && rng.next_f32() < 0.35;
                                    let stage_b_seed = nseed ^ 0x7777_8101;
                                    if !is_contested && !is_clutch {
                                        if rng.next_f32() < 0.14 {
                                            let puct_v = if use_gen82_mcts && mcts_sims > 0 {
                                                Some(probe_puct_root_visits_g82(&pub_b, uid, &cands, leaf_horizon_r, (mcts_sims / 2).max(16), stage_b_seed ^ 0x55AA).0)
                                            } else {
                                                None
                                            };
                                            let (qb, rb, seb, sdb, qsb, pab) = eval_afterstate_teacher_rollouts_v5(
                                                &b, uid, &cands, REGIME_DEFAULT, 12, term_max_r, stage_b_seed, false, 1, eff_v6r, 12, None, leaf_horizon_r,
                                            );
                                            (qb, rb, seb, sdb, qsb, pab, puct_v, true)
                                        } else {
                                            (Vec::new(), Vec::new(), Vec::new(), Vec::new(), Vec::new(), Vec::new(), None, false)
                                        }
                                    } else {
                                        let is_hard = is_clutch || spread_a >= hard_delta;
                                        let keep_node = is_hard || (rng.next_f32() < quiet_keep_prob);
                                        if !keep_node {
                                            (Vec::new(), Vec::new(), Vec::new(), Vec::new(), Vec::new(), Vec::new(), None, false)
                                        } else {
                                            let n_clear = n_refine.max(10);
                                            let (puct_v_opt, puct_q_opt) = if use_gen82_mcts && mcts_sims > 0 {
                                                let (pv, pq) = probe_puct_root_visits_g82(&pub_b, uid, &cands, leaf_horizon_r, mcts_sims, stage_b_seed ^ 0x55AA);
                                                (Some(pv), Some(pq))
                                            } else {
                                                (None, None)
                                            };
                                            let use_tight_race = is_hard && n_tight > n_clear && (gap12_a < 45.0 || use_gen82_mcts) && cands.len() >= 3;
                                            if use_tight_race {
                                                let mut order: Vec<usize> = (0..cands.len()).collect();
                                                if let (Some(ref pv), Some(ref pq)) = (&puct_v_opt, &puct_q_opt) {
                                                    order.sort_by(|&i, &j| {
                                                        let si = (pv[i] as f32) * 8.0 + 0.5 * pq[i] + 0.5 * qa[i];
                                                        let sj = (pv[j] as f32) * 8.0 + 0.5 * pq[j] + 0.5 * qa[j];
                                                        sj.partial_cmp(&si).unwrap_or(std::cmp::Ordering::Equal)
                                                    });
                                                } else {
                                                    order.sort_by(|&i, &j| qa[j].partial_cmp(&qa[i]).unwrap_or(std::cmp::Ordering::Equal));
                                                }
                                                let take_top = if use_gen82_mcts { 4 } else { 3 };
                                                let mut top_mask = vec![false; cands.len()];
                                                top_mask[0] = true;
                                                for &ci in order.iter().take(take_top) {
                                                    top_mask[ci] = true;
                                                }
                                                let (qb, rb, seb, sdb, qsb, pab) = eval_afterstate_teacher_rollouts_v5(
                                                    &b, uid, &cands, REGIME_DEFAULT, n_tight, term_max_r, stage_b_seed, adv_hvt_min, 1, eff_v6r, n_clear, Some(&top_mask), leaf_horizon_r,
                                                );
                                                (qb, rb, seb, sdb, qsb, pab, puct_v_opt, true)
                                            } else {
                                                let (qb, rb, seb, sdb, qsb, pab) = eval_afterstate_teacher_rollouts_v5(
                                                    &b, uid, &cands, REGIME_DEFAULT, n_clear, term_max_r, stage_b_seed, adv_hvt_min && is_hard, 1, eff_v6r, n_clear, None, leaf_horizon_r,
                                                );
                                                (qb, rb, seb, sdb, qsb, pab, puct_v_opt, true)
                                            }
                                        }
                                    }
                                };

                                if keep {
                                    round_kept += 1;
                                    if b.round <= 6 {
                                        early_kept_g82 += 1;
                                    }
                                    let qm = q_vals.iter().copied().fold(f32::NEG_INFINITY, f32::max);
                                    let mut pi_vals = vec![0.0f32; cands.len()];
                                    let mut p_sum = 0.0f32;
                                    for ci in 0..cands.len() {
                                        let q_w = ((q_vals[ci] - qm) / 13.0).clamp(-20.0, 0.0).exp();
                                        let vis_w = if let Some(ref pv) = puct_visits_opt {
                                            ((pv[ci] as f32) + 0.5).powf(1.0 / 0.70)
                                        } else {
                                            1.0
                                        };
                                        let e = vis_w * q_w;
                                        pi_vals[ci] = e;
                                        p_sum += e;
                                    }
                                    for p in &mut pi_vals { *p /= p_sum.max(1e-9); }

                                    let mut v_root = 0.0f32;
                                    for ci in 0..cands.len() {
                                        v_root += pi_vals[ci] * q_sym_vals[ci];
                                    }

                                    let (_, cand_feats_full, _) = extract_public_cands_meta_view(&view_b, uid, Some(&cands), false);
                                    let (pre_state, pre_los_cache) = extract_compact_board_view(&view_b, None);
                                    let det_seed = ((b.round as u64).wrapping_mul(1_000_003)) ^ ((uid as u64).wrapping_mul(9176)) ^ 0x5A5A_7979;
                                    let mut post_states = Vec::with_capacity(cands.len());
                                    let use_exp_afterstate = effective_expected_afterstate_prior();
                                    for c in &cands {
                                        let s_post = compute_afterstate_rs(pub_b, uid, c, REGIME_DEFAULT, det_seed, false, use_exp_afterstate);
                                        post_states.push(extract_compact_board_cached(&s_post, Some(&pre_los_cache)).0);
                                    }
                                    let cand_feats = cand_feats_full[..cands.len() * F_CAND].to_vec();

                                    let best_ci = if use_gen82_mcts && n_screen > 0 && b.round <= 4 {
                                        let mut acc_w = 0.0f32;
                                        let mut weights = vec![0.0f32; cands.len()];
                                        for ci in 0..cands.len() {
                                            if q_vals[ci] >= qm - 8.0 {
                                                let w_c = pi_vals[ci] * pi_vals[ci];
                                                weights[ci] = w_c;
                                                acc_w += w_c;
                                            }
                                        }
                                        if acc_w > 1e-8 {
                                            let pick = rng.next_f32() * acc_w;
                                            let mut run = 0.0f32;
                                            let mut chosen = 0usize;
                                            for (ci, &wc) in weights.iter().enumerate() {
                                                run += wc;
                                                if pick <= run {
                                                    chosen = ci;
                                                    break;
                                                }
                                            }
                                            chosen
                                        } else {
                                            0
                                        }
                                    } else {
                                        pi_vals.iter().enumerate()
                                            .max_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal))
                                            .map(|x| x.0)
                                            .unwrap_or(0)
                                    };
                                    local_recs.push(AfterstateNodeRecord {
                                        k: cands.len() as u8,
                                        is_macro: 2u8
                                            + route_doctrine_state(&pub_b, 0) * 24
                                            + route_regime_state(&pub_b, 0) * 6
                                            + route_sym_state(&pub_b),
                                        eco_id,
                                        pre_state,
                                        post_states,
                                        cand_feats,
                                        q_vals,
                                        pi_vals,
                                        aux_risk,
                                        se_vals,
                                        sd_vals,
                                        v_root,
                                        z_sym: v_root,
                                        q_sym_vals,
                                        pve_aux,
                                        z_outcome: 1,
                                        z_ally_loss: 0.0,
                                        z_enemy_clr: 0.0,
                                    });
                                    if best_ci > 0 {
                                        let r_act = execute_candidate_rs(&mut b, uid, &cands[best_ci], REGIME_DEFAULT);
                                        took_custom_action = true;
                                        if r_act == 2 { wait_actor_turn(&mut b, uid); continue; }
                                        if r_act == 0 { b.actors[uid].is_turn_done = 1; on_actor_turn_end(&mut b, uid); continue; }
                                    }
                                }
                            }
                        }

                        // Lightweight DAgger / Pure Plan B trajectory advancement along current NN policy!
                        let dagger_max_r = if use_gen84_ei { 20 } else if use_gen82_mcts { 14 } else { 8 };
                        let dagger_step_p = if use_gen84_ei { 0.55 } else { 0.35 };
                        let dagger_min_prob = if use_gen84_ei { 0.25 } else { 0.35 };
                        if !took_custom_action && use_dagger_job && active_contact && b.round <= dagger_max_r && rng.next_f32() < dagger_step_p {
                            let dg_view = PublicBoardView::from_state(&b);
                            let dg_nn = eval_afterstate_single_node_with_view(&dg_view, uid, None, REGIME_DEFAULT, false, 1.15);
                            drop(dg_view);
                            if let Ok((_, probs, _, _, _, nn_cands, _)) = dg_nn
                            {
                                if let Some((best_i, &best_p)) = probs.iter().enumerate().max_by(|a, b| {
                                    a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal)
                                }) {
                                    if best_i > 0 && best_i < nn_cands.len() && best_p >= dagger_min_prob {
                                        let r_act = execute_candidate_rs(&mut b, uid, &nn_cands[best_i], REGIME_DEFAULT);
                                        if r_act == 2 { wait_actor_turn(&mut b, uid); continue; }
                                        if r_act == 0 { b.actors[uid].is_turn_done = 1; on_actor_turn_end(&mut b, uid); continue; }
                                    }
                                }
                            }
                        }
                    }

                    let rg = if b.actors[uid].side == 0 { explore_reg } else { traj_enemy_reg };
                    finish_popped_actor_turn(&mut b, uid, rg, 0);
                }
            }
            // Independent terminal outcome `z_sym`, `z_outcome`, `z_ally_loss`, `z_enemy_clr` for every node along this trajectory!
            if !local_recs.is_empty() {
                let term_seed = jseed ^ 0x9999_8282;
                let winner = if is_battle_over(&b).0 {
                    is_battle_over(&b).1
                } else {
                    while let Some(u_rem) = b.pop_tq() {
                        if is_battle_over(&b).0 {
                            break;
                        }
                        let ur = u_rem as usize;
                        if ur >= b.n_actors || !b.actors[ur].alive() || b.actors[ur].is_turn_done != 0 {
                            continue;
                        }
                        if b.actors[ur].wait_spent == 0 && !on_actor_turn_start(&mut b, ur) {
                            continue;
                        }
                        let rg = if b.actors[ur].side == 0 { explore_reg } else { traj_enemy_reg };
                        finish_popped_actor_turn(&mut b, ur, rg, term_seed);
                    }
                    let (w_end, _, _) = playout_battle(&mut b, explore_reg, traj_enemy_reg, term_max_r, term_seed);
                    w_end
                };
                let z_term = eval_endgame_score(&b);
                let z_out_code: u8 = if winner == 0 { 0 } else if winner == 1 { 2 } else { 1 };
                let (z_al, z_ec) = compute_pve_loss_and_clear_fracs(&b);
                for rec in &mut local_recs {
                    rec.z_sym = z_term;
                    rec.z_outcome = z_out_code;
                    rec.z_ally_loss = z_al;
                    rec.z_enemy_clr = z_ec;
                }
            }
            (local_recs, scanned)
        })
        .collect();

    let mut all_recs = Vec::new();
    let mut tot_scanned = 0usize;
    for (mut v, sc) in per_job {
        all_recs.append(&mut v);
        tot_scanned += sc;
    }
    (all_recs, tot_scanned)
}

// =================================================================================================
// Gen 85 Stage 2: 10x Lockless Sampling Acceleration Engine (Layer A Lossless + Layer B SH/Trunc)
// =================================================================================================

/// Evaluate a subset of candidates (`active_cands`) for `n_roll` CRN rollouts using:
///   - `trunc_prob` fraction truncated at `trunc_rounds` rounds with 1 batched `GpuBatcher` dual-head `(V_sym, aux6)` call
///   - `1 - trunc_prob` fraction played out to 100% true `max_rounds` terminal as unbiased ground-truth anchors!
#[allow(clippy::too_many_arguments)]
fn eval_subset_rollouts_g85(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    active_cands: &[usize],
    n_roll: usize,
    max_rounds: u16,
    base_seed: u64,
    trunc_prob: f32,
    trunc_rounds: u16,
    q_sum: &mut [f64],
    q_sq: &mut [f64],
    cnt: &mut [usize],
    risk_sum: &mut [f64],
    pve_aux_sum: &mut [f64],
) {
    eval_subset_rollouts_g85_ext(
        state,
        root_uid,
        cands,
        active_cands,
        n_roll,
        max_rounds,
        base_seed,
        trunc_prob,
        trunc_rounds,
        true,
        q_sum,
        q_sq,
        cnt,
        risk_sum,
        pve_aux_sum,
    );
}

#[allow(clippy::too_many_arguments)]
fn eval_subset_rollouts_g85_ext(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    active_cands: &[usize],
    n_roll: usize,
    max_rounds: u16,
    base_seed: u64,
    trunc_prob: f32,
    trunc_rounds: u16,
    allow_gpu_leaf: bool,
    q_sum: &mut [f64],
    q_sq: &mut [f64],
    cnt: &mut [usize],
    risk_sum: &mut [f64],
    pve_aux_sum: &mut [f64],
) {
    if active_cands.is_empty() || n_roll == 0 {
        return;
    }
    let (init_core, init_brk) = count_side0_core_and_broken(state);
    let r_next = (state.round + 1).min(max_rounds);
    let r_trunc = (state.round + trunc_rounds.max(1)).min(max_rounds);
    let use_gpu_leaf = allow_gpu_leaf && trunc_prob > 1e-4 && ort_eval::has_afterstate_model();
    let can_trunc = trunc_prob > 1e-4 && (use_gpu_leaf || !allow_gpu_leaf);

    let mut leaf_boards: Vec<CompactBoardState> = Vec::new();
    let mut leaf_cands: Vec<usize> = Vec::new();
    let mut leaf_nmax: usize = 16;

    // Stratified deterministic truncation: EVERY phase gets the EXACT same terminal-vs-truncated ratio
    // so Successive Halving (`Top-10 -> Top-5 -> Top-3`) has mathematically ZERO cross-phase truncation bias!
    let n_term = if !can_trunc || r_trunc >= max_rounds || trunc_prob <= 1e-4 {
        n_roll
    } else if trunc_prob >= 0.999 {
        0
    } else {
        ((n_roll as f32) * (1.0 - trunc_prob)).round().clamp(1.0, n_roll as f32) as usize
    };

    for ri in 0..n_roll {
        let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
        let do_trunc = can_trunc && r_trunc < max_rounds && ri >= n_term;
        let stop_r = if do_trunc { r_trunc } else { max_rounds };
        // Gen 85: when `enemy_bc_v1.bin` is loaded, `REGIME_ENEMY_BC` runs 80% Enemy BC + 20% Aggro!
        let e_rg = if crate::enemy_bc::has_enemy_bc_model() {
            REGIME_ENEMY_BC
        } else {
            resolve_enemy_regime(1, ri)
        };

        for &ci in active_cands {
            let mut b = state.fast_clone(sync_seed);
            if root_uid < b.n_actors && b.actors[root_uid].alive() {
                sync_actor_rng(&mut b, sync_seed, root_uid);
                let res = execute_candidate_rs(&mut b, root_uid, &cands[ci], REGIME_DEFAULT);
                if res == 2 {
                    wait_actor_turn(&mut b, root_uid);
                } else if res == 0 {
                    b.actors[root_uid].is_turn_done = 1;
                    on_actor_turn_end(&mut b, root_uid);
                } else {
                    finish_popped_actor_turn(&mut b, root_uid, REGIME_DEFAULT, sync_seed);
                }
            }
            // Fast 1-round collapse probe
            let (mut ended, mut winner) = is_battle_over(&b);
            if !ended && b.round < r_next {
                let (w1, _, _) = playout_battle(&mut b, REGIME_DEFAULT, e_rg, r_next, sync_seed);
                let (e1, w1b) = is_battle_over(&b);
                ended = e1;
                winner = if e1 { w1b } else { w1 };
            }
            let (nc1, nb1) = count_side0_core_and_broken(&b);
            let collapsed = (init_core > 0 && nc1 < init_core) || (nb1 > init_brk);
            risk_sum[ci * 2 + 1] += if collapsed { 1.0 } else { 0.0 };

            if !ended && b.round < stop_r {
                let (w2, _, _) = playout_battle(&mut b, REGIME_DEFAULT, e_rg, stop_r, sync_seed);
                let (e2, w2b) = is_battle_over(&b);
                ended = e2;
                winner = if e2 { w2b } else { w2 };
            }

            if !ended && do_trunc && use_gpu_leaf {
                let cb = extract_compact_board(&b);
                let ne = cb.n_ent as usize;
                if ne > leaf_nmax {
                    leaf_nmax = ne;
                }
                leaf_boards.push(cb);
                leaf_cands.push(ci);
            } else {
                let q_sym = eval_endgame_score(&b) as f64;
                q_sum[ci] += q_sym;
                q_sq[ci] += q_sym * q_sym;
                cnt[ci] += 1;
                let (nc_end, _) = count_side0_core_and_broken(&b);
                let core_loss = if init_core > 0 {
                    ((init_core.saturating_sub(nc_end)) as f64) / (init_core as f64)
                } else {
                    0.0
                };
                risk_sum[ci * 2] += core_loss;
                let (al, ec) = compute_pve_loss_and_clear_fracs(&b);
                let p5 = ci * 5;
                if ended && winner == 0 {
                    pve_aux_sum[p5] += 1.0;
                } else if ended && winner == 1 {
                    pve_aux_sum[p5 + 2] += 1.0;
                } else {
                    pve_aux_sum[p5 + 1] += 1.0;
                }
                pve_aux_sum[p5 + 3] += al as f64;
                pve_aux_sum[p5 + 4] += ec as f64;
            }
        }
    }

    // Batch-evaluate ALL truncated 3-round leaves in ONE lockless GPU Dynamic Batcher call!
    if !leaf_boards.is_empty() {
        if let Ok((v_raw, aux_raw)) = ort_eval::eval_afterstate_batched_gpu(&leaf_boards, leaf_nmax, true) {
            let nl = leaf_boards.len();
            let a_stride = if !aux_raw.is_empty() { aux_raw.len() / nl.max(1) } else { 0 };
            for i in 0..nl {
                let ci = leaf_cands[i];
                let v_tanh = v_raw.get(i).copied().unwrap_or(0.0).tanh();
                let q_leaf = value_to_bb_score(v_tanh) as f64;
                q_sum[ci] += q_leaf;
                q_sq[ci] += q_leaf * q_leaf;
                cnt[ci] += 1;
                if a_stride >= 5 {
                    let a0 = i * a_stride;
                    let p5 = ci * 5;
                    pve_aux_sum[p5] += aux_raw[a0].clamp(0.0, 1.0) as f64;
                    pve_aux_sum[p5 + 1] += aux_raw[a0 + 1].clamp(0.0, 1.0) as f64;
                    pve_aux_sum[p5 + 2] += aux_raw[a0 + 2].clamp(0.0, 1.0) as f64;
                    let al = aux_raw[a0 + 3].clamp(0.0, 1.0) as f64;
                    pve_aux_sum[p5 + 3] += al;
                    pve_aux_sum[p5 + 4] += aux_raw[a0 + 4].clamp(0.0, 1.0) as f64;
                    risk_sum[ci * 2] += al;
                }
            }
        }
    }
}

/// Gen 85 10x Lockless Sampling Engine:
/// - `accel_mode == 1`: Layer A ONLY (strictly lossless: `GpuBatcher`, single `post_states`, `extract_public_cands_meta_only`, cached snaps)
/// - `accel_mode == 2`: Layer A + Layer B (NN Stage A instant screening + Successive Halving `Top-12 -> Top-6 -> Top-3` + staged `trunc_prob` 3-round dual-head leaf truncation with `1 - trunc_prob` true terminal anchors).
#[allow(clippy::too_many_arguments)]
pub fn generate_afterstate_records_fast_g85(
    train_states: &[FlatBattleState],
    n_procgen: usize,
    nodes_per_battle: usize,
    accel_mode: u8,
    n_screen: usize,
    n_refine: usize,
    n_tight: usize,
    hard_delta: f32,
    quiet_keep_prob: f32,
    base_seed: u64,
    q_abs_max: f32,
    trunc_prob: f32,
    trunc_rounds: u16,
    dagger_prob: f32,
) -> (Vec<AfterstateNodeRecord>, usize) {
    let total_jobs = train_states.len() + n_procgen;
    let has_gpu = ort_eval::has_afterstate_model();
    let use_layer_b = accel_mode >= 2 && has_gpu;
    let use_ebc_traj = crate::enemy_bc::has_enemy_bc_model();
    struct ConcurrentGpuGuard(bool, bool);
    impl Drop for ConcurrentGpuGuard {
        fn drop(&mut self) {
            ort_eval::set_concurrent_batch_eval_active(self.0);
            ort_eval::set_rayon_sampling_active(self.1);
        }
    }
    let _gpu_conc_guard = if has_gpu {
        let prev_r = ort_eval::set_rayon_sampling_active(true);
        let prev_c = ort_eval::set_concurrent_batch_eval_active(true);
        Some(ConcurrentGpuGuard(prev_c, prev_r))
    } else {
        None
    };

    let per_job: Vec<(Vec<AfterstateNodeRecord>, usize)> = (0..total_jobs)
        .into_par_iter()
        .map(|job_i| {
            let jseed = base_seed ^ ((job_i as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
            let mut proc_eco_override: Option<u8> = None;
            let mut b = if job_i < train_states.len() {
                let mut cl = train_states[job_i].fast_clone(jseed);
                cl.gen82_living_tactics = true;
                cl.use_u_pve = false; // Gen 85: pure Q_sym trajectories (no U_pve stalling!)
                cl
            } else {
                let pi = job_i - train_states.len();
                let tier = (pi % 3) as u8;
                const G85_P_SCHED: [u8; 20] = [
                    3, 5, 8, 4, 6, 9, 10, 0, 7, 3,
                    0, 8, 4, 6, 9, 5, 1, 10, 7, 2,
                ];
                let slot = pi / 3;
                let ps = G85_P_SCHED[slot % G85_P_SCHED.len()];
                let ef = if ps == 5 {
                    ((slot / 5 + (pi % 3)) % 5) as u8
                } else {
                    GEN84_ENEMY_SCHED[(slot * 7 + slot / 20) % GEN84_ENEMY_SCHED.len()]
                };
                proc_eco_override = Some(if matches!(ps, 5 | 6 | 7) {
                    3
                } else if ps == 4 || ps == 10 {
                    0
                } else if matches!(ef % 12, 4 | 5 | 6) {
                    2
                } else {
                    1
                });
                let mut pb = generate_procedural_battle(jseed, tier, ps, ef);
                pb.gen82_living_tactics = true;
                pb.use_u_pve = false;
                pb
            };

            let mut rng = FastRng::new(jseed ^ 0x1234_5678);
            let mut local_recs = Vec::with_capacity(nodes_per_battle);
            let mut local_rec_flipped: Vec<bool> = Vec::with_capacity(nodes_per_battle);
            let mut scanned = 0usize;
            let explore_reg = (rng.next_u64() % 4) as u8;
            let traj_enemy_reg = if use_ebc_traj && !b.is_mirror {
                REGIME_ENEMY_BC
            } else {
                resolve_enemy_regime(1, job_i)
            };
            let use_dagger_job = has_gpu && dagger_prob > 1e-4 && rng.next_f32() < dagger_prob;
            let eco_id = proc_eco_override.unwrap_or_else(|| classify_eco_id(&b));
            let term_max_r: u16 = if b.is_mirror { 40 } else { 32 };
            let early_cap: usize = if use_layer_b {
                (nodes_per_battle * 3 + 3) / 4
            } else {
                (nodes_per_battle + 1) / 2
            };
            let mut early_kept = 0usize;

            for _step_round in 0..24 {
                let (ended, _) = is_battle_over(&b);
                if ended || local_recs.len() >= nodes_per_battle {
                    break;
                }
                start_new_round(&mut b);
                let mut round_kept = 0usize;
                while let Some(u16_id) = b.pop_tq() {
                    let (e2, _) = is_battle_over(&b);
                    if e2 || local_recs.len() >= nodes_per_battle {
                        break;
                    }
                    let uid = u16_id as usize;
                    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
                        continue;
                    }
                    if b.actors[uid].wait_spent == 0 && !on_actor_turn_start(&mut b, uid) {
                        continue;
                    }

                    let mut took_custom_action = false;
                    let mut skip_mirror_selfplay = false;
                    let is_mirror_s1_sample = b.is_mirror && use_layer_b && b.actors[uid].side == 1;
                    let is_sample_side = b.actors[uid].side == 0 && !b.is_ai_ally(uid) || is_mirror_s1_sample;
                    if is_sample_side && (b.actors[uid].ap >= 4 || b.actors[uid].can_second_wind_wait()) {
                        if is_mirror_s1_sample {
                            b.flip_perspective();
                        }
                        let view_b = PublicBoardView::from_state(&b);
                        let n_vis_e = view_b.n_vis_enemies as usize;
                        let mut n_tot_e = 0usize;
                        let mut n_act_p = 0usize;
                        let mut n_act_e = 0usize;
                        for ei in 0..b.n_actors {
                            let ea = &b.actors[ei];
                            if ea.alive() && !ea.non_combatant() {
                                if ea.side == 1 {
                                    n_tot_e += 1;
                                    if ea.morale != MORALE_FLEEING {
                                        n_act_e += 1;
                                    }
                                } else if ea.morale != MORALE_FLEEING {
                                    n_act_p += 1;
                                }
                            }
                        }
                        let active_contact = n_vis_e >= 2 || (n_vis_e >= 1 && n_tot_e <= 2);
                        let round_eligible = b.round > 6 || early_kept < early_cap;
                        let max_round_kept = if use_layer_b { 3usize } else { 1usize };

                        if round_kept < max_round_kept && active_contact && round_eligible {
                            let sample_p = if use_layer_b {
                                if b.round <= 6 { 0.50f32 } else { 0.60f32 }
                            } else if b.round <= 6 {
                                0.36f32
                            } else {
                                0.42f32
                            };
                            // Filter one-sided garbage time & roll `sample_p` BEFORE candidate gen and afterstate work!
                            let pregate_ok = if use_layer_b {
                                let quick_sc = eval_endgame_score(&b).abs();
                                let blowout = (q_abs_max > 0.0 && quick_sc > (q_abs_max - 20.0))
                                    || (n_act_p <= 1 && n_act_e >= 5)
                                    || (n_act_e <= 1 && n_act_p >= 5);
                                !blowout || rng.next_f32() < 0.06
                            } else {
                                true
                            };
                            if pregate_ok && rng.next_f32() < sample_p {
                                let cand_cap = if use_layer_b { 16usize } else { MAX_NN_CANDS };
                                let c_state = view_b.as_public_state_for_cands();
                                let pub_b = c_state.as_ref();
                                let cands = generate_candidates_rs(pub_b, uid, cand_cap);
                                if cands.len() >= 2 {
                                scanned += 1;
                                let k = cands.len();
                                let nseed = jseed ^ ((b.round as u64) * 1009 + (uid as u64) * 37 + (scanned as u64) * 13);

                                // Layer A2 / Gen 88.5 Item 1: Zero-copy `PublicBoardView` extraction!
                                let (pre_state, pre_los_cache) = extract_compact_board_view(&view_b, None);
                                let det_seed = ((b.round as u64).wrapping_mul(1_000_003)) ^ ((uid as u64).wrapping_mul(9176)) ^ 0x5A5A_7979;
                                let mut post_states: Vec<CompactBoardState> = Vec::new();
                                let mut post_nmax: usize = (pre_state.n_ent as usize).max(16);
                                if use_layer_b {
                                    post_states.reserve(k);
                                    let use_exp_afterstate = effective_expected_afterstate_prior();
                                    for c in &cands {
                                        let s_post = compute_afterstate_rs(pub_b, uid, c, REGIME_DEFAULT, det_seed, false, use_exp_afterstate);
                                        let cb = extract_compact_board_cached(&s_post, Some(&pre_los_cache)).0;
                                        let ne = cb.n_ent as usize;
                                        if ne > post_nmax { post_nmax = ne; }
                                        post_states.push(cb);
                                    }
                                }

                                let mut keep = false;
                                let mut q_vals = vec![0.0f32; k];
                                let mut q_sym_vals = vec![0.0f32; k];
                                let mut se_vals = vec![12.0f32; k];
                                let mut sd_vals = vec![24.0f32; k];
                                let mut aux_risk = vec![0.0f32; k * 2];
                                let mut pve_aux = vec![0.0f32; k * 5];

                                if use_layer_b {
                                    // === LAYER B1: Instant Batched GPU NN Stage A Screening (0 CPU rollouts!) ===
                                    if let Ok((v_raw, a_raw)) = ort_eval::eval_afterstate_batched_gpu(&post_states, post_nmax, true) {
                                        let a_stride = if !a_raw.is_empty() { a_raw.len() / k.max(1) } else { 0 };
                                        let mut nn_q = vec![0.0f32; k];
                                        let mut q_min = f32::INFINITY;
                                        let mut q_max = f32::NEG_INFINITY;
                                        for ci in 0..k {
                                            let q = value_to_bb_score(v_raw.get(ci).copied().unwrap_or(0.0).tanh());
                                            nn_q[ci] = q;
                                            if q < q_min { q_min = q; }
                                            if q > q_max { q_max = q; }
                                        }
                                        let spread_a = q_max - q_min;
                                        let is_contested = q_abs_max <= 0.0 || nn_q[0].abs() <= q_abs_max;
                                        let is_clutch = !is_contested && nn_q[0].abs() <= 245.0 && spread_a >= 35.0 && rng.next_f32() < 0.35;
                                        let is_hard = is_clutch || spread_a >= hard_delta;
                                        let keep_node = if !is_contested && !is_clutch {
                                            rng.next_f32() < 0.10
                                        } else {
                                            is_hard || rng.next_f32() < quiet_keep_prob
                                        };

                                        if keep_node {
                                            keep = true;
                                            // === LAYER B2: Streamlined Successive Halving (`Top-10 -> Top-5 -> Top-3`) + Staged Truncation ===
                                            let mut order: Vec<usize> = (0..k).collect();
                                            order.sort_by(|&i, &j| nn_q[j].partial_cmp(&nn_q[i]).unwrap_or(std::cmp::Ordering::Equal));
                                            let mut top10: Vec<usize> = Vec::with_capacity(10.min(k));
                                            top10.push(0); // Always anchor cand[0] (Plan A)
                                            for &ci in &order {
                                                if ci != 0 && top10.len() < 10.min(k) {
                                                    top10.push(ci);
                                                }
                                            }
                                            let mut q_sum = vec![0.0f64; k];
                                            let mut q_sq = vec![0.0f64; k];
                                            let mut cnt = vec![0usize; k];
                                            let mut risk_s = vec![0.0f64; k * 2];
                                            let mut pve_s = vec![0.0f64; k * 5];

                                            let r1 = n_screen.clamp(2, 6);
                                            let r2 = (n_refine.saturating_sub(r1)).clamp(2, 6);
                                            let r3 = (n_tight.saturating_sub(r1 + r2)).clamp(3, 12);
                                            let bseed = nseed ^ 0x7777_8501;

                                            // Phase 1: Top-10 × r1 rollouts
                                            eval_subset_rollouts_g85(
                                                &b, uid, &cands, &top10, r1, term_max_r, bseed,
                                                trunc_prob, trunc_rounds, &mut q_sum, &mut q_sq, &mut cnt, &mut risk_s, &mut pve_s,
                                            );
                                            // Phase 2: Top-5 × r2 rollouts
                                            let mut top5 = top10.clone();
                                            top5.sort_by(|&i, &j| {
                                                let mi = q_sum[i] / (cnt[i].max(1) as f64);
                                                let mj = q_sum[j] / (cnt[j].max(1) as f64);
                                                mj.partial_cmp(&mi).unwrap_or(std::cmp::Ordering::Equal)
                                            });
                                            top5.truncate(5.min(top5.len()));
                                            if !top5.contains(&0) { top5.push(0); }
                                            eval_subset_rollouts_g85(
                                                &b, uid, &cands, &top5, r2, term_max_r, bseed ^ 0x1111_2222,
                                                trunc_prob, trunc_rounds, &mut q_sum, &mut q_sq, &mut cnt, &mut risk_s, &mut pve_s,
                                            );
                                            // Phase 3: Top-3 × r3 rollouts strictly on tactical fork / hard / clutch nodes
                                            // (quiet flat nodes already have 6 CRN rollouts per Top-5 candidate!)
                                            let p2_spread = if top5.len() >= 2 {
                                                let mut hi = f64::NEG_INFINITY;
                                                let mut lo = f64::INFINITY;
                                                for &ci in &top5 {
                                                    let m = q_sum[ci] / (cnt[ci].max(1) as f64);
                                                    if m > hi { hi = m; }
                                                    if m < lo { lo = m; }
                                                }
                                                (hi - lo) as f32
                                            } else {
                                                0.0
                                            };
                                            if (is_hard || p2_spread >= hard_delta * 0.75) && top5.len() >= 2 {
                                                let mut top3 = top5.clone();
                                                top3.sort_by(|&i, &j| {
                                                    let mi = q_sum[i] / (cnt[i].max(1) as f64);
                                                    let mj = q_sum[j] / (cnt[j].max(1) as f64);
                                                    mj.partial_cmp(&mi).unwrap_or(std::cmp::Ordering::Equal)
                                                });
                                                top3.truncate(3.min(top3.len()));
                                                if !top3.contains(&0) { top3.push(0); }
                                                eval_subset_rollouts_g85(
                                                    &b, uid, &cands, &top3, r3, term_max_r, bseed ^ 0x3333_4444,
                                                    trunc_prob, trunc_rounds, &mut q_sum, &mut q_sq, &mut cnt, &mut risk_s, &mut pve_s,
                                                );
                                            }

                                            // Compute mean calibration offset between rollout Q and NN Q on evaluated Top-10
                                            let mut off_sum = 0.0f64;
                                            let mut off_cnt = 0usize;
                                            for &ci in &top10 {
                                                if cnt[ci] > 0 {
                                                    off_sum += (q_sum[ci] / cnt[ci] as f64) - (nn_q[ci] as f64);
                                                    off_cnt += 1;
                                                }
                                            }
                                            let nn_offset = if off_cnt > 0 { (off_sum / off_cnt as f64) as f32 } else { 0.0 };

                                            for ci in 0..k {
                                                if cnt[ci] > 0 {
                                                    let n_f = cnt[ci] as f64;
                                                    let mean = (q_sum[ci] / n_f) as f32;
                                                    let var = ((q_sq[ci] / n_f) - (mean as f64) * (mean as f64)).max(1.0);
                                                    let sd = var.sqrt() as f32;
                                                    // Calibrated SE floor prevents low-count sample-variance flukes from dominating SNR pairwise loss
                                                    let se_floor_n = 24.0 / (n_f.sqrt() as f32);
                                                    q_vals[ci] = mean;
                                                    q_sym_vals[ci] = mean;
                                                    sd_vals[ci] = sd.max(24.0);
                                                    se_vals[ci] = (sd / (n_f.sqrt() as f32)).max(se_floor_n);
                                                    aux_risk[ci * 2] = (risk_s[ci * 2] / n_f) as f32;
                                                    aux_risk[ci * 2 + 1] = (risk_s[ci * 2 + 1] / n_f) as f32;
                                                    for d5 in 0..5 {
                                                        pve_aux[ci * 5 + d5] = (pve_s[ci * 5 + d5] / n_f) as f32;
                                                    }
                                                } else {
                                                    let q_est = (nn_q[ci] + nn_offset).clamp(-350.0, 350.0);
                                                    q_vals[ci] = q_est;
                                                    q_sym_vals[ci] = q_est;
                                                    sd_vals[ci] = 55.0;
                                                    se_vals[ci] = 45.0; // High uncertainty -> ignored by SNR pairwise loss!
                                                    if a_stride >= 5 {
                                                        let a0 = ci * a_stride;
                                                        for d5 in 0..5 {
                                                            pve_aux[ci * 5 + d5] = a_raw[a0 + d5].clamp(0.0, 1.0);
                                                        }
                                                        aux_risk[ci * 2] = a_raw[a0 + 3].clamp(0.0, 1.0);
                                                        aux_risk[ci * 2 + 1] = if a_stride >= 6 { a_raw[a0 + 5].clamp(0.0, 1.0) } else { 0.0 };
                                                    }
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    // === LAYER A ONLY (strictly lossless full CRN teacher, zero Stage A NN pruning!) ===
                                    let all_idx: Vec<usize> = (0..k).collect();
                                    let mut qa = vec![0.0f32; k];
                                    let (keep_node, is_hard) = if n_screen == 0 {
                                        // Unbiased pure-terminal validation mode (e.g., `val_crn64_gen88.zbin`): zero screening!
                                        (true, false)
                                    } else {
                                        let mut qa_s = vec![0.0f64; k];
                                        let mut qa_q = vec![0.0f64; k];
                                        let mut qa_c = vec![0usize; k];
                                        let mut qa_r = vec![0.0f64; k * 2];
                                        let mut qa_p = vec![0.0f64; k * 5];
                                        eval_subset_rollouts_g85(
                                            &b, uid, &cands, &all_idx, n_screen, term_max_r, nseed,
                                            trunc_prob, trunc_rounds, &mut qa_s, &mut qa_q, &mut qa_c, &mut qa_r, &mut qa_p,
                                        );
                                        let mut q_min = f32::INFINITY;
                                        let mut q_max = f32::NEG_INFINITY;
                                        for ci in 0..k {
                                            qa[ci] = (qa_s[ci] / qa_c[ci].max(1) as f64) as f32;
                                            if qa[ci] < q_min { q_min = qa[ci]; }
                                            if qa[ci] > q_max { q_max = qa[ci]; }
                                        }
                                        let spread_a = q_max - q_min;
                                        let is_contested = q_abs_max <= 0.0 || qa[0].abs() <= q_abs_max;
                                        let is_clutch = !is_contested && qa[0].abs() <= 245.0 && spread_a >= 45.0 && rng.next_f32() < 0.35;
                                        let ih = is_clutch || spread_a >= hard_delta;
                                        let kn = if !is_contested && !is_clutch {
                                            rng.next_f32() < 0.14
                                        } else {
                                            ih || rng.next_f32() < quiet_keep_prob
                                        };
                                        (kn, ih)
                                    };
                                    if keep_node {
                                        keep = true;
                                        let mut q_sum = vec![0.0f64; k];
                                        let mut q_sq = vec![0.0f64; k];
                                        let mut cnt = vec![0usize; k];
                                        let mut risk_s = vec![0.0f64; k * 2];
                                        let mut pve_s = vec![0.0f64; k * 5];
                                        let bseed = nseed ^ 0x7777_8101;
                                        let n_clear = n_refine.max(8);
                                        eval_subset_rollouts_g85(
                                            &b, uid, &cands, &all_idx, n_clear, term_max_r, bseed,
                                            trunc_prob, trunc_rounds, &mut q_sum, &mut q_sq, &mut cnt, &mut risk_s, &mut pve_s,
                                        );
                                        if is_hard && n_tight > n_clear {
                                            let mut ord: Vec<usize> = (0..k).collect();
                                            ord.sort_by(|&i, &j| qa[j].partial_cmp(&qa[i]).unwrap_or(std::cmp::Ordering::Equal));
                                            let mut top4 = vec![0usize];
                                            for &ci in &ord {
                                                if ci != 0 && top4.len() < 4.min(k) { top4.push(ci); }
                                            }
                                            eval_subset_rollouts_g85(
                                                &b, uid, &cands, &top4, n_tight - n_clear, term_max_r, bseed ^ 0x2222_3333,
                                                trunc_prob, trunc_rounds, &mut q_sum, &mut q_sq, &mut cnt, &mut risk_s, &mut pve_s,
                                            );
                                        }
                                        for ci in 0..k {
                                            let n_f = cnt[ci].max(1) as f64;
                                            let mean = (q_sum[ci] / n_f) as f32;
                                            let var = ((q_sq[ci] / n_f) - (mean as f64) * (mean as f64)).max(1.0);
                                            let sd = var.sqrt() as f32;
                                            q_vals[ci] = mean;
                                            q_sym_vals[ci] = mean;
                                            sd_vals[ci] = sd;
                                            se_vals[ci] = sd / (n_f.sqrt() as f32);
                                            aux_risk[ci * 2] = (risk_s[ci * 2] / n_f) as f32;
                                            aux_risk[ci * 2 + 1] = (risk_s[ci * 2 + 1] / n_f) as f32;
                                            for d5 in 0..5 {
                                                pve_aux[ci * 5 + d5] = (pve_s[ci * 5 + d5] / n_f) as f32;
                                            }
                                        }
                                    }
                                }

                                if keep {
                                    if post_states.is_empty() {
                                        post_states.reserve(k);
                                        let use_exp_afterstate = effective_expected_afterstate_prior();
                                        for c in &cands {
                                            let s_post = compute_afterstate_rs(&pub_b, uid, c, REGIME_DEFAULT, det_seed, false, use_exp_afterstate);
                                            let cb = extract_compact_board_cached(&s_post, Some(&pre_los_cache)).0;
                                            post_states.push(cb);
                                        }
                                    }
                                    round_kept += 1;
                                    if b.round <= 6 { early_kept += 1; }
                                    let mut qm = f32::NEG_INFINITY;
                                    for ci in 0..k {
                                        if se_vals[ci] < 40.0 && q_vals[ci] > qm {
                                            qm = q_vals[ci];
                                        }
                                    }
                                    if !qm.is_finite() {
                                        qm = q_vals.iter().copied().fold(f32::NEG_INFINITY, f32::max);
                                    }
                                    let mut pi_vals = vec![0.0f32; k];
                                    let mut p_sum = 0.0f32;
                                    for ci in 0..k {
                                        let e = if se_vals[ci] >= 40.0 {
                                            // Do not distill stale NN scores on un-evaluated tail candidates into policy KL!
                                            1e-4
                                        } else {
                                            ((q_vals[ci] - qm) / 13.0).clamp(-20.0, 0.0).exp()
                                        };
                                        pi_vals[ci] = e;
                                        p_sum += e;
                                    }
                                    for p in &mut pi_vals { *p /= p_sum.max(1e-9); }
                                    let mut v_root = 0.0f32;
                                    for ci in 0..k { v_root += pi_vals[ci] * q_sym_vals[ci]; }

                                    // Layer A2: Fast meta-only cand_feats extraction (skips full entity graph rebuild & redundant belief clone!)
                                    let (_, cand_feats_full, _) = extract_public_cands_meta_from_public(&pub_b, uid, Some(&cands), false);
                                    let cand_feats = cand_feats_full[..k * F_CAND].to_vec();

                                    let best_ci = if b.round <= 4 {
                                        let mut acc_w = 0.0f32;
                                        let mut ws = vec![0.0f32; k];
                                        for ci in 0..k {
                                            if q_vals[ci] >= qm - 8.0 {
                                                let w = pi_vals[ci] * pi_vals[ci];
                                                ws[ci] = w;
                                                acc_w += w;
                                            }
                                        }
                                        if acc_w > 1e-8 {
                                            let pick = rng.next_f32() * acc_w;
                                            let mut run = 0.0f32;
                                            let mut ch = 0usize;
                                            for (ci, &w) in ws.iter().enumerate() {
                                                run += w;
                                                if pick <= run { ch = ci; break; }
                                            }
                                            ch
                                        } else { 0 }
                                    } else {
                                        pi_vals.iter().enumerate()
                                            .max_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal))
                                            .map(|x| x.0).unwrap_or(0)
                                    };

                                    local_recs.push(AfterstateNodeRecord {
                                        k: k as u8,
                                        is_macro: 2u8
                                            + route_doctrine_state(&pub_b, 0) * 24
                                            + route_regime_state(&pub_b, 0) * 6
                                            + route_sym_state(&pub_b),
                                        eco_id,
                                        pre_state,
                                        post_states,
                                        cand_feats,
                                        q_vals,
                                        pi_vals,
                                        aux_risk,
                                        se_vals,
                                        sd_vals,
                                        v_root,
                                        z_sym: v_root,
                                        q_sym_vals,
                                        pve_aux,
                                        z_outcome: 1,
                                        z_ally_loss: 0.0,
                                        z_enemy_clr: 0.0,
                                    });
                                    local_rec_flipped.push(is_mirror_s1_sample);
                                    if is_mirror_s1_sample {
                                        skip_mirror_selfplay = true;
                                    }
                                    if best_ci > 0 {
                                        let r_act = execute_candidate_rs(&mut b, uid, &cands[best_ci], REGIME_DEFAULT);
                                        took_custom_action = true;
                                        if is_mirror_s1_sample {
                                            b.flip_perspective();
                                        }
                                        if r_act == 2 { wait_actor_turn(&mut b, uid); continue; }
                                        if r_act == 0 { b.actors[uid].is_turn_done = 1; on_actor_turn_end(&mut b, uid); continue; }
                                    }
                                }
                                }
                            }
                        }

                        if !is_mirror_s1_sample {
                            // Streamlined DAgger trajectory advancement via Ping-Pong `GpuBatcher`:
                            // `dg_turn_p = 0.25, dg_k = 6` keeps on-policy Plan-B coverage without flooding GPU!
                            let (dg_turn_p, dg_k, dg_thr) = if dagger_prob >= 0.70 {
                                (0.25f32, 6usize, 0.012f32)
                            } else {
                                (0.18f32, 6usize, 0.025f32)
                            };
                            if !took_custom_action && use_dagger_job && active_contact && b.round <= 16 && rng.next_f32() < dg_turn_p {
                                let dg_pick: Option<CandidateAction> = {
                                    let dg_view = PublicBoardView::from_state(&b);
                                    let dg_cs = dg_view.as_public_state_for_cands();
                                    let dg_pub = dg_cs.as_ref();
                                    let cands = generate_candidates_rs(dg_pub, uid, dg_k);
                                    if cands.len() >= 2 {
                                        let (_, pre_los) = extract_compact_board_view(&dg_view, None);
                                        let dseed = ((b.round as u64).wrapping_mul(1_000_003)) ^ ((uid as u64).wrapping_mul(9176)) ^ 0x5A5A_7979;
                                        let mut pbs = Vec::with_capacity(cands.len());
                                        let mut nm = 16usize;
                                        let use_exp_afterstate = effective_expected_afterstate_prior();
                                        for c in &cands {
                                            let sp = compute_afterstate_rs(dg_pub, uid, c, REGIME_DEFAULT, dseed, false, use_exp_afterstate);
                                            let cb = extract_compact_board_cached(&sp, Some(&pre_los)).0;
                                            let ne = cb.n_ent as usize;
                                            if ne > nm { nm = ne; }
                                            pbs.push(cb);
                                        }
                                        if let Ok((vr, _)) = ort_eval::eval_afterstate_batched_gpu(&pbs, nm, false) {
                                            if let Some((bi, &bv)) = vr.iter().enumerate().max_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal)) {
                                                if bi > 0 && bv > vr[0] + dg_thr {
                                                    Some(cands[bi])
                                                } else {
                                                    None
                                                }
                                            } else {
                                                None
                                            }
                                        } else {
                                            None
                                        }
                                    } else {
                                        None
                                    }
                                };
                                if let Some(pick_c) = dg_pick {
                                    let r_act = execute_candidate_rs(&mut b, uid, &pick_c, REGIME_DEFAULT);
                                    if r_act == 2 { wait_actor_turn(&mut b, uid); continue; }
                                    if r_act == 0 { b.actors[uid].is_turn_done = 1; on_actor_turn_end(&mut b, uid); continue; }
                                }
                            }
                        } else if !took_custom_action {
                            // Unsampled mirror `side == 1` turn: flip back before mirror opponent self-play block below.
                            b.flip_perspective();
                        }
                    }
                    if !took_custom_action
                        && !skip_mirror_selfplay
                        && b.is_mirror
                        && b.actors[uid].side == 1
                        && has_gpu
                        && has_afterstate_scorer()
                        && use_dagger_job
                        && b.round <= 16
                        && !b.actors[uid].acted_this_turn()
                        && (b.actors[uid].ap >= 4 || b.actors[uid].can_second_wind_wait())
                    {
                        // Gen 88 Stage 3: Fast symmetric Plan-B self-play for mirror opponent:
                        // Uses `Afterstate + G87H/G88H` neural prior on contacted mirror turns (`min_foe_d <= 7`),
                        // plus pure-CPU `128..=192 sims` (Top-4 × 32..=48 3R-truncated Paired-CRN, zero GPU leaf flood!) on clash forks.
                        let my_t = b.actors[uid].tile;
                        let mut min_foe_d = 99i32;
                        if my_t >= 0 {
                            for oi in 0..b.n_actors {
                                let o = &b.actors[oi];
                                if o.alive() && !o.non_combatant() && o.side == 0 && o.tile >= 0 {
                                    let d = b.map.tile_dist(my_t, o.tile);
                                    if d < min_foe_d { min_foe_d = d; }
                                }
                            }
                        }
                        if min_foe_d <= 7 {
                            let sym_act: Option<u8> = {
                                b.flip_perspective();
                                let mut out_act = None;
                                let view_m = PublicBoardView::from_state(&b);
                                let c_state_m = view_m.as_public_state_for_cands();
                                let pub_m = c_state_m.as_ref();
                                let cands = generate_candidates_rs(pub_m, uid, 10);
                                if cands.len() >= 2 {
                                    let (pre_cb, pre_los) = extract_compact_board_view(&view_m, None);
                                    let dseed = ((b.round as u64).wrapping_mul(1_000_003)) ^ ((uid as u64).wrapping_mul(9176)) ^ 0x5A5A_8888;
                                    let mut all_cbs = Vec::with_capacity(1 + cands.len());
                                    let mut nm = (pre_cb.n_ent as usize).max(16);
                                    let use_exp = effective_expected_afterstate_prior();
                                    all_cbs.push(pre_cb);
                                    for c in &cands {
                                        let sp = compute_afterstate_rs(pub_m, uid, c, REGIME_DEFAULT, dseed, false, use_exp);
                                        let cb = extract_compact_board_cached(&sp, Some(&pre_los)).0;
                                        let ne = cb.n_ent as usize;
                                        if ne > nm { nm = ne; }
                                        all_cbs.push(cb);
                                    }
                                    if let Ok((emb, vr, aux)) = ort_eval::eval_afterstate_batched_gpu_full(&all_cbs, nm, true, true) {
                                        let k = cands.len();
                                        let d_m = if emb.len() >= (1 + k) { emb.len() / (1 + k) } else { 0 };
                                        let a_s = if !aux.is_empty() { aux.len() / (1 + k) } else { 0 };
                                        let (_, cand_feats_full, _) = extract_public_cands_meta_view(&view_m, uid, Some(&cands), false);
                                        let g_open = compute_g_open_from_compact(&all_cbs[0].ent, all_cbs[0].n_ent as usize, &all_cbs[0].glob);
                                        let v_posts: Vec<f32> = vr[1..1 + k].iter().map(|&x| x.tanh()).collect();
                                        let aux_posts: &[f32] = if a_s > 0 && aux.len() >= (1 + k) * a_s {
                                            &aux[a_s..(1 + k) * a_s]
                                        } else {
                                            &[]
                                        };
                                        let prior_logits: Vec<f32> = if d_m > 0 {
                                            let doc_id = route_doctrine_state(pub_m, 0);
                                            let reg_id = route_regime_state(pub_m, 0);
                                            let h_post_slices: Vec<&[f32]> = (0..k).map(|ci| &emb[(1 + ci) * d_m..(2 + ci) * d_m]).collect();
                                            score_with_active_afterstate_head(
                                                doc_id,
                                                reg_id,
                                                &all_cbs[..=k],
                                                &emb[..d_m],
                                                &h_post_slices,
                                                &cand_feats_full[..k * F_CAND],
                                                vr[0].tanh(),
                                                &v_posts,
                                                aux_posts,
                                                g_open,
                                            )
                                            .unwrap_or_else(|_| v_posts.clone())
                                        } else {
                                            v_posts.clone()
                                        };
                                        let mut order: Vec<usize> = (0..k).collect();
                                        order.sort_by(|&i, &j| prior_logits[j].partial_cmp(&prior_logits[i]).unwrap_or(std::cmp::Ordering::Equal));
                                        let chosen_ci = if min_foe_d <= 4 && rng.next_f32() < 0.14 {
                                            // Pure-CPU `128..=192` sims = Top-4 prior candidates × 32..=48 3R-truncated Paired-CRN (`allow_gpu_leaf=false`)!
                                            let mut top4 = vec![0usize];
                                            for &ci in &order {
                                                if ci != 0 && top4.len() < 4.min(k) { top4.push(ci); }
                                            }
                                            let sims_per = (32usize + ((jseed ^ (uid as u64).wrapping_mul(31) ^ (b.round as u64).wrapping_mul(17)) % 17) as usize).min(48);
                                            let mut q_sum = vec![0.0f64; k];
                                            let mut q_sq = vec![0.0f64; k];
                                            let mut cnt = vec![0usize; k];
                                            let mut risk_s = vec![0.0f64; k * 2];
                                            let mut pve_s = vec![0.0f64; k * 5];
                                            eval_subset_rollouts_g85_ext(
                                                &b, uid, &cands, &top4, sims_per, 18,
                                                jseed ^ ((b.round as u64) << 16) ^ (uid as u64),
                                                1.0, 3, false, &mut q_sum, &mut q_sq, &mut cnt, &mut risk_s, &mut pve_s,
                                            );
                                            let q0 = q_sum[0] / (cnt[0].max(1) as f64);
                                            let mut best_i = 0usize;
                                            let mut best_q = q0;
                                            for &ci in &top4 {
                                                let qi = q_sum[ci] / (cnt[ci].max(1) as f64);
                                                if ci > 0 && qi > best_q + 3.0 {
                                                    best_q = qi;
                                                    best_i = ci;
                                                }
                                            }
                                            best_i
                                        } else {
                                            let bi = order[0];
                                            if bi > 0 && prior_logits[bi] > prior_logits[0] + 0.15 { bi } else { 0 }
                                        };
                                        if chosen_ci > 0 {
                                            let r_act = execute_candidate_rs(&mut b, uid, &cands[chosen_ci], REGIME_DEFAULT);
                                            out_act = Some(r_act);
                                        }
                                    }
                                }
                                b.flip_perspective();
                                out_act
                            };
                            if let Some(r_act) = sym_act {
                                if r_act == 2 { wait_actor_turn(&mut b, uid); continue; }
                                if r_act == 0 { b.actors[uid].is_turn_done = 1; on_actor_turn_end(&mut b, uid); continue; }
                            }
                        }
                    }

                    let rg = if b.actors[uid].side == 0 { explore_reg } else { traj_enemy_reg };
                    finish_popped_actor_turn(&mut b, uid, rg, 0);
                }
            }

            if !local_recs.is_empty() {
                let term_seed = jseed ^ 0x9999_8585;
                let winner = if is_battle_over(&b).0 {
                    is_battle_over(&b).1
                } else {
                    while let Some(u_rem) = b.pop_tq() {
                        if is_battle_over(&b).0 { break; }
                        let ur = u_rem as usize;
                        if ur >= b.n_actors || !b.actors[ur].alive() || b.actors[ur].is_turn_done != 0 { continue; }
                        if b.actors[ur].wait_spent == 0 && !on_actor_turn_start(&mut b, ur) { continue; }
                        let rg = if b.actors[ur].side == 0 { explore_reg } else { traj_enemy_reg };
                        finish_popped_actor_turn(&mut b, ur, rg, term_seed);
                    }
                    let (w_end, _, _) = playout_battle(&mut b, explore_reg, traj_enemy_reg, term_max_r, term_seed);
                    w_end
                };
                let z_term = eval_endgame_score(&b);
                let z_out_code: u8 = if winner == 0 { 0 } else if winner == 1 { 2 } else { 1 };
                let (z_al, z_ec) = compute_pve_loss_and_clear_fracs(&b);
                for (rec, &flipped) in local_recs.iter_mut().zip(local_rec_flipped.iter()) {
                    if flipped {
                        rec.z_sym = -z_term;
                        rec.z_outcome = if winner == 1 { 0 } else if winner == 0 { 2 } else { 1 };
                        rec.z_ally_loss = z_ec;
                        rec.z_enemy_clr = z_al;
                    } else {
                        rec.z_sym = z_term;
                        rec.z_outcome = z_out_code;
                        rec.z_ally_loss = z_al;
                        rec.z_enemy_clr = z_ec;
                    }
                }
            }
            (local_recs, scanned)
        })
        .collect();

    let mut all_recs = Vec::new();
    let mut tot_scanned = 0usize;
    for (mut v, sc) in per_job {
        all_recs.append(&mut v);
        tot_scanned += sc;
    }
    (all_recs, tot_scanned)
}

/// Serialize a `CompactBoardState` into packed little-endian bytes (`n_ent: u8, ent: f16, geom: i8, los: u64, glob: f16`).
pub fn write_compact_state_bytes(st: &CompactBoardState, buf: &mut Vec<u8>) {
    let n = st.n_ent as usize;
    buf.push(st.n_ent);
    for &v in &st.ent[..n * F_ENT] {
        buf.extend_from_slice(&f32_to_f16_bits(v).to_le_bytes());
    }
    for &g in &st.geom[..n * 6] {
        buf.push(g as u8);
    }
    for &m in &st.los_u64[..n] {
        buf.extend_from_slice(&m.to_le_bytes());
    }
    for &gv in &st.glob {
        buf.extend_from_slice(&f32_to_f16_bits(gv).to_le_bytes());
    }
}

/// Magic headers for `.zbin v2` (`"ZB81"`, 40-dim `ent`) and `.zbin v3..v6` (`"ZB82"`, v6 writes 20B header with `f_ent` & `f_cand`).
pub const ZBIN_V2_MAGIC: u32 = 0x5A42_3831;
pub const ZBIN_V3_MAGIC: u32 = 0x5A42_3832;
pub const ZBIN_V3_VERSION: u32 = 6;

/// Pack a batch of `AfterstateNodeRecord`s into `.zbin v6` (`ZB82`, version 6, 20B header `<5I`) binary stream.
pub fn pack_afterstate_records_binary(recs: &[AfterstateNodeRecord]) -> Vec<u8> {
    let mut buf = Vec::<u8>::with_capacity(recs.len() * 25_600);
    buf.extend_from_slice(&ZBIN_V3_MAGIC.to_le_bytes());
    buf.extend_from_slice(&ZBIN_V3_VERSION.to_le_bytes());
    buf.extend_from_slice(&(recs.len() as u32).to_le_bytes());
    buf.extend_from_slice(&(F_ENT as u32).to_le_bytes());
    buf.extend_from_slice(&(F_CAND as u32).to_le_bytes());
    for r in recs {
        let k = r.k as usize;
        buf.push(r.k);
        buf.push(r.is_macro);
        buf.push(r.eco_id);
        buf.push((1 + k) as u8);
        for &qv in &r.q_vals[..k] {
            buf.extend_from_slice(&qv.to_le_bytes());
        }
        for &pv in &r.pi_vals[..k] {
            buf.extend_from_slice(&pv.to_le_bytes());
        }
        for &rv in &r.aux_risk[..k * 2] {
            buf.extend_from_slice(&f32_to_f16_bits(rv).to_le_bytes());
        }
        for ci in 0..k {
            let sev = r.se_vals.get(ci).copied().unwrap_or(0.0);
            buf.extend_from_slice(&f32_to_f16_bits(sev).to_le_bytes());
        }
        for ci in 0..k {
            let sdv = r.sd_vals.get(ci).copied().unwrap_or(0.0);
            buf.extend_from_slice(&f32_to_f16_bits(sdv).to_le_bytes());
        }
        buf.extend_from_slice(&r.v_root.to_le_bytes());
        buf.extend_from_slice(&r.z_sym.to_le_bytes());
        // v5 dual-head targets: q_sym_vals[k] (f32), pve_aux[k*5] (f16), z_outcome (u8), z_ally_loss (f16), z_enemy_clr (f16)
        for ci in 0..k {
            let qsv = r.q_sym_vals.get(ci).copied().unwrap_or_else(|| r.q_vals[ci]);
            buf.extend_from_slice(&qsv.to_le_bytes());
        }
        for ci in 0..k {
            for a in 0..5 {
                let pav = r.pve_aux.get(ci * 5 + a).copied().unwrap_or(0.0);
                buf.extend_from_slice(&f32_to_f16_bits(pav).to_le_bytes());
            }
        }
        buf.push(r.z_outcome);
        buf.extend_from_slice(&f32_to_f16_bits(r.z_ally_loss).to_le_bytes());
        buf.extend_from_slice(&f32_to_f16_bits(r.z_enemy_clr).to_le_bytes());
        for &cf in &r.cand_feats[..k * F_CAND] {
            buf.extend_from_slice(&f32_to_f16_bits(cf).to_le_bytes());
        }
        write_compact_state_bytes(&r.pre_state, &mut buf);
        for ps in &r.post_states[..k] {
            write_compact_state_bytes(ps, &mut buf);
        }
    }
    buf
}

/// Optional secondary Pass-2 readout for Gen 87 Scheme 1 (`G87H` dual-expert CPU opening head).
pub struct AfterstateReadout {
    pub w2: Vec<f32>,    // [hidden, u_dim * 3]
    pub b2: Vec<f32>,    // [hidden]
    pub ln2_w: Vec<f32>, // [hidden]
    pub ln2_b: Vec<f32>, // [hidden]
    pub w3: Vec<f32>,    // [hidden]
    pub b3: f32,
}

/// Lightweight FP32 DeepSets Cross-Candidate Relative Delta Scorer Head:
/// - `G79I` (`0x47373949`): single readout head (~0.12 ms CPU)
/// - `G87H` (`0x47383748`): dual-expert readout (`Head_combat` + `Head_open`) blended smoothly by `g_open` (~0.15 ms CPU)
pub struct AfterstateHead {
    pub d_model: usize,
    pub dim_in: usize,
    pub u_dim: usize,
    pub hidden: usize,
    pub w1: Vec<f32>,    // [u_dim, dim_in]
    pub b1: Vec<f32>,    // [u_dim]
    pub ln1_w: Vec<f32>, // [u_dim]
    pub ln1_b: Vec<f32>, // [u_dim]
    pub w2: Vec<f32>,    // [hidden, u_dim * 3]
    pub b2: Vec<f32>,    // [hidden]
    pub ln2_w: Vec<f32>, // [hidden]
    pub ln2_b: Vec<f32>, // [hidden]
    pub w3: Vec<f32>,    // [hidden]
    pub b3: f32,
    pub open_readout: Option<AfterstateReadout>,
}

static AFTERSTATE_HEAD: OnceLock<Mutex<Option<AfterstateHead>>> = OnceLock::new();
static AFTERSTATE_HEAD_ALT: OnceLock<Mutex<Option<AfterstateHead>>> = OnceLock::new();

#[inline]
fn active_head_cell() -> &'static OnceLock<Mutex<Option<AfterstateHead>>> {
    if ort_eval::active_afterstate_slot() == 1 {
        &AFTERSTATE_HEAD_ALT
    } else {
        &AFTERSTATE_HEAD
    }
}

#[inline]
pub fn has_afterstate_scorer() -> bool {
    ort_eval::has_afterstate_model()
        && (active_g92_head_has_value()
            || active_head_cell()
                .get()
                .and_then(|m| m.lock().ok().map(|g| g.is_some()))
                .unwrap_or(false))
}

fn clear_legacy_afterstate_head(alt_slot: bool) {
    let cell = if alt_slot {
        &AFTERSTATE_HEAD_ALT
    } else {
        &AFTERSTATE_HEAD
    };
    if let Some(m) = cell.get() {
        if let Ok(mut g) = m.lock() {
            *g = None;
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn score_with_active_afterstate_head(
    doc_id: u8,
    reg_id: u8,
    boards_0_to_k: &[CompactBoardState],
    h_pre: &[f32],
    h_post_slices: &[&[f32]],
    cand_feats: &[f32],
    v_pre_1b: f32,
    v_posts: &[f32],
    aux_posts: &[f32],
    g_open: f32,
) -> Result<Vec<f32>, String> {
    let k = h_post_slices.len();
    if let Some(logits) = with_active_g92_head(|g92| {
        if g92.policy_alpha(doc_id, reg_id) == 0.0 {
            return g92.anchor.score_candidates_set_phase(
                h_pre,
                h_post_slices,
                cand_feats,
                v_pre_1b,
                v_posts,
                aux_posts,
                g_open,
            );
        }
        let tac_pre = pack_tac24_from_ent(
            &boards_0_to_k[0].ent,
            boards_0_to_k[0].n_ent as usize,
            F_ENT,
            &boards_0_to_k[0].glob,
        );
        let tac_posts: Vec<[f32; G92H_TAC_DIM]> = (0..k)
            .map(|ci| {
                let cb = &boards_0_to_k[1 + ci];
                pack_tac24_from_ent(&cb.ent, cb.n_ent as usize, F_ENT, &cb.glob)
            })
            .collect();
        let mut anc_scores = vec![0.0f32; k];
        let mut out_scores = vec![0.0f32; k];
        g92.score_policy_expert(
            doc_id,
            reg_id,
            g_open,
            h_pre,
            h_post_slices,
            &tac_pre,
            &tac_posts,
            cand_feats,
            v_pre_1b,
            v_posts,
            aux_posts,
            &mut anc_scores,
            &mut out_scores,
        );
        out_scores
    }) {
        return Ok(logits);
    }
    let cell = active_head_cell().get().ok_or_else(|| "afterstate head not loaded".to_string())?;
    let guard = cell.lock().map_err(|_| "head lock poisoned")?;
    let head = guard.as_ref().ok_or_else(|| "afterstate head is None".to_string())?;
    Ok(head.score_candidates_set_phase(h_pre, h_post_slices, cand_feats, v_pre_1b, v_posts, aux_posts, g_open))
}

fn route_compact_board_sym(cb: &CompactBoardState) -> u8 {
    let ne = cb.n_ent as usize;
    let mut n0 = 0u32;
    let mut n1 = 0u32;
    let mut n_ter = 0u32;
    let mut n_fort = 0u32;
    let mut n_bad = 0u32;
    let mut has_undead = false;
    let mut has_nonhuman = false;
    for i in 0..ne {
        let off = i * F_ENT;
        if off + 37 >= cb.ent.len() {
            break;
        }
        let s0 = cb.ent[off + 1] > 0.5;
        let s1 = cb.ent[off + 2] > 0.5;
        let ter = cb.ent[off + 37] > 0.5;
        if s0 {
            n0 += 1;
        }
        if s1 {
            n1 += 1;
        }
        if (s0 || s1) && cb.ent[off + 17] > 0.5 {
            has_undead = true;
            has_nonhuman = true;
        }
        if ter {
            n_ter += 1;
            if cb.ent[off + 29] >= 0.70 {
                n_fort += 1;
            }
            if cb.ent[off + 32] > 0.5 {
                n_bad += 1;
            }
        }
    }
    let flags = compute_map_sym_flags_from_board_counts(
        n_fort >= 16,
        n_fort,
        n_bad,
        n_ter,
        false,
        has_undead,
        has_nonhuman,
    );
    route_sym_from_counts(flags, n0, n1)
}

fn parse_afterstate_head_file(path: &str) -> Result<(AfterstateHead, String), String> {
    let bytes = std::fs::read(path).map_err(|e| format!("read head {path}: {e}"))?;
    if bytes.len() < 20 {
        return Err("afterstate head file too short".to_string());
    }
    let u32_at = |off: usize| -> u32 {
        u32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]])
    };
    let magic = u32_at(0);
    let is_dual = match magic {
        0x4737_3949 => false, // G79I single head
        0x4738_3748 | 0x4738_3848 | 0x4739_3048 => true, // G87H / G88H / G90H dual-expert head (combat + open readout)
        _ => return Err(format!("bad afterstate head magic: 0x{magic:08x} (expected G79I, G87H, G88H, or G90H)")),
    };
    let d_model = u32_at(4) as usize;
    let dim_in = u32_at(8) as usize;
    let u_dim = u32_at(12) as usize;
    let hidden = u32_at(16) as usize;
    let readout_f32 = hidden * (u_dim * 3) + hidden * 4 + 1;
    let expected_f32 = u_dim * dim_in + u_dim * 3 + readout_f32 * if is_dual { 2 } else { 1 };
    if bytes.len() < 20 + expected_f32 * 4 {
        return Err(format!("afterstate head truncated: {} < {}", bytes.len(), 20 + expected_f32 * 4));
    }
    let mut off = 20usize;
    let mut read_vec = |n: usize| -> Vec<f32> {
        let mut v = Vec::with_capacity(n);
        for _ in 0..n {
            v.push(f32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]]));
            off += 4;
        }
        v
    };
    let w1 = read_vec(u_dim * dim_in);
    let b1 = read_vec(u_dim);
    let ln1_w = read_vec(u_dim);
    let ln1_b = read_vec(u_dim);
    let w2 = read_vec(hidden * u_dim * 3);
    let b2 = read_vec(hidden);
    let ln2_w = read_vec(hidden);
    let ln2_b = read_vec(hidden);
    let w3 = read_vec(hidden);
    let b3 = read_vec(1)[0];
    let open_readout = if is_dual {
        let ow2 = read_vec(hidden * u_dim * 3);
        let ob2 = read_vec(hidden);
        let oln2_w = read_vec(hidden);
        let oln2_b = read_vec(hidden);
        let ow3 = read_vec(hidden);
        let ob3 = read_vec(1)[0];
        Some(AfterstateReadout {
            w2: ow2,
            b2: ob2,
            ln2_w: oln2_w,
            ln2_b: oln2_b,
            w3: ow3,
            b3: ob3,
        })
    } else {
        None
    };
    let head = AfterstateHead {
        d_model,
        dim_in,
        u_dim,
        hidden,
        w1,
        b1,
        ln1_w,
        ln1_b,
        w2,
        b2,
        ln2_w,
        ln2_b,
        w3,
        b3,
        open_readout,
    };
    let tag = if is_dual { "G87H Dual-Head" } else { "G79I" };
    let msg = format!("loaded {tag} DeepSets head d={d_model} in={dim_in} u={u_dim} hid={hidden}");
    Ok((head, msg))
}

/// Load `gen79_afterstate_head.bin` (magic `0x47373949`), `G87H/G88H/G90H`, or `G92H` (`0x47393248`).
pub fn load_afterstate_head_file(path: &str) -> Result<String, String> {
    let raw = std::fs::read(path).map_err(|e| format!("read head {path}: {e}"))?;
    if G92Head::is_g92h_bytes(&raw) {
        clear_legacy_afterstate_head(false);
        return load_g92_head_from_bytes(&raw, false);
    }
    clear_g92_head(false);
    let (head, msg) = parse_afterstate_head_file(path)?;
    let cell = AFTERSTATE_HEAD.get_or_init(|| Mutex::new(None));
    *cell.lock().map_err(|_| "head lock poisoned")? = Some(head);
    Ok(msg)
}

/// Load secondary `afterstate_head.bin` or `G92H` into slot 1 for single-GPU-process Head-to-Head Fair Mirror.
pub fn load_afterstate_head_alt_file(path: &str) -> Result<String, String> {
    let raw = std::fs::read(path).map_err(|e| format!("read head {path}: {e}"))?;
    if G92Head::is_g92h_bytes(&raw) {
        clear_legacy_afterstate_head(true);
        return load_g92_head_from_bytes(&raw, true);
    }
    clear_g92_head(true);
    let (head, msg) = parse_afterstate_head_file(path)?;
    let cell = AFTERSTATE_HEAD_ALT.get_or_init(|| Mutex::new(None));
    *cell.lock().map_err(|_| "head_alt lock poisoned")? = Some(head);
    Ok(format!("alt: {msg}"))
}

#[inline]
fn gelu_exact(x: f32) -> f32 {
    let c = 0.7978845608f32;
    0.5 * x * (1.0 + (c * (x + 0.044715 * x * x * x)).tanh())
}

impl AfterstateHead {
    #[inline]
    fn eval_readout(
        z_vec: &[f32],
        z_dim: usize,
        hidden: usize,
        w2: &[f32],
        b2: &[f32],
        ln2_w: &[f32],
        ln2_b: &[f32],
        w3: &[f32],
        b3: f32,
        pre2: &mut [f32],
    ) -> f32 {
        for r in 0..hidden {
            let row = &w2[r * z_dim..(r + 1) * z_dim];
            let mut acc = b2[r];
            for c in 0..z_dim {
                acc += row[c] * z_vec[c];
            }
            pre2[r] = acc;
        }
        let mean = pre2.iter().sum::<f32>() / (hidden as f32);
        let var = pre2.iter().map(|&v| (v - mean) * (v - mean)).sum::<f32>() / (hidden as f32);
        let inv_std = 1.0 / (var + 1e-5).sqrt();
        let mut out = b3;
        for r in 0..hidden {
            let zn = (pre2[r] - mean) * inv_std * ln2_w[r] + ln2_b[r];
            out += w3[r] * gelu_exact(zn);
        }
        out
    }

    /// Score ALL `K` competing candidates of a decision node jointly via DeepSets cross-candidate context!
    pub fn score_candidates_set(
        &self,
        h_pre: &[f32],
        h_posts: &[&[f32]],
        cand_feats: &[f32],
        v_pre: f32,
        v_posts: &[f32],
        aux_posts: &[f32],
    ) -> Vec<f32> {
        self.score_candidates_set_phase(h_pre, h_posts, cand_feats, v_pre, v_posts, aux_posts, 0.0)
    }

    /// Gen 87 Scheme 1: Dual-expert phase-blended DeepSets scoring (`g_open in [0, 1]`; identical to single head for `G79I`).
    pub fn score_candidates_set_phase(
        &self,
        h_pre: &[f32],
        h_posts: &[&[f32]],
        cand_feats: &[f32],
        v_pre: f32,
        v_posts: &[f32],
        aux_posts: &[f32],
        g_open: f32,
    ) -> Vec<f32> {
        let k = h_posts.len();
        if k == 0 {
            return Vec::new();
        }
        let d = self.d_model;
        let u_d = self.u_dim;
        let rem = self.dim_in.saturating_sub(3 * d + 4);
        let (head_fc, head_aux_dim) = match rem {
            68 => (32usize, 2usize),
            76 => (32usize, 6usize),
            84 => (36usize, 6usize),
            _ => {
                let hfc = if rem >= 2 * F_CAND + 4 { F_CAND } else { 32usize };
                (hfc, (rem.saturating_sub(2 * hfc) / 2).max(2))
            }
        };
        let src_fc = F_CAND;
        let in_aux_dim = (aux_posts.len() / k.max(1)).max(1);
        let h_p0 = h_posts[0];
        let v_p0 = v_posts[0];
        let c0 = &cand_feats[..src_fc.min(cand_feats.len())];

        // Pass 1: per-candidate relative embedding `u_k` [K, u_dim]
        let mut u_all = vec![0.0f32; k * u_d];
        let mut x = vec![0.0f32; self.dim_in];
        for ci in 0..k {
            let hp = h_posts[ci];
            for i in 0..d {
                x[i] = hp[i] - h_pre[i];
                x[d + i] = hp[i] - h_p0[i];
                x[2 * d + i] = hp[i];
            }
            let c_off = 3 * d;
            let cf = &cand_feats[ci * src_fc..((ci + 1) * src_fc).min(cand_feats.len())];
            for i in 0..head_fc {
                let cv = cf.get(i).copied().unwrap_or(0.0).clamp(-3.0, 3.0);
                let c0v = c0.get(i).copied().unwrap_or(0.0).clamp(-3.0, 3.0);
                x[c_off + i] = cv;
                x[c_off + head_fc + i] = cv - c0v;
            }
            let s_off = c_off + 2 * head_fc;
            let vp = v_posts[ci];
            x[s_off + 0] = v_pre;
            x[s_off + 1] = vp;
            x[s_off + 2] = vp - v_p0;
            for a in 0..head_aux_dim {
                let ax_c = if a < in_aux_dim {
                    aux_posts.get(ci * in_aux_dim + a).copied().unwrap_or(0.0)
                } else {
                    0.0
                };
                let ax_0 = if a < in_aux_dim {
                    aux_posts.get(a).copied().unwrap_or(0.0)
                } else {
                    0.0
                };
                if s_off + 3 + a < self.dim_in {
                    x[s_off + 3 + a] = ax_c;
                }
                if s_off + 3 + head_aux_dim + a < self.dim_in {
                    x[s_off + 3 + head_aux_dim + a] = ax_c - ax_0;
                }
            }
            let flag_idx = s_off + 3 + 2 * head_aux_dim;
            if flag_idx < self.dim_in {
                x[flag_idx] = if ci == 0 { 1.0 } else { 0.0 };
            }

            let mut pre1 = vec![0.0f32; u_d];
            for r in 0..u_d {
                let row = &self.w1[r * self.dim_in..(r + 1) * self.dim_in];
                let mut acc = self.b1[r];
                for c in 0..self.dim_in {
                    acc += row[c] * x[c];
                }
                pre1[r] = acc;
            }
            let mean = pre1.iter().sum::<f32>() / (u_d as f32);
            let var = pre1.iter().map(|&v| (v - mean) * (v - mean)).sum::<f32>() / (u_d as f32);
            let inv_std = 1.0 / (var + 1e-5).sqrt();
            let u_sl = &mut u_all[ci * u_d..(ci + 1) * u_d];
            for r in 0..u_d {
                let z = (pre1[r] - mean) * inv_std * self.ln1_w[r] + self.ln1_b[r];
                u_sl[r] = gelu_exact(z);
            }
        }

        // Cross-candidate DeepSets pool: `u_mean` and `u_max` across `0..K`
        let mut u_mean = vec![0.0f32; u_d];
        let mut u_max = vec![f32::NEG_INFINITY; u_d];
        let inv_k = 1.0 / (k as f32);
        for ci in 0..k {
            let u_sl = &u_all[ci * u_d..(ci + 1) * u_d];
            for r in 0..u_d {
                u_mean[r] += u_sl[r] * inv_k;
                if u_sl[r] > u_max[r] { u_max[r] = u_sl[r]; }
            }
        }

        // Pass 2: `[u_k, u_k - u_mean, u_k - u_max] -> LN2 + GELU -> W3 -> logit_k` (blended if G87H Dual-Head)
        let z_dim = u_d * 3;
        let mut z_vec = vec![0.0f32; z_dim];
        let mut pre2 = vec![0.0f32; self.hidden];
        let mut logits = Vec::with_capacity(k);
        let go = g_open.clamp(0.0, 1.0);
        for ci in 0..k {
            let u_sl = &u_all[ci * u_d..(ci + 1) * u_d];
            for r in 0..u_d {
                z_vec[r] = u_sl[r];
                z_vec[u_d + r] = u_sl[r] - u_mean[r];
                z_vec[2 * u_d + r] = u_sl[r] - u_max[r];
            }
            let out_combat = Self::eval_readout(
                &z_vec, z_dim, self.hidden, &self.w2, &self.b2, &self.ln2_w, &self.ln2_b, &self.w3, self.b3, &mut pre2,
            );
            let out = if let Some(ref ro) = self.open_readout {
                let out_open = Self::eval_readout(
                    &z_vec, z_dim, self.hidden, &ro.w2, &ro.b2, &ro.ln2_w, &ro.ln2_b, &ro.w3, ro.b3, &mut pre2,
                );
                (1.0 - go) * out_combat + go * out_open
            } else {
                out_combat
            };
            logits.push(out);
        }
        logits
    }
}

/// Pack a slice of `CompactBoardState`s in PARALLEL via Rayon directly into contiguous
/// `[B, n_max, F_ENT]`, `[B, n_max, n_max, F_PAIR]`, `[B, F_GLOBAL]` for ORT (zero intermediate `pair_i` allocations!).
pub fn pack_compact_states_for_ort(states: &[CompactBoardState], n_max: usize) -> (Vec<f32>, Vec<f32>, Vec<f32>) {
    let bsz = states.len();
    if bsz == 0 {
        return (Vec::new(), Vec::new(), Vec::new());
    }
    let n_max = n_max.max(1);
    let ent_stride = n_max * F_ENT;
    let pair_stride = n_max * n_max * F_PAIR;
    let mut ent_b = vec![0.0f32; bsz * ent_stride];
    let mut pair_b = vec![0.0f32; bsz * pair_stride];
    let mut glob_b = vec![0.0f32; bsz * F_GLOBAL];

    ent_b
        .par_chunks_mut(ent_stride)
        .zip(pair_b.par_chunks_mut(pair_stride))
        .zip(glob_b.par_chunks_mut(F_GLOBAL))
        .zip(states.par_iter())
        .for_each(|(((e_dst, p_dst), g_dst), st)| {
            let ni = (st.n_ent as usize).min(n_max);
            e_dst[..ni * F_ENT].copy_from_slice(&st.ent[..ni * F_ENT]);
            write_pair_from_compact_strided(&st.geom, &st.los_u64, ni, n_max, p_dst);
            g_dst[..F_GLOBAL].copy_from_slice(&st.glob);
        });
    (ent_b, pair_b, glob_b)
}

/// Build exact perspective-swapped `(ent_neg, glob_neg)` matching Python `swap_perspective_tensors` bit-for-bit!
/// Pairwise features `pair` are side-swap invariant and reused directly without mutation.
pub fn swap_packed_board_batch(ent: &[f32], glob: &[f32], bsz: usize, n_max: usize) -> (Vec<f32>, Vec<f32>) {
    if bsz == 0 {
        return (Vec::new(), Vec::new());
    }
    let ent_stride = n_max * F_ENT;
    let mut ent_s = ent.to_vec();
    let mut glob_s = glob.to_vec();
    ent_s
        .par_chunks_mut(ent_stride)
        .zip(glob_s.par_chunks_mut(F_GLOBAL))
        .for_each(|(e_row, g_row)| {
            for i in 0..n_max {
                let off = i * F_ENT;
                e_row[off] = 0.0;
                e_row.swap(off + 1, off + 2);
            }
            g_row.swap(2, 3);
            g_row.swap(4, 5);
            g_row.swap(6, 7);
            g_row.swap(8, 9);
            g_row[11] = -g_row[11];
            g_row[13] = 0.0;
            g_row.swap(14, 15);
        });
    (ent_s, glob_s)
}

/// Fast single-pass `1B` board values `V(s) = tanh(v_raw(s))` via the `1B` ONNX model (chunks `<=64` when `N>32`, `<=128` when `N<=32`).
pub fn eval_afterstate_values_1b(states: &[CompactBoardState], n_max: usize) -> Result<Vec<f32>, String> {
    let tot = states.len();
    if tot == 0 {
        return Ok(Vec::new());
    }
    let n_max = n_max.clamp(1, MAX_NN_ENTITIES);
    let chunk_cap = if n_max > 32 { 64usize } else { 128usize };
    let mut out = Vec::with_capacity(tot);
    let mut pos = 0usize;
    while pos < tot {
        let end = (pos + chunk_cap).min(tot);
        let chunk = &states[pos..end];
        let c = chunk.len();
        let (_, v_raw, _) = ort_eval::eval_afterstate_compact_direct(chunk, n_max, true)?;
        for i in 0..c {
            out.push(v_raw[i].tanh());
        }
        pos = end;
    }
    Ok(out)
}

/// Fast single-pass `1B` board values + aux heads `(vals_1b[B], aux_flat[B*aux_dim], aux_dim)` (skips copying `emb`).
pub fn eval_afterstate_values_and_aux_1b(
    states: &[CompactBoardState],
    n_max: usize,
) -> Result<(Vec<f32>, Vec<f32>, usize), String> {
    let tot = states.len();
    if tot == 0 {
        return Ok((Vec::new(), Vec::new(), 0));
    }
    let n_max = n_max.clamp(1, MAX_NN_ENTITIES);
    let chunk_cap = if n_max > 32 { 64usize } else { 128usize };
    let mut vals_out = Vec::with_capacity(tot);
    let mut aux_out = Vec::new();
    let mut aux_dim = 0usize;
    let mut pos = 0usize;
    while pos < tot {
        let end = (pos + chunk_cap).min(tot);
        let chunk = &states[pos..end];
        let c = chunk.len();
        let (_, v_raw, aux_c) = ort_eval::eval_afterstate_compact_direct_ext(chunk, n_max, true, true)?;
        for i in 0..c {
            vals_out.push(v_raw[i].tanh());
        }
        if aux_dim == 0 && !aux_c.is_empty() {
            aux_dim = aux_c.len() / c.max(1);
            aux_out.reserve(tot * aux_dim);
        }
        if aux_dim > 0 {
            if aux_c.len() >= c * aux_dim {
                aux_out.extend_from_slice(&aux_c[..c * aux_dim]);
            } else {
                aux_out.extend(std::iter::repeat(0.0f32).take(c * aux_dim));
            }
        }
        pos = end;
    }
    Ok((vals_out, aux_out, aux_dim))
}

/// Evaluate exact perspective-antisymmetric board values `V(s) = tanh(0.5 * (v_raw(s) - v_raw(swap(s))))`
/// via the single-track `1B` ONNX model in `2B <= 128` chunks -> guarantees `|V(s) + V(swap(s))| == 0.00e+00`!
pub fn eval_afterstate_antisym_values(states: &[CompactBoardState], n_max: usize) -> Result<Vec<f32>, String> {
    eval_afterstate_antisym_values_with_sym(states, None, n_max)
}

/// Same as `eval_afterstate_antisym_values`, applying `G92H-SymVal` symmetric residual experts when active.
pub fn eval_afterstate_antisym_values_with_sym(
    states: &[CompactBoardState],
    sym_ids: Option<&[u8]>,
    n_max: usize,
) -> Result<Vec<f32>, String> {
    let tot = states.len();
    if tot == 0 {
        return Ok(Vec::new());
    }
    let use_g92_sym = with_active_g92_head(|g92| g92.any_sym_alpha_nonzero()).unwrap_or(false);
    let n_max = n_max.clamp(1, MAX_NN_ENTITIES);
    let mut out = Vec::with_capacity(tot);
    let mut pos = 0usize;
    while pos < tot {
        let end = (pos + 64).min(tot); // 2 * chunk <= 128 fits pre-warmed TRT FP16 B=128 bucket!
        let chunk = &states[pos..end];
        let c = chunk.len();
        let (ent_pos, pair_pos, glob_pos) = pack_compact_states_for_ort(chunk, n_max);
        let (ent_neg, glob_neg) = swap_packed_board_batch(&ent_pos, &glob_pos, c, n_max);

        let mut ent_both = Vec::with_capacity(ent_pos.len() * 2);
        ent_both.extend_from_slice(&ent_pos);
        ent_both.extend_from_slice(&ent_neg);
        let mut pair_both = Vec::with_capacity(pair_pos.len() * 2);
        pair_both.extend_from_slice(&pair_pos);
        pair_both.extend_from_slice(&pair_pos);
        let mut glob_both = Vec::with_capacity(glob_pos.len() * 2);
        glob_both.extend_from_slice(&glob_pos);
        glob_both.extend_from_slice(&glob_neg);

        let (emb_both, v_raw, _) = ort_eval::eval_afterstate_batch(&ent_both, &pair_both, &glob_both, 2 * c, n_max)?;
        if use_g92_sym {
            let d_model = emb_both.len() / (2 * c).max(1);
            let sym_vals = with_active_g92_head(|g92| {
                let mut vs = Vec::with_capacity(c);
                for i in 0..c {
                    let s_id = sym_ids
                        .and_then(|s| s.get(pos + i).copied())
                        .unwrap_or_else(|| route_compact_board_sym(&chunk[i]));
                    let h_pos = &emb_both[i * d_model..(i + 1) * d_model];
                    let h_neg = &emb_both[(c + i) * d_model..(c + i + 1) * d_model];
                    let tac_pos = pack_tac24_from_ent(&chunk[i].ent, chunk[i].n_ent as usize, F_ENT, &chunk[i].glob);
                    let tac_neg = swap_tac24(&tac_pos);
                    let glob_p = clean_glob_16(&chunk[i].glob);
                    let glob_n = swap_glob_16(&glob_p);
                    vs.push(g92.eval_antisym_value(
                        s_id, v_raw[i], h_pos, &tac_pos, &glob_p, v_raw[c + i], h_neg, &tac_neg, &glob_n,
                    ));
                }
                vs
            });
            if let Some(vs) = sym_vals {
                out.extend(vs);
            } else {
                for i in 0..c {
                    out.push((0.5f32 * (v_raw[i] - v_raw[c + i])).tanh());
                }
            }
        } else {
            for i in 0..c {
                out.push((0.5f32 * (v_raw[i] - v_raw[c + i])).tanh());
            }
        }
        pos = end;
    }
    Ok(out)
}

/// Evaluate a single decision node's `K <= 32` True Afterstates in ONE single-pass `1B` RTX 4090 FP16 forward pass!
/// Policy side avoids wasted `2x [s, swap(s)]` on all `K` post-states (2x faster!), while appending ONE swapped
/// pre-state inside the exact same `B=16` bucket (`2+K <= 14`) so root `v_pre` remains exact antisymmetric `0.00e+00`!
/// Returns `(logits[K], probs[K], v_pre_anti, v_posts_1b[K], aux_posts[K*2], cands, n_max)`.
pub fn eval_afterstate_single_node(
    state: &FlatBattleState,
    root_uid: usize,
    fallback_regime: u8,
    mode_macro: bool,
    temperature: f32,
) -> Result<(Vec<f32>, Vec<f32>, f32, Vec<f32>, Vec<f32>, Vec<CandidateAction>, usize), String> {
    let view = PublicBoardView::from_state(state);
    eval_afterstate_single_node_with_view(&view, root_uid, None, fallback_regime, mode_macro, temperature)
}

/// Zero-copy `PublicBoardView` entry for single-node True Afterstate scoring (eliminates pre-state + all `K` post-state clones!).
pub fn eval_afterstate_single_node_with_view(
    view: &PublicBoardView<'_>,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    fallback_regime: u8,
    mode_macro: bool,
    temperature: f32,
) -> Result<(Vec<f32>, Vec<f32>, f32, Vec<f32>, Vec<f32>, Vec<CandidateAction>, usize), String> {
    eval_afterstate_on_inputs_ready(view, root_uid, cands_override, fallback_regime, mode_macro, temperature, || {})
}

/// Release independent CPU work after the parallel feature extraction.
/// Inference itself stays on the thread that owns the model configuration.
pub(super) fn eval_afterstate_on_inputs_ready(
    view: &PublicBoardView<'_>,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    fallback_regime: u8,
    mode_macro: bool,
    temperature: f32,
    ready: impl FnOnce(),
) -> Result<(Vec<f32>, Vec<f32>, f32, Vec<f32>, Vec<f32>, Vec<CandidateAction>, usize), String> {
    let input_timer = super::profile::start();
    let (raw_cands, cand_feats, n_valid) = extract_public_cands_meta_view(view, root_uid, cands_override, mode_macro);
    let k = n_valid.min(MAX_NN_CANDS);
    let cands = raw_cands[..k].to_vec();
    if k == 0 {
        ready();
        return Ok((vec![0.0], vec![1.0], 0.0, vec![0.0], vec![0.0, 0.0], cands, 1));
    }
    let det_seed = ((view.raw.round as u64).wrapping_mul(1_000_003)) ^ ((root_uid as u64).wrapping_mul(9176)) ^ 0x5A5A_7979;
    let mut boards: Vec<CompactBoardState> = Vec::with_capacity(1 + k);
    let (pre_board, pre_los_cache) = extract_compact_board_view(view, None);
    boards.push(pre_board);
    let base_pub = view.as_public_state_for_cands();
    let base_ref = base_pub.as_ref();
    let use_exp_afterstate = effective_expected_afterstate_prior();
    let posts: Vec<CompactBoardState> = cands
        .par_iter()
        .map(|c| {
            super::compact::with_afterstate(base_ref, root_uid, c, fallback_regime, det_seed, mode_macro, use_exp_afterstate,
                |sp| extract_compact_board_cached(sp, Some(&pre_los_cache)).0)
        })
        .collect();
    boards.extend(posts);
    super::profile::record(super::profile::Phase::RootInputs, input_timer, boards.len());
    ready();

    let bsz = boards.len();
    let n_max = boards.iter().map(|x| x.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
    let (emb_flat, v_raw, aux_flat, bsz_eval, has_pre_swap) = if ort_eval::is_concurrent_batch_eval_active()
        && ort_eval::has_afterstate_model()
    {
        let (ef, vr, af) = ort_eval::eval_afterstate_compact_direct(&boards, n_max, false)?;
        (ef, vr, af, bsz, false)
    } else {
        let (mut ent_b, mut pair_b, mut glob_b) = pack_compact_states_for_ort(&boards, n_max);
        let hps = bsz < 64 && bsz != 16;
        let be = if hps {
            let ent_stride = n_max * F_ENT;
            let pair_stride = n_max * n_max * F_PAIR;
            let (e_sw, g_sw) = swap_packed_board_batch(&ent_b[..ent_stride], &glob_b[..F_GLOBAL], 1, n_max);
            ent_b.extend_from_slice(&e_sw);
            pair_b.extend_from_within(..pair_stride);
            glob_b.extend_from_slice(&g_sw);
            bsz + 1
        } else {
            bsz
        };
        let (ef, vr, af) = ort_eval::eval_afterstate_batch(&ent_b, &pair_b, &glob_b, be, n_max)?;
        (ef, vr, af, be, hps)
    };
    let d_model = emb_flat.len() / bsz_eval.max(1);
    let v_pre_1b = v_raw.first().copied().unwrap_or(0.0).tanh();
    let sym_id_root = route_sym_state(base_ref);
    let v_pre_anti = if has_pre_swap && v_raw.len() > bsz {
        with_active_g92_head(|g92| {
            let h_pos = &emb_flat[0..d_model];
            let h_neg = &emb_flat[bsz * d_model..(bsz + 1) * d_model];
            let tac_pos = pack_tac24_from_ent(&boards[0].ent, boards[0].n_ent as usize, F_ENT, &boards[0].glob);
            let tac_neg = swap_tac24(&tac_pos);
            let glob_p = clean_glob_16(&boards[0].glob);
            let glob_n = swap_glob_16(&glob_p);
            g92.eval_antisym_value(sym_id_root, v_raw[0], h_pos, &tac_pos, &glob_p, v_raw[bsz], h_neg, &tac_neg, &glob_n)
        })
        .unwrap_or_else(|| (0.5f32 * (v_raw[0] - v_raw[bsz])).tanh())
    } else {
        v_pre_1b
    };
    let v_posts: Vec<f32> = v_raw[1..bsz].iter().map(|&v| v.tanh()).collect();
    let aux_dim = if aux_flat.len() >= bsz_eval * 2 {
        aux_flat.len() / bsz_eval.max(1)
    } else {
        2
    };
    let aux_posts: Vec<f32> = if aux_flat.len() >= bsz * aux_dim {
        aux_flat[aux_dim..bsz * aux_dim].to_vec()
    } else {
        vec![0.0; k * aux_dim]
    };

    let h_pre = &emb_flat[0..d_model];
    let h_post_slices: Vec<&[f32]> = (0..k).map(|ci| &emb_flat[(1 + ci) * d_model..(2 + ci) * d_model]).collect();
    let g_open = compute_g_open_from_compact(&boards[0].ent, boards[0].n_ent as usize, &boards[0].glob);
    let doc_id = route_doctrine_state(base_ref, 0);
    let reg_id = route_regime_state(base_ref, 0);
    let logits = score_with_active_afterstate_head(
        doc_id, reg_id, &boards[..=k], h_pre, &h_post_slices, &cand_feats[..k * F_CAND], v_pre_1b, &v_posts, &aux_posts, g_open,
    )?;

    let temp = temperature.max(0.25);
    let mut mx = f32::NEG_INFINITY;
    for &l in &logits { if l / temp > mx { mx = l / temp; } }
    let mut probs = Vec::with_capacity(k);
    let mut s = 0.0f32;
    for &l in &logits {
        let e = ((l / temp) - mx).exp();
        probs.push(e);
        s += e;
    }
    for p in &mut probs { *p /= s.max(1e-9); }
    Ok((logits, probs, v_pre_anti, v_posts, aux_posts, cands, n_max))
}

pub fn eval_afterstate_single_node_with_public(
    pub_s: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    fallback_regime: u8,
    mode_macro: bool,
    temperature: f32,
) -> Result<(Vec<f32>, Vec<f32>, f32, Vec<f32>, Vec<f32>, Vec<CandidateAction>, usize), String> {
    let (raw_cands, cand_feats, n_valid) = extract_public_cands_meta_from_public(pub_s, root_uid, cands_override, mode_macro);
    let k = n_valid.min(MAX_NN_CANDS);
    let cands = raw_cands[..k].to_vec();
    if k == 0 {
        return Ok((vec![0.0], vec![1.0], 0.0, vec![0.0], vec![0.0, 0.0], cands, 1));
    }
    let det_seed = ((pub_s.round as u64).wrapping_mul(1_000_003)) ^ ((root_uid as u64).wrapping_mul(9176)) ^ 0x5A5A_7979;
    let mut boards: Vec<CompactBoardState> = Vec::with_capacity(1 + k);
    let (pre_board, pre_los_cache) = extract_compact_board_from_public(pub_s, None);
    boards.push(pre_board);
    let use_exp_afterstate = effective_expected_afterstate_prior();
    let posts: Vec<CompactBoardState> = cands
        .par_iter()
        .map(|c| {
            super::compact::with_afterstate(pub_s, root_uid, c, fallback_regime, det_seed, mode_macro, use_exp_afterstate,
                |sp| extract_compact_board_cached(sp, Some(&pre_los_cache)).0)
        })
        .collect();
    boards.extend(posts);

    let bsz = boards.len();
    let n_max = boards.iter().map(|x| x.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
    // Gen 86: In concurrent multi-battle batch mode, route root priors & fast-screen locklessly through `GpuBatcher`
    // via `eval_afterstate_compact_direct` (eliminating mutex serialization & heap pack across 12 battle threads)!
    let (emb_flat, v_raw, aux_flat, bsz_eval, has_pre_swap) = if ort_eval::is_concurrent_batch_eval_active()
        && ort_eval::has_afterstate_model()
    {
        let (ef, vr, af) = ort_eval::eval_afterstate_compact_direct(&boards, n_max, false)?;
        (ef, vr, af, bsz, false)
    } else {
        let (mut ent_b, mut pair_b, mut glob_b) = pack_compact_states_for_ort(&boards, n_max);
        let hps = bsz < 64 && bsz != 16;
        let be = if hps {
            let ent_stride = n_max * F_ENT;
            let pair_stride = n_max * n_max * F_PAIR;
            let (e_sw, g_sw) = swap_packed_board_batch(&ent_b[..ent_stride], &glob_b[..F_GLOBAL], 1, n_max);
            ent_b.extend_from_slice(&e_sw);
            pair_b.extend_from_within(..pair_stride);
            glob_b.extend_from_slice(&g_sw);
            bsz + 1
        } else {
            bsz
        };
        let (ef, vr, af) = ort_eval::eval_afterstate_batch(&ent_b, &pair_b, &glob_b, be, n_max)?;
        (ef, vr, af, be, hps)
    };
    let d_model = emb_flat.len() / bsz_eval.max(1);
    let v_pre_1b = v_raw.first().copied().unwrap_or(0.0).tanh();
    let sym_id_root = route_sym_state(pub_s);
    let v_pre_anti = if has_pre_swap && v_raw.len() > bsz {
        with_active_g92_head(|g92| {
            let h_pos = &emb_flat[0..d_model];
            let h_neg = &emb_flat[bsz * d_model..(bsz + 1) * d_model];
            let tac_pos = pack_tac24_from_ent(&boards[0].ent, boards[0].n_ent as usize, F_ENT, &boards[0].glob);
            let tac_neg = swap_tac24(&tac_pos);
            let glob_p = clean_glob_16(&boards[0].glob);
            let glob_n = swap_glob_16(&glob_p);
            g92.eval_antisym_value(sym_id_root, v_raw[0], h_pos, &tac_pos, &glob_p, v_raw[bsz], h_neg, &tac_neg, &glob_n)
        })
        .unwrap_or_else(|| (0.5f32 * (v_raw[0] - v_raw[bsz])).tanh())
    } else {
        v_pre_1b
    };
    let v_posts: Vec<f32> = v_raw[1..bsz].iter().map(|&v| v.tanh()).collect();
    let aux_dim = if aux_flat.len() >= bsz_eval * 2 {
        aux_flat.len() / bsz_eval.max(1)
    } else {
        2
    };
    let aux_posts: Vec<f32> = if aux_flat.len() >= bsz * aux_dim {
        aux_flat[aux_dim..bsz * aux_dim].to_vec()
    } else {
        vec![0.0; k * aux_dim]
    };

    let h_pre = &emb_flat[0..d_model];
    let h_post_slices: Vec<&[f32]> = (0..k).map(|ci| &emb_flat[(1 + ci) * d_model..(2 + ci) * d_model]).collect();
    let g_open = compute_g_open_from_compact(&boards[0].ent, boards[0].n_ent as usize, &boards[0].glob);
    let doc_id = route_doctrine_state(pub_s, 0);
    let reg_id = route_regime_state(pub_s, 0);
    let logits = score_with_active_afterstate_head(
        doc_id, reg_id, &boards[..=k], h_pre, &h_post_slices, &cand_feats[..k * F_CAND], v_pre_1b, &v_posts, &aux_posts, g_open,
    )?;

    let temp = temperature.max(0.25);
    let mut mx = f32::NEG_INFINITY;
    for &l in &logits { if l / temp > mx { mx = l / temp; } }
    let mut probs = Vec::with_capacity(k);
    let mut s = 0.0f32;
    for &l in &logits {
        let e = ((l / temp) - mx).exp();
        probs.push(e);
        s += e;
    }
    for p in &mut probs { *p /= s.max(1e-9); }
    Ok((logits, probs, v_pre_anti, v_posts, aux_posts, cands, n_max))
}

/// Wave-batched pure single-pass `1B` True Afterstate GPU Prior evaluation for internal Max (`K<=8`) and
/// perspective-flipped Enemy HVT Min (`K<=6`) nodes (zero `64x64x8` pair_feats allocation & zero-copy board move!).
pub(super) fn batch_eval_afterstate_priors_ort(
    reqs: &[(&FlatBattleState, usize, &[CandidateAction], bool)],
) -> Option<Vec<Vec<f32>>> {
    let n_req = reqs.len();
    if n_req == 0 {
        return Some(Vec::new());
    }
    let input_timer = super::profile::start();
    let use_exp_afterstate = effective_expected_afterstate_prior();
    // Take ownership before entering Rayon. A nested request gets its own
    // storage and can never borrow another in-flight batch or its visibility data.
    thread_local! {
        static PRIOR_BUFFERS: std::cell::RefCell<(Vec<CompactBoardState>, Vec<Vec<f32>>)> =
            const { std::cell::RefCell::new((Vec::new(), Vec::new())) };
    }
    let (mut boards, mut features) = PRIOR_BUFFERS.with(|slot| slot.take());
    let tot_b: usize = reqs.iter().map(|r| 1 + r.2.len().min(MAX_NN_CANDS)).sum();
    boards.resize_with(boards.len().max(tot_b), CompactBoardState::default);
    features.resize_with(features.len().max(n_req), Vec::new);
    let all_boards = &mut boards[..tot_b];
    let mut rest = &mut all_boards[..];
    let mut spans = Vec::with_capacity(n_req);
    for req in reqs {
        let start = tot_b - rest.len();
        let (span, tail) = rest.split_at_mut(1 + req.2.len().min(MAX_NN_CANDS));
        spans.push((start, span));
        rest = tail;
    }
    let offsets: Vec<_> = reqs.par_iter().zip(spans.into_par_iter()).zip(features.par_iter_mut())
        .map(|((&(st, uid, cands, is_min), (start, span)), cf)| {
            let k = span.len() - 1;
            let st_use = if is_min {
                Some(st.enemy_reply_state(uid))
            } else {
                None
            };
            let sref = st_use.as_ref().unwrap_or(st);
            let doc_id = route_doctrine_state(sref, 0);
            let reg_id = route_regime_state(sref, 0);
            let view = PublicBoardView::from_state(sref);
            super::cand_features::fill_public_cands_meta_view(&view, uid, Some(&cands[..k]), false, cf);
            cf.truncate(k * F_CAND);
            let det_seed = ((sref.round as u64).wrapping_mul(1_000_003)) ^ ((uid as u64).wrapping_mul(9176)) ^ 0x5A5A_7979;
            let pre_los_cache = super::compact::fill_compact_board(&view, None, &mut span[0]);
            let base_pub = view.as_public_state_for_cands();
            for (c, dest) in cands[..k].iter().zip(&mut span[1..]) {
                super::compact::with_afterstate(base_pub.as_ref(), uid, c, REGIME_DEFAULT, det_seed, false, use_exp_afterstate,
                    |sp| { super::compact::fill_compact_board(&PublicBoardView::from_state(sp), Some(&pre_los_cache), dest); });
            }
            (start, k, doc_id, reg_id)
        })
        .collect();

    super::profile::record(super::profile::Phase::InternalInputs, input_timer, tot_b);
    let n_max = all_boards.iter().map(|x| x.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);

    let mut emb_all: Vec<f32> = Vec::new();
    let mut val_all: Vec<f32> = Vec::with_capacity(tot_b);
    let mut aux_all: Vec<f32> = Vec::new();
    let mut d_model = 0usize;
    let mut aux_dim = 0usize;
    let mut pos = 0usize;
    let chunk_cap = if n_max > 32 { 64usize } else { 128usize };
    while pos < tot_b {
        let end = (pos + chunk_cap).min(tot_b);
        let chunk = &all_boards[pos..end];
        let cbsz = chunk.len();
        let (ef, vf_raw, af) = ort_eval::eval_afterstate_compact_direct(chunk, n_max, false).ok()?;
        if d_model == 0 {
            d_model = ef.len() / cbsz.max(1);
        }
        if aux_dim == 0 {
            aux_dim = if af.len() >= cbsz * 2 { af.len() / cbsz.max(1) } else { 2 };
            aux_all.reserve(tot_b * aux_dim);
        }
        emb_all.extend_from_slice(&ef);
        val_all.extend(vf_raw.into_iter().map(|v| v.tanh()));
        if af.len() >= cbsz * aux_dim {
            aux_all.extend_from_slice(&af[..cbsz * aux_dim]);
        } else {
            aux_all.extend(std::iter::repeat(0.0f32).take(cbsz * aux_dim));
        }
        pos = end;
    }

    let temp = 1.25f32;
    let mut out = Vec::with_capacity(n_req);
    for (ri, &(start, k, doc_id, reg_id)) in offsets.iter().enumerate() {
        let h_pre = &emb_all[start * d_model..(start + 1) * d_model];
        let v_pre = val_all[start];
        let cf_all = &features[ri];
        let h_post_slices: Vec<&[f32]> = (0..k)
            .map(|ci| &emb_all[(start + 1 + ci) * d_model..(start + 2 + ci) * d_model])
            .collect();
        let v_posts = &val_all[start + 1..start + 1 + k];
        let ax_posts = &aux_all[(start + 1) * aux_dim..(start + 1 + k) * aux_dim];
        let g_open = compute_g_open_from_compact(&all_boards[start].ent, all_boards[start].n_ent as usize, &all_boards[start].glob);
        let logits = score_with_active_afterstate_head(
            doc_id, reg_id, &all_boards[start..start + 1 + k], h_pre, &h_post_slices, cf_all, v_pre, v_posts, ax_posts, g_open,
        ).ok()?;
        let mut mx = f32::NEG_INFINITY;
        for &l in &logits { if l / temp > mx { mx = l / temp; } }
        let mut probs = Vec::with_capacity(k);
        let mut s = 0.0f32;
        for &l in &logits {
            let e = ((l / temp) - mx).exp();
            probs.push(e);
            s += e;
        }
        for p in &mut probs { *p /= s.max(1e-9); }
        let mut s2 = 0.0f32;
        for (j, p) in probs.iter_mut().enumerate() {
            let fl = if j == 0 { 0.12f32 } else { 0.03f32 };
            *p = p.max(fl);
            s2 += *p;
        }
        for p in &mut probs { *p /= s2.max(1e-9); }
        out.push(probs);
    }
    if boards.len() <= 128 && features.len() <= 32 {
        PRIOR_BUFFERS.with(|slot| slot.replace((boards, features)));
    }
    Some(out)
}
