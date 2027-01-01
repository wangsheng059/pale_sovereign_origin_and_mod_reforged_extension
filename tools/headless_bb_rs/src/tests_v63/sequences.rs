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

fn necro() -> Value {
    let mut actor = unit(1, 0, 4, 4);
    actor["isChief"] = json!(true);
    actor["canPoss"] = json!(true);
    actor["canInf"] = json!(true);
    actor["canReforge"] = json!(true);
    actor["canSChain"] = json!(true);
    actor["will"] = json!(94);
    actor["skSlots"] = json!([
        ["actives.possess_undead", 3, 14, 1, 99, 0, 8],
        ["actives.bgp_necro_infusion", 3, 14, 1, 8, 0, 8],
        ["actives.bgp_necro_flesh_reforge", 3, 13, 1, 5, 0, 8],
        ["actives.pale_soul_chain", 4, 16, 1, 6, 0, 8]
    ]);
    actor["posAp"] = json!(3);
    actor["posFat"] = json!(14);
    actor["rfAp"] = json!(3);
    actor["rfFat"] = json!(13);
    actor
}

fn follower(id: i32, y: i32) -> Value {
    let mut actor = unit(id, 0, 5, y);
    actor["isUd"] = json!(true);
    actor["isZomb"] = json!(true);
    actor["isPaleChmp"] = json!(true);
    actor["isSum"] = json!(true);
    actor["masterId"] = json!(1);
    actor["apMax"] = json!(6);
    actor["ap"] = json!(2);
    actor
}

#[test]
fn possession_refills_then_infusion_refreshes_without_refilling_after_an_injury() {
    let mut b = board(
        vec![necro(), follower(2, 5), follower(3, 6), unit(4, 1, 5, 7)],
        vec![],
    );
    let (init, md, rd) = (
        b.actors[1].stat_initiative(),
        b.actors[1].effective_mdef(0),
        b.actors[1].effective_rdef(0),
    );
    assert!(execute_possess_skill(&mut b, 0, 1));
    assert_eq!((b.actors[1].ap, b.actors[1].dynamic_ap_max()), (12, 12));
    assert_eq!(b.actors[1].stat_initiative(), init + 30.0);
    assert_eq!(
        (b.actors[1].effective_mdef(0), b.actors[1].effective_rdef(0)),
        (md + 6, rd + 6)
    );
    assert!((b.actors[1].possessed_received_mult() - 0.85).abs() < 1e-5);
    assert!(!execute_possess_skill(&mut b, 0, 2));
    assert!(execute_necro_infusion_rs(&mut b, 0, 1));
    assert_eq!(b.actors[1].ap, 14);
    b.actors[1].ap -= 3;
    assert!(execute_necro_infusion_rs(&mut b, 0, 1));
    assert_eq!(b.actors[1].ap, 11);
    apply_direct_hp_damage(&mut b, 3, 0, 9);
    assert!(b.holds_possession(0));
    apply_direct_hp_damage(&mut b, 3, 0, 10);
    assert_eq!(
        (
            b.actors[1].ap,
            b.actors[1].possessed_turns,
            b.actors[1].infusion_turns
        ),
        (8, 0, 2)
    );
    assert_eq!(
        (b.actors[1].effective_mdef(0), b.actors[1].effective_rdef(0)),
        (md, rd)
    );
    assert!(!b.holds_possession(0));
    b.actors[0].ap = 9;
    assert!(execute_possess_skill(&mut b, 0, 2));
    apply_direct_hp_damage(&mut b, 3, 2, 500);
    assert!(!b.holds_possession(0));
    assert!(execute_possess_skill(&mut b, 0, 1));
}

