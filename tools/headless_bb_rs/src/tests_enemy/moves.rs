//! Walking, waiting and leaving contact.

use super::{scene, unit, SLASH};
use crate::{combat::*, hex::*, policy::moves};
use serde_json::json;

#[test]
fn a_blow_in_passing_ends_the_walk() {
    let (mut held, mut gone) = (0, 0);
    for seed in 0..120 {
        let mut foes = [unit(2, 1, 6, 6), unit(3, 1, 7, 5)];
        for f in &mut foes {
            f["msk"] = json!(50);
            f["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH]]);
        }
        let mut me = unit(1, 0, 6, 5);
        me["hp"] = json!(900);
        me["hpMax"] = json!(900);
        let [f1, f2] = foes;
        let mut b = scene(vec![me, f1, f2]).fast_clone(seed);
        let from = b.actors[0].tile;
        assert_eq!(zoc_count_at(&b, from, 0), 2);
        let grid = compute_reachable(&b, 0, 9);
        let to = *grid.reachable[..grid.n_reach].iter().find(|&&t| grid.best_steps[t as usize] == 2 && zoc_count_at(&b, t, 0) == 0).unwrap();
        assert!(walk_along(&mut b, 0, to, &grid));
        let a = &b.actors[0];
        if a.hp < 900 {
            held += 1;
            assert_eq!((a.tile, a.ap), (from, 7), "struck: still there, the first step is paid");
            assert!(900 - a.hp <= 60, "nobody strikes after the blow that landed");
        } else {
            gone += 1;
            assert_eq!((a.tile, a.ap), (to, 5));
        }
    }
    assert!(held > 30 && gone > 10, "{held} held, {gone} gone");
}

#[test]
fn long_weapons_let_the_front_rank_go_first() {
    let mut pike = unit(1, 1, 3, 5);
    pike["pMaxR"] = json!(2);
    pike["skSlots"] = json!([["actives.impale", 6, 15, 1, 2, 0, SLASH]]);
    let mut b = scene(vec![pike, unit(2, 1, 3, 6), unit(3, 0, 12, 5)]);
    b.round = 1;
    on_actor_turn_start(&mut b, 0);
    assert!(moves::lets_front_rank_pass(&b, 0));
    b.tq_head = b.tq_tail;
    assert!(!moves::lets_front_rank_pass(&b, 0), "the front rank has had its turn");
    let mut met = scene(vec![unit(1, 1, 11, 5), unit(3, 0, 12, 5)]);
    met.round = 1;
    assert!(!moves::lets_front_rank_pass(&met, 0));
}

#[test]
fn an_idle_enemy_waits_only_if_it_could_still_strike() {
    let mut b = scene(vec![unit(1, 1, 3, 5), unit(2, 0, 12, 5)]);
    assert_eq!(moves::idle(&b, 0), 2);
    b.actors[0].ap = 3;
    assert_eq!(moves::idle(&b, 0), 0);
    b.actors[0].ap = 9;
    b.actors[0].wait_spent = 1;
    assert_eq!(moves::idle(&b, 0), 0);
}

#[test]
fn every_kind_of_walker_finds_a_tile_and_melee_closes_in() {
    for (reach, bow) in [(1, false), (2, false), (7, true)] {
        let mut foe = unit(1, 1, 3, 5);
        foe["pMaxR"] = json!(reach);
        foe["isRng"] = json!(bow);
        let mut b = scene(vec![foe, unit(2, 0, 9, 5)]);
        on_actor_turn_start(&mut b, 0);
        let grid = compute_reachable(&b, 0, 9);
        let mut nearer = 0;
        for _ in 0..200 {
            let t = moves::pick_tile(&mut b, 0, &grid).unwrap();
            assert!(grid.best_ap[t as usize] <= 9);
            nearer += i32::from(b.map.tile_dist(t, b.actors[1].tile) < 6);
        }
        assert!(bow || nearer > 170, "reach {reach}: {nearer} of 200 closer");
    }
}

#[test]
fn those_who_prefer_to_wait_close_in_at_the_end_of_the_round() {
    let field = |waits: i64, y: i64| {
        let mut me = unit(1, 1, 6, 6);
        me["ai"] = json!([50, 20, 30, 100, 100, 100, 75, 10, waits]);
        let mut b = scene(vec![me, unit(2, 0, 6, y)]);
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = field(100, 11);
    assert_eq!(moves::open_turn(&mut b, 0), Some(2));
    b.actors[0].wait_spent = 1;
    let from = b.actors[0].tile;
    assert_eq!(moves::open_turn(&mut b, 0), Some(1));
    assert!(b.actors[0].tile != from);
    assert_eq!(moves::open_turn(&mut b, 0), None, "once a turn");
    assert_eq!(moves::open_turn(&mut field(100, 7), 0), None, "somebody to strike at");
    assert_eq!(moves::open_turn(&mut field(0, 11), 0), None);
}

#[test]
fn a_shooter_finds_his_place_before_the_first_shot() {
    let field = |y: i64, range: i64| {
        let mut me = unit(1, 1, 6, 2);
        (me["isRng"], me["isThrow"], me["ammo"], me["pMaxR"]) = (json!(true), json!(true), json!(60), json!(range));
        me["skSlots"] = json!([["actives.sling_stone", 4, 8, 1, range, 0, 13]]);
        let mut b = scene(vec![me, unit(2, 0, 6, y)]);
        on_actor_turn_start(&mut b, 0);
        b
    };
    assert_eq!(moves::open_turn(&mut field(10, 6), 0), Some(1), "too far away");
    let shifts = (1..101).filter(|&seed| {
        let mut b = field(6, 6).fast_clone(seed);
        moves::open_turn(&mut b, 0).is_some()
    }).count();
    assert!((40..80).contains(&shifts), "{shifts} of 100");
    let mut b = field(10, 6);
    b.actors[0].used_skill = 1;
    assert!(moves::open_turn(&mut b, 0).is_none() && moves::shoots_from_here(&b, 0));
    assert!(!moves::shoots_from_here(&field(10, 4), 0), "what is thrown by hand flies four tiles");
}

#[test]
fn interleaved_walks_keep_their_own_frontier_and_one_draw_per_choice() {
    let mut b = scene(vec![unit(1, 1, 3, 5), unit(2, 0, 9, 5)]);
    on_actor_turn_start(&mut b, 0);
    let grid = compute_reachable(&b, 0, 9);
    let mut expected = b.fast_clone(137);
    let goal = moves::pick_tile(&mut expected, 0, &grid);
    assert!(goal.is_some());
    for budget in [0, 2, 9, 3, 0] {
        let mut other = b.fast_clone(829);
        let mut rng = other.rng;
        rng.next_f32();
        let shorter = compute_reachable(&other, 1, budget);
        let chosen = moves::pick_tile(&mut other, 1, &shorter);
        assert_eq!(other.rng.state, rng.state);
        assert_eq!(chosen.is_some(), shorter.n_reach > 0);
        let mut again = b.fast_clone(137);
        let fresh = compute_reachable(&again, 0, 9);
        assert_eq!(fresh.reachable, grid.reachable);
        assert_eq!(moves::pick_tile(&mut again, 0, &fresh), goal);
        assert_eq!(again.rng.state, expected.rng.state);
    }
}
