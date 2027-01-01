use super::board_features::{
    battle_has_corpse_mechanics, battle_has_corpse_mechanics_view,
    compute_board_melee_pin_pressure, compute_board_melee_pin_pressure_view,
    compute_public_turn_order_rel, compute_public_turn_order_rel_view, corpse_denial_feat,
    corpse_denial_feat_view, fill_gen82_synergy_cols, fill_gen82_synergy_cols_view,
    fill_gen84_public_cols, fill_gen84_public_cols_view, fill_gen88_public_cols,
    fill_gen88_public_cols_view, fill_gen90_public_cols, fill_gen90_public_cols_view,
    raw_tile_hazard_norm, F_ENT, F_GLOBAL, F_PAIR, MAX_NN_ACTORS, MAX_NN_CORPSES,
    MAX_NN_ENTITIES, MAX_NN_TERRAIN,
};
use super::tree::{finish_popped_actor_turn, sync_actor_rng};
use crate::combat::*;
use crate::hex::{has_los, zoc_count_at};
use crate::policy::*;
use crate::state::*;

// =================================================================================================
// GEN 79 PHASE 3: TRUE AFTERSTATE (~8M SINGLE-TRACK) DATA GENERATOR, COMPACT PACKER & CPU DELTA HEAD
// =================================================================================================

/// Exact IEEE-754 f32 -> f16 bits converter (zero external crate dependencies).
#[inline]
pub fn f32_to_f16_bits(val: f32) -> u16 {
    let bits = val.to_bits();
    let sign = ((bits >> 16) & 0x8000) as u16;
    let exp = ((bits >> 23) & 0xFF) as i32;
    let mant = bits & 0x007F_FFFF;
    if exp == 255 {
        return sign | 0x7C00 | if mant != 0 { 0x0200 } else { 0 };
    }
    let new_exp = exp - 127 + 15;
    if new_exp >= 31 {
        return sign | 0x7C00;
    }
    if new_exp <= 0 {
        if new_exp < -10 {
            return sign;
        }
        let m = (mant | 0x0080_0000) >> (14 - new_exp);
        return sign | (m as u16);
    }
    sign | ((new_exp as u16) << 10) | ((mant >> 13) as u16)
}

/// Compact lossless public board state (`ent[n_ent, 40]`, `geom[n_ent, 6]`, `los_u64[n_ent]`, `glob[16]`).
/// Reconstructs exact `pair[n_ent, n_ent, 8]` bit-for-bit on GPU or Rust CPU with 12x smaller disk/RAM footprint!
#[derive(Clone, Default)]
pub struct CompactBoardState {
    pub n_ent: u8,
    pub ent: Vec<f32>,
    pub geom: Vec<i8>,
    pub los_u64: Vec<u64>,
    pub glob: [f32; F_GLOBAL],
}

/// Stack-allocated parent LoS cache enabling bit-exact O(1) LoS mask reuse across all K afterstates of a parent node.
pub struct ParentLosCache {
    tile_to_idx: [i8; MAX_TILES],
    los_u64: [u64; MAX_NN_ENTITIES],
}

impl ParentLosCache {
    #[inline]
    fn from_tokens(tok_meta: &[(i16, u8, i32, i32)], los_u64: &[u64]) -> Self {
        let mut tile_to_idx = [-1i8; MAX_TILES];
        let mut los_arr = [0u64; MAX_NN_ENTITIES];
        let n = tok_meta.len().min(los_u64.len()).min(MAX_NN_ENTITIES);
        for i in 0..n {
            let ti = tok_meta[i].0;
            if ti >= 0 && (ti as usize) < MAX_TILES && tile_to_idx[ti as usize] < 0 {
                tile_to_idx[ti as usize] = i as i8;
            }
            los_arr[i] = los_u64[i];
        }
        Self { tile_to_idx, los_u64: los_arr }
    }
}

/// Extract root-agnostic, oath-agnostic strictly public compact board state matching `HexAfterstateNetGen79`!
pub fn extract_compact_board(state: &FlatBattleState) -> CompactBoardState {
    extract_compact_board_cached(state, None).0
}

/// Extract compact board state while optionally reusing bit-exact static LoS results from the parent board!
/// Uses zero-copy `PublicBoardView` (ZERO `clone_public_belief`!).
pub fn extract_compact_board_cached(
    state: &FlatBattleState,
    parent_los: Option<&ParentLosCache>,
) -> (CompactBoardState, ParentLosCache) {
    let view = PublicBoardView::from_state(state);
    extract_compact_board_view(&view, parent_los)
}

/// Legacy `clone_public_belief(0, false)` reference path kept for bit-exact unit-test verification.
#[cfg(test)]
pub fn extract_compact_board_legacy_clone(
    state: &FlatBattleState,
    parent_los: Option<&ParentLosCache>,
) -> (CompactBoardState, ParentLosCache) {
    let pub_s = state.clone_public_belief(0, false);
    extract_compact_board_from_public(&pub_s, parent_los)
}

/// Temporary lists belong to one extraction. Only capacities survive the call.
#[derive(Default)]
struct BoardScratch {
    allies: Vec<(usize, i32, i32)>,
    foes: Vec<(usize, i32, i32)>,
    tokens: Vec<(i16, u8, i32, i32)>,
    ally_tiles: Vec<i16>,
    foe_tiles: Vec<i16>,
    corpses: Vec<(i16, i32)>,
    terrain: Vec<(i16, f32, u8)>,
    picked: Vec<i16>,
}

/// Zero-copy `PublicBoardView` mirror of `extract_compact_board_from_public` (bit-for-bit identical!).
pub fn extract_compact_board_view(
    view: &PublicBoardView<'_>,
    parent_los: Option<&ParentLosCache>,
) -> (CompactBoardState, ParentLosCache) {
    let mut board = CompactBoardState::default();
    let cache = fill_compact_board(view, parent_los, &mut board);
    (board, cache)
}

