//! Gen 88 Stage 1 Round 2–4 Residual & Audit #45..=#64 + Review-Closure Deterministic Unit Test Suite (40 tests).
//! Verifies all 18 residual Round 2/3 items, all 20 Round 4 items (#45..=#64), ABI invariants,
//! and static Squirrel client roundtrip / dispatcher / `return 1100.0;` guards.

use crate::combat::*;
use crate::policy::*;
use crate::procgen::*;
use crate::search::{extract_public_graph_with_cands, F_CAND, F_ENT};
use crate::state::*;
use serde_json::json;

fn base_actor(id: i64, side: i64, x: i64, y: i64) -> serde_json::Value {
    json!({
        "id": id, "side": side, "fac": side, "x": x, "y": y,
        "hp": 100, "hpMax": 100,
        "bArm": 100, "bArmMax": 100,
        "hArm": 100, "hArmMax": 100,
        "fat": 0, "fatMax": 100, "fatRec": 15,
        "ap": 9, "apMax": 9,
        "msk": 80, "rsk": 80, "mdef": 10, "rdef": 10,
        "brav": 60, "init": 100, "vis": 7, "reach": 6, "bReach": 2,
        "dMin": 40, "dMax": 40, "armM": 1.0, "dirM": 0.30,
        "mor": 3, "pAp": 4, "pFat": 10, "pMaxR": 1, "turnDone": 0
    })
}

fn parse_scene(actors: Vec<serde_json::Value>, tiles: Vec<serde_json::Value>, seed: u64) -> FlatBattleState {
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": actors[0]["id"], "tq": actors.iter().map(|a| a["id"].clone()).collect::<Vec<_>>(),
        "tiles": tiles, "corpses": [],
        "actors": actors
    })
    .to_string();
    let (st, _) = parse_live_public_json(&payload, seed).expect("parse_scene");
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

#[test]
fn test_r4_01_abi_invariants_and_net_pull_feature_bucket() {
    assert_eq!(F_ENT, 68);
    assert_eq!(F_CAND, 36);
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(std::mem::size_of::<BagWeaponSlot>(), 16);
    assert_eq!(GEN88_PROTOCOL_VERSION, "gen88.round6.v1");

    let mut a0 = base_actor(1, 0, 5, 6);
    a0["hasAng"] = json!(true);
    a0["skSlots"] = json!([["actives.rf_net_pull", 4, 15, 2, 3, 0, 8, 100, 0, 0]]);
    let mut e1 = base_actor(2, 1, 7, 6);
    e1["isNet"] = json!(true);
    let st = parse_scene(vec![a0, e1], vec![], 9001);
    let cand = CandidateAction {
        kind: RF_NET_PULL_KIND, slot_idx: -1,
        dest_tile: -1,
        target_uid: 1,
        prio_q: 85,
    };
    let gs = extract_public_graph_with_cands(&st, 0, Some(&[cand]), false);
    assert_eq!(gs.cands.len(), 1);
    assert_eq!(gs.cand_feats[5], 1.0, "RF_NET_PULL_KIND must encode into control bucket 5");
}

#[test]
fn test_r4_02_audit16_26_same_faction_blitzkrieg_onslaught_hold_steady() {
    let mut officer = base_actor(1, 0, 5, 6);
    officer["fac"] = json!(1);
    officer["skSlots"] = json!([
        ["actives.rf_blitzkrieg", 7, 30, 0, 4, 0, 8, 100, 0, 0],
        ["actives.rf_onslaught", 7, 30, 0, 4, 0, 8, 100, 0, 0],
        ["actives.rf_hold_steady", 4, 20, 0, 4, 0, 8, 100, 0, 0]
    ]);
    let mut same_fac = base_actor(2, 0, 6, 6);
    same_fac["fac"] = json!(1);
    same_fac["fat"] = json!(40);
    let mut other_fac = base_actor(3, 0, 4, 6);
    other_fac["fac"] = json!(2); // allied faction (e.g. PlayerAnimals / noble house), NOT same faction
    other_fac["fat"] = json!(40);
    let enemy = base_actor(4, 1, 10, 6);
    let st0 = parse_scene(vec![officer, same_fac, other_fac, enemy], vec![], 9002);

    let mut s1 = st0.fast_clone(1);
    assert!(execute_company_order_rs(&mut s1, 0, ORD_SUB_BLITZKRIEG));
    assert_eq!(s1.actors[1].fat, 50, "Blitzkrieg must add +10 fatigue on same-faction ally");
    assert_ne!(s1.actors[1].effects & EFF_ADRENALINE, 0);
    assert_eq!(s1.actors[2].fat, 40, "Blitzkrieg must NOT affect different-faction ally");
    assert_eq!(s1.actors[2].effects & EFF_ADRENALINE, 0);

    let mut s2 = st0.fast_clone(2);
    assert!(execute_company_order_rs(&mut s2, 0, ORD_SUB_ONSLAUGHT));
    assert_ne!(s2.actors[1].effects & EFF_ONSLAUGHT, 0);
    assert_eq!(s2.actors[2].effects & EFF_ONSLAUGHT, 0, "Onslaught must NOT affect different-faction ally");

    let mut s3 = st0.fast_clone(3);
    assert!(execute_hold_steady_rs(&mut s3, 0));
    assert_ne!(s3.actors[1].effects & EFF_HOLD_STEADY, 0);
    assert_eq!(s3.actors[2].effects & EFF_HOLD_STEADY, 0, "Hold Steady must NOT affect different-faction ally");
}

#[test]
fn test_r4_03_audit18_curse_refresh_overwrite_and_ce_single_blast_decay() {
    let mut caster = base_actor(1, 0, 4, 6);
    caster["canCurse"] = json!(true);
    caster["canCE"] = json!(true);
    caster["will"] = json!(80);
    let mut enemy = base_actor(2, 1, 6, 6);
    enemy["curT"] = json!(1);
    enemy["curD"] = json!(50);
    enemy["bArm"] = json!(200);
    enemy["bArmMax"] = json!(200);
    enemy["hArm"] = json!(200);
    enemy["hArmMax"] = json!(200);
    let mut st = parse_scene(vec![caster, enemy], vec![], 9003);

    // Curse refresh must overwrite turns & decay rather than max-keeping stale high decay (10 + 80/4 = 30)
    assert!(execute_curse_of_ages_rs(&mut st, 0, 1));
    assert_eq!(st.actors[1].curse_turns, 3);
    assert_eq!(st.actors[1].curse_decay, 10 + (80 / 4), "Curse refresh must overwrite stale higher decay cleanly");

    // Corpse Explosion applies extra Curse armor decay ONCE per blast, not twice across stages
    let mut st2 = st.fast_clone(10);
    st2.actors[0].ap = 9;
    st2.actors[1].curse_turns = 2;
    st2.actors[1].curse_decay = 10; // +10% max armor decay = 20 body + 20 head once
    let ctile = (5 * 16 + 6) as i16;
    st2.corpse_tile[ctile as usize] = CORPSE_PRESENT;
    st2.corpse_max_hp[ctile as usize] = 100;
    st2.corpse_armor[ctile as usize] = 0; // stage 2 only fires if corpse had armor, test both with armor
    st2.corpse_armor[ctile as usize] = 100;
    let body_before = st2.actors[1].body_arm;
    let head_before = st2.actors[1].head_arm;
    assert!(execute_corpse_explosion_skill(&mut st2, 0, ctile));
    // Verify armor dropped without double-decaying both stages
    let mut st_no_curse = st.fast_clone(10);
    st_no_curse.actors[0].ap = 9;
    st_no_curse.actors[1].curse_turns = 0;
    st_no_curse.actors[1].effects &= !EFF_CURSED;
    st_no_curse.corpse_tile[ctile as usize] = CORPSE_PRESENT;
    st_no_curse.corpse_max_hp[ctile as usize] = 100;
    st_no_curse.corpse_armor[ctile as usize] = 100;
    assert!(execute_corpse_explosion_skill(&mut st_no_curse, 0, ctile));
    let extra_arm_loss = (st_no_curse.actors[1].body_arm - st2.actors[1].body_arm)
        + (st_no_curse.actors[1].head_arm - st2.actors[1].head_arm);
    assert!(body_before > st2.actors[1].body_arm || head_before > st2.actors[1].head_arm);
    // Single blast decay on 200+200 max armor with 10% decay is <= 45 (two-stage double decay would be ~80)
    assert!(extra_arm_loss > 0 && extra_arm_loss <= 45, "Expected single-blast Curse decay <= 45, got {extra_arm_loss}");
}

#[test]
fn test_r4_04_audit21_arrow_knee_neg_status_dur_and_imm_leg() {
    let mut archer = base_actor(1, 0, 3, 6);
    archer["isRng"] = json!(true);
    archer["isBow"] = json!(true);
    archer["canKnee"] = json!(true);
    archer["rsk"] = json!(150);
    archer["skSlots"] = json!([["actives.rf_arrow_to_the_knee", 4, 20, 1, 7, 0, 13, 100, 100, 30]]);
    let mut res_tgt = base_actor(2, 1, 6, 6);
    res_tgt["mdef"] = json!(0);
    res_tgt["rdef"] = json!(0);
    res_tgt["hasRes"] = json!(true);
    res_tgt["negDur"] = json!(-1);
    let mut imm_tgt = base_actor(3, 1, 7, 6);
    imm_tgt["immLeg"] = json!(true);
    let st = parse_scene(vec![archer, res_tgt, imm_tgt], vec![], 9004);

    // Leg-immune target must NOT get arrow_knee candidate nor knee_arrow_turns on execution
    let cands = generate_candidates_rs(&st, 0, 32);
    assert!(!cands.iter().any(|c| c.kind == 17 && c.target_uid == 2), "Must not generate arrow_knee for immLeg target");
    let c_imm = CandidateAction { kind: 17, slot_idx: -1, dest_tile: -1, target_uid: 2, prio_q: 80 };
    let mut s_imm = st.fast_clone(1);
    let _ = execute_candidate_rs(&mut s_imm, 0, &c_imm, 0);
    assert_eq!(s_imm.actors[2].knee_arrow_turns, 0, "Leg-immune target must never receive knee_arrow_turns");

    // Resilient target (`negDur = -1`) receives `max(1, 2 + (-1)) == 1` turn
    let c_res = CandidateAction { kind: 17, slot_idx: -1, dest_tile: -1, target_uid: 1, prio_q: 80 };
    let mut hit = false;
    for seed in 1..20u64 {
        let mut s = st.fast_clone(seed);
        if execute_candidate_rs(&mut s, 0, &c_res, 0) != 0 && s.actors[1].knee_arrow_turns > 0 {
            assert_eq!(s.actors[1].knee_arrow_turns, 1, "Resilient must reduce knee arrow duration to 1");
            hit = true;
            break;
        }
    }
    assert!(hit, "Arrow to the Knee should hit 0-rdef target");
}

#[test]
fn test_r4_05_audit23_charm_orig_side_allied_roundtrip() {
    let mut bro = base_actor(1, 0, 4, 6);
    bro["hp"] = json!(100);
    let mut charmed_ally = base_actor(2, 1, 5, 6);
    charmed_ally["isCharm"] = json!(true);
    charmed_ally["charmT"] = json!(2);
    charmed_ally["origSide"] = json!(0);
    charmed_ally["charmBy"] = json!(10);
    let hexe = base_actor(10, 1, 6, 6);
    let mut st = parse_scene(vec![bro, charmed_ally, hexe], vec![], 9005);

    assert_eq!(st.actors[1].side, 1);
    assert_eq!(st.actors[1].orig_side, 0);
    assert_eq!(st.actors[1].charmed_by_uid, 2);
    on_actor_killed_ext(&mut st, Some(0), 2, false, false, false);
    assert_eq!(st.actors[1].side, 0, "Killing Hexe must restore origSide=0");
    assert_eq!(st.actors[1].effects & EFF_CHARMED, 0);
}

