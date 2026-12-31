use super::*;

fn selected(b: &FlatBattleState, uid: usize, kind: u8, dest: i16) -> CandidateAction {
    generate_candidates_rs(b, uid, 32)
        .into_iter()
        .find(|c| c.kind == kind && c.dest_tile == dest)
        .expect("explicit legal action")
}

#[test]
fn monster_sweep_spares_bystanders_without_disabling_weapon_friendly_fire_checks() {
    let mut monster = unit(1, 1, 4, 5);
    monster["skSlots"] = json!([
        ["actives.sweep", 4, 18, 1, 1, 0, 11, 100, 0, 40, 5],
        ["actives.sweep_zoc", 99, 27, 1, 1, 0, 1, 100, 0, 40, 5]
    ]);
    let mut b = board(vec![monster, unit(2, 0, 4, 6), unit(3, 1, 3, 5)], vec![]);
    let old = b.actors[2];
    let goal = b.actors[1].tile;
    let swing = selected(&b, 0, AOE_SWING_KIND, goal);
    let mut weapon = b.fast_clone(63);
    weapon.actors[0].slot_dmg_meta[swing.slot_idx as usize] |= SDMG_IS_WEAPON;
    assert_eq!(
        execute_candidate_rs(&mut weapon, 0, &swing, REGIME_NO_FALLBACK),
        0
    );
    let mut invalid = swing;
    invalid.dest_tile = old.tile;
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &invalid, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &swing, REGIME_NO_FALLBACK),
        1
    );
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (5, 18));
    assert_eq!((b.actors[2].hp, b.actors[2].tile), (old.hp, old.tile));
}

#[test]
fn normal_and_giant_charges_can_cross_an_ally_but_never_a_wall_or_an_occupied_landing() {
    for (skill, ap, fat, range) in [
        ("actives.charge", 4, 25, 2),
        ("actives.unstoppable_charge", 6, 30, 3),
    ] {
        let mut orc = unit(1, 1, 4, 4);
        orc["skSlots"] = json!([[skill, ap, fat, 1, range, 0, 9, 100, 0, 0, 1]]);
        let mut b = board(vec![orc, unit(2, 0, 4, 7), unit(3, 1, 4, 5)], vec![]);
        let dest = 4 * b.map.height as i16 + 6;
        let c = selected(&b, 0, FOOT_CHARGE_KIND, dest);
        let mut bad = c;
        bad.dest_tile = b.actors[2].tile;
        assert_eq!(execute_candidate_rs(&mut b, 0, &bad, REGIME_NO_FALLBACK), 0);
        let at = b.actors[2].tile as usize;
        std::sync::Arc::make_mut(&mut b.map).static_blocked[at] = 1;
        assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 0);
        assert_eq!(b.actors[0].ap, 9);
        std::sync::Arc::make_mut(&mut b.map).static_blocked[at] = 0;
        let from = b.actors[0].tile;
        assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
        assert_eq!(
            (b.actors[0].tile, b.actors[0].ap, b.actors[0].fat),
            (dest, 9 - ap, fat)
        );
        assert_eq!(b.occ_actor[dest as usize], 0);
        assert_eq!(b.occ_actor[from as usize], -1);
        assert_eq!(b.occ_actor[at], 2);
        assert_eq!(b.actors[0].beast.uses, 1);
        b.actors[0].ap = 9;
        assert!(!generate_candidates_rs(&b, 0, 32)
            .iter()
            .any(|x| x.kind == FOOT_CHARGE_KIND));
    }
}

#[test]
fn shout_relief_is_limited_to_hearing_allies_and_spent_once() {
    let mut leader = unit(1, 1, 4, 4);
    leader["skSlots"] = json!([["actives.warcry", 3, 12, 0, 0, 0, 9, 100, 0, 0, 1]]);
    let mut b = board(vec![leader, unit(2, 1, 4, 6), unit(3, 0, 5, 5)], vec![]);
    b.actors[1].fat = 44;
    b.actors[2].fat = 32;
    let c = selected(&b, 0, WARCRY_KIND, b.actors[0].tile);
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 0);
    assert_eq!(
        (b.actors[1].fat, b.actors[2].fat, b.actors[0].ap),
        (24, 32, 6)
    );
}

