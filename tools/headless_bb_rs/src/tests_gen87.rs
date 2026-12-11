//! Gen 87 Stage 1 Deterministic Regression & Architecture Unit Tests (`tests_gen87`, 14 mandatory gates).

use crate::combat::*;
use crate::enemy_bc::*;
use crate::hex::{compute_reachable, surrounded_count};
use crate::policy::*;
use crate::procgen::generate_procedural_battle;
use crate::search::*;
use crate::state::*;
use serde_json::{json, Value};
use std::path::Path;

fn make_flat_arena(w: usize, h: usize) -> FlatBattleState {
    let payload = json!({
        "w": w, "h": h, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 75, "mdef": 10, "rdef": 10, "init": 100, "dMin": 40, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 2, "side": 1, "x": 5, "y": 4, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    parse_live_public_json(&payload, 87000).expect("flat arena").0
}

#[test]
fn test_g87_skillslot16_no_truncation_13_skills() {
    let sk_slots = json!([
        ["actives.slash", 4, 8, 1, 1, 10, 9, 100, 100, 25],
        ["actives.indomitable", 5, 25, 0, 0, 0, 8, 100, 0, 0],
        ["actives.adrenaline", 1, 20, 0, 0, 0, 8, 100, 0, 0],
        ["actives.shieldwall", 4, 15, 0, 0, 0, 8, 100, 0, 0],
        ["actives.spearwall", 4, 23, 0, 0, 0, 8, 100, 0, 0],
        ["actives.riposte", 4, 19, 0, 0, 0, 8, 100, 0, 0],
        ["actives.rotation", 3, 19, 1, 1, 0, 136, 100, 0, 0],
        ["actives.footwork", 3, 15, 1, 1, 0, 136, 100, 0, 0],
        ["actives.split_shield", 6, 14, 1, 1, 0, 8, 100, 0, 0],
        ["actives.throw_net", 4, 11, 1, 2, 0, 8, 100, 0, 0],
        ["actives.disarm", 5, 16, 1, 3, -10, 9, 100, 0, 0],
        ["actives.decapitate", 4, 15, 1, 1, 0, 9, 125, 105, 30],
        ["actives.rf_swordmaster_charge", 5, 22, 1, 2, 0, 136, 150, 110, 35]
    ]);
    let payload = json!({
        "protocol_version": GEN87_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 10, "tq": [10, 20], "tiles": [],
        "actors": [
            {"id": 10, "side": 0, "x": 4, "y": 4, "hp": 90, "hpMax": 90, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 85, "rsk": 40, "mdef": 25, "rdef": 10, "init": 105, "dMin": 50, "dMax": 70, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0, "skSlots": sk_slots},
            {"id": 20, "side": 1, "x": 6, "y": 4, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 5, "init": 95, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();

    let (st, ruid) = parse_live_public_json(&payload, 87001).expect("parse 13 skills");
    let a = &st.actors[ruid];
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12, "SkillSlot must stay exact 12 bytes");
    assert_eq!(std::mem::size_of::<BagWeaponSlot>(), 16, "BagWeaponSlot must stay exact 16 bytes");
    assert_eq!(MAX_SKILL_SLOTS, 16);
    assert!(a.n_skill_slots >= 13, "All 13 live skills must fit without 8-slot truncation, got {}", a.n_skill_slots);
    // Verify 9th..13th skills survived intact with 10-tuple multipliers!
    assert_eq!(a.slot_ap_fat(SSID_SPLIT_SHIELD, 4, 18), (6, 14));
    assert_eq!(a.slot_ap_fat(SSID_THROW_NET, 5, 15), (4, 11));
    assert_eq!(a.slot_ap_fat(SSID_DISARM, 5, 20), (5, 16));
    assert_eq!(a.slot_ap_fat(SSID_DECAPITATE, 4, 20), (4, 15));
    let dec_sl = a.find_skill_slot(SSID_DECAPITATE).expect("decapitate slot #12");
    assert_eq!((dec_sl.dmg_mult_pct, dec_sl.arm_mult_pct, dec_sl.dir_mult_pct), (125, 105, 30));
    let jc_sl = a.find_skill_slot(SSID_SWORDMASTER_CHARGE).expect("swordmaster charge slot #13");
    assert_eq!((jc_sl.ap_cost, jc_sl.fat_cost, jc_sl.dmg_mult_pct, jc_sl.dir_mult_pct), (5, 22, 150, 35));
}

#[test]
fn test_g87_split_shield_2h_axe_6ap_live_slot() {
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 90, "hpMax": 90, "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200, "fat": 0, "fatMax": 120, "ap": 5, "apMax": 9, "msk": 85, "rsk": 30, "mdef": 15, "rdef": 5, "init": 100, "dMin": 70, "dMax": 95, "mor": 3, "pAp": 6, "pMaxR": 1, "is2H": true, "shDmg": 36, "turnDone": 0,
             "skSlots": [["actives.split_man", 6, 15, 1, 1, 0, 9, 100, 150, 40], ["actives.split_shield", 6, 18, 1, 1, 0, 8, 100, 0, 0]]},
            {"id": 2, "side": 1, "x": 5, "y": 4, "hp": 80, "hpMax": 80, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 25, "rdef": 15, "init": 90, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "shC": 48, "shM": 20, "sw": true, "turnDone": 0}
        ]
    }).to_string();

    let (mut st, ruid) = parse_live_public_json(&payload, 87002).expect("parse 2h split shield");
    // At 5 AP, 2H Split Shield (6 AP) MUST NOT be generated!
    let cands_5 = generate_candidates_rs(&st, ruid, 32);
    assert!(!cands_5.iter().any(|c| c.kind == 33), "2H Split Shield (6 AP) must NOT be generated at 5 AP!");
    // At 6 AP, MUST be generated and deduct exact 6 AP & 18 Fat!
    st.actors[ruid].ap = 6;
    let cands_6 = generate_candidates_rs(&st, ruid, 32);
    let ss_c = cands_6.iter().copied().find(|c| c.kind == 33).expect("2H Split Shield must generate at 6 AP");
    let res = execute_candidate_rs(&mut st, ruid, &ss_c, 0);
    assert_eq!(res, 1);
    assert_eq!(st.actors[ruid].ap, 0, "2H Split Shield must deduct exact 6 AP");
    assert_eq!(st.actors[ruid].fat, 18, "2H Split Shield must deduct exact 18 Fat");
    assert_eq!(st.actors[1].sh_cond, 12, "36 shield damage reduces 48 -> 12");

    // Offline 2H default fallback (no live slot) must also default to 6 AP, not 4 AP!
    let mut off = st.fast_clone(87003);
    off.actors[ruid].flags2 &= !FL2_LIVE_SKILLS;
    off.actors[ruid].n_skill_slots = 0;
    assert_eq!(off.actors[ruid].slot_ap_fat(SSID_SPLIT_SHIELD, if off.actors[ruid].is_2h() { 6 } else { 4 }, 18).0, 6);
}

#[test]
fn test_g87_take_aim_gen_exec_parity_and_handgonne() {
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 70, "hpMax": 70, "bArm": 90, "bArmMax": 90, "hArm": 90, "hArmMax": 90, "fat": 0, "fatMax": 100, "ap": 4, "apMax": 9, "msk": 45, "rsk": 85, "mdef": 5, "rdef": 15, "init": 105, "dMin": 35, "dMax": 75, "mor": 3, "pAp": 3, "pMaxR": 2, "isRng": true, "is2H": true, "canHGon": true, "isLoad": true, "ammo": 10, "turnDone": 0,
             "skSlots": [["actives.fire_handgonne", 3, 5, 1, 2, 10, 15, 100, 90, 25], ["actives.rf_take_aim", 2, 10, 0, 0, 0, 8, 100, 0, 0]]},
            {"id": 2, "side": 1, "x": 7, "y": 4, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 5, "rdef": 5, "init": 90, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();

    let (mut st, ruid) = parse_live_public_json(&payload, 87004).expect("parse handgonne take aim");
    // At fat=95/100 (only 5 fat left < 10 + 5), Take Aim MUST NOT be generated!
    st.actors[ruid].ap = 5;
    st.actors[ruid].fat = 95;
    let cands_low_fat = generate_candidates_rs(&st, ruid, 32);
    assert!(!cands_low_fat.iter().any(|c| c.kind == 12), "Take Aim must check fatigue gate in candidate generation");

    // At ap=4 (< ta_ap(2) + fire_handgonne(3) = 5), Take Aim expires onTurnEnd() so MUST NOT be wasted!
    st.actors[ruid].fat = 10;
    st.actors[ruid].ap = 4;
    let cands_low_ap = generate_candidates_rs(&st, ruid, 32);
    assert!(!cands_low_ap.iter().any(|c| c.kind == 12), "Take Aim must require ap >= ta_ap + fire_ap since effect expires onTurnEnd()");

    // At fat=10/100 and ap=5 (exact 2 AP Take Aim + 3 AP Fire Handgonne), Handgonner MUST legally generate & execute Take Aim!
    st.actors[ruid].ap = 5;
    let cands_ok = generate_candidates_rs(&st, ruid, 32);
    let ta_c = cands_ok.iter().copied().find(|c| c.kind == 12).expect("Loaded Handgonner must legally generate Take Aim");
    let res = execute_candidate_rs(&mut st, ruid, &ta_c, 0);
    assert_eq!(res, 1);
    assert_eq!(st.actors[ruid].ap, 3, "Take Aim (2 AP) leaves exact 3 AP to fire Handgonne this turn");
    assert_eq!(st.actors[ruid].fat, 20);
    assert_ne!(st.actors[ruid].effects & EFF_TAKE_AIM, 0);
}

#[test]
fn test_g87_rotation_footwork_net_disarm_slot_parity() {
    // Verify custom live SkillSlot AP/Fat & Range parity across Rotation(14), Footwork(19), ThrowNet(6),
    // Disarm(7), Repel(9 at dist 2), Decapitate(11), AimedShot(13), ShieldBash(32), ThrowDirt(34), ArrowKnee(17), SwordmasterCharge(44)!
    let mut b = make_flat_arena(16, 16);
    let t_me = b.actors[0].tile;
    let t_foe = b.actors[1].tile;
    // Place an adjacent ally at (4,5) and a dist-2 foe at (6,4)
    let t_ally = (4 * 16 + 5) as i16;
    let t_foe2 = (6 * 16 + 4) as i16;
    let mut ally = b.actors[0];
    ally.uid = 2;
    ally.tile = t_ally;
    ally.hp = 20;
    ally.hp_max = 80;
    b.actors[2] = ally;
    b.occ_actor[t_ally as usize] = 2;
    let mut foe2 = b.actors[1];
    foe2.uid = 3;
    foe2.tile = t_foe2;
    foe2.hp = 40;
    foe2.hp_max = 100;
    foe2.effects |= EFF_SHIELDWALL;
    b.actors[3] = foe2;
    b.occ_actor[t_foe2 as usize] = 3;
    b.n_actors = 4;

    // 1. Rotation (14) custom 3 AP / 17 Fat
    {
        let mut s = b.fast_clone(87010);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].skills |= SK_ROTATION;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_ROTATION, ap_cost: 3, fat_cost: 17, min_r: 1, max_r: 1, flags: SSLOT_FL_MOVE | SSLOT_FL_USABLE, ..Default::default() });
        // Place foe next to ally so ally is in ZoC
        let t_f_al = (5 * 16 + 5) as i16;
        s.occ_actor[t_foe as usize] = -1;
        s.actors[1].tile = t_f_al;
        s.occ_actor[t_f_al as usize] = 1;
        s.actors[0].ap = 3;
        let cands = generate_candidates_rs(&s, 0, 32);
        let rc = cands.iter().copied().find(|c| c.kind == 14).expect("Rotation at custom 3 AP");
        assert_eq!(execute_candidate_rs(&mut s, 0, &rc, 0), 1);
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (0, 17));
    }
    // 2. Footwork (19) custom 2 AP / 13 Fat
    {
        let mut s = b.fast_clone(87011);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].skills |= SK_FOOTWORK;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_FOOTWORK, ap_cost: 2, fat_cost: 13, min_r: 1, max_r: 1, flags: SSLOT_FL_MOVE | SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].ap = 2;
        let cands = generate_candidates_rs(&s, 0, 32);
        let fc = cands.iter().copied().find(|c| c.kind == 19).expect("Footwork at custom 2 AP");
        assert_eq!(execute_candidate_rs(&mut s, 0, &fc, 0), 1);
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (0, 13));
    }
    // 3. Throw Net (6) custom 4 AP / 11 Fat & range 1..2
    {
        let mut s = b.fast_clone(87012);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].skills |= SK_THROW_NET;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_THROW_NET, ap_cost: 4, fat_cost: 11, min_r: 1, max_r: 2, flags: SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].ap = 4;
        let cands = generate_candidates_rs(&s, 0, 32);
        let nc = cands.iter().copied().find(|c| c.kind == 6).expect("Throw Net at custom 4 AP");
        assert_eq!(execute_candidate_rs(&mut s, 0, &nc, 0), 1);
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (0, 11));
    }
    // 4. Disarm (7) custom 4 AP / 14 Fat & range 1..3
    {
        let mut s = b.fast_clone(87013);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].skills |= SK_DISARM;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_DISARM, ap_cost: 4, fat_cost: 14, min_r: 1, max_r: 3, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].ap = 4;
        let cands = generate_candidates_rs(&s, 0, 32);
        let dc = cands.iter().copied().find(|c| c.kind == 7).expect("Disarm at custom 4 AP");
        assert_eq!(execute_candidate_rs(&mut s, 0, &dc, 0), 1);
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (0, 14));
    }
    // 5. Repel (9, SSID_REPEL) at dist 2 (custom 5 AP / 16 Fat, range 2..2)
    {
        let mut s = b.fast_clone(87014);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].skills |= SK_KNOCK_BACK | SK_REPEL;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_REPEL, ap_cost: 5, fat_cost: 16, min_r: 2, max_r: 2, flags: SSLOT_FL_ATK | SSLOT_FL_MOVE | SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].ap = 5;
        let cands = generate_candidates_rs(&s, 0, 32);
        let rep = cands.iter().copied().find(|c| c.kind == 9 && c.target_uid == 3).expect("Repel must target dist-2 foe via slot_range!");
        assert_eq!(execute_candidate_rs(&mut s, 0, &rep, 0), 1);
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (0, 16));
    }
    // 6. Decapitate (11), Shield Bash (32), Throw Dirt (34)
    {
        let mut s = b.fast_clone(87015);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].skills |= SK_DECAPITATE | SK_SHIELD_BASH | SK_THROW_DIRT;
        s.actors[0].flags |= FL_HAS_SHIELD;
        s.actors[1].hp = 35;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_DECAPITATE, ap_cost: 3, fat_cost: 12, min_r: 1, max_r: 1, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_SHIELD_BASH, ap_cost: 3, fat_cost: 9, min_r: 1, max_r: 1, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_THROW_DIRT, ap_cost: 2, fat_cost: 4, min_r: 1, max_r: 1, flags: SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].ap = 9;
        let cands = generate_candidates_rs(&s, 0, 32);
        let c11 = cands.iter().copied().find(|c| c.kind == 11).expect("Decapitate");
        let c32 = cands.iter().copied().find(|c| c.kind == 32).expect("Shield Bash");
        let c34 = cands.iter().copied().find(|c| c.kind == 34).expect("Throw Dirt");
        let mut s1 = s.fast_clone(87016);
        assert_eq!(execute_candidate_rs(&mut s1, 0, &c11, 0), 1);
        assert_eq!((s1.actors[0].ap, s1.actors[0].fat), (6, 12));
        let mut s2 = s.fast_clone(87017);
        assert_eq!(execute_candidate_rs(&mut s2, 0, &c32, 0), 1);
        assert_eq!((s2.actors[0].ap, s2.actors[0].fat), (6, 9));
        let mut s3 = s.fast_clone(87018);
        assert_eq!(execute_candidate_rs(&mut s3, 0, &c34, 0), 1);
        assert_eq!((s3.actors[0].ap, s3.actors[0].fat), (7, 4));
    }
    // 7. Swordmaster Charge (44) fatigue gate in candidate generation!
    {
        let mut s = b.fast_clone(87019);
        s.occ_actor[t_foe as usize] = -1;
        s.actors[1].flags &= !FL_ALIVE;
        s.actors[0].flags |= FL_IS_2H;
        s.actors[0].flags2 |= FL2_LIVE_SKILLS | FL2_HAS_SWORD_WEP;
        s.actors[0].skills |= SK_JUGGERNAUT_CHARGE;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_SWORDMASTER_CHARGE, ap_cost: 5, fat_cost: 25, min_r: 1, max_r: 2, flags: SSLOT_FL_MOVE | SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].ap = 9;
        s.actors[0].fat = 110;
        s.actors[0].fat_max = 120; // only 10 fat left < 25!
        let c_no = generate_candidates_rs(&s, 0, 32);
        assert!(!c_no.iter().any(|c| c.kind == JUGGERNAUT_CHARGE_KIND), "Juggernaut Charge must respect fatigue gate in candidate gen!");
        let _ = t_me;
    }
}

