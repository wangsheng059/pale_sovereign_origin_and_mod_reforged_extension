//! Necromancers and draugr shamans: `ai_raise_undead`, `ai_possess_undead` and `ai_rf_ancestral_summons`.

use super::{foes_of, ready};
use crate::combat::pay;
use crate::hex::zoc_count_at;
use crate::policy::{execute_possess_skill, execute_raise_undead_skill};
use crate::state::*;

/// `RaiseUndeadMaxDanger` and `PossessUndeadMaxDanger`.
const MAX_DANGER: f32 = 3.0;
/// Share of a turn a man needs to walk a tile (2 of 9 points).
const TURN_PER_TILE: f32 = 0.22;
const MAGNITUDE_RANGE: i32 = 5;

/// How many foes are about to be upon the unit, the closer the more.
fn danger(b: &FlatBattleState, uid: usize) -> f32 {
    foes_of(b, uid).filter(|&foe| !b.actors[foe].is_ranged())
        .map(|foe| (1.0 - (b.map.tile_dist(b.actors[uid].tile, b.actors[foe].tile) - 1) as f32 * TURN_PER_TILE).max(0.0))
        .sum()
}

/// Whether an enemy necromancer or shaman gets to work: not in a melee, and not with three men closing in. The player's
/// own, and both sides of a mirror battle, decide for themselves.
pub fn can_raise_in_peace(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    !b.has_own_ai(uid) || b.is_mirror || a.is_chief() || zoc_count_at(b, a.tile, a.side) == 0 && danger(b, uid) < MAX_DANGER
}

/// What it is worth to have somebody rise at `tile`: close to many foes, best next to one nobody holds.
fn spot_value(b: &FlatBattleState, uid: usize, tile: i16, in_danger: bool) -> f32 {
    let far = b.map.tile_dist(b.actors[uid].tile, tile);
    let close = far <= 2;
    let mut value = 1.0;
    let mut touched = false;
    for foe in foes_of(b, uid) {
        let gap = b.map.tile_dist(tile, b.actors[foe].tile);
        value += 2.0 * (1.0 - gap as f32 / (MAGNITUDE_RANGE + 1) as f32).max(0.0);
        if gap == 1 {
            touched = true;
            if zoc_count_at(b, b.actors[foe].tile, b.actors[foe].side) == 0 {
                value += if close { 8.0 } else { 3.0 };
            }
        }
    }
    value + if !touched { 0.0 } else if close { 4.0 } else { 1.0 } - if in_danger { 2.0 * far as f32 } else { 0.0 }
}

/// The corpse a necromancer of the game raises next.
pub fn corpse_to_raise(b: &FlatBattleState, uid: usize) -> Option<i16> {
    let a = &b.actors[uid];
    if b.n_actors >= MAX_ACTORS || !can_raise_in_peace(b, uid) {
        return None;
    }
    let (_, _, near, far) = a.raise_terms(false);
    let in_danger = danger(b, uid) > 0.0;
    (0..b.map.n_tiles)
        .filter(|&t| b.corpse_tile[t] & (CORPSE_PRESENT | CORPSE_GUARD) == CORPSE_PRESENT && b.occ_actor[t] < 0
            && can_raise_corpse(b.corpse_raise_info(t).0,false))
        .map(|t| t as i16)
        .filter(|&t| (near..=far).contains(&b.map.tile_dist(a.tile, t)) && b.is_root_skill_tile_ok(uid, SSID_RAISE_UNDEAD, t))
        .map(|t| (spot_value(b, uid, t, in_danger), t))
        .max_by(|x, y| x.0.total_cmp(&y.0))
        .map(|(_, t)| t)
}

pub(super) fn raise(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.is_chief() || a.skills & SK_BGP_RAISE != 0 || !ready(a, slot) {
        return None;
    }
    let tile = corpse_to_raise(b, uid)?;
    execute_raise_undead_skill(b, uid, tile, false).then_some(1)
}

