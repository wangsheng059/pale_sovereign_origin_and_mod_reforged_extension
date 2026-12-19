//! Gen 88 Stage 1 Deterministic Unit Test Suite (31 tests covering Audits #07, #16..=#44, and Batch 1E 500/1000ms budget chain).
//! Keeps `F_ENT == 54` and `SkillSlot == 12B` strictly invariant for drop-in compatibility with frozen Gen 87 weights.

use crate::combat::*;
use crate::plan_b_eval::{BattleEvalConfig, PlanBDecisionConfig, DEFAULT_CRITICAL_BUDGET_MS};
use crate::policy::*;
use crate::search::{F_CAND, F_ENT};
use crate::state::*;
use serde_json::json;

fn make_base_actor(id: i64, side: i64, x: i64, y: i64) -> serde_json::Value {
    json!({
        "id": id, "side": side, "x": x, "y": y,
        "hp": 100, "hpMax": 100,
        "bArm": 100, "bArmMax": 100,
        "hArm": 100, "hArmMax": 100,
        "fat": 0, "fatMax": 100,
        "ap": 9, "apMax": 9,
        "msk": 80, "rsk": 80, "mdef": 10, "rdef": 10,
        "brav": 60, "init": 100,
        "dMin": 40, "dMax": 40, "armM": 1.0, "dirM": 0.30,
        "mor": 3, "pAp": 4, "pFat": 10, "pMaxR": 1, "turnDone": 0
    })
}

fn parse_actors(actors: Vec<serde_json::Value>, seed: u64) -> FlatBattleState {
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": actors[0]["id"], "tq": actors.iter().map(|a| a["id"].clone()).collect::<Vec<_>>(),
        "tiles": [], "corpses": [],
        "actors": actors
    })
    .to_string();
    let (st, _) = parse_live_public_json(&payload, seed).expect("parse_actors");
    st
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

#[test]
fn test_g88_audit07_sling_alchemy_flask_ids_range_and_zoc_gate() {
    assert_eq!(F_ENT, 68, "Gen 90 locks F_ENT == 68");
    assert_eq!(F_CAND, 36, "Gen 90 locks F_CAND == 36");
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(std::mem::size_of::<BagWeaponSlot>(), 16);
    assert_eq!(GEN88_PROTOCOL_VERSION, "gen88.round6.v1");

    // Verify all 5 live-probed Reforged sling alchemy flask IDs map cleanly to SSID_BOMB_* + BOMB_SLING_RANGE
    let all_five = [
        ("actives.sling_fire_bomb", BOMB_FIRE, SSID_BOMB_FIRE, BOMB_SUB_FIRE),
        ("actives.sling_daze_bomb", BOMB_DAZE, SSID_BOMB_DAZE, BOMB_SUB_DAZE),
        ("actives.sling_smoke_bomb", BOMB_SMOKE, SSID_BOMB_SMOKE, BOMB_SUB_SMOKE),
        ("actives.sling_acid_flask", BOMB_ACID, SSID_BOMB_ACID, BOMB_SUB_ACID),
        ("actives.sling_holy_water", BOMB_HOLY, SSID_BOMB_HOLY, BOMB_SUB_HOLY),
    ];
    for &(sid, bbit, ssid, bsub) in &all_five {
        assert_eq!(ssid_from_name(sid), ssid, "ssid_from_name failed for {sid}");
        assert_eq!(bomb_bit_from_sid(sid), bbit | BOMB_SLING_RANGE, "bomb_bit_from_sid failed for {sid}");

        let mut a0 = make_base_actor(1, 0, 4, 6);
        a0["skSlots"] = json!([[sid, 5, 25, 2, 6, 0, 12, 100, 0, 0]]);
        let mut e1 = make_base_actor(2, 1, 9, 6); // dist = 5 (valid for sling 2..=6, invalid for hand throw 1..=3)
        e1["isUd"] = json!(true);
        let st = parse_actors(vec![a0, e1], 8807);
        assert_ne!(st.actors[0].bomb_mask & bbit, 0);
        assert_ne!(st.actors[0].bomb_mask & BOMB_SLING_RANGE, 0);
        let t_dist5 = st.actors[1].tile;
        let t_dist1 = st.map.neighbors[st.actors[0].tile as usize][0];
        // Dist 1 must fail (min_r == 2)
        assert!(!execute_throw_bomb_rs(&mut st.fast_clone(1), 0, t_dist1, bsub), "{sid} must reject d=1");
        // Dist 5 with 0 ZoC must succeed
        assert!(execute_throw_bomb_rs(&mut st.fast_clone(2), 0, t_dist5, bsub), "{sid} must succeed at d=5");

        // Adjacent enemy creates melee ZoC -> sling MUST be blocked!
        let mut a0z = make_base_actor(1, 0, 4, 6);
        a0z["skSlots"] = json!([[sid, 5, 25, 2, 6, 0, 12, 100, 0, 0]]);
        let e_adj = make_base_actor(3, 1, 5, 6); // dist 1 -> ZoC
        let mut e_far = make_base_actor(2, 1, 9, 6);
        e_far["isUd"] = json!(true);
        let mut st_zoc = parse_actors(vec![a0z, e_adj, e_far], 88072);
        let t_far_z = st_zoc.actors[2].tile;
        assert!(!execute_throw_bomb_rs(&mut st_zoc, 0, t_far_z, bsub), "{sid} must be disabled in melee ZoC");
    }
}

#[test]
fn test_g88_audit16_blitzkrieg_fatigue_sign_threshold_and_team_spent() {
    let mut officer1 = make_base_actor(1, 0, 5, 6);
    officer1["skSlots"] = json!([["actives.rf_blitzkrieg", 7, 30, 0, 4, 0, 8, 100, 0, 0]]);
    officer1["fat"] = json!(10);
    let mut officer2 = make_base_actor(2, 0, 6, 6); // second holder within 4 hexes
    officer2["skSlots"] = json!([["actives.rf_blitzkrieg", 7, 30, 0, 4, 0, 8, 100, 0, 0]]);
    officer2["fat"] = json!(20);
    let mut tired_ally = make_base_actor(3, 0, 5, 7); // fat=95/100 -> fat_max - fat = 5 < 10 -> MUST be refused
    tired_ally["fat"] = json!(95);
    let mut fleeing_ally = make_base_actor(4, 0, 4, 6); // fleeing -> MUST be refused
    fleeing_ally["mor"] = json!(MORALE_FLEEING);
    let foe = make_base_actor(10, 1, 10, 6);

    let mut st = parse_actors(vec![officer1, officer2, tired_ally, fleeing_ally, foe], 8816);
    assert!(execute_company_order_rs(&mut st, 0, ORD_SUB_BLITZKRIEG));

    // Caster spends skill cost 30 (10 -> 40) with NO extra +/-10 fatigue, and gets Adrenaline
    assert_eq!(st.actors[0].fat, 40, "Caster must pay exact 30 Fat with no extra +/-10");
    assert_ne!(st.actors[0].effects & EFF_ADRENALINE, 0);

    // Nearby eligible ally adds +10 Fatigue (20 -> 30), NOT -10, and gets Adrenaline (2 turns since unacted)
    assert_eq!(st.actors[1].fat, 30, "Eligible ally must ADD +10 Fatigue (20 -> 30)");
    assert_ne!(st.actors[1].effects & EFF_ADRENALINE, 0);
    assert_eq!(st.actors[1].adrenaline_turns, 2);

    // Tired ally (fat=95, headroom 5 < 10) and fleeing ally are skipped
    assert_eq!(st.actors[2].fat, 95);
    assert_eq!(st.actors[2].effects & EFF_ADRENALINE, 0, "Ally with <10 fat headroom must not gain Adrenaline");
    assert_eq!(st.actors[3].effects & EFF_ADRENALINE, 0, "Fleeing ally must not gain Adrenaline");

    // Team-wide spent: officer2 cannot cast Blitzkrieg
    assert_eq!(st.blitzkrieg_used[0], 1);
    assert_eq!(st.actors[1].tac_abil_mask & TAC_RF_BLITZKRIEG, 0);
    assert!(!execute_company_order_rs(&mut st, 1, ORD_SUB_BLITZKRIEG));
}

#[test]
fn test_g88_audit17_exploit_opening_120_before_clear_shield_bonus_and_miss_clear() {
    let mut a0 = make_base_actor(1, 0, 5, 6);
    a0["hasExp"] = json!(true);
    a0["expIds"] = json!([2, 3]);
    a0["msk"] = json!(65);
    a0["bArm"] = json!(0);
    a0["hArm"] = json!(0);
    let mut e1 = make_base_actor(2, 1, 6, 6); // Shield mdef = 22 -> max(10, 22) = 22 hit bonus
    e1["hasSh"] = json!(true);
    e1["shM"] = json!(22);
    e1["bArm"] = json!(0);
    e1["hArm"] = json!(0);
    e1["bArmMax"] = json!(1);
    e1["hArmMax"] = json!(1);
    let mut e2 = make_base_actor(3, 1, 5, 7); // Small shield mdef = 5 -> max(10, 5) = 10 hit bonus
    e2["hasSh"] = json!(true);
    e2["shM"] = json!(5);
    e2["bArm"] = json!(0);
    e2["hArm"] = json!(0);

    let st_base = parse_actors(vec![a0, e1, e2], 8817);
    assert_eq!(st_base.actors[0].exploit_mask, (1u64 << 1) | (1u64 << 2));

    // Check shield hitchance bonus = max(10, sh_mdef)
    let p_pri = AttackProfile::primary_of(&st_base.actors[0]);
    let mut st_no_exp = st_base.fast_clone(1);
    st_no_exp.actors[0].exploit_mask = 0;
    let hc_exp_e1 = calc_hitchance(&st_base, 0, 1, &p_pri);
    let hc_base_e1 = calc_hitchance(&st_no_exp, 0, 1, &p_pri);
    assert_eq!(hc_exp_e1 - hc_base_e1, 22, "Exploit Opening must grant max(10, sh_mdef=22) = +22 hit");

    let hc_exp_e2 = calc_hitchance(&st_base, 0, 2, &p_pri);
    let hc_base_e2 = calc_hitchance(&st_no_exp, 0, 2, &p_pri);
    assert_eq!(hc_exp_e2 - hc_base_e2, 10, "Exploit Opening must grant max(10, sh_mdef=5) = +10 hit");

    // Guaranteed hit must apply x1.20 BEFORE clearing exploit_mask, then clear ALL tracked enemies
    let mut st_hit = st_base.fast_clone(2);
    st_hit.actors[0].msk = 200;
    st_hit.actors[0].r1_msk_unbaked = 200.0;
    st_hit.actors[1].mdef = 0;
    st_hit.actors[1].r1_mdef_unbaked = 0.0;
    st_hit.actors[1].hp = 100;
    let mut st_ctrl = st_hit.fast_clone(2);
    st_ctrl.actors[0].exploit_mask = 0;

    assert!(execute_attack(&mut st_hit, 0, 1, &p_pri));
    assert!(execute_attack(&mut st_ctrl, 0, 1, &p_pri));
    let dmg_exp = 100 - st_hit.actors[1].hp;
    let dmg_ctrl = 100 - st_ctrl.actors[1].hp;
    assert!(dmg_exp > dmg_ctrl, "Hit with Exploit Opening must apply x1.20 before clearing (exp={dmg_exp}, ctrl={dmg_ctrl})");
    assert_eq!(st_hit.actors[0].exploit_mask, 0, "Hit must clear ALL tracked exploit opponents");

    // Guaranteed miss must ALSO clear ALL tracked enemies
    let mut st_miss = st_base.fast_clone(3);
    st_miss.actors[0].msk = 1;
    st_miss.actors[0].r1_msk_unbaked = 1.0;
    st_miss.actors[1].mdef = 200;
    st_miss.actors[1].r1_mdef_unbaked = 200.0;
    let mut p_miss = p_pri;
    p_miss.hit_bonus = -200;
    assert!(execute_attack(&mut st_miss, 0, 1, &p_miss));
    assert_eq!(st_miss.actors[0].exploit_mask, 0, "Miss must clear ALL tracked exploit opponents");
}

