//! Undead talents, traits and saints, and the stat rules they rest on.

use crate::combat::{
    calc_hitchance, damage_shield, execute_attack, expected_damage_against, move_actor, on_actor_killed, on_actor_turn_end, on_actor_turn_start,
    AttackProfile,
};
use crate::hex::surrounded_count;
use crate::state::*;
use serde_json::{json, Value};

fn actor(id: i32, side: i32, x: i32, y: i32, extra: Value) -> Value {
    let mut v = json!({
        "id": id, "side": side, "fac": side + 1, "x": x, "y": y, "hp": 100, "hpMax": 100,
        "bArm": 0, "bArmMax": 0, "hArm": 0, "hArmMax": 0, "fat": 0, "fatMax": 120, "fatRec": 15,
        "ap": 9, "apMax": 9, "msk": 60, "rsk": 60, "mdef": 10, "rdef": 10, "init": 90, "brav": 60,
        "dMin": 40, "dMax": 40, "mor": 3, "pAp": 4, "pFat": 10, "pMaxR": 1, "turnDone": 0
    });
    v.as_object_mut().unwrap().extend(extra.as_object().unwrap().clone());
    v
}

fn duel(attacker: Value, target: Value) -> FlatBattleState {
    battle(vec![actor(1, 0, 5, 5, attacker), actor(2, 1, 5, 6, target)])
}

fn battle(actors: Vec<Value>) -> FlatBattleState {
    let payload = json!({
        "protocol_version": GEN88_PROTOCOL_VERSION, "w": 20, "h": 20, "round": 1, "night": false,
        "oath": 0, "rootId": 1, "tiles": [], "corpses": [], "tq": [], "actors": actors
    });
    parse_live_public_json(&payload.to_string(), 1).unwrap().0
}

fn blow(b: &FlatBattleState) -> f32 {
    expected_damage_against(b, 0, 1, &AttackProfile::primary_of(&b.actors[0])).0
}

fn chance(b: &FlatBattleState) -> i32 {
    calc_hitchance(b, 0, 1, &AttackProfile::primary_of(&b.actors[0]))
}

#[test]
fn traits_change_the_damage_of_a_hit() {
    let plain = blow(&duel(json!({}), json!({})));
    let ratio = |attacker, target| blow(&duel(attacker, target)) / plain;
    assert!((ratio(json!({"tal": ["ghost_cold_edge"]}), json!({})) - 1.05).abs() < 0.03);
    assert!(ratio(json!({"tal": ["grudge"], "hp": 40}), json!({})) > ratio(json!({"hp": 40}), json!({})) * 1.12);
    assert!(ratio(json!({}), json!({"tal": ["cracked_ribs"]})) > 1.05);
    assert!(ratio(json!({}), json!({"tal": ["hollow_skull"]})) < 1.0);
    // 60 resolve: 9% less for the player's saint.
    assert!((ratio(json!({}), json!({"tal": ["undying_saint"]})) - 0.91).abs() < 0.03);
}

#[test]
fn a_saint_escapes_death_once() {
    let mut b = duel(json!({}), json!({"tal": ["undying_saint"], "hp": 4}));
    b.actors[1].bleed_stacks = 8;
    b.actors[1].is_turn_done = 1;
    on_actor_turn_end(&mut b, 1);
    let saint = &b.actors[1];
    assert!(saint.hp == 1 && saint.talents.saint_spent, "{} hp left", saint.hp);
}

#[test]
fn every_armed_neighbour_surrounds() {
    let mut b = battle(vec![
        actor(1, 0, 5, 5, json!({})), actor(2, 1, 5, 6, json!({})), actor(3, 0, 5, 7, json!({})),
    ]);
    let full = surrounded_count(&b, 1);
    b.actors[2].morale = MORALE_FLEEING;
    assert_eq!(surrounded_count(&b, 1), full);
    b.actors[2].stun_turns = 1;
    assert_eq!(surrounded_count(&b, 1), full - 1);
}

#[test]
fn penalties_deepen_a_negative_defense() {
    let chilled = |mdef: i32| {
        let b = duel(json!({}), json!({"mdef": mdef}));
        let mut shaken = b.clone();
        shaken.actors[1].morale = MORALE_BREAKING;
        shaken.actors[1].effective_mdef(0) - b.actors[1].effective_mdef(0)
    };
    assert!(chilled(20) < 0);
    assert!(chilled(-20) < 0);
}

#[test]
fn situational_skill_shares_every_multiplier() {
    // 60 skill at 0.9 (wavering) and 0.5 (an injury the engine knows nothing of), 10 more from the attack.
    let hurt = duel(json!({"msk": 27, "mor": 2, "pHitB": 10, "stV": [60, 60, 10, 10], "stM": [0.45, 0.45, 0.9, 0.9]}), json!({"mdef": 0}));
    assert!((hurt.actors[0].effective_msk_float() - 27.0).abs() < 1e-3);
    assert_eq!(chance(&hurt), 31);
}

#[test]
fn immunity_to_surrounding_covers_hit_chance() {
    let ring = |target: Value| {
        let b = battle(vec![
            actor(1, 0, 5, 5, json!({})), actor(2, 1, 5, 6, target), actor(3, 0, 5, 7, json!({})),
        ]);
        chance(&b)
    };
    assert_eq!(ring(json!({})) - ring(json!({"immSurr": true})), 5);
}

/// Values read off a staggered footman in the game.
#[test]
fn fatigue_and_lost_stamina_come_off_after_the_initiative_multiplier() {
    let mut b = duel(json!({"fat": 20, "init": 19, "stagT": 2, "iniV": [110, 0.5, 1, 16, 0, 60, 1]}), json!({}));
    let man = &mut b.actors[0];
    assert_eq!(man.stat_initiative(), 19.0);
    man.stagger_turns = 0;
    assert_eq!(man.stat_initiative(), 74.0);
}

#[test]
fn a_stagger_sends_the_victim_to_the_end_of_the_round() {
    let queue = |b: &FlatBattleState| b.turn_queue[b.tq_head..b.tq_tail].to_vec();
    let mut b = battle((0..4).map(|i| actor(i + 1, i % 2, 5 + 2 * i, 5, json!({}))).collect());
    let before = queue(&b);
    assert_eq!(before.len(), 3);
    b.stagger(before[0].into());
    assert_eq!(queue(&b), [before[1], before[2], before[0]]);
}