#[test]
fn test_r4_06_audit28_gain_ground_8_tiles_roundtrip() {
    let mut a0 = base_actor(1, 0, 5, 6);
    a0["canPass"] = json!(true);
    a0["ggTiles"] = json!([[4,5],[4,6],[4,7],[5,5],[5,7],[6,5],[6,6],[6,7]]);
    let e1 = base_actor(2, 1, 10, 6);
    let st = parse_scene(vec![a0, e1], vec![], 9006);
    assert_eq!(st.actors[0].n_gain_ground_tiles, 8, "Must preserve all 8 ggTiles");
}

#[test]
fn test_r4_07_audit30_tempo_fat_stacks_locked_roundtrip() {
    let mut a0 = base_actor(1, 0, 5, 6);
    a0["wepM"] = json!(16); // FL2_HAS_SWORD_WEP (required by is_tempo_enabled)
    a0["hasTmp"] = json!(true);
    a0["tmpSt"] = json!(5);
    a0["tmpFatSt"] = json!(3);
    a0["tmpCarry"] = json!(true);
    let e1 = base_actor(2, 1, 10, 6);
    let mut st = parse_scene(vec![a0, e1], vec![], 9007);
    assert_eq!(st.actors[0].tempo_stacks, 5);
    assert_eq!(st.actors[0].tempo_fat_stacks, 3, "Root tmpFatSt must preserve turn-start locked stacks");
    // On next turn start, tempo_fat_stacks locks to current tempo_stacks
    on_actor_turn_start(&mut st, 0);
    assert_eq!(st.actors[0].tempo_fat_stacks, 5);
}

#[test]
fn test_r4_08_audit31_death_burst_own_will_and_skip_res_or_guard_corpse() {
    let mut caster = base_actor(1, 0, 3, 6);
    caster["will"] = json!(200); // high master will must NOT be used by victim
    let mut victim = base_actor(2, 0, 5, 6);
    victim["isUd"] = json!(true);
    victim["isZomb"] = json!(true);
    victim["isDBurst"] = json!(true);
    victim["will"] = json!(50); // victim's own will
    victim["bArm"] = json!(0);
    victim["bArmMax"] = json!(0);
    victim["hArm"] = json!(0);
    victim["hArmMax"] = json!(0);
    victim["masterId"] = json!(1);
    let mut enemy = base_actor(3, 1, 6, 6);
    enemy["bArm"] = json!(0);
    enemy["bArmMax"] = json!(0);
    enemy["hArm"] = json!(0);
    enemy["hArmMax"] = json!(0);
    enemy["hp"] = json!(200);
    enemy["hpMax"] = json!(200);
    let mut st = parse_scene(vec![caster, victim, enemy], vec![], 9008);

    // Case A: Non-zombie (no pending self-res) triggers burst using victim's own will (50 -> 2*floor(100*(0.2+50/400))=64, NOT will=200 -> 140!)
    let mut s_non_z = st.fast_clone(1);
    s_non_z.actors[1].flags &= !FL_IS_ZOMBIE;
    let ehp0 = s_non_z.actors[2].hp;
    on_actor_killed_ext(&mut s_non_z, Some(2), 1, false, false, false);
    let dmg_dealt = ehp0 - s_non_z.actors[2].hp;
    assert!(dmg_dealt > 0 && dmg_dealt <= 96, "Death Burst must use victim own will (50), got dmg={dmg_dealt}");

    // Case B: Zombie knight / pending self-res schedules resurrection BEFORE Death Burst and skips burst!
    st.actors[1].flags2 |= FL2_ZOMBIE_KNIGHT;
    let ehp_z0 = st.actors[2].hp;
    on_actor_killed_ext(&mut st, Some(2), 1, false, false, false);
    assert!(st.n_self_res >= 1, "Zombie knight must schedule self-resurrection");
    assert_eq!(st.actors[2].hp, ehp_z0, "Death Burst must skip when corpse has pending self-resurrection");
}

#[test]
fn test_r4_09_audit32_soul_mark_bound_soul_mdef_unbake() {
    let a0 = base_actor(1, 0, 4, 6);
    let mut e1 = base_actor(2, 1, 6, 6);
    e1["mdef"] = json!(10); // live mdef already has -10 from EFF_PALE_BOUND_SOUL
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2], "tiles": [], "corpses": [],
        "soulMarkId": 2,
        "actors": [a0, e1]
    })
    .to_string();
    let (st, _) = parse_live_public_json(&payload, 9009).expect("parse soulMarkId");
    assert_eq!(st.soul_chain_marked_uid, 1);
    assert_ne!(st.actors[1].effects & EFF_PALE_BOUND_SOUL, 0);
    // Live MDef at root must not double-subtract -10
    assert_eq!(st.actors[1].effective_mdef(0), 10, "EFF_PALE_BOUND_SOUL must be unbaked cleanly at root");
}

#[test]
fn test_r4_10_audit33_per_stack_status_res_and_bleed_new_roundtrip() {
    let mut atk = base_actor(1, 0, 5, 6);
    atk["msk"] = json!(150);
    atk["wepM"] = json!(2); // Cleaver
    atk["perks"] = json!(["perk.mastery.cleaver"]); // 2 bleed stacks per hit
    atk["dMin"] = json!(30);
    atk["dMax"] = json!(30);
    atk["dirM"] = json!(1.0);
    atk["skSlots"] = json!([["actives.cleave", 4, 10, 1, 1, 0, 9, 100, 100, 100]]);
    let mut tgt = base_actor(2, 1, 6, 6);
    tgt["mdef"] = json!(0);
    tgt["bArm"] = json!(0);
    tgt["hArm"] = json!(0);
    tgt["hasStRes"] = json!(true);
    tgt["bleedSt"] = json!(3);
    tgt["bleedTurn"] = json!(true);
    tgt["bleedNew"] = json!(2);
    let st = parse_scene(vec![atk, tgt], vec![], 9010);
    assert_eq!(st.actors[1].bleed_stacks, 3);
    assert_eq!(st.actors[1].bleed_ticked_round, st.round);
    assert_eq!(st.actors[1].bleed_added_this_turn, 2);

    // Cleaver applies 2 bleed stacks -> per-stack 33% Status Resistance should yield some +1 partial-resist outcomes!
    let mut saw_zero = false;
    let mut saw_one = false;
    let mut saw_two = false;
    let prof = AttackProfile::primary_of(&st.actors[0]);
    for seed in 1..80u64 {
        let mut s = st.fast_clone(seed);
        s.actors[1].bleed_stacks = 0;
        s.actors[1].bleed_added_this_turn = 0;
        execute_attack(&mut s, 0, 1, &prof);
        match s.actors[1].bleed_stacks {
            0 => saw_zero = true,
            1 => saw_one = true,
            2 => saw_two = true,
            _ => {}
        }
    }
    assert!(saw_one && saw_two, "Per-stack Status Resistance must allow partial 1-of-2 resists (0:{saw_zero}, 1:{saw_one}, 2:{saw_two})");
}

#[test]
fn test_r4_11_audit35_deep_impact_dipct_roundtrip() {
    let mut a0 = base_actor(1, 0, 5, 6);
    a0["diPct"] = json!(75);
    a0["msk"] = json!(60); // live 60 already multiplied by 0.75 -> unbaked = 80
    let e1 = base_actor(2, 1, 8, 6);
    let st = parse_scene(vec![a0, e1], vec![], 9011);
    assert_ne!(st.actors[0].effects & EFF_DEEP_IMPACT, 0);
    assert_eq!(st.actors[0].deep_impact_pct, 75);
    assert!((st.actors[0].r1_msk_unbaked - 80.0).abs() < 1.0);
    assert_eq!(st.actors[0].effective_msk(), 60);
}

#[test]
fn test_r4_12_audit36_fire_bomb_ground_tile_damage_and_imm_fire() {
    let mut bomber = base_actor(1, 0, 4, 6);
    bomber["bombs"] = json!(1); // BOMB_FIRE
    let mut victim = base_actor(2, 1, 6, 6);
    victim["hp"] = json!(100);
    victim["bArm"] = json!(100);
    let mut imm = base_actor(3, 1, 7, 6); // adjacent to (6,6), immune to fire
    imm["immFire"] = json!(true);
    imm["hp"] = json!(100);
    let mut st = parse_scene(vec![bomber, victim, imm], vec![], 9012);

    let center = st.actors[1].tile;
    assert!(execute_throw_bomb_rs(&mut st, 0, center, BOMB_SUB_FIRE));
    assert_eq!(st.fire_tile_turns[center as usize], 2);
    for &nb in &st.map.neighbors[center as usize] {
        if nb >= 0 {
            assert_eq!(st.fire_tile_turns[nb as usize], 2, "Fire bomb must ignite all 6 neighbors for 2 rounds");
        }
    }
    assert!(st.actors[1].hp < 100 || st.actors[1].body_arm < 100, "Victim must take fire damage");
    assert_eq!(st.actors[2].hp, 100, "Fire-immune actor must take zero fire damage");
    assert_eq!(st.actors[2].body_arm, 100);

    // Stepping into a fire tile deals immediate burning damage
    let mut s_step = st.fast_clone(5);
    let fire_nb = s_step.map.neighbors[center as usize][0];
    s_step.actors[0].tile = s_step.map.neighbors[fire_nb as usize][0];
    let hp_pre = s_step.actors[0].hp;
    let arm_pre = s_step.actors[0].body_arm;
    assert!(move_actor(&mut s_step, 0, fire_nb, 2, 4, 1));
    assert!(s_step.actors[0].hp < hp_pre || s_step.actors[0].body_arm < arm_pre, "Stepping into fire must burn");
}

#[test]
fn test_r4_13_audit37_cover_ally_bidirectional_roundtrip_and_unbake() {
    let mut prov = base_actor(1, 0, 5, 6);
    prov["isCovAlly"] = json!(true);
    prov["covTgt"] = json!(2);
    prov["msk"] = json!(65); // live baked with -15
    prov["mdef"] = json!(5); // live baked with -15
    let mut ally = base_actor(2, 0, 5, 7);
    ally["isCovBy"] = json!(true);
    ally["covBy"] = json!(1);
    let enemy = base_actor(3, 1, 7, 6);
    let mut st = parse_scene(vec![prov, ally, enemy], vec![], 9013);

    assert_eq!(st.actors[0].cover_ally_uid, 1);
    assert_eq!(st.actors[1].covered_by_uid, 0);
    assert_eq!(st.actors[0].effective_msk(), 65, "Cover Ally -15 MSk must not double-count");
    assert_eq!(st.actors[0].effective_mdef(0), 5, "Cover Ally -15 MDef must not double-count");
    clear_cover_ally_link(&mut st, 0);
    assert_eq!(st.actors[0].effective_msk(), 80, "Clearing Cover Ally must restore +15 MSk");
    assert_eq!(st.actors[0].effective_mdef(0), 20, "Clearing Cover Ally must restore +15 MDef");
}

#[test]
fn test_r4_14_audit39_cutting_melee_excludes_sword_thrust_and_blunt() {
    let mut a0 = base_actor(1, 0, 5, 6);
    a0["canPass"] = json!(true);
    a0["wepM"] = json!(16); // FL2_HAS_SWORD_WEP (cutting sword)
    a0["msk"] = json!(150);
    a0["skSlots"] = json!([
        ["actives.rf_sword_thrust", 4, 10, 1, 1, 0, 9, 100, 100, 25],
        ["actives.bash", 4, 10, 1, 1, 0, 9, 100, 100, 40],
        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25]
    ]);
    let mut e1 = base_actor(2, 1, 6, 6);
    e1["mdef"] = json!(0);
    let st = parse_scene(vec![a0, e1], vec![], 9014);

    // Thrust (piercing) must NOT trigger Passing Step
    let mut s_th = st.fast_clone(1);
    let mut p_th = AttackProfile::primary_of(&s_th.actors[0]);
    p_th.sec_flags |= SEC_FL_SWORD_THRUST;
    assert!(execute_attack(&mut s_th, 0, 1, &p_th));
    assert_eq!(s_th.actors[0].passing_step_ready, 0, "rf_sword_thrust must NOT grant Passing Step");

    // Blunt (bash) must NOT trigger Passing Step
    let mut s_bl = st.fast_clone(2);
    let mut p_bl = AttackProfile::primary_of(&s_bl.actors[0]);
    p_bl.sec_flags |= SEC_FL_BLUNT_DMG;
    assert!(execute_attack(&mut s_bl, 0, 1, &p_bl));
    assert_eq!(s_bl.actors[0].passing_step_ready, 0, "Blunt attack must NOT grant Passing Step");

    // Cutting (slash) MUST trigger Passing Step
    let mut s_sl = st.fast_clone(3);
    let p_sl = AttackProfile::primary_of(&s_sl.actors[0]);
    assert!(execute_attack(&mut s_sl, 0, 1, &p_sl));
    assert_eq!(s_sl.actors[0].passing_step_ready, 1, "Cutting slash must grant Passing Step");
}

