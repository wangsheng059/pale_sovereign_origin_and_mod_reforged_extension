//! Spearwall synergy predicates: kill-zone sanctuary, funnel prey, and pre-spearwall yielding.

use crate::hex::zoc_count_at;
use crate::state::*;

#[inline]
fn is_ready_pre_spearwall_ally(b: &FlatBattleState, uid: usize, side: u8, au: usize) -> bool {
    if au == uid {
        return false;
    }
    let al = &b.actors[au];
    al.alive()
        && !al.non_combatant()
        && !al.is_swallowed()
        && al.side == side
        && al.tile >= 0
        && (al.tile as usize) < b.map.n_tiles
        && al.is_turn_done == 0
        && !al.is_stunned()
        && !al.is_sleeping()
        && (al.skills & SK_SPEARWALL) != 0
        && (al.effects & EFF_SPEARWALL) == 0
        && zoc_count_at(b, al.tile, al.side) == 0
        && al.ap >= 4
        && (!al.uses_fatigue() || al.fat_max - al.fat >= 35)
}

#[inline]
fn is_unengaged_melee_foe(b: &FlatBattleState, fi: usize) -> bool {
    if fi >= b.n_actors {
        return false;
    }
    let fe = &b.actors[fi];
    fe.alive()
        && !fe.non_combatant()
        && fe.tile >= 0
        && (fe.tile as usize) < b.map.n_tiles
        && fe.morale != MORALE_FLEEING
        && !fe.is_ranged()
        && zoc_count_at(b, fe.tile, fe.side) == 0
}

/// True iff `tile` is directly adjacent (`dist == 1`, `|dl| <= 1`) to an alive combatant ally
/// (`au != uid`) with active `EFF_SPEARWALL`, and strictly closer to at least one non-fleeing
/// non-ranged foe at `2..=4` hexes from that spearman than the spearman itself is.
pub fn is_allied_active_spearwall_killzone_hex(
    b: &FlatBattleState,
    uid: usize,
    tile: i16,
    foes: &[usize],
) -> bool {
    if uid >= b.n_actors || tile < 0 || (tile as usize) >= b.map.n_tiles {
        return false;
    }
    let side = b.actors[uid].side;
    let t_lvl = b.map.levels[tile as usize] as i32;

    for au in 0..b.n_actors {
        if au == uid {
            continue;
        }
        let al = &b.actors[au];
        if !al.alive()
            || al.non_combatant()
            || al.is_swallowed()
            || al.side != side
            || al.tile < 0
            || (al.tile as usize) >= b.map.n_tiles
            || (al.effects & EFF_SPEARWALL) == 0
        {
            continue;
        }
        if b.map.tile_dist(tile, al.tile) != 1 {
            continue;
        }
        if (t_lvl - b.map.levels[al.tile as usize] as i32).abs() > 1 {
            continue;
        }
        for &fi in foes {
            if fi >= b.n_actors {
                continue;
            }
            let fe = &b.actors[fi];
            if !fe.alive()
                || fe.non_combatant()
                || fe.tile < 0
                || fe.morale == MORALE_FLEEING
                || fe.is_ranged()
            {
                continue;
            }
            let df_al = b.map.tile_dist(al.tile, fe.tile);
            if (2..=4).contains(&df_al) && b.map.tile_dist(tile, fe.tile) < df_al {
                return true;
            }
        }
    }
    false
}

/// True iff `foe_uid` is an unengaged, pure 1-range melee non-CC foe within `2..=3` hexes
/// of an alive allied active Spearwall (`S`, `au != uid`) that has an open passable facing neighbor
/// toward `foe_uid`, and `foe_uid` cannot walk+strike any fragile unshielded ally this turn.
pub fn is_spearwall_funnel_prey(
    b: &FlatBattleState,
    uid: usize,
    foe_uid: usize,
    foes: &[usize],
) -> bool {
    let _ = foes;
    if uid >= b.n_actors || foe_uid >= b.n_actors {
        return false;
    }
    let side = b.actors[uid].side;
    let fe = &b.actors[foe_uid];
    if !fe.alive()
        || fe.non_combatant()
        || fe.is_swallowed()
        || fe.side == side
        || fe.tile < 0
        || (fe.tile as usize) >= b.map.n_tiles
        || fe.morale == MORALE_FLEEING
        || fe.is_ranged()
        || fe.pri_max_r > 1
        || (fe.skills & (SK_THROW_NET | SK_HOOK | SK_REPEL)) != 0
        || zoc_count_at(b, fe.tile, fe.side) != 0
    {
        return false;
    }

    let mut has_funnel_spear = false;
    for au in 0..b.n_actors {
        if au == uid {
            continue;
        }
        let sp = &b.actors[au];
        if !sp.alive()
            || sp.non_combatant()
            || sp.is_swallowed()
            || sp.side != side
            || sp.tile < 0
            || (sp.tile as usize) >= b.map.n_tiles
            || (sp.effects & EFF_SPEARWALL) == 0
        {
            continue;
        }
        let ds = b.map.tile_dist(sp.tile, fe.tile);
        if !(2..=3).contains(&ds) {
            continue;
        }
        let sp_u = sp.tile as usize;
        let sp_lvl = b.map.levels[sp_u] as i32;
        for d in 0..6 {
            let nb = b.map.neighbors[sp_u][d];
            if nb < 0 || (nb as usize) >= b.map.n_tiles {
                continue;
            }
            let nbu = nb as usize;
            if b.occ_actor[nbu] < 0
                && b.map.static_blocked[nbu] == 0
                && (b.map.levels[nbu] as i32 - sp_lvl).abs() <= 1
                && b.map.tile_dist(nb, fe.tile) < ds
            {
                has_funnel_spear = true;
                break;
            }
        }
        if has_funnel_spear {
            break;
        }
    }
    if !has_funnel_spear {
        return false;
    }

    let fe_steps = ((fe.ap.max(fe.ap_max) as i32 - 4).max(0) / 2).clamp(0, 4)
        + if (fe.flags2 & FL2_HAS_CHARGE) != 0 { 1 } else { 0 };
    for au in 0..b.n_actors {
        let al = &b.actors[au];
        if al.alive()
            && !al.non_combatant()
            && !al.is_swallowed()
            && al.side == side
            && al.tile >= 0
            && !al.has_shield()
            && (al.is_ranged()
                || al.is_chief()
                || al.hp_pct() < 0.65
                || (al.body_arm as i32 + al.head_arm as i32) < 180)
        {
            if b.map.tile_dist(fe.tile, al.tile) <= fe_steps + 1 {
                return false;
            }
        }
    }
    true
}

