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
fn a_vampire_out_of_range_does_not_fly() {
    let set = || {
        let mut b = scene(vec![unit(1, 0, 5, 1), vampire(2, 5, 12)]);
        on_actor_turn_start(&mut b, 1);
        b
    };
    let mut b = set();
    assert_eq!(gap(&b, 1, 0), 11);
    step_by_script(&mut b, 1);
    assert_eq!((gap(&b, 1, 0), b.actors[1].ap), (11, b.actors[1].ap_max), "nobody to land beside");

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

/// The greater flesh golem at (5, 6) with 12 action points and foes that cannot be missed.
fn golem_scene(foes: &[(i64, i64)]) -> FlatBattleState {
    let mut golem = dead(1, 5, 6, json!([
        ["actives.greater_flesh_golem_attack", 4, 20, 1, 1, 0, HIT, 100, 0, 25],
        ["actives.corpse_hurl_skill", 8, 30, 2, 4, 0, HIT | 2 | 4, 241, 110, 40],
        ["actives.flurry_skill", 12, 30, 1, 1, -15, HIT | 2, 224, 65, 20],
        ["actives.spike_skill", 12, 30, 1, 1, 0, HIT | 2, 100, 90, 20],
    ]), &[]);
    golem["ap"] = json!(12);
    golem["apMax"] = json!(12);
    golem["dMin"] = json!(35);
    golem["dMax"] = json!(50);
    let mut units = vec![golem];
    units.extend(foes.iter().enumerate().map(|(i, &(x, y))| unit(2 + i as i64, 0, x, y)));
    let mut b = scene(units);
    for a in &mut b.actors[1..=foes.len()] {
        (a.hp, a.hp_max, a.r1_mdef_unbaked, a.r1_rdef_unbaked) = (2000, 2000, -200.0, -200.0);
        a.mdef = -200;
        a.rdef = -200;
        a.base_mdef = -200;
        a.base_rdef = -200;
    }
    on_actor_turn_start(&mut b, 0);
    b
}

fn wounded(b: &FlatBattleState) -> Vec<i16> {
    b.actors[1..b.n_actors].iter().map(|a| 2000 - a.hp).collect()
}

#[test]
fn a_greater_flesh_golem_uses_its_whole_arsenal() {
    // Two foes beside it, not in a line.
    let mut b = golem_scene(&[(5, 5), (5, 7), (5, 9)]);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    let lost = wounded(&b);
    assert!(lost[0] > 150 && lost[1] > 150 && lost[2] == 0 && b.actors[0].ap == 0, "a flurry on both: {lost:?}");

    // Two in a line.
    let mut b = golem_scene(&[(5, 5), (5, 4)]);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    let lost = wounded(&b);
    assert!(lost.iter().all(|&hp| (105..=225).contains(&hp)) && b.actors[0].ap == 0, "one spike, three times a plain blow, through both: {lost:?}");

    // One alone is worth plain blows, which stun.
    let mut b = golem_scene(&[(5, 5)]);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    assert!(b.actors[1].is_stunned() && b.actors[0].ap == 8);

    // It walks up to whom it can reach; tied down it throws a corpse, which hits the man next to the target as well.
    let hurls = |tied: bool| {
        let mut b = golem_scene(&[(5, 3), (5, 2)]);
        if tied { b.actors[0].effects |= EFF_ROOTED; }
        step_by_script(&mut b, 0);
        wounded(&b) != [0, 0]
    };
    assert_eq!((hurls(false), hurls(true)), (false, true));
    let mut b = golem_scene(&[(5, 3), (5, 2)]);
    b.actors[0].effects |= EFF_ROOTED;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    let mut lost = wounded(&b);
    lost.sort();
    assert!((20..=40).contains(&lost[0]) && lost[1] >= 100 && b.actors[0].ap == 4, "{lost:?}");
}

#[test]
fn a_flying_skull_explodes_next_to_its_target() {
    let skull = || {
        let mut skull = dead(2, 5, 7, json!([["actives.explode", 2, 0, 0, 0, 0, HIT]]), &[]);
        skull["noWep"] = json!(true);
        skull["ap"] = json!(6);
        skull["apMax"] = json!(6);
        skull
    };
    let mut b = scene(vec![unit(1, 0, 5, 5), skull(), dead(3, 6, 5, slash(), &[]), unit(4, 0, 12, 12)]);
    on_actor_turn_start(&mut b, 1);
    assert_eq!(step_actor_regime(&mut b, 1, REGIME_ENEMY_AGGRO), 1);
    assert!(gap(&b, 1, 0) == 1 && b.actors[1].alive(), "it comes close first");
    assert_eq!(step_actor_regime(&mut b, 1, REGIME_ENEMY_AGGRO), 1);
    assert!(!b.actors[1].alive() && (20..=40).contains(&(140 - b_hp(&b))));
    if gap(&b, 1, 2) == 1 {
        assert!((10..=20).contains(&(140 - b.actors[2].hp)), "half for its own side");
    }

    // Killed by somebody else it goes off as well.
    let mut b = scene(vec![unit(1, 0, 5, 6), skull()]);
    on_actor_killed(&mut b, Some(0), 1, false);
    assert!((20..=40).contains(&(140 - b_hp(&b))));
}

#[test]
fn a_fault_finder_blows_up_corpses_and_never_walks() {
    let set = |men: &[(i64, i64)], skills: Value| {
        let mut units = vec![dead(1, 5, 12, skills, &[])];
        units.extend(men.iter().enumerate().map(|(i, &(x, y))| unit(2 + i as i64, 0, x, y)));
        let mut b = scene(units);
        let corpse = 5 * 16 + 5;
        b.corpse_tile[corpse] = CORPSE_PRESENT;
        on_actor_turn_start(&mut b, 0);
        b
    };
    let explode = json!(["actives.corpse_explosion", 8, 10, 1, 99, 0, 8]);
    let pull = json!(["actives.flesh_pull", 6, 20, 1, 99, 0, HIT]);
    let mut b = set(&[(5, 4), (5, 6), (9, 5)], json!([explode, pull]));
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    assert!([1, 2].iter().all(|&i| (25..=50).contains(&(140 - b.actors[i].hp))) && b.actors[3].hp == 140);
    assert!(b.corpse_tile[5 * 16 + 5] == 0 && b.miasma.len() == 7 && b.actors[0].ap == 1);

    // Nobody stands by the corpse: he drags one there, and the next turn is for the explosion.
    let mut b = set(&[(5, 2), (5, 7)], json!([explode, pull]));
    b.actors[0].side = 1;
    let before: Vec<i16> = b.actors[1..3].iter().map(|a| a.tile).collect();
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    assert_eq!(b.actors[0].ap, 3);
    let moved: Vec<usize> = (1..3).filter(|&i| b.actors[i].tile != before[i - 1]).collect();
    assert_eq!(moved.len(), 1);
    assert!(b.map.tile_dist(b.actors[moved[0]].tile, 5 * 16 + 5) <= 1 && b.actors[moved[0]].stagger_turns > 0);

    let mut b = set(&[(5, 2)], json!([pull]));
    b.corpse_tile[5 * 16 + 5] = 0;
    let tile = b.actors[0].tile;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 0);
    assert_eq!(b.actors[0].tile, tile);
}