fn sky_rider(light: bool) -> Value {
    let mut r = unit(1, 0, 4, 4);
    r["mt"] = json!({"on":1,"id":"wyvern_tamed","fam":"wyvern","tier":3,"lt":light,
        "dur":150,"durM":150,"fat":0,"fatM":114,"fatR":16,"sh":35,"swA":4,"tBreath":-2});
    r["fl"] = json!({"air":1,"tko":-1,"lup":1,"spitV":1,"ffat":0,"ffmax":114,"bw":7});
    r["skSlots"] = json!([
        ["actives.pale_fly_over", 1, 0, 1, 4, 0, 8],
        ["actives.pale_mount_wyvern_spit", 4, 0, 1, 3, 0, 13]
    ]);
    r
}

#[test]
fn light_flyer_pays_up_front_crosses_ground_and_cannot_submit_a_bent_or_occupied_route() {
    use crate::hex::{compute_reachable, compute_reachable_view};
    let mut b = board(vec![sky_rider(true), unit(2, 1, 4, 5)], vec![]);
    let h = b.map.height as i16;
    let t = 4 * h + 6;
    b.actors[0].ap = 2;
    assert!(b.actors[0].mount.light);
    let view = PublicBoardView::from_state(&b);
    for grid in [
        compute_reachable(&b, 0, 2),
        compute_reachable_view(&view, 0, 2),
    ] {
        assert_eq!(grid.best_ap[t as usize], 2);
        assert_eq!(grid.best_fat[t as usize], 6);
        assert_eq!(grid.best_ap[(t - 1) as usize], 999);
    }
    let c = selected(&b, 0, RiderAction::Over as u8, t);
    let mut bad = c;
    for dest in [t - 1, 6 * h + 4, 4 * h + 9, -1] {
        bad.dest_tile = dest;
        assert_eq!(execute_candidate_rs(&mut b, 0, &bad, REGIME_NO_FALLBACK), 0);
    }
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    let a = &b.actors[0];
    assert_eq!((a.ap, a.fat, a.mount.fat, a.mount.refunded), (0, 0, 6, 2));
    assert_eq!(a.fly_cost(1), (2, 3));
}

#[test]
fn mounted_spit_uses_its_own_range_cooldown_and_mount_fatigue_and_keeps_the_riders_ammo() {
    let mut b = board(
        vec![sky_rider(false), unit(2, 1, 4, 7), unit(3, 1, 4, 8)],
        vec![],
    );
    b.actors[0].ammo = 6;
    let spit = RiderAction::Spit as u8;
    let c = selected(&b, 0, spit, b.actors[1].tile);
    assert!(!generate_candidates_unpruned_rs(&b, 0)
        .iter()
        .any(|c| c.kind == spit && c.target_uid == 2));
    let mut stale = c;
    stale.target_uid = 2;
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &stale, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 0);
    let a = &b.actors[0];
    assert_eq!(
        (a.ap, a.fat, a.mount.fat, a.ammo, a.flight.breath_cd),
        (5, 0, 12, 6, 1)
    );
}

#[test]
fn venom_already_paid_at_wait_is_not_duplicated_or_shortened_at_turn_end() {
    let mut a = unit(1, 0, 4, 4);
    a["soulVenom"] = json!(2);
    a["soulVenomDmg"] = json!(10);
    a["venomRound"] = json!(1);
    let mut b = board(vec![a, unit(2, 1, 4, 8)], vec![]);
    for (r, hp, count) in [(1, 120, 2), (2, 110, 1), (3, 100, 0)] {
        b.round = r;
        b.actors[0].turn_started = 1;
        b.actors[0].wait_spent = 0;
        wait_actor_turn(&mut b, 0);
        b.actors[0].is_turn_done = 1;
        on_actor_turn_end(&mut b, 0);
        assert_eq!((b.actors[0].hp, b.actors[0].soul.venom), (hp, count));
    }
}

