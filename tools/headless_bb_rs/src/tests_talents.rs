//! Undead talents, traits and saints, and the stat rules they rest on.

use crate::combat::{calc_hitchance, expected_damage_against, on_actor_turn_end, on_actor_turn_start, AttackProfile};
use crate::hex::surrounded_count;
use crate::state::*;
use serde_json::{json, Value};

fn actor(id: i32, side: i32, x: i32, y: i32, extra: Value) -> Value {
    let mut v = json!({
        "id": id, "side": side, "fac": side + 1, "x": x, "y": y, "hp": 100, "hpMax": 100,
        "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0, "fat": 0, "fatMax": 120, "fatRec": 15,
        "ap": 9, "apMax": 9, "msk": 60, "rsk": 60, "mdef": 10, "rdef": 10, "init": 90, "brav": 60,
        "dMin": 40, "dMax": 40, "mor": 3, "pAp": 4, "pFat": 10, "pMaxR": 1, "turnDone": 0
    });
    v.as_object_mut().unwrap().extend(extra.as_object().unwrap().clone());
    v
}

fn duel(attacker: Value, target: Value) -> FlatBattleState {
    battle(vec![actor(1, 0, 5, 5, attacker), actor(2, 1, 5, 6, target)])
}

fn battle(actors: Vec<Value>) -> FlatBattleState {
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION, "w": 20, "h": 20, "round": 1, "night": false,
        "oath": 0, "rootId": 1, "tiles": [], "corpses": [], "tq": [], "actors": actors
    });
    parse_live_public_json(&payload.to_string(), 1).unwrap().0
}

fn blow(b: &FlatBattleState) -> f32 {
    expected_damage_against(b, 0, 1, &AttackProfile::primary_of(&b.actors[0])).0
}

fn chance(b: &FlatBattleState) -> i32 {
    calc_hitchance(b, 0, 1, &AttackProfile::primary_of(&b.actors[0]))
}

#[test]
fn traits_change_the_damage_of_a_hit() {
    let plain = blow(&duel(json!({}), json!({})));
    let ratio = |attacker, target| blow(&duel(attacker, target)) / plain;
    assert!((ratio(json!({"tal": ["ghost_cold_edge"]}), json!({})) - 1.05).abs() < 0.03);
    assert!(ratio(json!({"tal": ["grudge"], "hp": 40}), json!({})) > ratio(json!({"hp": 40}), json!({})) * 1.12);
    assert!(ratio(json!({}), json!({"tal": ["cracked_ribs"]})) > 1.05);
    assert!(ratio(json!({}), json!({"tal": ["hollow_skull"]})) < 1.0);
    // 60 resolve: 9% less for the player's saint.
    assert!((ratio(json!({}), json!({"tal": ["undying_saint"]})) - 0.91).abs() < 0.03);
}

#[test]
fn a_saint_escapes_death_once() {
    let mut b = duel(json!({}), json!({"tal": ["undying_saint"], "hp": 4}));
    b.actors[1].bleed_stacks = 8;
    b.actors[1].is_turn_done = 1;
    on_actor_turn_end(&mut b, 1);
    let saint = &b.actors[1];
    assert!(saint.hp == 1 && saint.talents.saint_spent, "{} hp left", saint.hp);
}

#[test]
fn every_armed_neighbour_surrounds() {
    let mut b = battle(vec![
        actor(1, 0, 5, 5, json!({})), actor(2, 1, 5, 6, json!({})), actor(3, 0, 5, 7, json!({})),
    ]);
    let full = surrounded_count(&b, 1);
    b.actors[2].morale = MORALE_FLEEING;
    assert_eq!(surrounded_count(&b, 1), full);
    b.actors[2].stun_turns = 1;
    assert_eq!(surrounded_count(&b, 1), full - 1);
}

#[test]
fn penalties_deepen_a_negative_defense() {
    let chilled = |mdef: i32| {
        let b = duel(json!({}), json!({"mdef": mdef}));
        let mut shaken = b.clone();
        shaken.actors[1].morale = MORALE_BREAKING;
        shaken.actors[1].effective_mdef(0) - b.actors[1].effective_mdef(0)
    };
    assert!(chilled(20) < 0);
    assert!(chilled(-20) < 0);
}

