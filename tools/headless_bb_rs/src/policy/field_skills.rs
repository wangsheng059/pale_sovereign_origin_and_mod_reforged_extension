//! Explicit targeted skills shared by candidate generation and fallback play.
use crate::combat::*;
use crate::hex::{has_los, zoc_count_at};
use crate::state::*;

pub(super) fn shot_ready(b: &FlatBattleState, uid: usize) -> Option<AttackProfile> {
    let a = &b.actors[uid];
    if !a.alive()
        || a.tile < 0
        || a.skills & SK_PALE_CORPSE_SHOT == 0
        || (b.corpse_pool == 0 && !b.cshot_free)
        || b.cshot_rem == 0
        || a.is_live_slot_root_unusable(SSID_PALE_CORPSE_SHOT)
    {
        return None;
    }
    let p = AttackProfile::corpse_shot(a);
    (a.ap >= p.ap_cost && a.can_afford_skill_fat(p.fat_cost)).then_some(p)
}

pub(super) fn shot_target(b: &FlatBattleState, uid: usize, ti: usize, p: &AttackProfile) -> bool {
    let a = &b.actors[uid];
    if ti >= b.n_actors {
        return false;
    }
    let t = &b.actors[ti];
    if !t.alive() || t.side == a.side || t.tile < 0 || t.non_combatant() {
        return false;
    }
    let d = b.map.tile_dist(a.tile, t.tile);
    if d < p.min_r || d > p.max_r.min(3) {
        return false;
    }
    let si = a.find_skill_slot_idx(SSID_PALE_CORPSE_SHOT);
    if !b.is_root_skill_target_ok(uid, si, SSID_PALE_CORPSE_SHOT, ti) {
        return false;
    }
    // At an unchanged live root isUsableOn includes visibility, elevation and effects.
    if b.live_has_sk_tgt_ok
        && uid == b.live_root_uid as usize
        && a.tile == b.live_root_orig_tile
        && a.ap == b.live_root_orig_ap
        && a.fat == b.live_root_orig_fat
        && a.used_skill == b.live_root_orig_us
        && si.is_some_and(|i| b.live_root_slot_has_mask & (1u32 << i) != 0)
        && ti < 64
    {
        return true;
    }
    has_los(&b.map, a.tile, t.tile)
}

pub(super) fn fire_shot(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    let Some(p) = shot_ready(b, uid) else {
        return false;
    };
    if !shot_target(b, uid, ti, &p) || !execute_attack(b, uid, ti, &p) {
        return false;
    }
    if b.cshot_free {
        b.cshot_free = false;
    } else {
        b.corpse_pool -= 1;
    }
    b.cshot_rem -= 1;
    true
}

fn night_target(b: &FlatBattleState, uid: usize, other: usize) -> bool {
    let t = &b.actors[other];
    t.side == b.actors[uid].side && t.alive() && t.tile >= 0 && t.effects & EFF_SPECIAL_NIGHT != 0
}

fn night_ready(b: &FlatBattleState, uid: usize) -> Option<(i16, i16)> {
    let a = &b.actors[uid];
    if !b.map.is_night
        || !a.alive()
        || a.tile < 0
        || a.night_vision_spent
        || !a.has_skill_slot(SSID_GRANT_NIGHT_VISION)
        || a.is_live_slot_root_unusable(SSID_GRANT_NIGHT_VISION)
    {
        return None;
    }
    let (ap, fat) = a.slot_ap_fat(SSID_GRANT_NIGHT_VISION, 3, 5);
    (a.ap >= ap && a.can_afford_skill_fat(fat)).then_some((ap, fat))
}

fn night_in_range(b: &FlatBattleState, uid: usize, tile: i16) -> bool {
    if tile < 0 || tile as usize >= b.map.n_tiles {
        return false;
    }
    let a = &b.actors[uid];
    let (lo, hi) = a.slot_range(SSID_GRANT_NIGHT_VISION, 1, 7);
    (lo..=hi).contains(&b.map.tile_dist(a.tile, tile))
        && (b.map.levels[a.tile as usize] - b.map.levels[tile as usize]).abs() <= 4
}

pub(super) fn best_night_tile(b: &FlatBattleState, uid: usize) -> Option<i16> {
    night_ready(b, uid)?;
    let a = &b.actors[uid];
    if zoc_count_at(b, a.tile, a.side) > 0 {
        return None;
    }
    let mut best = None;
    let mut score = 0;
    for u in 0..b.n_actors {
        if !night_target(b, uid, u) {
            continue;
        }
        let center = b.actors[u].tile;
        // The center may be empty. Each affected ally contributes to all seven centers.
        for tile in std::iter::once(center).chain(b.map.neighbors[center as usize].iter().copied())
        {
            if !night_in_range(b, uid, tile) {
                continue;
            }
            let mut value = 0;
            for t in std::iter::once(tile).chain(b.map.neighbors[tile as usize].iter().copied()) {
                if t < 0 {
                    continue;
                }
                let j = b.occ_actor[t as usize];
                if j >= 0 && night_target(b, uid, j as usize) {
                    value += if b.actors[j as usize].is_ranged() {
                        4
                    } else {
                        1
                    };
                }
            }
            if value > score {
                best = Some(tile);
                score = value;
            }
        }
    }
    best
}

pub(super) fn grant_night(b: &mut FlatBattleState, uid: usize, tile: i16) -> bool {
    let Some((ap, fat)) = night_ready(b, uid) else {
        return false;
    };
    if !night_in_range(b, uid, tile) {
        return false;
    }
    let mut changed = false;
    for j in 0..b.n_actors {
        if !night_target(b, uid, j) || b.map.tile_dist(b.actors[j].tile, tile) > 1 {
            continue;
        }
        let t = &mut b.actors[j];
        t.effects &= !EFF_SPECIAL_NIGHT;
        t.vision = t.vision.saturating_add(2);
        let delta = t.night_rdef_restore;
        t.rdef += delta;
        t.base_rdef += delta;
        t.r1_rdef_unbaked += delta as f32;
        t.night_rdef_restore = 0;
        changed = true;
    }
    if !changed {
        return false;
    }
    let a = &mut b.actors[uid];
    a.night_vision_spent = true;
    a.ap -= ap;
    a.spend_skill_fat(fat);
    a.used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap, false, false, false, false, false);
    apply_fly_swarm_action_fatigue(b, uid);
    true
}
