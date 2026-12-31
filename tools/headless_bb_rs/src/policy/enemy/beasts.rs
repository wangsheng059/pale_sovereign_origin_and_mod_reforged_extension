//! Beasts and monsters. The order in which one prefers its skills follows `Const.AI.Behavior.Score`.

use crate::combat::{check_morale_dir, is_kraken_enraged, move_actor, pick_tile, prey_value};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::policy::beast_skills::*;
use crate::policy::{
    execute_mon_charm_rs, execute_mon_feast_rs, execute_mon_grow_shield_rs, execute_mon_hex_rs, execute_mon_swallow_rs,
    execute_mon_tail_slam_sub_rs, execute_schrat_small_root_rs, TAIL_SUB_BIG, TAIL_SUB_SPLIT, TAIL_SUB_STD,
};
use crate::state::*;

const END: Option<u8> = Some(0);
const ACTED: Option<u8> = Some(1);
const WAIT: Option<u8> = Some(2);

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    match b.actors[uid].beast.kind {
        BeastKind::Alp => alp(b, uid),
        BeastKind::Eggs => END,
        BeastKind::Ghoul => ghoul(b, uid),
        BeastKind::GhoulBoss => ghoul_lord(b, uid),
        BeastKind::Golem => golem(b, uid),
        BeastKind::Hexe => hexe(b, uid),
        BeastKind::Kraken => kraken(b, uid),
        BeastKind::LindwurmTail => tail(b, uid),
        BeastKind::Sapling => sapling(b, uid),
        BeastKind::Schrat => schrat(b, uid),
        BeastKind::SerpentBoss => great_serpent(b, uid),
        BeastKind::Spider => spider(b, uid),
        BeastKind::SpiderBoss => matriarch(b, uid),
        BeastKind::Tentacle => tentacle(b, uid),
        BeastKind::Trickster => trickster(b, uid),
        BeastKind::Unhold => unhold(b, uid),
        _ if b.actors[uid].has_skill_slot(SSID_WOLF_HOWL) => head_wolf(b, uid),
        _ => None,
    }
}

fn foes(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = usize> + '_ {
    let side = b.actors[uid].side;
    (0..b.n_actors).filter(move |&o| b.actors[o].side != side && b.actors[o].alive_on_map() && !b.actors[o].non_combatant() && b.tracks_foe(uid, o))
}

/// The enemy the filter lets through with the highest score.
fn best_foe(b: &FlatBattleState, uid: usize, may: impl Fn(usize) -> bool, score: impl Fn(usize) -> f32) -> Option<usize> {
    foes(b, uid).filter(|&o| may(o)).map(|o| (o, score(o))).max_by(|x, y| x.1.total_cmp(&y.1)).map(|(o, _)| o)
}

fn value(b: &FlatBattleState, uid: usize, foe: usize) -> f32 {
    prey_value(&b.actors[uid], &b.actors[foe])
}

fn is_beside(b: &FlatBattleState, uid: usize, foe: usize) -> bool {
    let (from, to) = (b.actors[uid].tile, b.actors[foe].tile);
    b.map.tile_dist(from, to) == 1 && (b.map.levels[from as usize] - b.map.levels[to as usize]).abs() <= 1
}

/// An area skill aimed at one neighbour: whom it would hit and what that is worth.
struct Swing {
    aim: i16,
    hits: i32,
    value: f32,
}

/// Best direction for an area skill used from `from`: most enemies first, then their value. The tile aimed at
/// must hold one of them. `allies` is what each friend in the way takes off.
fn best_swing(b: &FlatBattleState, uid: usize, from: i16, area: impl Fn(i16) -> [i16; 3], allies: f32) -> Option<Swing> {
    let a = &b.actors[uid];
    let foe_at = |tile: i16| {
        let other = usize::try_from(*b.occ_actor.get(usize::try_from(tile).ok()?)?).ok()?;
        let t = &b.actors[other];
        let near = a.same_layer(t) && (b.map.levels[tile as usize] - b.map.levels[from as usize]).abs() <= 1;
        (near && t.alive() && !t.non_combatant() && other != uid).then_some((other, t.side != a.side))
    };
    let mut best: Option<Swing> = None;
    for aim in b.map.neighbors[from as usize] {
        if !matches!(foe_at(aim), Some((_, true))) {
            continue;
        }
        let mut swing = Swing { aim, hits: 0, value: 0.0 };
        for (other, hostile) in area(aim).into_iter().filter_map(foe_at) {
            if hostile {
                swing.hits += 1;
                swing.value += value(b, uid, other);
            } else {
                swing.value -= allies;
            }
        }
        if best.as_ref().is_none_or(|old| (swing.hits, swing.value) > (old.hits, old.value)) {
            best = Some(swing);
        }
    }
    best
}

