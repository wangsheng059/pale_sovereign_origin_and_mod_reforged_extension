//! Regression boards anchored to the candidate-game V6.3 probes.
use crate::combat::*;
use crate::hex::can_aim;
use crate::policy::*;
use crate::state::*;
use serde_json::{json, Value};

fn unit(id: i32, side: u8, x: i32, y: i32) -> Value {
    json!({"id":id,"side":side,"x":x,"y":y,"hp":120,"hpMax":120,
        "ap":9,"apMax":9,"fat":0,"fatMax":120,"fRec":15,"init":100,
        "msk":84,"rsk":84,"mdef":10,"rdef":10,"vis":7,"mor":3,"brav":70,
        "dMin":40,"dMax":40,"armM":1.0,"dirM":0.25,"pAp":4,"pFat":10,
        "pMaxR":1,"canMelee":true})
}

fn board(actors: Vec<Value>, tiles: Vec<Value>) -> FlatBattleState {
    let tq: Vec<_> = actors.iter().map(|a| a["id"].clone()).collect();
    let value =
        json!({"w":18, "h":18, "rootId":tq[0], "round":1, "tq":tq, "actors":actors, "tiles":tiles});
    parse_live_public_json(&value.to_string(), 63).unwrap().0
}

fn arbalester() -> Value {
    let mut e = unit(2, 1, 4, 2);
    e["isRng"] = json!(true);
    e["canMelee"] = json!(false);
    e["pMaxR"] = json!(6);
    e["pMinR"] = json!(2);
    e
}

#[test]
fn enemy_tracks_open_ground_beyond_vision_without_exposing_player_root() {
    let mut b = board(vec![unit(1, 0, 4, 17), arbalester()], vec![]);
    b.actors[1].flags2 &= !FL2_PUBLIC_VIS_ROUND;
    assert!(!PublicBoardView::from_state(&b).is_actor_visible(1));
    assert!(b.tracks_foe(1, 0));
    let reply = b.enemy_reply_state(1);
    let view = PublicBoardView::from_state(&reply);
    assert!(view.is_actor_visible(0));
    assert!(view.as_public_state_for_cands().actors[0].alive());
    assert!(reply.clone_public_belief(1, false).actors[0].alive());
    assert!(!PublicBoardView::from_state(&b).is_actor_visible(1));
    assert_eq!(b.actors[0].flags2 & FL2_PUBLIC_VIS_ROUND, 0);
    b.is_mirror = true;
    let symmetric = b.enemy_reply_state(1);
    assert!(!PublicBoardView::from_state(&symmetric).is_actor_visible(0));
    assert!(!symmetric.actors[1].enemy_reply);
}

#[test]
fn unseen_bush_tracked_bush_and_scout_reveal_are_distinct() {
    let mut b = board(
        vec![unit(1, 0, 4, 7), arbalester(), unit(3, 1, 4, 8)],
        vec![json!([4, 7, 0, 0, 0, 0, 1])],
    );
    let from = b.actors[1].tile;
    let to = b.actors[0].tile;
    assert!(!b.tracks_foe(1, 0));
    assert!(!can_aim(&b, 1, from, to));
    assert!(b.tracks_foe(2, 0));
    let observer = b.enemy_reply_state(1);
    assert!(!PublicBoardView::from_state(&observer).is_actor_visible(0));
    assert!(!observer.clone_public_belief(7, false).actors[0].alive());
    let scout = b.enemy_reply_state(2);
    assert!(PublicBoardView::from_state(&scout).is_actor_visible(0));
    assert!(!b.can_pinpoint(1, from, 0));
    b.actors[0].enemy_contact = EnemyContact::Tracked;
    assert!(b.tracks_foe(1, 0));
    assert!(!can_aim(&b, 1, from, to));
    b.observe_adjacent(2);
    assert_eq!(b.actors[0].enemy_contact, EnemyContact::Revealed);
    assert!(can_aim(&b, 1, from, to));
    assert_eq!(b.actors[0].flags2 & FL2_PUBLIC_VIS_ROUND, 0);
    start_new_round(&mut b);
    assert_eq!(b.actors[0].enemy_contact, EnemyContact::Tracked);
    assert!(!can_aim(&b, 1, from, to));
}

#[test]
fn first_contact_and_movement_keep_targeting_and_pursuit_separate() {
    let mut b = board(
        vec![unit(1, 0, 4, 7), arbalester()],
        vec![json!([4, 7, 0, 0, 0, 0, 1])],
    );
    let reply = b.enemy_reply_state(1);
    assert!(!PublicBoardView::from_state(&reply).is_actor_visible(0));
    assert!(generate_enemy_min_cands_rs(&b, 1, 12)
        .iter()
        .all(|c| c.target_uid != 0));
    assert_eq!(crate::enemy_bc::generate_enemy_bc_cands_v6(&b, 1).1, 0);
    let start = b.actors[0].tile;
    assert!(move_actor(&mut b, 0, start - 1, 2, 4, 1));
    assert!(move_actor(&mut b, 0, start, 2, 4, 1));
    assert!(b.tracks_foe(1, 0));
    let reply = b.enemy_reply_state(1);
    assert!(PublicBoardView::from_state(&reply).is_actor_visible(0));
    assert!(!can_aim(&reply, 1, reply.actors[1].tile, start));
    let (options, n) = crate::enemy_bc::generate_enemy_bc_cands_v6(&b, 1);
    assert!(
        n > 0
            && options[..n]
                .iter()
                .all(|c| c.act_type != crate::enemy_bc::EACT_ATTACK_RANGED)
    );
}

