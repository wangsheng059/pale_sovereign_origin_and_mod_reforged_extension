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

use FrontSkill::*;

fn quote(id: FrontSkill) -> Value {
    let d = id.data();
    json!([d.id, d.ap, d.fatigue, d.min, d.max, 0, 8, 100, 0, 0, 0])
}
fn specialist(ids: &[FrontSkill], roles: u32) -> Value {
    let mut a = unit(1, 0, 4, 4);
    a["skSlots"] = json!(ids.iter().copied().map(quote).collect::<Vec<_>>());
    a["fh"] = json!({"tags":roles,"size":5});
    a["msk"] = json!(120);
    a["rsk"] = json!(120);
    a
}
fn cmd(b: &FlatBattleState, id: FrontSkill) -> Option<CandidateAction> {
    generate_candidates_unpruned_rs(b, 0).into_iter().find(|c| {
        c.kind == FRONTIER_KIND
            && c.slot_idx >= 0
            && b.actors[0].skill_slots[c.slot_idx as usize].ssid == id as u8
    })
}
fn act(b: &mut FlatBattleState, id: FrontSkill) {
    let c = cmd(b, id).unwrap_or_else(|| panic!("missing {}", id.data().id));
    assert_eq!(
        execute_candidate_rs(b, 0, &c, REGIME_DEFAULT),
        1,
        "{}",
        id.data().id
    );
}
fn durable(id: i32, side: u8, x: i32, y: i32) -> Value {
    let mut a = unit(id, side, x, y);
    a["hp"] = json!(850);
    a["hpMax"] = json!(850);
    a["mdef"] = json!(-30);
    a
}

#[test]
fn rush_needs_a_clear_lane_and_stale_destination_never_pays_or_teleports() {
    let a = specialist(&[MammothWildCharge], fh::MAMMOTH);
    let mut b = board(vec![a, durable(2, 1, 4, 7)], vec![]);
    let c = cmd(&b, MammothWildCharge).unwrap();
    let old = b.actors[0].tile;
    b.actors[0].effects |= EFF_ROOTED;
    assert!(cmd(&b, MammothWildCharge).is_none());
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_DEFAULT), 0);
    assert_eq!(
        (old, b.actors[0].ap, b.actors[0].fat),
        (b.actors[0].tile, 9, 0)
    );
    b.actors[0].effects &= !EFF_ROOTED;
    std::sync::Arc::make_mut(&mut b.map).static_blocked[4 * 18 + 5] = 1;
    assert!(cmd(&b, MammothWildCharge).is_none());
    std::sync::Arc::make_mut(&mut b.map).static_blocked[4 * 18 + 5] = 0;
    b.expected_afterstate_mode = true;
    act(&mut b, MammothWildCharge);
    assert_eq!(
        (b.actors[0].tile, b.actors[0].ap, b.actors[0].fat),
        (4 * 18 + 6, 4, 24)
    );
    assert_eq!(b.actors[1].tile, 4 * 18 + 10);
    assert_eq!(b.occ_actor[old as usize], -1);
}

#[test]
fn sweep_pays_one_mount_cost_and_ignores_allies_even_with_shielded_targets() {
    let mut a = mounted();
    a["skSlots"] = json!([quote(MountMammothSweep)]);
    a["mt"]["mmG"] = json!(1);
    let mut b = board(
        vec![
            a,
            durable(2, 1, 4, 5),
            durable(3, 1, 5, 4),
            unit(4, 0, 3, 4),
        ],
        vec![],
    );
    for i in 1..=3 {
        b.actors[i].flags |= FL_HAS_SHIELD;
        b.actors[i].sh_cond = 40;
    }
    b.expected_afterstate_mode = true;
    let c = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == FRONTIER_KIND && c.target_uid == 1)
        .unwrap();
    let start = b.skill_exec_seq;
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_DEFAULT), 1);
    assert_eq!(
        (b.actors[0].ap, b.actors[0].mount.fat, b.actors[0].fat),
        (5, 18, 0)
    );
    assert_eq!(b.skill_exec_seq, start + 1);
    assert_eq!(b.actors[3].sh_cond, 40);
    for k in 1..=2 {
        assert!(b.actors[k].hp < 850 && b.actors[k].sh_cond <= 10);
    }
    assert!(cmd(&b, MountMammothSweep).is_none());
    b.actors[0].front_round();
    assert!(cmd(&b, MountMammothSweep).is_none());
    b.actors[0].front_round();
    b.actors[0].mount.fat = b.actors[0].mount.fat_max - 17;
    assert!(cmd(&b, MountMammothSweep).is_none());
}

