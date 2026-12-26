//! Unit tests for V4.0 Flight Simulation Rules, Crash Falls, 4-Quadrant Dive/Air Charge,
//! Rollout Flight Policy, and MCTS Candidate/Prior Support (§7.6).

use crate::combat::*;
use crate::hex::{can_aim, has_los, has_los_actors, surrounded_count, zoc_count_at_layer};
use crate::policy::*;
use crate::state::*;
use serde_json::{json, Value};

fn base_unit(id: i64, side: i64, x: i64, y: i64) -> Value {
    json!({
        "id": id,
        "side": side,
        "x": x,
        "y": y,
        "ap": 9,
        "apMax": 9,
        "hp": 120,
        "hpMax": 120,
        "fat": 0,
        "fatMax": 110,
        "fRec": 15,
        "msk": 82,
        "rsk": 78,
        "mdef": 10,
        "rdef": 10,
        "init": 110,
        "brav": 65,
        "vis": 7,
        "bArm": 110,
        "bArmMax": 110,
        "hArm": 110,
        "hArmMax": 110,
        "dMin": 35,
        "dMax": 50,
        "armM": 1.1,
        "dirM": 0.35,
        "mor": 3,
        "pAp": 4,
        "pFat": 10,
        "pMaxR": 1,
        "canMelee": true
    })
}

fn flying_rider_json(
    id: i64,
    side: i64,
    x: i64,
    y: i64,
    mount_id: &str,
    fam: &str,
    tier: i64,
    airborne: bool,
    tko_round: i64,
    dvm: f64,
    grm: f64,
    sz: i64,
) -> Value {
    let mut u = base_unit(id, side, x, y);
    u["bReach"] = json!(sz);
    if airborne {
        // Live airborne effect applies -20 RDef (replacing -10 mounted RDef) and +3 Vision.
        u["rdef"] = json!(-10);
        u["vis"] = json!(10);
    } else {
        u["rdef"] = json!(0);
    }
    u["mt"] = json!({
        "id": mount_id,
        "fam": fam,
        "tier": tier,
        "on": 1,
        "dur": 140,
        "durM": 140,
        "load": 20,
        "fat": 0,
        "fatM": 140,
        "fatR": 14,
        "sh": 40.0,
        "rL": 1.0,
        "fL": 1.0,
        "rch": sz,
        "jolt": -15,
        "wR": 2,
        "pk": 8 | 1,
        "bD": -10,
        "ram": [24, 38],
        "cR": 4,
        "cT": 0,
        "cF": 0,
        "cZ": 0,
        "cTr": 0,
        "cP": 0,
        "cA": 1.10,
        "cAp": 4,
        "cMf": 22,
        "cCd": 2,
        "swA": 4
    });
    u["fl"] = json!({
        "air": if airborne { 1 } else { 0 },
        "tko": tko_round,
        "stl": 0,
        "hov": 16,
        "tkoFat": 12,
        "wng": 0,
        "ffat": 10,
        "ffmax": 145,
        "dvm": dvm,
        "grm": grm,
        "bw": sz,
        "sz": sz
    });
    u
}

fn solo_flyer_json(id: i64, side: i64, x: i64, y: i64, airborne: bool, sz: i64, bw: i64, hov: i64) -> Value {
    let mut u = base_unit(id, side, x, y);
    u["bReach"] = json!(sz);
    u["bArm"] = json!(0);
    u["bArmMax"] = json!(0);
    u["hArm"] = json!(0);
    u["hArmMax"] = json!(0);
    if airborne {
        u["rdef"] = json!(-10);
        u["vis"] = json!(10);
    }
    u["fl"] = json!({
        "air": if airborne { 1 } else { 0 },
        "solo": 1,
        "tko": -1,
        "stl": 0,
        "hov": hov,
        "tkoFat": 14,
        "wng": 0,
        "ffat": 0,
        "ffmax": 110,
        "frec": 18,
        "dvm": 1.15,
        "grm": 0.70,
        "bw": bw,
        "sz": sz
    });
    u
}

fn build_board(round: i64, night: bool, actors: Vec<Value>, tiles: Vec<Value>) -> FlatBattleState {
    let tq: Vec<Value> = actors.iter().map(|a| a["id"].clone()).collect();
    let root_id = actors[0]["id"].as_i64().unwrap_or(1);
    let doc = json!({
        "w": 18,
        "h": 18,
        "round": round,
        "night": night,
        "rootId": root_id,
        "tq": tq,
        "actors": actors,
        "tiles": tiles
    });
    parse_live_public_json(&doc.to_string(), 7).expect("valid flight test board").0
}

#[test]
fn flight_live_json_parsing_breeds_and_marks() {
    let mut eagle = flying_rider_json(10, 0, 4, 5, "golden_eagle", "raptor", 3, true, 1, 1.12, 0.60, 5);
    eagle["isRng"] = json!(true);
    eagle["isBow"] = json!(true);
    eagle["ammo"] = json!(10);
    eagle["pMaxR"] = json!(6);
    eagle["fl"]["canEMark"] = json!(1);
    eagle["fl"]["mTgt"] = json!(20);

    let mut bat = flying_rider_json(11, 0, 4, 7, "cave_bat", "giant_bat", 2, true, -1, 1.00, 0.50, 3);
    bat["vis"] = json!(10);

    let mut gryphon_foe = flying_rider_json(20, 1, 9, 5, "sanctum_gryphon", "gryphon", 4, true, -1, 1.30, 0.75, 9);
    gryphon_foe["fl"]["ffmax"] = json!(177); // Includes +10 sanctum_gryphon bonus
    gryphon_foe["fl"]["eMark"] = json!(1);
    gryphon_foe["fl"]["hBard"] = json!(1);

    let b = build_board(2, true, vec![eagle, bat, gryphon_foe], vec![]);
    assert!(b.actors[0].is_flying_rider() && b.actors[0].is_airborne());
    assert_eq!(b.actors[0].mount.breed, MountBreed::GoldenEagle);
    assert_eq!(b.actors[0].mount.family, MountFamily::Raptor);
    // T3 Raptor grants +1 bow/throw max range (`6 -> 7`).
    assert_eq!(b.actors[0].pri_max_r, 7);
    assert_eq!(b.actors[0].flight.marked_target_uid, 2, "external mTgt=20 resolved to actor uid 2");

    // Cave Bat ignores night vision penalty (`-2` night penalty skipped on night board).
    assert_eq!(b.actors[1].mount.breed, MountBreed::CaveBat);
    assert_eq!(b.actors[1].effective_vision(), 10);

    // Sanctum Gryphon preserves +10 ffmax, giant reach 9, eagle mark, and T4 heavy barding flag.
    assert_eq!(b.actors[2].mount.breed, MountBreed::SanctumGryphon);
    assert_eq!(b.actors[2].mount.fat_max, 177);
    assert_eq!(b.actors[2].base_reach, 9);
    assert!(b.actors[2].flight.is_eagle_marked());
    assert!(b.actors[2].flight.has_heavy_barding());
}

