//! Shared Plan B Decision Gating & Pure-Rust Full-Battle Evaluation Engine (`plan_b_eval`).
//!
//! Unifies live `plan_b_server.exe` and offline Gen 85 cross-origin evaluation onto ONE
//! Rust decision core (`decide_plan_b_on_state`) and ONE in-memory `FlatBattleState` engine:
//!   - Identical Stage-1 aligned physics (`[SkillSlot; 8]`, living 4-hex Banner aura, Top-20 live fixes)
//!   - Identical Enemy AI (`enemy_bc_v1.bin` mixed/pure, plus `aggro`/`default` robustness controls)
//!   - Identical macro-regime switching, Empirical-Bayes Pure Plan B, and Universal Adaptive Margin
//!   - Zero outer Python/JSON roundtrip overhead and zero Train-Serve/Eval divergence.

use crate::combat::*;
use crate::enemy_bc;
use crate::hex::zoc_count_at;
use crate::ort_eval;
use crate::policy::*;
use crate::search::{
    compute_g_open_from_state, compute_g_open_from_view, eval_afterstate_single_node_with_view,
    has_afterstate_scorer, ismcts_search, planb_profile_record_decision,
    set_thread_expected_afterstate_prior, set_thread_puct_sim_cap, set_thread_s2_brake_slot,
    set_thread_s2_contact_coverage, set_thread_s2_halving, set_thread_s2_sym_crn,
    set_thread_s2_var_ucb, set_thread_wide_budget, ISMCTSResult,
};
use crate::state::*;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Instant;

pub const ALL_REGIMES: [&str; 4] = [
    "R0_gen75_default",
    "R1_cover_screen",
    "R2_aggressive_hvt",
    "R3_counter_control",
];

pub const DEFAULT_LEAF_MODE: u8 = 4;
pub const DEFAULT_LEAF_BLEND_W: f32 = 0.25;
pub const DEFAULT_LEAF_HORIZON: u16 = 5;
pub const DEFAULT_PUCT_MAX_DEPTH: u8 = 6;
pub const DEFAULT_LIVE_PUCT_MAX_DEPTH: u8 = 8;
pub const DEFAULT_ENABLE_ENEMY_MIN_NODES: bool = true;
pub const DEFAULT_USE_INTERNAL_NN_PRIORS: bool = true;
pub const DEFAULT_NON_PALE_MACRO_MODE: &str = "off";
pub const DEFAULT_ATOMIC_ACCEPT_MARGIN: f64 = 7.6;
pub const DEFAULT_PALE_ACCEPT_MARGIN: f64 = 7.2;
pub const DEFAULT_PURE_PLAN_B_MODE: bool = false;
pub const DEFAULT_PURE_PLAN_B_TIE_EPS: f64 = 0.50;
pub const DEFAULT_USE_U_PVE: bool = false;
pub const DEFAULT_MAX_CANDS: i64 = 32;
pub const DEFAULT_CRITICAL_BUDGET_MS: i64 = 1000;
pub const DEFAULT_MENTOR_K_MULT: f64 = 1.65;
pub const DEFAULT_ENEMY_AGGRO_MODE: u8 = 0;
pub const DEFAULT_ENABLE_FAST_SCREEN: bool = false;
pub const DEFAULT_FAST_SCREEN_P0: f64 = 0.72;
pub const DEFAULT_FAST_SCREEN_P2_MAX: f64 = 0.24;
pub const DEFAULT_FAST_SCREEN_V_WIN: f64 = 0.925;
pub const DEFAULT_GATE_MODE: &str = "eb";
pub const DEFAULT_EB_Z: f64 = 0.75;
pub const DEFAULT_EB_MIN_ADV: f64 = 0.50;
pub const DEFAULT_S2_BRAKE_SLOT: bool = true;
pub const DEFAULT_S2_HALVING: bool = false;
pub const DEFAULT_S2_CONTACT_COVERAGE: bool = false;
pub const DEFAULT_S2_SYM_CRN: bool = true;
pub const DEFAULT_S2_VAR_UCB: bool = true;
pub const DEFAULT_CORE_TIEBREAK: bool = false;
pub const DEFAULT_PHASE_EB: bool = true;
pub const DEFAULT_WIDE_BUDGET: bool = false;
pub const DEFAULT_WIDE_ROUTINE_BUDGET_MS: i64 = 700;
pub const DEFAULT_WIDE_MID_CRIT_BUDGET_MS: u16 = 1450;
pub const DEFAULT_WIDE_HEAVY_CRIT_BUDGET_MS: u16 = 2800;
pub const DEFAULT_WIDE_HEAVY_CRISIS_BUDGET_MS: u16 = 3400;
pub const DEFAULT_WIDE_HEAVY_ENT_THRESHOLD: usize = 28;

/// Exact bitmask matching `plan_b_server.rs::PALE_JSON_KEYS` (14 Pale Sovereign active skills).
pub const SK_PALE_ACTOR_MASK: u64 = SK_MENTOR_MASK | SK_PALE_CORPSE_SHOT | SK_PALE_SOUL_STRIKE;

/// RAII guard restoring thread-local `TL_PUCT_SIM_CAP` cleanly even on unwind (thread-safe for concurrent battles!).
struct SimCapGuard {
    prev: u32,
}

impl SimCapGuard {
    fn new(cap: u32) -> Self {
        Self {
            prev: set_thread_puct_sim_cap(cap),
        }
    }
}

impl Drop for SimCapGuard {
    fn drop(&mut self) {
        let _ = set_thread_puct_sim_cap(self.prev);
    }
}

/// RAII guard restoring thread-local Stage-2 allocator flags cleanly even on unwind.
struct S2AllocGuard {
    prev_brake: bool,
    prev_halving: bool,
    prev_contact_coverage: bool,
    prev_sym_crn: bool,
    prev_var_ucb: bool,
}

impl S2AllocGuard {
    fn new(brake: bool, halving: bool, contact_coverage: bool, sym_crn: bool, var_ucb: bool) -> Self {
        Self {
            prev_brake: set_thread_s2_brake_slot(brake),
            prev_halving: set_thread_s2_halving(halving),
            prev_contact_coverage: set_thread_s2_contact_coverage(contact_coverage),
            prev_sym_crn: set_thread_s2_sym_crn(sym_crn),
            prev_var_ucb: set_thread_s2_var_ucb(var_ucb),
        }
    }
}

impl Drop for S2AllocGuard {
    fn drop(&mut self) {
        let _ = set_thread_s2_brake_slot(self.prev_brake);
        let _ = set_thread_s2_halving(self.prev_halving);
        let _ = set_thread_s2_contact_coverage(self.prev_contact_coverage);
        let _ = set_thread_s2_sym_crn(self.prev_sym_crn);
        let _ = set_thread_s2_var_ucb(self.prev_var_ucb);
    }
}

/// RAII guard restoring thread-local Track 2 tiered wide-budget overrides cleanly even on unwind.
struct WideBudgetGuard {
    prev: (bool, Option<u16>, bool),
}

impl WideBudgetGuard {
    fn new(wide: bool, crit_override_ms: Option<u16>, core_high_risk: bool) -> Self {
        Self {
            prev: set_thread_wide_budget(wide, crit_override_ms, core_high_risk),
        }
    }
}

impl Drop for WideBudgetGuard {
    fn drop(&mut self) {
        let _ = set_thread_wide_budget(self.prev.0, self.prev.1, self.prev.2);
    }
}

/// Resolve Track 2 tiered wide-budget `(routine_budget_ms, critical_budget_ms)` strictly from public board state:
/// - Tier A (small / clear skirmish): `260-400 ms` (early stop still exits in `200-400 ms` on easy turns of any size)
/// - Tier B (routine): `500-800 ms` (`700 ms` default)
/// - Tier C (small/mid contested, `n_alive_public <= 28`): extends dynamically up to `1450 ms` (`1000-1500 ms` band)
/// - Tier D (heavy board `n_alive_public > 28`): contested `2800 ms`, core-high-risk / crisis `3400 ms` (`2500-3500 ms` band)
#[inline]
pub fn resolve_tiered_wide_budget(
    base_budget_ms: i64,
    n_alive_public: usize,
    n_vis_foes: usize,
    is_core_high_risk: bool,
) -> (i64, u16) {
    if n_alive_public > DEFAULT_WIDE_HEAVY_ENT_THRESHOLD {
        let routine = base_budget_ms.clamp(550, 800);
        let crit = if is_core_high_risk {
            DEFAULT_WIDE_HEAVY_CRISIS_BUDGET_MS
        } else {
            DEFAULT_WIDE_HEAVY_CRIT_BUDGET_MS
        };
        return (routine, crit);
    }
    if !is_core_high_risk {
        if n_vis_foes <= 4 {
            return (base_budget_ms.min(260), 0);
        }
        if n_vis_foes <= 7 {
            return (base_budget_ms.min(400), 1100);
        }
    }
    let routine = base_budget_ms.clamp(500, 800);
    (routine, DEFAULT_WIDE_MID_CRIT_BUDGET_MS)
}

/// RAII guard restoring thread-local `TL_EXPECTED_AFTERSTATE_PRIOR` override cleanly even on unwind.
struct ExpectedAfterstateGuard {
    prev: Option<bool>,
}

impl ExpectedAfterstateGuard {
    fn new(enabled: Option<bool>) -> Self {
        Self {
            prev: set_thread_expected_afterstate_prior(enabled),
        }
    }
}

impl Drop for ExpectedAfterstateGuard {
    fn drop(&mut self) {
        let _ = set_thread_expected_afterstate_prior(self.prev);
    }
}

/// RAII guard toggling `ort_eval::CONCURRENT_BATCH_EVAL_ACTIVE` around multi-battle concurrent batches.
struct ConcurrentBatchGuard {
    prev: bool,
}

impl ConcurrentBatchGuard {
    fn new(active: bool) -> Self {
        Self {
            prev: ort_eval::set_concurrent_batch_eval_active(active),
        }
    }
}

impl Drop for ConcurrentBatchGuard {
    fn drop(&mut self) {
        let _ = ort_eval::set_concurrent_batch_eval_active(self.prev);
    }
}

#[inline]
pub fn is_pale_actor_rs(a: &FlatActor) -> bool {
    (a.skills & SK_PALE_ACTOR_MASK) != 0
}

#[inline]
pub fn is_pale_mentor_rs(a: &FlatActor) -> bool {
    (a.skills & (SK_MENTOR_MASK & !(SK_PALE_SOUL_CHAIN | SK_PALE_SOUL_BIND))) != 0
}

#[inline]
pub fn is_pale_company_rs(state: &FlatBattleState, side: u8) -> bool {
    if side == 0 && state.oath > 0 {
        return true;
    }
    for i in 0..state.n_actors {
        let a = &state.actors[i];
        if a.alive() && a.side == side && is_pale_actor_rs(a) {
            return true;
        }
    }
    false
}

#[inline]
pub fn is_pale_company_view(view: &PublicBoardView<'_>, side: u8) -> bool {
    let raw = view.raw;
    if side == 0 && raw.oath > 0 {
        return true;
    }
    for i in 0..raw.n_actors {
        if view.is_alive_public(i) {
            let a = &raw.actors[i];
            if a.side == side && is_pale_actor_rs(a) {
                return true;
            }
        }
    }
    false
}

/// Check if any living hostile combatant is outside Side-0 public vision (for R1 -> R2 fog reveal macro check).
pub fn has_undiscovered_enemy_rs(state: &FlatBattleState, side: u8) -> bool {
    for ei in 0..state.n_actors {
        let e = &state.actors[ei];
        if !e.alive() || e.non_combatant() || e.side == side || e.tile < 0 {
            continue;
        }
        if (e.flags2 & FL2_PUBLIC_VIS_ROUND) != 0 {
            continue;
        }
        let mut seen = false;
        for ai in 0..state.n_actors {
            let a = &state.actors[ai];
            if !a.alive() || a.side != side || a.tile < 0 {
                continue;
            }
            let d = state.map.tile_dist(a.tile, e.tile);
            let lvl_b = (state.map.levels[a.tile as usize] - state.map.levels[e.tile as usize]).max(0) as i32;
            let ev = (a.vision as i32).max(1) + lvl_b;
            if d <= ev && crate::hex::has_los(&state.map, a.tile, e.tile) {
                if state.map.hides_entity[e.tile as usize] == 0 || d <= 1 {
                    seen = true;
                    break;
                }
            }
        }
        if !seen {
            return true;
        }
    }
    false
}

/// Configuration for ONE Plan B decision call (shared 1:1 between `plan_b_server.rs` and `run_full_battle_rs`).
#[derive(Clone, Debug)]
pub struct PlanBDecisionConfig {
    pub budget_ms: i64,
    pub max_sims: u32,
    pub n_beliefs: usize,
    pub mode_macro: bool,
    pub fallback_regime: usize,
    pub rng_seed: u64,
    pub pure_plan_b_mode: bool,
    pub tie_eps: f64,
    pub accept_margin: f64,
    pub non_pale_macro_mode: String,
    pub leaf_mode: u8,
    pub leaf_blend_w: f32,
    pub leaf_horizon: u16,
    pub puct_max_depth: u8,
    pub use_internal_nn_priors: bool,
    pub enable_enemy_min_nodes: bool,
    pub enemy_aggro_mode: u8,
    pub mentor_k_mult: f64,
    pub ranker_ready: bool,
    pub scale_dynamic_budget: bool,
    pub is_crisis_override: bool,
    pub enable_fast_screen: bool,
    pub fast_screen_p0: f64,
    pub fast_screen_p2_max: f64,
    pub fast_screen_v_win: f64,
    pub gate_mode: String,
    pub eb_z: f64,
    pub eb_min_adv: f64,
    pub s2_brake_slot: bool,
    pub s2_halving: bool,
    pub s2_contact_coverage: bool,
    pub s2_sym_crn: bool,
    pub s2_var_ucb: bool,
    pub core_tiebreak: bool,
    pub phase_eb: bool,
    pub wide_budget: bool,
    pub capture_4table: bool,
    pub expected_afterstate: Option<bool>,
}

