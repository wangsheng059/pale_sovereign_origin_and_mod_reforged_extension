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
