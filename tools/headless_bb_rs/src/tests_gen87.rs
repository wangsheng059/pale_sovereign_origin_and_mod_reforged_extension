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
    assert_eq!(MAX_SKILL_SLOTS, 24);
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
    // 2. Footwork (19) custom 2 AP / 13 Fat (wounded frontliner <55% HP qualifies for Footwork escape)
    {
        let mut s = b.fast_clone(87011);
        s.actors[0].hp = 35;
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
        s.actors[0].sh_cond = 40;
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
        assert_eq!(execute_candidate_rs(&mut s, 0, &CandidateAction { kind: 5, slot_idx: -1, dest_tile: t0, target_uid: -1, prio_q: 90 }, 0), 1);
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
        assert_eq!(execute_candidate_rs(&mut s, 0, &CandidateAction { kind: 37, slot_idx: -1, dest_tile: t0, target_uid: 1, prio_q: 90 }, 0), 1);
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
        assert_eq!(execute_candidate_rs(&mut s, 0, &CandidateAction { kind: PUNCTURE_KIND, slot_idx: -1, dest_tile: t0, target_uid: 1, prio_q: 90 }, 0), 1);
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
#[ignore = "heavy throughput/full-battle benchmark; run with cargo test --release -- --ignored"]
fn test_g87_ebc_v3_single_core_overhead_under_15pct() {
    let _ebc_guard = lock_ebc_for_test();
    set_ebc_runtime_params(0.55, 0.30);
    // Validate legacy 56-dim EBC2 model size < 8.5 KB, round-trip byte exactness, and single-core playout overhead < 15%!
    let mut m = EnemyBcModel::new_v2();
    for h in 0..EBC_HIDDEN_DIM_V12 {
        m.b1[h] = 0.05 * ((h as f32) - 16.0) * 0.01;
        m.w2[h] = if h % 2 == 0 { 0.12 } else { -0.10 };
        for j in 0..EBC_FEAT_DIM_V2 {
            m.w1[h][j] = ((h * 7 + j * 13) % 19) as f32 * 0.005 - 0.045;
        }
    }
    let bytes = m.to_bytes();
    assert_eq!(bytes.len(), 7884, "56->32->1 + 7x16 EBC2 must be exact 7,884 bytes (< 8.5 KB)");
    assert!(bytes.len() < 8500);
    let m2 = EnemyBcModel::from_bytes(&bytes).expect("parse EBC2 bytes");
    assert_eq!(m2.feat_dim, 56);
    assert_eq!(m2.hidden_dim, 32);
    assert_eq!(m2.num_families, 7);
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
    clear_enemy_bc_model();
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
        CandidateAction { kind: 0, slot_idx: -1, dest_tile: 0, target_uid: -1, prio_q: 100 },
        CandidateAction { kind: ATTACK_PRIMARY_KIND, slot_idx: -1, dest_tile: 0, target_uid: 1, prio_q: 95 },
        CandidateAction { kind: STEP_AND_ATTACK_KIND, slot_idx: -1, dest_tile: 1, target_uid: 1, prio_q: 94 },
        CandidateAction { kind: MOVE_ENGAGE_KIND, slot_idx: -1, dest_tile: 2, target_uid: 1, prio_q: 93 },
        CandidateAction { kind: 16, slot_idx: -1, dest_tile: 3, target_uid: -1, prio_q: 92 },
        CandidateAction { kind: 10, slot_idx: -1, dest_tile: 0, target_uid: 2, prio_q: 91 },
        CandidateAction { kind: AOE_SWING_KIND, slot_idx: -1, dest_tile: 1, target_uid: 1, prio_q: 90 },
        CandidateAction { kind: 1, slot_idx: -1, dest_tile: 0, target_uid: -1, prio_q: 80 },             // Wait (best brake)
        CandidateAction { kind: MOVE_RETREAT_KIND, slot_idx: -1, dest_tile: 4, target_uid: -1, prio_q: 78 },
        CandidateAction { kind: 15, slot_idx: -1, dest_tile: 5, target_uid: -1, prio_q: 75 },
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

#[test]
fn test_g87_crossbow_no_wander_when_foe_pinned_gt3_and_no_frontline_overrun() {
    let payload = json!({
        "w": 16, "h": 16, "round": 6, "night": false, "oath": 0, "g82Living": true,
        "rootId": 100, "tq": [100, 101, 200, 201, 202], "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "x": 3, "y": 6,
                "hp": 65, "hpMax": 65, "bArm": 115, "bArmMax": 115, "hArm": 105, "hArmMax": 105,
                "fat": 10, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 75, "mdef": 10, "rdef": 15, "init": 95,
                "dMin": 50, "dMax": 70, "mor": 3,
                "pAp": 3, "pFat": 8, "pMinR": 2, "pMaxR": 6,
                "is2H": true, "isRng": true, "isXbow": true, "isLoad": true,
                "ammo": 10, "turnDone": 0
            },
            {
                "id": 101, "side": 0, "x": 6, "y": 6,
                "hp": 95, "hpMax": 95, "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 10, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 25, "rdef": 15, "init": 90,
                "dMin": 45, "dMax": 60, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1,
                "hasSh": true, "turnDone": 0
            },
            {
                "id": 200, "side": 1, "x": 7, "y": 6,
                "hp": 110, "hpMax": 110, "bArm": 250, "bArmMax": 250, "hArm": 250, "hArmMax": 250,
                "fat": 15, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 25, "rdef": 15, "init": 88,
                "dMin": 45, "dMax": 60, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1,
                "hasSh": true, "turnDone": 0
            },
            {
                "id": 201, "side": 1, "x": 10, "y": 5,
                "hp": 65, "hpMax": 65, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 10, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 75, "mdef": 10, "rdef": 15, "init": 86,
                "dMin": 50, "dMax": 70, "mor": 3,
                "pAp": 3, "pMinR": 2, "pMaxR": 6,
                "is2H": true, "isRng": true, "isXbow": true, "isLoad": true, "ammo": 8, "turnDone": 0
            },
            {
                "id": 202, "side": 1, "x": 10, "y": 7,
                "hp": 65, "hpMax": 65, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 10, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 75, "mdef": 10, "rdef": 15, "init": 85,
                "dMin": 50, "dMax": 70, "mor": 3,
                "pAp": 3, "pMinR": 2, "pMaxR": 6,
                "is2H": true, "isRng": true, "isXbow": true, "isLoad": true, "ammo": 8, "turnDone": 0
            }
        ]
    }).to_string();

    let (mut st, root_uid) = parse_live_public_json(&payload, 87210).expect("parse xbow pinned");
    assert_eq!(root_uid, 0);
    let cands = generate_candidates_rs(&st, 0, 24);
    // 1. Enemy Knight at (7,6) is dist=4 (>3) AND pinned in allied ZoC by shieldman at (6,6):
    //    Healthy loaded crossbowman MUST NOT generate MOVE_RETREAT_KIND (47) or nr>=9 move_cover (15)!
    assert!(
        !cands.iter().any(|c| c.kind == MOVE_RETREAT_KIND),
        "Healthy loaded crossbow with pinned dist-4 enemy must NOT emit MOVE_RETREAT_KIND"
    );
    // Round 9 (#106): Healthy loaded crossbowman must NOT drift backward via move_cover (`nr >= 9`);
    // any emitted `move_cover` on flat ground MUST be a safe Row-2 forward advance directly behind the engaged shieldman!
    for c in &cands {
        if c.kind == 15 {
            assert_eq!(
                st.map.tile_dist(c.dest_tile, st.actors[1].tile),
                1,
                "Flat-ground ranged move_cover must only target safe Row-2 behind engaged ally (dest={})",
                c.dest_tile
            );
        }
    }
    // 2. STEP_AND_ATTACK_KIND (54) must NOT burn >2 AP starving reload or step into <=3 hexes of melee,
    //    EXCEPT safe Row-2 shooting-over-shoulder advance directly behind the engaged shieldman (`d_shield == 1`, `d_pinned == 2`, `mv_ap <= 4`)!
    let rg = compute_reachable(&st, 0, st.actors[0].ap);
    for c in &cands {
        if c.kind == STEP_AND_ATTACK_KIND {
            let mv_ap = rg.best_ap[c.dest_tile as usize];
            let d_melee = st.map.tile_dist(c.dest_tile, st.actors[2].tile);
            let is_safe_row2 = st.map.tile_dist(c.dest_tile, st.actors[1].tile) == 1 && d_melee == 2;
            assert!(
                mv_ap <= 2 || (is_safe_row2 && mv_ap <= 4),
                "Loaded crossbow with in-range shot must not spend >2 AP except safe Row-2 cover-clearing advance (mv_ap={}, d_melee={})",
                mv_ap, d_melee
            );
            assert!(
                d_melee >= 3 || is_safe_row2,
                "Crossbow step_and_attack must stay >=3 hexes from melee unless safe Row-2 behind pinning ally (d={})",
                d_melee
            );
        }
    }

    // 3. Once the pinning ally dies and Enemy Knight steps unpinned to dist=3 (6,6), MOVE_RETREAT_KIND IS allowed!
    let old_a1 = st.actors[1].tile as usize;
    st.occ_actor[old_a1] = -1;
    st.actors[1].flags &= !FL_ALIVE;
    let old_e2 = st.actors[2].tile as usize;
    st.occ_actor[old_e2] = -1;
    let nt_e2 = (6 * st.map.height + 6) as i16;
    st.actors[2].tile = nt_e2;
    st.occ_actor[nt_e2 as usize] = 2;
    let cands_free = generate_candidates_rs(&st, 0, 24);
    assert!(
        cands_free.iter().any(|c| c.kind == MOVE_RETREAT_KIND),
        "Unpinned dist-3 melee threat SHOULD allow ranged MOVE_RETREAT_KIND kite"
    );
}

#[test]
fn test_g87_high_ground_hold_active_in_equal_ranged_battle_and_blocks_screen_descent() {
    // 2v2 Arbalester mirror where Player holds Level=1 ridge at x=3..4 vs Enemy on Level=0 at x=7..9
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3, 10, 11, 12, 13],
        "tiles": [
            [3, 5, 1, 0, 0, 0, 0], [3, 6, 1, 0, 0, 0, 0], [3, 7, 1, 0, 0, 0, 0],
            [4, 5, 1, 0, 0, 0, 0], [4, 6, 1, 0, 0, 0, 0], [4, 7, 1, 0, 0, 0, 0]
        ],
        "actors": [
            {"id": 1, "side": 0, "x": 3, "y": 6, "hp": 90, "hpMax": 90, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 25, "rdef": 15, "init": 95, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 2, "side": 0, "x": 4, "y": 5, "hp": 65, "hpMax": 65, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 45, "rsk": 75, "mdef": 10, "rdef": 15, "init": 98, "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMinR": 2, "pMaxR": 6, "is2H": true, "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10, "turnDone": 0},
            {"id": 3, "side": 0, "x": 3, "y": 7, "hp": 65, "hpMax": 65, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 45, "rsk": 75, "mdef": 10, "rdef": 15, "init": 97, "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMinR": 2, "pMaxR": 6, "is2H": true, "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10, "turnDone": 0},
            {"id": 10, "side": 1, "x": 7, "y": 6, "hp": 90, "hpMax": 90, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 25, "rdef": 15, "init": 90, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 11, "side": 1, "x": 7, "y": 7, "hp": 90, "hpMax": 90, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 25, "rdef": 15, "init": 89, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 12, "side": 1, "x": 9, "y": 5, "hp": 65, "hpMax": 65, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 45, "rsk": 75, "mdef": 10, "rdef": 15, "init": 88, "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMinR": 2, "pMaxR": 6, "is2H": true, "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10, "turnDone": 0},
            {"id": 13, "side": 1, "x": 9, "y": 7, "hp": 65, "hpMax": 65, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 45, "rsk": 75, "mdef": 10, "rdef": 15, "init": 87, "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMinR": 2, "pMaxR": 6, "is2H": true, "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10, "turnDone": 0}
        ]
    }).to_string();

    let (st, root_uid) = parse_live_public_json(&payload, 87211).expect("parse equal-ranged hg");
    assert_eq!(root_uid, 0);
    let cands = generate_candidates_rs(&st, 0, 32);
    for c in &cands {
        if matches!(c.kind, 15 | 16 | MOVE_ENGAGE_KIND | MOVE_SCREEN_KIND | STEP_AND_ATTACK_KIND) {
            assert!(
                st.map.levels[c.dest_tile as usize] >= 1,
                "Shieldman holding Level=1 ridge in 2v2 ranged battle MUST NOT descend via kind={} to lvl={}",
                c.kind,
                st.map.levels[c.dest_tile as usize]
            );
        }
    }
    // Same-level Level=1 crest screening in front of elevated Arbalester at (4,5) SHOULD be offered!
    assert!(
        cands.iter().any(|c| c.kind == MOVE_SCREEN_KIND && st.map.levels[c.dest_tile as usize] >= 1),
        "Elevated Shieldman should be offered high-ground front-crest MOVE_SCREEN_KIND tile on Level=1"
    );
}

#[test]
fn test_g87_bannerman_steps_closer_before_rally_the_troops() {
    let payload = json!({
        "w": 16, "h": 16, "round": 4, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3, 10], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 3, "y": 6, "hp": 85, "hpMax": 85, "bArm": 150, "bArmMax": 150, "hArm": 120, "hArmMax": 120, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 15, "rdef": 10, "brav": 95, "init": 95, "dMin": 45, "dMax": 65, "mor": 3, "pAp": 5, "pMaxR": 2, "is2H": true, "hasBan": true, "canRally": true, "turnDone": 0},
            {"id": 2, "side": 0, "x": 7, "y": 6, "hp": 60, "hpMax": 85, "bArm": 100, "bArmMax": 150, "hArm": 100, "hArmMax": 120, "fat": 20, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 15, "rdef": 10, "brav": 55, "init": 90, "dMin": 35, "dMax": 50, "mor": 1, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 3, "side": 0, "x": 8, "y": 6, "hp": 45, "hpMax": 85, "bArm": 60, "bArmMax": 150, "hArm": 60, "hArmMax": 120, "fat": 20, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 15, "rdef": 10, "brav": 55, "init": 88, "dMin": 35, "dMax": 50, "mor": 0, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 10, "side": 1, "x": 12, "y": 6, "hp": 90, "hpMax": 90, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 15, "rdef": 10, "init": 85, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();

    let (mut st, root_uid) = parse_live_public_json(&payload, 87212).expect("parse bannerman pre-rally");
    assert_eq!(root_uid, 0);
    let orig_t = st.actors[0].tile;
    let d_brk_before = st.map.tile_dist(orig_t, st.actors[1].tile);
    let d_flee_before = st.map.tile_dist(orig_t, st.actors[2].tile);
    assert_eq!(d_brk_before, 4);
    assert_eq!(d_flee_before, 5);

    // Step 1: Bannerman MUST move closer (spending <=4 AP so >=5 AP remains) BEFORE blowing Rally!
    let r1 = step_actor_regime(&mut st, 0, REGIME_DEFAULT);
    assert_eq!(r1, 1);
    assert_ne!(st.actors[0].tile, orig_t, "Bannerman must step closer to distressed allies before Rally");
    assert_eq!(st.actors[0].used_skill, 0, "Step 1 must move first, NOT blow Rally from distant tile");
    assert!(st.actors[0].ap >= 5, "Pre-rally step must preserve >=5 AP to cast Rally this turn (ap={})", st.actors[0].ap);
    let d_brk_after = st.map.tile_dist(st.actors[0].tile, st.actors[1].tile);
    let d_flee_after = st.map.tile_dist(st.actors[0].tile, st.actors[2].tile);
    assert!(d_brk_after < d_brk_before, "Distance to Breaking ally must strictly decrease");
    assert!(d_flee_after <= 4, "Fleeing ally originally at dist=5 must now be inside 4-hex Rally range (d={})", d_flee_after);

    // Step 2: Immediately blows Rally from the closer tile (spending 5 AP and setting used_skill=1)
    let ap_before_rally = st.actors[0].ap;
    let r2 = step_actor_regime(&mut st, 0, REGIME_DEFAULT);
    assert_eq!(r2, 1);
    assert_eq!(st.actors[0].used_skill, 1, "Step 2 must execute Rally the Troops from the closer tile");
    assert_eq!(st.actors[0].ap, ap_before_rally - 5, "Rally must deduct 5 AP");
}

#[test]
fn test_g87_blindspot_2nd_action_research_and_standalone_kinds() {
    use crate::plan_b_eval::{is_atomic_puct_trigger_rs, BattleEvalConfig};
    use std::collections::HashMap;

    // 1. 2nd-action re-search fires after Take Aim (ap=3, EFF_TAKE_AIM toggled), Reload (FL_IS_LOADED toggled),
    //    and at 0 AP when 0-AP Passing Step is ready!
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10, 11], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 3, "y": 6, "hp": 75, "hpMax": 75,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 5, "apMax": 9,
                "msk": 50, "rsk": 80, "mdef": 10, "rdef": 15, "init": 95,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMinR": 2, "pMaxR": 6,
                "is2H": true, "isRng": true, "isXbow": true, "isLoad": true, "ammo": 8,
                "canTA": true, "canHold": true, "canPass": true, "turnDone": 0,
                "skSlots": [
                    ["actives.shoot_bolt", 3, 5, 2, 6, 5, 13, 100, 100, 50],
                    ["actives.reload_bolt", 4, 15, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_take_aim", 2, 10, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_hold_steady", 7, 30, 0, 4, 0, 8, 100, 0, 0]
                ]
            },
            {"id": 2, "side": 0, "x": 6, "y": 6, "hp": 90, "hpMax": 90, "bArm": 140, "bArmMax": 140, "hArm": 120, "hArmMax": 120, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 90, "dMin": 35, "dMax": 50, "mor": 2, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 10, "side": 1, "x": 7, "y": 6, "hp": 85, "hpMax": 85, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 10, "init": 85, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 11, "side": 1, "x": 7, "y": 7, "hp": 85, "hpMax": 85, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 65, "rsk": 30, "mdef": 10, "rdef": 10, "init": 84, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87301).expect("parse blindspot1");
    let cfg = BattleEvalConfig::default();
    let mut seg: HashMap<(u16, usize, u8, u8), (u8, i16, i16, u8, u64, u32)> = HashMap::new();
    // Simulate 1st query recorded before Take Aim (ap=5, eff=0, fl=FL_IS_LOADED)
    seg.insert((st.round, 0, 0, 0), (1, 5, st.actors[0].tile, 0, st.actors[0].effects, st.actors[0].flags));
    // Now Take Aim executed: ap=3, EFF_TAKE_AIM set -> MUST re-trigger 2nd search!
    st.actors[0].ap = 3;
    st.actors[0].effects |= EFF_TAKE_AIM;
    let (trig_ta, _) = is_atomic_puct_trigger_rs(&st, 0, &cfg, &seg);
    assert!(trig_ta, "Take Aim (ap=3, EFF_TAKE_AIM toggled) must re-trigger 2nd-action Plan B search");

    // 2. Standalone RELOAD_KIND (58) candidate when unloaded & ammo > 0
    st.actors[0].ap = 4;
    st.actors[0].flags &= !FL_IS_LOADED;
    let cands_rld = generate_candidates_rs(&st, 0, 32);
    let c_rld = cands_rld.iter().copied().find(|c| c.kind == RELOAD_KIND).expect("RELOAD_KIND (58)");
    assert_eq!(execute_candidate_rs(&mut st, 0, &c_rld, 0), 1);
    assert_ne!(st.actors[0].flags & FL_IS_LOADED, 0, "RELOAD_KIND must set FL_IS_LOADED");
    assert_eq!(st.actors[0].ap, 0);

    // 3. Standalone HOLD_STEADY_KIND (60)
    st.actors[0].ap = 7;
    st.actors[0].fat = 0;
    let cands_hs = generate_candidates_rs(&st, 0, 32);
    let c_hs = cands_hs.iter().copied().find(|c| c.kind == HOLD_STEADY_KIND).expect("HOLD_STEADY_KIND (60)");
    assert_eq!(execute_candidate_rs(&mut st, 0, &c_hs, 0), 1);
    assert_eq!(st.hold_steady_used[0], 1);
    assert!(st.actors[0].hold_steady_turns >= 1);

    // 4. Standalone BREAK_FREE_KIND (61) & PASSING_STEP_KIND (59) at 0 AP + SSLOT_FL_LIVE_CHECKED guard
    let mut b2 = make_flat_arena(16, 16);
    b2.actors[0].effects |= EFF_NET;
    b2.actors[0].ap = 4;
    b2.actors[0].msk = 150;
    b2.actors[0].r1_msk_unbaked = 150.0;
    let c_bf = generate_candidates_rs(&b2, 0, 32)
        .into_iter()
        .find(|c| c.kind == BREAK_FREE_KIND)
        .expect("BREAK_FREE_KIND (61)");
    assert_eq!(execute_candidate_rs(&mut b2, 0, &c_bf, 0), 1);
    assert_eq!(b2.actors[0].effects & EFF_NET, 0, "BREAK_FREE_KIND must remove net");

    b2.actors[0].skills |= SK_PASSING_STEP;
    b2.actors[0].passing_step_ready = 1;
    b2.actors[0].ap = 0;
    let cands_ps = generate_candidates_rs(&b2, 0, 32);
    let c_ps = cands_ps.iter().copied().find(|c| c.kind == PASSING_STEP_KIND).expect("0-AP PASSING_STEP_KIND (59)");
    let orig_t = b2.actors[0].tile;
    assert_eq!(execute_candidate_rs(&mut b2, 0, &c_ps, 0), 1);
    assert_ne!(b2.actors[0].tile, orig_t);
    assert_eq!(b2.actors[0].passing_step_ready, 0);

    // 5. Blind Spot #6: |DeltaLevel| > 1 and SSLOT_FL_LIVE_CHECKED root-unusable guard
    let lvl_payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2], "tiles": [[5, 4, 2, 0, 0, 0, 0]],
        "actors": [
            {"id": 1, "side": 0, "x": 4, "y": 4, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 75, "mdef": 10, "rdef": 10, "init": 100, "dMin": 40, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 2, "side": 1, "x": 5, "y": 4, "hp": 80, "hpMax": 80, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90, "dMin": 25, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (b_lvl, _) = parse_live_public_json(&lvl_payload, 87311).expect("parse level diff");
    let cands_lvl = generate_candidates_rs(&b_lvl, 0, 32);
    assert!(
        !cands_lvl.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 1),
        "Melee primary attack MUST be blocked when |DeltaLevel| > 1"
    );
    let mut b3 = make_flat_arena(16, 16);
    b3.actors[0].flags2 |= FL2_LIVE_SKILLS;
    b3.actors[0].skills |= SK_STUN;
    b3.actors[0].push_skill_slot(SkillSlot {
        ssid: SSID_STUN, ap_cost: 4, fat_cost: 20, min_r: 1, max_r: 1,
        flags: SSLOT_FL_ATK | SSLOT_FL_LIVE_CHECKED, // LIVE_CHECKED=1, USABLE=0!
        ..Default::default()
    });
    let cands_nu = generate_candidates_rs(&b3, 0, 32);
    assert!(
        !cands_nu.iter().any(|c| c.kind == 8),
        "Live slot with SSLOT_FL_LIVE_CHECKED and !SSLOT_FL_USABLE must not generate stun candidate"
    );
}