#[test]
fn flight_hitability_cross_layer_melee_aoe_and_air_to_air_elevation() {
    let mut ground_melee = base_unit(1, 0, 5, 5);
    ground_melee["canDis"] = json!(true);
    ground_melee["canAoe"] = json!(true);
    ground_melee["pMaxR"] = json!(3); // Whip reach 3

    let air_foe = solo_flyer_json(2, 1, 5, 6, true, 5, 5, 5);
    let air_ally = solo_flyer_json(3, 0, 6, 5, true, 5, 5, 5);
    let ground_foe = base_unit(4, 1, 6, 6);

    // Put tile (5,6) on elevation level 3 while (6,5) is on level 0: Δlevel = 3!
    let tiles = vec![json!([5, 6, 3, 0, 0, 0, 0])];
    let mut b = build_board(2, false, vec![ground_melee, air_foe, air_ally, ground_foe], tiles);

    // 1. Ground melee (including whip reach 3 and disarm) cannot hit airborne!
    let p_ground = AttackProfile::primary_of(&b.actors[0]);
    assert!(!execute_attack(&mut b, 0, 1, &p_ground), "ground melee/whip must not hit airborne");
    let mut p_disarm = p_ground;
    p_disarm.is_disarm = true;
    assert!(!execute_attack(&mut b, 0, 1, &p_disarm), "ground whip disarm must not hit airborne");

    // 2. Airborne melee cannot hit ground!
    let p_air = AttackProfile::primary_of(&b.actors[2]);
    assert!(!execute_attack(&mut b, 2, 3, &p_air), "airborne melee must not hit ground");

    // 3. Ground melee AoE evaluation skips airborne units!
    let (arc, na) = aoe_swing_tiles(&b.map, b.actors[0].tile, b.actors[3].tile);
    let (foes_ground_layer, _, _, _) = eval_aoe_tiles_layer(&b, 0, &arc[..na], Some(false));
    assert_eq!(foes_ground_layer, 1, "ground swing hits only the 1 grounded foe, not the airborne foe");

    // 4. Air-to-air melee succeeds across Δlevel = 3 WITH ZERO elevation hit bonus/penalty!
    let hc_uphill_3 = calc_hitchance(&b, 2, 1, &p_air); // level 0 -> level 3
    let hc_downhill_3 = calc_hitchance(&b, 1, 2, &AttackProfile::primary_of(&b.actors[1])); // level 3 -> level 0
    // Flatten level of (5,6) to 0 and confirm air-to-air hit chance is bit-for-bit identical!
    let b_flat = build_board(
        2,
        false,
        vec![
            base_unit(1, 0, 5, 5),
            solo_flyer_json(2, 1, 5, 6, true, 5, 5, 5),
            solo_flyer_json(3, 0, 6, 5, true, 5, 5, 5),
            base_unit(4, 1, 6, 6),
        ],
        vec![],
    );
    assert_eq!(hc_uphill_3, calc_hitchance(&b_flat, 2, 1, &p_air), "no uphill melee penalty air-to-air");
    assert_eq!(
        hc_downhill_3,
        calc_hitchance(&b_flat, 1, 2, &AttackProfile::primary_of(&b_flat.actors[1])),
        "no downhill melee bonus air-to-air"
    );
    assert!(execute_attack(&mut b, 2, 1, &p_air), "air-to-air melee allowed at Δlevel = 3");
}

#[test]
fn flight_spells_and_thrown_items_layer_rules() {
    let mut gunner = base_unit(1, 0, 5, 5);
    gunner["isRng"] = json!(true);
    gunner["hasFA"] = json!(true);
    gunner["isLoad"] = json!(true);
    gunner["ammo"] = json!(5);
    gunner["skSlots"] = json!([
        ["actives.fire_handgonne", 3, 12, 1, 3, 0, 15],
        ["actives.pale_arrow_rain", 5, 20, 2, 7, 0, 15]
    ]);
    gunner["bombs"] = json!(0x3F);

    let g_foe1 = base_unit(2, 1, 5, 7);
    let air_foe = solo_flyer_json(3, 1, 6, 7, true, 5, 5, 5);
    let mut g_foe2 = base_unit(4, 1, 6, 8);
    g_foe2["isUd"] = json!(true);
    let mut air_undead = solo_flyer_json(5, 1, 6, 6, true, 5, 5, 5);
    air_undead["isUd"] = json!(true);

    // 1. Handgonne aimed at ground tile (5,7) hits ground layer ONLY, sparing airborne flyers in the cone!
    {
        let mut b = build_board(2, false, vec![gunner.clone(), g_foe1.clone(), air_foe.clone(), g_foe2.clone(), air_undead.clone()], vec![]);
        b.actors[0].skills |= SK_FIRE_HANDGONNE;
        b.actors[0].flags |= FL_IS_LOADED;
        let aim_t = b.actors[1].tile;
        let cand = CandidateAction::with_slot(FIRE_HANDGONNE_KIND, 0, aim_t, 1, 95);
        let hp_air_before = (b.actors[2].hp, b.actors[4].hp);
        execute_candidate_rs(&mut b, 0, &cand, REGIME_DEFAULT);
        assert_eq!((b.actors[2].hp, b.actors[4].hp), hp_air_before, "ground-aimed handgonne must not hit airborne units");
    }

    // 2. Flashbang (`BOMB_SUB_DAZE`) hits airborne flyer and dazes WITHOUT grounding/crashing!
    {
        let mut b = build_board(2, false, vec![gunner.clone(), g_foe1.clone(), air_foe.clone(), g_foe2.clone()], vec![]);
        let t_air = b.actors[2].tile;
        assert!(execute_throw_bomb_rs(&mut b, 0, t_air, BOMB_SUB_DAZE));
        assert!(b.actors[2].is_airborne(), "flashbang must not crash airborne flyer");
        assert!(b.actors[2].daze_turns > 0 || (b.actors[2].effects & EFF_DAZED) != 0);
    }

    // 3. Holy Water (`BOMB_SUB_HOLY`) thrown directly at airborne undead (6,6) hits ONLY that tile without splashing onto adjacent ground undead!
    {
        let mut g_und_adj = base_unit(6, 1, 5, 6);
        g_und_adj["isUd"] = json!(true);
        let mut b = build_board(
            2,
            false,
            vec![gunner.clone(), g_foe1.clone(), air_foe.clone(), g_foe2.clone(), air_undead.clone(), g_und_adj],
            vec![],
        );
        let t_air_und = b.actors[4].tile;
        let g_hp_before = b.actors[5].hp;
        assert!(execute_throw_bomb_rs(&mut b, 0, t_air_und, BOMB_SUB_HOLY));
        assert!(b.actors[4].hp < 120, "direct holy water hits airborne undead");
        assert_eq!(b.actors[5].hp, g_hp_before, "airborne flask hit must not splash onto adjacent ground undead");
    }

    // 4. Fire Bomb (`BOMB_SUB_FIRE`) cannot target an airborne tile and ground fire spares airborne flyers!
    {
        let mut b = build_board(2, false, vec![gunner.clone(), g_foe1.clone(), air_foe.clone()], vec![]);
        let t_air = b.actors[2].tile;
        let t_gnd = b.actors[1].tile;
        assert!(!execute_throw_bomb_rs(&mut b, 0, t_air, BOMB_SUB_FIRE), "fire bomb must reject airborne target tile");
        assert!(execute_throw_bomb_rs(&mut b, 0, t_gnd, BOMB_SUB_FIRE));
        assert_eq!(b.actors[2].hp, 120, "ground fire bomb splash must not burn airborne neighbor");
    }

    // 5. Arrow Rain (`PALE_ARROW_RAIN_KIND`) hits BOTH ground and airborne foes in the 7-hex cluster!
    {
        let mut b = build_board(2, false, vec![gunner.clone(), g_foe1.clone(), air_foe.clone()], vec![]);
        b.actors[0].rsk = 200;
        b.rng = FastRng::new(42);
        let center_t = b.actors[1].tile;
        let cand = CandidateAction::with_slot(PALE_ARROW_RAIN_KIND, 1, center_t, 1, 95);
        execute_candidate_rs(&mut b, 0, &cand, REGIME_DEFAULT);
        assert!(
            b.actors[1].hp < 120 || b.actors[1].body_arm < 110 || b.actors[1].head_arm < 110,
            "arrow rain hits ground target"
        );
        assert!(b.actors[2].hp < 120, "arrow rain also hits airborne neighbor in cluster");
    }
}

