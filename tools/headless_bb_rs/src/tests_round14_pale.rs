//! Round 14 (`#148–#152`, `#162–#163`, plus combat/turn-tick support for `#153–#161`) tests.

use crate::combat::{
    apply_corpse_blast_stage_ex, apply_direct_hp_damage, check_morale_dir,
    execute_attack_report_hit, expected_damage_against, move_actor, on_actor_killed,
    on_actor_turn_end, on_actor_turn_start, start_new_round, AttackProfile,
};
use crate::policy::{
    execute_ally_rescue_rs, execute_necro_infusion_rs, execute_pale_summon_rs, execute_weaken,
    generate_candidates_rs, RESC_SUB_MARROW_PASTE,
};
use crate::state::*;
use serde_json::{json, Value};

fn r14_actor(id: i32, side: i32, x: i32, y: i32) -> Value {
    json!({
        "id": id,
        "side": side,
        "fac": side + 1,
        "x": x,
        "y": y,
        "hp": 100,
        "hpMax": 100,
        "bArm": 0,
        "bArmMax": 0,
        "hArm": 0,
        "hArmMax": 0,
        "fat": 0,
        "fatMax": 120,
        "fatRec": 15,
        "ap": 9,
        "apMax": 9,
        "msk": 80,
        "rsk": 70,
        "mdef": 20,
        "rdef": 10,
        "init": 90,
        "brav": 60,
        "dMin": 40,
        "dMax": 40,
        "mor": 3,
        "pAp": 4,
        "pFat": 10,
        "pMaxR": 1,
        "turnDone": 0
    })
}

fn r14_payload(actors: Vec<Value>, oath: i32, root_id: i32) -> String {
    json!({
        "protocol_version": GEN88_PROTOCOL_VERSION,
        "w": 20,
        "h": 20,
        "round": 1,
        "night": false,
        "oath": oath,
        "rootId": root_id,
        "tiles": [],
        "corpses": [],
        "tq": [],
        "actors": actors
    })
    .to_string()
}

fn tile_at(b: &FlatBattleState, x: i32, y: i32) -> i16 {
    for t in 0..b.map.n_tiles {
        if b.map.pos_x[t] as i32 == x && b.map.pos_y[t] as i32 == y {
            return t as i16;
        }
    }
    panic!("tile ({x},{y}) not found");
}

#[test]
fn test_r14_148_weaken_mode_missing_false_true_and_scoring() {
    // Missing wkAOE with oath=2, discounted wkAp=0, normal staff wkRng=5 MUST resolve to single-target!
    let mut caster = r14_actor(1, 0, 10, 10);
    caster["isChief"] = json!(true);
    caster["canWeaken"] = json!(true);
    caster["wkAp"] = json!(0);
    caster["wkFat"] = json!(12);
    caster["wkRng"] = json!(5);
    caster["mhId"] = json!("weapon.pale_staff");
    let foe_main = r14_actor(2, 1, 13, 10);
    let foe_adj = r14_actor(3, 1, 14, 10);
    let ally_adj = r14_actor(4, 0, 13, 11);

    let (mut b_miss, root_miss) =
        parse_live_public_json(&r14_payload(vec![caster.clone(), foe_main.clone(), foe_adj.clone(), ally_adj.clone()], 2, 1), 1234)
            .expect("parse missing wkAOE");
    assert!(!b_miss.actors[root_miss].weaken_aoe, "missing wkAOE with normal staff/range must be false");
    assert_eq!(b_miss.actors[root_miss].weaken_ap, 0);
    assert!(execute_weaken(&mut b_miss, root_miss, 1));
    assert!(b_miss.actors[1].hp < 100 && b_miss.actors[1].prey_turns > 0 && b_miss.actors[1].weaken_turns > 0);
    assert_eq!(b_miss.actors[2].hp, 100, "missing wkAOE normal staff must not splash adjacent enemy");
    assert_eq!(b_miss.actors[2].weaken_turns, 0);
    assert_eq!(b_miss.actors[2].prey_turns, 0);
    assert_eq!(b_miss.actors[3].hp, 100, "ally must never be damaged");

    // Explicit wkAOE=false must also stay single-target even at range 5 with oath=2.
    let mut caster_f = caster.clone();
    caster_f["wkAOE"] = json!(false);
    caster_f["wkAp"] = json!(5);
    let (mut b_false, root_f) =
        parse_live_public_json(&r14_payload(vec![caster_f, foe_main.clone(), foe_adj.clone(), ally_adj.clone()], 2, 1), 1234)
            .expect("parse explicit false wkAOE");
    assert!(!b_false.actors[root_f].weaken_aoe);
    assert!(execute_weaken(&mut b_false, root_f, 1));
    assert_eq!(b_false.actors[2].hp, 100);
    assert_eq!(b_false.actors[2].weaken_turns, 0);

    // Explicit wkAOE=true: Scourge 4 AP / max_r 6, main takes 12..=20 + prey, adj enemy takes floor(dmg/2) + weaken, NO prey on adj, ally untouched!
    let mut caster_t = caster;
    caster_t["wkAOE"] = json!(true);
    caster_t["wkAp"] = json!(4);
    caster_t["wkRng"] = json!(6);
    caster_t["mhId"] = json!("weapon.pale_staff_scourge");
    let (mut b_true, root_t) =
        parse_live_public_json(&r14_payload(vec![caster_t.clone(), foe_main.clone(), foe_adj.clone(), ally_adj.clone()], 2, 1), 1234)
            .expect("parse explicit true wkAOE");
    assert!(b_true.actors[root_t].weaken_aoe);
    assert_eq!(b_true.actors[root_t].weaken_ap, 4);
    assert_eq!(b_true.actors[root_t].weaken_range, 6);
    assert!(execute_weaken(&mut b_true, root_t, 1));
    let main_dmg = 100 - b_true.actors[1].hp;
    let splash_dmg = 100 - b_true.actors[2].hp;
    assert!((12..=20).contains(&main_dmg), "main dmg {main_dmg} out of 12..=20");
    assert_eq!(splash_dmg, main_dmg / 2, "adjacent enemy must take exact floor(dmg/2)");
    assert!(b_true.actors[1].prey_turns >= 2 && (b_true.actors[1].effects & EFF_PALE_PREY) != 0);
    assert_eq!(b_true.actors[2].prey_turns, 0, "prey mark must be center-only");
    assert_eq!(b_true.actors[2].effects & EFF_PALE_PREY, 0);
    assert_eq!(b_true.actors[2].weaken_turns, b_true.actors[1].weaken_turns, "adj enemy gets full weaken duration");
    assert_eq!(b_true.actors[3].hp, 100, "adj ally must never be hit");
    assert_eq!(b_true.actors[3].weaken_turns, 0);

    // Candidate ranking: with wkAOE=true, clustered foe is preferred over isolated higher-prey/equal foe;
    // with wkAOE=false, already-preyed clustered foe is NOT favored solely for splash.
    let mut c_score_f = caster_t.clone();
    c_score_f["wkAOE"] = json!(false);
    let mut f_cluster_a = r14_actor(10, 1, 13, 10);
    f_cluster_a["dMax"] = json!(40);
    let mut f_cluster_b = r14_actor(11, 1, 14, 10);
    f_cluster_b["dMax"] = json!(40);
    let mut f_iso = r14_actor(12, 1, 10, 14);
    f_iso["dMax"] = json!(40);
    let (mut b_sc_f, _) =
        parse_live_public_json(&r14_payload(vec![c_score_f, f_cluster_a.clone(), f_cluster_b.clone(), f_iso.clone()], 2, 1), 1)
            .expect("parse sc false");
    b_sc_f.actors[1].prey_turns = 2; // Already preyed
    let cands_f = generate_candidates_rs(&b_sc_f, 0, 12);
    assert!(
        !cands_f.iter().any(|c| c.kind == 28 && c.target_uid == 1),
        "single-target weaken must not pick already-preyed healthy foe just because another foe is adjacent"
    );

    let (mut b_sc_t, _) =
        parse_live_public_json(&r14_payload(vec![caster_t, f_cluster_a, f_cluster_b, f_iso], 2, 1), 1)
            .expect("parse sc true");
    b_sc_t.actors[1].prey_turns = 2; // Already preyed, but can splash foe 11
    let cands_t = generate_candidates_rs(&b_sc_t, 0, 12);
    let first_wk = cands_t.iter().find(|c| c.kind == 28).expect("weaken cand present");
    assert_eq!(first_wk.target_uid, 1, "Scourge AoE weaken must prioritize target with adjacent splash");
}