#[test]
fn test_r4_15_audit40_hook_shield_last_target_persists_across_turns_and_miss() {
    let mut a0 = base_actor(1, 0, 5, 6);
    a0["skSlots"] = json!([["actives.rf_hook_shield", 4, 15, 1, 1, 0, 8, 100, 0, 0]]);
    a0["hkLastTgt"] = json!(2);
    a0["hkRefUsed"] = json!(true);
    let mut e1 = base_actor(2, 1, 6, 6);
    e1["hasSh"] = json!(true);
    e1["mdef"] = json!(200); // force miss
    let mut st = parse_scene(vec![a0, e1], vec![], 9015);

    assert_eq!(st.actors[0].hook_last_target_uid, 1);
    assert_eq!(st.actors[0].hook_ap_refund_used, 1);
    on_actor_turn_start(&mut st, 0);
    assert_eq!(st.actors[0].hook_last_target_uid, 1, "hook_last_target_uid must persist across turns");
    assert_eq!(st.actors[0].hook_ap_refund_used, 0, "AP refund flag resets on new turn");
    let _ = execute_hook_shield_rs(&mut st, 0, 1);
    assert_eq!(st.actors[0].hook_last_target_uid, 1, "Hook Shield miss must preserve hook_last_target_uid");
}

#[test]
fn test_r4_16_audit42_bgp_feint_requires_friendly_beast() {
    let mut a0 = base_actor(1, 0, 5, 6);
    a0["skSlots"] = json!([["actives.bgp_feint", 3, 15, 1, 2, 0, 8, 100, 0, 0]]);
    let mut plain_beast = base_actor(2, 0, 7, 6);
    plain_beast["isBeast"] = json!(true); // NO isFBeast
    let mut friendly_beast = base_actor(3, 0, 3, 6);
    friendly_beast["isBeast"] = json!(true);
    friendly_beast["isFBeast"] = json!(true);
    let enemy = base_actor(4, 1, 10, 6);
    let mut st = parse_scene(vec![a0, plain_beast, friendly_beast, enemy], vec![], 9016);

    assert!(!execute_bgp_feint_rs(&mut st.fast_clone(1), 0, 1), "Plain isBeast without isFBeast must fail BGP Feint");
    assert!(execute_bgp_feint_rs(&mut st, 0, 2), "isFBeast ally must succeed BGP Feint");
}

#[test]
fn test_r4_17_audit43_fly_swarm_exempts_support_enforces_attacks() {
    let mut bro = base_actor(1, 0, 5, 6);
    bro["skSlots"] = json!([
        ["actives.rf_hold_steady", 4, 20, 0, 4, 0, 8, 100, 0, 0],
        ["actives.split_shield", 4, 15, 1, 1, 0, 9, 100, 0, 0]
    ]);
    let mut minion = base_actor(2, 1, 6, 6);
    minion["isUd"] = json!(true);
    minion["hasSh"] = json!(true);
    minion["hasFlyMinion"] = json!(true);
    let st = parse_scene(vec![bro, minion], vec![], 9017);

    // Non-attack Hold Steady must NOT suffer Fly Swarm +10 fatigue
    let mut s1 = st.fast_clone(1);
    assert!(execute_hold_steady_rs(&mut s1, 0));
    assert_eq!(s1.actors[0].fat, 20, "Hold Steady must NOT pay Fly Swarm extra fatigue");

    // Attack Split Shield MUST pay Fly Swarm +4 fatigue (15 + 4 = 19)
    let mut s2 = st.fast_clone(2);
    let c_sp = CandidateAction { kind: 33, slot_idx: -1, dest_tile: -1, target_uid: 1, prio_q: 70 };
    assert_eq!(execute_candidate_rs(&mut s2, 0, &c_sp, 0), 1);
    assert_eq!(s2.actors[0].fat, 19, "Split Shield must pay Fly Swarm +4 fatigue (15 + 4 = 19), got {}", s2.actors[0].fat);
}

#[test]
fn test_r4_18_audit44_undead_vs_corpse_poison_split_and_fat_rec_unbake() {
    let mut a_u = base_actor(1, 0, 4, 6);
    a_u["uPoisT"] = json!(2);
    a_u["fatRec"] = json!(15);
    let mut a_c = base_actor(2, 0, 5, 6);
    a_c["cPoisT"] = json!(2);
    a_c["apMax"] = json!(7);   // live apMax already has -2 from corpse poison -> unbaked = 9
    a_c["fatRec"] = json!(10); // live fatRec already has -5 from corpse poison -> unbaked = 15
    a_c["hp"] = json!(100);
    let enemy = base_actor(3, 1, 9, 6);
    let mut st = parse_scene(vec![a_u, a_c, enemy], vec![], 9018);

    assert_eq!(st.actors[0].undead_poison_turns, 2);
    assert_eq!(st.actors[0].corpse_poison_turns, 0);
    assert_eq!(st.actors[1].undead_poison_turns, 0);
    assert_eq!(st.actors[1].corpse_poison_turns, 2);
    assert_eq!(st.actors[1].ap_max, 9, "Corpse poison -2 apMax must unbake to 9");
    assert_eq!(st.actors[1].fat_rec, 15, "Corpse poison -5 fat_rec must unbake to 15");

    // Exact `pale_corpse_poison_effect.nut`: -2 AP, -5 FatRec (NO HP DoT!), decrements TurnsLeft at turn end!
    assert_eq!(st.actors[1].dynamic_ap_max(), 7, "Corpse poison must reduce dynamic_ap_max by -2");
    st.actors[1].fat = 30;
    on_actor_turn_start(&mut st, 1);
    assert_eq!(st.actors[1].fat, 20, "Turn start with corpse poison must recover 15 - 5 = 10 fat");
    let hp_pre = st.actors[1].hp;
    st.actors[1].is_turn_done = 1;
    on_actor_turn_end(&mut st, 1);
    assert_eq!(st.actors[1].hp, hp_pre, "Pale corpse poison has NO HP DoT (only -2 AP & -5 FatRec)");
    assert_eq!(st.actors[1].corpse_poison_turns, 1);
}

#[test]
fn test_r4_19_audit45_sweeping_strikes_miss_activation_and_swpids_bonus() {
    let mut atk = base_actor(1, 0, 5, 6);
    atk["hasSwp"] = json!(true);
    atk["swpAct"] = json!(true);
    atk["swpIds"] = json!([2]);
    atk["reach"] = json!(9); // live 9 includes +3 sweeping -> unbaked = 6
    let mut e1 = base_actor(2, 1, 6, 6);
    e1["mdef"] = json!(15);
    let mut e2 = base_actor(3, 1, 5, 7);
    e2["mdef"] = json!(15);
    let st = parse_scene(vec![atk, e1, e2], vec![], 9019);

    assert_eq!(st.actors[0].reach, 6, "Sweeping Strikes +3 reach must unbake cleanly");
    // Sweeping Strikes grants an additional +3 Reach (+6 total) defensively against swept targets (`swpIds`)!
    let p_e1 = AttackProfile::primary_of(&st.actors[1]);
    let p_e2 = AttackProfile::primary_of(&st.actors[2]);
    let hc_swept_vs_atk = calc_hitchance(&st, 1, 0, &p_e1);
    let hc_unswept_vs_atk = calc_hitchance(&st, 2, 0, &p_e2);
    assert!(hc_swept_vs_atk < hc_unswept_vs_atk, "Swept target must suffer reach penalty vs sweeper ({hc_swept_vs_atk} vs {hc_unswept_vs_atk})");

    // Miss on AoE still activates EFF_SWEEPING_ACTIVE and records target bit!
    let p_aoe = AttackProfile { is_aoe: true, ..AttackProfile::primary_of(&st.actors[0]) };
    let mut s2 = st.fast_clone(1);
    s2.actors[0].effects &= !EFF_SWEEPING_ACTIVE;
    s2.actors[0].sweeping_targets_mask = 0;
    s2.actors[2].mdef = 200; // 5% hit chance
    let mut saw_miss = false;
    for seed in 1..20u64 {
        let mut sm = s2.fast_clone(seed);
        let hp0 = sm.actors[2].hp;
        let arm0 = sm.actors[2].body_arm + sm.actors[2].head_arm;
        assert!(execute_attack(&mut sm, 0, 2, &p_aoe));
        if sm.actors[2].hp == hp0 && sm.actors[2].body_arm + sm.actors[2].head_arm == arm0 {
            assert_ne!(sm.actors[0].effects & EFF_SWEEPING_ACTIVE, 0, "Sweeping Strikes must activate even on miss");
            assert_ne!(sm.actors[0].sweeping_targets_mask & (1u64 << 2), 0);
            saw_miss = true;
            break;
        }
    }
    assert!(saw_miss, "Should observe a miss against 200-mdef target");
}

#[test]
fn test_r4_20_audit46_bolster_miss_trigger_faction_reach_dedup() {
    let mut atk = base_actor(1, 0, 5, 6);
    atk["fac"] = json!(1);
    atk["hasBls"] = json!(true);
    atk["reach"] = json!(6);
    atk["pMaxR"] = json!(2); // unengaged 2-tile polearm strike so zoc_count == 0
    let mut ally = base_actor(2, 0, 4, 6);
    ally["fac"] = json!(1);
    ally["mor"] = json!(MORALE_WAVERING as i64);
    ally["brav"] = json!(200); // guaranteed pass morale check
    let mut enemy = base_actor(3, 1, 7, 6); // dist 2 so atk has 0 melee ZoC!
    enemy["mdef"] = json!(200); // 5% hit chance -> misses
    let st = parse_scene(vec![atk, ally, enemy], vec![], 9020);

    // Even on miss, Bolster triggers morale boost for same-faction adjacent ally when reach >= 6 & unengaged
    let prof = AttackProfile::primary_of(&st.actors[0]);
    let mut saw_miss_bolster = false;
    for seed in 1..20u64 {
        let mut s = st.fast_clone(seed);
        let hp0 = s.actors[2].hp;
        let arm0 = s.actors[2].body_arm + s.actors[2].head_arm;
        assert!(execute_attack(&mut s, 0, 2, &prof));
        if s.actors[2].hp == hp0 && s.actors[2].body_arm + s.actors[2].head_arm == arm0 {
            assert!(s.actors[1].morale > MORALE_WAVERING, "Bolster must trigger on miss when reach >= 6 & unengaged");
            saw_miss_bolster = true;
            break;
        }
    }
    assert!(saw_miss_bolster, "Should trigger Bolster on a missed unengaged reach>=6 strike");

    // Reach < 6 must NOT trigger Bolster
    let mut s_short = parse_scene(
        vec![
            {
                let mut a = base_actor(1, 0, 5, 6);
                a["fac"] = json!(1);
                a["hasBls"] = json!(true);
                a["reach"] = json!(5);
                a["pMaxR"] = json!(2);
                a
            },
            {
                let mut al = base_actor(2, 0, 4, 6);
                al["fac"] = json!(1);
                al["mor"] = json!(MORALE_WAVERING as i64);
                al["brav"] = json!(200);
                al
            },
            {
                let mut e = base_actor(3, 1, 7, 6);
                e["mdef"] = json!(200);
                e
            },
        ],
        vec![],
        9021,
    );
    let p2 = AttackProfile::primary_of(&s_short.actors[0]);
    let _ = execute_attack(&mut s_short, 0, 2, &p2);
    assert_eq!(s_short.actors[1].morale, MORALE_WAVERING, "Bolster must require reach >= 6");
}