#[test]
fn test_g88_audit18_curse_of_ages_7hex_aoe_ranged_debuff_and_armor_decay() {
    let mut caster = make_base_actor(1, 0, 3, 6);
    caster["canCurse"] = json!(true);
    caster["isChief"] = json!(true);
    caster["will"] = json!(80); // decay = 10 + 80/4 = 30
    let mut e_center = make_base_actor(2, 1, 7, 6); // dist 4
    e_center["isRng"] = json!(true);
    e_center["pMaxR"] = json!(6);
    e_center["bArm"] = json!(120);
    e_center["hArm"] = json!(120);
    let e_adj = make_base_actor(3, 1, 8, 6); // adjacent to e_center -> inside 7-hex AoE!
    let e_far = make_base_actor(4, 1, 11, 6); // dist 4 from e_center -> outside AoE

    let mut st = parse_actors(vec![caster, e_center, e_adj, e_far], 8818);
    let mdef_before = st.actors[1].effective_mdef(0);
    let pri_ranged = AttackProfile::primary_of(&st.actors[1]);
    let (ehp_before, _) = expected_damage_against(&st, 1, 0, &pri_ranged);

    assert!(execute_curse_of_ages_rs(&mut st, 0, 1));
    // 7-hex AoE hits both e_center and e_adj, NOT e_far
    assert_ne!(st.actors[1].effects & EFF_CURSED, 0);
    assert_ne!(st.actors[2].effects & EFF_CURSED, 0);
    assert_eq!(st.actors[3].effects & EFF_CURSED, 0);
    assert_eq!(st.actors[1].curse_turns, 3);
    assert_eq!(st.actors[1].curse_decay, 30);

    // No bogus -10 MDef penalty!
    assert_eq!(st.actors[1].effective_mdef(0), mdef_before, "Curse of Ages must NOT reduce target MDef");
    // -1 AP max
    assert_eq!(st.actors[1].dynamic_ap_max(), 8, "Curse of Ages must apply -1 AP max");
    // Ranged damage MUST also take x0.80 debuff!
    let (ehp_after, _) = expected_damage_against(&st, 1, 0, &pri_ranged);
    assert!(ehp_after < ehp_before * 0.85, "Curse must reduce ranged damage by x0.80 (before={ehp_before}, after={ehp_after})");

    // Refresh on already-cursed target is allowed
    st.actors[0].ap = 9;
    st.actors[0].fat = 0;
    st.actors[1].curse_turns = 1;
    assert!(execute_curse_of_ages_rs(&mut st, 0, 1), "Recast must refresh already-cursed foes");
    assert_eq!(st.actors[1].curse_turns, 3);

    // Hit on cursed target decays hit part armor by extra `curse_decay` (= 30)
    let mut attacker = make_base_actor(5, 0, 6, 6);
    attacker["msk"] = json!(200);
    attacker["dMin"] = json!(10);
    attacker["dMax"] = json!(10);
    attacker["armM"] = json!(1.0);
    let mut cursed_t = make_base_actor(6, 1, 7, 6);
    cursed_t["curT"] = json!(3);
    cursed_t["curD"] = json!(30);
    cursed_t["mdef"] = json!(0);
    cursed_t["bArm"] = json!(100);
    cursed_t["hArm"] = json!(100);
    let mut ctrl_t = cursed_t.clone();
    ctrl_t["curT"] = json!(0);
    ctrl_t["curD"] = json!(0);
    let mut st_cur = parse_actors(vec![attacker.clone(), cursed_t], 88182);
    let mut st_ctl = parse_actors(vec![attacker, ctrl_t], 88182);
    let pa = AttackProfile::primary_of(&st_cur.actors[0]);
    assert!(execute_attack(&mut st_cur, 0, 1, &pa));
    assert!(execute_attack(&mut st_ctl, 0, 1, &pa));
    let arm_cur = st_cur.actors[1].body_arm + st_cur.actors[1].head_arm;
    let arm_ctl = st_ctl.actors[1].body_arm + st_ctl.actors[1].head_arm;
    assert_eq!(arm_ctl - arm_cur, 30, "Hit on cursed target must decay hit-part armor by exact 30 (ctl={arm_ctl}, cur={arm_cur})");
}

#[test]
fn test_g88_audit19_necro_infusion_heal_fat_restore_and_refresh_no_extra_ap() {
    let mut caster = make_base_actor(1, 0, 2, 6);
    caster["canInf"] = json!(true);
    caster["isChief"] = json!(true);
    caster["will"] = json!(60); // heal = 10 + 60/4 = 25, fat rec = 10 + 60/6 = 20
    let mut ally = make_base_actor(2, 0, 9, 6); // dist 7 (valid for range 8!)
    ally["isUd"] = json!(true);
    ally["hp"] = json!(50);
    ally["hpMax"] = json!(100);
    ally["fat"] = json!(40);
    ally["fatMax"] = json!(100);
    ally["ap"] = json!(9);
    ally["apMax"] = json!(9);
    let foe = make_base_actor(10, 1, 14, 6);

    let mut st = parse_actors(vec![caster, ally, foe], 8819);
    // 1st cast (fresh): heals +25 HP (50->75), restores 20 Fat (40->20), grants +4 AP (9->13)
    assert!(execute_necro_infusion_rs(&mut st, 0, 1));
    assert_eq!(st.actors[1].hp, 75, "Infusion must heal 10 + W/4 = 25 HP");
    assert_eq!(st.actors[1].fat, 20, "Infusion must restore 10 + W/6 = 20 Fat");
    assert_eq!(st.actors[1].ap, 13, "Initial Infusion on un-acted ally grants +4 AP");
    assert_eq!(st.actors[1].infusion_turns, 2);

    // 2nd cast (refresh while already infused): heals again, restores fat again, MUST NOT grant another +4 AP!
    st.actors[0].ap = 9;
    st.actors[0].fat = 0;
    st.actors[1].ap = 9; // spent 4 AP
    st.actors[1].hp = 60;
    st.actors[1].fat = 30;
    st.actors[1].infusion_turns = 1;
    assert!(execute_necro_infusion_rs(&mut st, 0, 1), "Infusion refresh must succeed");
    assert_eq!(st.actors[1].hp, 85, "Refresh must still heal 25 HP");
    assert_eq!(st.actors[1].fat, 10, "Refresh must still restore 20 Fat");
    assert_eq!(st.actors[1].ap, 9, "Refresh must NOT grant extra +4 AP");
    assert_eq!(st.actors[1].infusion_turns, 2);
}

#[test]
fn test_g88_audit20_live_unbaking_ap_mv_init_stats_and_no_daze_ap_bug() {
    // Actor with Infusion (+4 AP, -1 mvAp, +75 init) + Tendon (+2 AP, -1 mvAp) + Possessed (+3 AP, +15 msk, +50 init)
    // + Knee Arrow (+2 mvAp) + Daze (must NOT reduce AP!) + Deep Impact (80% 4-stat) + Covering Ally (-15 4-stat)
    let mut a0 = make_base_actor(1, 0, 5, 6);
    a0["isUd"] = json!(true);
    // Live engine sends already-baked values:
    // Base AP=9 -> +4(inf) +2(tendon) +3(poss) = 18 live apMax
    a0["apMax"] = json!(18);
    a0["ap"] = json!(18);
    // Base mvAp flat=2 -> -1(inf) -1(tendon) +2(knee) = 2 (rough=3 -> 3, swamp=4 -> 4)
    a0["mvC"] = json!([2, 4, 3, 6, 4, 8]);
    // Base init=100 -> *0.75(daze) +50(poss) +75(inf) = 200 live
    a0["init"] = json!(200);
    // Base msk=80 -> +15(poss) -15(covAlly) = 80 live
    a0["msk"] = json!(80);
    a0["infT"] = json!(2);
    a0["gTend"] = json!(true);
    a0["posT"] = json!(2);
    a0["posW"] = json!(75); // +15 msk
    a0["kneeT"] = json!(2);
    a0["dazeT"] = json!(2);
    a0["isCovAlly"] = json!(true);

    let foe = make_base_actor(2, 1, 10, 6);
    let mut st = parse_actors(vec![a0, foe], 8820);

    // Unbaked ap_max must be 9, and dynamic_ap_max() must be 18 (NOT 27 and NOT 16 from bogus daze -2 AP!)
    assert_eq!(st.actors[0].ap_max, 9, "Unbaked base ap_max must be 9");
    assert_eq!(st.actors[0].dynamic_ap_max(), 18, "dynamic_ap_max must be 18 (no double-bake, no duplicate tendon +2, no bogus daze -2)");
    // After clearing knee arrow, flat step AP should drop by 2 (from unbaked 2 -> 0? No: unbaked flat=2 -1(inf) -1(tendon) = 1 min; with knee=2+2-1-1=2!)
    let (ap_with_knee, _) = st.actors[0].step_ap_fat(0, 0);
    assert_eq!(ap_with_knee, 2, "Live knee+inf+tendon flat step must not double-bake to 4");
    st.actors[0].effects &= !EFF_KNEE_ARROW;
    st.actors[0].knee_arrow_turns = 0;
    let (ap_no_knee, _) = st.actors[0].step_ap_fat(0, 0);
    assert!(ap_no_knee <= ap_with_knee);

    // Unbaked base init anchor must be 100 ((200 - 75 - 50) / 0.75), so effective_initiative matches live 200 without double-baking!
    assert_eq!(st.actors[0].r1_init_base, 100, "Unbaked r1_init_base must be 100");
    assert!((st.actors[0].effective_initiative() - 200.0).abs() < 0.1, "Effective initiative must match live 200 without double-baking");
    // Unbaked msk must be 80 (80 - 15 + 15)
    assert!((st.actors[0].r1_msk_unbaked - 80.0).abs() < 1e-3, "Unbaked r1_msk_unbaked must be 80");
    assert_eq!(st.actors[0].effective_msk(), 80, "Effective msk must remain 80");
    // Daze alone on a clean actor must NEVER reduce dynamic_ap_max
    let mut clean = make_base_actor(3, 0, 2, 2);
    clean["dazeT"] = json!(2);
    let st_dz = parse_actors(vec![clean, make_base_actor(4, 1, 12, 12)], 88202);
    assert_eq!(st_dz.actors[0].dynamic_ap_max(), 9, "Dazed must NOT reduce AP max");
}

#[test]
fn test_g88_audit21_real_turns_end_of_turn_tick_and_arrow_to_knee_no_stagger() {
    let mut archer = make_base_actor(1, 0, 2, 6);
    archer["isRng"] = json!(true);
    archer["isBow"] = json!(true);
    archer["canKnee"] = json!(true);
    archer["ammo"] = json!(10);
    archer["rsk"] = json!(200);
    archer["dMin"] = json!(20);
    archer["dMax"] = json!(20);
    let mut ghoul = make_base_actor(2, 1, 6, 6); // dist 4, uses_fatigue=true, !immLeg -> CAN be knee-arrowed!
    ghoul["isBeast"] = json!(true);
    ghoul["mdef"] = json!(0);
    ghoul["rdef"] = json!(0);
    let mut skel = make_base_actor(3, 1, 6, 7); // true undead + immLeg -> immune to knee arrow!
    skel["isUd"] = json!(true);
    skel["immLeg"] = json!(true);
    skel["rdef"] = json!(0);
    let mut dazed = make_base_actor(4, 0, 1, 1);
    dazed["dazeT"] = json!(2);
    dazed["curT"] = json!(3);
    dazed["kneeT"] = json!(2);

    let mut st = parse_actors(vec![archer, ghoul, skel, dazed], 8821);
    // Real turns preserved (not hardcoded = 1!)
    assert_eq!(st.actors[3].daze_turns, 2);
    assert_eq!(st.actors[3].curse_turns, 3);
    assert_eq!(st.actors[3].knee_arrow_turns, 2);

    // on_actor_turn_start must NOT tick daze/curse/knee_arrow
    on_actor_turn_start(&mut st, 3);
    assert_eq!(st.actors[3].daze_turns, 2, "daze_turns must NOT tick at turn start");
    assert_eq!(st.actors[3].curse_turns, 3, "curse_turns must NOT tick at turn start");
    assert_eq!(st.actors[3].knee_arrow_turns, 2, "knee_arrow_turns must NOT tick at turn start");

    // on_actor_turn_end MUST tick them by 1
    st.actors[3].is_turn_done = 1;
    on_actor_turn_end(&mut st, 3);
    assert_eq!(st.actors[3].daze_turns, 1, "daze_turns must tick at turn end");
    assert_eq!(st.actors[3].curse_turns, 2, "curse_turns must tick at turn end");
    assert_eq!(st.actors[3].knee_arrow_turns, 1, "knee_arrow_turns must tick at turn end");

    // Arrow to the Knee hits ghoul: applies 2T knee_arrow, NO stagger!
    let c_ghoul = CandidateAction { kind: 17, slot_idx: -1, dest_tile: st.actors[0].tile, target_uid: 1, prio_q: 90 };
    assert_eq!(execute_candidate_rs(&mut st, 0, &c_ghoul, 0), 1);
    assert_ne!(st.actors[1].effects & EFF_KNEE_ARROW, 0, "Ghoul must receive EFF_KNEE_ARROW");
    assert_eq!(st.actors[1].knee_arrow_turns, 2);
    assert_eq!(st.actors[1].effects & EFF_STAGGERED, 0, "Arrow to the Knee must NOT apply Stagger");
    assert_eq!(st.actors[1].stagger_turns, 0);

    // Arrow to the Knee vs leg-immune skeleton: deals damage but NO knee_arrow effect
    st.actors[0].ap = 9;
    st.actors[0].fat = 0;
    let c_skel = CandidateAction { kind: 17, slot_idx: -1, dest_tile: st.actors[0].tile, target_uid: 2, prio_q: 90 };
    assert_eq!(execute_candidate_rs(&mut st, 0, &c_skel, 0), 1);
    assert_eq!(st.actors[2].effects & EFF_KNEE_ARROW, 0, "Leg-immune skeleton must NOT receive EFF_KNEE_ARROW");
}

