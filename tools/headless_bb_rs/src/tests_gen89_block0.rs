//! Gen 89 Block 0 regression & real live-capture replay test suite:
//!   - 0.1(A): Low-AP fire-tile escape narrow final-selection rule (3 scenarios x 5 seeds)
//!   - 0.1(B): Pale Sovereign non-enemy-necro corpse-occupy suppression & -1.5 tie-break only
//!   - #121/#122: AoE swing 3-tile sector, zero friendly fire, exact slot AP/Fat & 5-frame replay
//!   - #123: Unhold `actives.sweep_zoc` separation, standalone active sweep & 369-frame replay
//!   - #124: Undead Wardog & Warhound unleash + 30-column corpse resurrection
//!   - #125/#126: `mod_undead_curse` `UC_IsDeathless` shared HP/Fat pool & all 8 `actives.uc_*` skills
//!   - #127: Negative initiative unbaking, monotonic recovery & 24-frame historical replay
//!   - #114: Bag Throw Net 2H fallback (`P3_PAL_01` req 44) & 3-way `bagNetC` quote semantics

use crate::combat::*;
use crate::hex::compute_reachable;
use crate::plan_b_eval::{decide_plan_b_on_state, is_pure_move_cand_kind, PlanBDecisionConfig};
use crate::policy::*;
use crate::state::*;
use serde_json::{json, Value};
use std::path::PathBuf;

const WAIT_KIND: u8 = 1;
const RECOVER_KIND: u8 = 2;
const THROW_NET_KIND: u8 = 6;

fn tile_at(b: &FlatBattleState, x: i32, y: i32) -> i16 {
    for t in 0..b.map.n_tiles {
        if b.map.pos_x[t] as i32 == x && b.map.pos_y[t] as i32 == y {
            return t as i16;
        }
    }
    panic!("tile ({x},{y}) not found in map (n_tiles={})", b.map.n_tiles);
}

fn g89_actor(id: i32, side: i32, x: i32, y: i32) -> Value {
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
        "pFat": 10,
        "pMaxR": 1,
        "turnDone": 0
    })
}

fn g89_payload(actors: Vec<Value>, tiles: Vec<Value>, corpses: Vec<Value>, round: i32) -> String {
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

/// Load a non-macro, non-healthcheck decision record by `req_seq` from a `diff.jsonl` capture.
fn load_diff_non_macro_req_seq(rel_path: &str, req_seq: i64) -> Option<Value> {
    let p = claude_project_dir().join(rel_path);
    if !p.exists() {
        return None;
    }
    let txt = std::fs::read_to_string(&p).ok()?;
    for line in txt.lines() {
        let Ok(v) = serde_json::from_str::<Value>(line) else {
            continue;
        };
        if v.get("mode_macro").and_then(|x| x.as_bool()).unwrap_or(false) {
            continue;
        }
        let root_id = v
            .get("live")
            .and_then(|l| l.get("rootId"))
            .and_then(|x| x.as_i64())
            .unwrap_or(-1);
        if root_id == 10 {
            continue;
        }
        if v.get("req_seq").and_then(|x| x.as_i64()) == Some(req_seq) {
            return Some(v);
        }
    }
    None
}

fn cpu_puct_cfg(seed: u64) -> PlanBDecisionConfig {
    let mut cfg = PlanBDecisionConfig::default();
    cfg.budget_ms = 200;
    cfg.max_sims = 24;
    cfg.n_beliefs = 4;
    cfg.mode_macro = false;
    cfg.ranker_ready = false;
    cfg.use_internal_nn_priors = false;
    cfg.scale_dynamic_budget = false;
    cfg.enable_fast_screen = false;
    cfg.rng_seed = seed;
    cfg
}

// =============================================================================
// 1. Step 0.1(A): Low-AP Fire Escape Final Selection (3 Scenarios x 5 Seeds)
// =============================================================================
#[test]
fn test_g89_01a_low_ap_fire_escape_three_scenarios_five_seeds() {
    let seeds = [101u64, 202, 303, 404, 505];

    // Scenario 1: 2 AP actor standing on burning tile (5,6) with 1-AP reduced stepping (`infT=2`),
    // completely boxed in by static walls except unengaged ally at (6,6) -> ONLY legal escape is
    // pass-through ally onto non-fire tile (7,6).
    let wall_tiles_s1 = vec![
        json!([4, 6, 0, 0, 1, 0, 0]),
        json!([4, 7, 0, 0, 1, 0, 0]),
        json!([5, 5, 0, 0, 1, 0, 0]),
        json!([5, 7, 0, 0, 1, 0, 0]),
        json!([6, 5, 0, 0, 1, 0, 0]),
        json!([6, 7, 0, 0, 1, 0, 0]),
        json!([7, 5, 0, 0, 1, 0, 0]),
        json!([7, 7, 0, 0, 1, 0, 0]),
    ];
    let mut mover_s1 = g89_actor(100, 0, 5, 6);
    mover_s1["ap"] = json!(2);
    mover_s1["infT"] = json!(2);
    let ally_s1 = g89_actor(101, 0, 6, 6);
    let foe_s1 = g89_actor(200, 1, 14, 6);
    let (mut st_s1, ruid_s1, _) = parse_live_public_json_with_skill_maps(
        &g89_payload(vec![mover_s1, ally_s1, foe_s1], wall_tiles_s1, vec![], 3),
        89011,
    )
    .unwrap();
    let t_start_s1 = tile_at(&st_s1, 5, 6);
    let t_dest_s1 = tile_at(&st_s1, 7, 6);
    st_s1.fire_tile_turns[t_start_s1 as usize] = 2;
    assert_eq!(
        compute_reachable(&st_s1, ruid_s1, 2).best_ap[t_dest_s1 as usize],
        2,
        "Scenario 1 precondition: (7,6) must be reachable in 2 AP via ally pass-through"
    );

    for &seed in &seeds {
        let dec = decide_plan_b_on_state(&st_s1, ruid_s1, &cpu_puct_cfg(seed));
        let eff = dec.materialized_cand.unwrap_or(dec.best_cand);
        assert!(
            is_pure_move_cand_kind(eff.kind),
            "Scenario 1 seed={seed}: expected pure move to escape fire, got kind={} (best={:?}, mat={:?})",
            eff.kind,
            dec.best_cand,
            dec.materialized_cand
        );
        assert_ne!(eff.kind, WAIT_KIND, "Scenario 1 seed={seed}: must NOT choose wait in fire");
        assert_ne!(eff.kind, HOLD_PASS_KIND, "Scenario 1 seed={seed}: must NOT hold_pass in fire");
        assert_eq!(
            eff.dest_tile, t_dest_s1,
            "Scenario 1 seed={seed}: must escape onto pass-through tile (7,6)"
        );
        assert_eq!(
            st_s1.fire_tile_turns[eff.dest_tile as usize], 0,
            "Scenario 1 seed={seed}: destination must not be burning"
        );
    }

    // Scenario 2: 2 AP melee actor on burning tile (5,6), forward attack-direction neighbors
    // toward enemy at (8,6) — namely (6,6) and (6,7) — are ALSO on fire, while retreat tiles
    // (4,6)/(4,7) are safe non-fire tiles. Verify 5/5 escape to a safe non-fire tile even if
    // `base` tries to materialize a forward move.
    let mut mover_s2 = g89_actor(110, 0, 5, 6);
    mover_s2["ap"] = json!(2);
    mover_s2["pAp"] = json!(4);
    let foe_s2 = g89_actor(210, 1, 8, 6);
    let (mut st_s2, ruid_s2, _) = parse_live_public_json_with_skill_maps(
        &g89_payload(vec![mover_s2, foe_s2], vec![], vec![], 3),
        89012,
    )
    .unwrap();
    let t_s2_cur = tile_at(&st_s2, 5, 6);
    for &(fx, fy) in &[(5, 6), (6, 6), (6, 7), (5, 7), (5, 5)] {
        let ft = tile_at(&st_s2, fx, fy) as usize;
        st_s2.fire_tile_turns[ft] = 2;
    }

    for &seed in &seeds {
        let dec = decide_plan_b_on_state(&st_s2, ruid_s2, &cpu_puct_cfg(seed));
        let eff = dec.materialized_cand.unwrap_or(dec.best_cand);
        assert!(
            is_pure_move_cand_kind(eff.kind),
            "Scenario 2 seed={seed}: expected pure move off fire, got kind={} (best={:?}, mat={:?})",
            eff.kind,
            dec.best_cand,
            dec.materialized_cand
        );
        assert_ne!(eff.kind, WAIT_KIND, "Scenario 2 seed={seed}: 0 waits allowed while standing in fire");
        assert_ne!(eff.kind, HOLD_PASS_KIND, "Scenario 2 seed={seed}: 0 hold_pass allowed while standing in fire");
        assert!(
            eff.dest_tile >= 0 && eff.dest_tile != t_s2_cur,
            "Scenario 2 seed={seed}: must vacate burning tile"
        );
        assert_eq!(
            st_s2.fire_tile_turns[eff.dest_tile as usize], 0,
            "Scenario 2 seed={seed}: must NEVER move into another burning tile (dest={})",
            eff.dest_tile
        );
    }

    // Scenario 3: 2 AP actor NOT standing in fire -> 0 generic low-AP pure move candidates.
    let mut st_s3 = st_s2.clone();
    st_s3.fire_tile_turns[t_s2_cur as usize] = 0;
    let cands_s3_unp = generate_candidates_unpruned_rs(&st_s3, ruid_s2);
    let cands_s3_prn = generate_candidates_rs(&st_s3, ruid_s2, 32);
    assert!(
        !cands_s3_unp.iter().any(|c| is_pure_move_cand_kind(c.kind)),
        "Scenario 3: 2 AP actor NOT in fire must emit 0 unpruned generic pure-move candidates"
    );
    assert!(
        !cands_s3_prn.iter().any(|c| is_pure_move_cand_kind(c.kind)),
        "Scenario 3: 2 AP actor NOT in fire must emit 0 pruned generic pure-move candidates"
    );
}

// =============================================================================
// 2. Step 0.1(B): Pale Sovereign No Corpse-Occupy & -1.5 Tie-Break Only
// =============================================================================
#[test]
fn test_g89_01b_pale_sovereign_no_corpse_occupy_and_tiebreak_only() {
    let make_mentor = |x: i32, y: i32| -> Value {
        let mut m = g89_actor(101, 0, x, y);
        m["isChief"] = json!(true);
        m["canBgpRaise"] = json!(true);
        m["canCE"] = json!(true);
        m["canReforge"] = json!(true);
        m["rAp"] = json!(3);
        m["rFat"] = json!(14);
        m["rRng"] = json!(6);
        m
    };

    // Case A1: Pale Mentor + ally melee vs living human AND vs ancient skeleton (no SK_RAISE_UNDEAD,
    // no TAC_MON_FEAST, no CORPSE_SELF_RES) -> ZERO MOVE_OCCUPY_CORPSE_KIND (56) candidates.
    for is_skeleton_foe in [false, true] {
        let ally = g89_actor(100, 0, 6, 6);
        let mentor = make_mentor(2, 6);
        let mut foe = g89_actor(200, 1, 8, 6);
        if is_skeleton_foe {
            foe["isUd"] = json!(true);
            foe["isSkel"] = json!(true);
        }
        let corpse = json!([7, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0]);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![ally, mentor, foe], vec![], vec![corpse], 3),
            89020 + u64::from(is_skeleton_foe),
        )
        .unwrap();
        let unp = generate_candidates_unpruned_rs(&st, ruid);
        let prn = generate_candidates_rs(&st, ruid, 32);
        assert!(
            !unp.iter().any(|c| c.kind == MOVE_OCCUPY_CORPSE_KIND),
            "Case A (skel={is_skeleton_foe}): unpruned candidates must have 0 MOVE_OCCUPY_CORPSE_KIND"
        );
        assert!(
            !prn.iter().any(|c| c.kind == MOVE_OCCUPY_CORPSE_KIND),
            "Case A (skel={is_skeleton_foe}): pruned candidates must have 0 MOVE_OCCUPY_CORPSE_KIND"
        );
    }

    // Case A2: Two tactically equal melee tiles (7,6) and (7,5) between ally at (6,6) and living
    // foe at (8,6) (both dist 1 from ally, dist 1 from foe, flat elevation 0, equal surround).
    // Whichever tile holds the fresh CORPSE_PRESENT corpse loses the -1.5 tie-breaker and the unit
    // steps onto the clean sibling tile!
    for &(corpse_xy, clean_xy) in &[((7, 6), (7, 5)), ((7, 5), (7, 6))] {
        let ally = g89_actor(100, 0, 6, 6);
        let mentor = make_mentor(2, 6);
        let foe = g89_actor(200, 1, 8, 6);
        let corpse = json!([corpse_xy.0, corpse_xy.1, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![ally, mentor, foe], vec![], vec![corpse], 3),
            89022,
        )
        .unwrap();
        let t_clean = tile_at(&st, clean_xy.0, clean_xy.1);
        let ret = step_actor_regime(&mut st, ruid, REGIME_DEFAULT);
        assert_eq!(ret, 1, "Case A2: ally should step forward to engage");
        assert_eq!(
            st.actors[ruid].tile, t_clean,
            "Case A2: with equal tactical tiles, Pale Sovereign ally must prefer clean tile {:?} over corpse tile {:?}",
            clean_xy, corpse_xy
        );
    }

    // Case A3: When the corpse tile (7,6) has a real tactical advantage, the -1.5 tie-breaker must
    // NEVER cause detouring around the corpse!
    // (i) Elevation +1 on corpse tile (7,6) (+8.0 >> 1.5)
    {
        let ally = g89_actor(100, 0, 6, 6);
        let mentor = make_mentor(2, 6);
        let foe = g89_actor(200, 1, 8, 6);
        let corpse = json!([7, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0]);
        let tiles = vec![json!([7, 6, 1, 0, 0, 0, 0])];
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![ally, mentor, foe], tiles, vec![corpse], 3),
            89023,
        )
        .unwrap();
        let t_corpse = tile_at(&st, 7, 6);
        assert_eq!(step_actor_regime(&mut st, ruid, REGIME_DEFAULT), 1);
        assert_eq!(
            st.actors[ruid].tile, t_corpse,
            "Case A3(i): elevation +1 on corpse tile must override -1.5 tie-breaker"
        );
    }
    // (ii) Closer step AP to corpse tile (7,6): ally at (6,7) reaches (7,6) in 2 AP (1 step) vs (7,5) in 4 AP (2 steps)
    {
        let mut ally = g89_actor(100, 0, 6, 7);
        ally["ap"] = json!(6); // 2 AP to (7,6) leaves 4 AP to strike; 4 AP to (7,5) leaves only 2 AP!
        let mentor = make_mentor(2, 6);
        let foe = g89_actor(200, 1, 8, 6);
        let corpse = json!([7, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![ally, mentor, foe], vec![], vec![corpse], 3),
            89024,
        )
        .unwrap();
        let t_corpse = tile_at(&st, 7, 6);
        assert_eq!(step_actor_regime(&mut st, ruid, REGIME_DEFAULT), 1);
        assert_eq!(
            st.actors[ruid].tile, t_corpse,
            "Case A3(ii): shorter step AP / strike-after-move advantage on corpse tile must override -1.5 tie-breaker"
        );
    }
    // (iii) Surround / flank bonus on corpse tile (7,6): enemy archer at (8,7) is adjacent to (7,6) but dist 2 from (7,5);
    // block (7,7) and give ally 6 AP so (7,6) vs (7,5) compares flanking the archer directly on 1-step melee+strike.
    {
        let mut ally = g89_actor(100, 0, 6, 6);
        ally["ap"] = json!(6);
        let mentor = make_mentor(2, 6);
        let foe_melee = g89_actor(200, 1, 8, 6);
        let mut foe_arch = g89_actor(201, 1, 8, 7);
        foe_arch["isRng"] = json!(true);
        foe_arch["isBow"] = json!(true);
        foe_arch["pMaxR"] = json!(6);
        let tiles = vec![json!([7, 7, 0, 0, 1, 0, 0])];
        let corpse = json!([7, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![ally, mentor, foe_melee, foe_arch], tiles, vec![corpse], 3),
            89025,
        )
        .unwrap();
        let t_corpse = tile_at(&st, 7, 6);
        assert_eq!(step_actor_regime(&mut st, ruid, REGIME_DEFAULT), 1);
        assert_eq!(
            st.actors[ruid].tile, t_corpse,
            "Case A3(iii): flanking/engagement advantage on corpse tile must override -1.5 tie-breaker"
        );
    }

    // Case B: Genuine enemy corpse threat (`SK_RAISE_UNDEAD`, `TAC_MON_FEAST`, or `CORPSE_SELF_RES`)
    // MUST generate `MOVE_OCCUPY_CORPSE_KIND (56)` normally even with Pale Mentor present.
    for threat_case in ["enemy_raise", "enemy_feast", "self_res_corpse"] {
        let ally = g89_actor(100, 0, 6, 6);
        let mentor = make_mentor(2, 6);
        let mut foe = g89_actor(200, 1, 10, 6);
        let is_sr = if threat_case == "self_res_corpse" { 1 } else { 0 };
        if threat_case == "enemy_raise" {
            foe["canRaise"] = json!(true);
            foe["isCaster"] = json!(true);
        } else if threat_case == "enemy_feast" {
            foe["canFeast"] = json!(true);
            foe["isBeast"] = json!(true);
        }
        let corpse = json!([7, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, is_sr, 0, 0, 1, 0]);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![ally, mentor, foe], vec![], vec![corpse], 3),
            89026,
        )
        .unwrap();
        let t_corpse = tile_at(&st, 7, 6);
        let unp = generate_candidates_unpruned_rs(&st, ruid);
        assert!(
            unp.iter().any(|c| c.kind == MOVE_OCCUPY_CORPSE_KIND && c.dest_tile == t_corpse),
            "Case B ({threat_case}): genuine corpse threat MUST emit MOVE_OCCUPY_CORPSE_KIND onto (7,6)"
        );
    }
}

