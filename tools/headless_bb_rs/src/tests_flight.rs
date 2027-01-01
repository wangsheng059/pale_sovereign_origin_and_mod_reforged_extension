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

    let mut bat = flying_rider_json(11, 0, 4, 7, "cave_bat", "giant_bat", 2, true, -1, 1.00, 0.65, 5);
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

    // High-angle shots and the independent Raptor damage and movement modifiers:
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
    assert_eq!(hc_rapt_still - hc_gryph_still, 5, "raptor high-angle penalty is five points smaller");
    let mut grounded = b2.clone();
    set_airborne(&mut grounded, 0, false);
    set_airborne(&mut grounded, 1, false);
    assert_eq!(hc_gryph_still - calc_hitchance(&grounded, 0, 2, &p_gryph), -10);
    assert_eq!(hc_rapt_still - calc_hitchance(&grounded, 1, 3, &p_rapt), -5);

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
        let mut scalar = b.clone();
        std::sync::Arc::make_mut(&mut scalar.map).regular_hex_grid = false;
        for uid in 0..3 {
            for ap in [9, 1, 6, 2, 9] {
                let fast = crate::hex::compute_reachable(&b, uid, ap);
                let reference = crate::hex::compute_reachable_view(&view, uid, ap);
                let by_neighbor = crate::hex::compute_reachable(&scalar, uid, ap);
                assert_eq!(fast.n_reach, by_neighbor.n_reach);
                assert_eq!(fast.reachable, by_neighbor.reachable);
                assert_eq!(fast.best_ap, by_neighbor.best_ap);
                assert_eq!(fast.best_fat, by_neighbor.best_fat);
                assert_eq!(fast.best_steps, by_neighbor.best_steps);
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
fn air_transit_and_hover_respect_terrain_fatigue_and_alternate_approaches() {
    let mut b = build_board(3, false, vec![
        flying_rider_json(1, 0, 8, 8, "golden_eagle", "raptor", 3, true, 1, 1.12, 0.60, 7),
        base_unit(2, 1, 8, 10),
        solo_flyer_json(3, 1, 10, 8, true, 5, 5, 5),
        solo_flyer_json(4, 0, 6, 8, true, 5, 5, 5),
    ], vec![]);
    let start = b.actors[0].tile as usize;
    let map = std::sync::Arc::make_mut(&mut b.map);
    let neighbors = map.neighbors[start].map(|n| n as usize);
    map.tile_types[neighbors[0]] = 10; // Deep water.
    map.tile_types[neighbors[1]] = 1; // Impassable.
    map.static_blocked[neighbors[2]] = 1;
    map.levels[neighbors[3]] = 4;
    map.levels[neighbors[4]] = 2;
    for left in [2, 3, 6, 9, 18] {
        b.actors[0].mount.fat = b.actors[0].mount.fat_max - left;
        let view = PublicBoardView::from_state(&b);
        for ap in [1, 2, 3, 4, 7, 10] {
            let got = crate::hex::compute_reachable(&b, 0, ap);
            let expected = crate::hex::compute_reachable_view(&view, 0, ap);
            assert_eq!(got.n_reach, expected.n_reach);
            assert_eq!(got.reachable, expected.reachable);
            assert_eq!(got.best_ap, expected.best_ap);
            assert_eq!(got.best_fat, expected.best_fat);
            assert_eq!(got.best_steps, expected.best_steps);
            for &nb in &neighbors[..3] { assert_eq!(got.best_ap[nb], 999); }
            if ap >= 4 && left >= 6 { assert_eq!(got.best_steps[neighbors[3]], 2); }
        }
    }
}

#[test]
fn fleeing_solo_flyer_avoids_both_layers_and_keeps_first_tied_destination() {
    let mut b = build_board(3, false, vec![
        solo_flyer_json(1, 0, 8, 8, true, 5, 5, 5),
        base_unit(2, 1, 8, 11),
        solo_flyer_json(3, 1, 8, 5, true, 5, 5, 5),
        base_unit(4, 0, 6, 9),
    ], vec![]);
    b.actors[0].morale = MORALE_FLEEING;
    let grid = crate::hex::compute_reachable(&b, 0, b.actors[0].ap);
    let distance = |t| b.map.tile_dist(t, b.actors[1].tile).min(b.map.tile_dist(t, b.actors[2].tile));
    let destinations = &grid.reachable[..grid.n_reach];
    let safest = destinations.iter().copied().map(distance).max().unwrap();
    let tied: Vec<_> = destinations.iter().copied().filter(|&t| distance(t) == safest).collect();
    assert!(tied.len() > 1);
    assert_eq!(step_flyer(&mut b, 0), Some(1));
    assert_eq!(b.actors[0].tile, tied[0]);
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

    let mut eagle_fragile = flying_rider_json(2, 1, 5, 7, "golden_eagle", "raptor", 3, true, -1, 1.20, 0.66, 7);
    eagle_fragile["hp"] = json!(100);
    eagle_fragile["bArm"] = json!(250);
    eagle_fragile["hArm"] = json!(250);
    eagle_fragile["mt"]["load"] = json!(30);
    eagle_fragile["mt"]["dur"] = json!(15);
    eagle_fragile["mt"]["sad"] = json!(120);

    let gryphon_giant = flying_rider_json(3, 1, 6, 6, "royal_gryphon", "gryphon", 4, true, -1, 1.30, 0.75, 9);

    let mut b = build_board(2, false, vec![netter, eagle_fragile, gryphon_giant], vec![]);
    assert!(can_net_target(&b.actors[1]), "size 7 eagle is nettable");
    assert!(!can_net_target(&b.actors[2]), "size 9 gryphon is immune to throw_net and mount_web");
    // V4.1 Rule 1 + Spec Addendum 2: eagle sz=7, load=30, sadW=0 -> W = 7 + 4 + floor(30 * 0.15) = 15 -> Full = 24 + 30 = 54 -> 27 rider / 27 mount.
    assert_eq!(base_hover_weight(&b.actors[1]), 15);

    assert!(resolve_net_or_web_hit(&mut b, 0, 1, false), "ranged net hits airborne eagle");
    assert!(!b.actors[1].is_airborne() && b.actors[1].is_rooted(), "net forces landing + root");
    assert!(!b.actors[1].mount.riding, "15-dur mount died from its 27-dmg fall share");
    assert_eq!(b.actors[1].body_arm, 250, "crash fall bypasses rider armor completely");
    assert_eq!(
        b.actors[1].hp,
        100 - 27,
        "rider takes ONLY its 50% share (12 + W = 27 of 54) with anti-double-dismount preventing a second 54-dmg fall!"
    );

    // SaddleWeight (`0 / 6 / 12`) enters `W` while saddle durability > 0, and drops to 0 once saddle breaks.
    let mut eagle_barded = flying_rider_json(4, 1, 7, 7, "golden_eagle", "raptor", 3, true, -1, 1.20, 0.66, 7);
    eagle_barded["mt"]["load"] = json!(28);
    eagle_barded["mt"]["sad"] = json!(120);
    eagle_barded["mt"]["sadW"] = json!(12);
    let mut b_sad = build_board(2, false, vec![base_unit(1, 0, 5, 5), eagle_barded], vec![]);
    assert_eq!(base_hover_weight(&b_sad.actors[1]), 17, "7 + 4 + floor((28 + 12) * 0.15) = 17");
    assert_eq!(full_crash_fall_base(&b_sad.actors[1]), 58, "Full = 24 + 17 * 2 = 58");
    b_sad.actors[1].mount.saddle = 0;
    assert_eq!(base_hover_weight(&b_sad.actors[1]), 15, "broken saddle drops SaddleWeight to 0 -> 7 + 4 + floor(28 * 0.15) = 15");
    assert_eq!(full_crash_fall_base(&b_sad.actors[1]), 54);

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

    let mut sleeper = flying_rider_json(20, 0, 5, 5, "golden_eagle", "raptor", 3, true, -1, 1.20, 0.66, 7);
    sleeper["hp"] = json!(100);
    sleeper["mt"]["load"] = json!(20); // W = 7 + 4 + floor(20 * 0.15) = 14 -> Full = 52 -> Half = 26 -> 13 rider / 13 mount
    let mut b_slp = build_board(2, false, vec![sleeper, base_unit(21, 1, 8, 5)], vec![]);
    b_slp.actors[0].effects |= EFF_SLEEPING;
    on_sleep_applied_to_flyer(&mut b_slp, Some(1), 0);
    assert!(!b_slp.actors[0].is_airborne(), "Alp sleep forces crash landing");
    assert_eq!(b_slp.actors[0].hp, 87, "rider takes 25% Full (13 of 52)");
    assert_eq!(b_slp.actors[0].mount.dur, 127, "mount takes 25% Full (13 of 52)");
    assert!(b_slp.actors[0].is_sleeping(), "crash damage must NOT wake sleeping unit");

    let mut r_head = flying_rider_json(30, 0, 5, 5, "golden_eagle", "raptor", 3, true, -1, 1.20, 0.66, 7);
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
    assert_eq!(b_st.actors[1].hp, 87);
    assert_eq!(b_st.actors[1].mount.dur, 127);

    let mut r_md = flying_rider_json(40, 0, 5, 5, "golden_eagle", "raptor", 3, true, -1, 1.20, 0.66, 7);
    r_md["hp"] = json!(100);
    r_md["bArm"] = json!(200);
    r_md["mt"]["load"] = json!(20);
    let mut r_md_obs = r_md.clone();
    r_md_obs["id"] = json!(42);
    r_md_obs["x"] = json!(6);
    r_md_obs["fl"]["obsP"] = json!(1);
    let mut b_md = build_board(3, false, vec![r_md, base_unit(41, 1, 8, 5), r_md_obs], vec![]);
    apply_aerial_mount_death_fall(&mut b_md, 0);
    assert!(!b_md.actors[0].is_airborne());
    assert_eq!(b_md.actors[0].hp, 48, "mount destroyed aloft deals 100% Full (24 + 14*2 = 52) to rider");
    apply_aerial_mount_death_fall(&mut b_md, 2);
    assert_eq!(b_md.actors[2].hp, 100 - 41, "obsidian plate reduces 52 rider fall by 20% to floor(52 * 0.80) = 41");
}

#[test]
fn indexed_charge_routes_match_exhaustive_plans_in_order() {
    let plans = |b: &FlatBattleState, spectral| {
        let launch = Launch { tile: b.actors[0].tile, ap: 0, fat: 0 };
        let mut result = Vec::new();
        each_charge(b, 0, &launch, 1, spectral, |p| result.push(p));
        result
    };
    for (x, y) in [(8, 8), (9, 9), (1, 1)] {
        for (air, target_air) in [(false, false), (true, false), (true, true)] {
            let rider = flying_rider_json(1, 0, x, y, "bone_dragon", "wyvern", 5, air, -1, 1.4, 0.8, 11);
            let foe = solo_flyer_json(2, 1, 5, 5, target_air, 5, 5, 5);
            let mut b = build_board(3, false, vec![rider, foe], vec![]);
            if !air {
                b.actors[0].flight = FlightState::default();
                b.actors[0].mount.charge.range = 6;
            }
            let origin = b.actors[0].tile;
            let map = std::sync::Arc::make_mut(&mut b.map);
            for i in 0..map.n_tiles {
                if i % 11 == 0 { map.levels[i] = 2; }
                if i % 13 == 0 { map.static_blocked[i] = 1; }
            }
            let mut legal = 0;
            for tile in 0..b.map.n_tiles {
                if tile as i16 == origin || b.map.tile_dist(origin, tile as i16) > 7 { continue; }
                b.occ_actor[b.actors[1].tile as usize] = -1;
                b.actors[1].tile = tile as i16;
                b.occ_actor[tile] = 1;
                for turn in [ChargeTurn::None, ChargeTurn::Last, ChargeTurn::Any] {
                    b.actors[0].mount.charge.turn = turn;
                    for spectral in [false, true] {
                        std::sync::Arc::make_mut(&mut b.map).regular_hex_grid = false;
                        let expected = plans(&b, spectral);
                        std::sync::Arc::make_mut(&mut b.map).regular_hex_grid = true;
                        assert_eq!(plans(&b, spectral), expected, "from {origin} to {tile}, {turn:?}, spectral={spectral}");
                        legal += expected.len();
                    }
                }
            }
            assert!(legal > 0);
        }
    }
}

#[test]
fn live_charge_targets_apply_only_to_the_original_activation() {
    let mut rider = flying_rider_json(1, 0, 5, 5, "golden_eagle", "raptor", 3, false, -1, 1.12, 0.60, 5);
    let target = base_unit(77, 1, 5, 8);
    let make = |a: &Value| build_board(2,false,vec![a.clone(),target.clone()],vec![]);
    let legal = make(&rider);
    let plan = best_charge(&legal,0,1,false).expect("clear charge corridor");
    rider["skTgtOk"] = json!({"actives.pale_mounted_charge":[], "actives.pale_spectral_charge":[77],
                              "actives.slash":[]});
    let mut b = make(&rider);
    let current = |s: &FlatBattleState| generate_candidates_rs(s,0,32).iter().any(|c| c.kind == RiderAction::Charge as u8);
    assert!(b.live_charge_allowed(0,1,true));
    assert!(!b.live_charge_allowed(0,1,false));
    assert!(!current(&b));
    assert!(best_charge(&b,0,1,false).is_none());
    assert!(!execute_charge(&mut b,0,&plan));
    assert!(!b.is_root_skill_target_ok(0,None,SSID_PRIMARY_MELEE,1));
    let mut next = b.clone();
    start_new_round(&mut next);
    assert!(next.live_charge_allowed(0,1,false));
    let before = (b.actors[0].ap,b.actors[0].fat,b.actors[0].tile);
    wait_actor_turn(&mut b,0);
    assert_eq!((b.actors[0].ap,b.actors[0].fat,b.actors[0].tile),before);
    assert!(b.is_root_skill_target_ok(0,None,SSID_PRIMARY_MELEE,1));
    assert!(current(&b));
    assert!(best_charge(&b,0,1,false).is_some());
    rider["ws"] = json!(1);
    assert!(!current(&make(&rider)), "a new real second-phase observation is authoritative");
    rider["skTgtOk"]["actives.pale_mounted_charge"] = json!([77]);
    assert!(current(&make(&rider)));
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
    for (mount, family, tier, size) in [("royal_gryphon","gryphon",4,9), ("bone_dragon","wyvern",5,11)] {
        let mut giant = flying_rider_json(20,0,5,5,mount,family,tier,true,1,1.20,0.65,size);
        for key in ["bArm","bArmMax","hArm","hArmMax"] { giant[key] = json!(0); }
        giant["hp"] = json!(350);
        giant["hpMax"] = json!(350);
        let mut wall = build_board(3,false,vec![giant.clone(),spearman.clone()],vec![json!([5,6,0,0,1,1,0])]);
        wall.rng = FastRng::new(42);
        let plan = best_charge(&wall,0,1,false).expect("giant dive");
        let hp = wall.actors[0].hp + wall.actors[0].mount.dur;
        assert!(execute_charge(&mut wall,0,&plan));
        assert!(wall.actors[0].hp + wall.actors[0].mount.dur < hp - 35, "{mount} still takes the wall strike");
        assert_eq!(wall.actors[0].tile,plan.landing(),"{mount} retains its landing");
        assert!(!wall.actors[0].is_airborne());
        let mut grounded = build_board(3,false,vec![giant,spearman.clone()],vec![]);
        grounded.actors[0].flight.flags &= !FL_FLIGHT_AIRBORNE;
        grounded.rng = FastRng::new(42);
        let gp = best_charge(&grounded,0,1,false).expect("giant ground charge");
        assert_eq!(gp.mode,ChargeMode::Ground);
        let hp = grounded.actors[0].hp + grounded.actors[0].mount.dur;
        assert!(execute_charge(&mut grounded,0,&gp));
        assert!(grounded.actors[0].hp + grounded.actors[0].mount.dur < hp);
        assert_eq!(grounded.actors[0].tile,gp.landing(),"{mount} holds on the ground too");
    }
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
            {"id": 201, "side": 1, "fac": 3, "x": 4, "y": 5, "ap": 9, "apMax": 9, "hp": 88, "hpMax": 88, "fat": 0, "fatMax": 115, "msk": 76, "rsk": 74, "mdef": 16, "rdef": -10, "init": 145, "brav": 70, "vis": 10, "bReach": 3, "hasSh": true, "shC": 16, "shM": 10, "shR": 5, "hasNim": true, "bArm": 110, "bArmMax": 110, "hArm": 105, "hArmMax": 105, "wepM": 16, "dMin": 40, "dMax": 50, "armM": 0.85, "dirM": 0.20, "pAp": 4, "pFat": 10, "pMaxR": 1, "mt": {"id": "test_fly_light", "fam": "giant_bat", "tier": 1, "on": 1, "lt": 1, "dur": 60, "durM": 60, "sad": 45, "sadW": 3, "load": 18, "fat": 0, "fatM": 70, "fatR": 14, "sh": 30.0, "rL": 1.0, "fL": 1.0, "rch": 0, "jolt": -20, "wR": 2, "pk": 9, "bD": 0, "ram": [6, 11, 16], "cR": 4, "cT": 2, "cF": 3, "cZ": 0, "cTr": 0, "cP": 0, "cA": 1.0, "cAp": 6, "cMf": 22, "cCd": 2, "swA": 4}, "fl": {"air": 1, "solo": 0, "tko": -1, "stl": 0, "lup": 0, "hov": 11, "tkoFat": 9, "wng": 0, "ffat": 0, "ffmax": 70, "dvm": 1.00, "grm": 0.50, "bw": 5, "sz": 5, "rsa": 0, "fl": 0, "noMel": 0}, "skSlots": [["actives.slash", 4, 10, 1, 1, 10, 9, 100, 85, 20, 0], ["actives.pale_mounted_charge", 6, 10, 2, 4, 0, 9, 100, 85, 20, 0], ["actives.pale_wheel_about", 3, 10, 1, 2, 0, 136, 100, 0, 0, 0]]},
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

#[test]
fn v41_rule2_giant_mount_riders_net_web_kingfisher_immunity_both_stances_and_flamewing_reach() {
    // Flamewing Boss (`bp_flamewing_wyvern_boss`): locked at Reach = 11, W = 11 -> Full = 46, Half = 23, net-immune.
    let flamewing = solo_flyer_json(90, 1, 5, 6, true, 11, 11, 17);
    let b_fw = build_board(1, false, vec![base_unit(89, 0, 5, 5), flamewing], vec![]);
    assert_eq!(b_fw.actors[1].base_reach, 11, "Flamewing Boss base reach is locked at 11");
    assert_eq!(full_crash_fall_base(&b_fw.actors[1]), 46, "Flamewing Boss Full = 24 + 11 * 2 = 46");
    assert!(!can_net_target(&b_fw.actors[1]), "Flamewing Boss is net-immune");

    // All 8 Size >= 9 giant flying mounts (3 adult wyverns + 5 gryphons), with human rider `bReach = 2`,
    // MUST be immune to `throw_net`, `bag:throw_net`, `pale_mount_web`, and `perk.rf_kingfisher` in BOTH stances!
    let giant_mounts = [
        ("wyvern_tamed", "wyvern"),
        ("undead_wyvern", "wyvern"),
        ("nether_bone_wyvern", "wyvern"),
        ("tamed_gryphon", "gryphon"),
        ("royal_gryphon", "gryphon"),
        ("sanctum_gryphon", "gryphon"),
        ("undead_gryphon", "gryphon"),
        ("dread_gryphon", "gryphon"),
    ];
    for (mid, fam) in giant_mounts {
        for airborne in [false, true] {
            let mut kf_netter = base_unit(1, 0, 5, 5);
            kf_netter["msk"] = json!(220);
            kf_netter["rsk"] = json!(220);
            kf_netter["canNet"] = json!(true);
            kf_netter["offNet"] = json!(true);
            kf_netter["hasKingF"] = json!(true);
            if airborne {
                kf_netter["fl"] = json!({"air": 1, "solo": 1, "bw": 5, "sz": 5});
            }

            let mut rider = flying_rider_json(2, 1, 5, 6, mid, fam, 4, airborne, -1, 1.30, 0.75, 9);
            rider["bReach"] = json!(2); // Human rider base reach is 2, NOT 9!
            rider["hp"] = json!(150);

            // Also verify `mt`-only fallback when `fl` is omitted on grounded giant mount.
            let mut rider_no_fl = rider.clone();
            rider_no_fl["id"] = json!(3);
            rider_no_fl["x"] = json!(6);
            if !airborne {
                rider_no_fl["fl"] = json!(null);
            }

            let mut b = build_board(1, false, vec![kf_netter, rider, rider_no_fl], vec![]);
            b.active_uid = 0;
            assert!(
                !can_net_target(&b.actors[1]) && !can_net_target(&b.actors[2]),
                "Size >= 9 mount {mid} (airborne={airborne}) must block net/web/kingfisher even with human bReach=2"
            );
            assert!(!resolve_net_or_web_hit(&mut b, 0, 1, false), "{mid} immune to throw_net");
            assert!(!resolve_net_or_web_hit(&mut b, 0, 1, true), "{mid} immune to pale_mount_web");

            let prof = AttackProfile::primary_of(&b.actors[0]);
            assert!(execute_attack(&mut b, 0, 1, &prof));
            assert_eq!(
                b.actors[1].effects & EFF_NET,
                0,
                "perk.rf_kingfisher melee hit must NOT net {mid} rider (airborne={airborne})"
            );
            assert_eq!(b.actors[0].kingfisher_trapped_uid, -1, "Kingfisher must remain unspent");
        }
    }

    // Non-giant flying mounts (`wyvern_young` 7, `royal_pegasus` 7, `golden_eagle` 7, `carrion_vulture` 5, `cave_bat` 5)
    // and ground mounts (`warhorse`) remain nettable, as does a dismounted former gryphon rider!
    let nettable_mounts = [
        ("wyvern_young", "wyvern", 7),
        ("royal_pegasus", "pegasus", 7),
        ("golden_eagle", "raptor", 7),
        ("carrion_vulture", "vulture", 5),
        ("cave_bat", "giant_bat", 5),
    ];
    for (mid, fam, sz) in nettable_mounts {
        let mut r = flying_rider_json(2, 1, 5, 6, mid, fam, 2, false, -1, 1.15, 0.65, sz);
        r["bReach"] = json!(2);
        let b = build_board(1, false, vec![base_unit(1, 0, 5, 5), r], vec![]);
        assert!(can_net_target(&b.actors[1]), "mount {mid} (sz={sz}) must remain nettable");
    }

    // Kingfisher melee hit DOES trap grounded `wyvern_young` rider and releases net when holder steps away;
    // and dismounted former `royal_gryphon` rider becomes nettable on foot.
    let mut kf = base_unit(1, 0, 5, 5);
    kf["msk"] = json!(220);
    kf["canNet"] = json!(true);
    kf["offNet"] = json!(true);
    kf["hasKingF"] = json!(true);
    kf["dMin"] = json!(10);
    kf["dMax"] = json!(15);
    let mut young_w = flying_rider_json(2, 1, 5, 6, "wyvern_young", "wyvern", 2, false, -1, 1.20, 0.70, 7);
    young_w["bReach"] = json!(2);
    let mut dismounted_gryph = flying_rider_json(3, 1, 6, 5, "royal_gryphon", "gryphon", 4, false, -1, 1.30, 0.75, 9);
    dismounted_gryph["bReach"] = json!(2);
    let mut b_kf = build_board(1, false, vec![kf, young_w, dismounted_gryph], vec![]);
    b_kf.active_uid = 0;
    b_kf.actors[2].mount.riding = false;
    assert!(can_net_target(&b_kf.actors[2]), "dismounted former gryphon rider is nettable on foot");

    let reach_before = b_kf.actors[0].reach;
    let prof_kf = AttackProfile::primary_of(&b_kf.actors[0]);
    assert!(execute_attack(&mut b_kf, 0, 1, &prof_kf));
    assert_ne!(b_kf.actors[1].effects & EFF_NET, 0, "Kingfisher melee hit nets wyvern_young rider");
    assert_eq!(b_kf.actors[0].kingfisher_trapped_uid, 1);
    assert_eq!(b_kf.actors[0].skills & SK_THROW_NET, 0, "throw_net hidden while holding target");
    assert_eq!(b_kf.actors[0].reach, reach_before - 2, "Kingfisher reduces holder reach by 2 while trapping");

    let far_tile = (3 * 18 + 5) as i16;
    assert!(move_actor_opts(&mut b_kf, 0, far_tile, 4, 8, 2, true));
    assert_eq!(b_kf.actors[0].kingfisher_trapped_uid, -1, "moving >1 hex releases Kingfisher hold");
    assert_eq!(b_kf.actors[1].effects & EFF_NET, 0, "moving >1 hex releases target from Kingfisher net");
    assert_ne!(b_kf.actors[0].skills & SK_THROW_NET, 0, "throw_net restored after release");
    assert_eq!(b_kf.actors[0].reach, reach_before, "reach restored after release");

    // Plan B MCTS live board candidate parity: grounded `royal_gryphon` (201) vs grounded `wyvern_young` (202).
    let payload_g = json!({
        "w": 16, "h": 16, "round": 1, "rootId": 101,
        "tq": [101, 201, 202],
        "actors": [
            {"id": 101, "side": 0, "fac": 1, "x": 5, "y": 5, "ap": 9, "apMax": 9, "hp": 100, "hpMax": 100, "fat": 0, "fatMax": 110, "msk": 84, "rsk": 70, "mdef": 25, "rdef": 10, "init": 105, "brav": 65, "vis": 7, "canNet": true, "offNet": true, "dMin": 35, "dMax": 45, "armM": 1.0, "dirM": 0.25, "pAp": 4, "pFat": 10, "pMaxR": 1, "skSlots": [["actives.slash", 4, 10, 1, 1, 10, 9, 100, 100, 25, 0], ["actives.throw_net", 4, 25, 1, 3, 0, 8, 100, 0, 0, 0]]},
            {"id": 201, "side": 1, "fac": 3, "x": 5, "y": 6, "ap": 9, "apMax": 9, "hp": 110, "hpMax": 110, "fat": 0, "fatMax": 110, "msk": 80, "rsk": 50, "mdef": 20, "rdef": 0, "init": 120, "brav": 75, "vis": 7, "bReach": 2, "dMin": 40, "dMax": 55, "armM": 1.0, "dirM": 0.30, "pAp": 4, "pFat": 10, "pMaxR": 1, "mt": {"id": "royal_gryphon", "fam": "gryphon", "tier": 4, "on": 1, "lt": 0, "dur": 160, "durM": 160, "sad": 80, "sadW": 6, "load": 32, "fat": 0, "fatM": 110, "fatR": 15, "sh": 45.0, "rL": 1.0, "fL": 1.0, "swA": 4}, "fl": {"air": 0, "solo": 0, "hov": 18, "tkoFat": 16, "bw": 18, "sz": 9, "netImm": true}},
            {"id": 202, "side": 1, "fac": 3, "x": 6, "y": 5, "ap": 9, "apMax": 9, "hp": 95, "hpMax": 95, "fat": 0, "fatMax": 105, "msk": 74, "rsk": 45, "mdef": 15, "rdef": 0, "init": 115, "brav": 65, "vis": 7, "bReach": 2, "dMin": 35, "dMax": 48, "armM": 0.9, "dirM": 0.25, "pAp": 4, "pFat": 10, "pMaxR": 1, "mt": {"id": "wyvern_young", "fam": "wyvern", "tier": 2, "on": 1, "lt": 0, "dur": 115, "durM": 115, "sad": 0, "sadW": 0, "load": 22, "fat": 0, "fatM": 95, "fatR": 14, "sh": 35.0, "rL": 1.0, "fL": 1.0, "swA": 4}, "fl": {"air": 0, "solo": 0, "hov": 14, "tkoFat": 14, "bw": 14, "sz": 7}}
        ],
        "tiles": []
    });
    let (st_g, ruid_g, _) = parse_live_public_value_with_skill_maps(&payload_g, 9201).expect("parse grounded giant board");
    let mut cfg = crate::plan_b_eval::PlanBDecisionConfig::default();
    cfg.budget_ms = 80;
    cfg.capture_4table = true;
    let dec_g = crate::plan_b_eval::decide_plan_b_on_state(&st_g, ruid_g, &cfg);
    assert!(
        !dec_g.pre_prune_cands.iter().any(|c| c.kind == 6 && c.target_uid == 1),
        "MCTS must emit 0 throw_net candidates against grounded Size-9 royal_gryphon rider"
    );
    assert!(
        dec_g.pre_prune_cands.iter().any(|c| c.kind == 6 && c.target_uid == 2),
        "MCTS must still emit throw_net against grounded Size-7 wyvern_young rider"
    );
}

#[test]
fn v41_rule3_all_origin_ghost_physical_ward_blocks_physical_only_and_passes_spells_holy_flasks_dots() {
    // 1. Live JSON parsing of `gWard: 1` (fresh enemy ghost) vs `gWard: 0` (popped enemy ghost).
    let mut ghost_fresh = base_unit(201, 1, 5, 6);
    ghost_fresh["cls"] = json!("ghost");
    ghost_fresh["isGhost"] = json!(true);
    ghost_fresh["hp"] = json!(70);
    ghost_fresh["hpMax"] = json!(70);
    ghost_fresh["bArm"] = json!(0);
    ghost_fresh["hArm"] = json!(0);
    ghost_fresh["gWard"] = json!(1);
    ghost_fresh["gPhys"] = json!(1);

    let mut ghost_popped = ghost_fresh.clone();
    ghost_popped["id"] = json!(202);
    ghost_popped["x"] = json!(6);
    ghost_popped["gWard"] = json!(0);

    let mut attacker = base_unit(101, 0, 5, 5);
    attacker["msk"] = json!(240);
    attacker["rsk"] = json!(240);
    attacker["dMin"] = json!(40);
    attacker["dMax"] = json!(40);
    attacker["dirM"] = json!(1.0);
    attacker["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 10, 9, 100, 100, 100, 0],
        ["actives.orc_shaman_skull_crack", 5, 18, 1, 6, 99, 25, 100, 100, 100, 0],
        ["actives.orc_shaman_totem_gaze", 4, 15, 1, 5, 99, 25, 100, 0, 100, 0]
    ]);
    attacker["skDmg"] = json!([3, 5, 5]); // Live packet even if shaman skills reported blunt bit -> live.rs strips physical bits!

    let b0 = build_board(1, false, vec![attacker, ghost_fresh, ghost_popped], vec![]);
    assert_eq!(b0.actors[1].pale.ward, 1, "fresh enemy ghost parses gWard=1");
    assert_eq!(b0.actors[2].pale.ward, 0, "popped enemy ghost preserves gWard=0");

    // Hover preview (`calc_hitchance` / `expected_damage_against`) never consumes ward charges.
    let phys_melee = AttackProfile::primary_of(&b0.actors[0]);
    let raw_hit = |unit: &FlatActor, profile: &AttackProfile| {
        calc_hit_damage_received(unit, &b0.actors[0], profile, false, 40.0, 40.0, 1.0).0
    };
    let mut defender = b0.actors[2];
    assert_eq!(raw_hit(&defender, &phys_melee), 20);
    let mut spell = phys_melee;
    spell.bypasses_ghost_ward = true;
    assert_eq!(raw_hit(&defender, &spell), 40);
    defender.effects |= EFF_INDOMITABLE;
    assert_eq!(raw_hit(&defender, &phys_melee), 10);
    assert_eq!(raw_hit(&defender, &spell), 20);
    defender.pale.traits &= !GHOST_PHYSICAL_RESIST;
    defender.pale.ward = 1;
    assert_eq!(raw_hit(&defender, &phys_melee), 20);
    let _ = calc_hitchance(&b0, 0, 1, &phys_melee);
    let _ = expected_damage_against(&b0, 0, 1, &phys_melee);
    assert_eq!(b0.actors[1].pale.ward, 1);

    // 2. Physical melee, physical ranged, and 3-headed flail cascade (both RNG & expected_afterstate_mode) consume 1 charge on 1st hit ONLY.
    let mut b_mel = b0.fast_clone(101);
    assert!(execute_attack(&mut b_mel, 0, 1, &phys_melee));
    assert_eq!(b_mel.actors[1].pale.ward, 0, "physical melee consumes 1 ward charge");
    assert_eq!(b_mel.actors[1].hp, 70, "1st physical melee hit is completely negated");
    b_mel.actors[0].ap = 9;
    assert!(execute_attack(&mut b_mel, 0, 1, &phys_melee));
    assert!(b_mel.actors[1].hp < 70, "2nd physical melee hit deals reduced damage once ward=0");

    let mut b_rng = b0.fast_clone(102);
    let mut phys_bow = AttackProfile::primary_of(&b_rng.actors[0]);
    phys_bow.is_ranged = true;
    phys_bow.max_r = 6;
    phys_bow.is_quick_shot = true;
    b_rng.actors[0].ammo = 10;
    assert!(execute_attack(&mut b_rng, 0, 1, &phys_bow));
    assert_eq!(b_rng.actors[1].pale.ward, 0, "physical arrow consumes 1 ward charge");
    assert_eq!(b_rng.actors[1].hp, 70, "1st physical arrow is completely negated");

    // 3-headed flail cascade vs 2-charge ghost: blocks ONLY segment 1, segments 2 & 3 deal damage and leave ward == 1!
    for exp_mode in [false, true] {
        let mut b_cas = b0.fast_clone(103);
        b_cas.expected_afterstate_mode = exp_mode;
        b_cas.actors[0].pri_is_cascade = true;
        b_cas.actors[1].pale.ward = 2;
        let p_cas = AttackProfile::primary_of(&b_cas.actors[0]);
        assert!(p_cas.cascade);
        assert!(execute_attack(&mut b_cas, 0, 1, &p_cas));
        assert_eq!(
            b_cas.actors[1].pale.ward,
            1,
            "cascade (expected_mode={exp_mode}) must consume ONLY 1 charge on 1st segment"
        );
        assert!(
            b_cas.actors[1].hp < 70,
            "cascade segments 2 & 3 (expected_mode={exp_mode}) must deal HP damage past remaining ward"
        );
    }

    // 3. Spells, Soul Strike, Corpse Shot, Ghastly Touch, Crusader Holy Smite, Orc Shaman skull_crack/totem_gaze,
    //    Corpse Explosion, Holy Water / Direct Flask, and periodic DoT MUST pass through with 0 charge loss!
    for exp_mode in [false, true] {
        // Soul Strike (`actives.pale_soul_strike`)
        let mut b_ss = b0.fast_clone(201);
        b_ss.expected_afterstate_mode = exp_mode;
        let mut p_ss = AttackProfile::primary_of(&b_ss.actors[0]);
        p_ss.is_soul_strike = true;
        p_ss.is_ranged = true;
        p_ss.max_r = 4;
        p_ss.no_hitchance = true;
        assert!(!p_ss.is_physical_for_ghost_ward());
        assert!(execute_attack(&mut b_ss, 0, 1, &p_ss));
        assert_eq!(b_ss.actors[1].pale.ward, 1, "pale_soul_strike preserves gWard");
        assert!(b_ss.actors[1].hp < 70, "pale_soul_strike deals HP damage through gWard");

        // Corpse Shot (`actives.pale_corpse_shot`)
        let mut b_cs = b0.fast_clone(202);
        b_cs.expected_afterstate_mode = exp_mode;
        let mut p_cs = AttackProfile::primary_of(&b_cs.actors[0]);
        p_cs.is_corpse_shot = true;
        p_cs.is_ranged = true;
        p_cs.max_r = 6;
        assert!(!p_cs.is_physical_for_ghost_ward());
        assert!(execute_attack(&mut b_cs, 0, 1, &p_cs));
        assert_eq!(b_cs.actors[1].pale.ward, 1, "pale_corpse_shot preserves gWard");
        assert!(b_cs.actors[1].hp < 70, "pale_corpse_shot deals HP damage through gWard");

        // Ghastly Touch (`actives.pale_ghost_touch` / `actives.ghastly_touch`)
        let mut b_gt = b0.fast_clone(203);
        b_gt.expected_afterstate_mode = exp_mode;
        let mut p_gt = AttackProfile::primary_of(&b_gt.actors[0]);
        p_gt.ghost_touch = true;
        assert!(!p_gt.is_physical_for_ghost_ward());
        assert!(execute_attack(&mut b_gt, 0, 1, &p_gt));
        assert_eq!(b_gt.actors[1].pale.ward, 1, "ghost_touch preserves gWard");
        assert!(b_gt.actors[1].hp < 70, "ghost_touch deals HP damage through gWard");

        // Orc Shaman `actives.orc_shaman_skull_crack` & `actives.orc_shaman_totem_gaze` from live `skSlots`
        for slot_idx in [1i16, 2i16] {
            let mut b_sh = b0.fast_clone(210 + slot_idx as u64);
            b_sh.expected_afterstate_mode = exp_mode;
            let p_sh = AttackProfile::secondary_slot_of(&b_sh.actors[0], slot_idx).expect("shaman spell slot");
            assert!(!p_sh.is_physical_for_ghost_ward(), "shaman slot {slot_idx} must bypass ghost ward");
            assert!(execute_attack(&mut b_sh, 0, 1, &p_sh));
            assert_eq!(b_sh.actors[1].pale.ward, 1, "orc shaman spell slot {slot_idx} preserves gWard");
            assert!(b_sh.actors[1].hp < 70, "orc shaman spell slot {slot_idx} damages ghost through gWard");
        }
    }

    // Crusader Holy Smite (`CRUS_SUB_HOLY_SMITE`)
    let mut b_hs = b0.fast_clone(301);
    b_hs.actors[0].tac_abil_mask |= TAC_CRUS_HOLY_SMITE;
    b_hs.actors[0].holy_wrath = 2;
    b_hs.actors[0].holy_wrath_known = true;
    assert!(crate::policy::execute_crusader_skill_rs(&mut b_hs, 0, 1, CRUS_SUB_HOLY_SMITE));
    assert_eq!(b_hs.actors[1].pale.ward, 1, "Crusader Holy Smite preserves gWard");
    assert!(b_hs.actors[1].hp < 70, "Crusader Holy Smite damages ghost through gWard");

    // Corpse Explosion, Holy Water / Flask direct blast, and periodic Fire/DoT
    let mut b_ce = b0.fast_clone(302);
    apply_corpse_blast_stage(&mut b_ce, 0, 1, 25, 1.0, false);
    assert_eq!(b_ce.actors[1].pale.ward, 1, "Corpse Explosion preserves gWard");
    assert!(b_ce.actors[1].hp < 70, "Corpse Explosion damages ghost through gWard");

    let mut b_hw = b0.fast_clone(303);
    apply_direct_hp_damage(&mut b_hw, 0, 1, 20);
    assert_eq!(b_hw.actors[1].pale.ward, 1, "Holy Water / direct flask damage preserves gWard");
    assert_eq!(b_hw.actors[1].hp, 50);

    let mut b_dot = b0.fast_clone(304);
    let gt = b_dot.actors[1].tile as usize;
    b_dot.fire_tile_turns[gt] = 2;
    apply_fire_tile_damage(&mut b_dot, 1);
    assert_eq!(b_dot.actors[1].pale.ward, 1, "Ground fire / periodic DoT preserves gWard");
    assert!(b_dot.actors[1].hp < 70);
}

#[test]
fn raptor_size_and_ground_mount_mass_parity() {
    // 1. Raptor (`golden_eagle`, `wild_eagle`, `frost_eagle`) upgraded to Large (Size 7):
    // Large and medium divers share the same stance.
    assert_eq!(MountFamily::Raptor.default_dive_ram_pct(), 120);
    assert_eq!(MountFamily::Raptor.default_ground_ram_pct(), 65);
    assert_eq!(MountFamily::Vulture.default_dive_ram_pct(), 120);
    assert_eq!(MountFamily::Vulture.default_ground_ram_pct(), 65);

    let wild_eagle = solo_flyer_json(11, 1, 5, 6, true, 7, 7, 7);
    let ash_vulture = solo_flyer_json(12, 1, 6, 6, true, 5, 5, 5);
    let mut raptor_rider_no_fl = flying_rider_json(13, 0, 5, 5, "golden_eagle", "raptor", 3, false, -1, 1.20, 0.66, 7);
    raptor_rider_no_fl["bReach"] = json!(2);
    raptor_rider_no_fl["fl"] = json!(null); // Verify `mt`-only fallback infers Size 7 + 120% dive / 66% ground!
    raptor_rider_no_fl["mt"]["load"] = json!(35);
    let mut explicit = wild_eagle;
    explicit["mass"] = json!(0);
    let b_rv = build_board(1, false, vec![raptor_rider_no_fl, explicit, ash_vulture], vec![]);
    assert_eq!((b_rv.actors[0].mass,b_rv.actors[1].mass,b_rv.actors[2].mass),(95,0,40));
    assert_eq!(b_rv.actors[0].flight.size_value, 7);
    assert_eq!(b_rv.actors[0].flight.dive_mult_pct, 120);
    assert_eq!(b_rv.actors[0].flight.ground_ram_pct, 65);
    assert_eq!(base_hover_weight(&b_rv.actors[0]), 7 + 4 + 5, "raptor W = 7 + 4 + floor(35 * 0.15) = 16");
    assert_eq!(full_crash_fall_base(&b_rv.actors[0]), 56, "Full = 24 + 16 * 2 = 56");
    assert!(can_net_target(&b_rv.actors[0]), "Size 7 raptor rider remains nettable");
    assert_eq!(full_crash_fall_base(&b_rv.actors[1]), 38, "solo wild_eagle W=7 -> Full=38");
    assert!(can_net_target(&b_rv.actors[1]), "solo wild_eagle Reach=7 remains nettable");
    assert_eq!(full_crash_fall_base(&b_rv.actors[2]), 34, "solo ash_vulture W=5 -> Full=34");

    // Size affects body mass upstream, never scale the same mass twice.
    let charge_in = RamInput {
        mass: 95,
        spectral: false,
        distance: 3,
        turned: false,
        startled: false,
        wheel_bonus: false,
        braced: false,
        initiative: 120,
        mount_fat: 20,
        pincer: 0,
        ..Default::default()
    };
    let make_ground_mount = |id: &str, fam: &str, tier: i64| -> MountState {
        MountState::from_json(&json!({
            "id": id,
            "fam": fam,
            "tier": tier,
            "on": 1,
            "lt": 1,
            "dur": 100,
            "durM": 100,
            "load": 20,
            "ram": [0, 0, 8, 14, 20],
            "cR": 4,
            "cT": 1,
            "cA": 1.0,
            "cAp": 5
        }))
    };

    // Synthetic default MountState (MountFamily::Other, no id/fam) defaults to Size 7 -> x1.00.
    let mut raw_synth = MountState::default();
    raw_synth.tier = 3;
    raw_synth.light = true;
    raw_synth.load = 20;
    raw_synth.charge.ram = [0, 0, 8, 14, 20];
    raw_synth.charge.ram_len = 5;
    raw_synth.charge.range = 4;
    assert_eq!(raw_synth.effective_size_value(), 7);
    let base_raw = ram(&raw_synth, &charge_in);
    let exp_unscaled = base_raw.distance + base_raw.tier + base_raw.weight + base_raw.speed;
    assert_eq!(base_raw.total, exp_unscaled, "raw synthetic table without id/fam defaults to Size 7 -> x1.00");

    // Size 7 ground mounts (`horse`, `camel`, `boar`, `serpent`, and `hellwolf_king` override!) -> x1.00.
    for (id, fam) in [
        ("warhorse", "horse"),
        ("war_camel", "camel"),
        ("ironmane_boar", "boar"),
        ("gilded_necroserpent", "serpent"),
        ("hellwolf_king", "wolf"),
    ] {
        let m7 = make_ground_mount(id, fam, 3);
        assert_eq!(m7.effective_size_value(), 7, "{id} ({fam}) must be Size 7");
        assert_eq!(ram(&m7, &charge_in).total, exp_unscaled, "{id} must deal 1.00x ground ram");
    }

    // Size 5 ground mounts (`wolf` other than `hellwolf_king`, `hyena`, `hellhound`) -> x0.90 (`mount_floor(total * 0.90)`).
    for (id, fam) in [
        ("tamed_direwolf", "wolf"),
        ("undead_direwolf", "wolf"),
        ("frenzied_direwolf", "wolf"),
        ("frenzied_hyena", "hyena"),
        ("hellhound", "hellhound"),
    ] {
        let m5 = make_ground_mount(id, fam, 3);
        assert_eq!(m5.effective_size_value(), 5, "{id} ({fam}) must be Size 5");
        assert_eq!(
            ram(&m5, &charge_in).total,
            exp_unscaled,
            "{id} must not multiply mass by body size twice"
        );
    }

    // Only the pincer applies after mass.
    let mut pincer_in = charge_in;
    pincer_in.pincer = 1;
    let m_wolf = make_ground_mount("tamed_direwolf", "wolf", 3);
    let exp_pincer_wolf = exp_unscaled * 5 / 4;
    assert_eq!(ram(&m_wolf, &pincer_in).total, exp_pincer_wolf);

    // Small ground mounts and flyers also use the same raw mass.
    let m_spider = make_ground_mount("venomfang_spider", "spider", 3);
    assert_eq!(m_spider.effective_size_value(), 3);
    assert_eq!(ram(&m_spider, &charge_in).total, exp_unscaled);

    let m_raptor = make_ground_mount("golden_eagle", "raptor", 3);
    assert_eq!(m_raptor.effective_size_value(), 7);
    assert_eq!(ram(&m_raptor, &charge_in).total, exp_unscaled, "flying family is never scaled by ground_size_ram_mult");

    // Verify `hellwolf_king` rider is nettable (`Size 7 < 9`, `bReach = 2` unchanged).
    let mut hwk_rider = base_unit(51, 1, 5, 6);
    hwk_rider["bReach"] = json!(2);
    hwk_rider["mt"] = json!({"id": "hellwolf_king", "fam": "wolf", "tier": 4, "on": 1, "dur": 130, "durM": 130});
    let b_hwk = build_board(1, false, vec![base_unit(50, 0, 5, 5), hwk_rider], vec![]);
    assert_eq!(b_hwk.actors[1].mount.effective_size_value(), 7);
    assert!(can_net_target(&b_hwk.actors[1]), "hellwolf_king (Size 7) rider must remain nettable");
}

#[test]
fn v41_spec_addendum3_per_race_rider_self_weight_0_3_4_5_6_hover_and_crash_fall() {
    // Verify all 5 rider self-weight tiers (`0` spectral, `3` goblin/skeleton/Lich, `4` human/zombie/vampire,
    // `5` orc/draugr/bloated, `6` corpse_colossus/flesh_golem) replace hardcoded `+ 4` in BOTH
    // `base_hover_weight` / `hover_cost` AND `full_crash_fall_base` (`Full = 24 + 2*W`, `Half = 12 + W`).
    // Mount: `royal_pegasus` (`Size = 7`), `load = 20`, `sad = 60`, `sadW = 0` -> `floor(20 * 0.15) = 3`.
    // Thus `W = 7 + rsw + 3 = 10 + rsw`:
    //   rsw=0 -> W=10, hov=10, Full=44, Half=22
    //   rsw=3 -> W=13, hov=13, Full=50, Half=25
    //   rsw=4 -> W=14, hov=14, Full=52, Half=26
    //   rsw=5 -> W=15, hov=15, Full=54, Half=27
    //   rsw=6 -> W=16, hov=16, Full=56, Half=28
    for (rsw, exp_w, exp_full, exp_half) in [
        (0i64, 10i32, 44i32, 22i32),
        (3, 13, 50, 25),
        (4, 14, 52, 26),
        (5, 15, 54, 27),
        (6, 16, 56, 28),
    ] {
        let mut r = flying_rider_json(10 + rsw, 0, 5, 5, "royal_pegasus", "pegasus", 3, true, -1, 1.20, 0.68, 7);
        r["mt"]["load"] = json!(20);
        r["mt"]["sad"] = json!(60);
        r["mt"]["sadW"] = json!(0);
        // Omit explicit `hov` in `fl` to verify pure formula recomputation AND test quoted `hov` + mid-rollout shift!
        r["fl"] = json!({"air": 1, "solo": 0, "sz": 7, "rsw": rsw, "bw": exp_w});
        let mut b = build_board(1, false, vec![r, base_unit(99, 1, 9, 9)], vec![]);
        assert_eq!(b.actors[0].flight.rider_self_weight, rsw as i32);
        assert_eq!(base_hover_weight(&b.actors[0]), exp_w, "rsw={rsw} base_hover_weight");
        assert_eq!(hover_cost(&b.actors[0], false), exp_w as i16, "rsw={rsw} hover_cost");
        assert_eq!(full_crash_fall_base(&b.actors[0]), exp_full, "rsw={rsw} Full = 24 + 2*W");
        assert_eq!(full_crash_fall_base(&b.actors[0]) / 2, exp_half, "rsw={rsw} Half = 12 + W");

        // Verify turn-start upkeep deducts exact `exp_w` from mount fatigue!
        b.actors[0].mount.fat = 0;
        on_turn_start_flight(&mut b, 0);
        assert_eq!(b.actors[0].mount.fat, exp_w as i16, "turn-start hover upkeep must charge exact W={exp_w} for rsw={rsw}");
    }

    // Also verify night GiantBat (`Size 5`) with goblin rider: W = 10, night = 7, full fall = 44.
    let mut gob_bat = flying_rider_json(60, 1, 5, 6, "sky_hunter_bat", "giant_bat", 2, true, -1, 1.00, 0.65, 5);
    gob_bat["cls"] = json!("goblin_sky_hunter");
    gob_bat["mt"]["load"] = json!(16);
    gob_bat["fl"] = json!({"air": 1, "solo": 0, "sz": 5}); // Omit `rsw` and `hov` -> auto-infers goblin `rsw = 3`!
    let b_gob = build_board(1, true, vec![base_unit(59, 0, 5, 5), gob_bat], vec![]);
    assert_eq!(b_gob.actors[1].flight.rider_self_weight, 3, "goblin rider auto-infers rsw=3");
    assert_eq!(base_hover_weight(&b_gob.actors[1]), 10, "W = 5 + 3 + floor(16 * 0.15) = 10");
    assert_eq!(hover_cost(&b_gob.actors[1], true), 7, "night GiantBat hover_cost = 10 - 3 = 7");
    assert_eq!(full_crash_fall_base(&b_gob.actors[1]), 44, "fall excludes the night discount");
    assert_eq!(b_gob.actors[1].flight.dive_mult_pct, 100);
    let mut wild = base_unit(61, 1, 6, 6);
    wild["cls"] = json!("vampiric_bat");
    wild["fl"] = json!({"air": 1, "solo": 1, "sz": 5, "bw": 5, "gbat": true});
    let mut bird = base_unit(62, 1, 5, 7);
    bird["fl"] = json!({"air": 1, "solo": 1, "sz": 5, "bw": 5});
    let board = build_board(1, true, vec![base_unit(59, 0, 5, 5), wild, bird], vec![]);
    assert_eq!(board.actors[1].flight.dive_mult_pct, 100);
    assert_eq!(board.actors[2].flight.dive_mult_pct, 120);
    assert_eq!(hover_cost(&board.actors[1], false), 5);
    assert_eq!(hover_cost(&board.actors[1], true), 2);
    assert_eq!(hover_cost(&board.actors[2], true), 5);
    assert_eq!(full_crash_fall_base(&board.actors[1]), 34);
}

#[test]
fn v41_spec_addendum4_t5_bone_dragon_breath_wing_buffet_and_tier5_tables() {
    // 1. Tier-5 base tables (`RAM_TIERS` `[0,5,10,18,28,38]` & `TRAMPLE_DAMAGE` `[34,48]`):
    assert_eq!(RAM_TIERS, [0, 5, 10, 18, 28, 38]);
    assert_eq!(TRAMPLE_DAMAGE[5], (34, 48));

    // 2. `bone_dragon` (`冥渊骨龙`): Tier 5, Size 11 (`超巨型`, net/web/kingfisher immune in BOTH stances),
    //    `Share = 40`, `Dive = 1.40x`, `Grounded = 0.80x`, `+20%` dive weapon armor dmg, `-15` non-undead dive morale check.
    let mut bd_rider = flying_rider_json(101, 0, 5, 5, "bone_dragon", "wyvern", 5, true, -1, 1.40, 0.80, 11);
    bd_rider["mt"] = json!({
        "id": "bone_dragon",
        "fam": "wyvern",
        "on": 1,
        "dur": 165,
        "durM": 165,
        "fat": 0,
        "fatM": 189,
        "fatR": 14,
        "load": 68,
        "sad": 115,
        "sadW": 12,
        "pk": HORSE_COMBAT | HORSE_TRAMPLE,
        "ram": [0, 0, 6, 11, 16],
        "cR": 3,
        "cT": 1,
        "cA": 1.0,
        "cAp": 6
    });
    // Omit `dvm`, `grm`, `sz`, `sh`, `tier` overrides in `fl` to verify auto-inference for `bone_dragon`!
    bd_rider["fl"] = json!({"air": 1, "solo": 0, "hBard": 1, "rsw": 3});

    let mut foe_living = base_unit(201, 1, 5, 7);
    foe_living["hp"] = json!(180);
    foe_living["hpMax"] = json!(180);
    foe_living["bArm"] = json!(200);
    foe_living["bArmMax"] = json!(200);
    foe_living["brav"] = json!(35);
    foe_living["fireM"] = json!(0.0); // Fire-immune AND poison-immune enemy!
    foe_living["immPois"] = json!(true);
    foe_living["gWard"] = json!(1); // Also give Ghost Ward to verify breath bypasses it!

    let mut b = build_board(2, false, vec![bd_rider, foe_living], vec![]);
    assert_eq!(b.actors[0].mount.breed, MountBreed::BoneDragon);
    assert_eq!(b.actors[0].mount.tier, 5);
    assert_eq!(b.actors[0].mount.effective_size_value(), 11);
    assert!((b.actors[0].mount.share - 40.0).abs() < 1e-4, "bone_dragon Share defaults to 40%");
    assert_eq!(b.actors[0].flight.size_value, 11);
    assert_eq!(b.actors[0].flight.dive_mult_pct, 120);
    assert_eq!(b.actors[0].flight.ground_ram_pct, 65);
    assert!(b.actors[0].flight.has_bone_dragon_breath());
    assert!(b.actors[0].flight.can_wing_buffet());
    // W = 11 + 3 (Ascended Lich Mentor) + floor((68 + 12) * 0.15) = 14 + 12 = 26 -> Full = 76
    assert_eq!(base_hover_weight(&b.actors[0]), 26);
    assert_eq!(full_crash_fall_base(&b.actors[0]), 76);

    // Net/web/kingfisher immunity in BOTH Airborne AND Grounded stances:
    assert!(!can_net_target(&b.actors[0]));
    set_airborne(&mut b, 0, false);
    assert!(!can_net_target(&b.actors[0]), "grounded Size 11 bone_dragon rider must remain net-immune");
    set_airborne(&mut b, 0, true);

    // Verify Tier-5 `ram()` uses `RAM_TIERS[5] == 38`:
    let ram_t5 = ram(
        &b.actors[0].mount,
        &RamInput {
            spectral: false,
            distance: 3,
            turned: false,
            startled: false,
            wheel_bonus: false,
            braced: false,
            initiative: 110,
            mount_fat: 0,
            pincer: 0,
            ..Default::default()
        },
    );
    assert_eq!(ram_t5.tier, 38, "Tier-5 bone_dragon ram tier component must be 38");

    // 3. `actives.pale_mount_bone_dragon_breath` (`冥焰龙息`):
    //    - Airborne range `1..=3` (Grounded `1..=2`), `4 AP` / `20` mount fat (`0` rider fat) / `2T` CD
    //    - 3-tile same-layer cone sparing friendly undead while hitting fire-immune + poison-immune + ghost-warded enemy
    //      and applying `2` turns of `pale_weaken` (`weaken_turns == 2`, `weaken_penalty == 2`).
    let mut ally_undead = base_unit(102, 0, 5, 7);
    ally_undead["isUd"] = json!(true);
    ally_undead["isSkel"] = json!(true);
    let mut foe_cone = base_unit(202, 1, 5, 8); // Distance 3 airborne cone center!
    foe_cone["fl"] = json!({"air": 1, "solo": 1, "sz": 7, "bw": 7});
    foe_cone["fireM"] = json!(0.0);
    foe_cone["immPois"] = json!(true);
    foe_cone["gWard"] = json!(1);
    foe_cone["rdef"] = json!(-50); // Guarantee hit
    // Place friendly undead airborne right next to `foe_cone` inside the 3-tile cone!
    let mut bd_air = flying_rider_json(101, 0, 5, 5, "bone_dragon", "wyvern", 5, true, -1, 1.40, 0.80, 11);
    bd_air["rsk"] = json!(95);
    bd_air["mt"]["fat"] = json!(0);
    bd_air["mt"]["fatM"] = json!(189);
    bd_air["fl"]["ffat"] = json!(0);
    bd_air["fl"]["ffmax"] = json!(189);
    let mut b_br = build_board(2, false, vec![bd_air, ally_undead, foe_cone], vec![]);
    let aim_t = b_br.actors[2].tile;
    let (cone_ts, nc) = bone_dragon_cone_tiles(&b_br.map, b_br.actors[0].tile, aim_t);
    assert!(nc >= 2);
    // Move airborne friendly undead onto `cone_ts[1]` inside the cone so we prove 0 friendly-undead fire!
    let old_ally_t = b_br.actors[1].tile;
    b_br.occ_actor[old_ally_t as usize] = -1;
    b_br.occ_actor[cone_ts[1] as usize] = 1;
    b_br.actors[1].tile = cone_ts[1];
    b_br.actors[1].flight.flags |= FL_FLIGHT_CAN_FLY | FL_FLIGHT_AIRBORNE;
    let ally_hp0 = b_br.actors[1].hp;
    let foe_hp0 = b_br.actors[2].hp;

    // Also test casting while rider is head-stunned aloft (`FL_FLIGHT_RSA`)!
    b_br.actors[0].flight.flags |= FL_FLIGHT_RSA;
    b_br.actors[0].stun_turns = 1;
    assert!(can_bone_dragon_breath(&b_br, 0), "冥焰龙息 must be usable while rider is head-stunned aloft");
    assert_eq!(crate::policy::step_flyer(&mut b_br, 0), Some(1));
    assert_eq!(b_br.actors[0].ap, 5, "costs 4 AP");
    assert_eq!(b_br.actors[0].fat, 0, "costs 0 rider fatigue");
    assert_eq!(b_br.actors[0].mount.fat, 20, "costs 20 mount fatigue");
    assert_eq!(b_br.actors[0].flight.breath_cd, 2, "sets 2-turn cooldown");
    assert_eq!(b_br.actors[1].hp, ally_hp0, "friendly undead in cone must take 0 damage");
    assert!(b_br.actors[2].hp < foe_hp0, "fire/poison-immune enemy in cone takes breath damage");
    assert_eq!(b_br.actors[2].pale.ward, 1, "spell breath bypasses ghost ward without consuming charge");
    assert_eq!(b_br.actors[2].weaken_turns, 2, "applies 2 turns of pale_weaken to non-undead target");
    assert!(b_br.actors[2].weaken_penalty >= 2);
    assert!(!can_bone_dragon_breath(&b_br, 0), "blocked while on 2-turn cooldown");

    // Verify grounded max range is `2` (distance `3` rejected when grounded):
    b_br.actors[0].flight.flags &= !FL_FLIGHT_RSA;
    b_br.actors[0].stun_turns = 0;
    b_br.actors[0].flight.breath_cd = 0;
    set_airborne(&mut b_br, 0, false);
    assert!(!execute_bone_dragon_breath(&mut b_br, 0, aim_t), "grounded breath max range is 2 (dist 3 must fail)");

    // 4. `bone_dragon` Dive Charge (`+20%` weapon armor dmg & `-15` non-undead morale) + Grounded `振翼起飞`
    //    surrounded by 4 ground ZoC enemies (`>= 3` foes allowed, `0` ground OA, knockback + stagger, `26` mount fat, `3T` CD)!
    let mut bd_dive = flying_rider_json(301, 0, 5, 5, "bone_dragon", "wyvern", 5, true, -1, 1.40, 0.80, 11);
    bd_dive["msk"] = json!(99);
    bd_dive["mt"]["fatM"] = json!(189);
    let mut g_foe1 = base_unit(302, 1, 5, 8);
    g_foe1["mdef"] = json!(-40);
    g_foe1["hp"] = json!(250);
    g_foe1["hpMax"] = json!(250);
    g_foe1["bArm"] = json!(200);
    g_foe1["bArmMax"] = json!(200);
    let mut b_dv = build_board(2, false, vec![bd_dive, g_foe1], vec![]);
    let plan = best_charge(&b_dv, 0, 1, false).expect("bone_dragon dive plan");
    assert_eq!(plan.mode, ChargeMode::Dive);
    let strike_p = crate::combat::charge_strike(&b_dv, 0, &plan).expect("dive strike profile");
    assert!(strike_p.arm_mult >= 1.19, "bone_dragon dive weapon stage gets +20% armor damage (got {})", strike_p.arm_mult);
    assert!(execute_charge(&mut b_dv, 0, &plan));
    assert!(!b_dv.actors[0].is_airborne(), "dive lands mandatory");
    assert_eq!(b_dv.actors[1].mount.venom_turns, 0, "true dragon dive does not apply wyvern venom");

    // Now test grounded `bone_dragon` surrounded by 4 adjacent ground ZoC enemies on Round 4 (stance lock expired):
    let mut bd_grd = flying_rider_json(401, 0, 6, 6, "bone_dragon", "wyvern", 5, false, -1, 1.40, 0.80, 11);
    bd_grd["mt"]["fat"] = json!(0);
    bd_grd["mt"]["fatM"] = json!(189);
    bd_grd["fl"]["ffat"] = json!(0);
    bd_grd["fl"]["ffmax"] = json!(189);
    let mut b_wb = build_board(
        4,
        false,
        vec![
            bd_grd,
            base_unit(402, 1, 6, 5),
            base_unit(403, 1, 6, 7),
            base_unit(404, 1, 5, 6),
            base_unit(405, 1, 7, 6),
        ],
        vec![],
    );
    assert!(!can_take_off(&b_wb, 0), "standard pale_take_off is blocked by >= 3 adjacent ground foes");
    assert!(can_wing_buffet_takeoff(&b_wb, 0), "bone_dragon rider pale_wing_buffet_takeoff ignores >= 3 adjacent foes");
    let rider_hp_before = b_wb.actors[0].hp;
    let orig_t = b_wb.actors[0].tile;
    assert!(execute_wing_buffet_takeoff(&mut b_wb, 0));
    assert!(b_wb.actors[0].is_airborne(), "lifted off to airborne");
    assert_eq!(b_wb.actors[0].hp, rider_hp_before, "0 ground Opportunity Attacks taken");
    assert_eq!(b_wb.actors[0].ap, 5, "costs 4 AP");
    assert_eq!(b_wb.actors[0].fat, 0, "costs 0 rider fatigue");
    assert_eq!(b_wb.actors[0].mount.fat, 26, "costs 26 mount fatigue");
    assert_eq!(b_wb.actors[0].flight.wing_buffet_cd, 3, "sets 3-turn skill cooldown");
    assert_eq!(b_wb.actors[0].flight.takeoff_round, 4);
    assert_eq!(b_wb.actors[0].flight.stance_lock_until, 6);
    for eu in 1..=4 {
        assert_eq!(b_wb.actors[eu].hp, 120, "wing buffet deals 0 damage");
        assert!(b_wb.actors[eu].stagger_turns > 0, "adjacent foe {eu} staggered");
        assert!(b_wb.map.tile_dist(orig_t, b_wb.actors[eu].tile) == 2, "adjacent foe {eu} knocked back 1 tile");
    }
}

#[test]
fn individual_wing_thresholds_and_crash_scaling_follow_the_live_mount() {
    for (threshold, fall) in [(30, 100), (35, 100), (40, 112)] {
        let mut peg = flying_rider_json(10, 0, 4, 5, "pegasus", "pegasus", 3, true, -1, 1.20, 0.72, 7);
        peg["mt"]["durM"] = json!(100);
        peg["mt"]["dur"] = json!(36);
        peg["fl"]["wingPct"] = json!(threshold);
        peg["fl"]["fallPct"] = json!(fall);
        let mut b = build_board(3, false, vec![peg, base_unit(20, 1, 7, 5)], vec![]);
        let a = &b.actors[0];
        assert_eq!(a.flight.has_wing_injury(), threshold >= 36);
        assert_eq!(a.flight.ground_ram_pct, 72);
        assert_eq!(full_crash_fall_base(a), (24 + 2 * flight::base_hover_weight(a)) * fall / 100);
        let original_cost = a.flight.hover_fat;
        b.actors[0].mount.dur = threshold;
        check_wing_injury(&mut b, 0);
        assert!(b.actors[0].flight.has_wing_injury());
        assert_eq!(b.actors[0].flight.effective_hover_fat(), i16::from(original_cost) + 5);
        b.actors[0].mount.dur += 1;
        refresh_wing_injury_after_heal(&mut b.actors[0]);
        assert!(!b.actors[0].flight.has_wing_injury());
    }
}

#[test]
fn mount_traits_do_not_apply_archery_or_charge_modifiers_twice() {
    let mut eagle = flying_rider_json(11, 0, 4, 6, "golden_eagle", "raptor", 3, true, -1, 1.20, 0.65, 7);
    eagle["isRng"] = json!(true);
    eagle["isBow"] = json!(true);
    eagle["ammo"] = json!(10);
    eagle["pMaxR"] = json!(7);
    eagle["fl"]["angleMod"] = json!(2);
    let mut b = build_board(2, false, vec![eagle, base_unit(20, 1, 8, 6)], vec![]);
    let p = AttackProfile::primary_of(&b.actors[0]);
    let aimed = calc_hitchance(&b, 0, 1, &p);
    set_airborne(&mut b, 0, false);
    assert_eq!(aimed - calc_hitchance(&b, 0, 1, &p), -3);
    let mut mount = MountState::from_json(&json!({
        "id": "warhorse", "fam": "horse", "jolt": -28, "tJolt": -3,
        "tRam": 7, "tStraight": 8, "pk": 2, "tPull": 8, "pT": 38, "pL": 7
    }));
    assert_eq!(mount.shot_modifiers(), [-13.0, 5.0]);
    mount.moved = true;
    assert_eq!(mount.shot_modifiers(), [-28.0, 5.0]);
    assert_eq!(mount.traits.impact_pct(false, false, false), 115);
    assert_eq!(mount.traits.impact_pct(true, false, false), 107);
    mount.saddle_broke();
    assert_eq!(mount.pull_threshold, 58);
    assert_eq!(mount.pull_loss, 10);
}
