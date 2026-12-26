//! Crusaders and riders of the enemy.

use super::*;
use crate::hex::zoc_count_at;
use crate::policy::{cavalry_weight, step_by_script, strike_by_worth, wall_is_pointless};

/// Flag of a skill the live game would let him use now.
const USABLE: i64 = 8;

/// A knight on a plain horse: charges up to four tiles, wheels two, rams for 0/0/6/12/18.
fn knight(id: i64, x: i64, y: i64) -> Value {
    let mut u = unit(id, 1, x, y);
    u["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH]]);
    u["mt"] = json!({"on":1,"fam":"horse","tier":2,"dur":80,"durM":80,"pk":9,"pT":50,"pL":10,"fat":0,"fatM":90,"fatR":12,
      "sh":0.3,"rch":1,"jolt":-10,"wR":2,"ram":[0,0,6,12,18],"ramX":4,"swA":4,"cR":4,"cT":1,"cTr":3,"cP":1,"cAp":5,"cMf":29,"cCd":3,"cd":0,"st":[x,y]});
    u
}

fn footman(id: i64, x: i64, y: i64) -> Value {
    let mut u = unit(id, 0, x, y);
    u["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH]]);
    u
}

fn at(b: &FlatBattleState, uid: usize) -> (i16, i16) {
    let t = b.actors[uid].tile as usize;
    (b.map.pos_x[t].into(), b.map.pos_y[t].into())
}

/// Plays scripted steps until the script hands over (`None`), waits (2) or ends the turn (0).
fn play(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    for _ in 0..10 {
        let r = step_by_script(b, uid);
        if r != Some(1) {
            return r;
        }
    }
    Some(1)
}

fn turn(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    on_actor_turn_start(b, uid);
    play(b, uid)
}

fn gap(b: &FlatBattleState, x: usize, y: usize) -> i32 {
    b.map.tile_dist(b.actors[x].tile, b.actors[y].tile)
}

#[test]
fn a_rider_lets_the_enemy_come_first() {
    let far = || scene(vec![footman(1, 6, 13), knight(2, 6, 2)]);
    assert_eq!(turn(&mut far(), 1), Some(2), "the footman has yet to walk");
    let mut b = far();
    b.actors[0].is_turn_done = 1;
    assert_ne!(turn(&mut b, 1), Some(2), "nobody left to wait for");
    let mut b = far();
    b.actors[1].wait_spent = 1;
    assert_ne!(turn(&mut b, 1), Some(2), "he has waited already");
    let mut b = scene(vec![footman(1, 6, 7), knight(2, 6, 2)]);
    assert_eq!(turn(&mut b, 1), Some(0));
    assert!(b.actors[1].mount.charged, "a footman who can walk up to him is charged at once");
}

#[test]
fn a_rider_stages_for_the_next_charge() {
    let mut b = scene(vec![footman(1, 6, 10), knight(2, 6, 2)]);
    b.actors[0].is_turn_done = 1;
    assert_eq!(turn(&mut b, 1), Some(0), "he holds instead of trotting into contact");
    assert!(!b.actors[1].mount.charged);
    assert!((3..=5).contains(&gap(&b, 0, 1)), "a full run away: {}", gap(&b, 0, 1));
    assert_eq!(b.actors[1].mount.stage_round, 2);
}

#[test]
fn staging_for_nothing_wears_off() {
    let mut m = MountState::default();
    for round in 3..6 {
        m.note_idle(round);
        m.note_idle(round);
    }
    assert_eq!(m.idle_rounds(5), 2);
    assert_eq!(m.idle_rounds(6), 2);
    assert_eq!(m.idle_rounds(7), 0, "a round in between starts afresh");
    m.note_idle(9);
    assert_eq!(m.idle_rounds(10), 0);
}

#[test]
fn a_rider_charges_past_the_spears() {
    let mut spear = footman(1, 6, 6);
    spear["skSlots"] = json!([["actives.thrust", 4, 10, 1, 1, 0, SLASH], ["actives.spearwall", 4, 25, 0, 0, 0, 0]]);
    spear["effects"] = json!(["effects.spearwall"]);
    let mut b = scene(vec![spear, knight(2, 6, 2), footman(3, 9, 5)]);
    b.actors[0].flags2 |= FL2_HAS_SPEAR_WEP;
    b.actors[0].effects |= EFF_SPEARWALL;
    on_actor_turn_start(&mut b, 1);
    let hp = b.actors[0].hp;
    play(&mut b, 1);
    assert!(b.actors[1].mount.charged);
    assert_eq!(b.actors[0].hp, hp, "not the spearman");
    assert!(b.actors[2].hp < 140);
}

#[test]
fn a_rider_in_a_crowd_strikes_and_wheels_out() {
    let mut k = knight(2, 6, 2);
    k["mt"]["cd"] = json!(1);
    let mut b = scene(vec![footman(1, 6, 3), k.clone(), footman(3, 5, 1), footman(4, 7, 1)]);
    assert_eq!(turn(&mut b, 1), Some(0));
    assert!(b.actors[1].mount.wheeled);
    assert!(b.actors[1].used_skill != 0 && b.actors[1].ap <= 1, "a blow came first");
    assert_eq!(zoc_count_at(&b, b.actors[1].tile, 1), 0);
    let mut b = scene(vec![footman(1, 6, 3), k]);
    turn(&mut b, 1);
    assert!(!b.actors[1].mount.wheeled, "two blows at a lone footman beat a blow and a wheel");
}

#[test]
fn a_rider_without_points_for_a_blow_stays_out_of_contact() {
    let mut k = knight(2, 6, 2);
    k["mt"]["cd"] = json!(2);
    let mut b = scene(vec![footman(1, 6, 6), k.clone()]);
    assert_eq!(turn(&mut b, 1), Some(0), "three steps would leave three points");
    assert_eq!(gap(&b, 0, 1), 4);
    let mut b = scene(vec![footman(1, 6, 5), k]);
    turn(&mut b, 1);
    assert_eq!(gap(&b, 0, 1), 1);
    assert_eq!(b.actors[1].ap, 1, "two steps and a blow");
}

/// The knight of `knight` on another mount.
fn on_mount(mut rider: Value, family: &str, more: Value) -> Value {
    rider["mt"]["fam"] = json!(family);
    for (key, value) in more.as_object().unwrap() {
        rider["mt"][key.as_str()] = value.clone();
    }
    rider
}

#[test]
fn a_ghostly_rider_drains_the_ranks_on_his_way() {
    // The same target, once with two men in the lane and once behind an empty one.
    let mut k = knight(2, 6, 2);
    k["mt"]["rk"] = json!(2);
    k["brav"] = json!(100);
    let mut b = scene(vec![footman(1, 6, 6), k, footman(3, 6, 4), footman(4, 6, 5)]);
    on_actor_turn_start(&mut b, 1);
    assert_eq!(play(&mut b, 1), Some(0));
    assert!(b.actors[1].mount.charged);
    let drained = [2, 3].iter().filter(|&&o| b.actors[o].hp < 140).count();
    assert!(drained >= 1, "he rides through a man, not up to the first one");
}

#[test]
fn a_spider_rider_saves_the_web_for_a_dangerous_man() {
    let rider = || on_mount(knight(2, 6, 2), "spider", json!({"web":2,"webC":0,"ram":[],"pk":1}));
    let webbed = |b: &FlatBattleState, uid: usize| b.actors[uid].effects & EFF_WEB != 0;
    let mut b = scene(vec![footman(1, 6, 4), rider()]);
    turn(&mut b, 1);
    assert!(!webbed(&b, 0), "an ordinary footman is not worth it");
    let mut b = scene(vec![footman(1, 6, 4), rider(), footman(3, 7, 4)]);
    b.actors[2].flags |= FL_IS_2H;
    turn(&mut b, 1);
    assert!(webbed(&b, 2) && !webbed(&b, 0));
    let mut b = scene(vec![footman(1, 6, 4), rider(), footman(3, 7, 4)]);
    b.actors[2].flags |= FL_IS_2H;
    b.actors[2].base_reach = 9;
    turn(&mut b, 1);
    assert!(!webbed(&b, 2), "an unhold is too big for it");
}

/// Durability an undead mount loses to one sure blow at its rider's body.
fn wound(foe: Value, undead_rider: bool, undead_mount: bool) -> i32 {
    let mut rider = on_mount(knight(2, 6, 3), "horse", json!({"dur":500,"durM":500,"sh":50,"und":i64::from(undead_mount)}));
    (rider["hp"], rider["hpMax"], rider["isCrusUd"]) = (json!(900), json!(900), json!(undead_rider));
    let mut b = scene(vec![foe, rider]);
    b.actors[0].r1_msk_unbaked = 300.0;
    on_actor_turn_start(&mut b, 0);
    let prof = AttackProfile::primary_of(&b.actors[0]);
    (1..60).map(|seed| {
        let mut b = b.clone();
        b.rng = FastRng::new(seed);
        execute_attack_report_hit(&mut b, 0, 1, &prof);
        i32::from(500 - b.actors[1].mount.dur)
    }).sum()
}

#[test]
fn holy_weapons_hurt_an_undead_mount_whoever_rides_it() {
    let with = |key: &str| { let mut u = footman(1, 6, 4); if !key.is_empty() { u[key] = json!(true); } u };
    let gain = |key: &str, rider: bool, mount: bool| {
        f64::from(wound(with(key), rider, mount)) / f64::from(wound(with(""), rider, mount))
    };
    for key in ["crusBane", "consW"] {
        for rider in [false, true] {
            let more = gain(key, rider, true);
            assert!((1.18..1.32).contains(&more), "{key}, undead rider {rider}: {more}");
        }
        assert_eq!(gain(key, false, false), 1.0, "{key}: neither is undead");
    }
    let mut both = with("crusBane");
    both["consW"] = json!(true);
    assert_eq!(wound(both, true, true), wound(with("crusBane"), true, true), "the two do not add up");
}

#[test]
fn a_hyena_eats_when_its_rider_is_about_to_fall() {
    let rider = |dur: i64| on_mount(knight(2, 6, 2), "hyena", json!({"dur":dur,"ram":[],"pk":1}));
    let field = |dur: i64| {
        let mut b = scene(vec![footman(1, 6, 3), rider(dur)]);
        b.corpse_tile[b.actors[1].tile as usize] = CORPSE_PRESENT;
        turn(&mut b, 1);
        b.actors[1].mount.dur
    };
    assert_eq!(field(30), 30 + 40);
    assert_eq!(field(78), 78, "two points are not worth three action points");
}

#[test]
fn a_camel_rides_up_to_the_horses() {
    let horse = |id: i64, x: i64, y: i64| {
        let mut u = knight(id, x, y);
        u["side"] = json!(0);
        u
    };
    let camel = on_mount(knight(2, 6, 2), "camel", json!({"ram":[],"pk":1}));
    let mut b = scene(vec![horse(1, 6, 6), camel]);
    on_actor_turn_start(&mut b, 1);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert_eq!(gap(&b, 0, 1), 2, "close enough for the smell, two steps at most");
}

/// A crusader knight whose charge is still two rounds away. One stack of his wrath fades as his turn starts.
fn crusader(wrath: i64) -> Value {
    let mut k = knight(2, 6, 2);
    k["mt"]["cd"] = json!(2);
    k["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.pale_crusader_holy_smite", 4, 18, 1, 1, 0, USABLE]]);
    k["crWrath"] = json!(wrath);
    k
}