// =============================================================================
// 3. #121 & #122: AoE Swing 3-Tile Sector, Zero Friendly Fire & Exact Slot Cost
// =============================================================================
#[test]
fn test_g89_121_122_aoe_swing_sector_friendly_fire_and_exact_cost() {
    let make_swinger = |pri_ap: i32, sw_ap: i32, sw_fat: i32, fat: i32, fat_max: i32| -> Value {
        let mut a = g89_actor(100, 0, 8, 8);
        a["ap"] = json!(9);
        a["apMax"] = json!(9);
        a["fat"] = json!(fat);
        a["fatMax"] = json!(fat_max);
        a["msk"] = json!(100);
        a["dMin"] = json!(45);
        a["dMax"] = json!(45);
        a["pAp"] = json!(pri_ap);
        a["pFat"] = json!(12);
        a["is2H"] = json!(true);
        a["canAoe"] = json!(true);
        a["skSlots"] = json!([
            ["actives.overhead_strike", pri_ap, 12, 1, 1, 10, 9, 100, 0, 100, 163],
            ["actives.swing", sw_ap, sw_fat, 1, 1, 10, 11, 100, 0, 100, 163]
        ]);
        a
    };
    let make_dummy_foe = |id: i32, x: i32, y: i32, hp: i32| -> Value {
        let mut f = g89_actor(id, 1, x, y);
        f["hp"] = json!(hp);
        f["hpMax"] = json!(hp);
        f["bArm"] = json!(0);
        f["bArmMax"] = json!(0);
        f["hArm"] = json!(0);
        f["hArmMax"] = json!(0);
        f["mdef"] = json!(0);
        f
    };

    // 3a. Opposite tiles (8,7) [dir 3] and (8,9) [dir 0] from (8,8), seed 777, pri 6 AP, swing 6/23:
    //     Both explicit AOE_SWING_KIND and step_actor_regime hit at most 1 foe and never spend 25 Fat!
    {
        let atk = make_swinger(6, 6, 23, 0, 120);
        let f1 = make_dummy_foe(201, 8, 7, 500);
        let f2 = make_dummy_foe(202, 8, 9, 500);
        let payload = g89_payload(vec![atk, f1, f2], vec![], vec![], 3);

        let (mut st_exp, ruid_e, _) = parse_live_public_json_with_skill_maps(&payload, 777).unwrap();
        let aim = tile_at(&st_exp, 8, 9);
        let c_sw = CandidateAction::with_slot(AOE_SWING_KIND, 1, aim, 2, 94);
        assert_eq!(execute_candidate_rs(&mut st_exp, ruid_e, &c_sw, REGIME_DEFAULT), 1);
        let exp_hits = [1usize, 2].iter().filter(|&&u| st_exp.actors[u].hp < 500).count();
        assert!(exp_hits <= 1, "#121 explicit swing on opposite foes must hit at most 1 foe (got {exp_hits})");
        assert_eq!(9 - st_exp.actors[ruid_e].ap, 6, "#122 explicit swing AP cost must be 6");
        assert_eq!(st_exp.actors[ruid_e].fat, 23, "#122 explicit swing Fat cost must be 23 (not 25)");

        let (mut st_base, ruid_b, _) = parse_live_public_json_with_skill_maps(&payload, 777).unwrap();
        assert_eq!(step_actor_regime(&mut st_base, ruid_b, REGIME_DEFAULT), 1);
        let base_hits = [1usize, 2].iter().filter(|&&u| st_base.actors[u].hp < 500).count();
        assert!(base_hits <= 1, "#121 step_actor_regime on opposite foes must hit at most 1 foe (got {base_hits})");
        assert_eq!(9 - st_base.actors[ruid_b].ap, 6, "#122 base step AP cost must be 6");
        assert_ne!(st_base.actors[ruid_b].fat, 25, "#122 base step must NEVER charge hardcoded 25 Fat");
        assert!(
            st_base.actors[ruid_b].fat == 23 || st_base.actors[ruid_b].fat == 12,
            "#122 base step must charge exact slot fatigue (23 swing or 12 primary), got {}",
            st_base.actors[ruid_b].fat
        );
    }

    // 3b. Adjacent-direction foes at (8,9) [dir 0] and (7,8) [dir 5]: both hit simultaneously by
    //     explicit swing AND step_actor_regime at 6 AP / 23 Fat, and swapping enemy array order
    //     yields identical coverage!
    {
        let atk = make_swinger(6, 6, 23, 0, 120);
        let fa = make_dummy_foe(201, 8, 9, 500);
        let fb = make_dummy_foe(202, 7, 8, 500);

        let p_ab = g89_payload(vec![atk.clone(), fa.clone(), fb.clone()], vec![], vec![], 3);
        let p_ba = g89_payload(vec![atk, fb, fa], vec![], vec![], 3);

        let mut both_hit_ab = false;
        let mut both_hit_ba = false;
        for seed in 777..=781u64 {
            let (mut st_ab, ruid_ab, _) = parse_live_public_json_with_skill_maps(&p_ab, seed).unwrap();
            assert_eq!(step_actor_regime(&mut st_ab, ruid_ab, REGIME_DEFAULT), 1);
            assert_eq!((9 - st_ab.actors[ruid_ab].ap, st_ab.actors[ruid_ab].fat), (6, 23));
            if st_ab.actors[1].hp < 500 && st_ab.actors[2].hp < 500 {
                both_hit_ab = true;
            }

            let (mut st_ba, ruid_ba, _) = parse_live_public_json_with_skill_maps(&p_ba, seed).unwrap();
            assert_eq!(step_actor_regime(&mut st_ba, ruid_ba, REGIME_DEFAULT), 1);
            assert_eq!((9 - st_ba.actors[ruid_ba].ap, st_ba.actors[ruid_ba].fat), (6, 23));
            if st_ba.actors[1].hp < 500 && st_ba.actors[2].hp < 500 {
                both_hit_ba = true;
            }
        }
        assert!(both_hit_ab, "#121 adjacent foes must both be hit (order AB)");
        assert!(both_hit_ba, "#121 adjacent foes must both be hit (order BA)");

        // Friendly-fire exclusion: enemies at dir 3 (8,7) & dir 5 (7,8) with ally at dir 4 (7,7)
        // between them — any 3-tile sector hitting both foes includes the ally, so base step must
        // NEVER damage the ally and NEVER hit both enemies.
        let atk_ff = make_swinger(6, 6, 23, 0, 120);
        let ally_mid = g89_actor(101, 0, 7, 7);
        let f_d3 = make_dummy_foe(201, 8, 7, 500);
        let f_d5 = make_dummy_foe(202, 7, 8, 500);
        let (mut st_ff, ruid_ff, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![atk_ff, ally_mid, f_d3, f_d5], vec![], vec![], 3),
            777,
        )
        .unwrap();
        assert_eq!(step_actor_regime(&mut st_ff, ruid_ff, REGIME_DEFAULT), 1);
        assert_eq!(
            (st_ff.actors[1].hp, st_ff.actors[1].body_arm, st_ff.actors[1].head_arm),
            (100, 100, 100),
            "#121 intervening ally at dir 4 must NEVER take friendly fire"
        );
        let ff_enemy_hits = [2usize, 3].iter().filter(|&&u| st_ff.actors[u].hp < 500).count();
        assert!(
            ff_enemy_hits <= 1,
            "#121 must NOT damage both foes across an intervening ally (damaged {ff_enemy_hits})"
        );
    }

    // 3c. Pri 5 AP, swing 6 AP / 30 Fat: step_actor_regime spends exact 6 AP / 30 Fat, and with
    //     Berserk kill refund we separately observe base slot AP (6) vs post-Berserk net AP (2).
    {
        let atk = make_swinger(5, 6, 30, 0, 120);
        let fa = make_dummy_foe(201, 8, 9, 500);
        let fb = make_dummy_foe(202, 7, 8, 500);
        let payload_5_30 = g89_payload(vec![atk, fa, fb], vec![], vec![], 3);
        let mut both_hit_30 = false;
        for seed in 777..=781u64 {
            let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(&payload_5_30, seed).unwrap();
            let base_slot_ap = st.actors[ruid].skill_slots[1].ap_cost as i16;
            assert_eq!(base_slot_ap, 6);
            assert_eq!(step_actor_regime(&mut st, ruid, REGIME_DEFAULT), 1);
            assert_eq!((9 - st.actors[ruid].ap, st.actors[ruid].fat), (6, 30), "#122 must spend 6 AP / 30 Fat, not 5 AP / 25 Fat");
            if st.actors[1].hp < 500 && st.actors[2].hp < 500 {
                both_hit_30 = true;
            }
        }
        assert!(both_hit_30, "#122 must execute 6/30 swing hitting both foes");

        let mut atk_bsk = make_swinger(5, 6, 30, 0, 120);
        atk_bsk["hasBsk"] = json!(true);
        let fk1 = make_dummy_foe(201, 8, 9, 10);
        let fk2 = make_dummy_foe(202, 7, 8, 500);
        let payload_bsk = g89_payload(vec![atk_bsk, fk1, fk2], vec![], vec![], 3);
        let mut saw_berserk_refund = false;
        for seed in 777..=785u64 {
            let (mut st_bsk, ruid_bsk, _) = parse_live_public_json_with_skill_maps(&payload_bsk, seed).unwrap();
            let slot_base_ap = st_bsk.actors[ruid_bsk].slot_ap_fat_by_idx(1).0;
            assert_eq!(slot_base_ap, 6, "base skill AP must remain 6 before Berserk refund");
            assert_eq!(step_actor_regime(&mut st_bsk, ruid_bsk, REGIME_DEFAULT), 1);
            assert_eq!(st_bsk.actors[ruid_bsk].fat, 30, "Berserk swing fatigue must be exact 30");
            if !st_bsk.actors[1].alive() && st_bsk.actors[2].hp < 500 {
                let net_ap_spent = 9 - st_bsk.actors[ruid_bsk].ap;
                assert_eq!(net_ap_spent, 2, "post-Berserk net AP spent must be 6 - 4 = 2");
                saw_berserk_refund = true;
                break;
            }
        }
        assert!(saw_berserk_refund, "Berserk swing must trigger kill refund (base 6 AP -> net 2 AP)");
    }

    // 3d. Swing 6 AP / 17 Fat with remaining fatigue capacity 16, 17, 22:
    //     ONLY 16 is blocked by fatigue; 17 and 22 both execute 6 AP / 17 Fat sweep!
    for rem_fat in [16i32, 17, 22] {
        let start_fat = 100 - rem_fat;
        let atk = make_swinger(6, 6, 17, start_fat, 100);
        let fa = make_dummy_foe(201, 8, 9, 500);
        let fb = make_dummy_foe(202, 7, 8, 500);
        let payload_rem = g89_payload(vec![atk, fa, fb], vec![], vec![], 3);
        let mut saw_double_hit = false;
        for seed in 777..=781u64 {
            let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(&payload_rem, seed).unwrap();
            assert_eq!(step_actor_regime(&mut st, ruid, REGIME_DEFAULT), 1);
            let hits = [1usize, 2].iter().filter(|&&u| st.actors[u].hp < 500).count();
            let fat_delta = st.actors[ruid].fat - start_fat as i16;
            if rem_fat == 16 {
                assert!(hits <= 1, "#122 rem_fat=16 must block 17-Fat sweep and fall back to 1-target primary");
                assert_eq!(fat_delta, 12, "#122 rem_fat=16 fallback primary must spend 12 Fat");
            } else {
                assert_eq!((9 - st.actors[ruid].ap, fat_delta), (6, 17), "#122 rem_fat={rem_fat} must spend 6 AP / 17 Fat");
                if hits == 2 {
                    saw_double_hit = true;
                }
            }
        }
        if rem_fat != 16 {
            assert!(saw_double_hit, "#122 rem_fat={rem_fat} must execute 17-Fat sweep hitting both foes");
        }
    }

    // 3e. Historical replay check of the 5 flagged friendly-fire frames (guarded by file existence).
    //     CSV req numbers map to non-macro `req_seq` (offset -2 for the 2 health-check probe rows).
    let flagged_frames = [
        ("g885/live_ab/G885_BRB_01/diff.jsonl", 64i64, "G885_BRB_01 req 66"),
        ("g885/live_ab/G885_DRG_01/diff.jsonl", 27i64, "G885_DRG_01 req 29"),
        ("g885/live_ab/G885_DRG_01/diff.jsonl", 42i64, "G885_DRG_01 req 44"),
        ("g88_r8_live_verify/R8_PAL_NOB/diff.jsonl", 69i64, "R8_PAL_NOB req 71"),
        ("g88_r9_live_verify/R9_LIV_BARB/diff.jsonl", 30i64, "R9_LIV_BARB req 32"),
    ];
    for &(rel, seq, label) in &flagged_frames {
        let Some(rec) = load_diff_non_macro_req_seq(rel, seq) else {
            continue;
        };
        let (mut st, ruid, _) =
            parse_live_public_json_with_skill_maps(&rec["live"].to_string(), 777).unwrap();
        let orig_tile = st.actors[ruid].tile;
        let my_side = st.actors[ruid].side;
        let pre: Vec<(i16, i16, i16, u8, i16)> = (0..st.n_actors)
            .map(|i| {
                let a = &st.actors[i];
                (a.hp, a.body_arm, a.head_arm, a.side, a.tile)
            })
            .collect();

        let _ = step_actor_regime(&mut st, ruid, REGIME_DEFAULT);

        let mut damaged_enemies: Vec<i16> = Vec::new();
        for (i, &(hp0, ba0, ha0, side0, tile0)) in pre.iter().enumerate() {
            let a = &st.actors[i];
            let took_dmg = a.hp < hp0 || a.body_arm < ba0 || a.head_arm < ha0;
            if took_dmg && side0 == my_side && i != ruid {
                panic!("{label}: step_actor_regime caused friendly fire on ally uid={i}");
            }
            if took_dmg && side0 != my_side {
                damaged_enemies.push(tile0);
            }
        }
        if damaged_enemies.len() >= 2 {
            // If >=2 enemies were damaged, there MUST exist a valid ally-free 3-tile arc covering all of them.
            let mut has_clean_arc = false;
            for d0 in 0..6 {
                let aim = st.map.neighbors[orig_tile as usize][d0];
                if aim < 0 {
                    continue;
                }
                let (arc, na) = aoe_swing_tiles(&st.map, orig_tile, aim);
                let (_, nal, _, _) = eval_aoe_tiles(&st, my_side, &arc[..na]);
                if nal == 0 && damaged_enemies.iter().all(|t| arc[..na].contains(t)) {
                    has_clean_arc = true;
                    break;
                }
            }
            assert!(
                has_clean_arc,
                "{label}: step_actor_regime damaged {} enemies without any ally-free 3-tile swing arc!",
                damaged_enemies.len()
            );
        }
    }
}