#[test]
fn test_g87_zero_double_discount_primary_shieldwall_hook_puncture() {
    // Actor with live pre-discounted SkillSlots + Weapon/Shield Mastery + Vigorous Assault + Spear Mastery:
    // verify ZERO double-discounting across primary_of, step_and_attack, shieldwall, hook, puncture!
    let mut b = make_flat_arena(16, 16);
    // 1a. Primary attack with Vigorous Assault live pre-discounted at root (`live_tiles_moved_at_root=2`)
    {
        let mut s = b.fast_clone(87020);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].perks |= PERK_VIGOROUS_ASSAULT;
        s.actors[0].tiles_moved = 2;
        s.actors[0].live_tiles_moved_at_root = 2;
        s.actors[0].pri_ap = 4;
        s.actors[0].pri_fat = 10;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_PRIMARY_MELEE, ap_cost: 3, fat_cost: 9, min_r: 1, max_r: 1, dmg_mult_pct: 100, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, ..Default::default() });
        let p = AttackProfile::primary_of(&s.actors[0]);
        assert!(p.fat_is_final, "primary_of must mark fat_is_final=true");
        assert_eq!(p.ap_cost, 3, "Zero double-discount on live Vigorous Assault AP!");
        assert_eq!(p.fat_cost, 9, "Zero double-discount on live Vigorous Assault Fat!");
        assert!(execute_attack(&mut s, 0, 1, &p));
        assert_eq!(s.actors[0].ap, 6, "Deduct exact 3 AP (not double-discounted)");
        assert_eq!(s.actors[0].fat, 9, "Deduct exact 9 Fat (not double-discounted)");
    }
    // 1b. Spear Mastery live 0 AP / half-fat pre-baked at root (`tiles_moved = 0`)
    {
        let mut s = b.fast_clone(87025);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS | FL2_HAS_SPEAR_WEP;
        s.actors[0].perks |= PERK_MAST_SPEAR;
        s.actors[0].tiles_moved = 0;
        s.actors[0].live_spear_zero_baked = 1;
        s.actors[0].pri_ap = 4;
        s.actors[0].pri_fat = 10;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_PRIMARY_MELEE, ap_cost: 0, fat_cost: 5, min_r: 1, max_r: 1, dmg_mult_pct: 100, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, ..Default::default() });
        let p = AttackProfile::primary_of(&s.actors[0]);
        assert_eq!((p.ap_cost, p.fat_cost), (0, 5), "Zero double-discount on live Spear Mastery 0-AP slot!");
        assert!(execute_attack(&mut s, 0, 1, &p));
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (9, 5));
        // On 2nd swing (`spear_mastery_spent == 1`), Spear Mastery un-bakes to full 4 AP / 10 Fat!
        let p2 = AttackProfile::primary_of(&s.actors[0]);
        assert_eq!((p2.ap_cost, p2.fat_cost), (4, 10));
    }
    // 2. Shieldwall with Shield Mastery & live pre-discounted 15 Fat -> MUST deduct exact 15 Fat (NOT 11!)
    {
        let mut s = b.fast_clone(87021);
        s.actors[0].flags |= FL_HAS_SHIELD;
        s.actors[0].sh_cond = 32;
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].perks |= PERK_SHIELD_MASTERY;
        s.actors[0].skills |= SK_SHIELDWALL;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_SHIELDWALL, ap_cost: 4, fat_cost: 15, flags: SSLOT_FL_USABLE, ..Default::default() });
        let (sw_ap, sw_fat) = shieldwall_costs(&s, 0);
        assert_eq!((sw_ap, sw_fat), (4, 15));
        let t0 = s.actors[0].tile;
        assert_eq!(execute_candidate_rs(&mut s, 0, &CandidateAction { kind: 5, dest_tile: t0, target_uid: -1, prio_q: 90 }, 0), 1);
        assert_eq!(s.actors[0].fat, 15, "Shieldwall live slot must NOT double-discount fatigue!");
    }
    // 3. Hook (37) with Polearm Mastery & live 5 AP / 19 Fat -> MUST deduct exact 19 Fat (NOT 14!)
    {
        let mut s = b.fast_clone(87022);
        let t_f2 = (6 * 16 + 4) as i16;
        s.occ_actor[s.actors[1].tile as usize] = -1;
        s.actors[1].tile = t_f2;
        s.occ_actor[t_f2 as usize] = 1;
        s.actors[0].flags |= FL_IS_2H | FL_HAS_POLEARM_WEP;
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].perks |= PERK_MAST_POLEARM;
        s.actors[0].skills |= SK_HOOK;
        s.actors[0].hook_ap = 5;
        s.actors[0].hook_fat = 19;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_HOOK, ap_cost: 5, fat_cost: 19, min_r: 2, max_r: 2, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, ..Default::default() });
        let t0 = s.actors[0].tile;
        assert_eq!(execute_candidate_rs(&mut s, 0, &CandidateAction { kind: 37, dest_tile: t0, target_uid: 1, prio_q: 90 }, 0), 1);
        assert_eq!(s.actors[0].ap, 4);
        assert_eq!(s.actors[0].fat, 19, "Hook live slot must NOT double-discount fatigue!");
    }
    // 4. Puncture (42) with Dagger Mastery & live 3 AP / 15 Fat -> MUST deduct exact 15 Fat (NOT 11!)
    {
        let mut s = b.fast_clone(87023);
        s.actors[0].flags2 |= FL2_LIVE_SKILLS | FL2_HAS_DAGGER_WEP;
        s.actors[0].perks2 |= PERK2_MAST_DAGGER;
        s.actors[0].skills |= SK_PUNCTURE;
        s.actors[0].puncture_ap = 3;
        s.actors[0].puncture_fat = 15;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_PUNCTURE, ap_cost: 3, fat_cost: 15, min_r: 1, max_r: 1, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, ..Default::default() });
        let t0 = s.actors[0].tile;
        assert_eq!(execute_candidate_rs(&mut s, 0, &CandidateAction { kind: PUNCTURE_KIND, dest_tile: t0, target_uid: 1, prio_q: 90 }, 0), 1);
        assert_eq!(s.actors[0].ap, 6);
        assert_eq!(s.actors[0].fat, 15, "Puncture live slot must NOT double-discount fatigue!");
    }
    // 5. Step-and-Attack (54) fatigue gate uses `pri.fat_cost` directly (NOT double-discounted)
    {
        let mut s = b.fast_clone(87024);
        let t_f2 = (6 * 16 + 4) as i16;
        s.occ_actor[s.actors[1].tile as usize] = -1;
        s.actors[1].tile = t_f2;
        s.occ_actor[t_f2 as usize] = 1;
        s.actors[0].flags2 |= FL2_LIVE_SKILLS;
        s.actors[0].perks2 |= PERK2_MAST_AXE;
        s.actors[0].push_skill_slot(SkillSlot { ssid: SSID_PRIMARY_MELEE, ap_cost: 4, fat_cost: 12, min_r: 1, max_r: 1, dmg_mult_pct: 100, flags: SSLOT_FL_ATK | SSLOT_FL_USABLE, ..Default::default() });
        s.actors[0].fat_max = 100;
        s.actors[0].fat = 85; // 15 fat remaining; 1 step (4 fat) + 12 fat = 16 > 15 -> must NOT be generated!
        let cands = generate_candidates_rs(&s, 0, 32);
        assert!(!cands.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND), "step_and_attack must not double-discount primary fat!");
    }
    let _ = &mut b;
}

