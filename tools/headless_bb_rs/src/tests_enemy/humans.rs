use super::*;
use crate::policy::{step_by_script, step_ordinary, REGIME_ENEMY_AGGRO};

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
    // Only area attacks, spells, a touch, a drum, a handgonne or a mortar.
    const WITHOUT: [&str; 16] = [
        "Unhold", "UnholdFrost", "UnholdBog", "BarbarianUnhold", "BarbarianUnholdFrost", "Schrat", "Lindwurm", "lindwurm_tail",
        "Hexe", "Necromancer", "SkeletonPriest", "Ghost", "RF_Banshee", "BarbarianDrummer", "Gunner", "Mortar",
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
    let mut b = field(8);
    b.actors[4].ap = 6;
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert!(b.actors[4].effects & EFF_RF_COMMANDED != 0);
    assert_eq!((b.actors[4].ap, b.turn_queue[b.tq_head]), (7, 4));
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (4, 20));

    let mut b = field(11);
    let start = b.actors[0].tile;
    assert_eq!(step_by_script(&mut b, 0), Some(1), "he walks into range first");
    assert!(b.actors[0].tile != start && b.actors[0].ap >= 5);
    assert_eq!(step_by_script(&mut b, 0), Some(1));
    assert!(b.actors[4].effects & EFF_RF_COMMANDED != 0);

    let mut b = field(7);
    b.actors[4].stun_turns = 1;
    b.actors[4].effects |= EFF_STUNNED;
    assert_eq!(step_by_script(&mut b, 0), None);
}
