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
fn one_ap_keeps_a_real_support_window_without_assuming_the_spell() {
    let mut target = unit(1, 0, 4, 7);
    target["isUd"] = json!(true);
    target["ap"] = json!(1);
    target["turnStarted"] = json!(true);
    let mut caster = unit(2, 0, 5, 7);
    caster["isChief"] = json!(true);
    caster["canPoss"] = json!(true);
    caster["posAp"] = json!(3);
    caster["posFat"] = json!(14);
    caster["posRng"] = json!(8);
    let mut b = board(vec![target.clone(), caster.clone(), unit(3, 1, 6, 8)], vec![]);
    let wait = |b: &FlatBattleState| generate_candidates_rs(b,0,32).into_iter().find(|c| c.kind == 1);
    let option = wait(&b).expect("pending possession can restore an undead ally");
    let mut paid = b.clone();
    assert_eq!(execute_candidate_rs(&mut paid,0,&option,REGIME_NO_FALLBACK),2);
    wait_actor_turn(&mut paid,0);
    assert_eq!(paid.actors[0].ap,1);
    assert_eq!(paid.pop_tq(),Some(1));
    assert!(execute_possess_skill(&mut paid,1,0));
    assert!(paid.actors[0].ap>1);
    assert!(wait(&paid).is_none());
    b.actors[1].is_turn_done = 1;
    assert!(wait(&b).is_none());
    b.actors[1].is_turn_done = 0;
    b.actors[1].ap = 2;
    b.actors[1].wait_spent = 1;
    assert!(wait(&b).is_none());
    b.actors[1].ap = 9;
    assert!(wait(&b).is_some());
    // Reparse the alternate loadout. Clearing a bit alone would leave the
    // inferred possession slot in place and still permit a real cast.
    caster["canPoss"] = json!(false);
    caster["canInf"] = json!(true);
    b = board(vec![target, caster, unit(3, 1, 6, 8)], vec![]);
    assert!(!b.actors[1].has_skill_slot(SSID_POSSESS_UNDEAD));
    let mut infused = b.clone();
    assert!(wait(&infused).is_some());
    wait_actor_turn(&mut infused,0);
    assert!(execute_necro_infusion_rs(&mut infused,1,0));
    assert_eq!(infused.actors[0].ap,3);
    b.actors[0].infusion_turns = 1;
    assert!(wait(&b).is_none());
    b.actors[0].infusion_turns = 0;
    b.actors[1].morale = MORALE_FLEEING;
    assert!(wait(&b).is_none());
    b.actors[1].morale = MORALE_STEADY;
    assert!(wait(&b).is_some());
    b.tq_head = b.tq_tail;
    assert!(wait(&b).is_none());
}

#[test]
fn wait_fifo_partial_ap_and_next_round_latch_survive_live_resume() {
    let mut u = unit(1, 0, 4, 7);
    u["ap"] = json!(3);
    u["fat"] = json!(10);
    u["turnStarted"] = json!(true);
    let mut b = board(vec![u.clone(), arbalester(), unit(3, 0, 7, 9)], vec![]);
    assert!(b.may_defer(0));
    let choices = generate_candidates_rs(&b, 0, 32);
    assert!(choices.iter().any(|c| c.kind == 1));
    assert!(choices.iter().any(|c| matches!(c.kind, 15 | MOVE_ENGAGE_KIND)));
    wait_actor_turn(&mut b, 0);
    assert_eq!(&b.turn_queue[b.tq_head..b.tq_tail], &[1, 2, 0]);
    assert_eq!((b.actors[0].ap,b.actors[0].fat), (3,10));
    assert!(!b.may_defer(0));
    assert_eq!(b.pop_tq(), Some(1));
    wait_actor_turn(&mut b, 1);
    assert_eq!(&b.turn_queue[b.tq_head..b.tq_tail], &[2,0,1]);
    u["ws"] = json!(1);
    let mut resumed = board(vec![u, arbalester()], vec![]);
    assert_eq!(resumed.actors[0].waited_last_round, 1);
    assert!(generate_candidates_rs(&resumed,0,32).iter().all(|c| c.kind != 1));
    resumed.actors[0].init = 120;
    resumed.actors[0].fat = 0;
    let mut relentless = resumed.clone();
    relentless.actors[0].perks |= PERK_RELENTLESS;
    start_new_round(&mut resumed);
    start_new_round(&mut relentless);
    assert_eq!(resumed.pop_tq(), Some(1));
    assert_eq!(relentless.pop_tq(), Some(0));
    start_new_round(&mut resumed);
    assert_eq!(resumed.pop_tq(), Some(0));
}

