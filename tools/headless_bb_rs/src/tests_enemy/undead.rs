use super::*;
use crate::policy::*;

const HIT: i64 = 1 | 8;

/// An enemy with the skills and talents given.
fn dead(id: i64, x: i64, y: i64, skills: Value, talents: &[&str]) -> Value {
    let mut u = unit(id, 1, x, y);
    u["isUd"] = json!(true);
    u["mor"] = json!(5);
    u["skSlots"] = skills;
    u["tal"] = json!(talents);
    u
}

fn slash() -> Value {
    json!([["actives.slash", 4, 0, 1, 1, 0, HIT]])
}

fn ends_turn(b: &mut FlatBattleState, uid: usize) {
    on_actor_turn_start(b, uid);
    b.actors[uid].is_turn_done = 1;
    on_actor_turn_end(b, uid);
}

#[test]
fn a_ghost_touches_through_armor_and_leaves_it_whole() {
    let mut man = unit(1, 0, 5, 5);
    for armor in ["bArm", "bArmMax", "hArm", "hArmMax"] {
        man[armor] = json!(300);
    }
    man["mdef"] = json!(-100);
    let mut ghost = dead(2, 5, 6, json!([["actives.ghastly_touch", 4, 0, 1, 1, 0, HIT, 100, 0, 100]]), &[]);
    ghost["isGhost"] = json!(true);
    ghost["noWep"] = json!(true);
    let mut b = scene(vec![man, ghost]);
    assert!(b.actors[0].body_arm == 300 && b.actors[0].head_arm == 300);
    b.actors[0].hp_max = 1000;
    b.actors[0].hp = 1000;
    on_actor_turn_start(&mut b, 1);
    for _ in 0..2 {
        assert_eq!(step_actor_regime(&mut b, 1, REGIME_ENEMY_AGGRO), 1);
    }
    let lost = 1000 - b.actors[0].hp;
    assert!(b.actors[1].ap == 1 && lost >= 30 && lost <= 75, "two touches of 15 to 25, half as much again on the head: {lost}");
    assert_eq!((b.actors[0].body_arm, b.actors[0].head_arm), (300, 300));
}

#[test]
fn a_vampire_drinks_what_it_takes() {
    let drinks = |talents: &[&str]| {
        let mut b = scene(vec![unit(1, 0, 5, 5), dead(2, 5, 6, slash(), talents)]);
        b.actors[0].hp_max = 1000;
        b.actors[0].hp = 1000;
        b.actors[1].hp = 20;
        let prof = AttackProfile { no_hitchance: true, ..AttackProfile::primary_of(&b.actors[1]) };
        execute_attack(&mut b, 1, 0, &prof);
        (1000 - b.actors[0].hp, b.actors[1].hp - 20)
    };
    let (lost, drunk) = drinks(&["vampire"]);
    assert!(lost > 0 && drunk == lost, "{lost} lost, {drunk} healed");
    assert_eq!(drinks(&[]).1, 0);
}

#[test]
fn draugr_chill_who_stays_next_to_them() {
    let scene_with = |talents: &[&str], near: i64| {
        let mut man = unit(1, 0, 5, 5);
        man["fat"] = json!(60);
        man["fatRec"] = json!(15);
        let mut b = scene(vec![man, dead(2, 5, 5 + near, slash(), talents), dead(3, 5, 5 - near, slash(), talents)]);
        b.actors[1].hp = 50;
        ends_turn(&mut b, 0);
        b
    };
    let cold = scene_with(&["frostbound"], 1);
    assert_eq!(b_hp(&cold), 140 - 2 * 7, "5% of 140 for each of the two");
    assert_eq!(cold.actors[1].hp, 50 + 14, "twice what it took");
    let away = scene_with(&["frostbound"], 2);
    assert_eq!(b_hp(&away), 140);
    assert_eq!(cold.actors[0].fat, away.actors[0].fat + 4, "2 fatigue from each");

    let mut man = unit(1, 0, 5, 5);
    man["tal"] = json!(["warmth"]);
    let mut warm = scene(vec![man, dead(2, 5, 6, slash(), &["frostbound"])]);
    ends_turn(&mut warm, 0);
    assert_eq!(b_hp(&warm), 140, "the warmth potion keeps it off");
}

fn b_hp(b: &FlatBattleState) -> i16 {
    b.actors[0].hp
}

#[test]
fn an_unnerving_draugr_shakes_its_neighbour_every_turn() {
    let morale = |talents: &[&str]| {
        let mut b = scene(vec![unit(1, 0, 5, 5), dead(2, 5, 6, slash(), talents)]);
        b.actors[0].brav = -100;
        ends_turn(&mut b, 0);
        b.actors[0].morale
    };
    assert_eq!(morale(&["unnerving"]), 2);
    assert_eq!(morale(&[]), 3);
}