#[test]
fn a_mounted_crusader_swings_before_he_smites() {
    let mut b = scene(vec![footman(1, 6, 3), crusader(3)]);
    on_actor_turn_start(&mut b, 1);
    step_by_script(&mut b, 1);
    assert!(b.actors[1].holy_wrath >= 2, "both fit, so the swing that may add wrath goes first");
    step_by_script(&mut b, 1);
    assert!(b.actors[1].holy_wrath < 2, "then the smite");
    // With the kill in reach there is nothing to wait for.
    let mut b = scene(vec![footman(1, 6, 3), crusader(3)]);
    b.actors[0].hp = 55;
    on_actor_turn_start(&mut b, 1);
    step_by_script(&mut b, 1);
    assert!(b.actors[1].holy_wrath < 2, "two stacks spent, and one back for a hit");
}

#[test]
fn a_mounted_crusader_inspires_an_ally_about_to_fight() {
    let field = |ally_y: i64| {
        let mut k = knight(2, 6, 2);
        k["mt"]["cd"] = json!(2);
        k["skSlots"] = json!([["actives.slash", 4, 10, 1, 1, 0, SLASH], ["actives.pale_crusader_inspiration", 4, 20, 1, 2, 0, USABLE]]);
        let mut ally = footman(3, 7, 2);
        ally["side"] = json!(1);
        ally["fat"] = json!(70);
        let mut b = scene(vec![footman(1, 6, ally_y), k, ally]);
        turn(&mut b, 1);
        b.actors[2].crus_prayer_turns > 0
    };
    assert!(field(6));
    assert!(!field(15), "nobody he could reach with the extra points");
}

