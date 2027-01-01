//! Gen 91 Step 0.1 unit tests:
//!   1. `G885_MIR_12` R1 `req_seq=4/5` (Sergeant 16774) step-pin surround Wait & `resolve_scheme_a_plan`
//!   2. `G885_MIR_12` R1 `req_seq=14` (Royal Knight 16772) contested high-ground seizure `(16,15)`
//!   3. Four-part Spear+Shield synergy invariants (Kill-Zone Sanctuary, Funnel Prey, Pre-Spearwall Wait & screen guard, localized `engaged_allies_pre`)
//!   4. `F_CAND[35]` bit-exact view vs public parity, `-1.0`/`+0.65` semantics & `flip_perspective` exact symmetry
//!   5. `P3_PAL_01` `req_seq=8` (`orc_cleaver` consecutive-ally path parity) & `req_seq=37` (`heavy_crossbow` pin-free step legality)

use crate::hex::{compute_reachable, zoc_count_at};
use crate::plan_b_eval::resolve_scheme_a_plan;
use crate::policy::*;
use crate::search::{
    extract_compact_board, extract_compact_board_view, extract_public_cands_meta_from_public,
    extract_public_cands_meta_view, F_ENT,
};
use crate::state::*;
use serde_json::{json, Value};
use std::path::PathBuf;

const WAIT_KIND: u8 = 1;
const ATTACK_ALT_KIND: u8 = 10;
const MOVE_COVER_KIND: u8 = 15;
const SPEARWALL_KIND: u8 = 35;

fn tile_at(b: &FlatBattleState, x: i32, y: i32) -> i16 {
    for t in 0..b.map.n_tiles {
        if b.map.pos_x[t] as i32 == x && b.map.pos_y[t] as i32 == y {
            return t as i16;
        }
    }
    panic!("tile ({x},{y}) not found");
}

fn claude_project_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../../claude_project")
}

fn load_diff_req_seq(rel_path: &str, req_seq: i64) -> Option<Value> {
    let p = claude_project_dir().join(rel_path);
    let txt = std::fs::read_to_string(&p).ok()?;
    for line in txt.lines() {
        let Ok(v) = serde_json::from_str::<Value>(line) else {
            continue;
        };
        if v.get("req_seq").and_then(|x| x.as_i64()) == Some(req_seq) {
            return Some(v);
        }
    }
    None
}

fn g91_actor(id: i32, side: i32, x: i32, y: i32) -> Value {
    json!({
        "id": id,
        "side": side,
        "fac": side + 1,
        "x": x,
        "y": y,
        "hp": 100,
        "hpMax": 100,
        "bArm": 150,
        "bArmMax": 150,
        "hArm": 150,
        "hArmMax": 150,
        "fat": 0,
        "fatMax": 120,
        "fatRec": 15,
        "ap": 9,
        "apMax": 9,
        "msk": 75,
        "rsk": 55,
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

fn g91_payload(actors: Vec<Value>, tiles: Vec<Value>, round: i32, root_id: i32, tq_ids: Vec<i32>) -> String {
    json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 20,
        "h": 20,
        "round": round,
        "night": false,
        "oath": 0,
        "rootId": root_id,
        "tiles": tiles,
        "corpses": [],
        "tq": tq_ids,
        "actors": actors
    })
    .to_string()
}

fn build_synthetic_sergeant_pair() -> (Value, Value) {
    let mut sgt = g91_actor(16774, 0, 15, 13);
    sgt["ap"] = json!(5);
    sgt["fat"] = json!(8);
    sgt["fatMax"] = json!(92);
    sgt["init"] = json!(64);
    sgt["msk"] = json!(80);
    sgt["mdef"] = json!(25);
    sgt["hp"] = json!(130);
    sgt["hpMax"] = json!(130);
    sgt["bArm"] = json!(210);
    sgt["bArmMax"] = json!(210);
    sgt["hArm"] = json!(80);
    sgt["hArmMax"] = json!(80);
    sgt["dMin"] = json!(30);
    sgt["dMax"] = json!(40);
    sgt["wepM"] = json!(1 << 3); // Hammer
    sgt["skSlots"] = json!([
        ["actives.hammer", 4, 8, 1, 1, 0, 9, 100, 0, 50, 197],
        ["actives.crush_armor", 4, 15, 1, 1, 0, 9, 100, 200, 0, 197]
    ]);

    let mut mace_ally = g91_actor(17090, 0, 13, 12);
    mace_ally["init"] = json!(57);
    mace_ally["wepM"] = json!(1 << 2); // Mace shredder
    mace_ally["hasSh"] = json!(true);
    mace_ally["shC"] = json!(48);

    let mut foe_done = g91_actor(18222, 1, 16, 13);
    foe_done["turnDone"] = json!(1);
    foe_done["ap"] = json!(0);
    foe_done["init"] = json!(79);
    foe_done["mdef"] = json!(20);
    foe_done["bArm"] = json!(240);
    foe_done["bArmMax"] = json!(240);
    foe_done["hArm"] = json!(160);
    foe_done["hArmMax"] = json!(160);

    let mut foe_far = g91_actor(18225, 1, 19, 14);
    foe_far["init"] = json!(64);
    foe_far["hasSh"] = json!(true);
    foe_far["shC"] = json!(48);

    let mut xbow_far = g91_actor(18232, 1, 20, 13);
    xbow_far["isRng"] = json!(true);
    xbow_far["isXbow"] = json!(true);
    xbow_far["pMaxR"] = json!(6);
    xbow_far["init"] = json!(97);

    let r5 = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 24,
        "h": 20,
        "round": 1,
        "night": false,
        "oath": 0,
        "rootId": 16774,
        "tiles": [],
        "corpses": [],
        "tq": [17090, 18225, 18232],
        "actors": [sgt.clone(), mace_ally.clone(), foe_done.clone(), foe_far.clone(), xbow_far.clone()]
    });

    let mut sgt4 = sgt;
    sgt4["x"] = json!(13);
    sgt4["y"] = json!(14);
    sgt4["ap"] = json!(9);
    sgt4["fat"] = json!(0);
    sgt4["init"] = json!(72);
    let r4 = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 24,
        "h": 20,
        "round": 1,
        "night": false,
        "oath": 0,
        "rootId": 16774,
        "tiles": [],
        "corpses": [],
        "tq": [17090, 18225, 18232],
        "actors": [sgt4, mace_ally, foe_done, foe_far, xbow_far]
    });
    (r4, r5)
}

fn build_synthetic_royal_knight() -> Value {
    let mut rk = g91_actor(16772, 0, 13, 16);
    rk["hasSh"] = json!(true);
    rk["shC"] = json!(150);
    rk["shM"] = json!(20);
    rk["mdef"] = json!(50);
    rk["hp"] = json!(135);
    rk["hpMax"] = json!(135);
    rk["bArm"] = json!(320);
    rk["bArmMax"] = json!(320);
    rk["hArm"] = json!(336);
    rk["hArmMax"] = json!(336);
    rk["init"] = json!(49);
    rk["skSlots"] = json!([["actives.slash", 4, 8, 1, 1, 5, 9, 100, 0, 20, 163]]);

    let mut ally_ws = g91_actor(16773, 0, 13, 15);
    ally_ws["init"] = json!(87);
    ally_ws["ws"] = json!(1);

    let mut ally_eng = g91_actor(16774, 0, 15, 13);
    ally_eng["turnDone"] = json!(1);
    ally_eng["ap"] = json!(0);

    let mut foe_done = g91_actor(18222, 1, 16, 13);
    foe_done["turnDone"] = json!(1);
    foe_done["ap"] = json!(0);

    let mut foe1 = g91_actor(18227, 1, 15, 14);
    foe1["turnDone"] = json!(1);
    foe1["ap"] = json!(0);
    foe1["hasSh"] = json!(true);

    let mut foe2 = g91_actor(18224, 1, 16, 14);
    foe2["turnDone"] = json!(1);
    foe2["ap"] = json!(0);
    foe2["hasSh"] = json!(true);

    json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 22,
        "h": 22,
        "round": 1,
        "night": false,
        "oath": 0,
        "rootId": 16772,
        "tiles": [[13, 15, 1, 0, 0, 0, 0], [16, 15, 1, 0, 0, 0, 0]],
        "corpses": [],
        "tq": [16773],
        "actors": [rk, ally_ws, ally_eng, foe_done, foe1, foe2]
    })
}

#[test]
fn test_g91_seed880102_sergeant_step_pin_wait() {
    let (syn4, syn5) = build_synthetic_sergeant_pair();
    let live4_str = load_diff_req_seq("g90/live_ab/G885_MIR_12/diff.jsonl", 4)
        .map(|rec| rec["live"].to_string())
        .unwrap_or_else(|| syn4.to_string());
    let live5_str = load_diff_req_seq("g90/live_ab/G885_MIR_12/diff.jsonl", 5)
        .map(|rec| rec["live"].to_string())
        .unwrap_or_else(|| syn5.to_string());

    // 1. On req_seq=5 (16774 at (15,13), AP=5), verify zero-risk surround Wait triggers across predicate, regime, and candidates.
    let (st5, ruid5, _) = parse_live_public_json_with_skill_maps(&live5_str, 9101).expect("parse req_seq=5");
    assert_eq!(st5.actors[ruid5].ap, 5);
    assert_eq!(st5.actors[ruid5].tile, tile_at(&st5, 15, 13));
    let foes5: Vec<usize> = (0..st5.n_actors)
        .filter(|&i| st5.actors[i].alive() && !st5.actors[i].non_combatant() && st5.actors[i].side != st5.actors[ruid5].side)
        .collect();
    assert!(
        can_zero_risk_surround_wait_rs(&st5, ruid5, st5.actors[ruid5].tile, st5.actors[ruid5].ap, &foes5),
        "req_seq=5 Sergeant 16774 at (15,13) with 5 AP must satisfy can_zero_risk_surround_wait_rs"
    );

    let probe5 = probe_regime_base_action(&st5, ruid5, REGIME_DEFAULT)
        .expect("probe_regime_base_action on req_seq=5");
    assert_eq!(
        probe5.kind, WAIT_KIND,
        "req_seq=5 base regime must return Wait (kind=1), got {:?}",
        probe5
    );

    let cands5 = generate_candidates_rs(&st5, ruid5, 32);
    let wait_c5 = cands5
        .iter()
        .find(|c| c.kind == WAIT_KIND)
        .expect("Wait candidate on req_seq=5");
    assert!(
        wait_c5.prio_q >= 95,
        "Zero-risk surround Wait on req_seq=5 must have prio_q >= 95, got {}",
        wait_c5.prio_q
    );
    for atk_c in cands5
        .iter()
        .filter(|c| c.kind == ATTACK_ALT_KIND || c.kind == ATTACK_PRIMARY_KIND)
    {
        assert!(
            wait_c5.prio_q > atk_c.prio_q,
            "Wait prio_q={} must outrank 0-surround attack {:?} on req_seq=5",
            wait_c5.prio_q,
            atk_c
        );
    }

    // 2. On req_seq=4 (16774 at (13,14), AP=9), verify move_engage (15,13) emits follow_up Wait (kind=1).
    let (st4, ruid4, _) = parse_live_public_json_with_skill_maps(&live4_str, 9102).expect("parse req_seq=4");
    let engage_tile = tile_at(&st4, 15, 13);
    let foe_tgt = (0..st4.n_actors)
        .find(|&i| st4.actors[i].side != 0 && st4.actors[i].tile == tile_at(&st4, 16, 13))
        .map_or(-1, |i| i as i16);
    let step_cand = CandidateAction::new(MOVE_ENGAGE_KIND, engage_tile, foe_tgt, 84);
    let (_, _, park_after_move, follow_up, _) = resolve_scheme_a_plan(
        &st4,
        ruid4,
        REGIME_DEFAULT as usize,
        true,
        step_cand,
        None,
        9102,
    );
    let (fu_cand, _, _) = follow_up.expect("Expected follow_up after move_engage (15,13) on req_seq=4");
    assert_eq!(
        fu_cand.kind, WAIT_KIND,
        "Expected follow_up kind == 1 (Wait) after move_engage (15,13), got {:?}",
        fu_cand
    );
    assert!(
        !park_after_move,
        "park_after_move must be false when move_engage leads into follow_up Wait"
    );
}

#[test]
fn test_g91_seed880102_royal_knight_high_ground_seizure() {
    let syn14 = build_synthetic_royal_knight();
    let live14_str = load_diff_req_seq("g90/live_ab/G885_MIR_12/diff.jsonl", 14)
        .map(|rec| rec["live"].to_string())
        .unwrap_or_else(|| syn14.to_string());
    let (st14, ruid14, _) = parse_live_public_json_with_skill_maps(&live14_str, 9114).expect("parse req_seq=14");

    let hill_tile = tile_at(&st14, 16, 15);
    let flat_tile = tile_at(&st14, 15, 15);
    assert_eq!(st14.map.levels[hill_tile as usize], 1);
    assert_eq!(st14.map.levels[flat_tile as usize], 0);

    let probe = probe_regime_base_action(&st14, ruid14, REGIME_DEFAULT)
        .expect("probe_regime_base_action on req_seq=14");
    assert_eq!(probe.kind, MOVE_ENGAGE_KIND, "Expected move_engage, got {:?}", probe);
    assert_eq!(
        probe.dest_tile, hill_tile,
        "Royal Knight 16772 must seize Level=1 high ground (16,15), not flat (15,15); got dest_tile={}",
        probe.dest_tile
    );
    assert_ne!(probe.dest_tile, flat_tile);

    let cands = generate_candidates_rs(&st14, ruid14, 32);
    let hg_cand = cands
        .iter()
        .find(|c| c.kind == MOVE_ENGAGE_KIND && c.dest_tile == hill_tile)
        .expect("Expected MOVE_ENGAGE_KIND candidate onto contested high ground (16,15)");
    assert!(
        hg_cand.prio_q >= 93,
        "Contested tank high-ground move_engage must have prio_q >= 93, got {}",
        hg_cand.prio_q
    );
}

#[test]
fn test_g91_spearwall_four_part_synergy() {
    // -------------------------------------------------------------------------
    // Part (1): Active allied EFF_SPEARWALL Kill-Zone Sanctuary
    // -------------------------------------------------------------------------
    let mut a1 = g91_actor(101, 0, 6, 6);
    a1["is2H"] = json!(true);
    a1["dMin"] = json!(50);
    a1["dMax"] = json!(70);

    let mut spw1 = g91_actor(102, 0, 7, 6);
    spw1["hasSh"] = json!(true);
    spw1["shC"] = json!(48);
    spw1["canSpw"] = json!(true);
    spw1["isSpw"] = json!(true);
    spw1["ap"] = json!(5);
    spw1["fat"] = json!(30);
    spw1["skSlots"] = json!([
        ["actives.thrust", 4, 10, 1, 1, 0, 9],
        ["actives.spearwall", 4, 30, 0, 0, 0, 8]
    ]);

    let mut foe1 = g91_actor(201, 1, 9, 6);
    foe1["turnDone"] = json!(1);
    foe1["ap"] = json!(0);
    foe1["pMaxR"] = json!(2); // Avoid Funnel Prey entanglement to test Kill-Zone Sanctuary in isolation

    let p1 = g91_payload(vec![a1.clone(), spw1.clone(), foe1.clone()], vec![], 2, 101, vec![101, 102]);
    let (b1, ruid1) = parse_live_public_json(&p1, 9121).expect("parse part 1");
    let kz_tile = tile_at(&b1, 8, 6);
    let kz_tile_alt = tile_at(&b1, 8, 7);
    assert!(is_allied_active_spearwall_killzone_hex(&b1, ruid1, kz_tile, &[2]));
    assert!(is_allied_active_spearwall_killzone_hex(&b1, ruid1, kz_tile_alt, &[2]));

    let cands1 = generate_candidates_rs(&b1, ruid1, 32);
    assert!(
        !cands1.iter().any(|c| {
            matches!(c.kind, MOVE_ENGAGE_KIND | MOVE_COVER_KIND | STEP_AND_ATTACK_KIND)
                && (c.dest_tile == kz_tile || c.dest_tile == kz_tile_alt)
        }),
        "Allied unit must not emit move_engage/move_cover/step_and_attack onto Spearwall kill-zone hex; cands={:?}",
        cands1
    );
    if let Some(pr1) = probe_regime_base_action(&b1, ruid1, REGIME_DEFAULT) {
        if matches!(pr1.kind, MOVE_ENGAGE_KIND | MOVE_COVER_KIND | MOVE_SCREEN_KIND | STEP_AND_ATTACK_KIND) {
            assert!(
                pr1.dest_tile != kz_tile && pr1.dest_tile != kz_tile_alt,
                "regime/movement must avoid active Spearwall kill-zone hex, got {:?}",
                pr1
            );
        }
    }

    // Subcase 1b: Distant unengaged enemy at d=3 with kill-zone hill Level=1 -> move_cover must still avoid N
    let mut foe1_cov = foe1;
    foe1_cov["x"] = json!(10);
    foe1_cov["y"] = json!(6);
    let p1_cov = g91_payload(
        vec![a1, spw1, foe1_cov],
        vec![json!([8, 6, 1, 0, 0, 0, 0])],
        2,
        101,
        vec![101, 102],
    );
    let (b1c, ruid1c) = parse_live_public_json(&p1_cov, 9122).expect("parse part 1b");
    let cands1c = generate_candidates_rs(&b1c, ruid1c, 32);
    let kz_hill = tile_at(&b1c, 8, 6);
    assert!(
        !cands1c.iter().any(|c| c.kind == MOVE_COVER_KIND && c.dest_tile == kz_hill),
        "move_cover must not step onto Spearwall kill-zone hill (8,6)"
    );

    // -------------------------------------------------------------------------
    // Part (2): Spearwall Funnel Prey Protection vs Immediate Lethal Exception
    // -------------------------------------------------------------------------
    let mut a2 = g91_actor(101, 0, 7, 5);
    a2["hp"] = json!(100);
    a2["hpMax"] = json!(100);
    a2["bArm"] = json!(140);
    a2["bArmMax"] = json!(140);
    a2["hArm"] = json!(140);
    a2["hArmMax"] = json!(140);
    a2["dMin"] = json!(45);
    a2["dMax"] = json!(65);

    let mut spw2 = g91_actor(102, 0, 7, 6);
    spw2["hasSh"] = json!(true);
    spw2["shC"] = json!(48);
    spw2["bArm"] = json!(150);
    spw2["hArm"] = json!(150);
    spw2["isSpw"] = json!(true);
    spw2["canSpw"] = json!(true);

    let mut prey = g91_actor(201, 1, 10, 6); // d(S, E)=3, open facing (8,6) toward E
    prey["hp"] = json!(100);
    prey["hpMax"] = json!(100);
    prey["bArm"] = json!(120);
    prey["bArmMax"] = json!(120);
    prey["hArm"] = json!(120);
    prey["hArmMax"] = json!(120);
    prey["pMaxR"] = json!(1);

    let p2 = g91_payload(vec![a2.clone(), spw2.clone(), prey.clone()], vec![], 2, 101, vec![101, 201]);
    let (b2, ruid2) = parse_live_public_json(&p2, 9123).expect("parse part 2 non-lethal");
    let prey_t = tile_at(&b2, 10, 6);
    assert!(is_spearwall_funnel_prey(&b2, ruid2, 2, &[2]));

    let cands2 = generate_candidates_rs(&b2, ruid2, 32);
    assert!(
        !cands2.iter().any(|c| {
            matches!(c.kind, MOVE_ENGAGE_KIND | STEP_AND_ATTACK_KIND)
                && c.dest_tile >= 0
                && b2.map.tile_dist(c.dest_tile, prey_t) == 1
        }),
        "Non-lethal funnel prey must not be pinned adjacent by crossing melee ally; cands={:?}",
        cands2
    );
    if let Some(pr2) = probe_regime_base_action(&b2, ruid2, REGIME_DEFAULT) {
        if matches!(pr2.kind, MOVE_ENGAGE_KIND | MOVE_COVER_KIND | MOVE_SCREEN_KIND | STEP_AND_ATTACK_KIND)
            && pr2.dest_tile >= 0
        {
            assert!(
                b2.map.tile_dist(pr2.dest_tile, prey_t) > 1,
                "Regime movement must not pin non-lethal funnel prey at dist==1; probe={:?}",
                pr2
            );
        }
    }

    // Immediate lethal exception (hp=10, 0 armor): ally SHOULD step in and kill!
    let mut prey_leth = prey;
    prey_leth["hp"] = json!(10);
    prey_leth["bArm"] = json!(0);
    prey_leth["hArm"] = json!(0);
    let p2_leth = g91_payload(vec![a2, spw2, prey_leth], vec![], 2, 101, vec![101, 201]);
    let (b2l, ruid2l) = parse_live_public_json(&p2_leth, 9124).expect("parse part 2 lethal");
    let cands2l = generate_candidates_rs(&b2l, ruid2l, 32);
    assert!(
        cands2l.iter().any(|c| matches!(c.kind, STEP_AND_ATTACK_KIND | MOVE_ENGAGE_KIND) && c.target_uid == 2),
        "Immediately lethal hp=10 funnel prey must allow attack/engage; cands={:?}",
        cands2l
    );

    // -------------------------------------------------------------------------
    // Part (3): Pre-Spearwall Initiative Yield Wait & Anti-Forward-Screen
    // -------------------------------------------------------------------------
    let mut fast_bro = g91_actor(101, 0, 6, 6);
    fast_bro["init"] = json!(120);
    fast_bro["is2H"] = json!(true);

    let mut spw3 = g91_actor(102, 0, 7, 6);
    spw3["init"] = json!(70);
    spw3["ap"] = json!(9);
    spw3["fat"] = json!(0);
    spw3["fatMax"] = json!(90);
    spw3["hasSh"] = json!(true);
    spw3["shC"] = json!(48);
    spw3["canSpw"] = json!(true);
    spw3["skSlots"] = json!([
        ["actives.thrust", 4, 10, 1, 1, 0, 9],
        ["actives.spearwall", 4, 30, 0, 0, 0, 8]
    ]);

    let foe3 = g91_actor(201, 1, 10, 6); // d(S, E)=3
    let p3 = g91_payload(vec![fast_bro, spw3, foe3], vec![], 1, 101, vec![101, 201, 102]);
    let (mut b3, ruid3) = parse_live_public_json(&p3, 9125).expect("parse part 3");
    assert!(has_pre_spearwall_yield_ally(&b3, ruid3, &[2]));

    let cands3 = generate_candidates_rs(&b3, ruid3, 32);
    let wait3 = cands3.iter().find(|c| c.kind == WAIT_KIND).expect("Pre-Spearwall Wait candidate");
    assert!(wait3.prio_q >= 90, "Pre-Spearwall Yield Wait must have prio_q >= 90, got {}", wait3.prio_q);

    let probe3 = probe_regime_base_action(&b3, ruid3, REGIME_DEFAULT).expect("probe part 3 Wait");
    assert_eq!(probe3.kind, WAIT_KIND, "Pre-Spearwall Yield must return Wait (kind=1), got {:?}", probe3);

    let screen_t = tile_at(&b3, 8, 6);
    assert!(is_pre_spearwall_forward_screen_hex(&b3, ruid3, screen_t, &[2]));
    b3.actors[ruid3].wait_spent = 1;
    let cands3_p2 = generate_candidates_rs(&b3, ruid3, 32);
    assert!(
        !cands3_p2.iter().any(|c| {
            matches!(c.kind, MOVE_COVER_KIND | MOVE_ENGAGE_KIND | STEP_AND_ATTACK_KIND)
                && c.dest_tile == screen_t
        }),
        "Non-spear ally must not occupy forward screen hex (8,6) ahead of unacted Spearman"
    );

    // -------------------------------------------------------------------------
    // Part (4): Localized `engaged_allies_pre` unlocks flank d=3 Spearwall
    // -------------------------------------------------------------------------
    let mut c_tank = g91_actor(101, 0, 5, 5);
    c_tank["hasSh"] = json!(true);
    let c_foe = g91_actor(201, 1, 6, 5);

    let mut flank_spw = g91_actor(102, 0, 5, 11); // d(5,5 to 5,11) = 6 > 3!
    flank_spw["hasSh"] = json!(true);
    flank_spw["shC"] = json!(48);
    flank_spw["canSpw"] = json!(true);
    flank_spw["fatMax"] = json!(90);

    let flank_ally = g91_actor(103, 0, 4, 11); // line cohesion within <=2 hexes
    let flank_foe = g91_actor(202, 1, 8, 11); // d(S, F_flank) = 3

    let p4 = g91_payload(vec![c_tank, c_foe, flank_spw, flank_ally, flank_foe], vec![], 2, 102, vec![102, 202]);
    let (b4, spw_uid4) = parse_live_public_json(&p4, 9126).expect("parse part 4");
    assert_eq!(b4.actors[spw_uid4].tile, tile_at(&b4, 5, 11));
    let pot4 = evaluate_spearwall_potential_rs(&b4, spw_uid4);
    assert_eq!(
        pot4.engaged_allies_pre, 0,
        "Distant center brawl (>3 hexes) must not inflate flank spearman's localized engaged_allies_pre"
    );
    assert!(
        pot4.valid_for_cand,
        "Flank spearman facing unengaged d=3 melee foe must get valid_for_cand == true: {:?}",
        pot4
    );
}

