//! Own AI of the company's undead: raised men, summoned skeletons and the champion pet
//! (`formation_ai.nut`, `champion_ai.nut`, `pale_formation_move.nut`, `pale_undead_wait.nut`, `pale_champion_rotation.nut`).
//!
//! The player does not steer them, so the search must not choose for them. What is not written here (skills, marching,
//! plain fighting) they share with the enemies of their kind. Not copied: holding a ridge, falling back at the opening,
//! and the memory of foes lost in the fog, which depend on plans the client keeps to itself.

use super::moves;
use super::strike::{hurt, in_reach, target_value, Hurt};
use super::undead::ranks::swap_places;
use crate::combat::{execute_attack, walk_along, AttackProfile};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

const ROTATION_AP: i16 = 3;
/// `::Const.Faction.PlayerAnimals`.
const PLAYER_ANIMALS: u8 = 2;

fn is_brother(b: &FlatBattleState, uid: usize) -> bool {
    b.actor_is_player_controlled(uid) && b.actors[uid].alive_on_map()
}

fn foes(b: &FlatBattleState, side: u8) -> impl Iterator<Item = usize> + '_ {
    (0..b.n_actors).filter(move |&i| b.actors[i].side != side && b.actors[i].alive_on_map() && !b.actors[i].non_combatant())
}

/// The necromancer he belongs to, or else the head of the company.
fn master(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let own = usize::try_from(b.actors[uid].master_uid).ok();
    own.filter(|&m| m != uid && m < b.n_actors && b.actors[m].alive_on_map() && b.actors[m].side == b.actors[uid].side)
        .or_else(|| (0..b.n_actors).find(|&i| is_brother(b, i) && b.actors[i].is_pale_chief()))
}

fn zones(b: &FlatBattleState, uid: usize) -> i32 {
    zoc_count_at(b, b.actors[uid].tile, b.actors[uid].side) as i32
}

/// `S.formationGroup`: the brother with the most others within three tiles, and everybody around him.
struct Line {
    anchor: i16,
    tiles: Vec<i16>,
}

fn line(b: &FlatBattleState) -> Option<Line> {
    let all: Vec<i16> = (0..b.n_actors).filter(|&i| is_brother(b, i)).map(|i| b.actors[i].tile).collect();
    let near = |t: i16| all.iter().filter(|&&o| b.map.tile_dist(t, o) <= 3).count();
    let total = |t: i16| all.iter().map(|&o| b.map.tile_dist(t, o)).sum::<i32>();
    let anchor = all.iter().copied().max_by_key(|&t| (near(t), -total(t)))?;
    Some(Line { anchor, tiles: all.into_iter().filter(|&t| b.map.tile_dist(anchor, t) <= 3).collect() })
}

/// `S.noteFormationContact`: a foe stands beside a brother, or beside undead of ours close to the line.
fn note_contact(b: &mut FlatBattleState, line: &Line) {
    b.company_contact = (0..b.n_actors).any(|i| {
        let a = &b.actors[i];
        a.side == 0 && a.alive_on_map()
            && (is_brother(b, i) || a.flags & FL_UNDEAD != 0 && b.map.tile_dist(a.tile, line.anchor) <= 6)
            && is_beside_foe(b, i)
    });
}

fn is_beside_foe(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    foes(b, a.side).any(|f| {
        let t = b.actors[f].tile;
        b.map.tile_dist(a.tile, t) == 1 && (b.map.levels[a.tile as usize] - b.map.levels[t as usize]).abs() <= 1
    })
}

pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let role = b.actors[uid].ally_role;
    if role == AllyRole::None || !b.is_ai_ally(uid) {
        return None;
    }
    if waits_for_master(b, uid) {
        return Some(2);
    }
    if role != AllyRole::Raised && rescue(b, uid) {
        return Some(1);
    }
    let line = line(b);
    if let Some(line) = line.filter(|_| role != AllyRole::Raised) {
        if !b.company_contact {
            note_contact(b, &line);
        }
        let engaged = is_beside_foe(b, uid);
        if !b.company_contact && !engaged && !(role == AllyRole::Champion && prey_is_screened(b, uid)) {
            return hold_line(b, uid, &line);
        }
    }
    close_in(b, uid).then_some(1)
}