#[test]
fn test_r14_149_scourge_formation_boundaries_unbake_and_dynamic_refresh() {
    // Table 08 exact numbers:
    // melee base 80/20, baked with 1 neighbor -> 82/22, after move to dist 3 -> 80/20.
    // archer base 72, baked with 1 neighbor at dist 2 -> 74, after move to dist 3 -> 72.
    let mut melee = r14_actor(1, 0, 10, 10);
    melee["msk"] = json!(82);
    melee["mdef"] = json!(22);
    melee["sfElig"] = json!(true);
    melee["sfArch"] = json!(false);
    melee["sfN"] = json!(1);
    melee["isPaleUd"] = json!(true);

    let mut archer = r14_actor(2, 0, 10, 12);
    archer["rsk"] = json!(74);
    archer["sfElig"] = json!(true);
    archer["sfArch"] = json!(true);
    archer["sfN"] = json!(1);
    archer["isPaleUd"] = json!(true);

    // Soulbound neighbor: NOT eligible for buff itself, DOES count as friendly undead neighbor.
    let mut soulbound = r14_actor(3, 0, 11, 10);
    soulbound["msk"] = json!(70);
    soulbound["mdef"] = json!(10);
    soulbound["sfElig"] = json!(false);
    soulbound["isPaleUd"] = json!(true);

    let (mut b, _) = parse_live_public_json(&r14_payload(vec![melee, archer, soulbound], 2, 1), 42).expect("parse sf");
    assert_eq!(b.actors[0].msk, 82, "no double-bake on melee MSk");
    assert_eq!(b.actors[0].mdef, 22, "no double-bake on melee MDef");
    // Archer at (10,12) sees melee at (10,10) (dist 2) and soulbound at (11,10) (check dist <= 2).
    let d_am = b.map.tile_dist(b.actors[1].tile, b.actors[0].tile);
    let d_as = b.map.tile_dist(b.actors[1].tile, b.actors[2].tile);
    assert_eq!(d_am, 2);
    let exp_arch_n = i16::from(d_am <= 2) + i16::from(d_as <= 2);
    assert_eq!(b.actors[1].rsk, 72 + 2 * exp_arch_n);
    assert_eq!(b.actors[2].msk, 70, "soulbound excluded from Scourge Formation buff");
    assert_eq!(b.actors[2].mdef, 10);

    // Idempotent recompute must never drift.
    let snap_m = (b.actors[0].msk, b.actors[0].mdef);
    b.refresh_dynamic_auras();
    b.refresh_dynamic_auras();
    assert_eq!((b.actors[0].msk, b.actors[0].mdef), snap_m);

    // Move soulbound from (11,10) to (13,10) (dist 3 from melee).
    let dest3 = tile_at(&b, 13, 10);
    assert!(move_actor(&mut b, 2, dest3, 2, 0, 2));
    assert_eq!(b.map.tile_dist(b.actors[0].tile, b.actors[2].tile), 3);
    assert_eq!(b.actors[0].msk, 80, "melee MSk drops to 80 after neighbor moves to dist 3");
    assert_eq!(b.actors[0].mdef, 20, "melee MDef drops to 20 after neighbor moves to dist 3");

    // Archer keeps +2 RSk from melee at dist 2 (if moved away too -> 72).
    let dest_far = tile_at(&b, 10, 14);
    assert!(move_actor(&mut b, 0, dest_far, 2, 0, 2));
    assert_eq!(b.actors[1].rsk, 72 + 2 * i16::from(b.map.tile_dist(b.actors[1].tile, b.actors[0].tile) <= 2) + 2 * i16::from(b.map.tile_dist(b.actors[1].tile, b.actors[2].tile) <= 2));

    // Summoning an undead adjacent to melee updates Scourge Formation automatically.
    let mut chief = r14_actor(9, 0, 10, 13);
    chief["isPaleChief"] = json!(true);
    let mut m2 = r14_actor(10, 0, 11, 13);
    m2["msk"] = json!(80);
    m2["mdef"] = json!(20);
    m2["sfElig"] = json!(true);
    m2["sfArch"] = json!(false);
    m2["sfN"] = json!(0);
    m2["isPaleUd"] = json!(true);
    let (mut b2, _) = parse_live_public_json(&r14_payload(vec![chief, m2], 2, 9), 7).expect("parse summon sf");
    b2.actors[0].skills |= SK_SUMMON_SKEL;
    b2.skel_free = 1;
    let adj_m2 = tile_at(&b2, 11, 12);
    assert_eq!(b2.map.tile_dist(b2.actors[0].tile, adj_m2), 1);
    assert_eq!(b2.map.tile_dist(b2.actors[1].tile, adj_m2), 1);
    assert_eq!(b2.actors[1].msk, 80);
    assert!(execute_pale_summon_rs(&mut b2, 0, adj_m2, Some(false), None));
    let sum_u = b2.n_actors - 1;
    assert_eq!(b2.actors[1].msk, 82, "summoned skeleton adjacent boosts melee MSk by +2");
    assert_eq!(b2.actors[1].mdef, 22, "summoned skeleton adjacent boosts melee MDef by +2");
    // Killing the summon drops melee back to 80/20.
    on_actor_killed(&mut b2, None, sum_u, false);
    assert_eq!(b2.actors[1].msk, 80);
    assert_eq!(b2.actors[1].mdef, 20);
}

