//! Gen 86 Stage 1 Deterministic Regression & Architecture Unit Tests (`tests_gen86`).

use crate::plan_b_eval::*;
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::state::*;
use serde_json::json;
use std::sync::atomic::Ordering;

#[test]
fn test_g86_empty_tq_forces_fallback_queue_and_counter() {
    let before = LIVE_TQ_FALLBACK_COUNT.load(Ordering::Relaxed);
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 100, "tq": [], "tiles": [],
        "actors": [
            {"id": 100, "side": 0, "x": 4, "y": 6, "hp": 70, "hpMax": 70, "bArm": 65, "bArmMax": 65, "hArm": 55, "hArmMax": 55, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 5, "init": 105, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 101, "side": 0, "x": 4, "y": 7, "hp": 70, "hpMax": 70, "bArm": 65, "bArmMax": 65, "hArm": 55, "hArmMax": 55, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 5, "init": 98, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 200, "side": 1, "x": 10, "y": 6, "hp": 80, "hpMax": 80, "bArm": 70, "bArmMax": 70, "hArm": 60, "hArmMax": 60, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 8, "rdef": 5, "init": 102, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();

    let (st, ruid) = parse_live_public_json(&payload, 86001).expect("parse live empty tq");
    assert_eq!(ruid, 0);
    assert!(st.tq_head < st.tq_tail, "Empty tq:[] with unacted actors MUST trigger fallback queue!");
    assert_eq!(st.tq_tail - st.tq_head, 2, "Both pending non-root actors must be queued");
    // Init 102 (uid 2) should precede Init 98 (uid 1)
    assert_eq!(st.turn_queue[st.tq_head], 2);
    assert_eq!(st.turn_queue[st.tq_head + 1], 1);
    assert!(LIVE_TQ_FALLBACK_COUNT.load(Ordering::Relaxed) > before, "LIVE_TQ_FALLBACK_COUNT must increment");

    // When all other actors genuinely finished their turn, empty tq:[] must stay empty (no spurious re-queue!)
    let payload_done = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 100, "tq": [], "tiles": [],
        "actors": [
            {"id": 100, "side": 0, "x": 4, "y": 6, "hp": 70, "hpMax": 70, "bArm": 65, "bArmMax": 65, "hArm": 55, "hArmMax": 55, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 5, "init": 105, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 200, "side": 1, "x": 10, "y": 6, "hp": 80, "hpMax": 80, "bArm": 70, "bArmMax": 70, "hArm": 60, "hArmMax": 60, "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 8, "rdef": 5, "init": 102, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1}
        ]
    }).to_string();
    let (st_done, _) = parse_live_public_json(&payload_done, 86002).expect("parse live all done");
    assert_eq!(st_done.tq_head, st_done.tq_tail, "All other actors done -> tq stays empty");
}

#[test]
fn test_g86_slot_ap_fat_parity_all_10_skills() {
    let mut b = generate_procedural_battle(86010, 1, 0, 1);
    let uid = 0usize;
    let ally_uid = 1usize;
    let foe_uid = (0..b.n_actors).find(|&i| b.actors[i].side == 1 && b.actors[i].alive()).unwrap();

    // Place actor 0 and foe adjacent on flat tiles
    let t0 = b.actors[uid].tile;
    let nb_f = b.map.neighbors[t0 as usize].iter().copied().find(|&t| t >= 0 && b.occ_actor[t as usize] < 0).unwrap();
    let old_ft = b.actors[foe_uid].tile;
    if old_ft >= 0 { b.occ_actor[old_ft as usize] = -1; }
    b.actors[foe_uid].tile = nb_f;
    b.occ_actor[nb_f as usize] = foe_uid as i16;

    // Place ally adjacent to uid for cover_ally
    if let Some(nb_a) = b.map.neighbors[t0 as usize].iter().copied().find(|&t| t >= 0 && b.occ_actor[t as usize] < 0) {
        let old_at = b.actors[ally_uid].tile;
        if old_at >= 0 { b.occ_actor[old_at as usize] = -1; }
        b.actors[ally_uid].tile = nb_a;
        b.occ_actor[nb_a as usize] = ally_uid as i16;
    }

    // 1. Default Spearwall must cost exact 30 Fat (NOT legacy 20!)
    let mut b_spw = b.fast_clone(86011);
    b_spw.actors[uid].flags2 &= !FL2_LIVE_SKILLS;
    b_spw.actors[uid].n_skill_slots = 0;
    b_spw.actors[uid].skills |= SK_SPEARWALL;
    b_spw.actors[uid].effects &= !EFF_SPEARWALL;
    b_spw.actors[uid].ap = 9;
    b_spw.actors[uid].fat = 0;
    b_spw.actors[uid].fat_max = 120;
    let (spw_ap, spw_fat) = b_spw.actors[uid].slot_ap_fat(SSID_SPEARWALL, 4, 30);
    assert_eq!((spw_ap, spw_fat), (4, 30));
    let r = execute_candidate_rs(&mut b_spw, uid, &CandidateAction { kind: 35, slot_idx: -1, dest_tile: t0, target_uid: -1, prio_q: 90 }, 0);
    assert_eq!(r, 1);
    assert_eq!(b_spw.actors[uid].fat, 30, "Spearwall default fat deduction must be 30 (matching live game)");
    assert_eq!(b_spw.actors[uid].ap, 5);

    // 2. Live SkillSlot custom overrides across direct skills (Indomitable=3, Adrenaline=4, CoverAlly=18, Spearwall=35, Riposte=43)
    for (kind, ssid, sk_bit, custom_ap, custom_fat, tgt) in [
        (3u8, SSID_INDOMITABLE, SK_INDOMITABLE, 5i16, 19i16, -1i16),
        (4u8, SSID_ADRENALINE, SK_ADRENALINE, 1i16, 15i16, -1i16),
        (18u8, SSID_COVER_ALLY, SK_COVER_ALLY, 4i16, 17i16, ally_uid as i16),
        (35u8, SSID_SPEARWALL, SK_SPEARWALL, 4i16, 23i16, -1i16),
        (43u8, SSID_RIPOSTE, SK_RIPOSTE, 4i16, 21i16, -1i16),
    ] {
        let mut bx = b.fast_clone(86012 + kind as u64);
        bx.actors[uid].flags |= FL_HAS_SHIELD;
        bx.actors[uid].flags2 |= FL2_LIVE_SKILLS;
        bx.actors[uid].skills |= sk_bit;
        bx.actors[uid].effects &= !(EFF_INDOMITABLE | EFF_ADRENALINE | EFF_SPEARWALL | EFF_RIPOSTE);
        bx.actors[uid].disarm_turns = 0;
        bx.actors[uid].ap = 9;
        bx.actors[uid].fat = 0;
        bx.actors[uid].fat_max = 120;
        bx.actors[uid].n_skill_slots = 0;
        bx.actors[uid].push_skill_slot(SkillSlot {
            ssid,
            ap_cost: custom_ap as i8,
            fat_cost: custom_fat as i8,
            min_r: 0,
            max_r: 1,
            dmg_mult_pct: 100,
            ..SkillSlot::default()
        });
        let r_ex = execute_candidate_rs(&mut bx, uid, &CandidateAction { slot_idx: -1, kind, dest_tile: t0, target_uid: tgt, prio_q: 90 }, 0);
        assert_eq!(r_ex, 1, "kind={kind} failed execution");
        assert_eq!(bx.actors[uid].ap, 9 - custom_ap, "kind={kind} AP mismatch");
        assert_eq!(bx.actors[uid].fat, custom_fat, "kind={kind} exact live SkillSlot Fat mismatch");
    }

    // 3. Fire Handgonne (`kind=41`) default slot fat = 4 (NOT legacy 10!)
    let mut b_hg = b.fast_clone(86020);
    b_hg.actors[uid].flags2 &= !FL2_LIVE_SKILLS;
    b_hg.actors[uid].n_skill_slots = 0;
    let (hg_ap, hg_fat) = b_hg.actors[uid].slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
    assert_eq!((hg_ap, hg_fat), (3, 4), "Fire Handgonne default AP/Fat must be (3, 4)");
}

#[test]
fn test_g86_live_telemetry_regressions_03_11_22() {
    // Construct early 7-bro Davkul-style opening scenario (enemies 6 hexes away, pure melee, no ranged)
    let make_scene = |enemy_x: i32, wait_spent: bool| -> (FlatBattleState, usize) {
        let j = json!({
            "w": 20, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
            "rootId": 10, "tq": [11, 20, 21], "tiles": [],
            "actors": [
                {"id": 10, "side": 0, "x": 5, "y": 7, "hp": 65, "hpMax": 65, "bArm": 65, "bArmMax": 65, "hArm": 55, "hArmMax": 55, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 10, "rdef": 5, "init": 105, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "canSW": true, "canSpw": true, "ws": if wait_spent { 1 } else { 0 }},
                {"id": 11, "side": 0, "x": 5, "y": 8, "hp": 65, "hpMax": 65, "bArm": 65, "bArmMax": 65, "hArm": 55, "hArmMax": 55, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 10, "rdef": 5, "init": 100, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "canSW": true},
                {"id": 20, "side": 1, "x": enemy_x, "y": 7, "hp": 75, "hpMax": 75, "bArm": 55, "bArmMax": 55, "hArm": 45, "hArmMax": 45, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 8, "rdef": 5, "init": 95, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1},
                {"id": 21, "side": 1, "x": enemy_x, "y": 8, "hp": 75, "hpMax": 75, "bArm": 55, "bArmMax": 55, "hArm": 45, "hArmMax": 45, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 8, "rdef": 5, "init": 94, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1}
            ]
        }).to_string();
        parse_live_public_json(&j, 86030).expect("parse scene")
    };

    // #03 & #11: At distance 6 (x=11) and distance 5 (x=10), MUST NOT emit `spearwall (kind=35)`!
    for ex in [11, 10] {
        let (st, ruid) = make_scene(ex, false);
        let cands = generate_candidates_rs(&st, ruid, 32);
        assert!(
            !cands.iter().any(|c| c.kind == 35),
            "Regression #03/#11: Spearwall MUST NOT be emitted at dist {}!",
            ex - 5
        );
        // Phase 1 MUST emit WAIT (kind=1)
        assert!(cands.iter().any(|c| c.kind == 1), "Phase 1 must emit WAIT (kind=1)");
        // #22: Pure-melee unengaged MUST NOT emit 0-AP solo `move_engage (kind=46)`!
        assert!(
            !cands.iter().any(|c| c.kind == MOVE_ENGAGE_KIND),
            "Regression #22: Must NOT emit 0-AP unengaged solo move_engage at dist {}!",
            ex - 5
        );
    }

    // At distance 3 (x=8) with unacted melee enemy & adjacent ally, Spearwall IS legally emitted!
    let (st3, ruid3) = make_scene(8, false);
    let cands3 = generate_candidates_rs(&st3, ruid3, 32);
    assert!(cands3.iter().any(|c| c.kind == 35), "Spearwall must be emitted at dist 3 with unacted melee enemy & ally support");

    // Phase 2 (`wait_spent == true`) at distance 5: MUST emit `HOLD_PASS_KIND (57)` and execute cleanly in place!
    let (mut st_p2, ruid_p2) = make_scene(10, true);
    let cands_p2 = generate_candidates_rs(&st_p2, ruid_p2, 32);
    let hp_cand = cands_p2.iter().find(|c| c.kind == HOLD_PASS_KIND).copied();
    assert!(hp_cand.is_some(), "Phase 2 unengaged must emit HOLD_PASS_KIND (57)");
    let orig_tile = st_p2.actors[ruid_p2].tile;
    let res_hp = execute_candidate_rs(&mut st_p2, ruid_p2, &hp_cand.unwrap(), 0);
    assert_eq!(res_hp, 0);
    assert_eq!(st_p2.actors[ruid_p2].tile, orig_tile);
    assert_eq!(st_p2.actors[ruid_p2].ap, 0);
    assert_eq!(st_p2.actors[ruid_p2].is_turn_done, 1);
}

#[test]
fn test_g86_tier7_summon_mastery_upgrade() {
    let mut b_t4 = generate_procedural_battle(86040, 1, 0, 1);
    let uid = 0usize;
    let free_t = b_t4.map.neighbors[b_t4.actors[uid].tile as usize]
        .iter()
        .copied()
        .find(|&t| t >= 0 && b_t4.occ_actor[t as usize] < 0)
        .unwrap();
    b_t4.actors[uid].skills |= SK_SUMMON_SKEL;
    b_t4.actors[uid].perks2 &= !PERK2_BGP_SUMMON_MASTERY;
    b_t4.actors[uid].ap = 9;
    b_t4.skel_free = 1;

    let mut b_t7 = b_t4.fast_clone(86040);
    b_t7.actors[uid].perks2 |= PERK2_BGP_SUMMON_MASTERY;

    let n_before = b_t4.n_actors;
    let c = CandidateAction { kind: 24, slot_idx: -1, dest_tile: free_t, target_uid: -1, prio_q: 95 };
    assert_eq!(execute_candidate_rs(&mut b_t4, uid, &c, 0), 1);
    assert_eq!(execute_candidate_rs(&mut b_t7, uid, &c, 0), 1);
    assert_eq!(b_t4.n_actors, n_before + 1);
    assert_eq!(b_t7.n_actors, n_before + 1);
    let s4 = &b_t4.actors[n_before];
    let s7 = &b_t7.actors[n_before];
    assert_eq!((s4.hp_max, s4.body_arm_max), (55, 100));
    assert_eq!((s7.hp_max, s7.body_arm_max), (70, 155));
    assert!(s7.msk > s4.msk && s7.dmg_max > s4.dmg_max);
}

#[test]
fn test_g86_eb_gate_and_fast_screen_safety_valves() {
    let _ebc_guard = crate::enemy_bc::lock_ebc_for_test();
    // 1. Fast-Screen safety valves
    let probs_clear = [0.82f32, 0.08, 0.05, 0.05];
    assert!(check_fast_screen_eligible(&probs_clear, 0.20, 0, 0.90, 0, false, false, false, 0.85, 0.72, 0.18, 0.94));
    // Must NOT skip via 1-ply prior when engaged in melee ZoC (`adj_foes == 1`), unless `locked_win` (`v_pre >= v_win`)!
    assert!(!check_fast_screen_eligible(&probs_clear, 0.20, 0, 0.90, 1, false, false, false, 0.85, 0.72, 0.18, 0.94));
    assert!(check_fast_screen_eligible(&probs_clear, 0.96, 0, 0.90, 1, false, false, false, 0.85, 0.72, 0.18, 0.94));
    // Must NOT skip if low HP (< 0.55)
    assert!(!check_fast_screen_eligible(&probs_clear, 0.20, 0, 0.50, 0, false, false, false, 0.85, 0.72, 0.18, 0.94));
    // Must NOT skip if >= 2 ZoC
    assert!(!check_fast_screen_eligible(&probs_clear, 0.20, 0, 0.90, 2, false, false, false, 0.85, 0.72, 0.18, 0.94));
    // Must NOT skip if Pale Mentor
    assert!(!check_fast_screen_eligible(&probs_clear, 0.20, 0, 0.90, 0, false, true, false, 0.85, 0.72, 0.18, 0.94));
    // Must NOT skip if Bannerman morale emergency
    assert!(!check_fast_screen_eligible(&probs_clear, 0.20, 0, 0.90, 0, false, false, true, 0.85, 0.72, 0.18, 0.94));
    // Must NOT skip if cand[0] is irreversible spearwall(35) or move_engage(46)
    assert!(!check_fast_screen_eligible(&probs_clear, 0.20, 35, 0.90, 0, false, false, false, 0.85, 0.72, 0.18, 0.94));
    assert!(!check_fast_screen_eligible(&probs_clear, 0.20, 46, 0.90, 0, false, false, false, 0.85, 0.72, 0.18, 0.94));
    // Locked win (`v_pre >= 0.94`) skips ONLY if all allies healthy (`>= 0.45`)
    let probs_split = [0.40f32, 0.35, 0.25];
    assert!(check_fast_screen_eligible(&probs_split, 0.96, 0, 0.85, 0, false, false, false, 0.60, 0.72, 0.18, 0.94));
    assert!(!check_fast_screen_eligible(&probs_split, 0.96, 0, 0.85, 0, false, false, false, 0.35, 0.72, 0.18, 0.94));

    // 2. Pure-Q_sym Empirical-Bayes gate
    let diffs = [0.0, 3.2, 1.0, 4.5];
    let ses = [0.0, 1.1, 2.0, 1.2];
    let vis = [120u32, 60, 30, 50];
    let kinds = [0u8, 53, 1, 5]; // arm 3 is Shieldwall(5), arm 1 is primary attack(53)
    // Without adjacent Unhold -> picks arm 3 (+4.5)
    let (idx_no_u, score_no_u) = select_eb_contender(&diffs, &ses, &vis, &kinds, false, 0.75, 0.35, 0.50);
    assert_eq!(idx_no_u, 3);
    assert!(score_no_u > 1.5);
    // With adjacent Unhold -> surgical guard blocks Shieldwall (4.5 - 1.5*1.2 = 2.7 <= 6.0), falls cleanly to arm 1 (+3.2)!
    let (idx_u, _) = select_eb_contender(&diffs, &ses, &vis, &kinds, true, 0.75, 0.35, 0.50);
    assert_eq!(idx_u, 1, "Adjacent Unhold guard must block weak Shieldwall and pick clean attack arm 1");
    // Pure noise (`d=0.6, se=1.5`) -> stays on Plan A (idx 0)
    let (idx_noise, _) = select_eb_contender(&[0.0, 0.6, 0.4], &[0.0, 1.5, 1.2], &[100, 40, 40], &[0, 53, 1], false, 0.75, 0.35, 0.50);
    assert_eq!(idx_noise, 0, "Noisy contenders must not beat Plan A");
}

#[test]
#[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
fn test_g86_eval_battles_batch_1_vs_4_worker_parity() {
    let _ebc_guard = crate::enemy_bc::lock_ebc_for_test();
    let dev_path = std::path::Path::new("..")
        .join("headless_bb")
        .join("data")
        .join("snapshots_dev_gen86.json");
    if !dev_path.exists() {
        return;
    }
    let txt = std::fs::read_to_string(&dev_path).expect("read dev_gen86");
    let v: serde_json::Value = serde_json::from_str(&txt).expect("parse dev_gen86");
    let snaps = v["snapshots"].as_object().expect("snapshots obj");
    let mut keys: Vec<&String> = snaps.keys().collect();
    keys.sort();
    let snap_jsons: Vec<String> = keys.iter().take(4).map(|k| snaps[*k].to_string()).collect();
    let seeds: Vec<u64> = vec![86101, 86102, 86103, 86104];
    let cfg = BattleEvalConfig {
        arm: "planb".to_string(),
        rust_budget_ms: 80,
        max_sims: 64,
        n_beliefs: 4,
        enemy_regime: "aggro".to_string(),
        max_rounds: 32,
        enable_fast_screen: false,
        gate_mode: "eb".to_string(),
        ..Default::default()
    };
    let r1 = eval_battles_batch_rs(&snap_jsons, &seeds, &cfg, 1).expect("1-worker batch");
    let r4 = eval_battles_batch_rs(&snap_jsons, &seeds, &cfg, 4).expect("4-worker batch");
    assert_eq!(r1.len(), 4);
    assert_eq!(r4.len(), 4);
    for i in 0..4 {
        assert_eq!(r1[i].won, r4[i].won, "battle[{i}] won mismatch between 1 and 4 workers");
        assert_eq!(r1[i].rounds, r4[i].rounds, "battle[{i}] rounds mismatch");
        assert_eq!(r1[i].nodes, r4[i].nodes, "battle[{i}] nodes mismatch");
        assert_eq!(r1[i].overrides, r4[i].overrides, "battle[{i}] overrides mismatch");
        assert!((r1[i].core_dead - r4[i].core_dead).abs() < 1e-9, "battle[{i}] core_dead mismatch");
    }
}

#[test]
#[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
fn test_g86_head_to_head_mirror_roundtrip() {
    let _ebc_guard = crate::enemy_bc::lock_ebc_for_test();
    let dev_path = std::path::Path::new("..")
        .join("headless_bb")
        .join("data")
        .join("snapshots_dev_gen86.json");
    if !dev_path.exists() {
        return;
    }
    let txt = std::fs::read_to_string(&dev_path).expect("read dev_gen86");
    let v: serde_json::Value = serde_json::from_str(&txt).expect("parse dev_gen86");
    let snaps = v["snapshots"].as_object().expect("snapshots obj");
    let mut keys: Vec<&String> = snaps.keys().collect();
    keys.sort();
    let mut snap = snaps[keys[0]].clone();
    // Build a true symmetric mirror snapshot from side-0 roster across horizontal map center
    let w = snap["map"]["w"].as_i64().unwrap_or(28);
    let mut mirrored_actors: Vec<serde_json::Value> = Vec::new();
    let mut next_id = 1000i64;
    if let Some(arr) = snap["actors"].as_array() {
        for a in arr {
            let s = a.get("side");
            let is_p = s == Some(&serde_json::json!(0)) || s == Some(&serde_json::json!("P"));
            if is_p {
                mirrored_actors.push(a.clone());
                let mut e = a.clone();
                e["side"] = if s == Some(&serde_json::json!("P")) { serde_json::json!("E") } else { serde_json::json!(1) };
                e["id"] = serde_json::json!(next_id);
                next_id += 1;
                if let Some(ax) = a.get("x").and_then(|v| v.as_i64()) {
                    e["x"] = serde_json::json!((w - 1 - ax).clamp(0, w - 1));
                }
                mirrored_actors.push(e);
            }
        }
    }
    snap["actors"] = serde_json::Value::Array(mirrored_actors);
    snap["is_mirror"] = serde_json::json!(true);
    let snap_str = snap.to_string();

    let cfg_eb = BattleEvalConfig {
        arm: "planb".to_string(),
        rust_budget_ms: 40,
        max_sims: 32,
        n_beliefs: 4,
        max_rounds: 32,
        gate_mode: "eb".to_string(),
        enable_fast_screen: false,
        ..Default::default()
    };
    let cfg_leg = BattleEvalConfig {
        arm: "planb".to_string(),
        rust_budget_ms: 40,
        max_sims: 32,
        n_beliefs: 4,
        max_rounds: 32,
        gate_mode: "legacy_margin".to_string(),
        enable_fast_screen: false,
        ..Default::default()
    };
    let r_home = run_head_to_head_mirror_rs(&snap_str, 86401, &cfg_eb, &cfg_leg, true).expect("mirror home");
    let r_away = run_head_to_head_mirror_rs(&snap_str, 86401, &cfg_eb, &cfg_leg, false).expect("mirror away");
    assert_eq!(crate::ort_eval::active_afterstate_slot(), 0, "Slot must always reset to 0 after mirror");
    assert_eq!(r_home.nat_win + r_home.nat_loss + r_home.draw + r_home.timed_out, 1);
    assert_eq!(r_away.nat_win + r_away.nat_loss + r_away.draw + r_away.timed_out, 1);
    assert!(r_home.nodes > 0 && r_away.nodes > 0, "Both Home ({}) and Away ({}) must trigger Plan B nodes", r_home.nodes, r_away.nodes);
}

#[test]
fn test_g86_hotfix_davkul_high_ground_line_lock() {
    // Exact Round-4 Davkul telemetry geometry (`telemetry_rs_1796956857_70868.jsonl` F#15/F#16):
    // 2 brothers holding `x=8` Level=1 ridge, 5 flat brothers at `x=10..13`, 3 pure-melee cultists at `x=17..19`.
    let make_payload = |root_id: i64| -> String {
        json!({
            "w": 28, "h": 28, "round": 4, "night": false, "oath": 0, "g82Living": true,
            "rootId": root_id,
            "tq": [153035, 152685, 153053, 153041, 152683, 152684, 154904, 154905, 154906],
            "tiles": [
                [6, 12, 1, 0, 0, 0, 0], [6, 14, 1, 0, 0, 0, 1], [6, 15, 1, 0, 0, 0, 0], [6, 16, 1, 0, 0, 0, 0],
                [7, 13, 1, 0, 0, 0, 0], [7, 14, 1, 0, 0, 0, 0], [7, 15, 1, 0, 0, 0, 0], [7, 16, 1, 0, 0, 0, 1],
                [8, 12, 1, 0, 0, 0, 0], [8, 13, 1, 0, 0, 0, 0], [8, 14, 1, 0, 0, 0, 0], [8, 15, 1, 0, 0, 0, 0]
            ],
            "actors": [
                {"id": 152685, "side": 0, "x": 8,  "y": 14, "hp": 64, "hpMax": 64, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 5, "rdef": 0, "init": 100, "dMin": 30, "dMax": 50, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "turnDone": 0},
                {"id": 153035, "side": 0, "x": 8,  "y": 15, "hp": 50, "hpMax": 50, "bArm": 5,  "bArmMax": 5,  "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 95,  "dMin": 15, "dMax": 25, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 153141, "side": 0, "x": 10, "y": 17, "hp": 60, "hpMax": 60, "bArm": 10, "bArmMax": 10, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 103, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 153053, "side": 0, "x": 11, "y": 17, "hp": 56, "hpMax": 56, "bArm": 10, "bArmMax": 10, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 98,  "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 153041, "side": 0, "x": 11, "y": 14, "hp": 60, "hpMax": 60, "bArm": 10, "bArmMax": 10, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 97,  "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 152683, "side": 0, "x": 10, "y": 15, "hp": 64, "hpMax": 64, "bArm": 20, "bArmMax": 20, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 50, "rsk": 30, "mdef": 5, "rdef": 0, "init": 85,  "dMin": 20, "dMax": 30, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "isChief": true, "turnDone": 0},
                {"id": 152684, "side": 0, "x": 13, "y": 16, "hp": 66, "hpMax": 66, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 15, "rdef": 10, "init": 80, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
                {"id": 154904, "side": 1, "x": 19, "y": 17, "hp": 70, "hpMax": 70, "bArm": 45, "bArmMax": 45, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 82,  "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 154905, "side": 1, "x": 18, "y": 17, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 84,  "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 154906, "side": 1, "x": 17, "y": 17, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 85,  "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
            ]
        }).to_string()
    };

    // 1. Elevated brother 153035@(8,15,L1) MUST hold/wait on high ground (zero descent onto Level=0!)
    let (mut st_elev, uid_elev) = parse_live_public_json(&make_payload(153035), 86101).expect("parse elev");
    let tile_before = st_elev.actors[uid_elev].tile;
    let res_elev = step_actor_regime(&mut st_elev, uid_elev, REGIME_DEFAULT);
    assert!(res_elev == 0 || res_elev == 2, "Elevated brother must Hold/Wait, got step result {}", res_elev);
    assert_eq!(st_elev.actors[uid_elev].tile, tile_before, "Elevated brother must stay on Level=1 tile");
    assert_eq!(st_elev.map.levels[st_elev.actors[uid_elev].tile as usize], 1);

    // 2. Flat-ground brother 153053@(11,17,L0) must NOT advance forward (`x > 11`) or generate flat `MOVE_ENGAGE_KIND`
    let (mut st_flat, uid_flat) = parse_live_public_json(&make_payload(153053), 86102).expect("parse flat");
    let cands_flat = generate_candidates_rs(&st_flat, uid_flat, 12);
    for c in &cands_flat {
        if c.kind == MOVE_ENGAGE_KIND {
            assert!(
                st_flat.map.levels[c.dest_tile as usize] >= 1,
                "High-Ground Line Lock forbids non-lethal flat MOVE_ENGAGE_KIND (dest_tile={})",
                c.dest_tile
            );
        }
    }
    let _res_flat = step_actor_regime(&mut st_flat, uid_flat, REGIME_DEFAULT);
    let end_x = st_flat.map.pos_x[st_flat.actors[uid_flat].tile as usize];
    assert!(end_x <= 11, "Flat brother 153053 must not charge forward off ridge (ended at x={})", end_x);

    // 3. Gen 86.2 All-Elevated Ridge Lock: when 100% of allies stand on Level=1 above Level=0 enemies,
    // `min_ally_lvl` MUST stay 0 (using foe elevation), so every brother keeps holding Level=1 with zero descent!
    let all_elev_payload = json!({
        "w": 24, "h": 24, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 153141,
        "tq": [152685, 153035, 152683, 154904, 154905],
        "tiles": [
            [7, 14, 1, 0, 0, 0, 0], [8, 13, 1, 0, 0, 0, 0],
            [8, 14, 1, 0, 0, 0, 0], [8, 15, 1, 0, 0, 0, 0]
        ],
        "actors": [
            {"id": 153141, "side": 0, "x": 8,  "y": 15, "hp": 60, "hpMax": 60, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 0, "init": 103, "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 152685, "side": 0, "x": 8,  "y": 13, "hp": 64, "hpMax": 64, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 0, "init": 100, "dMin": 30, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 153035, "side": 0, "x": 8,  "y": 14, "hp": 60, "hpMax": 60, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 0, "init": 98,  "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 152683, "side": 0, "x": 7,  "y": 14, "hp": 64, "hpMax": 64, "bArm": 20, "bArmMax": 20, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 50, "rsk": 30, "mdef": 5,  "rdef": 0, "init": 90,  "dMin": 20, "dMax": 30, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "isChief": true, "turnDone": 0},
            {"id": 154904, "side": 1, "x": 11, "y": 15, "hp": 70, "hpMax": 70, "bArm": 45, "bArmMax": 45, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0, "init": 82,  "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 154905, "side": 1, "x": 12, "y": 15, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0, "init": 84,  "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (mut st_all, uid_all) = parse_live_public_json(&all_elev_payload, 86203).expect("parse all_elev");
    let tile_all_before = st_all.actors[uid_all].tile;
    let cands_all = generate_candidates_rs(&st_all, uid_all, 32);
    for c in &cands_all {
        if matches!(c.kind, 16 | MOVE_ENGAGE_KIND | STEP_AND_ATTACK_KIND) {
            assert!(
                st_all.map.levels[c.dest_tile as usize] >= 1,
                "All-elevated ridge lock MUST forbid Level=0 descent via kind={} (dest_tile={})",
                c.kind, c.dest_tile
            );
        }
    }
    let res_all = step_actor_regime(&mut st_all, uid_all, REGIME_DEFAULT);
    assert!(res_all == 0 || res_all == 2, "All-elevated brother must Hold/Wait on Level=1, got {}", res_all);
    assert_eq!(st_all.actors[uid_all].tile, tile_all_before, "All-elevated brother must remain on Level=1 ridge");
}

#[test]
fn test_g86_hotfix_mentor_never_leads_off_high_ground() {
    // High-ground defense scenario (Round 3): 2 allies on Level=1 ridge (x=8), Mentor (isChief, 2-tile pale_staff) at (10,15,L0),
    // and healthy pure-melee cultists approaching at x=11..13 (within 2-3 hex step_and_attack / move_flank reach!).
    let make_scene = |root_id: i64| -> String {
        json!({
            "w": 24, "h": 24, "round": 3, "night": false, "oath": 0, "g82Living": true,
            "rootId": root_id,
            "tq": [152685, 153035, 152683, 154904, 154905, 154906],
            "tiles": [
                [7, 14, 1, 0, 0, 0, 0], [7, 15, 1, 0, 0, 0, 0],
                [8, 14, 1, 0, 0, 0, 0], [8, 15, 1, 0, 0, 0, 0]
            ],
            "corpses": [[11, 15, 70, 35, 0, 0, 0, 30, 35, 30, 35, 1, 1]],
            "actors": [
                {"id": 152685, "side": 0, "x": 8,  "y": 14, "hp": 64, "hpMax": 64, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 0, "init": 100, "dMin": 30, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 153035, "side": 0, "x": 8,  "y": 15, "hp": 60, "hpMax": 60, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 0, "init": 98,  "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 152683, "side": 0, "x": 9,  "y": 15, "hp": 64, "hpMax": 64, "bArm": 20, "bArmMax": 20, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 50, "rsk": 30, "mdef": 5,  "rdef": 0, "init": 90,  "dMin": 20, "dMax": 30, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "isChief": true, "turnDone": 0},
                {"id": 154904, "side": 1, "x": 11, "y": 14, "hp": 70, "hpMax": 70, "bArm": 45, "bArmMax": 45, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0, "init": 82,  "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 154905, "side": 1, "x": 12, "y": 15, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0, "init": 84,  "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 154906, "side": 1, "x": 13, "y": 15, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0, "init": 85,  "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
            ]
        }).to_string()
    };

    // 1. Pale Mentor (`152683`, `is_chief`) MUST NEVER generate melee offensive rush candidates (16, 46, 54, 56)
    let (st_m, uid_m) = parse_live_public_json(&make_scene(152683), 86201).expect("parse mentor");
    let cands_m = generate_candidates_rs(&st_m, uid_m, 32);
    for c in &cands_m {
        assert!(
            !matches!(c.kind, 16 | MOVE_ENGAGE_KIND | STEP_AND_ATTACK_KIND | MOVE_OCCUPY_CORPSE_KIND),
            "Mentor (is_chief) MUST NOT emit melee rush candidate kind={} (dest_tile={})",
            c.kind, c.dest_tile
        );
    }

    // 2. Elevated brother (`152685`, Level=1) MUST NOT emit downhill `STEP_AND_ATTACK_KIND (54)` onto flat ground against healthy enemies!
    let (st_e, uid_e) = parse_live_public_json(&make_scene(152685), 86202).expect("parse elev");
    let cands_e = generate_candidates_rs(&st_e, uid_e, 32);
    for c in &cands_e {
        if c.kind == STEP_AND_ATTACK_KIND || c.kind == 16 || c.kind == MOVE_ENGAGE_KIND {
            assert!(
                st_e.map.levels[c.dest_tile as usize] >= 1,
                "High-ground brother MUST NOT descend to Level=0 via kind={} (dest_tile={})",
                c.kind, c.dest_tile
            );
        }
    }
}

#[test]
fn test_g86_hotfix_mentor_follows_advancing_squad() {
    // Exact Round-5 Davkul telemetry geometry (`telemetry_rs_1796962942_41200.jsonl` F#23):
    // 4 melee brothers already marched east to x=12..13 (Level=0), 2 slower brothers still at (7,13)/(7,14,L1),
    // Mentor 152683 (isChief) at (7,15,L1), cultists at (20,15)/(20,16).
    let payload = json!({
        "w": 24, "h": 24, "round": 5, "night": false, "oath": 0, "g82Living": true,
        "rootId": 152683,
        "tq": [152684, 152685, 154897, 154899],
        "tiles": [
            [7, 13, 1, 0, 0, 0, 0], [7, 14, 1, 0, 0, 0, 0], [7, 15, 1, 0, 0, 0, 0],
            [8, 13, 1, 0, 0, 0, 0], [8, 14, 1, 0, 0, 0, 0], [8, 15, 1, 0, 0, 0, 0]
        ],
        "actors": [
            {"id": 152683, "side": 0, "x": 7,  "y": 15, "hp": 64, "hpMax": 64, "bArm": 20, "bArmMax": 20, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 50, "rsk": 30, "mdef": 5,  "rdef": 0, "init": 85,  "dMin": 20, "dMax": 30, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "isChief": true, "turnDone": 0},
            {"id": 152684, "side": 0, "x": 7,  "y": 13, "hp": 66, "hpMax": 66, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 15, "rdef": 10, "init": 80, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 152685, "side": 0, "x": 7,  "y": 14, "hp": 64, "hpMax": 64, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 5,  "rdef": 0,  "init": 82, "dMin": 30, "dMax": 50, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "turnDone": 0},
            {"id": 153035, "side": 0, "x": 12, "y": 14, "hp": 50, "hpMax": 50, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0,  "init": 95, "dMin": 20, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 153041, "side": 0, "x": 12, "y": 13, "hp": 60, "hpMax": 60, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0,  "init": 97, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 153053, "side": 0, "x": 13, "y": 13, "hp": 56, "hpMax": 56, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0,  "init": 98, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 153141, "side": 0, "x": 12, "y": 16, "hp": 60, "hpMax": 60, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0,  "init": 103,"dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 154897, "side": 1, "x": 20, "y": 15, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0,  "init": 84, "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 154899, "side": 1, "x": 20, "y": 16, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5,  "rdef": 0,  "init": 82, "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();

    let (mut st, ruid) = parse_live_public_json(&payload, 86301).expect("parse r5 mentor follow");
    // 1. generate_candidates_rs MUST emit a `move_cover (kind=15)` follow tile advancing to x in 9..12 (behind melee line!)
    let cands = generate_candidates_rs(&st, ruid, 32);
    let has_follow_cand = cands.iter().any(|c| {
        if c.kind != 15 { return false; }
        let cx = st.map.pos_x[c.dest_tile as usize];
        cx >= 9 && cx < 12
    });
    assert!(has_follow_cand, "Mentor must emit kind=15 follow candidate into x=9..11 behind advancing melee pack (cands={:?})", cands);

    // 2. step_actor_regime MUST move Mentor east off the abandoned hill (x >= 9) while staying behind melee frontline (x < 12)
    let res = step_actor_regime(&mut st, ruid, REGIME_DEFAULT);
    assert_eq!(res, 1, "Mentor must actively follow advancing melee pack (got res={})", res);
    let end_x = st.map.pos_x[st.actors[ruid].tile as usize];
    assert!(end_x >= 9 && end_x < 12, "Mentor must follow into x=9..11 pocket behind melee pack (ended at x={})", end_x);
}