#[test]
fn flight_ranged_rdef_los_cover_high_angle_and_raptor_modifiers() {
    let mut archer = base_unit(1, 0, 4, 5);
    archer["isRng"] = json!(true);
    archer["isBow"] = json!(true);
    archer["ammo"] = json!(10);
    archer["pMaxR"] = json!(7);
    archer["rsk"] = json!(80);

    let blocker = base_unit(2, 1, 5, 5);
    let mut flyer_tgt = flying_rider_json(3, 1, 8, 5, "golden_eagle", "raptor", 3, false, -1, 1.12, 0.60, 5);
    flyer_tgt["rdef"] = json!(10); // Grounded RDef = +10 (already includes -10 mounted)
    let tiles = vec![json!([6, 5, 3, 0, 1, 1, 0])];

    let mut b = build_board(2, false, vec![archer, blocker, flyer_tgt], tiles);
    let t_shooter = b.actors[0].tile;
    let t_target = b.actors[2].tile;

    assert!(!has_los(&b.map, t_shooter, t_target));
    assert!(!has_los_actors(&b, 0, t_shooter, 2, t_target));
    let rdef_grounded = b.actors[2].rdef;

    // Transition target to airborne via `set_airborne(&mut b, 2, true)`:
    // Replaces -10 mounted RDef with -20 airborne RDef (net delta = -10, NEVER -30!).
    set_airborne(&mut b, 2, true);
    assert_eq!(b.actors[2].rdef, rdef_grounded - 10, "airborne replaces -10 mounted RDef with -20 total, never -30");
    assert!(has_los_actors(&b, 0, t_shooter, 2, t_target), "airborne target ignores terrain/obstacle LOS blocks");
    assert!(can_aim(&b, 0, t_shooter, t_target));
    assert_eq!(find_ranged_cover_blocker(&b, 0, 2), None, "shots against airborne target have zero cover/obstruction penalty");

    // Settle back to ground restores exact original RDef!
    set_airborne(&mut b, 2, false);
    assert_eq!(b.actors[2].rdef, rdef_grounded, "landing restores -10 mounted RDef");

    // High-angle shot (+5 air-to-ground) & Raptor rider (+5% bow/throw damage, -15 airborne move jolt vs -20 grounded move jolt, NO second +5 hit!):
    let mut gryphon_archer = flying_rider_json(10, 0, 4, 5, "sanctum_gryphon", "gryphon", 4, true, -1, 1.30, 0.75, 9);
    gryphon_archer["isRng"] = json!(true);
    gryphon_archer["isBow"] = json!(true);
    gryphon_archer["ammo"] = json!(10);
    gryphon_archer["pMaxR"] = json!(7);

    let mut raptor_archer = flying_rider_json(11, 0, 4, 6, "golden_eagle", "raptor", 3, true, -1, 1.12, 0.60, 5);
    raptor_archer["isRng"] = json!(true);
    raptor_archer["isBow"] = json!(true);
    raptor_archer["ammo"] = json!(10);
    raptor_archer["pMaxR"] = json!(7);

    let dummy_ground = base_unit(20, 1, 8, 5);
    let dummy_ground2 = base_unit(21, 1, 8, 6);
    let mut b2 = build_board(2, false, vec![gryphon_archer, raptor_archer, dummy_ground, dummy_ground2], vec![]);
    let p_gryph = AttackProfile::primary_of(&b2.actors[0]);
    let p_rapt = AttackProfile::primary_of(&b2.actors[1]);

    let hc_gryph_still = calc_hitchance(&b2, 0, 2, &p_gryph);
    let hc_rapt_still = calc_hitchance(&b2, 1, 3, &p_rapt);
    assert_eq!(hc_gryph_still, hc_rapt_still, "Raptor must not stack a second +5 hit bonus on top of +5 high-angle");

    let (dmg_gryph, _) = expected_damage_against(&b2, 0, 2, &p_gryph);
    let (dmg_rapt, _) = expected_damage_against(&b2, 1, 3, &p_rapt);
    assert!(dmg_rapt > dmg_gryph * 1.03, "Raptor bow/throw gets +5% damage bonus ({dmg_rapt} vs {dmg_gryph})");

    b2.actors[1].mount.moved = true;
    let [jolt_air, _] = b2.actors[1].mount.shot_modifiers_for_layer(true);
    let [jolt_gnd, _] = b2.actors[1].mount.shot_modifiers_for_layer(false);
    assert_eq!(jolt_air as i32, -15, "Raptor airborne move jolt is -15");
    assert_eq!(jolt_gnd as i32, -20, "Raptor grounded move jolt is -20");
}

#[test]
fn flight_wingspan_exposure_bypasses_rider_armor_and_respects_skeletal_fire_holy() {
    let mut heavy_gryphon = flying_rider_json(1, 1, 8, 5, "royal_gryphon", "gryphon", 4, true, -1, 1.30, 0.75, 9);
    heavy_gryphon["hasBF"] = json!(true);
    heavy_gryphon["bArm"] = json!(300);
    heavy_gryphon["bArmMax"] = json!(300);
    heavy_gryphon["hArm"] = json!(300);
    heavy_gryphon["hArmMax"] = json!(300);
    heavy_gryphon["mt"]["dur"] = json!(155);
    heavy_gryphon["mt"]["durM"] = json!(155);
    heavy_gryphon["mt"]["sad"] = json!(84);

    let mut warbow = base_unit(2, 0, 4, 5);
    warbow["isRng"] = json!(true);
    warbow["isBow"] = json!(true);
    warbow["ammo"] = json!(30);
    warbow["rsk"] = json!(250);
    warbow["headC"] = json!(0);
    warbow["dMin"] = json!(60);
    warbow["dMax"] = json!(60);
    warbow["armM"] = json!(0.60);
    warbow["dirM"] = json!(0.35);
    warbow["pMaxR"] = json!(7);

    let mut b = build_board(2, false, vec![warbow, heavy_gryphon], vec![]);
    let p_bow = AttackProfile::primary_of(&b.actors[0]);
    let mut shots_to_wing_inj = 0;
    while !b.actors[1].flight.has_wing_injury() && shots_to_wing_inj < 25 {
        b.actors[0].ap = 9;
        b.actors[0].fat = 0;
        b.actors[0].ammo = 30;
        assert!(execute_attack(&mut b, 0, 1, &p_bow));
        shots_to_wing_inj += 1;
    }
    assert!(
        (7..=14).contains(&shots_to_wing_inj),
        "T4 Gryphon with 300-armor rider must enter <=35% wing injury in ~11 Warbow shots (got {shots_to_wing_inj})"
    );
    assert!(b.actors[1].hp > 80, "300-armor Battle Forged rider stayed well-protected while Wingspan Exposure injured mount");

    // Skeletal piercing resistance (-66% => loss_mult 0.33) vs 1.5x fire vulnerability in `split`:
    let out_pierce = crate::state::split(&SplitInput {
        hp: 0,
        wear: 20,
        raw_hp: 0,
        raw_wear: 20,
        share: 40.0,
        durability: 140,
        saddle: 0,
        direct: 0.40,
        kind: HitKind::Normal,
        loss_mult: 0.33,
        wing_floor: 24,
    });
    let out_fire = crate::state::split(&SplitInput {
        hp: 0,
        wear: 20,
        raw_hp: 0,
        raw_wear: 20,
        share: 40.0,
        durability: 140,
        saddle: 0,
        direct: 0.40,
        kind: HitKind::Normal,
        loss_mult: 1.50,
        wing_floor: 24,
    });
    assert!(
        out_pierce.durability_loss <= 9,
        "skeletal -66% piercing resist cuts 24 wing_floor to ~8 (got {})",
        out_pierce.durability_loss
    );
    assert!(
        out_fire.durability_loss >= 35,
        "1.5x fire vulnerability amplifies 24 wing_floor to 36 (got {})",
        out_fire.durability_loss
    );
}