#[test]
fn test_r14_150_jade_leader_aura_reflux_and_doom_guidance() {
    // 1. Dual Jade Leaders + root unbaking (jLAuraOn=true) + non-stacking + leave one + leader death.
    let mut rec = r14_actor(1, 0, 10, 10);
    rec["msk"] = json!(74); // 70 + 4 baked
    rec["rsk"] = json!(64); // 60 + 4 baked
    rec["mdef"] = json!(13); // 10 + 3 baked
    rec["isUd"] = json!(true);
    rec["isPaleUd"] = json!(true);
    rec["isPalePermUd"] = json!(true);
    rec["jLAuraOn"] = json!(true);
    rec["hp"] = json!(30);
    rec["hpMax"] = json!(100);

    let mut l1 = r14_actor(2, 0, 11, 10);
    l1["jLead"] = json!(2); // Reflux
    l1["isUd"] = json!(true);
    l1["isPaleUd"] = json!(true);
    l1["isPalePermUd"] = json!(true);
    l1["hp"] = json!(40);
    l1["hpMax"] = json!(100);

    let mut l2 = r14_actor(3, 0, 10, 11);
    l2["jLead"] = json!(3); // Doom
    l2["isUd"] = json!(true);
    l2["isPaleUd"] = json!(true);
    l2["isPalePermUd"] = json!(true);

    let mut chief = r14_actor(4, 0, 9, 10);
    chief["isPaleChief"] = json!(true);

    let mut foe = r14_actor(5, 1, 12, 10);
    foe["hp"] = json!(100);
    foe["hpMax"] = json!(100);

    let (mut b, _) = parse_live_public_json(&r14_payload(vec![rec, l1, l2, chief, foe], 0, 1), 99).expect("parse jade");
    // Unbaked once, re-applied once (non-stacking with 2 leaders!).
    assert_eq!((b.actors[0].msk, b.actors[0].rsk, b.actors[0].mdef), (74, 64, 13));
    b.refresh_dynamic_auras();
    assert_eq!((b.actors[0].msk, b.actors[0].rsk, b.actors[0].mdef), (74, 64, 13));

    // Lifeforce Reflux BGP.heal: floor(8 * 1.25) = 10 for perm undead near jLead==2 (excl. self).
    assert_eq!(b.reflux_heal_amount(0, 8), 10);
    assert_eq!(b.reflux_heal_amount(1, 8), 8, "leader does not self-boost BGP.heal without another Reflux leader");
    // Execute Necro Infusion (BGP.heal site) on rec (hp=30, will=brav-20=40 -> base 20 -> floor(20*1.25)=25 -> 55).
    b.actors[3].skills |= SK_INFUSE;
    b.actors[3].ap = 9;
    let inf_base = 10 + (b.actors[3].effective_necro_will() as i32) / 4;
    let inf_reflux = ((inf_base as f32) * 1.25).floor() as i16;
    assert_eq!(inf_base, 20);
    assert_eq!(inf_reflux, 25);
    assert!(execute_necro_infusion_rs(&mut b, 3, 0));
    assert_eq!(b.actors[0].hp, 30 + inf_reflux, "Infusion BGP.heal must get floor(20*1.25)=25");
    b.actors[0].hp = 30;

    // Lifeforce Reflux kill heal: Table 08 `kill killer=42 leader=48`.
    let f_u = 4usize;
    assert_eq!(b.actors[f_u].side, 1);
    on_actor_killed(&mut b, Some(0), f_u, false);
    assert_eq!(b.actors[0].hp, 42);
    assert_eq!(b.actors[1].hp, 48);

    // Move l1 away (dist > 2): aura stays via l2.
    let far_t = tile_at(&b, 15, 10);
    assert!(move_actor(&mut b, 1, far_t, 2, 0, 2));
    assert_eq!((b.actors[0].msk, b.actors[0].rsk, b.actors[0].mdef), (74, 64, 13));

    // Solo leader kill (`selfKill leader=60` from 40 HP!).
    b.actors[1].hp = 40;
    let mut foe2 = FlatActor::default();
    foe2.uid = b.n_actors as u16;
    foe2.side = 1;
    foe2.flags = FL_ALIVE;
    foe2.hp = 10;
    foe2.hp_max = 10;
    foe2.tile = tile_at(&b, 16, 10);
    b.actors[b.n_actors] = foe2;
    b.occ_actor[foe2.tile as usize] = b.n_actors as i16;
    b.n_actors += 1;
    let dead = b.n_actors - 1;
    on_actor_killed(&mut b, Some(1), dead, false);
    assert_eq!(b.actors[1].hp, 60, "solo Reflux leader kill heals +12 +8 = +20 (40->60)");

    // Doom Guidance: mutually exclusive 1.15x (undead attack) vs 1.25x (Corpse Explosion).
    let mut foe3 = FlatActor::default();
    foe3.uid = b.n_actors as u16;
    foe3.side = 1;
    foe3.flags = FL_ALIVE;
    foe3.hp = 100;
    foe3.hp_max = 100;
    foe3.tile = tile_at(&b, 12, 11); // dist <= 3 from l2 at (10,11)
    foe3.doom_mark_turns = 2;
    let f3 = b.n_actors;
    b.actors[f3] = foe3;
    b.occ_actor[foe3.tile as usize] = f3 as i16;
    b.n_actors += 1;
    b.refresh_dynamic_auras();
    assert!((b.doom_guidance_mult(f3, Some(0), false) - 1.15).abs() < 1e-4);
    assert!((b.doom_guidance_mult(f3, Some(0), true) - 1.25).abs() < 1e-4);
    assert_ne!(b.actors[f3].effects2 & EFF2_PALE_DOOM_MARK, 0);

    // Corpse Explosion blast uses 1.25x (not 1.15x * 1.25x).
    apply_corpse_blast_stage_ex(&mut b, 3, f3, 40, 1.0, false, true);
    assert_eq!(b.actors[f3].hp, 50, "40 * 1.25 = 50 damage");

    // Mark expiry over 2 turn-ends clears Doom Guidance.
    b.actors[f3].is_turn_done = 1;
    b.actors[f3].turn_started = 1;
    on_actor_turn_end(&mut b, f3);
    assert_eq!(b.actors[f3].doom_mark_turns, 1);
    assert!((b.doom_guidance_mult(f3, Some(0), false) - 1.15).abs() < 1e-4);
    b.actors[f3].turn_started = 1;
    on_actor_turn_end(&mut b, f3);
    assert_eq!(b.actors[f3].doom_mark_turns, 0);
    assert!((b.doom_guidance_mult(f3, Some(0), false) - 1.0).abs() < 1e-4);
    assert_eq!(b.actors[f3].effects2 & EFF2_PALE_DOOM_MARK, 0);

    // Kill remaining leader l2 -> base aura removed.
    on_actor_killed(&mut b, None, 2, false);
    assert_eq!((b.actors[0].msk, b.actors[0].rsk, b.actors[0].mdef), (70, 60, 10));

    // Corpse Shot hit sets/refreshes doom_mark_turns = 2.
    b.actors[f3].hp = 100;
    b.actors[f3].doom_mark_turns = 0;
    b.actors[3].rsk = 120;
    let cs_prof = AttackProfile::corpse_shot(&b.actors[3]);
    let (exec, hit) = execute_attack_report_hit(&mut b, 3, f3, &cs_prof);
    assert!(exec);
    if hit && b.actors[f3].alive() {
        assert_eq!(b.actors[f3].doom_mark_turns, 2);
    }
}