#[test]
fn command_link_wait_binds_one_active_attempt_and_never_rearms_on_import() {
    let mut lead = unit(1,0,4,7);
    lead["msk"] = json!(55);
    lead["cmdFangs"] = json!(1);
    let mut leader = unit(3,0,8,9);
    leader["flawsCommander"] = json!(true);
    let foe = unit(2,1,5,7);
    let mut b = board(vec![lead.clone(),foe.clone(),leader.clone()],vec![]);
    let p = AttackProfile::primary_of(&b.actors[0]);
    let before = calc_hitchance(&b,0,1,&p);
    assert_eq!(b.actors[0].fangs_bonus(),0);
    wait_actor_turn(&mut b,0);
    assert_eq!(calc_hitchance(&b,0,1,&p),before+15);
    assert_eq!(b.actors[0].fangs_bonus(),15);
    let mut shot = p;
    shot.is_ranged = true;
    let mut unprimed = b.clone();
    unprimed.actors[0].fangs_ready = false;
    assert_eq!(calc_hitchance(&b,0,1,&shot),calc_hitchance(&unprimed,0,1,&shot)+15);
    let mut seen = [false;2];
    for seed in 1..=24 {
        let mut draw = b.fast_clone(seed);
        draw.active_uid = 0;
        let (paid,hit) = execute_attack_report_hit(&mut draw,0,1,&p);
        assert!(paid && !draw.actors[0].fangs_ready);
        seen[usize::from(hit)] = true;
    }
    assert_eq!(seen,[true,true]);
    let mut reaction = b.clone();
    reaction.active_uid = 1;
    assert!(execute_attack(&mut reaction,0,1,&p));
    assert!(reaction.actors[0].fangs_ready);
    let mut expected = b.clone();
    expected.active_uid = 0;
    expected.expected_afterstate_mode = true;
    assert!(execute_attack(&mut expected,0,1,&p));
    assert!(!expected.actors[0].fangs_ready);
    lead["ws"] = json!(1);
    let imported = board(vec![lead.clone(),foe.clone(),leader.clone()],vec![]);
    assert!(!imported.actors[0].fangs_ready);
    lead["cmdFangs"] = json!(2);
    let mut loaded = board(vec![lead,foe,leader],vec![]);
    assert!(loaded.actors[0].fangs_ready);
    on_actor_killed(&mut loaded,None,2,false);
    assert!(!loaded.actors[0].fangs_eligible && !loaded.actors[0].fangs_ready);
    start_new_round(&mut b);
    assert!(b.actors[0].fangs_eligible && !b.actors[0].fangs_ready);
}

#[test]
fn model_wait_obeys_the_same_pending_queue_and_second_wind_checks() {
    use crate::enemy_bc::{execute_enemy_bc_cand, EnemyBcCand, EACT_WAIT_OR_PASS, ESUB_WAIT};
    let mut b = board(vec![unit(1,0,4,7), arbalester()],vec![]);
    let order = EnemyBcCand { act_type:EACT_WAIT_OR_PASS, sub_op:ESUB_WAIT, ..Default::default() };
    b.tq_head=b.tq_tail;
    assert_eq!(execute_enemy_bc_cand(&mut b,1,&order),0);
    b.push_tq(0);
    assert_eq!(execute_enemy_bc_cand(&mut b,1,&order),2);
    b.actors[0].is_turn_done=1;
    assert_eq!(execute_enemy_bc_cand(&mut b,1,&order),0);
    b.actors[1].ap = 1;
    b.actors[1].perks |= PERK_SECOND_WIND;
    assert_eq!(execute_enemy_bc_cand(&mut b,1,&order),2);
    b.actors[1].wait_spent = 1;
    assert_eq!(execute_enemy_bc_cand(&mut b,1,&order),0);
}

