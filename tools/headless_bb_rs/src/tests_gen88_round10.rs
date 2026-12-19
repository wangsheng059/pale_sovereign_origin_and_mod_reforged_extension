//! Gen 88 Round 10 (#112-#120) & Part 1 (Backline Ranged Row-2 Shoulder-Shoot + Mentor Reachability)
//! targeted regression tests and real live-capture replay verification.

use crate::combat::*;
use crate::hex::compute_reachable;
use crate::policy::*;
use crate::state::*;
use serde_json::{json, Value};
use std::path::PathBuf;

const RECOVER_KIND: u8 = 2;
const THROW_NET_KIND: u8 = 6;
const DISARM_KIND: u8 = 7;
const MOVE_COVER_KIND: u8 = 15;
const MENTOR_RAISE_KIND: u8 = 25;
const MENTOR_POSSESS_KIND: u8 = 30;
const MENTOR_FLESH_REFORGE_KIND: u8 = 31;

fn tile_at(b: &FlatBattleState, x: i32, y: i32) -> i16 {
    for t in 0..b.map.n_tiles {
        if b.map.pos_x[t] as i32 == x && b.map.pos_y[t] as i32 == y {
            return t as i16;
        }
    }
    panic!("tile ({x},{y}) not found in map (n_tiles={})", b.map.n_tiles);
}

fn r10_actor(id: i32, side: i32, x: i32, y: i32) -> Value {
    json!({
        "id": id,
        "side": side,
        "fac": side + 1,
        "x": x,
        "y": y,
        "hp": 100,
        "hpMax": 100,
        "bArm": 100,
        "bArmMax": 100,
        "hArm": 100,
        "hArmMax": 100,
        "fat": 0,
        "fatMax": 120,
        "fatRec": 15,
        "ap": 9,
        "apMax": 9,
        "msk": 80,
        "rsk": 80,
        "mdef": 15,
        "rdef": 10,
        "init": 90,
        "brav": 65,
        "dMin": 40,
        "dMax": 55,
        "mor": 3,
        "pAp": 4,
        "pMaxR": 1,
        "turnDone": 0
    })
}

fn r10_payload(actors: Vec<Value>, tiles: Vec<Value>, corpses: Vec<Value>, round: i32) -> String {
    let tq: Vec<Value> = actors.iter().map(|a| a["id"].clone()).collect();
    let root_id = actors[0]["id"].clone();
    json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 20,
        "h": 20,
        "round": round,
        "night": false,
        "oath": 0,
        "rootId": root_id,
        "tiles": tiles,
        "corpses": corpses,
        "tq": tq,
        "actors": actors
    })
    .to_string()
}

fn claude_project_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../claude_project")
}

fn load_diff_req_seq(rel_path: &str, req_seq: i64) -> Option<Value> {
    let p = claude_project_dir().join(rel_path);
    let txt = std::fs::read_to_string(&p).ok()?;
    for line in txt.lines() {
        let v: Value = serde_json::from_str(line).ok()?;
        if v.get("req_seq").and_then(|x| x.as_i64()) == Some(req_seq) {
            return Some(v);
        }
    }
    None
}

fn read_micro_rollout_family(perks_root: &std::path::Path) -> String {
    let dir = perks_root.join("mod_bg_unique_perks/autopilot");
    let mut out = std::fs::read_to_string(dir.join("micro_rollout.nut"))
        .expect("read micro_rollout.nut");
    for sibling in [
        "planb_templates_and_probe.nut",
        "planb_actor_serializer.nut",
        "planb_perks_serializer.nut",
        "planb_board_serializer.nut",
        "planb_gate_and_legal.nut",
        "planb_client_and_hud.nut",
    ] {
        if let Ok(s) = std::fs::read_to_string(dir.join(sibling)) {
            out.push('\n');
            out.push_str(&s);
        }
    }
    out
}

fn read_frontline_family(perks_root: &std::path::Path) -> String {
    let mut out =
        std::fs::read_to_string(perks_root.join("scripts/ai/bgp_autopilot_frontline.nut"))
            .expect("read bgp_autopilot_frontline.nut");
    let dir = perks_root.join("mod_bg_unique_perks/autopilot");
    for sibling in [
        "frontline_planb_atomic_eval.nut",
        "frontline_opening_and_rescue_eval.nut",
        "frontline_stances_and_move_eval.nut",
        "frontline_exec_modes.nut",
    ] {
        if let Ok(s) = std::fs::read_to_string(dir.join(sibling)) {
            out.push('\n');
            out.push_str(&s);
        }
    }
    out
}

