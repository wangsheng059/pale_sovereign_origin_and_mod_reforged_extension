use super::*;
use crate::combat::mammoth::{line, push, Stop};
use crate::state::frontier as fh;

fn skirmish(actors: Vec<Value>, tiles: Vec<Value>) -> FlatBattleState {
    let v = json!({"w":18,"h":18,"round":1,"actors":actors,"rootId":1,"frontTiles":tiles});
    parse_live_public_json(&v.to_string(), 63).unwrap().0
}
fn mounted() -> Value {
    let mut u = unit(1, 0, 4, 4);
    u["mt"] = json!({"on":1,"id":"tundra_mammoth","fam":"mammoth","dur":165,"durM":165,
        "fatM":96,"fat":0,"sad":95,"mmG":20,"tier":3,"sh":35,"swA":4});
    u
}

#[test]
fn stable_skill_keys_are_distinct_even_for_shared_actives() {
    let mut ids = std::collections::BTreeSet::new();
    for row in FRONT_ACTIONS {
        let n = ssid_from_name(row.id);
        assert_eq!(FrontSkill::from_ssid(n), Some(row.skill), "{}", row.id);
        assert!(ids.insert(n));
        assert_eq!(row.id, row.skill.data().id);
    }
    assert_eq!(ids.len(), 32);
    assert_eq!(FrontSkill::from_ssid(0), None);
    assert_eq!(FrontSkill::from_ssid(202), None);
    assert_eq!(FrontSkill::from_ssid(235), None);
}

#[test]
fn clear_lane_then_collision_preserves_occupancy_and_both_impacts() {
    let mut b = board(
        vec![unit(1, 0, 4, 4), unit(2, 1, 4, 5), unit(3, 0, 4, 7)],
        vec![],
    );
    let origin = b.actors[0].tile;
    b.actors[2].mass = 60;
    let p = line(&b, 0, 1, origin, true);
    assert_eq!((p.steps, p.left, p.fall, p.stop), (1, 2, 0, Stop::Actor(2)));
    assert_eq!(p.bonus(&b, 0), -1.8);
    let previous = b.actors[1].tile;
    b.actors[1].effects |= EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE;
    assert!(!push(&mut b, 0, 1, 50));
    assert_eq!(b.occ_actor[previous as usize], -1);
    assert_eq!(b.occ_actor[4 * 18 + 6], 1);
    assert_eq!(b.occ_actor[4 * 18 + 8], 2);
    assert_eq!(
        b.actors[1].effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE),
        0
    );
    for t in &b.actors[1..3] {
        assert!(t.hp < 120 && t.stagger_turns > 0);
    }
    assert_eq!(b.actors[2].hp, b.actors[1].hp);
}

#[test]
fn front_charge_respects_cliffs_walls_bodies_and_immobilization() {
    let mut b = board(vec![unit(1, 0, 4, 4), unit(2, 1, 4, 5)], vec![]);
    let origin = b.actors[0].tile;
    let start = b.actors[1].tile;
    assert_eq!(line(&b, 0, 1, origin, true).steps, 3);
    b.actors[1].front.size = 7;
    assert_eq!(line(&b, 0, 1, origin, true).steps, 1);
    b.actors[1].front.size = 9;
    assert!(!push(&mut b, 0, 1, 50));
    assert_eq!(b.actors[1].hp, 120);
    b.actors[1].front.size = 5;
    b.actors[1].effects |= EFF_ROOTED;
    assert!(!push(&mut b, 0, 1, 50));
    assert_eq!(b.actors[1].tile, start);
    b.actors[1].effects &= !EFF_ROOTED;
    b.actors[1].front.roles |= fh::IMMUNE_PUSH;
    assert!(!push(&mut b, 0, 1, 60));
    assert_eq!((b.actors[1].hp, b.actors[1].tile), (111, start));
    b.actors[1].front.roles = 0;
    let map = std::sync::Arc::make_mut(&mut b.map);
    map.levels[start as usize] = 3;
    map.static_blocked[(start + 2) as usize] = 1;
    let p = line(&b, 0, 1, origin, false);
    assert_eq!((p.steps, p.fall, p.stop), (1, 2, Stop::Wall));
    assert!(push(&mut b, 0, 1, 60));
    assert_eq!(b.actors[1].tile, start + 1);
    assert!(b.actors[1].is_stunned());
    assert_eq!(b.actors[1].hp, 51);
}

#[test]
fn typed_mammoth_costs_are_per_tile_and_never_leak_between_cached_edges() {
    let mut b = skirmish(
        vec![mounted(), unit(2, 1, 9, 9)],
        vec![
            json!([4, 4, 1, 0]),
            json!([4, 5, 1, 2]),
            json!([5, 4, 3, 0]),
            json!([4, 6, 5, 0]),
        ],
    );
    let a = &mut b.actors[0];
    a.mv_ap = [4; 3];
    a.mv_fat = [5; 3];
    assert_eq!(a.mount.family, MountFamily::Mammoth);
    assert_eq!(a.mount.effective_size_value(), 9);
    assert!(a.is_giant_net_immune());
    assert!(b.field.snow_charge(4 * 18 + 5));
    assert!(!b.field.snow_charge(4 * 18 + 6));
    let a = &b.actors[0];
    assert_eq!(b.step_price(a, a.tile, a.tile + 1, 0), (3, 3));
    assert_eq!(b.step_price(a, a.tile, 5 * 18 + 4, 0), (4, 3));
    assert_eq!(b.step_price(a, a.tile, a.tile - 1, 0), (4, 5));
    assert_eq!(b.step_price(a, a.tile + 1, a.tile, 0), (5, 3));
    let g = crate::hex::compute_reachable(&b, 0, 9);
    let v = crate::hex::compute_reachable_view(&PublicBoardView::from_state(&b), 0, 9);
    assert_eq!(g.best_ap, v.best_ap);
    assert_eq!(g.best_fat, v.best_fat);
    assert_eq!(g.best_ap[a.tile as usize + 1], 3);
    assert_eq!(g.best_ap[a.tile as usize - 1], 4);
    assert_eq!(charge_price(&b, 0, false).unwrap().2, 22);
    b.actors[0].mount.saddle = 0;
    assert_eq!(charge_price(&b, 0, false).unwrap().2, 28);
    b.round += 2;
    assert_eq!(
        b.step_price(&b.actors[0], 4 * 18 + 5, 4 * 18 + 4, 0),
        (3, 3)
    );
}
