//! Validate first search orders and conditional follow-ups on recorded player decisions.
//! Pair a decisions.py .board with bench_planb_replay.py reports whose extra
//! boards are precisely the frame states, in capture order. Never dispatch
//! anything to the game. Replay both revisions against the same current rules.
use headless_bb_rs::{policy::*, state::*};
use serde_json::{json, Value};

fn read(path: &str) -> Value {
    serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap()
}

fn outcome(
    b: &FlatBattleState,
    post: &FlatBattleState,
    uid: usize,
    k: u8,
    ret: u8,
) -> &'static str {
    let a = &b.actors[uid];
    let actor = &post.actors[uid];
    let changed = actor.ap < a.ap
        || actor.fat != a.fat
        || actor.tile != a.tile
        || actor.used_skill != a.used_skill
        || actor.ammo != a.ammo
        || b.skill_exec_seq != post.skill_exec_seq
        || actor.sim_swapped_in_turn != a.sim_swapped_in_turn
        || actor.quick_hands_spent != a.quick_hands_spent;
    let ok = (ret == 1 && changed)
        || (k == 1 && ret == 2)
        || (k == 2 && actor.is_turn_done != 0 && actor.ap < a.ap)
        || (k == HOLD_PASS_KIND && ret == 0 && actor.ap == 0 && actor.is_turn_done != 0);
    let occupancy = post.actors[..post.n_actors]
        .iter()
        .enumerate()
        .all(|(idx, t)| !t.alive_on_map() || post.occ_actor[t.tile as usize] == idx as i16);
    if !occupancy || actor.ap < 0 || actor.fat < 0 {
        "invalid"
    } else if ok {
        "ok"
    } else {
        "rejected"
    }
}

// A policy can materialize an action outside the ranked set. Only accept
// the named, ready primary slot and its explicitly authorized target.
fn primary(
    b: &FlatBattleState,
    uid: usize,
    map: &LiveActorSkillMap,
    target: i16,
    name: &str,
) -> Option<CandidateAction> {
    let a = &b.actors[uid];
    let i = a.primary_attack_slot_idx()?;
    let t = usize::try_from(target).ok()?;
    if t >= b.n_actors
        || name.is_empty()
        || a.is_live_slot_idx_root_unusable(i)
        || !b.is_root_skill_target_ok(uid, Some(i), a.skill_slots[i].ssid, t)
        || !b.can_pinpoint(uid, a.tile, t)
    {
        return None;
    }
    let c = CandidateAction::with_slot(ATTACK_PRIMARY_KIND, i as i8, a.tile, target, 0);
    (map.resolve_selected_skill_id(a, &c) == name).then_some(c)
}

/// The successor is conditional on the simulated result of the first order.
/// Never substitute a new target or load a second recorded board.
fn follow_up(
    b: &FlatBattleState,
    uid: usize,
    map: &LiveActorSkillMap,
    board: &Value,
    next: &Value,
) -> &'static str {
    let a = &b.actors[uid];
    if !a.alive_on_map() || a.is_turn_done != 0 || a.is_stunned() {
        return "interrupted";
    }
    let kind = u8::try_from(next["best_kind"].as_i64().unwrap()).unwrap();
    if kind == 0 {
        return "defer";
    }
    let id = next["target_ext_id"].as_i64().unwrap();
    let target = if id >= 0 && kind != 70 {
        let Some(i) = board["actors"]
            .as_array()
            .unwrap()
            .iter()
            .position(|r| r["id"] == id)
        else {
            return "unknown_target";
        };
        if !b.actors[i].alive_on_map() {
            return "target_gone";
        }
        Some(i as i16)
    } else {
        None
    };
    if i64::from(a.ap) < next["fu_req_ap"].as_i64().unwrap_or(0) {
        return if next["conditional"] == true {
            "condition_not_met"
        } else {
            "insufficient_ap"
        };
    }
    let name = next["skill_id"].as_str().unwrap_or("");
    let (x, y) = (
        next["dest_x"].as_i64().unwrap(),
        next["dest_y"].as_i64().unwrap(),
    );
    let choice = generate_candidates_unpruned_rs(b, uid)
        .into_iter()
        .find(|c| {
            c.kind == kind
                && target.is_none_or(|t| c.target_uid == t)
                && (kind != 70 || i64::from(c.target_uid) == id)
                && (target.is_some()
                    || x < 0
                    || y < 0
                    || i64::from(c.dest_tile) == x * b.map.height as i64 + y)
                && map.resolve_selected_skill_id(a, c) == name
        });
    let command = choice.or_else(|| {
        if kind == ATTACK_PRIMARY_KIND {
            primary(b, uid, map, target?, name)
        } else if kind == HOLD_PASS_KIND
            && target.is_none()
            && name.is_empty()
            && x * b.map.height as i64 + y == i64::from(a.tile)
        {
            Some(CandidateAction::new(HOLD_PASS_KIND, a.tile, -1, 0))
        } else {
            None
        }
    });
    let Some(c) = command else {
        return "unresolved";
    };
    let mut after = b.clone();
    let ret = execute_candidate_rs(&mut after, uid, &c, REGIME_NO_FALLBACK);
    if ret != 1 && kind == ATTACK_PRIMARY_KIND {
        let t = &b.actors[c.target_uid as usize];
        let profile = headless_bb_rs::combat::AttackProfile::primary_slot_of(a, c.slot_idx);
        if !profile.is_ranged && !a.same_layer(t) {
            return "wrong_layer";
        }
    }
    match (outcome(b, &after, uid, kind, ret), choice.is_none()) {
        ("ok", true) => "direct_ok",
        (state, _) => state,
    }
}

