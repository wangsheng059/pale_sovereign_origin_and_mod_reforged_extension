//! Monsters as the live client sends them, and what sets each apart.

use super::{scene, unit};
use crate::policy::step_actor_regime;
use crate::{combat::*, state::*};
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
    let mut b = scene(vec![target(1, 5, 5), hexe(5, 10), target(3, 8, 5)]);
    ready(&mut b, 1);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!(b.actors[1].ap, 4);
    assert_eq!(step(&mut b, 1), 1);
    assert_eq!((b.actors[1].ap, b.actors[1].fat), (1, 20));
    assert!(b.actors[1].hex_link_uid >= 0);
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
