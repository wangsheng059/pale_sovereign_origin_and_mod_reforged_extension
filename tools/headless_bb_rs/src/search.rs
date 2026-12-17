//! 24-Core Rayon Parallel Belief-State IS-MCTS, Synchronized CRN Evaluators,
//! and Strictly-Public Perspective-Symmetric Entity-Graph Feature Extraction for RTX 4090 Training.

use crate::combat::*;
use crate::hex::{compute_reachable, compute_reachable_view, has_los, zoc_count_at, ReachGrid};
use crate::ort_eval;
use crate::policy::*;
use crate::procgen::{generate_procedural_battle, GEN80_ENEMY_SCHED, GEN81_ENEMY_SCHED, GEN84_ENEMY_SCHED};
use crate::state::*;
use rayon::prelude::*;
use std::borrow::Cow;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Instant;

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

pub const MAX_NN_ACTORS: usize = 48;
pub const MAX_NN_CORPSES: usize = 8;
pub const MAX_NN_TERRAIN: usize = 8;
pub const MAX_NN_ENTITIES: usize = 64; // Gen 79: 48 balanced actors + 8 corpses + 8 terrain anchors
pub const F_ENT_LEGACY: usize = 40;
pub const F_ENT: usize = 68;          // Gen 90: 40 base + 6 turn-synergy + 8 Gen 84 + 6 Gen 88 + 8 Gen 90 public symmetric cols (60..67)
pub const F_PAIR: usize = 8;
pub const MAX_NN_CANDS: usize = 32;   // Gen 84 Pillar 1: K_root <= 32 (anti-charge / Spearwall / corpse denial / primary attacks)
pub const INTERNAL_K_CHILD: usize = 6; // Gen 82: K_child = 6 offline (8 at >=250ms live budget)
pub const F_CAND: usize = 36;
pub const F_GLOBAL: usize = 16;
pub const VALUE_SCALE_G82: f32 = 175.0;

#[inline]
pub fn effective_max_cands(s: &FlatBattleState) -> usize {
    if s.max_cands_override > 0 {
        (s.max_cands_override as usize).clamp(4, MAX_NN_CANDS)
    } else {
        MAX_NN_CANDS
    }
}

/// Compute side-invariant relative turn-order position `in [0, 1]` for all actors in `pub_s`.
/// Uses ONLY `pub_s`'s public turn queue and public effective initiative -> 0 FoW leak & 100% perspective-symmetric!
pub fn compute_public_turn_order_rel(pub_s: &FlatBattleState) -> [f32; MAX_ACTORS] {
    let mut out = [0.0f32; MAX_ACTORS];
    let mut ordered: Vec<usize> = Vec::with_capacity(pub_s.n_actors);
    let mut in_list = [false; MAX_ACTORS];

    let tile_key = |u: usize| -> (i16, i16) {
        if u < pub_s.n_actors {
            let t = pub_s.actors[u].tile;
            if t >= 0 && (t as usize) < pub_s.map.n_tiles {
                return (pub_s.map.pos_x[t as usize], pub_s.map.pos_y[t as usize]);
            }
        }
        (i16::MAX, i16::MAX)
    };

    if pub_s.tq_head < pub_s.tq_tail || pub_s.active_uid >= 0 {
        for qi in pub_s.tq_head..pub_s.tq_tail {
            let u = pub_s.turn_queue[qi] as usize;
            if u < pub_s.n_actors {
                in_list[u] = true;
            }
        }
        // Place explicit active actor at rank 0 whenever currently acting and not re-queued via Wait!
        if pub_s.active_uid >= 0 {
            let au = pub_s.active_uid as usize;
            if au < pub_s.n_actors && !in_list[au] {
                let a = &pub_s.actors[au];
                if a.alive()
                    && !a.non_combatant()
                    && a.tile >= 0
                    && a.is_turn_done == 0
                    && !a.is_stunned()
                {
                    ordered.push(au);
                    in_list[au] = true;
                }
            }
        }
        // Any other alive, actionable unit with `is_turn_done == 0` not in `turn_queue[tq_head..tq_tail]`
        let mut active_now: Vec<(f32, (i16, i16), usize)> = Vec::new();
        for i in 0..pub_s.n_actors {
            let a = &pub_s.actors[i];
            if !in_list[i]
                && a.alive()
                && !a.non_combatant()
                && a.tile >= 0
                && a.is_turn_done == 0
                && !a.is_stunned()
                && a.morale != MORALE_FLEEING
                && (a.ap >= 4 || a.can_second_wind_wait())
            {
                active_now.push((a.effective_initiative(), tile_key(i), i));
            }
        }
        active_now.sort_by(|x, y| {
            y.0.partial_cmp(&x.0)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then(x.1.cmp(&y.1))
                .then(x.2.cmp(&y.2))
        });
        for (_, _, u) in active_now {
            ordered.push(u);
        }
        for qi in pub_s.tq_head..pub_s.tq_tail {
            let u = pub_s.turn_queue[qi] as usize;
            if u < pub_s.n_actors {
                let a = &pub_s.actors[u];
                if a.alive()
                    && !a.non_combatant()
                    && a.tile >= 0
                    && a.is_turn_done == 0
                    && !a.is_stunned()
                    && a.morale != MORALE_FLEEING
                {
                    ordered.push(u);
                }
            }
        }
    } else {
        let mut fallback: Vec<(u8, f32, (i16, i16), usize)> = Vec::with_capacity(pub_s.n_actors);
        for i in 0..pub_s.n_actors {
            let a = &pub_s.actors[i];
            if a.alive()
                && !a.non_combatant()
                && a.tile >= 0
                && a.is_turn_done == 0
                && !a.is_stunned()
                && a.morale != MORALE_FLEEING
            {
                fallback.push((a.wait_spent, a.effective_initiative(), tile_key(i), i));
            }
        }
        fallback.sort_by(|x, y| {
            x.0.cmp(&y.0)
                .then_with(|| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal))
                .then(x.2.cmp(&y.2))
                .then(x.3.cmp(&y.3))
        });
        for (_, _, _, u) in fallback {
            ordered.push(u);
        }
    }

    let m = ordered.len().max(1) as f32;
    for (rank, &u) in ordered.iter().enumerate() {
        if u < MAX_ACTORS && out[u] == 0.0 {
            out[u] = (1.0 - (rank as f32) / m).clamp(0.0, 1.0);
        }
    }
    out
}

/// Populate Gen 82 synergy columns `40..45` (`turn_order_rel`, `can_act_this_round`, `rem_ap_norm`,
/// `has_armor_shred_or_cc`, `ghost_ward_norm`, `is_shaken_or_focus_tgt`) strictly from public `pub_s`.
#[inline]
fn fill_gen82_synergy_cols(pub_s: &FlatBattleState, uid: usize, turn_rel: f32, dst6: &mut [f32]) {
    let a = &pub_s.actors[uid];
    let not_incap = a.is_turn_done == 0 && !a.is_stunned() && a.morale != MORALE_FLEEING;
    let can_act = not_incap && (a.ap >= 4 || a.can_second_wind_wait());
    let rem_ap = if not_incap {
        (a.ap as f32 / (a.ap_max.max(9) as f32)).clamp(0.0, 1.5)
    } else {
        0.0
    };
    let has_shred_cc = a.arm_mult >= 1.25
        || (a.flags2 & (FL2_HAS_HAMMER_WEP | FL2_HAS_MACE_WEP | FL2_HAS_FIREARM | FL2_BAG_THROW_AXE)) != 0
        || (a.skills
            & (SK_THROW_NET
                | SK_STUN
                | SK_DISARM
                | SK_SPLIT_SHIELD
                | SK_SHIELD_BASH
                | SK_POCKET_SAND
                | SK_THROW_DIRT
                | SK_HOOK
                | SK_PALE_BANSHEE_WAIL
                | SK_PALE_HORRIFIC_WAIL))
            != 0
        || (a.flags & (FL_BAG_NET | FL_BAG_WHIP)) != 0;
    let ghost_ward_n = (a.pale.ward as f32 / 3.0).clamp(0.0, 1.0);
    let opp_side = 1 - a.side.min(1);
    let is_focus = is_side_focus_target(pub_s, opp_side, uid);
    let is_shaken = !a.is_undead() && (a.morale == MORALE_WAVERING || a.morale == MORALE_BREAKING);

    dst6[0] = turn_rel;
    dst6[1] = if can_act { 1.0 } else { 0.0 };
    dst6[2] = rem_ap;
    dst6[3] = if has_shred_cc { 1.0 } else { 0.0 };
    dst6[4] = ghost_ward_n;
    dst6[5] = if is_shaken || is_focus { 1.0 } else { 0.0 };
}

/// Side-neutral check for whether corpses carry real tactical mechanics in this battle
/// (undead, Necromancers/Mentors, corpse-consuming Nachzehrers, Crusader Sanctify, or flagged special corpses).
/// In pure living battles with only ordinary dead humans/beasts, corpses have zero gameplay effect.
#[inline]
pub(crate) fn battle_has_corpse_mechanics(pub_s: &FlatBattleState) -> bool {
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() {
            continue;
        }
        if a.is_undead()
            || a.is_chief()
            || (a.skills
                & (SK_RAISE_UNDEAD
                    | SK_BGP_RAISE
                    | SK_CORPSE_EXP
                    | SK_PALE_SOUL_BIND
                    | SK_PALE_CORPSE_SHOT
                    | SK_SUMMON_ZOMBIE))
                != 0
            || (a.tac_abil_mask & TAC_MON_FEAST) != 0
            || a.has_skill_slot(SSID_GRUESOME_FEAST)
            || a.has_skill_slot(SSID_CRUS_SANCTIFY)
            || a.has_skill_slot(SSID_PALE_SPECIAL)
        {
            return true;
        }
    }
    for t in 0..pub_s.map.n_tiles {
        if (pub_s.corpse_tile[t]
            & (CORPSE_SELF_RES | CORPSE_GUARD | CORPSE_PALE_SHOT | CORPSE_SOULBIND))
            != 0
        {
            return true;
        }
    }
    false
}

/// Strictly side-neutral corpse denial feature in `[0, 1]` for corpse tokens (col 51).
#[inline]
fn corpse_denial_feat(pub_s: &FlatBattleState, tile: usize) -> f32 {
    if !battle_has_corpse_mechanics(pub_s) || tile >= pub_s.map.n_tiles || pub_s.corpse_tile[tile] == 0 {
        return 0.0;
    }
    let cf = pub_s.corpse_tile[tile];
    let mut v = if (cf & CORPSE_SELF_RES) != 0 { 0.55f32 } else { 0.20f32 };
    if (cf & CORPSE_HIGH_WEP) != 0 {
        v += 0.45f32;
    }
    if pub_s.occ_actor[tile] >= 0 {
        v *= 0.25f32;
    }
    v.clamp(0.0, 1.0)
}

/// Populate Gen 84 strictly public, 100% perspective-symmetric entity columns `46..54` from `pub_s`:
///   46: `can_charge_or_linebreaker_next_turn`
///   47: `is_spearwall_or_indomitable_or_brace`
///   48: `is_berserker_or_rage_stack_norm`
///   49: `shield_durability_norm`
///   50: `self_res_undead_threat`
///   51: `corpse_denial_value` (camping or adjacent to high-value uncamped corpse)
///   52: `ally_flank_support_count_norm`
///   53: `incoming_charge_threat_count_norm`
#[inline]
fn fill_gen84_public_cols(pub_s: &FlatBattleState, uid: usize, dst8: &mut [f32]) {
    let a = &pub_s.actors[uid];
    let mobile = !a.is_rooted() && !a.is_stunned() && a.morale != MORALE_FLEEING;
    let has_chg_lb = (a.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
        || (a.skills & SK_JUGGERNAUT_CHARGE) != 0;
    let mut foe_in_chg_r = false;
    let mut incoming_chargers = 0i32;
    if a.tile >= 0 {
        for oi in 0..pub_s.n_actors {
            let o = &pub_s.actors[oi];
            if !o.alive() || o.non_combatant() || o.tile < 0 || o.side == a.side {
                continue;
            }
            let d = pub_s.map.tile_dist(a.tile, o.tile);
            if has_chg_lb && d >= 1 && d <= 5 {
                foe_in_chg_r = true;
            }
            if d >= 2
                && d <= 4
                && !o.is_rooted()
                && !o.is_stunned()
                && o.morale != MORALE_FLEEING
                && ((o.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
                    || (o.skills & SK_JUGGERNAUT_CHARGE) != 0)
            {
                incoming_chargers += 1;
            }
        }
    }

    let col46 = if has_chg_lb && mobile && a.fat < a.fat_max.saturating_sub(12) {
        if foe_in_chg_r { 1.0 } else { 0.5 }
    } else {
        0.0
    };
    let col47 = if (a.effects & EFF_SPEARWALL) != 0 {
        1.0
    } else if (a.effects & EFF_INDOMITABLE) != 0 {
        0.75
    } else if (a.skills & (SK_SPEARWALL | SK_INDOMITABLE)) != 0 && a.ap >= 4 {
        0.35
    } else {
        0.0
    };
    let col48 = if a.berserk_rage_stacks > 0 {
        ((a.berserk_rage_stacks as f32) / 5.0).clamp(0.25, 1.0)
    } else if (a.flags2 & FL2_IS_ORC_BERSERKER) != 0 || (a.effects & EFF_BERSERKER_RAGE) != 0 {
        0.25
    } else if (a.perks & PERK_BERSERK) != 0 && a.is_2h() {
        0.15
    } else {
        0.0
    };
    let col49 = if a.has_shield() {
        (a.sh_cond as f32 / 64.0).clamp(0.05, 1.5)
    } else {
        0.0
    };
    let col50 = if (a.flags & FL_IS_ZOMBIE) != 0 && (a.flags2 & FL2_HAS_SELF_RES) == 0 {
        1.0
    } else if a.is_undead() && (a.flags & FL_HVT_CASTER) != 0 {
        0.5
    } else {
        0.0
    };
    let has_corpse_mech = battle_has_corpse_mechanics(pub_s);
    let mut col51 = 0.0f32;
    let mut adj_allies = 0i32;
    if a.tile >= 0 && (a.tile as usize) < pub_s.map.n_tiles {
        let tu = a.tile as usize;
        if has_corpse_mech && pub_s.corpse_tile[tu] != 0 {
            col51 = 1.0;
        }
        for dir in 0..6 {
            let nb = pub_s.map.neighbors[tu][dir];
            if nb < 0 {
                continue;
            }
            let nbu = nb as usize;
            if has_corpse_mech && col51 < 0.5 && pub_s.corpse_tile[nbu] != 0 && pub_s.occ_actor[nbu] < 0 {
                let cf = pub_s.corpse_tile[nbu];
                if (cf & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) != 0 {
                    col51 = 0.5;
                }
            }
            let ou = pub_s.occ_actor[nbu];
            if ou >= 0 && (ou as usize) < pub_s.n_actors {
                let oa = &pub_s.actors[ou as usize];
                if oa.alive() && !oa.non_combatant() && oa.side == a.side {
                    adj_allies += 1;
                }
            }
        }
    }

    dst8[0] = col46;
    dst8[1] = col47;
    dst8[2] = col48;
    dst8[3] = col49;
    dst8[4] = col50;
    dst8[5] = col51;
    dst8[6] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
    dst8[7] = (incoming_chargers as f32 / 3.0).clamp(0.0, 1.5);
}

/// Populate Gen 88 strictly public, 100% perspective-symmetric entity columns `54..60` from `pub_s` (Table 2.2):
///   54: `stance_riposte_shieldwall_hook`
///   55: `ranged_loaded_ammo_tempo`
///   56: `unacted_threat_and_aoe_ray_exposure`
///   57: `bleed_impact_shred_vuln`
///   58: `formation_cohesion_and_hill_anchor`
///   59: `hvt_threat_and_catchability`
/// Every comparison strictly checks `o.side == a.side` or `o.side != a.side` (never hardcoded `side == 0`)
/// so `|V(s) + V(swap(s))| == 0.00e+00` holds identically across all 60 columns.
#[inline]
fn fill_gen88_public_cols(pub_s: &FlatBattleState, uid: usize, dst6: &mut [f32]) {
    let a = &pub_s.actors[uid];
    let my_side = a.side;
    let a_tile = a.tile;
    let valid_tile = a_tile >= 0 && (a_tile as usize) < pub_s.map.n_tiles;

    // col 54: stance_riposte_shieldwall_hook
    let free_en_garde = (a.perks2 & PERK2_EN_GARDE) != 0
        && a.is_2h()
        && (a.flags2 & FL2_HAS_SWORD_WEP) != 0
        && a.is_turn_done != 0;
    let mut col54 = if (a.effects & EFF_RIPOSTE) != 0 || free_en_garde { 1.0f32 } else { 0.0f32 };
    if (a.effects & EFF_SHIELDWALL) != 0 {
        let mut linked_sw = false;
        if valid_tile {
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[a_tile as usize][dir];
                if nb >= 0 {
                    let ou = pub_s.occ_actor[nb as usize];
                    if ou >= 0 && (ou as usize) < pub_s.n_actors {
                        let oa = &pub_s.actors[ou as usize];
                        if oa.alive() && !oa.non_combatant() && oa.side == my_side && (oa.effects & EFF_SHIELDWALL) != 0 {
                            linked_sw = true;
                            break;
                        }
                    }
                }
            }
        }
        col54 += if linked_sw { 1.0 } else { 0.5 };
    }
    let duo_active = (a.perks2 & PERK2_DYNAMIC_DUO) != 0 && a.duo_partner_uid >= 0;
    if (a.effects2 & (EFF2_BEARDED_BLADE | EFF2_FOLLOW_UP)) != 0 || duo_active {
        col54 += 0.35;
    }
    if a.retribution_stacks > 0 {
        col54 += 0.25 * (a.retribution_stacks as f32).min(4.0);
    }
    if a.cmd_link_count >= 7 && a.cmd_share_used == 0 {
        col54 += 0.40;
    }
    if (a.effects & EFF_HOOKED_SHIELD) != 0 || (a.effects2 & EFF2_TAUNTED) != 0 {
        col54 -= 0.50;
    }
    col54 = col54.clamp(-1.5, 2.5);

    // col 55: ranged_loaded_ammo_tempo
    let col55 = if a.is_ranged() {
        let ammo_frac = if a.ammo_max > 0 {
            (a.ammo as f32 / a.ammo_max as f32).clamp(0.0, 1.0)
        } else if a.ammo > 0 {
            (a.ammo as f32 / 10.0).clamp(0.0, 1.0)
        } else {
            0.0
        };
        let loaded_base = if (a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0 {
            if (a.flags & FL_IS_LOADED) != 0 { 1.0 } else { 0.0 }
        } else {
            0.75
        };
        let ta_b = if (a.effects & EFF_TAKE_AIM) != 0 { 0.25 } else { 0.0 };
        let sb_b = if (a.perks & PERK_STEADY_BRACE) != 0 && (a.effects2 & EFF2_STEADY_BRACE_BROKEN) == 0 {
            0.25
        } else {
            0.0
        };
        (loaded_base * ammo_frac + ta_b + sb_b).clamp(0.0, 1.5)
    } else {
        0.0
    };

    // col 56: unacted_threat_and_aoe_ray_exposure
    let mut unacted_cnt = 0.0f32;
    let mut aoe_ray = 0.0f32;
    let mut fire_pen = 0.0f32;
    if valid_tile {
        if (a.effects2 & EFF2_IMM_FIRE) == 0
            && (a_tile as usize) < pub_s.fire_tile_turns.len()
            && pub_s.fire_tile_turns[a_tile as usize] > 0
        {
            fire_pen = 0.60;
        }
        for oi in 0..pub_s.n_actors {
            let o = &pub_s.actors[oi];
            if !o.alive() || o.non_combatant() || o.tile < 0 || o.side == my_side {
                continue;
            }
            if o.is_turn_done != 0 || o.is_stunned() || o.morale == MORALE_FLEEING || o.is_ranged() {
                continue;
            }
            let d = pub_s.map.tile_dist(a_tile, o.tile);
            let step_r = if o.is_rooted() {
                0
            } else {
                ((o.ap - o.pri_ap as i16).max(0) / 2).clamp(0, 3) as i32
            };
            let threat_r = (o.pri_max_r as i32).max(1) + step_r;
            if d <= threat_r {
                unacted_cnt += 1.0;
            }
            if d <= 3 && o.is_2h() && (o.skills & (SK_AOE_SPLIT | SK_AOE_SWEEP | SK_AOE_THRESH_REAP)) != 0 {
                // Check if another same-side ally adjacent to `a` is also within 2 hexes of this 2H AoE threat
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[a_tile as usize][dir];
                    if nb < 0 { continue; }
                    let ou = pub_s.occ_actor[nb as usize];
                    if ou >= 0 && (ou as usize) < pub_s.n_actors && (ou as usize) != uid {
                        let oa = &pub_s.actors[ou as usize];
                        if oa.alive() && !oa.non_combatant() && oa.side == my_side && pub_s.map.tile_dist(nb, o.tile) <= 2 {
                            aoe_ray += 0.35;
                            break;
                        }
                    }
                }
            }
        }
    }
    let col56 = ((unacted_cnt / 4.0) + aoe_ray.min(1.0) + fire_pen).clamp(0.0, 2.5);

    // col 57: bleed_impact_shred_vuln
    let bleed_v = if a.bleed_stacks > 0 || a.bleed_turns > 0 {
        let per_st = if (a.perks2 & PERK2_BLEEDER) != 0 { 10.0f32 } else { 5.0f32 };
        ((a.bleed_stacks.max(1) as f32) * per_st / 15.0).min(1.0)
    } else {
        0.0
    };
    let di_v = if (a.effects & EFF_DEEP_IMPACT) != 0 {
        let di_mult = (a.deep_impact_pct.clamp(1, 100) as f32) * 0.01;
        ((1.0 - di_mult) * 2.0).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let sp_v = ((a.spider_poison_stacks as f32) * 5.0 / 25.0).min(0.8);
    let fas_v = ((a.from_all_sides_stacks as f32) * 5.0 / 25.0).min(0.8);
    let mut deb_v = 0.0f32;
    if (a.effects2 & EFF2_GRAVE_CHILL) != 0 || a.grave_chill_turns > 0 { deb_v += 0.35; }
    if (a.effects2 & EFF2_SHELLSHOCKED) != 0 || a.shellshocked_turns > 0 { deb_v += 0.35; }
    if (a.effects2 & EFF2_SANGUINE_CURSE) != 0 || a.sanguine_turns > 0 { deb_v += 0.35; }
    if a.dismantled_head > 0 || a.dismantled_body > 0 { deb_v += 0.30; }
    if (a.effects2 & EFF2_WORN_DOWN) != 0 { deb_v += 0.30; }
    if (a.effects & EFF_DENTED_ARMOR) != 0 { deb_v += 0.25; }
    if (a.effects & EFF_CURSED) != 0 || a.curse_turns > 0 { deb_v += 0.25; }
    if a.exploit_mask != 0 || a.head_hunter_ready > 0 { deb_v += 0.25; }
    let col57 = (bleed_v + di_v + sp_v + fas_v + deb_v).clamp(0.0, 2.5);

    // col 58: formation_cohesion_and_hill_anchor (strictly own-side melee core centroid & connected high ground)
    let mut col58 = 0.0f32;
    if valid_tile {
        let mut mx_s = 0.0f32;
        let mut my_s = 0.0f32;
        let mut m_cnt = 0.0f32;
        let mut ax_s = 0.0f32;
        let mut ay_s = 0.0f32;
        let mut a_cnt = 0.0f32;
        let mut hg_near = 0i32;
        for oi in 0..pub_s.n_actors {
            let o = &pub_s.actors[oi];
            if !o.alive() || o.non_combatant() || o.tile < 0 || o.side != my_side {
                continue;
            }
            let ox = pub_s.map.pos_x[o.tile as usize] as f32;
            let oy = pub_s.map.pos_y[o.tile as usize] as f32;
            ax_s += ox;
            ay_s += oy;
            a_cnt += 1.0;
            if !o.is_ranged() && o.morale != MORALE_FLEEING {
                mx_s += ox;
                my_s += oy;
                m_cnt += 1.0;
            }
            if oi != uid && pub_s.map.levels[o.tile as usize] >= 1 && pub_s.map.tile_dist(a_tile, o.tile) <= 2 {
                hg_near += 1;
            }
        }
        let (cx, cy) = if m_cnt > 0.0 {
            (mx_s / m_cnt, my_s / m_cnt)
        } else if a_cnt > 0.0 {
            (ax_s / a_cnt, ay_s / a_cnt)
        } else {
            (pub_s.map.pos_x[a_tile as usize] as f32, pub_s.map.pos_y[a_tile as usize] as f32)
        };
        let dx = (pub_s.map.pos_x[a_tile as usize] as f32 - cx).abs();
        let dy = (pub_s.map.pos_y[a_tile as usize] as f32 - cy).abs();
        let d_cent = dx.max(dy) + 0.5 * dx.min(dy);
        if d_cent <= 3.0 {
            col58 += 0.50 * (1.0 - d_cent / 4.0);
        } else if d_cent > 4.0 {
            col58 -= 0.25 * (d_cent - 4.0).min(4.0);
        }
        if pub_s.map.levels[a_tile as usize] >= 1 {
            if hg_near >= 1 {
                col58 += 0.25 * (hg_near as f32).min(3.0);
            } else if d_cent > 4.0 {
                col58 -= 0.35;
            }
        }
    }
    col58 = col58.clamp(-1.5, 1.5);

    // col 59: hvt_threat_and_catchability
    let mut hvt_w = 0.0f32;
    if a.is_2h() && !a.has_shield() && !a.is_ranged() {
        hvt_w += 0.55;
    }
    if ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0) && (a.flags & FL_IS_LOADED) != 0 {
        hvt_w += 0.60;
    } else if a.is_ranged() {
        hvt_w += 0.35;
    }
    if (a.flags & FL_HVT_CASTER) != 0 || a.is_chief() {
        hvt_w += 0.70;
    }
    if (a.flags & FL_HVT_ELITE) != 0 {
        hvt_w += 0.40;
    }
    let mut catch_cnt = 0.0f32;
    if valid_tile && hvt_w > 0.0 {
        for oi in 0..pub_s.n_actors {
            let o = &pub_s.actors[oi];
            if !o.alive() || o.non_combatant() || o.tile < 0 || o.side == my_side || o.morale == MORALE_FLEEING || o.is_stunned() {
                continue;
            }
            let d = pub_s.map.tile_dist(a_tile, o.tile);
            if o.is_ranged() {
                if d <= (o.pri_max_r as i32) + 1 && has_los(&pub_s.map, o.tile, a_tile) {
                    catch_cnt += 0.65;
                }
            } else {
                let max_step = if o.is_rooted() { 0 } else { 4 };
                if d <= (o.pri_max_r as i32) + 2 {
                    catch_cnt += 1.0;
                } else if a.morale != MORALE_FLEEING && d <= (o.pri_max_r as i32) + max_step {
                    catch_cnt += 0.45;
                }
            }
        }
    }
    let catch_factor = (catch_cnt / 2.5).clamp(0.0, 1.0);
    let col59 = (hvt_w * catch_factor).clamp(0.0, 2.0);

    dst6[0] = col54;
    dst6[1] = col55;
    dst6[2] = col56;
    dst6[3] = col57;
    dst6[4] = col58;
    dst6[5] = col59;
}

/// Raw tile fire + miasma duration normalized to `[0.0, 1.5]` (terrain token & actor-agnostic).
#[inline]
fn raw_tile_hazard_norm(
    n_tiles: usize,
    fire_tile_turns: &[u8; MAX_TILES],
    miasma: &[(i16, u8, i16)],
    tile: i16,
) -> f32 {
    if tile < 0 || (tile as usize) >= n_tiles {
        return 0.0;
    }
    let tu = tile as usize;
    let fire = (fire_tile_turns[tu] as f32) / 3.0;
    let mias = miasma
        .iter()
        .filter(|&&(mt, tr, _)| mt == tile && tr > 0)
        .map(|&(_, tr, _)| tr)
        .max()
        .unwrap_or(0) as f32
        / 3.0;
    (fire + mias).clamp(0.0, 1.5)
}

/// Actor-specific effective fire + miasma hazard duration at `tile` normalized to `[0.0, 1.5]` (`flip_perspective`-invariant).
#[inline]
fn actor_tile_hazard_norm(
    a: &FlatActor,
    n_tiles: usize,
    fire_tile_turns: &[u8; MAX_TILES],
    miasma: &[(i16, u8, i16)],
    tile: i16,
) -> f32 {
    if tile < 0 || (tile as usize) >= n_tiles {
        return 0.0;
    }
    let tu = tile as usize;
    let fire = if (a.effects2 & EFF2_IMM_FIRE) == 0 {
        (fire_tile_turns[tu] as f32) / 3.0
    } else {
        0.0
    };
    let mias_ok = !a.is_undead() && (a.perks2 & PERK2_IMM_POISON) == 0 && a.miasma_mult > 0.0;
    let mias = if mias_ok {
        miasma
            .iter()
            .filter(|&&(mt, tr, ex)| mt == tile && tr > 0 && ex != i16::from(a.faction))
            .map(|&(_, tr, _)| tr)
            .max()
            .unwrap_or(0) as f32
            / 3.0
    } else {
        0.0
    };
    (fire + mias).clamp(0.0, 1.5)
}

/// Precompute board-wide true BFS melee pin pressure `(reach_unacted_melee, reach_acted_melee)` once per board (`pub_s`).
/// Strictly side-relative (`m.side != v.side`) and 100% invariant under `b.flip_perspective()`.
fn compute_board_melee_pin_pressure(pub_s: &FlatBattleState) -> ([u8; MAX_ACTORS], [u8; MAX_ACTORS]) {
    let mut reach_unacted = [0u8; MAX_ACTORS];
    let mut reach_acted = [0u8; MAX_ACTORS];
    let na = pub_s.n_actors.min(MAX_ACTORS);
    for mi in 0..na {
        let m = &pub_s.actors[mi];
        if !m.alive() || m.non_combatant() || m.tile < 0 || m.is_ranged() || m.is_stunned() || m.morale == MORALE_FLEEING {
            continue;
        }
        if m.disarm_turns > 0
            && !m.has_skill_slot(SSID_PALE_HEAVY_STOMP)
            && !m.has_skill_slot(SSID_ZOMBIE_ORC_BITE)
        {
            continue;
        }
        let atk_ap = (m.pri_ap as i16).clamp(3, 6);
        let unacted = m.is_turn_done == 0;
        let walk_ap = if unacted {
            (m.ap - atk_ap).max(0)
        } else {
            (m.ap_max.max(7) - atk_ap).clamp(0, 5)
        };
        let zoc_m = zoc_count_at(pub_s, m.tile, m.side);
        let rg_opt = if !m.is_rooted() && walk_ap >= 2 && zoc_m == 0 {
            Some(compute_reachable(pub_s, mi, walk_ap))
        } else {
            None
        };
        let m_lvl = pub_s.map.levels[m.tile as usize];
        for vi in 0..na {
            let v = &pub_s.actors[vi];
            if !v.alive() || v.non_combatant() || v.tile < 0 || v.side == m.side {
                continue;
            }
            let v_lvl = pub_s.map.levels[v.tile as usize];
            let adj_now = pub_s.map.tile_dist(m.tile, v.tile) == 1
                && (m_lvl - v_lvl).abs() <= 1
                && (!unacted || m.ap >= atk_ap);
            let mut can_reach = adj_now;
            if !can_reach {
                if let Some(ref rg) = rg_opt {
                    for dir in 0..6 {
                        let nb = pub_s.map.neighbors[v.tile as usize][dir];
                        if nb >= 0 {
                            let nbu = nb as usize;
                            if rg.best_ap[nbu] <= walk_ap && (pub_s.map.levels[nbu] - v_lvl).abs() <= 1 {
                                can_reach = true;
                                break;
                            }
                        }
                    }
                }
            }
            if can_reach {
                if unacted {
                    reach_unacted[vi] = reach_unacted[vi].saturating_add(1);
                } else {
                    reach_acted[vi] = reach_acted[vi].saturating_add(1);
                }
            }
        }
    }
    (reach_unacted, reach_acted)
}

/// Zero-copy `PublicBoardView` mirror of `compute_board_melee_pin_pressure` (zero FoW leak, bit-identical to `pub_s`).
fn compute_board_melee_pin_pressure_view(view: &PublicBoardView<'_>) -> ([u8; MAX_ACTORS], [u8; MAX_ACTORS]) {
    let mut reach_unacted = [0u8; MAX_ACTORS];
    let mut reach_acted = [0u8; MAX_ACTORS];
    let raw = view.raw;
    let na = raw.n_actors.min(MAX_ACTORS);
    for mi in 0..na {
        if !view.is_actor_visible(mi) {
            continue;
        }
        let m = &raw.actors[mi];
        if m.tile < 0 || m.is_ranged() || m.is_stunned() || m.morale == MORALE_FLEEING {
            continue;
        }
        if m.disarm_turns > 0
            && !m.has_skill_slot(SSID_PALE_HEAVY_STOMP)
            && !m.has_skill_slot(SSID_ZOMBIE_ORC_BITE)
        {
            continue;
        }
        let atk_ap = (m.pri_ap as i16).clamp(3, 6);
        let unacted = m.is_turn_done == 0;
        let walk_ap = if unacted {
            (m.ap - atk_ap).max(0)
        } else {
            (m.ap_max.max(7) - atk_ap).clamp(0, 5)
        };
        let zoc_m = view.zoc_count_at(m.tile, m.side);
        let rg_opt = if !m.is_rooted() && walk_ap >= 2 && zoc_m == 0 {
            Some(compute_reachable_view(view, mi, walk_ap))
        } else {
            None
        };
        let m_lvl = raw.map.levels[m.tile as usize];
        for vi in 0..na {
            if !view.is_actor_visible(vi) {
                continue;
            }
            let v = &raw.actors[vi];
            if v.tile < 0 || v.side == m.side {
                continue;
            }
            let v_lvl = raw.map.levels[v.tile as usize];
            let adj_now = raw.map.tile_dist(m.tile, v.tile) == 1
                && (m_lvl - v_lvl).abs() <= 1
                && (!unacted || m.ap >= atk_ap);
            let mut can_reach = adj_now;
            if !can_reach {
                if let Some(ref rg) = rg_opt {
                    for dir in 0..6 {
                        let nb = raw.map.neighbors[v.tile as usize][dir];
                        if nb >= 0 {
                            let nbu = nb as usize;
                            if rg.best_ap[nbu] <= walk_ap && (raw.map.levels[nbu] - v_lvl).abs() <= 1 {
                                can_reach = true;
                                break;
                            }
                        }
                    }
                }
            }
            if can_reach {
                if unacted {
                    reach_unacted[vi] = reach_unacted[vi].saturating_add(1);
                } else {
                    reach_acted[vi] = reach_acted[vi].saturating_add(1);
                }
            }
        }
    }
    (reach_unacted, reach_acted)
}

/// Purely intrinsic helper computing Gen 90 entity cols `60, 61, 63, 64, 67` for living actor `a` (100% perspective-symmetric).
#[inline]
fn fill_gen90_actor_intrinsic_cols(a: &FlatActor) -> (f32, f32, f32, f32, f32) {
    let col60 = if a.is_uc_deathless() {
        ((a.fat_max as i32 - a.fat as i32).max(0) as f32 / 120.0).clamp(0.0, 2.0)
    } else if !a.uses_fatigue() {
        1.5
    } else {
        ((a.fat_max as i32 - a.fat as i32).max(0) as f32 / 80.0).clamp(0.0, 2.0)
    };
    let col61 = if a.is_uc_deathless() {
        (0.25
            + (a.uc_mummy_wraps_armor() as f32 / 620.0) * 0.75
            + 0.15 * ((a.uc_soul_charges.min(3) as f32) / 3.0))
            .clamp(0.0, 1.25)
    } else {
        0.0
    };
    let base_unbaked = a.stat_initiative();
    let fat_gain = if a.is_uc_deathless() || !a.uses_fatigue() {
        0.0
    } else {
        let rec = (a.fat - (a.fat - a.fat_rec.max(0)).max(0)).max(0) as f32;
        let mut fm = if a.pale.malaise { 1.2f32 } else { 1.0f32 };
        if (a.perks & PERK_RELENTLESS) != 0 {
            fm *= 0.5;
        }
        if (a.perks2 & PERK2_SKIRMISHER) != 0 {
            fm *= 0.5;
        }
        rec * fm
    };
    let mut next_init = base_unbaked + fat_gain;
    if a.wait_spent != 0 && (a.perks & PERK_RELENTLESS) == 0 && next_init > 0.0 {
        next_init *= 0.75;
    }
    let col63 = (next_init + 50.0).clamp(0.0, 250.0) / 200.0;

    let mut col64 = 0.0f32;
    let qh_ready = ((a.perks & PERK_QUICK_HANDS) != 0 && a.quick_hands_spent == 0)
        || (a.cmd_link_count >= 3 && a.cmd_swap_spent == 0);
    if qh_ready {
        col64 += 0.35;
    }
    if (a.flags & FL_BAG_WHIP) != 0 && a.disarm_turns == 0 {
        let (sw, ap, fat) = a.bag_disarm_ap_fat();
        if a.ap >= sw + ap && a.can_afford_skill_fat(fat) {
            col64 += 0.35;
        }
    }
    if (a.flags & FL_BAG_NET) != 0 {
        let (sw, ap, fat) = a.bag_net_ap_fat();
        if a.ap >= sw + ap && a.can_afford_skill_fat(fat) {
            col64 += 0.30;
        }
    }
    let nbw = (a.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS);
    let has_bag_ranged_or_bomb = a.bag_bomb_mask != 0
        || if nbw > 0 {
            a.bag_weapons[..nbw].iter().any(|bw| {
                (bw.kind == BAG_WEP_THROWING && bw.ammo > 0)
                    || (bw.kind == BAG_WEP_HANDGONNE && (bw.flags & BAG_FL_LOADED) != 0)
                    || ((bw.flags & BAG_FL_RANGED) != 0 && bw.ammo > 0)
            })
        } else {
            (a.flags & FL_BAG_JAVELIN) != 0 || (a.flags2 & (FL2_BAG_THROW_AXE | FL2_BAG_HANDGONNE)) != 0
        };
    if has_bag_ranged_or_bomb {
        col64 += 0.35;
    }
    let has_bag_reach2 = (a.flags & FL_BAG_POLEARM) != 0
        || a.bag_weapons[..nbw]
            .iter()
            .any(|bw| bw.kind == BAG_WEP_REACH_2H || (bw.max_r >= 2 && (bw.flags & BAG_FL_RANGED) == 0));
    if has_bag_reach2 {
        col64 += 0.15;
    }
    col64 = col64.clamp(0.0, 1.5);

    let col67 = (((a.body_arm.max(0) as i32 + a.head_arm.max(0) as i32) as f32) / 450.0).clamp(0.0, 1.5);
    (col60, col61, col63, col64, col67)
}

/// Fill Gen 90 Block 2 symmetric public entity columns `60..68` on `pub_s` (bit-exact with `fill_gen90_public_cols_view`).
fn fill_gen90_public_cols(
    pub_s: &FlatBattleState,
    uid: usize,
    reach_unacted: &[u8; MAX_ACTORS],
    reach_acted: &[u8; MAX_ACTORS],
    dst8: &mut [f32],
) {
    let a = &pub_s.actors[uid];
    let (col60, col61, col63, col64, col67) = fill_gen90_actor_intrinsic_cols(a);
    let col62 = actor_tile_hazard_norm(a, pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, a.tile);

    let u_pin = reach_unacted[uid.min(MAX_ACTORS - 1)] as f32;
    let a_pin = reach_acted[uid.min(MAX_ACTORS - 1)] as f32;
    let col66 = ((u_pin / 3.0) + 0.5 * (a_pin / 3.0)).clamp(0.0, 1.5);

    let mut col65 = 0.0f32;
    if (a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.ammo > 0 || (a.flags & FL_IS_LOADED) != 0)
        && a.tile >= 0
        && zoc_count_at(pub_s, a.tile, a.side) == 0
    {
        let base_r = a.pri_max_r.max(if (a.flags2 & FL2_HAS_FIREARM) != 0 { 3 } else { 4 }) as i32;
        let rmax = base_r + (pub_s.map.levels[a.tile as usize].max(0) as i32);
        let mut clear_lof = 0i32;
        for fi in 0..pub_s.n_actors {
            let fe = &pub_s.actors[fi];
            if !fe.alive() || fe.non_combatant() || fe.side == a.side || fe.tile < 0 {
                continue;
            }
            let d = pub_s.map.tile_dist(a.tile, fe.tile);
            if (1..=rmax).contains(&d)
                && has_los(&pub_s.map, a.tile, fe.tile)
                && find_ranged_cover_blocker_from(pub_s, uid, a.tile, fi).is_none()
            {
                clear_lof += 1;
                if clear_lof >= 3 {
                    break;
                }
            }
        }
        let mut adj_eng_ally = false;
        if reach_unacted[uid.min(MAX_ACTORS - 1)] == 0 {
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[a.tile as usize][dir];
                if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 {
                    let au = pub_s.occ_actor[nb as usize] as usize;
                    if au != uid && au < pub_s.n_actors {
                        let al = &pub_s.actors[au];
                        if al.alive()
                            && !al.non_combatant()
                            && al.side == a.side
                            && zoc_count_at(pub_s, al.tile, al.side) > 0
                        {
                            adj_eng_ally = true;
                            break;
                        }
                    }
                }
            }
        }
        col65 = (0.50 * ((clear_lof.min(3) as f32) / 3.0) + if adj_eng_ally { 0.50 } else { 0.0 }).clamp(0.0, 1.0);
    }

    dst8[0] = col60;
    dst8[1] = col61;
    dst8[2] = col62;
    dst8[3] = col63;
    dst8[4] = col64;
    dst8[5] = col65;
    dst8[6] = col66;
    dst8[7] = col67;
}