/// True iff in Rounds 1-3 an unengaged actor `uid` without Spearwall should Wait to let a nearby
/// (`dist <= 2`) unacted allied Spearwall specialist raise Spearwall before `uid` steps forward.
pub fn has_pre_spearwall_yield_ally(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
) -> bool {
    if b.round > 3 || uid >= b.n_actors || b.tq_head >= b.tq_tail {
        return false;
    }
    let a = &b.actors[uid];
    if !a.alive()
        || a.non_combatant()
        || a.tile < 0
        || (a.tile as usize) >= b.map.n_tiles
        || zoc_count_at(b, a.tile, a.side) != 0
        || (a.skills & SK_SPEARWALL) != 0
        || a.wait_spent != 0
    {
        return false;
    }
    let side = a.side;
    for au in 0..b.n_actors {
        if !is_ready_pre_spearwall_ally(b, uid, side, au) {
            continue;
        }
        let al = &b.actors[au];
        if b.map.tile_dist(a.tile, al.tile) > 2 {
            continue;
        }
        for &fi in foes {
            if is_unengaged_melee_foe(b, fi)
                && (2..=4).contains(&b.map.tile_dist(al.tile, b.actors[fi].tile))
            {
                return true;
            }
        }
    }
    false
}

/// True iff in Rounds 1-3 a non-ranged non-Spearwall actor moving onto `tile` would stand
/// within `<= 4` hexes of an unacted allied Spearwall specialist and strictly closer to an unengaged
/// non-fleeing melee foe at `2..=4` hexes from that spearman (screening their Spearwall setup).
pub fn is_pre_spearwall_forward_screen_hex(
    b: &FlatBattleState,
    uid: usize,
    tile: i16,
    foes: &[usize],
) -> bool {
    if b.round > 3 || uid >= b.n_actors || tile < 0 || (tile as usize) >= b.map.n_tiles {
        return false;
    }
    let a = &b.actors[uid];
    if a.is_ranged() || (a.skills & SK_SPEARWALL) != 0 {
        return false;
    }
    let side = a.side;
    for au in 0..b.n_actors {
        if !is_ready_pre_spearwall_ally(b, uid, side, au) {
            continue;
        }
        let al = &b.actors[au];
        if b.map.tile_dist(tile, al.tile) > 4 {
            continue;
        }
        for &fi in foes {
            if is_unengaged_melee_foe(b, fi) {
                let fe_tile = b.actors[fi].tile;
                let df_al = b.map.tile_dist(al.tile, fe_tile);
                if (2..=4).contains(&df_al) && b.map.tile_dist(tile, fe_tile) < df_al {
                    return true;
                }
            }
        }
    }
    false
}

/// A flank is not part of a pending wall just because it is closer to a
/// distant enemy. Keep the adjacent ring and every shortest approach on
/// the spearman's layer open, including paths from an already acted foe.
pub(super) fn in_reserved_spearwall_lane(
    b: &FlatBattleState, uid: usize, tile: i16, foes: &[usize],
) -> bool {
    let a = &b.actors[uid];
    (0..b.n_actors).any(|ally| {
        if !is_ready_pre_spearwall_ally(b, uid, a.side, ally) { return false; }
        let spearman = &b.actors[ally];
        if !a.same_layer(spearman) { return false; }
        let offset = b.map.tile_dist(spearman.tile, tile);
        if offset <= 1 { return true; }
        if offset >= 4 { return false; }
        foes.iter().any(|&i| {
            let enemy = &b.actors[i];
            if !spearman.same_layer(enemy) || !is_unengaged_melee_foe(b, i) { return false; }
            let distance = b.map.tile_dist(spearman.tile, enemy.tile);
            distance <= 4 && distance == offset + b.map.tile_dist(tile, enemy.tile)
        })
    })
}
