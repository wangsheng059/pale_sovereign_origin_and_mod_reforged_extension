//! What men do besides striking: tear shields aside, change places, weapons and hands, stand their ground, call the others.

use super::*;
use crate::policy::step_by_script;

/// The bits of `Taste::LACKS`, and the one for archers.
const NO_SPLITTING: i64 = 4;
const NO_RIPOSTE: i64 = 8;
const NO_STUNNING: i64 = 64;

fn taste(lacks: i64) -> Value {
    json!([50, 20, 30, 0, 100, 0, 60, 0, 0, lacks])
}

fn slash() -> Value {
    json!(["actives.slash", 4, 10, 1, 1, 0, SLASH])
}

/// An enemy at (6, 6) whose turn it is, with `more` on top of a sword.
fn me(rows: Value, more: &[(&str, Value)]) -> Value {
    let mut u = unit(1, 1, 6, 6);
    u["skSlots"] = rows;
    for (key, value) in more {
        u[*key] = value.clone();
    }
    u
}

fn man(id: i64, x: i64, y: i64, more: &[(&str, Value)]) -> Value {
    let mut u = unit(id, 0, x, y);
    for (key, value) in more {
        u[*key] = value.clone();
    }
    u
}

fn shielded(id: i64, x: i64, y: i64, fatigue: i64) -> Value {
    man(id, x, y, &[("hasSh", json!(true)), ("shC", json!(24)), ("shM", json!(15)), ("fat", json!(fatigue))])
}

/// In how many of 100 battles the first step fulfils `is`.
fn share(units: Vec<Value>, set: impl Fn(&mut FlatBattleState), is: impl Fn(&FlatBattleState, &FlatBattleState) -> bool) -> usize {
    let mut start = scene(units);
    on_actor_turn_start(&mut start, 0);
    set(&mut start);
    (1..101).filter(|&seed| {
        let mut b = start.clone();
        b.rng = FastRng::new(seed);
        step_by_script(&mut b, 0);
        is(&start, &b)
    }).count()
}

fn as_is(_: &mut FlatBattleState) {}

#[test]
fn a_shield_is_split_now_and_then_by_those_who_think_of_it() {
    let rows = json!([slash(), ["actives.split_shield", 4, 15, 1, 1, 0, SLASH]]);
    let split = |lacks: i64, foe: Value| share(vec![me(rows.clone(), &[("ai", taste(lacks))]), foe], as_is, |x, y| y.actors[1].sh_cond < x.actors[1].sh_cond);
    // Hard to hit, so that a blow scores little.
    let mut guard = shielded(2, 6, 7, 0);
    guard["mdef"] = json!(70);
    let some = split(0, guard.clone());
    assert!((5..75).contains(&some), "{some} of 100");
    assert_eq!(split(0, shielded(2, 6, 7, 0)), 0, "a good blow is worth far more");
    assert_eq!(split(NO_SPLITTING, guard), 0, "his agent has no such behavior");
    assert_eq!(split(0, man(2, 6, 7, &[])), 0);
}

#[test]
fn the_hook_goes_for_a_shield_bearer_with_strength_left() {
    let rows = json!([slash(), ["actives.rf_hook_shield", 3, 19, 1, 1, 0, 9]]);
    let hooked = |fatigue: i64, ap: i64| {
        let units = vec![me(rows.clone(), &[("ap", json!(ap)), ("ai", taste(0))]), shielded(2, 6, 7, fatigue)];
        share(units, move |b| b.actors[0].ap = ap as i16, |_, b| b.actors[0].ap < ap as i16 && b.actors[0].ap % 4 != 1)
    };
    assert!(hooked(0, 3) > 90, "nothing else to do with three points");
    assert!((5..95).contains(&hooked(0, 9)), "{} of 100 against a blow", hooked(0, 9));
    assert_eq!(hooked(110, 3), 0, "a spent man is no danger");
}

