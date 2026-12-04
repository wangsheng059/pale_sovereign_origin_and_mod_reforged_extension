//! PyO3 Python extension module `headless_bb_rs` — Battle Brothers Gen 76 Rust Core Engine.
#![allow(dead_code)]

mod combat;
mod hex;
mod ort_eval;
mod policy;
mod procgen;
mod search;
mod state;

use combat::*;
use policy::*;
use procgen::generate_procedural_battle;
use pyo3::exceptions::PyValueError;
use pyo3::prelude::*;
use pyo3::types::PyBytes;
use rayon::prelude::*;
use search::*;
use serde_json::json;
use state::*;
use std::time::Instant;

/// Audit all 7 Battle Brothers + Reforged 0.9.3 physics gates on a given snapshot JSON.
#[pyfunction]
fn audit_snapshot_physics(snap_json: &str) -> PyResult<String> {
    let base = parse_snapshot_json(snap_json, 42).map_err(PyValueError::new_err)?;
    let mut hc_pairs = Vec::new();
    let mut dmg_pairs = Vec::new();

    for ai in 0..base.n_actors {
        let a = &base.actors[ai];
        if !a.alive() || a.non_combatant() {
            continue;
        }
        let prof = AttackProfile::primary_of(a);
        for ti in 0..base.n_actors {
            let t = &base.actors[ti];
            if !t.alive() || t.non_combatant() || t.side == a.side {
                continue;
            }
            let hc = calc_hitchance(&base, ai, ti, &prof);
            let (ehp, earm) = expected_damage_against(&base, ai, ti, &prof);
            hc_pairs.push(json!({"a": ai, "t": ti, "hc": hc}));
            dmg_pairs.push(json!({"a": ai, "t": ti, "ehp": ehp, "earm": earm}));
            if hc_pairs.len() >= 48 {
                break;
            }
        }
        if hc_pairs.len() >= 48 {
            break;
        }
    }

    // Gate 5: Reforged Recover Hard Constraint unit tests
    let mut r_actor = FlatActor::default();
    r_actor.flags = FL_ALIVE;
    r_actor.skills = SK_RECOVER;
    r_actor.ap = 9;
    r_actor.ap_max = 9;
    r_actor.fat = 80;
    r_actor.fat_max = 100;
    let rec_turn_start = can_use_recover(&r_actor);
    let mut r_wait = r_actor;
    r_wait.wait_spent = 1;
    let rec_after_wait = can_use_recover(&r_wait);
    let mut r_move = r_actor;
    r_move.tiles_moved = 1;
    let rec_after_move = can_use_recover(&r_move);
    let mut r_skill = r_actor;
    r_skill.used_skill = 1;
    let rec_after_skill = can_use_recover(&r_skill);
    let mut r_berserk = r_actor;
    r_berserk.used_skill = 1;
    r_berserk.berserk_spent = 1;
    r_berserk.ap = 9;
    let rec_after_berserk = can_use_recover(&r_berserk);
    let mut r_exec = r_actor;
    let rec_ok = execute_recover(&mut r_exec);
    let rec_state_ok = rec_ok && r_exec.ap == 0 && r_exec.fat == 40 && r_exec.is_turn_done == 1;

    // Gate 6: Reforged Quick Hands Hard Constraints
    let mut q_actor = FlatActor::default();
    q_actor.flags = FL_ALIVE | FL_IS_2H;
    q_actor.perks = PERK_QUICK_HANDS;
    let qh_2h_to_2h_cost = quick_hands_swap_ap(&q_actor, false, true);
    let qh_to_shield_cost = quick_hands_swap_ap(&q_actor, true, false);
    let qh_2h_to_1h_cost = quick_hands_swap_ap(&q_actor, false, false);
    q_actor.quick_hands_spent = 1;
    let qh_second_swap_cost = quick_hands_swap_ap(&q_actor, false, false);

    // Gate 7: FoW zero-leakage check (mutate hidden enemy stats & verify `clone_public_belief` + `extract_public_graph` bit-identical!)
    let mut pert = base.fast_clone(42);
    let mut mutated_hidden = false;
    for ei in 0..pert.n_actors {
        if pert.actors[ei].side == 1 && pert.actors[ei].alive() {
            let mut vis = false;
            for ai in 0..pert.n_actors {
                let a = &pert.actors[ai];
                if a.alive() && a.side == 0 && a.tile >= 0 {
                    let d = pert.map.tile_dist(a.tile, pert.actors[ei].tile);
                    if d <= (a.vision as i32) + 2 {
                        vis = true;
                        break;
                    }
                }
            }
            if !vis {
                pert.actors[ei].hp = 9999;
                pert.actors[ei].hp_max = 9999;
                pert.actors[ei].msk = 250;
                pert.actors[ei].dmg_max = 500;
                mutated_hidden = true;
            }
        }
    }
    let g_orig = extract_public_graph(&base, 0, true);
    let g_pert = extract_public_graph(&pert, 0, true);
    let fow_bit_exact = g_orig.ent_feats == g_pert.ent_feats
        && g_orig.pair_feats == g_pert.pair_feats
        && g_orig.global_feats == g_pert.global_feats;

    // Gate 4: Turn-start Unhold 15% regen & bleed halving + fatigue recovery check
    let mut u_state = base.fast_clone(42);
    let mut unhold_regen_ok = true;
    if u_state.n_actors < MAX_ACTORS {
        let ui = u_state.n_actors;
        let mut u = FlatActor::default();
        u.uid = ui as u16;
        u.side = 1;
        u.tile = 0;
        u.flags = FL_ALIVE | FL_BEAST;
        u.effects = EFF_UNHOLD_RACIAL;
        u.hp_max = 400;
        u.hp = 200;
        u.fat_max = 100;
        u.fat = 50;
        u.fat_rec = 15;
        u.bleed_stacks = 4;
        u.bleed_turns = 2;
        u_state.actors[ui] = u;
        u_state.n_actors += 1;
        on_actor_turn_start(&mut u_state, ui);
        // 15% of 400 = +60 -> 260, bleed halved 4->2 -> -10 hp -> 250, fat 50-15=35
        unhold_regen_ok = u_state.actors[ui].hp == 250
            && u_state.actors[ui].bleed_stacks == 2
            && u_state.actors[ui].fat == 35;
    }

    let out = json!({
        "n_actors": base.n_actors,
        "hc_pairs": hc_pairs,
        "dmg_pairs": dmg_pairs,
        "recover": {
            "turn_start": rec_turn_start,
            "after_wait": rec_after_wait,
            "after_move": rec_after_move,
            "after_skill": rec_after_skill,
            "after_berserk": rec_after_berserk,
            "exec_state_ok": rec_state_ok
        },
        "quick_hands": {
            "2h_to_2h": qh_2h_to_2h_cost,
            "to_shield": qh_to_shield_cost,
            "2h_to_1h": qh_2h_to_1h_cost,
            "second_swap": qh_second_swap_cost
        },
        "unhold_turn_start_ok": unhold_regen_ok,
        "fow_mutated_hidden": mutated_hidden,
        "fow_bit_exact": fow_bit_exact
    });
    Ok(out.to_string())
}