#[test]
fn mud_and_stat_changes_round_trip_and_branches_do_not_share_fields() {
    let mut b = board(
        vec![
            specialist(&[BogUnholdMireSlam], fh::BOG),
            durable(2, 1, 4, 5),
        ],
        vec![],
    );
    let mut child = b.fast_clone(63);
    let prior = b.actors[1].mdef;
    child.expected_afterstate_mode = true;
    act(&mut child, BogUnholdMireSlam);
    assert_eq!(child.actors[1].mdef, prior - 10);
    assert!(b.field.mud.is_empty());
    assert_eq!(b.actors[1].mdef, prior);
    for _ in 0..3 {
        child.refresh_dynamic_auras();
    }
    assert_eq!(child.actors[1].mdef, prior - 10);
    child.round += 2;
    child.refresh_dynamic_auras();
    assert_eq!(child.actors[1].mdef, prior);
    b.actors[1].front_buff(fh::WARCRY, 2);
    assert!((b.actors[1].fat_effect_mult() - 0.8).abs() < 0.001);
    let ini = b.actors[1].r1_init_base;
    b.actors[1].front_round();
    assert_eq!(b.actors[1].r1_init_base, ini + 35);
    b.actors[1].front_round();
    assert_eq!(b.actors[1].r1_init_base, ini);
}

#[test]
fn garrison_restores_two_sealed_guards_only_after_phase_change() {
    let mut a = specialist(&[ConquerorAwakenGuard, ConquerorImperialEdict], fh::EMPEROR);
    a["fh"]["phase"] = json!(1);
    a["fh"]["wakes"] = json!(2);
    let mut b = skirmish(
        vec![a, unit(2, 1, 4, 5)],
        vec![json!([5, 4, 8]), json!([4, 3, 8])],
    );
    let mut limit = b.fast_clone(53);
    assert!(cmd(&b, ConquerorAwakenGuard).is_none());
    for state in [&mut b, &mut limit] {
        state.actors[0].hp = 72;
        crate::combat::frontier::check_emperor(state, 0);
        assert_eq!(
            (
                state.actors[0].front.phase,
                state.actors[0].ap_max,
                state.actors[0].ap
            ),
            (2, 12, 9)
        );
        assert!(state.actors[1].hp < 120);
        let hp = state.actors[1].hp;
        crate::combat::frontier::check_emperor(state, 0);
        assert_eq!(hp, state.actors[1].hp);
        assert!(cmd(state, ConquerorImperialEdict).is_none());
    }
    act(&mut b, ConquerorAwakenGuard);
    assert_eq!(b.n_actors, 4);
    for t in &b.actors[2..4] {
        assert!(t.alive_on_map() && t.front.no_raise && t.is_undead());
        assert_eq!(
            (t.ap, t.ap_max, t.hp, t.head_arm, t.body_arm),
            (0, 9, 90, 180, 250)
        );
        assert_eq!(b.occ_actor[t.tile as usize], t.uid as i16);
    }
    assert!(b.field.guards.is_empty());
    assert_eq!(b.actors[0].front.wakes_left, 1);
    limit.field.seat_limit = true;
    limit.actors[0].body_arm_max = 60;
    limit.actors[0].head_arm_max = 24;
    act(&mut limit, ConquerorAwakenGuard);
    assert_eq!(limit.n_actors, 2);
    assert_eq!(limit.field.guards.len(), 2);
    assert_eq!(
        (
            limit.actors[0].hp,
            limit.actors[0].head_arm,
            limit.actors[0].body_arm
        ),
        (102, 24, 40)
    );
}