#[test]
fn reforge_consumes_one_corpse_only_for_its_owners_minion() {
    let mut stranger = follower(3, 6);
    stranger["masterId"] = json!(4);
    let mut b = board(
        vec![
            necro(),
            follower(2, 5),
            stranger,
            unit(4, 0, 5, 7),
            unit(5, 1, 4, 9),
        ],
        vec![],
    );
    let tile = b.actors[1].tile as usize;
    b.corpse_tile[tile] = CORPSE_PRESENT;
    let c = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == 31 && c.target_uid == 1)
        .unwrap();
    assert!(!execute_flesh_reforge(&mut b, 0, 2));
    assert_eq!(b.actors[0].ap, 9);
    let mut blocked = b.clone();
    blocked.corpse_tile[tile] |= CORPSE_GUARD;
    assert_eq!(
        execute_candidate_rs(&mut blocked, 0, &c, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!(b.corpse_tile[tile], 0);
    assert!(b.actors[1].effects & EFF_GRAFT_BONE != 0);
    let left = b.actors[0].ap;
    assert!(!execute_flesh_reforge(&mut b, 0, 1));
    assert_eq!(b.actors[0].ap, left);
}

#[test]
fn marked_death_seals_a_scourge_corpse_but_follows_a_hostile_champion_revival() {
    let mut foe = unit(2, 1, 4, 6);
    foe["isZomb"] = json!(true);
    foe["isSoulCol"] = json!(true);
    foe["isSoulBnd"] = json!(true);
    let mut enemy = unit(3, 1, 4, 7);
    enemy["canRaise"] = json!(true);
    let mut b = board(vec![necro(), foe, enemy], vec![]);
    let t = b.actors[1].tile;
    assert!(execute_pale_soul_chain_rs(&mut b, 0, 1));
    for oath in [1, 2] {
        let mut branch = b.clone();
        branch.oath = oath;
        apply_direct_hp_damage(&mut branch, 0, 1, 500);
        let (flags, _, _) = branch.corpse_raise_info(t as usize);
        assert_ne!(flags & CORPSE_RFLAG_PALE_SOUL, 0);
        assert!(!branch.can_sanctify_corpse_tile(t as usize));
        if oath == 2 {
            assert_eq!(branch.n_self_res, 0);
            assert!(!execute_raise_undead_skill(&mut branch, 2, t, false));
            assert!(!execute_raise_undead_skill(&mut branch, 0, t, true));
        } else {
            assert!(execute_raise_undead_skill(&mut branch, 2, t, false));
            let risen = branch.occ_actor[t as usize] as usize;
            assert_eq!(branch.soul_chain_marked_uid, risen as i16);
            assert_ne!(branch.actors[risen].effects & EFF_PALE_BOUND_SOUL, 0);
        }
    }
}

fn summoner() -> Value {
    let mut a = necro();
    a["isPaleChief"] = json!(true);
    a["canSumS"] = json!(true);
    a["canSumZ"] = json!(true);
    a["skFree"] = json!(1);
    a["zbFree"] = json!(2);
    let skills = a["skSlots"].as_array_mut().unwrap();
    skills.push(json!(["actives.pale_summon_zombie", 4, 20, 1, 1, 0, 8]));
    skills.push(json!(["actives.pale_summon_skeleton", 4, 20, 1, 1, 0, 8]));
    a
}

#[test]
fn a_mentor_keeps_a_bodyguard_charge_and_reuses_a_free_summon_before_paying_for_more() {
    let mut b = board(vec![summoner(), unit(2, 1, 12, 5)], vec![]);
    b.corpse_pool = 4;
    assert!(b.auto_mentor(0));
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert_eq!(
        (b.actor_zombie_free(0), b.actor_skel_free(0), b.corpse_pool),
        (1, 1, 4)
    );
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert_eq!(
        (b.actor_zombie_free(0), b.actor_skel_free(0), b.corpse_pool),
        (0, 1, 4)
    );
    b.actors[0].ap = 9;
    let n = b.n_actors;
    let mut danger = b.clone();
    danger.round = 4;
    assert_eq!(step_actor_regime(&mut danger, 0, REGIME_DEFAULT), 1);
    assert_eq!((danger.n_actors, danger.actor_skel_free(0)), (n + 1, 0));
    let _ = step_actor_regime(&mut b, 0, REGIME_DEFAULT);
    assert_eq!(b.actor_skel_free(0), 1);
    b.actors[0].ap = 9;
    let tile = b.map.neighbors[b.actors[0].tile as usize]
        .into_iter()
        .find(|&t| t >= 0 && b.is_tile_free(t))
        .unwrap();
    assert!(!execute_pale_summon_rs(&mut b, 0, tile, Some(true), None));
    b.extra_summons = 1;
    let mut branch = b.clone();
    assert!(execute_pale_summon_rs(
        &mut branch,
        0,
        tile,
        Some(true),
        None
    ));
    assert_eq!((branch.extra_summons, branch.corpse_pool), (0, 2));
    assert_eq!((b.extra_summons, b.corpse_pool), (1, 4));
    b.corpse_pool = 1;
    assert!(!execute_pale_summon_rs(&mut b, 0, tile, Some(true), None));
    assert_eq!((b.actors[0].ap, b.extra_summons, b.corpse_pool), (9, 1, 1));
}

#[test]
fn second_turn_reserves_a_linked_support_sequence_when_the_line_is_safe() {
    let mut b = board(vec![summoner(), follower(2, 5), unit(3, 1, 11, 5)], vec![]);
    b.round = 2;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert!(b.actors[1].possessed_turns > 0);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert!(b.actors[1].infusion_turns > 0);
    assert_eq!((b.actors[1].dynamic_ap_max(), b.actors[1].ap), (14, 14));
    assert_eq!(b.n_actors, 3);
}

#[test]
fn reload_after_shooting_uses_the_actual_mastery_when_the_loaded_slot_was_hidden() {
    for trained in [false, true] {
        let mut shot = arbalester();
        shot["isXbow"] = json!(true);
        shot["isLoad"] = json!(true);
        shot["hasCrossbowMastery"] = json!(trained);
        shot["ammo"] = json!(8);
        shot["skSlots"] = json!([["actives.shoot_bolt", 3, 4, 1, 6, 15, 13, 100, 0, 50, 137]]);
        let mut b = board(vec![shot, unit(1, 0, 4, 6)], vec![]);
        for kind in [ATTACK_PRIMARY_KIND, RELOAD_KIND] {
            let c = generate_candidates_unpruned_rs(&b, 0)
                .into_iter()
                .find(|c| c.kind == kind)
                .unwrap();
            assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
        }
        assert_eq!(
            (b.actors[0].ap, b.actors[0].fat),
            (2, if trained { 19 } else { 24 })
        );
        assert_ne!(b.actors[0].flags & FL_IS_LOADED, 0);
    }
}

#[test]
fn mounted_spear_tax_returns_after_the_free_thrust_without_refreshing_the_live_board() {
    let mut a = unit(1, 0, 4, 4);
    a["mt"] = json!({"on":1,"id":"bone_warhorse","fam":"horse","dur":30,"durM":30,"fatM":78,"lt":1,"swA":4});
    a["ap"] = json!(12);
    a["apMax"] = json!(12);
    a["wepM"] = json!(32);
    a["hasMSp"] = json!(true);
    a["pFat"] = json!(4);
    a["skSlots"] = json!([["actives.thrust", 0, 4, 1, 1, 10, 9, 100, 0, 25, 137]]);
    let mut b = board(vec![a, unit(2, 1, 4, 5)], vec![]);
    for expected in [(12, 4), (7, 12)] {
        let c = generate_candidates_unpruned_rs(&b, 0)
            .into_iter()
            .find(|c| c.kind == ATTACK_PRIMARY_KIND)
            .unwrap();
        assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
        assert_eq!((b.actors[0].ap, b.actors[0].fat), expected);
    }
}

#[test]
fn disarmed_fists_do_not_carry_the_weapons_elements_or_survive_disarm_expiry() {
    let mut a = unit(1, 0, 4, 4);
    a["isDis"] = json!(true);
    a["el"] = json!({"weapon":[0,0,[1,2,8,8,0]]});
    a["skSlots"] = json!([["actives.hand_to_hand", 4, 5, 1, 1, 0, 9, 100, 0, 10, 33]]);
    let mut b = board(vec![a, unit(2, 1, 4, 5)], vec![]);
    b.expected_afterstate_mode = true;
    let c = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == FISTS_KIND)
        .unwrap();
    assert!(c.slot_idx >= 0);
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (5, 5));
    assert_eq!(b.actors[1].elem.count(FIRE), 0);
    b.actors[0].disarm_turns = 0;
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 0);
    assert_eq!(b.actors[0].ap, 5);
}

