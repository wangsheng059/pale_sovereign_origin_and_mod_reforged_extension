use super::afterstate::{
    batch_eval_afterstate_priors_ort, eval_afterstate_antisym_values,
    eval_afterstate_antisym_values_with_sym, eval_afterstate_single_node_with_view,
    eval_afterstate_values_1b, eval_afterstate_values_and_aux_1b, has_afterstate_scorer,
};
use super::doctrine_router::route_sym_state;
use super::g92_head::active_g92_head_has_value;
use super::board_features::{
    effective_max_cands, extract_public_graph, extract_public_graph_with_cands, F_CAND, F_ENT,
    F_GLOBAL, F_PAIR, INTERNAL_K_CHILD, MAX_NN_CANDS, MAX_NN_ENTITIES, VALUE_SCALE_G82,
};
use super::cand_features::extract_public_value_compact;
use super::compact::{extract_compact_board, CompactBoardState};
use super::config::{
    compute_s2_max_waves_base, compute_stage1_budget_ms, effective_crit_budget_override,
    effective_puct_sim_cap, effective_s2_brake_slot, effective_s2_contact_coverage,
    effective_s2_halving, effective_s2_sym_crn, effective_s2_var_ucb, effective_wide_budget,
    effective_wide_core_high_risk, halve_stage2_contenders, resolve_effective_crit_budget_ms,
    select_stage2_contenders,
};
use crate::combat::*;
use crate::hex::zoc_count_at;
use crate::ort_eval;
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::state::*;
use rayon::prelude::*;
use std::time::Instant;

/// Evaluate all 4 coordinated regimes (`R0..R3`) using synchronized CRN across Rayon threads!
pub fn eval_regimes_crn_parallel(
    state: &FlatBattleState,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
    sample_fog_belief: bool,
) -> [f32; 4] {
    let beliefs: Vec<FlatBattleState> = (0..n_rollouts)
        .map(|ri| {
            let bseed = base_seed ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            state.clone_public_belief(bseed, sample_fog_belief)
        })
        .collect();

    let scores: Vec<f32> = (0..(4 * n_rollouts))
        .into_par_iter()
        .map(|idx| {
            let rg = (idx / n_rollouts) as u8;
            let ri = idx % n_rollouts;
            let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
            let mut b = beliefs[ri].fast_clone(sync_seed);
            let (_, sc, _) = playout_battle(&mut b, rg, REGIME_DEFAULT, max_rounds, sync_seed);
            sc
        })
        .collect();

    let mut out = [0.0f32; 4];
    for rg in 0..4 {
        let mut s = 0.0f32;
        for ri in 0..n_rollouts {
            s += scores[rg * n_rollouts + ri];
        }
        out[rg] = s / (n_rollouts.max(1) as f32);
    }
    out
}

/// Evaluate a slice of atomic candidates at `(state, root_uid)` using synchronized CRN across Rayon threads!
pub fn eval_candidates_crn_parallel(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    fallback_regime: u8,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
    sample_fog_belief: bool,
) -> Vec<f32> {
    let k = cands.len();
    if k == 0 {
        return Vec::new();
    }
    let beliefs: Vec<FlatBattleState> = (0..n_rollouts)
        .map(|ri| {
            let bseed = base_seed ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            state.clone_public_belief(bseed, sample_fog_belief)
        })
        .collect();

    let scores: Vec<f32> = (0..(k * n_rollouts))
        .into_par_iter()
        .map(|idx| {
            let ci = idx / n_rollouts;
            let ri = idx % n_rollouts;
            let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
            let mut b = beliefs[ri].fast_clone(sync_seed);
            if root_uid < b.n_actors && b.actors[root_uid].alive() {
                let c = &cands[ci];
                let res = execute_candidate_rs(&mut b, root_uid, c, fallback_regime);
                if res == 2 {
                    wait_actor_turn(&mut b, root_uid);
                } else if res == 0 {
                    b.actors[root_uid].is_turn_done = 1;
                    on_actor_turn_end(&mut b, root_uid);
                } else {
                    // Finish remaining AP of root_uid's turn under fallback_regime
                    let mut safety = 0;
                    let mut did_wait = false;
                    while b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 && b.actors[root_uid].can_continue_turn() && safety < 8 {
                        safety += 1;
                        match step_actor_regime(&mut b, root_uid, fallback_regime) {
                            2 => { wait_actor_turn(&mut b, root_uid); did_wait = true; break; }
                            0 => { b.actors[root_uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if !did_wait && b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 {
                        b.actors[root_uid].is_turn_done = 1;
                    }
                    if b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done != 0 {
                        on_actor_turn_end(&mut b, root_uid);
                    }
                }
            }
            let (_, sc, _) = playout_battle(&mut b, fallback_regime, REGIME_DEFAULT, max_rounds, sync_seed);
            sc
        })
        .collect();

    let mut out = vec![0.0f32; k];
    for ci in 0..k {
        let mut s = 0.0f32;
        for ri in 0..n_rollouts {
            s += scores[ci * n_rollouts + ri];
        }
        out[ci] = s / (n_rollouts.max(1) as f32);
    }
    out
}

/// Real-Time Multi-Unit Belief-State PUCT IS-MCTS with Paired-CRN LCB gating and strict `<= 300ms` cap!
pub struct ISMCTSResult {
    pub best_idx: usize,
    pub best_cand: CandidateAction,
    pub cands: Vec<CandidateAction>,
    pub cand_q: Vec<f32>,
    pub cand_diff: Vec<f32>,
    pub cand_se: Vec<f32>,
    pub cand_lcb: Vec<f32>,
    pub cand_visits: Vec<u32>,
    /// Stage-2 paired-CRN win-rate delta `mean(win_a - win_0)` per candidate arm.
    pub cand_dwin: Vec<f32>,
    /// Stage-2 paired-CRN weighted core-casualty delta `mean(core_dead_a - core_dead_0)` per candidate arm (`< 0` = fewer casualties than base).
    pub cand_dcd: Vec<f32>,
    /// Standard error of `cand_dcd` per candidate arm.
    pub cand_dcd_se: Vec<f32>,
    pub total_sims: u32,
    pub max_depth_reached: u8,
    pub min_nodes_expanded: u32,
    pub min_counter_activations: u32,
    pub elapsed_ms: f64,
    pub root_priors: Option<Vec<f32>>,
    pub root_v_pre: f32,
    pub root_nn_ms: f64,
    pub critical_ext: bool,
    /// Gen 88 Scheme A: Per-root-arm same-actor same-turn PV next action `(cand, arm_visits, child_total_visits)`.
    pub root_follow_ups: Vec<Option<(CandidateAction, u32, u32)>>,
}

/// Strictly-public, faction-agnostic predicate identifying actively threatening Enemy High-Value Threat (HVT) units
/// that warrant adversarial Min-node branching (Champions, Assassins/Desert Devils, Necromancers,
/// Goblin Shamans, heavy 2H elites >=75 dmg, Unholds/Lindwurms/Schrats within strike/spell threat range).
#[inline]
pub fn is_enemy_min_hvt_in_state(b: &FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive() || a.non_combatant() || a.is_summon() || a.is_stunned() || a.morale == MORALE_FLEEING {
        return false;
    }
    let is_caster = (a.flags & FL_HVT_CASTER) != 0;
    let is_ghost = (a.flags2 & (FL2_PALE_GHOST | FL2_IS_ENEMY_GHOST)) != 0;
    let is_hvt = is_caster
        || is_ghost
        || (a.effects & (EFF_CHAMPION | EFF_UNHOLD_RACIAL)) != 0
        || (a.flags & FL_HVT_ELITE) != 0
        || (a.is_2h() && !a.is_ranged() && a.dmg_max >= 75);
    if !is_hvt {
        return false;
    }
    let max_threat_r = if is_caster { 8 } else if is_ghost { 6 } else { (a.pri_max_r as i32) + 3 };
    for i in 0..b.n_actors {
        let al = &b.actors[i];
        if al.alive() && !al.non_combatant() && al.side != a.side {
            if b.map.tile_dist(a.tile, al.tile) <= max_threat_r {
                return true;
            }
        }
    }
    false
}

/// Arena-indexed adversarial PUCT tree node for 2-6 ply multi-unit search with variance tracking (`q_sq`).
/// Supports both Side-0 Max nodes (`is_min_node == false`) and Side-1 Enemy HVT Min nodes (`is_min_node == true`).
pub(super) struct PuctNode {
    pub(super) actor_uid: usize,
    activation: Option<(u16, u8)>,
    pub(super) is_min_node: bool,
    pub(super) cands: Vec<CandidateAction>,
    pub(super) priors: Vec<f32>,
    pub(super) q_sum: Vec<f64>,
    pub(super) q_sq: Vec<f64>,
    pub(super) visits: Vec<u32>,
    pub(super) children: Vec<Option<usize>>,
    pub(super) total_visits: u32,
}

impl PuctNode {
    fn at(mut self, board: &FlatBattleState) -> Self {
        self.activation = Some((board.round, board.actors[self.actor_uid].wait_spent));
        self
    }

    fn matches_activation(&self, board: &FlatBattleState, uid: usize, enemy: bool) -> bool {
        self.actor_uid == uid && self.is_min_node == enemy &&
            self.activation.is_none_or(|slot| slot == (board.round, board.actors[uid].wait_spent))
    }

    pub(super) fn new(actor_uid: usize, cands: Vec<CandidateAction>, priors_opt: Option<&[f32]>) -> Self {
        Self::new_with_side(actor_uid, cands, priors_opt, false)
    }

    pub(super) fn new_with_side(actor_uid: usize, cands: Vec<CandidateAction>, priors_opt: Option<&[f32]>, is_min_node: bool) -> Self {
        let k = cands.len().max(1);
        let priors: Vec<f32> = match priors_opt {
            Some(p) if !p.is_empty() => {
                let mut v = Vec::with_capacity(k);
                let mut s = 0.0f32;
                for i in 0..k {
                    let pv = if i < p.len() {
                        p[i].max(0.02)
                    } else {
                        ((cands[i].prio_q as f32 - 60.0).max(5.0) / 100.0).clamp(0.05, 0.35)
                    };
                    v.push(pv);
                    s += pv;
                }
                for x in &mut v { *x /= s.max(1e-6); }
                v
            }
            _ => {
                let mut v = Vec::with_capacity(k);
                let mut s = 0.0f32;
                for c in &cands {
                    let w = if c.kind == 0 { 1.35 } else { ((c.prio_q as f32 - 55.0).max(10.0) / 40.0).clamp(0.25, 1.50) };
                    v.push(w);
                    s += w;
                }
                for x in &mut v { *x /= s.max(1e-6); }
                v
            }
        };
        Self {
            actor_uid,
            activation: None,
            is_min_node,
            cands,
            priors,
            q_sum: vec![0.0; k],
            q_sq: vec![0.0; k],
            visits: vec![0; k],
            children: vec![None; k],
            total_visits: 0,
        }
    }

    #[inline]
    pub(super) fn select_puct(&self, c_puct: f64) -> usize {
        let k = self.cands.len();
        if self.total_visits == 0 {
            let mut best_i = 0usize;
            let mut best_p = self.priors[0];
            for i in 1..k {
                if self.priors[i] > best_p {
                    best_p = self.priors[i];
                    best_i = i;
                }
            }
            return best_i;
        }
        // AlphaZero First Play Urgency (FPU): Max maximizes Q+U (FPU = parent_q - 14); Min minimizes Q-U (FPU = parent_q + 10).
        let mut tot_q = 0.0f64;
        for i in 0..k {
            tot_q += self.q_sum[i];
        }
        let parent_q = tot_q / (self.total_visits as f64);
        let sqrt_n = (self.total_visits as f64).sqrt();
        if self.is_min_node {
            let fpu_q = parent_q + 10.0;
            let mut best_i = 0usize;
            let mut best_l = f64::INFINITY;
            for i in 0..k {
                let q = if self.visits[i] > 0 {
                    self.q_sum[i] / (self.visits[i] as f64)
                } else {
                    fpu_q
                };
                let u = c_puct * (self.priors[i] as f64) * sqrt_n / (1.0 + self.visits[i] as f64);
                let sc = q - u;
                if sc < best_l {
                    best_l = sc;
                    best_i = i;
                }
            }
            best_i
        } else {
            let fpu_q = parent_q - 14.0;
            let mut best_i = 0usize;
            let mut best_u = f64::NEG_INFINITY;
            for i in 0..k {
                let q = if self.visits[i] > 0 {
                    self.q_sum[i] / (self.visits[i] as f64)
                } else {
                    fpu_q
                };
                let u = c_puct * (self.priors[i] as f64) * sqrt_n / (1.0 + self.visits[i] as f64);
                let sc = q + u;
                if sc > best_u {
                    best_u = sc;
                    best_i = i;
                }
            }
            best_i
        }
    }

    /// Statistically-gated pure exploit selector for Stage 2 Paired-CRN verification!
    /// - Max node: deviates from internal `arm 0` only when `(mi - m0) - 1.25 * comb_se >= 8.0` (`visits >= 8`).
    /// - Min node (Enemy HVT): chooses worst-case lethal counter-action when `(m0 - mi) - 1.10 * comb_se >= 10.0` (`visits >= 3`).
    #[inline]
    pub(super) fn select_exploit(&self) -> usize {
        let k = self.cands.len();
        let min_tot = if self.is_min_node { 6 } else { 12 };
        let min_n0 = if self.is_min_node { 2 } else { 4 };
        if self.total_visits < min_tot || self.visits[0] < min_n0 {
            return 0;
        }
        let n0 = self.visits[0] as f64;
        let m0 = self.q_sum[0] / n0;
        let v0 = ((self.q_sq[0] - n0 * m0 * m0) / (n0 - 1.0)).max(0.0);
        let se0_sq = v0 / n0;

        let mut best_i = 0usize;
        let mut best_lcb = 0.0f64;
        let min_ni = if self.is_min_node { 3 } else { 8 };
        let z_req = if self.is_min_node { 1.10 } else { 1.25 };
        let m_req = if self.is_min_node { 10.0 } else { 8.0 };
        for i in 1..k {
            if self.visits[i] < min_ni {
                continue;
            }
            let ni = self.visits[i] as f64;
            let mi = self.q_sum[i] / ni;
            let vi = ((self.q_sq[i] - ni * mi * mi) / (ni - 1.0)).max(0.0);
            let sei_sq = vi / ni;
            let comb_se = (se0_sq + sei_sq).sqrt();
            let raw_adv = if self.is_min_node { m0 - mi } else { mi - m0 };
            let lcb_adv = raw_adv - z_req * comb_se;
            if lcb_adv >= m_req && lcb_adv > best_lcb {
                best_lcb = lcb_adv;
                best_i = i;
            }
        }
        best_i
    }

    /// Stage-2 Enemy HVT Min-node selector with rapid 2-visit probing + zero-bias symmetry guard!
    #[inline]
    pub(super) fn select_min_stage2(&self, allow_exploit: bool, allow_probe: bool) -> usize {
        if allow_probe {
            let mut min_v = u32::MAX;
            let mut pick = 0usize;
            for i in 0..self.cands.len() {
                if self.visits[i] < min_v {
                    min_v = self.visits[i];
                    pick = i;
                }
            }
            if min_v < 2 {
                return pick;
            }
        }
        if !allow_exploit {
            return 0;
        }
        self.select_exploit()
    }
}

/// Sync `b.rng` per `(round, uid, wait_spent)` identically to `playout_battle_with_deadline`
/// so CRN trajectories NEVER desynchronize when stopping at different tree depths!
#[inline]
pub(super) fn sync_actor_rng(b: &mut FlatBattleState, sync_seed: u64, uid: usize) {
    if sync_seed != 0 && uid < b.n_actors {
        let s = sync_seed
            ^ ((b.round as u64).wrapping_mul(1_000_003))
            ^ ((uid as u64).wrapping_mul(9176))
            ^ ((b.actors[uid].wait_spent as u64).wrapping_mul(31337));
        b.rng = FastRng::new(s);
    }
}

/// Complete an already-popped, already-started actor's full turn cleanly under `regime`
/// so stopping PUCT descent at `max_depth` or unexpanded edges NEVER drops a popped ally's turn!
#[inline]
pub(super) fn finish_popped_actor_turn(b: &mut FlatBattleState, uid: usize, regime: u8, sync_seed: u64) {
    let regime = if uid < b.n_actors && b.is_ai_ally(uid) { REGIME_ENEMY_BC } else { regime };
    let ebc_snap = if uid < b.n_actors && b.has_own_ai(uid) && regime == REGIME_ENEMY_BC {
        crate::enemy_bc::get_enemy_bc_snapshot().filter(|(m, _, _)| !b.is_mirror || m.is_v6_moe)
    } else {
        None
    };
    let ebc_ref = ebc_snap.as_ref().map(|(m, t, p)| (m.as_ref(), *t, *p));
    finish_popped_actor_turn_with_ebc(b, uid, regime, sync_seed, ebc_ref);
}

#[inline]
fn finish_popped_actor_turn_with_ebc(
    b: &mut FlatBattleState,
    uid: usize,
    regime: u8,
    sync_seed: u64,
    ebc_ref: Option<(&crate::enemy_bc::EnemyBcModel, f32, f32)>,
) {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
        return;
    }
    sync_actor_rng(b, sync_seed, uid);
    let use_ebc = b.has_own_ai(uid)
        && regime == REGIME_ENEMY_BC
        && ebc_ref.map_or(false, |(m, _, _)| !b.is_mirror || m.is_v6_moe);
    let eff_rg = if regime == REGIME_ENEMY_BC || regime == REGIME_ENEMY_AGGRO_PURE {
        REGIME_ENEMY_AGGRO
    } else {
        regime
    };
    let mut sf = 0;
    let mut did_wait = false;
    while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && sf < 10 {
        sf += 1;
        let (e2, _) = is_battle_over(b);
        if e2 {
            return;
        }
        let step_res = if use_ebc {
            if let Some((ebc, ebc_temp, ebc_aggro_prob)) = ebc_ref {
                crate::enemy_bc::step_enemy_bc_mixed(b, uid, ebc, ebc_temp, ebc_aggro_prob)
            } else {
                step_actor_regime(b, uid, eff_rg)
            }
        } else {
            step_actor_regime(b, uid, eff_rg)
        };
        match step_res {
            2 => { wait_actor_turn(b, uid); did_wait = true; break; }
            0 => { b.actors[uid].is_turn_done = 1; break; }
            _ => {}
        }
    }
    if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
        b.actors[uid].is_turn_done = 1;
    }
    if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
        on_actor_turn_end(b, uid);
    }
}

/// Resolve enemy rollout regime from `enemy_aggro_mode`:
/// - When Gen 85 `enemy_bc_v1.bin` is loaded: `0 | 1` -> `REGIME_ENEMY_BC` (80% Enemy BC + 20% Aggro), `2` -> pure `REGIME_ENEMY_AGGRO`.
/// - When Enemy BC is not loaded: `0` = `REGIME_DEFAULT`, `1` = 50% Default + 50% Aggro, `2` = `REGIME_ENEMY_AGGRO`.
#[inline]
pub fn resolve_enemy_regime(enemy_aggro_mode: u8, idx: usize) -> u8 {
    match enemy_aggro_mode {
        0 => {
            if crate::enemy_bc::has_enemy_bc_model() {
                REGIME_ENEMY_BC
            } else {
                REGIME_DEFAULT
            }
        }
        2 => REGIME_ENEMY_AGGRO,
        _ => {
            if crate::enemy_bc::has_enemy_bc_model() {
                REGIME_ENEMY_BC
            } else if (idx & 1) == 1 {
                REGIME_ENEMY_AGGRO
            } else {
                REGIME_DEFAULT
            }
        }
    }
}

/// Execute `cand` for `uid`, finish `uid`'s remaining AP under its side's regime, then step intervening
/// actors until the next meaningful Side-0 decision fork OR Side-1 Enemy HVT Min-node fork arrives!
/// Returns `Some((next_uid, is_min_node))`.
fn step_and_advance_to_next_decision(
    b: &mut FlatBattleState,
    uid: usize,
    cand: &CandidateAction,
    fallback_regime: u8,
    enemy_regime: u8,
    sync_seed: u64,
    enable_enemy_min_nodes: bool,
    tree_max_round: u16,
    t0: Instant,
    wall_cap_ms: u64,
) -> Option<(usize, bool)> {
    if uid < b.n_actors && b.actors[uid].alive() {
        let act_rg = if b.actors[uid].side == 0 { fallback_regime } else { enemy_regime };
        sync_actor_rng(b, sync_seed, uid);
        let res = execute_candidate_rs(b, uid, cand, act_rg);
        if res == 2 {
            wait_actor_turn(b, uid);
        } else if res == 0 {
            b.actors[uid].is_turn_done = 1;
            on_actor_turn_end(b, uid);
        } else {
            let mut sf = 0;
            let mut did_wait = false;
            while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && sf < 8 {
                sf += 1;
                match step_actor_regime(b, uid, act_rg) {
                    2 => { wait_actor_turn(b, uid); did_wait = true; break; }
                    0 => { b.actors[uid].is_turn_done = 1; break; }
                    _ => {}
                }
            }
            if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                b.actors[uid].is_turn_done = 1;
            }
            if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(b, uid);
            }
        }
    }

    // Advance turn queue until next Side-0 tactical fork OR Side-1 Enemy HVT Min-node fork!
    let ebc_snap = if enemy_regime == REGIME_ENEMY_BC {
        crate::enemy_bc::get_enemy_bc_snapshot().filter(|(m, _, _)| !b.is_mirror || m.is_v6_moe)
    } else {
        None
    };
    let ebc_ref = ebc_snap.as_ref().map(|(m, t, p)| (m.as_ref(), *t, *p));
    use super::profile::{stop, Stop};
    let mut actors_stepped = 0usize;
    while actors_stepped < 36 {
        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            stop(Stop::Deadline, actors_stepped);
            return None;
        }
        let (ended, _) = is_battle_over(b);
        if ended || b.round > tree_max_round {
            stop(if ended { Stop::Battle } else { Stop::Round }, actors_stepped);
            return None;
        }
        if b.tq_head >= b.tq_tail {
            if sync_seed != 0 {
                b.rng = FastRng::new(sync_seed ^ ((b.round as u64 + 1).wrapping_mul(1_000_003)) ^ 0x5A5A5A);
            }
            start_new_round(b);
            continue;
        }
        let u16_id = match b.pop_tq() {
            Some(x) => x,
            None => continue,
        };
        let nu = u16_id as usize;
        if nu >= b.n_actors || !b.actors[nu].alive() || b.actors[nu].is_turn_done != 0 {
            continue;
        }
        actors_stepped += 1;
        sync_actor_rng(b, sync_seed, nu);
        if b.actors[nu].wait_spent == 0 {
            if !on_actor_turn_start(b, nu) {
                continue;
            }
        }
        if b.actors[nu].side == 0 && !b.is_ai_ally(nu) && (b.actors[nu].ap >= 4 || b.actors[nu].can_second_wind_wait()) {
            if has_turn_choice(b, nu) {
                stop(Stop::Player, actors_stepped);
                return Some((nu, false));
            }
        } else if enable_enemy_min_nodes && b.actors[nu].side == 1 && b.actors[nu].ap >= 4 && is_enemy_min_hvt_in_state(b, nu) {
            let cc = generate_enemy_min_cands_rs(b, nu, 2);
            if cc.len() >= 2 {
                stop(Stop::Enemy, actors_stepped);
                return Some((nu, true));
            }
        }
        // Resolve non-HVT enemy (or trivial ally) cleanly
        let rg = if !b.has_own_ai(nu) { fallback_regime } else { enemy_regime };
        finish_popped_actor_turn_with_ebc(b, nu, rg, sync_seed, ebc_ref);
    }
    stop(Stop::ActorLimit, actors_stepped);
    None
}