#[test]
fn flight_reachability_matches_public_search_when_all_units_are_visible() {
    // Alternate posture and budgets on the same worker to catch stale reachability.
    for airborne in [true, false, true] {
        let b = build_board(2, false, vec![
            base_unit(1, 0, 5, 5),
            flying_rider_json(2, 0, 5, 6, "golden_eagle", "raptor", 3, airborne, 1, 1.12, 0.60, 5),
            solo_flyer_json(3, 0, 6, 5, !airborne, 5, 5, 5),
            solo_flyer_json(4, 1, 5, 7, true, 5, 5, 5),
            base_unit(5, 1, 7, 5),
        ], vec![json!([6, 6, 2, 0, 0, 0, 0])]);
        assert_eq!(b.actors[1].is_airborne(), airborne);
        let view = PublicBoardView::from_state(&b);
        for uid in 0..3 {
            for ap in [9, 1, 6, 2, 9] {
                let fast = crate::hex::compute_reachable(&b, uid, ap);
                let reference = crate::hex::compute_reachable_view(&view, uid, ap);
                assert_eq!(fast.n_reach, reference.n_reach);
                assert_eq!(fast.reachable, reference.reachable);
                assert_eq!(fast.best_ap, reference.best_ap);
                assert_eq!(fast.best_fat, reference.best_fat);
                assert_eq!(fast.best_steps, reference.best_steps);
            }
        }
    }
}

#[test]
fn flight_positioning_zoc_surround_and_pass_under_with_ground_oa() {
    let g_walker = base_unit(1, 0, 5, 5);
    let air_foe = solo_flyer_json(2, 1, 5, 6, true, 5, 5, 5);
    let air_ally = solo_flyer_json(3, 0, 5, 7, true, 5, 5, 5);
    let g_foe_zoc = base_unit(4, 1, 6, 5);

    let mut b = build_board(2, false, vec![g_walker, air_foe, air_ally, g_foe_zoc], vec![]);
    let t_55 = b.actors[0].tile;
    let t_56 = b.actors[1].tile;

    assert_eq!(zoc_count_at_layer(&b, t_55, 0, false), 1, "only ground enemy exerts ground ZoC");
    assert_eq!(zoc_count_at_layer(&b, b.actors[2].tile, 0, true), 1, "airborne foe exerts air-to-air ZoC on airborne ally");
    {
        let b_surr = build_board(
            2,
            false,
            vec![
                base_unit(1, 0, 5, 5),
                solo_flyer_json(2, 0, 6, 4, true, 5, 5, 5),
                base_unit(3, 1, 6, 5),
            ],
            vec![],
        );
        assert_eq!(surrounded_count(&b_surr, 2), 1, "adjacent airborne ally at (6,4) must not surround ground foe at (6,5)");
        let mut b_surr_landed = b_surr;
        set_airborne(&mut b_surr_landed, 1, false);
        assert_eq!(surrounded_count(&b_surr_landed, 2), 2, "once landed, both ground units at (5,5) and (6,4) surround (6,5)");
    }

    let plans = find_pass_under_plans(&b, 0);
    let t_58 = (5 * 18 + 8) as i16;
    assert!(
        plans.iter().any(|&(dt, ap, _, steps)| dt == t_58 && steps == 3 && ap == 6),
        "must find 3-step (6 AP) pass-under across 2 airborne units onto (5,8), got {plans:?}"
    );
    assert!(!plans.iter().any(|&(dt, _, _, _)| dt == t_56), "cannot terminate pass-under on occupied airborne tile");

    b.actors[3].msk = 220;
    b.rng = FastRng::new(42);
    let hp_before = b.actors[0].hp + b.actors[0].body_arm + b.actors[0].head_arm;
    assert!(execute_pass_under(&mut b, 0, t_58));
    let hp_after = b.actors[0].hp + b.actors[0].body_arm + b.actors[0].head_arm;
    assert_eq!(b.actors[0].tile, t_58, "walker moved under 2 airborne units to (5,8)");
    assert!(hp_after < hp_before, "leaving ground ZoC of enemy 3 during pass-under must trigger ground OA");

    let air3 = solo_flyer_json(5, 1, 5, 8, true, 5, 5, 5);
    let b3 = build_board(
        2,
        false,
        vec![base_unit(1, 0, 5, 5), solo_flyer_json(2, 1, 5, 6, true, 5, 5, 5), solo_flyer_json(3, 0, 5, 7, true, 5, 5, 5), air3],
        vec![],
    );
    let t_59 = (5 * 18 + 9) as i16;
    assert!(
        !find_pass_under_plans(&b3, 0).iter().any(|&(dt, _, _, _)| dt == t_59),
        "must reject passing under 3 consecutive airborne units"
    );
}

#[test]
fn flight_turn_lifecycle_rider_upkeep_recover_exhaustion_solo_never_exhausts_and_anti_kite() {
    let mut rider = flying_rider_json(1, 0, 5, 5, "golden_eagle", "raptor", 3, true, 1, 1.12, 0.60, 5);
    rider["fat"] = json!(60);
    rider["canRec"] = json!(true);
    rider["fl"]["hov"] = json!(18);
    rider["fl"]["ffat"] = json!(40);
    rider["fl"]["ffmax"] = json!(100);
    let foe = base_unit(2, 1, 10, 5);

    let mut b = build_board(1, false, vec![rider, foe], vec![]);
    assert!(!can_land(&b, 0), "2-turn land lock blocks landing on takeoff round 1");
    b.round = 2;
    assert!(!can_land(&b, 0), "2-turn land lock blocks landing on round 2 (1 + 2 = 3)");
    b.round = 3;
    assert!(can_land(&b, 0), "active landing unlocks on round 3");

    assert!(on_actor_turn_start(&mut b, 0));
    assert_eq!(b.actors[0].mount.fat, 58, "0 natural mount recovery aloft + 18 hover upkeep");
    b.actors[0].wait_spent = 1;
    assert!(on_actor_turn_start(&mut b, 0));
    assert_eq!(b.actors[0].mount.fat, 58, "Wait resume must not double-charge hover upkeep");

    b.actors[0].ap = 9;
    b.actors[0].tiles_moved = 0;
    b.actors[0].used_skill = 0;
    b.actors[0].fat = 50;
    assert!(can_use_recover(&b.actors[0]));
    execute_recover(&mut b.actors[0]);
    assert_eq!(b.actors[0].fat, 25, "rider fatigue halved by Recover");
    assert_eq!(b.actors[0].mount.fat, 58, "mount fatigue untouched by Recover while airborne");

    b.round = 4;
    b.actors[0].wait_spent = 0;
    b.actors[0].mount.fat = 90;
    assert!(on_actor_turn_start(&mut b, 0));
    assert!(!b.actors[0].is_airborne(), "unable to pay hover upkeep triggers forced landing");
    assert_eq!(b.actors[0].mount.fat, 100);
    assert_eq!(b.actors[0].ap, 7, "-2 AP on forced-landing turn (9 -> 7)");
    assert!(!can_take_off(&b, 0), "2T stance lock blocks immediate re-takeoff");
    on_actor_turn_end(&mut b, 0);
    b.round = 5;
    assert!(on_actor_turn_start(&mut b, 0));
    assert_eq!(b.actors[0].ap, 7, "-2 AP persists on the 2nd turn of forced landing");
    on_actor_turn_end(&mut b, 0);
    b.round = 6;
    assert!(on_actor_turn_start(&mut b, 0));
    assert_eq!(b.actors[0].ap, 9, "forced-landing AP penalty clears on 3rd turn");

    let mut solo = solo_flyer_json(10, 1, 5, 5, true, 5, 19, 24);
    solo["fat"] = json!(110);
    solo["fatMax"] = json!(110);
    solo["canRec"] = json!(true);
    solo["fl"]["noMel"] = json!(2);
    let target = base_unit(11, 0, 5, 8);
    let mut bs = build_board(3, false, vec![solo, target], vec![]);
    assert!(on_actor_turn_start(&mut bs, 0));
    assert!(bs.actors[0].is_airborne(), "solo flyer NEVER triggers exhaustion forced landing even at 110/110 fatigue");
    assert!(!can_use_recover(&bs.actors[0]), "solo flyer cannot use Recover while airborne");
    let code = step_flyer(&mut bs, 0);
    assert_ne!(code, Some(2), "solo flyer never Waits");
    assert!(
        !bs.actors[0].is_airborne() || bs.map.tile_dist(bs.actors[0].tile, bs.actors[1].tile) <= 1,
        "3rd-turn anti-kite rule must force solo flyer to dive/land-engage"
    );

    let mut wyv = flying_rider_json(20, 0, 5, 5, "wild_wyvern_mount", "wyvern", 3, true, -1, 1.20, 0.68, 9);
    wyv["mt"]["dur"] = json!(60);
    wyv["mt"]["durM"] = json!(140);
    let mut bw = build_board(3, false, vec![wyv, base_unit(21, 1, 9, 5)], vec![]);
    assert!(!bw.actors[0].flight.has_wing_injury(), "60/140 (>35%) starts without wing injury");
    let base_hov = bw.actors[0].flight.effective_hover_fat();
    bw.actors[0].mount.dur = 49;
    check_wing_injury(&mut bw, 0);
    assert!(bw.actors[0].flight.has_wing_injury(), "49/140 (35%) triggers wing injury");
    assert_eq!(bw.actors[0].flight.effective_hover_fat(), base_hov + 5, "wing injury adds +5 hover fatigue");
    assert!(execute_land(&mut bw, 0));
    bw.round = 10;
    assert!(!can_take_off(&bw, 0), "wing-injured flyer cannot take off once grounded");
}