#[test]
fn goblin_root_excludes_flying_targets_but_insects_can_cross_layers() {
    let mut shaman = unit(1, 1, 4, 4);
    shaman["skSlots"] = json!([
        ["actives.root", 6, 15, 1, 8, 0, 8],
        ["actives.insects", 6, 15, 1, 7, 0, 8]
    ]);
    let mut flyer = sky_rider(true);
    flyer["id"] = json!(3);
    flyer["y"] = json!(9);
    let mut b = board(
        vec![shaman, unit(2, 0, 4, 8), flyer, unit(4, 0, 4, 7)],
        vec![],
    );
    let commands = generate_candidates_unpruned_rs(&b, 0);
    let which = |sid, ti| {
        commands
            .iter()
            .find(|c| {
                c.kind == INCANTATION_KIND
                    && c.target_uid == ti
                    && b.actors[0].skill_slots[c.slot_idx as usize].ssid == sid
            })
            .copied()
    };
    let root = which(SSID_SHAMAN_ROOT, 1).unwrap();
    assert!(which(SSID_SHAMAN_ROOT, 2).is_none());
    let insects = which(SSID_INSECTS, 2).unwrap();
    let mut other = b.fast_clone(63);
    assert_eq!(
        execute_candidate_rs(&mut other, 0, &insects, REGIME_NO_FALLBACK),
        1
    );
    assert!(other.actors[2].insects_turns > 0);
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &root, REGIME_NO_FALLBACK),
        1
    );
    assert!(b.actors[1].is_rooted() && b.actors[3].is_rooted());
    assert!(!b.actors[2].is_rooted());
    assert_eq!(b.actors[0].ap, 3);
}

#[test]
fn vanilla_raiser_and_observers_raise_plan_have_independent_permissions() {
    let mut necro = unit(1, 1, 4, 4);
    necro["canRaise"] = json!(true);
    necro["skSlots"] = json!([["actives.raise_undead", 3, 10, 1, 99, 0, 8]]);
    let mut b = board(vec![necro, unit(2, 0, 4, 10)], vec![]);
    let tile = 4 * b.map.height as i16 + 2;
    b.corpse_tile[tile as usize] = CORPSE_PRESENT;
    let known = CORPSE_RFLAG_KNOWN | CORPSE_RFLAG_NATIVE_KNOWN;
    b.set_corpse_raise_info(tile as usize, known, 90, 6);
    assert!(can_raise_corpse(known, true));
    assert!(!execute_raise_undead_skill(&mut b, 0, tile, false));
    let reversed = known | CORPSE_RFLAG_NATIVE_ALLOWED | CORPSE_RFLAG_UNRAISABLE;
    b.set_corpse_raise_info(tile as usize, reversed, 90, 6);
    assert!(!execute_raise_undead_skill(&mut b, 0, tile, true));
    let c = selected(&b, 0, 25, tile);
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!(b.actors[0].ap, 6);
    assert_eq!(b.n_actors, 3);
    assert_eq!(b.actors[2].side, 1);
    assert_eq!(b.corpse_tile[tile as usize] & CORPSE_PRESENT, 0);
    assert!(!can_raise_corpse(CORPSE_RFLAG_UNRAISABLE, false));
}

#[test]
fn pinned_crossbow_can_spend_one_loaded_bolt_but_has_no_free_reload_or_followup() {
    let mut shot = arbalester();
    shot["isXbow"] = json!(true);
    shot["isLoad"] = json!(true);
    shot["ammo"] = json!(8);
    shot["skSlots"] = json!([
        ["actives.shoot_bolt", 3, 4, 1, 6, 15, 13, 100, 0, 50, 137],
        ["actives.reload_bolt", 4, 9, 0, 0, 0, 0]
    ]);
    let mut b = board(vec![shot, unit(1, 0, 4, 3), unit(3, 0, 4, 7)], vec![]);
    let shot = generate_candidates_rs(&b, 0, 32)
        .into_iter()
        .find(|c| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 2)
        .unwrap();
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &shot, REGIME_NO_FALLBACK),
        1
    );
    assert_eq!(b.actors[0].flags & FL_IS_LOADED, 0);
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &shot, REGIME_NO_FALLBACK),
        0
    );
    assert!(!generate_candidates_unpruned_rs(&b, 0)
        .iter()
        .any(|c| c.kind == RELOAD_KIND));
}