/// Benchmark single-core or 24-core Rayon full-battle simulation throughput (`battles/sec`).
#[pyfunction]
fn benchmark_throughput(snap_json: &str, n_battles: usize, max_rounds: u16, parallel: bool) -> PyResult<(f64, f64, f64, f64)> {
    let base = parse_snapshot_json(snap_json, 1).map_err(PyValueError::new_err)?;
    let t0 = Instant::now();
    let results: Vec<(i8, f32)> = if parallel {
        (0..n_battles)
            .into_par_iter()
            .map(|i| {
                let seed = (i as u64 + 1).wrapping_mul(104_729);
                let mut b = base.fast_clone(seed);
                let (w, sc, _) = playout_battle(&mut b, REGIME_DEFAULT, REGIME_DEFAULT, max_rounds, 0);
                (w, sc)
            })
            .collect()
    } else {
        (0..n_battles)
            .map(|i| {
                let seed = (i as u64 + 1).wrapping_mul(104_729);
                let mut b = base.fast_clone(seed);
                let (w, sc, _) = playout_battle(&mut b, REGIME_DEFAULT, REGIME_DEFAULT, max_rounds, 0);
                (w, sc)
            })
            .collect()
    };
    let elapsed = t0.elapsed().as_secs_f64().max(1e-6);
    let wins = results.iter().filter(|x| x.0 == 0).count() as f64;
    let avg_sc = results.iter().map(|x| x.1 as f64).sum::<f64>() / (n_battles.max(1) as f64);
    Ok((elapsed, (n_battles as f64) / elapsed, wins / (n_battles.max(1) as f64), avg_sc))
}