#[test]
fn test_g87_through_the_ranks_allied_cover_and_scatter_halving() {
    // Archer at (2,6) shooting Enemy at (6,6) through Allied shieldman at (5,6) (adjacent to target, closer to archer)
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {"id": 1, "side": 0, "x": 2, "y": 6, "hp": 70, "hpMax": 70, "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 40, "rsk": 80, "mdef": 10, "rdef": 10, "init": 95, "dMin": 40, "dMax": 60, "mor": 3, "pAp": 4, "pMinR": 2, "pMaxR": 7, "is2H": true, "isRng": true, "isLoad": true, "ammo": 12, "turnDone": 0},
            {"id": 2, "side": 0, "x": 5, "y": 6, "hp": 90, "hpMax": 90, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 90, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 10, "side": 1, "x": 6, "y": 6, "hp": 90, "hpMax": 90, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 10, "rdef": 10, "init": 85, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    }).to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87302).expect("parse ttr");
    let prof = AttackProfile::primary_of(&st.actors[0]);

    // Without Through the Ranks: allied blocker at (5,6) triggers ranged cover!
    assert_eq!(find_ranged_cover_blocker(&st, 0, 2), Some(1));
    let hc_ally_no_ttr = calc_hitchance(&st, 0, 1, &prof);

    // With perk.rf_through_the_ranks (Reforged 0.9.3 `perk_rf_through_the_ranks.nut`): allied cover blocker
    // still intercepts stray shots (`Some(1)`), while friendly scatter RSk is halved (`RangedSkillMult *= 0.50`)!
    st.actors[0].perks2 |= PERK2_THROUGH_THE_RANKS;
    assert_eq!(find_ranged_cover_blocker(&st, 0, 2), Some(1), "Reforged Through the Ranks retains allied cover diversion");
    let hc_ally_ttr = calc_hitchance(&st, 0, 1, &prof);
    assert!(
        hc_ally_ttr < hc_ally_no_ttr - 25,
        "Through the Ranks must halve RSk on friendly scatter (no_ttr={}, ttr={})",
        hc_ally_no_ttr,
        hc_ally_ttr
    );
}

#[test]
fn test_g87_universal_secondary_attack_slot_all_weapons() {
    // Verify ONE universal SSID_SECONDARY_ATTACK (kind=10: attack_alt) drives all weapon secondary skills!
    let make_sec_state = |sec_slot: Value, x0: i32, x1: i32, foe_dazed: bool, foe_sh: bool| -> FlatBattleState {
        let payload = json!({
            "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
            "rootId": 1, "tq": [1, 2], "tiles": [],
            "actors": [
                {
                    "id": 1, "side": 0, "x": x0, "y": 6, "hp": 90, "hpMax": 90,
                    "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                    "msk": 95, "rsk": 80, "mdef": 15, "rdef": 10, "init": 140,
                    "dMin": 40, "dMax": 55, "armM": 1.2, "dirM": 0.30, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0,
                    "skSlots": [
                        ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 30],
                        sec_slot
                    ]
                },
                {
                    "id": 2, "side": 1, "x": x1, "y": 6, "hp": 120, "hpMax": 120,
                    "bArm": 200, "bArmMax": 200, "hArm": 140, "hArmMax": 140,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                    "msk": 60, "rsk": 30, "mdef": if foe_sh { 25 } else { 0 }, "rdef": 0, "init": 80,
                    "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1,
                    "dazeT": if foe_dazed { 1 } else { 0 },
                    "hasSh": foe_sh, "shCond": if foe_sh { 40 } else { 0 }, "shM": if foe_sh { 20 } else { 0 },
                    "turnDone": 0
                }
            ]
        }).to_string();
        parse_live_public_json(&payload, 87303).expect("parse universal sec").0
    };

    // 1. Warhammer `actives.crush_armor` (SEC_FL_MIN10_ARMOR_ONLY)
    {
        let mut s = make_sec_state(json!(["actives.crush_armor", 4, 15, 1, 1, 0, 9, 100, 200, 10]), 5, 6, false, false);
        assert!(s.actors[0].secondary_attack_slot().is_some());
        let p = AttackProfile::secondary_of(&s.actors[0]).expect("crush_armor profile");
        assert_ne!(p.sec_flags & SEC_FL_MIN10_ARMOR_ONLY, 0);
        let c10 = generate_candidates_rs(&s, 0, 32).into_iter().find(|c| c.kind == 10).expect("kind=10 crush_armor");
        assert_eq!(execute_candidate_rs(&mut s, 0, &c10, 0), 1);
        assert_eq!(s.actors[0].ap, 5);
        assert!(s.actors[1].body_arm < 200 || s.actors[1].head_arm < 140, "crush_armor must shred armor");
    }
    // 2. Qatal `actives.deathblow` (SEC_FL_DEATHBLOW: huge bonus vs Dazed target!)
    {
        let s_clean = make_sec_state(json!(["actives.deathblow", 3, 12, 1, 1, 0, 9, 100, 100, 20]), 5, 6, false, false);
        let s_dazed = make_sec_state(json!(["actives.deathblow", 3, 12, 1, 1, 0, 9, 100, 100, 20]), 5, 6, true, false);
        let p_c = AttackProfile::secondary_of(&s_clean.actors[0]).expect("db clean");
        let p_d = AttackProfile::secondary_of(&s_dazed.actors[0]).expect("db dazed");
        let d_clean = expected_damage_against(&s_clean, 0, 1, &p_c).0;
        let d_dazed = expected_damage_against(&s_dazed, 0, 1, &p_d).0;
        assert!(d_dazed > d_clean * 1.25, "Deathblow vs Dazed must far exceed clean target ({} vs {})", d_dazed, d_clean);
    }
    // 3. Fencing Sword `actives.lunge` (SEC_FL_LUNGE: 2-hex leap adjacent + strike!)
    {
        let mut s = make_sec_state(json!(["actives.lunge", 4, 25, 2, 2, 0, 9, 100, 100, 20]), 4, 6, false, false);
        let c10 = generate_candidates_rs(&s, 0, 32).into_iter().find(|c| c.kind == 10).expect("kind=10 lunge at dist=2");
        let t0 = s.actors[0].tile;
        assert_eq!(execute_candidate_rs(&mut s, 0, &c10, 0), 1);
        assert_ne!(s.actors[0].tile, t0, "Lunge must teleport attacker adjacent to target");
        assert_eq!(s.map.tile_dist(s.actors[0].tile, s.actors[1].tile), 1);
    }
    // 4. Flail `actives.lash` (SEC_FL_FORCE_HEAD + SSLOT_FL_IGNORE_SH)
    {
        let mut s = make_sec_state(json!(["actives.lash", 4, 25, 1, 1, 0, 25, 100, 100, 30]), 5, 6, false, true);
        s.actors[0].msk = 70;
        s.actors[0].r1_msk_unbaked = 70.0;
        let p_pri = AttackProfile::primary_of(&s.actors[0]);
        let p_lash = AttackProfile::secondary_of(&s.actors[0]).expect("lash profile");
        assert_ne!(p_lash.sec_flags & SEC_FL_FORCE_HEAD, 0);
        assert!(p_lash.is_lash, "Lash slot must set is_lash for dynamic shield bypass");
        assert!(calc_hitchance(&s, 0, 1, &p_lash) > calc_hitchance(&s, 0, 1, &p_pri));
    }
    // 5. BGP `actives.bgp_devastating_blow` & Reforged `actives.rf_halberd_sunder`
    {
        let s_db = make_sec_state(json!(["actives.bgp_devastating_blow", 6, 35, 1, 1, 0, 9, 140, 125, 40]), 5, 6, false, true);
        let p_db = AttackProfile::secondary_of(&s_db.actors[0]).expect("bgp_devastating_blow");
        assert_ne!(p_db.sec_flags & SEC_FL_DEVASTATING_BLOW, 0);
        assert_eq!(p_db.sec_flags & SEC_FL_SHIELD_BREAK, 0);
        assert!((p_db.dmg_mult - 1.40).abs() < 0.02);

        let s_hs = make_sec_state(json!(["actives.rf_halberd_sunder", 6, 18, 1, 2, 0, 9, 125, 135, 30]), 4, 6, false, false);
        let p_hs = AttackProfile::secondary_of(&s_hs.actors[0]).expect("rf_halberd_sunder");
        assert_eq!(p_hs.max_r, 2);
        assert!((p_hs.dmg_mult - 1.25).abs() < 0.02);
        assert!(generate_candidates_rs(&s_hs, 0, 32).iter().any(|c| c.kind == 10 && c.target_uid == 1));
    }
}

#[test]
fn test_g87_cat2_reforged_class_officer_and_swordmaster_actions() {
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 30, "mdef": 25, "rdef": 10, "init": 110,
                "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25],
                    ["actives.rf_hook_shield", 3, 20, 1, 1, 0, 8, 100, 0, 0],
                    ["actives.rf_swordmaster_tackle", 4, 20, 1, 2, 0, 136, 100, 0, 0],
                    ["actives.rf_swordmaster_stance_half_swording", 2, 10, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_command", 3, 15, 1, 4, 0, 8, 100, 0, 0],
                    ["actives.rf_blitzkrieg", 4, 20, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_onslaught", 4, 20, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_sprint", 2, 15, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_dynamic_duo_shuffle", 2, 10, 1, 1, 0, 136, 100, 0, 0],
                    ["actives.rf_swordmaster_kick", 3, 12, 1, 1, 0, 136, 100, 0, 0]
                ]
            },
            {"id": 2, "side": 0, "x": 4, "y": 6, "hp": 85, "hpMax": 85, "bArm": 120, "bArmMax": 120, "hArm": 120, "hArmMax": 120, "fat": 30, "fatMax": 100, "ap": 4, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 15, "rdef": 10, "init": 95, "dMin": 40, "dMax": 55, "mor": 2, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 10, "side": 1, "x": 6, "y": 6, "hp": 95, "hpMax": 95, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 15, "rdef": 10, "init": 85, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "shCond": 48, "shM": 20, "shR": 20, "turnDone": 0}
        ]
    }).to_string();
    let (st, _) = parse_live_public_json(&payload, 87304).expect("parse cat2");

    // 1. rf_hook_shield halves live shield defense via EFF_HOOKED_SHIELD
    {
        let mut s = st.fast_clone(1);
        let (md0, _) = s.actors[2].shield_live_def();
        assert!(execute_hook_shield_rs(&mut s, 0, 2));
        assert_ne!(s.actors[2].effects & EFF_HOOKED_SHIELD, 0);
        let (md1, _) = s.actors[2].shield_live_def();
        assert!(md1 <= md0 / 2, "Hook Shield must halve shield defense ({} -> {})", md0, md1);
    }
    // 2. Swordmaster stance (kind=65) sets sm_stance=1
    {
        let mut s = st.fast_clone(2);
        let c = CandidateAction { kind: SM_STANCE_KIND, slot_idx: -1, dest_tile: SM_STANCE_HALF_SWORD, target_uid: -1, prio_q: 80 };
        assert_eq!(execute_candidate_rs(&mut s, 0, &c, 0), 1);
        assert_eq!(s.actors[0].sm_stance, 1);
    }
    // 3. rf_command (kind=66, sub=1) grants +1 AP to ally 1 and promotes ally 1 to front of turn_queue
    {
        let mut s = st.fast_clone(3);
        let c = CandidateAction { kind: OFFICER_CMD_KIND, slot_idx: -1, dest_tile: OFF_SUB_COMMAND, target_uid: 1, prio_q: 85 };
        assert_eq!(execute_candidate_rs(&mut s, 0, &c, 0), 1);
        assert_eq!(s.actors[1].ap, 5);
        assert_eq!(s.turn_queue[s.tq_head], 1);
    }
    // 4. rf_blitzkrieg & rf_onslaught (kind=67)
    {
        let mut s = st.fast_clone(4);
        assert!(execute_company_order_rs(&mut s, 0, ORD_SUB_BLITZKRIEG));
        assert_ne!(s.actors[1].effects & EFF_ADRENALINE, 0, "Blitzkrieg must grant EFF_ADRENALINE to nearby allies");
        assert_eq!(s.actors[1].fat, 40, "Blitzkrieg must add +10 Fatigue on nearby allies");
        s.actors[0].ap = 9;
        assert!(execute_company_order_rs(&mut s, 0, ORD_SUB_ONSLAUGHT));
        assert_ne!(s.actors[1].effects & EFF_ONSLAUGHT, 0);
    }
    // 5. rf_sprint (kind=68) halves flat step AP from 2 to 1
    {
        let mut s = st.fast_clone(5);
        assert!(execute_tactical_buff_rs(&mut s, 0, BUFF_SUB_SPRINT));
        assert_ne!(s.actors[0].effects & EFF_SPRINT, 0);
        let (sap, _) = s.actors[0].step_ap_fat(0, 0);
        assert_eq!(sap, 1, "EFF_SPRINT must halve step AP cost");
    }
    // 6. rf_swordmaster_kick via Push (kind=9) WITHOUT shield & rf_dynamic_duo_shuffle via Rotation (kind=14)
    {
        let mut s = st.fast_clone(6);
        s.actors[0].msk = 150;
        s.actors[0].r1_msk_unbaked = 150.0;
        let t_foe0 = s.actors[2].tile;
        let c_push = CandidateAction { kind: 9, slot_idx: -1, dest_tile: s.actors[0].tile, target_uid: 2, prio_q: 80 };
        for _ in 0..5 {
            s.actors[0].ap = 9;
            assert_eq!(execute_candidate_rs(&mut s, 0, &c_push, 0), 1);
            if s.actors[2].tile != t_foe0 { break; }
        }
        assert_ne!(s.actors[2].tile, t_foe0, "Swordmaster Kick must push foe without requiring shield");

        let mut s2 = st.fast_clone(7);
        s2.actors[0].duo_partner_uid = 1;
        s2.actors[1].duo_partner_uid = 0;
        let t0 = s2.actors[0].tile;
        let t1 = s2.actors[1].tile;
        let c_duo = CandidateAction { kind: DYNAMIC_DUO_SHUFFLE_KIND, slot_idx: -1, dest_tile: t1, target_uid: 1, prio_q: 80 };
        assert_eq!(execute_candidate_rs(&mut s2, 0, &c_duo, 0), 1);
        assert_eq!((s2.actors[0].tile, s2.actors[1].tile), (t1, t0));
    }
}

