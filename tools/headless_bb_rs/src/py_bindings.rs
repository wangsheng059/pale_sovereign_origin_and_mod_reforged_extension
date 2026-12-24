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
    a.set_init_base(100.0);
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

#[pyfunction]
fn get_tq_fallback_count() -> PyResult<u64> {
    Ok(LIVE_TQ_FALLBACK_COUNT.load( std::sync::atomic::Ordering::Relaxed ))
}

#[pyfunction]
fn reset_tq_fallback_count() -> PyResult<()> {
    LIVE_TQ_FALLBACK_COUNT.store(0, std::sync::atomic::Ordering::Relaxed);
    Ok(())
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
            "elapsed_ms": res.elapsed_ms,
            "root_priors": res.root_priors,
            "root_value": res.root_v_pre,
            "root_nn_ms": res.root_nn_ms,
            "critical_ext": res.critical_ext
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

/// Gen 81 Phase 1 Audit: test ALL 12 enemy families (incl. 3 beast subtypes, Goblins, Southern+Champs, Heavy Orcs, Multi-Champ)
/// AND Peasant16/GladElite12 archetypes AND ALL 3 self-play modes (Camp Mirrors, Cross-Living CW, Pale CW)!
#[pyfunction]
#[pyo3(signature = (n_battles=450, base_seed=811001, enemy_aggro_mode=1))]
fn generate_procgen_stats(n_battles: usize, base_seed: u64, enemy_aggro_mode: u8) -> PyResult<String> {
    let t0 = Instant::now();
    // 12 PvE families (0..12) + 3 self-play buckets (12=CampMirror, 13=CrossLivingCW, 14=PaleCW)
    let res: Vec<(u8, u8, u8, i8, f32, u16)> = (0..n_battles)
        .into_par_iter()
        .map(|i| {
            let tier = (i % 3) as u8;
            let bucket = (i / 3) % 15;
            let (p_style, e_family) = if bucket < 12 {
                // PvE across Living (0,1,2,3,8=Peasant16,9=GladElite12) + Pale (4) vs all 12 enemy families!
                const P_PVE: [u8; 8] = [0, 1, 2, 3, 8, 9, 3, 4];
                (P_PVE[(i / 45) % P_PVE.len()], bucket as u8)
            } else {
                // Self-play buckets: 12->p_style=5 (Camp Mirror), 13->p_style=6 (Cross-Living CW), 14->p_style=7 (Pale CW)
                ((bucket - 7) as u8, ((i / 45) % 5) as u8)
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
        "10_HeavyOrc18", "11_MultiChamp_Ghoul",
        "SP_CampMirror", "SP_CrossLivingCW", "SP_PaleChampVsScourge",
    ];
    let mut b_wins = [0usize; 15];
    let mut b_cnt = [0usize; 15];
    let mut b_q = [0.0f64; 15];
    let mut ps_wins = [0usize; 10];
    let mut ps_cnt = [0usize; 10];
    for x in &res {
        let f = (x.2 as usize) % 15;
        b_cnt[f] += 1;
        b_q[f] += x.4 as f64;
        if x.3 == 0 { b_wins[f] += 1; }
        let ps = (x.1 as usize) % 10;
        ps_cnt[ps] += 1;
        if x.3 == 0 { ps_wins[ps] += 1; }
    }
    let mut fam_map = serde_json::Map::new();
    let mut fam_wrs: Vec<f64> = Vec::with_capacity(12);
    for f in 0..15 {
        let wr = if b_cnt[f] > 0 { b_wins[f] as f64 / b_cnt[f] as f64 } else { 0.0 };
        let mq = if b_cnt[f] > 0 { b_q[f] / b_cnt[f] as f64 } else { 0.0 };
        if f < 12 {
            fam_wrs.push((wr * 1000.0).round() / 1000.0);
        }
        fam_map.insert(
            names[f].to_string(),
            json!({ "n": b_cnt[f], "win_rate": (wr * 1000.0).round() / 1000.0, "mean_q": (mq * 10.0).round() / 10.0 }),
        );
    }
    let mut style_map = serde_json::Map::new();
    let s_names = ["0_Balanced", "1_Anatomist", "2_Skirmish", "3_Heavy2H", "4_Pale", "5_CampMir", "6_CrossLivCW", "7_PaleCW", "8_Peasant16", "9_GladElite12"];
    for ps in 0..10 {
        if ps_cnt[ps] > 0 {
            let wr = ps_wins[ps] as f64 / ps_cnt[ps] as f64;
            style_map.insert(s_names[ps].to_string(), json!({ "n": ps_cnt[ps], "win_rate": (wr * 1000.0).round() / 1000.0 }));
        }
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
        "player_styles": style_map,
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

/// Gen 81 Phase 1: Generate `.zbin v2` True Afterstate strong-teacher dataset on 24 cores + batched GPU V_6R control variate.
/// Returns `(packed_bytes, n_kept, n_scanned)`.
#[pyfunction]
#[pyo3(signature = (snap_jsons, n_procgen=2400, nodes_per_battle=18, n_screen=6, n_refine=16, hard_delta=8.0, quiet_keep_prob=0.12, base_seed=81001, adv_hvt_min=true, q_abs_max=0.0, eco_mode=3, n_tight=48, v6r_blend_w=0.0, dagger_prob=0.0, leaf_horizon_r=6, mcts_sims=32))]
#[allow(clippy::too_many_arguments)]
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
    n_tight: usize,
    v6r_blend_w: f32,
    dagger_prob: f32,
    leaf_horizon_r: u16,
    mcts_sims: usize,
) -> PyResult<(Bound<'py, PyBytes>, usize, usize)> {
    let parsed: Vec<FlatBattleState> = snap_jsons
        .iter()
        .map(|s| parse_snapshot_json(s, 1).or_else(|_| parse_live_public_json(s, 1).map(|x| x.0)))
        .collect::<Result<Vec<_>, _>>()
        .map_err(PyValueError::new_err)?;

    let (packed, n_kept, n_scanned) = py.allow_threads(|| {
        let (recs, scanned) = generate_afterstate_records_ext(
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
            n_tight,
            v6r_blend_w,
            dagger_prob,
            leaf_horizon_r,
            mcts_sims,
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
    let use_exp_afterstate = effective_expected_afterstate_prior();
    for c in &cands {
        let sp = compute_afterstate_rs(&state, use_ruid, c, fallback_regime, det_seed, mode_macro, use_exp_afterstate);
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
        se_vals: vec![0.0; k],
        sd_vals: vec![0.0; k],
        v_root: 0.0,
        z_sym: 0.0,
        q_sym_vals: vec![0.0; k],
        pve_aux: vec![0.0; k * 5],
        z_outcome: 1,
        z_ally_loss: 0.0,
        z_enemy_clr: 0.0,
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
        let state = parse_live_public_json(snap_json, 42)
            .map(|(st, _)| st)
            .or_else(|_| parse_snapshot_json(snap_json, 42))?;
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

/// Verify BOTH exact perspective antisymmetry `|V(s) + V(swap(s))| == 0` AND Gen 84 3-way outcome symmetry
/// `|P_win(swap) - P_loss(s)| < 1e-4`, `|P_to(swap) - P_to(s)| < 1e-4` on the loaded GPU ONNX model!
#[pyfunction]
fn ort_check_afterstate_dual_sym_gpu(py: Python<'_>, snap_json: &str) -> PyResult<String> {
    let out = py.allow_threads(|| -> Result<serde_json::Value, String> {
        let state = parse_live_public_json(snap_json, 42)
            .map(|(st, _)| st)
            .or_else(|_| parse_snapshot_json(snap_json, 42))?;
        let c1 = extract_compact_board(&state);
        let n_ent = (c1.n_ent as usize).clamp(1, MAX_NN_ENTITIES);
        let (ent1, pair1, glob1) = pack_compact_states_for_ort(&[c1], n_ent);
        let (ent2, glob2) = swap_packed_board_batch(&ent1, &glob1, 1, n_ent);

        let mut ent_a = ent1.clone();
        ent_a.extend_from_slice(&ent2);
        let mut pair_both = pair1.clone();
        pair_both.extend_from_slice(&pair1);
        let mut glob_a = glob1.clone();
        glob_a.extend_from_slice(&glob2);
        let (_, vals_a, aux_a) = ort_eval::eval_afterstate_batch(&ent_a, &pair_both, &glob_a, 2, n_ent)?;
        let v_pos = (0.5f32 * (vals_a[0] - vals_a[1])).tanh();

        let mut ent_b = ent2;
        ent_b.extend_from_slice(&ent1);
        let mut glob_b = glob2;
        glob_b.extend_from_slice(&glob1);
        let (_, vals_b, aux_b) = ort_eval::eval_afterstate_batch(&ent_b, &pair_both, &glob_b, 2, n_ent)?;
        let v_neg = (0.5f32 * (vals_b[0] - vals_b[1])).tanh();

        let aux_dim = aux_a.len() / 2;
        let mut pwin_loss_1b_err = 0.0f32;
        let mut pto_1b_err = 0.0f32;
        let mut pwin_loss_2b_err = 0.0f32;
        let mut pto_2b_err = 0.0f32;
        let mut psum_err = 0.0f32;
        if aux_dim >= 6 && aux_a.len() >= 12 && aux_b.len() >= 12 {
            // Raw 1B outputs for s (`aux_a[0..3]`) and swap(s) (`aux_b[0..3]`)
            let (pw_s, pt_s, pl_s) = (aux_a[0], aux_a[1], aux_a[2]);
            let (pw_sw, pt_sw, pl_sw) = (aux_b[0], aux_b[1], aux_b[2]);
            pwin_loss_1b_err = (pw_sw - pl_s).abs().max((pl_sw - pw_s).abs());
            pto_1b_err = (pt_sw - pt_s).abs();
            // Exact 2B paired outputs `[s, swap(s)]` vs `[swap(s), s]`
            let sym_pw_a = 0.5 * (aux_a[0] + aux_a[aux_dim + 2]);
            let sym_pt_a = 0.5 * (aux_a[1] + aux_a[aux_dim + 1]);
            let sym_pl_a = 0.5 * (aux_a[2] + aux_a[aux_dim + 0]);
            let sym_pw_b = 0.5 * (aux_b[0] + aux_b[aux_dim + 2]);
            let sym_pt_b = 0.5 * (aux_b[1] + aux_b[aux_dim + 1]);
            let sym_pl_b = 0.5 * (aux_b[2] + aux_b[aux_dim + 0]);
            pwin_loss_2b_err = (sym_pw_b - sym_pl_a).abs().max((sym_pl_b - sym_pw_a).abs());
            pto_2b_err = (sym_pt_b - sym_pt_a).abs();
            psum_err = ((pw_s + pt_s + pl_s) - 1.0).abs().max(((pw_sw + pt_sw + pl_sw) - 1.0).abs());
        }
        Ok(json!({
            "v_pos": v_pos,
            "v_neg": v_neg,
            "v_antisym_err": (v_pos + v_neg).abs(),
            "aux_dim": aux_dim,
            "pwin_loss_sym_err": pwin_loss_2b_err,
            "pto_sym_err": pto_2b_err,
            "pwin_loss_1b_err": pwin_loss_1b_err,
            "pto_1b_err": pto_1b_err,
            "psum_err": psum_err,
        }))
    }).map_err(PyValueError::new_err)?;
    Ok(out.to_string())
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
        && win19_sc >= 145.0 && win19_sc <= 305.0
        && loss19_sc <= -145.0 && loss19_sc >= -305.0
        && draw19_sc.abs() < 1e-4
        && win7_sc >= 145.0 && win7_sc <= 330.0;

    // --- 2. Authentic Unhold `SK_FLING_BACK` physics test (behind UNHOLD, plus side-rear fallback!) ---
    // Find a flat interior triple `(r_t <- u_t -> t_t)` where `r_t = neighbors[u_t][(d+3)%6]` is directly behind Unhold
    let mut u_t: i16 = -1;
    let mut t_t: i16 = -1;
    let mut r_t: i16 = -1;
    let mut side_r_t: i16 = -1;
    'find_line: for cand_u in 0..base.map.n_tiles {
        if base.map.static_blocked[cand_u] != 0 { continue; }
        for d in 0..6 {
            let nb = base.map.neighbors[cand_u][d];
            if nb < 0 || base.map.static_blocked[nb as usize] != 0 { continue; }
            let d_back = (d + 3) % 6;
            let rear = base.map.neighbors[cand_u][d_back];
            if rear < 0 || base.map.static_blocked[rear as usize] != 0 { continue; }
            let sr1 = base.map.neighbors[cand_u][(d_back + 1) % 6];
            if sr1 < 0 || base.map.static_blocked[sr1 as usize] != 0 { continue; }
            if base.map.levels[nb as usize] == base.map.levels[cand_u]
                && base.map.levels[rear as usize] == base.map.levels[cand_u]
                && base.map.levels[sr1 as usize] == base.map.levels[cand_u]
                && base.map.tile_dist(nb, rear) == 2
            {
                u_t = cand_u as i16;
                t_t = nb;
                r_t = rear;
                side_r_t = sr1;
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

    // 2b. Shieldwall does NOT block Fling Back; defender is flung behind Unhold (`r_t`) & Unhold steps into `t_t`!
    let mut b_fl_blk = b_fl.fast_clone(8013);
    let fling_ran = execute_fling_back(&mut b_fl, 0, 1);
    // 2b2. When straight-rear `r_t` is blocked, defender lands on side-rear `side_r_t` and Unhold steps into `t_t`!
    let mut blocker = tank;
    blocker.uid = 2; blocker.tile = r_t;
    b_fl_blk.actors[2] = blocker;
    b_fl_blk.n_actors = 3;
    b_fl_blk.occ_actor[r_t as usize] = 2;
    let fling_side_ran = execute_fling_back(&mut b_fl_blk, 0, 1);
    let fling_phys_ok = fling_ran
        && ind_blocked
        && b_fl.actors[1].tile == r_t
        && b_fl.actors[0].tile == t_t
        && b_fl.occ_actor[u_t as usize] == -1
        && b_fl.occ_actor[t_t as usize] == 0
        && b_fl.occ_actor[r_t as usize] == 1
        && (b_fl.actors[1].effects & EFF_SHIELDWALL) == 0
        && (b_fl.actors[1].effects & EFF_STAGGERED) == 0
        && b_fl.actors[1].fat == 20
        && b_fl.actors[1].hp == 90
        && b_fl.actors[0].ap == 5
        && fling_side_ran
        && b_fl_blk.actors[1].tile == side_r_t
        && b_fl_blk.actors[0].tile == t_t;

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
    // Hero at center `u_t` flanked by Unhold A (`t_t`, full 500/500 HP) and Unhold B (`r_t`, injured 260/500 HP)
    let mut hero = FlatActor::default();
    hero.uid = 0; hero.side = 0; hero.orig_side = 0; hero.tile = u_t;
    hero.flags = FL_ALIVE | FL_IS_2H;
    hero.skills = SK_PRIMARY_MELEE;
    hero.hp = 100; hero.hp_max = 100; hero.ap = 9; hero.ap_max = 9;
    hero.msk = 95; hero.r1_msk_unbaked = 95.0; hero.dmg_min = 60; hero.dmg_max = 80;
    hero.pri_ap = 6; hero.pri_fat = 12; hero.pri_min_r = 1; hero.pri_max_r = 1;

    let mut u_full = unh;
    u_full.uid = 1; u_full.tile = t_t; u_full.hp = 500; u_full.hp_max = 500; u_full.mdef = 5; u_full.r1_mdef_unbaked = 5.0;
    let mut u_inj = unh;
    u_inj.uid = 2; u_inj.tile = r_t; u_inj.hp = 260; u_inj.hp_max = 500; u_inj.mdef = 5; u_inj.r1_mdef_unbaked = 5.0;
    b_reg.actors[0] = hero;
    b_reg.actors[1] = u_full;
    b_reg.actors[2] = u_inj;
    b_reg.n_actors = 3;
    b_reg.occ_actor[u_t as usize] = 0;
    b_reg.occ_actor[t_t as usize] = 1;
    b_reg.occ_actor[r_t as usize] = 2;
    // Allow 2 swings (to rule out 5% BB miss cap) and verify injured Unhold is focused while full Unhold stays untouched!
    b_reg.actors[0].ap = 12;
    b_reg.actors[0].ap_max = 12;
    let cands_reg = generate_candidates_rs(&b_reg, 0, 6);
    let top_atk_is_injured = cands_reg.iter().find(|c| c.kind == 10 || c.kind == ATTACK_PRIMARY_KIND).map(|c| c.target_uid == 2).unwrap_or(false);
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
    e_pole.uid = 0; e_pole.side = 1; e_pole.orig_side = 1; e_pole.tile = t_t;
    e_pole.flags = FL_ALIVE | FL_IS_2H | FL_HAS_POLEARM_WEP;
    e_pole.skills = SK_PRIMARY_MELEE;
    e_pole.hp = 100; e_pole.hp_max = 100; e_pole.ap = 9; e_pole.ap_max = 9;
    e_pole.msk = 95; e_pole.r1_msk_unbaked = 95.0; e_pole.dmg_min = 55; e_pole.dmg_max = 70;
    e_pole.pri_ap = 5; e_pole.pri_fat = 12; e_pole.pri_min_r = 1; e_pole.pri_max_r = 2;

    let mut p_shield = tank;
    p_shield.uid = 1; p_shield.side = 0; p_shield.tile = u_t; p_shield.effects = EFF_SHIELDWALL;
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
    b_agg.occ_actor[t_t as usize] = 0;
    b_agg.occ_actor[u_t as usize] = 1;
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
                let (q, _, _, _) = eval_afterstate_teacher_rollouts(st, *uid, cands, REGIME_DEFAULT, 64, 34, base_seed ^ 0xDEAD_BEEF ^ (ni as u64), false, 1, 0.0, 64, None);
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
                    let (q, _, se, _) = eval_afterstate_teacher_rollouts(st, *uid, cands, REGIME_DEFAULT, n_crn, 34, base_seed ^ 0x1111_2222 ^ ((ni as u64) * 31), false, 1, 0.0, n_crn, None);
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

/// Comprehensive deterministic Rust rules-audit probe covering EVERY controlled scenario from
/// `无头引擎规则核查_2026-12-04.xlsx` (Reach halving under net, Net RDef 0.55, Turn-start fatigue cap,
/// Exude Confidence, Whip Disarm 0 dmg, Unhold Fling Back rear & side-rear, Flesh Reforge no-corpse/corpse
/// Bone Armor & Thorns, BGP Raise 2/11/99 45%, Shield Sergeant 2/10, Shield Bash immDaze, Throw Net reach<9,
/// Bullseye unobstructed direct dmg, Pale Unlife 30%, Throw Dirt unlimited, Split Shield fatigue, BF no 0.38 floor, Hook).
#[pyfunction]
fn audit_v180_rules_rs(live_json: &str) -> PyResult<String> {
    let (mut board, _) = parse_live_public_json(live_json, 82).map_err(PyValueError::new_err)?;
    let caster = board.actors[0].tile;
    let focus = board.actors[1].tile;
    let splash = board.actors[2].tile;
    let friend = board.actors[3].tile;
    let mut results = serde_json::Map::new();
    let mut probe = |name: &str, pass: bool| { results.insert(name.to_owned(), serde_json::Value::Bool(pass)); };

    let mut champion = board.fast_clone(24082);
    champion.actors[0].weaken_aoe = false;
    champion.actors[0].weaken_ap = 5;
    champion.actors[0].weaken_range = 5;
    probe("champion_needs_five_ap", !execute_weaken(&mut champion, 0, 1));
    champion.actors[0].ap = 9;
    probe("champion_single_target", execute_weaken(&mut champion, 0, 1)
        && champion.actors[0].ap == 4 && champion.actors[2].hp == 100
        && champion.actors[2].weaken_turns == 0);

    let mut status = board.fast_clone(24082);
    let old_mdef = status.actors[1].effective_mdef(0);
    let old_msk = status.actors[1].effective_msk();
    let cast = execute_weaken(&mut status, 0, 1);
    probe("scourge_four_ap", cast && status.actors[0].ap == 0 && status.actors[0].fat == 12);
    probe("scourge_half_damage", cast && (100 - status.actors[2].hp) == (100 - status.actors[1].hp) / 2);
    probe("scourge_enemy_only", status.actors[3].hp == 100 && status.actors[3].weaken_turns == 0);
    probe("scourge_primary_prey_only", status.actors[1].prey_turns == 2 && status.actors[2].prey_turns == 0);
    probe("weaken_full_debuff", status.actors[1].weaken_turns == 2 && status.actors[2].weaken_turns == 2
        && status.actors[1].effective_msk() == old_msk - 5 && status.actors[1].effective_mdef(0) == old_mdef - 5);
    status.actors[0].ap = 9;
    probe("weaken_once_per_round", !execute_weaken(&mut status, 0, 1));
    probe("weaken_rejects_adjacent", !execute_weaken(&mut board, 0, 3));
    status.actors[1].is_turn_done = 1;
    on_actor_turn_end(&mut status, 1);
    probe("debuff_ticks_at_turn_end", status.actors[1].weaken_turns == 1 && status.actors[1].prey_turns == 1);
    on_actor_turn_end(&mut status, 1);
    probe("debuff_releases_stats", status.actors[1].effective_msk() == old_msk && status.actors[1].effective_mdef(0) == old_mdef);

    let mut ward = board.fast_clone(53082);
    ward.actors[0].r1_msk_unbaked = 300.0;
    ward.actors[0].dmg_min = 100;
    ward.actors[0].dmg_max = 100;
    ward.actors[0].pri_ap = 4;
    ward.actors[0].pri_is_cascade = true;
    ward.actors[1].pale.ward = 2;
    ward.actors[1].hp = 100;
    ward.actors[1].body_arm = 0;
    ward.actors[1].head_arm = 0;
    ward.occ_actor[focus as usize] = -1;
    ward.occ_actor[friend as usize] = 1;
    ward.actors[1].tile = friend;
    ward.actors[3].flags &= !FL_ALIVE;
    let profile = AttackProfile::primary_of(&ward.actors[0]);
    let _ = calc_hitchance(&ward, 0, 1, &profile);
    let _ = expected_damage_against(&ward, 0, 1, &profile);
    probe("preview_preserves_ward", ward.actors[1].pale.ward == 2);
    probe("cascade_first_hit_only", execute_attack(&mut ward, 0, 1, &profile)
        && ward.actors[1].pale.ward == 1 && ward.actors[1].hp < 100 && ward.actors[0].ap == 0);

    let mut nether = board.fast_clone(24082);
    nether.actors[0].skills |= SK_PALE_NETHER_STEP;
    nether.actors[0].r1_msk_unbaked = 300.0;
    nether.actors[0].dmg_min = 100;
    nether.actors[0].dmg_max = 100;
    nether.actors[1].hp = 1;
    probe("nether_kill_refreshes_ward", execute_ghost_skill(&mut nether, 0, NETHER_STEP_KIND, 1)
        && nether.actors[0].tile != caster && !nether.actors[1].alive() && nether.actors[0].pale.ward == 1);

    let mut banshee = board.fast_clone(24082);
    banshee.actors[0].ap = 9;
    banshee.actors[0].skills |= SK_PALE_BANSHEE_WAIL;
    let used = execute_ghost_skill(&mut banshee, 0, BANSHEE_WAIL_KIND, usize::MAX);
    probe("banshee_six_ap", used && banshee.actors[0].ap == 3 && banshee.actors[0].pale.banshee_used);
    banshee.actors[0].ap = 9;
    banshee.round += 1;
    probe("banshee_once_per_battle", !execute_ghost_skill(&mut banshee, 0, BANSHEE_WAIL_KIND, usize::MAX));

    let mut wail = board.fast_clone(24082);
    wail.actors[0].ap = 9;
    wail.actors[0].brav = 300;
    wail.actors[0].skills |= SK_PALE_HORRIFIC_WAIL;
    wail.actors[0].pale.traits |= GHOST_GRIEF_ECHO;
    wail.actors[1].brav = 0;
    let used = execute_ghost_skill(&mut wail, 0, HORRIFIC_WAIL_KIND, 1);
    probe("horrific_wail_two_checks", used && wail.actors[0].ap == 4
        && wail.actors[1].pale.shaken_stacks == 2 && wail.actors[1].hp == 76);
    probe("grief_echo_marks_nearby", wail.actors[1].pale.malaise);

    let mut veil = board.fast_clone(24082);
    veil.actors[0].r1_msk_unbaked = 300.0;
    veil.actors[0].morale = MORALE_BREAKING;
    veil.actors[0].brav = 0;
    veil.actors[1].skills |= SK_PALE_BANSHEE_WAIL;
    let profile = AttackProfile::primary_of(&veil.actors[0]);
    probe("whimpering_veil", execute_attack(&mut veil, 0, 1, &profile)
        && veil.actors[1].pale.banshee_veil_round == veil.round as i16 && veil.actors[1].hp == 100);

    let mut reform = board.fast_clone(24082);
    reform.actors[1].pale.traits |= GHOST_REFORM;
    apply_direct_hp_damage(&mut reform, 0, 1, 100);
    probe("reform_once_30_percent_with_ward", reform.actors[1].hp == 30 && reform.actors[1].pale.ward == 1
        && reform.actors[1].pale.reform_spent);
    apply_direct_hp_damage(&mut reform, 0, 1, 30);
    probe("reform_spent", !reform.actors[1].alive());

    let mut mist = board.fast_clone(24082);
    mist.round = 4;
    mist.actors[0].pale.traits |= GHOST_MIST_WARD | GHOST_ETHEREAL_VEIL;
    mist.actors[0].pale.mist_round = 1;
    mist.actors[0].hp = 50;
    mist.actors[0].pale.followers |= FOLLOWER_EMBALMER;
    let _ = on_actor_turn_start(&mut mist, 0);
    probe("mist_refresh_round_four", mist.actors[0].pale.ward == 1 && mist.actors[0].pale.mist_round == 4);
    probe("ethereal_veil_stacks", mist.actors[0].pale.ether_stacks == 1);
    probe("embalmer_four_percent", mist.actors[0].hp == 54);

    let mut terrain = board.fast_clone(24082);
    terrain.actors[0].flags2 |= FL2_PALE_GHOST;
    let mut map = (*terrain.map).clone();
    map.levels[splash as usize] = map.levels[focus as usize] + 3;
    map.bad_terrain[splash as usize] = 1;
    terrain.map = std::sync::Arc::new(map);
    terrain.occ_actor[splash as usize] = -1;
    terrain.occ_actor[focus as usize] = 0;
    terrain.actors[0].tile = focus;
    terrain.actors[0].pale.followers |= FOLLOWER_IGNORE_ZOC;
    let reach = crate::hex::compute_reachable(&terrain, 0, 9);
    probe("ghost_movement_elevation", reach.best_ap[splash as usize] == 5);
    let roster = generate_procedural_battle(82, 2, 10, 0);
    let ghosts: Vec<_> = roster.actors[..roster.n_actors].iter().filter(|a| a.is_pale_ghost()).collect();
    probe("procedural_ghost_all_six_branches", ghosts.len() == 7
        && ghosts[3].pale.traits & GHOST_MIST_WARD != 0
        && ghosts[4].skills & SK_PALE_BANSHEE_WAIL != 0
        && ghosts[5].skills & SK_PALE_NETHER_STEP != 0
        && ghosts[6].pale.ward == 2);

    Ok(serde_json::Value::Object(results).to_string())
}

#[pyfunction]
fn audit_rules_fixes_rs(json_str: &str) -> PyResult<String> {
    let base = parse_snapshot_json(json_str, 8099).map_err(PyValueError::new_err)?;

    // Find a flat interior line `(r_t <- u_t -> t_t)` plus a side-rear tile `sr_t` and a far tile `far_t` (dist >= 10)
    let mut u_t: i16 = -1;
    let mut t_t: i16 = -1;
    let mut r_t: i16 = -1;
    let mut sr_t: i16 = -1;
    'find_flat: for cand_u in 0..base.map.n_tiles {
        if base.map.static_blocked[cand_u] != 0 { continue; }
        for d in 0..6 {
            let nb = base.map.neighbors[cand_u][d];
            if nb < 0 || base.map.static_blocked[nb as usize] != 0 { continue; }
            let d_back = (d + 3) % 6;
            let rear = base.map.neighbors[cand_u][d_back];
            let sr = base.map.neighbors[cand_u][(d_back + 1) % 6];
            if rear < 0 || sr < 0 || base.map.static_blocked[rear as usize] != 0 || base.map.static_blocked[sr as usize] != 0 {
                continue;
            }
            if base.map.levels[nb as usize] == base.map.levels[cand_u]
                && base.map.levels[rear as usize] == base.map.levels[cand_u]
                && base.map.levels[sr as usize] == base.map.levels[cand_u]
                && base.map.tile_dist(nb, rear) == 2
            {
                u_t = cand_u as i16;
                t_t = nb;
                r_t = rear;
                sr_t = sr;
                break 'find_flat;
            }
        }
    }
    let mut far_t: i16 = r_t;
    for t in 0..base.map.n_tiles {
        if base.map.static_blocked[t] == 0 && base.map.tile_dist(u_t, t as i16) >= 12 {
            far_t = t as i16;
            break;
        }
    }

    // 1. Rooted Reach halving: reach 8 vs reach 4 -> net halves reach to 4 -> -14% hit chance (59% -> 45%)
    let mut b1 = base.fast_clone(1001);
    for i in 0..MAX_TILES { b1.occ_actor[i] = -1; }
    let mut a1 = FlatActor::default();
    a1.uid = 0; a1.side = 0; a1.tile = u_t; a1.flags = FL_ALIVE; a1.skills = SK_PRIMARY_MELEE;
    a1.msk = 55; a1.r1_msk_unbaked = 55.0; a1.reach = 8; a1.aff_reach = 1; a1.off_ri = 0; a1.def_ri = 0;
    let mut d1 = FlatActor::default();
    d1.uid = 1; d1.side = 1; d1.tile = t_t; d1.flags = FL_ALIVE; d1.skills = SK_PRIMARY_MELEE;
    d1.mdef = 10; d1.r1_mdef_unbaked = 10.0; d1.reach = 4; d1.aff_reach = 1; d1.off_ri = 0; d1.def_ri = 0;
    b1.actors[0] = a1; b1.actors[1] = d1; b1.n_actors = 2;
    b1.occ_actor[u_t as usize] = 0; b1.occ_actor[t_t as usize] = 1;
    let p1 = AttackProfile::primary_of(&b1.actors[0]);
    let hc_unnet = calc_hitchance(&b1, 0, 1, &p1);
    b1.actors[0].effects |= EFF_NET;
    let hc_net = calc_hitchance(&b1, 0, 1, &p1);
    let rooted_reach_ok = hc_unnet == 59 && hc_net == 45;

    // 2. Normal Net RDef: 40 -> 22 (NOT 30!)
    let mut d_rdef = FlatActor::default();
    d_rdef.flags = FL_ALIVE; d_rdef.rdef = 40; d_rdef.r1_rdef_unbaked = 40.0;
    let rdef_before = d_rdef.effective_rdef(0);
    d_rdef.effects |= EFF_NET;
    let rdef_after = d_rdef.effective_rdef(0);
    let net_rdef_ok = rdef_before == 40 && rdef_after == 22;

    // 3. Turn-start Fatigue Cap: fat=100, fat_max=100, fat_rec=5 -> 85 (NOT 95!)
    let mut b3 = base.fast_clone(1003);
    for i in 0..MAX_TILES { b3.occ_actor[i] = -1; }
    let mut f3 = FlatActor::default();
    f3.uid = 0; f3.side = 0; f3.tile = u_t; f3.flags = FL_ALIVE; f3.hp = 80; f3.hp_max = 80;
    f3.fat = 100; f3.fat_max = 100; f3.fat_rec = 5;
    b3.actors[0] = f3; b3.n_actors = 1; b3.occ_actor[u_t as usize] = 0;
    on_actor_turn_start(&mut b3, 0);
    let fat_after_start = b3.actors[0].fat;
    let fatigue_cap_ok = fat_after_start == 85;

    // 4. Exude Confidence: steady holder adj to wavering ally -> ally morale 2 -> 3 at holder turn start
    let mut b4 = base.fast_clone(1004);
    for i in 0..MAX_TILES { b4.occ_actor[i] = -1; }
    let mut h4 = FlatActor::default();
    h4.uid = 0; h4.side = 0; h4.tile = u_t; h4.flags = FL_ALIVE; h4.hp = 80; h4.hp_max = 80;
    h4.morale = MORALE_STEADY; h4.perks = PERK_EXUDE_CONFIDENCE;
    let mut al4 = FlatActor::default();
    al4.uid = 1; al4.side = 0; al4.tile = t_t; al4.flags = FL_ALIVE; al4.hp = 80; al4.hp_max = 80;
    al4.morale = MORALE_WAVERING;
    b4.actors[0] = h4; b4.actors[1] = al4; b4.n_actors = 2;
    b4.occ_actor[u_t as usize] = 0; b4.occ_actor[t_t as usize] = 1;
    on_actor_turn_start(&mut b4, 0);
    let exude_ally_morale = b4.actors[1].morale;
    let exude_confidence_ok = exude_ally_morale == MORALE_STEADY;

    // 5. Whip Disarm deals 0 HP damage on hit
    let mut b5 = base.fast_clone(1005);
    for i in 0..MAX_TILES { b5.occ_actor[i] = -1; }
    let mut w5 = FlatActor::default();
    w5.uid = 0; w5.side = 0; w5.tile = u_t; w5.flags = FL_ALIVE; w5.skills = SK_PRIMARY_MELEE | SK_DISARM;
    w5.msk = 120; w5.r1_msk_unbaked = 120.0; w5.dmg_min = 25; w5.dmg_max = 35; w5.ap = 9; w5.hp = 80; w5.hp_max = 80;
    let mut t5 = FlatActor::default();
    t5.uid = 1; t5.side = 1; t5.tile = t_t; t5.flags = FL_ALIVE; t5.mdef = 0; t5.r1_mdef_unbaked = 0.0;
    t5.hp = 100; t5.hp_max = 100;
    b5.actors[0] = w5; b5.actors[1] = t5; b5.n_actors = 2;
    b5.occ_actor[u_t as usize] = 0; b5.occ_actor[t_t as usize] = 1;
    let mut p_dis = AttackProfile::primary_of(&b5.actors[0]);
    p_dis.is_disarm = true; p_dis.ap_cost = 5; p_dis.fat_cost = 20; p_dis.hit_bonus = -10;
    execute_attack(&mut b5, 0, 1, &p_dis);
    let whip_disarm_zero_dmg_ok = b5.actors[1].disarm_turns >= 1 && b5.actors[1].hp == 100;

    // 6. Flesh Reforge: no corpse refused; with corpse leaves HP=20, BodyArm=20, adds BoneArmor=60, BoneThorns=15 & reflects melee!
    let mut b6 = base.fast_clone(1006);
    for i in 0..MAX_TILES { b6.occ_actor[i] = -1; b6.corpse_tile[i] = 0; }
    let mut ch6 = FlatActor::default();
    ch6.uid = 0; ch6.side = 0; ch6.tile = u_t; ch6.flags = FL_ALIVE | FL_CHIEF;
    ch6.skills = SK_FLESH_REFORGE; ch6.will = 40; ch6.ap = 9; ch6.ap_max = 9; ch6.hp = 90; ch6.hp_max = 90;
    let mut ud6 = FlatActor::default();
    ud6.uid = 1; ud6.side = 0; ud6.tile = t_t; ud6.flags = FL_ALIVE | FL_UNDEAD;
    ud6.hp = 20; ud6.hp_max = 100; ud6.body_arm = 20; ud6.body_arm_max = 100; ud6.head_arm = 20; ud6.head_arm_max = 100;
    let mut foe6 = FlatActor::default();
    foe6.uid = 2; foe6.side = 1; foe6.tile = r_t; foe6.flags = FL_ALIVE; foe6.hp = 100; foe6.hp_max = 100;
    b6.actors[0] = ch6; b6.actors[1] = ud6; b6.actors[2] = foe6; b6.n_actors = 3;
    b6.occ_actor[u_t as usize] = 0; b6.occ_actor[t_t as usize] = 1; b6.occ_actor[r_t as usize] = 2;
    let _ = step_actor_regime(&mut b6, 0, REGIME_DEFAULT);
    let fr_no_corpse_ok = b6.actors[1].hp == 20 && b6.actors[1].body_arm == 20 && (b6.actors[1].effects & EFF_GRAFT_BONE) == 0;
    // Now add corpse on ally tile and cast via action 31
    b6.actors[0].ap = 9; b6.actors[0].fat = 0;
    b6.corpse_tile[t_t as usize] = 1; b6.corpse_max_hp[t_t as usize] = 90;
    let c31 = CandidateAction { kind: 31, slot_idx: -1, dest_tile: u_t, target_uid: 1, prio_q: 95 };
    let _ = execute_candidate_rs(&mut b6, 0, &c31, REGIME_DEFAULT);
    let fr_with_corpse_ok = b6.corpse_tile[t_t as usize] == 0
        && b6.actors[1].hp == 20
        && b6.actors[1].body_arm == 20
        && (b6.actors[1].effects & EFF_GRAFT_BONE) != 0
        && b6.actors[1].bone_arm_pool == 60
        && b6.actors[1].bone_thorns == 15
        && b6.actors[0].ap == 5;
    // Test thorns reflection on enemy melee attack (even miss!)
    b6.actors[0].tile = sr_t; b6.occ_actor[u_t as usize] = 2; b6.occ_actor[sr_t as usize] = 0; b6.occ_actor[r_t as usize] = -1;
    b6.actors[2].tile = u_t; b6.actors[2].hp = 100; b6.actors[2].hp_max = 100;
    b6.actors[2].msk = 5; b6.actors[2].r1_msk_unbaked = 5.0; b6.actors[2].ap = 9;
    b6.actors[2].skills = SK_PRIMARY_MELEE;
    let p_th = AttackProfile::primary_of(&b6.actors[2]);
    execute_attack(&mut b6, 2, 1, &p_th);
    let bone_thorns_ok = b6.actors[2].hp == 85;

    // 6b. Mastered Flesh Reforge (3 AP / 11 Fat / Range 5): both controlled & parsed directly from real snapshot if present!
    let mut b6m = base.fast_clone(10061);
    let parsed_rf_uid = (0..b6m.n_actors).find(|&i| b6m.actors[i].alive() && (b6m.actors[i].skills & SK_FLESH_REFORGE) != 0);
    let (fr_mastered_parsed_ap, fr_mastered_parsed_fat, fr_mastered_ok) = if let Some(cuid) = parsed_rf_uid {
        let p_ap = b6m.actors[cuid].reforge_ap;
        let p_fat = b6m.actors[cuid].reforge_fat;
        let mut tuid_opt: Option<usize> = None;
        for i in 0..b6m.n_actors {
            if i != cuid && b6m.actors[i].alive() && b6m.actors[i].side == b6m.actors[cuid].side && b6m.actors[i].is_undead() && !b6m.actors[i].is_summon() {
                tuid_opt = Some(i);
                break;
            }
        }
        let ok = if let Some(tuid) = tuid_opt {
            let fuid_opt = (0..b6m.n_actors).find(|&i| b6m.actors[i].alive() && b6m.actors[i].side != b6m.actors[cuid].side && !b6m.actors[i].non_combatant());
            for i in 0..MAX_TILES { b6m.occ_actor[i] = -1; b6m.corpse_tile[i] = 0; }
            for i in 0..b6m.n_actors {
                if i != cuid && i != tuid && Some(i) != fuid_opt {
                    b6m.actors[i].flags &= !FL_ALIVE;
                    b6m.actors[i].tile = -1;
                }
            }
            b6m.actors[cuid].tile = u_t; b6m.occ_actor[u_t as usize] = cuid as i16;
            b6m.actors[tuid].tile = t_t; b6m.occ_actor[t_t as usize] = tuid as i16;
            if let Some(fuid) = fuid_opt {
                b6m.actors[fuid].tile = r_t; b6m.occ_actor[r_t as usize] = fuid as i16;
            }
            b6m.actors[cuid].ap = p_ap as i16; b6m.actors[cuid].fat = 0; b6m.actors[cuid].fat_max = 100;
            b6m.actors[tuid].effects &= !(EFF_GRAFT_BONE | EFF_GRAFT_TENDON);
            b6m.corpse_tile[t_t as usize] = 1; b6m.corpse_max_hp[t_t as usize] = 90;
            let has_cand = generate_candidates_rs(&b6m, cuid, 12).iter().any(|c| c.kind == 31 && c.target_uid == tuid as i16);
            let exec_ok = execute_flesh_reforge(&mut b6m, cuid, tuid);
            has_cand && exec_ok && b6m.actors[cuid].ap == 0 && b6m.actors[cuid].fat == (p_fat as i16)
        } else {
            false
        };
        (p_ap, p_fat, ok)
    } else {
        for i in 0..MAX_TILES { b6m.occ_actor[i] = -1; b6m.corpse_tile[i] = 0; }
        let mut chm = ch6;
        chm.reforge_ap = 3; chm.reforge_fat = 11; chm.reforge_range = 5;
        chm.ap = 3; chm.fat = 0; chm.fat_max = 100;
        b6m.actors[0] = chm; b6m.actors[1] = ud6; b6m.actors[2] = foe6; b6m.n_actors = 3;
        b6m.occ_actor[u_t as usize] = 0; b6m.occ_actor[t_t as usize] = 1; b6m.occ_actor[r_t as usize] = 2;
        b6m.corpse_tile[t_t as usize] = 1; b6m.corpse_max_hp[t_t as usize] = 90;
        let has_cand = generate_candidates_rs(&b6m, 0, 12).iter().any(|c| c.kind == 31 && c.target_uid == 1);
        let exec_ok = execute_flesh_reforge(&mut b6m, 0, 1);
        (3, 11, has_cand && exec_ok && b6m.actors[0].ap == 0 && b6m.actors[0].fat == 11)
    };

    // 7. BGP Raise Undead (2 AP / 11 Fat / Range 99, 45% HP & remaining armor on ordinary corpse)
    let mut b7 = base.fast_clone(1007);
    for i in 0..MAX_TILES { b7.occ_actor[i] = -1; b7.corpse_tile[i] = 0; }
    let mut ch7 = FlatActor::default();
    ch7.uid = 0; ch7.side = 0; ch7.tile = u_t; ch7.flags = FL_ALIVE | FL_CHIEF;
    ch7.skills = SK_BGP_RAISE; ch7.raise_ap = 2; ch7.raise_fat = 11; ch7.raise_range = 99;
    ch7.ap = 9; ch7.fat = 0; ch7.fat_max = 100; ch7.hp = 90; ch7.hp_max = 90;
    b7.actors[0] = ch7; b7.n_actors = 1; b7.occ_actor[u_t as usize] = 0;
    b7.corpse_tile[far_t as usize] = 1; b7.corpse_max_hp[far_t as usize] = 100; b7.corpse_armor[far_t as usize] = 80;
    b7.corpse_armor_parts[far_t as usize] = [13, 67, 110, 205];
    let bgp_ok_run = execute_raise_undead_skill(&mut b7, 0, far_t, true);
    let bgp_raise_ok = bgp_ok_run
        && b7.actors[0].ap == 7
        && b7.actors[0].fat == 11
        && b7.n_actors == 2
        && b7.actors[1].hp == 45
        && b7.actors[1].head_arm == 13
        && b7.actors[1].body_arm == 67
        && b7.actors[1].head_arm_max == 110
        && b7.actors[1].body_arm_max == 205;

    // 8. Shield Sergeant 2-tile cost discount (2 AP / 10 Fat)
    let mut b8 = base.fast_clone(1008);
    for i in 0..MAX_TILES { b8.occ_actor[i] = -1; }
    let mut s8 = FlatActor::default();
    s8.uid = 0; s8.side = 0; s8.tile = t_t; s8.flags = FL_ALIVE | FL_HAS_SHIELD; s8.sh_cond = 40;
    s8.skills = SK_SHIELDWALL; s8.ap = 9; s8.fat = 0; s8.fat_max = 100; s8.hp = 80; s8.hp_max = 80;
    let mut sgt8 = FlatActor::default();
    sgt8.uid = 1; sgt8.side = 0; sgt8.tile = r_t; sgt8.flags = FL_ALIVE | FL_HAS_SHIELD; sgt8.sh_cond = 40;
    sgt8.perks = PERK_SHIELD_SERGEANT; sgt8.hp = 80; sgt8.hp_max = 80;
    b8.actors[0] = s8; b8.actors[1] = sgt8; b8.n_actors = 2;
    b8.occ_actor[t_t as usize] = 0; b8.occ_actor[r_t as usize] = 1;
    let c5 = CandidateAction { kind: 5, slot_idx: -1, dest_tile: t_t, target_uid: -1, prio_q: 88 };
    let _ = execute_candidate_rs(&mut b8, 0, &c5, REGIME_DEFAULT);
    let shield_sgt_ok = b8.actors[0].ap == 7 && b8.actors[0].fat == 10 && (b8.actors[0].effects & EFF_SHIELDWALL) != 0;

    // 9. Shield Bash filters strictly by `!imm_daze` (allows rooted, blocks FL2_IMM_DAZE) + Net blocks base_reach >= 9
    let mut b9 = base.fast_clone(1009);
    for i in 0..MAX_TILES { b9.occ_actor[i] = -1; }
    let mut u9 = FlatActor::default();
    u9.uid = 0; u9.side = 0; u9.tile = u_t; u9.flags = FL_ALIVE | FL_HAS_SHIELD; u9.sh_cond = 40;
    u9.skills = SK_SHIELD_BASH | SK_THROW_NET; u9.ap = 9; u9.fat = 0; u9.fat_max = 100; u9.hp = 80; u9.hp_max = 80;
    let mut e_root = FlatActor::default();
    e_root.uid = 1; e_root.side = 1; e_root.tile = t_t; e_root.flags = FL_ALIVE | FL_HVT_ELITE;
    e_root.effects = EFF_NET; e_root.hp = 120; e_root.hp_max = 120; e_root.base_reach = 5;
    let mut e_imm = FlatActor::default();
    e_imm.uid = 2; e_imm.side = 1; e_imm.tile = r_t; e_imm.flags = FL_ALIVE | FL_HVT_ELITE;
    e_imm.flags2 = FL2_IMM_DAZE; e_imm.hp = 120; e_imm.hp_max = 120; e_imm.base_reach = 9;
    b9.actors[0] = u9; b9.actors[1] = e_root; b9.actors[2] = e_imm; b9.n_actors = 3;
    b9.occ_actor[u_t as usize] = 0; b9.occ_actor[t_t as usize] = 1; b9.occ_actor[r_t as usize] = 2;
    let cands9 = generate_candidates_rs(&b9, 0, 12);
    let sb_has_rooted = cands9.iter().any(|c| c.kind == 32 && c.target_uid == 1);
    let sb_skips_immdaze = !cands9.iter().any(|c| c.kind == 32 && c.target_uid == 2);
    let net_skips_reach9 = !cands9.iter().any(|c| c.kind == 6 && c.target_uid == 2);
    let sb_and_net_ok = sb_has_rooted && sb_skips_immdaze && net_skips_reach9;

    // 10. Bullseye unobstructed direct damage (+0.10 bow) & Battle Forged no 0.38 floor & Pale Unlife 30% & Throw Dirt unlimited & Split Shield fatigue & Hook
    let mut b10 = base.fast_clone(1010);
    for i in 0..MAX_TILES { b10.occ_actor[i] = -1; }
    let mut bow = FlatActor::default();
    bow.uid = 0; bow.side = 0; bow.tile = t_t; bow.flags = FL_ALIVE | FL_IS_RANGED | FL_IS_BOW;
    bow.dmg_min = 60; bow.dmg_max = 60; bow.dir_mult = 0.35; bow.arm_mult = 0.60; bow.pri_max_r = 7; bow.ammo = 10;
    let mut arm_t = FlatActor::default();
    arm_t.uid = 1; arm_t.side = 1; arm_t.tile = r_t; arm_t.flags = FL_ALIVE; arm_t.hp = 100; arm_t.hp_max = 100;
    arm_t.body_arm = 150; arm_t.body_arm_max = 150; arm_t.head_arm = 150; arm_t.head_arm_max = 150;
    b10.actors[0] = bow; b10.actors[1] = arm_t; b10.n_actors = 2;
    b10.occ_actor[t_t as usize] = 0; b10.occ_actor[r_t as usize] = 1;
    let p_bow = AttackProfile::primary_of(&b10.actors[0]);
    let (hp_no_be, _) = expected_damage_against(&b10, 0, 1, &p_bow);
    b10.actors[0].perks |= PERK_BULLSEYE;
    let (hp_with_be, _) = expected_damage_against(&b10, 0, 1, &p_bow);
    let bullseye_ok = hp_with_be > hp_no_be + 3.0;

    // Battle Forged no 0.38 floor: tot_arm = 1400 -> 1 - 0.0005*1400 = 0.30 (raw_arm=100 -> arm_loss=30, NOT 38!)
    let mut bf_t = FlatActor::default();
    bf_t.perks = PERK_BATTLE_FORGED; bf_t.body_arm = 700; bf_t.head_arm = 700; bf_t.hp = 100; bf_t.hp_max = 100;
    let (_, bf_arm_loss) = calc_hit_damage_received(&bf_t, &bow, &p_bow, false, 100.0, 100.0, 0.0);
    let bf_no_floor_ok = bf_arm_loss == 30;

    // Pale Unlife 30% cheat-death + Throw Dirt unlimited + Split Shield fatigue + Hook candidate
    let mut b11 = base.fast_clone(1011);
    for i in 0..MAX_TILES { b11.occ_actor[i] = -1; }
    let mut k11 = FlatActor::default();
    k11.uid = 0; k11.side = 0; k11.tile = u_t; k11.flags = FL_ALIVE; k11.skills = SK_PRIMARY_MELEE | SK_THROW_DIRT | SK_SPLIT_SHIELD;
    k11.msk = 130; k11.r1_msk_unbaked = 130.0; k11.dmg_min = 80; k11.dmg_max = 80; k11.dir_mult = 1.0; k11.ap = 12; k11.ap_max = 12; k11.sh_dmg = 24;
    let mut v11 = FlatActor::default();
    v11.uid = 1; v11.side = 1; v11.tile = t_t; v11.flags = FL_ALIVE | FL_UNDEAD | FL_HAS_SHIELD; v11.sh_cond = 40;
    v11.perks = PERK_PALE_UNLIFE; v11.hp = 10; v11.hp_max = 100; v11.mdef = 0; v11.r1_mdef_unbaked = 0.0;
    b11.actors[0] = k11; b11.actors[1] = v11; b11.n_actors = 2;
    b11.occ_actor[u_t as usize] = 0; b11.occ_actor[t_t as usize] = 1;
    let p_k11 = AttackProfile::primary_of(&b11.actors[0]);
    execute_attack(&mut b11, 0, 1, &p_k11);
    let pale_unlife_ok = b11.actors[1].alive() && b11.actors[1].hp == 30 && b11.actors[1].unlife_used == 1;

    // Throw Dirt unlimited
    let c34 = CandidateAction { kind: 34, slot_idx: -1, dest_tile: u_t, target_uid: 1, prio_q: 89 };
    let _ = execute_candidate_rs(&mut b11, 0, &c34, REGIME_DEFAULT);
    let throw_dirt_ok = (b11.actors[0].skills & SK_THROW_DIRT) != 0 && (b11.actors[1].effects & EFF_DISTRACTED) != 0;

    // Split Shield fatigue on living target
    b11.actors[1].flags &= !FL_UNDEAD; b11.actors[1].fat = 10; b11.actors[1].fat_max = 100; b11.actors[0].ap = 9;
    let c33 = CandidateAction { kind: 33, slot_idx: -1, dest_tile: u_t, target_uid: 1, prio_q: 79 };
    let _ = execute_candidate_rs(&mut b11, 0, &c33, REGIME_DEFAULT);
    let split_shield_fat_ok = b11.actors[1].sh_cond == 16 && b11.actors[1].fat == 34;

    // Hook candidate (kind 37) pulls dist 2 target to dist 1 (`u_t`) and pays exact `hook_ap=5 / hook_fat=19`
    let mut b12 = base.fast_clone(1012);
    for i in 0..MAX_TILES { b12.occ_actor[i] = -1; }
    let mut hk = FlatActor::default();
    hk.uid = 0; hk.side = 0; hk.tile = t_t; hk.flags = FL_ALIVE | FL_IS_2H | FL_HAS_POLEARM_WEP;
    hk.skills = SK_PRIMARY_MELEE | SK_HOOK; hk.hook_ap = 5; hk.hook_fat = 19;
    hk.msk = 130; hk.r1_msk_unbaked = 130.0; hk.ap = 9; hk.fat = 0; hk.fat_max = 100; hk.hp = 80; hk.hp_max = 80;
    let mut ht = FlatActor::default();
    ht.uid = 1; ht.side = 1; ht.tile = r_t; ht.flags = FL_ALIVE; ht.mdef = 0; ht.r1_mdef_unbaked = 0.0; ht.hp = 80; ht.hp_max = 80;
    b12.actors[0] = hk; b12.actors[1] = ht; b12.n_actors = 2;
    b12.occ_actor[t_t as usize] = 0; b12.occ_actor[r_t as usize] = 1;
    let cands12 = generate_candidates_rs(&b12, 0, 12);
    let has_hook_cand = cands12.iter().any(|c| c.kind == 37 && c.target_uid == 1);
    let c37 = CandidateAction { kind: 37, slot_idx: -1, dest_tile: t_t, target_uid: 1, prio_q: 88 };
    let _ = execute_candidate_rs(&mut b12, 0, &c37, REGIME_DEFAULT);
    let hook_ok = has_hook_cand
        && b12.actors[1].tile == u_t
        && (b12.actors[1].effects & EFF_STAGGERED) != 0
        && b12.actors[0].ap == 4
        && b12.actors[0].fat == 19;

    // 13. R04 Guard corpse (flag 3 = PRESENT|GUARD) MUST be rejected by Flesh Reforge
    let mut b13 = base.fast_clone(1013);
    for i in 0..MAX_TILES { b13.occ_actor[i] = -1; b13.corpse_tile[i] = 0; }
    let mut ch13 = ch6; ch13.ap = 9; ch13.fat = 0; ch13.reforge_ap = 3; ch13.reforge_fat = 11; ch13.reforge_range = 5;
    let mut ud13 = ud6; ud13.effects = 0; ud13.bone_arm_pool = 0;
    b13.actors[0] = ch13; b13.actors[1] = ud13; b13.n_actors = 2;
    b13.occ_actor[u_t as usize] = 0; b13.occ_actor[t_t as usize] = 1;
    b13.corpse_tile[t_t as usize] = CORPSE_PRESENT | CORPSE_GUARD;
    b13.corpse_max_hp[t_t as usize] = 120;
    let fr_guard_blocked = !execute_flesh_reforge(&mut b13, 0, 1)
        && b13.corpse_tile[t_t as usize] == (CORPSE_PRESENT | CORPSE_GUARD)
        && b13.actors[1].bone_arm_pool == 0;

    // 14. R07 Pale Soul Chain: rejects ordinary non-collectible unit at 40% HP; accepts FL2_SOUL_COLLECTIBLE & spends 16 Fat!
    let mut b14 = base.fast_clone(1014);
    for i in 0..MAX_TILES { b14.occ_actor[i] = -1; }
    let mut ch14 = FlatActor::default();
    ch14.uid = 0; ch14.side = 0; ch14.tile = u_t; ch14.flags = FL_ALIVE | FL_CHIEF;
    ch14.skills = SK_PALE_SOUL_CHAIN; ch14.ap = 9; ch14.fat = 0; ch14.fat_max = 100; ch14.hp = 90; ch14.hp_max = 90;
    let mut nom14 = FlatActor::default();
    nom14.uid = 1; nom14.side = 1; nom14.tile = t_t; nom14.flags = FL_ALIVE;
    nom14.hp = 40; nom14.hp_max = 100;
    b14.actors[0] = ch14; b14.actors[1] = nom14; b14.n_actors = 2;
    b14.occ_actor[u_t as usize] = 0; b14.occ_actor[t_t as usize] = 1;
    let _ = step_actor_regime(&mut b14, 0, REGIME_DEFAULT);
    let sc_reject_nomad = b14.soul_chain_marked_uid < 0 && (b14.actors[1].effects & EFF_PALE_BOUND_SOUL) == 0;
    b14.actors[0].ap = 9; b14.actors[0].fat = 0;
    b14.actors[1].flags2 |= FL2_SOUL_COLLECTIBLE;
    let _ = step_actor_regime(&mut b14, 0, REGIME_DEFAULT);
    let soul_chain_species_fat_ok = sc_reject_nomad
        && b14.soul_chain_marked_uid == 1
        && (b14.actors[1].effects & EFF_PALE_BOUND_SOUL) != 0
        && b14.actors[0].fat == 16;

    // 15. R08 Pale Soul Bind: ignores non-soulbound corpse at dist 2; raises CORPSE_SOULBIND corpse at far_t (>=12 tiles, range 99)!
    let mut b15 = base.fast_clone(1015);
    for i in 0..MAX_TILES { b15.occ_actor[i] = -1; b15.corpse_tile[i] = 0; }
    let mut ch15 = FlatActor::default();
    ch15.uid = 0; ch15.side = 0; ch15.tile = u_t; ch15.flags = FL_ALIVE | FL_CHIEF;
    ch15.skills = SK_PALE_SOUL_BIND; ch15.ap = 9; ch15.fat = 0; ch15.fat_max = 100; ch15.hp = 90; ch15.hp_max = 90;
    let mut foe15 = FlatActor::default();
    foe15.uid = 1; foe15.side = 1; foe15.tile = r_t; foe15.flags = FL_ALIVE; foe15.hp = 100; foe15.hp_max = 100;
    b15.actors[0] = ch15; b15.actors[1] = foe15; b15.n_actors = 2;
    b15.occ_actor[u_t as usize] = 0; b15.occ_actor[r_t as usize] = 1;
    b15.corpse_tile[t_t as usize] = CORPSE_PRESENT; b15.corpse_max_hp[t_t as usize] = 100;
    let _ = step_actor_regime(&mut b15, 0, REGIME_DEFAULT);
    let sb_reject_plain = b15.soul_bind_used == 0 && b15.corpse_tile[t_t as usize] == CORPSE_PRESENT;
    b15.actors[0].ap = 9; b15.actors[0].fat = 0;
    b15.corpse_tile[far_t as usize] = CORPSE_PRESENT | CORPSE_SOULBIND;
    b15.corpse_max_hp[far_t as usize] = 160; b15.corpse_armor[far_t as usize] = 200;
    let _ = step_actor_regime(&mut b15, 0, REGIME_DEFAULT);
    let soul_bind_range99_ok = sb_reject_plain
        && b15.soul_bind_used == 1
        && b15.corpse_tile[far_t as usize] == 0
        && b15.n_actors == 3
        && b15.actors[2].tile == far_t;

    // 16. R09 Unhold Fling Back elevation fall formula (0->0=10, 1->0=10, 1->-1=20) & NO Stagger
    let mut fling_dmgs = [0i16; 3];
    let mut fling_no_stagger = true;
    for (idx_e, &(src_l, dst_l)) in [(0i8, 0i8), (1i8, 0i8), (1i8, -1i8)].iter().enumerate() {
        let mut fmap_e = (*base.map).clone();
        fmap_e.levels[u_t as usize] = 0;
        fmap_e.levels[t_t as usize] = src_l;
        fmap_e.levels[r_t as usize] = dst_l;
        let mut bf = base.fast_clone(1016 + idx_e as u64);
        bf.map = std::sync::Arc::new(fmap_e);
        for i in 0..MAX_TILES { bf.occ_actor[i] = -1; }
        let mut u_f = FlatActor::default();
        u_f.uid = 0; u_f.side = 1; u_f.tile = u_t; u_f.flags = FL_ALIVE | FL_BEAST;
        u_f.skills = SK_FLING_BACK; u_f.hp = 500; u_f.hp_max = 500; u_f.ap = 9; u_f.fat = 0; u_f.fat_max = 200;
        let mut t_f = FlatActor::default();
        t_f.uid = 1; t_f.side = 0; t_f.tile = t_t; t_f.flags = FL_ALIVE;
        t_f.hp = 100; t_f.hp_max = 100; t_f.recv_tot = 1.0;
        bf.actors[0] = u_f; bf.actors[1] = t_f; bf.n_actors = 2;
        bf.occ_actor[u_t as usize] = 0; bf.occ_actor[t_t as usize] = 1;
        let ok = execute_fling_back(&mut bf, 0, 1);
        fling_dmgs[idx_e] = if ok { 100 - bf.actors[1].hp } else { -1 };
        if (bf.actors[1].effects & EFF_STAGGERED) != 0 || bf.actors[1].stagger_turns != 0 {
            fling_no_stagger = false;
        }
    }
    let fling_elev_ok = fling_dmgs == [10, 10, 20] && fling_no_stagger;

    // 17. R12 Possess Undead mastered 3 AP / 12 Fat (both real snapshot parse if present & controlled!)
    let mut b17 = base.fast_clone(1017);
    let parsed_pos_uid = (0..b17.n_actors).find(|&i| b17.actors[i].alive() && (b17.actors[i].skills & SK_POSSESS) != 0);
    let (pos_parsed_ap, pos_parsed_fat, possess_mastered_ok) = if let Some(puid) = parsed_pos_uid {
        let pap = b17.actors[puid].possess_ap;
        let pfat = b17.actors[puid].possess_fat;
        let tuid_opt = (0..b17.n_actors).find(|&i| i != puid && b17.actors[i].alive() && b17.actors[i].side == b17.actors[puid].side && b17.actors[i].is_undead());
        let ok = if let Some(tuid) = tuid_opt {
            b17.actors[puid].ap = pap as i16;
            b17.actors[puid].fat = 0;
            b17.actors[puid].fat_max = 100;
            b17.actors[tuid].possessed_turns = 0;
            b17.actors[tuid].effects &= !EFF_POSSESSED;
            let has_cand = generate_candidates_rs(&b17, puid, 12).iter().any(|c| c.kind == 30 && c.target_uid == tuid as i16);
            let exec_ok = execute_possess_skill(&mut b17, puid, tuid);
            has_cand && exec_ok && b17.actors[puid].ap == 0 && b17.actors[puid].fat == pfat as i16
        } else {
            false
        };
        (pap, pfat, ok)
    } else {
        for i in 0..MAX_TILES { b17.occ_actor[i] = -1; }
        let mut chp = ch6; chp.skills = SK_POSSESS; chp.possess_ap = 3; chp.possess_fat = 12; chp.possess_range = 99;
        chp.ap = 3; chp.fat = 0; chp.fat_max = 100;
        b17.actors[0] = chp; b17.actors[1] = ud6; b17.actors[2] = foe6; b17.n_actors = 3;
        b17.occ_actor[u_t as usize] = 0; b17.occ_actor[t_t as usize] = 1; b17.occ_actor[r_t as usize] = 2;
        let has_cand = generate_candidates_rs(&b17, 0, 12).iter().any(|c| c.kind == 30 && c.target_uid == 1);
        let exec_ok = execute_possess_skill(&mut b17, 0, 1);
        (3, 12, has_cand && exec_ok && b17.actors[0].ap == 0 && b17.actors[0].fat == 12)
    };

    // 18. R13 RF Bloodlust: 3 cleaver fatalities -> stacks stay [2, 2, 2] (MaxStacks=2), non-fatality adds 0
    let mut b18 = base.fast_clone(1018);
    for i in 0..MAX_TILES { b18.occ_actor[i] = -1; }
    let mut k18 = FlatActor::default();
    k18.uid = 0; k18.side = 0; k18.tile = u_t; k18.flags = FL_ALIVE | FL_HAS_CLEAVER_WEP;
    k18.perks2 = PERK2_BLOODLUST | PERK2_SANGUINARY; k18.hp = 100; k18.hp_max = 100; k18.ap = 9; k18.ap_max = 9;
    b18.actors[0] = k18;
    let mut bl_seq = [0u8; 3];
    for vi in 1..=4 {
        let mut v = FlatActor::default();
        v.uid = vi as u16; v.side = 1; v.tile = t_t; v.flags = FL_ALIVE; v.hp = 10; v.hp_max = 60;
        b18.actors[vi] = v;
    }
    b18.n_actors = 5;
    // First test non-fatality kill -> 0 stacks
    on_actor_killed_ext(&mut b18, Some(0), 4, false, true, false);
    let bl_non_fat_zero = b18.actors[0].bloodlust_stacks == 0;
    for vi in 1..=3 {
        on_actor_killed_ext(&mut b18, Some(0), vi, true, true, true);
        bl_seq[vi - 1] = b18.actors[0].bloodlust_stacks;
    }
    let bloodlust_cap_ok = bl_non_fat_zero && bl_seq == [2, 2, 2];

    // 19. R14 Natural Zombie Self-Resurrection: 100 max HP -> wakes at exact 45 HP (`config/character.nut:147`)
    let mut b19 = base.fast_clone(1019);
    for i in 0..MAX_TILES { b19.occ_actor[i] = -1; b19.corpse_tile[i] = 0; }
    let mut z19 = FlatActor::default();
    z19.uid = 0; z19.side = 1; z19.tile = t_t; z19.flags = FL_UNDEAD | FL_IS_ZOMBIE; // dead
    z19.hp = 0; z19.hp_max = 100;
    let mut p19 = FlatActor::default();
    p19.uid = 1; p19.side = 0; p19.tile = u_t; p19.flags = FL_ALIVE; p19.hp = 80; p19.hp_max = 80;
    b19.actors[0] = z19; b19.actors[1] = p19; b19.n_actors = 2; b19.occ_actor[u_t as usize] = 1;
    b19.corpse_tile[t_t as usize] = CORPSE_PRESENT; b19.corpse_max_hp[t_t as usize] = 100;
    b19.round = 1;
    b19.self_res[0] = (2, t_t, 0, 0);
    b19.n_self_res = 1;
    start_new_round(&mut b19);
    let zombie_self_res_hp = b19.actors[0].hp;
    let zombie_self_res_45_ok = b19.actors[0].alive() && zombie_self_res_hp == 45;

    // 20. R16 Southern Mortar delayed impact + adjacent Engineer reload write-back
    let mut b20 = base.fast_clone(1020);
    for i in 0..MAX_TILES { b20.occ_actor[i] = -1; }
    let mut mt_foe_t = far_t;
    for t in 0..b20.map.n_tiles {
        if b20.map.static_blocked[t] == 0 && b20.map.tile_dist(u_t, t as i16) == 5 {
            mt_foe_t = t as i16;
            break;
        }
    }
    let mut mort = FlatActor::default();
    mort.uid = 0; mort.side = 1; mort.tile = u_t; mort.flags = FL_ALIVE; mort.morale = MORALE_IGNORE;
    mort.skills = SK_FIRE_MORTAR; mort.mortar_loaded = 1; mort.mortar_target_tile = -1;
    mort.ap = 9; mort.ap_max = 9; mort.hp = 100; mort.hp_max = 100;
    let mut eng = FlatActor::default();
    eng.uid = 1; eng.side = 1; eng.tile = t_t; eng.flags = FL_ALIVE;
    eng.skills = SK_LOAD_MORTAR; eng.mortar_loaded = 0; eng.ap = 9; eng.ap_max = 9; eng.hp = 70; eng.hp_max = 70;
    let mut pf20 = FlatActor::default();
    pf20.uid = 2; pf20.side = 0; pf20.tile = mt_foe_t; pf20.flags = FL_ALIVE; pf20.hp = 100; pf20.hp_max = 100;
    b20.actors[0] = mort; b20.actors[1] = eng; b20.actors[2] = pf20; b20.n_actors = 3;
    b20.occ_actor[u_t as usize] = 0; b20.occ_actor[t_t as usize] = 1; b20.occ_actor[mt_foe_t as usize] = 2;
    let _ = step_actor_regime(&mut b20, 0, REGIME_DEFAULT);
    let mort_no_instant = b20.actors[2].hp == 100 && b20.actors[0].mortar_loaded == 0 && b20.actors[0].mortar_target_tile == mt_foe_t;
    let _ = step_actor_regime(&mut b20, 1, REGIME_DEFAULT);
    let eng_reloaded_mortar = b20.actors[0].mortar_loaded == 1 && b20.actors[1].mortar_loaded == 0;
    on_actor_turn_start(&mut b20, 0);
    let mort_hit_next_turn = b20.actors[2].hp < 100 && b20.actors[0].mortar_target_tile == -1;
    let mortar_delay_reload_ok = mort_no_instant && eng_reloaded_mortar && mort_hit_next_turn;

    // 21. Pocket Sand multi-use counter + Shield Sergeant same-faction + Phalanx buckler exclusion
    let mut b21 = base.fast_clone(1021);
    for i in 0..MAX_TILES { b21.occ_actor[i] = -1; }
    let mut ps21 = FlatActor::default();
    ps21.uid = 0; ps21.side = 0; ps21.faction = 1; ps21.tile = u_t; ps21.flags = FL_ALIVE | FL_HAS_SHIELD;
    ps21.sh_cond = 40; ps21.sh_mdef = 15; ps21.skills = SK_POCKET_SAND | SK_SHIELDWALL; ps21.pocket_sand_uses = 2;
    ps21.perks2 = PERK2_PHALANX; ps21.ap = 9; ps21.fat = 0; ps21.fat_max = 100; ps21.hp = 80; ps21.hp_max = 80;
    let mut foe21 = FlatActor::default();
    foe21.uid = 1; foe21.side = 1; foe21.faction = 2; foe21.tile = t_t; foe21.flags = FL_ALIVE; foe21.hp = 80; foe21.hp_max = 80;
    let mut ally_diff_fac = FlatActor::default();
    ally_diff_fac.uid = 2; ally_diff_fac.side = 0; ally_diff_fac.faction = 3; ally_diff_fac.tile = r_t;
    ally_diff_fac.flags = FL_ALIVE | FL_HAS_SHIELD; ally_diff_fac.sh_cond = 20; ally_diff_fac.sh_mdef = 10; // buckler!
    ally_diff_fac.perks = PERK_SHIELD_SERGEANT; ally_diff_fac.hp = 80; ally_diff_fac.hp_max = 80;
    b21.actors[0] = ps21; b21.actors[1] = foe21; b21.actors[2] = ally_diff_fac; b21.n_actors = 3;
    b21.occ_actor[u_t as usize] = 0; b21.occ_actor[t_t as usize] = 1; b21.occ_actor[r_t as usize] = 2;
    let c34_1 = CandidateAction { kind: 34, slot_idx: -1, dest_tile: u_t, target_uid: 1, prio_q: 89 };
    let _ = execute_candidate_rs(&mut b21, 0, &c34_1, REGIME_DEFAULT);
    let sand_after_1 = b21.actors[0].pocket_sand_uses == 1 && (b21.actors[0].skills & SK_POCKET_SAND) != 0;
    b21.actors[1].effects &= !EFF_DISTRACTED; b21.actors[1].distracted_turns = 0;
    let _ = execute_candidate_rs(&mut b21, 0, &c34_1, REGIME_DEFAULT);
    let sand_after_2 = b21.actors[0].pocket_sand_uses == 0 && (b21.actors[0].skills & SK_POCKET_SAND) == 0;
    let sgt_diff_fac_blocked = !crate::hex::has_shield_sergeant_2tile(&b21, 0);
    let phx_buckler_blocked = crate::hex::adj_phalanx_allies(&b21, 0) == 0;
    b21.actors[2].faction = 1; b21.actors[2].sh_mdef = 15;
    let sgt_same_fac_ok = crate::hex::has_shield_sergeant_2tile(&b21, 0);
    let phx_valid_shield_ok = crate::hex::adj_phalanx_allies(&b21, 0) == 1;
    let sand_sgt_phx_ok = sand_after_1 && sand_after_2 && sgt_diff_fac_blocked && sgt_same_fac_ok && phx_buckler_blocked && phx_valid_shield_ok;

    let all_ok = rooted_reach_ok
        && net_rdef_ok
        && fatigue_cap_ok
        && exude_confidence_ok
        && whip_disarm_zero_dmg_ok
        && fr_no_corpse_ok
        && fr_with_corpse_ok
        && fr_mastered_ok
        && bone_thorns_ok
        && bgp_raise_ok
        && shield_sgt_ok
        && sb_and_net_ok
        && bullseye_ok
        && bf_no_floor_ok
        && pale_unlife_ok
        && throw_dirt_ok
        && split_shield_fat_ok
        && hook_ok
        && fr_guard_blocked
        && soul_chain_species_fat_ok
        && soul_bind_range99_ok
        && fling_elev_ok
        && possess_mastered_ok
        && bloodlust_cap_ok
        && zombie_self_res_45_ok
        && mortar_delay_reload_ok
        && sand_sgt_phx_ok;

    let out = json!({
        "hc_unnet": hc_unnet,
        "hc_net": hc_net,
        "rooted_reach_ok": rooted_reach_ok,
        "rdef_before": rdef_before,
        "rdef_after": rdef_after,
        "net_rdef_ok": net_rdef_ok,
        "fat_after_start": fat_after_start,
        "fatigue_cap_ok": fatigue_cap_ok,
        "exude_ally_morale": exude_ally_morale,
        "exude_confidence_ok": exude_confidence_ok,
        "whip_disarm_zero_dmg_ok": whip_disarm_zero_dmg_ok,
        "fr_no_corpse_ok": fr_no_corpse_ok,
        "fr_with_corpse_ok": fr_with_corpse_ok,
        "fr_mastered_parsed_ap": fr_mastered_parsed_ap,
        "fr_mastered_parsed_fat": fr_mastered_parsed_fat,
        "fr_mastered_ok": fr_mastered_ok,
        "bone_thorns_ok": bone_thorns_ok,
        "bgp_raise_ok": bgp_raise_ok,
        "shield_sgt_ok": shield_sgt_ok,
        "sb_and_net_ok": sb_and_net_ok,
        "bullseye_ok": bullseye_ok,
        "bf_arm_loss": bf_arm_loss,
        "bf_no_floor_ok": bf_no_floor_ok,
        "pale_unlife_ok": pale_unlife_ok,
        "throw_dirt_ok": throw_dirt_ok,
        "split_shield_fat_ok": split_shield_fat_ok,
        "hook_ok": hook_ok,
        "fr_guard_blocked": fr_guard_blocked,
        "soul_chain_species_fat_ok": soul_chain_species_fat_ok,
        "soul_bind_range99_ok": soul_bind_range99_ok,
        "fling_dmgs": fling_dmgs,
        "fling_no_stagger": fling_no_stagger,
        "fling_elev_ok": fling_elev_ok,
        "pos_parsed_ap": pos_parsed_ap,
        "pos_parsed_fat": pos_parsed_fat,
        "possess_mastered_ok": possess_mastered_ok,
        "bl_seq": bl_seq,
        "bloodlust_cap_ok": bloodlust_cap_ok,
        "zombie_self_res_hp": zombie_self_res_hp,
        "zombie_self_res_45_ok": zombie_self_res_45_ok,
        "mortar_delay_reload_ok": mortar_delay_reload_ok,
        "sand_sgt_phx_ok": sand_sgt_phx_ok,
        "all_ok": all_ok,
    });
    Ok(out.to_string())
}

/// Inspect a `serialize_public_live_json` payload parsed via `parse_live_public_json` to verify zero loss of
/// mid-battle state (depleted bone armor=0/thorns=0, spent Unlife=1, Spear Mastery 0 AP, Reach hit_enemies_mask,
/// mastered Possess 3/12, Hook 5/19, Pocket Sand multi-uses).
#[pyfunction]
fn audit_live_json_roundtrip_rs(live_json: &str) -> PyResult<String> {
    let (mut st, ruid) = parse_live_public_json(live_json, 42).map_err(PyValueError::new_err)?;
    let a = st.actors[ruid];
    let pri = AttackProfile::primary_of(&a);
    let bone_pool = a.bone_arm_pool;
    let bone_thorns = a.bone_thorns;
    let unlife_used = a.unlife_used;
    let has_spear_wep = (a.flags2 & FL2_HAS_SPEAR_WEP) != 0;
    let spear_spent = a.spear_mastery_spent;
    let pri_ap_eff = pri.ap_cost;
    let hit_mask = a.hit_enemies_mask;
    let pos_ap = a.possess_ap;
    let pos_fat = a.possess_fat;
    let hk_ap = a.hook_ap;
    let hk_fat = a.hook_fat;
    let sand_u = a.pocket_sand_uses;
    // Also verify melee attack against root actor when `gBone` pool == 0 deals 0 thorns to attacker!
    let mut thorns_dmg_taken = 0i16;
    if let Some(foe_u) = (0..st.n_actors).find(|&i| st.actors[i].alive() && st.actors[i].side != a.side) {
        let pre_hp = st.actors[foe_u].hp;
        st.actors[foe_u].ap = 9;
        st.actors[foe_u].skills |= SK_PRIMARY_MELEE;
        let mut pf = AttackProfile::primary_of(&st.actors[foe_u]);
        pf.is_ranged = false;
        pf.ap_cost = 4;
        pf.fat_cost = 0;
        let _ = execute_attack(&mut st, foe_u, ruid, &pf);
        thorns_dmg_taken = pre_hp - st.actors[foe_u].hp;
    }
    Ok(json!({
        "root_uid": ruid,
        "bone_pool": bone_pool,
        "bone_thorns": bone_thorns,
        "thorns_dmg_taken": thorns_dmg_taken,
        "unlife_used": unlife_used,
        "has_spear_wep": has_spear_wep,
        "spear_spent": spear_spent,
        "pri_ap_eff": pri_ap_eff,
        "hit_enemies_mask": hit_mask,
        "possess_ap": pos_ap,
        "possess_fat": pos_fat,
        "hook_ap": hk_ap,
        "hook_fat": hk_fat,
        "pocket_sand_uses": sand_u,
        "pale_ghost": a.is_pale_ghost(),
        "ghost_ward": a.pale.ward,
        "apMax": a.ap_max,
        "headArmor": a.head_arm,
        "bodyArmor": a.body_arm,
        "rDef": a.effective_rdef(0),
        "usesFatigue": a.uses_fatigue(),
    })
    .to_string())
}

/// Gen 81 Phase 0 audit: verify `extract_compact_board_cached` produces 100% bit-identical output vs uncached
/// across all K afterstates of a battle snapshot, and benchmark the CPU speedup.
#[pyfunction]
fn audit_los_cache_exact(snap_json: &str) -> PyResult<String> {
    let base = parse_snapshot_json(snap_json, 81).map_err(PyValueError::new_err)?;
    let root_uid = (0..base.n_actors)
        .find(|&i| base.actors[i].alive() && base.actors[i].side == 0 && !base.actors[i].non_combatant())
        .unwrap_or(0);
    let cands = generate_candidates_rs(&base, root_uid, MAX_NN_CANDS);
    let det_seed = 0x5A5A_8181u64;
    let use_exp_afterstate = effective_expected_afterstate_prior();
    let posts: Vec<FlatBattleState> = cands
        .iter()
        .map(|c| compute_afterstate_rs(&base, root_uid, c, REGIME_DEFAULT, det_seed, false, use_exp_afterstate))
        .collect();

    let (pre_b, pre_cache) = extract_compact_board_cached(&base, None);
    let mut bit_exact = true;
    for sp in &posts {
        let a = extract_compact_board(sp);
        let b = extract_compact_board_cached(sp, Some(&pre_cache)).0;
        if a.n_ent != b.n_ent || a.ent != b.ent || a.geom != b.geom || a.los_u64 != b.los_u64 || a.glob != b.glob {
            bit_exact = false;
            break;
        }
    }

    let t0 = Instant::now();
    for _ in 0..20 {
        for sp in &posts {
            let _ = std::hint::black_box(extract_compact_board(sp));
        }
    }
    let uncached_ms = t0.elapsed().as_secs_f64() * 1000.0;

    let t1 = Instant::now();
    for _ in 0..20 {
        for sp in &posts {
            let _ = std::hint::black_box(extract_compact_board_cached(sp, Some(&pre_cache)).0);
        }
    }
    let cached_ms = t1.elapsed().as_secs_f64() * 1000.0;

    Ok(json!({
        "n_ent": pre_b.n_ent,
        "k_cands": posts.len(),
        "bit_exact": bit_exact,
        "uncached_ms": (uncached_ms * 100.0).round() / 100.0,
        "cached_ms": (cached_ms * 100.0).round() / 100.0,
        "speedup": ((uncached_ms / cached_ms.max(1e-6)) * 100.0).round() / 100.0,
    })
    .to_string())
}

/// Gen 82 Phase 0.3 comprehensive native Rust audit:
/// Verifies `K=24` expanded candidate action pool (`38..52` + widened `1`), Ironman `Q_sym` & `VALUE_SCALE_G82=175`,
/// `Squad Focus Blackboard`, and 6 public turn-synergy entity features (`col 40..45`) FoW & antisymmetry invariants.
#[pyfunction]
fn audit_phase03_gen82_rs(snap_json: &str) -> PyResult<String> {
    let base = parse_snapshot_json(snap_json, 8203).map_err(PyValueError::new_err)?;

    let k24_and_fent46_ok = MAX_NN_CANDS >= 24
        && F_ENT >= 46
        && F_ENT_LEGACY == 40
        && (VALUE_SCALE_G82 - 175.0).abs() < 1e-4;
    let s_ref = 123.5f32;
    let v_ref = (s_ref / VALUE_SCALE_G82).tanh();
    let value_scale_inverse_ok = (value_to_bb_score(v_ref) - s_ref).abs() < 5e-2;

    // Locate an interior flat hex `c_t` with all 6 neighbors valid and at least one linear `dist-2` tile `lin2_t`
    let mut c_t: i16 = -1;
    let mut nbs = [-1i16; 6];
    let mut lin2_t: i16 = -1;
    let mut dir0: usize = 0;
    'find_hub: for cand in 0..base.map.n_tiles {
        if base.map.static_blocked[cand] != 0 {
            continue;
        }
        let mut ok6 = true;
        let mut cur_nbs = [-1i16; 6];
        for d in 0..6 {
            let nb = base.map.neighbors[cand][d];
            if nb < 0 || base.map.static_blocked[nb as usize] != 0 || base.map.levels[nb as usize] != base.map.levels[cand] {
                ok6 = false;
                break;
            }
            cur_nbs[d] = nb;
        }
        if !ok6 {
            continue;
        }
        for d in 0..6 {
            let nb = cur_nbs[d];
            let l2 = base.map.neighbors[nb as usize][d];
            if l2 >= 0
                && base.map.static_blocked[l2 as usize] == 0
                && base.map.levels[l2 as usize] == base.map.levels[cand]
                && base.map.tile_dist(cand as i16, l2) == 2
            {
                c_t = cand as i16;
                nbs = cur_nbs;
                lin2_t = l2;
                dir0 = d;
                break 'find_hub;
            }
        }
    }

    // 1. Ironman `Q_sym`: 12v12 clean win (12 alive) vs 11 alive win -> 1 lost brother costs ~13.3 pts (`160 / 12`)
    let make_12v12 = |p_alive: usize, e_alive: usize| -> FlatBattleState {
        let mut st = base.fast_clone(8204);
        for i in 0..MAX_TILES {
            st.occ_actor[i] = -1;
        }
        st.n_actors = 24;
        st.init_actor_count = 24;
        for i in 0..24 {
            let mut a = FlatActor::default();
            a.uid = i as u16;
            let side = if i < 12 { 0u8 } else { 1u8 };
            let slot = i % 12;
            a.side = side;
            a.orig_side = side;
            a.tile = (i as i16).min((st.map.n_tiles - 1) as i16);
            a.hp_max = 100;
            a.body_arm_max = 200;
            a.head_arm_max = 200;
            let alive = if side == 0 { slot < p_alive } else { slot < e_alive };
            let is_sh_slot = slot % 2 != 0;
            let role_fl = if !is_sh_slot { FL_IS_2H } else { FL_HAS_SHIELD };
            a.flags = role_fl | if alive { FL_ALIVE } else { 0 };
            if is_sh_slot {
                a.sh_cond = 32;
                a.sh_mdef = 15;
                a.r1_sh_mdef = 15;
            }
            if alive {
                a.hp = 100;
                a.body_arm = 200;
                a.head_arm = 200;
            }
            st.actors[i] = a;
        }
        st
    };
    let s12_clean = make_12v12(12, 0);
    let s12_drop_sh = make_12v12(11, 0); // drops slot 11 (shield role weight 0.8)
    let mut s12_drop_2h = s12_clean.fast_clone(8204);
    s12_drop_2h.actors[10].flags &= !FL_ALIVE; // drops slot 10 (2H elite role weight 1.3, preserves role flags like on_actor_killed!)
    s12_drop_2h.actors[10].hp = 0;
    s12_drop_2h.actors[10].body_arm = 0;
    s12_drop_2h.actors[10].head_arm = 0;
    let mut s12_flip = s12_drop_sh.fast_clone(8204);
    s12_flip.flip_perspective();
    let q_clean = eval_endgame_score(&s12_clean);
    let q_drop1 = eval_endgame_score(&s12_drop_sh);
    let q_drop_2h = eval_endgame_score(&s12_drop_2h);
    let q_flip = eval_endgame_score(&s12_flip);
    let death_cost = q_clean - q_drop1;
    let death_cost_2h = q_clean - q_drop_2h;
    let ironman_q_sym_ok = (q_clean - 305.0).abs() < 1e-3
        && death_cost > 10.0
        && death_cost_2h > death_cost + 3.0
        && (q_drop1 + q_flip).abs() < 1e-4;

    // 2. Engaged Wait & Ranged Sweet-Spot Wait (`kind == 1`)
    let mut b_wait = base.fast_clone(8210);
    for i in 0..MAX_TILES {
        b_wait.occ_actor[i] = -1;
    }
    let mut w_tank = FlatActor::default();
    w_tank.uid = 0; w_tank.side = 0; w_tank.tile = c_t; w_tank.flags = FL_ALIVE | FL_HAS_SHIELD;
    w_tank.skills = SK_PRIMARY_MELEE; w_tank.hp = 95; w_tank.hp_max = 100; w_tank.ap = 9; w_tank.ap_max = 9;
    w_tank.mdef = 28; w_tank.r1_mdef_unbaked = 28.0; w_tank.pri_ap = 4; w_tank.pri_max_r = 1;
    let mut w_ally = FlatActor::default();
    w_ally.uid = 1; w_ally.side = 0; w_ally.tile = nbs[(dir0 + 3) % 6]; w_ally.flags = FL_ALIVE | FL_IS_2H;
    w_ally.skills = SK_PRIMARY_MELEE; w_ally.hp = 100; w_ally.hp_max = 100; w_ally.ap = 9; w_ally.ap_max = 9;
    let mut w_foe = FlatActor::default();
    w_foe.uid = 2; w_foe.side = 1; w_foe.tile = nbs[dir0]; w_foe.flags = FL_ALIVE;
    w_foe.hp = 120; w_foe.hp_max = 120; w_foe.ap = 9; w_foe.ap_max = 9;
    b_wait.actors[0] = w_tank; b_wait.actors[1] = w_ally; b_wait.actors[2] = w_foe; b_wait.n_actors = 3;
    b_wait.occ_actor[c_t as usize] = 0;
    b_wait.occ_actor[w_ally.tile as usize] = 1;
    b_wait.occ_actor[w_foe.tile as usize] = 2;
    b_wait.tq_head = 0; b_wait.tq_tail = 2; b_wait.turn_queue[0] = 1; b_wait.turn_queue[1] = 2;
    let cands_eng_wait = generate_candidates_rs(&b_wait, 0, MAX_NN_CANDS);
    let has_engaged_wait = cands_eng_wait.iter().any(|c| c.kind == 1);

    // Ranged thrower at dist 5 from unacted enemy -> generates sweet-spot Wait!
    let mut dist5_t: i16 = lin2_t;
    for t in 0..base.map.n_tiles {
        if base.map.static_blocked[t] == 0 && base.map.tile_dist(c_t, t as i16) == 5 {
            dist5_t = t as i16;
            break;
        }
    }
    let mut b_rwait = base.fast_clone(8211);
    for i in 0..MAX_TILES {
        b_rwait.occ_actor[i] = -1;
    }
    let mut thr = FlatActor::default();
    thr.uid = 0; thr.side = 0; thr.tile = c_t; thr.flags = FL_ALIVE | FL_IS_RANGED;
    thr.skills = SK_PRIMARY_RANGED; thr.hp = 85; thr.hp_max = 85; thr.ap = 9; thr.ap_max = 9;
    thr.rsk = 85; thr.r1_rsk_unbaked = 85.0; thr.pri_ap = 4; thr.pri_min_r = 2; thr.pri_max_r = 4; thr.ammo = 5;
    let mut r_foe = w_foe;
    r_foe.uid = 1; r_foe.tile = dist5_t;
    b_rwait.actors[0] = thr; b_rwait.actors[1] = r_foe; b_rwait.n_actors = 2;
    b_rwait.occ_actor[c_t as usize] = 0; b_rwait.occ_actor[dist5_t as usize] = 1;
    b_rwait.tq_head = 0; b_rwait.tq_tail = 1; b_rwait.turn_queue[0] = 1;
    let cands_rng_wait = generate_candidates_rs(&b_rwait, 0, MAX_NN_CANDS);
    let has_sweetspot_wait = cands_rng_wait.iter().any(|c| c.kind == 1);

    // 3. AoE Swing (`38`), Split (`39`), Thresh/Reap (`40`) & 0-Friendly-Fire invariant
    let mut b_aoe = base.fast_clone(8220);
    for i in 0..MAX_TILES {
        b_aoe.occ_actor[i] = -1;
    }
    let mut gs = FlatActor::default();
    gs.uid = 0; gs.side = 0; gs.tile = c_t; gs.flags = FL_ALIVE | FL_IS_2H;
    gs.skills = SK_PRIMARY_MELEE | SK_AOE_SWEEP | SK_AOE_SPLIT | SK_AOE_THRESH_REAP;
    gs.hp = 100; gs.hp_max = 100; gs.ap = 9; gs.ap_max = 9; gs.fat = 0; gs.fat_max = 120;
    gs.msk = 95; gs.r1_msk_unbaked = 95.0; gs.dmg_min = 70; gs.dmg_max = 85; gs.pri_ap = 6; gs.pri_fat = 15; gs.pri_max_r = 1;
    let mut f1 = w_foe; f1.uid = 1; f1.tile = nbs[dir0]; f1.hp = 200; f1.hp_max = 200;
    let mut f2 = w_foe; f2.uid = 2; f2.tile = nbs[(dir0 + 1) % 6]; f2.hp = 200; f2.hp_max = 200;
    let mut f3 = w_foe; f3.uid = 3; f3.tile = lin2_t; f3.hp = 200; f3.hp_max = 200;
    b_aoe.actors[0] = gs; b_aoe.actors[1] = f1; b_aoe.actors[2] = f2; b_aoe.actors[3] = f3; b_aoe.n_actors = 4;
    b_aoe.occ_actor[c_t as usize] = 0;
    b_aoe.occ_actor[f1.tile as usize] = 1;
    b_aoe.occ_actor[f2.tile as usize] = 2;
    b_aoe.occ_actor[f3.tile as usize] = 3;
    let cands_aoe = generate_candidates_rs(&b_aoe, 0, MAX_NN_CANDS);
    let has_swing = cands_aoe.iter().any(|c| c.kind == AOE_SWING_KIND);
    let has_split = cands_aoe.iter().any(|c| c.kind == AOE_SPLIT_KIND);
    let has_thresh = cands_aoe.iter().any(|c| c.kind == AOE_THRESH_KIND || c.kind == AOE_REAP_THRESH_KIND);
    // Put an ally in `(dir0 + 5) % 6` -> counterclockwise Swing `[d0, d0-1, d0-2]` aimed at `dir0` or `dir0+1` AND Thresh MUST be suppressed (`0` FF),
    // while Swing safely aimed at `(dir0 + 2) % 6` (covering `dir0+2, dir0+1, dir0`) hits both `f1` and `f2` and remains legal!
    let mut b_aoe_ff = b_aoe.fast_clone(8221);
    let mut ally_in_arc = w_ally;
    ally_in_arc.uid = 4;
    ally_in_arc.tile = nbs[(dir0 + 5) % 6];
    b_aoe_ff.actors[4] = ally_in_arc;
    b_aoe_ff.n_actors = 5;
    b_aoe_ff.occ_actor[ally_in_arc.tile as usize] = 4;
    let cands_aoe_ff = generate_candidates_rs(&b_aoe_ff, 0, MAX_NN_CANDS);
    let safe_aim_t = nbs[(dir0 + 2) % 6];
    let ff_blocked_ok = !cands_aoe_ff.iter().any(|c| c.kind == AOE_SWING_KIND && (c.dest_tile == f1.tile || c.dest_tile == f2.tile))
        && cands_aoe_ff.iter().any(|c| c.kind == AOE_SWING_KIND && c.dest_tile == safe_aim_t)
        && !cands_aoe_ff.iter().any(|c| c.kind == AOE_THRESH_KIND || c.kind == AOE_REAP_THRESH_KIND);
    // Execute Split (`39`) on `f1` (up to 3 swings across seeds to eliminate 5% BB miss floor) -> verify both `f1` and linear `f3` take damage
    let mut split_hit_both = false;
    for tr in 0..4 {
        let mut b_split_exec = b_aoe.fast_clone(8222 + tr);
        b_split_exec.actors[0].msk = 200; b_split_exec.actors[0].r1_msk_unbaked = 200.0;
        let split_cand = CandidateAction { kind: AOE_SPLIT_KIND, slot_idx: -1, target_uid: 1, dest_tile: f1.tile, prio_q: 0 };
        let split_res = execute_candidate_rs(&mut b_split_exec, 0, &split_cand, REGIME_DEFAULT);
        if split_res == 1 && b_split_exec.actors[1].hp < 200 && b_split_exec.actors[3].hp < 200 {
            split_hit_both = true;
            break;
        }
    }
    let aoe_ok = has_swing && has_split && has_thresh && ff_blocked_ok && split_hit_both;

    // 4. Handgonne (`41`) 6-tile cone + Take Aim 9-tile cone + unload
    let mut b_hg = base.fast_clone(8230);
    for i in 0..MAX_TILES {
        b_hg.occ_actor[i] = -1;
    }
    let mut gunner = FlatActor::default();
    gunner.uid = 0; gunner.side = 0; gunner.tile = c_t;
    gunner.flags = FL_ALIVE | FL_IS_RANGED | FL_IS_2H | FL_IS_LOADED;
    gunner.flags2 = FL2_HAS_FIREARM;
    gunner.skills = SK_FIRE_HANDGONNE | SK_RELOAD;
    gunner.hp = 90; gunner.hp_max = 90; gunner.ap = 9; gunner.ap_max = 9;
    gunner.rsk = 200; gunner.r1_rsk_unbaked = 200.0; gunner.dmg_min = 45; gunner.dmg_max = 65; gunner.ammo = 5;
    let (cone6_arr, cone6_n) = handgonne_cone_tiles(&b_hg.map, c_t, lin2_t, false);
    b_hg.actors[0] = gunner;
    let mut hg_f1 = w_foe; hg_f1.uid = 1; hg_f1.tile = lin2_t; hg_f1.hp = 150; hg_f1.hp_max = 150;
    let second_cone_t = cone6_arr[..cone6_n].iter().copied().find(|&t| t != lin2_t).unwrap_or(lin2_t);
    let mut hg_f2 = w_foe; hg_f2.uid = 2; hg_f2.tile = second_cone_t; hg_f2.hp = 150; hg_f2.hp_max = 150;
    b_hg.actors[1] = hg_f1; b_hg.actors[2] = hg_f2; b_hg.n_actors = 3;
    b_hg.occ_actor[c_t as usize] = 0;
    b_hg.occ_actor[lin2_t as usize] = 1;
    b_hg.occ_actor[second_cone_t as usize] = 2;
    let (_, cone9_n) = handgonne_cone_tiles(&b_hg.map, c_t, lin2_t, true);
    let cands_hg = generate_candidates_rs(&b_hg, 0, MAX_NN_CANDS);
    let has_hg_cand = cands_hg.iter().any(|c| c.kind == FIRE_HANDGONNE_KIND);
    let hg_cand = cands_hg.iter().copied().find(|c| c.kind == FIRE_HANDGONNE_KIND).unwrap_or(CandidateAction {
        kind: FIRE_HANDGONNE_KIND, slot_idx: -1, target_uid: 1, dest_tile: lin2_t, prio_q: 0,
    });
    let hg_exec = execute_candidate_rs(&mut b_hg, 0, &hg_cand, REGIME_DEFAULT);
    let handgonne_ok = cone6_n > 0
        && cone9_n >= cone6_n
        && has_hg_cand
        && hg_exec == 1
        && (b_hg.actors[0].flags & FL_IS_LOADED) == 0
        && b_hg.actors[1].hp < 150;

    // 5. Puncture (`42`) ignores armor + Riposte (`43`) free miss counterattack
    let mut b_pr = base.fast_clone(8240);
    for i in 0..MAX_TILES {
        b_pr.occ_actor[i] = -1;
    }
    let mut dag = FlatActor::default();
    dag.uid = 0; dag.side = 0; dag.tile = c_t; dag.flags = FL_ALIVE;
    dag.skills = SK_PRIMARY_MELEE | SK_PUNCTURE | SK_RIPOSTE;
    dag.hp = 100; dag.hp_max = 100; dag.ap = 9; dag.ap_max = 9; dag.fat_max = 120;
    dag.msk = 200; dag.r1_msk_unbaked = 200.0; dag.mdef = 85; dag.r1_mdef_unbaked = 85.0;
    dag.dmg_min = 40; dag.dmg_max = 50; dag.pri_ap = 4; dag.pri_max_r = 1;
    let mut tin = w_foe;
    tin.uid = 1; tin.tile = nbs[dir0]; tin.hp = 60; tin.hp_max = 80;
    tin.body_arm = 300; tin.body_arm_max = 300; tin.head_arm = 300; tin.head_arm_max = 300;
    tin.msk = 5; tin.r1_msk_unbaked = 5.0; tin.skills = SK_PRIMARY_MELEE; tin.pri_ap = 4; tin.pri_max_r = 1;
    b_pr.actors[0] = dag; b_pr.actors[1] = tin; b_pr.n_actors = 2;
    b_pr.occ_actor[c_t as usize] = 0; b_pr.occ_actor[tin.tile as usize] = 1;
    let cands_pr = generate_candidates_rs(&b_pr, 0, MAX_NN_CANDS);
    let has_puncture = cands_pr.iter().any(|c| c.kind == PUNCTURE_KIND);
    let has_riposte = cands_pr.iter().any(|c| c.kind == RIPOSTE_KIND);
    let p_cand = CandidateAction { kind: PUNCTURE_KIND, slot_idx: -1, target_uid: 1, dest_tile: -1, prio_q: 0 };
    let _ = execute_candidate_rs(&mut b_pr, 0, &p_cand, REGIME_DEFAULT);
    let puncture_bypassed_armor = b_pr.actors[1].hp < 60 && b_pr.actors[1].body_arm == 300 && b_pr.actors[1].head_arm == 300;
    let r_cand = CandidateAction { kind: RIPOSTE_KIND, slot_idx: -1, target_uid: -1, dest_tile: -1, prio_q: 0 };
    let _ = execute_candidate_rs(&mut b_pr, 0, &r_cand, REGIME_DEFAULT);
    let rip_active = (b_pr.actors[0].effects & EFF_RIPOSTE) != 0;
    // Let enemy swing repeatedly at `msk=5 vs mdef=85` (`5%` hit cap -> almost certain miss) and trigger Riposte!
    b_pr.actors[1].hp = 200; b_pr.actors[1].body_arm = 0; b_pr.actors[1].head_arm = 0;
    for _ in 0..4 {
        b_pr.actors[1].ap = 9;
        let prof_e = AttackProfile::primary_of(&b_pr.actors[1]);
        let _ = execute_attack(&mut b_pr, 1, 0, &prof_e);
        if b_pr.actors[1].hp < 200 {
            break;
        }
    }
    let puncture_riposte_ok = has_puncture && has_riposte && puncture_bypassed_armor && rip_active && b_pr.actors[1].hp < 200;

    // 6. Juggernaut Charge (`44`): 2-tile leap -> Indomitable + adjacent Stagger + 1.5x free strike
    let mut b_jug = base.fast_clone(8250);
    for i in 0..MAX_TILES {
        b_jug.occ_actor[i] = -1;
    }
    let mut sm = FlatActor::default();
    sm.uid = 0; sm.side = 0; sm.tile = c_t; sm.flags = FL_ALIVE | FL_IS_2H;
    sm.flags2 = FL2_HAS_SWORD_WEP;
    sm.perks2 = PERK2_JUGGERNAUT; sm.skills = SK_PRIMARY_MELEE | SK_JUGGERNAUT_CHARGE;
    sm.hp = 100; sm.hp_max = 100; sm.ap = 9; sm.ap_max = 9; sm.fat_max = 120;
    sm.msk = 200; sm.r1_msk_unbaked = 200.0; sm.dmg_min = 60; sm.dmg_max = 60; sm.pri_ap = 6; sm.pri_max_r = 1;
    // Put enemy adjacent to `lin2_t` (so `sm` leaps `c_t -> lin2_t` and strikes enemy!)
    let jug_foe_t = (0..6)
        .map(|d| base.map.neighbors[lin2_t as usize][d])
        .find(|&t| t >= 0 && base.map.static_blocked[t as usize] == 0 && base.map.tile_dist(c_t, t) >= 2)
        .unwrap_or(lin2_t);
    let mut jf = w_foe; jf.uid = 1; jf.tile = jug_foe_t; jf.hp = 200; jf.hp_max = 200;
    b_jug.actors[0] = sm; b_jug.actors[1] = jf; b_jug.n_actors = 2;
    b_jug.occ_actor[c_t as usize] = 0; b_jug.occ_actor[jug_foe_t as usize] = 1;
    let cands_jug = generate_candidates_rs(&b_jug, 0, MAX_NN_CANDS);
    let has_jug_cand = cands_jug.iter().any(|c| c.kind == JUGGERNAUT_CHARGE_KIND);
    let jug_cand = cands_jug.iter().copied().find(|c| c.kind == JUGGERNAUT_CHARGE_KIND).unwrap_or(CandidateAction {
        kind: JUGGERNAUT_CHARGE_KIND, slot_idx: -1, target_uid: 1, dest_tile: lin2_t, prio_q: 0,
    });
    let jug_exec = execute_candidate_rs(&mut b_jug, 0, &jug_cand, REGIME_DEFAULT);
    let juggernaut_ok = has_jug_cand
        && jug_exec == 1
        && b_jug.actors[0].tile == jug_cand.dest_tile
        && (b_jug.actors[0].effects & EFF_INDOMITABLE) != 0
        && (b_jug.actors[1].effects & EFF_STAGGERED) != 0
        && b_jug.actors[1].hp < 200;

    // 7. Quick Hands (`45`) all 5 sub-modes (`-2..-6`) at 0 AP + Double Grip `+25%`
    let mut b_qh = base.fast_clone(8255);
    b_qh.n_actors = 1;

    let mut qh_net_a = FlatActor::default();
    qh_net_a.flags = FL_ALIVE; qh_net_a.flags2 = FL2_HAS_OFFHAND_NET; qh_net_a.skills = SK_THROW_NET;
    qh_net_a.perks = PERK_QUICK_HANDS; qh_net_a.ap = 9; qh_net_a.melee_mult = 1.0;
    b_qh.actors[0] = qh_net_a;
    let qh_stow_ok = execute_qh_swap(&mut b_qh, 0, QH_SUB_STOW_NET)
        && b_qh.actors[0].ap == 9
        && (b_qh.actors[0].flags2 & FL2_GAINED_DOUBLE_GRIP) != 0
        && (b_qh.actors[0].melee_mult - 1.25).abs() < 1e-4
        && (b_qh.actors[0].flags2 & FL2_HAS_OFFHAND_NET) == 0;

    let mut qh_pole_a = FlatActor::default();
    qh_pole_a.flags = FL_ALIVE | FL_BAG_POLEARM; qh_pole_a.perks = PERK_QUICK_HANDS; qh_pole_a.ap = 9; qh_pole_a.pri_max_r = 1;
    b_qh.actors[0] = qh_pole_a;
    let qh_pole_ok = execute_qh_swap(&mut b_qh, 0, QH_SUB_BAG_POLEARM)
        && b_qh.actors[0].ap == 9
        && b_qh.actors[0].pri_max_r == 2;

    let mut qh_dag_a = FlatActor::default();
    qh_dag_a.flags = FL_ALIVE | FL_IS_2H; qh_dag_a.flags2 = FL2_BAG_DAGGER; qh_dag_a.perks = PERK_QUICK_HANDS; qh_dag_a.ap = 9;
    b_qh.actors[0] = qh_dag_a;
    let qh_dag_ok = execute_qh_swap(&mut b_qh, 0, QH_SUB_BAG_DAGGER)
        && b_qh.actors[0].ap == 9
        && (b_qh.actors[0].skills & SK_PUNCTURE) != 0
        && (b_qh.actors[0].flags & FL_IS_2H) == 0;

    let mut qh_thr_a = FlatActor::default();
    qh_thr_a.flags = FL_ALIVE; qh_thr_a.flags2 = FL2_BAG_THROW_AXE; qh_thr_a.perks = PERK_QUICK_HANDS; qh_thr_a.ap = 9;
    b_qh.actors[0] = qh_thr_a;
    let qh_thr_ok = execute_qh_swap(&mut b_qh, 0, QH_SUB_BAG_THROW)
        && b_qh.actors[0].ap == 9
        && (b_qh.actors[0].flags & FL_IS_RANGED) != 0
        && b_qh.actors[0].pri_max_r == 4;

    let mut qh_hg_a = FlatActor::default();
    qh_hg_a.flags = FL_ALIVE | FL_IS_RANGED | FL_IS_2H;
    qh_hg_a.flags2 = FL2_BAG_HANDGONNE | FL2_HAS_FIREARM;
    qh_hg_a.skills = SK_FIRE_HANDGONNE | SK_RELOAD;
    qh_hg_a.perks = PERK_QUICK_HANDS;
    qh_hg_a.ap = 5;
    b_qh.actors[0] = qh_hg_a;
    let qh_hg_ok = execute_qh_swap(&mut b_qh, 0, QH_SUB_BAG_HANDGONNE)
        && b_qh.actors[0].ap == 5
        && (b_qh.actors[0].flags & FL_IS_LOADED) != 0
        && (b_qh.actors[0].flags2 & FL2_BAG_HANDGONNE) == 0;

    let qh_all5_ok = qh_stow_ok && qh_pole_ok && qh_dag_ok && qh_thr_ok && qh_hg_ok;

    // 8. Ghost skills (`49..52`) in `generate_candidates_rs` + Move Retreat (`47`)
    let mut b_gh = base.fast_clone(8260);
    b_gh.round = 1;
    for i in 0..MAX_TILES {
        b_gh.occ_actor[i] = -1;
    }
    let mut gh = FlatActor::default();
    gh.uid = 0; gh.side = 0; gh.tile = c_t; gh.flags = FL_ALIVE | FL_UNDEAD; gh.flags2 = FL2_PALE_GHOST;
    gh.skills = SK_PRIMARY_MELEE | SK_PALE_NETHER_STEP | SK_PALE_BANSHEE_WAIL | SK_PALE_HORRIFIC_WAIL | SK_PALE_GHOST_TOUCH;
    gh.hp = 70; gh.hp_max = 70; gh.ap = 9; gh.ap_max = 9; gh.fat_max = 100; gh.brav = 110; gh.morale = MORALE_IGNORE; gh.pale.ward = 1;
    let mut gh_f1 = w_foe; gh_f1.uid = 1; gh_f1.tile = nbs[dir0]; gh_f1.hp = 60; gh_f1.hp_max = 100; gh_f1.morale = MORALE_STEADY;
    let mut gh_f2 = w_foe; gh_f2.uid = 2; gh_f2.tile = lin2_t; gh_f2.hp = 40; gh_f2.hp_max = 100; gh_f2.morale = MORALE_STEADY;
    b_gh.actors[0] = gh; b_gh.actors[1] = gh_f1; b_gh.actors[2] = gh_f2; b_gh.n_actors = 3;
    b_gh.occ_actor[c_t as usize] = 0; b_gh.occ_actor[gh_f1.tile as usize] = 1; b_gh.occ_actor[lin2_t as usize] = 2;
    let cands_gh = generate_candidates_rs(&b_gh, 0, MAX_NN_CANDS);
    let ghost_cands_ok = cands_gh.iter().any(|c| c.kind == NETHER_STEP_KIND)
        && cands_gh.iter().any(|c| c.kind == BANSHEE_WAIL_KIND)
        && cands_gh.iter().any(|c| c.kind == HORRIFIC_WAIL_KIND)
        && cands_gh.iter().any(|c| c.kind == GHOST_TOUCH_KIND);

    // 9. Public turn-synergy features (`col 40..45`): non-zero, FoW zero-leakage, AND mutual-visibility flip symmetry!
    let mut b_syn = base.fast_clone(8270);
    start_new_round(&mut b_syn);
    // Mutate a hidden enemy far outside vision and verify `col 40..45` (and full `ent` / `CompactBoardState`) are bit-identical!
    let mut b_syn_pert = b_syn.fast_clone(8270);
    let mut hid_mut = false;
    for ei in 0..b_syn_pert.n_actors {
        if b_syn_pert.actors[ei].alive() && b_syn_pert.actors[ei].side == 1 {
            let vis = (0..b_syn_pert.n_actors).any(|ai| {
                let a = &b_syn_pert.actors[ai];
                a.alive() && a.side == 0 && a.tile >= 0 && b_syn_pert.map.tile_dist(a.tile, b_syn_pert.actors[ei].tile) <= (a.vision as i32) + 2
            });
            if !vis {
                b_syn_pert.actors[ei].ap = 0;
                b_syn_pert.actors[ei].is_turn_done = 1;
                b_syn_pert.actors[ei].init = 250;
                b_syn_pert.actors[ei].effects |= EFF_STUNNED | EFF_DAZED;
                b_syn_pert.actors[ei].pale.ward = 2;
                b_syn_pert.actors[ei].pale.shaken_stacks = 3;
                hid_mut = true;
            }
        }
    }
    let cb_orig = extract_compact_board(&b_syn);
    let cb_pert = extract_compact_board(&b_syn_pert);
    let g_syn_orig = extract_public_graph(&b_syn, 0, false);
    let g_syn_pert = extract_public_graph(&b_syn_pert, 0, false);
    let fow_synergy_exact = cb_orig.ent == cb_pert.ent
        && cb_orig.glob == cb_pert.glob
        && g_syn_orig.ent_feats == g_syn_pert.ent_feats;

    // Mutual-visibility board (`vision = 99`): compare `swap_packed_board_batch(extract_compact_board(s))` vs `extract_compact_board(flip(s))`
    // matched by token hex `(x, y)` (since `flip(s)` swaps Side 0 <-> Side 1 slot blocks while Transformer pooling is permutation-invariant!).
    let mut b_mut = b_gh.fast_clone(8271);
    for i in 0..b_mut.n_actors {
        b_mut.actors[i].vision = 99;
        b_mut.actors[i].orig_side = b_mut.actors[i].side;
        b_mut.actors[i].init = 90 + (i as i16) * 15;
    }
    start_new_round(&mut b_mut);
    let mut b_mut_f = b_mut.fast_clone(8271);
    b_mut_f.flip_perspective();
    let cb_m0 = extract_compact_board(&b_mut);
    let n_m = (cb_m0.n_ent as usize).clamp(1, MAX_NN_ENTITIES);
    let g_m0 = cb_m0.geom.clone();
    let (ent_m0, _, glob_m0) = pack_compact_states_for_ort(&[cb_m0], n_m);
    let (ent_swapped, glob_swapped) = swap_packed_board_batch(&ent_m0, &glob_m0, 1, n_m);

    let cb_mf = extract_compact_board(&b_mut_f);
    let g_mf = cb_mf.geom.clone();
    let (ent_mf, _, glob_mf) = pack_compact_states_for_ort(&[cb_mf], n_m);
    let mut max_syn_flip_diff = 0.0f32;
    let mut any_syn_nonzero = false;
    let mut matched_tokens = 0usize;
    for slot in 0..n_m {
        let xy = (g_m0[slot * 6], g_m0[slot * 6 + 1], g_m0[slot * 6 + 3] < 2);
        if let Some(slot_f) = (0..n_m).find(|&sf| (g_mf[sf * 6], g_mf[sf * 6 + 1], g_mf[sf * 6 + 3] < 2) == xy) {
            matched_tokens += 1;
            for col in 1..F_ENT {
                let v_sw = ent_swapped[slot * F_ENT + col];
                let v_fl = ent_mf[slot_f * F_ENT + col];
                if col >= 40 && v_sw.abs() > 1e-6 {
                    any_syn_nonzero = true;
                }
                max_syn_flip_diff = max_syn_flip_diff.max((v_sw - v_fl).abs());
            }
        }
    }
    let max_glob_flip_diff = glob_swapped
        .iter()
        .zip(glob_mf.iter())
        .map(|(a, b)| (a - b).abs())
        .fold(0.0f32, f32::max);
    let synergy_flip_exact = matched_tokens == n_m && any_syn_nonzero && max_syn_flip_diff < 1e-5 && max_glob_flip_diff < 1e-5;

    // 10. Phase 0.2 sync probes: Rust warhound unleash vs enemy Ghost (<=2 tiles) & Cover Ally turn-done rejection!
    let mut b_dog = base.fast_clone(8290);
    for i in 0..MAX_TILES {
        b_dog.occ_actor[i] = -1;
    }
    b_dog.gen82_living_tactics = true;
    let mut dog_owner = w_ally;
    dog_owner.uid = 0; dog_owner.side = 0; dog_owner.faction = 1; dog_owner.tile = c_t;
    dog_owner.flags &= !FL_UNDEAD;
    dog_owner.flags2 |= FL2_HAS_UNLEASH_PET;
    dog_owner.ap = 9; dog_owner.ap_max = 9; dog_owner.fat = 0; dog_owner.fat_max = 100;
    let mut dog_ghost = w_foe;
    dog_ghost.uid = 1; dog_ghost.side = 1; dog_ghost.tile = lin2_t;
    dog_ghost.flags2 |= FL2_IS_ENEMY_GHOST;
    b_dog.actors[0] = dog_owner;
    b_dog.actors[1] = dog_ghost;
    b_dog.n_actors = 2;
    b_dog.occ_actor[c_t as usize] = 0;
    b_dog.occ_actor[lin2_t as usize] = 1;
    let _ = step_actor_regime(&mut b_dog, 0, REGIME_DEFAULT);
    let warhound_unleash_ok = b_dog.n_actors == 3
        && (b_dog.actors[0].flags2 & FL2_HAS_UNLEASH_PET) == 0
        && b_dog.map.tile_dist(b_dog.actors[2].tile, b_dog.actors[1].tile) == 1;

    let mut b_cov = base.fast_clone(8291);
    for i in 0..MAX_TILES {
        b_cov.occ_actor[i] = -1;
    }
    b_cov.gen82_living_tactics = true;
    let mut sh_bro = w_ally;
    sh_bro.uid = 0; sh_bro.side = 0; sh_bro.faction = 1; sh_bro.tile = c_t;
    sh_bro.flags |= FL_HAS_SHIELD;
    sh_bro.skills |= SK_COVER_ALLY;
    sh_bro.hp = 100; sh_bro.hp_max = 100; sh_bro.ap = 9; sh_bro.ap_max = 9; sh_bro.fat = 0; sh_bro.fat_max = 120;
    let mut foe_cov = w_foe;
    foe_cov.uid = 1; foe_cov.side = 1; foe_cov.tile = nbs[dir0];
    let mut al_cov = w_ally;
    al_cov.uid = 2; al_cov.side = 0; al_cov.faction = 1; al_cov.tile = nbs[(dir0 + 1) % 6];
    al_cov.hp = 20; al_cov.hp_max = 100; al_cov.body_arm = 0; al_cov.body_arm_max = 100;
    al_cov.flags &= !FL_HAS_SHIELD;
    al_cov.is_turn_done = 1;
    b_cov.actors[0] = sh_bro;
    b_cov.actors[1] = foe_cov;
    b_cov.actors[2] = al_cov;
    b_cov.n_actors = 3;
    b_cov.occ_actor[c_t as usize] = 0;
    b_cov.occ_actor[foe_cov.tile as usize] = 1;
    b_cov.occ_actor[al_cov.tile as usize] = 2;
    let cov_cands = generate_candidates_rs(&b_cov, 0, MAX_NN_CANDS);
    let cover_turn_done_rejected_ok = !cov_cands.iter().any(|c| c.kind == 18 && c.target_uid == 2);

    let all_ok = k24_and_fent46_ok
        && value_scale_inverse_ok
        && ironman_q_sym_ok
        && has_engaged_wait
        && has_sweetspot_wait
        && aoe_ok
        && handgonne_ok
        && puncture_riposte_ok
        && juggernaut_ok
        && qh_all5_ok
        && ghost_cands_ok
        && fow_synergy_exact
        && synergy_flip_exact
        && warhound_unleash_ok
        && cover_turn_done_rejected_ok;

    Ok(json!({
        "k24_and_fent46_ok": k24_and_fent46_ok,
        "value_scale_inverse_ok": value_scale_inverse_ok,
        "ironman_q_sym_ok": ironman_q_sym_ok,
        "warhound_unleash_ok": warhound_unleash_ok,
        "cover_turn_done_rejected_ok": cover_turn_done_rejected_ok,
        "q_clean_12v12": q_clean,
        "q_drop1_12v12": q_drop1,
        "death_cost_12v12": death_cost,
        "has_engaged_wait": has_engaged_wait,
        "has_sweetspot_wait": has_sweetspot_wait,
        "aoe_ok": aoe_ok,
        "handgonne_ok": handgonne_ok,
        "puncture_riposte_ok": puncture_riposte_ok,
        "juggernaut_ok": juggernaut_ok,
        "qh_all5_ok": qh_all5_ok,
        "ghost_cands_ok": ghost_cands_ok,
        "fow_mutated_hidden": hid_mut,
        "fow_synergy_exact": fow_synergy_exact,
        "synergy_flip_exact": synergy_flip_exact,
        "max_syn_flip_diff": max_syn_flip_diff,
        "all_ok": all_ok,
    })
    .to_string())
}

#[pyfunction]
fn verify_cands_meta_only_parity(snap_json: &str, root_uid: usize, mode_macro: bool) -> PyResult<(bool, f32)> {
    let (state, parsed_ruid) = parse_live_public_json(snap_json, 42).map_err(PyValueError::new_err)?;
    let use_ruid = if root_uid > 0 && root_uid < state.n_actors { root_uid } else { parsed_ruid };
    let g_full = extract_public_graph_with_cands(&state, use_ruid, None, mode_macro);
    let (cands_fast, feats_fast, n_fast, _) = extract_public_cands_meta_only(&state, use_ruid, None, mode_macro);
    let same_cands = n_fast == g_full.n_valid_cands
        && cands_fast.len() == g_full.cands.len()
        && cands_fast
            .iter()
            .zip(g_full.cands.iter())
            .all(|(a, b)| a.kind == b.kind && a.dest_tile == b.dest_tile && a.target_uid == b.target_uid && a.prio_q == b.prio_q);
    let max_diff = feats_fast
        .iter()
        .zip(g_full.cand_feats.iter())
        .map(|(a, b)| (a - b).abs())
        .fold(0.0f32, f32::max);
    Ok((same_cands, max_diff))
}

/// Gen 84 Stage 1 comprehensive native Rust audit:
/// Verifies Pillar 1 (K=32, F_ENT=54, Orc Warcry/Charge/LineBreaker/BerserkerRage, Spearwall repel & kind=35,
/// kind=53..56 atomic candidates, corpse self-res/high-wep denial), Pillar 3 (U_pve vs Q_sym, is_mirror invariance,
/// shieldbearer survive weight > enemy shield threat weight, LoneWolf avatar non-kiting, winning-lock penalty),
/// F_ENT=54 FoW zero-leak & perspective-flip symmetry, and `.zbin v5` header contract.
#[pyfunction]
fn audit_stage1_gen84_rs(snap_json: &str) -> PyResult<String> {
    let base = parse_snapshot_json(snap_json, 8401).map_err(PyValueError::new_err)?;
    let constants_ok = MAX_NN_CANDS == 32 && F_ENT == 54 && ZBIN_V3_VERSION == 5;

    // Locate a flat 3-tile straight line: `t0 -> t1 -> t2` + `t3` behind `t0`
    let mut t0: i16 = -1;
    let mut t1: i16 = -1;
    let mut t2: i16 = -1;
    let mut t3: i16 = -1;
    'find_line3: for cand in 0..base.map.n_tiles {
        if base.map.static_blocked[cand] != 0 { continue; }
        let lvl = base.map.levels[cand];
        for d in 0..6 {
            let n1 = base.map.neighbors[cand][d];
            if n1 < 0 || base.map.static_blocked[n1 as usize] != 0 || base.map.levels[n1 as usize] != lvl { continue; }
            let n2 = base.map.neighbors[n1 as usize][d];
            if n2 < 0 || base.map.static_blocked[n2 as usize] != 0 || base.map.levels[n2 as usize] != lvl { continue; }
            let n3 = base.map.neighbors[cand][(d + 3) % 6];
            if n3 < 0 || base.map.static_blocked[n3 as usize] != 0 || base.map.levels[n3 as usize] != lvl { continue; }
            if base.map.tile_dist(cand as i16, n2) == 2 && base.map.tile_dist(n3, n1) == 2 {
                t0 = cand as i16;
                t1 = n1;
                t2 = n2;
                t3 = n3;
                break 'find_line3;
            }
        }
    }

    // 1. Orc Charge (`FL2_HAS_CHARGE`) vs normal defender vs Indomitable defender vs Spearwall repel!
    let make_orc_scene = |def_eff: u64, def_skills: u64| -> FlatBattleState {
        let mut st = base.fast_clone(8402);
        for i in 0..MAX_TILES { st.occ_actor[i] = -1; }
        let mut orc = FlatActor::default();
        orc.uid = 0; orc.side = 1; orc.orig_side = 1; orc.tile = t2;
        orc.flags = FL_ALIVE;
        orc.flags2 = FL2_HAS_CHARGE;
        orc.skills = SK_PRIMARY_MELEE;
        orc.hp = 140; orc.hp_max = 140; orc.ap = 9; orc.ap_max = 9; orc.fat = 0; orc.fat_max = 120;
        orc.msk = 70; orc.r1_msk_unbaked = 70.0; orc.mdef = 0; orc.r1_mdef_unbaked = 0.0;
        orc.dmg_min = 40; orc.dmg_max = 55; orc.pri_ap = 4; orc.pri_max_r = 1; orc.brav = 70;
        orc.morale = MORALE_STEADY; orc.init = 90; orc.base_init = 90; orc.set_init_base(90.0);

        let mut def = FlatActor::default();
        def.uid = 1; def.side = 0; def.orig_side = 0; def.tile = t0;
        def.flags = FL_ALIVE | FL_HAS_SHIELD;
        def.effects = def_eff;
        def.skills = SK_PRIMARY_MELEE | def_skills;
        def.hp = 100; def.hp_max = 100; def.ap = 9; def.ap_max = 9; def.fat = 0; def.fat_max = 120;
        def.msk = 220; def.r1_msk_unbaked = 220.0; def.mdef = 15; def.r1_mdef_unbaked = 15.0;
        def.dmg_min = 40; def.dmg_max = 50; def.pri_ap = 4; def.pri_max_r = 1; def.sh_cond = 48;
        def.morale = MORALE_STEADY; def.init = 100; def.base_init = 100; def.set_init_base(100.0);

        st.actors[0] = orc; st.actors[1] = def; st.n_actors = 2; st.init_actor_count = 2;
        st.occ_actor[t2 as usize] = 0; st.occ_actor[t0 as usize] = 1;
        st
    };

    // 1a. Charge closes 2 tiles adjacent to `t0` -> strips Shieldwall & can stun across 8 seeds
    let mut charge_closed = false;
    let mut charge_stripped_sw = false;
    let mut charge_stunned_any = false;
    for s in 0..8u64 {
        let mut st = make_orc_scene(EFF_SHIELDWALL, SK_SHIELDWALL);
        st.rng = FastRng::new(8410 + s);
        let _ = step_actor_regime(&mut st, 0, REGIME_DEFAULT);
        if st.actors[0].tile != t2 && st.map.tile_dist(st.actors[0].tile, t0) == 1 { charge_closed = true; }
        if (st.actors[1].effects & EFF_SHIELDWALL) == 0 { charge_stripped_sw = true; }
        if st.actors[1].is_stunned() { charge_stunned_any = true; }
    }
    // 1b. Indomitable defender is NEVER stunned by Orc Charge!
    let mut indom_blocked_stun = true;
    for s in 0..8u64 {
        let mut st = make_orc_scene(EFF_INDOMITABLE, SK_INDOMITABLE);
        st.rng = FastRng::new(8420 + s);
        let _ = step_actor_regime(&mut st, 0, REGIME_DEFAULT);
        if st.actors[1].is_stunned() { indom_blocked_stun = false; }
    }
    // 1c. Spearwall AoO repels Orc Charge (`orc` stays at `t2` & takes damage!)
    let mut spearwall_repelled_charge = false;
    for s in 0..6u64 {
        let mut st = make_orc_scene(EFF_SPEARWALL, SK_SPEARWALL);
        st.rng = FastRng::new(8430 + s);
        let _ = step_actor_regime(&mut st, 0, REGIME_DEFAULT);
        if st.actors[0].tile == t2 && st.actors[0].hp < 140 {
            spearwall_repelled_charge = true;
            break;
        }
    }
    let orc_charge_ok = charge_closed && charge_stripped_sw && charge_stunned_any && indom_blocked_stun && spearwall_repelled_charge;

    // 2. Orc Line Breaker (`FL2_HAS_LINE_BREAKER`) pushes defender away from `t0` and advances `t1 -> t0` toward backline archer, blocked by Indomitable!
    let mut b_lb = make_orc_scene(EFF_SHIELDWALL, SK_SHIELDWALL);
    b_lb.occ_actor[t2 as usize] = -1;
    b_lb.actors[0].tile = t1;
    b_lb.occ_actor[t1 as usize] = 0;
    b_lb.actors[0].flags2 = FL2_HAS_LINE_BREAKER;
    // Place a ranged backliner 1 step behind `t3` (or adjacent to `t3` farther from `t1`) so `t3` remains free as push destination!
    let archer_t = (0..6)
        .map(|d| b_lb.map.neighbors[t3 as usize][d])
        .find(|&nb| nb >= 0 && b_lb.map.static_blocked[nb as usize] == 0 && b_lb.occ_actor[nb as usize] < 0 && b_lb.map.tile_dist(t1, nb) >= 3)
        .unwrap_or(t3);
    let mut arch = FlatActor::default();
    arch.uid = 2; arch.side = 0; arch.orig_side = 0; arch.tile = archer_t;
    arch.flags = FL_ALIVE | FL_IS_RANGED; arch.hp = 80; arch.hp_max = 80; arch.morale = MORALE_STEADY;
    b_lb.actors[2] = arch;
    b_lb.n_actors = 3;
    b_lb.init_actor_count = 3;
    b_lb.occ_actor[archer_t as usize] = 2;
    let mut b_lb_ind = b_lb.fast_clone(8441);
    b_lb_ind.actors[1].effects = EFF_INDOMITABLE;
    let _ = step_actor_regime(&mut b_lb, 0, REGIME_DEFAULT);
    let _ = step_actor_regime(&mut b_lb_ind, 0, REGIME_DEFAULT);
    let orc_line_breaker_ok = b_lb.actors[1].tile != t0
        && b_lb.actors[0].tile == t0
        && (b_lb.actors[1].effects & EFF_SHIELDWALL) == 0
        && b_lb_ind.actors[1].tile == t0;

    // 3. Orc Warcry (`FL2_HAS_WARCRY`) sets `EFF_WARCRY_USED` on R2+ and fires only once
    let mut b_wc = make_orc_scene(0, 0);
    b_wc.round = 2;
    b_wc.actors[0].flags2 = FL2_HAS_WARCRY;
    b_wc.actors[1].brav = 35;
    let _ = step_actor_regime(&mut b_wc, 0, REGIME_DEFAULT);
    let orc_warcry_ok = (b_wc.actors[0].effects & EFF_WARCRY_USED) != 0;

    // 4. Orc Berserker kill rage (`berserk_rage_stacks += 1`, `dmg_mult` +0.10, `dmg_recv_mult` *0.92)
    let mut b_rage = make_orc_scene(0, 0);
    b_rage.occ_actor[t2 as usize] = -1;
    b_rage.actors[0].tile = t1;
    b_rage.occ_actor[t1 as usize] = 0;
    b_rage.actors[0].flags2 = FL2_IS_ORC_BERSERKER;
    b_rage.actors[0].dmg_tot_mult = 1.0;
    b_rage.actors[0].recv_tot = 1.0;
    on_actor_killed(&mut b_rage, Some(0), 1, false);
    let berserker_rage_ok = b_rage.actors[0].berserk_rage_stacks == 1
        && (b_rage.actors[0].dmg_tot_mult - 1.10).abs() < 1e-4
        && (b_rage.actors[0].recv_tot - 0.92).abs() < 1e-4;

    // 5. Gen 84 candidate pool: `kind=35` (Spearwall), `kind=53` (attack_primary), `kind=54` (step_and_attack),
    //    `kind=55` (move_anti_charge), `kind=56` (move_occupy_corpse)!
    let mut b_spw = make_orc_scene(0, SK_SPEARWALL);
    b_spw.actors[1].flags2 |= FL2_HAS_SPEAR_WEP;
    let cands_spw = generate_candidates_rs(&b_spw, 1, MAX_NN_CANDS);
    let has_spearwall_35 = cands_spw.iter().any(|c| c.kind == 35);
    let has_step_atk_54 = cands_spw.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND);
    let has_anti_chg_55 = cands_spw.iter().any(|c| c.kind == MOVE_ANTI_CHARGE_KIND);
    // Execute kind=35 Spearwall -> sets EFF_SPEARWALL
    let mut b_spw_ex = b_spw.fast_clone(8450);
    let spw_res = execute_candidate_rs(&mut b_spw_ex, 1, &CandidateAction { kind: 35, slot_idx: -1, target_uid: -1, dest_tile: -1, prio_q: 0 }, REGIME_DEFAULT);
    let spearwall_exec_ok = spw_res == 1 && (b_spw_ex.actors[1].effects & EFF_SPEARWALL) != 0;

    // Adjacent attack_primary (53) + unoccupied high-value corpse move_occupy_corpse (56)
    let mut b_c53 = make_orc_scene(0, 0);
    b_c53.occ_actor[t2 as usize] = -1;
    b_c53.actors[0].tile = t1;
    b_c53.occ_actor[t1 as usize] = 0;
    b_c53.corpse_tile[t3 as usize] = CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_HIGH_WEP;
    b_c53.corpse_max_hp[t3 as usize] = 180;
    let cands_53 = generate_candidates_rs(&b_c53, 1, MAX_NN_CANDS);
    let has_atk_pri_53 = cands_53.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 0);
    // For move_occupy_corpse (56), place actor free (not in ZoC) next to high-value corpse `t3`
    let mut b_c56 = make_orc_scene(0, 0);
    b_c56.corpse_tile[t3 as usize] = CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_HIGH_WEP;
    b_c56.corpse_max_hp[t3 as usize] = 180;
    let cands_56 = generate_candidates_rs(&b_c56, 1, MAX_NN_CANDS);
    let has_occ_corpse_56 = cands_56.iter().any(|c| c.kind == MOVE_OCCUPY_CORPSE_KIND && c.dest_tile == t3);
    let mut b_c56_ex = b_c56.fast_clone(8451);
    let occ_res = execute_candidate_rs(&mut b_c56_ex, 1, &CandidateAction { kind: MOVE_OCCUPY_CORPSE_KIND, slot_idx: -1, target_uid: -1, dest_tile: t3, prio_q: 0 }, REGIME_DEFAULT);
    let occ_corpse_exec_ok = occ_res == 1 && b_c56_ex.actors[1].tile == t3;
    let new_cands_ok = has_spearwall_35 && spearwall_exec_ok && has_atk_pri_53 && has_step_atk_54 && has_anti_chg_55 && has_occ_corpse_56 && occ_corpse_exec_ok;

    // 6. `U_pve` vs `Q_sym` (`is_mirror` branch, shieldbearer survive > enemy shield threat, timeout -70, LoneWolf avatar non-Chief)
    let mut s_u = base.fast_clone(8460);
    s_u.n_actors = 4;
    s_u.init_actor_count = 4;
    for i in 0..4 {
        let mut a = FlatActor::default();
        a.uid = i as u16;
        a.side = if i < 2 { 0 } else { 1 };
        a.orig_side = a.side;
        a.tile = (10 + i as i16).min((s_u.map.n_tiles - 1) as i16);
        a.hp_max = 100; a.hp = 100; a.body_arm_max = 200; a.body_arm = 200; a.head_arm_max = 200; a.head_arm = 200;
        a.flags = FL_ALIVE | if i % 2 == 0 { FL_HAS_SHIELD } else { FL_IS_2H };
        if i % 2 == 0 {
            a.sh_cond = 40;
            a.r1_sh_mdef = 15;
        }
        if i == 1 {
            a.flags2 |= FL2_IS_PLAYER_AVATAR;
            a.perks |= PERK_LONE_WOLF;
        }
        s_u.actors[i] = a;
    }
    // Mirror invariance check: even when `use_u_pve == true`, `is_mirror == true` MUST force strictly zero-sum `Q_sym`!
    s_u.is_mirror = true;
    s_u.use_u_pve = true;
    let mut s_u_flip = s_u.fast_clone(8460);
    s_u_flip.flip_perspective();
    let mirror_zero_sum_ok = (eval_battle_utility(&s_u, false) + eval_battle_utility(&s_u_flip, false)).abs() < 1e-4;

    // PvE checks: exact timeout delta (-70.0), timeout strictly negative, 1-for-1 equal-loss trade penalized vs intact,
    // shieldbearer survive weight (1.35) > enemy shield threat weight (0.65), LoneWolf avatar (2.40) !is_chief()
    s_u.is_mirror = false;
    let u_no_timeout_even = eval_battle_utility(&s_u, false);
    let u_timeout_even = eval_battle_utility(&s_u, true);
    let w_ally_sh = ally_survive_weight(&s_u.actors[0]);
    let w_enemy_sh = enemy_threat_weight(&s_u.actors[2]);
    let w_avatar = ally_survive_weight(&s_u.actors[1]);
    let mut glad_a = s_u.actors[1];
    glad_a.perks = 0;
    let w_gladiator = ally_survive_weight(&glad_a);
    let avatar_not_chief = !s_u.actors[1].is_chief();
    let u_pve_ok = mirror_zero_sum_ok
        && ((u_timeout_even - u_no_timeout_even) + 70.0).abs() < 1e-3
        && u_timeout_even < 0.0
        && (w_ally_sh - 1.35).abs() < 1e-3 && (w_enemy_sh - 0.65).abs() < 1e-3
        && (w_avatar - 2.40).abs() < 1e-3 && (w_gladiator - 1.65).abs() < 1e-3
        && avatar_not_chief;

    // 7. `F_ENT == 54` cols 46..54 non-zero + FoW zero-leak + mutual-visibility perspective-flip symmetry!
    let mut b_f54 = make_orc_scene(EFF_SPEARWALL, SK_SPEARWALL);
    b_f54.corpse_tile.fill(0);
    b_f54.actors[0].flags2 = FL2_HAS_CHARGE | FL2_IS_ORC_BERSERKER;
    b_f54.actors[0].berserk_rage_stacks = 2;
    b_f54.actors[0].vision = 99;
    b_f54.actors[1].vision = 99;
    b_f54.corpse_tile[t3 as usize] = CORPSE_PRESENT | CORPSE_SELF_RES | CORPSE_HIGH_WEP;
    b_f54.corpse_max_hp[t3 as usize] = 160;
    start_new_round(&mut b_f54);
    refresh_public_focus_blackboard(&mut b_f54);
    let mut b_f54_f = b_f54.fast_clone(8470);
    b_f54_f.flip_perspective();
    let cb0 = extract_compact_board(&b_f54);
    let cbf = extract_compact_board(&b_f54_f);
    let n54 = (cb0.n_ent as usize).clamp(1, MAX_NN_ENTITIES);
    let g0 = cb0.geom.clone();
    let gf = cbf.geom.clone();
    let (e0, _, gl0) = pack_compact_states_for_ort(&[cb0], n54);
    let (e_sw, gl_sw) = swap_packed_board_batch(&e0, &gl0, 1, n54);
    let (ef, _, glf) = pack_compact_states_for_ort(&[cbf], n54);
    let mut max_f54_diff = 0.0f32;
    let mut max_f54_col = 0usize;
    let mut any_g84_col_nz = false;
    let mut matched54 = 0usize;
    for sl in 0..n54 {
        let key = (
            g0[sl * 6],
            g0[sl * 6 + 1],
            g0[sl * 6 + 3] < 2,
            e0[sl * F_ENT + 36] > 0.5,
            e0[sl * F_ENT + 37] > 0.5,
        );
        if let Some(slf) = (0..n54).find(|&j| {
            (
                gf[j * 6],
                gf[j * 6 + 1],
                gf[j * 6 + 3] < 2,
                ef[j * F_ENT + 36] > 0.5,
                ef[j * F_ENT + 37] > 0.5,
            ) == key
        }) {
            matched54 += 1;
            for col in 1..F_ENT {
                let d = (e_sw[sl * F_ENT + col] - ef[slf * F_ENT + col]).abs();
                if d > max_f54_diff {
                    max_f54_diff = d;
                    max_f54_col = col;
                }
                if col >= 46 && e_sw[sl * F_ENT + col].abs() > 1e-6 {
                    any_g84_col_nz = true;
                }
            }
        }
    }
    let max_gl_diff = gl_sw.iter().zip(glf.iter()).map(|(a, b)| (a - b).abs()).fold(0.0f32, f32::max);
    let f54_sym_ok = matched54 == n54 && any_g84_col_nz && max_f54_diff < 1e-5 && max_gl_diff < 1e-5;

    let all_ok = constants_ok && orc_charge_ok && orc_line_breaker_ok && orc_warcry_ok && berserker_rage_ok && new_cands_ok && u_pve_ok && f54_sym_ok;
    Ok(json!({
        "constants_ok": constants_ok,
        "orc_charge_ok": orc_charge_ok,
        "charge_closed": charge_closed,
        "charge_stripped_sw": charge_stripped_sw,
        "charge_stunned_any": charge_stunned_any,
        "indom_blocked_stun": indom_blocked_stun,
        "spearwall_repelled_charge": spearwall_repelled_charge,
        "orc_line_breaker_ok": orc_line_breaker_ok,
        "orc_warcry_ok": orc_warcry_ok,
        "berserker_rage_ok": berserker_rage_ok,
        "new_cands_ok": new_cands_ok,
        "has_spearwall_35": has_spearwall_35,
        "spearwall_exec_ok": spearwall_exec_ok,
        "has_atk_pri_53": has_atk_pri_53,
        "has_step_atk_54": has_step_atk_54,
        "has_anti_chg_55": has_anti_chg_55,
        "has_occ_corpse_56": has_occ_corpse_56,
        "occ_corpse_exec_ok": occ_corpse_exec_ok,
        "u_pve_ok": u_pve_ok,
        "mirror_zero_sum_ok": mirror_zero_sum_ok,
        "u_timeout_even": u_timeout_even,
        "w_ally_sh": w_ally_sh,
        "w_enemy_sh": w_enemy_sh,
        "w_avatar": w_avatar,
        "w_gladiator": w_gladiator,
        "f54_sym_ok": f54_sym_ok,
        "max_f54_diff": max_f54_diff,
        "max_f54_col": max_f54_col,
        "all_ok": all_ok,
    })
    .to_string())
}

static G85_CACHED_SNAPS: std::sync::OnceLock<std::sync::RwLock<std::sync::Arc<Vec<FlatBattleState>>>> =
    std::sync::OnceLock::new();

fn get_g85_cached_snaps() -> &'static std::sync::RwLock<std::sync::Arc<Vec<FlatBattleState>>> {
    G85_CACHED_SNAPS.get_or_init(|| std::sync::RwLock::new(std::sync::Arc::new(Vec::new())))
}

#[pyfunction]
fn g85_cache_train_snapshots(py: Python<'_>, snap_jsons: Vec<String>, base_seed: u64) -> PyResult<usize> {
    let parsed: Vec<FlatBattleState> = py.allow_threads(|| {
        snap_jsons
            .par_iter()
            .enumerate()
            .filter_map(|(i, s)| {
                let sd = base_seed + i as u64;
                parse_snapshot_json(s, sd)
                    .or_else(|_| parse_live_public_json(s, sd).map(|(st, _)| st))
                    .ok()
            })
            .collect()
    });
    let n = parsed.len();
    let mut g = get_g85_cached_snaps().write().map_err(|_| PyValueError::new_err("snap cache poisoned"))?;
    *g = std::sync::Arc::new(parsed);
    Ok(n)
}

#[pyfunction]
#[pyo3(signature = (n_snap_use=0, snap_offset=0, n_procgen=200, nodes_per_battle=12, accel_mode=2, n_screen=4, n_refine=8, n_tight=16, hard_delta=20.0, quiet_keep_prob=0.18, base_seed=850001, q_abs_max=260.0, trunc_prob=0.80, trunc_rounds=3, dagger_prob=0.55))]
#[allow(clippy::too_many_arguments)]
fn g85_generate_afterstate_bytes<'py>(
    py: Python<'py>,
    n_snap_use: usize,
    snap_offset: usize,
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
) -> PyResult<(Bound<'py, PyBytes>, usize, usize, f64)> {
    let t0 = std::time::Instant::now();
    let cached = get_g85_cached_snaps()
        .read()
        .map_err(|_| PyValueError::new_err("snap cache poisoned"))?
        .clone();
    let (raw_bytes, n_recs, n_scanned) = py.allow_threads(|| {
        let mut selected: Vec<FlatBattleState> = Vec::with_capacity(n_snap_use);
        if n_snap_use > 0 && !cached.is_empty() {
            let m = cached.len();
            for i in 0..n_snap_use {
                selected.push(cached[(snap_offset + i) % m].fast_clone(base_seed + i as u64));
            }
        }
        let (recs, scanned) = generate_afterstate_records_fast_g85(
            &selected,
            n_procgen,
            nodes_per_battle,
            accel_mode,
            n_screen,
            n_refine,
            n_tight,
            hard_delta,
            quiet_keep_prob,
            base_seed,
            q_abs_max,
            trunc_prob,
            trunc_rounds,
            dagger_prob,
        );
        let nr = recs.len();
        let bytes = pack_afterstate_records_binary(&recs);
        (bytes, nr, scanned)
    });
    let elapsed = t0.elapsed().as_secs_f64();
    Ok((PyBytes::new(py, &raw_bytes), n_recs, n_scanned, elapsed))
}

#[pyfunction]
fn ebc_load_model(path: &str) -> PyResult<bool> {
    crate::enemy_bc::load_enemy_bc_file(path).map_err(PyValueError::new_err)?;
    Ok(true)
}

#[pyfunction]
fn ebc_clear_model() -> PyResult<bool> {
    crate::enemy_bc::clear_enemy_bc_model();
    Ok(true)
}

#[pyfunction]
fn ebc_load_outer_model(path: &str) -> PyResult<bool> {
    crate::enemy_bc::load_outer_enemy_bc_file(path).map_err(PyValueError::new_err)?;
    Ok(true)
}

#[pyfunction]
fn ebc_clear_outer_model() -> PyResult<bool> {
    crate::enemy_bc::clear_outer_enemy_bc_model();
    Ok(true)
}

#[pyfunction]
#[pyo3(signature = (fam, act_type, sub_op, feat, role=0))]
fn ebc_score_cand_parity(fam: usize, act_type: usize, sub_op: usize, feat: Vec<f32>, role: usize) -> PyResult<f32> {
    let m = crate::enemy_bc::get_enemy_bc_model().ok_or_else(|| PyValueError::new_err("no EBC model loaded"))?;
    if feat.len() == crate::enemy_bc::EBC6_FEAT_DIM && m.is_v6_moe {
        let mut arr = [0.0f32; crate::enemy_bc::EBC6_FEAT_DIM];
        arr.copy_from_slice(&feat);
        return Ok(m.score_cand_v6(fam, role, act_type, sub_op, &arr));
    }
    if feat.len() != crate::enemy_bc::EBC_FEAT_DIM {
        return Err(PyValueError::new_err(format!("expected {} or {} floats, got {}", crate::enemy_bc::EBC_FEAT_DIM, crate::enemy_bc::EBC6_FEAT_DIM, feat.len())));
    }
    let mut arr = [0.0f32; crate::enemy_bc::EBC_FEAT_DIM];
    arr.copy_from_slice(&feat);
    Ok(m.score_cand_v5(fam, act_type, sub_op, &arr))
}

#[pyfunction]
fn ebc_is_loaded() -> PyResult<bool> {
    Ok(crate::enemy_bc::get_enemy_bc_model().is_some())
}

#[pyfunction]
#[pyo3(signature = (temp=0.55, aggro_prob=0.30))]
fn ebc_set_runtime_params(temp: f32, aggro_prob: f32) -> PyResult<(f32, f32)> {
    crate::enemy_bc::set_ebc_runtime_params(temp, aggro_prob);
    Ok((crate::enemy_bc::get_ebc_temp(), crate::enemy_bc::get_ebc_aggro_prob()))
}

#[pyfunction]
#[pyo3(signature = (jsonl_path, out_bin_path, require_clean_g88=false, v6_mode=false))]
fn ebc_extract_live_jsonl(
    py: Python<'_>,
    jsonl_path: &str,
    out_bin_path: &str,
    require_clean_g88: bool,
    v6_mode: bool,
) -> PyResult<String> {
    py.allow_threads(|| {
        if v6_mode {
            crate::enemy_bc::extract_ebc_dataset_v6_from_live_jsonl(jsonl_path, out_bin_path, require_clean_g88)
        } else {
            crate::enemy_bc::extract_ebc_dataset_from_live_jsonl_opts(jsonl_path, out_bin_path, require_clean_g88)
        }
    })
    .map_err(PyValueError::new_err)
}

#[pyfunction]
fn ebc_extract_pretrain_procgen(py: Python<'_>, n_battles: usize, seed_base: u64, out_bin_path: &str) -> PyResult<String> {
    py.allow_threads(|| crate::enemy_bc::extract_ebc_pretrain_from_procgen(n_battles, seed_base, out_bin_path))
        .map_err(PyValueError::new_err)
}

#[pyfunction]
fn ebc_bench_throughput(py: Python<'_>, n_battles: usize, seed_base: u64) -> PyResult<String> {
    Ok(py.allow_threads(|| crate::enemy_bc::bench_ebc_single_core_throughput(n_battles, seed_base)))
}

#[pyfunction]
fn eval_battle_full_rs(py: Python<'_>, snap_json: &str, seed: u64, cfg_json: &str) -> PyResult<String> {
    let snap_owned = snap_json.to_string();
    let cfg_owned = cfg_json.to_string();
    let out_res: Result<String, String> = py.allow_threads(move || {
        let cfg: crate::plan_b_eval::BattleEvalConfig = if cfg_owned.trim().is_empty() {
            crate::plan_b_eval::BattleEvalConfig::default()
        } else {
            serde_json::from_str(&cfg_owned).map_err(|e| format!("Invalid BattleEvalConfig JSON: {e}"))?
        };
        let res = crate::plan_b_eval::run_full_battle_rs(&snap_owned, seed, &cfg)?;
        serde_json::to_string(&res).map_err(|e| format!("Serialize BattleEvalResult error: {e}"))
    });
    match out_res {
        Ok(s) => Ok(s),
        Err(e) => Err(pyo3::exceptions::PyRuntimeError::new_err(e)),
    }
}

#[pyfunction]
fn eval_battles_batch_rs(
    py: Python<'_>,
    snap_jsons: Vec<String>,
    seeds: Vec<u64>,
    cfg_json: &str,
    n_workers: usize,
) -> PyResult<String> {
    let cfg_owned = cfg_json.to_string();
    let out_res: Result<String, String> = py.allow_threads(move || {
        let cfg: crate::plan_b_eval::BattleEvalConfig = if cfg_owned.trim().is_empty() {
            crate::plan_b_eval::BattleEvalConfig::default()
        } else {
            serde_json::from_str(&cfg_owned).map_err(|e| format!("Invalid BattleEvalConfig JSON: {e}"))?
        };
        let res_vec = crate::plan_b_eval::eval_battles_batch_rs(&snap_jsons, &seeds, &cfg, n_workers)?;
        serde_json::to_string(&res_vec).map_err(|e| format!("Serialize Vec<BattleEvalResult> failed: {e}"))
    });
    out_res.map_err(|e| pyo3::exceptions::PyRuntimeError::new_err(e))
}

#[pyfunction]
#[pyo3(signature = (afterstate_path, dll_path=None, use_gpu=true, prefer_trt=true))]
fn ort_load_afterstate_alt(
    afterstate_path: &str,
    dll_path: Option<&str>,
    use_gpu: bool,
    prefer_trt: bool,
) -> PyResult<String> {
    ort_eval::load_afterstate_alt_onnx(afterstate_path, dll_path, use_gpu, prefer_trt)
        .map_err(pyo3::exceptions::PyRuntimeError::new_err)
}

#[pyfunction]
fn load_afterstate_head_alt(path: &str) -> PyResult<String> {
    load_afterstate_head_alt_file(path).map_err(pyo3::exceptions::PyRuntimeError::new_err)
}

#[pyfunction]
fn eval_mirror_h2h_rs(
    py: Python<'_>,
    snap_json: &str,
    seed: u64,
    cfg_slot0_json: &str,
    cfg_slot1_json: &str,
    home_is_slot0: bool,
) -> PyResult<String> {
    let snap_owned = snap_json.to_string();
    let c0_owned = cfg_slot0_json.to_string();
    let c1_owned = cfg_slot1_json.to_string();
    let out_res: Result<String, String> = py.allow_threads(move || {
        let c0: crate::plan_b_eval::BattleEvalConfig = if c0_owned.trim().is_empty() {
            crate::plan_b_eval::BattleEvalConfig::default()
        } else {
            serde_json::from_str(&c0_owned).map_err(|e| format!("Invalid cfg_slot0 JSON: {e}"))?
        };
        let c1: crate::plan_b_eval::BattleEvalConfig = if c1_owned.trim().is_empty() {
            crate::plan_b_eval::BattleEvalConfig::default()
        } else {
            serde_json::from_str(&c1_owned).map_err(|e| format!("Invalid cfg_slot1 JSON: {e}"))?
        };
        let res = crate::plan_b_eval::run_head_to_head_mirror_rs(&snap_owned, seed, &c0, &c1, home_is_slot0)?;
        serde_json::to_string(&res).map_err(|e| format!("Serialize BattleEvalResult failed: {e}"))
    });
    out_res.map_err(pyo3::exceptions::PyRuntimeError::new_err)
}

/// Gen 88 Stage 2: Toggle global deterministic expected-afterstate prior mode (`false` for frozen Gen 87 baseline, `true` for Gen 88).
#[pyfunction]
fn set_expected_afterstate_prior_rs(enabled: bool) -> bool {
    set_expected_afterstate_prior(enabled)
}

#[pyfunction]
fn get_expected_afterstate_prior_rs() -> bool {
    effective_expected_afterstate_prior()
}

#[pyfunction]
fn planb_profile_reset_rs() {
    crate::search::planb_profile_reset();
}

#[pyfunction]
fn planb_profile_summary_rs() -> String {
    crate::search::planb_profile_summary_json()
}

#[pyfunction]
fn g92_route_snapshot_json(snap_json: &str) -> PyResult<String> {
    let (state, _) = parse_snapshot_json(snap_json, 42)
        .map(|s| (s, 0))
        .or_else(|_| parse_live_public_json(snap_json, 42))
        .map_err(pyo3::exceptions::PyValueError::new_err)?;
    Ok(crate::search::route_snapshot_summary_json(&state))
}

#[pyclass(name = "MirrorArenaSession")]
struct PyMirrorArenaSession {
    inner: crate::plan_b_eval::MirrorArenaSession,
}

#[pymethods]
impl PyMirrorArenaSession {
    #[new]
    #[pyo3(signature = (snap_json, seed, max_rounds=32))]
    fn new(snap_json: &str, seed: u64, max_rounds: u16) -> PyResult<Self> {
        let inner = crate::plan_b_eval::MirrorArenaSession::new(snap_json, seed, max_rounds)
            .map_err(pyo3::exceptions::PyRuntimeError::new_err)?;
        Ok(Self { inner })
    }

    fn status(&self) -> PyResult<String> {
        serde_json::to_string(&self.inner.status())
            .map_err(|e| pyo3::exceptions::PyRuntimeError::new_err(format!("Serialize status error: {e}")))
    }

    fn decide_step(&mut self, py: Python<'_>, cfg_json: &str) -> PyResult<String> {
        let cfg: crate::plan_b_eval::BattleEvalConfig = if cfg_json.trim().is_empty() {
            crate::plan_b_eval::BattleEvalConfig::default()
        } else {
            serde_json::from_str(cfg_json)
                .map_err(|e| pyo3::exceptions::PyValueError::new_err(format!("Invalid cfg JSON: {e}")))?
        };
        let dec = py
            .allow_threads(|| self.inner.decide_current_step(&cfg))
            .map_err(pyo3::exceptions::PyRuntimeError::new_err)?;
        serde_json::to_string(&dec)
            .map_err(|e| pyo3::exceptions::PyRuntimeError::new_err(format!("Serialize decision error: {e}")))
    }

    fn apply_step(&mut self, dec_json: &str) -> PyResult<String> {
        let dec: crate::plan_b_eval::MirrorStepDecision = serde_json::from_str(dec_json)
            .map_err(|e| pyo3::exceptions::PyValueError::new_err(format!("Invalid decision JSON: {e}")))?;
        let st = self
            .inner
            .apply_current_step(&dec)
            .map_err(pyo3::exceptions::PyRuntimeError::new_err)?;
        serde_json::to_string(&st)
            .map_err(|e| pyo3::exceptions::PyRuntimeError::new_err(format!("Serialize status error: {e}")))
    }

    fn finish_result(&self) -> PyResult<String> {
        serde_json::to_string(&self.inner.finish_result())
            .map_err(|e| pyo3::exceptions::PyRuntimeError::new_err(format!("Serialize result error: {e}")))
    }
}

#[pyfunction]
fn ort_can_overlap_leaf_rs() -> bool {
    ort_eval::can_overlap_leaf_inference()
}

#[pyfunction]
fn g92_verify_head_parity_json(bin_path: &str, ref_json_path: &str) -> PyResult<String> {
    let raw = std::fs::read(bin_path)
        .map_err(|e| pyo3::exceptions::PyValueError::new_err(format!("read G92H {bin_path}: {e}")))?;
    let head = G92Head::load_from_bytes(&raw).map_err(pyo3::exceptions::PyValueError::new_err)?;
    let txt = std::fs::read_to_string(ref_json_path)
        .map_err(|e| pyo3::exceptions::PyValueError::new_err(format!("read ref json {ref_json_path}: {e}")))?;
    let val: serde_json::Value = serde_json::from_str(&txt)
        .map_err(|e| pyo3::exceptions::PyValueError::new_err(format!("parse ref json: {e}")))?;

    let to_f32_vec = |v: &serde_json::Value| -> Vec<f32> {
        v.as_array()
            .map(|a| a.iter().map(|x| x.as_f64().unwrap_or(0.0) as f32).collect())
            .unwrap_or_default()
    };
    let to_f32_mat = |v: &serde_json::Value| -> Vec<Vec<f32>> {
        v.as_array()
            .map(|a| a.iter().map(to_f32_vec).collect())
            .unwrap_or_default()
    };

    let pin = &val["policy_inputs"];
    let h_pre = to_f32_vec(&pin["h_pre"]);
    let h_posts_v = to_f32_mat(&pin["h_posts"]);
    let h_post_slices: Vec<&[f32]> = h_posts_v.iter().map(|r| r.as_slice()).collect();
    let tac_pre_v = to_f32_vec(&pin["tac_pre"]);
    let mut tac_pre = [0.0f32; G92H_TAC_DIM];
    tac_pre.copy_from_slice(&tac_pre_v[..G92H_TAC_DIM]);
    let tac_posts_v = to_f32_mat(&pin["tac_posts"]);
    let tac_posts: Vec<[f32; G92H_TAC_DIM]> = tac_posts_v
        .iter()
        .map(|r| {
            let mut a = [0.0f32; G92H_TAC_DIM];
            a.copy_from_slice(&r[..G92H_TAC_DIM]);
            a
        })
        .collect();
    let cands_m = to_f32_mat(&pin["cands"]);
    let cands_flat: Vec<f32> = cands_m.into_iter().flatten().collect();
    let v_pre = pin["v_pre"].as_f64().unwrap_or(0.0) as f32;
    let v_posts = to_f32_vec(&pin["v_posts"]);
    let auxs_m = to_f32_mat(&pin["auxs"]);
    let auxs_flat: Vec<f32> = auxs_m.into_iter().flatten().collect();
    let k = h_post_slices.len();

    let mut max_pol_diff = 0.0f32;
    let mut alpha0_exact = true;
    for pc in val["policy_cases"].as_array().cloned().unwrap_or_default() {
        let d = pc["doctrine_id"].as_u64().unwrap_or(0) as u8;
        let r = pc["regime_id"].as_u64().unwrap_or(0) as u8;
        let go = pc["g_open"].as_f64().unwrap_or(0.0) as f32;
        let exp_anc = to_f32_vec(&pc["anchor_scores"]);
        let exp_out = to_f32_vec(&pc["out_scores"]);
        let mut got_anc = vec![0.0f32; k];
        let mut got_out = vec![0.0f32; k];
        head.score_policy_expert(
            d, r, go, &h_pre, &h_post_slices, &tac_pre, &tac_posts, &cands_flat, v_pre, &v_posts,
            &auxs_flat, &mut got_anc, &mut got_out,
        );
        if head.policy_alpha(d, r) == 0.0 && got_anc != got_out {
            alpha0_exact = false;
        }
        for i in 0..k {
            max_pol_diff = max_pol_diff.max((got_anc[i] - exp_anc[i]).abs());
            max_pol_diff = max_pol_diff.max((got_out[i] - exp_out[i]).abs());
        }
    }

    let mut max_sym_diff = 0.0f32;
    let mut max_anti_err = 0.0f32;
    for sc in val["sym_cases"].as_array().cloned().unwrap_or_default() {
        let sid = sc["sym_id"].as_u64().unwrap_or(0) as u8;
        let vrp = sc["v_raw_pos"].as_f64().unwrap_or(0.0) as f32;
        let vrn = sc["v_raw_neg"].as_f64().unwrap_or(0.0) as f32;
        let hp = to_f32_vec(&sc["h_pos"]);
        let hn = to_f32_vec(&sc["h_neg"]);
        let tp_v = to_f32_vec(&sc["tac_pos"]);
        let tn_v = to_f32_vec(&sc["tac_neg"]);
        let gp_v = to_f32_vec(&sc["glob_pos"]);
        let gn_v = to_f32_vec(&sc["glob_neg"]);
        let mut tp = [0.0f32; G92H_TAC_DIM];
        let mut tn = [0.0f32; G92H_TAC_DIM];
        let mut gp = [0.0f32; F_GLOBAL];
        let mut gn = [0.0f32; F_GLOBAL];
        tp.copy_from_slice(&tp_v[..G92H_TAC_DIM]);
        tn.copy_from_slice(&tn_v[..G92H_TAC_DIM]);
        gp.copy_from_slice(&gp_v[..F_GLOBAL]);
        gn.copy_from_slice(&gn_v[..F_GLOBAL]);
        let exp_res = to_f32_vec(&sc["residual_pos"]);
        let exp_v = sc["v_antisym"].as_f64().unwrap_or(0.0) as f32;
        let got_res = head.eval_sym_val_residual(sid, &hp, &tp, &gp);
        for i in 0..4 {
            max_sym_diff = max_sym_diff.max((got_res[i] - exp_res[i]).abs());
        }
        let v_s = head.eval_antisym_value(sid, vrp, &hp, &tp, &gp, vrn, &hn, &tn, &gn);
        let v_sw = head.eval_antisym_value(sid, vrn, &hn, &tn, &gn, vrp, &hp, &tp, &gp);
        max_sym_diff = max_sym_diff.max((v_s - exp_v).abs());
        max_anti_err = max_anti_err.max((v_s + v_sw).abs());
    }

    let ok = max_pol_diff < 1e-5 && max_sym_diff < 1e-5 && max_anti_err == 0.0 && alpha0_exact;
    let out = serde_json::json!({
        "ok": ok,
        "summary": head.summary_string(),
        "max_pol_diff": max_pol_diff,
        "max_sym_diff": max_sym_diff,
        "max_anti_err": max_anti_err,
        "alpha0_exact": alpha0_exact,
    });
    if !ok {
        return Err(pyo3::exceptions::PyValueError::new_err(format!(
            "G92H Rust/Python parity FAILED: {out}"
        )));
    }
    Ok(out.to_string())
}

#[pymodule]
fn headless_bb_rs(m: &Bound<'_, PyModule>) -> PyResult<()> {
    // Ensure Rayon global worker threads get 16 MiB stacks on Windows (default python.exe stack is 1-2 MiB).
    let _ = rayon::ThreadPoolBuilder::new()
        .stack_size(16 * 1024 * 1024)
        .build_global();
    m.add_class::<PyMirrorArenaSession>()?;
    m.add_function(wrap_pyfunction!(set_expected_afterstate_prior_rs, m)?)?;
    m.add_function(wrap_pyfunction!(get_expected_afterstate_prior_rs, m)?)?;
    m.add_function(wrap_pyfunction!(planb_profile_reset_rs, m)?)?;
    m.add_function(wrap_pyfunction!(planb_profile_summary_rs, m)?)?;
    m.add_function(wrap_pyfunction!(g85_cache_train_snapshots, m)?)?;
    m.add_function(wrap_pyfunction!(g85_generate_afterstate_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_load_model, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_clear_model, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_load_outer_model, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_clear_outer_model, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_score_cand_parity, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_is_loaded, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_set_runtime_params, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_extract_live_jsonl, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_extract_pretrain_procgen, m)?)?;
    m.add_function(wrap_pyfunction!(ebc_bench_throughput, m)?)?;
    m.add_function(wrap_pyfunction!(eval_battle_full_rs, m)?)?;
    m.add_function(wrap_pyfunction!(eval_battles_batch_rs, m)?)?;
    m.add_function(wrap_pyfunction!(eval_mirror_h2h_rs, m)?)?;
    m.add_function(wrap_pyfunction!(ort_load_afterstate_alt, m)?)?;
    m.add_function(wrap_pyfunction!(load_afterstate_head_alt, m)?)?;
    m.add_function(wrap_pyfunction!(g92_verify_head_parity_json, m)?)?;
    m.add_function(wrap_pyfunction!(verify_cands_meta_only_parity, m)?)?;
    m.add_function(wrap_pyfunction!(audit_snapshot_physics, m)?)?;
    m.add_function(wrap_pyfunction!(audit_wait_physics_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_phase0_gen80_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_phase03_gen82_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_stage1_gen84_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_rules_fixes_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_v180_rules_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_live_json_roundtrip_rs, m)?)?;
    m.add_function(wrap_pyfunction!(audit_los_cache_exact, m)?)?;
    m.add_function(wrap_pyfunction!(audit_teacher_variance_rs, m)?)?;
    m.add_function(wrap_pyfunction!(benchmark_throughput, m)?)?;
    m.add_function(wrap_pyfunction!(eval_snapshots_batch, m)?)?;
    m.add_function(wrap_pyfunction!(ort_load_models, m)?)?;
    m.add_function(wrap_pyfunction!(ort_load_models_ext, m)?)?;
    m.add_function(wrap_pyfunction!(ort_load_afterstate_head, m)?)?;
    m.add_function(wrap_pyfunction!(ort_benchmark_gpu, m)?)?;
    m.add_function(wrap_pyfunction!(ort_status, m)?)?;
    m.add_function(wrap_pyfunction!(get_tq_fallback_count, m)?)?;
    m.add_function(wrap_pyfunction!(reset_tq_fallback_count, m)?)?;
    m.add_function(wrap_pyfunction!(ort_predict_policy_json, m)?)?;
    m.add_function(wrap_pyfunction!(ort_predict_afterstate_json, m)?)?;
    m.add_function(wrap_pyfunction!(ort_eval_value_json, m)?)?;
    m.add_function(wrap_pyfunction!(ort_check_antisym_gpu, m)?)?;
    m.add_function(wrap_pyfunction!(ort_check_afterstate_antisym_gpu, m)?)?;
    m.add_function(wrap_pyfunction!(ort_check_afterstate_dual_sym_gpu, m)?)?;
    m.add_function(wrap_pyfunction!(ort_can_overlap_leaf_rs, m)?)?;
    m.add_function(wrap_pyfunction!(ismcts_select_action, m)?)?;
    m.add_function(wrap_pyfunction!(extract_graph_features_json, m)?)?;
    m.add_function(wrap_pyfunction!(extract_graph_features_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(extract_afterstate_batch_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(generate_procgen_stats, m)?)?;
    m.add_function(wrap_pyfunction!(generate_ranking_dataset, m)?)?;
    m.add_function(wrap_pyfunction!(generate_ranking_dataset_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(generate_afterstate_dataset_bytes, m)?)?;
    m.add_function(wrap_pyfunction!(g92_route_snapshot_json, m)?)?;
    m.add("MAX_NN_ENTITIES", MAX_NN_ENTITIES)?;
    m.add("F_ENT", F_ENT)?;
    m.add("F_ENT_LEGACY", F_ENT_LEGACY)?;
    m.add("F_PAIR", F_PAIR)?;
    m.add("MAX_NN_CANDS", MAX_NN_CANDS)?;
    m.add("F_CAND", F_CAND)?;
    m.add("F_GLOBAL", F_GLOBAL)?;
    m.add("VALUE_SCALE_G82", VALUE_SCALE_G82)?;
    Ok(())
}