// =============================================================================
// 4. #123: Unhold `actives.sweep_zoc` Separation & Standalone Active Sweep
// =============================================================================
#[test]
fn test_g89_123_unhold_sweep_zoc_separation_and_standalone_sweep() {
    let make_unhold = |side: i32, x: i32, y: i32, ap: i32, with_zoc_slot: bool| -> Value {
        let mut u = g89_actor(100, side, x, y);
        u["isUnhold"] = json!(true);
        u["isBeast"] = json!(true);
        u["hp"] = json!(500);
        u["hpMax"] = json!(500);
        u["bArm"] = json!(0);
        u["bArmMax"] = json!(0);
        u["hArm"] = json!(0);
        u["hArmMax"] = json!(0);
        u["fat"] = json!(0);
        u["fatMax"] = json!(300);
        u["ap"] = json!(ap);
        u["apMax"] = json!(9);
        u["msk"] = json!(100);
        u["dMin"] = json!(45);
        u["dMax"] = json!(65);
        u["canAoe"] = json!(true);
        u["canFling"] = json!(true);
        u["noWep"] = json!(true);
        let mut slots = vec![
            json!(["actives.sweep", 4, 20, 1, 1, 0, 11, 100, 0, 100, 5]),
            json!(["actives.fling_back", 4, 20, 1, 1, 0, 8, 100, 0, 0, 0]),
            json!(["actives.unstoppable_charge", 6, 30, 1, 2, 0, 8, 100, 0, 0, 0]),
        ];
        if with_zoc_slot {
            slots.push(json!(["actives.sweep_zoc", 99, 30, 1, 1, 0, 1, 100, 0, 100, 5]));
        }
        u["skSlots"] = Value::Array(slots);
        u
    };
    let make_immkb_foe = |id: i32, side: i32, x: i32, y: i32| -> Value {
        let mut f = g89_actor(id, side, x, y);
        f["hp"] = json!(500);
        f["hpMax"] = json!(500);
        f["bArm"] = json!(0);
        f["bArmMax"] = json!(0);
        f["hArm"] = json!(0);
        f["hArmMax"] = json!(0);
        f["mdef"] = json!(0);
        f["immKB"] = json!(true);
        f
    };

    // 4a. Slot classification: primary_attack_slot_idx() is None both WITH and WITHOUT sweep_zoc,
    //     SSID_SWEEP_ZOC is preserved with ap_cost == 99, and never appears as primary attack cand.
    for with_zoc in [true, false] {
        let u = make_unhold(0, 8, 8, 9, with_zoc);
        let f1 = make_immkb_foe(201, 1, 8, 9);
        let f2 = make_immkb_foe(202, 1, 7, 8);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![u, f1, f2], vec![], vec![], 3),
            89123,
        )
        .unwrap();
        let ra = &st.actors[ruid];
        assert!(
            ra.primary_attack_slot_idx().is_none(),
            "#123 (with_zoc={with_zoc}): Unhold must have primary_attack_slot_idx() == None"
        );
        let cands = generate_candidates_unpruned_rs(&st, ruid);
        assert!(
            !cands.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND),
            "#123 (with_zoc={with_zoc}): sweep_zoc must NEVER emit ATTACK_PRIMARY_KIND"
        );
        if with_zoc {
            let zoc_idx = ra
                .find_skill_slot_idx(SSID_SWEEP_ZOC)
                .expect("#123: SSID_SWEEP_ZOC must be retained in skill_slots");
            assert_eq!(ra.skill_slots[zoc_idx].ap_cost, 99, "#123: SSID_SWEEP_ZOC must preserve ap_cost == 99");
            assert!(
                !cands.iter().any(|c| c.slot_idx == zoc_idx as i8),
                "#123: sweep_zoc slot must NEVER appear in active candidate pool"
            );
        } else {
            assert!(ra.find_skill_slot_idx(SSID_SWEEP_ZOC).is_none());
        }
    }

    // 4b. Standalone active sweep in step_actor_regime:
    //     - 2 adjacent knockback-immune foes -> executes 4 AP / 20 Fat sweep hitting both
    //     - 1 adjacent knockback-immune foe (1v1) -> still executes 4 AP / 20 Fat sweep (min_hits=1)
    //     - 3 AP -> blocked (ret == 0, resources & foe HP unchanged)
    {
        let u = make_unhold(0, 8, 8, 9, true);
        let f1 = make_immkb_foe(201, 1, 8, 9);
        let f2 = make_immkb_foe(202, 1, 7, 8);
        let p2 = g89_payload(vec![u, f1, f2], vec![], vec![], 3);
        let mut hit_both_u = false;
        for seed in 89124..=89128u64 {
            let (mut st2, ruid2, _) = parse_live_public_json_with_skill_maps(&p2, seed).unwrap();
            assert_eq!(step_actor_regime(&mut st2, ruid2, REGIME_DEFAULT), 1);
            assert_eq!((9 - st2.actors[ruid2].ap, st2.actors[ruid2].fat), (4, 20));
            if st2.actors[1].hp < 500 && st2.actors[2].hp < 500 {
                hit_both_u = true;
            }
        }
        assert!(hit_both_u, "#123 2-target standalone sweep must hit both foes");

        let u1 = make_unhold(0, 8, 8, 9, true);
        let f_only = make_immkb_foe(201, 1, 8, 9);
        let p1 = g89_payload(vec![u1, f_only], vec![], vec![], 3);
        let mut hit_1v1_u = false;
        for seed in 89125..=89129u64 {
            let (mut st1, ruid1, _) = parse_live_public_json_with_skill_maps(&p1, seed).unwrap();
            assert_eq!(step_actor_regime(&mut st1, ruid1, REGIME_DEFAULT), 1);
            assert_eq!((9 - st1.actors[ruid1].ap, st1.actors[ruid1].fat), (4, 20));
            if st1.actors[1].hp < 500 {
                hit_1v1_u = true;
            }
        }
        assert!(hit_1v1_u, "#123 1v1 standalone sweep must execute with min_hits=1");

        let u_low = make_unhold(0, 8, 8, 3, true);
        let f_low = make_immkb_foe(201, 1, 8, 9);
        let (mut st3, ruid3, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![u_low, f_low], vec![], vec![], 3),
            89126,
        )
        .unwrap();
        assert_eq!(step_actor_regime(&mut st3, ruid3, REGIME_DEFAULT), 0, "#123 at 3 AP active sweep must be blocked");
        assert_eq!((st3.actors[ruid3].ap, st3.actors[ruid3].fat, st3.actors[1].hp), (3, 0, 500));
    }

    // 4c. Leaving Unhold ZoC triggers `sweep_zoc` opportunity attack + EFF_STAGGERED;
    //     removing `sweep_zoc` slot produces 0 opportunity attack!
    for with_zoc in [true, false] {
        let mover = make_immkb_foe(101, 0, 8, 9);
        let unhold = make_unhold(1, 8, 8, 9, with_zoc);
        let payload_zoc = g89_payload(vec![mover, unhold], vec![], vec![], 3);
        let mut saw_zoc_hit_and_stagger = false;
        for seed in 89127..=89136u64 {
            let (mut st, mover_uid, _) = parse_live_public_json_with_skill_maps(&payload_zoc, seed).unwrap();
            let dest = tile_at(&st, 8, 10);
            let walked = move_actor(&mut st, mover_uid, dest, 2, 4, 1);
            assert_eq!(walked, st.actors[mover_uid].hp == 500, "a blow that lands ends the walk");
            if with_zoc {
                if st.actors[mover_uid].hp < 500 {
                    assert!(
                        (st.actors[mover_uid].effects & EFF_STAGGERED) != 0 || st.actors[mover_uid].stagger_turns > 0,
                        "#123 sweep_zoc hit must apply EFF_STAGGERED"
                    );
                    saw_zoc_hit_and_stagger = true;
                    break;
                }
            } else {
                assert_eq!(
                    st.actors[mover_uid].hp, 500,
                    "#123 without sweep_zoc slot (and no primary attack), leaving Unhold ZoC must trigger 0 AoO"
                );
                assert_eq!(st.actors[mover_uid].effects & EFF_STAGGERED, 0);
            }
        }
        if with_zoc {
            assert!(
                saw_zoc_hit_and_stagger,
                "#123 leaving Unhold ZoC with sweep_zoc must trigger opportunity attack + EFF_STAGGERED"
            );
        }
    }

    // 4d. Historical replay scan across all 369 Unhold frames in G885_BRB_01, R8_LIV_BARB, R9_LIV_BARB.
    let unhold_logs = [
        "g885/live_ab/G885_BRB_01/diff.jsonl",
        "g88_r8_live_verify/R8_LIV_BARB/diff.jsonl",
        "g88_r9_live_verify/R9_LIV_BARB/diff.jsonl",
    ];
    let mut existing_logs = 0usize;
    let mut unhold_frames = 0usize;
    let mut hijacks = 0usize;
    for &rel in &unhold_logs {
        let p = claude_project_dir().join(rel);
        if !p.exists() {
            continue;
        }
        existing_logs += 1;
        let txt = std::fs::read_to_string(&p).unwrap();
        for line in txt.lines() {
            let Ok(v) = serde_json::from_str::<Value>(line) else { continue; };
            if v.get("mode_macro").and_then(|x| x.as_bool()).unwrap_or(false) {
                continue;
            }
            let Some(live) = v.get("live") else { continue; };
            if live.get("rootId").and_then(|x| x.as_i64()) == Some(10) {
                continue;
            }
            let Some(raw_actors) = live.get("actors").and_then(|x| x.as_array()) else { continue; };
            let zoc_indices: Vec<usize> = raw_actors
                .iter()
                .enumerate()
                .filter_map(|(idx, av)| {
                    let has_sz = av
                        .get("skSlots")
                        .and_then(|x| x.as_array())
                        .map_or(false, |slots| {
                            slots.iter().any(|s| {
                                s.as_array()
                                    .and_then(|a| a.first())
                                    .and_then(|id| id.as_str())
                                    == Some("actives.sweep_zoc")
                            })
                        });
                    if has_sz { Some(idx) } else { None }
                })
                .collect();
            if zoc_indices.is_empty() {
                continue;
            }
            let (st, _, _) = parse_live_public_json_with_skill_maps(&live.to_string(), 89128).unwrap();
            for uid in zoc_indices {
                unhold_frames += 1;
                let ua = &st.actors[uid];
                assert!(
                    ua.find_skill_slot_idx(SSID_SWEEP_ZOC).is_some(),
                    "#123 replay {rel}: Unhold must retain SSID_SWEEP_ZOC"
                );
                if ua.primary_attack_slot_idx().is_some() {
                    hijacks += 1;
                }
            }
        }
    }
    assert_eq!(hijacks, 0, "#123 replay: sweep_zoc primary melee hijack count must be 0 across {unhold_frames} frames");
    if existing_logs == unhold_logs.len() {
        assert_eq!(unhold_frames, 369, "#123 replay: expected all 369 Unhold frames scanned");
    }
}