#[test]
fn mounted_emperor_waits_until_mount_falls_even_below_sixty_percent() {
    let mut a = mounted();
    a["fh"] = json!({"races":["conqueror_imperium"],"phase":1,"wasMounted":1});
    let mut b = board(vec![a, unit(2, 1, 4, 5)], vec![]);
    b.actors[0].hp = 30;
    crate::combat::frontier::check_emperor(&mut b, 0);
    assert_eq!(b.actors[0].front.phase, 1);
    b.actors[0].hp = 110;
    b.actors[0].mount.dur = 0;
    crate::combat::frontier::check_emperor(&mut b, 0);
    assert_eq!(b.actors[0].front.phase, 2);
}

#[test]
fn shared_cast_consumes_one_cost_and_round_lock_for_every_target() {
    let a = specialist(&[KhanWarcry], fh::KHAN | fh::BARBARIAN);
    let mut ally = unit(2, 0, 4, 5);
    ally["fh"] = json!({"tags":fh::BARBARIAN|fh::NORD_CHOSEN});
    let mut b = board(vec![a, ally, unit(3, 0, 3, 4), unit(4, 1, 4, 6)], vec![]);
    let orig = b.actors[0].r1_init_base;
    let uid = b.actors[0].find_skill_slot_idx(KhanWarcry as u8).unwrap();
    act(&mut b, KhanWarcry);
    assert_eq!(
        (
            b.actors[0].ap,
            b.actors[0].fat,
            b.actors[0].front.locked[uid]
        ),
        (6, 20, 3)
    );
    for t in &b.actors[0..2] {
        assert!(t.front.active(fh::WARCRY) && t.front.active(fh::PRIORITY));
    }
    assert!(!b.actors[2].front.active(fh::WARCRY));
    assert_eq!(b.actors[0].r1_init_base, orig);
    b.actors[0].front_round();
    assert_eq!(b.actors[0].r1_init_base, orig + 2035);
    b.actors[0].front_round();
    assert_eq!(b.actors[0].r1_init_base, orig);
    assert!(cmd(&b, KhanWarcry).is_none());
    b.actors[0].front_round();
    assert!(cmd(&b, KhanWarcry).is_some());
}

#[test]
fn summoned_troops_and_native_reavers_cannot_skip_prerequisites() {
    let mut a = mounted();
    a["mt"]["fam"] = json!("boar");
    a["mt"]["id"] = json!("war_boar");
    a["skSlots"] = json!([quote(OrcReaverHookSlash)]);
    a["fh"] = json!({"tags":fh::REAVER,"steps":1});
    let mut b = board(vec![a, durable(2, 1, 4, 6)], vec![]);
    assert!(cmd(&b, OrcReaverHookSlash).is_none());
    b.actors[0].front.reaver_steps = 2;
    let c = cmd(&b, OrcReaverHookSlash).unwrap();
    b.actors[0].mount.riding = false;
    assert_eq!(execute_candidate_rs(&mut b, 0, &c, REGIME_DEFAULT), 0);
    assert_eq!(b.actors[0].ap, 9);
    let a = specialist(&[OrcFlayerRend], fh::FLAYER);
    let mut b = board(vec![a, durable(2, 1, 4, 5)], vec![]);
    assert!(cmd(&b, OrcFlayerRend).is_none());
    b.actors[0].front.roles |= fh::DUAL_CLEAVER;
    b.expected_afterstate_mode = true;
    let seq = b.skill_exec_seq;
    act(&mut b, OrcFlayerRend);
    assert_eq!(
        (b.actors[0].ap, b.actors[0].fat, b.skill_exec_seq),
        (4, 20, seq + 1)
    );
    assert!(b.actors[1].hp < 820);
}