#[test]
fn a_riposte_answers_two_who_have_struck_at_him() {
    let rows = json!([slash(), ["actives.riposte", 4, 20, 0, 0, 0, 8]]);
    let up = |lacks: i64, foes: usize, struck: u8| {
        let mut units = vec![me(rows.clone(), &[("ai", taste(lacks))])];
        units.extend((0..foes).map(|i| man(2 + i as i64, 6 + i as i64, 7 - i as i64, &[])));
        share(units, move |b| b.actors[0].struck_at = struck, |_, b| b.actors[0].effects & EFF_RIPOSTE != 0)
    };
    let some = up(0, 2, 1);
    assert!((15..90).contains(&some), "{some} of 100");
    assert_eq!((up(0, 1, 1), up(0, 2, 0), up(NO_RIPOSTE, 2, 1)), (0, 0, 0));
}

#[test]
fn blows_struck_at_a_man_count_until_his_turn_ends() {
    let mut b = scene(vec![me(json!([slash()]), &[]), man(2, 6, 7, &[])]);
    on_actor_turn_start(&mut b, 0);
    let p = AttackProfile::primary_of(&b.actors[0]);
    assert!(execute_attack(&mut b, 0, 1, &p));
    assert_eq!((b.actors[0].struck_at, b.actors[1].struck_at), (0, 1));
    on_actor_turn_start(&mut b, 1);
    b.actors[1].is_turn_done = 1;
    on_actor_turn_end(&mut b, 1);
    assert_eq!(b.actors[1].struck_at, 0);
}

#[test]
fn an_officer_rallies_those_who_waver_once_a_round() {
    let rows = json!([slash(), ["actives.rally_the_troops", 5, 25, 0, 0, 0, 8]]);
    let friend = |morale: i64, y: i64| {
        let mut u = unit(3, 1, 6, y);
        u["mor"] = json!(morale);
        u
    };
    let called = |morale: i64, y: i64, done: bool| {
        let units = vec![me(rows.clone(), &[("brav", json!(90))]), man(2, 6, 7, &[]), friend(morale, y)];
        share(units, move |b| if done { b.actors[0].rallied_round = b.round }, |_, b| b.actors[0].rallied_round == b.round && b.actors[0].ap == 4)
    };
    let some = called(1, 4, false);
    assert!((10..95).contains(&some), "{some} of 100");
    assert_eq!((called(3, 4, false), called(1, 1, false), called(1, 4, true)), (0, 0, 0), "nobody to call, out of earshot, done");
}

#[test]
fn a_fighter_without_a_weapon_takes_one_out_or_uses_his_fists() {
    let bag = json!([[6, 4, 10, 1, 1, 0, 35, 45, 90, 25, 0, 0, 1, 0]]);
    let mut unarmed = me(json!([]), &[("noWep", json!(true)), ("bagSlots", bag)]);
    let mut b = scene(vec![unarmed.clone(), man(2, 6, 7, &[])]);
    on_actor_turn_start(&mut b, 0);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert!(b.actors[0].pri_is_wep != 0 && b.actors[0].n_bag_weapons == 0, "the spare weapon is in his hand");

    unarmed["bagSlots"] = json!([]);
    let disarmed = |b: &mut FlatBattleState| b.actors[0].disarm_turns = 1;
    let punched = share(vec![unarmed, man(2, 6, 7, &[])], disarmed, |x, y| x.actors[0].ap - y.actors[0].ap == 4);
    assert_eq!(punched, 100);
}

#[test]
fn an_assassin_makes_up_a_bomb_for_a_crowd() {
    let bombs = |left: i64, foes: &[(i64, i64)], kind: u8| {
        let mut units = vec![me(json!([slash()]), &[("bombsUp", json!(left))])];
        units.extend(foes.iter().enumerate().map(|(i, &(x, y))| man(2 + i as i64, x, y, &[])));
        share(units, as_is, |_, b| b.actors[0].bomb_mask == kind && i64::from(b.actors[0].bombs_up_sleeve) == left - 1)
    };
    let crowd = [(6, 9), (6, 10), (7, 9)];
    let (daze, fire) = (bombs(2, &crowd, BOMB_DAZE), bombs(1, &crowd, BOMB_FIRE));
    assert!(daze > 20 && fire > 20, "{daze} and {fire} of 100");
    assert_eq!((bombs(1, &crowd, BOMB_DAZE), bombs(2, &crowd, BOMB_FIRE)), (0, 0), "daze first, fire next");
    assert_eq!(bombs(2, &crowd[..1], BOMB_DAZE), 0, "one man is not worth it");
}