#[test]
fn orc_approaches_a_ground_opponent_instead_of_charging_a_flying_decoy() {
    let mut orc = unit(1, 1, 4, 4);
    orc["skSlots"] = json!([["actives.charge", 4, 25, 1, 2, 0, 8, 100, 0, 0, 1]]);
    let mut flyer = unit(2, 0, 4, 7);
    flyer["fl"] = json!({"solo":1,"air":1,"tko":-1,"sz":7,"ffmax":130});
    let mut b = board(vec![orc, flyer, unit(3, 0, 11, 4)], vec![]);
    assert!(b.actors[1].is_airborne());
    assert!(!generate_candidates_unpruned_rs(&b, 0).iter().any(|c| c.kind == FOOT_CHARGE_KIND));
    let mut unavailable = b.clone();
    let target = unavailable.actors[2].tile as usize;
    std::sync::Arc::make_mut(&mut unavailable.map).hides_entity[target] = 1;
    unavailable.actors[2].enemy_contact = EnemyContact::Undetected;
    let grid = crate::hex::compute_reachable(&unavailable, 0, 9);
    assert!(moves::survey(&unavailable, 0, &grid).is_none());
    unavailable.actors[2].enemy_contact = EnemyContact::Tracked;
    assert!(moves::survey(&unavailable, 0, &grid).is_some());
    let _ = step_actor_regime(&mut b, 0, REGIME_DEFAULT);
    assert_eq!(b.actors[0].beast.uses, 0);
    assert!(!b.actors[1].is_stunned());
}

#[test]
fn native_circle_strikes_one_friend_and_both_foes_once_but_player_autopilot_declines() {
    for id in ["actives.round_swing", "actives.thresh"] {
        for side in [0u8, 1] {
            let mut u = unit(1, side, 4, 4);
            u["skSlots"] = json!([
                ["actives.split_man", 6, 15, 1, 1, 0, 9, 100, 0, 25, 131],
                [id, 6, 19, 1, 1, -10, 11, 100, 0, 20, 131]
            ]);
            let friend = unit(2, side, 4, 5);
            let one = unit(3, 1 - side, 5, 4);
            let two = unit(4, 1 - side, 5, 3);
            let mut b = board(
                vec![u.clone(), friend.clone(), one.clone(), two.clone()],
                vec![],
            );
            let circle = |s: &FlatBattleState| {
                generate_candidates_unpruned_rs(s, 0)
                    .into_iter()
                    .find(|c| c.kind == AOE_THRESH_KIND)
            };
            if side == 0 {
                assert!(circle(&b).is_none());
                continue;
            }
            let c = circle(&b).unwrap();
            assert_eq!(c.target_uid, 2);
            assert_eq!(c.dest_tile, b.actors[2].tile);
            let reply = b.enemy_reply_state(0);
            assert!(circle(&reply).is_some());
            b.expected_afterstate_mode = true;
            assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
            assert_eq!((b.actors[0].ap, b.actors[0].fat), (3, 19));
            for i in 1..=3 {
                assert!(b.actors[i].hp < 120, "missed unit {i} in {id}");
            }
            let mut blocked = board(
                vec![
                    u.clone(),
                    friend.clone(),
                    one.clone(),
                    two,
                    unit(5, side, 4, 3),
                ],
                vec![],
            );
            assert!(circle(&blocked).is_none());
            assert_eq!(
                execute_candidate_rs(&mut blocked, 0, &c, REGIME_NO_FALLBACK),
                0
            );
            assert_eq!(blocked.actors[0].ap, 9);
            let few = board(vec![u, friend, one], vec![]);
            assert!(circle(&few).is_none());
        }
    }
}