#[test]
fn totem_mushroom_and_mirror_keep_team_and_field_independent() {
    let mut shaman = unit(2, 1, 5, 5);
    shaman["fh"] = json!({"tags":fh::SHAMAN|fh::ORC,"green":1});
    let a = specialist(&[Sabotage], fh::CARRIES_AXE);
    let mut b = skirmish(vec![a, shaman], vec![json!([4, 5, 0, 0, 1, 1, 10])]);
    assert_eq!(b.actors[1].brav, 76);
    b.actors[0].flags |= FL_IS_2H;
    let mut other = b.enemy_reply_state(1);
    assert_eq!(other.field.goals[0].team, 0);
    other.refresh_dynamic_auras();
    assert_eq!(other.actors[1].brav, 76);
    act(&mut b, Sabotage);
    assert_eq!(
        (b.actors[0].ap, b.actors[0].fat, b.actors[1].brav),
        (5, 15, 70)
    );
    assert!(b.actors[1].is_stunned());
    assert!(b.field.goals.is_empty());
    assert_eq!(other.field.goals[0].hp, 10);
    let mut b = skirmish(
        vec![specialist(&[], fh::SCAR), unit(2, 1, 7, 7)],
        vec![json!([4, 5, 0, 0, 2, 0, 1])],
    );
    b.actors[0].ap = 1;
    crate::combat::frontier::drink(&mut b, 0);
    assert_eq!(b.field.goals.len(), 1);
    b.actors[0].ap = 9;
    crate::combat::frontier::drink(&mut b, 0);
    assert_eq!((b.actors[0].ap, b.actors[0].mdef), (7, -5));
    assert!(b.field.goals.is_empty());
}

#[test]
fn pain_ire_recovery_and_rock_regeneration_are_per_round() {
    let mut caster = unit(2, 0, 4, 7);
    caster["fh"] = json!({"races":["orc_blood_totem"]});
    let mut b = board(
        vec![
            specialist(&[], fh::SCAR | fh::IRONSCAR),
            caster,
            durable(3, 1, 4, 5),
        ],
        vec![],
    );
    b.actors[0].fat = 40;
    apply_direct_hp_damage(&mut b, 2, 0, 25);
    apply_direct_hp_damage(&mut b, 2, 0, 12);
    assert_eq!(
        (
            b.actors[0].front.ire,
            b.actors[0].front.pain_uses,
            b.actors[0].fat
        ),
        (1, 1, 34)
    );
    b.round += 1;
    b.actors[0].front_round();
    apply_direct_hp_damage(&mut b, 2, 0, 25);
    assert_eq!(
        (
            b.actors[0].front.ire,
            b.actors[0].front.pain_uses,
            b.actors[0].fat
        ),
        (2, 2, 28)
    );
    let mut r = specialist(&[], fh::ROCK);
    r["el"] = json!({"key":"wild_rock_unhold","raw":[0,0,0,0,0,0,0,0],"cap":50});
    let mut b = board(vec![r, unit(2, 1, 4, 5)], vec![]);
    let a = &mut b.actors[0];
    a.hp = 60;
    a.body_arm_max = 80;
    a.head_arm_max = 30;
    for _ in 0..2 {
        crate::combat::frontier::start(&mut b, 0);
    }
    assert_eq!(
        (b.actors[0].hp, b.actors[0].head_arm, b.actors[0].body_arm),
        (66, 15, 15)
    );
    b.actors[0].elem.layers[ACID - 2] = 1;
    b.round += 1;
    crate::combat::frontier::start(&mut b, 0);
    assert_eq!(
        (b.actors[0].hp, b.actors[0].head_arm, b.actors[0].body_arm),
        (69, 22, 22)
    );
}

#[test]
fn passive_objectives_never_take_a_turn_or_gain_repairable_armor() {
    let mut passive = unit(2, 1, 5, 5);
    for key in ["ap", "apMax", "fatMax", "hArmMax", "bArmMax", "brav"] {
        passive[key] = json!(0);
    }
    passive["fh"] = json!({"key":"phylactery"});
    let mut b = board(vec![unit(1, 0, 3, 3), passive], vec![]);
    assert_eq!((b.actors[1].body_arm_max, b.actors[1].head_arm_max), (0, 0));
    assert_eq!(b.actors[1].dynamic_ap_max(), 0);
    assert_eq!(b.actor_effective_bravery(1), 0.);
    assert!(b.actors[1].alive_on_map());
    assert!(!on_actor_turn_start(&mut b, 1));
    start_new_round(&mut b);
    assert_eq!(b.actors[1].is_turn_done, 1);
    assert_eq!(b.actors[1].ap, 0);
}