#[test]
fn a_rider_keeps_his_stamina_for_the_charge_instead_of_the_shield() {
    let field = |fat: i64| {
        let mut k = knight(2, 6, 2);
        k["mt"]["cd"] = json!(1);
        k["mt"]["pk"] = json!(1);
        k["ap"] = json!(4);
        k["fat"] = json!(fat);
        k["hasSh"] = json!(true);
        k["skSlots"] = json!([["actives.slash", 6, 10, 1, 1, 0, SLASH], ["actives.shieldwall", 4, 20, 0, 0, 0, USABLE]]);
        let mut b = scene(vec![footman(1, 6, 3), k]);
        // His turn is running already: four points are too few for a blow.
        assert!(play(&mut b, 1).is_some());
        b.actors[1].effects & EFF_SHIELDWALL != 0
    };
    assert!(field(0));
    assert!(!field(98), "the shieldwall would leave too little for the charge");
}

/// An enemy crusader on foot at (6, 6) with these rites.
fn on_foot(rites: Value) -> Value {
    let mut u = footman(2, 6, 6);
    u["side"] = json!(1);
    let mut slots = vec![json!(["actives.slash", 4, 10, 1, 1, 0, SLASH])];
    slots.extend(rites.as_array().unwrap().iter().cloned());
    u["skSlots"] = json!(slots);
    u
}

