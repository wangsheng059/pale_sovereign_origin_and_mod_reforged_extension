//! Monsters as the live client sends them, and what sets each apart.

use super::{scene, unit};
use crate::policy::step_actor_regime;
use crate::{combat::*, enemy_bc::*, state::*};
use serde_json::{json, Value};

/// An enemy with the numbers probed in the game: hp, armor of body and head, ap, skill, defense, resolve, damage.
fn monster(id: i64, x: i64, y: i64, n: [i64; 9], slots: Value) -> Value {
    let mut m = unit(id, 1, x, y);
    for (key, v) in [("hp", n[0]), ("hpMax", n[0]), ("bArm", n[1]), ("bArmMax", n[1]), ("hArm", n[2]), ("hArmMax", n[2]),
        ("ap", n[3]), ("apMax", n[3]), ("msk", n[4]), ("mdef", n[5]), ("brav", n[6]), ("dMin", n[7]), ("dMax", n[8])]
    {
        m[key] = json!(v);
    }
    m["fatMax"] = json!(400);
    m["noWep"] = json!(true);
    m["nonPC"] = json!(true);
    m["skSlots"] = slots;
    m
}

fn lindwurm(x: i64, y: i64) -> Value {
    let mut m = monster(2, x, y, [1100, 400, 200, 7, 65, 5, 180, 0, 0], json!([["actives.gorge", 4, 15, 1, 2, 0, 9, 100, 150, 35, 3]]));
    m["isLind"] = json!(true);
    m
}

fn tail(x: i64, y: i64) -> Value {
    let mut m = monster(3, x, y, [1100, 400, 200, 7, 65, 5, 180, 0, 0], json!([
        ["actives.tail_slam", 4, 20, 1, 1, -5, 11, 100, 150, 35, 5],
        ["actives.tail_slam_big", 4, 25, 1, 1, -5, 11, 100, 150, 35, 5],
        ["actives.tail_slam_split", 4, 25, 1, 1, 0, 11, 100, 150, 35, 5],
        ["actives.tail_slam_zoc", 4, 10, 1, 1, 0, 9, 100, 150, 35, 5],
        ["actives.move_tail", 6, 15, 1, 1, 0, 8, 100, 0, 0, 0]
    ]));
    m["isLind"] = json!(true);
    m
}

fn alp(id: i64, x: i64, y: i64) -> Value {
    monster(id, x, y, [100, 0, 0, 10, 0, 10, 100, 10, 25], json!([
        ["actives.alp_teleport", 0, 0, 1, 99, 0, 8, 100, 0, 0, 0],
        ["actives.nightmare", 4, 10, 1, 2, 0, 1, 100, 0, 100, 17],
        ["actives.sleep", 4, 5, 1, 2, 0, 1, 100, 0, 0, 17]
    ]))
}

fn schrat(x: i64, y: i64) -> Value {
    let mut m = monster(2, x, y, [600, 0, 0, 7, 70, 15, 200, 70, 100], json!([
        ["actives.uproot", 5, 25, 1, 1, 0, 11, 100, 0, 50, 9],
        ["actives.uproot_zoc", 5, 25, 1, 1, 0, 11, 100, 0, 50, 9],
        ["actives.grow_shield", 5, 50, 0, 0, 0, 0, 100, 0, 0, 0]
    ]));
    m["rcR"] = json!(4);
    m
}

fn sapling(id: i64, x: i64, y: i64) -> Value {
    monster(id, x, y, [75, 0, 0, 7, 80, 15, 150, 0, 0], json!([
        ["actives.uproot_small_zoc", 5, 25, 1, 1, 0, 11, 100, 0, 50, 9],
        ["actives.rf_schrat_small_root", 6, 25, 1, 1, 0, 9, 100, 0, 0, 17]
    ]))
}

fn unhold(x: i64, y: i64) -> Value {
    let mut m = monster(2, x, y, [500, 0, 0, 9, 70, 5, 130, 40, 80], json!([
        ["actives.sweep", 4, 20, 1, 1, 0, 11, 100, 0, 40, 5],
        ["actives.fling_back", 4, 20, 1, 1, 0, 9, 100, 0, 0, 17],
        ["actives.unstoppable_charge", 6, 30, 1, 3, 0, 9, 100, 0, 0, 1],
        ["actives.sweep_zoc", 99, 30, 1, 1, 0, 1, 100, 0, 40, 5]
    ]));
    m["isBeast"] = json!(true);
    m
}

fn spider(id: i64, x: i64, y: i64) -> Value {
    let mut m = monster(id, x, y, [60, 20, 20, 11, 60, 15, 75, 20, 40], json!([
        ["actives.spider_bite", 6, 10, 1, 1, 0, 9, 100, 0, 30, 1],
        ["actives.web", 6, 25, 1, 1, 0, 9, 100, 0, 0, 17]
    ]));
    m["isBeast"] = json!(true);
    m["canWeb"] = json!(true);
    m["canPois"] = json!(true);
    m
}