#[test]
fn waiting_discounts_order_additions_before_rounding_and_before_fatigue_recovery() {
    let mut who = unit(1,0,4,6);
    who["iniV"] = json!([185,1,1,0,40,70,1]);
    let mut b = board(vec![who.clone(),arbalester()],vec![]);
    let a = &mut b.actors[0];
    assert_eq!(a.next_order(0,false,0.0),225.0);
    assert_eq!(a.next_order(0,true,0.0),168.0);
    assert_eq!(a.next_order(16,true,0.0),156.0);
    a.perks |= PERK_RELENTLESS;
    assert_eq!(a.next_order(0,true,0.0),225.0);
    who["stagT"] = json!(2);
    who["stagEndNext"] = json!(true);
    let mut pushed = board(vec![who,arbalester()],vec![]);
    assert_eq!(pushed.actors[0].next_order(0,true,0.0),-100000.0);
    start_new_round(&mut pushed);
    assert_eq!(pushed.pop_tq(),Some(1));
    assert!(!pushed.actors[0].tier_last_next);
}

#[test]
fn dead_or_completed_slots_do_not_count_and_second_wind_works_last() {
    let mut b = board(vec![unit(1, 0, 4, 7), arbalester(), unit(3,0,8,7)], vec![]);
    b.actors[1].is_turn_done = 1;
    b.actors[2].flags &= !FL_ALIVE;
    b.actors[0].ap = 1;
    assert!(!b.may_defer(0));
    b.actors[0].perks |= PERK_SECOND_WIND;
    assert!(b.may_defer(0));
    b.tq_head = MAX_TQ - 2;
    b.tq_tail = MAX_TQ;
    b.turn_queue[MAX_TQ-2..].copy_from_slice(&[1,2]);
    wait_actor_turn(&mut b, 0);
    assert_eq!(b.actors[0].ap, 4);
    assert_eq!(&b.turn_queue[b.tq_head..b.tq_tail], &[1,2,0]);
    assert!(!b.may_defer(0));
}

#[test]
fn bush_omniscience_never_propagates_to_player() {
    let mut b = board(vec![unit(1, 0, 4, 7), arbalester()],
        vec![json!([4, 7, 0, 0, 0, 0, 1]), json!([4, 2, 0, 0, 0, 0, 1])]);
    // Live packets contain only visible foes. Simulate loss of contact in a later round.
    b.actors[1].flags2 &= !FL2_PUBLIC_VIS_ROUND;
    let seen = b.enemy_reply_state(1);
    assert!(PublicBoardView::from_state(&seen).is_actor_visible(0));
    assert!(!PublicBoardView::from_state(&b).is_actor_visible(1));
    assert!(!b.clone_public_belief(1, false).actors[1].alive());
}

#[test]
fn alias_proof_checks_actual_target_and_slot_and_never_merges_adaptive_moves() {
    let b = board(vec![unit(1,0,4,5),unit(2,1,4,6),unit(3,1,5,5)], vec![]);
    let p = probe_regime_base_action(&b,0,0).unwrap();
    assert_eq!(p.kind, ATTACK_PRIMARY_KIND);
    let mut options = [CandidateAction::default(),p,CandidateAction::new(1,b.actors[0].tile,-1,10)];
    options[1].dest_tile = b.actors[0].tile;
    assert_eq!(crate::policy::root_alias(&b,0,0,&options), Some(1));
    options[1].target_uid = 3 - p.target_uid;
    assert_eq!(crate::policy::root_alias(&b,0,0,&options), None);
    options[1] = p;
    options[1].slot_idx += 1;
    assert_eq!(crate::policy::root_alias(&b,0,0,&options), None);
    options[1] = CandidateAction::new(MOVE_ENGAGE_KIND,b.actors[0].tile+1,-1,90);
    assert_eq!(crate::policy::root_alias(&b,0,0,&options), None);
}

