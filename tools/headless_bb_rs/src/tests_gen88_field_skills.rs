use crate::{combat::*, policy::*, state::*};
use serde_json::{json, Value};

fn unit(id: i64, side: i64, x: i64, y: i64) -> Value {
    json!({"id":id,"side":side,"x":x,"y":y,"ap":9,"apMax":9,"hp":140,"hpMax":140,"fat":0,"fatMax":120,
      "msk":80,"rsk":75,"mdef":5,"rdef":7,"vis":5,"dMin":30,"dMax":40,"mor":3,"pAp":4,"pMaxR":1})
}
fn live(actors: Vec<Value>) -> String {
    json!({"w":16,"h":16,"round":2,"night":true,"rootId":1,"tq":[1,2,3,4],"cPool":3,"csRem":2,"actors":actors,"tiles":[]}).to_string()
}

#[test]
fn night_vision_is_an_enemy_response_and_removes_only_allied_night() {
    let mut s = unit(1, 1, 3, 5);
    s["skSlots"] = json!([
        ["actives.grant_night_vision", 3, 5, 1, 7, 0, 8],
        ["actives.slash", 4, 10, 1, 1, 0, 9]
    ]);
    let mut ally = unit(2, 1, 7, 5);
    ally["nightAffected"] = json!(true);
    ally["nightDefDelta"] = json!(3);
    let mut other = ally.clone();
    other["id"] = json!(3);
    other["x"] = json!(8);
    let mut foe = unit(4, 0, 7, 6);
    foe["nightAffected"] = json!(true);
    let (mut b, u) = parse_live_public_json(&live(vec![s, ally, other, foe]), 801).unwrap();
    assert!(b.actors[u].has_skill_slot(SSID_GRANT_NIGHT_VISION));
    assert!(b.actors[u].has_skill_slot(SSID_PRIMARY_MELEE));
    let find = |b: &FlatBattleState| {
        generate_enemy_min_cands_rs(b, u, 6)
            .into_iter()
            .find(|c| c.kind == GRANT_NIGHT_VISION_KIND)
    };
    let c = find(&b).expect("enemy support candidate");
    let mut fallback = b.clone();
    step_actor_regime(&mut fallback, u, REGIME_ENEMY_AGGRO);
    assert!(fallback.actors[u].night_vision_spent);
    assert_eq!(execute_candidate_rs(&mut b, u, &c, 0), 1);
    assert_eq!((b.actors[u].ap, b.actors[u].fat), (6, 5));
    for idx in [1, 2] {
        assert_eq!(b.actors[idx].effects & EFF_SPECIAL_NIGHT, 0);
        assert_eq!((b.actors[idx].vision, b.actors[idx].rdef), (7, 10));
    }
    assert_ne!(b.actors[3].effects & EFF_SPECIAL_NIGHT, 0);
    b.actors[1].effects |= EFF_SPECIAL_NIGHT;
    assert!(find(&b).is_none());
    on_actor_turn_start(&mut b, u);
    assert!(find(&b).is_some());
    drop(fallback);
    std::sync::Arc::get_mut(&mut b.map).unwrap().is_night = false;
    assert!(find(&b).is_none());
}

fn shot_scene() -> String {
    let mut shooter = unit(1, 0, 3, 5);
    shooter["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 9],
        [
            "actives.pale_corpse_shot",
            4,
            16,
            1,
            3,
            0,
            13,
            67,
            0,
            100,
            5
        ]
    ]);
    shooter["skTgtOk"] = json!({"actives.pale_corpse_shot":[2]});
    shooter["isChief"] = json!(true);
    shooter["canBgpRaise"] = json!(true);
    live(vec![shooter, unit(2, 1, 6, 5), unit(3, 1, 5, 7)])
}