#[test]
fn test_g88_audit22_hex_master_slave_actor_int_id_and_caster_turn_start_expiry() {
    let mut bro = make_base_actor(101, 0, 5, 6);
    bro["hp"] = json!(100);
    let mut hexe = make_base_actor(202, 1, 9, 6);
    hexe["canHex"] = json!(true);
    hexe["hexTgt"] = json!(101); // integer actor ID (not string "effects.hex_slave"!)
    hexe["hexT"] = json!(1);

    let mut st = parse_actors(vec![bro, hexe], 8822);
    assert_ne!(st.actors[1].effects & EFF_HEX_MASTER, 0);
    assert_eq!(st.actors[1].hex_link_uid, 0, "hexTgt integer ID must resolve to actor uid 0");
    assert_eq!(st.actors[1].hex_turns, 1);

    // On Hexe's next turn start, hex_turns ticks 1 -> 0 and clears bidirectional link!
    on_actor_turn_start(&mut st, 1);
    assert_eq!(st.actors[1].effects & EFF_HEX_MASTER, 0, "Hex Master must expire at caster turn start");
    assert_eq!(st.actors[1].hex_link_uid, -1);
    assert_eq!(st.actors[1].hex_turns, 0);
}

#[test]
fn test_g88_audit23_charm_original_side_and_per_caster_death_uncharm() {
    let mut bro1 = make_base_actor(11, 0, 4, 6);
    bro1["side"] = json!(1); // currently charmed to enemy side
    bro1["origSide"] = json!(0);
    bro1["charmT"] = json!(2);
    bro1["charmBy"] = json!(21); // charmed by Hexe A

    let mut bro2 = make_base_actor(12, 0, 5, 6);
    bro2["side"] = json!(1); // currently charmed to enemy side
    bro2["origSide"] = json!(0);
    bro2["charmT"] = json!(2);
    bro2["charmBy"] = json!(22); // charmed by Hexe B

    let hexe_a = make_base_actor(21, 1, 8, 6);
    let hexe_b = make_base_actor(22, 1, 9, 6);

    let mut st = parse_actors(vec![bro1, bro2, hexe_a, hexe_b], 8823);
    assert_eq!(st.actors[0].side, 1);
    assert_eq!(st.actors[0].orig_side, 0);
    assert_eq!(st.actors[0].charmed_by_uid, 2);
    assert_eq!(st.actors[1].charmed_by_uid, 3);

    // Kill Hexe A (uid 2): ONLY bro1 must uncharm back to orig_side=0; bro2 MUST stay charmed by Hexe B!
    st.actors[2].hp = 0;
    on_actor_killed(&mut st, None, 2, false);
    assert_eq!(st.actors[0].effects & EFF_CHARMED, 0, "bro1 charmed by dead Hexe A must uncharm");
    assert_eq!(st.actors[0].side, 0, "bro1 must return to orig_side 0");
    assert_ne!(st.actors[1].effects & EFF_CHARMED, 0, "bro2 charmed by live Hexe B must remain charmed");
    assert_eq!(st.actors[1].side, 1);
}

#[test]
fn test_g88_audit24_head_hunter_triggers_on_head_hit_and_live_stacks() {
    // 1. Live `hhSt` parsing restores `head_hunter_ready`
    let mut a_live = make_base_actor(1, 0, 5, 6);
    a_live["hasHH"] = json!(true);
    a_live["hhSt"] = json!(1);
    let e_live = make_base_actor(2, 1, 6, 6);
    let st_live = parse_actors(vec![a_live, e_live], 8824);
    assert_eq!(st_live.actors[0].head_hunter_ready, 1, "hhSt > 0 must restore head_hunter_ready");

    // 2. Combat trigger: hitting HEAD (h==true) arms head_hunter_ready; hitting BODY does NOT arm it;
    //    and once armed, next hit is forced to head and consumes head_hunter_ready!
    let mut a0 = make_base_actor(1, 0, 5, 6);
    a0["hasHH"] = json!(true);
    a0["msk"] = json!(200);
    a0["dMin"] = json!(15);
    a0["dMax"] = json!(15);
    let mut e1 = make_base_actor(2, 1, 6, 6);
    e1["mdef"] = json!(0);
    e1["hp"] = json!(300);
    e1["hpMax"] = json!(300);
    e1["bArm"] = json!(200);
    e1["bArmMax"] = json!(200);
    e1["hArm"] = json!(200);
    e1["hArmMax"] = json!(200);

    let mut st = parse_actors(vec![a0, e1], 88241);
    let mut p_head = AttackProfile::primary_of(&st.actors[0]);
    p_head.sec_flags |= SEC_FL_FORCE_HEAD;
    // Hit 1 (forced head): must arm head_hunter_ready = 1!
    assert!(execute_attack(&mut st, 0, 1, &p_head));
    assert_eq!(st.actors[0].head_hunter_ready, 1, "Head hit must arm head_hunter_ready");

    // Hit 2 (normal attack, NOT forced head): must force head hit (head armor drops, body armor untouched) and consume ready!
    let b_arm_before = st.actors[1].body_arm;
    let h_arm_before = st.actors[1].head_arm;
    let p_norm = AttackProfile::primary_of(&st.actors[0]);
    assert!(execute_attack(&mut st, 0, 1, &p_norm));
    assert_eq!(st.actors[1].body_arm, b_arm_before, "Armed Head Hunter must force head hit (body untouched)");
    assert!(st.actors[1].head_arm < h_arm_before, "Armed Head Hunter must damage head armor");
    assert_eq!(st.actors[0].head_hunter_ready, 0, "Consumed Head Hunter must reset to 0");
}

#[test]
fn test_g88_audit25_research_passive_used_flags_9l_berserk_bflow_kf_sanguinary() {
    let mut a0 = make_base_actor(1, 0, 5, 6);
    a0["has9L"] = json!(true);
    a0["nlUsed"] = json!(true);
    a0["hasBsk"] = json!(true);
    a0["bs"] = json!(1);
    a0["hasBFlow"] = json!(true);
    a0["bfUsed"] = json!(true);
    a0["hasKF"] = json!(true);
    a0["kfT"] = json!(2);
    a0["hasSng"] = json!(true);
    a0["sngU"] = json!(2);
    a0["wepM"] = json!(2); // Cleaver weapon required for Reforged Sanguinary
    a0["canAoe"] = json!(true);
    a0["msk"] = json!(200);
    a0["dMin"] = json!(100);
    a0["dMax"] = json!(100);
    a0["ap"] = json!(6);
    a0["fat"] = json!(40);

    let mut e1 = make_base_actor(2, 1, 6, 6);
    e1["hp"] = json!(10);
    e1["bArm"] = json!(0);
    e1["hArm"] = json!(0);
    e1["mdef"] = json!(0);
    let mut e2 = make_base_actor(3, 1, 5, 7);
    e2["hp"] = json!(10);
    e2["bArm"] = json!(0);
    e2["hArm"] = json!(0);
    e2["mdef"] = json!(0);

    let mut st = parse_actors(vec![a0, e1, e2], 8825);
    assert_eq!(st.actors[0].nine_lives_used, 1);
    assert_eq!(st.actors[0].berserk_spent, 1);
    assert_eq!(st.actors[0].battle_flow_spent, 1);
    assert_eq!(st.actors[0].kf_turns, 2);
    assert_eq!(st.actors[0].sanguinary_uses, 2);

    // 9L already spent -> lethal damage kills actor cleanly!
    let mut st_9l = st.fast_clone(1);
    st_9l.actors[0].hp = 0;
    assert!(!trigger_nine_lives_if_eligible(&mut st_9l, 0), "Spent Nine Lives must NOT trigger again");

    // Multi-kill single AOE skill (2 kills): Berserk & Battle Flow already spent -> no re-trigger;
    // Sanguinary MUST refund AP at most ONCE per skill execution (sngU 2 -> 1, NOT 2 -> 0!)
    let mut p = AttackProfile::primary_of(&st.actors[0]);
    p.is_aoe = true;
    p.ap_cost = 6;
    p.fat_cost = 20;
    p.fat_is_final = true;
    assert!(execute_attack(&mut st, 0, 1, &p));
    let mut p2 = p;
    p2.ap_cost = 0;
    p2.fat_cost = 0;
    p2.later_hit = true;
    assert!(execute_attack(&mut st, 0, 2, &p2));
    assert_eq!(st.actors[0].sanguinary_uses, 1, "Single AOE multi-kill must trigger Sanguinary at most ONCE (2 -> 1)");
    assert_eq!(st.actors[0].fat, 60, "Spent Battle Flow must NOT reduce fatigue on kill");
    assert_eq!(st.actors[0].ap, 3, "Spent Berserk must NOT add +4 AP on top of single Sanguinary (+3 AP)");
}

#[test]
fn test_g88_audit26_onslaught_hold_steady_round_tick_temp_lb_and_morale() {
    let mut officer = make_base_actor(1, 0, 5, 6);
    officer["skSlots"] = json!([
        ["actives.rf_onslaught", 7, 30, 0, 4, 0, 8, 100, 0, 0],
        ["actives.rf_hold_steady", 7, 30, 0, 4, 0, 8, 100, 0, 0]
    ]);
    officer["canHold"] = json!(true);
    let mut ally = make_base_actor(2, 0, 6, 6);
    ally["brav"] = json!(10); // low resolve so negative morale check drops morale
    let mut native_lb_ally = make_base_actor(3, 0, 5, 7);
    native_lb_ally["canLB"] = json!(true);
    let foe = make_base_actor(10, 1, 7, 6); // adjacent to ally (6,6) with empty space behind (8,6)

    let mut st = parse_actors(vec![officer, ally, native_lb_ally, foe], 8826);
    assert!(execute_company_order_rs(&mut st, 0, ORD_SUB_ONSLAUGHT));
    assert_eq!(st.onslaught_used[0], 1);
    assert_ne!(st.actors[1].effects & EFF_ONSLAUGHT, 0);
    assert_eq!(st.actors[1].onslaught_rounds, 2);
    assert_ne!(st.actors[1].perks2 & PERK2_ONSLAUGHT_TEMP_LB, 0);
    assert_eq!(st.actors[1].flags2 & FL2_HAS_LINE_BREAKER, 0, "Onslaught must NOT write native FL2_HAS_LINE_BREAKER");

    // Ally uses temporary Line Breaker once -> succeeds and consumes PERK2_ONSLAUGHT_TEMP_LB only!
    assert!(execute_line_breaker_rs(&mut st, 1, 3));
    assert_eq!(st.actors[1].perks2 & PERK2_ONSLAUGHT_TEMP_LB, 0, "Temp Line Breaker must be single-use");
    assert!(!execute_line_breaker_rs(&mut st, 1, 3));

    // Native Line Breaker holder keeps FL2_HAS_LINE_BREAKER even after Onslaught expires across 2 round boundaries!
    start_new_round(&mut st);
    assert_eq!(st.actors[2].onslaught_rounds, 1, "Onslaught must tick at round boundary");
    start_new_round(&mut st);
    assert_eq!(st.actors[2].onslaught_rounds, 0);
    assert_eq!(st.actors[2].effects & EFF_ONSLAUGHT, 0);
    assert_eq!(st.actors[2].perks2 & PERK2_ONSLAUGHT_TEMP_LB, 0);
    assert_ne!(st.actors[2].flags2 & FL2_HAS_LINE_BREAKER, 0, "Native FL2_HAS_LINE_BREAKER must NEVER be stripped");

    // Hold Steady does NOT grant blanket immunity to negative morale checks
    st.actors[0].ap = 9;
    st.actors[0].fat = 0;
    assert!(execute_hold_steady_rs(&mut st, 0));
    assert_ne!(st.actors[1].effects & EFF_HOLD_STEADY, 0);
    let mut dropped = false;
    for s in 1..=20u64 {
        let mut s_m = st.fast_clone(s);
        s_m.actors[1].brav = 1;
        s_m.actors[1].morale = MORALE_STEADY;
        check_morale_dir(&mut s_m, 1, -1, -80);
        if s_m.actors[1].morale < MORALE_STEADY {
            dropped = true;
            break;
        }
    }
    assert!(dropped, "EFF_HOLD_STEADY must NOT auto-return on negative morale checks");
}

