use super::*;

fn netter() -> Value {
    let mut u = unit(1, 0, 4, 4);
    u["skSlots"] = json!([
        ["actives.throw_net", 6, 25, 1, 3, 0, 9, 100, 0, 0, 17],
        ["actives.thrust", 4, 8, 1, 1, 0, 9]
    ]);
    u["offNet"] = json!(true);
    u["canNet"] = json!(true);
    u["bagNet"] = json!(true);
    u["bagNets"] = json!(2);
    u["bagNetC"] = json!([4, 5, 25]);
    u
}

fn net(b: &FlatBattleState, to: i16) -> CandidateAction {
    generate_candidates_unpruned_rs(b, 0)
        .into_iter()
        .find(|c| c.kind == THROW_NET_KIND && c.target_uid == to)
        .unwrap()
}

#[test]
fn net_inventory_is_paid_per_item_and_stale_commands_cannot_spend_a_spare() {
    let a = netter();
    let b = board(
        vec![a, unit(2, 1, 4, 6), unit(3, 1, 5, 5), unit(4, 1, 4, 2)],
        vec![],
    );
    let mut next = b.clone();
    let first = net(&b, 1);
    let old = net(&b, 2);
    assert!(first.slot_idx >= 0);
    assert_eq!(
        execute_candidate_rs(&mut next, 0, &first, REGIME_NO_FALLBACK),
        1
    );
    assert_eq!((next.actors[0].ap, next.actors[0].bag_nets), (3, 2));
    assert!(next.actors[1].is_rooted());
    assert!(!next.actors[0].has_skill_slot(SSID_THROW_NET));
    assert!(b.actors[0].has_skill_slot(SSID_THROW_NET));
    assert_eq!(b.actors[0].bag_nets, 2);
    next.actors[0].ap = 9;
    assert_eq!(
        execute_candidate_rs(&mut next, 0, &old, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(next.actors[0].ap, 9);
    for ti in [2, 3] {
        next.actors[0].ap = 9;
        let bag = net(&next, ti);
        assert!(bag.slot_idx < 0);
        assert_eq!(
            execute_candidate_rs(&mut next, 0, &bag, REGIME_NO_FALLBACK),
            1
        );
        assert_eq!(next.actors[0].bag_nets, 3 - ti as u8);
        assert!(next.actors[ti as usize].is_rooted());
    }
    next.actors[0].ap = 9;
    next.actors[1].effects &= !EFF_NET;
    assert_eq!(next.actors[0].flags & FL_BAG_NET, 0);
    assert!(!generate_candidates_unpruned_rs(&next, 0)
        .iter()
        .any(|c| c.kind == THROW_NET_KIND));
}

#[test]
fn airborne_throw_uses_its_own_hit_roll_and_never_taxes_an_invalid_target() {
    let mut a = netter();
    a["fl"] = json!({"air":1,"tko":-1,"ffmax":105,"sz":5,"gbat":1});
    a["mt"] = json!({"on":1,"id":"vampiric_bat_mount","fam":"giant_bat","dur":80,"durM":80,"fatM":105,"lt":1,"swA":4});
    a["rsk"] = json!(49);
    let mut t = unit(2, 1, 4, 6);
    t["fl"] = json!({"solo":1,"air":1,"tko":-1,"ffmax":130,"sz":7});
    t["rdef"] = json!(-20);
    let mut b = board(vec![a, t, unit(3, 0, 4, 5)], vec![]);
    assert!(b.actors[0].is_airborne());
    let chance = net_hitchance_vs_airborne(&b, 0, 1);
    assert_eq!(chance, 59);
    b.actors[0].net_trophy = true;
    assert_eq!(net_hitchance_vs_airborne(&b, 0, 1), 64);
    b.actors[0].net_trophy = false;
    b.expected_afterstate_mode = true;
    let c = net(&b, 1);
    let mut blocked = b.clone();
    blocked.actors[1].base_reach = 9;
    assert_eq!(net_hitchance_vs_airborne(&blocked, 0, 1), 0);
    assert_eq!(
        execute_candidate_rs(&mut blocked, 0, &c, REGIME_NO_FALLBACK),
        0
    );
    let mut friendly = c;
    friendly.target_uid = 2;
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &friendly, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!((blocked.actors[0].ap, b.actors[0].ap), (9, 9));
    assert_eq!(step_flyer(&mut b, 0), Some(1));
    assert_eq!(
        (b.actors[0].ap, b.actors[0].fat, b.actors[0].bag_nets),
        (3, 25, 2)
    );
    assert!(!b.actors[1].is_airborne());
    assert!(b.actors[1].is_rooted());
}
