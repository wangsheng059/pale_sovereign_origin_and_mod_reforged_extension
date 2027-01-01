//! Where an enemy walks once the enemy model has decided that it walks.
//!
//! The model itself knows at most three destinations a step. The live AI rates every tile within reach
//! (`ai_engage_melee`, `ai_engage_ranged`, `ai_disengage`, `ai_defend`, `ai_keep_safe`): blows it can strike
//! from there, foes around the tile, height, ground, comrades at its side, shooters' lines. This chooser looks
//! at the same things. How much each of them counts is fitted to the moves recorded from live enemies.

use crate::combat::{walk_along, AttackProfile};
use crate::hex::*;
use crate::state::*;

pub const TILE_FEATS: usize = 44;
pub const SCENE_FEATS: usize = 16;

struct Foe {
    uid: usize,
    same_layer: bool,
    tile: i16,
    level: i8,
    /// Tiles it strikes across; shooters count with their shooting range in `shoots`.
    reach: i32,
    shoots: i32,
    zoc: bool,
    spearwall: bool,
    /// Comrades of the walker already fighting it.
    fought_by: i32,
    /// Share of its hitpoints and armor one blow of the walker takes on average.
    value: f32,
    soft: bool,
}

/// What the walker knows before it looks at single tiles.
pub struct Walk {
    weapon: AttackProfile,
    has_attack: bool,
    foes: Vec<Foe>,
    friends: Vec<(i16, bool, bool)>,
    /// Steps from each tile to a free tile from which the walker reaches a foe.
    steps_to_foe: [u8; MAX_TILES],
    near: i32,
    mean: f32,
    here: i16,
    pub scene: [f32; SCENE_FEATS],
}

/// 0: strikes neighbours, 1: strikes across two tiles, 2: shoots.
pub fn walker_kind(a: &FlatActor) -> usize {
    if a.is_ranged() { 2 } else { usize::from(a.pri_max_r >= 2) }
}

// A stranded melee unit should not spend its approach chasing an airborne decoy.
fn objective(b: &FlatBattleState, uid: usize, fi: usize) -> bool {
    let (a, f) = (&b.actors[uid], &b.actors[fi]);
    a.side != f.side && f.alive_on_map() && !f.non_combatant()
        && (a.same_layer(f) || a.is_ranged() || a.skills & SK_THROW_NET != 0 || a.flags & FL_BAG_NET != 0)
        && b.tracks_foe(uid, fi)
}

