//! What the enemy scripts and the enemy step do in small set scenes.

mod beasts;
mod choices;
mod company;
mod crusaders;
mod cult;
mod doubles;
mod humans;
mod moves;
mod undead;

use crate::{combat::*, enemy_bc::*, state::*};
use serde_json::{json, Value};

/// A plain fighter of `side` at (x, y); tests add skills and traits on top.
pub(super) fn unit(id: i64, side: i64, x: i64, y: i64) -> Value {
    json!({"id":id,"side":side,"x":x,"y":y,"ap":9,"apMax":9,"hp":140,"hpMax":140,"fat":0,"fatMax":120,
      "msk":80,"rsk":75,"mdef":5,"rdef":7,"vis":7,"dMin":30,"dMax":40,"mor":3,"pAp":4,"pMaxR":1})
}

/// An open 16x16 field in round 2. The unit with id 1 is the one whose turn it is.
pub(super) fn scene(units: Vec<Value>) -> FlatBattleState {
    let order: Vec<Value> = units.iter().map(|u| u["id"].clone()).collect();
    let live = json!({"w":16,"h":16,"round":2,"rootId":1,"tq":order,"actors":units,"tiles":[]});
    parse_live_public_json(&live.to_string(), 7).unwrap().0
}

const SLASH: i64 = 1 | 8;

#[test]
fn an_enemy_without_points_left_has_its_skills_back_next_turn() {
    let me = unit(1, 0, 3, 5);
    let mut foe = unit(2, 1, 9, 5);
    foe["ap"] = json!(1);
    foe["skSlots"] = json!([
        ["actives.slash", 4, 10, 1, 1, 0, 1],
        ["actives.shieldwall", 4, 20, 0, 0, 0, 0],
        ["actives.rf_onslaught", 7, 30, 0, 0, 0, 0],
        ["actives.throw_net", 4, 25, 1, 3, 0, 0]
    ]);
    // Bits: 8 usable, 16 affordable, 32 both reported.
    foe["skWep"] = json!([32 | 8, 32, 32 | 16, 32 | 8]);
    let mut b = scene(vec![me, foe]);
    let open = |b: &FlatBattleState, ssid| !b.actors[1].is_live_slot_root_unusable(ssid);
    assert!(open(&b, SSID_PRIMARY_MELEE) && open(&b, SSID_THROW_NET), "only the price was in the way");
    assert!(!open(&b, SSID_SHIELDWALL) && !open(&b, SSID_RF_ONSLAUGHT));
    on_actor_turn_start(&mut b, 1);
    assert!(open(&b, SSID_SHIELDWALL));
    assert!(!open(&b, SSID_RF_ONSLAUGHT), "one use per battle");
}

#[test]
fn a_refused_action_does_not_end_the_enemy_turn() {
    let me = unit(1, 0, 6, 5);
    let mut foe = unit(2, 1, 6, 6);
    foe["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH]]);
    let mut b = scene(vec![me, foe]);
    on_actor_turn_start(&mut b, 1);
    let refused = EnemyBcCand { act_type: EACT_AOE_OR_SPECIAL, sub_op: ESUB_FLING_BACK, dest_tile: -1, target_uid: 0, ap_cost: 4, fat_cost: 0, aux_tile: -1 };
    assert_eq!(execute_enemy_bc_cand(&mut b, 1, &refused), 0);
    assert_eq!(act_or_improvise(&mut b, 1, &refused), 1);
    assert!(b.actors[1].ap < 9, "it struck instead");
}
