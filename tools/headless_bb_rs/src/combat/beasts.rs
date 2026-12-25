//! What monsters do without an action of their own: the one body of a lindwurm and its acid, alps that
//! scatter, saplings a schrat sheds, golems that fall apart.

use super::death::on_actor_killed;
use super::effects::{try_apply_grave_chill, validate_cover_ally_links};
use super::profile::AttackProfile;
use crate::hex::zoc_count_at;
use crate::state::*;

/// `racial.lindwurm`: blood burns whoever draws more than this from next to it.
const ACID_THRESHOLD: i32 = 10;
/// `racial.alp`: how far an alp looks around an enemy for a place to stand, and for other enemies there.
const ALP_REACH: i32 = 2;
const ALP_DANGER: i32 = 3;

/// Both halves of a lindwurm live on the hitpoints and armor of the body.
pub(super) fn share_pool(b: &mut FlatBattleState, uid: usize) {
    let Some(other) = b.actors[uid].other_half() else { return };
    let [one, two] = [uid, other].map(|u| [b.actors[u].hp, b.actors[u].body_arm, b.actors[u].head_arm]);
    for a in [uid, other] {
        let a = &mut b.actors[a];
        [a.hp, a.body_arm, a.head_arm] = [0, 1, 2].map(|i| one[i].min(two[i]));
    }
}

/// The same for fatigue and morale, once `uid` has acted or lost heart.
pub(super) fn share_mind(b: &mut FlatBattleState, uid: usize) {
    if let Some(other) = b.actors[uid].other_half() {
        [b.actors[other].fat, b.actors[other].fat_max] = [b.actors[uid].fat, b.actors[uid].fat_max];
        b.actors[other].morale = b.actors[uid].morale;
    }
}

/// `onDamageReceived` of the victim, whatever hurt it; its hitpoints are already lower.
pub(super) fn on_hurt(b: &mut FlatBattleState, uid: usize, hp_dmg: i32) {
    share_pool(b, uid);
    if hp_dmg <= 0 {
        return;
    }
    // `effects.sleeping`: pain wakes.
    b.actors[uid].effects &= !EFF_SLEEPING;
    match b.actors[uid].beast.kind {
        // A dead one is no longer there when the others scatter.
        BeastKind::Alp if b.actors[uid].hp > 0 => scatter_alps(b),
        BeastKind::Schrat => shed_sapling(b, uid, hp_dmg),
        _ => {}
    }
}

/// What a blow sets off between the two when either is a monster.
pub(super) fn after_blow(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, hp_dmg: i32) {
    let (kind, theirs) = (b.actors[tgt].beast.kind, b.actors[atk].beast.kind);
    if hp_dmg <= 0 || kind == BeastKind::None && theirs == BeastKind::None || !b.actors[atk].alive() {
        return;
    }
    if matches!(kind, BeastKind::LindwurmHead | BeastKind::LindwurmTail) && hp_dmg > ACID_THRESHOLD {
        splash_acid(b, atk, tgt);
    }
    // `effects.rf_ethereal_shroud`: a blow from next to it goes numb.
    if kind == BeastKind::Hollenhund && !prof.is_ranged && b.actors[atk].uses_fatigue() {
        let a = &mut b.actors[atk];
        a.pale.numb_turns = a.pale.numb_turns.max(if a.is_turn_done == 0 { 2 } else { 1 });
    }
    if theirs == BeastKind::Hollenhund && b.actors[tgt].hp > 0 {
        try_apply_grave_chill(b, tgt);
    }
}

fn splash_acid(b: &mut FlatBattleState, atk: usize, half: usize) {
    let a = &b.actors[atk];
    let safe = matches!(a.beast.kind, BeastKind::LindwurmHead | BeastKind::LindwurmTail) || a.body_arm <= 0 && a.head_arm <= 0;
    if safe || b.map.tile_dist(a.tile, b.actors[half].tile) > 1 || a.beast.acid_turns == 0 && b.resists_status(atk, false) {
        return;
    }
    let a = &mut b.actors[atk];
    a.beast.acid_turns = (3 + a.neg_status_dur).max(1);
}

/// `effects.lindwurm_acid`, once a round when its bearer is done or waits: a tenth of the armor left.
pub(super) fn tick_acid(a: &mut FlatActor) {
    if a.beast.acid_turns > 0 {
        a.beast.acid_turns -= 1;
        a.body_arm -= (f32::from(a.body_arm) * 0.1).round() as i16;
        a.head_arm -= (f32::from(a.head_arm) * 0.1).round() as i16;
    }
}

