//! The lich of the sunken library: `ai_always_use` (`geomancy_once`, `geomancy`, `raise_all_undead`), `ai_lightning_storm`,
//! `ai_flying_skulls` and `ai_mirror_image`.

use super::{foes_of, ready};
use crate::combat::{on_non_free_skill_executed, spawn_enemy, strike_by_storm};
use crate::hex::zoc_count_at;
use crate::policy::rise_from_corpse;
use crate::state::*;

/// Phylacteries of the full set, each of which holds some of his power back.
const PHYLACTERIES: usize = 9;
/// Skulls and images come no closer than this to an enemy.
const SKULL_GAP: i32 = 5;
/// No more images than this at a time, and no more marked columns.
const IMAGES: usize = 4;
const STORMS: usize = 3;
/// What `geomancy` lifts the ground to: nobody climbs it, nobody strikes up at it.
const HIGH: i8 = 3;
/// Turns between two uses of `geomancy`.
const MOVED: u8 = 2;

/// One of his spells; `None` leaves him to horror and miasma. Moving the ground and raising the dead score 16000, a storm
/// that is about to fall 8000, the others 2000 each.
pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let falls = b.actors[uid].beast.storm >= 0 && b.actors[uid].is_ready(b.round);
    if falls && b.rng.next_f32() * 3.0 < 1.0 {
        return storm(b, uid);
    }
    // How far he has come (`skeleton_lich_agent`): his power returns as the phylacteries break.
    let left = phylacteries(b, uid, 7);
    if left <= 6 {
        let moved = move_ground(b, uid, SSID_GEOMANCY_ONCE).or_else(|| move_ground(b, uid, SSID_GEOMANCY)).or_else(|| raise_all(b, uid));
        if moved.is_some() {
            return moved;
        }
    }
    if falls {
        return storm(b, uid);
    }
    let mut spells: Vec<fn(&mut FlatBattleState, usize) -> Option<u8>> = Vec::new();
    if left <= 4 {
        spells.push(storm);
    }
    if left <= 2 || (7..=9).contains(&left) {
        spells.push(skulls);
    }
    if left <= 6 {
        spells.push(images);
    }
    while !spells.is_empty() {
        let pick = (b.rng.next_f32() * spells.len() as f32) as usize % spells.len();
        let done = spells.swap_remove(pick)(b, uid);
        if done.is_some() {
            return done;
        }
    }
    None
}

/// `geomancy_once` lifts the ground under every phylactery, `geomancy` moves half of it and his own up or down.
fn move_ground(b: &mut FlatBattleState, uid: usize, ssid: u8) -> Option<u8> {
    let slot = b.actors[uid].find_skill_slot_idx(ssid)?;
    let once = ssid == SSID_GEOMANCY_ONCE;
    let a = &b.actors[uid];
    if !ready(a, slot) || phylacteries(b, uid, 9) > if once { 6 } else { 3 } || !once && b.round < u16::from(a.beast.call_round) {
        return None;
    }
    let side = a.side;
    let mut tiles: Vec<i16> = b.actors[..b.n_actors].iter().enumerate()
        .filter(|(i, o)| o.side == side && o.alive_on_map() && (o.non_combatant() || !once && *i == uid)).map(|(_, o)| o.tile).collect();
    pay(b, uid, slot);
    if once {
        b.actors[uid].skill_slots[slot].ssid = SSID_NONE;
    } else {
        b.actors[uid].beast.call_round = (b.round + 1).min(255) as u8 + MOVED - 1;
        for _ in 0..tiles.len() - (tiles.len() / 2).max(1) {
            let spared = (b.rng.next_f32() * tiles.len() as f32) as usize % tiles.len();
            tiles.swap_remove(spared);
        }
    }
    let map = std::sync::Arc::make_mut(&mut b.map);
    for tile in tiles {
        let level = &mut map.levels[tile as usize];
        *level = match *level {
            _ if once => HIGH,
            0 => HIGH,
            HIGH => 0,
            other => other,
        };
    }
    Some(1)
}

/// Images of himself, each of which calls storms and raises the dead until somebody touches it.
fn images(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let slot = b.actors[uid].find_skill_slot_idx(SSID_MIRROR_IMAGE)?;
    // Not before the dead have been called.
    if b.actors[uid].has_skill_slot(SSID_RAISE_ALL) || !ready(&b.actors[uid], slot) || b.actors[uid].beast.chant_round == b.round.min(255) as u8 {
        return None;
    }
    let side = b.actors[uid].side;
    let there = b.actors[..b.n_actors].iter()
        .filter(|o| o.side == side && o.alive_on_map() && o.hp_max == 1 && o.has_skill_slot(SSID_LIGHTNING_STORM)).count();
    let count = (2 + 6usize.saturating_sub(phylacteries(b, uid, 9))).min(IMAGES.saturating_sub(there));
    let tiles = places_for(b, uid, count);
    if tiles.is_empty() {
        return None;
    }
    pay(b, uid, slot);
    b.actors[uid].beast.chant_round = b.round.min(255) as u8;
    let like = image(&b.actors[uid]);
    for tile in tiles {
        spawn_enemy(b, like, tile);
    }
    Some(1)
}