#[test]
fn wither_halves_the_best_man() {
    let mut b = scene(vec![dead(1, 5, 9, json!([["actives.wither", 3, 10, 1, 7, 0, HIT]]), &[]), unit(2, 0, 5, 5), unit(3, 0, 6, 5)]);
    b.actors[2].msk = 120;
    let before = (b.actors[2].stat_initiative(), b.actors[2].fat_max, b.actors[2].dmg_tot_mult, b.actors[2].fat_rec);
    on_actor_turn_start(&mut b, 0);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    let a = &b.actors[2];
    assert!(a.withered_turns == 2 && b.actors[1].withered_turns == 0 && b.actors[0].ap == 6);
    assert!((a.dmg_tot_mult / before.2 - 0.5).abs() < 0.001 && (a.fat_max - before.1 / 2).abs() <= 1 && a.fat_rec == before.3 - 10);
    assert!((a.stat_initiative() / before.0 - 0.5).abs() < 0.05);
    for _ in 0..2 { b.actors[2].recover_from_withering(); }
    assert!((b.actors[2].dmg_tot_mult / before.2 - 1.0).abs() < 0.001 && b.actors[2].fat_rec == before.3);
}

#[test]
fn the_drummer_drums_for_the_tired_and_stays_out_of_the_fight() {
    let set = |fatigue: i16| {
        let mut drummer = dead(1, 5, 9, json!([["actives.drums_of_war", 6, 15, 0, 0, 0, 8]]), &[]);
        drummer["isUd"] = json!(false);
        let mut b = scene(vec![drummer, unit(2, 1, 5, 6), unit(3, 1, 6, 9), unit(4, 0, 5, 5)]);
        b.actors[1].fat = fatigue;
        b.actors[2].fat = 5;
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = set(40);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    assert_eq!((b.actors[1].fat, b.actors[2].fat, b.actors[0].fat, b.actors[0].ap), (25, 0, 0, 3));
    let tile = b.actors[0].tile;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 0);
    assert_eq!(b.actors[0].tile, tile, "behind those who fight");
    b.actors[0].ap = 9;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 0, "a drummed man hears no second drum");
    assert_eq!(b.actors[1].fat, 25);

    let mut b = set(10);
    step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO);
    assert_eq!(b.actors[1].fat, 10, "nobody is tired enough");
}

