use super::*;
use crate::combat::find_lunge_dest;
use crate::hex::{can_aim, has_los, zoc_count_at};
use crate::policy::{
    aim, blow_against, can_charge_to, has_blow_at_hand, land_charge, step_by_script, step_ordinary, warcry_heard, REGIME_ENEMY_AGGRO,
};

/// Every captured enemy as a live request shows it: `(troop key, actor)`.
fn captured_enemies() -> Vec<(String, Value)> {
    let mut out = Vec::new();
    for file in ["gen88_live_enemy_templates.json", "gen92_reforged_enemy_templates.json"] {
        let path = format!("{}/../headless_bb/data/{file}", env!("CARGO_MANIFEST_DIR"));
        let all: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for (key, t) in all["by_troop_key"].as_object().unwrap() {
            let main = &t["items"]["main"];
            let mut u = unit(2, 1, 6, 6);
            for (to, from) in [("isRng", "isRanged"), ("is2H", "is2H"), ("isBow", "isBow"), ("isXbow", "isXbow"), ("isThrow", "isThrow")] {
                u[to] = json!(main[from].as_bool().unwrap_or(false));
            }
            u["noWep"] = json!(main.is_null());
            // The client never sends bare fists.
            u["skSlots"] = t["skills"].as_array().unwrap().iter().filter(|s| s["id"] != json!("actives.hand_to_hand")).map(|s| {
                let bit = |key: &str, bit: i64| if s[key] == json!(true) { bit } else { 0 };
                let flags = 8 | bit("isAtk", 1) | bit("isAOE", 2) | bit("isRanged", 4);
                json!([s["id"], s["ap"], s["fat"], s["minR"], s["maxR"], s["hitBonus"], flags])
            }).collect();
            out.push((key.clone(), u));
        }
    }
    out
}

/// The unit with id 2 against one of the player's fighters next to it.
fn duel(foe: Value) -> FlatBattleState {
    let mut b = scene(vec![unit(1, 0, 6, 5), foe]);
    on_actor_turn_start(&mut b, 1);
    b
}

#[test]
fn every_captured_enemy_has_a_plain_attack() {
    // Only area attacks, spells, a drum, a handgonne or a mortar.
    const WITHOUT: [&str; 14] = [
        "Unhold", "UnholdFrost", "UnholdBog", "BarbarianUnhold", "BarbarianUnholdFrost", "Schrat", "lindwurm_tail", "Alp",
        "Hexe", "Necromancer", "SkeletonPriest", "BarbarianDrummer", "Gunner", "Mortar",
    ];
    let mut odd = Vec::new();
    for (key, foe) in captured_enemies() {
        let b = duel(foe);
        let a = &b.actors[1];
        let armed = a.primary_attack_slot_idx().is_some_and(|i| !a.is_live_slot_idx_root_unusable(i))
            && a.skills & (SK_PRIMARY_MELEE | SK_PRIMARY_RANGED) != 0;
        if armed == WITHOUT.contains(&key.as_str()) {
            odd.push((key, armed));
        }
    }
    assert!(odd.is_empty(), "{odd:?}");
}

#[test]
fn a_weapon_without_a_primary_id_still_strikes_with_its_own_skill() {
    let with = |rows: Value| {
        let mut foe = unit(2, 1, 6, 6);
        foe["skSlots"] = rows;
        duel(foe)
    };
    let b = with(json!([["actives.lunge", 3, 15, 2, 2, 0, SLASH], ["actives.rf_sword_thrust", 3, 6, 1, 1, 0, SLASH]]));
    let thrust = AttackProfile::primary_of(&b.actors[1]);
    assert_eq!((thrust.ap_cost, thrust.fat_cost, thrust.max_r, thrust.is_lunge), (3, 6, 1, false));
    let others = b.actors[1].secondary_attack_slot_indices();
    assert_eq!((others.0[0], others.1), (0, 1), "the lunge stays a second choice, the thrust is none");

    let mut b = with(json!([["actives.repel", 3, 15, 1, 2, 0, SLASH], ["actives.rupture", 4, 13, 1, 2, 5, SLASH]]));
    let rupture = AttackProfile::primary_of(&b.actors[1]);
    assert!(rupture.is_rupture && rupture.max_r == 2);
    let hp = b.actors[0].hp;
    for _ in 0..8 {
        on_actor_turn_start(&mut b, 1);
        step_ordinary(&mut b, 1, REGIME_ENEMY_AGGRO);
    }
    assert!(b.actors[0].hp < hp);
}

/// `n` men in a row between two rows of the player's; their officer stands behind with `rows`.
fn battle_line(n: i64, rows: Value, theirs: impl Fn(&mut Value), ours: impl Fn(&mut Value)) -> FlatBattleState {
    let mut units = Vec::new();
    for i in 0..n {
        let mut man = unit(10 + i, 1, 4 + i, 6);
        man["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH]]);
        ours(&mut man);
        units.push(man);
    }
    for i in 0..2 * n {
        let mut foe = unit(20 + i, 0, 4 + i / 2, 5 + i % 2 * 2);
        theirs(&mut foe);
        units.push(foe);
    }
    let mut officer = unit(1, 1, 5, 9);
    officer["skSlots"] = rows;
    officer["canHold"] = json!(true);
    units.insert(0, officer);
    let mut b = scene(units);
    on_actor_turn_start(&mut b, 0);
    b
}

const OFFICER: [&str; 4] = ["actives.rf_onslaught", "actives.rf_hold_steady", "actives.rf_blitzkrieg", "actives.rf_command"];

fn order_rows() -> Value {
    OFFICER.iter().map(|id| {
        if id.ends_with("command") { json!([id, 5, 20, 1, 3, 0, 8]) } else { json!([id, 7, 24, 0, 0, 0, 8]) }
    }).collect()
}

fn men_with(b: &FlatBattleState, effect: u64) -> usize {
    b.actors[..b.n_actors].iter().filter(|a| a.side == 1 && a.effects & effect != 0).count()
}

#[test]
fn an_officer_calls_the_onslaught_for_three_pressed_men_who_strike_well() {
    let mut b = battle_line(3, order_rows(), |_| {}, |_| {});
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!(men_with(&b, EFF_ONSLAUGHT), 4, "the officer is one of them");
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (2, 24));
    on_actor_turn_start(&mut b, 0);
    for a in &mut b.actors[..4] {
        a.effects &= !EFF_ONSLAUGHT;
    }
    step_by_script(&mut b, 0);
    assert_eq!(men_with(&b, EFF_ONSLAUGHT), 0, "once per battle");

    let mut b = battle_line(2, order_rows(), |_| {}, |_| {});
    step_by_script(&mut b, 0);
    assert_eq!(men_with(&b, EFF_ONSLAUGHT | EFF_HOLD_STEADY), 0, "two men are not worth the order");
}

#[test]
fn an_officer_bids_men_who_are_outfought_hold_steady() {
    let strong = |u: &mut Value| u["msk"] = json!(120);
    let weak = |u: &mut Value| u["msk"] = json!(45);
    let mut b = battle_line(3, order_rows(), strong, weak);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!((men_with(&b, EFF_HOLD_STEADY), men_with(&b, EFF_ONSLAUGHT)), (4, 0));
    assert!(b.actors[1..4].iter().all(|a| a.hold_steady_turns == 2));

    let mut b = battle_line(2, order_rows(), strong, weak);
    step_ordinary(&mut b, 0, REGIME_ENEMY_AGGRO);
    assert_eq!(men_with(&b, EFF_HOLD_STEADY), 0, "the ordinary policy has no laxer rule of its own");
}

#[test]
fn blitzkrieg_is_for_men_whose_enemies_are_faster() {
    let rows = || json!([["actives.rf_blitzkrieg", 7, 30, 0, 0, 0, 8]]);
    let fast = |u: &mut Value| u["init"] = json!(140);
    let slow = |u: &mut Value| u["init"] = json!(70);
    let mut b = battle_line(4, rows(), fast, slow);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!(men_with(&b, EFF_ADRENALINE), 5);
    assert!(b.actors[1..5].iter().all(|a| a.fat == 10));

    let mut b = battle_line(4, rows(), slow, fast);
    assert_eq!(step_by_script(&mut b, 0), None);
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (9, 0), "nothing is spent on an order that is not given");
}