fn arc(b: &FlatBattleState, from: i16) -> impl Fn(i16) -> [i16; 3] + '_ {
    move |aim| {
        let dir = b.map.direction_to(from, aim);
        [aim, b.map.neighbors[from as usize][(dir + 5) % 6], b.map.neighbors[from as usize][(dir + 4) % 6]]
    }
}

/// Puts sleepers first to sleep, then haunts them. A nightmare that kills comes before everything.
fn alp(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if let Some(slot) = affordable(&b.actors[uid], SSID_NIGHTMARE) {
        let asleep = |o: usize| b.actors[o].is_sleeping() && in_reach(b, uid, o, slot, 4);
        let dies = |o: usize| nightmare_damage(b, o) >= i32::from(b.actors[o].hp);
        let awake_near = affordable(&b.actors[uid], SSID_SLEEP).is_some_and(|sleep| sleeper_to_be(b, uid, sleep).is_some());
        let prey = best_foe(b, uid, |o| asleep(o) && (dies(o) || !awake_near), |o| value(b, uid, o) + if dies(o) { 9.0 } else { 0.0 });
        if let Some(target) = prey {
            nightmare(b, uid, slot, target);
            return ACTED;
        }
    }
    let slot = affordable(&b.actors[uid], SSID_SLEEP)?;
    let target = sleeper_to_be(b, uid, slot)?;
    sleep(b, uid, slot, target);
    ACTED
}

/// `ai_sleep.findBestTarget`.
fn sleeper_to_be(b: &FlatBattleState, uid: usize, slot: usize) -> Option<usize> {
    let a = &b.actors[uid];
    let may = |o: usize| !b.actors[o].is_sleeping() && !b.actors[o].is_stunned() && in_reach(b, uid, o, slot, 4);
    best_foe(b, uid, may, |o| {
        let t = &b.actors[o];
        let held = zoc_count_at(b, t.tile, t.side) as f32;
        let company = foes(b, uid).filter(|&c| c != o && b.actors[c].is_sleeping() && b.map.tile_dist(b.actors[c].tile, t.tile) <= 2).count();
        (12.0 - b.map.tile_dist(a.tile, t.tile) as f32 + 2.0 * held) * value(b, uid, o)
            * if t.is_turn_done == 0 { 1.5 } else { 1.0 } * 1.1f32.powi(company as i32)
    })
}

/// Swallows a man whole, else looks for a corpse to feast on; claws are left to the model.
fn ghoul(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let company = foes(b, uid).filter(|&o| b.actors[o].effects2 & EFF2_NON_PLAYER_CTRL == 0).count();
    let cornered = a.hp_pct() < 0.15 && zoc_count_at(b, a.tile, a.side) > 1;
    if a.nach_tier >= 3 && a.swallowed_uid < 0 && company >= 2 && !cornered {
        let prey = |o: usize| {
            let t = &b.actors[o];
            (f32::from(t.mdef) + 0.25 * f32::from(t.msk) + 0.25 * f32::from(t.hp) + 0.075 * f32::from(t.body_arm) + 0.025 * f32::from(t.head_arm))
                * t.effective_tgt_attr()
        };
        if let Some(target) = best_foe(b, uid, |o| is_beside(b, uid, o) && b.actors[o].hp > 10, prey) {
            if execute_mon_swallow_rs(b, uid, target) {
                return ACTED;
            }
        }
    }
    feast(b, uid)
}

