//! Gen 88 Round 5 audit remediation tests (`#65-#86`, `U1-U3`, Section 3 procgen, `A1-A6`).
//! Covers all 22 Round 5 skill/perk rules, live stat unbaking, enemy template AP/FatRec alignment,
//! low-AP / multi-secondary / targeted-Taunt candidate generation, and 32-dim search feature fidelity.

use crate::combat::*;
use crate::policy::*;
use crate::procgen::{test_make_enemy_unit, test_make_pale_ghost, test_make_pale_mentor};
use crate::search::{
    extract_public_cands_meta_from_public, extract_public_cands_meta_only,
    extract_public_graph_with_cands, F_CAND, F_ENT,
};
use crate::state::*;
use serde_json::json;

fn make_flat_state(seed: u64) -> FlatBattleState {
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
        "rootId": 1, "tq": [], "tiles": [],
        "actors": [{
            "id": 1, "side": 0, "x": 0, "y": 0, "hp": 100, "hpMax": 100,
            "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
            "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
            "msk": 60, "rsk": 40, "mdef": 0, "rdef": 0, "init": 100,
            "dMin": 20, "dMax": 20, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
        }]
    })
    .to_string();
    let (mut b, _) = parse_live_public_json(&payload, seed).expect("make_flat_state");
    b.n_actors = 0;
    b.occ_actor = [-1; MAX_TILES];
    b.tq_head = 0;
    b.tq_tail = 0;
    b
}

fn add_actor(b: &mut FlatBattleState, side: u8, x: i32, y: i32) -> usize {
    let uid = b.n_actors;
    let tile = (x * 16 + y) as i16;
    let mut a = FlatActor::default();
    a.uid = uid as u16;
    a.side = side;
    a.orig_side = side;
    a.tile = tile;
    a.flags = FL_ALIVE;
    a.ap = 9;
    a.ap_max = 9;
    a.hp = 100;
    a.hp_max = 100;
    a.fat = 0;
    a.fat_max = 140;
    a.fat_rec = 15;
    a.brav = 60;
    a.init = 100;
    a.msk = 80;
    a.rsk = 80;
    a.mdef = 10;
    a.rdef = 10;
    a.dmg_min = 40;
    a.dmg_max = 40;
    a.arm_mult = 1.0;
    a.dir_mult = 0.30;
    a.pri_ap = 4;
    a.pri_fat = 10;
    a.pri_min_r = 1;
    a.pri_max_r = 1;
    a.pri_is_wep = 1;
    a.ideal_range = 1;
    a.morale = MORALE_STEADY;
    a.skills = SK_PRIMARY_MELEE;
    a.r1_msk_unbaked = 80.0;
    a.r1_rsk_unbaked = 80.0;
    a.r1_mdef_unbaked = 10.0;
    a.r1_rdef_unbaked = 10.0;
    b.actors[uid] = a;
    b.occ_actor[tile as usize] = uid as i16;
    b.n_actors += 1;
    uid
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
            .expect("read bgp_autopilot_frontline.nut for client dispatch contract check");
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
fn test_r5_00_invariants_f_ent_f_cand_skill_slot_size() {
    assert_eq!(F_ENT, 68, "Gen 90 ONNX entity feature width must be 68");
    assert_eq!(F_CAND, 36, "Gen 90 ONNX candidate feature width must be 36");
    assert_eq!(
        std::mem::size_of::<SkillSlot>(),
        12,
        "SkillSlot binary size must remain 12 bytes"
    );
}

#[test]
fn test_r5_01_u1_u2_u3_live_unbaking_and_bloodlust_fatigue() {
    // U1: Poisoned unit with apMax=9 (and even legacy omitted apMax) + uPoisT=2 -> ap_max=11, dynamic_ap_max=9.
    for omit_ap_max in [false, true] {
        let mut actor = json!({
            "id": 1, "side": 0, "x": 4, "y": 4, "hp": 100, "hpMax": 100,
            "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
            "fat": 0, "fatMax": 120, "ap": 9, "uPoisT": 2,
            "msk": 70, "rsk": 40, "mdef": 10, "rdef": 10, "init": 100,
            "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
        });
        if !omit_ap_max {
            actor["apMax"] = json!(9);
        }
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 1, "tq": [1], "tiles": [], "actors": [actor]
        })
        .to_string();
        let (st, _) = parse_live_public_json(&payload, 501).expect("U1 parse");
        assert_eq!(st.actors[0].ap_max, 11, "U1 omit={omit_ap_max}: base ap_max must unbake 9+2=11");
        assert_eq!(st.actors[0].dynamic_ap_max(), 9, "U1 omit={omit_ap_max}: dynamic AP max must stay 9");
    }

    // U2: Corpse-poisoned non-undead with fatRec=15 (and omitted fatRec) + cPoisT=2 -> base 20, next recovery 15 (60 -> 45).
    for omit_fat_rec in [false, true] {
        let mut actor = json!({
            "id": 1, "side": 0, "x": 4, "y": 4, "hp": 100, "hpMax": 100,
            "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
            "fat": 60, "fatMax": 160, "ap": 9, "apMax": 9, "cPoisT": 2,
            "msk": 70, "rsk": 40, "mdef": 10, "rdef": 10, "init": 100,
            "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
        });
        if !omit_fat_rec {
            actor["fatRec"] = json!(15);
        }
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 1, "tq": [1], "tiles": [], "actors": [actor]
        })
        .to_string();
        let (mut st, _) = parse_live_public_json(&payload, 502).expect("U2 parse");
        assert_eq!(st.actors[0].fat_rec, 20, "U2 omit={omit_fat_rec}: base fat_rec must unbake 15+5=20");
        on_actor_turn_start(&mut st, 0);
        assert_eq!(st.actors[0].fat, 45, "U2 omit={omit_fat_rec}: next turn recovery must be 15 (60->45)");
    }

    // U3: Bloodlust stacks must NOT double-multiply fatRec (20 w/ 2 stacks -> 26 / 23 / 20; 15 w/ 2 stacks -> 19 / 17 / 15).
    for (base_rec, cur_rec, bld_st, expected_recs, pass_base) in [
        (20, 26, 2, [26, 23, 20], true),
        (20, 26, 2, [26, 23, 20], false),
        (15, 19, 2, [19, 17, 15], true),
        (15, 19, 2, [19, 17, 15], false),
    ] {
        let mut actor = json!({
            "id": 1, "side": 0, "x": 4, "y": 4, "hp": 100, "hpMax": 100,
            "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
            "fat": 100, "fatMax": 180, "ap": 9, "apMax": 9,
            "fatRec": cur_rec, "bldSt": bld_st,
            "msk": 70, "rsk": 40, "mdef": 10, "rdef": 10, "init": 100,
            "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
        });
        if pass_base {
            actor["baseFatRec"] = json!(base_rec);
        }
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 1, "tq": [1], "tiles": [], "actors": [actor]
        })
        .to_string();
        let (mut st, _) = parse_live_public_json(&payload, 503).expect("U3 parse");
        assert_eq!(st.actors[0].fat_rec, base_rec, "U3 base_rec mismatch (pass_base={pass_base})");
        for (turn_i, &exp_rec) in expected_recs.iter().enumerate() {
            st.actors[0].fat = 100;
            on_actor_turn_start(&mut st, 0);
            assert_eq!(
                100 - st.actors[0].fat,
                exp_rec,
                "U3 turn {turn_i} (base={base_rec}, pass_base={pass_base}) recovery mismatch"
            );
        }
    }
}

#[test]
fn test_r5_02_audit65_bestial_vigor() {
    let mut b = make_flat_state(504);
    let u0 = add_actor(&mut b, 0, 5, 5);
    let _e0 = add_actor(&mut b, 1, 6, 5);
    b.actors[u0].ap = 1;
    b.actors[u0].fat = 80;
    b.actors[u0].tac_abil_mask |= TAC_RF_BESTIAL_VIGOR;
    b.actors[u0].push_skill_slot(SkillSlot {
        ssid: SSID_RF_BESTIAL_VIGOR,
        ap_cost: 0,
        fat_cost: 0,
        min_r: 0,
        max_r: 0,
        hit_bonus: 0,
        dmg_mult_pct: 100,
        arm_mult_pct: 0,
        flags: SSLOT_FL_USABLE,
        dir_mult_pct: 0,
        sec_flags: 0,
    });

    let cands = generate_candidates_rs(&b, u0, 32);
    let bv = cands
        .iter()
        .find(|c| c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_BESTIAL_VIGOR)
        .copied()
        .expect("#65 Bestial Vigor must be emitted even at 1 AP");

    assert_eq!(execute_candidate_rs(&mut b, u0, &bv, 0), 1);
    assert_eq!(b.actors[u0].ap, 4, "1 AP + 3 AP = 4 AP");
    assert_eq!(b.actors[u0].fat, 40, "80 Fat halved to 40");
    assert_eq!(b.actors[u0].dynamic_ap_max(), 12, "Turn AP max boosted by +3");
    assert_eq!(b.actors[u0].bestial_vigor_spent, 1);
    assert_ne!(b.actors[u0].effects2 & EFF2_BESTIAL_VIGOR, 0);

    b.actors[u0].is_turn_done = 1;
    on_actor_turn_end(&mut b, u0);
    assert_eq!(b.actors[u0].effects2 & EFF2_BESTIAL_VIGOR, 0, "Turn-end clears temporary AP bonus");
    assert_eq!(b.actors[u0].dynamic_ap_max(), 9);
    assert_eq!(b.actors[u0].bestial_vigor_spent, 1, "Spent flag persists for battle");
    assert!(!execute_tactical_buff_targeted_rs(&mut b, u0, BUFF_SUB_BESTIAL_VIGOR, -1));
}

#[test]
fn test_r5_03_audit66_sanguine_curse() {
    let mut b = make_flat_state(505);
    let caster = add_actor(&mut b, 1, 5, 5);
    let v1 = add_actor(&mut b, 0, 8, 5);
    let v2 = add_actor(&mut b, 0, 9, 5);
    b.actors[caster].hp = 95;
    b.actors[caster].hp_max = 100;
    b.actors[caster].tac_abil_mask |= TAC_RF_SANGUINE_CURSE;
    b.actors[v1].fat_max = 100;
    b.actors[v1].fat = 30;
    b.actors[v1].fat_rec = 15;

    assert!(execute_rf_sanguine_curse_rs(&mut b, caster, v1));
    assert_eq!(b.actors[caster].ap, 6, "3 AP cost");
    assert_eq!(b.actors[caster].sanguine_victim_uid, v1 as i16);
    assert_eq!(b.actors[v1].sanguine_caster_uid, caster as i16);
    assert_eq!(b.actors[v1].fat_max, 80, "StaminaMult *= 0.80");
    assert_eq!(b.actors[v1].sanguine_turns, 2);
    // Single-victim lock rejects casting on v2 while v1 is cursed.
    assert!(!execute_rf_sanguine_curse_rs(&mut b, caster, v2));

    // Victim turn start recovers 15 - 3 = 12 fatigue.
    on_actor_turn_start(&mut b, v1);
    assert_eq!(b.actors[v1].fat, 18, "Fatigue recovery reduced 15 -> 12 (30 -> 18)");

    // Victim turn end: 10 direct HP drain + 10 caster heal capped at hp_max (95 -> 100).
    b.actors[v1].is_turn_done = 1;
    on_actor_turn_end(&mut b, v1);
    assert_eq!(b.actors[v1].hp, 90);
    assert_eq!(b.actors[caster].hp, 100, "Caster heal capped at hp_max");
    assert_eq!(b.actors[v1].sanguine_turns, 1);

    // Caster early death immediately clears victim curse & restores fat_max!
    b.actors[caster].hp = 0;
    on_actor_killed(&mut b, Some(v1), caster, false);
    assert_eq!(b.actors[v1].effects2 & EFF2_SANGUINE_CURSE, 0);
    assert_eq!(b.actors[v1].sanguine_turns, 0);
    assert_eq!(b.actors[v1].fat_max, 100, "fat_max restored on caster death");
}

#[test]
fn test_r5_04_audit67_rf_wail() {
    let mut b = make_flat_state(506);
    let caster = add_actor(&mut b, 1, 5, 5);
    let near_foe = add_actor(&mut b, 0, 6, 5); // d=1 -> penalty -30
    let far_foe = add_actor(&mut b, 0, 11, 5); // d=6 -> penalty -5
    b.actors[caster].tac_abil_mask |= TAC_RF_WAIL;
    b.actors[near_foe].brav = 35;
    b.actors[far_foe].brav = 95;

    let mut near_dropped = 0;
    let mut far_dropped = 0;
    for seed in 1..=30u64 {
        let mut s = b.fast_clone(seed);
        assert!(execute_rf_wail_rs(&mut s, caster, near_foe));
        assert_eq!(s.actors[caster].ap, 3, "6 AP cost");
        if s.actors[near_foe].pale.malaise {
            near_dropped += 1;
            assert!(s.actors[near_foe].morale < MORALE_STEADY);
        }
        if s.actors[far_foe].pale.malaise {
            far_dropped += 1;
        }
    }
    assert!(near_dropped > 15, "Adjacent low-bravery foe should frequently drop morale & gain malaise (got {near_dropped})");
    assert!(near_dropped > far_dropped, "Distance scaling -30 vs -5 must hit adjacent foe harder");
}

#[test]
fn test_r5_05_audit68_schrat_small_root() {
    let mut b = make_flat_state(507);
    let sapling = add_actor(&mut b, 1, 5, 5);
    let _other_foe = add_actor(&mut b, 1, 9, 5);
    let victim = add_actor(&mut b, 0, 6, 5);
    b.actors[sapling].tac_abil_mask |= TAC_SCHRAT_SMALL_ROOT;
    b.push_tq(sapling as u16);
    b.push_tq(victim as u16);

    let sap_tile = b.actors[sapling].tile;
    assert!(execute_schrat_small_root_rs(&mut b, sapling, victim));
    assert!(!b.actors[sapling].alive(), "Sapling sacrifices itself");
    assert_eq!(b.occ_actor[sap_tile as usize], -1, "Sapling tile freed");
    assert!(b.actors[victim].is_rooted(), "Victim is rooted");

    // Victim generates & can execute break_free.
    let cands = generate_candidates_rs(&b, victim, 32);
    assert!(cands.iter().any(|c| c.kind == BREAK_FREE_KIND));
    b.actors[victim].msk = 150;
    b.actors[victim].r1_msk_unbaked = 150.0;
    assert!(execute_break_free_rs(&mut b, victim));
    // Dead sapling cannot start a turn and is skipped when advancing the turn queue.
    assert!(!on_actor_turn_start(&mut b, sapling));
    let mut next_alive = None;
    while let Some(u) = b.pop_tq() {
        if b.actors[u as usize].alive() {
            next_alive = Some(u);
            break;
        }
    }
    assert_eq!(next_alive, Some(victim as u16), "Dead sapling must not be activated from turn queue");
}

#[test]
fn test_r5_06_audit69_grave_chill_bomb() {
    let mut b = make_flat_state(508);
    let up_tile = (6 * 16 + 5) as usize;
    std::sync::Arc::make_mut(&mut b.map).levels[up_tile] = 1;

    let thrower = add_actor(&mut b, 0, 5, 5);
    let up_foe = add_actor(&mut b, 1, 6, 5);
    let flat_foe = add_actor(&mut b, 1, 7, 5);
    let adj_foe = add_actor(&mut b, 1, 8, 5);
    b.actors[thrower].bomb_mask |= BOMB_GRAVE_CHILL;

    let up_foe_t = b.actors[up_foe].tile;
    let flat_foe_t = b.actors[flat_foe].tile;

    // Uphill throw is strictly forbidden.
    assert!(!execute_throw_bomb_rs(&mut b, thrower, up_foe_t, BOMB_SUB_GRAVE_CHILL));

    // Flat throw consumes bomb, grants Double Grip (1.25x), applies 2-turn Grave Chill.
    let pre_mult = b.actors[thrower].melee_mult;
    let mut splash_hits = 0;
    for seed in 1..=30u64 {
        let mut s = b.fast_clone(seed);
        assert!(execute_throw_bomb_rs(&mut s, thrower, flat_foe_t, BOMB_SUB_GRAVE_CHILL));
        assert_eq!(s.actors[thrower].bomb_mask & BOMB_GRAVE_CHILL, 0);
        assert!((s.actors[thrower].melee_mult - pre_mult * 1.25).abs() < 1e-4);
        assert_eq!(s.actors[flat_foe].grave_chill_turns, 2);
        if s.actors[adj_foe].grave_chill_turns > 0 {
            splash_hits += 1;
        }
    }
    assert!(splash_hits > 0 && splash_hits < 30, "33% neighbor splash expected (got {splash_hits}/30)");

    // Verify 2 -> 1 -> 0 turn decay & stat/AP multipliers (`0.70 / +2`, `0.85 / +1`, `1.00 / +0`).
    assert!(execute_throw_bomb_rs(&mut b, thrower, flat_foe_t, BOMB_SUB_GRAVE_CHILL));
    assert!((b.actors[flat_foe].grave_chill_mult() - 0.70).abs() < 1e-4);
    assert_eq!(b.actors[flat_foe].step_ap_fat(0, 0).0, 4);
    on_actor_turn_start(&mut b, flat_foe);
    assert_eq!(b.actors[flat_foe].grave_chill_turns, 1);
    assert!((b.actors[flat_foe].grave_chill_mult() - 0.85).abs() < 1e-4);
    assert_eq!(b.actors[flat_foe].step_ap_fat(0, 0).0, 3);
    on_actor_turn_start(&mut b, flat_foe);
    assert_eq!(b.actors[flat_foe].grave_chill_turns, 0);
    assert_eq!(b.actors[flat_foe].effects2 & EFF2_GRAVE_CHILL, 0);
    assert!((b.actors[flat_foe].grave_chill_mult() - 1.00).abs() < 1e-4);
    assert_eq!(b.actors[flat_foe].step_ap_fat(0, 0).0, 2);
}

#[test]
fn test_r5_07_audit70_vampire_bite() {
    let mut b = make_flat_state(509);
    let vamp = add_actor(&mut b, 1, 5, 5);
    let tgt = add_actor(&mut b, 0, 6, 5);
    b.actors[vamp].tac_abil_mask |= TAC_VAMPIRE_BITE;
    b.actors[vamp].dmg_min = 60;
    b.actors[vamp].dmg_max = 80;
    b.actors[vamp].pri_is_wep = 1;
    b.actors[tgt].body_arm = 100;
    b.actors[tgt].body_arm_max = 100;

    // Armed & not disarmed: Vampire Bite is unusable.
    assert!(!execute_vampire_bite_rs(&mut b, vamp, tgt));

    // Disarmed: Vampire Bite IS usable and uses 20..35 dmg, 0.5x arm, +35 head, +15 MSk.
    b.actors[vamp].disarm_turns = 1;
    let vp = AttackProfile::vampire_bite_of(&b.actors[vamp]);
    assert!(vp.is_vampire_bite);
    assert_eq!((vp.ap_cost, vp.fat_cost, vp.hit_bonus), (4, 10, 15));
    let hc_bite = calc_hitchance(&b, vamp, tgt, &vp);
    let mut base_p = AttackProfile::primary_of(&b.actors[vamp]);
    base_p.hit_bonus = 0;
    let hc_base = calc_hitchance(&b, vamp, tgt, &base_p);
    assert_eq!(hc_bite, (hc_base + 15).clamp(5, 95));
    assert!(execute_vampire_bite_rs(&mut b, vamp, tgt));
    assert_eq!(b.actors[vamp].ap, 5);
    assert_eq!(b.actors[vamp].fat, 10);
}

#[test]
fn test_r5_08_audit71_rupture_vs_gash() {
    let mut b = make_flat_state(510);
    let atk = add_actor(&mut b, 0, 5, 5);
    let tgt = add_actor(&mut b, 1, 6, 5);
    b.actors[atk].msk = 95;
    b.actors[atk].r1_msk_unbaked = 95.0;
    b.actors[atk].dmg_min = 40;
    b.actors[atk].dmg_max = 40;
    b.actors[tgt].mdef = 20;
    b.actors[tgt].r1_mdef_unbaked = 20.0;
    b.actors[tgt].body_arm = 0;
    b.actors[tgt].head_arm = 0;

    b.actors[atk].push_skill_slot(SkillSlot {
        ssid: SSID_RUPTURE,
        ap_cost: 5,
        fat_cost: 12,
        min_r: 1,
        max_r: 2,
        hit_bonus: 5,
        dmg_mult_pct: 100,
        arm_mult_pct: 100,
        flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
        dir_mult_pct: 25,
        sec_flags: 0,
    });
    let rp = AttackProfile::secondary_slot_of(&b.actors[atk], 0).expect("rupture profile");
    assert!(rp.is_rupture);
    // At d=1 without Polearm Mastery: +5 - 15 = -10 net -> 95 - 20 - 10 = 65%.
    assert_eq!(calc_hitchance(&b, atk, tgt, &rp), 65);
    b.actors[atk].perks |= PERK_MAST_POLEARM;
    assert_eq!(calc_hitchance(&b, atk, tgt, &rp), 80);

    // Hit applies exactly 1 bleed stack (NOT Gash's 3 stacks).
    b.actors[atk].msk = 150;
    b.actors[atk].r1_msk_unbaked = 150.0;
    assert!(execute_attack(&mut b, atk, tgt, &rp));
    assert_eq!(b.actors[tgt].bleed_stacks, 1, "Rupture must inflict 1 bleed stack, not Gash's 3");
}