#[test]
fn a_command_goes_to_the_man_in_the_fight_who_would_act_after_the_enemy() {
    let rows = || json!([["actives.rf_command", 5, 20, 1, 3, 0, 8]]);
    // The queue: officer, man 2, enemy 5, idle man 3, man 4 in contact with the enemy.
    let field = |officer_y: i64| {
        let mut officer = unit(1, 1, 6, officer_y);
        officer["skSlots"] = rows();
        let mut b = scene(vec![officer, unit(2, 1, 5, 6), unit(5, 0, 6, 5), unit(3, 1, 9, 9), unit(4, 1, 6, 6)]);
        on_actor_turn_start(&mut b, 0);
        b.actors[0].turn_started = 1;
        b
    };
    // He might as well go for the enemy himself.
    let given = |b: &FlatBattleState| (1..101).filter_map(|seed| {
        let mut b = b.clone();
        b.rng = FastRng::new(seed);
        (step_by_script(&mut b, 0) == Some(1)).then_some(b)
    }).collect::<Vec<_>>();
    let mut b = field(8);
    b.actors[4].ap = 6;
    let orders = given(&b);
    assert!((20..60).contains(&orders.len()), "{} of 100", orders.len());
    let b = &orders[0];
    assert!(b.actors[4].effects & EFF_RF_COMMANDED != 0);
    assert_eq!((b.actors[4].ap, b.turn_queue[b.tq_head]), (7, 4));
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (4, 20));

    let b = field(11);
    let start = b.actors[0].tile;
    let walked = &given(&b)[0];
    assert!(walked.actors[0].tile != start && walked.actors[0].ap >= 5, "he walks into range first");
    assert!(given(walked)[0].actors[4].effects & EFF_RF_COMMANDED != 0);

    let mut b = field(7);
    b.actors[4].stun_turns = 1;
    b.actors[4].effects |= EFF_STUNNED;
    assert!(given(&b).is_empty());
}

const BY_WEAPON: i64 = 1 | 128;

/// A crossbowman with a dagger or another weapon in his bag, at (6, 6), loaded.
fn crossbowman(bag: Value) -> Value {
    let mut foe = unit(2, 1, 6, 6);
    for (key, value) in [("isRng", json!(true)), ("isXbow", json!(true)), ("is2H", json!(true)), ("ammo", json!(5)), ("pMaxR", json!(6)),
        ("dMin", json!(40)), ("dMax", json!(60)), ("bagSlots", bag)]
    {
        foe[key] = value;
    }
    foe["skSlots"] = json!([
        ["actives.shoot_bolt", 3, 4, 1, 6, 15, 1 | 4 | 8, 100, 0, 50, BY_WEAPON | 8],
        ["actives.reload_bolt", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0],
        ["actives.recover", 9, 0, 0, 0, 0, 8, 100, 0, 0, 0]
    ]);
    foe
}

#[test]
fn a_shooter_caught_in_melee_draws_his_sidearm_and_fights() {
    // The dagger costs nothing, as `rf_free_dagger_swap` has it; the falchion costs four points.
    for (kind, types, spent) in [(3, 256, 0), (6, 16, 4)] {
        let mut b = duel(crossbowman(json!([[kind, 4, 12, 1, 1, 0, 15, 35, 60, 20, 0, 0, types, 1]])));
        assert_eq!(step_by_script(&mut b, 1), Some(1));
        let a = &b.actors[1];
        assert_eq!((a.ap, a.is_ranged(), a.dmg_min, a.dmg_max, a.wep_reach), (9 - spent, false, 15, 35, 1));
        let blow = AttackProfile::primary_of(a);
        assert_eq!((blow.is_ranged, blow.ap_cost, blow.max_r, (blow.dir_mult * 100.0).round()), (false, 4, 1, 20.0));
        assert!(a.has_zoc() && a.skills & (SK_PRIMARY_RANGED | SK_RELOAD) == 0 && !a.has_skill_slot(SSID_RELOAD));
        assert_eq!(step_by_script(&mut b, 1), None);
        assert_eq!(step_ordinary(&mut b, 1, REGIME_ENEMY_AGGRO), 1);
        assert_eq!(b.actors[1].ap, 5 - spent, "he stabs at once");
    }
}

#[test]
fn a_shooter_keeps_his_weapon_while_he_can_use_it() {
    let dagger = || json!([[3, 4, 12, 1, 1, 0, 15, 35, 60, 20, 0, 0, 256, 1]]);
    let far = |foe: Value| {
        let mut b = scene(vec![unit(1, 0, 6, 2), foe]);
        on_actor_turn_start(&mut b, 1);
        b
    };
    assert_eq!(step_by_script(&mut far(crossbowman(dagger())), 1), None);

    let mut empty = crossbowman(dagger());
    empty["ammo"] = json!(0);
    empty["isLoad"] = json!(false);
    let mut b = far(empty.clone());
    assert_eq!(step_by_script(&mut b, 1), Some(1), "no bolt left");
    assert!(!b.actors[1].is_ranged());
    empty["bagSlots"] = json!([]);
    let mut b = far(empty);
    step_ordinary(&mut b, 1, REGIME_ENEMY_AGGRO);
    assert!(b.actors[1].is_ranged(), "an empty bag holds no dagger");
}

/// A swordsman with five throwing axes and a player's archer three tiles away.
fn axe_thrower(ranged_foe: bool) -> FlatBattleState {
    let mut me = unit(1, 0, 6, 3);
    me["isRng"] = json!(ranged_foe);
    let mut foe = unit(2, 1, 6, 6);
    foe["hasQH"] = json!(true);
    foe["wepReach"] = json!(4);
    foe["wepM"] = json!(16);
    foe["bagSlots"] = json!([[2, 4, 10, 2, 4, 0, 25, 40, 110, 30, 5, 2, 512, 0]]);
    foe["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, SLASH, 100, 0, 20, BY_WEAPON | 2],
        ["actives.riposte", 4, 20, 0, 0, 0, 8, 100, 0, 0, 0],
        ["actives.knock_back", 4, 20, 1, 1, 0, SLASH, 100, 0, 0, 0]
    ]);
    let mut b = scene(vec![me, foe]);
    on_actor_turn_start(&mut b, 1);
    b
}