// =============================================================================
// #112: Step-and-Attack Skill Usability Guard + Client Split Telemetry Contract
// =============================================================================
#[test]
fn test_r10_112_step_and_attack_live_slot_usability_and_replay() {
    // 1. Synthetic: archer with usable=0 (`flags = 5`) on quick_shot must NOT generate STEP_AND_ATTACK_KIND,
    //    and direct execution must return 0 without moving or consuming AP.
    let mut arch = r10_actor(100, 0, 5, 6);
    arch["isRng"] = json!(true);
    arch["isBow"] = json!(true);
    arch["ammo"] = json!(10);
    arch["pAp"] = json!(4);
    arch["pMaxR"] = json!(6);
    arch["skSlots"] = json!([
        ["actives.quick_shot", 4, 11, 1, 6, 0, 5, 100, 0, 100, 137]
    ]);
    arch["skWep"] = json!([32 | 16]); // split present, usable=0, affordable=1
    let mut foe = r10_actor(200, 1, 12, 6);
    foe["hp"] = json!(60);
    let data = r10_payload(vec![arch.clone(), foe.clone()], vec![], vec![], 3);
    let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(&data, 10112).unwrap();
    let cands = generate_candidates_unpruned_rs(&st, ruid);
    assert!(
        !cands.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND),
        "#112: unusable quick_shot (flags=5) must produce zero step_and_attack candidates"
    );
    let dest = tile_at(&st, 6, 6);
    let orig_tile = st.actors[ruid].tile;
    let orig_ap = st.actors[ruid].ap;
    let forced = CandidateAction {
        kind: STEP_AND_ATTACK_KIND,
        slot_idx: 0,
        dest_tile: dest,
        target_uid: 1,
        prio_q: 90,
    };
    assert_eq!(
        execute_candidate_rs(&mut st, ruid, &forced, 0),
        0,
        "#112: direct step_and_attack execution on unusable slot must fail without move masking"
    );
    assert_eq!(st.actors[ruid].tile, orig_tile);
    assert_eq!(st.actors[ruid].ap, orig_ap);

    // Flipping flags 5 -> 13 (usable=1) restores legal step_and_attack.
    arch["skSlots"] = json!([
        ["actives.quick_shot", 4, 11, 1, 6, 0, 13, 100, 0, 100, 137]
    ]);
    arch["skWep"] = json!([32 | 8 | 16]);
    let data_ok = r10_payload(vec![arch, foe], vec![], vec![], 3);
    let (mut st_ok, ruid_ok, _) = parse_live_public_json_with_skill_maps(&data_ok, 10113).unwrap();
    let cands_ok = generate_candidates_unpruned_rs(&st_ok, ruid_ok);
    let sa = cands_ok
        .iter()
        .find(|c| c.kind == STEP_AND_ATTACK_KIND && c.target_uid == 1)
        .copied()
        .expect("#112: usable quick_shot (flags=13) must generate step_and_attack");
    assert_eq!(execute_candidate_rs(&mut st_ok, ruid_ok, &sa, 0), 1);
    assert!(st_ok.actors[ruid_ok].ap <= 3, "step + quick_shot must deduct move+attack AP");

    // 2. Real capture replay: P3_PAL_02 req 109 (req_seq=105) & req 110 (req_seq=106).
    for seq in [105i64, 106i64] {
        if let Some(rec) = load_diff_req_seq("g885/live_ab/P3_PAL_02/diff.jsonl", seq) {
            let live_str = rec["live"].to_string();
            let (st_r, ruid_r, _) = parse_live_public_json_with_skill_maps(&live_str, 10114).unwrap();
            let cands_r = generate_candidates_unpruned_rs(&st_r, ruid_r);
            let bad_sa: Vec<_> = cands_r
                .iter()
                .filter(|c| c.kind == STEP_AND_ATTACK_KIND)
                .collect();
            assert!(
                bad_sa.is_empty(),
                "#112 replay P3_PAL_02 req_seq={seq}: expected 0 invalid step_and_attack candidates, got {:?}",
                bad_sa
            );
            // Control check: flipping quick_shot flag 5 -> 13 reproduces legal step_and_attack!
            let mut live_mut = rec["live"].clone();
            if let Some(acts) = live_mut["actors"].as_array_mut() {
                for a in acts.iter_mut() {
                    if a["id"].as_i64() == Some(141677) {
                        if let Some(sls) = a["skSlots"].as_array_mut() {
                            for sl in sls.iter_mut() {
                                if sl[0].as_str() == Some("actives.quick_shot") {
                                    sl[6] = json!(13);
                                }
                            }
                        }
                    }
                }
            }
            let (st_c, ruid_c, _) =
                parse_live_public_json_with_skill_maps(&live_mut.to_string(), 10115).unwrap();
            let cands_c = generate_candidates_unpruned_rs(&st_c, ruid_c);
            assert!(
                cands_c.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND),
                "#112 control P3_PAL_02 req_seq={seq}: usable quick_shot (13) must generate step_and_attack"
            );
        }
    }

    // 3. Full 19-group capture sweep for #112: EVERY live request across g885/live_ab (6 groups) and
    //    g88_fixed_time (13 groups) where root primary slot has `SSLOT_FL_LIVE_CHECKED` & `usable == 0`
    //    must generate ZERO `STEP_AND_ATTACK_KIND` candidates!
    let mut swept_112 = 0usize;
    let mut bad_112 = 0usize;
    for dir_rel in ["g885/live_ab", "g88_fixed_time/phase2/captures", "g88_fixed_time/phase3/live_ab"] {
        let base_d = claude_project_dir().join(dir_rel);
        if let Ok(entries) = std::fs::read_dir(&base_d) {
            for ent in entries.flatten() {
                let dp = ent.path().join("diff.jsonl");
                if let Ok(txt) = std::fs::read_to_string(&dp) {
                    for line in txt.lines() {
                        if let Ok(v) = serde_json::from_str::<Value>(line) {
                            if let Some(live) = v.get("live") {
                                if let Ok((st_s, ruid_s, _)) = parse_live_public_json_with_skill_maps(&live.to_string(), 10119) {
                                    swept_112 += 1;
                                    let ra = &st_s.actors[ruid_s];
                                    if let Some(psi) = ra.primary_attack_slot_idx() {
                                        if ra.is_live_slot_idx_root_unusable(psi) {
                                            let cands_s = generate_candidates_unpruned_rs(&st_s, ruid_s);
                                            bad_112 += cands_s.iter().filter(|c| c.kind == STEP_AND_ATTACK_KIND).count();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    assert_eq!(bad_112, 0, "#112 full sweep across {swept_112} captures must yield 0 invalid step_and_attack candidates");

    // 4. Client Squirrel split telemetry contract check.
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../rules/perks");
    let frontline = read_frontline_family(&root);
    let micro = read_micro_rollout_family(&root);
    assert!(frontline.contains("step_attack_skill_unusable:"));
    assert!(frontline.contains("[found="));
    assert!(micro.contains("swMeta = swMeta | 32"));
}

// =============================================================================
// #120: Pathfinder Elevation Fatigue Cost (`lvlFat`, uphill/downhill/boundary/exempt)
// =============================================================================
#[test]
fn test_r10_120_pathfinder_elevation_fatigue_and_replay() {
    // 1. Synthetic: Pathfinder with mvC=[2,2,2,3,3,7], lvlFat=4
    //    Tile (5,6) lvl 0 -> (6,6) lvl 1 (uphill): 2 AP, +6 Fat
    //    Tile (6,6) lvl 1 -> (5,6) lvl 0 (downhill): 2 AP, +6 Fat
    //    Tile (5,6) lvl 0 -> (5,5) lvl 0 (flat): 2 AP, +2 Fat
    let tiles = vec![json!([6, 6, 1, 0, 0, 0, 0])];
    let mut pf = r10_actor(100, 0, 5, 6);
    pf["perks"] = json!(["perk.pathfinder"]);
    pf["mvC"] = json!([2, 2, 2, 3, 3, 7]);
    pf["lvlFat"] = json!(4);
    pf["fat"] = json!(0);
    pf["fatMax"] = json!(100);
    let foe = r10_actor(200, 1, 14, 6);
    let data = r10_payload(vec![pf.clone(), foe.clone()], tiles.clone(), vec![], 2);
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&data, 10120).unwrap();
    let rg = compute_reachable(&st, ruid, 9);
    let t_up = tile_at(&st, 6, 6) as usize;
    let t_flat = tile_at(&st, 5, 5) as usize;
    assert_eq!((rg.best_ap[t_up], rg.best_fat[t_up]), (2, 6), "#120 uphill must be 2 AP, 6 Fat");
    assert_eq!((rg.best_ap[t_flat], rg.best_fat[t_flat]), (2, 2), "#120 flat must be 2 AP, 2 Fat");

    // Downhill check: start on (6,6) lvl 1 -> (5,6) lvl 0
    let mut pf_down = pf.clone();
    pf_down["x"] = json!(6);
    pf_down["y"] = json!(6);
    let (st_d, ruid_d, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![pf_down, foe.clone()], tiles.clone(), vec![], 2),
        10121,
    )
    .unwrap();
    let rg_d = compute_reachable(&st_d, ruid_d, 9);
    let t_dn = tile_at(&st_d, 5, 6) as usize;
    assert_eq!((rg_d.best_ap[t_dn], rg_d.best_fat[t_dn]), (2, 6), "#120 downhill must be 2 AP, 6 Fat");

    // Exact boundary: 5 remaining fat CANNOT climb uphill; 6 remaining fat CAN climb uphill!
    let mut pf_5 = pf.clone();
    pf_5["fat"] = json!(95);
    let (st_5, ruid_5, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![pf_5, foe.clone()], tiles.clone(), vec![], 2),
        10122,
    )
    .unwrap();
    let rg_5 = compute_reachable(&st_5, ruid_5, 9);
    let t_up_5 = tile_at(&st_5, 6, 6) as usize;
    assert!(rg_5.best_ap[t_up_5] > 9, "#120 boundary: 5 remaining fat must NOT reach uphill tile (needs 6)");

    let mut pf_6 = pf.clone();
    pf_6["fat"] = json!(94);
    let (st_6, ruid_6, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![pf_6, foe.clone()], tiles.clone(), vec![], 2),
        10123,
    )
    .unwrap();
    let rg_6 = compute_reachable(&st_6, ruid_6, 9);
    let t_up_6 = tile_at(&st_6, 6, 6) as usize;
    assert_eq!((rg_6.best_ap[t_up_6], rg_6.best_fat[t_up_6]), (2, 6), "#120 boundary: 6 remaining fat must reach uphill");

    // Fatigue-exempt undead Pathfinder still pays 0 fat uphill!
    let mut pf_ud = pf.clone();
    pf_ud["isUd"] = json!(true);
    pf_ud["usesFat"] = json!(false);
    let (st_u, ruid_u, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![pf_ud, foe], tiles, vec![], 2),
        10124,
    )
    .unwrap();
    let rg_u = compute_reachable(&st_u, ruid_u, 9);
    let t_up_u = tile_at(&st_u, 6, 6) as usize;
    assert_eq!((rg_u.best_ap[t_up_u], rg_u.best_fat[t_up_u]), (2, 0), "#120 fatigue-exempt uphill must be 0 Fat");

    // 2. Real capture replay: G885_NOB_01 req 103 (req_seq=100) & req 28 (req_seq=26)
    if let Some(rec103) = load_diff_req_seq("g885/live_ab/G885_NOB_01/diff.jsonl", 100) {
        let (st103, ruid103, _) =
            parse_live_public_json_with_skill_maps(&rec103["live"].to_string(), 10125).unwrap();
        let rg103 = compute_reachable(&st103, ruid103, 9);
        let dst = tile_at(&st103, 15, 15) as usize;
        assert_eq!(
            (rg103.best_ap[dst], rg103.best_fat[dst]),
            (2, 6),
            "#120 replay G885_NOB_01 req 103 must be 2 AP, 6 Fat"
        );
    }
    if let Some(rec28) = load_diff_req_seq("g885/live_ab/G885_NOB_01/diff.jsonl", 26) {
        let (st28, ruid28, _) =
            parse_live_public_json_with_skill_maps(&rec28["live"].to_string(), 10126).unwrap();
        let rg28 = compute_reachable(&st28, ruid28, 9);
        let dst = tile_at(&st28, 9, 18) as usize;
        assert_eq!(
            (rg28.best_ap[dst], rg28.best_fat[dst]),
            (6, 10),
            "#120 replay G885_NOB_01 req 28 must be 6 AP, 10 Fat"
        );
    }
}

// =============================================================================
// #114: Bag Action AP & Fatigue Pricing (All 8 Receipts + P3_PAL_01 req 44)
// =============================================================================
#[test]
fn test_r10_114_bag_swap_ap_and_fatigue_all_8_receipts() {
    let foe_near = r10_actor(200, 1, 7, 6); // dist 2 from (5,6)
    let foe_mid = r10_actor(201, 1, 8, 6);  // dist 3 from (5,6)

    // Case A: G885_BRB_01 req 42 & G885_NOB_01 req 27 — Quick Hands + Bag Net (no Throwing Mastery) -> 5 AP, +25 Fat
    {
        let mut a = r10_actor(100, 0, 5, 6);
        a["hasQH"] = json!(true);
        a["bagNet"] = json!(true);
        a["bagNetC"] = json!([0, 5, 25]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a, foe_near.clone()], vec![], vec![], 2),
            10140,
        )
        .unwrap();
        let c = generate_candidates_unpruned_rs(&st, ruid)
            .into_iter()
            .find(|c| c.kind == THROW_NET_KIND && c.target_uid == 1)
            .expect("bag:throw_net candidate");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c, 0), 1);
        assert_eq!((9 - st.actors[ruid].ap, st.actors[ruid].fat), (5, 25));
    }

    // Case B: G885_BRB_01 req 5 & G885_DRG_01 req 13 — Quick Hands + Cleaver Mastery + Bag Disarm -> 5 AP, +23 Fat
    {
        let mut a = r10_actor(100, 0, 5, 6);
        a["hasQH"] = json!(true);
        a["hasMClv"] = json!(true);
        a["bagWhip"] = json!(true);
        a["bagDisC"] = json!([0, 5, 23]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a, foe_mid.clone()], vec![], vec![], 2),
            10141,
        )
        .unwrap();
        let c = generate_candidates_unpruned_rs(&st, ruid)
            .into_iter()
            .find(|c| c.kind == DISARM_KIND && c.target_uid == 1)
            .expect("bag:disarm candidate");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c, 0), 1);
        assert_eq!((9 - st.actors[ruid].ap, st.actors[ruid].fat), (5, 23));
    }

    // Case C: P3_PAL_01 req 52 & 60 — Hybridization (NOT Quick Hands!) + Throwing Mastery + Bag Net -> 4+5 = 9 AP (0 AP left!), +19 Fat
    //         AND P3_PAL_01 req 44 (6 AP) -> REJECTED!
    for ap_start in [9i16, 6i16] {
        let mut a = r10_actor(100, 0, 5, 6);
        a["ap"] = json!(ap_start);
        a["hasHyb"] = json!(true);
        a["hasMThr"] = json!(true);
        a["bagNet"] = json!(true);
        // Pure formula path (no bagNetC) proves PERK_HYBRIDIZATION never waives net swap AP
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a.clone(), foe_near.clone()], vec![], vec![], 5),
            10142 + ap_start as u64,
        )
        .unwrap();
        let c = generate_candidates_unpruned_rs(&st, ruid)
            .into_iter()
            .find(|c| c.kind == THROW_NET_KIND && c.target_uid == 1);
        if ap_start == 9 {
            let c = c.expect("Hybridization at 9 AP must afford 4 swap + 5 throw_net");
            assert_eq!(execute_candidate_rs(&mut st, ruid, &c, 0), 1);
            assert_eq!(st.actors[ruid].ap, 0, "P3_PAL_01 req 52/60 must end at 0 AP (4 swap + 5 net)");
            assert_eq!(st.actors[ruid].fat, 19, "Throwing Mastery net must cost +19 Fat");
        } else {
            assert!(
                c.is_none(),
                "P3_PAL_01 req 44: Hybridization at 6 AP must NOT afford bag:throw_net (needs 9 AP)"
            );
        }
    }

    // Case D: G885_BRB_01 req 30 & G885_DRG_01 req 50 — Quick Hands + Bag Daze/Fire Bomb -> 5 AP, +20 Fat
    for (bit, sub) in [(2i32, BOMB_SUB_DAZE), (1i32, BOMB_SUB_FIRE)] {
        let mut a = r10_actor(100, 0, 5, 6);
        a["hasQH"] = json!(true);
        a["bombs"] = json!(bit);
        a["bagBombs"] = json!(bit);
        a["bagBombCM"] = json!([[sub, 0, 5, 20]]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a, foe_near.clone(), foe_mid.clone()], vec![], vec![], 3),
            10145 + sub as u64,
        )
        .unwrap();
        let c = generate_candidates_unpruned_rs(&st, ruid)
            .into_iter()
            .find(|c| c.kind == THROW_BOMB_KIND && c.target_uid == sub)
            .expect("bag bomb candidate");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c, 0), 1);
        assert_eq!((9 - st.actors[ruid].ap, st.actors[ruid].fat), (5, 20));
    }

    // Case D2 (#114 per-item bomb isolation): different bag bomb subtypes with differing swap/skill AP
    // MUST use their own quote (`bagBombCM`) and NEVER bleed into other bomb types!
    {
        // Fire bomb = [0, 0, 20] (light + Offhand Training), Daze bomb = [4, 5, 20] (heavy, needs 9 AP),
        // Grave Chill = [0, 5, 15] (Throwing Mastery, needs 5 AP). At ap=5: Fire & Grave Chill legal, Daze blocked!
        let mut a = r10_actor(100, 0, 5, 6);
        a["ap"] = json!(5);
        a["bombs"] = json!(1 | 2 | 128 | 64);
        a["bagBombs"] = json!(1 | 2 | 128);
        a["bagBombCM"] = json!([[0, 0, 0, 20], [1, 4, 5, 20], [5, 0, 5, 15]]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a, foe_near.clone(), foe_mid.clone()], vec![], vec![], 3),
            10148,
        )
        .unwrap();
        let cands = generate_candidates_unpruned_rs(&st, ruid);
        assert!(
            cands.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE),
            "#114 per-item: Fire bomb (0 AP) must be legal at 5 AP"
        );
        assert!(
            !cands.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_DAZE),
            "#114 per-item: Daze bomb (9 AP) must NOT borrow Fire bomb's 0 AP quote at 5 AP"
        );
        assert!(
            cands.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_GRAVE_CHILL),
            "#114 per-item: Grave Chill (5 AP, 15 Fat) must be legal at 5 AP"
        );
        let gc = cands
            .iter()
            .find(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_GRAVE_CHILL)
            .copied()
            .unwrap();
        assert_eq!(execute_candidate_rs(&mut st, ruid, &gc, 0), 1);
        assert_eq!((st.actors[ruid].ap, st.actors[ruid].fat), (0, 15));

        // Reverse order: Fire bomb = 9 AP [4, 5, 20], Daze bomb = 5 AP [0, 5, 20] -> at ap=5 Daze legal, Fire blocked!
        let mut a2 = r10_actor(100, 0, 5, 6);
        a2["ap"] = json!(5);
        a2["bombs"] = json!(1 | 2 | 64);
        a2["bagBombs"] = json!(1 | 2);
        a2["bagBombCM"] = json!([[0, 4, 5, 20], [1, 0, 5, 20]]);
        let (st2, ruid2, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a2, foe_near.clone(), foe_mid.clone()], vec![], vec![], 3),
            10149,
        )
        .unwrap();
        let cands2 = generate_candidates_unpruned_rs(&st2, ruid2);
        assert!(
            !cands2.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE),
            "#114 per-item reverse: Fire bomb (9 AP) must be blocked at 5 AP"
        );
        assert!(
            cands2.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_DAZE),
            "#114 per-item reverse: Daze bomb (5 AP) must NOT be blocked by Fire bomb's 9 AP quote"
        );

        // Explicit empty `bagBombCM: []` (new client reporting unswappable bomb at unmodified root):
        // MUST block `bag:fire_bomb` in candidates AND direct execution (NEVER fall back to legacy formula)!
        let mut a3 = r10_actor(100, 0, 5, 6);
        a3["ap"] = json!(9);
        a3["hasQH"] = json!(true);
        a3["bombs"] = json!(1 | 64);
        a3["bagBombs"] = json!(1);
        a3["bagBombCM"] = json!([]);
        let (mut st3, ruid3, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a3, foe_near.clone(), foe_mid.clone()], vec![], vec![], 3),
            10150,
        )
        .unwrap();
        let cands3 = generate_candidates_unpruned_rs(&st3, ruid3);
        assert!(
            !cands3.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE),
            "#114: explicit empty bagBombCM: [] must block unquoted bag:fire_bomb at root"
        );
        let foe_t3 = st3.actors[1].tile;
        assert!(
            !execute_throw_bomb_rs(&mut st3, ruid3, foe_t3, BOMB_SUB_FIRE),
            "#114: direct execution must also reject unquoted bag:fire_bomb when bagBombCM is []"
        );

        // Legacy packet omitting `bagBombCM` completely still falls back to formula cleanly!
        let mut a4 = r10_actor(100, 0, 5, 6);
        a4["ap"] = json!(9);
        a4["hasQH"] = json!(true);
        a4["bombs"] = json!(1 | 64);
        a4["bagBombs"] = json!(1);
        let (st4, ruid4, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a4, foe_near.clone(), foe_mid.clone()], vec![], vec![], 3),
            10151,
        )
        .unwrap();
        let cands4 = generate_candidates_unpruned_rs(&st4, ruid4);
        assert!(
            cands4.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE),
            "#114: legacy packet omitting bagBombCM must keep formula fallback"
        );
    }

    // Squirrel contract for #114: `onlyInBagM` declared BEFORE emitting `bagBombCM` (no shared `bagBombC`).
    let micro_114 = read_micro_rollout_family(
        &PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../rules/perks"),
    );
    let idx_decl = micro_114.find("local onlyInBagM = bagBombM").expect("onlyInBagM decl");
    let idx_emit = micro_114.find("\\\"bagBombCM\\\":[").expect("bagBombCM emit");
    assert!(idx_decl < idx_emit, "#114: onlyInBagM must be declared before emitting bagBombCM");
    assert!(!micro_114.contains("\\\"bagBombC\\\":"), "#114: shared bagBombC must not be emitted");

    // Case E: Hybridization STILL makes throwing-weapon swap free (0 AP)!
    let mut hyb_actor = FlatActor::default();
    hyb_actor.perks |= PERK_HYBRIDIZATION;
    assert_eq!(item_swap_ap(&hyb_actor, false, false, true), 0, "Hybridization must keep throwing swap free");
    assert_eq!(item_swap_ap(&hyb_actor, false, false, false), 4, "Hybridization must NOT waive net/whip/bomb swap");
}

