//! Boundaries observed on V6.4: a flying pet used Shieldwall twice
//! across separate turns. The drummer paid 15, then received 15 back.
use super::*;

#[test]
fn an_airborne_shield_uses_its_slot_and_only_links_to_its_own_layer() {
    let mut pet = unit(1, 0, 5, 5);
    pet["hasSh"] = json!(true);
    pet["shC"] = json!(40);
    pet["mt"] = json!({"on":1,"id":"test","fam":"giant_bat","dur":60,"durM":60,"fatM":100,"swA":4});
    pet["fl"] = json!({"air":1,"solo":0,"tko":-1,"hov":10,"sz":5,"bw":5});
    pet["skSlots"] = json!([["actives.shieldwall", 4, 20, 0, 0, 0, 264, 100, 0, 0, 0]]);
    let mut guard = unit(2, 0, 5, 6);
    guard["hasSh"] = json!(true);
    guard["shC"] = json!(40);
    let mut b = board(vec![pet, guard, unit(3, 1, 5, 7)], vec![]);
    assert!(b.actors[0].is_airborne());
    let c = CandidateAction::with_slot(SHIELDWALL_KIND, 0, b.actors[0].tile, 0, 70);
    let mut forbidden = b.fast_clone(1);
    forbidden.actors[0].skill_slots[0].flags &= !SSLOT_FL_USABLE;
    assert_eq!(
        execute_candidate_rs(&mut forbidden, 0, &c, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (5, 20));
    b.actors[1].effects |= EFF_SHIELDWALL;
    assert!(!has_linked_shieldwall(&b, 0));
    assert_eq!(crate::hex::adj_shieldwall_allies(&b, 0), 0);
    b.actors[1].flight.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_AIRBORNE;
    assert!(has_linked_shieldwall(&b, 0));
    assert_eq!(crate::hex::adj_shieldwall_allies(&b, 0), 1);
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 0);
}

#[test]
fn drum_trigger_and_receivers_have_distinct_ranges_and_never_double_credit() {
    let mut drum = unit(1, 1, 2, 2);
    drum["skSlots"] = json!([["actives.drums_of_war", 6, 15, 0, 0, 0, 8, 100, 0, 0, 0]]);
    let mut b = board(
        vec![
            drum,
            unit(2, 1, 2, 5),
            unit(3, 1, 2, 15),
            unit(4, 1, 3, 3),
            unit(5, 1, 2, 6),
            unit(6, 0, 5, 12),
        ],
        vec![],
    );
    for i in 0..5 {
        b.actors[i].faction = 4;
    }
    b.actors[2].fat = 45;
    b.actors[3].faction = 7;
    b.actors[3].fat = 35;
    b.actors[4].fat = 32;
    b.actors[4].talents.learn(Talent::Drummed);
    let choice = |b: &FlatBattleState| {
        generate_candidates_unpruned_rs(b, 0)
            .into_iter()
            .find(|c| c.kind == INCANTATION_KIND && c.slot_idx == 0)
    };
    assert!(choice(&b).is_none());
    b.actors[1].fat = 24;
    let order = choice(&b).unwrap();
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &order, REGIME_NO_FALLBACK),
        1
    );
    assert_eq!(b.actors[0].ap, 3);
    assert_eq!(
        b.actors[..5].iter().map(|a| a.fat).collect::<Vec<_>>(),
        [0, 9, 30, 35, 32]
    );
    assert!(b.actors[1].talents.has(Talent::Drummed));
    b.actors[0].ap = 9;
    b.actors[1].fat = 40;
    assert!(choice(&b).is_none());
    b.actors[1].talents.forget(Talent::Drummed);
    assert!(choice(&b).is_some());
}
