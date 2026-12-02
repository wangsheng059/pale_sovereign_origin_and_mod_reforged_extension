"""Pure O(1), strictly public-observation, antisymmetric 6-ply rollout leaf feature extractor.

Design invariants:
1. Public observation only: consumes ONLY `live_uids` already filtered by `b.is_visible_to_player(u)`.
   NEVER calls hidden enemy counts or reads concealed fog-of-war coordinates.
2. Exact perspective symmetry: side-0 features `x_my[0..13]` and side-1 features `x_en[0..13]`
   are computed by the exact same unit-stat classifier (zero side-biased or oath-biased checks),
   and global context `c[0..3]` is strictly invariant to swapping sides.
3. 1:1 Squirrel parity: every scalar uses only the tables already present at the end of
   `micro_rollout.nut` (`simTile`, `simHP`, `simArm`, `simOvw`, `simDist`, `simNet`, `surv`, `unactedSet`).
"""

from __future__ import annotations

import json
import pathlib
from typing import Dict, List, Optional, Sequence, Set, Tuple

import numpy as np

from ..engine import (
    MORALE_BREAKING,
    MORALE_CONFIDENT,
    MORALE_FLEEING,
    MORALE_WAVERING,
    ActorState,
    HeadlessBattle,
)

SIDE_FEAT_DIM = 14
CTX_FEAT_DIM = 4
TOTAL_FEAT_DIM = SIDE_FEAT_DIM * 2 + CTX_FEAT_DIM  # 32

CASTER_SKILLS = frozenset(
    (
        "actives.bgp_necro_raise",
        "actives.raise_undead",
        "actives.pale_summon_zombie",
        "actives.pale_summon_skeleton",
        "actives.horror",
        "actives.miasma",
        "actives.root",
        "actives.insect_swarm",
    )
)
CMD_CLASSES = frozenset(("standard_bearer", "rf_sergeant", "rf_marshal"))
CMD_SKILLS = frozenset(("actives.rally_the_troops", "actives.rf_command", "actives.rf_hold_steady"))


def classify_unit_tier(u: ActorState) -> int:
    """Symmetric 3-tier role classifier: 0=CORE, 1=FRONT, 2=FODDER (summons/pets).

    Uses strictly symmetric unit properties (never faction==1 vs faction==3 or side==0).
    """
    if u.is_summon and not u.is_lich:
        return 2
    if (
        "isChief" in u.flags
        or "IsPlayerCharacter" in u.flags
        or any(sk in u.skills for sk in CASTER_SKILLS)
        or u.cls in CMD_CLASSES
        or any(sk in u.skills for sk in CMD_SKILLS)
        or u.is_armed_ranged
    ):
        return 0
    if (
        not u.has_shield
        and not u.is_lich
        and "undead" not in u.flags
        and (
            "perk.duelist" in u.perks
            or ("perk.nimble" in u.perks and "perk.dodge" in u.perks)
            or u.hp_max <= 85
            or u.body_armor_max <= 115
        )
    ):
        return 0
    return 1