#[test]
fn fire_bomb_can_use_an_empty_center_between_enemies_and_must_not_be_reused() {
    let mut a = unit(1, 0, 4, 4);
    a["bombs"] = json!(1);
    a["skSlots"] = json!([["actives.throw_fire_bomb", 5, 20, 1, 3, 0, 9, 100, 0, 0, 17]]);
    let mut b = board(vec![a, unit(2, 1, 4, 6), unit(3, 1, 4, 8)], vec![]);
    let c = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == THROW_BOMB_KIND)
        .unwrap();
    assert_eq!(b.occ_actor[c.dest_tile as usize], -1);
    for i in [1, 2] {
        assert_eq!(b.map.tile_dist(c.dest_tile, b.actors[i].tile), 1);
    }
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    b.actors[0].ap = 9;
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 0);
    assert_eq!(b.actors[0].ap, 9);
}

#[test]
fn ordinary_ground_path_crosses_a_friendly_flyer_but_cannot_stop_or_pass_a_hostile_one() {
    for side in [0, 1] {
        let mut air = unit(2, side, 4, 5);
        air["fl"] = json!({"solo":1,"air":1,"tko":-1,"ffmax":105,"sz":6});
        let mut b = board(vec![unit(1, 0, 4, 4), air], vec![]);
        assert!(b.actors[1].is_airborne());
        let mid = b.actors[1].tile as usize;
        let dest = mid + 1;
        let view = PublicBoardView::from_state(&b);
        let full = crate::hex::compute_reachable(&b, 0, 9);
        let seen = crate::hex::compute_reachable_view(&view, 0, 9);
        let cost = if side == 0 { (4, 8) } else { (6, 12) };
        for g in [&full, &seen] {
            assert_eq!(g.best_ap[mid], 999);
            assert_eq!((g.best_ap[dest], g.best_fat[dest]), cost);
        }
        assert!(walk_along(&mut b, 0, dest as i16, &full));
        assert_eq!((b.actors[0].ap, b.actors[0].fat), (9 - cost.0, cost.1));
        assert_eq!((b.occ_actor[mid], b.occ_actor[dest]), (1, 0));
    }
}

