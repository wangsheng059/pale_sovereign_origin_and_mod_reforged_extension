//! Areas of effect and ally exposure for multi-target skills.

use super::focus::is_side_focus_target;
use super::threat::enemy_threat_score;
use crate::state::{FlatBattleState, FlatMap, MORALE_FLEEING};

/// The native enemy planner accepts a circular swing against two or more foes
/// with at most one ally in reach (g63rings). Friendly autopilot never opts in.
/// Return the first legal foe in navigator direction order, not the actor
/// with the highest single-target damage estimate.
pub(super) fn native_ring_target(
    b: &FlatBattleState,
    uid: usize,
    slot: Option<usize>,
    tiles: &[i16],
) -> Option<usize> {
    let a = &b.actors[uid];
    if b.is_mirror || (a.side == 1) == a.enemy_reply || slot.is_none() {
        return None;
    }
    let mut first = None;
    let mut n = 0;
    let mut friend = false;
    for &tile in tiles {
        if tile < 0 {
            continue;
        }
        let Ok(i) = usize::try_from(b.occ_actor[tile as usize]) else {
            continue;
        };
        let t = &b.actors[i];
        if !t.alive_on_map() || t.non_combatant() || !a.same_layer(t) {
            continue;
        }
        if t.side == a.side {
            if friend {
                return None;
            }
            friend = true;
        } else if b.tracks_foe(uid, i) {
            n += 1;
            if first.is_none()
                && b.is_root_skill_target_ok(uid, slot, crate::state::SSID_AOE_THRESH, i)
            {
                first = Some(i);
            }
        }
    }
    first.filter(|_| n >= 2)
}

/// Exact Battle Brothers 3-tile counterclockwise melee arc (`swing`, `rf_cleaving_swing`, `shatter`, `sweep`).
pub fn aoe_swing_tiles(map: &FlatMap, origin: i16, aim_tile: i16) -> ([i16; 3], usize) {
    let mut out = [-1i16; 3];
    let mut n = 0usize;
    if origin < 0 || aim_tile < 0 || (origin as usize) >= map.n_tiles || map.tile_dist(origin, aim_tile) != 1 {
        return (out, 0);
    }
    let ou = origin as usize;
    let orig_lvl = map.levels[ou];
    if (map.levels[aim_tile as usize] - orig_lvl).abs() > 1 {
        return (out, 0);
    }
    let Some(d0) = (0..6).find(|&d| map.neighbors[ou][d] == aim_tile) else {
        return (out, 0);
    };
    for off in [0usize, 5, 4] {
        let nb = map.neighbors[ou][(d0 + off) % 6];
        if nb >= 0 && (map.levels[nb as usize] - orig_lvl).abs() <= 1 {
            out[n] = nb;
            n += 1;
        }
    }
    (out, n)
}

/// Exact Battle Brothers 2-tile melee line split (`split`, `rf_cleaving_split`, `split_axe`, `ignite_firelance`).
pub fn aoe_split_tiles(map: &FlatMap, origin: i16, aim_tile: i16) -> ([i16; 2], usize) {
    let mut out = [-1i16; 2];
    if origin < 0 || aim_tile < 0 || (origin as usize) >= map.n_tiles || map.tile_dist(origin, aim_tile) != 1 {
        return (out, 0);
    }
    let ou = origin as usize;
    let orig_lvl = map.levels[ou];
    if (map.levels[aim_tile as usize] - orig_lvl).abs() > 1 {
        return (out, 0);
    }
    let Some(d0) = (0..6).find(|&d| map.neighbors[ou][d] == aim_tile) else {
        return (out, 0);
    };
    if (map.levels[aim_tile as usize] - orig_lvl).abs() > 1 {
        return (out, 0);
    }
    out[0] = aim_tile;
    let mut n = 1usize;
    let t2 = map.neighbors[aim_tile as usize][d0];
    if t2 >= 0 && (map.levels[t2 as usize] - orig_lvl).abs() <= 1 {
        out[1] = t2;
        n = 2;
    }
    (out, n)
}

/// Exact Battle Brothers `reap` (dist-2 12-tile ring `[0, 11, 10]` or dist-1 arc) OR `thresh` / `round_swing` (6-tile 360).
pub fn aoe_reap_or_thresh_tiles(map: &FlatMap, origin: i16, aim_tile: i16, is_reap: bool) -> ([i16; 6], usize) {
    let mut out = [-1i16; 6];
    let mut n = 0usize;
    if origin < 0 || (origin as usize) >= map.n_tiles {
        return (out, 0);
    }
    let ou = origin as usize;
    let orig_lvl = map.levels[ou];
    if !is_reap {
        for d in 0..6 {
            let nb = map.neighbors[ou][d];
            if nb >= 0 && (map.levels[nb as usize] - orig_lvl).abs() <= 1 {
                out[n] = nb;
                n += 1;
            }
        }
        return (out, n);
    }
    if aim_tile < 0 || (aim_tile as usize) >= map.n_tiles {
        return (out, 0);
    }
    if (map.levels[aim_tile as usize] - orig_lvl).abs() > 1 {
        return (out, 0);
    }
    let dist = map.tile_dist(origin, aim_tile);
    if dist == 1 {
        let (arc, na) = aoe_swing_tiles(map, origin, aim_tile);
        out[..na].copy_from_slice(&arc[..na]);
        return (out, na);
    }
    if dist == 2 {
        let mut ring2 = [-1i16; 12];
        let mut hit_idx: Option<usize> = None;
        for d in 0..6 {
            let mid = map.neighbors[ou][d];
            if mid < 0 {
                continue;
            }
            let mu = mid as usize;
            let c = map.neighbors[mu][d];
            if c >= 0 {
                ring2[2 * d] = c;
                if c == aim_tile {
                    hit_idx = Some(2 * d);
                }
            }
            let e = map.neighbors[mu][(d + 1) % 6];
            if e >= 0 {
                ring2[2 * d + 1] = e;
                if e == aim_tile {
                    hit_idx = Some(2 * d + 1);
                }
            }
        }
        if let Some(hi) = hit_idx {
            for off in [0usize, 11, 10] {
                let t = ring2[(hi + off) % 12];
                if t >= 0 && (map.levels[t as usize] - orig_lvl).abs() <= 1 {
                    out[n] = t;
                    n += 1;
                }
            }
        }
    }
    (out, n)
}