fn golem(id: i64, x: i64, y: i64, size: usize) -> Value {
    let (hp, skill, damage) = [(110, 65, [35, 45]), (220, 75, [70, 90]), (440, 80, [105, 135])][size - 1];
    monster(id, x, y, [hp, 110, 110, 8, skill, -5, 999, damage[0], damage[1]], json!([
        ["actives.headbutt", 6, 15, 1, 1, 0, 9, 100, 0, 50, 5],
        ["actives.throw_golem", 6, 15, 2, 5, 0, 5, 100, 0, 40, 5],
        ["actives.merge_golem", 6, 25, 0, 0, 0, 0, 100, 0, 0, 0]
    ]))
}

fn ghoul(id: i64, x: i64, y: i64, size: usize) -> Value {
    let (hp, skill, damage) = [(80, 60, [25, 40]), (200, 70, [40, 60]), (380, 80, [55, 80])][size - 1];
    let mut slots = json!([["actives.ghoul_claws", 4, 6, 1, 1, 0, 9, 100, 0, 10, 3], ["actives.gruesome_feast", 6, 25, 0, 0, 0, 8, 100, 0, 0, 0]]);
    if size == 3 {
        slots.as_array_mut().unwrap().push(json!(["actives.swallow_whole", 9, 25, 1, 1, 0, 9, 100, 0, 0, 1]));
    }
    let mut m = monster(id, x, y, [hp, 0, 0, 9, skill, 10, 110, damage[0], damage[1]], slots);
    m["nachT"] = json!(if size == 3 { 3 } else { 1 });
    m
}

fn hexe(x: i64, y: i64) -> Value {
    monster(2, x, y, [80, 25, 0, 9, 0, 5, 160, 0, 0], json!([
        ["actives.charm", 5, 15, 1, 8, 0, 9, 100, 0, 0, 17],
        ["actives.hex", 3, 5, 1, 8, 0, 1, 100, 0, 0, 1]
    ]))
}

/// An enemy who stands still and is hit by everything.
fn target(id: i64, x: i64, y: i64) -> Value {
    let mut m = unit(id, 0, x, y);
    m["mdef"] = json!(-200);
    m["brav"] = json!(0);
    m
}

fn ready(b: &mut FlatBattleState, uid: usize) {
    assert!(on_actor_turn_start(b, uid));
}

fn step(b: &mut FlatBattleState, uid: usize) -> u8 {
    step_actor_regime(b, uid, crate::policy::REGIME_ENEMY_BC)
}

/// Share of the enemies that the score takes as dealt with.
fn cleared(b: &FlatBattleState) -> f32 {
    compute_pve_loss_and_clear_fracs(b).1
}

fn strike(b: &mut FlatBattleState, atk: usize, tgt: usize) -> bool {
    let p = AttackProfile::primary_of(&b.actors[atk]);
    b.actors[atk].ap = 9;
    execute_attack_report_hit(b, atk, tgt, &p).1
}

#[test]
fn a_lindwurm_bites_with_what_the_skill_brings() {
    let b = scene(vec![target(1, 5, 5), lindwurm(7, 5)]);
    let p = AttackProfile::primary_of(&b.actors[1]);
    assert_eq!((p.ap_cost, p.max_r), (4, 2));
    let (hp, armor) = expected_damage_against(&b, 1, 0, &p);
    assert!(hp > 80.0 && armor == 0.0, "80 to 140 on bare skin, got {hp}");
}

#[test]
fn both_halves_of_a_lindwurm_live_and_die_together() {
    let mut b = scene(vec![target(1, 5, 4), lindwurm(5, 5), tail(5, 6)]);
    assert_eq!((b.actors[1].other_half(), b.actors[2].other_half()), (Some(2), Some(1)));
    apply_direct_hp_damage(&mut b, 0, 2, 300);
    assert_eq!((b.actors[1].hp, b.actors[2].hp), (800, 800));
    apply_direct_hp_damage(&mut b, 0, 1, 900);
    assert!(!b.actors[1].alive() && !b.actors[2].alive());
}

#[test]
fn a_tail_follows_its_head_and_does_not_count_twice() {
    let one = scene(vec![target(1, 5, 1), lindwurm(5, 5)]);
    let mut b = scene(vec![target(1, 5, 1), lindwurm(5, 5), tail(5, 9)]);
    assert!((cleared(&one) - cleared(&b)).abs() < 1e-3);
    ready(&mut b, 2);
    assert_eq!(step(&mut b, 2), 1);
    assert_eq!(b.map.tile_dist(b.actors[1].tile, b.actors[2].tile), 1);
    assert_eq!(b.actors[2].ap, 1, "six points of its seven");
    assert_eq!(step(&mut b, 2), 0);
}

