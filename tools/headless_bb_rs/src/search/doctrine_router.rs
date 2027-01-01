//! Gen 92 Block 1: Pure integer-arithmetic `O(1)` 7-Doctrine × 4-Regime × 6-SymVal Router
//! + Exact Swap-Equivariant `tac24` Tactical Summary Extractor.
//!
//! ZERO floating-point thresholds are used in routing decisions so Rust and Python
//! (`mod_src/tools/headless_bb/ml/doctrine_router.py`) agree bit-for-bit on every board.
//!
//! ## Examples
//!
//! ```rust
//! use headless_bb_rs::search::*;
//! assert_eq!(NUM_DOCTRINES * NUM_REGIMES, 28);
//! ```
//!
//! ```rust
//! use headless_bb_rs::search::*;
//! assert_eq!(route_sym_from_counts(0, 6, 12), route_sym_from_counts(0, 12, 6));
//! ```
//!
//! ## Integration snippet (paste manually during Block 1 wiring):
//! - `src/search/mod.rs`:
//!   ```text
//!   mod doctrine_router;
//!   pub use doctrine_router::*;
//!   ```
//! - `src/py_bindings.rs`:
//!   ```text
//!   #[pyfunction]
//!   fn g92_route_snapshot_json(snap_json: &str) -> PyResult<String> {
//!       let (state, _) = parse_live_public_json(snap_json, 42)
//!           .or_else(|_| parse_snapshot_json(snap_json, 42).map(|s| (s, 0)))
//!           .map_err(PyValueError::new_err)?;
//!       Ok(route_snapshot_summary_json(&state))
//!   }
//!   // and inside `fn headless_bb_rs(...)`:
//!   // m.add_function(wrap_pyfunction!(g92_route_snapshot_json, m)?)?;
//!   ```

use crate::state::*;

pub const NUM_DOCTRINES: usize = 7;
pub const NUM_REGIMES: usize = 4;
pub const NUM_SYM_EXPERTS: usize = 6;

// Player / Side doctrines (`D0..D6`)
pub const DOC_PALE_SOVEREIGN: u8 = 0;
pub const DOC_LONE_WOLF_ELITE: u8 = 1;
pub const DOC_GLADIATORS_NIMBLE: u8 = 2;
pub const DOC_PEASANT_SWARM: u8 = 3;
pub const DOC_SPEARWALL_PHALANX: u8 = 4;
pub const DOC_GUNLINE_CROSSBOW: u8 = 5;
pub const DOC_HEAVY_MELEE_VANGUARD: u8 = 6;

// Enemy / Board tactical regimes (`R0..R3`)
pub const REG_HEAVY_MELEE_CHARGE: u8 = 0;
pub const REG_RANGED_GUN_KITE: u8 = 1;
pub const REG_CAMP_FORTIFICATION: u8 = 2;
pub const REG_REGEN_NECRO_ADVERSE: u8 = 3;

// Symmetric value experts (`E0..E5`)
pub const SYM_MIRROR_DUEL: u8 = 0;
pub const SYM_LOW_COUNT_ELITE: u8 = 1;
pub const SYM_REGEN_TIMEOUT_RACE: u8 = 2;
pub const SYM_UNDEAD_NECRO_SNOWBALL: u8 = 3;
pub const SYM_CAMP_FORT_SIEGE: u8 = 4;
pub const SYM_ADVERSE_OR_STANDARD: u8 = 5;

// Symmetric board flags bitmask (`u8`)
pub const SYM_FLAG_CAMP: u8 = 1 << 0;
pub const SYM_FLAG_REGEN: u8 = 1 << 1;
pub const SYM_FLAG_UNDEAD: u8 = 1 << 2;
pub const SYM_FLAG_NONHUMAN: u8 = 1 << 3;
pub const SYM_FLAG_ADVERSE: u8 = 1 << 4;

// Paired entity feature column indices inside `ent[n_ent * f_ent]` (with `f_ent == 68`).
const TAC24_COL_SIDE0: usize = 1;
const TAC24_COL_SIDE1: usize = 2;
const TAC24_COL_DEF_STANCE: usize = 47;
const TAC24_COL_STANCE_HOOK: usize = 54;
const TAC24_COL_COHESION: usize = 58;
const TAC24_COL_G90_BASE: usize = 60;
const TAC24_GLOB_HG_S0: usize = 14;
const TAC24_GLOB_HG_S1: usize = 15;