#[test]
fn charge_fatigue_distinguishes_a_light_tier_four_gryphon_and_retained_saddle_weight() {
    let mut rider = mounted();
    rider["mt"] = json!({"on":1,"id":"royal_gryphon","fam":"gryphon","tier":4,
        "lt":1,"dur":155,"durM":155,"fatM":90,"fat":0,"sdCharge":3,"sad":0,"swA":4});
    let mut b = board(vec![rider, unit(2, 1, 4, 7)], vec![]);
    b.actors[0].flight.flags |= FL_FLIGHT_CAN_FLY;
    assert_eq!(charge_price(&b, 0, false).unwrap().2, 32);
    b.actors[0].flight.flags |= FL_FLIGHT_AIRBORNE;
    assert_eq!(charge_price(&b, 0, false).unwrap().2, 23);
    b.actors[0].flight.flags |= FL_FLIGHT_HEAVY_BARDING | FL_FLIGHT_WING_INJ;
    assert_eq!(charge_range(&b.actors[0]), 2);
    b.actors[0].mount.saddle_charge = Some(-3);
    assert_eq!(charge_price(&b, 0, false).unwrap().2, 20);
    b.actors[0].mount.saddle = 15;
    assert_eq!(charge_price(&b, 0, false).unwrap().2, 17);
}

#[test]
fn song_requires_a_useful_audience_but_low_priority_alternatives_remain_searchable() {
    let bard = specialist(&[FrontSkill::SkaldSong], fh::SKALD | fh::BARBARIAN);
    let mut ally = unit(2, 0, 4, 5);
    ally["fh"] = json!({"tags":fh::BARBARIAN});
    let mut b = skirmish(vec![bard, ally, durable(3, 1, 4, 7)], vec![]);
    let with_ally = cmd(&b, FrontSkill::SkaldSong).unwrap().prio_q;
    assert!(with_ally >= 73);
    b.actors[1].stun_turns = 1;
    let alone = cmd(&b, FrontSkill::SkaldSong).unwrap().prio_q;
    assert!(alone < 73 && alone < with_ally);
    b.actors[1].stun_turns = 0;
    b.actors[1].is_turn_done = 1;
    assert_eq!(cmd(&b, FrontSkill::SkaldSong).unwrap().prio_q, alone);
    b.actors[1].fat = 26;
    assert!(cmd(&b, FrontSkill::SkaldSong).unwrap().prio_q >= 73);
    b.actors[1].front_buff(fh::SONG, 1);
    assert_eq!(cmd(&b, FrontSkill::SkaldSong).unwrap().prio_q, alone);
}

#[test]
fn adjacent_northerner_spends_residual_ap_on_initiative_once_and_respects_reserves() {
    let mut a = specialist(&[FrontSkill::SkaldSong], fh::SKALD | fh::BARBARIAN);
    a["side"] = json!(1);
    a["ap"] = json!(1);
    a["skSlots"].as_array_mut().unwrap().extend([
        json!(["actives.chop", 4, 12, 1, 1, 0, 1, 100, 0, 30, 3]),
        json!(["actives.adrenaline", 1, 18, 0, 0, 0, 8, 100, 0, 0, 1]),
    ]);
    let mut b = skirmish(vec![a, durable(2, 0, 4, 5)], vec![]);
    let mut tired = b.fast_clone(63);
    tired.actors[0].fat = tired.actors[0].fat_max - 15;
    assert!(crate::policy::frontier_skills::finish(&mut tired, 0).is_none());
    assert_eq!(step_actor_regime(&mut b, 0, REGIME_DEFAULT), 1);
    assert_eq!(b.actors[0].ap, 0);
    assert!(b.actors[0].effects & EFF_ADRENALINE != 0);
    b.actors[0].ap = 1;
    assert!(crate::policy::frontier_skills::finish(&mut b, 0).is_none());
}

