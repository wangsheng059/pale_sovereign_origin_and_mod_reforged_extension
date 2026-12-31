use super::*;
use crate::search::*;

fn position(air: bool) -> FlatBattleState {
    let mut rider = unit(1, 0, 4, 4);
    rider["mt"] = json!({"on":1,"id":"wyvern_tamed","fam":"wyvern","tier":3,
        "dur":150,"durM":150,"fat":0,"fatM":114,"fatR":16,"sh":35,"swA":4});
    rider["fl"] = json!({"air":i32::from(air),"tko":-1,"lup":1,"ffat":0,"ffmax":114,"bw":7});
    let mut b = board(vec![rider, unit(2, 1, 4, 5)], vec![]);
    let tile = b.actors[0].tile;
    b.fire_tile_turns[tile as usize] = 3;
    b.actors[0].elem.cap = 50;
    b.actors[0].miasma_mult = 1.0;
    b.miasma.push((tile, 1, -1));
    b
}

fn transitions(b: &FlatBattleState, kind: u8) -> (f32, f32, f32, f32) {
    let c = generate_candidates_unpruned_rs(b, 0)
        .into_iter()
        .find(|c| c.kind == kind)
        .expect("explicit stance change");
    let only = [c];
    let graph = extract_public_graph_with_cands(b, 0, Some(&only), false);
    let reference = extract_public_graph_legacy_clone(b, 0, Some(&only), false);
    assert_eq!(graph.n_valid_cands, 1);
    for (actual, expected) in [
        (&graph.ent_feats, &reference.ent_feats),
        (&graph.cand_feats, &reference.cand_feats),
    ] {
        assert_eq!(actual.len(), expected.len());
        assert!(actual
            .iter()
            .zip(expected)
            .all(|(x, y)| x.is_finite() && x.to_bits() == y.to_bits()));
    }
    let (hazard, delta) = (graph.ent_feats[62], graph.cand_feats[33]);
    let mut after = b.fast_clone(63);
    assert_eq!(
        execute_candidate_rs(&mut after, 0, &c, REGIME_NO_FALLBACK),
        1
    );
    let new = extract_public_graph_with_cands(&after, 0, None, false);
    assert_eq!((hazard - new.ent_feats[62]).to_bits(), delta.to_bits());
    (hazard, delta, graph.ent_feats[56], graph.ent_feats[66])
}

#[test]
fn stance_changes_account_for_the_landing_layer_without_moving() {
    let ground = position(false);
    let (risk, delta, pressure, pin) = transitions(&ground, RiderAction::Rise as u8);
    assert_eq!(risk, 1.0 + 1.0 / 3.0);
    assert_eq!(delta, risk);
    assert!(pressure >= 0.6 && pin > 0.0);
    let air = position(true);
    let (above, land, pressure, pin) = transitions(&air, RiderAction::Land as u8);
    assert_eq!((above, land, pressure, pin), (0.0, -risk, 0.0, 0.0));
}

#[test]
fn elemental_immunity_faction_exemption_and_status_immunity_do_not_erase_terrain() {
    let mut b = position(false);
    let kind = RiderAction::Rise as u8;
    b.actors[0].elem.immune = 1 << FIRE;
    assert_eq!(transitions(&b, kind).0, 1.0 / 3.0);
    b.actors[0].elem.immune |= 1 << NECRO;
    assert_eq!(transitions(&b, kind).0, 0.0);
    b.actors[0].elem.immune = 0;
    b.actors[0].effects2 |= EFF2_IMM_FIRE;
    b.miasma[0].2 = i16::from(b.actors[0].faction);
    assert_eq!(transitions(&b, kind).0, 0.0);
    b.miasma[0].2 = -1;
    b.actors[0].perks2 |= PERK2_IMM_POISON;
    assert_eq!(transitions(&b, kind).0, 0.0);
    assert_eq!(b.fire_tile_turns[b.actors[0].tile as usize], 3);
    assert_eq!(b.miasma.len(), 1);
}

#[test]
fn crossbow_reload_feature_uses_mastery_if_shooting_created_the_slot() {
    let mut b = board(vec![unit(1, 0, 4, 4), unit(2, 1, 4, 9)], vec![]);
    let a = &mut b.actors[0];
    a.flags |= FL_IS_XBOW;
    a.crossbow_mastery_known = true;
    a.fat = 60;
    a.fat_max = 120;
    let c = CandidateAction {
        kind: RELOAD_KIND,
        target_uid: -1,
        dest_tile: a.tile,
        slot_idx: -1,
        prio_q: 0,
    };
    for (mastery, cost) in [(true, 15), (false, 20)] {
        b.actors[0].perks &= !PERK_MAST_XBOW;
        if mastery {
            b.actors[0].perks |= PERK_MAST_XBOW;
        }
        let view = PublicBoardView::from_state(&b);
        let (_, f, _) = extract_public_cands_meta_view(&view, 0, Some(&[c]), false);
        assert_eq!(f[32], (60 - cost) as f32 / 60.0);
    }
}

#[test]
fn one_ap_steps_reach_exactly_the_pin_boundary_in_public_and_masked_views() {
    for (distance, expected) in [(6, 1.0 / 3.0), (7, 0.0)] {
        for hidden in [false, true] {
            let mut b = board(
                vec![
                    unit(1, 0, 4, 4),
                    unit(2, 1, 4, 4 + distance),
                    unit(3, 1, 16, 15),
                ],
                vec![],
            );
            b.actors[1].flags2 |= FL2_PUBLIC_VIS_ROUND;
            b.actors[1].mv_ap.fill(1);
            b.actors[1].effects |= EFF_INFUSED | EFF_GRAFT_TENDON;
            if hidden {
                b.actors[2].flags2 &= !FL2_PUBLIC_VIS_ROUND;
            } else {
                b.actors[2].flags2 |= FL2_PUBLIC_VIS_ROUND;
            }
            let view = PublicBoardView::from_state(&b);
            assert_eq!(view.is_stripped_enemy(2), hidden);
            let now = extract_public_graph_with_cands(&b, 0, None, false);
            let old = extract_public_graph_legacy_clone(&b, 0, None, false);
            assert_eq!(now.ent_feats[66], old.ent_feats[66]);
            assert_eq!(now.ent_feats[66], expected);
        }
    }
}