impl Default for PlanBDecisionConfig {
    fn default() -> Self {
        Self {
            budget_ms: 500,
            max_sims: 0,
            n_beliefs: 16,
            mode_macro: false,
            fallback_regime: 0,
            rng_seed: 79001,
            pure_plan_b_mode: DEFAULT_PURE_PLAN_B_MODE,
            tie_eps: DEFAULT_PURE_PLAN_B_TIE_EPS,
            accept_margin: DEFAULT_ATOMIC_ACCEPT_MARGIN,
            non_pale_macro_mode: "strict_lcb".to_string(),
            leaf_mode: DEFAULT_LEAF_MODE,
            leaf_blend_w: DEFAULT_LEAF_BLEND_W,
            leaf_horizon: DEFAULT_LEAF_HORIZON,
            puct_max_depth: DEFAULT_LIVE_PUCT_MAX_DEPTH,
            use_internal_nn_priors: DEFAULT_USE_INTERNAL_NN_PRIORS,
            enable_enemy_min_nodes: DEFAULT_ENABLE_ENEMY_MIN_NODES,
            enemy_aggro_mode: DEFAULT_ENEMY_AGGRO_MODE,
            mentor_k_mult: DEFAULT_MENTOR_K_MULT,
            ranker_ready: true,
            scale_dynamic_budget: true,
            is_crisis_override: false,
            enable_fast_screen: DEFAULT_ENABLE_FAST_SCREEN,
            fast_screen_p0: DEFAULT_FAST_SCREEN_P0,
            fast_screen_p2_max: DEFAULT_FAST_SCREEN_P2_MAX,
            fast_screen_v_win: DEFAULT_FAST_SCREEN_V_WIN,
            gate_mode: DEFAULT_GATE_MODE.to_string(),
            eb_z: DEFAULT_EB_Z,
            eb_min_adv: DEFAULT_EB_MIN_ADV,
            s2_brake_slot: DEFAULT_S2_BRAKE_SLOT,
            s2_halving: DEFAULT_S2_HALVING,
            s2_contact_coverage: DEFAULT_S2_CONTACT_COVERAGE,
            s2_sym_crn: DEFAULT_S2_SYM_CRN,
            s2_var_ucb: DEFAULT_S2_VAR_UCB,
            core_tiebreak: DEFAULT_CORE_TIEBREAK,
            phase_eb: DEFAULT_PHASE_EB,
            wide_budget: DEFAULT_WIDE_BUDGET,
            capture_4table: false,
            expected_afterstate: None,
        }
    }
}

/// Output of ONE Plan B decision call.
/// `#119`: Planning-time resource & conditional metadata for a same-turn PV `follow_up`.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct FollowUpPlanMeta {
    pub base_ap_no_refund: i16,
    pub base_fat_left_no_refund: i16,
    pub req_ap: i16,
    pub req_fat: i16,
    pub ap_deficit: i16,
    pub conditional: bool,
    pub requires_kill_refund: bool,
    pub probe_berserk_fired: bool,
}

#[derive(Clone, Debug)]
pub struct PlanBDecisionOutput {
    pub mode_macro: bool,
    pub regime_idx: usize,
    pub active_regime: &'static str,
    pub switched: bool,
    pub override_active: bool,
    pub consensus_top1: bool,
    pub fast_screened: bool,
    pub best_idx: usize,
    pub best_cand: CandidateAction,
    pub gap: f64,
    pub combined: Vec<f64>,
    pub cand_q: Vec<f64>,
    pub cand_visits: Vec<u32>,
    pub nn_probs: Option<Vec<f32>>,
    pub nn_val: f64,
    pub nn_ms: f64,
    pub total_sims: u32,
    pub max_depth_reached: u8,
    pub min_nodes_expanded: u32,
    pub critical_ext: bool,
    pub elapsed_ms: f64,
    pub eff_budget_ms: i64,
    pub pre_prune_cands: Vec<CandidateAction>,
    pub search_cands: Vec<CandidateAction>,
    // Gen 88 Scheme A: Materialized `base (kind=0)` concrete action, same-turn PV follow-up, and post-move park lock.
    pub base_materialized: bool,
    pub materialized_cand: Option<CandidateAction>,
    pub park_after_move: bool,
    pub follow_up: Option<(CandidateAction, u32, u32)>,
    pub follow_up_meta: FollowUpPlanMeta,
}

#[inline]
pub fn is_pure_move_cand_kind(kind: u8) -> bool {
    matches!(kind, 15 | 16 | 46 | 47 | 48 | 55 | 56)
}

#[inline]
pub fn is_pure_positioning_park_kind(kind: u8) -> bool {
    matches!(kind, 15 | 47 | 48 | 55 | 56)
}

/// Narrow Step 0.1(A) low-AP (`1..=3 AP`) fire-tile escape override applied AFTER `resolve_scheme_a_plan`
/// materializes `base`: if an unrooted, unengaged actor standing in fire would otherwise stall
/// (`base`/`wait`/`hold_pass`) or walk into fire while a safe non-fire pure move exists, select the best escape move.
fn try_low_ap_fire_escape_override(
    pub_st: &FlatBattleState,
    pub_view: &PublicBoardView<'_>,
    root_uid: usize,
    eff_cand: CandidateAction,
    cands: &[CandidateAction],
    cand_visits: &[u32],
    cand_q: &[f64],
) -> Option<usize> {
    if root_uid >= pub_st.n_actors {
        return None;
    }
    let ra = &pub_st.actors[root_uid];
    if !ra.alive()
        || ra.is_rooted()
        || ra.tile < 0
        || (ra.tile as usize) >= pub_st.map.n_tiles
        || (ra.effects2 & EFF2_IMM_FIRE) != 0
        || pub_st.fire_tile_turns[ra.tile as usize] == 0
        || pub_view.zoc_count_at(ra.tile, ra.side) != 0
        || !(1..=3).contains(&ra.ap)
    {
        return None;
    }
    let bad_eff = matches!(eff_cand.kind, 0 | 1 | HOLD_PASS_KIND)
        || (is_pure_move_cand_kind(eff_cand.kind)
            && (eff_cand.dest_tile < 0
                || (eff_cand.dest_tile as usize) >= pub_st.map.n_tiles
                || pub_st.fire_tile_turns[eff_cand.dest_tile as usize] > 0));
    if !bad_eff {
        return None;
    }
    let mut best_i: Option<usize> = None;
    let mut best_key: (bool, bool, f64, i16, i16) = (false, false, f64::NEG_INFINITY, i16::MIN, i16::MIN);
    for (i, &c) in cands.iter().enumerate().skip(1) {
        if !is_pure_move_cand_kind(c.kind)
            || c.dest_tile < 0
            || c.dest_tile == ra.tile
            || (c.dest_tile as usize) >= pub_st.map.n_tiles
            || pub_st.fire_tile_turns[c.dest_tile as usize] != 0
        {
            continue;
        }
        let is_ret = c.kind == MOVE_RETREAT_KIND;
        let visited = cand_visits.get(i).copied().unwrap_or(0) > 0;
        let q = if visited {
            cand_q
                .get(i)
                .copied()
                .filter(|v| v.is_finite())
                .unwrap_or(f64::NEG_INFINITY)
        } else {
            f64::NEG_INFINITY
        };
        let key = (is_ret, visited, q, c.prio_q, -c.dest_tile);
        let is_better = best_i.is_none()
            || key.0 > best_key.0
            || (key.0 == best_key.0
                && (key.1 > best_key.1
                    || (key.1 == best_key.1
                        && match key.2.total_cmp(&best_key.2) {
                            std::cmp::Ordering::Greater => true,
                            std::cmp::Ordering::Less => false,
                            std::cmp::Ordering::Equal => {
                                key.3 > best_key.3 || (key.3 == best_key.3 && key.4 > best_key.4)
                            }
                        })));
        if is_better {
            best_i = Some(i);
            best_key = key;
        }
    }
    best_i
}

#[inline]
pub fn is_safe_same_turn_followup_kind(kind: u8) -> bool {
    // Only single-step non-move actions (never chains a 2nd pure walk or full-AP Recover after moving).
    matches!(
        kind,
        1 | 3
            | 4
            | 5
            | 6
            | 7
            | 8
            | 9
            | 10
            | 11
            | 12
            | 13
            | 14
            | 17
            | 18
            | 32
            | 33
            | 34
            | 35
            | 37
            | 38
            | 39
            | 40
            | 41
            | 42
            | 43
            | 53
            | 57
            | 58
            | 60
            | 61
            | 62
            | 65
            | 66
            | 67
            | 68
            | 69
            | 83
            | 84
            | 85
            | 86
            | 87
            | 89
            | 93
            | 94
            | crate::policy::PALE_CORPSE_SHOT_KIND
    )
}

#[inline]
fn is_kill_capable_step1_kind(kind: u8) -> bool {
    matches!(
        kind,
        8 | 10
            | 17
            | 38
            | 39
            | 40
            | 41
            | 42
            | 52
            | 53
            | 54
            | 80
            | 81
            | 83
            | 89
            | 92
            | crate::policy::PALE_CORPSE_SHOT_KIND
    )
}

fn estimate_followup_ap_fat(post_st: &FlatBattleState, uid: usize, fc: &CandidateAction) -> (i16, i16) {
    if uid >= post_st.n_actors {
        return (-1, -1);
    }
    let a = &post_st.actors[uid];
    if matches!(fc.kind, 1 | 57) {
        return (0, 0);
    }
    if fc.kind == 54 {
        // Step-and-attack: combine reachable move cost + primary attack cost.
        let p = crate::combat::AttackProfile::primary_slot_of(a, fc.slot_idx);
        let (mv_ap, mv_fat) = if fc.dest_tile >= 0
            && fc.dest_tile != a.tile
            && (fc.dest_tile as usize) < post_st.map.n_tiles
        {
            let rg = crate::hex::compute_reachable(post_st, uid, a.ap_max);
            let du = fc.dest_tile as usize;
            if rg.best_ap[du] < 99 {
                (rg.best_ap[du], rg.best_fat[du])
            } else {
                (2, 4)
            }
        } else {
            (0, 0)
        };
        let fat = if a.uses_fatigue() { mv_fat + p.fat_cost } else { 0 };
        return (mv_ap + p.ap_cost, fat);
    }
    if fc.slot_idx >= 0 && (fc.slot_idx as usize) < (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
        let (ap_c, fat_c) = a.slot_ap_fat_by_idx(fc.slot_idx as usize);
        return (ap_c, if a.uses_fatigue() { fat_c } else { 0 });
    }
    match fc.kind {
        53 => {
            let p = crate::combat::AttackProfile::primary_slot_of(a, fc.slot_idx);
            (p.ap_cost, if a.uses_fatigue() { p.fat_cost } else { 0 })
        }
        3 => a.slot_ap_fat(SSID_INDOMITABLE, 5, 25),
        4 => a.slot_ap_fat(SSID_ADRENALINE, 1, 20),
        5 => {
            let (ap_c, fat_c) = crate::policy::shieldwall_costs(post_st, uid);
            (ap_c, if a.uses_fatigue() { fat_c } else { 0 })
        }
        58 => a.slot_ap_fat(SSID_RELOAD, 4, 20),
        43 => a.slot_ap_fat(SSID_RIPOSTE, 4, 25),
        14 => a.slot_ap_fat(SSID_ROTATION, 4, 25),
        93 => a.slot_ap_fat(SSID_RALLY, 5, 25),
        _ => (-1, -1),
    }
}