#[test]
fn a_pinned_airborne_rider_can_swap_to_the_actual_spare_once_and_switch_its_element() {
    let mut a = unit(1, 0, 4, 4);
    a["mt"] = json!({"on":1,"id":"vampiric_bat_mount","fam":"giant_bat","dur":80,"durM":80,"fatM":105,"lt":1,"swA":4,"pk":1});
    a["fl"] = json!({"air":1,"tko":-1,"ffmax":105,"sz":5,"gbat":1});
    a["lnc"] = json!({"c":54,"s":[50,70],"w":12});
    a["hasQH"] = json!(true);
    a["ap"] = json!(5);
    a["wepM"] = json!(32);
    a["skSlots"] = json!([
        [
            "actives.pale_lance_thrust",
            4,
            14,
            1,
            2,
            0,
            9,
            100,
            0,
            25,
            137
        ],
        [
            "actives.pale_lance_poke",
            4,
            12,
            1,
            1,
            10,
            9,
            100,
            0,
            25,
            137
        ]
    ]);
    a["el"] = json!({"weapon":[0,0,[1,2,8,8,0]]});
    a["bagSlots"] = json!([
        [
            6,
            4,
            10,
            1,
            1,
            5,
            41,
            45,
            80,
            20,
            0,
            0,
            16,
            4,
            [0, 0, [1, 3, 7, 7, 0]],
            35
        ],
        [
            6,
            4,
            10,
            1,
            1,
            5,
            41,
            45,
            80,
            20,
            0,
            0,
            16,
            4,
            [0, 0, [1, 4, 9, 9, 0]],
            36
        ]
    ]);
    a["sprClass"] = json!("arming_sword");
    a["spr"] = json!({"id":"36","dmg":80,"t":16,"friendly":1,"g":[5,1,0.8,0,-2,-5,3,0],"h2":0,"sk":[[4,10,5,1,20,163,0]]});
    let mut t = unit(2, 1, 4, 5);
    t["fl"] = json!({"solo":1,"air":1,"tko":-1,"ffmax":130,"sz":7});
    let b = board(vec![a, t], vec![]);
    let swap = generate_candidates_rs(&b, 0, 32)
        .into_iter()
        .find(|c| c.kind == QH_SWAP_KIND && c.dest_tile == QH_SUB_LANCE)
        .unwrap();
    let mut branch = b.clone();
    assert_eq!(
        execute_candidate_rs(&mut branch, 0, &swap, REGIME_NO_FALLBACK),
        1
    );
    let u = &branch.actors[0];
    assert_eq!(u.ap, 5);
    assert!(!u.lance.held && u.spare.lance.held);
    assert_eq!(u.elem.weapon.active[0].col, THUNDER as u8);
    assert_eq!(u.elem.bag[0].active[0].col, ICE as u8);
    assert_eq!(u.elem.bag[1].active[0].col, FIRE as u8);
    assert_eq!(b.actors[0].elem.weapon.active[0].col, FIRE as u8);
    assert_eq!(
        execute_candidate_rs(&mut branch, 0, &swap, REGIME_NO_FALLBACK),
        0
    );
    for reset in [0, 1] {
        let mut alt = b.clone();
        if reset == 0 {
            alt.actors[0].spare.friendly = Some(false);
        } else {
            alt.actors[1].flight = Default::default();
        }
        assert_eq!(
            execute_candidate_rs(&mut alt, 0, &swap, REGIME_NO_FALLBACK),
            0
        );
        assert!(alt.actors[0].lance.held);
    }
}