/// `ai_gruesome_feast`: a meal within reach, unless enemies stand too close to it.
fn feast(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.tac_abil_mask & TAC_MON_FEAST == 0 || a.is_rooted() || a.nach_tier >= 3 && a.hp >= a.hp_max {
        return None;
    }
    let (cost, fat) = a.slot_ap_fat(SSID_GRUESOME_FEAST, 6, 25);
    if a.ap < cost || !a.can_afford_skill_fat(fat) {
        return None;
    }
    let edible = |tile: i16| b.corpse_tile[tile as usize] & CORPSE_PRESENT != 0;
    if edible(a.tile) {
        return execute_mon_feast_rs(b, uid, a.tile).then_some(1);
    }
    if zoc_count_at(b, a.tile, a.side) > 0 || !(0..b.map.n_tiles as i16).any(edible) {
        return None;
    }
    let reach = compute_reachable(b, uid, a.ap - cost);
    let hungrier = |tile: i16| b.map.neighbors[tile as usize].iter().any(|&t| {
        t >= 0 && b.occ_actor[t as usize] >= 0 && b.occ_actor[t as usize] != uid as i16 && {
            let o = &b.actors[b.occ_actor[t as usize] as usize];
            o.beast.kind == BeastKind::Ghoul && o.nach_tier < 3 && o.is_turn_done == 0
        }
    });
    let danger = |tile: i16| foes(b, uid).filter(|&o| b.map.tile_dist(b.actors[o].tile, tile) <= 2).count() as i16;
    let meal = reach.reachable[..reach.n_reach].iter().copied()
        .filter(|&t| t != a.tile && edible(t) && b.is_tile_free(t) && danger(t) < 5)
        .filter(|&t| reach.best_steps[t as usize] <= 1 || !hungrier(t))
        .min_by_key(|&t| (reach.best_ap[t as usize] + 5 * danger(t), t))?;
    execute_mon_feast_rs(b, uid, meal).then_some(1)
}

/// Merges, looks for partners to merge with, throws a piece of itself. Headbutts are left to the model.
fn golem(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let (tile, size, may_wait) = (a.tile, a.beast.size, a.wait_spent == 0);
    let free = zoc_count_at(b, tile, a.side) == 0;
    if size < 3 {
        let partners = golems_around(b, uid, tile, size);
        if partners >= 2 {
            if let Some(slot) = affordable(a, SSID_MERGE_GOLEM) {
                merge_golem(b, uid, slot);
                return ACTED;
            }
            if may_wait && free {
                return WAIT;
            }
        } else if free {
            if may_wait && awaits_partner(b, uid, size) {
                return WAIT;
            }
            if let Some(done) = join_golems(b, uid, size, partners) {
                return Some(done);
            }
        }
    }
    let slot = affordable(&b.actors[uid], SSID_THROW_GOLEM).filter(|_| can_throw_golem(b, uid))?;
    let near = foes(b, uid).filter(|&o| is_beside(b, uid, o)).map(|o| value(b, uid, o)).fold(0.0, f32::max);
    let a = &b.actors[uid];
    let shot = |o: usize| {
        let t = &b.actors[o];
        value(b, uid, o) + 0.5 * f32::from(a.rsk - t.rdef - a.msk + t.mdef) / 100.0
    };
    let has_room = |o: usize| b.map.neighbors[b.actors[o].tile as usize].iter().any(|&t| b.is_tile_free(t));
    let target = best_foe(b, uid, |o| in_reach(b, uid, o, slot, 3) && has_room(o), shot)?;
    if shot(target) <= near {
        return None;
    }
    throw_golem(b, uid, slot, target);
    ACTED
}

/// `ai_merge`: a neighbour yet to act has the partners this one lacks.
fn awaits_partner(b: &FlatBattleState, uid: usize, size: u8) -> bool {
    b.map.neighbors[b.actors[uid].tile as usize].iter().any(|&t| {
        is_golem_at(b, t, size) && {
            let other = b.occ_actor[t as usize] as usize;
            b.actors[other].is_turn_done == 0 && golems_around(b, other, t, size) >= 2
        }
    })
}

/// `ai_move_to_merge`: to a tile between two or more of its size.
fn join_golems(b: &mut FlatBattleState, uid: usize, size: u8, partners: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.is_rooted() || (0..b.n_actors).filter(|&o| is_golem_at(b, b.actors[o].tile, size)).count() < 3 {
        return None;
    }
    let reach = compute_reachable(b, uid, a.ap);
    let spot = reach.reachable[..reach.n_reach].iter().copied()
        .filter(|&t| t != a.tile && b.is_tile_free(t))
        .map(|t| (golems_around(b, uid, t, size), t))
        .filter(|&(n, _)| n >= 2 && n > partners)
        .max_by_key(|&(n, t)| (n as i16 * 2 - reach.best_ap[t as usize], t))?.1 as usize;
    move_actor(b, uid, spot as i16, reach.best_ap[spot], reach.best_fat[spot], reach.best_steps[spot]).then_some(1)
}