/// `pale_undead_wait`: the champion lets his master act first, for the possession and infusion he gets from him.
fn waits_for_master(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.ally_role != AllyRole::Champion || a.ap < a.dynamic_ap_max() || !moves::can_wait(b, uid) || zones(b, uid) > 0
        || foes(b, a.side).any(|f| b.actors[f].morale != MORALE_FLEEING && b.map.tile_dist(a.tile, b.actors[f].tile) < 4)
    {
        return false;
    }
    let Some(m) = master(b, uid) else { return false };
    let chief = &b.actors[m];
    let has = |ssid: u8| chief.has_skill_slot(ssid) && !chief.is_live_slot_root_unusable(ssid);
    let near = b.map.tile_dist(a.tile, chief.tile);
    // The other oath, with a mortal pet, bursts corpses.
    !chief.has_skill_slot(SSID_CORPSE_EXPLOSION) && chief.is_turn_done == 0 && chief.ap >= 3 && !chief.is_stunned()
        && b.turn_queue[b.tq_head..b.tq_tail].contains(&(m as u16))
        && a.exploit_mask == 0 && a.bleed_stacks == 0 && a.combo_active == 0
        && !crate::policy::frontier_skills::exposure::harmful_ground(b, a, a.tile)
        && chief.morale != MORALE_FLEEING && zones(b, m) == 0
        && (a.possessed_turns == 0 && has(SSID_POSSESS_UNDEAD) && near <= slot_range(chief, SSID_POSSESS_UNDEAD) + 1
            || a.infusion_turns == 0 && has(SSID_NECRO_INFUSION) && near <= slot_range(chief, SSID_NECRO_INFUSION) + 1
                && (b.round <= 3 || a.hp_pct() <= 0.60))
}

fn slot_range(a: &FlatActor, ssid: u8) -> i32 {
    a.find_skill_slot_idx(ssid).map_or(0, |i| a.slot_range_by_idx(i, 1, 6).1)
}

/// `pale_champion_rotation`: changes places with the master, or with a frail friend, in the grip of a foe.
/// Its third use, to break through past a summon, is left out.
fn rescue(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let Some(slot) = a.find_skill_slot_idx(SSID_ROTATION) else { return false };
    let (ap, fat) = a.slot_ap_fat_by_idx(slot);
    if a.last_rot_partner_uid >= 0 || a.is_rooted() || a.is_live_slot_idx_root_unusable(slot) || a.ap < ap.max(ROTATION_AP)
        || !a.can_afford_skill_fat(fat)
    {
        return false;
    }
    let champion = a.ally_role == AllyRole::Champion;
    let (mine, chief) = (zones(b, uid), master(b, uid));
    let walled = a.effects & EFF_SHIELDWALL != 0;
    let mut best: Option<(f32, usize)> = None;
    for &t in &b.map.neighbors[a.tile as usize] {
        let Some(i) = usize::try_from(t).ok().and_then(|t| usize::try_from(b.occ_actor[t]).ok()) else { continue };
        let o = &b.actors[i];
        if o.side != a.side || !o.alive_on_map() || o.is_rooted() || o.is_stunned() || o.is_immobile_mortar()
            || (b.map.levels[a.tile as usize] - b.map.levels[t as usize]).abs() > 1
        {
            continue;
        }
        let (theirs, hp) = (zones(b, i), o.hp_pct());
        if theirs == 0 {
            continue;
        }
        let score = if Some(i) == chief && (if champion { mine < theirs } else { mine == 0 }) {
            1400.0 + theirs as f32 * 100.0 + (1.0 - hp) * 200.0
        } else {
            let frail = o.is_ranged() || o.flags & FL_HVT_CASTER != 0;
            let long = !o.has_shield() && o.pri_max_r >= 2;
            let holds = o.effects & (EFF_SHIELDWALL | EFF_SPEARWALL) != 0 && hp >= 0.35;
            if walled || holds || b.fire_tile_turns[t as usize] > 0 || !is_brother(b, i) {
                continue;
            }
            let fit = if champion {
                (frail || long || hp < 0.55) && (if long { mine == 0 } else { mine < theirs })
                    && a.hp_pct() >= (if frail || long { 0.45 } else { hp + 0.10 })
            } else {
                mine == 0 && (frail || long || !o.has_shield() && o.flags & FL_UNDEAD == 0 && hp <= 0.45 && theirs >= 2)
            };
            if !fit {
                continue;
            }
            (if frail { 980.0 } else if long { 940.0 } else { 880.0 }) + (1.0 - hp) * 260.0 + (theirs - mine) as f32 * 80.0
        };
        if best.is_none_or(|x| score > x.0) {
            best = Some((score, i));
        }
    }
    best.is_some_and(|(_, friend)| swap_places(b, uid, friend))
}