fn weakening_mentor() -> Value {
    let mut a = necro();
    a["isPaleChief"] = json!(true);
    a["canWeaken"] = json!(true);
    a["wkAp"] = json!(5);
    a["wkRng"] = json!(5);
    a["wkFat"] = json!(14);
    a["wkAOE"] = json!(false);
    a["skSlots"] = json!([
        ["actives.pale_weaken", 5, 14, 2, 5, 0, 8],
        ["actives.bgp_necro_raise", 4, 14, 1, 5, 0, 8]
    ]);
    a
}

#[test]
fn quoted_weaken_fatigue_is_not_surcharged_twice_and_keeps_the_raise_budget() {
    let a = weakening_mentor();
    let mut foe = unit(2, 1, 4, 6);
    foe["hp"] = json!(10);
    let mut b = board(vec![a, foe, unit(3, 1, 5, 7)], vec![]);
    b.actors[0].skill_fat_add = 2;
    b.actors[0].fat = 92;
    b.actors[0].skills |= SK_BGP_RAISE;
    b.actors[0].raise_range = 5;
    let attack = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == 28 && c.target_uid == 1)
        .unwrap();
    assert!(attack.slot_idx >= 0);
    let tile = b.actors[1].tile;
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &attack, REGIME_NO_FALLBACK),
        1
    );
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (4, 106));
    assert!(!b.actors[1].alive_on_map());
    assert!(!execute_weaken(&mut b, 0, 2));
    assert!(execute_raise_undead_skill(&mut b, 0, tile, true));
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (0, 120));
}

#[test]
fn mentor_checks_effective_necro_damage_before_spending_the_last_spell_on_a_wounded_target() {
    let mut a = weakening_mentor();
    a["ap"] = json!(5);
    let mut bait = unit(2, 1, 4, 6);
    bait["hp"] = json!(8);
    bait["el"] = json!({"imm":128});
    let mut caster = unit(3, 1, 4, 8);
    caster["canRaise"] = json!(true);
    let mut b = board(vec![a, bait, caster], vec![]);
    assert!(b.auto_mentor(0));
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert_eq!(b.actors[1].hp, 8);
    assert_eq!(b.actors[1].weaken_turns, 0);
    assert!(b.actors[2].weaken_turns > 0);
    assert_eq!(b.actors[0].ap, 0);
}

fn archer_with_two_shots(ammo: i16) -> Value {
    let mut u = unit(1, 0, 4, 3);
    u["isRng"] = json!(true);
    u["canMelee"] = json!(false);
    u["ammo"] = json!(ammo);
    u["isBow"] = json!(true);
    u["skSlots"] = json!([
        ["actives.quick_shot", 4, 12, 1, 7, 0, 13, 100, 0, 35, 137],
        ["actives.aimed_shot", 7, 15, 1, 8, 10, 13, 110, 91, 40, 137]
    ]);
    u["skDist"] = json!([-4, -2]);
    u["pMaxR"] = json!(7);
    u["pFat"] = json!(12);
    u["pQuick"] = json!(true);
    u
}

#[test]
fn aimed_shots_use_their_own_profile_and_recheck_the_target_on_execution() {
    let mut b = board(vec![archer_with_two_shots(3), unit(2, 1, 4, 11)], vec![]);
    let c = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == 13)
        .unwrap();
    let p = AttackProfile::aimed_slot(&b.actors[0], Some(c.slot_idx as usize)).unwrap();
    assert!(p.is_aimed && !p.is_quick_shot);
    assert_eq!(
        (p.max_r, p.dist_pen, p.hit_bonus, p.ap_cost, p.fat_cost),
        (8, -2, 10, 7, 15)
    );
    assert!((p.dir_mult - 0.40).abs() < 0.0001 && (p.dmg_mult - 1.1).abs() < 0.0001);
    let mut stale = b.clone();
    stale.actors[1].side = 0;
    assert_eq!(
        execute_candidate_rs(&mut stale, 0, &c, REGIME_NO_FALLBACK),
        0
    );
    assert_eq!(stale.actors[0].ap, 9);
    b.actors[0].perks2 |= PERK2_HIP_SHOOTER;
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_NO_FALLBACK), 1);
    assert_eq!(
        (
            b.actors[0].ap,
            b.actors[0].fat,
            b.actors[0].ammo,
            b.actors[0].hip_shooter_cnt
        ),
        (2, 15, 2, 0)
    );
}

