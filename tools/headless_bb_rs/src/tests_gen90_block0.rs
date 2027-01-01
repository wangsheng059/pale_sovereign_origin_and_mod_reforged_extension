//! Gen 90 Block 0 Step 0.1 deterministic unit tests:
//!   - 0.1(A): R1 / pre-contact unshielded reach-2 polearm leaves uncovered front high ground for 1-tile frontliners & boosts R1 Wait
//!   - 0.1(B): Full-HP shieldbearer softer-ally decoy calibration, engaged ranged diversion lift & 1v1 anti-spam shieldwall
//!   - 0.1(C): Opening/contact zero-risk surround & armor-shred synergy Wait + `move_engage -> follow_up: WAIT` (`park_after_move == false`)
//!   - 0.1(D): Pale Sovereign non-weapon body attacks (`pale_heavy_stomp`, `pale_rending_pounce`) disarmed 1-step wakeup/chase, `coordination.rs` split & `double_grip` unbaking

use crate::combat::*;
use crate::plan_b_eval::{is_atomic_puct_trigger_rs, resolve_scheme_a_plan, BattleEvalConfig};
use crate::policy::*;
use crate::state::*;
use serde_json::{json, Value};
use std::collections::HashMap;

fn tile_at(b: &FlatBattleState, x: i32, y: i32) -> i16 {
    for t in 0..b.map.n_tiles {
        if b.map.pos_x[t] as i32 == x && b.map.pos_y[t] as i32 == y {
            return t as i16;
        }
    }
    panic!("tile ({x},{y}) not found");
}

fn g90_actor(id: i32, side: i32, x: i32, y: i32) -> Value {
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
        "rsk": 60,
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

fn g90_payload(actors: Vec<Value>, tiles: Vec<Value>, round: i32, tq_ids: Vec<i32>) -> String {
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
        "corpses": [],
        "tq": tq_ids,
        "actors": actors
    })
    .to_string()
}

#[test]
fn test_g90_01a_r1_polearm_leaves_front_high_ground_for_tank_or_2h() {
    // Unshielded Billman (reach 2, high init) stands at (5,5) behind two 1-tile frontliners at (6,4) & (6,6).
    // An uncovered forward hill sits at (7,5) (lvl 1), while enemies are at (10,5), (10,4), (10,6) (dist 3 from hill).
    let mut billman = g90_actor(1, 0, 5, 5);
    billman["pMaxR"] = json!(2);
    billman["idealR"] = json!(2);
    billman["pAp"] = json!(6);
    billman["is2h"] = json!(true);
    billman["init"] = json!(105);

    let mut footman = g90_actor(2, 0, 6, 4);
    footman["hasSh"] = json!(true);
    footman["shC"] = json!(48);
    footman["shM"] = json!(20);
    footman["init"] = json!(70);

    let mut greatsword = g90_actor(3, 0, 6, 6);
    greatsword["is2h"] = json!(true);
    greatsword["pAp"] = json!(6);
    greatsword["init"] = json!(75);

    let foe1 = g90_actor(10, 1, 10, 5);
    let foe2 = g90_actor(11, 1, 10, 4);
    let foe3 = g90_actor(12, 1, 10, 6);

    let tiles = vec![json!([7, 5, 1, 0, 0, 0])];
    let payload = g90_payload(
        vec![billman, footman, greatsword, foe1, foe2, foe3],
        tiles,
        1,
        vec![1, 10, 11, 12, 3, 2],
    );
    let (mut b, root_uid) = parse_live_public_json(&payload, 9001).expect("parse g90 01a");
    let hill_t = tile_at(&b, 7, 5);
    let cands = generate_candidates_rs(&b, root_uid, 32);

    // 1) Billman must NOT emit move_cover (kind=15) onto uncovered forward hill (7,5) ahead of 1-tile frontliners!
    assert!(
        !cands.iter().any(|c| c.kind == 15 && c.dest_tile == hill_t),
        "R1 polearm must not take uncovered front high ground (7,5); cands={:?}",
        cands
    );
    // 2) R1 Wait (kind=1) must be emitted with priority >= 88
    let wait_c = cands.iter().find(|c| c.kind == 1).expect("R1 polearm Wait candidate");
    assert!(
        wait_c.prio_q >= 88,
        "Expected R1 polearm Wait prio >= 88, got {}",
        wait_c.prio_q
    );
    // 3) Base regime in R1 must Wait (ret == 2) rather than rush ahead onto hill (7,5)
    let ret = step_actor_regime(&mut b, root_uid, REGIME_DEFAULT);
    assert_eq!(ret, 2, "Expected R1 polearm base regime to Wait (2), got {}", ret);
    assert_ne!(b.actors[root_uid].tile, hill_t, "Polearm must not step onto uncovered front hill");
}

