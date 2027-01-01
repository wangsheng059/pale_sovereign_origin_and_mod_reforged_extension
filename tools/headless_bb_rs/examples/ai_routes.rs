//! Compare movement and follow-through from native pre-decision snapshots.
//! Usage: ai_routes enemy_bc_v6.1.bin samples.board [...]. No dispatcher or
//! server is run. Observed actions are only inspected after the simulated move.
#[cfg(not(feature = "decision-trace"))]
fn main() {
    eprintln!("ai_routes requires --features decision-trace");
    std::process::exit(2);
}
#[cfg(feature = "decision-trace")]
fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(run::replay)
        .unwrap()
        .join()
        .unwrap();
}

#[cfg(feature = "decision-trace")]
mod run {
    use headless_bb_rs::{combat::*, enemy_bc::*, hex::*, policy::*, state::*};
    use serde_json::{json, Value};
    use std::path::Path;

    fn num(v: &Value) -> i64 {
        v.as_i64()
            .or_else(|| v.as_str()?.parse().ok())
            .unwrap_or(-1)
    }

    fn tile(b: &FlatBattleState, x: i64, y: i64) -> i16 {
        if x < 0 || y < 0 || x >= b.map.width as i64 || y >= b.map.height as i64 {
            -1
        } else {
            (x * b.map.height as i64 + y) as i16
        }
    }