#[test]
fn bow_policy_keeps_one_aimed_arrow_when_the_second_quick_shot_is_not_affordable() {
    for (ammo, spent, ap) in [(1, 0, 2), (3, 100, 2), (3, 0, 5)] {
        let mut u = archer_with_two_shots(ammo);
        u["fat"] = json!(spent);
        let mut b = board(vec![u, unit(2, 1, 4, 6)], vec![]);
        assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
        assert_eq!(b.actors[0].ap, ap, "ammo {ammo}, spent {spent}");
    }
}

#[test]
fn equipped_net_is_a_frontline_action_only_when_enabled_and_a_viable_threat_is_in_range() {
    let mut rider = unit(2, 1, 4, 6);
    rider["fl"] = json!({"solo":1,"air":1,"tko":-1,"ffmax":130,"sz":7});
    rider["rdef"] = json!(0);
    let mut b = board(vec![netter(), rider.clone()], vec![]);
    b.auto_equipped_net = Some(true);
    b.expected_afterstate_mode = true;
    let mut off = b.fast_clone(63);
    off.auto_equipped_net = Some(false);
    let mut thrower = netter();
    thrower["rsk"] = json!(3);
    rider["rdef"] = json!(90);
    let mut poor = board(vec![thrower, rider], vec![]);
    poor.auto_equipped_net = Some(true);
    assert_eq!(net_hitchance_vs_airborne(&poor, 0, 1), 5);
    assert_eq!(b.auto_equipped_net, Some(true));
    assert_eq!(poor.auto_equipped_net, Some(true));
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert!(!b.actors[0].has_skill_slot(SSID_THROW_NET));
    assert_eq!(b.actors[0].bag_nets, 2);
    for state in [&mut off, &mut poor] {
        let _ = net(state, 1);
        step_actor_regime(state, 0, REGIME_DEFAULT);
        assert!(state.actors[0].has_skill_slot(SSID_THROW_NET));
        assert_eq!(state.actors[0].bag_nets, 2);
    }
}

#[test]
fn a_free_spear_attack_leaves_room_for_a_paid_thrust_and_the_equipped_net() {
    let mut a = netter();
    a["wepM"] = json!(32);
    a["hasMSp"] = json!(true);
    a["pFat"] = json!(4);
    a["skSlots"] = json!([
        ["actives.thrust", 0, 4, 1, 1, 10, 9, 100, 0, 25, 137],
        ["actives.throw_net", 5, 25, 1, 2, 0, 9, 100, 0, 0, 17]
    ]);
    let mut enemy = unit(2, 1, 4, 5);
    enemy["ap"] = json!(0);
    enemy["hp"] = json!(300);
    enemy["hpMax"] = json!(300);
    let mut b = board(vec![a, enemy], vec![]);
    b.auto_equipped_net = Some(true);
    b.expected_afterstate_mode = true;
    let mut shield = b.clone();
    shield.actors[1].flags |= FL_HAS_SHIELD;
    shield.actors[1].sh_cond = 40;
    assert_eq!(step_actor_regime(&mut shield, 0, REGIME_DEFAULT), 1);
    assert!(shield.actors[1].is_rooted());
    assert_eq!(shield.actors[0].ap, 4);
    for (ap, fat, hand) in [(9, 4, true), (5, 12, true), (0, 37, false)] {
        assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
        assert_eq!(
            (
                b.actors[0].ap,
                b.actors[0].fat,
                b.actors[0].has_skill_slot(SSID_THROW_NET)
            ),
            (ap, fat, hand)
        );
    }
    assert!(b.actors[1].is_rooted());
}

fn hunter_case(class: &str, armed: bool) -> FlatBattleState {
    let mut rider = netter();
    rider["fh"] = json!({"key":class,"skyHunter":i32::from(armed)});
    rider["fl"] = json!({"air":1,"tko":-1,"lup":1,"ffmax":105,"sz":5,"gbat":1});
    rider["mt"] = json!({"on":1,"id":"vampiric_bat_mount","fam":"giant_bat","dur":80,"durM":80,"fatM":105,"lt":1,"swA":4});
    rider["skSlots"].as_array_mut().unwrap().push(json!([
        "actives.pale_mount_bat_shriek",
        4,
        0,
        1,
        4,
        0,
        8
    ]));
    let mut foe = unit(2, 1, 4, 9);
    foe["fl"] = json!({"solo":1,"air":1,"tko":-1,"ffmax":130,"sz":7});
    board(vec![rider, foe, unit(3, 1, 6, 4)], vec![])
}