#[test]
fn a_fighter_throws_what_is_in_his_bag_and_takes_his_own_weapon_back() {
    let mut b = axe_thrower(true);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    let a = &b.actors[1];
    let throw = AttackProfile::primary_of(a);
    assert_eq!((a.ap, a.ammo, a.wep_reach, a.is_ranged(), a.skills & SK_RIPOSTE), (9, 5, 0, true, 0));
    assert_eq!((throw.is_ranged, throw.min_r, throw.max_r, throw.hit_bonus, throw.dist_pen), (true, 2, 4, 15, -15));
    assert!(a.has_skill_slot(SSID_KNOCK_BACK), "that one belongs to the shield");
    assert_eq!(step_ordinary(&mut b, 1, REGIME_ENEMY_AGGRO), 1);
    assert_eq!((b.actors[1].ammo, b.actors[1].ap), (4, 5));

    // The archer walks up to him: back to the sword with all its skills.
    let (old, new) = (b.actors[0].tile, b.map.neighbors[b.actors[1].tile as usize][0]);
    b.actors[0].tile = new;
    b.actors[0].flags &= !FL_IS_RANGED;
    b.occ_actor[old as usize] = -1;
    b.occ_actor[new as usize] = 0;
    on_actor_turn_start(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    let a = &b.actors[1];
    assert_eq!((a.is_ranged(), a.wep_reach, a.dmg_min, a.dmg_max), (false, 4, 30, 40));
    assert!(a.has_skill_slot(SSID_RIPOSTE) && a.skills & SK_RIPOSTE != 0);
    assert_eq!(AttackProfile::primary_of(a).fat_cost, 10);
    assert_eq!(a.bag_weapons[0].ammo, 4);
}

#[test]
fn a_fighter_keeps_his_weapon_when_somebody_can_reach_him() {
    assert_eq!(step_by_script(&mut axe_thrower(false), 1), None);
}

/// How often the enemy with id 2 strikes with a blow that `is_it`, out of 200 against the man next to it.
fn share_of(b: &mut FlatBattleState, is_it: impl Fn(&AttackProfile) -> bool) -> usize {
    let plain = AttackProfile::primary_of(&b.actors[1]);
    (0..200).filter(|_| is_it(&blow_against(b, 1, 0, plain))).count()
}

#[test]
fn a_hammer_crushes_armor_that_is_worth_it() {
    let against = |body: i64, hp: i64| {
        let mut man = unit(1, 0, 6, 5);
        (man["bArm"], man["bArmM"], man["hArm"], man["hArmM"], man["hp"]) = (json!(body), json!(body), json!(body), json!(body), json!(hp));
        let mut foe = unit(2, 1, 6, 6);
        foe["skSlots"] = json!([["actives.hammer", 4, 14, 1, 1, 0, SLASH], ["actives.crush_armor", 4, 23, 1, 1, 0, SLASH, 50, 150]]);
        let mut b = scene(vec![man, foe]);
        on_actor_turn_start(&mut b, 1);
        b
    };
    let crushes = |b: &mut FlatBattleState| share_of(b, |p| p.is_crush_armor);
    let mut b = against(200, 140);
    let n = crushes(&mut b);
    assert!((40..160).contains(&n), "one of two behaviors, {n} of 200");
    assert_eq!(crushes(&mut against(40, 140)), 0, "armor of 40 is not worth it");
    assert!(crushes(&mut against(200, 35)) < n, "a badly wounded man is rather killed");
    b.actors[1].ap = 3;
    assert_eq!(crushes(&mut b), 0);
    b.actors[1].ap = 9;
    b.is_mirror = true;
    assert_eq!(crushes(&mut b), 0, "mirror battles keep their policy");
}

#[test]
fn a_gash_is_for_wounding_a_healthy_man() {
    let mut foe = unit(2, 1, 6, 6);
    foe["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.gash", 4, 15, 1, 1, 0, SLASH, 75]]);
    let mut b = duel(foe);
    b.actors[0].hp_max = 150;
    b.actors[0].hp = 150;
    let healthy = share_of(&mut b, |p| p.is_gash);
    assert!(healthy > 70, "one of two favourites, {healthy} of 200");
    b.actors[0].hp = 60;
    assert_eq!(share_of(&mut b, |p| p.is_gash), 0, "at 40 percent of his health");
    b.actors[0].hp = 150;
    b.actors[0].body_arm = 300;
    b.actors[0].head_arm = 300;
    assert!(share_of(&mut b, |p| p.is_gash) > 60, "recorded enemies do not mind the armor");
}

#[test]
fn a_dagger_punctures_thick_armor_even_with_a_poor_chance() {
    let mut foe = unit(2, 1, 6, 6);
    foe["skSlots"] = json!([["actives.stab", 4, 7, 1, 1, 0, SLASH], ["actives.puncture", 4, 20, 1, 1, 0, SLASH]]);
    let mut b = duel(foe);
    b.actors[0].mdef = 90;
    let mut punctures = |armor: i16| {
        (b.actors[0].body_arm, b.actors[0].head_arm) = (armor, armor);
        share_of(&mut b, |p| p.is_puncture)
    };
    let (thick, thin) = (punctures(300), punctures(20));
    assert!(thick > 120 && thin < 30, "{thick} and {thin} of 200");
}

#[test]
fn a_flail_lashes_at_a_poor_helmet_and_a_qatal_at_the_helpless() {
    let mut foe = unit(2, 1, 6, 6);
    foe["skSlots"] = json!([
        ["actives.flail", 4, 13, 1, 1, 0, SLASH], ["actives.lash", 4, 25, 1, 1, 0, SLASH], ["actives.deathblow", 4, 15, 1, 1, 0, SLASH]
    ]);
    let mut b = duel(foe);
    b.actors[0].body_arm = 100;
    b.actors[0].head_arm = 120;
    assert_eq!(share_of(&mut b, |p| p.sec_flags != 0), 0);
    b.actors[0].head_arm = 20;
    assert!(share_of(&mut b, |p| p.is_lash) > 100);
    b.actors[0].head_arm = 120;
    b.actors[0].stun_turns = 1;
    assert_eq!(share_of(&mut b, |p| p.sec_flags & SEC_FL_DEATHBLOW != 0), 200, "the plain attack counts a quarter then");
}

#[test]
fn an_archer_sets_some_of_his_arrows_on_fire() {
    let mut foe = unit(2, 1, 6, 9);
    (foe["isRng"], foe["isBow"], foe["ammo"], foe["ammoMax"]) = (json!(true), json!(true), json!(10), json!(10));
    foe["skSlots"] = json!([["actives.quick_shot", 4, 12, 1, 6, 0, 1 | 4 | 8], ["actives.rf_flaming_arrows", 7, 20, 1, 5, 0, 1 | 4 | 8]]);
    let mut b = duel(foe);
    let n = share_of(&mut b, |p| p.sec_flags & SEC_FL_FLAMING_ARROWS != 0);
    assert!((40..160).contains(&n), "{n} of 200");
    b.actors[1].ap = 6;
    assert_eq!(share_of(&mut b, |p| p.sec_flags & SEC_FL_FLAMING_ARROWS != 0), 0);
}

#[test]
fn a_patchwork_golem_grapples_and_knocks_out() {
    let mut foe = unit(2, 1, 6, 6);
    foe["skSlots"] = json!([
        ["actives.golem_grapple", 4, 20, 1, 1, 0, SLASH], ["actives.golem_bash", 4, 10, 1, 1, 0, SLASH],
        ["actives.golem_knock_out", 4, 10, 1, 1, 0, SLASH], ["actives.golem_decapitate", 4, 10, 1, 1, 0, SLASH]
    ]);
    let b = duel(foe);
    let a = &b.actors[1];
    assert_eq!(a.primary_attack_slot_idx(), Some(1), "the grapple does no damage");
    assert!([SSID_DISARM, SSID_STUN, SSID_DECAPITATE].iter().all(|&ssid| a.has_skill_slot(ssid)));
}

/// The enemy with id 2 at (6, 6) with one plain and one area attack; men of the player and of his own at the tiles given.
fn melee(skill: Value, men: &[(i64, i64)], allies: &[(i64, i64)]) -> FlatBattleState {
    let mut foe = unit(2, 1, 6, 6);
    foe["skSlots"] = json!([["actives.overhead_strike", 4, 15, 1, 1, 0, SLASH], skill]);
    let mut all = vec![unit(1, 0, men[0].0, men[0].1), foe];
    all.extend(men[1..].iter().enumerate().map(|(i, &(x, y))| unit(10 + i as i64, 0, x, y)));
    all.extend(allies.iter().enumerate().map(|(i, &(x, y))| unit(20 + i as i64, 1, x, y)));
    let mut b = scene(all);
    on_actor_turn_start(&mut b, 1);
    b
}

/// Most men struck at once in twenty tries, or `None` when the script leaves the step to the ordinary policy.
fn struck(b: &FlatBattleState) -> Option<usize> {
    (1..21).map(|seed| {
        let mut b = b.clone();
        b.rng = FastRng::new(seed);
        struck_once(&mut b)
    }).max().unwrap()
}

fn struck_once(b: &mut FlatBattleState) -> Option<usize> {
    for a in &mut b.actors[..b.n_actors] {
        a.mdef = -200;
    }
    let before: Vec<i16> = b.actors[..b.n_actors].iter().map(|a| a.hp + a.body_arm + a.head_arm).collect();
    let result = step_by_script(b, 1)?;
    assert_eq!(result, 1);
    assert!((0..b.n_actors).all(|i| b.actors[i].side == 0 || b.actors[i].hp + b.actors[i].body_arm + b.actors[i].head_arm == before[i]));
    Some((0..b.n_actors).filter(|&i| b.actors[i].hp + b.actors[i].body_arm + b.actors[i].head_arm < before[i]).count())
}