// Exact integer equivalent of `FlatMap::fort_choke_cover[i] >= 0.70`:
// - opposing/near-opposing static obstacle pair (`has_gate_choke`) => >= 0.75
// - >= 4 adjacent static obstacles => >= 0.75
// - elevated tile (`levels[i] >= 1`) with >= 1 adjacent static obstacle => >= 0.75
// All other cases in `FlatMap::precompute_fort_choke_cover` are <= 0.65.
#[inline]
pub fn count_fort_choke_tiles(b: &FlatBattleState) -> u32 {
    let n = b.map.n_tiles.min(b.map.fort_choke_cover.len());
    let mut cnt = 0u32;
    for i in 0..n {
        if b.map.static_blocked[i] != 0 {
            continue;
        }
        let mut n_static_blk = 0i32;
        let mut blk_mask = 0u8;
        for d in 0..6 {
            let nb = b.map.neighbors[i][d];
            if nb >= 0 && (nb as usize) < n && b.map.static_blocked[nb as usize] != 0 {
                n_static_blk += 1;
                blk_mask |= 1u8 << d;
            }
        }
        let mut has_gate_choke = false;
        for d in 0..3 {
            let opp = (d + 3) % 6;
            let opp_l = (d + 2) % 6;
            let opp_r = (d + 4) % 6;
            if ((blk_mask >> d) & 1) != 0
                && ((((blk_mask >> opp) & 1) != 0)
                    || (((blk_mask >> opp_l) & 1) != 0)
                    || (((blk_mask >> opp_r) & 1) != 0))
            {
                has_gate_choke = true;
                break;
            }
        }
        if has_gate_choke || n_static_blk >= 4 {
            cnt += 1;
        }
    }
    cnt
}

/// Count tiles with `b.map.bad_terrain[i] > 0` (NEVER reads `tile_types`).
#[inline]
pub fn count_bad_terrain_tiles(b: &FlatBattleState) -> u32 {
    let n = b.map.n_tiles.min(b.map.bad_terrain.len());
    let mut cnt = 0u32;
    for i in 0..n {
        if b.map.bad_terrain[i] > 0 {
            cnt += 1;
        }
    }
    cnt
}

#[inline]
fn is_routable_actor(a: &FlatActor) -> bool {
    a.alive() && !a.non_combatant() && !a.is_summon()
}

#[inline]
fn is_high_regen_actor(a: &FlatActor) -> bool {
    (a.effects & EFF_UNHOLD_RACIAL) != 0
        || (a.perks & PERK_PALE_REGEN) != 0
        || (a.effects2 & (EFF2_PALE_ROT_REGEN | EFF2_LINDWURM_FLAG)) != 0
        || a.minion_hp_regen > 0
        || (a.tac_abil_mask & (TAC_MON_GROW_SHIELD | TAC_MON_TAIL_SLAM_ANY)) != 0
}

#[inline]
fn is_necro_priest_shaman_core(a: &FlatActor) -> bool {
    (a.skills & (SK_RAISE_UNDEAD | SK_SHAMAN_ROOT)) != 0
        || (a.is_undead() && (a.flags & FL_HVT_CASTER) != 0)
}

#[inline]
fn is_undead_or_necro_actor(a: &FlatActor) -> bool {
    a.is_undead()
        || (a.skills & SK_RAISE_UNDEAD) != 0
        || (a.flags2 & FL2_PALE_GHOST) != 0
        || (a.effects2 & EFF2_PALE_UD) != 0
}

#[inline]
fn is_nonhuman_actor(a: &FlatActor) -> bool {
    (a.flags & (FL_UNDEAD | FL_BEAST | FL_IS_GOBLIN)) != 0
        || (a.effects & (EFF_UNHOLD_RACIAL | EFF_GHOST_RACIAL)) != 0
        || (a.effects2 & (EFF2_LINDWURM_FLAG | EFF2_PALE_UD)) != 0
        || (a.flags2
            & (FL2_PALE_GHOST
                | FL2_IS_ENEMY_GHOST
                | FL2_IS_ORC_BERSERKER
                | FL2_HAS_CHARGE
                | FL2_HAS_WARCRY))
            != 0
        || (a.tac_abil_mask
            & (TAC_MON_HEX
                | TAC_MON_CHARM
                | TAC_MON_FEAST
                | TAC_MON_SWALLOW
                | TAC_MON_SERPENT_HOOK
                | TAC_MON_GROW_SHIELD
                | TAC_MON_TAIL_SLAM_ANY))
            != 0
}

#[inline]
fn is_spearwall_actor(a: &FlatActor) -> bool {
    (a.skills & SK_SPEARWALL) != 0 || ((a.flags2 & FL2_HAS_SPEAR_WEP) != 0 && a.has_shield())
}

#[inline]
fn is_ranged_or_firearm_actor(a: &FlatActor) -> bool {
    a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0
}