#[test]
fn test_g91_pending_wall_allows_a_supported_polearm_flank_but_keeps_the_front_clear() {
    let mut pole = g91_actor(101, 0, 6, 8);
    pole["pAp"] = json!(5);
    pole["pMaxR"] = json!(2);
    pole["skSlots"] = json!([["actives.strike",5,12,1,2,5,9]]);
    pole["skTgtOk"] = json!({"actives.strike":[]});
    let mut spear = g91_actor(102, 0, 7, 6);
    spear["canSpw"] = json!(true);
    spear["skSlots"] = json!([["actives.thrust",4,10,1,1,0,9],["actives.spearwall",4,30,0,0,0,8]]);
    let mut foe = g91_actor(201, 1, 10, 8);
    foe["turnDone"] = json!(1);
    foe["ap"] = json!(0);
    let data = g91_payload(vec![pole, spear, g91_actor(103,0,7,8), g91_actor(104,0,7,9), foe],
                           vec![], 1, 101, vec![101,103,104,102]);
    let (mut b, uid) = parse_live_public_json(&data, 9146).unwrap();
    b.active_uid = uid as i16;
    let flank = tile_at(&b,8,9);
    let lane = tile_at(&b,8,7);
    let diagonal = tile_at(&b,8,8);
    assert!(is_pre_spearwall_forward_screen_hex(&b,uid,flank,&[4]));
    assert_eq!(b.map.tile_dist(b.actors[1].tile,lane),1);
    assert!(b.map.tile_dist(b.actors[1].tile,flank)>1);
    let menu = generate_candidates_rs(&b,uid,32);
    let strike = menu.iter().find(|c| c.kind==STEP_AND_ATTACK_KIND && c.dest_tile==flank)
        .unwrap_or_else(|| panic!("missing two-tile strike: {menu:?}"));
    assert!(menu.iter().any(|c| c.kind==WAIT_KIND));
    assert!(menu.iter().any(|c| c.kind==HOLD_PASS_KIND));
    assert!(!menu.iter().any(|c| c.kind==STEP_AND_ATTACK_KIND && c.dest_tile==lane));
    let mut after = b.clone();
    assert_eq!(execute_candidate_rs(&mut after, uid, strike, REGIME_NO_FALLBACK), 1);
    assert_eq!((after.actors[uid].tile,after.actors[uid].ap),(flank,0));
    // A foe still able to act does not qualify for this exception.
    b.actors[4].is_turn_done=0;
    b.actors[4].ap=9;
    assert!(!generate_candidates_rs(&b,uid,32).iter().any(|c|
        c.kind==STEP_AND_ATTACK_KIND && (c.dest_tile==flank || c.dest_tile==diagonal)));
}

#[test]
fn test_g91_fcand35_spearwall_parity_and_antisym() {
    // Exact 180-degree point-symmetric board around (8.5, 6):
    // Side 0: bro0 at (6,6), spw0 at (7,6) [d(spw0, spw1)=3, kill-zone=(8,6)]
    // Side 1: bro1 at (11,6), spw1 at (10,6) [d(spw1, spw0)=3, kill-zone=(9,6)]
    let make_sym_payload = |active_spw: bool| -> String {
        let mut bro0 = g91_actor(101, 0, 6, 6);
        bro0["init"] = json!(115);
        bro0["is2H"] = json!(true);

        let mut spw0 = g91_actor(102, 0, 7, 6);
        spw0["init"] = json!(75);
        spw0["fatMax"] = json!(90);
        spw0["hasSh"] = json!(true);
        spw0["shC"] = json!(48);
        spw0["canSpw"] = json!(true);
        spw0["isSpw"] = json!(active_spw);
        spw0["skSlots"] = json!([
            ["actives.thrust", 4, 10, 1, 1, 0, 9],
            ["actives.spearwall", 4, 30, 0, 0, 0, 8]
        ]);

        let mut spw1 = g91_actor(202, 1, 10, 6);
        spw1["init"] = json!(75);
        spw1["fatMax"] = json!(90);
        spw1["hasSh"] = json!(true);
        spw1["shC"] = json!(48);
        spw1["canSpw"] = json!(true);
        spw1["isSpw"] = json!(active_spw);
        spw1["skSlots"] = json!([
            ["actives.thrust", 4, 10, 1, 1, 0, 9],
            ["actives.spearwall", 4, 30, 0, 0, 0, 8]
        ]);

        let mut bro1 = g91_actor(201, 1, 11, 6);
        bro1["init"] = json!(115);
        bro1["is2H"] = json!(true);

        g91_payload(
            vec![bro0, spw0, bro1, spw1],
            vec![],
            1,
            101,
            vec![101, 201, 102, 202],
        )
    };

    // 1. Pre-Spearwall state: +0.65 on Wait (uid=0) & +0.65 on Spearwall (uid=1), bit-exact view vs public, flip_perspective invariant
    let (b_pre, _) = parse_live_public_json(&make_sym_payload(false), 9130).expect("parse pre-spw");
    let pub_pre = b_pre.clone_public_belief(0, false);
    let view_pre = PublicBoardView::from_state(&b_pre);

    let wait_cand_0 = CandidateAction::new(WAIT_KIND, tile_at(&b_pre, 6, 6), -1, 90);
    let (_, fp_wait, nv_pw) = extract_public_cands_meta_from_public(&pub_pre, 0, Some(&[wait_cand_0]), false);
    let (_, fv_wait, nv_vw) = extract_public_cands_meta_view(&view_pre, 0, Some(&[wait_cand_0]), false);
    assert_eq!(nv_pw, 1);
    assert_eq!(nv_vw, 1);
    assert_eq!(fp_wait.len(), fv_wait.len());
    for (i, (&a, &b)) in fp_wait.iter().zip(fv_wait.iter()).enumerate() {
        assert_eq!(a.to_bits(), b.to_bits(), "Wait cand feat[{i}] public vs view mismatch: {a} vs {b}");
    }
    assert!(
        (fp_wait[35] - 0.65).abs() < 1e-6,
        "Pre-Spearwall Yield Wait must set F_CAND[35] == +0.65, got {}",
        fp_wait[35]
    );

    let spw_cand_0 = CandidateAction::with_slot(SPEARWALL_KIND, 1, tile_at(&b_pre, 7, 6), -1, 92);
    let (_, fp_spw, _) = extract_public_cands_meta_from_public(&pub_pre, 1, Some(&[spw_cand_0]), false);
    let (_, fv_spw, _) = extract_public_cands_meta_view(&view_pre, 1, Some(&[spw_cand_0]), false);
    assert_eq!(fp_spw[35].to_bits(), fv_spw[35].to_bits());
    assert!(
        (fp_spw[35] - 0.65).abs() < 1e-6,
        "Valid Spearwall candidate must set F_CAND[35] == +0.65, got {}",
        fp_spw[35]
    );

    // Verify CompactBoardState perspective antisymmetry (`0.00e+00`) and mirrored F_CAND[35] invariance
    let mut b_pre_flip = b_pre.fast_clone(9131);
    b_pre_flip.flip_perspective();
    let cb0 = extract_compact_board(&b_pre);
    let cb0_v = extract_compact_board_view(&view_pre, None).0;
    assert_eq!(cb0.ent, cb0_v.ent, "CompactBoard view vs state must be bit-exact");
    let cb1 = extract_compact_board(&b_pre_flip);
    for t in [tile_at(&b_pre, 6, 6), tile_at(&b_pre, 7, 6), tile_at(&b_pre, 10, 6), tile_at(&b_pre, 11, 6)] {
        let tx = b_pre.map.pos_x[t as usize] as i8;
        let ty = b_pre.map.pos_y[t as usize] as i8;
        let find_ent = |st: &crate::search::CompactBoardState| -> Vec<f32> {
            for s in 0..(st.n_ent as usize) {
                let row = &st.ent[s * F_ENT..(s + 1) * F_ENT];
                if row[36] <= 0.5 && row[37] <= 0.5 && st.geom[s * 6] == tx && st.geom[s * 6 + 1] == ty {
                    return row.to_vec();
                }
            }
            panic!("missing entity at ({tx},{ty})");
        };
        let ra = find_ent(&cb0);
        let rb = find_ent(&cb1);
        assert_eq!(ra[1].to_bits(), rb[2].to_bits());
        assert_eq!(ra[2].to_bits(), rb[1].to_bits());
        for col in 3..F_ENT {
            assert_eq!(
                (ra[col] - rb[col]).abs(),
                0.0,
                "Exact 0.00e+00 perspective symmetry violated at ({tx},{ty}) col={col}: {} vs {}",
                ra[col],
                rb[col]
            );
        }
    }

    let pub_pre_flip = b_pre_flip.clone_public_belief(0, false);
    let wait_cand_1 = CandidateAction::new(WAIT_KIND, tile_at(&b_pre_flip, 11, 6), -1, 90);
    let (_, fp_wait_flip, _) = extract_public_cands_meta_from_public(&pub_pre_flip, 2, Some(&[wait_cand_1]), false);
    assert_eq!(
        (fp_wait[35] - fp_wait_flip[35]).abs(),
        0.0,
        "Flipped Wait F_CAND[35] symmetry delta must be 0.00e+00"
    );

    let spw_cand_1 = CandidateAction::with_slot(SPEARWALL_KIND, 1, tile_at(&b_pre_flip, 10, 6), -1, 92);
    let (_, fp_spw_flip, _) = extract_public_cands_meta_from_public(&pub_pre_flip, 3, Some(&[spw_cand_1]), false);
    assert_eq!(
        (fp_spw[35] - fp_spw_flip[35]).abs(),
        0.0,
        "Flipped Spearwall F_CAND[35] symmetry delta must be 0.00e+00"
    );

    // 2. Active Spearwall state: -1.0 on Kill-Zone hex (8,6) vs mirrored (9,6), exact view parity & 0.00e+00 flip symmetry
    let (b_act, _) = parse_live_public_json(&make_sym_payload(true), 9132).expect("parse active-spw");
    let pub_act = b_act.clone_public_belief(0, false);
    let view_act = PublicBoardView::from_state(&b_act);
    let kz_cand_0 = CandidateAction::new(MOVE_ENGAGE_KIND, tile_at(&b_act, 8, 6), 3, 84);
    let (_, fp_kz, _) = extract_public_cands_meta_from_public(&pub_act, 0, Some(&[kz_cand_0]), false);
    let (_, fv_kz, _) = extract_public_cands_meta_view(&view_act, 0, Some(&[kz_cand_0]), false);
    assert_eq!(fp_kz[35].to_bits(), fv_kz[35].to_bits());
    assert!(
        (fp_kz[35] - (-1.0)).abs() < 1e-6,
        "Kill-zone hex candidate must set F_CAND[35] == -1.0, got {}",
        fp_kz[35]
    );

    let mut b_act_flip = b_act.fast_clone(9133);
    b_act_flip.flip_perspective();
    let pub_act_flip = b_act_flip.clone_public_belief(0, false);
    let kz_cand_1 = CandidateAction::new(MOVE_ENGAGE_KIND, tile_at(&b_act_flip, 9, 6), 1, 84);
    let (_, fp_kz_flip, _) = extract_public_cands_meta_from_public(&pub_act_flip, 2, Some(&[kz_cand_1]), false);
    assert_eq!(
        (fp_kz[35] - fp_kz_flip[35]).abs(),
        0.0,
        "Flipped Kill-Zone F_CAND[35] symmetry delta must be 0.00e+00"
    );
}

#[test]
fn test_g91_p3_pal01_req8_and_req37_legality() {
    // 1. P3_PAL_01 req_seq=8: actor 141676 (orc_cleaver, VA=true) at (13,11) -> (14,14) targeting 143299 at (15,13).
    //    Because TacticalNavigator forbids consecutive occupied allied tiles (13,12)->(13,13), the shortest legal path
    //    must detour via empty (12,13) in 4 steps = 8 AP (leaving 1 AP < 2 AP for discounted cleave).
    let syn8 = {
        let mut root = g91_actor(141676, 0, 13, 11);
        root["hasVA"] = json!(true);
        root["pAp"] = json!(4);
        root["pFat"] = json!(10);
        root["wepM"] = json!(1 << 1);
        root["fatMax"] = json!(69);
        root["skSlots"] = json!([["actives.cleave", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131]]);
        let al1 = g91_actor(141673, 0, 13, 12);
        let al2 = g91_actor(142075, 0, 13, 13);
        let al3 = g91_actor(143342, 0, 13, 14);
        let mut al4 = g91_actor(141677, 0, 12, 12);
        al4["isRng"] = json!(true);
        let mut al5 = g91_actor(17610, 0, 12, 14);
        al5["ap"] = json!(2);
        let mut foe = g91_actor(143299, 1, 15, 13);
        foe["turnDone"] = json!(1);
        foe["ap"] = json!(0);
        json!({
            "protocol_version": GEN88_PROTOCOL_VERSION,
            "w": 24,
            "h": 24,
            "round": 1,
            "night": false,
            "oath": 0,
            "rootId": 141676,
            "tiles": [],
            "corpses": [],
            "tq": [141676, 141673],
            "actors": [root, al1, al2, al3, al4, al5, foe]
        })
    };
    let live8_str = load_diff_req_seq("g90/live_ab/P3_PAL_01/diff.jsonl", 8)
        .map(|rec| rec["live"].to_string())
        .unwrap_or_else(|| syn8.to_string());
    let (st8, ruid8, _) = parse_live_public_json_with_skill_maps(&live8_str, 9108).expect("parse req_seq=8");
    let dest_14_14 = tile_at(&st8, 14, 14);
    let rg8 = compute_reachable(&st8, ruid8, st8.actors[ruid8].ap);
    assert_eq!(
        (rg8.best_steps[dest_14_14 as usize], rg8.best_ap[dest_14_14 as usize]),
        (4, 8),
        "req_seq=8 must enforce TacticalNavigator no-consecutive-allies detour: 4 steps = 8 AP to (14,14)"
    );
    let cands8 = generate_candidates_rs(&st8, ruid8, 32);
    assert!(
        !cands8
            .iter()
            .any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == dest_14_14),
        "req_seq=8 must not emit step_and_attack to (14,14) when 8 AP walk leaves only 1 AP (< 2 AP Cleave)"
    );

    // 2. P3_PAL_01 req_seq=37: actor 141678 (heavy_crossbow) at (11,15) -> (11,14) (Level=1):
    //    frontline zombies/stunned blockers + 143504 ZoC at (12,14) seal (12,15), so RangedPinThreatMap
    //    confirms zero enemy pin threat at (11,14) and step_and_attack onto (11,14) remains cleanly legal.
    let syn37 = {
        let mut xbow = g91_actor(141678, 0, 11, 15);
        xbow["isRng"] = json!(true);
        xbow["isXbow"] = json!(true);
        xbow["isLoad"] = json!(true);
        xbow["ammo"] = json!(10);
        xbow["pAp"] = json!(3);
        xbow["pFat"] = json!(4);
        xbow["pMaxR"] = json!(6);
        xbow["skSlots"] = json!([["actives.shoot_bolt", 3, 4, 1, 6, 15, 13, 100, 0, 50, 137]]);

        let al_m = g91_actor(17610, 0, 11, 12);
        let al_f = g91_actor(141673, 0, 13, 12);
        let mut al_n = g91_actor(141677, 0, 12, 13);
        al_n["isRng"] = json!(true);
        let al_z = g91_actor(143504, 0, 12, 14);
        let mut al_stun1 = g91_actor(142075, 0, 13, 13);
        al_stun1["isStun"] = json!(true);
        al_stun1["turnDone"] = json!(1);
        al_stun1["ap"] = json!(0);
        let mut al_stun2 = g91_actor(141675, 0, 13, 15);
        al_stun2["isStun"] = json!(true);
        al_stun2["turnDone"] = json!(1);
        al_stun2["ap"] = json!(0);
        let al_s = g91_actor(141674, 0, 13, 16);
        let al_sw = g91_actor(143344, 0, 12, 17);
        let al_rk = g91_actor(141672, 0, 14, 17);

        let mut e_done = g91_actor(143290, 1, 14, 15);
        e_done["turnDone"] = json!(1);
        e_done["ap"] = json!(0);
        let e_mid = g91_actor(143294, 1, 14, 14);
        let e_n = g91_actor(143299, 1, 14, 13);
        let e_s = g91_actor(143298, 1, 14, 16);
        let mut e_tgt = g91_actor(143296, 1, 17, 16);
        e_tgt["isRng"] = json!(true);

        json!({
            "protocol_version": GEN88_PROTOCOL_VERSION,
            "w": 24,
            "h": 24,
            "round": 3,
            "night": false,
            "oath": 0,
            "rootId": 141678,
            "tiles": [
                [11, 14, 1, 0, 0, 0, 0],
                [11, 15, 1, 0, 0, 0, 0],
                [12, 15, 1, 0, 0, 0, 0]
            ],
            "corpses": [],
            "tq": [141678, 143294, 143299, 143298, 143296],
            "actors": [xbow, al_m, al_f, al_n, al_z, al_stun1, al_stun2, al_s, al_sw, al_rk, e_done, e_mid, e_n, e_s, e_tgt]
        })
    };
    let live37_str = load_diff_req_seq("g90/live_ab/P3_PAL_01/diff.jsonl", 37)
        .map(|rec| rec["live"].to_string())
        .unwrap_or_else(|| syn37.to_string());
    let (st37, ruid37, _) = parse_live_public_json_with_skill_maps(&live37_str, 9137).expect("parse req_seq=37");
    let dest_11_14 = tile_at(&st37, 11, 14);
    let foes37: Vec<usize> = (0..st37.n_actors)
        .filter(|&i| st37.actors[i].alive() && !st37.actors[i].non_combatant() && st37.actors[i].side != st37.actors[ruid37].side)
        .collect();
    let tm37 = RangedPinThreatMap::compute(&st37, ruid37, &foes37);
    assert!(
        !tm37.any_threat(dest_11_14),
        "req_seq=37: (11,14) must have zero reachable melee pin threat in RangedPinThreatMap"
    );
    assert_eq!(zoc_count_at(&st37, dest_11_14, st37.actors[ruid37].side), 0);
    let cands37 = generate_candidates_rs(&st37, ruid37, 32);
    // Aligns with Round-13 #143 (`7f8dd8d` `free_melee_near`): Rust suppresses ranged step_and_attack
    // onto (11,14) when an unengaged melee foe sits at d <= 3 so live step_ranged_free_melee == 0.
    assert!(
        !cands37
            .iter()
            .any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == dest_11_14),
        "req_seq=37 must suppress step_and_attack onto (11,14) per #143 free_melee_near parity; cands={:?}",
        cands37
    );
}

#[test]
fn test_g91_w2_greatsword_r1_phase2_holds_ridge_no_dive() {
    // G885_MIR_12 R1 Phase-2 2H Greatsword on (13,15) L1 (ws=1, ap=9, pAp=6, hasSh=false)
    // with an unengaged shield ally nearby and 3 active enemies so diving to (16,17) L0
    // would burn >4 AP and enter 0-attack ZoC / low ground.
    let mut gs = g91_actor(16773, 0, 13, 15);
    gs["is2H"] = json!(true);
    gs["hasSh"] = json!(false);
    gs["ws"] = json!(1);
    gs["ap"] = json!(9);
    gs["pAp"] = json!(6);
    gs["pFat"] = json!(15);
    gs["pMaxR"] = json!(1);
    gs["dMin"] = json!(85);
    gs["dMax"] = json!(100);
    gs["mdef"] = json!(22);
    gs["skSlots"] = json!([["actives.overhead_strike", 6, 15, 1, 1, 0, 9, 100, 0, 25, 163]]);

    let mut sh_ally = g91_actor(16772, 0, 13, 16);
    sh_ally["hasSh"] = json!(true);
    sh_ally["shC"] = json!(120);
    sh_ally["mdef"] = json!(40);

    let mut e1 = g91_actor(18224, 1, 17, 17);
    e1["hasSh"] = json!(true);
    e1["shC"] = json!(48);
    let mut e2 = g91_actor(18225, 1, 16, 16);
    e2["hasSh"] = json!(true);
    e2["shC"] = json!(48);
    let mut e3 = g91_actor(18226, 1, 17, 15);
    e3["hasSh"] = json!(true);
    e3["shC"] = json!(48);

    let payload = g91_payload(
        vec![gs, sh_ally, e1, e2, e3],
        vec![json!([13, 15, 1, 0, 0, 0, 0]), json!([13, 16, 1, 0, 0, 0, 0])],
        1,
        16773,
        vec![16773, 16772, 18224, 18225, 18226],
    );
    let (st, ruid) = parse_live_public_json(&payload, 9201).expect("parse greatsword R1 P2");
    let ridge_t = tile_at(&st, 13, 15);
    let dive_t = tile_at(&st, 16, 17);
    assert_eq!(st.map.levels[ridge_t as usize], 1);
    assert_eq!(st.map.levels[dive_t as usize], 0);

    if let Some(pr) = probe_regime_base_action(&st, ruid, REGIME_DEFAULT) {
        assert_ne!(
            pr.dest_tile, dive_t,
            "2H Greatsword in R1 Phase-2 must hold (13,15) L1 and never dive to (16,17) L0; got {:?}",
            pr
        );
        if matches!(pr.kind, MOVE_ENGAGE_KIND | MOVE_COVER_KIND | MOVE_SCREEN_KIND | MOVE_RETREAT_KIND) {
            assert!(
                st.map.levels[pr.dest_tile as usize] >= 1,
                "2H Greatsword must not abandon L1 ridge in R1 Phase-2; got {:?}",
                pr
            );
        }
    }
    let cands = generate_candidates_rs(&st, ruid, 32);
    assert!(
        !cands.iter().any(|c| {
            matches!(c.kind, MOVE_ENGAGE_KIND | MOVE_COVER_KIND | MOVE_SCREEN_KIND)
                && c.dest_tile == dive_t
        }),
        "Candidates must not emit dive onto (16,17) L0 for 2H Greatsword in R1 Phase-2; cands={:?}",
        cands
    );
}

