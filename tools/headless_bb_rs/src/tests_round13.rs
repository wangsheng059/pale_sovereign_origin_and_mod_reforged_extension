//! Gen 90 round 13: live movement, post-move costs, target and status lifetimes.
use crate::{combat::*, hex::compute_reachable, policy::*, state::*};
use serde_json::{json, Value};

pub(crate) fn board(own: Value, enemy: Value, extra: Value) -> FlatBattleState {
    let mut a = json!({"id":1,"side":0,"fac":1,"x":7,"y":5,"hp":140,"hpMax":140,"msk":150,
        "brav":70,"init":85,"fat":0,"fatMax":120,"ap":9,"apMax":9,"mor":3,"pMaxR":1,"pAp":4,
        "pFat":10,"dMin":35,"dMax":55,"skSlots":[["actives.slash",4,10,1,1,0,9]]});
    let mut e = json!({"id":2,"side":1,"fac":2,"x":9,"y":5,"hp":500,"hpMax":500,
        "fatMax":90,"ap":9,"apMax":9,"mor":3,"pMaxR":1,"pAp":4,"pFat":10,"dMin":20,"dMax":45,
        "skSlots":[["actives.slash",4,10,1,1,0,9]]});
    a.as_object_mut()
        .unwrap()
        .extend(own.as_object().unwrap().clone());
    e.as_object_mut()
        .unwrap()
        .extend(enemy.as_object().unwrap().clone());
    let mut v = json!({"rootId":1,"w":20,"h":20,"round":3,"tiles":[],"corpses":[],"tq":[1,2],"actors":[a,e]});
    v.as_object_mut()
        .unwrap()
        .extend(extra.as_object().unwrap().clone());
    parse_live_public_json(&v.to_string(), 133).unwrap().0
}

#[test]
fn desert_preserves_independent_costs_and_legacy_fallback() {
    for (pf, flat, sand) in [(false, 4, 6), (true, 2, 3)] {
        let mut b = board(
            json!({"mvC":[2,flat,3,sand,4,14],"hasPath":pf,
            "mvByType":[2,flat,2,sand]}),
            json!({}),
            json!({"mvTypes":[7,5,3,"AB-"]}),
        );
        let key = |i| b.map.movement_key(i);
        assert_eq!(b.actors[0].step_ap_fat(key(145), 0), (2, flat));
        assert_eq!(b.actors[0].step_ap_fat(key(147), 0), (2, flat));
        let rg = compute_reachable(&b, 0, 9);
        assert_eq!((rg.best_ap[146], rg.best_fat[146]), (2, sand));
        assert!(move_actor(&mut b, 0, 146, 2, sand, 1));
        assert_eq!(
            b.actors[0].passing_step_mode_ap_fat(b.map.movement_key(146), 2),
            (0, sand + 2)
        );
    }
    let b = board(
        json!({"mvC":[2,4,3,6,4,14]}),
        json!({}),
        json!({"mvTypes":[7,5,1,"F"]}),
    );
    assert_eq!(b.actors[0].step_ap_fat(b.map.movement_key(145), 0), (2, 4));
}

#[test]
fn vigorous_assault_raw_fraction_and_fresh_steps_after_skill() {
    for add in [0, 2] {
        let mut b = board(
            json!({"hasVA":true,"tm":4,"vaTiles":0,"skFatRaw":[11.25],"skFatAdd":[add],
            "skSlots":[["actives.impale",5,12+add,1,2,0,9]]}),
            json!({"x":12}),
            json!({}),
        );
        let price = |a: &FlatActor| AttackProfile::primary_of(a).cost_after_move(a, 2);
        assert_eq!(price(&b.actors[0]), (4, 11 + add));
        b.actors[0].used_skill = 1;
        assert!(move_actor(&mut b, 0, 147, 4, 8, 2));
        let p = AttackProfile::primary_of(&b.actors[0]);
        assert_eq!((p.ap_cost, p.fat_cost), (4, 11 + add));
        on_actor_used_active_skill(&mut b, 0, false);
        let p = AttackProfile::primary_of(&b.actors[0]);
        assert_eq!((p.ap_cost, p.fat_cost), (5, 12 + add));
        assert_eq!(price(&b.actors[0]), (4, 11 + add));
    }
    let mut b = board(
        json!({"hasVA":true,"tm":3,"vaTiles":2,"skFatRaw":[10.125],
        "skSlots":[["actives.impale",4,11,1,2,0,9]]}),
        json!({}),
        json!({}),
    );
    assert_eq!(AttackProfile::primary_of(&b.actors[0]).ap_cost, 4);
    wait_actor_turn(&mut b, 0);
    let p = AttackProfile::primary_of(&b.actors[0]);
    assert_eq!((p.ap_cost, p.fat_cost), (5, 12));
}