#[test]
fn test_r4_21_audit47_rebuke_ignore_riposte_own_turn_and_fat_gate() {
    let mut atk = base_actor(1, 0, 5, 6);
    atk["msk"] = json!(1); // miss so Rebuke can proc
    let mut def = base_actor(2, 1, 6, 6);
    def["mdef"] = json!(95);
    def["hasReb"] = json!(true);
    def["msk"] = json!(120);
    def["hasSh"] = json!(false);
    let st0 = parse_scene(vec![atk, def], vec![], 9022);

    // 1. `SEC_FL_IGNORE_RIPOSTE` suppresses Rebuke
    let mut s_ign = st0.fast_clone(1);
    let hp0 = s_ign.actors[0].hp;
    let arm0 = s_ign.actors[0].body_arm + s_ign.actors[0].head_arm;
    let mut p_ign = AttackProfile::primary_of(&s_ign.actors[0]);
    p_ign.sec_flags |= SEC_FL_IGNORE_RIPOSTE;
    for _ in 0..10 {
        s_ign.skill_exec_seq += 1;
        let _ = execute_attack(&mut s_ign, 0, 1, &p_ign);
    }
    assert_eq!(s_ign.actors[0].hp, hp0);
    assert_eq!(s_ign.actors[0].body_arm + s_ign.actors[0].head_arm, arm0);

    // 2. Unshielded defender with fatigue < 85% max cannot Rebuke when already at 90% max
    let mut s_fat = st0.fast_clone(2);
    s_fat.actors[1].fat = 95;
    s_fat.actors[1].fat_max = 100;
    let p_norm = AttackProfile::primary_of(&s_fat.actors[0]);
    for _ in 0..10 {
        s_fat.skill_exec_seq += 1;
        let _ = execute_attack(&mut s_fat, 0, 1, &p_norm);
    }
    assert_eq!(s_fat.actors[0].hp, hp0, "Rebuke must fail when unshielded defender exceeds fatigue gate");

    // 3. Defender with plenty of fatigue CAN Rebuke on enemy's turn (not defender's own active_uid turn)
    let mut s_ok = st0.fast_clone(3);
    s_ok.active_uid = 0;
    let mut proced = false;
    for _ in 0..35 {
        s_ok.actors[0].ap = 9;
        s_ok.actors[0].fat = 0;
        s_ok.skill_exec_seq += 1;
        let _ = execute_attack(&mut s_ok, 0, 1, &p_norm);
        if s_ok.actors[0].hp < hp0 || s_ok.actors[0].body_arm + s_ok.actors[0].head_arm < arm0 {
            proced = true;
            break;
        }
    }
    assert!(proced, "Eligible defender must Rebuke on opponent's turn");
}

#[test]
fn test_r4_22_audit48_rattle_dedup_reach_unbake_and_eot_clear() {
    let mut a0 = base_actor(1, 0, 5, 6);
    a0["ratT"] = json!(1);
    a0["reach"] = json!(3); // live 3 includes -3 rattled -> unbaked = 6
    let e1 = base_actor(2, 1, 7, 6);
    let mut st = parse_scene(vec![a0, e1], vec![], 9023);
    assert_eq!(st.actors[0].reach, 6, "Rattled -3 reach must unbake cleanly");
    assert_ne!(st.actors[0].effects & EFF_RATTLED, 0);
    // Persists through turn start, clears at turn end!
    on_actor_turn_start(&mut st, 0);
    assert_ne!(st.actors[0].effects & EFF_RATTLED, 0, "Rattled must remain active during target's turn");
    st.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut st, 0);
    assert_eq!(st.actors[0].effects & EFF_RATTLED, 0, "Rattled must clear at on_actor_turn_end");
}

#[test]
fn test_r4_23_audit49_whirling_death_uncapped_miss_and_1h_flail_extra_hit() {
    let mut atk = base_actor(1, 0, 5, 6);
    atk["hasWD"] = json!(true);
    atk["wdSt"] = json!(6); // > old cap 5
    atk["reach"] = json!(12); // live 12 includes +6 WD -> unbaked = 6
    atk["wepM"] = json!(64); // FL2_HAS_FLAIL_WEP (1H)
    atk["msk"] = json!(150);
    let mut e1 = base_actor(2, 1, 6, 6);
    e1["mdef"] = json!(0);
    e1["reach"] = json!(2); // strictly lower reach than attacker
    e1["bArm"] = json!(0);
    e1["hArm"] = json!(0);
    e1["hp"] = json!(200);
    e1["hpMax"] = json!(200);
    let mut e2 = base_actor(3, 1, 5, 7); // second adjacent lower-reach enemy for 1H flail free 0.50x extra hit!
    e2["mdef"] = json!(0);
    e2["reach"] = json!(2);
    e2["bArm"] = json!(0);
    e2["hArm"] = json!(0);
    e2["hp"] = json!(200);
    e2["hpMax"] = json!(200);
    let mut st = parse_scene(vec![atk, e1, e2], vec![], 9024);

    assert_eq!(st.actors[0].whirling_death_stacks, 6);
    assert_eq!(st.actors[0].reach, 6);

    // Miss still increments stacks beyond 6!
    let mut s_miss = st.fast_clone(1);
    s_miss.actors[1].mdef = 250;
    let p_fl = AttackProfile::primary_of(&s_miss.actors[0]);
    let mut saw_miss = false;
    for seed in 1..20u64 {
        let mut sm = s_miss.fast_clone(seed);
        let hp0 = sm.actors[1].hp;
        assert!(execute_attack(&mut sm, 0, 1, &p_fl));
        if sm.actors[1].hp == hp0 {
            assert_eq!(sm.actors[0].whirling_death_stacks, 7, "Whirling Death must increment uncapped even on miss");
            saw_miss = true;
            break;
        }
    }
    assert!(saw_miss, "Should observe a miss incrementing Whirling Death stacks");

    // 1H flail hit on active turn fires free 0.50x extra attack against second adjacent lower-reach enemy `e2`!
    st.active_uid = 0;
    let p_hit = AttackProfile::primary_of(&st.actors[0]);
    assert!(execute_attack(&mut st, 0, 1, &p_hit));
    assert!(st.actors[2].hp < 200, "1H flail Whirling Death must proc free 0.50x extra hit on adjacent lower-reach foe e2");
}

#[test]
fn test_r4_24_audit50_from_all_sides_uncapped_dedup_and_unbake() {
    let mut atk = base_actor(1, 0, 5, 6);
    atk["hasFAS"] = json!(true);
    atk["wepM"] = json!(64); // FL2_HAS_FLAIL_WEP (required by From All Sides)
    atk["msk"] = json!(150);
    let mut tgt = base_actor(2, 1, 6, 6);
    tgt["fasSt"] = json!(6); // > old cap 5
    tgt["mdef"] = json!(0); // live 0 includes -30 from 6 stacks -> unbaked = 30
    tgt["rdef"] = json!(0);
    let mut st = parse_scene(vec![atk, tgt], vec![], 9025);

    assert_eq!(st.actors[1].from_all_sides_stacks, 6);
    assert!((st.actors[1].r1_mdef_unbaked - 30.0).abs() < 1.0);
    let prof = AttackProfile::primary_of(&st.actors[0]);
    // Same skill_exec_seq -> increments once (body +1 or head +2), second hit with same seq dedups!
    st.skill_exec_seq = 100;
    let _ = execute_attack(&mut st, 0, 1, &prof);
    let after1 = st.actors[1].from_all_sides_stacks;
    assert!(after1 >= 7, "From All Sides must increment uncapped past 6, got {after1}");
    let _ = execute_attack(&mut st, 0, 1, &prof);
    assert_eq!(st.actors[1].from_all_sides_stacks, after1, "From All Sides must dedup within same skill_exec_seq");
}

#[test]
fn test_r4_25_audit51_steady_brace_broken_restore_and_move_break() {
    let mut a0 = base_actor(1, 0, 5, 6);
    a0["hasSBrc"] = json!(true);
    a0["sbrcBrk"] = json!(true);
    a0["is2H"] = json!(true);
    let e1 = base_actor(2, 1, 8, 6);
    let mut st = parse_scene(vec![a0, e1], vec![], 9026);

    assert_ne!(st.actors[0].effects2 & EFF2_STEADY_BRACE_BROKEN, 0);
    on_actor_turn_start(&mut st, 0);
    assert_eq!(st.actors[0].effects2 & EFF2_STEADY_BRACE_BROKEN, 0, "Turn start must restore Steady Brace");

    let nb = st.map.neighbors[st.actors[0].tile as usize][0];
    assert!(move_actor(&mut st, 0, nb, 2, 4, 1));
    assert_ne!(st.actors[0].effects2 & EFF2_STEADY_BRACE_BROKEN, 0, "Moving must break Steady Brace");
}

#[test]
fn test_r4_26_audit52_man_of_steel_exact_float_and_self_exclusion() {
    let mut atk = base_actor(1, 0, 5, 6);
    atk["dMin"] = json!(100);
    atk["dMax"] = json!(100);
    let mut tgt = base_actor(2, 1, 6, 6);
    tgt["hasMoS"] = json!(true);
    tgt["bArm"] = json!(350);
    tgt["bArmMax"] = json!(350);
    tgt["hArm"] = json!(200);
    tgt["hArmMax"] = json!(200);
    let st = parse_scene(vec![atk, tgt], vec![], 9027);

    let prof = AttackProfile::primary_of(&st.actors[0]);
    // 200 raw * 0.50 dir = 100 direct dmg (> 35 vanilla armor mitigation) so Man of Steel's 35% direct reduction clearly shows!
    let (hp_mos, _) = calc_hit_damage_received(&st.actors[1], &st.actors[0], &prof, false, 200.0, 0.0, 0.50);
    let mut tgt_no = st.actors[1];
    tgt_no.perks &= !PERK_MAN_OF_STEEL;
    let (hp_plain, _) = calc_hit_damage_received(&tgt_no, &st.actors[0], &prof, false, 200.0, 0.0, 0.50);
    assert!(hp_mos < hp_plain, "Man of Steel must reduce HP damage proportional to cur_arm * 0.1 ({hp_mos} vs {hp_plain})");

    // `no_hitchance` / self-damage must NOT get Man of Steel reduction
    let p_nh = AttackProfile { no_hitchance: true, ..prof };
    let (hp_nh_mos, _) = calc_hit_damage_received(&st.actors[1], &st.actors[0], &p_nh, false, 200.0, 0.0, 0.50);
    let (hp_nh_plain, _) = calc_hit_damage_received(&tgt_no, &st.actors[0], &p_nh, false, 200.0, 0.0, 0.50);
    assert_eq!(hp_nh_mos, hp_nh_plain, "Man of Steel must not apply to no_hitchance damage");
}

#[test]
fn test_r4_27_audit53_shield_sergeant_level_diff_faction_and_eot() {
    let mut sgt = base_actor(1, 0, 5, 6);
    sgt["fac"] = json!(1);
    sgt["hasSh"] = json!(true);
    sgt["hasShSgt"] = json!(true);
    let mut ally_ok = base_actor(2, 0, 6, 6);
    ally_ok["fac"] = json!(1);
    ally_ok["hasSh"] = json!(true);
    let mut ally_high = base_actor(3, 0, 4, 6);
    ally_high["fac"] = json!(1);
    ally_high["hasSh"] = json!(true);
    let mut ally_other_fac = base_actor(4, 0, 5, 7);
    ally_other_fac["fac"] = json!(2);
    ally_other_fac["hasSh"] = json!(true);
    let enemy = base_actor(5, 1, 10, 6);
    // Tile (4,6) has elevation +2 -> |Δlevel| == 2 > 1
    let mut st = parse_scene(
        vec![sgt, ally_ok, ally_high, ally_other_fac, enemy],
        vec![json!([4, 6, 2, 0, 0, 0, 0])],
        9028,
    );

    for u in [1usize, 2, 3] {
        st.actors[u].is_turn_done = 1;
        on_actor_turn_end(&mut st, u);
    }
    assert_ne!(st.actors[1].effects & EFF_SHIELDWALL, 0, "Same-faction |Δlvl|<=1 shield ally must get Shieldwall");
    assert_eq!(st.actors[2].effects & EFF_SHIELDWALL, 0, "|Δlvl|==2 ally must NOT get Shield Sergeant Shieldwall");
    assert_eq!(st.actors[3].effects & EFF_SHIELDWALL, 0, "Different-faction ally must NOT get Shield Sergeant Shieldwall");
}