// =============================================================================
// 5. #124: Undead Wardog & Warhound Unleash and 30-Column Corpse Resurrection
// =============================================================================
#[test]
fn test_g89_124_undead_wardog_and_warhound_unleash_and_raise() {
    // 5a. Unleash `bgp_pet_wardog` & `bgp_pet_warhound` via template fallback AND legacy `petStats` normalization.
    for (pet_tag, want_kind, want_ap, want_dmin, want_dmax, legacy_hp) in [
        ("bgp_pet_wardog", PetTemplateKind::UndeadWardog, 12i16, 20i16, 35i16, 50i64),
        ("bgp_pet_warhound", PetTemplateKind::UndeadWarhound, 11i16, 25i16, 40i16, 70i64),
    ] {
        // Template fallback (no `petStats`)
        let mut owner = g89_actor(100, 0, 5, 6);
        owner["canUnlPet"] = json!(true);
        owner["petType"] = json!(pet_tag);
        owner["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.unleash_companion", 3, 15, 1, 1, 0, 8, 0, 0, 0, 0]
        ]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![owner.clone(), g89_actor(200, 1, 12, 6)], vec![], vec![], 1),
            89140,
        )
        .unwrap();
        assert_eq!(st.actors[ruid].pet_profile.kind, want_kind, "#124 {pet_tag} kind mismatch");
        let dst = tile_at(&st, 6, 6);
        assert!(execute_unleash_pet_rs(&mut st, ruid, dst));
        let pet = &st.actors[st.n_actors - 1];
        assert_eq!(pet.ap_max, want_ap, "#124 {pet_tag} max AP");
        assert_eq!((pet.pri_ap, pet.pri_fat), (5, 10), "#124 {pet_tag} bite AP/Fat");
        assert_eq!((pet.dmg_min, pet.dmg_max), (want_dmin, want_dmax), "#124 {pet_tag} bite damage");
        assert!((pet.arm_mult - 0.40).abs() < 1e-4, "#124 {pet_tag} arm_mult expected 0.40, got {}", pet.arm_mult);
        assert!(pet.uses_fatigue(), "#124 {pet_tag} must use fatigue");
        assert_ne!(pet.flags & FL_UNDEAD, 0);
        assert_eq!(pet.flags & FL_IS_ZOMBIE, 0);

        // Legacy pre-fix `petStats` normalization (old generic 9 AP / 4 pri_ap / 30..45 dmg)
        let mut owner_leg = owner;
        owner_leg["petStats"] = json!([
            legacy_hp, legacy_hp, 0, 0, 9, 130, 55, 0, 20, 20, 110, 50, 30, 45, 4, 10, 1, 0, 1049105, 15
        ]);
        let (mut st_l, ruid_l, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![owner_leg, g89_actor(200, 1, 12, 6)], vec![], vec![], 1),
            89141,
        )
        .unwrap();
        let dst_l = tile_at(&st_l, 6, 6);
        assert!(execute_unleash_pet_rs(&mut st_l, ruid_l, dst_l));
        let pet_l = &st_l.actors[st_l.n_actors - 1];
        assert_eq!(pet_l.ap_max, want_ap, "#124 legacy {pet_tag} normalized max AP");
        assert_eq!((pet_l.pri_ap, pet_l.pri_fat), (5, 10), "#124 legacy {pet_tag} normalized bite AP/Fat");
        assert_eq!((pet_l.dmg_min, pet_l.dmg_max), (want_dmin, want_dmax), "#124 legacy {pet_tag} normalized damage");
        assert!((pet_l.arm_mult - 0.40).abs() < 1e-4, "#124 legacy {pet_tag} arm_mult");
        assert!(pet_l.uses_fatigue(), "#124 legacy {pet_tag} uses_fatigue");
    }

    // 5b. 30-column corpse resurrection (`spawn_kind = CORPSE_SPAWN_WARDOG (1)` / `CORPSE_SPAWN_WARHOUND (2)`),
    //     preserving dog armor, exact max AP (12/11), 5 AP / 10 Fat bite, 20..35 / 25..40 dmg,
    //     `uses_fatigue() == true`, and no `FL_IS_ZOMBIE`.
    for (spawn_kind, dog_arm, want_hp, want_ap, want_dmin, want_dmax) in [
        (CORPSE_SPAWN_WARDOG, 40i16, 50i16, 12i16, 20i16, 35i16),
        (CORPSE_SPAWN_WARHOUND, 70i16, 70i16, 11i16, 25i16, 40i16),
    ] {
        let mut mentor = g89_actor(100, 0, 5, 6);
        mentor["isChief"] = json!(true);
        mentor["canBgpRaise"] = json!(true);
        mentor["rAp"] = json!(3);
        mentor["rFat"] = json!(14);
        mentor["rRng"] = json!(6);
        // 30-column corpse: cols 0..29 + col 29 = `spawn_kind`
        let corpse = json!([
            7, 6, want_hp, dog_arm, 0, 0, 0,
            0, dog_arm, 0, dog_arm,
            0, 0, 0, 1, 0,
            1, 2, want_hp, want_ap,
            0, 0, 0, 0, 0, 0, 0, 0, 0,
            spawn_kind
        ]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![mentor, g89_actor(200, 1, 14, 6)], vec![], vec![corpse], 4),
            89142 + u64::from(spawn_kind),
        )
        .unwrap();
        let rt = tile_at(&st, 7, 6);
        assert!(execute_raise_undead_skill(&mut st, ruid, rt, true), "#124 raise dog spawn_kind={spawn_kind}");
        let dog = &st.actors[st.n_actors - 1];
        assert_eq!(dog.ap_max, want_ap, "#124 raised dog spawn_kind={spawn_kind} max AP");
        assert_eq!((dog.pri_ap, dog.pri_fat), (5, 10), "#124 raised dog spawn_kind={spawn_kind} bite AP/Fat");
        assert_eq!((dog.dmg_min, dog.dmg_max), (want_dmin, want_dmax), "#124 raised dog spawn_kind={spawn_kind} dmg");
        assert!(dog.uses_fatigue(), "#124 raised dog spawn_kind={spawn_kind} must use fatigue");
        assert_ne!(dog.flags & FL_UNDEAD, 0, "#124 raised dog must have FL_UNDEAD");
        assert_eq!(dog.flags & FL_IS_ZOMBIE, 0, "#124 raised dog must NOT have FL_IS_ZOMBIE");
        assert_eq!(
            (dog.body_arm, dog.body_arm_max),
            (dog_arm, dog_arm),
            "#124 raised dog must preserve dog body armor"
        );
    }
}

