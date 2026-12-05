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

/// Load Gen 79 4090 GPU FP16 ONNX models (Policy, Value, optional True Afterstate) with TensorRT EP -> CUDA EP fallback.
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

/// Extended loader supporting Policy, Value, and True Afterstate ONNX models with explicit TRT toggle.
#[pyfunction]
#[pyo3(signature = (policy_path=None, value_path=None, afterstate_path=None, dll_path=None, use_gpu=true, prefer_trt=true))]
fn ort_load_models_ext(
    policy_path: Option<&str>,
    value_path: Option<&str>,
    afterstate_path: Option<&str>,
    dll_path: Option<&str>,
    use_gpu: bool,
    prefer_trt: bool,
) -> PyResult<String> {
    ort_eval::load_onnx_models_ext(policy_path, value_path, afterstate_path, dll_path, use_gpu, prefer_trt)
        .map_err(PyValueError::new_err)
}

/// Benchmark Rust `ort` 4090 FP16 batch throughput (`policy`, `value`, or `afterstate`) across `(batch_sizes, n_tokens)`.
#[pyfunction]
#[pyo3(signature = (batch_sizes, n_tokens=32, iters=30, mode="policy"))]
fn ort_benchmark_gpu(
    py: Python<'_>,
    batch_sizes: Vec<usize>,
    n_tokens: usize,
    iters: usize,
    mode: &str,
) -> PyResult<String> {
    let mode_s = mode.to_string();
    let out = py.allow_threads(|| -> Result<serde_json::Value, String> {
        let mut rows = Vec::new();
        let n_it = iters.max(5);
        for &b in &batch_sizes {
            let mut ent = vec![0.0f32; b * n_tokens * F_ENT];
            for bi in 0..b {
                ent[(bi * n_tokens) * F_ENT] = 1.0;
                for s in 0..(n_tokens / 2) {
                    ent[(bi * n_tokens + s) * F_ENT + 1] = 1.0;
                }
                for s in (n_tokens / 2)..n_tokens {
                    ent[(bi * n_tokens + s) * F_ENT + 2] = 1.0;
                }
            }
            let pair = vec![0.0f32; b * n_tokens * n_tokens * F_PAIR];
            let cand = vec![0.0f32; b * MAX_NN_CANDS * F_CAND];
            let glob = vec![0.0f32; b * F_GLOBAL];

            // Warmup
            for _ in 0..5 {
                match mode_s.as_str() {
                    "policy" => { let _ = ort_eval::eval_policy_batch(&ent, &pair, &cand, &glob, b, n_tokens, MAX_NN_CANDS)?; }
                    "afterstate" => { let _ = ort_eval::eval_afterstate_batch(&ent, &pair, &glob, b, n_tokens)?; }
                    _ => { let _ = ort_eval::eval_value_batch(&ent, &pair, &glob, b, n_tokens)?; }
                }
            }
            let mut times = Vec::with_capacity(n_it);
            for _ in 0..n_it {
                let t0 = Instant::now();
                match mode_s.as_str() {
                    "policy" => { let _ = ort_eval::eval_policy_batch(&ent, &pair, &cand, &glob, b, n_tokens, MAX_NN_CANDS)?; }
                    "afterstate" => { let _ = ort_eval::eval_afterstate_batch(&ent, &pair, &glob, b, n_tokens)?; }
                    _ => { let _ = ort_eval::eval_value_batch(&ent, &pair, &glob, b, n_tokens)?; }
                }
                times.push(t0.elapsed().as_secs_f64() * 1000.0);
            }
            times.sort_by(|x, y| x.partial_cmp(y).unwrap_or(std::cmp::Ordering::Equal));
            let p50 = times[times.len() / 2];
            let p95 = times[(times.len() * 95 / 100).min(times.len() - 1)];
            let min_ms = times[0];
            rows.push(json!({
                "mode": mode_s,
                "B": b,
                "N": n_tokens,
                "p50_ms": (p50 * 1000.0).round() / 1000.0,
                "p95_ms": (p95 * 1000.0).round() / 1000.0,
                "min_ms": (min_ms * 1000.0).round() / 1000.0,
            }));
        }
        Ok(json!({ "benchmarks": rows }))
    }).map_err(PyValueError::new_err)?;
    Ok(out.to_string())
}