    fn next_row<'a>(observed: &Value, next: Option<&'a Value>) -> Option<&'a Value> {
        let f = &next?["observed"];
        (["turn", "r", "actor", "cls"]
            .iter()
            .all(|&k| f[k] == observed[k])
            && num(&f["n"]) == num(&observed["n"]) + 1
            && observed["after"] == f["before"]
            && observed["afterFat"] == f["beforeFat"]
            && num(&observed["after"]) > 0)
            .then_some(f)
    }

    // An action may still be available from a different hex. Check the
    // original target and price after the move, without resetting the board.
    fn follow(
        b: &FlatBattleState,
        uid: usize,
        ext: &[Value],
        map: &LiveActorSkillMap,
        row: &Value,
    ) -> bool {
        let a = &b.actors[uid];
        if !a.alive_on_map() || a.is_turn_done != 0 || a.is_stunned() {
            return false;
        }
        let id = num(&row["target"]);
        let target = ext.iter().position(|v| v["id"] == id);
        let goal = tile(b, num(&row["toX"]), num(&row["toY"]));
        let sid = row["skill"].as_str().unwrap();
        for c in generate_candidates_unpruned_rs(b, uid) {
            if matches!(c.kind, 0 | STEP_AND_ATTACK_KIND)
                || map.resolve_selected_skill_id(a, &c) != sid
            {
                continue;
            }
            let hit = target.map_or(goal >= 0 && c.dest_tile == goal, |i| {
                i == uid
                    || (b.actors[i].alive_on_map()
                        && (c.target_uid == i as i16 || c.dest_tile == b.actors[i].tile))
            });
            if !hit {
                continue;
            }
            let mut copy = b.fast_clone(b.rng.state);
            let code = execute_candidate_rs(&mut copy, uid, &c, REGIME_NO_FALLBACK);
            let actor = &copy.actors[uid];
            if (code == 1 || (code == 0 && sid == "actives.recover" && actor.is_turn_done != 0))
                && (actor.ap < a.ap
                    || actor.fat != a.fat
                    || actor.ammo != a.ammo
                    || b.skill_exec_seq != copy.skill_exec_seq
                    || actor.tile != a.tile)
            {
                return true;
            }
        }
        false
    }

    fn action(
        state: &FlatBattleState,
        uid: usize,
        ext: &[Value],
        map: &LiveActorSkillMap,
        seed: u64,
        model: Option<&EnemyBcModel>,
        observed: &Value,
        next: Option<&Value>,
    ) -> Value {
        let mut b = state.fast_clone(seed);
        let a = &state.actors[uid];
        let (code, receipt) = match model {
            Some(m) => observation::trace_decision(&mut b, uid, |z| {
                step_enemy_bc_mixed(z, uid, m, get_ebc_temp(), get_ebc_aggro_prob())
            }),
            None => observation::trace_step(&mut b, uid, REGIME_DEFAULT),
        };
        let p = &b.actors[uid];
        let (mut skill, mut target) = ("", -1);
        if let Some(r) = receipt {
            skill = r
                .slot
                .and_then(|q| map.slot_sids.get(q))
                .map_or(r.sid, |v| v.as_str());
            target = r.target;
        }
        let moved = p.alive_on_map() && p.tile != a.tile;
        let walk = code != 2
            && moved
            && skill.is_empty()
            && a.used_skill == p.used_skill
            && b.skill_exec_seq == state.skill_exec_seq;
        let kind = if walk {
            "move"
        } else if !skill.is_empty() {
            skill
        } else if code == 2 {
            "wait"
        } else if code == 0 {
            "end"
        } else {
            "other"
        };
        let dest = tile(state, num(&observed["toX"]), num(&observed["toY"]));
        let distance = if dest >= 0 && p.alive_on_map() {
            b.map.tile_dist(dest, p.tile)
        } else {
            -1
        };
        let target_id = ext
            .get(target as usize)
            .map(|v| num(&v["id"]))
            .unwrap_or(-1);
        let eq = if observed["skill"] == "move" {
            walk && distance == 0
        } else {
            observed["skill"] == kind
                && (num(&observed["target"]) < 0
                    || num(&observed["target"]) == num(&observed["actor"])
                    || num(&observed["target"]) == target_id)
        };
        let ok = next.map(|n| walk && follow(&b, uid, ext, map, n));
        // This branch inherits only the simulated board and random stream.
        // The observed label is used solely for the final comparison.
        let second = next
            .filter(|_| walk && p.is_turn_done == 0 && !p.is_stunned())
            .map(|n| {
                let row = action(&b, uid, ext, map, b.rng.state, model, n, None);
                json!({"match":row["match"],"kind":row["kind"],"target":row["target"],
                "valid":row["valid"],"ap":row["cost"],"fat":row["fat"],"tile":row["tile"]})
            });
        let zoc = if p.alive_on_map() {
            actor_zoc_count_at(&b, uid, p.tile)
        } else {
            -1
        };
        let valid = p.ap >= 0
            && p.fat >= 0
            && b.actors[..b.n_actors]
                .iter()
                .enumerate()
                .all(|(i, v)| !v.alive_on_map() || b.occ_actor[v.tile as usize] == i as i16);
        json!({"kind":kind,"moved":moved,"cost":a.ap-p.ap,"fat":p.fat-a.fat,"tile":p.tile,"target":target_id,
          "dist":distance,"match":eq,"follow":ok,"second":second,"zoc":zoc,"hp":p.hp,"valid":valid,"code":code})
    }

    pub fn replay() {
        let mut files = std::env::args().skip(1);
        let model =
            EnemyBcModel::from_bytes(&std::fs::read(files.next().expect("enemy model")).unwrap())
                .unwrap();
        assert!(model.is_v6_moe);
        let trials: usize = std::env::var("AI_REPLAY_TRIALS")
            .ok()
            .and_then(|s| s.parse().ok())
            .unwrap_or(4);
        assert!((1..=32).contains(&trials));
        for path in files {
            let file = Path::new(&path).file_stem().unwrap().to_str().unwrap();
            let doc: Value = serde_json::from_slice(&std::fs::read(&path).unwrap()).unwrap();
            let frames = doc["frames"].as_array().unwrap();
            for (i, frame) in frames.iter().enumerate() {
                let (o, v) = (&frame["observed"], &frame["state"]);
                let ext = v["actors"].as_array().unwrap();
                let uid = ext
                    .iter()
                    .position(|u| u["id"] == num(&o["actor"]))
                    .unwrap();
                let (mut b, _, map) = parse_live_public_value_with_skill_maps(v, 63017).unwrap();
                b.active_uid = uid as i16;
                let a = &b.actors[uid];
                assert_eq!(a.ap as i64, num(&o["before"]));
                let goal = tile(&b, num(&o["toX"]), num(&o["toY"]));
                let movement = o["skill"] == "move";
                let next =
                    next_row(o, frames.get(i + 1)).filter(|f| movement && f["skill"] != "move");
                let native = b.has_own_ai(uid) && !b.is_mirror;
                let base = action(&b, uid, ext, &map[uid], 63017, None, o, next);
                let mut mix = Vec::new();
                if native {
                    for j in 0..trials {
                        let seed =
                            63017u64.wrapping_add((j as u64).wrapping_mul(0x9e3779b97f4a7c15));
                        mix.push(action(&b, uid, ext, &map[uid], seed, Some(&model), o, next));
                    }
                }
                let mut record = json!({"source":file,"row":i,"actor":uid,"id":o["actor"],"class":o["cls"],"round":b.round,
                    "live":o["skill"],"behavior":o["behavior"],"target":o["target"],"side":a.side,
                    "from":a.tile,"to":goal,"ap":a.ap,"native":native,"air":a.is_airborne(),"ridden":a.mount.riding,
                    "ranged":a.is_ranged(),"used":a.has_used_skill() as u8,"walked":a.tiles_moved,"waited":a.wait_spent,
                    "startHp":a.hp,"startZoc":actor_zoc_count_at(&b,uid,a.tile),"apCost":num(&o["before"])-num(&o["after"]),
                    "fatCost":num(&o["afterFat"])-num(&o["beforeFat"]),"base":base,"mix":mix});
                // A direct live charge can become a walk followed by a charge.
                // Compare against the original target only after both decisions.
                if !native && o["skill"] == "actives.pale_mounted_charge" && base["kind"] == "move" {
                    let again = action(&b, uid, ext, &map[uid], 63017, None, o, Some(o));
                    for key in ["kind", "tile", "cost", "fat", "hp", "valid"] {
                        assert_eq!(again[key], base[key]);
                    }
                    record["stagedCharge"] = json!({
                        "originalTargetPossible": again["follow"],
                        "actual": again["second"],
                    });
                }
                if movement && goal >= 0 {
                    let grid = compute_reachable(&b, uid, a.ap);
                    let mut walk = b.fast_clone(63017);
                    let reached = grid.best_ap[goal as usize] <= a.ap
                        && walk_along(&mut walk, uid, goal, &grid)
                        && walk.actors[uid].tile == goal;
                    let p = &walk.actors[uid];
                    record["walk"] = json!({"reached":reached,"ap":a.ap-p.ap,"fat":p.fat-a.fat,"steps":grid.best_steps[goal as usize],
                      "zone":actor_zoc_count_at(&b,uid,goal),"next":next.map(|v|&v["skill"]),
                      "follow":next.map(|r|reached && follow(&walk,uid,ext,&map[uid],r))});
                }
                println!("{record}");
            }
        }
    }
}