#[test]
fn test_g87_cat3_bombs_ally_rescue_pets_line_breaker_and_bgp() {
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 40, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 60, "mdef": 15, "rdef": 10, "init": 100,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1,
                "bombs": 31, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25],
                    ["actives.rf_line_breaker", 4, 25, 1, 1, 0, 136, 100, 0, 0],
                    ["actives.break_ally_free", 4, 15, 1, 1, 0, 8, 100, 0, 0],
                    ["actives.wake_ally", 4, 10, 1, 1, 0, 8, 100, 0, 0],
                    ["actives.bandage_ally", 4, 10, 1, 1, 0, 8, 100, 0, 0],
                    ["actives.unleash_wardog", 3, 10, 1, 1, 0, 8, 100, 0, 0],
                    ["actives.bgp_seal_vanguard", 0, 0, 1, 8, 0, 8, 100, 0, 0],
                    ["actives.bgp_discerning", 3, 8, 1, 4, 0, 8, 100, 0, 0],
                    ["actives.bgp_hunting_hour", 4, 25, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.bgp_feint", 3, 15, 1, 2, 0, 136, 100, 0, 0]
                ]
            },
            {"id": 2, "side": 0, "x": 4, "y": 6, "hp": 70, "hpMax": 90, "bArm": 100, "bArmMax": 120, "hArm": 100, "hArmMax": 120, "fat": 10, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 10, "rdef": 10, "init": 90, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "isNet": true, "isSleep": true, "bleedSt": 3, "turnDone": 0},
            {"id": 10, "side": 1, "x": 6, "y": 6, "hp": 100, "hpMax": 100, "bArm": 180, "bArmMax": 180, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 70, "rsk": 30, "mdef": 10, "rdef": 10, "init": 85, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "isUd": true, "turnDone": 0}
        ]
    }).to_string();
    let (st, _) = parse_live_public_json(&payload, 87305).expect("parse cat3");

    // 1. Bombs: Daze Bomb (dazes target), Acid Flask (corrodes armor on occupied tile), Holy Water (burns undead)
    {
        let mut s = st.fast_clone(10);
        let ft = s.actors[2].tile;
        assert!(execute_throw_bomb_rs(&mut s, 0, ft, BOMB_SUB_DAZE));
        assert_ne!(s.actors[2].effects & EFF_DAZED, 0, "Daze bomb must apply EFF_DAZED");
        s.actors[0].ap = 9;
        let arm0 = s.actors[2].body_arm;
        assert!(execute_throw_bomb_rs(&mut s, 0, ft, BOMB_SUB_ACID));
        assert!(s.actors[2].body_arm < arm0, "Acid flask must corrode enemy armor");
        s.actors[0].ap = 9;
        let hp0 = s.actors[2].hp;
        assert!(execute_throw_bomb_rs(&mut s, 0, ft, BOMB_SUB_HOLY));
        assert!(s.actors[2].hp < hp0, "Holy water must damage undead target");
    }
    // 2. Ally Rescue: break_ally_free + wake_ally + bandage_ally
    {
        let mut s = st.fast_clone(11);
        assert!(execute_ally_rescue_rs(&mut s, 0, 1, RESC_SUB_BREAK_FREE));
        assert_eq!(s.actors[1].effects & EFF_NET, 0);
        s.actors[0].ap = 9;
        assert!(execute_ally_rescue_rs(&mut s, 0, 1, RESC_SUB_WAKE_ALLY));
        assert_eq!(s.actors[1].effects & EFF_SLEEPING, 0);
        s.actors[0].ap = 9;
        assert!(execute_ally_rescue_rs(&mut s, 0, 1, RESC_SUB_BANDAGE));
        assert_eq!(s.actors[1].bleed_stacks, 0);
    }
    // 3. Unleash Pet spawns allied beast onto empty adjacent tile
    {
        let mut s = st.fast_clone(12);
        let n0 = s.n_actors;
        let empty_t = (5 * 16 + 5) as i16;
        assert!(execute_unleash_pet_rs(&mut s, 0, empty_t));
        assert_eq!(s.n_actors, n0 + 1);
        assert_eq!(s.occ_actor[empty_t as usize], n0 as i16);
        assert_eq!(s.actors[n0].side, 0);
    }
    // 4. Player Line Breaker pushes enemy and steps into vacated tile
    {
        let mut s = st.fast_clone(13);
        let old_foe_t = s.actors[2].tile;
        assert!(execute_line_breaker_rs(&mut s, 0, 2));
        assert_eq!(s.actors[0].tile, old_foe_t, "Line Breaker must advance into enemy's old tile");
        assert_ne!(s.actors[2].tile, old_foe_t);
    }
    // 5. BGP Actives: 0-AP R1 Seal (separate from EFF_BGP_VESSEL), Discerning (EFF_BGP_VESSEL), Hunting Hour (50% fat recovery), Feint (2-hex beast swap)
    {
        let mut s = st.fast_clone(14);
        assert!(execute_officer_cmd_rs(&mut s, 0, 1, OFF_SUB_BGP_SEAL_VANGUARD));
        assert_eq!(s.actors[0].ap, 9, "R1 bgp_seal must cost 0 AP");
        assert_ne!(s.actors[1].effects & EFF_BGP_SEAL_VANGUARD, 0);
        assert_eq!(s.actors[1].effects & EFF_BGP_VESSEL, 0, "Seal must NOT occupy EFF_BGP_VESSEL");
        assert!(execute_officer_cmd_rs(&mut s, 0, 1, OFF_SUB_BGP_DISCERNING), "Discerning must succeed on an already-sealed brother");
        assert_ne!(s.actors[1].effects & EFF_BGP_VESSEL, 0);
        s.actors[0].ap = 9;
        s.actors[0].fat = 60;
        assert!(execute_company_order_rs(&mut s, 0, ORD_SUB_HUNTING_HOUR));
        assert!(s.actors[0].fat < 40, "Hunting Hour must recover 50% max fatigue");

        // BGP Feint: swap caster with friendly beast at distance 2
        let mut s2 = st.fast_clone(15);
        s2.actors[1].flags |= FL_BEAST;
        s2.actors[1].perks2 |= PERK2_FRIENDLY_BEAST;
        s2.actors[1].effects &= !(EFF_NET | EFF_SLEEPING);
        let old1 = s2.actors[1].tile;
        let t_dist2 = (3 * 16 + 6) as i16;
        s2.occ_actor[old1 as usize] = -1;
        s2.actors[1].tile = t_dist2;
        s2.occ_actor[t_dist2 as usize] = 1;
        let t0 = s2.actors[0].tile;
        let c_feint = CandidateAction { kind: BGP_FEINT_KIND, slot_idx: -1, dest_tile: t0, target_uid: 1, prio_q: 82 };
        assert_eq!(execute_candidate_rs(&mut s2, 0, &c_feint, 0), 1);
        assert_eq!((s2.actors[0].tile, s2.actors[1].tile), (t_dist2, t0), "bgp_feint must swap with friendly beast at dist=2");
    }
}

#[test]
fn test_g87_cat4_special_monsters_hexe_nachzehrer_schrat_serpent_lindwurm() {
    // 1. Hexe Hex (HP reflection + death cleanup) & Charm (temporary side flip + restore on Hexe death)
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
            "rootId": 1, "tq": [1, 2, 10], "tiles": [],
            "actors": [
                {"id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100, "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 95, "rsk": 30, "mdef": 10, "rdef": 10, "brav": 55, "init": 95, "dMin": 30, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 2, "side": 0, "x": 4, "y": 6, "hp": 90, "hpMax": 90, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 10, "rdef": 10, "brav": 35, "init": 90, "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
                {"id": 10, "side": 1, "x": 6, "y": 6, "hp": 90, "hpMax": 90, "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0, "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 50, "rsk": 30, "mdef": 0, "rdef": 0, "init": 85, "dMin": 15, "dMax": 20, "mor": 3, "pAp": 4, "pMaxR": 1, "canHex": true, "canCharm": true, "turnDone": 0}
            ]
        }).to_string();
        let (mut st, _) = parse_live_public_json(&payload, 87306).expect("parse hexe");
        assert!(execute_mon_hex_rs(&mut st, 2, 0));
        assert_ne!(st.actors[2].effects & EFF_HEX_MASTER, 0);
        assert_eq!(st.actors[2].hex_link_uid, 0);

        // Hitting Hexed Hexe reflects HP damage onto linked brother 0!
        let bro_hp0 = st.actors[0].hp;
        st.actors[0].msk = 150;
        let prof = AttackProfile::primary_of(&st.actors[0]);
        for _ in 0..5 {
            st.actors[0].ap = 9;
            execute_attack(&mut st, 0, 2, &prof);
            if st.actors[0].hp < bro_hp0 { break; }
        }
        assert!(st.actors[0].hp < bro_hp0, "Hexe hex_master must reflect HP damage onto linked brother");

        // Charm flips brother 1 to enemy side, and killing Hexe restores orig_side=0!
        st.actors[2].ap = 9;
        st.actors[1].brav = 10; // ensure morale check fails deterministically
        let mut charmed = false;
        for _ in 0..8 {
            st.actors[2].ap = 9;
            if execute_mon_charm_rs(&mut st, 2, 1) && (st.actors[1].effects & EFF_CHARMED) != 0 {
                charmed = true;
                break;
            }
        }
        assert!(charmed, "Hexe charm must flip low-resolve brother");
        assert_eq!(st.actors[1].side, 1);
        on_actor_killed_ext(&mut st, Some(0), 2, false, false, false);
        assert_eq!(st.actors[1].side, 0, "Killing Hexe must immediately restore charmed brother's original side");
        assert_eq!(st.actors[1].effects & EFF_CHARMED, 0);
    }

    // 2. Nachzehrer Gruesome Feast (evolve 1->2->3) + T3 Swallow Whole (detach & release on death!)
    {
        let mut s = make_flat_arena(16, 16);
        s.actors[1].tac_abil_mask |= TAC_MON_FEAST | TAC_MON_SWALLOW;
        s.actors[1].nach_tier = 2;
        s.actors[1].hp = 60;
        s.actors[1].hp_max = 120;
        let corpse_t = s.actors[1].tile;
        s.corpse_tile[corpse_t as usize] = CORPSE_PRESENT;
        s.corpse_max_hp[corpse_t as usize] = 70;
        assert!(execute_mon_feast_rs(&mut s, 1, corpse_t));
        assert_eq!(s.actors[1].nach_tier, 3, "Gruesome Feast must evolve Nachzehrer T2->T3");
        assert!(s.actors[1].hp > 60);
        assert_eq!(s.corpse_tile[corpse_t as usize] & CORPSE_PRESENT, 0);

        // T3 Swallow Whole detaches brother 0 and releases brother 0 onto Nachzehrer's tile upon death!
        s.actors[1].ap = 9;
        let nach_t = s.actors[1].tile;
        assert!(execute_mon_swallow_rs(&mut s, 1, 0));
        assert_ne!(s.actors[0].effects & EFF_SWALLOWED, 0);
        assert_eq!(s.actors[0].tile, -1);
        assert_eq!(s.actors[1].swallowed_uid, 0);
        on_actor_killed_ext(&mut s, Some(0), 1, false, false, false);
        assert_eq!(s.actors[0].effects & EFF_SWALLOWED, 0, "Killing Nachzehrer must release swallowed brother");
        assert_eq!(s.actors[0].tile, nach_t);
        assert_eq!(s.occ_actor[nach_t as usize], 0);
    }

    // 3. Serpent Hook, Schrat Grow Shield, and Lindwurm Tail Slam
    {
        let mut s = make_flat_arena(16, 16);
        // Place brother at (3,4) and enemy monster at (6,4) -> dist=3
        let t_bro = (3 * 16 + 4) as i16;
        let t_mon = (6 * 16 + 4) as i16;
        s.occ_actor[s.actors[0].tile as usize] = -1;
        s.occ_actor[s.actors[1].tile as usize] = -1;
        s.actors[0].tile = t_bro;
        s.occ_actor[t_bro as usize] = 0;
        s.actors[1].tile = t_mon;
        s.occ_actor[t_mon as usize] = 1;
        s.actors[1].tac_abil_mask |= TAC_MON_SERPENT_HOOK | TAC_MON_GROW_SHIELD | TAC_MON_TAIL_SLAM;

        // Serpent Hook drags dist-3 brother adjacent to serpent & staggers!
        assert!(execute_mon_serpent_hook_rs(&mut s, 1, 0));
        assert_eq!(s.map.tile_dist(s.actors[0].tile, s.actors[1].tile), 1, "Serpent hook must drag brother adjacent");
        assert!(s.actors[0].stagger_turns >= 1);

        // Schrat Grow Shield regrows broken shield (live-probed vanilla `schrat_shield`: 32 cond, 20/20 MDef/RDef)
        s.actors[1].ap = 9;
        s.actors[1].flags &= !FL_HAS_SHIELD;
        s.actors[1].sh_cond = 0;
        assert!(execute_mon_grow_shield_rs(&mut s, 1));
        assert!(s.actors[1].has_shield());
        assert_eq!(s.actors[1].sh_cond, 32);

        // Lindwurm Tail Slam hits adjacent brother (live-probed vanilla `tail_slam_skill`: 4 AP)
        s.actors[1].ap = 9;
        s.actors[1].msk = 95;
        let aim_t = s.actors[0].tile;
        assert!(execute_mon_tail_slam_rs(&mut s, 1, aim_t));
        assert_eq!(s.actors[1].ap, 5);
    }
}

