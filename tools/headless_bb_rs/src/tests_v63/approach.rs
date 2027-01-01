//! Step-and-attack boundaries. Compare the compound action with two real
//! commands on the same board; never allow a policy fallback to mask failure.
use super::*;

fn mounted(light: bool, points: i32, room: i32) -> FlatBattleState {
    let mut a = unit(1, 0, 4, 4);
    a["mt"] = json!({"on":1,"id":"bone_warhorse","fam":"horse","dur":30,"durM":30,"fatM":78,"lt":1,"swA":4});
    a["ap"] = json!(points);
    a["fat"] = json!(120 - room);
    a["pAp"] = json!(5);
    a["skSlots"] = json!([["actives.slash", 5, 10, 1, 1, 10, 9, 100, 85, 20, 0]]);
    let mut b = board(vec![a, unit(2, 1, 4, 6)], vec![]);
    b.actors[0].mount.light = light;
    b
}

#[test]
fn a_rider_spends_the_horses_stamina_and_may_use_the_refunded_point_for_the_swing() {
    for (light, points, room) in [(true, 6, 10), (false, 7, 10), (true, 6, 50)] {
        let b = mounted(light, points, room);
        let dest = 4 * 18 + 5;
        let move_then_hit = CandidateAction::with_slot(STEP_AND_ATTACK_KIND, 0, dest, 1, 0);
        let mut separate = b.fast_clone(64);
        let grid = crate::hex::compute_reachable(&separate, 0, points as i16);
        assert_eq!(grid.best_ap[dest as usize], 2);
        assert!(walk_along(&mut separate, 0, dest, &grid));
        assert_eq!(separate.actors[0].ap, 5);
        assert_eq!(separate.actors[0].fat, b.actors[0].fat);
        assert!(separate.actors[0].mount.fat > b.actors[0].mount.fat);
        let strike = CandidateAction::with_slot(ATTACK_PRIMARY_KIND, 0, dest, 1, 0);
        assert_eq!(
            execute_candidate_rs(&mut separate, 0, &strike, REGIME_NO_FALLBACK),
            1
        );
        let mut both = b.fast_clone(64);
        assert_eq!(
            execute_candidate_rs(&mut both, 0, &move_then_hit, REGIME_NO_FALLBACK),
            1,
            "{light} {room}"
        );
        let summary = |z: &FlatBattleState| {
            let a = &z.actors[0];
            (
                a.ap,
                a.fat,
                a.mount.fat,
                a.tile,
                a.mount.refunded,
                z.actors[1].hp,
                z.skill_exec_seq,
                z.rng.state,
            )
        };
        assert_eq!(summary(&both), summary(&separate));
        assert_eq!(both.actors[0].ap, 0);
        assert!(
            generate_candidates_unpruned_rs(&b, 0)
                .iter()
                .any(|c| c.kind == STEP_AND_ATTACK_KIND && c.target_uid == 1),
            "A usable mounted step and strike must reach the candidate list"
        );
    }
}

#[test]
fn an_unaffordable_compound_order_does_not_spend_a_partial_move() {
    for (case, mut b) in [
        mounted(false, 6, 40),
        mounted(true, 6, 9),
        mounted(true, 6, 40),
        mounted(true, 6, 40),
    ]
    .into_iter()
    .enumerate()
    {
        match case {
            2 => b.actors[0].mount.refunded = 2,
            3 => b.actors[0].mount.fat = b.actors[0].mount.fat_max,
            _ => {}
        }
        let before = b.actors[0];
        let order = CandidateAction::with_slot(STEP_AND_ATTACK_KIND, 0, 4 * 18 + 5, 1, 0);
        assert_eq!(
            execute_candidate_rs(&mut b, 0, &order, REGIME_NO_FALLBACK),
            0
        );
        let a = &b.actors[0];
        assert_eq!(
            (a.ap, a.fat, a.tile, a.mount.fat),
            (before.ap, before.fat, before.tile, before.mount.fat)
        );
    }
}

#[test]
fn flight_prices_the_two_discounted_steps_only_once() {
    let mut b = mounted(true, 9, 35);
    b.actors[0].flight.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_AIRBORNE;
    for spent in 0..=2 {
        let a = &mut b.actors[0];
        a.mount.refunded = spent;
        let quoted = a.fly_cost(3).0;
        assert_eq!(quoted, 4 + i16::from(spent));
        assert_eq!(a.net_move_ap(quoted, 3), quoted);
        assert_eq!(a.actor_move_fatigue(9), 0);
    }
}