// =============================================================================
// 6. #125 & #126: Undead Curse (`UC_IsDeathless`) Shared Pool & All 8 Skills
// =============================================================================
#[test]
fn test_g89_125_126_undead_curse_pool_and_all_8_skills() {
    // Compile-time / runtime sanity check on all pre-agreed UC constants & kinds.
    let uc_eff_bits = [
        EFF2_UC_DEATHLESS,
        EFF2_UC_FUNERAL_SHROUDS,
        EFF2_UC_CONSUME_PRIMED,
        EFF2_UC_CONSUME_PENDING,
        EFF2_UC_BONE_PILE,
        EFF2_UC_ON_THE_EDGE,
        EFF2_UC_DECREPITUDE,
    ];
    for (i, &b) in uc_eff_bits.iter().enumerate() {
        assert_ne!(b, 0, "EFF2_UC bit {i} must be non-zero");
    }
    let uc_perk_bits = [
        UCPERK_NECROTIC_RESONANCE,
        UCPERK_CHILD_OF_NIGHT,
        UCPERK_ROT_RESTRAINT,
        UCPERK_DOMINION,
        UCPERK_GRAVE_COLD,
        UCPERK_GRAVE_MIASMA,
        UCPERK_HORRIFYING_PRESENCE,
        UCPERK_DECREPITUDE,
        UCPERK_DEFERRED_DEATH,
        UCPERK_SOUL_HARVEST,
    ];
    for (i, &b) in uc_perk_bits.iter().enumerate() {
        assert_ne!(b, 0, "UCPERK bit {i} must be non-zero");
    }
    assert_eq!(
        [
            UC_BLOOD_FLIGHT_KIND,
            UC_CONSUME_LIFE_KIND,
            UC_FUNERAL_SHROUDS_KIND,
            UC_INFECT_CORPSE_KIND,
            UC_NECROSAVANT_BITE_KIND,
            UC_RAISE_DEAD_KIND,
            UC_SUMMON_MINION_KIND,
            UC_WAVE_OF_TERROR_KIND,
        ],
        [97, 98, 99, 100, 101, 102, 103, 104]
    );

    let make_uc_actor = |x: i32, y: i32, fat: i32, hp: i32, init: i32| -> Value {
        let mut a = g89_actor(100, 0, x, y);
        a["ucDL"] = json!(true);
        a["isUd"] = json!(true);
        a["usesFat"] = json!(true);
        a["fatMax"] = json!(100);
        a["hpMax"] = json!(100);
        a["fat"] = json!(fat);
        a["hp"] = json!(hp);
        a["init"] = json!(init);
        a["bArm"] = json!(0);
        a["bArmMax"] = json!(0);
        a["hArm"] = json!(0);
        a["hArmMax"] = json!(0);
        a["ap"] = json!(9);
        a["apMax"] = json!(9);
        a["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]
        ]);
        a
    };

    // 6a. Shared HP-Fatigue pool (`ucDL: true`, fatMax=100, hp=80, fat=20, init=75):
    //     4 AP / 10 Fat slash -> fat=30, hp=70, stat_initiative() == 75.0!
    {
        let uc = make_uc_actor(5, 6, 20, 80, 75);
        let mut foe = g89_actor(200, 1, 6, 6);
        foe["hp"] = json!(500);
        foe["hpMax"] = json!(500);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, foe], vec![], vec![], 2),
            89150,
        )
        .unwrap();
        assert!(st.actors[ruid].is_uc_deathless(), "#125 ucDL:true must enable is_uc_deathless()");
        assert!((st.actors[ruid].stat_initiative() - 75.0).abs() < 0.05);

        let slash = CandidateAction::with_slot(ATTACK_PRIMARY_KIND, 0, -1, 1, 90);
        assert_eq!(execute_candidate_rs(&mut st, ruid, &slash, REGIME_DEFAULT), 1);
        assert_eq!(st.actors[ruid].fat, 30, "#125 10 Fat slash must raise fat 20 -> 30");
        assert_eq!(st.actors[ruid].hp, 70, "#125 10 Fat slash must mirror hp 80 -> 70");
        assert!(
            (st.actors[ruid].stat_initiative() - 75.0).abs() < 0.05,
            "#125 UC_IsDeathless initiative must ignore fatigue (expected 75.0, got {})",
            st.actors[ruid].stat_initiative()
        );
    }

    // 6b. Strict `<` affordability, 0 movement fat, 0 turn-start fat recovery, Recover blocked,
    //     HP damage / heal mirroring, lethal death (no clamp-to-1), and Nine Lives 50% restore!
    {
        let mut uc = make_uc_actor(5, 6, 20, 80, 75);
        uc["canRec"] = json!(true);
        uc["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.recover", 9, 0, 0, 0, 0, 8, 100, 0, 0, 0]
        ]);
        let foe_far = g89_actor(200, 1, 12, 6);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, foe_far], vec![], vec![], 2),
            89151,
        )
        .unwrap();

        // Strict `<` affordability boundary
        let mut probe = st.actors[ruid];
        probe.fat = 90;
        probe.hp = 10;
        assert!(!probe.can_afford_skill_fat(10), "#125 fat=90 (room=10) must REJECT cost=10");
        probe.fat = 89;
        probe.hp = 11;
        assert!(probe.can_afford_skill_fat(10), "#125 fat=89 (room=11) must ALLOW cost=10");
        let _ = probe.spend_skill_fat(10);
        assert_eq!((probe.fat, probe.hp), (99, 1), "#125 spending 10 at fat=89 must yield fat=99, hp=1");
        probe.fat = 100;
        probe.hp = 1;
        assert!(probe.can_afford_skill_fat(0), "#125 cost=0 at fat=100, hp=1 must be ALLOWED");
        assert!(!probe.can_afford_skill_fat(1), "#125 cost=1 at fat=100 must be REJECTED");

        // HP damage +15 fat / -15 HP & healing -10 fat / +10 HP
        let mut dmg_probe = st.actors[ruid];
        assert_eq!((dmg_probe.fat, dmg_probe.hp), (20, 80));
        let _ = dmg_probe.apply_hp_damage_uc_aware(15);
        assert_eq!((dmg_probe.fat, dmg_probe.hp), (35, 65), "#125 damage 15 must mirror +15 fat / -15 hp");
        let _ = dmg_probe.heal_hp_uc_aware(10);
        assert_eq!((dmg_probe.fat, dmg_probe.hp), (25, 75), "#125 heal 10 must mirror -10 fat / +10 hp");

        // Movement costs 0 fatigue
        assert_eq!(st.actors[ruid].step_ap_fat(0, 0).1, 0, "#125 UC_IsDeathless movement must cost 0 fatigue");
        let dst = tile_at(&st, 6, 6);
        let rg = compute_reachable(&st, ruid, 9);
        assert_eq!(rg.best_fat[dst as usize], 0);
        let mut st_mv = st.clone();
        assert!(move_actor(&mut st_mv, ruid, dst, rg.best_ap[dst as usize], rg.best_fat[dst as usize], 1));
        assert_eq!((st_mv.actors[ruid].fat, st_mv.actors[ruid].hp), (20, 80));

        // Turn start recovers 0 fatigue
        let mut st_ts = st.clone();
        on_actor_turn_start(&mut st_ts, ruid);
        assert_eq!((st_ts.actors[ruid].fat, st_ts.actors[ruid].hp), (20, 80), "#125 turn start must recover 0 fatigue");

        // RECOVER_KIND blocked
        let mut st_rec = st.clone();
        st_rec.actors[ruid].fat = 60;
        st_rec.actors[ruid].hp = 40;
        let rec_cands = generate_candidates_unpruned_rs(&st_rec, ruid);
        assert!(!rec_cands.iter().any(|c| c.kind == RECOVER_KIND), "#125 RECOVER_KIND must be blocked for UC_IsDeathless");
        assert!(!execute_recover(&mut st_rec.actors[ruid]), "#125 execute_recover must return false for UC_IsDeathless");
        assert_eq!((st_rec.actors[ruid].fat, st_rec.actors[ruid].hp), (60, 40));

        // Lethal damage (no Nine Lives, no bone pile) KILLS actor instead of clamping to 1 HP!
        let mut st_lethal = st.clone();
        st_lethal.actors[ruid].fat = 80;
        st_lethal.actors[ruid].hp = 20;
        st_lethal.actors[ruid].effects2 &= !EFF2_UC_BONE_PILE;
        st_lethal.actors[ruid].uc_rise_charges = 0;
        apply_direct_hp_damage(&mut st_lethal, 1, ruid, 25);
        assert!(!st_lethal.actors[ruid].alive(), "#125 lethal damage must KILL UC_IsDeathless (no clamp to 1 HP)");
        assert!(st_lethal.actors[ruid].hp <= 0);

        // Nine Lives on UC_IsDeathless restores 50% pool (fat = 50, hp = 50)
        let mut st_9l = st.clone();
        st_9l.actors[ruid].perks |= PERK_NINE_LIVES;
        st_9l.actors[ruid].nine_lives_used = 0;
        st_9l.actors[ruid].fat = 80;
        st_9l.actors[ruid].hp = 20;
        apply_direct_hp_damage(&mut st_9l, 1, ruid, 30);
        assert!(st_9l.actors[ruid].alive(), "#125 Nine Lives must save UC_IsDeathless");
        assert_eq!(st_9l.actors[ruid].nine_lives_used, 1);
        assert_eq!((st_9l.actors[ruid].fat, st_9l.actors[ruid].hp), (50, 50), "#125 Nine Lives must restore 50% pool");
    }

    // 6c. All 8 `actives.uc_*` skills (including dynamic `"actives.uc_summon_minion_999"`):
    //     Verify every skill retains its dedicated SSID slot, paid summons are NOT auto-generated,
    //     and all 6 non-summon skills generate and execute properly!
    let all_8_specs: [(&str, u8, i32, i32, i32, i32, i32); 8] = [
        ("actives.uc_blood_flight", SSID_UC_BLOOD_FLIGHT, 4, 10, 1, 2, 8),
        ("actives.uc_consume_life", SSID_UC_CONSUME_LIFE, 9, 0, 0, 0, 8),
        ("actives.uc_funeral_shrouds", SSID_UC_FUNERAL_SHROUDS, 3, 0, 0, 0, 8),
        ("actives.uc_infect_corpse", SSID_UC_INFECT_CORPSE, 9, 10, 1, 1, 8),
        ("actives.uc_necrosavant_bite", SSID_UC_NECROSAVANT_BITE, 6, 15, 1, 1, 9),
        ("actives.uc_raise_dead", SSID_UC_RAISE_DEAD, 6, 20, 1, 1, 8),
        ("actives.uc_summon_minion_999", SSID_UC_SUMMON_MINION, 3, 5, 1, 1, 8),
        ("actives.uc_wave_of_terror", SSID_UC_WAVE_OF_TERROR, 9, 15, 0, 0, 8),
    ];
    for &(sid, want_ssid, ap_c, fat_c, rmin, rmax, fl) in &all_8_specs {
        let mut uc = make_uc_actor(5, 6, 10, 90, 80);
        uc["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            [sid, ap_c, fat_c, rmin, rmax, 0, fl, 100, 0, 0, 0]
        ]);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, g89_actor(200, 1, 6, 6)], vec![], vec![], 2),
            89160,
        )
        .unwrap();
        assert!(
            st.actors[ruid].find_skill_slot_idx(want_ssid).is_some(),
            "#126 skill `{sid}` must retain SSID {want_ssid}"
        );
    }

    // Paid summons (`uc_summon_minion_999` and `20 Fat` `uc_raise_dead`) are slot-retained ONLY,
    // NEVER auto-generated in `generate_candidates_rs`!
    {
        let mut uc = make_uc_actor(5, 6, 10, 90, 80);
        uc["ucForm"] = json!(1);
        uc["ucMin"] = json!([0, 2]);
        uc["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.uc_summon_minion_999", 3, 5, 1, 1, 0, 8, 0, 0, 0, 0],
            ["actives.uc_raise_dead", 6, 20, 1, 1, 0, 8, 0, 0, 0, 0]
        ]);
        let corpse = json!([6, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0]);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, g89_actor(200, 1, 8, 6)], vec![], vec![corpse], 2),
            89161,
        )
        .unwrap();
        assert_eq!((st.actors[ruid].uc_form, st.actors[ruid].uc_minion_cap), (1, 2));
        assert!(st.actors[ruid].find_skill_slot_idx(SSID_UC_SUMMON_MINION).is_some());
        assert!(st.actors[ruid].find_skill_slot_idx(SSID_UC_RAISE_DEAD).is_some());
        let cands = generate_candidates_rs(&st, ruid, 32);
        assert!(
            !cands.iter().any(|c| c.kind == UC_SUMMON_MINION_KIND || c.kind == UC_RAISE_DEAD_KIND),
            "#126 paid UC summons (uc_summon_minion_999 & 20-Fat uc_raise_dead) must NOT auto-generate candidates"
        );
    }

    // Non-summon skill 1: `uc_blood_flight` (Necrosavant, unarmored, dist 1..=2 teleport ignoring ZoC)
    {
        let mut uc = make_uc_actor(5, 6, 40, 60, 80);
        uc["ucForm"] = json!(3);
        uc["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.uc_blood_flight", 4, 10, 1, 2, 0, 8, 0, 0, 0, 0]
        ]);
        let foe_adj = g89_actor(200, 1, 5, 7);
        let mut foe_arch = g89_actor(201, 1, 8, 6);
        foe_arch["isRng"] = json!(true);
        foe_arch["isBow"] = json!(true);
        foe_arch["pMaxR"] = json!(6);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, foe_adj, foe_arch], vec![], vec![], 2),
            89162,
        )
        .unwrap();
        let orig_t = st.actors[ruid].tile;
        let cands = generate_candidates_unpruned_rs(&st, ruid);
        let c_bf = cands
            .into_iter()
            .find(|c| c.kind == UC_BLOOD_FLIGHT_KIND)
            .expect("#126 uc_blood_flight must generate candidate");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c_bf, REGIME_DEFAULT), 1);
        assert_ne!(st.actors[ruid].tile, orig_t, "#126 uc_blood_flight must teleport actor");
        assert_eq!((st.actors[ruid].ap, st.actors[ruid].fat, st.actors[ruid].hp), (5, 50, 50));
    }

    // Soulbound Blood vanilla `actives.darkflight` (4 AP / 1 Fat, range 1..=6, skTileOk & R1 anti-solo-dive)
    {
        let mut blood = g89_actor(10, 0, 4, 6);
        blood["ap"] = json!(9);
        blood["fat"] = json!(0);
        blood["fatMax"] = json!(100);
        blood["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.darkflight", 4, 1, 1, 6, 0, 8, 0, 0, 0, 0]
        ]);
        blood["skTileOk"] = json!({
            "actives.darkflight": [[9, 6]]
        });
        let mut foe_melee = g89_actor(201, 1, 10, 6);
        foe_melee["isHvt"] = json!(true);

        // R1 with 0 nearby allies around (9, 6): pruned candidate generation blocks solo 6-hex dive into enemy ZoC.
        let (st_r1, ruid_r1, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![blood.clone(), foe_melee.clone()], vec![], vec![], 1),
            891620,
        )
        .unwrap();
        let cands_r1 = generate_candidates_rs(&st_r1, ruid_r1, 32);
        assert!(
            !cands_r1.iter().any(|c| c.kind == UC_BLOOD_FLIGHT_KIND),
            "R1 solo Darkflight into unsupported enemy ZoC must be suppressed"
        );

        // R2+: Darkflight generates UC_BLOOD_FLIGHT_KIND, resolves exact `actives.darkflight`, and teleports to (9, 6).
        let (mut st_r2, ruid_r2, smaps_r2) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![blood, foe_melee], vec![], vec![], 2),
            891621,
        )
        .unwrap();
        let cands_r2 = generate_candidates_rs(&st_r2, ruid_r2, 32);
        let c_df = cands_r2
            .into_iter()
            .find(|c| c.kind == UC_BLOOD_FLIGHT_KIND)
            .expect("R2+ Blood Soulbound actives.darkflight must generate candidate");
        assert_eq!(
            smaps_r2[ruid_r2].resolve_selected_skill_id(&st_r2.actors[ruid_r2], &c_df),
            "actives.darkflight"
        );
        assert_eq!(execute_candidate_rs(&mut st_r2, ruid_r2, &c_df, REGIME_DEFAULT), 1);
        assert_eq!((st_r2.actors[ruid_r2].ap, st_r2.actors[ruid_r2].fat), (5, 1));
        assert_eq!(
            (
                st_r2.map.pos_x[st_r2.actors[ruid_r2].tile as usize],
                st_r2.map.pos_y[st_r2.actors[ruid_r2].tile as usize]
            ),
            (9, 6)
        );
    }

    // Non-summon skill 2: `uc_consume_life` (9 AP / 0 Fat self buff)
    {
        let mut uc = make_uc_actor(5, 6, 40, 60, 80);
        uc["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.uc_consume_life", 9, 0, 0, 0, 0, 8, 0, 0, 0, 0]
        ]);
        let mut foe = g89_actor(200, 1, 7, 6);
        foe["hp"] = json!(35);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, foe], vec![], vec![], 2),
            89163,
        )
        .unwrap();
        let c_cl = generate_candidates_unpruned_rs(&st, ruid)
            .into_iter()
            .find(|c| c.kind == UC_CONSUME_LIFE_KIND)
            .expect("#126 uc_consume_life must generate candidate");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c_cl, REGIME_DEFAULT), 1);
        assert_eq!((st.actors[ruid].ap, st.actors[ruid].fat, st.actors[ruid].hp), (0, 40, 60));
        assert_ne!(
            st.actors[ruid].effects2 & (EFF2_UC_CONSUME_PENDING | EFF2_UC_CONSUME_PRIMED),
            0,
            "#126 uc_consume_life must set pending/primed effect"
        );
    }

    // Non-summon skill 3: `uc_funeral_shrouds` (Mummy stance toggle ON at 3 AP / 0 Fat)
    {
        let mut uc = make_uc_actor(5, 6, 45, 55, 80);
        uc["ucForm"] = json!(2);
        uc["ucSh"] = json!([200, 200]);
        uc["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.uc_funeral_shrouds", 3, 0, 0, 0, 0, 8, 0, 0, 0, 0]
        ]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, g89_actor(200, 1, 8, 6)], vec![], vec![], 2),
            89164,
        )
        .unwrap();
        let c_fs = generate_candidates_unpruned_rs(&st, ruid)
            .into_iter()
            .find(|c| c.kind == UC_FUNERAL_SHROUDS_KIND)
            .expect("#126 uc_funeral_shrouds must generate candidate");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c_fs, REGIME_DEFAULT), 1);
        assert_eq!(st.actors[ruid].ap, 6, "#126 uc_funeral_shrouds ON must spend 3 AP");
        assert_ne!(
            st.actors[ruid].effects2 & EFF2_UC_FUNERAL_SHROUDS,
            0,
            "#126 uc_funeral_shrouds must activate EFF2_UC_FUNERAL_SHROUDS"
        );
    }

    // Non-summon skill 4: `uc_infect_corpse` (Mummy, 9 AP / 10 Fat on adjacent empty corpse)
    {
        let mut uc = make_uc_actor(5, 6, 10, 90, 80);
        uc["ucForm"] = json!(2);
        uc["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.uc_infect_corpse", 9, 10, 1, 1, 0, 8, 0, 0, 0, 0]
        ]);
        let corpse = json!([6, 6, 100, 50, 0, 0, 0, 25, 25, 25, 25, 0, 0, 0, 1, 0]);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, g89_actor(200, 1, 7, 6)], vec![], vec![corpse], 2),
            89165,
        )
        .unwrap();
        let t_corpse = tile_at(&st, 6, 6);
        let c_ic = generate_candidates_unpruned_rs(&st, ruid)
            .into_iter()
            .find(|c| c.kind == UC_INFECT_CORPSE_KIND && c.dest_tile == t_corpse)
            .expect("#126 uc_infect_corpse must generate candidate on adjacent empty corpse (6,6)");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c_ic, REGIME_DEFAULT), 1);
        assert_eq!((st.actors[ruid].ap, st.actors[ruid].fat, st.actors[ruid].hp), (0, 20, 80));
    }

    // Non-summon skill 5: `uc_wave_of_terror` (9 AP / 15 Fat around adjacent living enemies)
    {
        let mut uc = make_uc_actor(5, 6, 10, 90, 80);
        uc["skSlots"] = json!([
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
            ["actives.uc_wave_of_terror", 9, 15, 0, 0, 0, 8, 0, 0, 0, 0]
        ]);
        let mut f1 = g89_actor(200, 1, 6, 6);
        f1["brav"] = json!(25);
        let mut f2 = g89_actor(201, 1, 5, 7);
        f2["brav"] = json!(25);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, f1, f2], vec![], vec![], 2),
            89166,
        )
        .unwrap();
        let c_wt = generate_candidates_unpruned_rs(&st, ruid)
            .into_iter()
            .find(|c| c.kind == UC_WAVE_OF_TERROR_KIND)
            .expect("#126 uc_wave_of_terror must generate candidate with adjacent living foes");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c_wt, REGIME_DEFAULT), 1);
        assert_eq!((st.actors[ruid].ap, st.actors[ruid].fat, st.actors[ruid].hp), (0, 25, 75));
    }

    // Non-summon skill 6: `uc_necrosavant_bite` — BOTH slot orders ([bite, slash] and [slash, bite]):
    //   - NEVER enters attack_primary
    //   - Deals 0 physical damage
    //   - Tests resistance (high bravery & PERK2_STATUS_RES)
    //   - Tests subjugation (EFF_CHARMED, side flip, charm_turns == 2 or 3 with UCPERK_NECROTIC_RESONANCE)
    //   - Tests faction restoration on expiry AND on caster death
    for bite_first in [true, false] {
        let mut uc = make_uc_actor(5, 6, 10, 90, 80);
        uc["ucForm"] = json!(3);
        uc["skSlots"] = if bite_first {
            json!([
                ["actives.uc_necrosavant_bite", 6, 15, 1, 1, 0, 9, 100, 0, 0, 0],
                ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]
            ])
        } else {
            json!([
                ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
                ["actives.uc_necrosavant_bite", 6, 15, 1, 1, 0, 9, 100, 0, 0, 0]
            ])
        };
        let mut foe = g89_actor(200, 1, 6, 6);
        foe["hp"] = json!(500);
        foe["hpMax"] = json!(500);
        foe["brav"] = json!(10);
        let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, foe], vec![], vec![], 2),
            89170 + u64::from(bite_first),
        )
        .unwrap();
        let bite_slot = st.actors[ruid]
            .find_skill_slot_idx(SSID_UC_NECROSAVANT_BITE)
            .expect("bite slot present");
        let slash_slot = st.actors[ruid]
            .find_skill_slot_idx(SSID_PRIMARY_MELEE)
            .expect("slash slot present");
        assert_eq!(
            st.actors[ruid].primary_attack_slot_idx(),
            Some(slash_slot),
            "#126 (bite_first={bite_first}): uc_necrosavant_bite must NEVER hijack primary_attack_slot_idx"
        );
        let cands = generate_candidates_unpruned_rs(&st, ruid);
        assert!(
            !cands.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && c.slot_idx == bite_slot as i8),
            "#126 (bite_first={bite_first}): uc_necrosavant_bite must NEVER appear under ATTACK_PRIMARY_KIND"
        );
        let c_bite = cands
            .iter()
            .find(|c| c.kind == UC_NECROSAVANT_BITE_KIND && c.target_uid == 1)
            .copied()
            .expect("#126: uc_necrosavant_bite candidate must be generated");
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c_bite, REGIME_DEFAULT), 1);
        assert_eq!(
            (st.actors[1].hp, st.actors[1].body_arm, st.actors[1].head_arm),
            (500, 100, 100),
            "#126 (bite_first={bite_first}): uc_necrosavant_bite must deal 0 physical damage"
        );
        assert_eq!((st.actors[ruid].ap, st.actors[ruid].fat, st.actors[ruid].hp), (3, 25, 75));
    }

    // Resistance & subjugation checks (high bravery, PERK2_STATUS_RES, low bravery 2t / 3t, expiry, caster death)
    let build_bite_state = |seed: u64, foe_brav: i32, foe_st_res: bool, with_resonance: bool| -> (FlatBattleState, usize) {
        let mut uc = make_uc_actor(5, 6, 10, 90, 80);
        uc["ucForm"] = json!(3);
        if with_resonance {
            uc["ucPks"] = json!(UCPERK_NECROTIC_RESONANCE);
            uc["perks"] = json!(["perk.uc_necrotic_resonance"]);
        }
        uc["skSlots"] = json!([
            ["actives.uc_necrosavant_bite", 6, 15, 1, 1, 0, 9, 100, 0, 0, 0],
            ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]
        ]);
        let mut foe = g89_actor(200, 1, 6, 6);
        foe["hp"] = json!(500);
        foe["hpMax"] = json!(500);
        foe["brav"] = json!(foe_brav);
        if foe_st_res {
            foe["hasStRes"] = json!(true);
        }
        let foe2 = g89_actor(201, 1, 12, 6);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![uc, foe, foe2], vec![], vec![], 2),
            seed,
        )
        .unwrap();
        if with_resonance {
            assert_ne!(st.actors[ruid].uc_perks & UCPERK_NECROTIC_RESONANCE, 0);
        }
        (st, ruid)
    };

    // High bravery resists cleanly
    let mut high_brav_resists = 0usize;
    for seed in 1..=20u64 {
        let (mut st, ruid) = build_bite_state(89200 + seed, 200, false, false);
        let c = CandidateAction::with_slot(UC_NECROSAVANT_BITE_KIND, 0, -1, 1, 88);
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c, REGIME_DEFAULT), 1);
        assert_eq!(st.actors[1].hp, 500);
        if (st.actors[1].effects & EFF_CHARMED) == 0 && st.actors[1].side == 1 {
            high_brav_resists += 1;
        }
    }
    assert!(
        high_brav_resists >= 15,
        "#126 high bravery (200) target must resist bite reliably (resisted {high_brav_resists}/20)"
    );

    // PERK2_STATUS_RES adds 50% resistance even against low-bravery targets
    let mut st_res_resists = 0usize;
    let mut no_res_resists = 0usize;
    for seed in 1..=40u64 {
        let (mut st_r, ruid_r) = build_bite_state(89300 + seed, 10, true, false);
        let c = CandidateAction::with_slot(UC_NECROSAVANT_BITE_KIND, 0, -1, 1, 88);
        assert_eq!(execute_candidate_rs(&mut st_r, ruid_r, &c, REGIME_DEFAULT), 1);
        if (st_r.actors[1].effects & EFF_CHARMED) == 0 {
            st_res_resists += 1;
        }
        let (mut st_n, ruid_n) = build_bite_state(89300 + seed, 10, false, false);
        assert_eq!(execute_candidate_rs(&mut st_n, ruid_n, &c, REGIME_DEFAULT), 1);
        if (st_n.actors[1].effects & EFF_CHARMED) == 0 {
            no_res_resists += 1;
        }
    }
    assert!(
        st_res_resists > no_res_resists && st_res_resists >= 10,
        "#126 PERK2_STATUS_RES must substantially increase bite resistance ({st_res_resists}/40 vs {no_res_resists}/40)"
    );

    // Subjugation success (2 turns base, 3 turns with UCPERK_NECROTIC_RESONANCE), expiry & caster death
    let mut sub_base: Option<(FlatBattleState, usize)> = None;
    for seed in 1..=30u64 {
        let (mut st, ruid) = build_bite_state(89400 + seed, 10, false, false);
        let c = CandidateAction::with_slot(UC_NECROSAVANT_BITE_KIND, 0, -1, 1, 88);
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c, REGIME_DEFAULT), 1);
        if (st.actors[1].effects & EFF_CHARMED) != 0 {
            assert_eq!(st.actors[1].hp, 500, "#126 subjugation must deal 0 physical damage");
            assert_eq!(st.actors[1].side, 0, "#126 subjugated foe must flip to caster side 0");
            assert_eq!(st.actors[1].orig_side, 1, "#126 orig_side must stay 1");
            assert_eq!(st.actors[1].charmed_by_uid, ruid as i16);
            assert_eq!(st.actors[1].charm_turns, 2, "#126 base subjugation duration must be 2 turns");
            sub_base = Some((st, ruid));
            break;
        }
    }
    let (st_sub, ruid_sub) = sub_base.expect("#126 low-bravery target must subjugate on at least one seed");

    // Necrotic Resonance extends subjugation to 3 turns
    let mut sub_res_ok = false;
    for seed in 1..=30u64 {
        let (mut st, ruid) = build_bite_state(89500 + seed, 10, false, true);
        let c = CandidateAction::with_slot(UC_NECROSAVANT_BITE_KIND, 0, -1, 1, 88);
        assert_eq!(execute_candidate_rs(&mut st, ruid, &c, REGIME_DEFAULT), 1);
        if (st.actors[1].effects & EFF_CHARMED) != 0 {
            assert_eq!(
                st.actors[1].charm_turns, 3,
                "#126 UCPERK_NECROTIC_RESONANCE must extend subjugation to 3 turns"
            );
            sub_res_ok = true;
            break;
        }
    }
    assert!(sub_res_ok, "#126 Necrotic Resonance subjugation case must trigger");

    // Faction restoration on turn expiry
    let mut st_exp = st_sub.clone();
    on_actor_turn_start(&mut st_exp, 1);
    assert_eq!(st_exp.actors[1].charm_turns, 1, "#126 after 1 turn, 1 charm turn must remain");
    assert_eq!(st_exp.actors[1].side, 0, "#126 after 1 turn, foe remains subjugated");
    on_actor_turn_start(&mut st_exp, 1);
    assert_eq!(st_exp.actors[1].effects & EFF_CHARMED, 0, "#126 after 2 turns, EFF_CHARMED must expire");
    assert_eq!(st_exp.actors[1].side, 1, "#126 on expiry, side must restore to orig_side 1");
    assert_eq!(st_exp.actors[1].charmed_by_uid, -1);

    // Faction restoration on caster death
    let mut st_dead = st_sub;
    on_actor_killed(&mut st_dead, Some(2), ruid_sub, false);
    assert!(!st_dead.actors[ruid_sub].alive());
    assert_eq!(st_dead.actors[1].effects & EFF_CHARMED, 0, "#126 caster death must clear EFF_CHARMED");
    assert_eq!(st_dead.actors[1].side, 1, "#126 caster death must restore victim faction to orig_side 1");
    assert_eq!(st_dead.actors[1].charmed_by_uid, -1);
}