#[test]
fn whip_explicit_empty_is_distinct_from_missing_and_expires() {
    for (mask, ok) in [(json!([]), false), (json!([2]), true), (Value::Null, true)] {
        let mut b = board(
            json!({"bagWhip":true,"bagDisC":[0,5,23],"bagDisTargets":mask}),
            json!({"x":8,"wepM":16,"skWep":[56]}),
            json!({}),
        );
        assert_eq!(b.bag_disarm_target_ok(0, 1), ok);
        assert_eq!(
            generate_candidates_rs(&b, 0, 32)
                .iter()
                .any(|c| c.kind == 7),
            ok
        );
        b.actors[0].sim_swapped_in_turn = 1;
        assert!(b.bag_disarm_target_ok(0, 1));
        b.actors[0].sim_swapped_in_turn = 0;
        b.actors[0].tile += 1;
        assert!(b.bag_disarm_target_ok(0, 1));
    }
}

fn pouncer(spent: bool, armor: i16, cleaver: bool) -> FlatBattleState {
    board(
        json!({"wepM":if cleaver {2}else{0},"hasMClv":cleaver,"pounceSpent":spent,
        "skSlots":[["actives.slash",4,10,1,1,0,9],["actives.pale_rending_pounce",5,20,1,2,0,if spent {1}else{9}]],
        "skWep":[56,if spent {48}else{56}]}),
        json!({"bArm":armor,"bArmMax":armor,"hArm":armor,"hArmMax":armor}),
        json!({}),
    )
}

#[test]
fn pounce_cooldown_survives_movement_and_expires_next_round() {
    let mut b = pouncer(true, 0, false);
    let allowed = |b: &FlatBattleState| {
        generate_candidates_unpruned_rs(b, 0)
            .iter()
            .any(|c| c.kind == 10 && c.slot_idx == 1)
    };
    assert!(!allowed(&b));
    assert!(move_actor(&mut b, 0, 146, 2, 4, 1));
    assert!(!allowed(&b));
    b.round += 1;
    assert!(allowed(&b));
}

#[test]
fn pounce_applies_one_bleed_even_against_armor_and_with_cleaver() {
    for (armor, cleaver, immune) in [(1000, false, false), (0, true, false), (0, false, true)] {
        let mut b = pouncer(false, armor, cleaver);
        assert!(move_actor(&mut b, 0, 146, 2, 4, 1));
        let mut b = b.fast_clone(1);
        if immune {
            b.actors[1].flags |= FL_IMM_BLEED;
        }
        let p = AttackProfile::secondary_slot_of(&b.actors[0], 1).unwrap();
        assert!(execute_attack(&mut b, 0, 1, &p));
        if armor > 0 {
            assert_eq!(b.actors[1].hp, 500);
            assert!(b.actors[1].body_arm + b.actors[1].head_arm < 2 * armor);
        }
        assert_eq!(b.actors[1].bleed_stacks, if immune { 0 } else { 1 });
    }
}

#[test]
fn en_garde_grant_is_latched_and_never_converts_to_a_permanent_perk() {
    for (room, native, expected) in [(15, false, 40), (14, false, 0), (15, true, 40)] {
        let mut b = board(
            json!({"hasEnG":true,"hasReb":native,"is2H":true,"wepM":16,
            "fat":120-room,"turnDone":1,"skSlots":[["actives.overhead_strike",6,15,1,1,0,9]]}),
            json!({}),
            json!({}),
        );
        on_actor_turn_end(&mut b, 0);
        b.actors[0].fat = 119;
        assert_eq!(rebuke_chance(&b.actors[0], 7), expected);
        b.actors[0].rebuke_last_seq = 7;
        assert_eq!(rebuke_chance(&b.actors[0], 7), 0);
        on_actor_turn_start(&mut b, 0);
        assert!(!b.actors[0].en_garde_rebuke);
        assert_eq!(b.actors[0].perks2 & PERK2_REBUKE != 0, native);
    }
}

#[test]
fn pale_oath_champion_def_mult_leaves_enemy_champions_untouched() {
    let mut b = board(
        json!({"isChamp":true,"paleOathChamp":true,"isLich":true,"bMdef":20,"mdef":26,"bRdef":5,"rdef":6}),
        json!({"isChamp":true,"bMdef":20,"mdef":31,"bRdef":5,"rdef":7}),
        json!({}),
    );
    // Pale Sovereign oath champion uses 1.15 base (1.15^2 = 1.3225 high-def, 1.15 low-def).
    assert!((b.actors[0].champion_def_mult() - 1.3225).abs() < 1e-4);
    b.actors[0].base_mdef = 10;
    assert!((b.actors[0].champion_def_mult() - 1.15).abs() < 1e-4);
    // Enemy wild champion stays Reforged vanilla (1.25^2 = 1.5625 high-def, 1.25 low-def).
    assert!((b.actors[1].champion_def_mult() - 1.5625).abs() < 1e-4);
    b.actors[1].base_mdef = 10;
    assert!((b.actors[1].champion_def_mult() - 1.25).abs() < 1e-4);
}