#[test]
fn test_r4_28_audit54_55_bearded_blade_and_follow_up() {
    // Part A: Bearded Blade (`BUFF_SUB_BEARDED_BLADE = 9`) offensive disarm & swap clear
    let mut bb = base_actor(1, 0, 5, 6);
    bb["msk"] = json!(150);
    bb["hasQH"] = json!(true);
    bb["skSlots"] = json!([["actives.rf_bearded_blade", 2, 15, 0, 0, 0, 8, 100, 0, 0]]);
    bb["bagDag"] = json!(true);
    let mut enemy = base_actor(2, 1, 6, 6);
    enemy["mdef"] = json!(0);
    let mut st = parse_scene(vec![bb, enemy], vec![], 9029);

    assert!(execute_tactical_buff_rs(&mut st, 0, BUFF_SUB_BEARDED_BLADE));
    assert_ne!(st.actors[0].effects2 & EFF2_BEARDED_BLADE, 0);
    let mut s_sw = st.fast_clone(1);
    assert!(execute_qh_swap(&mut s_sw, 0, -4));
    assert_eq!(s_sw.actors[0].effects2 & EFF2_BEARDED_BLADE, 0, "Mainhand swap must clear EFF2_BEARDED_BLADE");

    let prof = AttackProfile::primary_of(&st.actors[0]);
    assert!(execute_attack(&mut st, 0, 1, &prof));
    assert_eq!(st.actors[0].effects2 & EFF2_BEARDED_BLADE, 0, "Offensive melee attack consumes Bearded Blade");
    assert!(st.actors[1].disarm_turns >= 1, "Bearded Blade must disarm target on hit");

    // Part B: Follow Up (`BUFF_SUB_FOLLOW_UP = 10`) unengaged 2H reach-2 ally decaying free strike
    let mut attacker = base_actor(1, 0, 5, 6);
    attacker["msk"] = json!(150);
    let mut follower = base_actor(2, 0, 4, 6); // dist 2 from enemy at (6,6), 0 melee ZoC!
    follower["is2H"] = json!(true);
    follower["pMaxR"] = json!(2);
    follower["hasFUp"] = json!(true);
    follower["msk"] = json!(150);
    follower["skSlots"] = json!([["actives.rf_follow_up", 4, 30, 0, 0, 0, 8, 100, 0, 0]]);
    let mut tgt = base_actor(3, 1, 6, 6);
    tgt["mdef"] = json!(0);
    tgt["bArm"] = json!(0);
    tgt["hArm"] = json!(0);
    tgt["hp"] = json!(200);
    tgt["hpMax"] = json!(200);
    let mut st2 = parse_scene(vec![attacker, follower, tgt], vec![], 9030);

    assert!(execute_tactical_buff_rs(&mut st2, 1, BUFF_SUB_FOLLOW_UP));
    assert_ne!(st2.actors[1].effects2 & EFF2_FOLLOW_UP, 0);
    st2.active_uid = 0;
    let p_a = AttackProfile::primary_of(&st2.actors[0]);
    assert!(execute_attack(&mut st2, 0, 2, &p_a));
    assert_eq!(st2.actors[1].follow_up_procs, 1, "Follow Up ally must proc once on ally melee hit");
    // 40 primary + 0.70*40 (=28) follow-up = 68 total HP damage
    let dmg = 200 - st2.actors[2].hp;
    assert!(dmg >= 60, "Follow Up free strike must deal ~70% weapon damage, total={dmg}");
}

#[test]
fn test_r4_29_audit56_57_58_59_angler_pocket_sand_take_aim_nonpc_thrust() {
    // 1. Angler (#56): Throw Net r=3, <=2 hexes => 6 AP break free, Net Pull r2..3 drags + transfers root
    let mut angler = base_actor(1, 0, 4, 6);
    angler["hasAng"] = json!(true);
    angler["canNet"] = json!(true);
    angler["offNet"] = json!(true);
    angler["skSlots"] = json!([
        ["actives.throw_net", 4, 15, 1, 3, 0, 8, 100, 0, 0],
        ["actives.rf_net_pull", 4, 15, 2, 3, 0, 8, 100, 0, 0]
    ]);
    let mut e_d2 = base_actor(2, 1, 6, 6); // dist = 2
    e_d2["hasSh"] = json!(true);
    let mut st = parse_scene(vec![angler, e_d2], vec![], 9031);

    let mut st_pull = st.fast_clone(2);
    st_pull.actors[1].effects |= EFF_SHIELDWALL;
    let c_net = CandidateAction { kind: 6, slot_idx: -1, dest_tile: -1, target_uid: 1, prio_q: 80 };
    assert_eq!(execute_candidate_rs(&mut st, 0, &c_net, 0), 1);
    assert_ne!(st.actors[1].effects & EFF_NET, 0);
    assert_ne!(st.actors[1].effects2 & EFF2_ANGLER_NET_6AP, 0, "Angler net at d<=2 must set 6 AP break free");
    let mut s_bf = st.fast_clone(1);
    s_bf.actors[1].ap = 5;
    assert!(!execute_break_free_rs(&mut s_bf, 1), "5 AP must NOT break Angler 6-AP net");
    s_bf.actors[1].ap = 6;
    assert!(execute_break_free_rs(&mut s_bf, 1), "6 AP must break Angler 6-AP net");

    // Net Pull drags unrooted dist-2 enemy adjacent, clears Shieldwall, nets (6 AP) & staggers!
    assert!(execute_rf_net_pull_rs(&mut st_pull, 0, 1));
    assert_eq!(st_pull.map.tile_dist(st_pull.actors[0].tile, st_pull.actors[1].tile), 1);
    assert_ne!(st_pull.actors[1].effects & EFF_NET, 0);
    assert_eq!(st_pull.actors[1].effects & EFF_SHIELDWALL, 0);
    assert!(st_pull.actors[1].stagger_turns >= 1);

    // 2. Pocket Sand (#57): distinct SSID_POCKET_SAND, uses decrement, procgen Nomad Outlaw == 2 uses
    assert_eq!(ssid_from_name("actives.rf_pocket_sand_skill"), SSID_POCKET_SAND);
    assert_eq!(ssid_from_name("actives.throw_dirt"), SSID_THROW_DIRT);
    assert_ne!(SSID_POCKET_SAND, SSID_THROW_DIRT);
    let mut nomad = base_actor(1, 0, 5, 6);
    nomad["canSand"] = json!(true);
    nomad["sandU"] = json!(1);
    let e_s = base_actor(2, 1, 6, 6);
    let mut st_s = parse_scene(vec![nomad, e_s], vec![], 9032);
    let c_ps = CandidateAction { kind: 34, slot_idx: -1, dest_tile: -1, target_uid: 1, prio_q: 80 };
    assert_eq!(execute_candidate_rs(&mut st_s, 0, &c_ps, 0), 1);
    assert_eq!(st_s.actors[0].pocket_sand_uses, 0, "Pocket Sand must decrement uses");
    assert!(!generate_candidates_rs(&st_s, 0, 32).iter().any(|c| c.kind == 34), "0 uses left must suppress Pocket Sand candidate");
    st_s.actors[1].distracted_turns = 0;
    st_s.actors[1].effects &= !EFF_DISTRACTED;
    let _ = execute_candidate_rs(&mut st_s, 0, &c_ps, 0);
    assert_eq!(st_s.actors[1].distracted_turns, 0, "0 uses left must NOT apply Pocket Sand distracted");
    let pg_nomad_battle = generate_procedural_battle(77, 1, 0, 0);
    let has_nomad_sand_2 = (0..pg_nomad_battle.n_actors).any(|i| {
        let a = &pg_nomad_battle.actors[i];
        a.side == 1 && (a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses == 2
    });
    assert!(has_nomad_sand_2, "Procgen Nomad Camp must spawn Nomad Outlaws with pocket_sand_uses == 2");

    // 3. Take Aim (#58): default (2 AP, 25 Fat) + live fire_handgonne max_r unbake
    let mut gunner = base_actor(1, 0, 4, 6);
    gunner["isRng"] = json!(true);
    gunner["canTA"] = json!(true);
    gunner["isTA"] = json!(true);
    gunner["canHGon"] = json!(true);
    gunner["skSlots"] = json!([["actives.fire_handgonne", 3, 5, 1, 3, 0, 15, 100, 100, 25]]);
    let e_g = base_actor(2, 1, 8, 6);
    let st_g = parse_scene(vec![gunner, e_g], vec![], 9033);
    assert_eq!(st_g.actors[0].slot_ap_fat(SSID_TAKE_AIM, 2, 25), (2, 25));
    let (_, hg_max) = st_g.actors[0].slot_range(SSID_FIRE_HANDGONNE, 1, 2);
    assert_eq!(hg_max, 2, "Live fire_handgonne max_r=3 while EFF_TAKE_AIM active must unbake to 2");

    // 4. Non-player Lunge / Sword Thrust (#59): -20 MSk penalty vs player-controlled
    let mut pc = base_actor(1, 0, 5, 6);
    pc["nonPC"] = json!(false);
    let mut npc = base_actor(2, 0, 5, 7);
    npc["nonPC"] = json!(true);
    let e_t = base_actor(3, 1, 6, 6);
    let st_t = parse_scene(vec![pc, npc, e_t], vec![], 9034);
    let mut p_st = AttackProfile::primary_of(&st_t.actors[0]);
    p_st.sec_flags |= SEC_FL_SWORD_THRUST;
    let hc_pc = calc_hitchance(&st_t, 0, 2, &p_st);
    let hc_npc = calc_hitchance(&st_t, 1, 2, &p_st);
    assert_eq!(hc_pc - hc_npc, 20, "Non-player Sword Thrust must incur -20 MSk");
}

#[test]
fn test_r4_30_audit60_64_poison_split_swallow_serpent_tail_slam_grow_shield() {
    // 1. Goblin vs Spider poison (#60)
    let mut gob_v = base_actor(1, 0, 4, 6);
    gob_v["gPoisT"] = json!(3);
    gob_v["apMax"] = json!(6); // live 9 - 3 = 6 -> unbakes to 9, dynamic_ap_max = 6
    gob_v["vis"] = json!(4);   // live 7 - 3 = 4 -> unbakes to 7, effective_vision = 4
    let mut spi_v = base_actor(2, 0, 5, 6);
    spi_v["sPoisT"] = json!(3);
    spi_v["sPoisSt"] = json!(2);
    spi_v["immBleed"] = json!(true); // bleed immunity must NOT block spider poison!
    let enemy = base_actor(3, 1, 10, 6);
    let mut st = parse_scene(vec![gob_v, spi_v, enemy], vec![], 9035);

    assert_eq!(st.actors[0].dynamic_ap_max(), 6);
    assert_eq!(st.actors[0].effective_vision(), 4);
    let hp_gob0 = st.actors[0].hp;
    on_actor_turn_start(&mut st, 0);
    on_actor_turn_end(&mut st, 0);
    assert_eq!(st.actors[0].hp, hp_gob0, "Goblin poison must NOT deal 5 HP DoT");

    let hp_spi0 = st.actors[1].hp;
    wait_actor_turn(&mut st, 1);
    assert_eq!(hp_spi0 - st.actors[1].hp, 10, "Spider poison (2 stacks) must deal 10 HP on Wait");
    let hp_spi1 = st.actors[1].hp;
    on_actor_turn_end(&mut st, 1);
    assert_eq!(st.actors[1].hp, hp_spi1, "Spider poison must NOT double-tick on EOT in same round");

    // 2. Swallow Whole (#61): 9 AP / 25 Fat, rejects non-player-ctrl side-0 ally, 10..=20 dmg min 5 HP
    let mut pc_bro = base_actor(1, 0, 5, 6);
    pc_bro["nonPC"] = json!(false);
    pc_bro["hp"] = json!(10);
    let mut npc_ally = base_actor(2, 0, 6, 7);
    npc_ally["nonPC"] = json!(true);
    let mut nach = base_actor(3, 1, 6, 6);
    nach["canSwallow"] = json!(true);
    nach["nachT"] = json!(3);
    let mut st_n = parse_scene(vec![pc_bro, npc_ally, nach], vec![], 9036);
    assert!(!execute_mon_swallow_rs(&mut st_n.fast_clone(1), 2, 1), "Swallow must reject non-player-controlled ally");
    st_n.actors[2].ap = 8;
    assert!(!execute_mon_swallow_rs(&mut st_n.fast_clone(2), 2, 0), "Swallow must require 9 AP");
    st_n.actors[2].ap = 9;
    assert!(execute_mon_swallow_rs(&mut st_n, 2, 0));
    assert_eq!(st_n.actors[2].ap, 0);
    assert_eq!(st_n.actors[2].fat, 25);
    // Stomach digest tick leaves min 5 HP
    on_actor_turn_start(&mut st_n, 2);
    assert_eq!(st_n.actors[0].hp, 5, "Swallow digest damage must leave at least 5 HP");

    // 3. Serpent Hook (#62): 6 AP / 20 Fat, r1..3 usable even in ZoC, nb_lvl <= user_lvl
    let bro_sh = base_actor(1, 0, 3, 6);
    let mut blocker = base_actor(2, 0, 5, 6); // gives Serpent melee ZoC!
    blocker["hp"] = json!(100);
    let mut serp = base_actor(3, 1, 6, 6);
    serp["canSHook"] = json!(true);
    let mut st_sh = parse_scene(vec![bro_sh, blocker, serp], vec![], 9037);
    assert!(execute_mon_serpent_hook_rs(&mut st_sh, 2, 0), "Serpent Hook must work at d=3 even while in melee ZoC");
    assert_eq!(st_sh.actors[2].ap, 3, "Serpent Hook must cost 6 AP (9 - 6 = 3)");
    assert_eq!(st_sh.actors[2].fat, 20);

    // 4. Tail Slam (#63) & Grow Shield (#64): 4 AP, Lindwurm immunity, Grow Shield 5/50 & cond=32
    let mut b_ts = base_actor(1, 0, 5, 6);
    b_ts["mdef"] = json!(0);
    let mut lw_head = base_actor(2, 1, 6, 7);
    lw_head["isLind"] = json!(true);
    let mut lw_tail = base_actor(3, 1, 6, 6);
    lw_tail["isLind"] = json!(true);
    lw_tail["canTail"] = json!(true);
    lw_tail["canGrowSh"] = json!(true);
    lw_tail["msk"] = json!(150);
    let mut st_lw = parse_scene(vec![b_ts, lw_head, lw_tail], vec![], 9038);
    let aim = st_lw.actors[0].tile;
    assert!(execute_mon_tail_slam_rs(&mut st_lw, 2, aim));
    assert_eq!(st_lw.actors[2].ap, 5, "Tail Slam must cost 4 AP");
    assert_eq!(st_lw.actors[1].hp, 100, "Tail Slam must skip actors with EFF2_LINDWURM_FLAG");
    st_lw.actors[2].ap = 9;
    st_lw.actors[2].fat = 0;
    assert!(execute_mon_grow_shield_rs(&mut st_lw, 2));
    assert_eq!(st_lw.actors[2].ap, 4, "Grow Shield must cost 5 AP");
    assert_eq!(st_lw.actors[2].fat, 50, "Grow Shield must cost 50 Fat");
    assert_eq!(st_lw.actors[2].sh_cond, 32, "Schrat shield must have 32 cond");
    assert_eq!(st_lw.actors[2].sh_mdef, 20);
    assert_eq!(st_lw.actors[2].sh_rdef, 20);
}

#[test]
fn test_r4_31_squirrel_client_roundtrip_dispatch_and_1100_guard() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap();
    let perks_root = root.join("rules/perks");
    let mr = read_micro_rollout_family(&perks_root);
    let fl = read_frontline_family(&perks_root);

    for needle in [
        r#"\"tmpFatSt\""#,
        r#"\"swpAct\""#,
        r#"\"swpIds\""#,
        r#"\"hasWD\""#,
        r#"\"wdSt\""#,
        r#"\"hasFAS\""#,
        r#"\"fasSt\""#,
        r#"\"hasSBrc\""#,
        r#"\"sbrcBrk\""#,
        r#"\"hasMoS\""#,
        r#"\"hasFUp\""#,
        r#"\"isFUp\""#,
        r#"\"fUpP\""#,
        r#"\"hasAng\""#,
        r#"\"angNet\""#,
        r#"\"isBBlade\""#,
        r#"\"isTA\""#,
        r#"\"ratT\""#,
        r#"\"hasRes\""#,
        r#"\"hasAil\""#,
        r#"\"negDur\""#,
        r#"\"immFire\""#,
        r#"\"isLind\""#,
        r#"\"nonPC\""#,
        r#"\"cPoisT\""#,
        r#"\"gPoisT\""#,
        r#"\"sPoisT\""#,
        r#"\"sPoisSt\""#,
        r#"\"bleedNew\""#,
        "effects.rf_covering_ally",
        "CoverProvider",
        "DamageTotalMult",
        "hkSh.m.IsSpent",
        "::BGP.isFriendlyBeast",
        "++ggCnt >= 8",
        "effects.rf_bearded_blade",
        "effects.rf_follow_up",
        r#"\"hasGPois\""#,
        r#"\"spCoat\""#,
        r#"\"sPoisRemSt\""#,
        r#"\"psCfg\""#,
        r#"\"ratNoWep\""#,
        "LastRoundApplied",
        "isUsingHitchance",
        "getDamageType",
    ] {
        assert!(mr.contains(needle), "micro_rollout.nut missing required sync token: {needle}");
    }
    for forbidden in [
        "\"LastRoundApplied\" in",
        "\"IsInEffect\" in",
        "\"IsShieldRelevant\" in",
    ] {
        assert!(!mr.contains(forbidden), "micro_rollout.nut must NOT use Squirrel `in` on inherited m field: {forbidden}");
    }

    for needle in [
        "actives.rf_bearded_blade",
        "actives.rf_follow_up",
        "ck == \"net_pull\"",
        "actives.rf_net_pull",
        "return 1100.0;",
    ] {
        assert!(fl.contains(needle), "bgp_autopilot_frontline.nut missing required token: {needle}");
    }
}