/// Phase 0 Reforged 0.9.3 Wait physics unit test suite (`perk.rf_decisive` & `perk.rf_second_wind`).
#[pyfunction]
fn audit_wait_physics_rs(snap_json: &str) -> PyResult<String> {
    let base = parse_snapshot_json(snap_json, 42).map_err(PyValueError::new_err)?;

    // 1. Test `perk.rf_decisive` 0..3 stacking, Wait reset, and 4 stat multipliers
    let mut b_dec = base.fast_clone(101);
    let mut a = FlatActor::default();
    a.uid = 0;
    a.side = 0;
    a.tile = 0;
    a.flags = FL_ALIVE;
    a.perks = PERK_DECISIVE;
    a.hp = 100; a.hp_max = 100;
    a.brav = 60;
    a.r1_init_base = 100;
    a.init = 100; a.base_init = 100;
    a.fat = 0; a.fat_max = 100;
    a.dmg_min = 40; a.dmg_max = 40;
    a.pri_ap = 4; a.pri_fat = 20;
    a.ap = 9; a.ap_max = 9;
    let mut tgt = FlatActor::default();
    tgt.uid = 1;
    tgt.side = 1;
    tgt.tile = b_dec.map.neighbors[0][0].max(1);
    tgt.flags = FL_ALIVE;
    tgt.hp = 200; tgt.hp_max = 200;
    b_dec.actors[0] = a;
    b_dec.actors[1] = tgt;
    b_dec.n_actors = 2;

    let prof = AttackProfile::primary_of(&b_dec.actors[0]);
    let init0 = b_dec.actors[0].stat_initiative();
    let brav0 = b_dec.actors[0].effective_bravery();
    let fat0 = b_dec.actors[0].active_skill_fat_cost(20);
    let (dmg0, _) = expected_damage_against(&b_dec, 0, 1, &prof);

    // End Turn 1 without waiting -> stacks = 1 (Init x1.15, Brav x1.15, Fat 1.0x, Dmg 1.0x)
    b_dec.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b_dec, 0);
    let st1 = b_dec.actors[0].decisive_stacks;
    let init1 = b_dec.actors[0].stat_initiative();
    let brav1 = b_dec.actors[0].effective_bravery();
    let fat1 = b_dec.actors[0].active_skill_fat_cost(20);
    let (dmg1, _) = expected_damage_against(&b_dec, 0, 1, &prof);

    // End Turn 2 without waiting -> stacks = 2 (Fat x0.85 -> 17)
    b_dec.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b_dec, 0);
    let st2 = b_dec.actors[0].decisive_stacks;
    let fat2 = b_dec.actors[0].active_skill_fat_cost(20);
    let (dmg2, _) = expected_damage_against(&b_dec, 0, 1, &prof);

    // End Turn 3 without waiting -> stacks = 3 (Dmg x1.15)
    b_dec.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b_dec, 0);
    let st3 = b_dec.actors[0].decisive_stacks;
    let (dmg3, _) = expected_damage_against(&b_dec, 0, 1, &prof);

    // End Turn 4 -> capped at 3
    b_dec.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b_dec, 0);
    let st4 = b_dec.actors[0].decisive_stacks;

    // Wait -> stacks immediately cleared to 0, and end of waited turn keeps stacks = 0!
    b_dec.actors[0].is_turn_done = 0;
    wait_actor_turn(&mut b_dec, 0);
    let st_after_wait = b_dec.actors[0].decisive_stacks;
    b_dec.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b_dec, 0);
    let st_after_waited_end = b_dec.actors[0].decisive_stacks;

    let decisive_ok = st1 == 1 && st2 == 2 && st3 == 3 && st4 == 3
        && st_after_wait == 0 && st_after_waited_end == 0
        && (init1 / init0 - 1.15).abs() < 1e-4
        && (brav1 / brav0 - 1.15).abs() < 1e-4
        && fat0 == 20 && fat1 == 20 && fat2 == 17
        && (dmg1 - dmg0).abs() < 1e-4
        && (dmg2 - dmg0).abs() < 1e-4
        && (dmg3 / dmg0 - 1.15).abs() < 1e-3;

    // 2. Test `perk.rf_second_wind`: AP recovery to min(4, ap_max), last-in-queue Wait allowed, ap=0..1 turn continuation
    let mut b_sw = base.fast_clone(202);
    for i in 0..MAX_TILES {
        b_sw.occ_actor[i] = -1;
    }
    let mut sw_a = FlatActor::default();
    sw_a.uid = 0;
    sw_a.side = 0;
    sw_a.tile = 0;
    sw_a.flags = FL_ALIVE;
    sw_a.perks = PERK_SECOND_WIND;
    sw_a.skills = SK_PRIMARY_MELEE;
    sw_a.hp = 100; sw_a.hp_max = 100;
    sw_a.fat = 0; sw_a.fat_max = 100;
    sw_a.ap = 1; sw_a.ap_max = 9;
    sw_a.dmg_min = 35; sw_a.dmg_max = 35;
    sw_a.msk = 95; sw_a.r1_msk_unbaked = 95.0;
    sw_a.pri_ap = 4; sw_a.pri_fat = 10; sw_a.pri_min_r = 1; sw_a.pri_max_r = 1;

    let mut sw_e = FlatActor::default();
    sw_e.uid = 1;
    sw_e.side = 1;
    sw_e.tile = b_sw.map.neighbors[0][0].max(1);
    sw_e.flags = FL_ALIVE;
    sw_e.hp = 300; sw_e.hp_max = 300;
    sw_e.mdef = 0; sw_e.r1_mdef_unbaked = 0.0;
    sw_e.is_turn_done = 1; // Enemy already acted: sw_a is LAST entity in turn queue!

    b_sw.actors[0] = sw_a;
    b_sw.actors[1] = sw_e;
    b_sw.n_actors = 2;
    b_sw.occ_actor[sw_a.tile as usize] = 0;
    b_sw.occ_actor[sw_e.tile as usize] = 1;
    b_sw.tq_head = 0;
    b_sw.tq_tail = 0; // Empty remaining queue -> sw_a is last entity!

    let can_cont_ap1 = b_sw.actors[0].can_continue_turn();
    let cands_last_ap1 = generate_candidates_rs(&b_sw, 0, 6);
    let has_wait_cand_last_ap1 = cands_last_ap1.iter().any(|c| c.kind == 1);
    let step_res_ap1 = step_actor_regime(&mut b_sw, 0, REGIME_DEFAULT);
    // Execute wait -> should recover AP 1 -> 4 and push self to turn queue!
    wait_actor_turn(&mut b_sw, 0);
    let ap_after_sw_wait = b_sw.actors[0].ap;
    let tq_len_after_wait = b_sw.tq_tail - b_sw.tq_head;
    let can_cont_after_wait_ap1 = {
        let mut tmp = b_sw.actors[0];
        tmp.ap = 1;
        tmp.can_continue_turn() // wait_spent==1 -> MUST be false!
    };
    // Verify ap_max < 4 cap: e.g. ap_max=3 (or poisoned ap_max=2) -> recovers to min(4, ap_max)
    let mut b_sw_cap = b_sw.fast_clone(203);
    b_sw_cap.actors[0].wait_spent = 0;
    b_sw_cap.actors[0].ap = 0;
    b_sw_cap.actors[0].ap_max = 3;
    wait_actor_turn(&mut b_sw_cap, 0);
    let ap_cap3 = b_sw_cap.actors[0].ap;

    let second_wind_ok = can_cont_ap1
        && has_wait_cand_last_ap1
        && step_res_ap1 == 2
        && ap_after_sw_wait == 4
        && tq_len_after_wait == 1
        && !can_cont_after_wait_ap1
        && ap_cap3 == 3;

    let out = json!({
        "decisive_ok": decisive_ok,
        "decisive": {
            "stacks": [st1, st2, st3, st4, st_after_wait, st_after_waited_end],
            "init_ratio": init1 / init0,
            "brav_ratio": brav1 / brav0,
            "fat_costs": [fat0, fat1, fat2],
            "dmg_ratio_s3": dmg3 / dmg0
        },
        "second_wind_ok": second_wind_ok,
        "second_wind": {
            "can_cont_ap1": can_cont_ap1,
            "has_wait_cand_last_ap1": has_wait_cand_last_ap1,
            "step_res_ap1": step_res_ap1,
            "ap_after_sw_wait": ap_after_sw_wait,
            "tq_len_after_wait": tq_len_after_wait,
            "can_cont_after_wait_ap1": can_cont_after_wait_ap1,
            "ap_cap3": ap_cap3
        }
    });
    Ok(out.to_string())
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

/// Verify exact tensor-level perspective antisymmetry `|V(s) + V(swap(s))|` on the loaded GPU FP16 Value model.
#[pyfunction]
fn ort_check_antisym_gpu(py: Python<'_>, snap_json: &str) -> PyResult<(f32, f32, f32)> {
    py.allow_threads(|| -> Result<(f32, f32, f32), String> {
        let (state, _) = parse_live_public_json(snap_json, 42)?;
        let (ent_c, pair_c, glob_c, n_ent) = extract_public_value_compact(&state);
        // Construct exact perspective-swapped copy matching `swap_perspective_tensors`
        let mut ent_s = ent_c.clone();
        for i in 0..n_ent {
            let off = i * F_ENT;
            ent_s[off] = 0.0;
            let ally = ent_c[off + 1];
            let foe = ent_c[off + 2];
            ent_s[off + 1] = foe;
            ent_s[off + 2] = ally;
        }
        let mut glob_s = glob_c;
        glob_s[2] = glob_c[3]; glob_s[3] = glob_c[2];
        glob_s[4] = glob_c[5]; glob_s[5] = glob_c[4];
        glob_s[6] = glob_c[7]; glob_s[7] = glob_c[6];
        glob_s[8] = glob_c[9]; glob_s[9] = glob_c[8];
        glob_s[11] = -glob_c[11];
        glob_s[13] = 0.0;
        glob_s[14] = glob_c[15]; glob_s[15] = glob_c[14];

        let mut ent_2 = Vec::with_capacity(ent_c.len() * 2);
        ent_2.extend_from_slice(&ent_c);
        ent_2.extend_from_slice(&ent_s);
        let mut pair_2 = Vec::with_capacity(pair_c.len() * 2);
        pair_2.extend_from_slice(&pair_c);
        pair_2.extend_from_slice(&pair_c);
        let mut glob_2 = Vec::with_capacity(F_GLOBAL * 2);
        glob_2.extend_from_slice(&glob_c);
        glob_2.extend_from_slice(&glob_s);

        let vals = ort_eval::eval_value_batch(&ent_2, &pair_2, &glob_2, 2, n_ent)?;
        let vp = vals[0];
        let vn = vals[1];
        Ok((vp, vn, (vp + vn).abs()))
    }).map_err(PyValueError::new_err)
}

