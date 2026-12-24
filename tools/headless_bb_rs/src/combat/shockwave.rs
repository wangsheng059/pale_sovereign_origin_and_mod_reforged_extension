//! Displacement and control following a devastating attack.

use super::effects::validate_cover_ally_links;
use crate::state::*;

/// Gen 88 (#34): Exact `bgp_devastating_blow_skill.nut::shock` + `onUse` shockwave (runs on BOTH hit and miss!).
/// Shocks the 3 tiles behind `center_tile` first, then `center_tile` itself.
pub fn apply_devastating_shockwave(b: &mut FlatBattleState, atk_uid: usize, center_tile: i16) {
    if atk_uid >= b.n_actors || !b.actors[atk_uid].alive() || center_tile < 0 || (center_tile as usize) >= b.map.n_tiles {
        return;
    }
    let user_tile = b.actors[atk_uid].tile;
    if user_tile < 0 || (user_tile as usize) >= b.map.n_tiles {
        return;
    }
    let atk_side = b.actors[atk_uid].side;
    let mut dir_uc: Option<usize> = None;
    for d in 0..6 {
        if b.map.neighbors[user_tile as usize][d] == center_tile {
            dir_uc = Some(d);
            break;
        }
    }
    let mut shock_tiles: [i16; 4] = [-1; 4];
    let mut n_st = 0usize;
    if let Some(dir) = dir_uc {
        for d in [dir, (dir + 5) % 6, (dir + 1) % 6] {
            let bt = b.map.neighbors[center_tile as usize][d];
            if bt >= 0 && (bt as usize) < b.map.n_tiles {
                shock_tiles[n_st] = bt;
                n_st += 1;
            }
        }
    }
    shock_tiles[n_st] = center_tile;
    n_st += 1;

    for idx in 0..n_st {
        let st = shock_tiles[idx];
        if st < 0 || (st as usize) >= b.map.n_tiles {
            continue;
        }
        let occ = b.occ_actor[st as usize];
        if occ < 0 {
            continue;
        }
        let vu = occ as usize;
        if vu >= b.n_actors || !b.actors[vu].alive() || b.actors[vu].side == atk_side {
            continue;
        }
        // Knockback if not immune/rooted/indomitable/hold_steady
        if (b.actors[vu].flags & FL_IMM_KB) == 0
            && !b.actors[vu].is_rooted()
            && (b.actors[vu].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
        {
            let v_tile = b.actors[vu].tile;
            let cur_d = b.map.tile_dist(user_tile, v_tile);
            let mut kb_dest: i16 = -1;
            // Prefer exact away-direction fan matching `findTileToKnockBackTo(userTile, v_tile)`
            let mut best_dir_opt: Option<usize> = None;
            for d in 0..6 {
                if b.map.neighbors[user_tile as usize][d] == v_tile {
                    best_dir_opt = Some(d);
                    break;
                }
            }
            if let Some(d0) = best_dir_opt {
                for d in [d0, (d0 + 5) % 6, (d0 + 1) % 6] {
                    let cand = b.map.neighbors[v_tile as usize][d];
                    if cand >= 0
                        && b.occ_actor[cand as usize] < 0
                        && b.map.static_blocked[cand as usize] == 0
                        && b.map.levels[cand as usize] - b.map.levels[v_tile as usize] <= 1
                    {
                        kb_dest = cand;
                        break;
                    }
                }
            } else {
                let mut best_d = cur_d;
                for d in 0..6 {
                    let cand = b.map.neighbors[v_tile as usize][d];
                    if cand >= 0
                        && b.occ_actor[cand as usize] < 0
                        && b.map.static_blocked[cand as usize] == 0
                        && b.map.levels[cand as usize] - b.map.levels[v_tile as usize] <= 1
                    {
                        let nd = b.map.tile_dist(user_tile, cand);
                        if nd > best_d {
                            best_d = nd;
                            kb_dest = cand;
                        }
                    }
                }
            }
            if kb_dest >= 0 {
                // Clear defensive stances BEFORE teleporting!
                b.actors[vu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                if !super::mount::held_in_saddle(b, vu) {
                    b.occ_actor[v_tile as usize] = -1;
                    b.occ_actor[kb_dest as usize] = vu as i16;
                    b.actors[vu].tile = kb_dest;
                }
                validate_cover_ally_links(b, vu);
                b.refresh_dynamic_auras();
            }
        }
        // Regardless of whether knockback moved the target: 50% Stun (if !imm_stun & !indom/hold_steady) else Stagger!
        let stun = b.rng.randint(1, 2) == 1
            && (b.actors[vu].flags & FL_IMM_STUN) == 0
            && (b.actors[vu].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0;
        if stun {
            b.actors[vu].stun_turns = b.actors[vu].stun_turns.max(1);
            b.actors[vu].effects |= EFF_STUNNED;
            b.actors[vu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
            validate_cover_ally_links(b, vu);
        } else {
            b.actors[vu].stagger_turns = b.actors[vu].stagger_turns.max(1);
            b.actors[vu].effects |= EFF_STAGGERED;
        }
    }
}
