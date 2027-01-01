//! Replay two adjacent actions from just the first pre-decision state.
//! This tests execution of a specified sequence, not the autonomous choice of the sequence.
use headless_bb_rs::{combat::*, hex::*, policy::*, state::*};
use serde_json::{json, Value};
use std::path::Path;

#[path = "ai_sequences/audit.rs"]
mod audit;

fn number(v: &Value) -> i64 {
    v.as_i64()
        .or_else(|| v.as_str()?.parse().ok())
        .unwrap_or(-1)
}

fn same_turn(a: &Value, z: &Value) -> bool {
    ["actor", "turn", "r", "cls"]
        .into_iter()
        .all(|k| a[k] == z[k])
        && number(&a["n"]) + 1 == number(&z["n"])
        && number(&a["after"]) > 0
        && a["after"] == z["before"]
        && a["afterFat"] == z["beforeFat"]
}

fn tile(b: &FlatBattleState, x: i64, y: i64) -> i16 {
    if x < 0 || y < 0 || x >= b.map.width as i64 || y >= b.map.height as i64 {
        -1
    } else {
        (x * b.map.height as i64 + y) as i16
    }
}

fn fire(
    b: &mut FlatBattleState,
    uid: usize,
    row: &Value,
    actors: &[Value],
    ids: &LiveActorSkillMap,
) -> &'static str {
    let a = &b.actors[uid];
    if !a.alive_on_map() || a.is_turn_done != 0 {
        return "inactive";
    }
    if tile(b, number(&row["fromX"]), number(&row["fromY"])) != a.tile {
        return "different_origin";
    }
    let goal = tile(b, number(&row["toX"]), number(&row["toY"]));
    let wanted = row["skill"].as_str().unwrap();
    if wanted == "move" {
        if goal < 0 {
            return "invalid_goal";
        }
        let rg = compute_reachable(b, uid, a.ap);
        if rg.best_ap[goal as usize] > a.ap {
            return "unreachable";
        }
        return if walk_along(b, uid, goal, &rg) && b.actors[uid].tile == goal {
            "ok"
        } else {
            "interrupted"
        };
    }
    let target = number(&row["target"]);
    let ti = actors.iter().position(|o| o["id"] == target);
    if let Some(i) = ti {
        if !b.actors[i].alive_on_map() {
            return "target_gone";
        }
    }
    let mut fail = "missing_skill";
    for c in generate_candidates_unpruned_rs(b, uid) {
        // A walk followed by a strike records two actions. Never substitute that pair for one strike.
        if matches!(c.kind, 0 | STEP_AND_ATTACK_KIND)
            || ids.resolve_selected_skill_id(a, &c) != wanted
        {
            continue;
        }
        if fail == "missing_skill" {
            fail = "different_target";
        }
        let same = if let Some(i) = ti {
            i == uid
                || c.target_uid == i as i16
                || (goal >= 0 && c.dest_tile == goal && b.actors[i].tile == goal)
        } else if target > 0 {
            goal >= 0
                && c.target_uid >= actors.len() as i16
                && b.occ_actor[goal as usize] == c.target_uid
        } else {
            goal < 0 || c.dest_tile == goal
        };
        if !same {
            continue;
        }
        let mut branch = b.fast_clone(b.rng.state);
        let code = execute_candidate_rs(&mut branch, uid, &c, REGIME_NO_FALLBACK);
        let post = &branch.actors[uid];
        if (code == 1 || (code == 0 && wanted == "actives.recover" && post.is_turn_done != 0))
            && (post.ap < a.ap
                || post.fat != a.fat
                || post.ammo < a.ammo
                || post.tile != a.tile
                || b.skill_exec_seq != branch.skill_exec_seq)
        {
            *b = branch;
            return "ok";
        }
        fail = "rejected";
    }
    fail
}