def extract_leaf_features(
    b: HeadlessBattle,
    root_side: int,
    live_uids: Sequence[int],
    s_tile: Dict[int, int],
    s_hp: Dict[int, float],
    s_arm: Dict[int, float],
    s_surv: Dict[int, float],
    s_ovw: Dict[int, int],
    s_dist: Dict[int, bool],
    s_net: Dict[int, bool],
    s_unact: Set[int],
) -> np.ndarray:
    """Extract 32-dim float32 vector `[x_my(14), x_en(14), c(4)]` from rollout leaf state.

    Single O(N^2) local neighbor distance check over `live_uids` (typically N <= 24 -> <0.05 ms).
    """
    my_f = [0.0] * SIDE_FEAT_DIM
    en_f = [0.0] * SIDE_FEAT_DIM

    # Pre-cache active leaf units (surv > 0.05) for fast local geometry
    active_list: List[Tuple[int, ActorState, int, float, int]] = []
    for uid in live_uids:
        sv = float(s_surv.get(uid, 0.0))
        if sv <= 0.05:
            continue
        u = b.actors[uid]
        active_list.append((uid, u, int(s_tile[uid]), sv, classify_unit_tier(u)))

    # Build O(N) tile -> active indices map for fast exact d==1 adjacency in Python & Squirrel
    occ_at: Dict[int, List[int]] = {}
    for idx_a, (_, _, t_a, sv_a, _) in enumerate(active_list):
        if sv_a > 0.20:
            lst = occ_at.get(t_a)
            if lst is None:
                occ_at[t_a] = [idx_a]
            else:
                lst.append(idx_a)

    my_tot_surv = 0.0
    en_tot_surv = 0.0
    my_nonfod = 0.0
    en_nonfod = 0.0
    engaged_surv = 0.0

    n_act = len(active_list)
    nb_arr = b.neighbors
    for i in range(n_act):
        uid, u, ti, sv, tier = active_list[i]
        is_my = u.side == root_side
        buf = my_f if is_my else en_f

        hp_max = float(max(1, u.hp_max))
        hp_frac = max(0.0, min(1.0, float(s_hp.get(uid, 0.0)) / hp_max))
        arm_max = float(max(1, u.body_armor_max))
        arm_frac = max(0.0, min(1.0, float(s_arm.get(uid, 0.0)) / arm_max)) if u.body_armor_max > 0 else 0.0

        if is_my:
            my_tot_surv += sv
            if tier != 2:
                my_nonfod += sv
        else:
            en_tot_surv += sv
            if tier != 2:
                en_nonfod += sv

        if tier == 0:
            buf[0] += sv
            buf[1] += sv * hp_frac
            buf[2] += sv * arm_frac
            w_t = 1.40
        elif tier == 1:
            buf[3] += sv
            buf[4] += sv * hp_frac
            buf[5] += sv * arm_frac
            w_t = 1.00
        else:
            buf[6] += sv
            w_t = 0.35

        # [7] Low-HP vulnerability / execution exposure
        cur_hp = float(s_hp.get(uid, 0.0))
        if cur_hp <= max(28.0, hp_max * 0.35):
            buf[7] += sv * (1.0 - hp_frac) * w_t

        # [8] Morale pressure (higher = worse morale / closer to collapse)
        mor = u.morale
        if mor == MORALE_BREAKING or mor == MORALE_FLEEING:
            buf[8] += sv * 1.0
        elif mor == MORALE_WAVERING:
            buf[8] += sv * 0.5
        elif mor == MORALE_CONFIDENT:
            buf[8] -= sv * 0.25

        # [9] Crowd-control impairment
        cc_v = 0.0
        if s_net.get(uid, False):
            cc_v += 0.60
        if s_dist.get(uid, False):
            cc_v += 0.40
        ovw_v = s_ovw.get(uid, 0)
        if ovw_v > 0:
            cc_v += min(0.50, 0.15 * float(ovw_v))
        buf[9] += sv * cc_v

        # [10] Unacted tempo power remaining in current round
        if uid in s_unact:
            buf[10] += sv * w_t

        # [11] Elevation control
        buf[11] += sv * float(b.levels[ti])

        # Local O(6) adjacency / exposure / surround geometry (strictly over visible active_list)
        adj_al = 0
        adj_en = 0
        for dn in range(6):
            nb_t = int(nb_arr[ti, dn])
            if nb_t < 0:
                continue
            occ_j = occ_at.get(nb_t)
            if occ_j is None:
                continue
            for j in occ_j:
                if j == i:
                    continue
                if active_list[j][1].side == u.side:
                    adj_al += 1
                else:
                    adj_en += 1

        if adj_en > 0:
            engaged_surv += sv

        # [12] Exposed Core OR isolated non-fodder surrounded by >= 2 enemies
        if tier == 0:
            if adj_en >= 1:
                buf[12] += sv
            elif adj_al == 0:
                # Only scan d<=2 melee threat for unscreened, unengaged CORE units
                for j in range(n_act):
                    if j == i:
                        continue
                    _, v, tj, sv_j, _ = active_list[j]
                    if sv_j > 0.20 and v.side != u.side and not v.is_armed_ranged and b.tile_dist(ti, tj) <= 2:
                        buf[12] += sv
                        break
        elif tier == 1 and adj_al == 0 and adj_en >= 2:
            buf[12] += sv * 0.75

        # [13] Surround pressure on non-fodder units
        if tier != 2 and adj_en > 0:
            buf[13] += sv * float(min(4, adj_en))

    # Fixed scale divisors so all raw features lie roughly in [-1, 3] before normalization
    scales = (6.0, 6.0, 6.0, 10.0, 10.0, 10.0, 8.0, 4.0, 6.0, 6.0, 10.0, 10.0, 4.0, 12.0)
    out = np.empty(TOTAL_FEAT_DIM, dtype=np.float32)
    for k in range(SIDE_FEAT_DIM):
        inv_s = 1.0 / scales[k]
        out[k] = my_f[k] * inv_s
        out[SIDE_FEAT_DIM + k] = en_f[k] * inv_s

    tot_surv = my_tot_surv + en_tot_surv
    out[28] = min(1.0, float(b.round) / 20.0)
    out[29] = min(1.0, tot_surv / 30.0)
    out[30] = engaged_surv / max(1.0, tot_surv)
    out[31] = 1.0 if min(my_nonfod, en_nonfod) <= 8.0 else 0.0
    return out