/// Free tiles just out of reach of his enemies, anywhere on the field.
fn places_for(b: &mut FlatBattleState, uid: usize, count: usize) -> Vec<i16> {
    let foes: Vec<i16> = foes_of(b, uid).map(|o| b.actors[o].tile).collect();
    let mut tiles: Vec<(i32, i16)> = (0..b.map.n_tiles as i16).filter(|&t| b.is_tile_free(t))
        .map(|t| (foes.iter().map(|&f| b.map.tile_dist(f, t)).min().unwrap_or(99), t)).filter(|x| x.0 >= SKULL_GAP).collect();
    tiles.sort_unstable();
    // One in six comes a step further back.
    let nearest = tiles.iter().filter(|x| x.0 <= tiles[0].0 + 1).count().min(tiles.partition_point(|x| x.0 == tiles[0].0) * 6 / 5 + 1);
    tiles.truncate(nearest.max(count));
    let mut chosen = Vec::with_capacity(count);
    while chosen.len() < count && !tiles.is_empty() {
        let pick = (b.rng.next_f32() * tiles.len() as f32) as usize % tiles.len();
        chosen.push(tiles.swap_remove(pick).1);
    }
    chosen
}

fn pay(b: &mut FlatBattleState, uid: usize, slot: usize) {
    let (ap, fat) = b.actors[uid].slot_ap_fat_by_idx(slot);
    let a = &mut b.actors[uid];
    a.ap -= ap;
    a.spend_skill_fat(fat);
    a.used_skill = 1;
    on_non_free_skill_executed(b, uid, ap, false, false, false, false, false);
}

/// How many still stand, less one for every nine rounds or as many as `pace` says.
fn phylacteries(b: &FlatBattleState, uid: usize, pace: usize) -> usize {
    let side = b.actors[uid].side;
    let standing = b.actors[..b.n_actors].iter().filter(|o| o.side == side && o.alive_on_map() && o.non_combatant()).count();
    standing.saturating_sub(b.round as usize / pace)
}

/// Every fallen man rises, once a battle.
fn raise_all(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let slot = b.actors[uid].find_skill_slot_idx(SSID_RAISE_ALL)?;
    let graves: Vec<i16> = (0..b.map.n_tiles).filter(|&t| b.corpse_tile[t] & (CORPSE_PRESENT | CORPSE_GUARD) == CORPSE_PRESENT)
        .map(|t| t as i16).collect();
    if graves.len() < 6 || phylacteries(b, uid, 9) > 6 || !ready(&b.actors[uid], slot) {
        return None;
    }
    pay(b, uid, slot);
    b.actors[uid].skill_slots[slot].ssid = SSID_NONE;
    for tile in graves {
        let raisable = b.corpse_raise_info(tile as usize).0 & CORPSE_RFLAG_UNRAISABLE == 0;
        if raisable && b.occ_actor[tile as usize] < 0 && b.n_actors < MAX_ACTORS {
            rise_from_corpse(b, uid, tile, false);
        }
    }
    Some(1)
}

/// Marks a column of the field; the lightning falls on it as his next turn begins.
pub(super) fn storm(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    if let Ok(column) = u8::try_from(b.actors[uid].beast.storm) {
        if !b.actors[uid].is_ready(b.round) {
            return None;
        }
        b.actors[uid].beast.storm = -1;
        b.actors[uid].beast.ready_round = (b.round + 1).min(255) as u8;
        for foe in foes_of(b, uid).filter(|&o| b.map.pos_x[b.actors[o].tile as usize] == i16::from(column)).collect::<Vec<_>>() {
            strike_by_storm(b, uid, foe);
        }
        return Some(1);
    }
    let slot = b.actors[uid].find_skill_slot_idx(SSID_LIGHTNING_STORM)?;
    if b.round < 2 || !b.actors[uid].is_ready(b.round) || !ready(&b.actors[uid], slot)
        || b.actors[..b.n_actors].iter().filter(|o| o.alive_on_map() && o.beast.storm >= 0).count() >= STORMS
    {
        return None;
    }
    let mut worth = vec![0.0f32; b.map.width.max(1)];
    for o in foes_of(b, uid) {
        let t = &b.actors[o];
        let held = if zoc_count_at(b, t.tile, t.side) > 0 { 4.0 } else { 1.0 };
        let stuck = if t.is_stunned() || t.is_rooted() { 2.0 } else { 1.0 };
        if let Some(w) = worth.get_mut(b.map.pos_x[t.tile as usize].max(0) as usize) {
            *w += held * stuck * t.effective_tgt_attr();
        }
    }
    let (column, best) = worth.iter().enumerate().max_by(|x, y| x.1.total_cmp(y.1))?;
    let column = i8::try_from(column).ok().filter(|_| *best > 0.0)?;
    pay(b, uid, slot);
    b.actors[uid].beast.storm = column;
    b.actors[uid].beast.ready_round = (b.round + 1).min(255) as u8;
    Some(1)
}

