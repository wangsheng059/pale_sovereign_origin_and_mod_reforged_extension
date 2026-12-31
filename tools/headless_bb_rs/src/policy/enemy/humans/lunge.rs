//! `ai_rf_attack_lunge`: a quick fencer stops short of his man and lunges at him, also out of the reach of others.

use super::{blows, wins_draw};
use crate::combat::{execute_attack, find_lunge_dest, move_actor, AttackProfile};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

const LUNGE: f32 = 130.0;
/// The value of a lunge is multiplied by what the tile he leaves is worth to hold, about this much on open ground.
const GROUND: f32 = 9.0;
/// `ai_engage_melee` with the lunge at hand.
const ENGAGE: f32 = 25.0;
/// Slower ones walk up like anybody else.
const QUICK: f32 = 90.0;

pub(super) fn is_lunge(slot: &SkillSlot) -> bool {
    slot.ssid == SSID_SECONDARY_ATTACK && slot.sec_flags16() & SEC_FL_LUNGE != 0
}

/// The lunge of a rider against his own plan of this score: only what scores more is still drawn against it.
pub(super) fn from_saddle(b: &mut FlatBattleState, uid: usize, own: f32) -> bool {
    let Some((p, target, score)) = best(b, uid) else { return false };
    score > own && wins_draw(b, score, own) && execute_attack(b, uid, target, &p)
}

fn profile(a: &FlatActor) -> Option<AttackProfile> {
    if a.mount.riding {
        return None;
    }
    let slots = &a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)];
    let slot = slots.iter().position(is_lunge).filter(|&i| !a.is_live_slot_idx_root_unusable(i));
    let p = slot.and_then(|i| AttackProfile::secondary_slot_of(a, i as i16))?;
    (!a.is_rooted() && a.disarm_turns == 0 && a.ap >= p.ap_cost && a.can_afford_skill_fat(p.fat_cost)).then_some(p)
}

fn foes(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = usize> + '_ {
    (0..b.n_actors).filter(move |&i| b.actors[i].side != b.actors[uid].side && b.actors[i].alive_on_map() && b.tracks_foe(uid, i))
}

/// The lunge from where he stands at whom it is worth most, with its score.
fn best(b: &FlatBattleState, uid: usize) -> Option<(AttackProfile, usize, f32)> {
    let a = &b.actors[uid];
    let p = profile(a)?;
    let reached = foes(b, uid).filter(|&i| find_lunge_dest(b, a.tile, b.actors[i].tile, p.max_r) >= 0);
    let (target, value) = reached.map(|i| (i, blows::value(b, uid, i, &p))).max_by(|x, y| x.1.total_cmp(&y.1))?;
    Some((p, target, LUNGE * f32::from(a.taste.lunge) / 100.0 * GROUND * value))
}

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> bool {
    if let Some((p, target, score)) = best(b, uid) {
        let other = blows::attack_scores(b, uid).map_or(ENGAGE, |(all, _)| all);
        return wins_draw(b, score, other) && execute_attack(b, uid, target, &p);
    }
    let a = &b.actors[uid];
    let Some(p) = profile(a) else { return false };
    let foes: Vec<usize> = foes(b, uid).collect();
    if a.effective_initiative() <= QUICK || foes.iter().any(|&i| b.map.tile_dist(a.tile, b.actors[i].tile) <= p.max_r) {
        return false;
    }
    let grid = compute_reachable(b, uid, a.ap - p.ap_cost);
    let start = grid.reachable[..grid.n_reach].iter().copied()
        .filter(|&t| t != a.tile && zoc_count_at(b, t, a.side) == 0 && a.can_afford_skill_fat(p.fat_cost + grid.best_fat[t as usize]))
        .filter(|&t| foes.iter().any(|&i| find_lunge_dest(b, t, b.actors[i].tile, p.max_r) >= 0))
        .min_by_key(|&t| (grid.best_ap[t as usize], grid.best_fat[t as usize]));
    start.is_some_and(|t| {
        let i = t as usize;
        move_actor(b, uid, t, grid.best_ap[i], grid.best_fat[i], grid.best_steps[i])
    })
}