// =============================================================================
// #113: Recover Residual After Already-Spent Quick Hands
// =============================================================================
#[test]
fn test_r10_113_recover_blocked_when_qhs_already_spent_at_root() {
    // 1. Synthetic: root arrives with qhs=1, ap=9/9, fat=49/85, recover flags=0 (unusable at root)
    let mut a = r10_actor(100, 0, 5, 6);
    a["hasQH"] = json!(true);
    a["qhs"] = json!(1);
    a["ap"] = json!(9);
    a["fat"] = json!(49);
    a["fatMax"] = json!(85);
    a["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.recover", 9, 0, 0, 0, 0, 0, 100, 0, 0, 0]
    ]);
    let foe = r10_actor(200, 1, 9, 6);
    let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![a, foe], vec![], vec![], 4),
        10130,
    )
    .unwrap();
    let cands = generate_candidates_unpruned_rs(&st, ruid);
    assert!(
        !cands.iter().any(|c| c.kind == RECOVER_KIND),
        "#113: Recover must NOT be generated when root arrived with qhs=1 and recover flags=0"
    );
    let rec_c = CandidateAction { kind: RECOVER_KIND, slot_idx: 1, dest_tile: -1, target_uid: -1, prio_q: 80 };
    assert_eq!(execute_candidate_rs(&mut st, ruid, &rec_c, 0), 0);
    assert_eq!(st.actors[ruid].fat, 49);

    // After a NEW swap inside search (`sim_swapped_in_turn = 1`), root guard releases as designed!
    st.actors[ruid].sim_swapped_in_turn = 1;
    assert!(!st.actors[ruid].is_live_slot_root_unusable(SSID_RECOVER));

    // 2. Real capture replay: P3_LIV_02_baseline_6a629c4 req 61 (req_seq=59) & req 76 (req_seq=74)
    for seq in [59i64, 74i64] {
        if let Some(rec) = load_diff_req_seq(
            "g88_fixed_time/phase3/live_ab/P3_LIV_02_baseline_6a629c4/diff.jsonl",
            seq,
        ) {
            let (st_r, ruid_r, _) =
                parse_live_public_json_with_skill_maps(&rec["live"].to_string(), 10131).unwrap();
            let cands_r = generate_candidates_unpruned_rs(&st_r, ruid_r);
            assert!(
                !cands_r.iter().any(|c| c.kind == RECOVER_KIND),
                "#113 replay P3_LIV_02 req_seq={seq}: false Recover candidate must be 0"
            );
        }
    }
    // 3. Full 19-group capture sweep for #113: ZERO false Recover candidates across all 3,982 historical requests
    //    whenever the live `actives.recover` slot explicitly reported `usable == 0` (clears all 20/20 original residuals)!
    let mut swept_113 = 0usize;
    let mut bad_113 = 0usize;
    for dir_rel in ["g885/live_ab", "g88_fixed_time/phase2/captures", "g88_fixed_time/phase3/live_ab"] {
        let base_d = claude_project_dir().join(dir_rel);
        if let Ok(entries) = std::fs::read_dir(&base_d) {
            for ent in entries.flatten() {
                let dp = ent.path().join("diff.jsonl");
                if let Ok(txt) = std::fs::read_to_string(&dp) {
                    for line in txt.lines() {
                        if let Ok(v) = serde_json::from_str::<Value>(line) {
                            if let Some(live) = v.get("live") {
                                if let Ok((st_s, ruid_s, _)) = parse_live_public_json_with_skill_maps(&live.to_string(), 10139) {
                                    swept_113 += 1;
                                    let ra = &st_s.actors[ruid_s];
                                    if let Some(sl) = ra.find_skill_slot(SSID_RECOVER) {
                                        if (sl.flags & SSLOT_FL_LIVE_CHECKED) != 0 && (sl.flags & SSLOT_FL_USABLE) == 0 {
                                            let cands_s = generate_candidates_unpruned_rs(&st_s, ruid_s);
                                            bad_113 += cands_s.iter().filter(|c| c.kind == RECOVER_KIND).count();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    assert_eq!(bad_113, 0, "#113 full sweep across {swept_113} captures must clear all 20/20 false Recover candidates");
}

// =============================================================================
// #115: Pet Templates (Warhound 5 AP/10 Fat/125/95 & Dreadwolf 30/30 Arm/4 AP/6 Fat)
// =============================================================================
#[test]
fn test_r10_115_pet_templates_and_unarmored_preservation() {
    // 1. Replay P3_PAL_01 req 32 (req_seq=30), P3_PAL_02 req 14 (req_seq=12) & req 18 (req_seq=16)
    for (path, seq) in [
        ("g885/live_ab/P3_PAL_01/diff.jsonl", 30i64),
        ("g885/live_ab/P3_PAL_02/diff.jsonl", 12i64),
    ] {
        if let Some(rec) = load_diff_req_seq(path, seq) {
            let (mut st, ruid, _) =
                parse_live_public_json_with_skill_maps(&rec["live"].to_string(), 10150).unwrap();
            let dx = rec["dest_x"].as_i64().unwrap() as i32;
            let dy = rec["dest_y"].as_i64().unwrap() as i32;
            let dst = tile_at(&st, dx, dy);
            assert!(execute_unleash_pet_rs(&mut st, ruid, dst));
            let pet = &st.actors[st.n_actors - 1];
            assert_eq!((pet.hp_max, pet.ap_max, pet.fat_max, pet.init), (70, 11, 125, 95), "{path} seq={seq}");
            assert_eq!((pet.body_arm_max, pet.pri_ap, pet.pri_fat), (85, 5, 10), "{path} seq={seq}");
        }
    }
    if let Some(rec) = load_diff_req_seq("g885/live_ab/P3_PAL_02/diff.jsonl", 16) {
        let (mut st, ruid, _) =
            parse_live_public_json_with_skill_maps(&rec["live"].to_string(), 10151).unwrap();
        let dx = rec["dest_x"].as_i64().unwrap() as i32;
        let dy = rec["dest_y"].as_i64().unwrap() as i32;
        let dst = tile_at(&st, dx, dy);
        assert!(execute_unleash_pet_rs(&mut st, ruid, dst));
        let pet = &st.actors[st.n_actors - 1];
        assert_eq!((pet.hp_max, pet.ap_max, pet.body_arm_max, pet.head_arm_max), (120, 12, 30, 30));
        assert_eq!((pet.pri_ap, pet.pri_fat), (4, 6));
    }

    // 2. Unarmored Warhound & Wardog preserve 0 armor and unpenalized fatMax/init!
    let mut a = r10_actor(100, 0, 5, 6);
    a["canUnlPet"] = json!(true);
    a["petType"] = json!("companions_warhound");
    a["petStats"] = json!([70, 70, 0, 0, 11, 140, 55, 0, 20, 20, 110, 50, 25, 40, 3, 6, 1, 0, 1552, 0]);
    a["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.unleash_companion", 3, 15, 1, 1, 0, 8, 0, 0, 0, 0]
    ]);
    let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![a, r10_actor(200, 1, 10, 6)], vec![], vec![], 1),
        10152,
    )
    .unwrap();
    let dst = tile_at(&st, 6, 6);
    assert!(execute_unleash_pet_rs(&mut st, ruid, dst));
    let pet = &st.actors[st.n_actors - 1];
    assert_eq!((pet.body_arm_max, pet.head_arm_max, pet.fat_max, pet.init, pet.pri_ap, pet.pri_fat), (0, 0, 140, 110, 5, 10));
}

// =============================================================================
// #116: Summoned Skeleton & Resurrected Corpse Gear/Skills/Stats Inheritance
// =============================================================================
#[test]
fn test_r10_116_summon_skeleton_and_resurrected_corpse_inheritance() {
    // 1. Replay P3_PAL_02 req 25 (Summon Skeleton, req_seq=23) & req 40 (PaleShot Raise, req_seq=36)
    if let Some(rec) = load_diff_req_seq("g885/live_ab/P3_PAL_02/diff.jsonl", 23) {
        let (mut st, ruid, _) =
            parse_live_public_json_with_skill_maps(&rec["live"].to_string(), 10160).unwrap();
        let dst = tile_at(&st, rec["dest_x"].as_i64().unwrap() as i32, rec["dest_y"].as_i64().unwrap() as i32);
        assert!(execute_pale_summon_rs(&mut st, ruid, dst, Some(false), None));
        let sk = &st.actors[st.n_actors - 1];
        assert_eq!((sk.rsk, sk.init, sk.pri_ap, sk.pri_fat), (0, 20, 3, 0));
        assert!(!sk.uses_fatigue());
        assert!(sk.has_shield());
        assert!(sk.find_skill_slot(SSID_SHIELDWALL).is_some(), "summoned skeleton must have shieldwall slot");
        assert!(sk.n_skill_slots >= 4);
    }
    if let Some(rec) = load_diff_req_seq("g885/live_ab/P3_PAL_02/diff.jsonl", 36) {
        let (mut st, ruid, _) =
            parse_live_public_json_with_skill_maps(&rec["live"].to_string(), 10161).unwrap();
        let dst = tile_at(&st, rec["dest_x"].as_i64().unwrap() as i32, rec["dest_y"].as_i64().unwrap() as i32);
        assert!(execute_raise_undead_skill(&mut st, ruid, dst, true));
        let zb = &st.actors[st.n_actors - 1];
        assert_eq!((zb.msk, zb.mdef, zb.rdef, zb.dmg_min, zb.dmg_max, zb.init, zb.pri_ap, zb.pri_fat), (45, -5, -5, 15, 35, 45, 4, 0));
        assert!(!zb.uses_fatigue());
    }

    // 2. Equipped corpse (29-element corpse row with shield 15/25/48 + 1H Flail 25..55, 4 AP, stamPen=32)
    let mut mentor = r10_actor(100, 0, 5, 6);
    mentor["isChief"] = json!(true);
    mentor["canBgpRaise"] = json!(true);
    mentor["rAp"] = json!(3);
    mentor["rFat"] = json!(14);
    mentor["rRng"] = json!(6);
    let corpse = json!([
        7, 6, 130, 135, 0, 0, 0, 89, 46, 89, 46, 0, 0, 0, 1, 0, 1, 1, 130, 6,
        15, 25, 48, 25, 55, 4, 1, 2, 32
    ]);
    let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![mentor, r10_actor(200, 1, 12, 6)], vec![], vec![corpse], 4),
        10162,
    )
    .unwrap();
    let dst = tile_at(&st, 7, 6);
    assert!(execute_raise_undead_skill(&mut st, ruid, dst, true));
    let rz = &st.actors[st.n_actors - 1];
    assert!(rz.has_shield(), "resurrected corpse with shield must inherit FL_HAS_SHIELD");
    assert_eq!((rz.sh_mdef, rz.sh_rdef, rz.sh_cond), (15, 25, 48));
    assert_eq!((rz.dmg_min, rz.dmg_max, rz.pri_ap, rz.pri_fat), (25, 55, 4, 0));
    assert!(!rz.uses_fatigue());
    assert!(rz.find_skill_slot(SSID_SHIELDWALL).is_some());
    assert!(rz.find_skill_slot(SSID_KNOCK_BACK).is_some());
    assert!(rz.init < 45, "stamina penalty must reduce resurrected unit initiative");
}

// =============================================================================
// #117 & #118: Necro Spells Single-Pass Fatigue + Explicit Empty `skTgtOk: []`
// =============================================================================
#[test]
fn test_r10_117_118_necro_single_pass_fatigue_and_explicit_empty_sktgtok() {
    // 1. #117: Normal (14/16/15), Worn Down x1.1 (16/18/17), flat +5 (19/21/20) — zero double-counting!
    for (case_name, worn, flat_add, r_q, p_q, f_q) in [
        ("normal", false, 0i16, 14i16, 16i16, 15i16),
        ("worn_down", true, 0, 16, 18, 17),
        ("flat_plus5", false, 5, 19, 21, 20),
    ] {
        let mut m = r10_actor(100, 0, 5, 6);
        m["isChief"] = json!(true);
        m["canBgpRaise"] = json!(true);
        m["rAp"] = json!(3);
        m["rFat"] = json!(r_q);
        m["rRng"] = json!(6);
        m["canPoss"] = json!(true);
        m["posAp"] = json!(3);
        m["posFat"] = json!(p_q);
        m["posRng"] = json!(9);
        m["canReforge"] = json!(true);
        m["rfAp"] = json!(4);
        m["rfFat"] = json!(f_q);
        m["rfRng"] = json!(6);
        m["fatOnSk"] = json!(flat_add);
        if worn {
            m["wornDown"] = json!(true);
        }
        // Boundary: exact fat headroom == r_q for Raise check
        m["fat"] = json!(120 - r_q);
        m["fatMax"] = json!(120);
        let corpse = json!([7, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0, 1, 1, 100, 6]);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![m, r10_actor(200, 1, 12, 6)], vec![], vec![corpse], 3),
            10170,
        )
        .unwrap();
        let ra = &st.actors[ruid];
        assert_eq!(ra.necro_spell_ap_fat(SSID_RAISE_UNDEAD, 1, ra.raise_ap, ra.raise_fat).1, r_q, "{case_name} raise");
        assert_eq!(ra.necro_spell_ap_fat(SSID_POSSESS_UNDEAD, 2, ra.possess_ap, ra.possess_fat).1, p_q, "{case_name} possess");
        assert_eq!(ra.necro_spell_ap_fat(SSID_FLESH_REFORGE, 4, ra.reforge_ap, ra.reforge_fat).1, f_q, "{case_name} reforge");
        let cands = generate_candidates_unpruned_rs(&st, ruid);
        assert!(
            cands.iter().any(|c| c.kind == MENTOR_RAISE_KIND),
            "#117 {case_name}: exact fatigue headroom {r_q} must still allow Raise candidate"
        );
        if case_name == "normal" {
            let mut st_flip = st.clone();
            st_flip.actors[ruid].effects2 |= EFF2_WORN_DOWN;
            let ra_f = &st_flip.actors[ruid];
            assert_eq!(ra_f.necro_spell_ap_fat(SSID_RAISE_UNDEAD, 1, ra_f.raise_ap, ra_f.raise_fat).1, 16, "#117 mid-search Worn Down must recompute ONCE (14 -> 16)");
        }
    }

    // 2. #118: Explicit empty `skTgtOk: []` blocks Possess & Flesh Reforge across candidates, base policy & execution;
    //    omitting `skTgtOk` keeps legacy packets legal!
    let mut ally_ud = r10_actor(333, 0, 7, 6);
    ally_ud["isUd"] = json!(true);
    ally_ud["hp"] = json!(40);
    ally_ud["hpMax"] = json!(100);
    ally_ud["bArm"] = json!(20);
    ally_ud["bArmMax"] = json!(100);
    let corpse_adj = json!([8, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0, 1, 1, 100, 6]);

    let make_mentor = |with_empty_tgt_ok: bool| -> Value {
        let mut m = r10_actor(100, 0, 5, 6);
        m["isChief"] = json!(true);
        m["canPoss"] = json!(true);
        m["posAp"] = json!(3);
        m["posFat"] = json!(16);
        m["posRng"] = json!(9);
        m["canReforge"] = json!(true);
        m["rfAp"] = json!(4);
        m["rfFat"] = json!(15);
        m["rfRng"] = json!(6);
        m["skSlots"] = json!([
            ["actives.possess_undead", 3, 16, 1, 9, 0, 8, 0, 0, 0, 0],
            ["actives.bgp_necro_flesh_reforge", 4, 15, 1, 6, 0, 8, 0, 0, 0, 0]
        ]);
        if with_empty_tgt_ok {
            m["skTgtOk"] = json!({
                "actives.possess_undead": [],
                "actives.bgp_necro_flesh_reforge": []
            });
        }
        m
    };

    // Blocked when explicit empty `skTgtOk: []`
    let (mut st_blk, ruid_b, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(
            vec![make_mentor(true), ally_ud.clone(), r10_actor(200, 1, 10, 6)],
            vec![],
            vec![corpse_adj.clone()],
            3,
        ),
        10180,
    )
    .unwrap();
    let cands_b = generate_candidates_unpruned_rs(&st_blk, ruid_b);
    assert!(!cands_b.iter().any(|c| c.kind == MENTOR_POSSESS_KIND), "#118 empty skTgtOk must block Possess candidate");
    assert!(!cands_b.iter().any(|c| c.kind == MENTOR_FLESH_REFORGE_KIND), "#118 empty skTgtOk must block Reforge candidate");
    assert!(!execute_possess_skill(&mut st_blk, ruid_b, 1), "#118 empty skTgtOk must block direct Possess execution");
    assert!(!execute_flesh_reforge(&mut st_blk, ruid_b, 1), "#118 empty skTgtOk must block direct Reforge execution");
    // Base policy (`step_actor_regime`) must also obey empty `skTgtOk: []`!
    let mut st_reg = st_blk.clone();
    let _ = step_actor_regime(&mut st_reg, ruid_b, 0);
    assert_eq!(st_reg.actors[1].possessed_turns, 0, "#118 base policy must not Possess when skTgtOk is []");
    assert_eq!(st_reg.actors[1].effects & (EFF_GRAFT_BONE | EFF_GRAFT_TENDON), 0, "#118 base policy must not Reforge when skTgtOk is []");

    // Legacy packet without `skTgtOk` still permits both!
    let (mut st_leg, ruid_l, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(
            vec![make_mentor(false), ally_ud, r10_actor(200, 1, 10, 6)],
            vec![],
            vec![corpse_adj],
            3,
        ),
        10181,
    )
    .unwrap();
    let cands_l = generate_candidates_unpruned_rs(&st_leg, ruid_l);
    assert!(cands_l.iter().any(|c| c.kind == MENTOR_POSSESS_KIND), "#118 legacy packet without skTgtOk must allow Possess");
    assert!(cands_l.iter().any(|c| c.kind == MENTOR_FLESH_REFORGE_KIND), "#118 legacy packet without skTgtOk must allow Reforge");
    let mut st_leg_rf = st_leg.clone();
    assert!(execute_possess_skill(&mut st_leg, ruid_l, 1));
    assert!(execute_flesh_reforge(&mut st_leg_rf, ruid_l, 1));
}

// =============================================================================
// #119: Conditional Follow-Up Classification + Real Refund Observation & Replan
// =============================================================================
#[test]
fn test_r10_119_followup_resource_telemetry_contract() {
    use crate::plan_b_eval::resolve_scheme_a_plan;

    // 1. Berserk actor (9 AP, 6-AP 2H weapon, unspent Berserk) attacking adjacent foe1 (killable -> 7 AP with refund,
    //    3 AP without kill) with a 6-AP PV follow-up on foe2 -> MUST be tagged `conditional=true, requires_kill_refund=true,
    //    base_ap_no_refund=3, ap_deficit=3`!
    let make_fu_state = |has_berserk: bool, atk_ap: i32| -> FlatBattleState {
        let mut a = r10_actor(100, 0, 5, 6);
        a["ap"] = json!(9);
        a["apMax"] = json!(9);
        a["pAp"] = json!(atk_ap);
        a["pMaxR"] = json!(1);
        a["dMin"] = json!(120);
        a["dMax"] = json!(140);
        a["msk"] = json!(120);
        if has_berserk {
            a["hasBsk"] = json!(true);
        }
        a["skSlots"] = json!([
            ["actives.overhead_strike", atk_ap, 12, 1, 1, 0, 9, 100, 0, 40, 131]
        ]);
        let mut foe1 = r10_actor(200, 1, 6, 6);
        foe1["hp"] = json!(20);
        foe1["bArm"] = json!(0);
        foe1["hArm"] = json!(0);
        foe1["mdef"] = json!(0);
        let mut foe2 = r10_actor(201, 1, 5, 7);
        foe2["hp"] = json!(100);
        let (st, _, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![a, foe1, foe2], vec![], vec![], 3),
            10190,
        )
        .unwrap();
        st
    };

    let s1_atk = CandidateAction { kind: ATTACK_PRIMARY_KIND, slot_idx: 0, dest_tile: -1, target_uid: 1, prio_q: 95 };
    let fu_atk = CandidateAction { kind: ATTACK_PRIMARY_KIND, slot_idx: 0, dest_tile: -1, target_uid: 2, prio_q: 90 };

    // Case A: Berserk actor, 6-AP 2H attack -> conditional kill-refund follow-up!
    let st_bsk = make_fu_state(true, 6);
    let (_, _, _, fu_a, meta_a) = resolve_scheme_a_plan(&st_bsk, 0, 0, true, s1_atk, Some((fu_atk, 50, 100)), 10191);
    assert!(fu_a.is_some(), "#119: Berserk kill-refund follow-up must be emitted as conditional");
    assert!(meta_a.conditional, "#119: kill-refund-dependent follow-up must set conditional=true");
    assert!(meta_a.requires_kill_refund, "#119: must set requires_kill_refund=true");
    assert_eq!((meta_a.base_ap_no_refund, meta_a.req_ap, meta_a.ap_deficit), (3, 6, 3));

    // Case B: Non-Berserk actor, 6-AP 2H attack -> impossible 6-AP follow-up MUST NOT be emitted!
    let st_nobsk = make_fu_state(false, 6);
    let (_, _, _, fu_b, meta_b) = resolve_scheme_a_plan(&st_nobsk, 0, 0, true, s1_atk, Some((fu_atk, 50, 100)), 10192);
    if let Some((fb, _, _)) = fu_b {
        assert_ne!(fb.kind, ATTACK_PRIMARY_KIND, "#119: non-Berserk actor must NEVER get impossible 6-AP follow-up attack");
        assert!(!meta_b.requires_kill_refund);
    }

    // Case C: Unconditional 4-AP follow-up (9 AP -> 5 AP left >= 4 AP needed) -> conditional=false!
    let st_uncond = make_fu_state(true, 4);
    let (_, _, _, fu_c, meta_c) = resolve_scheme_a_plan(&st_uncond, 0, 0, true, s1_atk, Some((fu_atk, 50, 100)), 10193);
    assert!(fu_c.is_some());
    assert!(!meta_c.conditional, "#119: 5 AP left for 4-AP attack must be unconditional");
    assert!(!meta_c.requires_kill_refund);
    assert_eq!((meta_c.base_ap_no_refund, meta_c.req_ap, meta_c.ap_deficit), (5, 4, 0));

    // 2. End-to-end server / bridge / client replan & real-observation contract checks.
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let server = std::fs::read_to_string(manifest.join("src/bin/plan_b_server.rs")).unwrap();
    let bridge = std::fs::read_to_string(manifest.join("../../rules/perks/ui/mods/bgp_rollout/rollout_bridge.js")).unwrap();
    let perks_root = manifest.join("../../rules/perks");
    let frontline = read_frontline_family(&perks_root);
    let micro = read_micro_rollout_family(&perks_root);

    for key in ["conditional", "requires_kill_refund", "exp_base_ap", "exp_ap_deficit", "fu_req_ap", "fu_req_fat"] {
        assert!(server.contains(key), "plan_b_server.rs missing #119 field {key}");
    }
    for key in ["fu_conditional", "fu_req_kill_refund", "fu_exp_base_ap", "fu_exp_ap_deficit", "fu_req_ap", "fu_req_fat"] {
        assert!(bridge.contains(key), "rollout_bridge.js missing #119 field {key}");
    }
    assert!(micro.contains("F.planBVisEnemySigMatches <-"));
    assert!(micro.contains("F.validatePlanBFollowUpLive <-"));
    assert!(micro.contains("fu_cond_no_kill_refund"));
    assert!(micro.contains("|fu_obs[s1_kill="));
    assert!(micro.contains("bsk_spent ="));
    assert!(!micro.contains("act_ref="), "#119: must not emit guessed act_ref");
    assert!(frontline.contains("qFu.BerserkFired <-"));
    assert!(frontline.contains("qFu.Step1Killed <-"));
    assert!(frontline.contains("qFu.Step1KilledID <-"));
    // Zero-net-AP Step 1 (e.g. stationary 4-AP kill + 4-AP Berserk refund 9->9 AP, or 0-AP Quick Hands swap)
    // must still promote follow_up using execution/kill/Berserk/fatigue signals instead of raw net AP delta alone.
    assert!(frontline.contains("Executed = false,"));
    assert!(frontline.contains("trk.Executed || didMoveOk || s1Dead || bskFired"));
}

