use super::board_features::F_ENT;
use crate::hex::zoc_count_at;
use crate::policy::{CandidateAction, HOLD_PASS_KIND, MOVE_RETREAT_KIND};
use crate::state::{FlatBattleState, PublicBoardView};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

/// Optional fixed-simulation cap for fast diagnostic evaluations (`0` = disabled, wall-clock budget only).
static PUCT_SIM_CAP: AtomicU32 = AtomicU32::new(0);
/// Gen 88 Stage 2: Global deterministic expected-afterstate prior toggle (`false` for frozen Gen 87 baseline, `true` for Gen 88 sampling & inference).
static EXPECTED_AFTERSTATE_PRIOR: AtomicBool = AtomicBool::new(false);

thread_local! {
    /// Per-thread fixed-simulation cap (takes precedence over `PUCT_SIM_CAP` for concurrent batch battles).
    static TL_PUCT_SIM_CAP: std::cell::Cell<u32> = const { std::cell::Cell::new(0) };
    /// Per-thread expected-afterstate prior override (`Some(b)` takes precedence over `EXPECTED_AFTERSTATE_PRIOR`).
    static TL_EXPECTED_AFTERSTATE_PRIOR: std::cell::Cell<Option<bool>> = const { std::cell::Cell::new(None) };
    /// Gen 87 Pillar 3 #4 (A-Class, default ON): guarantee at least 1 brake/spacing candidate (`wait/hold_pass/move_cover/move_retreat`) in Stage-2 finalists.
    static TL_S2_BRAKE_SLOT: std::cell::Cell<bool> = const { std::cell::Cell::new(true) };
    /// Gen 87 Pillar 3 #4 (B-Class, optional ablation `--s2-halving`): Stage-2 Sequential Halving (`Top-8 -> Top-3` after 25% Stage-2 budget).
    static TL_S2_HALVING: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    /// Independently toggleable `d417248` extra Stage-2 contact coverage allocation (default `false`).
    static TL_S2_CONTACT_COVERAGE: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    /// Stage-2 strictly symmetric Paired-CRN continuation (eliminates frozen Stage-1 Max & unequal-visit Min bias).
    static TL_S2_SYM_CRN: std::cell::Cell<bool> = const { std::cell::Cell::new(true) };
    /// Optional variance-aware Stage-2 UCB floor preventing premature `n=4..5` starvation on high-variance win/loss flips.
    static TL_S2_VAR_UCB: std::cell::Cell<bool> = const { std::cell::Cell::new(true) };
    /// Track 2 tiered wide-budget mode (lifts internal 980/1050/110ms clamps up to 4000ms; default `false`).
    static TL_WIDE_BUDGET: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    /// Optional thread-local override for `critical_budget_ms` (`None` = inherit `beliefs[0].critical_budget_ms`, `Some(0)` = disable extension).
    static TL_CRIT_BUDGET_OVERRIDE: std::cell::Cell<Option<u16>> = const { std::cell::Cell::new(None) };
    /// Thread-local public core-high-risk flag for wide-budget escalation (chief / low HP / ally danger / banner emergency).
    static TL_WIDE_CORE_HIGH_RISK: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// Set global deterministic expected-afterstate prior flag and return previous value.
pub fn set_expected_afterstate_prior(enabled: bool) -> bool {
    EXPECTED_AFTERSTATE_PRIOR.swap(enabled, Ordering::Relaxed)
}

/// Set thread-local deterministic expected-afterstate prior override (`None` = inherit global) and return previous override.
pub fn set_thread_expected_afterstate_prior(enabled: Option<bool>) -> Option<bool> {
    TL_EXPECTED_AFTERSTATE_PRIOR.with(|c| c.replace(enabled))
}

#[inline]
pub fn effective_expected_afterstate_prior() -> bool {
    TL_EXPECTED_AFTERSTATE_PRIOR
        .with(|c| c.get())
        .unwrap_or_else(|| EXPECTED_AFTERSTATE_PRIOR.load(Ordering::Relaxed))
}

/// Set optional global fixed-simulation cap (`0` = disabled) and return the previous value.
pub fn set_puct_sim_cap(cap: u32) -> u32 {
    PUCT_SIM_CAP.swap(cap, Ordering::Relaxed)
}

/// Set thread-local fixed-simulation cap (`0` = inherit global) and return the previous thread-local value.
pub fn set_thread_puct_sim_cap(cap: u32) -> u32 {
    TL_PUCT_SIM_CAP.with(|c| c.replace(cap))
}

/// Toggle thread-local Stage-2 A-Class Category-Protected Brake Slot (default `true`) and return previous value.
pub fn set_thread_s2_brake_slot(enabled: bool) -> bool {
    TL_S2_BRAKE_SLOT.with(|c| c.replace(enabled))
}

#[inline]
pub fn effective_s2_brake_slot() -> bool {
    TL_S2_BRAKE_SLOT.with(|c| c.get())
}

/// Toggle thread-local Stage-2 B-Class Sequential Halving (`Top-8 -> Top-3`, default `false`) and return previous value.
pub fn set_thread_s2_halving(enabled: bool) -> bool {
    TL_S2_HALVING.with(|c| c.replace(enabled))
}

#[inline]
pub fn effective_s2_halving() -> bool {
    TL_S2_HALVING.with(|c| c.get())
}

/// Toggle thread-local Stage-2 contact coverage allocation (`d417248`) and return previous value.
pub fn set_thread_s2_contact_coverage(enabled: bool) -> bool {
    TL_S2_CONTACT_COVERAGE.with(|c| c.replace(enabled))
}

#[inline]
pub fn effective_s2_contact_coverage() -> bool {
    TL_S2_CONTACT_COVERAGE.with(|c| c.get())
}

/// Toggle thread-local Stage-2 strictly symmetric Paired-CRN continuation and return previous value.
pub fn set_thread_s2_sym_crn(enabled: bool) -> bool {
    TL_S2_SYM_CRN.with(|c| c.replace(enabled))
}

#[inline]
pub fn effective_s2_sym_crn() -> bool {
    TL_S2_SYM_CRN.with(|c| c.get())
}

/// Toggle thread-local Stage-2 variance-aware UCB exploration bonus and return previous value.
pub fn set_thread_s2_var_ucb(enabled: bool) -> bool {
    TL_S2_VAR_UCB.with(|c| c.replace(enabled))
}

#[inline]
pub fn effective_s2_var_ucb() -> bool {
    TL_S2_VAR_UCB.with(|c| c.get())
}

/// Set thread-local Track 2 tiered wide-budget controls and return previous `(wide, crit_override, core_high_risk)`.
/// `crit_override_ms == None` inherits `state.critical_budget_ms`; `Some(0)` explicitly forbids critical extension.
pub fn set_thread_wide_budget(
    enabled: bool,
    crit_override_ms: Option<u16>,
    core_high_risk: bool,
) -> (bool, Option<u16>, bool) {
    let prev_w = TL_WIDE_BUDGET.with(|c| c.replace(enabled));
    let prev_c = TL_CRIT_BUDGET_OVERRIDE.with(|c| c.replace(crit_override_ms));
    let prev_r = TL_WIDE_CORE_HIGH_RISK.with(|c| c.replace(core_high_risk));
    (prev_w, prev_c, prev_r)
}

#[inline]
pub fn effective_wide_budget() -> bool {
    TL_WIDE_BUDGET.with(|c| c.get())
}

#[inline]
pub fn effective_crit_budget_override() -> Option<u16> {
    TL_CRIT_BUDGET_OVERRIDE.with(|c| c.get())
}

/// Resolve the effective `critical_budget_ms` for a search turn.
/// `Some(0)` explicitly disables extension even when the client payload supplied a non-zero `state_crit_budget_ms`.
#[inline]
pub fn resolve_effective_crit_budget_ms(
    sim_cap: u32,
    crit_override: Option<u16>,
    state_crit_budget_ms: u16,
) -> u64 {
    if sim_cap > 0 {
        0
    } else {
        crit_override.unwrap_or(state_crit_budget_ms) as u64
    }
}

#[inline]
pub fn effective_wide_core_high_risk() -> bool {
    TL_WIDE_CORE_HIGH_RISK.with(|c| c.get())
}

/// Compute Stage-1 tree discovery budget (ms).
/// Identical to sealed 500/1000ms (`110/115ms` cap) when `wide_budget == false`; scales cleanly up to `220/260ms` when `wide_budget == true`.
#[inline]
pub fn compute_stage1_budget_ms(hard_ms: u64, eff_leaf_mode: u8, max_depth: u8, sim_cap: u32, wide_budget: bool) -> u64 {
    if max_depth <= 1 {
        0u64
    } else if sim_cap > 0 {
        60_000u64
    } else if eff_leaf_mode >= 3 {
        let cap = if wide_budget { 220 } else { 110 };
        (hard_ms * 24 / 100).clamp(18, cap)
    } else {
        let cap = if wide_budget { 260 } else { 115 };
        (hard_ms * 34 / 100).clamp(20, cap)
    }
}

/// Compute Stage-2 base wave cap (`s2_max_waves_base`).
/// Identical to sealed 500/1000ms (`240/140/72/48`) when `wide_budget == false`; scales proportionally up to `1200` when `wide_budget == true`.
#[inline]
pub fn compute_s2_max_waves_base(hard_ms: u64, crit_budget_ms: u64, eff_leaf_mode: u8, wide_budget: bool) -> u32 {
    if eff_leaf_mode >= 3 {
        if crit_budget_ms > hard_ms {
            if wide_budget {
                ((crit_budget_ms / 3).max(240)).min(1200) as u32
            } else {
                240
            }
        } else if wide_budget && hard_ms >= 500 {
            240
        } else if hard_ms >= 250 {
            140
        } else if hard_ms >= 130 {
            72
        } else {
            48
        }
    } else if crit_budget_ms > hard_ms {
        if wide_budget {
            ((crit_budget_ms / 8).max(72)).min(400) as u32
        } else {
            72
        }
    } else if hard_ms >= 250 {
        36
    } else if hard_ms >= 130 {
        16
    } else {
        10
    }
}

/// Gen 87 Pillar 3 #4: Brake / spacing category (`Wait`, `Hold-Pass`, `Move Cover`, `Move Retreat`).
#[inline]
pub fn is_brake_or_spacing_kind(kind: u8) -> bool {
    matches!(kind, 1 | HOLD_PASS_KIND | 15 | MOVE_RETREAT_KIND)
}

/// Gen 87 Pillar 3 #4 (A-Class): Select Stage-2 contender arm indices from sorted `scored_alts` (`desc`),
/// replacing the last slot with the highest-ranked brake/spacing candidate if none made the cut and
/// baseline `cands[0]` is not already an in-place brake (`Wait` / `Hold-Pass`).
pub fn select_stage2_contenders(
    cands: &[CandidateAction],
    scored_alts: &[(f64, usize)],
    max_contenders: usize,
    enable_brake_slot: bool,
) -> Vec<usize> {
    let mut contenders: Vec<usize> = scored_alts.iter().take(max_contenders).map(|x| x.1).collect();
    if !enable_brake_slot || contenders.is_empty() {
        return contenders;
    }
    let base_is_idle = cands
        .first()
        .map(|c| matches!(c.kind, 1 | HOLD_PASS_KIND))
        .unwrap_or(false);
    if base_is_idle {
        return contenders;
    }
    let has_brake = contenders
        .iter()
        .any(|&a| cands.get(a).map(|c| is_brake_or_spacing_kind(c.kind)).unwrap_or(false));
    if !has_brake {
        if let Some(&(_, best_brake_arm)) = scored_alts
            .iter()
            .find(|&&(_, a)| cands.get(a).map(|c| is_brake_or_spacing_kind(c.kind)).unwrap_or(false))
        {
            if let Some(last) = contenders.last_mut() {
                *last = best_brake_arm;
            }
        }
    }
    contenders
}

/// Gen 87 Pillar 3 #4 (B-Class): Sequential Halving pruning (`Top-8 -> Top-3`) by paired-advantage UCB `d_i + 0.65 * se_i`.
pub fn halve_stage2_contenders(
    contenders: &[usize],
    g_diff_sum: &[f64],
    g_diff_sq: &[f64],
    g_pair_n: &[u32],
    keep_k: usize,
) -> Vec<usize> {
    let k_keep = keep_k.max(1).min(contenders.len());
    if contenders.len() <= k_keep {
        return contenders.to_vec();
    }
    let mut ranked: Vec<(f64, usize)> = contenders
        .iter()
        .map(|&a| {
            let na = g_pair_n.get(a).copied().unwrap_or(0);
            let sc = if na > 0 {
                let nf = na as f64;
                let md = g_diff_sum[a] / nf;
                let se = if na > 1 {
                    let vd = ((g_diff_sq[a] - nf * md * md) / (nf - 1.0)).max(0.0);
                    (vd / nf).sqrt()
                } else {
                    25.0
                };
                md + 0.65 * se
            } else {
                -1e6
            };
            (sc, a)
        })
        .collect();
    ranked.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
    ranked.into_iter().take(k_keep).map(|x| x.1).collect()
}

/// Gen 87 Pillar 3 #2: Smooth continuous opening phase `g_open in (0, 1)` computed purely from
/// public entity & global features (identical bit-for-bit in Python `ranker_net.py` and Rust!).
#[inline]
pub fn compute_g_open_from_compact(ent: &[f32], n_ent: usize, glob: &[f32]) -> f32 {
    let mut n_melee = 0.0f32;
    let mut n_eng = 0.0f32;
    for i in 0..n_ent {
        let off = i * F_ENT;
        if off + 30 <= ent.len() && ent[off + 1] > 0.5 && ent[off + 15] < 0.5 {
            n_melee += 1.0;
            if ent[off + 29] > 0.01 {
                n_eng += 1.0;
            }
        }
    }
    let r_eng = n_eng / n_melee.max(1.0);
    let d_min = glob.get(10).copied().unwrap_or(0.0) * 15.0;
    let z = 0.85 * (d_min - 2.2) - 5.0 * r_eng;
    1.0 / (1.0 + (-z).exp())
}

/// Direct `FlatBattleState` counterpart of `compute_g_open_from_compact` for Phase-Adaptive EB gating.
pub fn compute_g_open_from_state(b: &FlatBattleState, side: u8) -> f32 {
    let mut n_melee = 0.0f32;
    let mut n_eng = 0.0f32;
    let mut min_d = 20.0f32;
    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if !a.alive() || a.non_combatant() || a.tile < 0 {
            continue;
        }
        if a.side == side {
            if !a.is_ranged() {
                n_melee += 1.0;
                if zoc_count_at(b, a.tile, side) > 0 {
                    n_eng += 1.0;
                }
            }
            for j in 0..b.n_actors {
                let e = &b.actors[j];
                if e.alive() && !e.non_combatant() && !e.is_immobile_mortar() && e.side != side && e.tile >= 0 {
                    let d = b.map.tile_dist(a.tile, e.tile) as f32;
                    if d < min_d {
                        min_d = d;
                    }
                }
            }
        }
    }
    let r_eng = n_eng / n_melee.max(1.0);
    let d_min = min_d.min(22.5);
    let z = 0.85 * (d_min - 2.2) - 5.0 * r_eng;
    1.0 / (1.0 + (-z).exp())
}