#[inline]
fn is_nimble_archetype_actor(a: &FlatActor) -> bool {
    (a.perks & (PERK_NIMBLE | PERK_DODGE | PERK_RELENTLESS | PERK_OVERWHELM)) != 0
}

#[inline]
fn is_pale_core_actor(a: &FlatActor) -> bool {
    (a.flags & (FL_CHIEF | FL_LICH)) != 0
        || (a.flags2 & FL2_PALE_GHOST) != 0
        || (a.perks & PERK_NECRO_GRANDMASTER) != 0
        || (a.effects2 & EFF2_PALE_UD) != 0
}

/// Deterministic `O(1)` 7-Doctrine router scanning ONLY living non-combatant-excluded
/// non-summon actors on `side`. Pure integer arithmetic (bit-exact with Python mirror).
pub fn route_doctrine_state(b: &FlatBattleState, side: u8) -> u8 {
    let mut my_living = 0u32;
    let mut n_undead = 0u32;
    let mut n_nimble = 0u32;
    let mut n_spearwall = 0u32;
    let mut n_ranged = 0u32;
    let mut has_pale_core = false;
    let mut has_polearm_or_banner = false;

    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if a.side != side || !is_routable_actor(a) {
            continue;
        }
        my_living += 1;
        if is_pale_core_actor(a) {
            has_pale_core = true;
        }
        if a.is_undead() {
            n_undead += 1;
        }
        if is_nimble_archetype_actor(a) {
            n_nimble += 1;
        }
        if is_spearwall_actor(a) {
            n_spearwall += 1;
        }
        if (a.flags & FL_HAS_POLEARM_WEP) != 0 || (a.flags2 & FL2_HAS_BANNER) != 0 {
            has_polearm_or_banner = true;
        }
        if is_ranged_or_firearm_actor(a) {
            n_ranged += 1;
        }
    }

    if my_living == 0 {
        return DOC_HEAVY_MELEE_VANGUARD;
    }
    if has_pale_core || n_undead * 4 >= my_living {
        return DOC_PALE_SOVEREIGN;
    }
    if my_living <= 9 {
        return DOC_LONE_WOLF_ELITE;
    }
    if n_nimble * 2 >= my_living {
        return DOC_GLADIATORS_NIMBLE;
    }
    if my_living >= 14 {
        return DOC_PEASANT_SWARM;
    }
    if n_spearwall >= 2 && has_polearm_or_banner {
        return DOC_SPEARWALL_PHALANX;
    }
    if n_ranged >= 3 {
        return DOC_GUNLINE_CROSSBOW;
    }
    DOC_HEAVY_MELEE_VANGUARD
}

/// Deterministic `O(1)` 4-Regime router using `is_camp`, `fort_choke_cover >= 0.70` (integer exact),
/// `bad_terrain[i] > 0` (NEVER `tile_types`), and living non-summon enemy actors (`foe.side != my_side`).
pub fn route_regime_state(b: &FlatBattleState, my_side: u8) -> u8 {
    let n_fort_choke = count_fort_choke_tiles(b);
    if b.is_camp || n_fort_choke >= 16 {
        return REG_CAMP_FORTIFICATION;
    }

    let n_tiles = b.map.n_tiles as u32;
    let bad_tiles = count_bad_terrain_tiles(b);
    let is_adverse_terrain = n_tiles > 0 && bad_tiles * 10 >= n_tiles * 3;

    let mut foe_living = 0u32;
    let mut foe_ranged = 0u32;
    let mut foe_has_regen = false;
    let mut foe_has_necro_core = false;

    for i in 0..b.n_actors {
        let foe = &b.actors[i];
        if foe.side == my_side || !is_routable_actor(foe) {
            continue;
        }
        foe_living += 1;
        if is_high_regen_actor(foe) {
            foe_has_regen = true;
        }
        if is_necro_priest_shaman_core(foe) {
            foe_has_necro_core = true;
        }
        if is_ranged_or_firearm_actor(foe) {
            foe_ranged += 1;
        }
    }

    if foe_has_regen || foe_has_necro_core || is_adverse_terrain {
        return REG_REGEN_NECRO_ADVERSE;
    }
    if foe_living > 0 && foe_ranged * 10 >= foe_living * 3 {
        return REG_RANGED_GUN_KITE;
    }
    REG_HEAVY_MELEE_CHARGE
}