/// Batch-evaluate 4090 GPU FP16 Policy Priors for newly expanded internal Max (`K <= 5`) and perspective-flipped
/// Enemy HVT Min (`K <= 6 -> pruned to base + Top-2`) PUCT nodes in ONE single GPU batch (~1.1 ms!).
fn batch_eval_policy_priors_ort(
    reqs: &[(&FlatBattleState, usize, &[CandidateAction], bool)],
) -> Option<Vec<Vec<f32>>> {
    let bsz = reqs.len();
    if bsz == 0 {
        return Some(Vec::new());
    }
    // Gen 79 Phase 3 Single-Track: automatically use ~8M True Afterstate (`B = sum(1 + K)`) when loaded!
    if has_afterstate_scorer() {
        return batch_eval_afterstate_priors_ort(reqs);
    }
    let samples: Vec<(Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>, usize, usize)> = reqs
        .par_iter()
        .map(|&(st, uid, cands, is_min)| {
            let g = if is_min {
                let fl = st.enemy_reply_state(uid);
                extract_public_graph_with_cands(&fl, uid, Some(cands), false)
            } else {
                extract_public_graph_with_cands(st, uid, Some(cands), false)
            };
            let n = g.n_valid_ent.clamp(1, MAX_NN_ENTITIES);
            let (ec, pc) = g.pack_dynamic_n(n);
            (ec, pc, g.cand_feats, g.global_feats, n, cands.len().min(MAX_NN_CANDS))
        })
        .collect();

    let n_max = samples.iter().map(|x| x.4).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
    let mut ent_batch = vec![0.0f32; bsz * n_max * F_ENT];
    let mut pair_batch = vec![0.0f32; bsz * n_max * n_max * F_PAIR];
    let mut cand_batch = vec![0.0f32; bsz * MAX_NN_CANDS * F_CAND];
    let mut glob_batch = vec![0.0f32; bsz * F_GLOBAL];

    for (bi, (e, p, c, g, ni, _)) in samples.iter().enumerate() {
        let n_copy = (*ni).min(n_max);
        let e_off = bi * n_max * F_ENT;
        ent_batch[e_off..e_off + n_copy * F_ENT].copy_from_slice(&e[..n_copy * F_ENT]);

        let p_off = bi * n_max * n_max * F_PAIR;
        for row in 0..n_copy {
            let sr = row * (*ni) * F_PAIR;
            let dr = p_off + row * n_max * F_PAIR;
            pair_batch[dr..dr + n_copy * F_PAIR].copy_from_slice(&p[sr..sr + n_copy * F_PAIR]);
        }

        let c_off = bi * MAX_NN_CANDS * F_CAND;
        cand_batch[c_off..c_off + MAX_NN_CANDS * F_CAND].copy_from_slice(&c[..MAX_NN_CANDS * F_CAND]);

        let g_off = bi * F_GLOBAL;
        glob_batch[g_off..g_off + F_GLOBAL].copy_from_slice(&g[..F_GLOBAL]);
    }

    let (logits_all, _) =
        ort_eval::eval_policy_batch(&ent_batch, &pair_batch, &cand_batch, &glob_batch, bsz, n_max, MAX_NN_CANDS).ok()?;

    let temp = 1.25f32;
    let mut out = Vec::with_capacity(bsz);
    for (bi, (_, _, _, _, _, ki)) in samples.iter().enumerate() {
        let k = (*ki).max(1);
        let base = bi * MAX_NN_CANDS;
        let mut mx = f32::NEG_INFINITY;
        for j in 0..k {
            let v = logits_all[base + j] / temp;
            if v > mx { mx = v; }
        }
        let mut probs = Vec::with_capacity(k);
        let mut s = 0.0f32;
        for j in 0..k {
            let e = ((logits_all[base + j] / temp) - mx).exp();
            probs.push(e);
            s += e;
        }
        for p in &mut probs { *p /= s.max(1e-9); }
        // Apply mild safety floor so baseline arm 0 and legal alternatives are never starved
        let mut s2 = 0.0f32;
        for (j, p) in probs.iter_mut().enumerate() {
            let fl = if j == 0 { 0.12f32 } else { 0.03f32 };
            *p = p.max(fl);
            s2 += *p;
        }
        for p in &mut probs { *p /= s2.max(1e-9); }
        out.push(probs);
    }
    Some(out)
}

/// Evaluate a batch of non-terminal leaf states using Rust `ort` antisymmetric Value-Only ONNX model (dynamic-N).
fn batch_eval_leaf_values_ort(leaf_states: &[&FlatBattleState]) -> Option<Vec<f32>> {
    let bsz = leaf_states.len();
    if bsz == 0 {
        return Some(Vec::new());
    }
    // Gen 79 Phase 3 Single-Track: use ~8.87M True Afterstate exact 2B antisymmetric value head (`|V(s)+V(swap(s))|==0.00e+00`)!
    if ort_eval::has_afterstate_model() {
        let extracted: Vec<CompactBoardState> = leaf_states
            .par_iter()
            .map(|st| extract_compact_board(st))
            .collect();
        let n_max = extracted.iter().map(|x| x.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
        if active_g92_head_has_value() {
            let sym_ids: Vec<u8> = leaf_states.iter().map(|st| route_sym_state(st)).collect();
            return eval_afterstate_antisym_values_with_sym(&extracted, Some(&sym_ids), n_max).ok();
        }
        return eval_afterstate_antisym_values(&extracted, n_max).ok();
    }
    // Extract compact public graphs in parallel across 24 Rayon cores
    let extracted: Vec<(Vec<f32>, Vec<f32>, [f32; F_GLOBAL], usize)> = leaf_states
        .par_iter()
        .map(|st| extract_public_value_compact(st))
        .collect();
    let n_max = extracted.iter().map(|x| x.3).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);

    let mut ent_batch = vec![0.0f32; bsz * n_max * F_ENT];
    let mut pair_batch = vec![0.0f32; bsz * n_max * n_max * F_PAIR];
    let mut glob_batch = vec![0.0f32; bsz * F_GLOBAL];

    for (bi, (e, p, g, n_i)) in extracted.iter().enumerate() {
        let ni = (*n_i).min(n_max);
        let e_off = bi * n_max * F_ENT;
        ent_batch[e_off..e_off + ni * F_ENT].copy_from_slice(&e[..ni * F_ENT]);

        let p_off = bi * n_max * n_max * F_PAIR;
        for row in 0..ni {
            let src_r = row * ni * F_PAIR;
            let dst_r = p_off + row * n_max * F_PAIR;
            pair_batch[dst_r..dst_r + ni * F_PAIR].copy_from_slice(&p[src_r..src_r + ni * F_PAIR]);
        }
        let g_off = bi * F_GLOBAL;
        glob_batch[g_off..g_off + F_GLOBAL].copy_from_slice(g);
    }

    ort_eval::eval_value_batch(&ent_batch, &pair_batch, &glob_batch, bsz, n_max).ok()
}

static PLANB_PROFILE_ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
static PROF_CALLS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_EFF_LEAF_MODE: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_TOTAL_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_ROOT_PRIOR_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_TREE_DESC_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_TREE_GPU_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_SHORT_ROLL_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_LEAF_GPU_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_HYBRID_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_LONG_ROLL_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
// Each stage records the sum of the longest task per descent wave.
static PROF_WAVES: [std::sync::atomic::AtomicU64; 2] = [const { std::sync::atomic::AtomicU64::new(0) }; 2];
static PROF_SLOW_NS: [std::sync::atomic::AtomicU64; 2] = [const { std::sync::atomic::AtomicU64::new(0) }; 2];

struct TaskClock<'a> {
    start: Instant,
    longest_ns: &'a std::sync::atomic::AtomicU64,
}

impl Drop for TaskClock<'_> {
    fn drop(&mut self) {
        self.longest_ns.fetch_max(self.start.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
    }
}

static PROF_S1_TOTAL_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static PROF_S2_TOTAL_NS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

#[inline]
pub fn planb_profile_enabled() -> bool {
    *PLANB_PROFILE_ON.get_or_init(|| {
        std::env::var("PLANB_PROFILE")
            .map(|v| matches!(v.trim(), "1" | "true" | "TRUE" | "yes"))
            .unwrap_or(false)
    })
}

pub fn planb_profile_record_decision(total_ns: u64, root_prior_ns: u64) {
    if planb_profile_enabled() {
        PROF_CALLS.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        PROF_TOTAL_NS.fetch_add(total_ns, std::sync::atomic::Ordering::Relaxed);
        PROF_ROOT_PRIOR_NS.fetch_add(root_prior_ns, std::sync::atomic::Ordering::Relaxed);
    }
}

pub fn planb_profile_reset() {
    super::profile::reset();
    use std::sync::atomic::Ordering::Relaxed;
    for counter in PROF_WAVES.iter().chain(&PROF_SLOW_NS) {
        counter.store(0, Relaxed);
    }
    PROF_CALLS.store(0, Relaxed);
    PROF_EFF_LEAF_MODE.store(0, Relaxed);
    PROF_TOTAL_NS.store(0, Relaxed);
    PROF_ROOT_PRIOR_NS.store(0, Relaxed);
    PROF_TREE_DESC_NS.store(0, Relaxed);
    PROF_TREE_GPU_NS.store(0, Relaxed);
    PROF_SHORT_ROLL_NS.store(0, Relaxed);
    PROF_LEAF_GPU_NS.store(0, Relaxed);
    PROF_HYBRID_NS.store(0, Relaxed);
    PROF_LONG_ROLL_NS.store(0, Relaxed);
    PROF_S1_TOTAL_NS.store(0, Relaxed);
    PROF_S2_TOTAL_NS.store(0, Relaxed);
}

pub fn planb_profile_summary_json() -> String {
    use std::sync::atomic::Ordering::Relaxed;
    let calls = PROF_CALLS.load(Relaxed).max(1) as f64;
    let tot = (PROF_TOTAL_NS.load(Relaxed) as f64 / 1e6).max(1e-6);
    let root_p = PROF_ROOT_PRIOR_NS.load(Relaxed) as f64 / 1e6;
    let tree_d = PROF_TREE_DESC_NS.load(Relaxed) as f64 / 1e6;
    let tree_g = PROF_TREE_GPU_NS.load(Relaxed) as f64 / 1e6;
    let short_r = PROF_SHORT_ROLL_NS.load(Relaxed) as f64 / 1e6;
    let leaf_g = PROF_LEAF_GPU_NS.load(Relaxed) as f64 / 1e6;
    let hybrid = PROF_HYBRID_NS.load(Relaxed) as f64 / 1e6;
    let long_r = PROF_LONG_ROLL_NS.load(Relaxed) as f64 / 1e6;
    let s1 = PROF_S1_TOTAL_NS.load(Relaxed) as f64 / 1e6;
    let s2 = PROF_S2_TOTAL_NS.load(Relaxed) as f64 / 1e6;
    let other = (tot - (root_p + tree_d + tree_g + short_r + leaf_g + long_r + hybrid)).max(0.0);
    let gpu_tot = root_p + tree_g + leaf_g;
    let roll_tot = short_r + long_r;
    serde_json::json!({
        "calls": PROF_CALLS.load(Relaxed),
        "detail": super::profile::summary(),
        "eff_leaf_mode": PROF_EFF_LEAF_MODE.load(Relaxed),
        "avg_total_ms": (tot / calls * 100.0).round() / 100.0,
        "pct_root_prior_gpu": (root_p / tot * 1000.0).round() / 10.0,
        "pct_tree_descend": (tree_d / tot * 1000.0).round() / 10.0,
        "pct_tree_prior_gpu": (tree_g / tot * 1000.0).round() / 10.0,
        "pct_short_rollout": (short_r / tot * 1000.0).round() / 10.0,
        "pct_leaf_val_gpu": (leaf_g / tot * 1000.0).round() / 10.0,
        "pct_hybrid_wall": (hybrid / tot * 1000.0).round() / 10.0,
        "pct_long_rollout": (long_r / tot * 1000.0).round() / 10.0,
        "pct_other_sync": (other / tot * 1000.0).round() / 10.0,
        "pct_gpu_all": (gpu_tot / tot * 1000.0).round() / 10.0,
        "pct_rollout_all": (roll_tot / tot * 1000.0).round() / 10.0,
        "waves": PROF_WAVES.each_ref().map(|n| n.load(Relaxed)),
        "mean_slowest_task_us": ([0, 1].map(|i| PROF_SLOW_NS[i].load(Relaxed) / PROF_WAVES[i].load(Relaxed).max(1) / 1000)),
        "pct_stage1": (s1 / tot * 1000.0).round() / 10.0,
        "pct_stage2": (s2 / tot * 1000.0).round() / 10.0,
    }).to_string()
}