#[test]
fn test_g88_audit27_bte_cheap_trick_sprint_wait_end_clear_and_once_per_turn() {
    let mut a0 = make_base_actor(1, 0, 5, 6);
    a0["skSlots"] = json!([
        ["actives.rf_between_the_eyes", 2, 10, 0, 0, 0, 8, 100, 0, 0],
        ["actives.rf_cheap_trick", 0, 10, 0, 0, 0, 8, 100, 0, 0],
        ["actives.rf_sprint", 0, 10, 0, 0, 0, 8, 100, 0, 0]
    ]);
    let foe = make_base_actor(2, 1, 6, 6);
    let mut st = parse_actors(vec![a0, foe], 8827);

    // Cheap Trick once per turn (even after cleared by Wait, cannot cast a 2nd time same turn!)
    assert!(execute_tactical_buff_rs(&mut st, 0, BUFF_SUB_CHEAP_TRICK));
    assert_ne!(st.actors[0].effects & EFF_CHEAP_TRICK, 0);
    assert_eq!(st.actors[0].cheap_trick_spent, 1);

    // Sprint cleared by executing any other active skill (Between the Eyes)
    assert!(execute_tactical_buff_rs(&mut st, 0, BUFF_SUB_SPRINT));
    assert_ne!(st.actors[0].effects & EFF_SPRINT, 0);
    assert!(execute_tactical_buff_rs(&mut st, 0, BUFF_SUB_BETWEEN_EYES));
    assert_eq!(st.actors[0].effects & EFF_SPRINT, 0, "Using another active skill must clear EFF_SPRINT");
    assert_ne!(st.actors[0].effects & EFF_BETWEEN_THE_EYES, 0);

    // Wait clears all three pending effects, yet cheap_trick_spent remains 1 for the turn
    assert!(execute_tactical_buff_rs(&mut st, 0, BUFF_SUB_SPRINT));
    wait_actor_turn(&mut st, 0);
    assert_eq!(st.actors[0].effects & (EFF_BETWEEN_THE_EYES | EFF_CHEAP_TRICK | EFF_SPRINT), 0, "Wait must clear BtE/CT/Sprint");
    assert!(!execute_tactical_buff_rs(&mut st, 0, BUFF_SUB_CHEAP_TRICK), "Cheap Trick must remain 1/turn after Wait");

    // On turn end, also cleared
    st.actors[0].effects |= EFF_BETWEEN_THE_EYES | EFF_CHEAP_TRICK | EFF_SPRINT;
    st.actors[0].is_turn_done = 1;
    st.actors[0].turn_started = 1;
    on_actor_turn_end(&mut st, 0);
    assert_eq!(st.actors[0].effects & (EFF_BETWEEN_THE_EYES | EFF_CHEAP_TRICK | EFF_SPRINT), 0, "Turn end must clear BtE/CT/Sprint");
}

#[test]
fn test_g88_audit28_rf_tempo_sword_only_dedup_carry_over_and_wait_keep() {
    // 1. Non-sword melee must NOT stack Tempo; sword melee in active turn MUST stack & deduplicate per (skill_seq, target)
    let mut a_mace = make_base_actor(1, 0, 5, 6);
    a_mace["hasTmp"] = json!(true);
    a_mace["wepM"] = json!(4); // Mace, NOT sword!
    a_mace["msk"] = json!(200);
    let mut e1 = make_base_actor(2, 1, 6, 6);
    e1["mdef"] = json!(0);
    e1["hp"] = json!(200);
    e1["hpMax"] = json!(200);
    let mut st_mace = parse_actors(vec![a_mace, e1.clone()], 8828);
    st_mace.active_uid = 0;
    let pm = AttackProfile::primary_of(&st_mace.actors[0]);
    assert!(execute_attack(&mut st_mace, 0, 1, &pm));
    assert_eq!(st_mace.actors[0].tempo_stacks, 0, "Non-sword weapon must NOT stack rf_tempo");

    // 2. Sword melee active turn stacks, Wait keeps fresh stacks while clearing carried-over stacks
    let mut a_sw = make_base_actor(1, 0, 5, 6);
    a_sw["hasTmp"] = json!(true);
    a_sw["wepM"] = json!(16); // Sword!
    a_sw["msk"] = json!(200);
    let mut st = parse_actors(vec![a_sw, e1], 88282);
    st.active_uid = 0;
    let ps = AttackProfile::primary_of(&st.actors[0]);
    assert!(execute_attack(&mut st, 0, 1, &ps));
    assert_eq!(st.actors[0].tempo_stacks, 1, "Sword active-turn attack must stack Tempo");
    assert_eq!(st.actors[0].tempo_carry_over, 0);

    // Wait keeps fresh this-turn stacks!
    wait_actor_turn(&mut st, 0);
    assert_eq!(st.actors[0].tempo_stacks, 1, "Wait must preserve fresh same-turn Tempo stacks");

    // Second attack after Wait stacks to 2 -> turn end marks carry-over (+15*2 init) -> next turn start locks +1 AP!
    st.active_uid = 0;
    st.actors[0].ap = 9;
    assert!(execute_attack(&mut st, 0, 1, &ps));
    assert_eq!(st.actors[0].tempo_stacks, 2);
    st.actors[0].is_turn_done = 1;
    st.actors[0].turn_started = 1;
    on_actor_turn_end(&mut st, 0);
    assert_eq!(st.actors[0].tempo_carry_over, 1);
    assert_eq!(st.actors[0].tempo_stacks, 2);
    // Next round & turn start resets wait_spent and locks AP bonus = floor(2 * 0.5) = 1
    start_new_round(&mut st);
    on_actor_turn_start(&mut st, 0);
    assert_eq!(st.actors[0].tempo_ap_bonus, 1);
    assert_eq!(st.actors[0].ap, 10);
    // Waiting NOW (with carry-over stacks) clears carried-over stacks!
    wait_actor_turn(&mut st, 0);
    assert_eq!(st.actors[0].tempo_stacks, 0, "Wait with carried-over Tempo must clear carried-over stacks");
}

#[test]
fn test_g88_audit29_pale_soul_strike_range12_dynamic_ap_and_unique_prey() {
    let mut hero = make_base_actor(1, 0, 4, 6);
    hero["canSStrike"] = json!(true);
    hero["skSlots"] = json!([["actives.pale_soul_strike", 4, 16, 1, 2, 0, 9, 100, 0, 0]]);
    hero["msk"] = json!(100);
    let mut e_adj = make_base_actor(2, 1, 5, 6); // d = 1
    e_adj["mdef"] = json!(10);
    let mut e_r2 = make_base_actor(3, 1, 6, 6); // d = 2
    e_r2["mdef"] = json!(10);

    let mut st = parse_actors(vec![hero, e_adj, e_r2], 8829);
    // Candidates include BOTH d=1 and d=2 (no bogus my_zoc>=1 && d==1 gate!)
    let cands = generate_candidates_rs(&st, 0, 32);
    assert!(cands.iter().any(|c| c.kind == PALE_SOUL_STRIKE_KIND && c.target_uid == 2), "Soul Strike must allow d=2 target");

    // Check close-range -15 hit penalty at d=1 without Polearm Mastery vs d=2
    let mut p_ss = AttackProfile::primary_of(&st.actors[0]);
    p_ss.is_soul_strike = true;
    p_ss.min_r = 1;
    p_ss.max_r = 2;
    let hc_d1 = calc_hitchance(&st, 0, 1, &p_ss);
    let hc_d2 = calc_hitchance(&st, 0, 2, &p_ss);
    assert_eq!(hc_d2 - hc_d1, 15, "Soul Strike at d=1 without Polearm Mastery must incur -15 hit penalty");

    // Hit e_r2 at d=2 -> costs dynamic 4 AP from slot and marks e_r2 as Prey
    st.actors[0].msk = 200;
    st.actors[0].r1_msk_unbaked = 200.0;
    assert!(execute_pale_soul_strike_rs(&mut st, 0, 2));
    assert_eq!(st.actors[0].ap, 5, "Dynamic 4 AP slot must spend 4 AP (9 -> 5)");
    assert_ne!(st.actors[2].effects & EFF_PALE_PREY, 0);
    assert_eq!(st.actors[2].prey_turns, 2);

    // Hit e_adj at d=1 -> MUST clear e_r2's old Prey so only 1 Prey exists globally!
    assert!(execute_pale_soul_strike_rs(&mut st, 0, 1));
    assert_ne!(st.actors[1].effects & EFF_PALE_PREY, 0);
    assert_eq!(st.actors[2].effects & EFF_PALE_PREY, 0, "Global unique Prey must clear old target");
    assert_eq!(st.actors[2].prey_turns, 0);
}

#[test]
fn test_g88_audit30_pale_soul_chain_and_bind_resource_and_threshold_gates() {
    let mut mentor = make_base_actor(1, 0, 4, 6);
    mentor["isChief"] = json!(true);
    mentor["canSChain"] = json!(true);
    mentor["canSBind"] = json!(true);
    let mut foe = make_base_actor(2, 1, 7, 6); // dist 3
    foe["isSoulCol"] = json!(true);
    foe["hp"] = json!(40);
    foe["hpMax"] = json!(100); // 40% HP

    // With sChainThr=30 -> 40% HP MUST be rejected; with sChainThr=50 -> MUST succeed!
    let p_thr30 = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "oath": 1, "g82Living": false,
        "canSChain": true, "sChainThr": 30, "canSBind": false, "sbUsed": false,
        "rootId": 1, "tq": [1, 2], "tiles": [],
        "corpses": [[5, 6, 140, 180, 0, 0, 1, 150, 180, 150, 180, 0, 0]],
        "actors": [mentor, foe]
    })
    .to_string();
    let (mut st30, _) = parse_live_public_json(&p_thr30, 8830).unwrap();
    assert!(!execute_pale_soul_chain_rs(&mut st30, 0, 1), "40% HP must fail when sChainThr=30");
    assert!(!execute_pale_soul_bind_rs(&mut st30, 0, (5 * 16 + 6) as i16), "Soul Bind must fail when canSBind=false");

    // Threshold 50 & canSChain=true & canSBind=true -> both succeed and Soul Bind spawns 9-AP elite!
    st30.soul_chain_thr = 50;
    assert!(execute_pale_soul_chain_rs(&mut st30, 0, 1), "40% HP must pass when sChainThr=50");
    assert_eq!(st30.soul_chain_marked_uid, 1);
    // Second chain fails because already marked
    assert!(!execute_pale_soul_chain_rs(&mut st30, 0, 1));

    st30.soul_bind_avail = 1;
    st30.actors[0].ap = 9;
    let ctile = (5 * 16 + 6) as i16;
    assert!(execute_pale_soul_bind_rs(&mut st30, 0, ctile));
    assert_eq!(st30.soul_bind_used, 1);
    assert_eq!(st30.n_actors, 3);
    assert_eq!(st30.actors[2].ap_max, 9, "Soul Bind summon must have 9-AP elite profile");
    assert_eq!(st30.actors[2].msk, 78);
    // Second Soul Bind must fail (1/battle)
    st30.corpse_tile[(6 * 16 + 6) as usize] = CORPSE_PRESENT | CORPSE_SOULBIND;
    assert!(!execute_pale_soul_bind_rs(&mut st30, 0, (6 * 16 + 6) as i16));
}