#[test]
fn flight_crash_falls_nets_giant_immunity_anti_double_dismount_stuns_sleep_and_mount_death() {
    let mut netter = base_unit(1, 0, 5, 5);
    netter["canNet"] = json!(true);
    netter["rsk"] = json!(220);

    let mut eagle_fragile = flying_rider_json(2, 1, 5, 7, "golden_eagle", "raptor", 3, true, -1, 1.12, 0.60, 5);
    eagle_fragile["hp"] = json!(100);
    eagle_fragile["bArm"] = json!(250);
    eagle_fragile["hArm"] = json!(250);
    eagle_fragile["mt"]["load"] = json!(30);
    eagle_fragile["mt"]["dur"] = json!(15);
    eagle_fragile["mt"]["sad"] = json!(120);

    let gryphon_giant = flying_rider_json(3, 1, 6, 6, "royal_gryphon", "gryphon", 4, true, -1, 1.30, 0.75, 9);

    let mut b = build_board(2, false, vec![netter, eagle_fragile, gryphon_giant], vec![]);
    assert!(can_net_target(&b.actors[1]), "size 5 eagle is nettable");
    assert!(!can_net_target(&b.actors[2]), "size 9 gryphon is immune to throw_net and mount_web");

    assert!(resolve_net_or_web_hit(&mut b, 0, 1, false), "ranged net hits airborne eagle");
    assert!(!b.actors[1].is_airborne() && b.actors[1].is_rooted(), "net forces landing + root");
    assert!(!b.actors[1].mount.riding, "15-dur mount died from its 23-dmg fall share");
    assert_eq!(b.actors[1].body_arm, 250, "crash fall bypasses rider armor completely");
    assert_eq!(
        b.actors[1].hp,
        100 - 22,
        "rider takes ONLY its 50% share (floor(45 * 0.50) = 22) with anti-double-dismount preventing a second 45-dmg fall!"
    );

    on_kraken_ensnare_flyer(&mut b, 0, 2);
    assert!(!b.actors[2].is_airborne(), "Kraken ensnare pulls down even size-9 Gryphon");
    assert!(b.actors[2].hp < 120 && b.actors[2].mount.dur < 140);

    let mut garg = solo_flyer_json(10, 1, 5, 6, true, 5, 19, 24);
    garg["hp"] = json!(100);
    garg["fl"]["obsP"] = json!(1);
    let mut bg = build_board(2, false, vec![base_unit(9, 0, 5, 5), garg], vec![]);
    bg.actors[0].rsk = 220;
    assert!(resolve_net_or_web_hit(&mut bg, 0, 1, false));
    assert_eq!(bg.actors[1].hp, 100 - 49, "Gargoyle obsidian plate reduces 62 solo fall by 20% to 49");

    let mut sleeper = flying_rider_json(20, 0, 5, 5, "golden_eagle", "raptor", 3, true, -1, 1.12, 0.60, 5);
    sleeper["hp"] = json!(100);
    sleeper["mt"]["load"] = json!(20); // Full = 30 + 10 = 40 -> 50% Full = 20 -> 10 rider / 10 mount
    let mut b_slp = build_board(2, false, vec![sleeper, base_unit(21, 1, 8, 5)], vec![]);
    b_slp.actors[0].effects |= EFF_SLEEPING;
    on_sleep_applied_to_flyer(&mut b_slp, Some(1), 0);
    assert!(!b_slp.actors[0].is_airborne(), "Alp sleep forces crash landing");
    assert_eq!(b_slp.actors[0].hp, 90, "rider takes 25% Full (10 of 40)");
    assert_eq!(b_slp.actors[0].mount.dur, 130, "mount takes 25% Full (10 of 40)");
    assert!(b_slp.actors[0].is_sleeping(), "crash damage must NOT wake sleeping unit");

    let mut r_head = flying_rider_json(30, 0, 5, 5, "golden_eagle", "raptor", 3, true, -1, 1.12, 0.60, 5);
    r_head["hp"] = json!(100);
    r_head["mt"]["load"] = json!(20);
    r_head["fl"]["canEMark"] = json!(1);
    let mut r_body = r_head.clone();
    r_body["id"] = json!(31);
    r_body["x"] = json!(6);
    let mut b_st = build_board(3, false, vec![r_head, r_body, solo_flyer_json(32, 1, 5, 6, true, 5, 5, 5)], vec![]);

    b_st.stun_part(0, 1, true);
    assert!(b_st.actors[0].is_airborne(), "head stun keeps rider airborne");
    assert!(b_st.actors[0].flight.is_rider_stunned_aloft() && (b_st.actors[0].effects & EFF_STUNNED) == 0);
    assert_eq!(b_st.actors[0].hp, 100);
    assert_eq!(step_flyer(&mut b_st, 0), Some(1));
    assert!(b_st.actors[2].flight.is_eagle_marked(), "mount Eagle Mark still works while rider is head-stunned aloft");
    assert!(execute_land(&mut b_st, 0));
    assert!(
        (b_st.actors[0].effects & EFF_STUNNED) != 0
            && !b_st.actors[0].flight.is_rider_stunned_aloft()
            && b_st.actors[0].ap == 0,
        "landing converts rsa to standard EFF_STUNNED and clears AP"
    );

    b_st.stun_part(1, 1, false);
    assert!(!b_st.actors[1].is_airborne() && b_st.actors[1].is_stunned());
    assert_eq!(b_st.actors[1].hp, 90);
    assert_eq!(b_st.actors[1].mount.dur, 130);

    let mut r_md = flying_rider_json(40, 0, 5, 5, "golden_eagle", "raptor", 3, true, -1, 1.12, 0.60, 5);
    r_md["hp"] = json!(100);
    r_md["bArm"] = json!(200);
    r_md["mt"]["load"] = json!(20);
    let mut b_md = build_board(3, false, vec![r_md, base_unit(41, 1, 8, 5)], vec![]);
    apply_aerial_mount_death_fall(&mut b_md, 0);
    assert!(!b_md.actors[0].is_airborne());
    assert_eq!(b_md.actors[0].hp, 60, "mount destroyed aloft deals 100% Full (40) to rider");
}

