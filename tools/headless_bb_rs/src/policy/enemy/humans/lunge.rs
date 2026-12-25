//! `ai_rf_attack_lunge`: a quick fencer stops two tiles from his man and lunges at him.

use super::{blows, wins_draw};
use crate::combat::{execute_attack, find_lunge_dest, move_actor, AttackProfile};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

const LUNGE: f32 = 130.0;
const ENGAGE: f32 = 100.0;
/// Slower ones walk up like anybody else.
const QUICK: f32 = 90.0;

pub(super) fn is_lunge(slot: &SkillSlot) -> bool {
    slot.ssid == SSID_SECONDARY_ATTACK && slot.sec_flags16() & SEC_FL_LUNGE != 0
}

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let slots = &a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)];
    let slot = slots.iter().position(is_lunge).filter(|&i| !a.is_live_slot_idx_root_unusable(i));
    let Some(p) = slot.and_then(|i| AttackProfile::secondary_slot_of(a, i as i16)) else { return false };
    if a.is_rooted() || a.disarm_turns > 0 || zoc_count_at(b, a.tile, a.side) > 0 || a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
        return false;
    }
    let foes: Vec<usize> = (0..b.n_actors).filter(|&i| b.actors[i].side != a.side && b.actors[i].alive_on_map()).collect();
    let reached = foes.iter().copied().filter(|&i| find_lunge_dest(b, a.tile, b.actors[i].tile) >= 0);
    let values = reached.map(|i| (i, blows::value(b, uid, i, &p)));
    if let Some((target, value)) = values.max_by(|x, y| x.1.total_cmp(&y.1)) {
        return wins_draw(b, LUNGE * value, ENGAGE * value) && execute_attack(b, uid, target, &p);
    }
    if a.effective_initiative() <= QUICK || foes.iter().any(|&i| b.map.tile_dist(a.tile, b.actors[i].tile) <= 2) {
        return false;
    }
    let grid = compute_reachable(b, uid, a.ap - p.ap_cost);
    let start = grid.reachable[..grid.n_reach].iter().copied()
        .filter(|&t| t != a.tile && zoc_count_at(b, t, a.side) == 0 && a.can_afford_skill_fat(p.fat_cost + grid.best_fat[t as usize]))
        .filter(|&t| foes.iter().any(|&i| find_lunge_dest(b, t, b.actors[i].tile) >= 0))
        .min_by_key(|&t| (grid.best_ap[t as usize], grid.best_fat[t as usize]));
    start.is_some_and(|t| {
        let i = t as usize;
        move_actor(b, uid, t, grid.best_ap[i], grid.best_fat[i], grid.best_steps[i])
    })
}