#[test]
fn shaman_may_center_roots_on_a_trapped_enemy_only_if_a_neighbor_can_be_caught() {
    let mut s = unit(1, 1, 4, 3);
    s["skSlots"] = json!([["actives.root", 6, 15, 1, 8, 0, 9, 100, 0, 0, 17]]);
    let mut old = unit(2, 0, 4, 7);
    old["isRoot"] = json!(true);
    let mut b = board(vec![s, old, unit(3, 0, 4, 8)], vec![]);
    assert!(b.actors[1].is_rooted());
    let c = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == INCANTATION_KIND && c.target_uid == 1)
        .unwrap();
    let mut blocked = b.clone();
    blocked.actors[2].flags |= FL_IMM_ROOT;
    assert_eq!(
        execute_candidate_rs(&mut blocked, 0, &c, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(blocked.actors[0].ap, 9);
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert!(b.actors[2].is_rooted());
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (3, 15));
}

#[test]
fn native_raising_range_and_price_agree_in_the_menu_and_on_execution() {
    for (near, far, y, allowed) in [
        (1, 99, 16, true),
        (1, 6, 9, true),
        (1, 6, 10, false),
        (3, 9, 5, false),
    ] {
        let mut necro = unit(1, 1, 4, 3);
        necro["canRaise"] = json!(true);
        necro["skSlots"] = json!([["actives.raise_undead", 3, 10, near, far, 0, 8]]);
        let mut b = board(vec![necro, unit(2, 0, 9, 8)], vec![]);
        b.actors[0].ap = 3;
        let t = 4 * b.map.height as i16 + y;
        b.corpse_tile[t as usize] = CORPSE_PRESENT;
        b.set_corpse_raise_info(
            t as usize,
            CORPSE_RFLAG_KNOWN | CORPSE_RFLAG_NATIVE_KNOWN | CORPSE_RFLAG_NATIVE_ALLOWED,
            90,
            6,
        );
        let actions = generate_candidates_rs(&b, 0, 32);
        assert_eq!(
            actions.iter().any(|c| c.kind == 25 && c.dest_tile == t),
            allowed,
            "{near}-{far} y={y}"
        );
        assert_eq!(corpse_to_raise(&b, 0) == Some(t), allowed);
        assert_eq!(execute_raise_undead_skill(&mut b, 0, t, false), allowed);
        assert_eq!(
            (b.actors[0].ap, b.actors[0].fat),
            if allowed { (0, 10) } else { (3, 0) }
        );
    }
}

#[test]
fn a_distant_authorized_corpse_is_not_clipped_to_sixteen_hexes() {
    let mut n = unit(1, 1, 4, 3);
    n["canRaise"] = json!(true);
    n["skSlots"] = json!([["actives.raise_undead", 3, 10, 1, 99, 0, 8]]);
    let value = json!({"w":32,"h":32,"rootId":1,"round":1,"actors":[n,unit(2,0,14,12)],"tq":[1,2],"tiles":[]});
    let (mut b, uid) = parse_live_public_json(&value.to_string(), 63).unwrap();
    let tile = 4 * 32 + 29;
    b.corpse_tile[tile] = CORPSE_PRESENT;
    b.set_corpse_raise_info(
        tile,
        CORPSE_RFLAG_KNOWN | CORPSE_RFLAG_NATIVE_KNOWN | CORPSE_RFLAG_NATIVE_ALLOWED,
        90,
        6,
    );
    assert_eq!(b.map.tile_dist(b.actors[uid].tile, tile as i16), 26);
    let c = selected(&b, uid, 25, tile as i16);
    assert_eq!(execute_candidate_rs(&mut b, uid, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!(b.n_actors, 3);
    assert_eq!(b.actors[2].tile, tile as i16);
}