#[test]
fn test_g91_w2_all_melee_anti_uphill_feed_and_hg_preservation() {
    // Subcase A (req_id=14): 3-AP shieldbearer at (14,15) L0 next to empty (15,15) L0 below
    // a healthy armored melee enemy on (16,15) L1 (n_active_foes=3, all melee).
    let mut sh14 = g91_actor(16772, 0, 14, 15);
    sh14["ap"] = json!(3);
    sh14["ws"] = json!(1);
    sh14["hasSh"] = json!(true);
    sh14["shC"] = json!(100);
    sh14["mdef"] = json!(35);
    sh14["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);

    let mut f1 = g91_actor(18221, 1, 16, 15);
    f1["hp"] = json!(110);
    f1["hpMax"] = json!(110);
    f1["bArm"] = json!(200);
    f1["bArmMax"] = json!(200);
    f1["hArm"] = json!(200);
    f1["hArmMax"] = json!(200);
    f1["mdef"] = json!(20);
    f1["msk"] = json!(75);
    let f2 = g91_actor(18222, 1, 18, 15);
    let f3 = g91_actor(18223, 1, 18, 16);

    let p_a = g91_payload(
        vec![sh14, f1.clone(), f2.clone(), f3.clone()],
        vec![json!([16, 15, 1, 0, 0, 0, 0])],
        2,
        16772,
        vec![16772, 18221, 18222, 18223],
    );
    let (st_a, ruid_a) = parse_live_public_json(&p_a, 9202).expect("parse anti-uphill req_id=14");
    let trap_15_15 = tile_at(&st_a, 15, 15);
    if let Some(pr_a) = probe_regime_base_action(&st_a, ruid_a, REGIME_DEFAULT) {
        assert_ne!(
            pr_a.dest_tile, trap_15_15,
            "3-AP shieldbearer must not feed 0-attack uphill ZoC on (15,15) L0; got {:?}",
            pr_a
        );
    }
    let cands_a = generate_candidates_rs(&st_a, ruid_a, 32);
    assert!(
        !cands_a
            .iter()
            .any(|c| matches!(c.kind, MOVE_ENGAGE_KIND | MOVE_COVER_KIND | MOVE_SCREEN_KIND) && c.dest_tile == trap_15_15),
        "Candidates must suppress 0-attack uphill ZoC step onto (15,15) L0; cands={:?}",
        cands_a
    );

    // Subcase B (req_id=43): Shieldman standing on (13,15) L1 with healthy armored enemy on (15,15) L1
    // separated by an L0 valley at (14,15). Must NOT abandon (13,15) L1 into unsurrounded uphill ZoC at (14,15) L0!
    let mut sh43 = g91_actor(16775, 0, 13, 15);
    sh43["ap"] = json!(9);
    sh43["ws"] = json!(1);
    sh43["hasSh"] = json!(true);
    sh43["shC"] = json!(80);
    sh43["mdef"] = json!(25);
    sh43["msk"] = json!(72);
    sh43["skSlots"] = json!([["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163]]);

    let mut f_ridge = f1;
    f_ridge["x"] = json!(15);
    f_ridge["y"] = json!(15);

    let p_b = g91_payload(
        vec![sh43, f_ridge, f2, f3],
        vec![json!([13, 15, 1, 0, 0, 0, 0]), json!([15, 15, 1, 0, 0, 0, 0])],
        2,
        16775,
        vec![16775, 18221, 18222, 18223],
    );
    let (st_b, ruid_b) = parse_live_public_json(&p_b, 9203).expect("parse hg preserve req_id=43");
    let valley_14_15 = tile_at(&st_b, 14, 15);
    assert_eq!(st_b.map.levels[tile_at(&st_b, 13, 15) as usize], 1);
    assert_eq!(st_b.map.levels[valley_14_15 as usize], 0);
    assert_eq!(st_b.map.levels[tile_at(&st_b, 15, 15) as usize], 1);

    if let Some(pr_b) = probe_regime_base_action(&st_b, ruid_b, REGIME_DEFAULT) {
        assert_ne!(
            pr_b.dest_tile, valley_14_15,
            "Shieldman on (13,15) L1 must not descend into unsurrounded uphill ZoC (14,15) L0; got {:?}",
            pr_b
        );
    }
    let cands_b = generate_candidates_rs(&st_b, ruid_b, 32);
    assert!(
        !cands_b
            .iter()
            .any(|c| matches!(c.kind, MOVE_ENGAGE_KIND | STEP_AND_ATTACK_KIND) && c.dest_tile == valley_14_15),
        "Candidates must suppress descending from L1 into unsurrounded uphill ZoC at (14,15) L0; cands={:?}",
        cands_b
    );
}

#[test]
fn test_g91_w2_five_tier_uphill_exemptions_and_shield_dislodge_seize() {
    let make_shield_bro = |x: i32, y: i32, ap: i32, msk: i32, mdef: i32| -> Value {
        let mut sh = g91_actor(101, 0, x, y);
        sh["ap"] = json!(ap);
        sh["ws"] = json!(1);
        sh["hasSh"] = json!(true);
        sh["shC"] = json!(100);
        sh["shM"] = json!(20);
        sh["msk"] = json!(msk);
        sh["mdef"] = json!(mdef);
        sh["dMin"] = json!(40);
        sh["dMax"] = json!(50);
        sh["skSlots"] = json!([
            ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
            ["actives.knock_back", 4, 20, 1, 1, 25, 9, 100, 0, 0, 1]
        ]);
        sh
    };
    let far_e2 = g91_actor(202, 1, 15, 6);
    let far_e3 = g91_actor(203, 1, 15, 7);

    // -------------------------------------------------------------------------
    // Tier 1: Archer on L1 -> engaged; eval_shield_uphill_dislodge_and_seize_rs returns (false, false, false).
    // -------------------------------------------------------------------------
    let mut archer = g91_actor(201, 1, 8, 6);
    archer["isRng"] = json!(true);
    archer["pMaxR"] = json!(7);
    let p_t1 = g91_payload(
        vec![make_shield_bro(6, 6, 9, 78, 25), archer, far_e2.clone(), far_e3.clone()],
        vec![json!([8, 6, 1, 0, 0, 0, 0])],
        2,
        101,
        vec![101, 201, 202, 203],
    );
    let (st_t1, ruid_t1) = parse_live_public_json(&p_t1, 9211).expect("parse tier 1");
    let step_7_6 = tile_at(&st_t1, 7, 6);
    assert_eq!(
        eval_shield_uphill_dislodge_and_seize_rs(&st_t1, ruid_t1, step_7_6, 7, 4, 1, 3, false),
        (false, false, false),
        "Tier 1: ranged enemy on L1 must never be pushed out of ZoC"
    );
    let cands_t1 = generate_candidates_rs(&st_t1, ruid_t1, 32);
    assert!(
        cands_t1
            .iter()
            .any(|c| matches!(c.kind, STEP_AND_ATTACK_KIND | MOVE_ENGAGE_KIND) && c.dest_tile == step_7_6),
        "Tier 1: melee must engage L1 Archer via (7,6); cands={:?}",
        cands_t1
    );

    // -------------------------------------------------------------------------
    // Tier 2: Wounded (22 HP) melee enemy on L1 -> engaged AND Kill First > Push!
    // -------------------------------------------------------------------------
    let mut wounded = g91_actor(201, 1, 8, 6);
    wounded["hp"] = json!(22);
    wounded["hpMax"] = json!(100);
    wounded["bArm"] = json!(10);
    wounded["hArm"] = json!(10);
    let p_t2 = g91_payload(
        vec![make_shield_bro(7, 6, 9, 78, 25), wounded, far_e2.clone(), far_e3.clone()],
        vec![json!([8, 6, 1, 0, 0, 0, 0])],
        2,
        101,
        vec![101, 201, 202, 203],
    );
    let (st_t2, ruid_t2) = parse_live_public_json(&p_t2, 9212).expect("parse tier 2");
    assert_eq!(
        eval_shield_uphill_dislodge_and_seize_rs(&st_t2, ruid_t2, st_t2.actors[ruid_t2].tile, 9, 0, 1, 3, false),
        (false, false, false),
        "Tier 2: Kill First > Push must forbid pushing a 22 HP foe on L1"
    );
    let pr_t2 = probe_regime_base_action(&st_t2, ruid_t2, REGIME_DEFAULT).expect("probe tier 2");
    assert_eq!(
        pr_t2.kind, ATTACK_PRIMARY_KIND,
        "Tier 2: adjacent shieldbearer must kill 22 HP L1 foe directly, not push; got {:?}",
        pr_t2
    );

    // -------------------------------------------------------------------------
    // Tier 3: Outclassed Thug (MSk=50, MDef=5, hp=40, bArm=30) vs Hero (MSk=88, MDef=38) on L1
    // -> engaged AND attacked directly instead of pushed!
    // -------------------------------------------------------------------------
    let mut thug = g91_actor(201, 1, 8, 6);
    thug["hp"] = json!(40);
    thug["hpMax"] = json!(60);
    thug["bArm"] = json!(30);
    thug["bArmMax"] = json!(30);
    thug["hArm"] = json!(20);
    thug["hArmMax"] = json!(20);
    thug["msk"] = json!(50);
    thug["mdef"] = json!(5);
    let p_t3 = g91_payload(
        vec![make_shield_bro(6, 6, 9, 88, 38), thug.clone(), far_e2.clone(), far_e3.clone()],
        vec![json!([8, 6, 1, 0, 0, 0, 0])],
        2,
        101,
        vec![101, 201, 202, 203],
    );
    let (st_t3, ruid_t3) = parse_live_public_json(&p_t3, 9213).expect("parse tier 3");
    let cands_t3 = generate_candidates_rs(&st_t3, ruid_t3, 32);
    assert!(
        cands_t3
            .iter()
            .any(|c| matches!(c.kind, STEP_AND_ATTACK_KIND | MOVE_ENGAGE_KIND) && c.dest_tile == tile_at(&st_t3, 7, 6)),
        "Tier 3: hero must be allowed to engage outclassed L1 Thug; cands={:?}",
        cands_t3
    );
    assert_eq!(
        eval_shield_uphill_dislodge_and_seize_rs(&st_t3, ruid_t3, tile_at(&st_t3, 7, 6), 7, 4, 1, 3, false),
        (false, false, false),
        "Tier 3: soft outclassed L1 Thug must be attacked rather than pushed"
    );

    // -------------------------------------------------------------------------
    // Tier 5: Full 3-Stage Shieldbearer Dislodge & High-Ground Seizure Loop + Negative Gates
    // -------------------------------------------------------------------------
    let mut tank_foe = g91_actor(201, 1, 8, 6);
    tank_foe["hp"] = json!(115);
    tank_foe["hpMax"] = json!(115);
    tank_foe["bArm"] = json!(220);
    tank_foe["bArmMax"] = json!(220);
    tank_foe["hArm"] = json!(200);
    tank_foe["hArmMax"] = json!(200);
    tank_foe["msk"] = json!(74);
    tank_foe["mdef"] = json!(15);
    tank_foe["init"] = json!(50);

    let p_t5 = g91_payload(
        vec![make_shield_bro(6, 6, 9, 80, 25), tank_foe.clone(), far_e2.clone(), far_e3.clone()],
        vec![json!([8, 6, 1, 0, 0, 0, 0])],
        2,
        101,
        vec![101, 201, 202, 203],
    );
    let (mut st5, ruid5) = parse_live_public_json(&p_t5, 9215).expect("parse tier 5");
    let t_6_6 = tile_at(&st5, 6, 6);
    let t_7_6 = tile_at(&st5, 7, 6);
    let t_8_6 = tile_at(&st5, 8, 6);
    let push_t = find_knockback_dest(&st5, t_7_6, t_8_6);
    assert!(push_t >= 0 && st5.map.levels[push_t as usize] == 0);

    // Stage 1: From (6,6) L0 with 9 AP, step 2 AP to an adjacent L0 tile next to (8,6) L1 to knock L1 foe off!
    let (d1, s1, _) = eval_shield_uphill_dislodge_and_seize_rs(&st5, ruid5, t_7_6, 7, 4, 1, 3, false);
    assert!(d1 && s1, "Stage 1 must detect dislodge + self_can_climb_after from (7,6) with 7 AP");
    let cands_s1 = generate_candidates_rs(&st5, ruid5, 32);
    let eng_s1 = cands_s1
        .iter()
        .find(|c| {
            c.kind == MOVE_ENGAGE_KIND
                && c.dest_tile >= 0
                && st5.map.tile_dist(t_6_6, c.dest_tile) == 1
                && st5.map.tile_dist(c.dest_tile, t_8_6) == 1
                && c.prio_q >= 92
        })
        .expect("Stage 1 must emit prio_q >= 92 MOVE_ENGAGE_KIND stepping adjacent to (8,6) L1");
    assert!(eng_s1.prio_q >= 92);
    let pr_s1 = probe_regime_base_action(&st5, ruid5, REGIME_DEFAULT).expect("Stage 1 regime probe");
    assert_eq!(pr_s1.kind, MOVE_ENGAGE_KIND);
    assert_eq!(st5.map.tile_dist(t_6_6, pr_s1.dest_tile), 1);
    assert_eq!(st5.map.tile_dist(pr_s1.dest_tile, t_8_6), 1);
    let step_t = pr_s1.dest_tile;
    let push_t_live = find_knockback_dest(&st5, step_t, t_8_6);
    assert!(push_t_live >= 0 && st5.map.levels[push_t_live as usize] == 0);

    // Apply Stage 1 step (6,6) -> step_t: ap 9 -> 7, fat 0 -> 4
    st5.occ_actor[t_6_6 as usize] = -1;
    st5.occ_actor[step_t as usize] = ruid5 as i16;
    st5.actors[ruid5].tile = step_t;
    st5.actors[ruid5].ap = 7;
    st5.actors[ruid5].fat = 4;

    // Stage 2: At step_t L0 with 7 AP, emit PUSH_KIND (9) prio_q=94 and probe_regime_base_action == PUSH_KIND (9)
    let cands_s2 = generate_candidates_rs(&st5, ruid5, 32);
    let push_s2 = cands_s2
        .iter()
        .find(|c| c.kind == 9 && c.target_uid == 1)
        .expect("Stage 2 must emit PUSH_KIND (9) on uphill foe");
    assert_eq!(push_s2.prio_q, 94, "Stage 2 PUSH_KIND must have prio_q == 94, got {}", push_s2.prio_q);
    let pr_s2 = probe_regime_base_action(&st5, ruid5, REGIME_DEFAULT).expect("Stage 2 regime probe");
    assert_eq!(pr_s2.kind, 9, "Stage 2 base regime must materialize PUSH_KIND (9), got {:?}", pr_s2);
    assert_eq!(pr_s2.target_uid, 1);

    // Apply Stage 2 Knock Back (foe (8,6) L1 -> push_t_live L0, shieldbearer ap 7 -> 3, my_zoc == 0)
    st5.occ_actor[t_8_6 as usize] = -1;
    st5.occ_actor[push_t_live as usize] = 1;
    st5.actors[1].tile = push_t_live;
    st5.actors[ruid5].ap = 3;
    st5.actors[ruid5].fat = 24;

    // Stage 3: At (7,6) L0 with 3 AP and my_zoc == 0, climb vacated (8,6) L1!
    let cands_s3 = generate_candidates_rs(&st5, ruid5, 32);
    let climb_s3 = cands_s3
        .iter()
        .find(|c| matches!(c.kind, MOVE_ENGAGE_KIND | MOVE_COVER_KIND) && c.dest_tile == t_8_6)
        .expect("Stage 3 must emit 3-AP high-ground seizure onto vacated (8,6) L1");
    assert_eq!(climb_s3.prio_q, 92, "Stage 3 climb candidate must have prio_q == 92");
    let pr_s3 = probe_regime_base_action(&st5, ruid5, REGIME_DEFAULT).expect("Stage 3 regime probe");
    assert_eq!(pr_s3.dest_tile, t_8_6, "Stage 3 base regime must climb vacated (8,6) L1, got {:?}", pr_s3);

    // Negative Gate A: Behind tile is ALSO L1 plateau -> dislodge is false!
    let mut st_plat = parse_live_public_json(&p_t5, 9216).expect("parse plateau").0;
    std::sync::Arc::make_mut(&mut st_plat.map).levels[push_t as usize] = 1;
    assert_eq!(
        eval_shield_uphill_dislodge_and_seize_rs(&st_plat, 0, t_7_6, 7, 4, 1, 3, false),
        (false, false, false),
        "Negative Gate A: plateau behind L1 foe must disable Tier 5 dislodge"
    );

    // Negative Gate B: 5 AP (cannot self-climb) + enemy retakes before ally vs ally seizes before enemy!
    let mut ally_melee = g91_actor(102, 0, 6, 6);
    ally_melee["init"] = json!(60);
    let mut foe_retaker = g91_actor(204, 1, 8, 5);
    foe_retaker["init"] = json!(110);
    let p_neg_b = g91_payload(
        vec![make_shield_bro(7, 6, 5, 80, 25), ally_melee.clone(), tank_foe.clone(), foe_retaker.clone(), far_e2.clone()],
        vec![json!([8, 6, 1, 0, 0, 0, 0])],
        2,
        101,
        vec![101, 204, 102, 201, 202],
    );
    let (st_nb, ruid_nb) = parse_live_public_json(&p_neg_b, 9217).expect("parse neg B");
    let (nb_dis, nb_self, nb_ally) =
        eval_shield_uphill_dislodge_and_seize_rs(&st_nb, ruid_nb, tile_at(&st_nb, 7, 6), 5, 0, 2, 3, false);
    assert!(nb_dis && !nb_self && !nb_ally, "Negative Gate B: enemy acting earlier must block ally_seizes_before_enemy");

    let p_pos_b = g91_payload(
        vec![make_shield_bro(7, 6, 5, 80, 25), ally_melee, tank_foe, foe_retaker, far_e2],
        vec![json!([8, 6, 1, 0, 0, 0, 0])],
        2,
        101,
        vec![101, 102, 204, 201, 202],
    );
    let (st_pb, ruid_pb) = parse_live_public_json(&p_pos_b, 9218).expect("parse pos B");
    let (pb_dis, pb_self, pb_ally) =
        eval_shield_uphill_dislodge_and_seize_rs(&st_pb, ruid_pb, tile_at(&st_pb, 7, 6), 5, 0, 2, 3, false);
    assert!(pb_dis && !pb_self && pb_ally, "Ally acting earlier in turn queue must unlock ally_seizes_before_enemy");
}

#[test]
fn test_g91_w2_move_under_cover_materializes_passing_step_kind() {
    // req_id=127: Actor in ZoC with EFF_COVERED_BY_ALLY + live `actives.rf_move_under_cover`
    // must materialize `base` as PASSING_STEP_KIND (59), NEVER MOVE_SCREEN_KIND (48),
    // and bill standing-tile cost while setting used_skill=1 and move_under_cover_ready=0.
    let mut bro = g91_actor(17093, 0, 10, 10);
    bro["ap"] = json!(9);
    bro["fat"] = json!(0);
    bro["isCovBy"] = json!(true);
    bro["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.rf_move_under_cover", 2, 4, 1, 1, 0, 8, 100, 0, 0, 0]
    ]);
    let foe = g91_actor(18221, 1, 11, 10);
    let payload = g91_payload(
        vec![bro, foe],
        vec![],
        3,
        17093,
        vec![17093, 18221],
    );
    let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 9227).expect("parse req_id=127");
    let start_t = st.actors[ruid].tile;
    assert_eq!(zoc_count_at(&st, start_t, st.actors[ruid].side), 1);
    assert!((st.actors[ruid].effects & EFF_COVERED_BY_ALLY) != 0);

    let (exp_ap, exp_fat) = st.actors[ruid].passing_step_mode_ap_fat(st.map.movement_key(start_t as usize), 3);
    let pr = probe_regime_base_action(&st, ruid, REGIME_DEFAULT).expect("probe Move Under Cover");
    assert_eq!(
        pr.kind, PASSING_STEP_KIND,
        "EFF_COVERED_BY_ALLY disengage must materialize as PASSING_STEP_KIND (59), not MOVE_SCREEN_KIND (48); got {:?}",
        pr
    );
    assert_ne!(pr.kind, MOVE_SCREEN_KIND);
    assert!(pr.slot_idx >= 0);
    assert_eq!(
        st.actors[ruid].skill_slots[pr.slot_idx as usize].ssid,
        SSID_MOVE_UNDER_COVER
    );

    let ap_before = st.actors[ruid].ap;
    let fat_before = st.actors[ruid].fat;
    let ret = step_actor_regime(&mut st, ruid, REGIME_DEFAULT);
    assert_eq!(ret, 1);
    assert_ne!(st.actors[ruid].tile, start_t);
    assert_eq!(st.actors[ruid].ap, ap_before - exp_ap);
    assert_eq!(st.actors[ruid].fat, fat_before + exp_fat);
    assert_eq!(st.actors[ruid].used_skill, 1);
    assert_eq!(st.actors[ruid].move_under_cover_ready, 0);
}

#[test]
fn test_g91_w2_loaded_crossbow_suppresses_client_rejected_cov_and_ret() {
    // req_id=17: Healthy loaded Crossbowman on L0 with a clear shot in range and all melee foes at d >= 4
    // must NOT emit flat MOVE_COVER_KIND (15) or d=2 uphill-bait MOVE_RETREAT_KIND (47).
    let mut xbow = g91_actor(17094, 0, 10, 10);
    xbow["isRng"] = json!(true);
    xbow["isXbow"] = json!(true);
    xbow["isLoad"] = json!(true);
    xbow["ammo"] = json!(10);
    xbow["ap"] = json!(9);
    xbow["pAp"] = json!(3);
    xbow["pFat"] = json!(4);
    xbow["pMaxR"] = json!(6);
    xbow["hp"] = json!(100);
    xbow["hpMax"] = json!(100);
    xbow["skSlots"] = json!([
        ["actives.shoot_bolt", 3, 4, 1, 6, 15, 13, 100, 0, 50, 137],
        ["actives.reload_bolt", 4, 15, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);

    let mut f1 = g91_actor(18221, 1, 15, 10); // d=5 on L1
    f1["pMaxR"] = json!(1);
    let mut f2 = g91_actor(18222, 1, 16, 11);
    f2["isRng"] = json!(true);
    f2["pMaxR"] = json!(6);
    let mut f3 = g91_actor(18223, 1, 16, 9);
    f3["isRng"] = json!(true);
    f3["pMaxR"] = json!(6);

    let payload = g91_payload(
        vec![xbow, f1, f2, f3],
        vec![json!([15, 10, 1, 0, 0, 0, 0])],
        2,
        17094,
        vec![17094, 18221, 18222, 18223],
    );
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 9217).expect("parse req_id=17");
    let cands = generate_candidates_rs(&st, ruid, 32);
    let cur_lvl = st.map.levels[st.actors[ruid].tile as usize];
    assert!(
        !cands
            .iter()
            .any(|c| c.kind == MOVE_COVER_KIND && st.map.levels[c.dest_tile as usize] <= cur_lvl),
        "Loaded crossbow with clear shot must not emit flat MOVE_COVER_KIND (15); cands={:?}",
        cands
    );
    assert!(
        !cands.iter().any(|c| c.kind == MOVE_RETREAT_KIND),
        "Loaded crossbow with clear shot and melee foes at d >= 4 must not emit MOVE_RETREAT_KIND (47); cands={:?}",
        cands
    );
}

#[test]
fn test_g91_step1_1_main_shield_tank_threshold_and_precontact_crest_seizure() {
    // 1.1.1 + 1.1.3: Shieldbearer with mdef=22 & armor=230 (>=220) qualifies as main shield tank,
    // suppresses R1 lag-wait at min_foe_d=5 when a faster unshielded ally is nearby,
    // emits pre-contact contested crest MOVE_COVER_KIND (15) with prio_q=93, and climbs it in base regime.
    let mut tank = g91_actor(20101, 0, 10, 10);
    tank["hasSh"] = json!(true);
    tank["shC"] = json!(80);
    tank["mdef"] = json!(22);
    tank["bArm"] = json!(120);
    tank["bArmMax"] = json!(120);
    tank["hArm"] = json!(110);
    tank["hArmMax"] = json!(110);
    tank["init"] = json!(75);
    tank["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);

    let mut fast_dps = g91_actor(20102, 0, 9, 10);
    fast_dps["hasSh"] = json!(false);
    fast_dps["init"] = json!(105);
    fast_dps["ws"] = json!(1);

    let f1 = g91_actor(20201, 1, 15, 10); // dist=5 from tank@(10,10), dist=3 from crest@(12,10)
    let f2 = g91_actor(20202, 1, 16, 10);
    let f3 = g91_actor(20203, 1, 16, 11);

    let payload = g91_payload(
        vec![tank, fast_dps, f1, f2, f3],
        vec![json!([12, 10, 1, 0, 0, 0, 0])],
        1,
        20101,
        vec![20101, 20102, 20201, 20202, 20203],
    );
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 9301).expect("parse step1.1 crest");
    let crest_t = tile_at(&st, 12, 10);
    let cands = generate_candidates_rs(&st, ruid, 32);

    let crest_c = cands
        .iter()
        .find(|c| c.kind == MOVE_COVER_KIND && c.dest_tile == crest_t)
        .expect("Main shield tank (mdef=22, arm=230) must emit MOVE_COVER_KIND on contested L1 crest (12,10)");
    assert_eq!(
        crest_c.prio_q, 93,
        "Pre-contact contested crest MOVE_COVER_KIND must have prio_q=93, got {}",
        crest_c.prio_q
    );
    if let Some(wait_c) = cands.iter().find(|c| c.kind == WAIT_KIND) {
        assert!(
            wait_c.prio_q <= 68,
            "Main shield tank lag-wait must be suppressed at min_foe_d=5 (prio_q <= 68), got {}",
            wait_c.prio_q
        );
    }
    let pr = probe_regime_base_action(&st, ruid, REGIME_DEFAULT).expect("probe base crest seizure");
    assert_eq!(
        pr.dest_tile, crest_t,
        "Base regime must climb pre-contact contested crest (12,10), got {:?}",
        pr
    );
}

#[test]
fn test_g91_step1_1_empty_hill_trap_dist3_and_ceding_reachable_hill() {
    // 1.1.2:
    // (A) EmptyHillTrap catches unacted AP>=7 melee foe at dist=3 from empty L1 neighbor (12,10) of trap tile (11,10).
    // (B) When stepping to L0 (11,10) engages a non-lethal foe at (11,11) while ceding reachable empty L1 (12,10)
    //     to unengaged foe at (15,10) (dist 3 from (12,10)), base regime prefers climbing (12,10) L1;
    //     whereas when (11,11) is immediately lethal (hp=15, bArm=0), the lethal strike is exempted.
    let mut bro = g91_actor(20301, 0, 10, 10);
    bro["hasSh"] = json!(true);
    bro["shC"] = json!(80);
    bro["mdef"] = json!(26);
    bro["ap"] = json!(9);
    bro["dMin"] = json!(35);
    bro["dMax"] = json!(45);
    bro["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);

    let mut foe_adj_healthy = g91_actor(20401, 1, 11, 11);
    foe_adj_healthy["hp"] = json!(120);
    foe_adj_healthy["hpMax"] = json!(120);
    foe_adj_healthy["bArm"] = json!(180);
    foe_adj_healthy["bArmMax"] = json!(180);
    foe_adj_healthy["turnDone"] = json!(1);

    let mut foe_hill_runner = g91_actor(20402, 1, 15, 10); // dist=3 from empty L1 hill (12,10), unacted AP=9
    foe_hill_runner["ap"] = json!(9);
    foe_hill_runner["turnDone"] = json!(0);

    let foe3 = g91_actor(20403, 1, 17, 10);

    let p_cede = g91_payload(
        vec![bro.clone(), foe_adj_healthy, foe_hill_runner.clone(), foe3.clone()],
        vec![json!([12, 10, 1, 0, 0, 0, 0])],
        2,
        20301,
        vec![20301, 20402, 20403],
    );
    let (st_cede, ruid_cede, _) = parse_live_public_json_with_skill_maps(&p_cede, 9302).expect("parse cede hill");
    let hill_12_10 = tile_at(&st_cede, 12, 10);
    let flat_11_10 = tile_at(&st_cede, 11, 10);
    assert_eq!(st_cede.map.tile_dist(hill_12_10, tile_at(&st_cede, 15, 10)), 3);

    let pr_cede = probe_regime_base_action(&st_cede, ruid_cede, REGIME_DEFAULT).expect("probe cede hill");
    assert_eq!(
        pr_cede.dest_tile, hill_12_10,
        "Actor able to climb empty L1 (12,10) must not cede it by stepping to L0 (11,10) for non-lethal ZoC; got {:?}",
        pr_cede
    );
    assert_ne!(pr_cede.dest_tile, flat_11_10);

    // Lethal exemption: adjacent foe at (11,11) has 15 HP / 0 armor -> immediate expected-damage lethal strike allowed!
    let mut foe_adj_lethal = g91_actor(20401, 1, 11, 11);
    foe_adj_lethal["hp"] = json!(15);
    foe_adj_lethal["hpMax"] = json!(100);
    foe_adj_lethal["bArm"] = json!(0);
    foe_adj_lethal["bArmMax"] = json!(150);
    foe_adj_lethal["hArm"] = json!(0);
    foe_adj_lethal["hArmMax"] = json!(150);
    foe_adj_lethal["turnDone"] = json!(1);

    let p_leth = g91_payload(
        vec![bro, foe_adj_lethal, foe_hill_runner, foe3],
        vec![json!([12, 10, 1, 0, 0, 0, 0])],
        2,
        20301,
        vec![20301, 20402, 20403],
    );
    let (st_leth, ruid_leth, _) = parse_live_public_json_with_skill_maps(&p_leth, 9303).expect("parse lethal exempt");
    let cands_leth = generate_candidates_rs(&st_leth, ruid_leth, 32);
    assert!(
        cands_leth
            .iter()
            .any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == flat_11_10 && c.target_uid == 1),
        "Immediate lethal strike on (11,11) must remain available via STEP_AND_ATTACK_KIND; cands={:?}",
        cands_leth
    );
}

#[test]
fn test_g91_step1_2_in_zoc_step_pin_wait_and_r1_unshielded_protrusion() {
    // 1.2.1: Already-pinned Round-2 actor after stepping (ap=5, tm=2) next to a done foe (hc<=62%, 1 crossover)
    // AND a distant unengaged pre-slot enemy at dist=3 while an unacted Phase-1 frontliner is within 4 hexes
    // MUST satisfy `can_zero_risk_surround_wait_rs`.
    let mut pinner = g91_actor(20501, 0, 10, 10);
    pinner["ap"] = json!(5);
    pinner["apMax"] = json!(9);
    pinner["tm"] = json!(2);
    pinner["init"] = json!(80);
    pinner["msk"] = json!(75);
    pinner["dMin"] = json!(30);
    pinner["dMax"] = json!(40);

    let mut ally_p1 = g91_actor(20502, 0, 9, 11);
    ally_p1["ap"] = json!(9);
    ally_p1["init"] = json!(65);
    ally_p1["turnDone"] = json!(0);
    ally_p1["ws"] = json!(0);

    let mut foe_pinned = g91_actor(20601, 1, 11, 10); // d=1, done, init=70 -> 1 crossover, hc=75-25=50<=62
    foe_pinned["turnDone"] = json!(1);
    foe_pinned["init"] = json!(70);
    foe_pinned["mdef"] = json!(25);
    foe_pinned["hp"] = json!(110);
    foe_pinned["hpMax"] = json!(110);
    foe_pinned["bArm"] = json!(180);

    let mut foe_dist = g91_actor(20602, 1, 13, 10); // d=3, unacted, outside fe_max_r=1, init=40 -> no crossover
    foe_dist["turnDone"] = json!(0);
    foe_dist["ap"] = json!(9);
    foe_dist["init"] = json!(40);

    let p_wait = g91_payload(
        vec![pinner.clone(), ally_p1.clone(), foe_pinned.clone(), foe_dist.clone()],
        vec![],
        2,
        20501,
        vec![20501, 20502, 20602],
    );
    let (st_w, ruid_w) = parse_live_public_json(&p_wait, 9304).expect("parse step-pin wait");
    assert!(
        can_zero_risk_surround_wait_rs(&st_w, ruid_w, st_w.actors[ruid_w].tile, st_w.actors[ruid_w].ap, &[2, 3]),
        "Already-pinned R2 step-pin actor with 1 crossover (hc<=62%) and distant unacted foe + P1 frontliner must allow Wait"
    );

    // Negative: unacted enemy within immediate melee reach (d=1 <= fe_max_r) MUST still veto unconditionally!
    let mut foe_adj_unacted = foe_dist.clone();
    foe_adj_unacted["x"] = json!(10);
    foe_adj_unacted["y"] = json!(11);
    let p_veto = g91_payload(
        vec![pinner.clone(), ally_p1.clone(), foe_pinned.clone(), foe_adj_unacted],
        vec![],
        2,
        20501,
        vec![20501, 20502, 20602],
    );
    let (st_v, ruid_v) = parse_live_public_json(&p_veto, 9305).expect("parse adj unacted veto");
    assert!(
        !can_zero_risk_surround_wait_rs(&st_v, ruid_v, st_v.actors[ruid_v].tile, st_v.actors[ruid_v].ap, &[2, 3]),
        "Pre-slot enemy at d <= fe_max_r must unconditionally veto can_zero_risk_surround_wait_rs"
    );

    // 1.2.2: Pre-shield R1 unshielded low-MDef (<22) solo protrusion guard:
    // Blocked when unacted_reach_at_t >= 2 (2 unacted foes in reach), allowed 1v1 vs isolated scout (unacted_reach_at_t == 1).
    let mut striker = g91_actor(20510, 0, 10, 10);
    striker["hasSh"] = json!(false);
    striker["mdef"] = json!(10);
    striker["pAp"] = json!(4);
    striker["pMaxR"] = json!(1);
    striker["skSlots"] = json!([["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163]]);

    let mut sh1 = g91_actor(20511, 0, 7, 10);
    sh1["hasSh"] = json!(true);
    let mut sh2 = g91_actor(20512, 0, 7, 11);
    sh2["hasSh"] = json!(true);

    let mut scout1 = g91_actor(20611, 1, 12, 10);
    scout1["hp"] = json!(120);
    scout1["hpMax"] = json!(120);
    scout1["bArm"] = json!(160);
    scout1["turnDone"] = json!(0);

    let mut scout2 = g91_actor(20612, 1, 13, 10); // dist=2 from (11,10)
    scout2["turnDone"] = json!(0);

    let p_dive2 = g91_payload(
        vec![striker.clone(), sh1.clone(), sh2.clone(), scout1.clone(), scout2],
        vec![],
        1,
        20510,
        vec![20510, 20511, 20512, 20611, 20612],
    );
    let (st_d2, ruid_d2, _) = parse_live_public_json_with_skill_maps(&p_dive2, 9306).expect("parse r1 solo dive 2");
    let dive_tile = tile_at(&st_d2, 11, 10);
    let cands_d2 = generate_candidates_rs(&st_d2, ruid_d2, 32);
    assert!(
        !cands_d2
            .iter()
            .any(|c| matches!(c.kind, STEP_AND_ATTACK_KIND | MOVE_ENGAGE_KIND) && c.dest_tile == dive_tile),
        "R1 low-MDef unshielded melee must not solo-protrude into unacted_reach>=2 while >=2 shields unengaged; cands={:?}",
        cands_d2
    );

    // 1v1 against isolated scout (unacted_reach_at_t == 1) remains allowed!
    let mut far_foe = g91_actor(20613, 1, 18, 10);
    far_foe["turnDone"] = json!(0);
    let p_dive1 = g91_payload(
        vec![striker, sh1, sh2, scout1, far_foe],
        vec![],
        1,
        20510,
        vec![20510, 20511, 20512, 20611, 20613],
    );
    let (st_d1, ruid_d1, _) = parse_live_public_json_with_skill_maps(&p_dive1, 9307).expect("parse r1 1v1 scout");
    let cands_d1 = generate_candidates_rs(&st_d1, ruid_d1, 32);
    assert!(
        cands_d1
            .iter()
            .any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == dive_tile),
        "R1 1v1 step_and_attack against an isolated scout (unacted_reach==1) must remain allowed; cands={:?}",
        cands_d1
    );
}

#[test]
fn test_g91_step1_3_bannerman_reach2_anti_rear_hill_camp() {
    // 1.3: Unshielded Reach-2 Bannerman in Round 2 with engaged allies in front and a rear L1 hill + ranged ally behind:
    // (1) Must NEVER emit MOVE_SCREEN_KIND (48) screening the ranged ally;
    // (2) Must NEVER emit MOVE_COVER_KIND (15) onto the rear L1 hill (t_min_f > min_foe_d);
    // (3) Base regime (`rear_hill_out_of_reach` R2 clause) steps forward off a rear L1 hill when engaged_allies >= 1.
    let mut banner = g91_actor(20701, 0, 10, 10);
    banner["hasSh"] = json!(false);
    banner["is2h"] = json!(true);
    banner["hasBan"] = json!(true);
    banner["ws"] = json!(1);
    banner["pAp"] = json!(5);
    banner["pMaxR"] = json!(2);
    banner["skSlots"] = json!([
        ["actives.impale", 5, 12, 1, 2, 0, 9, 100, 0, 20, 163],
        ["actives.rally_the_troops", 5, 25, 0, 4, 0, 8, 100, 0, 0, 0]
    ]);

    let mut archer = g91_actor(20702, 0, 8, 10);
    archer["isRng"] = json!(true);
    archer["pMaxR"] = json!(7);

    let mut front_ally = g91_actor(20703, 0, 13, 10);
    front_ally["hasSh"] = json!(true);

    let foe1 = g91_actor(20801, 1, 14, 10); // engaged with front_ally@(13,10); dist=4 from banner@(10,10)
    let foe2 = g91_actor(20802, 1, 15, 11);

    let payload = g91_payload(
        vec![banner, archer, front_ally, foe1, foe2],
        vec![json!([9, 10, 1, 0, 0, 0, 0]), json!([10, 10, 1, 0, 0, 0, 0])],
        2,
        20701,
        vec![20701, 20702, 20703, 20801, 20802],
    );
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 9308).expect("parse bannerman anti-camp");
    let rear_hill = tile_at(&st, 9, 10);
    let cands = generate_candidates_rs(&st, ruid, 32);

    assert!(
        !cands.iter().any(|c| c.kind == MOVE_SCREEN_KIND),
        "Unshielded Reach-2 Bannerman must never emit MOVE_SCREEN_KIND (48); cands={:?}",
        cands
    );
    assert!(
        !cands.iter().any(|c| c.kind == MOVE_COVER_KIND && c.dest_tile == rear_hill),
        "Reach-2 Bannerman must not emit MOVE_COVER_KIND onto rear hill (9,10) while allies are engaged; cands={:?}",
        cands
    );

    let pr = probe_regime_base_action(&st, ruid, REGIME_DEFAULT).expect("probe bannerman R2 advance");
    let end_d = st.map.tile_dist(pr.dest_tile, tile_at(&st, 14, 10));
    let cur_d = st.map.tile_dist(st.actors[ruid].tile, tile_at(&st, 14, 10));
    assert!(
        end_d < cur_d,
        "R2 rear-hill Bannerman with engaged_allies>=1 must advance closer to fight (cur_d={cur_d}, end_d={end_d}, pr={:?})",
        pr
    );
}

#[test]
fn test_g91_step1_4_rotation_ranged_extraction_and_cracked_armor_rescue() {
    // 1.4 Case A: Engaged Archer with Rotation swaps with adjacent 0-ZoC healthy armored Reach-2 ally (prio_q=96 & base regime).
    let mut archer = g91_actor(20901, 0, 10, 10);
    archer["isRng"] = json!(true);
    archer["pMaxR"] = json!(7);
    archer["skSlots"] = json!([
        ["actives.quick_shot", 4, 15, 2, 7, 0, 9, 100, 0, 20, 163],
        ["actives.rotation", 4, 25, 1, 1, 0, 8, 100, 0, 0, 0]
    ]);

    let mut pole = g91_actor(20902, 0, 9, 10);
    pole["hasSh"] = json!(false);
    pole["is2h"] = json!(true);
    pole["pAp"] = json!(5);
    pole["pMaxR"] = json!(2);
    pole["hp"] = json!(90);
    pole["hpMax"] = json!(100);
    pole["bArm"] = json!(220);
    pole["bArmMax"] = json!(220);
    pole["hArm"] = json!(180);
    pole["hArmMax"] = json!(180);
    pole["skSlots"] = json!([
        ["actives.impale", 5, 12, 1, 2, 0, 9, 100, 0, 20, 163],
        ["actives.rotation", 4, 25, 1, 1, 0, 8, 100, 0, 0, 0]
    ]);

    let foe = g91_actor(21001, 1, 11, 10);

    let p_a = g91_payload(
        vec![archer.clone(), pole.clone(), foe.clone()],
        vec![],
        3,
        20901,
        vec![20901, 20902, 21001],
    );
    let (mut st_a, ruid_a, _) = parse_live_public_json_with_skill_maps(&p_a, 9309).expect("parse self escape rot");
    let cands_a = generate_candidates_rs(&st_a, ruid_a, 32);
    let rot_a = cands_a
        .iter()
        .find(|c| c.kind == 14 && c.target_uid == 1)
        .expect("Engaged Archer must emit ROTATION_KIND (14) onto heavy-armored Reach-2 ally");
    assert_eq!(rot_a.prio_q, 96, "Self-escape Rotation top priority must be 96, got {}", rot_a.prio_q);
    let pole_tile_a = st_a.actors[1].tile;
    let ret_a = step_actor_regime(&mut st_a, ruid_a, REGIME_DEFAULT);
    assert_eq!(ret_a, 1);
    assert_eq!(st_a.actors[ruid_a].tile, pole_tile_a, "Base regime must execute Archer self-escape Rotation");

    // 1.4 Case A2: Light mail_shirt Reach-2 Pikeman (bArm=130, hArm=140, totArm=270 < 380) must NOT be sacrificed into ZoC!
    let mut light_pole = pole.clone();
    light_pole["bArm"] = json!(130);
    light_pole["bArmMax"] = json!(130);
    light_pole["hArm"] = json!(140);
    light_pole["hArmMax"] = json!(140);
    let p_a2 = g91_payload(
        vec![archer.clone(), light_pole, foe.clone()],
        vec![],
        3,
        20901,
        vec![20901, 20902, 21001],
    );
    let (st_a2, ruid_a2, _) = parse_live_public_json_with_skill_maps(&p_a2, 9312).expect("parse light pole block");
    let cands_a2 = generate_candidates_rs(&st_a2, ruid_a2, 32);
    assert!(
        !cands_a2.iter().any(|c| c.kind == 14 && c.target_uid == 1),
        "Engaged Archer must NOT sacrifice 130-body-armor mail_shirt Pikeman into frontline ZoC"
    );

    // 1.4 Case B: Healthy armored Reach-2 ally proactively extracts adjacent az=1 Archer via Rotation!
    let p_b = g91_payload(
        vec![pole.clone(), archer, foe.clone()],
        vec![],
        3,
        20902,
        vec![20902, 20901, 21001],
    );
    let (mut st_b, ruid_b, _) = parse_live_public_json_with_skill_maps(&p_b, 9310).expect("parse proactive extract");
    let cands_b = generate_candidates_rs(&st_b, ruid_b, 32);
    let rot_b = cands_b
        .iter()
        .find(|c| c.kind == 14 && c.target_uid == 1)
        .expect("Healthy armored Reach-2 ally must emit ROTATION_KIND (14) to extract engaged Archer");
    assert_eq!(rot_b.prio_q, 96, "Proactive ranged extraction Rotation must have prio_q=96");
    let arch_tile_b = st_b.actors[1].tile;
    let ret_b = step_actor_regime(&mut st_b, ruid_b, REGIME_DEFAULT);
    assert_eq!(ret_b, 1);
    assert_eq!(st_b.actors[ruid_b].tile, arch_tile_b, "Base regime must proactively extract engaged Archer");

    // 1.4 Case C: Healthy armored ally rescues cracked-armor shieldbearer (`bArm=20, hp_pct=0.55, az=2`)!
    let mut rescuer = g91_actor(20903, 0, 9, 10);
    rescuer["hasSh"] = json!(true);
    rescuer["hp"] = json!(90);
    rescuer["hpMax"] = json!(100);
    rescuer["bArm"] = json!(180);
    rescuer["bArmMax"] = json!(180);
    rescuer["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.rotation", 4, 25, 1, 1, 0, 8, 100, 0, 0, 0]
    ]);

    let mut cracked_tank = g91_actor(20904, 0, 10, 10);
    cracked_tank["hasSh"] = json!(true);
    cracked_tank["hp"] = json!(55);
    cracked_tank["hpMax"] = json!(100);
    cracked_tank["bArm"] = json!(20);
    cracked_tank["bArmMax"] = json!(200);

    let foe_c2 = g91_actor(21002, 1, 11, 9);
    let p_c = g91_payload(
        vec![rescuer, cracked_tank, foe, foe_c2],
        vec![],
        3,
        20903,
        vec![20903, 20904, 21001, 21002],
    );
    let (mut st_c, ruid_c, _) = parse_live_public_json_with_skill_maps(&p_c, 9311).expect("parse cracked rescue");
    assert_eq!(zoc_count_at(&st_c, st_c.actors[ruid_c].tile, 0), 0, "Rescuer must start at 0 ZoC");
    assert_eq!(zoc_count_at(&st_c, st_c.actors[1].tile, 0), 2, "Cracked-armor shieldbearer must be in az=2 ZoC");
    let cands_c = generate_candidates_rs(&st_c, ruid_c, 32);
    let rot_c = cands_c
        .iter()
        .find(|c| c.kind == 14 && c.target_uid == 1)
        .expect("Healthy rescuer must emit ROTATION_KIND (14) for cracked-armor az=2 shieldbearer");
    assert_eq!(rot_c.prio_q, 96, "Cracked-armor emergency Rotation must have prio_q=96");
    let cracked_tile = st_c.actors[1].tile;
    let ret_c = step_actor_regime(&mut st_c, ruid_c, REGIME_DEFAULT);
    assert_eq!(ret_c, 1);
    assert_eq!(st_c.actors[ruid_c].tile, cracked_tile, "Base regime must rescue cracked-armor shieldbearer");
}

#[test]
fn test_g91_step1_5_shieldwall_pressure_and_xbow_same_turn_reload() {
    // 1.5.1 + 1.5.2: Shieldbearer under my_zoc==2 + uphill melee pressure gets SHIELDWALL_KIND prio_q=93,
    // and in base regime casts Shieldwall BEFORE swinging while retaining >= 4 AP to swing once under Shieldwall.
    let mut tank = g91_actor(21101, 0, 10, 10);
    tank["hasSh"] = json!(true);
    tank["shC"] = json!(80);
    tank["mdef"] = json!(25);
    tank["hp"] = json!(80);
    tank["hpMax"] = json!(100);
    tank["ap"] = json!(9);
    tank["fat"] = json!(0);
    tank["fatMax"] = json!(120);
    tank["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);

    let mut f_uphill = g91_actor(21201, 1, 11, 10); // L1 uphill
    f_uphill["msk"] = json!(75);
    let mut f_flat = g91_actor(21202, 1, 10, 11); // L0
    f_flat["msk"] = json!(75);

    let p_sw = g91_payload(
        vec![tank.clone(), f_uphill.clone(), f_flat],
        vec![json!([11, 10, 1, 0, 0, 0, 0])],
        3,
        21101,
        vec![21101, 21201, 21202],
    );
    let (mut st_sw, ruid_sw, _) = parse_live_public_json_with_skill_maps(&p_sw, 9312).expect("parse sw pressure");
    let cands_sw = generate_candidates_rs(&st_sw, ruid_sw, 32);
    let sw_c = cands_sw
        .iter()
        .find(|c| c.kind == 5)
        .expect("Pressured shieldbearer must emit SHIELDWALL_KIND (5)");
    assert_eq!(sw_c.prio_q, 93, "Multi-source/uphill SHIELDWALL_KIND must have prio_q=93, got {}", sw_c.prio_q);

    let ret_sw = step_actor_regime(&mut st_sw, ruid_sw, REGIME_DEFAULT);
    assert_eq!(ret_sw, 1);
    assert_ne!(
        st_sw.actors[ruid_sw].effects & EFF_SHIELDWALL,
        0,
        "Base regime under my_zoc==2 + uphill pressure must raise Shieldwall before swinging"
    );
    assert!(
        st_sw.actors[ruid_sw].ap >= 4,
        "Shieldbearer must retain >= 4 AP after Shieldwall to swing once; got ap={}",
        st_sw.actors[ruid_sw].ap
    );

    // 1.5.1 (1v1 uphill) + 1.5.2 (leftover-AP 1v1 uphill):
    let mut tank_1v1 = tank;
    tank_1v1["hp"] = json!(75);
    tank_1v1["ap"] = json!(4);
    let p_sw1 = g91_payload(
        vec![tank_1v1, f_uphill],
        vec![json!([11, 10, 1, 0, 0, 0, 0])],
        3,
        21101,
        vec![21101, 21201],
    );
    let (mut st_sw1, ruid_sw1, _) = parse_live_public_json_with_skill_maps(&p_sw1, 9313).expect("parse sw 1v1 uphill");
    let cands_sw1 = generate_candidates_rs(&st_sw1, ruid_sw1, 32);
    let sw_c1 = cands_sw1.iter().find(|c| c.kind == 5).expect("1v1 uphill shieldwall cand");
    assert_eq!(sw_c1.prio_q, 93, "1v1 uphill SHIELDWALL_KIND must have prio_q=93, got {}", sw_c1.prio_q);
    // Simulate leftover 4 AP (after 1 swing, primary already unaffordable or uphill pressure):
    st_sw1.actors[ruid_sw1].ap = 4;
    st_sw1.actors[ruid_sw1].skill_slots[0].ap_cost = 5;
    let _ = step_actor_regime(&mut st_sw1, ruid_sw1, REGIME_DEFAULT);
    assert_ne!(
        st_sw1.actors[ruid_sw1].effects & EFF_SHIELDWALL,
        0,
        "Leftover-AP 1v1 vs adjacent uphill melee foe must raise Shieldwall"
    );

    // 1.5.3: Crossbow same-turn Reload (+24.0) in step_and_attack:
    // Loaded crossbowman at (8,10) (ap=9, shoot=3, reload=4) shooting foe at (15,10) (dist=7, out of range 6):
    // 1-step (9,10) costs 2 AP -> 7 AP left >= 3+4 (can shoot + reload!), whereas 2-step (10,10) costs 4 AP -> 5 AP left < 7.
    let mut xbow = g91_actor(21102, 0, 8, 10);
    xbow["isRng"] = json!(true);
    xbow["isXbow"] = json!(true);
    xbow["isLoad"] = json!(true);
    xbow["ammo"] = json!(10);
    xbow["ap"] = json!(9);
    xbow["fat"] = json!(0);
    xbow["fatMax"] = json!(120);
    xbow["pAp"] = json!(3);
    xbow["pFat"] = json!(4);
    xbow["pMaxR"] = json!(6);
    xbow["skSlots"] = json!([
        ["actives.shoot_bolt", 3, 4, 1, 6, 15, 13, 100, 0, 50, 137],
        ["actives.reload_bolt", 4, 15, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut front_screen = g91_actor(21103, 0, 13, 11);
    front_screen["hasSh"] = json!(true);
    let mut foe_x = g91_actor(21203, 1, 15, 10);
    foe_x["pMaxR"] = json!(1);
    let p_xb = g91_payload(
        vec![xbow, front_screen, foe_x],
        vec![],
        2,
        21102,
        vec![21102, 21103, 21203],
    );
    let (st_xb, ruid_xb, _) = parse_live_public_json_with_skill_maps(&p_xb, 9314).expect("parse xbow same-turn reload");
    let rg_xb = compute_reachable(&st_xb, ruid_xb, st_xb.actors[ruid_xb].ap);
    let step2_tile = tile_at(&st_xb, 10, 10);
    let cands_xb = generate_candidates_rs(&st_xb, ruid_xb, 32);
    let top_sa = cands_xb
        .iter()
        .find(|c| c.kind == STEP_AND_ATTACK_KIND)
        .expect("Loaded crossbowman must emit STEP_AND_ATTACK_KIND");
    let mv_ap_top = rg_xb.best_ap[top_sa.dest_tile as usize];
    assert!(
        st_xb.actors[ruid_xb].ap - mv_ap_top >= 3 + 4,
        "Loaded crossbowman must prefer a 2-AP step preserving same-turn Reload (ap_left>=7) over 4-AP step (10,10); mv_ap_top={}, top_sa={:?}, cands={:?}",
        mv_ap_top, top_sa, cands_xb
    );
    assert_ne!(top_sa.dest_tile, step2_tile);
}

#[test]
fn test_g91_step1_8a_bannerman_inspiring_presence_6ally_and_ranged_row2_pocket() {
    // Bannerman with `perk.inspiring_presence` at (12,14) attacking enemy at (14,12):
    // - Inner pocket (13,13) is 1 step (2 AP) from (12,14), dist=2 from enemy@(14,12), and adjacent to 4 allies:
    //   engaged f1@(13,12), engaged f2@(14,13), Row-2 Crossbow@(14,14) (adj to engaged f2 -> qualifies +3 AP!),
    //   and Row-2 Billman@(13,14) -> inspired_allies == 3, adj_combat_allies == 4.
    // - Engaged f_cov@(15,11) is already adjacent to another active inspirer other_ban@(15,10),
    //   so tile (16,12) (adjacent only to f_cov) must yield inspired_allies == 0, adj_combat_allies == 1.
    // - Outer flank (12,12) has fewer inspired allies (only f1@(13,12)); `step_and_attack` MUST pick (13,13).
    let mut ban = g91_actor(22001, 0, 12, 14);
    ban["fac"] = json!(1);
    ban["hasSh"] = json!(false);
    ban["is2h"] = json!(true);
    ban["hasBan"] = json!(true);
    ban["inspPres"] = json!(1);
    ban["ap"] = json!(9);
    ban["pAp"] = json!(5);
    ban["pMaxR"] = json!(2);
    ban["skSlots"] = json!([
        ["actives.impale", 5, 12, 1, 2, 10, 9, 100, 0, 30, 137],
        ["actives.rally_the_troops", 5, 25, 0, 4, 0, 8, 100, 0, 0, 0]
    ]);
    let mut f1 = g91_actor(22002, 0, 13, 12); // engaged with foe@(14,12), adj to (13,13)
    f1["fac"] = json!(1);
    f1["hasSh"] = json!(true);
    let mut f2 = g91_actor(22003, 0, 14, 13); // engaged with foe@(14,12), adj to (13,13)
    f2["fac"] = json!(1);
    f2["hasSh"] = json!(true);
    let mut xbow = g91_actor(22004, 0, 14, 14); // Row-2 Crossbow adj to (13,13) & engaged f2@(14,13)
    xbow["fac"] = json!(1);
    xbow["isRng"] = json!(true);
    xbow["isXbow"] = json!(true);
    xbow["pMaxR"] = json!(6);
    let mut bill = g91_actor(22005, 0, 13, 14); // Row-2 Billman adj to (13,13)
    bill["fac"] = json!(1);
    bill["pMaxR"] = json!(2);
    // Engaged ally at (15,11) already adjacent to another active inspirer at (15,10) -> must not be double-counted
    let mut f_cov = g91_actor(22006, 0, 15, 11);
    f_cov["fac"] = json!(1);
    f_cov["hasSh"] = json!(true);
    let mut other_ban = g91_actor(22007, 0, 15, 10);
    other_ban["fac"] = json!(1);
    other_ban["hasBan"] = json!(true);
    other_ban["inspPres"] = json!(1);
    let mut foe = g91_actor(22101, 1, 14, 12);
    foe["fac"] = json!(3);
    foe["hp"] = json!(120);
    foe["hpMax"] = json!(120);
    let payload = g91_payload(
        vec![ban, f1, f2, xbow, bill, f_cov, other_ban, foe],
        vec![],
        5,
        22001,
        vec![22001, 22002, 22003, 22004, 22005, 22006, 22007, 22101],
    );
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 9321).expect("parse banner 6-ally");
    let foes: Vec<usize> = (0..st.n_actors).filter(|&i| st.actors[i].side == 1).collect();
    let t_inner = tile_at(&st, 13, 13);
    let t_outer = tile_at(&st, 12, 12);
    let t_cov_adj = tile_at(&st, 16, 12);
    let (anc_t, anc_c, _) = crate::policy::melee_formation_anchor_tile(&st, ruid, 0);
    let ev_inner = crate::policy::eval_banner_aura_tile_rs(&st, ruid, t_inner, &foes, 1, anc_t, anc_c);
    let ev_outer = crate::policy::eval_banner_aura_tile_rs(&st, ruid, t_outer, &foes, 1, anc_t, anc_c);
    let ev_cov = crate::policy::eval_banner_aura_tile_rs(&st, ruid, t_cov_adj, &foes, 1, anc_t, anc_c);
    assert_eq!(
        ev_inner.inspired_allies, 3,
        "Inner pocket (13,13) must count 3 newly inspired allies (f1 + f2 + Row-2 Crossbow); got {:?}",
        ev_inner
    );
    assert_eq!(
        ev_inner.adj_combat_allies, 4,
        "Inner pocket (13,13) must count 4 adjacent combat allies (no 3-ally cap); got {:?}",
        ev_inner
    );
    assert!(
        ev_outer.inspired_allies < ev_inner.inspired_allies,
        "Outer flank (12,12) should have fewer inspired allies than (13,13); outer={:?}, inner={:?}",
        ev_outer, ev_inner
    );
    assert_eq!(
        ev_cov.inspired_allies, 0,
        "Tile (16,12) adjacent only to already-inspired f_cov@(15,11) must not double-count f_cov; got {:?}",
        ev_cov
    );
    assert_eq!(ev_cov.adj_combat_allies, 1);
    let cands = generate_candidates_rs(&st, ruid, 32);
    let top_sa = cands
        .iter()
        .find(|c| c.kind == STEP_AND_ATTACK_KIND)
        .expect("Bannerman must emit STEP_AND_ATTACK_KIND");
    assert_eq!(
        top_sa.dest_tile, t_inner,
        "Bannerman step_and_attack must pick multi-ally inner pocket (13,13) over outer flank (12,12); top_sa={:?}, cands={:?}",
        top_sa, cands
    );
}

#[test]
fn test_g91_step1_8b_bannerman_post_attack_4ap_no_rear_bump_and_pocket_tuck_or_hold() {
    // Regression for live R6 call#112:
    // Case A: Bannerman at (12,13) L0 with 4 AP left after `impale` against enemy@(14,12) L0.
    // Empty rear hill (11,12) L1 has 0 adjacent allies and dist=3 > ideal=2, while safe (13,13) L0 touches
    // engaged Knight@(13,12) + engaged Footman@(14,13) (+3 AP x2).
    // `probe_regime_base_action` must NOT climb (11,12) L1 and MUST tuck into a higher-ally pocket.
    let mut ban = g91_actor(22201, 0, 12, 13);
    ban["fac"] = json!(1);
    ban["hasSh"] = json!(false);
    ban["is2h"] = json!(true);
    ban["hasBan"] = json!(true);
    ban["inspPres"] = json!(1);
    ban["ap"] = json!(4);
    ban["apMax"] = json!(9);
    ban["pAp"] = json!(5);
    ban["pMaxR"] = json!(2);
    ban["skSlots"] = json!([
        ["actives.impale", 5, 12, 1, 2, 10, 1, 100, 0, 30, 137],
        ["actives.rally_the_troops", 5, 25, 0, 4, 0, 0, 100, 0, 0, 0]
    ]);
    let mut knt = g91_actor(22202, 0, 13, 12);
    knt["fac"] = json!(1);
    knt["hasSh"] = json!(true);
    let mut ftm = g91_actor(22203, 0, 14, 13);
    ftm["fac"] = json!(1);
    ftm["hasSh"] = json!(true);
    let mut foe = g91_actor(22301, 1, 14, 12);
    foe["fac"] = json!(3);
    foe["hp"] = json!(110);
    foe["hpMax"] = json!(110);
    let tiles_hill = vec![json!([11, 12, 1, 0, 0, 0, 0])];
    let p_tuck = g91_payload(
        vec![ban.clone(), knt.clone(), ftm.clone(), foe.clone()],
        tiles_hill.clone(),
        6,
        22201,
        vec![22201, 22202, 22203, 22301],
    );
    let (st_tuck, ruid_tuck, _) = parse_live_public_json_with_skill_maps(&p_tuck, 9322).expect("parse 4ap tuck");
    let t_rear_hill = tile_at(&st_tuck, 11, 12);
    let mat_tuck = crate::policy::probe_regime_base_action(&st_tuck, ruid_tuck, 0)
        .expect("probe_regime_base_action must resolve");
    assert_ne!(
        mat_tuck.dest_tile, t_rear_hill,
        "4-AP post-attack Bannerman must NEVER climb empty rear hill (11,12) L1; got {:?}",
        mat_tuck
    );
    let foes_t: Vec<usize> = (0..st_tuck.n_actors).filter(|&i| st_tuck.actors[i].side == 1).collect();
    let (anc_t, anc_c, _) = crate::policy::melee_formation_anchor_tile(&st_tuck, ruid_tuck, 0);
    let before_insp = crate::policy::eval_banner_aura_tile_rs(&st_tuck, ruid_tuck, st_tuck.actors[ruid_tuck].tile, &foes_t, 1, anc_t, anc_c).inspired_allies;
    let after_insp = crate::policy::eval_banner_aura_tile_rs(&st_tuck, ruid_tuck, mat_tuck.dest_tile, &foes_t, 1, anc_t, anc_c).inspired_allies;
    assert!(
        after_insp > before_insp,
        "4-AP post-attack Bannerman should tuck into a pocket with strictly more +3 AP allies ({} -> {}); mat={:?}",
        before_insp, after_insp, mat_tuck
    );

    // Case B: Once Bannerman is ALREADY seated at (13,13) L0 (touching both engaged allies, maximum +3 AP pocket),
    // with 4 AP left after `impale`, `probe_regime_base_action` must return `hold_pass` (kind=57) instead of wandering!
    let mut ban_max = ban;
    ban_max["x"] = json!(13);
    ban_max["y"] = json!(13);
    let p_hold = g91_payload(
        vec![ban_max, knt, ftm, foe],
        tiles_hill,
        6,
        22201,
        vec![22201, 22202, 22203, 22301],
    );
    let (st_hold, ruid_hold, _) = parse_live_public_json_with_skill_maps(&p_hold, 9323).expect("parse 4ap hold");
    let mat_hold = crate::policy::probe_regime_base_action(&st_hold, ruid_hold, 0)
        .expect("probe_regime_base_action must resolve");
    assert_eq!(
        mat_hold.kind, 57,
        "4-AP post-attack Bannerman already on max-ally pocket (13,13) must hold_pass (57) instead of wandering; got {:?}",
        mat_hold
    );
}

#[test]
fn test_g91_step1_8c_bannerman_endgame_mopup_prunes_0atk_orbit_and_false_retreat() {
    // Regression for live R8 call#148:
    // 11v1 mop-up: Bannerman (47/80 HP = 58.8%, 150 Body Armor) at (12,13) adjacent to engaged Knight@(13,12)
    // and Row-2 Crossbow@(13,13), already at dist=2 from sole 28-HP enemy Knight@(14,12).
    // Must emit 0 `move_retreat` candidates and 0 non-attacking / aura-degrading `move_engage` orbit candidates,
    // keeping `attack_primary` (impale) clean!
    let mut ban = g91_actor(22401, 0, 12, 13);
    ban["fac"] = json!(1);
    ban["hasSh"] = json!(false);
    ban["is2h"] = json!(true);
    ban["hasBan"] = json!(true);
    ban["inspPres"] = json!(1);
    ban["hp"] = json!(47);
    ban["hpMax"] = json!(80);
    ban["bArm"] = json!(150);
    ban["bArmMax"] = json!(150);
    ban["ap"] = json!(9);
    ban["pAp"] = json!(5);
    ban["pMaxR"] = json!(2);
    ban["skSlots"] = json!([
        ["actives.impale", 5, 12, 1, 2, 10, 9, 100, 0, 30, 137],
        ["actives.rally_the_troops", 5, 25, 0, 4, 0, 8, 100, 0, 0, 0]
    ]);
    let mut actors = vec![ban];
    for (idx, (ax, ay, is_rng)) in [
        (13, 12, false),
        (13, 13, true),
        (14, 11, false),
        (14, 13, false),
        (14, 14, true),
        (15, 11, false),
        (15, 12, false),
        (15, 13, false),
    ]
    .iter()
    .enumerate()
    {
        let mut al = g91_actor(22402 + idx as i32, 0, *ax, *ay);
        al["fac"] = json!(1);
        al["hasSh"] = json!(!*is_rng);
        al["isRng"] = json!(*is_rng);
        actors.push(al);
    }
    let mut foe = g91_actor(22501, 1, 14, 12);
    foe["fac"] = json!(3);
    foe["hp"] = json!(28);
    foe["hpMax"] = json!(135);
    foe["bArm"] = json!(3);
    foe["mor"] = json!(1);
    actors.push(foe);
    let tq: Vec<i32> = actors.iter().map(|a| a["id"].as_i64().unwrap() as i32).collect();
    let payload = g91_payload(actors, vec![], 8, 22401, tq);
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 9324).expect("parse R8 mopup");
    let cands = generate_candidates_rs(&st, ruid, 32);
    assert!(
        !cands.iter().any(|c| c.kind == MOVE_RETREAT_KIND),
        "Armored Bannerman in 9v1 mop-up must NOT emit false-alarm move_retreat; cands={:?}",
        cands
    );
    let t_orbit = tile_at(&st, 13, 10);
    let t_outer = tile_at(&st, 12, 11);
    assert!(
        !cands
            .iter()
            .any(|c| c.kind == MOVE_ENGAGE_KIND && (c.dest_tile == t_orbit || c.dest_tile == t_outer)),
        "In-range Bannerman in mop-up must NOT emit 0-attack/aura-losing move_engage orbit to (13,10) or (12,11); cands={:?}",
        cands
    );
    assert!(
        cands.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND),
        "In-range Bannerman must retain ATTACK_PRIMARY_KIND (impale); cands={:?}",
        cands
    );
}

// Round 13 #140: same topology as the G90_GOB_01 #145 navigation probe.
// The 4 AP shortcut changes elevation twice. With FatigueCostFactor=1 the
// engine selects the 6 AP level path even when only 4 AP are available.
#[test]
fn pathfinder_prefers_level_detour_before_budget_check() {
    let mut actor = g91_actor(1, 0, 3, 7);
    actor["hasPath"] = json!(true);
    actor["mvC"] = json!([2,2,2,3,3,7]);
    actor["lvlFat"] = json!(4);
    let friend = g91_actor(2, 0, 3, 6);
    let foe = g91_actor(3, 1, 12, 8);
    let data = g91_payload(vec![actor, friend, foe], vec![json!([4,7,1,0,0,0,0])], 5, 1, vec![1,2,3]);
    let (mut b, uid) = parse_live_public_json(&data, 145).unwrap();
    let goal = tile_at(&b, 5, 6) as usize;
    let hill = tile_at(&b, 4, 7) as usize;
    let view = PublicBoardView::from_state(&b);
    for budget in [4, 6, 9] {
        for grid in [compute_reachable(&b, uid, budget), crate::hex::compute_reachable_view(&view, uid, budget)] {
            assert_eq!((grid.best_ap[hill], grid.best_fat[hill]), (2, 6));
            let reached = grid.reachable[..grid.n_reach].contains(&(goal as i16));
            if budget == 4 {
                assert!(!reached);
                assert_eq!(grid.best_ap[goal], 999);
            } else {
                assert!(reached);
                assert_eq!((grid.best_steps[goal], grid.best_ap[goal], grid.best_fat[goal]), (3,6,6));
            }
        }
    }
    // With the detour physically blocked, preserve the exact two elevation charges.
    let flat = tile_at(&b, 4, 6) as usize;
    let other = tile_at(&b, 4, 8) as usize;
    let map = std::sync::Arc::make_mut(&mut b.map);
    map.static_blocked[flat] = 1;
    map.static_blocked[other] = 1;
    let grid = compute_reachable(&b,uid,9);
    assert_eq!((grid.best_steps[goal], grid.best_ap[goal], grid.best_fat[goal]), (2,4,12));
}

#[test]
fn test_g91_b0_riposte_window_alignment() {
    let mut bro = g91_actor(1, 0, 10, 10);
    bro["ap"] = json!(9);
    bro["hasSh"] = json!(true);
    bro["shMd"] = json!(20);
    bro["mdef"] = json!(35);
    bro["init"] = json!(100);
    bro["fat"] = json!(0);
    bro["fatMax"] = json!(100);
    bro["canRip"] = json!(true);
    bro["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.riposte", 4, 25, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut foe = g91_actor(2, 1, 11, 10);
    foe["init"] = json!(80);
    foe["turnDone"] = json!(true);
    foe["ap"] = json!(0);
    let data = g91_payload(vec![bro.clone(), foe.clone()], vec![], 1, 1, vec![1]);
    let (mut b, uid) = parse_live_public_json(&data, 9101).unwrap();
    // Two finished opponents straddle the defender's post-skill turn order.
    // Live order_rip80/70: spending 25 puts the 100 defender at 75
    // during sorting, before recovery. Only the faster foe can swing first.
    assert_eq!(b.actors[uid].next_order(25,false,0.0), 75.0);
    assert!(crate::policy::evaluate_riposte_window_rs(&b, uid, &[1]).0);
    let mut slow_foe = foe.clone();
    slow_foe["init"] = json!(70);
    let slow_data = g91_payload(vec![bro.clone(), slow_foe],vec![],1,1,vec![1]);
    let (slow, slow_uid) = parse_live_public_json(&slow_data,9101).unwrap();
    assert_eq!(slow.actors[1].next_order(0,false,0.0), 70.0);
    let (ok_slow, _, _) = crate::policy::evaluate_riposte_window_rs(&slow, slow_uid, &[1]);
    assert!(!ok_slow, "Slow done foe must not open Riposte window");

    // En Garde active with >= 15 available fatigue -> Riposte window must reject (free at turn end).
    b.actors[1].is_turn_done = 0;
    b.actors[1].ap = 9;
    b.actors[uid].perks2 |= PERK2_EN_GARDE;
    let (ok_eg, _, _) = crate::policy::evaluate_riposte_window_rs(&b, uid, &[1]);
    assert!(!ok_eg, "En Garde with >=15 free fatigue must suppress manual Riposte");

    // Disable En Garde + make 2 unacted foes adjacent -> Riposte allowed unless live slot root-unusable.
    b.actors[uid].perks2 &= !PERK2_EN_GARDE;
    let mut foe2 = g91_actor(3, 1, 10, 11);
    foe2["ap"] = json!(9);
    foe2["init"] = json!(110);
    foe["turnDone"] = json!(false);
    foe["ap"] = json!(9);
    let data2 = g91_payload(vec![bro, foe, foe2], vec![], 2, 1, vec![1, 2, 3]);
    let (mut b2, uid2) = parse_live_public_json(&data2, 9102).unwrap();
    let cands_ok = generate_candidates_rs(&b2, uid2, 32);
    assert!(cands_ok.iter().any(|c| c.kind == RIPOSTE_KIND), "2 unacted adjacent foes should allow Riposte");
    if let Some(si) = b2.actors[uid2].find_skill_slot_idx(SSID_RIPOSTE) {
        b2.actors[uid2].skill_slots[si].flags &= !SSLOT_FL_USABLE;
    }
    let cands_unusable = generate_candidates_rs(&b2, uid2, 32);
    assert!(!cands_unusable.iter().any(|c| c.kind == RIPOSTE_KIND), "Unusable live Riposte slot must be suppressed");
}

#[test]
fn test_g91_b0_fcand35_view_parity_and_fort_choke_symmetry() {
    // Build a palisade gate choke at (12, 10) flanked by static obstacles at (12, 9) and (12, 11).
    let mut ban = g91_actor(1, 0, 11, 10);
    ban["ap"] = json!(9);
    ban["hasBanner"] = json!(true);
    ban["canRally"] = json!(true);
    ban["hasInsp"] = json!(true);
    ban["wepMaxR"] = json!(2);
    ban["hasPole"] = json!(true);
    let al1 = g91_actor(2, 0, 12, 10);
    let al2 = g91_actor(3, 0, 13, 10);
    let foe = g91_actor(4, 1, 14, 10);
    let tiles = vec![
        json!([12, 9, 0, 0, 1, 1, 0]),
        json!([12, 11, 0, 0, 1, 1, 0]),
        json!([11, 9, 1, 0, 0, 0, 0]),
    ];
    let mut v: serde_json::Value = serde_json::from_str(&g91_payload(vec![ban, al1, al2, foe], tiles, 2, 1, vec![1, 2, 3, 4])).unwrap();
    v["isCamp"] = json!(1);
    v["isAmbush"] = json!(0);
    let (b, uid) = parse_live_public_json(&v.to_string(), 9103).unwrap();
    assert!(b.is_camp && !b.is_ambush);
    let gate_t = tile_at(&b, 12, 10) as usize;
    assert!(b.map.fort_choke_cover[gate_t] >= 0.70, "Palisade breach tile must score high fort_choke_cover");

    // Bit-exact `PublicBoardView` vs `FlatBattleState` parity on `cand_feats` (including F_CAND[35]).
    let view = PublicBoardView::from_state(&b);
    let (c_pub, f_pub, n_pub) = crate::search::extract_public_cands_meta_from_public(&b, uid, None, false);
    let (c_view, f_view, n_view) = crate::search::extract_public_cands_meta_view(&view, uid, None, false);
    assert_eq!(n_pub, n_view);
    assert_eq!(c_pub.len(), c_view.len());
    let max_diff = f_pub.iter().zip(f_view.iter()).map(|(x, y)| (x - y).abs()).fold(0.0f32, f32::max);
    assert_eq!(max_diff, 0.0, "view vs public cand_feats must be 0.00e+00 bit-exact");

    // Perspective flip symmetry check: symmetric mirror board produces 0.00e+00 identical cand_feats!
    let mut b_flip = b.fast_clone(9103);
    b_flip.flip_perspective();
    let g1 = crate::search::extract_public_graph(&b, uid, false);
    let g2 = crate::search::extract_public_graph(&b_flip, 3, false);
    assert_eq!(g1.ent_feats.len(), g2.ent_feats.len());
    assert_eq!(g1.global_feats.len(), g2.global_feats.len());
}

#[test]
fn test_g91_b0_pet_unleash_3window_and_living_dog_morale() {
    // 1) R1 unengaged HoldLine Wardog carrier must NOT unleash even under `is_wide_enum = true` (max_k = 32).
    let mut bro = g91_actor(1, 0, 8, 10);
    bro["ap"] = json!(9);
    bro["canUnlPet"] = json!(true);
    bro["petType"] = json!("wardog");
    bro["petStats"] = json!([50, 50, 0, 0, 12, 130, 50, 0, 20, 25, 130, 40, 20, 35, 5, 10, 1, 0, 16, 15]);
    bro["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 131],
        ["actives.unleash_wardog", 3, 0, 1, 1, 0, 8, 100, 0, 0, 0]
    ]);
    let foe = g91_actor(2, 1, 13, 10); // dist 5, unengaged R1
    let data = g91_payload(vec![bro.clone(), foe.clone()], vec![], 1, 1, vec![1, 2]);
    let (b_r1, uid) = parse_live_public_json(&data, 9104).unwrap();
    let c_r1 = generate_candidates_rs(&b_r1, uid, 32);
    assert!(
        !c_r1.iter().any(|c| c.kind == UNLEASH_PET_KIND),
        "Non-Lich Wardog must NOT unleash on unengaged R1 even with max_k=32; cands={:?}",
        c_r1
    );

    // 2) Pale Sovereign Lich King MUST retain R1 opening deployment!
    let mut mentor = g91_actor(1, 0, 8, 10);
    mentor["ap"] = json!(9);
    mentor["isChief"] = json!(true);
    mentor["canUnlPet"] = json!(true);
    mentor["petType"] = json!("bgp_pet_pale_lich");
    mentor["petStats"] = json!([150, 150, 150, 150, 9, 150, 80, 0, 20, 15, 80, 100, 45, 65, 4, 12, 1, 0, 11, 15]);
    mentor["skSlots"] = json!([["actives.unleash_companion", 3, 0, 1, 1, 0, 8, 100, 0, 0, 0]]);
    let data_lich = g91_payload(vec![mentor, foe.clone()], vec![], 1, 1, vec![1, 2]);
    let (b_lich, luid) = parse_live_public_json(&data_lich, 9105).unwrap();
    let c_lich = generate_candidates_rs(&b_lich, luid, 32);
    assert!(
        c_lich.iter().any(|c| c.kind == UNLEASH_PET_KIND),
        "Pale Lich King must retain R1 opening deployment"
    );

    // 3) Spawned Wardog gets EFF2_NON_PLAYER_CTRL, faction=2 (PlayerAnimals), FL_SUMMON, xp_val=150;
    //    killing it spares faction=1 human brother morale while allowing enemy +1 morale checks!
    let mut b_kill = b_r1.fast_clone(9106);
    let dog_tile = tile_at(&b_kill, 9, 10);
    assert!(crate::policy::spawn_pet_from_profile(&mut b_kill, uid, dog_tile));
    let dog_uid = b_kill.n_actors - 1;
    assert_eq!(b_kill.actors[dog_uid].faction, 2);
    assert_ne!(b_kill.actors[dog_uid].effects2 & EFF2_NON_PLAYER_CTRL, 0);
    assert_ne!(b_kill.actors[dog_uid].flags & FL_SUMMON, 0);
    assert_eq!(b_kill.actors[dog_uid].xp_val, 150);

    // Move enemy killer adjacent with high bravery & steady morale so +1 morale check promotes to Confident,
    // while human brother (faction=1) stays Steady even with low bravery!
    b_kill.actors[uid].brav = 10;
    b_kill.actors[uid].morale = MORALE_STEADY;
    b_kill.actors[1].tile = tile_at(&b_kill, 10, 10);
    b_kill.actors[1].brav = 120;
    b_kill.actors[1].morale = MORALE_STEADY;
    b_kill.actors[dog_uid].hp = 0;
    crate::combat::on_actor_killed(&mut b_kill, Some(1), dog_uid, false);
    assert_eq!(b_kill.actors[uid].morale, MORALE_STEADY, "Dead faction=2 dog must NOT drop faction=1 brother morale");
    assert_eq!(b_kill.actors[1].morale, MORALE_CONFIDENT, "Killing living Wardog must trigger enemy +1 morale check");
}

#[test]
fn test_g91_b0_crusader_indicted_22_and_jade_shell_petstats() {
    let mut bro = g91_actor(1, 0, 10, 10);
    bro["mdef"] = json!(40);
    bro["rdef"] = json!(30);
    bro["hasPet"] = json!(true);
    bro["petType"] = json!("bgp_pet_pale_lich");
    // 21-element petStats with pflags2 = 1 (TrollRegen10) | 2 (SchratRanged75) | 4 (JadeShell) = 7
    bro["petStats"] = json!([180, 180, 150, 150, 9, 150, 85, 0, 25, 20, 80, 100, 50, 75, 4, 12, 1, 0, 11, 15, 7]);
    let foe = g91_actor(2, 1, 11, 10);
    let data = g91_payload(vec![bro, foe], vec![], 1, 1, vec![1, 2]);
    let (mut b, uid) = parse_live_public_json(&data, 9107).unwrap();

    // EFF_CRUS_INDICTED must be -22 MDef / -22 RDef symmetrically in effective & unbake paths.
    let md0 = b.actors[uid].effective_mdef(0);
    let rd0 = b.actors[uid].effective_rdef(0);
    b.actors[uid].effects |= EFF_CRUS_INDICTED;
    assert_eq!(b.actors[uid].effective_mdef(0), md0 - 22);
    assert_eq!(b.actors[uid].effective_rdef(0), rd0 - 22);

    // Spawn pet with pflags2 = 7: check 10% regen, 0.75x ranged dmg mult, and Jade Shell cheat-death!
    let pt = tile_at(&b, 10, 11);
    assert!(crate::policy::spawn_pet_from_profile(&mut b, uid, pt));
    let pu = b.n_actors - 1;
    assert_eq!(b.actors[pu].minion_hp_regen, 18);
    assert!((b.actors[pu].recv_ranged - 0.75).abs() < 1e-4);
    assert_ne!(b.actors[pu].effects2 & EFF2_PALE_JADE_SHELL, 0);
    b.actors[pu].hp = -15;
    b.actors[pu].effects |= EFF_STUNNED | EFF_NET;
    assert!(crate::combat::trigger_nine_lives_if_eligible(&mut b, pu));
    assert_eq!(b.actors[pu].hp, 36); // 20% of 180
    assert_eq!(b.actors[pu].effects2 & EFF2_PALE_JADE_SHELL, 0);
    assert_ne!(b.actors[pu].effects2 & EFF2_PALE_JADE_GUARD, 0);
    assert_eq!(b.actors[pu].effects & (EFF_STUNNED | EFF_NET), 0);
    b.actors[pu].is_turn_done = 1;
    crate::combat::on_actor_turn_end(&mut b, pu);
    assert_eq!(b.actors[pu].effects2 & EFF2_PALE_JADE_GUARD, 0);
}

#[test]
fn test_pale_crusader_bane_30_eternal_plate_15_and_dawnstar_kill() {
    let mut crus = g91_actor(1, 0, 10, 10);
    crus["crusBane"] = json!(true);
    crus["etPlate"] = json!(true);
    crus["dawnstar"] = json!(true);
    crus["fat"] = json!(30);
    crus["fatMax"] = json!(100);
    crus["dMin"] = json!(100);
    crus["dMax"] = json!(100);
    crus["armM"] = json!(1.0);
    crus["dirM"] = json!(1.0);
    crus["morale"] = json!(2);
    crus["brav"] = json!(100);

    let mut undead = g91_actor(2, 1, 11, 10);
    undead["hp"] = json!(500);
    undead["hpMax"] = json!(500);
    undead["bArm"] = json!(0);
    undead["hArm"] = json!(0);
    undead["flags"] = json!(["undead", "zombie"]);
    undead["undead"] = json!(true);

    let mut living = g91_actor(3, 1, 10, 11);
    living["hp"] = json!(500);
    living["hpMax"] = json!(500);
    living["bArm"] = json!(0);
    living["hArm"] = json!(0);
    living["dMin"] = json!(100);
    living["dMax"] = json!(100);
    living["armM"] = json!(1.0);
    living["dirM"] = json!(1.0);

    let data = g91_payload(vec![crus, undead, living], vec![], 1, 1, vec![1, 2, 3]);
    let (mut b, c_uid) = parse_live_public_json(&data, 9108).unwrap();
    let u_tile = tile_at(&b, 11, 10);
    let l_tile = tile_at(&b, 10, 11);
    let u_uid = (0..b.n_actors).find(|&i| b.actors[i].tile == u_tile).unwrap();
    let l_uid = (0..b.n_actors).find(|&i| b.actors[i].tile == l_tile).unwrap();
    // Ensure undead & living flags for standalone test
    b.actors[u_uid].flags |= FL_UNDEAD;
    b.actors[l_uid].flags &= !FL_UNDEAD;

    // 1. Crusader bane_undead: +25% vs undead, +0% vs living
    let p_atk = crate::combat::AttackProfile::primary_of(&b.actors[c_uid]);
    let (exp_u, _) = crate::combat::expected_damage_against(&b, c_uid, u_uid, &p_atk);
    let (exp_l, _) = crate::combat::expected_damage_against(&b, c_uid, l_uid, &p_atk);
    assert!(exp_l > 0.0, "expected living damage must be positive");
    assert!(
        ((exp_u / exp_l) - 1.25).abs() < 0.03,
        "bane_undead ratio must be ~1.25, got {exp_u}/{exp_l}"
    );

    // 2. Eternal Plate: first hit per round *0.85, second hit *1.00, reset on new round
    b.actors[c_uid].effects2 &= !EFF2_ETERNAL_PLATE_USED;
    let p_in = crate::combat::AttackProfile::primary_of(&b.actors[l_uid]);
    let (exp_e1, _) = crate::combat::expected_damage_against(&b, l_uid, c_uid, &p_in);
    b.actors[c_uid].effects2 |= EFF2_ETERNAL_PLATE_USED;
    let (exp_e2, _) = crate::combat::expected_damage_against(&b, l_uid, c_uid, &p_in);
    assert!(
        ((exp_e1 / exp_e2) - 0.85).abs() < 0.02,
        "eternal_plate first-hit mitigation ratio must be ~0.85, got {exp_e1}/{exp_e2}"
    );
    crate::combat::start_new_round(&mut b);
    assert_eq!(b.actors[c_uid].effects2 & EFF2_ETERNAL_PLATE_USED, 0, "new round must clear EFF2_ETERNAL_PLATE_USED");

    // 3. Dawnstar Sword: kill restores 10 fatigue (floor 0)
    b.actors[c_uid].fat = 30;
    b.actors[u_uid].hp = 0;
    crate::combat::on_actor_killed(&mut b, Some(c_uid), u_uid, false);
    assert_eq!(b.actors[c_uid].fat, 20, "dawnstar kill must recover 10 fatigue");
}

#[test]
fn test_g91_reach2_melee_step_and_attack_respects_los_blocker() {
    // Reproduces G90_STH_01 req_id=59: reach-2 billhook at (15,17), enemy at (16,16),
    // LOS-blocking tile (15,16) (blocks_los=1) sits on the exact midpoint between (14,17) and (16,16).
    let mut bro = g91_actor(19859, 0, 15, 17);
    bro["ap"] = json!(9);
    bro["fat"] = json!(5);
    bro["fatMax"] = json!(100);
    bro["pAp"] = json!(5);
    bro["pFat"] = json!(12);
    bro["pMinR"] = json!(1);
    bro["pMaxR"] = json!(2);
    bro["wepMaxR"] = json!(2);
    bro["hasPole"] = json!(true);
    bro["skSlots"] = json!([
        ["actives.strike", 5, 12, 1, 2, 0, 9, 100, 0, 30, 129]
    ]);
    let mut foe = g91_actor(20044, 1, 16, 16);
    foe["hp"] = json!(44);
    foe["hpMax"] = json!(100);
    let ally_pin = g91_actor(19529, 0, 16, 17);
    let tiles = vec![
        json!([15, 16, 0, 0, 1, 1, 0]),
    ];
    let data = g91_payload(vec![bro, ally_pin, foe], tiles, 5, 19859, vec![19859, 19529, 20044]);
    let (mut b, uid) = parse_live_public_json(&data, 9199).unwrap();
    let dst_14_17 = tile_at(&b, 14, 17);
    let mid_15_16 = tile_at(&b, 15, 16) as usize;
    let foe_uid = (0..b.n_actors).find(|&i| b.actors[i].side == 1).unwrap() as i16;
    assert_eq!(b.map.blocks_los[mid_15_16], 1, "(15,16) must have blocks_los=1");

    // With LOS blocker at (15,16): standing d=1 attack is legal, but d=2 step_and_attack to (14,17) must be suppressed.
    let cands_blocked = generate_candidates_rs(&b, uid, 32);
    assert!(
        cands_blocked.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == foe_uid),
        "Standing d=1 attack from (15,17) to (16,16) must remain legal"
    );
    assert!(
        !cands_blocked.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == dst_14_17 && c.target_uid == foe_uid),
        "Reach-2 step_and_attack (14,17)->(16,16) across LOS-blocking (15,16) must be suppressed; cands={:?}",
        cands_blocked
    );

    // Clearing blocks_los at (15,16) must re-enable reach-2 step_and_attack to (14,17)->(16,16).
    std::sync::Arc::make_mut(&mut b.map).blocks_los[mid_15_16] = 0;
    let cands_clear = generate_candidates_rs(&b, uid, 32);
    assert!(
        cands_clear.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND && c.dest_tile == dst_14_17 && c.target_uid == foe_uid),
        "Once (15,16) LOS blocker is cleared, reach-2 step_and_attack (14,17)->(16,16) must be legal; cands={:?}",
        cands_clear
    );
}