fn comrade(id: i64, x: i64, y: i64) -> Value {
    let mut u = footman(id, x, y);
    u["side"] = json!(1);
    u
}

/// The first scripted step of actor 1 on a fresh turn.
fn first_step(b: &mut FlatBattleState) -> Option<u8> {
    on_actor_turn_start(b, 1);
    step_by_script(b, 1)
}

#[test]
fn a_paladin_uses_mercy_on_the_ally_in_trouble() {
    let paladin = || on_foot(json!([["actives.pale_crusader_mercy", 4, 18, 1, 2, 0, USABLE]]));
    let field = || scene(vec![footman(1, 7, 6), paladin(), comrade(3, 5, 5), comrade(4, 6, 8)]);
    let mut b = field();
    assert_eq!(first_step(&mut b), None, "nobody needs it");
    let mut b = field();
    b.actors[2].bleed_stacks = 1;
    b.actors[3].bleed_stacks = 1;
    b.actors[3].daze_turns = 1;
    assert_eq!(first_step(&mut b), Some(1));
    assert!(b.actors[3].crus_light_shield_turns > 0 && b.actors[2].crus_light_shield_turns == 0, "two afflictions before one");
}

#[test]
fn a_paladin_burns_the_undead_with_his_last_points_only() {
    let mut zombie = footman(1, 6, 8);
    zombie["undead"] = json!(true);
    let field = |ap: i16| {
        let mut b = scene(vec![zombie.clone(), on_foot(json!([["actives.pale_crusader_mercy", 4, 18, 1, 2, 0, USABLE]]))]);
        b.actors[0].flags |= FL_UNDEAD;
        b.actors[1].ap = ap;
        step_by_script(&mut b, 1);
        b.actors[0].crus_baptism_burn_turns > 0
    };
    assert!(field(4));
    assert!(!field(9), "a whole turn is for the sword");
}

#[test]
fn a_witch_hunter_indicts_the_man_he_or_his_friends_can_follow_up_on() {
    let hunter = || on_foot(json!([["actives.pale_crusader_indictment", 0, 8, 1, 8, 0, USABLE]]));
    let mut b = scene(vec![footman(1, 6, 13), hunter()]);
    assert_eq!(first_step(&mut b), None, "alone and out of reach");
    let mut hard = footman(3, 9, 12);
    hard["mdef"] = json!(40);
    let mut b = scene(vec![footman(1, 6, 13), hunter(), hard, comrade(4, 6, 10)]);
    assert_eq!(first_step(&mut b), Some(1));
    assert!(b.actors[2].crus_indicted_turns > 0, "the one who is hard to hit");
    assert_eq!(b.actors[1].ap, 9, "costs no action points");
    let mut b = scene(vec![footman(1, 6, 13), hunter(), footman(3, 9, 12), comrade(4, 6, 10)]);
    b.actors[0].effects2 |= EFF2_PALE_CHIEF_KNOWN | EFF2_PALE_CHIEF;
    assert_eq!(first_step(&mut b), Some(1));
    assert!(b.actors[0].crus_indicted_turns > 0, "the mentor before anyone else");
}

#[test]
fn a_priest_sanctifies_enemies_and_leaves_lone_corpses() {
    let priest = || on_foot(json!([["actives.pale_crusader_sanctify", 5, 22, 2, 6, 0, USABLE]]));
    let mut b = scene(vec![footman(1, 6, 15), priest()]);
    let grave = b.map.neighbors[b.map.neighbors[b.actors[1].tile as usize][0] as usize][0];
    b.corpse_tile[grave as usize] = CORPSE_PRESENT;
    on_actor_turn_start(&mut b, 1);
    while step_by_script(&mut b, 1) == Some(1) {}
    assert_ne!(b.corpse_tile[grave as usize] & CORPSE_PRESENT, 0);
    assert_eq!(b.actors[1].crus_sanctify_cd, 0);
    let mut b = scene(vec![footman(1, 6, 11), priest(), footman(3, 8, 10)]);
    b.actors[2].hp = 50;
    assert_eq!(first_step(&mut b), Some(1));
    assert!(b.actors[2].hp < 50 && b.actors[0].hp == 140, "the wounded man first");
}

