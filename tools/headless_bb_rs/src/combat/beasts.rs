//! What monsters do without an action of their own: the one body of a lindwurm and its acid, alps that
//! scatter, saplings a schrat sheds, golems that fall apart, eggs that hatch, the arms of the kraken.

use super::death::on_actor_killed;
use super::effects::{apply_unowned_damage, try_apply_grave_chill, validate_cover_ally_links};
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
    let_go(b, uid);
    // `effects.sleeping`: pain wakes.
    b.actors[uid].effects &= !EFF_SLEEPING;
    match b.actors[uid].beast.kind {
        // A dead one is no longer there when the others scatter.
        BeastKind::Alp if b.actors[uid].hp > 0 => scatter_alps(b),
        BeastKind::Schrat => shed_sapling(b, uid, hp_dmg),
        _ => {}
    }
}

/// `effects.catching_enemy` ends: the man caught is free again.
pub(super) fn let_go(b: &mut FlatBattleState, uid: usize) {
    if let Ok(man) = usize::try_from(b.actors[uid].beast.holds) {
        b.actors[uid].beast.holds = -1;
        b.actors[man].effects &= !EFF_NET;
    }
}

/// The grip of a man catcher reaches exactly two tiles, and a man who has broken free is no longer in it.
pub(super) fn check_grips(b: &mut FlatBattleState) {
    for uid in 0..b.n_actors {
        let Ok(man) = usize::try_from(b.actors[uid].beast.holds) else { continue };
        let (a, t) = (&b.actors[uid], &b.actors[man]);
        if !a.alive_on_map() || !t.alive_on_map() || t.effects & EFF_NET == 0 || b.map.tile_dist(a.tile, t.tile) != 2 {
            let_go(b, uid);
        }
    }
}

/// `actives.slash_lightning`: a spark of 10 to 20 through any armor for the man hit and up to two of his friends, each
/// next to the last.
pub(super) fn chain_lightning(b: &mut FlatBattleState, uid: usize, first: usize) {
    let mut struck = vec![first];
    let mut at = b.actors[first].tile;
    while at >= 0 {
        let man = struck[struck.len() - 1];
        let near: Vec<usize> = b.map.neighbors[at as usize].into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0)
            .map(|t| b.occ_actor[t as usize] as usize).filter(|o| b.actors[*o].side != b.actors[uid].side && !struck.contains(o)).collect();
        let damage = if b.expected_afterstate_mode { 15 } else { b.rng.randint(10, 20) };
        super::mount::blast(b, uid, man, [damage as f32, 0.0], 1.0);
        if struck.len() == 3 || near.is_empty() {
            return;
        }
        let next = near[if b.expected_afterstate_mode { 0 } else { b.rng.randint(0, near.len() as i32 - 1) as usize }];
        struck.push(next);
        at = b.actors[next].tile;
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
        BeastKind::Kraken => bury_tentacles(b),
        BeastKind::Tentacle => lose_tentacle(b, victim),
        BeastKind::LindwurmHead | BeastKind::LindwurmTail => {
            if let Some(other) = b.actors[victim].other_half().filter(|&other| b.actors[other].alive()) {
                b.actors[other].hp = 0;
                on_actor_killed(b, killer, other, false);
            }
        }
        _ => {}
    }
    if b.actors[victim].ensnared {
        free_captive(b, victim, false);
    }
}

pub(super) fn start_round(b: &mut FlatBattleState) {
    for uid in 0..b.n_actors {
        let a = &b.actors[uid];
        match a.beast.kind {
            BeastKind::Eggs if a.alive_on_map() => hatch(b, uid),
            // Something else than his own strength freed the man.
            BeastKind::Tentacle if a.alive() && a.tile < 0 => {
                if let Some(man) = a.other_half().filter(|&man| !b.actors[man].is_rooted()) {
                    free_captive(b, man, true);
                }
            }
            _ => {}
        }
    }
}

/// `spider_eggs.onSpawn`: every other round or so a spider comes out, four in all.
fn hatch(b: &mut FlatBattleState, uid: usize) {
    let ready = b.actors[uid].beast.ready_round;
    if u16::from(ready) > b.round {
        return;
    }
    // Eggs met in the middle of the wait are due next round two times in three.
    if ready == 0 && !b.expected_afterstate_mode && b.rng.randint(1, 3) == 3 {
        b.actors[uid].beast.ready_round = (b.round + 1).min(255) as u8;
        return;
    }
    let tile = b.actors[uid].tile;
    let (tiles, n) = free_neighbors(b, tile, 1, 1);
    if n > 0 && spawn_enemy(b, FlatActor::spider(&b.actors[uid], Brood::Hatched), tiles[0]).is_some() {
        b.actors[uid].beast.size += 1;
    }
    if b.actors[uid].beast.size >= 4 {
        b.occ_actor[tile as usize] = -1;
        let a = &mut b.actors[uid];
        a.flags &= !FL_ALIVE;
        a.hp = 0;
        return;
    }
    let wait = if b.expected_afterstate_mode { 2 } else { b.rng.randint(1, 2) as u16 };
    b.actors[uid].beast.ready_round = (b.round + wait).min(255) as u8;
}

/// How far around itself the kraken sends its tentacles.
const KRAKEN_REACH: i32 = 8;