#[test]
fn corpse_shot_exact_targets_cost_no_ammo_and_raise() {
    let (mut b, u, ids) = parse_live_public_json_with_skill_maps(&shot_scene(), 802).unwrap();
    let shots = |s: &FlatBattleState| {
        generate_candidates_rs(s, u, 32)
            .into_iter()
            .filter(|c| c.kind == PALE_CORPSE_SHOT_KIND)
            .collect::<Vec<_>>()
    };
    let list = shots(&b);
    assert_eq!(list.len(), 1);
    let c = list[0];
    assert_eq!(c.target_uid, 1);
    assert_eq!(
        ids[u].resolve_selected_skill_id(&b.actors[u], &c),
        "actives.pale_corpse_shot"
    );
    let mut bad = c;
    bad.target_uid = 2;
    assert_eq!(execute_candidate_rs(&mut b, u, &bad, 0), 0);
    b.actors[u].ammo = 4;
    b.actors[u].flags |= FL_IS_XBOW | FL_IS_LOADED;
    let tile = b.actors[1].tile;
    for expected in [false, true] {
        let mut sim = b.clone();
        sim.expected_afterstate_mode = expected;
        assert_eq!(execute_candidate_rs(&mut sim, u, &c, 0), 1);
        assert_eq!(
            (
                sim.corpse_pool,
                sim.cshot_rem,
                sim.actors[u].ap,
                sim.actors[u].fat
            ),
            (2, 1, 5, 16)
        );
        assert_eq!(sim.actors[u].ammo, 4);
        assert_ne!(sim.actors[u].flags & FL_IS_LOADED, 0);
        assert_ne!(sim.corpse_tile[tile as usize] & CORPSE_PALE_SHOT, 0);
        // Raise becomes legal only after the living occupant leaves the landing tile.
        let raise = |s: &FlatBattleState| {
            generate_candidates_unpruned_rs(s, u)
                .into_iter()
                .find(|c| c.kind == 25 && c.dest_tile == tile)
        };
        assert!(raise(&sim).is_none());
        let dest = sim.map.neighbors[tile as usize][0];
        sim.occ_actor[tile as usize] = -1;
        sim.occ_actor[dest as usize] = 1;
        sim.actors[1].tile = dest;
        sim.actors[u].skills |= SK_BGP_RAISE;
        sim.actors[u].flags |= FL_CHIEF;
        sim.actors[u].raise_ap = 4;
        sim.actors[u].raise_range = 6;
        let r = raise(&sim).expect("explicit raise after shot");
        let n = sim.n_actors;
        assert_eq!(execute_candidate_rs(&mut sim, u, &r, 0), 1);
        assert_eq!(sim.n_actors, n + 1);
    }
}

#[test]
fn corpse_shot_budget_and_root_restrictions() {
    let (b, u) = parse_live_public_json(&shot_scene(), 803).unwrap();
    for i in 0..5 {
        let mut s = b.clone();
        match i {
            0 => s.corpse_pool = 0,
            1 => s.cshot_rem = 0,
            2 => s.actors[u].ap = 3,
            3 => s.actors[u].fat = 110,
            _ => s.actors[u].skill_slots[1].flags &= !SSLOT_FL_USABLE,
        }
        assert!(
            !generate_candidates_unpruned_rs(&s, u)
                .iter()
                .any(|c| c.kind == PALE_CORPSE_SHOT_KIND),
            "case {i}"
        );
    }
}

#[test]
fn queued_shots_do_not_overwrite_an_existing_corpse() {
    let (mut b, u) = parse_live_public_json(&shot_scene(), 804).unwrap();
    let t = b.actors[1].tile as usize;
    b.corpse_tile[t] = CORPSE_PRESENT;
    b.corpse_max_hp[t] = 175;
    let c = generate_candidates_rs(&b, u, 32)
        .into_iter()
        .find(|c| c.kind == PALE_CORPSE_SHOT_KIND)
        .unwrap();
    assert_eq!(execute_candidate_rs(&mut b, u, &c, 0), 1);
    assert_eq!(b.corpse_max_hp[t], 175);
    assert_eq!(b.queued_shots, vec![(t as i16, 1)]);
    b.consume_corpse(t);
    assert_eq!(b.corpse_tile[t], CORPSE_PRESENT | CORPSE_PALE_SHOT);
    b.consume_corpse(t);
    assert_eq!(b.corpse_tile[t], 0);
}