#[test]
fn test_g87_audit_01_02_officer_command_encourage_slot_isolation_and_ap_cap() {
    let make_officer_state = |cmd_first: bool, cmd_usable: u64, ally_ap: i64, ally_mor: i64, ally_x: i64| {
        let cmd_slot = json!(["actives.rf_command", 5, 20, 1, 3, 0, cmd_usable, 100, 0, 0]);
        let enc_slot = json!(["actives.rf_encourage", 4, 15, 1, 2, 0, 8, 100, 0, 0]);
        let sk_slots = if cmd_first {
            json!([["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25], cmd_slot, enc_slot])
        } else {
            json!([["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25], enc_slot, cmd_slot])
        };
        let payload = json!({
            "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
            "rootId": 1, "tq": [1, 2, 10], "tiles": [],
            "actors": [
                {
                    "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                    "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                    "msk": 80, "rsk": 50, "mdef": 15, "rdef": 10, "init": 100, "brav": 70,
                    "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                    "skSlots": sk_slots
                },
                {
                    "id": 2, "side": 0, "x": ally_x, "y": 6, "hp": 100, "hpMax": 100,
                    "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                    "fat": 0, "fatMax": 120, "ap": ally_ap, "apMax": 9,
                    "msk": 80, "rsk": 50, "mdef": 15, "rdef": 10, "init": 90, "brav": 55,
                    "dMin": 45, "dMax": 65, "mor": ally_mor, "pAp": 4, "pMaxR": 1, "turnDone": 0
                },
                {
                    "id": 10, "side": 1, "x": 9, "y": 6, "hp": 100, "hpMax": 100,
                    "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                    "msk": 65, "rsk": 40, "mdef": 10, "rdef": 10, "init": 80,
                    "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
                }
            ]
        })
        .to_string();
        parse_live_public_json(&payload, 87401).expect("officer state").0
    };

    // Audit 01: Both forward and reverse skSlots order charge exact (5,20) for rf_command & (4,15) for rf_encourage.
    for cmd_first in [true, false] {
        let mut s_cmd = make_officer_state(cmd_first, 8, 8, 3, 4);
        assert!(execute_officer_cmd_rs(&mut s_cmd, 0, 1, OFF_SUB_COMMAND));
        assert_eq!((s_cmd.actors[0].ap, s_cmd.actors[0].fat), (4, 20), "rf_command must deduct 5 AP / 20 Fat regardless of skSlots order");
        assert_eq!(s_cmd.actors[1].ap, 9, "8/9 AP ally must recover +1 AP to 9");

        let mut s_enc = make_officer_state(cmd_first, 8, 9, 2, 4);
        assert!(execute_officer_cmd_rs(&mut s_enc, 0, 1, OFF_SUB_ENCOURAGE));
        assert_eq!((s_enc.actors[0].ap, s_enc.actors[0].fat), (5, 15), "rf_encourage must deduct 4 AP / 15 Fat regardless of skSlots order");
    }

    // Audit 01: Root-unusable rf_command (flags=0 -> SSLOT_FL_LIVE_CHECKED without SSLOT_FL_USABLE) blocks both candidates & execution.
    {
        let mut s_un = make_officer_state(true, 0, 8, 3, 4);
        let cands = generate_candidates_rs(&s_un, 0, 32);
        assert!(
            !cands.iter().any(|c| c.kind == OFFICER_CMD_KIND && c.dest_tile == OFF_SUB_COMMAND),
            "Root-unusable rf_command must not generate candidates"
        );
        assert!(!execute_officer_cmd_rs(&mut s_un, 0, 1, OFF_SUB_COMMAND), "Root-unusable rf_command must fail execution");
    }

    // Audit 02: Full 9/9 AP target stays at 9 AP (never 10), sets EFF_RF_COMMANDED blocking 2nd command, rejects stunned/fleeing/turn-done.
    {
        let mut s = make_officer_state(true, 8, 9, 3, 4);
        assert!(execute_officer_cmd_rs(&mut s, 0, 1, OFF_SUB_COMMAND));
        assert_eq!(s.actors[1].ap, 9, "Full 9/9 AP target MUST NOT exceed ap_max");
        assert_ne!(s.actors[1].effects & EFF_RF_COMMANDED, 0);
        s.actors[0].ap = 9;
        assert!(!execute_officer_cmd_rs(&mut s, 0, 1, OFF_SUB_COMMAND), "Already commanded ally cannot be commanded again in same round");

        let mut s_st = make_officer_state(true, 8, 7, 3, 4);
        s_st.actors[1].stun_turns = 1;
        s_st.actors[1].effects |= EFF_STUNNED;
        assert!(!execute_officer_cmd_rs(&mut s_st, 0, 1, OFF_SUB_COMMAND), "Stunned target must be rejected");

        let mut s_fl = make_officer_state(true, 8, 7, 0, 4);
        assert!(!execute_officer_cmd_rs(&mut s_fl, 0, 1, OFF_SUB_COMMAND), "Fleeing target must be rejected");

        let mut s_dn = make_officer_state(true, 8, 7, 3, 4);
        s_dn.actors[1].is_turn_done = 1;
        assert!(!execute_officer_cmd_rs(&mut s_dn, 0, 1, OFF_SUB_COMMAND), "Turn-done target must be rejected");
    }

    // Audit 02: rf_encourage enforces actor.morale - target.morale >= dist AND 1/turn spent check.
    {
        // Caster morale=3 (Steady), ally morale=2 (Wavering), dist=2 (x=5 vs x=3): diff=1 < dist=2 -> rejected!
        let mut s_far = make_officer_state(true, 8, 9, 2, 3);
        assert!(!execute_officer_cmd_rs(&mut s_far, 0, 1, OFF_SUB_ENCOURAGE), "Encourage requires morale_diff >= dist");
        // Raise caster morale to 4 (Confident): diff=2 >= dist=2 -> succeeds once, then blocked by EFF_ENCOURAGE_SPENT!
        s_far.actors[0].morale = MORALE_CONFIDENT;
        assert!(execute_officer_cmd_rs(&mut s_far, 0, 1, OFF_SUB_ENCOURAGE));
        assert_ne!(s_far.actors[0].effects & EFF_ENCOURAGE_SPENT, 0);
        s_far.actors[0].ap = 9;
        s_far.actors[1].morale = MORALE_WAVERING;
        assert!(!execute_officer_cmd_rs(&mut s_far, 0, 1, OFF_SUB_ENCOURAGE), "Encourage is strictly 1/turn");
    }
}

#[test]
fn test_g87_audit_03_adjust_dented_armor_no_durability_heal_and_candidates() {
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 45, "bArmMax": 150, "hArm": 35, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 54, "mdef": 15, "rdef": 10, "init": 100,
                "dMin": 50, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "isDent": true, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25],
                    ["actives.rf_adjust_dented_armor", 7, 30, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_adjust_dented_armor_ally", 7, 20, 1, 1, 0, 8, 100, 0, 0]
                ]
            },
            {
                "id": 2, "side": 0, "x": 4, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 45, "bArmMax": 150, "hArm": 35, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 54, "mdef": 15, "rdef": 10, "init": 95,
                "dMin": 50, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "isDent": true, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 9, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 40, "mdef": 10, "rdef": 10, "init": 80,
                "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, _) = parse_live_public_json(&payload, 87403).expect("dented armor state");

    // Both self (68/8) and ally (69/4) must be generated when unengaged with EFF_DENTED_ARMOR.
    let cands = generate_candidates_rs(&st, 0, 48);
    assert!(
        cands.iter().any(|c| c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_ADJUST_ARMOR),
        "Self adjust_dented_armor (68/8) candidate must be generated"
    );
    assert!(
        cands.iter().any(|c| c.kind == ALLY_RESCUE_KIND && c.dest_tile == RESC_SUB_ADJUST_ARMOR_ALLY && c.target_uid == 1),
        "Ally adjust_dented_armor_ally (69/4) candidate must be generated"
    );

    // Self adjust: removes EFF_DENTED_ARMOR (msk rises 72 -> 80), keeps armor strictly 35/45!
    {
        let mut s = st.fast_clone(1);
        assert_eq!(s.actors[0].effective_msk(), 72);
        assert!(execute_tactical_buff_rs(&mut s, 0, BUFF_SUB_ADJUST_ARMOR));
        assert_eq!(s.actors[0].effects & EFF_DENTED_ARMOR, 0);
        assert_eq!((s.actors[0].head_arm, s.actors[0].body_arm), (35, 45), "Self adjust must NOT add armor durability");
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (2, 30));
        assert_eq!(s.actors[0].effective_msk(), 80, "Removing EFF_DENTED_ARMOR must restore /0.90 MSk");
    }

    // Ally adjust: costs (7, 20), removes EFF_DENTED_ARMOR on ally, keeps ally armor strictly 35/45!
    {
        let mut s = st.fast_clone(2);
        assert!(execute_ally_rescue_rs(&mut s, 0, 1, RESC_SUB_ADJUST_ARMOR_ALLY));
        assert_eq!(s.actors[1].effects & EFF_DENTED_ARMOR, 0);
        assert_eq!((s.actors[1].head_arm, s.actors[1].body_arm), (35, 45), "Ally adjust must NOT add armor durability");
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (2, 20));
    }

    // ZoC blocks both self & ally adjust_dented_armor.
    {
        let mut s = st.fast_clone(3);
        let foe_old = s.actors[2].tile;
        let adj_t = (6 * 16 + 6) as i16;
        s.occ_actor[foe_old as usize] = -1;
        s.actors[2].tile = adj_t;
        s.occ_actor[adj_t as usize] = 2;
        assert!(!execute_tactical_buff_rs(&mut s, 0, BUFF_SUB_ADJUST_ARMOR), "Self adjust must fail in ZoC");
        assert!(!execute_ally_rescue_rs(&mut s, 0, 1, RESC_SUB_ADJUST_ARMOR_ALLY), "Ally adjust must fail when caster in ZoC");
    }
}

#[test]
fn test_g87_audit_04_05_swordmaster_meisterhau_push_through_and_direwolf() {
    assert_eq!(ssid_from_name("actives.rf_swordmaster_push_through"), SSID_LINE_BREAKER);
    assert_eq!(ssid_from_name("actives.unleash_direwolf"), SSID_UNLEASH_PET);
    assert_eq!(ssid_from_name("actives.rf_swordmaster_stance_meisterhau"), SSID_SM_STANCE_MH);

    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 95, "rsk": 40, "mdef": 35, "rdef": 15, "init": 115,
                "dMin": 50, "dMax": 65, "mor": 3, "pAp": 4, "pMaxR": 1, "smSt": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25],
                    ["actives.rf_swordmaster_stance_half_swording", 3, 1, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_swordmaster_stance_meisterhau", 3, 1, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.rf_swordmaster_push_through", 4, 25, 1, 1, 0, 136, 100, 0, 0],
                    ["actives.unleash_direwolf", 3, 10, 1, 1, 0, 8, 100, 0, 0]
                ]
            },
            {
                "id": 10, "side": 1, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 180, "bArmMax": 180, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 70, "rsk": 40, "mdef": 15, "rdef": 10, "init": 85,
                "dMin": 35, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87404).expect("sm state");
    assert_ne!(st.actors[0].flags2 & FL2_HAS_LINE_BREAKER, 0);
    assert_ne!(st.actors[0].flags2 & FL2_HAS_UNLEASH_PET, 0);

    let cands = generate_candidates_rs(&st, 0, 48);
    assert!(
        cands.iter().any(|c| c.kind == SM_STANCE_KIND && c.dest_tile == SM_STANCE_MEISTERHAU),
        "Meisterhau (65/3) candidate must be generated when sm_stance != 3"
    );
    assert!(execute_sm_stance_rs(&mut st, 0, SM_STANCE_MEISTERHAU));
    assert_eq!(st.actors[0].sm_stance, SM_STANCE_MEISTERHAU as u8);
    assert_eq!((st.actors[0].ap, st.actors[0].fat), (6, 1));
    assert_ne!(st.actors[0].tac_abil_mask & TAC_SM_TACKLE, 0);
    assert_ne!(st.actors[0].tac_abil_mask & TAC_SM_KICK, 0);
    assert_ne!(st.actors[0].flags2 & FL2_HAS_LINE_BREAKER, 0);
}

#[test]
fn test_g87_audit_06_three_bgp_seals_independent_from_discerning() {
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3, 4, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 50, "mdef": 15, "rdef": 10, "init": 100,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25],
                    ["actives.bgp_seal_vanguard", 0, 0, 1, 8, 0, 8, 100, 0, 0],
                    ["actives.bgp_seal_center", 0, 0, 1, 8, 0, 8, 100, 0, 0],
                    ["actives.bgp_seal_shadow", 0, 0, 1, 8, 0, 8, 100, 0, 0],
                    ["actives.bgp_discerning", 3, 8, 1, 4, 0, 8, 100, 0, 0]
                ]
            },
            {"id": 2, "side": 0, "x": 4, "y": 6, "hp": 100, "hpMax": 100, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 85, "rsk": 30, "mdef": 15, "rdef": 10, "init": 90, "dMin": 55, "dMax": 75, "mor": 3, "pAp": 6, "pMaxR": 1, "is2H": true, "turnDone": 0},
            {"id": 3, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100, "bArm": 250, "bArmMax": 250, "hArm": 250, "hArmMax": 250, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 30, "mdef": 35, "rdef": 25, "init": 80, "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0},
            {"id": 4, "side": 0, "x": 5, "y": 7, "hp": 90, "hpMax": 90, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 85, "rsk": 80, "mdef": 20, "rdef": 20, "init": 125, "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0},
            {"id": 10, "side": 1, "x": 9, "y": 6, "hp": 100, "hpMax": 100, "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150, "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 65, "rsk": 40, "mdef": 10, "rdef": 10, "init": 75, "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87406).expect("seals state");
    assert_eq!(st.actors[0].discerning_uses_left, 3);

    // Apply all 3 seals to 3 distinct brothers in Round 1 without wiping the other 2 seals!
    assert!(execute_officer_cmd_rs(&mut st, 0, 1, OFF_SUB_BGP_SEAL_VANGUARD));
    assert_ne!(st.actors[1].effects & EFF_BGP_SEAL_VANGUARD, 0);
    assert_eq!(st.actors[0].tac_abil_mask & TAC_BGP_SEAL_VANGUARD, 0);
    assert_ne!(st.actors[0].tac_abil_mask & TAC_BGP_SEAL_CENTER, 0);
    assert_ne!(st.actors[0].tac_abil_mask & TAC_BGP_SEAL_SHADOW, 0);

    // Cannot double-seal Ally 1, CAN seal Ally 2 & Ally 3!
    assert!(!execute_officer_cmd_rs(&mut st, 0, 1, OFF_SUB_BGP_SEAL_CENTER));
    assert!(execute_officer_cmd_rs(&mut st, 0, 2, OFF_SUB_BGP_SEAL_CENTER));
    assert!(execute_officer_cmd_rs(&mut st, 0, 3, OFF_SUB_BGP_SEAL_SHADOW));
    assert_ne!(st.actors[2].effects & EFF_BGP_SEAL_CENTER, 0);
    assert_ne!(st.actors[3].effects & EFF_BGP_SEAL_SHADOW, 0);

    // Discerning MUST succeed on already-sealed Ally 1 (independent state bit)!
    assert!(execute_officer_cmd_rs(&mut st, 0, 1, OFF_SUB_BGP_DISCERNING));
    assert_ne!(st.actors[1].effects & EFF_BGP_VESSEL, 0);
    assert_eq!(st.actors[0].discerning_uses_left, 2);
}

#[test]
fn test_g87_audit_07_five_sling_alchemy_bombs() {
    let sling_cases = [
        ("actives.sling_fire_bomb", SSID_BOMB_FIRE, BOMB_FIRE | BOMB_SLING_RANGE),
        ("actives.sling_daze_bomb", SSID_BOMB_DAZE, BOMB_DAZE | BOMB_SLING_RANGE),
        ("actives.sling_smoke_bomb", SSID_BOMB_SMOKE, BOMB_SMOKE | BOMB_SLING_RANGE),
        ("actives.sling_acid_flask", SSID_BOMB_ACID, BOMB_ACID | BOMB_SLING_RANGE),
        ("actives.sling_holy_water", SSID_BOMB_HOLY, BOMB_HOLY | BOMB_SLING_RANGE),
    ];
    for (sid, exp_ssid, exp_bit) in sling_cases {
        assert_eq!(ssid_from_name(sid), exp_ssid, "sling sid {} must map to dedicated SSID", sid);
        assert_eq!(bomb_bit_from_sid(sid), exp_bit, "sling sid {} must map to bomb bit + sling range", sid);
    }

    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 3, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 80, "mdef": 10, "rdef": 15, "init": 100,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 5, "pMaxR": 6, "isRng": true, "turnDone": 0,
                "skSlots": [
                    ["actives.sling_stone", 5, 15, 2, 6, 0, 13, 100, 100, 35],
                    ["actives.sling_fire_bomb", 5, 25, 2, 6, 0, 12, 100, 0, 0],
                    ["actives.sling_daze_bomb", 5, 25, 2, 6, 0, 12, 100, 0, 0],
                    ["actives.sling_smoke_bomb", 5, 25, 2, 6, 0, 12, 100, 0, 0],
                    ["actives.sling_acid_flask", 5, 25, 2, 6, 0, 12, 100, 0, 0],
                    ["actives.sling_holy_water", 5, 25, 2, 6, 0, 12, 100, 0, 0]
                ]
            },
            {
                "id": 10, "side": 1, "x": 8, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 40, "mdef": 10, "rdef": 10, "init": 80,
                "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "isUd": true, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87407).expect("sling bomb state");
    let five_sling_mask = BOMB_FIRE | BOMB_DAZE | BOMB_SMOKE | BOMB_ACID | BOMB_HOLY;
    assert_eq!(st.actors[0].bomb_mask & five_sling_mask, five_sling_mask);
    assert_ne!(st.actors[0].bomb_mask & BOMB_SLING_RANGE, 0);
    // Target at dist=5 (x=3 -> x=8): Sling Daze Bomb succeeds at range 5 and deducts (5, 25)!
    let ft = st.actors[1].tile;
    assert!(execute_throw_bomb_rs(&mut st, 0, ft, BOMB_SUB_DAZE));
    assert_eq!((st.actors[0].ap, st.actors[0].fat), (4, 25));
    assert_ne!(st.actors[1].effects & EFF_DAZED, 0);
    // Sling bomb is blocked when engaged in melee ZoC!
    st.actors[0].ap = 9;
    let adj_t = (4 * 16 + 6) as i16;
    st.occ_actor[ft as usize] = -1;
    st.actors[1].tile = adj_t;
    st.occ_actor[adj_t as usize] = 1;
    assert!(!execute_throw_bomb_rs(&mut st, 0, (7 * 16 + 6) as i16, BOMB_SUB_FIRE), "Sling bomb must be blocked in melee ZoC");
}

#[test]
fn test_g87_audit_08_09_crusader_skills_and_skillbook_heal_miracle() {
    let crus_sids = [
        ("actives.pale_crusader_sanctify", SSID_CRUS_SANCTIFY),
        ("actives.pale_crusader_holy_smite", SSID_CRUS_HOLY_SMITE),
        ("actives.pale_crusader_indictment", SSID_CRUS_INDICTMENT),
        ("actives.pale_crusader_redemption", SSID_CRUS_REDEMPTION),
        ("actives.pale_crusader_blessing", SSID_CRUS_BLESSING),
        ("actives.pale_crusader_inspiration", SSID_CRUS_INSPIRATION),
        ("actives.pale_crusader_mercy", SSID_CRUS_MERCY),
        ("actives.pale_crusader_cleanse_ally", SSID_CRUS_CLEANSE),
        ("actives.pale_crusader_flagellate", SSID_CRUS_FLAGELLATE),
    ];
    for (sid, exp_ssid) in crus_sids {
        let got = ssid_from_name(sid);
        assert_eq!(got, exp_ssid);
        assert_ne!(got, SSID_PALE_SPECIAL, "Crusader active {} must not fall into dummy SSID_PALE_SPECIAL", sid);
    }
    assert_eq!(ssid_from_name("actives.sb_heal_skill"), SSID_SB_HEAL);
    assert_eq!(ssid_from_name("actives.sb_miracle_skill"), SSID_SB_MIRACLE);
    assert_eq!(ssid_from_name("actives.pale_marrow_paste"), SSID_MARROW_PASTE);

    // Skillbook Heal + Miracle + Marrow Paste + Crusader Min-node Indictment/Sanctify/Mercy
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 80, "hpMax": 100,
                "bArm": 100, "bArmMax": 200, "hArm": 100, "hArmMax": 200,
                "fat": 30, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 50, "mdef": 15, "rdef": 10, "init": 100, "brav": 60,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "sbHealC": 3, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25],
                    ["actives.sb_heal_skill", 3, 15, 1, 5, 0, 8, 100, 0, 0],
                    ["actives.sb_miracle_skill", 4, 15, 0, 0, 0, 8, 100, 0, 0],
                    ["actives.pale_marrow_paste", 4, 10, 1, 1, 0, 8, 100, 0, 0]
                ]
            },
            {
                "id": 2, "side": 0, "x": 4, "y": 6, "hp": 40, "hpMax": 100,
                "bArm": 20, "bArmMax": 200, "hArm": 30, "hArmMax": 200,
                "fat": 40, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 10, "rdef": 10, "init": 90,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "isUd": true, "bleedSt": 2, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 8, "y": 6, "hp": 120, "hpMax": 120,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 40, "mdef": 20, "rdef": 15, "init": 95,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 8, 1, 1, 0, 9, 100, 100, 25],
                    ["actives.pale_crusader_indictment", 4, 15, 1, 5, 0, 8, 100, 0, 0],
                    ["actives.pale_crusader_sanctify", 5, 20, 1, 3, 0, 8, 100, 0, 0]
                ]
            }
        ]
    })
    .to_string();
    let (st, _) = parse_live_public_json(&payload, 87408).expect("crusader+sb state");

    // sb_heal_skill: brav=60 -> +50 HP (40->90) & +110 armor (20->130, 30->140), charges 3->2!
    {
        let mut s = st.fast_clone(1);
        assert!(execute_ally_rescue_rs(&mut s, 0, 1, RESC_SUB_SB_HEAL));
        assert_eq!(s.actors[1].hp, 90);
        assert_eq!((s.actors[1].body_arm, s.actors[1].head_arm), (130, 140));
        assert_eq!(s.actors[0].sb_heal_charges, 2);
        assert_eq!((s.actors[0].ap, s.actors[0].fat), (6, 45));
    }
    // pale_marrow_paste: heals adjacent undead +25% HP (40->65) & clears bleed!
    {
        let mut s = st.fast_clone(2);
        assert!(execute_ally_rescue_rs(&mut s, 0, 1, RESC_SUB_MARROW_PASTE));
        assert_eq!(s.actors[1].hp, 65);
        assert_eq!(s.actors[1].bleed_stacks, 0);
    }
    // sb_miracle_skill: heals 2-hex allies +20 HP / -20 Fat (living actor 0: 30 + 15 cost - 20 heal = 25)!
    {
        let mut s = st.fast_clone(3);
        assert!(execute_company_order_rs(&mut s, 0, ORD_SUB_SB_MIRACLE));
        assert_eq!(s.actors[0].hp, 100);
        assert_eq!(s.actors[0].fat, 25);
        assert_eq!(s.actors[1].hp, 60);
    }
    // Enemy Crusader Min-node generates & executes MON_CRUSADER_KIND (Indictment -> -20 MDef/RDef)
    {
        let mut s = st.fast_clone(4);
        let ecands = generate_enemy_min_cands_rs(&s, 2, 12);
        assert!(ecands.iter().any(|c| c.kind == MON_CRUSADER_KIND), "Enemy Crusader must generate MON_CRUSADER_KIND candidates");
        let md0 = s.actors[0].effective_mdef(0);
        assert!(execute_crusader_skill_rs(&mut s, 2, 0, CRUS_SUB_INDICTMENT));
        assert_ne!(s.actors[0].effects & EFF_CRUS_INDICTED, 0);
        assert_eq!(s.actors[0].effective_mdef(0), md0 - 20);
    }
}