#[test]
fn flight_four_quadrant_dive_and_airborne_charge_spearwall_and_brace() {
    let mut horse_rider = flying_rider_json(1, 0, 5, 5, "warhorse", "horse", 3, false, -1, 1.0, 1.0, 7);
    horse_rider["fl"] = json!(null);
    let air_foe = solo_flyer_json(2, 1, 5, 8, true, 5, 5, 5);
    let b_q1 = build_board(2, false, vec![horse_rider, air_foe], vec![]);
    assert!(best_charge(&b_q1, 0, 1, false).is_none(), "Q1 ground->air charge must be illegal");

    let grounded_eagle = flying_rider_json(1, 0, 5, 5, "golden_eagle", "raptor", 3, false, -1, 1.12, 0.60, 5);
    let air_mid = solo_flyer_json(2, 1, 5, 6, true, 5, 5, 5);
    let g_target_near = base_unit(3, 1, 5, 8);
    let g_target_far = base_unit(4, 1, 5, 10);
    let b_q2 = build_board(2, false, vec![grounded_eagle, air_mid, g_target_near, g_target_far], vec![]);
    let plan_q2 = best_charge(&b_q2, 0, 2, false).expect("Q2 ground charge passes under airborne midpoint (5,6)");
    assert_eq!(plan_q2.mode, ChargeMode::Ground);
    assert!(best_charge(&b_q2, 0, 3, false).is_none(), "grounded flying mount capped at 3 tiles");

    let mut gryph_diver = flying_rider_json(10, 0, 5, 5, "royal_gryphon", "gryphon", 4, true, 2, 1.30, 0.75, 9);
    gryph_diver["fl"]["hBard"] = json!(1);
    let g_victim = base_unit(11, 1, 5, 8);
    let g_too_far = base_unit(12, 1, 5, 10);
    let rock_tiles = vec![json!([5, 6, 0, 0, 1, 1, 0])];

    let mut b_q3 = build_board(2, false, vec![gryph_diver, g_victim, g_too_far], rock_tiles);
    assert!(
        best_charge(&b_q3, 0, 1, false).is_none(),
        "air-to-ground dive must be locked on takeoff round (tko == round == 2)"
    );
    b_q3.round = 3;
    assert!(best_charge(&b_q3, 0, 2, false).is_none(), "T4 heavy barding reduces dive range by -1");
    let dive_plan = best_charge(&b_q3, 0, 1, false).expect("dive flies over blocked rock tile (5,6)");
    assert_eq!(dive_plan.mode, ChargeMode::Dive);
    let ap_before = b_q3.actors[0].ap;
    assert!(execute_charge(&mut b_q3, 0, &dive_plan));
    assert_eq!(ap_before - b_q3.actors[0].ap, 6, "dive costs base 5 + 1 = 6 AP");
    assert!(!b_q3.actors[0].is_airborne(), "dive ends with mandatory landing");
    assert_eq!(b_q3.actors[0].flight.stance_lock_until, 5, "dive landing applies 2-turn stance lock (3 + 2 = 5)");

    let mut diver2 = flying_rider_json(20, 0, 5, 5, "golden_eagle", "raptor", 3, true, 1, 1.12, 0.60, 5);
    diver2["bArm"] = json!(0);
    diver2["bArmMax"] = json!(0);
    diver2["hArm"] = json!(0);
    diver2["hArmMax"] = json!(0);
    let mut spearman = base_unit(21, 1, 5, 8);
    spearman["msk"] = json!(240);
    spearman["isSpw"] = json!(true);
    spearman["canSpw"] = json!(true);
    spearman["wepM"] = json!(1 << 5);
    let mut b_spw = build_board(3, false, vec![diver2, spearman], vec![json!([5, 6, 0, 0, 1, 1, 0])]);
    b_spw.rng = FastRng::new(42);
    let spw_plan = best_charge(&b_spw, 0, 1, false).expect("dive onto spearwall over rock at (5,6)");
    let hp_pre = b_spw.actors[0].hp + b_spw.actors[0].mount.dur;
    assert!(execute_charge(&mut b_spw, 0, &spw_plan));
    let hp_post = b_spw.actors[0].hp + b_spw.actors[0].mount.dur;
    assert!(hp_post < hp_pre - 35, "2.00x anti-dive spearwall deals heavy reaction damage");
    assert!(!b_spw.actors[0].is_airborne(), "repelled dive still finishes with mandatory landing (§2.5)");
    assert_eq!(
        b_spw.map.static_blocked[b_spw.actors[0].tile as usize],
        0,
        "repelled dive rolls back past blocked rock tile (5,6) onto a safe hoverable tile"
    );

    let air_charger = flying_rider_json(30, 0, 5, 5, "golden_eagle", "raptor", 3, true, 3, 1.12, 0.60, 5);
    let air_target = solo_flyer_json(31, 1, 5, 8, true, 5, 5, 5);
    let mut b_q4 = build_board(3, false, vec![air_charger, air_target], vec![json!([5, 6, 0, 0, 1, 1, 0])]);
    let air_plan = best_charge(&b_q4, 0, 1, false).expect("Q4 air-to-air charge allowed even on takeoff round");
    assert_eq!(air_plan.mode, ChargeMode::Air);
    assert!(execute_charge(&mut b_q4, 0, &air_plan));
    assert!(b_q4.actors[0].is_airborne(), "air-to-air charge keeps attacker airborne");
}

#[test]
fn flight_mcts_candidates_priors_and_non_flight_board_parity() {
    let mut netter = base_unit(1, 0, 5, 5);
    netter["canNet"] = json!(true);
    netter["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 8 | 1],
        ["actives.throw_net", 4, 20, 1, 3, 0, 8]
    ]);
    let mut spearman = base_unit(2, 0, 8, 5);
    spearman["canSpw"] = json!(true);
    spearman["wepM"] = json!(64);
    spearman["skSlots"] = json!([
        ["actives.thrust", 4, 10, 1, 1, 0, 8 | 1],
        ["actives.spearwall", 4, 25, 0, 0, 0, 8]
    ]);

    let air_diver = flying_rider_json(3, 1, 5, 7, "golden_eagle", "raptor", 3, true, 1, 1.12, 0.60, 5);
    let air_blocker = solo_flyer_json(4, 1, 5, 6, true, 5, 5, 5);
    let ground_back = base_unit(5, 1, 5, 9);

    let b = build_board(3, false, vec![netter, spearman, air_diver, air_blocker, ground_back], vec![]);
    let cands_netter = generate_candidates_rs(&b, 0, 32);
    assert!(
        !cands_netter.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && (c.target_uid == 2 || c.target_uid == 3)),
        "ground melee must never emit ATTACK_PRIMARY_KIND against airborne targets"
    );
    assert!(
        cands_netter.iter().any(|c| c.kind == 6 && (c.target_uid == 2 || c.target_uid == 3)),
        "netter must emit THROW_NET_KIND against airborne flyer"
    );
    assert!(
        cands_netter.iter().any(|c| c.kind == PASS_UNDER_KIND),
        "ground brother adjacent to airborne unit must emit PASS_UNDER_KIND (105)"
    );

    let cands_spw = generate_candidates_rs(&b, 1, 32);
    let spw_cand = cands_spw.iter().find(|c| c.kind == 35).expect("spearman emits Spearwall near airborne diver");
    assert_eq!(spw_cand.prio_q, 93, "imminent airborne dive threat elevates Spearwall priority to 93");

    let nf_board = build_board(
        1,
        false,
        vec![base_unit(1, 0, 4, 5), base_unit(2, 0, 4, 6), base_unit(3, 1, 8, 5), base_unit(4, 1, 8, 6)],
        vec![],
    );
    let nf_cands = generate_candidates_rs(&nf_board, 0, 32);
    assert!(!nf_cands.iter().any(|c| c.kind == PASS_UNDER_KIND), "non-flight board emits zero PASS_UNDER_KIND");
    let mut sim1 = nf_board.clone();
    let mut sim2 = nf_board.clone();
    let r1 = playout_battle(&mut sim1, REGIME_DEFAULT, REGIME_ENEMY_AGGRO, 15, 0x1234_5678);
    let r2 = playout_battle(&mut sim2, REGIME_DEFAULT, REGIME_ENEMY_AGGRO, 15, 0x1234_5678);
    assert_eq!(r1, r2, "non-flight playout deterministic");
}