#[test]
fn test_r5_09_audit72_dynamic_duo() {
    let mut b = make_flat_state(511);
    let a0 = add_actor(&mut b, 0, 5, 5);
    let a1 = add_actor(&mut b, 0, 6, 5);
    let a2 = add_actor(&mut b, 0, 5, 7);
    let foe = add_actor(&mut b, 1, 6, 6);
    b.actors[a0].tac_abil_mask |= TAC_DYNAMIC_DUO_SELECT;
    b.push_tq(a2 as u16);
    b.push_tq(foe as u16);
    b.push_tq(a1 as u16);

    // 0 AP Select Partner binds a0 <-> a1.
    assert!(execute_dynamic_duo_select_rs(&mut b, a0, a1));
    assert_eq!(b.actors[a0].ap, 9);
    assert_eq!(b.actors[a0].duo_partner_uid, a1 as i16);
    assert_eq!(b.actors[a1].duo_partner_uid, a0 as i16);
    assert_ne!(b.actors[a0].tac_abil_mask & TAC_DYNAMIC_DUO_SHUFFLE, 0);

    // Non-partner rejected; valid partner swaps & moves a1 to TQ front; 2nd use same turn blocked.
    assert!(!execute_dynamic_duo_shuffle_rs(&mut b, a0, a2));
    let (t0, t1) = (b.actors[a0].tile, b.actors[a1].tile);
    assert!(execute_dynamic_duo_shuffle_rs(&mut b, a0, a1));
    assert_eq!((b.actors[a0].tile, b.actors[a1].tile), (t1, t0));
    assert_eq!(b.turn_queue[b.tq_head], a1 as u16, "Partner moved to TQ front");
    assert!(!execute_dynamic_duo_shuffle_rs(&mut b, a0, a1), "1/turn limit");

    // Lone pair (+10 MSk / +10 MDef) active when 3rd ally is NOT adjacent, disabled when 3rd ally steps adjacent!
    b.actors[a0].duo_atk_mask |= 1u64 << foe;
    b.actors[a0].duo_def_mask |= 1u64 << foe;
    assert!(b.is_dynamic_duo_enabled(a0).is_some());
    let p_a0 = AttackProfile::primary_of(&b.actors[a0]);
    let hc_on = calc_hitchance(&b, a0, foe, &p_a0);
    // Move a2 adjacent to a0 on the side away from foe (6,6) so surround bonus on foe stays unchanged!
    let adj_t = b.map.neighbors[b.actors[a0].tile as usize]
        .iter()
        .copied()
        .find(|&nt| nt >= 0 && b.occ_actor[nt as usize] < 0 && b.map.tile_dist(nt, b.actors[foe].tile) > 1)
        .unwrap();
    let old_a2 = b.actors[a2].tile;
    b.occ_actor[old_a2 as usize] = -1;
    b.actors[a2].tile = adj_t;
    b.occ_actor[adj_t as usize] = a2 as i16;
    assert!(b.is_dynamic_duo_enabled(a0).is_none());
    let hc_off = calc_hitchance(&b, a0, foe, &p_a0);
    assert_eq!(hc_on - hc_off, 10, "Dynamic Duo +10 MSk requires lone pair");
}

#[test]
fn test_r5_10_audit73_combo() {
    let mut b = make_flat_state(512);
    let atk = add_actor(&mut b, 0, 5, 5);
    let tgt = add_actor(&mut b, 1, 6, 5);
    b.actors[atk].perks2 |= PERK2_COMBO;
    b.actors[atk].ap = 9;
    b.actors[atk].pri_ap = 4;
    b.actors[tgt].hp = 300;
    b.actors[tgt].hp_max = 300;

    // 9 AP -> 1st 4 AP slash leaves 5 AP & arms combo -> 2nd slash costs 3 AP -> 2 AP remaining!
    let p1 = AttackProfile::primary_of(&b.actors[atk]);
    assert_eq!(p1.ap_cost, 4);
    assert!(execute_attack(&mut b, atk, tgt, &p1));
    assert_eq!(b.actors[atk].ap, 5);
    assert_eq!(b.actors[atk].combo_active, 1);

    let p2 = AttackProfile::primary_of(&b.actors[atk]);
    assert_eq!(p2.ap_cost, 3, "Combo discounts >3 AP attack by 1");
    assert!(execute_attack(&mut b, atk, tgt, &p2));
    assert_eq!(b.actors[atk].ap, 2, "9 -> 5 -> 2 AP");
    assert_eq!(b.actors[atk].combo_active, 0, "Combo consumed on follow-up skill");

    // 3 AP boundary is NOT discounted to 2 AP; wait clears combo_active.
    b.actors[atk].combo_active = 1;
    b.actors[atk].pri_ap = 3;
    assert_eq!(AttackProfile::primary_of(&b.actors[atk]).ap_cost, 3);
    wait_actor_turn(&mut b, atk);
    assert_eq!(b.actors[atk].combo_active, 0);
}

#[test]
fn test_r5_11_audit74_double_strike() {
    let mut b = make_flat_state(513);
    let atk = add_actor(&mut b, 0, 5, 5);
    let tgt = add_actor(&mut b, 1, 6, 5);
    b.actors[atk].perks2 |= PERK2_DOUBLE_STRIKE;
    b.actors[atk].msk = 150;
    b.actors[atk].r1_msk_unbaked = 150.0;
    b.actors[tgt].hp = 300;
    b.actors[tgt].hp_max = 300;

    let p = AttackProfile::primary_of(&b.actors[atk]);
    let (ehp_base, _) = expected_damage_against(&b, atk, tgt, &p);
    assert!(execute_attack(&mut b, atk, tgt, &p));
    assert_eq!(b.actors[atk].double_strike_active, 1);
    let (ehp_ds, _) = expected_damage_against(&b, atk, tgt, &p);
    assert!((ehp_ds / ehp_base - 1.20).abs() < 0.03, "Double Strike must give 1.20x melee damage");

    // Moving clears Double Strike.
    let dest = (4 * 16 + 5) as i16;
    assert!(move_actor(&mut b, atk, dest, 2, 4, 1));
    assert_eq!(b.actors[atk].double_strike_active, 0);

    // Miss clears Double Strike.
    b.actors[atk].tile = (5 * 16 + 5) as i16;
    b.actors[atk].double_strike_active = 1;
    b.actors[atk].msk = 1;
    b.actors[atk].r1_msk_unbaked = 1.0;
    b.actors[tgt].mdef = 150;
    b.actors[tgt].r1_mdef_unbaked = 150.0;
    b.actors[atk].ap = 9;
    let mut missed = false;
    for seed in 1..=20u64 {
        let mut s = b.fast_clone(seed);
        let hp_before = s.actors[tgt].hp;
        execute_attack(&mut s, atk, tgt, &p);
        if s.actors[tgt].hp == hp_before {
            assert_eq!(s.actors[atk].double_strike_active, 0, "Miss must clear Double Strike");
            missed = true;
            break;
        }
    }
    assert!(missed);
}

#[test]
fn test_r5_12_audit75_hip_shooter() {
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
        "rootId": 1, "tq": [1, 2], "tiles": [],
        "actors": [
            {
                "id": 1, "side": 0, "x": 3, "y": 5, "hp": 100, "hpMax": 100,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 90, "mdef": 10, "rdef": 10, "init": 100,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 3, "pFat": 10, "pMinR": 2, "pMaxR": 7,
                "isRng": true, "isBow": true, "ammo": 10, "turnDone": 0,
                "hasHip": true, "hipCnt": 0,
                "perks": ["perk.rf_hip_shooter"],
                "skSlots": [["actives.quick_shot", 3, 10, 2, 7, 0, 0, 100, 100, 11]]
            },
            {
                "id": 2, "side": 1, "x": 7, "y": 5, "hp": 300, "hpMax": 300,
                "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 10, "rdef": 5, "init": 80,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, _) = parse_live_public_json(&payload, 514).expect("Hip Shooter parse");
    let p1 = AttackProfile::primary_of(&st.actors[0]);
    assert_eq!((p1.ap_cost, p1.fat_cost), (3, 10), "Live 3 AP slot must NOT double-discount to 2 AP");
    assert!(execute_attack(&mut st, 0, 1, &p1));
    assert_eq!((st.actors[0].ap, st.actors[0].fat, st.actors[0].hip_shooter_cnt), (6, 10, 1));

    let p2 = AttackProfile::primary_of(&st.actors[0]);
    assert_eq!((p2.ap_cost, p2.fat_cost), (3, 11), "2nd quick_shot costs 10 * 1.10 = 11 Fat");
    assert!(execute_attack(&mut st, 0, 1, &p2));
    assert_eq!((st.actors[0].ap, st.actors[0].fat), (3, 21), "Cumulative fatigue = 21");

    st.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut st, 0);
    assert_eq!(st.actors[0].hip_shooter_cnt, 0);
}

#[test]
fn test_r5_13_audit76_iron_sights_and_shellshocked() {
    let mut b = make_flat_state(515);
    let gunner = add_actor(&mut b, 0, 3, 5);
    let living = add_actor(&mut b, 1, 6, 5);
    let undead = add_actor(&mut b, 1, 6, 6);
    b.actors[gunner].perks2 |= PERK2_IRON_SIGHTS;
    b.actors[gunner].flags |= FL_IS_RANGED | FL_IS_LOADED;
    b.actors[gunner].flags2 |= FL2_HAS_FIREARM;
    b.actors[gunner].ammo = 10;
    b.actors[gunner].pri_min_r = 1;
    b.actors[gunner].pri_max_r = 5;
    b.actors[gunner].rsk = 150;
    b.actors[gunner].r1_rsk_unbaked = 150.0;
    b.actors[gunner].head_chance = 75; // +25 from Iron Sights = 100% head hit!
    b.actors[gunner].dmg_min = 15;
    b.actors[gunner].dmg_max = 15;
    b.actors[living].hp = 200;
    b.actors[living].hp_max = 200;
    b.actors[undead].hp = 200;
    b.actors[undead].hp_max = 200;
    b.actors[undead].morale = MORALE_IGNORE;

    let p = AttackProfile::primary_of(&b.actors[gunner]);
    assert!(execute_attack(&mut b, gunner, living, &p));
    assert_eq!(b.actors[living].shellshocked_turns, 3, "Firearm head hit applies 3-turn Shellshocked");
    assert!((b.actors[living].shellshocked_mult() - 0.85).abs() < 1e-4);

    // MORALE_IGNORE target is immune to Shellshocked.
    b.actors[gunner].ap = 9;
    b.actors[gunner].flags |= FL_IS_LOADED;
    assert!(execute_attack(&mut b, gunner, undead, &p));
    assert_eq!(b.actors[undead].shellshocked_turns, 0);

    // Crossbow does NOT apply Shellshocked (only +25 head chance).
    b.actors[living].shellshocked_turns = 0;
    b.actors[living].effects2 &= !EFF2_SHELLSHOCKED;
    b.actors[gunner].flags2 &= !FL2_HAS_FIREARM;
    b.actors[gunner].flags |= FL_IS_XBOW | FL_IS_LOADED;
    b.actors[gunner].ap = 9;
    let px = AttackProfile::primary_of(&b.actors[gunner]);
    assert!(execute_attack(&mut b, gunner, living, &px));
    assert_eq!(b.actors[living].shellshocked_turns, 0, "Crossbow must not apply Shellshocked");
}

#[test]
fn test_r5_14_audit77_opportunist() {
    let mut b = make_flat_state(516);
    let thrower = add_actor(&mut b, 0, 5, 5);
    let foe = add_actor(&mut b, 1, 7, 5);
    b.actors[thrower].perks2 |= PERK2_OPPORTUNIST;
    b.actors[thrower].opp_attacks_rem = 2;
    b.actors[thrower].opp_turns_rem = 2;
    b.actors[thrower].flags |= FL_IS_RANGED | FL_IS_THROW;
    b.actors[thrower].ammo = 3;
    b.actors[thrower].ammo_max = 5;
    b.actors[thrower].pri_ap = 4;
    b.actors[thrower].pri_fat = 10;
    b.actors[thrower].pri_min_r = 2;
    b.actors[thrower].pri_max_r = 4;
    b.actors[foe].hp = 300;
    b.actors[foe].hp_max = 300;

    // First 2 throws in R1-2 halve AP: 4 -> 2 AP.
    let p1 = AttackProfile::primary_of(&b.actors[thrower]);
    assert_eq!(p1.ap_cost, 2);
    assert!(execute_attack(&mut b, thrower, foe, &p1));
    let p2 = AttackProfile::primary_of(&b.actors[thrower]);
    assert_eq!(p2.ap_cost, 2);
    assert!(execute_attack(&mut b, thrower, foe, &p2));
    // 3rd throw returns to full 4 AP.
    let p3 = AttackProfile::primary_of(&b.actors[thrower]);
    assert_eq!(p3.ap_cost, 4);

    // Place an unused enemy corpse at (5, 4) -> stepping onto it refills +1 ammo & primes 0 AP / 0.5x Fat!
    let corpse_t = (5 * 16 + 4) as i16;
    b.corpse_tile[corpse_t as usize] = CORPSE_PRESENT | CORPSE_SIDE1;
    let ammo_pre = b.actors[thrower].ammo;
    b.actors[thrower].ap = 2; // after 2-AP step, 0 AP remains!
    assert!(move_actor(&mut b, thrower, corpse_t, 2, 4, 1));
    assert_eq!(b.actors[thrower].ap, 0);
    assert_eq!(b.actors[thrower].ammo, ammo_pre + 1);
    assert_eq!(b.actors[thrower].opp_primed, 1);
    assert_ne!(b.corpse_tile[corpse_t as usize] & CORPSE_OPPORTUNIST_USED, 0);

    // Primed throw is 0 AP / 5 Fat and works even at 0 AP!
    let p_primed = AttackProfile::primary_of(&b.actors[thrower]);
    assert_eq!((p_primed.ap_cost, p_primed.fat_cost), (0, 5));
    let cands = generate_candidates_rs(&b, thrower, 32);
    assert!(cands.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == foe as i16));
    assert!(execute_attack(&mut b, thrower, foe, &p_primed));
    assert_eq!(b.actors[thrower].opp_primed, 0);
}

#[test]
fn test_r5_15_audit78_flail_spinner() {
    let mut b = make_flat_state(517);
    let atk = add_actor(&mut b, 0, 5, 5);
    let tgt = add_actor(&mut b, 1, 6, 5);
    b.actors[atk].perks2 |= PERK2_FLAIL_SPINNER;
    b.actors[atk].flags2 |= FL2_HAS_FLAIL_WEP;
    b.actors[atk].msk = 55;
    b.actors[atk].r1_msk_unbaked = 55.0;
    b.actors[tgt].mdef = 45;
    b.actors[tgt].r1_mdef_unbaked = 45.0; // 10% hit chance so initial misses are common
    b.actors[tgt].hp = 400;
    b.actors[tgt].hp_max = 400;
    b.actors[atk].dmg_min = 40;
    b.actors[atk].dmg_max = 40;

    let p = AttackProfile::primary_of(&b.actors[atk]);
    let mut half_dmg_hits = 0;
    for seed in 1..=120u64 {
        let mut s = b.fast_clone(seed);
        execute_attack(&mut s, atk, tgt, &p);
        let lost = 400 - s.actors[tgt].hp;
        // Exact 0.50x follow-up hit after an initial miss deals ~20 HP (strictly < 30).
        if lost > 0 && lost <= 28 {
            half_dmg_hits += 1;
        }
    }
    assert!(half_dmg_hits > 0, "Flail Spinner must trigger 50% free 0.5x follow-up even on initial miss");
}

#[test]
fn test_r5_16_audit79_dent_armor() {
    let mut b = make_flat_state(518);
    let atk = add_actor(&mut b, 0, 5, 5);
    let tgt = add_actor(&mut b, 1, 6, 5);
    b.actors[atk].perks2 |= PERK2_DENT_ARMOR;
    b.actors[atk].flags2 |= FL2_HAS_MACE_WEP;
    b.actors[atk].msk = 150;
    b.actors[atk].r1_msk_unbaked = 150.0;
    b.actors[atk].head_chance = 0; // force body hits
    b.actors[atk].dmg_min = 20;
    b.actors[atk].dmg_max = 20;
    b.actors[tgt].hp = 300;
    b.actors[tgt].hp_max = 300;

    // Boundary max_arm == 210: NEVER triggers Dent Armor.
    b.actors[tgt].body_arm_max = 210;
    b.actors[tgt].body_arm = 210;
    let p = AttackProfile::primary_of(&b.actors[atk]);
    for seed in 1..=25u64 {
        let mut s = b.fast_clone(seed);
        execute_attack(&mut s, atk, tgt, &p);
        assert_eq!(s.actors[tgt].effects & EFF_DENTED_ARMOR, 0, "max_arm == 210 must not trigger Dent Armor");
    }

    // max_arm == 211 even with stripped current armor == 40: triggers (~66%).
    b.actors[tgt].body_arm_max = 211;
    b.actors[tgt].body_arm = 40;
    let mut procs = 0;
    for seed in 1..=30u64 {
        let mut s = b.fast_clone(seed);
        execute_attack(&mut s, atk, tgt, &p);
        if (s.actors[tgt].effects & EFF_DENTED_ARMOR) != 0 {
            procs += 1;
        }
    }
    assert!(procs >= 10, "max_arm == 211 should trigger Dent Armor ~66% (got {procs}/30)");
}

#[test]
fn test_r5_17_audit80_81_bear_down_and_bone_breaker() {
    let mut b = make_flat_state(519);
    let atk = add_actor(&mut b, 0, 5, 5);
    let clean_foe = add_actor(&mut b, 1, 6, 5);
    let net_foe = add_actor(&mut b, 1, 5, 6);
    b.actors[atk].perks2 |= PERK2_BEAR_DOWN | PERK2_BONE_BREAKER;
    b.actors[atk].flags2 |= FL2_HAS_MACE_WEP;
    b.actors[atk].flags |= FL_IS_2H;
    b.actors[atk].msk = 150;
    b.actors[atk].r1_msk_unbaked = 150.0;
    b.actors[atk].dmg_min = 10;
    b.actors[atk].dmg_max = 10;
    b.actors[clean_foe].hp = 100;
    b.actors[clean_foe].hp_max = 100;
    b.actors[net_foe].hp = 100;
    b.actors[net_foe].hp_max = 100;
    b.actors[net_foe].effects |= EFF_NET;
    b.actors[net_foe].body_arm = 0;
    b.actors[net_foe].head_arm = 0;

    let p = AttackProfile::primary_of(&b.actors[atk]);
    // 2H Bone Breaker forces injury on netted foe (low 10 dmg would normally fail 25% HP threshold),
    // while clean foe gets 0 injuries at 10 dmg!
    assert!(execute_attack(&mut b, atk, clean_foe, &p));
    assert_eq!(b.actors[clean_foe].injury_count, 0);
    b.actors[atk].ap = 9;
    assert!(execute_attack(&mut b, atk, net_foe, &p));
    assert_eq!(b.actors[net_foe].injury_count, 1, "2H Bone Breaker forces injury check on netted foe");
    assert_ne!(b.actors[atk].bone_breaker_turn_mask & (1u64 << net_foe), 0, "Once per target per turn");
}

#[test]
fn test_r5_18_audit82_83_84_85_86_perks() {
    // #82 Battle Fervor
    {
        let mut b = make_flat_state(520);
        let u = add_actor(&mut b, 0, 5, 5);
        b.actors[u].perks2 |= PERK2_BATTLE_FERVOR;
        b.actors[u].morale = MORALE_CONFIDENT;
        b.actors[u].brav = 120;
        on_actor_turn_start(&mut b, u);
        assert_eq!(b.actors[u].battle_fervor_stacks, 1);
        assert!((b.actors[u].battle_fervor_mult() - 1.05).abs() < 1e-4);
        // No attack during turn -> loses 1 stack on turn end.
        b.actors[u].is_turn_done = 1;
        on_actor_turn_end(&mut b, u);
        assert_eq!(b.actors[u].battle_fervor_stacks, 0);
        // Losing Confident clears stacks immediately.
        b.actors[u].battle_fervor_stacks = 3;
        b.actors[u].brav = 10;
        for _ in 0..10 {
            check_morale_dir(&mut b, u, -1, -80);
            if b.actors[u].morale != MORALE_CONFIDENT {
                break;
            }
        }
        assert_ne!(b.actors[u].morale, MORALE_CONFIDENT);
        assert_eq!(b.actors[u].battle_fervor_stacks, 0);
    }

    // #83 Calculated Strikes
    {
        let mut b = make_flat_state(521);
        let atk = add_actor(&mut b, 0, 5, 5);
        let tgt = add_actor(&mut b, 1, 6, 5);
        b.actors[atk].perks2 |= PERK2_CALCULATED_STRIKES;
        assert!((b.actors[atk].effective_initiative() - 80.0).abs() < 1.0, "0.80x initiative");
        let p = AttackProfile::primary_of(&b.actors[atk]);
        let (ehp_pre, _) = expected_damage_against(&b, atk, tgt, &p);
        // Target starts turn & waits -> turn_started == 1 -> Calculated Strikes NO LONGER applies!
        on_actor_turn_start(&mut b, tgt);
        wait_actor_turn(&mut b, tgt);
        let (ehp_waited, _) = expected_damage_against(&b, atk, tgt, &p);
        assert!((ehp_pre / ehp_waited - 1.20).abs() < 0.03, "Calculated Strikes 1.20x before target first activation only");
    }

    // #84 Death Dealer
    {
        let mut b = make_flat_state(522);
        let atk = add_actor(&mut b, 0, 5, 5);
        let tgt = add_actor(&mut b, 1, 6, 5);
        b.actors[atk].perks2 |= PERK2_DEATH_DEALER;
        let p_single = AttackProfile::primary_of(&b.actors[atk]);
        let mut p_aoe = p_single;
        p_aoe.is_aoe = true;
        assert_eq!(calc_hitchance(&b, atk, tgt, &p_aoe) - calc_hitchance(&b, atk, tgt, &p_single), 10);
        let (ehp_s, _) = expected_damage_against(&b, atk, tgt, &p_single);
        let (ehp_a, _) = expected_damage_against(&b, atk, tgt, &p_aoe);
        assert!((ehp_a / ehp_s - 1.10).abs() < 0.03);
    }

    // #85 Between the Ribs (+10% * surr_cnt on raw_reg & raw_dir, NOT raw_arm; 0 vs Underdog)
    {
        let mut b = make_flat_state(523);
        let atk = add_actor(&mut b, 0, 5, 5);
        let _al1 = add_actor(&mut b, 0, 7, 5);
        let _al2 = add_actor(&mut b, 0, 6, 4);
        let tgt = add_actor(&mut b, 1, 6, 5); // 3 adjacent allies -> surr_cnt = 2 (+20%)
        b.actors[tgt].body_arm = 100;
        b.actors[tgt].body_arm_max = 100;
        b.actors[tgt].head_arm = 100;
        b.actors[tgt].head_arm_max = 100;
        let p = AttackProfile::primary_of(&b.actors[atk]);
        let (ehp0, earm0) = expected_damage_against(&b, atk, tgt, &p);
        b.actors[atk].perks2 |= PERK2_BETWEEN_THE_RIBS;
        // Non-dagger / non-piercing attack must NOT receive Between the Ribs bonus.
        let (ehp_non_pierce, _) = expected_damage_against(&b, atk, tgt, &p);
        assert!((ehp_non_pierce - ehp0).abs() < 1e-4, "Non-dagger/non-piercing attack must not trigger Between the Ribs");
        b.actors[atk].flags2 |= FL2_HAS_DAGGER_WEP;
        b.actors[atk].pri_is_pierce = 1;
        let (ehp1, earm1) = expected_damage_against(&b, atk, tgt, &p);
        assert!(ehp1 > ehp0 * 1.20, "Between the Ribs boosts raw_dir by +20% above fixed armor mitigation (ehp0={ehp0}, ehp1={ehp1})");
        assert!((earm1 - earm0).abs() < 0.05, "Between the Ribs must NOT boost armor damage");
        b.actors[tgt].perks |= PERK_UNDERDOG;
        let (ehp_ud, _) = expected_damage_against(&b, atk, tgt, &p);
        assert!((ehp_ud - ehp0).abs() < 0.05, "Underdog zeroes surround count");
        // On 0 armor, exact +20% HP damage ratio holds directly.
        b.actors[tgt].perks &= !PERK_UNDERDOG;
        b.actors[tgt].body_arm = 0;
        b.actors[tgt].head_arm = 0;
        b.actors[atk].perks2 &= !PERK2_BETWEEN_THE_RIBS;
        let (ehp_u0, _) = expected_damage_against(&b, atk, tgt, &p);
        b.actors[atk].perks2 |= PERK2_BETWEEN_THE_RIBS;
        let (ehp_u1, _) = expected_damage_against(&b, atk, tgt, &p);
        assert!((ehp_u1 / ehp_u0 - 1.20).abs() < 0.03, "Between the Ribs +20% exact on unarmored target");
    }

    // #86 Bully (+10% per morale tier below Steady)
    {
        let mut b = make_flat_state(524);
        let atk = add_actor(&mut b, 0, 5, 5);
        let tgt = add_actor(&mut b, 1, 6, 5);
        b.actors[atk].perks2 |= PERK2_BULLY;
        let p = AttackProfile::primary_of(&b.actors[atk]);
        b.actors[tgt].morale = MORALE_STEADY;
        let (ehp_st, _) = expected_damage_against(&b, atk, tgt, &p);
        b.actors[tgt].morale = MORALE_BREAKING; // 2 tiers below Steady -> 1.20x
        let (ehp_br, _) = expected_damage_against(&b, atk, tgt, &p);
        assert!((ehp_br / ehp_st - 1.20).abs() < 0.03);
    }
}

