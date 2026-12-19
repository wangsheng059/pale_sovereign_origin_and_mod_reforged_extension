use super::config_and_gates::*;
use super::decide::decide_plan_b_on_state;
use super::triggers::*;
use crate::combat::*;
use crate::enemy_bc;
use crate::ort_eval;
use crate::policy::*;
use crate::search::has_afterstate_scorer;
use crate::state::*;
use std::collections::HashMap;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Instant;

/// Exact structured persistent loss weight (`engine.py:7201`).
#[inline]
pub fn calc_core_dead_rs(b: &FlatBattleState, side: u8) -> (usize, usize, f64, i32, i32, i32, i32, i32) {
    let n_init = b.init_actor_count.min(b.n_actors);
    let mut start_cnt = 0usize;
    let mut alive_cnt = 0usize;
    let mut core_dead = 0.0f64;
    let mut chief_alive = 0i32;
    let mut hp_start = 0i32;
    let mut hp_rem = 0i32;
    let mut vital_start = 0i32;
    let mut vital_rem = 0i32;

    for i in 0..n_init {
        let a = &b.actors[i];
        if a.side != side || a.is_summon() || a.is_lich() || a.non_combatant() {
            continue;
        }
        start_cnt += 1;
        hp_start += a.hp_max.max(0) as i32;
        vital_start += (a.hp_max.max(0) + a.body_arm_max.max(0) + a.head_arm_max.max(0)) as i32;
        if a.alive() {
            alive_cnt += 1;
            hp_rem += a.hp.max(0) as i32;
            vital_rem += (a.hp.max(0) + a.body_arm.max(0) + a.head_arm.max(0)) as i32;
            if a.is_chief() {
                chief_alive = 1;
            }
        } else if a.is_chief() {
            core_dead += 2.0;
        } else if a.is_undead() {
            core_dead += 0.70;
        } else if a.has_shield() {
            core_dead += 1.25;
        } else {
            core_dead += 1.10;
        }
    }
    (start_cnt, alive_cnt, core_dead, chief_alive, hp_start, hp_rem, vital_start, vital_rem)
}