def pade_tanh_np(x: np.ndarray) -> np.ndarray:
    """Branch-free C1-smooth odd Padé [3/2] tanh approximation, bit-identical in Python & Squirrel."""
    xc = np.clip(x, -3.0, 3.0)
    x2 = xc * xc
    return xc * (27.0 + x2) / (27.0 + 9.0 * x2)


class TinyValueHeadInference:
    """Zero-PyTorch pure-NumPy/float inference wrapper for `tiny_value_head_v1.json`.

    Enforces exact antisymmetry: `dV = 0.5 * (f(x_my, x_en, c) - f(x_en, x_my, c))`.
    """

    def __init__(self, cfg: dict):
        self.mean = np.asarray(cfg["mean"], dtype=np.float32)
        self.inv_std = np.asarray(cfg["inv_std"], dtype=np.float32)
        self.w1 = np.asarray(cfg["w1"], dtype=np.float32)  # (H1, 32)
        self.b1 = np.asarray(cfg["b1"], dtype=np.float32)  # (H1,)
        self.w2 = np.asarray(cfg["w2"], dtype=np.float32)  # (H2, H1)
        self.b2 = np.asarray(cfg["b2"], dtype=np.float32)  # (H2,)
        self.w3 = np.asarray(cfg["w3"], dtype=np.float32)  # (H2,)
        self.b3 = float(cfg["b3"])
        self.scale_out = float(cfg.get("scale_out", 10.0))

    @classmethod
    def from_file(cls, path: pathlib.Path) -> "TinyValueHeadInference":
        return cls(json.loads(path.read_text(encoding="utf-8")))

    def _forward_one(self, z: np.ndarray) -> float:
        h1 = pade_tanh_np(self.w1 @ z + self.b1)
        h2 = pade_tanh_np(self.w2 @ h1 + self.b2)
        return float(np.dot(self.w3, h2) + self.b3)

    def eval_antisym(self, feat: np.ndarray) -> float:
        z_orig = (feat - self.mean) * self.inv_std
        # Swap [0:14] <-> [14:28], keep context [28:32] identical
        z_swap = np.empty_like(z_orig)
        z_swap[:SIDE_FEAT_DIM] = z_orig[SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM]
        z_swap[SIDE_FEAT_DIM : 2 * SIDE_FEAT_DIM] = z_orig[:SIDE_FEAT_DIM]
        z_swap[2 * SIDE_FEAT_DIM :] = z_orig[2 * SIDE_FEAT_DIM :]
        v1 = self._forward_one(z_orig)
        v2 = self._forward_one(z_swap)
        return 0.5 * (v1 - v2) * self.scale_out


_CACHED_VH: Optional[TinyValueHeadInference] = None
_CACHED_VH_PATH: Optional[str] = None


def get_cached_value_head(path: Optional[pathlib.Path] = None) -> Optional[TinyValueHeadInference]:
    global _CACHED_VH, _CACHED_VH_PATH
    if path is None:
        path = pathlib.Path(__file__).resolve().parent.parent / "data" / "tiny_value_head_v1.json"
    p_str = str(path)
    if _CACHED_VH is not None and _CACHED_VH_PATH == p_str:
        return _CACHED_VH
    if not path.exists():
        return None
    _CACHED_VH = TinyValueHeadInference.from_file(path)
    _CACHED_VH_PATH = p_str
    return _CACHED_VH