// =============================================================================
// Part 1: Backline Crossbowman Row-2 Shoulder-Shoot & Mentor Reachability
// =============================================================================
#[test]
fn test_r10_part1_ranged_row2_shoulder_shoot_and_mentor_reachability() {
    // Scenario 1: Crossbowman behind a solid 3-brother engaged frontline wall!
    // Frontline wall at x=7, y=5,6,7; Enemies engaged in front at x=8, y=5,6,7 (ZoC-locked!)
    // + an unengaged enemy behind them at x=9, y=6 (dist 3 from Row 2 (6,6), completely walled off!).
    let mut xbow = r10_actor(100, 0, 5, 6); // Row 3 initially (dist 3 from x=8)
    xbow["isRng"] = json!(true);
    xbow["isXbow"] = json!(true);
    xbow["xLoaded"] = json!(true);
    xbow["ammo"] = json!(10);
    xbow["pAp"] = json!(3);
    xbow["pMaxR"] = json!(6);
    xbow["skSlots"] = json!([
        ["actives.shoot_bolt", 3, 5, 1, 6, 0, 13, 100, 0, 50, 137],
        ["actives.reload_bolt", 4, 15, 0, 0, 0, 0, 100, 0, 0, 0]
    ]);
    let mut actors = vec![xbow.clone()];
    for (i, fy) in [5, 6, 7].iter().enumerate() {
        let mut f = r10_actor(110 + i as i32, 0, 7, *fy);
        f["hasSh"] = json!(true);
        actors.push(f);
        let e = r10_actor(210 + i as i32, 1, 8, *fy);
        actors.push(e);
    }
    // Walled-off unengaged enemy at (9,6)
    actors.push(r10_actor(220, 1, 9, 6));

    // A) From Row 3 (5,6): Crossbowman SHOULD get a Row-2 move/step_and_attack to (6,6) directly behind frontline (7,6)!
    let (st_r3, ruid_r3, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(actors.clone(), vec![], vec![], 3),
        10200,
    )
    .unwrap();
    let row2_tile = tile_at(&st_r3, 6, 6);
    let cands_r3 = generate_candidates_unpruned_rs(&st_r3, ruid_r3);
    assert!(
        cands_r3
            .iter()
            .any(|c| matches!(c.kind, MOVE_COVER_KIND | STEP_AND_ATTACK_KIND) && c.dest_tile == row2_tile),
        "Part 1: Crossbowman at Row 3 must consider stepping into safe Row 2 (6,6) behind engaged frontline"
    );

    // B) Already standing in Row 2 (6,6) directly behind engaged frontline wall:
    //    MUST NOT generate MOVE_RETREAT_KIND (zero enemies can genuinely reach (6,6))!
    let mut actors_r2 = actors.clone();
    actors_r2[0]["x"] = json!(6);
    actors_r2[0]["y"] = json!(6);
    let (st_r2, ruid_r2, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(actors_r2, vec![], vec![], 3),
        10201,
    )
    .unwrap();
    let cands_r2 = generate_candidates_unpruned_rs(&st_r2, ruid_r2);
    assert!(
        !cands_r2.iter().any(|c| c.kind == MOVE_RETREAT_KIND),
        "Part 1: Crossbowman safely in Row 2 behind ZoC wall must NOT retreat"
    );

    // Scenario 2: Necromancer Mentor behind the same solid frontline wall!
    let mut mentor = r10_actor(100, 0, 6, 6); // 1 hex behind frontline (7,6), 2 hexes from ZoC-locked foes (8,6)
    mentor["isChief"] = json!(true);
    mentor["canBgpRaise"] = json!(true);
    mentor["rAp"] = json!(3);
    mentor["rFat"] = json!(14);
    mentor["rRng"] = json!(6);
    let mut m_actors = vec![mentor.clone()];
    for (i, fy) in [5, 6, 7].iter().enumerate() {
        let mut f = r10_actor(110 + i as i32, 0, 7, *fy);
        f["hasSh"] = json!(true);
        m_actors.push(f);
        m_actors.push(r10_actor(210 + i as i32, 1, 8, *fy));
    }
    let (st_m1, ruid_m1, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(m_actors.clone(), vec![], vec![], 3),
        10202,
    )
    .unwrap();
    let cands_m1 = generate_candidates_unpruned_rs(&st_m1, ruid_m1);
    assert!(
        !cands_m1.iter().any(|c| c.kind == MOVE_RETREAT_KIND),
        "Part 1: Mentor behind ZoC-locked frontline wall with 0 reachable threats must NOT flee"
    );

    // Mentor starting 5 hexes behind frontline at (2,6) MUST generate safe forward follow-up MOVE_COVER_KIND!
    let mut m_far = m_actors;
    m_far[0]["x"] = json!(2);
    m_far[0]["y"] = json!(6);
    let (st_m2, ruid_m2, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(m_far, vec![], vec![], 3),
        10203,
    )
    .unwrap();
    let cands_m2 = generate_candidates_unpruned_rs(&st_m2, ruid_m2);
    let front_t = tile_at(&st_m2, 7, 6);
    assert!(
        cands_m2.iter().any(|c| c.kind == MOVE_COVER_KIND
            && st_m2.map.tile_dist(c.dest_tile, front_t) < 5),
        "Part 1: Mentor 5 hexes behind frontline must generate forward follow-up MOVE_COVER_KIND"
    );

    // Squirrel Part 1 contract check: backline_and_pets.nut has true reachability + over-the-shoulder blkNew exemption
    let bp = std::fs::read_to_string(
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../rules/perks/mod_bg_unique_perks/autopilot/backline_and_pets.nut"),
    )
    .unwrap();
    assert!(bp.contains("function canEnemyReachBacklineTile("));
    assert!(bp.contains("function hasAdjEngagedFrontAlly("));
    assert!(bp.contains("bDist2 <= 1 && bEnt2 != null && bEnt2.isAlliedWith(_actor)"));
}