#[test]
fn a_tail_slams_all_around_only_against_three() {
    // On a full ring of `n` men besides the head; the big slam costs 25 fatigue, the ordinary one 20.
    let fatigue = |n: usize| {
        let open = scene(vec![target(1, 12, 12), lindwurm(5, 6), tail(5, 5)]);
        let ring = open.map.neighbors[open.actors[2].tile as usize].into_iter().filter(|&t| open.is_tile_free(t)).take(n);
        let mut units = vec![target(1, 12, 12), lindwurm(5, 6), tail(5, 5)];
        units.extend(ring.enumerate().map(|(i, t)| target(10 + i as i64, i64::from(t / 16), i64::from(t % 16))));
        let mut b = scene(units);
        ready(&mut b, 2);
        assert_eq!(step(&mut b, 2), 1);
        assert_eq!(b.actors[2].ap, 3);
        assert!(b.actors[3..b.n_actors].iter().any(|a| a.hp < 140));
        b.actors[2].fat
    };
    assert_eq!([fatigue(1), fatigue(5)], [20, 25]);
}

#[test]
fn lindwurm_blood_eats_the_armor_of_whoever_cuts_it() {
    let mut me = target(1, 5, 5);
    for key in ["bArm", "bArmMax", "hArm", "hArmMax"] {
        me[key] = json!(200);
    }
    let mut naked = lindwurm(5, 6);
    [naked["bArm"], naked["hArm"], naked["mdef"]] = [json!(0), json!(0), json!(-200)];
    let mut b = scene(vec![me, naked]);
    while !strike(&mut b, 0, 1) {}
    assert_eq!(b.actors[0].beast.acid_turns, 3);
    b.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b, 0);
    assert_eq!((b.actors[0].body_arm, b.actors[0].head_arm, b.actors[0].beast.acid_turns), (180, 180, 2));
}

#[test]
fn an_alp_puts_to_sleep_and_then_haunts() {
    let mut b = scene(vec![target(1, 5, 5), alp(2, 5, 7)]);
    // Resolve 0 against a test 35 harder leaves the least chance; try until it fails.
    while !b.actors[0].is_sleeping() {
        ready(&mut b, 1);
        b.actors[1].ap = 4;
        assert_eq!(step(&mut b, 1), 1);
    }
    assert_eq!(b.actors[0].beast.sleep_turns, 3);
    let mut awake = b.clone();
    for _ in 0..3 {
        on_actor_turn_start(&mut awake, 0);
    }
    assert!(!awake.actors[0].is_sleeping(), "three turns of his own");
    b.actors[1].ap = 4;
    let armor = b.actors[0].body_arm;
    assert_eq!(step(&mut b, 1), 1);
    let lost = 140 - b.actors[0].hp;
    assert!((25..=30).contains(&lost), "lost {lost}");
    assert!(!b.actors[0].is_sleeping() && b.actors[0].body_arm == armor);
}

#[test]
fn a_brave_man_sleeps_less_and_dreams_better() {
    let mut brave = target(1, 5, 5);
    brave["brav"] = json!(80);
    let b = scene(vec![brave, alp(2, 5, 7)]);
    assert_eq!(crate::policy::nightmare_damage(&b, 0), 5);
}

#[test]
fn alps_slip_away_when_one_is_hurt() {
    let mut b = scene(vec![target(1, 5, 5), alp(2, 5, 4), alp(3, 12, 12), unit(4, 0, 12, 13)]);
    let before = [b.actors[1].tile, b.actors[2].tile];
    b.active_uid = 0;
    apply_direct_hp_damage(&mut b, 0, 1, 20);
    assert!(b.actors[1].alive() && b.actors[1].tile != before[0] && b.actors[2].tile != before[1]);
    for alp in 1..3 {
        assert_eq!(b.occ_actor[b.actors[alp].tile as usize], alp as i16);
    }
    let mut tough = b.clone();
    tough.actors[1].effects |= EFF_NET;
    let held = tough.actors[1].tile;
    apply_direct_hp_damage(&mut tough, 0, 2, 20);
    assert_eq!(tough.actors[1].tile, held, "one in a net stays");
}