#[test]
fn test_g90_01b_full_hp_shieldbearer_no_shieldwall_spam_with_softer_decoys() {
    // Case 1: Full-HP Kite-Shield Footman (MDef 28, shRdef 20) adjacent to Enemy Knight (10),
    // with an unshielded Greatsword decoy (MDef 18, delta=10) also adjacent to Enemy Knight,
    // PLUS 2 distant enemy Arbalesters in range (in_rng_s == 2) and 2 unshielded low-RDef allies on board.
    let mut tank = g90_actor(1, 0, 7, 5);
    tank["mdef"] = json!(28);
    tank["rdef"] = json!(20);
    tank["hasSh"] = json!(true);
    tank["shC"] = json!(48);
    tank["shM"] = json!(15);
    tank["shR"] = json!(25);
    tank["bArm"] = json!(210);
    tank["bArmMax"] = json!(210);
    tank["hArm"] = json!(210);
    tank["hArmMax"] = json!(210);
    tank["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 8]
    ]);

    let mut gs_decoy = g90_actor(2, 0, 8, 4);
    gs_decoy["mdef"] = json!(18);
    gs_decoy["rdef"] = json!(5);
    gs_decoy["is2h"] = json!(true);

    let mut bill_ally = g90_actor(3, 0, 6, 6);
    bill_ally["mdef"] = json!(12);
    bill_ally["rdef"] = json!(5);
    bill_ally["pMaxR"] = json!(2);

    let mut knight = g90_actor(10, 1, 8, 5);
    knight["msk"] = json!(80);
    knight["hasSh"] = json!(true);
    knight["shC"] = json!(48);
    knight["dMin"] = json!(45);
    knight["dMax"] = json!(60);

    let mut xbow1 = g90_actor(11, 1, 12, 4);
    xbow1["isRng"] = json!(true);
    xbow1["pMaxR"] = json!(6);
    xbow1["ammo"] = json!(10);
    xbow1["loaded"] = json!(true);

    let mut xbow2 = g90_actor(12, 1, 12, 6);
    xbow2["isRng"] = json!(true);
    xbow2["pMaxR"] = json!(6);
    xbow2["ammo"] = json!(10);
    xbow2["loaded"] = json!(true);

    let payload = g90_payload(
        vec![tank.clone(), gs_decoy, bill_ally, knight.clone(), xbow1, xbow2],
        vec![],
        2,
        vec![1, 10, 11, 12, 2, 3],
    );
    let (b, root_uid) = parse_live_public_json(&payload, 9002).expect("parse g90 01b case1");
    let foes: Vec<usize> = (0..b.n_actors).filter(|&i| b.actors[i].side != 0).collect();
    assert!(
        is_low_value_shieldwall_rs(&b, root_uid, &foes, 1),
        "Engaged full-HP tank with softer decoy (delta MDef=10) must detect low-value shieldwall even with 2 enemy xbows"
    );
    let cands = generate_candidates_rs(&b, root_uid, 32);
    assert!(
        !cands.iter().any(|c| c.kind == 5),
        "Shieldwall (kind=5) must be suppressed when softer decoy & ranged diversion hold"
    );

    // Case 2: Healthy 1v1 (no decoy, single non-burst enemy with <=45% hit chance) -> suppress Shieldwall spam
    // both at full AP (9 AP) and at leftover AP (4 AP after swinging once with 5-AP weapon).
    let mut tank1v1 = tank;
    tank1v1["mdef"] = json!(35);
    tank1v1["pAp"] = json!(5);
    let mut foe_1v1 = knight;
    foe_1v1["msk"] = json!(70); // 70 - 35 = 35% <= 45%
    let payload2 = g90_payload(vec![tank1v1, foe_1v1], vec![], 2, vec![1, 10]);
    let (mut b2, uid2) = parse_live_public_json(&payload2, 9003).expect("parse g90 01b case2");
    let foes2: Vec<usize> = vec![1];
    assert!(is_healthy_1v1_nonburst_shieldwall_spam(&b2, uid2, &foes2, 1));
    let cands2 = generate_candidates_rs(&b2, uid2, 32);
    assert!(!cands2.iter().any(|c| c.kind == 5), "Healthy 1v1 <=45% hit must not emit SHIELDWALL");
    // Simulate leftover 4 AP (< 5-AP primary) after 1 swing: base regime must NOT spam Shieldwall!
    b2.actors[uid2].ap = 4;
    let _ = step_actor_regime(&mut b2, uid2, REGIME_DEFAULT);
    assert_eq!(
        b2.actors[uid2].effects & EFF_SHIELDWALL,
        0,
        "Healthy 1v1 leftover 4 AP must NOT auto-spam Shieldwall"
    );
}

