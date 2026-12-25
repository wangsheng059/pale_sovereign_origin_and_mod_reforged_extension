//! The lich of the sunken library: `ai_lightning_storm`, `ai_flying_skulls` and `actives.raise_all_undead`.
//!
//! Left out: `geomancy`, which lifts and sinks the ground, and `mirror_image`.

use super::{foes_of, ready};
use crate::combat::{on_non_free_skill_executed, spawn_enemy, strike_by_storm};
use crate::hex::zoc_count_at;
use crate::policy::rise_from_corpse;
use crate::state::*;

/// Phylacteries of the full set, each of which holds some of his power back.
const PHYLACTERIES: usize = 9;
/// Skulls come no closer than this to an enemy.
const SKULL_GAP: i32 = 5;

fn pay(b: &mut FlatBattleState, uid: usize, slot: usize) {
    let (ap, fat) = b.actors[uid].slot_ap_fat_by_idx(slot);
    let a = &mut b.actors[uid];
    a.ap -= ap;
    a.spend_skill_fat(fat);
    a.used_skill = 1;
    on_non_free_skill_executed(b, uid, ap, false, false, false, false, false);
}

/// How many still stand, less one for every nine rounds.
fn phylacteries(b: &FlatBattleState, uid: usize) -> usize {
    let side = b.actors[uid].side;
    let standing = b.actors[..b.n_actors].iter().filter(|o| o.side == side && o.alive_on_map() && o.non_combatant()).count();
    standing.saturating_sub(usize::from(b.round / 9))
}

/// Every fallen man rises, once a battle.
pub(super) fn raise_all(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let graves: Vec<i16> = (0..b.map.n_tiles).filter(|&t| b.corpse_tile[t] & (CORPSE_PRESENT | CORPSE_GUARD) == CORPSE_PRESENT)
        .map(|t| t as i16).collect();
    if graves.len() < 6 || phylacteries(b, uid) > 6 || !ready(&b.actors[uid], slot) {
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
pub(super) fn storm(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    if let Ok(column) = u8::try_from(b.actors[uid].beast.storm) {
        b.actors[uid].beast.storm = -1;
        b.actors[uid].beast.ready_round = (b.round + 1).min(255) as u8;
        for foe in foes_of(b, uid).filter(|&o| b.map.pos_x[b.actors[o].tile as usize] == i16::from(column)).collect::<Vec<_>>() {
            strike_by_storm(b, uid, foe);
        }
        return Some(1);
    }
    if b.round < 2 || !b.actors[uid].is_ready(b.round) || !ready(&b.actors[uid], slot) {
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
    Some(1)
}

/// The more phylacteries are broken, the more skulls: four at first, up to twelve at once.
pub(super) fn skulls(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    if b.actors[uid].beast.uses != 0 || !ready(&b.actors[uid], slot) {
        return None;
    }
    let side = b.actors[uid].side;
    let broken = PHYLACTERIES.saturating_sub(phylacteries(b, uid));
    let flying = b.actors[..b.n_actors].iter().filter(|o| o.side == side && o.alive_on_map() && o.has_skill_slot(SSID_EXPLODE)).count();
    let count = (4 + broken).min(12).min((12 + 2 * broken).saturating_sub(flying));
    let gap = |t: i16| foes_of(b, uid).map(|o| b.map.tile_dist(b.actors[o].tile, t)).min().unwrap_or(99);
    let mut tiles: Vec<(i32, i16)> = (0..b.map.n_tiles as i16).filter(|&t| b.is_tile_free(t)).map(|t| (gap(t), t))
        .filter(|x| x.0 >= SKULL_GAP).collect();
    if count == 0 || tiles.is_empty() {
        return None;
    }
    tiles.sort_unstable();
    pay(b, uid, slot);
    b.actors[uid].beast.uses = 1;
    let like = skull(&b.actors[uid]);
    for &(_, tile) in tiles.iter().take(count) {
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