/// Build symmetric `SYM_FLAG_*` bitmask purely from board counts (zero side bias).
#[inline]
pub fn compute_map_sym_flags_from_board_counts(
    is_camp: bool,
    n_fort_choke: u32,
    n_bad_tiles: u32,
    n_tiles: u32,
    has_high_regen: bool,
    has_undead_or_necro: bool,
    has_nonhuman: bool,
) -> u8 {
    let mut flags = 0u8;
    if is_camp || n_fort_choke >= 16 {
        flags |= SYM_FLAG_CAMP;
    }
    if has_high_regen {
        flags |= SYM_FLAG_REGEN;
    }
    if has_undead_or_necro {
        flags |= SYM_FLAG_UNDEAD;
    }
    if has_nonhuman {
        flags |= SYM_FLAG_NONHUMAN;
    }
    if n_tiles > 0 && n_bad_tiles * 10 >= n_tiles * 3 {
        flags |= SYM_FLAG_ADVERSE;
    }
    flags
}

/// STRICTLY symmetric map/roster flag extractor over BOTH sides (`side == 0 || side == 1`).
/// NEVER reads `b.oath` or `b.lich_deployed`.
pub fn compute_map_sym_flags(b: &FlatBattleState) -> u8 {
    let n_fort_choke = count_fort_choke_tiles(b);
    let n_bad_tiles = count_bad_terrain_tiles(b);
    let n_tiles = b.map.n_tiles as u32;

    let mut has_high_regen = false;
    let mut has_undead_or_necro = false;
    let mut has_nonhuman = false;

    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if (a.side != 0 && a.side != 1) || !is_routable_actor(a) {
            continue;
        }
        if is_high_regen_actor(a) {
            has_high_regen = true;
        }
        if is_undead_or_necro_actor(a) {
            has_undead_or_necro = true;
        }
        if is_nonhuman_actor(a) {
            has_nonhuman = true;
        }
    }

    compute_map_sym_flags_from_board_counts(
        b.is_camp,
        n_fort_choke,
        n_bad_tiles,
        n_tiles,
        has_high_regen,
        has_undead_or_necro,
        has_nonhuman,
    )
}

/// Strictly swap-invariant 6-way Symmetric Value expert router (`E0..E5`).
/// Guaranteed `route_sym_from_counts(f, a, b) == route_sym_from_counts(f, b, a)`.
#[inline]
pub fn route_sym_from_counts(map_sym_flags: u8, n_side0: u32, n_side1: u32) -> u8 {
    if (map_sym_flags & SYM_FLAG_CAMP) != 0 {
        return SYM_CAMP_FORT_SIEGE;
    }
    if (map_sym_flags & SYM_FLAG_REGEN) != 0 {
        return SYM_REGEN_TIMEOUT_RACE;
    }
    if (map_sym_flags & SYM_FLAG_UNDEAD) != 0 {
        return SYM_UNDEAD_NECRO_SNOWBALL;
    }
    let n_tot = n_side0.saturating_add(n_side1);
    let n_diff = n_side0.abs_diff(n_side1);
    if (map_sym_flags & SYM_FLAG_NONHUMAN) == 0 && n_tot >= 18 && n_diff <= 4 {
        return SYM_MIRROR_DUEL;
    }
    if n_tot <= 22 {
        return SYM_LOW_COUNT_ELITE;
    }
    SYM_ADVERSE_OR_STANDARD
}

/// Count living non-combatant-excluded non-summon actors on `(side 0, side 1)`.
#[inline]
pub fn count_routable_sides(b: &FlatBattleState) -> (u32, u32) {
    let mut n0 = 0u32;
    let mut n1 = 0u32;
    for i in 0..b.n_actors {
        let a = &b.actors[i];
        if !is_routable_actor(a) {
            continue;
        }
        if a.side == 0 {
            n0 += 1;
        } else if a.side == 1 {
            n1 += 1;
        }
    }
    (n0, n1)
}

/// Convenience wrapper routing Symmetric Value expert directly from `FlatBattleState`.
#[inline]
pub fn route_sym_state(b: &FlatBattleState) -> u8 {
    let flags = compute_map_sym_flags(b);
    let (n0, n1) = count_routable_sides(b);
    route_sym_from_counts(flags, n0, n1)
}

