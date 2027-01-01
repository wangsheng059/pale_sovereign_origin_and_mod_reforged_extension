//! The movement quote used to rank an approach must allow an actual charge
//! on the resulting board. The rider does not get a second refund in flight.
use super::*;

fn runway(air: bool) -> FlatBattleState {
    let mut a = unit(1, 0, 4, 4);
    a["mt"] = json!({"on":1,"id":"test_light","fam":if air {"giant_bat"} else {"horse"},
        "tier":2,"dur":90,"durM":90,"fatM":120,"fatR":14,"lt":1,"swA":4,
        "ram":[0,0,6,11,16],"cR":4,"cT":2,"cA":1.0,"cAp":5,"cMf":22,"cCd":2});
    if air {
        a["fl"] = json!({"air":1,"solo":0,"tko":-1,"hov":11,"tkoFat":9,"dvm":1.0,"grm":0.5,"sz":5,"bw":5});
    }
    let mut b = board(vec![a, unit(2, 1, 4, 10)], vec![]);
    b.actors[0].mount.light = true;
    b.actors[0].ap = charge_price(&b, 0, false).unwrap().0 + 1;
    b
}

#[test]
fn the_last_point_can_buy_a_launch_and_the_second_command_still_fits() {
    for air in [false, true] {
        let mut b = runway(air);
        let origin = b.actors[0].tile;
        let ap = b.actors[0].ap;
        assert!(best_charge(&b, 0, 1, false).is_none());
        let offers = generate_candidates_unpruned_rs(&b, 0);
        assert_eq!(step_rider(&mut b, 0), Some(1), "air = {air}");
        let a = &b.actors[0];
        assert_ne!(a.tile, origin);
        assert_eq!(a.ap, ap - 1);
        assert_eq!(a.mount.refunded, 1);
        assert!(!a.mount.charged);
        assert!(offers
            .iter()
            .any(|c| c.dest_tile == a.tile && c.kind == MOVE_ENGAGE_KIND));
        assert!(can_charge(&b, 0, false));
        let plan = best_charge(&b, 0, 1, false).unwrap();
        assert_eq!(
            plan.mode,
            if air {
                ChargeMode::Dive
            } else {
                ChargeMode::Ground
            }
        );
        let hint = b.actors[0].mount.pending_charge.unwrap();
        assert_eq!(hint.target, 1);
        let mut blocked = b.fast_clone(123);
        // The order is a hint, not a reservation that overrides occupancy.
        std::sync::Arc::make_mut(&mut blocked.map).static_blocked[hint.landing as usize] = 1;
        let before = blocked.actors[0];
        assert!(!crate::policy::enemy::resume_charge(&mut blocked, 0));
        assert_eq!(
            (blocked.actors[0].ap, blocked.actors[0].mount.fat),
            (before.ap, before.mount.fat)
        );
        assert!(!blocked.actors[0].mount.charged);
        assert!(blocked.actors[0].mount.pending_charge.is_none());
        assert_eq!(step_by_script(&mut b, 0), Some(1));
        assert!(b.actors[0].mount.pending_charge.is_none());
        assert!(b.actors[0].mount.charged);
    }
}

#[test]
fn a_launch_without_the_move_budget_or_mount_stamina_cannot_spend_partial_resources() {
    for air in [false, true] {
        for spent in [true, false] {
            let mut b = runway(air);
            if spent {
                b.actors[0].mount.refunded = 2;
            } else {
                let mf = charge_price(&b, 0, false).unwrap().2;
                b.actors[0].mount.fat = b.actors[0].mount.fat_max - mf;
            }
            let a = b.actors[0];
            assert_eq!(step_rider(&mut b, 0), None);
            let after = &b.actors[0];
            assert_eq!(
                (after.tile, after.ap, after.mount.fat),
                (a.tile, a.ap, a.mount.fat)
            );
        }
    }
}