/// The more phylacteries are broken, the more skulls: four at first, up to twelve at once.
fn skulls(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let slot = b.actors[uid].find_skill_slot_idx(SSID_FLYING_SKULLS)?;
    if b.actors[uid].beast.uses != 0 || !ready(&b.actors[uid], slot) {
        return None;
    }
    let side = b.actors[uid].side;
    let broken = PHYLACTERIES.saturating_sub(phylacteries(b, uid, 9));
    let flying = b.actors[..b.n_actors].iter().filter(|o| o.side == side && o.alive_on_map() && o.has_skill_slot(SSID_EXPLODE)).count();
    let count = (4 + broken).min(12).min((12 + 2 * broken).saturating_sub(flying));
    let tiles = places_for(b, uid, count);
    if tiles.is_empty() {
        return None;
    }
    pay(b, uid, slot);
    b.actors[uid].beast.uses = 1;
    let like = skull(&b.actors[uid]);
    for tile in tiles {
        spawn_enemy(b, like, tile);
    }
    Some(1)
}

/// `enemies/flying_skull`, as probed in the game.
fn skull(master: &FlatActor) -> FlatActor {
    let mut s = FlatActor::default();
    s.flags = FL_ALIVE | FL_SUMMON | FL_UNDEAD;
    s.effects2 |= EFF2_NON_PLAYER_CTRL;
    s.morale = MORALE_IGNORE;
    (s.side, s.faction) = (master.side, master.faction);
    (s.hp, s.hp_max, s.ap, s.ap_max, s.fat_max) = (25, 25, 6, 6, 100);
    s.undead_fatigue_rule = 2;
    // It joins the order of turns with the next round.
    s.is_turn_done = 1;
    s.tgt_attr = 1.0;
    s.set_init_base(100.0);
    s.push_skill_slot(SkillSlot {
        ssid: SSID_EXPLODE, ap_cost: 2, fat_cost: 0, min_r: 0, max_r: 0, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0,
        flags: SSLOT_FL_USABLE, dir_mult_pct: 0, sec_flags: 0, ..SkillSlot::default()
    });
    s
}

/// `skeleton_lich_mirror_image`: whatever hits it ends it.
fn image(master: &FlatActor) -> FlatActor {
    let mut s = FlatActor { flags: FL_ALIVE | FL_SUMMON | FL_UNDEAD | FL_IMM_STUN | FL_IMM_KB | FL_IMM_ROOT | FL_IMM_DISARM | FL_IMM_BLEED, ..FlatActor::default() };
    s.effects2 |= EFF2_NON_PLAYER_CTRL;
    s.morale = MORALE_IGNORE;
    (s.side, s.faction) = (master.side, master.faction);
    (s.hp, s.hp_max, s.ap, s.ap_max, s.fat_max) = (1, 1, 5, 5, 100);
    (s.msk, s.mdef, s.rdef, s.brav) = (75, 20, 20, 100);
    (s.dmg_min, s.dmg_max) = (15, 25);
    s.undead_fatigue_rule = 2;
    s.is_turn_done = 1;
    s.tgt_attr = 1.0;
    s.set_init_base(70.0);
    let row = |ssid, ap_cost, max_r| SkillSlot {
        ssid, ap_cost, fat_cost: 0, min_r: 1, max_r, hit_bonus: 0, dmg_mult_pct: 100, arm_mult_pct: 0, flags: SSLOT_FL_USABLE,
        dir_mult_pct: 0, sec_flags: 0, ..SkillSlot::default()
    };
    for slot in [row(SSID_LIGHTNING_STORM, 5, 99), row(SSID_RAISE_UNDEAD, 3, 99), row(SSID_WITHER, 3, 7)] {
        s.push_skill_slot(slot);
    }
    s
}