// =============================================================================
// Round 10c: Ally Pass-Through Pathfinding (`G885_MIR_12` req 100 & `P3_PAL_01` seq 39)
// =============================================================================
#[test]
fn test_r10_ally_passthrough_pathfinding_and_replays() {
    // 1. Synthetic corridor: mover at (5,6), friendly ally at (6,6), static obstacles at (5,7),(6,7),(5,5),(6,5)
    //    so the ONLY path to (7,6) goes straight through friendly ally (6,6)!
    let wall_tiles = vec![
        json!([5, 7, 0, 0, 1, 0, 0]),
        json!([6, 7, 0, 0, 1, 0, 0]),
        json!([5, 5, 0, 0, 1, 0, 0]),
        json!([6, 5, 0, 0, 1, 0, 0]),
        json!([7, 7, 0, 0, 1, 0, 0]),
        json!([7, 5, 0, 0, 1, 0, 0]),
    ];
    let mover = r10_actor(100, 0, 5, 6);
    let ally = r10_actor(101, 0, 6, 6);
    let far_foe = r10_actor(200, 1, 14, 6);
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![mover.clone(), ally.clone(), far_foe.clone()], wall_tiles.clone(), vec![], 2),
        10210,
    )
    .unwrap();
    let rg = compute_reachable(&st, ruid, 9);
    let t_ally = tile_at(&st, 6, 6);
    let t_dest = tile_at(&st, 7, 6);
    assert_eq!(
        (rg.best_ap[t_dest as usize], rg.best_fat[t_dest as usize]),
        (4, 8),
        "must walk straight through unengaged ally (6,6) to reach (7,6) in 2 steps (4 AP, 8 Fat)"
    );
    assert_eq!(
        rg.best_ap[t_ally as usize], 999,
        "occupied ally tile must NEVER be marked as a valid stopping destination in best_ap"
    );
    assert!(
        !rg.reachable[..rg.n_reach].contains(&t_ally),
        "occupied ally tile must NEVER appear in rg.reachable"
    );

    // 1b. Reduced-AP movement (1 AP per flat step via EFF_INFUSED): same 2-step pass-through route costs
    //     2 AP / 8 Fat -> MUST be reachable with max_ap=2 (matching max_ap=3), unreachable with max_ap=1,
    //     and ally tile (6,6) must NEVER become a valid stopping destination at any max_ap!
    let mut st_1ap = st.clone();
    st_1ap.actors[ruid].effects |= EFF_INFUSED;
    let rg_1ap_2 = compute_reachable(&st_1ap, ruid, 2);
    let rg_1ap_3 = compute_reachable(&st_1ap, ruid, 3);
    let rg_1ap_1 = compute_reachable(&st_1ap, ruid, 1);
    assert_eq!(
        (rg_1ap_2.best_ap[t_dest as usize], rg_1ap_2.best_fat[t_dest as usize]),
        (2, 8),
        "1-AP reduced-cost step must pass through unengaged ally (6,6) to reach (7,6) at max_ap=2 (2 AP, 8 Fat)"
    );
    assert_eq!(
        (rg_1ap_3.best_ap[t_dest as usize], rg_1ap_3.best_fat[t_dest as usize]),
        (2, 8),
        "max_ap=3 must yield the exact same (2 AP, 8 Fat) as max_ap=2 without fixed +2 AP threshold contradiction"
    );
    assert_eq!(
        rg_1ap_1.best_ap[t_dest as usize], 999,
        "1 AP is insufficient to cross ally (6,6) AND step onto (7,6)"
    );
    for (cap, grid) in [(1, &rg_1ap_1), (2, &rg_1ap_2), (3, &rg_1ap_3)] {
        assert_eq!(
            grid.best_ap[t_ally as usize], 999,
            "occupied ally tile must NEVER be stoppable even under 1-AP reduced cost (max_ap={cap})"
        );
        assert!(
            !grid.reachable[..grid.n_reach].contains(&t_ally),
            "occupied ally tile must NEVER appear in reachable under 1-AP reduced cost (max_ap={cap})"
        );
    }
    let bp_src = std::fs::read_to_string(
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../rules/perks/mod_bg_unique_perks/autopilot/backline_and_pets.nut"),
    )
    .unwrap();
    assert!(
        !bp_src.contains("nextAP + 2 > moveAP"),
        "backline_and_pets.nut must not hardcode a fixed +2 AP remainder for ally pass-through"
    );

    // 1c. Low-AP fire-tile escape exception (`policy/candidates/movement.rs`):
    //     - Standing in fire at (5,6) with `ap=2` + `EFF_INFUSED` (1 AP/step through ally (6,6) -> (7,6)):
    //       MUST generate `MOVE_RETREAT_KIND (47)` to (7,6) in both unpruned & pruned candidate sets!
    //     - Same state WITHOUT fire on (5,6) (`ap=2`): MUST NOT unlock generic low-AP movement candidates!
    //     - Same state WITH fire on (5,6) & `ap=2` WITHOUT `EFF_INFUSED` (path costs 4 AP > 2 AP):
    //       MUST NOT generate unreachable move candidates (judges by actual path cost)!
    let mut st_fire2 = st_1ap.clone();
    let t_start = tile_at(&st_fire2, 5, 6) as usize;
    let t_w46 = tile_at(&st_fire2, 4, 6) as usize;
    let t_w47 = tile_at(&st_fire2, 4, 7) as usize;
    st_fire2.actors[ruid].ap = 2;
    // Wall off (4,6)/(4,7) on the left of (5,6) so passing through ally (6,6) -> (7,6) is the ONLY escape!
    std::sync::Arc::make_mut(&mut st_fire2.map).static_blocked[t_w46] = 1;
    std::sync::Arc::make_mut(&mut st_fire2.map).static_blocked[t_w47] = 1;
    st_fire2.fire_tile_turns[t_start] = 2;
    let c_fire2_unp = generate_candidates_unpruned_rs(&st_fire2, ruid);
    let c_fire2_prn = generate_candidates_rs(&st_fire2, ruid, 32);
    assert!(
        c_fire2_unp.iter().any(|c| c.kind == MOVE_RETREAT_KIND && c.dest_tile == t_dest),
        "standing in fire with 2 AP must emit unpruned fire-escape MOVE_RETREAT_KIND to (7,6) via ally pass-through"
    );
    assert!(
        c_fire2_prn.iter().any(|c| c.kind == MOVE_RETREAT_KIND && c.dest_tile == t_dest),
        "standing in fire with 2 AP must preserve fire-escape MOVE_RETREAT_KIND in pruned candidates"
    );

    let mut st_nofire2 = st_fire2.clone();
    st_nofire2.fire_tile_turns[t_start] = 0;
    let c_nofire2_unp = generate_candidates_unpruned_rs(&st_nofire2, ruid);
    assert!(
        !c_nofire2_unp.iter().any(|c| matches!(c.kind, 15 | 16 | MOVE_ENGAGE_KIND | MOVE_RETREAT_KIND | MOVE_SCREEN_KIND | MOVE_ANTI_CHARGE_KIND | MOVE_OCCUPY_CORPSE_KIND)),
        "NOT standing in fire with 2 AP must still keep generic low-AP movement locked"
    );

    let mut st_fire2_unreach = st.clone();
    st_fire2_unreach.actors[ruid].ap = 2;
    std::sync::Arc::make_mut(&mut st_fire2_unreach.map).static_blocked[t_w46] = 1;
    std::sync::Arc::make_mut(&mut st_fire2_unreach.map).static_blocked[t_w47] = 1;
    st_fire2_unreach.fire_tile_turns[t_start] = 2;
    let c_fire2_unreach = generate_candidates_unpruned_rs(&st_fire2_unreach, ruid);
    assert!(
        !c_fire2_unreach.iter().any(|c| c.kind == MOVE_RETREAT_KIND && c.dest_tile == t_dest),
        "standing in fire with 2 AP when pass-through path costs 4 AP must NOT emit unreachable (7,6)"
    );

    // 2. Hostile unit at (6,6) STILL blocks movement completely!
    let foe_blk = r10_actor(201, 1, 6, 6);
    let (st_e, ruid_e, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![mover.clone(), foe_blk], wall_tiles.clone(), vec![], 2),
        10211,
    )
    .unwrap();
    let rg_e = compute_reachable(&st_e, ruid_e, 9);
    let t_dest_e = tile_at(&st_e, 7, 6) as usize;
    assert_eq!(rg_e.best_ap[t_dest_e], 999, "must NEVER walk through an enemy unit");

    // 3. Ally at (6,6) pinned in hostile ZoC (enemy at (7,7) unblocked adjacent to (6,6)) CANNOT be walked through!
    let mut wall_zoc = wall_tiles;
    wall_zoc.retain(|t| !(t[0] == 7 && t[1] == 7));
    let foe_pin = r10_actor(202, 1, 7, 7); // adjacent to (6,6) on even x=6? Wait: even x=6 neighbors include (7,6),(7,5),(6,7),(6,5),(5,5),(5,6); place at (7,5) unblocked!
    wall_zoc.retain(|t| !(t[0] == 7 && t[1] == 5));
    let mut foe_pin_zoc = foe_pin;
    foe_pin_zoc["x"] = json!(7);
    foe_pin_zoc["y"] = json!(5);
    let (st_z, ruid_z, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![mover, ally, foe_pin_zoc], wall_zoc, vec![], 2),
        10212,
    )
    .unwrap();
    let rg_z = compute_reachable(&st_z, ruid_z, 9);
    let t_dest_z = tile_at(&st_z, 7, 6) as usize;
    assert_eq!(
        rg_z.best_ap[t_dest_z], 999,
        "must NOT pass through an ally standing in enemy ZoC"
    );

    // 4. Real capture replay #1: G885_MIR_12 req 100 (req_seq=98), actor 17091 (13,16)->(16,17) = 6 AP, 12 Fat!
    if let Some(rec) = load_diff_req_seq("g885/live_ab/G885_MIR_12/diff.jsonl", 98) {
        let (st_m, ruid_m, _) =
            parse_live_public_json_with_skill_maps(&rec["live"].to_string(), 10213).unwrap();
        let rg_m = compute_reachable(&st_m, ruid_m, 9);
        let dst = tile_at(&st_m, 16, 17) as usize;
        assert_eq!(
            (rg_m.best_ap[dst], rg_m.best_fat[dst]),
            (6, 12),
            "G885_MIR_12 req 100 replay must match live 6 AP / 12 Fat via ally pass-through"
        );
    }

    // 5. Real capture replay #2: P3_PAL_01_baseline req_seq=39, actor 141675 (12,17)->(12,19) = 4 AP, 8 Fat!
    if let Some(rec2) = load_diff_req_seq(
        "g88_fixed_time/phase3/live_ab/P3_PAL_01_baseline_6a629c4/diff.jsonl",
        39,
    ) {
        let (st_p, ruid_p, _) =
            parse_live_public_json_with_skill_maps(&rec2["live"].to_string(), 10214).unwrap();
        let rg_p = compute_reachable(&st_p, ruid_p, 9);
        let dst2 = tile_at(&st_p, 12, 19) as usize;
        assert_eq!(
            (rg_p.best_ap[dst2], rg_p.best_fat[dst2]),
            (4, 8),
            "P3_PAL_01_baseline seq 39 replay must match live 4 AP / 8 Fat via ally pass-through"
        );
    }
}