#[test]
fn test_g87_corpse_explosion_will_blunt_and_armor_slash() {
    let mut b = make_flat_arena(16, 16);
    let ct = b.actors[1].tile; // Occupied by enemy! (bgp_corpse_explosion allows occupied corpses!)
    b.corpse_tile[ct as usize] = CORPSE_PRESENT;
    b.corpse_max_hp[ct as usize] = 100;
    b.corpse_armor[ct as usize] = 80;

    // Place a friendly brother adjacent to corpse to verify ZERO friendly fire!
    let t_ally = (5 * 16 + 5) as i16;
    let mut ally = b.actors[0];
    ally.uid = 2;
    ally.tile = t_ally;
    ally.hp = 70;
    ally.body_arm = 100;
    ally.head_arm = 100;
    b.actors[2] = ally;
    b.occ_actor[t_ally as usize] = 2;
    b.n_actors = 3;

    // Mentor with Necro Mastery live slot: 3 AP / 9 Fat, will = 40 -> Blunt = floor(100*(0.20+40/400)) = 30; Cutting = floor(80*0.25) = 20 (1.5x armor = 30 arm dmg)
    b.actors[0].flags |= FL_CHIEF;
    b.actors[0].flags2 |= FL2_LIVE_SKILLS;
    b.actors[0].skills |= SK_CORPSE_EXP;
    b.actors[0].will = 40;
    b.actors[0].ap = 9;
    b.actors[0].fat = 0;
    b.actors[0].push_skill_slot(SkillSlot {
        ssid: SSID_CORPSE_EXPLOSION,
        ap_cost: 3,
        fat_cost: 9,
        min_r: 1,
        max_r: 6,
        flags: SSLOT_FL_ATK | SSLOT_FL_AOE | SSLOT_FL_USABLE,
        ..Default::default()
    });
    // Enemy has 100 body / 100 head armor -> with DamageDirect = 0.0, armor absorbs BOTH blunt (30) and cutting (20*1.5=30) -> total 60 armor lost, 0 HP lost!
    b.actors[1].hp = 100;
    b.actors[1].body_arm = 100;
    b.actors[1].head_arm = 100;

    let cands = generate_candidates_rs(&b, 0, 32);
    let ce_c = cands.iter().copied().find(|c| c.kind == 26 && c.dest_tile == ct)
        .expect("Corpse Explosion must be generated on occupied corpse even with adjacent ally!");
    let res = execute_candidate_rs(&mut b, 0, &ce_c, 0);
    assert_eq!(res, 1);
    assert_eq!(b.actors[0].ap, 6, "Necro Mastery Corpse Explosion must deduct exact 3 AP");
    assert_eq!(b.actors[0].fat, 9, "Necro Mastery Corpse Explosion must deduct exact 9 Fat");
    assert_eq!(b.corpse_tile[ct as usize], 0, "Corpse must be consumed");
    // Exact 2-stage armor absorption (`30 + 30 = 60` armor lost, 0 HP lost on 100/100 armor) + Staggered!
    let foe_arm_lost = (100 - b.actors[1].body_arm) + (100 - b.actors[1].head_arm);
    assert_eq!(foe_arm_lost, 60, "Blunt 30*1.0 + Cutting 20*1.5 must deal exact 60 armor damage");
    assert_eq!(b.actors[1].hp, 100, "DamageDirect = 0.0 -> 100/100 armor absorbs both hits with 0 direct HP leak");
    assert_ne!(b.actors[1].effects & EFF_STAGGERED, 0, "Surviving foe must receive EFF_STAGGERED");
    assert!(b.actors[1].stagger_turns >= 2);
    // Adjacent ally untouched!
    assert_eq!((b.actors[2].hp, b.actors[2].body_arm, b.actors[2].head_arm), (70, 100, 100));
}