pub fn survey(b: &FlatBattleState, uid: usize, reach: &ReachGrid) -> Option<Walk> {
    let a = &b.actors[uid];
    let shooter = a.is_ranged();
    let mut foes = Vec::with_capacity(16);
    let mut friends = Vec::with_capacity(24);
    let (mut near, mut distance_sum) = (i32::MAX, 0.0f32);
    let (mut engaged, mut shooters, mut own_shooters) = (0usize, 0usize, 0usize);
    for (i, o) in b.actors[..b.n_actors].iter().enumerate() {
        if i == uid || !o.alive_on_map() || o.tile < 0 {
            continue;
        }
        if o.side == a.side {
            own_shooters += usize::from(o.is_ranged());
            friends.push((o.tile, o.is_ranged(), o.has_shield()));
            continue;
        }
        if !objective(b, uid, i) {
            continue;
        }
        let around = b.map.neighbors[o.tile as usize];
        let fought_by = around.iter().filter(|&&t| t >= 0).map(|&t| b.occ_actor[t as usize])
            .filter(|&u| u >= 0 && u as usize != uid && b.actors[u as usize].side == a.side
                && b.actors[u as usize].same_layer(o)).count() as i32;
        let (skill, defence) = if shooter { (a.rsk, o.rdef) } else { (a.msk, o.mdef) };
        let hit = ((skill - defence) as f32 * 0.01).clamp(0.05, 0.95);
        let bulk = o.hp.max(1) as f32 + 0.5 * (o.body_arm.max(0) + o.head_arm.max(0)) as f32;
        let distance = b.map.tile_dist(a.tile, o.tile);
        near = near.min(distance);
        distance_sum += distance as f32;
        engaged += usize::from(fought_by > 0);
        shooters += usize::from(o.is_ranged());
        foes.push(Foe {
            uid: i,
            same_layer: a.same_layer(o),
            tile: o.tile,
            level: b.map.levels[o.tile as usize],
            reach: if o.is_ranged() { 1 } else { (o.pri_max_r as i32).clamp(1, 2) },
            shoots: if o.is_ranged() { (o.pri_max_r as i32).max(3) } else { 0 },
            zoc: o.has_zoc_on_layer(a.is_airborne()),
            spearwall: o.effects & EFF_SPEARWALL != 0,
            fought_by,
            value: (hit * (a.dmg_min + a.dmg_max) as f32 * 0.5 / bulk).min(1.5),
            soft: o.is_ranged() || o.flags & FL_HVT_CASTER != 0,
        });
    }
    if foes.is_empty() {
        return None;
    }
    let mean = distance_sum / foes.len() as f32;
    let pinned = actor_zoc_count_at(b, uid, a.tile);
    let scene = [
        (near.min(12) as f32) / 6.0,
        f32::from(near <= 1),
        f32::from(near == 2),
        pinned.min(3) as f32 / 2.0,
        a.hp_pct(),
        a.morale as f32 / 4.0,
        f32::from(b.round <= 1),
        f32::from(b.is_camp),
        f32::from(a.ap >= a.ap_max),
        a.ap as f32 / 9.0,
        f32::from(a.wait_spent != 0),
        f32::from(a.has_shield()),
        engaged as f32 / foes.len() as f32,
        ((friends.len() + 1) as f32 / foes.len() as f32).min(3.0) / 2.0,
        shooters as f32 / 4.0,
        own_shooters as f32 / 4.0,
    ];
    let steps_to_foe = with_path_queue(|queue| steps_to_foe(b, uid, &foes, reach, queue));
    let weapon = AttackProfile::primary_of(a);
    let has_attack = (a.flags2 & FL2_LIVE_SKILLS == 0 || a.primary_attack_slot_idx().is_some())
        && (a.disarm_turns == 0 || weapon.is_zombie_orc_bite)
        && (!weapon.is_ranged || crate::policy::has_usable_ammo(a));
    Some(Walk { weapon, has_attack, foes, friends, steps_to_foe, near, mean, here: a.tile, scene })
}

/// Breadth first from the foes until every tile the walker can reach is found.
fn steps_to_foe(b: &FlatBattleState, uid: usize, foes: &[Foe], reach: &ReachGrid, queue: &mut Vec<u16>) -> [u8; MAX_TILES] {
    let a = &b.actors[uid];
    let wanted = |t: usize| t as i16 == a.tile || reach.best_ap[t] != 999;
    let mut missing = 1 + reach.n_reach;
    let mut steps = [u8::MAX; MAX_TILES];
    let climb = a.climb();
    let free = |t: usize| b.map.static_blocked[t] == 0 && (b.occ_actor[t] < 0 || b.occ_actor[t] as usize == uid);
    for f in foes {
        for &t in &b.map.neighbors[f.tile as usize] {
            if t >= 0 && free(t as usize) && (b.map.levels[t as usize] - f.level).abs() <= 1 && steps[t as usize] != 0 {
                steps[t as usize] = 0;
                missing -= usize::from(wanted(t as usize));
                queue.push(t as u16);
            }
        }
    }
    let mut head = 0;
    while head < queue.len() && missing > 0 {
        let u = queue[head] as usize;
        head += 1;
        for &t in &b.map.neighbors[u] {
            if t < 0 || steps[t as usize] != u8::MAX || !free(t as usize) || (b.map.levels[t as usize] - b.map.levels[u]).abs() > climb {
                continue;
            }
            steps[t as usize] = steps[u] + 1;
            missing -= usize::from(wanted(t as usize));
            queue.push(t as u16);
        }
    }
    steps
}