#[test]
fn a_beastmaster_cracks_his_whip_while_unholds_live() {
    let set = |unhold: bool| {
        let mut master = dead(1, 5, 9, json!([["actives.whip", 4, 12, 1, 3, 0, HIT], ["actives.crack_the_whip", 4, 10, 0, 0, 0, 8]]), &[]);
        master["isUd"] = json!(false);
        let mut beast = unit(2, 1, 6, 9);
        beast["isUnhold"] = json!(unhold);
        let mut b = scene(vec![master, beast, unit(3, 0, 5, 1)]);
        b.actors[1].morale = MORALE_WAVERING;
        on_actor_turn_start(&mut b, 0);
        let tile = b.actors[0].tile;
        step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO);
        (b.actors[0].ap, b.actors[0].tile == tile, b.actors[1].morale, b.actors[1].ap)
    };
    assert_eq!(set(true), (5, true, MORALE_WAVERING, 9), "no gift to the beast");
    assert!(!set(false).1);
}

fn necromancer(id: i64, x: i64, y: i64) -> Value {
    let mut n = dead(id, x, y, json!([["actives.raise_undead", 3, 10, 1, 99, 0, 8], ["actives.possess_undead", 3, 10, 1, 99, 0, 8]]), &[]);
    n["isUd"] = json!(false);
    n["isCaster"] = json!(true);
    n
}

fn zombie(id: i64, x: i64, y: i64) -> Value {
    let mut z = dead(id, x, y, slash(), &[]);
    z["isZomb"] = json!(true);
    z["ap"] = json!(6);
    z["apMax"] = json!(6);
    z
}

fn at(x: usize, y: usize) -> usize {
    x * 16 + y
}

#[test]
fn a_necromancer_raises_the_corpse_closest_to_the_foes_from_afar() {
    let set = |foes: &[(i64, i64)]| {
        let mut units = vec![necromancer(1, 5, 14)];
        units.extend(foes.iter().enumerate().map(|(i, &(x, y))| unit(2 + i as i64, 0, x, y)));
        let mut b = scene(units);
        for (tile, hp) in [(at(5, 3), 60), (at(12, 14), 200)] {
            b.corpse_tile[tile] = CORPSE_PRESENT;
            b.corpse_max_hp[tile] = hp;
        }
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = set(&[(5, 2)]);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    assert!(b.occ_actor[at(5, 3)] == 2 && b.occ_actor[at(12, 14)] < 0, "eleven tiles away, next to the man");
    // Engaged, he fights or runs like anybody else.
    let mut b = set(&[(5, 2), (5, 13)]);
    step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO);
    assert_eq!(b.n_actors, 3);
    let (cands, n) = generate_enemy_bc_cands_v6(&set(&[(5, 2), (5, 13)]), 0);
    assert!(cands[..n].iter().all(|c| c.sub_op != ESUB_RAISE_UNDEAD && c.sub_op != ESUB_POSSESS));
}

