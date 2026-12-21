#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Gen 92 Block 1: Bit-exact Python mirror of `search/doctrine_router.rs`.

Pure integer-arithmetic O(1) 7-Doctrine x 4-Regime x 6-SymVal Router + vectorized
swap-equivariant `pack_tac24_np` extractor + legacy `.zbin v6` fallback router.

ZERO floating-point thresholds are used in routing decisions so Python and Rust
(`mod_src/tools/headless_bb_rs/src/search/doctrine_router.rs`) agree bit-for-bit.
"""
from __future__ import annotations

from typing import Dict, List, Sequence, Tuple

import numpy as np

NUM_DOCTRINES = 7
NUM_REGIMES = 4
NUM_SYM_EXPERTS = 6

# Player / Side doctrines (`D0..D6`)
DOC_PALE_SOVEREIGN = 0
DOC_LONE_WOLF_ELITE = 1
DOC_GLADIATORS_NIMBLE = 2
DOC_PEASANT_SWARM = 3
DOC_SPEARWALL_PHALANX = 4
DOC_GUNLINE_CROSSBOW = 5
DOC_HEAVY_MELEE_VANGUARD = 6

DOCTRINE_NAMES: Tuple[str, ...] = (
    "PaleSovereign",
    "LoneWolfElite",
    "GladiatorsNimble",
    "PeasantSwarm",
    "SpearwallPhalanx",
    "GunlineCrossbow",
    "HeavyMeleeVanguard",
)

# Enemy / Board tactical regimes (`R0..R3`)
REG_HEAVY_MELEE_CHARGE = 0
REG_RANGED_GUN_KITE = 1
REG_CAMP_FORTIFICATION = 2
REG_REGEN_NECRO_ADVERSE = 3

REGIME_NAMES: Tuple[str, ...] = (
    "HeavyMeleeCharge",
    "RangedGunKite",
    "CampFortification",
    "RegenNecroAdverse",
)

# Symmetric value experts (`E0..E5`)
SYM_MIRROR_DUEL = 0
SYM_LOW_COUNT_ELITE = 1
SYM_REGEN_TIMEOUT_RACE = 2
SYM_UNDEAD_NECRO_SNOWBALL = 3
SYM_CAMP_FORT_SIEGE = 4
SYM_ADVERSE_OR_STANDARD = 5

SYM_EXPERT_NAMES: Tuple[str, ...] = (
    "SymmetricMirrorDuel",
    "LowCountEliteDuel",
    "RegenTimeoutRace",
    "UndeadNecroSnowball",
    "CampFortificationSiege",
    "AdverseOrStandardField",
)

# Symmetric board flags bitmask (`u8`)
SYM_FLAG_CAMP = 1 << 0
SYM_FLAG_REGEN = 1 << 1
SYM_FLAG_UNDEAD = 1 << 2
SYM_FLAG_NONHUMAN = 1 << 3
SYM_FLAG_ADVERSE = 1 << 4

_NIMBLE_PERKS = frozenset((
    "perk.nimble",
    "perk.dodge",
    "perk.relentless",
    "perk.overwhelm",
))

_HVT_CASTER_CLS = frozenset((
    "necromancer",
    "rf_banshee",
    "ghost",
    "skeleton_priest",
    "goblin_shaman",
    "goblin_overseer",
    "desert_stalker",
))

_CHARGE_SIDS = frozenset(("actives.charge",))
_WARCRY_SIDS = frozenset(("actives.warcry",))

_EVEN_DIRS: Tuple[Tuple[int, int], ...] = ((0, 1), (1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0))
_ODD_DIRS: Tuple[Tuple[int, int], ...] = ((0, 1), (1, 1), (1, 0), (0, -1), (-1, 0), (-1, 1))

# Paired entity feature indices inside `ent[..., N, 68]` and `glob[..., 16]`
_TAC24_COL_SIDE0 = 1
_TAC24_COL_SIDE1 = 2
_TAC24_COL_DEF_STANCE = 47
_TAC24_COL_STANCE_HOOK = 54
_TAC24_COL_COHESION = 58
_TAC24_COL_G90_BASE = 60
_TAC24_GLOB_HG_S0 = 14
_TAC24_GLOB_HG_S1 = 15


def _parse_side(a: dict) -> int:
    side_v = a.get("side")
    if isinstance(side_v, str):
        return 0 if side_v == "P" else 1
    if isinstance(side_v, (int, np.integer)):
        return 0 if int(side_v) == 0 else 1
    return 1


def _extract_map_counts(snap: dict) -> Tuple[bool, int, int, int]:
    """Return `(is_camp, n_fort_choke, n_bad_tiles, n_tiles)` using pure integer logic.

    Matches `snapshot.rs` + `live.rs` + `FlatMap::precompute_fort_choke_cover >= 0.70`
    bit-for-bit without reading `tile_types` for adverse terrain counting (except
    the `snapshot.rs:67-71` load-time `bad_terrain[i] = 2 if tt in (6,8,9) else raw_bad`).
    """
    is_camp = bool(snap.get("isCamp", False))
    m = snap.get("map")
    if isinstance(m, dict) and isinstance(m.get("tiles"), list):
        width = int(m.get("width", 32))
        height = int(m.get("height", 32))
        raw_tiles = m["tiles"][:1024]
        n_tiles = len(raw_tiles)
        levels = [0] * n_tiles
        bad = [0] * n_tiles
        blocked = [0] * n_tiles
        neighbors: List[List[int]] = [[-1] * 6 for _ in range(n_tiles)]
        grid_lookup: Dict[Tuple[int, int], int] = {}
        for idx, row in enumerate(raw_tiles):
            if not isinstance(row, (list, tuple)) or len(row) < 6:
                continue
            x = int(row[0])
            y = int(row[1])
            levels[idx] = int(row[2])
            tt = max(0, min(15, int(row[3])))
            raw_bad = int(row[4])
            # Exact mirror of `snapshot.rs:67-71`
            bad[idx] = 2 if tt in (6, 8, 9) else raw_bad
            blocked[idx] = 1 if int(row[5]) != 0 else 0
            if 0 <= x < width and 0 <= y < height:
                grid_lookup[(x, y)] = idx
        for idx, row in enumerate(raw_tiles):
            if not isinstance(row, (list, tuple)):
                continue
            if len(row) >= 8 and isinstance(row[7], (list, tuple)):
                nbs = row[7]
                for d in range(min(6, len(nbs))):
                    pair = nbs[d]
                    if isinstance(pair, (list, tuple)) and len(pair) >= 2:
                        nx, ny = int(pair[0]), int(pair[1])
                        neighbors[idx][d] = grid_lookup.get((nx, ny), -1)
    else:
        # Compact live public JSON format (`live.rs`)
        width = max(8, min(32, int(snap.get("w", snap.get("width", 28)))))
        height = max(8, min(32, int(snap.get("h", snap.get("height", 24)))))
        n_tiles = min(1024, width * height)
        def_bad = min(2, max(0, int(snap.get("defBad", 0))))
        levels = [0] * n_tiles
        bad = [def_bad] * n_tiles
        blocked = [0] * n_tiles
        neighbors = [[-1] * 6 for _ in range(n_tiles)]
        for x in range(width):
            dirs = _EVEN_DIRS if (x % 2 == 0) else _ODD_DIRS
            for y in range(height):
                idx = x * height + y
                if idx >= n_tiles:
                    continue
                for d in range(6):
                    nx = x + dirs[d][0]
                    ny = y + dirs[d][1]
                    if 0 <= nx < width and 0 <= ny < height:
                        nidx = nx * height + ny
                        if nidx < n_tiles:
                            neighbors[idx][d] = nidx
        stiles = snap.get("tiles")
        if isinstance(stiles, list):
            for row in stiles:
                if isinstance(row, (list, tuple)) and len(row) >= 3:
                    x, y = int(row[0]), int(row[1])
                    if 0 <= x < width and 0 <= y < height:
                        idx = x * height + y
                        if idx < n_tiles:
                            levels[idx] = int(row[2])
                            if len(row) >= 4:
                                bad[idx] = int(row[3])
                            if len(row) >= 5:
                                blocked[idx] = 1 if int(row[4]) != 0 else 0

    n_bad_tiles = sum(1 for v in bad if v > 0)
    n_fort_choke = 0
    for i in range(n_tiles):
        if blocked[i] != 0:
            continue
        n_static_blk = 0
        blk_mask = 0
        nbs = neighbors[i]
        for d in range(6):
            nb = nbs[d]
            if 0 <= nb < n_tiles and blocked[nb] != 0:
                n_static_blk += 1
                blk_mask |= 1 << d
        has_gate_choke = False
        for d in range(3):
            if (blk_mask >> d) & 1:
                opp = (d + 3) % 6
                opp_l = (d + 2) % 6
                opp_r = (d + 4) % 6
                if ((blk_mask >> opp) & 1) or ((blk_mask >> opp_l) & 1) or ((blk_mask >> opp_r) & 1):
                    has_gate_choke = True
                    break
        if has_gate_choke or n_static_blk >= 4:
            n_fort_choke += 1

    return is_camp, n_fort_choke, n_bad_tiles, n_tiles


def _extract_actor_flags(a: dict) -> Dict[str, bool] | None:
    """Decode routable actor attributes mirroring `snapshot.rs` + `live.rs` bit-for-bit.

    Returns `None` for dead, non-combatant, or summon (`bgp_necro_minion`) actors.
    """
    raw_flags = a.get("flags") or ()
    flag_set = set(raw_flags) if isinstance(raw_flags, (list, tuple, set)) else set()
    # Non-combatant or summon exclusion
    if "bgp_necro_minion" in flag_set or bool(a.get("nonCombatant", False)):
        return None
    if "hp" in a and int(a["hp"]) <= 0:
        return None

    cls = str(a.get("cls", ""))
    cls_l = cls.lower()
    raw_perks = a.get("perks") or ()
    perk_set = set(raw_perks) if isinstance(raw_perks, (list, tuple, set)) else set()
    raw_effs = a.get("effects") or ()
    eff_set = set(raw_effs) if isinstance(raw_effs, (list, tuple, set)) else set()
    raw_skills = a.get("skills") or ()
    skill_ids = {
        str(sk.get("id", "")) if isinstance(sk, dict) else str(sk)
        for sk in raw_skills
    }

    items = a.get("items") or {}
    main_it = items.get("main") if isinstance(items.get("main"), dict) else {}
    off_it = items.get("off") if isinstance(items.get("off"), dict) else {}
    main_id = str(main_it.get("id", ""))
    wep_types = main_it.get("wepTypes") or ()
    wep_set = set(wep_types) if isinstance(wep_types, (list, tuple, set)) else set()

    is_chief = ("isChief" in flag_set) or bool(a.get("isChief", False))
    is_lich = "lich" in cls_l
    pale_combat = a.get("paleCombat") if isinstance(a.get("paleCombat"), dict) else {}
    is_pale_ghost = (
        (int(a.get("pGhost", 0) or 0) == 1)
        or (int(pale_combat.get("pGhost", 0) or 0) == 1)
        or ("racial.pale_ghost" in eff_set)
    )
    is_enemy_ghost = cls in ("ghost", "rf_banshee")
    is_undead = (
        ("undead" in flag_set)
        or ("zombie" in cls_l)
        or ("skeleton" in cls_l)
        or is_lich
        or is_pale_ghost
    )
    is_beast = (
        ("beast" in flag_set)
        or ("unhold" in cls_l)
        or ("ghoul" in cls_l)
        or ("nachzehrer" in cls_l)
        or ("serpent" in cls_l)
        or ("lindwurm" in cls_l)
    )
    is_goblin = "goblin" in cls_l
    is_unhold = ("unhold" in cls_l) or ("racial.unhold" in eff_set)
    is_lindwurm = ("lindwurm" in cls_l) or bool(a.get("isLind", False))
    is_schrat = "schrat" in cls_l
    is_hexe = "hexe" in cls_l
    is_orc_berserker = cls == "orc_berserker"
    has_charge = bool(skill_ids & _CHARGE_SIDS)
    has_warcry = bool(skill_ids & _WARCRY_SIDS)

    has_necro_grandmaster = "perk.bgp_necro_grandmaster" in perk_set
    has_pale_ud = bool(a.get("isPaleUd", False))
    has_pale_regen = ("perk.pale_ud_regenerative" in perk_set) or bool(a.get("hasPReg", False))
    has_rot_regen = "effects.pale_rot_regen" in eff_set
    min_hp_regen = int(a.get("minReg", 0) or 0)

    is_nimble = bool(perk_set & _NIMBLE_PERKS)
    has_spear_wep = "Spear" in wep_set
    has_polearm_wep = "Polearm" in wep_set
    has_banner = (
        ("banner" in main_id or "standard" in main_id)
        and ("pale_battle_standard" not in main_id)
    )
    # Exact mirror of `FlatActor::has_shield()`: `(flags & FL_HAS_SHIELD) != 0 && sh_cond > 0`
    has_shield = bool(off_it.get("isShield", False)) and int(off_it.get("cond", 32)) > 0
    has_sk_spearwall = "actives.spearwall" in skill_ids
    has_firearm = ("Firearm" in wep_set) or ("actives.fire_handgonne" in skill_ids)
    is_ranged = bool(main_it.get("isRanged", False)) or has_firearm
    is_hvt_caster = (cls in _HVT_CASTER_CLS) or is_hexe
    has_raise_undead = "actives.raise_undead" in skill_ids
    has_shaman_root = "actives.root" in skill_ids

    return {
        "is_pale_core": is_chief or is_lich or is_pale_ghost or has_necro_grandmaster or has_pale_ud,
        "is_undead": is_undead,
        "is_nimble": is_nimble,
        "is_spearwall": has_sk_spearwall or (has_spear_wep and has_shield),
        "is_polearm_or_banner": has_polearm_wep or has_banner,
        "is_ranged": is_ranged,
        "is_high_regen": is_unhold or has_pale_regen or has_rot_regen or (min_hp_regen > 0) or is_lindwurm or is_schrat,
        "is_necro_core": has_raise_undead or has_shaman_root or (is_undead and is_hvt_caster),
        "is_undead_or_necro": is_undead or has_raise_undead or is_pale_ghost or has_pale_ud,
        "is_nonhuman": (
            is_undead
            or is_beast
            or is_goblin
            or is_unhold
            or is_enemy_ghost
            or is_pale_ghost
            or is_lindwurm
            or is_schrat
            or is_hexe
            or is_orc_berserker
            or has_charge
            or has_warcry
            or has_pale_ud
        ),
    }


def _iter_actors(snap: dict) -> Sequence[dict]:
    actors = snap.get("actors")
    if isinstance(actors, list):
        return actors
    units = snap.get("units")
    if isinstance(units, list):
        return units
    return ()


def route_doctrine_snap(snap: dict, side: int = 0) -> int:
    """Bit-exact Python mirror of Rust `route_doctrine_state(b, side)`."""
    my_living = 0
    n_undead = 0
    n_nimble = 0
    n_spearwall = 0
    n_ranged = 0
    has_pale_core = False
    has_polearm_or_banner = False

    for a in _iter_actors(snap)[:64]:
        if not isinstance(a, dict) or _parse_side(a) != side:
            continue
        info = _extract_actor_flags(a)
        if info is None:
            continue
        my_living += 1
        if info["is_pale_core"]:
            has_pale_core = True
        if info["is_undead"]:
            n_undead += 1
        if info["is_nimble"]:
            n_nimble += 1
        if info["is_spearwall"]:
            n_spearwall += 1
        if info["is_polearm_or_banner"]:
            has_polearm_or_banner = True
        if info["is_ranged"]:
            n_ranged += 1

    if my_living == 0:
        return DOC_HEAVY_MELEE_VANGUARD
    if has_pale_core or n_undead * 4 >= my_living:
        return DOC_PALE_SOVEREIGN
    if my_living <= 9:
        return DOC_LONE_WOLF_ELITE
    if n_nimble * 2 >= my_living:
        return DOC_GLADIATORS_NIMBLE
    if my_living >= 14:
        return DOC_PEASANT_SWARM
    if n_spearwall >= 2 and has_polearm_or_banner:
        return DOC_SPEARWALL_PHALANX
    if n_ranged >= 3:
        return DOC_GUNLINE_CROSSBOW
    return DOC_HEAVY_MELEE_VANGUARD


def route_regime_snap(snap: dict, my_side: int = 0) -> int:
    """Bit-exact Python mirror of Rust `route_regime_state(b, my_side)`."""
    is_camp, n_fort_choke, n_bad_tiles, n_tiles = _extract_map_counts(snap)
    if is_camp or n_fort_choke >= 16:
        return REG_CAMP_FORTIFICATION

    is_adverse_terrain = n_tiles > 0 and n_bad_tiles * 10 >= n_tiles * 3
    foe_living = 0
    foe_ranged = 0
    foe_has_regen = False
    foe_has_necro_core = False

    for a in _iter_actors(snap)[:64]:
        if not isinstance(a, dict) or _parse_side(a) == my_side:
            continue
        info = _extract_actor_flags(a)
        if info is None:
            continue
        foe_living += 1
        if info["is_high_regen"]:
            foe_has_regen = True
        if info["is_necro_core"]:
            foe_has_necro_core = True
        if info["is_ranged"]:
            foe_ranged += 1

    if foe_has_regen or foe_has_necro_core or is_adverse_terrain:
        return REG_REGEN_NECRO_ADVERSE
    if foe_living > 0 and foe_ranged * 10 >= foe_living * 3:
        return REG_RANGED_GUN_KITE
    return REG_HEAVY_MELEE_CHARGE


def compute_map_sym_flags_from_board_counts(
    is_camp: bool,
    n_fort_choke: int,
    n_bad_tiles: int,
    n_tiles: int,
    has_high_regen: bool,
    has_undead_or_necro: bool,
    has_nonhuman: bool,
) -> int:
    """Bit-exact Python mirror of Rust `compute_map_sym_flags_from_board_counts`."""
    flags = 0
    if is_camp or n_fort_choke >= 16:
        flags |= SYM_FLAG_CAMP
    if has_high_regen:
        flags |= SYM_FLAG_REGEN
    if has_undead_or_necro:
        flags |= SYM_FLAG_UNDEAD
    if has_nonhuman:
        flags |= SYM_FLAG_NONHUMAN
    if n_tiles > 0 and n_bad_tiles * 10 >= n_tiles * 3:
        flags |= SYM_FLAG_ADVERSE
    return flags


def compute_map_sym_flags_snap(snap: dict) -> int:
    """STRICTLY symmetric flag computation over both sides (NEVER reads `oath` / `lich_deployed`)."""
    is_camp, n_fort_choke, n_bad_tiles, n_tiles = _extract_map_counts(snap)
    has_high_regen = False
    has_undead_or_necro = False
    has_nonhuman = False

    for a in _iter_actors(snap)[:64]:
        if not isinstance(a, dict):
            continue
        sd = _parse_side(a)
        if sd not in (0, 1):
            continue
        info = _extract_actor_flags(a)
        if info is None:
            continue
        if info["is_high_regen"]:
            has_high_regen = True
        if info["is_undead_or_necro"]:
            has_undead_or_necro = True
        if info["is_nonhuman"]:
            has_nonhuman = True

    return compute_map_sym_flags_from_board_counts(
        is_camp,
        n_fort_choke,
        n_bad_tiles,
        n_tiles,
        has_high_regen,
        has_undead_or_necro,
        has_nonhuman,
    )


def route_sym_from_counts(map_sym_flags: int, n_side0: int, n_side1: int) -> int:
    """Strictly swap-invariant 6-way Symmetric Value expert router (`E0..E5`)."""
    if map_sym_flags & SYM_FLAG_CAMP:
        return SYM_CAMP_FORT_SIEGE
    if map_sym_flags & SYM_FLAG_REGEN:
        return SYM_REGEN_TIMEOUT_RACE
    if map_sym_flags & SYM_FLAG_UNDEAD:
        return SYM_UNDEAD_NECRO_SNOWBALL
    n_tot = int(n_side0) + int(n_side1)
    n_diff = abs(int(n_side0) - int(n_side1))
    if (map_sym_flags & SYM_FLAG_NONHUMAN) == 0 and n_tot >= 18 and n_diff <= 4:
        return SYM_MIRROR_DUEL
    if n_tot <= 22:
        return SYM_LOW_COUNT_ELITE
    return SYM_ADVERSE_OR_STANDARD


def _count_routable_sides_snap(snap: dict) -> Tuple[int, int]:
    n0 = 0
    n1 = 0
    for a in _iter_actors(snap)[:64]:
        if not isinstance(a, dict):
            continue
        info = _extract_actor_flags(a)
        if info is None:
            continue
        sd = _parse_side(a)
        if sd == 0:
            n0 += 1
        elif sd == 1:
            n1 += 1
    return n0, n1


def route_sym_snap(snap: dict) -> int:
    """Bit-exact Python mirror of Rust `route_sym_state(b)`."""
    sym_flags = compute_map_sym_flags_snap(snap)
    n0, n1 = _count_routable_sides_snap(snap)
    return route_sym_from_counts(sym_flags, n0, n1)


def route_snapshot_summary(snap: dict) -> Dict[str, int]:
    """Full routing summary matching Rust `route_snapshot_summary_json` key-for-key."""
    is_camp, n_fort_choke, n_bad_tiles, n_tiles = _extract_map_counts(snap)
    d0 = route_doctrine_snap(snap, 0)
    d1 = route_doctrine_snap(snap, 1)
    r0 = route_regime_snap(snap, 0)
    r1 = route_regime_snap(snap, 1)
    sym_flags = compute_map_sym_flags_snap(snap)
    n_side0, n_side1 = _count_routable_sides_snap(snap)
    e_sym = route_sym_from_counts(sym_flags, n_side0, n_side1)
    _ = is_camp
    return {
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
    }


def pack_tac24_np(ent: np.ndarray, glob: np.ndarray) -> np.ndarray:
    """Vectorized swap-equivariant `tac24` extractor matching Rust `pack_tac24_from_ent`.

    Args:
        ent: float array of shape `[..., N, F]` (standard `F == 68`).
        glob: float array of shape `[..., 16]`.

    Returns:
        `float32` array of shape `[..., 24]` with `[..., 0:12]` for Side 0 and
        `[..., 12:24]` for Side 1. Exact swap equivariance:
        `pack_tac24_np(swap(ent, glob)) == concat(t[..., 12:24], t[..., 0:12])`.
    """
    ent_f = np.asarray(ent, dtype=np.float32)
    glob_f = np.asarray(glob, dtype=np.float32)
    if ent_f.ndim < 2:
        raise ValueError(f"ent must have shape [..., N, F], got {ent_f.shape}")
    lead_shape = ent_f.shape[:-2]
    f_ent = ent_f.shape[-1]
    if glob_f.shape != lead_shape + (16,):
        raise ValueError(f"glob shape {glob_f.shape} does not match lead shape {lead_shape} + (16,)")

    def _col(idx: int) -> np.ndarray:
        if idx < f_ent:
            return ent_f[..., idx]
        return np.zeros(ent_f.shape[:-1], dtype=np.float32)

    def _summarize(side_col: int, hg_col: int) -> np.ndarray:
        mask = _col(side_col) > np.float32(0.5)
        mf = mask.astype(np.float32)
        cnt = mf.sum(axis=-1)
        inv = np.where(cnt > np.float32(0.0), np.float32(1.0) / np.maximum(cnt, np.float32(1.0)), np.float32(0.0))

        def _mean(col_idx: int) -> np.ndarray:
            return (np.where(mask, _col(col_idx), np.float32(0.0)).sum(axis=-1) * inv).astype(np.float32)

        def _max0(col_idx: int) -> np.ndarray:
            return np.where(mask, _col(col_idx), np.float32(0.0)).max(axis=-1).astype(np.float32)

        out = np.empty(lead_shape + (12,), dtype=np.float32)
        out[..., 0] = _mean(_TAC24_COL_G90_BASE + 0)
        out[..., 1] = _mean(_TAC24_COL_G90_BASE + 1)
        out[..., 2] = _max0(_TAC24_COL_G90_BASE + 2)
        out[..., 3] = _mean(_TAC24_COL_G90_BASE + 3)
        out[..., 4] = _mean(_TAC24_COL_G90_BASE + 4)
        out[..., 5] = _max0(_TAC24_COL_G90_BASE + 5)
        out[..., 6] = _max0(_TAC24_COL_G90_BASE + 6)
        out[..., 7] = _mean(_TAC24_COL_G90_BASE + 7)
        out[..., 8] = _mean(_TAC24_COL_DEF_STANCE)
        out[..., 9] = _mean(_TAC24_COL_STANCE_HOOK)
        out[..., 10] = _mean(_TAC24_COL_COHESION)
        out[..., 11] = glob_f[..., hg_col]
        return out

    s0 = _summarize(_TAC24_COL_SIDE0, _TAC24_GLOB_HG_S0)
    s1 = _summarize(_TAC24_COL_SIDE1, _TAC24_GLOB_HG_S1)
    return np.concatenate([s0, s1], axis=-1)


def route_zbin_fallback(eco_id: int, ent: np.ndarray, glob: np.ndarray) -> Tuple[int, int, int]:
    """Fallback `(doc_id, reg_id, sym_id)` router for legacy `.zbin v6` records without v7 metadata."""
    _ = glob
    e = np.asarray(ent, dtype=np.float32)
    if e.ndim != 2:
        raise ValueError(f"Expected 2D entity array [N, F], got {e.shape}")
    f_ent = e.shape[1]

    def _c(idx: int) -> np.ndarray:
        return e[:, idx] if idx < f_ent else np.zeros((e.shape[0],), dtype=np.float32)

    s0 = _c(1) > 0.5
    s1 = _c(2) > 0.5
    ter = _c(37) > 0.5
    n0 = int(s0.sum())
    n1 = int(s1.sum())

    is_ranged = _c(15) > 0.5
    is_undead = _c(17) > 0.5
    is_chief = _c(18) > 0.5
    is_caster = _c(19) > 0.5
    is_nimble = _c(33) > 0.5
    is_sw_ready = _c(47) > 0.30

    # Side-0 doctrine fallback
    n0_ud = int((s0 & is_undead).sum())
    n0_chief = int((s0 & is_chief).sum())
    n0_nimble = int((s0 & is_nimble).sum())
    n0_sw = int((s0 & is_sw_ready).sum())
    n0_ranged = int((s0 & is_ranged).sum())

    if n0 == 0:
        doc_id = DOC_HEAVY_MELEE_VANGUARD
    elif int(eco_id) == 0 or n0_chief > 0 or n0_ud * 4 >= n0:
        doc_id = DOC_PALE_SOVEREIGN
    elif n0 <= 9:
        doc_id = DOC_LONE_WOLF_ELITE
    elif n0_nimble * 2 >= n0:
        doc_id = DOC_GLADIATORS_NIMBLE
    elif n0 >= 14:
        doc_id = DOC_PEASANT_SWARM
    elif n0_sw >= 2:
        doc_id = DOC_SPEARWALL_PHALANX
    elif n0_ranged >= 3:
        doc_id = DOC_GUNLINE_CROSSBOW
    else:
        doc_id = DOC_HEAVY_MELEE_VANGUARD

    # Terrain token proxies
    n_ter = int(ter.sum())
    n_fort_tok = int((ter & (_c(29) >= 0.70)).sum())
    n_bad_ter = int((ter & (_c(32) > 0.5)).sum())
    is_camp = n_fort_tok >= 16
    is_adverse = n_ter > 0 and n_bad_ter * 10 >= n_ter * 3

    # Regime fallback (my_side = 0)
    n1_ranged = int((s1 & is_ranged).sum())
    foe_ud_caster = bool((s1 & is_undead & is_caster).any())
    if is_camp:
        reg_id = REG_CAMP_FORTIFICATION
    elif int(eco_id) == 2 or foe_ud_caster or is_adverse:
        reg_id = REG_REGEN_NECRO_ADVERSE
    elif n1 > 0 and n1_ranged * 10 >= n1 * 3:
        reg_id = REG_RANGED_GUN_KITE
    else:
        reg_id = REG_HEAVY_MELEE_CHARGE

    # Symmetric value expert fallback (uses both sides symmetrically)
    any_undead = bool(((s0 | s1) & is_undead).any())
    has_regen = int(eco_id) == 2
    has_nonhuman = has_regen or any_undead
    sym_flags = compute_map_sym_flags_from_board_counts(
        is_camp=is_camp,
        n_fort_choke=n_fort_tok,
        n_bad_tiles=n_bad_ter,
        n_tiles=n_ter,
        has_high_regen=has_regen,
        has_undead_or_necro=any_undead,
        has_nonhuman=has_nonhuman,
    )
    sym_id = route_sym_from_counts(sym_flags, n0, n1)
    return doc_id, reg_id, sym_id


def _self_test() -> None:
    def _mk_actor(side: str, **kw) -> dict:
        base = {
            "side": side,
            "cls": "human_bro",
            "flags": ["human"],
            "perks": [],
            "effects": [],
            "skills": [],
            "items": {"main": {}, "off": None},
            "hp": 80,
        }
        base.update(kw)
        return base

    def _mk_snap(actors: List[dict], *, is_camp: bool = False, bad_n: int = 0, n_tiles: int = 100) -> dict:
        tiles = [[i // 10, i % 10, 0, 0, 1 if i < bad_n else 0, 0, 0, []] for i in range(n_tiles)]
        return {"isCamp": is_camp, "map": {"width": 10, "height": 10, "tiles": tiles}, "actors": actors}

    # 1. All 7 doctrines + summon exclusion
    assert route_doctrine_snap(_mk_snap([_mk_actor("P", flags=["isChief"])] + [_mk_actor("P") for _ in range(9)])) == DOC_PALE_SOVEREIGN
    assert route_doctrine_snap(_mk_snap([_mk_actor("P", flags=["undead"]) for _ in range(3)] + [_mk_actor("P") for _ in range(9)])) == DOC_PALE_SOVEREIGN
    assert route_doctrine_snap(_mk_snap([_mk_actor("P", flags=["bgp_necro_minion", "isChief", "undead"])] + [_mk_actor("P") for _ in range(11)])) == DOC_HEAVY_MELEE_VANGUARD
    assert route_doctrine_snap(_mk_snap([_mk_actor("P") for _ in range(9)])) == DOC_LONE_WOLF_ELITE
    assert route_doctrine_snap(_mk_snap([_mk_actor("P", perks=["perk.dodge"]) for _ in range(6)] + [_mk_actor("P") for _ in range(6)])) == DOC_GLADIATORS_NIMBLE
    assert route_doctrine_snap(_mk_snap([_mk_actor("P") for _ in range(14)])) == DOC_PEASANT_SWARM
    sw_actors = [
        _mk_actor("P", items={"main": {"wepTypes": ["Spear"]}, "off": {"isShield": True, "cond": 32}}),
        _mk_actor("P", skills=[{"id": "actives.spearwall"}]),
        _mk_actor("P", items={"main": {"id": "weapon.banner", "wepTypes": ["Polearm"]}, "off": None}),
    ] + [_mk_actor("P") for _ in range(9)]
    assert route_doctrine_snap(_mk_snap(sw_actors)) == DOC_SPEARWALL_PHALANX
    gun_actors = [
        _mk_actor("P", items={"main": {"isRanged": True}}),
        _mk_actor("P", items={"main": {"wepTypes": ["Firearm"]}}),
        _mk_actor("P", skills=[{"id": "actives.fire_handgonne"}]),
    ] + [_mk_actor("P") for _ in range(9)]
    assert route_doctrine_snap(_mk_snap(gun_actors)) == DOC_GUNLINE_CROSSBOW
    assert route_doctrine_snap(_mk_snap([_mk_actor("P") for _ in range(12)])) == DOC_HEAVY_MELEE_VANGUARD

    # 2. All 4 regimes (including tile_types ignored when bad_terrain == 0)
    assert route_regime_snap(_mk_snap([_mk_actor("E") for _ in range(10)])) == REG_HEAVY_MELEE_CHARGE
    assert route_regime_snap(_mk_snap([_mk_actor("E", items={"main": {"isRanged": True}}) for _ in range(3)] + [_mk_actor("E") for _ in range(7)])) == REG_RANGED_GUN_KITE
    assert route_regime_snap(_mk_snap([_mk_actor("E")], is_camp=True)) == REG_CAMP_FORTIFICATION
    assert route_regime_snap(_mk_snap([_mk_actor("E", cls="unhold")])) == REG_REGEN_NECRO_ADVERSE
    assert route_regime_snap(_mk_snap([_mk_actor("E", cls="skeleton_priest", flags=["undead"])])) == REG_REGEN_NECRO_ADVERSE
    assert route_regime_snap(_mk_snap([_mk_actor("E")], bad_n=30, n_tiles=100)) == REG_REGEN_NECRO_ADVERSE
    # tile_types == 3 (snow) with bad_terrain == 0 MUST NOT trigger adverse terrain
    snow_no_bad = {"isCamp": False, "map": {"width": 10, "height": 10, "tiles": [[i // 10, i % 10, 0, 3, 0, 0, 0, []] for i in range(100)]}, "actors": [_mk_actor("E")]}
    assert route_regime_snap(snow_no_bad) == REG_HEAVY_MELEE_CHARGE

    # 3. route_sym_from_counts swap invariance (100 random states)
    rng = np.random.default_rng(92001)
    for _ in range(100):
        fl = int(rng.integers(0, 32))
        n0 = int(rng.integers(0, 28))
        n1 = int(rng.integers(0, 28))
        assert route_sym_from_counts(fl, n0, n1) == route_sym_from_counts(fl, n1, n0)

    # 4. pack_tac24_np exact swap equivariance (batched & unbatched)
    ent = np.zeros((4, 24, 68), dtype=np.float32)
    glob = rng.random((4, 16), dtype=np.float32)
    ent[:, :9, 1] = 1.0
    ent[:, 9:19, 2] = 1.0
    for c in (47, 54, 58, 60, 61, 62, 63, 64, 65, 66, 67):
        ent[:, :, c] = rng.random((4, 24), dtype=np.float32) * 1.5
    t_orig = pack_tac24_np(ent, glob)
    ent_sw = ent.copy()
    ent_sw[:, :, 1] = ent[:, :, 2]
    ent_sw[:, :, 2] = ent[:, :, 1]
    glob_sw = glob.copy()
    glob_sw[:, 14] = glob[:, 15]
    glob_sw[:, 15] = glob[:, 14]
    t_sw = pack_tac24_np(ent_sw, glob_sw)
    max_err = float(np.max(np.abs(t_sw - np.concatenate([t_orig[:, 12:], t_orig[:, :12]], axis=-1))))
    assert max_err == 0.0, f"tac24 swap err={max_err}"
    assert pack_tac24_np(ent[0], glob[0]).shape == (24,)

    # 5. zbin v6 fallback sanity
    e_fb = np.zeros((22, 68), dtype=np.float32)
    e_fb[:11, 1] = 1.0
    e_fb[11:, 2] = 1.0
    assert route_zbin_fallback(1, e_fb, glob[0]) == (DOC_HEAVY_MELEE_VANGUARD, REG_HEAVY_MELEE_CHARGE, SYM_MIRROR_DUEL)
    assert route_zbin_fallback(2, e_fb, glob[0])[1:] == (REG_REGEN_NECRO_ADVERSE, SYM_REGEN_TIMEOUT_RACE)
    assert route_zbin_fallback(0, e_fb, glob[0])[0] == DOC_PALE_SOVEREIGN

    print("[doctrine_router.py] self-test PASS (7D x 4R x 6E + 100 swap + tac24 err=0.0 + zbin fallback)")


if __name__ == "__main__":
    _self_test()