/// The zombie a necromancer of the game possesses next: rather one yet to act, among foes and well armed.
pub fn zombie_to_possess(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    if !can_raise_in_peace(b, uid) {
        return None;
    }
    let slot = a.find_skill_slot_idx(SSID_POSSESS_UNDEAD);
    let worth = |i: usize| {
        let z = &b.actors[i];
        let mut value = 2.0 * foes_of(b, uid)
            .map(|foe| (1.0 - b.map.tile_dist(z.tile, b.actors[foe].tile) as f32 / (MAGNITUDE_RANGE + 1) as f32).max(0.0)).sum::<f32>()
            + f32::from(z.dmg_min + z.dmg_max) * 0.05;
        // It fights those who are after the necromancer.
        if b.map.tile_dist(a.tile, z.tile) <= 2 && zoc_count_at(b, z.tile, z.side) > 0 { value *= 2.0; }
        if z.is_turn_done == 0 { value *= 1.5; }
        value
    };
    (0..b.n_actors)
        .filter(|&i| {
            let z = &b.actors[i];
            z.side == a.side && z.alive_on_map() && z.flags & FL_IS_ZOMBIE != 0 && z.possessed_turns == 0 && z.effects & EFF_POSSESSED == 0
                && !z.is_stunned() && !z.is_rooted() && b.is_root_skill_target_ok(uid, slot, SSID_POSSESS_UNDEAD, i)
        })
        .max_by(|&x, &y| worth(x).total_cmp(&worth(y)))
}

pub(super) fn possess(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    // To raise somebody comes first.
    if let Some(done) = b.actors[uid].find_skill_slot_idx(SSID_RAISE_UNDEAD).and_then(|corpses| raise(b, uid, corpses)) {
        return Some(done);
    }
    let a = &b.actors[uid];
    // One at a time: whoever holds a zombie already keeps it.
    if a.is_chief() || !ready(a, slot) || b.actors[..b.n_actors].iter().any(|z| z.possessed_turns > 0 && z.possessor == uid as i16) {
        return None;
    }
    let zombie = zombie_to_possess(b, uid).filter(|&z| foes_of(b, uid).any(|f| b.map.tile_dist(b.actors[z].tile, b.actors[f].tile) <= MAGNITUDE_RANGE))?;
    execute_possess_skill(b, uid, zombie).then_some(1)
}

fn free_beside(b: &FlatBattleState, barrow: i16) -> Vec<i16> {
    b.map.neighbors[barrow as usize].into_iter()
        .filter(|&t| t >= 0 && b.occ_actor[t as usize] < 0 && b.map.static_blocked[t as usize] == 0
            && b.map.levels[t as usize] == b.map.levels[barrow as usize])
        .collect()
}

/// The barrow a shaman opens next; `None` as well while the client says nothing about barrows.
pub fn barrow_to_open(b: &FlatBattleState, uid: usize) -> Option<i16> {
    let barrows = b.graves.barrows.as_ref()?;
    if barrows.is_empty() || b.n_actors >= MAX_ACTORS || !can_raise_in_peace(b, uid) {
        return None;
    }
    let here = b.actors[uid].tile;
    let in_danger = danger(b, uid) > 0.0;
    barrows.iter().copied()
        .filter(|&t| (b.map.levels[t as usize] - b.map.levels[here as usize]).abs() <= 4 && !free_beside(b, t).is_empty())
        .map(|t| (spot_value(b, uid, t, in_danger), t))
        .max_by(|x, y| x.0.total_cmp(&y.0))
        .map(|(_, t)| t)
}

/// `actives.rf_ancestral_summons`: a draugr steps out of a barrow, which stays empty from then on.
pub fn open_barrow(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(barrow) = barrow_to_open(b, uid) else { return false };
    let doors = free_beside(b, barrow);
    if !pay(b, uid, SSID_ANCESTRAL_SUMMONS, 5, 10) {
        return false;
    }
    if let Some(barrows) = &mut b.graves.barrows {
        barrows.retain(|&t| t != barrow);
    }
    let door = doors[b.rng.randint(0, doors.len() as i32 - 1) as usize];
    let mut draugr = match kin(b, uid) {
        Some(like) => renewed(&b.actors[like]),
        None => template(b.rng.randint(0, 2)),
    };
    let nu = b.n_actors;
    draugr.uid = nu as u16;
    draugr.side = b.actors[uid].side;
    draugr.orig_side = draugr.side;
    draugr.faction = b.actors[uid].faction;
    draugr.tile = door;
    b.actors[nu] = draugr;
    b.occ_actor[door as usize] = nu as i16;
    b.n_actors += 1;
    b.push_tq(nu as u16);
    b.refresh_dynamic_auras();
    true
}

pub(super) fn summon(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    (ready(&b.actors[uid], slot) && open_barrow(b, uid)).then_some(1)
}

