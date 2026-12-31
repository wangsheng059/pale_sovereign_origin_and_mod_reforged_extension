use super::*;
use crate::search::*;

fn wild(anchor: i64, hp: i32, offered: bool) -> FlatBattleState {
    let mut hero = unit(1, 0, 4, 4);
    hero["tameAnchor"] = json!(anchor);
    hero["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 5, 9],
        ["actives.companions_tame", 4, 30, 1, 1, 0, 8]
    ]);
    if offered {
        hero["skTgtOk"] = json!({"actives.companions_tame":[2]});
    }
    let mut beast = unit(2, 1, 4, 5);
    beast["hp"] = json!(hp);
    board(vec![hero, beast, unit(3, 1, 4, 3)], vec![])
}
fn capture(b: &FlatBattleState) -> CandidateAction {
    generate_candidates_unpruned_rs(b, 0)
        .into_iter()
        .find(|c| c.kind == TAME_KIND)
        .unwrap()
}

#[test]
fn healthy_targets_cost_the_quoted_attempt_without_claiming_a_kill() {
    let mut b = wild(220000, 120, true);
    let c = capture(&b);
    assert!(!generate_candidates_rs(&b, 0, 32)
        .iter()
        .any(|c| c.kind == TAME_KIND));
    assert_eq!(b.live_tame.unwrap().chance(&b, 0, 1), Some(0));
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (5, 30));
    assert!(b.actors[1].alive_on_map());
    assert_eq!(b.occ_actor[c.dest_tile as usize], 1);
    assert_eq!(b.p_kills, 0);
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (1, 60));
}

#[test]
fn the_live_target_set_controls_taming_and_missing_data_never_grants_access() {
    let mut b = wild(220000, 60, true);
    let mut c = capture(&b);
    assert_eq!(b.live_tame.unwrap().chance(&b, 0, 1), Some(110));
    b.actors[1].effects |= EFF_NET;
    assert_eq!(b.live_tame.unwrap().chance(&b, 0, 1), Some(132));
    let old = extract_public_graph_legacy_clone(&b, 0, Some(&[c]), false);
    let now = extract_public_graph_with_cands(&b, 0, Some(&[c]), false);
    assert_eq!(now.cand_feats, old.cand_feats);
    assert_eq!((now.cand_feats[18] * 1000.0).round() as i32, 132);
    c.target_uid = 2;
    c.dest_tile = b.actors[2].tile;
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 0);
    assert_eq!(b.actors[0].ap, 9);
    let mut none = wild(220000, 60, false);
    let known = capture(&b);
    assert_eq!(
        execute_candidate_rs(&mut none, 0, &known, REGIME_NO_FALLBACK),
        0
    );
    b.actors[0].flags |= FL_UNDEAD;
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &known, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(b.actors[0].ap, 9);
}

#[test]
fn capture_clears_only_the_target_occupancy_without_death_rewards_or_corpse() {
    let b = wild(1800000, 1, true);
    let c = capture(&b);
    let mut branch = b.fast_clone(17);
    assert_eq!(
        execute_candidate_rs(&mut branch, 0, &c, REGIME_NO_FALLBACK),
        1
    );
    assert_eq!((branch.p_kills, branch.e_kills), (0, 0));
    assert!(!branch.actors[1].alive_on_map());
    assert_eq!(branch.occ_actor[c.dest_tile as usize], -1);
    assert_eq!(branch.corpse_tile[c.dest_tile as usize], 0);
    assert_eq!(
        execute_candidate_rs(&mut branch, 0, &c, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(branch.actors[0].ap, 5);
    assert!(b.actors[1].alive_on_map());
    assert_eq!(b.occ_actor[c.dest_tile as usize], 1);
}
