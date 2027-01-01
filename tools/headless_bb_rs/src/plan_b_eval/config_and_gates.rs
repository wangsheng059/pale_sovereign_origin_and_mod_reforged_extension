use crate::ort_eval;
use crate::policy::*;
use crate::search::{
    compute_g_open_from_state, compute_g_open_from_view, set_thread_expected_afterstate_prior,
    set_thread_puct_sim_cap, set_thread_s2_brake_slot, set_thread_s2_contact_coverage,
    set_thread_s2_halving, set_thread_s2_sym_crn, set_thread_s2_var_ucb, set_thread_wide_budget,
};
use crate::state::*;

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
pub(super) struct SimCapGuard {
    prev: u32,
}

impl SimCapGuard {
    pub(super) fn new(cap: u32) -> Self {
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
pub(super) struct S2AllocGuard {
    prev_brake: bool,
    prev_halving: bool,
    prev_contact_coverage: bool,
    prev_sym_crn: bool,
    prev_var_ucb: bool,
}

impl S2AllocGuard {
    pub(super) fn new(brake: bool, halving: bool, contact_coverage: bool, sym_crn: bool, var_ucb: bool) -> Self {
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
pub(super) struct WideBudgetGuard {
    prev: (bool, Option<u16>, bool),
}

impl WideBudgetGuard {
    pub(super) fn new(wide: bool, crit_override_ms: Option<u16>, core_high_risk: bool) -> Self {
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
pub(super) struct ExpectedAfterstateGuard {
    prev: Option<bool>,
}

impl ExpectedAfterstateGuard {
    pub(super) fn new(enabled: Option<bool>) -> Self {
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
pub(super) struct ConcurrentBatchGuard {
    prev: bool,
}

impl ConcurrentBatchGuard {
    pub(super) fn new(active: bool) -> Self {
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
    if side == 0 {
        return PublicBoardView::from_state_no_focus(state).had_hidden_combat_enemy;
    }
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
pub(super) fn try_low_ap_fire_escape_override(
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
            // A tree continuation may be drawn from a different first-step outcome.
            // Check geometry on this board without spending conditional kill refunds.
            if fc.kind == ATTACK_PRIMARY_KIND {
                let a = &probe_st.actors[root_uid];
                let ti = usize::try_from(fc.target_uid).ok()?;
                let target = probe_st.actors[..probe_st.n_actors].get(ti)?;
                if !a.alive_on_map() || !target.alive_on_map() || target.side == a.side {
                    return None;
                }
                let p = crate::combat::AttackProfile::primary_slot_of(a, fc.slot_idx);
                let d = probe_st.map.tile_dist(a.tile, target.tile);
                if !p.primary_reaches(&probe_st.map, a, a.tile, target, d) {
                    return None;
                }
            }
            if fc.kind == 1 {
                let ra_nr = &post1_nr.actors[root_uid];
                let can_wait_nr = post1_nr.may_defer(root_uid) && probe_st.may_defer(root_uid)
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
