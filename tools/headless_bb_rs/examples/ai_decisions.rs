//! Offline native-decision replay. Never feed the label to the policy.
//! Exact skill matches, target matches and endpoint matches are reported
//! separately. Unknown actions stay in the denominator.
#![recursion_limit = "256"]
use headless_bb_rs::{hex::*, policy::*, state::*};
use serde_json::{json, Value};
use std::collections::BTreeSet;

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(|| {
            for path in std::env::args().skip(1) {
                let doc: Value = serde_json::from_slice(&std::fs::read(&path).unwrap()).unwrap();
                for sample in doc["frames"].as_array().unwrap() {
                    let o = &sample["observed"];
                    eprintln!(
                        "{} {} {} {} {}",
                        path, o["turn"], o["n"], o["cls"], o["skill"]
                    );
                    println!("{}", evaluate(sample));
                }
            }
        })
        .unwrap()
        .join()
        .unwrap();
}
fn number(v: &Value) -> i64 {
    v.as_str()
        .and_then(|s| s.parse().ok())
        .or_else(|| v.as_i64())
        .unwrap_or(-1)
}
fn same_result(a: &FlatBattleState, b: &FlatBattleState) -> bool {
    if a.n_actors != b.n_actors
        || a.p_kills != b.p_kills
        || a.e_kills != b.e_kills
        || a.skill_exec_seq != b.skill_exec_seq
        || a.rng.state != b.rng.state
    {
        return false;
    }
    a.actors[..a.n_actors]
        .iter()
        .zip(&b.actors[..b.n_actors])
        .all(|(x, y)| {
            (
                x.hp, x.body_arm, x.head_arm, x.ap, x.fat, x.tile, x.morale, x.flags, x.effects,
                x.effects2, x.ammo, x.sh_cond,
            ) == (
                y.hp, y.body_arm, y.head_arm, y.ap, y.fat, y.tile, y.morale, y.flags, y.effects,
                y.effects2, y.ammo, y.sh_cond,
            ) && (
                x.mount.fat,
                x.mount.dur,
                x.mount.saddle,
                x.mount.riding,
                x.front.locked,
                x.front.duration,
                x.elem.layers,
            ) == (
                y.mount.fat,
                y.mount.dur,
                y.mount.saddle,
                y.mount.riding,
                y.front.locked,
                y.front.duration,
                y.elem.layers,
            )
        })
}
fn evaluate(sample: &Value) -> Value {
    let row = &sample["observed"];
    let snapshot = &sample["state"];
    let actors = snapshot["actors"].as_array().unwrap();
    let index = |id| actors.iter().position(|v| v["id"] == id);
    let uid = index(number(&row["actor"])).unwrap();
    let requested = index(number(&row["target"]));
    let seed = 63017;
    let (mut b, _, maps) = parse_live_public_value_with_skill_maps(snapshot, seed).unwrap();
    b.active_uid = uid as i16;
    let a = &b.actors[uid];
    assert_eq!(a.ap as i64, number(&row["before"]));
    assert_eq!(
        i64::from(b.map.pos_x[a.tile as usize]),
        number(&row["fromX"])
    );
    assert_eq!(
        i64::from(b.map.pos_y[a.tile as usize]),
        number(&row["fromY"])
    );
    let place = |x: i64, y: i64| {
        if x >= 0 && y >= 0 && x < b.map.width as i64 && y < b.map.height as i64 {
            (x * b.map.height as i64 + y) as i16
        } else {
            -1
        }
    };
    let goal = place(number(&row["toX"]), number(&row["toY"]));
    let expected = row["skill"].as_str().unwrap();
    let walk = expected == "move";
    let cand_name = |c: &CandidateAction| maps[uid].resolve_selected_skill_id(a, c);
    let wide = generate_candidates_unpruned_rs(&b, uid);
    let normal = generate_candidates_rs(&b, uid, 32);
    let enemy = generate_enemy_min_cands_rs(&b, uid, 12);
    let contains = |cs: &[CandidateAction]| {
        cs.iter().any(|c| {
            if walk {
                c.dest_tile == goal && c.kind != 0
            } else {
                !matches!(c.kind, 0 | STEP_AND_ATTACK_KIND) && cand_name(c) == expected
            }
        })
    };
    let probe = probe_regime_base_action(
        &b.fast_clone(seed ^ 0xA5A5_1234_5678_9ABC),
        uid,
        REGIME_DEFAULT,
    );
    let mut end = b.fast_clone(seed);
    #[cfg(feature = "decision-trace")]
    let (code, receipt) = observation::trace_step(&mut end, uid, REGIME_DEFAULT);
    #[cfg(not(feature = "decision-trace"))]
    let code = step_actor_regime(&mut end, uid, REGIME_DEFAULT);
    let post = &end.actors[uid];
    let walked = code != 2
        && post.tile >= 0 && post.tile != a.tile
        && post.used_skill == a.used_skill
        && b.skill_exec_seq == end.skill_exec_seq;
    let moved = post.tile != a.tile && post.tile >= 0;
    let mut alternatives = BTreeSet::new();
    let mut matched = BTreeSet::new();
    let mut target_candidates = BTreeSet::new();
    let mut attempted = false;
    let mut bound = false;
    let mut paid_target = false;
    for candidate in &wide {
        if matches!(candidate.kind, 0 | STEP_AND_ATTACK_KIND) {
            continue;
        }
        let name = cand_name(candidate);
        if name.is_empty() {
            continue;
        }
        alternatives.insert(name.clone());
        let binds = !walk
            && name == expected
            && (goal < 0
                || requested == Some(uid)
                || (requested.is_some() && requested == usize::try_from(candidate.target_uid).ok())
                || candidate.dest_tile == goal);
        bound |= binds;
        if !walk && name == expected || !walked && code == 1 {
            let mut branch = b.fast_clone(seed);
            let ret = execute_candidate_rs(&mut branch, uid, candidate, REGIME_NO_FALLBACK);
            // Recover is a successful paid action that returns the end-turn code.
            let recovered = ret == 0 && name == "actives.recover" && branch.actors[uid].used_skill != 0
                && branch.actors[uid].is_turn_done != 0 && branch.actors[uid].ap < a.ap;
            if ret == 1 || recovered {
                let after = &branch.actors[uid];
                let changed = after.ap < a.ap
                    || after.ammo < a.ammo
                    || branch.skill_exec_seq != b.skill_exec_seq
                    || after.fat > a.fat
                    || after.tile != a.tile;
                if changed && name == expected {
                    attempted = true;
                    paid_target |= binds;
                }
                if code == 1 && changed && same_result(&branch, &end) {
                    matched.insert(name.clone());
                    target_candidates.insert(candidate.target_uid);
                }
            }
        }
    }
    let mut predicted = String::new();
    let mut target = -1;
    let mut via = "unidentified";
    let mut aim = -1;
    if code == 2 {
        predicted = "wait".into();
        via = "wait";
    } else if code == 0 && !walked {
        predicted = "end".into();
        via = "end";
    } else if let Some(c) = probe.filter(|c| c.kind == FRONTIER_KIND) {
        predicted = cand_name(&c);
        target = c.target_uid;
        via = "explicit";
    } else if walked {
        predicted = "move".into();
        via = "walk";
    } else if matched.len() == 1 {
        predicted = matched.first().unwrap().clone();
        via = "same_state";
        if target_candidates.len() == 1 {
            target = *target_candidates.first().unwrap();
        }
    } else if let Some(c) = probe {
        let sid = cand_name(&c);
        if !sid.is_empty() {
            predicted = sid;
            target = c.target_uid;
            via = "probe";
        }
    }
    #[cfg(feature = "decision-trace")]
    if let Some(trace) = receipt {
        let id = trace
            .slot
            .and_then(|i| maps[uid].slot_sids.get(i))
            .map_or(trace.sid, |s| s.as_str());
        if !id.is_empty() {
            predicted = id.into();
            target = trace.target;
            aim = trace.aim;
            via = "receipt";
        }
    }
    if code == 1 && predicted.is_empty() && !a.mount.charged && post.mount.charged {
        predicted = "actives.pale_mounted_charge".into();
        via = "charge";
    }
    if code == 1 && predicted.is_empty() && !a.is_airborne() && post.is_airborne() {
        predicted = "actives.pale_take_off".into();
        via = "takeoff";
    }
    if code == 1 && predicted.is_empty() && a.is_airborne() && !post.is_airborne() {
        predicted = "actives.pale_land".into();
        via = "land";
    }
    let target_known = requested.is_some() && requested != Some(uid);
    let dist = if walk && goal >= 0 && post.tile >= 0 {
        b.map.tile_dist(post.tile, goal)
    } else {
        -1
    };
    // Pathfinding quotes the gross AP required to enter. Record what the cloned
    // mover actually pays as well, including light-cavalry refunds and reactions.
    let (reachable, gross, eta, arrived) = if walk && goal >= 0 {
        let grid = compute_reachable(&b, uid, a.ap);
        let ap = grid.best_ap[goal as usize];
        if ap <= a.ap {
            let mut moved = b.fast_clone(seed);
            let ok = headless_bb_rs::combat::walk_along(&mut moved, uid, goal, &grid);
            (true, ap, a.ap - moved.actors[uid].ap, ok && moved.actors[uid].tile == goal)
        } else {
            (false, ap, -1, false)
        }
    } else {
        (false, -1, -1, false)
    };
    let can_vm = actors[uid]["skSlots"]
        .as_array()
        .into_iter()
        .flatten()
        .any(|s| s[0] == expected);
    if code == 0 && !walked && post.ap == 0 && post.is_turn_done != 0 && a.used_skill == 0
        && post.used_skill != 0 && post.fat == a.fat / 2 && a.fat > 0 && a.has_skill_slot(SSID_RECOVER) {
        predicted = "actives.recover".into();
        target = uid as i16;
        via = "recover";
    }
    if predicted.is_empty() && code==1 && post.sim_swapped_in_turn!=a.sim_swapped_in_turn {
        predicted="swap".into();
        via="weapon";
    }
    let chosen_visible = predicted == "swap" || predicted == "move"
        || predicted == "end"
        || predicted == "wait"
        || predicted.is_empty()
        || row["available"]
            .as_str()
            .unwrap_or("")
            .split(',')
            .any(|s| s == predicted);
    let out = (number(&row["before"]) - number(&row["after"])) as i32;
    let post_ap = i32::from(a.ap - post.ap);
    if aim < 0 && target >= 0 && (target as usize) < b.n_actors {
        aim = b.actors[target as usize].tile;
    }
    let aim_ok = if target_known {
        target == requested.unwrap() as i16 || aim == goal
    } else {
        goal < 0 || goal == a.tile || aim == goal
    };
    let exact = if walk {
        predicted == "move" && dist == 0
    } else {
        predicted == expected && aim_ok
    };
    json!({"id":number(&row["n"]),"seed":number(&row["turn"]),"round":number(&row["r"]),
        "class":row["cls"],"actor":uid,"side":a.side,"role":a.front.roles,"behavior":row["behavior"],
        "live":expected,"target":requested,"hasTarget":target_known,"from":a.tile,"to":goal,
        "ap":a.ap,"paid":out,"fat":a.fat,"mounted":a.mount.riding,"beast":format!("{:?}",a.beast.kind),"archetype":actors[uid]["ai"],"air":a.is_airborne(),
        "recorded":can_vm,"native":b.has_own_ai(uid),"any":contains(&wide),"normal":contains(&normal),
        "enemy":contains(&enemy),"bound":bound,"paidTarget":paid_target,"executable":attempted,"legal":chosen_visible,
        "selected":predicted,"selectedTarget":target,"dest":post.tile,"aim":aim,"moved":moved,"selectedAp":post_ap,
        "sameKind":predicted==expected,"exact":exact,"via":via,"distance":dist,"reachable":reachable,
        "walkAp":eta,"walkGross":gross,"arrived":arrived,"eligible":row["available"],
        "pinned":actor_zoc_count_at(&b,uid,a.tile),
        "stepQuote":a.passing_step_mode_ap_fat(b.map.movement_key(a.tile as usize),2),
        "stepClimb":if goal>=0 {(b.map.levels[goal as usize]-b.map.levels[a.tile as usize]) as i32}else{0},
        "readyStep":a.skills & SK_PASSING_STEP !=0,
        "steps":[a.passing_step_ready,a.has_shield() as u8,a.is_rooted() as u8,a.has_skill_slot(SSID_PASSING_STEP) as u8],
        "contact":if goal>=0 {json!([can_aim(&b,uid,a.tile,goal),b.map.tile_dist(a.tile,goal),zoc_count_at(&b,goal,a.side),b.map.static_blocked[goal as usize],b.occ_actor[goal as usize]])}else{Value::Null},
        "raiseMeta": if goal>=0 {b.corpse_raise_info(goal as usize).0}else{0},
        "idleAfterMove":code==0 && moved,
        "beforeHp":a.hp,"afterHp":post.hp,"stopped":code==0,
        "flight":a.is_solo_flyer(),
        "slots": (0..a.n_skill_slots as usize).map(|s|{
            json!([maps[uid].slot_sids[s],a.skill_slots[s].ssid,!a.is_live_slot_idx_root_unusable(s),
            requested.map(|t|b.is_root_skill_target_ok(uid,Some(s),a.skill_slots[s].ssid,t)),a.slot_ap_fat_by_idx(s)])
        }).collect::<Vec<_>>(),"choices":alternatives,"match":matched,"probe":probe.map(|c|c.kind)})
}