#[test]
fn test_g88_audit31_pale_tier_rot_regen_death_burst_and_first_strike() {
    // 1. 10% rot_regen stacks independently with 8% pale_ud_regenerative = 18% total!
    let mut ud = make_base_actor(1, 0, 5, 6);
    ud["isUd"] = json!(true);
    ud["hasPReg"] = json!(true);
    ud["isRotReg"] = json!(true);
    ud["isDBurst"] = json!(true);
    ud["isFirstS"] = json!(true);
    ud["hp"] = json!(50);
    ud["hpMax"] = json!(100);
    ud["msk"] = json!(200);
    let mut foe = make_base_actor(2, 1, 6, 6);
    foe["hp"] = json!(40); // < 50% HP!
    foe["hpMax"] = json!(100);
    foe["bArm"] = json!(100);
    foe["hArm"] = json!(100);
    foe["mdef"] = json!(0);
    foe["turnDone"] = json!(0);
    let mut foe2 = make_base_actor(3, 1, 7, 6); // dist 2 from ud (inside 2-hex death burst!)
    foe2["hp"] = json!(100);
    foe2["bArm"] = json!(50);

    let mut st = parse_actors(vec![ud, foe, foe2], 8831);
    on_actor_turn_start(&mut st, 0);
    assert_eq!(st.actors[0].hp, 68, "10% pale_rot_regen + 8% pale_ud_regenerative must heal +18 HP (50 -> 68)");

    // 2. First Strike: +25% damage vs unacted target AND 100% forced head hit when target HP < 50%!
    let p_fs = AttackProfile::primary_of(&st.actors[0]);
    let mut st_no_fs = st.fast_clone(1);
    st_no_fs.actors[0].effects &= !EFF_PALE_FIRST_STRIKE;
    let (ehp_fs, _) = expected_damage_against(&st, 0, 1, &p_fs);
    let (ehp_no, _) = expected_damage_against(&st_no_fs, 0, 1, &p_fs);
    assert!(ehp_fs > ehp_no * 1.20, "First Strike must boost damage vs unacted target (+25%)");
    let b_before = st.actors[1].body_arm;
    let h_before = st.actors[1].head_arm;
    assert!(execute_attack(&mut st, 0, 1, &p_fs));
    assert_eq!(st.actors[1].body_arm, b_before, "First Strike vs <50% HP must force 100% head hit");
    assert!(st.actors[1].head_arm < h_before);

    // 3. Death Burst: dying spawns corpse then immediately explodes 2-hex AoE and consumes corpse!
    let ud_tile = st.actors[0].tile as usize;
    let f2_hp_before = st.actors[2].hp;
    let f2_arm_before = st.actors[2].body_arm;
    st.actors[0].hp = 0;
    on_actor_killed(&mut st, Some(1), 0, false);
    assert_eq!(st.actors[0].death_burst_used, 1);
    assert_eq!(st.corpse_tile[ud_tile], 0, "Death Burst must consume its own corpse");
    assert!(st.actors[2].hp < f2_hp_before || st.actors[2].body_arm < f2_arm_before, "Death Burst must hit 2-hex enemy");
}

#[test]
fn test_g88_audit32_rf_bleeding_real_stacks_mult_malus_and_threshold_morale() {
    // 1. Real Stacks + Hold Out (0.5x) + Hyena Potion (0.5x) + Bleeder (2.0x) + exact floor(stacks * mult)
    let mut a0 = make_base_actor(1, 0, 5, 6);
    a0["bleedSt"] = json!(10);
    a0["hp"] = json!(100);
    a0["hpMax"] = json!(100);
    a0["init"] = json!(100);
    a0["brav"] = json!(100);
    a0["hasHOut"] = json!(true); // 0.5x -> floor(10 * 0.5) = 5 dmg! (NOT 50 from bogus 5x!)
    let mut ally = make_base_actor(2, 0, 6, 6);
    ally["skSlots"] = json!([["actives.bandage_ally", 4, 10, 1, 1, 0, 8, 100, 0, 0]]);
    let foe = make_base_actor(3, 1, 10, 6);

    let mut st = parse_actors(vec![a0, ally, foe], 8832);
    assert_eq!(st.actors[0].bleed_stacks, 10);
    assert!((st.actors[0].rf_bleeding_mult() - 0.5).abs() < 1e-4);
    // Malus = min(0.50, 2.0 * 10 / 100) * 0.5 = 0.10 -> multiplier = 0.90 (init=90, brav=90)
    assert!((st.actors[0].bleed_malus_mult() - 0.90).abs() < 1e-4);

    // Bandage candidate allowed on single-object 10-stack bleeder when dmg >= 6 (test without Hold Out -> 10 dmg)
    let mut st_bd = st.fast_clone(1);
    st_bd.actors[0].perks &= !PERK_HOLD_OUT;
    let cands_ally = generate_candidates_rs(&st_bd, 1, 32);
    assert!(cands_ally.iter().any(|c| c.kind == ALLY_RESCUE_KIND && c.dest_tile == RESC_SUB_BANDAGE && c.target_uid == 0), "Bandage must fire on multi-stack single-object bleed");

    // Tick bleeding once at turn end: deals exact floor(10 * 0.5) = 5 dmg and does NOT auto-clear after 2 turns!
    st.actors[0].is_turn_done = 1;
    st.actors[0].turn_started = 1;
    on_actor_turn_end(&mut st, 0);
    assert_eq!(st.actors[0].hp, 95, "Bleeding must deal floor(10 * 0.5) = 5 dmg");
    assert_eq!(st.actors[0].bleed_stacks, 10, "Reforged bleeding stacks persist until bandaged");
    // Second tick attempt in same round returns true (alive) and must NOT deal damage a second time!
    st.actors[0].bleed_ticked_round = st.round;
    assert!(tick_rf_bleeding_once(&mut st, 0));
    assert_eq!(st.actors[0].hp, 95, "Bleeding must tick at most once per round");

    // With Hold Out + Hyena Potion (0.25x) and 1 stack: floor(1 * 0.25) = 0 dmg (no bogus 1-dmg floor!)
    let mut st_zero = st.fast_clone(2);
    st_zero.actors[0].bleed_stacks = 1;
    st_zero.actors[0].effects2 |= EFF2_HYENA_POTION;
    st_zero.actors[0].bleed_ticked_round = 0;
    st_zero.actors[0].hp = 100;
    tick_rf_bleeding_once(&mut st_zero, 0);
    assert_eq!(st_zero.actors[0].hp, 100, "floor(1 * 0.25) must deal 0 dmg (no forced 1-dmg floor)");
}

#[test]
fn test_g88_audit33_rf_gouge_no_plus5_close_pen_cleaver_bleed_and_injury() {
    let mut a_no_mast = make_base_actor(1, 0, 5, 6);
    a_no_mast["skSlots"] = json!([["actives.rf_gouge", 5, 18, 1, 2, 0, 9, 100, 100, 25]]);
    a_no_mast["msk"] = json!(80);
    a_no_mast["dMin"] = json!(50);
    a_no_mast["dMax"] = json!(50);
    let mut e_d1 = make_base_actor(2, 1, 6, 6); // d = 1
    e_d1["mdef"] = json!(10);
    e_d1["bArm"] = json!(0);
    e_d1["hArm"] = json!(0);
    e_d1["hp"] = json!(200);
    e_d1["hpMax"] = json!(200);
    let mut e_d2 = make_base_actor(3, 1, 7, 6); // d = 2
    e_d2["mdef"] = json!(10);
    e_d2["bArm"] = json!(0);
    e_d2["hArm"] = json!(0);
    e_d2["hp"] = json!(200);
    e_d2["hpMax"] = json!(200);

    let mut st = parse_actors(vec![a_no_mast, e_d1, e_d2], 8833);
    let p_g = AttackProfile::secondary_of(&st.actors[0]).expect("rf_gouge slot");
    assert_ne!(p_g.sec_flags & SEC_FL_GOUGE, 0, "rf_gouge must use standalone SEC_FL_GOUGE");
    assert_eq!(p_g.sec_flags & SEC_FL_BLEED_GASH, 0, "rf_gouge must be split from SEC_FL_BLEED_GASH");
    assert_eq!(p_g.hit_bonus, 0, "rf_gouge must NOT receive bogus +5 hit bonus");

    // Close penalty -15 at d=1 without Cleaver Mastery vs d=2
    let hc_d1 = calc_hitchance(&st, 0, 1, &p_g);
    let hc_d2 = calc_hitchance(&st, 0, 2, &p_g);
    assert_eq!(hc_d2 - hc_d1, 15, "rf_gouge at d=1 without Cleaver Mastery must incur -15 hit penalty");

    // Hit without Cleaver Mastery applies exact 3 bleed stacks
    st.actors[0].msk = 200;
    st.actors[0].r1_msk_unbaked = 200.0;
    assert!(execute_attack(&mut st, 0, 2, &p_g));
    assert_eq!(st.actors[2].bleed_stacks, 3, "rf_gouge without Cleaver Mastery must apply 3 bleed stacks");

    // Hit WITH Cleaver Mastery applies exact 4 bleed stacks (NOT 5!) and has no -15 close penalty
    st.actors[0].perks |= PERK_MAST_CLEAVER;
    st.actors[0].ap = 9;
    st.actors[0].fat = 0;
    let hc_d1_m = calc_hitchance(&st, 0, 1, &p_g);
    let hc_d2_m = calc_hitchance(&st, 0, 2, &p_g);
    assert_eq!(hc_d1_m, hc_d2_m, "Cleaver Mastery removes rf_gouge d=1 penalty");
    assert!(execute_attack(&mut st, 0, 1, &p_g));
    assert_eq!(st.actors[1].bleed_stacks, 4, "rf_gouge with Cleaver Mastery must apply exact 4 bleed stacks");
}

#[test]
fn test_g88_audit34_devastating_blow_sweep_shockwave_on_miss_no_shield_break_and_cd() {
    let mut hero = make_base_actor(1, 0, 5, 6);
    hero["skSlots"] = json!([
        ["actives.bgp_devastating_blow", 6, 35, 1, 1, 0, 9, 140, 125, 40],
        ["actives.bgp_devastating_sweep", 6, 35, 1, 1, 0, 11, 140, 125, 40]
    ]);
    hero["msk"] = json!(1); // force MISS to verify shockwave fires even on miss!
    let mut e_front = make_base_actor(2, 1, 6, 6);
    e_front["hasSh"] = json!(true);
    e_front["shC"] = json!(40);
    e_front["isSW"] = json!(true);
    e_front["mdef"] = json!(200);
    let mut e_behind = make_base_actor(3, 1, 7, 6); // directly behind e_front -> in shockwave 3-behind fan!
    e_behind["isSW"] = json!(true);
    let mut ally_flank = make_base_actor(4, 0, 5, 7); // adjacent flank ally -> sweep MUST NOT hurt ally!
    ally_flank["hp"] = json!(100);

    let mut st = parse_actors(vec![hero, e_front, e_behind, ally_flank], 8834);
    let p_db = AttackProfile::secondary_of(&st.actors[0]).expect("bgp_devastating_blow");
    assert_ne!(p_db.sec_flags & SEC_FL_DEVASTATING_BLOW, 0);
    assert_eq!(p_db.sec_flags & SEC_FL_SHIELD_BREAK, 0, "Must NOT carry throw_spear SEC_FL_SHIELD_BREAK");

    // 1. Single-target Devastating Blow on Round 1 (even on MISS!):
    //    - Shield durability NOT reduced by bogus 32;
    //    - Sets shared cooldown devastating_cd_until = 1 + 2 = 3 (usable again on Round 4);
    //    - Shockwave clears Shieldwall & knocks/stuns/staggers e_front and e_behind!
    let mut p_miss = p_db;
    p_miss.hit_bonus = -200;
    assert!(execute_attack(&mut st, 0, 1, &p_miss));
    assert_eq!(st.actors[1].sh_cond, 40, "Devastating Blow must NOT apply bogus 32 shield durability damage");
    assert_eq!(st.actors[0].devastating_cd_until, 3, "R1 use must set shared cooldown until R3 (ready on R4)");
    assert_eq!(st.actors[1].effects & EFF_SHIELDWALL, 0, "Shockwave must strip Shieldwall before displacement");
    assert_ne!(st.actors[1].effects & (EFF_STUNNED | EFF_STAGGERED), 0, "Shockwave on miss must still stun/stagger center foe");
    assert_ne!(st.actors[2].effects & (EFF_STUNNED | EFF_STAGGERED), 0, "Shockwave on miss must still stun/stagger behind foe");

    // 2. Shared cooldown blocks BOTH Devastating Blow AND Devastating Sweep on R1..R3, re-enables on R4!
    st.actors[0].ap = 9;
    st.actors[0].fat = 0;
    st.round = 3;
    let t1_r3 = st.actors[1].tile;
    assert!(!execute_devastating_sweep_rs(&mut st, 0, t1_r3), "Sweep blocked on R3 by shared CD");
    st.round = 4;
    // Move e_front back adjacent to hero for sweep test
    let t_adj = (6 * 16 + 6) as i16;
    if st.occ_actor[t_adj as usize] < 0 {
        let cur_t = st.actors[1].tile as usize;
        st.occ_actor[cur_t] = -1;
        st.actors[1].tile = t_adj;
        st.occ_actor[t_adj as usize] = 1;
    }
    st.actors[0].msk = 200;
    st.actors[0].r1_msk_unbaked = 200.0;
    assert!(execute_devastating_sweep_rs(&mut st, 0, t_adj), "Sweep must unlock on R4");
    assert_eq!(st.actors[3].hp, 100, "Devastating Sweep must NEVER hit friendly flank allies");
    assert_eq!(st.actors[0].devastating_cd_until, 6, "R4 Sweep must set shared CD to R6");
}