#[test]
fn test_r5_19_procgen_enemy_attributes_section3() {
    let mut rng = FastRng::new(525);
    let zombie = test_make_enemy_unit(1, 1, 1, 0, 1, false, &mut rng, false);
    assert_eq!(zombie.ap_max, 6);
    let fallen = test_make_enemy_unit(2, 1, 1, 1, 1, false, &mut rng, false);
    assert_eq!(fallen.ap_max, 7);
    let unhold = test_make_enemy_unit(3, 1, 4, 0, 1, false, &mut rng, false);
    assert_eq!((unhold.fat_rec, unhold.fat_max), (30, 400));
    let wolf = test_make_enemy_unit(4, 1, 5, 0, 1, false, &mut rng, false);
    assert_eq!((wolf.ap_max, wolf.fat_rec), (12, 20));
    let spider = test_make_enemy_unit(5, 1, 5, 1, 1, false, &mut rng, false);
    assert_eq!((spider.ap_max, spider.fat_rec), (11, 20));
    let hyena = test_make_enemy_unit(6, 1, 6, 0, 1, false, &mut rng, false);
    assert_eq!((hyena.ap_max, hyena.fat_rec), (14, 20));
    let gob_skirm = test_make_enemy_unit(7, 1, 7, 0, 1, false, &mut rng, false);
    assert_eq!((gob_skirm.ap_max, gob_skirm.fat_rec), (9, 20));
    let orc_y = test_make_enemy_unit(8, 1, 10, 0, 1, false, &mut rng, false);
    assert_eq!((orc_y.ap_max, orc_y.fat_rec), (9, 25));
    let orc_w = test_make_enemy_unit(9, 1, 10, 1, 1, false, &mut rng, false);
    assert_eq!((orc_w.ap_max, orc_w.fat_rec), (8, 30));

    let mut seen_bers = false;
    let mut seen_wl = false;
    for s in 1..=30u64 {
        let mut r2 = FastRng::new(s);
        let o2 = test_make_enemy_unit(10, 1, 10, 2, 2, false, &mut r2, false);
        if (o2.flags2 & FL2_HAS_WARCRY) != 0 {
            assert_eq!((o2.ap_max, o2.fat_rec), (8, 30));
            seen_wl = true;
        } else {
            assert_eq!((o2.ap_max, o2.fat_rec), (9, 35));
            seen_bers = true;
        }
    }
    assert!(seen_bers && seen_wl);
}

#[test]
fn test_r5_20_a2_a3_a5_a6_candidates_and_search_features() {
    // A2: 0 AP & 1 AP candidates must NOT be dropped by early return.
    {
        let mut b = make_flat_state(526);
        let u0 = add_actor(&mut b, 0, 5, 5);
        let _al = add_actor(&mut b, 0, 4, 5);
        let _foe = add_actor(&mut b, 1, 6, 5);
        b.actors[u0].skills |= SK_THROW_NET | SK_ADRENALINE;
        b.actors[u0].tac_abil_mask |= TAC_BGP_SEAL_VANGUARD | TAC_RF_BESTIAL_VIGOR;
        b.actors[u0].push_skill_slot(SkillSlot {
            ssid: SSID_THROW_NET,
            ap_cost: 0,
            fat_cost: 25,
            min_r: 1,
            max_r: 2,
            hit_bonus: 0,
            dmg_mult_pct: 100,
            arm_mult_pct: 0,
            flags: SSLOT_FL_USABLE,
            dir_mult_pct: 0,
            sec_flags: 0,
        });
        b.actors[u0].push_skill_slot(SkillSlot {
            ssid: SSID_BGP_SEAL_VANGUARD,
            ap_cost: 0,
            fat_cost: 0,
            min_r: 1,
            max_r: 6,
            hit_bonus: 0,
            dmg_mult_pct: 100,
            arm_mult_pct: 0,
            flags: SSLOT_FL_USABLE,
            dir_mult_pct: 0,
            sec_flags: 0,
        });
        b.actors[u0].push_skill_slot(SkillSlot {
            ssid: SSID_ADRENALINE,
            ap_cost: 1,
            fat_cost: 20,
            min_r: 0,
            max_r: 0,
            hit_bonus: 0,
            dmg_mult_pct: 100,
            arm_mult_pct: 0,
            flags: SSLOT_FL_USABLE,
            dir_mult_pct: 0,
            sec_flags: 0,
        });
        b.actors[u0].ap = 0;
        let c0 = generate_candidates_rs(&b, u0, 32);
        assert!(c0.iter().any(|c| c.kind == OFFICER_CMD_KIND && c.dest_tile == OFF_SUB_BGP_SEAL_VANGUARD));
        assert!(c0.iter().any(|c| c.kind == 6));
        assert!(c0.iter().any(|c| c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_BESTIAL_VIGOR));
        b.actors[u0].ap = 1;
        let c1 = generate_candidates_rs(&b, u0, 32);
        assert!(c1.iter().any(|c| c.kind == 4), "1 AP Adrenaline must be emitted");
    }

    // A3: 6 adjacent foes -> 6 primary targets + multiple distinct secondary slots + softened deathblow gate.
    {
        let mut b = make_flat_state(527);
        let u0 = add_actor(&mut b, 0, 5, 5);
        for d in 0..6 {
            let nb = b.map.neighbors[b.actors[u0].tile as usize][d];
            let fx = (nb / 16) as i32;
            let fy = (nb % 16) as i32;
            add_actor(&mut b, 1, fx, fy);
        }
        b.actors[u0].push_skill_slot(SkillSlot {
            ssid: SSID_SECONDARY_ATTACK,
            ap_cost: 4,
            fat_cost: 12,
            min_r: 1,
            max_r: 1,
            hit_bonus: 0,
            dmg_mult_pct: 100,
            arm_mult_pct: 100,
            flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
            dir_mult_pct: 25,
            sec_flags: SEC_FL_DEATHBLOW as u8,
        });
        b.actors[u0].push_skill_slot(SkillSlot {
            ssid: SSID_SECONDARY_ATTACK,
            ap_cost: 4,
            fat_cost: 15,
            min_r: 1,
            max_r: 1,
            hit_bonus: 0,
            dmg_mult_pct: 100,
            arm_mult_pct: 100,
            flags: SSLOT_FL_ATK | SSLOT_FL_USABLE,
            dir_mult_pct: 25,
            sec_flags: SEC_FL_BLEED_GASH as u8,
        });
        let cands = generate_candidates_rs(&b, u0, 64);
        let n_pri = cands.iter().filter(|c| c.kind == ATTACK_PRIMARY_KIND).count();
        assert_eq!(n_pri, 6, "All 6 adjacent enemies should be retained for primary attack");
        let has_slot0 = cands.iter().any(|c| c.kind == 10 && c.dest_tile == 0);
        let has_slot1 = cands.iter().any(|c| c.kind == 10 && c.dest_tile == 1);
        assert!(has_slot0 && has_slot1, "Both distinct secondary attack slots (deathblow + gash) must be emitted");
    }

    // A5: Targeted Taunt emits distinct enemy targets & strips adjacent floor(0.20 * Brav) MDef/RDef.
    {
        let mut b = make_flat_state(528);
        let tank = add_actor(&mut b, 0, 5, 5);
        let f1 = add_actor(&mut b, 1, 6, 5);
        let f2 = add_actor(&mut b, 1, 7, 5);
        b.actors[tank].flags |= FL_HAS_SHIELD;
        b.actors[tank].sh_cond = 32;
        b.actors[tank].brav = 75; // floor(0.20 * 75) = 15
        b.actors[tank].tac_abil_mask |= TAC_TAUNT;
        b.actors[f1].mdef = 30;
        b.actors[f1].r1_mdef_unbaked = 30.0;
        let cands = generate_candidates_rs(&b, tank, 32);
        let taunts: Vec<i16> = cands
            .iter()
            .filter(|c| c.kind == TACTICAL_BUFF_KIND && c.dest_tile == BUFF_SUB_TAUNT)
            .map(|c| c.target_uid)
            .collect();
        assert!(taunts.contains(&(f1 as i16)) && taunts.contains(&(f2 as i16)));
        assert!(execute_tactical_buff_targeted_rs(&mut b, tank, BUFF_SUB_TAUNT, f1 as i16));
        assert_ne!(b.actors[f1].effects2 & EFF2_TAUNTED, 0);
        assert_eq!(b.actors[f1].taunt_def_pen, 15);
        assert_eq!(b.actors[f1].effective_mdef(0), 15);
    }

    // A6: Candidate features do not misread subtype dest/target, separate kinds >= 57, and use per-candidate profile.
    {
        let mut b = make_flat_state(529);
        std::sync::Arc::make_mut(&mut b.map).levels[BUFF_SUB_TAUNT as usize] = 3; // bogus high-ground at map tile index 4!
        let u0 = add_actor(&mut b, 0, 5, 5);
        let f1 = add_actor(&mut b, 1, 6, 5);
        b.actors[u0].skills |= SK_PUNCTURE;
        b.actors[f1].body_arm = 300;
        b.actors[f1].body_arm_max = 300;
        let custom = vec![
            CandidateAction { kind: ATTACK_PRIMARY_KIND, slot_idx: -1, dest_tile: b.actors[u0].tile, target_uid: f1 as i16, prio_q: 90 },
            CandidateAction { kind: PUNCTURE_KIND, slot_idx: -1, dest_tile: b.actors[u0].tile, target_uid: f1 as i16, prio_q: 90 },
            CandidateAction { kind: TACTICAL_BUFF_KIND, slot_idx: -1, dest_tile: BUFF_SUB_TAUNT, target_uid: f1 as i16, prio_q: 90 },
            CandidateAction { kind: HOLD_STEADY_KIND, slot_idx: -1, dest_tile: b.actors[u0].tile, target_uid: -1, prio_q: 90 },
            CandidateAction { kind: RELOAD_KIND, slot_idx: -1, dest_tile: b.actors[u0].tile, target_uid: -1, prio_q: 90 },
            CandidateAction { kind: THROW_BOMB_KIND, slot_idx: -1, dest_tile: b.actors[f1].tile, target_uid: BOMB_SUB_GRAVE_CHILL, prio_q: 90 },
        ];
        let g = extract_public_graph_with_cands(&b, u0, Some(&custom), false);
        let pub_s = b.clone_public_belief(0, false);
        let (_, meta_f, nv) = extract_public_cands_meta_from_public(&pub_s, u0, Some(&custom), false);
        assert_eq!(nv, custom.len());
        assert_eq!(g.cand_feats, meta_f, "Full graph and fast meta cand_feats must be bit-for-bit identical");
        // Puncture [18] hit chance must be strictly lower (-15%) than primary [18], and [19] HP damage strictly higher!
        assert!(g.cand_feats[F_CAND + 18] < g.cand_feats[18]);
        assert!(g.cand_feats[F_CAND + 19] > g.cand_feats[19]);
        // Subtype dest_tile=4 (BUFF_SUB_TAUNT) must NOT read bogus level=3 at map tile 4 -> [20] == 0.0!
        assert_eq!(g.cand_feats[2 * F_CAND + 20], 0.0);
        // Kinds 60 (HOLD_STEADY) vs 58 (RELOAD) must have distinct feature vectors!
        assert_ne!(
            &g.cand_feats[3 * F_CAND..4 * F_CAND],
            &g.cand_feats[4 * F_CAND..5 * F_CAND]
        );
        // Bomb target_uid=5 (subtype) must NOT read actor 5 (doesn't exist); reads occupant f1 at dest_tile!
        assert_eq!(g.cand_feats[5 * F_CAND + 13], 1.0);
        assert_eq!(g.cand_feats[5 * F_CAND + 18], 1.0);
    }
}

#[test]
fn test_r5_21_frontline_dispatch_contract_and_6_new_actions() {
    // 1. Static client dispatch contract: all 6 Round 5 action kinds MUST be permitted by the
    //    outer `cmd.TargetExtID >= 0` gate AND handled in the inner dispatch switch.
    let perks_root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../rules/perks");
    let frontline_src = read_frontline_family(&perks_root);
    let gate_start = frontline_src
        .find("else if (cmd.TargetExtID >= 0")
        .expect("outer TargetExtID dispatch gate must exist");
    let gate_end = frontline_src[gate_start..]
        .find("local isAllyCmd =")
        .expect("isAllyCmd block must follow outer gate")
        + gate_start;
    let outer_gate = &frontline_src[gate_start..gate_end];
    for kind_name in [
        "dynamic_duo_shuffle",
        "dynamic_duo_select",
        "rf_sanguine_curse",
        "rf_wail",
        "schrat_small_root",
        "vampire_bite",
    ] {
        let needle = format!("ck == \"{kind_name}\"");
        assert!(
            outer_gate.contains(&needle),
            "Outer TargetExtID gate in bgp_autopilot_frontline.nut missing `{needle}`"
        );
        assert!(
            frontline_src[gate_end..].contains(&needle),
            "Inner dispatch branch in bgp_autopilot_frontline.nut missing `{needle}`"
        );
    }
    // Every non-base wire action kind emitted by Rust must appear in frontline client.
    for k in 1..=91u8 {
        let nm = atomic_kind_name(k);
        if nm == "base" {
            continue;
        }
        assert!(
            frontline_src.contains(&format!("\"{nm}\"")),
            "Client frontline script missing handler for wire kind {k} (`{nm}`)"
        );
    }

    // 2. End-to-end JSON -> parse_live_public_json_with_skill_maps -> generate_candidates_rs -> resolve_selected_skill_id
    //    for all 6 action kinds, asserting exact (action_kind, skill_id, target_ext_id).
    let ext_ids_of = |v: &serde_json::Value| -> Vec<i64> {
        v["actors"]
            .as_array()
            .unwrap()
            .iter()
            .map(|a| a["id"].as_i64().unwrap())
            .collect()
    };

    // (a) dynamic_duo_select (same-faction ally 102 eligible; different-faction summon/animal 103 excluded!)
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 101, "tq": [101, 102, 103, 201], "tiles": [],
            "actors": [
                {
                    "id": 101, "side": 0, "fac": 1, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 40,
                    "mdef": 15, "rdef": 10, "init": 100, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0, "hasDuo": true,
                    "skSlots": [["actives.rf_dynamic_duo_select_partner", 0, 0, 1, 99, 0, 8, 100, 0, 0, 0]]
                },
                {
                    "id": 102, "side": 0, "fac": 1, "x": 4, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 40,
                    "mdef": 15, "rdef": 10, "init": 95, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0
                },
                {
                    "id": 103, "side": 0, "fac": 2, "x": 5, "y": 4, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 40,
                    "mdef": 15, "rdef": 10, "init": 95, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0
                },
                {
                    "id": 201, "side": 1, "fac": 3, "x": 7, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 70, "rsk": 40,
                    "mdef": 10, "rdef": 10, "init": 80, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0
                }
            ]
        });
        let exts = ext_ids_of(&payload);
        let (st, ruid, maps) = parse_live_public_json_with_skill_maps(&payload.to_string(), 601).unwrap();
        let cands = generate_candidates_rs(&st, ruid, 32);
        let sel_cands: Vec<&CandidateAction> = cands.iter().filter(|c| c.kind == DYNAMIC_DUO_SELECT_KIND).collect();
        assert_eq!(sel_cands.len(), 1, "Only same-faction ally 102 should be selectable");
        let c = sel_cands[0];
        assert_eq!(atomic_kind_name(c.kind), "dynamic_duo_select");
        assert_eq!(maps[ruid].resolve_selected_skill_id(&st.actors[ruid], c), "actives.rf_dynamic_duo_select_partner");
        assert_eq!(exts[c.target_uid as usize], 102);
    }

    // (b) dynamic_duo_shuffle
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 101, "tq": [101, 102, 201], "tiles": [],
            "actors": [
                {
                    "id": 101, "side": 0, "fac": 1, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 40,
                    "mdef": 15, "rdef": 10, "init": 100, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0, "hasDuo": true, "duoPid": 102,
                    "skSlots": [["actives.rf_dynamic_duo_shuffle", 3, 6, 1, 1, 0, 8, 100, 0, 0, 0]]
                },
                {
                    "id": 102, "side": 0, "fac": 1, "x": 4, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 40,
                    "mdef": 15, "rdef": 10, "init": 95, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0, "hasDuo": true, "duoPid": 101
                },
                {
                    "id": 201, "side": 1, "fac": 3, "x": 6, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 70, "rsk": 40,
                    "mdef": 10, "rdef": 10, "init": 80, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0
                }
            ]
        });
        let exts = ext_ids_of(&payload);
        let (st, ruid, maps) = parse_live_public_json_with_skill_maps(&payload.to_string(), 602).unwrap();
        let cands = generate_candidates_rs(&st, ruid, 32);
        let c = cands.iter().find(|c| c.kind == DYNAMIC_DUO_SHUFFLE_KIND).expect("shuffle candidate");
        assert_eq!(atomic_kind_name(c.kind), "dynamic_duo_shuffle");
        assert_eq!(maps[ruid].resolve_selected_skill_id(&st.actors[ruid], c), "actives.rf_dynamic_duo_shuffle");
        assert_eq!(exts[c.target_uid as usize], 102);
    }

    // (c) rf_sanguine_curse, rf_wail, schrat_small_root, vampire_bite
    for (sid, ap, fat, rmin, rmax, want_kind, want_wire) in [
        ("actives.rf_sanguine_curse", 3, 0, 1, 7, RF_SANGUINE_CURSE_KIND, "rf_sanguine_curse"),
        ("actives.rf_wail", 6, 0, 1, 6, RF_WAIL_KIND, "rf_wail"),
        ("actives.rf_schrat_small_root", 6, 25, 1, 1, MON_SCHRAT_SMALL_ROOT_KIND, "schrat_small_root"),
        ("actives.rf_vampire_bite", 4, 10, 1, 1, VAMPIRE_BITE_KIND, "vampire_bite"),
    ] {
        let mut root_actor = json!({
            "id": 101, "side": 0, "fac": 1, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
            "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
            "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 85, "rsk": 40,
            "mdef": 15, "rdef": 10, "init": 100, "dMin": 20, "dMax": 35, "mor": 3,
            "pAp": 4, "pMaxR": 1, "turnDone": 0,
            "skSlots": [[sid, ap, fat, rmin, rmax, 0, 9, 100, 0, 0, 1]]
        });
        if want_kind == VAMPIRE_BITE_KIND {
            root_actor["isDis"] = json!(true);
        }
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 101, "tq": [101, 201], "tiles": [],
            "actors": [
                root_actor,
                {
                    "id": 201, "side": 1, "fac": 3, "x": 6, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 50, "bArmMax": 50, "hArm": 50, "hArmMax": 50,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 70, "rsk": 40,
                    "mdef": 10, "rdef": 10, "init": 80, "dMin": 30, "dMax": 40, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0
                }
            ]
        });
        let exts = ext_ids_of(&payload);
        let (st, ruid, maps) = parse_live_public_json_with_skill_maps(&payload.to_string(), 603).unwrap();
        let cands = generate_candidates_rs(&st, ruid, 32);
        let c = cands
            .iter()
            .find(|c| c.kind == want_kind)
            .unwrap_or_else(|| panic!("expected candidate kind {want_kind} (`{want_wire}`)"));
        assert_eq!(atomic_kind_name(c.kind), want_wire);
        assert_eq!(maps[ruid].resolve_selected_skill_id(&st.actors[ruid], c), sid);
        assert_eq!(exts[c.target_uid as usize], 201);
    }
}

#[test]
fn test_r5_22_u1_poison_ap_max_three_way_regression() {
    // Capture the 9c3048d regression ({apMax:9, baseApMax:9, uPoisT:2}) AND compare against
    // true unbaked base ({apMax:9, baseApMax:11, uPoisT:2}) and omitted base ({apMax:9, uPoisT:2}).
    // All three paths MUST yield base ap_max == 11 and dynamic_ap_max() == 9 (never 7!).
    let cases: [(&str, Option<i64>); 3] = [
        ("legacy_buggy_base9_eq_live9", Some(9)),
        ("true_unbaked_base11", Some(11)),
        ("omitted_base_fixed_client", None),
    ];
    for (label, base_opt) in cases {
        let mut actor = json!({
            "id": 101, "side": 0, "x": 4, "y": 4, "hp": 100, "hpMax": 100,
            "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
            "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "uPoisT": 2,
            "msk": 70, "rsk": 40, "mdef": 10, "rdef": 10, "init": 100,
            "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
        });
        if let Some(b_ap) = base_opt {
            actor["baseApMax"] = json!(b_ap);
        }
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 101, "tq": [101], "tiles": [], "actors": [actor]
        })
        .to_string();
        let (st, _) = parse_live_public_json(&payload, 604).expect("U1 3-way parse");
        assert_eq!(st.actors[0].ap_max, 11, "U1 {label}: base ap_max must be 11");
        assert_eq!(st.actors[0].dynamic_ap_max(), 9, "U1 {label}: dynamic_ap_max() must stay 9 (not 7)");
    }

    // Verify Squirrel serializer no longer emits `cp.ActionPoints` as `baseApMax`.
    let perks_root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../rules/perks");
    let micro_src = read_micro_rollout_family(&perks_root);
    assert!(
        !micro_src.contains("\"baseApMax\":"),
        "micro_rollout.nut must not emit already-modified cp.ActionPoints as baseApMax"
    );
}

