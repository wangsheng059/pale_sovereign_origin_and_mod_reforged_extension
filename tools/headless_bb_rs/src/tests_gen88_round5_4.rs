//! Gen 88 live-input regressions for consumables, Command Link and Bone Breaker.

use crate::combat::*;
use crate::policy::*;
use crate::state::*;
use serde_json::{json, Value};

fn actor(id: i32, side: i32, x: i32, y: i32) -> Value {
    json!({
        "id": id, "side": side, "fac": side + 1, "x": x, "y": y, "hp": 100, "hpMax": 100,
        "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0,
        "fat": 0, "fatMax": 140, "ap": 9, "apMax": 9,
        "msk": 90, "rsk": 70, "mdef": 5, "rdef": 5, "init": 90, "brav": 65,
        "dMin": 40, "dMax": 40, "mor": 3, "pAp": 4, "pMaxR": 1, "turnDone": 0
    })
}

fn payload(actors: Vec<Value>) -> String {
    json!({
        "protocol_version": GEN88_PROTOCOL_VERSION, "w": 16, "h": 16, "round": 2,
        "night": false, "oath": 0, "rootId": 100, "tiles": [],
        "tq": actors.iter().map(|a| a["id"].clone()).collect::<Vec<_>>(), "actors": actors
    })
    .to_string()
}

fn mixed(ap: i16, combo: bool, pinned: bool) -> String {
    let mut a = actor(100, 0, 4, 6);
    a["ap"] = json!(ap);
    a["hp"] = json!(30);
    a["bombs"] = json!(1 | 2 | 4 | 32 | 64);
    a["slingBombs"] = json!(1);
    a["bagBombs"] = json!(2 | 4);
    a["hasCmb"] = json!(true);
    a["cmbAct"] = json!(combo);
    a["skSlots"] = json!([[
        "actives.rf_sling_fire_bomb",
        5,
        25,
        2,
        6,
        0,
        13,
        100,
        0,
        0,
        0
    ]]);
    let mut actors = vec![a, actor(200, 1, 7, 6), actor(300, 1, 8, 6)];
    if pinned {
        actors.push(actor(400, 1, 3, 6));
    }
    payload(actors)
}

fn bomb(b: &FlatBattleState, sub: i16) -> Option<CandidateAction> {
    generate_candidates_unpruned_rs(b, 0)
        .into_iter()
        .find(|c| c.kind == THROW_BOMB_KIND && c.target_uid == sub)
}

fn read_micro_rollout_family(perks_root: &std::path::Path) -> String {
    let dir = perks_root.join("mod_bg_unique_perks/autopilot");
    let mut out = std::fs::read_to_string(dir.join("micro_rollout.nut"))
        .expect("read micro_rollout.nut");
    for sibling in [
        "planb_templates_and_probe.nut",
        "planb_actor_serializer.nut",
        "planb_perks_serializer.nut",
        "planb_board_serializer.nut",
        "planb_gate_and_legal.nut",
        "planb_client_and_hud.nut",
    ] {
        if let Ok(s) = std::fs::read_to_string(dir.join(sibling)) {
            out.push('\n');
            out.push_str(&s);
        }
    }
    out
}

fn read_frontline_family(perks_root: &std::path::Path) -> String {
    let mut out =
        std::fs::read_to_string(perks_root.join("scripts/ai/bgp_autopilot_frontline.nut"))
            .expect("read bgp_autopilot_frontline.nut");
    let dir = perks_root.join("mod_bg_unique_perks/autopilot");
    for sibling in [
        "frontline_planb_atomic_eval.nut",
        "frontline_opening_and_rescue_eval.nut",
        "frontline_stances_and_move_eval.nut",
        "frontline_exec_modes.nut",
    ] {
        if let Ok(s) = std::fs::read_to_string(dir.join(sibling)) {
            out.push('\n');
            out.push_str(&s);
        }
    }
    out
}

#[test]
fn test_r54_mixed_sources_ranges_and_zoc() {
    for pinned in [false, true] {
        let (b, uid, maps) =
            parse_live_public_json_with_skill_maps(&mixed(9, false, pinned), 401).unwrap();
        assert_eq!(uid, 0);
        assert_eq!(bomb(&b, BOMB_SUB_FIRE).is_some(), !pinned);
        let c = bomb(&b, BOMB_SUB_DAZE).expect("hand-thrown bag item at 3 tiles");
        assert_eq!(
            maps[0].resolve_selected_skill_id(&b.actors[0], &c),
            "bag:daze_bomb"
        );
        for (distance, legal) in [(0, false), (1, true), (3, true), (4, false)] {
            let mut s = b.clone();
            let tile = if distance == 0 {
                s.actors[0].tile
            } else if distance == 1 {
                s.map.neighbors[s.actors[0].tile as usize][0]
            } else {
                s.actors[if distance == 3 { 1 } else { 2 }].tile
            };
            assert_eq!(s.map.tile_dist(s.actors[0].tile, tile), distance);
            assert_eq!(
                execute_throw_bomb_rs(&mut s, 0, tile, BOMB_SUB_DAZE),
                legal,
                "distance={distance}, pinned={pinned}"
            );
            assert_eq!(s.actors[0].ap, if legal { 0 } else { 9 });
            assert_eq!(s.actors[0].fat, if legal { 20 } else { 0 });
        }
        let mut s = b.clone();
        let t = s.actors[2].tile;
        assert_eq!(execute_throw_bomb_rs(&mut s, 0, t, BOMB_SUB_FIRE), !pinned);
        if !pinned {
            assert_eq!((s.actors[0].ap, s.actors[0].fat), (4, 25));
        }
    }
}