pub fn tile_feats(b: &FlatBattleState, uid: usize, w: &Walk, reach: &ReachGrid, t: i16) -> [f32; TILE_FEATS] {
    let a = &b.actors[uid];
    let tu = t as usize;
    let level = b.map.levels[tu];
    let steps = reach.best_steps[tu];
    let ap = a.net_move_ap(reach.best_ap[tu], steps);
    let left = a.ap - ap;
    let (blow_ap, blow_fat) = w.weapon.cost_after_move(a, steps);
    let shooter = w.weapon.is_ranged;
    let air = a.is_airborne();
    let affordable = w.has_attack && left >= blow_ap
        && a.can_afford_skill_fat(a.actor_move_fatigue(reach.best_fat[tu]) + blow_fat);
    let (mut near, mut near_i, mut sum) = (99, 0usize, 0.0f32);
    let (mut contact, mut struck, mut shot, mut in_reach, mut walls) = (0, 0, 0, 0, 0);
    let (mut best, mut best_i, mut soon, mut at_two) = (0.0f32, usize::MAX, 0, 0);
    for (i, f) in w.foes.iter().enumerate() {
        let d = b.map.tile_dist(t, f.tile);
        sum += d as f32;
        if d < near {
            (near, near_i) = (d, i);
        }
        let steep = (level - f.level).abs();
        if d == 1 && f.zoc && (air || steep <= 1) {
            contact += 1;
            walls += i32::from(f.spearwall);
        }
        at_two += i32::from(d == 2);
        struck += i32::from(f.same_layer && d <= f.reach && (air || steep <= 1));
        soon += i32::from((f.same_layer || f.shoots > 0) && d <= f.reach + 3);
        shot += i32::from(f.shoots > 0 && d <= f.shoots);
        // Tracking an airborne foe for a net is not reach with a sword.
        // A shooter also needs a clear line from the prospective tile.
        if w.weapon.primary_reaches(&b.map, a, t, &b.actors[f.uid], d)
            && if shooter {
                can_aim(b, uid, t, f.tile)
                    && (air || !f.same_layer || b.is_root_step_ranged_los_ok(uid, t, f.uid))
            } else {
                b.can_pinpoint(uid, t, f.uid)
            } {
            in_reach += 1;
            let far = if shooter { 1.0 - 0.06 * d as f32 } else { 1.0 };
            if f.value * far > best || best_i == usize::MAX {
                (best, best_i) = (f.value * far, i);
            }
        }
    }
    let (mut beside, mut shields, mut close, mut shooters_by) = (0, 0, 0, 0);
    let mut company = 0.0f32;
    for &(ft, shoots, shield) in &w.friends {
        let d = b.map.tile_dist(t, ft);
        beside += i32::from(d == 1);
        shields += i32::from(d == 1 && shield);
        close += i32::from(d <= 3);
        shooters_by += i32::from(d <= 2 && shoots);
        company += d as f32;
    }
    let mut walls_beside = 0;
    let mut cover = 0;
    for &n in &b.map.neighbors[tu] {
        if n < 0 || b.map.static_blocked[n as usize] != 0 {
            walls_beside += 1;
            if n >= 0 && b.map.tile_dist(n, w.foes[near_i].tile) < near {
                cover += 1;
            }
        }
    }
    let strikes = in_reach > 0 && affordable && (!shooter || a.may_fire_primary(contact));
    let target = if best_i != usize::MAX { Some(&w.foes[best_i]) } else { None };
    let steps = w.steps_to_foe[tu].min(12) as f32;
    let was = w.steps_to_foe[w.here as usize].min(12) as f32;
    let n = w.foes.len() as f32;
    let one = |x: bool| f32::from(x);
    [
        ap as f32 / a.ap.max(1) as f32,
        one(affordable),
        one(strikes),
        one(in_reach > 0),
        one(contact == 1),
        one(contact == 2),
        one(contact >= 3),
        (near.min(12) as f32) / 6.0,
        ((near - w.near) as f32 / 3.0).clamp(-2.0, 2.0),
        one(near == 1),
        one(near == 2),
        one(near == 3),
        one(near == 4),
        one(near == 5),
        one(near == 6),
        (sum / n - w.mean) / 3.0,
        (level - b.map.levels[w.here as usize]) as f32,
        (level - w.foes[near_i].level) as f32,
        one(b.map.bad_terrain[tu] != 0),
        beside as f32 / 2.0,
        shields as f32 / 2.0,
        close as f32 / 4.0,
        shooters_by as f32 / 2.0,
        if w.friends.is_empty() { 0.0 } else { company / w.friends.len() as f32 / 6.0 },
        struck as f32 / 2.0,
        soon as f32 / 4.0,
        shot as f32 / 3.0,
        at_two as f32 / 2.0,
        in_reach as f32 / 3.0,
        walls as f32,
        best * 2.0,
        if strikes { best * 2.0 } else { 0.0 },
        target.map_or(0.0, |f| f.fought_by as f32 / 2.0),
        target.map_or(0.0, |f| one(f.soft)),
        target.map_or(0.0, |f| (level - f.level) as f32),
        steps / 6.0,
        (steps - was) / 3.0,
        one(steps == 0.0),
        walls_beside as f32 / 3.0,
        cover as f32,
        one(b.map.hides_entity[tu] != 0),
        one(crate::policy::frontier_skills::exposure::harmful_ground(b, a, t)),
        b.map.fort_choke_cover[tu],
        reach.best_steps[tu] as f32 / 3.0,
    ]
}