#[test]
fn a_priest_keeps_five_tiles_behind() {
    let priest = || on_foot(json!([["actives.pale_crusader_blessing", 4, 18, 1, 5, 0, USABLE]]));
    let ends = |y: i64| {
        let mut b = scene(vec![footman(1, 6, y), priest()]);
        (turn(&mut b, 1), gap(&b, 0, 1))
    };
    assert_eq!(ends(9), (Some(0), 5), "too near: back");
    assert_eq!(ends(10), (Some(0), 5), "within four and six tiles he takes the better place all the same");
    assert_eq!(ends(11), (Some(0), 5));
    assert_eq!(ends(14), (Some(0), 5), "too far: closer");
    assert_eq!(ends(7).0, None, "reached: he fights");
}

#[test]
fn a_priest_blesses_whom_it_helps_and_heals_the_worst_off() {
    let priest = |rite: Value| on_foot(json!([rite]));
    let blessing = json!(["actives.pale_crusader_blessing", 4, 18, 1, 5, 0, USABLE]);
    let blessed = |round: u16, foe_y: i64| {
        let mut b = scene(vec![footman(1, 6, foe_y), priest(blessing.clone()), comrade(3, 5, 6), comrade(4, 6, 9)]);
        b.round = round;
        first_step(&mut b);
        [b.actors[2].crus_blessed_turns > 0, b.actors[3].crus_blessed_turns > 0]
    };
    assert_eq!(blessed(1, 14), [false, false], "nobody fights yet");
    assert_eq!(blessed(2, 10), [false, true], "the man in contact");
    let redemption = json!(["actives.pale_crusader_redemption", 5, 25, 1, 5, 0, USABLE]);
    let mut b = scene(vec![footman(1, 6, 14), priest(redemption), comrade(3, 5, 6), comrade(4, 6, 9)]);
    b.actors[2].hp = 80;
    b.actors[3].hp = 30;
    assert_eq!(first_step(&mut b), Some(1));
    assert!(b.actors[3].hp > 30 && b.actors[2].hp == 80);
}

#[test]
fn a_battle_monk_cleanses_fear_as_well() {
    let monk = on_foot(json!([["actives.pale_crusader_cleanse_ally", 4, 14, 1, 1, 0, USABLE]]));
    let mut b = scene(vec![footman(1, 6, 13), monk, comrade(3, 6, 7), comrade(4, 6, 5)]);
    b.actors[3].talents.daunted = 2;
    assert_eq!(first_step(&mut b), Some(1));
    assert_eq!(b.actors[3].talents.daunted, 0);
    assert!(b.actors[3].crus_zeal_turns > 0);
}

#[test]
fn an_exemplar_inspires_the_tired() {
    let inspired = |fat: i64| {
        let exemplar = on_foot(json!([["actives.pale_crusader_inspiration", 4, 20, 1, 2, 0, USABLE]]));
        let mut ally = comrade(3, 6, 7);
        ally["fat"] = json!(fat);
        let mut b = scene(vec![footman(1, 6, 9), exemplar, ally]);
        first_step(&mut b);
        b.actors[2].crus_prayer_turns > 0
    };
    assert!(inspired(60));
    assert!(!inspired(30), "fresh and steady");
}

#[test]
fn a_flagellant_whips_himself_before_contact() {
    let whipped = |foe_y: i64, hp: i64| {
        let mut monk = on_foot(json!([["actives.pale_crusader_flagellate", 2, 0, 0, 0, 0, USABLE]]));
        monk["hp"] = json!(hp);
        let mut b = scene(vec![footman(1, 6, foe_y), monk]);
        first_step(&mut b);
        b.actors[1].crus_fervor_turns > 0
    };
    assert!(whipped(9, 140));
    assert!(!whipped(10, 140), "four tiles away");
    assert!(!whipped(9, 24), "too weak for it");
}