#[test]
fn test_g87_audit_10_secondary_attack_first_usable_preserved() {
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 40, "mdef": 15, "rdef": 10, "init": 110,
                "dMin": 35, "dMax": 50, "mor": 3, "pAp": 3, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.stab", 3, 6, 1, 1, 0, 9, 100, 100, 20],
                    ["actives.deathblow", 3, 12, 1, 1, 0, 9, 100, 100, 20],
                    ["actives.bgp_devastating_blow", 6, 25, 1, 1, 0, 1, 140, 100, 30]
                ]
            },
            {
                "id": 10, "side": 1, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 40, "mdef": 10, "rdef": 10, "init": 80,
                "dMin": 30, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, _) = parse_live_public_json(&payload, 87410).expect("sec order state");
    let sec = st.actors[0].secondary_attack_slot().expect("secondary slot must exist");
    assert_eq!(sec.ap_cost, 3, "First usable secondary attack (deathblow) must NOT be overwritten by trailing unusable secondary");
    assert_ne!(sec.sec_flags16() & SEC_FL_DEATHBLOW, 0);
    assert_ne!(sec.flags & SSLOT_FL_USABLE, 0);
}

#[test]
fn test_g87_audit_11_12_undead_regen_and_soften_blows_once_per_turn() {
    // Audit 11: hasPReg & perks[] string array heal 60/100 -> 68/100; minion minReg/minAReg heal directly.
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 60, "hpMax": 100,
                "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 40, "mdef": 0, "rdef": 0, "init": 90,
                "dMin": 20, "dMax": 20, "mor": 3, "pAp": 4, "pMaxR": 1,
                "isUd": true, "hasPReg": true, "hasSoft": true, "turnDone": 0
            },
            {
                "id": 2, "side": 0, "x": 4, "y": 6, "hp": 50, "hpMax": 100,
                "bArm": 40, "bArmMax": 100, "hArm": 30, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 40, "mdef": 5, "rdef": 5, "init": 80,
                "dMin": 20, "dMax": 20, "mor": 3, "pAp": 4, "pMaxR": 1,
                "isUd": true, "isSum": true, "minReg": 13, "minAReg": 18, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 200, "rsk": 40, "mdef": 0, "rdef": 0, "init": 100,
                "dMin": 20, "dMax": 20, "mor": 3, "pAp": 4, "pMaxR": 1,
                "perks": ["perk.pale_ud_regenerative"], "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87411).expect("regen+soften state");
    assert_ne!(st.actors[0].perks & PERK_PALE_REGEN, 0);
    assert_ne!(st.actors[0].perks & PERK_SOFTEN_BLOWS, 0);
    assert_ne!(st.actors[2].perks & PERK_PALE_REGEN, 0, "perks[] array must set PERK_PALE_REGEN");

    assert!(on_actor_turn_start(&mut st, 0));
    assert_eq!(st.actors[0].hp, 68, "pale_ud_regenerative must heal 60/100 -> 68/100 on turn start");

    assert!(on_actor_turn_start(&mut st, 1));
    assert_eq!(st.actors[1].hp, 63, "minion minReg=13 must heal 50 -> 63");
    assert_eq!((st.actors[1].body_arm, st.actors[1].head_arm), (58, 48), "minion minAReg=18 must repair body & head armor");

    // Audit 12: soften_blows reduces ONLY the 1st qualifying hit (-25%: 20 -> 15); 2nd hit in same turn deals full 20!
    st.actors[0].hp = 100;
    st.actors[0].soften_blows_used = 0;
    st.actors[2].head_chance = 0;
    let mut prof = AttackProfile::primary_of(&st.actors[2]);
    prof.ap_cost = 0;
    prof.fat_cost = 0;
    prof.hit_bonus = 95;
    assert!(execute_attack(&mut st, 2, 0, &prof));
    assert_eq!(st.actors[0].hp, 85, "First hit with soften_blows must deal 15 (20 * 0.75)");
    assert_eq!(st.actors[0].soften_blows_used, 1, "First qualifying hit must consume soften_blows_used");

    assert!(execute_attack(&mut st, 2, 0, &prof));
    assert_eq!(st.actors[0].hp, 65, "Second hit in same turn must deal full 20 (85 -> 65)");

    // Resets on defender's own turn start!
    assert!(on_actor_turn_start(&mut st, 0));
    assert_eq!(st.actors[0].soften_blows_used, 0);
}

#[test]
fn test_g87_audit_13_14_juggernaut_perks_and_bloodlust_stacks_unbake() {
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 3, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 200, "rsk": 40, "mdef": 15, "rdef": 10, "init": 130, "brav": 65,
                "dMin": 30, "dMax": 30, "mor": 3, "pAp": 4, "pMaxR": 1,
                "hasJug": true, "hasIJug": true, "ijDmg": 10, "hasBld": true, "bldSt": 2, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 0, "rdef": 0, "init": 80,
                "dMin": 20, "dMax": 20, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87413).expect("jug+bld state");

    // Audit 13: hasJug + hasIJug parsed cleanly & straight 2-hex ray move charges +10 flat melee damage!
    assert_ne!(st.actors[0].perks2 & PERK2_JUGGERNAUT, 0);
    assert_ne!(st.actors[0].perks2 & PERK2_BGP_IRON_JUGGERNAUT, 0);
    assert_ne!(st.actors[0].flags & FL_IMM_KB, 0);
    assert_eq!(st.actors[0].ijug_dmg, 10);

    // Audit 14: bldSt=2 unbakes cleanly so root Initiative==130 and Bravery==65 (NO double x1.30!), then decays 2->1 on turn start.
    assert_eq!(st.actors[0].bloodlust_stacks, 2);
    assert_eq!(st.actors[0].stat_initiative().round() as i32, 130, "Root initiative must not double-multiply Bloodlust");
    assert_eq!(st.actors[0].effective_bravery().round() as i32, 65, "Root bravery must not double-multiply Bloodlust");
    assert!(on_actor_turn_start(&mut st, 0));
    assert_eq!(st.actors[0].bloodlust_stacks, 1, "Bloodlust must decay 2 -> 1 at turn start");
    assert_eq!(st.actors[0].stat_initiative().round() as i32, 115);

    // Move 2 hexes straight along a true hex ray from (3,6) -> (3,7) -> (3,8), then attack adjacent enemy at (3,9)!
    let foe_old = st.actors[1].tile;
    let foe_t = (3 * 16 + 9) as i16;
    st.occ_actor[foe_old as usize] = -1;
    st.actors[1].tile = foe_t;
    st.occ_actor[foe_t as usize] = 1;
    let dest_t = (3 * 16 + 8) as i16;
    assert!(move_actor_opts(&mut st, 0, dest_t, 4, 8, 2, false));
    assert_ne!(st.actors[0].effects & EFF_IJUG_CHARGED, 0, "Straight 2-hex ray move must set EFF_IJUG_CHARGED");

    st.actors[0].head_chance = 0;
    let mut prof = AttackProfile::primary_of(&st.actors[0]);
    prof.ap_cost = 0;
    prof.fat_cost = 0;
    prof.hit_bonus = 95;
    assert!(execute_attack(&mut st, 0, 1, &prof));
    assert_eq!(st.actors[1].hp, 60, "Charged Iron Juggernaut hit must deal 30 + 10 = 40 dmg (100 -> 60)");
    assert_eq!(st.actors[0].effects & EFF_IJUG_CHARGED, 0, "Charge must be consumed on melee strike");
}

#[test]
fn test_g87_shieldman_high_ground_cohesion_blocks_corner_detachment() {
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 3, 4, 5, 10, 11, 12, 13],
        "tiles": [
            [3, 3, 1, 0],
            [6, 6, 1, 0]
        ],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 5, "hp": 95, "hpMax": 95,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 35, "mdef": 35, "rdef": 25, "init": 95,
                "hasSh": true, "shC": 48, "shM": 20, "shR": 20,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 2, "side": 0, "x": 6, "y": 8, "hp": 95, "hpMax": 95,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 30, "rdef": 20, "init": 90,
                "hasSh": true, "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 3, "side": 0, "x": 7, "y": 8, "hp": 95, "hpMax": 95,
                "bArm": 220, "bArmMax": 220, "hArm": 220, "hArmMax": 220,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 82, "rsk": 35, "mdef": 25, "rdef": 10, "init": 88,
                "is2H": true, "dMin": 80, "dMax": 100, "mor": 3, "pAp": 6, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 4, "side": 0, "x": 7, "y": 9, "hp": 95, "hpMax": 95,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 30, "rdef": 20, "init": 86,
                "hasSh": true, "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 5, "side": 0, "x": 5, "y": 8, "hp": 70, "hpMax": 70,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 85, "mdef": 10, "rdef": 15, "init": 105,
                "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMaxR": 6, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 10, "y": 8, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 35, "mdef": 30, "rdef": 20, "init": 85,
                "hasSh": true, "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 11, "side": 1, "x": 10, "y": 9, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 35, "mdef": 30, "rdef": 20, "init": 84,
                "hasSh": true, "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 12, "side": 1, "x": 12, "y": 8, "hp": 65, "hpMax": 65,
                "bArm": 95, "bArmMax": 95, "hArm": 95, "hArmMax": 95,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 80, "mdef": 10, "rdef": 15, "init": 100,
                "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMaxR": 6, "turnDone": 0
            },
            {
                "id": 13, "side": 1, "x": 12, "y": 9, "hp": 65, "hpMax": 65,
                "bArm": 95, "bArmMax": 95, "hArm": 95, "hArmMax": 95,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 80, "mdef": 10, "rdef": 15, "init": 99,
                "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMaxR": 6, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, _) = parse_live_public_json(&payload, 87501).expect("cohesion state");
    let far_corner_t = (3 * 16 + 3) as i16;
    let in_form_hill_t = (6 * 16 + 6) as i16;
    assert_eq!(st.map.levels[far_corner_t as usize], 1);
    assert_eq!(st.map.levels[in_form_hill_t as usize], 1);
    let (anc_t, anc_cnt, _) = melee_formation_anchor_tile(&st, 0, 0);
    assert!(anc_cnt >= 3 && anc_t >= 0);
    assert!(st.map.tile_dist(far_corner_t, anc_t) > 4);
    assert!(st.map.tile_dist(in_form_hill_t, anc_t) <= 3);

    let cands = generate_candidates_rs(&st, 0, 24);
    assert!(
        !cands.iter().any(|c| (c.kind == 15 || c.kind == MOVE_RETREAT_KIND) && c.dest_tile == far_corner_t),
        "Shieldman must NOT detach to far bottom-left corner hill (3,3) via move_cover/move_retreat"
    );
    assert!(
        cands.iter().any(|c| c.kind == 15 && c.dest_tile == in_form_hill_t),
        "Shieldman should still consider cohesive in-formation hill (6,6)"
    );
}

#[test]
fn test_g87_crossbow_hvt_seats_and_take_aim_rollout_snipes_2h_and_ranged() {
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10, 11, 12, 13, 14], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 4, "y": 6, "hp": 70, "hpMax": 70,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 105, "ap": 9, "apMax": 9,
                "msk": 55, "rsk": 92, "mdef": 10, "rdef": 15, "init": 105,
                "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10,
                "canTA": true,
                "dMin": 50, "dMax": 70, "armM": 0.75, "dirM": 0.70,
                "mor": 3, "pAp": 3, "pMaxR": 6, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 7, "y": 5, "hp": 52, "hpMax": 75,
                "bArm": 185, "bArmMax": 195, "hArm": 185, "hArmMax": 195,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 35, "mdef": 32, "rdef": 25, "init": 85,
                "hasSh": true, "shC": 48, "shM": 20, "shR": 20,
                "dMin": 40, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 11, "side": 1, "x": 7, "y": 6, "hp": 54, "hpMax": 75,
                "bArm": 185, "bArmMax": 195, "hArm": 185, "hArmMax": 195,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 35, "mdef": 32, "rdef": 25, "init": 84,
                "hasSh": true, "shC": 48, "shM": 20, "shR": 20,
                "dMin": 40, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 12, "side": 1, "x": 7, "y": 7, "hp": 53, "hpMax": 75,
                "bArm": 185, "bArmMax": 195, "hArm": 185, "hArmMax": 195,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 35, "mdef": 32, "rdef": 25, "init": 83,
                "hasSh": true, "shC": 48, "shM": 20, "shR": 20,
                "dMin": 40, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 13, "side": 1, "x": 7, "y": 8, "hp": 95, "hpMax": 95,
                "bArm": 240, "bArmMax": 240, "hArm": 240, "hArmMax": 240,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 35, "mdef": 22, "rdef": 10, "init": 88,
                "is2H": true, "hasSh": false,
                "dMin": 85, "dMax": 105, "mor": 3, "pAp": 6, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 14, "side": 1, "x": 8, "y": 6, "hp": 65, "hpMax": 65,
                "bArm": 95, "bArmMax": 95, "hArm": 95, "hArmMax": 95,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 85, "mdef": 10, "rdef": 15, "init": 102,
                "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMaxR": 6, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87502).expect("xbow hvt state");
    assert!(st.actors[0].is_ranged());
    assert!(st.actors[1].has_shield() && st.actors[2].has_shield() && st.actors[3].has_shield());
    assert!(st.actors[4].is_2h() && !st.actors[4].has_shield());
    assert!(st.actors[5].is_ranged());
    refresh_public_focus_blackboard(&mut st);

    let cands = generate_candidates_rs(&st, 0, 24);
    let pri_targets: Vec<i16> = cands
        .iter()
        .filter(|c| c.kind == ATTACK_PRIMARY_KIND)
        .map(|c| c.target_uid)
        .collect();
    assert!(pri_targets.contains(&4), "2H Greatsword (uid=4) must have a guaranteed ATTACK_PRIMARY seat: {pri_targets:?}");
    assert!(pri_targets.contains(&5), "Enemy Crossbowman (uid=5) must have a guaranteed ATTACK_PRIMARY seat: {pri_targets:?}");
    let ta_cand = cands.iter().find(|c| c.kind == 12).expect("Take Aim (kind=12) must be generated for covered enemy xbow");
    assert!(ta_cand.prio_q >= 90, "Take Aim with covered HVT must have high prio_q >= 90, got {}", ta_cand.prio_q);

    // With Take Aim active, leaf rollout (REGIME_COUNTER_CONTROL) must snipe the 2H Greatsword or Enemy Crossbowman, NOT the 3 shielded Footmen!
    st.actors[0].effects |= EFF_TAKE_AIM;
    st.actors[0].rsk = 200;
    let foot_hp_before = [st.actors[1].hp, st.actors[2].hp, st.actors[3].hp];
    let hvt_hp_before = [st.actors[4].hp, st.actors[5].hp];
    assert_eq!(step_actor_regime(&mut st, 0, REGIME_COUNTER_CONTROL), 1);
    let foot_hit = st.actors[1].hp < foot_hp_before[0]
        || st.actors[2].hp < foot_hp_before[1]
        || st.actors[3].hp < foot_hp_before[2];
    let hvt_hit = st.actors[4].hp < hvt_hp_before[0] || st.actors[5].hp < hvt_hp_before[1];
    assert!(hvt_hit && !foot_hit, "Crossbow rollout with Take Aim must hit 2H Greatsword or Enemy Xbow, not shielded Footmen");
}