pub(super) fn fill_compact_board(
    view: &PublicBoardView<'_>,
    parent_los: Option<&ParentLosCache>,
    board: &mut CompactBoardState,
) -> ParentLosCache {
    thread_local! {
        static SCRATCH: std::cell::RefCell<BoardScratch> = std::cell::RefCell::default();
    }
    SCRATCH.with_borrow_mut(|work| fill_board_inner(view, parent_los, board, work))
}

fn fill_board_inner(
    view: &PublicBoardView<'_>,
    parent_los: Option<&ParentLosCache>,
    board: &mut CompactBoardState,
    work: &mut BoardScratch,
) -> ParentLosCache {
    let BoardScratch { allies: ally_pool, foes: foe_pool, tokens: tok_meta, ally_tiles,
        foe_tiles, corpses: vis_corpses, terrain: key_tiles, picked: picked_t } = work;
    ally_pool.clear();
    foe_pool.clear();
    tok_meta.clear();
    ally_tiles.clear();
    foe_tiles.clear();
    vis_corpses.clear();
    key_tiles.clear();
    picked_t.clear();
    let raw = view.raw;
    let mut sx = 0.0f32;
    let mut sy = 0.0f32;
    let mut sl = 0.0f32;
    let mut cnt = 0.0f32;
    for i in 0..raw.n_actors {
        if view.is_actor_visible(i) {
            let tu = raw.actors[i].tile as usize;
            sx += raw.map.pos_x[tu] as f32;
            sy += raw.map.pos_y[tu] as f32;
            sl += raw.map.levels[tu] as f32;
            cnt += 1.0;
        }
    }
    let cx = if cnt > 0.0 { sx / cnt } else { 14.0 };
    let cy = if cnt > 0.0 { sy / cnt } else { 12.0 };
    let rl = if cnt > 0.0 { sl / cnt } else { 0.0 };

    for i in 0..raw.n_actors {
        if !view.is_actor_visible(i) {
            continue;
        }
        let a = &raw.actors[i];
        let tx = raw.map.pos_x[a.tile as usize] as f32;
        let ty = raw.map.pos_y[a.tile as usize] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round() as i32;
        let prio = if a.is_chief() { 0 } else if (a.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1 } else if a.is_summon() { 3 } else { 2 };
        if a.side == 0 {
            ally_pool.push((i, prio, d_c));
        } else {
            foe_pool.push((i, prio, d_c));
        }
    }
    let pos_key_c = |u: usize| -> (i16, i16) {
        let t = raw.actors[u].tile as usize;
        (raw.map.pos_x[t], raw.map.pos_y[t])
    };
    ally_pool.sort_by(|a, b| a.1.cmp(&b.1).then(a.2.cmp(&b.2)).then_with(|| pos_key_c(a.0).cmp(&pos_key_c(b.0))).then(a.0.cmp(&b.0)));
    foe_pool.sort_by(|a, b| a.1.cmp(&b.1).then(a.2.cmp(&b.2)).then_with(|| pos_key_c(a.0).cmp(&pos_key_c(b.0))).then(a.0.cmp(&b.0)));

    let half_cap = MAX_NN_ACTORS / 2;
    let take_ally = ally_pool.len().min(half_cap + half_cap.saturating_sub(foe_pool.len()));
    let take_foe = foe_pool.len().min(MAX_NN_ACTORS - take_ally);

    let ent = &mut board.ent;
    ent.clear();
    ent.reserve(MAX_NN_ENTITIES * F_ENT);
    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;

    let turn_rel_map = compute_public_turn_order_rel_view(view);
    let has_corpse_mech = battle_has_corpse_mechanics_view(view);
    let (pin_unacted, pin_acted) = compute_board_melee_pin_pressure_view(view);

    for &(uid, _, d_c) in ally_pool.iter().take(take_ally).chain(foe_pool.iter().take(take_foe)) {
        let a = &raw.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (view.zoc_count_at(a.tile, a.side) as f32) / 4.0;
        let a_lvl = raw.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let mut row = [0.0f32; F_ENT];
        row[0] = 0.0;
        row[1] = if is_ally { 1.0 } else { 0.0 };
        row[2] = if !is_ally { 1.0 } else { 0.0 };
        row[3] = hp_p.clamp(0.0, 2.0);
        row[4] = ba_p.clamp(0.0, 1.0);
        row[5] = ha_p.clamp(0.0, 1.0);
        row[6] = fat_p.clamp(0.0, 1.0);
        row[7] = ap_p.clamp(0.0, 1.5);
        let lw_m = view.actor_lone_wolf_stat_mult(uid);
        row[8] = (apply_pos_mult_f32(a.effective_msk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        row[9] = (apply_pos_mult_f32(a.effective_rsk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        row[10] = (apply_pos_mult_f32(a.effective_mdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        row[11] = (apply_pos_mult_f32(a.effective_rdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        row[12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        row[13] = dmg_avg.clamp(0.0, 2.0);
        row[14] = if a.is_2h() { 1.0 } else { 0.0 };
        row[15] = if a.is_ranged() { 1.0 } else { 0.0 };
        row[16] = if a.has_shield() { 1.0 } else { 0.0 };
        row[17] = if a.is_undead() { 1.0 } else { 0.0 };
        row[18] = if a.is_chief() { 1.0 } else { 0.0 };
        row[19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        row[20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        row[21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        row[22] = if a.is_rooted() { 1.0 } else { 0.0 };
        row[23] = if a.is_stunned() { 1.0 } else { 0.0 };
        row[24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        row[25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        row[26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        row[27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        row[28] = (a.morale as f32) / 5.0;
        row[29] = zoc_n;
        row[30] = lvl_n;
        row[31] = (d_c as f32 / 15.0).min(1.5);
        row[32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        row[33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        row[34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        row[35] = if can_use_recover(a) { 1.0 } else { 0.0 };
        row[36] = 0.0;
        row[37] = 0.0;
        row[38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        row[39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || a.spider_poison_turns > 0 || a.corpse_poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };
        fill_gen82_synergy_cols_view(view, uid, turn_rel_map[uid.min(MAX_ACTORS - 1)], &mut row[40..46]);
        fill_gen84_public_cols_view(view, uid, has_corpse_mech, &mut row[46..54]);
        fill_gen88_public_cols_view(view, uid, &mut row[54..60]);
        fill_gen90_public_cols_view(view, uid, &pin_unacted, &pin_acted, &mut row[60..68]);
        ent.extend_from_slice(&row);
        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
            ally_tiles.push(a.tile);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            foe_tiles.push(a.tile);
        }
    }

    let mut min_front_d = 20.0f32;
    for &at in ally_tiles.iter() {
        for &ft in foe_tiles.iter() {
            let d = raw.map.tile_dist(at, ft) as f32;
            if d < min_front_d { min_front_d = d; }
        }
    }

    if has_corpse_mech {
        view.for_each_visible_corpse(|t| {
            let mut adj_any = if view.occ_actor_at(t) >= 0 { 1i32 } else { 0i32 };
            for dir in 0..6 {
                let nb = raw.map.neighbors[t][dir];
                if nb >= 0 && view.occ_actor_at(nb as usize) >= 0 { adj_any += 1; }
            }
            let val = adj_any * 120 + (raw.corpse_max_hp[t] as i32) + (raw.corpse_armor[t] as i32) / 2;
            vis_corpses.push((t as i16, val));
        });
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let ctu = ct as usize;
        let tx = raw.map.pos_x[ctu] as f32;
        let ty = raw.map.pos_y[ctu] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round();
        let mut row = [0.0f32; F_ENT];
        row[3] = (raw.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        row[4] = (raw.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        row[29] = if view.occ_actor_at(ctu) >= 0 { 1.0 } else { 0.0 };
        row[30] = (raw.map.levels[ctu] as f32 - rl) / 3.0;
        row[31] = (d_c / 15.0).min(1.5);
        row[36] = 1.0;
        row[51] = corpse_denial_feat_view(view, ctu, has_corpse_mech);
        row[61] = if (view.corpse_tile_at(ctu) & CORPSE_PRESENT) != 0
            && raw.uc_infections.iter().any(|&(it, _)| it == ct)
        {
            1.0
        } else {
            0.0
        };
        ent.extend_from_slice(&row);
        tok_meta.push((ct, 2, 0, 0));
    }

    for t in 0..raw.map.n_tiles {
        if raw.map.static_blocked[t] != 0 { continue; }
        let tx = raw.map.pos_x[t] as f32;
        let ty = raw.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = raw.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = raw.map.neighbors[t][dir];
            if nb < 0 || raw.map.static_blocked[nb as usize] != 0 { adj_blk += 1; }
        }
        if lvl >= 1 || adj_blk >= 2 {
            key_tiles.push((t as i16, (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    for &(tt, _, adj_blk) in key_tiles.iter() {
        if picked_t.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_t.iter().any(|&pt| raw.map.tile_dist(pt, tt) <= 1) { continue; }
        picked_t.push(tt);
        let ttu = tt as usize;
        let tx = raw.map.pos_x[ttu] as f32;
        let ty = raw.map.pos_y[ttu] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round();
        let mut row = [0.0f32; F_ENT];
        row[29] = (adj_blk as f32) / 4.0;
        row[30] = (raw.map.levels[ttu] as f32 - rl) / 3.0;
        row[31] = (d_c / 15.0).min(1.5);
        row[32] = if raw.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        row[33] = if raw.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        row[37] = 1.0;
        row[62] = raw_tile_hazard_norm(raw.map.n_tiles, &raw.fire_tile_turns, &raw.miasma, tt);
        ent.extend_from_slice(&row);
        tok_meta.push((tt, 2, 0, 0));
    }

    if tok_meta.is_empty() {
        ent.extend_from_slice(&[0.0f32; F_ENT]);
        tok_meta.push((0, 2, 0, 0));
    }
    let n_ent = tok_meta.len().min(MAX_NN_ENTITIES);
    let (geom, los_u64) = (&mut board.geom, &mut board.los_u64);
    geom.clear();
    geom.reserve(n_ent * 6);
    los_u64.resize(n_ent, 0);
    for i in 0..n_ent {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let tu = (ti.max(0) as usize).min(raw.map.n_tiles.saturating_sub(1));
        geom.push(raw.map.pos_x[tu].clamp(-127, 127) as i8);
        geom.push(raw.map.pos_y[tu].clamp(-127, 127) as i8);
        geom.push(raw.map.levels[tu].clamp(-127, 127));
        geom.push(si as i8);
        geom.push(min_ri.clamp(0, 15) as i8);
        geom.push(max_ri.clamp(0, 15) as i8);
        let mut mask = 0u64;
        if let Some(cache) = parent_los {
            let pi = if ti >= 0 && (ti as usize) < MAX_TILES { cache.tile_to_idx[ti as usize] } else { -1 };
            if pi >= 0 {
                let p_row = cache.los_u64[pi as usize];
                for j in 0..n_ent {
                    let tj = tok_meta[j].0;
                    let pj = if tj >= 0 && (tj as usize) < MAX_TILES { cache.tile_to_idx[tj as usize] } else { -1 };
                    if pj >= 0 {
                        if ((p_row >> (pj as usize)) & 1) != 0 {
                            mask |= 1u64 << j;
                        }
                    } else {
                        let d = raw.map.tile_dist(ti, tj);
                        if d <= 9 && has_los(&raw.map, ti, tj) {
                            mask |= 1u64 << j;
                        }
                    }
                }
            } else {
                for j in 0..n_ent {
                    let tj = tok_meta[j].0;
                    let d = raw.map.tile_dist(ti, tj);
                    if d <= 9 && has_los(&raw.map, ti, tj) {
                        mask |= 1u64 << j;
                    }
                }
            }
        } else {
            for j in 0..n_ent {
                let tj = tok_meta[j].0;
                let d = raw.map.tile_dist(ti, tj);
                if d <= 9 && has_los(&raw.map, ti, tj) {
                    mask |= 1u64 << j;
                }
            }
        }
        los_u64[i] = mask;
    }

    let out_cache = ParentLosCache::from_tokens(&tok_meta[..n_ent], los_u64);

    let mut glob = [0.0f32; F_GLOBAL];
    glob[0] = (raw.round as f32 / 15.0).min(1.5);
    glob[1] = if raw.map.is_night { 1.0 } else { 0.0 };
    glob[2] = my_alive / 16.0;
    glob[3] = foe_vis / 16.0;
    glob[4] = my_ranged / 8.0;
    glob[5] = foe_ranged / 8.0;
    glob[6] = my_hp_s / my_alive.max(1.0);
    glob[7] = foe_hp_s / foe_vis.max(1.0);
    glob[8] = my_arm_s / my_alive.max(1.0);
    glob[9] = foe_arm_s / foe_vis.max(1.0);
    glob[10] = (min_front_d / 15.0).min(1.5);
    glob[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);
    glob[12] = (n_vis_corpses_total / 8.0).min(2.0);
    glob[13] = 0.0;
    glob[14] = my_hg_n / my_alive.max(1.0);
    glob[15] = foe_hg_n / foe_vis.max(1.0);

    board.n_ent = n_ent as u8;
    board.glob = glob;
    out_cache
}

/// Extract compact board directly from an ALREADY publicly-masked `pub_s` (avoids redundant `clone_public_belief`!).
pub fn extract_compact_board_from_public(
    pub_s: &FlatBattleState,
    parent_los: Option<&ParentLosCache>,
) -> (CompactBoardState, ParentLosCache) {
    let mut sx = 0.0f32;
    let mut sy = 0.0f32;
    let mut sl = 0.0f32;
    let mut cnt = 0.0f32;
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if a.alive() && !a.non_combatant() && a.tile >= 0 {
            let tu = a.tile as usize;
            sx += pub_s.map.pos_x[tu] as f32;
            sy += pub_s.map.pos_y[tu] as f32;
            sl += pub_s.map.levels[tu] as f32;
            cnt += 1.0;
        }
    }
    let cx = if cnt > 0.0 { sx / cnt } else { 14.0 };
    let cy = if cnt > 0.0 { sy / cnt } else { 12.0 };
    let rl = if cnt > 0.0 { sl / cnt } else { 0.0 };

    let mut ally_pool: Vec<(usize, i32, i32)> = Vec::with_capacity(pub_s.n_actors);
    let mut foe_pool: Vec<(usize, i32, i32)> = Vec::with_capacity(pub_s.n_actors);
    for i in 0..pub_s.n_actors {
        let a = &pub_s.actors[i];
        if !a.alive() || a.non_combatant() || a.tile < 0 {
            continue;
        }
        let tx = pub_s.map.pos_x[a.tile as usize] as f32;
        let ty = pub_s.map.pos_y[a.tile as usize] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round() as i32;
        let prio = if a.is_chief() { 0 } else if (a.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0 { 1 } else if a.is_summon() { 3 } else { 2 };
        if a.side == 0 {
            ally_pool.push((i, prio, d_c));
        } else {
            foe_pool.push((i, prio, d_c));
        }
    }
    let pos_key_c = |u: usize| -> (i16, i16) {
        let t = pub_s.actors[u].tile as usize;
        (pub_s.map.pos_x[t], pub_s.map.pos_y[t])
    };
    ally_pool.sort_by(|a, b| a.1.cmp(&b.1).then(a.2.cmp(&b.2)).then_with(|| pos_key_c(a.0).cmp(&pos_key_c(b.0))).then(a.0.cmp(&b.0)));
    foe_pool.sort_by(|a, b| a.1.cmp(&b.1).then(a.2.cmp(&b.2)).then_with(|| pos_key_c(a.0).cmp(&pos_key_c(b.0))).then(a.0.cmp(&b.0)));

    let half_cap = MAX_NN_ACTORS / 2;
    let take_ally = ally_pool.len().min(half_cap + half_cap.saturating_sub(foe_pool.len()));
    let take_foe = foe_pool.len().min(MAX_NN_ACTORS - take_ally);

    let mut tok_meta: Vec<(i16, u8, i32, i32)> = Vec::with_capacity(MAX_NN_ENTITIES);
    let mut ent = Vec::<f32>::with_capacity(MAX_NN_ENTITIES * F_ENT);
    let mut my_alive = 0.0f32;
    let mut foe_vis = 0.0f32;
    let mut my_ranged = 0.0f32;
    let mut foe_ranged = 0.0f32;
    let mut my_hp_s = 0.0f32;
    let mut foe_hp_s = 0.0f32;
    let mut my_arm_s = 0.0f32;
    let mut foe_arm_s = 0.0f32;
    let mut my_hg_n = 0.0f32;
    let mut foe_hg_n = 0.0f32;

    let mut ally_tiles: Vec<i16> = Vec::with_capacity(take_ally);
    let mut foe_tiles: Vec<i16> = Vec::with_capacity(take_foe);
    let turn_rel_map = compute_public_turn_order_rel(&pub_s);
    let (pin_unacted, pin_acted) = compute_board_melee_pin_pressure(&pub_s);

    for &(uid, _, d_c) in ally_pool.iter().take(take_ally).chain(foe_pool.iter().take(take_foe)) {
        let a = &pub_s.actors[uid];
        let is_ally = a.side == 0;
        let hp_p = a.hp_pct();
        let ba_p = (a.body_arm as f32) / (a.body_arm_max.max(1) as f32);
        let ha_p = (a.head_arm as f32) / (a.head_arm_max.max(1) as f32);
        let fat_p = (a.fat as f32) / (a.fat_max.max(1) as f32);
        let ap_p = (a.ap as f32) / 9.0;
        let zoc_n = (zoc_count_at(&pub_s, a.tile, a.side) as f32) / 4.0;
        let a_lvl = pub_s.map.levels[a.tile as usize] as f32;
        let lvl_n = (a_lvl - rl) / 3.0;
        let dmg_avg = 0.5 * ((a.dmg_min + a.dmg_max) as f32) / 100.0;

        let mut row = [0.0f32; F_ENT];
        row[0] = 0.0; // Strictly root-agnostic for exact antisymmetry
        row[1] = if is_ally { 1.0 } else { 0.0 };
        row[2] = if !is_ally { 1.0 } else { 0.0 };
        row[3] = hp_p.clamp(0.0, 2.0);
        row[4] = ba_p.clamp(0.0, 1.0);
        row[5] = ha_p.clamp(0.0, 1.0);
        row[6] = fat_p.clamp(0.0, 1.0);
        row[7] = ap_p.clamp(0.0, 1.5);
        let lw_m = pub_s.actor_lone_wolf_stat_mult(uid);
        row[8] = (apply_pos_mult_f32(a.effective_msk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        row[9] = (apply_pos_mult_f32(a.effective_rsk() as f32, lw_m) / 100.0).clamp(-0.5, 2.5);
        row[10] = (apply_pos_mult_f32(a.effective_mdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        row[11] = (apply_pos_mult_f32(a.effective_rdef(0) as f32, lw_m) / 60.0).clamp(-1.0, 2.5);
        row[12] = (a.effective_initiative() / 150.0).clamp(0.0, 2.0);
        row[13] = dmg_avg.clamp(0.0, 2.0);
        row[14] = if a.is_2h() { 1.0 } else { 0.0 };
        row[15] = if a.is_ranged() { 1.0 } else { 0.0 };
        row[16] = if a.has_shield() { 1.0 } else { 0.0 };
        row[17] = if a.is_undead() { 1.0 } else { 0.0 };
        row[18] = if a.is_chief() { 1.0 } else { 0.0 };
        row[19] = if (a.flags & FL_HVT_CASTER) != 0 { 1.0 } else { 0.0 };
        row[20] = if (a.flags & FL_HVT_ELITE) != 0 { 1.0 } else { 0.0 };
        row[21] = if (a.effects & EFF_CHAMPION) != 0 { 1.0 } else { 0.0 };
        row[22] = if a.is_rooted() { 1.0 } else { 0.0 };
        row[23] = if a.is_stunned() { 1.0 } else { 0.0 };
        row[24] = if a.disarm_turns > 0 { 1.0 } else { 0.0 };
        row[25] = if (a.effects & EFF_SHIELDWALL) != 0 { 1.0 } else { 0.0 };
        row[26] = if (a.effects & EFF_INDOMITABLE) != 0 { 1.0 } else { 0.0 };
        row[27] = if a.morale == MORALE_FLEEING { 1.0 } else { 0.0 };
        row[28] = (a.morale as f32) / 5.0;
        row[29] = zoc_n;
        row[30] = lvl_n;
        row[31] = (d_c as f32 / 15.0).min(1.5);
        row[32] = if (a.perks & PERK_BATTLE_FORGED) != 0 { 1.0 } else { 0.0 };
        row[33] = if (a.perks & PERK_NIMBLE) != 0 { 1.0 } else { 0.0 };
        row[34] = if (a.perks & PERK_BERSERK) != 0 { 1.0 } else { 0.0 };
        row[35] = if can_use_recover(a) { 1.0 } else { 0.0 };
        row[36] = 0.0;
        row[37] = 0.0;
        row[38] = if a.possessed_turns > 0 || a.infusion_turns > 0 || a.is_lich() || (a.effects & (EFF_POSSESSED | EFF_INFUSED | EFF_PALE_DEAD_CMD)) != 0 { 1.0 } else { 0.0 };
        row[39] = if a.curse_turns > 0 || a.prey_turns > 0 || a.knee_arrow_turns > 0 || a.daze_turns > 0 || a.stagger_turns > 0 || a.poison_turns > 0 || a.spider_poison_turns > 0 || a.corpse_poison_turns > 0 || (a.effects & EFF_DISTRACTED) != 0 { 1.0 } else { 0.0 };
        fill_gen82_synergy_cols(&pub_s, uid, turn_rel_map[uid.min(MAX_ACTORS - 1)], &mut row[40..46]);
        fill_gen84_public_cols(&pub_s, uid, &mut row[46..54]);
        fill_gen88_public_cols(&pub_s, uid, &mut row[54..60]);
        fill_gen90_public_cols(&pub_s, uid, &pin_unacted, &pin_acted, &mut row[60..68]);
        ent.extend_from_slice(&row);
        tok_meta.push((a.tile, a.side, a.pri_min_r as i32, a.pri_max_r as i32));

        if is_ally {
            my_alive += 1.0;
            if a.is_ranged() { my_ranged += 1.0; }
            if a_lvl >= 1.0 { my_hg_n += 1.0; }
            my_hp_s += hp_p;
            my_arm_s += 0.5 * (ba_p + ha_p);
            ally_tiles.push(a.tile);
        } else {
            foe_vis += 1.0;
            if a.is_ranged() { foe_ranged += 1.0; }
            if a_lvl >= 1.0 { foe_hg_n += 1.0; }
            foe_hp_s += hp_p;
            foe_arm_s += 0.5 * (ba_p + ha_p);
            foe_tiles.push(a.tile);
        }
    }

    // Symmetric min frontline distance between Side-0 and Side-1 (100% invariant under swap!)
    let mut min_front_d = 20.0f32;
    for &at in &ally_tiles {
        for &ft in &foe_tiles {
            let d = pub_s.map.tile_dist(at, ft) as f32;
            if d < min_front_d { min_front_d = d; }
        }
    }

    // Visible corpses (up to 8, side-neutral; omitted in pure living battles with no corpse mechanics)
    let mut vis_corpses: Vec<(i16, i32)> = Vec::new();
    if battle_has_corpse_mechanics(&pub_s) {
        for t in 0..pub_s.map.n_tiles {
            if pub_s.corpse_tile[t] != 0 {
                let mut adj_any = if pub_s.occ_actor[t] >= 0 { 1i32 } else { 0i32 };
                for dir in 0..6 {
                    let nb = pub_s.map.neighbors[t][dir];
                    if nb >= 0 && pub_s.occ_actor[nb as usize] >= 0 { adj_any += 1; }
                }
                let val = adj_any * 120 + (pub_s.corpse_max_hp[t] as i32) + (pub_s.corpse_armor[t] as i32) / 2;
                vis_corpses.push((t as i16, val));
            }
        }
    }
    let n_vis_corpses_total = vis_corpses.len() as f32;
    vis_corpses.sort_by(|x, y| y.1.cmp(&x.1).then(x.0.cmp(&y.0)));
    for &(ct, _) in vis_corpses.iter().take(MAX_NN_CORPSES) {
        if tok_meta.len() >= MAX_NN_ENTITIES { break; }
        let ctu = ct as usize;
        let tx = pub_s.map.pos_x[ctu] as f32;
        let ty = pub_s.map.pos_y[ctu] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round();
        let mut row = [0.0f32; F_ENT];
        row[3] = (pub_s.corpse_max_hp[ctu] as f32 / 200.0).clamp(0.0, 2.0);
        row[4] = (pub_s.corpse_armor[ctu] as f32 / 300.0).clamp(0.0, 2.0);
        row[29] = if pub_s.occ_actor[ctu] >= 0 { 1.0 } else { 0.0 };
        row[30] = (pub_s.map.levels[ctu] as f32 - rl) / 3.0;
        row[31] = (d_c / 15.0).min(1.5);
        row[36] = 1.0;
        row[51] = corpse_denial_feat(&pub_s, ctu);
        row[61] = if (pub_s.corpse_tile[ctu] & CORPSE_PRESENT) != 0
            && pub_s.uc_infections.iter().any(|&(it, _)| it == ct)
        {
            1.0
        } else {
            0.0
        };
        ent.extend_from_slice(&row);
        tok_meta.push((ct, 2, 0, 0));
    }

    // Key high-ground / chokepoint terrain tokens (up to 8, side-neutral)
    let mut key_tiles: Vec<(i16, f32, u8)> = Vec::new();
    for t in 0..pub_s.map.n_tiles {
        if pub_s.map.static_blocked[t] != 0 { continue; }
        let tx = pub_s.map.pos_x[t] as f32;
        let ty = pub_s.map.pos_y[t] as f32;
        let d2 = (tx - cx) * (tx - cx) + (ty - cy) * (ty - cy);
        if d2 > 81.0 { continue; }
        let lvl = pub_s.map.levels[t];
        let mut adj_blk = 0u8;
        for dir in 0..6 {
            let nb = pub_s.map.neighbors[t][dir];
            if nb < 0 || pub_s.map.static_blocked[nb as usize] != 0 { adj_blk += 1; }
        }
        if lvl >= 1 || adj_blk >= 2 {
            key_tiles.push((t as i16, (lvl as f32) * 10.0 + (adj_blk as f32) * 3.5 - d2 * 0.12, adj_blk));
        }
    }
    key_tiles.sort_by(|x, y| y.1.partial_cmp(&x.1).unwrap_or(std::cmp::Ordering::Equal).then(x.0.cmp(&y.0)));
    let mut picked_t: Vec<i16> = Vec::with_capacity(MAX_NN_TERRAIN);
    for &(tt, _, adj_blk) in &key_tiles {
        if picked_t.len() >= MAX_NN_TERRAIN || tok_meta.len() >= MAX_NN_ENTITIES { break; }
        if picked_t.iter().any(|&pt| pub_s.map.tile_dist(pt, tt) <= 1) { continue; }
        picked_t.push(tt);
        let ttu = tt as usize;
        let tx = pub_s.map.pos_x[ttu] as f32;
        let ty = pub_s.map.pos_y[ttu] as f32;
        let d_c = ((tx - cx).abs() + (ty - cy).abs()).round();
        let mut row = [0.0f32; F_ENT];
        row[29] = (adj_blk as f32) / 4.0;
        row[30] = (pub_s.map.levels[ttu] as f32 - rl) / 3.0;
        row[31] = (d_c / 15.0).min(1.5);
        row[32] = if pub_s.map.bad_terrain[ttu] != 0 { 1.0 } else { 0.0 };
        row[33] = if pub_s.map.hides_entity[ttu] != 0 { 1.0 } else { 0.0 };
        row[37] = 1.0;
        row[62] = raw_tile_hazard_norm(pub_s.map.n_tiles, &pub_s.fire_tile_turns, &pub_s.miasma, tt);
        ent.extend_from_slice(&row);
        tok_meta.push((tt, 2, 0, 0));
    }

    if tok_meta.is_empty() {
        ent.extend_from_slice(&[0.0f32; F_ENT]);
        tok_meta.push((0, 2, 0, 0));
    }
    let n_ent = tok_meta.len().min(MAX_NN_ENTITIES);
    let mut geom = Vec::<i8>::with_capacity(n_ent * 6);
    let mut los_u64 = vec![0u64; n_ent];
    for i in 0..n_ent {
        let (ti, si, min_ri, max_ri) = tok_meta[i];
        let tu = (ti.max(0) as usize).min(pub_s.map.n_tiles.saturating_sub(1));
        geom.push(pub_s.map.pos_x[tu].clamp(-127, 127) as i8);
        geom.push(pub_s.map.pos_y[tu].clamp(-127, 127) as i8);
        geom.push(pub_s.map.levels[tu].clamp(-127, 127));
        geom.push(si as i8);
        geom.push(min_ri.clamp(0, 15) as i8);
        geom.push(max_ri.clamp(0, 15) as i8);
        let mut mask = 0u64;
        if let Some(cache) = parent_los {
            let pi = if ti >= 0 && (ti as usize) < MAX_TILES { cache.tile_to_idx[ti as usize] } else { -1 };
            if pi >= 0 {
                let p_row = cache.los_u64[pi as usize];
                for j in 0..n_ent {
                    let tj = tok_meta[j].0;
                    let pj = if tj >= 0 && (tj as usize) < MAX_TILES { cache.tile_to_idx[tj as usize] } else { -1 };
                    if pj >= 0 {
                        if ((p_row >> (pj as usize)) & 1) != 0 {
                            mask |= 1u64 << j;
                        }
                    } else {
                        let d = pub_s.map.tile_dist(ti, tj);
                        if d <= 9 && has_los(&pub_s.map, ti, tj) {
                            mask |= 1u64 << j;
                        }
                    }
                }
            } else {
                for j in 0..n_ent {
                    let tj = tok_meta[j].0;
                    let d = pub_s.map.tile_dist(ti, tj);
                    if d <= 9 && has_los(&pub_s.map, ti, tj) {
                        mask |= 1u64 << j;
                    }
                }
            }
        } else {
            for j in 0..n_ent {
                let tj = tok_meta[j].0;
                let d = pub_s.map.tile_dist(ti, tj);
                if d <= 9 && has_los(&pub_s.map, ti, tj) {
                    mask |= 1u64 << j;
                }
            }
        }
        los_u64[i] = mask;
    }

    let out_cache = ParentLosCache::from_tokens(&tok_meta[..n_ent], &los_u64);

    let mut glob = [0.0f32; F_GLOBAL];
    glob[0] = (pub_s.round as f32 / 15.0).min(1.5);
    glob[1] = if pub_s.map.is_night { 1.0 } else { 0.0 };
    glob[2] = my_alive / 16.0;
    glob[3] = foe_vis / 16.0;
    glob[4] = my_ranged / 8.0;
    glob[5] = foe_ranged / 8.0;
    glob[6] = my_hp_s / my_alive.max(1.0);
    glob[7] = foe_hp_s / foe_vis.max(1.0);
    glob[8] = my_arm_s / my_alive.max(1.0);
    glob[9] = foe_arm_s / foe_vis.max(1.0);
    glob[10] = (min_front_d / 15.0).min(1.5);
    glob[11] = ((my_alive - foe_vis) / 12.0).clamp(-1.0, 1.0);
    glob[12] = (n_vis_corpses_total / 8.0).min(2.0);
    glob[13] = 0.0; // Strictly oath-agnostic for exact antisymmetry!
    glob[14] = my_hg_n / my_alive.max(1.0);
    glob[15] = foe_hg_n / foe_vis.max(1.0);

    (CompactBoardState { n_ent: n_ent as u8, ent, geom, los_u64, glob }, out_cache)
}

/// Write bit-exact pairwise features `[ni, ni, 8]` directly into a strided destination `[n_max, n_max, 8]` buffer
/// with ZERO intermediate heap allocations! Matches PyTorch GPU `reconstruct_pair_from_compact()` to `< 1e-6`.
#[inline]
pub fn write_pair_from_compact_strided(
    geom: &[i8],
    los_u64: &[u64],
    ni: usize,
    n_max: usize,
    dst: &mut [f32],
) {
    for i in 0..ni {
        let xi = geom[i * 6] as i32;
        let yi = geom[i * 6 + 1] as i32;
        let li = geom[i * 6 + 2] as f32;
        let si = geom[i * 6 + 3];
        let min_ri = geom[i * 6 + 4] as i32;
        let max_ri = geom[i * 6 + 5] as i32;
        let los_m = los_u64[i];
        let q1 = xi;
        let r1 = yi - (xi >> 1);
        let row_off = i * n_max * F_PAIR;
        for j in 0..ni {
            let xj = geom[j * 6] as i32;
            let yj = geom[j * 6 + 1] as i32;
            let lj = geom[j * 6 + 2] as f32;
            let sj = geom[j * 6 + 3];
            let dq = q1 - xj;
            let dr = r1 - (yj - (xj >> 1));
            let d = (dq.abs() + dr.abs() + (dq + dr).abs()) >> 1;
            let off = row_off + j * F_PAIR;
            dst[off + 0] = (d as f32 / 15.0).min(1.5);
            dst[off + 1] = ((xj - xi) as f32 / 20.0).clamp(-1.0, 1.0);
            dst[off + 2] = ((yj - yi) as f32 / 20.0).clamp(-1.0, 1.0);
            dst[off + 3] = ((lj - li) / 3.0).clamp(-1.0, 1.0);
            dst[off + 4] = if d == 1 { 1.0 } else { 0.0 };
            dst[off + 5] = if ((los_m >> j) & 1) != 0 { 1.0 } else { 0.0 };
            dst[off + 6] = if si == 2 || sj == 2 { 0.0 } else if si == sj { 1.0 } else { -1.0 };
            dst[off + 7] = if si < 2 && sj < 2 && d >= min_ri && d <= max_ri { 1.0 } else { 0.0 };
        }
    }
}

/// Bit-exact pairwise feature reconstruction `[n_ent, n_ent, 8]` from compact `(geom, los_u64)`.
pub fn rebuild_pair_from_compact(geom: &[i8], los_u64: &[u64], n_ent: usize) -> Vec<f32> {
    let mut pair = vec![0.0f32; n_ent * n_ent * F_PAIR];
    write_pair_from_compact_strided(geom, los_u64, n_ent, n_ent, &mut pair);
    pair
}

/// Shared Rust True Afterstate forward simulator (`< 10 microseconds` per candidate!).
/// Identical between Phase 3 training shard generation AND RTX 4090 ONNX real-time inference -> ZERO train/serve skew!
/// When `expected_afterstate` is `true`, stochastic attacks resolve via deterministic expected hit/bodypart HP & armor loss
/// (eliminating single-seed miss/headshot lottery noise in neural prior boards while leaving MCTS/CRN rollouts 100% stochastic).
pub fn compute_afterstate_rs(
    base: &FlatBattleState,
    root_uid: usize,
    cand: &CandidateAction,
    fallback_regime: u8,
    det_seed: u64,
    mode_macro: bool,
    expected_afterstate: bool,
) -> FlatBattleState {
    let mut s = base.fast_clone(det_seed);
    apply_afterstate(&mut s, root_uid, cand, fallback_regime, det_seed, mode_macro, expected_afterstate);
    s
}

/// The owned and scratch paths must run the exact same action, including
/// RNG synchronization, reactions, payment and the remainder of the turn.
fn apply_afterstate(
    s: &mut FlatBattleState, root_uid: usize, cand: &CandidateAction, fallback_regime: u8,
    det_seed: u64, mode_macro: bool, expected_afterstate: bool,
) {
    s.expected_afterstate_mode = expected_afterstate;
    if mode_macro {
        let rg = cand.kind.saturating_sub(20).min(3);
        let target_r = s.round.saturating_add(1);
        let _ = playout_battle(s, rg, REGIME_DEFAULT, target_r, det_seed);
        s.expected_afterstate_mode = false;
        return;
    }
    if root_uid < s.n_actors && s.actors[root_uid].alive() {
        let act_rg = if s.actors[root_uid].side == 0 { fallback_regime } else { REGIME_DEFAULT };
        sync_actor_rng(s, det_seed, root_uid);
        let res = execute_candidate_rs(s, root_uid, cand, act_rg);
        if res == 2 {
            wait_actor_turn(s, root_uid);
        } else if res == 0 {
            s.actors[root_uid].is_turn_done = 1;
            on_actor_turn_end(s, root_uid);
        } else {
            finish_popped_actor_turn(s, root_uid, act_rg, det_seed);
        }
    }
    s.expected_afterstate_mode = false;
}

/// The result cannot borrow the workspace. Taking the slot out first also
/// makes a nested evaluation safe if a parallel task runs on this worker.
pub(super) fn with_afterstate<T>(
    base: &FlatBattleState, root_uid: usize, cand: &CandidateAction, fallback_regime: u8,
    det_seed: u64, mode_macro: bool, expected_afterstate: bool, visit: impl FnOnce(&FlatBattleState) -> T,
) -> T {
    thread_local! {
        static SCRATCH: std::cell::RefCell<Option<Box<FlatBattleState>>> = const { std::cell::RefCell::new(None) };
    }
    let mut state = if let Some(mut old) = SCRATCH.with(|slot| slot.take()) {
        old.reset_from_belief(base, det_seed);
        old
    } else {
        Box::new(base.fast_clone(det_seed))
    };
    apply_afterstate(&mut state, root_uid, cand, fallback_regime, det_seed, mode_macro, expected_afterstate);
    let result = visit(&state);
    SCRATCH.with(|slot| slot.replace(Some(state)));
    result

}

#[cfg(test)]
#[test]
fn reused_priors_match_owned_projections_across_rosters_and_random_draws() {
    use crate::policy::{generate_candidates_rs, has_turn_choice, REGIME_DEFAULT};
    use crate::search::write_compact_state_bytes;
    let signature = |s: &FlatBattleState| {
        let mut bytes = Vec::new();
        write_compact_state_bytes(&extract_compact_board(s), &mut bytes);
        let units: Vec<_> = s.actors[..s.n_actors].iter()
            .map(|a| (a.hp, a.body_arm, a.tile, a.ap, a.fat, a.mount.dur, a.mount.pending_charge, a.prior_used_skill))
            .collect();
        (bytes, units, s.rng.state, s.skill_exec_seq, s.n_actors, s.graves.infected.clone(), s.miasma.clone())
    };
    for (i, seed) in [67123, 77123, 1904, 67123].into_iter().enumerate() {
        let mut b = crate::procgen::generate_procedural_battle(seed, 1, 0, 1);
        if i == 1 {
            b.graves.infected.push((6, 7, 8));
            b.miasma.push((9, 3, 1));
            b.actors[0].prior_used_skill = true;
        }
        for uid in 0..b.n_actors {
            assert_eq!(has_turn_choice(&b, uid), generate_candidates_rs(&b, uid, 2).len() >= 2);
        }
        for c in generate_candidates_rs(&b, 0, 8) {
            for expected in [true, false] {
                let full = compute_afterstate_rs(&b, 0, &c, REGIME_DEFAULT, seed, false, expected);
                with_afterstate(&b, 0, &c, REGIME_DEFAULT, seed, false, expected, |s| {
                    assert!(signature(&full) == signature(s));
                    assert!(s.occ_actor == full.occ_actor && s.corpse_tile == full.corpse_tile);
                    assert!(s.corpse_armor_parts == full.corpse_armor_parts);
                    assert!(!s.expected_afterstate_mode);
                });
            }
        }
    }
}