/// Gen 88 Scheme A helper: materialize `kind=0 (base)` and extract a validated same-turn PV `follow_up`
/// plus `#119` conditional kill-refund metadata & `park_after_move`.
pub(crate) fn resolve_scheme_a_plan(
    pub_state: &FlatBattleState,
    root_uid: usize,
    regime_idx: usize,
    override_active: bool,
    best_cand: CandidateAction,
    tree_follow_up: Option<(CandidateAction, u32, u32)>,
    rng_seed: u64,
) -> (bool, Option<CandidateAction>, bool, Option<(CandidateAction, u32, u32)>, FollowUpPlanMeta) {
    let default_meta = FollowUpPlanMeta {
        base_ap_no_refund: -1,
        base_fat_left_no_refund: -1,
        req_ap: -1,
        req_fat: -1,
        ap_deficit: 0,
        conditional: false,
        requires_kill_refund: false,
        probe_berserk_fired: false,
    };
    if root_uid >= pub_state.n_actors || !pub_state.actors[root_uid].alive() {
        return (false, None, false, None, default_meta);
    }
    let mut base_materialized = false;
    let mut materialized_cand: Option<CandidateAction> = None;
    if !override_active && best_cand.kind == 0 {
        if let Some(mc) = crate::policy::probe_regime_base_action(pub_state, root_uid, regime_idx as u8) {
            base_materialized = true;
            materialized_cand = Some(mc);
        }
    }
    let eff_cand = materialized_cand.unwrap_or(best_cand);
    let mut park_after_move = is_pure_positioning_park_kind(eff_cand.kind);
    let mut follow_up: Option<(CandidateAction, u32, u32)> = None;
    let mut follow_up_meta = default_meta;

    // Only extract a same-turn follow-up when step 1 is a concrete action that does NOT itself end/wait the turn
    // and the root actor is not a Pale Mentor / Ghost (keep Mentor spells single-step for fresh corpse/summon state).
    let ra = &pub_state.actors[root_uid];
    if eff_cand.kind != 0
        && !matches!(eff_cand.kind, 1 | 2 | 57 | 45 | 6 | 7 | 19 | 44 | 59 | 63 | 64 | 70 | 71)
        && !ra.is_pale_mentor()
        && (ra.flags2 & FL2_PALE_GHOST) == 0
    {
        let mut post1 = Box::new(pub_state.fast_clone(rng_seed ^ 0x5A5A_1111_2222_3333));
        let r1 = crate::policy::execute_candidate_rs(&mut post1, root_uid, &eff_cand, regime_idx as u8);
        // Deterministic no-kill-refund probe (blocks Berserk AP refund & Battle Flow fatigue refund).
        let mut post1_nr = Box::new(pub_state.fast_clone(rng_seed ^ 0x5A5A_1111_2222_3333));
        post1_nr.actors[root_uid].berserk_spent = 1;
        post1_nr.actors[root_uid].battle_flow_spent = 1;
        let r1_nr = crate::policy::execute_candidate_rs(&mut post1_nr, root_uid, &eff_cand, regime_idx as u8);
        let base_ap_nr = if r1_nr == 1 && post1_nr.actors[root_uid].alive() && post1_nr.actors[root_uid].is_turn_done == 0 {
            post1_nr.actors[root_uid].ap
        } else {
            0
        };
        let base_fat_left_nr = if r1_nr == 1 && post1_nr.actors[root_uid].alive() {
            (post1_nr.actors[root_uid].fat_max - post1_nr.actors[root_uid].fat).max(0)
        } else {
            0
        };
        let probe_bsk_fired = r1 == 1 && ra.berserk_spent == 0 && post1.actors[root_uid].berserk_spent != 0;
        let can_bsk_refund = (ra.perks & PERK_BERSERK) != 0
            && ra.berserk_spent == 0
            && is_kill_capable_step1_kind(eff_cand.kind);
        let max_bsk_gain = if can_bsk_refund { (ra.ap_max - base_ap_nr).clamp(0, 4) } else { 0 };

        let classify_fu = |probe_st: &FlatBattleState, fc: &CandidateAction| -> Option<FollowUpPlanMeta> {
            if fc.kind == 1 {
                let ra_nr = &post1_nr.actors[root_uid];
                let can_wait_nr = ra_nr.wait_spent == 0
                    && (base_ap_nr >= 2 || ra_nr.can_second_wind_wait());
                if !can_wait_nr {
                    return None;
                }
            }
            let (req_ap, req_fat) = estimate_followup_ap_fat(probe_st, root_uid, fc);
            let ap_def = if req_ap > 0 { (req_ap - base_ap_nr).max(0) } else { 0 };
            let fat_def = if req_fat > 0 && ra.uses_fatigue() {
                (req_fat - base_fat_left_nr).max(0)
            } else {
                0
            };
            let req_kill_ref = ap_def > 0 && can_bsk_refund && ap_def <= max_bsk_gain;
            // Reject impossible follow-ups whose AP deficit cannot even be covered by a real Berserk kill refund.
            if ap_def > 0 && !req_kill_ref {
                return None;
            }
            Some(FollowUpPlanMeta {
                base_ap_no_refund: base_ap_nr,
                base_fat_left_no_refund: base_fat_left_nr,
                req_ap,
                req_fat,
                ap_deficit: ap_def,
                conditional: ap_def > 0 || fat_def > 0 || req_kill_ref,
                requires_kill_refund: req_kill_ref,
                probe_berserk_fired: probe_bsk_fired,
            })
        };

        if r1 == 1 && post1.actors[root_uid].alive() && post1.actors[root_uid].tile >= 0 {
            let post_ap = post1.actors[root_uid].ap;
            let post_can_act = post_ap >= 2 || post1.actors[root_uid].can_second_wind_wait();
            if post_can_act {
                let mut picked: Option<((CandidateAction, u32, u32), FollowUpPlanMeta)> = None;
                if let Some((fc, fv, ftot)) = tree_follow_up {
                    if fc.kind != 0 && is_safe_same_turn_followup_kind(fc.kind) {
                        let tgt_ok = fc.target_uid < 0
                            || ((fc.target_uid as usize) < post1.n_actors
                                && post1.actors[fc.target_uid as usize].alive()
                                && post1.actors[fc.target_uid as usize].tile >= 0);
                        // Never emit bag:* follow-ups (bag swaps need 2 steps on their own)
                        let no_bag_disarm = !(fc.kind == 7 && (post1.actors[root_uid].skills & SK_DISARM) == 0);
                        let no_bag_net = !(fc.kind == 6 && (post1.actors[root_uid].skills & SK_THROW_NET) == 0);
                        if tgt_ok && no_bag_disarm && no_bag_net {
                            if let Some(meta) = classify_fu(&post1, &fc) {
                                picked = Some(((fc, fv, ftot), meta));
                            }
                        }
                    }
                }
                if picked.is_none() {
                    // Fallback: probe what `step_actor_regime` would do on the no-refund post-step1 state first
                    // (guarantees unconditional legality when step 1 does NOT kill!).
                    let probe_ref = if r1_nr == 1 && post1_nr.actors[root_uid].alive() {
                        post1_nr.as_ref()
                    } else {
                        post1.as_ref()
                    };
                    if let Some(mc2) = crate::policy::probe_regime_base_action(probe_ref, root_uid, regime_idx as u8) {
                        if is_safe_same_turn_followup_kind(mc2.kind) {
                            if let Some(meta) = classify_fu(probe_ref, &mc2) {
                                let (fv, ftot) = tree_follow_up.map_or((0, 0), |(_, v, t)| (v, t));
                                picked = Some(((mc2, fv, ftot), meta));
                            }
                        }
                    }
                }
                if let Some(((fc, fv, ftot), meta)) = picked {
                    follow_up = Some((fc, fv, ftot));
                    follow_up_meta = meta;
                    if is_pure_move_cand_kind(eff_cand.kind) && fc.kind != 1 {
                        park_after_move = true;
                    }
                }
            } else if is_pure_move_cand_kind(eff_cand.kind) {
                park_after_move = true;
            }
        }
    }
    (base_materialized, materialized_cand, park_after_move, follow_up, follow_up_meta)
}

/// Pure fast-screen eligibility helper (enforces all Gen 86 §2 safety valves; directly unit-testable!).
pub fn check_fast_screen_eligible(
    probs: &[f32],
    v_pre: f64,
    cand0_kind: u8,
    r_hp_pct: f64,
    adj_foes: usize,
    is_crisis: bool,
    is_mentor: bool,
    banner_morale_emergency: bool,
    min_ally_hp_pct: f64,
    p0_skip: f64,
    p2_max: f64,
    v_win: f64,
) -> bool {
    if probs.is_empty() {
        return false;
    }
    // Hard safety valves: NEVER skip PUCT on low HP, >=2 ZoC, crisis, Pale Mentor, Bannerman morale crisis, or irreversible kind=35/46
    if r_hp_pct < 0.55
        || adj_foes >= 2
        || is_crisis
        || is_mentor
        || banner_morale_emergency
        || matches!(cand0_kind, 35 | 46)
    {
        return false;
    }
    let p0 = probs[0] as f64;
    let p_second = probs[1..]
        .iter()
        .copied()
        .fold(0.0f32, f32::max) as f64;
    // Never skip engaged melee combat (`adj_foes >= 1`) via 1-ply prior; protect multi-unit focus-fire chains!
    let high_conf_base = adj_foes == 0 && p0 >= p0_skip && p_second <= p2_max;
    let locked_win = v_pre >= v_win && min_ally_hp_pct >= 0.45 && r_hp_pct >= 0.65;
    high_conf_base || locked_win
}

/// Pure Gen 86 Empirical-Bayes low-threshold contender selector (directly unit-testable!).
pub fn select_eb_contender(
    cand_diff: &[f64],
    cand_se: &[f64],
    cand_visits: &[u32],
    cand_kinds: &[u8],
    adj_unhold: bool,
    eb_z: f64,
    tie_eps: f64,
    eb_min_adv: f64,
) -> (usize, f64) {
    let k = cand_diff.len();
    if k < 2 {
        return (0, 0.0);
    }
    let mut tau_sum = 0.0f64;
    let mut tau_cnt = 0usize;
    for i in 1..k {
        if cand_visits.get(i).copied().unwrap_or(0) >= crate::search::MIN_EB_PAIRS {
            let d = cand_diff[i];
            let se = cand_se.get(i).copied().unwrap_or(0.0).max(0.35);
            tau_sum += (d * d - se * se).max(0.0);
            tau_cnt += 1;
        }
    }
    let tau_sq = if tau_cnt > 0 {
        (tau_sum / (tau_cnt as f64)).clamp(9.0, 400.0)
    } else {
        36.0
    };
    let mut best_idx = 0usize;
    let mut best_eb = 0.0f64;
    for i in 1..k {
        let v_cnt = cand_visits.get(i).copied().unwrap_or(0);
        if v_cnt < crate::search::MIN_EB_PAIRS {
            continue;
        }
        let d_i = cand_diff[i];
        let se_i = cand_se.get(i).copied().unwrap_or(99.0).max(0.35);
        let ck = cand_kinds.get(i).copied().unwrap_or(0);
        // Surgical Guard #3: adjacent Unhold strips Shieldwall via Fling Back
        if ck == 5 && adj_unhold && (d_i - 1.5 * se_i) <= 6.0 {
            continue;
        }
        if (d_i - eb_z * se_i) <= tie_eps {
            continue;
        }
        let nf = v_cnt as f64;
        let eb_i = d_i * (tau_sq / (tau_sq + se_i * se_i)) * (nf / (nf + 4.0));
        if eb_i > eb_min_adv && eb_i > best_eb + 1e-9 {
            best_eb = eb_i;
            best_idx = i;
        }
    }
    (best_idx, best_eb)
}

/// Near-tie core-preservation tie-breaker layered on top of `select_eb_contender` (PvE only; never alters Fair Mirror).
/// Does NOT globally inflate risk aversion:
/// - Rule 1: Among EB-passing alternatives within `2.5` EB pts of the leader and non-worse win-rate (`dwin >= leader - 0.015`),
///   prefer the contender with statistically lower paired-CRN core casualties (`dcd_gain >= 0.08` and `>= 1.0 * comb_se`).
/// - Rule 2: If a marginally-passing override (`best_eb <= 3.0`) yields no win-rate gain (`dwin <= 0.015`) while
///   significantly increasing core casualties vs `base (0)` (`dcd >= 0.08` and `dcd - 1.0 * se_dcd >= 0.04`), keep `base`.
pub fn select_eb_contender_with_core_tiebreak(
    cand_diff: &[f64],
    cand_se: &[f64],
    cand_visits: &[u32],
    cand_kinds: &[u8],
    cand_dwin: &[f64],
    cand_dcd: &[f64],
    cand_dcd_se: &[f64],
    adj_unhold: bool,
    eb_z: f64,
    tie_eps: f64,
    eb_min_adv: f64,
) -> (usize, f64) {
    let k = cand_diff.len();
    if k < 2 {
        return (0, 0.0);
    }
    let mut tau_sum = 0.0f64;
    let mut tau_cnt = 0usize;
    for i in 1..k {
        if cand_visits.get(i).copied().unwrap_or(0) >= crate::search::MIN_EB_PAIRS {
            let d = cand_diff[i];
            let se = cand_se.get(i).copied().unwrap_or(0.0).max(0.35);
            tau_sum += (d * d - se * se).max(0.0);
            tau_cnt += 1;
        }
    }
    let tau_sq = if tau_cnt > 0 {
        (tau_sum / (tau_cnt as f64)).clamp(9.0, 400.0)
    } else {
        36.0
    };
    let mut passed: Vec<(usize, f64)> = Vec::new();
    let mut best_idx = 0usize;
    let mut best_eb = 0.0f64;
    for i in 1..k {
        let v_cnt = cand_visits.get(i).copied().unwrap_or(0);
        if v_cnt < crate::search::MIN_EB_PAIRS {
            continue;
        }
        let d_i = cand_diff[i];
        let se_i = cand_se.get(i).copied().unwrap_or(99.0).max(0.35);
        let ck = cand_kinds.get(i).copied().unwrap_or(0);
        if ck == 5 && adj_unhold && (d_i - 1.5 * se_i) <= 6.0 {
            continue;
        }
        if (d_i - eb_z * se_i) <= tie_eps {
            continue;
        }
        let nf = v_cnt as f64;
        let eb_i = d_i * (tau_sq / (tau_sq + se_i * se_i)) * (nf / (nf + 4.0));
        if eb_i > eb_min_adv {
            passed.push((i, eb_i));
            if eb_i > best_eb + 1e-9 {
                best_eb = eb_i;
                best_idx = i;
            }
        }
    }
    if best_idx == 0 {
        return (0, 0.0);
    }
    let lead_dw = cand_dwin.get(best_idx).copied().unwrap_or(0.0);
    let lead_cd = cand_dcd.get(best_idx).copied().unwrap_or(0.0);
    let lead_cd_se = cand_dcd_se.get(best_idx).copied().unwrap_or(0.0);
    let mut chosen_idx = best_idx;
    let mut chosen_eb = best_eb;
    let mut chosen_cd = lead_cd;
    for &(j, eb_j) in &passed {
        if j == best_idx || (best_eb - eb_j) > 2.5 {
            continue;
        }
        let dw_j = cand_dwin.get(j).copied().unwrap_or(0.0);
        if dw_j < lead_dw - 0.015 {
            continue;
        }
        let cd_j = cand_dcd.get(j).copied().unwrap_or(0.0);
        let se_j = cand_dcd_se.get(j).copied().unwrap_or(0.0);
        let cd_gain = lead_cd - cd_j;
        let comb_se = lead_cd_se.hypot(se_j);
        if cd_gain >= 0.08 && cd_gain >= comb_se && cd_j < chosen_cd - 1e-9 {
            chosen_idx = j;
            chosen_eb = eb_j;
            chosen_cd = cd_j;
        }
    }
    let final_dw = cand_dwin.get(chosen_idx).copied().unwrap_or(0.0);
    let final_cd = cand_dcd.get(chosen_idx).copied().unwrap_or(0.0);
    let final_cd_se = cand_dcd_se.get(chosen_idx).copied().unwrap_or(0.0);
    if chosen_eb <= 3.0 && final_dw <= 0.015 && final_cd >= 0.08 && (final_cd - final_cd_se) >= 0.04 {
        return (0, 0.0);
    }
    (chosen_idx, chosen_eb)
}