#[test]
fn an_exemplar_sweeps_two_and_smashes_one() {
    let exemplar = || {
        let mut u = on_foot(json!([["actives.bgp_devastating_blow", 6, 30, 1, 1, 0, 1 | USABLE], ["actives.bgp_devastating_sweep", 6, 35, 1, 1, 0, 1 | USABLE]]));
        u["perks"] = json!(["perk.bgp_devastating_blow"]);
        u
    };
    let mut b = scene(vec![footman(1, 6, 7), exemplar()]);
    assert_eq!(first_step(&mut b), Some(1));
    assert_eq!(b.actors[1].ap, 3);
    assert!(b.actors[1].devastating_cd_until >= 2);
    let both_hit = (0..20).any(|seed| {
        let mut b = scene(vec![footman(1, 6, 7), exemplar(), footman(3, 7, 6)]);
        b.rng = FastRng::new(seed);
        first_step(&mut b) == Some(1) && b.actors[0].hp < 140 && b.actors[2].hp < 140
    });
    assert!(both_hit, "the sweep reaches the second man");
}

#[test]
fn an_exemplar_smites_with_two_stacks_of_wrath() {
    let mut exemplar = on_foot(json!([["actives.pale_crusader_holy_smite", 4, 18, 1, 1, 0, USABLE]]));
    exemplar["crWrath"] = json!(3);
    let mut b = scene(vec![footman(1, 6, 7), exemplar.clone(), footman(3, 7, 6)]);
    b.actors[2].flags |= FL_UNDEAD;
    assert_eq!(first_step(&mut b), Some(1));
    assert!(b.actors[1].holy_wrath < 2 && b.actors[0].hp == 140, "at the undead one");
    exemplar["crWrath"] = json!(2);
    let mut b = scene(vec![footman(1, 6, 7), exemplar]);
    assert_eq!(first_step(&mut b), None, "one stack left");
}

/// Flags of a bow skill: attack, ranged, usable.
const SHOOTS: i64 = 13;

fn archer(id: i64, x: i64, y: i64) -> Value {
    let mut u = unit(id, 1, x, y);
    u["isRng"] = json!(true);
    u["isBow"] = json!(true);
    u["ammo"] = json!(10);
    u["pMinR"] = json!(2);
    u["pMaxR"] = json!(7);
    u["skSlots"] = json!([["actives.quick_shot", 4, 11, 2, 7, 0, SHOOTS]]);
    u
}

fn burning_arrows(mut u: Value) -> Value {
    u["skSlots"].as_array_mut().unwrap().push(json!(["actives.rf_flaming_arrows", 7, 15, 2, 7, -4, SHOOTS]));
    u
}

/// The first step of an archer who has already found his place.
fn placed_step(b: &mut FlatBattleState) -> Option<u8> {
    on_actor_turn_start(b, 1);
    b.actors[1].tiles_moved = 1;
    step_by_script(b, 1)
}

#[test]
fn an_archer_with_enemies_near_mostly_looks_for_a_better_place_first() {
    let shot = |y: i64| (1..101).filter(|&seed| {
        let mut b = scene(vec![footman(1, 6, y), burning_arrows(archer(2, 6, 6))]);
        b.rng = FastRng::new(seed);
        first_step(&mut b) == Some(1)
    }).count();
    assert!((10..40).contains(&shot(10)), "{} of 100", shot(10));
    assert_eq!(shot(12), 100);
}

#[test]
fn an_archer_sets_his_target_on_fire() {
    let mut b = scene(vec![footman(1, 6, 11), burning_arrows(archer(2, 6, 6))]);
    assert_eq!(placed_step(&mut b), Some(1));
    assert_eq!(b.actors[1].ap, 2, "the flaming arrow, not a quick shot");
    let mut b = scene(vec![footman(1, 6, 11), burning_arrows(archer(2, 6, 6))]);
    b.actors[0].effects2 |= EFF2_IMM_FIRE;
    assert_eq!(placed_step(&mut b), None, "fire does nothing to him");
    let mut b = scene(vec![footman(1, 6, 11), burning_arrows(archer(2, 6, 6)), footman(3, 9, 9)]);
    b.actors[0].effects2 |= EFF2_IMM_FIRE;
    b.rng = FastRng::new(3);
    assert_eq!(placed_step(&mut b), Some(1));
    assert_eq!(b.fire_tile_turns[b.actors[0].tile as usize], 0, "he turns to the man who burns");
}

/// A mounted archer with the archery and wheel perks on a light horse.
fn horse_archer(y: i64) -> Value {
    let mut u = archer(2, 6, y);
    u["mt"] = knight(2, 6, y)["mt"].clone();
    u["mt"]["pk"] = json!(1 | 2 | 8);
    u["mt"]["lt"] = json!(1);
    u["mt"]["ram"] = json!([]);
    u
}