#[test]
fn test_g885_shieldwall_reach2_polearm_threat_and_softer_decoy_suppression() {
    // Subcase A: Shieldbearer (mdef=35) at (6,6) adjacent to Enemy Pikeman (max_r=2) at (6,7),
    // while our softer Billman (mdef=10) stands at (6,5) — 2 tiles from Enemy Pikeman!
    // Enemy Pikeman prefers the much softer mdef=10 target in its 2-tile envelope -> suppress Shieldwall!
    let mut sh = r10_actor(101, 0, 6, 6);
    sh["hasSh"] = json!(true);
    sh["shM"] = json!(15);
    sh["mdef"] = json!(35);
    sh["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 5, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut soft_pole = r10_actor(102, 0, 6, 5);
    soft_pole["mdef"] = json!(10);
    let mut e_pike = r10_actor(201, 1, 6, 7);
    e_pike["pAp"] = json!(5);
    e_pike["pMaxR"] = json!(2);
    e_pike["skSlots"] = json!([["actives.impale", 5, 12, 1, 2, 10, 9, 100, 0, 30, 137]]);
    let e_far1 = r10_actor(202, 1, 12, 6);
    let e_far2 = r10_actor(203, 1, 12, 7);
    let e_far3 = r10_actor(204, 1, 12, 8);
    let (st_decoy, ruid_decoy, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![sh.clone(), soft_pole, e_pike.clone(), e_far1.clone(), e_far2.clone(), e_far3.clone()], vec![], vec![], 2),
        10301,
    )
    .unwrap();
    let foes_a: Vec<usize> = (0..st_decoy.n_actors).filter(|&i| st_decoy.actors[i].side == 1).collect();
    assert!(
        is_low_value_shieldwall_rs(&st_decoy, ruid_decoy, &foes_a, 1),
        "Shieldbearer facing 2-tile polearm that can strike a much softer mdef=10 ally at dist 2 must skip Shieldwall"
    );
    let cands_decoy = generate_candidates_rs(&st_decoy, ruid_decoy, 32);
    assert!(
        !cands_decoy.iter().any(|c| c.kind == 5),
        "Shieldwall (kind=5) must be suppressed when 2-tile enemy has much softer decoy in 2-tile reach"
    );

    // Subcase B: Wounded 0-ZoC Shieldbearer (mdef=28, hp=50/100) at (6,5), Royal Knight (mdef=50) at (6,6),
    // and Enemy Pikeman (max_r=2) at (6,7) engaged with Royal Knight. Here OUR Shieldbearer at dist 2 IS the softest target!
    let mut sh_back = sh;
    sh_back["x"] = json!(6);
    sh_back["y"] = json!(5);
    sh_back["mdef"] = json!(28);
    sh_back["hp"] = json!(50);
    let mut knight = r10_actor(103, 0, 6, 6);
    knight["hasSh"] = json!(true);
    knight["mdef"] = json!(50);
    let (st_threat, ruid_threat, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![sh_back, knight, e_pike, e_far1, e_far2, e_far3], vec![], vec![], 2),
        10302,
    )
    .unwrap();
    let foes_b: Vec<usize> = (0..st_threat.n_actors).filter(|&i| st_threat.actors[i].side == 1).collect();
    let (imm_m, _) = shieldwall_precontact_threat(&st_threat, ruid_threat, &foes_b);
    assert!(imm_m, "Engaged 2-tile polearm at dist 2 without softer decoy must register imminent melee threat");
    assert!(
        !is_low_value_shieldwall_rs(&st_threat, ruid_threat, &foes_b, 0),
        "0-ZoC Shieldbearer who is the softest target in an enemy polearm's 2-tile reach must allow Shieldwall"
    );
    let cands_threat = generate_candidates_rs(&st_threat, ruid_threat, 32);
    assert!(
        cands_threat.iter().any(|c| c.kind == 5),
        "Shieldwall (kind=5) must be offered against dedicated 2-tile polearm threat"
    );
}