#[test]
fn a_runner_out_of_reach_rallies() {
    let run = |brav: i32, foe_x: i32| {
        let mut b = battle(vec![actor(1, 0, 5, 5, json!({"mor": 0, "brav": brav})), actor(2, 1, foe_x, 5, json!({}))]);
        b.actors[0].turn_started = 0;
        let acts = on_actor_turn_start(&mut b, 0);
        (acts, b.actors[0].morale, b.actors[0].flee_rounds, b.map.tile_dist(b.actors[0].tile, b.actors[1].tile))
    };
    assert_eq!(run(400, 9), (true, MORALE_WAVERING, 0, 4));
    let (acts, morale, ran, distance) = run(0, 9);
    assert!(!acts && morale == MORALE_FLEEING && ran == 1 && distance > 6, "ran {distance} tiles off");
    assert_eq!(run(400, 6).1, MORALE_FLEEING, "an enemy at his heels keeps him running");
}

#[test]
fn a_net_halves_the_reach_after_the_riding_bonus() {
    let b = duel(json!({"reach": 4, "reachW": 9, "isNet": true}), json!({}));
    assert_eq!((b.actors[0].effective_reach(0), b.actors[0].effective_reach_with(0, -1)), (4, 4));
    let b = duel(json!({"reach": 4, "reachW": 8, "isNet": true}), json!({}));
    assert_eq!(b.actors[0].effective_reach_with(0, -1), 3);
}

#[test]
fn wrath_won_since_the_snapshot_breaks_armor() {
    let mut b = duel(json!({"crWrath": 1, "crWrathS": [0.1, 5]}), json!({}));
    assert_eq!(b.actors[0].wrath_armor_mult(), 1.0);
    b.actors[0].holy_wrath = 3;
    assert!((b.actors[0].wrath_armor_mult() - 1.3 / 1.1).abs() < 1e-5);
}

#[test]
fn a_stagger_cuts_the_actors_own_turn_short() {
    let mut b = battle((0..4).map(|i| actor(i + 1, i % 2, 5 + 2 * i, 5, json!({}))).collect());
    b.active_uid = 0;
    b.actors[0].ap = 5;
    b.stagger(0);
    assert!(!b.actors[0].can_continue_turn());
    b.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b, 0);
    assert_eq!((b.actors[0].is_turn_done, b.turn_queue[b.tq_tail - 1]), (0, 0));
    assert!(on_actor_turn_start(&mut b, 0) && b.actors[0].can_continue_turn());
    assert_eq!((b.actors[0].ap, b.actors[0].stagger_turns), (5, 2));
}

#[test]
fn company_gives_and_takes_defense() {
    // The packet holds the bonus of one comrade.
    let mut b = battle(vec![
        actor(1, 1, 5, 5, json!({"tal": ["legion_discipline"], "mdef": 13, "isUd": true})),
        actor(2, 1, 5, 6, json!({"isUd": true})),
        actor(3, 0, 12, 12, json!({})),
    ]);
    assert_eq!(b.actors[0].effective_mdef(0), 13);
    let away = b.map.neighbors[b.actors[1].tile as usize].into_iter()
        .find(|&t| t >= 0 && b.map.tile_dist(t, b.actors[0].tile) == 2).unwrap();
    assert!(move_actor(&mut b, 1, away, 2, 4, 1));
    assert_eq!(b.actors[0].effective_mdef(0), 10);
}

#[test]
fn the_sanctuary_bursts_with_its_last_pillar() {
    let mut b = battle(vec![
        actor(1, 1, 5, 5, json!({"tal": ["pillar"]})), actor(2, 1, 7, 6, json!({"tal": ["sanctuary"], "mdef": 15, "brav": 75})),
        actor(3, 0, 12, 12, json!({})),
    ]);
    assert_eq!((b.actors[1].effective_mdef(0), b.actors[1].brav), (15, 75));
    b.actors[0].hp = 0;
    on_actor_killed(&mut b, Some(2), 0, false);
    assert_eq!((b.actors[1].r1_mdef_unbaked, b.actors[1].brav), (10.0, 60));
}

#[test]
fn vengeance_scales_the_finished_defense() {
    // 20 defense and 3 stacks: 20 + floor(20 * 0.09).
    let mut b = duel(json!({}), json!({"tal": ["vengeance"], "veng": [3, 6], "mdef": 21}));
    assert_eq!((b.actors[1].effective_mdef(0), b.actors[1].r1_mdef_unbaked), (21, 20.0));
    b.actors[1].talents.vengeance = 6;
    assert_eq!(b.actors[1].effective_mdef(0), 23);
}

#[test]
fn one_strike_favors_a_fresh_target() {
    let hit = |extra: Value| blow(&duel(extra, json!({"hp": 900, "hpMax": 900})));
    let (plain, fresh, met) = (hit(json!({})), hit(json!({"tal": ["one_strike"]})), hit(json!({"tal": ["one_strike"], "met": [2]})));
    assert!((fresh / plain - 1.5).abs() < 0.02 && (met / plain - 1.0).abs() < 0.01, "{plain} {fresh} {met}");
    let mut b = duel(json!({"tal": ["one_strike"]}), json!({"hp": 900, "hpMax": 900}));
    let p = AttackProfile::primary_of(&b.actors[0]);
    execute_attack(&mut b, 0, 1, &p);
    assert_eq!(b.actors[0].talents.met, 2, "a miss counts as well");
}

#[test]
fn resonance_is_spent_by_the_blow() {
    let mut b = duel(json!({"tal": ["insc_resonance"], "insc": [0, 0]}), json!({"isPrey": true, "hp": 900, "hpMax": 900}));
    b.actors[1].prey_turns = 2;
    let before = chance(&b);
    let p = AttackProfile::primary_of(&b.actors[0]);
    execute_attack(&mut b, 0, 1, &p);
    assert_eq!(b.actors[0].talents.resonance_round, 1);
    b.actors[0].ap = 9;
    assert_eq!(before - chance(&b), 15);
}

#[test]
fn a_ghostlike_fighter_slips_away_among_friends() {
    let with_friend = |x: i32| {
        battle(vec![
            actor(1, 0, 5, 5, json!({"tal": ["ghostlike"]})), actor(2, 1, 5, 6, json!({})), actor(3, 0, x, 4, json!({})),
        ])
    };
    let slips = |b: &FlatBattleState| crate::hex::slips_away(b, 0, b.actors[0].tile);
    assert!(slips(&with_friend(5)));
    assert!(!slips(&with_friend(9)));
}