#[test]
fn sky_hunters_reserve_net_and_hover_before_a_paid_step_and_recheck_the_throw() {
    for (cls, flag) in [
        ("goblin_sky_hunter", false),
        ("bgp_undead_goblin_sky_hunter", false),
        ("bgp_pet_goblin_sky_hunter", false),
        ("player", true),
    ] {
        let mut b = hunter_case(cls, flag);
        let from = b.actors[0].tile;
        let actions = generate_candidates_unpruned_rs(&b, 0);
        assert_eq!(step_flyer(&mut b, 0), Some(1));
        let moved = b.actors[0];
        assert_ne!(from, moved.tile, "{cls}");
        assert!(actions
            .iter()
            .any(|x| x.kind == MOVE_ENGAGE_KIND && x.dest_tile == moved.tile));
        assert!(moved.ap >= 6 && moved.ap < 9);
        assert_eq!(moved.flight.breath_cd, 0);
        assert!(moved.mount.fat_left() >= hover_cost(&moved, false));
        let c = net(&b, 1);
        let mut invalid = b.fast_clone(3);
        invalid.actors[1].effects |= EFF_NET;
        assert_eq!(
            execute_candidate_rs(&mut invalid, 0, &c, REGIME_NO_FALLBACK),
            0
        );
        assert_eq!(invalid.actors[0].ap, moved.ap);
        assert_eq!(step_flyer(&mut b, 0), Some(1));
        assert_eq!(b.actors[0].ap, moved.ap - 6);
        assert_eq!(b.actors[0].flight.breath_cd, 0);
    }
}

#[test]
fn sky_hunters_cannot_stage_a_throw_with_exhausted_mount_or_inadequate_accuracy() {
    for case in 0..4 {
        let mut b = hunter_case("bgp_pet_goblin_sky_hunter", false);
        let a = &mut b.actors[0];
        match case {
            0 => a.mount.fat = a.mount.fat_max,
            1 => a.ap = 6,
            2 => b.actors[1].flight.size_value = 10,
            _ => a.r1_rsk_unbaked = 4.0,
        }
        assert!(
            crate::policy::nets::air_step(&b, 0).is_none(),
            "case {case}"
        );
        if case == 2 {
            assert!(!can_net_target(&b.actors[1]));
        }
        if case == 3 {
            assert_eq!(net_hitchance_vs_airborne(&b, 0, 1), 5);
        }
    }
}

#[test]
fn the_hunt_and_elemental_breed_bonus_are_independent() {
    let b = hunter_case("bgp_pet_goblin_sky_hunter", false);
    assert!(b.actors[0].front.sky_hunter);
    assert!(!b.actors[0].front.hunter_bat);
    let mut other = hunter_case("player", false);
    assert!(!other.actors[0].front.sky_hunter);
    assert!(crate::policy::nets::air_step(&other, 0).is_none());
    other.actors[2].flight.shriek_turns = 1;
    let before = other.actors[0].ap;
    assert!(!crate::policy::innate::step(&mut other, 0));
    assert_eq!(other.actors[0].ap, before);
    other.actors[2].flight.shriek_turns = 0;
    assert!(crate::policy::innate::step(&mut other, 0));
    assert_eq!(other.actors[0].ap, before - 4);
    assert_eq!(other.actors[2].flight.shriek_turns, 2);
}

