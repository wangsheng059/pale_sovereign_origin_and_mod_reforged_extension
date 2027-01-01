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
        if let Some(samples) = document["probes"].as_array() {
            let mut drift = Vec::new();
            for row in samples {
                let mut v = json!({"w":10,"h":10,"round":1,"rootId":1,"tq":[1,2],"actors":row["actors"],"tiles":[]});
                // These probes call onDamageReceived with a specified, already rolled
                // input. Only the attacker-side damage factors have been applied.
                // Keep the defender's actual traits, defenses and body modifiers.
                if row["key"].as_str().unwrap().starts_with("mix") {
                    v["actors"][0]["dmgM"] =
                        json!([1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1.5, 0, 0, 1, 1, 1, 1]);
                }
                let (mut b, _) = parse_live_public_json(&v.to_string(), 63).unwrap();
                let col = row["col"].as_u64().unwrap() as usize;
                let snapshot = |t: &FlatActor| {
                    json!([
                        t.hp,
                        t.body_arm,
                        t.head_arm,
                        t.mount.dur,
                        t.mount.saddle,
                        t.elem.count(col)
                    ])
                };
                let before = snapshot(&b.actors[1]);
                if row["key"].as_str().unwrap().starts_with("mix") {
                    let a = &mut b.actors[0];
                    a.dmg_min = row["in"].as_i64().unwrap() as i16;
                    a.dmg_max = a.dmg_min;
                    a.pri_is_wep = 1;
                    a.head_chance = 0;
                    let p = AttackProfile {
                        min_r: 1,
                        max_r: 1,
                        is_lash: row["head"] == 1,
                        dir_mult: row["pct"].as_f64().unwrap() as f32 / 100.0,
                        arm_mult: 1.0,
                        dmg_mult: 1.0,
                        no_hitchance: true,
                        ap_cost: 4,
                        dmg_meta: SDMG_KNOWN | SDMG_CUTTING | SDMG_IS_WEAPON,
                        ..Default::default()
                    };
                    assert!(execute_attack(&mut b, 0, 1, &p));
                } else {
                    let seq = elements::begin_action(&mut b);
                    elements::deal(
                        &mut b,
                        Some(0),
                        1,
                        col,
                        row["in"].as_f64().unwrap() as f32,
                        row["pct"].as_u64().unwrap() as u8,
                        elements::Mode::Direct,
                        true,
                        true,
                        row["head"] == 1,
                        seq,
                    );
                }
                let after = snapshot(&b.actors[1]);
                if before != row["before"] || after != row["after"] {
                    drift.push(json!({"key":row["key"],"input":before,"before":row["before"],"expected":row["after"],"actual":after}));
                }
            }
            println!("{}", json!({"packets":samples.len(),"drift":drift}));
            assert!(drift.is_empty(), "live damage mismatch");
            continue;
        }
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
        let mut nets = Vec::new();
        let mut taming = Vec::new();
        let mut support = Vec::new();
        let mut front = Vec::new();
        for (i, row) in rows.iter().enumerate() {
            let a = &b.actors[i];
            if let Some(v) = row.get("fh") {
                assert_eq!(json!(a.front_size()), v["size"], "size for {}", v["key"]);
                let names = row["skSlots"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|sk| FrontSkill::from_name(sk[0].as_str()?))
                    .map(|id| {
                        let k = a.find_skill_slot_idx(id as u8).expect(id.data().id);
                        assert_eq!(maps[i].slot_sids[k], id.data().id);
                        assert_eq!(
                            u64::from(a.front.locked[k]),
                            v["cd"][id.data().id].as_u64().unwrap_or(0)
                        );
                        id.data().id
                    })
                    .collect::<Vec<_>>();
                if a.front.thick_mud {
                    assert!(b.field.muddy(a.tile, b.round));
                }
                if row["mt"]["fam"] == "mammoth" {
                    assert_eq!(a.mount.family, MountFamily::Mammoth);
                    assert_eq!(json!(a.mount.mammoth_gear), row["mt"]["mmG"]);
                    assert_eq!(a.mount.charge.ram, [0, 0, 10, 18, 26]);
                    assert!(a.is_giant_net_immune());
                }
                if !names.is_empty() || a.front.thick_mud {
                    front.push(
                        json!({"id":v["key"],"uid":i,"roles":a.front.roles,"actives":names,
                        "mud":a.front.thick_mud,"cd":v["cd"],"states":a.front.duration}),
                    );
                }
            }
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
                    else {a.elem.resist_at(col,b.magic_bonus(i),0,false,a.body_arm>0)}).collect::<Vec<_>>() }));
            }
            if a.alive_on_map() && !a.non_combatant() {
                if a.is_undead() {
                    support.push(json!({"id":row["id"],"idx":i,"ap":a.ap,"apM":a.dynamic_ap_max(),
                        "msk":a.effective_msk(),"def":a.effective_mdef(0),"rdef":a.effective_rdef(0),
                        "init":a.stat_initiative(),"posBy":a.possessor,"posT":a.possessed_turns,"infT":a.infusion_turns,
                        "mult":if a.possessed_turns>0 {a.possessed_received_mult()} else {1.0}}));
                }
                let cs = generate_candidates_unpruned_rs(&b, i);
                if a.skills & SK_THROW_NET != 0 {
                    for j in 0..b.n_actors {
                        let t = &b.actors[j];
                        if t.side == a.side || !t.alive_on_map() { continue; }
                        let hit = net_hitchance_vs_airborne(&b, i, j);
                        nets.push(json!({"uid":i, "target":j, "bag":a.bag_nets, "hc":hit,
                            "available":cs.iter().any(|c| c.kind==THROW_NET_KIND && c.target_uid==j as i16)}));
                    }
                }
                for c in cs {
                    let mut end = b.fast_clone(63);
                    let result = execute_candidate_rs(&mut end, i, &c, REGIME_DEFAULT);
                    let next = &end.actors[i];
                    assert!(next.ap >= 0 && next.fat >= 0, "negative acting resource");
                    if c.kind == TAME_KIND {
                        let ti = c.target_uid as usize;
                        let v = headless_bb_rs::search::extract_public_graph_with_cands(
                            &b, i, Some(&[c]), false,
                        );
                        let odds = (v.cand_feats[18] * 1000.0).round() as i32;
                        assert_eq!(result, 1);
                        assert_eq!(maps[i].resolve_selected_skill_id(a, &c), "actives.companions_tame");
                        assert_eq!(end.corpse_tile[c.dest_tile as usize], b.corpse_tile[c.dest_tile as usize]);
                        taming.push(json!({"uid":i, "target":document["actors"][ti]["id"],
                            "odds":odds, "ap":a.ap-next.ap, "fat":next.fat-a.fat, "captured":!end.actors[ti].alive()}));
                    }
                    if c.kind == FRONTIER_KIND {
                        let slot = c.slot_idx as usize;
                        let id = FrontSkill::from_ssid(a.skill_slots[slot].ssid).unwrap();
                        let sid = maps[i].resolve_selected_skill_id(a, &c);
                        assert_eq!(sid, id.data().id);
                        assert_eq!(result, 1, "failed to execute {sid}");
                        assert_eq!(
                            next.front.locked[slot],
                            id.data().cooldown,
                            "lock for {sid}"
                        );
                        if id == FrontSkill::EagleDive {
                            assert_eq!(next.ammo, a.ammo - 1);
                        }
                        if id == FrontSkill::MountMammothSweep {
                            assert_eq!(next.mount.fat, a.mount.fat + 18);
                        }
                        if id == FrontSkill::ConquerorAwakenGuard
                            && !b.field.seat_limit
                            && end.n_actors > b.n_actors
                        {
                            assert_eq!(end.n_actors, b.n_actors + 2);
                            for g in &end.actors[b.n_actors..end.n_actors] {
                                assert!(
                                    g.alive_on_map()
                                        && g.front.no_raise
                                        && g.ap == 0
                                        && g.is_turn_done == 1
                                );
                            }
                        }
                    }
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
                        "loss":losses,"spares":next.bag_nets,"netInHand":next.has_skill_slot(SSID_THROW_NET),"afterTile":next.tile,"newActors":end.n_actors-b.n_actors,
                        "mountFat":next.mount.fat-a.mount.fat,"ammo":a.ammo-next.ammo}));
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
            json!({"root":uid,"actors":b.n_actors,"sheets":sheets,"front":front,"nets":nets,"taming":taming,"support":support,"forecast":values,"actions":actions})
        );
    }
}