#[test]
fn test_g88_audit35_rf_deep_impact_dynamic_five_stat_decay_until_turn_end() {
    let mut a0 = make_base_actor(1, 0, 5, 6);
    a0["skSlots"] = json!([["actives.rf_deep_impact", 6, 20, 1, 1, 0, 9, 100, 100, 50]]);
    a0["msk"] = json!(200);
    a0["dMin"] = json!(20);
    a0["dMax"] = json!(20);
    let mut e1 = make_base_actor(2, 1, 6, 6);
    e1["hp"] = json!(100);
    e1["hpMax"] = json!(100);
    e1["bArm"] = json!(0);
    e1["hArm"] = json!(0);
    e1["msk"] = json!(80);
    e1["rsk"] = json!(80);
    e1["mdef"] = json!(20);
    e1["rdef"] = json!(20);

    let mut st = parse_actors(vec![a0, e1], 8835);
    let p_di = AttackProfile::secondary_of(&st.actors[0]).expect("rf_deep_impact");
    assert_ne!(p_di.sec_flags & SEC_FL_DEEP_IMPACT, 0);

    let p_foe = AttackProfile::primary_of(&st.actors[1]);
    let (ehp_before, _) = expected_damage_against(&st, 1, 0, &p_foe);

    // Hit for 20 HP -> rem_hp=80 -> new_mult = max(0.50, 1.0 - 20/80) = 0.75 (75%)!
    assert!(execute_attack(&mut st, 0, 1, &p_di));
    assert_ne!(st.actors[1].effects & EFF_DEEP_IMPACT, 0);
    assert!(st.actors[1].deep_impact_pct <= 80 && st.actors[1].deep_impact_pct >= 50, "deep_impact_pct={}", st.actors[1].deep_impact_pct);
    // All 5 stats multiplied: MSk, RSk, MDef, RDef, Total Damage
    assert!(st.actors[1].effective_msk() < 75);
    assert!(st.actors[1].effective_rsk() < 75);
    assert!(st.actors[1].effective_mdef(0) < 18);
    assert!(st.actors[1].effective_rdef(0) < 18);
    let (ehp_after, _) = expected_damage_against(&st, 1, 0, &p_foe);
    assert!(ehp_after < ehp_before * 0.85, "Deep Impact must scale damage (before={ehp_before}, after={ehp_after})");

    // Persists through target turn start, cleared at target turn end!
    on_actor_turn_start(&mut st, 1);
    assert_ne!(st.actors[1].effects & EFF_DEEP_IMPACT, 0, "Deep Impact must persist through turn start");
    st.actors[1].is_turn_done = 1;
    on_actor_turn_end(&mut st, 1);
    assert_eq!(st.actors[1].effects & EFF_DEEP_IMPACT, 0, "Deep Impact must clear at target turn end");
    assert_eq!(st.actors[1].deep_impact_pct, 100);
}

#[test]
fn test_g88_audit36_rf_flaming_arrows_zero_hp_aoe_morale_and_fire_tile() {
    let mut archer = make_base_actor(1, 0, 2, 6);
    archer["isRng"] = json!(true);
    archer["isBow"] = json!(true);
    archer["ammo"] = json!(10);
    archer["rsk"] = json!(200);
    archer["dMin"] = json!(20);
    archer["dMax"] = json!(20);
    archer["dirM"] = json!(0.0); // 0 direct damage -> guarantees 0 HP damage against thick armor!
    archer["skSlots"] = json!([["actives.rf_flaming_arrows", 4, 20, 2, 7, 0, 13, 100, 100, 0]]);

    let mut e_main = make_base_actor(2, 1, 6, 6);
    e_main["bArm"] = json!(300);
    e_main["bArmMax"] = json!(300);
    e_main["hArm"] = json!(300);
    e_main["hArmMax"] = json!(300);
    e_main["hp"] = json!(50);
    e_main["hpMax"] = json!(100);
    e_main["brav"] = json!(1); // low resolve so morale check drops cleanly
    e_main["rdef"] = json!(0);

    let mut e_adj = make_base_actor(3, 1, 7, 6); // neighbor of e_main!
    e_adj["hp"] = json!(50);
    e_adj["hpMax"] = json!(100);
    e_adj["brav"] = json!(1);

    let st_base = parse_actors(vec![archer, e_main, e_adj], 8836);
    let p_fa = AttackProfile::secondary_of(&st_base.actors[0]).expect("rf_flaming_arrows");
    assert_ne!(p_fa.sec_flags & SEC_FL_FLAMING_ARROWS, 0);

    let main_tile = st_base.actors[1].tile as usize;
    let mut main_dropped = false;
    let mut adj_dropped = false;
    for seed in 1..=10u64 {
        let mut st = st_base.fast_clone(seed);
        assert!(execute_attack(&mut st, 0, 1, &p_fa));
        // 0 HP damage dealt, yet target tile is ignited for 2 rounds AND main + adjacent enemy received morale check!
        assert_eq!(st.actors[1].hp, 50, "0 direct dmg vs 300 armor must deal 0 HP dmg");
        assert_eq!(st.fire_tile_turns[main_tile], 2, "Flaming Arrows must ignite target tile for 2 rounds even at 0 HP dmg");
        if st.actors[1].morale < MORALE_STEADY { main_dropped = true; }
        if st.actors[2].morale < MORALE_STEADY { adj_dropped = true; }
    }
    assert!(main_dropped, "Main target must take morale check on 0-HP armor hit");
    assert!(adj_dropped, "Adjacent enemy must take AoE morale check on 0-HP armor hit");
}

#[test]
fn test_g88_audit37_rf_cover_ally_bidirectional_binding_minus15_and_unlink() {
    let mut tank = make_base_actor(1, 0, 5, 6);
    tank["hasSh"] = json!(true);
    tank["canCov"] = json!(true);
    tank["msk"] = json!(75);
    tank["rsk"] = json!(60);
    tank["mdef"] = json!(25);
    tank["rdef"] = json!(25);
    let ally = make_base_actor(2, 0, 6, 6);
    let foe = make_base_actor(3, 1, 7, 6);

    let mut st = parse_actors(vec![tank, ally, foe], 8837);
    let msk0 = st.actors[0].effective_msk();
    let rsk0 = st.actors[0].effective_rsk();
    let mdef0 = st.actors[0].effective_mdef(0);
    let rdef0 = st.actors[0].effective_rdef(0);
    let init1_0 = st.actors[1].effective_initiative();

    assert!(execute_cover_ally_rs(&mut st, 0, 1));
    assert_eq!(st.actors[0].cover_ally_uid, 1);
    assert_eq!(st.actors[1].covered_by_uid, 0);
    assert_ne!(st.actors[0].effects2 & EFF2_COVERING_ALLY, 0);
    assert_ne!(st.actors[1].effects & EFF_COVERED_BY_ALLY, 0);
    assert_eq!(st.actors[1].move_under_cover_ready, 1, "Covered ally must immediately unlock move_under_cover_ready");

    // Provider suffers exact -15 to all 4 combat stats (comparing at same post-cast fatigue to isolate shield fatigue penalty); ally gets +5000 initiative!
    let mut ctrl = st.actors[0];
    ctrl.effects2 &= !EFF2_COVERING_ALLY;
    assert_eq!(msk0 - st.actors[0].effective_msk(), 15);
    assert_eq!(rsk0 - st.actors[0].effective_rsk(), 15);
    assert_eq!(ctrl.effective_mdef(0) - st.actors[0].effective_mdef(0), 15);
    assert_eq!(ctrl.effective_rdef(0) - st.actors[0].effective_rdef(0), 15);
    assert!(mdef0 > ctrl.effective_mdef(0) && rdef0 > ctrl.effective_rdef(0));
    assert!(st.actors[1].effective_initiative() >= init1_0 + 4900.0);

    // Next turn start of provider unlinks BOTH sides cleanly
    let mut st_turn = st.fast_clone(1);
    on_actor_turn_start(&mut st_turn, 0);
    assert_eq!(st_turn.actors[0].effects2 & EFF2_COVERING_ALLY, 0);
    assert_eq!(st_turn.actors[1].effects & EFF_COVERED_BY_ALLY, 0);
    assert_eq!(st_turn.actors[1].move_under_cover_ready, 0);
    assert_eq!(st_turn.actors[0].cover_ally_uid, -1);

    // Shield break on provider also unlinks BOTH sides cleanly
    let mut st_sh = st.fast_clone(2);
    st_sh.actors[0].flags &= !FL_HAS_SHIELD;
    validate_cover_ally_links(&mut st_sh, 0);
    assert_eq!(st_sh.actors[0].effects2 & EFF2_COVERING_ALLY, 0);
    assert_eq!(st_sh.actors[1].effects & EFF_COVERED_BY_ALLY, 0);
}

#[test]
fn test_g88_audit38_passing_step_gain_ground_move_under_cover_standing_tile_cost() {
    // Standing tile (5,6) is FLAT (level 0, bad=0 -> 2 AP / 4 Fat);
    // Destination tile (6,6) is SWAMP + UPHILL (level 1, bad=2 -> 5 AP / 10 Fat if erroneously billed from dest!).
    // All 3 displacement skills MUST bill from standing tile (5,6) with dl = 0!
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2],
        "tiles": [[6, 6, 1, 2, 0, 0, 0]],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 40, "mdef": 10, "rdef": 10, "init": 100,
                "dMin": 40, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "mvC": [2, 4, 3, 6, 4, 8],
                "canPass": true,
                "skSlots": [
                    ["actives.rf_gain_ground", 0, 4, 1, 1, 0, 8, 100, 0, 0],
                    ["actives.rf_passing_step", 0, 6, 1, 1, 0, 8, 100, 0, 0],
                    ["actives.rf_move_under_cover", 2, 4, 1, 1, 0, 8, 100, 0, 0]
                ]
            },
            {
                "id": 2, "side": 1, "x": 7, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 40, "mdef": 10, "rdef": 10, "init": 100,
                "dMin": 40, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (base, _) = parse_live_public_json(&payload, 8838).unwrap();
    let dest = (6 * 16 + 6) as i16;
    let cand = CandidateAction { kind: PASSING_STEP_KIND, slot_idx: -1, dest_tile: dest, target_uid: -1, prio_q: 91 };

    // 1. Gain Ground: standing flat (2/4) -> max(0, 2-2)=0 AP, 4 Fat
    let mut s_gg = base.fast_clone(1);
    s_gg.actors[0].passing_step_ready = 0;
    s_gg.actors[0].add_gain_ground_tile(dest);
    assert_eq!(execute_candidate_rs(&mut s_gg, 0, &cand, 0), 1);
    assert_eq!(s_gg.actors[0].tile, dest);
    assert_eq!((s_gg.actors[0].ap, s_gg.actors[0].fat), (9, 4), "Gain Ground must bill standing tile (0 AP / 4 Fat)");

    // 2. Passing Step: standing flat (2/4) -> max(0, 2-2)=0 AP, 4+2=6 Fat
    let mut s_ps = base.fast_clone(2);
    s_ps.actors[0].passing_step_ready = 1;
    assert_eq!(execute_candidate_rs(&mut s_ps, 0, &cand, 0), 1);
    assert_eq!(s_ps.actors[0].tile, dest);
    assert_eq!((s_ps.actors[0].ap, s_ps.actors[0].fat), (9, 6), "Passing Step must bill standing tile (0 AP / 6 Fat)");

    // 3. Move Under Cover: standing flat (2/4) -> 2 AP, 4 Fat
    let mut s_mc = base.fast_clone(3);
    s_mc.actors[0].passing_step_ready = 0;
    s_mc.actors[0].move_under_cover_ready = 1;
    s_mc.actors[0].effects |= EFF_COVERED_BY_ALLY;
    assert_eq!(execute_candidate_rs(&mut s_mc, 0, &cand, 0), 1);
    assert_eq!(s_mc.actors[0].tile, dest);
    assert_eq!((s_mc.actors[0].ap, s_mc.actors[0].fat), (7, 4), "Move Under Cover must bill standing tile (2 AP / 4 Fat)");
}