#[test]
fn resistance_to_statuses_rolls_like_the_scripts() {
    let share = |extra: Value| {
        let mut b = duel(json!({}), extra);
        (0..4000).filter(|_| b.resists_status(1, true)).count() as f32 / 4000.0
    };
    assert_eq!(share(json!({})), 0.0);
    assert!((share(json!({"hasStRes": true})) - 0.165).abs() < 0.03);
    assert!((share(json!({"physStRes": true})) - 0.33).abs() < 0.03);
}

#[test]
fn a_broken_shield_defends_no_more() {
    let mut b = duel(json!({}), json!({"hasSh": true, "shM": 15, "shR": 20, "shC": 10, "mdef": 25, "rdef": 30}));
    let before = (b.actors[1].effective_mdef(0), b.actors[1].effective_rdef(0));
    damage_shield(&mut b, 1, 40);
    assert!(!b.actors[1].has_shield());
    assert_eq!((b.actors[1].effective_mdef(0), b.actors[1].effective_rdef(0)), (before.0 - 15, before.1 - 20));
}

fn strike(b: &mut FlatBattleState, attacker: usize, target: usize) {
    let p = AttackProfile::primary_of(&b.actors[attacker]);
    b.actors[attacker].ap = 9;
    execute_attack(b, attacker, target, &p);
}

#[test]
fn familiar_opponents_are_read() {
    let mut b = duel(json!({"tal": ["pattern_recognition"], "drv": {"patt": [[2, 6]]}}), json!({"hp": 900, "hpMax": 900}));
    let fresh = chance(&duel(json!({"tal": ["pattern_recognition"]}), json!({"hp": 900, "hpMax": 900})));
    assert_eq!(chance(&b) - fresh, 16);
    strike(&mut b, 0, 1);
    assert_eq!(b.actors[0].talents.drive.insight(1), 17.0);
    strike(&mut b, 1, 0);
    assert_eq!(b.actors[0].talents.drive.insight(1), 18.0, "being attacked teaches as well");
}

#[test]
fn whoever_steps_up_is_held_at_bay_until_he_lands_a_blow() {
    let mut b = battle(vec![
        actor(1, 0, 5, 5, json!({"tal": ["formidable_approach"], "reach": 6})),
        actor(2, 1, 5, 7, json!({"msk": 300, "reach": 3})),
    ]);
    let beside = b.map.neighbors[b.actors[1].tile as usize].into_iter()
        .find(|&t| t >= 0 && b.map.tile_dist(t, b.actors[0].tile) == 1).unwrap();
    assert!(move_actor(&mut b, 1, beside, 2, 4, 1));
    assert_eq!(b.actors[0].talents.drive.at_bay, 2);
    b.rng = FastRng::new(3);
    strike(&mut b, 1, 0);
    assert_eq!(b.actors[0].talents.drive.at_bay, 0);
    // Standing there already is no approach.
    assert_eq!(duel(json!({"tal": ["formidable_approach"]}), json!({})).actors[0].talents.drive.at_bay, 0);
}

#[test]
fn the_rush_of_battle_cheapens_skills_and_ebbs_away() {
    let row = json!(["actives.slash", 4, 9, 1, 1, 0, 9, 100, 0, 0]);
    let slots = json!({"tal": ["rush_of_battle"], "drv": {"rush": [2, 0]}, "skSlots": [row], "skFatRaw": [10.0], "skFatAdd": [0]});
    let mut b = duel(slots, json!({"hp": 900, "hpMax": 900}));
    let price = |b: &FlatBattleState| b.actors[0].adjust_dynamic_skill_ap_fat(Some(0), SSID_PRIMARY_MELEE, 4, 9).1;
    let speed = b.actors[0].stat_initiative();
    assert_eq!(price(&b), 9);
    strike(&mut b, 0, 1);
    strike(&mut b, 0, 1);
    assert_eq!((b.actors[0].talents.drive.rush, price(&b)), ([4, 0], 8));
    b.actors[0].fat = 0;
    assert_eq!(b.actors[0].stat_initiative() - speed, 10.0);
}

#[test]
fn a_linked_soul_bears_its_share() {
    let mut b = battle(vec![
        actor(1, 0, 5, 5, json!({"msk": 300, "dMin": 50, "dMax": 50})),
        actor(2, 1, 5, 6, json!({"tal": ["soul_link"], "mor": 5})), actor(3, 1, 5, 7, json!({"mor": 5})),
    ]);
    assert!(b.actors[1].talents.posture.linked);
    while b.actors[1].hp == 100 { strike(&mut b, 0, 1); }
    let (lost, shared) = (100 - i32::from(b.actors[1].hp), 100 - i32::from(b.actors[2].hp));
    assert_eq!(shared, (lost * 2 + 2) / 3);
}

#[test]
fn rage_rises_with_wounds_and_cools_at_turn_start() {
    let mut b = duel(json!({"msk": 300}), json!({"tal": ["feral_rage"], "hp": 900, "hpMax": 900, "drv": {"feral": 4}}));
    let resolve = b.actors[1].brav;
    while b.actors[1].hp == 900 { strike(&mut b, 0, 1); }
    assert_eq!((b.actors[1].talents.drive.feral, b.actors[1].brav - resolve), (5, 2));
    on_actor_turn_start(&mut b, 1);
    assert_eq!(b.actors[1].talents.drive.feral, 2);
}

#[test]
fn a_trench_needs_a_friend_holding_the_line() {
    let archer = |ally: Value| battle(vec![
        actor(1, 1, 5, 5, json!({"tal": ["entrenched"], "isRng": true, "drv": {"dugin": 2}})),
        actor(2, 1, 5, 6, ally), actor(3, 0, 12, 12, json!({})),
    ]);
    let mut b = archer(json!({}));
    assert!(b.holds_trench(0));
    assert_eq!(b.actors[0].talents.posture.ranged_skill, 9);
    on_actor_turn_start(&mut b, 0);
    assert_eq!((b.actors[0].talents.drive.dug_in, b.actors[0].talents.posture.resolve), (3, 11));
    b.actors[1].stun_turns = 2;
    b.actors[1].effects |= EFF_STUNNED;
    b.refresh_postures();
    assert_eq!(b.actors[0].talents.posture.ranged_skill, 0);
}