#[test]
fn test_r54_smoke_self_only_for_hand_and_bag() {
    let (mut b, _, maps) =
        parse_live_public_json_with_skill_maps(&mixed(9, false, true), 402).unwrap();
    let me = b.actors[0].tile;
    let c = bomb(&b, BOMB_SUB_SMOKE).expect("pinned low-HP actor can use bag smoke");
    assert_eq!(c.dest_tile, me);
    assert_eq!(
        maps[0].resolve_selected_skill_id(&b.actors[0], &c),
        "bag:smoke_bomb"
    );
    assert!(execute_throw_bomb_rs(&mut b, 0, me, BOMB_SUB_SMOKE));
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (0, 20));
    for (sid, range_min, range_max, legal) in [
        ("actives.throw_smoke_bomb", 1, 3, true),
        ("actives.rf_sling_smoke_bomb", 2, 6, false),
        ("actives.throw_fire_bomb", 1, 3, false),
    ] {
        let mut a = actor(100, 0, 4, 6);
        a["hp"] = json!(30);
        a["skSlots"] = json!([[sid, 5, 20, range_min, range_max, 0, 9, 100, 0, 0, 0]]);
        let (mut s, _) =
            parse_live_public_json(&payload(vec![a, actor(200, 1, 5, 6)]), 403).unwrap();
        let t = s.actors[0].tile;
        let sub = if sid.contains("smoke") {
            BOMB_SUB_SMOKE
        } else {
            BOMB_SUB_FIRE
        };
        assert_eq!(bomb(&s, sub).is_some(), legal);
        assert_eq!(execute_throw_bomb_rs(&mut s, 0, t, sub), legal);
    }
}

#[test]
fn test_r54_bag_ap_thresholds_and_exact_ids() {
    for combo in [false, true] {
        for swap in [0, 4] {
            let cost = swap + if combo { 4 } else { 5 };
            for ap in [cost - 1, cost] {
                let mut v: Value = serde_json::from_str(&mixed(ap, combo, false)).unwrap();
                v["actors"][0]["cmdCnt"] = json!(if swap == 0 { 3 } else { 0 });
                let (mut b, _, maps) =
                    parse_live_public_json_with_skill_maps(&v.to_string(), 404).unwrap();
                let c = bomb(&b, BOMB_SUB_DAZE);
                assert_eq!(
                    c.is_some(),
                    ap == cost,
                    "combo={combo}, swap={swap}, ap={ap}"
                );
                if let Some(c) = c {
                    assert_eq!(
                        maps[0].resolve_selected_skill_id(&b.actors[0], &c),
                        "bag:daze_bomb"
                    );
                }
                let t = b.actors[1].tile;
                assert_eq!(
                    execute_throw_bomb_rs(&mut b, 0, t, BOMB_SUB_DAZE),
                    ap == cost
                );
                assert_eq!(b.actors[0].ap, if ap == cost { 0 } else { ap });
                assert_eq!(
                    b.actors[0].cmd_swap_spent,
                    u8::from(swap == 0 && ap == cost)
                );
            }
        }
    }
}

#[test]
fn test_r54_frenzy_live_baseline_and_trigger() {
    for stacks in 0..=2u8 {
        let mut a = actor(100, 0, 4, 6);
        a["cmdCnt"] = json!(5);
        a["frzSt"] = json!(stacks);
        a["cultT"] = json!(4);
        let mut v = actor(200, 0, 5, 6);
        v["cmdCnt"] = json!(5);
        v["cultT"] = json!(1);
        let (mut b, _) =
            parse_live_public_json(&payload(vec![a, v, actor(300, 1, 6, 6)]), 405).unwrap();
        assert_eq!(b.actors[0].frenzy_stacks, stacks);
        let expected = 1.0 + 0.1 * f32::from(stacks);
        assert!((b.actors[0].dmg_tot_mult - expected).abs() < 1e-5);
        assert_eq!((b.actors[0].dmg_min, b.actors[0].dmg_max), (40, 40));
        let p = AttackProfile::primary_of(&b.actors[0]);
        assert!((p.dmg_mult - 1.0).abs() < 1e-5);
        apply_direct_hp_damage(&mut b, 2, 1, 75);
        assert_eq!(
            b.actors[0].frenzy_stacks, stacks,
            "25% is not below the threshold"
        );
        apply_direct_hp_damage(&mut b, 2, 1, 1);
        let next = (stacks + 1).min(2);
        assert_eq!(b.actors[0].frenzy_stacks, next);
        assert!((b.actors[0].dmg_tot_mult - (1.0 + 0.1 * f32::from(next))).abs() < 1e-5);
        assert_eq!(b.actors[0].frenzy_pending_ap, 1);
        apply_direct_hp_damage(&mut b, 2, 1, 100);
        assert_eq!(b.actors[0].frenzy_stacks, next);
    }
}