/// How far `tile` lies ahead of the line, seen from the foe for whom that is most (`S.formationLead`).
fn lead(b: &FlatBattleState, line: &Line, side: u8, tile: i16) -> i32 {
    foes(b, side).map(|f| {
        let t = b.actors[f].tile;
        line.tiles.iter().map(|&o| b.map.tile_dist(o, t)).min().unwrap_or(99) - b.map.tile_dist(tile, t)
    }).max().unwrap_or(0).max(0)
}

/// `S.isSafeChampionStep`.
fn is_safe(b: &FlatBattleState, uid: usize, tile: i16, most_zones: i32) -> bool {
    let (a, t) = (&b.actors[uid], tile as usize);
    (b.map.bad_terrain[t] == 0 || b.map.bad_terrain[a.tile as usize] != 0) && b.fire_tile_turns[t] == 0
        && zoc_count_at(b, tile, a.side) as i32 <= most_zones
        && !foes(b, a.side).any(|f| b.actors[f].effects & EFF_SPEARWALL != 0 && b.map.tile_dist(tile, b.actors[f].tile) == 1)
}

/// Before the lines meet they stay with the brothers, the summoned a step or two ahead of them, and strike only at whoever
/// comes to them. `None` leaves an archer with somebody in range to the ordinary policy.
fn hold_line(b: &mut FlatBattleState, uid: usize, line: &Line) -> Option<u8> {
    if let Some(next) = regroup(b, uid, line) {
        let reach = compute_reachable(b, uid, b.actors[uid].ap);
        if reach.best_steps[next as usize] == 1 && walk_along(b, uid, next, &reach) {
            return Some(1);
        }
    }
    let a = &b.actors[uid];
    if a.is_ranged() && foes(b, a.side).any(|f| b.map.tile_dist(a.tile, b.actors[f].tile) <= i32::from(a.pri_max_r)) {
        return None;
    }
    Some(moves::idle(b, uid))
}

/// `pale_formation_move.regroup`: the next step on the way to a place in the line.
fn regroup(b: &FlatBattleState, uid: usize, line: &Line) -> Option<i16> {
    let a = &b.actors[uid];
    let champion = a.ally_role == AllyRole::Champion;
    let shooters = foes(b, a.side).filter(|&f| b.actors[f].is_ranged()).count();
    let most = if champion { 0 } else if shooters >= 3 { 2 } else { 1 };
    let ahead = lead(b, line, a.side, a.tile);
    let nearest = line.tiles.iter().map(|&t| b.map.tile_dist(t, a.tile)).min().unwrap_or(0);
    if ahead <= most && nearest <= 2 && b.map.tile_dist(a.tile, line.anchor) <= 3 && (champion || ahead >= 1) {
        return None;
    }
    let mut places: Vec<(f32, i16)> = Vec::new();
    for &o in &line.tiles {
        for &t in &b.map.neighbors[o as usize] {
            if t < 0 || b.occ_actor[t as usize] >= 0 || b.map.static_blocked[t as usize] != 0 || places.iter().any(|p| p.1 == t) {
                continue;
            }
            let there = lead(b, line, a.side, t);
            if there <= most && is_safe(b, uid, t, 0) {
                let screen = if champion { 0.0 } else { 2.4 * there as f32 };
                places.push((b.map.tile_dist(a.tile, t) as f32 + 0.75 * b.map.tile_dist(t, line.anchor) as f32 - screen, t));
            }
        }
    }
    places.sort_by(|x, y| x.0.total_cmp(&y.0).then(x.1.cmp(&y.1)));
    // Only a few places are tried, the live AI goes through all of them.
    places.iter().take(4).find_map(|&(_, goal)| {
        let first = first_step(b, uid, goal)?;
        (lead(b, line, a.side, first) <= ahead.max(most) && is_safe(b, uid, first, 0)).then_some(first)
    })
}