#[test]
fn test_r14_151_jade_shell_undying_merge_and_two_turn_ward() {
    // Case A: Shell -> merged Undying+Shackle (100/45 -> 50/20, DoT clear, 2-turn 0.50x ward).
    let mut u = r14_actor(1, 0, 10, 10);
    u["hp"] = json!(10);
    u["hpMax"] = json!(100);
    u["fat"] = json!(45);
    u["fatMax"] = json!(100);
    u["hasJShell"] = json!(true);
    u["jUndy"] = json!(1);
    u["shack"] = json!(1);
    u["bleedSt"] = json!(2);
    u["crSancT"] = json!(2);
    u["crBaptT"] = json!(2);
    let mut chief = r14_actor(2, 0, 11, 10);
    chief["isPaleChief"] = json!(true);
    let mut foe = r14_actor(3, 1, 12, 10);
    foe["dMin"] = json!(40);
    foe["dMax"] = json!(40);

    let (mut b, _) = parse_live_public_json(&r14_payload(vec![u, chief, foe], 0, 1), 11).expect("parse 151");
    // 1st lethal: Jade Shell triggers first -> 20 HP, 1-turn ward.
    apply_direct_hp_damage(&mut b, 2, 0, 50);
    assert_eq!(b.actors[0].hp, 20);
    assert_eq!(b.actors[0].jade_shell_state, 2);
    assert_eq!(b.actors[0].jade_undying_state, 1);
    assert_eq!(b.actors[0].shackle_state, 1);
    assert_eq!(b.actors[0].jade_guard_turns, 1);
    assert_ne!(b.actors[0].effects2 & EFF2_PALE_JADE_GUARD, 0);
    assert_eq!(b.actors[0].bleed_stacks, 0);
    // Jade Shell cleanses stun/root/net/bleeding only (burns remain until Undying clears all DoTs).
    assert_eq!(b.actors[0].crus_sanctified_turns, 2);
    assert_eq!(b.actors[0].crus_baptism_burn_turns, 2);
    // Clear burns before checking Shell's 1-turn ward expiry cleanly (otherwise 15+20=35 EOT would kill 20 HP).
    b.actors[0].crus_sanctified_turns = 0;
    b.actors[0].crus_baptism_burn_turns = 0;
    // 1st turn-end clears Shell's 1-turn ward.
    b.actors[0].is_turn_done = 1;
    b.actors[0].turn_started = 1;
    on_actor_turn_end(&mut b, 0);
    assert_eq!(b.actors[0].jade_guard_turns, 0);
    assert_eq!(b.actors[0].effects2 & EFF2_PALE_JADE_GUARD, 0);

    // 2nd lethal: Undying merges with unspent Shackle -> 50 HP, Fat 45->20, DoTs cleared, 2-turn ward!
    b.actors[0].fat = 45;
    b.actors[0].bleed_stacks = 3;
    b.actors[0].crus_sanctified_turns = 2;
    b.actors[0].crus_baptism_burn_turns = 2;
    apply_direct_hp_damage(&mut b, 2, 0, 50);
    assert_eq!(b.actors[0].hp, 50, "merged Undying+Shackle must restore 50% (100->50)");
    assert_eq!(b.actors[0].fat, 20, "merged Undying+Shackle must reduce Fat 45->20");
    assert_eq!(b.actors[0].jade_undying_state, 2);
    assert_eq!(b.actors[0].shackle_state, 2);
    assert_eq!(b.actors[0].bleed_stacks, 0);
    assert_eq!(b.actors[0].crus_sanctified_turns, 0);
    assert_eq!(b.actors[0].crus_baptism_burn_turns, 0);
    assert_eq!(b.actors[0].jade_guard_turns, 2);
    assert_ne!(b.actors[0].effects2 & EFF2_PALE_JADE_GUARD, 0);

    // First turn-end after merge: ward MUST still be active (`jade_guard_turns == 1`).
    b.actors[0].turn_started = 1;
    on_actor_turn_end(&mut b, 0);
    assert_eq!(b.actors[0].jade_guard_turns, 1);
    assert_ne!(b.actors[0].effects2 & EFF2_PALE_JADE_GUARD, 0);
    let mut melee_p = AttackProfile::primary_of(&b.actors[2]);
    melee_p.ap_cost = 0;
    melee_p.fat_cost = 0;
    b.actors[2].head_chance = 0;
    let (hp_warded, _) = expected_damage_against(&b, 2, 0, &melee_p);
    assert!((hp_warded - 20.0).abs() < 1e-2, "2-turn ward must halve 40 -> 20 after 1st turn-end, got {hp_warded}");

    // Second turn-end after merge: ward expires.
    b.actors[0].turn_started = 1;
    on_actor_turn_end(&mut b, 0);
    assert_eq!(b.actors[0].jade_guard_turns, 0);
    assert_eq!(b.actors[0].effects2 & EFF2_PALE_JADE_GUARD, 0);
    let (hp_unwarded, _) = expected_damage_against(&b, 2, 0, &melee_p);
    assert!((hp_unwarded - 40.0).abs() < 1e-2);

    // Case B: Solo Undying (Shackle already spent) -> 100/45 -> 35/45, DoT clear, NO guard!
    let mut u_solo = r14_actor(10, 0, 10, 10);
    u_solo["hpMax"] = json!(100);
    u_solo["hp"] = json!(10);
    u_solo["fat"] = json!(45);
    u_solo["jUndy"] = json!(1);
    u_solo["shack"] = json!(2); // Spent
    u_solo["bleedSt"] = json!(2);
    let (mut b_solo, _) = parse_live_public_json(&r14_payload(vec![u_solo, r14_actor(11, 0, 11, 10)], 0, 10), 1).expect("parse solo");
    b_solo.actors[1].effects2 |= EFF2_PALE_CHIEF | EFF2_PALE_CHIEF_KNOWN;
    apply_direct_hp_damage(&mut b_solo, 1, 0, 50);
    assert_eq!(b_solo.actors[0].hp, 35, "solo Undying must restore 35% (100->35)");
    assert_eq!(b_solo.actors[0].fat, 45, "solo Undying must not reduce Fat");
    assert_eq!(b_solo.actors[0].jade_guard_turns, 0);
    assert_eq!(b_solo.actors[0].bleed_stacks, 0);

    // Case C: Sovereign dead/off-map -> Undying skipped, falls through to independent Soulbind (30%).
    let mut u_off = r14_actor(20, 0, 10, 10);
    u_off["hpMax"] = json!(100);
    u_off["hp"] = json!(10);
    u_off["jUndy"] = json!(1);
    u_off["shack"] = json!(1);
    let (mut b_off, _) = parse_live_public_json(&r14_payload(vec![u_off], 0, 20), 1).expect("parse off");
    apply_direct_hp_damage(&mut b_off, 0, 0, 50);
    assert_eq!(b_off.actors[0].hp, 30, "without Sovereign on map, falls through to independent Soulbind (30%)");
    assert_eq!(b_off.actors[0].jade_undying_state, 1, "Undying remains unspent when Sovereign absent");
    assert_eq!(b_off.actors[0].shackle_state, 2);
}