/// Zero-copy `PublicBoardView` mirror of `compute_g_open_from_state` (100% bit-exact!).
pub fn compute_g_open_from_view(view: &PublicBoardView<'_>, side: u8) -> f32 {
    let b = view.raw;
    let mut n_melee = 0.0f32;
    let mut n_eng = 0.0f32;
    let mut min_d = 20.0f32;
    for i in 0..b.n_actors {
        if !view.is_actor_visible(i) {
            continue;
        }
        let a = &b.actors[i];
        if a.side == side {
            if !a.is_ranged() {
                n_melee += 1.0;
                if view.zoc_count_at(a.tile, side) > 0 {
                    n_eng += 1.0;
                }
            }
            for j in 0..b.n_actors {
                if !view.is_actor_visible(j) {
                    continue;
                }
                let e = &b.actors[j];
                if !e.is_immobile_mortar() && e.side != side {
                    let d = b.map.tile_dist(a.tile, e.tile) as f32;
                    if d < min_d {
                        min_d = d;
                    }
                }
            }
        }
    }
    let r_eng = n_eng / n_melee.max(1.0);
    let d_min = min_d.min(22.5);
    let z = 0.85 * (d_min - 2.2) - 5.0 * r_eng;
    1.0 / (1.0 + (-z).exp())
}

#[inline]
pub fn effective_puct_sim_cap() -> u32 {
    let tl = TL_PUCT_SIM_CAP.with(|c| c.get());
    if tl > 0 {
        tl
    } else {
        PUCT_SIM_CAP.load(Ordering::Relaxed)
    }
}