#[test]
fn test_g87_bag_weapon_slot2_real_named_stats() {
    let payload = json!({
        "protocol_version": GEN87_PROTOCOL_VERSION,
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 80, "hpMax": 80, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9, "msk": 85, "rsk": 85, "mdef": 10, "rdef": 10, "init": 100, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasQH": true, "bagPole": true, "bagHGon": true, "turnDone": 0,
             "bagSlots": [
                [1, 5, 12, 1, 2, 10, 72, 95, 145, 35, 0, 1],
                [4, 3, 4,  1, 2, 10, 45, 85, 110, 25, 4, 15]
             ]},
            {"id": 2, "side": 1, "x": 6, "y": 4, "hp": 90, "hpMax": 90, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 5, "rdef": 5, "init": 90, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();

    let (st, ruid) = parse_live_public_json(&payload, 87007).expect("parse bagSlots");
    assert_eq!(st.actors[ruid].n_bag_weapons, 2);

    // 1. Swap to Named 2H Polearm -> preserves exact named damage (72-95), arm 1.45, dir 0.35, 5 AP / 12 Fat!
    let mut s_pole = st.fast_clone(87008);
    assert!(execute_qh_swap(&mut s_pole, ruid, QH_SUB_BAG_POLEARM));
    assert_eq!((s_pole.actors[ruid].dmg_min, s_pole.actors[ruid].dmg_max), (72, 95));
    assert!((s_pole.actors[ruid].arm_mult - 1.45).abs() < 1e-3);
    assert!((s_pole.actors[ruid].dir_mult - 0.35).abs() < 1e-3);
    assert_eq!(s_pole.actors[ruid].slot_ap_fat(SSID_PRIMARY_MELEE, 6, 14), (5, 12));

    // 2. Swap to Named Handgonne -> preserves 45-85 dmg, arm 1.10, and exact 3 AP / 4 Fat (NOT hardcoded 10 Fat!)
    let mut s_hg = st.fast_clone(87009);
    assert!(execute_qh_swap(&mut s_hg, ruid, QH_SUB_BAG_HANDGONNE));
    assert_eq!((s_hg.actors[ruid].dmg_min, s_hg.actors[ruid].dmg_max), (45, 85));
    assert!((s_hg.actors[ruid].arm_mult - 1.10).abs() < 1e-3);
    assert_eq!(s_hg.actors[ruid].slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 10), (3, 4));
    assert_ne!(s_hg.actors[ruid].flags & FL_IS_LOADED, 0);
}

#[test]
fn test_g87_terrain_mv_costs_swamp_4ap_and_pathfinder() {
    // Tile (5,4) is Swamp (bad=2); tile (4,5) is Forest/Rough (bad=1); tile (3,4) is Flat (bad=0).
    let make_swamp = |mv_c: [i64; 6], pf: bool| -> (FlatBattleState, usize) {
        let payload = json!({
            "protocol_version": GEN87_PROTOCOL_VERSION,
            "w": 12, "h": 12, "round": 1, "night": false, "oath": 0, "g82Living": true,
            "rootId": 1, "tq": [1, 2],
            "tiles": [[5, 4, 0, 2, 0, 0, 0], [4, 5, 0, 1, 0, 0, 0]],
            "actors": [
                {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 5, "init": 100, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "hasPF": pf, "mvC": mv_c, "turnDone": 0},
                {"id": 2, "side": 1, "x": 10, "y": 4, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 5, "rdef": 5, "init": 90, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
            ]
        }).to_string();
        parse_live_public_json(&payload, 87030).expect("parse swamp")
    };
    let swamp_t = 5 * 12 + 4;
    let rough_t = 4 * 12 + 5;
    let flat_t = 3 * 12 + 4;

    let (st_no_pf, u1) = make_swamp([2, 4, 3, 6, 4, 14], false);
    assert_eq!(st_no_pf.map.bad_terrain[swamp_t], 2, "Swamp must decode as bad_terrain=2");
    let rg1 = compute_reachable(&st_no_pf, u1, 9);
    assert_eq!((rg1.best_ap[flat_t], rg1.best_fat[flat_t]), (2, 4));
    assert_eq!((rg1.best_ap[rough_t], rg1.best_fat[rough_t]), (3, 6));
    assert_eq!((rg1.best_ap[swamp_t], rg1.best_fat[swamp_t]), (4, 14), "Non-PF Swamp step must cost exact 4 AP / 14 Fat");

    let (st_pf, u2) = make_swamp([2, 2, 2, 3, 3, 7], true);
    let rg2 = compute_reachable(&st_pf, u2, 9);
    assert_eq!((rg2.best_ap[swamp_t], rg2.best_fat[swamp_t]), (3, 7), "Pathfinder Swamp step must cost exact 3 AP / 7 Fat");
}

#[test]
fn test_g87_high_ground_line_lock_no_premature_descent() {
    // Replay Davkul R3 high-ground ridge scenario (`telemetry_rs_1796956857_70868.jsonl`):
    // 3 brothers on x=7..8 Level=1 ridge vs 3 pure-melee cultists on flat x=11..13 -> ZERO brothers descend!
    let payload = json!({
        "w": 24, "h": 24, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 153041,
        "tq": [153041, 152684, 152685, 154904, 154905, 154906],
        "tiles": [
            [7, 13, 1, 0, 0, 0, 0], [7, 14, 1, 0, 0, 0, 0], [7, 15, 1, 0, 0, 0, 0],
            [8, 13, 1, 0, 0, 0, 0], [8, 14, 1, 0, 0, 0, 0], [8, 15, 1, 0, 0, 0, 0]
        ],
        "actors": [
            {"id": 153041, "side": 0, "x": 8, "y": 13, "hp": 60, "hpMax": 60, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 5, "init": 100, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 152684, "side": 0, "x": 8, "y": 14, "hp": 66, "hpMax": 66, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 15, "rdef": 10, "init": 95, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 152685, "side": 0, "x": 8, "y": 15, "hp": 64, "hpMax": 64, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 5, "init": 92, "dMin": 30, "dMax": 50, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "turnDone": 0},
            {"id": 154904, "side": 1, "x": 11, "y": 13, "hp": 70, "hpMax": 70, "bArm": 45, "bArmMax": 45, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 85, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 154905, "side": 1, "x": 12, "y": 14, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 84, "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 154906, "side": 1, "x": 13, "y": 15, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 82, "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();

    let (st0, _) = parse_live_public_json(&payload, 87040).expect("parse davkul hg");
    for uid in 0..3 {
        let mut st = st0.fast_clone(87041 + uid as u64);
        let orig_t = st.actors[uid].tile;
        let cands = generate_candidates_rs(&st, uid, 32);
        for c in &cands {
            if matches!(c.kind, 16 | MOVE_ENGAGE_KIND | STEP_AND_ATTACK_KIND) {
                assert!(st.map.levels[c.dest_tile as usize] >= 1, "Brother {} must not descend via kind={}", uid, c.kind);
            }
        }
        let res = step_actor_regime(&mut st, uid, REGIME_DEFAULT);
        assert!(res == 0 || res == 2, "Elevated brother {} must Wait/Hold on ridge, got res={}", uid, res);
        assert_eq!(st.actors[uid].tile, orig_t, "Elevated brother {} must stay on ridge", uid);
    }
}

#[test]
fn test_g87_no_backrow_spearwall_behind_engaged_frontline() {
    // 1. Exact reproduction of Davkul live telemetry `telemetry_rs_1796963803_26168.jsonl`:
    //    - F#119 (R7): Spearman 152684@(14,16) behind engaged frontline 153041@(16,15), 153035@(16,17), 153053@(17,17)
    //    - F#138 (R9): Spearman 152684@(16,14) behind engaged frontline 153141@(17,14), 193575@(16,15) blocking all facing hexes!
    let make_f119 = json!({
        "w": 24, "h": 24, "round": 7, "night": false, "oath": 0, "g82Living": true,
        "rootId": 152684, "tq": [152684, 193525], "tiles": [],
        "actors": [
            {"id": 152684, "side": 0, "x": 14, "y": 16, "hp": 66, "hpMax": 66, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 15, "rdef": 10, "init": 90, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0, "skSlots": [["actives.thrust", 4, 10, 1, 1, 20, 9, 100, 70, 25], ["actives.spearwall", 4, 30, 0, 0, 0, 8, 100, 0, 0]]},
            {"id": 152683, "side": 0, "x": 14, "y": 18, "hp": 64, "hpMax": 64, "bArm": 20, "bArmMax": 20, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 50, "rsk": 30, "mdef": 5, "rdef": 0, "init": 85, "dMin": 20, "dMax": 30, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "isChief": true, "turnDone": 1},
            {"id": 153035, "side": 0, "x": 16, "y": 17, "hp": 50, "hpMax": 50, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 95, "dMin": 20, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 153041, "side": 0, "x": 16, "y": 15, "hp": 60, "hpMax": 60, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 97, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 153053, "side": 0, "x": 17, "y": 17, "hp": 56, "hpMax": 56, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 98, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 153141, "side": 0, "x": 15, "y": 15, "hp": 60, "hpMax": 60, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 103,"dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 193524, "side": 1, "x": 17, "y": 15, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 82, "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 193525, "side": 1, "x": 18, "y": 16, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 84, "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 193526, "side": 1, "x": 18, "y": 17, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 81, "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1}
        ]
    }).to_string();
    let (mut st119, u119) = parse_live_public_json(&make_f119, 87050).expect("parse F#119");
    let pot119 = evaluate_spearwall_potential_rs(&st119, u119);
    assert!(!pot119.valid_for_cand, "F#119 @(14,16) behind engaged frontline must have valid_for_cand=false: {:?}", pot119);
    let c119 = generate_candidates_rs(&st119, u119, 32);
    assert!(!c119.iter().any(|c| c.kind == 35), "F#119 MUST NOT generate Spearwall (kind=35)!");
    let _ = step_actor_regime(&mut st119, u119, REGIME_DEFAULT);
    assert_eq!(st119.actors[u119].effects & EFF_SPEARWALL, 0, "F#119 step_actor_regime must NOT trigger Spearwall!");

    let make_f138 = json!({
        "w": 24, "h": 24, "round": 9, "night": false, "oath": 0, "g82Living": true,
        "rootId": 152684, "tq": [152684, 193525], "tiles": [],
        "actors": [
            {"id": 152684, "side": 0, "x": 16, "y": 14, "hp": 66, "hpMax": 66, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 58, "rsk": 30, "mdef": 15, "rdef": 10, "init": 90, "dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0, "skSlots": [["actives.thrust", 4, 10, 1, 1, 20, 9, 100, 70, 25], ["actives.spearwall", 4, 30, 0, 0, 0, 8, 100, 0, 0]]},
            {"id": 153141, "side": 0, "x": 17, "y": 14, "hp": 60, "hpMax": 60, "bArm": 15, "bArmMax": 15, "hArm": 0,  "hArmMax": 0,  "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 103,"dMin": 25, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 193575, "side": 0, "x": 16, "y": 15, "hp": 110,"hpMax": 110,"bArm": 150,"bArmMax": 150,"hArm": 140,"hArmMax": 140,"fat": 0, "fatMax": 100, "ap": 0, "apMax": 9, "msk": 72, "rsk": 30, "mdef": 15,"rdef": 10,"init": 92, "dMin": 40, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1},
            {"id": 193524, "side": 1, "x": 17, "y": 15, "hp": 5,  "hpMax": 70, "bArm": 0,  "bArmMax": 35, "hArm": 0,  "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 82, "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 193525, "side": 1, "x": 18, "y": 16, "hp": 70, "hpMax": 70, "bArm": 35, "bArmMax": 35, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 84, "dMin": 20, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (mut st138, u138) = parse_live_public_json(&make_f138, 87051).expect("parse F#138");
    let pot138 = evaluate_spearwall_potential_rs(&st138, u138);
    assert!(!pot138.valid_for_cand, "F#138 @(16,14) with 0 open facing hexes must have valid_for_cand=false: {:?}", pot138);
    let c138 = generate_candidates_rs(&st138, u138, 32);
    assert!(!c138.iter().any(|c| c.kind == 35), "F#138 MUST NOT generate Spearwall (kind=35)!");
    let _ = step_actor_regime(&mut st138, u138, REGIME_DEFAULT);
    assert_eq!(st138.actors[u138].effects & EFF_SPEARWALL, 0, "F#138 step_actor_regime must NOT trigger Spearwall!");

    // 2. Positive sanity: unscreened frontline spearman at df=2 with open facing hexes STILL legally generates Spearwall!
    let make_front_ok = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 6, "y": 6, "hp": 70, "hpMax": 70, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 15, "rdef": 10, "init": 100, "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0, "skSlots": [["actives.thrust", 4, 10, 1, 1, 20, 9, 100, 70, 25], ["actives.spearwall", 4, 30, 0, 0, 0, 8, 100, 0, 0]]},
            {"id": 2, "side": 0, "x": 6, "y": 7, "hp": 70, "hpMax": 70, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 5, "init": 95, "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 3, "side": 1, "x": 8, "y": 6, "hp": 70, "hpMax": 70, "bArm": 50, "bArmMax": 50, "hArm": 50, "hArmMax": 50, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 55, "rsk": 30, "mdef": 5, "rdef": 0, "init": 85, "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (st_ok, u_ok) = parse_live_public_json(&make_front_ok, 87052).expect("parse front ok");
    assert!(evaluate_spearwall_potential_rs(&st_ok, u_ok).valid_for_cand);
    assert!(generate_candidates_rs(&st_ok, u_ok, 32).iter().any(|c| c.kind == 35));
}

#[test]
fn test_g87_ebc_v3_ancient_shieldwall_and_beast_flank_cands() {
    // 1. Ancient Skeleton Shieldbearer + Ancient Pike Skeleton formation candidates & features f[48], f[49]
    let payload_anc = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3, 4], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 5, "y": 6, "hp": 80, "hpMax": 80, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 20, "rdef": 10, "init": 95, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 2, "side": 1, "x": 7, "y": 6, "hp": 55, "hpMax": 55, "bArm": 120, "bArmMax": 120, "hArm": 120, "hArmMax": 120, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 20, "rdef": 15, "init": 70, "dMin": 25, "dMax": 40, "mor": 5, "pAp": 4, "pMaxR": 1, "hasSh": true, "isSkel": true, "turnDone": 0, "skSlots": [["actives.slash", 4, 10, 1, 1, 0, 9], ["actives.shieldwall", 4, 12, 0, 0, 0, 8]]},
            {"id": 3, "side": 1, "x": 8, "y": 7, "hp": 55, "hpMax": 55, "bArm": 120, "bArmMax": 120, "hArm": 120, "hArmMax": 120, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 20, "rdef": 15, "init": 70, "dMin": 25, "dMax": 40, "mor": 5, "pAp": 4, "pMaxR": 1, "hasSh": true, "isSkel": true, "turnDone": 0, "skSlots": [["actives.slash", 4, 10, 1, 1, 0, 9], ["actives.shieldwall", 4, 12, 0, 0, 0, 8]]},
            {"id": 4, "side": 1, "x": 9, "y": 6, "hp": 55, "hpMax": 55, "bArm": 90,  "bArmMax": 90,  "hArm": 90,  "hArmMax": 90,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 10, "rdef": 10, "init": 65, "dMin": 50, "dMax": 70, "mor": 5, "pAp": 5, "pMaxR": 2, "is2H": true, "isSkel": true, "turnDone": 0}
        ]
    }).to_string();
    let (mut st_a, _) = parse_live_public_json(&payload_anc, 87060).expect("parse ancient");
    st_a.actors[1].flags |= FL_SKELETON | FL_HAS_SHIELD;
    st_a.actors[2].flags |= FL_SKELETON | FL_HAS_SHIELD;
    st_a.actors[3].flags |= FL_SKELETON;
    // Shield skeleton #2 (`uid=2`) generates Step+Shieldwall next to shield skeleton #1 (`f[48] > 0`)!
    let (c_sh, n_sh) = generate_enemy_bc_cands(&st_a, 2);
    let ctx_sh = EbcTurnCtx::build(&st_a, 2, None);
    let has_adj_sh_cand = (0..n_sh).any(|i| {
        let f = extract_ebc_features_ctx(&st_a, 2, &ctx_sh, &c_sh[i]);
        c_sh[i].act_type == EACT_STEP_AND_SHIELDWALL && f[48] > 0.0
    });
    assert!(has_adj_sh_cand, "Ancient shield skeleton must generate adjacent-shieldwall candidate with f[48] > 0");

    // Pike skeleton #3 (`uid=3`) generates formation move/attack behind shield skeleton (`f[49] == 1.0`)!
    let (c_pk, n_pk) = generate_enemy_bc_cands(&st_a, 3);
    let ctx_pk = EbcTurnCtx::build(&st_a, 3, None);
    let has_behind_sh = (0..n_pk).any(|i| {
        let f = extract_ebc_features_ctx(&st_a, 3, &ctx_pk, &c_pk[i]);
        f[49] > 0.5
    });
    assert!(has_behind_sh, "Ancient pike skeleton must generate candidate directly behind shield ally (f[49]==1.0)");

    // 2. Beast wide-flank candidate avoiding player shield frontline toward backline archer (`f[52] > 0`)
    let payload_bst = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 6, "y": 6, "hp": 80, "hpMax": 80, "bArm": 220, "bArmMax": 220, "hArm": 220, "hArmMax": 220, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 25, "rdef": 15, "init": 90, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 2, "side": 0, "x": 4, "y": 6, "hp": 60, "hpMax": 60, "bArm": 60,  "bArmMax": 60,  "hArm": 50,  "hArmMax": 50,  "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 40, "rsk": 85, "mdef": 5,  "rdef": 10, "init": 105,"dMin": 40, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 7, "isRanged": true, "turnDone": 0},
            {"id": 3, "side": 1, "x": 9, "y": 6, "hp": 90, "hpMax": 90, "bArm": 0,   "bArmMax": 0,   "hArm": 0,   "hArmMax": 0,   "fat": 0, "fatMax": 100, "ap": 12,"apMax": 12,"msk": 65, "rsk": 30, "mdef": 10, "rdef": 10, "init": 130,"dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (mut st_b, _) = parse_live_public_json(&payload_bst, 87061).expect("parse beast");
    st_b.actors[2].flags |= FL_BEAST;
    let (c_bs, n_bs) = generate_enemy_bc_cands(&st_b, 2);
    let ctx_bs = EbcTurnCtx::build(&st_b, 2, None);
    let has_flank_bypass = (0..n_bs).any(|i| {
        let f = extract_ebc_features_ctx(&st_b, 2, &ctx_bs, &c_bs[i]);
        c_bs[i].act_type == EACT_MOVE_FLANK && f[52] > 0.0
    });
    assert!(has_flank_bypass, "Beast must generate wide-flank candidate bypassing shield frontline (f[52] > 0)");

    // 3. 2nd-action remaining 4 AP Shieldwall feature f[50] == 1.0
    st_a.actors[1].used_skill = 1;
    st_a.actors[1].ap = 4;
    let (c_sec, n_sec) = generate_enemy_bc_cands(&st_a, 1);
    let ctx_sec = EbcTurnCtx::build(&st_a, 1, None);
    let sw_i = (0..n_sec).find(|&i| c_sec[i].act_type == EACT_SHIELDWALL).expect("2nd-act shieldwall cand");
    let f_sec = extract_ebc_features_ctx(&st_a, 1, &ctx_sec, &c_sec[sw_i]);
    assert!((f_sec[50] - 1.0).abs() < 1e-6, "f[50] must equal 1.0 on 2nd-action rem 4..5 AP Shieldwall");
}

#[test]
fn test_g87_ebc_v3_single_core_overhead_under_15pct() {
    // Validate 56-dim EBC2 model size < 8.5 KB, round-trip byte exactness, and single-core playout overhead < 15%!
    let mut m = EnemyBcModel::default();
    for h in 0..EBC_HIDDEN_DIM {
        m.b1[h] = 0.05 * ((h as f32) - 16.0) * 0.01;
        m.w2[h] = if h % 2 == 0 { 0.12 } else { -0.10 };
        for j in 0..EBC_FEAT_DIM {
            m.w1[h][j] = ((h * 7 + j * 13) % 19) as f32 * 0.005 - 0.045;
        }
    }
    let bytes = m.to_bytes();
    assert_eq!(bytes.len(), 7884, "56->32->1 + 7x16 EBC2 must be exact 7,884 bytes (< 8.5 KB)");
    assert!(bytes.len() < 8500);
    let m2 = EnemyBcModel::from_bytes(&bytes).expect("parse EBC2 bytes");
    assert_eq!(m2.feat_dim, 56);
    let test_f = [0.25f32; EBC_FEAT_DIM];
    assert!((m.score_cand(2, 6, &test_f) - m2.score_cand(2, 6, &test_f)).abs() < 1e-6);

    // Load real enemy_bc_v3.bin if already trained, else use our synthetic 56-dim EBC2 model
    let v3_path = Path::new("../headless_bb/data/enemy_bc_v3.bin");
    if v3_path.exists() {
        load_enemy_bc_file(v3_path.to_str().unwrap()).expect("load enemy_bc_v3.bin");
    } else {
        load_enemy_bc_bytes(&bytes).expect("load synthetic EBC2");
    }
    let report_str = bench_ebc_single_core_throughput(24, 87012);
    let rep: Value = serde_json::from_str(&report_str).expect("parse throughput json");
    let deg = rep["degradation_pct"].as_f64().unwrap_or(99.0);
    assert!(deg < 15.0, "EBC2 single-core overhead MUST stay < 15%, got {:.2}% ({})", deg, report_str);
}

#[test]
fn test_g87_backward_compat_gen86_snapshots_and_ebc1() {
    // 1. Backward compatibility with EBC1 (48-dim enemy_bc_v1.bin / enemy_bc_v2.bin)
    for rel in ["../headless_bb/data/enemy_bc_v1.bin", "../headless_bb/data/enemy_bc_v2.bin"] {
        let p = Path::new(rel);
        if p.exists() {
            let raw = std::fs::read(p).expect("read legacy EBC1");
            let m = EnemyBcModel::from_bytes(&raw).expect("load EBC1 48-dim");
            assert_eq!(m.feat_dim, 48);
            let b = generate_procedural_battle(87070, 1, 0, 1);
            let ctx = EbcTurnCtx::build(&b, 0, None);
            let (cands, nc) = generate_enemy_bc_cands(&b, 0);
            if nc > 0 {
                let f = extract_ebc_features_ctx(&b, 0, &ctx, &cands[0]);
                let bz = m.precompute_turn_hidden(&ctx.base_f, ctx.fam);
                let s1 = m.score_cand(ctx.fam, cands[0].act_type as usize, &f);
                let s2 = m.score_cand_with_base(ctx.fam, cands[0].act_type as usize, &bz, &f);
                assert!((s1 - s2).abs() < 1e-5, "EBC1 fast path must match score_cand bit-exactly");
            }
        }
    }

    // 2. Backward compatibility with legacy Gen 86 7-tuple `skSlots` live JSON (no protocol_version / bagSlots / mvC)
    let legacy_live = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2], "tiles": [[5, 4, 0, 1, 0, 0, 0]],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 5, "init": 100, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
             "skSlots": [["actives.slash", 4, 10, 1, 1, 10, 9], ["actives.shieldwall", 4, 20, 0, 0, 0, 8]]},
            {"id": 2, "side": 1, "x": 8, "y": 4, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 5, "rdef": 5, "init": 90, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (st_l, ruid) = parse_live_public_json(&legacy_live, 87071).expect("parse legacy 7-tuple JSON");
    assert_eq!(st_l.actors[ruid].slot_ap_fat(SSID_PRIMARY_MELEE, 4, 10), (4, 10));
    assert_eq!(st_l.actors[ruid].mv_ap, [2, 3, 4], "Missing mvC must cleanly init default mv_ap");

    // 3. Backward compatibility with frozen Gen 86 offline snapshot dataset
    let dev_p = Path::new("../headless_bb/data/snapshots_dev_gen86.json");
    if dev_p.exists() {
        let txt = std::fs::read_to_string(dev_p).expect("read snapshots_dev_gen86.json");
        let root: Value = serde_json::from_str(&txt).expect("parse dev96 root");
        let snaps = root["snapshots"].as_object().expect("snapshots map");
        assert!(snaps.len() >= 96);
        for (idx, (_k, item)) in snaps.iter().take(5).enumerate() {
            let s = serde_json::to_string(item).unwrap();
            let b = parse_snapshot_json(&s, 87080 + idx as u64).expect("parse Gen 86 snapshot");
            assert!(b.n_actors >= 2);
        }
    }
}

#[test]
fn test_g87_stage2_category_protected_brake_slot() {
    // Build 10 candidates:
    //   0: default (kind=0)
    //   1..=6: offensive / advance arms (kinds 53, 54, 46, 16, 10, 38) ranked highest in Stage 1
    //   7: wait (kind=1) ranked #7
    //   8: move_retreat (kind=47) ranked #8
    //   9: move_cover (kind=15) ranked #9
    let cands = vec![
        CandidateAction { kind: 0, dest_tile: 0, target_uid: -1, prio_q: 100 },
        CandidateAction { kind: ATTACK_PRIMARY_KIND, dest_tile: 0, target_uid: 1, prio_q: 95 },
        CandidateAction { kind: STEP_AND_ATTACK_KIND, dest_tile: 1, target_uid: 1, prio_q: 94 },
        CandidateAction { kind: MOVE_ENGAGE_KIND, dest_tile: 2, target_uid: 1, prio_q: 93 },
        CandidateAction { kind: 16, dest_tile: 3, target_uid: -1, prio_q: 92 },
        CandidateAction { kind: 10, dest_tile: 0, target_uid: 2, prio_q: 91 },
        CandidateAction { kind: AOE_SWING_KIND, dest_tile: 1, target_uid: 1, prio_q: 90 },
        CandidateAction { kind: 1, dest_tile: 0, target_uid: -1, prio_q: 80 },             // Wait (best brake)
        CandidateAction { kind: MOVE_RETREAT_KIND, dest_tile: 4, target_uid: -1, prio_q: 78 },
        CandidateAction { kind: 15, dest_tile: 5, target_uid: -1, prio_q: 75 },
    ];
    let scored_alts = vec![
        (100.0, 1usize), (98.0, 2), (96.0, 3), (94.0, 4), (92.0, 5), (90.0, 6),
        (85.0, 7), (80.0, 8), (75.0, 9),
    ];

    // A-Class ON: seat #6 (`arm 6`) MUST be replaced by best brake arm (`arm 7`, Wait)!
    let cont_a = select_stage2_contenders(&cands, &scored_alts, 6, true);
    assert_eq!(cont_a.len(), 6);
    assert_eq!(cont_a[5], 7, "Seat 6 must be replaced by highest-ranked brake arm (kind=1)");
    assert!(cont_a[..5] == [1, 2, 3, 4, 5]);

    // A-Class OFF: keeps raw top-6 `[1..=6]` without replacement
    let cont_off = select_stage2_contenders(&cands, &scored_alts, 6, false);
    assert_eq!(cont_off, vec![1, 2, 3, 4, 5, 6]);

    // If cands[0] is already an in-place brake (Wait / Hold-Pass), no forced replacement occurs!
    let mut cands_idle_base = cands.clone();
    cands_idle_base[0].kind = HOLD_PASS_KIND;
    let cont_idle = select_stage2_contenders(&cands_idle_base, &scored_alts, 6, true);
    assert_eq!(cont_idle, vec![1, 2, 3, 4, 5, 6]);

    // B-Class Sequential Halving (`Top-8 -> Top-3` by `d_i + 0.65 * se_i`):
    let cont_8 = select_stage2_contenders(&cands, &scored_alts, 8, true);
    assert_eq!(cont_8.len(), 8);
    assert!(cont_8.contains(&7), "Top-8 pool already contains brake arm 7");
    let mut g_diff_sum = vec![0.0f64; 10];
    let mut g_diff_sq = vec![0.0f64; 10];
    let g_pair_n = vec![12u32; 10];
    // Give arms 7 (mean +14.0), 3 (mean +9.0), and 8 (mean +6.5) the highest UCB scores!
    let means = [0.0, 1.0, 2.0, 9.0, -2.0, 0.5, 3.0, 14.0, 6.5, 0.0];
    for a in 1..10 {
        g_diff_sum[a] = means[a] * 12.0;
        g_diff_sq[a] = means[a] * means[a] * 12.0 + 11.0 * 4.0; // var=4 -> se=0.577
    }
    let top3 = halve_stage2_contenders(&cont_8, &g_diff_sum, &g_diff_sq, &g_pair_n, 3);
    assert_eq!(top3, vec![7, 3, 8], "B-Class Sequential Halving must prune 8 contenders cleanly to exact Top-3!");
}

#[test]
fn test_g87_swamp_dynamic_atk_def_penalty_and_escape() {
    // Helper: move actor uid directly to (nx, ny) on an open test map
    let move_to = |st: &mut FlatBattleState, uid: usize, nx: usize, ny: usize| {
        let old = st.actors[uid].tile as usize;
        if st.occ_actor[old] == uid as i16 {
            st.occ_actor[old] = -1;
        }
        let nt = (nx * st.map.height + ny) as i16;
        st.actors[uid].tile = nt;
        st.occ_actor[nt as usize] = uid as i16;
    };

    // 1. Dry-root bro steps into Swamp (`bad == 2`): MSk/MDef/RDef x0.75, RSk unchanged!
    let dry_payload = json!({
        "w": 12, "h": 12, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3],
        "tiles": [[5, 4, 0, 2, 0, 0, 0]], // (5,4) is Swamp (bad=2)
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 80, "rsk": 70, "mdef": 20, "rdef": 20, "init": 100, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 2, "side": 1, "x": 5, "y": 5, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 70, "rsk": 70, "mdef": 10, "rdef": 10, "init": 90, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 3, "side": 1, "x": 8, "y": 4, "hp": 70, "hpMax": 70, "bArm": 50, "bArmMax": 50, "hArm": 50, "hArmMax": 50, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 50, "rsk": 80, "mdef": 10, "rdef": 10, "init": 95, "dMin": 30, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 7, "isRng": true, "isBow": true, "turnDone": 0}
        ]
    }).to_string();
    let (mut st, u0) = parse_live_public_json(&dry_payload, 87101).expect("parse dry swamp");
    let melee_p = AttackProfile::primary_of(&st.actors[u0]);
    let mut ranged_p = AttackProfile::primary_of(&st.actors[2]);
    ranged_p.is_ranged = true;
    ranged_p.dist_pen = 0;

    // On dry (4,4): MSk=80 vs MDef=10 -> 70; Enemy melee 70 vs MDef=20 -> 50; Enemy ranged 80 vs RDef=20 -> 60
    assert!((st.actor_swamp_stat_mult(u0) - 1.0).abs() < 1e-5);
    assert_eq!(calc_hitchance(&st, u0, 1, &melee_p), 70);
    assert_eq!(calc_hitchance(&st, 1, u0, &melee_p), 50);
    assert_eq!(calc_hitchance(&st, 2, u0, &ranged_p), 60);
    let rsk_hit_dry = calc_hitchance(&st, u0, 2, &ranged_p);

    // Step into swamp (5,4): MSk 80->60 (-20), MDef 20->15 (+5 enemy hit), RDef 20->15 (+5 enemy hit), RSk unchanged!
    move_to(&mut st, u0, 5, 4);
    assert!((st.actor_swamp_stat_mult(u0) - 0.75).abs() < 1e-5);
    assert_eq!(calc_hitchance(&st, u0, 1, &melee_p), 50, "Dry->Swamp attacker MSk must scale x0.75 (80->60)");
    assert_eq!(calc_hitchance(&st, 1, u0, &melee_p), 55, "Dry->Swamp defender MDef must scale x0.75 (20->15)");
    assert_eq!(calc_hitchance(&st, 2, u0, &ranged_p), 65, "Dry->Swamp defender RDef must scale x0.75 (20->15)");
    assert_eq!(calc_hitchance(&st, u0, 2, &ranged_p), rsk_hit_dry, "terrain.swamp must NOT penalize attacker RSk");

    // 2. Root ALREADY in Swamp (`inSwp: true`, already-baked stats 60/15/15): zero double-discount on swamp + exact restore on dry escape!
    let baked_payload = json!({
        "w": 12, "h": 12, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3],
        "tiles": [[5, 4, 0, 2, 0, 0, 0]],
        "actors": [
            {"id": 1, "side": 0, "x": 5, "y": 4, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 60, "rsk": 70, "mdef": 15, "rdef": 15, "init": 100, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "inSwp": true, "turnDone": 0},
            {"id": 2, "side": 1, "x": 5, "y": 5, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 70, "rsk": 70, "mdef": 10, "rdef": 10, "init": 90, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 3, "side": 1, "x": 8, "y": 4, "hp": 70, "hpMax": 70, "bArm": 50, "bArmMax": 50, "hArm": 50, "hArmMax": 50, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 50, "rsk": 80, "mdef": 10, "rdef": 10, "init": 95, "dMin": 30, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 7, "isRng": true, "isBow": true, "turnDone": 0}
        ]
    }).to_string();
    let (mut st_b, ub) = parse_live_public_json(&baked_payload, 87102).expect("parse baked swamp");
    assert!((st_b.actor_swamp_stat_mult(ub) - 1.0).abs() < 1e-5, "Root inSwp=true on swamp must NOT double-discount");
    assert_eq!(calc_hitchance(&st_b, ub, 1, &melee_p), 50);
    assert_eq!(calc_hitchance(&st_b, 1, ub, &melee_p), 55);
    assert_eq!(calc_hitchance(&st_b, 2, ub, &ranged_p), 65);
    // Escape to dry land (4,4): stats divide by 0.75 -> exact 80 / 20 / 20!
    move_to(&mut st_b, ub, 4, 4);
    assert!((st_b.actor_swamp_stat_mult(ub) - (1.0 / 0.75)).abs() < 1e-4);
    assert_eq!(calc_hitchance(&st_b, ub, 1, &melee_p), 70, "Swamp->Dry escape must restore MSk (60/0.75=80)");
    assert_eq!(calc_hitchance(&st_b, 1, ub, &melee_p), 50, "Swamp->Dry escape must restore MDef (15/0.75=20)");
    assert_eq!(calc_hitchance(&st_b, 2, ub, &ranged_p), 60, "Swamp->Dry escape must restore RDef (15/0.75=20)");

    // 3. Terrain-immune units (`immSwp: true`, Ghost, or `inSwp: false` while standing on swamp): always 1.0x!
    let imm_payload = json!({
        "w": 12, "h": 12, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3],
        "tiles": [[5, 4, 0, 2, 0, 0, 0], [6, 4, 0, 2, 0, 0, 0]],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 80, "hpMax": 80, "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 40, "mdef": 20, "rdef": 20, "init": 100, "dMin": 20, "dMax": 30, "mor": 5, "pAp": 4, "pMaxR": 1, "immSwp": true, "turnDone": 0},
            {"id": 2, "side": 1, "x": 6, "y": 4, "hp": 80, "hpMax": 80, "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 40, "mdef": 10, "rdef": 10, "init": 90, "dMin": 20, "dMax": 30, "mor": 5, "pAp": 4, "pMaxR": 1, "inSwp": false, "turnDone": 0},
            {"id": 3, "side": 1, "x": 5, "y": 5, "hp": 40, "hpMax": 40, "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 40, "mdef": 30, "rdef": 30, "init": 110, "dMin": 15, "dMax": 25, "mor": 5, "pAp": 4, "pMaxR": 1, "isGhost": true, "turnDone": 0}
        ]
    }).to_string();
    let (mut st_i, _) = parse_live_public_json(&imm_payload, 87103).expect("parse immune swamp");
    move_to(&mut st_i, 0, 5, 4); // explicit immSwp moving onto swamp
    assert!((st_i.actor_swamp_stat_mult(0) - 1.0).abs() < 1e-5);
    assert!(!st_i.actor_has_active_swamp_penalty(0));
    move_to(&mut st_i, 1, 7, 4); // inferred immune (`inSwp: false` on swamp) moving to dry
    assert!((st_i.actor_swamp_stat_mult(1) - 1.0).abs() < 1e-5);
    move_to(&mut st_i, 2, 6, 4); // ghost moving onto swamp
    assert!((st_i.actor_swamp_stat_mult(2) - 1.0).abs() < 1e-5);

    // 4. Offline `parse_snapshot_json` with `tile_type = 6` (Swamp) and NO explicit live tags: auto-aligns!
    let mut tiles_snap = Vec::new();
    for x in 0..8 {
        for y in 0..8 {
            let tt = if x == 3 && y == 3 { 6 } else { 0 };
            tiles_snap.push(json!([x, y, 0, tt, if tt == 6 { 1 } else { 0 }, 0, 0, 0]));
        }
    }
    let snap = json!({
        "map": {"width": 8, "height": 8, "isNight": false, "tiles": tiles_snap},
        "actors": [
            {"id": 1, "side": "P", "cls": "player", "x": 3, "y": 3, "hp": 80, "hpMax": 80, "fat": 0, "fatMax": 100, "fatRec": 15, "ap": 9, "apMax": 9, "morale": 3,
             "baseProps": {"msk": 80, "rsk": 40, "mdef": 20, "rdef": 20, "brav": 55, "init": 100},
             "props": {"msk": 60, "rsk": 40, "mdef": 15, "rdef": 15, "brav": 55, "init": 100, "dmgMin": 30, "dmgMax": 45},
             "items": {}, "perks": [], "effects": [], "skills": []},
            {"id": 2, "side": "E", "cls": "ghost", "x": 3, "y": 4, "hp": 40, "hpMax": 40, "fat": 0, "fatMax": 100, "fatRec": 15, "ap": 9, "apMax": 9, "morale": 5,
             "baseProps": {"msk": 60, "rsk": 40, "mdef": 30, "rdef": 30, "brav": 90, "init": 100},
             "props": {"msk": 60, "rsk": 40, "mdef": 30, "rdef": 30, "brav": 90, "init": 100, "dmgMin": 15, "dmgMax": 25},
             "items": {}, "perks": [], "effects": ["racial.ghost"], "skills": []}
        ]
    }).to_string();
    let mut st_sn = parse_snapshot_json(&snap, 87104).expect("parse swamp snapshot");
    assert_eq!(st_sn.map.bad_terrain[st_sn.actors[0].tile as usize], 2);
    assert!((st_sn.actor_swamp_stat_mult(0) - 1.0).abs() < 1e-5, "Snapshot swamp-spawn must auto-bake (1.0x in swamp)");
    move_to(&mut st_sn, 0, 2, 3); // escape to dry
    assert!((st_sn.actor_swamp_stat_mult(0) - (1.0 / 0.75)).abs() < 1e-4, "Snapshot swamp-spawn escape must restore /0.75");
    move_to(&mut st_sn, 1, 3, 3); // ghost onto swamp
    assert!((st_sn.actor_swamp_stat_mult(1) - 1.0).abs() < 1e-5, "Snapshot ghost on swamp must remain 1.0x immune");
}

#[test]
fn test_g87_live_surround_backstabber_long_reach_and_surr_props() {
    // Target at (5,5); adjacent attacker #0 at (4,5); adjacent helper #1 at (5,4); 2-hex Long Reach polearm #2 at (3,5)
    let payload = json!({
        "w": 12, "h": 12, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3, 4], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 5, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 10, "init": 100, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "hasBStab": true, "surrB": 10, "turnDone": 0},
            {"id": 2, "side": 0, "x": 5, "y": 4, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 10, "init": 95, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "surrB": 10, "turnDone": 0},
            {"id": 3, "side": 0, "x": 3, "y": 5, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 10, "rdef": 10, "init": 90, "dMin": 40, "dMax": 55, "mor": 3, "pAp": 5, "pMaxR": 2, "wepM": 1, "hasLR": true, "turnDone": 0},
            {"id": 4, "side": 1, "x": 5, "y": 5, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 60, "rsk": 30, "mdef": 20, "rdef": 10, "init": 85, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "surrD": 5, "turnDone": 0}
        ]
    }).to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87110).expect("parse surround live");
    assert_ne!(st.actors[0].perks & PERK_BACKSTABBER, 0);
    assert_eq!(st.actors[0].surr_bonus, 10.0);
    assert_eq!(st.actors[1].surr_bonus, 10.0);
    assert_ne!(st.actors[2].perks2 & PERK2_LONG_REACH, 0);
    assert_eq!(st.actors[3].surr_def, 5.0);

    // Target (5,5) is surrounded by 2 adjacent foes (#0, #1) + 1 2-hex Polearm Long Reach (#2) -> count = 3 -> surr_cnt = 2!
    assert_eq!(surrounded_count(&st, 3), 3, "2 adjacent + 1 Polearm Long Reach at dist 2 must yield surround count 3");
    let mut prof = AttackProfile::primary_of(&st.actors[0]);
    prof.hit_bonus = 0;
    // Neutralize Reach differential for exact arithmetic check
    st.actors[0].aff_reach = 0;
    st.actors[1].aff_reach = 0;
    st.actors[3].aff_reach = 0;

    // Attacker #0 (`hasBStab: true, surrB: 10`): eff_sb must be 10 (NOT 15 double-counted!), minus surrD 5 -> +5/stack * 2 = +10 -> 60 - 20 + 10 = 50!
    assert_eq!(calc_hitchance(&st, 0, 3, &prof), 50, "Backstabber + surrB=10 must NOT double-count, and surrD=5 must subtract 5/stack");
    // Attacker #1 (Wolf/Hyena innate `surrB: 10` without Backstabber): identical +5/stack * 2 = +10 -> 50!
    assert_eq!(calc_hitchance(&st, 1, 3, &prof), 50, "Innate surrB=10 (Wolf/Hyena/Draugr) must yield +10/stack before surrD");

    // Backstabber with omitted `surrB` (default 5.0) must still double to 10.0!
    st.actors[0].surr_bonus = 5.0;
    assert_eq!(calc_hitchance(&st, 0, 3, &prof), 50, "Backstabber with default surr_bonus=5 must upgrade to 10/stack");

    // Remove target `surrD` -> +10/stack * 2 = +20 -> 60 - 20 + 20 = 60!
    st.actors[3].surr_def = 0.0;
    assert_eq!(calc_hitchance(&st, 0, 3, &prof), 60);

    // Non-polearm weapon (`FL2_HAS_SWORD_WEP` without `FL_HAS_POLEARM_WEP`) must NOT count for Long Reach!
    st.actors[2].flags &= !FL_HAS_POLEARM_WEP;
    st.actors[2].flags2 |= FL2_HAS_SWORD_WEP;
    assert_eq!(surrounded_count(&st, 3), 2, "Non-polearm weapon must NOT trigger Reforged perk.rf_long_reach");
    assert_eq!(calc_hitchance(&st, 0, 3, &prof), 50, "With surr_cnt dropping from 2 to 1, hit chance must drop by 10 (60->50)");
}

