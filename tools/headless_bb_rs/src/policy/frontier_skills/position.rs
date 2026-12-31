//! Short moves that set up a specific second action. Reserve both costs;
//! never assume the destination grants a free attack or pick an illegal
//! charge through a blocked lane.
use super::*;
use crate::combat::mammoth::Stop;
use crate::hex::{compute_reachable, ReachGrid};
use crate::policy::MOVE_ENGAGE_KIND;

pub(crate) fn role(a: &FlatActor) -> bool {
    a.front.has_actions
        && a.front
            .has(MAMMOTH | ROCK | SCAR | REAVER | CHANTER | SHAMAN)
}

fn unsafe_tile(b: &FlatBattleState, uid: usize, t: i16) -> bool {
    let a = &b.actors[uid];
    (a.effects2 & EFF2_IMM_FIRE == 0 && b.fire_tile_turns[t as usize] > 0)
        || !a.is_undead()
            && b.miasma
                .iter()
                .any(|&(tile, _, exempt)| tile == t && exempt != i16::from(a.faction))
        || (!a.front.has(BOG) && !a.mount.bog_tolerance && b.field.muddy(t, b.round))
}

fn enemies(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = usize> + '_ {
    (0..b.n_actors).filter(move |&i| hostile(b, uid, i) && b.actors[i].morale != MORALE_FLEEING)
}
fn back(t: &FlatActor) -> bool {
    t.is_ranged() || t.flags & FL_HVT_CASTER != 0
}

fn chanter_value(b: &FlatBattleState, uid: usize, at: i16, spell: Option<Move>) -> i32 {
    let a = &b.actors[uid];
    let (mut worst, mut gain, mut nearest) = (0, 0, 99);
    for fi in enemies(b, uid) {
        let f = &b.actors[fi];
        let d = b.map.tile_dist(at, f.tile);
        nearest = nearest.min(d);
        if !f.is_airborne() && !f.is_stunned() && d <= 3 {
            worst += (4 - d) * if f.is_turn_done == 0 { 17 } else { 9 };
        }
        if spell.is_some_and(|m| (m.min..=m.max).contains(&d))
            && b.can_pinpoint(uid, at, fi)
            && f.elem.immune & (1 << NECRO) == 0
        {
            gain = gain.max(85 + 36 * i32::from(f.hp <= 22) + 15 * i32::from(back(f)));
        }
    }
    let cover = b.actors[..b.n_actors]
        .iter()
        .filter(|u| {
            u.side == a.side
                && u.tile != a.tile
                && u.alive_on_map()
                && !u.is_airborne()
                && !u.is_ranged()
                && u.morale != MORALE_FLEEING
                && b.map.tile_dist(u.tile, at) <= 2
                && enemies(b, uid).any(|i| {
                    b.map.tile_dist(u.tile, b.actors[i].tile)
                        < b.map.tile_dist(at, b.actors[i].tile)
                })
        })
        .take(2)
        .count() as i32;
    gain + cover * 14 - worst - (nearest - 4).max(0) * 20 + i32::from(b.map.levels[at as usize]) * 4
}

// The screen behavior spends at most two steps and leaves a usable gaze in reserve.
fn shaman_value(b: &FlatBattleState, uid: usize, at: i16) -> i32 {
    let a = &b.actors[uid];
    let (mut nearest, mut pressure) = (99, 0);
    for fi in enemies(b, uid) {
        let foe = &b.actors[fi];
        let d = b.map.tile_dist(at, foe.tile);
        nearest = nearest.min(d);
        pressure += i32::from(d <= 3 && foe.is_turn_done == 0);
    }
    let guards = b.actors[..b.n_actors]
        .iter()
        .filter(|u| {
            u.side == a.side
                && u.tile != a.tile
                && u.alive_on_map()
                && !u.is_airborne()
                && !u.is_ranged()
                && b.map.tile_dist(at, u.tile) <= 2
        })
        .take(2)
        .count() as i32;
    -140 * (5 - nearest).max(0) - 100 * (nearest - 6).max(0) - 50 * pressure
        + 36 * guards
        + 12 * i32::from(b.map.levels[at as usize])
}