#[test]
fn possession_gives_twelve_points_until_the_zombies_turn_ends() {
    let set = || {
        let mut skeleton = dead(3, 5, 6, slash(), &[]);
        skeleton["isSkel"] = json!(true);
        let mut b = scene(vec![necromancer(1, 5, 14), zombie(2, 6, 6), skeleton, unit(4, 0, 5, 4)]);
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = set();
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    assert!(b.actors[1].possessed_turns > 0 && b.actors[2].possessed_turns == 0, "zombies only");
    assert_eq!((b.actors[1].ap, b.actors[1].dynamic_ap_max(), b.actors[0].ap), (12, 12, 6));
    ends_turn(&mut b, 1);
    assert!(b.actors[1].possessed_turns == 0 && b.actors[1].dynamic_ap_max() == 6);

    let mut b = set();
    step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO);
    apply_direct_hp_damage(&mut b, 3, 0, 9);
    assert!(b.actors[1].possessed_turns > 0);
    apply_direct_hp_damage(&mut b, 3, 0, 10);
    assert_eq!(b.actors[1].possessed_turns, 0, "a wound of 10 breaks his hold");

    // One the client reports has 12 points already.
    let mut held = zombie(2, 6, 6);
    held["apMax"] = json!(12);
    held["posT"] = json!(1);
    let mut b = scene(vec![necromancer(1, 5, 14), held, unit(3, 0, 5, 4)]);
    assert_eq!(b.actors[1].dynamic_ap_max(), 12);
    on_actor_killed(&mut b, Some(2), 0, false);
    assert_eq!(b.actors[1].dynamic_ap_max(), 6);
}

#[test]
fn whoever_a_zombie_kills_rises_for_it() {
    let set = |killer: Value, decapitated: bool| {
        let mut b = scene(vec![killer, unit(2, 0, 5, 5), unit(3, 0, 12, 12)]);
        on_actor_killed(&mut b, Some(0), 1, decapitated);
        for _ in 0..3 { start_new_round(&mut b); }
        b
    };
    let b = set(zombie(1, 5, 6), false);
    assert_eq!(b.n_actors, 4);
    let risen = &b.actors[3];
    assert!(risen.side == 1 && risen.alive() && risen.flags & FL_IS_ZOMBIE != 0 && risen.tile as usize == at(5, 5));
    assert_eq!(set(zombie(1, 5, 6), true).n_actors, 3, "not without a head");
    assert_eq!(set(dead(1, 5, 6, slash(), &[]), false).n_actors, 3, "only zombies do that");
}

#[test]
fn a_shaman_opens_each_barrow_once() {
    let set = |draugr: &[(i64, i64)]| {
        let skill = json!([["actives.rf_ancestral_summons", 5, 0, 1, 99, 0, 8]]);
        let mut units = vec![dead(1, 5, 14, skill, &["shaman_chant", "draugr"]), unit(2, 0, 5, 2)];
        units.extend(draugr.iter().enumerate().map(|(i, &(hp, xp))| {
            let mut d = dead(3 + i as i64, 10 + i as i64, 13, slash(), &["draugr", "frostbound"]);
            d["hp"] = json!(hp);
            d["hpMax"] = json!(hp);
            d["xp"] = json!(xp);
            d
        }));
        let mut b = scene(units);
        for (i, a) in b.actors[2..2 + draugr.len()].iter_mut().enumerate() { a.xp_val = draugr[i].1 as i16; }
        for tile in [at(5, 5), at(12, 14)] { std::sync::Arc::make_mut(&mut b.map).static_blocked[tile] = 1; }
        b.graves.barrows = Some(vec![at(5, 5) as i16, at(12, 14) as i16]);
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = set(&[(120, 200), (160, 350)]);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    let risen = b.actors[4];
    assert!(b.n_actors == 5 && b.map.tile_dist(risen.tile, at(5, 5) as i16) == 1, "by the barrow closer to the foe");
    assert!(risen.hp == 120 && risen.xp_val == 200 && risen.side == 1 && risen.talents.has(Talent::Frostbound), "not of the best kind");
    assert_eq!(b.graves.barrows.as_deref(), Some(&[at(12, 14) as i16][..]));
    assert_eq!(b.actors[0].ap, 4);
    b.actors[0].ap = 9;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    b.actors[0].ap = 9;
    step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO);
    assert_eq!(b.n_actors, 6, "both are empty now");

    // With no draugr in sight it is one of the three common kinds.
    let mut b = set(&[]);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    assert!([120, 160, 200].contains(&b.actors[2].hp) && b.actors[2].talents.has(Talent::Draugr));
}