#[test]
fn test_g87_hammer_ignores_fleeing_xbow_and_surrounds_active_knight() {
    let payload = json!({
        "w": 16, "h": 16, "round": 11, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10, 11], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 6, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180,
                "fat": 20, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 35, "mdef": 25, "rdef": 10, "init": 95,
                "hasSh": false, "armM": 2.0, "dirM": 0.50,
                "dMin": 30, "dMax": 40,
                "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 2, "side": 0, "x": 10, "y": 6, "hp": 80, "hpMax": 100,
                "bArm": 250, "bArmMax": 280, "hArm": 250, "hArmMax": 280,
                "fat": 30, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 82, "rsk": 35, "mdef": 38, "rdef": 20, "init": 80,
                "hasSh": true, "dMin": 55, "dMax": 70,
                "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 3, "y": 6, "hp": 20, "hpMax": 65,
                "bArm": 40, "bArmMax": 95, "hArm": 40, "hArmMax": 95,
                "fat": 40, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 45, "rsk": 75, "mdef": 5, "rdef": 10, "init": 100,
                "isRng": true, "isXbow": true, "isLoad": false, "ammo": 5,
                "dMin": 50, "dMax": 70, "mor": 0, "pAp": 3, "pMaxR": 6, "turnDone": 0
            },
            {
                "id": 11, "side": 1, "x": 11, "y": 6, "hp": 115, "hpMax": 120,
                "bArm": 300, "bArmMax": 300, "hArm": 300, "hArmMax": 300,
                "fat": 35, "fatMax": 125, "ap": 9, "apMax": 9,
                "msk": 88, "rsk": 35, "mdef": 42, "rdef": 20, "init": 78,
                "hasSh": true, "dMin": 55, "dMax": 75,
                "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87503).expect("hammer vs knight/fleeing xbow");
    assert!(is_armor_breaker_melee(&st.actors[0]));
    refresh_public_focus_blackboard(&mut st);

    let cands = generate_candidates_rs(&st, 0, 24);
    assert!(
        !cands.iter().any(|c| (c.kind == MOVE_ENGAGE_KIND || c.kind == STEP_AND_ATTACK_KIND) && c.target_uid == 2),
        "1H Hammer must NOT generate engage/step_and_attack toward fleeing crossbowman while active Royal Knight lives"
    );
    assert!(
        !cands.iter().any(|c| c.kind == 16 && st.map.tile_dist(c.dest_tile, st.actors[2].tile) <= 1),
        "1H Hammer must NOT flank fleeing crossbowman while active Royal Knight lives"
    );

    let d_knight_before = st.map.tile_dist(st.actors[0].tile, st.actors[3].tile);
    let d_xbow_before = st.map.tile_dist(st.actors[0].tile, st.actors[2].tile);
    assert_eq!(step_actor_regime(&mut st, 0, REGIME_COUNTER_CONTROL), 1);
    let d_knight_after = st.map.tile_dist(st.actors[0].tile, st.actors[3].tile);
    let d_xbow_after = st.map.tile_dist(st.actors[0].tile, st.actors[2].tile);
    assert!(
        d_knight_after < d_knight_before && d_xbow_after > d_xbow_before,
        "1H Hammer rollout must move toward active Royal Knight ({d_knight_before} -> {d_knight_after}), NOT chase fleeing Xbow ({d_xbow_before} -> {d_xbow_after})"
    );
}

#[test]
fn test_g87_no_distant_shieldwall_when_enemies_out_of_reach() {
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10, 11, 12], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 4, "y": 10, "hp": 90, "hpMax": 90,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 32, "rdef": 25, "init": 78,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9],
                    ["actives.shieldwall", 4, 20, 0, 0, 0, 8]
                ]
            },
            {
                "id": 10, "side": 1, "x": 10, "y": 10, "hp": 90, "hpMax": 90,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 30, "rdef": 25, "init": 78,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15, "canLB": true,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 11, "side": 1, "x": 12, "y": 9, "hp": 65, "hpMax": 65,
                "bArm": 95, "bArmMax": 95, "hArm": 90, "hArmMax": 90,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 45, "rsk": 80, "mdef": 5, "rdef": 10, "init": 102,
                "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMaxR": 6, "turnDone": 0
            },
            {
                "id": 12, "side": 1, "x": 12, "y": 11, "hp": 65, "hpMax": 65,
                "bArm": 95, "bArmMax": 95, "hArm": 90, "hArmMax": 90,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 45, "rsk": 80, "mdef": 5, "rdef": 10, "init": 101,
                "isRng": true, "isXbow": true, "isLoad": true, "ammo": 10,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMaxR": 6, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87504).expect("distant shieldwall state");
    assert_ne!(st.actors[0].skills & SK_SHIELDWALL, 0);
    assert_eq!(st.map.tile_dist(st.actors[0].tile, st.actors[1].tile), 6);
    assert_eq!(st.map.tile_dist(st.actors[0].tile, st.actors[2].tile), 8);

    let cands = generate_candidates_rs(&st, 0, 24);
    assert!(
        !cands.iter().any(|c| c.kind == 5),
        "Shieldman 6 hexes from Footman (even with Line Breaker) and 8 hexes from range-6 Crossbows must NOT generate Shieldwall (kind=5)"
    );
    let mut st_hold = st.fast_clone(87504);
    let _ = step_actor_regime(&mut st_hold, 0, REGIME_COVER_SCREEN);
    assert_eq!(
        st_hold.actors[0].effects & EFF_SHIELDWALL,
        0,
        "REGIME_COVER_SCREEN must NOT waste Round-1 Shieldwall when no enemy can reach"
    );

    // Once engaged in melee (`dist == 1`) with genuine hit risk (`msk 85 vs mdef 32 -> 53% > 45%`), Shieldwall (kind=5) MUST be generated!
    st.actors[1].msk = 85;
    st.actors[1].r1_msk_unbaked = 85.0;
    let old_ft = st.actors[1].tile;
    let adj_ft = st.map.neighbors[st.actors[0].tile as usize]
        .iter()
        .copied()
        .find(|&nb| nb >= 0 && st.occ_actor[nb as usize] < 0)
        .expect("adjacent empty tile");
    st.occ_actor[old_ft as usize] = -1;
    st.actors[1].tile = adj_ft;
    st.occ_actor[adj_ft as usize] = 1;
    assert_eq!(st.map.tile_dist(st.actors[0].tile, st.actors[1].tile), 1);
    let cands_eng = generate_candidates_rs(&st, 0, 24);
    assert!(
        cands_eng.iter().any(|c| c.kind == 5),
        "Engaged Shieldman (my_zoc == 1) must still generate Shieldwall (kind=5)"
    );
}

#[test]
fn test_g87_polearm_bannerman_waits_instead_of_unscreened_dist2_vs_unacted_melee() {
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 85, "hpMax": 85,
                "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 35, "mdef": 12, "rdef": 8, "init": 100,
                "hasSh": false, "dMin": 55, "dMax": 85, "mor": 3,
                "pAp": 5, "pMinR": 1, "pMaxR": 2, "idealR": 2, "turnDone": 0
            },
            {
                "id": 2, "side": 0, "x": 4, "y": 7, "hp": 95, "hpMax": 95,
                "bArm": 240, "bArmMax": 240, "hArm": 230, "hArmMax": 230,
                "fat": 10, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 78, "rsk": 35, "mdef": 34, "rdef": 22, "init": 75,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 9, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180,
                "fat": 10, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 35, "mdef": 22, "rdef": 10, "init": 85,
                "hasSh": false, "dMin": 40, "dMax": 55, "mor": 3,
                "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87505).expect("reach2 turn-sync state");
    assert_eq!(st.map.tile_dist(st.actors[0].tile, st.actors[2].tile), 4);
    refresh_public_focus_blackboard(&mut st);

    let mut st_roll = st.fast_clone(87505);
    assert_eq!(
        step_actor_regime(&mut st_roll, 0, REGIME_DEFAULT),
        2,
        "Unshielded Reach-2 Polearm/Bannerman in R2 Phase 1 must Wait (res=2) instead of walking to unscreened dist-2 of an unacted enemy melee"
    );

    let cands = generate_candidates_rs(&st, 0, 24);
    let wait_c = cands.iter().find(|c| c.kind == 1).expect("Wait (kind=1) must be generated for Reach-2 turn sync");
    assert!(wait_c.prio_q >= 88, "Reach-2 sync Wait must have prio_q >= 88, got {}", wait_c.prio_q);
    assert!(
        !cands.iter().any(|c| (c.kind == STEP_AND_ATTACK_KIND || c.kind == MOVE_ENGAGE_KIND || c.kind == 16)
            && st.map.tile_dist(c.dest_tile, st.actors[2].tile) <= 2),
        "Must NOT propose unscreened dist <= 2 step/engage/flank into unacted enemy melee before allied Shieldbearer acts"
    );

    // Once our allied Shieldbearer stands adjacent to the enemy on the lane between Polearm and enemy, step_and_attack IS allowed!
    let old_sh = st.actors[1].tile;
    let foe_t = st.actors[2].tile;
    let pole_t = st.actors[0].tile;
    let scr_sh = st.map.neighbors[foe_t as usize]
        .iter()
        .copied()
        .filter(|&nb| nb >= 0 && st.occ_actor[nb as usize] < 0)
        .min_by_key(|&nb| st.map.tile_dist(nb, pole_t))
        .expect("screening tile between polearm and enemy");
    st.occ_actor[old_sh as usize] = -1;
    st.actors[1].tile = scr_sh;
    st.occ_actor[scr_sh as usize] = 1;
    let cands_scr = generate_candidates_rs(&st, 0, 24);
    assert!(
        cands_scr.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND && c.target_uid == 2),
        "Once allied Shieldbearer screens the enemy at (8, 6), Reach-2 step_and_attack must be allowed"
    );
}

#[test]
fn test_g87_shieldman_prefers_walk_2_hexes_over_high_fatigue_rotation_for_same_attack() {
    let payload = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 4, "y": 7, "hp": 115, "hpMax": 115,
                "bArm": 300, "bArmMax": 300, "hArm": 300, "hArmMax": 300,
                "fat": 20, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 88, "rsk": 35, "mdef": 40, "rdef": 20, "init": 78,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 50, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9],
                    ["actives.rotation", 3, 25, 1, 1, 0, 136]
                ]
            },
            {
                "id": 2, "side": 0, "x": 5, "y": 6, "hp": 52, "hpMax": 95,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 20, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 35, "mdef": 18, "rdef": 10, "init": 95,
                "hasSh": false, "dMin": 50, "dMax": 70, "mor": 3,
                "pAp": 5, "pMinR": 1, "pMaxR": 2, "idealR": 2, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 6, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 30, "rdef": 20, "init": 76,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87506).expect("rotation vs walk2 state");
    assert_ne!(st.actors[0].skills & SK_ROTATION, 0);
    assert!(!st.actors[0].is_live_slot_root_unusable(SSID_ROTATION));
    assert_eq!(st.map.tile_dist(st.actors[0].tile, st.actors[1].tile), 1);
    assert_eq!(st.map.tile_dist(st.actors[1].tile, st.actors[2].tile), 1);
    assert_eq!(st.map.tile_dist(st.actors[0].tile, st.actors[2].tile), 2);
    refresh_public_focus_blackboard(&mut st);

    let cands = generate_candidates_rs(&st, 0, 24);
    assert!(
        !cands.iter().any(|c| c.kind == 14),
        "Knight at 9 AP with open 2-hex walk (4 AP / 8 Fat + 1 slash) must NOT burn 25-Fatigue Rotation (kind=14) on non-emergency ally (52/95 HP, 200 armor, 1 ZoC)"
    );
    assert!(
        cands.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND && c.target_uid == 2),
        "Knight must propose direct step_and_attack (kind=54) walking 2 hexes to strike the enemy directly"
    );

    // True emergency rescue: if ally drops to critical 25/95 HP (< 42%), Rotation (kind=14) MUST still be generated!
    st.actors[1].hp = 25;
    let cands_emerg = generate_candidates_rs(&st, 0, 24);
    assert!(
        cands_emerg.iter().any(|c| c.kind == 14 && c.target_uid == 1),
        "Critically wounded ally (25/95 HP < 42%) must still receive emergency Rotation rescue (kind=14)"
    );
}

#[test]
fn test_g87_polearm_sidesteps_enemy_greatsword_split_collinear_ray() {
    let payload = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 4, "y": 6, "hp": 85, "hpMax": 85,
                "bArm": 180, "bArmMax": 180, "hArm": 170, "hArmMax": 170,
                "fat": 15, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 35, "mdef": 16, "rdef": 10, "init": 95,
                "hasSh": false, "is2H": true, "dMin": 55, "dMax": 85, "mor": 3,
                "pAp": 5, "pMinR": 1, "pMaxR": 2, "idealR": 2, "turnDone": 0,
                "skSlots": [["actives.impale", 5, 11, 1, 2, 10, 9]]
            },
            {
                "id": 2, "side": 0, "x": 5, "y": 6, "hp": 105, "hpMax": 105,
                "bArm": 260, "bArmMax": 260, "hArm": 250, "hArmMax": 250,
                "fat": 20, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 35, "mdef": 38, "rdef": 20, "init": 70,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1
            },
            {
                "id": 10, "side": 1, "x": 6, "y": 6, "hp": 95, "hpMax": 95,
                "bArm": 240, "bArmMax": 240, "hArm": 210, "hArmMax": 210,
                "fat": 15, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 35, "mdef": 22, "rdef": 10, "init": 80,
                "hasSh": false, "is2H": true, "canSplit": true, "canAoe": true,
                "dMin": 85, "dMax": 100, "mor": 3, "pAp": 6, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87507).expect("polearm split ray state");
    let enemy_t = st.actors[2].tile;
    let shield_t = st.actors[1].tile;
    assert_eq!(st.map.tile_dist(enemy_t, shield_t), 1);
    let d0 = (0..6)
        .find(|&d| st.map.neighbors[enemy_t as usize][d] == shield_t)
        .expect("shieldman adjacent to greatsword");
    let col_t = st.map.neighbors[shield_t as usize][d0];
    assert!(col_t >= 0, "collinear split tile must exist");
    let off_t = st.map.neighbors[shield_t as usize][(d0 + 1) % 6];
    assert!(off_t >= 0 && st.map.tile_dist(enemy_t, off_t) == 2 && off_t != col_t);
    // Place polearm right on the collinear Split ray tile
    let old_t = st.actors[0].tile;
    st.occ_actor[old_t as usize] = -1;
    st.actors[0].tile = col_t;
    st.occ_actor[col_t as usize] = 0;

    let foes = [2usize];
    let col_pen = enemy_aoe_reach2_exposure_penalty(&st, 0, col_t, &foes);
    let off_pen = enemy_aoe_reach2_exposure_penalty(&st, 0, off_t, &foes);
    assert!(col_pen >= 45.0, "Collinear Split tile behind engaged shieldman must carry >=45 AoE penalty, got {col_pen}");
    assert!(off_pen < 1.0, "Off-axis dist-2 tile must be Split-safe (0 penalty), got {off_pen}");

    refresh_public_focus_blackboard(&mut st);
    let cands = generate_candidates_rs(&st, 0, 24);
    let best_sa = cands
        .iter()
        .find(|c| c.kind == STEP_AND_ATTACK_KIND && c.target_uid == 2)
        .expect("Polearm on Split ray must propose off-axis step_and_attack");
    assert_ne!(best_sa.dest_tile, col_t, "step_and_attack must move off collinear Split ray");
    assert!(
        enemy_aoe_reach2_exposure_penalty(&st, 0, best_sa.dest_tile, &foes) < 1.0,
        "step_and_attack destination must dodge enemy Split ray"
    );

    // Rollout base policy must sidestep off the Split ray BEFORE striking while keeping attack AP!
    let rc = step_actor_regime(&mut st, 0, REGIME_DEFAULT);
    assert_eq!(rc, 1, "Polearm must execute 1-hex AoE sidestep before standing strike");
    assert_ne!(st.actors[0].tile, col_t, "Polearm must move off the collinear Split tile");
    assert!(
        enemy_aoe_reach2_exposure_penalty(&st, 0, st.actors[0].tile, &foes) < 1.0,
        "Post-sidestep tile must have 0 Split AoE exposure"
    );
    assert!(st.actors[0].ap >= 5, "1-hex sidestep must preserve >= 5 AP for Polearm strike");
}