#[test]
fn test_g885_greatsword_va_2step_5ap_attack_and_opening_surround_wait() {
    // Subcase A: 2H Greatsword with Vigorous Assault (`hasVA=true`) & 6-AP `overhead_strike` at (6,6), enemy at (6,9) (dist=3).
    // Walking 2 tiles to (6,8) costs 4 AP (leaving 5 AP), and Vigorous Assault reduces `overhead_strike` from 6 AP -> 5 AP!
    let mut gs_va = r10_actor(101, 0, 6, 6);
    gs_va["is2H"] = json!(true);
    gs_va["hasVA"] = json!(true);
    gs_va["mdef"] = json!(20);
    gs_va["pAp"] = json!(6);
    gs_va["skSlots"] = json!([
        ["actives.overhead_strike", 6, 12, 1, 1, 5, 9, 100, 0, 25, 163]
    ]);
    let mut e_front = r10_actor(201, 1, 6, 9);
    e_front["turnDone"] = json!(1);
    let (mut st_va, ruid_va, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![gs_va.clone(), e_front.clone()], vec![], vec![], 1),
        10303,
    )
    .unwrap();
    let t_step2 = tile_at(&st_va, 6, 8);
    let cands_va = generate_candidates_rs(&st_va, ruid_va, 32);
    let sa_cand = cands_va
        .iter()
        .copied()
        .find(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == t_step2)
        .expect("Vigorous Assault 2H Greatsword must generate 2-step + 5-AP overhead_strike STEP_AND_ATTACK_KIND");
    assert_eq!(execute_candidate_rs(&mut st_va, ruid_va, &sa_cand, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(st_va.actors[ruid_va].tile, t_step2);
    assert_eq!(st_va.actors[ruid_va].ap, 0, "4 AP move + 5 AP Vigorous Assault overhead_strike must spend all 9 AP");

    // Subcase B: 2H Greatsword WITHOUT Vigorous Assault (6-AP `overhead_strike`) in Round 1 with unacted allied Shieldbearer nearby:
    // walking 2 tiles to (6,8) leaves 5 AP < 6 AP (0 attacks) into enemy ZoC ahead of unengaged shields -> must NOT walk into ZoC
    // with 0 attacks, and MUST elevate Wait (`prio_q = 86`) so teammates can engage & build surround (`合围`) first!
    let mut gs_no_va = gs_va;
    gs_no_va["hasVA"] = json!(false);
    let mut sh_ally = r10_actor(102, 0, 5, 6);
    sh_ally["hasSh"] = json!(true);
    sh_ally["turnDone"] = json!(0);
    let e_far = r10_actor(202, 1, 12, 9);
    let (st_wait, ruid_wait, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![gs_no_va, sh_ally, e_front, e_far], vec![], vec![], 1),
        10304,
    )
    .unwrap();
    let t_step2_w = tile_at(&st_wait, 6, 8);
    let cands_wait = generate_candidates_rs(&st_wait, ruid_wait, 32);
    assert!(
        !cands_wait.iter().any(|c| c.kind == MOVE_ENGAGE_KIND && c.dest_tile == t_step2_w),
        "6-AP 2H Greatsword without VA must NOT walk 2 tiles into R1 enemy ZoC with 0 attacks ahead of unengaged shieldbearers"
    );
    let wait_c = cands_wait
        .iter()
        .find(|c| c.kind == 1)
        .expect("2H Greatsword must offer Wait for teammate surround");
    assert!(
        wait_c.prio_q >= 86,
        "2H Greatsword Wait-for-surround priority must be elevated to >= 86 (got {})",
        wait_c.prio_q
    );
}

#[test]
fn test_g885_greatsword_passing_step_blocks_crossbow_encirclement_allows_escape() {
    // Build a midgame pocket on (6,6): stepping via `rf_passing_step` to (6,7) tags an Enemy Crossbowman at (6,8)
    // while keeping Enemy Frontliner adjacent and entering Enemy Pikeman's 2-tile reach at (6,9) -> encirclement pocket!
    let mut gs = r10_actor(101, 0, 6, 6);
    gs["is2H"] = json!(true);
    gs["mdef"] = json!(20);
    gs["pAp"] = json!(6);
    gs["psReady"] = json!(true);
    gs["skSlots"] = json!([
        ["actives.overhead_strike", 6, 12, 1, 1, 5, 9, 100, 0, 25, 163],
        ["actives.rf_passing_step", 0, 6, 1, 1, 0, 8, 100, 0, 0, 0]
    ]);
    let ally_far = r10_actor(102, 0, 3, 6);
    // Probe map to find a shared neighbor of (6,6) and (6,7) for the Enemy Frontliner
    let (probe, _, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![gs.clone(), r10_actor(299, 1, 10, 10)], vec![], vec![], 4),
        10305,
    )
    .unwrap();
    let t66 = tile_at(&probe, 6, 6) as usize;
    let t67 = tile_at(&probe, 6, 7) as usize;
    let shared_front_t = probe.map.neighbors[t66]
        .iter()
        .copied()
        .find(|&nb| nb >= 0 && probe.map.tile_dist(nb, t67 as i16) == 1)
        .expect("shared neighbor of (6,6) and (6,7)") as usize;
    let fx = probe.map.pos_x[shared_front_t] as i32;
    let fy = probe.map.pos_y[shared_front_t] as i32;

    let e_front = r10_actor(201, 1, fx, fy);
    let mut e_xbow = r10_actor(202, 1, 6, 8);
    e_xbow["isRanged"] = json!(true);
    e_xbow["hasNim"] = json!(true);
    e_xbow["hp"] = json!(60);
    e_xbow["hpMax"] = json!(60);
    e_xbow["bArm"] = json!(50);
    e_xbow["bArmMax"] = json!(50);
    e_xbow["hArm"] = json!(40);
    e_xbow["hArmMax"] = json!(40);
    e_xbow["pAp"] = json!(3);
    e_xbow["pMaxR"] = json!(6);
    e_xbow["skSlots"] = json!([["actives.shoot_bolt", 3, 4, 1, 6, 15, 13, 100, 0, 50, 137]]);
    let mut e_pike = r10_actor(203, 1, 6, 9);
    e_pike["pAp"] = json!(5);
    e_pike["pMaxR"] = json!(2);
    e_pike["skSlots"] = json!([["actives.impale", 5, 12, 1, 2, 10, 9, 100, 0, 30, 137]]);
    let e_extra = r10_actor(204, 1, 11, 8);

    let (st_trap, ruid_trap, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![gs.clone(), ally_far.clone(), e_front.clone(), e_xbow.clone(), e_pike.clone(), e_extra.clone()], vec![], vec![], 4),
        10306,
    )
    .unwrap();
    let t_trap = tile_at(&st_trap, 6, 7);
    let cands_trap = generate_candidates_rs(&st_trap, ruid_trap, 32);
    assert!(
        !cands_trap.iter().any(|c| c.kind == PASSING_STEP_KIND && c.dest_tile == t_trap),
        "2H Greatsword must NOT use Passing Step to tag a healthy Nimble Crossbowman inside a melee+polearm encirclement pocket"
    );

    // Lethal encirclement breakout check: if the adjacent Frontliner in that exact pocket is critically wounded (18 HP)
    // and our 2H Greatsword has 9 AP to immediately swing and one-shot kill him (reducing attackers 2 -> 1), ALLOW Passing Step!
    let mut e_front_low = e_front.clone();
    e_front_low["hp"] = json!(18);
    e_front_low["bArm"] = json!(0);
    let (st_kill_break, ruid_kb, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![gs.clone(), ally_far.clone(), e_front_low, e_xbow, e_pike, e_extra.clone()], vec![], vec![], 4),
        10308,
    )
    .unwrap();
    let cands_kb = generate_candidates_rs(&st_kill_break, ruid_kb, 32);
    assert!(
        cands_kb.iter().any(|c| c.kind == PASSING_STEP_KIND && c.dest_tile == t_trap),
        "2H Greatsword with AP to one-shot kill an adjacent foe and break the encirclement MUST be allowed Passing Step"
    );

    // Defensive escape check: when surrounded by 2 melee foes at (6,6) (`e_front` + `e_second` at (6,7)),
    // stepping away to an outer 1-ZoC tile (`nz=1 < my_zoc=2`, 0 polearms) MUST remain allowed!
    let e_second = r10_actor(205, 1, 6, 7);
    let (st_esc, ruid_esc, _) = parse_live_public_json_with_skill_maps(
        &r10_payload(vec![gs, ally_far, e_front, e_second, e_extra], vec![], vec![], 4),
        10307,
    )
    .unwrap();
    let cands_esc = generate_candidates_rs(&st_esc, ruid_esc, 32);
    assert!(
        cands_esc.iter().any(|c| c.kind == PASSING_STEP_KIND),
        "Defensive Passing Step escaping a 2-ZoC surround down to 1-ZoC must remain allowed"
    );
}