/// Evaluate standalone antisymmetric Value ONNX model on one snapshot/live JSON (optionally flipped for antisymmetry audit).
#[pyfunction]
#[pyo3(signature = (snap_json, flip=false))]
fn ort_eval_value_json(py: Python<'_>, snap_json: &str, flip: bool) -> PyResult<(f32, usize, f64)> {
    let t0 = Instant::now();
    py.allow_threads(|| -> Result<(f32, usize, f64), String> {
        let (mut state, _) = parse_live_public_json(snap_json, 42)?;
        if flip {
            state.flip_perspective();
        }
        if ort_eval::has_afterstate_model() {
            let c1 = extract_compact_board(&state);
            let n_ent = (c1.n_ent as usize).clamp(1, MAX_NN_ENTITIES);
            let vals = eval_afterstate_antisym_values(&[c1], n_ent)?;
            let v = vals.first().copied().unwrap_or(0.0);
            return Ok((v, n_ent, t0.elapsed().as_secs_f64() * 1000.0));
        }
        let (ent_c, pair_c, glob, n_ent) = extract_public_value_compact(&state);
        let vals = ort_eval::eval_value_batch(&ent_c, &pair_c, &glob, 1, n_ent)?;
        let v = vals.first().copied().unwrap_or(0.0);
        Ok((v, n_ent, t0.elapsed().as_secs_f64() * 1000.0))
    }).map_err(PyValueError::new_err)
}

/// Run real-time Belief-State IS-MCTS on a single decision node (Gen 80: K_root=12, K_child=5, Adversarial Enemy HVT Min Nodes, 50/50 enemy aggro mix, hard cap <= 400ms).
/// `leaf_mode`: 0 = full 24-round playout, 1 = pure antisymmetric V(s_leaf) cutoff, 2 = full playout + V(s_depth) blend.
/// `enemy_aggro_mode`: 0 = all REGIME_DEFAULT, 1 = 50% Plan A + 50% REGIME_ENEMY_AGGRO (default), 2 = all REGIME_ENEMY_AGGRO.
#[pyfunction]
#[pyo3(signature = (snap_json, root_uid, budget_ms=200, n_beliefs=12, cand_priors=None, fallback_regime=0, rng_seed=42, mode_macro=false, leaf_blend_w=0.0, leaf_horizon=1, puct_max_depth=6, leaf_mode=0, use_internal_nn_priors=true, enable_enemy_min_nodes=true, internal_nn_max_depth=0, enemy_aggro_mode=1))]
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
    leaf_mode: u8,
    use_internal_nn_priors: bool,
    enable_enemy_min_nodes: bool,
    internal_nn_max_depth: u8,
    enemy_aggro_mode: u8,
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
            leaf_mode,
            use_internal_nn_priors,
            enable_enemy_min_nodes,
            internal_nn_max_depth,
            enemy_aggro_mode,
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
            "min_nodes_expanded": res.min_nodes_expanded,
            "min_counter_activations": res.min_counter_activations,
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