/// Charms, then hexes; where to stand is left to the model.
fn hexe(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if let Some(slot) = affordable(&b.actors[uid], SSID_CHARM) {
        let may = |o: usize| is_charmable(&b.actors[o]) && !b.actors[o].is_stunned() && in_reach(b, uid, o, slot, i8::MAX);
        if let Some(target) = best_foe(b, uid, may, |o| charm_score(b, uid, o)) {
            if execute_mon_charm_rs(b, uid, target) {
                return ACTED;
            }
        }
    }
    let slot = affordable(&b.actors[uid], SSID_HEX).filter(|_| b.actors[uid].is_ready(b.round) && danger(b, uid) > 1.0)?;
    let hexed = |o: usize| (0..b.n_actors).any(|h| b.actors[h].alive() && b.actors[h].hex_link_uid == o as i8);
    // `ai_hex`: the men of the company before all others, the frailest first.
    let score = |o: usize| {
        let t = &b.actors[o];
        let own = t.effects2 & EFF2_NON_PLAYER_CTRL == 0;
        t.effective_tgt_attr() * if own { 4.0 } else { 1.0 } / f32::from(t.hp_max.max(1))
    };
    let target = best_foe(b, uid, |o| !hexed(o) && in_reach(b, uid, o, slot, i8::MAX), score)?;
    execute_mon_hex_rs(b, uid, target).then_some(1)
}

/// `ai_hex.calculateDanger`: a shooter in range is danger enough; of the others each counts more the sooner he can
/// be here, unless two of ours already hold him.
fn danger(b: &FlatBattleState, uid: usize) -> f32 {
    let a = &b.actors[uid];
    foes(b, uid).filter(|&o| zoc_count_at(b, b.actors[o].tile, b.actors[o].side) < 2).map(|o| {
        let t = &b.actors[o];
        let distance = b.map.tile_dist(a.tile, t.tile);
        if t.is_ranged() && distance <= i32::from(t.ideal_range) {
            return 3.0;
        }
        let steps = 2.0 * (distance - 1) as f32;
        (1.0 - steps / f32::from(t.ap_max.max(1))).max(0.0)
    }).sum()
}

/// `ai_charm.findBestTarget`: a strong fighter of weak mind with his friends around him, most of all one about
/// to strike at the hexe.
fn charm_score(b: &FlatBattleState, uid: usize, o: usize) -> f32 {
    let t = &b.actors[o];
    let dist = b.map.tile_dist(b.actors[uid].tile, t.tile);
    let ranged = t.is_ranged();
    let skill = f32::from(if ranged { t.rsk } else { t.msk });
    let friends = foes(b, uid).filter(|&f| f != o && b.map.tile_dist(b.actors[f].tile, t.tile) <= i32::from(t.ideal_range.max(1))).count();
    let mut score = (100.0 + 0.25 * skill + 0.5 * f32::from(t.mdef) - dist as f32) * (1.0 - 0.005 * b.actor_effective_bravery(o)).max(0.2);
    if dist <= i32::from(t.ideal_range.max(1)) {
        score *= 7.0;
    }
    score *= if ranged { 1.5 } else { 1.0 + 4.0 * (1.0 + 0.6 * friends as f32) };
    score *= if t.is_turn_done == 0 && t.wait_spent == 0 { 1.25 } else if t.wait_spent != 0 { 0.5 } else { 1.0 };
    score * t.effective_tgt_attr()
}