fn staging(b: &FlatBattleState, uid: usize, grid: &ReachGrid) -> Option<(i32, i16)> {
    let a = &b.actors[uid];
    let reaver = a.mount.riding && a.front.has(REAVER);
    let chanter = a.front.has(CHANTER);
    let shaman = a.front.has(SHAMAN);
    if !role(a)
        || !a.alive_on_map()
        || a.is_stunned()
        || a.is_sleeping()
        || a.is_rooted()
        || a.morale == MORALE_FLEEING
        || a.is_airborne()
        || a.is_swallowed()
        || a.ap < 2
        || zoc_count_at_layer(b, a.tile, a.side, false) > 0
        || enemies(b, uid).next().is_none()
    {
        return None;
    }
    let mut spell = None;
    let mut hook = None;
    let mut rush = None;
    if shaman {
        let slot = a.find_skill_slot_idx(OrcShamanTotemGaze as u8)?;
        spell = able(b, uid, slot);
        if a.ap - spell.map_or(0, |m| m.ap) < 2 {
            return None;
        }
    } else if chanter {
        let slot = a.find_skill_slot_idx(OrcScarBoneShard as u8)?;
        spell = able(b, uid, slot);
        if spell.is_some_and(|m| {
            enemies(b, uid).any(|f| targets(b, uid, m, b.actors[f].tile, f as i16).is_some())
        }) {
            return None;
        }
    } else if reaver {
        let slot = a.find_skill_slot_idx(OrcReaverHookSlash as u8)?;
        if a.ap < 5
            || a.front.locked[slot] > 0
            || a.disarm_turns > 0
            || a.is_ranged()
            || a.pri_is_wep == 0
            || enemies(b, uid).any(|i| {
                !b.actors[i].is_airborne() && b.map.tile_dist(a.tile, b.actors[i].tile) <= 2
            })
        {
            return None;
        }
        hook = Some(slot);
    } else {
        if a.mount.riding || a.ap < 6 {
            return None;
        }
        let mv = [MammothWildCharge, RockUnholdShoulderRam, OrcScarPounce]
            .into_iter()
            .find_map(|id| able(b, uid, a.find_skill_slot_idx(id as u8)?))?;
        if enemies(b, uid).any(|f| {
            let t = &b.actors[f];
            !t.is_airborne()
                && (b.map.tile_dist(a.tile, t.tile) <= 1
                    || targets(b, uid, mv, t.tile, f as i16).is_some())
        }) {
            return None;
        }
        rush = Some(mv);
    }
    let start = if shaman {
        shaman_value(b, uid, a.tile)
    } else if chanter {
        chanter_value(b, uid, a.tile, spell)
    } else {
        0
    };
    let mut best = None;
    let mut offer = |gain: i32, dest| {
        if best.is_none_or(|(w, _)| gain > w) {
            best = Some((gain, dest))
        }
    };
    for &dest in &grid.reachable[..grid.n_reach] {
        let t = dest as usize;
        let (steps, ap, fat) = (grid.best_steps[t], grid.best_ap[t], grid.best_fat[t]);
        if steps < 1
            || steps > if reaver { 3 } else { 2 }
            || ap > a.ap
            || unsafe_tile(b, uid, dest)
            || zoc_count_at_layer(b, dest, a.side, false) > 0
        {
            continue;
        }
        if shaman {
            let reserve = spell.map_or(0, |m| m.ap);
            if ap + reserve > a.ap
                || !a.can_afford_skill_fat(
                    (if a.mount.riding { 0 } else { fat }) + if reserve > 0 { 20 } else { 0 },
                )
            {
                continue;
            }
            let gain = shaman_value(b, uid, dest) - start - 8 * i32::from(ap);
            if gain > 50 {
                offer(110 + gain, dest);
            }
            continue;
        }
        if chanter {
            if spell.is_some_and(|m| m.ap + ap > a.ap || !a.can_afford_skill_fat(fat + m.fat)) {
                continue;
            }
            let gain = chanter_value(b, uid, dest, spell) - start - 3 * i32::from(ap);
            if gain > 6 {
                offer(137 + gain, dest);
            }
            continue;
        }
        if let Some(si) = hook {
            if steps < 2 || b.map.tile_dist(a.tile, dest) < 2 {
                continue;
            }
            let mut after = *a;
            if a.perks & PERK_VIGOROUS_ASSAULT != 0 {
                after.va_tiles = after.va_tiles.saturating_add(steps as u8);
            }
            let (cost, tired) = after.blow_cost(si);
            if ap + cost > a.ap || !a.can_afford_skill_fat(tired) {
                continue;
            }
            let mut allies = 0;
            let mut pressure = 0;
            for (i, o) in b.actors[..b.n_actors].iter().enumerate() {
                if i == uid
                    || !o.alive_on_map()
                    || o.is_airborne()
                    || b.map.tile_dist(o.tile, dest) > 2
                {
                    continue;
                }
                if o.side == a.side {
                    allies += 1;
                } else if !o.is_stunned() && o.morale != MORALE_FLEEING && b.tracks_foe(uid, i) {
                    pressure += if o.is_turn_done == 0 { 2 } else { 1 };
                }
            }
            if pressure >= 5 && allies == 0 {
                continue;
            }
            for fi in enemies(b, uid) {
                let f = &b.actors[fi];
                if f.is_airborne()
                    || b.map.tile_dist(dest, f.tile) != 2
                    || (b.map.levels[f.tile as usize] - b.map.levels[t]).abs() > 1
                {
                    continue;
                }
                let score = 181 + allies.min(2) * 14 - pressure * 12 - i32::from(ap) * 4
                    + i32::from(b.map.levels[t] - b.map.levels[a.tile as usize]) * 8
                    + 32 * i32::from(back(f))
                    + 36 * i32::from(f.hp <= 50)
                    + 25 * i32::from(zoc_count_at_layer(b, f.tile, f.side, false) > 0);
                offer(score, dest);
            }
            continue;
        }
        let Some(mv) = rush else {
            continue;
        };
        if ap + mv.ap > a.ap || !a.can_afford_skill_fat(fat + mv.fat) {
            continue;
        }
        for fi in enemies(b, uid) {
            let f = &b.actors[fi];
            let dist = b.map.tile_dist(dest, f.tile);
            if f.is_airborne()
                || !(2..=mv.max).contains(&dist)
                || dist >= b.map.tile_dist(a.tile, f.tile)
                || (b.map.levels[t] - b.map.levels[f.tile as usize]).abs() > 1
            {
                continue;
            }
            let Some(end) = rush_landing(b, uid, dest, f.tile, mv.id == OrcScarPounce) else {
                continue;
            };
            if unsafe_tile(b, uid, end) {
                continue;
            }
            let mut pressure = 0;
            let mut brace = false;
            for j in enemies(b, uid) {
                let e = &b.actors[j];
                if e.is_airborne() || e.is_stunned() || b.map.tile_dist(end, e.tile) != 1 {
                    continue;
                }
                brace |= e.effects & EFF_SPEARWALL != 0;
                pressure += 1;
            }
            if brace || pressure >= 3 && (mv.id == OrcScarPounce || a.hp_pct() < 0.5) {
                continue;
            }
            let mut score =
                187 + i32::from(b.map.levels[t]) * 3 - i32::from(ap) * 6 - 12 * pressure
                    + 49 * i32::from(back(f))
                    + 14 * i32::from(f.is_turn_done == 0)
                    + 31 * i32::from(f.hp < 45);
            if mv.id == MammothWildCharge {
                match combat::mammoth::line(b, uid, fi, end, true).stop {
                    Stop::Actor(blocking) if b.actors[blocking].side == a.side => continue,
                    Stop::Wall | Stop::Actor(_) => score += 50,
                    _ => {}
                }
            }
            offer(score, dest);
        }
    }
    best
}

pub(crate) fn candidate(
    b: &FlatBattleState,
    uid: usize,
    grid: &ReachGrid,
) -> Option<CandidateAction> {
    let (score, tile) = staging(b, uid, grid)?;
    Some(CandidateAction::new(
        MOVE_ENGAGE_KIND,
        tile,
        -1,
        (40 + score / 3).clamp(40, 112) as i16,
    ))
}

pub(crate) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !role(a)
        || a.ap < 2
        || a.is_airborne()
        || a.is_rooted()
        || a.morale == MORALE_FLEEING
        || zoc_count_at_layer(b, a.tile, a.side, false) > 0
    {
        return None;
    }
    let grid = compute_reachable(b, uid, a.ap);
    let (_, t) = staging(b, uid, &grid)?;
    walk_along(b, uid, t, &grid).then_some(1)
}