#[test]
fn an_area_attack_strikes_its_own_tiles_and_observes_native_friendly_fire_limits() {
    let around: Vec<(i64, i64)> = {
        let b = melee(json!(["actives.swing", 6, 30, 1, 1, 0, SLASH | 2]), &[(6, 5)], &[]);
        let tile = b.actors[1].tile as usize;
        b.map.neighbors[tile].iter().map(|&t| (i64::from(b.map.pos_x[t as usize]), i64::from(b.map.pos_y[t as usize]))).collect()
    };
    let swing = json!(["actives.swing", 6, 30, 1, 1, 0, SLASH | 2]);
    let round = json!(["actives.round_swing", 6, 35, 1, 1, 0, SLASH | 2]);
    let split = json!(["actives.split", 6, 25, 1, 2, 0, SLASH | 2]);

    assert_eq!(struck(&melee(swing.clone(), &around[..3], &[around[4]])), Some(3), "an ally outside the arc is no hindrance");
    assert_eq!(struck(&melee(swing.clone(), &around, &[])), Some(3), "an arc holds three");
    assert_eq!(struck(&melee(swing.clone(), &[around[0], around[3]], &[])), None, "no arc holds both");
    assert_eq!(struck(&melee(swing.clone(), &[around[0], around[2]], &[around[1]])), None, "the ally between them");
    assert_eq!(struck(&melee(swing, &around[..1], &[])), None, "one man is for the plain attack");
    assert_eq!(struck(&melee(round.clone(), &around[..5], &[])), Some(5));
    // g63rings: the native planner accepts one ally inside the circle, but refuses two.
    let mut mixed = melee(round.clone(), &around[..5], &around[5..]);
    mixed.expected_afterstate_mode = true;
    let friend = mixed.n_actors - 1;
    let durability = |u: &FlatActor| u.hp + u.body_arm + u.head_arm;
    let before = durability(&mixed.actors[friend]);
    assert_eq!(step_by_script(&mut mixed, 1), Some(1));
    assert!(durability(&mixed.actors[friend]) < before);
    assert_eq!(struck(&melee(round, &around[..4], &around[4..])), None, "two allies in the ring");
    let behind = {
        let b = melee(split.clone(), &around[..1], &[]);
        let t = b.map.neighbors[b.actors[0].tile as usize][0] as usize;
        (i64::from(b.map.pos_x[t]), i64::from(b.map.pos_y[t]))
    };
    assert_eq!(struck(&melee(split.clone(), &[around[0], behind], &[])), Some(2), "a man and the one behind him");
    assert_eq!(struck(&melee(split, &around[..3], &[])), None);
}

/// The unit with id 1 and `rows` at (6, 6), then others at the tiles given: `(side, x, y)`.
fn field(rows: Value, others: &[(i64, i64, i64)]) -> FlatBattleState {
    let mut me = unit(1, 1, 6, 6);
    me["skSlots"] = rows;
    let mut all = vec![me];
    all.extend(others.iter().enumerate().map(|(i, &(side, x, y))| unit(2 + i as i64, side, x, y)));
    let mut b = scene(all);
    on_actor_turn_start(&mut b, 0);
    b
}

#[test]
fn a_warcry_rests_allies_and_is_heard_again_next_turn() {
    let rows = json!([["actives.warcry", 3, 15, 0, 0, 0, 9]]);
    let mut b = field(rows, &[(1, 6, 7), (1, 7, 7), (1, 5, 7), (1, 14, 14), (0, 6, 2)]);
    for i in 1..5 {
        (b.actors[i].morale, b.actors[i].fat) = (MORALE_BREAKING, 50);
    }
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (6, 15));
    assert!((1..5).all(|i| b.actors[i].fat == 30), "all over the field");
    for a in &mut b.actors[1..5] {
        a.morale = MORALE_BREAKING;
    }
    assert_eq!(step_by_script(&mut b, 0), None, "once a turn");
    on_actor_turn_start(&mut b, 0);
    assert_eq!(step_by_script(&mut b, 0), Some(1));

    let calm = json!([["actives.warcry", 3, 15, 0, 0, 0, 9]]);
    assert_eq!(step_by_script(&mut field(calm, &[(1, 6, 7), (0, 6, 2)]), 0), None, "nobody near needs it");
}

#[test]
fn a_warcry_fades_with_the_distance() {
    let shaken = |y: i64| (0..300).filter(|&seed| {
        let mut b = field(json!([]), &[(0, 6, y)]);
        b.rng = FastRng::new(seed + 1);
        warcry_heard(&mut b, 0);
        b.actors[1].morale < MORALE_STEADY
    }).count();
    let (near, far) = (shaken(7), shaken(12));
    assert!(near > 60 && far < near / 2, "{near} next to him, {far} at six tiles");
}

#[test]
fn an_orcs_charge_stuns_unless_a_shield_catches_it() {
    let stunned = |shield: i16, wall: u64| (0..300).filter(|&seed| {
        let mut b = field(json!([]), &[(0, 6, 7)]);
        b.rng = FastRng::new(seed + 1);
        if shield > 0 {
            b.actors[1].flags |= FL_HAS_SHIELD;
            (b.actors[1].sh_mdef, b.actors[1].sh_cond) = (shield, 20);
        }
        b.actors[1].effects |= wall;
        land_charge(&mut b, 0);
        b.actors[1].is_stunned()
    }).count();
    assert_eq!(stunned(0, 0), 300);
    assert!((210..270).contains(&stunned(20, 0)));
    assert!((150..210).contains(&stunned(20, EFF_SHIELDWALL)));
}

#[test]
fn a_charge_needs_a_free_run_without_anybodys_zone() {
    let b = field(json!([]), &[(0, 6, 9)]);
    let tile = |x: i32, y: i32| (0..b.map.n_tiles).find(|&t| (i32::from(b.map.pos_x[t]), i32::from(b.map.pos_y[t])) == (x, y)).unwrap() as i16;
    assert!(can_charge_to(&b, 0, tile(6, 8)));
    assert!(!can_charge_to(&b, 0, tile(6, 9)), "taken");
    let b = field(json!([]), &[(0, 6, 8)]);
    assert!(can_charge_to(&b, 0, tile(6, 7)), "one step to the man two tiles away");
    // Someone stands where he holds both the way and its end.
    let holds = |t: i16| b.map.tile_dist(t, tile(6, 7)) == 1 && b.map.tile_dist(t, tile(6, 8)) == 1;
    let guard = (0..b.map.n_tiles as i16).find(|&t| holds(t)).unwrap() as usize;
    let b = field(json!([]), &[(0, i64::from(b.map.pos_x[guard]), i64::from(b.map.pos_y[guard]))]);
    assert!(!can_charge_to(&b, 0, tile(6, 8)));
}

#[test]
fn the_overseers_whip_makes_confident() {
    let rows = || json!([["actives.goblin_whip", 3, 5, 1, 5, 0, 8], ["actives.shoot_stake", 4, 10, 2, 7, 0, 13]]);
    let mut b = field(rows(), &[(1, 6, 10), (1, 6, 8), (1, 6, 13), (0, 1, 1)]);
    b.actors[1].morale = MORALE_BREAKING;
    b.actors[2].morale = MORALE_CONFIDENT;
    b.actors[3].morale = MORALE_BREAKING;
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!((b.actors[1].morale, b.actors[0].ap, b.actors[0].fat), (MORALE_CONFIDENT, 6, 5));
    assert_eq!(step_by_script(&mut b, 0), None, "the last one is out of reach");
    b.actors[1].morale = MORALE_FLEEING;
    step_by_script(&mut b, 0);
    assert_eq!(b.actors[1].morale, MORALE_STEADY);
}

#[test]
fn a_shaman_casts_once_a_turn_and_roots_the_thickest_group() {
    let rows = json!([["actives.root", 6, 15, 1, 8, 0, 8], ["actives.insects", 6, 15, 1, 7, 0, 8]]);
    let (mut rooted, mut swarmed) = (0, 0);
    for seed in 1..101 {
        let mut b = field(rows.clone(), &[(0, 6, 12), (0, 11, 10), (0, 12, 10), (0, 11, 11)]);
        b.rng = FastRng::new(seed);
        assert_eq!(step_by_script(&mut b, 0), Some(1));
        assert_eq!((b.actors[0].ap, b.actors[0].fat), (3, 15));
        assert_eq!(step_by_script(&mut b, 0), None, "no points for a second spell");
        let caught = (1..5).filter(|&i| b.actors[i].is_rooted()).count();
        assert!(caught == 0 || caught == 3, "{caught}");
        rooted += usize::from(caught == 3);
        swarmed += (1..5).filter(|&i| b.actors[i].insects_turns > 0).count();
    }
    assert!(rooted + swarmed == 100 && (55..82).contains(&rooted), "{rooted} roots of 100, the scores are 130 to 60");
}

