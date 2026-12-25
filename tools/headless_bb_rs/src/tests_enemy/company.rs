//! Pets and raised undead of the company play by their own AI, not by the player's plan.

use super::{scene, unit, SLASH};
use crate::{combat::*, policy::step_by_script, state::*};
use serde_json::{json, Value};

/// An ally with an AI of its own (`ownAI`).
fn undead(id: i64, x: i64, y: i64, own_ai: i64) -> Value {
    let mut u = unit(id, 0, x, y);
    for (k, v) in [("nonPC", json!(true)), ("isUd", json!(true)), ("isSum", json!(true)), ("ownAI", json!(own_ai)), ("fac", json!(2))] {
        u[k] = v;
    }
    u["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH]]);
    u
}

fn dist(b: &FlatBattleState, x: usize, y: usize) -> i32 {
    b.map.tile_dist(b.actors[x].tile, b.actors[y].tile)
}

#[test]
fn only_allies_the_player_does_not_steer_have_an_ai_of_their_own() {
    let mut b = scene(vec![unit(1, 0, 3, 5), undead(2, 4, 5, 1), unit(3, 1, 9, 5)]);
    assert_eq!([0, 1, 2].map(|i| b.has_own_ai(i)), [false, true, true]);
    assert_eq!([0, 1, 2].map(|i| b.is_ai_ally(i)), [false, true, false]);
    assert_eq!(b.actors[1].ally_role, AllyRole::Raised);
    b.is_mirror = true;
    assert!(!b.has_own_ai(1), "in a mirror battle both sides are played alike");
}

#[test]
fn a_summon_stays_with_the_line_until_it_meets_the_enemy() {
    let bros = |foe_x: i64| vec![undead(1, 4, 6, 2), unit(2, 0, 3, 5), unit(3, 0, 3, 6), unit(4, 0, 3, 7), unit(5, 1, foe_x, 6)];
    let mut b = scene(bros(12));
    on_actor_turn_start(&mut b, 0);
    for _ in 0..8 {
        if step_by_script(&mut b, 0) != Some(1) {
            break;
        }
    }
    assert!((1..4).any(|i| dist(&b, 0, i) <= 2), "it left the line");
    assert!(!b.company_contact);
    assert_eq!(b.actors[4].hp, 140);

    // The same summon once a foe stands beside a brother.
    let mut near = bros(12);
    near.push(unit(6, 1, 3, 4));
    let mut b = scene(near);
    on_actor_turn_start(&mut b, 0);
    step_by_script(&mut b, 0);
    assert!(b.company_contact);
}

#[test]
fn a_straggler_walks_back_to_the_line() {
    let mut b = scene(vec![undead(1, 3, 13, 2), unit(2, 0, 3, 5), unit(3, 0, 3, 6), unit(4, 1, 13, 6)]);
    on_actor_turn_start(&mut b, 0);
    for _ in 0..4 {
        assert_eq!(step_by_script(&mut b, 0), Some(1));
    }
    assert!(dist(&b, 0, 2) <= 4, "four steps, {} left", dist(&b, 0, 2));
}

#[test]
fn the_raised_strike_whoever_threatens_their_master() {
    let mut chief = unit(2, 0, 6, 7);
    chief["isChief"] = json!(true);
    // Both foes stand beside the undead, one of them beside the necromancer too.
    let mut b = scene(vec![undead(1, 6, 6, 1), chief, unit(3, 1, 6, 5), unit(4, 1, 7, 6)]);
    let by_master = [2, 3].into_iter().find(|&f| dist(&b, f, 1) == 1).unwrap();
    let other = 5 - by_master;
    assert!(dist(&b, by_master, 0) == 1 && dist(&b, other, 0) == 1 && dist(&b, other, 1) > 1);
    on_actor_turn_start(&mut b, 0);
    for _ in 0..30 {
        b.actors[0].ap = 9;
        b.actors[0].fat = 0;
        assert!(crate::policy::strike_by_worth(&mut b, 0));
        if b.actors[by_master].hp < 140 || b.actors[other].hp < 140 {
            break;
        }
    }
    assert!(b.actors[by_master].hp < 140 && b.actors[other].hp == 140);
}

#[test]
fn a_raised_man_steps_up_and_strikes_in_one_turn() {
    let mut b = scene(vec![undead(1, 6, 6, 1), unit(2, 0, 2, 6), unit(3, 1, 6, 8)]);
    on_actor_turn_start(&mut b, 0);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert!(dist(&b, 0, 2) == 1 && b.actors[0].ap >= 4);
}

#[test]
fn the_champion_takes_the_place_of_his_master() {
    let mut lich = undead(1, 6, 7, 3);
    lich["canRot"] = json!(true);
    lich["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.rotation", 3, 25, 1, 1, 0, 8]]);
    let mut chief = unit(2, 0, 6, 6);
    chief["isChief"] = json!(true);
    let mut b = scene(vec![lich, chief, unit(3, 1, 6, 5)]);
    let (his, masters) = (b.actors[0].tile, b.actors[1].tile);
    on_actor_turn_start(&mut b, 0);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!((b.actors[0].tile, b.actors[1].tile), (masters, his));
    assert_ne!(step_by_script(&mut b, 0), Some(2));
    assert_eq!(b.actors[0].tile, masters, "once a turn");
}

#[test]
fn what_the_necromancer_calls_up_has_its_own_ai() {
    let mut chief = unit(1, 0, 6, 6);
    chief["isChief"] = json!(true);
    chief["skSlots"] = json!([["actives.pale_summon_skeleton", 4, 20, 1, 1, 0, 8]]);
    let mut b = scene(vec![chief, unit(2, 1, 12, 6)]);
    b.actors[0].skills |= SK_SUMMON_SKEL;
    (b.skel_free, b.actors[0].skel_free) = (2, 2);
    let tile = b.map.neighbors[b.actors[0].tile as usize].into_iter().find(|&t| t >= 0).unwrap();
    assert!(crate::policy::execute_pale_summon_rs(&mut b, 0, tile, Some(false), None));
    assert!(b.is_ai_ally(2));
    assert_eq!(b.actors[2].ally_role, AllyRole::Formation);
}

#[test]
fn a_pet_goes_for_the_enemy_instead_of_waiting() {
    let mut b = scene(vec![undead(1, 2, 6, 1), unit(2, 0, 2, 5), unit(3, 1, 12, 6)]);
    on_actor_turn_start(&mut b, 0);
    let before = dist(&b, 0, 2);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert!(dist(&b, 0, 2) < before);
}