#[test]
fn the_vanished_slip_away_once_and_are_seen_again_next_turn() {
    let mut b = duel(json!({"tal": ["vanish"], "msk": 300}), json!({"hp": 1, "hpMax": 50}));
    let foe = b.actors[1].tile;
    let guard = b.actors[0].mdef;
    while b.actors[1].alive() { strike(&mut b, 0, 1); }
    assert_eq!((b.actors[0].talents.drive.hidden, b.actors[0].mdef - guard), ([true, true], 15));
    let start = b.actors[0].tile;
    assert!(crate::hex::slips_away(&b, 0, start));
    crate::combat::move_actor(&mut b, 0, foe, 0, 0, 1);
    assert!(!crate::hex::slips_away(&b, 0, foe));
    on_actor_turn_start(&mut b, 0);
    assert_eq!((b.actors[0].talents.drive.hidden, b.actors[0].mdef), ([false, false], guard));
}

#[test]
fn armor_and_ancestry_steady_the_heart() {
    // 200 armor give 10 points, twice against a loss of morale; pride makes half as much again of all resolve.
    let drop = |tal: Value, mental: bool| {
        let foe = json!({"tal": tal, "brav": 20, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "hp": 999, "hpMax": 999});
        let root = duel(json!({}), foe);
        (0..4000).filter(|&i| {
            let mut b = root.clone();
            b.rng = FastRng::new((i + 1) * 0x9E37_79B9);
            if mental { crate::combat::check_mental(&mut b, 1, -1, 20) } else { crate::combat::check_morale_dir(&mut b, 1, -1, 20) }
            b.actors[1].morale < root.actors[1].morale
        }).count() as f32 / 4000.0
    };
    let near = |x: f32, y: f32| assert!((x - y).abs() < 0.03, "{x} {y}");
    let plain = drop(json!([]), false);
    near(plain - drop(json!(["bulwark"]), false), 0.20);
    near(plain - drop(json!(["family_pride"]), false), 0.10);
    near(drop(json!([]), true) - drop(json!(["bulwark"]), true), 0.0);
}

#[test]
fn a_net_in_the_off_hand_trips_once_a_turn() {
    let mut b = duel(json!({"tal": ["trip_artist"], "offNet": true, "msk": 300, "drv": {"trip": 1}}), json!({"hp": 900, "hpMax": 900}));
    while b.actors[0].talents.drive.tripping { strike(&mut b, 0, 1); }
    assert!(b.actors[1].effects & EFF_STAGGERED != 0);
    b.actors[1].effects &= !EFF_STAGGERED;
    for _ in 0..5 { strike(&mut b, 0, 1); }
    assert!(b.actors[1].effects & EFF_STAGGERED == 0);
}

#[test]
fn a_calm_character_halves_the_difficulty_and_great_resolve_needs_no_roll() {
    let drops = |foe: Value, difficulty: i32, mental: bool| {
        let root = duel(json!({}), foe);
        (0..4000).filter(|&i| {
            let mut b = root.clone();
            b.rng = FastRng::new((i + 1) * 0x9E37_79B9);
            if mental { crate::combat::check_mental(&mut b, 1, -1, difficulty) } else { crate::combat::check_morale_dir(&mut b, 1, -1, difficulty) }
            b.actors[1].morale < root.actors[1].morale
        }).count() as f32 / 4000.0
    };
    let near = |x: f32, y: f32| assert!((x - y).abs() < 0.03, "{x} {y}");
    near(drops(json!({"brav": 80}), -40, false) - drops(json!({"brav": 80, "morE": 0.5}), -40, false), 0.20);
    assert_eq!(drops(json!({"brav": 60, "brvM": 999}), -40, true), 0.0);
}

#[test]
fn a_daze_takes_a_quarter_of_the_whole_stamina() {
    // 107 * 0.5 = 53.5, 107 * 0.375 = 40.125: the cap of 53 alone would give 39.
    let mut b = duel(json!({"fatMax": 53, "stmM": 0.5, "stmB": 107}), json!({}));
    b.actors[0].daze(2);
    assert_eq!(b.actors[0].fat_max, 40);
    b.actors[0].undaze();
    assert_eq!(b.actors[0].fat_max, 53);
}