/// Pure gating helper separated out so unit tests can verify gating directly as well as end-to-end.
/// Phase-adaptive EB opening tightness factor `go_eb in [0.0, 1.0]`:
/// - Tighten (`eb_z + 0.30*go`, `tie_eps + 0.50*go`, `eb_min_adv + 0.50*go`) ONLY during pure-melee PvE
///   pre-contact approaches so melee formations/high-ground ridges are protected from noisy overrides.
/// - In symmetric Fair Mirror (`state.is_mirror`), for our own ranged actors (`actor.is_ranged()`),
///   or when visible enemies field active ranged/artillery/caster threats (`>= 2` -> `0.0`; `1` -> `0.35 * go`),
///   keep agile `EB(0.75, 0.50, 0.50)` so ranged duels, cover dodges, and mirror opening tempo are never choked!
#[inline]
pub fn effective_phase_eb_g_open(state: &FlatBattleState, root_uid: usize) -> f64 {
    if state.is_mirror || root_uid >= state.n_actors {
        return 0.0;
    }
    let actor = &state.actors[root_uid];
    if actor.is_ranged() {
        return 0.0;
    }
    let my_side = actor.side;
    let mut foe_ranged_or_caster = 0u32;
    for j in 0..state.n_actors {
        let e = &state.actors[j];
        if !e.alive() || e.non_combatant() || e.side == my_side || e.tile < 0 || e.morale == MORALE_FLEEING {
            continue;
        }
        let is_proj_or_artillery = e.is_ranged()
            || e.is_immobile_mortar()
            || (e.flags2 & FL2_HAS_FIREARM) != 0
            || (e.skills & (SK_FIRE_HANDGONNE | SK_FIRE_MORTAR | SK_SHAMAN_ROOT | SK_INSECTS | SK_RAISE_UNDEAD)) != 0
            || e.has_skill_slot(SSID_MIASMA)
            || e.has_skill_slot(SSID_HORROR);
        if is_proj_or_artillery {
            foe_ranged_or_caster += 1;
            if foe_ranged_or_caster >= 2 {
                return 0.0;
            }
        }
    }
    let go = compute_g_open_from_state(state, my_side) as f64;
    if foe_ranged_or_caster == 1 {
        0.35 * go
    } else {
        go
    }
}

/// Zero-copy `PublicBoardView` mirror of `effective_phase_eb_g_open` (bit-for-bit identical!).
#[inline]
pub fn effective_phase_eb_g_open_view(view: &PublicBoardView<'_>, root_uid: usize) -> f64 {
    let raw = view.raw;
    if raw.is_mirror || root_uid >= raw.n_actors || view.is_stripped_enemy(root_uid) {
        return 0.0;
    }
    let actor = &raw.actors[root_uid];
    if actor.is_ranged() {
        return 0.0;
    }
    let my_side = actor.side;
    let mut foe_ranged_or_caster = 0u32;
    for j in 0..raw.n_actors {
        if !view.is_actor_visible(j) {
            continue;
        }
        let e = &raw.actors[j];
        if e.side == my_side || e.morale == MORALE_FLEEING {
            continue;
        }
        let is_proj_or_artillery = e.is_ranged()
            || e.is_immobile_mortar()
            || (e.flags2 & FL2_HAS_FIREARM) != 0
            || (e.skills & (SK_FIRE_HANDGONNE | SK_FIRE_MORTAR | SK_SHAMAN_ROOT | SK_INSECTS | SK_RAISE_UNDEAD)) != 0
            || e.has_skill_slot(SSID_MIASMA)
            || e.has_skill_slot(SSID_HORROR);
        if is_proj_or_artillery {
            foe_ranged_or_caster += 1;
            if foe_ranged_or_caster >= 2 {
                return 0.0;
            }
        }
    }
    let go = compute_g_open_from_view(view, my_side) as f64;
    if foe_ranged_or_caster == 1 {
        0.35 * go
    } else {
        go
    }
}

pub fn decide_plan_b_on_state(
    state: &FlatBattleState,
    root_uid: usize,
    cfg: &PlanBDecisionConfig,
) -> PlanBDecisionOutput {
    let t0 = Instant::now();
    let fallback_regime = cfg.fallback_regime.min(3);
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
            if want_root_screen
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
        nn_probs = res.root_priors.clone();
        nn_val = res.root_v_pre as f64;
        nn_ms = res.root_nn_ms;
    }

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

// =========================================================================
// Pure-Rust Full-Battle Evaluation Engine (`run_full_battle_rs`)
// =========================================================================

#[derive(Copy, Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EnemyRegimeMode {
    Ebc,
    EbcPure,
    Aggro,
    Default,
}