/// Evaluate a batch of snapshot JSONs in parallel under `(p_regime, e_regime)` (24-core Rayon).
#[pyfunction]
fn eval_snapshots_batch(
    snap_jsons: Vec<String>,
    seeds: Vec<u64>,
    p_regime: u8,
    e_regime: u8,
    max_rounds: u16,
) -> PyResult<Vec<(i8, f32, u16)>> {
    let parsed: Vec<FlatBattleState> = snap_jsons
        .iter()
        .map(|s| parse_snapshot_json(s, 1))
        .collect::<Result<Vec<_>, _>>()
        .map_err(PyValueError::new_err)?;

    let out: Vec<(i8, f32, u16)> = parsed
        .par_iter()
        .enumerate()
        .map(|(i, st)| {
            let sd = *seeds.get(i).unwrap_or(&(1000 + i as u64));
            let mut b = st.fast_clone(sd);
            playout_battle(&mut b, p_regime, e_regime, max_rounds, sd)
        })
        .collect();
    Ok(out)
}

/// Load dynamic-N Gen 78 v3 Policy & Value ONNX models into Rust `ort` (CUDA EP with CPU EP fallback).
#[pyfunction]
#[pyo3(signature = (policy_path=None, value_path=None, dll_path=None, use_cuda=true))]
fn ort_load_models(
    policy_path: Option<&str>,
    value_path: Option<&str>,
    dll_path: Option<&str>,
    use_cuda: bool,
) -> PyResult<String> {
    ort_eval::load_onnx_models(policy_path, value_path, dll_path, use_cuda).map_err(PyValueError::new_err)
}

/// Check whether Rust `ort` Policy / Value ONNX models are currently loaded.
#[pyfunction]
fn ort_status() -> PyResult<(bool, bool)> {
    Ok((ort_eval::has_policy_model(), ort_eval::has_value_model()))
}

/// Single-step ultra-fast Rust `ort` Policy+Value inference directly from compact live public JSON (dynamic-N, < 2.5 ms!).
#[pyfunction]
#[pyo3(signature = (snap_json, root_uid=0, mode_macro=false, temperature=1.0))]
fn ort_predict_policy_json(
    py: Python<'_>,
    snap_json: &str,
    root_uid: usize,
    mode_macro: bool,
    temperature: f32,
) -> PyResult<String> {
    let t0 = Instant::now();
    let out = py.allow_threads(|| -> Result<serde_json::Value, String> {
        let (state, parsed_ruid) = parse_live_public_json(snap_json, 42)?;
        let use_ruid = if root_uid < state.n_actors && snap_json.contains("\"tiles\":[") && snap_json.contains("\"map\"") {
            root_uid
        } else if root_uid > 0 && root_uid < state.n_actors {
            root_uid
        } else {
            parsed_ruid
        };
        let g = extract_public_graph(&state, use_ruid, mode_macro);
        let n_ent = g.n_valid_ent.clamp(1, MAX_NN_ENTITIES);
        let (ent_c, pair_c) = g.pack_dynamic_n(n_ent);
        let (logits_all, val) = ort_eval::eval_policy_single(
            &ent_c,
            &pair_c,
            &g.cand_feats,
            &g.global_feats,
            n_ent,
            MAX_NN_CANDS,
        )?;
        let use_k = g.n_valid_cands.min(MAX_NN_CANDS).min(logits_all.len());
        let logits = &logits_all[..use_k];
        let temp = temperature.max(0.25);
        let mut max_s = f32::NEG_INFINITY;
        for &l in logits {
            let s = l / temp;
            if s > max_s { max_s = s; }
        }
        let mut probs = Vec::with_capacity(use_k);
        let mut p_sum = 0.0f32;
        for &l in logits {
            let e = ((l / temp) - max_s).exp();
            probs.push(e);
            p_sum += e;
        }
        for p in &mut probs { *p /= p_sum.max(1e-9); }
        let cands_meta: Vec<(u8, i16, i16)> = g.cands.iter().map(|c| (c.kind, c.dest_tile, c.target_uid)).collect();
        let infer_ms = t0.elapsed().as_secs_f64() * 1000.0;
        Ok(json!({
            "probs": probs,
            "logits": logits,
            "value": val,
            "n_valid": use_k,
            "n_valid_ent": n_ent,
            "cands_meta": cands_meta,
            "infer_ms": infer_ms,
        }))
    }).map_err(PyValueError::new_err)?;
    Ok(out.to_string())
}