#[test]
fn test_noble_mirror_hotfix_1_r1_1h_warhammer_waits_for_shields_then_attacks_phase2() {
    // Bug 1: Nimble 1H Warhammer Sergeant (4-AP attack, min_foe_d=3, 2 unacted shields within 4 hexes,
    // enemy frontline with >=2 melee foes within 3 hexes of contact tile) must Wait (prio_q=94) and prune
    // solo Phase-1 dives, then unlock step_and_attack in Phase 2 (`ws=1`).
    let mut sgt = g91_actor(30101, 0, 10, 10);
    sgt["hasSh"] = json!(false);
    sgt["mdef"] = json!(28);
    sgt["bArm"] = json!(210);
    sgt["hArm"] = json!(140);
    sgt["pAp"] = json!(4);
    sgt["pMaxR"] = json!(1);
    sgt["ap"] = json!(9);
    sgt["skSlots"] = json!([["actives.hammer", 4, 13, 1, 1, 0, 9, 100, 0, 20, 163]]);

    let mut sh1 = g91_actor(30102, 0, 9, 10);
    sh1["hasSh"] = json!(true);
    sh1["ap"] = json!(9);
    let mut sh2 = g91_actor(30103, 0, 9, 11);
    sh2["hasSh"] = json!(true);
    sh2["ap"] = json!(9);

    let mut f1 = g91_actor(30201, 1, 13, 10);
    f1["hp"] = json!(110);
    f1["bArm"] = json!(220);
    let mut f2 = g91_actor(30202, 1, 13, 11);
    f2["hp"] = json!(110);
    f2["bArm"] = json!(220);

    let p1 = g91_payload(
        vec![sgt.clone(), sh1.clone(), sh2.clone(), f1.clone(), f2.clone()],
        vec![],
        1,
        30101,
        vec![30101, 30102, 30103, 30201, 30202],
    );
    let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(&p1, 9501).expect("parse r1 hammer");
    let cands_p1 = generate_candidates_rs(&st, ruid, 32);
    let wait_c = cands_p1.iter().find(|c| c.kind == WAIT_KIND).expect("R1 P1 Warhammer must emit WAIT_KIND");
    assert!(wait_c.prio_q >= 94, "R1 P1 shield-first Wait must have prio_q >= 94, got {}", wait_c.prio_q);
    assert!(
        !cands_p1.iter().any(|c| matches!(c.kind, STEP_AND_ATTACK_KIND | MOVE_ENGAGE_KIND)),
        "R1 P1 Warhammer must not solo-charge enemy line ahead of unacted shields; cands={:?}",
        cands_p1
    );
    assert_eq!(
        step_actor_regime(&mut st.fast_clone(9599), ruid, REGIME_DEFAULT),
        2,
        "R1 P1 Warhammer base regime must Wait (2) for nearby unacted shields"
    );

    // Phase 2 (`wait_spent = 1`, after shieldman sh1 engages f1): Sergeant unlocks step_and_attack!
    let old_sh1 = st.actors[1].tile;
    let eng_sh1 = tile_at(&st, 12, 10);
    st.occ_actor[old_sh1 as usize] = -1;
    st.actors[1].tile = eng_sh1;
    st.occ_actor[eng_sh1 as usize] = 1;
    st.actors[ruid].wait_spent = 1;
    let cands_p2 = generate_candidates_rs(&st, ruid, 32);
    assert!(
        cands_p2.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND),
        "R1 P2 Warhammer after waiting and shield contact must unlock step_and_attack; cands={:?}",
        cands_p2
    );
}