#[test]
fn test_r14_152_marrow_paste_caretaker_ratios_full_hp_dots_and_champions() {
    // Caretaker (3 AP, floor(100 * 0.3125) = 31)
    let mut handler = r14_actor(1, 0, 10, 10);
    handler["isNecHnd"] = json!(true);
    let mut t100 = r14_actor(2, 0, 11, 10);
    t100["hp"] = json!(50);
    t100["hpMax"] = json!(100);
    t100["isPalePermUd"] = json!(true);
    let (mut b1, _) = parse_live_public_json(&r14_payload(vec![handler, t100], 0, 1), 1).expect("parse mp1");
    b1.actors[0].tac_abil_mask |= TAC_MARROW_PASTE;
    assert!(execute_ally_rescue_rs(&mut b1, 0, 1, RESC_SUB_MARROW_PASTE));
    assert_eq!(b1.actors[0].ap, 6, "caretaker costs 3 AP (9->6)");
    assert_eq!(b1.actors[1].hp, 81, "caretaker heals 31 (50->81)");

    // Normal (4 AP, floor(100 * 0.25) = 25)
    let norm = r14_actor(1, 0, 10, 10);
    let mut t100n = r14_actor(2, 0, 11, 10);
    t100n["hp"] = json!(50);
    t100n["hpMax"] = json!(100);
    t100n["isPalePermUd"] = json!(true);
    let (mut b2, _) = parse_live_public_json(&r14_payload(vec![norm, t100n], 0, 1), 1).expect("parse mp2");
    b2.actors[0].tac_abil_mask |= TAC_MARROW_PASTE;
    assert!(execute_ally_rescue_rs(&mut b2, 0, 1, RESC_SUB_MARROW_PASTE));
    assert_eq!(b2.actors[0].ap, 5, "normal costs 4 AP (9->5)");
    assert_eq!(b2.actors[1].hp, 75, "normal heals 25 (50->75)");

    // Normal on MaxHP=32 -> floor(32 * 0.25) = 8 (NOT min 10!)
    let norm2 = r14_actor(1, 0, 10, 10);
    let mut t32 = r14_actor(2, 0, 11, 10);
    t32["hp"] = json!(10);
    t32["hpMax"] = json!(32);
    t32["isPalePermUd"] = json!(true);
    let (mut b3, _) = parse_live_public_json(&r14_payload(vec![norm2, t32], 0, 1), 1).expect("parse mp3");
    b3.actors[0].tac_abil_mask |= TAC_MARROW_PASTE;
    assert!(execute_ally_rescue_rs(&mut b3, 0, 1, RESC_SUB_MARROW_PASTE));
    assert_eq!(b3.actors[1].hp, 18, "MaxHP=32 normal heals 8 (10->18), not 10");

    // Full-HP burn-only target accepted & cleansed (keeps sanctified!).
    let mut t_burn = r14_actor(2, 0, 11, 10);
    t_burn["hp"] = json!(100);
    t_burn["hpMax"] = json!(100);
    t_burn["isPalePermUd"] = json!(true);
    t_burn["mpDotMask"] = json!(MP_DOT_BURN);
    t_burn["crBaptT"] = json!(2);
    t_burn["crSancT"] = json!(2);
    let (mut b4, _) = parse_live_public_json(&r14_payload(vec![r14_actor(1, 0, 10, 10), t_burn], 0, 1), 1).expect("parse mp4");
    b4.actors[0].tac_abil_mask |= TAC_MARROW_PASTE;
    assert!(b4.actors[1].can_receive_marrow_paste());
    assert!(execute_ally_rescue_rs(&mut b4, 0, 1, RESC_SUB_MARROW_PASTE));
    assert_eq!(b4.actors[1].crus_baptism_burn_turns, 0);
    assert_eq!(b4.actors[1].mp_dot_mask, 0);
    assert_eq!(b4.actors[1].crus_sanctified_turns, 2, "sanctified must not be stripped by marrow paste");

    // Generic EFF_CHAMPION rejected; Pale-exclusive champion accepted.
    let mut t_gen = r14_actor(2, 0, 11, 10);
    t_gen["hp"] = json!(50);
    t_gen["hpMax"] = json!(100);
    t_gen["isPalePermUd"] = json!(false);
    t_gen["isChamp"] = json!(true);
    let (mut b5, _) = parse_live_public_json(&r14_payload(vec![r14_actor(1, 0, 10, 10), t_gen], 0, 1), 1).expect("parse mp5");
    b5.actors[0].tac_abil_mask |= TAC_MARROW_PASTE;
    assert!(!execute_ally_rescue_rs(&mut b5, 0, 1, RESC_SUB_MARROW_PASTE), "generic champion must be rejected");

    let mut t_pale_c = r14_actor(2, 0, 11, 10);
    t_pale_c["hp"] = json!(50);
    t_pale_c["hpMax"] = json!(100);
    t_pale_c["isPalePermUd"] = json!(false);
    t_pale_c["isPaleChmp"] = json!(true);
    let (mut b6, _) = parse_live_public_json(&r14_payload(vec![r14_actor(1, 0, 10, 10), t_pale_c], 0, 1), 1).expect("parse mp6");
    b6.actors[0].tac_abil_mask |= TAC_MARROW_PASTE;
    assert!(execute_ally_rescue_rs(&mut b6, 0, 1, RESC_SUB_MARROW_PASTE), "Pale-exclusive champion must be accepted");
}