/// Run ONE complete battle strictly in-memory on `FlatBattleState` using the shared Plan B decision engine.
pub fn run_full_battle_rs(
    snap_json: &str,
    seed: u64,
    cfg: &BattleEvalConfig,
) -> Result<BattleEvalResult, String> {
    let t_battle = Instant::now();
    let mut b = parse_snapshot_json(snap_json, seed)?;
    b.gen82_living_tactics = cfg.g82_living_tactics;
    b.g83_tac_mask = cfg.g83_tac_mask;
    b.use_u_pve = cfg.use_u_pve && !b.is_mirror;
    b.max_cands_override = cfg.max_cands;
    b.critical_budget_ms = if cfg.wide_budget {
        cfg.critical_rust_budget_ms.saturating_add(55).min(4000)
    } else if cfg.dynamic_critical_budget && cfg.rust_budget_ms >= 380 {
        cfg.critical_rust_budget_ms.saturating_add(55).min(1000)
    } else {
        0
    };

    let is_planb = cfg.arm.eq_ignore_ascii_case("planb") || cfg.arm.to_ascii_lowercase().starts_with("planb");
    let ranker_ready = is_planb && has_afterstate_scorer() && ort_eval::has_afterstate_model();
    let e_mode = EnemyRegimeMode::from_str_opt(&cfg.enemy_regime);
    let ebc_snap = if !b.is_mirror && matches!(e_mode, EnemyRegimeMode::Ebc | EnemyRegimeMode::EbcPure) {
        enemy_bc::get_outer_or_default_ebc_snapshot()
    } else {
        None
    };
    let ebc_ref = ebc_snap.as_ref().map(|(m, t, p)| (m.as_ref(), *t, *p));

    let mut active_regime: usize = 0;
    let mut macro_r1_done = false;
    let mut macro_r2_done = false;
    let mut r1_had_undisc = false;
    let mut squad_round: u16 = 0;

    let _soft_guard = cfg.soft_guardrails.map(crate::policy::SoftGuardrailsGuard::set);
    let mut seg_state: HashMap<(u16, usize, u8, u8), (u8, i16, i16, u8, u64, u32)> = HashMap::new();
    let mut nodes: usize = 0;
    let mut fast_screen_skips: usize = 0;
    let mut macro_switches: usize = 0;
    let mut overrides: usize = 0;
    let mut consensus_top1_count: usize = 0;
    let mut critical_ext: usize = 0;
    let mut atomic_fallbacks: usize = 0;
    let mut second_action_searches: usize = 0;
    let mut max_depth: u8 = 0;
    let mut latencies_ms: Vec<f64> = Vec::with_capacity(128);
    let mut sims_per_node: Vec<u32> = Vec::with_capacity(128);

    while b.round < cfg.max_rounds {
        let (ended, _) = is_battle_over(&b);
        if ended {
            break;
        }
        if b.tq_head >= b.tq_tail {
            start_new_round(&mut b);
            refresh_public_focus_blackboard(&mut b);
            continue;
        }
        while let Some(u16_id) = b.pop_tq() {
            let (ended, _) = is_battle_over(&b);
            if ended {
                break;
            }
            let uid = u16_id as usize;
            if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
                continue;
            }
            if b.actors[uid].wait_spent == 0 {
                if !on_actor_turn_start(&mut b, uid) {
                    continue;
                }
            }
            b.active_uid = uid as i16;
            let is_enemy = b.actors[uid].side == 1;
            let mut safety = 0;
            let mut did_wait = false;

            while b.actors[uid].alive()
                && b.actors[uid].is_turn_done == 0
                && b.actors[uid].can_continue_turn()
                && safety < 10
            {
                safety += 1;
                let (e2, _) = is_battle_over(&b);
                if e2 {
                    break;
                }
                let step_res: u8 = if is_enemy {
                    match e_mode {
                        EnemyRegimeMode::Ebc => {
                            if let Some((ebc, ebc_temp, ebc_aggro_prob)) = ebc_ref {
                                enemy_bc::step_enemy_bc_mixed(&mut b, uid, ebc, ebc_temp, ebc_aggro_prob)
                            } else {
                                step_actor_regime(&mut b, uid, REGIME_ENEMY_AGGRO)
                            }
                        }
                        EnemyRegimeMode::EbcPure => {
                            if let Some((ebc, ebc_temp, _)) = ebc_ref {
                                enemy_bc::step_enemy_bc_mixed(&mut b, uid, ebc, ebc_temp, 0.0)
                            } else {
                                step_actor_regime(&mut b, uid, REGIME_ENEMY_AGGRO)
                            }
                        }
                        EnemyRegimeMode::Aggro => step_actor_regime(&mut b, uid, REGIME_ENEMY_AGGRO),
                        EnemyRegimeMode::Default => step_actor_regime(&mut b, uid, REGIME_DEFAULT),
                    }
                } else if !is_planb {
                    step_actor_regime(&mut b, uid, 0)
                } else {
                    // Tier 1: R1 (+ R2 fog reveal) Macro Regime Search
                    if cfg.enable_macro_regime && !b.actors[uid].is_summon() {
                        let do_macro = if b.round == 1 && !macro_r1_done {
                            macro_r1_done = true;
                            r1_had_undisc = has_undiscovered_enemy_rs(&b, 0);
                            true
                        } else if b.round == 2 && r1_had_undisc && !macro_r2_done {
                            macro_r2_done = true;
                            true
                        } else {
                            false
                        };
                        if do_macro {
                            let rem_q = b.tq_tail.saturating_sub(b.tq_head);
                            let m_seed = decision_seed_mix(seed, b.round, uid, b.actors[uid].ap, rem_q, 0xA1A1_8501);
                            let m_cfg = PlanBDecisionConfig {
                                budget_ms: cfg.rust_budget_ms,
                                max_sims: cfg.max_sims,
                                n_beliefs: cfg.n_beliefs,
                                mode_macro: true,
                                fallback_regime: active_regime,
                                rng_seed: m_seed,
                                pure_plan_b_mode: false,
                                tie_eps: cfg.tie_eps,
                                accept_margin: 8.0,
                                non_pale_macro_mode: cfg.non_pale_macro_mode.clone(),
                                leaf_mode: 0,
                                leaf_blend_w: 0.0,
                                leaf_horizon: 1,
                                puct_max_depth: 6,
                                use_internal_nn_priors: true,
                                enable_enemy_min_nodes: true,
                                enemy_aggro_mode: cfg.search_enemy_aggro_mode,
                                mentor_k_mult: cfg.mentor_k_mult,
                                ranker_ready,
                                scale_dynamic_budget: false,
                                is_crisis_override: false,
                                enable_fast_screen: false,
                                fast_screen_p0: cfg.fast_screen_p0,
                                fast_screen_p2_max: cfg.fast_screen_p2_max,
                                fast_screen_v_win: cfg.fast_screen_v_win,
                                gate_mode: cfg.gate_mode.clone(),
                                eb_z: cfg.eb_z,
                                eb_min_adv: cfg.eb_min_adv,
                                s2_brake_slot: cfg.s2_brake_slot,
                                s2_halving: cfg.s2_halving,
                                s2_contact_coverage: cfg.s2_contact_coverage,
                                s2_sym_crn: cfg.s2_sym_crn,
                                s2_var_ucb: cfg.s2_var_ucb,
                                core_tiebreak: cfg.core_tiebreak,
                                phase_eb: cfg.phase_eb,
                                wide_budget: false,
                                capture_4table: false,
                                expected_afterstate: cfg.expected_afterstate,
                            };
                            let m_dec = decide_plan_b_on_state(&b, uid, &m_cfg);
                            if m_dec.total_sims > 0 {
                                latencies_ms.push(m_dec.elapsed_ms);
                                sims_per_node.push(m_dec.total_sims);
                            }
                            if m_dec.switched {
                                active_regime = m_dec.regime_idx;
                                macro_switches += 1;
                            }
                        }
                    }

                    // Tier 2: High-leverage Atomic Multi-Unit PUCT Tree Search
                    let (do_atomic, is_crisis) = is_atomic_puct_trigger_rs(&b, uid, cfg, &seg_state);
                    if !do_atomic {
                        step_actor_regime(&mut b, uid, active_regime as u8)
                    } else {
                        let a_snap = b.actors[uid];
                        let skey = (b.round, uid, a_snap.wait_spent, a_snap.berserk_spent);
                        let new_cnt = seg_state.get(&skey).map(|x| x.0 + 1).unwrap_or(1);
                        if new_cnt >= 2 {
                            second_action_searches += 1;
                        }
                        seg_state.insert(
                            skey,
                            (new_cnt, a_snap.ap, a_snap.tile, a_snap.quick_hands_spent, a_snap.effects, a_snap.flags),
                        );

                        if b.round != squad_round {
                            squad_round = b.round;
                            b.squad_focus_uid = -1;
                            b.squad_line_anchor = 0;
                        }

                        nodes += 1;
                        let is_pale_co = is_pale_company_rs(&b, 0);
                        let eff_margin = if is_pale_co {
                            cfg.pale_accept_margin
                        } else {
                            cfg.atomic_accept_margin
                        };
                        let rem_q = b.tq_tail.saturating_sub(b.tq_head);
                        let d_seed = decision_seed_mix(seed, b.round, uid, a_snap.ap, rem_q, 0xB2B2_8502);
                        let d_cfg = PlanBDecisionConfig {
                            budget_ms: cfg.rust_budget_ms,
                            max_sims: cfg.max_sims,
                            n_beliefs: cfg.n_beliefs,
                            mode_macro: false,
                            fallback_regime: active_regime,
                            rng_seed: d_seed,
                            pure_plan_b_mode: cfg.pure_plan_b_mode,
                            tie_eps: cfg.tie_eps,
                            accept_margin: eff_margin,
                            non_pale_macro_mode: cfg.non_pale_macro_mode.clone(),
                            leaf_mode: cfg.leaf_mode,
                            leaf_blend_w: cfg.leaf_blend_w,
                            leaf_horizon: cfg.leaf_horizon,
                            puct_max_depth: cfg.puct_max_depth,
                            use_internal_nn_priors: true,
                            enable_enemy_min_nodes: true,
                            enemy_aggro_mode: cfg.search_enemy_aggro_mode,
                            mentor_k_mult: cfg.mentor_k_mult,
                            ranker_ready,
                            scale_dynamic_budget: cfg.scale_dynamic_budget,
                            is_crisis_override: is_crisis,
                            enable_fast_screen: cfg.enable_fast_screen,
                            fast_screen_p0: cfg.fast_screen_p0,
                            fast_screen_p2_max: cfg.fast_screen_p2_max,
                            fast_screen_v_win: cfg.fast_screen_v_win,
                            gate_mode: cfg.gate_mode.clone(),
                            eb_z: cfg.eb_z,
                            eb_min_adv: cfg.eb_min_adv,
                            s2_brake_slot: cfg.s2_brake_slot,
                            s2_halving: cfg.s2_halving,
                            s2_contact_coverage: cfg.s2_contact_coverage,
                            s2_sym_crn: cfg.s2_sym_crn,
                            s2_var_ucb: cfg.s2_var_ucb,
                            core_tiebreak: cfg.core_tiebreak,
                            phase_eb: cfg.phase_eb,
                            wide_budget: cfg.wide_budget,
                            capture_4table: false,
                            expected_afterstate: cfg.expected_afterstate,
                        };
                        let dec = decide_plan_b_on_state(&b, uid, &d_cfg);
                        if dec.fast_screened {
                            fast_screen_skips += 1;
                        }
                        if dec.consensus_top1 {
                            consensus_top1_count += 1;
                        }
                        latencies_ms.push(dec.elapsed_ms);
                        sims_per_node.push(dec.total_sims);
                        max_depth = max_depth.max(dec.max_depth_reached);
                        if dec.critical_ext {
                            critical_ext += 1;
                        }

                        // Update same-round Squad Coherence blackboard (1:1 with `plan_b_server.rs`)
                        if dec.best_cand.target_uid >= 0
                            && (dec.best_cand.target_uid as usize) < b.n_actors
                            && b.actors[dec.best_cand.target_uid as usize].side == 1
                        {
                            b.squad_focus_uid = dec.best_cand.target_uid;
                        }
                        if dec.best_cand.dest_tile >= 0
                            && (dec.best_cand.dest_tile as usize) < b.map.n_tiles
                            && matches!(dec.best_cand.kind, 15 | 16 | 46 | 47 | 48 | 55 | 56)
                        {
                            b.squad_line_anchor = b.map.pos_x[dec.best_cand.dest_tile as usize].clamp(-127, 127) as i8;
                        }

                        if dec.override_active && dec.best_cand.kind != 0 {
                            overrides += 1;
                            let prev_ap = b.actors[uid].ap;
                            let prev_tile = b.actors[uid].tile;
                            let prev_used = b.actors[uid].used_skill;
                            let r_exec = execute_candidate_rs(&mut b, uid, &dec.best_cand, active_regime as u8);
                            if r_exec == 0
                                && b.actors[uid].ap == prev_ap
                                && b.actors[uid].tile == prev_tile
                                && b.actors[uid].used_skill == prev_used
                            {
                                atomic_fallbacks += 1;
                            }
                            r_exec
                        } else {
                            step_actor_regime(&mut b, uid, active_regime as u8)
                        }
                    }
                };

                match step_res {
                    2 => {
                        wait_actor_turn(&mut b, uid);
                        did_wait = true;
                        break;
                    }
                    0 => {
                        b.actors[uid].is_turn_done = 1;
                        break;
                    }
                    _ => {}
                }
            }

            if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                b.actors[uid].is_turn_done = 1;
            }
            if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(&mut b, uid);
            }
            b.active_uid = -1;
        }
    }

    let (ended, winner) = is_battle_over(&b);
    let timed_out = if ended { 0 } else { 1 };
    let nat_win = if ended && winner == 0 { 1 } else { 0 };
    let nat_loss = if ended && winner == 1 { 1 } else { 0 };
    let draw = if ended && winner == 2 { 1 } else { 0 };

    let (p_start, p_alive, core_dead, chief_alive, p_hp_s, p_hp_r, p_vit_s, p_vit_r) =
        calc_core_dead_rs(&b, 0);
    let (e_start, e_alive, e_core_dead, _, e_hp_s, e_hp_r, e_vit_s, e_vit_r) =
        calc_core_dead_rs(&b, 1);

    let (won, legacy_won) = if nat_win == 1 {
        (1.0, 1.0)
    } else if nat_loss == 1 {
        (0.0, 0.0)
    } else if draw == 1 {
        if b.is_mirror { (0.5, 0.5) } else { (0.0, 0.0) }
    } else if b.is_mirror {
        let lw = if p_vit_r > e_vit_r {
            1.0
        } else if p_vit_r < e_vit_r {
            0.0
        } else {
            0.5
        };
        (0.5, lw)
    } else {
        (0.0, 0.0)
    };

    Ok(BattleEvalResult {
        won,
        legacy_won,
        nat_win,
        nat_loss,
        draw,
        timed_out,
        rounds: b.round,
        win_rounds: if nat_win == 1 { Some(b.round) } else { None },
        p_init_start: p_start,
        e_init_start: e_start,
        p_alive,
        p_dead: p_start.saturating_sub(p_alive),
        core_dead,
        e_core_dead,
        chief_alive,
        p_hp_frac: (p_hp_r as f64) / (p_hp_s.max(1) as f64),
        e_hp_frac: (e_hp_r as f64) / (e_hp_s.max(1) as f64),
        p_vital_frac: (p_vit_r as f64) / (p_vit_s.max(1) as f64),
        e_vital_frac: (e_vit_r as f64) / (e_vit_s.max(1) as f64),
        e_alive,
        e_killed: e_start.saturating_sub(e_alive),
        nodes,
        fast_screen_skips,
        macro_switches,
        overrides,
        consensus_top1_count,
        critical_ext,
        atomic_fallbacks,
        second_action_searches,
        max_depth,
        wall_sec: t_battle.elapsed().as_secs_f64(),
        latencies_ms,
        sims_per_node,
    })
}