#[test]
fn a_shamans_chant_holds_until_he_dies() {
    let mut man = unit(1, 0, 5, 5);
    man["mor"] = json!(4);
    let mut b = scene(vec![man, dead(2, 5, 9, slash(), &["shaman_chant", "draugr"]), dead(3, 5, 6, slash(), &["draugr"]), dead(4, 9, 9, slash(), &[])]);
    assert_eq!(b.actors[0].morale, MORALE_STEADY, "nobody is Confident");
    b.actors[0].brav = 400;
    check_morale_dir(&mut b, 0, 1, 0);
    assert_eq!(b.actors[0].morale, MORALE_STEADY);
    let prof = AttackProfile::primary_of(&b.actors[0]);
    let blows = |b: &mut FlatBattleState| {
        [MORALE_IGNORE, MORALE_BREAKING, MORALE_STEADY].map(|morale| {
            b.actors[0].morale = morale;
            expected_hit_against(b, 0, 2, &prof).hp
        })
    };
    let chanted = blows(&mut b);
    let skill = b.actors[2].effective_msk_float();
    let speed = b.actors[2].stat_initiative();
    // Half of the draugr turn restless; an expected value takes the even chance for granted.
    b.expected_afterstate_mode = true;
    on_actor_killed(&mut b, Some(0), 1, false);
    b.expected_afterstate_mode = false;
    let free = blows(&mut b);
    for (i, share) in [1.15, 0.55, 0.85].into_iter().enumerate() {
        assert!((chanted[i] / free[i] - share).abs() < 0.03, "{chanted:?} {free:?}");
    }
    assert!((b.actors[2].effective_msk_float() / skill - 1.1).abs() < 0.001);
    assert!((b.actors[2].stat_initiative() / speed - 1.5).abs() < 0.001);
    assert!(b.actors[2].perks & PERK_OVERWHELM != 0 && b.actors[3].perks & PERK_OVERWHELM == 0, "only draugr");
    check_morale_dir(&mut b, 0, 1, 0);
    assert_eq!(b.actors[0].morale, MORALE_CONFIDENT);
}

#[test]
fn the_banshees_veil_stops_the_blows_of_the_fearful() {
    let lost = |morale: i64, ranged: bool| {
        let mut b = scene(vec![unit(1, 0, 5, 5), dead(2, 5, 6, slash(), &["whimpering_veil"])]);
        b.actors[0].morale = morale as i8;
        b.actors[0].brav = -100;
        let prof = AttackProfile { no_hitchance: true, is_ranged: ranged, ..AttackProfile::primary_of(&b.actors[0]) };
        execute_attack(&mut b, 0, 1, &prof);
        140 - b.actors[1].hp
    };
    assert_eq!(lost(3, false), 0, "one check below Confident, and he fails it");
    assert!(lost(4, false) > 0, "the Confident need none");
    assert!(lost(3, true) > 0, "arrows do not care");
}

fn vampire(id: i64, x: i64, y: i64) -> Value {
    let mut v = dead(id, x, y, json!([["actives.cleave", 4, 0, 1, 1, 0, HIT], ["actives.darkflight", 4, 0, 1, 6, 0, 8]]), &["vampire"]);
    v["ap"] = json!(8);
    v["apMax"] = json!(8);
    v
}

fn gap(b: &FlatBattleState, uid: usize, other: usize) -> i32 {
    b.map.tile_dist(b.actors[uid].tile, b.actors[other].tile)
}