#[test]
fn test_r4_32_audit60_spider_racial_no_stack_coated_stack_and_partial_wait_tick() {
    // 1. Innate spider bite refreshes turns without stacking; coated spider poison adds stacks!
    let mut spider = base_actor(1, 1, 5, 6);
    spider["canPois"] = json!(true);
    spider["msk"] = json!(200);
    spider["dMin"] = json!(20);
    spider["dMax"] = json!(20);
    spider["dirM"] = json!(1.0);
    let mut coated = base_actor(2, 1, 6, 5);
    coated["spCoat"] = json!(2);
    coated["msk"] = json!(200);
    coated["dMin"] = json!(15);
    coated["dMax"] = json!(15);
    coated["dirM"] = json!(1.0);
    let mut vic = base_actor(3, 0, 6, 6);
    vic["bArm"] = json!(0);
    vic["hArm"] = json!(0);
    vic["mdef"] = json!(0);
    let mut st = parse_scene(vec![vic, spider, coated], vec![], 9040);

    let p_sp = AttackProfile::primary_of(&st.actors[1]);
    assert!(execute_attack(&mut st, 1, 0, &p_sp));
    assert_eq!(st.actors[0].spider_poison_turns, 3);
    assert_eq!(st.actors[0].spider_poison_stacks, 1);

    // Second innate spider bite refreshes duration to 3 but keeps stacks at 1!
    st.actors[0].spider_poison_turns = 1;
    st.actors[1].ap = 9;
    assert!(execute_attack(&mut st, 1, 0, &p_sp));
    assert_eq!(st.actors[0].spider_poison_turns, 3, "2nd spider bite must refresh duration");
    assert_eq!(st.actors[0].spider_poison_stacks, 1, "Innate spider_racial must NOT stack spider_poison");

    // Coated spider poison attack DOES add a new stack and decrements spCoat
    let p_ct = AttackProfile::primary_of(&st.actors[2]);
    assert!(execute_attack(&mut st, 2, 0, &p_ct));
    assert_eq!(st.actors[0].spider_poison_stacks, 2, "Coated spider poison must add stack");
    assert_eq!(st.actors[2].spider_coat_attacks, 1);

    // 2. Partial Wait tick: 1 stack ticks on Wait, then +1 new coated stack added -> TurnEnd ticks ONLY the 1 new stack (5 HP)!
    let mut v2 = base_actor(1, 0, 6, 6);
    v2["hp"] = json!(100);
    v2["bArm"] = json!(0);
    v2["hArm"] = json!(0);
    v2["mdef"] = json!(0);
    v2["sPoisT"] = json!(3);
    v2["sPoisSt"] = json!(1);
    let mut c2 = base_actor(2, 1, 5, 6);
    c2["spCoat"] = json!(1);
    c2["msk"] = json!(200);
    c2["dMin"] = json!(10);
    c2["dMax"] = json!(10);
    c2["dirM"] = json!(1.0);
    let mut st2 = parse_scene(vec![v2, c2], vec![], 9041);

    wait_actor_turn(&mut st2, 0);
    assert_eq!(st2.actors[0].hp, 95, "1 stack ticks for 5 HP on Wait");
    assert_eq!(st2.actors[0].spider_poison_unticked, 0);

    let p_c2 = AttackProfile::primary_of(&st2.actors[1]);
    assert!(execute_attack(&mut st2, 1, 0, &p_c2));
    assert_eq!(st2.actors[0].spider_poison_stacks, 2);
    assert_eq!(st2.actors[0].spider_poison_unticked, 1, "New coated stack in same round must mark 1 unticked stack");
    let hp_before_eot = st2.actors[0].hp;
    st2.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut st2, 0);
    assert_eq!(hp_before_eot - st2.actors[0].hp, 5, "TurnEnd must tick ONLY the 1 newly added stack (5 HP), not 10 HP");
    assert_eq!(st2.actors[0].spider_poison_unticked, 0);
}