/// Zero-copy `PublicBoardView` mirror of `fill_gen90_public_cols` (zero FoW leak, bit-exact with `pub_s`).
fn fill_gen90_public_cols_view(
    view: &PublicBoardView<'_>,
    uid: usize,
    reach_unacted: &[u8; MAX_ACTORS],
    reach_acted: &[u8; MAX_ACTORS],
    dst8: &mut [f32],
) {
    let raw = view.raw;
    let a = &raw.actors[uid];
    let (col60, col61, col63, col64, col67) = fill_gen90_actor_intrinsic_cols(a);
    let col62 = actor_tile_hazard_norm(a, raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, a.tile);

    let u_pin = reach_unacted[uid.min(MAX_ACTORS - 1)] as f32;
    let a_pin = reach_acted[uid.min(MAX_ACTORS - 1)] as f32;
    let col66 = ((u_pin / 3.0) + 0.5 * (a_pin / 3.0)).clamp(0.0, 1.5);

    let mut col65 = 0.0f32;
    if (a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.ammo > 0 || (a.flags & FL_IS_LOADED) != 0)
        && a.tile >= 0
        && view.zoc_count_at(a.tile, a.side) == 0
    {
        let base_r = a.pri_max_r.max(if (a.flags2 & FL2_HAS_FIREARM) != 0 { 3 } else { 4 }) as i32;
        let rmax = base_r + (raw.map.levels[a.tile as usize].max(0) as i32);
        let mut clear_lof = 0i32;
        for fi in 0..raw.n_actors {
            if !view.is_actor_visible(fi) {
                continue;
            }
            let fe = &raw.actors[fi];
            if fe.side == a.side || fe.tile < 0 {
                continue;
            }
            let d = raw.map.tile_dist(a.tile, fe.tile);
            if (1..=rmax).contains(&d)
                && has_los(&raw.map, a.tile, fe.tile)
                && find_ranged_cover_blocker_from_view(view, uid, a.tile, fi).is_none()
            {
                clear_lof += 1;
                if clear_lof >= 3 {
                    break;
                }
            }
        }
        let mut adj_eng_ally = false;
        if reach_unacted[uid.min(MAX_ACTORS - 1)] == 0 {
            for dir in 0..6 {
                let nb = raw.map.neighbors[a.tile as usize][dir];
                if nb >= 0 {
                    let occ = view.occ_actor_at(nb as usize);
                    if occ >= 0 {
                        let au = occ as usize;
                        if au != uid && view.is_actor_visible(au) {
                            let al = &raw.actors[au];
                            if al.side == a.side && view.zoc_count_at(al.tile, al.side) > 0 {
                                adj_eng_ally = true;
                                break;
                            }
                        }
                    }
                }
            }
        }
        col65 = (0.50 * ((clear_lof.min(3) as f32) / 3.0) + if adj_eng_ally { 0.50 } else { 0.0 }).clamp(0.0, 1.0);
    }

    dst8[0] = col60;
    dst8[1] = col61;
    dst8[2] = col62;
    dst8[3] = col63;
    dst8[4] = col64;
    dst8[5] = col65;
    dst8[6] = col66;
    dst8[7] = col67;
}

/// Zero-copy `PublicBoardView` mirror of `compute_public_turn_order_rel` (bit-for-bit identical!).
pub fn compute_public_turn_order_rel_view(view: &PublicBoardView<'_>) -> [f32; MAX_ACTORS] {
    let raw = view.raw;
    let mut out = [0.0f32; MAX_ACTORS];
    let mut ordered: Vec<usize> = Vec::with_capacity(raw.n_actors);
    let mut in_list = [false; MAX_ACTORS];

    let tile_key = |u: usize| -> (i16, i16) {
        if u < raw.n_actors && !view.is_stripped_enemy(u) {
            let t = raw.actors[u].tile;
            if t >= 0 && (t as usize) < raw.map.n_tiles {
                return (raw.map.pos_x[t as usize], raw.map.pos_y[t as usize]);
            }
        }
        (i16::MAX, i16::MAX)
    };

    if view.has_visible_tq || view.active_uid >= 0 {
        for qi in raw.tq_head..raw.tq_tail {
            let u = raw.turn_queue[qi] as usize;
            if u < raw.n_actors && view.is_alive_public(u) {
                in_list[u] = true;
            }
        }
        if view.active_uid >= 0 {
            let au = view.active_uid as usize;
            if au < raw.n_actors && !in_list[au] && view.is_actor_visible(au) {
                let a = &raw.actors[au];
                if a.is_turn_done == 0 && !a.is_stunned() {
                    ordered.push(au);
                    in_list[au] = true;
                }
            }
        }
        let mut active_now: Vec<(f32, (i16, i16), usize)> = Vec::new();
        for i in 0..raw.n_actors {
            if !in_list[i] && view.is_actor_visible(i) {
                let a = &raw.actors[i];
                if a.is_turn_done == 0
                    && !a.is_stunned()
                    && a.morale != MORALE_FLEEING
                    && (a.ap >= 4 || a.can_second_wind_wait())
                {
                    active_now.push((a.effective_initiative(), tile_key(i), i));
                }
            }
        }
        active_now.sort_by(|x, y| {
            y.0.partial_cmp(&x.0)
                .unwrap_or(std::cmp::Ordering::Equal)
                .then(x.1.cmp(&y.1))
                .then(x.2.cmp(&y.2))
        });
        for (_, _, u) in active_now {
            ordered.push(u);
        }
        for qi in raw.tq_head..raw.tq_tail {
            let u = raw.turn_queue[qi] as usize;
            if u < raw.n_actors && view.is_actor_visible(u) {
                let a = &raw.actors[u];
                if a.is_turn_done == 0 && !a.is_stunned() && a.morale != MORALE_FLEEING {
                    ordered.push(u);
                }
            }
        }
    } else {
        let mut fallback: Vec<(u8, f32, (i16, i16), usize)> = Vec::with_capacity(raw.n_actors);
        for i in 0..raw.n_actors {
            if view.is_actor_visible(i) {
                let a = &raw.actors[i];
                if a.is_turn_done == 0 && !a.is_stunned() && a.morale != MORALE_FLEEING {
                    fallback.push((a.wait_spent, a.effective_initiative(), tile_key(i), i));
                }
            }
        }
        fallback.sort_by(|x, y| {
            x.0.cmp(&y.0)
                .then_with(|| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal))
                .then(x.2.cmp(&y.2))
                .then(x.3.cmp(&y.3))
        });
        for (_, _, _, u) in fallback {
            ordered.push(u);
        }
    }

    let m = ordered.len().max(1) as f32;
    for (rank, &u) in ordered.iter().enumerate() {
        if u < MAX_ACTORS && out[u] == 0.0 {
            out[u] = (1.0 - (rank as f32) / m).clamp(0.0, 1.0);
        }
    }
    out
}

#[inline]
fn fill_gen82_synergy_cols_view(view: &PublicBoardView<'_>, uid: usize, turn_rel: f32, dst6: &mut [f32]) {
    let a = &view.raw.actors[uid];
    let not_incap = a.is_turn_done == 0 && !a.is_stunned() && a.morale != MORALE_FLEEING;
    let can_act = not_incap && (a.ap >= 4 || a.can_second_wind_wait());
    let rem_ap = if not_incap {
        (a.ap as f32 / (a.ap_max.max(9) as f32)).clamp(0.0, 1.5)
    } else {
        0.0
    };
    let has_shred_cc = a.arm_mult >= 1.25
        || (a.flags2 & (FL2_HAS_HAMMER_WEP | FL2_HAS_MACE_WEP | FL2_HAS_FIREARM | FL2_BAG_THROW_AXE)) != 0
        || (a.skills
            & (SK_THROW_NET
                | SK_STUN
                | SK_DISARM
                | SK_SPLIT_SHIELD
                | SK_SHIELD_BASH
                | SK_POCKET_SAND
                | SK_THROW_DIRT
                | SK_HOOK
                | SK_PALE_BANSHEE_WAIL
                | SK_PALE_HORRIFIC_WAIL))
            != 0
        || (a.flags & (FL_BAG_NET | FL_BAG_WHIP)) != 0;
    let ghost_ward_n = (a.pale.ward as f32 / 3.0).clamp(0.0, 1.0);
    let opp_side = 1 - a.side.min(1);
    let is_focus = view.is_side_focus_target(opp_side, uid);
    let is_shaken = !a.is_undead() && (a.morale == MORALE_WAVERING || a.morale == MORALE_BREAKING);

    dst6[0] = turn_rel;
    dst6[1] = if can_act { 1.0 } else { 0.0 };
    dst6[2] = rem_ap;
    dst6[3] = if has_shred_cc { 1.0 } else { 0.0 };
    dst6[4] = ghost_ward_n;
    dst6[5] = if is_shaken || is_focus { 1.0 } else { 0.0 };
}

#[inline]
pub(crate) fn battle_has_corpse_mechanics_view(view: &PublicBoardView<'_>) -> bool {
    let raw = view.raw;
    for i in 0..raw.n_actors {
        if !view.is_alive_public(i) {
            continue;
        }
        let a = &raw.actors[i];
        if a.non_combatant() {
            continue;
        }
        if a.is_undead()
            || a.is_chief()
            || (a.skills
                & (SK_RAISE_UNDEAD
                    | SK_BGP_RAISE
                    | SK_CORPSE_EXP
                    | SK_PALE_SOUL_BIND
                    | SK_PALE_CORPSE_SHOT
                    | SK_SUMMON_ZOMBIE))
                != 0
            || (a.tac_abil_mask & TAC_MON_FEAST) != 0
            || a.has_skill_slot(SSID_GRUESOME_FEAST)
            || a.has_skill_slot(SSID_CRUS_SANCTIFY)
            || a.has_skill_slot(SSID_PALE_SPECIAL)
        {
            return true;
        }
    }
    let mut found_special = false;
    view.for_each_visible_corpse(|t| {
        if (raw.corpse_tile[t]
            & (CORPSE_SELF_RES | CORPSE_GUARD | CORPSE_PALE_SHOT | CORPSE_SOULBIND))
            != 0
        {
            found_special = true;
        }
    });
    found_special
}

#[inline]
fn corpse_denial_feat_view(view: &PublicBoardView<'_>, tile: usize, has_corpse_mech: bool) -> f32 {
    if !has_corpse_mech || tile >= view.raw.map.n_tiles {
        return 0.0;
    }
    let cf = view.corpse_tile_at(tile);
    if cf == 0 {
        return 0.0;
    }
    let mut v = if (cf & CORPSE_SELF_RES) != 0 { 0.55f32 } else { 0.20f32 };
    if (cf & CORPSE_HIGH_WEP) != 0 {
        v += 0.45f32;
    }
    if view.occ_actor_at(tile) >= 0 {
        v *= 0.25f32;
    }
    v.clamp(0.0, 1.0)
}