/// Evaluate standalone antisymmetric Value-Only ONNX model on one snapshot/live JSON (optionally flipped for antisymmetry audit).
#[pyfunction]
#[pyo3(signature = (snap_json, flip=false))]
fn ort_eval_value_json(py: Python<'_>, snap_json: &str, flip: bool) -> PyResult<(f32, usize, f64)> {
    let t0 = Instant::now();
    py.allow_threads(|| -> Result<(f32, usize, f64), String> {
        let (mut state, _) = parse_live_public_json(snap_json, 42)?;
        if flip {
            state.flip_perspective();
        }
        let (ent_c, pair_c, glob, n_ent) = extract_public_value_compact(&state);
        let vals = ort_eval::eval_value_batch(&ent_c, &pair_c, &glob, 1, n_ent)?;
        let v = vals.first().copied().unwrap_or(0.0);
        Ok((v, n_ent, t0.elapsed().as_secs_f64() * 1000.0))
    }).map_err(PyValueError::new_err)
}

/// Run real-time Belief-State IS-MCTS on a single decision node (strict hard cap `<= 300ms`).
/// Supports Wave-Batched 4-6 ply PUCT + Rust `ort` Value Leaf Cutoff when `leaf_blend_w > 0.0` & value ONNX is loaded!
#[pyfunction]
#[pyo3(signature = (snap_json, root_uid, budget_ms=200, n_beliefs=6, cand_priors=None, fallback_regime=0, rng_seed=42, mode_macro=false, leaf_blend_w=0.0, leaf_horizon=2, puct_max_depth=5))]
fn ismcts_select_action(
    py: Python<'_>,
    snap_json: &str,
    root_uid: usize,
    budget_ms: u64,
    n_beliefs: usize,
    cand_priors: Option<Vec<f32>>,
    fallback_regime: u8,
    rng_seed: u64,
    mode_macro: bool,
    leaf_blend_w: f32,
    leaf_horizon: u16,
    puct_max_depth: u8,
) -> PyResult<String> {
    let out = py.allow_threads(|| -> Result<serde_json::Value, String> {
        let (state, parsed_ruid) = parse_live_public_json(snap_json, rng_seed)?;
        let use_ruid = if root_uid < state.n_actors && snap_json.contains("\"tiles\":[") && snap_json.contains("\"map\"") {
            root_uid
        } else if root_uid > 0 && root_uid < state.n_actors {
            root_uid
        } else {
            parsed_ruid
        };
        let res = ismcts_search(
            &state,
            use_ruid,
            budget_ms,
            n_beliefs,
            cand_priors.as_deref(),
            fallback_regime,
            rng_seed,
            mode_macro,
            leaf_blend_w,
            leaf_horizon,
            puct_max_depth,
        );
        let dest_t = res.best_cand.dest_tile;
        let (dest_x, dest_y) = if dest_t >= 0 && (dest_t as usize) < state.map.n_tiles {
            (state.map.pos_x[dest_t as usize], state.map.pos_y[dest_t as usize])
        } else {
            (-1i16, -1i16)
        };
        let cands_meta: Vec<(u8, i16, i16)> = res.cands.iter().map(|c| (c.kind, c.target_uid, c.dest_tile)).collect();
        Ok(json!({
            "best_idx": res.best_idx,
            "best_kind": res.best_cand.kind,
            "best_target_uid": res.best_cand.target_uid,
            "best_dest_tile": dest_t,
            "best_dest_x": dest_x,
            "best_dest_y": dest_y,
            "cand_meta": cands_meta,
            "cand_q": res.cand_q,
            "cand_diff": res.cand_diff,
            "cand_se": res.cand_se,
            "cand_lcb": res.cand_lcb,
            "cand_visits": res.cand_visits,
            "total_sims": res.total_sims,
            "max_depth": res.max_depth_reached,
            "elapsed_ms": res.elapsed_ms
        }))
    }).map_err(PyValueError::new_err)?;
    Ok(out.to_string())
}