#[test]
fn knowledge_does_not_authorize_shots_through_a_ridge_or_beyond_vision() {
    for tiles in [vec![json!([4, 4, 3])], vec![]] {
        let low_vision = tiles.is_empty();
        let mut b = board(vec![unit(1, 0, 4, 7), arbalester()], tiles);
        let (from, to) = (b.actors[1].tile, b.actors[0].tile);
        if low_vision {
            b.actors[1].vision = 2;
        }
        assert!(b.tracks_foe(1, 0));
        assert!(!can_aim(&b, 1, from, to));
        let (options, n) = crate::enemy_bc::generate_enemy_bc_cands_v6(&b, 1);
        assert!(
            n > 0
                && options[..n]
                    .iter()
                    .all(|c| c.act_type != crate::enemy_bc::EACT_ATTACK_RANGED)
        );
    }
    let b = board(vec![unit(1, 0, 4, 7), arbalester()], vec![]);
    let (options, n) = crate::enemy_bc::generate_enemy_bc_cands_v6(&b, 1);
    assert!(options[..n]
        .iter()
        .any(|c| c.act_type == crate::enemy_bc::EACT_ATTACK_RANGED));
}

#[test]
fn native_shot_clears_low_ground_but_not_a_tree_or_two_levels() {
    for (level, tree, expected) in [(1, 0, true), (1, 1, false), (2, 0, false), (0, 1, false)] {
        let b = board(
            vec![unit(1, 0, 4, 7), arbalester()],
            vec![json!([4, 4, level, 0, tree, tree])],
        );
        assert_eq!(can_aim(&b, 1, b.actors[1].tile, b.actors[0].tile), expected);
    }
    let b = board(
        vec![unit(1, 0, 4, 7), arbalester(), unit(3, 1, 4, 4)],
        vec![],
    );
    assert!(can_aim(&b, 1, b.actors[1].tile, b.actors[0].tile));
}

#[test]
fn soul_chain_defaults_to_full_health_and_still_checks_eligibility_and_resource() {
    let mut caster = unit(1, 0, 4, 3);
    caster["canSChain"] = json!(true);
    let mut foe = unit(2, 1, 4, 7);
    foe["isSoulCol"] = json!(true);
    let mut b = board(vec![caster, foe, unit(3, 1, 4, 6)], vec![]);
    assert_eq!(b.actors[1].hp, b.actors[1].hp_max);
    assert!(generate_candidates_unpruned_rs(&b, 0)
        .iter()
        .any(|c| c.kind == PALE_SOUL_CHAIN_KIND && c.target_uid == 1));
    assert!(!execute_pale_soul_chain_rs(&mut b, 0, 2));
    b.soul_chain_avail = 0;
    assert!(!execute_pale_soul_chain_rs(&mut b, 0, 1));
    b.soul_chain_avail = 1;
    assert!(execute_pale_soul_chain_rs(&mut b, 0, 1));
    assert_eq!(
        (b.actors[0].ap, b.actors[0].fat, b.soul_chain_marked_uid),
        (5, 16, 1)
    );
    assert!(!execute_pale_soul_chain_rs(&mut b, 0, 1));
}

#[test]
fn live_channels_keep_raw_magic_caps_and_restore_weapons_on_swap() {
    let mut a = unit(1, 0, 4, 3);
    a["el"] = json!({"raw":[80,30,90,-40,30,50,35,50],"cap":50,"layers":[0,0,0,10,0,0],
        "fracture":[12,2,0],"weapon":[3,0,[1,2,6,10,0]]});
    a["bagSlots"] = json!([[
        3,
        3,
        7,
        1,
        1,
        0,
        21,
        27,
        70,
        25,
        0,
        0,
        0,
        1,
        [0, 2, [1, 5, 8, 12, 0], [0]]
    ]]);
    let mut rock = unit(2, 1, 4, 6);
    rock["el"] = json!({"key":"wild_rock_unhold"});
    let mut b = board(vec![a, rock], vec![]);
    let e = &b.actors[0].elem;
    assert_eq!(e.physical(0, 8), 24);
    assert_eq!(e.resist(FIRE, 0, 15, false), 60);
    assert_eq!(e.resist(ICE, 0, 15, false), -50);
    assert_eq!(e.resist(NECRO, 0, 15, false), 35);
    assert_eq!(b.actors[1].elem.raw, [25, 15, 40, 15, -25, -25, 15, 15]);
    let a = &mut b.actors[0];
    a.pri_is_wep = 1;
    assert_eq!(a.elem.weapon.active[0].col, FIRE as u8);
    a.draw_from_bag(0);
    assert_eq!(
        (a.elem.weapon.active[0].col, a.elem.weapon.oil),
        (ACID as u8, 2)
    );
    a.draw_from_bag(0);
    assert_eq!(
        (a.elem.weapon.active[0].col, a.elem.weapon.bits),
        (FIRE as u8, 3)
    );
}
