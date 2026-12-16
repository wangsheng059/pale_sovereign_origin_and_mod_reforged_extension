//! Round 12. Exercise parsed live quotes and branch-local state transitions.
use crate::{combat::*, policy::*, state::*};
use serde_json::{json, Value};

fn mummy() -> Value {
    json!({"id":100,"side":0,"fac":1,"x":5,"y":6,"ap":9,"apMax":9,"fat":20,"fatMax":100,
        "hp":80,"hpMax":100,"ucDL":true,"ucForm":2,"ucSh":[200,200],"armWt":0,
        "skSlots":[["actives.uc_infect_corpse",9,10,1,1,0,8]]})
}

fn load(a: Value, extra: Value) -> FlatBattleState {
    let mut payload = json!({"rootId":100,"w":20,"h":20,"round":3,"tq":[100,200,300],"tiles":[],
        "corpses":[[6,6,100,50,0,0,0,25,25,25,25,0,0,0,1,0]],
        "actors":[a,{"id":200,"side":1,"fac":3,"x":7,"y":6,"hp":100,"hpMax":100,"ap":9,"apMax":9},
        {"id":300,"side":0,"fac":1,"x":6,"y":7,"hp":100,"hpMax":100,"ap":9,"apMax":9,"brav":50,"mor":3}]});
    for (key, val) in extra.as_object().unwrap() {
        payload[key] = val.clone();
    }
    parse_live_public_json(&payload.to_string(), 712).unwrap().0
}
fn has(b: &FlatBattleState, k: u8) -> bool {
    generate_candidates_unpruned_rs(b, 0)
        .iter()
        .any(|c| c.kind == k)
}
fn finish(b: &mut FlatBattleState, u: usize) {
    b.actors[u].is_turn_done = 1;
    b.actors[u].turn_started = 1;
    on_actor_turn_end(b, u);
}

#[test]
fn infection_is_unique_owned_delayed_and_branch_local() {
    let mut a = mummy();
    a["ucPks"] = json!(5);
    let mut b = load(a, json!({}));
    let cand = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == 100)
        .unwrap();
    assert_eq!(execute_candidate_rs(&mut b, 0, &cand, 0), 1);
    assert_eq!(b.uc_infections, vec![(126, 0)]);
    b.actors[0].ap = 9;
    assert!(!has(&b, 100));
    let old = b.fast_clone(9);
    on_actor_turn_start(&mut b, 2);
    assert!(b.miasma.is_empty());
    on_actor_turn_start(&mut b, 0);
    assert_eq!(b.miasma.len(), 7);
    assert!(b
        .miasma
        .iter()
        .all(|&(_, ttl, exempt)| ttl == 3 && exempt == 1));
    assert!(b.uc_infections.is_empty());
    assert!(old.miasma.is_empty() && old.uc_infections.len() == 1);
    b.expected_afterstate_mode = true;
    finish(&mut b, 1);
    finish(&mut b, 2);
    assert!(b.actors[1].hp < 100);
    assert_eq!(b.actors[2].hp, 100);
    let mut restored = load(
        mummy(),
        json!({"infectedTiles":[[6,6,100]],"miasmaTiles":[[6,6,4,3]]}),
    );
    assert!(!has(&restored, 100));
    on_actor_turn_start(&mut restored, 0);
    assert!(restored.miasma.contains(&(126, 4, 3)));
    start_new_round(&mut restored);
    assert!(restored.miasma.contains(&(126, 3, 3)));
}

#[test]
fn mummy_hit_chance_boundaries_and_duration() {
    let mut a = mummy();
    a["ucSoul"] = json!(3);
    let mut b = load(a, json!({}));
    for roll in [10, 11, 20, 21] {
        let seed = (1..5000u64)
            .find(|&s| b.fast_clone(s).rng.randint(1, 100) == roll)
            .unwrap();
        for (perk, chance) in [(1, 10), (33, 20)] {
            b.actors[0].uc_perks = perk;
            let mut t = b.fast_clone(seed);
            crate::combat::uc_cloud::on_hit(&mut t, 0, 0);
            assert!(t.miasma.is_empty());
            crate::combat::uc_cloud::on_hit(&mut t, 0, 1);
            assert_eq!(!t.miasma.is_empty(), roll <= chance);
            assert!(t.miasma.iter().all(|&(_, ttl, _)| ttl == 4));
        }
    }
}

#[test]
fn shrouds_reprice_from_free_exit_and_resume_attack_state() {
    let mut a = mummy();
    a["ucFS"] = json!(true);
    a["ap"] = json!(7);
    a["apMax"] = json!(7);
    a["skSlots"] = json!([["actives.uc_funeral_shrouds", 0, 0, 0, 0, 0, 8]]);
    let mut b = load(a, json!({}));
    for remaining in [7, 4, 4] {
        let c = generate_candidates_unpruned_rs(&b, 0)
            .into_iter()
            .find(|c| c.kind == 99)
            .unwrap();
        assert_eq!(execute_candidate_rs(&mut b, 0, &c, 0), 1);
        assert_eq!(b.actors[0].ap, remaining);
    }
    b.actors[0].ap = 2;
    assert!(!has(&b, 99));
    b.actors[0].ap = 3;
    assert!(has(&b, 99));
    for (stance, attacked, want) in [
        (false, true, [200, 200]),
        (true, true, [216, 215]),
        (false, false, [232, 230]),
    ] {
        let mut a = mummy();
        a["ucFS"] = json!(stance);
        a["ucAtk"] = json!(attacked);
        let mut t = load(a, json!({}));
        finish(&mut t, 0);
        assert_eq!(t.actors[0].uc_mummy_shell, want);
    }
}

#[test]
fn dread_applies_once_and_changes_when_source_leaves() {
    let mut a = mummy();
    a["ucPks"] = json!(64);
    let mut b = load(a, json!({}));
    assert!(b.actors[2].uc_dread_baked);
    b.expected_afterstate_mode = true;
    assert_eq!(b.actor_effective_bravery(2), 50.);
    let morale = b.actors[2].morale;
    check_morale_dir(&mut b, 2, -1, 0);
    assert_eq!(b.actors[2].morale, morale);
    b.actors[0].uc_perks |= 4;
    assert_eq!(b.actor_effective_bravery(2), 60.);
    b.actors[0].uc_perks = 64;
    b.occ_actor[106] = -1;
    assert_eq!(b.actor_effective_bravery(2), 60.);
}

#[test]
fn free_raise_consumes_and_releases_the_owners_quota() {
    let mut a = mummy();
    a["ucForm"] = json!(1);
    a["ucMin"] = json!([1, 2]);
    a["skSlots"] = json!([["actives.uc_raise_dead", 6, 0, 1, 1, 0, 8]]);
    let mut b = load(a.clone(), json!({}));
    let c = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == 102)
        .unwrap();
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, 0), 1);
    assert_eq!(b.actors[0].uc_minion_cnt, 2);
    assert_eq!(b.actors[3].uc_owner, 0);
    b.actors[3].hp = 0;
    on_actor_killed(&mut b, None, 3, false);
    assert_eq!(b.actors[0].uc_minion_cnt, 1);
    for cap in [[0, 0], [2, 2]] {
        a["ucMin"] = json!(cap);
        let mut t = load(a.clone(), json!({}));
        assert!(!has(&t, 102));
        execute_candidate_rs(&mut t, 0, &c, 0);
        assert_eq!(t.n_actors, 3);
        assert_ne!(t.corpse_tile[126] & CORPSE_PRESENT, 0);
    }
}