fn follow(
    b: &mut FlatBattleState,
    uid: usize,
    row: &Value,
    actors: &[Value],
    ids: &LiveActorSkillMap,
) -> (&'static str, bool) {
    let paid = (b.actors[uid].ap, b.actors[uid].fat);
    let mut result = fire(b, uid, row, actors, ids);
    // Native frames record paid skills and movement. A zero-AP lance swap leaves no
    // such frame. Only try an actual generated switch that executes for free.
    let mut exchanged = false;
    if result == "missing_skill" && b.actors[uid].spare.known {
        for c in generate_candidates_unpruned_rs(b, uid) {
            if c.kind != QH_SWAP_KIND
                || ids.resolve_selected_skill_id(&b.actors[uid], &c) != "switch_lance"
            {
                continue;
            }
            let mut branch = b.fast_clone(b.rng.state);
            let code = execute_candidate_rs(&mut branch, uid, &c, REGIME_NO_FALLBACK);
            if code == 1
                && (branch.actors[uid].ap, branch.actors[uid].fat) == paid
                && branch.actors[uid].lance.held != b.actors[uid].lance.held
            {
                exchanged = true;
                result = fire(&mut branch, uid, row, actors, ids);
                *b = branch;
                break;
            }
        }
    }
    (result, exchanged)
}

fn evaluate(pair: &[Value], file: &str) -> Value {
    let first = &pair[0]["observed"];
    let second = &pair[1]["observed"];
    let snapshot = &pair[0]["state"];
    let actors = snapshot["actors"].as_array().unwrap();
    let uid = actors
        .iter()
        .position(|o| o["id"] == number(&first["actor"]))
        .unwrap();
    let (mut b, _, maps) =
        parse_live_public_value_with_skill_maps(snapshot, number(&first["turn"]) as u64).unwrap();
    b.active_uid = uid as i16;
    let state = |b: &FlatBattleState| (i64::from(b.actors[uid].ap), i64::from(b.actors[uid].fat));
    let expected = |row: &Value| (number(&row["after"]), number(&row["afterFat"]));
    let one = fire(&mut b, uid, first, actors, &maps[uid]);
    let paid = state(&b);
    let (two, exchanged) = if one == "ok" {
        follow(&mut b, uid, second, actors, &maps[uid])
    } else {
        ("first_failed", false)
    };
    let end = state(&b);
    let consistent = b.actors[..b.n_actors].iter().enumerate().all(|(i, u)| {
        u.ap >= 0 && u.fat >= 0 && (!u.alive_on_map() || b.occ_actor[u.tile as usize] == i as i16)
    });
    let one_exact = paid == expected(first);
    let both_ap = paid.0 == expected(first).0 && end.0 == expected(second).0;
    json!({"source":file,"seed":number(&first["turn"]),"id":number(&first["n"]),"class":first["cls"],
        "actor":uid,"round":number(&first["r"]),"first":first["skill"],"second":second["skill"],
        "begin":one,"finish":two,"afterFirst":paid,"liveFirst":expected(first),"afterSecond":end,"liveSecond":expected(second),
        "firstPaid":one_exact && one=="ok","bothAP":both_ap && two=="ok","bothPaid":two=="ok" && one_exact && end==expected(second),
        "freeSwitch":exchanged,"legacySidearm":exchanged && actors[uid]["sprClass"].is_null(),"consistent":consistent})
}

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(|| {
            let audit = std::env::var("AI_SEQUENCE_AUDIT").ok().map(|s| {
                s.parse::<usize>()
                    .expect("AI_SEQUENCE_AUDIT must be a trial count")
            });
            for path in std::env::args().skip(1) {
                let file = Path::new(&path).file_stem().unwrap().to_str().unwrap();
                let doc: Value = serde_json::from_slice(&std::fs::read(&path).unwrap()).unwrap();
                let frames = doc["frames"].as_array().unwrap();
                if let Some(count) = audit {
                    audit::run(frames, file, count);
                    continue;
                }
                for pair in frames.windows(2) {
                    if same_turn(&pair[0]["observed"], &pair[1]["observed"]) {
                        println!("{}", evaluate(pair, file));
                    }
                }
            }
        })
        .unwrap()
        .join()
        .unwrap();
}
