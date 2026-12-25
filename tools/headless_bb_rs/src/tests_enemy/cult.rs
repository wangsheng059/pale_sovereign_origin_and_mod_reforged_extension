//! Cultists, monks, the sword of lightning, the lich and the champion direwolf.

use super::{scene, unit, SLASH};
use crate::policy::step_by_script;
use crate::{combat::*, state::*};
use serde_json::{json, Value};

fn with(mut u: Value, slots: Value) -> Value {
    u["skSlots"] = slots;
    u["brav"] = json!(60);
    u
}

fn man(id: i64, x: i64, y: i64) -> Value {
    let mut m = unit(id, 0, x, y);
    m["mdef"] = json!(-200);
    m["brav"] = json!(20);
    m
}

fn turn(b: &mut FlatBattleState, uid: usize) {
    assert!(on_actor_turn_start(b, uid));
}

fn row(sid: &str, ap: i64, fat: i64, near: i64, far: i64) -> Value {
    json!([sid, ap, fat, near, far, 0, 9])
}

#[test]
fn a_catcher_holds_a_man_and_beats_him_until_hurt() {
    let catcher = with(unit(2, 1, 6, 8), json!([["actives.strike", 5, 10, 1, 2, 0, SLASH], row("actives.catch_enemy", 6, 25, 2, 2), row("actives.rattle", 7, 15, 2, 2)]));
    let mut b = scene(vec![man(1, 6, 6), catcher]);
    turn(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert!(b.actors[0].is_rooted() && b.actors[1].beast.holds == 0);
    b.actors[0].hp = 140;
    turn(&mut b, 1);
    let hp = b.actors[0].hp + b.actors[0].body_arm;
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert!(b.actors[0].hp + b.actors[0].body_arm < hp && b.actors[0].daze_turns > 0);
    let mut hurt = b.clone();
    hurt.actors[0].side = 0;
    let p = AttackProfile::primary_of(&hurt.actors[0]);
    (hurt.actors[1].tile, hurt.actors[1].mdef) = (hurt.actors[1].tile, -200);
    let mut p = p;
    p.max_r = 2;
    hurt.actors[0].ap = 9;
    assert!((0..20).any(|_| {
        hurt.actors[0].ap = 9;
        execute_attack(&mut hurt, 0, 1, &p);
        hurt.actors[1].beast.holds < 0
    }));
    assert!(!hurt.actors[0].is_rooted(), "pain opens the catcher's hands");
}

#[test]
fn a_sacrifice_drives_the_cult_on_for_a_turn_and_blinds_its_enemies() {
    let priest = with(unit(2, 1, 6, 10), json!([row("actives.sacrifice_ally", 7, 5, 1, 1)]));
    let mut lamb = unit(3, 1, 6, 11);
    lamb["tgtAttr"] = json!(0.1);
    let mut b = scene(vec![man(1, 6, 3), priest, lamb, unit(4, 1, 9, 10)]);
    b.actors[2].tgt_attr = 0.1;
    let skill = |b: &FlatBattleState, i: usize| b.actors[i].raw_msk();
    let before = [0, 3].map(|i| skill(&b, i));
    let defense = b.actors[0].effective_mdef(0);
    turn(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert!(!b.actors[2].alive());
    assert_eq!([0, 3].map(|i| skill(&b, i)), [before[0] - 10.0, before[1] + 10.0]);
    assert!(b.actors[0].effective_mdef(0) < defense);
    let ends = |b: &mut FlatBattleState| {
        b.actors[3].is_turn_done = 1;
        b.actors[3].turn_started = 1;
        on_actor_turn_end(b, 3);
        b.actors[3].beast.rite
    };
    assert_eq!(ends(&mut b), 1, "not in the round it was made");
    b.round += 1;
    assert_eq!(ends(&mut b), 0);
}

#[test]
fn a_chant_lifts_the_cult_and_shakes_its_enemies() {
    let rows = json!([row("actives.mod_dark_chant", 5, 25, 1, 5)]);
    let priest = with(unit(2, 1, 6, 10), rows);
    let mut b = scene(vec![man(1, 6, 6), priest, unit(3, 1, 7, 10), unit(4, 1, 5, 10)]);
    b.actors[1].r1_msk_unbaked = 80.0;
    for i in [2, 3] {
        b.actors[i].morale = MORALE_FLEEING;
    }
    let mut lifted = 0;
    for seed in 1..60 {
        let mut c = b.clone();
        c.rng = FastRng::new(seed);
        turn(&mut c, 1);
        if step_by_script(&mut c, 1) == Some(1) && c.actors[1].fat == 25 {
            lifted += c.actors[2..4].iter().filter(|a| a.morale > MORALE_FLEEING).count();
            c.actors[1].ap = 9;
            assert!(step_by_script(&mut c, 1) != Some(1) || c.actors[1].fat == 25, "once a turn");
        }
    }
    assert!(lifted > 20, "{lifted}");
}

#[test]
fn a_high_priest_calls_four_more_every_third_round() {
    let priest = with(unit(2, 1, 6, 12), json!([row("actives.summon_reinforcements", 0, 25, 1, 1), row("actives.sacrifice_ally", 7, 5, 1, 1)]));
    let mut b = scene(vec![man(1, 13, 5), priest, unit(3, 1, 9, 12)]);
    turn(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert_eq!(b.n_actors, 7);
    assert!((3..7).all(|i| b.map.pos_x[b.actors[i].tile as usize] <= 5 && b.map.tile_dist(b.actors[0].tile, b.actors[i].tile) > 7));
    assert!((3..7).all(|i| b.actors[i].is_turn_done == 1), "they act from the next round on");
    assert_eq!(step_by_script(&mut b, 1), None);
}

#[test]
fn a_monk_heals_once_and_kicks_men_away() {
    let monk = with(unit(2, 1, 6, 8), json!([row("actives.bp_aug.laying_on_hands", 6, 40, 1, 1), row("actives.bp_aug.monk_kick", 5, 25, 1, 1)]));
    let mut b = scene(vec![man(1, 6, 7), monk, unit(3, 1, 6, 9)]);
    b.actors[2].hp = 50;
    let resolve = b.actor_effective_bravery(1);
    turn(&mut b, 1);
    let healed = |knows: bool| (1..60).filter_map(|seed| {
        let mut c = b.clone();
        c.rng = FastRng::new(seed);
        c.actors[1].taste.no_healer = !knows;
        step_by_script(&mut c, 1);
        (c.actors[2].hp > 50).then_some(c)
    }).collect::<Vec<_>>();
    let often = healed(true);
    assert!((35..58).contains(&often.len()), "now and then he kicks instead: {}", often.len());
    assert!(healed(false).is_empty());
    b = often[0].clone();
    assert_eq!(b.actors[2].hp, 50 + (resolve * 0.2) as i16);
    assert!(!b.actors[1].has_skill_slot(SSID_LAY_HANDS));
    b.actors[0].body_arm_max = 0;
    let kicked = (1..80).filter(|&seed| {
        let mut c = b.clone();
        c.rng = FastRng::new(seed);
        (c.actors[1].ap, c.actors[1].fat) = (9, 0);
        step_by_script(&mut c, 1) == Some(1) && c.map.tile_dist(c.actors[0].tile, c.actors[1].tile) == 3
    }).count();
    assert!(kicked > 15, "{kicked} of 79");
}

#[test]
fn a_sword_of_lightning_strikes_three_in_a_row() {
    let swordsman = with(unit(2, 1, 6, 6), json!([["actives.slash_lightning", 4, 10, 1, 1, 0, SLASH]]));
    let mut b = scene(vec![man(1, 6, 7), swordsman, man(3, 6, 8), man(4, 6, 9), man(5, 6, 10)]);
    for a in b.actors.iter_mut() {
        (a.body_arm, a.head_arm) = (300, 300);
    }
    turn(&mut b, 1);
    let p = AttackProfile::primary_of(&b.actors[1]);
    for _ in 0..10 {
        b.actors[1].ap = 9;
        if execute_attack_report_hit(&mut b, 1, 0, &p).1 {
            break;
        }
    }
    assert!((10..=20).contains(&(140 - b.actors[2].hp)) && (10..=20).contains(&(140 - b.actors[3].hp)));
    assert_eq!(b.actors[4].hp, 140);
}

#[test]
fn a_heavy_stone_dazes() {
    let mut slinger = with(unit(2, 1, 6, 6), json!([["actives.sling_stone", 4, 8, 1, 6, 0, 13], ["actives.sling_heavy_stone", 6, 15, 1, 5, 0, 13]]));
    (slinger["isRng"], slinger["rsk"], slinger["ammo"], slinger["isThrow"]) = (json!(true), json!(300), json!(0), json!(true));
    let mut b = scene(vec![man(1, 6, 10), slinger]);
    turn(&mut b, 1);
    let slot = b.actors[1].find_skill_slot_idx(SSID_SECONDARY_ATTACK).unwrap();
    let a = &b.actors[1];
    let p = AttackProfile::from_secondary_slot(a, a.skill_slots[slot], a.slot_dmg_meta[slot], Some(slot));
    assert!((p.dmg_mult - 55.0 / 35.0).abs() < 1e-3);
    assert!(p.dazes);
    assert!((0..20).any(|_| {
        b.actors[1].ap = 9;
        b.actors[1].fat = 0;
        // He has looked for a better place already.
        b.actors[1].tiles_moved = 1;
        assert_eq!(step_by_script(&mut b, 1), Some(1), "it does more than a plain stone");
        assert_eq!(b.actors[1].ap, 3);
        b.actors[0].daze_turns > 0
    }));
}

fn lich(x: i64, y: i64, rows: Value) -> Value {
    let mut m = with(unit(2, 1, x, y), rows);
    (m["ap"], m["apMax"], m["mor"]) = (json!(12), json!(12), json!(5));
    m
}

#[test]
fn a_lich_marks_a_column_and_strikes_it_a_turn_later() {
    let mut b = scene(vec![man(1, 6, 3), lich(6, 14, json!([row("actives.lightning_storm", 5, 0, 1, 99)])), man(3, 6, 5), man(4, 9, 5)]);
    turn(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert!(b.actors[1].beast.storm >= 0 && b.actors[..4].iter().all(|a| a.hp == a.hp_max));
    b.round += 1;
    turn(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert!(b.actors[0].hp < 140 && b.actors[2].hp < 140 && b.actors[3].hp == 140);
    assert_eq!(step_by_script(&mut b, 1), None, "and rests for a turn");
}

#[test]
fn a_lich_raises_all_the_dead_once_and_sends_skulls() {
    let mut b = scene(vec![man(1, 2, 2), lich(6, 14, json!([row("actives.raise_all_undead", 6, 0, 0, 0), row("actives.flying_skulls", 3, 0, 0, 0)]))]);
    let free: Vec<usize> = (0..b.map.n_tiles).filter(|&t| b.occ_actor[t] < 0).take(7).collect();
    for &t in &free {
        b.corpse_tile[t] = CORPSE_PRESENT;
    }
    turn(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert_eq!((b.n_actors, b.actors[1].ap), (9, 6));
    assert!(free.iter().all(|&t| b.occ_actor[t] >= 0));
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert_eq!((b.n_actors, b.actors[1].ap), (21, 3), "twelve, with no phylactery left");
    assert!(b.actors[9].has_skill_slot(SSID_EXPLODE));
    assert_eq!(step_by_script(&mut b, 1), None);
}

#[test]
fn a_lich_lifts_the_ground_first_and_calls_images_once_the_dead_have_risen() {
    let spells = json!([row("actives.lightning_storm", 5, 0, 1, 99), row("actives.raise_all_undead", 6, 0, 0, 0),
        row("actives.geomancy", 3, 0, 0, 0), row("actives.geomancy_once", 6, 0, 0, 0), row("actives.mirror_image", 3, 0, 0, 0)]);
    let mut b = scene(vec![man(1, 2, 2), lich(6, 14, spells.clone())]);
    turn(&mut b, 1);
    let under = b.actors[1].tile as usize;
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert_eq!((b.actors[1].ap, b.map.levels[under]), (6, 0), "no phylactery stands");
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert_eq!((b.actors[1].ap, b.map.levels[under]), (3, 3));
    assert_eq!((step_by_script(&mut b, 1), b.n_actors), (None, 2), "no images before the dead have been called");

    let mut mage = lich(6, 14, spells);
    mage["lichS"] = json!(3);
    let mut b = scene(vec![man(1, 2, 2), mage]);
    turn(&mut b, 1);
    b.actors[1].ap = 6;
    assert_eq!(step_by_script(&mut b, 1), Some(1), "the ground again");
    assert_eq!((step_by_script(&mut b, 1), b.n_actors, b.actors[1].ap), (Some(1), 6, 0));
    assert!(b.actors[2..6].iter().all(|a| a.hp_max == 1 && b.map.tile_dist(a.tile, b.actors[0].tile) >= 5));
}

#[test]
fn a_head_wolf_howls_for_its_shaken_pack_and_breaks_out_when_surrounded() {
    let rows = json!([["actives.werewolf_bite", 4, 6, 1, 1, 0, SLASH], row("actives.direwolf_warcry", 2, 10, 0, 0), row("actives.direwolf_line_breaker", 3, 15, 1, 1)]);
    let mut b = scene(vec![man(1, 6, 3), with(unit(2, 1, 6, 10), rows), unit(3, 1, 7, 10), unit(4, 1, 6, 12)]);
    turn(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1).filter(|_| b.actors[1].beast.ready_round > 0), None, "nobody needs it");
    b.actors[1].ap = 9;
    for i in [2, 3] {
        (b.actors[i].morale, b.actors[i].fat) = (MORALE_FLEEING, 30);
    }
    let mut rallied = 0;
    for seed in 1..40 {
        let mut c = b.clone();
        c.rng = FastRng::new(seed);
        assert_eq!(step_by_script(&mut c, 1), Some(1));
        assert_eq!((c.actors[2].fat, c.actors[1].beast.ready_round), (5, 4));
        rallied += c.actors[2..4].iter().filter(|a| a.morale == MORALE_WAVERING || a.morale > MORALE_FLEEING).count();
    }
    assert!(rallied > 20, "{rallied}");

    let tile = b.actors[1].tile;
    for i in [2, 3] {
        (b.actors[i].side, b.actors[i].morale) = (0, MORALE_STEADY);
    }
    let ring = b.map.neighbors[tile as usize];
    let ring: Vec<i16> = ring.into_iter().filter(|&t| t >= 0).collect();
    for i in [0, 2, 3] {
        b.occ_actor[b.actors[i].tile as usize] = -1;
    }
    for (i, &t) in [0, 2, 3].iter().zip(&ring) {
        b.actors[*i].tile = t;
        b.occ_actor[t as usize] = *i as i16;
    }
    let extra = b.actors[0];
    b.add_actor(extra, ring[3]).unwrap();
    b.actors[1].beast.ready_round = 200;
    let left = (1..60).filter(|&seed| {
        let mut c = b.clone();
        c.rng = FastRng::new(seed);
        (c.actors[1].ap, c.actors[1].fat) = (12, 0);
        step_by_script(&mut c, 1) == Some(1) && c.actors[1].tile != tile
    }).count();
    assert!((8..50).contains(&left), "{left} of 59");
}

#[test]
fn a_man_to_be_sacrificed_follows_the_priest_and_does_not_fight() {
    let mut b = scene(vec![man(1, 3, 3), unit(2, 1, 9, 10), unit(3, 1, 5, 10), unit(4, 1, 5, 4)]);
    (b.actors[2].tgt_attr, b.actors[1].tgt_attr) = (0.1, 1.5);
    turn(&mut b, 2);
    assert_eq!(step_by_script(&mut b, 2), Some(2), "the priest goes first");
    b.actors[1].is_turn_done = 1;
    assert_eq!(step_by_script(&mut b, 2), Some(1));
    assert!(b.map.tile_dist(b.actors[2].tile, b.actors[1].tile) < 4);
    b.actors[2].tile = b.map.neighbors[b.actors[1].tile as usize][0];
    assert_eq!(step_by_script(&mut b, 2), Some(0));
}

#[test]
fn a_sacrifice_comes_before_the_chant() {
    let priest = with(unit(2, 1, 6, 10), json!([row("actives.mod_dark_chant", 5, 25, 1, 5), row("actives.sacrifice_ally", 7, 5, 1, 1)]));
    let mut lamb = unit(3, 1, 6, 11);
    lamb["tgtA"] = json!(10);
    let mut start = scene(vec![man(1, 6, 6), priest, lamb]);
    assert!((start.actors[2].tgt_attr - 0.1).abs() < 0.01, "the client tells how little he is worth");
    turn(&mut start, 1);
    for seed in 1..20 {
        let mut b = start.clone();
        b.rng = FastRng::new(seed);
        assert_eq!(step_by_script(&mut b, 1), Some(1));
        assert!(!b.actors[2].alive());
    }
}

#[test]
fn a_priest_who_chants_walks_to_his_own() {
    let walks = |chants: bool| {
        let rows = if chants { json!([["actives.impale", 6, 15, 1, 2, 0, SLASH], row("actives.mod_dark_chant", 5, 25, 1, 5)]) } else { json!([["actives.impale", 6, 15, 1, 2, 0, SLASH]]) };
        let mut units = vec![man(1, 1, 1), with(unit(2, 1, 13, 13), rows)];
        units.extend((0..5).map(|i| unit(3 + i, 1, 6 + i, 9)));
        let mut start = scene(units);
        start.actors[1].wait_spent = 1;
        turn(&mut start, 1);
        let near = |b: &FlatBattleState| (2..7).filter(|&i| b.map.tile_dist(b.actors[1].tile, b.actors[i].tile) <= 5).count();
        let before = near(&start);
        (1..41).filter(|&seed| {
            let mut b = start.clone();
            b.rng = FastRng::new(seed);
            step_by_script(&mut b, 1) == Some(1) && near(&b) > before
        }).count()
    };
    assert!((5..30).contains(&walks(true)), "{} of 40", walks(true));
    assert_eq!(walks(false), 0, "the others leave it to the model");
}

#[test]
fn a_kick_is_repeated_on_whoever_stands_his_ground() {
    // Kicks out of 200 that cost him the monk's surplus of resolve once, and twice.
    let kicks = |plate: i64, tal: &[&str]| {
        let mut monk = with(unit(2, 1, 6, 8), json!([row("actives.bp_aug.monk_kick", 5, 25, 1, 1)]));
        monk["tal"] = json!(tal);
        let mut foe = man(1, 6, 7);
        for (key, value) in [("hp", 1000), ("hpMax", 1000), ("bArm", plate), ("bArmMax", plate)] {
            foe[key] = json!(value);
        }
        let mut start = scene(vec![foe, monk]);
        start.actors[1].r1_msk_unbaked = 300.0;
        turn(&mut start, 1);
        let gap = (start.actor_effective_bravery(1) - start.actor_effective_bravery(0)) as i16;
        let mut n = [0, 0];
        for seed in 1..201 {
            let mut b = start.clone();
            b.rng = FastRng::new(seed);
            step_by_script(&mut b, 1);
            match (1000 - b.actors[0].hp) / gap {
                1 => n[0] += 1,
                2 => n[1] += 1,
                _ => {}
            }
        }
        n
    };
    let heavy = kicks(320, &["monk", "qi"]);
    assert!(heavy[1] > 2 * heavy[0], "{heavy:?}: four times in five");
    let light = kicks(100, &["monk", "qi"]);
    assert!(light[0] > 100 && light[1] == 0, "{light:?}: the first kick sends him away");
    let untrained = kicks(320, &["qi"]);
    assert!(untrained[0] > 100 && untrained[1] == 0, "{untrained:?}");
}

#[test]
fn a_kick_on_a_rider_or_behind_a_heavy_shield_stops_once_and_repeats() {
    // 1a. Without `monk` repeat (`tal = ["qi"]`), a light-armored rider (`flies == 2`) at `dur = 55 / 100` (`pull_threshold = 50`)
    // triggers `held_in_saddle` ONLY once (`dur -> 45`) and stays mounted instead of being dismounted by a 2nd shove iteration.
    let mut single_monk = with(unit(2, 1, 6, 8), json!([row("actives.bp_aug.monk_kick", 5, 25, 1, 1)]));
    single_monk["tal"] = json!(["qi"]);
    let make_rider = |dur: i32| {
        let mut r = man(1, 6, 7);
        for (key, value) in [("hp", 1000), ("hpMax", 1000), ("bArm", 100), ("bArmMax", 100)] {
            r[key] = json!(value);
        }
        r["mt"] = json!({"on": 1, "fam": "horse", "tier": 2, "dur": dur, "durM": 100, "pT": 50, "pL": 10, "fat": 0, "fatM": 90, "sh": 0.3});
        r
    };
    let mut start_55 = scene(vec![make_rider(55), single_monk]);
    start_55.actors[1].r1_msk_unbaked = 300.0;
    turn(&mut start_55, 1);
    for seed in 1..40 {
        let mut b = start_55.clone();
        b.rng = FastRng::new(seed);
        step_by_script(&mut b, 1);
        assert!(b.actors[0].mount.riding, "seed {seed}: single kick at 55/100 dur must not dismount via 2nd shove iteration");
        if b.actors[0].hp < 1000 {
            assert_eq!(b.actors[0].mount.dur, 45);
        }
    }

    // 1b. With `monk` + `qi` at `dur = 65 / 100`: single kick leaves `dur == 55`, repeat kick leaves `dur == 45`.
    let mut monk = with(unit(2, 1, 6, 8), json!([row("actives.bp_aug.monk_kick", 5, 25, 1, 1)]));
    monk["tal"] = json!(["monk", "qi"]);
    let mut start = scene(vec![make_rider(65), monk.clone()]);
    start.actors[1].r1_msk_unbaked = 300.0;
    turn(&mut start, 1);
    let gap = (start.actor_effective_bravery(1) - start.actor_effective_bravery(0)) as i16;
    let rider_tile = start.actors[0].tile;
    let (mut one_kick, mut two_kicks) = (0, 0);
    for seed in 1..120 {
        let mut b = start.clone();
        b.rng = FastRng::new(seed);
        step_by_script(&mut b, 1);
        assert!(b.actors[0].mount.riding, "seed {seed}: rider at 65/100 dur stays mounted across repeat kick");
        assert_eq!(b.actors[0].tile, rider_tile);
        match (1000 - b.actors[0].hp) / gap {
            1 => {
                assert_eq!(b.actors[0].mount.dur, 55, "single kick triggers held_in_saddle once (-10 dur)");
                one_kick += 1;
            }
            2 => {
                assert_eq!(b.actors[0].mount.dur, 45, "repeat kick triggers held_in_saddle once per kick (-20 dur total)");
                two_kicks += 1;
            }
            _ => {}
        }
    }
    assert!(one_kick > 10 && two_kicks > 2 * one_kick, "rider kicks: one={one_kick}, two={two_kicks}");

    // 2. Light-armored footman behind a heavy shield (`|offhand_stam_mod| >= 16`) has `flies == 0`, stands ground, and takes repeat kick.
    let mut heavy_shield = man(1, 6, 7);
    for (key, value) in [("hp", 1000), ("hpMax", 1000), ("bArm", 100), ("bArmMax", 100)] {
        heavy_shield[key] = json!(value);
    }
    heavy_shield["hasSh"] = json!(true);
    heavy_shield["shC"] = json!(80);
    heavy_shield["offStam"] = json!(-20);
    let mut sh_start = scene(vec![heavy_shield, monk]);
    sh_start.actors[1].r1_msk_unbaked = 300.0;
    turn(&mut sh_start, 1);
    let sh_tile = sh_start.actors[0].tile;
    let mut sh_repeats = 0;
    for seed in 1..100 {
        let mut b = sh_start.clone();
        b.rng = FastRng::new(seed);
        step_by_script(&mut b, 1);
        if (1000 - b.actors[0].hp) / gap == 2 {
            assert_eq!(b.actors[0].tile, sh_tile);
            sh_repeats += 1;
        }
    }
    assert!(sh_repeats > 50, "heavy shield stands ground and takes repeat kicks, got {sh_repeats}");
}

#[test]
fn monk_follow_up_respects_unarmed_guard_single_fatigue_scaling_and_daze_immunity() {
    // 1. Armed monk (`pri_is_wep == 1`) does NOT trigger `monk_training` follow-up blow or pay follow-up fatigue.
    let mut armed = unit(1, 1, 6, 8);
    (armed["tal"], armed["msk"], armed["noWep"]) = (json!(["monk"]), json!(250), json!(false));
    let mut foe = man(2, 6, 9);
    (foe["hp"], foe["hpMax"], foe["bArm"], foe["bArmMax"], foe["mdef"]) = (json!(1000), json!(1000), json!(1000), json!(1000), json!(-100));
    let start_armed = scene(vec![armed, foe.clone()]);
    for seed in 1..60 {
        let mut b = start_armed.clone();
        b.rng = FastRng::new(seed);
        b.active_uid = 0;
        let p = AttackProfile::primary_of(&b.actors[0]);
        assert!(execute_attack(&mut b, 0, 1, &p));
        assert_eq!(b.actors[0].fat, p.fat_cost, "armed monk must never pay follow-up fists fatigue");
    }

    // 2. Unarmed dazed monk (`fat_effect_mult == 1.25` via `daze_turns > 0`, `fat_is_final == true` on `primary_of` with quoted `skSlots`):
    // follow-up fatigue is NOT double-scaled, is paid BEFORE the repeat blow, and can daze an `immStun` target (unless `immDaze`).
    let mut unarmed = unit(1, 1, 6, 8);
    (unarmed["tal"], unarmed["msk"], unarmed["noWep"], unarmed["dazeT"]) = (json!(["monk", "qi"]), json!(250), json!(true), json!(1));
    unarmed["skSlots"] = json!([["actives.hand_to_hand", 4, 15, 1, 1, 0, 4]]);
    let mut stun_imm = foe.clone();
    stun_imm["immStun"] = json!(true);
    let start_unarmed = scene(vec![unarmed.clone(), stun_imm]);
    let mut dazed_stun_imm = 0;
    for seed in 1..200 {
        let mut b = start_unarmed.clone();
        b.rng = FastRng::new(seed);
        b.active_uid = 0;
        b.actors[0].fat = 0;
        let p = AttackProfile::primary_of(&b.actors[0]);
        assert!(p.fat_is_final && p.fat_cost == 15);
        assert!(execute_attack(&mut b, 0, 1, &p));
        assert!(b.actors[0].fat == 15 || b.actors[0].fat == 30, "follow-up fatigue must be 15 (not double-scaled to 19), got {}", b.actors[0].fat - 15);
        if b.actors[1].daze_turns > 0 {
            dazed_stun_imm += 1;
        }
    }
    assert!(dazed_stun_imm > 8, "stun-immune target without daze immunity should still be dazed by monk follow-up, got {dazed_stun_imm}");

    let mut daze_imm = foe;
    daze_imm["immDaze"] = json!(true);
    let start_daze_imm = scene(vec![unarmed, daze_imm]);
    for seed in 1..150 {
        let mut b = start_daze_imm.clone();
        b.rng = FastRng::new(seed);
        b.active_uid = 0;
        let p = AttackProfile::primary_of(&b.actors[0]);
        assert!(execute_attack(&mut b, 0, 1, &p));
        assert_eq!(b.actors[1].daze_turns, 0, "daze-immune target must never be dazed");
    }
}

#[test]
fn sacrifice_steps_in_enlightens_fanatics_and_defilers_and_unbakes_root_rites() {
    // 1. High Priest (`cultK = 4`) steps 1 tile to reach a dist-2 sacrifice (`cultK = 8`), enlightens the last Defiler
    // (`cultK = 7` -> Polearm Mastery 6->5 AP & 0.75x Fat, Colossus +25% HP, Sundering Strikes +0.20 arm_mult),
    // grants `rite = 1` to player cultist bro (`isCultBro = true`), and inflicts `-3 AP` & `-5 Vision` on non-cultist bro with `noCollarAcc`.
    let mut non_cult_bro = man(1, 3, 3);
    (non_cult_bro["noCollarAcc"], non_cult_bro["vis"], non_cult_bro["apMax"]) = (json!(true), json!(7), json!(9));
    let mut cult_bro = man(2, 3, 4);
    (cult_bro["isCultBro"], cult_bro["vis"], cult_bro["apMax"]) = (json!(true), json!(7), json!(9));

    let mut high_priest = with(
        unit(3, 1, 6, 9),
        json!([row("actives.sacrifice_ally", 7, 5, 1, 1), row("actives.summon_reinforcements", 6, 20, 0, 0)]),
    );
    (high_priest["cultK"], high_priest["sacCd"], high_priest["davRes"]) = (json!(4), json!(0), json!([6, 75, 25]));

    let mut lamb = unit(4, 1, 6, 11);
    (lamb["cultK"], lamb["tgtA"]) = (json!(8), json!(10));

    let mut fanatic = unit(5, 1, 7, 9);
    (fanatic["cultK"], fanatic["armWt"], fanatic["brav"], fanatic["mdef"]) = (json!(6), json!(12), json!(50), json!(5));

    let mut defiler = unit(6, 1, 8, 9);
    (defiler["cultK"], defiler["is2H"], defiler["pMaxR"], defiler["wepM"], defiler["hp"], defiler["hpMax"], defiler["armM"]) =
        (json!(7), json!(true), json!(2), json!(1), json!(100), json!(100), json!(1.25));
    defiler["skSlots"] = json!([["actives.impale", 6, 15, 1, 2, 0, SLASH], ["actives.reap", 6, 20, 1, 2, 0, 9]]);

    let mut b = scene(vec![non_cult_bro, cult_bro, high_priest, lamb, fanatic, defiler]);
    // Davkul Abyssal Resonance lifts fanatic within 6 tiles to floor 75 Bravery & 25 MDef, and drops when High Priest dies.
    assert!(b.actors[4].brav >= 75 && b.actors[4].effective_mdef(0) >= 25);

    turn(&mut b, 2);
    assert_eq!(step_by_script(&mut b, 2), Some(1), "High Priest steps 1 tile and sacrifices dist-2 lamb");
    assert!(!b.actors[3].alive());

    // Defiler (`actors[5]`) is enlightened once: Polearm Mastery (5 AP, ceil(15*0.75)=12 Fat), Colossus (125 HP), +0.20 arm_mult.
    let def = &b.actors[5];
    assert!(def.beast.enlightened && (def.perks & PERK_MAST_POLEARM) != 0);
    assert_eq!((def.hp, def.hp_max, def.skill_slots[0].ap_cost, def.skill_slots[0].fat_cost), (125, 125, 5, 12));
    assert!((def.arm_mult - 1.45).abs() < 1e-4);

    // Player non-cultist bro gets `rite = -1`, `-3 AP` (`dynamic_ap_max == 6`), `vision == 2` (`7 - 5`), restored on next round turn end.
    assert_eq!((b.actors[0].beast.rite, b.actors[0].dynamic_ap_max(), b.actors[0].vision), (-1, 6, 2));
    // Player cultist bro gets `rite = 1` (`+10 MSk/RSk`, no AP or vision penalty)!
    assert_eq!((b.actors[1].beast.rite, b.actors[1].dynamic_ap_max(), b.actors[1].vision), (1, 9, 7));

    b.round += 1;
    b.actors[0].turn_started = 1;
    b.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b, 0);
    assert_eq!((b.actors[0].beast.rite, b.actors[0].dynamic_ap_max(), b.actors[0].vision), (0, 9, 7));

    // 2. Herald (`cultK = 2`) sacrifice enlightens Fanatic (`PERK_NIMBLE | PERK_DUELIST` + `nimble_hp < 1.0`).
    let mut herald = with(unit(2, 1, 6, 10), json!([row("actives.sacrifice_ally", 7, 5, 1, 1)]));
    herald["cultK"] = json!(2);
    let mut lamb2 = unit(3, 1, 6, 11);
    lamb2["cultK"] = json!(8);
    let mut fan2 = unit(4, 1, 7, 10);
    (fan2["cultK"], fan2["armWt"], fan2["fatMax"]) = (json!(6), json!(10), json!(100));
    let mut b2 = scene(vec![man(1, 2, 2), herald, lamb2, fan2]);
    turn(&mut b2, 1);
    assert_eq!(step_by_script(&mut b2, 1), Some(1));
    assert!(b2.actors[3].beast.enlightened);
    assert_eq!(b2.actors[3].perks & (PERK_NIMBLE | PERK_DUELIST), PERK_NIMBLE | PERK_DUELIST);
    assert!((b2.actors[3].nimble_hp - 0.50).abs() < 0.02);

    // 3. Priest death kills remaining `Cultist_Sacrifice` when no priest remains, and drops Abyssal Resonance!
    let mut sole_priest = with(unit(2, 1, 6, 10), json!([row("actives.sacrifice_ally", 7, 5, 1, 1)]));
    (sole_priest["cultK"], sole_priest["sacCd"], sole_priest["davRes"]) = (json!(3), json!(2), json!([4, 70, 20]));
    let mut rem_lamb = unit(3, 1, 6, 11);
    rem_lamb["cultK"] = json!(8);
    let mut acol = unit(4, 1, 7, 10);
    (acol["cultK"], acol["brav"], acol["mdef"], acol["davResB"]) = (json!(5), json!(70), json!(20), json!([25, 15]));
    let mut b3 = scene(vec![man(1, 2, 2), sole_priest, rem_lamb, acol]);
    assert!(!b3.actors[1].is_ready(b3.round), "sacCd=2 is not ready until round + 2");
    assert!(!b3.actors[1].is_ready(b3.round + 1));
    assert!(b3.actors[1].is_ready(b3.round + 2));
    assert_eq!((b3.actors[3].brav, b3.actors[3].effective_mdef(0)), (70, 20), "davResB unbaked and re-applied without double-counting");
    on_actor_killed(&mut b3, Some(0), 1, false);
    b3.refresh_dynamic_auras();
    assert!(!b3.actors[2].alive(), "remaining Cultist_Sacrifice dies when the last priest falls");
    b3.actors[3].morale = MORALE_STEADY;
    assert_eq!((b3.actors[3].brav, b3.actors[3].effective_mdef(0)), (45, 5), "Abyssal Resonance drops when Prophet dies");

    // 4. Root `sacR` unbaking preserves exact live stats at root and restores on expiry.
    let mut cursed_bro = man(1, 4, 4);
    (cursed_bro["msk"], cursed_bro["mdef"], cursed_bro["apMax"], cursed_bro["vis"], cursed_bro["sacR"]) =
        (json!(60), json!(10), json!(6), json!(2), json!([-1, 1, 1, 3, 5]));
    let mut blessed_cult = unit(2, 1, 8, 8);
    (blessed_cult["msk"], blessed_cult["rsk"], blessed_cult["sacR"]) = (json!(75), json!(55), json!([1, 2, 1, 0, 0]));
    let mut b4 = scene(vec![cursed_bro, blessed_cult]);
    assert_eq!((b4.actors[0].effective_msk(), b4.actors[0].effective_mdef(0), b4.actors[0].dynamic_ap_max()), (60, 10, 6));
    assert_eq!((b4.actors[1].effective_msk(), b4.actors[1].effective_rsk(), b4.actors[1].beast.rite_turns), (75, 55, 2));
    b4.round = 2;
    b4.actors[0].turn_started = 1;
    b4.actors[0].is_turn_done = 1;
    on_actor_turn_end(&mut b4, 0);
    assert_eq!((b4.actors[0].effective_msk(), b4.actors[0].effective_mdef(0), b4.actors[0].dynamic_ap_max(), b4.actors[0].vision), (70, 20, 9, 7));
}