#[test]
fn pinned_archer_compares_an_exact_free_sidearm_swap_with_wait() {
    let mut bow = arbalester();
    bow["side"] = json!(0);
    bow["hasQH"] = json!(true);
    bow["skSlots"] = json!([["actives.quick_shot",4,12,2,7,5,5,100,0,20,163]]);
    bow["bagSlots"] = json!([[6,4,10,1,1,0,30,40,75,20,0,0,16,3,[0,0,[0]],170388378,{}]]);
    let mut raw = json!({"w":18,"h":18,"rootId":2,"round":1,"tq":[2,3],
                         "actors":[bow,unit(3,1,5,2)],"tiles":[]});
    let (mut b,uid,maps) = parse_live_public_json_with_skill_maps(&raw.to_string(),63).unwrap();
    let is_backup = |c: &CandidateAction| c.kind == QH_SWAP_KIND && c.dest_tile == QH_SUB_SIDEARM;
    let cands = generate_candidates_rs(&b,uid,32);
    let swap = cands.iter().find(|c| is_backup(c)).expect("missing backup");
    assert!(cands.iter().any(|c| c.kind == 1));
    assert_eq!(maps[uid].resolve_selected_skill_id(&b.actors[uid],swap),"bag:melee/170388378");
    let ap = b.actors[uid].ap;
    assert_eq!(execute_candidate_rs(&mut b,uid,swap,REGIME_NO_FALLBACK),1);
    let a = &b.actors[uid];
    assert_eq!((a.ap,a.quick_hands_spent,a.is_ranged(),a.dmg_min),(ap,1,false,30));
    assert!(!execute_qh_swap(&mut b,uid,QH_SUB_SIDEARM));
    assert!(generate_candidates_rs(&b,uid,32).iter().any(|c| c.kind == ATTACK_PRIMARY_KIND));
    for (col,value) in [(15,-1),(11,1),(11,2),(11,16),(11,32)] {
        let saved = raw["actors"][0]["bagSlots"][0][col].clone();
        raw["actors"][0]["bagSlots"][0][col] = json!(value);
        let (b,uid) = parse_live_public_json(&raw.to_string(),63).unwrap();
        assert!(!generate_candidates_rs(&b,uid,32).iter().any(is_backup));
        raw["actors"][0]["bagSlots"][0][col] = saved;
    }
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
fn enemy_sees_bush_before_scouting_and_after_round_change() {
    let mut b = board(
        vec![unit(1, 0, 4, 7), arbalester(), unit(3, 1, 4, 8)],
        vec![json!([4, 7, 0, 0, 0, 0, 1])],
    );
    let from = b.actors[1].tile;
    let to = b.actors[0].tile;
    assert!(b.tracks_foe(1, 0));
    assert!(can_aim(&b, 1, from, to));
    assert!(b.tracks_foe(2, 0));
    let observer = b.enemy_reply_state(1);
    assert!(PublicBoardView::from_state(&observer).is_actor_visible(0));
    assert!(observer.clone_public_belief(7, false).actors[0].alive());
    let scout = b.enemy_reply_state(2);
    assert!(PublicBoardView::from_state(&scout).is_actor_visible(0));
    assert!(b.can_pinpoint(1, from, 0));
    b.actors[0].enemy_contact = EnemyContact::Tracked;
    assert!(b.tracks_foe(1, 0));
    assert!(can_aim(&b, 1, from, to));
    b.observe_adjacent(2);
    assert_eq!(b.actors[0].enemy_contact, EnemyContact::Revealed);
    assert!(can_aim(&b, 1, from, to));
    assert_eq!(b.actors[0].flags2 & FL2_PUBLIC_VIS_ROUND, 0);
    start_new_round(&mut b);
    assert_eq!(b.actors[0].enemy_contact, EnemyContact::Tracked);
    assert!(can_aim(&b, 1, from, to));
}

#[test]
fn enemy_can_target_bush_before_and_after_movement() {
    let mut b = board(
        vec![unit(1, 0, 4, 7), arbalester()],
        vec![json!([4, 7, 0, 0, 0, 0, 1])],
    );
    let reply = b.enemy_reply_state(1);
    assert!(PublicBoardView::from_state(&reply).is_actor_visible(0));
    assert!(generate_enemy_min_cands_rs(&b, 1, 12)
        .iter()
        .any(|c| c.target_uid == 0));
    assert!(crate::enemy_bc::generate_enemy_bc_cands_v6(&b, 1).1 > 0);
    let start = b.actors[0].tile;
    assert!(move_actor(&mut b, 0, start - 1, 2, 4, 1));
    assert!(move_actor(&mut b, 0, start, 2, 4, 1));
    assert!(b.tracks_foe(1, 0));
    let reply = b.enemy_reply_state(1);
    assert!(PublicBoardView::from_state(&reply).is_actor_visible(0));
    assert!(can_aim(&reply, 1, reply.actors[1].tile, start));
    let (options, n) = crate::enemy_bc::generate_enemy_bc_cands_v6(&b, 1);
    assert!(
        n > 0
            && options[..n]
                .iter()
                .any(|c| c.act_type == crate::enemy_bc::EACT_ATTACK_RANGED)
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

fn channel_board() -> FlatBattleState {
    let mut a = unit(1, 0, 4, 3);
    let mut t = unit(2, 1, 4, 4);
    a["el"] = json!({});
    t["el"] = json!({"holy":1});
    board(vec![a, t], vec![])
}

fn apply_school(b: &mut FlatBattleState, col: usize, n: f32) -> i16 {
    let seq = elements::begin_action(b);
    elements::direct(b, 0, 1, col, n, seq)
}

#[test]
fn metal_body_releases_lightning_penalty_only_after_the_breaking_hit() {
    let mut t = unit(2, 1, 4, 4);
    t["bArm"] = json!(2);
    t["hArm"] = json!(80);
    t["el"] = json!({"raw":[0,0,0,10,-15,0,0,15],"bodyMetal":true});
    let mut b = board(vec![unit(1, 0, 4, 3), t.clone()], vec![]);
    b.expected_afterstate_mode = true;
    assert_eq!(apply_school(&mut b, THUNDER, 20.0), 21);
    assert_eq!(b.actors[1].body_arm, 0);
    assert_eq!(apply_school(&mut b, THUNDER, 20.0), 20);
    let e = &mut b.actors[1].elem;
    assert_eq!(e.resist_at(ICE, 0, 0, false, false), 10);
    assert_eq!(e.resist_at(NECRO, 0, 0, false, false), 15);
    e.raw[THUNDER] = -60;
    assert_eq!(e.resist_at(THUNDER, 0, 0, false, false), -45);
    assert_eq!(e.resist_at(THUNDER, 0, 0, false, true), -50);

    // Old boards and metal barding alone must not erase a native weakness.
    t["el"] = json!({"raw":[0,0,0,10,-15,0,0,15],"metal":true});
    t["bArm"] = json!(0);
    let mut old = board(vec![unit(1, 0, 4, 3), t], vec![]);
    assert_eq!(apply_school(&mut old, THUNDER, 20.0), 23);
}

#[test]
fn channel_gate_after_armor_immunity_resistance_and_shared_action() {
    let mut b = channel_board();
    b.actors[1].body_arm = 90;
    b.actors[1].elem.raw[FIRE] = 50;
    let seq = elements::begin_action(&mut b);
    for _ in 0..2 {
        elements::direct(&mut b, 0, 1, FIRE, 6.0, seq);
    }
    assert_eq!(b.actors[1].elem.count(FIRE), 0);
    for _ in 0..2 {
        elements::direct(&mut b, 0, 1, FIRE, 8.0, seq);
    }
    assert_eq!(b.actors[1].elem.count(FIRE), 1);
    elements::direct(&mut b, 0, 1, THUNDER, 4.0, seq);
    assert_eq!(b.actors[1].elem.count(THUNDER), 1);
    b.actors[1].elem.immune = 1 << ICE;
    let hp = b.actors[1].hp;
    assert_eq!(apply_school(&mut b, ICE, 300.0), 0);
    assert_eq!((b.actors[1].hp, b.actors[1].elem.count(ICE)), (hp, 0));
    b.actors[1].elem.guarded = true;
    assert_eq!(apply_school(&mut b, THUNDER, 20.0), 0);
    assert!(!b.actors[1].elem.guarded);
    assert_eq!(b.actors[1].elem.count(THUNDER), 1);
}

#[test]
fn healing_precedence_and_independent_lifetimes_include_wait_only_once() {
    let mut b = channel_board();
    b.actors[1].hp = 60;
    b.expected_afterstate_mode = true;
    apply_school(&mut b, FIRE, 5.0);
    let t = &mut b.actors[1];
    t.heal_hp_uc_aware(20);
    assert_eq!(t.hp, 68);
    apply_school(&mut b, HOLY, 5.0);
    b.actors[1].heal_hp_uc_aware(20);
    assert_eq!(b.actors[1].hp, 73);
    wait_actor_turn(&mut b, 1);
    assert_eq!(b.actors[1].hp, 63);
    elements::tick(&mut b, 1);
    assert_eq!(b.actors[1].hp, 63);
    apply_school(&mut b, HOLY, 5.0);
    b.actors[1].heal_hp_uc_aware(20);
    assert_eq!(b.actors[1].hp, 58);
    elements::next_round(&mut b.actors[1]);
    elements::tick(&mut b, 1);
    assert_eq!(b.actors[1].elem.count(HOLY), 1);
    assert_eq!(b.actors[1].elem.count(FIRE), 0);
    assert_eq!(b.actors[1].elem.layers[HOLY - 2], 1);
    b.actors[1].hp = 0;
    b.actors[1].heal_hp_uc_aware(50);
    assert_eq!(b.actors[1].hp, 0);
}

#[test]
fn frost_penalty_begins_at_two_freeze_next_round_and_boss_lock() {
    let mut b = channel_board();
    let init = b.actors[1].stat_initiative();
    let cost = b.actors[1].step_ap_fat(0, 0).0;
    let ap = b.actors[1].dynamic_ap_max();
    apply_school(&mut b, ICE, 4.0);
    assert_eq!(b.actors[1].step_ap_fat(0, 0).0, cost);
    assert_eq!(b.actors[1].stat_initiative(), init - 8.0);
    apply_school(&mut b, ICE, 4.0);
    assert_eq!(b.actors[1].step_ap_fat(0, 0).0, cost + 1);
    assert_eq!(b.actors[1].stat_initiative(), init - 16.0);
    apply_school(&mut b, ICE, 4.0);
    assert_eq!(b.actors[1].stat_initiative(), init);
    assert_eq!(b.actors[1].dynamic_ap_max(), ap);
    elements::next_round(&mut b.actors[1]);
    assert_eq!(b.actors[1].dynamic_ap_max(), ap - 2);
    elements::next_round(&mut b.actors[1]);
    assert_eq!(b.actors[1].dynamic_ap_max(), ap);
    b.actors[1].elem.boss = true;
    b.actors[0].elem.mastery = true;
    for _ in 0..2 {
        apply_school(&mut b, ICE, 4.0);
    }
    elements::next_round(&mut b.actors[1]);
    assert_eq!(b.actors[1].dynamic_ap_max(), ap - 1);
    for _ in 0..2 {
        apply_school(&mut b, ICE, 4.0);
    }
    assert_eq!(b.actors[1].elem.pending_freeze, 0);
    elements::next_round(&mut b.actors[1]);
    assert_eq!(b.actors[1].dynamic_ap_max(), ap);
}

#[test]
fn acid_weakens_armor_and_rock_while_shock_and_blight_expire() {
    let mut b = channel_board();
    let t = &mut b.actors[1];
    t.elem.rock = true;
    t.elem.raw[0] = 25;
    t.head_arm = 80;
    t.body_arm = 120;
    let stats = (t.raw_msk(), t.raw_rsk(), t.brav, t.dmg_tot_mult);
    for _ in 0..2 {
        apply_school(&mut b, ACID, 10.0);
    }
    assert_eq!(b.actors[1].elem.physical(0, 0), 4);
    apply_school(&mut b, THUNDER, 5.0);
    apply_school(&mut b, NECRO, 5.0);
    assert_eq!(b.actors[1].raw_msk(), stats.0 - 4.0);
    assert_eq!(b.actors[1].raw_rsk(), stats.1 - 4.0);
    assert_eq!(b.actors[1].brav, stats.2 - 5);
    assert!((b.actors[1].dmg_tot_mult - stats.3 * 0.96).abs() < 1e-5);
    let old = b.actors[1].body_arm;
    on_non_free_skill_executed(&mut b, 1, 4, true, false, false, false, false);
    assert_eq!(b.actors[1].fat, 2);
    elements::tick(&mut b, 1);
    assert_eq!((b.actors[1].head_arm, b.actors[1].body_arm), (70, old - 10));
    elements::next_round(&mut b.actors[1]);
    elements::tick(&mut b, 1);
    let t = &b.actors[1];
    assert_eq!(t.elem.physical(0, 0), 25);
    assert_eq!((t.raw_msk(), t.raw_rsk(), t.brav, t.dmg_tot_mult), stats);
}

#[test]
fn mastery_bursts_once_per_target_and_restores_four_fatigue_per_action() {
    let mut b = channel_board();
    b.expected_afterstate_mode = true;
    b.actors[0].elem.mastery = true;
    b.actors[0].fat = 35;
    apply_school(&mut b, FIRE, 5.0);
    apply_school(&mut b, ACID, 5.0);
    let seq = elements::begin_action(&mut b);
    elements::direct(&mut b, 0, 1, FIRE, 5.0, seq);
    elements::direct(&mut b, 0, 1, ACID, 5.0, seq);
    assert_eq!(b.actors[1].elem.count(FIRE), 0);
    assert_eq!(b.actors[1].elem.count(ACID), 2);
    assert_eq!(b.actors[0].fat, 31);
    assert_eq!(b.actors[0].hp, 112);
    assert_eq!(b.actors[0].elem.count(FIRE), 0);
    apply_school(&mut b, ACID, 5.0);
    assert_ne!(b.actors[1].effects & EFF_DENTED_ARMOR, 0);
    elements::next_round(&mut b.actors[1]);
    elements::next_round(&mut b.actors[1]);
    assert_eq!(b.actors[1].effects & EFF_DENTED_ARMOR, 0);
}

fn fixed_sword() -> AttackProfile {
    AttackProfile {
        min_r: 1,
        max_r: 1,
        dir_mult: 0.25,
        arm_mult: 1.0,
        dmg_mult: 1.0,
        no_hitchance: true,
        ap_cost: 4,
        dmg_meta: SDMG_KNOWN | SDMG_CUTTING | SDMG_IS_WEAPON,
        ..Default::default()
    }
}

#[test]
fn mixed_hit_has_one_final_soul_link_transfer_and_ghost_ward_passes_fire() {
    let mut a = unit(1, 0, 4, 3);
    a["el"] = json!({"weapon":[0,0,[1,2,10,10,0]]});
    let mut t = unit(2, 1, 4, 4);
    t["el"] = json!({"link":1,"raw":[25,0,0,0,0,0,0,0]});
    let mut b = board(vec![a, t, unit(3, 1, 4, 5)], vec![]);
    b.actors[0].head_chance = 0;
    b.actors[0].pri_is_wep = 1;
    let p = fixed_sword();
    let before_rng = b.rng.state;
    let expected = expected_damage_against(&b, 0, 1, &p);
    assert!((expected.0 - 24.0).abs() < 0.01, "{expected:?}");
    assert_eq!(before_rng, b.rng.state);
    let mut ward = b.fast_clone(63);
    assert!(execute_attack(&mut b, 0, 1, &p));
    assert_eq!((b.actors[1].hp, b.actors[2].hp), (96, 104));
    ward.actors[1].pale.ward = 2;
    assert!(execute_attack(&mut ward, 0, 1, &p));
    assert_eq!(
        (
            ward.actors[1].hp,
            ward.actors[2].hp,
            ward.actors[1].pale.ward
        ),
        (114, 116, 1)
    );
    assert_eq!(ward.actors[1].elem.count(FIRE), 1);
}

#[test]
fn conversion_ignores_ordinary_armor_and_elemental_oil_is_per_action() {
    let mut b = channel_board();
    b.actors[0].pri_is_wep = 1;
    b.actors[0].head_chance = 0;
    b.actors[0].elem.weapon = ChannelWeapon::from_row(&json!([0, 1, [1, 2, 8, 8, 0], [0]]));
    let mut spell = b.fast_clone(934);
    spell.actors[1].body_arm = 90;
    let mut p = fixed_sword();
    p.channel = ChannelRule::Thunder;
    assert!(execute_attack(&mut spell, 0, 1, &p));
    assert_eq!((spell.actors[1].hp, spell.actors[1].body_arm), (90, 80));
    assert_eq!(spell.actors[1].elem.count(THUNDER), 1);
    assert_eq!(spell.actors[0].elem.weapon.oil, 1);
    p.channel = ChannelRule::Physical;
    let first = expected_damage_against(&b, 0, 1, &p);
    assert_eq!(b.actors[0].elem.weapon.oil, 1);
    assert!((first.0 - 48.0).abs() < 0.01);
    assert!(execute_attack(&mut b, 0, 1, &p));
    assert_eq!((b.actors[1].hp, b.actors[0].elem.weapon.oil), (72, 0));
    let second = expected_damage_against(&b, 0, 1, &p);
    assert!((second.0 - 40.0).abs() < 0.01);
    assert!(execute_attack(&mut b, 0, 1, &p));
    assert_eq!((b.actors[1].hp, b.actors[1].elem.count(FIRE)), (32, 1));
}

#[test]
fn thunder_jumps_only_twice_and_necro_drains_actual_health() {
    let mut b = board(
        vec![
            unit(1, 0, 4, 3),
            unit(2, 1, 4, 4),
            unit(3, 1, 4, 5),
            unit(4, 1, 5, 4),
            unit(5, 1, 4, 6),
        ],
        vec![],
    );
    b.expected_afterstate_mode = true;
    for a in &mut b.actors[..5] {
        a.elem.cap = 50;
    }
    b.actors[0].hp = 40;
    for _ in 0..3 {
        apply_school(&mut b, THUNDER, 5.0);
    }
    assert_eq!(
        (
            b.actors[0].hp,
            b.actors[2].hp,
            b.actors[3].hp,
            b.actors[4].hp
        ),
        (40, 113, 113, 120)
    );
    assert!(b.actors[..5].iter().all(|t| t.elem.count(THUNDER) == 0));
    for _ in 0..3 {
        apply_school(&mut b, NECRO, 5.0);
    }
    assert_eq!(b.actors[0].hp, 44);
}

#[test]
fn two_stage_hammer_crack_does_not_amplify_the_triggering_hit() {
    let mut b = channel_board();
    b.actors[0].pri_is_wep = 1;
    b.actors[0].head_chance = 0;
    b.actors[0].elem.weapon.bits = W_HAMMER | W_SUNDER;
    b.actors[0].elem.hammer_mastery = true;
    b.actors[1].body_arm = 80;
    b.actors[1].elem.raw[0] = 50;
    let mut p = fixed_sword();
    p.dmg_meta = SDMG_KNOWN | SDMG_BLUNT | SDMG_IS_WEAPON;
    assert!(execute_attack(&mut b, 0, 1, &p));
    assert_eq!(
        (
            b.actors[1].hp,
            b.actors[1].body_arm,
            b.actors[1].elem.fracture
        ),
        (117, 40, 12)
    );
    assert!(execute_attack(&mut b, 0, 1, &p));
    assert_eq!((b.actors[1].hp, b.actors[1].body_arm), (110, 0));
}

#[test]
fn flask_clock_matches_live_armor_and_undead_hp_trace() {
    let mut acid = channel_board();
    acid.actors[1].body_arm = 150;
    acid.actors[1].head_arm = 105;
    elements::apply_vial(&mut acid, 0, 1, false);
    let mut holy = channel_board();
    holy.actors[1].hp = 800;
    holy.actors[1].hp_max = 800;
    holy.actors[1].body_arm = 150;
    holy.actors[1].head_arm = 105;
    holy.actors[1].elem.undead = true;
    holy.actors[1].elem.raw[HOLY] = -25;
    elements::apply_vial(&mut holy, 0, 1, true);
    for (index, (body, head, hp, armor)) in [
        (150, 105, 782, 142),
        (120, 84, 764, 134),
        (96, 67, 746, 126),
        (76, 53, 746, 126),
        (76, 53, 746, 126),
    ]
    .into_iter()
    .enumerate()
    {
        if index > 0 {
            elements::next_round(&mut holy.actors[1]);
            elements::next_round(&mut acid.actors[1]);
            for _ in 0..2 {
                elements::tick(&mut acid, 1);
                elements::tick(&mut holy, 1);
            }
        }
        assert_eq!(
            (
                acid.actors[1].body_arm,
                acid.actors[1].head_arm,
                acid.actors[1].hp
            ),
            (body, head, 120)
        );
        assert_eq!(
            (
                holy.actors[1].hp,
                holy.actors[1].body_arm,
                holy.actors[1].head_arm
            ),
            (hp, armor, 105)
        );
        assert_eq!(holy.actors[1].elem.count(HOLY), 0);
    }
}

#[test]
fn imminent_burst_counts_allied_splash_separately_from_immediate_kill_value() {
    let mut attacker = unit(1, 0, 4, 3);
    attacker["el"] = json!({"weapon":[0,0,[1,2,8,8,0]]});
    let mut defender = unit(2, 1, 4, 4);
    defender["el"] = json!({"layers":[10,0,0,0,0,0]});
    let mut compared = Vec::new();
    for ally in [false, true] {
        let mut actors = vec![attacker.clone(), defender.clone()];
        if ally {
            actors.push(unit(3, 0, 4, 5));
        }
        let mut b = board(actors, vec![]);
        b.actors[0].pri_is_wep = 1;
        b.actors[0].head_chance = 0;
        let rng = b.rng.state;
        let (hp, wear, value) = scored_damage(&b, 0, 1, &fixed_sword());
        assert_eq!((hp, wear), (48.0, 0.0));
        assert_eq!(b.actors[1].elem.count(FIRE), 2);
        assert_eq!(b.rng.state, rng);
        compared.push(value);
    }
    assert_eq!(compared, vec![9.0, 3.0]);
}

mod frontier;
mod decisions;
mod sequences;
mod approach;
mod launch;
mod support;
mod features;
mod taming;
mod weapon_change;