/// `setupPossibleSpawns`: one of the shaman's own draugr, though not of the best kind if there are several. Each kind
/// already raised counts half.
fn kin(b: &mut FlatBattleState, uid: usize) -> Option<usize> {
    let side = b.actors[uid].side;
    let own: Vec<usize> = (0..b.n_actors).filter(|&i| {
        let o = &b.actors[i];
        o.side == side && o.talents.has(Talent::Draugr) && !o.talents.has(Talent::ShamanChant)
    }).collect();
    let xp = |i: &usize| b.actors[*i].xp_val;
    let best = own.iter().map(xp).max()?;
    let several = own.iter().any(|i| xp(i) != best);
    let choice: Vec<(usize, i32)> = own.iter().copied()
        .filter(|i| !b.actors[*i].is_summon() && (!several || xp(i) != best))
        .map(|i| {
            let raised = own.iter().filter(|j| b.actors[**j].is_summon() && xp(j) == xp(&i)).count();
            (i, 1024 >> raised.min(10))
        }).collect();
    let mut roll = b.rng.randint(1, choice.iter().map(|c| c.1).sum::<i32>().max(1));
    choice.into_iter().find(|&(_, weight)| { roll -= weight; roll <= 0 }).map(|(i, _)| i)
}

/// A comrade of the same kind, fresh from the grave.
fn renewed(like: &FlatActor) -> FlatActor {
    let mut d = *like;
    d.flags |= FL_ALIVE | FL_SUMMON;
    d.effects2 |= EFF2_NON_PLAYER_CTRL;
    (d.hp, d.body_arm, d.head_arm) = (d.hp_max, d.body_arm_max, d.head_arm_max);
    d.ap = d.ap_max;
    d.fat = 0;
    d.prior_used_skill = false;
    (d.is_turn_done, d.wait_spent, d.used_skill, d.tiles_moved) = (0, 0, 0, 0);
    d.effects &= !(EFF_NET | EFF_ROOTED | EFF_WEB | EFF_STUNNED | EFF_DAZED | EFF_STAGGERED | EFF_DISTRACTED | EFF_SHIELDWALL
        | EFF_SPEARWALL | EFF_RIPOSTE);
    (d.stun_turns, d.daze_turns, d.stagger_turns, d.distracted_turns, d.disarm_turns, d.bleed_stacks) = (0, 0, 0, 0, 0, 0);
    d
}

/// Thrall, warrior or huskarl as captured from the game, for a shaman whose draugr are out of sight.
fn template(kind: i32) -> FlatActor {
    // hp, body, head, melee skill, melee and ranged defense, initiative, damage, armor and direct share, action points.
    let (hp, body, head, msk, mdef, rdef, init, dmg, arm, dir, ap, xp) = match kind {
        0 => (120, 20, 30, 60, 5, 0, 43, (30, 45), 0.8, 0.25, 4, 200),
        1 => (160, 60, 35, 70, 32, 22, 27, (30, 45), 1.2, 0.3, 4, 350),
        _ => (200, 100, 160, 80, 20, 0, 22, (80, 95), 1.5, 0.4, 6, 450),
    };
    let mut d = FlatActor::default();
    d.flags = FL_ALIVE | FL_SUMMON | FL_UNDEAD | if kind == 2 { FL_IS_2H } else { 0 };
    d.effects2 |= EFF2_NON_PLAYER_CTRL;
    d.morale = MORALE_IGNORE;
    (d.hp, d.hp_max, d.body_arm, d.body_arm_max, d.head_arm, d.head_arm_max) = (hp, hp, body, body, head, head);
    (d.ap, d.ap_max) = (9, 9);
    d.undead_fatigue_rule = 2;
    d.xp_val = xp;
    (d.msk, d.r1_msk_unbaked) = (msk, f32::from(msk));
    (d.mdef, d.base_mdef, d.r1_mdef_unbaked) = (mdef, mdef, f32::from(mdef));
    (d.rdef, d.base_rdef, d.r1_rdef_unbaked) = (rdef, rdef, f32::from(rdef));
    (d.init, d.base_init) = (init, init);
    d.set_init_base(f32::from(init));
    (d.dmg_min, d.dmg_max) = dmg;
    (d.arm_mult, d.dir_mult) = (arm, dir);
    (d.pri_ap, d.pri_fat, d.pri_min_r, d.pri_max_r, d.ideal_range) = (ap, 0, 1, 1, 1);
    d.skills = SK_PRIMARY_MELEE;
    d.talents.learn(Talent::Draugr);
    d.talents.learn(Talent::Frostbound);
    if kind == 2 { d.talents.learn(Talent::Unnerving); }
    d.hydrate_default_skill_slots();
    d
}