#[inline]
fn fill_gen84_public_cols_view(
    view: &PublicBoardView<'_>,
    uid: usize,
    has_corpse_mech: bool,
    dst8: &mut [f32],
) {
    let raw = view.raw;
    let a = &raw.actors[uid];
    let mobile = !a.is_rooted() && !a.is_stunned() && a.morale != MORALE_FLEEING;
    let has_chg_lb = (a.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
        || (a.skills & SK_JUGGERNAUT_CHARGE) != 0;
    let mut foe_in_chg_r = false;
    let mut incoming_chargers = 0i32;
    if a.tile >= 0 {
        for oi in 0..raw.n_actors {
            if !view.is_actor_visible(oi) {
                continue;
            }
            let o = &raw.actors[oi];
            if o.side == a.side {
                continue;
            }
            let d = raw.map.tile_dist(a.tile, o.tile);
            if has_chg_lb && d >= 1 && d <= 5 {
                foe_in_chg_r = true;
            }
            if d >= 2
                && d <= 4
                && !o.is_rooted()
                && !o.is_stunned()
                && o.morale != MORALE_FLEEING
                && ((o.flags2 & (FL2_HAS_CHARGE | FL2_HAS_LINE_BREAKER)) != 0
                    || (o.skills & SK_JUGGERNAUT_CHARGE) != 0)
            {
                incoming_chargers += 1;
            }
        }
    }

    let col46 = if has_chg_lb && mobile && a.fat < a.fat_max.saturating_sub(12) {
        if foe_in_chg_r { 1.0 } else { 0.5 }
    } else {
        0.0
    };
    let col47 = if (a.effects & EFF_SPEARWALL) != 0 {
        1.0
    } else if (a.effects & EFF_INDOMITABLE) != 0 {
        0.75
    } else if (a.skills & (SK_SPEARWALL | SK_INDOMITABLE)) != 0 && a.ap >= 4 {
        0.35
    } else {
        0.0
    };
    let col48 = if a.berserk_rage_stacks > 0 {
        ((a.berserk_rage_stacks as f32) / 5.0).clamp(0.25, 1.0)
    } else if (a.flags2 & FL2_IS_ORC_BERSERKER) != 0 || (a.effects & EFF_BERSERKER_RAGE) != 0 {
        0.25
    } else if (a.perks & PERK_BERSERK) != 0 && a.is_2h() {
        0.15
    } else {
        0.0
    };
    let col49 = if a.has_shield() {
        (a.sh_cond as f32 / 64.0).clamp(0.05, 1.5)
    } else {
        0.0
    };
    let col50 = if (a.flags & FL_IS_ZOMBIE) != 0 && (a.flags2 & FL2_HAS_SELF_RES) == 0 {
        1.0
    } else if a.is_undead() && (a.flags & FL_HVT_CASTER) != 0 {
        0.5
    } else {
        0.0
    };
    let mut col51 = 0.0f32;
    let mut adj_allies = 0i32;
    if a.tile >= 0 && (a.tile as usize) < raw.map.n_tiles {
        let tu = a.tile as usize;
        if has_corpse_mech && view.corpse_tile_at(tu) != 0 {
            col51 = 1.0;
        }
        for dir in 0..6 {
            let nb = raw.map.neighbors[tu][dir];
            if nb < 0 {
                continue;
            }
            let nbu = nb as usize;
            if has_corpse_mech && col51 < 0.5 && view.corpse_tile_at(nbu) != 0 && view.occ_actor_at(nbu) < 0 {
                let cf = view.corpse_tile_at(nbu);
                if (cf & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) != 0 {
                    col51 = 0.5;
                }
            }
            let ou = view.occ_actor_at(nbu);
            if ou >= 0 && (ou as usize) < raw.n_actors {
                let oiu = ou as usize;
                let oa = &raw.actors[oiu];
                if view.is_alive_public(oiu) && !oa.non_combatant() && oa.side == a.side {
                    adj_allies += 1;
                }
            }
        }
    }

    dst8[0] = col46;
    dst8[1] = col47;
    dst8[2] = col48;
    dst8[3] = col49;
    dst8[4] = col50;
    dst8[5] = col51;
    dst8[6] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
    dst8[7] = (incoming_chargers as f32 / 3.0).clamp(0.0, 1.5);
}

#[inline]
fn fill_gen88_public_cols_view(view: &PublicBoardView<'_>, uid: usize, dst6: &mut [f32]) {
    let raw = view.raw;
    let a = &raw.actors[uid];
    let my_side = a.side;
    let a_tile = a.tile;
    let valid_tile = a_tile >= 0 && (a_tile as usize) < raw.map.n_tiles;

    let free_en_garde = (a.perks2 & PERK2_EN_GARDE) != 0
        && a.is_2h()
        && (a.flags2 & FL2_HAS_SWORD_WEP) != 0
        && a.is_turn_done != 0;
    let mut col54 = if (a.effects & EFF_RIPOSTE) != 0 || free_en_garde { 1.0f32 } else { 0.0f32 };
    if (a.effects & EFF_SHIELDWALL) != 0 {
        let mut linked_sw = false;
        if valid_tile {
            for dir in 0..6 {
                let nb = raw.map.neighbors[a_tile as usize][dir];
                if nb >= 0 {
                    let ou = view.occ_actor_at(nb as usize);
                    if ou >= 0 && (ou as usize) < raw.n_actors {
                        let oiu = ou as usize;
                        let oa = &raw.actors[oiu];
                        if view.is_alive_public(oiu) && !oa.non_combatant() && oa.side == my_side && (oa.effects & EFF_SHIELDWALL) != 0 {
                            linked_sw = true;
                            break;
                        }
                    }
                }
            }
        }
        col54 += if linked_sw { 1.0 } else { 0.5 };
    }
    let duo_active = (a.perks2 & PERK2_DYNAMIC_DUO) != 0 && a.duo_partner_uid >= 0;
    if (a.effects2 & (EFF2_BEARDED_BLADE | EFF2_FOLLOW_UP)) != 0 || duo_active {
        col54 += 0.35;
    }
    if a.retribution_stacks > 0 {
        col54 += 0.25 * (a.retribution_stacks as f32).min(4.0);
    }
    if a.cmd_link_count >= 7 && a.cmd_share_used == 0 {
        col54 += 0.40;
    }
    if (a.effects & EFF_HOOKED_SHIELD) != 0 || (a.effects2 & EFF2_TAUNTED) != 0 {
        col54 -= 0.50;
    }
    col54 = col54.clamp(-1.5, 2.5);

    let col55 = if a.is_ranged() {
        let ammo_frac = if a.ammo_max > 0 {
            (a.ammo as f32 / a.ammo_max as f32).clamp(0.0, 1.0)
        } else if a.ammo > 0 {
            (a.ammo as f32 / 10.0).clamp(0.0, 1.0)
        } else {
            0.0
        };
        let loaded_base = if (a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0 {
            if (a.flags & FL_IS_LOADED) != 0 { 1.0 } else { 0.0 }
        } else {
            0.75
        };
        let ta_b = if (a.effects & EFF_TAKE_AIM) != 0 { 0.25 } else { 0.0 };
        let sb_b = if (a.perks & PERK_STEADY_BRACE) != 0 && (a.effects2 & EFF2_STEADY_BRACE_BROKEN) == 0 {
            0.25
        } else {
            0.0
        };
        (loaded_base * ammo_frac + ta_b + sb_b).clamp(0.0, 1.5)
    } else {
        0.0
    };

    let mut unacted_cnt = 0.0f32;
    let mut aoe_ray = 0.0f32;
    let mut fire_pen = 0.0f32;
    if valid_tile {
        if (a.effects2 & EFF2_IMM_FIRE) == 0
            && (a_tile as usize) < raw.fire_tile_turns.len()
            && raw.fire_tile_turns[a_tile as usize] > 0
        {
            fire_pen = 0.60;
        }
        for oi in 0..raw.n_actors {
            if !view.is_actor_visible(oi) {
                continue;
            }
            let o = &raw.actors[oi];
            if o.side == my_side {
                continue;
            }
            if o.is_turn_done != 0 || o.is_stunned() || o.morale == MORALE_FLEEING || o.is_ranged() {
                continue;
            }
            let d = raw.map.tile_dist(a_tile, o.tile);
            let step_r = if o.is_rooted() {
                0
            } else {
                ((o.ap - o.pri_ap as i16).max(0) / 2).clamp(0, 3) as i32
            };
            let threat_r = (o.pri_max_r as i32).max(1) + step_r;
            if d <= threat_r {
                unacted_cnt += 1.0;
            }
            if d <= 3 && o.is_2h() && (o.skills & (SK_AOE_SPLIT | SK_AOE_SWEEP | SK_AOE_THRESH_REAP)) != 0 {
                for dir in 0..6 {
                    let nb = raw.map.neighbors[a_tile as usize][dir];
                    if nb < 0 { continue; }
                    let ou = view.occ_actor_at(nb as usize);
                    if ou >= 0 && (ou as usize) < raw.n_actors && (ou as usize) != uid {
                        let oiu = ou as usize;
                        let oa = &raw.actors[oiu];
                        if view.is_alive_public(oiu) && !oa.non_combatant() && oa.side == my_side && raw.map.tile_dist(nb, o.tile) <= 2 {
                            aoe_ray += 0.35;
                            break;
                        }
                    }
                }
            }
        }
    }
    let col56 = ((unacted_cnt / 4.0) + aoe_ray.min(1.0) + fire_pen).clamp(0.0, 2.5);

    let bleed_v = if a.bleed_stacks > 0 || a.bleed_turns > 0 {
        let per_st = if (a.perks2 & PERK2_BLEEDER) != 0 { 10.0f32 } else { 5.0f32 };
        ((a.bleed_stacks.max(1) as f32) * per_st / 15.0).min(1.0)
    } else {
        0.0
    };
    let di_v = if (a.effects & EFF_DEEP_IMPACT) != 0 {
        let di_mult = (a.deep_impact_pct.clamp(1, 100) as f32) * 0.01;
        ((1.0 - di_mult) * 2.0).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let sp_v = ((a.spider_poison_stacks as f32) * 5.0 / 25.0).min(0.8);
    let fas_v = ((a.from_all_sides_stacks as f32) * 5.0 / 25.0).min(0.8);
    let mut deb_v = 0.0f32;
    if (a.effects2 & EFF2_GRAVE_CHILL) != 0 || a.grave_chill_turns > 0 { deb_v += 0.35; }
    if (a.effects2 & EFF2_SHELLSHOCKED) != 0 || a.shellshocked_turns > 0 { deb_v += 0.35; }
    if (a.effects2 & EFF2_SANGUINE_CURSE) != 0 || a.sanguine_turns > 0 { deb_v += 0.35; }
    if a.dismantled_head > 0 || a.dismantled_body > 0 { deb_v += 0.30; }
    if (a.effects2 & EFF2_WORN_DOWN) != 0 { deb_v += 0.30; }
    if (a.effects & EFF_DENTED_ARMOR) != 0 { deb_v += 0.25; }
    if (a.effects & EFF_CURSED) != 0 || a.curse_turns > 0 { deb_v += 0.25; }
    if a.exploit_mask != 0 || a.head_hunter_ready > 0 { deb_v += 0.25; }
    let col57 = (bleed_v + di_v + sp_v + fas_v + deb_v).clamp(0.0, 2.5);

    let mut col58 = 0.0f32;
    if valid_tile {
        let mut mx_s = 0.0f32;
        let mut my_s = 0.0f32;
        let mut m_cnt = 0.0f32;
        let mut ax_s = 0.0f32;
        let mut ay_s = 0.0f32;
        let mut a_cnt = 0.0f32;
        let mut hg_near = 0i32;
        for oi in 0..raw.n_actors {
            if !view.is_actor_visible(oi) {
                continue;
            }
            let o = &raw.actors[oi];
            if o.side != my_side {
                continue;
            }
            let ox = raw.map.pos_x[o.tile as usize] as f32;
            let oy = raw.map.pos_y[o.tile as usize] as f32;
            ax_s += ox;
            ay_s += oy;
            a_cnt += 1.0;
            if !o.is_ranged() && o.morale != MORALE_FLEEING {
                mx_s += ox;
                my_s += oy;
                m_cnt += 1.0;
            }
            if oi != uid && raw.map.levels[o.tile as usize] >= 1 && raw.map.tile_dist(a_tile, o.tile) <= 2 {
                hg_near += 1;
            }
        }
        let (cx, cy) = if m_cnt > 0.0 {
            (mx_s / m_cnt, my_s / m_cnt)
        } else if a_cnt > 0.0 {
            (ax_s / a_cnt, ay_s / a_cnt)
        } else {
            (raw.map.pos_x[a_tile as usize] as f32, raw.map.pos_y[a_tile as usize] as f32)
        };
        let dx = (raw.map.pos_x[a_tile as usize] as f32 - cx).abs();
        let dy = (raw.map.pos_y[a_tile as usize] as f32 - cy).abs();
        let d_cent = dx.max(dy) + 0.5 * dx.min(dy);
        if d_cent <= 3.0 {
            col58 += 0.50 * (1.0 - d_cent / 4.0);
        } else if d_cent > 4.0 {
            col58 -= 0.25 * (d_cent - 4.0).min(4.0);
        }
        if raw.map.levels[a_tile as usize] >= 1 {
            if hg_near >= 1 {
                col58 += 0.25 * (hg_near as f32).min(3.0);
            } else if d_cent > 4.0 {
                col58 -= 0.35;
            }
        }
    }
    col58 = col58.clamp(-1.5, 1.5);

    let mut hvt_w = 0.0f32;
    if a.is_2h() && !a.has_shield() && !a.is_ranged() {
        hvt_w += 0.55;
    }
    if ((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0) && (a.flags & FL_IS_LOADED) != 0 {
        hvt_w += 0.60;
    } else if a.is_ranged() {
        hvt_w += 0.35;
    }
    if (a.flags & FL_HVT_CASTER) != 0 || a.is_chief() {
        hvt_w += 0.70;
    }
    if (a.flags & FL_HVT_ELITE) != 0 {
        hvt_w += 0.40;
    }
    let mut catch_cnt = 0.0f32;
    if valid_tile && hvt_w > 0.0 {
        for oi in 0..raw.n_actors {
            if !view.is_actor_visible(oi) {
                continue;
            }
            let o = &raw.actors[oi];
            if o.side == my_side || o.morale == MORALE_FLEEING || o.is_stunned() {
                continue;
            }
            let d = raw.map.tile_dist(a_tile, o.tile);
            if o.is_ranged() {
                if d <= (o.pri_max_r as i32) + 1 && has_los(&raw.map, o.tile, a_tile) {
                    catch_cnt += 0.65;
                }
            } else {
                let max_step = if o.is_rooted() { 0 } else { 4 };
                if d <= (o.pri_max_r as i32) + 2 {
                    catch_cnt += 1.0;
                } else if a.morale != MORALE_FLEEING && d <= (o.pri_max_r as i32) + max_step {
                    catch_cnt += 0.45;
                }
            }
        }
    }
    let catch_factor = (catch_cnt / 2.5).clamp(0.0, 1.0);
    let col59 = (hvt_w * catch_factor).clamp(0.0, 2.0);

    dst6[0] = col54;
    dst6[1] = col55;
    dst6[2] = col56;
    dst6[3] = col57;
    dst6[4] = col58;
    dst6[5] = col59;
}

/// Strictly public, perspective-normalized Entity-Graph + Corpse/Terrain + Candidate feature bundle (Gen 78 v3).
pub struct GraphSample {
    pub ent_feats: Vec<f32>,    // [MAX_NN_ENTITIES * F_ENT]
    pub pair_feats: Vec<f32>,   // [MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR]
    pub cand_feats: Vec<f32>,   // [MAX_NN_CANDS * F_CAND]
    pub global_feats: Vec<f32>, // [F_GLOBAL]
    pub n_valid_ent: usize,     // Active non-padding token count (1..=64) for dynamic-N ONNX inference!
    pub n_valid_cands: usize,
    pub cands: Vec<CandidateAction>,
}

impl GraphSample {
    /// Pack active `[n_ent, F_ENT]` and `[n_ent, n_ent, F_PAIR]` tightly for dynamic-N ONNX inference.
    pub fn pack_dynamic_n(&self, target_n: usize) -> (Vec<f32>, Vec<f32>) {
        let n = target_n.clamp(1, MAX_NN_ENTITIES);
        let mut ent_c = vec![0.0f32; n * F_ENT];
        let copy_n = self.n_valid_ent.min(n);
        ent_c[..copy_n * F_ENT].copy_from_slice(&self.ent_feats[..copy_n * F_ENT]);

        let mut pair_c = vec![0.0f32; n * n * F_PAIR];
        for i in 0..copy_n {
            let src_row = (i * MAX_NN_ENTITIES) * F_PAIR;
            let dst_row = (i * n) * F_PAIR;
            pair_c[dst_row..dst_row + copy_n * F_PAIR]
                .copy_from_slice(&self.pair_feats[src_row..src_row + copy_n * F_PAIR]);
        }
        (ent_c, pair_c)
    }
}

/// Extract strictly public, perspective-normalized Entity-Graph features from `state`.
/// Uses zero-copy `PublicBoardView` so ZERO fog-hidden enemy OR corpse data can ever leak!
pub fn extract_public_graph(state: &FlatBattleState, root_uid: usize, mode_macro: bool) -> GraphSample {
    extract_public_graph_with_cands(state, root_uid, None, mode_macro)
}

/// Same as `extract_public_graph`, optionally reusing pre-generated `cands_override` (e.g., `K=5` internal PUCT nodes).
pub fn extract_public_graph_with_cands(
    state: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> GraphSample {
    let view = PublicBoardView::from_state(state);
    extract_public_graph_with_view(&view, root_uid, cands_override, mode_macro)
}

/// Zero-copy `PublicBoardView` implementation of `extract_public_graph_with_cands` (bit-for-bit identical!).
pub fn extract_public_graph_with_view(
    view: &PublicBoardView<'_>,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> GraphSample {
    let raw = view.raw;
    let mut eff_root = root_uid;
    if eff_root >= raw.n_actors || !view.is_alive_public(eff_root) || raw.actors[eff_root].tile < 0 {
        eff_root = 0;
        for i in 0..raw.n_actors {
            if view.is_actor_visible(i) && raw.actors[i].side == 0 {
                eff_root = i;
                break;
            }
        }
    }
    let r_tile = if eff_root < raw.n_actors && !view.is_stripped_enemy(eff_root) && raw.actors[eff_root].tile >= 0 {
        raw.actors[eff_root].tile
    } else {
        0
    };
    let rx = raw.map.pos_x[r_tile as usize] as f32;
    let ry = raw.map.pos_y[r_tile as usize] as f32;
    let rl = raw.map.levels[r_tile as usize] as f32;

    let mut has_root = false;
    let mut ally_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(raw.n_actors);
    let mut foe_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(raw.n_actors);
    for i in 0..raw.n_actors {
        if !view.is_actor_visible(i) {
            continue;
        }
        let a = &raw.actors[i];
        let d = raw.map.tile_dist(r_tile, a.tile);
        if i == eff_root {
            has_root = true;
        } else if a.side == 0 {
            let prio = if a.is_chief() { 0u8 } else if (a.flags & FL_SUMMON) == 0 { 1u8 } else { 2u8 };
            ally_pool.push((i, prio, d));
        } else {
            let prio = if (a.flags & FL_HVT_CASTER) != 0 || (a.effects & EFF_CHAMPION) != 0 {
                0u8
            } else if (a.flags & FL_HVT_ELITE) != 0 || a.is_ranged() {
                1u8
            } else {
                2u8
            };
            foe_pool.push((i, prio, d));
        }
    }
    let pos_key_g = |u: usize| -> (i16, i16) {
        let t = raw.actors[u].tile as usize;
        (raw.map.pos_x[t], raw.map.pos_y[t])
    };
    ally_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));
    foe_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));

    let rem_slots = MAX_NN_ACTORS.saturating_sub(if has_root { 1 } else { 0 });
    let half_foe = 24usize;
    let mut take_foe = foe_pool.len().min(half_foe);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            let add_f = (foe_pool.len() - take_foe).min(leftover);
            take_foe += add_f;
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut ents: Vec<(usize, i32)> = Vec::with_capacity(MAX_NN_ACTORS);
    if has_root {
        ents.push((eff_root, 0));
    }
    for &(uid, _, d) in ally_pool.iter().take(take_ally) {
        ents.push((uid, d));
    }
    for &(uid, _, d) in foe_pool.iter().take(take_foe) {
        ents.push((uid, d));
    }
    let n_actors_tok = ents.len();

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut ent_feats = vec![0.0f32; MAX_NN_ENTITIES * F_ENT];
    let mut pair_feats = vec![0.0f32; MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR];
    let mut global_feats = vec![0.0f32; F_GLOBAL];
    let mut tok_meta: Vec<(i16, u8, i32, i32)> = Vec::with_capacity(MAX_NN_ENTITIES);

    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;
    let mut min_front_d = 20.0f32;
    let mut cx_sum = 0.0f32;
    let mut cy_sum = 0.0f32;

    let turn_rel_map = compute_public_turn_order_rel_view(view);
    let has_corpse_mech = battle_has_corpse_mechanics_view(view);
    let (pin_unacted, pin_acted) = compute_board_melee_pin_pressure_view(view);
    for (slot, &(uid, d_root)) in ents.iter().enumerate() {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot as i16;
        }
        let a = &raw.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (view.zoc_count_at(a.tile, a.side) as f32) / 4.0;
        let a_lvl = raw.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let base = slot * F_ENT;
        ent_feats[base + 0] = if uid == eff_root { 1.0 } else { 0.0 };
        ent_feats[base + 1] = if is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 2] = if !is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 3] = hp_p.clamp(0.0, 2.0);
        ent_feats[base + 4] = ba_p.clamp(0.0, 1.0);
        ent_feats[base + 5] = ha_p.clamp(0.0, 1.0);
        ent_feats[base + 6] = fat_p.clamp(0.0, 1.0);
        ent_feats[base + 7] = ap_p.clamp(0.0, 1.5);
        let lw_m = view.actor_lone_wolf_stat_mult(uid);
        ent_feats[base + 8] = (apply_pos_mult_f32(a.effective_msk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 9] = (apply_pos_mult_f32(a.effective_rsk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 10] = (apply_pos_mult_f32(a.effective_mdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 11] = (apply_pos_mult_f32(a.effective_rdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        ent_feats[base + 13] = dmg_avg.clamp(0.0, 2.0);
        ent_feats[base + 14] = if a.is_2h() { 1.0 } else { 0.0 };
        ent_feats[base + 15] = if a.is_ranged() { 1.0 } else { 0.0 };
        ent_feats[base + 16] = if a.has_shield() { 1.0 } else { 0.0 };
        ent_feats[base + 17] = if a.is_undead() { 1.0 } else { 0.0 };
        ent_feats[base + 18] = if a.is_chief() { 1.0 } else { 0.0 };
        ent_feats[base + 19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 22] = if a.is_rooted() { 1.0 } else { 0.0 };
        ent_feats[base + 23] = if a.is_stunned() { 1.0 } else { 0.0 };
        ent_feats[base + 24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        ent_feats[base + 25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        ent_feats[base + 28] = (a.morale as f32) / 5.0;
        ent_feats[base + 29] = zoc_n;
        ent_feats[base + 30] = lvl_n;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 35] = if can_use_recover(a) { 1.0 } else { 0.0 };
        ent_feats[base + 36] = 0.0;
        ent_feats[base + 37] = 0.0;
        ent_feats[base + 38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || a.spider_poison_turns > 0 || a.corpse_poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };
        fill_gen82_synergy_cols_view(view, uid, turn_rel_map[uid.min(MAX_ACTORS - 1)], &mut ent_feats[base + 40..base + 46]);
        fill_gen84_public_cols_view(view, uid, has_corpse_mech, &mut ent_feats[base + 46..base + 54]);
        fill_gen88_public_cols_view(view, uid, &mut ent_feats[base + 54..base + 60]);
        fill_gen90_public_cols_view(view, uid, &pin_unacted, &pin_acted, &mut ent_feats[base + 60..base + 68]);

        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));
        cx_sum += raw.map.pos_x[a.tile as usize] as f32;
        cy_sum += raw.map.pos_y[a.tile as usize] as f32;

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            if (d_root as f32) < min_front_d {
                min_front_d = d_root as f32;
            }
        }
    }

    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    if has_corpse_mech {
        view.for_each_visible_corpse(|t| {
            let mut adj_any = if view.occ_actor_at(t) >= 0 { 1i32 } else { 0i32 };
            for dir in 0..6 {
                let nb = raw.map.neighbors[t][dir];
                if nb >= 0 && view.occ_actor_at(nb as usize) >= 0 {
                    adj_any += 1;
                }
            }
            let val = adj_any * 120 + (raw.corpse_max_hp[t] as i32) + (raw.corpse_armor[t] as i32) / 2;
            vis_corpses.push((t as i16, val));
        });
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let slot = tok_meta.len();
        corpse_slots.push((ct, slot as i16));
        let base = slot * F_ENT;
        let ctu = ct as usize;
        let d_root = raw.map.tile_dist(r_tile, ct);
        ent_feats[base + 3] = (raw.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        ent_feats[base + 4] = (raw.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        ent_feats[base + 29] = if view.occ_actor_at(ctu) >= 0 { 1.0 } else { 0.0 };
        ent_feats[base + 30] = (raw.map.levels[ctu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 36] = 1.0;
        ent_feats[base + 51] = corpse_denial_feat_view(view, ctu, has_corpse_mech);
        ent_feats[base + 61] = if (view.corpse_tile_at(ctu) & CORPSE_PRESENT) != 0
            && raw.uc_infections.iter().any(|&(it, _)| it == ct)
        {
            1.0
        } else {
            0.0
        };
        tok_meta.push((ct, 2, 0, 0));
    }

    let n_tot_act = (n_actors_tok.max(1)) as f32;
    let cx = cx_sum / n_tot_act;
    let cy = cy_sum / n_tot_act;
    let mut key_tiles: Vec<(i16, f32, u8)> = Vec::new();
    for t in 0..raw.map.n_tiles {
        if raw.map.static_blocked[t] != 0 { continue; }
        let tx = raw.map.pos_x[t] as f32;
        let ty = raw.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = raw.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = raw.map.neighbors[t][dir];
            if nb < 0 || raw.map.static_blocked[nb as usize] != 0 {
                adj_blk += 1;
            }
        }
        if lvl >= 1 || adj_blk >= 2 {
            let score = (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12;
            key_tiles.push((t as i16, score, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    let mut picked_terrain: Vec<i16> = Vec::with_capacity(MAX_NN_TERRAIN);
    for &(tt, _, adj_blk) in &key_tiles {
        if picked_terrain.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_terrain.iter().any(|&pt| raw.map.tile_dist(pt, tt) <= 1) {
            continue;
        }
        picked_terrain.push(tt);
        let slot = tok_meta.len();
        let base = slot * F_ENT;
        let ttu = tt as usize;
        let d_root = raw.map.tile_dist(r_tile, tt);
        ent_feats[base + 29] = (adj_blk as f32) / 4.0;
        ent_feats[base + 30] = (raw.map.levels[ttu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if raw.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if raw.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 37] = 1.0;
        ent_feats[base + 62] = raw_tile_hazard_norm(raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, tt);
        tok_meta.push((tt, 2, 0, 0));
    }
    let n_ent = tok_meta.len().max(1);

    for i in 0..tok_meta.len() {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let xi = raw.map.pos_x[ti as usize] as f32 - rx;
        let yi = raw.map.pos_y[ti as usize] as f32 - ry;
        let li = raw.map.levels[ti as usize] as f32;
        for j in 0..tok_meta.len() {
            let (tj, sj, _, _) = tok_meta[j];
            let d = raw.map.tile_dist(ti, tj);
            let xj = raw.map.pos_x[tj as usize] as f32 - rx;
            let yj = raw.map.pos_y[tj as usize] as f32 - ry;
            let lj = raw.map.levels[tj as usize] as f32;
            let off = (i * MAX_NN_ENTITIES + j) * F_PAIR;
            pair_feats[off + 0] = (d as f32 / 15.0).min(1.5);
            pair_feats[off + 1] = ((xj - xi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 2] = ((yj - yi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 3] = ((lj - li) / 3.0).clamp(-1.0, 1.0);
            pair_feats[off + 4] = if d == 1 { 1.0 } else { 0.0 };
            pair_feats[off + 5] = if d <= 9 && has_los(&raw.map, ti, tj) { 1.0 } else { 0.0 };
            pair_feats[off + 6] = if si == 2 || sj == 2 { 0.0 } else if si == sj { 1.0 } else { -1.0 };
            pair_feats[off + 7] = if si < 2 && sj < 2 && d >= min_ri && d <= max_ri { 1.0 } else { 0.0 };
        }
    }

    global_feats[0] = (raw.round as f32 / 15.0).min(1.5);
    global_feats[1] = if raw.map.is_night { 1.0 } else { 0.0 };
    global_feats[2] = my_alive / 16.0;
    global_feats[3] = foe_vis / 16.0;
    global_feats[4] = my_ranged / 8.0;
    global_feats[5] = foe_ranged / 8.0;
    global_feats[6] = my_hp_s / my_alive.max(1.0);
    global_feats[7] = foe_hp_s / foe_vis.max(1.0);
    global_feats[8] = my_arm_s / my_alive.max(1.0);
    global_feats[9] = foe_arm_s / foe_vis.max(1.0);
    global_feats[10] = (min_front_d / 15.0).min(1.5);
    global_feats[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);
    global_feats[12] = (n_vis_corpses_total / 8.0).min(2.0);
    global_feats[13] = (raw.oath as f32) / 2.0;
    global_feats[14] = my_hg_n / my_alive.max(1.0);
    global_feats[15] = foe_hg_n / foe_vis.max(1.0);

    let eff_k = effective_max_cands(raw);
    let cands: Vec<CandidateAction> = if let Some(co) = cands_override {
        co.iter().copied().take(MAX_NN_CANDS).collect()
    } else if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        let c_state = view.as_public_state_for_cands();
        generate_candidates_rs(c_state.as_ref(), eff_root, eff_k)
    };

    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    let n_valid = cands.len().min(MAX_NN_CANDS);
    fill_cand_feats_view(
        view,
        eff_root,
        &cands[..n_valid],
        &uid_to_slot,
        &corpse_slots,
        rx,
        ry,
        rl,
        &mut cand_feats,
    );

    GraphSample {
        ent_feats,
        pair_feats,
        cand_feats,
        global_feats,
        n_valid_ent: n_ent,
        n_valid_cands: n_valid,
        cands,
    }
}

/// Legacy `clone_public_belief(0, false)` reference path kept for bit-exact unit-test regression verification.
#[cfg(test)]
pub fn extract_public_graph_legacy_clone(
    state: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> GraphSample {
    // 1. Strip ALL hidden enemies & hidden corpses strictly outside Side-0 vision!
    let pub_s = state.clone_public_belief(0, false);

    // 2. Gather visible living actors with balanced two-sided quota & Enemy HVT priority!
    let mut eff_root = root_uid;
    if eff_root >= pub_s.n_actors || !pub_s.actors[eff_root].alive() || pub_s.actors[eff_root].tile < 0 {
        eff_root = 0;
        for i in 0..pub_s.n_actors {
            if pub_s.actors[i].alive() && !pub_s.actors[i].non_combatant() && pub_s.actors[i].side == 0 && pub_s.actors[i].tile >= 0 {
                eff_root = i;
                break;
            }
        }
    }
    let r_tile = if eff_root < pub_s.n_actors && pub_s.actors[eff_root].tile >= 0 {
        pub_s.actors[eff_root].tile
    } else {
        0
    };
    let rx = pub_s.map.pos_x[r_tile as usize] as f32;
    let ry = pub_s.map.pos_y[r_tile as usize] as f32;
    let rl = pub_s.map.levels[r_tile as usize] as f32;

    let mut has_root = false;
    let mut ally_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    let mut foe_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() || a.tile < 0 {
            continue;
        }
        let d = pub_s.map.tile_dist(r_tile, a.tile);
        if i == eff_root {
            has_root = true;
        } else if a.side == 0 {
            // Preserve Chief (0), core living/permanent units (1), then closest summons (2)
            let prio = if a.is_chief() { 0u8 } else if (a.flags & FL_SUMMON) == 0 { 1u8 } else { 2u8 };
            ally_pool.push((i, prio, d));
        } else {
            // Preserve enemy HVT casters & Champions FIRST (0), then HVT elites & ranged (1), then melee by dist (2)
            let prio = if (a.flags & FL_HVT_CASTER) != 0 || (a.effects & EFF_CHAMPION) != 0 {
                0u8
            } else if (a.flags & FL_HVT_ELITE) != 0 || a.is_ranged() {
                1u8
            } else {
                2u8
            };
            foe_pool.push((i, prio, d));
        }
    }
    let pos_key_g = |u: usize| -> (i16, i16) {
        let t = pub_s.actors[u].tile as usize;
        (pub_s.map.pos_x[t], pub_s.map.pos_y[t])
    };
    ally_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));
    foe_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));

    let rem_slots = MAX_NN_ACTORS.saturating_sub(if has_root { 1 } else { 0 });
    let half_foe = 24usize;
    let mut take_foe = foe_pool.len().min(half_foe);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            let add_f = (foe_pool.len() - take_foe).min(leftover);
            take_foe += add_f;
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut ents: Vec<(usize, i32)> = Vec::with_capacity(MAX_NN_ACTORS);
    if has_root {
        ents.push((eff_root, 0));
    }
    for &(uid, _, d) in ally_pool.iter().take(take_ally) {
        ents.push((uid, d));
    }
    for &(uid, _, d) in foe_pool.iter().take(take_foe) {
        ents.push((uid, d));
    }
    let n_actors_tok = ents.len();

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut ent_feats = vec![0.0f32; MAX_NN_ENTITIES * F_ENT];
    let mut pair_feats = vec![0.0f32; MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR];
    let mut global_feats = vec![0.0f32; F_GLOBAL];

    // Parallel metadata arrays for unified pairwise hex-edge computation across Actors + Corpses + Terrain!
    // (tile_idx, side_code: 0=ally, 1=foe, 2=neutral, min_r, max_r)
    let mut tok_meta: Vec<(i16, u8, i32, i32)> = Vec::with_capacity(MAX_NN_ENTITIES);

    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;
    let mut min_front_d = 20.0f32;
    let mut cx_sum = 0.0f32;
    let mut cy_sum = 0.0f32;

    let turn_rel_map = compute_public_turn_order_rel(&pub_s);
    let (pin_unacted, pin_acted) = compute_board_melee_pin_pressure(&pub_s);
    for (slot, &(uid, d_root)) in ents.iter().enumerate() {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot as i16;
        }
        let a = &pub_s.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (zoc_count_at(&pub_s, a.tile, a.side) as f32) / 4.0;
        let a_lvl = pub_s.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let base = slot * F_ENT;
        ent_feats[base + 0] = if uid == eff_root { 1.0 } else { 0.0 };
        ent_feats[base + 1] = if is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 2] = if !is_ally { 1.0 } else { 0.0 };
        ent_feats[base + 3] = hp_p.clamp(0.0, 2.0);
        ent_feats[base + 4] = ba_p.clamp(0.0, 1.0);
        ent_feats[base + 5] = ha_p.clamp(0.0, 1.0);
        ent_feats[base + 6] = fat_p.clamp(0.0, 1.0);
        ent_feats[base + 7] = ap_p.clamp(0.0, 1.5);
        let lw_m = pub_s.actor_lone_wolf_stat_mult(uid);
        ent_feats[base + 8] = (apply_pos_mult_f32(a.effective_msk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 9] = (apply_pos_mult_f32(a.effective_rsk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        ent_feats[base + 10] = (apply_pos_mult_f32(a.effective_mdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 11] = (apply_pos_mult_f32(a.effective_rdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        ent_feats[base + 12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        ent_feats[base + 13] = dmg_avg.clamp(0.0, 2.0);
        ent_feats[base + 14] = if a.is_2h() { 1.0 } else { 0.0 };
        ent_feats[base + 15] = if a.is_ranged() { 1.0 } else { 0.0 };
        ent_feats[base + 16] = if a.has_shield() { 1.0 } else { 0.0 };
        ent_feats[base + 17] = if a.is_undead() { 1.0 } else { 0.0 };
        ent_feats[base + 18] = if a.is_chief() { 1.0 } else { 0.0 };
        ent_feats[base + 19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 22] = if a.is_rooted() { 1.0 } else { 0.0 };
        ent_feats[base + 23] = if a.is_stunned() { 1.0 } else { 0.0 };
        ent_feats[base + 24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        ent_feats[base + 25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        ent_feats[base + 28] = (a.morale as f32) / 5.0;
        ent_feats[base + 29] = zoc_n;
        ent_feats[base + 30] = lvl_n;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 35] = if can_use_recover(a) { 1.0 } else { 0.0 };
        ent_feats[base + 36] = 0.0; // is_corpse_token
        ent_feats[base + 37] = 0.0; // is_terrain_token
        ent_feats[base + 38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || a.spider_poison_turns > 0 || a.corpse_poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };
        fill_gen82_synergy_cols(&pub_s, uid, turn_rel_map[uid.min(MAX_ACTORS - 1)], &mut ent_feats[base + 40..base + 46]);
        fill_gen84_public_cols(&pub_s, uid, &mut ent_feats[base + 46..base + 54]);
        fill_gen88_public_cols(&pub_s, uid, &mut ent_feats[base + 54..base + 60]);
        fill_gen90_public_cols(&pub_s, uid, &pin_unacted, &pin_acted, &mut ent_feats[base + 60..base + 68]);

        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));
        cx_sum += pub_s.map.pos_x[a.tile as usize] as f32;
        cy_sum += pub_s.map.pos_y[a.tile as usize] as f32;

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            if (d_root as f32) < min_front_d {
                min_front_d = d_root as f32;
            }
        }
    }

    // 3. Gen 78 v3: Append up to `MAX_NN_CORPSES = 8` strictly-visible highest-value corpse tokens (side-neutral!)
    //    Prioritize corpses with nearby enemies (high CE/Raise leverage) + high HP/armor.
    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    if battle_has_corpse_mechanics(&pub_s) {
        for t in 0..pub_s.map.n_tiles {
            if pub_s.corpse_tile[t] != 0 {
                let mut adj_any = 0i32;
                if pub_s.occ_actor[t] >= 0 { adj_any += 1; }
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[t][dir];
                    if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 {
                        adj_any += 1;
                    }
                }
                let val = adj_any * 120 + (pub_s.corpse_max_hp[t] as i32) + (pub_s.corpse_armor[t] as i32) / 2;
                vis_corpses.push((t as i16, val));
            }
        }
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let slot = tok_meta.len();
        corpse_slots.push((ct, slot as i16));
        let base = slot * F_ENT;
        let ctu = ct as usize;
        let d_root = pub_s.map.tile_dist(r_tile, ct);
        ent_feats[base + 3] = (pub_s.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        ent_feats[base + 4] = (pub_s.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        ent_feats[base + 29] = if pub_s.occ_actor[ctu] >= 0 { 1.0 } else { 0.0 }; // occupied/camped flag
        ent_feats[base + 30] = (pub_s.map.levels[ctu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 36] = 1.0; // is_corpse_token!
        ent_feats[base + 51] = corpse_denial_feat(&pub_s, ctu);
        ent_feats[base + 61] = if (pub_s.corpse_tile[ctu] & CORPSE_PRESENT) != 0
            && pub_s.uc_infections.iter().any(|&(it, _)| it == ct)
        {
            1.0
        } else {
            0.0
        };
        tok_meta.push((ct, 2, 0, 0));
    }

    // 4. Gen 78 v3: Append up to `MAX_NN_TERRAIN = 8` key High-Ground / Chokepoint terrain tokens near combat center (side-neutral!)
    let n_tot_act = (n_actors_tok.max(1)) as f32;
    let cx = cx_sum / n_tot_act;
    let cy = cy_sum / n_tot_act;
    let mut key_tiles: Vec<(i16, f32, u8)> = Vec::new();
    for t in 0..pub_s.map.n_tiles {
        if pub_s.map.static_blocked[t] != 0 { continue; }
        let tx = pub_s.map.pos_x[t] as f32;
        let ty = pub_s.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = pub_s.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = pub_s.map.neighbors[t][dir];
            if nb < 0 || pub_s.map.static_blocked[nb as usize] != 0 {
                adj_blk += 1;
            }
        }
        if lvl >= 1 || adj_blk >= 2 {
            let score = (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12;
            key_tiles.push((t as i16, score, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    let mut picked_terrain: Vec<i16> = Vec::with_capacity(MAX_NN_TERRAIN);
    for &(tt, _, adj_blk) in &key_tiles {
        if picked_terrain.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_terrain.iter().any(|&pt| pub_s.map.tile_dist(pt, tt) <= 1) {
            continue;
        }
        picked_terrain.push(tt);
        let slot = tok_meta.len();
        let base = slot * F_ENT;
        let ttu = tt as usize;
        let d_root = pub_s.map.tile_dist(r_tile, tt);
        ent_feats[base + 29] = (adj_blk as f32) / 4.0;
        ent_feats[base + 30] = (pub_s.map.levels[ttu] as f32 - rl) / 3.0;
        ent_feats[base + 31] = (d_root as f32 / 15.0).min(1.5);
        ent_feats[base + 32] = if pub_s.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 33] = if pub_s.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        ent_feats[base + 37] = 1.0; // is_terrain_token!
        ent_feats[base + 62] = raw_tile_hazard_norm(pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, tt);
        tok_meta.push((tt, 2, 0, 0));
    }
    let n_ent = tok_meta.len().max(1);

    // 5. Pairwise relative hex geometry / LoS / range edge tensor [N, N, F_PAIR] across ALL tokens (Actors + Corpses + Terrain!)
    for i in 0..tok_meta.len() {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let xi = pub_s.map.pos_x[ti as usize] as f32 - rx;
        let yi = pub_s.map.pos_y[ti as usize] as f32 - ry;
        let li = pub_s.map.levels[ti as usize] as f32;
        for j in 0..tok_meta.len() {
            let (tj, sj, _, _) = tok_meta[j];
            let d = pub_s.map.tile_dist(ti, tj);
            let xj = pub_s.map.pos_x[tj as usize] as f32 - rx;
            let yj = pub_s.map.pos_y[tj as usize] as f32 - ry;
            let lj = pub_s.map.levels[tj as usize] as f32;
            let off = (i * MAX_NN_ENTITIES + j) * F_PAIR;
            pair_feats[off + 0] = (d as f32 / 15.0).min(1.5);
            pair_feats[off + 1] = ((xj - xi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 2] = ((yj - yi) / 20.0).clamp(-1.0, 1.0);
            pair_feats[off + 3] = ((lj - li) / 3.0).clamp(-1.0, 1.0);
            pair_feats[off + 4] = if d == 1 { 1.0 } else { 0.0 };
            pair_feats[off + 5] = if d <= 9 && has_los(&pub_s.map, ti, tj) { 1.0 } else { 0.0 };
            pair_feats[off + 6] = if si == 2 || sj == 2 { 0.0 } else if si == sj { 1.0 } else { -1.0 };
            pair_feats[off + 7] = if si < 2 && sj < 2 && d >= min_ri && d <= max_ri { 1.0 } else { 0.0 };
        }
    }

    global_feats[0] = (pub_s.round as f32 / 15.0).min(1.5);
    global_feats[1] = if pub_s.map.is_night { 1.0 } else { 0.0 };
    global_feats[2] = my_alive / 16.0;
    global_feats[3] = foe_vis / 16.0;
    global_feats[4] = my_ranged / 8.0;
    global_feats[5] = foe_ranged / 8.0;
    global_feats[6] = my_hp_s / my_alive.max(1.0);
    global_feats[7] = foe_hp_s / foe_vis.max(1.0);
    global_feats[8] = my_arm_s / my_alive.max(1.0);
    global_feats[9] = foe_arm_s / foe_vis.max(1.0);
    global_feats[10] = (min_front_d / 15.0).min(1.5);
    global_feats[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);
    global_feats[12] = (n_vis_corpses_total / 8.0).min(2.0);
    global_feats[13] = (pub_s.oath as f32) / 2.0;
    global_feats[14] = my_hg_n / my_alive.max(1.0);
    global_feats[15] = foe_hg_n / foe_vis.max(1.0);

    // 6. Build candidates (pre-supplied internal cands, 4 Macro Regimes R0..R3, or up to K=32 Atomic Candidates)
    let eff_k = effective_max_cands(&pub_s);
    let cands: Vec<CandidateAction> = if let Some(co) = cands_override {
        co.iter().copied().take(MAX_NN_CANDS).collect()
    } else if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        generate_candidates_rs(&pub_s, eff_root, eff_k)
    };

    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    let n_valid = cands.len().min(MAX_NN_CANDS);
    fill_cand_feats_rs(
        &pub_s,
        eff_root,
        &cands[..n_valid],
        &uid_to_slot,
        &corpse_slots,
        rx,
        ry,
        rl,
        &mut cand_feats,
    );

    GraphSample {
        ent_feats,
        pair_feats,
        cand_feats,
        global_feats,
        n_valid_ent: n_ent,
        n_valid_cands: n_valid,
        cands,
    }
}

/// Fast candidate-metadata-only extraction on an ALREADY publicly-masked `pub_s` (Gen 83 Stage 2):
/// Produces bit-for-bit identical `(cands, cand_feats)` to `extract_public_graph_with_cands` while skipping
/// the 128 KiB `64x64x8` `pair_feats` allocation, `N^2` `has_los` raycasts, `ent_feats`, `turn_rel_map`, and `key_tiles`!
pub fn extract_public_cands_meta_from_public(
    pub_s: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> (Vec<CandidateAction>, Vec<f32>, usize) {
    let mut eff_root = root_uid;
    if eff_root >= pub_s.n_actors || !pub_s.actors[eff_root].alive() || pub_s.actors[eff_root].tile < 0 {
        eff_root = 0;
        for i in 0..pub_s.n_actors {
            if pub_s.actors[i].alive() && !pub_s.actors[i].non_combatant() && pub_s.actors[i].side == 0 && pub_s.actors[i].tile >= 0 {
                eff_root = i;
                break;
            }
        }
    }
    let r_tile = if eff_root < pub_s.n_actors && pub_s.actors[eff_root].tile >= 0 {
        pub_s.actors[eff_root].tile
    } else {
        0
    };
    let rx = pub_s.map.pos_x[r_tile as usize] as f32;
    let ry = pub_s.map.pos_y[r_tile as usize] as f32;
    let rl = pub_s.map.levels[r_tile as usize] as f32;

    let mut has_root = false;
    let mut ally_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    let mut foe_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(pub_s.n_actors);
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() || a.tile < 0 {
            continue;
        }
        let d = pub_s.map.tile_dist(r_tile, a.tile);
        if i == eff_root {
            has_root = true;
        } else if a.side == 0 {
            let prio = if a.is_chief() { 0u8 } else if (a.flags & FL_SUMMON) == 0 { 1u8 } else { 2u8 };
            ally_pool.push((i, prio, d));
        } else {
            let prio = if (a.flags & FL_HVT_CASTER) != 0 || (a.effects & EFF_CHAMPION) != 0 {
                0u8
            } else if (a.flags & FL_HVT_ELITE) != 0 || a.is_ranged() {
                1u8
            } else {
                2u8
            };
            foe_pool.push((i, prio, d));
        }
    }
    let pos_key_g = |u: usize| -> (i16, i16) {
        let t = pub_s.actors[u].tile as usize;
        (pub_s.map.pos_x[t], pub_s.map.pos_y[t])
    };
    ally_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));
    foe_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));

    let rem_slots = MAX_NN_ACTORS.saturating_sub(if has_root { 1 } else { 0 });
    let mut take_foe = foe_pool.len().min(24usize);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            take_foe += (foe_pool.len() - take_foe).min(leftover);
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut slot_cnt = 0usize;
    if has_root {
        if eff_root < MAX_ACTORS {
            uid_to_slot[eff_root] = 0;
        }
        slot_cnt = 1;
    }
    for &(uid, _, _) in ally_pool.iter().take(take_ally) {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot_cnt as i16;
        }
        slot_cnt += 1;
    }
    for &(uid, _, _) in foe_pool.iter().take(take_foe) {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot_cnt as i16;
        }
        slot_cnt += 1;
    }

    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    for t in 0..pub_s.map.n_tiles {
        if pub_s.corpse_tile[t] != 0 {
            let mut adj_any = if pub_s.occ_actor[t] >= 0 { 1i32 } else { 0i32 };
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[t][dir];
                if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 {
                    adj_any += 1;
                }
            }
            let val = adj_any * 120 + (pub_s.corpse_max_hp[t] as i32) + (pub_s.corpse_armor[t] as i32) / 2;
            vis_corpses.push((t as i16, val));
        }
    }
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    let mut tok_len = slot_cnt;
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_len >= MAX_NN_ENTITIES {
            break;
        }
        corpse_slots.push((ct, tok_len as i16));
        tok_len += 1;
    }

    let eff_k = effective_max_cands(pub_s);
    let cands: Vec<CandidateAction> = if let Some(co) = cands_override {
        co.iter().copied().take(MAX_NN_CANDS).collect()
    } else if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        generate_candidates_rs(pub_s, eff_root, eff_k)
    };

    let n_valid = cands.len().min(MAX_NN_CANDS);
    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    fill_cand_feats_rs(
        pub_s,
        eff_root,
        &cands[..n_valid],
        &uid_to_slot,
        &corpse_slots,
        rx,
        ry,
        rl,
        &mut cand_feats,
    );
    (cands, cand_feats, n_valid)
}

/// Gen 88 (A6): Resolve the candidate's true `AttackProfile` for `[18..=19]` hit-chance / damage features.
/// Returns `None` for non-damage debuffs, buffs, and utility skills so they never inherit the primary weapon profile.
fn candidate_attack_profile_for_feats(a: &FlatActor, c: &CandidateAction) -> Option<AttackProfile> {
    match c.kind {
        ATTACK_PRIMARY_KIND | STEP_AND_ATTACK_KIND => Some(AttackProfile::primary_slot_of(a, c.slot_idx)),
        10 => AttackProfile::secondary_slot_of(a, c.dest_tile),
        11 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_decap = true;
            Some(p)
        }
        13 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = true;
            p.is_aimed = true;
            p.hit_bonus += 10;
            if let Some(sl) = a.find_skill_slot(SSID_AIMED_SHOT) {
                if sl.dmg_mult_pct > 0 {
                    p.dmg_mult = (sl.dmg_mult_pct as f32) * 0.01;
                }
            } else {
                p.dmg_mult = 1.10;
            }
            Some(p)
        }
        17 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = true;
            p.is_knee_arrow = true;
            p.hit_bonus = -10;
            p.dist_pen = -4;
            p.dmg_mult = 1.0;
            Some(p)
        }
        42 => Some(puncture_profile(a)),
        VAMPIRE_BITE_KIND => Some(AttackProfile::vampire_bite_of(a)),
        7 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_disarm = true;
            p.hit_bonus = if (a.perks & PERK_MAST_CLEAVER) != 0 { -10 } else { -20 };
            Some(p)
        }
        8 => {
            let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
            let is_stomp = if c.slot_idx >= 0 && (c.slot_idx as usize) < n_sl {
                a.skill_slots[c.slot_idx as usize].ssid == SSID_PALE_HEAVY_STOMP
            } else {
                !a.has_skill_slot(SSID_STUN) && a.has_skill_slot(SSID_PALE_HEAVY_STOMP)
            };
            if is_stomp {
                return Some(AttackProfile::pale_heavy_stomp_of(a, c.slot_idx));
            }
            let mut p = AttackProfile::primary_of(a);
            p.is_stun = true;
            p.dmg_mult = 0.50;
            if c.slot_idx >= 0 && (c.slot_idx as usize) < n_sl {
                let si = c.slot_idx as usize;
                let (ap, fat) = a.slot_ap_fat_by_idx(si);
                p.ap_cost = ap;
                p.fat_cost = fat;
                p.fat_is_final = true;
            }
            Some(p)
        }
        9 => {
            let mut p = AttackProfile::primary_of(a);
            let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
            if c.slot_idx >= 0 && (c.slot_idx as usize) < n_sl {
                let si = c.slot_idx as usize;
                match a.skill_slots[si].ssid {
                    SSID_PUMMEL => p.is_pummel = true,
                    SSID_REPEL => p.is_repel = true,
                    _ => p.is_knockback = true,
                }
                let (ap, fat) = a.slot_ap_fat_by_idx(si);
                p.ap_cost = ap;
                p.fat_cost = fat;
                p.fat_is_final = true;
            } else if (a.skills & SK_PUMMEL) != 0 {
                p.is_pummel = true;
            } else if (a.skills & SK_REPEL) != 0 {
                p.is_repel = true;
            } else {
                p.is_knockback = true;
            }
            Some(p)
        }
        32 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_shield_bash = true;
            p.hit_bonus = 25;
            Some(p)
        }
        37 => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.is_hook = true;
            Some(p)
        }
        AOE_SWING_KIND | AOE_SPLIT_KIND | AOE_REAP_THRESH_KIND | AOE_THRESH_KIND => {
            let aoe_ssid = match c.kind {
                AOE_SPLIT_KIND => SSID_AOE_SPLIT,
                AOE_REAP_THRESH_KIND => SSID_AOE_REAP,
                AOE_THRESH_KIND => SSID_AOE_THRESH,
                _ => SSID_AOE_SWEEP,
            };
            let (aoe_ap, fc) = if c.slot_idx >= 0 && (c.slot_idx as usize) < (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                a.slot_ap_fat_by_idx(c.slot_idx as usize)
            } else {
                a.slot_ap_fat(aoe_ssid, 6, 28)
            };
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.is_aoe = true;
            p.ap_cost = aoe_ap;
            p.fat_cost = fc;
            p.fat_is_final = true;
            p.min_r = 1;
            p.max_r = 2;
            p.hit_bonus -= 15;
            if let Some((_, dm)) = a.find_skill_slot_with_meta(aoe_ssid) {
                p.dmg_meta = dm;
                p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
            }
            Some(p)
        }
        FIRE_HANDGONNE_KIND => {
            let (hg_ap, fc) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = true;
            p.is_aoe = true;
            p.is_handgonne = true;
            p.ap_cost = hg_ap;
            p.fat_cost = fc;
            p.fat_is_final = true;
            p.min_r = 2;
            p.max_r = 3;
            p.hit_bonus += 10;
            p.dist_pen = -10;
            if let Some((_, dm)) = a.find_skill_slot_with_meta(SSID_FIRE_HANDGONNE) {
                p.dmg_meta = dm;
                p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
            }
            Some(p)
        }
        JUGGERNAUT_CHARGE_KIND => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.min_r = 1;
            p.max_r = 1;
            p.dmg_mult *= 1.5;
            Some(p)
        }
        NETHER_STEP_KIND => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.min_r = 1;
            p.max_r = 1;
            p.nether_step = true;
            Some(p)
        }
        GHOST_TOUCH_KIND => {
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.min_r = 1;
            p.max_r = 1;
            p.ghost_touch = true;
            p.dir_mult = 1.0;
            p.arm_mult = 0.0;
            Some(p)
        }
        PALE_CORPSE_SHOT_KIND => Some(AttackProfile::corpse_shot(a)),
        PALE_SOUL_STRIKE_KIND => {
            let (ss_ap, ss_fat) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
            let (ss_rmin, ss_rmax) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.is_soul_strike = true;
            p.ap_cost = ss_ap;
            p.fat_cost = ss_fat;
            p.fat_is_final = true;
            p.min_r = ss_rmin;
            p.max_r = ss_rmax;
            Some(p)
        }
        DEVASTATING_SWEEP_KIND => {
            let (sw_ap, sw_fat) = a.slot_ap_fat(SSID_DEVASTATING_SWEEP, 6, 35);
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.is_aoe = true;
            p.is_devastating = true;
            p.sec_flags |= SEC_FL_DEVASTATING_BLOW;
            p.ap_cost = sw_ap;
            p.fat_cost = sw_fat;
            p.fat_is_final = true;
            p.min_r = 1;
            p.max_r = 1;
            p.dmg_mult = 1.40;
            p.dir_mult = (p.dir_mult + 0.30).min(1.0);
            if let Some((sl, dm)) = a.find_skill_slot_with_meta(SSID_DEVASTATING_SWEEP) {
                if sl.dmg_mult_pct > 0 {
                    p.dmg_mult = (sl.dmg_mult_pct as f32) * 0.01;
                }
                p.hit_bonus += sl.hit_bonus as i32;
                p.dmg_meta = dm;
                p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
            }
            Some(p)
        }
        PALE_ARROW_RAIN_KIND => {
            let (ar_ap, fc) = a.slot_ap_fat(SSID_PALE_ARROW_RAIN, 5, 25);
            let (ar_rmin, ar_rmax) = a.slot_range(SSID_PALE_ARROW_RAIN, 2, 7);
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = true;
            p.is_aoe = true;
            p.ap_cost = ar_ap;
            p.fat_cost = fc;
            p.fat_is_final = true;
            p.min_r = ar_rmin;
            p.max_r = ar_rmax;
            p.dmg_mult *= 0.65;
            Some(p)
        }
        MON_CRUSADER_KIND if matches!(c.dest_tile, CRUS_SUB_HOLY_SMITE | CRUS_SUB_MERCY) => {
            let (sub_ssid, def_ap, def_fat, def_rmin, def_rmax) = if c.dest_tile == CRUS_SUB_HOLY_SMITE {
                (SSID_CRUS_HOLY_SMITE, 6, 20, 1, 2)
            } else {
                (SSID_CRUS_MERCY, 4, 15, 1, 1)
            };
            let (ap_c, fat_c) = a.slot_ap_fat(sub_ssid, def_ap, def_fat);
            let (rmin, rmax) = a.slot_range(sub_ssid, def_rmin, def_rmax);
            let mut p = AttackProfile::primary_of(a);
            p.is_ranged = false;
            p.ap_cost = ap_c;
            p.fat_cost = fat_c;
            p.fat_is_final = true;
            p.min_r = rmin;
            p.max_r = rmax.max(1);
            p.dmg_mult = 1.25;
            Some(p)
        }
        _ => None,
    }
}

