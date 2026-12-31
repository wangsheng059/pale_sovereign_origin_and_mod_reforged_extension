//! Read one observed active-skill record per line. The fixed test boards are
//! capability probes, not a substitute for live legality or damage verification.
use headless_bb_rs::{policy::*, state::*};
use serde_json::{json, Value};
use std::io::{self, BufRead};

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(run)
        .unwrap()
        .join()
        .unwrap();
}

fn run() {
    for line in io::stdin().lock().lines() {
        let line = line.unwrap();
        let row: Value = serde_json::from_str(&line).unwrap();
        let sid = row["id"].as_str().unwrap();
        let mut record = json!({
            "id": sid, "slot": ssid_from_name(sid),
            "secondary": sec_flags_from_sid(sid), "tactical": tac_bit_from_sid(sid),
            "bomb": bomb_bit_from_sid(sid), "mounted": is_rider_skill(sid),
            "barred": is_barred_in_saddle(sid),
        });
        if row.get("ap").is_some() {
            let cases: Vec<_> = [1, 2, 4, 6]
                .into_iter()
                .map(|d| attempt(&row, sid, d))
                .collect();
            record["probes"] = Value::Array(cases);
        }
        println!("{record}");
    }
}

fn attempt(row: &Value, sid: &str, distance: i16) -> Value {
    let n = |key: &str| {
        row[key]
            .as_str()
            .and_then(|s| s.parse::<f32>().ok())
            .unwrap_or(0.0) as i16
    };
    let bits =
        SSLOT_FL_USABLE | n("attack") as u16 | (n("aoe") as u16) << 1 | (n("ranged") as u16) << 2;
    let mut user = json!({
        "id":1, "side":0, "x":6, "y":6, "ap":12, "apMax":12,
        "hp":80, "hpMax":100, "fat":35, "fatMax":150, "msk":85, "rsk":85,
        "mdef":20,"rdef":10,"brav":65,"vis":10,"init":105,
        "dMin":40, "dMax":60, "dirM":0.3, "armM":1.0,
        "pAp":4, "pFat":12, "pMaxR":1, "hasSh":true,
        "skSlots":[[sid,n("ap"),n("fat"),n("lo"),n("hi"),0,bits,100,100,30,0]]
    });
    if n("ranged") != 0 {
        user["isRng"] = json!(true);
        user["pMaxR"] = json!(n("hi").max(1));
    }
    let payload = json!({
        "w":18,"h":18,"round":2,"rootId":1,"tq":[1,2,3,4],"corpses":[[6,5,100,40,0]],
        "actors":[user,
            {"id":2,"side":0,"x":5,"y":6,"hp":20,"hpMax":100,"fat":75,"fatMax":100,"ap":9},
            {"id":3,"side":1,"x":6,"y":6+distance,"hp":70,"hpMax":100,"bArm":80,"hArm":50,"ap":9},
            {"id":4,"side":1,"x":7,"y":6+distance,"hp":80,"hpMax":100,"bArm":30,"ap":9}
        ]
    });
    let (b, uid, maps) = parse_live_public_value_with_skill_maps(&payload, 632).unwrap();
    let a = &b.actors[uid];
    let mut actions = Vec::new();
    for c in generate_candidates_unpruned_rs(&b, uid) {
        if c.kind == 0 || maps[uid].resolve_selected_skill_id(a, &c) != sid {
            continue;
        }
        let mut end = b.fast_clone(632);
        let ret = execute_candidate_rs(&mut end, uid, &c, REGIME_DEFAULT);
        let after = &end.actors[uid];
        actions.push(json!([
            c.kind,
            c.slot_idx,
            c.target_uid,
            c.dest_tile,
            ret,
            a.ap - after.ap,
            after.fat - a.fat,
            after.tile - a.tile,
            b.actors[2].hp - end.actors[2].hp,
            b.actors[2].body_arm - end.actors[2].body_arm
        ]));
    }
    json!({"distance":distance, "slot":if a.n_skill_slots>0 {a.skill_slots[0].ssid} else {0}, "matches":actions})
}