#[test]
fn melee_after_moving_cannot_target_a_flyer_even_with_a_stale_tree_suggestion() {
    let mut a = unit(1, 0, 4, 4);
    a["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 10, 9, 100, 85, 20, 0]]);
    let mut b = board(vec![a, unit(2, 1, 4, 6)], vec![]);
    let walk = CandidateAction::new(MOVE_ENGAGE_KIND, 4 * 18 + 5, -1, 86);
    let attack = CandidateAction::with_slot(ATTACK_PRIMARY_KIND, 0, b.actors[1].tile, 1, 90);
    for airborne in [false, true] {
        if airborne {
            b.actors[1].flight.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_AIRBORNE;
        }
        for tree in [None, Some((attack, 5, 7))] {
            let (_, _, _, next, _) = crate::plan_b_eval::resolve_scheme_a_plan(
                &b,
                0,
                REGIME_DEFAULT as usize,
                true,
                walk,
                tree,
                63,
            );
            let strike =
                next.filter(|(c, _, _)| c.kind == ATTACK_PRIMARY_KIND && c.target_uid == 1);
            assert_eq!(
                strike.is_some(),
                !airborne,
                "air={airborne} tree={tree:?} next={next:?}"
            );
        }
    }
}

#[test]
fn a_grounded_follow_up_can_replace_an_airborne_target_without_losing_the_swing() {
    let mut a = unit(1, 0, 4, 4);
    a["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 10, 9, 100, 85, 20, 0]]);
    let mut b = board(vec![a, unit(2, 1, 4, 6), unit(3, 1, 5, 5)], vec![]);
    b.actors[1].flight.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_AIRBORNE;
    b.actors[1].hp = 1;
    let walk = CandidateAction::new(MOVE_ENGAGE_KIND, 4 * 18 + 5, -1, 86);
    let stale = CandidateAction::with_slot(ATTACK_PRIMARY_KIND, 0, b.actors[1].tile, 1, 90);
    let (_, _, _, next, _) = crate::plan_b_eval::resolve_scheme_a_plan(
        &b,
        0,
        REGIME_DEFAULT as usize,
        true,
        walk,
        Some((stale, 5, 7)),
        63,
    );
    let (strike, _, _) = next.expect("keep the reachable ground target");
    assert_eq!((strike.kind, strike.target_uid), (ATTACK_PRIMARY_KIND, 2));
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &walk, REGIME_NO_FALLBACK),
        1
    );
    assert_eq!(
        execute_candidate_rs(&mut b, 0, &strike, REGIME_NO_FALLBACK),
        1
    );
    assert_eq!(b.actors[0].ap, 3);
    assert_eq!(b.actors[1].hp, 1);
}

#[test]
fn a_bow_compares_the_aimed_only_ring_before_selecting_a_quick_pair() {
    let shooter = archer_with_two_shots(4);
    let mut tank = unit(2, 1, 7, 4);
    tank["rdef"] = json!(42);
    tank["bArm"] = json!(200);
    tank["bArmMax"] = json!(200);
    let mut caster = unit(3, 1, 4, 11);
    caster["hp"] = json!(4);
    caster["rdef"] = json!(-10);
    let mut restricted = shooter.clone();
    restricted["skTgtOk"] = json!({"actives.aimed_shot": [2]});
    let mut blocked = board(vec![restricted, tank.clone(), caster.clone()], vec![]);
    let mut b = board(vec![shooter, tank, caster], vec![]);
    b.actors[2].skills |= SK_RAISE_UNDEAD;
    blocked.actors[2].skills |= SK_RAISE_UNDEAD;
    b.expected_afterstate_mode = true;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert_eq!(b.actors[0].ap, 2);
    assert_eq!(b.actors[1].body_arm, 200);
    assert!(b.actors[2].hp < 4);
    // A live whitelist is a hard limit even for a near-certain kill.
    assert!(!blocked.is_root_skill_target_ok(0, Some(1), SSID_AIMED_SHOT, 2));
    blocked.expected_afterstate_mode = true;
    assert_eq!(step_actor_regime(&mut blocked, 0, REGIME_DEFAULT), 1);
    assert_eq!(blocked.actors[2].hp, 4);
}

#[test]
fn a_backliner_spends_the_last_step_on_safety_and_does_not_flee_from_a_net() {
    let mut u = archer_with_two_shots(3);
    u["ap"] = json!(2);
    u["priorUse"] = json!(true);
    let mut b = board(vec![u, unit(2, 1, 4, 5)], vec![]);
    let mut safe = b.fast_clone(64);
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert!(b.map.tile_dist(b.actors[0].tile, b.actors[1].tile) >= 3);
    assert_eq!(b.actors[0].ap, 0);
    safe.actors[1].effects |= EFF_NET;
    let origin = safe.actors[0].tile;
    let _ = step_actor_regime(&mut safe, 0, REGIME_DEFAULT);
    assert_eq!(safe.actors[0].tile, origin);
}

#[test]
fn an_archer_keeps_a_paid_attack_if_retreat_would_consume_it() {
    let mut u = archer_with_two_shots(1);
    u["ap"] = json!(4);
    let mut b = board(vec![u, unit(2, 1, 4, 5)], vec![]);
    let origin = b.actors[0].tile;
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert_eq!(b.actors[0].tile, origin);
    assert_eq!(b.actors[0].ammo, 0);
}