#[test]
fn test_r5_23_a5_skill_slot_flags_col6_dedup_and_promoted_secondary_exact_id_and_target() {
    // Two same-category secondary attacks with different IDs/costs (including an extra primary
    // promoted to secondary), PLUS a duplicate slot row, PLUS two same-category stun skills where
    // col 6 = flags (1=unusable vs 9=usable) and col 8 = armPct (24 has bit 8 set to catch any col-8 bug!).
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
        "rootId": 101, "tq": [101, 201, 202], "tiles": [],
        "actors": [
            {
                "id": 101, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 85, "rsk": 40,
                "mdef": 15, "rdef": 10, "init": 100, "dMin": 40, "dMax": 50, "mor": 3,
                "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 0, 25, 3],
                    ["actives.chop", 4, 15, 1, 1, 0, 9, 100, 150, 25, 3],
                    ["actives.chop", 4, 15, 1, 1, 0, 9, 100, 150, 25, 3],
                    ["actives.gash", 5, 22, 1, 1, 5, 9, 100, 80, 25, 3],
                    ["actives.strike_down", 6, 30, 1, 1, 0, 1, 50, 24, 25, 5],
                    ["actives.knock_out", 4, 20, 1, 1, 0, 9, 50, 100, 25, 5]
                ]
            },
            {
                "id": 201, "side": 1, "x": 6, "y": 5, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 65, "rsk": 40,
                "mdef": 10, "rdef": 10, "init": 80, "dMin": 30, "dMax": 40, "mor": 3,
                "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 202, "side": 1, "x": 5, "y": 6, "hp": 60, "hpMax": 90,
                "bArm": 40, "bArmMax": 80, "hArm": 40, "hArmMax": 80,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 65, "rsk": 40,
                "mdef": 10, "rdef": 10, "init": 75, "dMin": 30, "dMax": 40, "mor": 3,
                "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    });
    let exts = [101i64, 201i64, 202i64];
    let (st, ruid, maps) = parse_live_public_json_with_skill_maps(&payload.to_string(), 605).unwrap();
    let a = &st.actors[ruid];
    let smap = &maps[ruid];
    // Deduped slot layout: [0]=slash (primary), [1]=chop (promoted secondary), [2]=gash (secondary), [3]=knock_out (usable stun).
    assert_eq!(a.n_skill_slots, 4, "Duplicate `actives.chop` and unusable `actives.strike_down` must deduplicate cleanly");
    assert_eq!(smap.slot_sids[0], "actives.slash");
    assert_eq!(smap.slot_sids[1], "actives.chop");
    assert_eq!(smap.slot_sids[2], "actives.gash");
    assert_eq!(smap.slot_sids[3], "actives.knock_out");

    let cands = generate_candidates_rs(&st, ruid, 64);
    let sec_chop_202 = cands
        .iter()
        .find(|c| c.kind == 10 && c.dest_tile == 1 && exts[c.target_uid as usize] == 202)
        .expect("promoted secondary `actives.chop` targeting 202");
    let sec_gash_201 = cands
        .iter()
        .find(|c| c.kind == 10 && c.dest_tile == 2 && exts[c.target_uid as usize] == 201)
        .expect("second distinct secondary `actives.gash` targeting 201");
    let stun_201 = cands
        .iter()
        .find(|c| c.kind == 8 && exts[c.target_uid as usize] == 201)
        .expect("usable stun targeting 201");
    assert_eq!(smap.resolve_selected_skill_id(a, sec_chop_202), "actives.chop");
    assert_eq!(smap.resolve_selected_skill_id(a, sec_gash_201), "actives.gash");
    assert_eq!(smap.resolve_selected_skill_id(a, stun_201), "actives.knock_out");

    // At 4 AP, 5-AP `actives.gash` is unaffordable; only 4-AP `actives.chop` and `actives.knock_out` remain legal!
    let mut st4 = st.fast_clone(606);
    st4.actors[ruid].ap = 4;
    let cands4 = generate_candidates_rs(&st4, ruid, 64);
    let alt4: Vec<&CandidateAction> = cands4.iter().filter(|c| c.kind == 10).collect();
    assert!(!alt4.is_empty());
    for c in &alt4 {
        assert_eq!(
            smap.resolve_selected_skill_id(&st4.actors[ruid], c),
            "actives.chop",
            "At 4 AP only 4-AP `actives.chop` may be selected"
        );
        assert!(matches!(exts[c.target_uid as usize], 201 | 202));
    }
    let stun4 = cands4.iter().find(|c| c.kind == 8).expect("4-AP knock_out stun");
    assert_eq!(smap.resolve_selected_skill_id(&st4.actors[ruid], stun4), "actives.knock_out");
}

#[test]
fn test_r5_24_batch2_research_and_combat_69_72_77_78_79_81() {
    // 1. #72 Dynamic Duo re-search: after pairing, both actors serialize & parse the exact pair symmetrically.
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 101, "tq": [101, 102, 201], "tiles": [],
            "actors": [
                {
                    "id": 101, "side": 0, "fac": 1, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 40,
                    "mdef": 15, "rdef": 10, "init": 100, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0, "hasDuo": true, "duoPid": 102,
                    "skSlots": [["actives.rf_dynamic_duo_shuffle", 3, 6, 1, 1, 0, 8, 100, 0, 0, 0]]
                },
                {
                    "id": 102, "side": 0, "fac": 1, "x": 4, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 75, "rsk": 40,
                    "mdef": 15, "rdef": 10, "init": 95, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0, "hasDuo": true, "duoPid": 101,
                    "skSlots": [["actives.rf_dynamic_duo_shuffle", 3, 6, 1, 1, 0, 8, 100, 0, 0, 0]]
                },
                {
                    "id": 201, "side": 1, "fac": 3, "x": 6, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 70, "rsk": 40,
                    "mdef": 10, "rdef": 10, "init": 80, "dMin": 40, "dMax": 50, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0
                }
            ]
        })
        .to_string();
        let (st, ruid) = parse_live_public_json(&payload, 610).unwrap();
        assert_eq!(st.actors[0].duo_partner_uid, 1);
        assert_eq!(st.actors[1].duo_partner_uid, 0);
        assert_eq!(st.is_dynamic_duo_enabled(0), Some(1));
        assert_eq!(st.is_dynamic_duo_enabled(1), Some(0));
        let cands = generate_candidates_rs(&st, ruid, 32);
        assert!(!cands.iter().any(|c| c.kind == DYNAMIC_DUO_SELECT_KIND));
        assert!(cands.iter().any(|c| c.kind == DYNAMIC_DUO_SHUFFLE_KIND && c.target_uid == 1));
    }

    // 2. #77 Opportunist re-search: corpse already marked `oppU = 1` (`WasUsedForOpportunist`) cannot be reused.
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 101, "tq": [101, 201], "tiles": [],
            "corpses": [[5, 4, 95, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1]],
            "actors": [
                {
                    "id": 101, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 60, "rsk": 85,
                    "mdef": 10, "rdef": 10, "init": 100, "dMin": 30, "dMax": 40, "mor": 3,
                    "pAp": 4, "pMinR": 2, "pMaxR": 4, "turnDone": 0,
                    "isRng": true, "isThr": true, "ammo": 2, "ammoMax": 5,
                    "hasOpp": true, "oppPrm": false, "oppAtk": 0, "oppTrn": 2
                },
                {
                    "id": 201, "side": 1, "x": 7, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 60, "rsk": 40,
                    "mdef": 10, "rdef": 10, "init": 80, "dMin": 30, "dMax": 40, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "turnDone": 0
                }
            ]
        })
        .to_string();
        let (mut st, ruid) = parse_live_public_json(&payload, 611).unwrap();
        let corpse_t = (5 * 16 + 4) as i16;
        assert_ne!(st.corpse_tile[corpse_t as usize] & CORPSE_OPPORTUNIST_USED, 0);
        assert!(move_actor(&mut st, ruid, corpse_t, 2, 4, 1));
        assert_eq!(st.actors[ruid].ammo, 2, "Used corpse must NOT refill ammo on re-search");
        assert_eq!(st.actors[ruid].opp_primed, 0, "Used corpse must NOT prime Opportunist on re-search");
    }

    // 3. #81 Bone Breaker same-turn re-search: `bbTurnIds: [201]` keeps foe 201 blocked while fresh netted foe 202 triggers.
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
            "rootId": 101, "tq": [101, 201, 202], "tiles": [],
            "actors": [
                {
                    "id": 101, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 150, "rsk": 40,
                    "mdef": 15, "rdef": 10, "init": 100, "dMin": 10, "dMax": 10, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "is2H": true, "wepM": 4, "turnDone": 0,
                    "hasBone": true, "bbTurnIds": [201]
                },
                {
                    "id": 201, "side": 1, "x": 6, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 60, "rsk": 40,
                    "mdef": 0, "rdef": 0, "init": 80, "dMin": 20, "dMax": 20, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "isNet": true, "turnDone": 0
                },
                {
                    "id": 202, "side": 1, "x": 5, "y": 6, "hp": 100, "hpMax": 100,
                    "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
                    "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9, "msk": 60, "rsk": 40,
                    "mdef": 0, "rdef": 0, "init": 75, "dMin": 20, "dMax": 20, "mor": 3,
                    "pAp": 4, "pMaxR": 1, "isNet": true, "turnDone": 0
                }
            ]
        })
        .to_string();
        let (mut st, ruid) = parse_live_public_json(&payload, 612).unwrap();
        let p = AttackProfile::primary_of(&st.actors[ruid]);
        assert!(execute_attack(&mut st, ruid, 1, &p));
        assert_eq!(st.actors[1].injury_count, 0, "Already-triggered target 201 must stay blocked on same-turn re-search");
        st.actors[ruid].ap = 9;
        assert!(execute_attack(&mut st, ruid, 2, &p));
        assert_eq!(st.actors[2].injury_count, 1, "Fresh netted target 202 must still trigger Bone Breaker");
    }

    // 4. #69 Grave Chill refresh: remaining 3 turns + re-apply 1 turn (Resilient) -> retains max(3, 1) == 3!
    {
        let mut b = make_flat_state(613);
        let tgt = add_actor(&mut b, 1, 6, 5);
        b.actors[tgt].grave_chill_turns = 3;
        b.actors[tgt].effects2 |= EFF2_GRAVE_CHILL;
        b.actors[tgt].perks2 |= PERK2_RESILIENT; // new application duration = 2 - 1 = 1
        assert!(try_apply_grave_chill(&mut b, tgt));
        assert_eq!(b.actors[tgt].grave_chill_turns, 3, "Grave Chill refresh must take max(old=3, new=1) == 3");
    }

    // 5. #78 Flail Spinner extra attack increments `skill_exec_seq` (`::Const.SkillCounter++`),
    //    so per-cast deduped effects (`From All Sides` / `Tempo`) count the extra spin hit as a new cast.
    {
        let mut b = make_flat_state(614);
        let atk = add_actor(&mut b, 0, 5, 5);
        let tgt = add_actor(&mut b, 1, 6, 5);
        b.active_uid = atk as i16;
        b.actors[atk].perks2 |= PERK2_FLAIL_SPINNER | PERK2_FROM_ALL_SIDES;
        b.actors[atk].flags2 |= FL2_HAS_FLAIL_WEP;
        b.actors[atk].msk = 150;
        b.actors[atk].r1_msk_unbaked = 150.0;
        b.actors[atk].head_chance = 0; // force body hits (+1 From All Sides per cast)
        b.actors[atk].dmg_min = 20;
        b.actors[atk].dmg_max = 20;
        b.actors[tgt].hp = 400;
        b.actors[tgt].hp_max = 400;
        let p = AttackProfile::primary_of(&b.actors[atk]);

        let mut verified = false;
        for seed in 1..=64u64 {
            let mut s = b.fast_clone(seed);
            let pre_seq = s.skill_exec_seq;
            assert!(execute_attack(&mut s, atk, tgt, &p));
            if s.actors[tgt].hp == 370 {
                // Both main hit (20) and Flail Spinner 0.5x extra hit (10) landed on the same target!
                assert_eq!(s.skill_exec_seq, pre_seq + 2, "Flail Spinner extra attack must increment skill_exec_seq");
                assert_eq!(
                    s.actors[tgt].from_all_sides_stacks, 2,
                    "Per-cast deduped From All Sides must count Flail Spinner extra attack as a new cast (2 stacks)"
                );
                verified = true;
                break;
            }
        }
        assert!(verified, "Expected a seed where both main hit and Flail Spinner extra hit land");
    }

    // 6. #79 Dent Armor rolls 66% BEFORE registering `(skill_exec_seq, target)`:
    //    On a fixed RNG sequence where Hit 1 in a cast misses the 66% roll (`> 66`) and Hit 2 in the
    //    SAME cast (`later_hit = true`, identical `skill_exec_seq`) passes (`<= 66`), Hit 2 MUST apply Dent Armor!
    {
        let mut b = make_flat_state(615);
        let atk = add_actor(&mut b, 0, 5, 5);
        let tgt = add_actor(&mut b, 1, 6, 5);
        b.actors[atk].perks2 |= PERK2_DENT_ARMOR;
        b.actors[atk].flags2 |= FL2_HAS_MACE_WEP;
        b.actors[atk].msk = 150;
        b.actors[atk].r1_msk_unbaked = 150.0;
        b.actors[atk].head_chance = 0; // force body hits
        b.actors[atk].dmg_min = 20;
        b.actors[atk].dmg_max = 20;
        b.actors[tgt].hp = 400;
        b.actors[tgt].hp_max = 400;
        b.actors[tgt].body_arm_max = 240;
        b.actors[tgt].body_arm = 240;

        let p1 = AttackProfile::primary_of(&b.actors[atk]);
        let mut p2 = p1;
        p2.ap_cost = 0;
        p2.fat_cost = 0;
        p2.later_hit = true; // shares the EXACT same `skill_exec_seq` as Hit 1!

        let mut verified = false;
        for seed in 1..=256u64 {
            let mut s = b.fast_clone(seed);
            assert!(execute_attack(&mut s, atk, tgt, &p1));
            if (s.actors[tgt].effects & EFF_DENTED_ARMOR) != 0 {
                continue; // Hit 1 passed 66%; keep looking for Hit-1-fail seed
            }
            // Hit 1 failed the 66% roll -> target must NOT yet be registered in `dent_armor_hit_mask`!
            assert_eq!(
                s.actors[atk].dent_armor_hit_mask & (1u64 << tgt),
                0,
                "Failed 66% Dent Armor roll must not register target in dent_armor_hit_mask"
            );
            let seq_before_hit2 = s.skill_exec_seq;
            assert!(execute_attack(&mut s, atk, tgt, &p2));
            assert_eq!(s.skill_exec_seq, seq_before_hit2, "Hit 2 must share the exact same skill_exec_seq");
            if (s.actors[tgt].effects & EFF_DENTED_ARMOR) != 0 {
                verified = true;
                break;
            }
        }
        assert!(verified, "Expected a fixed RNG seed with Hit 1 fail (>66) and same-cast Hit 2 pass (<=66) applying Dent Armor");
    }
}

#[test]
fn test_r5_25_audit81_bone_breaker_1h_roll_before_register_and_post_skill() {
    // 1. 1H Mace vs stunned target: failed 50% roll must NOT register target in `bone_breaker_turn_mask`
    //    or `bone_breaker_hit_mask`, so a subsequent 1H Mace attack in the same turn can still roll & apply injury!
    let mut base = make_flat_state(8101);
    let atk = add_actor(&mut base, 0, 5, 5);
    let tgt = add_actor(&mut base, 1, 6, 5);
    base.actors[atk].perks2 |= PERK2_BONE_BREAKER;
    base.actors[atk].flags2 |= FL2_HAS_MACE_WEP; // 1H mace (FL_IS_2H NOT set)
    base.actors[atk].msk = 160;
    base.actors[atk].r1_msk_unbaked = 160.0;
    base.actors[atk].dmg_min = 12;
    base.actors[atk].dmg_max = 12; // small damage (< 25% of 400 HP -> cannot trigger normal combat injury)
    base.actors[atk].ap = 9;
    base.actors[atk].pri_ap = 4;
    base.actors[tgt].hp = 400;
    base.actors[tgt].hp_max = 400;
    base.actors[tgt].body_arm = 0;
    base.actors[tgt].head_arm = 0;
    base.actors[tgt].effects |= EFF_STUNNED;
    base.actors[tgt].stun_turns = 1;

    let p = AttackProfile::primary_of(&base.actors[atk]);
    let mut verified_1h = false;
    for seed in 1..=256u64 {
        let mut s = base.fast_clone(seed);
        assert!(execute_attack(&mut s, atk, tgt, &p));
        if s.actors[tgt].injury_count > 0 {
            continue; // Attack 1 passed the 50% roll; search for a fail-then-pass seed
        }
        assert_eq!(
            s.actors[atk].bone_breaker_turn_mask & (1u64 << tgt),
            0,
            "Failed 1H Bone Breaker 50% roll must NOT lock target in bone_breaker_turn_mask"
        );
        assert_eq!(
            s.actors[atk].bone_breaker_hit_mask & (1u64 << tgt),
            0,
            "Failed 1H Bone Breaker 50% roll must NOT lock target in bone_breaker_hit_mask"
        );
        // Same turn, second 1H Mace skill execution against the same target
        assert!(execute_attack(&mut s, atk, tgt, &p));
        if s.actors[tgt].injury_count == 1 {
            assert_ne!(
                s.actors[atk].bone_breaker_turn_mask & (1u64 << tgt),
                0,
                "Successful 1H Bone Breaker proc must register target in bone_breaker_turn_mask"
            );
            verified_1h = true;
            break;
        }
    }
    assert!(verified_1h, "Expected seed with 1H Attack 1 fail (unlocked) -> Attack 2 pass (1 injury + locked)");

    // 2. Non-status armor-0 target must NEVER trigger Bone Breaker (even with 2H Mace!)
    let mut no_stat = base.fast_clone(8102);
    no_stat.actors[atk].flags |= FL_IS_2H;
    no_stat.actors[tgt].effects = 0;
    no_stat.actors[tgt].stun_turns = 0;
    let p2h = AttackProfile::primary_of(&no_stat.actors[atk]);
    assert!(execute_attack(&mut no_stat, atk, tgt, &p2h));
    assert_eq!(
        no_stat.actors[tgt].injury_count, 0,
        "Armor-0 target without stunned/sleeping/net/web/rooted must NOT trigger Bone Breaker"
    );

    // 3. Same-skill multi-hit (`later_hit = true`) with 2H Mace only registers & injures ONCE per skill execution.
    let mut multi = base.fast_clone(8103);
    multi.actors[atk].flags |= FL_IS_2H;
    let p_m1 = AttackProfile::primary_of(&multi.actors[atk]);
    let mut p_m2 = p_m1;
    p_m2.ap_cost = 0;
    p_m2.fat_cost = 0;
    p_m2.later_hit = true;
    assert!(execute_attack(&mut multi, atk, tgt, &p_m1));
    assert_eq!(multi.actors[tgt].injury_count, 1);
    assert!(execute_attack(&mut multi, atk, tgt, &p_m2));
    assert_eq!(
        multi.actors[tgt].injury_count, 1,
        "Bone Breaker must not proc twice on the same target in one skill/turn"
    );
}

#[test]
fn test_r5_26_vigilant_frenzy_unstoppable_next_turn_ap_and_vis_reach_unbake() {
    // 1. Vigilant (`apMax:11, vigAp:2, hasVig:true, ap:4`) -> base ap_max = 9, next turn AP = 11 (NOT 13!)
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
            "rootId": 1, "tq": [1], "tiles": [],
            "actors": [{
                "id": 1, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 4, "apMax": 11,
                "msk": 75, "rsk": 40, "mdef": 15, "rdef": 10, "init": 100,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "hasVig": true, "vigAp": 2
            }]
        })
        .to_string();
        let (mut st, ruid) = parse_live_public_json(&payload, 101).expect("parse vigilant");
        assert_eq!(st.actors[ruid].ap_max, 9, "vigAp=2 must be unbaked from apMax=11 to base 9");
        assert_eq!(st.actors[ruid].vigilant_ap_bonus, 2);
        assert_eq!(st.actors[ruid].dynamic_ap_max(), 11);
        // End turn with 4 AP left -> grants new +2 Vigilant bonus (replaces old +2, does NOT stack to 13!)
        st.actors[ruid].is_turn_done = 1;
        on_actor_turn_end(&mut st, ruid);
        assert_eq!(st.actors[ruid].vigilant_ap_bonus, 2);
        st.actors[ruid].is_turn_done = 0;
        st.actors[ruid].turn_started = 0;
        on_actor_turn_start(&mut st, ruid);
        assert_eq!(st.actors[ruid].ap, 11, "Next turn AP with Vigilant must be 11, not 13");
        assert_eq!(st.actors[ruid].dynamic_ap_max(), 11);
        // Spend all AP (0 left) -> next turn Vigilant bonus drops to 0 (back to 9 AP!)
        st.actors[ruid].ap = 0;
        st.actors[ruid].is_turn_done = 1;
        on_actor_turn_end(&mut st, ruid);
        assert_eq!(st.actors[ruid].vigilant_ap_bonus, 0);
        st.actors[ruid].is_turn_done = 0;
        st.actors[ruid].turn_started = 0;
        on_actor_turn_start(&mut st, ruid);
        assert_eq!(st.actors[ruid].ap, 9, "Spending all AP with Vigilant must revert next turn AP to 9");
    }

    // 2. BGP Frenzy (`frzAp:2, frzPendAp:0`) expires next turn back to 9; (`frzAp:0, frzPendAp:2`) activates to 11!
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
            "rootId": 1, "tq": [1, 2], "tiles": [],
            "actors": [
                {
                    "id": 1, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 100, "ap": 0, "apMax": 11,
                    "msk": 75, "rsk": 40, "mdef": 15, "rdef": 10, "init": 100,
                    "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                    "frzAp": 2, "frzPendAp": 0
                },
                {
                    "id": 2, "side": 0, "x": 5, "y": 7, "hp": 100, "hpMax": 100,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 100, "ap": 0, "apMax": 9,
                    "msk": 75, "rsk": 40, "mdef": 15, "rdef": 10, "init": 100,
                    "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                    "frzAp": 0, "frzPendAp": true
                }
            ]
        })
        .to_string();
        let (mut st, _) = parse_live_public_json(&payload, 102).expect("parse frenzy");
        assert_eq!(st.actors[0].ap_max, 9);
        assert_eq!(st.actors[0].dynamic_ap_max(), 11);
        st.actors[0].is_turn_done = 1;
        on_actor_turn_end(&mut st, 0);
        st.actors[0].is_turn_done = 0;
        st.actors[0].turn_started = 0;
        on_actor_turn_start(&mut st, 0);
        assert_eq!(st.actors[0].dynamic_ap_max(), 9, "Active BGP Frenzy with no pending kill must expire to 9 AP");
        assert_eq!(st.actors[0].ap, 9);

        assert_eq!(st.actors[1].ap_max, 9);
        assert_eq!(st.actors[1].dynamic_ap_max(), 9);
        st.actors[1].is_turn_done = 1;
        on_actor_turn_end(&mut st, 1);
        st.actors[1].is_turn_done = 0;
        st.actors[1].turn_started = 0;
        on_actor_turn_start(&mut st, 1);
        assert_eq!(st.actors[1].dynamic_ap_max(), 11, "Pending BGP Frenzy must activate +2 AP next turn");
        assert_eq!(st.actors[1].ap, 11);
    }

    // 3. Unstoppable (`hasUnst:true, unstSt:2, unstGain:true, apMax:11, init:120`) unbakes AP & Init; waiting resets stacks to 0!
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
            "rootId": 1, "tq": [1], "tiles": [],
            "actors": [{
                "id": 1, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 11,
                "msk": 75, "rsk": 40, "mdef": 15, "rdef": 10, "init": 120,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "hasUnst": true, "unstSt": 2, "unstGain": true
            }]
        })
        .to_string();
        let (mut st, ruid) = parse_live_public_json(&payload, 103).expect("parse unstoppable");
        assert_eq!(st.actors[ruid].ap_max, 9, "Unstoppable 2 stacks must unbake apMax=11 to 9");
        assert_eq!(st.actors[ruid].base_init, 100, "Unstoppable 2 stacks must unbake init=120 to 100");
        assert_eq!(st.actors[ruid].dynamic_ap_max(), 11);
        wait_actor_turn(&mut st, ruid);
        assert_eq!(st.actors[ruid].unstoppable_stacks, 0, "Waiting must clear Unstoppable stacks");
        assert_eq!(st.actors[ruid].dynamic_ap_max(), 9);
    }

    // 4. `vis: 7` under goblin `poisT: 2` (`-2` vision) and `reach: 6` under `ratT: 2` (`-3` reach) unbake cleanly!
    {
        let payload = json!({
            "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
            "rootId": 1, "tq": [1], "tiles": [],
            "actors": [{
                "id": 1, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 7, "apMax": 7,
                "msk": 75, "rsk": 40, "mdef": 15, "rdef": 10, "init": 100,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "vis": 7, "poisT": 2, "reach": 6, "ratT": 2
            }]
        })
        .to_string();
        let (st, ruid) = parse_live_public_json(&payload, 104).expect("parse vis/reach unbake");
        assert_eq!(st.actors[ruid].vision, 9, "vis=7 with poisT=2 must unbake base vision to 9");
        assert_eq!(st.actors[ruid].effective_vision(), 7, "Effective vision under goblin poison must equal live 7");
        assert_eq!(st.actors[ruid].reach, 9, "reach=6 with ratT=2 must unbake base reach to 9");
        assert_eq!(st.actors[ruid].effective_reach(0), 6, "Effective reach under rattled must equal live 6");
    }
}