// =============================================================================
// 7. #127: Negative Initiative Unbaking, Stepwise Recovery & 24-Frame Replay
// =============================================================================
#[test]
fn test_g89_127_negative_initiative_unbake_and_recovery() {
    let make_143298 = |live_init: i32| -> FlatActor {
        let mut a = g89_actor(143298, 1, 14, 14);
        a["hp"] = json!(18);
        a["hpMax"] = json!(90);
        a["fat"] = json!(49);
        a["fatMax"] = json!(49);
        a["bleedSt"] = json!(6);
        a["dazeT"] = json!(2);
        a["isNet"] = json!(true);
        a["hasSkr"] = json!(true);
        a["hasTmp"] = json!(true);
        a["tmpSt"] = json!(2);
        a["onsR"] = json!(1);
        a["wepM"] = json!(16); // sword so Tempo is enabled
        a["init"] = json!(live_init);
        if live_init == -45 {
            // Initiative 130 with two Tempo stacks; net, daze and bleeding leave a fifth; armour took 47 stamina.
            a["iniV"] = json!([130, 0.55 * 0.75 * 0.5, 0.5, 47, 0, 60, 0.5]);
        }
        let (st, _, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![g89_actor(100, 0, 5, 6), a], vec![], vec![], 5),
            89170,
        )
        .unwrap();
        st.actors[1]
    };

    // 7a. Exact reconstruction for -45, -30, and 0 / 20 / 40 / 100 controls (all < 0.05 error)
    let a_m45 = make_143298(-45);
    let a_m30 = make_143298(-30);
    assert!(
        (a_m45.stat_initiative() - (-45.0)).abs() < 0.05,
        "#127 init=-45 reconstructed to {}, expected -45.0",
        a_m45.stat_initiative()
    );
    assert!(
        (a_m30.stat_initiative() - (-30.0)).abs() < 0.05,
        "#127 init=-30 reconstructed to {}, expected -30.0",
        a_m30.stat_initiative()
    );
    assert!(
        a_m45.stat_initiative() < a_m30.stat_initiative(),
        "#127 signed stat_initiative() must distinguish -45 ({}) < -30 ({})",
        a_m45.stat_initiative(),
        a_m30.stat_initiative()
    );
    for ctrl in [0i32, 20, 40, 100] {
        let ac = make_143298(ctrl);
        assert!(
            (ac.stat_initiative() - (ctrl as f32)).abs() < 0.05,
            "#127 control init={ctrl} reconstructed to {}",
            ac.stat_initiative()
        );
    }

    // 7b. Step-by-step removal of Net -> Daze -> Bleed on -45:
    //     stat_initiative() increases monotonically at each step; effective_initiative() >= 0.0;
    //     dodge_bonus() >= 0!
    let mut rec_a = a_m45;
    rec_a.perks |= PERK_DODGE;
    let i0 = rec_a.stat_initiative();
    // The live turn order compares negative values too.
    assert_eq!(rec_a.effective_initiative(), i0);
    assert_eq!(rec_a.dodge_bonus(), 0, "#127 dodge_bonus() must clamp >= 0 on negative initiative");

    rec_a.effects &= !EFF_NET;
    let i1 = rec_a.stat_initiative();
    assert!(i1 > i0, "#127 removing Net must strictly increase stat_initiative ({i0} -> {i1})");

    rec_a.daze_turns = 0;
    rec_a.effects &= !EFF_DAZED;
    let i2 = rec_a.stat_initiative();
    assert!(i2 > i1, "#127 removing Daze must strictly increase stat_initiative ({i1} -> {i2})");

    rec_a.bleed_stacks = 0;
    let i3 = rec_a.stat_initiative();
    assert!(i3 > i2, "#127 removing Bleed must strictly increase stat_initiative ({i2} -> {i3})");
    assert!(rec_a.dodge_bonus() >= 0);

    // 7c. Historical replay of R8_PAL_T4 (req 54..63, actor 143298, -45) and
    //     R9b_PAL_NOB (req 108..116 / 130..135, actor 143266, -100 / -130 / -129).
    let replay_targets: [(&str, i64, &[i64]); 2] = [
        ("g88_r8_live_verify/R8_PAL_T4/diff.jsonl", 143298, &[52, 53, 54, 55, 56, 57, 58, 59, 60, 61]),
        (
            "g88_r9b_live_verify/R9b_PAL_NOB/diff.jsonl",
            143266,
            &[106, 107, 108, 109, 110, 111, 112, 113, 127, 128, 129, 130, 131, 132],
        ),
    ];
    for &(rel, target_ext_id, seqs) in &replay_targets {
        if !claude_project_dir().join(rel).exists() {
            continue;
        }
        for &seq in seqs {
            let rec = load_diff_non_macro_req_seq(rel, seq)
                .unwrap_or_else(|| panic!("#127 missing {rel} req_seq={seq}"));
            let live = &rec["live"];
            let raw_actors = live["actors"].as_array().unwrap();
            let (uid, live_init) = raw_actors
                .iter()
                .enumerate()
                .find_map(|(i, av)| {
                    if av.get("id").and_then(|x| x.as_i64()) == Some(target_ext_id) {
                        Some((i, av.get("init").and_then(|x| x.as_f64()).unwrap() as f32))
                    } else {
                        None
                    }
                })
                .unwrap_or_else(|| panic!("#127 actor {target_ext_id} missing in {rel} req_seq={seq}"));
            let (st, _, _) = parse_live_public_json_with_skill_maps(&live.to_string(), 89171).unwrap();
            let got = st.actors[uid].stat_initiative();
            assert!(
                (got - live_init).abs() < 0.05,
                "#127 replay {rel} req_seq={seq} actor {target_ext_id}: got {got}, expected {live_init}"
            );
        }
    }
}