/// Evaluate a batch of non-terminal leaf states using Rust `ort` fast single-pass `1B` Value Head (`v_raw.tanh()`).
/// Used by Gen 81 `leaf_mode = 3/4/5` (2x faster than `2B`, stays inside `B=16/64` TRT buckets; 100% Home+Away symmetric!).
fn batch_eval_leaf_values_1b_ort(leaf_states: &[&FlatBattleState]) -> Option<Vec<f32>> {
    let bsz = leaf_states.len();
    if bsz == 0 {
        return Some(Vec::new());
    }
    if ort_eval::has_afterstate_model() {
        let extracted: Vec<CompactBoardState> = leaf_states
            .par_iter()
            .map(|st| extract_compact_board(st))
            .collect();
        let n_max = extracted.iter().map(|x| x.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
        return eval_afterstate_values_1b(&extracted, n_max).ok();
    }
    batch_eval_leaf_values_ort(leaf_states)
}

/// Convert antisymmetric `v in [-1, 1]` back to Battle Brothers Gen 82 Ironman Q_sym scale (`175.0 * atanh(clamp(v, -0.995, 0.995))`).
#[inline]
pub fn value_to_bb_score(v: f32) -> f32 {
    let vc = v.clamp(-0.995, 0.995);
    VALUE_SCALE_G82 * vc.atanh()
}

/// Convert Gen 84 dual-head `(v_anti, aux[6])` to exact `U_pve` utility scale matching `eval_pve_utility_terminal`.
/// `aux6 = [P_win, P_timeout, P_loss, E_ally_core_loss, E_enemy_cleared, P_collapse_next_r]`.
#[inline]
pub fn u_pve_from_nn_aux(v_anti: f32, aux6: &[f32]) -> f32 {
    if aux6.len() < 6 {
        return value_to_bb_score(v_anti);
    }
    let p_win = aux6[0].clamp(0.0, 1.0);
    let p_to = aux6[1].clamp(0.0, 1.0);
    let p_loss = aux6[2].clamp(0.0, 1.0);
    let e_ally_loss = aux6[3].clamp(0.0, 1.0);
    let e_enemy_clr = aux6[4].clamp(0.0, 1.0);
    let p_collapse = aux6[5].clamp(0.0, 1.0);
    let win_pts = 155.0 * p_win - 70.0 * p_to - 165.0 * p_loss;
    let win_lock = if p_win >= 0.78 {
        1.0 + 0.85 * ((p_win - 0.78) / 0.22).clamp(0.0, 1.0)
    } else {
        1.0
    };
    let surv_pts = 155.0 - 155.0 * win_lock * e_ally_loss - 115.0 * (1.0 - e_enemy_clr);
    win_pts + surv_pts + 20.0 * v_anti.clamp(-1.0, 1.0) - 12.0 * p_collapse
}

/// Evaluate a batch of non-terminal leaf states into search-utility scores (`U_pve` on PvE when Gen 84
/// 6-dim aux head is loaded; strictly zero-sum `Q_sym` on Mirror or when Gen 83 2-dim aux model is loaded).
fn batch_eval_leaf_scores_1b_ort(leaf_states: &[&FlatBattleState]) -> Option<Vec<f32>> {
    let bsz = leaf_states.len();
    if bsz == 0 {
        return Some(Vec::new());
    }
    if ort_eval::has_afterstate_model() {
        let need_aux = leaf_states.iter().any(|st| !st.is_mirror && st.use_u_pve);
        let extracted: Vec<CompactBoardState> = leaf_states
            .par_iter()
            .map(|st| extract_compact_board(st))
            .collect();
        let n_max = extracted.iter().map(|x| x.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
        if need_aux {
            let (vals, aux_flat, aux_dim) = eval_afterstate_values_and_aux_1b(&extracted, n_max).ok()?;
            let mut out = Vec::with_capacity(bsz);
            for (i, st) in leaf_states.iter().enumerate() {
                let v = vals.get(i).copied().unwrap_or(0.0);
                if !st.is_mirror && st.use_u_pve && aux_dim >= 6 && (i + 1) * aux_dim <= aux_flat.len() {
                    out.push(u_pve_from_nn_aux(v, &aux_flat[i * aux_dim..(i + 1) * aux_dim]));
                } else {
                    out.push(value_to_bb_score(v));
                }
            }
            return Some(out);
        } else {
            let vals = eval_afterstate_values_1b(&extracted, n_max).ok()?;
            return Some(vals.into_iter().map(value_to_bb_score).collect());
        }
    }
    let vals = batch_eval_leaf_values_ort(leaf_states)?;
    Some(vals.into_iter().map(value_to_bb_score).collect())
}

/// Result of descending one trajectory through an existing adversarial PUCT arena until hitting a frontier/terminal/max-depth.
pub(super) struct DescendResult {
    pub(super) state: Box<FlatBattleState>,
    pub(super) path: Vec<(usize, usize)>,
    pub(super) depth: u8,
    pub(super) is_terminal: bool,
    pub(super) term_score: f32,
    pub(super) pending_expand: Option<(usize, usize, usize, bool, Vec<CandidateAction>)>, // (parent_node, parent_arm, next_uid, is_min_node, child_cands)
}

impl DescendResult {
    fn prepare(previous: Option<Self>, belief: &FlatBattleState, seed: u64, depth: u8)
        -> (Box<FlatBattleState>, Vec<(usize, usize)>)
    {
        if let Some(mut old) = previous {
            old.state.reset_from_belief(belief, seed);
            old.path.clear();
            (old.state, old.path)
        } else {
            (Box::new(belief.fast_clone(seed)), Vec::with_capacity(depth as usize + 1))
        }
    }
}

/// Descend through existing Max/Min PUCT nodes up to `max_depth`, stopping at the first unexpanded fork
/// so ALL newly created Max (`K=5`) and Enemy HVT Min (`K=6 -> base+Top-2`) nodes across the wave are prior-scored
/// in ONE 4090 FP16 GPU batch!
pub(super) fn descend_puct_to_frontier(
    previous: Option<DescendResult>,
    arena: &[PuctNode],
    belief_state: &FlatBattleState,
    forced_root_arm: usize,
    fallback_regime: u8,
    enemy_regime: u8,
    sync_seed: u64,
    c_puct_internal: f64,
    max_depth: u8,
    exploit_only: bool,
    enable_enemy_min_nodes: bool,
    allow_min_exploit: bool,
    allow_min_probe: bool,
    t0: Instant,
    wall_cap_ms: u64,
) -> DescendResult {
    let (mut b, mut path) = DescendResult::prepare(previous, belief_state, sync_seed, max_depth);
    let root_uid = arena[0].actor_uid;
    if b.tq_head < b.tq_tail && (b.turn_queue[b.tq_head] as usize) == root_uid {
        b.tq_head += 1;
    }

    let mut cur_node = 0usize;
    let mut depth = 0u8;
    let mut pending_expand: Option<(usize, usize, usize, bool, Vec<CandidateAction>)> = None;

    let mut min_on_path = 0u8;
    let max_min_on_path: u8 = 1; // Single sharpest Enemy HVT Min node per path prevents over-pessimistic chained Min-nodes!

    loop {
        let act_idx = if cur_node == 0 {
            forced_root_arm
        } else if exploit_only {
            if arena[cur_node].is_min_node {
                arena[cur_node].select_min_stage2(allow_min_exploit, allow_min_probe)
            } else {
                arena[cur_node].select_exploit()
            }
        } else {
            arena[cur_node].select_puct(c_puct_internal)
        };
        if arena[cur_node].is_min_node {
            min_on_path = min_on_path.saturating_add(1);
        }
        let act_uid = arena[cur_node].actor_uid;
        let act_cand = arena[cur_node].cands[act_idx];
        path.push((cur_node, act_idx));
        depth += 1;

        let allow_next_min = enable_enemy_min_nodes && min_on_path < max_min_on_path;
        let battle_max_r: u16 = if belief_state.is_mirror { 40 } else { 32 };
        let tree_max_r = if belief_state.legacy_g82 { 24 } else { belief_state.round.saturating_add(12).min(battle_max_r) };
        let next_dec = step_and_advance_to_next_decision(
            &mut b, act_uid, &act_cand, fallback_regime, enemy_regime, sync_seed, allow_next_min, tree_max_r, t0, wall_cap_ms,
        );
        if depth >= max_depth || next_dec.is_none() {
            if let Some((nu, is_min)) = next_dec {
                let rg = if is_min { enemy_regime } else { fallback_regime };
                finish_popped_actor_turn(&mut b, nu, rg, sync_seed);
            }
            break;
        }
        let (next_uid, is_min) = next_dec.unwrap();
        if let Some(child_idx) = arena[cur_node].children[act_idx] {
            if arena[child_idx].matches_activation(&b, next_uid, is_min) {
                cur_node = child_idx;
                continue;
            }
        }
        // Gen 81 visit-gated expansion (zero ecosystem hardcoding): align deep Max expansion with Stage 2 `select_exploit`
        // (`visits >= 8`) while keeping Enemy HVT Min-node discovery responsive (`visits >= 2`).
        let expand_ok = if is_min {
            depth <= 1 || arena[cur_node].visits[act_idx] >= 2
        } else if depth <= 1 {
            true
        } else if depth == 2 {
            arena[cur_node].visits[act_idx] >= 4
        } else {
            arena[cur_node].visits[act_idx] >= 6
        };
        if (!exploit_only || (is_min && allow_min_probe)) && expand_ok && arena.len() < 448 {
            // For Enemy HVT Min nodes, generate offensive/lethal K=6 pool for perspective-flipped 4090 Top-2 selection!
            let k_child = if wall_cap_ms >= 260 { 8 } else { INTERNAL_K_CHILD };
            let child_cands = if is_min {
                generate_enemy_min_cands_rs(&b, next_uid, 6)
            } else {
                generate_candidates_rs(&b, next_uid, k_child)
            };
            if child_cands.len() >= 2 {
                pending_expand = Some((cur_node, act_idx, next_uid, is_min, child_cands));
                break;
            }
        }
        // CRITICAL: Never drop the popped `next_uid`! Finish its turn cleanly under its own side's regime!
        let rg = if is_min { enemy_regime } else { fallback_regime };
        finish_popped_actor_turn(&mut b, next_uid, rg, sync_seed);
        break;
    }

    let (ended, _) = is_battle_over(&b);
    let term_score = if ended { eval_battle_utility(&b, false) } else { 0.0 };
    DescendResult {
        state: b,
        path,
        depth,
        is_terminal: ended,
        term_score,
        pending_expand,
    }
}

pub(super) fn complete_root(b: &mut FlatBattleState, root_uid: usize, act_cand: &CandidateAction,
                            fallback_regime: u8, sync_seed: u64) {
    if root_uid < b.n_actors && b.actors[root_uid].alive() {
        sync_actor_rng(b, sync_seed, root_uid);
        let res = execute_candidate_rs(b, root_uid, act_cand, fallback_regime);
        if res == 2 {
            wait_actor_turn(b, root_uid);
        } else if res == 0 {
            b.actors[root_uid].is_turn_done = 1;
            on_actor_turn_end(b, root_uid);
        } else {
            let mut sf = 0;
            let mut did_wait = false;
            while b.actors[root_uid].alive()
                && b.actors[root_uid].is_turn_done == 0
                && b.actors[root_uid].can_continue_turn()
                && sf < 8
            {
                sf += 1;
                match step_actor_regime(b, root_uid, fallback_regime) {
                    2 => {
                        wait_actor_turn(b, root_uid);
                        did_wait = true;
                        break;
                    }
                    0 => {
                        b.actors[root_uid].is_turn_done = 1;
                        break;
                    }
                    _ => {}
                }
            }
            if !did_wait && b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 {
                b.actors[root_uid].is_turn_done = 1;
            }
            if b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done != 0 {
                on_actor_turn_end(b, root_uid);
            }
        }
    }
}

/// Strictly symmetric Stage-2 root rollout entry: executes `act_cand` on `root_uid` and finishes
/// `root_uid`'s remaining AP under `fallback_regime` using identical RNG sync for both `arm 0` and `arm alt`.
/// Eliminates asymmetric frozen Stage-1 Max overrides and unequal-visit Enemy HVT Min-node bias in Stage-2 CRN pairs.
fn descend_stage2_symmetric(
    previous: Option<DescendResult>,
    belief_state: &FlatBattleState,
    root_uid: usize,
    forced_root_arm: usize,
    act_cand: &CandidateAction,
    fallback_regime: u8,
    sync_seed: u64,
) -> DescendResult {
    let (mut b, mut path) = DescendResult::prepare(previous, belief_state, sync_seed, 1);
    path.push((0, forced_root_arm));
    if b.tq_head < b.tq_tail && (b.turn_queue[b.tq_head] as usize) == root_uid {
        b.tq_head += 1;
    }
    complete_root(&mut b, root_uid, act_cand, fallback_regime, sync_seed);
    let (ended, _) = is_battle_over(&b);
    let term_score = if ended { eval_battle_utility(&b, false) } else { 0.0 };
    DescendResult {
        state: b,
        path,
        depth: 1,
        is_terminal: ended,
        term_score,
        pending_expand: None,
    }
}

/// The paired decision gate cannot promote an alternative below this count.
pub(crate) const MIN_EB_PAIRS: u32 = 8;

/// Use the public board before any fog sampling. Match the existing small-contact
/// budget tiers and also protect a depleted core when summons outnumber it.
fn needs_contact_coverage_view(view: &PublicBoardView<'_>) -> bool {
    let raw = view.raw;
    if raw.legacy_g82 || raw.round <= 2 {
        return false;
    }
    let mut allies = 0;
    let mut foes = 0;
    for i in 0..raw.n_actors {
        if !view.is_alive_public(i) {
            continue;
        }
        let a = &raw.actors[i];
        if a.non_combatant() || a.is_immobile_mortar() {
            continue;
        }
        if a.side != 0 {
            foes += 1;
        } else if i < raw.init_actor_count && !a.is_summon() && !a.is_lich() {
            allies += 1;
        }
    }
    foes > 0 && (foes <= 7 || allies <= 4)
}

fn needs_contact_coverage(public: &FlatBattleState) -> bool {
    if public.legacy_g82 || public.round <= 2 {
        return false;
    }
    let mut allies = 0;
    let mut foes = 0;
    for (i, a) in public.actors[..public.n_actors].iter().enumerate() {
        if !a.alive() || a.non_combatant() || a.is_immobile_mortar() {
            continue;
        }
        if a.side != 0 {
            foes += 1;
        } else if i < public.init_actor_count && !a.is_summon() && !a.is_lich() {
            allies += 1;
        }
    }
    foes > 0 && (foes <= 7 || allies <= 4)
}

/// Allocate at most half a wave to under-sampled contenders, once per arm.
/// Only completed pairs count. The rest of the wave keeps adaptive allocation.
fn coverage_slot(contenders: &[usize], counts: &[u32], scheduled: &[u32]) -> Option<usize> {
    contenders.iter().copied()
        .filter(|&a| counts[a] < MIN_EB_PAIRS && scheduled[a] == 0)
        .min_by_key(|&a| counts[a])
}

/// Gen 79/80 Shared-Arena Two-Phase Strictly-Symmetric Wave-Batched Multi-Unit 4090-Prior PUCT Engine!
fn run_wave_batched_puct_gen79(
    cover_contact: bool,
    timing: &[f32],
    beliefs: &[FlatBattleState],
    n_beliefs_logical: usize,
    root_uid: usize,
    cands: &[CandidateAction],
    priors: &[f32],
    fallback_regime: u8,
    rng_seed: u64,
    t0: Instant,
    hard_ms: u64,
    leaf_mode: u8,
    leaf_blend_w: f32,
    leaf_horizon: u16,
    puct_max_depth: u8,
    use_internal_nn_priors: bool,
    enable_enemy_min_nodes: bool,
    internal_nn_max_depth: u8,
    enemy_aggro_mode: u8,
) -> ISMCTSResult {
    let k = cands.len();
    let bel_len = beliefs.len().max(1);
    let nb = n_beliefs_logical.max(1);
    let max_depth = puct_max_depth.clamp(1, 8);
    let eff_int_nn_depth = if internal_nn_max_depth == 0 {
        max_depth
    } else {
        internal_nn_max_depth.min(max_depth)
    };
    let root_round = beliefs[0].round;
    let battle_max_r: u16 = if beliefs[0].is_mirror { 40 } else { 32 };
    let playout_max_rounds: u16 = if beliefs[0].legacy_g82 {
        (root_round + 16).clamp(24, 34)
    } else {
        (root_round + 16).clamp(24, battle_max_r)
    };
    let sim_cap = effective_puct_sim_cap();
    let wide_budget = effective_wide_budget();
    let crit_budget_ms = resolve_effective_crit_budget_ms(
        sim_cap,
        effective_crit_budget_override(),
        beliefs[0].critical_budget_ms,
    );
    let mut eff_hard_ms = if sim_cap > 0 { 60_000 } else { hard_ms };
    let mut eff_wall_cap_ms = if sim_cap > 0 {
        60_000
    } else if hard_ms <= 200 {
        (hard_ms + 24).min(215)
    } else if hard_ms <= 340 {
        (hard_ms + 10).min(350)
    } else if hard_ms <= 470 {
        (hard_ms + 4).min(475)
    } else if wide_budget {
        (hard_ms + 15).min(3975)
    } else {
        (hard_ms + 10).min(985)
    };
    let mut critical_ext = false;
    let c_puct_root = 55.0f64;

    // Resolve effective leaf mode safely: NEVER substitute bare `eval_endgame_score` on non-terminal states!
    let has_val = ort_eval::has_afterstate_model() || ort_eval::has_value_model();
    let has_pol = use_internal_nn_priors && (has_afterstate_scorer() || ort_eval::has_policy_model());
    let eff_leaf_mode: u8 = match leaf_mode {
        1 if has_val => 1,
        2 if has_val && leaf_blend_w > 0.0 => 2,
        3 if has_val => 3, // Stage 1 & Stage 2 H_cut truncated + 1B Value Head
        4 if has_val => 4, // Gen 82/83 Hybrid: Stage 1 B=64 H_cut Value-Leaf; Stage 2 Zero-Bias CV + 32/40R Paired-CRN
        5 if has_val => 5, // Gen 84 Fast Dual-Head: Stage 1 H_cut=3 Value-Leaf; Stage 2 H_cut=leaf_horizon(default 6) Value-Leaf
        6 if has_val => 6, // Gen 84 Deep Dual-Head: Stage 1 H_cut=4 Value-Leaf; Stage 2 H_cut=leaf_horizon(default 8) Value-Leaf
        _ => 0,
    };
    let prof_on = planb_profile_enabled();
    if prof_on {
        PROF_EFF_LEAF_MODE.store(eff_leaf_mode as u64, std::sync::atomic::Ordering::Relaxed);
    }
    let w_blend = if eff_leaf_mode == 4 {
        leaf_blend_w.clamp(0.0, 0.80)
    } else {
        leaf_blend_w.clamp(0.0, 0.50)
    };
    let h_cut_s1: u16 = match eff_leaf_mode {
        3 => if leaf_horizon == 0 { 0 } else if leaf_horizon >= 2 { leaf_horizon.clamp(2, 12) } else { 6 },
        4 => if leaf_horizon >= 2 { leaf_horizon.clamp(2, 12) } else { 2 },
        5 => 3, // Fast 3-round Micro-Rollout + Dual-Head Leaf in Stage 1
        6 => 4, // Deep 4-round Micro-Rollout + Dual-Head Leaf in Stage 1
        _ => leaf_horizon,
    };
    let h_cut_s2: u16 = match eff_leaf_mode {
        3 => if leaf_horizon == 0 { 0 } else if leaf_horizon >= 2 { leaf_horizon.clamp(2, 14) } else { 6 },
        4 => if leaf_horizon >= 2 { leaf_horizon.clamp(2, 14) } else { 2 },
        5 => if leaf_horizon >= 4 { leaf_horizon.clamp(4, 14) } else { 6 },
        6 => if leaf_horizon >= 5 { leaf_horizon.clamp(5, 16) } else { 8 },
        _ => leaf_horizon,
    };
    // Balance Stage-1 wave width (`batch_w`) with sequential PUCT tree-expansion waves across board sizes:
    let n_pairs_s1 = if matches!(eff_leaf_mode, 1 | 3 | 4 | 5 | 6) {
        if h_cut_s1 == 0 {
            30usize
        } else if hard_ms >= 340 {
            28usize // 56 leaf boards/wave at 465-475ms live tier -> AvgSims >= 1,600!
        } else if beliefs[0].n_actors >= 28 {
            14usize // 28 leaf boards/wave on 19v19/20v20 -> fast waves & deep 6-ply tree!
        } else if h_cut_s1 >= 4 {
            18usize
        } else {
            24usize
        }
    } else if hard_ms >= 200 {
        if beliefs[0].n_actors >= 28 { 12usize } else { 14usize }
    } else if beliefs[0].n_actors >= 28 {
        10usize
    } else {
        12usize
    };
    let batch_w = n_pairs_s1 * 2;
    let n_pairs = if matches!(eff_leaf_mode, 1 | 3 | 5 | 6) {
        if h_cut_s2 >= 7 {
            24usize
        } else if h_cut_s2 >= 5 {
            28usize // 56 leaf boards/wave (87.5% of B=64 TRT bucket for H=6 Stage-2!)
        } else {
            30usize
        }
    } else if hard_ms >= 200 {
        if beliefs[0].n_actors >= 28 { 12usize } else { 14usize }
    } else if beliefs[0].n_actors >= 28 {
        10usize
    } else {
        12usize
    };
    // Physical board size (exact TRT bucket threshold N=32 vs N=64; zero ecosystem hardcoding!)
    let root_n_ent = extract_compact_board(&beliefs[0]).n_ent as usize;
    let max_wave_nn_nodes: usize = if root_n_ent > 32 { 9 } else { 18 };
    let max_wave_nn_boards: usize = if root_n_ent > 32 { 64 } else { 128 };

    // ONE Shared Arena across all 24 Rayon workers (Max Side-0 nodes + Enemy HVT Min Side-1 nodes!)
    let mut arena: Vec<PuctNode> = Vec::with_capacity(256);
    arena.push(PuctNode::new_with_side(root_uid, cands.to_vec(), Some(priors), false));
    let mut total_sims = 0u32;
    let mut max_d = 1u8;
    let mut min_nodes_expanded = 0u32;
    let mut min_counter_activations = 0u32;

    // Each descent owns one independent belief clone. Borrow it for the rest of
    // this wave instead of moving the full battle and its tile arrays again.
    struct LeafJob<'a> {
        root_arm: usize,
        sync_seed: u64,
        enemy_regime: u8,
        state: &'a mut FlatBattleState,
        path: &'a [(usize, usize)],
        depth: u8,
        is_terminal: bool,
        term_score: f32,
        extra_step: Option<(usize, CandidateAction)>,
        nn_val_opt: Option<f32>,
        final_score: f32,
        truncated: bool,
    }

    let overlap_hybrid = eff_leaf_mode == 4 && w_blend > 0.0
        && rayon::current_num_threads() > 1 && ort_eval::can_overlap_leaf_inference();
    // All workers in a decision share the same read-only enemy weights.
    let enemy_snapshot = crate::enemy_bc::get_enemy_bc_snapshot();
    let model = enemy_snapshot.as_ref().map(|(m,t,p)| (m.as_ref(),*t,*p));
    let eval_leaf_jobs = |jobs: &mut Vec<LeafJob>, is_stage2: bool, cur_wall_cap: u64| -> bool {
        let trunc_mode = eff_leaf_mode == 3
            || eff_leaf_mode == 5
            || eff_leaf_mode == 6
            || (eff_leaf_mode == 4 && (!is_stage2 || w_blend > 0.0));
        let target_r_cut = (root_round + if is_stage2 { h_cut_s2 } else { h_cut_s1 }).min(playout_max_rounds);

        let t_sr = if prof_on { Some(Instant::now()) } else { None };
        jobs.par_iter_mut().for_each(|jb| {
            if jb.is_terminal {
                return;
            }
            if let Some((nu, ref cand)) = jb.extra_step {
                let extra_max_r = if jb.state.legacy_g82 { 24 } else { playout_max_rounds };
                let next_d = step_and_advance_to_next_decision(jb.state, nu, cand, fallback_regime, jb.enemy_regime, jb.sync_seed, false, extra_max_r, t0, cur_wall_cap);
                if let Some((na, na_min)) = next_d {
                    let rg = if na_min { jb.enemy_regime } else { fallback_regime };
                    finish_popped_actor_turn(jb.state, na, rg, jb.sync_seed);
                }
                let (e1, _) = is_battle_over(jb.state);
                if e1 {
                    jb.is_terminal = true;
                    jb.term_score = eval_battle_utility(jb.state, false);
                    jb.final_score = jb.term_score;
                    return;
                }
            }
            if eff_leaf_mode == 1 && leaf_horizon > 0 {
                let target_r = (jb.state.round + leaf_horizon).min(playout_max_rounds);
                let (_, sc_h, _) = playout_with_model(
                    jb.state,
                    fallback_regime,
                    jb.enemy_regime,
                    target_r,
                    jb.sync_seed,
                    Some(t0),
                    cur_wall_cap, model,
                );
                let (e2, _) = is_battle_over(jb.state);
                if e2 {
                    jb.is_terminal = true;
                    jb.term_score = sc_h;
                    jb.final_score = sc_h;
                } else if jb.state.round < target_r && (t0.elapsed().as_millis() as u64) >= cur_wall_cap {
                    jb.truncated = true;
                }
            } else if trunc_mode && target_r_cut > jb.state.round {
                let (_, sc_h, _) = playout_with_model(
                    jb.state,
                    fallback_regime,
                    jb.enemy_regime,
                    target_r_cut,
                    jb.sync_seed,
                    Some(t0),
                    cur_wall_cap, model,
                );
                let (e2, _) = is_battle_over(jb.state);
                if e2 || jb.state.round >= playout_max_rounds {
                    jb.is_terminal = true;
                    jb.term_score = sc_h;
                    jb.final_score = sc_h;
                } else if jb.state.round < target_r_cut && (t0.elapsed().as_millis() as u64) >= cur_wall_cap {
                    jb.truncated = true;
                }
            }
        });

        if let Some(ts) = t_sr {
            PROF_SHORT_ROLL_NS.fetch_add(ts.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
        }
        if (t0.elapsed().as_millis() as u64) >= cur_wall_cap {
            return false;
        }

        let t_lg = if prof_on { Some(Instant::now()) } else { None };
        let mut packed = None;
        if eff_leaf_mode == 1 || eff_leaf_mode == 2 || trunc_mode {
            let mut refs: Vec<&FlatBattleState> = Vec::with_capacity(jobs.len());
            let mut idxs: Vec<usize> = Vec::with_capacity(jobs.len());
            for (ji, jb) in jobs.iter().enumerate() {
                if !jb.is_terminal && !jb.truncated {
                    refs.push(jb.state);
                    idxs.push(ji);
                }
            }
            if !refs.is_empty() {
                let scores_opt = if overlap_hybrid && is_stage2
                    && refs.iter().all(|st| st.is_mirror || !st.use_u_pve)
                {
                    // Freeze masked inputs before any long rollout mutates a state.
                    // Indexed parallel collection preserves the original batch order.
                    let boards: Vec<_> = refs.par_iter().map(|st| extract_compact_board(st)).collect();
                    packed = Some((boards, std::mem::take(&mut idxs)));
                    None
                } else if trunc_mode {
                    batch_eval_leaf_scores_1b_ort(&refs)
                } else {
                    batch_eval_leaf_values_ort(&refs).map(|vs| vs.into_iter().map(value_to_bb_score).collect())
                };
                if let Some(scores) = scores_opt {
                    for (vi, &ji) in idxs.iter().enumerate() {
                        if vi < scores.len() {
                            jobs[ji].nn_val_opt = Some(scores[vi]);
                        }
                    }
                }
            }
        }

        if let Some(ts) = t_lg {
            PROF_LEAF_GPU_NS.fetch_add(ts.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
        }

        let stop_at_value = eff_leaf_mode == 1
            || eff_leaf_mode == 3
            || eff_leaf_mode == 5
            || eff_leaf_mode == 6
            || (eff_leaf_mode == 4 && !is_stage2);

        let t_lr = if prof_on { Some(Instant::now()) } else { None };
        let mut finish_jobs = || jobs.par_iter_mut().for_each(|jb| {
            if jb.is_terminal {
                jb.final_score = jb.term_score;
                return;
            }
            if jb.truncated {
                return;
            }
            if stop_at_value {
                if let Some(ns) = jb.nn_val_opt {
                    jb.final_score = ns;
                } else {
                    jb.truncated = true;
                }
                return;
            }
            let (_, sc_full, _) = playout_with_model(
                jb.state,
                fallback_regime,
                jb.enemy_regime,
                playout_max_rounds,
                jb.sync_seed,
                Some(t0),
                cur_wall_cap, model,
            );
            let (ended_f, _) = is_battle_over(jb.state);
            if !ended_f && jb.state.round < playout_max_rounds && (t0.elapsed().as_millis() as u64) >= cur_wall_cap {
                jb.truncated = true;
                return;
            }
            jb.term_score = sc_full;
            jb.final_score = sc_full;
        });
        if let Some((boards, idxs)) = packed {
            // Join within this wave. Nothing can run into the next decision.
            let n = boards.iter().map(|b| b.n_ent as usize).max().unwrap_or(1);
            let (values, ()) = rayon::join(|| eval_afterstate_values_1b(&boards, n), finish_jobs);
            if let Ok(vs) = values {
                for (ji, v) in idxs.into_iter().zip(vs) {
                    jobs[ji].nn_val_opt = Some(value_to_bb_score(v));
                }
            }
            // Account for the joined interval only once, including both branches.
            if let Some(ts) = t_lr {
                PROF_HYBRID_NS.fetch_add(ts.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
            }
        } else {
            finish_jobs();
            if let Some(ts) = t_lr {
                PROF_LONG_ROLL_NS.fetch_add(ts.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
            }
        }

        if (eff_leaf_mode == 2 || eff_leaf_mode == 4) && w_blend > 0.0 {
            let mut sum_shift = 0.0f64;
            let mut cnt_shift = 0u32;
            for jb in jobs.iter() {
                if !jb.is_terminal && !jb.truncated {
                    if let Some(ns) = jb.nn_val_opt {
                        sum_shift += (jb.term_score - ns) as f64;
                        cnt_shift += 1;
                    }
                }
            }
            let cv_shift = if cnt_shift > 0 { (sum_shift / (cnt_shift as f64)) as f32 } else { 0.0 };
            for jb in jobs.iter_mut() {
                if !jb.is_terminal && !jb.truncated {
                    if let Some(ns) = jb.nn_val_opt {
                        jb.final_score = (1.0 - w_blend) * jb.term_score + w_blend * (ns + cv_shift);
                    }
                }
            }
        }
        true
    };

    // =========================================================================
    // STAGE 1: SHARED-ARENA SYMMETRIC MULTI-PLY 4090-PRIOR TREE DISCOVERY
    // =========================================================================
    let mut s1_q_sum = vec![0.0f64; k];
    let mut s1_q_sq = vec![0.0f64; k];
    let mut s1_n = vec![0u32; k];
    let mut s1_tot = 0u32;

    // Gen 86 §2 Stage-2 Budget Focus: Stage 1 scans full K <= 32 with ~20-24% budget,
    // leaving ~76-80% simulation budget for Stage 2 Paired-CRN Top-6 verification (halving SE!).
    let stage1_budget_ms = compute_stage1_budget_ms(hard_ms, eff_leaf_mode, max_depth, sim_cap, wide_budget);
    let s1_max_waves: u32 = if max_depth <= 1 {
        0
    } else if eff_leaf_mode >= 3 {
        if wide_budget && hard_ms >= 600 { 48 } else if hard_ms >= 360 { 36 } else if hard_ms > 165 { 24 } else { 12 }
    } else if hard_ms >= 250 {
        20
    } else {
        10
    };
    // Visit every arm. Any remaining warm slots start again at the baseline.
    let mut prior_order: Vec<usize> = (0..k).collect();
    prior_order.sort_by(|&a, &b_i| {
        if a == 0 {
            std::cmp::Ordering::Less
        } else if b_i == 0 {
            std::cmp::Ordering::Greater
        } else {
            priors[b_i]
                .partial_cmp(&priors[a])
                .unwrap_or(std::cmp::Ordering::Equal)
                .then(a.cmp(&b_i))
        }
    });
    // Every root gets at least one real visit before prior-weighted selection.
    let warm_k = k.max(1);
    let s1_warm_waves: u32 = if hard_ms >= 220 {
        (((2 * warm_k) + batch_w - 1) / batch_w).max(1) as u32
    } else {
        warm_k.div_ceil(batch_w).max(1) as u32
    };

    let s1_sim_cap = if sim_cap >= 160 {
        (sim_cap / 5).max((warm_k * 2) as u32)
    } else if sim_cap > 0 {
        (sim_cap / 2).max(k as u32)
    } else {
        0
    };
    // One pool per decision. No allocation or lock is shared between active branches.
    let mut slots: Vec<Option<DescendResult>> =
        (0..batch_w.max(2 * n_pairs)).map(|_| None).collect();
    let stage1_clock = prof_on.then(Instant::now);
    for wave in 0..s1_max_waves {
        let elapsed_now = t0.elapsed().as_millis() as u64;
        if sim_cap == 0 && wave >= s1_warm_waves && elapsed_now >= stage1_budget_ms {
            break;
        }
        if s1_sim_cap > 0 && wave > 0 && s1_tot >= s1_sim_cap {
            break;
        }
        if elapsed_now >= eff_hard_ms {
            break;
        }

        // Assign `batch_w` workers across root arms (warm top `warm_k` first, then full-K PUCT!)
        let mut chosen_arms: Vec<usize> = Vec::with_capacity(batch_w);
        let mut vloss = vec![0u32; k];
        for wi in 0..batch_w {
            let a = if wave < s1_warm_waves {
                prior_order[((wave as usize) * batch_w + wi) % warm_k]
            } else {
                let tot_s = (s1_tot.max(1) as f64 + wi as f64).sqrt();
                let mut best_a = 0usize;
                let mut best_u = f64::NEG_INFINITY;
                let q_fb = if s1_n[0] > 0 { s1_q_sum[0] / (s1_n[0] as f64) } else { 0.0 };
                for arm in 0..k {
                    let na = s1_n[arm];
                    let eff_n = (na + vloss[arm]) as f64;
                    let qa = if na > 0 { s1_q_sum[arm] / (na as f64) } else { q_fb };
                    let u = c_puct_root * (priors[arm] as f64) * tot_s / (1.0 + eff_n);
                    if qa + u > best_u {
                        best_u = qa + u;
                        best_a = arm;
                    }
                }
                vloss[best_a] += 1;
                best_a
            };
            chosen_arms.push(a);
        }

        let slowest = std::sync::atomic::AtomicU64::new(0);
        let t_td1 = if prof_on { Some(Instant::now()) } else { None };
        // Parallel Rayon descent through shared `&arena` with worker-diversified internal c_puct (`20 / 32 / 48`)!
        let mut descended: Vec<DescendResult> = slots[..batch_w]
            .par_iter_mut().enumerate()
            .map(|(wi, slot)| {
                let _timer = prof_on.then(|| TaskClock { start: Instant::now(), longest_ns: &slowest });
                let traj_idx = (wave as usize) * batch_w + wi;
                let sync_seed = rng_seed
                    ^ ((traj_idx as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
                let bel = &beliefs[traj_idx % bel_len];
                let e_rg = resolve_enemy_regime(enemy_aggro_mode, traj_idx % nb);
                let c_int = match wi % 3 {
                    0 => 20.0f64,
                    1 => 32.0f64,
                    _ => 48.0f64,
                };
                descend_puct_to_frontier(slot.take(), &arena, bel, chosen_arms[wi], fallback_regime, e_rg, sync_seed, c_int, max_depth, false, enable_enemy_min_nodes, true, false, t0, eff_wall_cap_ms)
            })
            .collect();
        if let Some(ts) = t_td1 {
            use std::sync::atomic::Ordering::Relaxed;
            PROF_WAVES[0].fetch_add(1, Relaxed);
            PROF_SLOW_NS[0].fetch_add(slowest.load(Relaxed), Relaxed);
            PROF_TREE_DESC_NS.fetch_add(ts.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
        }

        if (t0.elapsed().as_millis() as u64) >= eff_wall_cap_ms {
            break;
        }

        // Deduplicate newly discovered `(parent_node, parent_arm, next_uid, is_min)` edges & batch-eval 4090 Policy Priors ONCE!
        let mut uniq_edges: Vec<(usize, usize, usize, bool, usize)> = Vec::with_capacity(batch_w); // (p_node, p_arm, next_uid, is_min, first_wi)
        for (wi, d) in descended.iter().enumerate() {
            if !d.is_terminal {
                if let Some((pn, pa, nu, is_min, _)) = d.pending_expand {
                    if !uniq_edges.iter().any(|&(epn, epa, enu, emin, _)| epn == pn && epa == pa && enu == nu && emin == is_min) {
                        uniq_edges.push((pn, pa, nu, is_min, wi));
                    }
                }
            }
        }
        let mut edge_priors: Vec<Option<Vec<f32>>> = vec![None; uniq_edges.len()];
        if has_pol && !uniq_edges.is_empty() && (t0.elapsed().as_millis() as u64) + 12 < eff_wall_cap_ms {
            // Gen 81 physical scheduling (ZERO ecosystem hardcoding):
            // 1. Only invoke in-tree NN on depth<=2 children, parent_visits>=6 hot branches, or Enemy HVT Min nodes.
            // 2. Cap wave batch at 9 nodes / <=64 boards when N>32 (hits fast TRT B=64 bucket), 18 nodes / <=128 boards when N<=32!
            let mut ranked_e: Vec<(u32, usize)> = uniq_edges
                .iter()
                .enumerate()
                .filter(|&(_, &(pn, pa, _, is_min, wi))| {
                    let child_d = descended[wi].depth.saturating_add(1);
                    child_d <= eff_int_nn_depth && (is_min || child_d <= 2 || arena[pn].visits[pa] >= 6)
                })
                .map(|(ei, &(pn, pa, _, is_min, wi))| {
                    let prio = arena[pn].visits[pa] + if descended[wi].depth <= 1 { 100 } else { 0 } + if is_min { 50 } else { 0 };
                    (prio, ei)
                })
                .collect();
            ranked_e.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(&b.1)));
            let mut nn_eidxs: Vec<usize> = Vec::with_capacity(ranked_e.len().min(max_wave_nn_nodes));
            let mut prior_reqs: Vec<(&FlatBattleState, usize, &[CandidateAction], bool)> =
                Vec::with_capacity(ranked_e.len().min(max_wave_nn_nodes));
            let mut boards_acc = 0usize;
            for &(_, ei) in ranked_e.iter().take(max_wave_nn_nodes) {
                let (_, _, nu, is_min, wi) = uniq_edges[ei];
                let cc = descended[wi].pending_expand.as_ref().unwrap().4.as_slice();
                let need_b = 1 + cc.len().min(MAX_NN_CANDS);
                if !prior_reqs.is_empty() && boards_acc + need_b > max_wave_nn_boards {
                    break;
                }
                boards_acc += need_b;
                nn_eidxs.push(ei);
                prior_reqs.push((&descended[wi].state, nu, cc, is_min));
            }
            if !prior_reqs.is_empty() {
                let t_tg = if prof_on { Some(Instant::now()) } else { None };
                if let Some(mut gp) = batch_eval_policy_priors_ort(&prior_reqs) {
                    for (ri, p) in gp.drain(..).enumerate() {
                        if ri < nn_eidxs.len() {
                            edge_priors[nn_eidxs[ri]] = Some(p);
                        }
                    }
                }
                if let Some(ts) = t_tg {
                    PROF_TREE_GPU_NS.fetch_add(ts.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
                }
            }
        }

        // Install unique new Max (`K <= 5`) and Enemy HVT Min (`base + Top-2 NN counter-actions`) `PuctNode`s into shared `arena`
        let mut edge_child_idx: Vec<usize> = Vec::with_capacity(uniq_edges.len());
        for (ei, &(pn, pa, nu, is_min, wi)) in uniq_edges.iter().enumerate() {
            let child_idx = if let Some(ex) = arena[pn].children[pa] {
                if arena[ex].matches_activation(&descended[wi].state, nu, is_min) {
                    ex
                } else if arena.len() < 448 {
                    let idx = arena.len();
                    let raw_cc = descended[wi].pending_expand.as_ref().unwrap().4.clone();
                    let (cc_use, pr_use) = if is_min && raw_cc.len() > 3 {
                        // Select enemy baseline `arm 0` + Top-2 deadliest counter-actions ranked by perspective-flipped 4090 NN!
                        let mut scored: Vec<(f32, usize)> = (1..raw_cc.len())
                            .map(|ci| {
                                let p_sc = edge_priors[ei]
                                    .as_ref()
                                    .and_then(|pv| pv.get(ci).copied())
                                    .unwrap_or_else(|| (raw_cc[ci].prio_q as f32) * 0.01);
                                (p_sc, ci)
                            })
                            .collect();
                        scored.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal).then(a.1.cmp(&b.1)));
                        let mut c_out = Vec::with_capacity(3);
                        let mut p_out = Vec::with_capacity(3);
                        c_out.push(raw_cc[0]);
                        p_out.push(edge_priors[ei].as_ref().and_then(|pv| pv.first().copied()).unwrap_or(0.40));
                        for &(_, ci) in scored.iter().take(2) {
                            c_out.push(raw_cc[ci]);
                            p_out.push(edge_priors[ei].as_ref().and_then(|pv| pv.get(ci).copied()).unwrap_or(0.30));
                        }
                        (c_out, Some(p_out))
                    } else {
                        (raw_cc, edge_priors[ei].clone())
                    };
                    arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), is_min).at(&descended[wi].state));
                    if is_min { min_nodes_expanded += 1; }
                    arena[pn].children[pa] = Some(idx);
                    idx
                } else {
                    ex
                }
            } else if arena.len() < 448 {
                let idx = arena.len();
                let raw_cc = descended[wi].pending_expand.as_ref().unwrap().4.clone();
                let (cc_use, pr_use) = if is_min && raw_cc.len() > 3 {
                    let mut scored: Vec<(f32, usize)> = (1..raw_cc.len())
                        .map(|ci| {
                            let p_sc = edge_priors[ei]
                                .as_ref()
                                .and_then(|pv| pv.get(ci).copied())
                                .unwrap_or_else(|| (raw_cc[ci].prio_q as f32) * 0.01);
                            (p_sc, ci)
                        })
                        .collect();
                    scored.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal).then(a.1.cmp(&b.1)));
                    let mut c_out = Vec::with_capacity(3);
                    let mut p_out = Vec::with_capacity(3);
                    c_out.push(raw_cc[0]);
                    p_out.push(edge_priors[ei].as_ref().and_then(|pv| pv.first().copied()).unwrap_or(0.40));
                    for &(_, ci) in scored.iter().take(2) {
                        c_out.push(raw_cc[ci]);
                        p_out.push(edge_priors[ei].as_ref().and_then(|pv| pv.get(ci).copied()).unwrap_or(0.30));
                    }
                    (c_out, Some(p_out))
                } else {
                    (raw_cc, edge_priors[ei].clone())
                };
                arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), is_min).at(&descended[wi].state));
                if is_min { min_nodes_expanded += 1; }
                arena[pn].children[pa] = Some(idx);
                idx
            } else {
                0
            };
            edge_child_idx.push(child_idx);
        }

        let mut jobs: Vec<LeafJob> = Vec::with_capacity(batch_w);
        for (wi, d) in descended.iter_mut().enumerate() {
            let traj_idx = (wave as usize) * batch_w + wi;
            let sync_seed = rng_seed
                ^ ((traj_idx as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
            let e_rg = resolve_enemy_regime(enemy_aggro_mode, traj_idx % nb);
            let mut extra_step: Option<(usize, CandidateAction)> = None;
            if !d.is_terminal {
                if let Some((pn, pa, nu, is_min, _)) = d.pending_expand.take() {
                    if let Some(pos) = uniq_edges.iter().position(|&(epn, epa, enu, emin, _)| epn == pn && epa == pa && enu == nu && emin == is_min) {
                        let cidx = edge_child_idx[pos];
                        if cidx > 0 && cidx < arena.len() && arena[cidx].matches_activation(&d.state, nu, is_min) {
                            let c_arm = if wi % 2 == 0 {
                                arena[cidx].select_puct(28.0)
                            } else {
                                (wi / 2) % arena[cidx].cands.len()
                            };
                            let c_cand = arena[cidx].cands[c_arm];
                            d.path.push((cidx, c_arm));
                            d.depth += 1;
                            extra_step = Some((nu, c_cand));
                        }
                    }
                    if extra_step.is_none() {
                        let rg = if is_min { e_rg } else { fallback_regime };
                        finish_popped_actor_turn(&mut d.state, nu, rg, sync_seed);
                    }
                }
            }
            jobs.push(LeafJob {
                root_arm: chosen_arms[wi],
                sync_seed,
                enemy_regime: e_rg,
                state: &mut d.state,
                path: &d.path,
                depth: d.depth,
                is_terminal: d.is_terminal,
                term_score: d.term_score,
                extra_step,
                nn_val_opt: None,
                final_score: d.term_score,
                truncated: false,
            });
        }

        if !eval_leaf_jobs(&mut jobs, false, eff_wall_cap_ms) {
            break;
        }

        for jb in &jobs {
            if jb.truncated {
                continue;
            }
            let v = jb.final_score as f64;
            #[cfg(feature = "decision-trace")]
            super::wait_trace::record(jb.root_arm, 0, jb.state, root_uid);
            for &(ni, ai) in jb.path {
                arena[ni].q_sum[ai] += v;
                arena[ni].q_sq[ai] += v * v;
                arena[ni].visits[ai] += 1;
                arena[ni].total_visits += 1;
            }
            total_sims += 1;
            max_d = max_d.max(jb.depth);
            s1_q_sum[jb.root_arm] += v;
            s1_q_sq[jb.root_arm] += v * v;
            s1_n[jb.root_arm] += 1;
            s1_tot += 1;
        }
        for (slot, result) in slots.iter_mut().zip(descended) {
            *slot = Some(result);
        }
    }

    // =========================================================================
    // STAGE 2: EXACT ZERO-BIAS PAIRED-CRN VERIFICATION (STAT-GATED EXPLOIT!)
    // =========================================================================
    if let Some(start) = stage1_clock {
        PROF_S1_TOTAL_NS.fetch_add(start.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
    }
    let stage2_clock = prof_on.then(Instant::now);
    let n_alt = k.saturating_sub(1);
    let s2_brake_slot = effective_s2_brake_slot();
    let s2_halving = effective_s2_halving();
    let max_contenders = if s2_halving {
        n_alt.min(if hard_ms >= 220 { 8 } else if hard_ms >= 130 { 6 } else { 5 })
    } else {
        n_alt.min(if hard_ms >= 220 { 6 } else if hard_ms >= 130 { 5 } else { 4 })
    };
    let s1_q_base: f64 = if s1_n[0] > 0 {
        s1_q_sum[0] / (s1_n[0] as f64)
    } else if s1_tot > 0 {
        s1_q_sum.iter().sum::<f64>() / (s1_tot as f64)
    } else {
        0.0
    };
    let mut scored_alts: Vec<(f64, usize)> = (1..k)
        .map(|a| {
            let na = s1_n[a];
            let sc = if na > 0 {
                let m = s1_q_sum[a] / (na as f64);
                let se = if na > 1 {
                    (((s1_q_sq[a] - (na as f64) * m * m) / ((na - 1) as f64)).max(0.0) / (na as f64)).sqrt()
                } else {
                    25.0
                };
                m + 0.90 * se + 20.0 * (priors[a] as f64)
            } else {
                s1_q_base - 8.0 + 35.0 * (priors[a] as f64)
            };
            (sc, a)
        })
        .collect();
    scored_alts.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
    let mut contenders: Vec<usize> = select_stage2_contenders(&cands, &scored_alts, max_contenders, s2_brake_slot);
    // A strong short-horizon result warrants a paired test, not a veto of
    // the original contenders. Apply the same rule regardless of action type.
    let compare_orders = !timing.is_empty() && !s2_halving && effective_s2_sym_crn()
        && eff_leaf_mode == 4 && hard_ms >= 130 && (sim_cap == 0 || sim_cap >= 448);
    if compare_orders && contenders.len() < n_alt {
        let mut total = vec![0.0f64;k];
        for row in timing.chunks_exact(k) {
            for (dest,&value) in total.iter_mut().zip(row) { *dest += f64::from(value); }
        }
        let best = (0..k).fold(0,|winner,i| if total[i] > total[winner] {i} else {winner});
        if best != 0 && !contenders.contains(&best) { contenders.push(best); }
    }
    let mut n_cont = contenders.len().max(1);
    let mut s2_halved = false;
    let cover = effective_s2_contact_coverage() && cover_contact && eff_leaf_mode == 4 && !s2_halving
        && !ort_eval::is_rayon_sampling_active();
    let s2_sym_crn = effective_s2_sym_crn();
    let s2_var_ucb = effective_s2_var_ucb();
    let early_floor = if compare_orders { (nb as u32).max(MIN_EB_PAIRS) }
                      else if cover { MIN_EB_PAIRS } else { 4 };

    let mut g_diff_sum = vec![0.0f64; k];
    let mut g_diff_sq = vec![0.0f64; k];
    let mut g_dwin_sum = vec![0.0f64; k];
    let mut g_dcd_sum = vec![0.0f64; k];
    let mut g_dcd_sq = vec![0.0f64; k];
    let mut g_pair_n = vec![0u32; k];
    let mut g_q0_sum = 0.0f64;
    let mut g_win0_sum = 0.0f64;
    let mut g_total_pairs = 0u32;

    let s2_max_waves_base: u32 = compute_s2_max_waves_base(hard_ms, crit_budget_ms, eff_leaf_mode, wide_budget);
    let s2_max_waves: u32 = if sim_cap > 0 {
        s2_max_waves_base.max((sim_cap / (n_pairs.max(1) as u32)) + 16)
    } else {
        s2_max_waves_base
    };
    let paired_min = if compare_orders { early_floor as usize } else { 3 };
    // For symmetric verification the baseline does not depend on the
    // challenger. Evaluate it once per common seed, then pair each challenger
    // with that exact state. Never share a trajectory across seeds or beliefs.
    let share_warm = compare_orders && n_cont > 1;
    let warm_rows = (2 * n_pairs / (n_cont + 1)).max(1);
    let s2_warm_waves: u32 = if share_warm { paired_min.div_ceil(warm_rows) }
        else { (paired_min * n_cont).div_ceil(n_pairs).max(1) } as u32;
    let t_s2 = Instant::now();
    // Precompute engaged unit count & active foes for dynamic critical-turn budget extension / wide-budget endgame early-stop
    let root_side_s2 = if root_uid < beliefs[0].n_actors { beliefs[0].actors[root_uid].side } else { 0 };
    let mut n_engaged_root = 0usize;
    let mut n_active_foes_root = 0usize;
    for i in 0..beliefs[0].n_actors {
        let a = &beliefs[0].actors[i];
        if a.alive() && !a.non_combatant() && a.tile >= 0 {
            if zoc_count_at(&beliefs[0], a.tile, a.side) >= 1 {
                n_engaged_root += 1;
            }
            if a.side != root_side_s2 && a.morale != MORALE_FLEEING {
                n_active_foes_root += 1;
            }
        }
    }
    let wide_core_hi = wide_budget && effective_wide_core_high_risk();
    let crit_eligible_ctx = if wide_budget {
        crit_budget_ms > hard_ms
            && k >= 4
            && ((root_round >= 2 && root_round <= 12) || n_engaged_root >= 4 || wide_core_hi)
    } else {
        crit_budget_ms > hard_ms
            && k >= 6
            && ((root_round >= 2 && root_round <= 6) || n_engaged_root >= 10)
    };
    let crit_gap_thr = if wide_core_hi { 5.5 } else { 4.0 };
    let crit_check_ms = if wide_budget {
        (hard_ms * 75 / 100).max(320)
    } else {
        (hard_ms * 80 / 100).max(330)
    };

    for wave in 0..s2_max_waves {
        // A two-entry [base, wait] root may have one proven transition.
        // Stage 1 still explores the continuations, but a paired trial
        // against the very same arm cannot provide comparative evidence.
        if contenders.is_empty() { break; }
        let elapsed_now = t0.elapsed().as_millis() as u64;
        let s2_elapsed = t_s2.elapsed().as_millis() as u64;
        // B5: In live wide-budget mode (`sim_cap == 0`), detect decisive endgame (`<= 5` active foes,
        // `base_win >= 90%`, negligible CoreDead delta `< 0.05`) so we don't trigger 3.4s critical extensions
        // or spin 10k+ sims over indistinguishable mop-up moves. Standard 500/1000ms & `sim_cap > 0` stay invariant.
        let wide_high_win_decided = if wide_budget
            && sim_cap == 0
            && n_active_foes_root <= 5
            && wave >= s2_warm_waves
            && g_total_pairs >= (n_cont as u32) * 8
        {
            let base_win_est = g_win0_sum / (g_pair_n[0].max(1) as f64);
            let mut max_abs_dcd = 0.0f64;
            for &a in &contenders {
                let na = g_pair_n[a];
                if na >= 4 {
                    max_abs_dcd = max_abs_dcd.max((g_dcd_sum[a] / (na as f64)).abs());
                }
            }
            base_win_est >= 0.90 && max_abs_dcd < 0.05
        } else {
            false
        };
        // Dynamic critical-turn budget extension: when top-2 utility gap is narrow near base budget end
        // on a contested turn, extend up to `critical_budget_ms` (945/975ms cap in standard mode, 3940/3975ms in wide mode).
        if !critical_ext && !wide_high_win_decided && crit_eligible_ctx && wave >= s2_warm_waves && elapsed_now >= crit_check_ms {
            let mut arm_means: Vec<f64> = Vec::with_capacity(n_cont + 1);
            if g_pair_n[0] >= 4 {
                arm_means.push(0.0);
            }
            for &a in &contenders {
                if g_pair_n[a] >= 4 {
                    arm_means.push(g_diff_sum[a] / (g_pair_n[a] as f64));
                }
            }
            if arm_means.len() >= 2 {
                arm_means.sort_by(|x, y| y.partial_cmp(x).unwrap_or(std::cmp::Ordering::Equal));
                if (arm_means[0] - arm_means[1]).abs() < crit_gap_thr {
                    critical_ext = true;
                    if wide_budget {
                        eff_hard_ms = crit_budget_ms.saturating_sub(60).clamp(hard_ms, 3940);
                        eff_wall_cap_ms = crit_budget_ms.saturating_sub(25).clamp(eff_wall_cap_ms, 3975);
                    } else {
                        eff_hard_ms = crit_budget_ms.saturating_sub(55).clamp(hard_ms, 945);
                        eff_wall_cap_ms = crit_budget_ms.saturating_sub(25).clamp(eff_wall_cap_ms, 975);
                    }
                }
            }
        }
        if wave > 0 && elapsed_now >= eff_hard_ms {
            break;
        }
        if sim_cap > 0 && wave > 0 && total_sims >= sim_cap {
            break;
        }

        // Gen 87 Pillar 3 #4 (B-Class): Sequential Halving (`Top-8 -> Top-3`) after first 25% Stage-2 budget!
        if s2_halving && !s2_halved && contenders.len() > 3 && wave >= s2_warm_waves {
            let should_halve = if sim_cap > 0 {
                let s2_budget_sims = sim_cap.saturating_sub(s1_tot).max(16);
                let s2_done_sims = g_total_pairs.saturating_add(g_pair_n[0]);
                s2_done_sims >= (s2_budget_sims / 4).max((contenders.len() as u32) * 4)
            } else {
                let s1_ms = elapsed_now.saturating_sub(s2_elapsed);
                let s2_budget_ms = eff_hard_ms.saturating_sub(s1_ms).max(40);
                s2_elapsed >= (s2_budget_ms / 4) || g_total_pairs >= (contenders.len() as u32) * 12
            };
            if should_halve {
                contenders = halve_stage2_contenders(&contenders, &g_diff_sum, &g_diff_sq, &g_pair_n, 3);
                n_cont = contenders.len().max(1);
                s2_halved = true;
            }
        }

        // Statistical Simple-Step Early Stop measured strictly on Stage-2 clock (`t_s2`)!
        // Ensures routine steps stop cleanly ONLY after real Stage-2 convergence (`min_cn >= 4, top_ucb >= 8`),
        // while contested tactical forks get full budget Paired-CRN verification!
        let early_min_ms = if hard_ms >= 145 { 35u64 } else { 18u64 };
        let early_win_ms = if hard_ms >= 145 { 55u64 } else { 28u64 };
        // In fixed-sim concurrent mode (`sim_cap > 0`), gate early-stop strictly by wave count (not wall-clock ms)
        // so 1-worker and 8-worker runs stay 100% deterministic and identical!
        let early_eligible = if s2_halving && !s2_halved {
            false
        } else if sim_cap > 0 {
            wave >= s2_warm_waves.max(4)
        } else if eff_leaf_mode >= 3 {
            hard_ms >= 75 && wave >= s2_warm_waves.max(3) && s2_elapsed >= early_min_ms
        } else {
            hard_ms >= 145 && wave >= s2_warm_waves.max(4) && s2_elapsed >= 35
        };
        if early_eligible {
            let mut min_cn = u32::MAX;
            let mut max_ucb = f64::NEG_INFINITY;
            let mut max_ucb_a = contenders[0];
            let mut best_a1 = contenders[0];
            let mut best_m1 = f64::NEG_INFINITY;
            let mut best_se1 = 999.0f64;
            let mut best_m2 = f64::NEG_INFINITY;
            let mut best_se2 = 999.0f64;
            for &a in &contenders {
                let na = g_pair_n[a];
                if na < min_cn { min_cn = na; }
                if na >= 4 {
                    let nf = na as f64;
                    let md = g_diff_sum[a] / nf;
                    let vd = ((g_diff_sq[a] - nf * md * md) / (nf - 1.0)).max(0.0);
                    let se = (vd / nf).sqrt();
                    let ucb = md + 1.28 * se;
                    if ucb > max_ucb {
                        max_ucb = ucb;
                        max_ucb_a = a;
                    }
                    if md > best_m1 {
                        best_m2 = best_m1;
                        best_se2 = best_se1;
                        best_m1 = md;
                        best_se1 = se;
                        best_a1 = a;
                    } else if md > best_m2 {
                        best_m2 = md;
                        best_se2 = se;
                    }
                }
            }
            // Zero-regret routine early stop: lowered UCB ceiling (`< 0.8`) for Gen 86 low-threshold EB gate!
            if min_cn >= early_floor && g_pair_n[max_ucb_a] >= MIN_EB_PAIRS && max_ucb < 0.8 {
                break;
            }
            if (sim_cap > 0 || s2_elapsed >= early_win_ms) && min_cn >= early_floor && g_pair_n[best_a1] >= 18 && (best_m1 - 1.96 * best_se1) >= 16.0 {
                let beats_second = if n_cont <= 1 {
                    true
                } else {
                    let comb_se = (best_se1 * best_se1 + best_se2 * best_se2).sqrt();
                    (best_m1 - best_m2) >= 1.75 * comb_se + 4.0
                };
                if beats_second {
                    break;
                }
            }
            // B5: Tightened wide-budget early-stop when win probability >= 90% and <= 5 active foes remain.
            if wide_high_win_decided && s2_elapsed >= 120 && min_cn >= early_floor {
                if max_ucb < 3.0 {
                    break;
                }
                if g_pair_n[best_a1] >= 12 && (best_m1 - 1.28 * best_se1) >= 4.0 {
                    let beats_second_hw = if n_cont <= 1 {
                        true
                    } else {
                        let comb_se = (best_se1 * best_se1 + best_se2 * best_se2).sqrt();
                        (best_m1 - best_m2) >= 1.25 * comb_se + 2.0
                    };
                    if beats_second_hw {
                        break;
                    }
                }
            }
        }

        let shared = share_warm && wave < s2_warm_waves;
        let width = if shared { n_cont + 1 } else { 2 };
        let rows = if shared { warm_rows } else { n_pairs };
        let trials = rows * (width - 1);
        let mut chosen_alts = Vec::with_capacity(trials);
        let mut vloss = vec![0u32; k];
        for pi in 0..trials {
            if shared {
                chosen_alts.push(contenders[pi % n_cont]);
                continue;
            }
            if cover && wave >= s2_warm_waves && pi < n_pairs / 2 {
                if let Some(a) = coverage_slot(&contenders, &g_pair_n, &vloss) {
                    vloss[a] += 1;
                    chosen_alts.push(a);
                    continue;
                }
            }
            let alt = if wave < s2_warm_waves {
                contenders[((wave as usize) * n_pairs + pi) % n_cont]
            } else {
                let tot_s = (g_total_pairs.max(1) as f64 + pi as f64).sqrt();
                let mut best_a = contenders[0];
                let mut best_u = f64::NEG_INFINITY;
                for &a in &contenders {
                    let gn = g_pair_n[a];
                    let eff_n = (gn + vloss[a]) as f64;
                    let qd = if gn > 0 { g_diff_sum[a] / (gn as f64) } else { 0.0 };
                    let mut u = 45.0 * (priors[a] as f64) * tot_s / (1.0 + eff_n);
                    if s2_var_ucb && gn >= 2 {
                        let nf = gn as f64;
                        let vd = ((g_diff_sq[a] - nf * qd * qd) / (nf - 1.0)).max(0.0);
                        let se_eff = (vd / (eff_n.max(1.0))).sqrt();
                        u += 0.75 * se_eff;
                    }
                    if qd + u > best_u {
                        best_u = qd + u;
                        best_a = a;
                    }
                }
                vloss[best_a] += 1;
                best_a
            };
            chosen_alts.push(alt);
        }

        // Parallel Rayon paired `(arm 0 [EXPLOIT], alt [EXPLOIT])` descent on IDENTICAL `(belief, sync_seed)`
        // WITH Zero-Bias Symmetric Enemy HVT Min-Node Guard (arm 0 NEVER faces a stronger Min-node adversary on
        // the same HVT than alt does due to visit imbalance; alt's new Min nodes are probed & updated live!).
        let s2_allow_probe = !s2_sym_crn && enable_enemy_min_nodes && wave < s2_warm_waves;
        let assignment = |i: usize| {
            let row = i / width;
            let seat = i % width;
            let sample = (wave as usize) * rows + row;
            let arm = if seat == 0 { 0 } else { chosen_alts[row * (width-1) + seat - 1] };
            let seed = rng_seed ^ ((sample as u64 + 10001).wrapping_mul(104_729));
            (arm, sample, seed, resolve_enemy_regime(enemy_aggro_mode, sample % nb))
        };
        let slowest = std::sync::atomic::AtomicU64::new(0);
        let t_td2 = if prof_on { Some(Instant::now()) } else { None };
        // The first job in every row is the reference. All challengers in
        // the row use its belief, opponent and seed, never its mutable state.
        let mut descended: Vec<DescendResult> = slots[..rows * width]
            .par_iter_mut().enumerate()
            .map(|(index, slot)| {
                let _timer = prof_on.then(|| TaskClock { start: Instant::now(), longest_ns: &slowest });
                let (arm, sample, sync_seed, e_rg) = assignment(index);
                let bel = &beliefs[sample % bel_len];
                if s2_sym_crn {
                    return descend_stage2_symmetric(slot.take(), bel, root_uid, arm, &cands[arm], fallback_regime, sync_seed);
                }
                // Symmetry Guard: if arm 0 and alt both lead to the SAME Enemy HVT Min node, hold arm 0's Min-node
                // deviation until alt's matching Min node is also matured (`total_visits >= 6`).
                let alt = chosen_alts[index / 2];
                let is_alt = index % 2 != 0;
                let mut allow_min = enable_enemy_min_nodes;
                if !is_alt && enable_enemy_min_nodes {
                    if let (Some(c0), Some(ca)) = (arena[0].children[0], arena[0].children[alt]) {
                        if arena[c0].is_min_node && arena[ca].is_min_node
                            && arena[c0].actor_uid == arena[ca].actor_uid
                            && arena[c0].activation == arena[ca].activation
                            && arena[ca].total_visits < 6
                        {
                            allow_min = false;
                        }
                    }
                }
                descend_puct_to_frontier(
                    slot.take(), &arena, bel, arm, fallback_regime, e_rg, sync_seed, 0.0, max_depth, true,
                    enable_enemy_min_nodes, allow_min, s2_allow_probe, t0, eff_wall_cap_ms,
                )
            })
            .collect();
        if let Some(ts) = t_td2 {
            use std::sync::atomic::Ordering::Relaxed;
            PROF_WAVES[1].fetch_add(1, Relaxed);
            PROF_SLOW_NS[1].fetch_add(slowest.load(Relaxed), Relaxed);
            PROF_TREE_DESC_NS.fetch_add(ts.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
        }

        if (t0.elapsed().as_millis() as u64) >= eff_wall_cap_ms {
            break;
        }

        // Install any newly discovered Enemy HVT Min nodes during Stage-2 warmup (using perspective-flipped 4090 Top-2!)
        if s2_allow_probe {
            let mut uniq_min: Vec<(usize, usize, usize, usize, bool)> = Vec::new(); // (pn, pa, nu, pi, is_alt)
            for (pi, [d0, da]) in descended.as_chunks::<2>().0.iter().enumerate() {
                for (is_alt, d) in [(false, d0), (true, da)] {
                    if !d.is_terminal {
                        if let Some((pn, pa, nu, true, _)) = d.pending_expand {
                            if !uniq_min.iter().any(|&(epn, epa, enu, _, _)| epn == pn && epa == pa && enu == nu) {
                                uniq_min.push((pn, pa, nu, pi, is_alt));
                            }
                        }
                    }
                }
            }
            if !uniq_min.is_empty() {
                let mut m_priors: Vec<Option<Vec<f32>>> = vec![None; uniq_min.len()];
                if has_pol && (t0.elapsed().as_millis() as u64) + 12 < eff_wall_cap_ms {
                    let mut nn_midxs: Vec<usize> = Vec::with_capacity(uniq_min.len().min(max_wave_nn_nodes));
                    let mut reqs: Vec<(&FlatBattleState, usize, &[CandidateAction], bool)> =
                        Vec::with_capacity(uniq_min.len().min(max_wave_nn_nodes));
                    let mut boards_acc = 0usize;
                    for (ei, &(_, _, nu, pi, is_alt)) in uniq_min.iter().enumerate() {
                        if nn_midxs.len() >= max_wave_nn_nodes {
                            break;
                        }
                        let d_ref = &descended[2 * pi + usize::from(is_alt)];
                        if d_ref.depth.saturating_add(1) <= eff_int_nn_depth {
                            let cc = d_ref.pending_expand.as_ref().unwrap().4.as_slice();
                            let need_b = 1 + cc.len().min(MAX_NN_CANDS);
                            if !reqs.is_empty() && boards_acc + need_b > max_wave_nn_boards {
                                break;
                            }
                            boards_acc += need_b;
                            nn_midxs.push(ei);
                            reqs.push((&d_ref.state, nu, cc, true));
                        }
                    }
                    if !reqs.is_empty() {
                        if let Some(mut gp) = batch_eval_policy_priors_ort(&reqs) {
                            for (ri, p) in gp.drain(..).enumerate() {
                                if ri < nn_midxs.len() { m_priors[nn_midxs[ri]] = Some(p); }
                            }
                        }
                    }
                }
                for (ei, &(pn, pa, nu, pi, is_alt)) in uniq_min.iter().enumerate() {
                    if arena.len() < 448 && arena[pn].children[pa].is_none() {
                        let d_ref = &descended[2 * pi + usize::from(is_alt)];
                        let raw_cc = d_ref.pending_expand.as_ref().unwrap().4.clone();
                        let (cc_use, pr_use) = if raw_cc.len() > 3 {
                            let mut scored: Vec<(f32, usize)> = (1..raw_cc.len())
                                .map(|ci| {
                                    let p_sc = m_priors[ei].as_ref().and_then(|pv| pv.get(ci).copied())
                                        .unwrap_or_else(|| (raw_cc[ci].prio_q as f32) * 0.01);
                                    (p_sc, ci)
                                })
                                .collect();
                            scored.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal).then(a.1.cmp(&b.1)));
                            let mut c_out = Vec::with_capacity(3);
                            let mut p_out = Vec::with_capacity(3);
                            c_out.push(raw_cc[0]);
                            p_out.push(m_priors[ei].as_ref().and_then(|pv| pv.first().copied()).unwrap_or(0.40));
                            for &(_, ci) in scored.iter().take(2) {
                                c_out.push(raw_cc[ci]);
                                p_out.push(m_priors[ei].as_ref().and_then(|pv| pv.get(ci).copied()).unwrap_or(0.30));
                            }
                            (c_out, Some(p_out))
                        } else {
                            (raw_cc, m_priors[ei].clone())
                        };
                        let idx = arena.len();
                        arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), true).at(&d_ref.state));
                        min_nodes_expanded += 1;
                        arena[pn].children[pa] = Some(idx);
                    }
                }
            }
        }

        let mut jobs: Vec<LeafJob> = Vec::with_capacity(descended.len());
        for (i,d) in descended.iter_mut().enumerate() {
            let (ra, _, sync_seed, e_rg) = assignment(i);
            let mut extra_step: Option<(usize, CandidateAction)> = None;
            if !d.is_terminal {
                if let Some((pn, pa, nu, true, _)) = d.pending_expand.take() {
                    if let Some(cidx) = arena[pn].children[pa].filter(|&idx| arena[idx].matches_activation(&d.state, nu, true)) {
                        let c_arm = arena[cidx].select_min_stage2(false, true);
                        d.path.push((cidx, c_arm));
                        d.depth += 1;
                        extra_step = Some((nu, arena[cidx].cands[c_arm]));
                    } else {
                        finish_popped_actor_turn(&mut d.state, nu, e_rg, sync_seed);
                    }
                }
            }
            jobs.push(LeafJob {
                root_arm: ra,
                sync_seed,
                enemy_regime: e_rg,
                state: &mut d.state,
                path: &d.path,
                depth: d.depth,
                is_terminal: d.is_terminal,
                term_score: d.term_score,
                extra_step,
                nn_val_opt: None,
                final_score: d.term_score,
                truncated: false,
            });
        }

        if !eval_leaf_jobs(&mut jobs, true, eff_wall_cap_ms) {
            break;
        }

        let mut last_reference = None;
        let mut reference_outcome = (false,-1,0.0);
        for pi in 0..trials {
            let index = pi / (width-1) * width;
            let j0 = &jobs[index];
            let ja = &jobs[index + 1 + pi % (width-1)];
            if j0.truncated || ja.truncated {
                continue;
            }
            let new_reference = last_reference != Some(index);
            last_reference = Some(index);
            let alt = chosen_alts[pi];
            debug_assert_eq!((j0.root_arm,ja.root_arm),(0,alt));
            debug_assert_eq!(j0.sync_seed,ja.sync_seed);
            let v0 = j0.final_score as f64;
            let va = ja.final_score as f64;
            // Live-update visited Enemy HVT Min nodes symmetrically so both arm 0 and alt reach mature counter-play!
            for (jb, val) in [(j0, v0), (ja, va)] {
                if jb.root_arm == 0 && !new_reference { continue; }
                #[cfg(feature = "decision-trace")]
                super::wait_trace::record(jb.root_arm, 1, jb.state, root_uid);
                for &(ni, ai) in jb.path {
                    if ni > 0 && arena[ni].is_min_node {
                        arena[ni].q_sum[ai] += val;
                        arena[ni].q_sq[ai] += val * val;
                        arena[ni].visits[ai] += 1;
                        arena[ni].total_visits += 1;
                        if ai != 0 {
                            min_counter_activations += 1;
                        }
                    }
                }
            }
            let diff = va - v0;
            if new_reference {
                let (done,winner) = is_battle_over(j0.state);
                reference_outcome = (done,winner,crate::plan_b_eval::calc_core_dead_rs(j0.state, 0).2);
            }
            let (e0,w0,cd0) = reference_outcome;
            let (ea, wa) = is_battle_over(ja.state);
            let win_d = (if ea && wa == 0 { 1.0 } else { 0.0 }) - (if e0 && w0 == 0 { 1.0 } else { 0.0 });
            let (_, _, cda, _, _, _, _, _) = crate::plan_b_eval::calc_core_dead_rs(ja.state, 0);
            let dcd = cda - cd0;
            if new_reference {
                g_q0_sum += v0;
                if e0 && w0 == 0 { g_win0_sum += 1.0; }
                g_pair_n[0] += 1;
                total_sims += 1;
            }
            g_diff_sum[alt] += diff;
            g_diff_sq[alt] += diff * diff;
            g_dwin_sum[alt] += win_d;
            g_dcd_sum[alt] += dcd;
            g_dcd_sq[alt] += dcd * dcd;
            g_pair_n[alt] += 1;
            g_total_pairs += 1;
            total_sims += 1;
            max_d = max_d.max(j0.depth).max(ja.depth);
        }
        for (slot, result) in slots.iter_mut().zip(descended) {
            *slot = Some(result);
        }
    }

    if let Some(start) = stage2_clock {
        PROF_S2_TOTAL_NS.fetch_add(start.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
    }
    let mut cand_q = vec![0.0f32; k];
    let mut cand_diff = vec![0.0f32; k];
    let mut cand_se = vec![0.0f32; k];
    let mut cand_lcb = vec![0.0f32; k];
    let mut cand_dwin = vec![0.0f32; k];
    let mut cand_dcd = vec![0.0f32; k];
    let mut cand_dcd_se = vec![0.0f32; k];
    let mut visits = vec![0u32; k];
    let mut best_idx = 0usize;
    let mut best_lcb = 0.0f32;
    let q0 = if g_pair_n[0] > 0 {
        (g_q0_sum / (g_pair_n[0] as f64)) as f32
    } else if s1_n[0] > 0 {
        (s1_q_sum[0] / (s1_n[0] as f64)) as f32
    } else {
        0.0f32
    };
    cand_q[0] = q0;
    visits[0] = g_pair_n[0].max(s1_n[0]);

    for ci in 1..k {
        if g_pair_n[ci] >= 2 {
            let n = g_pair_n[ci] as f64;
            let mean_d = g_diff_sum[ci] / n;
            let var_d = ((g_diff_sq[ci] - n * mean_d * mean_d) / (n - 1.0)).max(0.0);
            let se_d = (var_d / n).sqrt();
            let lcb = (mean_d - 0.85 * se_d) as f32;
            cand_diff[ci] = mean_d as f32;
            cand_se[ci] = se_d as f32;
            cand_lcb[ci] = lcb;
            cand_q[ci] = q0 + (mean_d as f32);
            let mean_dw = g_dwin_sum[ci] / n;
            let mean_cd = g_dcd_sum[ci] / n;
            let var_cd = ((g_dcd_sq[ci] - n * mean_cd * mean_cd) / (n - 1.0)).max(0.0);
            cand_dwin[ci] = mean_dw as f32;
            cand_dcd[ci] = mean_cd as f32;
            cand_dcd_se[ci] = (var_cd / n).sqrt() as f32;
            visits[ci] = g_pair_n[ci];
            if lcb > best_lcb {
                best_lcb = lcb;
                best_idx = ci;
            }
        } else {
            let q_s1 = if s1_n[ci] > 0 { (s1_q_sum[ci] / (s1_n[ci] as f64)) as f32 } else { q0 - 25.0 };
            let md = (q_s1 - q0).min(-1.0);
            cand_diff[ci] = md;
            cand_se[ci] = 45.0;
            cand_lcb[ci] = md - 45.0;
            cand_q[ci] = q_s1;
            visits[ci] = s1_n[ci];
        }
    }

    // Every tree edge completes or defers the entire current activation.
    // Even the same actor in the child is a later slot. The decision layer
    // probes the post-first-action board for affordable same-slot commands.
    let root_follow_ups = Vec::new();

    ISMCTSResult {
        best_idx,
        best_cand: cands[best_idx],
        cands: cands.to_vec(),
        cand_q,
        cand_diff,
        cand_se,
        cand_lcb,
        cand_visits: visits,
        cand_dwin,
        cand_dcd,
        cand_dcd_se,
        total_sims,
        max_depth_reached: max_d,
        min_nodes_expanded,
        min_counter_activations,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        root_priors: None,
        root_v_pre: 0.0,
        root_nn_ms: 0.0,
        critical_ext,
        root_follow_ups,
    }
}