const HIDDEN: usize = 32;
const NET_FLOATS: usize = TILE_FEATS + 2 * HIDDEN + (SCENE_FEATS + TILE_FEATS) * HIDDEN;

/// One small net per `walker_kind`, written by `tools/headless_bb/enemy_moves/export_moves.py`.
struct Net {
    line: [f32; TILE_FEATS],
    out: [f32; HIDDEN],
    bias: [f32; HIDDEN],
    scene: [[f32; HIDDEN]; SCENE_FEATS],
    tile: [[f32; HIDDEN]; TILE_FEATS],
}

static NETS: std::sync::LazyLock<[Net; 3]> = std::sync::LazyLock::new(|| {
    let bytes = include_bytes!("moves.bin");
    assert_eq!(bytes.len(), 3 * NET_FLOATS * 4, "moves.bin does not fit the features");
    let mut floats = bytes.chunks_exact(4).map(|c| f32::from_le_bytes([c[0], c[1], c[2], c[3]]));
    let mut next = || floats.next().unwrap_or(0.0);
    std::array::from_fn(|_| Net {
        line: std::array::from_fn(|_| next()),
        out: std::array::from_fn(|_| next()),
        bias: std::array::from_fn(|_| next()),
        scene: std::array::from_fn(|_| std::array::from_fn(|_| next())),
        tile: std::array::from_fn(|_| std::array::from_fn(|_| next())),
    })
});

fn add(sum: &mut [f32; HIDDEN], weights: &[f32; HIDDEN], x: f32) {
    if x != 0.0 {
        for (s, w) in sum.iter_mut().zip(weights) {
            *s += w * x;
        }
    }
}