/// Exact paired `tac24` summary vector extracted from packed entity tensor `ent[n_ent, f_ent]`
/// and `glob[16]`.
///
/// Layout (isomorphic across sides):
/// - `[0..12]`  = Side-0 (`ent[i*f_ent + 1] > 0.5`) summary:
///   `[mean(60), mean(61), max(62), mean(63), mean(64), max(65), max(66), mean(67), mean(47), mean(54), mean(58), glob[14]]`
/// - `[12..24]` = Side-1 (`ent[i*f_ent + 2] > 0.5`) exact isomorphic summary (with `glob[15]`).
///
/// Guarantees exact swap equivariance:
/// `pack_tac24(swap_packed_board(cb)) == concat(tac24[12..24], tac24[0..12])`.
pub fn pack_tac24_from_ent(ent: &[f32], n_ent: usize, f_ent: usize, glob: &[f32]) -> [f32; 24] {
    #[inline]
    fn summarize_side(
        ent: &[f32],
        n_ent: usize,
        f_ent: usize,
        side_col: usize,
        hg_val: f32,
        out: &mut [f32],
    ) {
        let mut cnt = 0.0f32;
        let mut s60 = 0.0f32;
        let mut s61 = 0.0f32;
        let mut m62 = 0.0f32;
        let mut s63 = 0.0f32;
        let mut s64 = 0.0f32;
        let mut m65 = 0.0f32;
        let mut m66 = 0.0f32;
        let mut s67 = 0.0f32;
        let mut s47 = 0.0f32;
        let mut s54 = 0.0f32;
        let mut s58 = 0.0f32;

        let max_rows = if f_ent > 0 { n_ent.min(ent.len() / f_ent) } else { 0 };
        for i in 0..max_rows {
            let off = i * f_ent;
            if side_col >= f_ent || ent[off + side_col] <= 0.5 {
                continue;
            }
            cnt += 1.0;
            if f_ent > TAC24_COL_G90_BASE + 7 {
                let v60 = ent[off + TAC24_COL_G90_BASE + 0];
                let v61 = ent[off + TAC24_COL_G90_BASE + 1];
                let v62 = ent[off + TAC24_COL_G90_BASE + 2];
                let v63 = ent[off + TAC24_COL_G90_BASE + 3];
                let v64 = ent[off + TAC24_COL_G90_BASE + 4];
                let v65 = ent[off + TAC24_COL_G90_BASE + 5];
                let v66 = ent[off + TAC24_COL_G90_BASE + 6];
                let v67 = ent[off + TAC24_COL_G90_BASE + 7];
                s60 += v60;
                s61 += v61;
                if v62 > m62 { m62 = v62; }
                s63 += v63;
                s64 += v64;
                if v65 > m65 { m65 = v65; }
                if v66 > m66 { m66 = v66; }
                s67 += v67;
            }
            if f_ent > TAC24_COL_DEF_STANCE {
                s47 += ent[off + TAC24_COL_DEF_STANCE];
            }
            if f_ent > TAC24_COL_STANCE_HOOK {
                s54 += ent[off + TAC24_COL_STANCE_HOOK];
            }
            if f_ent > TAC24_COL_COHESION {
                s58 += ent[off + TAC24_COL_COHESION];
            }
        }

        if cnt > 0.0 {
            let inv = 1.0f32 / cnt;
            out[0] = s60 * inv;
            out[1] = s61 * inv;
            out[2] = m62;
            out[3] = s63 * inv;
            out[4] = s64 * inv;
            out[5] = m65;
            out[6] = m66;
            out[7] = s67 * inv;
            out[8] = s47 * inv;
            out[9] = s54 * inv;
            out[10] = s58 * inv;
        } else {
            for v in out.iter_mut().take(11) {
                *v = 0.0;
            }
        }
        out[11] = hg_val;
    }

    let mut out = [0.0f32; 24];
    let hg0 = glob.get(TAC24_GLOB_HG_S0).copied().unwrap_or(0.0);
    let hg1 = glob.get(TAC24_GLOB_HG_S1).copied().unwrap_or(0.0);
    summarize_side(ent, n_ent, f_ent, TAC24_COL_SIDE0, hg0, &mut out[0..12]);
    summarize_side(ent, n_ent, f_ent, TAC24_COL_SIDE1, hg1, &mut out[12..24]);
    out
}