// =============================================================================
// 8. #114: Bag Net 2H Fallback (`P3_PAL_01` req 44) & 3-Way `bagNetC` Semantics
// =============================================================================
#[test]
fn test_g89_114_bag_net_2h_fallback_and_p3_pal_01_req44() {
    let foe_near = g89_actor(200, 1, 7, 6); // dist 2 from (5,6)

    // 8a. Synthetic P3_PAL_01 req 44 conditions: ap=6, is2H=true, hasQH=true, bagNet=true, NO bagNetC.
    //     Must fall back to sw_ap = 4 (total = 9 AP > 6 AP) -> 0 throw_net candidates!
    {
        let mut a = g89_actor(141678, 0, 5, 6);
        a["ap"] = json!(6);
        a["is2H"] = json!(true);
        a["hasQH"] = json!(true);
        a["hasMThr"] = json!(true);
        a["bagNet"] = json!(true);
        let (st, ruid, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![a, foe_near.clone()], vec![], vec![], 5),
            89114,
        )
        .unwrap();
        assert_eq!(st.actors[ruid].bag_net_cost[0], -1, "#114 missing bagNetC must store sentinel -1");
        let (sw_ap, net_ap, net_fat) = st.actors[ruid].bag_net_ap_fat();
        assert_eq!((sw_ap, net_ap, net_fat), (4, 5, 19), "#114 2H + QH bag net fallback must be (4, 5, 19)");
        assert_eq!(sw_ap + net_ap, 9);
        let cands = generate_candidates_unpruned_rs(&st, ruid);
        assert!(
            !cands.iter().any(|c| c.kind == THROW_NET_KIND),
            "#114 P3_PAL_01 req 44: 6 AP with 9 AP total bag net must generate 0 throw_net candidates"
        );
    }

    // 8b. Explicit `[0, 5, 19]` `bagNetC` uses 0 swap AP (distinguished from missing `-1` and blocked `[-2, 0, 0]`).
    {
        let mut a_zero = g89_actor(141678, 0, 5, 6);
        a_zero["ap"] = json!(6);
        a_zero["is2H"] = json!(true);
        a_zero["hasQH"] = json!(true);
        a_zero["bagNet"] = json!(true);
        a_zero["bagNetC"] = json!([0, 5, 19]);
        let (st_z, ruid_z, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![a_zero, foe_near.clone()], vec![], vec![], 5),
            89115,
        )
        .unwrap();
        assert_eq!(st_z.actors[ruid_z].bag_net_cost[0], 0);
        assert_eq!(st_z.actors[ruid_z].bag_net_ap_fat(), (0, 5, 19));
        let cands_z = generate_candidates_unpruned_rs(&st_z, ruid_z);
        assert!(
            cands_z.iter().any(|c| c.kind == THROW_NET_KIND),
            "#114 explicit [0, 5, 19] bagNetC must allow 5-AP throw_net at 6 AP"
        );

        // Explicit blocked `[-2, 0, 0]` must block throw_net even at 9 AP with 1H + QH!
        let mut a_blk = g89_actor(141678, 0, 5, 6);
        a_blk["ap"] = json!(9);
        a_blk["is2H"] = json!(false);
        a_blk["hasQH"] = json!(true);
        a_blk["bagNet"] = json!(true);
        a_blk["bagNetC"] = json!([-2, 0, 0]);
        let (st_b, ruid_b, _) = parse_live_public_json_with_skill_maps(
            &g89_payload(vec![a_blk, foe_near], vec![], vec![], 5),
            89116,
        )
        .unwrap();
        assert_eq!(st_b.actors[ruid_b].bag_net_cost[0], -2, "#114 blocked bagNetC must store sentinel -2");
        let (sw_b, ap_b, _) = st_b.actors[ruid_b].bag_net_ap_fat();
        assert!(sw_b + ap_b > 9, "#114 blocked [-2, 0, 0] must return unaffordable cost, got ({sw_b}, {ap_b})");
        let cands_b = generate_candidates_unpruned_rs(&st_b, ruid_b);
        assert!(
            !cands_b.iter().any(|c| c.kind == THROW_NET_KIND),
            "#114 explicit blocked [-2, 0, 0] bagNetC must produce 0 throw_net candidates"
        );
    }

    // 8c. Real historical replay of P3_PAL_01 req 44 (`req_seq = 42`, actor 141678 at 6 AP, 2H Crossbow).
    if let Some(rec) = load_diff_non_macro_req_seq("g885/live_ab/P3_PAL_01/diff.jsonl", 42) {
        let (st, ruid, _) =
            parse_live_public_json_with_skill_maps(&rec["live"].to_string(), 89117).unwrap();
        assert_eq!(st.actors[ruid].ap, 6);
        assert!(st.actors[ruid].is_2h());
        assert_eq!(st.actors[ruid].bag_net_ap_fat().0, 4);
        let cands = generate_candidates_unpruned_rs(&st, ruid);
        assert!(
            !cands.iter().any(|c| c.kind == THROW_NET_KIND),
            "#114 replay P3_PAL_01 req 44 (req_seq=42): 6 AP 2H unit must emit 0 throw_net candidates"
        );
    }
}