/// The tile the enemy walks to, drawn from what live enemies do in such a place.
pub fn pick_tile(b: &mut FlatBattleState, uid: usize, reach: &ReachGrid) -> Option<i16> {
    let walk = survey(b, uid, reach)?;
    let net = &NETS[walker_kind(&b.actors[uid])];
    let mut base = net.bias;
    for (w, &x) in net.scene.iter().zip(&walk.scene) {
        add(&mut base, w, x);
    }
    let n = reach.n_reach.min(reach.reachable.len());
    let mut rated = [(0.0f32, -1i16); 128];
    let mut top = f32::NEG_INFINITY;
    for (slot, &t) in rated.iter_mut().zip(&reach.reachable[..n]) {
        let x = tile_feats(b, uid, &walk, reach, t);
        let mut h = base;
        for (w, &v) in net.tile.iter().zip(&x) {
            add(&mut h, w, v);
        }
        let score = net.line.iter().zip(&x).map(|(w, v)| w * v).sum::<f32>() + net.out.iter().zip(&h).map(|(w, v)| w * v.max(0.0)).sum::<f32>();
        *slot = (score, t);
        top = top.max(score);
    }
    // Tiles a good way behind the best one are left out: live enemies do not blunder that far.
    // Replace each score with its weight. Preserve accumulation order and
    // the single draw even when the reachable list is empty.
    let total: f32 = rated[..n].iter_mut().map(|(score, _)| {
        *score = if top - *score > 3.0 { 0.0 } else { (*score - top).exp() };
        *score
    }).sum();
    let mut left = b.rng.next_f32() * total;
    let mut last = None;
    for &(w, t) in &rated[..n] {
        if w > 0.0 {
            last = Some(t);
            left -= w;
            if left <= 0.0 {
                break;
            }
        }
    }
    last
}

/// Walks to a tile of its own choice; false if there is none.
pub fn walk(b: &mut FlatBattleState, uid: usize) -> bool {
    let reach = compute_reachable(b, uid, b.actors[uid].ap);
    let Some(t) = pick_tile(b, uid, &reach) else { return false };
    walk_along(b, uid, t, &reach)
}

/// Cheapest blow or shot the unit has, in action points.
fn cheapest_attack(a: &FlatActor) -> i16 {
    let slots = &a.skill_slots[..(a.n_skill_slots as usize).min(MAX_SKILL_SLOTS)];
    slots.iter().filter(|s| s.flags & SSLOT_FL_ATK != 0 && s.ap_cost > 0).map(|s| s.ap_cost as i16)
        .chain((a.pri_ap > 0).then_some(a.pri_ap as i16)).min().map_or(99, |ap| (ap - a.vigor(0)).max(1))
}

const THROWING_RANGE: i8 = 4;
/// From farther away than this shooters always come closer first.
const SHOOTING_DISTANCE: i32 = 6;
/// How often a shooter within range changes his place before he shoots or loads, in recorded battles.
const SHOOTER_SHIFTS: f32 = 0.6;
/// The same with a crossbow that has to be spanned first (29 of 66).
const SPANS_LATER: f32 = 0.44;
/// 9 of 40 slingers.
const SLINGER_WAITS: f32 = 0.22;

/// Without the action points for another blow, a unit that has walked already or stands beside an enemy stays where it is
/// (`IsWaitingAfterMove` in the engage behaviors).
pub fn stays_put(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.ap >= cheapest_attack(a) {
        return false;
    }
    let beside = |t: i16| b.map.tile_dist(a.tile, t) == 1;
    if a.tiles_moved > 0 || (0..b.n_actors).any(|fi| objective(b, uid, fi) && beside(b.actors[fi].tile)) {
        return true;
    }
    a.is_ranged() && a.has_used_skill()
}

/// Somebody else still has a turn this round, so the unit can wait (`TurnSequenceBar.canEntityWait`).
pub(super) fn can_wait(b: &FlatBattleState, uid: usize) -> bool {
    b.actors[uid].wait_spent == 0 && b.turn_queue[b.tq_head..b.tq_tail].iter().any(|&u| u as usize != uid && b.actors[u as usize].alive_on_map())
}