#[test]
fn drums_relieve_tired_men() {
    let rows = || json!([["actives.drums_of_war", 6, 15, 0, 0, 0, 8]]);
    let mut b = field(rows(), &[(1, 6, 9), (1, 14, 14), (0, 1, 1)]);
    assert_eq!(step_by_script(&mut b, 0), None, "nobody is tired");
    (b.actors[1].fat, b.actors[2].fat) = (40, 10);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!((b.actors[1].fat, b.actors[2].fat, b.actors[0].ap), (25, 0, 3));
}

/// What the model may choose for the enemy with id 1.
fn offered(b: &FlatBattleState, sub_op: u8) -> Vec<EnemyBcCand> {
    let (cands, n) = generate_enemy_bc_cands_v6(b, 0);
    cands[..n].iter().copied().filter(|c| c.sub_op == sub_op).collect()
}

#[test]
fn a_shield_bash_dazes_without_pushing() {
    let mut b = field(json!([["actives.rf_shield_bash", 4, 15, 1, 1, 25, 9]]), &[(0, 6, 7)]);
    b.actors[1].mdef = -200;
    let bash = offered(&b, ESUB_KNOCK_BACK);
    assert_eq!(bash.len(), 1);
    let tile = b.actors[1].tile;
    for seed in 1..20 {
        let mut b = b.clone();
        b.rng = FastRng::new(seed);
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &bash[0]), 1);
        let o = &b.actors[1];
        assert_eq!((o.tile, o.hp), (tile, 140));
        if o.daze_turns > 0 {
            assert!(offered(&b, ESUB_KNOCK_BACK).is_empty(), "he is dazed already");
            return;
        }
    }
    panic!("never hit");
}

#[test]
fn an_aimed_shot_has_its_own_price_and_range() {
    let mut archer = unit(1, 1, 6, 6);
    (archer["isRng"], archer["isBow"], archer["ammo"], archer["ammoMax"]) = (json!(true), json!(true), json!(10), json!(10));
    archer["skSlots"] = json!([["actives.quick_shot", 4, 11, 1, 6, 10, 13], ["actives.aimed_shot", 7, 13, 1, 7, 20, 13, 110]]);
    let mut b = scene(vec![archer, unit(2, 0, 6, 13)]);
    on_actor_turn_start(&mut b, 0);
    assert_eq!(b.map.tile_dist(b.actors[0].tile, b.actors[1].tile), 7);
    let shot = offered(&b, ESUB_AIMED_SHOT);
    assert_eq!(shot.len(), 1, "one tile beyond the quick shot");
    assert_eq!(execute_enemy_bc_cand(&mut b, 0, &shot[0]), 1);
    assert_eq!((b.actors[0].ap, b.actors[0].fat, b.actors[0].ammo), (2, 13, 9));
}

#[test]
fn a_net_is_thrown_two_tiles_and_not_at_long_weapons() {
    let nets = |y: i64, reach: i64| {
        let mut me = unit(1, 1, 6, 6);
        me["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.throw_net", 5, 25, 1, 2, 0, 8]]);
        let mut b = scene(vec![me, unit(2, 0, 6, y)]);
        b.actors[1].base_reach = reach as i8;
        on_actor_turn_start(&mut b, 0);
        offered(&b, ESUB_THROW_NET).len()
    };
    assert_eq!((nets(8, 4), nets(9, 4), nets(8, 9)), (1, 0, 0));
}

/// How often the unit at (6, 6) with `rows` shoves the foe at (6, 7) out of 200 first steps.
fn shoves(rows: Value, others: &[(i64, i64, i64)]) -> usize {
    let mut all = vec![(0, 6, 7)];
    all.extend(others);
    (1..201).filter(|&seed| {
        let mut b = field(rows.clone(), &all);
        b.rng = FastRng::new(seed);
        for i in (2..b.n_actors).filter(|&i| all[i - 1].0 == 0) {
            // A weak man behind the one in the way, not where he would fall.
            let dest = crate::policy::find_knockback_dest(&b, b.actors[0].tile, b.actors[1].tile);
            let around = b.map.neighbors[b.actors[1].tile as usize];
            let spot = around.into_iter().find(|&t| t != dest && b.map.tile_dist(b.actors[0].tile, t) == 2).unwrap();
            b.occ_actor[b.actors[i].tile as usize] = -1;
            b.occ_actor[spot as usize] = i as i16;
            let o = &mut b.actors[i];
            (o.tile, o.mdef, o.body_arm, o.head_arm, o.hp) = (spot, -50, 0, 0, 40);
        }
        let place = b.actors[1].tile;
        step_by_script(&mut b, 0) == Some(1) && b.actors[0].tile == place && b.actors[1].fat == 10 && b.actors[0].ap == 5
    }).count()
}

#[test]
fn a_line_breaker_wants_a_reason() {
    let rows = || json!([["actives.cleave", 4, 12, 1, 1, 0, SLASH], ["actives.line_breaker", 4, 30, 1, 1, 0, 11]]);
    assert_eq!(shoves(rows(), &[]), 0, "nothing gained");
    assert_eq!(shoves(rows(), &[(1, 6, 9), (1, 5, 9)]), 0, "friends behind are none");
    let weak_man_behind = shoves(rows(), &[(0, 14, 14)]);
    assert!((60..170).contains(&weak_man_behind), "{weak_man_behind} of 200 against the plain attack");
}

/// The man in the way stands on higher ground, which is worth having.
fn raise(b: &mut FlatBattleState) {
    let tile = b.actors[1].tile;
    let level = b.map.levels[b.actors[0].tile as usize] + 1;
    std::sync::Arc::make_mut(&mut b.map).levels[tile as usize] = level;
}

#[test]
fn an_onslaught_lends_a_cheap_line_breaker_once() {
    let mut b = field(json!([["actives.rf_take_aim", 9, 99, 0, 0, 0, 8]]), &[(0, 6, 7), (1, 6, 9), (1, 5, 9), (1, 7, 9)]);
    b.actors[0].perks2 |= PERK2_ONSLAUGHT_TEMP_LB;
    raise(&mut b);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (6, 15));
    assert_eq!(b.actors[0].perks2 & PERK2_ONSLAUGHT_TEMP_LB, 0);
}

#[test]
fn a_grappling_swordmaster_uses_his_body() {
    let rows = json!([
        ["actives.overhead_strike", 6, 9, 1, 1, 0, SLASH],
        ["actives.rf_swordmaster_kick", 6, 15, 1, 1, 0, 9],
        ["actives.rf_swordmaster_push_through", 6, 15, 1, 1, 0, 9],
        ["actives.rf_swordmaster_tackle", 6, 15, 1, 1, 0, 9],
    ]);
    let (mut kicked, mut pushed, mut tackled, mut missed) = (0, 0, 0, 0);
    for seed in 1..301 {
        let mut b = field(rows.clone(), &[(0, 6, 7), (1, 5, 7), (1, 7, 7), (1, 6, 9)]);
        b.rng = FastRng::new(seed);
        b.actors[1].mdef = 40;
        raise(&mut b);
        let (mine, his) = (b.actors[0].tile, b.actors[1].tile);
        assert_eq!(step_by_script(&mut b, 0), Some(1), "ten times as eager as others");
        assert_eq!(b.actors[0].ap, 3);
        let (me, foe) = (&b.actors[0], &b.actors[1]);
        let staggered = foe.effects & EFF_STAGGERED != 0;
        match (me.tile == his, foe.tile == mine) {
            (true, true) => {
                assert!(foe.is_stunned());
                tackled += 1;
            }
            (true, false) => {
                assert!(staggered);
                pushed += 1;
            }
            _ if foe.tile != his => {
                assert!(staggered && !foe.is_stunned());
                kicked += 1;
            }
            _ => {
                assert!(foe.hp == 140 && !foe.is_stunned(), "whoever is not hit stays where he is");
                missed += 1;
            }
        }
    }
    assert!(kicked > 20 && pushed > 10 && tackled > 10 && missed > 30, "{kicked} {pushed} {tackled} {missed}");
}