#[test]
fn step_attack_respects_executor_terrain_guard_and_keeps_lethal_exception() {
    let mut a = unit(1, 0, 4, 5);
    a["stepFloor"] = json!(0);
    a["skSlots"] = json!([["actives.bash", 4, 12, 1, 1, 0, 9, 100, 0, 100, 133]]);
    let (mut b, u) = parse_live_public_json(&live(vec![a, unit(2, 1, 6, 5)]), 805).unwrap();
    let step = |s: &FlatBattleState| {
        generate_candidates_unpruned_rs(s, u)
            .iter()
            .any(|c| c.kind == STEP_AND_ATTACK_KIND)
    };
    assert!(!step(&b));
    b.actors[1].hp = 20;
    assert!(step(&b));
}

#[test]
fn step_attack_keeps_live_high_ground_guard_after_using_a_skill() {
    let mut a = unit(1, 0, 4, 5);
    a["stepFloor"] = json!(0);
    a["skSlots"] = json!([["actives.bash", 4, 12, 1, 1, 0, 9, 100, 0, 100, 133]]);
    let (mut b, u) = parse_live_public_json(&live(vec![a, unit(2, 1, 6, 5)]), 807).unwrap();
    let has_step = |s: &FlatBattleState| {
        generate_candidates_unpruned_rs(s, u).iter().any(|c| {
            c.kind == STEP_AND_ATTACK_KIND
                && c.target_uid == 1
                && s.map.pos_x[c.dest_tile as usize] == 5
                && s.map.pos_y[c.dest_tile as usize] == 5
        })
    };
    assert!(!has_step(&b));
    b.actors[u].used_skill = 1;
    assert!(
        !has_step(&b),
        "using a skill must not release the terrain guard"
    );

    // The same landing is reachable when the executor does not require a hold.
    b.actors[u].live_step_floor = i8::MIN;
    assert!(has_step(&b));
}

#[test]
fn step_attack_blocks_unpinned_melee_three_tiles_from_landing() {
    let mut a = unit(1, 0, 4, 5);
    a["isRng"] = json!(true);
    a["isBow"] = json!(true);
    a["ammo"] = json!(8);
    a["pMaxR"] = json!(3);
    a["skSlots"] = json!([["actives.quick_shot", 4, 11, 1, 3, 0, 13, 100, 0, 100, 137]]);
    let (b, u) = parse_live_public_json(&live(vec![a, unit(2, 1, 8, 5)]), 806).unwrap();
    assert!(!generate_candidates_unpruned_rs(&b, u)
        .iter()
        .any(|c| c.kind == STEP_AND_ATTACK_KIND
            && b.map.tile_dist(c.dest_tile, b.actors[1].tile) <= 3));
}

#[test]
fn step_attack_denies_active_stances_on_fire_without_blocking_escape() {
    let mut a = unit(1, 0, 4, 5);
    a["ap"] = json!(7);
    a["apMax"] = json!(11);
    a["skSlots"] = json!([["actives.bash", 4, 12, 1, 1, 0, 9, 100, 0, 100, 133]]);
    let (mut b, u) = parse_live_public_json(&live(vec![a, unit(2, 1, 6, 5)]), 808).unwrap();
    let origin = b.actors[u].tile;
    let has_step = |s: &FlatBattleState| {
        generate_candidates_unpruned_rs(s, u).iter().any(|c| {
            c.kind == STEP_AND_ATTACK_KIND
                && c.target_uid == 1
                && s.map.pos_x[c.dest_tile as usize] == 5
                && s.map.pos_y[c.dest_tile as usize] == 5
        })
    };

    b.fire_tile_turns[origin as usize] = 2;
    assert!(has_step(&b), "fire alone must not block the atomic action");
    for stance in [EFF_SHIELDWALL, EFF_SPEARWALL, EFF_RIPOSTE] {
        b.actors[u].effects |= stance;
        assert!(!has_step(&b), "stance {stance} blocks the atomic action");
        assert!(
            generate_candidates_unpruned_rs(&b, u).iter().any(|c| {
                c.kind == MOVE_RETREAT_KIND
                    && c.dest_tile >= 0
                    && c.dest_tile != origin
                    && b.fire_tile_turns[c.dest_tile as usize] == 0
            }),
            "stance {stance} must still allow moving out of fire"
        );
        b.actors[u].effects &= !stance;
    }
}