/// `ai_idle.onExecute`: with nothing left worth doing the unit waits if it could still strike later, and ends its turn if not.
pub fn idle(b: &FlatBattleState, uid: usize) -> u8 {
    let a = &b.actors[uid];
    if a.ap >= cheapest_attack(a).max(4) && can_wait(b, uid) { 2 } else { 0 }
}

/// How the turn of some enemies opens, whatever the model thinks of it.
pub fn open_turn(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.acted_this_turn() || a.is_rooted() {
        return None;
    }
    if is_shooter(a) {
        // A slinger has to go closer, so he lets the others draw the enemy first (`TargetDanger`).
        if a.flags & FL_IS_THROW != 0 && can_wait(b, uid) && nearest_foe(b, uid).is_some_and(|near| near > 1) && b.rng.next_f32() < SLINGER_WAITS {
            return Some(2);
        }
        return shift(b, uid).then_some(1);
    }
    let near = nearest_foe(b, uid)?;
    if !a.taste.waits || near <= i32::from(a.pri_max_r).max(1) {
        return None;
    }
    // `ai_engage_melee` of an agent with `PreferWait`: the others go first, then it closes in.
    if can_wait(b, uid) { Some(2) } else { walk(b, uid).then_some(1) }
}

/// `ai_engage_ranged`: at the start of his turn a shooter looks for a better place first.
pub(super) fn shift(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.acted_this_turn() || a.is_rooted() {
        return false;
    }
    let near = nearest_foe(b, uid).unwrap_or(1);
    let often = if a.flags & FL_IS_XBOW != 0 && a.flags & FL_IS_LOADED == 0 { SPANS_LATER } else { SHOOTER_SHIFTS };
    (near > SHOOTING_DISTANCE || near > 1 && b.rng.next_f32() < often) && walk(b, uid)
}

/// Archers and slingers, not the men with handgonnes, who load first. A sling counts as a throwing weapon, but nothing thrown by hand flies as far.
pub(super) fn is_shooter(a: &FlatActor) -> bool {
    a.is_ranged() && a.flags2 & FL2_HAS_FIREARM == 0 && (a.flags & FL_IS_THROW == 0 || a.pri_max_r > THROWING_RANGE)
}

/// A shooter whom nobody presses has chosen his place at the start of the turn.
pub fn shoots_from_here(b: &FlatBattleState, uid: usize) -> bool {
    is_shooter(&b.actors[uid]) && nearest_foe(b, uid).is_some_and(|near| near > 1)
}

fn nearest_foe(b: &FlatBattleState, uid: usize) -> Option<i32> {
    let a = &b.actors[uid];
    (0..b.n_actors).filter(|&fi| objective(b, uid, fi))
        .map(|i| b.map.tile_dist(a.tile, b.actors[i].tile)).min()
}

/// `ai_engage_melee.onEvaluate`: men with long weapons let the front rank go first while the lines have not met.
pub fn lets_front_rank_pass(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if b.round > 1 || a.is_ranged() || a.pri_max_r != 2 || a.ap < a.ap_max || a.mount.riding || !can_wait(b, uid) {
        return false;
    }
    let mut front = false;
    let all = &b.actors[..b.n_actors];
    for (i, o) in all.iter().enumerate() {
        if o.side != a.side || !o.alive_on_map() || o.non_combatant() {
            continue;
        }
        // `strategy.update`: an ally is engaged with an enemy within its own striking distance.
        let near = (o.pri_max_r as i32).clamp(1, 2);
        if (0..b.n_actors).any(|fi| objective(b, i, fi) && b.map.tile_dist(o.tile, all[fi].tile) <= near) {
            return false;
        }
        front |= i != uid && !o.is_ranged() && o.pri_max_r <= 1 && o.ap >= 4 && b.turn_queue[b.tq_head..b.tq_tail].contains(&(i as u16));
    }
    front
}