#[test]
fn test_g88_audit39_gain_ground_per_actor_multi_tile_and_passing_step_cutting() {
    let mut a0 = make_base_actor(1, 0, 5, 6);
    a0["skSlots"] = json!([["actives.rf_gain_ground", 0, 4, 1, 1, 0, 8, 100, 0, 0]]);
    a0["canPass"] = json!(true);
    a0["wepM"] = json!(16); // Sword (cutting)
    a0["msk"] = json!(200);
    a0["dMin"] = json!(100);
    a0["dMax"] = json!(100);
    let mut ally = make_base_actor(2, 0, 4, 6);
    ally["skSlots"] = json!([["actives.rf_gain_ground", 0, 4, 1, 1, 0, 8, 100, 0, 0]]);
    let mut e1 = make_base_actor(3, 1, 6, 6);
    e1["hp"] = json!(10);
    e1["bArm"] = json!(0);
    e1["hArm"] = json!(0);
    e1["mdef"] = json!(0);
    let mut e2 = make_base_actor(4, 1, 5, 7);
    e2["hp"] = json!(10);
    e2["bArm"] = json!(0);
    e2["hArm"] = json!(0);
    e2["mdef"] = json!(0);

    let mut st = parse_actors(vec![a0, ally, e1, e2], 8839);
    let t_e1 = st.actors[2].tile;
    let t_e2 = st.actors[3].tile;
    st.active_uid = 0;

    // Actor 0 double-kills e1 and e2 in its own active turn -> BOTH vacated tiles preserved for actor 0, NONE for ally!
    let mut p = AttackProfile::primary_of(&st.actors[0]);
    p.is_aoe = true;
    assert!(execute_attack(&mut st, 0, 2, &p));
    let mut p2 = p;
    p2.ap_cost = 0;
    p2.fat_cost = 0;
    p2.later_hit = true;
    assert!(execute_attack(&mut st, 0, 3, &p2));
    assert!(st.actors[0].has_gain_ground_tile(t_e1), "Killer must retain 1st vacated tile");
    assert!(st.actors[0].has_gain_ground_tile(t_e2), "Killer must retain 2nd vacated tile (multi-tile)");
    assert_eq!(st.actors[1].n_gain_ground_tiles, 0, "Other ally must NOT inherit actor 0's kill tiles");
    assert_eq!(st.actors[0].passing_step_ready, 1, "Cutting sword melee attack must arm passing_step_ready");

    // Non-cutting weapon (Hammer, wepM=8) MUST NOT arm passing_step_ready!
    let mut a_ham = make_base_actor(10, 0, 5, 6);
    a_ham["canPass"] = json!(true);
    a_ham["wepM"] = json!(8); // Hammer (blunt, non-cutting)
    a_ham["msk"] = json!(200);
    let mut e3 = make_base_actor(11, 1, 6, 6);
    e3["mdef"] = json!(0);
    let mut st_h = parse_actors(vec![a_ham, e3], 88392);
    st_h.active_uid = 0;
    let ph = AttackProfile::primary_of(&st_h.actors[0]);
    assert!(execute_attack(&mut st_h, 0, 1, &ph));
    assert_eq!(st_h.actors[0].passing_step_ready, 0, "Non-cutting blunt hammer must NOT arm passing_step_ready");
}

#[test]
fn test_g88_audit40_rf_hook_shield_linked_wall_75pct_refund_and_skill_clear() {
    let mut axeman = make_base_actor(1, 0, 4, 6);
    axeman["skSlots"] = json!([["actives.rf_hook_shield", 3, 25, 1, 2, 0, 9, 100, 0, 0]]);
    axeman["pMaxR"] = json!(2);
    axeman["msk"] = json!(200);
    axeman["ap"] = json!(9);

    let mut e_solo = make_base_actor(2, 1, 6, 6); // dist 2, solo shieldwall + riposte + 20 shM
    e_solo["hasSh"] = json!(true);
    e_solo["shM"] = json!(20);
    e_solo["shR"] = json!(20);
    e_solo["isSW"] = json!(true);
    e_solo["isRip"] = json!(true);
    e_solo["mdef"] = json!(0);

    let mut e_link1 = make_base_actor(3, 1, 4, 5); // dist 1 from axeman, linked shieldwall with e_link2 (NOT adjacent to e_solo!)
    e_link1["hasSh"] = json!(true);
    e_link1["isSW"] = json!(true);
    let mut e_link2 = make_base_actor(4, 1, 3, 5); // adjacent to e_link1, dist 3 from e_solo!
    e_link2["hasSh"] = json!(true);
    e_link2["isSW"] = json!(true);

    let mut st = parse_actors(vec![axeman, e_solo, e_link1, e_link2], 8840);
    // 1. Linked shieldwall MUST be rejected
    assert!(has_linked_shieldwall(&st, 2));
    assert!(!execute_hook_shield_rs(&mut st, 0, 2), "Linked shieldwall target must be rejected");

    // 2. 1st hook on solo shieldwall at d=2 strips Shieldwall ONLY (still not hooked), spends 3 AP (9 -> 6)
    assert!(execute_hook_shield_rs(&mut st, 0, 1), "Hook Shield at d=2 must succeed");
    assert_eq!(st.actors[1].effects & EFF_SHIELDWALL, 0, "1st hook strips solo Shieldwall");
    assert_eq!(st.actors[1].effects & EFF_HOOKED_SHIELD, 0);
    assert_eq!(st.actors[0].ap, 6);

    // 3. 2nd consecutive hit on SAME target applies EFF_HOOKED_SHIELD, strips Riposte, reduces shield def by 75% (20 -> 5), AND refunds 3 AP (6 -> 3 -> 6)!
    assert!(execute_hook_shield_rs(&mut st, 0, 1));
    assert_ne!(st.actors[1].effects & EFF_HOOKED_SHIELD, 0);
    assert_eq!(st.actors[1].effects & EFF_RIPOSTE, 0, "Hooked Shield must strip Riposte");
    assert_eq!(st.actors[1].shield_live_def().0, 5, "Hooked Shield must reduce shield def by 75% (20 - 15 = 5)");
    assert_eq!(st.actors[0].ap, 6, "2nd consecutive hook hit on same target must refund AP once");
    assert_eq!(st.actors[0].hook_ap_refund_used, 1);

    // 4. Already hooked target MUST be rejected
    assert!(!execute_hook_shield_rs(&mut st, 0, 1), "Already hooked target must be rejected");

    // 5. Using ANY active skill clears EFF_HOOKED_SHIELD on the hooked target!
    on_actor_used_active_skill(&mut st, 1, false);
    assert_eq!(st.actors[1].effects & EFF_HOOKED_SHIELD, 0, "Using any skill must clear EFF_HOOKED_SHIELD");
}

#[test]
fn test_g88_audit41_rf_pummel_allows_attack_and_stagger_when_knockback_blocked() {
    // Wall off all tiles behind target e1 (6,6) so `has_valid_knockback_dest` is FALSE!
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2],
        "tiles": [
            [7, 5, 0, 0, 1, 0, 0],
            [7, 6, 0, 0, 1, 0, 0],
            [7, 7, 0, 0, 1, 0, 0],
            [6, 5, 0, 0, 1, 0, 0],
            [6, 7, 0, 0, 1, 0, 0]
        ],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 200, "rsk": 40, "mdef": 10, "rdef": 10, "init": 100,
                "dMin": 25, "dMax": 25, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "canPummel": true, "canKB": true
            },
            {
                "id": 2, "side": 1, "x": 6, "y": 6, "hp": 120, "hpMax": 120,
                "bArm": 0, "bArmMax": 1, "hArm": 0, "hArmMax": 1,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 70, "rsk": 40, "mdef": 0, "rdef": 0, "init": 100,
                "dMin": 25, "dMax": 25, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 8841).unwrap();
    assert!(!has_valid_knockback_dest(&st, st.actors[0].tile, st.actors[1].tile), "Knockback must be completely blocked");

    // Candidate generation MUST still emit kind=9 Pummel!
    let cands = generate_candidates_rs(&st, 0, 32);
    assert!(cands.iter().any(|c| c.kind == 9 && c.target_uid == 1), "Pummel must be generated even when knockback is blocked");

    // Execution MUST succeed, deal damage, and apply EFF_STAGGERED!
    let c_pum = CandidateAction { kind: 9, slot_idx: -1, dest_tile: st.actors[0].tile, target_uid: 1, prio_q: 87 };
    assert_eq!(execute_candidate_rs(&mut st, 0, &c_pum, 0), 1);
    assert!(st.actors[1].hp < 120, "Blocked Pummel must still strike target");
    assert_ne!(st.actors[1].effects & EFF_STAGGERED, 0, "Blocked Pummel must still apply Stagger");
}

#[test]
fn test_g88_audit42_bgp_feint_beast_only_dist12_guard_mdef_and_cross_round_haste() {
    let mut ranger = make_base_actor(1, 0, 5, 6);
    ranger["skSlots"] = json!([["actives.bgp_feint", 3, 15, 1, 2, 0, 8, 100, 0, 0]]);
    ranger["init"] = json!(100);
    let human_adj = make_base_actor(2, 0, 6, 6); // d=1, HUMAN (not beast) -> MUST be rejected!
    let mut beast_d2 = make_base_actor(3, 0, 7, 6); // d=2, FRIENDLY BEAST -> MUST succeed!
    beast_d2["isBeast"] = json!(true);
    beast_d2["isFBeast"] = json!(true);
    beast_d2["mdef"] = json!(10);
    let foe = make_base_actor(10, 1, 12, 6);

    let mut st = parse_actors(vec![ranger, human_adj, beast_d2, foe], 8842);
    // 1. Human ally at d=1 MUST be rejected by bgp_feint!
    assert!(!execute_bgp_feint_rs(&mut st, 0, 1), "bgp_feint must reject human ally even at d=1");

    // 2. Friendly beast at d=2 succeeds: swaps tiles, beast gets +15 MDef, caster gets +30 Init
    let t0 = st.actors[0].tile;
    let t2 = st.actors[2].tile;
    let mdef_b_before = st.actors[2].effective_mdef(0);
    let init_r_before = st.actors[0].effective_initiative();
    assert!(execute_bgp_feint_rs(&mut st, 0, 2));
    assert_eq!((st.actors[0].tile, st.actors[2].tile), (t2, t0));
    assert_ne!(st.actors[2].effects2 & EFF2_FEINT_GUARD, 0);
    assert_eq!(st.actors[2].effective_mdef(0) - mdef_b_before, 15, "Beast must get +15 MDef");
    assert_ne!(st.actors[0].effects2 & EFF2_FEINT_HASTE, 0);
    // Casting spends 15 Fat (-15 Init) while EFF2_FEINT_HASTE adds +30 Init -> net +15 vs pre-cast and exact +30 vs same-fatigue control
    assert!((st.actors[0].effective_initiative() - init_r_before - 15.0).abs() < 0.1, "Net Init must be +15 (+30 haste - 15 fat)");
    let mut ctrl_r = st.actors[0];
    ctrl_r.effects2 &= !EFF2_FEINT_HASTE;
    assert!((st.actors[0].effective_initiative() - ctrl_r.effective_initiative() - 30.0).abs() < 0.1, "EFF2_FEINT_HASTE must add exact +30 Init");

    // 3. Beast guard expires at beast's turn end; caster haste persists through R1 turn end and expires on R2 turn end!
    st.actors[2].is_turn_done = 1;
    st.actors[2].turn_started = 1;
    on_actor_turn_end(&mut st, 2);
    assert_eq!(st.actors[2].effects2 & EFF2_FEINT_GUARD, 0, "Feint Guard must expire at beast turn end");
    st.actors[0].is_turn_done = 1;
    st.actors[0].turn_started = 1;
    on_actor_turn_end(&mut st, 0);
    assert_ne!(st.actors[0].effects2 & EFF2_FEINT_HASTE, 0, "Feint Haste must persist through cast round (R1)");
    st.round = 2;
    st.actors[0].is_turn_done = 1;
    st.actors[0].turn_started = 1;
    on_actor_turn_end(&mut st, 0);
    assert_eq!(st.actors[0].effects2 & EFF2_FEINT_HASTE, 0, "Feint Haste must expire on R2 turn end");
}