#[test]
fn inherited_activity_is_not_a_simulated_action_that_unlocks_a_blocked_slot() {
    let mut a = unit(1, 0, 4, 4);
    a["priorUse"] = json!(true);
    a["tm"] = json!(2);
    a["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 10, 257, 100, 85, 20, 0]]);
    let mut b = board(vec![a, unit(2, 1, 4, 5)], vec![]);
    assert!(b.actors[0].has_used_skill());
    assert_eq!(b.actors[0].used_skill, 0);
    assert_eq!(b.actors[0].live_tiles_moved_at_root, 2);
    assert!(b.actors[0].is_live_slot_idx_root_unusable(0));
    let order = CandidateAction::with_slot(ATTACK_PRIMARY_KIND, 0, 4 * 18 + 4, 1, 0);
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &order, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(b.actors[0].ap, 9);
    b.actors[0].cut_short = CutShort::Resuming;
    assert!(on_actor_turn_start(&mut b, 0));
    assert!(b.actors[0].has_used_skill());
    assert!(b.actors[0].is_live_slot_idx_root_unusable(0));
    assert!(on_actor_turn_start(&mut b, 0));
    assert!(!b.actors[0].acted_this_turn());
}

#[test]
fn a_full_refund_does_not_turn_a_second_decision_into_a_fresh_opener() {
    for prior in [false, true] {
        let mut a = unit(1, 0, 4, 4);
        if prior {
            a["priorUse"] = json!(true);
        }
        let mut b = board(vec![a, unit(2, 1, 4, 6)], vec![]);
        b.actors[0].skills |= SK_RECOVER;
        b.actors[0].fat = 55;
        assert_eq!(can_use_recover(&b.actors[0]), !prior);
        wait_actor_turn(&mut b, 0);
        assert_eq!(b.actors[0].acted_this_turn(), prior);
    }
}

fn walk_inputs(b: &FlatBattleState, dest: usize) -> [f32; moves::TILE_FEATS] {
    let grid = crate::hex::compute_reachable(b, 0, b.actors[0].ap);
    assert!(grid.best_ap[dest] <= b.actors[0].ap);
    let survey = moves::survey(b, 0, &grid).unwrap();
    moves::tile_feats(b, 0, &survey, &grid, dest as i16)
}

#[test]
fn walking_features_count_a_paid_strike_not_just_a_close_enemy() {
    let mut b = mounted(true, 6, 10);
    let t = 4 * 18 + 5;
    assert_eq!(walk_inputs(&b, t)[2], 1.0);
    b.actors[0].mount.refunded = 2;
    assert_eq!(walk_inputs(&b, t)[2], 0.0);
    b.actors[0].mount.refunded = 0;
    b.actors[0].fat += 1;
    assert_eq!(walk_inputs(&b, t)[2], 0.0);
    b.actors[0].fat -= 1;
    b.actors[0].skills |= SK_THROW_NET;
    b.actors[1].flight.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_AIRBORNE;
    let x = walk_inputs(&b, t);
    assert_eq!((x[2], x[3], x[4]), (0.0, 0.0, 0.0));
}

#[test]
fn moving_into_melee_locks_a_bow_but_not_a_loaded_bolt() {
    let mut actor = arbalester();
    actor["ammo"] = json!(5);
    actor["pMinR"] = json!(2);
    let mut b = board(vec![actor, unit(3, 0, 4, 7), unit(4, 0, 4, 4)], vec![]);
    let t = 4 * 18 + 3;
    b.actors[0].flags |= FL_IS_RANGED;
    b.actors[0].flags &= !FL_IS_XBOW;
    b.actors[0].ammo = 5;
    let x = walk_inputs(&b, t);
    assert_eq!((x[2], x[3]), (0.0, 1.0));
    b.actors[0].flags |= FL_IS_XBOW | FL_IS_LOADED;
    assert_eq!(walk_inputs(&b, t)[2], 1.0);
    b.actors[0].flags &= !FL_IS_LOADED;
    assert_eq!(walk_inputs(&b, t)[2], 0.0);
}

#[test]
fn mud_changes_the_next_order_not_the_second_edge_of_a_paid_route() {
    let mut b = board(vec![unit(1, 1, 4, 4), unit(2, 0, 4, 12)], vec![]);
    let mud = 4 * 18 + 5;
    let dest = mud + 1;
    b.field.mud.push((mud, b.round + 2));
    b.field.active = true;
    let whole = crate::hex::compute_reachable(&b, 0, 4);
    let public = crate::hex::compute_reachable_view(&PublicBoardView::from_state(&b), 0, 4);
    assert_eq!(whole.best_ap, public.best_ap);
    assert_eq!(whole.best_ap[dest as usize], 4);
    assert_eq!(whole.best_steps[dest as usize], 2);
    let mut walk = b.fast_clone(22);
    assert!(walk_along(&mut walk, 0, dest, &whole));
    assert_eq!(walk.actors[0].ap, 5);
    assert!(walk_along(&mut b, 0, mud, &whole));
    assert_eq!(b.actors[0].ap, 7);
    let second = crate::hex::compute_reachable(&b, 0, 7);
    assert_eq!(second.best_ap[dest as usize], 4);
    // If a separate move starts in mud its quote includes the modifier
    // all the way to the new endpoint.
    assert_eq!(
        crate::hex::compute_reachable(&b, 0, 8).best_ap[dest as usize + 1],
        8
    );
    b.round += 2;
    assert_eq!(
        crate::hex::compute_reachable(&b, 0, 4).best_ap[dest as usize + 1],
        4
    );
}