#[test]
fn test_g90_01c_zero_risk_opening_contact_surround_and_step_wait() {
    // Compare initial 80 and 90 against a finished heavy footman with order 55.
    // An unacted melee ally (id=2, init=65, AP=9) stands at (6,6) (dist 2 from foe, able to step to (7,6) adjacent to foe).
    let mut me = g90_actor(1, 0, 7, 5);
    me["init"] = json!(80);
    me["msk"] = json!(75);
    me["dMin"] = json!(30);
    me["dMax"] = json!(40);

    let mut ally = g90_actor(2, 0, 6, 6);
    ally["init"] = json!(65);

    let mut foe = g90_actor(10, 1, 8, 5);
    foe["turnDone"] = json!(1);
    foe["init"] = json!(55);
    foe["mdef"] = json!(25); // hc = 75 - 25 = 50% < 85%
    foe["hp"] = json!(110);
    foe["hpMax"] = json!(110);
    foe["bArm"] = json!(170);
    foe["bArmMax"] = json!(170);

    // Live order_wait80: paying 10 fatigue before the next queue puts the
    // intending waiter at 52, behind the 55 opponent. Recovery is later.
    let boundary = g90_payload(vec![me.clone(), ally.clone(), foe.clone()], vec![], 2, vec![1, 2]);
    let (edge, actor) = parse_live_public_json(&boundary, 9004).unwrap();
    let u = &edge.actors[actor];
    assert_eq!((u.next_order(10,false,0.0), u.next_order(10,true,0.0)), (70.0,52.0));
    assert!(!can_zero_risk_surround_wait_rs(&edge,actor,u.tile,u.ap,&[2]));

    // The live 90 control pays the same cost but retains the first strike.
    me["init"] = json!(90);
    let payload = g90_payload(vec![me.clone(), ally.clone(), foe.clone()], vec![], 2, vec![1, 2]);
    let (mut b, uid) = parse_live_public_json(&payload, 9004).expect("parse g90 01c");
    assert_eq!(b.actors[uid].next_order(10,true,0.0), 60.0);
    let foes = vec![2usize];
    assert!(
        can_zero_risk_surround_wait_rs(&b, uid, b.actors[uid].tile, b.actors[uid].ap, &foes),
        "Expected zero-risk surround Wait to trigger"
    );
    let cands = generate_candidates_rs(&b, uid, 32);
    let wc = cands.iter().find(|c| c.kind == 1).expect("Wait candidate");
    assert_eq!(wc.prio_q, 95, "Zero-risk surround Wait must have prio 95");
    let ret = step_actor_regime(&mut b, uid, REGIME_DEFAULT);
    assert_eq!(ret, 2, "Base regime in zero-risk surround window must return Wait (2)");

    // Step -> Wait test: move me back 1 tile to (6,5), resolve_scheme_a_plan on move_engage to (7,5) -> follow_up: WAIT & park_after_move == false
    let mut me_step = me.clone();
    me_step["x"] = json!(6);
    me_step["y"] = json!(5);
    let payload_step = g90_payload(vec![me_step, ally.clone(), foe.clone()], vec![], 2, vec![1, 2]);
    let (b_step, uid_step) = parse_live_public_json(&payload_step, 9005).expect("parse g90 01c step");
    let engage_t = tile_at(&b_step, 7, 5);
    let step_cand = CandidateAction::new(MOVE_ENGAGE_KIND, engage_t, -1, 86);
    let (_, _, park_after_move, follow_up, _) = resolve_scheme_a_plan(
        &b_step,
        uid_step,
        REGIME_DEFAULT as usize,
        true,
        step_cand,
        None,
        9005,
    );
    let (fu_cand, _, _) = follow_up.expect("Expected follow_up WAIT after move_engage");
    assert_eq!(fu_cand.kind, 1, "Expected follow_up kind == 1 (WAIT)");
    assert!(!park_after_move, "park_after_move must be false for move_engage -> WAIT");

    // Negative case 1: Enemy has NOT finished turn -> MUST NOT Wait
    let mut foe_unacted = foe.clone();
    foe_unacted["turnDone"] = json!(0);
    let p_neg1 = g90_payload(vec![me.clone(), ally.clone(), foe_unacted], vec![], 2, vec![1, 10, 2]);
    let (b_neg1, u_neg1) = parse_live_public_json(&p_neg1, 9006).expect("parse neg1");
    assert!(!can_zero_risk_surround_wait_rs(&b_neg1, u_neg1, b_neg1.actors[u_neg1].tile, b_neg1.actors[u_neg1].ap, &[2]));

    // Negative case 2: Initiative crossover (foe init=70: my 80 > 70, but 0.75*80=60 < 70) -> MUST NOT Wait
    let mut foe_cross = foe.clone();
    foe_cross["init"] = json!(70);
    let p_neg2 = g90_payload(vec![me.clone(), ally.clone(), foe_cross], vec![], 2, vec![1, 2]);
    let (b_neg2, u_neg2) = parse_live_public_json(&p_neg2, 9007).expect("parse neg2");
    assert!(!can_zero_risk_surround_wait_rs(&b_neg2, u_neg2, b_neg2.actors[u_neg2].tile, b_neg2.actors[u_neg2].ap, &[2]));

    // Negative case 3: Target is immediately lethal (hp=10, bArm=0) -> MUST NOT Wait
    let mut foe_lethal = foe;
    foe_lethal["hp"] = json!(10);
    foe_lethal["bArm"] = json!(0);
    foe_lethal["hArm"] = json!(0);
    let p_neg3 = g90_payload(vec![me, ally, foe_lethal], vec![], 2, vec![1, 2]);
    let (b_neg3, u_neg3) = parse_live_public_json(&p_neg3, 9008).expect("parse neg3");
    assert!(!can_zero_risk_surround_wait_rs(&b_neg3, u_neg3, b_neg3.actors[u_neg3].tile, b_neg3.actors[u_neg3].ap, &[2]));
}