#[test]
fn test_g87_reforged_lone_wolf_dynamic_activate_and_break() {
    let move_to = |st: &mut FlatBattleState, uid: usize, nx: usize, ny: usize| {
        let old = st.actors[uid].tile as usize;
        if st.occ_actor[old] == uid as i16 {
            st.occ_actor[old] = -1;
        }
        let nt = (nx * st.map.height + ny) as i16;
        st.actors[uid].tile = nt;
        st.occ_actor[nt as usize] = uid as i16;
    };

    // 1. Root ACTIVE Lone Wolf (`hasLW: true, lwAct: true`, stats already x1.15 baked: 92/69/23/23/69):
    //    - Ally #1 at dist=2 (allowed: <=1 at dist 2!), Allies #2/#3/#4 at dist=3 (unlimited!), Wardog #5 at dist=1 (different fac=2 -> allowed!)
    let active_payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3, 10], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "fac": 1, "x": 6, "y": 6, "hp": 110, "hpMax": 110, "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 92, "rsk": 69, "mdef": 23, "rdef": 23, "brav": 69, "init": 100, "dMin": 50, "dMax": 70, "mor": 3, "pAp": 4, "pMaxR": 1, "hasLW": true, "lwAct": true, "turnDone": 0},
            {"id": 2, "side": 0, "fac": 1, "x": 4, "y": 6, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 10, "brav": 55, "init": 95, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 3, "side": 0, "fac": 1, "x": 3, "y": 6, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 10, "brav": 55, "init": 92, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 4, "side": 0, "fac": 1, "x": 3, "y": 5, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 10, "brav": 55, "init": 90, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 5, "side": 0, "fac": 2, "x": 5, "y": 6, "hp": 50, "hpMax": 50, "bArm": 30, "bArmMax": 30, "hArm": 0, "hArmMax": 0, "fat": 0, "fatMax": 100, "ap": 12, "apMax": 12, "msk": 55, "rsk": 0, "mdef": 10, "rdef": 10, "brav": 60, "init": 120, "dMin": 20, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 10, "side": 1, "fac": 3, "x": 7, "y": 6, "hp": 90, "hpMax": 90, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 80, "mdef": 20, "rdef": 20, "brav": 55, "init": 88, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (mut st, lw) = parse_live_public_json(&active_payload, 87120).expect("parse active lw");
    st.actors[lw].aff_reach = 0;
    st.actors[5].aff_reach = 0;
    let mp = AttackProfile::primary_of(&st.actors[lw]);
    let mut rp = AttackProfile::primary_of(&st.actors[5]);
    rp.is_ranged = true;
    rp.dist_pen = 0;

    // Valid at root (0 same-fac at d=1, 1 at d=2, 2 at d=3, wardog fac=2 at d=1): mult MUST be 1.0 (zero double-mult!)
    assert!(st.actor_lone_wolf_valid_pos(lw), "0 at d=1, 1 at d=2, 2 at d=3, different-fac dog at d=1 must satisfy Reforged Lone Wolf");
    assert!((st.actor_lone_wolf_stat_mult(lw) - 1.0).abs() < 1e-5, "Root active Lone Wolf must NOT double-multiply!");
    assert_eq!(calc_hitchance(&st, lw, 5, &mp), 72); // 92 - 20
    assert_eq!(calc_hitchance(&st, lw, 5, &rp), 49); // 69 - 20
    assert_eq!(calc_hitchance(&st, 5, lw, &mp), 57); // 80 - 23
    assert_eq!(calc_hitchance(&st, 5, lw, &rp), 57); // 80 - 23
    assert!((st.actor_effective_bravery(lw) - 69.0).abs() < 1e-4);
    let g_before = extract_public_graph(&st, lw, false);
    let msk_feat_active = g_before.ent_feats[8];

    // Check `tile_breaks_allied_lone_wolf`: moving Ally #2 (uid=2) to (4,7) (dist=2 from (6,6), 2nd ally in d=2!) OR (6,5) (dist=1) breaks LW!
    let t_d2_second = (4 * 16 + 7) as i16;
    let t_d1_adj = (6 * 16 + 5) as i16;
    let t_d3_safe = (3 * 16 + 7) as i16;
    assert_eq!(st.map.tile_dist(st.actors[lw].tile, t_d2_second), 2);
    assert!(st.tile_breaks_allied_lone_wolf(2, t_d2_second), "2nd ally entering dist=2 MUST break Reforged Lone Wolf!");
    assert!(st.tile_breaks_allied_lone_wolf(2, t_d1_adj), "Ally entering dist=1 MUST break Reforged Lone Wolf!");
    assert!(!st.tile_breaks_allied_lone_wolf(2, t_d3_safe), "Ally staying at dist=3 MUST NOT break Lone Wolf!");

    // Move Ally #2 to (4,7) -> 2 allies at dist=2 -> BREAKS Lone Wolf -> stats drop by /1.15 (92->80, 69->60, 23->20, 23->20, 69->60)!
    move_to(&mut st, 2, 4, 7);
    assert!(!st.actor_lone_wolf_valid_pos(lw), "2 living allies at dist=2 must break Reforged Lone Wolf");
    assert!((st.actor_lone_wolf_stat_mult(lw) - (1.0 / 1.15)).abs() < 1e-4);
    assert_eq!(calc_hitchance(&st, lw, 5, &mp), 60, "Broken LW MSk must revoke 92/1.15=80 -> 80-20=60");
    assert_eq!(calc_hitchance(&st, lw, 5, &rp), 40, "Broken LW RSk must revoke 69/1.15=60 -> 60-20=40");
    assert_eq!(calc_hitchance(&st, 5, lw, &mp), 60, "Broken LW MDef must revoke 23/1.15=20 -> 80-20=60");
    assert_eq!(calc_hitchance(&st, 5, lw, &rp), 60, "Broken LW RDef must revoke 23/1.15=20 -> 80-20=60");
    assert!((st.actor_effective_bravery(lw) - 60.0).abs() < 1e-4, "Broken LW Bravery must revoke 69/1.15=60");
    let g_broken = extract_public_graph(&st, lw, false);
    assert!(g_broken.ent_feats[8] < msk_feat_active - 0.10, "Afterstate NN ent_feats must reflect Lone Wolf stat drop!");

    // Killing that 2nd dist=2 ally restores Lone Wolf immediately (dead allies do not count)!
    st.actors[2].flags &= !FL_ALIVE;
    assert!(st.actor_lone_wolf_valid_pos(lw), "Dead ally at dist=2 must NOT break Lone Wolf");
    assert!((st.actor_lone_wolf_stat_mult(lw) - 1.0).abs() < 1e-5);

    // 2. Root BROKEN/CROWDED Lone Wolf (`hasLW: true, lwAct: false`, unbuffed 80/60/20/20/60, ally adjacent at d=1):
    //    Stepping out activates x1.15 (92/69/23/23/69), AND `generate_candidates_rs` emits a Lone Wolf spacing candidate!
    let crowded_payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "fac": 1, "x": 6, "y": 6, "hp": 110, "hpMax": 110, "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 80, "rsk": 60, "mdef": 20, "rdef": 20, "brav": 60, "init": 100, "dMin": 50, "dMax": 70, "mor": 3, "pAp": 4, "pMaxR": 1, "hasLW": true, "lwAct": false, "turnDone": 0},
            {"id": 2, "side": 0, "fac": 1, "x": 5, "y": 6, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 10, "brav": 55, "init": 95, "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 10, "side": 1, "fac": 3, "x": 11, "y": 6, "hp": 90, "hpMax": 90, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 80, "mdef": 20, "rdef": 20, "brav": 55, "init": 88, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (mut st_c, lwc) = parse_live_public_json(&crowded_payload, 87121).expect("parse crowded lw");
    st_c.actors[lwc].aff_reach = 0;
    st_c.actors[2].aff_reach = 0;
    assert!(!st_c.actor_lone_wolf_valid_pos(lwc));
    assert!((st_c.actor_lone_wolf_stat_mult(lwc) - 1.0).abs() < 1e-5);
    assert!((st_c.actor_effective_bravery(lwc) - 60.0).abs() < 1e-4);

    // Candidate generator must offer at least one `move_cover` (kind=15) tile that activates Lone Wolf!
    let cands_c = generate_candidates_rs(&st_c, lwc, 32);
    assert!(
        cands_c.iter().any(|c| c.kind == 15 && st_c.tile_satisfies_own_lone_wolf(lwc, c.dest_tile)),
        "Crowded Lone Wolf MUST generate a valid-spacing move_cover candidate to activate +15% buff!"
    );

    // Step Lone Wolf out to (8,6) (dist=3 from ally (5,6), dist=3 from enemy (11,6) -> valid!)
    move_to(&mut st_c, lwc, 8, 6);
    assert!(st_c.actor_lone_wolf_valid_pos(lwc));
    assert!((st_c.actor_lone_wolf_stat_mult(lwc) - 1.15).abs() < 1e-5);
    assert!((st_c.actor_effective_bravery(lwc) - 69.0).abs() < 1e-4, "Activated LW Bravery must jump 60*1.15=69");
    // Move enemy adjacent to (9,6) to verify exact melee/ranged hit & def +15% boost
    move_to(&mut st_c, 2, 9, 6);
    assert_eq!(calc_hitchance(&st_c, lwc, 2, &mp), 72, "Activated LW MSk 80*1.15=92 -> 92-20=72");
    assert_eq!(calc_hitchance(&st_c, lwc, 2, &rp), 49, "Activated LW RSk 60*1.15=69 -> 69-20=49");
    assert_eq!(calc_hitchance(&st_c, 2, lwc, &mp), 57, "Activated LW MDef 20*1.15=23 -> 80-23=57");
    assert_eq!(calc_hitchance(&st_c, 2, lwc, &rp), 57, "Activated LW RDef 20*1.15=23 -> 80-23=57");
}

#[test]
fn test_g87_phase_eb_mirror_and_ranged_shootout_gate() {
    use crate::plan_b_eval::effective_phase_eb_g_open;

    // 1. Pure-melee PvE opening (d_min = 6, 0 ranged/caster foes) -> full high g_open (> 0.90)
    let payload_melee = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10, 11], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 6, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 15, "rdef": 10, "init": 100, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 2, "side": 0, "x": 4, "y": 7, "hp": 70, "hpMax": 70, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 40, "rsk": 80, "mdef": 10, "rdef": 15, "init": 105, "dMin": 40, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 7, "isRng": true, "isBow": true, "turnDone": 0},
            {"id": 10, "side": 1, "x": 10, "y": 6, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 5, "init": 90, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 11, "side": 1, "x": 10, "y": 7, "hp": 80, "hpMax": 80, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 5, "init": 88, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (mut st, _) = parse_live_public_json(&payload_melee, 87130).expect("parse phase_eb");
    let go_pure_melee = effective_phase_eb_g_open(&st, 0);
    assert!(go_pure_melee > 0.90, "Pure-melee PvE opening must keep high phase_eb g_open, got {go_pure_melee}");

    // 2. Own ranged actor (uid=1) -> strictly 0.0 (never choke take_aim / aimed_shot / cover!)
    assert_eq!(effective_phase_eb_g_open(&st, 1), 0.0, "Own ranged unit must use agile phase_eb=0.0");

    // 3. Fair Mirror (`is_mirror == true`) -> strictly 0.0 (preserve agile Q_sym opening tempo!)
    st.is_mirror = true;
    assert_eq!(effective_phase_eb_g_open(&st, 0), 0.0, "Fair Mirror must bypass phase_eb tightening");
    st.is_mirror = false;

    // 4. Ranged shootout: 1 enemy archer -> attenuated (0.35x); 2 enemy ranged/casters -> strictly 0.0!
    st.actors[2].flags |= FL_IS_RANGED | FL_IS_BOW;
    let go_one_rng = effective_phase_eb_g_open(&st, 0);
    assert!((go_one_rng - 0.35 * go_pure_melee).abs() < 1e-4, "1 enemy ranged should attenuate phase_eb to 0.35x");
    st.actors[3].flags |= FL_IS_RANGED | FL_IS_XBOW;
    assert_eq!(effective_phase_eb_g_open(&st, 0), 0.0, ">=2 enemy ranged/casters shootout must use agile phase_eb=0.0");
}

