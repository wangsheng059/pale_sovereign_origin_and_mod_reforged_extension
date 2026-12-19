use super::*;
use super::config_and_gates::WideBudgetGuard;
use crate::state::*;
use std::collections::HashMap;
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