pub fn ismcts_search(
    state: &FlatBattleState,
    root_uid: usize,
    budget_ms: u64,
    n_beliefs: usize,
    cand_priors: Option<&[f32]>,
    fallback_regime: u8,
    rng_seed: u64,
    mode_macro: bool,
    leaf_blend_w: f32,
    leaf_horizon: u16,
    puct_max_depth: u8,
    leaf_mode: u8,
    use_internal_nn_priors: bool,
    enable_enemy_min_nodes: bool,
    internal_nn_max_depth: u8,
    enemy_aggro_mode: u8,
) -> ISMCTSResult {
    let t0 = Instant::now();
    let hard_ms = if effective_wide_budget() {
        budget_ms.clamp(5, 3950)
    } else {
        budget_ms.clamp(5, 980) // Supports <=500ms routine & <=1000ms critical budgets
    };

    // Zero-copy public-observation root view shared across candidate generation, root NN priors, and search!
    let root_timer = super::profile::start();
    let root_view = PublicBoardView::from_state(state);
    let eff_k = effective_max_cands(state);
    let mut cands: Vec<CandidateAction> = if mode_macro {
        let rt = if root_uid < state.n_actors && !root_view.is_stripped_enemy(root_uid) {
            state.actors[root_uid].tile
        } else {
            0
        };
        (0..4u8).map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: rt, target_uid: -1, prio_q: 100 }).collect()
    } else {
        let c_state = root_view.as_public_state_for_cands();
        search_root_candidates(c_state.as_ref(), root_uid, eff_k)
    };
    super::profile::record(super::profile::Phase::RootCandidates, root_timer, cands.len());
    let k = cands.len().max(1);
    if k <= 1 {
        return ISMCTSResult {
            best_idx: 0,
            best_cand: cands[0],
            cands,
            cand_q: vec![0.0],
            cand_diff: vec![0.0],
            cand_se: vec![0.0],
            cand_lcb: vec![0.0],
            cand_visits: vec![1],
            cand_dwin: vec![0.0],
            cand_dcd: vec![0.0],
            cand_dcd_se: vec![0.0],
            total_sims: 0,
            max_depth_reached: 0,
            min_nodes_expanded: 0,
            min_counter_activations: 0,
            elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
            root_priors: Some(vec![1.0]),
            root_v_pre: 0.0,
            root_nn_ms: 0.0,
            critical_ext: false,
            root_follow_ups: Vec::new(),
        };
    }

    let nb = n_beliefs.clamp(2, 16);
    let beliefs: Vec<FlatBattleState> = if root_view.needs_fog_belief_sampling() {
        (0..nb)
            .map(|bi| {
                let bs = rng_seed ^ ((bi as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
                state.clone_public_belief(bs, true)
            })
            .collect()
    } else {
        // When fog rear-guard sampling cannot trigger (`!had_hidden || round > 4 || n_vis_e == 0`),
        // all `nb` beliefs are identical modulo `rng` (always overwritten by `fast_clone(sync_seed)`),
        // so materialize ONE public root state instead of `nb` redundant 55 KiB clones!
        vec![state.clone_public_belief(0, false)]
    };

    // Gen 83 Stage 2 / Gen 88.5 Item 1: Evaluate root afterstate priors directly on `&root_view` & `&cands`.
    let mut computed_root_priors: Option<Vec<f32>> = cand_priors.map(|p| p.to_vec());
    let mut computed_root_v: f32 = 0.0;
    let mut computed_nn_ms: f64 = 0.0;
    let compare_timing = !mode_macro && !state.is_mirror && cands.iter().any(|c| c.kind == 1);
    let alias_idx = if !mode_macro && beliefs.len() == 1 {
        root_alias(&beliefs[0], root_uid, fallback_regime, &cands)
    } else { None };
    let need_nn = cand_priors.is_none() && use_internal_nn_priors
        && has_afterstate_scorer() && ort_eval::has_afterstate_model();
    let mut timing = Vec::new();
    let mut evaluate = || {
        if need_nn {
            let t_nn = Instant::now();
            if let Ok((_, probs, v_pre, _, _, _, _)) =
                eval_afterstate_single_node_with_view(&root_view, root_uid, Some(&cands), fallback_regime, mode_macro, 1.15)
            {
                computed_nn_ms = t_nn.elapsed().as_secs_f64() * 1000.0;
                computed_root_v = v_pre;
                computed_root_priors = Some(probs);
            }
        }
    };
    if compare_timing && (need_nn || cand_priors.is_some()) {
        let mut unique = cands.clone();
        if let Some(i) = alias_idx { unique.remove(i); }
        // Keep the model call on the configured caller thread. Only the
        // independent CPU rollouts are moved onto the worker pool.
        rayon::in_place_scope(|scope| {
            scope.spawn(|_| {
                timing = super::timing::measure(&beliefs, nb, root_uid, &unique, fallback_regime, enemy_aggro_mode, rng_seed);
            });
            evaluate();
        });
    } else {
        evaluate();
    }

    if let Some(p) = computed_root_priors.as_mut() {
        if !p.is_empty() && p.len() < k {
            // The overflow action has no network logit. Use the neutral
            // mean probability, then normalize every arm together.
            p.resize(k, 1.0 / p.len() as f32);
            let sum = p.iter().sum::<f32>().max(1e-6);
            for prob in p { *prob /= sum; }
        }
    }
    // A sampled hidden formation can change the default strategy. Share
    // only on a single public position and keep slot zero as the baseline.
    if let Some(i) = alias_idx {
            if let Some(p) = computed_root_priors.as_mut() {
                if i < p.len() {
                    let alias = p.remove(i);
                    p[0] = p[0].max(alias);
                    let sum = p.iter().sum::<f32>().max(1e-6);
                    for prob in p { *prob /= sum; }
                }
            }
            #[cfg(feature = "decision-trace")]
            super::wait_trace::bind_base(cands[i]);
            cands.remove(i);
    }
    let k = cands.len();
    let mut priors: Vec<f32> = match computed_root_priors.as_deref() {
        Some(p) if !p.is_empty() => {
            let mut v = Vec::with_capacity(k);
            let mut s = 0.0f32;
            for i in 0..k {
                let pv = if i < p.len() {
                    p[i].max(0.02)
                } else {
                    ((cands[i].prio_q as f32 - 60.0).max(5.0) / 100.0).clamp(0.04, 0.25)
                };
                v.push(pv);
                s += pv;
            }
            for x in &mut v { *x /= s.max(1e-6); }
            v
        }
        _ => {
            let mut v = Vec::with_capacity(k);
            let mut s = 0.0f32;
            for c in &cands {
                let w = if c.kind == 0 { 1.35 } else { ((c.prio_q as f32 - 55.0).max(10.0) / 40.0).clamp(0.25, 1.50) };
                v.push(w);
                s += w;
            }
            for x in &mut v { *x /= s.max(1e-6); }
            v
        }
    };

    // === ATOMIC MODE: Gen 79/80 Wave-Batched Multi-Unit 4090-Prior Adversarial PUCT ===
    if !mode_macro {
        if !timing.is_empty() && computed_root_priors.is_some() {
            super::timing::reweight(&mut priors, &timing);
            #[cfg(feature = "decision-trace")]
            super::wait_trace::calibrated(&priors);
        }
        let mut out_res = run_wave_batched_puct_gen79(
            needs_contact_coverage_view(&root_view),
            &timing,
            &beliefs,
            nb,
            root_uid,
            &cands,
            &priors,
            fallback_regime,
            rng_seed,
            t0,
            hard_ms,
            leaf_mode,
            leaf_blend_w,
            leaf_horizon,
            puct_max_depth,
            use_internal_nn_priors,
            enable_enemy_min_nodes,
            internal_nn_max_depth,
            enemy_aggro_mode,
        );
        out_res.root_priors = computed_root_priors;
        out_res.root_v_pre = computed_root_v;
        out_res.root_nn_ms = computed_nn_ms;
        return out_res;
    }

    // === MACRO MODE (Gen 78 Phase 1): Synchronized Paired-CRN 4-Regime Belief-State PUCT Waves with Exact LCB ===
    let cur_rg = (fallback_regime as usize).min(k - 1);
    let mut q_sum = vec![0.0f64; k];
    let mut diff_sum = vec![0.0f64; k];
    let mut diff_sq = vec![0.0f64; k];
    let mut pair_n = vec![0u32; k];
    let mut visits = vec![0u32; k];
    let mut total_sims = 0u32;
    let mut wave = 0u64;

    // Fixed-count macro search must use the same safety deadline for the
    // warmup and every paired playout. A live deadline here changes the
    // sampled rounds with worker contention even at identical visit counts.
    let macro_sim_cap = effective_puct_sim_cap();
    let macro_hard_ms = if macro_sim_cap > 0 { 60_000 } else { hard_ms };
    let wall_cap_ms = if macro_sim_cap > 0 {
        macro_hard_ms
    } else if hard_ms <= 200 {
        (hard_ms + 24).min(215)
    } else if hard_ms <= 340 {
        (hard_ms + 10).min(350)
    } else {
        (hard_ms + 4).min(460)
    };
    let bel_len = beliefs.len().max(1);
    let warmup_n = if state.n_actors >= 24 { nb.min(6) } else { nb.min(8) };
    let warm_scores: Vec<f32> = (0..(k * warmup_n))
        .into_par_iter()
        .map(|idx| {
            let ci = idx / warmup_n;
            let ri = idx % warmup_n;
            let sync_seed = rng_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
            let e_rg = resolve_enemy_regime(enemy_aggro_mode, ri % nb);
            let mut b = beliefs[ri % bel_len].fast_clone(sync_seed);
            let (_, sc, _) = playout_battle_with_deadline(&mut b, ci as u8, e_rg, 25, sync_seed, Some(t0), wall_cap_ms);
            sc
        })
        .collect();
    for ri in 0..warmup_n {
        let sc_cur = warm_scores[cur_rg * warmup_n + ri] as f64;
        for ci in 0..k {
            let sc = warm_scores[ci * warmup_n + ri] as f64;
            q_sum[ci] += sc;
            visits[ci] += 1;
            total_sims += 1;
            if ci == cur_rg {
                pair_n[cur_rg] += 1;
            } else {
                let d = sc - sc_cur;
                diff_sum[ci] += d;
                diff_sq[ci] += d * d;
                pair_n[ci] += 1;
            }
        }
    }

    // 2. Paired-CRN PUCT waves: always pair `cur_rg` with the top UCB alternative on identical RNG & beliefs!
    let c_puct = 65.0f64;
    let batch_r = 12usize;
    let base_macro_sims: u32 = if hard_ms >= 280 { 960 } else { 576 };
    let max_macro_sims: u32 = if macro_sim_cap > 0 {
        base_macro_sims.min(macro_sim_cap.max(48))
    } else {
        base_macro_sims
    };
    while (t0.elapsed().as_millis() as u64) < macro_hard_ms && total_sims < max_macro_sims {
        wave += 1;
        let sqrt_n = (total_sims as f64).sqrt();
        let mut best_alt = (cur_rg + 1) % k;
        let mut best_u = -1e18f64;
        for ci in 0..k {
            if ci == cur_rg {
                continue;
            }
            let n_p = pair_n[ci].max(1) as f64;
            let qd = diff_sum[ci] / n_p;
            let u = c_puct * (priors[ci] as f64) * sqrt_n / (1.0 + n_p);
            if qd + u > best_u {
                best_u = qd + u;
                best_alt = ci;
            }
        }
        let pair_arms = [cur_rg, best_alt];
        let wave_scores: Vec<f32> = (0..(2 * batch_r))
            .into_par_iter()
            .map(|idx| {
                let ci = pair_arms[idx / batch_r];
                let ri = idx % batch_r;
                let bel_i = ((wave as usize) * 3 + ri) % nb;
                let sync_seed = rng_seed ^ ((wave * 29 + ri as u64 + 1).wrapping_mul(104_729));
                let e_rg = resolve_enemy_regime(enemy_aggro_mode, bel_i);
                let mut b = beliefs[bel_i % bel_len].fast_clone(sync_seed);
                let (_, sc, _) = playout_battle_with_deadline(&mut b, ci as u8, e_rg, 25, sync_seed, Some(t0), wall_cap_ms);
                sc
            })
            .collect();

        for ri in 0..batch_r {
            let sc_cur = wave_scores[ri] as f64;
            let sc_alt = wave_scores[batch_r + ri] as f64;
            q_sum[cur_rg] += sc_cur;
            visits[cur_rg] += 1;
            pair_n[cur_rg] += 1;
            q_sum[best_alt] += sc_alt;
            visits[best_alt] += 1;
            let d = sc_alt - sc_cur;
            diff_sum[best_alt] += d;
            diff_sq[best_alt] += d * d;
            pair_n[best_alt] += 1;
            total_sims += 2;
        }
    }

    let q_cur = (q_sum[cur_rg] / (visits[cur_rg].max(1) as f64)) as f32;
    let mut cand_q = vec![0.0f32; k];
    let mut cand_diff = vec![0.0f32; k];
    let mut cand_se = vec![0.0f32; k];
    let mut cand_lcb = vec![0.0f32; k];
    cand_q[cur_rg] = q_cur;
    let mut best_idx = cur_rg;
    let mut best_lcb = 0.0f32;
    for ci in 0..k {
        if ci == cur_rg {
            continue;
        }
        let n = pair_n[ci].max(1) as f64;
        let mean_d = diff_sum[ci] / n;
        let var_d = if n > 1.0 {
            ((diff_sq[ci] - n * mean_d * mean_d) / (n - 1.0)).max(0.0)
        } else {
            0.0
        };
        let se_d = (var_d / n).sqrt();
        let lcb = (mean_d - 0.85 * se_d) as f32;
        cand_diff[ci] = mean_d as f32;
        cand_se[ci] = se_d as f32;
        cand_lcb[ci] = lcb;
        cand_q[ci] = q_cur + (mean_d as f32);
        if lcb > best_lcb {
            best_lcb = lcb;
            best_idx = ci;
        }
    }

    ISMCTSResult {
        best_idx,
        best_cand: cands[best_idx],
        cands,
        cand_q,
        cand_diff,
        cand_se,
        cand_lcb,
        cand_visits: visits,
        cand_dwin: vec![0.0; k],
        cand_dcd: vec![0.0; k],
        cand_dcd_se: vec![0.0; k],
        total_sims,
        max_depth_reached: 1,
        min_nodes_expanded: 0,
        min_counter_activations: 0,
        elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
        root_priors: computed_root_priors,
        root_v_pre: computed_root_v,
        root_nn_ms: computed_nn_ms,
        critical_ext: false,
        root_follow_ups: Vec::new(),
    }
}

/// Single collected Phase D ranking training record (strictly public obs + exact CRN Q_1..K!).
pub struct RankingRecord {
    pub ent: Vec<f32>,
    pub pair: Vec<f32>,
    pub cand: Vec<f32>,
    pub glob: Vec<f32>,
    pub q_vals: [f32; MAX_NN_CANDS],
    pub n_valid: u8,
    pub is_macro: u8,
    pub n_valid_ent: u8,
}

/// Generate strictly-public CRN-labeled ranking samples across Train snapshots + Multi-Ecosystem ProcGen on 24 cores!
/// When `use_puct_policy` is true (Iter 3/4 Expert Iteration), advances trajectories via argmax-CRN decisions!
pub fn generate_ranking_records(
    train_states: &[FlatBattleState],
    n_procgen: usize,
    nodes_per_battle: usize,
    n_crn_rollouts: usize,
    base_seed: u64,
    use_puct_policy: bool,
) -> Vec<RankingRecord> {
    let total_jobs = train_states.len() + n_procgen;
    let records: Vec<Vec<RankingRecord>> = (0..total_jobs)
        .into_par_iter()
        .map(|job_i| {
            let jseed = base_seed ^ ((job_i as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
            let mut b = if job_i < train_states.len() {
                train_states[job_i].fast_clone(jseed)
            } else {
                let pi = job_i - train_states.len();
                let tier = (pi % 3) as u8;
                let p_style = ((pi / 3) % 6) as u8; // 0..3 PureLiving, 4 Full Pale Mentor, 5 True Mirror!
                let e_family = ((pi / 18) % 6) as u8;
                generate_procedural_battle(jseed, tier, p_style, e_family)
            };

            let mut rng = FastRng::new(jseed ^ 0x1234_5678);
            let mut local_recs = Vec::with_capacity(nodes_per_battle);
            let mut macro_done_rounds = 0u32;
            let mut explore_reg = (rng.next_u64() % 4) as u8;

            for _step_round in 0..14 {
                let (ended, _) = is_battle_over(&b);
                if ended || local_recs.len() >= nodes_per_battle {
                    break;
                }
                start_new_round(&mut b);
                while let Some(u16_id) = b.pop_tq() {
                    let (e2, _) = is_battle_over(&b);
                    if e2 || local_recs.len() >= nodes_per_battle {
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

                    let mut expert_cand_override: Option<CandidateAction> = None;

                    // Sample either a Macro Regime node OR an Atomic Candidate node (up to 6 arms, incl. Mentor!)
                    if b.actors[uid].side == 0 && local_recs.len() < nodes_per_battle {
                        let r_bit = 1u32 << (b.round.min(31));
                        let do_macro = (macro_done_rounds & r_bit) == 0 && (b.round <= 4 || b.round == 6 || b.round == 8 || rng.next_f32() < 0.25);
                        if do_macro {
                            macro_done_rounds |= r_bit;
                            let g = extract_public_graph(&b, uid, true);
                            let q4 = eval_regimes_crn_single(&b, n_crn_rollouts, 24, jseed ^ (b.round as u64 * 997));
                            let mut q6 = [0.0f32; MAX_NN_CANDS];
                            for ci in 0..4 { q6[ci] = q4[ci]; }
                            if use_puct_policy {
                                // Expert Iteration: shift active regime to CRN-optimal regime!
                                let mut best_r = 0usize;
                                for r in 1..4 { if q4[r] > q4[best_r] { best_r = r; } }
                                explore_reg = best_r as u8;
                            }
                            local_recs.push(RankingRecord {
                                ent: g.ent_feats,
                                pair: g.pair_feats,
                                cand: g.cand_feats,
                                glob: g.global_feats,
                                q_vals: q6,
                                n_valid: 4,
                                is_macro: 1,
                                n_valid_ent: g.n_valid_ent as u8,
                            });
                        } else if b.actors[uid].is_chief() || rng.next_f32() < 0.30 {
                            let g = extract_public_graph(&b, uid, false);
                            if g.n_valid_cands >= 2 {
                                let qs = eval_candidates_crn_single(&b, uid, &g.cands, explore_reg, n_crn_rollouts, 24, jseed ^ ((b.round as u64) * 313 + uid as u64));
                                let mut q6 = [0.0f32; MAX_NN_CANDS];
                                let mut best_ci = 0usize;
                                let mut q_min = 1e9f32;
                                let mut q_max = -1e9f32;
                                for ci in 0..g.n_valid_cands.min(MAX_NN_CANDS) {
                                    q6[ci] = qs[ci];
                                    if qs[ci] < q_min { q_min = qs[ci]; }
                                    if qs[ci] > q_max { q_max = qs[ci]; best_ci = ci; }
                                }
                                if use_puct_policy && best_ci != 0 && (q6[best_ci] - q6[0]) >= 8.0 {
                                    expert_cand_override = Some(g.cands[best_ci]);
                                }
                                if (q_max - q_min) >= 3.0 || rng.next_f32() < 0.25 {
                                    local_recs.push(RankingRecord {
                                        ent: g.ent_feats,
                                        pair: g.pair_feats,
                                        cand: g.cand_feats,
                                        glob: g.global_feats,
                                        q_vals: q6,
                                        n_valid: g.n_valid_cands as u8,
                                        is_macro: 0,
                                        n_valid_ent: g.n_valid_ent as u8,
                                    });
                                }
                            }
                        }
                    }

                    let rg = if b.actors[uid].side == 0 { explore_reg } else { REGIME_DEFAULT };
                    if let Some(ec) = expert_cand_override {
                        match execute_candidate_rs(&mut b, uid, &ec, rg) {
                            2 => { wait_actor_turn(&mut b, uid); continue; }
                            0 => { b.actors[uid].is_turn_done = 1; on_actor_turn_end(&mut b, uid); continue; }
                            _ => {}
                        }
                    }
                    let mut sf = 0;
                    let mut did_wait = false;
                    while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() && sf < 10 {
                        sf += 1;
                        match step_actor_regime(&mut b, uid, rg) {
                            2 => { wait_actor_turn(&mut b, uid); did_wait = true; break; }
                            0 => { b.actors[uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if !did_wait && b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 {
                        b.actors[uid].is_turn_done = 1;
                    }
                    if b.actors[uid].alive() && b.actors[uid].is_turn_done != 0 {
                        on_actor_turn_end(&mut b, uid);
                    }
                }
            }
            local_recs
        })
        .collect();

    records.into_iter().flatten().collect()
}

fn eval_regimes_crn_single(state: &FlatBattleState, n_rollouts: usize, max_rounds: u16, base_seed: u64) -> [f32; 4] {
    let mut out = [0.0f32; 4];
    for ri in 0..n_rollouts {
        let bseed = base_seed ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
        let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
        let bel = state.clone_public_belief(bseed, true);
        for rg in 0..4usize {
            let mut b = bel.fast_clone(sync_seed);
            let (_, sc, _) = playout_battle(&mut b, rg as u8, REGIME_DEFAULT, max_rounds, sync_seed);
            out[rg] += sc;
        }
    }
    let denom = n_rollouts.max(1) as f32;
    for rg in 0..4 {
        out[rg] /= denom;
    }
    out
}

fn eval_candidates_crn_single(
    state: &FlatBattleState,
    root_uid: usize,
    cands: &[CandidateAction],
    fallback_regime: u8,
    n_rollouts: usize,
    max_rounds: u16,
    base_seed: u64,
) -> Vec<f32> {
    let k = cands.len();
    let mut out = vec![0.0f32; k];
    for ri in 0..n_rollouts {
        let bseed = base_seed ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
        let sync_seed = base_seed ^ ((ri as u64 + 1).wrapping_mul(104_729));
        let bel = state.clone_public_belief(bseed, true);
        for ci in 0..k {
            let mut b = bel.fast_clone(sync_seed);
            if root_uid < b.n_actors && b.actors[root_uid].alive() {
                let res = execute_candidate_rs(&mut b, root_uid, &cands[ci], fallback_regime);
                if res == 2 { wait_actor_turn(&mut b, root_uid); }
                else if res == 0 { b.actors[root_uid].is_turn_done = 1; on_actor_turn_end(&mut b, root_uid); }
                else {
                    let mut sf = 0;
                    let mut did_wait = false;
                    while b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 && b.actors[root_uid].can_continue_turn() && sf < 8 {
                        sf += 1;
                        match step_actor_regime(&mut b, root_uid, fallback_regime) {
                            2 => { wait_actor_turn(&mut b, root_uid); did_wait = true; break; }
                            0 => { b.actors[root_uid].is_turn_done = 1; break; }
                            _ => {}
                        }
                    }
                    if !did_wait && b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done == 0 {
                        b.actors[root_uid].is_turn_done = 1;
                    }
                    if b.actors[root_uid].alive() && b.actors[root_uid].is_turn_done != 0 {
                        on_actor_turn_end(&mut b, root_uid);
                    }
                }
            }
            let (_, sc, _) = playout_battle(&mut b, fallback_regime, REGIME_DEFAULT, max_rounds, sync_seed);
            out[ci] += sc;
        }
    }
    let denom = n_rollouts.max(1) as f32;
    for v in &mut out {
        *v /= denom;
    }
    out
}

#[cfg(test)]
mod contact_coverage_tests {
    use super::super::config::{
        set_thread_puct_sim_cap, set_thread_s2_contact_coverage, set_thread_s2_sym_crn,
        set_thread_s2_var_ucb, set_thread_wide_budget,
    };
    use super::*;

    #[test]
    fn unfinished_pairs_get_one_slot_before_exploitation() {
        let arms = [1, 2, 3, 4];
        let counts = [95, 8, 7, 3, 77];
        let mut scheduled = [0; 5];
        assert_eq!(coverage_slot(&arms, &counts, &scheduled), Some(3));
        scheduled[3] = 1;
        assert_eq!(coverage_slot(&arms, &counts, &scheduled), Some(2));
        scheduled[2] = 1;
        assert_eq!(coverage_slot(&arms, &counts, &scheduled), None);
        // Failed or truncated work is not counted at the next wave.
        assert_eq!(coverage_slot(&arms, &counts, &[0; 5]), Some(3));
        assert_eq!(coverage_slot(&[1, 4], &counts, &[0; 5]), None);
    }

    #[test]
    fn contact_gate_ignores_hidden_enemy_roles_and_keeps_openings() {
        let mut st = crate::procgen::generate_procedural_battle(67123, 1, 0, 1);
        st.legacy_g82 = false;
        st.is_mirror = false;
        let friend = st.actors[..st.n_actors].iter().position(|a| a.side == 0 && a.alive()).unwrap();
        let enemy = st.actors[..st.n_actors].iter().position(|a| a.side == 1 && a.alive()).unwrap();
        let tile = st.actors[enemy].tile as usize;
        for a in &mut st.actors[..st.n_actors] {
            if a.side == 1 { a.flags2 &= !FL2_PUBLIC_VIS_ROUND; }
        }
        std::sync::Arc::make_mut(&mut st.map).hides_entity[tile] = 1;
        st.round = 5;
        let a = st.clone_public_belief(0, false);
        assert!(!a.actors[enemy].alive());
        st.actors[enemy].flags |= FL_IS_RANGED | FL_IS_BOW;
        let b = st.clone_public_belief(0, false);
        assert_eq!(needs_contact_coverage(&a), needs_contact_coverage(&b));
        assert_eq!(crate::plan_b_eval::effective_phase_eb_g_open(&a, friend),
                   crate::plan_b_eval::effective_phase_eb_g_open(&b, friend));
        st.actors[enemy].flags2 |= FL2_PUBLIC_VIS_ROUND;
        let mut revealed = st.clone_public_belief(0, false);
        revealed.round = 1;
        assert!(!needs_contact_coverage(&revealed));
        revealed.round = 5;
        for i in 0..revealed.n_actors {
            if i != enemy && revealed.actors[i].side == 1 { revealed.actors[i].flags &= !FL_ALIVE; }
        }
        assert!(needs_contact_coverage(&revealed));
        revealed.legacy_g82 = true;
        assert!(!needs_contact_coverage(&revealed));
    }

    #[test]
    fn s2_contact_coverage_and_sym_flags_toggle_cleanly() {
        let prev_cov = set_thread_s2_contact_coverage(true);
        assert!(effective_s2_contact_coverage());
        assert!(set_thread_s2_contact_coverage(false));
        assert!(!effective_s2_contact_coverage());
        set_thread_s2_contact_coverage(prev_cov);

        let prev_sym = set_thread_s2_sym_crn(false);
        assert!(!effective_s2_sym_crn());
        set_thread_s2_sym_crn(true);
        assert!(effective_s2_sym_crn());
        set_thread_s2_sym_crn(prev_sym);

        let prev_ucb = set_thread_s2_var_ucb(false);
        assert!(!effective_s2_var_ucb());
        set_thread_s2_var_ucb(true);
        assert!(effective_s2_var_ucb());
        set_thread_s2_var_ucb(prev_ucb);
    }

    #[test]
    fn reused_frontier_discards_flight_and_necromancy_state() {
        let mut source = crate::procgen::generate_procedural_battle(77123, 1, 0, 1);
        source.graves.barrows = Some(vec![42]);
        source.queued_shots = vec![(3, 2)];
        let mut state = Box::new(source.fast_clone(3));
        let address = state.as_ref() as *const _;
        let shots = state.queued_shots.as_ptr();
        let next = source.n_actors;
        state.actors[next] = state.actors[0];
        state.n_actors += 1;
        state.actors[next].flight.flags = 7;
        state.actors[0].flight.flags ^= 1;
        state.actors[0].mount.dur += 1;
        state.uc_infections.push((2, 3));
        state.miasma.push((4, 1, 2));
        state.corpse_gear_meta.push((5, Default::default()));
        state.corpse_raise_meta.push((5, 1, 2, 3));
        state.corpse_armor_parts[5][0] = 7;
        state.queued_shots[0].0 = 8;
        state.graves.infected.push((6, 7, 8));
        state.graves.barrows = None;
        let old = DescendResult { state, path: vec![(0, 4)], depth: 1, is_terminal: true,
            term_score: 2.0, pending_expand: None };
        let (b, path) = DescendResult::prepare(Some(old), &source, 123, 4);
        assert_eq!(address, b.as_ref() as *const _);
        assert_eq!(b.actors.len(), source.actors.len());
        assert_eq!(b.n_actors, source.n_actors);
        assert_eq!(shots, b.queued_shots.as_ptr());
        assert!(path.is_empty());
        assert_eq!(b.rng.state, source.fast_clone(123).rng.state);
        assert_eq!(b.actors[0].flight.flags, source.actors[0].flight.flags);
        assert_eq!(b.actors[0].mount.dur, source.actors[0].mount.dur);
        assert_eq!(b.uc_infections, source.uc_infections);
        assert_eq!(b.miasma, source.miasma);
        assert_eq!(b.corpse_gear_meta, source.corpse_gear_meta);
        assert_eq!(b.corpse_raise_meta, source.corpse_raise_meta);
        assert_eq!(b.corpse_armor_parts[5], source.corpse_armor_parts[5]);
        assert_eq!(b.queued_shots, source.queued_shots);
        assert_eq!(b.graves.infected, source.graves.infected);
        assert_eq!(b.graves.barrows, source.graves.barrows);
    }

    #[test]
    fn a_single_distinct_root_explores_without_pairing_with_itself() {
        let board = crate::procgen::generate_procedural_battle(77123, 1, 0, 1);
        let uid = board.actors[..board.n_actors].iter()
            .position(|a| a.side == 0 && a.alive() && !a.non_combatant()).unwrap();
        let arm = CandidateAction::new(0,board.actors[uid].tile,-1,100);
        let old = set_thread_puct_sim_cap(96);
        let result = run_wave_batched_puct_gen79(
            false,&[],&[board.clone_public_belief(0,false)],16,uid,&[arm],&[1.0],0,77123,
            Instant::now(),200,0,0.0,1,4,false,true,0,0);
        set_thread_puct_sim_cap(old);
        assert_eq!(result.cand_visits.len(),1);
        assert!(result.cand_visits[0] > 0 && result.cand_q[0].is_finite());
        assert_eq!(result.total_sims, result.cand_visits[0]);
    }

    #[test]
    fn s2_sym_crn_identical_root_action_has_zero_bias() {
        let mut st = crate::procgen::generate_procedural_battle(77123, 1, 0, 1);
        st.legacy_g82 = false;
        let root_uid = st.actors[..st.n_actors]
            .iter()
            .position(|a| a.side == 0 && a.alive() && !a.non_combatant())
            .unwrap();
        let pub_root = st.clone_public_belief(0, false);
        let base_c = CandidateAction { kind: 0, slot_idx: -1, dest_tile: -1, target_uid: -1, prio_q: 100 };
        let dup_c = base_c;
        let d0 = descend_stage2_symmetric(None, &pub_root, root_uid, 0, &base_c, 0, 1234567);
        let da = descend_stage2_symmetric(None, &pub_root, root_uid, 1, &dup_c, 0, 1234567);
        assert_eq!(d0.depth, 1);
        assert_eq!(da.depth, 1);
        assert_eq!(d0.is_terminal, da.is_terminal);
        assert_eq!(d0.term_score, da.term_score);
        assert_eq!(d0.state.actors[root_uid].tile, da.state.actors[root_uid].tile);
        assert_eq!(d0.state.actors[root_uid].ap, da.state.actors[root_uid].ap);
        assert_eq!(d0.state.actors[root_uid].hp, da.state.actors[root_uid].hp);
        // Full search with identical arm 0 and arm 1 under s2_sym_crn must yield zero paired diff & zero SE.
        let prev_sym = set_thread_s2_sym_crn(true);
        let prev_cap = set_thread_puct_sim_cap(96);
        let res = run_wave_batched_puct_gen79(
            false,
            &[],
            &[pub_root.clone(), pub_root.clone()],
            2,
            root_uid,
            &[base_c, dup_c],
            &[0.5, 0.5],
            0,
            77123,
            Instant::now(),
            200,
            0,
            0.0,
            1,
            4,
            false,
            true,
            0,
            0,
        );
        set_thread_puct_sim_cap(prev_cap);
        set_thread_s2_sym_crn(prev_sym);
        assert!(res.cand_visits[1] >= 8, "expected paired verification visits, got {}", res.cand_visits[1]);
        assert!(res.cand_diff[1].abs() < 1e-5, "identical root actions must have zero paired diff, got {}", res.cand_diff[1]);
        assert!(res.cand_se[1].abs() < 1e-5, "identical root actions must have zero paired SE, got {}", res.cand_se[1]);
        assert!(res.cand_dcd[1].abs() < 1e-5, "identical root actions must have zero core-dead delta, got {}", res.cand_dcd[1]);
    }

    #[test]
    fn wide_budget_clamps_lift_only_when_enabled() {
        // Default (wide_budget = false): exact legacy 500/1000ms caps preserved
        assert_eq!(compute_stage1_budget_ms(500, 4, 8, 0, false), 110);
        assert_eq!(compute_stage1_budget_ms(1200, 4, 8, 0, false), 110);
        assert_eq!(compute_s2_max_waves_base(500, 1000, 4, false), 240);
        assert_eq!(compute_s2_max_waves_base(700, 3400, 4, false), 240);

        // Wide budget enabled: Stage-1 budget scales cleanly to 220ms and Stage-2 wave cap scales up to 1200
        assert_eq!(compute_stage1_budget_ms(700, 4, 8, 0, true), 168);
        assert_eq!(compute_stage1_budget_ms(1200, 4, 8, 0, true), 220);
        assert_eq!(compute_s2_max_waves_base(700, 1450, 4, true), 483);
        assert_eq!(compute_s2_max_waves_base(700, 3400, 4, true), 1133);
        assert_eq!(compute_s2_max_waves_base(700, 4000, 4, true), 1200);

        let prev = set_thread_wide_budget(true, Some(3400), true);
        assert!(effective_wide_budget());
        assert_eq!(effective_crit_budget_override(), Some(3400));
        assert!(effective_wide_core_high_risk());
        assert_eq!(resolve_effective_crit_budget_ms(0, effective_crit_budget_override(), 1000), 3400);

        // Explicit Some(0) (Tier A fast small battle) must strictly disable extension instead of falling back to client 3400ms!
        let _ = set_thread_wide_budget(true, Some(0), false);
        assert_eq!(effective_crit_budget_override(), Some(0));
        assert_eq!(resolve_effective_crit_budget_ms(0, effective_crit_budget_override(), 3400), 0);
        assert_eq!(compute_s2_max_waves_base(260, resolve_effective_crit_budget_ms(0, Some(0), 3400), 4, true), 140);
        assert_eq!(compute_s2_max_waves_base(260, resolve_effective_crit_budget_ms(0, None, 3400), 4, true), 1133);

        // None inherits state.critical_budget_ms; sim_cap > 0 always forces 0.
        assert_eq!(resolve_effective_crit_budget_ms(0, None, 1000), 1000);
        assert_eq!(resolve_effective_crit_budget_ms(0, None, 3400), 3400);
        assert_eq!(resolve_effective_crit_budget_ms(1000, Some(3400), 3400), 0);

        set_thread_wide_budget(prev.0, prev.1, prev.2);
        assert!(!effective_wide_budget());
        assert_eq!(effective_crit_budget_override(), None);
        assert!(!effective_wide_core_high_risk());
    }
}