/// Gen 80 Phase 1 Audit: test ALL 10 enemy families (incl. 3 beast subtypes, Goblins, Southern+Champs)
/// AND ALL 3 self-play modes (Camp Mirrors, Cross-Living Civil War, Pale Champ vs Scourge) with 50/50 opponent mix!
#[pyfunction]
#[pyo3(signature = (n_battles=400, base_seed=801001, enemy_aggro_mode=1))]
fn generate_procgen_stats(n_battles: usize, base_seed: u64, enemy_aggro_mode: u8) -> PyResult<String> {
    let t0 = Instant::now();
    // 10 PvE families (0..10) + 3 self-play buckets (10=CampMirror, 11=CrossLivingCW, 12=PaleCW)
    let res: Vec<(u8, u8, u8, i8, f32, u16)> = (0..n_battles)
        .into_par_iter()
        .map(|i| {
            let tier = (i % 3) as u8;
            let bucket = (i / 3) % 13;
            let (p_style, e_family) = if bucket < 10 {
                // PvE across Living (0..4, heavy p_style=3) + Pale (4) vs all 10 enemy families!
                const P_PVE: [u8; 6] = [0, 1, 2, 3, 3, 4];
                (P_PVE[(i / 39) % P_PVE.len()], bucket as u8)
            } else {
                // Self-play buckets: 10->p_style=5 (Camp Mirror), 11->p_style=6 (Cross-Living CW), 12->p_style=7 (Pale CW)
                ((bucket - 5) as u8, ((i / 39) % 5) as u8)
            };
            let seed = base_seed ^ ((i as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
            let mut b = generate_procedural_battle(seed, tier, p_style, e_family);
            let e_rg = resolve_enemy_regime(enemy_aggro_mode, i);
            let (w, sc, r) = playout_battle(&mut b, REGIME_DEFAULT, e_rg, 34, 0);
            (tier, p_style, bucket as u8, w, sc, r)
        })
        .collect();
    let elapsed = t0.elapsed().as_secs_f64();
    let wins = res.iter().filter(|x| x.3 == 0).count();
    let avg_r = res.iter().map(|x| x.5 as f64).sum::<f64>() / (n_battles.max(1) as f64);
    let names = [
        "0_Nomad", "1_Necro", "2_Noble", "3_OrcBarb",
        "4_Beast_PureUnhold", "5_Beast_SpiderWolf", "6_Beast_UnholdHyena",
        "7_Goblins", "8_Southern_MultiChamp", "9_Ancient",
        "SP_CampMirror", "SP_CrossLivingCW", "SP_PaleChampVsScourge",
    ];
    let mut b_wins = [0usize; 13];
    let mut b_cnt = [0usize; 13];
    let mut b_q = [0.0f64; 13];
    for x in &res {
        let f = (x.2 as usize) % 13;
        b_cnt[f] += 1;
        b_q[f] += x.4 as f64;
        if x.3 == 0 { b_wins[f] += 1; }
    }
    let mut fam_map = serde_json::Map::new();
    let mut fam_wrs: Vec<f64> = Vec::with_capacity(10);
    for f in 0..13 {
        let wr = if b_cnt[f] > 0 { b_wins[f] as f64 / b_cnt[f] as f64 } else { 0.0 };
        let mq = if b_cnt[f] > 0 { b_q[f] / b_cnt[f] as f64 } else { 0.0 };
        if f < 10 {
            fam_wrs.push((wr * 1000.0).round() / 1000.0);
        }
        fam_map.insert(
            names[f].to_string(),
            json!({ "n": b_cnt[f], "win_rate": (wr * 1000.0).round() / 1000.0, "mean_q": (mq * 10.0).round() / 10.0 }),
        );
    }
    let overall_wr = ((wins as f64) / (n_battles.max(1) as f64) * 1000.0).round() / 1000.0;
    let out = json!({
        "n_battles": n_battles,
        "elapsed_s": (elapsed * 100.0).round() / 100.0,
        "battles_per_sec": ((n_battles as f64) / elapsed.max(1e-6) * 10.0).round() / 10.0,
        "win_rate": overall_wr,
        "overall_win_rate": overall_wr,
        "avg_rounds": (avg_r * 10.0).round() / 10.0,
        "family_win_rates": fam_wrs,
        "buckets": fam_map,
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

/// Gen 79 Phase 3: Generate compact binary True Afterstate strong-teacher dataset on 24 cores.
/// Returns `(packed_bytes, n_kept, n_scanned)`.
#[pyfunction]
#[pyo3(signature = (snap_jsons, n_procgen=2400, nodes_per_battle=18, n_screen=4, n_refine=12, hard_delta=8.0, quiet_keep_prob=0.12, base_seed=79001, adv_hvt_min=true, q_abs_max=0.0, eco_mode=0))]
fn generate_afterstate_dataset_bytes<'py>(
    py: Python<'py>,
    snap_jsons: Vec<String>,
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
) -> PyResult<(Bound<'py, PyBytes>, usize, usize)> {
    let parsed: Vec<FlatBattleState> = snap_jsons
        .iter()
        .map(|s| parse_snapshot_json(s, 1))
        .collect::<Result<Vec<_>, _>>()
        .map_err(PyValueError::new_err)?;

    let (packed, n_kept, n_scanned) = py.allow_threads(|| {
        let (recs, scanned) = generate_afterstate_records(
            &parsed,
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
        );
        let n_k = recs.len();
        let bytes = pack_afterstate_records_binary(&recs);
        (bytes, n_k, scanned)
    });
    Ok((PyBytes::new(py, &packed), n_kept, n_scanned))
}

/// Extract ONE node's True Afterstate pre-state + all `K` post-states + `cand_feats` into packed binary bytes
/// (used for Exact-Python Calibration and Rust-vs-PyTorch GPU parity verification!).
#[pyfunction]
#[pyo3(signature = (snap_json, root_uid=0, fallback_regime=0, mode_macro=false))]
fn extract_afterstate_batch_bytes<'py>(
    py: Python<'py>,
    snap_json: &str,
    root_uid: usize,
    fallback_regime: u8,
    mode_macro: bool,
) -> PyResult<(Bound<'py, PyBytes>, usize, Vec<(u8, i16, i16)>)> {
    let (state, parsed_ruid) = parse_live_public_json(snap_json, 42).map_err(PyValueError::new_err)?;
    let use_ruid = if root_uid < state.n_actors && snap_json.contains("\"tiles\":[") && snap_json.contains("\"map\"") {
        root_uid
    } else if root_uid > 0 && root_uid < state.n_actors {
        root_uid
    } else {
        parsed_ruid
    };
    let g_meta = extract_public_graph_with_cands(&state, use_ruid, None, mode_macro);
    let k = g_meta.n_valid_cands.min(MAX_NN_CANDS);
    let cands = g_meta.cands[..k].to_vec();
    let pre_state = extract_compact_board(&state);
    let det_seed = ((state.round as u64).wrapping_mul(1_000_003)) ^ ((use_ruid as u64).wrapping_mul(9176)) ^ 0x5A5A_7979;
    let mut post_states = Vec::with_capacity(k);
    for c in &cands {
        let sp = compute_afterstate_rs(&state, use_ruid, c, fallback_regime, det_seed, mode_macro);
        post_states.push(extract_compact_board(&sp));
    }
    let rec = AfterstateNodeRecord {
        k: k as u8,
        is_macro: if mode_macro { 1 } else { 0 },
        eco_id: 0,
        pre_state,
        post_states,
        cand_feats: g_meta.cand_feats[..k * F_CAND].to_vec(),
        q_vals: vec![0.0; k],
        pi_vals: vec![1.0 / (k.max(1) as f32); k],
        aux_risk: vec![0.0; k * 2],
    };
    let packed = pack_afterstate_records_binary(&[rec]);
    let cands_meta: Vec<(u8, i16, i16)> = cands.iter().map(|c| (c.kind, c.dest_tile, c.target_uid)).collect();
    Ok((PyBytes::new(py, &packed), k, cands_meta))
}

/// Load Gen 79 Phase 3 True Afterstate Delta Policy Scorer Head (`gen79_afterstate_head.bin`).
#[pyfunction]
fn ort_load_afterstate_head(head_path: &str) -> PyResult<String> {
    load_afterstate_head_file(head_path).map_err(PyValueError::new_err)
}

/// Single-node RTX 4090 FP16 True Afterstate inference (`B = 1 + K`) directly from live public JSON!
#[pyfunction]
#[pyo3(signature = (snap_json, root_uid=0, fallback_regime=0, mode_macro=false, temperature=1.0))]
fn ort_predict_afterstate_json(
    py: Python<'_>,
    snap_json: &str,
    root_uid: usize,
    fallback_regime: u8,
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
        let (logits, probs, v_pre, v_posts, aux_posts, cands, n_ent) =
            eval_afterstate_single_node(&state, use_ruid, fallback_regime, mode_macro, temperature)?;
        let cands_meta: Vec<(u8, i16, i16)> = cands.iter().map(|c| (c.kind, c.dest_tile, c.target_uid)).collect();
        let infer_ms = t0.elapsed().as_secs_f64() * 1000.0;
        Ok(json!({
            "probs": probs,
            "logits": logits,
            "value": v_pre,
            "v_posts": v_posts,
            "aux_posts": aux_posts,
            "n_valid": cands.len(),
            "n_valid_ent": n_ent,
            "cands_meta": cands_meta,
            "infer_ms": infer_ms,
        }))
    }).map_err(PyValueError::new_err)?;
    Ok(out.to_string())
}

/// Verify exact tensor-level `|V(s) + V(swap(s))| == 0.00e+00` on the loaded Phase 3 ~8.87M single-track 1B ONNX model
/// using the exact 2B antisymmetric value wrapper `[s, swap(s)]` vs `[swap(s), s]`!
#[pyfunction]
fn ort_check_afterstate_antisym_gpu(py: Python<'_>, snap_json: &str) -> PyResult<(f32, f32, f32)> {
    py.allow_threads(|| -> Result<(f32, f32, f32), String> {
        let (state, _) = parse_live_public_json(snap_json, 42)?;
        let c1 = extract_compact_board(&state);
        let n_ent = (c1.n_ent as usize).clamp(1, MAX_NN_ENTITIES);
        let (ent1, pair1, glob1) = pack_compact_states_for_ort(&[c1], n_ent);
        let (ent2, glob2) = swap_packed_board_batch(&ent1, &glob1, 1, n_ent);

        // Call 1: V_anti(s) from [s, swap(s)]
        let mut ent_a = ent1.clone();
        ent_a.extend_from_slice(&ent2);
        let mut pair_both = pair1.clone();
        pair_both.extend_from_slice(&pair1);
        let mut glob_a = glob1.clone();
        glob_a.extend_from_slice(&glob2);
        let (_, vals_a, _) = ort_eval::eval_afterstate_batch(&ent_a, &pair_both, &glob_a, 2, n_ent)?;
        let v_pos = (0.5f32 * (vals_a[0] - vals_a[1])).tanh();

        // Call 2: V_anti(swap(s)) from [swap(s), s] (tests batch-order invariance on TRT FP16 too!)
        let mut ent_b = ent2;
        ent_b.extend_from_slice(&ent1);
        let mut glob_b = glob2;
        glob_b.extend_from_slice(&glob1);
        let (_, vals_b, _) = ort_eval::eval_afterstate_batch(&ent_b, &pair_both, &glob_b, 2, n_ent)?;
        let v_neg = (0.5f32 * (vals_b[0] - vals_b[1])).tanh();

        Ok((v_pos, v_neg, (v_pos + v_neg).abs()))
    }).map_err(PyValueError::new_err)
}

/// Gen 80 Phase 0 Unit Test Suite in Rust:
/// 1. Strictly zero-sum symmetric `eval_endgame_score(s) + eval_endgame_score(flip(s)) == 0.0` across 19v19, 7v9, draws & random terminal states.
/// 2. Authentic Unhold `SK_FLING_BACK` physics (bypasses Shieldwall, displaces defender behind, Unhold steps in ignoring ZoC, strips Shieldwall, +10 fat, Stagger, elevation fall dmg, Indomitable & imm_kb immunity).
/// 3. Unhold regeneration suppression (focus-fires injured Unhold over healthy Unhold; skips Shieldwall 1v1 vs Unhold; triggers Indomitable).
/// 4. Native Reforged `REGIME_ENEMY_AGGRO` alignment (wounded/unshielded focus fire, no R1 passive Wait, 2-tile polearm backline snipe).
#[pyfunction]
fn audit_phase0_gen80_rs(snap_json: &str) -> PyResult<String> {
    let base = parse_snapshot_json(snap_json, 8001).map_err(PyValueError::new_err)?;

    // --- 1. Zero-sum symmetric `eval_endgame_score` audit ---
    let mut max_asym_err = 0.0f32;
    let mut rng = FastRng::new(800801);

    // 1a. Synthetic 19v19 mirror terminal states (7 alive win, even timeout draw, 0 alive loss)
    let build_mirror_19 = |p_alive_n: usize, e_alive_n: usize| -> FlatBattleState {
        let mut st = base.fast_clone(8002);
        st.n_actors = 38;
        st.init_actor_count = 38;
        for i in 0..38 {
            let mut a = FlatActor::default();
            a.uid = i as u16;
            let side = if i < 19 { 0u8 } else { 1u8 };
            let slot = i % 19;
            a.side = side;
            a.orig_side = side;
            a.tile = (10 + i as i16).min((st.map.n_tiles - 1) as i16);
            a.hp_max = 100;
            a.body_arm_max = 200;
            a.head_arm_max = 180;
            let alive = if side == 0 { slot < p_alive_n } else { slot < e_alive_n };
            a.flags = if alive { FL_ALIVE } else { 0 };
            if slot < 5 {
                a.flags |= FL_HAS_SHIELD;
                a.sh_cond = 40;
                a.r1_sh_mdef = 15;
            } else if slot < 11 {
                a.flags |= FL_IS_2H;
            } else if slot < 15 {
                a.flags |= FL_IS_RANGED;
            } else if slot == 15 {
                a.skills |= SK_RALLY;
            } else if slot == 16 {
                a.effects |= EFF_CHAMPION;
                a.flags |= FL_HVT_ELITE;
            }
            a.hp = if alive { 65 } else { 0 };
            a.body_arm = if alive { 110 } else { 0 };
            a.head_arm = if alive { 100 } else { 0 };
            st.actors[i] = a;
        }
        st
    };
    let s19_win = build_mirror_19(7, 0);
    let mut s19_win_f = s19_win.fast_clone(8002);
    s19_win_f.flip_perspective();
    let win19_sc = eval_endgame_score(&s19_win);
    let loss19_sc = eval_endgame_score(&s19_win_f);
    max_asym_err = max_asym_err.max((win19_sc + loss19_sc).abs());

    let s19_draw = build_mirror_19(9, 9);
    let mut s19_draw_f = s19_draw.fast_clone(8002);
    s19_draw_f.flip_perspective();
    let draw19_sc = eval_endgame_score(&s19_draw);
    max_asym_err = max_asym_err.max((draw19_sc + eval_endgame_score(&s19_draw_f)).abs());

    // 1b. Synthetic 7v9 Pale win (Chief alive vs 0 enemies)
    let mut s7v9 = base.fast_clone(8003);
    s7v9.n_actors = 16;
    s7v9.init_actor_count = 16;
    for i in 0..16 {
        let mut a = FlatActor::default();
        a.uid = i as u16;
        a.side = if i < 7 { 0 } else { 1 };
        a.orig_side = a.side;
        a.tile = (20 + i as i16).min((s7v9.map.n_tiles - 1) as i16);
        a.hp_max = 100; a.body_arm_max = 180; a.head_arm_max = 160;
        if i == 0 { a.flags |= FL_CHIEF; }
        if i < 5 {
            a.flags |= FL_ALIVE;
            a.hp = 80; a.body_arm = 120; a.head_arm = 110;
        }
        s7v9.actors[i] = a;
    }
    let mut s7v9_f = s7v9.fast_clone(8003);
    s7v9_f.flip_perspective();
    let win7_sc = eval_endgame_score(&s7v9);
    max_asym_err = max_asym_err.max((win7_sc + eval_endgame_score(&s7v9_f)).abs());

    // 1c. 32 random terminal/mid states antisymmetry stress test
    for k in 0..32 {
        let mut st = base.fast_clone(9000 + k);
        for i in 0..st.n_actors {
            let alive = rng.randint(0, 100) < 45;
            if alive {
                st.actors[i].flags |= FL_ALIVE;
                st.actors[i].hp = rng.randint(1, st.actors[i].hp_max.max(2) as i32) as i16;
                st.actors[i].body_arm = rng.randint(0, st.actors[i].body_arm_max.max(1) as i32) as i16;
                st.actors[i].head_arm = rng.randint(0, st.actors[i].head_arm_max.max(1) as i32) as i16;
            } else {
                st.actors[i].flags &= !FL_ALIVE;
                st.actors[i].hp = 0;
            }
        }
        let sc1 = eval_endgame_score(&st);
        let mut st_f = st.fast_clone(9000 + k);
        st_f.flip_perspective();
        let sc2 = eval_endgame_score(&st_f);
        max_asym_err = max_asym_err.max((sc1 + sc2).abs());
    }
    let q_sym_ok = max_asym_err < 1e-4
        && win19_sc >= 200.0 && win19_sc <= 305.0
        && loss19_sc <= -200.0 && loss19_sc >= -305.0
        && draw19_sc.abs() < 1e-4
        && win7_sc >= 200.0 && win7_sc <= 330.0;

    // --- 2. Authentic Unhold `SK_FLING_BACK` physics test ---
    // Find a flat interior triple `(u_tile -> t_tile -> rear_tile)` in direction 1
    let mut u_t: i16 = -1;
    let mut t_t: i16 = -1;
    let mut r_t: i16 = -1;
    'find_line: for cand_u in 0..base.map.n_tiles {
        if base.map.static_blocked[cand_u] != 0 { continue; }
        for d in 0..6 {
            let nb = base.map.neighbors[cand_u][d];
            if nb < 0 || base.map.static_blocked[nb as usize] != 0 { continue; }
            let rear = base.map.neighbors[nb as usize][d];
            if rear < 0 || base.map.static_blocked[rear as usize] != 0 { continue; }
            if (base.map.levels[nb as usize] - base.map.levels[cand_u]).abs() <= 1
                && (base.map.levels[rear as usize] - base.map.levels[nb as usize]).abs() <= 1
                && base.map.tile_dist(cand_u as i16, rear) == 2
            {
                u_t = cand_u as i16;
                t_t = nb;
                r_t = rear;
                break 'find_line;
            }
        }
    }
    let mut b_fl = base.fast_clone(8010);
    for i in 0..MAX_TILES { b_fl.occ_actor[i] = -1; }
    let mut unh = FlatActor::default();
    unh.uid = 0; unh.side = 1; unh.orig_side = 1; unh.tile = u_t;
    unh.flags = FL_ALIVE | FL_BEAST | FL_HVT_ELITE;
    unh.effects = EFF_UNHOLD_RACIAL;
    unh.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_FLING_BACK;
    unh.hp = 500; unh.hp_max = 500; unh.ap = 9; unh.ap_max = 9; unh.fat = 0; unh.fat_max = 200;
    unh.dmg_min = 50; unh.dmg_max = 80; unh.msk = 70; unh.r1_msk_unbaked = 70.0;

    let mut tank = FlatActor::default();
    tank.uid = 1; tank.side = 0; tank.orig_side = 0; tank.tile = t_t;
    tank.flags = FL_ALIVE | FL_HAS_SHIELD;
    tank.effects = EFF_SHIELDWALL;
    tank.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL;
    tank.hp = 100; tank.hp_max = 100; tank.ap = 9; tank.ap_max = 9; tank.fat = 10; tank.fat_max = 100;
    tank.sh_cond = 48; tank.sh_mdef = 25; tank.mdef = 60; tank.r1_mdef_unbaked = 60.0;
    tank.body_arm = 300; tank.body_arm_max = 300; tank.head_arm = 300; tank.head_arm_max = 300;

    b_fl.actors[0] = unh;
    b_fl.actors[1] = tank;
    b_fl.n_actors = 2;
    b_fl.init_actor_count = 2;
    b_fl.occ_actor[u_t as usize] = 0;
    b_fl.occ_actor[t_t as usize] = 1;

    // 2a. Indomitable blocks Fling Back
    let mut b_fl_ind = b_fl.fast_clone(8011);
    b_fl_ind.actors[1].effects |= EFF_INDOMITABLE;
    let ind_blocked = !execute_fling_back(&mut b_fl_ind, 0, 1);

    // 2b. Shieldwall does NOT block Fling Back; Unhold steps in & defender is displaced to rear tile!
    let fling_ran = execute_fling_back(&mut b_fl, 0, 1);
    let fling_phys_ok = fling_ran
        && ind_blocked
        && b_fl.actors[1].tile == r_t
        && b_fl.actors[0].tile == t_t
        && b_fl.occ_actor[u_t as usize] == -1
        && b_fl.occ_actor[t_t as usize] == 0
        && b_fl.occ_actor[r_t as usize] == 1
        && (b_fl.actors[1].effects & EFF_SHIELDWALL) == 0
        && (b_fl.actors[1].effects & EFF_STAGGERED) != 0
        && b_fl.actors[1].fat == 20
        && b_fl.actors[1].hp < 100
        && b_fl.actors[0].ap == 5;

    // 2c. Min-node candidate generator emits kind=36 for Unhold
    let mut b_fl_min = base.fast_clone(8012);
    for i in 0..MAX_TILES { b_fl_min.occ_actor[i] = -1; }
    b_fl_min.actors[0] = unh;
    b_fl_min.actors[1] = tank;
    b_fl_min.n_actors = 2;
    b_fl_min.occ_actor[u_t as usize] = 0;
    b_fl_min.occ_actor[t_t as usize] = 1;
    let min_cands = generate_enemy_min_cands_rs(&b_fl_min, 0, 6);
    let min_has_fling = min_cands.iter().any(|c| c.kind == 36 && c.target_uid == 1);

    // --- 3. Unhold Regeneration Suppression & Anti-Shieldwall Guard ---
    let mut b_reg = base.fast_clone(8020);
    for i in 0..MAX_TILES { b_reg.occ_actor[i] = -1; }
    // Hero at t_t flanked by Unhold A (u_t, full 500/500 HP) and Unhold B (r_t, injured 260/500 HP)
    let mut hero = FlatActor::default();
    hero.uid = 0; hero.side = 0; hero.orig_side = 0; hero.tile = t_t;
    hero.flags = FL_ALIVE | FL_IS_2H;
    hero.skills = SK_PRIMARY_MELEE;
    hero.hp = 100; hero.hp_max = 100; hero.ap = 9; hero.ap_max = 9;
    hero.msk = 95; hero.r1_msk_unbaked = 95.0; hero.dmg_min = 60; hero.dmg_max = 80;
    hero.pri_ap = 6; hero.pri_fat = 12; hero.pri_min_r = 1; hero.pri_max_r = 1;

    let mut u_full = unh;
    u_full.uid = 1; u_full.tile = u_t; u_full.hp = 500; u_full.hp_max = 500; u_full.mdef = 5; u_full.r1_mdef_unbaked = 5.0;
    let mut u_inj = unh;
    u_inj.uid = 2; u_inj.tile = r_t; u_inj.hp = 260; u_inj.hp_max = 500; u_inj.mdef = 5; u_inj.r1_mdef_unbaked = 5.0;
    b_reg.actors[0] = hero;
    b_reg.actors[1] = u_full;
    b_reg.actors[2] = u_inj;
    b_reg.n_actors = 3;
    b_reg.occ_actor[t_t as usize] = 0;
    b_reg.occ_actor[u_t as usize] = 1;
    b_reg.occ_actor[r_t as usize] = 2;
    // Allow 2 swings (to rule out 5% BB miss cap) and verify injured Unhold is focused while full Unhold stays untouched!
    b_reg.actors[0].ap = 12;
    b_reg.actors[0].ap_max = 12;
    let cands_reg = generate_candidates_rs(&b_reg, 0, 6);
    let top_atk_is_injured = cands_reg.iter().find(|c| c.kind == 10).map(|c| c.target_uid == 2).unwrap_or(false);
    let _ = step_actor_regime(&mut b_reg, 0, REGIME_DEFAULT);
    if b_reg.actors[2].hp == 260 && b_reg.actors[1].hp == 500 {
        let _ = step_actor_regime(&mut b_reg, 0, REGIME_DEFAULT);
    }
    let regen_focused_injured = top_atk_is_injured && b_reg.actors[2].hp < 260 && b_reg.actors[1].hp == 500;

    // 3b. Shield tank 1v1 vs Unhold with 4 AP left skips Shieldwall!
    let mut b_swg = base.fast_clone(8021);
    for i in 0..MAX_TILES { b_swg.occ_actor[i] = -1; }
    let mut tank2 = tank;
    tank2.uid = 0; tank2.effects = 0; tank2.ap = 4; tank2.pri_ap = 6; // Can't primary attack, has 4 AP for Shieldwall
    let mut u_one = unh;
    u_one.uid = 1; u_one.tile = u_t;
    b_swg.actors[0] = tank2;
    b_swg.actors[1] = u_one;
    b_swg.n_actors = 2;
    b_swg.occ_actor[t_t as usize] = 0;
    b_swg.occ_actor[u_t as usize] = 1;
    let _ = step_actor_regime(&mut b_swg, 0, REGIME_DEFAULT);
    let tank_skipped_sw_vs_unhold = (b_swg.actors[0].effects & EFF_SHIELDWALL) == 0;

    // --- 4. REGIME_ENEMY_AGGRO Focus-Fire & No-R1-Wait Verification ---
    let mut b_agg = base.fast_clone(8030);
    for i in 0..MAX_TILES { b_agg.occ_actor[i] = -1; }
    let mut e_pole = FlatActor::default();
    e_pole.uid = 0; e_pole.side = 1; e_pole.orig_side = 1; e_pole.tile = u_t;
    e_pole.flags = FL_ALIVE | FL_IS_2H | FL_HAS_POLEARM_WEP;
    e_pole.skills = SK_PRIMARY_MELEE;
    e_pole.hp = 100; e_pole.hp_max = 100; e_pole.ap = 9; e_pole.ap_max = 9;
    e_pole.msk = 95; e_pole.r1_msk_unbaked = 95.0; e_pole.dmg_min = 55; e_pole.dmg_max = 70;
    e_pole.pri_ap = 5; e_pole.pri_fat = 12; e_pole.pri_min_r = 1; e_pole.pri_max_r = 2;

    let mut p_shield = tank;
    p_shield.uid = 1; p_shield.side = 0; p_shield.tile = t_t; p_shield.effects = EFF_SHIELDWALL;
    p_shield.mdef = 30; p_shield.r1_mdef_unbaked = 30.0; p_shield.hp = 100; p_shield.hp_max = 100;
    let mut p_back = FlatActor::default();
    p_back.uid = 2; p_back.side = 0; p_back.orig_side = 0; p_back.tile = r_t;
    p_back.flags = FL_ALIVE | FL_IS_RANGED;
    p_back.hp = 45; p_back.hp_max = 80; p_back.body_arm = 20; p_back.body_arm_max = 90;
    p_back.head_arm = 20; p_back.head_arm_max = 90; p_back.mdef = 5; p_back.r1_mdef_unbaked = 5.0;

    b_agg.actors[0] = e_pole;
    b_agg.actors[1] = p_shield;
    b_agg.actors[2] = p_back;
    b_agg.n_actors = 3;
    b_agg.occ_actor[u_t as usize] = 0;
    b_agg.occ_actor[t_t as usize] = 1;
    b_agg.occ_actor[r_t as usize] = 2;
    let _ = step_actor_regime(&mut b_agg, 0, REGIME_ENEMY_AGGRO);
    let aggro_sniped_backline = b_agg.actors[2].hp < 45 || !b_agg.actors[2].alive();

    let out = json!({
        "q_sym_ok": q_sym_ok,
        "max_asym_err": max_asym_err,
        "win19_sc": win19_sc,
        "loss19_sc": loss19_sc,
        "draw19_sc": draw19_sc,
        "win7_sc": win7_sc,
        "fling_phys_ok": fling_phys_ok,
        "ind_blocked": ind_blocked,
        "min_has_fling": min_has_fling,
        "regen_focused_injured": regen_focused_injured,
        "tank_skipped_sw_vs_unhold": tank_skipped_sw_vs_unhold,
        "aggro_sniped_backline": aggro_sniped_backline,
        "all_ok": q_sym_ok && fling_phys_ok && min_has_fling && regen_focused_injured && tank_skipped_sw_vs_unhold && aggro_sniped_backline
    });
    Ok(out.to_string())
}