pub(crate) fn blunt_scene() -> FlatBattleState {
    let mut a = actor(100, 0, 4, 6);
    a["dMin"] = json!(9);
    a["dMax"] = json!(9);
    a["dirM"] = json!(0.0);
    let (mut b, _) = parse_live_public_json(&payload(vec![a, actor(200, 1, 5, 6)]), 406).unwrap();
    b.actors[0].flags |= FL_IS_2H;
    b.actors[0].flags2 |= FL2_HAS_MACE_WEP;
    b.actors[0].perks2 |= PERK2_BONE_BREAKER;
    b.actors[1].stun_turns = 2;
    b.actors[1].effects |= EFF_STUNNED;
    b
}

#[test]
fn test_r54_equipped_mixed_slot_sources_and_legacy_masks() {
    // No per-source field in older live packets. Selected slot IDs still distinguish the two.
    for with_mask in [false, true] {
        let mut raw: Value = serde_json::from_str(&mixed(5, false, true)).unwrap();
        let root = &mut raw["actors"][0];
        root["bombs"] = json!(1 | 2 | 4 | 32 | 64);
        root["bagBombs"] = json!(4);
        if !with_mask {
            root.as_object_mut().unwrap().remove("slingBombs");
        }
        root["skSlots"].as_array_mut().unwrap().push(json!([
            "actives.throw_daze_bomb",
            5,
            20,
            1,
            3,
            0,
            9,
            100,
            0,
            0,
            0
        ]));
        let (mut b, _, ids) =
            parse_live_public_json_with_skill_maps(&raw.to_string(), 407).unwrap();
        assert!(bomb(&b, BOMB_SUB_FIRE).is_none());
        let c = bomb(&b, BOMB_SUB_DAZE).unwrap();
        assert_eq!(
            ids[0].resolve_selected_skill_id(&b.actors[0], &c),
            "actives.throw_daze_bomb"
        );
        assert!(execute_throw_bomb_rs(&mut b, 0, c.dest_tile, BOMB_SUB_DAZE));
        assert_eq!((b.actors[0].ap, b.actors[0].fat), (0, 20));
        assert_eq!(b.actors[0].bag_bomb_mask, BOMB_SMOKE);
    }
}

#[test]
fn test_r54_command_link_faction_and_fixed_opening_tally() {
    let mut holder = actor(100, 0, 4, 6);
    let mut deputy = actor(200, 0, 5, 6);
    let mut member = actor(300, 0, 6, 6);
    let mut ally = actor(400, 0, 7, 6);
    let mut late = actor(500, 0, 8, 6);
    for p in [&mut holder, &mut deputy, &mut member, &mut ally] {
        p["cmdCnt"] = json!(5);
    }
    holder["cmdOwnerCnt"] = json!(5);
    deputy["cmdOwnerCnt"] = json!(3);
    ally["fac"] = json!(4);
    ally["cultT"] = json!(5);
    late["cultT"] = json!(4);
    let (mut b, _) = parse_live_public_json(
        &payload(vec![
            holder,
            deputy,
            member,
            ally,
            late,
            actor(600, 1, 9, 6),
        ]),
        408,
    )
    .unwrap();
    apply_direct_hp_damage(&mut b, 5, 2, 110);
    assert_eq!(b.actors[3].frenzy_stacks, 0, "same side, different faction");
    assert_eq!(
        b.actors[4].frenzy_stacks, 1,
        "late company member has no cmdCnt yet"
    );
    assert_eq!(
        b.actors[0].cmd_link_count, 5,
        "ordinary death does not retally weapons"
    );
    apply_direct_hp_damage(&mut b, 5, 0, 110);
    assert_eq!(
        b.actors[4].frenzy_stacks, 2,
        "dying holder still triggers once"
    );
    assert_eq!(b.actors[1].cmd_link_count, 3);
    assert_eq!(b.actors[3].cmd_link_count, 5, "other faction is unchanged");
    apply_direct_hp_damage(&mut b, 5, 1, 110);
    assert_eq!(b.actors[4].frenzy_stacks, 2);
}