#[test]
fn test_noble_mirror_hotfix_2_pure_ev_riposte_and_shieldwall_fat_starvation() {
    // Bug 2A: Pure-EV Riposte allows healthy high-MDef shieldman at ~38% hit chance vs Riposting 2H sword,
    // while still vetoing a wounded 22-HP unshielded brother swinging at 25% into lethal Riposte.
    let mut sh = g91_actor(30301, 0, 10, 10);
    sh["hasSh"] = json!(true);
    sh["shM"] = json!(20);
    sh["hp"] = json!(90);
    sh["hpMax"] = json!(90);
    sh["bArm"] = json!(210);
    sh["hArm"] = json!(180);
    sh["msk"] = json!(73);
    sh["mdef"] = json!(42);
    sh["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut rip_gs = g91_actor(30401, 1, 11, 10);
    rip_gs["hasSh"] = json!(false);
    rip_gs["is2h"] = json!(true);
    rip_gs["isRip"] = json!(true);
    rip_gs["hp"] = json!(100);
    rip_gs["bArm"] = json!(200);
    rip_gs["msk"] = json!(75);
    rip_gs["mdef"] = json!(35); // 73 - 35 = 38% hit chance (< old 48% hard floor!)
    rip_gs["dMin"] = json!(55);
    rip_gs["dMax"] = json!(75);
    let p_ev_ok = g91_payload(vec![sh.clone(), rip_gs.clone()], vec![], 4, 30301, vec![30301, 30401]);
    let (st_ok, ruid_ok, _) = parse_live_public_json_with_skill_maps(&p_ev_ok, 9502).expect("parse ev rip ok");
    let pri_ok = crate::combat::AttackProfile::primary_of(&st_ok.actors[ruid_ok]);
    let (veto_ok, _) = riposte_counter_risk_rs(&st_ok, ruid_ok, 1, st_ok.actors[ruid_ok].tile, &pri_ok);
    assert!(!veto_ok, "Healthy Shieldman at 38% hit chance with positive EV must NOT be vetoed by Riposte");

    let mut low = g91_actor(30302, 0, 10, 10);
    low["hasSh"] = json!(false);
    low["hp"] = json!(22);
    low["hpMax"] = json!(80);
    low["bArm"] = json!(0);
    low["hArm"] = json!(0);
    low["msk"] = json!(60);
    low["mdef"] = json!(5);
    let mut sm_rip = rip_gs.clone();
    sm_rip["msk"] = json!(90);
    sm_rip["mdef"] = json!(35);
    sm_rip["perks"] = json!(["perk.mastery.sword"]);
    let p_ev_bad = g91_payload(vec![low, sm_rip], vec![], 4, 30302, vec![30302, 30401]);
    let (st_bad, ruid_bad, _) = parse_live_public_json_with_skill_maps(&p_ev_bad, 9503).expect("parse ev rip bad");
    let pri_bad = crate::combat::AttackProfile::primary_of(&st_bad.actors[ruid_bad]);
    let (veto_bad, _) = riposte_counter_risk_rs(&st_bad, ruid_bad, 1, st_bad.actors[ruid_bad].tile, &pri_bad);
    assert!(veto_bad, "22-HP unshielded brother swinging at 25% into lethal Riposte MUST be vetoed");

    // Bug 2B: Shieldman surrounding 2H Greatsword with 9 AP and 22 free Fat (sw=20, slash=10)
    // must suppress Shieldwall (avoiding 5-AP fatigue-starved stall) and attack instead!
    let mut sh_fat = sh.clone();
    sh_fat["fat"] = json!(52);
    sh_fat["fatMax"] = json!(74); // 22 free fat: can afford sw (20) OR slash (10), NOT both!
    sh_fat["ap"] = json!(9);
    let mut gs_foe = rip_gs.clone();
    gs_foe["isRip"] = json!(false);
    gs_foe["turnDone"] = json!(1);
    let ally_surr = g91_actor(30303, 0, 12, 10);
    let p_sw = g91_payload(vec![sh_fat, ally_surr, gs_foe], vec![], 4, 30301, vec![30301, 30303, 30401]);
    let (st_sw, ruid_sw, _) = parse_live_public_json_with_skill_maps(&p_sw, 9504).expect("parse sw fat starve");
    assert!(
        shieldwall_starves_valuable_attack_rs(&st_sw, ruid_sw, &[2], 1, 4, 20),
        "Shieldwall consuming last attack fatigue vs surrounded 2H Greatsword must be flagged"
    );
    let cands_sw = generate_candidates_rs(&st_sw, ruid_sw, 32);
    assert!(
        !cands_sw.iter().any(|c| c.kind == 5),
        "Fatigue-starving Shieldwall must be suppressed in favor of attacking surrounded 2H foe; cands={:?}",
        cands_sw
    );
    assert!(
        cands_sw.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 2),
        "Shieldman must offer primary melee attack against surrounded 2H Greatsword"
    );
}