#[test]
fn approach_unlocks_reaver_and_pays_the_discount_only_once() {
    let mut rider = mounted();
    rider["mt"]["fam"] = json!("boar");
    rider["mt"]["id"] = json!("war_boar");
    rider["hasVA"] = json!(true);
    rider["skSlots"] = json!([[
        "actives.orc_reaver_hook_slash",
        4,
        16,
        1,
        2,
        0,
        1,
        115,
        0,
        0,
        131
    ]]);
    rider["fh"] = json!({"tags":fh::REAVER,"steps":0});
    let mut b = board(vec![rider, durable(2, 1, 4, 9)], vec![]);
    b.expected_afterstate_mode = true;
    assert!(cmd(&b, OrcReaverHookSlash).is_none());
    let mut tired = b.clone();
    tired.actors[0].fat = tired.actors[0].fat_max - 14;
    assert_eq!(frontier_skills::position::step(&mut tired, 0), None);
    assert_eq!(frontier_skills::position::step(&mut b, 0), Some(1));
    assert_eq!(
        (
            b.actors[0].ap,
            b.actors[0].front.reaver_steps,
            b.actors[0].va_tiles
        ),
        (3, 3, 3)
    );
    assert_eq!(b.actors[0].blow_cost(0), (3, 15));
    let fat = b.actors[0].fat;
    act(&mut b, OrcReaverHookSlash);
    assert_eq!((b.actors[0].ap, b.actors[0].fat - fat), (0, 15));
}

#[test]
fn wyvern_approach_leaves_the_cost_of_a_real_dive_and_checks_the_landing_again() {
    let mut beast = unit(1, 0, 4, 4);
    beast["fl"] = json!({"solo":1,"air":1,"sz":7,"hov":7,"tko":-1,"ffat":0,"ffmax":145,"tkoFat":14,"dvm":1.2,"frec":24,"bw":7});
    beast["skSlots"] = json!([
        ["actives.pale_wyvern_bite", 4, 10, 1, 1, 0, 9, 100, 0, 32, 3],
        ["actives.pale_beast_charge", 7, 20, 2, 5, 0, 9, 100, 0, 0, 5]
    ]);
    let mut b = board(vec![beast, durable(2, 1, 4, 10)], vec![]);
    b.expected_afterstate_mode = true;
    assert!(best_charge(&b, 0, 1, false).is_none());
    let mut branch = b.clone();
    assert_eq!(step_flyer(&mut b, 0), Some(1));
    let step = generate_enemy_min_cands_rs(&branch, 0, 12).into_iter()
        .find(|c| c.kind == MOVE_ENGAGE_KIND && c.dest_tile == b.actors[0].tile).unwrap();
    assert_eq!(execute_candidate_rs(&mut branch, 0, &step, REGIME_DEFAULT), 1);
    assert_eq!((branch.actors[0].ap, branch.actors[0].fat), (7, 3));
    assert_eq!((b.actors[0].ap, b.actors[0].fat), (7, 3));
    let action = generate_candidates_unpruned_rs(&b, 0)
        .into_iter()
        .find(|c| c.kind == RiderAction::Beast as u8)
        .unwrap();
    let mut blocked = b.clone();
    blocked.actors[0].mount.cooldown = 1;
    assert_eq!(
        execute_candidate_rs(&mut blocked, 0, &action, REGIME_DEFAULT),
        0
    );
    assert_eq!(blocked.actors[0].ap, 7);
    assert_eq!(step_flyer(&mut b, 0), Some(1));
    assert_eq!(
        (b.actors[0].ap, b.actors[0].fat, b.actors[0].is_airborne()),
        (0, 23, false)
    );
}

#[test]
fn shaman_seeks_a_screen_but_keeps_a_cast_and_does_not_leave_contact() {
    let caster = specialist(&[OrcShamanTotemGaze], fh::SHAMAN);
    let mut b = board(vec![caster.clone(), durable(2, 1, 4, 13)], vec![]);
    let near = b.map.tile_dist(b.actors[0].tile, b.actors[1].tile);
    assert_eq!(frontier_skills::position::step(&mut b, 0), Some(1));
    assert!(b.actors[0].ap >= 5 && b.map.tile_dist(b.actors[0].tile, b.actors[1].tile) < near);
    let mut pinned = board(vec![caster, durable(2, 1, 4, 5)], vec![]);
    assert_eq!(frontier_skills::position::step(&mut pinned, 0), None);
}

fn landing_risk(b: &FlatBattleState, t: i16) -> f32 {
    let r = crate::policy::frontier_skills::exposure::LandingRisk::new(b, 1, &[0]);
    r.penalty(b, 1, t, 18.0)
}