// A step can succeed while a reaction cancels the attack. Replay each substep
// with the original skill, target and seed and compare the full successor.
fn verify_step_attack(
    b: &FlatBattleState,
    uid: usize,
    c: &CandidateAction,
    seed: u64,
    post: &FlatBattleState,
) -> Value {
    use headless_bb_rs::combat::{execute_attack, move_actor, AttackProfile};
    let mut split = b.fast_clone(seed);
    let a = &b.actors[uid];
    let dest = c.dest_tile;
    let target = c.target_uid as usize;
    if dest < 0 || dest as usize >= b.map.n_tiles || target >= b.n_actors {
        return json!({"status":"bad_reference"});
    }
    if dest != a.tile {
        let grid = headless_bb_rs::hex::compute_reachable(b, uid, a.ap);
        let i = dest as usize;
        if grid.best_ap[i] >= 99
            || !move_actor(
                &mut split,
                uid,
                dest,
                grid.best_ap[i],
                grid.best_fat[i],
                grid.best_steps[i],
            )
        {
            return json!({"status":"unreachable"});
        }
    }
    let moved = &split.actors[uid];
    let at = moved.tile;
    let remaining = moved.ap;
    let ready = at == dest && moved.alive_on_map() && split.actors[target].alive_on_map();
    let p = AttackProfile::primary_slot_of(moved, c.slot_idx);
    let attacked = ready && execute_attack(&mut split, uid, target, &p);
    let status = if !attacked {
        "interrupted"
    } else if &split != post {
        "different_successor"
    } else {
        "ok"
    };
    json!({"status":status,"start":a.tile,"arrived":at,"namedSlot":c.slot_idx,
        "moveAP":a.ap-remaining,"attackAP":remaining-split.actors[uid].ap})
}