#[test]
fn a_pummel_takes_the_place_even_of_the_dead() {
    let rows = json!([["actives.rf_pummel", 6, 25, 1, 1, 0, 11]]);
    let mut b = field(rows, &[(0, 6, 7), (1, 6, 9), (1, 5, 9), (1, 7, 9)]);
    (b.actors[1].hp, b.actors[1].mdef) = (1, -200);
    (b.actors[1].body_arm, b.actors[1].head_arm) = (0, 0);
    raise(&mut b);
    let place = b.actors[1].tile;
    for seed in 1..20 {
        let mut b = b.clone();
        b.rng = FastRng::new(seed);
        assert_eq!(step_by_script(&mut b, 0), Some(1));
        if !b.actors[1].alive() {
            assert_eq!(b.actors[0].tile, place);
            return;
        }
    }
    panic!("never hit");
}

#[test]
fn a_passing_step_leaves_a_crowd_in_a_swamp_but_not_a_single_foe() {
    let rows = || json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.rf_passing_step", 0, 4, 1, 1, 0, 8]]);
    let stepped = |foes: &[(i64, i64, i64)], ready: u8| (1..101).filter(|&seed| {
        let mut b = field(rows(), foes);
        b.rng = FastRng::new(seed);
        b.actors[0].passing_step_ready = ready;
        let from = b.actors[0].tile;
        std::sync::Arc::make_mut(&mut b.map).bad_terrain[from as usize] = u8::from(foes.len() > 1);
        let acted = step_by_script(&mut b, 0) == Some(1);
        let a = &b.actors[0];
        assert_eq!(acted, a.tile != from);
        if acted {
            assert!(a.ap == 8 && a.passing_step_ready == 0 && a.hp == 140, "only the swamp costs a point, and nobody answers");
            assert!(zoc_count_at(&b, a.tile, 1) < 3);
        }
        acted
    }).count();
    let crowd = [(0, 6, 7), (0, 7, 6), (0, 7, 7)];
    let share = stepped(&crowd, 1);
    assert!((25..80).contains(&share), "{share} of 100 against another blow");
    assert_eq!(stepped(&crowd, 0), 0, "only after a hit");
    assert_eq!(stepped(&crowd[..1], 1), 0, "nothing to gain");
}

#[test]
fn a_shield_covers_the_friend_who_could_stand_better() {
    let rows = || json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.rf_cover_ally", 4, 20, 1, 1, 0, 8]]);
    let (mut covered, mut stepped) = (0, 0);
    for seed in 1..101 {
        let mut me = unit(1, 1, 6, 6);
        me["skSlots"] = rows();
        me["hasSh"] = json!(true);
        let mut friend = unit(2, 1, 5, 6);
        friend["is2H"] = json!(true);
        let mut b = scene(vec![me, friend, unit(3, 0, 6, 7), unit(4, 0, 5, 7), unit(5, 0, 4, 7), unit(6, 0, 4, 6)]);
        on_actor_turn_start(&mut b, 0);
        b.rng = FastRng::new(seed);
        if step_by_script(&mut b, 0) != Some(1) {
            continue;
        }
        covered += 1;
        assert_eq!((b.actors[0].ap, b.actors[0].fat, b.actors[1].covered_by_uid), (5, 20, 0));
        on_actor_turn_start(&mut b, 1);
        let from = b.actors[1].tile;
        if step_by_script(&mut b, 1) == Some(1) {
            assert!(b.actors[1].tile != from && b.actors[1].hp == 140, "nobody strikes at him");
            stepped += 1;
        }
    }
    assert!(covered > 30 && stepped > covered / 4, "{covered} of 100 covered, {stepped} stepped");
}

#[test]
fn a_bodyguard_stands_between_his_charge_and_the_enemy() {
    let scene_with = |guard_y: i64| {
        let mut guard = unit(1, 1, 8, guard_y);
        (guard["vip"], guard["vipR"]) = (json!(2), json!(3));
        guard["pMaxR"] = json!(2);
        let mut b = scene(vec![guard, unit(2, 1, 8, 8), unit(3, 0, 8, 3)]);
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = scene_with(9);
    assert_eq!(step_by_script(&mut b, 0), Some(2), "his charge has not moved yet");
    b.actors[0].wait_spent = 1;
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    let (me, vip, foe) = (b.actors[0].tile, b.actors[1].tile, b.actors[2].tile);
    assert!((1..=3).contains(&b.map.tile_dist(me, vip)));
    assert!(b.map.tile_dist(me, foe) < b.map.tile_dist(vip, foe));
    assert_eq!(step_by_script(&mut b, 0), Some(0), "he holds his post");

    b.actors[1].flags &= !FL_ALIVE;
    assert_eq!(step_by_script(&mut b, 0), None, "nobody left to guard");

    let mut far = scene_with(14);
    let before = far.map.tile_dist(far.actors[0].tile, far.actors[1].tile);
    assert_eq!(step_by_script(&mut far, 0), Some(1));
    assert!(far.map.tile_dist(far.actors[0].tile, far.actors[1].tile) < before);
}

#[test]
fn a_mortar_needs_its_engineer_and_fires_every_other_turn() {
    let mut mortar = unit(1, 1, 8, 13);
    (mortar["hp"], mortar["hpMax"], mortar["ap"], mortar["apMax"]) = (json!(9999), json!(9999), json!(6), json!(6));
    (mortar["canMort"], mortar["skSlots"]) = (json!(true), json!([["actives.fire_mortar", 6, 0, 3, 99, 0, 9]]));
    let mut engineer = unit(2, 1, 8, 12);
    (engineer["canLMort"], engineer["skSlots"]) = (json!(true), json!([["actives.load_mortar", 7, 10, 0, 0, 0, 8]]));
    let units = vec![mortar, engineer, unit(3, 0, 4, 3), unit(4, 0, 6, 3), unit(5, 0, 12, 3), unit(6, 1, 12, 4)];
    let mut b = scene(units);
    let mark = b.map.neighbors[b.actors[2].tile as usize].into_iter()
        .find(|&t| t >= 0 && b.map.tile_dist(t, b.actors[3].tile) == 1).unwrap();

    on_actor_turn_start(&mut b, 0);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert_eq!((b.actors[0].ap, b.map.tile_dist(b.actors[0].mortar_target_tile, mark)), (0, 0), "both are caught between them");
    assert_eq!(step_by_script(&mut b, 0), Some(0));

    on_actor_turn_start(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1), "he loads and stays");
    assert_eq!((b.actors[1].ap, b.actors[1].fat), (2, 10));
    assert_eq!(step_by_script(&mut b, 1), Some(0));

    on_actor_turn_start(&mut b, 0);
    assert_eq!(b.actors[0].ap, 0, "the shell takes the turn up");
    for hit in &b.actors[2..4] {
        assert!((100..=120).contains(&hit.hp) && hit.shellshocked_turns > 0 && hit.daze_turns == 0);
    }
    assert_eq!(b.actors[4].hp, 140);
    on_actor_turn_start(&mut b, 0);
    assert_eq!(step_by_script(&mut b, 0), Some(1));

    b.actors[1].flags &= !FL_ALIVE;
    b.actors[0].mortar_target_tile = -1;
    on_actor_turn_start(&mut b, 0);
    assert_eq!(step_by_script(&mut b, 0), Some(0), "nobody to serve it");
}