#[test]
fn the_heretic_hunter_pierces_deeper_and_winds_the_crossbow_on_a_kill() {
    let hunter = |tal: Value| json!({"tal": tal, "rsk": 300, "isXbow": true, "isLoad": true, "isRng": true, "pMaxR": 6, "dirM": 0.5});
    let shoot = |b: &FlatBattleState| AttackProfile { is_ranged: true, ..AttackProfile::primary_of(&b.actors[0]) };
    let harm = |tal: Value, heretic: i32| {
        let b = duel(hunter(tal), json!({"hp": 900, "hpMax": 900, "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "heret": heretic}));
        expected_damage_against(&b, 0, 1, &shoot(&b)).0
    };
    let plain = harm(json!([]), 1);
    assert!(harm(json!(["heretic_bane"]), 1) > plain * 1.15, "{plain}");
    assert_eq!(harm(json!(["heretic_bane"]), 0), plain);
    let mut b = duel(hunter(json!(["heretic_bane"])), json!({"hp": 1}));
    b.actors[0].flags &= !FL_IS_LOADED;
    on_actor_killed(&mut b, Some(0), 1, false);
    assert!(b.actors[0].flags & FL_IS_LOADED != 0);
}

#[test]
fn the_rites_of_the_embalmers_harden_poison_and_infuse() {
    let tough = json!({"hp": 900, "hpMax": 900});
    let plain = blow(&duel(json!({"dirM": 0.4}), json!({"bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100})));
    let boned = blow(&duel(json!({"dirM": 0.4}), json!({"tal": ["rite_armor"], "bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100})));
    assert!(boned < plain, "{plain} {boned}");
    let mut b = duel(json!({"tal": ["rite_poison", "rite_infuse"], "drv": {"riteI": [3, 14]}, "msk": 300, "dMin": 1, "dMax": 1}), tough.clone());
    for _ in 0..40 { strike(&mut b, 0, 1); }
    let (t, mut c) = (b.actors[1], duel(json!({"msk": 300, "dMin": 1, "dMax": 1}), tough));
    assert_eq!((b.actors[0].talents.drive.infusion[0], t.corpse_poison_turns), (0, 2));
    for _ in 0..40 { strike(&mut c, 0, 1); }
    assert!(900 - t.hp >= 42 && 900 - t.hp > 900 - c.actors[1].hp, "{} {}", t.hp, c.actors[1].hp);
    // The hunger feeds on the poison of the same blow.
    let tired = |tal: Value| {
        let mut b = duel(json!({"tal": tal, "msk": 300}), json!({"hp": 900, "hpMax": 900, "fat": 0, "fatMax": 200}));
        (0..20).find_map(|_| { b.actors[1].fat = 0; strike(&mut b, 0, 1); (b.actors[1].hp < 900).then_some(b.actors[1].fat) }).unwrap()
    };
    assert_eq!(tired(json!(["rite_poison", "necro_hunger"])) - tired(json!(["rite_poison"])), 6);
}

#[test]
fn the_lich_takes_the_edge_off_one_blow_a_round() {
    let fight = |lich: bool| {
        let mut b = battle(vec![
            actor(1, 0, 5, 5, json!({"msk": 300})), actor(2, 1, 5, 6, json!({"tal": ["lich_ward"], "hp": 900, "hpMax": 900})),
            actor(3, 1, 12, 12, json!({"isLich": lich})),
        ]);
        let mut lost = Vec::new();
        while lost.len() < 2 {
            let hp = b.actors[1].hp;
            strike(&mut b, 0, 1);
            if b.actors[1].hp < hp { lost.push(hp - b.actors[1].hp); }
        }
        lost
    };
    let (guarded, alone) = (fight(true), fight(false));
    assert!(guarded[0] < guarded[1] && guarded[0] <= 30, "{guarded:?}");
    assert!(alone[0] >= 40, "{alone:?}");
}

#[test]
fn a_tired_shield_catches_less() {
    let caught = |fat: i32| {
        let shield = json!({"hasSh": true, "shM": 20, "shC": 200, "mdef": 60, "fat": fat, "fatMax": 100, "hp": 900, "hpMax": 900});
        let mut b = duel(json!({"msk": 40}), shield);
        let fresh = b.actors.clone();
        (0..400).filter(|_| {
            b.actors.clone_from(&fresh);
            strike(&mut b, 0, 1);
            b.actors[1].sh_cond < 200
        }).count()
    };
    let (fresh, weary) = (caught(0), caught(100));
    assert!(fresh > 120 && weary * 3 < fresh * 2, "{fresh} {weary}");
}

#[test]
fn graceful_evasion_ahead_of_the_shield_expert_sheds_one_point() {
    let left = |first: i32| {
        let mut b = duel(json!({"msk": 1}), json!({"tal": ["graceful_evasion"], "drv": {"evF": first}, "specSh": 1, "mdef": 90, "fat": 50, "fatMax": 100}));
        while b.actors[1].fat == 50 { strike(&mut b, 0, 1); }
        b.actors[1].fat
    };
    assert_eq!((left(0), left(1)), (47, 49));
}

#[test]
fn ignored_shields_come_off_after_the_multiplier_and_before_the_cap() {
    let gain = |target: Value, ranged: bool| {
        let b = duel(json!({"msk": 70, "rsk": 90}), target);
        let mut prof = AttackProfile::primary_of(&b.actors[0]);
        prof.is_ranged = ranged;
        let guarded = calc_hitchance(&b, 0, 1, &prof);
        prof.use_shield = false;
        calc_hitchance(&b, 0, 1, &prof) - guarded
    };
    let spent = json!({"hasSh": true, "shC": 100, "specSh": 1, "mdef": 27, "stV": [75, 50, 30, 12], "stM": [0.9, 0.9, 0.9, 0.9], "fat": 5, "fatMax": 85});
    assert_eq!(gain(spent, false), 17);
    // 62 defense counts as 56, and 31 without the shield.
    let walled = json!({"hasSh": true, "shC": 100, "shR": 25, "specSh": 1, "isSW": true, "rdef": 62, "stV": [75, 50, 36, 62], "stM": [1, 1, 1, 1], "fat": 0, "fatMax": 178});
    assert_eq!(gain(walled, true), 25);
}

#[test]
fn a_monks_recoil_lasts_until_the_blow_after_it() {
    let monk = |extra: i32| json!({"tal": ["penitent"], "hp": 900, "hpMax": 900, "mdef": extra});
    // Out of reach of any roll but the lowest, then easy to hit.
    let miss = |b: &mut FlatBattleState| loop {
        let tired = b.actors[0].fat;
        strike(b, 0, 1);
        if b.actors[0].talents.drive.numb == 1 { return b.actors[0].fat - tired; }
    };
    let mut b = duel(json!({"fatMax": 900}), monk(200));
    let fresh = b.actors[0].effective_msk_float();
    assert!(miss(&mut b) >= 16);
    assert_eq!(fresh - b.actors[0].effective_msk_float(), 5.0);
    // Evaded again: renewed, not deepened.
    miss(&mut b);
    assert_eq!(fresh - b.actors[0].effective_msk_float(), 5.0);
    let mut turned = b.clone();
    turned.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut turned, 0);
    assert_eq!(turned.actors[0].effective_msk_float(), fresh);
    b.actors[1].talents = Default::default();
    strike(&mut b, 0, 1);
    assert_eq!((b.actors[0].talents.drive.numb, b.actors[0].effective_msk_float()), (0, fresh));
    // A packet that already counts the recoil gives the five points back.
    let mut b = duel(json!({"msk": 55, "drv": {"numb": 1}}), json!({"hp": 900, "hpMax": 900}));
    strike(&mut b, 0, 1);
    assert_eq!(b.actors[0].effective_msk_float(), 60.0);
}

#[test]
fn misses_teach_a_quick_learner() {
    let learner = |misses: i32| json!({"perks": ["perk.fast_adaption"], "faSt": misses, "msk": 40});
    let none = chance(&duel(learner(0), json!({})));
    assert_eq!(chance(&duel(learner(2), json!({}))), none + 20);
    // The next miss adds to those he brought along, a hit ends them all.
    let mut seen = [false; 2];
    for seed in 1..60 {
        let mut b = duel(learner(2), json!({"hp": 900, "hpMax": 900})).fast_clone(seed);
        let blow = AttackProfile::primary_of(&b.actors[0]);
        execute_attack(&mut b, 0, 1, &blow);
        let hit = b.actors[1].hp < 900;
        seen[usize::from(hit)] = true;
        assert_eq!(b.actors[0].fa_stacks, if hit { 0 } else { 3 });
    }
    assert_eq!(seen, [true; 2]);
}

#[test]
fn a_wary_target_is_harder_to_shoot() {
    let shot = |target| {
        let b = battle(vec![actor(1, 0, 5, 5, json!({"isRng": true, "pMaxR": 7, "wepRMax": 7, "skSlots": [["actives.quick_shot", 4, 10, 1, 7, 0, 13, 100, 0, 35, 137]]})),
            actor(2, 1, 5, 9, target)]);
        let shot = AttackProfile::primary_of(&b.actors[0]);
        assert!(shot.is_ranged);
        calc_hitchance(&b, 0, 1, &shot)
    };
    assert_eq!(shot(json!({"perks": ["perk.anticipation"]})), shot(json!({})) - 10);
}

#[test]
fn the_direct_damage_factor_reaches_the_flesh() {
    let props = |factor: f32| json!({"dmgM": [1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1.5, 0, 0, 1, 1, 1, factor]});
    let armored = || json!({"bArm": 300, "bArmMax": 300, "hArm": 300, "hArmMax": 300, "dmgM": [1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1.5, 0, 0, 1, 1, 1]});
    let mut hurt = [1.0, 2.0].map(|factor| {
        let mut attacker = props(factor);
        attacker.as_object_mut().unwrap().extend(json!({"dMin": 150, "dMax": 150}).as_object().unwrap().clone());
        blow(&duel(attacker, armored()))
    });
    hurt.sort_by(f32::total_cmp);
    assert!(hurt[1] > hurt[0] + 20.0, "{hurt:?}");
}

#[test]
fn a_crowd_does_not_hinder_a_long_weapon() {
    let long = json!({"side": 1, "reach": 7, "pMaxR": 2, "wepRMax": 2, "wepM": 1, "skSlots": [["actives.impale", 6, 15, 1, 2, 0, 9, 100, 0, 40, 137]]});
    let against = |others: Vec<Value>| {
        let mut all = vec![actor(1, 0, 5, 5, json!({"reach": 4})), actor(2, 1, 5, 6, long.clone())];
        all.extend(others);
        let b = battle(all);
        assert_eq!(b.actors[1].reach, 7);
        calc_hitchance(&b, 1, 0, &AttackProfile::primary_of(&b.actors[1]))
    };
    // One more man of the company beside the long weapon.
    assert_eq!(against(vec![actor(3, 0, 5, 7, json!({"reach": 4}))]), against(vec![]));
}

#[test]
fn a_spear_thrown_at_a_shield_stays_in_it() {
    let thrower = json!({"isRng": true, "isThrow": true, "ammo": 1, "pMaxR": 4, "skSlots": [["actives.throw_spear", 4, 12, 2, 4, 20, 13, 100, 0, 45, 137]]});
    let shield = json!({"hasSh": true, "shC": 90, "shM": 15, "shR": 15});
    let far = |target: &Value| battle(vec![actor(1, 0, 5, 5, thrower.clone()), actor(2, 1, 5, 8, target.clone())]);
    let throw = |b: &FlatBattleState| {
        let i = (0..usize::from(b.actors[0].n_skill_slots)).find(|&i| b.actors[0].skill_slots[i].sec_flags16() & SEC_FL_SHIELD_BREAK != 0).unwrap();
        AttackProfile::from_secondary_slot(&b.actors[0], b.actors[0].skill_slots[i], b.actors[0].slot_dmg_meta[i], Some(i))
    };
    for seed in 1..40 {
        let mut b = far(&shield).fast_clone(seed);
        assert!(b.actors[1].has_shield());
        let blow = throw(&b);
        assert_eq!(calc_hitchance(&b, 0, 1, &blow), 100);
        assert!(execute_attack(&mut b, 0, 1, &blow));
        assert!(b.actors[1].hp == 100 && b.actors[1].sh_cond < 90, "seed {seed}: {} hp, shield {}", b.actors[1].hp, b.actors[1].sh_cond);
    }
    let bare = far(&json!({}));
    assert!(expected_damage_against(&bare, 0, 1, &throw(&bare)).0 > 10.0);
}

#[test]
fn old_wounds_invite_the_coup_de_grace() {
    let ruthless = || json!({"hasCdG": true});
    let sound = blow(&duel(ruthless(), json!({})));
    assert!((blow(&duel(ruthless(), json!({"wounds": 1}))) / sound - 1.2).abs() < 0.03);
    assert_eq!(blow(&duel(json!({}), json!({"wounds": 1}))), blow(&duel(json!({}), json!({}))));
}

#[test]
fn a_dagger_master_slips_under_the_reach_of_those_yet_to_act() {
    let against = |perks: Value, target: Value| {
        let mut target = target;
        target["reach"] = json!(6);
        let mut b = duel(json!({"reach": 1, "wepM": 256, "perks": perks}), target);
        b.active_uid = 0;
        assert_ne!(b.actors[0].flags2 & FL2_HAS_DAGGER_WEP, 0);
        chance(&b)
    };
    let (master, plain) = (json!(["perk.mastery.dagger"]), json!([]));
    assert!(against(master.clone(), json!({})) >= against(plain.clone(), json!({})) + 15);
    assert_eq!(against(master, json!({"turnDone": 1})), against(plain, json!({"turnDone": 1})));
}

#[test]
fn a_dagger_in_both_hands_wards_off_those_who_come_later() {
    // 90 initiative give 9 points, for tired men as well.
    let knife = |more: Value| {
        let mut v = json!({"wepM": 256, "dmgM": [1, 1.25, 1, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1.5, 0, 0, 1, 1, 1]});
        v.as_object_mut().unwrap().extend(more.as_object().unwrap().clone());
        v
    };
    let against = |target: Value| {
        let b = duel(json!({}), target);
        assert!(b.actors[1].flags2 & FL2_HAS_DAGGER_WEP != 0);
        chance(&b)
    };
    let fresh = against(knife(json!({})));
    assert_eq!(against(knife(json!({"turnDone": 1}))), fresh - 9);
    assert_eq!(against(knife(json!({"turnStarted": 1}))), fresh - 9);
    assert_eq!(against(knife(json!({"turnDone": 1, "hasSh": true, "shC": 90, "shM": 0, "shR": 0}))), fresh);
}

#[test]
fn a_flail_passes_the_shield_but_not_the_wall() {
    let lash = json!({"msk": 80, "skSlots": [["actives.lash", 4, 17, 1, 1, 0, 17, 100, 0, 30, 133]]});
    let swing = |target: Value| {
        let b = duel(lash.clone(), target);
        let i = (0..usize::from(b.actors[0].n_skill_slots)).find(|&i| b.actors[0].skill_slots[i].ssid == ssid_from_name("actives.lash")).unwrap();
        let a = &b.actors[0];
        let blow = if a.primary_attack_slot_idx() == Some(i) { AttackProfile::primary_slot_of(a, i as i8) }
            else { AttackProfile::from_secondary_slot(a, a.skill_slots[i], a.slot_dmg_meta[i], Some(i)) };
        calc_hitchance(&b, 0, 1, &blow)
    };
    // `mdef` holds the 15 points of the shield, and 15 more behind a wall.
    let shield = |mdef: i32, wall: bool| json!({"mdef": mdef, "hasSh": true, "shC": 90, "shM": 15, "shR": 15, "isSW": wall});
    let bare = swing(json!({"mdef": 10}));
    assert_eq!(swing(shield(25, false)), bare);
    assert_eq!(swing(shield(40, true)), bare - 15);
}

#[test]
fn a_phalanx_lengthens_the_reach_the_client_sends() {
    let spearman = json!({"hasPhx": true, "hasSh": true, "shC": 40, "shM": 15, "shR": 15, "wepM": 32, "reach": 5});
    let beside = |ally: Value| {
        let b = battle(vec![actor(1, 0, 5, 5, spearman.clone()), actor(2, 1, 5, 6, json!({"reach": 5})), actor(3, 0, 5, 4, ally)]);
        (chance(&b), b.actors[0].reach)
    };
    let (alone, reach) = beside(json!({}));
    assert_eq!(reach, 5);
    assert_eq!(beside(spearman.clone()), (alone + 5, 5));
    // A pole hammer is no part of it, a pike is.
    let pole = |meta: i32| json!({"is2H": true, "wepM": 1, "pMaxR": 2,
        "skSlots": [["actives.impale", 6, 15, 1, 2, 0, 1, 100, 100, 30, meta]]});
    assert_eq!(beside(pole(133)).0, alone);
    assert_eq!(beside(pole(137)).0, alone + 5);
}

#[test]
fn javelins_and_throwing_spears_bite_deeper_into_cavalry_and_their_shields() {
    use crate::combat::{expected_hit_against, throw_spear_shield_damage};
    use crate::policy::{
        ATTACK_PRIMARY_KIND, QH_SUB_BAG_THROW, QH_SWAP_KIND,
        cavalry_weight, execute_qh_swap, generate_candidates_rs,
    };

    let cav_mnt = || json!({"on": 1, "fam": "horse", "tier": 2, "dur": 100, "durM": 100, "pT": 50, "pL": 10, "fat": 0, "fatM": 90, "sh": 0.3});
    let javelin = json!({
        "isRng": true, "isThrow": true, "ammo": 5, "pMinR": 2, "pMaxR": 4,
        "dMin": 40, "dMax": 40, "armM": 0.85, "dirM": 0.45,
        "skSlots": [["actives.throw_javelin", 4, 14, 2, 4, 20, 13, 100, 0, 45, 137]]
    });
    let throw_axe = json!({
        "isRng": true, "isThrow": true, "ammo": 5, "pMinR": 2, "pMaxR": 4,
        "dMin": 40, "dMax": 40, "armM": 1.10, "dirM": 0.35, "wepM": 512,
        "skSlots": [["actives.throw_axe", 4, 14, 2, 4, 15, 13, 100, 0, 35, 133]]
    });
    let throw_spear = json!({
        "isRng": true, "isThrow": true, "ammo": 1, "pMinR": 2, "pMaxR": 4,
        "dMin": 50, "dMax": 50, "armM": 1.10, "dirM": 0.45,
        "skSlots": [["actives.throw_spear", 4, 12, 2, 4, 20, 13, 100, 0, 45, 137]]
    });

    // 1. Unshielded damage: `throw_javelin` and `throw_spear` gain +25% vs cavalry (1.25x unshared hit), `throw_axe` stays 1.0x.
    for (name, wep, want_mult) in [("javelin", &javelin, 1.25f32), ("throw_spear", &throw_spear, 1.25f32), ("throw_axe", &throw_axe, 1.0f32)] {
        let b_foot = battle(vec![actor(1, 0, 5, 5, wep.clone()), actor(2, 1, 5, 8, json!({"bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100}))]);
        let b_cav = battle(vec![actor(1, 0, 5, 5, wep.clone()), actor(2, 1, 5, 8, json!({"bArm": 100, "bArmMax": 100, "hArm": 100, "hArmMax": 100, "mt": cav_mnt()}))]);
        let p = AttackProfile::primary_of(&b_foot.actors[0]);
        assert!((crate::combat::anti_cavalry(&b_foot.actors[0], &p).0 - want_mult).abs() < 1e-5, "{name} anti_cavalry");
        let h_foot = expected_hit_against(&b_foot, 0, 1, &p);
        let h_cav = expected_hit_against(&b_cav, 0, 1, &p);
        assert!(
            (h_cav.unshared.1 / h_foot.unshared.1 - want_mult).abs() < 0.02,
            "{name}: cav unshared wear {} vs foot {} (want {want_mult}x)",
            h_cav.unshared.1,
            h_foot.unshared.1
        );
    }

    // 2. Shielded damage: `throw_spear` deals 32 shield damage (+40 fatigue) vs shielded footman, and 40 shield damage (+25%, +40 fatigue)
    // vs shielded cavalry — shattering a 40-durability cavalry shield in one guaranteed auto-hit!
    let mut b_sh_foot = battle(vec![
        actor(1, 0, 5, 5, throw_spear.clone()),
        actor(2, 1, 5, 8, json!({"hasSh": true, "shC": 40, "shM": 15, "shR": 15, "isSW": true, "fat": 0, "fatMax": 100})),
    ]);
    let mut b_sh_cav = battle(vec![
        actor(1, 0, 5, 5, throw_spear.clone()),
        actor(2, 1, 5, 8, json!({"hasSh": true, "shC": 40, "shM": 15, "shR": 15, "isSW": true, "fat": 0, "fatMax": 100, "mt": cav_mnt()})),
    ]);
    let sp_prof = AttackProfile::primary_of(&b_sh_foot.actors[0]);
    assert!(sp_prof.lodges_in_shield_of(&b_sh_foot.actors[1]));
    assert_eq!(throw_spear_shield_damage(&b_sh_foot.actors[0], &b_sh_foot.actors[1]), 32);
    assert_eq!(throw_spear_shield_damage(&b_sh_cav.actors[0], &b_sh_cav.actors[1]), 40);

    assert!(execute_attack(&mut b_sh_foot, 0, 1, &sp_prof));
    assert_eq!((b_sh_foot.actors[1].sh_cond, b_sh_foot.actors[1].has_shield(), b_sh_foot.actors[1].fat), (8, true, 40));

    assert!(execute_attack(&mut b_sh_cav, 0, 1, &sp_prof));
    assert_eq!((b_sh_cav.actors[1].sh_cond, b_sh_cav.actors[1].has_shield(), b_sh_cav.actors[1].fat), (0, false, 40));
    assert_eq!(b_sh_cav.actors[1].effects & EFF_SHIELDWALL, 0, "broken shield drops Shieldwall");

    // 3. Policy & enemy AI parity:
    // - Enemy `cavalry_weight` gives 1.12x to unmounted `throw_javelin` / `throw_spear` vs cavalry (1.0x for `throw_axe`).
    let b_ew = battle(vec![
        actor(1, 0, 5, 8, json!({"mt": cav_mnt()})),
        actor(2, 1, 5, 5, javelin),
        actor(3, 1, 6, 5, throw_axe),
    ]);
    assert!((cavalry_weight(&b_ew, 1, 0, &AttackProfile::primary_of(&b_ew.actors[1])) - 1.12).abs() < 1e-5);
    assert_eq!(cavalry_weight(&b_ew, 2, 0, &AttackProfile::primary_of(&b_ew.actors[2])), 1.0);

    // - Player primary `throw_spear` candidates rank shielded cavalry (1-shot shield shatter at 40 cond) ahead of identical shielded footman!
    let b_pol = battle(vec![
        actor(1, 0, 5, 5, throw_spear),
        actor(2, 1, 4, 8, json!({"hasSh": true, "shC": 40, "shM": 15, "shR": 15})),
        actor(3, 1, 6, 8, json!({"hasSh": true, "shC": 40, "shM": 15, "shR": 15, "mt": cav_mnt()})),
    ]);
    let cands = generate_candidates_rs(&b_pol, 0, 16);
    let pri_targets: Vec<i16> = cands.iter().filter(|c| c.kind == ATTACK_PRIMARY_KIND).map(|c| c.target_uid).collect();
    assert!(pri_targets.contains(&1) && pri_targets.contains(&2), "got {pri_targets:?}");
    assert_eq!(pri_targets[0], 2, "shielded cavalry must outrank shielded footman for throw_spear: {pri_targets:?}");

    // - Bag javelin Quick Hands swap (`QH_SUB_BAG_THROW`) boosts priority when cavalry is at range 2..=4 and equips piercing anti-cav throw.
    let swapper = json!({"hasQH": true, "bagJav": true, "bagSlots": [[2, 4, 14, 2, 4, 20, 35, 50, 85, 45, 5, 2, 0, 0]]});
    let b_bag_foot = battle(vec![actor(1, 0, 5, 5, swapper.clone()), actor(2, 1, 5, 8, json!({}))]);
    let mut b_bag_cav = battle(vec![actor(1, 0, 5, 5, swapper), actor(2, 1, 5, 8, json!({"mt": cav_mnt()}))]);
    let p_foot = generate_candidates_rs(&b_bag_foot, 0, 16)
        .into_iter().find(|c| c.kind == QH_SWAP_KIND && c.dest_tile == QH_SUB_BAG_THROW).unwrap().prio_q;
    let p_cav = generate_candidates_rs(&b_bag_cav, 0, 16)
        .into_iter().find(|c| c.kind == QH_SWAP_KIND && c.dest_tile == QH_SUB_BAG_THROW).unwrap().prio_q;
    assert!(p_cav > p_foot, "bag javelin swap priority vs cav ({p_cav}) > vs foot ({p_foot})");
    assert!(execute_qh_swap(&mut b_bag_cav, 0, QH_SUB_BAG_THROW));
    assert!((crate::combat::anti_cavalry(&b_bag_cav.actors[0], &AttackProfile::primary_of(&b_bag_cav.actors[0])).0 - 1.25).abs() < 1e-5);

    // - Live-JSON `bagSlots` `throwing_spear` (`bfl = 2 | 64 = 66`, `hit_bonus = 0`, `ammo = 1`) swapped via Quick Hands:
    // equips `+20` hit bonus, `SEC_FL_SHIELD_BREAK`, `sh_dmg = 32`, and shatters a 40-condition cavalry shield in 1 throw (+40 fatigue).
    let tspear_swapper = json!({"hasQH": true, "bagJav": true, "bagSlots": [[2, 4, 12, 2, 4, 0, 45, 70, 110, 45, 1, 66, 0, 0]]});
    let mut b_bag_sp = battle(vec![
        actor(1, 0, 5, 5, tspear_swapper),
        actor(2, 1, 5, 8, json!({"hasSh": true, "shC": 40, "shM": 15, "shR": 15, "isSW": true, "fat": 0, "fatMax": 100, "mt": cav_mnt()})),
    ]);
    assert!(execute_qh_swap(&mut b_bag_sp, 0, QH_SUB_BAG_THROW));
    assert_eq!((b_bag_sp.actors[0].pri_hit_b, b_bag_sp.actors[0].sh_dmg), (20, 32));
    let swapped_sp = AttackProfile::primary_of(&b_bag_sp.actors[0]);
    assert_ne!(swapped_sp.sec_flags & SEC_FL_SHIELD_BREAK, 0);
    assert_eq!(swapped_sp.hit_bonus, 20);
    assert!((crate::combat::anti_cavalry(&b_bag_sp.actors[0], &swapped_sp).0 - 1.25).abs() < 1e-5);
    assert!(execute_attack(&mut b_bag_sp, 0, 1, &swapped_sp));
    assert_eq!((b_bag_sp.actors[1].sh_cond, b_bag_sp.actors[1].has_shield(), b_bag_sp.actors[1].fat), (0, false, 40));
}