#[test]
fn test_r5_27_procgen_enemy_and_pale_raw_stats_alignment() {
    let mut rng = FastRng::new(9001);
    // Raw Reforged / snapshot HP + AP + FatRec baselines at tier=0 (OrcWarlord at tier=1)
    let unhold = test_make_enemy_unit(0, 1, 4, 0, 0, false, &mut rng, false);
    assert_eq!((unhold.hp_max, unhold.ap_max, unhold.fat_rec), (500, 9, 30));

    let direwolf = test_make_enemy_unit(1, 1, 5, 0, 0, false, &mut rng, false);
    assert_eq!((direwolf.hp_max, direwolf.ap_max, direwolf.fat_rec), (150, 12, 20));

    let spider = test_make_enemy_unit(2, 1, 5, 1, 0, false, &mut rng, false);
    assert_eq!((spider.hp_max, spider.ap_max, spider.fat_rec), (60, 11, 20));

    let hyena = test_make_enemy_unit(3, 1, 6, 0, 0, false, &mut rng, false);
    assert_eq!((hyena.hp_max, hyena.ap_max, hyena.fat_rec), (140, 14, 20));

    let gob_skirm = test_make_enemy_unit(4, 1, 7, 0, 0, false, &mut rng, false);
    assert_eq!((gob_skirm.hp_max, gob_skirm.ap_max, gob_skirm.fat_rec), (40, 9, 20));

    let gob_amb = test_make_enemy_unit(5, 1, 7, 1, 0, false, &mut rng, false);
    assert_eq!((gob_amb.hp_max, gob_amb.ap_max, gob_amb.fat_rec), (40, 9, 15));

    let conscript = test_make_enemy_unit(6, 1, 8, 0, 0, false, &mut rng, false);
    assert_eq!((conscript.hp_max, conscript.ap_max, conscript.fat_rec), (55, 9, 15));

    let skel_hg = test_make_enemy_unit(7, 1, 9, 2, 0, false, &mut rng, false);
    assert_eq!((skel_hg.hp_max, skel_hg.ap_max, skel_hg.fat_rec), (75, 9, 15));

    // Orc Warlord at tier=1 (find the Warlord RNG branch)
    let mut found_wl = false;
    for s in 1..=32u64 {
        let mut r2 = FastRng::new(s);
        let u = test_make_enemy_unit(8, 1, 10, 2, 1, false, &mut r2, false);
        if (u.flags2 & FL2_HAS_WARCRY) != 0 {
            assert_eq!((u.hp_max, u.ap_max, u.fat_rec), (300, 8, 30));
            found_wl = true;
            break;
        }
    }
    assert!(found_wl, "Expected Orc Warlord branch in family=10, sub=2, tier=1");

    // Pale Sovereign Mentor (living human, uses fatigue, fat_rec=18, hp=72 at tier 0)
    let mentor = test_make_pale_mentor(9, 0, 0, 2, false);
    assert!(!mentor.is_undead(), "Pale Mentor must be a living human");
    assert!(mentor.uses_fatigue(), "Pale Mentor must consume fatigue");
    assert_eq!((mentor.hp_max, mentor.fat_rec, mentor.brav, mentor.morale), (72, 18, 65, MORALE_STEADY));

    // Pale Sovereign Ghosts V2.0 (`亡灵主宰新单位基础属性表.csv`)
    let g0 = test_make_pale_ghost(10, 0);
    assert_eq!((g0.hp_max, g0.msk, g0.mdef, g0.init, g0.brav), (40, 51, 7, 90, 80));
    let g1 = test_make_pale_ghost(11, 1);
    assert_eq!((g1.hp_max, g1.brav), (55, 90));
    let g4 = test_make_pale_ghost(12, 4);
    assert_eq!((g4.hp_max, g4.brav), (75, 100));
}

#[test]
fn test_r5_28_aoe_swing_reap_thresh_arrow_rain_slot_separation() {
    // 1. Single melee actor carrying BOTH `actives.swing`, `actives.reap`, AND `actives.thresh` simultaneously!
    //    All 3 must occupy distinct SSID slots, generate distinct candidate kinds (38 / 40 / 94), and resolve to their EXACT skill_id!
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
        "rootId": 100, "tq": [100], "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 40, "mdef": 20, "rdef": 10, "init": 100,
                "dMin": 60, "dMax": 80, "mor": 3, "pAp": 6, "pMaxR": 2, "is2H": true, "turnDone": 0,
                "skSlots": [
                    ["actives.strike", 6, 15, 1, 2, 0, 9, 100, 100, 30, 0],
                    ["actives.swing", 6, 28, 1, 1, -15, 11, 100, 100, 30, 0],
                    ["actives.reap", 6, 28, 1, 2, -15, 11, 100, 100, 30, 0],
                    ["actives.thresh", 6, 30, 1, 1, -15, 11, 100, 100, 30, 0]
                ]
            },
            {
                "id": 201, "side": 1, "x": 7, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 202, "side": 1, "x": 6, "y": 7, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 203, "side": 1, "x": 8, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 204, "side": 1, "x": 7, "y": 7, "hp": 90, "hpMax": 90,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, ruid, smaps) = parse_live_public_json_with_skill_maps(&payload, 200).expect("parse multi-aoe");
    let ra = &st.actors[ruid];
    assert!(ra.has_skill_slot(SSID_AOE_SWEEP), "Expected distinct SSID_AOE_SWEEP slot");
    assert!(ra.has_skill_slot(SSID_AOE_REAP), "Expected distinct SSID_AOE_REAP slot");
    assert!(ra.has_skill_slot(SSID_AOE_THRESH), "Expected distinct SSID_AOE_THRESH slot");

    let cands = generate_candidates_unpruned_rs(&st, ruid);
    let c_swing = cands.iter().find(|c| c.kind == AOE_SWING_KIND).expect("AOE_SWING_KIND candidate");
    let c_reap = cands.iter().find(|c| c.kind == AOE_REAP_THRESH_KIND).expect("AOE_REAP_THRESH_KIND candidate");
    let c_thresh = cands.iter().find(|c| c.kind == AOE_THRESH_KIND).expect("AOE_THRESH_KIND candidate");
    assert_eq!(smaps[ruid].resolve_selected_skill_id(ra, c_swing), "actives.swing");
    assert_eq!(smaps[ruid].resolve_selected_skill_id(ra, c_reap), "actives.reap");
    assert_eq!(smaps[ruid].resolve_selected_skill_id(ra, c_thresh), "actives.thresh");

    // 2. Ranged actor with `actives.pale_arrow_rain` -> distinct `SSID_PALE_ARROW_RAIN` & `PALE_ARROW_RAIN_KIND (92)`!
    let r_payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
        "rootId": 300, "tq": [300], "tiles": [],
        "actors": [
            {
                "id": 300, "side": 0, "x": 3, "y": 6, "hp": 80, "hpMax": 80,
                "bArm": 80, "bArmMax": 80, "hArm": 80, "hArmMax": 80,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 88, "mdef": 10, "rdef": 15, "init": 115,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 4, "pMaxR": 7, "isRng": true, "is2H": true, "ammo": 12, "turnDone": 0,
                "skSlots": [
                    ["actives.quick_shot", 4, 10, 2, 7, 0, 13, 100, 60, 35, 0],
                    ["actives.pale_arrow_rain", 5, 25, 2, 7, 0, 15, 65, 60, 35, 0]
                ]
            },
            {
                "id": 301, "side": 1, "x": 7, "y": 6, "hp": 80, "hpMax": 80,
                "bArm": 50, "bArmMax": 50, "hArm": 50, "hArmMax": 50,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 302, "side": 1, "x": 8, "y": 6, "hp": 80, "hpMax": 80,
                "bArm": 50, "bArmMax": 50, "hArm": 50, "hArmMax": 50,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (rst, r_ruid, r_smaps) = parse_live_public_json_with_skill_maps(&r_payload, 201).expect("parse arrow rain");
    assert!(rst.actors[r_ruid].has_skill_slot(SSID_PALE_ARROW_RAIN));
    let r_cands = generate_candidates_unpruned_rs(&rst, r_ruid);
    let c_ar = r_cands.iter().find(|c| c.kind == PALE_ARROW_RAIN_KIND).expect("PALE_ARROW_RAIN_KIND candidate");
    assert_eq!(r_smaps[r_ruid].resolve_selected_skill_id(&rst.actors[r_ruid], c_ar), "actives.pale_arrow_rain");
}

#[test]
fn test_r5_29_pale_soul_strike_and_aoe_nonzero_cand_feats() {
    // Gen 88 structural invariants MUST stay locked!
    assert_eq!(F_ENT, 68);
    assert_eq!(F_CAND, 36);
    assert_eq!(std::mem::size_of::<SkillSlot>(), 12);
    assert_eq!(MAX_SKILL_SLOTS, 24);

    let mut b = make_flat_state(929);
    let atk = add_actor(&mut b, 0, 5, 5);
    let tgt = add_actor(&mut b, 1, 6, 5);
    b.actors[atk].msk = 85;
    b.actors[atk].r1_msk_unbaked = 85.0;
    b.actors[atk].rsk = 85;
    b.actors[atk].dmg_min = 50;
    b.actors[atk].dmg_max = 70;
    b.actors[atk].skills |= SK_PALE_SOUL_STRIKE | SK_AOE_SWEEP | SK_AOE_THRESH_REAP;
    b.actors[tgt].hp = 100;
    b.actors[tgt].hp_max = 100;
    b.actors[tgt].body_arm = 80;
    b.actors[tgt].body_arm_max = 80;

    let probe_cands = [
        CandidateAction { kind: PALE_SOUL_STRIKE_KIND, slot_idx: -1, dest_tile: b.actors[tgt].tile, target_uid: tgt as i16, prio_q: 95 },
        CandidateAction { kind: AOE_SWING_KIND, slot_idx: -1, dest_tile: b.actors[tgt].tile, target_uid: tgt as i16, prio_q: 90 },
        CandidateAction { kind: AOE_REAP_THRESH_KIND, slot_idx: -1, dest_tile: b.actors[tgt].tile, target_uid: tgt as i16, prio_q: 90 },
        CandidateAction { kind: AOE_THRESH_KIND, slot_idx: -1, dest_tile: b.actors[tgt].tile, target_uid: tgt as i16, prio_q: 90 },
        CandidateAction { kind: PALE_ARROW_RAIN_KIND, slot_idx: -1, dest_tile: b.actors[tgt].tile, target_uid: tgt as i16, prio_q: 90 },
    ];
    let (_cands, feats, n_valid, _pub_s) = extract_public_cands_meta_only(&b, atk, Some(&probe_cands), false);
    assert_eq!(n_valid, probe_cands.len());
    for (ci, c) in probe_cands.iter().enumerate() {
        let base = ci * F_CAND;
        assert_eq!(feats[base + 7], 1.0, "kind={} must map to attack bucket 7", c.kind);
        assert!(feats[base + 18] > 0.05, "kind={} must have non-zero hit-chance feat[18], got {}", c.kind, feats[base + 18]);
        assert!(feats[base + 19] > 0.05, "kind={} must have non-zero expected-damage feat[19], got {}", c.kind, feats[base + 19]);
    }
}

#[test]
fn test_r5_30_wide_candidate_completeness_and_root_sk_tgt_ok() {
    // 7 reachable enemies within reach-2 + 1-target `swing` + full-HP `decapitate` + `skTgtOk` disallowing foe #200 on `actives.strike`!
    let mut actors = vec![json!({
        "id": 100, "side": 0, "x": 8, "y": 8, "hp": 120, "hpMax": 120,
        "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
        "fat": 0, "fatMax": 140, "ap": 9, "apMax": 9,
        "msk": 85, "rsk": 40, "mdef": 20, "rdef": 10, "init": 100,
        "dMin": 55, "dMax": 75, "mor": 3, "pAp": 4, "pMaxR": 2, "turnDone": 0,
        "skSlots": [
            ["actives.strike", 4, 12, 1, 2, 0, 9, 100, 100, 30, 0],
            ["actives.decapitate", 4, 18, 1, 2, 0, 9, 100, 100, 30, 0],
            ["actives.swing", 6, 28, 1, 1, -15, 11, 100, 100, 30, 0]
        ],
        "skTgtOk": {
            "actives.strike": [201, 202, 203, 204, 205, 206],
            "actives.decapitate": [200, 201, 202, 203, 204, 205, 206]
        }
    })];
    // Place 7 enemies: 1 adjacent at (9,8) [id=200] + 6 at dist 2 so swing hits only 1 foe (200) while primary/decap reach all 7!
    let foe_coords = [(9, 8), (10, 8), (6, 8), (8, 10), (8, 6), (10, 7), (6, 9)];
    for (idx, &(fx, fy)) in foe_coords.iter().enumerate() {
        actors.push(json!({
            "id": 200 + idx as i64, "side": 1, "x": fx, "y": fy, "hp": 120, "hpMax": 120,
            "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
            "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
            "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
            "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
        }));
    }
    let payload = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
        "rootId": 100, "tq": [100], "tiles": [],
        "actors": actors
    })
    .to_string();
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 300).expect("parse wide cands");
    assert!(st.live_has_sk_tgt_ok);

    let wide = generate_candidates_unpruned_rs(&st, ruid);
    // 1. Primary attack (`kind = 0`) must strictly exclude uid=1 (ext id=200) per `skTgtOk["actives.strike"]`, while keeping all 6 allowed foes (uids 2..=7)!
    let pri_uids: Vec<i16> = wide.iter().filter(|c| c.kind == ATTACK_PRIMARY_KIND).map(|c| c.target_uid).collect();
    assert!(!pri_uids.contains(&1), "skTgtOk must block uid=1 (ext 200) from actives.strike");
    assert_eq!(pri_uids.len(), 6, "All 6 legal primary targets must be retained in wide enumeration");

    // 2. Decapitate (`kind = 11`) on full-HP targets must NOT be pre-dropped in wide enumeration, AND must exceed the old 6-target cap (all 7 targets present)!
    let decap_uids: Vec<i16> = wide.iter().filter(|c| c.kind == 11).map(|c| c.target_uid).collect();
    assert_eq!(decap_uids.len(), 7, "Wide root enumeration must include all 7 full-HP decapitate targets beyond old cap");

    // 3. 1-target `actives.swing` (`AOE_SWING_KIND`) must be included in wide enumeration (at lower prio_q <= 40)!
    let sw_1t = wide.iter().find(|c| c.kind == AOE_SWING_KIND);
    assert!(sw_1t.is_some(), "Wide root enumeration must keep 1-target swing candidate instead of hard-dropping");
    assert!(sw_1t.unwrap().prio_q <= 40, "1-target swing must have lower prio_q than multi-target AoE");
}

#[test]
fn test_r5_31_bag_two_step_skill_ids_and_grave_chill_swap_ap() {
    // Part A: Unequipped bag items (`bagNet`, `bagWhip`, `bagBombs`) must resolve to explicit `"bag:*"` commands,
    // while equipped skills in `skSlots` resolve to exact `"actives.*"`.
    let bag_payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": 100, "tq": [100, 200], "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 5, "apMax": 9,
                "msk": 85, "rsk": 40, "mdef": 20, "rdef": 10, "init": 100,
                "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "bagNet": true, "bagWhip": true, "bombs": 1 | 64 | 128, "bagBombs": 1 | 128,
                "skSlots": [["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 30, 0]]
            },
            {
                "id": 200, "side": 1, "x": 7, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, ruid, smaps) = parse_live_public_json_with_skill_maps(&bag_payload, 310).expect("parse bag actor");
    let ra = &st.actors[ruid];
    assert_eq!(
        smaps[ruid].resolve_selected_skill_id(ra, &CandidateAction { kind: 6, slot_idx: -1, dest_tile: -1, target_uid: 1, prio_q: 90 }),
        "bag:throw_net"
    );
    assert_eq!(
        smaps[ruid].resolve_selected_skill_id(ra, &CandidateAction { kind: 7, slot_idx: -1, dest_tile: -1, target_uid: 1, prio_q: 90 }),
        "bag:disarm"
    );
    assert_eq!(
        smaps[ruid].resolve_selected_skill_id(ra, &CandidateAction { kind: 70, slot_idx: -1, dest_tile: st.actors[1].tile, target_uid: BOMB_SUB_FIRE, prio_q: 90 }),
        "bag:fire_bomb"
    );
    assert_eq!(
        smaps[ruid].resolve_selected_skill_id(ra, &CandidateAction { kind: 70, slot_idx: -1, dest_tile: st.actors[1].tile, target_uid: BOMB_SUB_GRAVE_CHILL, prio_q: 90 }),
        "bag:grave_chill_bomb"
    );

    // Without Quick Hands at 5 AP, bag Grave Chill Bomb requires 4+5=9 AP -> NOT legal!
    let foe_tile = st.actors[1].tile;
    let cands_5ap = generate_candidates_unpruned_rs(&st, ruid);
    assert!(
        !cands_5ap.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_GRAVE_CHILL),
        "Bag Grave Chill Bomb without QH must require 9 AP, not 5 AP"
    );
    assert!(!execute_throw_bomb_rs(&mut st, ruid, foe_tile, BOMB_SUB_GRAVE_CHILL));

    // At 9 AP without QH -> legal, consumes 4 + 5 = 9 AP!
    st.actors[ruid].ap = 9;
    let cands_9ap = generate_candidates_unpruned_rs(&st, ruid);
    assert!(
        cands_9ap.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_GRAVE_CHILL),
        "Bag Grave Chill Bomb at 9 AP must be generated"
    );
    let mut st_no_qh = st.clone();
    assert!(execute_throw_bomb_rs(&mut st_no_qh, ruid, foe_tile, BOMB_SUB_GRAVE_CHILL));
    assert_eq!(st_no_qh.actors[ruid].ap, 0, "4 AP swap + 5 AP throw must consume 9 AP");

    // With Quick Hands at 5 AP -> legal, consumes 0 + 5 = 5 AP and marks quick_hands_spent = 1!
    st.actors[ruid].ap = 5;
    st.actors[ruid].perks |= PERK_QUICK_HANDS;
    let cands_qh = generate_candidates_unpruned_rs(&st, ruid);
    assert!(cands_qh.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_GRAVE_CHILL));
    assert!(execute_throw_bomb_rs(&mut st, ruid, foe_tile, BOMB_SUB_GRAVE_CHILL));
    assert_eq!(st.actors[ruid].ap, 0);
    assert_eq!(st.actors[ruid].quick_hands_spent, 1);

    // Part B: Equipped items in `skSlots` must resolve to `"actives.*"`, NOT `"bag:*"`!
    let eq_payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": 100, "tq": [100, 200], "tiles": [],
        "actors": [
            {
                "id": 100, "side": 0, "x": 6, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 40, "mdef": 20, "rdef": 10, "init": 100,
                "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "bombs": 1 | 128,
                "skSlots": [
                    ["actives.throw_net", 5, 15, 1, 2, 0, 8, 100, 100, 0, 0],
                    ["actives.disarm", 5, 20, 1, 3, -20, 9, 100, 100, 0, 0],
                    ["actives.throw_fire_bomb", 5, 20, 1, 3, 0, 10, 100, 100, 0, 0],
                    ["actives.rf_throw_grave_chill_bomb", 5, 20, 1, 3, 0, 10, 100, 100, 0, 0]
                ]
            },
            {
                "id": 200, "side": 1, "x": 7, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_eq, eq_uid, eq_maps) = parse_live_public_json_with_skill_maps(&eq_payload, 311).expect("parse equipped actor");
    let ea = &st_eq.actors[eq_uid];
    assert_eq!(eq_maps[eq_uid].resolve_selected_skill_id(ea, &CandidateAction { kind: 6, slot_idx: -1, dest_tile: -1, target_uid: 1, prio_q: 90 }), "actives.throw_net");
    assert_eq!(eq_maps[eq_uid].resolve_selected_skill_id(ea, &CandidateAction { kind: 7, slot_idx: -1, dest_tile: -1, target_uid: 1, prio_q: 90 }), "actives.disarm");
    assert_eq!(eq_maps[eq_uid].resolve_selected_skill_id(ea, &CandidateAction { kind: 70, slot_idx: -1, dest_tile: st_eq.actors[1].tile, target_uid: BOMB_SUB_FIRE, prio_q: 90 }), "actives.throw_fire_bomb");
    assert_eq!(eq_maps[eq_uid].resolve_selected_skill_id(ea, &CandidateAction { kind: 70, slot_idx: -1, dest_tile: st_eq.actors[1].tile, target_uid: BOMB_SUB_GRAVE_CHILL, prio_q: 90 }), "actives.rf_throw_grave_chill_bomb");
}