#[test]
fn test_g87_healthy_greatsword_skips_footwork_retreat_and_descends_rear_hill() {
    // Part A: Healthy engaged 2H Greatsword with Footwork must NOT retreat out of ZoC; critically hurt (<55% HP) MUST be allowed.
    let payload_a = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10], "tiles": [{"x": 5, "y": 6, "lvl": 1}],
        "actors": [
            {
                "id": 1, "side": 0, "x": 6, "y": 6, "hp": 95, "hpMax": 95,
                "bArm": 240, "bArmMax": 240, "hArm": 210, "hArmMax": 210,
                "fat": 25, "fatMax": 115, "ap": 3, "apMax": 9,
                "msk": 85, "rsk": 35, "mdef": 24, "rdef": 10, "init": 80,
                "hasSh": false, "is2H": true, "dMin": 85, "dMax": 100, "mor": 3,
                "pAp": 6, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.overhead_strike", 6, 15, 1, 1, 0, 9],
                    ["actives.footwork", 3, 20, 1, 1, 0, 136]
                ]
            },
            {
                "id": 10, "side": 1, "x": 7, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 20, "rdef": 10, "init": 75,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st_a, _) = parse_live_public_json(&payload_a, 87508).expect("greatsword footwork state");
    if let Some(rear_ti) = (0..st_a.map.n_tiles).find(|&i| st_a.map.pos_x[i] == 5 && st_a.map.pos_y[i] == 6) {
        std::sync::Arc::make_mut(&mut st_a.map).levels[rear_ti] = 1;
    }
    assert_ne!(st_a.actors[0].skills & SK_FOOTWORK, 0);
    let cands_healthy = generate_candidates_rs(&st_a, 0, 24);
    assert!(
        !cands_healthy.iter().any(|c| c.kind == 19),
        "Healthy 1-tile 2H Greatsword (95/95 HP, 240 arm, 1 ZoC) must NOT propose Footwork retreat (kind=19)"
    );
    st_a.actors[0].hp = 40;
    let cands_hurt = generate_candidates_rs(&st_a, 0, 24);
    assert!(
        cands_hurt.iter().any(|c| c.kind == 19),
        "Critically wounded 2H Greatsword (40/95 HP < 55%) MUST still propose Footwork escape (kind=19)"
    );

    // Part B: Healthy 2H Greatsword stranded on a Level-1 rear hill at dist=3 (round=4) while an ally is engaged must descend!
    let payload_b = json!({
        "w": 16, "h": 16, "round": 4, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [{"x": 4, "y": 6, "lvl": 1}],
        "actors": [
            {
                "id": 1, "side": 0, "x": 4, "y": 6, "hp": 95, "hpMax": 95,
                "bArm": 240, "bArmMax": 240, "hArm": 210, "hArmMax": 210,
                "fat": 20, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 35, "mdef": 24, "rdef": 10, "init": 80,
                "hasSh": false, "is2H": true, "dMin": 85, "dMax": 100, "mor": 3,
                "pAp": 6, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 0
            },
            {
                "id": 2, "side": 0, "x": 6, "y": 6, "hp": 105, "hpMax": 105,
                "bArm": 260, "bArmMax": 260, "hArm": 250, "hArmMax": 250,
                "fat": 20, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 35, "mdef": 38, "rdef": 20, "init": 70,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1
            },
            {
                "id": 10, "side": 1, "x": 7, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 20, "rdef": 10, "init": 75,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st_b, _) = parse_live_public_json(&payload_b, 87509).expect("rear hill descent state");
    let start_tile = st_b.actors[0].tile;
    std::sync::Arc::make_mut(&mut st_b.map).levels[start_tile as usize] = 1;
    let start_d = st_b.map.tile_dist(start_tile, st_b.actors[2].tile);
    assert_eq!(st_b.map.levels[start_tile as usize], 1);
    assert_eq!(start_d, 3);
    let rc_b = step_actor_regime(&mut st_b, 0, REGIME_DEFAULT);
    assert_eq!(rc_b, 1, "Stranded rear-hill Greatsword must step down to rejoin frontline combat");
    let end_d = st_b.map.tile_dist(st_b.actors[0].tile, st_b.actors[2].tile);
    assert!(end_d < start_d, "Greatsword must close distance from rear hill (start_d={start_d}, end_d={end_d})");
}

#[test]
fn test_g87_endgame_no_futile_fleeing_chase_or_human_corpse_wander() {
    let payload = json!({
        "w": 16, "h": 16, "round": 9, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10], "tiles": [],
        "corpses": [{"x": 8, "y": 7, "fl": 3, "hp": 95, "arm": 210}],
        "actors": [
            {
                "id": 1, "side": 0, "x": 8, "y": 8, "hp": 100, "hpMax": 100,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 20, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 35, "mdef": 25, "rdef": 10, "init": 75,
                "hasSh": false, "dMin": 35, "dMax": 45, "armM": 2.25, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 8, "y": 1, "hp": 60, "hpMax": 90,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 20, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 15, "rdef": 10, "init": 85,
                "hasSh": false, "dMin": 45, "dMax": 65, "mor": 0,
                "pAp": 5, "pMinR": 1, "pMaxR": 2, "idealR": 2, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87510).expect("endgame fleeing chase state");
    let corpse_ti = (0..st.map.n_tiles).find(|&i| st.map.pos_x[i] == 8 && st.map.pos_y[i] == 7).unwrap();
    st.corpse_tile[corpse_ti] = CORPSE_PRESENT | CORPSE_HIGH_WEP;
    assert!(
        is_unreachable_fleeing_foe(&st, 0, 1),
        "Fleeing human 7 hexes away at (8,1) next to north border must be unreachable for 9-AP chaser at (8,8)"
    );
    let cands = generate_candidates_rs(&st, 0, 24);
    assert!(
        !cands.iter().any(|c| c.kind == MOVE_OCCUPY_CORPSE_KIND),
        "Living human battle with 0 undead/Necromancers must NOT emit move_occupy_corpse (kind=56)"
    );
    assert!(
        !cands.iter().any(|c| c.kind == MOVE_ENGAGE_KIND),
        "Must NOT emit move_engage (kind=46) chasing an unreachable fleeing enemy"
    );
    assert!(
        cands.iter().any(|c| c.kind == HOLD_PASS_KIND),
        "Must emit HOLD_PASS_KIND when all remaining foes are unreachable fleeing enemies"
    );
    let start_tile = st.actors[0].tile;
    let rc = step_actor_regime(&mut st, 0, REGIME_DEFAULT);
    assert_eq!(rc, 0, "Base rollout must hold instead of marching after an unreachable fleeing enemy");
    assert_eq!(st.actors[0].tile, start_tile, "Actor must remain on start tile");
}

#[test]
fn test_g87_arbalester_ap_lossless_reload_self_rotation_and_anti_knight_shield() {
    // Subcase 1: Loaded Arbalester at 7 AP must NOT take Take Aim (would starve 4-AP Reload); at 9 AP with obstructed HVT, MUST propose Take Aim!
    let payload_ta = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10, 11], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 3, "y": 6, "hp": 75, "hpMax": 75,
                "bArm": 150, "bArmMax": 150, "hArm": 130, "hArmMax": 130,
                "fat": 20, "fatMax": 110, "ap": 7, "apMax": 9,
                "msk": 50, "rsk": 88, "mdef": 10, "rdef": 20, "init": 90,
                "hasSh": false, "isRng": true, "isXbow": true, "isLoaded": true, "ammo": 8,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMinR": 1, "pMaxR": 6, "idealR": 6, "turnDone": 0,
                "skSlots": [
                    ["actives.shoot_bolt", 3, 5, 1, 6, 0, 9],
                    ["actives.reload_bolt", 4, 15, 0, 0, 0, 136],
                    ["actives.rf_take_aim", 2, 20, 0, 0, 0, 136]
                ]
            },
            {
                "id": 2, "side": 0, "x": 5, "y": 6, "hp": 105, "hpMax": 105,
                "bArm": 260, "bArmMax": 260, "hArm": 250, "hArmMax": 250,
                "fat": 15, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 35, "mdef": 38, "rdef": 20, "init": 70,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 6, "y": 6, "hp": 115, "hpMax": 115,
                "bArm": 300, "bArmMax": 300, "hArm": 300, "hArmMax": 300,
                "fat": 15, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 88, "rsk": 35, "mdef": 40, "rdef": 20, "init": 76,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 50, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 11, "side": 1, "x": 7, "y": 6, "hp": 85, "hpMax": 85,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 82, "rsk": 35, "mdef": 15, "rdef": 10, "init": 82,
                "hasSh": false, "is2H": true, "dMin": 55, "dMax": 85, "mor": 3,
                "pAp": 5, "pMinR": 1, "pMaxR": 2, "idealR": 2, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st_ta, _) = parse_live_public_json(&payload_ta, 87511).expect("arbalester ta state");
    let cands_7ap = generate_candidates_rs(&st_ta, 0, 24);
    assert!(
        !cands_7ap.iter().any(|c| c.kind == 12),
        "Loaded Arbalester at 7 AP must NOT propose Take Aim (kind=12) because Shoot(3)+Reload(4)=7 AP fits cleanly"
    );
    st_ta.actors[0].ap = 9;
    let cands_9ap = generate_candidates_rs(&st_ta, 0, 24);
    assert!(
        cands_9ap.iter().any(|c| c.kind == 12),
        "Loaded Arbalester at 9 AP with obstructed target MUST propose AP-lossless Take Aim (kind=12)"
    );

    // Subcase 3: ranged_snipe_adjust heavily prefers unshielded Billman over 300/300 shielded Knight
    let (_, _, adj_knight) = ranged_snipe_adjust(&st_ta.actors[0], &st_ta.actors[2], false, true);
    let (_, _, adj_billman) = ranged_snipe_adjust(&st_ta.actors[0], &st_ta.actors[3], false, true);
    assert!(
        adj_billman - adj_knight >= 90.0,
        "Unshielded Billman ({adj_billman}) must outscore 300/300 shielded Knight ({adj_knight}) by >=90 points"
    );

    // Subcase 2: Arbalester caught in 1 ZoC with Rotation next to 0-ZoC Shieldman proposes self-escape Rotation (kind=14)
    let payload_rot = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 5, "y": 6, "hp": 75, "hpMax": 75,
                "bArm": 150, "bArmMax": 150, "hArm": 130, "hArmMax": 130,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 88, "mdef": 10, "rdef": 20, "init": 90,
                "hasSh": false, "isRng": true, "isXbow": true, "isLoaded": true, "ammo": 8,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMinR": 1, "pMaxR": 6, "idealR": 6, "turnDone": 0,
                "skSlots": [
                    ["actives.shoot_bolt", 3, 5, 1, 6, 0, 9],
                    ["actives.rotation", 4, 25, 1, 1, 0, 136]
                ]
            },
            {
                "id": 2, "side": 0, "x": 4, "y": 6, "hp": 115, "hpMax": 115,
                "bArm": 300, "bArmMax": 300, "hArm": 300, "hArmMax": 300,
                "fat": 15, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 88, "rsk": 35, "mdef": 40, "rdef": 20, "init": 76,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 50, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 6, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 35, "mdef": 20, "rdef": 10, "init": 75,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_rot, _) = parse_live_public_json(&payload_rot, 87512).expect("arbalester self-rot state");
    let cands_rot = generate_candidates_rs(&st_rot, 0, 24);
    assert!(
        cands_rot.iter().any(|c| c.kind == 14 && c.target_uid == 1),
        "Engaged Arbalester with Rotation adjacent to 0-ZoC Shieldman must propose self-escape Rotation (kind=14)"
    );
}

#[test]
fn test_g87_en_garde_free_turn_end_riposte_and_manual_suppress() {
    // Royal Knight with `hasEnG: true` + `actives.riposte` engaged by 2 enemies:
    // 1) `hasEnG` parses into `PERK2_EN_GARDE`;
    // 2) manual 4-AP/25-Fat `RIPOSTE_KIND (43)` is suppressed while >= 15 fatigue remains;
    // 3) `on_actor_turn_end` auto-activates free `EFF_RIPOSTE` (0 AP, 0 Fat) at turn end;
    // 4) when fatigue headroom < 15, En Garde does NOT auto-activate.
    let payload = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10, 11], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 6, "y": 6, "hp": 115, "hpMax": 115,
                "bArm": 300, "bArmMax": 300, "hArm": 300, "hArmMax": 300,
                "fat": 20, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 88, "rsk": 35, "mdef": 45, "rdef": 25, "init": 78,
                "hasSh": true, "shC": 32, "shM": 20, "shR": 20,
                "canRip": true, "hasEnG": true,
                "dMin": 50, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9],
                    ["actives.riposte", 4, 25, 0, 0, 0, 136]
                ]
            },
            {
                "id": 10, "side": 1, "x": 7, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 75,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 11, "side": 1, "x": 6, "y": 7, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 74,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87520).expect("en garde state");
    assert_ne!(
        st.actors[0].perks2 & PERK2_EN_GARDE,
        0,
        "hasEnG must parse into PERK2_EN_GARDE"
    );
    let cands = generate_candidates_rs(&st, 0, 24);
    assert!(
        !cands.iter().any(|c| c.kind == RIPOSTE_KIND),
        "En Garde sword user with >=15 fatigue headroom must NOT waste 4 AP/25 Fat on manual RIPOSTE_KIND"
    );

    let fat_before = st.actors[0].fat;
    st.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut st, 0);
    assert_ne!(
        st.actors[0].effects & EFF_RIPOSTE,
        0,
        "En Garde must auto-activate free EFF_RIPOSTE at on_actor_turn_end"
    );
    assert_eq!(st.actors[0].fat, fat_before, "Free En Garde Riposte must cost 0 fatigue");

    // Subcase: exhausted knight (< 15 fatigue headroom) does NOT trigger free En Garde Riposte
    let (mut st_ex, _) = parse_live_public_json(&payload, 87521).expect("en garde exhausted state");
    st_ex.actors[0].fat = 105; // 115 - 105 = 10 < 15
    st_ex.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut st_ex, 0);
    assert_eq!(
        st_ex.actors[0].effects & EFF_RIPOSTE,
        0,
        "En Garde must NOT activate when remaining fatigue < 15"
    );
}

#[test]
fn test_g87_sword_shield_skips_riposte_when_enemies_wont_attack() {
    // Subcase 1: Sword-and-shield Footman adjacent to 1 enemy who ALREADY finished turn & is slower next round -> skip Riposte
    let payload_done = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 6, "y": 6, "hp": 95, "hpMax": 95,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 76, "rsk": 30, "mdef": 42, "rdef": 20, "init": 92,
                "hasSh": true, "shC": 32, "shM": 18, "shR": 18, "canRip": true,
                "dMin": 45, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9],
                    ["actives.riposte", 4, 25, 0, 0, 0, 136]
                ]
            },
            {
                "id": 10, "side": 1, "x": 7, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 45, "fatMax": 110, "ap": 0, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 50,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1
            }
        ]
    })
    .to_string();
    let (st_done, _) = parse_live_public_json(&payload_done, 87522).expect("acted slower foe");
    let cands_done = generate_candidates_rs(&st_done, 0, 24);
    assert!(
        !cands_done.iter().any(|c| c.kind == RIPOSTE_KIND),
        "Must NOT cast Riposte when adjacent enemy already acted and acts AFTER us next round"
    );

    // Subcase 2: Unengaged Sword-and-shield facing a dist-2 Billhook (max_r=2) -> skip Riposte (polearms never trigger Riposte!)
    let payload_pole = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 6, "y": 6, "hp": 95, "hpMax": 95,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 76, "rsk": 30, "mdef": 42, "rdef": 20, "init": 75,
                "hasSh": true, "shC": 32, "shM": 18, "shR": 18, "canRip": true,
                "dMin": 45, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9],
                    ["actives.riposte", 4, 25, 0, 0, 0, 136]
                ]
            },
            {
                "id": 10, "side": 1, "x": 8, "y": 6, "hp": 85, "hpMax": 85,
                "bArm": 180, "bArmMax": 180, "hArm": 160, "hArmMax": 160,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 15, "rdef": 10, "init": 80,
                "hasSh": false, "is2H": true,
                "dMin": 55, "dMax": 85, "mor": 3, "pAp": 5, "pMinR": 1, "pMaxR": 2, "idealR": 2, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_pole, _) = parse_live_public_json(&payload_pole, 87523).expect("dist2 polearm");
    let cands_pole = generate_candidates_rs(&st_pole, 0, 24);
    assert!(
        !cands_pole.iter().any(|c| c.kind == RIPOSTE_KIND),
        "Must NOT cast Riposte against a dist-2 2-tile polearm that attacks from dist 2"
    );

    // Subcase 3: Adjacent enemy ALSO borders an unshielded low-MDef ally decoy -> high-MDef shield tank skips Riposte
    let payload_decoy = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 6, "y": 6, "hp": 95, "hpMax": 95,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 76, "rsk": 30, "mdef": 52, "rdef": 20, "init": 75,
                "hasSh": true, "shC": 32, "shM": 20, "shR": 20, "canRip": true,
                "dMin": 45, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9],
                    ["actives.riposte", 4, 25, 0, 0, 0, 136]
                ]
            },
            {
                "id": 2, "side": 0, "x": 7, "y": 7, "hp": 70, "hpMax": 90,
                "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 30, "mdef": 12, "rdef": 10, "init": 80,
                "hasSh": false, "is2H": true,
                "dMin": 70, "dMax": 95, "mor": 3, "pAp": 6, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 7, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 75,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_decoy, _) = parse_live_public_json(&payload_decoy, 87524).expect("decoy state");
    let cands_decoy = generate_candidates_rs(&st_decoy, 0, 24);
    assert!(
        !cands_decoy.iter().any(|c| c.kind == RIPOSTE_KIND),
        "High-MDef sword-and-shield tank must skip Riposte when the single adjacent enemy also borders an unshielded low-MDef decoy"
    );

    // Subcase 4: Sword-and-shield tank genuinely pinned by 2 unacted 1-tile melee enemies (no softer decoy) -> MUST offer RIPOSTE_KIND!
    let payload_ok = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 10, 11], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 6, "y": 6, "hp": 95, "hpMax": 95,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 76, "rsk": 30, "mdef": 50, "rdef": 20, "init": 75,
                "hasSh": true, "shC": 32, "shM": 20, "shR": 20, "canRip": true,
                "dMin": 45, "dMax": 50, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9],
                    ["actives.riposte", 4, 25, 0, 0, 0, 136]
                ]
            },
            {
                "id": 10, "side": 1, "x": 7, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 75,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 11, "side": 1, "x": 6, "y": 7, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180,
                "fat": 10, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 74,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 45, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_ok, _) = parse_live_public_json(&payload_ok, 87525).expect("genuine 2v1 riposte");
    let cands_ok = generate_candidates_rs(&st_ok, 0, 24);
    assert!(
        cands_ok.iter().any(|c| c.kind == RIPOSTE_KIND),
        "Sword-and-shield tank focused by 2 unacted 1-tile melee foes MUST still offer RIPOSTE_KIND"
    );
}