#[test]
fn a_mounted_archer_in_melee_wheels_out_and_shoots() {
    let mut b = scene(vec![footman(1, 6, 7), horse_archer(6)]);
    b.actors[0].is_turn_done = 1;
    assert_eq!(first_step(&mut b), Some(1));
    assert!(b.actors[1].mount.wheeled && gap(&b, 0, 1) >= 2);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert!(b.actors[1].mount.shot_used);
}

#[test]
fn a_mounted_archer_shoots_before_he_retreats() {
    let after_a_shot = |y: i64| {
        let mut b = scene(vec![footman(1, 6, y), horse_archer(5)]);
        (b.actors[1].ap_max, b.actors[1].ap) = (10, 10);
        let start = b.actors[1].tile;
        assert_eq!(first_step(&mut b), Some(1));
        assert!(b.actors[1].tile == start && b.actors[1].mount.shot_used, "two shots fit, so he stands and shoots");
        (1..101).filter(|&seed| {
            let mut b = b.clone();
            b.rng = FastRng::new(seed);
            step_by_script(&mut b, 1);
            b.actors[1].tile != start
        }).count()
    };
    // With one kind of shot left he gets away from those who are near, and often looks for a better place otherwise.
    assert_eq!(after_a_shot(8), 100);
    let far = after_a_shot(12);
    assert!((25..75).contains(&far), "{far} of 100");
}

#[test]
fn a_mounted_archer_with_one_shot_runs_first() {
    let mut u = horse_archer(5);
    u["mt"]["jolt"] = json!(-5);
    let mut b = scene(vec![footman(1, 6, 11), u]);
    b.actors[0].is_turn_done = 1;
    on_actor_turn_start(&mut b, 1);
    b.actors[1].ap = 7;
    let start = b.actors[1].tile;
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert!(!b.actors[1].mount.shot_used);
    assert!(b.map.tile_dist(start, b.actors[1].tile) >= 2, "two tiles make a running shot");
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert!(b.actors[1].mount.shot_used);
}

#[test]
fn a_heavy_crossbow_is_spanned_before_the_horse_moves() {
    let mut u = horse_archer(5);
    u["isBow"] = json!(false);
    u["isXbow"] = json!(true);
    u["isLoad"] = json!(true);
    u["skSlots"] = json!([["actives.shoot_bolt", 3, 5, 2, 7, 0, SHOOTS], ["actives.reload_bolt", 4, 15, 0, 0, 0, USABLE]]);
    let mut b = scene(vec![footman(1, 6, 12), u]);
    let start = b.actors[1].tile;
    assert_eq!(first_step(&mut b), Some(1));
    assert!(b.actors[1].mount.shot_used && b.actors[1].flags & FL_IS_LOADED == 0);
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert_eq!(b.actors[1].tile, start);
    assert_ne!(b.actors[1].flags & FL_IS_LOADED, 0);
}

/// A rider of the player, id 1.
fn player_knight(x: i64, y: i64) -> Value {
    let mut u = knight(1, x, y);
    u["side"] = json!(0);
    u
}

fn hooker() -> Value {
    let mut u = on_foot(json!([["actives.hook", 6, 25, 2, 2, 0, 1 | USABLE]]));
    u["pMaxR"] = json!(2);
    u["skSlots"][0] = json!(["actives.impale", 6, 15, 2, 2, 0, SLASH]);
    u
}

#[test]
fn a_footman_pulls_a_rider_off_a_spent_mount() {
    let field = |dur: i64, hp: i64| {
        let mut rider = player_knight(6, 8);
        rider["mt"]["dur"] = json!(dur);
        rider["hp"] = json!(hp);
        // A hook can miss, so some seed throws him off if the hook is used at all.
        (0..10).any(|seed| {
            let mut b = scene(vec![rider.clone(), hooker()]);
            b.rng = FastRng::new(seed);
            first_step(&mut b);
            !b.actors[0].mount.riding && b.actors[0].alive()
        })
    };
    assert!(field(30, 140), "under half of its endurance");
    assert!(!field(60, 140), "the mount would only lose ten points");
    assert!(!field(30, 10), "a blow kills him anyway");
}

fn spearman(id: i64, x: i64, y: i64) -> Value {
    let mut u = comrade(id, x, y);
    u["skSlots"] = json!([["actives.thrust", 4, 10, 1, 1, 0, SLASH], ["actives.spearwall", 4, 30, 1, 1, 0, USABLE]]);
    u
}