/// After `on_actor_killed`: what stays behind of a monster.
pub(super) fn after_death(b: &mut FlatBattleState, killer: Option<usize>, victim: usize, tile: i16) {
    match b.actors[victim].beast.kind {
        BeastKind::Alp => scatter_alps(b),
        BeastKind::Golem => split_golem(b, victim, tile),
        BeastKind::LindwurmHead | BeastKind::LindwurmTail => {
            if let Some(other) = b.actors[victim].other_half().filter(|&other| b.actors[other].alive()) {
                b.actors[other].hp = 0;
                on_actor_killed(b, killer, other, false);
            }
        }
        _ => {}
    }
}

/// Free tiles next to `tile` that are at most `up` levels higher and `down` lower.
pub(crate) fn free_neighbors(b: &FlatBattleState, tile: i16, up: i8, down: i8) -> ([i16; 6], usize) {
    let (mut tiles, mut n) = ([-1; 6], 0);
    if tile < 0 {
        return (tiles, 0);
    }
    for next in b.map.neighbors[tile as usize] {
        if b.is_tile_free(next) {
            let step = b.map.levels[next as usize] - b.map.levels[tile as usize];
            if step <= up && step >= -down {
                tiles[n] = next;
                n += 1;
            }
        }
    }
    (tiles, n)
}

/// One of them by chance; the first when the search counts on no luck.
pub(crate) fn pick_tile(b: &mut FlatBattleState, tiles: &[i16]) -> Option<i16> {
    match tiles {
        [] => None,
        [only] => Some(*only),
        _ if b.expected_afterstate_mode => Some(tiles[0]),
        _ => Some(tiles[b.rng.randint(0, tiles.len() as i32 - 1) as usize]),
    }
}

/// `effects.rf_sapling_harvest`: a tenth of its life in one blow and a sapling grows next to it, one a skill.
fn shed_sapling(b: &mut FlatBattleState, uid: usize, hp_dmg: i32) {
    let a = &b.actors[uid];
    let seq = (b.skill_exec_seq as u8) | 1;
    if hp_dmg * 10 < i32::from(a.hp_max) || a.beast.shed_seq == seq {
        return;
    }
    let (tiles, n) = free_neighbors(b, a.tile, 1, 1);
    let Some(tile) = pick_tile(b, &tiles[..n]) else { return };
    b.actors[uid].beast.shed_seq = seq;
    let sapling = FlatActor::sapling(&b.actors[uid]);
    if let Some(new) = b.add_actor(sapling, tile) {
        b.move_actor_to_tq_front(new);
    }
}

/// `sand_golem.onDeath`: two of the next size down, where there is room.
fn split_golem(b: &mut FlatBattleState, victim: usize, tile: i16) {
    let size = b.actors[victim].beast.size;
    if size < 2 {
        return;
    }
    for _ in 0..2 {
        let (tiles, n) = free_neighbors(b, tile, 1, i8::MAX);
        if let Some(next) = pick_tile(b, &tiles[..n]) {
            spawn_golem(b, victim, size - 1, next);
        }
    }
}

/// A golem like `like`, but fresh and of another size. It counts for the score like any other enemy.
pub(crate) fn spawn_golem(b: &mut FlatBattleState, like: usize, size: u8, tile: i16) -> Option<usize> {
    let old = &b.actors[like];
    let mut m = FlatActor {
        flags: old.flags | FL_ALIVE,
        fat: 0,
        ap: old.ap_max,
        effects: old.effects & !(EFF_ROOTED | EFF_NET | EFF_WEB | EFF_DAZED | EFF_STAGGERED | EFF_STUNNED | EFF_SLEEPING),
        is_turn_done: 0,
        turn_started: 0,
        wait_spent: 0,
        stun_turns: 0,
        daze_turns: 0,
        stagger_turns: 0,
        overwhelm_stacks: 0,
        ..*old
    };
    m.resize_golem(size);
    let uid = b.add_actor(m, tile)?;
    b.init_actor_count = b.n_actors;
    Some(uid)
}

/// `effects.rooted` from the roots of a schrat.
pub(crate) fn entangle(b: &mut FlatBattleState, uid: usize) {
    let a = &mut b.actors[uid];
    if a.alive() && !a.is_rooted() && a.flags & FL_IMM_ROOT == 0 {
        a.effects |= EFF_ROOTED;
        validate_cover_ally_links(b, uid);
    }
}

