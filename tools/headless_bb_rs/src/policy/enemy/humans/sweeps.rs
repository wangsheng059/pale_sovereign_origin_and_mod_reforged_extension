//! Area attacks, against exactly the tiles the skill strikes.

use crate::policy::execution::try_execute_aoe_kind;
use crate::policy::{
    aoe_reap_or_thresh_tiles, aoe_split_tiles, aoe_swing_tiles, AOE_REAP_THRESH_KIND, AOE_SPLIT_KIND, AOE_SWING_KIND,
    AOE_THRESH_KIND,
};
use crate::state::*;

/// `MinTargets` of `ai_attack_swing`, `_split`, `_reap` and `_thresh`. Two enemies make them worth 400 each,
/// against 130 for a plain attack, so nothing else is considered then.
const MIN_TARGETS: usize = 2;

/// `censer_castigate` is worth 180 to 470 against a single enemy, `censer_strike` some 60.
const CENSER: f32 = 0.8;

pub(super) fn strike(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some((foes, kind, slot, aim)) = best(b, uid) else { return false };
    (foes >= MIN_TARGETS || b.rng.next_f32() < CENSER) && try_execute_aoe_kind(b, uid, kind, slot, aim)
}

/// `(enemies struck, kind, slot, aim)` of the best area attack under the native friendly-fire limits.
fn best(b: &FlatBattleState, uid: usize) -> Option<(usize, u8, i8, i16)> {
    let a = &b.actors[uid];
    // Without a plain attack one enemy is enough; those are beasts with a script of their own.
    if a.disarm_turns > 0 || a.primary_attack_slot_idx().is_none() {
        return None;
    }
    let has_censer = a.slot_wep_meta.iter().any(|m| m & SWEP_CENSER != 0);
    let mut best: Option<(usize, u8, i8, i16)> = None;
    let mut keep = |slot: usize, kind: u8, aim: i16, tiles: &[i16]| {
        let is_flames = a.slot_wep_meta[slot] & SWEP_FLAMES != 0;
        let target_air = if is_flames && aim >= 0 && (aim as usize) < b.map.n_tiles && b.occ_actor[aim as usize] >= 0 {
            b.actors[b.occ_actor[aim as usize] as usize].is_airborne()
        } else {
            a.is_airborne()
        };
        // Whoever runs away counts like the others, on the same altitude layer.
        let struck = |foe: bool| tiles.iter().filter(|&&t| t >= 0 && b.occ_actor[t as usize] >= 0).filter(|&&t| {
            let o = &b.actors[b.occ_actor[t as usize] as usize];
            o.alive() && o.is_airborne() == target_air && !o.non_combatant() && (o.side != a.side) == foe
        }).count();
        let (foes, allies) = (struck(true), struck(false));
        let enough = if has_censer { 1 } else { MIN_TARGETS };
        let native = if kind == AOE_THRESH_KIND {
            crate::policy::geometry::native_ring_target(b,uid,Some(slot),tiles)
        } else { None };
        let aim = native.map_or(aim, |i| b.actors[i].tile);
        if (allies == 0 || native.is_some()) && foes >= enough && best.is_none_or(|(most, ..)| foes > most) {
            best = Some((foes, kind, slot as i8, aim));
        }
    };
    let near = b.map.neighbors[a.tile as usize];
    for slot in 0..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS) {
        let ssid = a.skill_slots[slot].ssid;
        if !is_area_attack(ssid) || a.is_live_slot_idx_root_unusable(slot) {
            continue;
        }
        let (ap, fat) = a.blow_cost(slot);
        if a.ap < ap || !a.can_afford_skill_fat(fat) {
            continue;
        }
        match ssid {
            SSID_AOE_THRESH => {
                let (tiles, n) = aoe_reap_or_thresh_tiles(&b.map, a.tile, a.tile, false);
                keep(slot, AOE_THRESH_KIND, a.tile, &tiles[..n]);
            }
            SSID_AOE_REAP => {
                for aim in b.actors[..b.n_actors].iter().filter(|o| is_foe(a, o, false) && b.map.tile_dist(a.tile, o.tile) == 2).map(|o| o.tile) {
                    let (tiles, n) = aoe_reap_or_thresh_tiles(&b.map, a.tile, aim, true);
                    keep(slot, AOE_REAP_THRESH_KIND, aim, &tiles[..n]);
                }
            }
            _ => {
                let is_flames = a.slot_wep_meta[slot] & SWEP_FLAMES != 0;
                for aim in near.into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0) {
                    let level = b.map.levels[aim as usize] - b.map.levels[a.tile as usize];
                    if (!is_flames && !a.is_airborne() && level.abs() > 1) || !is_foe(a, &b.actors[b.occ_actor[aim as usize] as usize], is_flames) {
                        continue;
                    }
                    if ssid == SSID_AOE_SPLIT {
                        let (tiles, n) = aoe_split_tiles(&b.map, a.tile, aim);
                        keep(slot, AOE_SPLIT_KIND, aim, &tiles[..n]);
                    } else {
                        let (tiles, n) = aoe_swing_tiles(&b.map, a.tile, aim);
                        keep(slot, AOE_SWING_KIND, aim, &tiles[..n]);
                    }
                }
            }
        }
    }
    best
}

pub(super) fn is_area_attack(ssid: u8) -> bool {
    matches!(ssid, SSID_AOE_SWEEP | SSID_AOE_SPLIT | SSID_AOE_REAP | SSID_AOE_THRESH)
}

fn is_foe(a: &FlatActor, o: &FlatActor, allow_cross_layer: bool) -> bool {
    o.side != a.side && o.alive_on_map() && !o.non_combatant() && (allow_cross_layer || a.same_layer(o))
}
