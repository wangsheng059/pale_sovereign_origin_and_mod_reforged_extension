//! Second blows, a monk's fists, and iron's woe (`combat/doubles.rs`).

use super::{scene, unit};
use crate::combat::*;
use serde_json::json;

/// Mean wound and armor loss of one blow of unit 0, who knows `tal`, against a man who knows `his` and wears `plate`.
fn blow(tal: &[&str], his: &[&str], plate: i16) -> (f32, f32) {
    const TRIES: i32 = 1500;
    let mut fighter = unit(1, 1, 6, 8);
    (fighter["tal"], fighter["msk"]) = (json!(tal), json!(200));
    if tal.contains(&"monk") {
        fighter["noWep"] = json!(true);
    }
    let mut man = unit(2, 0, 6, 9);
    (man["tal"], man["brav"], man["mdef"]) = (json!(his), json!(100), json!(-50));
    let start = scene(vec![fighter, man]);
    let (mut hp, mut armor) = (0, 0);
    let mut b = start.clone();
    for _ in 0..TRIES {
        let rng = b.rng;
        b = start.clone();
        b.rng = rng;
        b.active_uid = 0;
        (b.actors[1].hp, b.actors[1].hp_max, b.actors[1].body_arm, b.actors[1].head_arm) = (2000, 2000, plate, plate);
        (b.actors[0].fat, b.actors[0].fat_max) = (0, 100);
        let p = AttackProfile::primary_of(&b.actors[0]);
        assert!(execute_attack(&mut b, 0, 1, &p));
        hp += 2000 - i32::from(b.actors[1].hp);
        armor += 2 * i32::from(plate) - i32::from(b.actors[1].body_arm + b.actors[1].head_arm);
    }
    (hp as f32 / TRIES as f32, armor as f32 / TRIES as f32)
}

#[test]
fn a_second_blow_comes_as_often_as_the_perk_says() {
    let (_, one) = blow(&[], &[], 1000);
    for (tal, share) in [(vec!["twin"], 1.20), (vec!["twin", "florentine"], 1.25), (vec!["monk"], 1.55)] {
        let (_, both) = blow(&tal, &[], 1000);
        assert!((both / one - share).abs() < 0.09, "{tal:?}: {} times the armor damage", both / one);
    }
}

#[test]
fn breath_wounds_through_armor_and_faith_keeps_it_off() {
    let (plain, _) = blow(&[], &[], 1000);
    let (qi, _) = blow(&["qi"], &[], 1000);
    // 95 of 100 blows land, and each has cost its own fatigue first.
    assert!((qi - plain - 17.5).abs() < 2.0, "18 to 23 percent of the fatigue left, got {}", qi - plain);
    let (plain, kept) = (blow(&[], &[], 0).0, blow(&[], &["spirit"], 0).0);
    assert!((kept / plain - 0.45).abs() < 0.12, "0.55 percent per point of resolve, got {}", kept / plain);
}

#[test]
fn woe_of_iron_takes_a_share_of_the_armor_left() {
    let (_, plain) = blow(&[], &[], 1000);
    let (_, woe) = blow(&["woe"], &[], 1000);
    let rest = (1000.0 - plain) * 0.08;
    assert!((woe - plain - rest).abs() < 6.0, "{} instead of {rest}", woe - plain);
}

#[test]
fn champions_wither_and_the_mummy_answers_wounds_with_miasma() {
    let mut ghost = unit(1, 1, 6, 8);
    ghost["skSlots"] = json!([["actives.ph_champ_ghastly_touch", 4, 10, 1, 1, 0, 9], ["actives.ph_champ_horrific_scream", 6, 0, 1, 2, 0, 0]]);
    let mut mummy = unit(2, 0, 6, 9);
    (mummy["tal"], mummy["beastN"], mummy["mdef"], mummy["hp"], mummy["hpMax"]) = (json!(["mummy_miasma"]), json!(99), json!(-200), json!(400), json!(400));
    let mut b = scene(vec![ghost, mummy]);
    b.active_uid = 0;
    let p = AttackProfile::primary_of(&b.actors[0]);
    while b.actors[1].hp == 400 {
        b.actors[0].ap = 9;
        assert!(execute_attack(&mut b, 0, 1, &p));
    }
    assert!(b.actors[1].beast.size < 99, "the count starts again");
    let mut man = unit(2, 0, 6, 9);
    man["mdef"] = json!(-200);
    let mut ghost = unit(1, 1, 6, 8);
    ghost["skSlots"] = json!([["actives.ph_champ_ghastly_touch", 4, 10, 1, 1, 0, 9]]);
    let mut b = scene(vec![ghost, man]);
    b.active_uid = 0;
    while b.actors[1].hp == 140 {
        b.actors[0].ap = 9;
        assert!(execute_attack(&mut b, 0, 1, &p));
    }
    assert!(b.actors[1].withered_turns > 0);
}