#[test]
fn test_g90_01d_pale_stomp_disarmed_step_coordination_and_no_double_grip() {
    // 1) Disarmed Pale Sovereign unit with `actives.pale_heavy_stomp` (6 AP / 25 Fat) at dist 2 (6,5) from foe at (8,5):
    //    must wake Plan B, generate move_engage to (7,5), and coordination.rs must execute 6-AP stomp (not 4-AP weapon stun!).
    let mut overlord = g90_actor(1, 0, 6, 5);
    overlord["hp"] = json!(180);
    overlord["hpMax"] = json!(180);
    overlord["bArm"] = json!(200);
    overlord["bArmMax"] = json!(200);
    overlord["hArm"] = json!(200);
    overlord["hArmMax"] = json!(200);
    overlord["isDis"] = json!(true);
    overlord["is2h"] = json!(false);
    overlord["wepM"] = json!(1 << 2); // 1H mace
    overlord["skSlots"] = json!([
        ["actives.bash", 4, 10, 1, 1, 0, 1],
        ["actives.knock_out", 4, 25, 1, 1, 0, 1],
        ["actives.pale_heavy_stomp", 6, 25, 1, 1, 0, 9]
    ]);
    let mut hvt_foe = g90_actor(10, 1, 8, 5);
    hvt_foe["hvtE"] = json!(true);
    hvt_foe["hp"] = json!(160);
    hvt_foe["hpMax"] = json!(160);

    let payload = g90_payload(vec![overlord.clone(), hvt_foe.clone()], vec![], 2, vec![1, 10]);
    let (b, uid) = parse_live_public_json(&payload, 9009).expect("parse g90 01d");
    let cfg = BattleEvalConfig::default();
    let seg_state = HashMap::new();
    let (wake, _) = is_atomic_puct_trigger_rs(&b, uid, &cfg, &seg_state);
    assert!(wake, "Disarmed actor 1 step from foe with pale_heavy_stomp must wake Plan B");
    let cands = generate_candidates_rs(&b, uid, 32);
    let step_t = tile_at(&b, 7, 5);
    assert!(
        cands.iter().any(|c| c.kind == MOVE_ENGAGE_KIND && c.dest_tile == step_t),
        "Disarmed actor with pale_heavy_stomp must emit move_engage onto (7,5); cands={:?}",
        cands
    );

    // Move adjacent to (7,5) with 5 AP -> coordination.rs must NOT execute 6-AP stomp as 4-AP 1H weapon stun!
    let mut overlord_adj = overlord.clone();
    overlord_adj["x"] = json!(7);
    overlord_adj["y"] = json!(5);
    overlord_adj["ap"] = json!(5);
    let p_adj5 = g90_payload(vec![overlord_adj, hvt_foe.clone()], vec![], 2, vec![1, 10]);
    let (mut b_adj5, u_adj5) = parse_live_public_json(&p_adj5, 9010).expect("parse adj5");
    b_adj5.actors[1].flags |= FL_HVT_ELITE;
    let _ = step_actor_regime(&mut b_adj5, u_adj5, REGIME_COUNTER_CONTROL);
    assert_eq!(
        b_adj5.actors[u_adj5].ap, 5,
        "Disarmed 1H actor with only 5 AP must NOT fire 6-AP pale_heavy_stomp or disarmed 4-AP knock_out"
    );

    // Now give 6 AP -> coordination.rs executes 6-AP pale_heavy_stomp cleanly and consumes 6 AP!
    let mut overlord_adj6 = overlord;
    overlord_adj6["x"] = json!(7);
    overlord_adj6["y"] = json!(5);
    overlord_adj6["ap"] = json!(6);
    let p_adj6 = g90_payload(vec![overlord_adj6, hvt_foe.clone()], vec![], 2, vec![1, 10]);
    let (mut b_adj6, u_adj6) = parse_live_public_json(&p_adj6, 9011).expect("parse adj6");
    b_adj6.actors[1].flags |= FL_HVT_ELITE;
    let r6 = step_actor_regime(&mut b_adj6, u_adj6, REGIME_COUNTER_CONTROL);
    assert_eq!(r6, 1, "Disarmed actor with 6 AP must execute pale_heavy_stomp in coordination.rs");
    assert_eq!(b_adj6.actors[u_adj6].ap, 0, "pale_heavy_stomp must spend exact 6 AP");

    // 2) Verify `double_grip` unbaking on `pale_heavy_stomp` & `pale_rending_pounce` (1H Axe double-grip: 1.15x melee, +0.15 dir, +20 head)
    let mut dg_a = g90_actor(1, 0, 7, 5);
    dg_a["hp"] = json!(160);
    dg_a["hpMax"] = json!(160);
    dg_a["is2h"] = json!(false);
    dg_a["isAxe"] = json!(true);
    dg_a["meleeMult"] = json!(1.15);
    dg_a["dirAdd"] = json!(0.15);
    dg_a["headC"] = json!(45);
    dg_a["skSlots"] = json!([
        ["actives.chop", 4, 10, 1, 1, 0, 9],
        ["actives.pale_heavy_stomp", 6, 25, 1, 1, 0, 9],
        ["actives.pale_rending_pounce", 5, 20, 1, 2, 0, 9]
    ]);
    let mut clean_a = dg_a.clone();
    clean_a["meleeMult"] = json!(1.0);
    clean_a["dirAdd"] = json!(0.0);
    clean_a["headC"] = json!(25);

    let (mut b_dg, u_dg) = parse_live_public_json(&g90_payload(vec![dg_a, hvt_foe.clone()], vec![], 2, vec![1, 10]), 9012).unwrap();
    let (b_cl, u_cl) = parse_live_public_json(&g90_payload(vec![clean_a, hvt_foe], vec![], 2, vec![1, 10]), 9013).unwrap();
    b_dg.actors[u_dg].melee_mult = 1.15;
    b_dg.actors[u_dg].dir_add = 0.15;
    b_dg.actors[u_dg].head_chance = 45;
    let p_stomp_dg = AttackProfile::pale_heavy_stomp_of(&b_dg.actors[u_dg], -1);
    let p_stomp_cl = AttackProfile::pale_heavy_stomp_of(&b_cl.actors[u_cl], -1);
    let (hp_dg, arm_dg) = expected_damage_against(&b_dg, u_dg, 1, &p_stomp_dg);
    let (hp_cl, arm_cl) = expected_damage_against(&b_cl, u_cl, 1, &p_stomp_cl);
    assert!(
        (hp_dg - hp_cl).abs() < 1e-3 && (arm_dg - arm_cl).abs() < 1e-3,
        "pale_heavy_stomp must unbake 1H Axe double_grip cleanly: dg=({hp_dg},{arm_dg}) vs clean=({hp_cl},{arm_cl})"
    );
    let pn_idx_dg = b_dg.actors[u_dg].find_skill_slot_idx(SSID_PALE_RENDING_POUNCE).expect("pounce slot");
    let pn_idx_cl = b_cl.actors[u_cl].find_skill_slot_idx(SSID_PALE_RENDING_POUNCE).expect("pounce slot");
    let p_pn_dg = AttackProfile::secondary_slot_of(&b_dg.actors[u_dg], pn_idx_dg as i16).expect("pounce prof");
    let p_pn_cl = AttackProfile::secondary_slot_of(&b_cl.actors[u_cl], pn_idx_cl as i16).expect("pounce prof");
    assert!(p_pn_dg.is_rending_pounce && !p_pn_dg.is_lunge);
    let (p_hp_dg, p_arm_dg) = expected_damage_against(&b_dg, u_dg, 1, &p_pn_dg);
    let (p_hp_cl, p_arm_cl) = expected_damage_against(&b_cl, u_cl, 1, &p_pn_cl);
    assert!(
        (p_hp_dg - p_hp_cl).abs() < 1e-3 && (p_arm_dg - p_arm_cl).abs() < 1e-3,
        "pale_rending_pounce must unbake 1H Axe double_grip cleanly: dg=({p_hp_dg},{p_arm_dg}) vs clean=({p_hp_cl},{p_arm_cl})"
    );

    // 3) Disarmed actor with `pale_rending_pounce` must still emit candidate kind 10!
    let mut b_pdis = b_cl;
    b_pdis.actors[u_cl].disarm_turns = 1;
    let cands_pdis = generate_candidates_rs(&b_pdis, u_cl, 32);
    assert!(
        cands_pdis.iter().any(|c| c.kind == 10 && c.dest_tile == pn_idx_cl as i16),
        "Disarmed actor with pale_rending_pounce must emit kind=10 pounce candidate"
    );
}