#[test]
fn the_client_reports_the_barrows_that_still_hold_somebody() {
    let mut v = json!({"w":16,"h":16,"round":2,"rootId":1,"tq":[1,2],"tiles":[],
        "actors":[unit(1, 0, 5, 5), dead(2, 9, 9, slash(), &[])]});
    let read = |v: &Value| parse_live_public_json(&v.to_string(), 1).unwrap().0.graves.barrows;
    assert_eq!(read(&v), None);
    v["barrows"] = json!([[3, 4], [7, 1]]);
    assert_eq!(read(&v), Some(vec![at(3, 4) as i16, at(7, 1) as i16]));
}

#[test]
fn a_ghost_comes_within_reach_of_its_scream_and_never_falls_back() {
    let set = |morale: i64, y: i64| {
        let mut ghost = dead(1, 5, 14, json!([["actives.horrific_scream", 6, 0, 1, 3, 0, 8], ["actives.ghastly_touch", 4, 0, 1, 1, 0, HIT]]), &[]);
        ghost["isGhost"] = json!(true);
        ghost["isGhostCls"] = json!(true);
        ghost["hp"] = json!(1);
        ghost["hpMax"] = json!(1);
        let mut man = unit(2, 0, 5, y);
        man["mor"] = json!(morale);
        let mut b = scene(vec![ghost, man]);
        on_actor_turn_start(&mut b, 0);
        b
    };
    let walks = |b: &FlatBattleState| {
        let (cands, n) = generate_enemy_bc_cands_v6(b, 0);
        cands[..n].iter().filter(|c| c.dest_tile >= 0 && c.act_type != EACT_STEP_AND_ATTACK)
            .map(|c| b.map.tile_dist(c.dest_tile, b.actors[1].tile)).collect::<Vec<_>>()
    };
    let near = |b: &FlatBattleState| walks(b).into_iter().min().unwrap();
    assert_eq!(near(&set(3, 8)), 3, "to scream");
    assert_eq!(near(&set(5, 10)), 1, "nobody to scare, so to touch");
    let close = set(3, 11);
    assert!(walks(&close).iter().all(|&d| d <= 3), "it keeps no distance");
}

#[test]
fn ghosts_among_walkers_let_them_go_first() {
    let set = |round: u16| {
        let mut ghost = dead(1, 5, 14, json!([["actives.horrific_scream", 6, 0, 1, 3, 0, 8]]), &[]);
        ghost["isGhostCls"] = json!(true);
        let mut units = vec![ghost, unit(2, 0, 5, 2)];
        units.extend((0..7).map(|i| dead(10 + i, 3 + i, 13, slash(), &[])));
        let mut b = scene(units);
        b.round = round;
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = set(1);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 2);
    b.actors[0].wait_spent = 1;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 0);
    let mut b = set(3);
    b.actors[0].wait_spent = 1;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
}