/// The first tile of the shortest way to `goal`.
fn first_step(b: &FlatBattleState, uid: usize, goal: i16) -> Option<i16> {
    let a = &b.actors[uid];
    let climbs = |x: usize, y: usize| (b.map.levels[x] - b.map.levels[y]).abs() <= a.climb();
    let mut seen = [false; MAX_TILES];
    let mut queue = vec![goal as usize];
    seen[goal as usize] = true;
    let mut head = 0;
    while head < queue.len() {
        let u = queue[head];
        head += 1;
        for &t in &b.map.neighbors[u] {
            let Ok(t) = usize::try_from(t) else { continue };
            if t == a.tile as usize && climbs(t, u) {
                return Some(u as i16);
            }
            if !seen[t] && b.map.static_blocked[t] == 0 && b.occ_actor[t] < 0 && climbs(t, u) {
                seen[t] = true;
                queue.push(t);
            }
        }
    }
    None
}

/// The champion does not hold back from a foe he can step up to and strike, if a summon or a shield is at the foe already.
fn prey_is_screened(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let p = AttackProfile::primary_of(a);
    let range = i32::from((a.ap - p.ap_cost).max(0) / 2) + p.max_r;
    foes(b, a.side).any(|f| {
        let t = &b.actors[f];
        t.morale != MORALE_FLEEING && b.map.tile_dist(a.tile, t.tile) <= range
            && (0..b.n_actors).any(|i| {
                let o = &b.actors[i];
                i != uid && o.side == a.side && o.alive_on_map() && b.map.tile_dist(o.tile, t.tile) <= 2
                    && (b.is_ai_ally(i) || is_brother(b, i) && o.has_shield())
            })
    })
}

