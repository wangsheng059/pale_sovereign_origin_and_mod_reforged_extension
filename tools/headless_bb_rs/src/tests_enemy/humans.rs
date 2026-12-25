use super::*;
use crate::policy::{step_ordinary, REGIME_ENEMY_AGGRO};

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