#[test]
fn a_vampire_lord_curses_the_strongest_and_stays_where_he_can_strike_two() {
    let set = |foes: &[(i64, i64, i64)]| {
        let mut lord = vampire(1, 5, 8);
        let mut skills = lord["skSlots"].as_array().unwrap().clone();
        skills.push(json!(["actives.rf_sanguine_curse", 3, 0, 1, 7, 0, 8]));
        lord["skSlots"] = json!(skills);
        let mut units = vec![lord];
        units.extend(foes.iter().enumerate().map(|(i, &(x, y, hp))| {
            let mut u = unit(2 + i as i64, 0, x, y);
            u["hp"] = json!(hp);
            u
        }));
        let mut b = scene(units);
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = set(&[(5, 9, 60), (5, 4, 140)]);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
    assert_eq!((b.actors[1].sanguine_turns, b.actors[2].sanguine_turns), (0, 2));

    // Two whole men next to each other hold him, although a dying archer is within his flight.
    let mut crowd = set(&[(5, 9, 140), (5, 7, 140), (5, 3, 5)]);
    let archer = &mut crowd.actors[3];
    archer.flags |= FL_IS_RANGED;
    archer.morale = MORALE_FLEEING;
    let ring = crowd.map.neighbors[crowd.actors[0].tile as usize];
    for (foe, dir) in [(1usize, 0usize), (2, 1)] {
        let old = crowd.actors[foe].tile;
        crowd.occ_actor[old as usize] = -1;
        crowd.actors[foe].tile = ring[dir];
    }
    for foe in [1, 2] { crowd.occ_actor[crowd.actors[foe].tile as usize] = foe as i16; }
    let here = crowd.actors[0].tile;
    let mut alone = crowd.clone();
    alone.occ_actor[alone.actors[2].tile as usize] = -1;
    alone.actors[2].flags &= !FL_ALIVE;
    step_actor_regime(&mut crowd, 0, REGIME_ENEMY_AGGRO);
    assert_eq!(crowd.actors[0].tile, here);
    step_actor_regime(&mut alone, 0, REGIME_ENEMY_AGGRO);
    assert_ne!(alone.actors[0].tile, here, "one man does not hold him");
}

#[test]
fn zombies_and_draugr_raise_and_split_no_shields() {
    let set = |keys: &[&str], zombie: bool| {
        let skills = json!([["actives.chop", 4, 0, 1, 1, 0, HIT], ["actives.shieldwall", 4, 0, 0, 0, 0, 8],
            ["actives.split_shield", 4, 0, 1, 1, 0, HIT], ["actives.rf_hook_shield", 3, 0, 1, 1, 0, 8]]);
        let mut u = dead(1, 5, 5, skills, keys);
        u["isZomb"] = json!(zombie);
        u["hasSh"] = json!(true);
        u["shC"] = json!(40);
        u["shM"] = json!(15);
        let mut foe = unit(2, 0, 5, 4);
        foe["hasSh"] = json!(true);
        foe["shC"] = json!(20);
        foe["shM"] = json!(20);
        let mut b = scene(vec![u, foe]);
        on_actor_turn_start(&mut b, 0);
        step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO);
        b.actors[0].ap = 9;
        let (cands, n) = generate_enemy_bc_cands_v6(&b, 0);
        (cands[..n].iter().any(|c| c.act_type == EACT_SHIELDWALL || c.sub_op == ESUB_SPLIT_SHIELD || c.sub_op == ESUB_HOOK_SHIELD),
            cands[..n].iter().any(|c| c.act_type == EACT_ATTACK_MELEE))
    };
    assert_eq!(set(&["draugr"], false), (false, true));
    assert_eq!(set(&[], true), (false, true));
    assert!(set(&[], false).0, "a skeleton does");
}

#[test]
fn the_commands_of_the_ancient_dead_end_with_their_commander() {
    let legion = |id: i64, x: i64, y: i64, keys: &[&str], near: bool| {
        let mut u = dead(id, x, y, json!([["actives.slash", 4, 0, 1, 1, 0, HIT], ["actives.shieldwall", if near { 0 } else { 4 }, 0, 0, 0, 0, 8]]), keys);
        u["isSkel"] = json!(true);
        u["hasSh"] = json!(true);
        u["shC"] = json!(40);
        u
    };
    let mut b = scene(vec![legion(1, 5, 5, &["decanus", "centurion", "legatus"], true), legion(2, 5, 7, &[], true), legion(3, 5, 14, &[], false),
        unit(4, 0, 12, 12)]);
    let facts = |b: &FlatBattleState, uid: usize| {
        let a = &b.actors[uid];
        (a.brav, a.stat_initiative(), a.dmg_tot_mult, a.recv_tot, a.slot_ap_fat(SSID_SHIELDWALL, 4, 0).0)
    };
    let (near, far) = (facts(&b, 1), facts(&b, 2));
    b.refresh_dynamic_auras();
    assert_eq!((facts(&b, 1), facts(&b, 2)), (near, far), "the live values hold it already");
    on_actor_killed(&mut b, Some(3), 0, false);
    let lost = facts(&b, 1);
    assert_eq!((near.0 - lost.0, near.4, lost.4), (30, 0, 4));
    assert!((near.1 - lost.1) as i32 >= 25, "{near:?} {lost:?}");
    assert!((near.2 / lost.2 - 1.1).abs() < 1e-3 && (near.3 / lost.3 - 0.9).abs() < 1e-3);
    assert_eq!(facts(&b, 2), far);
}