#[test]
fn test_r5_32_vigilant_uncapped_5ap_boundary() {
    // Live Vigilant has NO cap of 4: base 9 AP + vigAp 5 -> wire apMax = 14 must unbake to base ap_max = 9 (NOT 10!).
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 20], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "x": 5, "y": 5, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 120, "ap": 14, "apMax": 14,
                "msk": 80, "rsk": 40, "mdef": 20, "rdef": 10, "init": 100,
                "dMin": 40, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "hasVig": true, "vigAp": 5
            },
            {
                "id": 20, "side": 1, "x": 9, "y": 9, "hp": 100, "hpMax": 100,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, ruid) = parse_live_public_json(&payload, 320).expect("parse vigilant 5ap");
    assert_eq!(st.actors[ruid].vigilant_ap_bonus, 5, "vigilant_ap_bonus must not be clamped to 4");
    assert_eq!(st.actors[ruid].ap_max, 9, "unbaked base ap_max must be 14 - 5 = 9");
    assert_eq!(st.actors[ruid].dynamic_ap_max(), 14);

    // Spend all AP -> next turn must be base 9 AP (zero +1 drift!)
    st.actors[ruid].ap = 0;
    st.actors[ruid].is_turn_done = 1;
    on_actor_turn_end(&mut st, ruid);
    assert_eq!(st.actors[ruid].vigilant_ap_bonus, 0);
    st.round += 1;
    st.actors[ruid].is_turn_done = 0;
    on_actor_turn_start(&mut st, ruid);
    assert_eq!(st.actors[ruid].ap, 9, "spending all AP must restore exact base 9 AP");

    // End turn with 10 AP remaining -> Vigilant must grant +5 AP (10/2 = 5), next turn = 14 AP!
    st.actors[ruid].ap = 10;
    st.actors[ruid].is_turn_done = 1;
    on_actor_turn_end(&mut st, ruid);
    assert_eq!(st.actors[ruid].vigilant_ap_bonus, 5, "ending with 10 AP must grant +5 Vigilant AP");
    st.round += 1;
    st.actors[ruid].is_turn_done = 0;
    on_actor_turn_start(&mut st, ruid);
    assert_eq!(st.actors[ruid].ap, 14, "next turn AP must be 9 + 5 = 14");
}

#[test]
fn test_r5_33_command_link_rollout_frenzy_stacks_and_free_swap() {
    // Part A: Count >= 3 free swap (1/turn, resets on turn start)
    let mut b = make_flat_state(330);
    let u0 = add_actor(&mut b, 0, 4, 4);
    b.actors[u0].cmd_link_count = 3;
    assert_eq!(quick_hands_swap_ap(&b.actors[u0], true, true), 0, "Command Link Count>=3 grants 0-AP swap");
    consume_free_item_swap(&mut b.actors[u0], true, true);
    assert_eq!(b.actors[u0].cmd_swap_spent, 1);
    assert_eq!(quick_hands_swap_ap(&b.actors[u0], true, true), 4, "Second swap in same turn costs 4 AP");
    on_actor_turn_start(&mut b, u0);
    assert_eq!(b.actors[u0].cmd_swap_spent, 0);
    assert_eq!(quick_hands_swap_ap(&b.actors[u0], false, false), 0);

    // Part B: Count >= 5 High-Cultist branch (`cultist_tier >= 4` recipients)
    let mut b_cult = make_flat_state(331);
    let low_vic = add_actor(&mut b_cult, 0, 5, 5);
    let hi_c1 = add_actor(&mut b_cult, 0, 5, 6);
    let hi_c2 = add_actor(&mut b_cult, 0, 5, 7);
    let foe = add_actor(&mut b_cult, 1, 6, 5);
    for u in [low_vic, hi_c1, hi_c2] {
        b_cult.actors[u].cmd_link_count = 5;
        b_cult.actors[u].hp = 100;
        b_cult.actors[u].hp_max = 100;
        b_cult.actors[u].ap_max = 9;
        b_cult.actors[u].dmg_tot_mult = 1.0;
    }
    b_cult.actors[low_vic].cultist_tier = 1;
    b_cult.actors[hi_c1].cultist_tier = 4;
    b_cult.actors[hi_c2].cultist_tier = 5;
    // Drop low_vic to 20/100 (< 25%) via direct HP damage -> triggers Frenzy on hi_c1 & hi_c2!
    apply_direct_hp_damage(&mut b_cult, foe, low_vic, 80);
    assert_eq!(b_cult.actors[low_vic].cmd_pain_done, 1);
    assert_eq!(b_cult.actors[hi_c1].frenzy_stacks, 1);
    assert_eq!(b_cult.actors[hi_c2].frenzy_stacks, 1);
    assert!((b_cult.actors[hi_c1].dmg_tot_mult - 1.10).abs() < 1e-4);
    assert_eq!(b_cult.actors[hi_c1].frenzy_pending_ap, 1);
    // Next turn of hi_c1 gets +2 AP (9 -> 11), and turn after reverts to 9!
    on_actor_turn_start(&mut b_cult, hi_c1);
    assert_eq!(b_cult.actors[hi_c1].ap, 11);
    assert_eq!(b_cult.actors[hi_c1].frenzy_ap_bonus, 2);
    assert_eq!(b_cult.actors[hi_c1].frenzy_pending_ap, 0);
    b_cult.actors[hi_c1].is_turn_done = 1;
    on_actor_turn_end(&mut b_cult, hi_c1);
    b_cult.actors[hi_c1].is_turn_done = 0;
    on_actor_turn_start(&mut b_cult, hi_c1);
    assert_eq!(b_cult.actors[hi_c1].ap, 9);
    // High-cultist victim (hi_c2 dies) must NOT grant Frenzy to anyone!
    let prev_s = b_cult.actors[hi_c1].frenzy_stacks;
    apply_direct_hp_damage(&mut b_cult, foe, hi_c2, 120);
    assert_eq!(b_cult.actors[hi_c2].cmd_pain_done, 1);
    assert_eq!(b_cult.actors[hi_c1].frenzy_stacks, prev_s, "high-cultist victim must not grant Frenzy");
    assert_eq!(b_cult.actors[hi_c1].frenzy_pending_ap, 0);

    // Part C: Count >= 5 Top-3 Level branch (no cultist_tier >= 4)
    let mut b_lvl = make_flat_state(332);
    let lv_top1 = add_actor(&mut b_lvl, 0, 4, 4);
    let lv_top2 = add_actor(&mut b_lvl, 0, 4, 5);
    let lv_top3 = add_actor(&mut b_lvl, 0, 4, 6);
    let lv_low = add_actor(&mut b_lvl, 0, 4, 7);
    let foe2 = add_actor(&mut b_lvl, 1, 5, 7);
    for (u, lv) in [(lv_top1, 14u8), (lv_top2, 12), (lv_top3, 10), (lv_low, 3)] {
        b_lvl.actors[u].cmd_link_count = 5;
        b_lvl.actors[u].actor_level = lv;
        b_lvl.actors[u].hp = 100;
        b_lvl.actors[u].hp_max = 100;
        b_lvl.actors[u].dmg_tot_mult = 1.0;
    }
    // Lethal kill on lv_low grants Frenzy to top-3 (lv_top1..3), NOT to lv_low!
    apply_direct_hp_damage(&mut b_lvl, foe2, lv_low, 150);
    for u in [lv_top1, lv_top2, lv_top3] {
        assert_eq!(b_lvl.actors[u].frenzy_stacks, 1);
        assert_eq!(b_lvl.actors[u].frenzy_pending_ap, 1);
    }
    // Lethal kill on lv_top1 (who IS in top 3) grants NO additional stacks!
    b_lvl.actors[lv_top2].frenzy_pending_ap = 0;
    apply_direct_hp_damage(&mut b_lvl, foe2, lv_top1, 150);
    assert_eq!(b_lvl.actors[lv_top2].frenzy_stacks, 1, "top-3 victim must not trigger Frenzy on peers");
    assert_eq!(b_lvl.actors[lv_top2].frenzy_pending_ap, 0);
}

#[test]
fn test_r5_34_bone_breaker_blunt_injury_pool_per_body_part() {
    let mut b = make_flat_state(340);
    let atk = add_actor(&mut b, 0, 5, 5);
    let tgt = add_actor(&mut b, 1, 6, 5);
    b.actors[atk].flags |= FL_IS_2H;
    b.actors[atk].flags2 |= FL2_HAS_MACE_WEP;
    b.actors[atk].perks2 |= PERK2_BONE_BREAKER;
    b.actors[atk].msk = 200;
    b.actors[atk].r1_msk_unbaked = 200.0;
    b.actors[atk].dmg_min = 6;
    b.actors[atk].dmg_max = 6;
    b.actors[atk].dir_mult = 1.0;

    b.actors[tgt].hp = 200;
    b.actors[tgt].hp_max = 200;
    b.actors[tgt].stun_turns = 2;
    b.actors[tgt].effects |= EFF_STUNNED;
    // 0 head blunt injuries left (e.g. skeleton already has fractured_skull), 2 body blunt injuries left!
    b.actors[tgt].blunt_inj_avail = 0x02;

    b.actors[atk].head_chance = 100;
    let mut p_head = AttackProfile::primary_of(&b.actors[atk]);
    p_head.dmg_meta = SDMG_KNOWN | SDMG_BLUNT | SDMG_IS_WEAPON;
    p_head.is_lash = true;
    p_head.no_hitchance = true;
    assert!(execute_attack(&mut b, atk, tgt, &p_head));
    assert!(b.actors[tgt].hp < 200, "Headshot must land HP damage");
    assert_eq!(b.actors[tgt].injury_count, 0, "Headshot with 0 available BluntHead injuries must apply 0 injuries");
    assert_eq!(b.actors[tgt].blunt_inj_avail, 0x02);
    assert_ne!(b.actors[atk].bone_breaker_turn_mask & (1u64 << tgt), 0, "Target still registered for this turn");

    // Next turn, forced body shot with 2 BluntBody injuries available -> applies exactly 1 injury and decrements body nibble!
    on_actor_turn_start(&mut b, atk);
    b.actors[atk].head_chance = 0;
    let mut p_body = AttackProfile::primary_of(&b.actors[atk]);
    p_body.dmg_meta = SDMG_KNOWN | SDMG_BLUNT | SDMG_IS_WEAPON;
    p_body.no_hitchance = true;
    assert!(execute_attack(&mut b, atk, tgt, &p_body));
    assert_eq!(b.actors[tgt].injury_count, 1, "Body hit with 2 available BluntBody injuries must apply 1 injury");
    assert_eq!(b.actors[tgt].blunt_inj_avail, 0x01, "Body nibble must decrement 2 -> 1");
}