#[test]
fn test_r14_162_judgement_coat_live_per_target_non_stacking() {
    let mut shooter = r14_actor(1, 0, 10, 10);
    shooter["jCoat"] = json!(true);
    shooter["isRng"] = json!(true);
    shooter["pMaxR"] = json!(6);
    shooter["dMin"] = json!(100);
    shooter["dMax"] = json!(100);
    let mut tgt_clean = r14_actor(2, 1, 13, 10);
    tgt_clean["bArm"] = json!(100);
    tgt_clean["bArmMax"] = json!(100);
    let mut tgt_deb = r14_actor(3, 1, 13, 11);
    tgt_deb["bArm"] = json!(100);
    tgt_deb["bArmMax"] = json!(100);

    let (mut b, _) = parse_live_public_json(&r14_payload(vec![shooter, tgt_clean, tgt_deb], 0, 1), 1).expect("parse coat");
    assert_eq!(b.judgement_coat_ranged_bonus(0, 1, true), (1.0, 0.0), "healthy target gets no bonus");
    let mut rp = AttackProfile::primary_of(&b.actors[0]);
    rp.is_ranged = true;
    rp.dir_mult = 0.20;
    rp.arm_mult = 1.0;
    let (base_hp, _) = expected_damage_against(&b, 0, 1, &rp);

    // 1 debuff -> (1.10, 0.10)
    b.actors[2].crus_indicted_turns = 2;
    assert_eq!(b.judgement_coat_ranged_bonus(0, 2, true), (1.10, 0.10));
    let (one_hp, _) = expected_damage_against(&b, 0, 2, &rp);
    assert!(one_hp > base_hp, "debuffed ranged target must take more damage");

    // 2 debuffs -> STILL (1.10, 0.10) (non-stacking!)
    b.actors[2].bleed_stacks = 2;
    b.actors[2].crus_baptism_burn_turns = 2;
    assert_eq!(b.judgement_coat_ranged_bonus(0, 2, true), (1.10, 0.10));
    let (two_hp, _) = expected_damage_against(&b, 0, 2, &rp);
    assert!((two_hp - one_hp).abs() < 1e-4, "multiple debuffs must not stack");

    // rf_dazed is NOT in the 10-debuff list!
    b.actors[2].crus_indicted_turns = 0;
    b.actors[2].bleed_stacks = 0;
    b.actors[2].crus_baptism_burn_turns = 0;
    b.actors[2].rf_dazed_turns = 2;
    assert_eq!(b.judgement_coat_ranged_bonus(0, 2, true), (1.0, 0.0), "rf_dazed must not trigger coat");

    // Target swap to clean target -> (1.0, 0.0) (never baked on panel).
    assert_eq!(b.judgement_coat_ranged_bonus(0, 1, true), (1.0, 0.0));

    // Melee unaffected even against debuffed target.
    b.actors[2].bleed_stacks = 2;
    assert_eq!(b.judgement_coat_ranged_bonus(0, 2, false), (1.0, 0.0));
}