#[test]
fn test_g87_unloaded_crossbow_reloads_and_preserves_reload_ap() {
    let payload = json!({
        "w": 14, "h": 14, "round": 4, "night": false, "oath": 0, "g82Living": true,
        "rootId": 100, "tq": [100, 200], "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "x": 3, "y": 6,
                "hp": 65, "hpMax": 65, "bArm": 115, "bArmMax": 115, "hArm": 105, "hArmMax": 105,
                "fat": 10, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 75, "mdef": 10, "rdef": 15, "init": 95,
                "dMin": 50, "dMax": 70, "mor": 3,
                "pAp": 3, "pFat": 8, "pMinR": 2, "pMaxR": 6,
                "is2H": true, "isRng": true, "isXbow": true, "isLoad": false,
                "ammo": 9, "canTA": true, "hasQH": true, "turnDone": 0
            },
            {
                "id": 200, "side": 1, "x": 7, "y": 6,
                "hp": 85, "hpMax": 85, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 70, "rsk": 30, "mdef": 15, "rdef": 10, "init": 90,
                "dMin": 35, "dMax": 50, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1,
                "hasSh": true, "turnDone": 0
            }
        ]
    }).to_string();
    let (st, root_uid) = parse_live_public_json(&payload, 87201).expect("parse unloaded xbow");
    assert_eq!(root_uid, 0);
    assert_eq!(st.actors[0].ammo, 9, "Live JSON ammo field must deserialize to 9");
    assert_eq!(st.actors[0].flags & FL_IS_LOADED, 0, "Crossbow must start unloaded");

    // 1. Unloaded crossbow with ammo > 0 and SK_RELOAD must NOT be treated as depleted
    assert!(!is_ranged_ammo_depleted(&st.actors[0]), "Unloaded crossbow with 9 bolts must not be depleted");

    // 2. Step 2b must NOT swap to 1H melee dagger; Step 3 must Reload the crossbow and decrement ammo
    let mut sim = st.clone();
    let r = step_actor_regime(&mut sim, 0, REGIME_DEFAULT);
    assert_eq!(r, 1, "Unloaded crossbow should execute Reload step");
    assert_ne!(sim.actors[0].flags & FL_IS_XBOW, 0, "Crossbowman must keep crossbow instead of swapping to dagger");
    assert_ne!(sim.actors[0].flags & FL_IS_LOADED, 0, "Crossbow must become loaded after Step 3");
    assert_eq!(sim.actors[0].ammo, 8, "Reload must consume 1 bolt from quiver");
    assert_eq!(sim.actors[0].ap, 5, "Reload must spend 4 AP leaving 5 AP (enough to fire!)");

    // 3. Candidate generation at dist=4 must NOT emit a MOVE_RETREAT_KIND that eats reload AP (leaves < 4 AP)
    let cands = generate_candidates_rs(&st, 0, 12);
    let rg = compute_reachable(&st, 0, st.actors[0].ap);
    for c in &cands {
        if c.kind == MOVE_RETREAT_KIND {
            let mv_ap = rg.best_ap[c.dest_tile as usize];
            assert!(
                st.actors[0].ap - mv_ap >= 4,
                "Unloaded crossbow retreat at dist=4 must reserve >=4 AP for reload (mv_ap={})",
                mv_ap
            );
        }
    }

    // 4. When ammo == 0 and unloaded, crossbow IS depleted and cleanly switches to 1H sidearm
    let mut empty_st = st.clone();
    empty_st.actors[0].ammo = 0;
    assert!(is_ranged_ammo_depleted(&empty_st.actors[0]), "0-ammo unloaded crossbow must be depleted");
    let r2 = step_actor_regime(&mut empty_st, 0, REGIME_DEFAULT);
    assert_eq!(r2, 1);
    assert_eq!(empty_st.actors[0].flags & FL_IS_XBOW, 0, "0-ammo crossbow should switch to melee sidearm");
}

