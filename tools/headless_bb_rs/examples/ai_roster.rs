//! Reconcile observed regular and champion actors against the live decoder.
//! Each action starts on its own copy. The four distances are coverage probes,
//! not claims about the game's chosen move or the unit's actual win rate.
use headless_bb_rs::{policy::*, state::*};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

fn main() {
    std::thread::Builder::new()
        .stack_size(32 << 20)
        .spawn(|| {
            for path in std::env::args().skip(1) {
                let v: Value = serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap();
                for (i, row) in v["roster"].as_array().unwrap().iter().enumerate() {
                    eprintln!("case {i} {} v{}", row["path"], row["variant"]);
                    println!("{}", probe(row));
                }
            }
        })
        .unwrap()
        .join()
        .unwrap();
}

fn probe(row: &Value) -> Value {
    let raw = &row["actor"];
    let mut differences = BTreeMap::new();
    let mut result = json!({"path":row["path"],"variant":row["variant"],"key":raw["fh"]["key"]});
    let mut skills = BTreeSet::new();
    let mut tried = BTreeSet::new();
    let mut paid = BTreeSet::new();
    let mut attempts = 0;
    let mut no_result = Vec::new();
    let mut invalid = Vec::new();
    let mut choices = Vec::new();
    let mut clone = json!({
        "w":16,"h":16,"round":1,"tq":[1,2,3,4],"rootId":1,
        "actors":[
        {"id":1,"side":0,"x":6,"y":7,"hp":180,"hpMax":180,"bArm":95,"hArm":75,"ap":9,"msk":80,"mdef":12,"rdef":8,"brav":65,"dMin":35,"dMax":60,"armM":1.1,"pAp":4,"pMaxR":1},
        raw,
        {"id":3,"side":0,"x":7,"y":7,"hp":135,"hpMax":135,"bArm":50,"hArm":25,"ap":9,"msk":62,"rsk":78,"pMinR":2,"pMaxR":6,"isRng":true,"ammo":6,"dMin":45,"dMax":65},
        {"id":4,"side":1,"x":5,"y":6,"hp":40,"hpMax":110,"bArm":40,"hArm":20,"ap":9,"fat":45,"msk":71,"canMelee":true,"brav":55,"dMin":32,"dMax":54} ],
        "tiles":[]});
    let v = &mut clone["actors"][1];
    v["id"] = json!(2);
    v["side"] = json!(1);
    v["x"] = json!(6);
    v["y"] = json!(6);
    if v["mt"].is_object() {
        v["mt"]["st"] = json!([6, 6]);
        v["mt"]["ot"] = json!([6, 6]);
    }
    for d in [1, 2, 4, 6] {
        clone["actors"][0]["y"] = json!(6 + d);
        clone["actors"][2]["y"] = json!(6 + d);
        let (b, _, maps) = parse_live_public_value_with_skill_maps(&clone, 631).unwrap();
        let a = &b.actors[1];
        let named = |c: &CandidateAction| maps[1].resolve_selected_skill_id(a, c);
        if d == 1 {
            // The synthetic ally changes Strength in Numbers. Decode a clean
            // two-unit copy before comparing snapshots to the displayed sheet.
            let mut clean = clone.clone();
            clean["actors"].as_array_mut().unwrap().truncate(2);
            clean["tq"] = json!([1, 2]);
            if raw["sinAdj"].as_i64() == Some(1) {
                clean["actors"]
                    .as_array_mut()
                    .unwrap()
                    .push(clone["actors"][3].clone());
                clean["tq"] = json!([1, 2, 4]);
            }
            let (single, _, _) = parse_live_public_value_with_skill_maps(&clean, 631).unwrap();
            let mut compare = |key: &str, source: &Value, value: Value| {
                if !source.is_null() && *source != value {
                    differences.insert(key.to_owned(), json!([source, value]));
                }
            };
            for (key, value) in [
                ("hp", a.hp),
                ("hpMax", a.hp_max),
                ("bArm", a.body_arm),
                ("hArm", a.head_arm),
                ("bArmMax", a.body_arm_max),
                ("hArmMax", a.head_arm_max),
                ("ap", a.ap),
                ("apMax", a.dynamic_ap_max()),
                ("fatMax", a.fat_max),
                ("dMin", a.dmg_min),
                ("dMax", a.dmg_max),
                ("msk", a.msk),
                ("rsk", a.rsk),
                ("mdef", a.mdef),
                ("rdef", a.rdef),
                ("brav", single.actor_effective_bravery(1).floor() as i16),
                ("mass", a.mass),
                ("shC", a.sh_cond),
            ] {
                compare(key, &raw[key], json!(value));
            }
            compare("resistances", &raw["el"]["raw"], json!(a.elem.raw));
            compare("layers", &raw["el"]["layers"], json!(a.elem.layers));
            compare("weapon_channels", &raw["el"]["bonus"], json!(a.elem.bonus));
            compare("size", &raw["fh"]["size"], json!(a.front_size()));
            compare("riding", &raw["mt"]["on"], json!(u8::from(a.mount.riding)));
            compare("dur", &raw["mt"]["dur"], json!(a.mount.dur));
            compare("saddle", &raw["mt"]["sad"], json!(a.mount.saddle));
            compare(
                "mount_size",
                &raw["mt"]["sz"],
                json!(a.mount.effective_size_value()),
            );
            compare("mount_res", &raw["el"]["mount"], json!(a.elem.mount));
            compare("mount_fat", &raw["mt"]["fatM"], json!(a.mount.fat_max));
            result["base_brav"] = json!(a.brav);
            result["brav"] = json!(single.actor_effective_bravery(1));
            result["slots"] = json!(a.n_skill_slots);
            result["known"] = json!(maps[1]
                .slot_sids
                .iter()
                .filter(|s| !s.is_empty())
                .collect::<Vec<_>>());
            result["ai"] = json!(b.has_own_ai(1));
            result["role"] = json!(a.front.roles);
            result["air"] = json!(a.is_airborne());
            result["undead"] = json!(a.is_undead());
            result["immune_net"] = json!(a.is_giant_net_immune());
            result["mount"] = raw["mt"]["id"].clone();
            result["max_ap"] = json!(a.dynamic_ap_max());
            result["mount_quote"] = json!({"mass":a.mass,"dur":a.mount.dur,"sad":a.mount.saddle,
                "maxFat":a.mount.fat_max,"rec":a.mount.fat_rec,"size":a.front_size(),
                "cost":headless_bb_rs::combat::charge_price(&b,1,false),
                "range":headless_bb_rs::combat::charge_range(a),"air":u8::from(a.is_airborne()),
                "family":format!("{:?}",a.mount.family),"can":headless_bb_rs::combat::can_charge(&b,1,false)});

            result["max_hp"] = json!(a.hp_max);
            result["body"] = json!(a.body_arm_max);
            result["head"] = json!(a.head_arm_max);
            result["primary"] = json!([a.dmg_min, a.dmg_max, a.pri_ap, a.pri_max_r]);
            for x in raw["skSlots"].as_array().into_iter().flatten() {
                if let Some(id) = x[0].as_str() {
                    skills.insert(id.to_string());
                }
            }
        }
        let base = probe_regime_base_action(&b, 1, REGIME_DEFAULT);
        if let Some(c) = base {
            choices.push(json!([d, c.kind, named(&c), c.target_uid, c.dest_tile]));
        }
        let candidates = generate_candidates_unpruned_rs(&b, 1);
        for c in candidates {
            let sid = named(&c);
            let mut copy = b.fast_clone(6301);
            let code = execute_candidate_rs(&mut copy, 1, &c, REGIME_DEFAULT);
            let next = &copy.actors[1];
            attempts += 1;
            if next.ap < 0
                || next.fat < 0
                || (next.alive_on_map() && copy.occ_actor[next.tile as usize] != 1)
            {
                invalid.push(json!([d, c.kind, &sid, code, next.ap, next.fat, next.tile]));
            }
            if c.kind == 0 || sid.is_empty() {
                continue;
            }
            tried.insert(sid.clone());
            if code == 1
                && (next.ap < a.ap
                    || next.fat > a.fat
                    || next.used_skill != a.used_skill
                    || next.tile != a.tile
                    || next.ammo < a.ammo
                    || copy.skill_exec_seq != b.skill_exec_seq)
            {
                paid.insert(sid);
            } else if code == 0 && c.target_uid >= 0 && next.ap == a.ap && next.tile == a.tile {
                no_result.push(json!([d, c.kind, sid, c.target_uid]));
            }
        }
    }
    result["sheet_drift"] = json!(differences);
    result["skills"] = json!(skills);
    result["tried"] = json!(tried);
    result["activity"] = json!(paid);
    result["inactive"] = json!(no_result);
    result["invalid"] = json!(invalid);
    result["attempts"] = json!(attempts);
    result["base"] = json!(choices);
    result
}