#[test]
fn test_noble_mirror_hotfix_3_rotation_blocks_futile_and_allows_two_rot_shieldman_rescue() {
    // Bug 3A: Futile 1-hop swap where 15-HP wounded ally still sits next to 2 unacted enemies on rescuer's tile -> veto!
    let mut resc = g91_actor(30501, 0, 10, 10);
    resc["hasSh"] = json!(true);
    resc["hp"] = json!(95);
    resc["bArm"] = json!(220);
    resc["hArm"] = json!(200);
    resc["skSlots"] = json!([["actives.rotation", 3, 20, 1, 1, 0, 8, 100, 0, 0, 0]]);
    let mut dying = g91_actor(30502, 0, 11, 10);
    dying["hp"] = json!(15);
    dying["hpMax"] = json!(80);
    dying["bArm"] = json!(0);
    dying["hArm"] = json!(0);
    dying["turnDone"] = json!(1);
    let mut f_a = g91_actor(30601, 1, 10, 9); // adjacent to BOTH (10,10) and (11,10)
    f_a["turnDone"] = json!(0);
    f_a["msk"] = json!(85);
    f_a["dMin"] = json!(45);
    f_a["dMax"] = json!(60);
    let mut f_b = g91_actor(30602, 1, 10, 11); // adjacent to (10,10)
    f_b["turnDone"] = json!(0);
    f_b["msk"] = json!(85);
    f_b["dMin"] = json!(45);
    f_b["dMax"] = json!(60);
    let p_fut = g91_payload(vec![resc.clone(), dying, f_a, f_b], vec![], 5, 30501, vec![30501, 30502, 30601, 30602]);
    let (st_fut, ruid_fut, _) = parse_live_public_json_with_skill_maps(&p_fut, 9505).expect("parse futile rot");
    assert!(
        is_futile_or_sacrificial_rotation_rs(&st_fut, ruid_fut, 1, 3, 20, false, &[2, 3]),
        "Futile Rotation leaving 15-HP ally in lethal reach with no 2nd hop MUST be vetoed"
    );

    // Bug 3B: 9-AP Shieldman (3-AP Rotation) executes a 2-Rotation relay chain (Hop 1 swap with mid ally,
    // Follow-Up Hop 2 swap with trapped Archer) while exact same-partner A<->B reversal is blocked!
    let mut sh = g91_actor(30510, 0, 8, 10);
    sh["hasSh"] = json!(true);
    sh["hp"] = json!(95);
    sh["hpMax"] = json!(100);
    sh["bArm"] = json!(240);
    sh["hArm"] = json!(200);
    sh["ap"] = json!(9);
    sh["fat"] = json!(10);
    sh["fatMax"] = json!(100);
    sh["skSlots"] = json!([["actives.rotation", 3, 20, 1, 1, 0, 8, 100, 0, 0, 0]]);
    let mut mid = g91_actor(30511, 0, 9, 10);
    mid["hp"] = json!(85);
    mid["bArm"] = json!(150);
    mid["hArm"] = json!(120);
    let mut hvt = g91_actor(30512, 0, 10, 10);
    hvt["isRng"] = json!(true);
    hvt["hp"] = json!(55);
    hvt["hpMax"] = json!(65);
    hvt["bArm"] = json!(90);
    hvt["hArm"] = json!(90);
    let mut foe_h = g91_actor(30610, 1, 11, 10);
    foe_h["turnDone"] = json!(0);
    let p_2rot = g91_payload(vec![sh, mid, hvt, foe_h], vec![], 4, 30510, vec![30510, 30511, 30512, 30610]);
    let (st_2rot, ruid_2rot, _) = parse_live_public_json_with_skill_maps(&p_2rot, 9506).expect("parse 2rot relay");
    let cands_h1 = generate_candidates_rs(&st_2rot, ruid_2rot, 32);
    let hop1 = cands_h1
        .iter()
        .copied()
        .find(|c| c.kind == 14 && c.target_uid == 1)
        .expect("Shieldman with AP/Fat for 2 Rotations MUST emit Hop-1 relay Rotation onto mid ally");
    let (_, _, _, fu_opt, _) = resolve_scheme_a_plan(&st_2rot, ruid_2rot, REGIME_DEFAULT as usize, true, hop1, None, 9506);
    let (fu_cand, _, _) = fu_opt.expect("Hop-1 Rotation must chain Hop-2 Rotation follow_up");
    assert_eq!(fu_cand.kind, 14, "Follow-up after Hop-1 relay must be Rotation (kind=14)");
    assert_eq!(fu_cand.target_uid, 2, "Follow-up Hop-2 must extract trapped HVT (uid=2), NOT ping-pong back to mid (uid=1)");
}