/// The tail strikes on its own, and is never far from the head.
fn tail(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let (from, body) = (a.tile, a.other_half().map(|o| b.actors[o].tile).filter(|&t| t >= 0));
    let moves = affordable(a, SSID_MOVE_TAIL).filter(|_| a.beast.uses == 0 && !a.is_rooted());
    let spot = |b: &FlatBattleState| {
        let body = body?;
        let near = b.map.neighbors[body as usize].into_iter().filter(|&t| b.is_tile_free(t));
        near.map(|t| (t, best_slam(b, uid, t).map_or(0.0, |s| s.1))).max_by(|x, y| x.1.total_cmp(&y.1))
    };
    let far = body.is_some_and(|t| b.map.tile_dist(from, t) > 1);
    if let (true, Some(slot), Some((dest, _))) = (far, moves, spot(b)) {
        move_tail(b, uid, slot, dest);
        return ACTED;
    }
    if let Some((slam, _)) = best_slam(b, uid, from) {
        if execute_mon_tail_slam_sub_rs(b, uid, slam.0, slam.1) {
            return ACTED;
        }
    }
    if let (Some(slot), Some((dest, worth))) = (moves, spot(b)) {
        if worth > 0.0 && best_slam(b, uid, from).is_none() {
            move_tail(b, uid, slot, dest);
            return ACTED;
        }
    }
    END
}

/// Best of the three slams from a tile, as aim and variant, with its value. The one all around takes three
/// enemies and at most one friend, and counts double (`ai_attack_thresh`).
fn best_slam(b: &FlatBattleState, uid: usize, from: i16) -> Option<((i16, i16), f32)> {
    let a = &b.actors[uid];
    let can = |ssid: u8| a.has_skill_slot(ssid);
    // `TargetPriorityHittingAlliesMult` of the tail.
    let friend = 0.75;
    let swing = can(SSID_TAIL_SLAM).then(|| best_swing(b, uid, from, arc(b, from), friend)).flatten()
        .map(|s| ((s.aim, TAIL_SUB_STD), 0.5 * s.value));
    let line = |aim: i16| [aim, b.map.neighbors[aim as usize][b.map.direction_to(from, aim)], -1];
    let split = can(SSID_TAIL_SLAM_SPLIT).then(|| best_swing(b, uid, from, line, friend)).flatten()
        .filter(|s| s.hits >= 2).map(|s| ((s.aim, TAIL_SUB_SPLIT), 0.5 * s.value));
    let (mut enemies, mut friends, mut worth) = (0, 0, 0.0);
    for tile in b.map.neighbors[from as usize].into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0) {
        let other = b.occ_actor[tile as usize] as usize;
        let o = &b.actors[other];
        if other == uid || !o.alive() || (b.map.levels[tile as usize] - b.map.levels[from as usize]).abs() > 1 {
            continue;
        }
        if o.side != a.side {
            enemies += 1;
            worth += value(b, uid, other);
        } else {
            friends += 1;
            worth -= friend;
        }
    }
    let thresh = (can(SSID_TAIL_SLAM_BIG) && enemies >= 3 && friends < 2).then_some(((from, TAIL_SUB_BIG), worth));
    [swing, split, thresh].into_iter().flatten().filter(|s| s.1 > 0.0).max_by(|x, y| x.1.total_cmp(&y.1))
}

/// Entangles the best neighbour and dies of it. It has no other attack.
fn sapling(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if affordable(&b.actors[uid], SSID_SCHRAT_SMALL_ROOT).is_some() {
        if let Some(target) = best_foe(b, uid, |o| is_beside(b, uid, o) && is_worth_a_net(&b.actors[o]), |o| net_score(b, uid, o)) {
            if execute_schrat_small_root_rs(b, uid, target) {
                return ACTED;
            }
        }
    }
    if zoc_count_at(b, b.actors[uid].tile, b.actors[uid].side) > 0 { END } else { None }
}

fn is_worth_a_net(t: &FlatActor) -> bool {
    !t.is_rooted() && t.flags & FL_IMM_ROOT == 0 && t.hp > 15 && t.effective_tgt_attr() >= 0.5
}

/// `ai_attack_throw_net.findBestTarget`: men who are hard to hit and keep the others busy.
fn net_score(b: &FlatBattleState, uid: usize, o: usize) -> f32 {
    let t = &b.actors[o];
    let reach = i32::from(t.ideal_range.max(1));
    let pressed = (0..b.n_actors).any(|f| {
        let f = &b.actors[f];
        f.side == b.actors[uid].side && f.uid != uid as u16 && f.alive_on_map() && b.map.tile_dist(f.tile, t.tile) <= reach
    });
    (1.0 + 0.5 * f32::from(t.mdef) + if t.is_ranged() { 0.0 } else { 10.0 } + if pressed { 0.0 } else { 20.0 }) * t.effective_tgt_attr()
}