#[test]
fn a_quick_fencer_stops_two_tiles_away_and_lunges() {
    let start = |y: i64, initiative: i64| {
        let mut me = unit(1, 1, 6, 4);
        me["init"] = json!(initiative);
        me["skSlots"] = json!([["actives.rf_sword_thrust", 4, 10, 1, 1, 0, SLASH], ["actives.lunge", 3, 15, 2, 2, 0, SLASH]]);
        let mut b = scene(vec![me, unit(2, 0, 6, y)]);
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = start(8, 130);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    let apart = |b: &FlatBattleState| b.map.tile_dist(b.actors[0].tile, b.actors[1].tile);
    assert_eq!((apart(&b), b.actors[0].ap), (2, 5));
    let lunges = (1..101).filter(|&seed| {
        let mut b = b.clone();
        b.rng = FastRng::new(seed);
        step_by_script(&mut b, 0) == Some(1) && apart(&b) == 1 && b.actors[0].ap == 2
    }).count();
    assert_eq!(lunges, 100, "with somebody in reach of the lunge he hardly thinks of walking up");
    assert_eq!(step_by_script(&mut start(8, 60), 0), None, "a slow one walks up");
    assert_eq!(step_by_script(&mut start(5, 130), 0), None, "no room for a lunge");
}

#[test]
fn a_decapitation_is_for_the_wounded() {
    let mut me = unit(1, 1, 6, 6);
    me["skSlots"] = json!([["actives.cleave", 4, 12, 1, 1, 0, SLASH], ["actives.decapitate", 4, 15, 1, 1, 0, SLASH]]);
    let mut b = scene(vec![me, unit(2, 0, 6, 7)]);
    on_actor_turn_start(&mut b, 0);
    let plain = AttackProfile::primary_of(&b.actors[0]);
    let mut share = |hp: i16| {
        b.actors[1].hp = hp;
        (0..200).filter(|_| blow_against(&mut b, 0, 1, plain).is_decap).count()
    };
    assert_eq!((share(140), share(30)), (0, 0), "a healthy man, and one the next blow kills");
    assert!((60..160).contains(&share(90)));
}

#[test]
fn a_pummel_lacks_the_weight_of_a_smite() {
    let rows = json!([["actives.smite", 6, 10, 1, 1, 0, SLASH], ["actives.rf_pummel", 6, 25, 1, 1, 0, SLASH]]);
    let mut b = field(rows, &[(0, 6, 7)]);
    (b.actors[0].dmg_min, b.actors[0].dmg_max, b.actors[1].hp, b.actors[1].hp_max) = (40, 40, 1000, 1000);
    let hardest = |is_pummel: bool| {
        let blow = AttackProfile { is_pummel, ..AttackProfile::primary_of(&b.actors[0]) };
        let struck = |seed: u64| {
            let mut b = b.clone();
            b.rng = FastRng::new(seed);
            execute_attack(&mut b, 0, 1, &blow);
            1000 - b.actors[1].hp
        };
        (expected_damage_against(&b, 0, 1, &blow).0, (1..30).map(struck).max().unwrap())
    };
    let (smite, pummel) = (hardest(false), hardest(true));
    assert!(smite.0 > pummel.0 * 1.3 && f32::from(smite.1) > f32::from(pummel.1) * 1.3, "{smite:?} {pummel:?}");
}

#[test]
fn a_tired_man_rests_only_while_nobody_holds_him() {
    let share = |archer: bool| (1..101).filter(|&seed| {
        let mut me = unit(1, 1, 6, 6);
        me["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.recover", 9, 0, 0, 0, 0, 8]]);
        (me["fat"], me["fatMax"]) = (json!(80), json!(100));
        let mut foe = unit(2, 0, 6, 7);
        (foe["bArm"], foe["hArm"], foe["mdef"]) = (json!(300), json!(300), json!(40));
        foe["isRng"] = json!(archer);
        let mut b = scene(vec![me, foe]);
        on_actor_turn_start(&mut b, 0);
        b.rng = FastRng::new(seed);
        (b.actors[0].fat, b.actors[0].fat_max) = (80, 100);
        step_by_script(&mut b, 0) == Some(1) && b.actors[0].fat < 80
    }).count();
    assert_eq!(share(false), 0, "a fighter beside him");
    assert!(share(true) > 50, "a mere archer beside him");
}

#[test]
fn the_shield_goes_up_in_the_first_clash_and_after_a_walk() {
    let raised = |round: u16, walked: i8, foe: (i64, i64)| (1..101).filter(|&seed| {
        let mut me = unit(1, 1, 6, 6);
        me["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.shieldwall", 4, 20, 0, 0, 0, 8]]);
        me["hasSh"] = json!(true);
        let mut b = scene(vec![me, unit(2, 0, foe.0, foe.1)]);
        on_actor_turn_start(&mut b, 0);
        b.rng = FastRng::new(seed);
        b.round = round;
        b.actors[0].tiles_moved = walked;
        step_by_script(&mut b, 0) == Some(1) && b.actors[0].effects & EFF_SHIELDWALL != 0
    }).count();
    let (early, late) = (raised(1, 0, (6, 7)), raised(5, 0, (6, 7)));
    assert!(early > 25 && early < 75 && late < early, "{early} of 100, later {late}");
    assert_eq!((raised(5, 2, (6, 10)), raised(5, 0, (6, 10))), (100, 0), "nothing else to do after a walk");
}

#[test]
fn a_lost_battle_is_left_by_those_who_are_free_to_go() {
    let field = |leave: i64, start: i64, foe: i64| {
        let mut me = unit(1, 1, 3, 6);
        me["ai"] = json!([50, 20, 30, leave, 100, 100]);
        let mut b = scene(vec![me, unit(2, 0, 3, foe), unit(3, 0, 12, 6)]);
        b.enemies_at_start = start as _;
        on_actor_turn_start(&mut b, 0);
        let from = b.actors[0].tile;
        let gone = step_by_script(&mut b, 0) == Some(0) && b.actors[0].leaving;
        assert!(!gone || b.actors[0].tile != from);
        gone
    };
    assert!(field(100, 10, 9));
    assert!(!field(0, 10, 9), "his kind never leaves");
    assert!(!field(100, 2, 9), "half of them still stand");
    assert!(!field(100, 10, 7), "a fighter holds him");
}

#[test]
fn a_net_flies_before_a_blow() {
    let mut me = unit(1, 1, 6, 6);
    me["offNet"] = json!(true);
    me["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.throw_net", 5, 25, 1, 2, 0, 9]]);
    let thrown = |y: i64| (1..101).filter(|&seed| {
        let mut b = scene(vec![me.clone(), unit(2, 0, 6, y)]);
        on_actor_turn_start(&mut b, 0);
        b.rng = FastRng::new(seed);
        step_by_script(&mut b, 0) == Some(1) && b.actors[1].is_rooted() && b.actors[0].ap == 4
    }).count();
    assert_eq!(thrown(7), 100);
    assert!((40..80).contains(&thrown(8)), "{} of 100: he might close in instead", thrown(8));
    assert_eq!(thrown(9), 0, "out of range");
}

#[test]
fn a_long_lunge_crosses_two_free_tiles() {
    let mut b = field(json!([["actives.lunge", 4, 15, 2, 3, 0, SLASH]]), &[(0, 6, 9)]);
    let (from, there) = (b.actors[0].tile, b.actors[1].tile);
    assert_eq!(find_lunge_dest(&b, from, there, 2), -1);
    let end = find_lunge_dest(&b, from, there, 3);
    assert_eq!((b.map.tile_dist(from, end), b.map.tile_dist(end, there)), (2, 1));
    for t in b.map.neighbors[from as usize].into_iter().filter(|&t| t >= 0) {
        std::sync::Arc::make_mut(&mut b.map).static_blocked[t as usize] = 1;
    }
    assert_eq!(find_lunge_dest(&b, from, there, 3), -1, "no way through");
}

#[test]
fn a_stunning_blow_is_for_those_who_have_yet_to_strike() {
    let stunned = |change: &dyn Fn(&mut FlatActor)| (1..101).filter(|&seed| {
        let mut me = unit(1, 1, 6, 6);
        me["msk"] = json!(150);
        me["skSlots"] = json!([["actives.bash", 4, 10, 1, 1, 0, SLASH], ["actives.knock_out", 4, 20, 1, 1, 0, SLASH]]);
        let mut b = scene(vec![me, unit(2, 0, 6, 7)]);
        on_actor_turn_start(&mut b, 0);
        b.rng = FastRng::new(seed);
        change(&mut b.actors[1]);
        step_by_script(&mut b, 0) == Some(1) && b.actors[0].fat == 20
    }).count();
    let (short, long) = (stunned(&|_| ()), stunned(&|o| o.flags |= FL_IS_2H));
    assert!((30..70).contains(&short) && (60..90).contains(&long), "{short} of 100, two-handed {long}");
    assert_eq!(stunned(&|o| o.is_turn_done = 1), 0, "he has struck already");
    assert_eq!(stunned(&|o| o.fat = o.fat_max), 0, "too tired to strike");
    assert_eq!(stunned(&|o| o.hp = 10), 0, "a plain blow does for him");
}