#[test]
fn a_vampire_flies_to_the_soft_target_and_strikes() {
    let mut archer = unit(3, 0, 5, 3);
    archer["rng"] = json!(true);
    let mut b = scene(vec![unit(1, 0, 5, 5), vampire(2, 5, 9), archer]);
    b.actors[2].flags |= FL_IS_RANGED;
    on_actor_turn_start(&mut b, 1);
    assert_eq!(step_actor_regime(&mut b, 1, REGIME_ENEMY_AGGRO), 1);
    assert!(gap(&b, 1, 2) == 1 && b.actors[1].ap == 4, "past the front man, for 4 points");
    assert_eq!(step_actor_regime(&mut b, 1, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(b.actors[1].ap, 0, "and it had the points to strike");
}

#[test]
fn a_vampire_out_of_range_flies_as_far_as_it_can() {
    let set = || {
        let mut b = scene(vec![unit(1, 0, 5, 1), vampire(2, 5, 12)]);
        on_actor_turn_start(&mut b, 1);
        b
    };
    let mut b = set();
    assert_eq!(gap(&b, 1, 0), 11);
    assert_eq!(step_actor_regime(&mut b, 1, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(gap(&b, 1, 0), 5);

    // The model's own action, with a landing tile it cannot reach.
    let mut b = set();
    let beside = b.map.neighbors[b.actors[0].tile as usize][0];
    let far = EnemyBcCand { act_type: EACT_MOVE_FLANK, sub_op: ESUB_DARKFLIGHT, dest_tile: beside, target_uid: 0, ap_cost: 4, fat_cost: 0, aux_tile: -1 };
    assert_eq!(execute_enemy_bc_cand(&mut b, 1, &far), 1);
    assert!(b.actors[1].ap == 4 && b.map.tile_dist(b.actors[1].tile, beside) < 11 - 4);

    // And the actions it is offered are all within range.
    let b = set();
    let (cands, n) = generate_enemy_bc_cands_v6(&b, 1);
    let flights: Vec<_> = cands[..n].iter().filter(|c| c.sub_op == ESUB_DARKFLIGHT).collect();
    assert!(!flights.is_empty() && flights.iter().all(|c| b.map.tile_dist(b.actors[1].tile, c.dest_tile) <= 6));
}

#[test]
fn a_vampire_among_walkers_waits_out_the_first_round() {
    let first = |walkers: i64, round: u16| {
        let mut units = vec![unit(1, 0, 5, 3), vampire(2, 5, 9)];
        units.extend((0..walkers).map(|i| dead(10 + i, 2 + i, 11, slash(), &[])));
        let mut b = scene(units);
        b.round = round;
        on_actor_turn_start(&mut b, 1);
        let result = step_actor_regime(&mut b, 1, REGIME_ENEMY_AGGRO);
        (result, gap(&b, 1, 0) < 6)
    };
    assert_eq!(first(7, 1), (2, false));
    assert_eq!(first(3, 1), (1, true), "not in a small company");
}

#[test]
fn a_vampire_with_foes_at_hand_stays() {
    let mut b = scene(vec![unit(1, 0, 5, 5), vampire(2, 5, 6), unit(3, 0, 9, 9)]);
    on_actor_turn_start(&mut b, 1);
    let tile = b.actors[1].tile;
    step_actor_regime(&mut b, 1, REGIME_ENEMY_AGGRO);
    assert!(b.actors[1].tile == tile && b.actors[1].ap == 4);
}

/// Three brothers in a row and an enemy with one skill, five tiles from the middle one.
fn caster_scene(skill: Value, bravery: i16) -> FlatBattleState {
    let mut b = scene(vec![unit(1, 0, 5, 5), unit(2, 0, 6, 5), unit(3, 0, 4, 5), dead(4, 5, 10, json!([skill]), &[]), unit(5, 0, 12, 5)]);
    for uid in 0..5 { b.actors[uid].brav = bravery; }
    b.actors[3].morale = MORALE_IGNORE;
    on_actor_turn_start(&mut b, 3);
    b
}

#[test]
fn a_scream_is_four_checks_within_three_tiles() {
    let skill = json!(["actives.horrific_scream", 6, 0, 1, 3, 0, 8]);
    let mut b = caster_scene(skill.clone(), -100);
    b.actors[0].morale = MORALE_CONFIDENT;
    let start = b.actors[3].tile;
    b.occ_actor[start as usize] = -1;
    let near = b.map.neighbors[b.map.neighbors[b.actors[0].tile as usize][2] as usize][2];
    b.actors[3].tile = near;
    b.occ_actor[near as usize] = 3;
    assert_eq!(step_actor_regime(&mut b, 3, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(b.actors[..3].iter().filter(|a| a.morale == MORALE_FLEEING).count(), 1);
    assert_eq!(b.actors[3].ap, 3);

    let far = EnemyBcCand { act_type: EACT_MORALE_CASTER, sub_op: ESUB_HORRIFIC_SCREAM, dest_tile: start, target_uid: 0, ap_cost: 6, fat_cost: 0, aux_tile: -1 };
    let mut b = caster_scene(skill, -100);
    let ap = b.actors[3].ap;
    execute_enemy_bc_cand(&mut b, 3, &far);
    assert!(b.actors[0].morale == MORALE_STEADY && b.actors[3].ap == ap, "five tiles are too far");
}

#[test]
fn horror_costs_its_victims_a_turn() {
    let mut b = caster_scene(json!(["actives.horror", 6, 0, 1, 7, 0, 8]), -100);
    assert_eq!(step_actor_regime(&mut b, 3, REGIME_ENEMY_AGGRO), 1);
    for uid in 0..3 {
        assert!(b.actors[uid].morale == MORALE_WAVERING && b.actors[uid].is_stunned());
    }
    assert!(!b.actors[4].is_stunned() && b.actors[4].morale == MORALE_STEADY, "too far from the others");
    assert_eq!(b.actors[3].ap, 3);

    let mut b = caster_scene(json!(["actives.horror", 6, 0, 1, 7, 0, 8]), 400);
    step_actor_regime(&mut b, 3, REGIME_ENEMY_AGGRO);
    assert!(b.actors[..3].iter().all(|a| a.morale == MORALE_STEADY && !a.is_stunned()), "the brave stand");
}

#[test]
fn miasma_lies_three_rounds_and_hurts_who_stays() {
    let mut b = caster_scene(json!(["actives.miasma", 6, 0, 1, 8, 0, 8]), 50);
    assert_eq!(step_actor_regime(&mut b, 3, REGIME_ENEMY_AGGRO), 1);
    assert!(b.miasma.len() == 7 && b.miasma.iter().all(|c| c.1 == 3));
    assert_eq!(b_hp(&b), 140, "nothing on casting");
    ends_turn(&mut b, 0);
    assert!((5..=10).contains(&(140 - b_hp(&b))));
    // The same men are not worth a second cloud.
    assert!(crate::combat::miasma_spot(&b, 3).is_none_or(|spot| b.map.tile_dist(spot.tile, b.actors[4].tile) <= 1));
}