/// Gen 80 Phase 2 Variance-Reduction Ablation: measure exact CRN paired SE(Q_k - Q_0) and timing
/// across full 12/24/32 CRN playouts vs 6-round cutoff + antisymmetric NN V leaf evaluation (control variate)!
#[pyfunction]
#[pyo3(signature = (n_nodes=48, base_seed=802001))]
fn audit_teacher_variance_rs(py: Python<'_>, n_nodes: usize, base_seed: u64) -> PyResult<String> {
    let out = py.allow_threads(|| -> Result<serde_json::Value, String> {
        // Sample `n_nodes` contested R2-R5 decision forks across Living/Pale/Beasts/Mirror
        let mut nodes: Vec<(FlatBattleState, usize, Vec<CandidateAction>)> = Vec::with_capacity(n_nodes);
        for i in 0..(n_nodes * 4) {
            if nodes.len() >= n_nodes {
                break;
            }
            let tier = (i % 3) as u8;
            let ps = match i % 5 {
                0 => 3, // HeavyFront2H
                1 => 4, // Pale
                2 => 5, // Camp Mirror
                3 => 0, // Balanced Living
                _ => 6, // Cross-Living CW
            };
            let ef = crate::procgen::GEN80_ENEMY_SCHED[i % crate::procgen::GEN80_ENEMY_SCHED.len()];
            let sd = base_seed ^ ((i as u64 + 1).wrapping_mul(0x517C_C1B7_2722_0A95));
            let mut b = generate_procedural_battle(sd, tier, ps, ef);
            let target_r = (2 + (i % 4)) as u16;
            let _ = playout_battle(&mut b, REGIME_DEFAULT, resolve_enemy_regime(1, i), target_r, sd);
            if is_battle_over(&b).0 {
                continue;
            }
            start_new_round(&mut b);
            while let Some(u16_id) = b.pop_tq() {
                let uid = u16_id as usize;
                if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].is_turn_done != 0 {
                    continue;
                }
                if !on_actor_turn_start(&mut b, uid) {
                    continue;
                }
                if b.actors[uid].side == 0 && b.actors[uid].ap >= 4 {
                    let cands = generate_candidates_rs(&b, uid, MAX_NN_CANDS);
                    if cands.len() >= 3 {
                        nodes.push((b, uid, cands));
                        break;
                    }
                }
                let rg = if b.actors[uid].side == 0 { REGIME_DEFAULT } else { resolve_enemy_regime(1, i) };
                while b.actors[uid].alive() && b.actors[uid].is_turn_done == 0 && b.actors[uid].can_continue_turn() {
                    if step_actor_regime(&mut b, uid, rg) != 1 {
                        break;
                    }
                }
                b.actors[uid].is_turn_done = 1;
                on_actor_turn_end(&mut b, uid);
            }
        }
        let m = nodes.len();
        if m == 0 {
            return Err("no valid nodes sampled".to_string());
        }

        // Ground truth reference: 64 CRN full 34R playouts (for bias & correlation audit!)
        let ref64: Vec<Vec<f32>> = nodes
            .par_iter()
            .enumerate()
            .map(|(ni, (st, uid, cands))| {
                let (q, _, _) = eval_afterstate_teacher_rollouts(st, *uid, cands, REGIME_DEFAULT, 64, 34, base_seed ^ 0xDEAD_BEEF ^ (ni as u64), false, 1);
                q
            })
            .collect();

        let mut rows = Vec::new();
        for &(n_crn, label) in &[(12usize, "CRN12_full34R"), (24usize, "CRN24_full34R"), (32usize, "CRN32_full34R")] {
            let t0 = Instant::now();
            let evals: Vec<(Vec<f32>, Vec<f32>)> = nodes
                .par_iter()
                .enumerate()
                .map(|(ni, (st, uid, cands))| {
                    let (q, _, se) = eval_afterstate_teacher_rollouts(st, *uid, cands, REGIME_DEFAULT, n_crn, 34, base_seed ^ 0x1111_2222 ^ ((ni as u64) * 31), false, 1);
                    (q, se)
                })
                .collect();
            let dt = t0.elapsed().as_secs_f64();
            let mut se_all = Vec::new();
            let mut abs_err_d = Vec::new();
            let mut top1_agree = 0usize;
            for (ni, (q, se)) in evals.iter().enumerate() {
                let qr = &ref64[ni];
                for ci in 1..q.len() {
                    se_all.push(se[ci]);
                    abs_err_d.push(((q[ci] - q[0]) - (qr[ci] - qr[0])).abs());
                }
                let b1 = q.iter().enumerate().max_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal)).map(|x| x.0).unwrap_or(0);
                let br = qr.iter().enumerate().max_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal)).map(|x| x.0).unwrap_or(0);
                if b1 == br { top1_agree += 1; }
            }
            se_all.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
            let med_se = se_all[se_all.len() / 2];
            let mean_se = se_all.iter().sum::<f32>() / (se_all.len().max(1) as f32);
            let mae_vs_64 = abs_err_d.iter().sum::<f32>() / (abs_err_d.len().max(1) as f32);
            rows.push(json!({
                "mode": label,
                "n_nodes": m,
                "elapsed_s": (dt * 100.0).round() / 100.0,
                "ms_per_node": (dt * 1000.0 / (m as f64) * 10.0).round() / 10.0,
                "median_pair_se": (med_se * 100.0).round() / 100.0,
                "mean_pair_se": (mean_se * 100.0).round() / 100.0,
                "mae_dq_vs_crn64": (mae_vs_64 * 100.0).round() / 100.0,
                "top1_agree_crn64": ((top1_agree as f64) / (m as f64) * 1000.0).round() / 1000.0,
            }));
        }

        // Also evaluate 6R-cutoff + antisymmetric NN V (if afterstate model loaded) vs full 34R!
        if ort_eval::has_afterstate_model() {
            let t0 = Instant::now();
            let mut se_all = Vec::new();
            let mut abs_err_d = Vec::new();
            let mut top1_agree = 0usize;
            for (ni, (st, uid, cands)) in nodes.iter().enumerate() {
                let k = cands.len();
                let n_crn = 24usize;
                let base_s = base_seed ^ 0x1111_2222 ^ ((ni as u64) * 31);
                let r_cut = (st.round + 6).min(34);
                // Parallel 6R horizon rollout -> collect non-terminal leaves for batched 2B antisym NN V!
                let leaves: Vec<(bool, f32, Option<CompactBoardState>)> = (0..(n_crn * k))
                    .into_par_iter()
                    .map(|idx| {
                        let ri = idx / k;
                        let ci = idx % k;
                        let bseed = base_s ^ ((ri as u64 + 1).wrapping_mul(0x9E37_79B9_7F4A_7C15));
                        let sync_seed = base_s ^ ((ri as u64 + 1).wrapping_mul(104_729));
                        let e_rg = resolve_enemy_regime(1, ri);
                        let mut b = st.clone_public_belief(bseed, true).fast_clone(sync_seed);
                        if *uid < b.n_actors && b.actors[*uid].alive() {
                            let res = execute_candidate_rs(&mut b, *uid, &cands[ci], REGIME_DEFAULT);
                            if res == 2 { wait_actor_turn(&mut b, *uid); }
                            else if res == 0 { b.actors[*uid].is_turn_done = 1; on_actor_turn_end(&mut b, *uid); }
                            else {
                                let mut sf = 0;
                                while b.actors[*uid].alive() && b.actors[*uid].is_turn_done == 0 && b.actors[*uid].can_continue_turn() && sf < 8 {
                                    sf += 1;
                                    match step_actor_regime(&mut b, *uid, REGIME_DEFAULT) {
                                        2 => { wait_actor_turn(&mut b, *uid); break; }
                                        0 => { b.actors[*uid].is_turn_done = 1; break; }
                                        _ => {}
                                    }
                                }
                                if b.actors[*uid].alive() && b.actors[*uid].is_turn_done != 0 { on_actor_turn_end(&mut b, *uid); }
                            }
                        }
                        let (_, sc, _) = playout_battle(&mut b, REGIME_DEFAULT, e_rg, r_cut, sync_seed);
                        if is_battle_over(&b).0 {
                            (true, sc, None)
                        } else {
                            (false, sc, Some(extract_compact_board(&b)))
                        }
                    })
                    .collect();

                let mut non_term_boards = Vec::new();
                let mut non_term_idxs = Vec::new();
                for (li, (term, _, cb)) in leaves.iter().enumerate() {
                    if !term {
                        if let Some(c) = cb {
                            non_term_boards.push(c.clone());
                            non_term_idxs.push(li);
                        }
                    }
                }
                let mut scores: Vec<f32> = leaves.iter().map(|x| x.1).collect();
                if !non_term_boards.is_empty() {
                    let n_max = non_term_boards.iter().map(|x| x.n_ent as usize).max().unwrap_or(1).clamp(1, MAX_NN_ENTITIES);
                    if let Ok(vs) = eval_afterstate_antisym_values(&non_term_boards, n_max) {
                        for (vi, &li) in non_term_idxs.iter().enumerate() {
                            if vi < vs.len() {
                                scores[li] = crate::search::value_to_bb_score(vs[vi]);
                            }
                        }
                    }
                }
                let mut q_m = vec![0.0f64; k];
                let mut d_s = vec![0.0f64; k];
                let mut d_q = vec![0.0f64; k];
                for ri in 0..n_crn {
                    let s0 = scores[ri * k] as f64;
                    for ci in 0..k {
                        let sv = scores[ri * k + ci] as f64;
                        q_m[ci] += sv;
                        let df = sv - s0;
                        d_s[ci] += df;
                        d_q[ci] += df * df;
                    }
                }
                let nf = n_crn as f64;
                let q_f: Vec<f32> = q_m.iter().map(|&s| (s / nf) as f32).collect();
                let qr = &ref64[ni];
                for ci in 1..k {
                    let md = d_s[ci] / nf;
                    let var = ((d_q[ci] - nf * md * md) / (nf - 1.0)).max(0.0);
                    se_all.push((var / nf).sqrt() as f32);
                    abs_err_d.push(((q_f[ci] - q_f[0]) - (qr[ci] - qr[0])).abs());
                }
                let b1 = q_f.iter().enumerate().max_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal)).map(|x| x.0).unwrap_or(0);
                let br = qr.iter().enumerate().max_by(|a, b| a.1.partial_cmp(b.1).unwrap_or(std::cmp::Ordering::Equal)).map(|x| x.0).unwrap_or(0);
                if b1 == br { top1_agree += 1; }
            }
            let dt = t0.elapsed().as_secs_f64();
            se_all.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
            rows.push(json!({
                "mode": "CRN24_6R_cutoff_antisymV",
                "n_nodes": m,
                "elapsed_s": (dt * 100.0).round() / 100.0,
                "ms_per_node": (dt * 1000.0 / (m as f64) * 10.0).round() / 10.0,
                "median_pair_se": (se_all[se_all.len() / 2] * 100.0).round() / 100.0,
                "mean_pair_se": ((se_all.iter().sum::<f32>() / (se_all.len().max(1) as f32)) * 100.0).round() / 100.0,
                "mae_dq_vs_crn64": ((abs_err_d.iter().sum::<f32>() / (abs_err_d.len().max(1) as f32)) * 100.0).round() / 100.0,
                "top1_agree_crn64": ((top1_agree as f64) / (m as f64) * 1000.0).round() / 1000.0,
            }));
        }
        Ok(json!({ "variance_audit": rows }))
    }).map_err(PyValueError::new_err)?;
    Ok(out.to_string())
}