impl EnemyRegimeMode {
    pub fn from_str_opt(s: &str) -> Self {
        match s.trim().to_ascii_lowercase().as_str() {
            "ebc" => Self::Ebc,
            "ebc_pure" => Self::EbcPure,
            "aggro" => Self::Aggro,
            "default" => Self::Default,
            _ => Self::Ebc,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
pub struct BattleEvalConfig {
    pub arm: String, // "plana" or "planb"
    pub rust_budget_ms: i64,
    pub max_sims: u32,
    pub n_beliefs: usize,
    pub max_cands: u8,
    pub use_u_pve: bool,
    pub pure_plan_b_mode: bool,
    pub tie_eps: f64,
    pub atomic_accept_margin: f64,
    pub pale_accept_margin: f64,
    pub mentor_k_mult: f64,
    pub leaf_mode: u8,
    pub leaf_blend_w: f32,
    pub leaf_horizon: u16,
    pub puct_max_depth: u8,
    pub non_pale_macro_mode: String,
    pub dynamic_critical_budget: bool,
    pub critical_rust_budget_ms: u16,
    pub max_rounds: u16,
    pub search_max_round: u16,
    pub enemy_regime: String, // "ebc" | "ebc_pure" | "aggro" | "default"
    pub search_enemy_aggro_mode: u8,
    pub enable_macro_regime: bool,
    pub enable_micro_search: bool,
    pub broad_atomic_triggers: bool,
    pub scale_dynamic_budget: bool,
    pub g82_living_tactics: bool,
    pub g83_tac_mask: u8,
    pub enable_fast_screen: bool,
    pub fast_screen_p0: f64,
    pub fast_screen_p2_max: f64,
    pub fast_screen_v_win: f64,
    pub gate_mode: String,
    pub eb_z: f64,
    pub eb_min_adv: f64,
    pub s2_brake_slot: bool,
    pub s2_halving: bool,
    pub s2_contact_coverage: bool,
    pub s2_sym_crn: bool,
    pub s2_var_ucb: bool,
    pub core_tiebreak: bool,
    pub phase_eb: bool,
    pub wide_budget: bool,
    pub expected_afterstate: Option<bool>,
    pub soft_guardrails: Option<bool>,
}

impl Default for BattleEvalConfig {
    fn default() -> Self {
        Self {
            arm: "planb".to_string(),
            rust_budget_ms: 500,
            max_sims: 0,
            n_beliefs: 16,
            max_cands: 32,
            use_u_pve: false,
            pure_plan_b_mode: false,
            tie_eps: DEFAULT_PURE_PLAN_B_TIE_EPS,
            atomic_accept_margin: DEFAULT_ATOMIC_ACCEPT_MARGIN,
            pale_accept_margin: DEFAULT_PALE_ACCEPT_MARGIN,
            mentor_k_mult: DEFAULT_MENTOR_K_MULT,
            leaf_mode: DEFAULT_LEAF_MODE,
            leaf_blend_w: DEFAULT_LEAF_BLEND_W,
            leaf_horizon: DEFAULT_LEAF_HORIZON,
            puct_max_depth: DEFAULT_LIVE_PUCT_MAX_DEPTH,
            non_pale_macro_mode: "strict_lcb".to_string(),
            dynamic_critical_budget: false,
            critical_rust_budget_ms: 1000,
            max_rounds: 32,
            search_max_round: 99,
            enemy_regime: "ebc".to_string(),
            search_enemy_aggro_mode: DEFAULT_ENEMY_AGGRO_MODE,
            enable_macro_regime: true,
            enable_micro_search: true,
            broad_atomic_triggers: true,
            scale_dynamic_budget: true,
            g82_living_tactics: true,
            g83_tac_mask: 0,
            enable_fast_screen: DEFAULT_ENABLE_FAST_SCREEN,
            fast_screen_p0: DEFAULT_FAST_SCREEN_P0,
            fast_screen_p2_max: DEFAULT_FAST_SCREEN_P2_MAX,
            fast_screen_v_win: DEFAULT_FAST_SCREEN_V_WIN,
            gate_mode: DEFAULT_GATE_MODE.to_string(),
            eb_z: DEFAULT_EB_Z,
            eb_min_adv: DEFAULT_EB_MIN_ADV,
            s2_brake_slot: DEFAULT_S2_BRAKE_SLOT,
            s2_halving: DEFAULT_S2_HALVING,
            s2_contact_coverage: DEFAULT_S2_CONTACT_COVERAGE,
            s2_sym_crn: DEFAULT_S2_SYM_CRN,
            s2_var_ucb: DEFAULT_S2_VAR_UCB,
            core_tiebreak: DEFAULT_CORE_TIEBREAK,
            phase_eb: DEFAULT_PHASE_EB,
            wide_budget: DEFAULT_WIDE_BUDGET,
            expected_afterstate: None,
            soft_guardrails: None,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BattleEvalResult {
    pub won: f64,
    pub legacy_won: f64,
    pub nat_win: i32,
    pub nat_loss: i32,
    pub draw: i32,
    pub timed_out: i32,
    pub rounds: u16,
    pub win_rounds: Option<u16>,
    pub p_init_start: usize,
    pub e_init_start: usize,
    pub p_alive: usize,
    pub p_dead: usize,
    pub core_dead: f64,
    pub e_core_dead: f64,
    pub chief_alive: i32,
    pub p_hp_frac: f64,
    pub e_hp_frac: f64,
    pub p_vital_frac: f64,
    pub e_vital_frac: f64,
    pub e_alive: usize,
    pub e_killed: usize,
    pub nodes: usize,
    pub fast_screen_skips: usize,
    pub macro_switches: usize,
    pub overrides: usize,
    pub consensus_top1_count: usize,
    pub critical_ext: usize,
    pub atomic_fallbacks: usize,
    pub second_action_searches: usize,
    pub max_depth: u8,
    pub wall_sec: f64,
    pub latencies_ms: Vec<f64>,
    pub sims_per_node: Vec<u32>,
}

/// 1:1 Rust port of `plan_b_policy.py::_is_atomic_puct_trigger`, including 2nd-action re-search & Bannerman Rally protection.
pub fn is_atomic_puct_trigger_rs(
    b: &FlatBattleState,
    uid: usize,
    cfg: &BattleEvalConfig,
    seg_state: &HashMap<(u16, usize, u8, u8), (u8, i16, i16, u8, u64, u32)>,
) -> (bool, bool) {
    if !cfg.enable_micro_search || b.round > cfg.search_max_round || uid >= b.n_actors {
        return (false, false);
    }
    let a = &b.actors[uid];
    let has_0ap_ps = a.passing_step_ready != 0
        && (a.skills & SK_PASSING_STEP) != 0
        && !a.is_rooted()
        && !a.has_shield();
    let has_0ap_seal = (a.tac_abil_mask & TAC_BGP_SEAL_ANY) != 0 && b.round <= 1;
    if !a.alive()
        || a.is_summon()
        || a.non_combatant()
        || (a.ap < 2 && !a.can_second_wind_wait() && !has_0ap_ps && !has_0ap_seal)
    {
        return (false, false);
    }

    let seg_key = (b.round, uid, a.wait_spent, a.berserk_spent);
    if let Some(&(cnt, prev_ap, prev_tile, prev_qhs, prev_eff, prev_fl)) = seg_state.get(&seg_key) {
        let ap_spent = prev_ap - a.ap;
        let state_changed = a.effects != prev_eff || (a.flags & FL_IS_LOADED) != (prev_fl & FL_IS_LOADED);
        let progressed = a.ap < prev_ap || a.tile != prev_tile || a.quick_hands_spent > prev_qhs || state_changed;
        let has_0ap_qh = (a.perks & (PERK_QUICK_HANDS | PERK_HYBRIDIZATION)) != 0
            && a.quick_hands_spent == 0
            && !a.has_shield();
        let min_ap_2nd = if has_0ap_ps || has_0ap_qh || has_0ap_seal {
            0
        } else if ((a.skills & SK_TAKE_AIM) != 0
            && (a.effects & EFF_TAKE_AIM) == 0
            && (a.flags & FL_IS_LOADED) != 0)
            || a.can_second_wind_wait()
        {
            2
        } else {
            3
        };
        if is_pale_mentor_rs(a)
            || cnt >= 2
            || a.ap < min_ap_2nd
            || !(0..=7).contains(&ap_spent)
            || !progressed
        {
            return (false, false);
        }
        let hp_pct = (a.hp as f64) / (a.hp_max.max(1) as f64);
        let key_2nd = a.tile != prev_tile
            || a.quick_hands_spent > prev_qhs
            || state_changed
            || has_0ap_ps
            || has_0ap_seal
            || hp_pct < 0.58
            || zoc_count_at(b, a.tile, a.side) >= 1
            || a.ap >= 3;
        if !key_2nd {
            return (false, false);
        }
    }

    // Strictly public visible non-fleeing enemies via zero-copy `PublicBoardView` (zero `clone_public_belief`!)
    let view = PublicBoardView::from_state_no_focus(b);
    let mut vis_enemies: Vec<usize> = Vec::with_capacity(24);
    for ei in 0..b.n_actors {
        if !view.is_alive_public(ei) {
            continue;
        }
        let e = &b.actors[ei];
        if !e.non_combatant() && e.side != a.side && e.morale != MORALE_FLEEING {
            vis_enemies.push(ei);
        }
    }
    if vis_enemies.is_empty() {
        return (false, false);
    }
    let my_zoc = view.zoc_count_at(a.tile, a.side);
    if vis_enemies.len() == 1 && b.round <= 4 {
        let e0 = &b.actors[vis_enemies[0]];
        let mut min_ally_d = 99i32;
        for ai in 0..b.n_actors {
            if !view.is_actor_visible(ai) {
                continue;
            }
            let al = &b.actors[ai];
            if al.side == a.side {
                min_ally_d = min_ally_d.min(b.map.tile_dist(al.tile, e0.tile));
            }
        }
        let sole_threat = e0.is_ranged()
            || (e0.flags & (FL_HVT_ELITE | FL_HVT_CASTER)) != 0
            || (e0.effects & EFF_CHAMPION) != 0
            || (e0.flags2 & (FL2_IS_ORC_BERSERKER | FL2_HAS_CHARGE)) != 0;
        if my_zoc == 0 && min_ally_d > 7 && !sole_threat {
            return (false, false);
        }
    }

    let hp_pct = (a.hp as f64) / (a.hp_max.max(1) as f64);

    // Pale Mentor spell forks (preserve R1-R2 unengaged free summon / unleash ONLY while charges remain)
    if is_pale_mentor_rs(a) {
        let has_free_open_sum = ((a.skills & SK_UNLEASH_LICH) != 0 && b.lich_deployed == 0)
            || ((a.skills & SK_SUMMON_ZOMBIE) != 0 && b.actor_zombie_free(uid) > 0)
            || ((a.skills & SK_SUMMON_SKEL) != 0 && b.actor_skel_free(uid) > 0);
        if b.round <= 2 && my_zoc == 0 && has_free_open_sum {
            return (false, false);
        }
        return (a.ap >= 4, true);
    }
    // Pale Ghost active skill forks
    if a.is_pale_ghost() && a.ap >= 4 {
        return (true, false);
    }
    if a.can_second_wind_wait() {
        return (true, false);
    }
    if a.is_rooted() && a.ap >= 4 {
        return (true, true);
    }
    if has_0ap_ps {
        return (true, my_zoc >= 2);
    }
    if has_0ap_seal {
        return (true, false);
    }
    if (a.tac_abil_mask & (TAC_SB_HEAL | TAC_SB_MIRACLE | TAC_MARROW_PASTE | TAC_ANCESTRAL_SUMMONS | TAC_CRUS_CLEANSE)) != 0
        && a.ap >= 3
    {
        return (true, false);
    }
    if (a.effects & EFF_DENTED_ARMOR) != 0 && (a.tac_abil_mask & TAC_ADJUST_ARMOR) != 0 && my_zoc == 0 && a.ap >= 7 {
        return (true, false);
    }
    if a.berserk_spent != 0 && a.ap >= 3 {
        return (true, true);
    }
    if my_zoc >= 2 || (my_zoc >= 1 && hp_pct < 0.60) {
        return (true, true);
    }
    if can_use_recover(a)
        && ((my_zoc == 0 && a.fat >= ((a.fat_max as f32) * 0.50) as i16)
            || (my_zoc >= 1 && a.fat >= ((a.fat_max as f32) * 0.65) as i16))
    {
        return (true, false);
    }

    let sk = a.skills;
    // Bannerman Rally Protection: NEVER let a non-Rally atomic override preempt a Bannerman
    // when any nearby (<= 4 hexes) living ally is Breaking or Fleeing!
    if (sk & SK_RALLY) != 0 && a.ap >= 5 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) {
        for ai in 0..b.n_actors {
            if !view.is_alive_public(ai) {
                continue;
            }
            let al = &b.actors[ai];
            if al.side == a.side
                && !al.is_undead()
                && al.morale <= MORALE_BREAKING
                && al.tile >= 0
                && a.tile >= 0
                && b.map.tile_dist(a.tile, al.tile) <= 4
            {
                return (false, false);
            }
        }
    }

    if (sk & (SK_ROTATION | SK_COVER_ALLY)) != 0 || (my_zoc >= 1 && (sk & SK_FOOTWORK) != 0) {
        if my_zoc >= 1 {
            return (true, true);
        }
        if a.tile >= 0 {
            for &nb in &b.map.neighbors[a.tile as usize] {
                if nb >= 0 {
                    let oid = view.occ_actor_at(nb as usize);
                    if oid >= 0 {
                        let oiu = oid as usize;
                        let al = &b.actors[oiu];
                        let al_hp = (al.hp as f64) / (al.hp_max.max(1) as f64);
                        if view.is_alive_public(oiu)
                            && al.side == a.side
                            && view.zoc_count_at(al.tile, al.side) >= 1
                            && (al_hp < 0.58 || is_pale_mentor_rs(al) || al.is_ranged())
                        {
                            return (true, true);
                        }
                    }
                }
            }
        }
    }

    if (sk & SK_ARROW_KNEE) != 0 && my_zoc == 0 && a.ap >= 4 {
        return (true, false);
    }
    let has_melee_cc = (sk & (SK_STUN | SK_KNOCK_BACK)) != 0;
    let has_net_cc = (sk & SK_THROW_NET) != 0 || (a.flags & FL_BAG_NET) != 0;
    let has_whip_cc = (sk & (SK_DISARM | SK_HOOK)) != 0 || (a.flags & FL_BAG_WHIP) != 0;
    if has_melee_cc && my_zoc >= 1 && a.ap >= 4 {
        return (true, false);
    }
    let mut min_ed = 999i32;
    for &ei in &vis_enemies {
        let d = b.map.tile_dist(a.tile, b.actors[ei].tile);
        if d < min_ed {
            min_ed = d;
        }
    }
    // Gen 90 Step 0.1(D): Wake Plan B for non-weapon body attacks (`pale_heavy_stomp` / `pale_rending_pounce`)
    // even when disarmed and at 1-step chase range (`my_zoc == 0 && min_ed == 2`, or pounce within 3 hexes).
    if a.has_skill_slot(SSID_PALE_HEAVY_STOMP) && !a.is_live_slot_root_unusable(SSID_PALE_HEAVY_STOMP) {
        let (st_ap, st_fat) = a.slot_ap_fat(SSID_PALE_HEAVY_STOMP, 6, 25);
        if (my_zoc >= 1 && a.ap >= st_ap && a.can_afford_skill_fat(st_fat))
            || (my_zoc == 0 && !a.is_rooted() && min_ed == 2 && a.ap >= st_ap + 2 && a.can_afford_skill_fat(st_fat + 4))
        {
            return (true, false);
        }
    }
    if a.has_skill_slot(SSID_PALE_RENDING_POUNCE)
        && !a.is_live_slot_root_unusable(SSID_PALE_RENDING_POUNCE)
        && !a.is_rooted()
        && b.round != a.pounce_used_round
    {
        let (pn_ap, pn_fat) = a.slot_ap_fat(SSID_PALE_RENDING_POUNCE, 5, 20);
        if (my_zoc >= 1 || min_ed <= 3) && a.ap >= pn_ap && a.can_afford_skill_fat(pn_fat) {
            return (true, false);
        }
    }
    if (has_net_cc || has_whip_cc) && (my_zoc >= 1 || b.round >= 2) {
        let max_cc_d = if has_whip_cc { 3 } else { 2 };
        for &ei in &vis_enemies {
            if b.map.tile_dist(a.tile, b.actors[ei].tile) <= max_cc_d {
                return (true, false);
            }
        }
    }
    if (sk & SK_POCKET_SAND) != 0 && my_zoc >= 1 && a.ap >= 3 {
        return (true, true);
    }
    if (sk & SK_SHIELD_BASH) != 0
        && my_zoc >= 1
        && a.ap >= 4
        && (a.is_undead() || (a.fat_max - a.fat) >= 45)
    {
        for &ei in &vis_enemies {
            let e = &b.actors[ei];
            if b.map.tile_dist(a.tile, e.tile) == 1
                && !e.is_stunned()
                && !e.is_rooted()
                && (e.is_2h() || (e.effects & EFF_CHAMPION) != 0)
            {
                return (true, false);
            }
        }
    }
    if (sk & SK_SPLIT_SHIELD) != 0 && my_zoc >= 1 && a.ap >= 4 {
        for &ei in &vis_enemies {
            let e = &b.actors[ei];
            if b.map.tile_dist(a.tile, e.tile) == 1
                && e.has_shield()
                && ((e.effects & (EFF_SHIELDWALL | EFF_CHAMPION)) != 0)
            {
                return (true, false);
            }
        }
    }

    if cfg.broad_atomic_triggers {
        // 1. Stance vs Attack fork (including facing an adjacent active Riposte threat)
        if my_zoc >= 1 && a.ap >= 3 {
            for &ei in &vis_enemies {
                let e = &b.actors[ei];
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (e.effects & EFF_RIPOSTE) != 0
                    && e.has_zoc()
                {
                    return (true, false);
                }
            }
        }
        if my_zoc >= 1 && a.ap >= 4 {
            if (a.has_shield() && (sk & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0)
                || ((sk & SK_INDOMITABLE) != 0 && (a.effects & EFF_INDOMITABLE) == 0 && a.ap >= 5)
                || ((sk & SK_ADRENALINE) != 0 && (a.effects & EFF_ADRENALINE) == 0)
            {
                return (true, false);
            }
        }
        // 2. Multi-Target Focus-Fire fork (>= 2 active foes inside weapon attack range)
        let is_rng = a.is_ranged();
        let pri_ap = if a.pri_ap > 0 {
            a.pri_ap as i16
        } else if a.is_2h() {
            6
        } else {
            4
        };
        let pri_max_r = if a.pri_max_r > 0 {
            a.pri_max_r as i32
        } else if is_rng {
            6
        } else {
            1
        };
        let pri_min_r = if is_rng { 2 } else { 1 };
        if a.ap >= pri_ap && (!is_rng || my_zoc == 0) {
            let mut n_in_range = 0;
            for &ei in &vis_enemies {
                let e = &b.actors[ei];
                let d = b.map.tile_dist(a.tile, e.tile);
                let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]) as i32;
                let max_r_eff = pri_max_r + if is_rng { dl.max(0) } else { 0 };
                if d >= pri_min_r && d <= max_r_eff && (is_rng || dl.abs() <= 1) {
                    n_in_range += 1;
                    if n_in_range >= 2 {
                        return (true, false);
                    }
                }
            }
        }
        // 3. Decapitate / Aimed Shot / Take Aim forks
        if (sk & SK_DECAPITATE) != 0 && my_zoc >= 1 && a.ap >= pri_ap {
            for &ei in &vis_enemies {
                let e = &b.actors[ei];
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (e.hp as f64) / (e.hp_max.max(1) as f64) <= 0.65
                {
                    return (true, false);
                }
            }
        }
        if is_rng && my_zoc == 0 {
            if (sk & SK_AIMED_SHOT) != 0 && a.ap >= 7 {
                return (true, false);
            }
            if (sk & SK_TAKE_AIM) != 0 && (a.effects & EFF_TAKE_AIM) == 0 && a.ap >= 5 {
                return (true, false);
            }
            if (a.effects & EFF_TAKE_AIM) != 0 && a.ap >= 3 {
                return (true, false);
            }
            if (sk & SK_RELOAD) != 0
                && (a.flags & FL_IS_LOADED) == 0
                && !crate::policy::is_ranged_ammo_depleted(a)
                && a.ap >= 4
            {
                return (true, false);
            }
        }
        if (sk & SK_HOLD_STEADY) != 0 && b.hold_steady_used[(a.side as usize).min(1)] == 0 && a.ap >= 7 {
            return (true, false);
        }
        let has_disarm_exempt_sec = a.has_skill_slot(SSID_PALE_RENDING_POUNCE)
            || a.has_skill_slot(SSID_ZOMBIE_ORC_BITE);
        if (a.disarm_turns == 0 || has_disarm_exempt_sec)
            && a.secondary_attack_slot().is_some()
            && (my_zoc >= 1 || min_ed <= 2 || (is_rng && my_zoc == 0))
            && a.ap >= 3
        {
            return (true, false);
        }
        // Reforged Class / Officer / BGP / Bomb / Ally Rescue tactical forks
        if (a.tac_abil_mask & TAC_FALCON) != 0 && b.round <= 2 && my_zoc == 0 && a.ap >= 3 {
            return (true, false);
        }
        if ((a.tac_abil_mask
            & (TAC_RF_COMMAND
                | TAC_RF_ENCOURAGE
                | TAC_BGP_DISCERNING
                | TAC_RF_BLITZKRIEG
                | TAC_RF_ONSLAUGHT
                | TAC_BGP_HUNTING_HOUR
                | TAC_HOOK_SHIELD
                | TAC_SM_TACKLE
                | TAC_VOICE_DAVKUL
                | TAC_MUSHROOMS))
            != 0
            || (a.flags2 & (FL2_HAS_LINE_BREAKER | FL2_HAS_UNLEASH_PET)) != 0
            || a.has_skill_slot(SSID_LINE_BREAKER)
            || a.has_skill_slot(SSID_UNLEASH_PET))
            && a.ap >= 3
        {
            return (true, false);
        }
        if (a.bomb_mask & BOMB_ANY_MASK) != 0 && a.ap >= 5 {
            return (true, false);
        }
        if (a.tac_abil_mask
            & (TAC_BREAK_ALLY_FREE | TAC_WAKE_ALLY | TAC_BANDAGE_ALLY | TAC_ADJUST_ARMOR_ALLY))
            != 0
            && a.ap >= 4
            && a.tile >= 0
        {
            for &nb in &b.map.neighbors[a.tile as usize] {
                if nb >= 0 {
                    let oid = view.occ_actor_at(nb as usize);
                    if oid >= 0 {
                        let oiu = oid as usize;
                        let al = &b.actors[oiu];
                        if view.is_alive_public(oiu)
                            && al.side == a.side
                            && (al.is_sleeping() || al.is_rooted() || al.bleed_stacks >= 2)
                        {
                            return (true, true);
                        }
                    }
                }
            }
        }
        // 4. Expanded tactical forks
        if a.ap >= 3 && min_ed <= 4 {
            if my_zoc >= 1
                && (sk & (SK_AOE_SWEEP | SK_AOE_SPLIT | SK_AOE_THRESH_REAP | SK_PUNCTURE | SK_RIPOSTE)) != 0
            {
                return (true, false);
            }
            if min_ed <= 2 && ((sk & SK_RIPOSTE) != 0 || (a.flags2 & FL2_AOE_IS_REAP) != 0) {
                return (true, false);
            }
            if min_ed <= 3 && (sk & SK_JUGGERNAUT_CHARGE) != 0 && a.ap >= 5 {
                return (true, false);
            }
            if my_zoc == 0 && (sk & SK_FIRE_HANDGONNE) != 0 {
                return (true, false);
            }
            let has_bag_item = (a.flags
                & (FL_BAG_NET | FL_BAG_WHIP | FL_BAG_POLEARM | FL_BAG_JAVELIN | FL_BAG_1H_MELEE))
                != 0
                || (a.flags2 & (FL2_BAG_DAGGER | FL2_BAG_THROW_AXE | FL2_BAG_HANDGONNE | FL2_HAS_OFFHAND_NET)) != 0
                || a.has_shield();
            if (my_zoc >= 1 || (b.round >= 3 && min_ed <= 3))
                && (a.perks & (PERK_QUICK_HANDS | PERK_HYBRIDIZATION)) != 0
                && a.quick_hands_spent == 0
                && has_bag_item
            {
                return (true, false);
            }
        }
        // 5. Opening / Clash-Zone & Endgame kite/cleanup (strictly Non-Pale)
        if my_zoc == 0 && a.ap >= 4 && !is_pale_company_view(&view, a.side) {
            let any_wounded_e = vis_enemies.iter().any(|&ei| {
                let e = &b.actors[ei];
                (e.hp as f64) / (e.hp_max.max(1) as f64) <= 0.55
            });
            if (b.round <= 4 && a.ap >= 6 && (2..=6).contains(&min_ed))
                || (b.round >= 5
                    && (2..=5).contains(&min_ed)
                    && (a.ap >= 6 || hp_pct < 0.62 || any_wounded_e))
            {
                return (true, false);
            }
        }
    }

    let min_pure_ap = if a.is_ranged()
        || (a.flags2 & (FL2_HAS_DAGGER_WEP | FL2_HAS_FIREARM)) != 0
        || (sk & SK_FOOTWORK) != 0
    {
        3
    } else {
        4
    };
    if cfg.pure_plan_b_mode && a.ap >= min_pure_ap {
        if my_zoc >= 1 || min_ed <= 5 || (a.is_ranged() && min_ed <= 8) || (sk & SK_SPEARWALL) != 0 {
            return (true, my_zoc >= 2 || hp_pct < 0.60);
        }
    }
    (false, false)
}

/// Deterministic FNV-1a mix for per-decision Plan B CRN seed (zero external dependency).
#[inline]
fn decision_seed_mix(base_seed: u64, round: u16, uid: usize, ap: i16, rem_q: usize, salt: u64) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325 ^ salt;
    for x in [base_seed, round as u64, uid as u64, ap as u64, rem_q as u64] {
        h ^= x;
        h = h.wrapping_mul(0x0000_0100_0000_01b3);
    }
    (h & 0x7FFF_FFFF) as u64
}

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
struct ModelSlotGuard {
    prev: u8,
}

impl ModelSlotGuard {
    fn new(slot: u8) -> Self {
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

/// Per-side step state for two-process isolated serial-GPU mirror matches (`MirrorArenaSession`).
#[derive(Clone, Debug, Default)]
struct MirrorSideRuntime {
    active_regime: usize,
    squad_round: u16,
    squad_focus_uid: i16,
    squad_line_anchor: i8,
    seg_state: HashMap<(u16, usize, u8, u8), (u8, i16, i16, u8, u64, u32)>,
}

/// Serializable decision packet returned by one isolated arm process and applied identically by both.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MirrorStepDecision {
    pub acting_side: u8,
    pub uid: usize,
    pub use_override: bool,
    pub kind: u8,
    pub slot_idx: i8,
    pub dest_tile: i16,
    pub target_uid: i16,
    pub prio_q: i16,
    pub regime: u8,
    pub squad_focus_uid: i16,
    pub squad_line_anchor: i8,
    pub searched: bool,
    pub fast_screened: bool,
    pub elapsed_ms: f64,
    pub total_sims: u32,
    pub max_depth: u8,
}

/// Serializable status snapshot returned before/after each lockstep action in `MirrorArenaSession`.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MirrorSessionStatus {
    pub done: bool,
    pub acting_side: i8,
    pub uid: i32,
    pub round: u16,
    pub state_hash: u64,
}

/// Step-by-step deterministic mirror battle session enabling two isolated OS processes / TCP ports
/// to alternate exclusive GPU search while asserting bit-identical battle-state progression.
pub struct MirrorArenaSession {
    b: FlatBattleState,
    seed: u64,
    max_rounds: u16,
    side_rt: [MirrorSideRuntime; 2],
    cur_uid: Option<usize>,
    cur_safety: u8,
    cur_did_wait: bool,
    done: bool,
    t_battle: Instant,
    nodes: [usize; 2],
    fast_screen_skips: [usize; 2],
    overrides: [usize; 2],
    atomic_fallbacks: [usize; 2],
    second_action_searches: [usize; 2],
    max_depth: [u8; 2],
    latencies_ms: [Vec<f64>; 2],
    sims_per_node: [Vec<u32>; 2],
}

impl MirrorArenaSession {
    pub fn new(snap_json: &str, seed: u64, max_rounds: u16) -> Result<Self, String> {
        let mut b = parse_snapshot_json(snap_json, seed)?;
        b.is_mirror = true;
        b.gen82_living_tactics = true;
        b.g83_tac_mask = 0;
        b.use_u_pve = false;
        let mut sess = Self {
            b,
            seed,
            max_rounds: max_rounds.max(1),
            side_rt: [MirrorSideRuntime::default(), MirrorSideRuntime::default()],
            cur_uid: None,
            cur_safety: 0,
            cur_did_wait: false,
            done: false,
            t_battle: Instant::now(),
            nodes: [0, 0],
            fast_screen_skips: [0, 0],
            overrides: [0, 0],
            atomic_fallbacks: [0, 0],
            second_action_searches: [0, 0],
            max_depth: [0, 0],
            latencies_ms: [Vec::with_capacity(128), Vec::with_capacity(128)],
            sims_per_node: [Vec::with_capacity(128), Vec::with_capacity(128)],
        };
        sess.advance_to_next_step();
        Ok(sess)
    }

    /// Deterministic FNV-1a checksum across core state & RNG for strict two-process lockstep auditing.
    pub fn state_checksum(&self) -> u64 {
        let mut h: u64 = 0xcbf2_9ce4_8422_2325;
        let mix = |h: &mut u64, v: u64| {
            *h ^= v;
            *h = h.wrapping_mul(0x0000_0100_0000_01B3);
        };
        mix(&mut h, self.b.round as u64);
        mix(&mut h, self.b.n_actors as u64);
        mix(&mut h, self.b.rng.state);
        mix(&mut h, self.b.tq_head as u64);
        mix(&mut h, self.b.tq_tail as u64);
        mix(&mut h, self.b.active_uid as u64);
        mix(&mut h, self.cur_uid.map(|u| u as u64).unwrap_or(u64::MAX));
        mix(&mut h, self.cur_safety as u64);
        for i in 0..self.b.n_actors {
            let a = &self.b.actors[i];
            mix(&mut h, ((a.side as u64) << 48) | ((a.hp as u16 as u64) << 32) | ((a.fat as u16 as u64) << 16) | (a.ap as u16 as u64));
            mix(&mut h, ((a.tile as u16 as u64) << 48) | ((a.body_arm as u16 as u64) << 32) | ((a.head_arm as u16 as u64) << 16) | (a.is_turn_done as u64));
            mix(&mut h, a.flags as u64);
            mix(&mut h, a.effects);
        }
        h
    }

    fn finish_current_actor_turn(&mut self) {
        if let Some(uid) = self.cur_uid.take() {
            if !self.cur_did_wait && self.b.actors[uid].alive() && self.b.actors[uid].is_turn_done == 0 {
                self.b.actors[uid].is_turn_done = 1;
            }
            if self.b.actors[uid].alive() && self.b.actors[uid].is_turn_done != 0 {
                on_actor_turn_end(&mut self.b, uid);
            }
            self.b.active_uid = -1;
            self.cur_safety = 0;
            self.cur_did_wait = false;
        }
    }

    fn advance_to_next_step(&mut self) {
        loop {
            let (ended, _) = is_battle_over(&self.b);
            if ended {
                self.finish_current_actor_turn();
                self.done = true;
                return;
            }
            if let Some(uid) = self.cur_uid {
                if self.b.actors[uid].alive()
                    && self.b.actors[uid].is_turn_done == 0
                    && self.b.actors[uid].can_continue_turn()
                    && self.cur_safety < 10
                {
                    return;
                }
                self.finish_current_actor_turn();
            }
            if self.b.tq_head >= self.b.tq_tail {
                if self.b.round >= self.max_rounds {
                    self.done = true;
                    return;
                }
                start_new_round(&mut self.b);
                refresh_public_focus_blackboard(&mut self.b);
                continue;
            }
            while let Some(u16_id) = self.b.pop_tq() {
                let (e2, _) = is_battle_over(&self.b);
                if e2 {
                    self.done = true;
                    return;
                }
                let uid = u16_id as usize;
                if uid >= self.b.n_actors || !self.b.actors[uid].alive() || self.b.actors[uid].is_turn_done != 0 {
                    continue;
                }
                if self.b.actors[uid].wait_spent == 0 {
                    if !on_actor_turn_start(&mut self.b, uid) {
                        continue;
                    }
                }
                self.b.active_uid = uid as i16;
                self.cur_uid = Some(uid);
                self.cur_safety = 0;
                self.cur_did_wait = false;
                if self.b.actors[uid].alive()
                    && self.b.actors[uid].is_turn_done == 0
                    && self.b.actors[uid].can_continue_turn()
                {
                    return;
                }
                self.finish_current_actor_turn();
            }
        }
    }

    pub fn status(&self) -> MirrorSessionStatus {
        let (acting_side, uid) = if let Some(u) = self.cur_uid {
            (self.b.actors[u].side as i8, u as i32)
        } else {
            (-1, -1)
        };
        MirrorSessionStatus {
            done: self.done,
            acting_side,
            uid,
            round: self.b.round,
            state_hash: self.state_checksum(),
        }
    }

    /// Decide the next single action using THIS process's binary, loaded ORT/Head/EBC, and `cfg`.
    /// Leaves battle state untouched (perspective flips are cleanly undone before returning).
    pub fn decide_current_step(&mut self, cfg: &BattleEvalConfig) -> Result<MirrorStepDecision, String> {
        let uid = self.cur_uid.ok_or_else(|| "MirrorArenaSession already finished".to_string())?;
        let acting_side = (self.b.actors[uid].side as usize).min(1);
        let is_planb = cfg.arm.eq_ignore_ascii_case("planb") || cfg.arm.to_ascii_lowercase().starts_with("planb");
        let flipped = acting_side == 1;
        if flipped {
            self.b.flip_perspective();
        }
        self.b.max_cands_override = cfg.max_cands;
        let ranker_ready = is_planb && has_afterstate_scorer() && ort_eval::has_afterstate_model();

        let rt = &mut self.side_rt[acting_side];
        if self.b.round != rt.squad_round {
            rt.squad_round = self.b.round;
            rt.squad_focus_uid = -1;
            rt.squad_line_anchor = 0;
        }
        self.b.squad_focus_uid = rt.squad_focus_uid;
        self.b.squad_line_anchor = rt.squad_line_anchor;

        let out = if !is_planb {
            MirrorStepDecision {
                acting_side: acting_side as u8,
                uid,
                use_override: false,
                kind: 0,
                slot_idx: -1,
                dest_tile: -1,
                target_uid: -1,
                prio_q: 0,
                regime: rt.active_regime as u8,
                squad_focus_uid: rt.squad_focus_uid,
                squad_line_anchor: rt.squad_line_anchor,
                searched: false,
                fast_screened: false,
                elapsed_ms: 0.0,
                total_sims: 0,
                max_depth: 0,
            }
        } else {
            let (do_atomic, is_crisis) = is_atomic_puct_trigger_rs(&self.b, uid, cfg, &rt.seg_state);
            if !do_atomic {
                MirrorStepDecision {
                    acting_side: acting_side as u8,
                    uid,
                    use_override: false,
                    kind: 0,
                    slot_idx: -1,
                    dest_tile: -1,
                    target_uid: -1,
                    prio_q: 0,
                    regime: rt.active_regime as u8,
                    squad_focus_uid: rt.squad_focus_uid,
                    squad_line_anchor: rt.squad_line_anchor,
                    searched: false,
                    fast_screened: false,
                    elapsed_ms: 0.0,
                    total_sims: 0,
                    max_depth: 0,
                }
            } else {
                let a_snap = self.b.actors[uid];
                let skey = (self.b.round, uid, a_snap.wait_spent, a_snap.berserk_spent);
                let new_cnt = rt.seg_state.get(&skey).map(|x| x.0 + 1).unwrap_or(1);
                if new_cnt >= 2 {
                    self.second_action_searches[acting_side] += 1;
                }
                rt.seg_state.insert(
                    skey,
                    (new_cnt, a_snap.ap, a_snap.tile, a_snap.quick_hands_spent, a_snap.effects, a_snap.flags),
                );
                let is_pale_co = is_pale_company_rs(&self.b, 0);
                let eff_margin = if is_pale_co { cfg.pale_accept_margin } else { cfg.atomic_accept_margin };
                let rem_q = self.b.tq_tail.saturating_sub(self.b.tq_head);
                let d_seed = decision_seed_mix(
                    self.seed ^ ((acting_side as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)),
                    self.b.round,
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
                let dec = decide_plan_b_on_state(&self.b, uid, &d_cfg);
                if dec.best_cand.target_uid >= 0
                    && (dec.best_cand.target_uid as usize) < self.b.n_actors
                    && self.b.actors[dec.best_cand.target_uid as usize].side == 1
                {
                    rt.squad_focus_uid = dec.best_cand.target_uid;
                }
                if dec.best_cand.dest_tile >= 0
                    && (dec.best_cand.dest_tile as usize) < self.b.map.n_tiles
                    && matches!(dec.best_cand.kind, 15 | 16 | 46 | 47 | 48 | 55 | 56)
                {
                    rt.squad_line_anchor = self.b.map.pos_x[dec.best_cand.dest_tile as usize].clamp(-127, 127) as i8;
                }
                MirrorStepDecision {
                    acting_side: acting_side as u8,
                    uid,
                    use_override: dec.override_active && dec.best_cand.kind != 0,
                    kind: dec.best_cand.kind,
                    slot_idx: dec.best_cand.slot_idx,
                    dest_tile: dec.best_cand.dest_tile,
                    target_uid: dec.best_cand.target_uid,
                    prio_q: dec.best_cand.prio_q,
                    regime: rt.active_regime as u8,
                    squad_focus_uid: rt.squad_focus_uid,
                    squad_line_anchor: rt.squad_line_anchor,
                    searched: true,
                    fast_screened: dec.fast_screened,
                    elapsed_ms: dec.elapsed_ms,
                    total_sims: dec.total_sims,
                    max_depth: dec.max_depth_reached,
                }
            }
        };

        if flipped {
            self.b.flip_perspective();
        }
        Ok(out)
    }

    /// Apply a previously decided action in lockstep across both isolated arm processes.
    pub fn apply_current_step(&mut self, dec: &MirrorStepDecision) -> Result<MirrorSessionStatus, String> {
        let uid = self.cur_uid.ok_or_else(|| "MirrorArenaSession already finished".to_string())?;
        if uid != dec.uid {
            return Err(format!("MirrorArenaSession uid mismatch: expected {}, got {}", uid, dec.uid));
        }
        let acting_side = (self.b.actors[uid].side as usize).min(1);
        if acting_side as u8 != dec.acting_side {
            return Err(format!("MirrorArenaSession side mismatch: expected {}, got {}", acting_side, dec.acting_side));
        }

        if dec.searched {
            self.nodes[acting_side] += 1;
            if dec.fast_screened {
                self.fast_screen_skips[acting_side] += 1;
            }
            self.latencies_ms[acting_side].push(dec.elapsed_ms);
            self.sims_per_node[acting_side].push(dec.total_sims);
            self.max_depth[acting_side] = self.max_depth[acting_side].max(dec.max_depth);
        }

        let flipped = acting_side == 1;
        if flipped {
            self.b.flip_perspective();
        }
        let rt = &mut self.side_rt[acting_side];
        rt.squad_round = self.b.round;
        rt.squad_focus_uid = dec.squad_focus_uid;
        rt.squad_line_anchor = dec.squad_line_anchor;
        self.b.squad_focus_uid = dec.squad_focus_uid;
        self.b.squad_line_anchor = dec.squad_line_anchor;
        self.cur_safety += 1;

        let step_res = if dec.use_override && dec.kind != 0 {
            self.overrides[acting_side] += 1;
            let prev_ap = self.b.actors[uid].ap;
            let prev_tile = self.b.actors[uid].tile;
            let prev_used = self.b.actors[uid].used_skill;
            let cand = CandidateAction {
                kind: dec.kind,
                slot_idx: dec.slot_idx,
                dest_tile: dec.dest_tile,
                target_uid: dec.target_uid,
                prio_q: dec.prio_q,
            };
            let r_exec = execute_candidate_rs(&mut self.b, uid, &cand, dec.regime);
            if r_exec == 0
                && self.b.actors[uid].ap == prev_ap
                && self.b.actors[uid].tile == prev_tile
                && self.b.actors[uid].used_skill == prev_used
            {
                self.atomic_fallbacks[acting_side] += 1;
            }
            r_exec
        } else {
            step_actor_regime(&mut self.b, uid, dec.regime)
        };

        let mut end_actor = false;
        match step_res {
            2 => {
                wait_actor_turn(&mut self.b, uid);
                self.cur_did_wait = true;
                end_actor = true;
            }
            0 => {
                self.b.actors[uid].is_turn_done = 1;
                end_actor = true;
            }
            _ => {}
        }
        if flipped {
            self.b.flip_perspective();
        }
        if end_actor {
            self.finish_current_actor_turn();
        }
        self.advance_to_next_step();
        Ok(self.status())
    }

    pub fn finish_result(&self) -> serde_json::Value {
        let (ended, winner) = is_battle_over(&self.b);
        let timed_out = if ended { 0 } else { 1 };
        let nat_win = if ended && winner == 0 { 1 } else { 0 };
        let nat_loss = if ended && winner == 1 { 1 } else { 0 };
        let draw = if ended && winner == 2 { 1 } else { 0 };

        let (p_start, p_alive, core_dead, chief_alive, p_hp_s, p_hp_r, p_vit_s, p_vit_r) = calc_core_dead_rs(&self.b, 0);
        let (e_start, e_alive, e_core_dead, _, e_hp_s, e_hp_r, e_vit_s, e_vit_r) = calc_core_dead_rs(&self.b, 1);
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

        serde_json::json!({
            "won": won,
            "legacy_won": legacy_won,
            "nat_win": nat_win,
            "nat_loss": nat_loss,
            "draw": draw,
            "timed_out": timed_out,
            "rounds": self.b.round,
            "p_init_start": p_start,
            "e_init_start": e_start,
            "p_alive": p_alive,
            "p_dead": p_start.saturating_sub(p_alive),
            "core_dead": core_dead,
            "e_core_dead": e_core_dead,
            "chief_alive": chief_alive,
            "p_hp_frac": (p_hp_r as f64) / (p_hp_s.max(1) as f64),
            "e_hp_frac": (e_hp_r as f64) / (e_hp_s.max(1) as f64),
            "p_vital_frac": (p_vit_r as f64) / (p_vit_s.max(1) as f64),
            "e_vital_frac": (e_vit_r as f64) / (e_vit_s.max(1) as f64),
            "e_alive": e_alive,
            "e_killed": e_start.saturating_sub(e_alive),
            "wall_sec": self.t_battle.elapsed().as_secs_f64(),
            "side0": {
                "nodes": self.nodes[0],
                "fast_screen_skips": self.fast_screen_skips[0],
                "overrides": self.overrides[0],
                "atomic_fallbacks": self.atomic_fallbacks[0],
                "second_action_searches": self.second_action_searches[0],
                "max_depth": self.max_depth[0],
                "latencies_ms": self.latencies_ms[0],
                "sims_per_node": self.sims_per_node[0],
            },
            "side1": {
                "nodes": self.nodes[1],
                "fast_screen_skips": self.fast_screen_skips[1],
                "overrides": self.overrides[1],
                "atomic_fallbacks": self.atomic_fallbacks[1],
                "second_action_searches": self.second_action_searches[1],
                "max_depth": self.max_depth[1],
                "latencies_ms": self.latencies_ms[1],
                "sims_per_node": self.sims_per_node[1],
            }
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::procgen::generate_procedural_battle;
    use serde_json::json;

    #[test]
    #[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
    fn test_shared_decision_server_vs_inmemory_exact_parity() {
        let _ebc_guard = crate::enemy_bc::lock_ebc_for_test();
        // Verify that `decide_plan_b_on_state` produces deterministic bit-exact identical
        // decisions on a live-JSON parsed state and an identical in-memory `FlatBattleState`.
        let live_json = json!({
            "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
            "rootId": 0, "maxCands": 32, "useUPve": false,
            "tiles": [],
            "actors": [
                {"id": 0, "side": 0, "x": 6, "y": 6, "hp": 90, "hpMax": 90, "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200, "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9, "msk": 85, "rsk": 40, "mdef": 28, "rdef": 10, "init": 95, "dMin": 50, "dMax": 75, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "canSW": true, "canInd": true, "hasBF": true},
                {"id": 1, "side": 0, "x": 6, "y": 7, "hp": 80, "hpMax": 80, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 40, "mdef": 20, "rdef": 10, "init": 100, "dMin": 55, "dMax": 80, "mor": 3, "pAp": 6, "pMaxR": 2, "is2H": true, "hasBan": true, "canRally": true},
                {"id": 2, "side": 1, "x": 7, "y": 6, "hp": 120, "hpMax": 120, "bArm": 130, "bArmMax": 130, "hArm": 110, "hArmMax": 110, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 72, "rsk": 30, "mdef": 10, "rdef": 5, "init": 90, "dMin": 50, "dMax": 75, "mor": 3, "pAp": 4, "pMaxR": 1},
                {"id": 3, "side": 1, "x": 7, "y": 7, "hp": 110, "hpMax": 110, "bArm": 120, "bArmMax": 120, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 10, "rdef": 5, "init": 88, "dMin": 45, "dMax": 70, "mor": 3, "pAp": 4, "pMaxR": 1}
            ]
        }).to_string();

        let (state_a, ruid_a) = parse_live_public_json(&live_json, 85001).expect("parse live");
        let state_b = state_a.fast_clone(85001);
        let cfg = PlanBDecisionConfig {
            budget_ms: 80,
            max_sims: 96,
            n_beliefs: 4,
            mode_macro: false,
            fallback_regime: 0,
            rng_seed: 85001,
            ranker_ready: false,
            use_internal_nn_priors: false,
            scale_dynamic_budget: false,
            ..Default::default()
        };
        let d_a = decide_plan_b_on_state(&state_a, ruid_a, &cfg);
        let d_b = decide_plan_b_on_state(&state_b, ruid_a, &cfg);
        assert_eq!(d_a.best_idx, d_b.best_idx);
        assert_eq!(d_a.override_active, d_b.override_active);
        assert_eq!(d_a.best_cand.kind, d_b.best_cand.kind);
        assert_eq!(d_a.best_cand.target_uid, d_b.best_cand.target_uid);
        assert_eq!(d_a.best_cand.dest_tile, d_b.best_cand.dest_tile);
        assert_eq!(d_a.total_sims, d_b.total_sims);
        assert!(d_a.total_sims > 0 && d_a.total_sims <= 256, "sim_cap should bound sims: {}", d_a.total_sims);
    }

    #[test]
    fn test_bannerman_rally_protection_in_atomic_trigger() {
        let mut b = generate_procedural_battle(85007, 1, 0, 1);
        b.round = 5;
        // Mark enemies visible so Fog-of-War gating doesn't hide them during Rally-protection unit test
        for i in 0..b.n_actors {
            if b.actors[i].side == 1 {
                b.actors[i].flags2 |= FL2_PUBLIC_VIS_ROUND;
            }
        }
        // Find a side-0 actor to make Bannerman, and a nearby living ally
        let ban_uid = (0..b.n_actors).find(|&i| b.actors[i].alive() && b.actors[i].side == 0).unwrap();
        let ally_uid = (0..b.n_actors).find(|&i| i != ban_uid && b.actors[i].alive() && b.actors[i].side == 0).unwrap();
        b.actors[ban_uid].skills |= SK_RALLY;
        b.actors[ban_uid].flags2 |= FL2_HAS_BANNER;
        b.actors[ban_uid].ap = 9;
        b.actors[ban_uid].fat = 0;
        b.actors[ban_uid].fat_max = 110;
        b.actors[ally_uid].flags &= !FL_UNDEAD;
        // Place ally adjacent to Bannerman and set morale to Breaking
        let nb = b.map.neighbors[b.actors[ban_uid].tile as usize]
            .iter()
            .copied()
            .find(|&t| t >= 0 && b.occ_actor[t as usize] < 0)
            .unwrap();
        let old_t = b.actors[ally_uid].tile;
        if old_t >= 0 {
            b.occ_actor[old_t as usize] = -1;
        }
        b.actors[ally_uid].tile = nb;
        b.occ_actor[nb as usize] = ally_uid as i16;
        b.actors[ally_uid].morale = MORALE_BREAKING;

        // Also make sure Bannerman would normally trigger (e.g. Recover/CC/Stance)
        b.actors[ban_uid].skills |= SK_ROTATION;
        let cfg = BattleEvalConfig::default();
        let seg = HashMap::new();
        let (trig_breaking, _) = is_atomic_puct_trigger_rs(&b, ban_uid, &cfg, &seg);
        assert!(!trig_breaking, "Bannerman Rally protection must NOT let Plan B preempt Rally when nearby living ally is Breaking!");

        // Once ally is Steady and engaged/in range, trigger is allowed again
        b.actors[ally_uid].morale = MORALE_STEADY;
        b.actors[ban_uid].ap = 9;
        // Put an enemy adjacent so Rotation triggers
        if let Some(en_uid) = (0..b.n_actors).find(|&i| b.actors[i].alive() && b.actors[i].side == 1) {
            if let Some(nb2) = b.map.neighbors[b.actors[ban_uid].tile as usize]
                .iter()
                .copied()
                .find(|&t| t >= 0 && b.occ_actor[t as usize] < 0)
            {
                let ot = b.actors[en_uid].tile;
                if ot >= 0 { b.occ_actor[ot as usize] = -1; }
                b.actors[en_uid].tile = nb2;
                b.occ_actor[nb2 as usize] = en_uid as i16;
            }
        }
        let (trig_steady, _) = is_atomic_puct_trigger_rs(&b, ban_uid, &cfg, &seg);
        assert!(trig_steady, "Once allies are Steady, Bannerman tactical trigger should activate normally.");
    }

    #[test]
    fn test_core_dead_settlement_and_init_anchor() {
        let mut b = generate_procedural_battle(85013, 1, 0, 1);
        b.init_actor_count = b.n_actors;
        let p_uids: Vec<usize> = (0..b.init_actor_count)
            .filter(|&i| b.actors[i].side == 0 && !b.actors[i].is_summon() && !b.actors[i].is_lich())
            .collect();
        assert!(p_uids.len() >= 4);
        // Set roles cleanly: [0]=Chief dead (2.0), [1]=Living Shield dead (1.25), [2]=Living DPS dead (1.10), [3]=Undead dead (0.70)
        b.actors[p_uids[0]].flags |= FL_CHIEF;
        b.actors[p_uids[0]].flags &= !FL_ALIVE;
        b.actors[p_uids[1]].flags = (b.actors[p_uids[1]].flags | FL_HAS_SHIELD) & !(FL_CHIEF | FL_UNDEAD | FL_ALIVE);
        b.actors[p_uids[2]].flags &= !(FL_CHIEF | FL_UNDEAD | FL_HAS_SHIELD | FL_ALIVE);
        b.actors[p_uids[3]].flags = (b.actors[p_uids[3]].flags | FL_UNDEAD) & !(FL_CHIEF | FL_ALIVE);

        // Append an extra post-battle summon past `init_actor_count` and mark it dead: MUST NOT affect `core_dead`!
        let extra = b.n_actors;
        b.actors[extra] = FlatActor::default();
        b.actors[extra].uid = extra as u16;
        b.actors[extra].side = 0;
        b.actors[extra].flags = FL_SUMMON; // dead summon
        b.n_actors += 1;

        let (p_start, p_alive, cd, chief_alive, _, _, _, _) = calc_core_dead_rs(&b, 0);
        assert_eq!(p_start, p_uids.len());
        assert_eq!(p_alive, p_uids.len() - 4);
        assert_eq!(chief_alive, 0);
        assert!((cd - (2.0 + 1.25 + 1.10 + 0.70)).abs() < 1e-6, "Expected 5.05 core_dead, got {cd}");
    }

    #[test]
    #[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
    fn test_run_full_battle_rs_plana_and_planb_fast_mode() {
        let _ebc_guard = crate::enemy_bc::lock_ebc_for_test();
        // Load a real snapshot from `snapshots_dev_gen85.json` if present (otherwise construct minimal valid snapshot)
        let dev_path = std::path::Path::new("..")
            .join("headless_bb")
            .join("data")
            .join("snapshots_dev_gen85.json");
        let snap_str = if dev_path.exists() {
            let txt = std::fs::read_to_string(&dev_path).expect("read dev_gen85");
            let v: serde_json::Value = serde_json::from_str(&txt).expect("parse dev_gen85");
            let snaps = v["snapshots"].as_object().expect("snapshots obj");
            snaps.values().next().expect("first snap").to_string()
        } else {
            return;
        };

        // 1. Plan A against Aggro & Default
        for er in ["aggro", "default"] {
            let cfg_a = BattleEvalConfig {
                arm: "plana".to_string(),
                enemy_regime: er.to_string(),
                max_rounds: 32,
                ..Default::default()
            };
            let res_a = run_full_battle_rs(&snap_str, 85101, &cfg_a).expect("run plana");
            assert!(res_a.rounds >= 1 && res_a.rounds <= 32);
            assert_eq!(res_a.nat_win + res_a.nat_loss + res_a.draw + res_a.timed_out, 1);
            assert_eq!(res_a.p_alive + res_a.p_dead, res_a.p_init_start);
            assert_eq!(res_a.nodes, 0);
        }

        // 2. Plan B fast sim-cap mode (pure CPU, no ONNX needed for structural smoke)
        let cfg_b = BattleEvalConfig {
            arm: "planb".to_string(),
            rust_budget_ms: 40,
            max_sims: 64,
            n_beliefs: 4,
            enemy_regime: "aggro".to_string(),
            max_rounds: 32,
            ..Default::default()
        };
        let res_b = run_full_battle_rs(&snap_str, 85101, &cfg_b).expect("run planb fast");
        assert!(res_b.rounds >= 1 && res_b.rounds <= 32);
        assert_eq!(res_b.nat_win + res_b.nat_loss + res_b.draw + res_b.timed_out, 1);
        assert!(res_b.nodes > 0, "Plan B should trigger search nodes on real Dev-96 battle");
        assert_eq!(res_b.latencies_ms.len(), res_b.sims_per_node.len());
    }

    #[test]
    fn test_core_tiebreak_near_tie_and_marginal_guard() {
        // Case 1: Near-tied passing alternatives (#1 vs #2); #2 saves core casualties at equal win rate -> pick #2.
        let diffs = [0.0, 5.2, 4.6];
        let ses = [0.0, 1.0, 1.0];
        let visits = [120, 60, 60];
        let kinds = [0, 2, 5];
        let dwins = [0.0, 0.02, 0.02];
        let dcds = [0.0, 0.10, -0.25];
        let dcd_ses = [0.0, 0.05, 0.05];
        let (idx_raw, _) = select_eb_contender(&diffs, &ses, &visits, &kinds, false, 0.75, 0.50, 0.50);
        assert_eq!(idx_raw, 1);
        let (idx_tb, _) = select_eb_contender_with_core_tiebreak(
            &diffs, &ses, &visits, &kinds, &dwins, &dcds, &dcd_ses, false, 0.75, 0.50, 0.50,
        );
        assert_eq!(idx_tb, 2, "Near-tie must break toward statistically lower core casualties");

        // Case 2: Marginal override (#1: eb <= 3.0, no win gain) that increases core casualties -> keep base (0).
        let diffs2 = [0.0, 2.2];
        let ses2 = [0.0, 0.8];
        let visits2 = [120, 40];
        let kinds2 = [0, 2];
        let dwins2 = [0.0, 0.00];
        let dcds2 = [0.0, 0.22];
        let dcd_ses2 = [0.0, 0.05];
        let (idx2, _) = select_eb_contender_with_core_tiebreak(
            &diffs2, &ses2, &visits2, &kinds2, &dwins2, &dcds2, &dcd_ses2, false, 0.75, 0.50, 0.50,
        );
        assert_eq!(idx2, 0, "Marginal risky override with no win gain must fall back to safer base");

        // Case 3: Decisive win-rate gain (+8%) must NEVER be vetoed by core tie-breaker.
        let dwins3 = [0.0, 0.08];
        let (idx3, _) = select_eb_contender_with_core_tiebreak(
            &diffs2, &ses2, &visits2, &kinds2, &dwins3, &dcds2, &dcd_ses2, false, 0.75, 0.50, 0.50,
        );
        assert_eq!(idx3, 1, "Genuine win-rate gain must never be vetoed by near-tie core guard");
    }

    #[test]
    fn test_tiered_wide_budget_resolution_and_legacy_invariance() {
        // Default configs keep wide_budget strictly OFF (500/1000ms sealed behavior)
        assert!(!PlanBDecisionConfig::default().wide_budget);
        assert!(!BattleEvalConfig::default().wide_budget);

        // Tier A: small skirmish without core risk -> fast 260/400ms
        assert_eq!(resolve_tiered_wide_budget(700, 14, 3, false), (260, 0));
        assert_eq!(resolve_tiered_wide_budget(700, 18, 6, false), (400, 1100));

        // Tier B + C: standard or small/mid board contested / core risk -> 700ms base, 1450ms crit (1000-1500ms band)
        assert_eq!(resolve_tiered_wide_budget(700, 24, 10, false), (700, 1450));
        assert_eq!(resolve_tiered_wide_budget(700, 14, 3, true), (700, 1450));

        // Tier D: heavy board (>28 entities) -> 700ms routine, 2800ms contested / 3400ms core-high-risk (2500-3500ms band)
        assert_eq!(resolve_tiered_wide_budget(700, 29, 16, false), (700, 2800));
        assert_eq!(resolve_tiered_wide_budget(700, 34, 18, true), (700, 3400));
        // Even if caller passes legacy 500ms with wide_budget=true on heavy board, routine floor is 550ms
        assert_eq!(resolve_tiered_wide_budget(500, 32, 16, true), (550, 3400));
    }

    #[test]
    fn test_wide_budget_fast_tier_forbids_client_critical_extension() {
        // Low-risk small skirmish (<=28 alive, <=4 visible foes, healthy non-chief root) with client criticalBudgetMs = 3400.
        // Tier A resolves (260, 0) -> must pass Some(0) so search strictly disables extension instead of falling back to 3400ms!
        let mut st = crate::procgen::generate_procedural_battle(20261214, 0, 1, 0);
        st.round = 3;
        st.critical_budget_ms = 3400;
        let mut ruid = 0usize;
        let mut foes_kept = 0usize;
        for i in 0..st.n_actors {
            let a = &mut st.actors[i];
            if a.alive() {
                a.hp = a.hp_max;
                a.flags &= !FL_CHIEF;
                a.morale = 3;
                if a.side == 0 {
                    ruid = i;
                } else {
                    foes_kept += 1;
                    if foes_kept > 3 {
                        a.flags &= !FL_ALIVE;
                        a.hp = 0;
                        if a.tile >= 0 {
                            st.occ_actor[a.tile as usize] = -1;
                        }
                        a.tile = -1;
                    }
                }
            }
        }
        st.actors[ruid].ap = st.actors[ruid].ap_max;
        st.actors[ruid].is_turn_done = 0;

        {
            let _g = WideBudgetGuard::new(true, Some(0), false);
            assert_eq!(
                crate::search::resolve_effective_crit_budget_ms(
                    0,
                    crate::search::effective_crit_budget_override(),
                    st.critical_budget_ms,
                ),
                0,
                "WideBudgetGuard with Some(0) must override client critical_budget_ms=3400 to 0"
            );
        }
        assert_eq!(
            crate::search::effective_crit_budget_override(),
            None,
            "WideBudgetGuard drop must restore None"
        );

        let mut cfg = PlanBDecisionConfig::default();
        cfg.wide_budget = true;
        cfg.budget_ms = 700;
        cfg.scale_dynamic_budget = true;
        cfg.enable_fast_screen = false;
        cfg.ranker_ready = false;
        cfg.max_sims = 0;
        cfg.n_beliefs = 4;
        let dec = decide_plan_b_on_state(&st, ruid, &cfg);
        assert_eq!(dec.eff_budget_ms, 260, "low-risk small skirmish must select Tier A 260ms fast budget");
        assert!(!dec.critical_ext, "Tier A fast budget must never trigger critical extension from client 3400ms");
        assert!(
            dec.elapsed_ms < 800.0,
            "Tier A fast budget must not extend toward 3400ms (elapsed={:.1}ms)",
            dec.elapsed_ms
        );
    }
}