/// Two in a line are uprooted; else a schrat without its shield grows one.
fn schrat(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let from = b.actors[uid].tile;
    let strike = affordable(&b.actors[uid], SSID_UPROOT);
    // `ai_attack_split` counts the second tile, and forgets the third.
    let line = |aim: i16| [aim, b.map.neighbors[aim as usize][b.map.direction_to(from, aim)], -1];
    let swing = strike.and_then(|slot| Some((slot, best_swing(b, uid, from, line, 0.0)?)));
    let bare = !b.actors[uid].has_shield();
    if bare && swing.as_ref().is_none_or(|(_, s)| s.hits < 2) && execute_mon_grow_shield_rs(b, uid) {
        return ACTED;
    }
    let (slot, swing) = swing?;
    uproot(b, uid, slot, swing.aim);
    ACTED
}

/// Webs a neighbour whenever it can; the bite and the way out are left to the model.
fn spider(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let target = best_foe(b, uid, |o| can_spin_web(b, uid, o) && is_worth_a_net(&b.actors[o]), |o| net_score(b, uid, o))?;
    execute_spider_web(b, uid, target).then_some(1)
}

/// Sweeps whoever is next to it; from a short distance it charges in first.
fn unhold(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let from = b.actors[uid].tile;
    if foes(b, uid).any(|o| is_beside(b, uid, o) && b.actors[uid].same_layer(&b.actors[o])) {
        let slot = affordable(&b.actors[uid], SSID_AOE_SWEEP)?;
        let swing = best_swing(b, uid, from, arc(b, from), 0.0)?;
        // `ai_attack_swing` against `ai_line_breaker`: a lone poor target is rather thrown away.
        if 400.0 * swing.value * 0.5 < 120.0 && b.actors[uid].skills & SK_FLING_BACK != 0 {
            return None;
        }
        sweep(b, uid, slot, swing.aim);
        return ACTED;
    }
    let slot = affordable(&b.actors[uid], SSID_UNSTOPPABLE_CHARGE).filter(|_| b.actors[uid].beast.uses == 0 && !b.actors[uid].is_rooted())?;
    let dest = charge_landing(b, uid, slot)?;
    unstoppable_charge(b, uid, slot, dest);
    ACTED
}

/// `ai_engage_melee` with a skill to get there: next to a good target, high up, and with few others around.
fn charge_landing(b: &FlatBattleState, uid: usize, slot: usize) -> Option<i16> {
    let a = &b.actors[uid];
    let (_, reach) = a.slot_range_by_idx(slot, 1, 3);
    let mut best: Option<(f32, i16)> = None;
    for foe in foes(b, uid).filter(|&o| !b.actors[o].is_airborne()
        && b.actors[o].morale != MORALE_FLEEING
        && b.map.tile_dist(a.tile, b.actors[o].tile) <= reach + 1) {
        let worth = 20.0 * value(b, uid, foe);
        for tile in b.map.neighbors[b.actors[foe].tile as usize] {
            if !b.is_tile_free(tile) || b.map.tile_dist(a.tile, tile) > reach || !is_charge_lane(b, a.side, a.tile, tile) {
                continue;
            }
            let rise = f32::from(b.map.levels[tile as usize] - b.map.levels[b.actors[foe].tile as usize]);
            if rise.abs() > 1.0 { continue; }
            let others = (zoc_count_at(b, tile, a.side) - 1).max(0) as f32;
            let score = worth + 9.0 * rise - others - b.map.tile_dist(a.tile, tile) as f32;
            if best.is_none_or(|(old, _)| score > old) {
                best = Some((score, tile));
            }
        }
    }
    best.map(|(_, tile)| tile)
}

/// Eats whoever comes within reach.
fn kraken(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let slot = affordable(&b.actors[uid], SSID_KRAKEN_DEVOUR);
    let Some(slot) = slot.filter(|&slot| foes(b, uid).any(|o| in_reach(b, uid, o, slot, 4))) else { return END };
    kraken_devour(b, uid, slot);
    ACTED
}