/// `kraken.IsEnraged`: half dead, or six tentacles lost.
pub(crate) fn is_kraken_enraged(b: &FlatBattleState) -> bool {
    b.actors[..b.n_actors].iter()
        .any(|a| a.beast.kind == BeastKind::Kraken && a.alive() && (a.hp * 2 <= a.hp_max || a.beast.size >= 6))
}

/// `kraken.onTentacleDestroyed`: it hurts, and new ones grow.
fn lose_tentacle(b: &mut FlatBattleState, victim: usize) {
    let Some(kraken) = (0..b.n_actors).find(|&u| b.actors[u].beast.kind == BeastKind::Kraken && b.actors[u].alive()) else { return };
    let lost = &mut b.actors[kraken].beast.size;
    *lost = lost.saturating_add(1);
    let pain = (190 - 5 * (i16::from(*lost) - 1)).max(35);
    apply_unowned_damage(b, kraken, pain);
    let k = &b.actors[kraken];
    if !k.alive() {
        return;
    }
    let wanted = (16.0 * k.hp_pct()).ceil().clamp(4.0, 8.0) as usize;
    let have = b.actors[..b.n_actors].iter().filter(|a| a.beast.kind == BeastKind::Tentacle && a.alive()).count();
    let home = b.actors[kraken].tile;
    for _ in have..wanted {
        let near = |t: &i16| b.is_tile_free(*t) && b.map.tile_dist(home, *t) <= KRAKEN_REACH;
        let tiles: Vec<i16> = (0..b.map.n_tiles as i16).filter(near).collect();
        let Some(tile) = pick_tile(b, &tiles) else { return };
        let mut arm = b.actors[victim].renewed();
        // One of many that keep coming, so none of its own in the score.
        arm.flags |= FL_SUMMON;
        b.add_actor(arm, tile);
    }
}

fn bury_tentacles(b: &mut FlatBattleState) {
    for uid in 0..b.n_actors {
        if b.actors[uid].beast.kind == BeastKind::Tentacle && b.actors[uid].alive() {
            let tile = b.actors[uid].tile;
            if tile >= 0 {
                b.occ_actor[tile as usize] = -1;
            } else if let Some(man) = b.actors[uid].other_half() {
                b.actors[man].ensnared = false;
                b.actors[man].effects &= !EFF_ROOTED;
            }
            let a = &mut b.actors[uid];
            a.flags &= !FL_ALIVE;
            a.hp = 0;
        }
    }
}

/// `kraken_ensnare_effect` ends: the tentacle that held him comes up next to him, bruised if it was torn off.
pub(crate) fn free_captive(b: &mut FlatBattleState, man: usize, bruised: bool) {
    b.actors[man].ensnared = false;
    let holds = |a: &FlatActor| a.beast.kind == BeastKind::Tentacle && a.alive() && a.tile < 0 && a.other_half() == Some(man);
    let Some(arm) = (0..b.n_actors).find(|&u| holds(&b.actors[u])) else { return };
    b.actors[arm].beast.other_half = -1;
    let at = b.actors[man].tile;
    let beside = if at >= 0 { b.map.neighbors[at as usize].into_iter().find(|&t| b.is_tile_free(t)) } else { None };
    if let Some(tile) = beside.or_else(|| (0..b.map.n_tiles as i16).find(|&t| b.is_tile_free(t))) {
        if bruised {
            let loss = if b.expected_afterstate_mode { 22 } else { b.rng.randint(15, 30) as i16 };
            b.actors[arm].hp = (b.actors[arm].hp - loss).max(25);
        }
        b.actors[arm].tile = tile;
        b.occ_actor[tile as usize] = arm as i16;
        b.refresh_dynamic_auras();
    }
}

/// `ai_drag`: the turn of a man in the grip of a tentacle begins four steps nearer to the kraken.
pub(super) fn drag_captive(b: &mut FlatBattleState, uid: usize) {
    if !b.actors[uid].ensnared || !b.actors[uid].is_rooted() || b.actors[uid].tile < 0 {
        return;
    }
    let Some(kraken) = b.actors[..b.n_actors].iter().find(|a| a.beast.kind == BeastKind::Kraken && a.alive_on_map()) else { return };
    let home = kraken.tile;
    let mut at = b.actors[uid].tile;
    for _ in 0..4 {
        let dist = b.map.tile_dist(at, home);
        let next = b.map.neighbors[at as usize].into_iter().filter(|&t| b.is_tile_free(t)).min_by_key(|&t| b.map.tile_dist(t, home));
        match next {
            Some(next) if dist > 1 && b.map.tile_dist(next, home) < dist => at = next,
            _ => break,
        }
    }
    if at != b.actors[uid].tile {
        blink(b, uid, at);
    }
}

/// The grip of an enraged kraken crushes, once a round.
pub(super) fn crush_captive(b: &mut FlatBattleState, uid: usize) {
    if b.actors[uid].ensnared && b.actors[uid].is_rooted() && is_kraken_enraged(b) {
        let damage = if b.expected_afterstate_mode { 12 } else { b.rng.randint(10, 15) as i16 };
        apply_unowned_damage(b, uid, damage);
    }
}

/// Puts one more enemy on the map that counts for the score like any other.
pub(crate) fn spawn_enemy(b: &mut FlatBattleState, m: FlatActor, tile: i16) -> Option<usize> {
    let uid = b.add_actor(m, tile)?;
    b.init_actor_count = b.n_actors;
    Some(uid)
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
    let mut m = b.actors[like].renewed();
    m.resize_golem(size);
    spawn_enemy(b, m, tile)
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