#[test]
fn a_schrat_uproots_a_line_and_grows_its_shield_against_one() {
    let mut b = scene(vec![target(1, 5, 5), schrat(5, 4), target(3, 5, 6)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert!(b.actors[0].hp < 140 && b.actors[2].hp < 140 && !b.actors[1].has_shield());
    assert!(b.actors[0].effects & EFF_STAGGERED != 0);

    let mut b = scene(vec![target(1, 5, 5), schrat(5, 4)]);
    ready(&mut b, 1);
    let bare = b.actors[1].taken_mult();
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!((b.actors[1].sh_cond, b.actors[0].hp), (32, 140));
    assert!((b.actors[1].taken_mult() / bare - 0.3).abs() < 1e-3);
}

#[test]
fn a_struck_schrat_sheds_a_sapling_that_acts_at_once() {
    let mut b = scene(vec![target(1, 5, 5), schrat(5, 4)]);
    apply_direct_hp_damage(&mut b, 0, 1, 59);
    assert_eq!(b.n_actors, 2, "not for less than a tenth");
    apply_direct_hp_damage(&mut b, 0, 1, 60);
    assert_eq!(b.n_actors, 3);
    let small = b.actors[2];
    assert!(small.alive_on_map() && small.beast.kind == BeastKind::Sapling && b.map.tile_dist(small.tile, b.actors[1].tile) == 1);
    assert_eq!(b.actors[..b.n_actors].iter().filter(|a| a.side == 1 && !a.is_summon()).count(), 1, "it does not count as an enemy to beat");
}

#[test]
fn a_sapling_entangles_and_withers() {
    let mut b = scene(vec![target(1, 5, 5), sapling(2, 5, 4)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert!(b.actors[0].is_rooted() && !b.actors[1].alive());
    // Against somebody already held it does nothing at all.
    let mut b = scene(vec![target(1, 5, 5), sapling(2, 5, 4)]);
    b.actors[0].effects |= EFF_NET;
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 0);
    assert_eq!((b.actors[0].hp, b.actors[1].hp), (140, 75));
}

#[test]
fn walking_away_from_a_schrat_costs_the_legs() {
    let mut b = scene(vec![target(1, 5, 5), schrat(5, 4)]);
    b.active_uid = 0;
    let away = b.map.neighbors[b.actors[0].tile as usize].into_iter()
        .find(|&t| b.is_tile_free(t) && b.map.tile_dist(t, b.actors[1].tile) == 2).unwrap();
    move_actor(&mut b, 0, away, 2, 4, 1);
    assert!(b.actors[0].hp < 140 && b.actors[0].is_rooted());
}

#[test]
fn an_unhold_sweeps_men_off_their_feet() {
    let mut b = scene(vec![target(1, 5, 4), unhold(5, 5)]);
    let at = b.actors[0].tile;
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!(b.actors[1].ap, 5);
    assert!(b.actors[0].hp < 140 && b.actors[0].tile != at);
}

#[test]
fn an_unhold_charges_into_the_line_and_knocks_men_about() {
    let mut b = scene(vec![target(1, 5, 9), unhold(5, 5)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!((b.actors[1].ap, b.map.tile_dist(b.actors[1].tile, 5 * 16 + 8)), (3, 0));
    let shaken = b.actors[0].is_stunned() || b.actors[0].effects & EFF_STAGGERED != 0;
    assert!(shaken && b.actors[0].hp == 140, "it hurts nobody");
}

#[test]
fn a_spider_webs_first_and_not_again_for_two_turns() {
    let mut b = scene(vec![target(1, 5, 5), spider(2, 5, 4)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert!(b.actors[0].is_rooted());
    assert_eq!((b.actors[1].ap, b.actors[1].fat), (5, 25));
    b.actors[0].effects &= !EFF_WEB;
    for round in 3..=5 {
        b.round = round;
        b.actors[1].ap = 11;
        assert_eq!(crate::policy::can_spin_web(&b, 1, 0), round == 5);
    }
}

#[test]
fn a_spider_bites_the_webbed_through_their_armor() {
    let mut me = target(1, 5, 5);
    [me["bArm"], me["bArmMax"], me["hArm"], me["hArmMax"]] = [60, 60, 60, 60].map(|v| json!(v));
    let mut b = scene(vec![me, spider(2, 5, 4)]);
    let p = AttackProfile::primary_of(&b.actors[1]);
    let free = expected_damage_against(&b, 1, 0, &p).0;
    b.actors[0].effects |= EFF_WEB;
    let held = expected_damage_against(&b, 1, 0, &p).0;
    assert!(held > 1.9 * free, "{free} then {held}");
}

#[test]
fn small_golems_become_a_big_one() {
    let mut b = scene(vec![target(1, 12, 12), golem(2, 5, 5, 1), golem(3, 5, 4, 1), golem(4, 5, 6, 1)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    let big = b.actors[1];
    assert_eq!((big.beast.size, big.hp, big.hp_max, big.dmg_min, big.ap), (2, 220, 220, 70, 2));
    assert!(!b.actors[2].alive() && !b.actors[3].alive());
}

#[test]
fn a_golem_goes_where_it_can_merge() {
    let mut b = scene(vec![target(1, 14, 14), golem(2, 5, 8, 1), golem(3, 5, 4, 1), golem(4, 5, 6, 1)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    let near = [2, 3].map(|o| b.map.tile_dist(b.actors[1].tile, b.actors[o].tile));
    assert_eq!(near, [1, 1]);
}

#[test]
fn a_big_golem_throws_a_piece_of_itself() {
    let mut b = scene(vec![target(1, 5, 9), golem(2, 5, 5, 3)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    let sizes: Vec<u8> = b.actors[1..b.n_actors].iter().map(|a| a.beast.size).collect();
    assert_eq!(sizes, [2, 1, 2, 1, 1]);
    assert_eq!(b.map.tile_dist(b.actors[2].tile, b.actors[0].tile), 1);
    assert_eq!(b.actors[1].hp, 220);
}

#[test]
fn a_dying_golem_falls_apart() {
    let mut b = scene(vec![target(1, 5, 5), golem(2, 5, 4, 2)]);
    let before = cleared(&b);
    apply_direct_hp_damage(&mut b, 0, 1, 250);
    assert_eq!(b.n_actors, 4);
    assert!(b.actors[2..4].iter().all(|a| a.alive_on_map() && a.beast.size == 1 && a.hp == 110));
    assert!(before < cleared(&b) && cleared(&b) < 0.9, "one gone, two small ones left");
}

#[test]
fn a_ghoul_eats_and_grows() {
    let mut b = scene(vec![target(1, 12, 12), ghoul(2, 5, 5, 1)]);
    let tile = b.actors[1].tile;
    b.corpse_tile[tile as usize] = CORPSE_PRESENT;
    b.actors[1].hp = 30;
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    let fed = b.actors[1];
    assert_eq!((fed.nach_tier, fed.hp, fed.hp_max, fed.ap), (2, 200, 200, 3));
    assert_eq!(b.corpse_tile[tile as usize] & CORPSE_PRESENT, 0);
}

#[test]
fn a_ghoul_comes_with_the_size_its_life_tells() {
    let b = scene(vec![target(1, 12, 12), ghoul(2, 5, 5, 2)]);
    assert_eq!(b.actors[1].nach_tier, 2);
}

#[test]
fn a_great_ghoul_swallows_even_a_man_in_a_net() {
    let mut b = scene(vec![target(1, 5, 5), ghoul(2, 5, 4, 3), unit(3, 0, 12, 12)]);
    b.actors[0].effects |= EFF_NET;
    let mut lone = b.clone();
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!(b.actors[1].swallowed_uid, 0);
    lone.actors[2].hp = 0;
    on_actor_killed(&mut lone, Some(1), 2, false);
    ready(&mut lone, 1);
    step(&mut lone, 1);
    assert_eq!(lone.actors[1].swallowed_uid, -1, "not the last man");
}

#[test]
fn a_hexe_charms_and_hexes_in_one_turn() {
    let mut b = scene(vec![target(1, 5, 8), hexe(5, 10), target(3, 6, 8), target(4, 4, 8)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!(b.actors[1].ap, 4);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!((b.actors[1].ap, b.actors[1].fat), (1, 20));
    assert!(b.actors[1].hex_link_uid >= 0);
}

#[test]
fn a_hexe_hexes_only_when_somebody_can_get_at_her() {
    let mut far = scene(vec![target(1, 5, 3), hexe(5, 10)]);
    ready(&mut far, 1);
    far.actors[1].ap = 4;
    step(&mut far, 1);
    assert!(far.actors[1].hex_link_uid < 0);
}

#[test]
fn a_ghoul_met_with_a_full_belly_does_not_swallow() {
    let mut full = ghoul(2, 5, 4, 3);
    full["skSlots"][2][6] = json!(1);
    let mut b = scene(vec![target(1, 5, 5), full, unit(3, 0, 12, 12)]);
    ready(&mut b, 1);
    step(&mut b, 1);
    assert_eq!(b.actors[1].swallowed_uid, -1);
}

#[test]
fn a_kraken_devours_all_who_are_at_its_maw() {
    let mut b = scene(vec![target(1, 5, 12), kraken(2, 5, 13), target(3, 5, 14), target(4, 5, 3)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!([0, 2, 3].map(|i| b.actors[i].alive()), [false, false, true]);
}

#[test]
fn a_captive_can_only_struggle_and_struggles_better_each_time() {
    let mut b = scene(vec![target(1, 5, 5), kraken(2, 5, 13), arm(3, 11, 5)]);
    ready(&mut b, 2);
    step(&mut b, 2);
    step(&mut b, 2);
    assert!(b.actors[0].is_captive());
    let mut rng = FastRng::new(7);
    let mut tries = |tries: u8| {
        (0..400).filter(|_| {
            let mut c = b.clone();
            c.rng = rng;
            (c.actors[0].break_free_tries, c.actors[0].ap, c.actors[0].fat) = (tries, 9, 0);
            assert!(crate::policy::execute_break_free_rs(&mut c, 0));
            rng = c.rng;
            assert_eq!(c.actors[0].break_free_tries, if c.actors[0].is_captive() { tries + 1 } else { 0 });
            !c.actors[0].is_captive()
        }).count()
    };
    let (first, third) = (tries(0), tries(2));
    assert!((245..315).contains(&first) && (330..385).contains(&third), "{first} and {third} of 400, not 280 and 360");
}

#[test]
fn a_charm_must_break_the_will_twice() {
    let mut sure = target(1, 5, 5);
    sure["brav"] = json!(400);
    let mut b = scene(vec![sure, hexe(5, 10)]);
    ready(&mut b, 1);
    step(&mut b, 1);
    assert_eq!(b.actors[0].effects & EFF_CHARMED, 0);
}

/// A man in good armor on both body and head.
fn clad(id: i64, x: i64, y: i64) -> Value {
    let mut m = target(id, x, y);
    for key in ["bArm", "bArmMax", "hArm", "hArmMax"] {
        m[key] = json!(300);
    }
    m
}

#[test]
fn a_hyena_draws_blood() {
    let mut foe = monster(2, 5, 4, [120, 20, 20, 14, 70, 15, 50, 20, 35], json!([["actives.hyena_bite", 4, 6, 1, 1, 0, 9, 100, 0, 35, 11]]));
    foe["isBeast"] = json!(true);
    let mut b = scene(vec![target(1, 5, 5), foe]);
    while !strike(&mut b, 1, 0) {}
    assert!(b.actors[0].hp <= 134 && b.actors[0].bleed_stacks > 0);
}

#[test]
fn a_hollenhund_bites_through_armor_and_chills_and_numbs() {
    let hound = monster(2, 5, 4, [150, 0, 0, 12, 70, -200, 90, 15, 25], json!([["actives.rf_ethereal_bite", 5, 0, 1, 1, 0, 9, 100, 0, 100, 3]]));
    let mut b = scene(vec![clad(1, 5, 5), hound]);
    while !strike(&mut b, 1, 0) {}
    let me = b.actors[0];
    assert!((115..=125).contains(&me.hp) && me.body_arm == 300 && me.head_arm == 300);
    assert!(me.grave_chill_turns > 0 && me.pale.numb_turns == 0);
    while !strike(&mut b, 0, 1) {}
    assert!(b.actors[0].pale.numb_turns > 0);
}

#[test]
fn a_monster_without_a_plain_attack_is_not_given_one() {
    for monster in [unhold(5, 4), schrat(5, 4), alp(2, 5, 4), hexe(5, 4), sapling(2, 5, 4), tail(5, 4), kraken(2, 5, 4), arm(2, 5, 4), trickster_god(5, 4)] {
        let mut b = scene(vec![target(1, 5, 5), monster]);
        ready(&mut b, 1);
        let (cands, n) = generate_enemy_bc_cands_v6(&b, 1);
        assert!(cands[..n].iter().all(|c| c.act_type != EACT_ATTACK_MELEE), "{:?}: {:?}", b.actors[1].beast.kind, &cands[..n]);
    }
}

fn eggs(x: i64, y: i64) -> Value {
    let mut m = monster(2, x, y, [20, 0, 0, 0, 0, -50, 0, 0, 0], json!([]));
    [m["fatMax"], m["isBeast"], m["turnDone"], m["mor"]] = [json!(0), json!(true), json!(1), json!(5)];
    m
}

#[test]
fn eggs_hatch_four_spiders_and_do_not_hold_up_the_end() {
    let mut b = scene(vec![target(1, 12, 12), eggs(5, 5)]);
    assert!(b.actors[1].is_eggs() && is_battle_over(&b).0, "no combatant is left");
    let mut rounds = 0;
    while b.actors[1].alive() {
        start_new_round(&mut b);
        rounds += 1;
    }
    assert!((4..=8).contains(&rounds), "{rounds}");
    assert_eq!(b.n_actors, 6);
    let spider = b.actors[2];
    assert_eq!((spider.beast.kind, spider.hp, spider.ap, spider.xp_val), (BeastKind::Spider, 60, 11, 50));
    assert!(!is_battle_over(&b).0);
    let p = AttackProfile::primary_of(&spider);
    assert!(p.ap_cost == 6 && p.is_spider_bite && (p.dir_mult - 0.3).abs() < 1e-3);
}

fn kraken(id: i64, x: i64, y: i64) -> Value {
    monster(id, x, y, [3800, 1600, 1600, 9, 999, -15, 999, 0, 0], json!([["actives.kraken_devour", 6, 25, 1, 1, 0, 0, 100, 0, 0, 0]]))
}

fn arm(id: i64, x: i64, y: i64) -> Value {
    monster(id, x, y, [300, 0, 0, 9, 80, 25, 60, 70, 110], json!([
        ["actives.kraken_ensnare", 5, 10, 1, 2, 0, 8, 100, 0, 0, 0],
        ["actives.kraken_move", 4, 1, 1, 8, 0, 8, 100, 0, 0, 0],
        ["actives.kraken_bite", 5, 10, 1, 2, 0, 1, 100, 0, 50, 3]
    ]))
}

#[test]
fn a_tentacle_grips_drags_and_lets_go() {
    let mut b = scene(vec![target(1, 5, 5), kraken(2, 5, 13), arm(3, 11, 5)]);
    let far = b.map.tile_dist(b.actors[0].tile, b.actors[1].tile);
    ready(&mut b, 2);
    assert_eq!(step(&mut b, 2), 1, "comes up near the man");
    assert_eq!(step(&mut b, 2), 1);
    assert!(b.actors[0].is_rooted() && b.actors[0].ensnared && b.actors[2].tile < 0 && b.actors[2].alive());
    let mut held = b.clone();
    for _ in 0..2 {
        ready(&mut held, 0);
        held.round += 1;
    }
    assert_eq!(held.map.tile_dist(held.actors[0].tile, held.actors[1].tile), 1, "from {far} away");
    ready(&mut held, 1);
    assert_eq!(step(&mut held, 1), 1);
    assert!(!held.actors[0].alive() && held.actors[2].tile >= 0);
    while b.actors[0].is_rooted() {
        [b.actors[0].ap, b.actors[0].fat] = [9, 0];
        assert!(crate::policy::execute_break_free_rs(&mut b, 0));
    }
    assert_eq!(b.map.tile_dist(b.actors[0].tile, b.actors[2].tile), 1);
    assert!((270..=285).contains(&b.actors[2].hp));
}

#[test]
fn a_kraken_feels_every_arm_it_loses() {
    let mut b = scene(vec![target(1, 5, 5), kraken(2, 5, 13), arm(3, 5, 6)]);
    apply_direct_hp_damage(&mut b, 0, 2, 300);
    assert_eq!(b.actors[1].hp, 3800 - 190);
    let arms = |b: &FlatBattleState| b.actors[..b.n_actors].iter().filter(|a| a.beast.kind == BeastKind::Tentacle && a.alive()).count();
    assert_eq!(arms(&b), 8);
    apply_direct_hp_damage(&mut b, 0, 1, 3700);
    assert_eq!(arms(&b), 0);
    assert_eq!(is_battle_over(&b), (true, 0));
}

#[test]
fn an_enraged_kraken_has_its_arms_bite_and_crush() {
    let mut b = scene(vec![target(1, 5, 5), kraken(2, 5, 13), arm(3, 5, 6)]);
    b.actors[0].effects |= EFF_NET;
    ready(&mut b, 2);
    assert_eq!(step(&mut b, 2), 0, "nobody to grip, and it has no jaws yet");
    b.actors[1].hp = 1900;
    let mut bitten = b.clone();
    for _ in 0..20 {
        if bitten.actors[0].hp < 140 || !bitten.actors[0].alive() { break; }
        bitten.actors[2].ap = 9;
        assert_eq!(step(&mut bitten, 2), 1);
    }
    assert!(bitten.actors[0].hp <= 70);
    b.actors[0].ensnared = true;
    b.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b, 0);
    assert!((125..=130).contains(&b.actors[0].hp));
}

fn trickster_god(x: i64, y: i64) -> Value {
    monster(2, x, y, [2200, 140, 140, 9, 95, 20, 999, 100, 130], json!([
        ["actives.gore", 6, 20, 3, 10, 0, 9, 100, 0, 40, 5],
        ["actives.teleport", 3, 10, 1, 30, 0, 8, 100, 0, 0, 0],
        ["actives.rf_gore_zoc_skill", 999, 999, 1, 1, 0, 1, 100, 0, 40, 5]
    ]))
}

#[test]
fn the_trickster_god_appears_and_runs_men_down() {
    let mut b = scene(vec![clad(1, 5, 5), trickster_god(14, 14), clad(3, 5, 6)]);
    ready(&mut b, 1);
    let far = b.actors[1].tile;
    assert_eq!(step(&mut b, 1), 1);
    assert!(b.actors[1].tile != far && b.actors[1].ap == 6);
    assert_eq!(step(&mut b, 1), 1);
    assert!(b.actors[1].ap == 0 && [0, 2].iter().all(|&o| b.actors[o].effects & EFF_STAGGERED != 0));
}

#[test]
fn a_matriarch_breeds_little_ones_and_then_big_ones() {
    let queen = monster(2, 5, 5, [600, 100, 100, 12, 80, 20, 200, 60, 80], json!([
        ["actives.spider_bite", 6, 10, 1, 1, 0, 9, 100, 0, 30, 1], ["actives.spider_boss_web_spawn", 2, 5, 1, 1, 0, 8, 100, 0, 0, 0]
    ]));
    let mut b = scene(vec![target(1, 12, 12), queen]);
    ready(&mut b, 1);
    while b.actors[1].beast.uses < 2 {
        assert_eq!(step(&mut b, 1), 1);
    }
    assert_eq!((b.n_actors, b.actors[2].hp, b.actors[3].msk), (4, 25, 40));
    b.actors[1].hp = 300;
    ready(&mut b, 1);
    b.actors[1].ap = 12;
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!((b.actors[4].hp, b.actors[4].ap_max), (300, 12));
}

#[test]
fn a_great_serpent_spits_poison_twice_a_turn() {
    let boss = monster(2, 5, 3, [500, 100, 100, 12, 90, 20, 200, 60, 80], json!([
        ["actives.serpent_bite", 5, 5, 1, 1, 0, 9, 100, 0, 30, 9], ["actives.serpent_boss_spit", 4, 15, 1, 2, 0, 13, 100, 50, 40, 9]
    ]));
    let mut me = target(1, 5, 5);
    [me["hp"], me["hpMax"]] = [json!(900), json!(900)];
    let mut b = scene(vec![me, boss]);
    ready(&mut b, 1);
    for ap in [8, 4] {
        assert_eq!(step(&mut b, 1), 1);
        assert_eq!(b.actors[1].ap, ap);
    }
    assert!(b.actors[0].hp < 900 && b.actors[0].spider_poison_turns > 0);
    assert_eq!(b.actors[1].beast.uses, 2);
}

#[test]
fn a_ghoul_lord_eats_its_own_when_hurt() {
    let lord = monster(2, 5, 5, [900, 100, 100, 9, 90, 20, 200, 60, 80], json!([
        ["actives.ghoul_claws", 4, 6, 1, 1, 0, 9, 100, 0, 10, 3], ["actives.ghoul_boss_swallow", 7, 20, 1, 1, 0, 1, 100, 0, 0, 1],
        ["actives.ghoul_boss_devour_ally", 5, 15, 1, 1, 0, 8, 100, 0, 0, 0]
    ]));
    let mut b = scene(vec![target(1, 12, 12), lord, ghoul(3, 5, 6, 1)]);
    b.actors[1].hp = 200;
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!((b.actors[1].hp, b.actors[2].alive()), (900, false));
}

#[test]
fn the_client_tells_how_long_things_last() {
    let mut me = target(1, 5, 5);
    [me["isSleep"], me["sleepT"], me["acidT"]] = [json!(true), json!(2), json!(1)];
    let mut acts = spider(2, 5, 4);
    acts["coolT"] = json!(2);
    let mut done = spider(3, 5, 6);
    [done["coolT"], done["turnDone"]] = [json!(2), json!(1)];
    let mut big = golem(4, 9, 9, 1);
    big["beastN"] = json!(3);
    let mut head = lindwurm(2, 2);
    head["id"] = json!(6);
    let mut other = lindwurm(2, 5);
    other["id"] = json!(7);
    let mut end = tail(2, 3);
    [end["id"], end["bodyId"]] = [json!(8), json!(7)];
    let b = scene(vec![me, acts, done, big, head, other, end]);
    assert_eq!((b.actors[0].beast.sleep_turns, b.actors[0].beast.acid_turns), (2, 1));
    assert_eq!([1, 2].map(|u| b.actors[u].beast.ready_round), [3, 4], "round 2 is still to come for the first");
    assert_eq!(b.actors[3].beast.size, 3);
    assert_eq!(b.actors[6].other_half(), Some(5));
}

#[test]
fn walking_away_from_a_lindwurm_tail_stuns_or_dazes() {
    let mut b = scene(vec![target(1, 5, 5), lindwurm(5, 3), tail(5, 4)]);
    [b.actors[0].hp, b.actors[0].hp_max] = [900, 900];
    let away = b.map.neighbors[b.actors[0].tile as usize].into_iter()
        .find(|&t| b.is_tile_free(t) && b.map.tile_dist(t, b.actors[2].tile) == 2).unwrap();
    b.active_uid = 0;
    let seen = [1, 2, 3, 4, 5, 6, 7, 8].map(|seed| {
        let mut b = b.clone();
        b.rng = FastRng::new(seed);
        move_actor(&mut b, 0, away, 2, 4, 1);
        (b.actors[0].stun_turns, b.actors[0].daze_turns)
    });
    assert!(seen.contains(&(1, 0)) && seen.contains(&(0, 2)), "{seen:?}");
}

#[test]
fn a_direction_is_the_place_among_the_neighbors() {
    let b = scene(vec![unit(1, 0, 5, 5)]);
    for tile in [5 * 16 + 5, 6 * 16 + 5] {
        for (dir, next) in b.map.neighbors[tile].into_iter().enumerate() {
            assert_eq!(b.map.direction_to(tile as i16, next), dir);
            assert_eq!(b.map.direction_to(tile as i16, b.map.neighbors[next as usize][dir]), dir);
        }
    }
}

#[test]
fn an_unhold_sweeps_only_beside_it_and_leaves_friends_alone() {
    let mut friend = unit(3, 1, 4, 5);
    friend["mdef"] = json!(-200);
    let mut b = scene(vec![target(1, 5, 4), unhold(5, 5), friend, target(4, 5, 3)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!((b.actors[2].hp, b.actors[3].hp), (140, 140));
}