#[test]
fn a_slow_man_takes_adrenaline_at_the_end_of_the_round() {
    let field = |init: i64, seed: u64| {
        let mut me = unit(1, 1, 6, 6);
        me["init"] = json!(init);
        me["skSlots"] = json!([["actives.cudgel", 6, 15, 1, 1, 0, SLASH], ["actives.adrenaline", 1, 20, 0, 0, 0, 8]]);
        let mut foes = [unit(2, 0, 6, 7), unit(3, 0, 5, 7)];
        for f in &mut foes {
            f["init"] = json!(80);
        }
        let [x, y] = foes;
        let mut b = scene(vec![me, x, y]);
        on_actor_turn_start(&mut b, 0);
        b.actors[0].ap = 3;
        b.rng = FastRng::new(seed);
        b
    };
    let waits = (1..101).filter(|&seed| step_by_script(&mut field(30, seed), 0) == Some(2)).count();
    assert!((45..75).contains(&waits), "{waits} of 100");
    let mut b = field(30, 1);
    b.actors[0].wait_spent = 1;
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert!(b.actors[0].effects & EFF_ADRENALINE != 0 && b.actors[0].ap == 2);
    let mut quick = field(120, 1);
    quick.actors[0].wait_spent = 1;
    assert_eq!(step_by_script(&mut quick, 0), None, "he acts first anyway");
}

#[test]
fn guards_go_to_meet_the_enemy_behind_their_shields() {
    let field = |wall: i64| {
        let mut me = unit(1, 1, 6, 4);
        me["ai"] = json!([40, 35, 25, 0, 100, wall, 60, 0, 0]);
        me["hasSh"] = json!(true);
        me["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.shieldwall", 4, 20, 0, 0, 0, 8]]);
        let mut b = scene(vec![me, unit(2, 0, 6, 10)]);
        on_actor_turn_start(&mut b, 0);
        b
    };
    let mut b = field(2000);
    let from = b.actors[0].tile;
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert!(b.actors[0].effects & EFF_SHIELDWALL != 0 && b.actors[0].tile == from);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert!(b.actors[0].tile != from);
    assert_eq!(step_by_script(&mut field(100), 0), None);
}

#[test]
fn a_blow_at_hand_is_one_he_can_pay_for() {
    let mut b = field(json!([["actives.slash", 4, 10, 1, 1, 0, SLASH]]), &[(0, 6, 7)]);
    assert!(has_blow_at_hand(&b, 0));
    b.actors[0].ap = 3;
    assert!(!has_blow_at_hand(&b, 0));
    b.actors[0].ap = 9;
    b.actors[1].tile = -1;
    assert!(!has_blow_at_hand(&b, 0));
}

#[test]
fn archers_shoot_into_the_crowd_but_not_beside_their_own() {
    let field = |others: &[(i64, i64, i64)]| {
        let mut me = unit(1, 1, 6, 2);
        (me["isRng"], me["isBow"], me["ammo"], me["pMaxR"]) = (json!(true), json!(true), json!(10), json!(7));
        me["skSlots"] = json!([["actives.quick_shot", 4, 10, 2, 7, 0, 13]]);
        let mut units = vec![me, unit(2, 0, 3, 7), unit(3, 0, 9, 7)];
        units.extend(others.iter().enumerate().map(|(i, &(side, x, y))| unit(4 + i as i64, side, x, y)));
        let mut b = scene(units);
        on_actor_turn_start(&mut b, 0);
        b
    };
    // Out of 100 shots, how many are meant for one of `men`.
    let meant = |b: &FlatBattleState, men: &[usize]| (1..101).filter(|&seed| {
        let mut b = b.clone();
        b.rng = FastRng::new(seed);
        men.contains(&aim(&mut b, 0, 1))
    }).count();
    let crowd = meant(&field(&[(0, 9, 8), (0, 10, 7)]), &[2, 3, 4]);
    assert!(crowd > 85, "{crowd}: those who stand together");
    let mut brawl = field(&[(1, 9, 8), (1, 10, 7)]);
    let alone = meant(&brawl, &[1]);
    assert!(alone > 85, "{alone}: the one without friends of the archer around him");
    brawl.is_mirror = true;
    assert_eq!(aim(&mut brawl, 0, 2), 2);
}

#[test]
fn a_board_that_does_not_say_knows_what_orcs_are_like() {
    let mut orc = unit(1, 1, 6, 6);
    orc["skSlots"] = json!([["actives.chop", 4, 10, 1, 1, 0, SLASH], ["actives.charge", 4, 20, 2, 3, 0, 8]]);
    assert_eq!(scene(vec![orc.clone(), unit(2, 0, 6, 10)]).actors[0].taste.wall, 25);
    orc["ai"] = json!([50, 25, 25, 0, 0, 50, 80, 0, 0]);
    assert_eq!(scene(vec![orc, unit(2, 0, 6, 10)]).actors[0].taste.wall, 50);
    assert_eq!(scene(vec![unit(1, 1, 6, 6), unit(2, 0, 6, 10)]).actors[0].taste.wall, 100);
}

#[test]
fn level_two_ridge_preserves_pursuit_but_blocks_stationary_fire() {
    let mut archer = unit(1, 1, 6, 2);
    (archer["isRng"], archer["isBow"], archer["ammo"], archer["pMaxR"]) = (json!(true), json!(true), json!(10), json!(7));
    archer["skSlots"] = json!([["actives.quick_shot", 4, 10, 2, 7, 0, 13]]);
    let mut b = scene(vec![archer, unit(2, 0, 6, 7)]);
    let (here, there) = (b.actors[0].tile, b.actors[1].tile);
    let map = std::sync::Arc::make_mut(&mut b.map);
    for t in 0..map.n_tiles {
        if map.tile_dist(t as i16, here) == 2 {
            map.levels[t] = 2;
        }
    }
    assert!(!has_los(&b.map, here, there));
    // V6.3 sight probe ringBow2: the agent knows its foe and cannot shoot.
    assert!(b.tracks_foe(0, 1));
    assert!(!can_aim(&b, 0, here, there) && !can_aim(&b, 1, there, here));
    on_actor_turn_start(&mut b, 0);
    let ammo = b.actors[0].ammo;
    step_ordinary(&mut b, 0, REGIME_ENEMY_AGGRO);
    assert_eq!(b.actors[0].ammo, ammo);
}

#[test]
fn a_wolf_bites_once_a_turn_beside_its_riders_blows() {
    let rows = |bites: i64| json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.wolf_bite", bites, 10, 1, 1, 0, 9]]);
    let bites = |cost: i64| {
        let mut goblin = unit(2, 1, 6, 7);
        goblin["skSlots"] = rows(cost);
        let mut b = scene(vec![unit(1, 0, 6, 6), goblin]);
        on_actor_turn_start(&mut b, 1);
        assert_eq!(b.actors[1].beast.steed_bites, cost == 0);
        let free = (0..12).filter(|_| {
            let ap = b.actors[1].ap;
            let done = crate::policy::step_by_script(&mut b, 1) == Some(1) && b.actors[1].ap == ap;
            b.actors[0].hp = 140;
            done
        }).count();
        free
    };
    assert_eq!((bites(0), bites(5)), (1, 0));
}

#[test]
fn a_man_in_the_way_puts_an_archer_off() {
    // Two alike, one of them behind a comrade.
    let mut bow = unit(4, 1, 6, 2);
    bow["skSlots"] = json!([["actives.quick_shot", 4, 10, 2, 7, 0, 13]]);
    (bow["isRng"], bow["isBow"], bow["pMaxR"]) = (json!(true), json!(true), json!(7));
    let mut b = scene(vec![unit(1, 0, 4, 7), unit(2, 0, 8, 7), unit(3, 0, 8, 6), bow]);
    on_actor_turn_start(&mut b, 3);
    let p = AttackProfile::primary_of(&b.actors[3]);
    assert!(p.is_ranged);
    let plain = |b: &FlatBattleState, i: usize| calc_hitchance(b, 3, i, &p) as f32 * 0.01;
    assert!((ai_hitchance(&b, 3, 0, &p) - plain(&b, 0)).abs() < 1e-3, "a clear line");
    assert!((ai_hitchance(&b, 3, 1, &p) - (plain(&b, 1) * 0.25).max(0.05)).abs() < 1e-3, "three of four shots stop at the man in front");
}