/// `S.undeadTargetPriority` and `S.championAttackScore`: by how much a foe is worth more, or less, than to others.
/// The foe's average threat to the whole squad and the squire of a living knight do not enter.
fn eagerness(b: &FlatBattleState, uid: usize, foe: usize, blow: &Hurt) -> f32 {
    let (a, t) = (&b.actors[uid], &b.actors[foe]);
    let champion = a.ally_role == AllyRole::Champion;
    let hit = blow.hit * 100.0;
    let hp = t.hp_pct();
    let soon = t.is_turn_done == 0 && b.turn_queue[b.tq_head..b.tq_tail].iter().take(3).any(|&u| usize::from(u) == foe);
    let mut bonus = if t.effects & EFF_PALE_PREY != 0 { 0.85f32 } else { 0.0 };
    if t.morale == MORALE_FLEEING {
        bonus = 0.0;
    } else if t.is_stunned() || t.is_sleeping() {
        bonus *= 0.5;
    } else {
        if let Some(m) = master(b, uid).filter(|&m| m != uid) {
            let chief = &b.actors[m];
            let level = (b.map.levels[t.tile as usize] - b.map.levels[chief.tile as usize]).abs() <= 1;
            let urgent = |hurt: bool, high: [f32; 2], low: [f32; 2]| (if hurt { high } else { low })[usize::from(!champion)];
            bonus = bonus.max(match b.map.tile_dist(t.tile, chief.tile) {
                1 if level => urgent(chief.hp_pct() <= 0.75 || zones(b, m) >= 2, [3.8, 2.6], [2.8, 2.0]),
                2 if level => urgent(chief.hp_pct() <= 0.65, [1.85, 1.45], [1.30, 1.10]),
                3 if zones(b, foe) == 0 => urgent(false, [1.25, 1.05], [1.25, 1.05]),
                _ => 0.0,
            });
        }
        let raises = [SSID_RAISE_UNDEAD, SSID_HORROR, SSID_MIASMA].iter().any(|&s| t.has_skill_slot(s));
        let heavy = !t.has_shield() && (t.berserk_rage_stacks > 0 || t.is_2h());
        bonus = bonus.max(if raises { 1.85 } else if t.flags & FL_HVT_CASTER != 0 { 1.50 } else if heavy && t.berserk_rage_stacks > 0 { 1.15 }
            else if t.is_ranged() { 0.85 } else if heavy { 0.82 } else { 0.0 });
        if (0..b.n_actors).any(|i| is_brother(b, i) && b.actors[i].is_ranged() && b.map.tile_dist(b.actors[i].tile, t.tile) <= 1) {
            bonus = bonus.max(0.90);
        }
        bonus += if soon { 0.30 } else { 0.0 } + if hp <= 0.5 { (0.55 - hp) * 0.95 } else { 0.0 }
            + if t.body_arm_max > 30 && t.body_arm <= 10 { 0.25 } else { 0.0 };
    }
    let lethal = hit >= 40.0 && blow.raw >= f32::from(t.hp);
    if lethal {
        bonus = bonus.max(if t.morale == MORALE_FLEEING { 0.15 } else { 1.05 });
    }
    bonus *= (if bonus > 1.0 { (hit - 20.0) / 15.0 } else { (hit - 25.0) / 25.0 }).clamp(0.0, 1.0);
    if t.effects & EFF_RIPOSTE != 0 && !lethal && b.map.tile_dist(a.tile, t.tile) == 1 {
        bonus -= (if a.hp_pct() < 0.45 { 0.65 } else { 0.35 }) * (1.0 - blow.hit);
    }
    if lethal && t.is_turn_done == 0 {
        bonus += if soon { 0.35 } else { 0.20 };
    }
    let mult = (1.0 + bonus).max(0.20);
    if lethal || bonus >= 2.5 {
        mult
    } else if hit < 35.0 || hit < 55.0 && t.effects & EFF_SHIELDWALL != 0 {
        mult * 0.45
    } else if t.body_arm >= 200 && t.has_shield() && hit < 65.0 {
        mult * 0.72
    } else {
        mult
    }
}

/// The plain attack goes to the foe worth most to him; false if this is none of the company's undead or nobody is in reach.
pub(super) fn strike(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.ally_role == AllyRole::None || !b.is_ai_ally(uid) || a.is_ranged() {
        return false;
    }
    let p = AttackProfile::primary_of(a);
    if a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
        return false;
    }
    let target = foes(b, a.side).filter(|&f| in_reach(b, a.tile, b.actors[f].tile, &p)).map(|f| {
        let blow = hurt(b, uid, f, &p);
        (target_value(b, f, &blow) * eagerness(b, uid, f, &blow), f)
    }).max_by(|x, y| x.0.total_cmp(&y.0));
    target.is_some_and(|(_, f)| execute_attack(b, uid, f, &p))
}