#[test]
fn test_r4_33_audit60_goblin_poison_ambusher_only_not_skirmisher_or_shaman() {
    let mut skirm = base_actor(1, 1, 5, 6);
    skirm["msk"] = json!(200);
    skirm["dMin"] = json!(20);
    skirm["dMax"] = json!(20);
    skirm["dirM"] = json!(1.0);
    let mut amb = base_actor(2, 1, 6, 5);
    amb["hasGPois"] = json!(true);
    amb["msk"] = json!(200);
    amb["dMin"] = json!(20);
    amb["dMax"] = json!(20);
    amb["dirM"] = json!(1.0);
    let mut vic = base_actor(3, 0, 6, 6);
    vic["bArm"] = json!(0);
    vic["hArm"] = json!(0);
    vic["mdef"] = json!(0);
    let mut st = parse_scene(vec![vic, skirm, amb], vec![], 9042);
    st.actors[1].flags |= FL_IS_GOBLIN; // Generic goblin without PERK2_GOBLIN_POISONER!
    st.actors[2].flags |= FL_IS_GOBLIN;

    let p_sk = AttackProfile::primary_of(&st.actors[1]);
    assert!(execute_attack(&mut st, 1, 0, &p_sk));
    assert_eq!(st.actors[0].poison_turns, 0, "Generic FL_IS_GOBLIN (Skirmisher/Shaman/Overseer) must NOT apply goblin poison");
    assert_eq!(st.actors[0].effects & EFF_POISONED, 0);

    let p_am = AttackProfile::primary_of(&st.actors[2]);
    assert!(execute_attack(&mut st, 2, 0, &p_am));
    assert_eq!(st.actors[0].poison_turns, 3, "Goblin Ambusher / Poison Coat must apply goblin poison");
    assert_ne!(st.actors[0].effects & EFF_POISONED, 0);

    // Procgen family 7 Goblins: ONLY Bow Ambushers get PERK2_GOBLIN_POISONER
    let gb = generate_procedural_battle(777, 1, 0, 7);
    let mut n_amb = 0usize;
    let mut n_non_amb = 0usize;
    for i in 0..gb.n_actors {
        let a = &gb.actors[i];
        if a.side == 1 && (a.flags & FL_IS_GOBLIN) != 0 {
            if (a.flags & FL_IS_BOW) != 0 {
                assert_ne!(a.perks2 & PERK2_GOBLIN_POISONER, 0, "Procgen Goblin Ambusher must have PERK2_GOBLIN_POISONER");
                n_amb += 1;
            } else {
                assert_eq!(a.perks2 & PERK2_GOBLIN_POISONER, 0, "Non-Ambusher procgen Goblin must NOT have PERK2_GOBLIN_POISONER");
                n_non_amb += 1;
            }
        }
    }
    assert!(n_amb > 0 && n_non_amb > 0);
}

#[test]
fn test_r4_34_audit63_coexisting_tail_slam_variants_affordability_and_min_cands() {
    // 1. Coexisting tail_slam (4/20) + tail_slam_big (4/25) + tail_slam_split (4/25) at fat=78/100:
    //    big & split are unaffordable (103 > 100), so std tail_slam (98 <= 100) MUST succeed & appear in min cands!
    let mut b1 = base_actor(1, 0, 5, 6);
    b1["mdef"] = json!(0);
    let mut b2 = base_actor(2, 0, 6, 5);
    b2["mdef"] = json!(0);
    let mut tail = base_actor(3, 1, 6, 6);
    tail["isLind"] = json!(true);
    tail["canTail"] = json!(true);
    tail["msk"] = json!(150);
    tail["ap"] = json!(9);
    tail["fat"] = json!(78);
    tail["fatMax"] = json!(100);
    tail["skSlots"] = json!([
        ["actives.tail_slam", 4, 20, 1, 1, -5, 11, 100, 150, 35, 1],
        ["actives.tail_slam_big", 4, 25, 1, 1, -5, 11, 100, 150, 35, 1],
        ["actives.tail_slam_split", 4, 25, 1, 2, 0, 11, 100, 150, 35, 1]
    ]);
    let mut st = parse_scene(vec![b1, b2, tail], vec![], 9043);
    assert_ne!(st.actors[2].tac_abil_mask & TAC_MON_TAIL_SLAM, 0);
    assert_ne!(st.actors[2].tac_abil_mask & TAC_MON_TAIL_SLAM_BIG, 0);
    assert_ne!(st.actors[2].tac_abil_mask & TAC_MON_TAIL_SLAM_SPLIT, 0);

    let cands = generate_enemy_min_cands_rs(&st, 2, 16);
    assert!(
        cands.iter().any(|c| c.kind == MON_TAIL_SLAM_KIND && c.target_uid == TAIL_SUB_STD),
        "Min cands must emit affordable TAIL_SUB_STD when BIG/SPLIT are unaffordable"
    );
    assert!(
        !cands.iter().any(|c| c.kind == MON_TAIL_SLAM_KIND && c.target_uid == TAIL_SUB_BIG),
        "Min cands must NOT emit unaffordable TAIL_SUB_BIG at fat=78/100"
    );

    let aim = st.actors[0].tile;
    assert!(execute_mon_tail_slam_rs(&mut st, 2, aim), "AUTO Tail Slam must fall back to affordable tail_slam");
    assert_eq!(st.actors[2].ap, 5, "tail_slam costs 4 AP");
    assert_eq!(st.actors[2].fat, 98, "tail_slam costs 20 Fat (78 -> 98)");

    // 2. `canTail: true` with ONLY `tail_slam_big` in `skSlots` must NOT spuriously set `TAC_MON_TAIL_SLAM`!
    let mut tail_big_only = base_actor(10, 1, 6, 6);
    tail_big_only["isLind"] = json!(true);
    tail_big_only["canTail"] = json!(true);
    tail_big_only["skSlots"] = json!([
        ["actives.tail_slam_big", 4, 25, 1, 1, -5, 11, 100, 150, 35, 1]
    ]);
    let st2 = parse_scene(vec![base_actor(1, 0, 5, 6), tail_big_only], vec![], 9044);
    assert_eq!(st2.actors[1].tac_abil_mask & TAC_MON_TAIL_SLAM, 0, "canTail fallback must NOT pollute TAC_MON_TAIL_SLAM when skSlots has big variant");
    assert_ne!(st2.actors[1].tac_abil_mask & TAC_MON_TAIL_SLAM_BIG, 0);
}

#[test]
fn test_r4_35_audit16_26_faction_and_player_roster_spent_isolation() {
    // 1. Player Hold Steady (fac=1, nonPC=false) spends player roster + fac=1, NOT allied NPC (side=0, nonPC=true, fac=4)!
    let mut pc1 = base_actor(1, 0, 5, 6);
    pc1["fac"] = json!(1);
    pc1["nonPC"] = json!(false);
    pc1["canHold"] = json!(true);
    let mut pc2 = base_actor(2, 0, 5, 7);
    pc2["fac"] = json!(1);
    pc2["nonPC"] = json!(false);
    pc2["canHold"] = json!(true);
    let mut npc_ally = base_actor(3, 0, 4, 6);
    npc_ally["fac"] = json!(4);
    npc_ally["nonPC"] = json!(true);
    npc_ally["canHold"] = json!(true);
    let mut e_off1 = base_actor(4, 1, 8, 6);
    e_off1["fac"] = json!(5);
    e_off1["nonPC"] = json!(true);
    e_off1["canHold"] = json!(true);
    e_off1["skSlots"] = json!([
        ["actives.rf_blitzkrieg", 7, 30, 0, 4, 0, 8, 100, 0, 0],
        ["actives.rf_onslaught", 7, 30, 0, 4, 0, 8, 100, 0, 0],
        ["actives.rf_hold_steady", 7, 30, 0, 4, 0, 8, 100, 0, 0]
    ]);
    let mut e_off2 = base_actor(5, 1, 8, 7);
    e_off2["fac"] = json!(5);
    e_off2["nonPC"] = json!(true);
    e_off2["canHold"] = json!(true);
    e_off2["skSlots"] = json!([
        ["actives.rf_blitzkrieg", 7, 30, 0, 4, 0, 8, 100, 0, 0],
        ["actives.rf_onslaught", 7, 30, 0, 4, 0, 8, 100, 0, 0],
        ["actives.rf_hold_steady", 7, 30, 0, 4, 0, 8, 100, 0, 0]
    ]);
    let mut e_fac6 = base_actor(6, 1, 9, 6);
    e_fac6["fac"] = json!(6);
    e_fac6["nonPC"] = json!(true);
    e_fac6["canHold"] = json!(true);
    let mut st = parse_scene(vec![pc1, pc2, npc_ally, e_off1, e_off2, e_fac6], vec![], 9045);

    assert!(execute_hold_steady_rs(&mut st, 0));
    assert!(!execute_hold_steady_rs(&mut st, 1), "Same player roster brother must be spent");
    assert!(execute_hold_steady_rs(&mut st, 2), "Allied NPC in different faction (fac=4) must still be able to cast Hold Steady");

    // 2. AI Blitzkrieg & Onslaught mark ONLY self spent (second enemy officer in same faction can still cast!)
    assert!(execute_company_order_rs(&mut st, 3, ORD_SUB_BLITZKRIEG));
    assert!(!execute_company_order_rs(&mut st, 3, ORD_SUB_BLITZKRIEG), "Caster itself is spent");
    assert!(execute_company_order_rs(&mut st, 4, ORD_SUB_BLITZKRIEG), "AI Blitzkrieg must NOT spend other enemy officers");

    st.actors[3].ap = 9;
    st.actors[3].fat = 0;
    st.actors[4].ap = 9;
    st.actors[4].fat = 0;
    assert!(execute_company_order_rs(&mut st, 3, ORD_SUB_ONSLAUGHT));
    assert!(execute_company_order_rs(&mut st, 4, ORD_SUB_ONSLAUGHT), "AI Onslaught must NOT spend other enemy officers");

    // 3. AI Hold Steady spends same faction (fac=5), NOT different enemy faction (fac=6)!
    st.actors[3].ap = 9;
    st.actors[3].fat = 0;
    st.actors[4].ap = 9;
    st.actors[4].fat = 0;
    assert!(execute_hold_steady_rs(&mut st, 3));
    assert!(!execute_hold_steady_rs(&mut st, 4), "AI Hold Steady must spend same-faction officer (fac=5)");
    assert!(execute_hold_steady_rs(&mut st, 5), "AI Hold Steady must NOT spend another enemy faction (fac=6)");
}

#[test]
fn test_r4_36_audit31_deferred_death_burst_after_aoe_fifo_and_tier_stagger() {
    // Attacker at (5,6) has only 40 HP (will die from the first Death Burst = 80 raw dmg),
    // yet AoE Swing aiming at (6,6) hits BOTH (6,7) and (6,6) BEFORE deferred Death Bursts execute FIFO!
    let mut atk = base_actor(1, 0, 5, 6);
    atk["hp"] = json!(40);
    atk["hpMax"] = json!(200);
    atk["bArm"] = json!(0);
    atk["hArm"] = json!(0);
    atk["msk"] = json!(200);
    atk["dMin"] = json!(120);
    atk["dMax"] = json!(120);
    atk["dirM"] = json!(1.0);
    atk["is2H"] = json!(true);
    atk["canAoe"] = json!(true);
    atk["skSlots"] = json!([
        ["actives.swing", 6, 25, 1, 1, 0, 11, 100, 100, 100, 1]
    ]);
    let mut ud1 = base_actor(2, 1, 6, 7);
    ud1["isUd"] = json!(true);
    ud1["isDBurst"] = json!(true);
    ud1["will"] = json!(80);
    ud1["hp"] = json!(50);
    ud1["hpMax"] = json!(100);
    ud1["bArm"] = json!(0);
    ud1["hArm"] = json!(0);
    ud1["mdef"] = json!(0);
    let mut ud2 = base_actor(3, 1, 6, 6);
    ud2["isUd"] = json!(true);
    ud2["isDBurst"] = json!(true);
    ud2["will"] = json!(80);
    ud2["hp"] = json!(50);
    ud2["hpMax"] = json!(100);
    ud2["bArm"] = json!(0);
    ud2["hArm"] = json!(0);
    ud2["mdef"] = json!(0);
    let mut unacted_ally = base_actor(4, 0, 7, 6); // dist 1 from ud1 & ud2, outside (5,6)->(6,6) swing arc, unacted -> 1T stagger
    unacted_ally["hp"] = json!(300);
    unacted_ally["hpMax"] = json!(300);
    unacted_ally["turnStarted"] = json!(0);
    unacted_ally["turnDone"] = json!(0);
    let mut acted_ally = base_actor(5, 0, 4, 6); // dist 2 from ud2, already acted -> 2T stagger
    acted_ally["hp"] = json!(300);
    acted_ally["hpMax"] = json!(300);
    acted_ally["turnDone"] = json!(1);

    let mut st = parse_scene(vec![atk, ud1, ud2, unacted_ally, acted_ally], vec![], 9046);
    let aim_t = st.actors[2].tile; // (6,6): arc around (5,6) covers (6,6), (6,7), (5,7)
    let cand = CandidateAction {
        kind: AOE_SWING_KIND, slot_idx: -1,
        dest_tile: aim_t,
        target_uid: -1,
        prio_q: 90,
    };
    assert_eq!(execute_candidate_rs(&mut st, 0, &cand, 0), 1);
    assert!(!st.actors[1].alive() && !st.actors[2].alive(), "Deferred Death Burst must let AoE finish killing BOTH undead before firing");
    assert_eq!(st.actors[1].death_burst_used, 1);
    assert_eq!(st.actors[2].death_burst_used, 1);
    assert_eq!(st.n_pending_death_bursts, 0, "Deferred queue must be fully drained after AoE");
    assert_eq!(st.actors[3].stagger_turns, 1, "applyTierStagger: unacted victim gets 1 turn of Staggered");
    assert_eq!(st.actors[4].stagger_turns, 2, "applyTierStagger: already-acted victim gets 2 turns of Staggered");
}