/// Exact Battle Brothers + Reforged `fire_handgonne` cone geometry (6 tiles normally, 9 tiles with `EFF_TAKE_AIM`).
pub fn handgonne_cone_tiles(map: &FlatMap, origin: i16, aim_tile: i16, has_take_aim: bool) -> ([i16; 9], usize) {
    let mut out = [-1i16; 9];
    let mut n = 0usize;
    if origin < 0 || aim_tile < 0 || (origin as usize) >= map.n_tiles || (aim_tile as usize) >= map.n_tiles {
        return (out, 0);
    }
    let dist = map.tile_dist(origin, aim_tile);
    if dist != 2 {
        return (out, 0);
    }
    let ou = origin as usize;
    let orig_lvl = map.levels[ou];
    let mut dir_opt: Option<usize> = None;
    for d in 0..6 {
        let mid = map.neighbors[ou][d];
        if mid < 0 {
            continue;
        }
        let mu = mid as usize;
        if map.neighbors[mu][d] == aim_tile || map.neighbors[mu][(d + 1) % 6] == aim_tile {
            dir_opt = Some(d);
            break;
        }
    }
    let Some(dir) = dir_opt else {
        return (out, 0);
    };
    if (map.levels[aim_tile as usize] - orig_lvl).abs() <= 1 {
        out[n] = aim_tile;
        n += 1;
    }
    let mut push_unique = |t: i16| {
        if t >= 0 && (map.levels[t as usize] - orig_lvl).abs() <= 1 && !out[..n].contains(&t) && n < 9 {
            out[n] = t;
            n += 1;
        }
    };
    let mut add_ray = |start: i16, start_dir: usize, fwd_dir: usize, num: usize| {
        let mut cur = start;
        let mut cd = start_dir;
        for _ in 0..num {
            if cur < 0 {
                break;
            }
            let nxt = map.neighbors[cur as usize][cd];
            if nxt < 0 {
                break;
            }
            push_unique(nxt);
            cur = nxt;
            cd = fwd_dir;
        }
    };
    let n_fwd = if has_take_aim { 2 } else { 1 };
    let n_side = if has_take_aim { 3 } else { 2 };
    add_ray(aim_tile, dir, dir, n_fwd);
    add_ray(aim_tile, (dir + 5) % 6, dir, n_side);
    add_ray(aim_tile, (dir + 1) % 6, dir, n_side);
    (out, n)
}

/// Count `(foes_hit, non_summon_allies_hit, primary_foe_uid, total_foe_score)` on an AoE tile set.
pub fn eval_aoe_tiles(b: &FlatBattleState, side: u8, tiles: &[i16]) -> (usize, usize, i16, f32) {
    eval_aoe_tiles_layer(b, side, tiles, None)
}

/// Layer-filtered `eval_aoe_tiles` (`None` = both layers, e.g. Arrow Rain; `Some(air)` = single height layer).
pub fn eval_aoe_tiles_layer(
    b: &FlatBattleState,
    side: u8,
    tiles: &[i16],
    air_layer: Option<bool>,
) -> (usize, usize, i16, f32) {
    let mut n_foes = 0usize;
    let mut n_allies = 0usize;
    let mut best_foe: i16 = -1;
    let mut best_sc = -1e9f32;
    let mut tot_sc = 0.0f32;
    for &t in tiles {
        if t < 0 || (t as usize) >= b.map.n_tiles {
            continue;
        }
        let occ = b.occ_actor[t as usize];
        if occ < 0 {
            continue;
        }
        let u = occ as usize;
        let act = &b.actors[u];
        if !act.alive() || act.non_combatant() {
            continue;
        }
        if let Some(air) = air_layer {
            if act.is_airborne() != air {
                continue;
            }
        }
        if act.side == side {
            n_allies += 1;
        } else if act.morale != MORALE_FLEEING {
            n_foes += 1;
            let s = enemy_threat_score(act)
                + (1.0 - act.hp_pct()) * 40.0
                + if is_side_focus_target(b, side, u) { 25.0 } else { 0.0 };
            tot_sc += s;
            if s > best_sc {
                best_sc = s;
                best_foe = u as i16;
            }
        }
    }
    (n_foes, n_allies, best_foe, tot_sc)
}