/// Gen 86 5× Concurrent Multi-Battle Evaluation Engine (`eval_battles_batch_rs`):
/// Runs `n_workers` battles simultaneously on 8 MB-stack OS threads while coalescing all RTX 4090 GPU
/// evaluations locklessly into `GpuBatcher` (`B=64/128`), achieving ~4–5× wall-clock speedup with
/// zero fixed-sim divergence!
pub fn eval_battles_batch_rs(
    snap_jsons: &[String],
    seeds: &[u64],
    cfg: &BattleEvalConfig,
    n_workers: usize,
) -> Result<Vec<BattleEvalResult>, String> {
    let n = snap_jsons.len();
    if n != seeds.len() {
        return Err(format!(
            "eval_battles_batch_rs length mismatch: {} snaps vs {} seeds",
            n,
            seeds.len()
        ));
    }
    if n == 0 {
        return Ok(Vec::new());
    }
    let nw = n_workers.clamp(1, 16).min(n);
    if nw <= 1 {
        let snaps_owned = snap_jsons.to_vec();
        let seeds_owned = seeds.to_vec();
        let cfg_owned = cfg.clone();
        let h = std::thread::Builder::new()
            .name("g88_eval_serial".to_string())
            .stack_size(16 * 1024 * 1024)
            .spawn(move || -> Result<Vec<BattleEvalResult>, String> {
                let mut out = Vec::with_capacity(snaps_owned.len());
                for i in 0..snaps_owned.len() {
                    out.push(run_full_battle_rs(&snaps_owned[i], seeds_owned[i], &cfg_owned)?);
                }
                Ok(out)
            })
            .map_err(|e| format!("spawn g88_eval_serial failed: {e}"))?;
        return h.join().map_err(|_| "g88_eval_serial panicked".to_string())?;
    }

    let _batch_guard = ConcurrentBatchGuard::new(true);
    let next_idx = Arc::new(AtomicUsize::new(0));
    let results: Arc<Mutex<Vec<Option<Result<BattleEvalResult, String>>>>> =
        Arc::new(Mutex::new((0..n).map(|_| None).collect()));
    let snaps_arc = Arc::new(snap_jsons.to_vec());
    let seeds_arc = Arc::new(seeds.to_vec());
    let cfg_arc = Arc::new(cfg.clone());

    let mut handles = Vec::with_capacity(nw);
    for wi in 0..nw {
        let q = Arc::clone(&next_idx);
        let res_m = Arc::clone(&results);
        let sa = Arc::clone(&snaps_arc);
        let sda = Arc::clone(&seeds_arc);
        let ca = Arc::clone(&cfg_arc);
        let h = std::thread::Builder::new()
            .name(format!("g86_eval_w{wi}"))
            .stack_size(16 * 1024 * 1024)
            .spawn(move || loop {
                let idx = q.fetch_add(1, Ordering::Relaxed);
                if idx >= sa.len() {
                    break;
                }
                let r = run_full_battle_rs(&sa[idx], sda[idx], &ca);
                let mut g = res_m.lock().expect("eval_battles_batch_rs results lock poisoned");
                g[idx] = Some(r);
            })
            .map_err(|e| format!("spawn g86_eval worker failed: {e}"))?;
        handles.push(h);
    }
    for h in handles {
        h.join().map_err(|_| "g86_eval worker panicked".to_string())?;
    }

    let mut g = results.lock().map_err(|_| "results lock poisoned".to_string())?;
    let mut out = Vec::with_capacity(n);
    for (idx, slot) in g.drain(..).enumerate() {
        match slot {
            Some(Ok(r)) => out.push(r),
            Some(Err(e)) => return Err(format!("battle[{idx}] failed: {e}")),
            None => return Err(format!("battle[{idx}] missing result")),
        }
    }
    Ok(out)
}