#[test]
fn test_r14_163_cardinal_vestment_radiant_scepter_and_root_guard() {
    // Cardinal Vestment + Radiant Scepter with root turnStarted=1 guard.
    let mut owner = r14_actor(1, 0, 10, 10);
    owner["cardVest"] = json!(true);
    owner["radScep"] = json!(true);
    owner["radScepOn"] = json!(true);
    owner["brav"] = json!(66); // 60 + 6 baked
    owner["fat"] = json!(50);
    owner["fatRec"] = json!(15);
    owner["turnStarted"] = json!(1);
    owner["sPoisT"] = json!(2);
    owner["gPoisT"] = json!(2);
    owner["hasGenPois"] = json!(true);

    let mut a2 = r14_actor(2, 0, 12, 10); // dist 2 -> both -3 Fat and +6 Brav
    a2["fat"] = json!(40);
    a2["brav"] = json!(56); // 50 + 6 baked
    a2["radScepOn"] = json!(true);

    let mut a3 = r14_actor(3, 0, 13, 10); // dist 3 -> NO -3 Fat, YES +6 Brav
    a3["fat"] = json!(40);
    a3["brav"] = json!(56);
    a3["radScepOn"] = json!(true);

    let mut a4 = r14_actor(4, 0, 14, 10); // dist 4 -> NO -3 Fat, YES +6 Brav
    a4["brav"] = json!(56);
    a4["radScepOn"] = json!(true);

    let mut a5 = r14_actor(5, 0, 15, 10); // dist 5 -> NO -3 Fat, NO +6 Brav
    a5["brav"] = json!(50);

    let (mut b, root_u) = parse_live_public_json(&r14_payload(vec![owner, a2, a3, a4, a5], 0, 1), 1).expect("parse 163");
    assert_eq!(b.actors[root_u].brav, 66, "root unbake + aura re-apply yields exact 66 (no double-bake)");
    assert_eq!(b.actors[1].brav, 56);
    assert_eq!(b.actors[2].brav, 56);
    assert_eq!(b.actors[3].brav, 56);
    assert_eq!(b.actors[4].brav, 50);
    assert!(b.actors[root_u].root_turn_started_guard);

    // Depth-0 already-started turn MUST NOT double-fire Cardinal Vestment (-4 Fat / cleanse) or Radiant Scepter (-3 Fat).
    let _ = on_actor_turn_start(&mut b, root_u);
    assert_eq!(b.actors[root_u].fat, 35, "only normal fatRec 15 applied (50->35), no extra -4/-3");
    assert_eq!(b.actors[root_u].spider_poison_turns, 2, "cleanse skipped on guarded root turn");
    assert_eq!(b.actors[1].fat, 40, "range-2 ally did not get double -3 Fat on guarded root turn");

    // Next round clears guard and fires normally: -4 (vestment) -3 (scepter) -15 (fatRec) = -22!
    start_new_round(&mut b);
    assert!(!b.actors[root_u].root_turn_started_guard);
    b.actors[root_u].fat = 50;
    b.actors[1].fat = 40;
    b.actors[2].fat = 40;
    let _ = on_actor_turn_start(&mut b, root_u);
    assert_eq!(b.actors[root_u].fat, 28, "50 - 15 (rec) - 4 (vestment) - 3 (scepter) = 28");
    assert_eq!(b.actors[1].fat, 37, "dist-2 ally gets -3 Fat (40->37)");
    assert_eq!(b.actors[2].fat, 40, "dist-3 ally gets NO Fat recovery");
    // Only FIRST match [bleed, spider_poison, goblin_poison, baptism_burn] cleared!
    assert_eq!(b.actors[root_u].spider_poison_turns, 0, "first match spider_poison cleared");
    assert_eq!(b.actors[root_u].poison_turns, 2, "second match goblin_poison must remain");
    assert_ne!(b.actors[root_u].effects2 & EFF2_HAS_GEN_POISON, 0, "generic poison ignored by Cardinal Vestment");

    // Non-stacking +6 Bravery with second Radiant Scepter holder.
    b.actors[1].effects2 |= EFF2_CRUS_RADIANT_SCEPTER;
    b.refresh_dynamic_auras();
    assert_eq!(b.actors[root_u].brav, 66, "two Radiant Scepters must not stack Bravery");
}