#[test]
fn test_g87_low_hit_sergeant_skips_attack_into_enemy_riposte_and_waits_or_holds() {
    // Reproduces bruised unshielded Noble Sergeant (1H Warhammer, hit < 58%) adjacent to shielded Sword-Mastery
    // Enemy Knight with active `effects.riposte` (`isRip: true`):
    // 1) Both primary (`hammer`, kind=53) and secondary (`crush_armor`, kind=10) against Riposting Knight are suppressed;
    // 2) Phase 1 (`wait_spent == 0`) offers `Wait (kind=1)`;
    // 3) Phase 2 (`wait_spent == 1`, in ZoC!) offers `HOLD_PASS_KIND (57)`;
    // 4) `step_actor_regime` waits in Phase 1 and cleanly ends turn in Phase 2 without taking Riposte damage!
    let payload = json!({
        "w": 16, "h": 16, "round": 7, "night": false, "oath": 0, "g82Living": true,
        "rootId": 1, "tq": [1, 2, 10], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 6, "y": 6, "hp": 45, "hpMax": 100,
                "bArm": 90, "bArmMax": 210, "hArm": 80, "hArmMax": 180,
                "fat": 30, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 78, "rsk": 30, "mdef": 14, "rdef": 10, "init": 72,
                "hasSh": false, "wepCat": 3,
                "dMin": 30, "dMax": 40, "armM": 2.25, "dirM": 0.50,
                "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.hammer", 4, 13, 1, 1, 0, 9],
                    ["actives.crush_armor", 4, 18, 1, 1, 0, 9]
                ]
            },
            {
                "id": 2, "side": 0, "x": 3, "y": 6, "hp": 75, "hpMax": 75,
                "bArm": 150, "bArmMax": 150, "hArm": 130, "hArmMax": 130,
                "fat": 15, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 88, "mdef": 10, "rdef": 20, "init": 65,
                "hasSh": false, "isRng": true, "isXbow": true, "isLoaded": true, "ammo": 6,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMinR": 1, "pMaxR": 6, "idealR": 6, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 7, "y": 6, "hp": 110, "hpMax": 115,
                "bArm": 260, "bArmMax": 300, "hArm": 260, "hArmMax": 300,
                "fat": 20, "fatMax": 115, "ap": 0, "apMax": 9,
                "msk": 90, "rsk": 35, "mdef": 48, "rdef": 25, "init": 76,
                "hasSh": true, "shC": 32, "shM": 20, "shR": 20,
                "isRip": true, "perks": ["perk.mastery.sword"],
                "dMin": 50, "dMax": 60, "armM": 0.85, "dirM": 0.25,
                "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 1
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87526).expect("sergeant vs riposte knight");
    let cands_p1 = generate_candidates_rs(&st, 0, 24);
    assert!(
        !cands_p1.iter().any(|c| (c.kind == ATTACK_PRIMARY_KIND || c.kind == 10) && c.target_uid == 2),
        "Low-hit bruised Sergeant must NOT propose primary or secondary melee attack into Riposting Knight"
    );
    assert!(
        cands_p1.iter().any(|c| c.kind == 1),
        "Phase-1 Sergeant blocked by enemy Riposte MUST propose Wait (kind=1)"
    );
    let mut st_p1_step = st.fast_clone(87527);
    let r_p1 = step_actor_regime(&mut st_p1_step, 0, REGIME_DEFAULT);
    assert_eq!(r_p1, 2, "Phase-1 step_actor_regime must Wait (2) rather than swinging into enemy Riposte");
    assert_eq!(st_p1_step.actors[0].hp, 45, "Sergeant must take zero Riposte counterattack damage in Phase 1");

    // Phase 2 (`wait_spent = 1`): must propose in-ZoC `HOLD_PASS_KIND (57)` and cleanly end turn without swinging!
    st.actors[0].wait_spent = 1;
    let cands_p2 = generate_candidates_rs(&st, 0, 24);
    assert!(
        cands_p2.iter().any(|c| c.kind == HOLD_PASS_KIND),
        "Phase-2 Sergeant in ZoC blocked by enemy Riposte MUST propose HOLD_PASS_KIND (57)"
    );
    let mut st_p2_step = st.fast_clone(87528);
    let r_p2 = step_actor_regime(&mut st_p2_step, 0, REGIME_DEFAULT);
    assert_eq!(r_p2, 0, "Phase-2 step_actor_regime must cleanly end turn (0) instead of feeding Riposte");
    assert_eq!(st_p2_step.actors[0].is_turn_done, 1, "Phase-2 Sergeant turn must be marked done");
    assert_eq!(st_p2_step.actors[0].hp, 45, "Sergeant must take zero Riposte counterattack damage in Phase 2");
}

#[test]
fn test_g87_pure_living_corpse_zero_self_res_and_zero_nn_denial_pollution() {
    let payload = json!({
        "w": 16, "h": 16, "round": 8, "night": false, "oath": 0, "g82Living": true,
        "rootId": 6, "tq": [6, 10], "tiles": [],
        "corpses": [[8, 7, 95, 210, 0, 0, 0, 120, 120, 200, 200, 0, 1]],
        "actors": [
            {
                "id": 6, "side": 0, "x": 8, "y": 8, "hp": 100, "hpMax": 100,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 20, "fatMax": 115, "ap": 7, "apMax": 9,
                "msk": 82, "rsk": 35, "mdef": 32, "rdef": 18, "init": 75,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 40, "dMax": 55, "armM": 1.15, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 0
            },
            {
                "id": 10, "side": 1, "x": 11, "y": 8, "hp": 90, "hpMax": 90,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 20, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 35, "mdef": 28, "rdef": 15, "init": 70,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 40, "dMax": 55, "armM": 1.0, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 87530).expect("pure living corpse scene");
    let corpse_ti = (0..st.map.n_tiles).find(|&i| st.map.pos_x[i] == 8 && st.map.pos_y[i] == 7).unwrap();
    assert_eq!(st.corpse_tile[corpse_ti] & CORPSE_SELF_RES, 0, "Ordinary dead human corpse must not set CORPSE_SELF_RES");
    assert!(!battle_has_corpse_mechanics(&st), "Pure living battle must disable corpse mechanics");

    let cands = generate_candidates_rs(&st, 0, 32);
    assert!(
        !cands.iter().any(|c| c.kind == MOVE_OCCUPY_CORPSE_KIND),
        "Pure living battle must NOT emit move_occupy_corpse (kind=56)"
    );

    // Even when standing directly on an ordinary human corpse, pure living battles must emit 0 corpse tokens and col51 == 0.0.
    let old_t = st.actors[0].tile;
    st.occ_actor[old_t as usize] = -1;
    st.actors[0].tile = corpse_ti as i16;
    st.occ_actor[corpse_ti] = 0;
    let cb_living = extract_compact_board(&st);
    let n_ent_l = cb_living.n_ent as usize;
    let mut n_corpse_toks = 0usize;
    for r in 0..n_ent_l {
        let row = &cb_living.ent[r * F_ENT..(r + 1) * F_ENT];
        if row[36] > 0.5 {
            n_corpse_toks += 1;
        }
        assert!(
            row[51].abs() < 1e-6,
            "Pure living battle must keep col51 == 0.0 on all tokens (got {} on row {})",
            row[51],
            r
        );
    }
    assert_eq!(n_corpse_toks, 0, "Pure living battle must omit inert corpse tokens");

    // Restore actor position and mark corpse as genuinely self-resurrecting: mechanics, candidate, and col51 MUST activate!
    st.occ_actor[corpse_ti] = -1;
    st.actors[0].tile = old_t;
    st.occ_actor[old_t as usize] = 0;
    st.corpse_tile[corpse_ti] |= CORPSE_SELF_RES;
    assert!(battle_has_corpse_mechanics(&st), "Self-resurrecting zombie corpse must activate corpse mechanics");
    let cands_sr = generate_candidates_rs(&st, 0, 32);
    assert!(
        cands_sr.iter().any(|c| c.kind == MOVE_OCCUPY_CORPSE_KIND && c.dest_tile == corpse_ti as i16),
        "Genuine CORPSE_SELF_RES zombie corpse MUST emit move_occupy_corpse (kind=56)"
    );
    let cb_sr = extract_compact_board(&st);
    let has_sr_tok = (0..cb_sr.n_ent as usize).any(|r| {
        let row = &cb_sr.ent[r * F_ENT..(r + 1) * F_ENT];
        row[36] > 0.5 && row[51] > 0.5
    });
    assert!(has_sr_tok, "Genuine CORPSE_SELF_RES battle must emit non-zero corpse denial token");
}

#[test]
fn test_g87_pikeman_1step_impale_zoc_pinned_fleeing_roadblock_no_wander() {
    // Reconstruct R6 Noble mirror: Pikeman on L1 hill (10,8) AP=9, ally Greatsword (11,6) pinning fleeing
    // enemy Footman (12,6) in ZoC, active enemy Royal Knight unreachable at (14,6), plus an UNPINNED fleeing
    // foe off to the southwest at (8,9) that must remain ignored.
    let payload_ap9 = json!({
        "w": 18, "h": 16, "round": 6, "night": false, "oath": 0, "g82Living": true,
        "rootId": 10, "tq": [10, 2, 20, 21, 22],
        "tiles": [[10, 8, 1, 0, 0, 0, 0]],
        "actors": [
            {
                "id": 10, "side": 0, "x": 10, "y": 8, "hp": 85, "hpMax": 85,
                "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140,
                "fat": 20, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 84, "rsk": 35, "mdef": 18, "rdef": 12, "init": 75,
                "hasSh": false, "is2H": true, "dMin": 60, "dMax": 80, "armM": 1.0, "dirM": 0.30,
                "mor": 3, "pAp": 5, "pMinR": 1, "pMaxR": 2, "idealR": 2, "turnDone": 0,
                "perks": ["perk.mastery.polearm"],
                "skSlots": [["actives.impale", 5, 11, 1, 2, 10, 9, 100, 100, 30]]
            },
            {
                "id": 2, "side": 0, "x": 11, "y": 6, "hp": 105, "hpMax": 105,
                "bArm": 230, "bArmMax": 260, "hArm": 220, "hArmMax": 240,
                "fat": 30, "fatMax": 115, "ap": 0, "apMax": 9,
                "msk": 86, "rsk": 35, "mdef": 28, "rdef": 15, "init": 72,
                "hasSh": false, "is2H": true, "dMin": 85, "dMax": 100, "mor": 3,
                "pAp": 6, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 1
            },
            {
                "id": 20, "side": 1, "x": 12, "y": 6, "hp": 42, "hpMax": 85,
                "bArm": 60, "bArmMax": 200, "hArm": 80, "hArmMax": 190,
                "fat": 45, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 22, "rdef": 15, "init": 68,
                "hasSh": true, "shC": 32, "shM": 15, "shR": 15,
                "dMin": 35, "dMax": 50, "mor": 0,
                "pAp": 4, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 0
            },
            {
                "id": 21, "side": 1, "x": 14, "y": 6, "hp": 110, "hpMax": 110,
                "bArm": 280, "bArmMax": 300, "hArm": 260, "hArmMax": 300,
                "fat": 25, "fatMax": 115, "ap": 0, "apMax": 9,
                "msk": 90, "rsk": 35, "mdef": 38, "rdef": 20, "init": 70,
                "hasSh": true, "shC": 32, "shM": 18, "shR": 18,
                "dMin": 50, "dMax": 60, "mor": 3,
                "pAp": 4, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 1
            },
            {
                "id": 22, "side": 1, "x": 8, "y": 9, "hp": 50, "hpMax": 85,
                "bArm": 80, "bArmMax": 150, "hArm": 80, "hArmMax": 150,
                "fat": 40, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 70, "rsk": 30, "mdef": 12, "rdef": 10, "init": 65,
                "hasSh": false, "dMin": 30, "dMax": 45, "mor": 0,
                "pAp": 4, "pMinR": 1, "pMaxR": 1, "idealR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_ap9, _) = parse_live_public_json(&payload_ap9, 87531).expect("R6 pikeman AP=9 scene");
    let cands_ap9 = generate_candidates_rs(&st_ap9, 0, 32);
    let has_sa_pinned = cands_ap9.iter().any(|c| {
        c.kind == STEP_AND_ATTACK_KIND
            && c.target_uid == 2
            && st_ap9.map.tile_dist(st_ap9.actors[0].tile, c.dest_tile) == 1
    });
    assert!(
        has_sa_pinned,
        "Pikeman at AP=9 with no reachable active foe MUST propose 1-step STEP_AND_ATTACK_KIND against ZoC-pinned fleeing roadblock (uid=2)"
    );
    let has_sa_unpinned = cands_ap9.iter().any(|c| c.kind == STEP_AND_ATTACK_KIND && c.target_uid == 4);
    assert!(
        !has_sa_unpinned,
        "Unpinned fleeing enemy (uid=4, zoc=0) must STILL be excluded from STEP_AND_ATTACK_KIND while active foe remains"
    );

    // Stage 2: Pikeman already stepped to (11,7) with AP=6 (distance 2 from ZoC-pinned fleeing uid=2).
    // Even if ATTACK_PRIMARY_KIND ties Plan A baseline under Paired-CRN, decide_plan_b_on_state MUST emit
    // explicit `override_active == true` + `ATTACK_PRIMARY_KIND` targeting uid=2!
    let mut st_ap6 = st_ap9.fast_clone(87532);
    let t_old = st_ap6.actors[0].tile;
    let t_step = (0..st_ap6.map.n_tiles).find(|&i| st_ap6.map.pos_x[i] == 11 && st_ap6.map.pos_y[i] == 7).unwrap();
    st_ap6.occ_actor[t_old as usize] = -1;
    st_ap6.actors[0].tile = t_step as i16;
    st_ap6.occ_actor[t_step] = 0;
    st_ap6.actors[0].ap = 6;
    st_ap6.actors[0].wait_spent = 1;
    // Move unpinned uid=4 far away so uid=2 is the sole standing target
    let t4_old = st_ap6.actors[4].tile;
    let t4_far = (0..st_ap6.map.n_tiles).find(|&i| st_ap6.map.pos_x[i] == 2 && st_ap6.map.pos_y[i] == 14).unwrap();
    st_ap6.occ_actor[t4_old as usize] = -1;
    st_ap6.actors[4].tile = t4_far as i16;
    st_ap6.occ_actor[t4_far] = 4;

    let cands_ap6 = generate_candidates_rs(&st_ap6, 0, 32);
    assert!(
        cands_ap6.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 2),
        "Pikeman at (11,7) AP=6 must propose ATTACK_PRIMARY_KIND targeting ZoC-pinned fleeing uid=2"
    );
    let mut cfg = crate::plan_b_eval::PlanBDecisionConfig::default();
    cfg.budget_ms = 300;
    cfg.max_sims = 384;
    cfg.n_beliefs = 4;
    cfg.ranker_ready = false;
    cfg.use_internal_nn_priors = false;
    cfg.enable_fast_screen = false;
    cfg.gate_mode = "eb".to_string();
    let dec = crate::plan_b_eval::decide_plan_b_on_state(&st_ap6, 0, &cfg);
    assert!(
        dec.override_active && dec.best_cand.kind == ATTACK_PRIMARY_KIND && dec.best_cand.target_uid == 2,
        "Paired-CRN Sim-to-Real tiebreak must explicitly emit ATTACK_PRIMARY_KIND on ZoC-pinned fleeing roadblock (got ov={} kind={} tgt={} gap={:.3} sims={} vis={:?} q={:?} diff={:?})",
        dec.override_active,
        dec.best_cand.kind,
        dec.best_cand.target_uid,
        dec.gap,
        dec.total_sims,
        dec.cand_visits,
        dec.cand_q,
        dec.combined
    );
}