#[test]
fn flight_g13_boards_abcd_decide_plan_b_debug_4table_and_legal_parity() {
    // Board A (#73 Item 1 repro): shielded airborne flying rider (201, hasSh: true) + Size-9 solo flyer (202)
    // adjacent to player netter/swordsman (101) + grounded shieldman (203) behind empty landing tile (4, 6).
    let payload_a = json!({
        "w": 32, "h": 32, "round": 1, "rootId": 101,
        "tq": [100, 101, 201, 202, 203],
        "actors": [
            {"id": 100, "side": 0, "fac": 1, "x": 30, "y": 30, "ap": 9, "apMax": 9, "hp": 100, "hpMax": 100, "fat": 0, "fatMax": 105, "msk": 80, "rsk": 45, "mdef": 25, "rdef": 10, "init": 100, "brav": 60, "vis": 7, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "dMin": 35, "dMax": 45, "armM": 1.0, "dirM": 0.3, "pAp": 4, "pFat": 10, "pMaxR": 1, "skSlots": [["actives.slash", 4, 10, 1, 1, 10, 9, 100, 100, 20, 0]]},
            {"id": 101, "side": 0, "fac": 1, "x": 4, "y": 4, "ap": 9, "apMax": 9, "hp": 100, "hpMax": 100, "fat": 0, "fatMax": 110, "msk": 84, "rsk": 65, "mdef": 28, "rdef": 12, "init": 105, "brav": 65, "vis": 7, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "canNet": true, "offNet": true, "wepM": 16, "dMin": 40, "dMax": 50, "armM": 0.85, "dirM": 0.20, "pAp": 4, "pFat": 10, "pMaxR": 1, "skSlots": [["actives.slash", 4, 10, 1, 1, 10, 9, 100, 85, 20, 0], ["actives.gash", 4, 18, 1, 1, 0, 9, 100, 85, 20, 0], ["actives.riposte", 4, 25, 0, 0, 0, 8, 100, 0, 0, 0], ["actives.throw_net", 4, 25, 1, 3, 0, 8, 100, 0, 0, 0], ["actives.pale_pass_under", 4, 8, 1, 3, 0, 136, 100, 0, 0, 0]], "skTgtOk": {"actives.slash": [], "actives.gash": [], "actives.throw_net": [201]}},
            {"id": 201, "side": 1, "fac": 3, "x": 4, "y": 5, "ap": 9, "apMax": 9, "hp": 88, "hpMax": 88, "fat": 0, "fatMax": 115, "msk": 76, "rsk": 74, "mdef": 16, "rdef": -10, "init": 145, "brav": 70, "vis": 10, "bReach": 3, "hasSh": true, "shC": 16, "shM": 10, "shR": 5, "hasNim": true, "bArm": 110, "bArmMax": 110, "hArm": 105, "hArmMax": 105, "wepM": 16, "dMin": 40, "dMax": 50, "armM": 0.85, "dirM": 0.20, "pAp": 4, "pFat": 10, "pMaxR": 1, "mt": {"id": "test_fly_light", "fam": "giant_bat", "tier": 1, "on": 1, "lt": 1, "dur": 60, "durM": 60, "sad": 45, "sadW": 3, "load": 18, "fat": 0, "fatM": 70, "fatR": 14, "sh": 30.0, "rL": 1.0, "fL": 1.0, "rch": 0, "jolt": -20, "wR": 2, "pk": 9, "bD": 0, "ram": [6, 11, 16], "cR": 4, "cT": 2, "cF": 3, "cZ": 0, "cTr": 0, "cP": 0, "cA": 1.0, "cAp": 6, "cMf": 22, "cCd": 2, "swA": 4}, "fl": {"air": 1, "solo": 0, "tko": -1, "stl": 0, "lup": 0, "hov": 9, "tkoFat": 9, "wng": 0, "ffat": 0, "ffmax": 70, "dvm": 1.00, "grm": 0.50, "bw": 3, "sz": 3, "rsa": 0, "fl": 0, "noMel": 0}, "skSlots": [["actives.slash", 4, 10, 1, 1, 10, 9, 100, 85, 20, 0], ["actives.pale_mounted_charge", 6, 10, 2, 4, 0, 9, 100, 85, 20, 0], ["actives.pale_wheel_about", 3, 10, 1, 2, 0, 136, 100, 0, 0, 0]]},
            {"id": 202, "side": 1, "fac": 3, "x": 5, "y": 4, "ap": 9, "apMax": 9, "hp": 185, "hpMax": 185, "fat": 0, "fatMax": 140, "msk": 76, "rsk": 40, "mdef": 14, "rdef": -10, "init": 125, "brav": 70, "vis": 10, "bReach": 9, "isBeast": true, "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0, "dMin": 30, "dMax": 50, "armM": 0.70, "dirM": 0.30, "pAp": 4, "pFat": 6, "pMaxR": 1, "fl": {"air": 1, "solo": 1, "tko": -1, "stl": 0, "lup": 0, "hov": 15, "tkoFat": 22, "wng": 0, "ffat": 0, "ffmax": 140, "frec": 15, "dvm": 1.28, "grm": 0.75, "bw": 9, "sz": 9, "rsa": 0, "fl": 0, "noMel": 0, "canWBuf": 1}, "skSlots": [["actives.werewolf_bite", 4, 6, 1, 1, 0, 9, 100, 70, 30, 0], ["actives.pale_beast_charge", 7, 20, 2, 4, 0, 9, 100, 70, 30, 0]]},
            {"id": 203, "side": 1, "fac": 3, "x": 4, "y": 7, "ap": 9, "apMax": 9, "hp": 88, "hpMax": 88, "fat": 0, "fatMax": 115, "msk": 76, "rsk": 50, "mdef": 16, "rdef": 10, "init": 100, "brav": 70, "vis": 7, "hasSh": true, "shC": 32, "shM": 20, "shR": 15, "hasBF": true, "hasUnd": true, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "wepM": 16, "dMin": 40, "dMax": 50, "armM": 0.85, "dirM": 0.20, "pAp": 4, "pFat": 10, "pMaxR": 1, "skSlots": [["actives.slash", 4, 10, 1, 1, 10, 9, 100, 85, 20, 0], ["actives.shieldwall", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0]]}
        ],
        "tiles": []
    });
    let (state_a, ruid_a, smaps_a) = parse_live_public_value_with_skill_maps(&payload_a, 9101).expect("parse Board A");
    let mut cfg = crate::plan_b_eval::PlanBDecisionConfig::default();
    cfg.budget_ms = 120;
    cfg.capture_4table = true;
    let dec_a = crate::plan_b_eval::decide_plan_b_on_state(&state_a, ruid_a, &cfg);
    assert!(dec_a.total_sims > 0);
    assert!(dec_a.pre_prune_cands.iter().any(|c| c.kind == PASS_UNDER_KIND));
    assert!(dec_a.pre_prune_cands.iter().any(|c| c.kind == 6 && c.target_uid == 2));
    assert!(!dec_a.pre_prune_cands.iter().any(|c| c.kind == 6 && c.target_uid == 3));
    assert!(!dec_a.pre_prune_cands.iter().any(|c| c.kind == ATTACK_PRIMARY_KIND && (c.target_uid == 2 || c.target_uid == 3)));
    let pu_cand_a = dec_a.pre_prune_cands.iter().find(|c| c.kind == PASS_UNDER_KIND).unwrap();
    assert_eq!(smaps_a[ruid_a].resolve_selected_skill_id(&state_a.actors[ruid_a], pu_cand_a), "actives.pale_pass_under");

    // Board B: 2-tile consecutive airborne pass-under ((4,5) & (4,6) airborne -> lands at (4,7) before grounded (4,8)).
    let payload_b = json!({
        "w": 32, "h": 32, "round": 1, "rootId": 101,
        "tq": [101, 201, 202, 203],
        "actors": [
            {"id": 101, "side": 0, "fac": 1, "x": 4, "y": 4, "ap": 9, "apMax": 9, "hp": 100, "hpMax": 100, "fat": 0, "fatMax": 110, "msk": 84, "rsk": 65, "mdef": 28, "rdef": 12, "init": 105, "brav": 65, "vis": 7, "hasSh": true, "canSpw": true, "wepM": 32, "bArm": 200, "bArmMax": 200, "hArm": 180, "hArmMax": 180, "dMin": 35, "dMax": 40, "armM": 1.0, "dirM": 0.25, "pAp": 4, "pFat": 10, "pMaxR": 1, "skSlots": [["actives.thrust", 4, 10, 1, 1, 20, 9, 100, 100, 25, 0], ["actives.spearwall", 4, 23, 0, 0, 0, 8, 100, 0, 0, 0], ["actives.shieldwall", 4, 15, 0, 0, 0, 8, 100, 0, 0, 0], ["actives.pale_pass_under", 6, 12, 1, 3, 0, 136, 100, 0, 0, 0]], "skTgtOk": {"actives.thrust": []}},
            payload_a["actors"][2].clone(),
            {"id": 202, "side": 1, "fac": 3, "x": 4, "y": 6, "ap": 9, "apMax": 9, "hp": 130, "hpMax": 130, "fat": 0, "fatMax": 130, "msk": 72, "rsk": 40, "mdef": 15, "rdef": -10, "init": 120, "brav": 70, "vis": 10, "bReach": 5, "isBeast": true, "dMin": 25, "dMax": 40, "armM": 0.70, "dirM": 0.30, "pAp": 4, "pFat": 6, "pMaxR": 1, "fl": {"air": 1, "solo": 1, "tko": -1, "stl": 0, "lup": 0, "hov": 10, "tkoFat": 15, "wng": 0, "ffat": 0, "ffmax": 130, "frec": 15, "dvm": 1.12, "grm": 0.60, "bw": 5, "sz": 5, "rsa": 0, "fl": 0, "noMel": 0}},
            {"id": 203, "side": 1, "fac": 3, "x": 4, "y": 8, "ap": 9, "apMax": 9, "hp": 88, "hpMax": 88, "fat": 0, "fatMax": 115, "msk": 76, "rsk": 50, "mdef": 16, "rdef": 10, "init": 100, "brav": 70, "vis": 7, "dMin": 40, "dMax": 50, "armM": 0.85, "dirM": 0.20, "pAp": 4, "pFat": 10, "pMaxR": 1}
        ],
        "tiles": []
    });
    let (state_b, ruid_b, _) = parse_live_public_value_with_skill_maps(&payload_b, 9102).expect("parse Board B");
    let dec_b = crate::plan_b_eval::decide_plan_b_on_state(&state_b, ruid_b, &cfg);
    let exp_tile_47 = (4 * 32 + 7) as i16;
    assert!(
        dec_b.pre_prune_cands.iter().any(|c| c.kind == PASS_UNDER_KIND && c.dest_tile == exp_tile_47),
        "Board B must emit 2-tile pass-under landing at (4,7)"
    );

    // Board D: 2H billhook + Quick Hands + bag net + bag whip + bag fire_bomb + bag daze_bomb vs airborne normal (201),
    // airborne Size-9 giant (202), and grounded shieldman (203 at dist 2).
    let payload_d = json!({
        "w": 32, "h": 32, "round": 1, "rootId": 101,
        "tq": [101, 201, 202, 203],
        "actors": [
            {"id": 101, "side": 0, "fac": 1, "x": 4, "y": 4, "ap": 9, "apMax": 9, "hp": 92, "hpMax": 92, "fat": 0, "fatMax": 100, "msk": 82, "rsk": 84, "mdef": 24, "rdef": 14, "init": 108, "brav": 68, "vis": 7, "is2H": true, "hasQH": true, "hasPole": true, "wepM": 8, "dMin": 55, "dMax": 85, "armM": 1.4, "dirM": 0.3, "pAp": 5, "pFat": 12, "pMaxR": 2, "bagNet": true, "bagNetLight": true, "bagNetC": [0, 5, 25], "bagWhip": true, "bagDisC": [0, 5, 23], "bagDisTargets": [203], "bombs": 67, "bagBombs": 3, "bagBombCM": [[0, 0, 5, 20], [1, 0, 5, 20]], "skSlots": [["actives.impale", 5, 12, 1, 2, 10, 9, 100, 140, 30, 0], ["actives.hook", 5, 20, 1, 2, 10, 8, 0, 0, 0, 0], ["actives.pale_pass_under", 4, 8, 1, 3, 0, 136, 100, 0, 0, 0]], "skTgtOk": {"actives.impale": [203], "actives.hook": [203]}},
            payload_a["actors"][2].clone(),
            payload_a["actors"][3].clone(),
            {"id": 203, "side": 1, "fac": 3, "x": 4, "y": 6, "ap": 9, "apMax": 9, "hp": 88, "hpMax": 88, "fat": 0, "fatMax": 115, "msk": 76, "rsk": 50, "mdef": 16, "rdef": 10, "init": 100, "brav": 70, "vis": 7, "hasSh": true, "bArm": 150, "bArmMax": 150, "hArm": 140, "hArmMax": 140, "wepM": 16, "dMin": 40, "dMax": 50, "armM": 0.85, "dirM": 0.20, "pAp": 4, "pFat": 10, "pMaxR": 1}
        ],
        "tiles": []
    });
    let (state_d, ruid_d, smaps_d) = parse_live_public_value_with_skill_maps(&payload_d, 9104).expect("parse Board D");
    let dec_d = crate::plan_b_eval::decide_plan_b_on_state(&state_d, ruid_d, &cfg);
    assert!(dec_d.total_sims > 0);
    assert!(
        dec_d.pre_prune_cands.iter().any(|c| c.kind == 6 && c.target_uid == 1 && smaps_d[ruid_d].resolve_selected_skill_id(&state_d.actors[ruid_d], c) == "bag:throw_net"),
        "Board D must emit bag:throw_net on nettable airborne rider"
    );
    assert!(
        !dec_d.pre_prune_cands.iter().any(|c| c.kind == 6 && c.target_uid == 2),
        "Board D must exclude Size-9 giant solo flyer from bag:throw_net"
    );
    assert!(
        dec_d.pre_prune_cands.iter().any(|c| c.kind == 7 && c.target_uid == 3 && smaps_d[ruid_d].resolve_selected_skill_id(&state_d.actors[ruid_d], c) == "bag:disarm"),
        "Board D 2H billhook + Quick Hands must emit bag:disarm on grounded enemy"
    );
    assert!(
        !dec_d.pre_prune_cands.iter().any(|c| c.kind == 7 && (c.target_uid == 1 || c.target_uid == 2)),
        "Board D must exclude cross-layer airborne units from bag:disarm"
    );
    assert!(
        !dec_d.pre_prune_cands.iter().any(|c| c.kind == THROW_BOMB_KIND && c.target_uid == BOMB_SUB_FIRE && (c.dest_tile == state_d.actors[1].tile || c.dest_tile == state_d.actors[2].tile)),
        "Board D must never target airborne tiles with ground-only bag:fire_bomb"
    );
}