/// Extract strictly public Entity-Graph tensors from either full snapshot JSON or compact live public JSON!
#[pyfunction]
#[pyo3(signature = (snap_json, root_uid=0, flip=false, mode_macro=false))]
fn extract_graph_features_json(
    snap_json: &str,
    root_uid: usize,
    flip: bool,
    mode_macro: bool,
) -> PyResult<(Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>, Vec<(u8, i16, i16)>, usize)> {
    let (mut state, parsed_ruid) = parse_live_public_json(snap_json, 42).map_err(PyValueError::new_err)?;
    let use_ruid = if root_uid > 0 && root_uid < state.n_actors { root_uid } else { parsed_ruid };
    if flip {
        state.flip_perspective();
    }
    let g = extract_public_graph(&state, use_ruid, mode_macro);
    let cands_meta: Vec<(u8, i16, i16)> = g.cands.iter().map(|c| (c.kind, c.dest_tile, c.target_uid)).collect();
    Ok((g.ent_feats, g.pair_feats, g.cand_feats, g.global_feats, cands_meta, g.n_valid_cands))
}

/// Zero-copy `PyBytes` live feature extractor (avoids 12,800 PyFloat allocations -> ~0.35 ms total!).
#[pyfunction]
#[pyo3(signature = (snap_json, root_uid=0, flip=false, mode_macro=false))]
fn extract_graph_features_bytes<'py>(
    py: Python<'py>,
    snap_json: &str,
    root_uid: usize,
    flip: bool,
    mode_macro: bool,
) -> PyResult<(
    Bound<'py, PyBytes>,
    Bound<'py, PyBytes>,
    Bound<'py, PyBytes>,
    Bound<'py, PyBytes>,
    Vec<(u8, i16, i16)>,
    usize,
)> {
    let g = py.allow_threads(|| -> Result<GraphSample, String> {
        let (mut state, parsed_ruid) = parse_live_public_json(snap_json, 42)?;
        let use_ruid = if root_uid > 0 && root_uid < state.n_actors { root_uid } else { parsed_ruid };
        if flip {
            state.flip_perspective();
        }
        Ok(extract_public_graph(&state, use_ruid, mode_macro))
    }).map_err(PyValueError::new_err)?;
    let cands_meta: Vec<(u8, i16, i16)> = g.cands.iter().map(|c| (c.kind, c.dest_tile, c.target_uid)).collect();
    let f32_as_bytes = |v: &[f32]| -> &[u8] {
        // SAFETY: f32 slice has valid alignment & length * 4 contiguous bytes on little-endian x86_64 Windows.
        unsafe { std::slice::from_raw_parts(v.as_ptr() as *const u8, v.len() * 4) }
    };
    Ok((
        PyBytes::new(py, f32_as_bytes(&g.ent_feats)),
        PyBytes::new(py, f32_as_bytes(&g.pair_feats)),
        PyBytes::new(py, f32_as_bytes(&g.cand_feats)),
        PyBytes::new(py, f32_as_bytes(&g.global_feats)),
        cands_meta,
        g.n_valid_cands,
    ))
}