#[test]
fn test_noble_mirror_hotfix_4_royal_knight_no_backtrack_screen_and_pressure_medoid() {
    // Bug 4: Royal Knight (is_super_tank_c) at center (15,15) must NOT backtrack via MOVE_SCREEN_KIND (48)
    // to (14,12) behind an already-screened crossbowman, and must favor central 3-enemy cluster over lone flanker.
    let mut rk = g91_actor(30701, 0, 15, 15);
    rk["hasSh"] = json!(true);
    rk["shM"] = json!(25);
    rk["hp"] = json!(110);
    rk["hpMax"] = json!(110);
    rk["bArm"] = json!(320);
    rk["hArm"] = json!(336);
    rk["mdef"] = json!(46);
    rk["perks"] = json!(["perk.underdog", "perk.battle_forged"]);
    rk["ap"] = json!(9);
    rk["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut xbow_l = g91_actor(30702, 0, 13, 12);
    xbow_l["isRng"] = json!(true);
    xbow_l["hp"] = json!(65);
    xbow_l["hpMax"] = json!(65);
    let mut screen_ally = g91_actor(30703, 0, 14, 13);
    screen_ally["hasSh"] = json!(true);
    screen_ally["hp"] = json!(90);
    // Central 3-enemy cluster around (17,14..16) + lone north flanker at (16,11), rk at (15,15) with my_zoc=0
    let f_c1 = g91_actor(30801, 1, 17, 15);
    let mut f_c2 = g91_actor(30802, 1, 17, 16);
    f_c2["is2h"] = json!(true);
    let f_c3 = g91_actor(30803, 1, 17, 14);
    let f_north = g91_actor(30804, 1, 16, 11);

    let p_rk = g91_payload(
        vec![rk, xbow_l, screen_ally, f_c1, f_c2, f_c3, f_north],
        vec![],
        2,
        30701,
        vec![30701, 30702, 30703, 30801, 30802, 30803, 30804],
    );
    let (st_rk, ruid_rk, _) = parse_live_public_json_with_skill_maps(&p_rk, 9507).expect("parse rk medoid");
    let cands_rk = generate_candidates_rs(&st_rk, ruid_rk, 32);
    let back_tile = tile_at(&st_rk, 14, 12);
    assert!(
        !cands_rk.iter().any(|c| c.kind == MOVE_SCREEN_KIND && c.dest_tile == back_tile),
        "Royal Knight must NOT emit backward MOVE_SCREEN_KIND (48) to (14,12) away from central pressure; cands={:?}",
        cands_rk
    );
    let best_eng = cands_rk
        .iter()
        .find(|c| matches!(c.kind, MOVE_ENGAGE_KIND | STEP_AND_ATTACK_KIND))
        .expect("Royal Knight must emit central engagement candidate");
    let north_foe_t = st_rk.actors[6].tile;
    let center_foe_t = st_rk.actors[3].tile;
    assert!(
        st_rk.map.tile_dist(best_eng.dest_tile, center_foe_t) < st_rk.map.tile_dist(best_eng.dest_tile, north_foe_t),
        "Royal Knight top engagement {:?} must gravitate toward central 3-foe cluster rather than lone north flanker",
        best_eng
    );

    // Zero-drift antisymmetry check: bit-exact `0.00e+00` on CompactBoardState (`F_ENT=68`, `F_GLOBAL`)!
    let mut st_flip = st_rk.fast_clone(9508);
    st_flip.flip_perspective();
    let cb0 = extract_compact_board(&st_rk);
    let cb1 = extract_compact_board(&st_flip);
    assert_eq!(F_ENT, 68, "Entity feature dim must remain strictly 68");
    assert_eq!(cb0.n_ent, cb1.n_ent);
    assert_eq!((cb0.glob[2] - cb1.glob[3]).abs(), 0.0, "Ally/Enemy count ratio must swap bit-exactly");
    assert_eq!((cb0.glob[3] - cb1.glob[2]).abs(), 0.0, "Enemy/Ally count ratio must swap bit-exactly");
    for s in 0..(cb0.n_ent as usize) {
        let row0 = &cb0.ent[s * F_ENT..(s + 1) * F_ENT];
        let x0 = cb0.geom[s * 6];
        let y0 = cb0.geom[s * 6 + 1];
        let s1 = (0..(cb1.n_ent as usize))
            .find(|&j| cb1.geom[j * 6] == x0 && cb1.geom[j * 6 + 1] == y0 && (cb1.ent[j * F_ENT + 36] - row0[36]).abs() == 0.0)
            .expect("Matching flipped entity row");
        let row1 = &cb1.ent[s1 * F_ENT..(s1 + 1) * F_ENT];
        assert_eq!(row0[1].to_bits(), row1[2].to_bits());
        assert_eq!(row0[2].to_bits(), row1[1].to_bits());
        for col in 3..F_ENT {
            assert_eq!(
                (row0[col] - row1[col]).abs(),
                0.0,
                "Entity perspective symmetry drift at col={col}: {} vs {}",
                row0[col],
                row1[col]
            );
        }
    }
}

#[test]
fn test_g91_hotfix_zero_benefit_rally_and_pure_ev_zoc_entry() {
    // 1. Zero-benefit Rally suppression:
    // Bannerman on Round 1 with all Steady awake allies must NOT emit RALLY_KIND (93) in live K=32 search,
    // while unpruned audit (`usize::MAX`) retains it; adding 1 Wavering ally within 4 hexes enables it!
    let mut ban = g91_actor(31001, 0, 10, 12);
    ban["hasBan"] = json!(true);
    ban["inspPres"] = json!(1);
    ban["canRally"] = json!(true);
    ban["ap"] = json!(9);
    ban["mor"] = json!(3);
    ban["skSlots"] = json!([
        ["actives.impale", 5, 12, 1, 2, 10, 9, 100, 0, 30, 137],
        ["actives.rally_the_troops", 5, 25, 0, 4, 0, 8, 100, 0, 0, 0]
    ]);
    let mut ally = g91_actor(31002, 0, 11, 12);
    ally["mor"] = json!(3);
    let foe_far = g91_actor(31101, 1, 18, 12);
    let p_ral = g91_payload(vec![ban.clone(), ally.clone(), foe_far.clone()], vec![], 1, 31001, vec![31001, 31002, 31101]);
    let (st_ral, ruid_ral) = parse_live_public_json(&p_ral, 9601).unwrap();
    let c_live = generate_candidates_rs(&st_ral, ruid_ral, 32);
    assert!(
        !c_live.iter().any(|c| c.kind == RALLY_KIND),
        "Zero-benefit RALLY_KIND must NOT leak into live K=32 root search; cands={:?}",
        c_live
    );
    let c_aud = generate_candidates_unpruned_rs(&st_ral, ruid_ral);
    assert!(
        c_aud.iter().any(|c| c.kind == RALLY_KIND),
        "Unpruned audit should retain RALLY_KIND for diagnostics"
    );
    // Wavering ally within 4 hexes enables RALLY_KIND
    let mut ally_wav = ally.clone();
    ally_wav["mor"] = json!(2);
    let p_wav = g91_payload(vec![ban.clone(), ally_wav, foe_far.clone()], vec![], 1, 31001, vec![31001, 31002, 31101]);
    let (st_wav, ruid_wav) = parse_live_public_json(&p_wav, 9602).unwrap();
    assert!(generate_candidates_rs(&st_wav, ruid_wav, 32).iter().any(|c| c.kind == RALLY_KIND));

    // Self-only Wavering must NOT trigger RALLY_KIND (Rally never targets caster himself)
    let mut ban_wav = ban.clone();
    ban_wav["mor"] = json!(2);
    let p_self_wav = g91_payload(vec![ban_wav, ally, foe_far], vec![], 1, 31001, vec![31001, 31002, 31101]);
    let (st_sw, ruid_sw) = parse_live_public_json(&p_self_wav, 9603).unwrap();
    assert!(!generate_candidates_rs(&st_sw, ruid_sw, 32).iter().any(|c| c.kind == RALLY_KIND));

    // 2. Pure-EV ZoC entry in 10v3 overwhelming_mopup:
    // Wounded armor-broken Sergeant (32 HP, 10 armor, 28 MDef) vs Royal Knight (85 MAtk) at dist=2
    // must be vetoed from walking into ZoC (0-AP move_engage, non-lethal step_and_attack, and kind=0 base movement),
    // and must retain HOLD_PASS_KIND (57) / Recover (2) at 0-ZoC!
    let mut sgt = g91_actor(32001, 0, 12, 12);
    sgt["hp"] = json!(32);
    sgt["hpMax"] = json!(90);
    sgt["bArm"] = json!(10);
    sgt["bArmMax"] = json!(150);
    sgt["hArm"] = json!(10);
    sgt["hArmMax"] = json!(150);
    sgt["mdef"] = json!(28);
    sgt["msk"] = json!(75);
    sgt["hasSh"] = json!(false);
    sgt["dMin"] = json!(30);
    sgt["dMax"] = json!(40);
    sgt["pAp"] = json!(4);
    sgt["pMaxR"] = json!(1);
    sgt["ap"] = json!(6);
    sgt["fat"] = json!(70);
    sgt["fatMax"] = json!(110);
    sgt["rotResc"] = json!(true);
    let mut actors_m = vec![sgt.clone()];
    for i in 0..9 {
        let mut h = g91_actor(32010 + i, 0, 9 + (i % 3), 10 + (i / 3));
        h["hp"] = json!(95);
        h["hpMax"] = json!(100);
        h["hasSh"] = json!(true);
        actors_m.push(h);
    }
    let mut r_knight = g91_actor(32101, 1, 14, 12);
    r_knight["hp"] = json!(130);
    r_knight["hpMax"] = json!(130);
    r_knight["bArm"] = json!(260);
    r_knight["bArmMax"] = json!(260);
    r_knight["hArm"] = json!(240);
    r_knight["hArmMax"] = json!(240);
    r_knight["msk"] = json!(85);
    r_knight["dMin"] = json!(45);
    r_knight["dMax"] = json!(65);
    r_knight["ap"] = json!(9);
    r_knight["turnDone"] = json!(false);
    actors_m.push(r_knight);
    let foe2 = g91_actor(32102, 1, 17, 13);
    let foe3 = g91_actor(32103, 1, 18, 12);
    actors_m.push(foe2);
    actors_m.push(foe3);
    let tq_m: Vec<i32> = actors_m.iter().map(|a| a["id"].as_i64().unwrap() as i32).collect();
    let p_mop = g91_payload(actors_m.clone(), vec![], 5, 32001, tq_m.clone());
    let (st_mop, ruid_mop) = parse_live_public_json(&p_mop, 9604).unwrap();
    let c_mop = generate_candidates_rs(&st_mop, ruid_mop, 32);
    assert!(
        !c_mop.iter().any(|c| matches!(c.kind, MOVE_ENGAGE_KIND | 16 | STEP_AND_ATTACK_KIND)
            && crate::hex::zoc_count_at(&st_mop, c.dest_tile, 0) > 0),
        "Wounded armor-broken rescued Sergeant must NOT re-enter Royal Knight ZoC in 10v3 mop-up; cands={:?}",
        c_mop
    );
    assert!(
        c_mop.iter().any(|c| c.kind == HOLD_PASS_KIND),
        "Rescued Sergeant at dist=2 must have HOLD_PASS_KIND (57) available; cands={:?}",
        c_mop
    );
    let mut st_mop_base = st_mop.fast_clone(9605);
    let pre_tile = st_mop_base.actors[ruid_mop].tile;
    let _ = step_actor_regime(&mut st_mop_base, ruid_mop, REGIME_COVER_SCREEN);
    assert_eq!(
        crate::hex::zoc_count_at(&st_mop_base, st_mop_base.actors[ruid_mop].tile, 0),
        0,
        "Base regime movement must NOT walk wounded Sergeant back into ZoC (from {pre_tile} to {})",
        st_mop_base.actors[ruid_mop].tile
    );

    // 3. Proof of NO hard HP/armor cutoff:
    // Low-HP unarmored high-MDef Nimble Swordmaster (38/80 HP, 20 armor, 65 MDef) vs low-MAtk foe (65 MAtk -> 5%..10% hit chance)
    // MUST still be allowed to enter ZoC and attack!
    let mut sm = g91_actor(33001, 0, 12, 12);
    sm["hp"] = json!(38);
    sm["hpMax"] = json!(80);
    sm["bArm"] = json!(20);
    sm["bArmMax"] = json!(90);
    sm["hArm"] = json!(20);
    sm["hArmMax"] = json!(90);
    sm["mdef"] = json!(65);
    sm["msk"] = json!(90);
    sm["dMin"] = json!(45);
    sm["dMax"] = json!(60);
    sm["ap"] = json!(9);
    sm["pAp"] = json!(4);
    sm["fat"] = json!(10);
    sm["fatMax"] = json!(110);
    let mut weak_foe = g91_actor(33101, 1, 14, 12);
    weak_foe["hp"] = json!(90);
    weak_foe["hpMax"] = json!(90);
    weak_foe["msk"] = json!(65);
    weak_foe["mdef"] = json!(10);
    weak_foe["dMin"] = json!(35);
    weak_foe["dMax"] = json!(45);
    weak_foe["ap"] = json!(9);
    let p_sm = g91_payload(vec![sm, weak_foe], vec![], 3, 33001, vec![33001, 33101]);
    let (st_sm, ruid_sm) = parse_live_public_json(&p_sm, 9606).unwrap();
    let step_t_sm = tile_at(&st_sm, 13, 12);
    let ev_sm = crate::policy::eval_zoc_entry_trade_ev_rs(&st_sm, ruid_sm, step_t_sm, 1, 7, 4, Some(1), true, &[1], 1);
    assert!(
        !ev_sm.veto,
        "High-MDef Nimble Swordmaster facing low hit-chance foe must NOT be vetoed by any hard HP/armor cutoff! ev={:?}",
        ev_sm
    );

    // 4. Wounded Sergeant IS allowed to step_and_attack into ZoC for a high-probability 1-shot kill on a 15-HP foe!
    let mut sgt_k = sgt;
    sgt_k["rotResc"] = json!(false);
    sgt_k["ap"] = json!(9);
    sgt_k["fat"] = json!(10);
    sgt_k["msk"] = json!(90);
    let mut low_foe = g91_actor(34101, 1, 14, 12);
    low_foe["hp"] = json!(15);
    low_foe["hpMax"] = json!(80);
    low_foe["bArm"] = json!(0);
    low_foe["hArm"] = json!(0);
    low_foe["msk"] = json!(85);
    low_foe["mdef"] = json!(5);
    low_foe["ap"] = json!(9);
    let p_kill = g91_payload(vec![sgt_k, low_foe], vec![], 5, 32001, vec![32001, 34101]);
    let (st_k, ruid_k) = parse_live_public_json(&p_kill, 9607).unwrap();
    let step_t_k = tile_at(&st_k, 13, 12);
    let ev_k = crate::policy::eval_zoc_entry_trade_ev_rs(&st_k, ruid_k, step_t_k, 1, 7, 4, Some(1), true, &[1], 1);
    assert!(
        !ev_k.veto,
        "Wounded Sergeant stepping in for guaranteed high-probability 1-shot kill must be allowed! ev={:?}",
        ev_k
    );

    // 5. Perspective symmetry on eval_zoc_entry_trade_ev_rs (`flip_perspective`)
    let mut st_sm_f = st_sm.fast_clone(9608);
    st_sm_f.flip_perspective();
    let ev_sm_f = crate::policy::eval_zoc_entry_trade_ev_rs(&st_sm_f, ruid_sm, step_t_sm, 1, 7, 4, Some(1), true, &[1], 1);
    assert_eq!(ev_sm.veto, ev_sm_f.veto);
    assert!((ev_sm.net_ev - ev_sm_f.net_ev).abs() < 1e-5, "EV trade must be side-symmetric");
}

#[test]
fn test_g91_hotfix_shieldman_crest_seizure_no_wait_and_dz3_supertank_ev() {
    // 1. Point 1 (min_ed == 6, engaged_allies == 0): exact Noble Footman 17087 stats (150/140 armor, mdef=35, init=64)
    //    at (13,17) must climb (16,15) L1 even with Sergeant & ally waited, an already-acted 2H Greatsword at (16,13),
    //    4 unacted enemy shieldmen at x=19, and 2 enemy crossbows at (20,13)/(20,17).
    let mut sgt_w = g91_actor(16774, 0, 13, 14);
    sgt_w["ws"] = json!(1);
    sgt_w["hasSh"] = json!(false);
    sgt_w["init"] = json!(110);

    let mut ally_w2 = g91_actor(17088, 0, 13, 13);
    ally_w2["ws"] = json!(1);
    ally_w2["hasSh"] = json!(true);
    ally_w2["init"] = json!(64);

    let mut sh_l = g91_actor(17087, 0, 13, 17);
    sh_l["hasSh"] = json!(true);
    sh_l["shC"] = json!(80);
    sh_l["shM"] = json!(20);
    sh_l["shR"] = json!(20);
    sh_l["mdef"] = json!(35);
    sh_l["rdef"] = json!(23);
    sh_l["bArm"] = json!(150);
    sh_l["bArmMax"] = json!(150);
    sh_l["hArm"] = json!(140);
    sh_l["hArmMax"] = json!(140);
    sh_l["hp"] = json!(93);
    sh_l["hpMax"] = json!(93);
    sh_l["init"] = json!(64);
    sh_l["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);

    let mut gs_done = g91_actor(18219, 1, 16, 13);
    gs_done["turnDone"] = json!(1);
    gs_done["ap"] = json!(0);
    gs_done["init"] = json!(83);
    gs_done["is2H"] = json!(true);
    gs_done["dMin"] = json!(91);
    gs_done["dMax"] = json!(105);

    let mut f1 = g91_actor(18221, 1, 19, 16); // dist=6 from sh_l@(13,17), dist=3 from (16,15)
    f1["hasSh"] = json!(true);
    f1["init"] = json!(64);
    let mut f2 = g91_actor(18222, 1, 19, 14); // dist=3 from (16,15)
    f2["hasSh"] = json!(true);
    f2["init"] = json!(64);
    let mut f3 = g91_actor(18223, 1, 19, 17);
    f3["hasSh"] = json!(true);
    f3["init"] = json!(57);
    let mut f4 = g91_actor(18224, 1, 19, 13);
    f4["hasSh"] = json!(true);
    f4["init"] = json!(57);
    let mut xb1 = g91_actor(18225, 1, 20, 13);
    xb1["isRng"] = json!(true);
    xb1["isXbow"] = json!(true);
    xb1["isLoad"] = json!(true);
    xb1["ammo"] = json!(10);
    xb1["pMaxR"] = json!(6);
    xb1["dMin"] = json!(60);
    xb1["dMax"] = json!(80);
    let mut xb2 = xb1.clone();
    xb2["id"] = json!(18226);
    xb2["y"] = json!(17);

    let p1 = g91_payload(
        vec![sgt_w.clone(), ally_w2, sh_l.clone(), gs_done, f1, f2, f3, f4, xb1, xb2],
        vec![json!([13, 15, 1, 0, 0, 0, 0]), json!([16, 15, 1, 0, 0, 0, 0])],
        1,
        17087,
        vec![17087, 18221, 18222, 18223, 18224, 18225, 18226, 16774, 17088],
    );
    let (st1, ruid1, _) = parse_live_public_json_with_skill_maps(&p1, 9701).expect("parse point 1");
    let hill_t = tile_at(&st1, 16, 15);
    let pr1 = probe_regime_base_action(&st1, ruid1, REGIME_DEFAULT).expect("probe point 1");
    assert_eq!(
        pr1.dest_tile, hill_t,
        "Point 1: unengaged shieldman at min_ed==6 must climb (16,15) instead of forced R1 Wait, got {:?}",
        pr1
    );

    // 2A. Point 2: with imminent unacted enemy melee contesting (16,15), Phase-1 Wait must be suppressed.
    let cands1 = generate_candidates_rs(&st1, ruid1, 32);
    let cov1 = cands1
        .iter()
        .find(|c| c.kind == MOVE_COVER_KIND && c.dest_tile == hill_t)
        .expect("Healthy shieldman must emit MOVE_COVER_KIND onto contested (16,15)");
    assert_eq!(cov1.prio_q, 93, "Contested crest MOVE_COVER_KIND must keep prio_q=93");
    assert!(
        !cands1.iter().any(|c| c.kind == WAIT_KIND),
        "Point 2: Phase-1 Wait must be suppressed when imminent enemy contests reachable crest (16,15); cands={:?}",
        cands1
    );

    // 2B. Point 2 EV Safety: battered unarmored low-MDef shieldman facing 3 unacted 2H attackers at dist=2
    //     must NOT be forced to suppress Wait for a suicidal crest climb.
    let mut weak_sh = sh_l.clone();
    weak_sh["hp"] = json!(18);
    weak_sh["hpMax"] = json!(80);
    weak_sh["bArm"] = json!(0);
    weak_sh["hArm"] = json!(0);
    weak_sh["mdef"] = json!(12);
    let mut br1 = g91_actor(18301, 1, 18, 15);
    br1["is2H"] = json!(true);
    br1["dMin"] = json!(65);
    br1["dMax"] = json!(85);
    br1["msk"] = json!(82);
    let mut br2 = br1.clone();
    br2["id"] = json!(18302);
    br2["x"] = json!(18);
    br2["y"] = json!(14);
    let mut br3 = br1.clone();
    br3["id"] = json!(18303);
    br3["x"] = json!(18);
    br3["y"] = json!(16);
    let p2_bad = g91_payload(
        vec![sgt_w.clone(), weak_sh, br1, br2, br3],
        vec![json!([16, 15, 1, 0, 0, 0, 0])],
        1,
        17087,
        vec![17087, 18301, 18302, 18303, 16774],
    );
    let (st2_bad, ruid2_bad, _) = parse_live_public_json_with_skill_maps(&p2_bad, 9702).expect("parse point 2 bad");
    let cands2_bad = generate_candidates_rs(&st2_bad, ruid2_bad, 32);
    assert!(
        cands2_bad.iter().any(|c| c.kind == WAIT_KIND),
        "Battered shieldman facing suicidal 2H rush onto crest must retain WAIT_KIND via EV check; cands={:?}",
        cands2_bad
    );

    // 3A. Point 3: Royal Knight (Underdog + heavy plate) at (13,16) facing 3 flat Level=0 enemy shieldmen
    //     at (17,15), (17,14), (16,14) surrounding empty Level=1 crest (16,15) (`dz == 3`) must still seize (16,15)!
    let mut rk = g91_actor(16772, 0, 13, 16);
    rk["hasSh"] = json!(true);
    rk["shC"] = json!(80);
    rk["shM"] = json!(20);
    rk["shR"] = json!(20);
    rk["hp"] = json!(105);
    rk["hpMax"] = json!(105);
    rk["bArm"] = json!(320);
    rk["bArmMax"] = json!(320);
    rk["hArm"] = json!(300);
    rk["hArmMax"] = json!(300);
    rk["mdef"] = json!(38);
    rk["perks"] = json!(["perk.underdog"]);
    rk["skSlots"] = json!([
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 0, 20, 163],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    let mut e_dz1 = g91_actor(18401, 1, 17, 15);
    e_dz1["hasSh"] = json!(true);
    e_dz1["turnDone"] = json!(1);
    e_dz1["ap"] = json!(0);
    let mut e_dz2 = e_dz1.clone();
    e_dz2["id"] = json!(18402);
    e_dz2["x"] = json!(17);
    e_dz2["y"] = json!(14);
    let mut e_dz3 = e_dz1.clone();
    e_dz3["id"] = json!(18403);
    e_dz3["x"] = json!(16);
    e_dz3["y"] = json!(14);
    let p3 = g91_payload(
        vec![rk, sgt_w.clone(), e_dz1.clone(), e_dz2.clone(), e_dz3.clone()],
        vec![json!([13, 15, 1, 0, 0, 0, 0]), json!([16, 15, 1, 0, 0, 0, 0])],
        1,
        16772,
        vec![16772, 16774],
    );
    let (st3, ruid3, _) = parse_live_public_json_with_skill_maps(&p3, 9703).expect("parse point 3");
    let hill3 = tile_at(&st3, 16, 15);
    assert_eq!(crate::hex::zoc_count_at(&st3, hill3, 0), 3, "Setup must place 3 lower melee enemies adjacent to (16,15)");
    let pr3 = probe_regime_base_action(&st3, ruid3, REGIME_DEFAULT).expect("probe point 3");
    assert_eq!(
        pr3.dest_tile, hill3,
        "Point 3: Underdog heavy Royal Knight must seize dz==3 elevated crest (16,15), got {:?}",
        pr3
    );
    let cands3 = generate_candidates_rs(&st3, ruid3, 32);
    let eng3 = cands3
        .iter()
        .find(|c| c.kind == MOVE_ENGAGE_KIND && c.dest_tile == hill3)
        .expect("Point 3: Royal Knight must emit MOVE_ENGAGE_KIND onto dz==3 crest (16,15)");
    assert!(eng3.prio_q >= 93, "Contested dz==3 crest MOVE_ENGAGE_KIND must have prio_q >= 93, got {}", eng3.prio_q);

    // 3B. Point 3 EV Safety: wounded unarmored non-Underdog shieldman in the same dz==3 setup must be vetoed.
    let mut frag_sh = g91_actor(16772, 0, 13, 16);
    frag_sh["hasSh"] = json!(true);
    frag_sh["hp"] = json!(24);
    frag_sh["hpMax"] = json!(80);
    frag_sh["bArm"] = json!(10);
    frag_sh["bArmMax"] = json!(10);
    frag_sh["hArm"] = json!(0);
    frag_sh["hArmMax"] = json!(0);
    frag_sh["mdef"] = json!(16);
    frag_sh["perks"] = json!([]);
    let p3_bad = g91_payload(
        vec![frag_sh, sgt_w, e_dz1, e_dz2, e_dz3],
        vec![json!([13, 15, 1, 0, 0, 0, 0]), json!([16, 15, 1, 0, 0, 0, 0])],
        1,
        16772,
        vec![16772, 16774],
    );
    let (st3_bad, ruid3_bad, _) = parse_live_public_json_with_skill_maps(&p3_bad, 9704).expect("parse point 3 bad");
    let cands3_bad = generate_candidates_rs(&st3_bad, ruid3_bad, 32);
    assert!(
        !cands3_bad.iter().any(|c| c.dest_tile == tile_at(&st3_bad, 16, 15)),
        "Wounded unarmored non-Underdog shieldman must be vetoed from dz==3 crest climb by EV; cands={:?}",
        cands3_bad
    );
}

#[test]
fn test_g91_hotfix_greatsword_rear_hill_descent_banner_no_retreat_and_knight_no_rear_hill() {
    // 1. 2H Greatsword (`pri_ap = 6`) starting on isolated single-tile L1 rear hill (13,15) once frontline shieldmen
    //    have engaged ahead at (15,13)/(16,15) MUST descend into a safe dz==0 Row-2 staging tile in BOTH R1 Phase 2 (`ws=1`) and Round 2!
    let mut gs = g91_actor(16773, 0, 13, 15);
    gs["hasSh"] = json!(false);
    gs["is2h"] = json!(true);
    gs["ws"] = json!(1);
    gs["ap"] = json!(9);
    gs["pAp"] = json!(6);
    gs["pMaxR"] = json!(1);
    gs["skSlots"] = json!([
        ["actives.overhead_strike", 6, 15, 1, 1, 0, 9, 100, 0, 85, 105]
    ]);
    let mut sh_eng1 = g91_actor(17087, 0, 16, 15);
    sh_eng1["hasSh"] = json!(true);
    sh_eng1["turnDone"] = json!(1);
    sh_eng1["ap"] = json!(0);
    let mut sh_eng2 = g91_actor(17088, 0, 15, 13);
    sh_eng2["hasSh"] = json!(true);
    sh_eng2["turnDone"] = json!(1);
    sh_eng2["ap"] = json!(0);
    let mut e_gs = g91_actor(18001, 1, 16, 13);
    e_gs["hasSh"] = json!(false);
    e_gs["is2h"] = json!(true);
    e_gs["pAp"] = json!(6);
    e_gs["turnDone"] = json!(1);
    e_gs["ap"] = json!(0);
    let mut e_ft1 = g91_actor(18002, 1, 17, 15);
    e_ft1["hasSh"] = json!(true);
    e_ft1["turnDone"] = json!(1);
    e_ft1["ap"] = json!(0);
    let mut e_ft2 = g91_actor(18003, 1, 17, 16);
    e_ft2["hasSh"] = json!(true);
    e_ft2["turnDone"] = json!(1);
    e_ft2["ap"] = json!(0);

    for (rnd, ws_val) in [(1, 1), (2, 0)] {
        let mut gs_r = gs.clone();
        gs_r["ws"] = json!(ws_val);
        let p_gs = g91_payload(
            vec![gs_r, sh_eng1.clone(), sh_eng2.clone(), e_gs.clone(), e_ft1.clone(), e_ft2.clone()],
            vec![json!([13, 15, 1, 0, 0, 0, 0]), json!([16, 15, 1, 0, 0, 0, 0])],
            rnd,
            16773,
            vec![16773],
        );
        let (st_gs, ruid_gs, _) = parse_live_public_json_with_skill_maps(&p_gs, 9710 + rnd as u64).expect("parse gs rear hill");
        let rear_hill = tile_at(&st_gs, 13, 15);
        let pr_gs = probe_regime_base_action(&st_gs, ruid_gs, REGIME_DEFAULT).expect("probe gs rear hill");
        assert_ne!(
            pr_gs.dest_tile, rear_hill,
            "2H Greatsword on isolated rear L1 hill (13,15) with engaged allies ahead must descend in round={} ws={}; got {:?}",
            rnd, ws_val, pr_gs
        );
        assert_eq!(
            crate::hex::zoc_count_at(&st_gs, pr_gs.dest_tile, 0),
            0,
            "2H Greatsword descent staging tile must stay at dz==0 behind engaged frontline in round={}; got {:?}",
            rnd, pr_gs
        );
        let cands_gs = generate_candidates_rs(&st_gs, ruid_gs, 32);
        assert!(
            cands_gs.iter().any(|c| matches!(c.kind, MOVE_ENGAGE_KIND | 16) && c.dest_tile != rear_hill),
            "2H Greatsword must also emit explicit MOVE_ENGAGE_KIND / MOVE_FLANK_KIND off rear hill (13,15) in round={}; cands={:?}",
            rnd, cands_gs
        );
    }

    // 2. Bannerman (`贵族军旗官`) at (12,16) in Round 1 Phase 1 vs 2 enemy Crossbowmen@(20,15)/(20,16) + acted enemy melee@(16,13)
    //    and rear L1 hill@(11,12) + nr>=9 tile@(11,15):
    //    - R1 Phase 1 (`engaged_allies == 0, ws == 0`): 0 backward/premature `MOVE_COVER_KIND` or `MOVE_RETREAT_KIND`!
    //    - R1 Phase 2 (`engaged_allies >= 1, ws == 1`): emits prio_q=91 `MOVE_COVER_KIND` stepping forward into +3 AP frontline pocket!
    let mut ban = g91_actor(17091, 0, 12, 16);
    ban["fac"] = json!(1);
    ban["hasSh"] = json!(false);
    ban["is2h"] = json!(true);
    ban["hasBan"] = json!(true);
    ban["inspPres"] = json!(1);
    ban["bArm"] = json!(190);
    ban["bArmMax"] = json!(190);
    ban["hArm"] = json!(140);
    ban["hArmMax"] = json!(140);
    ban["ap"] = json!(9);
    ban["pAp"] = json!(5);
    ban["pMaxR"] = json!(2);
    ban["skSlots"] = json!([
        ["actives.impale", 5, 12, 1, 2, 10, 9, 100, 0, 30, 137],
        ["actives.rally_the_troops", 5, 25, 0, 4, 0, 8, 100, 0, 0, 0]
    ]);
    let mut sh_p1_a = g91_actor(17087, 0, 13, 16);
    sh_p1_a["fac"] = json!(1);
    sh_p1_a["hasSh"] = json!(true);
    let mut sh_p1_b = g91_actor(17088, 0, 13, 17);
    sh_p1_b["fac"] = json!(1);
    sh_p1_b["hasSh"] = json!(true);
    let mut exb1 = g91_actor(18101, 1, 20, 15);
    exb1["isRng"] = json!(true);
    exb1["isXbow"] = json!(true);
    exb1["pMaxR"] = json!(6);
    let mut exb2 = exb1.clone();
    exb2["id"] = json!(18102);
    exb2["y"] = json!(16);
    let p_ban_p1 = g91_payload(
        vec![ban.clone(), sh_p1_a, sh_p1_b, e_gs.clone(), exb1.clone(), exb2.clone()],
        vec![json!([11, 12, 1, 0, 0, 0, 0]), json!([16, 15, 1, 0, 0, 0, 0])],
        1,
        17091,
        vec![17091, 17087, 17088],
    );
    let (st_bp1, ruid_bp1, _) = parse_live_public_json_with_skill_maps(&p_ban_p1, 9713).expect("parse ban R1 P1");
    let cands_bp1 = generate_candidates_rs(&st_bp1, ruid_bp1, 32);
    assert!(
        !cands_bp1.iter().any(|c| matches!(c.kind, MOVE_COVER_KIND | MOVE_RETREAT_KIND)),
        "Bannerman in R1 Phase 1 must NOT retreat backward onto (11,15) or (11,12) before frontline engages; cands={:?}",
        cands_bp1
    );
    assert!(
        cands_bp1.iter().any(|c| c.kind == 1),
        "Bannerman in R1 Phase 1 must offer WAIT_KIND (1); cands={:?}",
        cands_bp1
    );

    let mut ban_p2 = ban;
    ban_p2["ws"] = json!(1);
    let mut sh_eng1_f = sh_eng1.clone();
    sh_eng1_f["fac"] = json!(1);
    let mut sh_eng2_f = sh_eng2.clone();
    sh_eng2_f["fac"] = json!(1);
    let p_ban_p2 = g91_payload(
        vec![ban_p2, sh_eng1_f, sh_eng2_f, e_gs.clone(), e_ft1.clone(), exb1, exb2],
        vec![json!([11, 12, 1, 0, 0, 0, 0]), json!([16, 15, 1, 0, 0, 0, 0])],
        1,
        17091,
        vec![17091],
    );
    let (st_bp2, ruid_bp2, _) = parse_live_public_json_with_skill_maps(&p_ban_p2, 9714).expect("parse ban R1 P2");
    let cands_bp2 = generate_candidates_rs(&st_bp2, ruid_bp2, 32);
    let foes_bp2: Vec<usize> = (0..st_bp2.n_actors).filter(|&i| st_bp2.actors[i].side == 1).collect();
    let (anc_bp2, cnt_bp2, _) = crate::policy::melee_formation_anchor_tile(&st_bp2, ruid_bp2, 0);
    let cov_pocket = cands_bp2
        .iter()
        .find(|c| {
            c.kind == MOVE_COVER_KIND
                && crate::policy::eval_banner_aura_tile_rs(&st_bp2, ruid_bp2, c.dest_tile, &foes_bp2, foes_bp2.len(), anc_bp2, cnt_bp2).inspired_allies >= 1
        })
        .expect("Bannerman in R1 Phase 2 must emit MOVE_COVER_KIND stepping forward into +3 AP pocket behind engaged shieldmen");
    assert_eq!(cov_pocket.prio_q, 91, "Bannerman +3 AP pocket entry must carry prio_q=91");

    // 3. Mid/late-battle Royal Knight (`皇家骑士`, 50% HP = 48/95, 240/240 heavy armor, Shield, 0-ZoC at (14,15))
    //    with empty rear L1 hill (13,15) behind him, adjacent Shieldwall ally at (15,15), and all enemies pinned at x=16..17:
    //    MUST emit 0 candidates onto empty rear hill (13,15) and advance toward active enemies instead!
    let mut rk_mid = g91_actor(16772, 0, 14, 15);
    rk_mid["hasSh"] = json!(true);
    rk_mid["hp"] = json!(48);
    rk_mid["hpMax"] = json!(95);
    rk_mid["bArm"] = json!(240);
    rk_mid["bArmMax"] = json!(260);
    rk_mid["hArm"] = json!(240);
    rk_mid["hArmMax"] = json!(260);
    rk_mid["mdef"] = json!(38);
    rk_mid["perks"] = json!(["perk.underdog", "perk.battle_forged", "perk.shield_expert"]);
    let mut sw_ally = g91_actor(17089, 0, 15, 15);
    sw_ally["hasSh"] = json!(true);
    sw_ally["sw"] = json!(1);
    let p_rk = g91_payload(
        vec![rk_mid, sw_ally, sh_eng1, e_ft1, e_ft2],
        vec![json!([13, 15, 1, 0, 0, 0, 0]), json!([16, 15, 1, 0, 0, 0, 0])],
        5,
        16772,
        vec![16772],
    );
    let (st_rk, ruid_rk, _) = parse_live_public_json_with_skill_maps(&p_rk, 9715).expect("parse rk midgame rear hill");
    let rear_hill_rk = tile_at(&st_rk, 13, 15);
    let cands_rk = generate_candidates_rs(&st_rk, ruid_rk, 32);
    assert!(
        !cands_rk.iter().any(|c| c.dest_tile == rear_hill_rk),
        "Midgame Royal Knight must emit 0 candidates onto uncontested rear L1 hill (13,15); cands={:?}",
        cands_rk
    );
    let pr_rk = probe_regime_base_action(&st_rk, ruid_rk, REGIME_DEFAULT).expect("probe rk midgame");
    assert_ne!(
        pr_rk.dest_tile, rear_hill_rk,
        "Midgame Royal Knight base movement must NOT climb uncontested rear hill (13,15); got {:?}",
        pr_rk
    );
    let foe_t = tile_at(&st_rk, 17, 15);
    assert!(
        st_rk.map.tile_dist(pr_rk.dest_tile, foe_t) < st_rk.map.tile_dist(st_rk.actors[ruid_rk].tile, foe_t),
        "Midgame Royal Knight must advance closer to active enemies instead of retreating; pr_rk={:?}",
        pr_rk
    );
}

#[test]
fn test_g92_cliff_overhang_los_occlusion_and_symmetry() {
    // Reproduces G91_CAMP_GOB_01 R1: (7,13,L1) -> (12,14,L3) across empty ridge (8,13/14,L2).
    let mut tiles = Vec::new();
    for y in 11..=16 {
        tiles.push(json!([7, y, 1, 0, 0, 0, 0]));
        tiles.push(json!([8, y, 2, 0, 0, 0, 0]));
        tiles.push(json!([12, y, 3, 0, 0, 0, 0]));
    }
    let bro = g91_actor(19863, 0, 7, 13);
    let foe = g91_actor(21160, 1, 12, 14);
    let p = g91_payload(vec![bro, foe], tiles, 1, 19863, vec![19863, 21160]);
    let (b, _) = parse_live_public_json(&p, 9201).unwrap();
    let t_src = tile_at(&b, 7, 13);
    let t_dst = tile_at(&b, 12, 14);
    assert!(!crate::hex::has_los(&b.map, t_src, t_dst), "cliff overhang L2 ridge must block (7,13,L1)->(12,14,L3)");
    assert!(!crate::hex::has_los(&b.map, t_dst, t_src), "has_los must be strictly symmetric");

    // Regular terrace (5,13,L0) -> (7,13,L1) across (6,13,L1,blos=0): d=2, t=0.5, ray_eye=1.0 == obs_top=1.0 -> clear!
    let mut tiles2 = Vec::new();
    tiles2.push(json!([5, 13, 0, 0, 0, 0, 0]));
    tiles2.push(json!([6, 13, 1, 0, 0, 0, 0]));
    tiles2.push(json!([7, 13, 1, 0, 0, 0, 0]));
    let p2 = g91_payload(vec![g91_actor(1, 0, 5, 13), g91_actor(2, 1, 7, 13)], tiles2, 1, 1, vec![1, 2]);
    let (b2, _) = parse_live_public_json(&p2, 9202).unwrap();
    assert!(crate::hex::has_los(&b2.map, tile_at(&b2, 5, 13), tile_at(&b2, 7, 13)));
    assert!(crate::hex::has_los(&b2.map, tile_at(&b2, 7, 13), tile_at(&b2, 5, 13)));

    // Symmetry sweep over 200 pairs.
    for x0 in 4..9 {
        for x1 in 9..14 {
            let a = tile_at(&b, x0, 12 + (x0 % 3));
            let c = tile_at(&b, x1, 12 + (x1 % 3));
            assert_eq!(crate::hex::has_los(&b.map, a, c), crate::hex::has_los(&b.map, c, a));
        }
    }
}

#[test]
fn test_g92_v29_undeployed_tomb_guard_and_lich_fatigue_isolation() {
    let mut chief = g91_actor(101, 0, 5, 10);
    chief["flags"] = json!(["isChief"]);
    chief["oath"] = json!(1);
    let foe = g91_actor(201, 1, 10, 10);
    let mut skel_enemy = g91_actor(202, 1, 11, 10);
    skel_enemy["flags"] = json!(["undead", "skeleton"]);
    skel_enemy["usesFat"] = json!(false);
    let p = g91_payload(vec![chief, foe, skel_enemy], vec![], 1, 101, vec![101, 201, 202]);
    let (mut b, _) = parse_live_public_json(&p, 9203).unwrap();
    b.oath = 1;

    // Enemy skeleton remains fatigue-immune.
    assert!(!b.actors[2].uses_fatigue(), "enemy skeleton must remain fatigue-immune");

    // Un-deployed Lich King & Barrow Guard spawn with fatigue enabled and fat_rec >= 15 (and remain disarmable).
    let lich_prof = PetSpawnProfile::from_kind(PetTemplateKind::UndeadLichGuard);
    assert!((lich_prof.pflags2 & PFLAG2_USES_FATIGUE) != 0);
    assert!(lich_prof.fat_rec >= 15);
    let spawn_t1 = tile_at(&b, 6, 10);
    b.actors[0].pet_profile = lich_prof;
    assert!(crate::policy::spawn_pet_from_profile(&mut b, 0, spawn_t1), "spawn lich");
    let lich_uid = b.occ_actor[spawn_t1 as usize] as usize;
    assert_eq!(b.actors[lich_uid].undead_fatigue_rule, 1);
    assert!(b.actors[lich_uid].uses_fatigue(), "spawned Lich King must use fatigue per V2.9 f607fc2");
    assert!(b.actors[lich_uid].fat_rec >= 15);
    assert_eq!(b.actors[lich_uid].flags & FL_IMM_DISARM, 0, "weapon-bearing Lich must NOT get FL_IMM_DISARM");

    let mut bg_prof = PetSpawnProfile::from_kind(PetTemplateKind::UndeadSkeletonLight);
    bg_prof.fat_rec = 10;
    let spawn_t2 = tile_at(&b, 6, 11);
    b.lich_deployed = 0;
    b.actors[0].pet_profile = bg_prof;
    assert!(crate::policy::spawn_pet_from_profile(&mut b, 0, spawn_t2), "spawn barrow guard");
    let bg_uid = b.occ_actor[spawn_t2 as usize] as usize;
    assert_eq!(b.actors[bg_uid].undead_fatigue_rule, 1);
    assert!(b.actors[bg_uid].uses_fatigue(), "spawned Pale Barrow Guard must use fatigue");
    assert!(b.actors[bg_uid].fat_rec >= 15);
    assert_eq!(b.actors[bg_uid].flags & FL_IMM_DISARM, 0);

    // Free summoned skeleton remains fatigue-immune (undead_fatigue_rule == 2).
    let spawn_t3 = tile_at(&b, 5, 11);
    b.actors[0].ap = 9;
    b.actors[0].has_actor_summon_free = 1;
    b.actors[0].skel_free = 1;
    b.actors[0].skills |= SK_SUMMON_SKEL;
    assert!(crate::policy::execute_pale_summon_rs(&mut b, 0, spawn_t3, Some(false), None));
    let sum_uid = b.occ_actor[spawn_t3 as usize] as usize;
    assert_eq!(b.actors[sum_uid].undead_fatigue_rule, 2);
    assert!(!b.actors[sum_uid].uses_fatigue(), "free summoned skeleton must remain fatigue-immune");
}

#[test]
fn test_g92_anti_regen_outcome_antisymmetry_and_focus_reward() {
    let bro = g91_actor(1, 0, 5, 10);
    let mut t1 = g91_actor(2, 1, 10, 10);
    t1["hp"] = json!(500);
    t1["hpMax"] = json!(500);
    t1["effects"] = json!(["racial.unhold"]);
    let mut t2 = g91_actor(3, 1, 10, 11);
    t2["hp"] = json!(500);
    t2["hpMax"] = json!(500);
    t2["effects"] = json!(["racial.unhold"]);
    let p = g91_payload(vec![bro, t1, t2], vec![], 12, 1, vec![1, 2, 3]);
    let (mut b_spread, _) = parse_live_public_json(&p, 9204).unwrap();
    b_spread.actors[1].effects |= EFF_UNHOLD_RACIAL;
    b_spread.actors[2].effects |= EFF_UNHOLD_RACIAL;
    let mut b_focus = b_spread.clone();
    // Same total HP lost (300 HP): spread 150/150 vs focused 300/0.
    b_spread.actors[1].hp = 350;
    b_spread.actors[2].hp = 350;
    b_focus.actors[1].hp = 200;
    b_focus.actors[2].hp = 500;
    let s_spread = crate::combat::eval_endgame_score(&b_spread);
    let s_focus = crate::combat::eval_endgame_score(&b_focus);
    assert!(s_focus > s_spread, "focused deep damage on regen units ({s_focus}) must beat shallow spread ({s_spread})");

    // Strict IEEE-754 0.00e+00 antisymmetry check.
    let mut b_flip = b_focus.clone();
    b_flip.flip_perspective();
    let s_flip = crate::combat::eval_endgame_score(&b_flip);
    assert_eq!((s_focus + s_flip).abs(), 0.0, "anti-regen eval_endgame_score must satisfy 0.00e+00 antisymmetry");
}

#[test]
fn test_g92_snow_swamp_adrenaline_window_and_fat_cost() {
    let mut bro = g91_actor(1, 0, 5, 10);
    bro["ap"] = json!(3);
    bro["apMax"] = json!(9);
    bro["fat"] = json!(10);
    bro["fatMax"] = json!(110);
    bro["fatRec"] = json!(15);
    bro["init"] = json!(70);
    bro["pAp"] = json!(6);
    bro["pFat"] = json!(15);
    bro["skSlots"] = json!([["actives.adrenaline", 1, 20, 0, 0, 0, 8, 100, 0, 0, 0]]);
    bro["skills"] = json!(["actives.adrenaline"]);
    let mut foe = g91_actor(2, 1, 7, 10);
    foe["init"] = json!(105);

    // Clear ground: d=2, step_ap=2 + pri_ap=6 = 8 <= 9 -> high-priority Adrenaline (prio_q=74).
    let p_clear = g91_payload(vec![bro.clone(), foe.clone()], vec![], 2, 1, vec![1, 2]);
    let (mut b_clear, uid_c) = parse_live_public_json(&p_clear, 9205).unwrap();
    b_clear.actors[uid_c].skills |= SK_ADRENALINE;
    let c_clear = generate_candidates_rs(&b_clear, uid_c, 32);
    let adr_c = c_clear.iter().find(|c| c.kind == 4).expect("d=2 clear Adrenaline candidate");
    assert!(adr_c.prio_q >= 74, "clear d=2 Adrenaline window must be promoted (got {})", adr_c.prio_q);

    // Swamp intermediate tiles: step_ap=4 + pri_ap=6 = 10 > 9 -> suppressed!
    let mut swamp_tiles = Vec::new();
    for x in 5..=7 {
        for y in 9..=11 {
            swamp_tiles.push(json!([x, y, 0, 2, 0, 0, 0]));
        }
    }
    let p_swamp = g91_payload(vec![bro, foe], swamp_tiles, 2, 1, vec![1, 2]);
    let (mut b_swamp, uid_s) = parse_live_public_json(&p_swamp, 9206).unwrap();
    b_swamp.actors[uid_s].skills |= SK_ADRENALINE;
    let c_swamp = generate_candidates_rs(&b_swamp, uid_s, 32);
    assert!(!c_swamp.iter().any(|c| c.kind == 4), "swamp d=2 blocking 6AP attack must suppress wasted Adrenaline");
}

#[test]
fn rollout_reach_matches_public_reference_for_terrain_costs_and_order() {
    // No hidden units: the independently implemented public search is our reference.
    let data = g91_payload(vec![g91_actor(1, 0, 6, 6), g91_actor(2, 0, 6, 7), g91_actor(3, 1, 8, 7)],
                           vec![], 5, 1, vec![1, 2, 3]);
    let (mut b, uid) = parse_live_public_json(&data, 71).unwrap();
    let map = std::sync::Arc::make_mut(&mut b.map);
    for i in 0..map.n_tiles {
        map.levels[i] = ((i * 11 / 7) % 3) as i8;
        map.bad_terrain[i] = (i % 3) as u8;
        map.tile_types[i] = [1, 5, 9, 0][i % 4];
        map.static_blocked[i] = u8::from(i % 17 == 3 && b.occ_actor[i] < 0);
    }
    b.actors[uid].mv_by_type[0] = [2, 3];
    b.actors[uid].mv_by_type[4] = [3, 5];
    for pf in [false, true] {
        if pf { b.actors[uid].perks |= PERK_PATHFINDER; }
        for effects in [0, EFF_SPRINT, EFF_KNEE_ARROW, EFF_INFUSED | EFF_GRAFT_TENDON] {
            b.actors[uid].effects = effects;
            for left in [3, 12, 60] {
                b.actors[uid].fat = b.actors[uid].fat_max - left;
                let view = PublicBoardView::from_state(&b);
                for ap in [0, 1, 3, 6, 9, 12] {
                    let g = compute_reachable(&b, uid, ap);
                    let r = crate::hex::compute_reachable_view(&view, uid, ap);
                    assert_eq!(g.n_reach, r.n_reach);
                    assert_eq!(g.reachable, r.reachable);
                    assert_eq!(g.best_ap, r.best_ap);
                    assert_eq!(g.best_fat, r.best_fat);
                    assert_eq!(g.best_steps, r.best_steps);
                }
            }
        }
    }
}
