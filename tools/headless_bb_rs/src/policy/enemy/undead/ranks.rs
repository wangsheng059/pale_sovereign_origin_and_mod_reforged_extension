//! What the rank and file do in line: `ai_defend_rotation`, and what the dead never think of.

use super::{can_strike, foes_of, ready};
use crate::combat::pay;
use crate::hex::zoc_count_at;
use crate::state::*;

/// `ai_defend_rotation`: a fighter with half his hitpoints and armor gone is to be relieved, one with more is not.
const SPENT: f32 = 0.5;
/// `RotationEliteAllyXPMult`: by how much the better fighter must be worth more to go first.
const ELITE: f32 = 1.8;

/// What is left of hitpoints and armor together.
fn left(a: &FlatActor) -> f32 {
    let now = f32::from(a.hp) + f32::from(a.body_arm) + f32::from(a.head_arm);
    now / (f32::from(a.hp_max) + f32::from(a.body_arm_max) + f32::from(a.head_arm_max)).max(1.0)
}

/// `actives.barbarian_fury` and `actives.rotation` from the second rank: a fresh fighter who reaches nobody changes places
/// with a spent or much lesser friend in front of him, if he can still strike from there.
pub(super) fn take_the_front(b: &mut FlatBattleState, uid: usize, slot: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.ally_role == AllyRole::Champion {
        return None;
    }
    let strikes_from = |tile: i16| foes_of(b, uid).any(|foe| can_strike(b, tile, b.actors[foe].tile));
    if a.last_rot_partner_uid >= 0 || a.is_ranged() || a.pri_max_r != 1 || a.is_rooted() || !ready(a, slot)
        || a.ap - a.slot_ap_fat_by_idx(slot).0 < i16::from(a.pri_ap) || left(a) <= SPENT || strikes_from(a.tile)
    {
        return None;
    }
    let friend = b.map.neighbors[a.tile as usize].into_iter()
        .filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0)
        .map(|t| b.occ_actor[t as usize] as usize)
        .filter(|&i| {
            let o = &b.actors[i];
            o.side == a.side && o.alive_on_map() && !o.is_rooted() && !o.is_stunned() && !o.is_immobile_mortar()
                && o.effects & EFF_UNHOLD_RACIAL == 0
                && (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= 1
                // Into the grip of three or more he does not step.
                && (1..=2).contains(&zoc_count_at(b, o.tile, o.side))
                && (left(o) <= SPENT || f32::from(a.xp_val) > ELITE * f32::from(o.xp_val))
                && strikes_from(o.tile)
        })
        .min_by(|&x, &y| left(&b.actors[x]).total_cmp(&left(&b.actors[y])))?;
    swap_places(b, uid, friend).then_some(1)
}

/// `actives.rotation` as such.
pub(crate) fn swap_places(b: &mut FlatBattleState, uid: usize, friend: usize) -> bool {
    if !pay(b, uid, SSID_ROTATION, 3, 5) {
        return false;
    }
    let (here, front) = (b.actors[uid].tile, b.actors[friend].tile);
    b.actors[uid].tile = front;
    b.actors[friend].tile = here;
    b.occ_actor[front as usize] = uid as i16;
    b.occ_actor[here as usize] = friend as i16;
    b.actors[uid].last_rot_partner_uid = friend as i16;
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[friend].rot_rescued_round = b.round;
    b.refresh_dynamic_auras();
    true
}

const UNUSED: [u8; 8] = [SSID_SHIELDWALL, SSID_SPEARWALL, SSID_RIPOSTE, SSID_SPLIT_SHIELD, SSID_HOOK_SHIELD, SSID_RF_BEARDED_BLADE,
    SSID_RF_FOLLOW_UP, SSID_FOOTWORK];
const UNUSED_SK: u64 = SK_SHIELDWALL | SK_SPEARWALL | SK_RIPOSTE | SK_SPLIT_SHIELD | SK_FOOTWORK;
const UNUSED_TAC: u64 = TAC_HOOK_SHIELD | TAC_RF_BEARDED_BLADE | TAC_RF_FOLLOW_UP;

/// `zombie_agent` and `rf_draugr_agent` have shields and axes, but no behaviour that would raise or split a shield.
pub(super) fn drop_unused_skills(a: &mut FlatActor) {
    let mindless = a.flags & FL_IS_ZOMBIE != 0 || a.talents.has(Talent::Draugr) && !a.talents.has(Talent::ShamanChant);
    if !mindless || a.skills & UNUSED_SK == 0 && a.tac_abil_mask & UNUSED_TAC == 0 {
        return;
    }
    a.skills &= !UNUSED_SK;
    a.tac_abil_mask &= !UNUSED_TAC;
    for slot in &mut a.skill_slots {
        if UNUSED.contains(&slot.ssid) {
            *slot = SkillSlot::default();
        }
    }
}