#[test]
fn a_fresh_barbarian_changes_places_with_a_spent_one() {
    let set = |front_hp: i64, back_hp: i64| {
        let skills = json!([["actives.chop", 4, 10, 1, 1, 0, HIT], ["actives.barbarian_fury", 3, 5, 1, 1, 0, 8]]);
        let brute = |id: i64, y: i64, hp: i64| {
            let mut u = unit(id, 1, 5, y);
            u["skSlots"] = skills.clone();
            u["hp"] = json!(hp);
            u
        };
        let mut b = scene(vec![brute(1, 7, back_hp), brute(2, 6, front_hp), unit(3, 0, 5, 5)]);
        on_actor_turn_start(&mut b, 0);
        let tiles = [b.actors[0].tile, b.actors[1].tile];
        let code = step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO);
        (code == 1 && [b.actors[1].tile, b.actors[0].tile] == tiles, b.actors[0].ap, b.actors[0].fat)
    };
    assert_eq!(set(40, 140), (true, 6, 5));
    assert!(!set(140, 140).0 && !set(40, 50).0);
}

#[test]
fn a_censer_leaves_miasma_where_it_strikes() {
    let set = |sid: &str| {
        let mut b = scene(vec![dead(1, 5, 5, json!([[sid, 4, 9, 1, 2, 0, HIT]]), &[]), unit(2, 0, 5, 4)]);
        on_actor_turn_start(&mut b, 0);
        assert_eq!(step_actor_regime(&mut b, 0, REGIME_ENEMY_AGGRO), 1);
        b.miasma
    };
    assert_eq!(set("actives.censer_strike"), vec![(at(5, 4) as i16, 3, -1)]);
    assert!(set("actives.slash").is_empty());
}