#[test]
fn test_g885_crossbow_no_r1_overretreat_and_midgame_row2_advance() {
    let make_xbow = |id: i32, x: i32, y: i32, ap: i32| -> Value {
        let mut xb = r10_actor(id, 0, x, y);
        xb["ap"] = json!(ap);
        xb["apMax"] = json!(9);
        xb["isRng"] = json!(true);
        xb["isXbow"] = json!(true);
        xb["isLoad"] = json!(true);
        xb["ammo"] = json!(9);
        xb["rsk"] = json!(85);
        xb["pAp"] = json!(3);
        xb["pMinR"] = json!(1);
        xb["pMaxR"] = json!(6);
        xb["idealR"] = json!(6);
        xb["hasBull"] = json!(true);
        xb["hasTTR"] = json!(true);
        xb["mvC"] = json!([2, 4, 2, 4, 3, 10]);
        xb["skSlots"] = json!([
            ["actives.shoot_bolt", 3, 5, 1, 6, 15, 13, 100, 100, 50, 204],
            ["actives.reload_bolt", 4, 15, 0, 0, 0, 8, 100, 0, 0, 0]
        ]);
        xb
    };
    let make_shield_ally = |id: i32, x: i32, y: i32| -> Value {
        let mut sh = r10_actor(id, 0, x, y);
        sh["hasSh"] = json!(true);
        sh["shMDef"] = json!(20);
        sh["shRDef"] = json!(15);
        sh["shCond"] = json!(48);
        sh["bArm"] = json!(240);
        sh["bArmMax"] = json!(240);
        sh["hArm"] = json!(210);
        sh["hArmMax"] = json!(210);
        sh
    };
    let make_enemy_xbow = |id: i32, x: i32, y: i32| -> Value {
        let mut ex = r10_actor(id, 1, x, y);
        ex["isRng"] = json!(true);
        ex["isXbow"] = json!(true);
        ex["isLoad"] = json!(true);
        ex["ammo"] = json!(9);
        ex["pAp"] = json!(3);
        ex["pMinR"] = json!(1);
        ex["pMaxR"] = json!(6);
        ex["skSlots"] = json!([["actives.shoot_bolt", 3, 5, 1, 6, 15, 13, 100, 100, 50, 204]]);
        ex
    };

    // 1. Round 1 Opening: Screened Crossbowman at (4,6) behind Shieldbearers at (6,6)&(6,7),
    //    facing enemies + 2 enemy Arbalesters at x=12..13, with a +1 rear hill 3 hexes back at (1,6).
    //    Must NOT retreat onto the distant rear hill via MOVE_COVER_KIND or REGIME_COVER_SCREEN!
    {
        let xb_r1 = make_xbow(100, 4, 6, 9);
        let sh1 = make_shield_ally(101, 6, 6);
        let sh2 = make_shield_ally(102, 6, 7);
        let sh3 = make_shield_ally(103, 6, 5);
        let ef1 = r10_actor(201, 1, 12, 6);
        let ex1 = make_enemy_xbow(202, 13, 5);
        let ex2 = make_enemy_xbow(203, 13, 7);
        let rear_hills = vec![
            json!([1, 6, 1, 0, 0, 0, 0]),
            json!([1, 7, 1, 0, 0, 0, 0]),
        ];
        let (mut st_r1, ruid_r1, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![xb_r1, sh1, sh2, sh3, ef1, ex1, ex2], rear_hills, vec![], 1),
            10401,
        )
        .unwrap();
        let cands_r1 = generate_candidates_rs(&st_r1, ruid_r1, 32);
        assert!(
            !cands_r1.iter().any(|c| c.kind == 15 && st_r1.map.pos_x[c.dest_tile as usize] <= 2),
            "Crossbowman in R1 must NOT generate move_cover onto a distant rear hill out of range: {:?}",
            cands_r1
        );
        let start_tile = st_r1.actors[ruid_r1].tile;
        let res_r1 = step_actor_regime(&mut st_r1, ruid_r1, REGIME_COVER_SCREEN);
        assert_eq!(res_r1, 2, "Screened R1 Crossbowman out of range must Wait instead of retreating");
        assert_eq!(st_r1.actors[ruid_r1].tile, start_tile, "Screened R1 Crossbowman must not pull back under REGIME_COVER_SCREEN");
    }

    // 2. Midgame Rear-Hill Descent Into Row-2 (`mv_ap = 5`: 3 AP downhill + 2 AP flat + 3 AP bolt = 8 AP <= 9 AP):
    //    Crossbowman on +1 hill at (3,6), engaged Shieldbearer at (6,6), ZoC-pinned enemy at (7,6) (ally-obstructed!).
    //    Must unlock 5-AP `STEP_AND_ATTACK_KIND` onto Row-2 (5,6) outranking the ally-obstructed hill shot,
    //    and `step_actor_regime` must descend off the hill into Row-2 before firing!
    {
        let xb_hill = make_xbow(100, 3, 6, 9);
        let sh_eng = make_shield_ally(101, 6, 6);
        let sh_wing = make_shield_ally(102, 6, 7);
        let foe_pin = r10_actor(201, 1, 7, 6);
        let hill_tiles = vec![json!([3, 6, 1, 0, 0, 0, 0])];
        let (mut st_hill, ruid_h, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![xb_hill, sh_eng, sh_wing, foe_pin], hill_tiles, vec![], 4),
            10402,
        )
        .unwrap();
        let t_row2 = tile_at(&st_hill, 5, 6);
        assert_eq!(find_ranged_cover_blocker(&st_hill, ruid_h, 3), Some(1));
        assert_eq!(find_ranged_cover_blocker_from(&st_hill, ruid_h, t_row2, 3), None);

        let cands_h = generate_candidates_rs(&st_hill, ruid_h, 32);
        let p_sa_r2 = cands_h
            .iter()
            .find(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == t_row2 && c.target_uid == 3)
            .map(|c| c.prio_q)
            .expect("5-AP downhill Row-2 step_and_attack must be generated");
        let p_blk_stand = cands_h
            .iter()
            .find(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 3)
            .map(|c| c.prio_q)
            .expect("standing shot still retained");
        assert!(
            p_sa_r2 > p_blk_stand,
            "Unobstructed Row-2 step_and_attack ({p_sa_r2}) must outrank ally-obstructed rear-hill shot ({p_blk_stand})"
        );

        let res_h1 = step_actor_regime(&mut st_hill, ruid_h, REGIME_DEFAULT);
        assert_eq!(res_h1, 1);
        let landed_h = st_hill.actors[ruid_h].tile;
        assert_eq!(
            st_hill.map.levels[landed_h as usize], 0,
            "Base policy must descend off ally-obstructed +1 rear hill onto flat Row-2"
        );
        assert_eq!(
            st_hill.map.tile_dist(landed_h, st_hill.actors[3].tile), 2,
            "Base policy must advance to dist-2 Row-2 shooting range"
        );
        assert!(
            st_hill.map.tile_dist(landed_h, st_hill.actors[1].tile) == 1
                || st_hill.map.tile_dist(landed_h, st_hill.actors[2].tile) == 1,
            "Base policy must stand directly behind an engaged frontline ally (d=1)"
        );
        assert_eq!(
            find_ranged_cover_blocker(&st_hill, ruid_h, 3), None,
            "Row-2 shoulder-shoot position must have zero allied cover obstruction"
        );
    }

    // 3. Far Rear Hill (`>= 4` hexes behind engaged allies at (2,6) L1 -> engaged ally at (6,6), enemy at (7,6)):
    //    Single 5-AP move cannot reach (5,6) directly, so multi-turn Row-2 approach bridge MUST emit forward `move_cover`!
    {
        let xb_far = make_xbow(100, 2, 6, 9);
        let sh_eng = make_shield_ally(101, 6, 6);
        let sh_wing = make_shield_ally(102, 6, 7);
        let foe_pin = r10_actor(201, 1, 7, 6);
        let hill_tiles = vec![json!([2, 6, 1, 0, 0, 0, 0])];
        let (st_far, ruid_f, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![xb_far, sh_eng, sh_wing, foe_pin], hill_tiles, vec![], 5),
            10403,
        )
        .unwrap();
        let cands_f = generate_candidates_rs(&st_far, ruid_f, 32);
        assert!(
            cands_f.iter().any(|c| c.kind == 15 && st_far.map.pos_x[c.dest_tile as usize] > 2),
            "Crossbowman stranded 4 hexes behind engaged frontline on a rear hill must receive forward Row-2 approach move_cover: {:?}",
            cands_f
        );
    }

    // 4. Leftover 2-AP Post-Shot+Reload Free Step: Crossbowman at (4,6) with 2 AP left after Shoot(3)+Reload(4)
    //    behind engaged ally at (6,6) & pinned enemy at (7,6) must step 1 hex forward into Row-2 (5,6)!
    {
        let xb_2ap = make_xbow(100, 4, 6, 2);
        let sh_eng = make_shield_ally(101, 6, 6);
        let sh_wing = make_shield_ally(102, 6, 7);
        let foe_pin = r10_actor(201, 1, 7, 6);
        let (mut st_2ap, ruid_2, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![xb_2ap, sh_eng, sh_wing, foe_pin], vec![], vec![], 3),
            10404,
        )
        .unwrap();
        let t_row2 = tile_at(&st_2ap, 5, 6);
        let cands_2 = generate_candidates_rs(&st_2ap, ruid_2, 32);
        assert!(
            cands_2.iter().any(|c| c.kind == 15 && c.dest_tile == t_row2),
            "Crossbowman with leftover 2 AP must generate 1-hex Row-2 forward move_cover onto (5,6): {:?}",
            cands_2
        );
        let res_2 = step_actor_regime(&mut st_2ap, ruid_2, REGIME_DEFAULT);
        assert_eq!(res_2, 1);
        let landed_2 = st_2ap.actors[ruid_2].tile;
        assert_eq!(
            st_2ap.map.tile_dist(landed_2, st_2ap.actors[3].tile), 2,
            "Base policy must use leftover 2 AP to step into dist-2 Row-2"
        );
        assert!(
            st_2ap.map.tile_dist(landed_2, st_2ap.actors[1].tile) == 1
                || st_2ap.map.tile_dist(landed_2, st_2ap.actors[2].tile) == 1,
            "Leftover 2-AP step must dock directly behind an engaged frontline ally"
        );
    }

    // 5. Safe Row-2 Anchor Retention (no Row-2 -> Row-3 oscillation):
    //    Once already in safe Row-2 at (5,6) behind engaged ally (6,6) with unobstructed dist-2 shot on pinned enemy (7,6),
    //    must NOT generate backward Row-3 `STEP_AND_ATTACK_KIND` onto (4,6) to shoot that same target!
    {
        let xb_in_r2 = make_xbow(100, 5, 6, 9);
        let sh_eng = make_shield_ally(101, 6, 6);
        let sh_wing = make_shield_ally(102, 6, 7);
        let foe_pin = r10_actor(201, 1, 7, 6);
        let (st_r2_hold, ruid_r2h, _) = parse_live_public_json_with_skill_maps(
            &r10_payload(vec![xb_in_r2, sh_eng, sh_wing, foe_pin], vec![], vec![], 6),
            10405,
        )
        .unwrap();
        let cands_r2h = generate_candidates_rs(&st_r2_hold, ruid_r2h, 32);
        assert!(
            !cands_r2h.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND
                && c.target_uid == 3
                && st_r2_hold.map.tile_dist(c.dest_tile, st_r2_hold.actors[3].tile) > 2),
            "Crossbowman already in safe Row-2 must not emit backward Row-3 step_and_attack on the same unobstructed target: {:?}",
            cands_r2h
        );
    }
}