#[test]
fn a_barbarian_from_the_second_rank_takes_the_place_of_a_friend_in_need() {
    let rows = json!([["actives.barbarian_fury", 3, 5, 1, 1, 0, 8]]);
    let swapped = |foes: usize| {
        let mut units = vec![me(rows.clone(), &[]), unit(9, 1, 6, 7)];
        units.extend([(6, 8), (7, 7), (5, 7)].iter().take(foes).enumerate().map(|(i, &(x, y))| man(2 + i as i64, x, y, &[])));
        share(units, as_is, |x, y| x.actors[0].tile == y.actors[1].tile && x.actors[1].tile == y.actors[0].tile)
    };
    assert!(swapped(2) > 90, "{} of 100", swapped(2));
    assert_eq!(swapped(1), 0, "one enemy is no need");
}

#[test]
fn scripted_rotation_rejects_impossible_partners_before_the_draw() {
    let rows = json!([["actives.barbarian_fury", 3, 5, 1, 1, 0, 8]]);
    let mut start = scene(vec![me(rows, &[]), unit(9, 1, 6, 7), man(2, 6, 8, &[]), man(3, 7, 7, &[])]);
    on_actor_turn_start(&mut start, 0);
    let (from, to) = (start.actors[0].tile, start.actors[1].tile);
    for case in ["mortar", "unhold", "cliff", "wheeled", "stunned", "rooted", "legal"] {
        let mut b = start.clone();
        match case {
            "mortar" => {
                b.actors[1].skills |= SK_FIRE_MORTAR;
                b.actors[1].hp_max = 9999;
            }
            "unhold" => b.actors[1].effects |= EFF_UNHOLD_RACIAL,
            "cliff" => std::sync::Arc::make_mut(&mut b.map).levels[to as usize] = 2,
            "wheeled" => b.actors[0].mount.wheeled = true,
            "stunned" => b.actors[1].effects |= EFF_STUNNED,
            "rooted" => b.actors[1].effects |= EFF_ROOTED,
            _ => {}
        }
        let before = (b.actors[0].ap, b.actors[0].fat, b.rng.state);
        let code = step_by_script(&mut b, 0);
        if case == "legal" {
            assert_eq!(code, Some(1));
            assert_eq!((b.actors[0].tile, b.actors[1].tile), (to, from));
            assert_eq!((b.actors[0].ap, b.actors[0].fat), (before.0 - 3, before.1 + 5));
            assert_eq!(b.actors[0].last_rot_partner_uid, 1);
            assert_eq!((b.occ_actor[from as usize], b.occ_actor[to as usize]), (1, 0));
            continue;
        }
        assert_eq!(code, None, "{case}");
        let swap = EnemyBcCand { act_type: EACT_MOVE_FLANK, sub_op: ESUB_ROTATION, dest_tile: to,
            target_uid: 1, ap_cost: 3, fat_cost: 5, aux_tile: -1 };
        assert_eq!(execute_enemy_bc_cand(&mut b, 0, &swap), 0, "{case}");
        assert_eq!((b.actors[0].ap, b.actors[0].fat, b.rng.state), before, "{case}");
        assert_eq!((b.actors[0].tile, b.actors[1].tile), (from, to), "{case}");
        assert_eq!((b.occ_actor[from as usize], b.occ_actor[to as usize]), (0, 1), "{case}");
    }
}

#[test]
fn a_skill_without_a_behavior_is_dropped() {
    let rows = json!([slash(), ["actives.knock_out", 4, 20, 1, 1, 0, SLASH], ["actives.riposte", 4, 20, 0, 0, 0, 8]]);
    let knows = |side: i64, lacks: i64| {
        let mut u = me(rows.clone(), &[("ai", taste(lacks))]);
        u["side"] = json!(side);
        let b = scene(vec![u, man(2, 9, 9, &[("side", json!(1 - side))])]);
        (b.actors[0].has_skill_slot(SSID_STUN), b.actors[0].has_skill_slot(SSID_RIPOSTE))
    };
    assert_eq!(knows(1, 0), (true, true));
    assert_eq!(knows(1, NO_STUNNING | NO_RIPOSTE), (false, false));
    assert_eq!(knows(0, NO_STUNNING | NO_RIPOSTE), (true, true), "the player decides for himself");
}