#[test]
fn test_r14_crusader_effects_ticks_morale_and_holy_wrath() {
    let mut pal = r14_actor(1, 0, 10, 10);
    pal["crSanCd"] = json!(2);
    pal["crFervT"] = json!(2);
    pal["crWrath"] = json!(0);
    let mut foe = r14_actor(2, 1, 11, 10);
    foe["bArm"] = json!(200);
    foe["bArmMax"] = json!(200);
    foe["hArm"] = json!(200);
    foe["hArmMax"] = json!(200);
    foe["crSancT"] = json!(2);
    foe["crBaptT"] = json!(2);
    let (mut b, _) = parse_live_public_json(&r14_payload(vec![pal, foe], 0, 1), 1).expect("parse crus fx");

    // Flagellate Fervor prevents dropping below Steady without forcing Confident.
    b.actors[0].morale = MORALE_STEADY;
    check_morale_dir(&mut b, 0, -1, -99);
    assert_eq!(b.actors[0].morale, MORALE_STEADY);

    // Holy Wrath increments on real hit including armor-only hit (hp_dmg == 0, arm_dmg > 0).
    b.actors[0].msk = 200;
    let mut p = AttackProfile::primary_of(&b.actors[0]);
    p.dir_mult = 0.0;
    p.arm_mult = 0.5;
    let (exec, hit) = execute_attack_report_hit(&mut b, 0, 1, &p);
    assert!(exec && hit, "high-MSk armor-only attack must report landed hit");
    assert_eq!(b.actors[0].holy_wrath, 1);

    // Cooldown decrement & Holy Wrath decay on turn start.
    let _ = on_actor_turn_start(&mut b, 0);
    assert_eq!(b.actors[0].crus_sanctify_cd, 1);
    assert_eq!(b.actors[0].holy_wrath, 0);

    // Sanctify Burn (12 EOT) + Baptism Burn (20 EOT) deal total 32 direct damage on target turn end.
    b.actors[1].is_turn_done = 1;
    b.actors[1].turn_started = 1;
    on_actor_turn_end(&mut b, 1);
    assert_eq!(b.actors[1].hp, 68, "100 - 12 (Sanctify) - 20 (Baptism) = 68");
    assert_eq!(b.actors[1].crus_sanctified_turns, 1);
    assert_eq!(b.actors[1].crus_baptism_burn_turns, 1);
}

#[test]
fn formation_and_leader_masks_clear_the_last_source_and_cover_slot_63() {
    let mut b = crate::tests_enemy::scene(vec![
        r14_actor(1, 0, 6, 6), r14_actor(2, 0, 6, 7), r14_actor(3, 1, 7, 7),
    ]);
    b.actors[0].effects2 |= EFF2_PALE_PERM_UD | EFF2_SCOURGE_FORM_ELIG;
    b.actors[2].weaken_turns = 1;
    let last = MAX_ACTORS - 1;
    b.n_actors = MAX_ACTORS;
    b.actors[last] = b.actors[1];
    b.actors[last].uid = last as u16;
    b.actors[1] = FlatActor::default();
    b.occ_actor[b.actors[last].tile as usize] = last as i16;
    b.actors[last].effects2 |= EFF2_PALE_UD | EFF2_CRUS_RADIANT_SCEPTER;
    b.actors[last].jade_leader_type = 3;
    let stats = |a: &FlatActor| (a.msk, a.rsk, a.mdef, a.brav);
    let before = stats(&b.actors[0]);
    for _ in 0..2 {
        b.refresh_dynamic_auras();
        assert_eq!(stats(&b.actors[0]), (before.0 + 6, before.1 + 4, before.2 + 5, before.3 + 6));
        assert!(b.actors[last].rad_scep_aura_applied);
        assert_ne!(b.actors[2].effects2 & EFF2_PALE_DOOM_MARK, 0);
    }
    b.occ_actor[b.actors[last].tile as usize] = -1;
    b.actors[last].tile = -1;
    for _ in 0..2 {
        b.refresh_dynamic_auras();
        assert_eq!(stats(&b.actors[0]), before);
        assert!(!b.actors[last].rad_scep_aura_applied);
        assert_eq!(b.actors[2].effects2 & EFF2_PALE_DOOM_MARK, 0);
    }
}