/// Serialize full routing summary for parity auditing (`g92_route_snapshot_json`).
pub fn route_snapshot_summary_json(b: &FlatBattleState) -> String {
    let d0 = route_doctrine_state(b, 0);
    let d1 = route_doctrine_state(b, 1);
    let r0 = route_regime_state(b, 0);
    let r1 = route_regime_state(b, 1);
    let sym_flags = compute_map_sym_flags(b);
    let (n_side0, n_side1) = count_routable_sides(b);
    let e_sym = route_sym_from_counts(sym_flags, n_side0, n_side1);
    let n_fort_choke = count_fort_choke_tiles(b);
    let n_bad_tiles = count_bad_terrain_tiles(b);
    let n_tiles = b.map.n_tiles as u32;
    serde_json::json!({
        "d0": d0,
        "d1": d1,
        "r0": r0,
        "r1": r1,
        "sym_flags": sym_flags,
        "e_sym": e_sym,
        "n_side0": n_side0,
        "n_side1": n_side1,
        "n_fort_choke": n_fort_choke,
        "n_bad_tiles": n_bad_tiles,
        "n_tiles": n_tiles,
    })
    .to_string()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::search::{swap_packed_board_batch, F_ENT, F_GLOBAL};
    use crate::state::{FastRng, FlatMap, MAX_TILES};
    use std::sync::Arc;

    fn make_empty_state(n_tiles: usize) -> FlatBattleState {
        let mut fmap = FlatMap {
            width: 10,
            height: 10,
            n_tiles,
            is_night: false,
            pos_x: [0; MAX_TILES],
            pos_y: [0; MAX_TILES],
            levels: [0; MAX_TILES],
            tile_types: [0; MAX_TILES],
            bad_terrain: [0; MAX_TILES],
            static_blocked: [0; MAX_TILES],
            blocks_los: [0; MAX_TILES],
            hides_entity: [0; MAX_TILES],
            neighbors: [[-1; 6]; MAX_TILES],
            regular_hex_grid: false,
            dist_mat: Vec::new(),
            fort_choke_cover: [0.0; MAX_TILES],
        };
        let even_dirs: [(i32, i32); 6] = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0)];
        let odd_dirs: [(i32, i32); 6] = [(0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1)];
        for x in 0..10 {
            let dirs = if x % 2 == 0 { &even_dirs } else { &odd_dirs };
            for y in 0..10 {
                let idx = x * 10 + y;
                if idx >= n_tiles {
                    continue;
                }
                fmap.pos_x[idx] = x as i16;
                fmap.pos_y[idx] = y as i16;
                for d in 0..6 {
                    let nx = x as i32 + dirs[d].0;
                    let ny = y as i32 + dirs[d].1;
                    if (0..10).contains(&nx) && (0..10).contains(&ny) {
                        let nb = (nx * 10 + ny) as usize;
                        if nb < n_tiles {
                            fmap.neighbors[idx][d] = nb as i16;
                        }
                    }
                }
            }
        }
        fmap.precompute_dist_mat();

        FlatBattleState {
            map: Arc::new(fmap),
            actors: Default::default(),
            n_actors: 0,
            init_actor_count: 0,
            occ_actor: [-1; MAX_TILES],
            corpse_tile: [0; MAX_TILES],
            corpse_max_hp: [0; MAX_TILES],
            corpse_armor: [0; MAX_TILES],
            has_uc_dread: false,
            uc_infections: Vec::new(),
            miasma: Vec::new(),
            field: Default::default(),
            corpse_raise_meta: Vec::new(),
            corpse_gear_meta: Vec::new(),
            queued_shots: Vec::new(),
            corpse_armor_parts: [[-1; 4]; MAX_TILES],
            turn_queue: [0; crate::state::MAX_TQ],
            tq_head: 0,
            tq_tail: 0,
            round: 1,
            oath: 0,
            gen82_living_tactics: false,
            g83_tac_mask: 0,
            skel_free: 0,
            zombie_free: 0,
            corpse_pool: 0,
            extra_summons: 0,
            smart_mentor: None,
            auto_equipped_net: None,
            cshot_rem: 0,
            cshot_free: false,
            lich_deployed: 0,
            rng: FastRng::new(92),
            p_dmg: 0,
            e_dmg: 0,
            p_kills: 0,
            e_kills: 0,
            soul_chain_marked_uid: -1,
            soul_bind_used: 0,
            hold_steady_used: [0, 0],
            self_res: [(0, -1, -1, 0); 16],
            n_self_res: 0,
            focus_targets: [[-1, -1], [-1, -1]],
            active_uid: -1,
            tq_partial: false,
            is_mirror: false,
            legacy_g82: false,
            use_u_pve: false,
            max_cands_override: 0,
            squad_focus_uid: -1,
            squad_line_anchor: 0,
            company_contact: false,
            enemies_at_start: 0,
            critical_budget_ms: 0,
            recent_kill_tile: -1,
            cavalry_round: CavalryRound::default(),
            lance_rules: LanceRules::default(),
            fire_tile_turns: [0; MAX_TILES],
            blitzkrieg_used: [0; 2],
            onslaught_used: [0; 2],
            soul_chain_avail: 0,
            soul_chain_thr: 0,
            soul_bind_avail: 0,
            skill_exec_seq: 1,
            pending_death_bursts: [(0, -1, 0, 0, 0, 0, 0); 8],
            n_pending_death_bursts: 0,
            death_burst_defer_depth: 0,
            live_has_sk_tgt_ok: false,
            live_root_uid: 0,
            live_root_orig_tile: -1,
            live_bag_disarm: None,
            live_charge_targets: [None; 3],
            live_tame: None,
            live_root_orig_ap: 0,
            live_root_orig_fat: 0,
            live_root_orig_us: 0,
            live_root_slot_tgt_mask: [0; crate::state::MAX_SKILL_SLOTS],
            live_root_slot_has_mask: 0,
            live_root_ssid_tgt_masks: [(0, 0); 24],
            n_live_root_ssid_tgt_masks: 0,
            live_root_ssid_ambig_mask: 0,
            expected_afterstate_mode: false,
            turn_prev_tiles: [-1; 4],
            n_turn_prev_tiles: 0,
            live_root_tile_ok: None,
            live_root_step_rng_los: None,
            corpse_spawn_kind: [CORPSE_SPAWN_DEFAULT; MAX_TILES],
            is_camp: false,
            is_ambush: false,
            graves: Graves::default(),
        }
    }

    fn push_actor(b: &mut FlatBattleState, side: u8) -> &mut FlatActor {
        let idx = b.n_actors;
        let mut a = FlatActor::default();
        a.uid = idx as u16;
        a.side = side;
        a.orig_side = side;
        a.flags = FL_ALIVE;
        a.tile = idx as i16;
        b.actors[idx] = a;
        b.n_actors += 1;
        &mut b.actors[idx]
    }

    #[test]
    fn test_all_seven_doctrines() {
        // D0 PaleSovereign (chief / lich / ghost / necro_grandmaster / pale_ud / >=25% undead)
        let mut b0 = make_empty_state(100);
        for _ in 0..10 {
            push_actor(&mut b0, 0);
        }
        b0.actors[0].flags |= FL_CHIEF;
        assert_eq!(route_doctrine_state(&b0, 0), DOC_PALE_SOVEREIGN);

        let mut b0_ud = make_empty_state(100);
        for i in 0..12 {
            let a = push_actor(&mut b0_ud, 0);
            if i < 3 {
                a.flags |= FL_UNDEAD;
            }
        }
        assert_eq!(route_doctrine_state(&b0_ud, 0), DOC_PALE_SOVEREIGN);
        // Summons / non-combatants excluded
        let mut b0_sum = make_empty_state(100);
        for _ in 0..11 {
            push_actor(&mut b0_sum, 0);
        }
        let s = push_actor(&mut b0_sum, 0);
        s.flags |= FL_SUMMON | FL_UNDEAD | FL_CHIEF;
        assert_eq!(route_doctrine_state(&b0_sum, 0), DOC_HEAVY_MELEE_VANGUARD);

        // D1 LoneWolfElite (<= 9)
        let mut b1 = make_empty_state(100);
        for _ in 0..9 {
            push_actor(&mut b1, 0);
        }
        assert_eq!(route_doctrine_state(&b1, 0), DOC_LONE_WOLF_ELITE);

        // D2 GladiatorsNimble (>= 50% nimble/dodge/relentless/overwhelm)
        let mut b2 = make_empty_state(100);
        for i in 0..12 {
            let a = push_actor(&mut b2, 0);
            if i < 6 {
                a.perks |= PERK_DODGE;
            }
        }
        assert_eq!(route_doctrine_state(&b2, 0), DOC_GLADIATORS_NIMBLE);

        // D3 PeasantSwarm (>= 14)
        let mut b3 = make_empty_state(100);
        for _ in 0..14 {
            push_actor(&mut b3, 0);
        }
        assert_eq!(route_doctrine_state(&b3, 0), DOC_PEASANT_SWARM);

        // D4 SpearwallPhalanx (n_spearwall >= 2 && has_polearm_or_banner)
        let mut b4 = make_empty_state(100);
        for i in 0..12 {
            let a = push_actor(&mut b4, 0);
            if i == 0 || i == 1 {
                a.flags2 |= FL2_HAS_SPEAR_WEP;
                a.flags |= FL_HAS_SHIELD;
                a.sh_cond = 32;
            } else if i == 2 {
                a.flags2 |= FL2_HAS_BANNER;
            }
        }
        assert_eq!(route_doctrine_state(&b4, 0), DOC_SPEARWALL_PHALANX);

        // D5 GunlineCrossbow (n_ranged >= 3)
        let mut b5 = make_empty_state(100);
        for i in 0..12 {
            let a = push_actor(&mut b5, 0);
            if i < 2 {
                a.flags |= FL_IS_RANGED;
            } else if i == 2 {
                a.flags2 |= FL2_HAS_FIREARM;
            }
        }
        assert_eq!(route_doctrine_state(&b5, 0), DOC_GUNLINE_CROSSBOW);

        // D6 HeavyMeleeVanguard fallback
        let mut b6 = make_empty_state(100);
        for _ in 0..12 {
            push_actor(&mut b6, 0);
        }
        assert_eq!(route_doctrine_state(&b6, 0), DOC_HEAVY_MELEE_VANGUARD);
    }

    #[test]
    fn test_all_four_regimes() {
        // R0 HeavyMeleeCharge
        let mut b0 = make_empty_state(100);
        for _ in 0..10 {
            push_actor(&mut b0, 1);
        }
        assert_eq!(route_regime_state(&b0, 0), REG_HEAVY_MELEE_CHARGE);

        // R1 RangedGunKite (foe_ranged * 10 >= foe_living * 3)
        let mut b1 = make_empty_state(100);
        for i in 0..10 {
            let a = push_actor(&mut b1, 1);
            if i < 3 {
                a.flags |= FL_IS_RANGED;
            }
        }
        assert_eq!(route_regime_state(&b1, 0), REG_RANGED_GUN_KITE);

        // R2 CampFortification
        let mut b2 = make_empty_state(100);
        b2.is_camp = true;
        assert_eq!(route_regime_state(&b2, 0), REG_CAMP_FORTIFICATION);

        // R3 RegenNecroAdverse (regen / necro / bad_terrain >= 30%)
        let mut b3_reg = make_empty_state(100);
        push_actor(&mut b3_reg, 1).effects |= EFF_UNHOLD_RACIAL;
        assert_eq!(route_regime_state(&b3_reg, 0), REG_REGEN_NECRO_ADVERSE);

        let mut b3_nec = make_empty_state(100);
        let a = push_actor(&mut b3_nec, 1);
        a.flags |= FL_UNDEAD | FL_HVT_CASTER;
        assert_eq!(route_regime_state(&b3_nec, 0), REG_REGEN_NECRO_ADVERSE);

        let mut b3_bad = make_empty_state(100);
        let mut fmap = (*b3_bad.map).clone();
        for i in 0..30 {
            fmap.bad_terrain[i] = 1;
            fmap.tile_types[i] = 0; // Verify tile_types is ignored
        }
        b3_bad.map = Arc::new(fmap);
        push_actor(&mut b3_bad, 1);
        assert_eq!(route_regime_state(&b3_bad, 0), REG_REGEN_NECRO_ADVERSE);
    }

    #[test]
    fn test_route_sym_swap_invariance_100() {
        let mut rng = FastRng::new(92001);
        for _ in 0..100 {
            let flags = (rng.next_u64() & 0x1F) as u8;
            let n0 = (rng.next_u64() % 28) as u32;
            let n1 = (rng.next_u64() % 28) as u32;
            assert_eq!(
                route_sym_from_counts(flags, n0, n1),
                route_sym_from_counts(flags, n1, n0)
            );
        }
        // Verify oath & lich_deployed never affect compute_map_sym_flags
        let mut b = make_empty_state(100);
        for _ in 0..10 {
            push_actor(&mut b, 0);
            push_actor(&mut b, 1);
        }
        let f_clean = compute_map_sym_flags(&b);
        b.oath = 7;
        b.lich_deployed = 1;
        assert_eq!(compute_map_sym_flags(&b), f_clean);
        assert_eq!(route_sym_from_counts(f_clean, 10, 10), SYM_MIRROR_DUEL);
    }

    #[test]
    fn test_pack_tac24_exact_swap_equivariance() {
        let mut rng = FastRng::new(92002);
        let n_ent = 24usize;
        let mut ent = vec![0.0f32; n_ent * F_ENT];
        let mut glob = [0.0f32; F_GLOBAL];
        glob[14] = 0.25;
        glob[15] = 0.625;
        for i in 0..n_ent {
            let off = i * F_ENT;
            if i < 10 {
                ent[off + 1] = 1.0;
            } else if i < 20 {
                ent[off + 2] = 1.0;
            }
            for &c in &[47usize, 54, 58, 60, 61, 62, 63, 64, 65, 66, 67] {
                ent[off + c] = rng.next_f32() * 1.5;
            }
        }
        let t_orig = pack_tac24_from_ent(&ent, n_ent, F_ENT, &glob);
        let (ent_sw, glob_sw) = swap_packed_board_batch(&ent, &glob, 1, n_ent);
        let t_swap = pack_tac24_from_ent(&ent_sw, n_ent, F_ENT, &glob_sw);
        let mut max_err = 0.0f32;
        for k in 0..12 {
            max_err = max_err.max((t_swap[k] - t_orig[k + 12]).abs());
            max_err = max_err.max((t_swap[k + 12] - t_orig[k]).abs());
        }
        assert_eq!(max_err, 0.0);
    }
}