#[test]
fn test_g87_take_aim_requires_same_turn_fire_ap_and_obstructed_xbow_target() {
    let sk_slots = json!([
        ["actives.shoot_bolt", 3, 8, 2, 6, 0, 9, 100, 75, 50],
        ["actives.reload_bolt", 4, 20, 0, 0, 0, 8, 100, 0, 0],
        ["actives.rf_take_aim", 2, 25, 0, 0, 0, 8, 100, 0, 0]
    ]);
    let payload = json!({
        "w": 14, "h": 14, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 100, "tq": [100, 101, 200], "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "x": 3, "y": 6,
                "hp": 65, "hpMax": 65, "bArm": 115, "bArmMax": 115, "hArm": 105, "hArmMax": 105,
                "fat": 10, "fatMax": 100, "ap": 4, "apMax": 9,
                "msk": 50, "rsk": 75, "mdef": 10, "rdef": 15, "init": 95,
                "dMin": 50, "dMax": 70, "mor": 3,
                "pAp": 3, "pFat": 8, "pMinR": 2, "pMaxR": 6,
                "is2H": true, "isRng": true, "isXbow": true, "isLoad": true,
                "ammo": 9, "canTA": true, "skSlots": sk_slots, "turnDone": 0
            },
            {
                "id": 101, "side": 0, "x": 6, "y": 6,
                "hp": 90, "hpMax": 90, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 70, "rsk": 30, "mdef": 15, "rdef": 10, "init": 92,
                "dMin": 35, "dMax": 50, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1,
                "hasSh": true, "turnDone": 0
            },
            {
                "id": 200, "side": 1, "x": 7, "y": 6,
                "hp": 80, "hpMax": 80, "bArm": 120, "bArmMax": 120, "hArm": 110, "hArmMax": 110,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 70, "rsk": 30, "mdef": 15, "rdef": 10, "init": 90,
                "dMin": 35, "dMax": 50, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1,
                "turnDone": 0
            }
        ]
    }).to_string();
    let (mut st, root_uid) = parse_live_public_json(&payload, 87202).expect("parse take_aim xbow");
    assert_eq!(root_uid, 0);
    assert!(
        find_ranged_cover_blocker(&st, 0, 2).is_some(),
        "Friendly shield at (6,6) must provide ranged cover for enemy at (7,6) vs shooter at (3,6)"
    );

    // Case 1: ap=4 (< 2 + 3) -> MUST NOT emit kind=12 (Take Aim)
    let cands_low_ap = generate_candidates_rs(&st, 0, 12);
    assert!(
        !cands_low_ap.iter().any(|c| c.kind == 12),
        "Take Aim must be suppressed when ap=4 < ta_ap(2) + shoot_ap(3)"
    );

    // Case 2: ap=9, but avail_fat=25 (< ta_fat(25) + shoot_fat(8) = 33) -> MUST NOT emit kind=12
    st.actors[0].ap = 9;
    st.actors[0].fat = 75;
    let cands_low_fat = generate_candidates_rs(&st, 0, 12);
    assert!(
        !cands_low_fat.iter().any(|c| c.kind == 12),
        "Take Aim must be suppressed when avail_fat=25 < ta_fat(25) + shoot_fat(8)"
    );

    // Case 3: ap=9, fat=10, obstructed target -> MUST emit kind=12 (Take Aim)
    st.actors[0].fat = 10;
    let cands_blocked = generate_candidates_rs(&st, 0, 12);
    assert!(
        cands_blocked.iter().any(|c| c.kind == 12),
        "Take Aim should be offered at ap=9 when enemy target is obstructed by cover"
    );

    // Case 4: Move blocker away from enemy (unobstructed open shot) -> MUST NOT waste 25 Fat on Take Aim
    let old_b = st.actors[1].tile as usize;
    if st.occ_actor[old_b] == 1 {
        st.occ_actor[old_b] = -1;
    }
    let nt_b = (5 * st.map.height + 2) as i16;
    st.actors[1].tile = nt_b;
    st.occ_actor[nt_b as usize] = 1;
    assert!(
        find_ranged_cover_blocker(&st, 0, 2).is_none(),
        "Enemy at (7,6) must now be unobstructed"
    );
    let cands_open = generate_candidates_rs(&st, 0, 12);
    assert!(
        !cands_open.iter().any(|c| c.kind == 12),
        "Take Aim on crossbow must be suppressed when no in-range target is behind cover"
    );
}
