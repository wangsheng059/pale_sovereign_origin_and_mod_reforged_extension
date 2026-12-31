//! Validate public snapshots written by tools/ai_parity/live.py capture.
//! Only local inputs and Rust simulation are needed. No UI or backend calls.
use headless_bb_rs::{combat::*, policy::*, state::*};
use serde_json::{json, Value};

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(run)
        .unwrap()
        .join()
        .unwrap();
}

fn run() {
    for path in std::env::args().skip(1) {
        let document: Value = serde_json::from_slice(&std::fs::read(&path).unwrap()).unwrap();
        if let Some(sheets) = document["g21"].as_array() {
            let mut drift = Vec::new();
            for sample in sheets {
                let key = sample["key"].as_str().unwrap();
                let mount = sample["kind"] == "mount";
                let row = if mount {
                    mount_innate(key)
                } else {
                    innate(key)
                };
                if row.is_none() || json!(row.unwrap().0) != sample["innate"] {
                    drift.push(json!([key, "innate", row, sample["innate"]]));
                    continue;
                }
                let raw = row.unwrap().0;
                let mut e = ElementState::default();
                e.cap = sample["cap"].as_u64().unwrap() as u8;
                e.fracture = sample["fracture"].as_u64().unwrap() as u8;
                for i in 0..8 {
                    e.raw[i] = i16::from(raw[i]) + sample["delta"][i].as_i64().unwrap() as i16;
                }
                let current: Vec<i16> = (0..8)
                    .map(|col| {
                        if col == 0 {
                            e.physical(0, 0)
                        } else {
                            e.resist(col, 0, 0, false)
                        }
                    })
                    .collect();
                if json!(current) != sample["final"] {
                    drift.push(json!([key, "final", current, sample["final"]]));
                }
            }
            println!("{}", json!({"rows":sheets.len(),"drift":drift}));
            assert!(drift.is_empty(), "resistance mismatch");
            continue;
        }
        let (b, uid, maps) =
            parse_live_public_value_with_skill_maps(&document, 63).expect("valid public snapshot");
        let rows = document["actors"].as_array().unwrap();
        assert_eq!(rows.len(), b.n_actors);
        let mut sheets = Vec::new();
        let mut actions = Vec::new();
        for (i, row) in rows.iter().enumerate() {
            let a = &b.actors[i];
            if let Some(v) = row.get("el") {
                assert!(a.elem.enabled());
                assert_eq!(json!(a.elem.raw), v["raw"]);
                assert_eq!(json!(a.elem.bonus), v["bonus"]);
                assert_eq!(json!(a.elem.layers), v["layers"]);
                assert_eq!(json!(a.elem.immune), v["imm"]);
                if let Some(raw) = v.get("mount") {
                    assert_eq!(json!(a.elem.mount), *raw);
                }
                for k in 0..v["weapon"][2][0].as_u64().unwrap_or(0) as usize {
                    let f = a.elem.weapon.active[k];
                    assert_eq!(
                        json!([f.col, f.lo, f.hi, f.undead]),
                        json!(&v["weapon"][2].as_array().unwrap()[4 * k + 1..4 * k + 5])
                    );
                }
                sheets.push(json!({"id":row["id"],"key":v["key"],"uid":i,"side":a.side,"raw":a.elem.raw,
                    "current":(0..8).map(|col| if col==0{ a.elem.physical(i32::from(a.body_arm)+i32::from(a.head_arm),0) }
                    else {a.elem.resist(col,b.magic_bonus(i),0,false)}).collect::<Vec<_>>() }));
            }
            if a.alive_on_map() && !a.non_combatant() {
                let cs = generate_candidates_unpruned_rs(&b, i);
                for c in cs {
                    let mut end = b.fast_clone(63);
                    let result = execute_candidate_rs(&mut end, i, &c, REGIME_DEFAULT);
                    let next = &end.actors[i];
                    assert!(next.ap >= 0 && next.fat >= 0, "negative acting resource");
                    let losses = (0..b.n_actors)
                        .filter_map(|j| {
                            let t = &b.actors[j];
                            let post = &end.actors[j];
                            let delta = (
                                t.hp - post.hp,
                                t.body_arm - post.body_arm,
                                t.head_arm - post.head_arm,
                                t.mount.dur - post.mount.dur,
                            );
                            (delta != (0, 0, 0, 0)).then(|| json!([j, delta]))
                        })
                        .collect::<Vec<_>>();
                    actions.push(json!({"uid":i,"action":c.kind,"slot":c.slot_idx,"skill":maps[i].resolve_selected_skill_id(a,&c),
                        "target":c.target_uid,"dest":c.dest_tile,"result":result,"ap":a.ap-next.ap,"fat":next.fat-a.fat,
                        "loss":losses}));
                }
            }
        }
        let profile = AttackProfile::primary_of(&b.actors[uid]);
        let values: Vec<_> = (0..b.n_actors)
            .filter(|&i| b.actors[i].side != b.actors[uid].side && b.actors[i].alive_on_map())
            .map(|i| json!([i, expected_damage_against(&b, uid, i, &profile)]))
            .collect();
        assert!(!actions.is_empty());
        println!(
            "{}",
            json!({"root":uid,"actors":b.n_actors,"sheets":sheets,"forecast":values,"actions":actions})
        );
    }
}