#[test]
fn test_r4_37_audit39_passing_step_sword_fencer_blade_dancer_offhand_net_and_active_turn() {
    let mut foe = base_actor(10, 1, 6, 6);
    foe["hp"] = json!(500);
    foe["hpMax"] = json!(500);
    foe["mdef"] = json!(0);

    // 1. Cleaver (non-sword) with default psCfg=7 MUST NOT arm Passing Step!
    let mut clv = base_actor(1, 0, 5, 6);
    clv["msk"] = json!(200);
    clv["wepM"] = json!(2); // Cleaver
    clv["canPass"] = json!(true);
    let mut st1 = parse_scene(vec![clv, foe.clone()], vec![], 9047);
    let p1 = AttackProfile::primary_of(&st1.actors[0]);
    assert!(execute_attack(&mut st1, 0, 1, &p1));
    assert_eq!(st1.actors[0].passing_step_ready, 0, "Cleaver must NOT arm default sword-only Passing Step");

    // 2. Sword + offhand net blocks Passing Step unless `perk.rf_swordmaster_blade_dancer`!
    let mut sw_net = base_actor(1, 0, 5, 6);
    sw_net["msk"] = json!(200);
    sw_net["wepM"] = json!(16); // Sword
    sw_net["offNet"] = json!(true);
    sw_net["canPass"] = json!(true);
    let mut st2 = parse_scene(vec![sw_net.clone(), foe.clone()], vec![], 9048);
    let p2 = AttackProfile::primary_of(&st2.actors[0]);
    assert!(execute_attack(&mut st2, 0, 1, &p2));
    assert_eq!(st2.actors[0].passing_step_ready, 0, "Offhand net must block Passing Step when RequireOffhandFree is set");

    sw_net["perks"] = json!(["perk.rf_swordmaster_blade_dancer"]);
    let mut st2b = parse_scene(vec![sw_net, foe.clone()], vec![], 9049);
    let p2b = AttackProfile::primary_of(&st2b.actors[0]);
    assert!(execute_attack(&mut st2b, 0, 1, &p2b));
    assert_eq!(st2b.actors[0].passing_step_ready, 1, "Blade Dancer must allow Passing Step with offhand occupied");

    // 3. `rf_sword_thrust` (piercing) blocked by default, ALLOWED with `perk.rf_fencer`!
    let mut fenc = base_actor(1, 0, 5, 6);
    fenc["msk"] = json!(200);
    fenc["wepM"] = json!(16);
    fenc["canPass"] = json!(true);
    fenc["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 5, 9, 100, 100, 20, 163],
        ["actives.rf_sword_thrust", 4, 15, 1, 1, 0, 9, 100, 100, 30, 169]
    ]);
    let mut st3a = parse_scene(vec![fenc.clone(), foe.clone()], vec![], 9050);
    let p3a = AttackProfile::secondary_of(&st3a.actors[0]).unwrap();
    assert!(execute_attack(&mut st3a, 0, 1, &p3a));
    assert_eq!(st3a.actors[0].passing_step_ready, 0, "rf_sword_thrust without Fencer must NOT arm Passing Step");

    fenc["perks"] = json!(["perk.rf_fencer"]);
    let mut st3b = parse_scene(vec![fenc, foe.clone()], vec![], 9051);
    let p3b = AttackProfile::secondary_of(&st3b.actors[0]).unwrap();
    assert!(execute_attack(&mut st3b, 0, 1, &p3b));
    assert_eq!(st3b.actors[0].passing_step_ready, 1, "Fencer must allow piercing rf_sword_thrust to arm Passing Step");

    // 4. Assassin (`psCfg=0`, dagger) arms Passing Step; out-of-turn (`active_uid != atk_uid`) does NOT; QH clears ready & sword flag!
    let mut assn = base_actor(1, 0, 5, 6);
    assn["msk"] = json!(200);
    assn["wepM"] = json!(256); // Dagger
    assn["canPass"] = json!(true);
    assn["psCfg"] = json!(0);
    let mut st4 = parse_scene(vec![assn, foe.clone()], vec![], 9052);
    let p4 = AttackProfile::primary_of(&st4.actors[0]);
    st4.active_uid = 1; // NOT attacker's turn!
    assert!(execute_attack(&mut st4, 0, 1, &p4));
    assert_eq!(st4.actors[0].passing_step_ready, 0, "Out-of-turn attack must NOT arm Passing Step");
    st4.active_uid = 0;
    st4.actors[0].ap = 9;
    assert!(execute_attack(&mut st4, 0, 1, &p4));
    assert_eq!(st4.actors[0].passing_step_ready, 1, "Assassin (psCfg=0) must arm Passing Step with dagger on own turn");

    // QH swap clears passing_step_ready and stale FL2_HAS_SWORD_WEP
    let mut qh_sw = base_actor(1, 0, 5, 6);
    qh_sw["wepM"] = json!(16); // Sword
    qh_sw["hasQH"] = json!(true);
    qh_sw["bagPole"] = json!(true);
    qh_sw["canPass"] = json!(true);
    qh_sw["psRdy"] = json!(1);
    let mut st5 = parse_scene(vec![qh_sw, foe], vec![], 9053);
    assert_eq!(st5.actors[0].passing_step_ready, 1);
    assert_ne!(st5.actors[0].flags2 & FL2_HAS_SWORD_WEP, 0);
    assert!(execute_qh_swap(&mut st5, 0, QH_SUB_BAG_POLEARM));
    assert_eq!(st5.actors[0].passing_step_ready, 0, "QH swap must clear passing_step_ready");
    assert_eq!(st5.actors[0].flags2 & FL2_HAS_SWORD_WEP, 0, "QH swap to Polearm must clear stale FL2_HAS_SWORD_WEP");
}

#[test]
fn test_r4_38_audit48_rattle_blunt_hammer_vs_pierce_hammer_and_unhold() {
    let mut foe = base_actor(10, 1, 6, 6);
    foe["hp"] = json!(300);
    foe["hpMax"] = json!(300);
    foe["mdef"] = json!(0);

    // 1. Live Hammer Blunt (SDMG_KNOWN|BLUNT|WEP_HAMMER|IS_WEAPON = 197) applies Rattled
    let mut ham_b = base_actor(1, 0, 5, 6);
    ham_b["msk"] = json!(200);
    ham_b["wepM"] = json!(8);
    ham_b["hasRat"] = json!(true);
    ham_b["hasQH"] = json!(true);
    ham_b["bagPole"] = json!(true);
    ham_b["skSlots"] = json!([["actives.hammer", 4, 10, 1, 1, 0, 9, 100, 100, 40, 197]]);
    let mut st1 = parse_scene(vec![ham_b, foe.clone()], vec![], 9054);
    let p1 = AttackProfile::primary_of(&st1.actors[0]);
    assert!(execute_attack(&mut st1, 0, 1, &p1));
    assert_ne!(st1.actors[1].effects & EFF_RATTLED, 0, "Blunt Hammer attack must apply Rattled");

    // QH swap from Hammer to Polearm clears FL2_HAS_HAMMER_WEP
    assert!(execute_qh_swap(&mut st1, 0, QH_SUB_BAG_POLEARM));
    assert_eq!(st1.actors[0].flags2 & FL2_HAS_HAMMER_WEP, 0, "QH swap must clear stale FL2_HAS_HAMMER_WEP");

    // 2. Live Hammer Piercing-only (SDMG_KNOWN|PIERCING|WEP_HAMMER|IS_WEAPON = 201) MUST NOT apply Rattled
    let mut ham_p = base_actor(1, 0, 5, 6);
    ham_p["msk"] = json!(200);
    ham_p["wepM"] = json!(8);
    ham_p["hasRat"] = json!(true);
    ham_p["skSlots"] = json!([["actives.hammer", 4, 10, 1, 1, 0, 9, 100, 100, 40, 201]]);
    let mut st2 = parse_scene(vec![ham_p, foe.clone()], vec![], 9055);
    let p2 = AttackProfile::primary_of(&st2.actors[0]);
    assert!(execute_attack(&mut st2, 0, 1, &p2));
    assert_eq!(st2.actors[1].effects & EFF_RATTLED, 0, "Piercing-only Hammer attack must NOT apply Rattled");

    // 3. Unhold (`isUnhold: true`, `ratNoWep: true`, no hammer, SDMG_KNOWN|BLUNT = 5) DOES apply Rattled!
    let mut unh = base_actor(1, 1, 5, 6);
    unh["isUnhold"] = json!(true);
    unh["hasRat"] = json!(true);
    unh["ratNoWep"] = json!(true);
    unh["msk"] = json!(200);
    unh["skSlots"] = json!([["actives.sweep", 4, 16, 1, 1, 0, 9, 100, 100, 40, 5]]);
    let mut bro = foe;
    bro["side"] = json!(0);
    bro["fac"] = json!(0);
    let mut st3 = parse_scene(vec![bro, unh], vec![], 9056);
    let p3 = AttackProfile::primary_of(&st3.actors[1]);
    assert!(execute_attack(&mut st3, 1, 0, &p3));
    assert_ne!(st3.actors[0].effects & EFF_RATTLED, 0, "Unhold with ratNoWep + Blunt attack must apply Rattled without hammer");
}

#[test]
fn test_r4_39_audit52_live_skslots_no_hitchance_bypasses_miss_and_man_of_steel() {
    let mut atk = base_actor(1, 0, 5, 6);
    atk["msk"] = json!(1);
    atk["dMin"] = json!(100);
    atk["dMax"] = json!(100);
    atk["dirM"] = json!(0.50);
    atk["armM"] = json!(1.0);
    // 11th element = SDMG_KNOWN (1) | SDMG_NO_HITCHANCE (16) = 17
    atk["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 50, 17]]);
    let mut def_mos = base_actor(2, 1, 6, 6);
    def_mos["mdef"] = json!(999);
    def_mos["hp"] = json!(200);
    def_mos["hpMax"] = json!(200);
    def_mos["bArm"] = json!(200);
    def_mos["bArmMax"] = json!(200);
    def_mos["hArm"] = json!(200);
    def_mos["hArmMax"] = json!(200);
    def_mos["hasMoS"] = json!(true);

    let mut st_mos = parse_scene(vec![atk.clone(), def_mos.clone()], vec![], 9057);
    let mut def_no = def_mos;
    def_no["hasMoS"] = json!(false);
    let mut st_no = parse_scene(vec![atk, def_no], vec![], 9057);

    let p = AttackProfile::primary_of(&st_mos.actors[0]);
    assert!(p.no_hitchance, "SDMG_NO_HITCHANCE from skSlots must set AttackProfile.no_hitchance");
    assert!(execute_attack(&mut st_mos, 0, 1, &p));
    assert!(execute_attack(&mut st_no, 0, 1, &p));
    assert!(st_mos.actors[1].hp < 200, "no_hitchance attack must auto-hit even against 999 MDef");
    assert_eq!(st_mos.actors[1].hp, st_no.actors[1].hp, "no_hitchance attack must bypass Man of Steel direct damage reduction");
}

#[test]
fn test_r4_40_hard_invariants_struct_sizes_and_protocol() {
    assert_eq!(F_ENT, 68);
    assert_eq!(F_CAND, 36);
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(std::mem::size_of::<BagWeaponSlot>(), 16);
    assert_eq!(GEN88_PROTOCOL_VERSION, "gen88.round6.v1");
}