/// Grips a man, bites once the kraken is enraged, or comes up elsewhere (`ai_move_tentacle`).
fn tentacle(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let enraged = is_kraken_enraged(b);
    // `kraken_tentacle.setMode`
    if b.actors[uid].no_zoc == enraged {
        b.actors[uid].no_zoc = !enraged;
        b.refresh_dynamic_auras();
    }
    let a = &b.actors[uid];
    let grip = affordable(a, SSID_KRAKEN_ENSNARE).and_then(|slot| {
        let may = |o: usize| is_worth_a_net(&b.actors[o]) && in_reach(b, uid, o, slot, i8::MAX);
        Some((slot, best_foe(b, uid, may, |o| net_score(b, uid, o))?))
    });
    let bites = affordable(a, SSID_KRAKEN_BITE).filter(|_| enraged).and_then(|slot| {
        Some((slot, best_foe(b, uid, |o| in_reach(b, uid, o, slot, i8::MAX), |o| value(b, uid, o))?))
    });
    // 90 a tenth of the worth of a net against 130 and the 2.5 of `kraken_tentacle_agent`.
    if let Some((slot, target)) = bites {
        if grip.is_none_or(|(_, man)| 9.0 * net_score(b, uid, man) < 325.0 * value(b, uid, target)) {
            bite(b, uid, slot, target);
            return ACTED;
        }
    }
    if let Some((slot, target)) = grip {
        ensnare(b, uid, slot, target);
        return ACTED;
    }
    let slot = affordable(a, SSID_KRAKEN_MOVE).filter(|_| a.beast.uses == 0 && !a.is_rooted());
    let Some(slot) = slot.filter(|_| !foes(b, uid).any(|o| b.map.tile_dist(a.tile, b.actors[o].tile) <= 2)) else { return END };
    let home = b.actors[..b.n_actors].iter().find(|k| k.beast.kind == BeastKind::Kraken && k.alive_on_map()).map(|k| k.tile);
    let (_, reach) = a.slot_range_by_idx(slot, 1, 8);
    let spots = (0..b.map.n_tiles as i16).filter(|&t| b.is_tile_free(t) && b.map.tile_dist(a.tile, t) <= reach);
    let worth = |t: i16| {
        let prey = foes(b, uid).filter(|&o| b.map.tile_dist(b.actors[o].tile, t) <= 2 && (enraged || !b.actors[o].is_rooted()));
        let best = prey.map(|o| value(b, uid, o)).fold(0.0, f32::max);
        if best > 0.0 { 20.0 * best - home.map_or(0, |h| b.map.tile_dist(h, t)) as f32 } else { f32::MIN }
    };
    let spot = spots.map(|t| (t, worth(t))).filter(|s| s.1 > f32::MIN).max_by(|x, y| x.1.total_cmp(&y.1));
    let Some((dest, _)) = spot else { return END };
    surface(b, uid, slot, dest);
    ACTED
}

/// Appears where he can run into a crowd, and does (`ai_teleport`, `ai_charge`).
fn trickster(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = b.actors[uid];
    let gores = affordable(&a, SSID_GORE)?;
    // `gore_skill.onUpdate`: ten tiles in the first round, six later.
    let reach = if b.round <= 1 { 10 } else { 6 };
    let side = a.side;
    let crowd = |t: i16| -> f32 {
        b.map.neighbors[t as usize].iter().filter(|&&n| n >= 0 && b.occ_actor[n as usize] >= 0)
            .map(|&n| b.occ_actor[n as usize] as usize).filter(|&o| b.actors[o].side != side && b.actors[o].alive())
            .map(|o| value(b, uid, o)).sum()
    };
    let mut goals: Vec<(f32, i16)> = (0..b.map.n_tiles as i16).filter(|&t| b.is_tile_free(t)).map(|t| (crowd(t), t)).filter(|g| g.0 > 0.0).collect();
    goals.sort_by(|x, y| y.0.total_cmp(&x.0));
    let jump = affordable(&a, SSID_TELEPORT)
        .filter(|&slot| b.round > 1 && a.ap >= a.ap_max && a.ap >= a.slot_ap_fat_by_idx(slot).0 + a.slot_ap_fat_by_idx(gores).0);
    if let Some(slot) = jump {
        for &(_, goal) in goals.iter().take(4) {
            let from: Vec<i16> = (0..b.map.n_tiles as i16).filter(|&t| b.is_tile_free(t) && is_gore_lane(b, t, goal, reach)).collect();
            if let Some(dest) = pick_tile(b, &from) {
                surface(b, uid, slot, dest);
                return ACTED;
            }
        }
    }
    let from = b.actors[uid].tile;
    let goal = goals.iter().map(|g| g.1).find(|&t| is_gore_lane(b, from, t, reach));
    let Some(goal) = goal else { return END };
    gore(b, uid, gores, goal);
    ACTED
}