/// `S.planChampionEngagement`: a step or two to a tile from where he can strike in the same turn.
fn close_in(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let p = AttackProfile::primary_of(a);
    let spare = a.ap - p.ap_cost;
    if a.is_ranged() || a.pri_ap == 0 || a.dmg_max <= 0 || spare < 2 || a.is_rooted() || zones(b, uid) > 0
        || foes(b, a.side).any(|f| in_reach(b, a.tile, b.actors[f].tile, &p))
    {
        return false;
    }
    let champion = a.ally_role == AllyRole::Champion;
    let boosted = champion && a.possessed_turns > 0 && a.infusion_turns > 0;
    let most_zones = if boosted { 2 } else if champion { 1 } else { 3 };
    let most_steps: i8 = if boosted && spare >= 6 { 3 } else { 2 };
    let chief = master(b, uid);
    let guards = chief.is_some_and(|m| zones(b, m) > 0);
    let reach = compute_reachable(b, uid, spare);
    let tiles: Vec<i16> = reach.reachable[..reach.n_reach.min(reach.reachable.len())].iter().copied()
        .filter(|&t| t != a.tile && reach.best_steps[t as usize] <= most_steps && is_safe(b, uid, t, most_zones)).collect();
    let mut best: Option<(f32, i16)> = None;
    for f in foes(b, a.side) {
        let t = &b.actors[f];
        if t.morale == MORALE_FLEEING || b.map.tile_dist(a.tile, t.tile) > p.max_r + i32::from(most_steps) {
            continue;
        }
        let blow = hurt(b, uid, f, &p);
        if blow.hit < (if champion { 0.35 } else { 0.25 }) {
            continue;
        }
        let worth = target_value(b, f, &blow) * eagerness(b, uid, f, &blow);
        let soft = t.is_ranged() || t.flags & FL_HVT_CASTER != 0 || t.skills & SK_RALLY != 0;
        for &tile in tiles.iter().filter(|&&x| in_reach(b, x, t.tile, &p)) {
            let mut value = worth / (1.0 + 0.15 * f32::from(reach.best_ap[tile as usize]));
            if b.map.levels[tile as usize] < b.map.levels[t.tile as usize] {
                value *= 0.85;
            }
            let backed = b.map.neighbors[tile as usize].iter().filter(|&&n| n >= 0).any(|&n| {
                let o = b.occ_actor[n as usize];
                o >= 0 && o as usize != uid && b.actors[o as usize].side == a.side && b.actors[o as usize].has_zoc()
            });
            if backed {
                value *= 1.15;
            }
            if !champion {
                let zones = zoc_count_at(b, tile, a.side);
                let near_master = chief.is_some_and(|m| b.map.tile_dist(t.tile, b.actors[m].tile) <= 3);
                value *= if soft { 1.60 } else { 1.0 } * if near_master { 1.50 } else { 1.0 };
                value *= match (p.max_r >= 2 && !a.has_shield(), zones) {
                    (true, 0) => 1.35,
                    (true, _) => 0.55,
                    (false, 2..) => 1.25,
                    _ => 1.0,
                };
            }
            if let Some(m) = chief.filter(|_| guards) {
                let home = b.actors[m].tile;
                value *= if b.map.tile_dist(tile, home) > b.map.tile_dist(a.tile, home) { 0.55 } else { 1.0 };
            }
            if best.is_none_or(|x| value > x.0) {
                best = Some((value, tile));
            }
        }
    }
    best.is_some_and(|(_, tile)| walk_along(b, uid, tile, &reach))
}

/// Pets and raised men who reach nobody go for the enemy. Their agents do not prefer to wait (`PreferWait`), as those of many
/// enemies do, from whom the model has learned to.
pub(super) fn advance(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !b.is_ai_ally(uid) || a.faction != PLAYER_ANIMALS || a.is_ranged() || a.flags & FL_HVT_CASTER != 0 || a.mount.riding
        || a.acted_this_turn() || a.is_rooted() || zones(b, uid) > 0
        || foes(b, a.side).any(|f| b.map.tile_dist(a.tile, b.actors[f].tile) <= i32::from(a.pri_max_r).max(1))
    {
        return None;
    }
    moves::walk(b, uid).then_some(1)
}

/// `ai_defend_shieldwall` of the company's undead: no wall while a blow is the better use of the turn.
pub(crate) fn wall_is_idle(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.ally_role == AllyRole::None || !b.is_ai_ally(uid) {
        return false;
    }
    let champion = a.ally_role == AllyRole::Champion;
    let within = |d: i32| foes(b, a.side).filter(|&f| {
        let t = &b.actors[f];
        t.morale != MORALE_FLEEING && !t.is_stunned() && !t.is_ranged() && b.map.tile_dist(a.tile, t.tile) <= d
    }).count();
    let active = foes(b, a.side).filter(|&f| b.actors[f].morale != MORALE_FLEEING).count();
    let hp = a.hp_pct();
    let eased = active <= 3 && hp >= 0.50;
    match within(1) {
        0 => champion || eased || within(2) < 2,
        1 if hp > (if champion { 0.42 } else { 0.45 }) => true,
        _ if champion => hp >= (if active <= 4 { 0.32 } else { 0.42 }) && a.ap >= i16::from(a.pri_ap),
        _ => eased,
    }
}