#[test]
fn test_g88_audit43_bgp_fly_swarm_minion_aura_not_master_and_action_fatigue() {
    let mut master = make_base_actor(1, 0, 5, 6);
    master["hasFly"] = json!(true);
    let mut minion = make_base_actor(2, 0, 6, 7); // adjacent to living foe at (6,6)
    minion["isUd"] = json!(true);
    minion["isSum"] = json!(true);
    minion["masterId"] = json!(1);
    minion["hasFlyMinion"] = json!(true);
    let mut foe = make_base_actor(3, 1, 6, 6); // adjacent to BOTH master and minion!
    foe["msk"] = json!(70);
    foe["mdef"] = json!(20);
    foe["brav"] = json!(60);
    foe["fat"] = json!(10);

    let mut st = parse_actors(vec![master, minion, foe], 8843);
    // Only the 1 living qualified minion emits -3 aura (master adjacent does NOT count!)
    assert_eq!(st.fly_swarm_adj_minions(2), 1, "Only qualified minion counts (master must NOT count)");
    assert!((st.actor_effective_bravery(2) - 60.0).abs() < 0.1, "Live unbake + aura keeps root bravery exact (60)");

    // Kill minion -> aura drops from 1 -> 0 -> foe gains back +3 bravery (60 -> 63)!
    let mut st_kill_min = st.fast_clone(1);
    st_kill_min.actors[1].hp = 0;
    on_actor_killed(&mut st_kill_min, None, 1, false);
    assert_eq!(st_kill_min.fly_swarm_adj_minions(2), 0, "Master alone adjacent must have 0 Fly Swarm aura");
    assert!((st_kill_min.actor_effective_bravery(2) - 63.0).abs() < 0.1);

    // Kill master -> minion loses PERK2_FLY_SWARM_MINION!
    let mut st_kill_m = st.fast_clone(2);
    st_kill_m.actors[0].hp = 0;
    on_actor_killed(&mut st_kill_m, None, 0, false);
    assert_eq!(st_kill_m.fly_swarm_adj_minions(2), 0, "Killing master must disable minion Fly Swarm aura");

    // Moving or attacking while affected by Fly Swarm adds +4 Fatigue!
    let dest_move = (7 * 16 + 6) as i16;
    assert!(move_actor_opts(&mut st, 2, dest_move, 2, 4, 1, true));
    assert_eq!(st.actors[2].fat, 18, "Move under Fly Swarm must add +4 action fatigue (10 + 4 move + 4 swarm = 18)");
}

#[test]
fn test_g88_audit44_pale_ud_plague_poison_immunity_no_refresh_and_eot_tick() {
    let mut plague_ud = make_base_actor(1, 0, 5, 6);
    plague_ud["isUd"] = json!(true);
    plague_ud["hasPlg"] = json!(true);
    plague_ud["msk"] = json!(200);
    plague_ud["dMin"] = json!(20);
    plague_ud["dMax"] = json!(20);
    let mut e_living = make_base_actor(2, 1, 6, 6);
    e_living["bArm"] = json!(0);
    e_living["hArm"] = json!(0);
    e_living["mdef"] = json!(0);
    let mut e_imm = make_base_actor(3, 1, 5, 7);
    e_imm["bArm"] = json!(0);
    e_imm["hArm"] = json!(0);
    e_imm["mdef"] = json!(0);
    e_imm["immPois"] = json!(true);

    let mut st = parse_actors(vec![plague_ud, e_living, e_imm], 8844);
    let p = AttackProfile::primary_of(&st.actors[0]);

    // 1. Poison-immune target must NOT get undead poison
    assert!(execute_attack(&mut st, 0, 2, &p));
    assert_eq!(st.actors[2].effects & EFF_UNDEAD_POISON, 0, "PERK2_IMM_POISON target must not receive corpse poison");

    // 2. Living target gets 2T corpse poison
    st.actors[0].ap = 9;
    assert!(execute_attack(&mut st, 0, 1, &p));
    assert_ne!(st.actors[1].effects & EFF_UNDEAD_POISON, 0);
    assert_eq!(st.actors[1].undead_poison_turns, 2);

    // 3. Ticks at target turn END (2 -> 1), NOT turn start
    on_actor_turn_start(&mut st, 1);
    assert_eq!(st.actors[1].undead_poison_turns, 2, "Corpse poison must NOT tick at turn start");
    st.actors[1].is_turn_done = 1;
    on_actor_turn_end(&mut st, 1);
    assert_eq!(st.actors[1].undead_poison_turns, 1, "Corpse poison must tick at turn end");

    // 4. Hitting already-poisoned target MUST NOT refresh duration back to 2!
    st.actors[0].ap = 9;
    assert!(execute_attack(&mut st, 0, 1, &p));
    assert_eq!(st.actors[1].undead_poison_turns, 1, "Existing corpse poison must NEVER refresh");
}

#[test]
fn test_g88_budget_500_crit_1000_no_780_clamp() {
    // 1. Constants & config defaults upgraded to 500ms routine / 1000ms critical
    assert_eq!(DEFAULT_CRITICAL_BUDGET_MS, 1000);
    let dcfg = PlanBDecisionConfig::default();
    assert_eq!(dcfg.budget_ms, 500);
    let bcfg = BattleEvalConfig::default();
    assert_eq!(bcfg.rust_budget_ms, 500);
    assert_eq!(bcfg.critical_rust_budget_ms, 1000);

    // 2. state.rs parses criticalBudgetMs=1000 (standard) and 3400 (Track 2 wide budget) without legacy 780/1050 truncation
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "oath": 0, "g82Living": true,
        "budget_ms": 500, "criticalBudgetMs": 1000,
        "rootId": 1, "tq": [1, 2], "tiles": [],
        "actors": [make_base_actor(1, 0, 5, 6), make_base_actor(2, 1, 7, 6)]
    })
    .to_string();
    let (st, _) = parse_live_public_json(&payload, 8850).unwrap();
    assert_eq!(st.critical_budget_ms, 1000, "state.rs must preserve criticalBudgetMs=1000 without 780 clamp");
    let payload_wide = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "oath": 0, "g82Living": true,
        "budget_ms": 700, "criticalBudgetMs": 3400,
        "rootId": 1, "tq": [1, 2], "tiles": [],
        "actors": [make_base_actor(1, 0, 5, 6), make_base_actor(2, 1, 7, 6)]
    })
    .to_string();
    let (st_w, _) = parse_live_public_json(&payload_wide, 8851).unwrap();
    assert_eq!(st_w.critical_budget_ms, 3400, "state.rs must preserve wide criticalBudgetMs=3400 up to 4000ms cap");

    // 3. Static source guard verifying both standard 500/1000/1500ms defaults and Track 2 wide-budget 4000/5000ms ceilings
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR"));
    let srv_src = std::fs::read_to_string(root.join("src/bin/plan_b_server.rs")).expect("plan_b_server.rs");
    assert!(srv_src.contains("if wide_budget { 4000 } else { 1050 }"), "plan_b_server must preserve 1050ms default and lift to 4000ms in wide mode");
    assert!(srv_src.contains(".clamp(15, max_budget_cap)"), "plan_b_server budget_ms must use max_budget_cap");
    assert!(srv_src.contains(".clamp(0, max_budget_cap)"), "plan_b_server req_crit must use max_budget_cap");
    assert!(srv_src.contains("\"hard_cap_ms\": if st.wide_budget { 4000 } else { 1000 }"), "/health hard_cap_ms must reflect wide_budget");
    assert!(srv_src.contains("GEN88_PROTOCOL_VERSION"), "/health must report GEN88_PROTOCOL_VERSION");

    let srch_src = std::fs::read_to_string(root.join("src/search/tree.rs")).expect("search/tree.rs");
    assert!(srch_src.contains(".min(985)"), "search.rs standard eff_wall_cap_ms upper bound must be 985");
    assert!(srch_src.contains(".min(3975)"), "search.rs wide eff_wall_cap_ms upper bound must be 3975");
    assert!(srch_src.contains(".clamp(hard_ms, 945)"), "search.rs standard critical eff_hard_ms cap must be 945");
    assert!(srch_src.contains(".clamp(hard_ms, 3940)"), "search.rs wide critical eff_hard_ms cap must be 3940");
    assert!(srch_src.contains(".clamp(eff_wall_cap_ms, 975)"), "search.rs standard critical eff_wall_cap_ms cap must be 975");
    assert!(srch_src.contains(".clamp(eff_wall_cap_ms, 3975)"), "search.rs wide critical eff_wall_cap_ms cap must be 3975");
    assert!(srch_src.contains("budget_ms.clamp(5, 980)"), "search.rs standard hard_ms cap must be 980");
    assert!(srch_src.contains("budget_ms.clamp(5, 3950)"), "search.rs wide hard_ms cap must be 3950");

    let mod_src = root.parent().unwrap().parent().unwrap();
    let mr_src = read_micro_rollout_family(&mod_src.join("rules/perks"));
    assert!(mr_src.contains(r#"\"protocol_version\":\"gen88.round6.v1\""#), "micro_rollout must emit gen88.round6.v1");
    assert!(mr_src.contains("WideBudget) ? 3400 : 1000"), "micro_rollout must send 1000ms default and 3400ms wide criticalBudgetMs");
    assert!(mr_src.contains("ClientTimeoutMs = 1500.0") && mr_src.contains("5000.0 : 1500.0"), "micro_rollout timeout must default 1500.0 and lift to 5000.0 in wide mode");

    let js_src = std::fs::read_to_string(mod_src.join("rules/perks/ui/mods/bgp_rollout/rollout_bridge.js")).expect("rollout_bridge.js");
    assert!(js_src.contains("var planBTimeoutMs = 1500;") && js_src.contains("xhr.timeout = planBTimeoutMs;"), "rollout_bridge.js must default 1500ms and scale via planBTimeoutMs");
    assert!(js_src.contains("cTout = 5000;"), "rollout_bridge.js must lift timeout to 5000ms in wide mode");
    assert!(srv_src.contains("panic::catch_unwind"), "plan_b_server.rs must isolate request panics via catch_unwind");
    assert!(srv_src.contains("TryLockError::Poisoned"), "plan_b_server.rs must recover from poisoned plan_b_lock");
}

#[test]
fn test_gen88_ancestral_summons_spawn_integrity() {
    let mut shaman = make_base_actor(1, 0, 6, 6);
    shaman["isUd"] = json!(true);
    shaman["isSum"] = json!(true);
    shaman["nonPC"] = json!(true);
    shaman["skSlots"] = json!([
        ["actives.cudgel", 6, 0, 1, 1, 0, 9, 140, 0, 100, 133],
        ["actives.rf_ancestral_summons", 5, 0, 1, 99, 0, 8, 100, 0, 0, 0]
    ]);
    let foe = make_base_actor(2, 1, 10, 6);
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "oath": 1, "g82Living": true,
        "rootId": 1, "tq": [1, 2], "tiles": [],
        "actors": [shaman, foe]
    })
    .to_string();
    let (mut st, ruid) = parse_live_public_json(&payload, 8865).expect("parse revived shaman state");
    assert_eq!(st.n_actors, 2);
    let ok = execute_crusader_skill_rs(&mut st, ruid, -1, CRUS_SUB_ANCESTRAL_SUMMONS);
    assert!(ok, "CRUS_SUB_ANCESTRAL_SUMMONS must execute cleanly");
    assert_eq!(st.n_actors, 3, "ancestral summons must spawn a 3rd actor");
    let sp = st.actors[2];
    assert!(sp.alive() && sp.is_undead() && sp.side == 0);
    assert_eq!(sp.morale, MORALE_IGNORE, "spawned draugr must have MORALE_IGNORE, not MORALE_FLEEING");
    assert!(sp.fat_max >= 100 && sp.base_stamina >= 100, "spawned draugr must have valid stamina");
    assert!(sp.arm_mult >= 0.99 && sp.dir_mult >= 0.25, "spawned draugr must have valid weapon multipliers");
    assert!(sp.init > 0 && sp.reach > 0 && sp.vision > 0, "spawned draugr must have initialized init/reach/vision");
}