#[test]
fn test_r5_35_max_skill_slots_24_and_authentic_search_4table() {
    // 22 distinct active skills on root actor: slots #20 (`actives.decapitate`) and #21 (`actives.rf_pummel`)
    // must NOT be truncated at the old 16-slot limit!
    let mut sk_slots = vec![
        json!(["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 30, 0]),
        json!(["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.indomitable", 5, 25, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.adrenaline", 1, 20, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.recover", 9, 0, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.footwork", 3, 20, 1, 1, 0, 8, 100, 0, 0, 0]),
        json!(["actives.rotation", 3, 25, 1, 1, 0, 8, 100, 0, 0, 0]),
        json!(["actives.taunt", 3, 15, 1, 1, 0, 8, 100, 0, 0, 0]),
        json!(["actives.rally_the_troops", 5, 25, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.riposte", 4, 25, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.spearwall", 4, 30, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.rf_hold_steady", 3, 15, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.rf_cover_ally", 4, 15, 1, 1, 0, 8, 100, 0, 0, 0]),
        json!(["actives.rf_between_the_eyes", 2, 10, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.rf_follow_up", 3, 15, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.rf_bearded_blade", 3, 15, 0, 0, 0, 8, 100, 0, 0, 0]),
        json!(["actives.rf_hook_shield", 4, 15, 1, 1, 0, 8, 100, 0, 0, 0]),
        json!(["actives.split_shield", 4, 15, 1, 1, 0, 8, 100, 100, 0, 0]),
        json!(["actives.puncture", 4, 20, 1, 1, -15, 9, 100, 0, 100, 0]),
        json!(["actives.knock_out", 4, 25, 1, 1, 0, 9, 50, 100, 30, 0]),
        json!(["actives.decapitate", 4, 18, 1, 1, 0, 9, 100, 100, 30, 0]),
        json!(["actives.rf_pummel", 4, 16, 1, 1, 0, 9, 100, 100, 30, 0]),
    ];
    assert_eq!(sk_slots.len(), 22);
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 20], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "x": 6, "y": 6, "hp": 110, "hpMax": 110,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 140, "ap": 9, "apMax": 9,
                "msk": 88, "rsk": 40, "mdef": 25, "rdef": 10, "init": 100,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": sk_slots.drain(..).collect::<Vec<_>>()
            },
            {
                "id": 20, "side": 1, "x": 7, "y": 6, "hp": 80, "hpMax": 100,
                "bArm": 80, "bArmMax": 100, "hArm": 80, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 40, "mdef": 5, "rdef": 5, "init": 90,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, ruid, smaps) = parse_live_public_json_with_skill_maps(&payload, 350).expect("parse 22 skills");
    assert_eq!(st.actors[ruid].n_skill_slots, 22, "All 22 root skill slots must be preserved (MAX_SKILL_SLOTS=24)");
    assert!(st.actors[ruid].has_skill_slot(SSID_DECAPITATE), "slot #20 decapitate must survive");
    assert!(st.actors[ruid].has_skill_slot(SSID_PUMMEL), "slot #21 rf_pummel must survive");

    let cfg = crate::plan_b_eval::PlanBDecisionConfig {
        budget_ms: 40,
        max_sims: 48,
        n_beliefs: 4,
        mode_macro: false,
        rng_seed: 35001,
        ranker_ready: false,
        use_internal_nn_priors: false,
        scale_dynamic_budget: false,
        capture_4table: true,
        ..Default::default()
    };
    let dec = crate::plan_b_eval::decide_plan_b_on_state(&st, ruid, &cfg);
    assert!(!dec.pre_prune_cands.is_empty(), "capture_4table must populate Table 2 pre_prune_cands");
    assert!(!dec.search_cands.is_empty(), "capture_4table must populate Table 3 search_cands directly from search");
    assert_eq!(
        dec.search_cands.len(),
        dec.cand_visits.len(),
        "Table 3 search_cands must match exact candidates searched by ismcts_search"
    );
    let c_dec = dec.pre_prune_cands.iter().find(|c| c.kind == 11).expect("decapitate from slot #20");
    assert_eq!(smaps[ruid].resolve_selected_skill_id(&st.actors[ruid], c_dec), "actives.decapitate");
    let c_pum = dec.pre_prune_cands.iter().find(|c| c.kind == 9).expect("rf_pummel from slot #21");
    assert_eq!(smaps[ruid].resolve_selected_skill_id(&st.actors[ruid], c_pum), "actives.rf_pummel");
}

#[test]
fn test_stage5_fix1_r1_healthy_2h_no_flat_retreat_away_from_frontline() {
    // Reproduces AncientMid R1: healthy 2H Greatsword at (13,15) beside frontline shieldbearers (13,16)-(13,18)
    // with backline archers at (11,14)-(11,16) and melee Ancient Dead at x=17 (0 ranged foes, flat terrain).
    // Flat `move_retreat` pulling the 2H away from the melee anchor must be blocked; genuine uphill climb remains allowed.
    let payload = json!({
        "w": 24, "h": 24, "round": 1, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 11, 12, 13, 20, 21], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "x": 13, "y": 15, "hp": 90, "hpMax": 90,
                "bArm": 210, "bArmMax": 210, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 82, "rsk": 35, "mdef": 20, "rdef": 8, "init": 105,
                "dMin": 85, "dMax": 100, "mor": 3, "pAp": 6, "pMaxR": 1, "is2H": true, "turnDone": 0,
                "skSlots": [["actives.overhead_strike", 6, 15, 1, 1, 5, 9, 100, 100, 30, 0]]
            },
            {
                "id": 11, "side": 0, "x": 13, "y": 16, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 35, "rdef": 20, "init": 95,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0
            },
            {
                "id": 12, "side": 0, "x": 13, "y": 17, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 35, "rdef": 20, "init": 94,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0
            },
            {
                "id": 13, "side": 0, "x": 11, "y": 15, "hp": 70, "hpMax": 70,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 50, "rsk": 80, "mdef": 10, "rdef": 15, "init": 110,
                "dMin": 45, "dMax": 65, "mor": 3, "pAp": 4, "pMaxR": 6, "isRng": true, "ammo": 10, "turnDone": 1
            },
            {
                "id": 20, "side": 1, "x": 17, "y": 15, "hp": 70, "hpMax": 70,
                "bArm": 130, "bArmMax": 130, "hArm": 130, "hArmMax": 130,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 30, "mdef": 20, "rdef": 15, "init": 80,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0
            },
            {
                "id": 21, "side": 1, "x": 17, "y": 16, "hp": 70, "hpMax": 70,
                "bArm": 130, "bArmMax": 130, "hArm": 130, "hArmMax": 130,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 30, "mdef": 20, "rdef": 15, "init": 79,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 410).expect("parse flat R1");
    let cands_flat = crate::policy::generate_candidates_rs(&st, ruid, 32);
    assert!(
        !cands_flat.iter().any(|c| c.kind == crate::policy::MOVE_RETREAT_KIND),
        "Healthy R1 2H on flat ground must NOT emit move_retreat pulling away from melee anchor! cands={:?}",
        cands_flat
    );
    // Elevate rear ridge tiles (11,14) and (11,15) to level 1 -> genuine uphill retreat must still be preserved!
    let mut payload_hill: serde_json::Value = serde_json::from_str(&payload).unwrap();
    payload_hill["tiles"] = json!([[11, 14, 1, 0, 0], [11, 15, 1, 0, 0], [12, 14, 1, 0, 0]]);
    let (st_hill, ruid_hill, _) =
        parse_live_public_json_with_skill_maps(&payload_hill.to_string(), 410).expect("parse hill R1");
    let cands_hill = crate::policy::generate_candidates_rs(&st_hill, ruid_hill, 32);
    assert!(
        cands_hill
            .iter()
            .any(|c| c.kind == crate::policy::MOVE_RETREAT_KIND && st_hill.map.levels[c.dest_tile as usize] > 0),
        "Genuine uphill retreat onto elevated ridge must remain allowed!"
    );
}

#[test]
fn test_stage5_fix2_bannerman_no_healthy_retreat_and_proactive_row2_centering() {
    // Healthy Bannerman with `perk.inspiring_presence` starts 2 hexes behind 3 engaged frontline allies
    // at (10,16), with enemies engaged at x=15 (and one distant flank enemy at (10,10)).
    // Must NOT emit `move_retreat` (47), MUST emit safe (`dz == 0`) Row-2 centering `move_cover` (15)
    // moving closer to engaged frontline allies (dist==1 pocket + 4-hex Resolve aura), and must NOT flank-drift >4 hexes.
    let payload = json!({
        "w": 24, "h": 24, "round": 2, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 11, 12, 13, 20, 21, 22], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "fac": 1, "x": 10, "y": 16, "hp": 84, "hpMax": 84,
                "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140,
                "fat": 0, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 72, "rsk": 35, "mdef": 14, "rdef": 10, "init": 104,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 5, "pMaxR": 2,
                "hasBan": true, "inspPres": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.impale", 5, 15, 1, 2, 0, 9, 100, 100, 30, 0],
                    ["actives.rally_the_troops", 5, 25, 0, 4, 0, 8, 100, 0, 0, 0]
                ]
            },
            {
                "id": 11, "side": 0, "fac": 1, "x": 14, "y": 15, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 30, "rdef": 15, "init": 95,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0
            },
            {
                "id": 12, "side": 0, "fac": 1, "x": 14, "y": 16, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 30, "rdef": 15, "init": 94,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0
            },
            {
                "id": 13, "side": 0, "fac": 1, "x": 14, "y": 17, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 30, "rdef": 15, "init": 93,
                "dMin": 40, "dMax": 55, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0
            },
            {
                "id": 20, "side": 1, "fac": 2, "x": 15, "y": 15, "hp": 80, "hpMax": 80,
                "bArm": 130, "bArmMax": 130, "hArm": 130, "hArmMax": 130,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 30, "mdef": 15, "rdef": 10, "init": 80,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 21, "side": 1, "fac": 2, "x": 15, "y": 17, "hp": 80, "hpMax": 80,
                "bArm": 130, "bArmMax": 130, "hArm": 130, "hArmMax": 130,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 30, "mdef": 15, "rdef": 10, "init": 79,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 22, "side": 1, "fac": 2, "x": 8, "y": 11, "hp": 45, "hpMax": 80,
                "bArm": 60, "bArmMax": 100, "hArm": 60, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 30, "mdef": 10, "rdef": 10, "init": 78,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 411).expect("parse bannerman");
    let cands = crate::policy::generate_candidates_rs(&st, ruid, 32);
    assert!(
        !cands.iter().any(|c| c.kind == crate::policy::MOVE_RETREAT_KIND),
        "Healthy Bannerman must NOT emit move_retreat! cands={:?}",
        cands
    );
    let front_mid = st.actors[2].tile;
    let start_d = st.map.tile_dist(st.actors[ruid].tile, front_mid);
    let has_safe_center = cands.iter().any(|c| {
        c.kind == 15
            && crate::hex::zoc_count_at(&st, c.dest_tile, 0) == 0
            && st.map.tile_dist(c.dest_tile, front_mid) < start_d
    });
    assert!(
        has_safe_center,
        "Bannerman must get a safe (dz==0) Row-2 move_cover candidate stepping closer to the engaged frontline! cands={:?}",
        cands
    );
    // Ensure Bannerman does not emit non-lethal flank-drift `move_engage` (>4 hexes from frontline anchor) toward enemy 22
    let bad_flank = cands.iter().any(|c| {
        c.kind == crate::policy::MOVE_ENGAGE_KIND
            && st.map.tile_dist(c.dest_tile, front_mid) > 4
    });
    assert!(!bad_flank, "Bannerman must NOT flank-drift >4 hexes from frontline anchor!");
}

#[test]
fn test_stage5_fix3_inspiring_presence_turn_start_plus3_ap_and_live_unbake() {
    // Verify Reforged `perk.inspiring_presence` turn-start +3 AP:
    // - Direct engaged same-faction ally adjacent (`dist==1`) to active Bannerman -> +3 AP (9 -> 12), cleared on turn end;
    // - Indirectly engaged same-faction ally adjacent to Bannerman AND adjacent to an engaged same-faction ally -> +3 AP;
    // - Bannerman himself does NOT self-buff; distance-2 / stunned / fleeing / different-faction ally gets 0;
    // - Live JSON with `inspPres: 1, inspAp: 3, apMax: 12` unbakes cleanly to `ap_max == 9, dynamic_ap_max() == 12`.
    let payload = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": 11, "tq": [10, 11, 12, 13, 14, 20], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "fac": 1, "x": 6, "y": 6, "hp": 80, "hpMax": 80,
                "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140,
                "fat": 0, "fatMax": 110, "ap": 9, "apMax": 9,
                "msk": 70, "rsk": 30, "mdef": 15, "rdef": 10, "init": 100,
                "dMin": 40, "dMax": 50, "mor": 3, "pAp": 5, "pMaxR": 2,
                "hasBan": true, "inspPres": 1, "turnDone": 0
            },
            {
                "id": 11, "side": 0, "fac": 1, "x": 7, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 12, "apMax": 12, "inspAp": 3,
                "msk": 85, "rsk": 30, "mdef": 25, "rdef": 10, "init": 95,
                "dMin": 60, "dMax": 80, "mor": 3, "pAp": 6, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 12, "side": 0, "fac": 1, "x": 6, "y": 7, "hp": 85, "hpMax": 85,
                "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180,
                "fat": 0, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 20, "rdef": 10, "init": 94,
                "dMin": 50, "dMax": 65, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 13, "side": 0, "fac": 1, "x": 4, "y": 6, "hp": 85, "hpMax": 85,
                "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180,
                "fat": 0, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 20, "rdef": 10, "init": 93,
                "dMin": 50, "dMax": 65, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 14, "side": 0, "fac": 3, "x": 7, "y": 5, "hp": 85, "hpMax": 85,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 115, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 15, "rdef": 10, "init": 92,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 20, "side": 1, "fac": 2, "x": 8, "y": 6, "hp": 80, "hpMax": 80,
                "bArm": 130, "bArmMax": 130, "hArm": 130, "hArmMax": 130,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 30, "mdef": 15, "rdef": 10, "init": 80,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (mut st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 412).expect("parse inspiring presence");
    assert_eq!(st.actors[0].inspiring_presence, 1);
    assert!(st.actors[0].has_inspiring_presence_active());
    // Live unbaking check on root actor 11 (apMax=12 with inspAp=3 -> unbaked base ap_max=9, dynamic=12)
    assert_eq!(st.actors[ruid].ap_max, 9, "Live inspAp=3 must unbake cleanly from apMax=12 -> base ap_max=9");
    assert_eq!(st.actors[ruid].inspiring_ap_bonus, 3);
    assert_eq!(st.actors[ruid].dynamic_ap_max(), 12);

    // End turn clears inspiring_ap_bonus -> next turn starts fresh
    st.actors[ruid].is_turn_done = 1;
    st.actors[ruid].turn_started = 1;
    on_actor_turn_end(&mut st, ruid);
    assert_eq!(st.actors[ruid].inspiring_ap_bonus, 0);
    assert_eq!(st.actors[ruid].dynamic_ap_max(), 9);

    let reset_for_start = |b: &mut FlatBattleState, u: usize| {
        b.actors[u].turn_started = 0;
        b.actors[u].is_turn_done = 0;
        b.actors[u].inspiring_ap_bonus = 0;
    };

    // Direct engaged ally 11 (dist==1 to Bannerman 10 AND dist==1 to enemy 20) -> +3 AP
    reset_for_start(&mut st, 1);
    on_actor_turn_start(&mut st, 1);
    assert_eq!(st.actors[1].inspiring_ap_bonus, 3);
    assert_eq!(st.actors[1].ap, 12, "Direct engaged ally adjacent to Bannerman must gain +3 AP (12 AP)");

    // Indirectly engaged ally 12 (dist==1 to Bannerman 10 AND dist==1 to engaged ally 11) -> +3 AP
    assert_eq!(st.map.tile_dist(st.actors[2].tile, st.actors[0].tile), 1);
    assert_eq!(st.map.tile_dist(st.actors[2].tile, st.actors[1].tile), 1);
    reset_for_start(&mut st, 2);
    on_actor_turn_start(&mut st, 2);
    assert_eq!(st.actors[2].inspiring_ap_bonus, 3);
    assert_eq!(st.actors[2].ap, 12, "Ally adjacent to Bannerman and to an engaged same-faction ally must gain +3 AP");

    // Bannerman 10 does NOT self-buff
    reset_for_start(&mut st, 0);
    on_actor_turn_start(&mut st, 0);
    assert_eq!(st.actors[0].inspiring_ap_bonus, 0);
    assert_eq!(st.actors[0].ap, 9, "Bannerman must not self-buff with inspiring_presence");

    // Distance-2 ally 13 gets 0 AP
    reset_for_start(&mut st, 3);
    on_actor_turn_start(&mut st, 3);
    assert_eq!(st.actors[3].inspiring_ap_bonus, 0);
    assert_eq!(st.actors[3].ap, 9);

    // Different-faction ally 14 (fac=3 != 1) gets 0 AP
    reset_for_start(&mut st, 4);
    on_actor_turn_start(&mut st, 4);
    assert_eq!(st.actors[4].inspiring_ap_bonus, 0);
    assert_eq!(st.actors[4].ap, 9);

    // Unequip banner on Bannerman -> banner-gated (1) deactivates, force-enabled (2) stays active
    st.actors[0].flags2 &= !FL2_HAS_BANNER;
    assert!(!st.actors[0].has_inspiring_presence_active());
    reset_for_start(&mut st, 1);
    on_actor_turn_start(&mut st, 1);
    assert_eq!(st.actors[1].inspiring_ap_bonus, 0);
    assert_eq!(st.actors[1].ap, 9);

    st.actors[0].inspiring_presence = 2;
    assert!(st.actors[0].has_inspiring_presence_active());
    reset_for_start(&mut st, 1);
    on_actor_turn_start(&mut st, 1);
    assert_eq!(st.actors[1].inspiring_ap_bonus, 3);
    assert_eq!(st.actors[1].ap, 12);
}

#[test]
fn test_stage5_fix4_overwhelming_mopup_tightens_recover_and_unlocks_high_ground() {
    // 6 living allies on high ground (lvl=1) vs 2 remaining active Goblin archers on flat ground (lvl=0),
    // root actor healthy at 65% fatigue, my_zoc == 0.
    // - At Round 5 (strict overwhelming mop-up): standard `recover` (kind=2) at 65% fat is suppressed
    //   (still allowed at 90% fat!), and downhill `move_engage`/`step_and_attack` onto lvl=0 IS allowed!
    // - At Round 2 with 6 active foes (normal early/mid high-ground defense): `recover` at 65% fat IS allowed
    //   and downhill charges off high ground remain strictly locked!
    let make_payload = |round: i32, fat: i32, extra_foes: bool| -> String {
        let mut actors = vec![
            json!({
                "id": 10, "side": 0, "x": 10, "y": 10, "hp": 90, "hpMax": 90,
                "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180,
                "fat": fat, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 80, "rsk": 30, "mdef": 25, "rdef": 10, "init": 100,
                "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 30, 0],
                    ["actives.recover", 9, 0, 0, 0, 0, 8, 100, 0, 0, 0]
                ]
            }),
            json!({"id": 11, "side": 0, "x": 10, "y": 11, "hp": 90, "hpMax": 90, "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180, "fat": 20, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 30, "mdef": 25, "rdef": 10, "init": 98, "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}),
            json!({"id": 12, "side": 0, "x": 10, "y": 12, "hp": 90, "hpMax": 90, "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180, "fat": 20, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 30, "mdef": 25, "rdef": 10, "init": 97, "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}),
            json!({"id": 13, "side": 0, "x": 9, "y": 10, "hp": 90, "hpMax": 90, "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180, "fat": 20, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 30, "mdef": 25, "rdef": 10, "init": 96, "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}),
            json!({"id": 14, "side": 0, "x": 9, "y": 11, "hp": 90, "hpMax": 90, "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180, "fat": 20, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 30, "mdef": 25, "rdef": 10, "init": 95, "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}),
            json!({"id": 15, "side": 0, "x": 9, "y": 12, "hp": 90, "hpMax": 90, "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180, "fat": 20, "fatMax": 100, "ap": 9, "apMax": 9, "msk": 80, "rsk": 30, "mdef": 25, "rdef": 10, "init": 94, "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0}),
            json!({"id": 20, "side": 1, "x": 13, "y": 10, "hp": 50, "hpMax": 50, "bArm": 30, "bArmMax": 30, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 90, "ap": 9, "apMax": 9, "msk": 55, "rsk": 70, "mdef": 12, "rdef": 15, "init": 110, "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 6, "isRng": true, "ammo": 8, "turnDone": 0}),
            json!({"id": 21, "side": 1, "x": 13, "y": 11, "hp": 50, "hpMax": 50, "bArm": 30, "bArmMax": 30, "hArm": 30, "hArmMax": 30, "fat": 0, "fatMax": 90, "ap": 9, "apMax": 9, "msk": 55, "rsk": 70, "mdef": 12, "rdef": 15, "init": 109, "dMin": 25, "dMax": 35, "mor": 3, "pAp": 4, "pMaxR": 6, "isRng": true, "ammo": 8, "turnDone": 0}),
        ];
        if extra_foes {
            // Make foes melee so `holding_hg_c` is active on early-game Round 2 (n_ranged_foes == 0)
            actors[6]["isRng"] = json!(false);
            actors[6]["pMaxR"] = json!(1);
            actors[7]["isRng"] = json!(false);
            actors[7]["pMaxR"] = json!(1);
            for k in 0..4 {
                actors.push(json!({
                    "id": 22 + k, "side": 1, "x": 13, "y": 9 + k, "hp": 80, "hpMax": 80,
                    "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                    "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                    "msk": 65, "rsk": 30, "mdef": 15, "rdef": 10, "init": 85 - k,
                    "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
                }));
            }
        }
        let mut tiles = Vec::new();
        for x in 9..=10 {
            for y in 10..=12 {
                tiles.push(json!([x, y, 1, 0, 0]));
            }
        }
        json!({
            "w": 20, "h": 20, "round": round, "night": false, "oath": 0,
            "rootId": 10, "tq": [10, 11, 20], "tiles": tiles, "actors": actors
        })
        .to_string()
    };

    // Case A: Round 5 strict overwhelming mop-up at 65% fat -> NO priority recover (`prio >= 80`), YES downhill pursuit!
    let (st_mop, ruid_mop, _) = parse_live_public_json_with_skill_maps(&make_payload(5, 65, false), 413).expect("parse mopup");
    let cands_mop_6 = crate::policy::generate_candidates_rs(&st_mop, ruid_mop, 6);
    assert!(
        !cands_mop_6.iter().any(|c| c.kind == 2),
        "Overwhelming mop-up at 65% fat must suppress non-emergency Recover! cands={:?}",
        cands_mop_6
    );
    let cands_mop_32 = crate::policy::generate_candidates_rs(&st_mop, ruid_mop, 32);
    assert!(
        cands_mop_32.iter().any(|c| (c.kind == crate::policy::MOVE_ENGAGE_KIND || c.kind == crate::policy::STEP_AND_ATTACK_KIND) && st_mop.map.levels[c.dest_tile as usize] == 0),
        "Overwhelming mop-up must unlock downhill pursuit off high ground! cands={:?}",
        cands_mop_32
    );

    // Case B: Round 5 overwhelming mop-up at 90% fat -> exhausted actor STILL allowed to Recover!
    let (st_exh, ruid_exh, _) = parse_live_public_json_with_skill_maps(&make_payload(5, 90, false), 414).expect("parse exhausted");
    let cands_exh = crate::policy::generate_candidates_rs(&st_exh, ruid_exh, 6);
    assert!(
        cands_exh.iter().any(|c| c.kind == 2),
        "Exhausted (>=85% fat) actor must still be allowed to Recover even during mop-up!"
    );

    // Case C: Round 2 normal high-ground defense (6 vs 6 active foes) -> Recover at 65% fat IS preserved AND downhill charge remains locked!
    let (st_early, ruid_early, _) = parse_live_public_json_with_skill_maps(&make_payload(2, 65, true), 415).expect("parse early hg");
    let cands_early = crate::policy::generate_candidates_rs(&st_early, ruid_early, 6);
    assert!(
        cands_early.iter().any(|c| c.kind == 2),
        "Early-game non-mop-up Recover at 65% fat must remain untouched!"
    );
    let cands_early_32 = crate::policy::generate_candidates_rs(&st_early, ruid_early, 32);
    assert!(
        !cands_early_32.iter().any(|c| c.kind == crate::policy::MOVE_ENGAGE_KIND && st_early.map.levels[c.dest_tile as usize] == 0),
        "Early-game high-ground defense must NOT be weakened — downhill move_engage must stay locked! cands={:?}",
        cands_early_32
    );
}

#[test]
fn test_scheme_a_1_base_materialization_attack_move_and_mentor_skip() {
    // Case A: Melee fighter adjacent to enemy -> `probe_regime_base_action` materializes primary attack (kind=17) with exact slot & target.
    let payload_atk = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 20], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "x": 6, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 180, "bArmMax": 180, "hArm": 180, "hArmMax": 180,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 30, "mdef": 25, "rdef": 10, "init": 100,
                "dMin": 50, "dMax": 65, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 30, 0]]
            },
            {
                "id": 20, "side": 1, "x": 7, "y": 6, "hp": 80, "hpMax": 80,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 30, "mdef": 10, "rdef": 10, "init": 80,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_atk, ruid_atk, smaps_atk) = parse_live_public_json_with_skill_maps(&payload_atk, 501).expect("parse atk");
    let mat_atk = crate::policy::probe_regime_base_action(&st_atk, ruid_atk, 0)
        .expect("Adjacent melee regime step must materialize into concrete primary attack");
    assert_eq!(mat_atk.kind, crate::policy::ATTACK_PRIMARY_KIND);
    assert_eq!(mat_atk.target_uid, 1);
    assert_eq!(
        smaps_atk[ruid_atk].resolve_selected_skill_id(&st_atk.actors[ruid_atk], &mat_atk),
        "actives.slash"
    );

    // Case B: Pale Mentor must NOT be materialized (always returns None -> stays on Mentor / Squirrel Plan A).
    let mut b_m = make_flat_state(502);
    let m_uid = add_actor(&mut b_m, 0, 5, 5);
    b_m.actors[m_uid].flags |= FL_CHIEF;
    b_m.actors[m_uid].skills |= SK_BGP_RAISE | SK_SUMMON_SKEL;
    let _e_uid = add_actor(&mut b_m, 1, 9, 5);
    assert!(
        crate::policy::probe_regime_base_action(&b_m, m_uid, 0).is_none(),
        "Pale Mentor must NOT be base-materialized"
    );

    // Case C: `decide_plan_b_on_state` preserves `override_active == false` when materializing `base (kind=0)`.
    let cfg = crate::plan_b_eval::PlanBDecisionConfig {
        budget_ms: 40,
        max_sims: 24,
        n_beliefs: 4,
        mode_macro: false,
        rng_seed: 50101,
        ranker_ready: false,
        use_internal_nn_priors: false,
        scale_dynamic_budget: false,
        ..Default::default()
    };
    let dec = crate::plan_b_eval::decide_plan_b_on_state(&st_atk, ruid_atk, &cfg);
    if !dec.override_active && dec.best_cand.kind == 0 {
        assert!(dec.base_materialized, "Non-override base fallback on standard attack must set base_materialized=true");
        let mc = dec.materialized_cand.expect("materialized_cand must be Some");
        assert_eq!(mc.kind, crate::policy::ATTACK_PRIMARY_KIND);
    }
}