#[inline]
fn is_relocating_cand_kind(kind: u8) -> bool {
    matches!(
        kind,
        14 | 15
            | 16
            | 19
            | JUGGERNAUT_CHARGE_KIND
            | 46
            | 47
            | 48
            | NETHER_STEP_KIND
            | STEP_AND_ATTACK_KIND
            | 55
            | MOVE_OCCUPY_CORPSE_KIND
            | PASSING_STEP_KIND
            | LINE_BREAKER_KIND
            | SM_TACKLE_KIND
            | UC_BLOOD_FLIGHT_KIND
    )
}

#[inline]
fn actor_has_corpse_raiser_skill(o: &FlatActor) -> bool {
    (o.skills & (SK_RAISE_UNDEAD | SK_POSSESS)) != 0
        || (o.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0
        || o.has_skill_slot(SSID_UC_RAISE_DEAD)
        || o.has_skill_slot(SSID_UC_INFECT_CORPSE)
        || o.has_skill_slot(SSID_CORPSE_EXPLOSION)
        || o.has_skill_slot(SSID_PALE_CORPSE_SHOT)
}

#[inline]
fn cand_skill_fat_cost_est(root_a: &FlatActor, c: CandidateAction) -> i16 {
    if c.kind == 1 || c.kind == HOLD_PASS_KIND || c.kind == 0 {
        return 0;
    }
    if c.slot_idx >= 0 {
        let (_, sf) = root_a.slot_ap_fat_by_idx(c.slot_idx as usize);
        return sf.max(0);
    }
    if c.slot_idx == SLOT_IDX_BAG {
        return match c.kind {
            6 => root_a.bag_net_ap_fat().2,
            7 => root_a.bag_disarm_ap_fat().2,
            THROW_BOMB_KIND => {
                let (bit, ssid) = match c.target_uid {
                    0 => (BOMB_FIRE, SSID_BOMB_FIRE),
                    1 => (BOMB_DAZE, SSID_BOMB_DAZE),
                    2 => (BOMB_SMOKE, SSID_BOMB_SMOKE),
                    3 => (BOMB_ACID, SSID_BOMB_ACID),
                    4 => (BOMB_HOLY, SSID_BOMB_HOLY),
                    _ => (BOMB_GRAVE_CHILL, SSID_BOMB_GRAVE_CHILL),
                };
                root_a.bag_bomb_ap_fat(c.target_uid, bit, ssid).2
            }
            _ => 15,
        };
    }
    if let Some(p) = candidate_attack_profile_for_feats(root_a, &c) {
        return if p.fat_is_final {
            p.fat_cost.max(0)
        } else {
            root_a.active_skill_fat_cost(p.fat_cost).max(0)
        };
    }
    match c.kind {
        5 | 47 => root_a.slot_ap_fat(SSID_SHIELDWALL, 4, 20).1,
        14 => root_a.slot_ap_fat(SSID_ROTATION, 3, 25).1,
        19 => root_a.slot_ap_fat(SSID_FOOTWORK, 3, 20).1,
        35 => root_a.slot_ap_fat(SSID_SPEARWALL, 4, 30).1,
        RELOAD_KIND => root_a.slot_ap_fat(SSID_RELOAD, 4, 20).1,
        _ => 0,
    }
}

/// Shared bit-for-bit identical 36-dim candidate feature encoder used by both full graph and fast meta extraction.
#[allow(clippy::too_many_arguments)]
fn fill_cand_feats_rs(
    pub_s: &FlatBattleState,
    eff_root: usize,
    cands: &[CandidateAction],
    uid_to_slot: &[i16; MAX_ACTORS],
    corpse_slots: &[(i16, i16)],
    rx: f32,
    ry: f32,
    rl: f32,
    cand_feats: &mut [f32],
) {
    let root_a = &pub_s.actors[eff_root.min(pub_s.n_actors.saturating_sub(1))];
    let mut rg_opt: Option<ReachGrid> = None;
    let mut has_foe_raiser = false;
    let mut has_ally_raiser = false;
    let mut vis_foes = [0usize; MAX_ACTORS];
    let mut n_vis_foes = 0usize;
    for oi in 0..pub_s.n_actors.min(MAX_ACTORS) {
        let o = &pub_s.actors[oi];
        if !o.alive() || o.non_combatant() || o.tile < 0 {
            continue;
        }
        if o.side != root_a.side {
            vis_foes[n_vis_foes] = oi;
            n_vis_foes += 1;
            if actor_has_corpse_raiser_skill(o) {
                has_foe_raiser = true;
            }
        } else if actor_has_corpse_raiser_skill(o) {
            has_ally_raiser = true;
        }
    }
    let sync_wait_ok = if cands.iter().any(|c| c.kind == 1) {
        can_zero_risk_surround_wait_rs(pub_s, eff_root, root_a.tile, root_a.ap, &vis_foes[..n_vis_foes])
    } else {
        false
    };
    let cur_haz = actor_tile_hazard_norm(root_a, pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, root_a.tile);

    for (ci, c) in cands.iter().enumerate() {
        let base = ci * F_CAND;
        let bucket = match c.kind {
            0 => 0,
            1 | HOLD_PASS_KIND => 1,
            2 | RELOAD_KIND => 2,
            3 | 4 | HOLD_STEADY_KIND | SM_STANCE_KIND | COMPANY_ORDER_KIND
            | UC_CONSUME_LIFE_KIND | UC_FUNERAL_SHROUDS_KIND => 3,
            TACTICAL_BUFF_KIND => if c.dest_tile == BUFF_SUB_TAUNT { 6 } else { 3 },
            5 | 14 | 15 | 16 | 18 | 19 | 35 | 43 | 46 | 47 | 48 | 55 | 56
            | PASSING_STEP_KIND | BGP_FEINT_KIND | DYNAMIC_DUO_SHUFFLE_KIND | DYNAMIC_DUO_SELECT_KIND
            | UC_BLOOD_FLIGHT_KIND => 4,
            6 | 17 | 34 | 45 | BREAK_FREE_KIND | OFFICER_CMD_KIND | ALLY_RESCUE_KIND
            | THROW_BOMB_KIND | UNLEASH_PET_KIND | RF_NET_PULL_KIND | RALLY_KIND
            | UC_INFECT_CORPSE_KIND | UC_RAISE_DEAD_KIND | UC_SUMMON_MINION_KIND => 5,
            7 | 8 | 9 | 32 | 33 | HOOK_SHIELD_KIND | LINE_BREAKER_KIND | SM_TACKLE_KIND
            | GRANT_NIGHT_VISION_KIND | PALE_SOUL_CHAIN_KIND | RF_SANGUINE_CURSE_KIND | RF_WAIL_KIND | MON_SCHRAT_SMALL_ROOT_KIND
            | UC_NECROSAVANT_BITE_KIND | UC_WAVE_OF_TERROR_KIND => 6,
            10 | 11 | 12 | 13 | 24 | 25 | 26 | 38 | 39 | 40 | 41 | 42 | 44 | 53 | 54
            | PALE_CORPSE_SHOT_KIND | PALE_SOUL_STRIKE_KIND | PALE_SOUL_BIND_KIND | DEVASTATING_SWEEP_KIND | VAMPIRE_BITE_KIND
            | PALE_ARROW_RAIN_KIND | AOE_THRESH_KIND => 7,
            MON_CRUSADER_KIND => if c.dest_tile == CRUS_SUB_CLEANSE { 5 } else { 7 },
            20 => 8,
            21 => 9,
            22 => 10,
            23 => 11,
            _ => 6,
        };
        cand_feats[base + bucket] = 1.0;
        cand_feats[base + 12] = 1.0;

        let is_subtype_dest = (c.kind == 10 && c.dest_tile >= 0)
            || (c.kind == 45 && c.dest_tile < 0)
            || matches!(c.kind, 65 | 66 | 67 | 68 | 69 | 79);
        let is_subtype_target = matches!(c.kind, 24 | 70 | 77);

        let mut tgt_slot: i16 = -1;
        let mut is_corpse_tgt: f32 = 0.0;
        let mut geom_tile: i16 = if is_subtype_dest { -1 } else { c.dest_tile };

        if !is_subtype_target && c.target_uid >= 0 && (c.target_uid as usize) < pub_s.n_actors && root_a.tile >= 0 {
            let tu = c.target_uid as usize;
            let ta = &pub_s.actors[tu];
            if ta.alive() && ta.tile >= 0 {
                let d = pub_s.map.tile_dist(root_a.tile, ta.tile);
                cand_feats[base + 13] = 1.0;
                cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                if ta.side != root_a.side {
                    if let Some(atk_p) = candidate_attack_profile_for_feats(root_a, c) {
                        let hc = calc_hitchance(pub_s, eff_root, tu, &atk_p) as f32 * 0.01;
                        let (ehp, earm) = expected_damage_against(pub_s, eff_root, tu, &atk_p);
                        cand_feats[base + 18] = hc.clamp(0.0, 1.0);
                        cand_feats[base + 19] = ((ehp + earm * 0.3) / (ta.hp.max(1) as f32)).clamp(0.0, 2.0);
                    } else if matches!(
                        c.kind,
                        6 | 33 | 34 | RF_NET_PULL_KIND | RF_SANGUINE_CURSE_KIND | RF_WAIL_KIND | MON_SCHRAT_SMALL_ROOT_KIND
                    ) || (c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_TAUNT)
                    {
                        cand_feats[base + 18] = 1.0;
                        cand_feats[base + 19] = 0.0;
                    }
                }
                if tu < MAX_ACTORS && uid_to_slot[tu] >= 0 {
                    tgt_slot = uid_to_slot[tu];
                }
                if geom_tile < 0 || geom_tile == root_a.tile {
                    geom_tile = ta.tile;
                }
            }
        } else if is_subtype_target
            && !is_subtype_dest
            && c.dest_tile >= 0
            && (c.dest_tile as usize) < pub_s.map.n_tiles
            && root_a.tile >= 0
        {
            let occ = pub_s.occ_actor[c.dest_tile as usize];
            if occ >= 0 && (occ as usize) < pub_s.n_actors {
                let ou = occ as usize;
                let ta = &pub_s.actors[ou];
                if ta.alive() && ta.side != root_a.side && ta.tile >= 0 {
                    let d = pub_s.map.tile_dist(root_a.tile, ta.tile);
                    cand_feats[base + 13] = 1.0;
                    cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                    cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                    cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                    cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                    cand_feats[base + 18] = 1.0;
                    if ou < MAX_ACTORS && uid_to_slot[ou] >= 0 {
                        tgt_slot = uid_to_slot[ou];
                    }
                }
            }
        }
        if !is_subtype_dest && c.dest_tile >= 0 && (c.dest_tile as usize) < pub_s.map.n_tiles {
            let dtu = c.dest_tile as usize;
            cand_feats[base + 20] = ((pub_s.map.levels[dtu] as f32 - rl) / 3.0).clamp(-1.5, 1.5);
            cand_feats[base + 21] = ((zoc_count_at(pub_s, c.dest_tile, root_a.side) as f32) / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 22] = if pub_s.corpse_tile[dtu] != 0 {
                ((pub_s.corpse_max_hp[dtu] as f32) / 200.0).clamp(0.2, 2.0)
            } else {
                0.0
            };
            if tgt_slot < 0 && (c.kind == 25 || c.kind == 26 || c.kind == MOVE_OCCUPY_CORPSE_KIND || c.kind == PALE_SOUL_BIND_KIND) {
                for &(ct, sl) in corpse_slots {
                    if ct == c.dest_tile {
                        tgt_slot = sl;
                        is_corpse_tgt = 1.0;
                        break;
                    }
                }
            }
        }
        if geom_tile < 0 && root_a.tile >= 0 {
            geom_tile = root_a.tile;
        }
        cand_feats[base + 23] = if c.kind <= 56 {
            (c.kind as f32) / 56.0
        } else {
            (1.0 + ((c.kind - 56) as f32) / 64.0).clamp(0.0, 2.0)
        };
        cand_feats[base + 24] = if tgt_slot >= 0 { (tgt_slot as f32) / 64.0 } else { 0.0 };
        cand_feats[base + 25] = if tgt_slot >= 0 { 1.0 } else { 0.0 };
        if geom_tile >= 0 && (geom_tile as usize) < pub_s.map.n_tiles {
            let gtu = geom_tile as usize;
            let gx = pub_s.map.pos_x[gtu] as f32;
            let gy = pub_s.map.pos_y[gtu] as f32;
            cand_feats[base + 26] = ((gx - rx) / 15.0).clamp(-1.5, 1.5);
            cand_feats[base + 27] = ((gy - ry) / 15.0).clamp(-1.5, 1.5);
            let mut adj_allies = 0i32;
            let mut adj_foes = 0i32;
            let mut free_nbs = 0i32;
            if pub_s.occ_actor[gtu] >= 0 {
                let ou = pub_s.occ_actor[gtu] as usize;
                if pub_s.actors[ou].alive() && pub_s.actors[ou].side != root_a.side {
                    adj_foes += 1;
                }
            }
            for dir in 0..6 {
                let nb = pub_s.map.neighbors[gtu][dir];
                if nb < 0 {
                    continue;
                }
                let nbu = nb as usize;
                if pub_s.occ_actor[nbu] >= 0 {
                    let ou = pub_s.occ_actor[nbu] as usize;
                    if pub_s.actors[ou].alive() {
                        if pub_s.actors[ou].side == root_a.side {
                            if ou != eff_root {
                                adj_allies += 1;
                            }
                        } else {
                            adj_foes += 1;
                        }
                    }
                } else if pub_s.map.static_blocked[nbu] == 0 {
                    free_nbs += 1;
                }
            }
            cand_feats[base + 28] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
            cand_feats[base + 29] = (adj_foes as f32 / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 30] = (free_nbs as f32 / 6.0).clamp(0.0, 1.0);
        }
        cand_feats[base + 31] = is_corpse_tgt;

        // Gen 90 Block 2: cols 32..36 (post-fat headroom, hazard delta, AoE clean/FF, row2/corpse/sync-wait)
        let reloc = is_relocating_cand_kind(c.kind)
            && !is_subtype_dest
            && c.dest_tile >= 0
            && (c.dest_tile as usize) < pub_s.map.n_tiles;
        let post_tile = if reloc { c.dest_tile } else { root_a.tile };
        let move_fat = if reloc && post_tile != root_a.tile {
            let rg = rg_opt.get_or_insert_with(|| compute_reachable(pub_s, eff_root, root_a.ap));
            let bf = rg.best_fat[post_tile as usize];
            if bf < 999 { bf } else { 0 }
        } else {
            0
        };
        cand_feats[base + 32] = if !root_a.uses_fatigue() && !root_a.is_uc_deathless() {
            1.25
        } else {
            let post_fat = if c.kind == 2 {
                root_a.fat / 2
            } else {
                root_a.fat + move_fat + cand_skill_fat_cost_est(root_a, *c)
            };
            (((root_a.fat_max as i32 - post_fat as i32) as f32) / 60.0).clamp(-0.5, 1.5)
        };
        cand_feats[base + 33] = if post_tile == root_a.tile || post_tile < 0 || root_a.tile < 0 {
            0.0
        } else {
            let dst_haz = actor_tile_hazard_norm(root_a, pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, post_tile);
            (cur_haz - dst_haz).clamp(-1.5, 1.5)
        };
        let mut aoe_tiles = [-1i16; 9];
        let mut n_aoe = 0usize;
        let mut aoe_exempt_ff = false;
        let aim_t = if !is_subtype_dest && c.dest_tile >= 0 {
            c.dest_tile
        } else if !is_subtype_target && c.target_uid >= 0 && (c.target_uid as usize) < pub_s.n_actors {
            pub_s.actors[c.target_uid as usize].tile
        } else {
            -1
        };
        match c.kind {
            38 | DEVASTATING_SWEEP_KIND if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_swing_tiles(&pub_s.map, root_a.tile, aim_t);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            39 if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_split_tiles(&pub_s.map, root_a.tile, aim_t);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            40 | AOE_THRESH_KIND if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_reap_or_thresh_tiles(&pub_s.map, root_a.tile, aim_t, c.kind == 40);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            41 if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = handgonne_cone_tiles(&pub_s.map, root_a.tile, aim_t, (root_a.effects & EFF_TAKE_AIM) != 0);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            THROW_BOMB_KIND if c.target_uid != BOMB_SUB_SMOKE && aim_t >= 0 => {
                aoe_tiles[0] = aim_t;
                n_aoe = 1;
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[aim_t as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            PALE_ARROW_RAIN_KIND | 26 if aim_t >= 0 => {
                aoe_tiles[0] = aim_t;
                n_aoe = 1;
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[aim_t as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            UC_WAVE_OF_TERROR_KIND | BANSHEE_WAIL_KIND | HORRIFIC_WAIL_KIND if root_a.tile >= 0 => {
                aoe_exempt_ff = c.kind == UC_WAVE_OF_TERROR_KIND && (root_a.uc_perks & UCPERK_ROT_RESTRAINT) != 0
                    || c.kind != UC_WAVE_OF_TERROR_KIND;
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[root_a.tile as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            _ => {}
        }
        if n_aoe > 0 {
            let mut clean_foe = 0i32;
            let mut ally_ff = 0i32;
            for &at_i in &aoe_tiles[..n_aoe] {
                if at_i >= 0 && (at_i as usize) < pub_s.map.n_tiles {
                    let occ = pub_s.occ_actor[at_i as usize];
                    if occ >= 0 && (occ as usize) < pub_s.n_actors {
                        let ou = occ as usize;
                        let oa = &pub_s.actors[ou];
                        if oa.alive() && !oa.non_combatant() {
                            if oa.side != root_a.side {
                                clean_foe += 1;
                            } else if ou != eff_root && !aoe_exempt_ff {
                                ally_ff += 1;
                            }
                        }
                    }
                }
            }
            cand_feats[base + 34] = (((clean_foe as f32) / 4.0) - (ally_ff as f32) * 0.75).clamp(-1.5, 1.5);
        }
        let mut v35 = 0.0f32;
        if reloc && post_tile != root_a.tile {
            let ptu = post_tile as usize;
            if (pub_s.corpse_tile[ptu] & CORPSE_PRESENT) != 0 {
                if has_foe_raiser {
                    v35 += 1.0;
                } else if has_ally_raiser {
                    v35 -= 0.5;
                }
            }
            if (root_a.is_ranged() || (root_a.flags2 & FL2_HAS_FIREARM) != 0)
                && zoc_count_at(pub_s, post_tile, root_a.side) == 0
            {
                let base_r = root_a.pri_max_r.max(if (root_a.flags2 & FL2_HAS_FIREARM) != 0 { 3 } else { 4 }) as i32;
                let rmax = base_r + (pub_s.map.levels[ptu].max(0) as i32);
                let has_clear_foe = vis_foes[..n_vis_foes].iter().any(|&fi| {
                    let ft = pub_s.actors[fi].tile;
                    let d = pub_s.map.tile_dist(post_tile, ft);
                    (1..=rmax).contains(&d)
                        && has_los(&pub_s.map, post_tile, ft)
                        && find_ranged_cover_blocker_from(pub_s, eff_root, post_tile, fi).is_none()
                });
                let has_adj_eng = (0..6).any(|dir| {
                    let nb = pub_s.map.neighbors[ptu][dir];
                    if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 {
                        let au = pub_s.occ_actor[nb as usize] as usize;
                        au != eff_root
                            && au < pub_s.n_actors
                            && pub_s.actors[au].alive()
                            && !pub_s.actors[au].non_combatant()
                            && pub_s.actors[au].side == root_a.side
                            && zoc_count_at(pub_s, pub_s.actors[au].tile, root_a.side) > 0
                    } else {
                        false
                    }
                });
                if has_clear_foe && has_adj_eng {
                    v35 += 1.0;
                }
            }
        }
        if c.kind == 1 && sync_wait_ok {
            v35 += 0.75;
        }
        if c.slot_idx == SLOT_IDX_BAG || c.kind == 26 || c.kind == UC_INFECT_CORPSE_KIND {
            v35 += 0.5;
        }
        cand_feats[base + 35] = v35.clamp(-1.0, 1.5);
    }
}

/// Zero-copy `PublicBoardView` mirror of `fill_cand_feats_rs` (bit-for-bit identical!).
#[allow(clippy::too_many_arguments)]
fn fill_cand_feats_view(
    view: &PublicBoardView<'_>,
    eff_root: usize,
    cands: &[CandidateAction],
    uid_to_slot: &[i16; MAX_ACTORS],
    corpse_slots: &[(i16, i16)],
    rx: f32,
    ry: f32,
    rl: f32,
    cand_feats: &mut [f32],
) {
    let raw = view.raw;
    let stripped_dummy = FlatActor {
        uid: eff_root as u16,
        side: 1,
        flags: FL_NON_COMBATANT,
        ..FlatActor::default()
    };
    let root_idx = eff_root.min(raw.n_actors.saturating_sub(1));
    let root_a: &FlatActor = if view.is_stripped_enemy(root_idx) {
        &stripped_dummy
    } else {
        &raw.actors[root_idx]
    };
    let mut combat_state: Option<Cow<'_, FlatBattleState>> = None;
    let mut rg_opt: Option<ReachGrid> = None;
    let mut has_foe_raiser = false;
    let mut has_ally_raiser = false;
    let mut vis_foes = [0usize; MAX_ACTORS];
    let mut n_vis_foes = 0usize;
    for oi in 0..raw.n_actors.min(MAX_ACTORS) {
        if !view.is_actor_visible(oi) {
            continue;
        }
        let o = &raw.actors[oi];
        if o.tile < 0 {
            continue;
        }
        if o.side != root_a.side {
            vis_foes[n_vis_foes] = oi;
            n_vis_foes += 1;
            if actor_has_corpse_raiser_skill(o) {
                has_foe_raiser = true;
            }
        } else if actor_has_corpse_raiser_skill(o) {
            has_ally_raiser = true;
        }
    }
    let sync_wait_ok = if cands.iter().any(|c| c.kind == 1) {
        let cands_state = view.as_public_state_for_cands();
        can_zero_risk_surround_wait_rs(cands_state.as_ref(), eff_root, root_a.tile, root_a.ap, &vis_foes[..n_vis_foes])
    } else {
        false
    };
    let cur_haz = actor_tile_hazard_norm(root_a, raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, root_a.tile);

    for (ci, c) in cands.iter().enumerate() {
        let base = ci * F_CAND;
        let bucket = match c.kind {
            0 => 0,
            1 | HOLD_PASS_KIND => 1,
            2 | RELOAD_KIND => 2,
            3 | 4 | HOLD_STEADY_KIND | SM_STANCE_KIND | COMPANY_ORDER_KIND
            | UC_CONSUME_LIFE_KIND | UC_FUNERAL_SHROUDS_KIND => 3,
            TACTICAL_BUFF_KIND => if c.dest_tile == BUFF_SUB_TAUNT { 6 } else { 3 },
            5 | 14 | 15 | 16 | 18 | 19 | 35 | 43 | 46 | 47 | 48 | 55 | 56
            | PASSING_STEP_KIND | BGP_FEINT_KIND | DYNAMIC_DUO_SHUFFLE_KIND | DYNAMIC_DUO_SELECT_KIND
            | UC_BLOOD_FLIGHT_KIND => 4,
            6 | 17 | 34 | 45 | BREAK_FREE_KIND | OFFICER_CMD_KIND | ALLY_RESCUE_KIND
            | THROW_BOMB_KIND | UNLEASH_PET_KIND | RF_NET_PULL_KIND | RALLY_KIND
            | UC_INFECT_CORPSE_KIND | UC_RAISE_DEAD_KIND | UC_SUMMON_MINION_KIND => 5,
            7 | 8 | 9 | 32 | 33 | HOOK_SHIELD_KIND | LINE_BREAKER_KIND | SM_TACKLE_KIND
            | GRANT_NIGHT_VISION_KIND | PALE_SOUL_CHAIN_KIND | RF_SANGUINE_CURSE_KIND | RF_WAIL_KIND | MON_SCHRAT_SMALL_ROOT_KIND
            | UC_NECROSAVANT_BITE_KIND | UC_WAVE_OF_TERROR_KIND => 6,
            10 | 11 | 12 | 13 | 24 | 25 | 26 | 38 | 39 | 40 | 41 | 42 | 44 | 53 | 54
            | PALE_CORPSE_SHOT_KIND | PALE_SOUL_STRIKE_KIND | PALE_SOUL_BIND_KIND | DEVASTATING_SWEEP_KIND | VAMPIRE_BITE_KIND
            | PALE_ARROW_RAIN_KIND | AOE_THRESH_KIND => 7,
            MON_CRUSADER_KIND => if c.dest_tile == CRUS_SUB_CLEANSE { 5 } else { 7 },
            20 => 8,
            21 => 9,
            22 => 10,
            23 => 11,
            _ => 6,
        };
        cand_feats[base + bucket] = 1.0;
        cand_feats[base + 12] = 1.0;

        let is_subtype_dest = (c.kind == 10 && c.dest_tile >= 0)
            || (c.kind == 45 && c.dest_tile < 0)
            || matches!(c.kind, 65 | 66 | 67 | 68 | 69 | 79);
        let is_subtype_target = matches!(c.kind, 24 | 70 | 77);

        let mut tgt_slot: i16 = -1;
        let mut is_corpse_tgt: f32 = 0.0;
        let mut geom_tile: i16 = if is_subtype_dest { -1 } else { c.dest_tile };

        if !is_subtype_target && c.target_uid >= 0 && (c.target_uid as usize) < raw.n_actors && root_a.tile >= 0 {
            let tu = c.target_uid as usize;
            let ta = &raw.actors[tu];
            if view.is_alive_public(tu) && ta.tile >= 0 {
                let d = raw.map.tile_dist(root_a.tile, ta.tile);
                cand_feats[base + 13] = 1.0;
                cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                if ta.side != root_a.side {
                    if let Some(atk_p) = candidate_attack_profile_for_feats(root_a, c) {
                        let cs = combat_state.get_or_insert_with(|| view.as_public_state_for_combat());
                        let hc = calc_hitchance(cs.as_ref(), eff_root, tu, &atk_p) as f32 * 0.01;
                        let (ehp, earm) = expected_damage_against(cs.as_ref(), eff_root, tu, &atk_p);
                        cand_feats[base + 18] = hc.clamp(0.0, 1.0);
                        cand_feats[base + 19] = ((ehp + earm * 0.3) / (ta.hp.max(1) as f32)).clamp(0.0, 2.0);
                    } else if matches!(
                        c.kind,
                        6 | 33 | 34 | RF_NET_PULL_KIND | RF_SANGUINE_CURSE_KIND | RF_WAIL_KIND | MON_SCHRAT_SMALL_ROOT_KIND
                    ) || (c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_TAUNT)
                    {
                        cand_feats[base + 18] = 1.0;
                        cand_feats[base + 19] = 0.0;
                    }
                }
                if tu < MAX_ACTORS && uid_to_slot[tu] >= 0 {
                    tgt_slot = uid_to_slot[tu];
                }
                if geom_tile < 0 || geom_tile == root_a.tile {
                    geom_tile = ta.tile;
                }
            }
        } else if is_subtype_target
            && !is_subtype_dest
            && c.dest_tile >= 0
            && (c.dest_tile as usize) < raw.map.n_tiles
            && root_a.tile >= 0
        {
            let occ = view.occ_actor_at(c.dest_tile as usize);
            if occ >= 0 && (occ as usize) < raw.n_actors {
                let ou = occ as usize;
                let ta = &raw.actors[ou];
                if view.is_alive_public(ou) && ta.side != root_a.side && ta.tile >= 0 {
                    let d = raw.map.tile_dist(root_a.tile, ta.tile);
                    cand_feats[base + 13] = 1.0;
                    cand_feats[base + 14] = ta.hp_pct().clamp(0.0, 2.0);
                    cand_feats[base + 15] = ((ta.body_arm + ta.head_arm) as f32 / 500.0).clamp(0.0, 1.5);
                    cand_feats[base + 16] = (enemy_threat_score(ta) / 100.0).clamp(0.0, 1.5);
                    cand_feats[base + 17] = (d as f32 / 10.0).clamp(0.0, 1.5);
                    cand_feats[base + 18] = 1.0;
                    if ou < MAX_ACTORS && uid_to_slot[ou] >= 0 {
                        tgt_slot = uid_to_slot[ou];
                    }
                }
            }
        }
        if !is_subtype_dest && c.dest_tile >= 0 && (c.dest_tile as usize) < raw.map.n_tiles {
            let dtu = c.dest_tile as usize;
            cand_feats[base + 20] = ((raw.map.levels[dtu] as f32 - rl) / 3.0).clamp(-1.5, 1.5);
            cand_feats[base + 21] = ((view.zoc_count_at(c.dest_tile, root_a.side) as f32) / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 22] = if view.corpse_tile_at(dtu) != 0 {
                ((raw.corpse_max_hp[dtu] as f32) / 200.0).clamp(0.2, 2.0)
            } else {
                0.0
            };
            if tgt_slot < 0 && (c.kind == 25 || c.kind == 26 || c.kind == MOVE_OCCUPY_CORPSE_KIND || c.kind == PALE_SOUL_BIND_KIND) {
                for &(ct, sl) in corpse_slots {
                    if ct == c.dest_tile {
                        tgt_slot = sl;
                        is_corpse_tgt = 1.0;
                        break;
                    }
                }
            }
        }
        if geom_tile < 0 && root_a.tile >= 0 {
            geom_tile = root_a.tile;
        }
        cand_feats[base + 23] = if c.kind <= 56 {
            (c.kind as f32) / 56.0
        } else {
            (1.0 + ((c.kind - 56) as f32) / 64.0).clamp(0.0, 2.0)
        };
        cand_feats[base + 24] = if tgt_slot >= 0 { (tgt_slot as f32) / 64.0 } else { 0.0 };
        cand_feats[base + 25] = if tgt_slot >= 0 { 1.0 } else { 0.0 };
        if geom_tile >= 0 && (geom_tile as usize) < raw.map.n_tiles {
            let gtu = geom_tile as usize;
            let gx = raw.map.pos_x[gtu] as f32;
            let gy = raw.map.pos_y[gtu] as f32;
            cand_feats[base + 26] = ((gx - rx) / 15.0).clamp(-1.5, 1.5);
            cand_feats[base + 27] = ((gy - ry) / 15.0).clamp(-1.5, 1.5);
            let mut adj_allies = 0i32;
            let mut adj_foes = 0i32;
            let mut free_nbs = 0i32;
            let occ_g = view.occ_actor_at(gtu);
            if occ_g >= 0 {
                let ou = occ_g as usize;
                if view.is_alive_public(ou) && raw.actors[ou].side != root_a.side {
                    adj_foes += 1;
                }
            }
            for dir in 0..6 {
                let nb = raw.map.neighbors[gtu][dir];
                if nb < 0 {
                    continue;
                }
                let nbu = nb as usize;
                let occ_n = view.occ_actor_at(nbu);
                if occ_n >= 0 {
                    let ou = occ_n as usize;
                    if view.is_alive_public(ou) {
                        if raw.actors[ou].side == root_a.side {
                            if ou != eff_root {
                                adj_allies += 1;
                            }
                        } else {
                            adj_foes += 1;
                        }
                    }
                } else if raw.map.static_blocked[nbu] == 0 {
                    free_nbs += 1;
                }
            }
            cand_feats[base + 28] = (adj_allies as f32 / 4.0).clamp(0.0, 1.5);
            cand_feats[base + 29] = (adj_foes as f32 / 4.0).clamp(0.0, 2.0);
            cand_feats[base + 30] = (free_nbs as f32 / 6.0).clamp(0.0, 1.0);
        }
        cand_feats[base + 31] = is_corpse_tgt;

        // Gen 90 Block 2: cols 32..36 (zero-copy `PublicBoardView` mirror, bit-exact with `fill_cand_feats_rs`!)
        let reloc = is_relocating_cand_kind(c.kind)
            && !is_subtype_dest
            && c.dest_tile >= 0
            && (c.dest_tile as usize) < raw.map.n_tiles;
        let post_tile = if reloc { c.dest_tile } else { root_a.tile };
        let move_fat = if reloc && post_tile != root_a.tile {
            let rg = rg_opt.get_or_insert_with(|| compute_reachable_view(view, eff_root, root_a.ap));
            let bf = rg.best_fat[post_tile as usize];
            if bf < 999 { bf } else { 0 }
        } else {
            0
        };
        cand_feats[base + 32] = if !root_a.uses_fatigue() && !root_a.is_uc_deathless() {
            1.25
        } else {
            let post_fat = if c.kind == 2 {
                root_a.fat / 2
            } else {
                root_a.fat + move_fat + cand_skill_fat_cost_est(root_a, *c)
            };
            (((root_a.fat_max as i32 - post_fat as i32) as f32) / 60.0).clamp(-0.5, 1.5)
        };
        cand_feats[base + 33] = if post_tile == root_a.tile || post_tile < 0 || root_a.tile < 0 {
            0.0
        } else {
            let dst_haz = actor_tile_hazard_norm(root_a, raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, post_tile);
            (cur_haz - dst_haz).clamp(-1.5, 1.5)
        };
        let mut aoe_tiles = [-1i16; 9];
        let mut n_aoe = 0usize;
        let mut aoe_exempt_ff = false;
        let aim_t = if !is_subtype_dest && c.dest_tile >= 0 {
            c.dest_tile
        } else if !is_subtype_target && c.target_uid >= 0 && (c.target_uid as usize) < raw.n_actors && view.is_alive_public(c.target_uid as usize) {
            raw.actors[c.target_uid as usize].tile
        } else {
            -1
        };
        match c.kind {
            38 | DEVASTATING_SWEEP_KIND if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_swing_tiles(&raw.map, root_a.tile, aim_t);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            39 if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_split_tiles(&raw.map, root_a.tile, aim_t);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            40 | AOE_THRESH_KIND if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = aoe_reap_or_thresh_tiles(&raw.map, root_a.tile, aim_t, c.kind == 40);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            41 if root_a.tile >= 0 && aim_t >= 0 => {
                let (ts, nt) = handgonne_cone_tiles(&raw.map, root_a.tile, aim_t, (root_a.effects & EFF_TAKE_AIM) != 0);
                for j in 0..nt { aoe_tiles[j] = ts[j]; }
                n_aoe = nt;
            }
            THROW_BOMB_KIND if c.target_uid != BOMB_SUB_SMOKE && aim_t >= 0 => {
                aoe_tiles[0] = aim_t;
                n_aoe = 1;
                for dir in 0..6 {
                    let nb = raw.map.neighbors[aim_t as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            PALE_ARROW_RAIN_KIND | 26 if aim_t >= 0 => {
                aoe_tiles[0] = aim_t;
                n_aoe = 1;
                for dir in 0..6 {
                    let nb = raw.map.neighbors[aim_t as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            UC_WAVE_OF_TERROR_KIND | BANSHEE_WAIL_KIND | HORRIFIC_WAIL_KIND if root_a.tile >= 0 => {
                aoe_exempt_ff = c.kind == UC_WAVE_OF_TERROR_KIND && (root_a.uc_perks & UCPERK_ROT_RESTRAINT) != 0
                    || c.kind != UC_WAVE_OF_TERROR_KIND;
                for dir in 0..6 {
                    let nb = raw.map.neighbors[root_a.tile as usize][dir];
                    if nb >= 0 { aoe_tiles[n_aoe] = nb; n_aoe += 1; }
                }
            }
            _ => {}
        }
        if n_aoe > 0 {
            let mut clean_foe = 0i32;
            let mut ally_ff = 0i32;
            for &at_i in &aoe_tiles[..n_aoe] {
                if at_i >= 0 && (at_i as usize) < raw.map.n_tiles {
                    let occ = view.occ_actor_at(at_i as usize);
                    if occ >= 0 {
                        let ou = occ as usize;
                        if view.is_actor_visible(ou) {
                            let oa = &raw.actors[ou];
                            if oa.side != root_a.side {
                                clean_foe += 1;
                            } else if ou != eff_root && !aoe_exempt_ff {
                                ally_ff += 1;
                            }
                        }
                    }
                }
            }
            cand_feats[base + 34] = (((clean_foe as f32) / 4.0) - (ally_ff as f32) * 0.75).clamp(-1.5, 1.5);
        }
        let mut v35 = 0.0f32;
        if reloc && post_tile != root_a.tile {
            let ptu = post_tile as usize;
            if (view.corpse_tile_at(ptu) & CORPSE_PRESENT) != 0 {
                if has_foe_raiser {
                    v35 += 1.0;
                } else if has_ally_raiser {
                    v35 -= 0.5;
                }
            }
            if (root_a.is_ranged() || (root_a.flags2 & FL2_HAS_FIREARM) != 0)
                && view.zoc_count_at(post_tile, root_a.side) == 0
            {
                let base_r = root_a.pri_max_r.max(if (root_a.flags2 & FL2_HAS_FIREARM) != 0 { 3 } else { 4 }) as i32;
                let rmax = base_r + (raw.map.levels[ptu].max(0) as i32);
                let has_clear_foe = vis_foes[..n_vis_foes].iter().any(|&fi| {
                    let ft = raw.actors[fi].tile;
                    let d = raw.map.tile_dist(post_tile, ft);
                    (1..=rmax).contains(&d)
                        && has_los(&raw.map, post_tile, ft)
                        && find_ranged_cover_blocker_from_view(view, eff_root, post_tile, fi).is_none()
                });
                let has_adj_eng = (0..6).any(|dir| {
                    let nb = raw.map.neighbors[ptu][dir];
                    if nb >= 0 {
                        let occ = view.occ_actor_at(nb as usize);
                        if occ >= 0 {
                            let au = occ as usize;
                            au != eff_root
                                && view.is_actor_visible(au)
                                && raw.actors[au].side == root_a.side
                                && view.zoc_count_at(raw.actors[au].tile, root_a.side) > 0
                        } else {
                            false
                        }
                    } else {
                        false
                    }
                });
                if has_clear_foe && has_adj_eng {
                    v35 += 1.0;
                }
            }
        }
        if c.kind == 1 && sync_wait_ok {
            v35 += 0.75;
        }
        if c.slot_idx == SLOT_IDX_BAG || c.kind == 26 || c.kind == UC_INFECT_CORPSE_KIND {
            v35 += 0.5;
        }
        cand_feats[base + 35] = v35.clamp(-1.0, 1.5);
    }
}

/// Zero-copy `PublicBoardView` mirror of `extract_public_cands_meta_from_public` (bit-for-bit identical!).
pub fn extract_public_cands_meta_view(
    view: &PublicBoardView<'_>,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> (Vec<CandidateAction>, Vec<f32>, usize) {
    let raw = view.raw;
    let mut eff_root = root_uid;
    if eff_root >= raw.n_actors || !view.is_alive_public(eff_root) || raw.actors[eff_root].tile < 0 {
        eff_root = 0;
        for i in 0..raw.n_actors {
            if view.is_actor_visible(i) && raw.actors[i].side == 0 {
                eff_root = i;
                break;
            }
        }
    }
    let r_tile = if eff_root < raw.n_actors && !view.is_stripped_enemy(eff_root) && raw.actors[eff_root].tile >= 0 {
        raw.actors[eff_root].tile
    } else {
        0
    };
    let rx = raw.map.pos_x[r_tile as usize] as f32;
    let ry = raw.map.pos_y[r_tile as usize] as f32;
    let rl = raw.map.levels[r_tile as usize] as f32;

    let mut has_root = false;
    let mut ally_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(raw.n_actors);
    let mut foe_pool: Vec<(usize, u8, i32)> = Vec::with_capacity(raw.n_actors);
    for i in 0..raw.n_actors {
        if !view.is_actor_visible(i) {
            continue;
        }
        let a = &raw.actors[i];
        let d = raw.map.tile_dist(r_tile, a.tile);
        if i == eff_root {
            has_root = true;
        } else if a.side == 0 {
            let prio = if a.is_chief() { 0u8 } else if (a.flags & FL_SUMMON) == 0 { 1u8 } else { 2u8 };
            ally_pool.push((i, prio, d));
        } else {
            let prio = if (a.flags & FL_HVT_CASTER) != 0 || (a.effects & EFF_CHAMPION) != 0 {
                0u8
            } else if (a.flags & FL_HVT_ELITE) != 0 || a.is_ranged() {
                1u8
            } else {
                2u8
            };
            foe_pool.push((i, prio, d));
        }
    }
    let pos_key_g = |u: usize| -> (i16, i16) {
        let t = raw.actors[u].tile as usize;
        (raw.map.pos_x[t], raw.map.pos_y[t])
    };
    ally_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));
    foe_pool.sort_by(|x, y| x.1.cmp(&y.1).then(x.2.cmp(&y.2)).then_with(|| pos_key_g(x.0).cmp(&pos_key_g(y.0))).then(x.0.cmp(&y.0)));

    let rem_slots = MAX_NN_ACTORS.saturating_sub(if has_root { 1 } else { 0 });
    let mut take_foe = foe_pool.len().min(24usize);
    let mut take_ally = ally_pool.len().min(rem_slots.saturating_sub(take_foe));
    let leftover = rem_slots.saturating_sub(take_foe + take_ally);
    if leftover > 0 {
        if foe_pool.len() > take_foe {
            take_foe += (foe_pool.len() - take_foe).min(leftover);
        }
        let leftover2 = rem_slots.saturating_sub(take_foe + take_ally);
        if leftover2 > 0 && ally_pool.len() > take_ally {
            take_ally += (ally_pool.len() - take_ally).min(leftover2);
        }
    }

    let mut uid_to_slot = [-1i16; MAX_ACTORS];
    let mut slot_cnt = 0usize;
    if has_root {
        if eff_root < MAX_ACTORS {
            uid_to_slot[eff_root] = 0;
        }
        slot_cnt = 1;
    }
    for &(uid, _, _) in ally_pool.iter().take(take_ally) {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot_cnt as i16;
        }
        slot_cnt += 1;
    }
    for &(uid, _, _) in foe_pool.iter().take(take_foe) {
        if uid < MAX_ACTORS {
            uid_to_slot[uid] = slot_cnt as i16;
        }
        slot_cnt += 1;
    }

    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    view.for_each_visible_corpse(|t| {
        let mut adj_any = if view.occ_actor_at(t) >= 0 { 1i32 } else { 0i32 };
        for dir in 0..6 {
            let nb = raw.map.neighbors[t][dir];
            if nb >= 0 && view.occ_actor_at(nb as usize) >= 0 {
                adj_any += 1;
            }
        }
        let val = adj_any * 120 + (raw.corpse_max_hp[t] as i32) + (raw.corpse_armor[t] as i32) / 2;
        vis_corpses.push((t as i16, val));
    });
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    let mut corpse_slots: Vec<(i16, i16)> = Vec::with_capacity(MAX_NN_CORPSES);
    let mut tok_len = slot_cnt;
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_len >= MAX_NN_ENTITIES {
            break;
        }
        corpse_slots.push((ct, tok_len as i16));
        tok_len += 1;
    }

    let eff_k = effective_max_cands(raw);
    let cands: Vec<CandidateAction> = if let Some(co) = cands_override {
        co.iter().copied().take(MAX_NN_CANDS).collect()
    } else if mode_macro {
        (0..4u8)
            .map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: r_tile, target_uid: -1, prio_q: 100 - rg as i16 })
            .collect()
    } else {
        let c_state = view.as_public_state_for_cands();
        generate_candidates_rs(c_state.as_ref(), eff_root, eff_k)
    };

    let n_valid = cands.len().min(MAX_NN_CANDS);
    let mut cand_feats = vec![0.0f32; MAX_NN_CANDS * F_CAND];
    fill_cand_feats_view(
        view,
        eff_root,
        &cands[..n_valid],
        &uid_to_slot,
        &corpse_slots,
        rx,
        ry,
        rl,
        &mut cand_feats,
    );
    (cands, cand_feats, n_valid)
}

pub fn extract_public_cands_meta_only(
    state: &FlatBattleState,
    root_uid: usize,
    cands_override: Option<&[CandidateAction]>,
    mode_macro: bool,
) -> (Vec<CandidateAction>, Vec<f32>, usize, FlatBattleState) {
    let pub_s = state.clone_public_belief(0, false);
    let (cands, cand_feats, n_valid) = extract_public_cands_meta_from_public(&pub_s, root_uid, cands_override, mode_macro);
    (cands, cand_feats, n_valid, pub_s)
}

/// Fast value-only public graph extraction (skips candidate generation for Wave-Batched ONNX Value Leaf Cutoff!).
pub fn extract_public_value_compact(state: &FlatBattleState) -> (Vec<f32>, Vec<f32>, [f32; F_GLOBAL], usize) {
    let g = extract_public_graph(state, 0, true);
    let n = g.n_valid_ent;
    let (mut ent_c, pair_c) = g.pack_dynamic_n(n);
    // Zero out root indicator & oath to match antisymmetric value head training distribution
    for s in 0..n {
        ent_c[s * F_ENT] = 0.0;
    }
    let mut glob = [0.0f32; F_GLOBAL];
    glob.copy_from_slice(&g.global_feats);
    glob[13] = 0.0;
    (ent_c, pair_c, glob, n)
}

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
struct PuctNode {
    actor_uid: usize,
    is_min_node: bool,
    cands: Vec<CandidateAction>,
    priors: Vec<f32>,
    q_sum: Vec<f64>,
    q_sq: Vec<f64>,
    visits: Vec<u32>,
    children: Vec<Option<usize>>,
    total_visits: u32,
}

impl PuctNode {
    fn new(actor_uid: usize, cands: Vec<CandidateAction>, priors_opt: Option<&[f32]>) -> Self {
        Self::new_with_side(actor_uid, cands, priors_opt, false)
    }

    fn new_with_side(actor_uid: usize, cands: Vec<CandidateAction>, priors_opt: Option<&[f32]>, is_min_node: bool) -> Self {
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
    fn select_puct(&self, c_puct: f64) -> usize {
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
    fn select_exploit(&self) -> usize {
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
    fn select_min_stage2(&self, allow_exploit: bool, allow_probe: bool) -> usize {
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
fn sync_actor_rng(b: &mut FlatBattleState, sync_seed: u64, uid: usize) {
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
fn finish_popped_actor_turn(b: &mut FlatBattleState, uid: usize, regime: u8, sync_seed: u64) {
    let ebc_snap = if !b.is_mirror && uid < b.n_actors && b.actors[uid].side == 1 && regime == REGIME_ENEMY_BC {
        crate::enemy_bc::get_enemy_bc_snapshot()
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
    let use_ebc = !b.is_mirror && b.actors[uid].side == 1 && regime == REGIME_ENEMY_BC;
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
    let ebc_snap = if !b.is_mirror && enemy_regime == REGIME_ENEMY_BC {
        crate::enemy_bc::get_enemy_bc_snapshot()
    } else {
        None
    };
    let ebc_ref = ebc_snap.as_ref().map(|(m, t, p)| (m.as_ref(), *t, *p));
    let mut actors_stepped = 0usize;
    while actors_stepped < 36 {
        if (t0.elapsed().as_millis() as u64) >= wall_cap_ms {
            return None;
        }
        let (ended, _) = is_battle_over(b);
        if ended || b.round > tree_max_round {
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
        if b.actors[nu].side == 0 && (b.actors[nu].ap >= 4 || b.actors[nu].can_second_wind_wait()) {
            let cc = generate_candidates_rs(b, nu, 2);
            if cc.len() >= 2 {
                return Some((nu, false));
            }
        } else if enable_enemy_min_nodes && b.actors[nu].side == 1 && b.actors[nu].ap >= 4 && is_enemy_min_hvt_in_state(b, nu) {
            let cc = generate_enemy_min_cands_rs(b, nu, 2);
            if cc.len() >= 2 {
                return Some((nu, true));
            }
        }
        // Resolve non-HVT enemy (or trivial ally) cleanly
        let rg = if b.actors[nu].side == 0 { fallback_regime } else { enemy_regime };
        finish_popped_actor_turn_with_ebc(b, nu, rg, sync_seed, ebc_ref);
    }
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
                let mut fl = st.fast_clone(0);
                fl.flip_perspective();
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
    use std::sync::atomic::Ordering::Relaxed;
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
struct DescendResult {
    state: Box<FlatBattleState>,
    path: Vec<(usize, usize)>,
    depth: u8,
    is_terminal: bool,
    term_score: f32,
    pending_expand: Option<(usize, usize, usize, bool, Vec<CandidateAction>)>, // (parent_node, parent_arm, next_uid, is_min_node, child_cands)
}

/// Descend through existing Max/Min PUCT nodes up to `max_depth`, stopping at the first unexpanded fork
/// so ALL newly created Max (`K=5`) and Enemy HVT Min (`K=6 -> base+Top-2`) nodes across the wave are prior-scored
/// in ONE 4090 FP16 GPU batch!
fn descend_puct_to_frontier(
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
    let mut b = Box::new(belief_state.fast_clone(sync_seed));
    let root_uid = arena[0].actor_uid;
    if b.tq_head < b.tq_tail && (b.turn_queue[b.tq_head] as usize) == root_uid {
        b.tq_head += 1;
    }

    let mut path: Vec<(usize, usize)> = Vec::with_capacity(max_depth as usize + 1);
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
            if arena[child_idx].actor_uid == next_uid && arena[child_idx].is_min_node == is_min {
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

/// Strictly symmetric Stage-2 root rollout entry: executes `act_cand` on `root_uid` and finishes
/// `root_uid`'s remaining AP under `fallback_regime` using identical RNG sync for both `arm 0` and `arm alt`.
/// Eliminates asymmetric frozen Stage-1 Max overrides and unequal-visit Enemy HVT Min-node bias in Stage-2 CRN pairs.
fn descend_stage2_symmetric(
    belief_state: &FlatBattleState,
    root_uid: usize,
    forced_root_arm: usize,
    act_cand: &CandidateAction,
    fallback_regime: u8,
    sync_seed: u64,
) -> DescendResult {
    let mut b = Box::new(belief_state.fast_clone(sync_seed));
    if b.tq_head < b.tq_tail && (b.turn_queue[b.tq_head] as usize) == root_uid {
        b.tq_head += 1;
    }
    if root_uid < b.n_actors && b.actors[root_uid].alive() {
        sync_actor_rng(&mut b, sync_seed, root_uid);
        let res = execute_candidate_rs(&mut b, root_uid, act_cand, fallback_regime);
        if res == 2 {
            wait_actor_turn(&mut b, root_uid);
        } else if res == 0 {
            b.actors[root_uid].is_turn_done = 1;
            on_actor_turn_end(&mut b, root_uid);
        } else {
            let mut sf = 0;
            let mut did_wait = false;
            while b.actors[root_uid].alive()
                && b.actors[root_uid].is_turn_done == 0
                && b.actors[root_uid].can_continue_turn()
                && sf < 8
            {
                sf += 1;
                match step_actor_regime(&mut b, root_uid, fallback_regime) {
                    2 => {
                        wait_actor_turn(&mut b, root_uid);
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
                on_actor_turn_end(&mut b, root_uid);
            }
        }
    }
    let (ended, _) = is_battle_over(&b);
    let term_score = if ended { eval_battle_utility(&b, false) } else { 0.0 };
    DescendResult {
        state: b,
        path: vec![(0, forced_root_arm)],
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
                let (_, sc_h, _) = playout_battle_with_deadline(
                    jb.state,
                    fallback_regime,
                    jb.enemy_regime,
                    target_r,
                    jb.sync_seed,
                    Some(t0),
                    cur_wall_cap,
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
                let (_, sc_h, _) = playout_battle_with_deadline(
                    jb.state,
                    fallback_regime,
                    jb.enemy_regime,
                    target_r_cut,
                    jb.sync_seed,
                    Some(t0),
                    cur_wall_cap,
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
            let (_, sc_full, _) = playout_battle_with_deadline(
                jb.state,
                fallback_regime,
                jb.enemy_regime,
                playout_max_rounds,
                jb.sync_seed,
                Some(t0),
                cur_wall_cap,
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
    // Rank root arms by `(arm == 0, prior)` so Stage-1 warm-up prioritizes `arm 0` + top prior contenders
    // without burning 2 full waves on low-prior tail arms (#13..#24) under tight 100ms budgets!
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
    let warm_k = k.min(if hard_ms >= 220 { 16 } else { 12 }).max(1);
    let s1_warm_waves: u32 = if hard_ms >= 220 {
        (((2 * warm_k) + batch_w - 1) / batch_w).max(1) as u32
    } else {
        1u32
    };

    let s1_sim_cap = if sim_cap >= 160 {
        (sim_cap / 5).max((warm_k * 2) as u32)
    } else if sim_cap > 0 {
        (sim_cap / 2).max(k as u32)
    } else {
        0
    };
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

        let t_td1 = if prof_on { Some(Instant::now()) } else { None };
        // Parallel Rayon descent through shared `&arena` with worker-diversified internal c_puct (`20 / 32 / 48`)!
        let mut descended: Vec<DescendResult> = (0..batch_w)
            .into_par_iter()
            .map(|wi| {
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
                descend_puct_to_frontier(&arena, bel, chosen_arms[wi], fallback_regime, e_rg, sync_seed, c_int, max_depth, false, enable_enemy_min_nodes, true, false, t0, eff_wall_cap_ms)
            })
            .collect();
        if let Some(ts) = t_td1 {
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
                if arena[ex].actor_uid == nu && arena[ex].is_min_node == is_min {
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
                    arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), is_min));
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
                arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), is_min));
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
                        if cidx > 0 && cidx < arena.len() {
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
    }

    // =========================================================================
    // STAGE 2: EXACT ZERO-BIAS PAIRED-CRN VERIFICATION (STAT-GATED EXPLOIT!)
    // =========================================================================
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
    let mut n_cont = contenders.len().max(1);
    let mut s2_halved = false;
    let cover = effective_s2_contact_coverage() && cover_contact && eff_leaf_mode == 4 && !s2_halving
        && !ort_eval::is_rayon_sampling_active();
    let s2_sym_crn = effective_s2_sym_crn();
    let s2_var_ucb = effective_s2_var_ucb();
    let early_floor = if cover { MIN_EB_PAIRS } else { 4 };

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
    let s2_warm_waves: u32 = (((3 * n_cont) + n_pairs - 1) / n_pairs).max(1) as u32;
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
            let base_win_est = g_win0_sum / (g_total_pairs as f64);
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
                let s2_done_sims = g_total_pairs.saturating_mul(2);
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

        let mut chosen_alts = Vec::with_capacity(n_pairs);
        let mut vloss = vec![0u32; k];
        for pi in 0..n_pairs {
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
        let t_td2 = if prof_on { Some(Instant::now()) } else { None };
        let mut descended: Vec<(DescendResult, DescendResult)> = (0..n_pairs)
            .into_par_iter()
            .map(|pi| {
                let pair_idx = (wave as usize) * n_pairs + pi;
                let sync_seed = rng_seed
                    ^ ((pair_idx as u64 + 10001).wrapping_mul(104_729));
                let bel = &beliefs[pair_idx % bel_len];
                let e_rg = resolve_enemy_regime(enemy_aggro_mode, pair_idx % nb);
                let alt = chosen_alts[pi];
                if s2_sym_crn {
                    let d0 = descend_stage2_symmetric(bel, root_uid, 0, &cands[0], fallback_regime, sync_seed);
                    let da = descend_stage2_symmetric(bel, root_uid, alt, &cands[alt], fallback_regime, sync_seed);
                    return (d0, da);
                }
                // Symmetry Guard: if arm 0 and alt both lead to the SAME Enemy HVT Min node, hold arm 0's Min-node
                // deviation until alt's matching Min node is also matured (`total_visits >= 6`).
                let mut d0_allow_min = enable_enemy_min_nodes;
                if enable_enemy_min_nodes {
                    if let (Some(c0), Some(ca)) = (arena[0].children[0], arena[0].children[alt]) {
                        if arena[c0].is_min_node && arena[ca].is_min_node
                            && arena[c0].actor_uid == arena[ca].actor_uid
                            && arena[ca].total_visits < 6
                        {
                            d0_allow_min = false;
                        }
                    }
                }
                let d0 = descend_puct_to_frontier(
                    &arena, bel, 0, fallback_regime, e_rg, sync_seed, 0.0, max_depth, true,
                    enable_enemy_min_nodes, d0_allow_min, s2_allow_probe, t0, eff_wall_cap_ms,
                );
                let da = descend_puct_to_frontier(
                    &arena, bel, alt, fallback_regime, e_rg, sync_seed, 0.0, max_depth, true,
                    enable_enemy_min_nodes, enable_enemy_min_nodes, s2_allow_probe, t0, eff_wall_cap_ms,
                );
                (d0, da)
            })
            .collect();
        if let Some(ts) = t_td2 {
            PROF_TREE_DESC_NS.fetch_add(ts.elapsed().as_nanos() as u64, std::sync::atomic::Ordering::Relaxed);
        }

        if (t0.elapsed().as_millis() as u64) >= eff_wall_cap_ms {
            break;
        }

        // Install any newly discovered Enemy HVT Min nodes during Stage-2 warmup (using perspective-flipped 4090 Top-2!)
        if s2_allow_probe {
            let mut uniq_min: Vec<(usize, usize, usize, usize, bool)> = Vec::new(); // (pn, pa, nu, pi, is_alt)
            for (pi, (d0, da)) in descended.iter().enumerate() {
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
                        let d_ref = if is_alt { &descended[pi].1 } else { &descended[pi].0 };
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
                        let d_ref = if is_alt { &descended[pi].1 } else { &descended[pi].0 };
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
                        arena.push(PuctNode::new_with_side(nu, cc_use, pr_use.as_deref(), true));
                        min_nodes_expanded += 1;
                        arena[pn].children[pa] = Some(idx);
                    }
                }
            }
        }

        let mut jobs: Vec<LeafJob> = Vec::with_capacity(n_pairs * 2);
        for (pi, (d0, da)) in descended.iter_mut().enumerate() {
            let pair_idx = (wave as usize) * n_pairs + pi;
            let sync_seed = rng_seed
                ^ ((pair_idx as u64 + 10001).wrapping_mul(104_729));
            let e_rg = resolve_enemy_regime(enemy_aggro_mode, pair_idx % nb);
            for (ra, d) in [(0usize, d0), (chosen_alts[pi], da)] {
                let mut extra_step: Option<(usize, CandidateAction)> = None;
                if !d.is_terminal {
                    if let Some((pn, pa, nu, true, _)) = d.pending_expand.take() {
                        if let Some(cidx) = arena[pn].children[pa] {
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
        }

        if !eval_leaf_jobs(&mut jobs, true, eff_wall_cap_ms) {
            break;
        }

        for pi in 0..n_pairs {
            let j0 = &jobs[pi * 2];
            let ja = &jobs[pi * 2 + 1];
            if j0.truncated || ja.truncated {
                continue;
            }
            let alt = chosen_alts[pi];
            let v0 = j0.final_score as f64;
            let va = ja.final_score as f64;
            // Live-update visited Enemy HVT Min nodes symmetrically so both arm 0 and alt reach mature counter-play!
            for (jb, val) in [(j0, v0), (ja, va)] {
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
            let (e0, w0) = is_battle_over(j0.state);
            let (ea, wa) = is_battle_over(ja.state);
            let win_d = (if ea && wa == 0 { 1.0 } else { 0.0 }) - (if e0 && w0 == 0 { 1.0 } else { 0.0 });
            let (_, _, cd0, _, _, _, _, _) = crate::plan_b_eval::calc_core_dead_rs(j0.state, 0);
            let (_, _, cda, _, _, _, _, _) = crate::plan_b_eval::calc_core_dead_rs(ja.state, 0);
            let dcd = cda - cd0;
            g_q0_sum += v0;
            if e0 && w0 == 0 {
                g_win0_sum += 1.0;
            }
            g_diff_sum[alt] += diff;
            g_diff_sq[alt] += diff * diff;
            g_dwin_sum[alt] += win_d;
            g_dcd_sum[alt] += dcd;
            g_dcd_sq[alt] += dcd * dcd;
            g_pair_n[alt] += 1;
            g_pair_n[0] += 1;
            g_total_pairs += 1;
            total_sims += 2;
            max_d = max_d.max(j0.depth).max(ja.depth);
        }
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

    // Gen 88 Scheme A: Extract same-actor, same-turn principal variation (PV) follow-up from each root child node.
    let mut root_follow_ups: Vec<Option<(CandidateAction, u32, u32)>> = vec![None; k];
    if !arena.is_empty() {
        let root_uid_n = arena[0].actor_uid;
        for ci in 0..k.min(arena[0].children.len()) {
            if let Some(child_idx) = arena[0].children[ci] {
                let ch = &arena[child_idx];
                if ch.actor_uid == root_uid_n && !ch.is_min_node && ch.total_visits >= 4 && !ch.cands.is_empty() {
                    let fi_exp = ch.select_exploit();
                    let pick_i = if fi_exp > 0 && ch.visits[fi_exp] >= 4 {
                        fi_exp
                    } else {
                        let mut best_vi = 0usize;
                        let mut best_v = 0u32;
                        for j in 0..ch.visits.len() {
                            if ch.visits[j] > best_v {
                                best_v = ch.visits[j];
                                best_vi = j;
                            }
                        }
                        best_vi
                    };
                    if pick_i < ch.cands.len() && ch.visits[pick_i] >= 3 {
                        root_follow_ups[ci] = Some((ch.cands[pick_i], ch.visits[pick_i], ch.total_visits));
                    }
                }
            }
        }
    }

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
    let root_view = PublicBoardView::from_state(state);
    let eff_k = effective_max_cands(state);
    let cands: Vec<CandidateAction> = if mode_macro {
        let rt = if root_uid < state.n_actors && !root_view.is_stripped_enemy(root_uid) {
            state.actors[root_uid].tile
        } else {
            0
        };
        (0..4u8).map(|rg| CandidateAction { kind: 20 + rg, slot_idx: -1, dest_tile: rt, target_uid: -1, prio_q: 100 }).collect()
    } else {
        let c_state = root_view.as_public_state_for_cands();
        generate_candidates_rs(c_state.as_ref(), root_uid, eff_k)
    };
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
    if cand_priors.is_none() && use_internal_nn_priors && has_afterstate_scorer() && ort_eval::has_afterstate_model() {
        let t_nn = Instant::now();
        if let Ok((_logits, probs, v_pre, _vp, _ap, _c, _nent)) =
            eval_afterstate_single_node_with_view(&root_view, root_uid, Some(&cands), fallback_regime, mode_macro, 1.15)
        {
            computed_nn_ms = t_nn.elapsed().as_secs_f64() * 1000.0;
            computed_root_v = v_pre;
            computed_root_priors = Some(probs);
        }
    }

    let priors: Vec<f32> = match computed_root_priors.as_deref() {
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
        let mut out_res = run_wave_batched_puct_gen79(
            needs_contact_coverage_view(&root_view),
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

    // 1. Synchronized warmup across all k=4 regimes on identical (belief, sync_seed, enemy_regime)
    let wall_cap_ms = if hard_ms <= 200 {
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
    let macro_sim_cap = effective_puct_sim_cap();
    let base_macro_sims: u32 = if hard_ms >= 280 { 960 } else { 576 };
    let max_macro_sims: u32 = if macro_sim_cap > 0 {
        base_macro_sims.min(macro_sim_cap.max(48))
    } else {
        base_macro_sims
    };
    let macro_hard_ms = if macro_sim_cap > 0 { 60_000 } else { hard_ms };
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

// =================================================================================================
// GEN 79 PHASE 3: TRUE AFTERSTATE (~8M SINGLE-TRACK) DATA GENERATOR, COMPACT PACKER & CPU DELTA HEAD
// =================================================================================================

/// Exact IEEE-754 f32 -> f16 bits converter (zero external crate dependencies).
#[inline]
pub fn f32_to_f16_bits(val: f32) -> u16 {
    let bits = val.to_bits();
    let sign = ((bits >> 16) & 0x8000) as u16;
    let exp = ((bits >> 23) & 0xFF) as i32;
    let mant = bits & 0x007F_FFFF;
    if exp == 255 {
        return sign | 0x7C00 | if mant != 0 { 0x0200 } else { 0 };
    }
    let new_exp = exp - 127 + 15;
    if new_exp >= 31 {
        return sign | 0x7C00;
    }
    if new_exp <= 0 {
        if new_exp < -10 {
            return sign;
        }
        let m = (mant | 0x0080_0000) >> (14 - new_exp);
        return sign | (m as u16);
    }
    sign | ((new_exp as u16) << 10) | ((mant >> 13) as u16)
}

/// Compact lossless public board state (`ent[n_ent, 40]`, `geom[n_ent, 6]`, `los_u64[n_ent]`, `glob[16]`).
/// Reconstructs exact `pair[n_ent, n_ent, 8]` bit-for-bit on GPU or Rust CPU with 12x smaller disk/RAM footprint!
#[derive(Clone)]
pub struct CompactBoardState {
    pub n_ent: u8,
    pub ent: Vec<f32>,
    pub geom: Vec<i8>,
    pub los_u64: Vec<u64>,
    pub glob: [f32; F_GLOBAL],
}

/// Stack-allocated parent LoS cache enabling bit-exact O(1) LoS mask reuse across all K afterstates of a parent node.
pub struct ParentLosCache {
    tile_to_idx: [i8; MAX_TILES],
    los_u64: [u64; MAX_NN_ENTITIES],
}

impl ParentLosCache {
    #[inline]
    fn from_tokens(tok_meta: &[(i16, u8, i32, i32)], los_u64: &[u64]) -> Self {
        let mut tile_to_idx = [-1i8; MAX_TILES];
        let mut los_arr = [0u64; MAX_NN_ENTITIES];
        let n = tok_meta.len().min(los_u64.len()).min(MAX_NN_ENTITIES);
        for i in 0..n {
            let ti = tok_meta[i].0;
            if ti >= 0 && (ti as usize) < MAX_TILES && tile_to_idx[ti as usize] < 0 {
                tile_to_idx[ti as usize] = i as i8;
            }
            los_arr[i] = los_u64[i];
        }
        Self { tile_to_idx, los_u64: los_arr }
    }
}

/// Extract root-agnostic, oath-agnostic strictly public compact board state matching `HexAfterstateNetGen79`!
pub fn extract_compact_board(state: &FlatBattleState) -> CompactBoardState {
    extract_compact_board_cached(state, None).0
}

/// Extract compact board state while optionally reusing bit-exact static LoS results from the parent board!
/// Uses zero-copy `PublicBoardView` (ZERO `clone_public_belief`!).
pub fn extract_compact_board_cached(
    state: &FlatBattleState,
    parent_los: Option<&ParentLosCache>,
) -> (CompactBoardState, ParentLosCache) {
    let view = PublicBoardView::from_state(state);
    extract_compact_board_view(&view, parent_los)
}

/// Legacy `clone_public_belief(0, false)` reference path kept for bit-exact unit-test verification.
#[cfg(test)]
pub fn extract_compact_board_legacy_clone(
    state: &FlatBattleState,
    parent_los: Option<&ParentLosCache>,
) -> (CompactBoardState, ParentLosCache) {
    let pub_s = state.clone_public_belief(0, false);
    extract_compact_board_from_public(&pub_s, parent_los)
}

/// Zero-copy `PublicBoardView` mirror of `extract_compact_board_from_public` (bit-for-bit identical!).
pub fn extract_compact_board_view(
    view: &PublicBoardView<'_>,
    parent_los: Option<&ParentLosCache>,
) -> (CompactBoardState, ParentLosCache) {
    let raw = view.raw;
    let mut sx = 0.0f32;
    let mut sy = 0.0f32;
    let mut sl = 0.0f32;
    let mut cnt = 0.0f32;
    for i in 0..raw.n_actors {
        if view.is_actor_visible(i) {
            let tu = raw.actors[i].tile as usize;
            sx += raw.map.pos_x[tu] as f32;
            sy += raw.map.pos_y[tu] as f32;
            sl += raw.map.levels[tu] as f32;
            cnt += 1.0;
        }
    }
    let cx = if cnt > 0.0 { sx / cnt } else { 14.0 };
    let cy = if cnt > 0.0 { sy / cnt } else { 12.0 };
    let rl = if cnt > 0.0 { sl / cnt } else { 0.0 };

    let mut ally_pool: Vec<(usize, i32, i32)> = Vec::with_capacity(raw.n_actors);
    let mut foe_pool: Vec<(usize, i32, i32)> = Vec::with_capacity(raw.n_actors);
    for i in 0..raw.n_actors {
        if !view.is_actor_visible(i) {
            continue;
        }
        let a = &raw.actors[i];
        let tx = raw.map.pos_x[a.tile as usize] as f32;
        let ty = raw.map.pos_y[a.tile as usize] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round() as i32;
        let prio = if a.is_chief() { 0 } else if (a.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1 } else if a.is_summon() { 3 } else { 2 };
        if a.side == 0 {
            ally_pool.push((i, prio, d_c));
        } else {
            foe_pool.push((i, prio, d_c));
        }
    }
    let pos_key_c = |u: usize| -> (i16, i16) {
        let t = raw.actors[u].tile as usize;
        (raw.map.pos_x[t], raw.map.pos_y[t])
    };
    ally_pool.sort_by(|a, b| a.1.cmp(&b.1).then(a.2.cmp(&b.2)).then_with(|| pos_key_c(a.0).cmp(&pos_key_c(b.0))).then(a.0.cmp(&b.0)));
    foe_pool.sort_by(|a, b| a.1.cmp(&b.1).then(a.2.cmp(&b.2)).then_with(|| pos_key_c(a.0).cmp(&pos_key_c(b.0))).then(a.0.cmp(&b.0)));

    let half_cap = MAX_NN_ACTORS / 2;
    let take_ally = ally_pool.len().min(half_cap + half_cap.saturating_sub(foe_pool.len()));
    let take_foe = foe_pool.len().min(MAX_NN_ACTORS - take_ally);

    let mut tok_meta: Vec<(i16, u8, i32, i32)> = Vec::with_capacity(MAX_NN_ENTITIES);
    let mut ent = Vec::<f32>::with_capacity(MAX_NN_ENTITIES * F_ENT);
    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;

    let mut ally_tiles: Vec<i16> = Vec::with_capacity(take_ally);
    let mut foe_tiles: Vec<i16> = Vec::with_capacity(take_foe);
    let turn_rel_map = compute_public_turn_order_rel_view(view);
    let has_corpse_mech = battle_has_corpse_mechanics_view(view);
    let (pin_unacted, pin_acted) = compute_board_melee_pin_pressure_view(view);

    for &(uid, _, d_c) in ally_pool.iter().take(take_ally).chain(foe_pool.iter().take(take_foe)) {
        let a = &raw.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (view.zoc_count_at(a.tile, a.side) as f32) / 4.0;
        let a_lvl = raw.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let mut row = [0.0f32; F_ENT];
        row[0] = 0.0;
        row[1] = if is_ally { 1.0 } else { 0.0 };
        row[2] = if !is_ally { 1.0 } else { 0.0 };
        row[3] = hp_p.clamp(0.0, 2.0);
        row[4] = ba_p.clamp(0.0, 1.0);
        row[5] = ha_p.clamp(0.0, 1.0);
        row[6] = fat_p.clamp(0.0, 1.0);
        row[7] = ap_p.clamp(0.0, 1.5);
        let lw_m = view.actor_lone_wolf_stat_mult(uid);
        row[8] = (apply_pos_mult_f32(a.effective_msk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        row[9] = (apply_pos_mult_f32(a.effective_rsk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        row[10] = (apply_pos_mult_f32(a.effective_mdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        row[11] = (apply_pos_mult_f32(a.effective_rdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        row[12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        row[13] = dmg_avg.clamp(0.0, 2.0);
        row[14] = if a.is_2h() { 1.0 } else { 0.0 };
        row[15] = if a.is_ranged() { 1.0 } else { 0.0 };
        row[16] = if a.has_shield() { 1.0 } else { 0.0 };
        row[17] = if a.is_undead() { 1.0 } else { 0.0 };
        row[18] = if a.is_chief() { 1.0 } else { 0.0 };
        row[19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        row[20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        row[21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        row[22] = if a.is_rooted() { 1.0 } else { 0.0 };
        row[23] = if a.is_stunned() { 1.0 } else { 0.0 };
        row[24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        row[25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        row[26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        row[27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        row[28] = (a.morale as f32) / 5.0;
        row[29] = zoc_n;
        row[30] = lvl_n;
        row[31] = (d_c as f32 / 15.0).min(1.5);
        row[32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        row[33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        row[34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        row[35] = if can_use_recover(a) { 1.0 } else { 0.0 };
        row[36] = 0.0;
        row[37] = 0.0;
        row[38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        row[39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || a.spider_poison_turns > 0 || a.corpse_poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };
        fill_gen82_synergy_cols_view(view, uid, turn_rel_map[uid.min(MAX_ACTORS - 1)], &mut row[40..46]);
        fill_gen84_public_cols_view(view, uid, has_corpse_mech, &mut row[46..54]);
        fill_gen88_public_cols_view(view, uid, &mut row[54..60]);
        fill_gen90_public_cols_view(view, uid, &pin_unacted, &pin_acted, &mut row[60..68]);
        ent.extend_from_slice(&row);
        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
            ally_tiles.push(a.tile);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            foe_tiles.push(a.tile);
        }
    }

    let mut min_front_d = 20.0f32;
    for &at in &ally_tiles {
        for &ft in &foe_tiles {
            let d = raw.map.tile_dist(at, ft) as f32;
            if d < min_front_d { min_front_d = d; }
        }
    }

    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    if has_corpse_mech {
        view.for_each_visible_corpse(|t| {
            let mut adj_any = if view.occ_actor_at(t) >= 0 { 1i32 } else { 0i32 };
            for dir in 0..6 {
                let nb = raw.map.neighbors[t][dir];
                if nb >= 0 && view.occ_actor_at(nb as usize) >= 0 { adj_any += 1; }
            }
            let val = adj_any * 120 + (raw.corpse_max_hp[t] as i32) + (raw.corpse_armor[t] as i32) / 2;
            vis_corpses.push((t as i16, val));
        });
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let ctu = ct as usize;
        let tx = raw.map.pos_x[ctu] as f32;
        let ty = raw.map.pos_y[ctu] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round();
        let mut row = [0.0f32; F_ENT];
        row[3] = (raw.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        row[4] = (raw.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        row[29] = if view.occ_actor_at(ctu) >= 0 { 1.0 } else { 0.0 };
        row[30] = (raw.map.levels[ctu] as f32 - rl) / 3.0;
        row[31] = (d_c / 15.0).min(1.5);
        row[36] = 1.0;
        row[51] = corpse_denial_feat_view(view, ctu, has_corpse_mech);
        row[61] = if (view.corpse_tile_at(ctu) & CORPSE_PRESENT) != 0
            && raw.uc_infections.iter().any(|&(it, _)| it == ct)
        {
            1.0
        } else {
            0.0
        };
        ent.extend_from_slice(&row);
        tok_meta.push((ct, 2, 0, 0));
    }

    let mut key_tiles: Vec<(i16, f32, u8)> = Vec::new();
    for t in 0..raw.map.n_tiles {
        if raw.map.static_blocked[t] != 0 { continue; }
        let tx = raw.map.pos_x[t] as f32;
        let ty = raw.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = raw.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = raw.map.neighbors[t][dir];
            if nb < 0 || raw.map.static_blocked[nb as usize] != 0 { adj_blk += 1; }
        }
        if lvl >= 1 || adj_blk >= 2 {
            key_tiles.push((t as i16, (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    let mut picked_t: Vec<i16> = Vec::with_capacity(MAX_NN_TERRAIN);
    for &(tt, _, adj_blk) in &key_tiles {
        if picked_t.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_t.iter().any(|&pt| raw.map.tile_dist(pt, tt) <= 1) { continue; }
        picked_t.push(tt);
        let ttu = tt as usize;
        let tx = raw.map.pos_x[ttu] as f32;
        let ty = raw.map.pos_y[ttu] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round();
        let mut row = [0.0f32; F_ENT];
        row[29] = (adj_blk as f32) / 4.0;
        row[30] = (raw.map.levels[ttu] as f32 - rl) / 3.0;
        row[31] = (d_c / 15.0).min(1.5);
        row[32] = if raw.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        row[33] = if raw.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        row[37] = 1.0;
        row[62] = raw_tile_hazard_norm(raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, tt);
        ent.extend_from_slice(&row);
        tok_meta.push((tt, 2, 0, 0));
    }

    if tok_meta.is_empty() {
        ent.extend_from_slice(&[0.0f32; F_ENT]);
        tok_meta.push((0, 2, 0, 0));
    }
    let n_ent = tok_meta.len().min(MAX_NN_ENTITIES);
    let mut geom = Vec::<i8>::with_capacity(n_ent * 6);
    let mut los_u64 = vec![0u64; n_ent];
    for i in 0..n_ent {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let tu = (ti.max(0) as usize).min(raw.map.n_tiles.saturating_sub(1));
        geom.push(raw.map.pos_x[tu].clamp(-127, 127) as i8);
        geom.push(raw.map.pos_y[tu].clamp(-127, 127) as i8);
        geom.push(raw.map.levels[tu].clamp(-127, 127));
        geom.push(si as i8);
        geom.push(min_ri.clamp(0, 15) as i8);
        geom.push(max_ri.clamp(0, 15) as i8);
        let mut mask = 0u64;
        if let Some(cache) = parent_los {
            let pi = if ti >= 0 && (ti as usize) < MAX_TILES { cache.tile_to_idx[ti as usize] } else { -1 };
            if pi >= 0 {
                let p_row = cache.los_u64[pi as usize];
                for j in 0..n_ent {
                    let tj = tok_meta[j].0;
                    let pj = if tj >= 0 && (tj as usize) < MAX_TILES { cache.tile_to_idx[tj as usize] } else { -1 };
                    if pj >= 0 {
                        if ((p_row >> (pj as usize)) & 1) != 0 {
                            mask |= 1u64 << j;
                        }
                    } else {
                        let d = raw.map.tile_dist(ti, tj);
                        if d <= 9 && has_los(&raw.map, ti, tj) {
                            mask |= 1u64 << j;
                        }
                    }
                }
            } else {
                for j in 0..n_ent {
                    let tj = tok_meta[j].0;
                    let d = raw.map.tile_dist(ti, tj);
                    if d <= 9 && has_los(&raw.map, ti, tj) {
                        mask |= 1u64 << j;
                    }
                }
            }
        } else {
            for j in 0..n_ent {
                let tj = tok_meta[j].0;
                let d = raw.map.tile_dist(ti, tj);
                if d <= 9 && has_los(&raw.map, ti, tj) {
                    mask |= 1u64 << j;
                }
            }
        }
        los_u64[i] = mask;
    }

    let out_cache = ParentLosCache::from_tokens(&tok_meta[..n_ent], &los_u64);

    let mut glob = [0.0f32; F_GLOBAL];
    glob[0] = (raw.round as f32 / 15.0).min(1.5);
    glob[1] = if raw.map.is_night { 1.0 } else { 0.0 };
    glob[2] = my_alive / 16.0;
    glob[3] = foe_vis / 16.0;
    glob[4] = my_ranged / 8.0;
    glob[5] = foe_ranged / 8.0;
    glob[6] = my_hp_s / my_alive.max(1.0);
    glob[7] = foe_hp_s / foe_vis.max(1.0);
    glob[8] = my_arm_s / my_alive.max(1.0);
    glob[9] = foe_arm_s / foe_vis.max(1.0);
    glob[10] = (min_front_d / 15.0).min(1.5);
    glob[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);
    glob[12] = (n_vis_corpses_total / 8.0).min(2.0);
    glob[13] = 0.0;
    glob[14] = my_hg_n / my_alive.max(1.0);
    glob[15] = foe_hg_n / foe_vis.max(1.0);

    (CompactBoardState { n_ent: n_ent as u8, ent, geom, los_u64, glob }, out_cache)
}

/// Extract compact board directly from an ALREADY publicly-masked `pub_s` (avoids redundant `clone_public_belief`!).
pub fn extract_compact_board_from_public(
    pub_s: &FlatBattleState,
    parent_los: Option<&ParentLosCache>,
) -> (CompactBoardState, ParentLosCache) {
    let mut sx = 0.0f32;
    let mut sy = 0.0f32;
    let mut sl = 0.0f32;
    let mut cnt = 0.0f32;
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if a.alive() && !a.non_combatant() && a.tile >= 0 {
            let tu = a.tile as usize;
            sx += pub_s.map.pos_x[tu] as f32;
            sy += pub_s.map.pos_y[tu] as f32;
            sl += pub_s.map.levels[tu] as f32;
            cnt += 1.0;
        }
    }
    let cx = if cnt > 0.0 { sx / cnt } else { 14.0 };
    let cy = if cnt > 0.0 { sy / cnt } else { 12.0 };
    let rl = if cnt > 0.0 { sl / cnt } else { 0.0 };

    let mut ally_pool: Vec<(usize, i32, i32)> = Vec::with_capacity(pub_s.n_actors);
    let mut foe_pool: Vec<(usize, i32, i32)> = Vec::with_capacity(pub_s.n_actors);
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() || a.tile < 0 {
            continue;
        }
        let tx = pub_s.map.pos_x[a.tile as usize] as f32;
        let ty = pub_s.map.pos_y[a.tile as usize] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round() as i32;
        let prio = if a.is_chief() { 0 } else if (a.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1 } else if a.is_summon() { 3 } else { 2 };
        if a.side == 0 {
            ally_pool.push((i, prio, d_c));
        } else {
            foe_pool.push((i, prio, d_c));
        }
    }
    let pos_key_c = |u: usize| -> (i16, i16) {
        let t = pub_s.actors[u].tile as usize;
        (pub_s.map.pos_x[t], pub_s.map.pos_y[t])
    };
    ally_pool.sort_by(|a, b| a.1.cmp(&b.1).then(a.2.cmp(&b.2)).then_with(|| pos_key_c(a.0).cmp(&pos_key_c(b.0))).then(a.0.cmp(&b.0)));
    foe_pool.sort_by(|a, b| a.1.cmp(&b.1).then(a.2.cmp(&b.2)).then_with(|| pos_key_c(a.0).cmp(&pos_key_c(b.0))).then(a.0.cmp(&b.0)));

    let half_cap = MAX_NN_ACTORS / 2;
    let take_ally = ally_pool.len().min(half_cap + half_cap.saturating_sub(foe_pool.len()));
    let take_foe = foe_pool.len().min(MAX_NN_ACTORS - take_ally);

    let mut tok_meta: Vec<(i16, u8, i32, i32)> = Vec::with_capacity(MAX_NN_ENTITIES);
    let mut ent = Vec::<f32>::with_capacity(MAX_NN_ENTITIES * F_ENT);
    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;

    let mut ally_tiles: Vec<i16> = Vec::with_capacity(take_ally);
    let mut foe_tiles: Vec<i16> = Vec::with_capacity(take_foe);
    let turn_rel_map = compute_public_turn_order_rel(&pub_s);
    let (pin_unacted, pin_acted) = compute_board_melee_pin_pressure(&pub_s);

    for &(uid, _, d_c) in ally_pool.iter().take(take_ally).chain(foe_pool.iter().take(take_foe)) {
        let a = &pub_s.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (zoc_count_at(&pub_s, a.tile, a.side) as f32) / 4.0;
        let a_lvl = pub_s.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let mut row = [0.0f32; F_ENT];
        row[0] = 0.0; // Strictly root-agnostic for exact antisymmetry
        row[1] = if is_ally { 1.0 } else { 0.0 };
        row[2] = if !is_ally { 1.0 } else { 0.0 };
        row[3] = hp_p.clamp(0.0, 2.0);
        row[4] = ba_p.clamp(0.0, 1.0);
        row[5] = ha_p.clamp(0.0, 1.0);
        row[6] = fat_p.clamp(0.0, 1.0);
        row[7] = ap_p.clamp(0.0, 1.5);
        let lw_m = pub_s.actor_lone_wolf_stat_mult(uid);
        row[8] = (apply_pos_mult_f32(a.effective_msk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        row[9] = (apply_pos_mult_f32(a.effective_rsk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        row[10] = (apply_pos_mult_f32(a.effective_mdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        row[11] = (apply_pos_mult_f32(a.effective_rdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        row[12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        row[13] = dmg_avg.clamp(0.0, 2.0);
        row[14] = if a.is_2h() { 1.0 } else { 0.0 };
        row[15] = if a.is_ranged() { 1.0 } else { 0.0 };
        row[16] = if a.has_shield() { 1.0 } else { 0.0 };
        row[17] = if a.is_undead() { 1.0 } else { 0.0 };
        row[18] = if a.is_chief() { 1.0 } else { 0.0 };
        row[19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        row[20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        row[21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        row[22] = if a.is_rooted() { 1.0 } else { 0.0 };
        row[23] = if a.is_stunned() { 1.0 } else { 0.0 };
        row[24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        row[25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        row[26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        row[27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        row[28] = (a.morale as f32) / 5.0;
        row[29] = zoc_n;
        row[30] = lvl_n;
        row[31] = (d_c as f32 / 15.0).min(1.5);
        row[32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        row[33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        row[34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        row[35] = if can_use_recover(a) { 1.0 } else { 0.0 };
        row[36] = 0.0;
        row[37] = 0.0;
        row[38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        row[39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || a.spider_poison_turns > 0 || a.corpse_poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };
        fill_gen82_synergy_cols(&pub_s, uid, turn_rel_map[uid.min(MAX_ACTORS - 1)], &mut row[40..46]);
        fill_gen84_public_cols(&pub_s, uid, &mut row[46..54]);
        fill_gen88_public_cols(&pub_s, uid, &mut row[54..60]);
        fill_gen90_public_cols(&pub_s, uid, &pin_unacted, &pin_acted, &mut row[60..68]);
        ent.extend_from_slice(&row);
        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
            ally_tiles.push(a.tile);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            foe_tiles.push(a.tile);
        }
    }

    // Symmetric min frontline distance between Side-0 and Side-1 (100% invariant under swap!)
    let mut min_front_d = 20.0f32;
    for &at in &ally_tiles {
        for &ft in &foe_tiles {
            let d = pub_s.map.tile_dist(at, ft) as f32;
            if d < min_front_d { min_front_d = d; }
        }
    }

    // Visible corpses (up to 8, side-neutral; omitted in pure living battles with no corpse mechanics)
    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    if battle_has_corpse_mechanics(&pub_s) {
        for t in 0..pub_s.map.n_tiles {
            if pub_s.corpse_tile[t] != 0 {
                let mut adj_any = if pub_s.occ_actor[t] >= 0 { 1i32 } else { 0i32 };
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[t][dir];
                    if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 { adj_any += 1; }
                }
                let val = adj_any * 120 + (pub_s.corpse_max_hp[t] as i32) + (pub_s.corpse_armor[t] as i32) / 2;
                vis_corpses.push((t as i16, val));
            }
        }
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let ctu = ct as usize;
        let tx = pub_s.map.pos_x[ctu] as f32;
        let ty = pub_s.map.pos_y[ctu] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round();
        let mut row = [0.0f32; F_ENT];
        row[3] = (pub_s.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        row[4] = (pub_s.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        row[29] = if pub_s.occ_actor[ctu] >= 0 { 1.0 } else { 0.0 };
        row[30] = (pub_s.map.levels[ctu] as f32 - rl) / 3.0;
        row[31] = (d_c / 15.0).min(1.5);
        row[36] = 1.0;
        row[51] = corpse_denial_feat(&pub_s, ctu);
        row[61] = if (pub_s.corpse_tile[ctu] & CORPSE_PRESENT) != 0
            && pub_s.uc_infections.iter().any(|&(it, _)| it == ct)
        {
            1.0
        } else {
            0.0
        };
        ent.extend_from_slice(&row);
        tok_meta.push((ct, 2, 0, 0));
    }

    // Key high-ground / chokepoint terrain tokens (up to 8, side-neutral)
    let mut key_tiles: Vec<(i16, f32, u8)> = Vec::new();
    for t in 0..pub_s.map.n_tiles {
        if pub_s.map.static_blocked[t] != 0 { continue; }
        let tx = pub_s.map.pos_x[t] as f32;
        let ty = pub_s.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = pub_s.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = pub_s.map.neighbors[t][dir];
            if nb < 0 || pub_s.map.static_blocked[nb as usize] != 0 { adj_blk += 1; }
        }
        if lvl >= 1 || adj_blk >= 2 {
            key_tiles.push((t as i16, (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    let mut picked_t: Vec<i16> = Vec::with_capacity(MAX_NN_TERRAIN);
    for &(tt, _, adj_blk) in &key_tiles {
        if picked_t.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_t.iter().any(|&pt| pub_s.map.tile_dist(pt, tt) <= 1) { continue; }
        picked_t.push(tt);
        let ttu = tt as usize;
        let tx = pub_s.map.pos_x[ttu] as f32;
        let ty = pub_s.map.pos_y[ttu] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round();
        let mut row = [0.0f32; F_ENT];
        row[29] = (adj_blk as f32) / 4.0;
        row[30] = (pub_s.map.levels[ttu] as f32 - rl) / 3.0;
        row[31] = (d_c / 15.0).min(1.5);
        row[32] = if pub_s.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        row[33] = if pub_s.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        row[37] = 1.0;
        row[62] = raw_tile_hazard_norm(pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, tt);
        ent.extend_from_slice(&row);
        tok_meta.push((tt, 2, 0, 0));
    }

    if tok_meta.is_empty() {
        ent.extend_from_slice(&[0.0f32; F_ENT]);
        tok_meta.push((0, 2, 0, 0));
    }
    let n_ent = tok_meta.len().min(MAX_NN_ENTITIES);
    let mut geom = Vec::<i8>::with_capacity(n_ent * 6);
    let mut los_u64 = vec![0u64; n_ent];
    for i in 0..n_ent {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let tu = (ti.max(0) as usize).min(pub_s.map.n_tiles.saturating_sub(1));
        geom.push(pub_s.map.pos_x[tu].clamp(-127, 127) as i8);
        geom.push(pub_s.map.pos_y[tu].clamp(-127, 127) as i8);
        geom.push(pub_s.map.levels[tu].clamp(-127, 127));
        geom.push(si as i8);
        geom.push(min_ri.clamp(0, 15) as i8);
        geom.push(max_ri.clamp(0, 15) as i8);
        let mut mask = 0u64;
        if let Some(cache) = parent_los {
            let pi = if ti >= 0 && (ti as usize) < MAX_TILES { cache.tile_to_idx[ti as usize] } else { -1 };
            if pi >= 0 {
                let p_row = cache.los_u64[pi as usize];
                for j in 0..n_ent {
                    let tj = tok_meta[j].0;
                    let pj = if tj >= 0 && (tj as usize) < MAX_TILES { cache.tile_to_idx[tj as usize] } else { -1 };
                    if pj >= 0 {
                        if ((p_row >> (pj as usize)) & 1) != 0 {
                            mask |= 1u64 << j;
                        }
                    } else {
                        let d = pub_s.map.tile_dist(ti, tj);
                        if d <= 9 && has_los(&pub_s.map, ti, tj) {
                            mask |= 1u64 << j;
                        }
                    }
                }
            } else {
                for j in 0..n_ent {
                    let tj = tok_meta[j].0;
                    let d = pub_s.map.tile_dist(ti, tj);
                    if d <= 9 && has_los(&pub_s.map, ti, tj) {
                        mask |= 1u64 << j;
                    }
                }
            }
        } else {
            for j in 0..n_ent {
                let tj = tok_meta[j].0;
                let d = pub_s.map.tile_dist(ti, tj);
                if d <= 9 && has_los(&pub_s.map, ti, tj) {
                    mask |= 1u64 << j;
                }
            }
        }
        los_u64[i] = mask;
    }

    let out_cache = ParentLosCache::from_tokens(&tok_meta[..n_ent], &los_u64);

    let mut glob = [0.0f32; F_GLOBAL];
    glob[0] = (pub_s.round as f32 / 15.0).min(1.5);
    glob[1] = if pub_s.map.is_night { 1.0 } else { 0.0 };
    glob[2] = my_alive / 16.0;
    glob[3] = foe_vis / 16.0;
    glob[4] = my_ranged / 8.0;
    glob[5] = foe_ranged / 8.0;
    glob[6] = my_hp_s / my_alive.max(1.0);
    glob[7] = foe_hp_s / foe_vis.max(1.0);
    glob[8] = my_arm_s / my_alive.max(1.0);
    glob[9] = foe_arm_s / foe_vis.max(1.0);
    glob[10] = (min_front_d / 15.0).min(1.5);
    glob[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);
    glob[12] = (n_vis_corpses_total / 8.0).min(2.0);
    glob[13] = 0.0; // Strictly oath-agnostic for exact antisymmetry!
    glob[14] = my_hg_n / my_alive.max(1.0);
    glob[15] = foe_hg_n / foe_vis.max(1.0);

    (CompactBoardState { n_ent: n_ent as u8, ent, geom, los_u64, glob }, out_cache)
}

/// Write bit-exact pairwise features `[ni, ni, 8]` directly into a strided destination `[n_max, n_max, 8]` buffer
/// with ZERO intermediate heap allocations! Matches PyTorch GPU `reconstruct_pair_from_compact()` to `< 1e-6`.
#[inline]
pub fn write_pair_from_compact_strided(
    geom: &[i8],
    los_u64: &[u64],
    ni: usize,
    n_max: usize,
    dst: &mut [f32],
) {
    for i in 0..ni {
        let xi = geom[i * 6] as i32;
        let yi = geom[i * 6 + 1] as i32;
        let li = geom[i * 6 + 2] as f32;
        let si = geom[i * 6 + 3];
        let min_ri = geom[i * 6 + 4] as i32;
        let max_ri = geom[i * 6 + 5] as i32;
        let los_m = los_u64[i];
        let q1 = xi;
        let r1 = yi - (xi >> 1);
        let row_off = i * n_max * F_PAIR;
        for j in 0..ni {
            let xj = geom[j * 6] as i32;
            let yj = geom[j * 6 + 1] as i32;
            let lj = geom[j * 6 + 2] as f32;
            let sj = geom[j * 6 + 3];
            let dq = q1 - xj;
            let dr = r1 - (yj - (xj >> 1));
            let d = (dq.abs() + dr.abs() + (dq + dr).abs()) >> 1;
            let off = row_off + j * F_PAIR;
            dst[off + 0] = (d as f32 / 15.0).min(1.5);
            dst[off + 1] = ((xj - xi) as f32 / 20.0).clamp(-1.0, 1.0);
            dst[off + 2] = ((yj - yi) as f32 / 20.0).clamp(-1.0, 1.0);
            dst[off + 3] = ((lj - li) / 3.0).clamp(-1.0, 1.0);
            dst[off + 4] = if d == 1 { 1.0 } else { 0.0 };
            dst[off + 5] = if ((los_m >> j) & 1) != 0 { 1.0 } else { 0.0 };
            dst[off + 6] = if si == 2 || sj == 2 { 0.0 } else if si == sj { 1.0 } else { -1.0 };
            dst[off + 7] = if si < 2 && sj < 2 && d >= min_ri && d <= max_ri { 1.0 } else { 0.0 };
        }
    }
}

/// Bit-exact pairwise feature reconstruction `[n_ent, n_ent, 8]` from compact `(geom, los_u64)`.
pub fn rebuild_pair_from_compact(geom: &[i8], los_u64: &[u64], n_ent: usize) -> Vec<f32> {
    let mut pair = vec![0.0f32; n_ent * n_ent * F_PAIR];
    write_pair_from_compact_strided(geom, los_u64, n_ent, n_ent, &mut pair);
    pair
}

/// Shared Rust True Afterstate forward simulator (`< 10 microseconds` per candidate!).
/// Identical between Phase 3 training shard generation AND RTX 4090 ONNX real-time inference -> ZERO train/serve skew!
/// When `expected_afterstate` is `true`, stochastic attacks resolve via deterministic expected hit/bodypart HP & armor loss
/// (eliminating single-seed miss/headshot lottery noise in neural prior boards while leaving MCTS/CRN rollouts 100% stochastic).
pub fn compute_afterstate_rs(
    base: &FlatBattleState,
    root_uid: usize,
    cand: &CandidateAction,
    fallback_regime: u8,
    det_seed: u64,
    mode_macro: bool,
    expected_afterstate: bool,
) -> FlatBattleState {
    let mut s = base.fast_clone(det_seed);
    s.expected_afterstate_mode = expected_afterstate;
    if mode_macro {
        let rg = cand.kind.saturating_sub(20).min(3);
        let target_r = s.round.saturating_add(1);
        let _ = playout_battle(&mut s, rg, REGIME_DEFAULT, target_r, det_seed);
        s.expected_afterstate_mode = false;
        return s;
    }
    if root_uid < s.n_actors && s.actors[root_uid].alive() {
        let act_rg = if s.actors[root_uid].side == 0 { fallback_regime } else { REGIME_DEFAULT };
        sync_actor_rng(&mut s, det_seed, root_uid);
        let res = execute_candidate_rs(&mut s, root_uid, cand, act_rg);
        if res == 2 {
            wait_actor_turn(&mut s, root_uid);
        } else if res == 0 {
            s.actors[root_uid].is_turn_done = 1;
            on_actor_turn_end(&mut s, root_uid);
        } else {
            finish_popped_actor_turn(&mut s, root_uid, act_rg, det_seed);
        }
    }
    s.expected_afterstate_mode = false;
    s
}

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
                    if b.actors[uid].side == 0 && (b.actors[uid].ap >= 4 || b.actors[uid].can_second_wind_wait()) {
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
                                        is_macro: 0,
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
                    let is_sample_side = b.actors[uid].side == 0 || is_mirror_s1_sample;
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
                                        is_macro: 0,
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
                        && b.actors[uid].tiles_moved == 0
                        && b.actors[uid].used_skill == 0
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
                                            let mut scored = None;
                                            if let Some(cell) = active_head_cell().get() {
                                                if let Ok(guard) = cell.lock() {
                                                    if let Some(head) = guard.as_ref() {
                                                        let h_post_slices: Vec<&[f32]> = (0..k).map(|ci| &emb[(1 + ci) * d_m..(2 + ci) * d_m]).collect();
                                                        scored = Some(head.score_candidates_set_phase(
                                                            &emb[..d_m],
                                                            &h_post_slices,
                                                            &cand_feats_full[..k * F_CAND],
                                                            vr[0].tanh(),
                                                            &v_posts,
                                                            aux_posts,
                                                            g_open,
                                                        ));
                                                    }
                                                }
                                            }
                                            scored.unwrap_or_else(|| v_posts.clone())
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
        && active_head_cell()
            .get()
            .and_then(|m| m.lock().ok().map(|g| g.is_some()))
            .unwrap_or(false)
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

/// Load `gen79_afterstate_head.bin` (magic `0x47373949` = "G79I").
pub fn load_afterstate_head_file(path: &str) -> Result<String, String> {
    let (head, msg) = parse_afterstate_head_file(path)?;
    let cell = AFTERSTATE_HEAD.get_or_init(|| Mutex::new(None));
    *cell.lock().map_err(|_| "head lock poisoned")? = Some(head);
    Ok(msg)
}

/// Load secondary `afterstate_head.bin` into slot 1 for single-GPU-process Head-to-Head Fair Mirror.
pub fn load_afterstate_head_alt_file(path: &str) -> Result<String, String> {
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
    let tot = states.len();
    if tot == 0 {
        return Ok(Vec::new());
    }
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

        let (_, v_raw, _) = ort_eval::eval_afterstate_batch(&ent_both, &pair_both, &glob_both, 2 * c, n_max)?;
        for i in 0..c {
            out.push((0.5f32 * (v_raw[i] - v_raw[c + i])).tanh());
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
    let (raw_cands, cand_feats, n_valid) = extract_public_cands_meta_view(view, root_uid, cands_override, mode_macro);
    let k = n_valid.min(MAX_NN_CANDS);
    let cands = raw_cands[..k].to_vec();
    if k == 0 {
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
            let sp = compute_afterstate_rs(base_ref, root_uid, c, fallback_regime, det_seed, mode_macro, use_exp_afterstate);
            extract_compact_board_cached(&sp, Some(&pre_los_cache)).0
        })
        .collect();
    boards.extend(posts);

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
    let v_pre_anti = if has_pre_swap && v_raw.len() > bsz {
        (0.5f32 * (v_raw[0] - v_raw[bsz])).tanh()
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

    let cell = active_head_cell().get().ok_or_else(|| "afterstate head not loaded".to_string())?;
    let guard = cell.lock().map_err(|_| "head lock poisoned")?;
    let head = guard.as_ref().ok_or_else(|| "afterstate head is None".to_string())?;
    let h_pre = &emb_flat[0..d_model];
    let h_post_slices: Vec<&[f32]> = (0..k).map(|ci| &emb_flat[(1 + ci) * d_model..(2 + ci) * d_model]).collect();
    let g_open = compute_g_open_from_compact(&boards[0].ent, boards[0].n_ent as usize, &boards[0].glob);
    let logits = head.score_candidates_set_phase(h_pre, &h_post_slices, &cand_feats[..k * F_CAND], v_pre_1b, &v_posts, &aux_posts, g_open);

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
            let sp = compute_afterstate_rs(pub_s, root_uid, c, fallback_regime, det_seed, mode_macro, use_exp_afterstate);
            extract_compact_board_cached(&sp, Some(&pre_los_cache)).0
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
    let v_pre_anti = if has_pre_swap && v_raw.len() > bsz {
        (0.5f32 * (v_raw[0] - v_raw[bsz])).tanh()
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

    let cell = active_head_cell().get().ok_or_else(|| "afterstate head not loaded".to_string())?;
    let guard = cell.lock().map_err(|_| "head lock poisoned")?;
    let head = guard.as_ref().ok_or_else(|| "afterstate head is None".to_string())?;
    let h_pre = &emb_flat[0..d_model];
    let h_post_slices: Vec<&[f32]> = (0..k).map(|ci| &emb_flat[(1 + ci) * d_model..(2 + ci) * d_model]).collect();
    let g_open = compute_g_open_from_compact(&boards[0].ent, boards[0].n_ent as usize, &boards[0].glob);
    let logits = head.score_candidates_set_phase(h_pre, &h_post_slices, &cand_feats[..k * F_CAND], v_pre_1b, &v_posts, &aux_posts, g_open);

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
fn batch_eval_afterstate_priors_ort(
    reqs: &[(&FlatBattleState, usize, &[CandidateAction], bool)],
) -> Option<Vec<Vec<f32>>> {
    let n_req = reqs.len();
    if n_req == 0 {
        return Some(Vec::new());
    }
    let use_exp_afterstate = effective_expected_afterstate_prior();
    let per_req: Vec<(Vec<CompactBoardState>, Vec<f32>, usize)> = reqs
        .par_iter()
        .map(|&(st, uid, cands, is_min)| {
            let k = cands.len().min(MAX_NN_CANDS);
            let st_use = if is_min {
                let mut fl = st.fast_clone(0);
                fl.flip_perspective();
                Some(fl)
            } else {
                None
            };
            let sref = st_use.as_ref().unwrap_or(st);
            let view = PublicBoardView::from_state(sref);
            let (_, cand_feats, _) = extract_public_cands_meta_view(&view, uid, Some(&cands[..k]), false);
            let det_seed = ((sref.round as u64).wrapping_mul(1_000_003)) ^ ((uid as u64).wrapping_mul(9176)) ^ 0x5A5A_7979;
            let mut boards = Vec::with_capacity(1 + k);
            let (pre_b, pre_los_cache) = extract_compact_board_view(&view, None);
            boards.push(pre_b);
            let base_pub = view.as_public_state_for_cands();
            let base_ref = base_pub.as_ref();
            for c in &cands[..k] {
                let sp = compute_afterstate_rs(base_ref, uid, c, REGIME_DEFAULT, det_seed, false, use_exp_afterstate);
                boards.push(extract_compact_board_cached(&sp, Some(&pre_los_cache)).0);
            }
            (boards, cand_feats[..k * F_CAND].to_vec(), k)
        })
        .collect();

    // Zero-copy ownership move into `all_boards` (no `extend_from_slice` heap Vec deep-cloning!)
    let mut all_boards: Vec<CompactBoardState> = Vec::with_capacity(n_req * 8);
    let mut cand_feats_vec: Vec<Vec<f32>> = Vec::with_capacity(n_req);
    let mut offsets: Vec<(usize, usize)> = Vec::with_capacity(n_req);
    for (boards, cf, k) in per_req {
        let start = all_boards.len();
        all_boards.extend(boards);
        offsets.push((start, k));
        cand_feats_vec.push(cf);
    }
    let tot_b = all_boards.len();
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

    let cell = active_head_cell().get()?;
    let guard = cell.lock().ok()?;
    let head = guard.as_ref()?;
    let temp = 1.25f32;
    let mut out = Vec::with_capacity(n_req);
    for (ri, &(start, k)) in offsets.iter().enumerate() {
        let h_pre = &emb_all[start * d_model..(start + 1) * d_model];
        let v_pre = val_all[start];
        let cf_all = &cand_feats_vec[ri];
        let h_post_slices: Vec<&[f32]> = (0..k)
            .map(|ci| &emb_all[(start + 1 + ci) * d_model..(start + 2 + ci) * d_model])
            .collect();
        let v_posts = &val_all[start + 1..start + 1 + k];
        let ax_posts = &aux_all[(start + 1) * aux_dim..(start + 1 + k) * aux_dim];
        let g_open = compute_g_open_from_compact(&all_boards[start].ent, all_boards[start].n_ent as usize, &all_boards[start].glob);
        let logits = head.score_candidates_set_phase(h_pre, &h_post_slices, cf_all, v_pre, v_posts, ax_posts, g_open);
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
    Some(out)
}

#[cfg(test)]
mod contact_coverage_tests {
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
        let d0 = descend_stage2_symmetric(&pub_root, root_uid, 0, &base_c, 0, 1234567);
        let da = descend_stage2_symmetric(&pub_root, root_uid, 1, &dup_c, 0, 1234567);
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