#[pymodule]
fn headless_bb_rs(m: &Bound<'_, PyModule>) -> PyResult<()> {
    m.add_function(wrap_pyfunction!(audit_snapshot_physics, m)?)?;
    m.add_function(wrap_pyfunction!(audit_wait_physics_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_phase0_gen80_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_teacher_variance_rs, m)?)?;
    m.add_function(wrap_pyfunction!(benchmark_throughput, m)?)?;
    m.add_function(wrap_pyfunction!(eval_snapshots_batch, m)?)?;
    m.add_function(wrap_pyfunction!(ort_load_models, m)?)?;
    m.add_function(wrap_pyfunction!(ort_load_models_ext, m)?)?;
    m.add_function(wrap_pyfunction!(ort_load_afterstate_head, m)?)?;
    m.add_function(wrap_pyfunction!(ort_benchmark_gpu, m)?)?;
    m.add_function(wrap_pyfunction!(ort_status, m)?)?;
    m.add_function(wrap_pyfunction!(ort_predict_policy_json, m)?)?;
    m.add_function(wrap_pyfunction!(ort_predict_afterstate_json, m)?)?;
    m.add_function(wrap_pyfunction!(ort_eval_value_json, m)?)?;
    m.add_function(wrap_pyfunction!(ort_check_antisym_gpu, m)?)?;
    m.add_function(wrap_pyfunction!(ort_check_afterstate_antisym_gpu, m)?)?;
    m.add_function(wrap_pyfunction!(ismcts_select_action, m)?)?;
    m.add_function(wrap_pyfunction!(extract_graph_features_json, m)?)?;
    m.add_function(wrap_pyfunction!(extract_graph_features_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(extract_afterstate_batch_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(generate_procgen_stats, m)?)?;
    m.add_function(wrap_pyfunction!(generate_ranking_dataset, m)?)?;
    m.add_function(wrap_pyfunction!(generate_ranking_dataset_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(generate_afterstate_dataset_bytes, m)?)?;
    m.add("MAX_NN_ENTITIES", MAX_NN_ENTITIES)?;
    m.add("F_ENT", F_ENT)?;
    m.add("F_PAIR", F_PAIR)?;
    m.add("MAX_NN_CANDS", MAX_NN_CANDS)?;
    m.add("F_CAND", F_CAND)?;
    m.add("F_GLOBAL", F_GLOBAL)?;
    Ok(())
}