#[test]
fn test_r54_bone_breaker_armor_only_spends_attempt_not_injury() {
    let mut b = blunt_scene();
    b.actors[1].body_arm = 300;
    b.actors[1].body_arm_max = 300;
    b.actors[1].head_arm = 300;
    b.actors[1].head_arm_max = 300;
    b.actors[1].blunt_inj_avail = 0x22;
    let mut p = AttackProfile::primary_of(&b.actors[0]);
    p.no_hitchance = true;
    p.dmg_meta = SDMG_KNOWN | SDMG_BLUNT | SDMG_IS_WEAPON;
    assert!(execute_attack(&mut b, 0, 1, &p));
    assert_eq!(b.actors[1].hp, 100);
    assert_eq!(b.actors[1].blunt_inj_avail, 0x22);
    assert_eq!(b.actors[1].injury_count, 0);
    assert_ne!(b.actors[0].bone_breaker_turn_mask & (1 << 1), 0);
}

#[test]
fn test_r54_client_combo_contract() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../rules/perks");
    let m = read_micro_rollout_family(&root);
    let f = read_frontline_family(&root);
    assert!(m.contains("getSkillByID(\"perk.rf_combo\")"));
    assert!(m.contains("combo.m.IsInEffect"));
    assert!(m.contains("planBBagActionAP(sksBag)"));
    assert!(m.contains("slingBombs"));
    assert_eq!(f.matches("planBBagActionAP(sks)").count(), 3);
    assert!(!m.contains("effects.rf_combo") && !f.contains("effects.rf_combo"));
    assert!(f.contains("cmd.SkillID == (\"bag:\" + bKeyB)"));
    assert!(f.contains("bSubB == 2 && dBm == 0"));
}

#[test]
fn test_r54_net_and_disarm_combo_after_swap() {
    for (kind, id, flag) in [(6, "bag:throw_net", "bagNet"), (7, "bag:disarm", "bagWhip")] {
        for combo in [false, true] {
            for swap in [0, 4] {
                let total = swap + if combo { 4 } else { 5 };
                for ap in [total - 1, total] {
                    let mut root = actor(100, 0, 4, 6);
                    root[flag] = json!(true);
                    root["hasCmb"] = json!(true);
                    root["cmbAct"] = json!(combo);
                    root["cmdCnt"] = json!(if swap == 0 { 3 } else { 0 });
                    root["ap"] = json!(ap);
                    let data = payload(vec![root, actor(200, 1, 6, 6)]);
                    let (mut b, _, maps) =
                        parse_live_public_json_with_skill_maps(&data, 409).unwrap();
                    let c = generate_candidates_unpruned_rs(&b, 0)
                        .into_iter()
                        .find(|c| c.kind == kind && c.target_uid == 1);
                    assert_eq!(
                        c.is_some(),
                        ap == total,
                        "{id} combo={combo}, swap={swap}, ap={ap}"
                    );
                    if let Some(c) = c {
                        assert_eq!(maps[0].resolve_selected_skill_id(&b.actors[0], &c), id);
                        assert_eq!(execute_candidate_rs(&mut b, 0, &c, 0), 1);
                        assert_eq!(b.actors[0].ap, 0);
                        assert_eq!(b.actors[0].cmd_swap_spent, u8::from(swap == 0));
                    }
                }
            }
        }
    }
}

#[test]
fn test_r54_same_subtype_winning_slot_controls_source_and_cost() {
    for reverse in [false, true] {
        let mut a = actor(100, 0, 4, 6);
        a["bombs"] = json!(2 | 32);
        a["slingBombs"] = json!(2);
        let mut rows = vec![
            json!([
                "actives.rf_sling_daze_bomb",
                5,
                25,
                2,
                6,
                0,
                13,
                100,
                0,
                0,
                0
            ]),
            json!(["actives.throw_daze_bomb", 4, 20, 1, 3, 0, 9, 100, 0, 0, 0]),
        ];
        if reverse {
            rows.reverse();
        }
        a["skSlots"] = json!(rows);
        let data = payload(vec![
            a,
            actor(200, 1, 7, 6),
            actor(300, 1, 8, 6),
            actor(400, 1, 3, 6),
        ]);
        let (mut b, _, ids) = parse_live_public_json_with_skill_maps(&data, 410).unwrap();
        let c = bomb(&b, BOMB_SUB_DAZE).unwrap();
        assert_eq!(
            ids[0].resolve_selected_skill_id(&b.actors[0], &c),
            "actives.throw_daze_bomb"
        );
        assert!(execute_throw_bomb_rs(&mut b, 0, c.dest_tile, BOMB_SUB_DAZE));
        assert_eq!((b.actors[0].ap, b.actors[0].fat), (5, 20));
    }
}
