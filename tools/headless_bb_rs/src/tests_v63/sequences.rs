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