#[test]
fn a_spearman_braces_for_riders_who_can_reach_him() {
    let braced = |foe: Value, more: Vec<Value>| {
        let mut b = scene([vec![foe, spearman(2, 6, 4)], more].concat());
        let step = first_step(&mut b);
        (step, b.actors[1].effects & EFF_SPEARWALL != 0)
    };
    assert_eq!(braced(player_knight(6, 10), vec![]), (Some(1), true));
    assert_eq!(braced(player_knight(6, 12), vec![]), (None, false), "eight tiles are too far for a charge");
    assert_eq!(braced(footman(1, 6, 10), vec![]), (None, false), "nobody rides");
    assert_eq!(braced(player_knight(6, 7), vec![]), (None, false), "near enough to be stabbed first");
    let mut tired = player_knight(6, 10);
    tired["mt"]["cd"] = json!(2);
    assert_eq!(braced(tired, vec![]), (None, false), "he cannot charge before the next turn");
}

#[test]
fn a_spearman_stays_behind_his_wall_and_gives_up_after_three() {
    let mut b = scene(vec![player_knight(6, 10), spearman(2, 6, 4)]);
    assert_eq!(turn(&mut b, 1), Some(0), "he does not walk out of it");
    let mut walls = 0;
    for round in 3..9 {
        b.round = round;
        b.actors[1].effects &= !EFF_SPEARWALL;
        b.actors[1].fat = 0;
        first_step(&mut b);
        walls += i32::from(b.actors[1].effects & EFF_SPEARWALL != 0);
        if b.actors[1].effects & EFF_SPEARWALL == 0 {
            break;
        }
    }
    assert_eq!(walls, 2, "three walls in all");
}

#[test]
fn a_spearman_steps_in_front_of_a_polearm() {
    let mut pike = comrade(3, 8, 5);
    pike["pMaxR"] = json!(2);
    pike["wMaxR"] = json!(2);
    let mut b = scene(vec![player_knight(8, 10), spearman(2, 6, 4), pike]);
    assert_eq!(first_step(&mut b), Some(1));
    assert!(gap(&b, 1, 2) == 1 && gap(&b, 0, 1) <= gap(&b, 0, 2), "beside him and not behind");
    assert_eq!(step_by_script(&mut b, 1), Some(1));
    assert_ne!(b.actors[1].effects & EFF_SPEARWALL, 0);
}

#[test]
fn a_wall_is_pointless_behind_a_friend_or_against_horse_archers() {
    let b = scene(vec![player_knight(6, 10), spearman(2, 6, 4)]);
    assert!(!wall_is_pointless(&b, 1));
    let b = scene(vec![player_knight(6, 10), spearman(2, 6, 4), comrade(3, 6, 5)]);
    assert!(wall_is_pointless(&b, 1), "the rider meets the man in front first");
    let mut shooter = horse_archer(10);
    shooter["id"] = json!(1);
    shooter["side"] = json!(0);
    let b = scene(vec![shooter, spearman(2, 6, 4)]);
    assert!(wall_is_pointless(&b, 1));
}

#[test]
fn footmen_weigh_their_blows_while_somebody_rides() {
    // The strong man still has his turn before him, the other one is through with his.
    let field = |far: Value| {
        let mut threat = footman(3, 7, 6);
        threat["dMin"] = json!(80);
        threat["dMax"] = json!(100);
        let mut hits = [0, 0];
        for seed in 0..10 {
            let mut b = scene(vec![footman(1, 6, 7), on_foot(json!([])), threat.clone(), far.clone()]);
            b.rng = FastRng::new(seed);
            b.actors[0].hp = 130;
            b.actors[0].is_turn_done = 1;
            if strike_by_worth(&mut b, 1) {
                hits[0] += i32::from(b.actors[0].hp < 130);
                hits[1] += i32::from(b.actors[2].hp < 140);
            }
        }
        (hits[0] > 0, hits[1] > 0)
    };
    let mut rider = player_knight(12, 12);
    rider["id"] = json!(4);
    assert_eq!(field(rider), (false, true));
    assert_eq!(field(footman(4, 12, 12)), (false, false), "without riders the ordinary choice stands");
}

#[test]
fn spears_and_polearms_look_for_riders() {
    let mut b = scene(vec![player_knight(6, 7), on_foot(json!([])), footman(3, 7, 6)]);
    b.actors[1].flags2 |= FL2_HAS_SPEAR_WEP;
    let p = AttackProfile::primary_of(&b.actors[1]);
    assert!(cavalry_weight(&b, 1, 0, &p) > 1.0);
    assert_eq!(cavalry_weight(&b, 1, 2, &p), 1.0);
    b.actors[1].flags2 &= !FL2_HAS_SPEAR_WEP;
    assert_eq!(cavalry_weight(&b, 1, 0, &p), 1.0, "a sword is no weapon against horses");
}