/// RAII guard restoring `ort_eval::ACTIVE_AFTERSTATE_SLOT` cleanly even on panic/early-return.
pub(super) struct ModelSlotGuard {
    prev: u8,
}

impl ModelSlotGuard {
    pub(super) fn new(slot: u8) -> Self {
        Self {
            prev: ort_eval::set_active_afterstate_slot(slot),
        }
    }
}

impl Drop for ModelSlotGuard {
    fn drop(&mut self) {
        let _ = ort_eval::set_active_afterstate_slot(self.prev);
    }
}

/// Pure-Rust single-GPU-process Head-to-Head Home+Away Fair Mirror evaluator (`run_head_to_head_mirror_rs`).
/// - Side 0 uses slot `0` (if `home_is_slot0`) or slot `1` (otherwise) with its exact `BattleEvalConfig`.
/// - Side 1 flips perspective (`b.flip_perspective()`), switches to the opposing slot & config, enforces
///   strict Side-1 Fog-of-War, executes in-place, and flips perspective back cleanly.
/// - Result fields (`won`, `nat_win`, `p_alive`, `core_dead`, etc.) are always reported from **Side 0's** perspective!
pub fn run_head_to_head_mirror_rs(
    snap_json: &str,
    seed: u64,
    cfg_slot0: &BattleEvalConfig,
    cfg_slot1: &BattleEvalConfig,
    home_is_slot0: bool,
) -> Result<BattleEvalResult, String> {
    let _reset_guard = ModelSlotGuard::new(0);
    let t_battle = Instant::now();
    let mut b = parse_snapshot_json(snap_json, seed)?;
    b.is_mirror = true;
    b.gen82_living_tactics = true;
    b.g83_tac_mask = 0;
    b.use_u_pve = false;

    let side_slots: [u8; 2] = if home_is_slot0 { [0, 1] } else { [1, 0] };
    let side_cfgs: [&BattleEvalConfig; 2] = if home_is_slot0 {
        [cfg_slot0, cfg_slot1]
    } else {
        [cfg_slot1, cfg_slot0]
    };

    struct SideRuntime {
        active_regime: usize,
        squad_round: u16,
        squad_focus_uid: i16,
        squad_line_anchor: i8,
        seg_state: HashMap<(u16, usize, u8, u8), (u8, i16, i16, u8, u64, u32)>,
    }
    let mut side_rt = [
        SideRuntime {
            active_regime: 0,
            squad_round: 0,
            squad_focus_uid: -1,
            squad_line_anchor: 0,
            seg_state: HashMap::new(),
        },
        SideRuntime {
            active_regime: 0,
            squad_round: 0,
            squad_focus_uid: -1,
            squad_line_anchor: 0,
            seg_state: HashMap::new(),
        },
    ];

    let max_rounds = cfg_slot0.max_rounds.max(cfg_slot1.max_rounds).max(1);
    let mut nodes: usize = 0;
    let mut fast_screen_skips: usize = 0;
    let mut overrides: usize = 0;
    let mut atomic_fallbacks: usize = 0;
    let mut second_action_searches: usize = 0;
    let mut max_depth: u8 = 0;
    let mut latencies_ms: Vec<f64> = Vec::with_capacity(128);
    let mut sims_per_node: Vec<u32> = Vec::with_capacity(128);

    while b.round < max_rounds {
        let (ended, _) = is_battle_over(&b);
        if ended {
            break;
        }
        if b.tq_head >= b.tq_tail {
            start_new_round(&mut b);
            refresh_public_focus_blackboard(&mut b);
            continue;
        }
        while let Some(u16_id) = b.pop_tq() {
            let (ended, _) = is_battle_over(&b);
            if ended {
                break;
            }
            let uid = u16_id as usize;
            if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
                continue;
            }
            if b.actors[uid].wait_spent == 0 {
                if !on_actor_turn_start(&mut b, uid) {
                    continue;
                }
            }
            b.active_uid = uid as i16;
            let acting_side = (b.actors[uid].side as usize).min(1);
            let cfg = side_cfgs[acting_side];
            let slot = side_slots[acting_side];
            let is_planb = cfg.arm.eq_ignore_ascii_case("planb") || cfg.arm.to_ascii_lowercase().starts_with("planb");

            // Flip perspective temporarily if Side 1 is acting so `decide_plan_b_on_state` sees actor as Side 0.
            let flipped = acting_side == 1;
            if flipped {
                b.flip_perspective();
            }
            b.max_cands_override = cfg.max_cands;
            let _slot_guard = ModelSlotGuard::new(slot);
            let ranker_ready = is_planb && has_afterstate_scorer() && ort_eval::has_afterstate_model();

            let mut safety = 0;
            let mut did_wait = false;
            while b.actors[uid].alive()
                && b.actors[uid].is_turn_done == 0
                && b.actors[uid].can_continue_turn()
                && safety < 10
            {
                safety += 1;
                let (e2, _) = is_battle_over(&b);
                if e2 {
                    break;
                }
                let rt = &mut side_rt[acting_side];
                if b.round != rt.squad_round {
                    rt.squad_round = b.round;
                    rt.squad_focus_uid = -1;
                    rt.squad_line_anchor = 0;
                }
                b.squad_focus_uid = rt.squad_focus_uid;
                b.squad_line_anchor = rt.squad_line_anchor;

                let step_res: u8 = if !is_planb {
                    step_actor_regime(&mut b, uid, rt.active_regime as u8)
                } else {
                    let (do_atomic, is_crisis) = is_atomic_puct_trigger_rs(&b, uid, cfg, &rt.seg_state);
                    if !do_atomic {
                        step_actor_regime(&mut b, uid, rt.active_regime as u8)
                    } else {
                        let a_snap = b.actors[uid];
                        let skey = (b.round, uid, a_snap.wait_spent, a_snap.berserk_spent);
                        let new_cnt = rt.seg_state.get(&skey).map(|x| x.0 + 1).unwrap_or(1);
                        if acting_side == 0 && new_cnt >= 2 {
                            second_action_searches += 1;
                        }
                        rt.seg_state.insert(
                            skey,
                            (new_cnt, a_snap.ap, a_snap.tile, a_snap.quick_hands_spent, a_snap.effects, a_snap.flags),
                        );

                        let is_pale_co = is_pale_company_rs(&b, 0);
                        let eff_margin = if is_pale_co { cfg.pale_accept_margin } else { cfg.atomic_accept_margin };
                        let rem_q = b.tq_tail.saturating_sub(b.tq_head);
                        let d_seed = decision_seed_mix(
                            seed ^ ((acting_side as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)),
                            b.round,
                            uid,
                            a_snap.ap,
                            rem_q,
                            0xC3C3_8603,
                        );
                        let d_cfg = PlanBDecisionConfig {
                            budget_ms: cfg.rust_budget_ms,
                            max_sims: cfg.max_sims,
                            n_beliefs: cfg.n_beliefs,
                            mode_macro: false,
                            fallback_regime: rt.active_regime,
                            rng_seed: d_seed,
                            pure_plan_b_mode: cfg.pure_plan_b_mode,
                            tie_eps: cfg.tie_eps,
                            accept_margin: eff_margin,
                            non_pale_macro_mode: "off".to_string(),
                            leaf_mode: cfg.leaf_mode,
                            leaf_blend_w: cfg.leaf_blend_w,
                            leaf_horizon: cfg.leaf_horizon,
                            puct_max_depth: cfg.puct_max_depth,
                            use_internal_nn_priors: true,
                            enable_enemy_min_nodes: true,
                            enemy_aggro_mode: 0,
                            mentor_k_mult: cfg.mentor_k_mult,
                            ranker_ready,
                            scale_dynamic_budget: cfg.scale_dynamic_budget,
                            is_crisis_override: is_crisis,
                            enable_fast_screen: cfg.enable_fast_screen,
                            fast_screen_p0: cfg.fast_screen_p0,
                            fast_screen_p2_max: cfg.fast_screen_p2_max,
                            fast_screen_v_win: cfg.fast_screen_v_win,
                            gate_mode: cfg.gate_mode.clone(),
                            eb_z: cfg.eb_z,
                            eb_min_adv: cfg.eb_min_adv,
                            s2_brake_slot: cfg.s2_brake_slot,
                            s2_halving: cfg.s2_halving,
                            s2_contact_coverage: cfg.s2_contact_coverage,
                            s2_sym_crn: cfg.s2_sym_crn,
                            s2_var_ucb: cfg.s2_var_ucb,
                            core_tiebreak: cfg.core_tiebreak,
                            phase_eb: cfg.phase_eb,
                            wide_budget: cfg.wide_budget,
                            capture_4table: false,
                            expected_afterstate: cfg.expected_afterstate,
                        };
                        let dec = decide_plan_b_on_state(&b, uid, &d_cfg);
                        if acting_side == 0 {
                            nodes += 1;
                            if dec.fast_screened {
                                fast_screen_skips += 1;
                            }
                            latencies_ms.push(dec.elapsed_ms);
                            sims_per_node.push(dec.total_sims);
                            max_depth = max_depth.max(dec.max_depth_reached);
                        }
                        if dec.best_cand.target_uid >= 0
                            && (dec.best_cand.target_uid as usize) < b.n_actors
                            && b.actors[dec.best_cand.target_uid as usize].side == 1
                        {
                            rt.squad_focus_uid = dec.best_cand.target_uid;
                        }
                        if dec.best_cand.dest_tile >= 0
                            && (dec.best_cand.dest_tile as usize) < b.map.n_tiles
                            && matches!(dec.best_cand.kind, 15 | 16 | 46 | 47 | 48 | 55 | 56)
                        {
                            rt.squad_line_anchor = b.map.pos_x[dec.best_cand.dest_tile as usize].clamp(-127, 127) as i8;
                        }
                        if dec.override_active && dec.best_cand.kind != 0 {
                            if acting_side == 0 {
                                overrides += 1;
                            }
                            let prev_ap = b.actors[uid].ap;
                            let prev_tile = b.actors[uid].tile;
                            let prev_used = b.actors[uid].used_skill;
                            let r_exec = execute_candidate_rs(&mut b, uid, &dec.best_cand, rt.active_regime as u8);
                            if acting_side == 0
                                && r_exec == 0
                                && b.actors[uid].ap == prev_ap
                                && b.actors[uid].tile == prev_tile
                                && b.actors[uid].used_skill == prev_used
                            {
                                atomic_fallbacks += 1;
                            }
                            r_exec
                        } else {
                            step_actor_regime(&mut b, uid, rt.active_regime as u8)
                        }
                    }
                };
                match step_res {
                    2 => {
                        wait_actor_turn(&mut b, uid);
                        did_wait = true;
                        break;
                    }
                    0 => {
                        b.actors[uid].is_turn_done = 1;
                        break;
                    }
                    _ => {}
                }
            }
            if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                b.actors[uid].is_turn_done = 1;
            }
            if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(&mut b, uid);
            }
            b.active_uid = -1;
            drop(_slot_guard);
            if flipped {
                b.flip_perspective();
            }
        }
    }

    let (ended, winner) = is_battle_over(&b);
    let timed_out = if ended { 0 } else { 1 };
    let nat_win = if ended && winner == 0 { 1 } else { 0 };
    let nat_loss = if ended && winner == 1 { 1 } else { 0 };
    let draw = if ended && winner == 2 { 1 } else { 0 };

    let (p_start, p_alive, core_dead, chief_alive, p_hp_s, p_hp_r, p_vit_s, p_vit_r) = calc_core_dead_rs(&b, 0);
    let (e_start, e_alive, e_core_dead, _, e_hp_s, e_hp_r, e_vit_s, e_vit_r) = calc_core_dead_rs(&b, 1);
    let (won, legacy_won) = if nat_win == 1 {
        (1.0, 1.0)
    } else if nat_loss == 1 {
        (0.0, 0.0)
    } else if draw == 1 {
        (0.5, 0.5)
    } else {
        let lw = if p_vit_r > e_vit_r {
            1.0
        } else if p_vit_r < e_vit_r {
            0.0
        } else {
            0.5
        };
        (0.5, lw)
    };

    Ok(BattleEvalResult {
        won,
        legacy_won,
        nat_win,
        nat_loss,
        draw,
        timed_out,
        rounds: b.round,
        win_rounds: if nat_win == 1 { Some(b.round) } else { None },
        p_init_start: p_start,
        e_init_start: e_start,
        p_alive,
        p_dead: p_start.saturating_sub(p_alive),
        core_dead,
        e_core_dead,
        chief_alive,
        p_hp_frac: (p_hp_r as f64) / (p_hp_s.max(1) as f64),
        e_hp_frac: (e_hp_r as f64) / (e_hp_s.max(1) as f64),
        p_vital_frac: (p_vit_r as f64) / (p_vit_s.max(1) as f64),
        e_vital_frac: (e_vit_r as f64) / (e_vit_s.max(1) as f64),
        e_alive,
        e_killed: e_start.saturating_sub(e_alive),
        nodes,
        fast_screen_skips,
        macro_switches: 0,
        overrides,
        consensus_top1_count: 0,
        critical_ext: 0,
        atomic_fallbacks,
        second_action_searches,
        max_depth,
        wall_sec: t_battle.elapsed().as_secs_f64(),
        latencies_ms,
        sims_per_node,
    })
}