/// `spider_boss_agent`: bites before all else, and breeds with what is left of the turn.
fn matriarch(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let bites = a.primary_attack_slot_idx().is_some_and(|slot| a.ap >= a.slot_ap_fat_by_idx(slot).0);
    if bites && foes(b, uid).any(|o| is_beside(b, uid, o)) {
        return None;
    }
    let slot = affordable(a, SSID_WEB_SPAWN).filter(|_| can_lay_spiders(b, uid))?;
    lay_spiders(b, uid, slot);
    ACTED
}

/// `ai_bp_direwolf_howl`: more for each of the pack within five tiles whose heart sinks, a little with prey beside it.
fn head_wolf(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let slot = affordable(a, SSID_WOLF_HOWL).filter(|_| a.is_ready(b.round) && !a.is_rooted() && a.morale != MORALE_FLEEING)?;
    let (here, side) = (a.tile, a.side);
    let near = |b: &FlatBattleState, o: usize| b.map.tile_dist(here, b.actors[o].tile);
    let shaken = |o: &usize| *o != uid && b.actors[*o].side == side && b.actors[*o].alive_on_map() && b.actors[*o].morale <= MORALE_WAVERING;
    let prey = foes(b, uid).any(|o| near(b, o) == 1);
    let need = 2 * (0..b.n_actors).filter(shaken).filter(|&o| near(b, o) <= 5).count() + usize::from(prey);
    // 350 times 2 against the 130 times 9 of an attack.
    let howl = 700.0 * need as f32;
    let bite = if prey { 1170.0 } else { 0.0 };
    if need == 0 || b.rng.next_f32() * (howl + bite) >= howl {
        return None;
    }
    pay(b, uid, slot);
    b.actors[uid].beast.ready_round = (b.round + 2).min(255) as u8;
    for o in (0..b.n_actors).filter(|&o| o != uid) {
        if !b.actors[o].alive_on_map() {
            continue;
        }
        let (gap, ease) = (near(b, o), 14 - 2 * near(b, o));
        if b.actors[o].side != side {
            if gap <= 5 {
                check_morale_dir(b, o, -1, ease + 5);
            }
            continue;
        }
        match b.actors[o].morale {
            MORALE_FLEEING => check_morale_dir(b, o, 2, ease + 4),
            m if m <= MORALE_WAVERING => check_morale_dir(b, o, 1, ease + 2),
            _ => {}
        }
        if gap <= 3 {
            b.actors[o].fat = (b.actors[o].fat - 25).max(0);
        }
    }
    ACTED
}

/// `serpent_boss_agent`: spits twice a turn before it bites.
fn great_serpent(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let slot = affordable(&b.actors[uid], SSID_BOSS_SPIT).filter(|_| b.actors[uid].beast.uses < 2)?;
    let target = best_foe(b, uid, |o| in_reach(b, uid, o, slot, 3), |o| value(b, uid, o))?;
    boss_spit(b, uid, slot, target);
    ACTED
}

/// `ghoul_boss_agent`: hurt, it eats one of its own to be whole again. A man to swallow is worth less to it than
/// one more blow of its claws, so that skill never comes up.
fn ghoul_lord(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    let slot = affordable(a, SSID_BOSS_DEVOUR_ALLY).filter(|_| a.hp < a.hp_max && !a.is_rooted())?;
    let pack = |o: &FlatActor| o.side == a.side && o.beast.kind == BeastKind::Ghoul;
    let around = b.map.neighbors[a.tile as usize].into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0);
    let victim = around.map(|t| b.occ_actor[t as usize] as usize).find(|&o| pack(&b.actors[o]) && in_reach(b, uid, o, slot, 1))?;
    devour_ally(b, uid, slot, victim);
    ACTED
}