#[test]
fn test_scheme_a_2_same_turn_follow_up_and_park_after_move() {
    // Healthy 1H Shieldbearer at (6,6) facing an active enemy 2 hexes away at (8,6) (Round 3).
    // Step 1 moves 1 hex to (7,6) (2 AP spent -> 7 AP remaining) -> same-turn follow_up must be extracted
    // as a concrete non-move action (e.g. `attack_primary` or `shieldwall`) AND `park_after_move == true`!
    let payload = json!({
        "w": 16, "h": 16, "round": 3, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 20], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "x": 6, "y": 6, "hp": 95, "hpMax": 95,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 85, "rsk": 30, "mdef": 35, "rdef": 20, "init": 100,
                "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0,
                "skSlots": [
                    ["actives.slash", 4, 10, 1, 1, 0, 9, 100, 100, 30, 0],
                    ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
                ]
            },
            {
                "id": 20, "side": 1, "x": 8, "y": 6, "hp": 80, "hpMax": 80,
                "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 60, "rsk": 30, "mdef": 10, "rdef": 10, "init": 80,
                "dMin": 30, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 502).expect("parse follow_up");
    let cfg = crate::plan_b_eval::PlanBDecisionConfig {
        budget_ms: 60,
        max_sims: 48,
        n_beliefs: 4,
        mode_macro: false,
        rng_seed: 50201,
        ranker_ready: false,
        use_internal_nn_priors: false,
        scale_dynamic_budget: false,
        ..Default::default()
    };
    let dec = crate::plan_b_eval::decide_plan_b_on_state(&st, ruid, &cfg);
    let eff = dec.materialized_cand.unwrap_or(dec.best_cand);
    assert_ne!(eff.kind, 0, "Root decision must resolve to a concrete action (override or base_materialized)");
    if crate::plan_b_eval::is_pure_move_cand_kind(eff.kind) {
        assert!(
            dec.follow_up.is_some(),
            "Pure move with 7 AP left must produce a same-turn follow_up! eff={:?} ov={} mat={} park={}",
            eff,
            dec.override_active,
            dec.base_materialized,
            dec.park_after_move
        );
        let (fc, _, _) = dec.follow_up.unwrap();
        assert!(
            crate::plan_b_eval::is_safe_same_turn_followup_kind(fc.kind),
            "Follow-up kind {} must be a safe non-move same-turn action",
            fc.kind
        );
        assert!(dec.park_after_move, "Pure move followed by in-place action must set park_after_move=true");
    } else if eff.kind == crate::policy::STEP_AND_ATTACK_KIND {
        // Step-and-attack leaves 3 AP (9 - 2 - 4 = 3) -> if another non-move follow_up exists it must be safe!
        if let Some((fc, _, _)) = dec.follow_up {
            assert!(crate::plan_b_eval::is_safe_same_turn_followup_kind(fc.kind));
        }
    }

    // Verify stance materialization kind IDs map to exact wire names (regression guard against swapped kind IDs).
    let payload_sw = json!({
        "w": 16, "h": 16, "round": 2, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 20, 21], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "x": 6, "y": 6, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 0, "fatMax": 120, "ap": 4, "apMax": 9,
                "msk": 60, "rsk": 30, "mdef": 30, "rdef": 20, "init": 90,
                "dMin": 20, "dMax": 25, "mor": 3, "pAp": 5, "pMaxR": 1, "hasSh": true, "turnDone": 0,
                "skSlots": [
                    ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]
                ]
            },
            {
                "id": 20, "side": 1, "x": 7, "y": 6, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 85,
                "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 21, "side": 1, "x": 6, "y": 7, "hp": 100, "hpMax": 100,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 20, "rdef": 10, "init": 84,
                "dMin": 45, "dMax": 60, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_sw, ruid_sw, _) = parse_live_public_json_with_skill_maps(&payload_sw, 504).expect("parse sw");
    let mat_sw = crate::policy::probe_regime_base_action(&st_sw, ruid_sw, 0)
        .expect("4-AP adjacent shieldbearer with only Shieldwall must materialize Shieldwall");
    assert_eq!(mat_sw.kind, 5, "Shieldwall must materialize to kind=5 (shieldwall), got {:?}", mat_sw);
    assert_eq!(crate::policy::atomic_kind_name(mat_sw.kind), "shieldwall");

    // Verify unloaded Crossbowman materializes `actives.reload_bolt` (RELOAD_KIND=58) even when reload consumes 1 ammo!
    let payload_rl = json!({
        "w": 16, "h": 16, "round": 1, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 20], "tiles": [],
        "actors": [
            {
                "id": 10, "side": 0, "x": 6, "y": 6, "hp": 70, "hpMax": 70,
                "bArm": 115, "bArmMax": 115, "hArm": 115, "hArmMax": 115,
                "fat": 4, "fatMax": 110, "ap": 6, "apMax": 9,
                "msk": 55, "rsk": 82, "mdef": 10, "rdef": 15, "init": 95,
                "dMin": 50, "dMax": 70, "mor": 3, "pAp": 3, "pMaxR": 6,
                "isRng": true, "isXbow": true, "isLoad": false, "ammo": 10, "turnDone": 0,
                "skSlots": [
                    ["actives.reload_bolt", 4, 15, 0, 0, 0, 8, 100, 0, 0, 0],
                    ["actives.shoot_bolt", 3, 4, 1, 6, 15, 5, 100, 0, 100, 137]
                ]
            },
            {
                "id": 20, "side": 1, "x": 10, "y": 6, "hp": 80, "hpMax": 80,
                "bArm": 140, "bArmMax": 140, "hArm": 140, "hArmMax": 140,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 30, "mdef": 15, "rdef": 10, "init": 80,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st_rl, ruid_rl, smaps_rl) = parse_live_public_json_with_skill_maps(&payload_rl, 508).expect("parse reload");
    let mat_rl = crate::policy::probe_regime_base_action(&st_rl, ruid_rl, 0)
        .expect("Unloaded Crossbowman with 6 AP and ammo=10 must materialize reload_bolt");
    assert_eq!(mat_rl.kind, crate::policy::RELOAD_KIND, "Expected RELOAD_KIND (58), got {:?}", mat_rl);
    assert_eq!(
        smaps_rl[ruid_rl].resolve_selected_skill_id(&st_rl.actors[ruid_rl], &mat_rl),
        "actives.reload_bolt"
    );
}

#[test]
fn test_scheme_a_3_turn_prev_tiles_forbids_aba_pure_move_bounce() {
    // Reproduces AncientMid R3 1H Cleaver: moved from (13,17) -> (12,18) with 7 AP remaining (`turnPrevTiles: [[13,17]]`).
    // Neither `generate_candidates_rs` nor `probe_regime_base_action` may bounce back onto (13,17) via pure move!
    let payload = json!({
        "w": 24, "h": 24, "round": 3, "night": false, "oath": 0,
        "rootId": 10, "tq": [10, 11, 20, 21], "tiles": [],
        "turnPrevTiles": [[13, 17]],
        "actors": [
            {
                "id": 10, "side": 0, "x": 12, "y": 18, "hp": 85, "hpMax": 85,
                "bArm": 150, "bArmMax": 150, "hArm": 150, "hArmMax": 150,
                "fat": 10, "fatMax": 120, "ap": 7, "apMax": 9,
                "msk": 84, "rsk": 35, "mdef": 22, "rdef": 10, "init": 110,
                "dMin": 45, "dMax": 65, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0,
                "skSlots": [["actives.cleave", 4, 12, 1, 1, 0, 9, 100, 100, 30, 0]]
            },
            {
                "id": 11, "side": 0, "x": 14, "y": 17, "hp": 90, "hpMax": 90,
                "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                "fat": 10, "fatMax": 120, "ap": 9, "apMax": 9,
                "msk": 75, "rsk": 30, "mdef": 35, "rdef": 20, "init": 95,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0
            },
            {
                "id": 20, "side": 1, "x": 14, "y": 16, "hp": 70, "hpMax": 70,
                "bArm": 130, "bArmMax": 130, "hArm": 130, "hArmMax": 130,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 30, "mdef": 20, "rdef": 15, "init": 80,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            },
            {
                "id": 21, "side": 1, "x": 15, "y": 17, "hp": 70, "hpMax": 70,
                "bArm": 130, "bArmMax": 130, "hArm": 130, "hArmMax": 130,
                "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                "msk": 65, "rsk": 30, "mdef": 20, "rdef": 15, "init": 79,
                "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
            }
        ]
    })
    .to_string();
    let (st, ruid, _) = parse_live_public_json_with_skill_maps(&payload, 503).expect("parse turnPrevTiles");
    let prev_t = (13usize * 24 + 17) as i16;
    assert!(st.is_root_turn_prev_tile(ruid, prev_t), "Root turnPrevTiles (13,17) must be parsed and active");
    let cands = crate::policy::generate_candidates_rs(&st, ruid, 32);
    assert!(
        !cands.iter().any(|c| crate::plan_b_eval::is_pure_move_cand_kind(c.kind) && c.dest_tile == prev_t),
        "Pure-move candidates must NEVER bounce back onto turnPrevTiles (13,17)! cands={:?}",
        cands
    );
    if let Some(mc) = crate::policy::probe_regime_base_action(&st, ruid, 0) {
        if crate::plan_b_eval::is_pure_move_cand_kind(mc.kind) {
            assert_ne!(mc.dest_tile, prev_t, "Materialized base move must NEVER bounce back onto turnPrevTiles (13,17)!");
        }
    }
}

#[test]
fn test_scheme_a_4_active_stance_forbids_self_breaking_move() {
    // Reproduces LIV_01 R1 Spear Shieldbearer: casts `actives.spearwall` at (13,17) (d=2, 9 AP -> 5 AP),
    // then must NEVER walk into melee contact (which immediately cancels Spearwall/Shieldwall/Riposte)!
    let make_spw_payload = |ap: i32, has_spw_eff: bool| {
        json!({
            "w": 24, "h": 24, "round": 1, "night": false, "oath": 0,
            "rootId": 10, "tq": [10, 20, 21], "tiles": [],
            "actors": [
                {
                    "id": 10, "side": 0, "x": 13, "y": 17, "hp": 90, "hpMax": 90,
                    "bArm": 200, "bArmMax": 200, "hArm": 200, "hArmMax": 200,
                    "fat": 0, "fatMax": 120, "ap": ap, "apMax": 9,
                    "msk": 75, "rsk": 30, "mdef": 35, "rdef": 20, "init": 95,
                    "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "hasSh": true, "turnDone": 0,
                    "isSpw": has_spw_eff,
                    "skSlots": [
                        ["actives.thrust", 4, 10, 1, 1, 0, 9, 100, 100, 30, 0],
                        ["actives.spearwall", 4, 30, 0, 0, 0, 8, 100, 0, 0, 0]
                    ]
                },
                {
                    "id": 20, "side": 1, "x": 15, "y": 17, "hp": 80, "hpMax": 80,
                    "bArm": 140, "bArmMax": 140, "hArm": 140, "hArmMax": 140,
                    "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                    "msk": 65, "rsk": 30, "mdef": 15, "rdef": 10, "init": 80,
                    "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
                },
                {
                    "id": 21, "side": 1, "x": 15, "y": 18, "hp": 80, "hpMax": 80,
                    "bArm": 140, "bArmMax": 140, "hArm": 140, "hArmMax": 140,
                    "fat": 0, "fatMax": 100, "ap": 9, "apMax": 9,
                    "msk": 65, "rsk": 30, "mdef": 15, "rdef": 10, "init": 79,
                    "dMin": 35, "dMax": 45, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
                }
            ]
        })
        .to_string()
    };

    // Case A: Already in `EFF_SPEARWALL` with 5 AP left -> ZERO move / step_and_attack candidates AND `probe_regime_base_action` holds position!
    let (st_active, ruid_active, _) = parse_live_public_json_with_skill_maps(&make_spw_payload(5, true), 505).expect("parse active spw");
    assert_ne!(st_active.actors[ruid_active].effects & EFF_SPEARWALL, 0, "Live spearwall flag must set EFF_SPEARWALL");
    let cands_active = crate::policy::generate_candidates_rs(&st_active, ruid_active, 32);
    assert!(
        !cands_active.iter().any(|c| crate::plan_b_eval::is_pure_move_cand_kind(c.kind) || c.kind == crate::policy::STEP_AND_ATTACK_KIND),
        "Active Spearwall must NEVER generate walking or step_and_attack candidates! cands={:?}",
        cands_active
    );
    let mat_active = crate::policy::probe_regime_base_action(&st_active, ruid_active, 0)
        .expect("Active Spearwall with 5 AP and no melee threat must hold_pass cleanly");
    assert_eq!(
        mat_active.kind,
        crate::policy::HOLD_PASS_KIND,
        "Active Spearwall with 5 AP must hold_pass (57) instead of walking! got {:?}",
        mat_active
    );

    // Case B: Same lock holds for active `EFF_SHIELDWALL` and `EFF_RIPOSTE`
    for &(eff_bit, label) in &[(EFF_SHIELDWALL, "shieldwall"), (EFF_RIPOSTE, "riposte")] {
        let mut st_eff = st_active.fast_clone(506);
        st_eff.actors[ruid_active].effects = eff_bit;
        let cands_e = crate::policy::generate_candidates_rs(&st_eff, ruid_active, 32);
        assert!(
            !cands_e.iter().any(|c| crate::plan_b_eval::is_pure_move_cand_kind(c.kind) || c.kind == crate::policy::STEP_AND_ATTACK_KIND),
            "Active {} must NEVER generate walking or step_and_attack candidates!",
            label
        );
        if let Some(mc_e) = crate::policy::probe_regime_base_action(&st_eff, ruid_active, 0) {
            assert!(
                !crate::plan_b_eval::is_pure_move_cand_kind(mc_e.kind),
                "Active {} must NEVER materialize a walk! got {:?}",
                label,
                mc_e
            );
        }
    }

    // Case C: At 9 AP before casting Spearwall, `decide_plan_b_on_state` choosing Spearwall emits `hold_pass` follow-up (never a self-breaking walk!)
    let (st_pre, ruid_pre, _) = parse_live_public_json_with_skill_maps(&make_spw_payload(9, false), 507).expect("parse pre spw");
    let mat_pre = crate::policy::probe_regime_base_action(&st_pre, ruid_pre, 0)
        .expect("9-AP Spear Shieldbearer at d=2 vs 2 foes must materialize Spearwall");
    assert_eq!(mat_pre.kind, 35, "Expected spearwall (kind=35), got {:?}", mat_pre);
}

#[test]
fn test_scheme_a_5_spearwall_smart_enemy_avoidance_and_humanoid_gate() {
    // Case A: Disciplined humanoid enemy (Noble Footman) with a Spearwall player directly ahead at (6,6)
    // and an un-spearwalled ally at (6,8) must route AROUND the Spearwall (adj_hostile_spearwall_count == 0)
    // in BOTH `step_actor_regime` and `generate_enemy_bc_cands`!
    let mut b = make_flat_state(510);
    let spw_u = add_actor(&mut b, 0, 6, 6);
    b.actors[spw_u].effects |= EFF_SPEARWALL;
    b.actors[spw_u].skills |= SK_PRIMARY_MELEE | SK_SPEARWALL;
    let ally_u = add_actor(&mut b, 0, 6, 8);
    b.actors[ally_u].skills |= SK_PRIMARY_MELEE;
    let noble_u = add_actor(&mut b, 1, 8, 7);
    b.actors[noble_u].skills |= SK_PRIMARY_MELEE;
    b.actors[noble_u].ap = 9;
    b.actors[noble_u].ap_max = 9;

    let mut b_reg = b.fast_clone(511);
    let r_reg = crate::policy::step_actor_regime(&mut b_reg, noble_u, crate::policy::REGIME_ENEMY_AGGRO);
    assert_eq!(r_reg, 1, "Noble Footman must move rather than freeze");
    assert_eq!(
        crate::policy::adj_hostile_spearwall_count(&b_reg, b_reg.actors[noble_u].tile, 1),
        0,
        "Disciplined humanoid enemy must route AROUND active Spearwall in step_actor_regime! tile={}",
        b_reg.actors[noble_u].tile
    );

    let (ebc_cands, n_ebc) = crate::enemy_bc::generate_enemy_bc_cands(&b, noble_u);
    let adv_c = (0..n_ebc)
        .map(|i| ebc_cands[i])
        .find(|c| c.act_type == crate::enemy_bc::EACT_MOVE_ADVANCE)
        .expect("Noble Footman must have EACT_MOVE_ADV candidate");
    assert_eq!(
        crate::policy::adj_hostile_spearwall_count(&b, adv_c.dest_tile, 1),
        0,
        "Disciplined humanoid enemy EBC advance must route AROUND active Spearwall! dest={}",
        adv_c.dest_tile
    );

    // Case B: Mindless Zombie (FL_UNDEAD && !FL_SKELETON) STILL classifies as a rusher and walks straight toward Spearwall!
    let mut b_zom = make_flat_state(512);
    let z_spw = add_actor(&mut b_zom, 0, 6, 6);
    b_zom.actors[z_spw].effects |= EFF_SPEARWALL;
    b_zom.actors[z_spw].skills |= SK_PRIMARY_MELEE | SK_SPEARWALL;
    let zom_u = add_actor(&mut b_zom, 1, 8, 6);
    b_zom.actors[zom_u].flags |= FL_UNDEAD;
    b_zom.actors[zom_u].skills |= SK_PRIMARY_MELEE;
    assert!(crate::policy::is_spearwall_rusher_rs(&b_zom.actors[zom_u]));
    assert!(!crate::policy::is_spearwall_rusher_rs(&b.actors[noble_u]));

    // Case C: 4-man player company on open flat ground vs 3 Noble Footmen -> Spear Shieldbearer must NOT waste R1 `base` on Spearwall,
    // whereas the SAME 4-man company facing Zombies DOES auto-cast `base` Spearwall!
    let mut b_hum = make_flat_state(513);
    b_hum.round = 1;
    let sp = add_actor(&mut b_hum, 0, 6, 6);
    b_hum.actors[sp].flags |= FL_HAS_SHIELD;
    b_hum.actors[sp].skills |= SK_PRIMARY_MELEE | SK_SPEARWALL | SK_SHIELDWALL;
    let _a1 = add_actor(&mut b_hum, 0, 6, 7);
    let _a2 = add_actor(&mut b_hum, 0, 6, 8);
    let _a3 = add_actor(&mut b_hum, 0, 5, 7);
    let _e1 = add_actor(&mut b_hum, 1, 8, 6);
    let _e2 = add_actor(&mut b_hum, 1, 8, 7);
    let _e3 = add_actor(&mut b_hum, 1, 8, 8);
    let mat_hum = crate::policy::probe_regime_base_action(&b_hum, sp, 0);
    assert!(
        mat_hum.map_or(true, |c| c.kind != 35),
        "Open-field 4-man squad vs disciplined humanoids must NOT auto-cast base Spearwall! got {:?}",
        mat_hum
    );

    let mut b_rush = b_hum.fast_clone(514);
    b_rush.actors[_e1].flags |= FL_UNDEAD;
    b_rush.actors[_e2].flags |= FL_UNDEAD;
    b_rush.actors[_e3].flags |= FL_UNDEAD;
    let mat_rush = crate::policy::probe_regime_base_action(&b_rush, sp, 0)
        .expect("4-man squad vs Zombies at d=2 must still auto-cast base Spearwall");
    assert_eq!(mat_rush.kind, 35, "Expected base Spearwall (35) vs Zombies, got {:?}", mat_rush);
}

#[test]
fn test_scheme_a_6_ranged_dynamic_enemy_reachability_positioning() {
    // Case A: Crossbowman at (6,6) with 2 AP left after shoot+reload, facing a slow 7-AP Zombie at (11,6) (dist=5, max 3 steps -> cannot reach adjacent!).
    // Must NOT retreat backward to dist=6 just to chase max range!
    let mut b_slow = make_flat_state(520);
    b_slow.round = 2;
    let xb = add_actor(&mut b_slow, 0, 6, 6);
    b_slow.actors[xb].flags |= FL_IS_RANGED | FL_IS_XBOW | FL_IS_LOADED;
    b_slow.actors[xb].skills |= SK_PRIMARY_RANGED | SK_RELOAD;
    b_slow.actors[xb].ap = 2;
    b_slow.actors[xb].ap_max = 9;
    b_slow.actors[xb].pri_ap = 3;
    b_slow.actors[xb].pri_min_r = 1;
    b_slow.actors[xb].pri_max_r = 6;
    b_slow.actors[xb].ideal_range = 6;
    b_slow.actors[xb].ammo = 10;
    b_slow.actors[xb].ammo_max = 10;
    let zom = add_actor(&mut b_slow, 1, 11, 6); // dist=5, 7-AP Zombie (max 3 steps -> stops at dist=2, cannot pin!)
    b_slow.actors[zom].flags |= FL_UNDEAD;
    b_slow.actors[zom].ap = 7;
    b_slow.actors[zom].ap_max = 7;
    let tm_slow = crate::policy::RangedPinThreatMap::compute(&b_slow, xb, &[zom]);
    assert!(
        !tm_slow.any_threat(b_slow.actors[xb].tile),
        "7-AP Zombie at dist=5 cannot reach adjacent next move -> tile must be safe!"
    );
    let mat_slow = crate::policy::probe_regime_base_action(&b_slow, xb, 0);
    assert!(
        mat_slow.map_or(true, |c| !crate::plan_b_eval::is_pure_move_cand_kind(c.kind)),
        "Safe Crossbowman with 2 AP in firing range must NOT drift backward to dist=6! got {:?}",
        mat_slow
    );

    // Case B: Crossbowman at (6,6) facing a ZoC-pinned Noble Footman at (9,6) (dist=3, pinned by our Shieldbearer at (8,6)!)
    // Because the Noble is locked in ZoC, `RangedPinThreatMap` sees zero pin threat at (6,6) -> NO unnecessary move_retreat!
    let mut b_pin = b_slow.fast_clone(521);
    b_pin.actors[xb].ap = 9;
    b_pin.actors[zom].flags &= !FL_UNDEAD;
    b_pin.actors[zom].ap = 9;
    b_pin.actors[zom].ap_max = 9;
    let old_zt = b_pin.actors[zom].tile;
    let new_zt = (9usize * b_pin.map.height + 6) as i16;
    b_pin.occ_actor[old_zt as usize] = -1;
    b_pin.occ_actor[new_zt as usize] = zom as i16;
    b_pin.actors[zom].tile = new_zt;
    let sh = add_actor(&mut b_pin, 0, 8, 6); // Pins the Noble at (9,6)!
    b_pin.actors[sh].flags |= FL_HAS_SHIELD;
    let tm_pin = crate::policy::RangedPinThreatMap::compute(&b_pin, xb, &[zom]);
    assert!(
        !tm_pin.any_threat(b_pin.actors[xb].tile),
        "ZoC-pinned Noble at dist=3 without Footwork cannot walk off frontline to pin Crossbowman at dist=3!"
    );
    let cands_pin = crate::policy::generate_candidates_rs(&b_pin, xb, 32);
    assert!(
        !cands_pin.iter().any(|c| c.kind == crate::policy::MOVE_RETREAT_KIND),
        "Safe Crossbowman behind ZoC-pinned Noble must NOT generate useless move_retreat! cands={:?}",
        cands_pin
    );

    // Case C: High-mobility 12-AP Direwolf at (11,6) (dist=5, unpinned!) CAN walk 5 hexes (10 AP) to pin (6,6)!
    // Dynamic reachability MUST detect threat at (6,6) AND generate a protective move_retreat!
    let mut b_wolf = b_slow.fast_clone(522);
    b_wolf.actors[xb].ap = 9;
    b_wolf.actors[zom].flags = (b_wolf.actors[zom].flags & !FL_UNDEAD) | FL_BEAST;
    b_wolf.actors[zom].ap = 12;
    b_wolf.actors[zom].ap_max = 12;
    let tm_wolf = crate::policy::RangedPinThreatMap::compute(&b_wolf, xb, &[zom]);
    assert!(
        tm_wolf.unacted(b_wolf.actors[xb].tile) >= 1,
        "Unpinned 12-AP Direwolf at dist=5 MUST register as next-move pin threat at (6,6)!"
    );
    let cands_wolf = crate::policy::generate_candidates_rs(&b_wolf, xb, 32);
    assert!(
        cands_wolf.iter().any(|c| c.kind == crate::policy::MOVE_RETREAT_KIND),
        "Crossbowman threatened by 12-AP Direwolf at dist=5 MUST generate move_retreat! cands={:?}",
        cands_wolf
    );
}

#[test]
fn test_scheme_a_7_shieldwall_suppressed_in_mopup_and_shared_softer_ally() {
    // Case A: Overwhelming 8 vs 1 endgame mop-up (Round 6, healthy mdef=45 shieldbearer adjacent to last foe)
    // -> `is_low_value_shieldwall_rs == true`, NO Shieldwall candidate (`kind=5`) and NO base Shieldwall!
    let mut b_mop = make_flat_state(530);
    b_mop.round = 6;
    let sh = add_actor(&mut b_mop, 0, 6, 6);
    b_mop.actors[sh].flags |= FL_HAS_SHIELD;
    b_mop.actors[sh].sh_cond = 32;
    b_mop.actors[sh].skills |= SK_PRIMARY_MELEE | SK_SHIELDWALL;
    b_mop.actors[sh].mdef = 45;
    b_mop.actors[sh].hp = 100;
    b_mop.actors[sh].hp_max = 110;
    for &(ax, ay) in &[(5, 6), (5, 7), (6, 7), (7, 7), (4, 6), (4, 7), (5, 5)] {
        let au = add_actor(&mut b_mop, 0, ax, ay);
        b_mop.actors[au].mdef = 20;
    }
    let foe = add_actor(&mut b_mop, 1, 7, 6);
    assert!(crate::policy::is_low_value_shieldwall_rs(&b_mop, sh, &[foe], 1));
    let cands_mop = crate::policy::generate_candidates_rs(&b_mop, sh, 32);
    assert!(
        !cands_mop.iter().any(|c| c.kind == 5),
        "8v1 healthy endgame mop-up must NOT generate Shieldwall (kind=5)! cands={:?}",
        cands_mop
    );

    // Case B: Mid-game (Round 2, 4 vs 4) shieldbearer — EVEN WHEN WOUNDED (35/100 HP) and moderate MDef (25 vs 5) —
    // sharing its sole adjacent foe with a noticeably softer ally (ally_mdef + 15 <= my_mdef) -> prefers attack/CC over Shieldwall!
    let mut b_sh = make_flat_state(531);
    b_sh.round = 2;
    let tank = add_actor(&mut b_sh, 0, 6, 6);
    b_sh.actors[tank].flags |= FL_HAS_SHIELD;
    b_sh.actors[tank].sh_cond = 32;
    b_sh.actors[tank].skills |= SK_PRIMARY_MELEE | SK_SHIELDWALL;
    b_sh.actors[tank].mdef = 25;
    b_sh.actors[tank].r1_mdef_unbaked = 25.0;
    b_sh.actors[tank].hp = 35;
    b_sh.actors[tank].hp_max = 100;
    let soft = add_actor(&mut b_sh, 0, 7, 7);
    b_sh.actors[soft].mdef = 5;
    b_sh.actors[soft].r1_mdef_unbaked = 5.0;
    let _a3 = add_actor(&mut b_sh, 0, 5, 6);
    let _a4 = add_actor(&mut b_sh, 0, 5, 7);
    let e1 = add_actor(&mut b_sh, 1, 7, 6); // adjacent to BOTH tank (6,6) and soft (7,7)!
    let e2 = add_actor(&mut b_sh, 1, 10, 6);
    let e3 = add_actor(&mut b_sh, 1, 10, 7);
    let e4 = add_actor(&mut b_sh, 1, 10, 8);
    assert!(crate::policy::is_low_value_shieldwall_rs(&b_sh, tank, &[e1, e2, e3, e4], 1));
    let cands_sh = crate::policy::generate_candidates_rs(&b_sh, tank, 32);
    assert!(
        !cands_sh.iter().any(|c| c.kind == 5),
        "Even wounded shieldbearer sharing sole adjacent foe with much softer ally must prefer attack/CC over Shieldwall! cands={:?}",
        cands_sh
    );

    // Case C: Same tank holding 2 enemies solo (NO softer ally adjacent to e_solo) -> Shieldwall MUST stay allowed!
    let mut b_hold = make_flat_state(532);
    b_hold.round = 2;
    let t2 = add_actor(&mut b_hold, 0, 6, 6);
    b_hold.actors[t2].flags |= FL_HAS_SHIELD;
    b_hold.actors[t2].sh_cond = 32;
    b_hold.actors[t2].skills |= SK_PRIMARY_MELEE | SK_SHIELDWALL;
    b_hold.actors[t2].mdef = 45;
    let _b3 = add_actor(&mut b_hold, 0, 4, 6);
    let _b4 = add_actor(&mut b_hold, 0, 4, 7);
    let h1 = add_actor(&mut b_hold, 1, 7, 6);
    let h2 = add_actor(&mut b_hold, 1, 6, 7);
    let h3 = add_actor(&mut b_hold, 1, 10, 6);
    assert!(!crate::policy::is_low_value_shieldwall_rs(&b_hold, t2, &[h1, h2, h3], 2));
    let cands_hold = crate::policy::generate_candidates_rs(&b_hold, t2, 32);
    assert!(
        cands_hold.iter().any(|c| c.kind == 5),
        "Solo tank holding 2 enemies MUST still be offered Shieldwall (kind=5)! cands={:?}",
        cands_hold
    );
}