#[test]
fn a_fire_lance_burns_once() {
    let rows = json!([["actives.thrust", 4, 10, 1, 1, 0, SLASH], ["actives.ignite_firelance", 4, 5, 1, 1, 40, 13]]);
    let lancer = |burnt: bool| scene(vec![me(rows.clone(), &[("burnt", json!(burnt))]), man(2, 6, 7, &[])]);
    assert!(!lancer(true).actors[0].has_skill_slot(SSID_AOE_SPLIT));
    let mut b = lancer(false);
    on_actor_turn_start(&mut b, 0);
    let a = &b.actors[0];
    let slot = a.find_skill_slot_idx(SSID_AOE_SPLIT).expect("not yet burnt");
    let flames = AttackProfile::from_secondary_slot(a, a.skill_slots[slot], a.slot_dmg_meta[slot], Some(slot));
    assert!(flames.is_flames() && execute_attack(&mut b, 0, 1, &flames));
    assert!(!b.actors[0].has_skill_slot(SSID_AOE_SPLIT) && b.actors[0].has_skill_slot(SSID_PRIMARY_MELEE));
}

#[test]
fn a_catcher_is_known_by_his_man() {
    let rows = json!([["actives.strike", 5, 10, 1, 2, 0, SLASH], ["actives.catch_enemy", 6, 25, 2, 2, 0, 1], ["actives.rattle", 7, 15, 2, 2, 0, 9]]);
    let held = |y: i64, rooted: bool| scene(vec![me(rows.clone(), &[]), man(2, 6, y, &[("isRoot", json!(rooted))])]).actors[0].beast.holds;
    assert_eq!((held(8, true), held(8, false), held(7, true)), (1, -1, -1));
}

#[test]
fn one_shield_bearer_stays_with_the_archers() {
    const WARDS: i64 = 512;
    let stays = |bits: i64, archer_y: i64, rival: bool| {
        let mut archer = unit(3, 1, 6, archer_y);
        archer["isRng"] = json!(true);
        let mut units = vec![me(json!([slash(), ["actives.shieldwall", 4, 20, 0, 0, 0, 8]]), &[("ai", taste(bits)), ("hasSh", json!(true))]), man(2, 6, 11, &[]), archer];
        if rival {
            let mut u = units[0].clone();
            (u["id"], u["y"]) = (json!(4), json!(archer_y + 1));
            units.push(u);
        }
        share(units, as_is, |_, b| b.actors[0].ward_round == b.round)
    };
    let some = stays(WARDS, 4, false);
    assert!((10..45).contains(&some), "{some} of 100");
    assert_eq!((stays(0, 4, false), stays(WARDS, 1, false), stays(WARDS, 4, true)), (0, 0, 0), "no such behavior, too far away, another is closer");
}

#[test]
fn a_long_weapon_gets_ready_behind_friends_who_fight() {
    let rows = json!([["actives.impale", 6, 15, 1, 2, 0, SLASH], ["actives.rf_follow_up", 4, 15, 0, 0, 0, 8]]);
    let ready = |foe: Value, friend: (i64, i64)| {
        let me = me(rows.clone(), &[("is2H", json!(true)), ("pMaxR", json!(2))]);
        share(vec![me, foe, unit(3, 1, friend.0, friend.1)], as_is, |_, b| b.actors[0].effects2 & EFF2_FOLLOW_UP != 0)
    };
    assert!(ready(man(2, 6, 8, &[]), (6, 7)) > 60);
    assert_eq!(ready(man(2, 6, 8, &[]), (1, 1)), 0, "nobody to strike along with");
    assert_eq!(ready(man(2, 6, 8, &[("hp", json!(5)), ("bArm", json!(0))]), (6, 7)), 0, "his own blow is enough");
}

#[test]
fn the_vigorous_pay_less_for_a_blow_after_a_walk() {
    let mut b = scene(vec![me(json!([slash()]), &[]), man(2, 9, 9, &[])]);
    b.actors[0].va_tiles = 2;
    let price = |b: &FlatBattleState| b.actors[0].blow_cost(b.actors[0].primary_attack_slot_idx().unwrap()).0;
    assert_eq!(price(&b), 4);
    b.actors[0].perks |= PERK_VIGOROUS_ASSAULT;
    assert_eq!(price(&b), 3);
}