#[test]
fn projected_mammoth_lane_removes_the_mover_but_preserves_walls_cooldowns_and_the_original_board() {
    let mut b = board(
        vec![
            specialist(&[MammothWildCharge], fh::MAMMOTH),
            unit(2, 1, 4, 5),
        ],
        vec![],
    );
    let dest = b.actors[0].tile + 3;
    let initial = b.rng.state;
    let positions = b.occ_actor;
    assert!(landing_risk(&b, dest) > 0.0);
    assert_eq!(b.rng.state, initial);
    assert_eq!(b.occ_actor, positions);
    let wall = dest as usize - 1;
    std::sync::Arc::make_mut(&mut b.map).static_blocked[wall] = 1;
    assert_eq!(landing_risk(&b, dest), 0.0);
    std::sync::Arc::make_mut(&mut b.map).static_blocked[wall] = 0;
    b.actors[0].front.locked[0] = 1;
    assert_eq!(landing_risk(&b, dest), 0.0);
    b.actors[0].front.locked[0] = 0;
    b.actors[0].ap = 4;
    assert_eq!(landing_risk(&b, dest), 0.0);
}

#[test]
fn movement_exposure_counts_a_shared_arc_once_per_attacker_and_respects_necro_immunity() {
    let beast = specialist(&[MammothStomp], fh::MAMMOTH);
    let mut b = board(vec![beast, unit(2, 1, 4, 7), unit(3, 1, 5, 4)], vec![]);
    let dest = b.actors[0].tile + 1;
    let grouped = landing_risk(&b, dest);
    b.actors[2].side = 0;
    let alone = landing_risk(&b, dest);
    assert!(alone > 0.0 && grouped > alone);
    b.actors[0].is_turn_done = 1;
    assert_eq!(landing_risk(&b, dest), 0.0);

    let mut victim = unit(2, 1, 4, 8);
    victim["el"] = json!({"raw":[0,0,0,0,0,0,0,0]});
    victim["hp"] = json!(10);
    let mut spells = board(
        vec![
            specialist(&[OrcShamanSkullCrack, OrcScarBoneShard], fh::SCAR),
            victim,
        ],
        vec![],
    );
    let tile = spells.actors[1].tile;
    let both = landing_risk(&spells, tile);
    spells.actors[0].front.locked[0] = 1;
    let shard = landing_risk(&spells, tile);
    spells.actors[0].front.locked = [0; MAX_SKILL_SLOTS];
    spells.actors[0].front.locked[1] = 1;
    let crack = landing_risk(&spells, tile);
    assert_eq!(both, shard.max(crack));
    assert!(both >= 36.0);
    spells.actors[1].elem.immune |= 1 << NECRO;
    assert_eq!(landing_risk(&spells, tile), 0.0);
}

#[test]
fn airborne_immune_and_exempt_units_do_not_avoid_safe_ground_effects() {
    let mut b = board(vec![unit(1, 0, 4, 4), unit(2, 1, 4, 8)], vec![]);
    let t = b.actors[1].tile - 1;
    b.miasma.push((t, 2, -1));
    assert_eq!(landing_risk(&b, t), 18.0);
    b.miasma[0].2 = i16::from(b.actors[1].faction);
    assert_eq!(landing_risk(&b, t), 0.0);
    b.miasma[0].2 = -1;
    b.actors[1].perks2 |= PERK2_IMM_POISON;
    assert_eq!(landing_risk(&b, t), 0.0);
    b.field.mud.push((t, b.round + 1));
    assert!(landing_risk(&b, t) > 0.0);
    b.round += 1;
    assert_eq!(landing_risk(&b, t), 0.0);
    let mut flyer = unit(2, 1, 4, 8);
    flyer["fl"] = json!({"solo":1,"air":1,"tko":-1,"ffmax":105,"sz":6});
    let mut air = board(vec![unit(1, 0, 4, 4), flyer], vec![]);
    air.miasma.push((t, 2, -1));
    air.fire_tile_turns[t as usize] = 2;
    air.field.mud.push((t, 3));
    assert_eq!(landing_risk(&air, t), 0.0);
}
