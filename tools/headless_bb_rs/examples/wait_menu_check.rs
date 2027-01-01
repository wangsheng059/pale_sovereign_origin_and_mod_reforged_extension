//! Audit sparse roots from a decision-trace replay against the movement and
//! action executors. A payable move does not imply a tactically sound move.
use headless_bb_rs::{
    hex::{actor_zoc_count_at, compute_reachable},
    policy::*,
    state::*,
};
use serde_json::{json, Value};
use std::io::{BufRead, BufReader};

fn sparse(row: &Value) -> bool {
    let concrete = |c: &Value| !matches!(c["kind"].as_u64().unwrap_or(0), 0 | 1 | 57);
    assert!(
        row.get("base_probe").is_some(),
        "replay with decision-trace first"
    );
    !concrete(&row["base_probe"])
        && !row["rust_post_prune"]
            .as_array()
            .unwrap()
            .iter()
            .any(concrete)
}

fn check(index: usize, board: &Value, row: &Value) -> Value {
    let seed = board["crn_seed"].as_i64().unwrap() as u64;
    let (mut b, uid, _) = parse_live_public_value_with_skill_maps(board, seed).unwrap();
    b.active_uid = uid as i16;
    let a = &b.actors[uid];
    let zoc = |tile| actor_zoc_count_at(&b, uid, tile);
    let enemies: Vec<_> = (0..b.n_actors)
        .filter(|&i| {
            let t = &b.actors[i];
            t.side != a.side && t.alive_on_map() && !t.non_combatant()
        })
        .collect();
    let nearest = |tile| {
        enemies
            .iter()
            .map(|&i| b.map.tile_dist(tile, b.actors[i].tile))
            .min()
    };
    // Keep affordability, actual target permissions and risk vetoes separate.
    // An attack in the live menu need not be a useful tactical alternative.
    let slot = a.primary_attack_slot_idx();
    let primary = headless_bb_rs::combat::AttackProfile::primary_of(a);
    let direct: Vec<_> = enemies
        .iter()
        .map(|&i| {
            let t = &b.actors[i];
            let distance = b.map.tile_dist(a.tile, t.tile);
            let (veto, penalty) = riposte_counter_risk_rs(&b, uid, i, a.tile, &primary);
            let allowed =
                slot.map(|j| b.is_root_skill_target_ok(uid, slot, a.skill_slots[j].ssid, i));
            let tested = slot.filter(|_| allowed == Some(true)).map(|j| {
                let mut post = b.clone();
                let action =
                    CandidateAction::with_slot(ATTACK_PRIMARY_KIND, j as i8, a.tile, i as i16, 0);
                execute_candidate_rs(&mut post, uid, &action, REGIME_NO_FALLBACK)
            });
            json!({"target":i,"id":board["actors"][i]["id"],"allowed":allowed,
                "distance":distance,"riposte":veto,"penalty":penalty,
                "directResult":tested,"acted":t.is_turn_done != 0})
        })
        .collect();
    let mut menu = Vec::new();
    for c in generate_candidates_unpruned_rs(&b, uid) {
        if matches!(c.kind, 0 | 1 | 57) {
            continue;
        }
        let mut post = b.clone();
        let step = execute_candidate_rs(&mut post, uid, &c, REGIME_NO_FALLBACK);
        menu.push(
            json!({"kind":c.kind,"slot":c.slot_idx,"target":c.target_uid,"dest":c.dest_tile,
            "step":step,"spent":a.ap-post.actors[uid].ap}),
        );
    }
    let grid = compute_reachable(&b, uid, a.ap);
    let mut routes = Vec::new();
    for &tile in &grid.reachable[..grid.n_reach] {
        let t = tile as usize;
        if tile == a.tile || b.occ_actor[t] >= 0 {
            continue;
        }
        let mut post = b.clone();
        let move_to = CandidateAction::new(15, tile, -1, 0);
        let step = execute_candidate_rs(&mut post, uid, &move_to, REGIME_NO_FALLBACK);
        let moved = &post.actors[uid];
        let arrived = step == 1 && moved.alive_on_map() && moved.tile == tile;
        let mut follow = Vec::new();
        if arrived && moved.ap > 0 {
            for c in generate_candidates_rs(&post, uid, 32) {
                if matches!(c.kind, ATTACK_PRIMARY_KIND | STEP_AND_ATTACK_KIND)
                    && (c.kind != STEP_AND_ATTACK_KIND || c.dest_tile == tile)
                {
                    let mut hit = post.clone();
                    if execute_candidate_rs(&mut hit, uid, &c, REGIME_NO_FALLBACK) == 1 {
                        follow.push(c.target_uid);
                    }
                }
            }
        }
        routes.push(
            json!({"tile":tile,"steps":grid.best_steps[t],"paid":a.ap-moved.ap,
            "spentFat":moved.fat-a.fat,"arrived":arrived,"zoc":zoc(tile),"distance":nearest(tile),
            "preWall":spearwall::is_pre_spearwall_forward_screen_hex(&b,uid,tile,&enemies),
            "activeWall":spearwall::is_allied_active_spearwall_killzone_hex(&b,uid,tile,&enemies),
            "levelDelta":b.map.levels[t]-b.map.levels[a.tile as usize],
            "prev":b.is_root_turn_prev_tile(uid,tile),"follow":follow}),
        );
    }
    json!({"row":index,"root":board["rootId"],"round":b.round,"tile":a.tile,"ap":a.ap,"fat":a.fat,
           "spent":a.wait_spent,"mayDefer":b.may_defer(uid),"zoc":zoc(a.tile),"rooted":a.is_rooted(),
           "distance":nearest(a.tile),"foes":enemies.len(),"base":row["base_probe"],"menu":menu,
           "routes":routes,"direct":direct,"primaryAP":primary.ap_cost,"primaryFat":primary.fat_cost,
           "chosen":row["action_kind"],"candidates":row["rust_post_prune"]})
}

fn run() {
    let args: Vec<_> = std::env::args().skip(1).collect();
    assert!(
        args.len() >= 2,
        "pass traced-replay.json boards.jsonl [more.jsonl]"
    );
    let report: Value = serde_json::from_slice(&std::fs::read(&args[0]).unwrap()).unwrap();
    let mut index = 0;
    for path in &args[1..] {
        for line in BufReader::new(std::fs::File::open(path).unwrap()).lines() {
            let line = line.unwrap();
            if line.trim().is_empty() {
                continue;
            }
            let board: Value = serde_json::from_str(&line).unwrap();
            let row = &report["cases"][format!("extra/{index}")]["first"];
            assert_eq!(row["ok"], true);
            assert_eq!(row["resolved_root_id"], board["rootId"]);
            if sparse(row) {
                println!("{}", check(index, &board, row));
            }
            index += 1;
        }
    }
    assert_eq!(report["cases"].as_object().unwrap().len(), index);
}

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(run)
        .unwrap()
        .join()
        .unwrap();
}