fn check(i: usize, frame: &Value, report: &Value) -> Value {
    let observed = &frame["observed"];
    let board = &frame["state"];
    let draw = &report["cases"][format!("extra/{i}")]["first"];
    let actor = observed["actor"].as_str().unwrap().parse::<i64>().unwrap();
    assert_eq!(draw["ok"], true);
    assert_eq!(draw["resolved_root_id"], actor);
    assert_eq!(board["rootId"], actor);
    let seed = board["crn_seed"].as_i64().unwrap() as u64;
    let (mut b, uid, maps) = parse_live_public_value_with_skill_maps(board, seed).unwrap();
    assert_eq!(draw["root_uid"], uid);
    b.active_uid = uid as i16;
    let a = &b.actors[uid];
    assert_eq!(a.side, 0);
    let k = u8::try_from(draw["best_kind"].as_i64().unwrap()).unwrap();
    let dest = i16::try_from(draw["best_dest_tile"].as_i64().unwrap()).unwrap();
    let target = i16::try_from(draw["best_target_uid"].as_i64().unwrap()).unwrap();
    let sid = draw["skill_id"].as_str().unwrap_or("");
    let mut result = json!({"row":i,"root":actor,"skill":sid,"kind":k,"target":target,"tile":dest,
        "live":observed["skill"],"mode":draw["action_kind"],"depth":draw["max_depth"],
        "sims":draw["total_sims"],"materialized":draw["base_materialized"]});
    if k == 0 {
        result["status"] = json!("defer");
        return result;
    }
    // Resolve the real slot by ID. The service does not return a packed slot
    // index, so a guessed primary skill must never stand in for a named action.
    let resolve = |c: &CandidateAction| maps[uid].resolve_selected_skill_id(a, c);
    let matches = |c: &CandidateAction| {
        c.kind == k && c.target_uid == target && c.dest_tile == dest && resolve(c) == sid
    };
    let wider = generate_candidates_unpruned_rs(&b, uid);
    let mut found = wider.iter().find(|c| matches(c)).copied();
    let mut source = "enumerated";
    if found.is_none() {
        let bounded = generate_candidates_rs(&b, uid, 32);
        found = bounded.into_iter().find(matches);
        source = "bounded";
    }
    if found.is_none() && draw["base_materialized"] == true {
        let regime = draw["regime_idx"].as_u64().unwrap_or(0) as u8;
        found = probe_regime_base_action(&b, uid, regime).filter(matches);
        source = "policy";
    }
    if found.is_none()
        && matches!(
            k,
            15 | 16
                | MOVE_ENGAGE_KIND
                | MOVE_RETREAT_KIND
                | MOVE_SCREEN_KIND
                | MOVE_ANTI_CHARGE_KIND
                | MOVE_OCCUPY_CORPSE_KIND
        )
        && sid.is_empty()
    {
        found = Some(CandidateAction::new(k, dest, target, 0));
        source = "walk";
    }
    if found.is_none()
        && k == ATTACK_PRIMARY_KIND
        && target >= 0
        && (target as usize) < b.n_actors
        && (dest == a.tile || dest == b.actors[target as usize].tile)
    {
        found = primary(&b, uid, &maps[uid], target, sid);
        source = "named_primary";
    }
    let Some(c) = found else {
        result["status"] = json!("unresolved");
        return result;
    };
    let mut end = b.fast_clone(seed);
    let ret = execute_candidate_rs(&mut end, uid, &c, REGIME_NO_FALLBACK);
    let post = &end.actors[uid];
    let status = outcome(&b, &end, uid, k, ret);
    result["status"] = json!(status);
    if k == STEP_AND_ATTACK_KIND {
        result["stepAttack"] = verify_step_attack(&b, uid, &c, seed, &end);
    }
    if !draw["follow_up"].is_null() && status == "ok" {
        result["follow"] = json!(follow_up(&end, uid, &maps[uid], board, &draw["follow_up"]));
    }
    result["source"] = json!(source);
    result["ap"] = json!(a.ap - post.ap);
    result["fat"] = json!(post.fat - a.fat);
    result["return"] = json!(ret);
    if !sid.is_empty() && sid.starts_with("actives.") {
        result["inLiveMenu"] = json!(observed["available"]
            .as_str()
            .unwrap_or("")
            .split(',')
            .any(|s| s == sid));
    }
    result
}

fn run() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    assert!(
        args.len() >= 2,
        "pass decisions.board before.json [after.json]"
    );
    let data = read(&args[0]);
    let frames = data["frames"].as_array().unwrap();
    assert!(!frames.is_empty());
    let mut identity = None;
    for path in &args[1..] {
        let report = read(path);
        if let Some(reference) = &identity {
            assert_eq!(reference, &report["identity"]);
        }
        identity = Some(report["identity"].clone());
        let count = report["cases"]
            .as_object()
            .unwrap()
            .keys()
            .filter(|k| k.starts_with("extra/"))
            .count();
        assert_eq!(count, frames.len());
        for (i, frame) in frames.iter().enumerate() {
            let mut record = check(i, frame, &report);
            record["binary"] = report["binary"].clone();
            println!("{record}");
        }
    }
}

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(run)
        .unwrap()
        .join()
        .unwrap();
}