#[test]
fn situational_skill_shares_every_multiplier() {
    // 60 skill at 0.9 (wavering) and 0.5 (an injury the engine knows nothing of), 10 more from the attack.
    let hurt = duel(json!({"msk": 27, "mor": 2, "pHitB": 10, "stV": [60, 60, 10, 10], "stM": [0.45, 0.45, 0.9, 0.9]}), json!({"mdef": 0}));
    assert!((hurt.actors[0].effective_msk_float() - 27.0).abs() < 1e-3);
    assert_eq!(chance(&hurt), 31);
}

#[test]
fn immunity_to_surrounding_covers_hit_chance() {
    let ring = |target: Value| {
        let b = battle(vec![
            actor(1, 0, 5, 5, json!({})), actor(2, 1, 5, 6, target), actor(3, 0, 5, 7, json!({})),
        ]);
        chance(&b)
    };
    assert_eq!(ring(json!({})) - ring(json!({"immSurr": true})), 5);
}

/// Values read off a staggered footman in the game.
#[test]
fn fatigue_and_lost_stamina_come_off_after_the_initiative_multiplier() {
    let mut b = duel(json!({"fat": 20, "init": 19, "stagT": 2, "iniV": [110, 0.5, 1, 16, 0, 60, 1]}), json!({}));
    let man = &mut b.actors[0];
    assert_eq!(man.stat_initiative(), 19.0);
    man.stagger_turns = 0;
    assert_eq!(man.stat_initiative(), 74.0);
}

#[test]
fn a_stagger_sends_the_victim_to_the_end_of_the_round() {
    let queue = |b: &FlatBattleState| b.turn_queue[b.tq_head..b.tq_tail].to_vec();
    let mut b = battle((0..4).map(|i| actor(i + 1, i % 2, 5 + 2 * i, 5, json!({}))).collect());
    let before = queue(&b);
    assert_eq!(before.len(), 3);
    b.stagger(before[0].into());
    assert_eq!(queue(&b), [before[1], before[2], before[0]]);
}

#[test]
fn a_runner_out_of_reach_rallies() {
    let run = |brav: i32, foe_x: i32| {
        let mut b = battle(vec![actor(1, 0, 5, 5, json!({"mor": 0, "brav": brav})), actor(2, 1, foe_x, 5, json!({}))]);
        b.actors[0].turn_started = 0;
        let acts = on_actor_turn_start(&mut b, 0);
        (acts, b.actors[0].morale, b.actors[0].flee_rounds, b.map.tile_dist(b.actors[0].tile, b.actors[1].tile))
    };
    assert_eq!(run(400, 9), (true, MORALE_WAVERING, 0, 4));
    let (acts, morale, ran, distance) = run(0, 9);
    assert!(!acts && morale == MORALE_FLEEING && ran == 1 && distance > 6, "ran {distance} tiles off");
    assert_eq!(run(400, 6).1, MORALE_FLEEING, "an enemy at his heels keeps him running");
}

#[test]
fn a_net_halves_the_reach_after_the_riding_bonus() {
    let b = duel(json!({"reach": 4, "reachW": 9, "isNet": true}), json!({}));
    assert_eq!((b.actors[0].effective_reach(0), b.actors[0].effective_reach_with(0, -1)), (4, 4));
    let b = duel(json!({"reach": 4, "reachW": 8, "isNet": true}), json!({}));
    assert_eq!(b.actors[0].effective_reach_with(0, -1), 3);
}

#[test]
fn wrath_won_since_the_snapshot_breaks_armor() {
    let mut b = duel(json!({"crWrath": 1, "crWrathS": [0.1, 5]}), json!({}));
    assert_eq!(b.actors[0].wrath_armor_mult(), 1.0);
    b.actors[0].holy_wrath = 3;
    assert!((b.actors[0].wrath_armor_mult() - 1.3 / 1.1).abs() < 1e-5);
}