/// What makes an enemy worth going for (`behavior.queryTargetValue`): how frail it is and how it may be hit.
pub(crate) fn prey_value(a: &FlatActor, t: &FlatActor) -> f32 {
    let mut v = if matches!(a.beast.kind, BeastKind::Alp | BeastKind::Hexe) {
        0.5 * (1.0 - f32::from(t.brav) / 100.0).max(0.0) + 0.4 * (25.0 / f32::from(t.hp.max(1))).min(1.0)
    } else {
        let damage = f32::from(a.dmg_min + a.dmg_max) * 0.5;
        let armor = f32::from(t.body_arm.max(0)) * 0.75 + f32::from(t.head_arm.max(0)) * 0.25;
        let through = (damage - armor * 0.7).max(damage * 0.25);
        let v = 0.5 * (f32::from(a.msk - t.mdef) / 100.0).clamp(0.05, 0.95) + 0.5 * (through / f32::from(t.hp.max(1))).min(1.0);
        if through * 1.25 >= f32::from(t.hp) { v * 3.0 } else { v }
    };
    if t.morale == MORALE_FLEEING {
        v *= 0.6;
    }
    v * t.effective_tgt_attr()
}

/// `racial.alp`: whenever one is hurt or dies, all of them slip away to their next victims.
fn scatter_alps(b: &mut FlatBattleState) {
    for uid in 0..b.n_actors {
        let a = &b.actors[uid];
        if a.beast.kind == BeastKind::Alp && a.alive_on_map() && a.hp > 0 && b.active_uid != uid as i16
            && !a.is_rooted() && !a.is_stunned() && a.morale != MORALE_FLEEING
        {
            if let Some(tile) = alp_tile(b, uid) {
                blink(b, uid, tile);
            }
        }
    }
}

/// Where the alp wants to be: near a sleeper or an easy victim, with few enemies and other alps around.
fn alp_tile(b: &FlatBattleState, uid: usize) -> Option<i16> {
    let a = &b.actors[uid];
    let mut best = (f32::MIN, -1);
    for prey in b.actors[..b.n_actors].iter().filter(|o| o.alive_on_map() && o.side != a.side && !o.non_combatant()) {
        let v = prey_value(a, prey) * if prey.is_sleeping() { 1.5 } else { 1.0 };
        let top = 60.0 + 40.0 * v;
        for tile in tiles_around(b, prey.tile, ALP_REACH) {
            if top > best.0 && b.is_tile_free(tile) {
                let score = top - alp_danger(b, uid, tile, prey.uid);
                if score > best.0 {
                    best = (score, tile);
                }
            }
        }
    }
    (best.1 >= 0).then_some(best.1)
}

fn alp_danger(b: &FlatBattleState, uid: usize, tile: i16, prey: u16) -> f32 {
    let side = b.actors[uid].side;
    let near = |o: &&FlatActor| o.side != side && o.uid != prey && o.alive_on_map() && o.morale != MORALE_FLEEING && !o.is_stunned()
        && b.map.tile_dist(o.tile, tile) <= ALP_DANGER;
    let others = b.actors[..b.n_actors].iter().filter(near).count();
    let alps = b.map.neighbors[tile as usize].iter()
        .filter(|&&t| t >= 0 && b.occ_actor[t as usize] >= 0 && b.occ_actor[t as usize] != uid as i16)
        .filter(|&&t| b.actors[b.occ_actor[t as usize] as usize].beast.kind == BeastKind::Alp)
        .count();
    let burning = if b.fire_tile_turns[tile as usize] > 0 { 40.0 } else { 0.0 };
    20.0 * zoc_count_at(b, tile, side) as f32 + 5.0 * others as f32 + 10.0 * alps as f32 + burning
}

/// Tiles up to two steps from `tile`, each once or twice.
fn tiles_around(b: &FlatBattleState, tile: i16, reach: i32) -> impl Iterator<Item = i16> + '_ {
    let next = move |t: i16| b.map.neighbors[t as usize].into_iter().filter(|&n| n >= 0);
    let twice = reach > 1;
    next(tile).flat_map(move |t| std::iter::once(t).chain(next(t).filter(move |&n| twice && n != tile && b.map.tile_dist(n, tile) == 2)))
}

/// `Navigator.teleport`: nobody strikes at whoever is gone.
pub(crate) fn blink(b: &mut FlatBattleState, uid: usize, tile: i16) {
    let from = b.actors[uid].tile;
    if from >= 0 && b.occ_actor[from as usize] == uid as i16 {
        b.occ_actor[from as usize] = -1;
    }
    b.actors[uid].tile = tile;
    b.occ_actor[tile as usize] = uid as i16;
    validate_cover_ally_links(b, uid);
    b.refresh_dynamic_auras();
}