#[test]
fn draugr_leaders_barrow_dread_fow_chant_bodyguards_and_beast_auras_hold_true() {
    // 1. `effects.pale_barrow_dread` (`barrow_dread`) marks foes within 2 tiles with 2-turn `EFF_PALE_PREY` on morale drop,
    // and spawning a Lich King pet (`PFLAG_LICH`) grants `BarrowDread` + `DeadCommand` + `+1 reach`.
    let lich_king = dead(1, 5, 5, slash(), &["barrow_dread", "dead_command"]);
    let mut timid_near = unit(2, 0, 5, 7);
    (timid_near["brav"], timid_near["mor"]) = (json!(5), json!(MORALE_STEADY));
    let mut timid_far = unit(3, 0, 5, 9);
    (timid_far["brav"], timid_far["mor"]) = (json!(5), json!(MORALE_STEADY));
    let start_bd = scene(vec![lich_king, timid_near, timid_far]);
    let mut marked = 0;
    for seed in 1..40 {
        let mut b = start_bd.clone();
        b.rng = FastRng::new(seed);
        on_actor_turn_start(&mut b, 0);
        assert_eq!(b.actors[2].prey_turns, 0, "foe at dist 4 is outside Barrow Dread");
        if (b.actors[1].effects & EFF_PALE_PREY) != 0 && b.actors[1].prey_turns == 2 {
            marked += 1;
        }
    }
    assert!(marked > 20, "Barrow Dread marks dist-2 foe on morale drop, got {marked}");

    let mut chief = unit(1, 0, 6, 6);
    chief["isChief"] = json!(true);
    let mut b_pet = scene(vec![chief, dead(2, 12, 12, slash(), &[])]);
    b_pet.actors[0].skills |= SK_UNLEASH_LICH;
    let adj = b_pet.map.neighbors[b_pet.actors[0].tile as usize][0];
    let def_reach = FlatActor::default().reach;
    assert!(crate::policy::spawn_pet_from_profile(&mut b_pet, 0, adj));
    assert!(b_pet.actors[2].talents.has(Talent::BarrowDread) && b_pet.actors[2].talents.has(Talent::DeadCommand));
    assert_eq!(b_pet.actors[2].reach, def_reach + 1);

    // 2. Champion Leader Aura (`champBrv` / `EFF_CHAMPION` on `RF_DraugrHeroChampion` or living champion):
    // unbakes `champBrv` at root without double-counting, and drops when the champion falls!
    let mut hero_champ = dead(1, 5, 5, slash(), &["draugr"]);
    (hero_champ["isChamp"], hero_champ["brav"]) = (json!(true), json!(120));
    let mut thrall = unit(2, 1, 5, 7);
    (thrall["brav"], thrall["champBrv"]) = (json!(68), json!(18.0));
    let mut b_ch = scene(vec![hero_champ, thrall, unit(3, 0, 12, 12)]);
    assert!((b_ch.actor_effective_bravery(1) - 68.0).abs() < 0.5, "root bravery unbaked+reapplied = 68, got {}", b_ch.actor_effective_bravery(1));
    on_actor_killed(&mut b_ch, Some(2), 0, false);
    b_ch.actors[1].morale = MORALE_STEADY;
    assert!((b_ch.actor_effective_bravery(1) - 50.0).abs() < 0.5, "champion death drops +18 inspiration, got {}", b_ch.actor_effective_bravery(1));

    // 3. FoW `barrow_chanted` keeps `chanted[0] = true` (`top_morale(0) == MORALE_STEADY`) even when shaman is unseen!
    let mut chanted_bro = unit(1, 0, 5, 5);
    (chanted_bro["tal"], chanted_bro["mor"]) = (json!(["barrow_chanted"]), json!(MORALE_CONFIDENT));
    let b_fow = scene(vec![chanted_bro, dead(2, 10, 10, slash(), &["draugr"])]);
    assert!(b_fow.is_chanted(0) && b_fow.top_morale(0) == MORALE_STEADY && b_fow.actors[0].morale == MORALE_STEADY);

    // 4. 2H Draugr Shaman Bodyguard (`taste.wards`, `is2H: true`, `draugr`) guards `rf_draugr_shaman` (`tgtA: 300`),
    // waiting before the shaman acts and posting within 2 tiles instead of charging across the map.
    let mut shaman = dead(1, 6, 12, slash(), &["draugr", "shaman_chant"]);
    shaman["tgtA"] = json!(300);
    let mut huskarl_bg = dead(2, 6, 13, slash(), &["draugr"]);
    (huskarl_bg["is2H"], huskarl_bg["ai"]) = (json!(true), json!({"ag":"b"}));
    let mut b_bg = scene(vec![shaman, huskarl_bg, unit(3, 0, 6, 8)]);
    b_bg.actors[1].taste.wards = true;
    on_actor_turn_start(&mut b_bg, 1);
    assert_eq!(crate::policy::step_by_script(&mut b_bg, 1), Some(2), "bodyguard waits while shaman has not acted");
    b_bg.actors[0].is_turn_done = 1;
    assert_eq!(crate::policy::step_by_script(&mut b_bg, 1), Some(1), "bodyguard steps to threat-facing post in front of shaman");
    assert!(b_bg.map.tile_dist(b_bg.actors[1].tile, b_bg.actors[0].tile) <= 2);
    assert!(b_bg.map.tile_dist(b_bg.actors[1].tile, b_bg.actors[2].tile) < b_bg.map.tile_dist(b_bg.actors[0].tile, b_bg.actors[2].tile));

    // 5. Druid Beast Aura (`druid_aura` + `druid_beast` + `druidAuraOn`) & Direwolf Boss Resolve (`wolf_resolve`).
    let mut druid = unit(1, 1, 6, 6);
    druid["tal"] = json!(["druid_aura"]);
    let mut wolf = unit(2, 1, 6, 7);
    (wolf["tal"], wolf["brav"], wolf["druidAuraOn"], wolf["mor"], wolf["hp"], wolf["hpMax"]) =
        (json!(["druid_beast", "wolf_resolve"]), json!(60), json!(true), json!(MORALE_STEADY), json!(50), json!(100));
    let mut b_dr = scene(vec![druid, wolf, unit(3, 0, 12, 12)]);
    assert!((b_dr.actor_effective_bravery(1) - 60.0).abs() < 0.5, "druidAuraOn unbaked+reapplied = 60");
    for _ in 0..20 {
        check_mental(&mut b_dr, 1, -1, -200);
    }
    assert_eq!(b_dr.actors[1].morale, MORALE_BREAKING, "Druid Beast Aura floors morale at Breaking while druid is within 2 tiles");
    on_actor_killed(&mut b_dr, Some(2), 0, false);
    b_dr.actors[1].morale = MORALE_STEADY;
    assert!((b_dr.actor_effective_bravery(1) - 50.0).abs() < 0.5, "killing druid removes +10 Bravery");
    b_dr.actors[1].morale = MORALE_FLEEING;
    on_actor_turn_start(&mut b_dr, 1);
    assert!(b_dr.actors[1].morale > MORALE_FLEEING, "WolfResolve 100% rallies from Fleeing on turn start");
}