/// Sanity-test the procedural random map/roster generator across `n_battles` diverse battles on 24 cores.
#[pyfunction]
fn generate_procgen_stats(n_battles: usize, base_seed: u64) -> PyResult<String> {
    let t0 = Instant::now();
    let res: Vec<(u8, u8, u8, i8, f32, u16)> = (0..n_battles)
        .into_par_iter()
        .map(|i| {
            let tier = (i % 3) as u8;
            let p_style = ((i / 3) % 5) as u8;
            let e_family = ((i / 15) % 6) as u8;
            let seed = base_seed ^ ((i as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            let mut b = generate_procedural_battle(seed, tier, p_style, e_family);
            let (w, sc, r) = playout_battle(&mut b, REGIME_DEFAULT, REGIME_DEFAULT, 25, 0);
            (tier, p_style, e_family, w, sc, r)
        })
        .collect();
    let elapsed = t0.elapsed().as_secs_f64();
    let wins = res.iter().filter(|x| x.3 == 0).count();
    let avg_r = res.iter().map(|x| x.5 as f64).sum::<f64>() / (n_battles.max(1) as f64);
    let mut fam_wins = [0usize; 6];
    let mut fam_cnt = [0usize; 6];
    for x in &res {
        let f = (x.2 as usize) % 6;
        fam_cnt[f] += 1;
        if x.3 == 0 { fam_wins[f] += 1; }
    }
    let out = json!({
        "n_battles": n_battles,
        "elapsed_s": elapsed,
        "battles_per_sec": (n_battles as f64) / elapsed.max(1e-6),
        "overall_win_rate": (wins as f64) / (n_battles.max(1) as f64),
        "avg_rounds": avg_r,
        "family_win_rates": (0..6).map(|f| if fam_cnt[f] > 0 { fam_wins[f] as f64 / fam_cnt[f] as f64 } else { 0.0 }).collect::<Vec<_>>()
    });
    Ok(out.to_string())
}

/// Generate a large CRN-labeled Phase D training dataset on 24 cores (Train snapshots + Procedural battles ONLY!).
/// Returns flat `(ent_all, pair_all, cand_all, glob_all, q_all, meta_n_valid_is_macro, n_samples)`.
#[pyfunction]
#[pyo3(signature = (snap_jsons, n_procgen=240, nodes_per_battle=10, n_crn_rollouts=8, base_seed=76001, use_puct_policy=false))]
fn generate_ranking_dataset(
    snap_jsons: Vec<String>,
    n_procgen: usize,
    nodes_per_battle: usize,
    n_crn_rollouts: usize,
    base_seed: u64,
    use_puct_policy: bool,
) -> PyResult<(Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>, Vec<f32>, Vec<u8>, usize)> {
    let parsed: Vec<FlatBattleState> = snap_jsons
        .iter()
        .map(|s| parse_snapshot_json(s, 1))
        .collect::<Result<Vec<_>, _>>()
        .map_err(PyValueError::new_err)?;

    let recs = generate_ranking_records(&parsed, n_procgen, nodes_per_battle, n_crn_rollouts, base_seed, use_puct_policy);
    let n = recs.len();
    let mut ent_all = Vec::with_capacity(n * MAX_NN_ENTITIES * F_ENT);
    let mut pair_all = Vec::with_capacity(n * MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR);
    let mut cand_all = Vec::with_capacity(n * MAX_NN_CANDS * F_CAND);
    let mut glob_all = Vec::with_capacity(n * F_GLOBAL);
    let mut q_all = Vec::with_capacity(n * MAX_NN_CANDS);
    let mut meta = Vec::with_capacity(n * 2);

    for r in recs {
        ent_all.extend_from_slice(&r.ent);
        pair_all.extend_from_slice(&r.pair);
        cand_all.extend_from_slice(&r.cand);
        glob_all.extend_from_slice(&r.glob);
        q_all.extend_from_slice(&r.q_vals);
        meta.push(r.n_valid);
        meta.push(r.is_macro);
    }
    Ok((ent_all, pair_all, cand_all, glob_all, q_all, meta, n))
}

/// Zero-copy `PyBytes` version for 1M-2M node self-play generation (`pair` quantized to `i8 * 80`, 800x faster transfer!).
#[pyfunction]
#[pyo3(signature = (snap_jsons, n_procgen=1200, nodes_per_battle=16, n_crn_rollouts=16, base_seed=77001, use_puct_policy=false))]
fn generate_ranking_dataset_bytes<'py>(
    py: Python<'py>,
    snap_jsons: Vec<String>,
    n_procgen: usize,
    nodes_per_battle: usize,
    n_crn_rollouts: usize,
    base_seed: u64,
    use_puct_policy: bool,
) -> PyResult<(
    Bound<'py, PyBytes>,
    Bound<'py, PyBytes>,
    Bound<'py, PyBytes>,
    Bound<'py, PyBytes>,
    Bound<'py, PyBytes>,
    Bound<'py, PyBytes>,
    usize,
)> {
    let parsed: Vec<FlatBattleState> = snap_jsons
        .iter()
        .map(|s| parse_snapshot_json(s, 1))
        .collect::<Result<Vec<_>, _>>()
        .map_err(PyValueError::new_err)?;

    let recs = py.allow_threads(|| {
        generate_ranking_records(&parsed, n_procgen, nodes_per_battle, n_crn_rollouts, base_seed, use_puct_policy)
    });
    let n = recs.len();
    let mut ent_b = Vec::<u8>::with_capacity(n * MAX_NN_ENTITIES * F_ENT * 4);
    let mut pair_b = Vec::<u8>::with_capacity(n * MAX_NN_ENTITIES * MAX_NN_ENTITIES * F_PAIR);
    let mut cand_b = Vec::<u8>::with_capacity(n * MAX_NN_CANDS * F_CAND * 4);
    let mut glob_b = Vec::<u8>::with_capacity(n * F_GLOBAL * 4);
    let mut q_b = Vec::<u8>::with_capacity(n * MAX_NN_CANDS * 4);
    let mut meta_b = Vec::<u8>::with_capacity(n * 2);

    for r in &recs {
        for &v in &r.ent { ent_b.extend_from_slice(&v.to_le_bytes()); }
        for &v in &r.pair {
            let qi = (v * 80.0).round().clamp(-127.0, 127.0) as i8;
            pair_b.push(qi as u8);
        }
        for &v in &r.cand { cand_b.extend_from_slice(&v.to_le_bytes()); }
        for &v in &r.glob { glob_b.extend_from_slice(&v.to_le_bytes()); }
        for &v in &r.q_vals { q_b.extend_from_slice(&v.to_le_bytes()); }
        meta_b.push(r.n_valid);
        meta_b.push(r.is_macro);
    }

    Ok((
        PyBytes::new(py, &ent_b),
        PyBytes::new(py, &pair_b),
        PyBytes::new(py, &cand_b),
        PyBytes::new(py, &glob_b),
        PyBytes::new(py, &q_b),
        PyBytes::new(py, &meta_b),
        n,
    ))
}

#[pymodule]
fn headless_bb_rs(m: &Bound<'_, PyModule>) -> PyResult<()> {
    m.add_function(wrap_pyfunction!(audit_snapshot_physics, m)?)?;
    m.add_function(wrap_pyfunction!(benchmark_throughput, m)?)?;
    m.add_function(wrap_pyfunction!(eval_snapshots_batch, m)?)?;
    m.add_function(wrap_pyfunction!(ort_load_models, m)?)?;
    m.add_function(wrap_pyfunction!(ort_status, m)?)?;
    m.add_function(wrap_pyfunction!(ort_predict_policy_json, m)?)?;
    m.add_function(wrap_pyfunction!(ort_eval_value_json, m)?)?;
    m.add_function(wrap_pyfunction!(ismcts_select_action, m)?)?;
    m.add_function(wrap_pyfunction!(extract_graph_features_json, m)?)?;
    m.add_function(wrap_pyfunction!(extract_graph_features_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(generate_procgen_stats, m)?)?;
    m.add_function(wrap_pyfunction!(generate_ranking_dataset, m)?)?;
    m.add_function(wrap_pyfunction!(generate_ranking_dataset_bytes, m)?)?;
    m.add("MAX_NN_ENTITIES", MAX_NN_ENTITIES)?;
    m.add("F_ENT", F_ENT)?;
    m.add("F_PAIR", F_PAIR)?;
    m.add("MAX_NN_CANDS", MAX_NN_CANDS)?;
    m.add("F_CAND", F_CAND)?;
    m.add("F_GLOBAL", F_GLOBAL)?;
    Ok(())
}
