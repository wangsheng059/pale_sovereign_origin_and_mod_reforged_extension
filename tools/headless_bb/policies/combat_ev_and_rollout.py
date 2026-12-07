"""22-Ply Soft-Kill Micro-Rollout, Counterfactual Focus Multipliers, Shieldwall EV and Main Turn Dispatch."""

from __future__ import annotations

import math
from typing import Dict, List, Optional, Set, Tuple

import numpy as np

from ..engine import (
    MORALE_BREAKING,
    MORALE_CONFIDENT,
    MORALE_FLEEING,
    MORALE_IGNORE,
    MORALE_STEADY,
    MORALE_WAVERING,
    UTILITY_ATTACK_IDS,
    ActorState,
    HeadlessBattle,
    ItemState,
    SkillState,
)
from ..hex_numba import (
    compute_reachable_dijkstra,
    find_approach_path_dijkstra,
    get_ranged_blocked_actors,
    has_line_of_sight,
)
from . import vanilla_backbone as _vanilla_backbone
from . import vanilla_engagement as _vanilla_engagement
from .necro_mentor import NecroMentorMixin
from .params import (
    DEFAULT_CROWN_PARAMS,
    GEN82_POLICY_VERSION,
    GEN83_POLICY_VERSION,
    NEUTRAL_CROWN_DEFAULTS,
    POLICY_SCHEMA_VERSION,
)
from .undead_formation import UndeadFormationMixin
from .vanilla_engagement import VanillaReforgedPolicy
from .wait_and_terrain import WaitAndTerrainMixin
from ..ml.value_features import extract_leaf_features, get_cached_value_head


class CombatEVAndRolloutMixin:
    """Plan A/B micro-rollout engine, target focus multipliers, Shieldwall EV, and player step_turn dispatch."""

    def __init__(
        self,
        params: Optional[Dict[str, float]] = None,
        strict_frozen: bool = False,
        policy_version: str = POLICY_SCHEMA_VERSION,
    ):
        super().__init__()
        base_defaults = NEUTRAL_CROWN_DEFAULTS if strict_frozen else DEFAULT_CROWN_PARAMS
        self.p: Dict[str, float] = dict(base_defaults)
        if params:
            self.p.update(params)
        self.strict_frozen: bool = bool(strict_frozen)
        self.policy_version: str = str(policy_version)
        self.use_gen82 = not strict_frozen and self.policy_version in (GEN82_POLICY_VERSION, GEN83_POLICY_VERSION)
        self.use_gen83 = not strict_frozen and self.policy_version == GEN83_POLICY_VERSION

    def g83_tac_mask(self) -> int:
        if self.strict_frozen:
            return 0
        m = 0
        if self.p.get("g83_cracked_focus", 0.0) >= 0.5:
            m |= 1
        if self.p.get("g83_squad_cover", 0.0) >= 0.5:
            m |= 2
        if self.p.get("g83_endgame_chase", 0.0) >= 0.5:
            m |= 4
        return m

    # ------------------------------------------------------------------
    # Plan A: 22-Ply Discounted Soft-Kill Micro-Rollout (`gamma = 0.92`)
    # 1:1 identical scalar playout engine for both `headless_bb` and Squirrel!
    # ------------------------------------------------------------------
    def _build_22ply_rollout_order(self, b: HeadlessBattle, root_uid: int, max_plies: int = 22) -> List[int]:
        order: List[int] = []
        seen_q: Set[int] = {root_uid}
        for uid in b.turn_queue:
            if uid in seen_q:
                continue
            u = b.actors[uid]
            if not u.alive or u.is_non_combatant or u.is_turn_done or u.morale == MORALE_FLEEING or u.is_stunned:
                continue
            if u.side != 0 and not b.is_visible_to_player(u):
                continue
            seen_q.add(uid)
            order.append(uid)
            if len(order) >= max_plies:
                return order
        # Cross-round extension into Round R+1 sorted by next-round effective Initiative!
        if len(order) < max_plies:
            next_rnd = [
                (u.effective_initiative() * (0.75 if (u.wait_spent and "perk.relentless" not in u.perks) else 1.0), u.uid)
                for u in b.actors
                if u.alive and not u.is_non_combatant and u.morale != MORALE_FLEEING and (u.side == 0 or b.is_visible_to_player(u))
            ]
            next_rnd.sort(key=lambda x: x[0], reverse=True)
            for _, uid in next_rnd:
                order.append(uid)
                if len(order) >= max_plies:
                    break
        return order

    def eval_22ply_micro_rollout(
        self,
        b: HeadlessBattle,
        root: ActorState,
        cand_tile: int,
        cand_target: Optional[ActorState],
        cand_skill: Optional[SkillState],
        n_root_swings: int,
    ) -> float:
        """Simulate `H <= 22` upcoming unit actions (`gamma = 0.92^step`) with soft-kill survival discounting."""
        live_uids = [
            u.uid for u in b.actors
            if u.alive and not u.is_non_combatant and u.morale != MORALE_FLEEING and (u.side == 0 or b.is_visible_to_player(u))
        ]
        if len(live_uids) < 2:
            return 0.0

        use_uni_ro = self.p.get("g62_universal_rollout", 0.0) >= 0.5
        has_necro_ally = any(
            u.alive and u.side == 0 and ("actives.bgp_necro_raise" in u.skills or "actives.bgp_corpse_explosion" in u.skills)
            for u in b.actors
        )
        corpse_val_bonus = (9.0 if b.oath == 2 else 5.5) if (use_uni_ro and has_necro_ally) else (7.5 if has_necro_ally else 0.0)

        sim_tile: Dict[int, int] = {}
        sim_hp: Dict[int, float] = {}
        sim_arm: Dict[int, float] = {}
        sim_mdef: Dict[int, float] = {}
        surv: Dict[int, float] = {}
        val_w: Dict[int, float] = {}
        sim_ovw: Dict[int, int] = {}
        sim_dist: Dict[int, bool] = {}
        sim_net: Dict[int, bool] = {}
        unacted_uids: Set[int] = (
            {uid for uid in b.turn_queue if b.actors[uid].alive and not b.actors[uid].is_turn_done}
            if use_uni_ro
            else set()
        )
        for uid in live_uids:
            u = b.actors[uid]
            sim_tile[uid] = cand_tile if uid == root.uid else u.tile
            sim_hp[uid] = float(u.hp)
            sim_arm[uid] = float(u.body_armor)
            sim_mdef[uid] = float(u.effective_mdef())
            surv[uid] = 1.0
            if use_uni_ro:
                sim_ovw[uid] = int(u.overwhelm_stacks)
                sim_dist[uid] = (u.distracted_turns > 0 or "effects.distracted" in u.effects)
                sim_net[uid] = ("effects.net" in u.effects or u.is_rooted)
                if u.side == 0:
                    if "isChief" in u.flags or "IsPlayerCharacter" in u.flags or "actives.bgp_necro_raise" in u.skills:
                        val_w[uid] = 1.85
                    elif (
                        u.cls in ("standard_bearer", "rf_sergeant", "rf_marshal")
                        or "actives.rally_the_troops" in u.skills
                        or "actives.rf_command" in u.skills
                        or "actives.rf_hold_steady" in u.skills
                    ):
                        val_w[uid] = 1.52
                    elif u.is_armed_ranged:
                        val_w[uid] = 1.34
                    elif u.is_lich:
                        val_w[uid] = 0.85 if b.oath == 1 else 1.12
                    elif u.is_summon:
                        val_w[uid] = 0.38
                    elif (
                        not u.has_shield
                        and "undead" not in u.flags
                        and (
                            "perk.duelist" in u.perks
                            or ("perk.nimble" in u.perks and "perk.dodge" in u.perks)
                            or u.hp_max <= 85
                            or u.body_armor_max <= 115
                        )
                    ):
                        val_w[uid] = 1.44
                    elif not u.has_shield and "undead" not in u.flags:
                        val_w[uid] = 1.20
                    else:
                        val_w[uid] = 1.05
                else:
                    val_w[uid] = 0.95 + 0.34 * self._unit_offense_threat(u)
            else:
                if u.side == 0:
                    if "isChief" in u.flags:
                        val_w[uid] = 1.75
                    elif u.is_armed_ranged:
                        val_w[uid] = 1.30
                    elif u.is_lich:
                        val_w[uid] = 0.85 if b.oath == 1 else 1.10
                    elif u.is_summon:
                        val_w[uid] = 0.38
                    else:
                        val_w[uid] = 1.20
                else:
                    val_w[uid] = 0.95 + 0.32 * self._unit_offense_threat(u)

        b.stats["rollout_calls"] += 1
        use_fow_ro = self.p.get("g65_fow_local_rollout", 0.0) >= 0.5
        use_dual_ro = self.p.get("g65_dual_target_rollout", 0.0) >= 0.5

        def apply_soft_hit_state(
            atk: ActorState,
            dfn: ActorState,
            exp_hp_raw: float,
            exp_arm_raw: float,
            p_hit: float,
            n_sw: int,
            weight: float,
            s_hp: Dict[int, float],
            s_arm: Dict[int, float],
            s_surv: Dict[int, float],
            s_ovw: Dict[int, int],
            s_unact: Set[int],
        ) -> float:
            if n_sw <= 0 or exp_hp_raw <= 0.5:
                return 0.0
            uid_d = dfn.uid
            old_surv = s_surv[uid_d]
            if old_surv <= 0.04:
                return 0.0
            if use_uni_ro and "perk.overwhelm" in atk.perks and atk.side != dfn.side and uid_d in s_unact:
                s_ovw[uid_d] = min(7, s_ovw.get(uid_d, 0) + n_sw)
            hp_dealt = min(s_hp[uid_d] + 12.0, p_hit * exp_hp_raw * n_sw)
            arm_dealt = min(s_arm[uid_d], p_hit * exp_arm_raw * n_sw)
            s_arm[uid_d] = max(0.0, s_arm[uid_d] - arm_dealt)
            s_hp[uid_d] -= hp_dealt
            # Soft-kill transition eliminates the deterministic "fractional-HP zombie" artifact!
            kill_thresh = max(16.0, exp_hp_raw * 0.85)
            if s_hp[uid_d] <= 0.0:
                new_surv = max(0.0, old_surv * (1.0 - min(0.92, p_hit * 1.05)))
            elif s_hp[uid_d] < kill_thresh:
                p_fin = min(0.85, p_hit * (1.0 - s_hp[uid_d] / kill_thresh))
                new_surv = old_surv * (1.0 - p_fin)
            else:
                new_surv = old_surv
            s_surv[uid_d] = new_surv
            delta_kill = max(0.0, old_surv - new_surv)
            w_d = val_w[uid_d]
            corpse_b = corpse_val_bonus if (dfn.side != 0 and "ghost" not in dfn.flags) else 0.0
            ev_step = (hp_dealt * 0.55 + arm_dealt * 0.14 + delta_kill * (26.0 + corpse_b)) * w_d
            if dfn.side == 0 and s_hp[uid_d] <= dfn.hp_max * 0.25 and not dfn.is_summon and not (dfn.is_lich and b.oath == 1):
                ev_step *= 1.45
            return ev_step * weight if atk.side == 0 else -ev_step * weight

        # Step 0: Apply root actor's candidate action purely as a state transition `s -> s'` (updating `sim_hp`, `sim_arm`, `surv`)
        # without re-adding immediate Step-0 reward into `net_ev` (since `query_target_value` already scores `R_0(s, a)` with full perks/stances)!
        if cand_target is not None and cand_target.uid in surv and cand_skill is not None and n_root_swings > 0:
            ehp0, earm0 = b.expected_damage_against(root, cand_target, cand_skill)
            ph0 = b.calc_hitchance(root, cand_target, cand_skill, from_tile=cand_tile) / 100.0
            apply_soft_hit_state(root, cand_target, ehp0, earm0, ph0, n_root_swings, 0.0, sim_hp, sim_arm, surv, sim_ovw, unacted_uids)

        gamma = float(self.p.get("rollout_gamma", 0.52))
        fow_ambush_ev = 0.0
        if use_fow_ro and hasattr(self, "_get_belief_particles"):
            for fp in self._get_belief_particles(b, root):
                if fp["is_ranged"] or fp["weight"] < 0.45:
                    continue
                d_fp = b.tile_dist(cand_tile, fp["tile"])
                if d_fp <= fp["reach"] + 1:
                    screened_fp = any(
                        b.neighbors[cand_tile, dn] >= 0
                        and b.occ_actor[b.neighbors[cand_tile, dn]] >= 0
                        and b.occ_actor[b.neighbors[cand_tile, dn]] != root.uid
                        and b.actors[b.occ_actor[b.neighbors[cand_tile, dn]]].side == 0
                        and (
                            b.actors[b.occ_actor[b.neighbors[cand_tile, dn]]].has_shield
                            or b.actors[b.occ_actor[b.neighbors[cand_tile, dn]]].faction == 2
                        )
                        and b.tile_dist(b.neighbors[cand_tile, dn], fp["tile"]) <= d_fp
                        for dn in range(6)
                    )
                    if not screened_fp:
                        ph_fp = max(0.05, min(0.85, (62.0 - sim_mdef[root.uid]) / 100.0))
                        ehp_fp = 22.0 * fp["threat"]
                        earm_fp = 30.0 * fp["threat"]
                        fow_ambush_ev -= (ph_fp * ehp_fp * 0.55 + ph_fp * min(sim_arm[root.uid], earm_fp) * 0.14) * val_w[root.uid] * gamma * fp["weight"] * 0.65
                        break

        max_ro_plies = 6 if self.p.get("g72_rollout_6ply", 0.0) >= 0.5 else 22
        order = self._build_22ply_rollout_order(b, root.uid, max_plies=max_ro_plies)

        def _estimate_hit_tuple(
            u: ActorState,
            tgt: ActorState,
            d_uv: int,
            reach_u: int,
            atk_ap: int,
            is_rng: bool,
            u_sk: Optional[SkillState],
            s_tile: Dict[int, int],
            s_mdef: Dict[int, float],
            s_surv: Dict[int, float],
            s_ovw: Dict[int, int],
            s_dist: Dict[int, bool],
        ) -> Tuple[float, float, float, int]:
            vid = tgt.uid
            if u_sk is not None:
                ehp_u, earm_u = b.expected_damage_against(u, tgt, u_sk)
            else:
                raw_d = (u.dmg_min + u.dmg_max) * 0.5
                ehp_u = max(8.0, raw_d * 0.45)
                earm_u = raw_d * 0.85
            if use_uni_ro:
                was_dist_live = (u.distracted_turns > 0 or "effects.distracted" in u.effects)
                if was_dist_live and not s_dist.get(u.uid, False):
                    ehp_u /= 0.65
                    earm_u /= 0.65
            surr_v = 0
            if not is_rng:
                surr_v = max(
                    0,
                    sum(
                        1 for aid in live_uids
                        if s_surv[aid] > 0.25 and b.actors[aid].side == u.side and b.tile_dist(s_tile[aid], s_tile[vid]) == 1
                    ) - 1,
                )
            if use_uni_ro:
                ovw_st = s_ovw.get(u.uid, 0)
                base_ovw = u.overwhelm_stacks
                cur_ovw_f = max(0.30, 1.0 - 0.10 * ovw_st) / max(0.30, 1.0 - 0.10 * base_ovw)
                eff_rsk_u = int(round(u.effective_rsk() * cur_ovw_f))
                eff_msk_u = int(round(u.effective_msk() * cur_ovw_f))
                acc_u = eff_rsk_u - tgt.effective_rdef() - d_uv * 3 if is_rng else (eff_msk_u - s_mdef[vid] + surr_v * 5)
            else:
                acc_u = u.effective_rsk() - tgt.effective_rdef() - d_uv * 3 if is_rng else (u.effective_msk() - s_mdef[vid] + surr_v * 5)
            ph_u = max(0.05, min(0.95, acc_u / 100.0))
            nsw_u = 2 if (d_uv <= reach_u and atk_ap <= 4 and u.ap_max >= 8) else 1
            return ehp_u, earm_u, ph_u, nsw_u

        def _run_continuation(
            start_idx: int,
            init_disc: float,
            s_tile: Dict[int, int],
            s_hp: Dict[int, float],
            s_arm: Dict[int, float],
            s_mdef: Dict[int, float],
            s_surv: Dict[int, float],
            s_ovw: Dict[int, int],
            s_dist: Dict[int, bool],
            s_net: Dict[int, bool],
            s_unact: Set[int],
            allow_enemy_split: bool,
            forced_first_v: Optional[Tuple[ActorState, int]] = None,
        ) -> float:
            ev_acc = 0.0
            disc = init_disc
            enemy_split_checked = not allow_enemy_split
            for ord_i in range(start_idx, len(order)):
                uid_u = order[ord_i]
                if forced_first_v is None or ord_i > start_idx:
                    disc *= gamma
                if disc < 0.002:
                    break
                su = s_surv.get(uid_u, 0.0)
                if su <= 0.05:
                    continue
                u = b.actors[uid_u]
                tu = s_tile[uid_u]
                u_sk = self._best_primary_attack_skill(u)
                atk_ap = u_sk.ap if u_sk is not None else (6 if (u.main is not None and u.main.is_2h) else 4)
                is_rng = u.is_armed_ranged and u.main is not None
                u_netted = s_net.get(uid_u, False) if use_uni_ro else u.is_rooted
                if is_rng:
                    in_zoc_u = any(
                        s_surv.get(vid, 0.0) > 0.20 and b.actors[vid].side != u.side and not b.actors[vid].is_armed_ranged
                        and b.tile_dist(tu, s_tile[vid]) == 1
                        for vid in live_uids
                    )
                    if in_zoc_u:
                        if use_uni_ro:
                            s_unact.discard(uid_u)
                            s_ovw[uid_u] = 0
                            s_dist[uid_u] = False
                        continue
                    reach_u = u.main.r_max
                    max_d_u = reach_u + (0 if u_netted else 1)
                else:
                    reach_u = u_sk.max_r if u_sk is not None else max(1, u.ideal_range)
                    step_b = 0 if u_netted else max(0, (min(9, u.ap_max) - atk_ap) // 2)
                    max_d_u = reach_u + min(3, step_b)

                if forced_first_v is not None and ord_i == start_idx:
                    best_v, best_d_uv = forced_first_v
                else:
                    best_v = None
                    best_v_sc = -9999.0
                    best_d_uv = 99
                    sec_v: Optional[ActorState] = None
                    sec_v_sc = -9999.0
                    sec_d_uv = 99
                    is_local_foe = (u.side != root.side) and (
                        b.tile_dist(tu, cand_tile) <= max_d_u + 1
                        or (cand_target is not None and u.uid == cand_target.uid)
                    )
                    want_split = (not enemy_split_checked) and is_local_foe
                    if is_local_foe:
                        enemy_split_checked = True
                    for vid in live_uids:
                        if s_surv[vid] <= 0.06:
                            continue
                        v = b.actors[vid]
                        if v.side == u.side:
                            continue
                        d_uv = b.tile_dist(tu, s_tile[vid])
                        if d_uv > max_d_u or (is_rng and d_uv < 2):
                            continue
                        hp_ratio = 1.35 if s_hp[vid] <= 38.0 else (1.15 if s_hp[vid] <= v.hp_max * 0.55 else 1.0)
                        net_mult = (1.30 if vid in s_unact else 1.16) if (use_uni_ro and s_net.get(vid, False)) else 1.0
                        sc_v = val_w[vid] * hp_ratio * net_mult - max(0, d_uv - reach_u) * 0.22 - s_mdef[vid] * 0.008
                        if sc_v > best_v_sc:
                            if want_split and best_v is not None:
                                sec_v, sec_v_sc, sec_d_uv = best_v, best_v_sc, best_d_uv
                            best_v_sc = sc_v
                            best_v = v
                            best_d_uv = d_uv
                        elif want_split and sc_v > sec_v_sc:
                            sec_v_sc = sc_v
                            sec_v = v
                            sec_d_uv = d_uv

                    if (
                        want_split
                        and best_v is not None
                        and sec_v is not None
                        and best_v_sc > 0.05
                        and sec_v_sc >= best_v_sc * 0.80
                        and (root.uid in (best_v.uid, sec_v.uid) or (cand_target is not None and u.uid == cand_target.uid))
                    ):
                        enemy_split_checked = True
                        high_risk = False
                        for cand_vv, cand_dd in ((best_v, best_d_uv), (sec_v, sec_d_uv)):
                            if "isChief" in cand_vv.flags or cand_vv.is_armed_ranged:
                                high_risk = True
                                break
                            eh_c, _, ph_c, nsw_c = _estimate_hit_tuple(
                                u, cand_vv, cand_dd, reach_u, atk_ap, is_rng, u_sk, s_tile, s_mdef, s_surv, s_ovw, s_dist
                            )
                            if ph_c * eh_c * nsw_c > max(12.0, s_hp[cand_vv.uid] * 0.35):
                                high_risk = True
                                break
                        if high_risk:
                            b.stats["dual_branch_triggers"] += 1
                            s1 = max(0.05, best_v_sc)
                            s2 = max(0.05, sec_v_sc)
                            w1 = s1 / (s1 + s2)
                            w2 = 1.0 - w1
                            t2 = dict(s_tile)
                            h2 = dict(s_hp)
                            a2 = dict(s_arm)
                            m2 = dict(s_mdef)
                            sv2 = dict(s_surv)
                            ov2 = dict(s_ovw)
                            ds2 = dict(s_dist)
                            nt2 = dict(s_net)
                            un2 = set(s_unact)
                            ev_b1 = _run_continuation(
                                ord_i, disc, s_tile, s_hp, s_arm, s_mdef, s_surv, s_ovw, s_dist, s_net, s_unact,
                                allow_enemy_split=False, forced_first_v=(best_v, best_d_uv),
                            )
                            ev_b2 = _run_continuation(
                                ord_i, disc, t2, h2, a2, m2, sv2, ov2, ds2, nt2, un2,
                                allow_enemy_split=False, forced_first_v=(sec_v, sec_d_uv),
                            )
                            return ev_acc + w1 * ev_b1 + w2 * ev_b2

                if best_v is None and use_uni_ro and u_netted:
                    s_net[uid_u] = False
                    s_mdef[uid_u] = float(max(0, u.mdef))
                    s_unact.discard(uid_u)
                    s_ovw[uid_u] = 0
                    s_dist[uid_u] = False
                    continue

                if best_v is not None:
                    vid = best_v.uid
                    if not is_rng and best_d_uv > reach_u:
                        for dn in range(6):
                            nb_v = int(b.neighbors[s_tile[vid], dn])
                            if nb_v >= 0 and b.static_blocked[nb_v] == 0 and b.tile_dist(tu, nb_v) <= max_d_u - reach_u + 1:
                                s_tile[uid_u] = nb_v
                                break
                    ehp_u, earm_u, ph_u, nsw_u = _estimate_hit_tuple(
                        u, best_v, best_d_uv, reach_u, atk_ap, is_rng, u_sk, s_tile, s_mdef, s_surv, s_ovw, s_dist
                    )
                    ev_acc += apply_soft_hit_state(u, best_v, ehp_u, earm_u, ph_u, nsw_u, su * disc, s_hp, s_arm, s_surv, s_ovw, s_unact)
                if use_uni_ro:
                    s_unact.discard(uid_u)
                    s_ovw[uid_u] = 0
                    s_dist[uid_u] = False

            # Phase 1B: Optional strictly public-observation antisymmetric Tiny MLP leaf value head + Train leaf collector
            vh_alpha = float(self.p.get("g72_tiny_value_head", 0.0))
            leaf_col = getattr(b, "_leaf_collector", None)
            if vh_alpha > 1e-6 or leaf_col is not None:
                leaf_feat = extract_leaf_features(
                    b, root.side, live_uids, s_tile, s_hp, s_arm, s_surv, s_ovw, s_dist, s_net, s_unact
                )
                if leaf_col is not None:
                    leaf_col(leaf_feat, b.round, getattr(b, "_active_persp_side", 0))
                if vh_alpha > 1e-6:
                    vh_mod = get_cached_value_head()
                    if vh_mod is not None:
                        dv_leaf = vh_mod.eval_antisym(leaf_feat)
                        clamp_c = float(self.p.get("g72_value_head_clamp", 0.0))
                        if clamp_c <= 0.0:
                            clamp_c = 12.0
                        ev_acc += vh_alpha * max(-clamp_c, min(clamp_c, dv_leaf))
            return ev_acc

        net_ev = fow_ambush_ev + _run_continuation(
            0, 1.0, sim_tile, sim_hp, sim_arm, sim_mdef, surv, sim_ovw, sim_dist, sim_net, unacted_uids,
            allow_enemy_split=use_dual_ro, forced_first_v=None,
        )
        return net_ev

    # ------------------------------------------------------------------
    # Dynamic Capability Threat & Target Valuation (`scoreFocusTarget`)
    # ------------------------------------------------------------------
    def _unit_offense_threat(self, e: ActorState) -> float:
        """Dynamic threat score computed strictly from visible weapons, bag items, perks, and stats."""
        best_dmg = (e.dmg_min + e.dmg_max) * 0.5
        if e.main is not None:
            best_dmg = max(best_dmg, (e.main.dmg_min + e.main.dmg_max) * 0.5)
        has_bag_ranged = False
        for bi in e.bag:
            if bi.is_melee or bi.is_ranged:
                best_dmg = max(best_dmg, (bi.dmg_min + bi.dmg_max) * 0.5 * 0.92)
            if bi.is_ranged:
                has_bag_ranged = True

        sk_val = max(e.effective_msk(), e.effective_rsk() if (e.is_armed_ranged or has_bag_ranged) else 0)
        thr = (best_dmg / 55.0) * (sk_val / 68.0)
        if e.main is not None and e.main.is_2h and not e.has_shield:
            thr *= 1.28
        if e.is_armed_ranged:
            thr *= 1.24
        if "perk.berserk" in e.perks or "perk.killing_frenzy" in e.perks:
            thr *= 1.14
        if self.p.get("g65_elite_volley_focus", 0.0) >= 0.5:
            if "actives.fire_handgonne" in e.skills or (e.main is not None and e.main.is_firearm):
                thr *= 1.38
            elif "actives.throw_daze_bomb" in e.skills or "actives.throw_fire_bomb" in e.skills:
                thr *= 1.28
            elif "actives.root" in e.skills or "actives.insect_swarm" in e.skills or "actives.horror" in e.skills or "actives.miasma" in e.skills:
                thr *= 1.25
        if "effects.shieldwall" in e.effects and e.has_shield:
            thr *= self.p["tank_shieldwall_deprio"]
        return max(0.35, min(2.40, thr))

    def query_target_value(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        target: ActorState,
        sk: Optional[SkillState] = None,
        from_tile: Optional[int] = None,
    ) -> float:
        base_v = super().query_target_value(b, actor, target, sk=sk, from_tile=from_tile)
        if base_v <= 0.0:
            return base_v
        return self._apply_crown_focus_multipliers(b, actor, target, sk, from_tile, base_v)

    def _apply_crown_focus_multipliers(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        target: ActorState,
        sk: Optional[SkillState],
        from_tile: Optional[int],
        base_v: float,
    ) -> float:
        # 1. Dynamic capability threat focus (`cap_focus_weight`)
        w_cap = self.p["cap_focus_weight"]
        if w_cap > 0.0:
            thr = self._unit_offense_threat(target)
            base_v *= 1.0 + w_cap * (thr - 1.0)

        # 2. Reforged `rf_squire` rule: deprioritize Squire while enemy Knight is visibly alive or known in `obs_enemies`!
        pub_fc = b.get_public_hostile_info()
        if target.cls == "rf_squire":
            obs_map_fc = pub_fc["obs_enemies"]
            knight_alive = any(
                e.alive and e.side == target.side and e.cls in ("knight", "rf_knight_anointed") and b.is_visible_to_player(e)
                for e in b.actors
            ) or any(
                rec.get("cls") in ("knight", "rf_knight_anointed") for rec in obs_map_fc.values()
            )
            if knight_alive:
                base_v *= self.p["squire_mult"]

        # 3. Locked Doctrine 5: Fleeing & Adjacent Breaking deprioritization + `连锁白` Morale-Cascade exception!
        use_sk = sk or self._best_primary_attack_skill(actor)
        exp_hp = b.expected_damage_against(actor, target, use_sk)[0] if use_sk is not None else 25.0
        likely_kill = exp_hp * 1.15 >= target.hp
        if (self.use_gen82 and use_sk is not None and use_sk.is_ranged and actor.main is not None
                and actor.main.is_throw and target.has_shield and target.off.rdef >= 18 and not likely_kill):
            base_v *= 0.85

        if target.morale == MORALE_FLEEING:
            # Undo Vanilla 0.45x first, then apply Doctrine 5
            raw_unpen = base_v / 0.45
            cascade_enemies = sum(
                1 for e in b.actors
                if e.alive and e.side == target.side and e.uid != target.uid and b.is_visible_to_player(e)
                and e.morale in (MORALE_WAVERING, MORALE_BREAKING) and "undead" not in e.flags
                and b.tile_dist(target.tile, e.tile) <= 4
            )
            berserk_chain = (
                likely_kill and "perk.berserk" in actor.perks and not actor.berserk_spent_this_turn
                and any(
                    e.alive and e.side == target.side and e.uid != target.uid and e.morale != MORALE_FLEEING
                    and b.is_visible_to_player(e)
                    and b.tile_dist(actor.tile if from_tile is None else from_tile, e.tile) <= actor.ideal_range
                    for e in b.actors
                )
            )
            cleanup_straggler = (
                self.p.get("eg_routing_exec", 0.0) >= 0.5
                and not pub_fc["has_undiscovered"]
                and pub_fc["fog_discovered"] == 0
                and not any(
                    e.alive and e.side == target.side and e.morale != MORALE_FLEEING and b.is_visible_to_player(e)
                    for e in b.actors
                )
            )
            if likely_kill and (cascade_enemies >= 2 or berserk_chain):
                base_v = raw_unpen * self.p["cascade_kill_bonus"]
            elif cleanup_straggler:
                base_v = raw_unpen * 0.90
            else:
                base_v = raw_unpen * self.p["fleeing_mult"]

        elif target.morale == MORALE_BREAKING:
            u_t = actor.tile if from_tile is None else from_tile
            if b.tile_dist(u_t, target.tile) == 1:
                cascade_enemies = sum(
                    1 for e in b.actors
                    if e.alive and e.side == target.side and e.uid != target.uid and b.is_visible_to_player(e)
                    and e.morale in (MORALE_WAVERING, MORALE_BREAKING) and "undead" not in e.flags
                    and b.tile_dist(target.tile, e.tile) <= 4
                )
                if likely_kill and cascade_enemies >= 2:
                    base_v *= self.p["cascade_kill_bonus"]
                else:
                    other_active = any(
                        e.alive and e.side == target.side and e.uid != target.uid and e.morale > MORALE_BREAKING
                        and b.is_visible_to_player(e)
                        and b.tile_dist(u_t, e.tile) <= actor.ideal_range
                        for e in b.actors
                    )
                    if other_active:
                        base_v *= self.p["adj_breaking_mult"]

        # Prey mark focus for undead allies & Chief (+45% target attraction)
        if target.prey_turns > 0 and ("undead" in actor.flags or "isChief" in actor.flags):
            base_v *= 1.45

        # Gen 62 Same-Turn Net Focus-Fire & Clean Anti-Geist Melee Priority
        if target.morale != MORALE_FLEEING:
            if self.p.get("g62_universal_rollout", 0.0) >= 0.5:
                if "effects.net" in target.effects or target.is_rooted:
                    base_v *= 1.34 if not target.is_turn_done else 1.22
                elif "perk.overwhelm" in actor.perks and not target.is_turn_done and target.overwhelm_stacks < 4 and self._unit_offense_threat(target) >= 1.25:
                    base_v *= 1.12
            if self.p.get("g63_s4_necro_geist", 0.0) >= 0.5 and (target.cls in ("ghost", "rf_banshee") or "ghost" in target.flags):
                u_t_g = actor.tile if from_tile is None else from_tile
                if use_sk is not None and use_sk.is_ranged and use_sk.id != "actives.pale_weaken":
                    base_v *= 0.15
                elif b.tile_dist(u_t_g, target.tile) <= 2:
                    n_sw_g = max(1, actor.ap // max(1, use_sk.ap if use_sk is not None else 4))
                    th_g = b.calc_hitchance(actor, target, use_sk, from_tile=from_tile) if use_sk is not None else 35
                    p_any = 1.0 - ((1.0 - th_g / 100.0) ** n_sw_g)
                    has_nl = "perk.nine_lives" in target.perks and not target.nine_lives_spent
                    m_bonus = (0.35 + p_any * 0.45) if (has_nl and n_sw_g >= 2) else (p_any * 0.65 + (0.22 if n_sw_g >= 2 else 0.0))
                    base_v *= 1.30 + m_bonus
            if self.p.get("g62_necro_hills_tactics", 0.0) >= 0.5:
                # Boost adjacent Necromancer (`d == 1`) & close Geist (`d <= 2`) melee finish without luring obstructed ranged shots or pathfinding!
                u_t_chk = actor.tile if from_tile is None else from_tile
                d_t_chk = b.tile_dist(u_t_chk, target.tile)
                if use_sk is not None and not use_sk.is_ranged:
                    if ("actives.raise_undead" in target.skills or "actives.possess_undead" in target.skills) and d_t_chk == 1:
                        base_v *= 1.42
                    elif target.cls in ("ghost", "rf_banshee") and d_t_chk <= 2 and self.p.get("g63_s4_necro_geist", 0.0) < 0.5:
                        base_v *= 1.35
        # Gen 55 Orthogonal Focus-Fire Factors (active non-fleeing enemies):
        if target.morale != MORALE_FLEEING:
            if self.p.get("wounded_focus", 0.0) >= 0.5 and target.hp_pct <= 0.55:
                base_v *= 1.24
            if self.p.get("pole_unshielded", 0.0) >= 0.5 and not actor.is_armed_ranged and actor.ideal_range >= 2 and not likely_kill:
                base_v *= 0.74 if target.has_shield else 1.18
            if self.p.get("cmd_banner_focus", 0.0) >= 0.5 and (
                target.cls in ("standard_bearer", "rf_sergeant", "rf_marshal")
                or "actives.rally_the_troops" in target.skills
                or "actives.rf_command" in target.skills
                or "actives.rf_hold_steady" in target.skills
            ):
                base_v *= 1.38

        # 4. Cracked-Armor Concentration, Weapon-to-Armor Matchup & Pre-emptive Turn Denial (`focus_cracked_armor`)
        use_g83_crack = not self.strict_frozen and self.p.get("g83_cracked_focus", 0.0) >= 0.5
        if self.p.get("focus_cracked_armor", 0.0) >= 0.5 and target.morale != MORALE_FLEEING:
            max_r_crk = sk.max_r if sk is not None else max(1, actor.ideal_range)
            in_strike_crk = from_tile is None and b.tile_dist(actor.tile, target.tile) <= max_r_crk
            is_cracked_heavy = (
                use_g83_crack
                and in_strike_crk
                and target.body_armor_max >= 140
                and 55 < target.body_armor <= int(target.body_armor_max * 0.42)
                and target.hp_pct <= 0.85
            )
            # Concentrate fire on enemies whose body armor is stripped/cracked (`<= 55` from `> 50` max, or in-range cracked heavy plate)
            if target.body_armor_max > 50 and target.body_armor <= 55:
                base_v *= 1.24
            elif is_cracked_heavy:
                base_v *= 1.24
            # Pre-emptive turn denial: bonus for killing or hitting an enemy BEFORE they act this round!
            if not target.is_turn_done and target.ap >= 4 and not target.is_stunned:
                base_v *= 1.22 if likely_kill else 1.08
            # Weapon-to-armor synergy: Hammers/Maces/Crossbows crack heavy plate; Cleavers/Swords/Bows shred cracked/light armor!
            if actor.main is not None and not likely_kill:
                wt = actor.main.wep_types
                if actor.main.is_bow:
                    if target.body_armor <= 90 or is_cracked_heavy:
                        base_v *= 1.28
                    elif target.body_armor >= 180:
                        base_v *= 0.72
                elif not actor.main.is_ranged:
                    if "Hammer" in wt or "Mace" in wt:
                        if target.body_armor >= 150:
                            base_v *= 1.16
                    elif "Cleaver" in wt or "Sword" in wt or "Spear" in wt or (is_cracked_heavy and "Polearm" in wt):
                        if target.body_armor <= 60 or is_cracked_heavy:
                            base_v *= 1.20
                        elif target.body_armor >= 185:
                            base_v *= 0.85

        # Gen 77 (#4 `g77_r04_2h_hammer_armor_match`): 6-AP 2H Hammer/Mace armor-cracking matchup vs heavy-armor elites
        if (
            self.p.get("g77_r04_2h_hammer_armor_match", 0.0) >= 0.5
            and target.morale != MORALE_FLEEING
            and actor.main is not None
            and not actor.main.is_ranged
            and actor.main.is_2h
            and ("Hammer" in actor.main.wep_types or "Mace" in actor.main.wep_types)
        ):
            is_heavy_elite = (
                target.body_armor >= 140
                or target.cls in ("rf_zombie_hero", "rf_zombie_hero_bodyguard", "knight", "rf_knight_anointed", "hedge_knight", "orc_warlord", "barbarian_champion")
                or ("racial.champion" in target.effects and target.body_armor >= 90)
            )
            if is_heavy_elite:
                base_v *= 1.32
            elif target.body_armor <= 25 and not likely_kill:
                base_v *= 0.72

        # 5. Gen 61 Endgame Surround Concentration (`g61_endgame_harvest`): collapse remaining <=4 non-Shieldwall enemies together!
        if self.p.get("g61_endgame_harvest", 0.0) >= 0.5 and target.morale != MORALE_FLEEING and "effects.shieldwall" not in target.effects:
            act_e_cnt = sum(1 for e in b.actors if e.alive and e.side == target.side and e.morale != MORALE_FLEEING)
            if act_e_cnt <= 4:
                ally_zoc_on_tgt = b.zoc_count_at(target.tile, target.side)
                if ally_zoc_on_tgt >= 2:
                    base_v *= 1.0 + 0.14 * min(3, ally_zoc_on_tgt)
                if target.body_armor <= 35:
                    base_v *= 1.18

        # 6. Gen 64 Three Targeted Tactical Breakthroughs (Ancient15 Seam Breach, Nomad20 Devil/Exec Lock, Barbarian16 Adrenaline)
        if target.morale != MORALE_FLEEING:
            max_reach_Now = sk.max_r if sk is not None else max(1, actor.ideal_range)
            in_strike_now = from_tile is None and b.tile_dist(actor.tile, target.tile) <= max_reach_Now
            # Strictly in-range Row-1 Ancient15 unshielded Honor Guard focus (`in_strike_now`, `ideal_range == 1`)!
            if in_strike_now and self.p.get("g64_ancient_pike_ce_breach", 0.0) >= 0.5 and "skeleton" in target.flags:
                is_skel_caster = "actives.horror" in target.skills or "actives.miasma" in target.skills
                if not is_skel_caster and not target.has_shield and target.ideal_range == 1:
                    base_v *= self.p.get("g64_ancient_unshield_mult", 1.20)

            if self.p.get("g64_nomad_sand_net_lock", 0.0) >= 0.5 and target.cls in ("desert_devil", "executioner"):
                if target.is_rooted or target.daze_turns > 0 or target.stagger_turns > 0 or b.zoc_count_at(target.tile, target.side) >= 2:
                    base_v *= 1.24

            if in_strike_now and self.p.get("g64_anti_adrenaline_sync", 0.0) >= 0.5:
                if "effects.adrenaline" in target.effects and target.hp_pct <= 0.65:
                    base_v *= 1.18
                elif target.cls == "barbarian_champion" and not target.has_shield and not target.is_turn_done and target.hp_pct <= 0.75:
                    base_v *= 1.12

            # Gen 65 Historical Synthesis (`g65_elite_volley_focus`: Mentor campaign squad focus, strictly `in_strike_now` so melee pathfinding never scatters formation!):
            if in_strike_now and self.p.get("g65_elite_volley_focus", 0.0) >= 0.5 and any(a.alive and a.side == 0 and "isChief" in a.flags for a in b.actors):
                is_rng_atk = use_sk is not None and use_sk.is_ranged
                if "actives.horror" in target.skills or "actives.miasma" in target.skills or "actives.root" in target.skills or "actives.insect_swarm" in target.skills:
                    base_v *= 1.38 if is_rng_atk else 1.22
                elif target.body_armor < 175 and (
                    target.cls in ("standard_bearer", "rf_sergeant", "rf_marshal")
                    or "actives.rally_the_troops" in target.skills
                    or "actives.rf_command" in target.skills
                    or "actives.rf_hold_steady" in target.skills
                ):
                    base_v *= 1.26
                if target.hp_pct <= 0.55 and self._unit_offense_threat(target) >= 1.15 and "effects.shieldwall" not in target.effects:
                    base_v *= 1.22
                breach_m = 1.0
                for bro in b.actors:
                    if not bro.alive or bro.side != 0 or bro.faction != 1:
                        continue
                    is_ch_b = "isChief" in bro.flags
                    if is_ch_b or bro.is_armed_ranged:
                        if b.tile_dist(target.tile, bro.tile) <= 2:
                            breach_m = max(breach_m, 1.80 if is_ch_b else 1.35)
                base_v *= breach_m

        return base_v

    # ------------------------------------------------------------------
    # Ataraxos Counterfactual Shieldwall EV (`evaluateShieldwallEV`)
    # ------------------------------------------------------------------
    def _should_use_shieldwall_ev(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        sw = actor.skills.get("actives.shieldwall")
        if sw is None or not actor.has_shield or "effects.shieldwall" in actor.effects:
            return False
        ok, _, _ = self._can_afford(b, actor, sw)
        if not ok:
            return False

        # Estimate incoming expected HP-equivalent loss without vs with Shieldwall this round
        adj_sw = b.adj_sw_allies(actor)
        cur_mdef = actor.effective_mdef(adj_sw)
        sw_gain = int(round(actor.off.mdef * (1.25 if actor.spec_shield else 1.0))) + adj_sw * 5
        inc_hp_saved = 0.0
        threat_cnt = 0
        uphill_melee = 0
        uphill_ranged = 0
        hills_sw = self.p.get("g62_hills_uphill_sw", 0.0) >= 0.5
        free_leftover = self.p.get("sw_free_leftover_ap", 0.0) >= 0.5

        for e in b.actors:
            if not e.alive or e.side == actor.side or e.morale == MORALE_FLEEING or e.is_stunned:
                continue
            d = b.tile_dist(actor.tile, e.tile)
            e_higher = int(b.levels[e.tile]) > int(b.levels[actor.tile])
            if e.is_armed_ranged:
                if (free_leftover or (hills_sw and e_higher)) and d <= 8 and b.zoc_count_at(e.tile, e.side) == 0:
                    if e_higher:
                        uphill_ranged += 1
                    e_sk = self._best_primary_attack_skill(e)
                    if e_sk is not None:
                        h0_i = b.calc_hitchance(e, actor, e_sk)
                        h1_i = max(5, h0_i - sw_gain)
                        ehp, earm = b.expected_damage_against(e, actor, e_sk)
                        hp_eq = ehp + earm * 0.25
                        inc_hp_saved += max(0.0, ((h0_i - h1_i) / 100.0) * hp_eq * (0.35 if (hills_sw and e_higher) else 0.25))
                continue

            if d <= max(1, e.ideal_range) + (1 if not e.is_turn_done else 0):
                threat_cnt += 1
                if e_higher and d <= max(1, e.ideal_range):
                    uphill_melee += 1
                e_sk = self._best_primary_attack_skill(e)
                if e_sk is not None:
                    if free_leftover or (hills_sw and e_higher):
                        h0_i = b.calc_hitchance(e, actor, e_sk)
                        h1_i = max(5, h0_i - sw_gain)
                        h0, h1 = h0_i / 100.0, h1_i / 100.0
                    else:
                        h0 = max(5, min(95, e.effective_msk() - cur_mdef)) / 100.0
                        h1 = max(5, min(95, e.effective_msk() - (cur_mdef + sw_gain))) / 100.0
                    ehp, earm = b.expected_damage_against(e, actor, e_sk)
                    ud_heavy_sw = self.p.get("g72_undead_heavy_sw", 0.0)
                    ud_arm_bar = 380 if ud_heavy_sw >= 2.5 else 240
                    ud_hp_bar = 0.95 if ud_heavy_sw >= 2.5 else 0.90
                    is_full_heavy_ud = (
                        ud_heavy_sw >= 0.5
                        and "undead" in actor.flags
                        and actor.hp_pct >= ud_hp_bar
                        and (actor.body_armor + actor.head_armor) >= ud_arm_bar
                        and (ud_heavy_sw < 2.5 or my_zoc == 1)
                    )
                    arm_w = 0.06 if is_full_heavy_ud else (0.18 if (actor.body_armor + actor.head_armor) > 140 else 0.32)
                    hp_eq = ehp + earm * arm_w
                    if (
                        self.p.get("g64_anti_adrenaline_sync", 0.0) >= 0.5
                        and actor.cls != "barbarian_thrall"
                        and ("effects.adrenaline" in e.effects or e.cls in ("barbarian_champion", "unhold_frost_armored", "unhold_armored"))
                    ):
                        hp_eq *= 1.15
                    # Discount by target-sharing among friendly targets within enemy's attack reach (`autopilot.nut:9675`)
                    adj_allies_in_e_reach = sum(
                        1 for a in b.actors
                        if a.alive and a.side == actor.side and b.tile_dist(e.tile, a.tile) <= max(1, e.ideal_range)
                    )
                    tgt_share = 1.0 / max(1, adj_allies_in_e_reach)
                    n_swings = (1.65 if d <= max(1, e.ideal_range) else 0.85) * tgt_share
                    inc_hp_saved += max(0.0, (h0 - h1) * hp_eq * n_swings)

        if threat_cnt == 0 and inc_hp_saved < 4.0:
            return False

        # Estimate outgoing attack EV sacrificed by spending 4 AP on Shieldwall
        pri_sk = self._best_primary_attack_skill(actor)
        out_hp_ev = 0.0
        can_still_attack = False
        if pri_sk is not None and my_zoc > 0:
            atk_ap, _ = b.effective_skill_cost(actor, pri_sk)
            can_still_attack = actor.ap >= atk_ap
            if can_still_attack:
                for e in b.actors:
                    if e.alive and e.side != actor.side and b.tile_dist(actor.tile, e.tile) <= pri_sk.max_r:
                        th = b.calc_hitchance(actor, e, pri_sk) / 100.0
                        ehp, earm = b.expected_damage_against(actor, e, pri_sk)
                        out_hp_ev = max(out_hp_ev, th * (ehp + earm * 0.25))

        # Strict zero-attack-sacrifice uphill leftover-AP Shieldwall (`!can_still_attack` + `uphill_melee >= 1`, ample stamina >= 26!)
        if hills_sw and not can_still_attack and uphill_melee >= 1 and (not actor.uses_fatigue() or actor.fat + sw.fat + 26 <= actor.fat_max):
            if inc_hp_saved * 1.25 >= (4.0 if not actor.uses_fatigue() else 6.5):
                return True

        # Free leftover-AP Shieldwall (`!can_still_attack`, zero attack sacrifice!) when explicitly enabled
        if free_leftover and not can_still_attack and threat_cnt >= 1 and (not actor.uses_fatigue() or actor.fat + sw.fat + 22 <= actor.fat_max):
            if inc_hp_saved >= (3.5 if not actor.uses_fatigue() else 6.5):
                return True

        # Gen 52 heavy-bruiser guard when sacrificing an attack (`can_still_attack` or `sw_free_leftover_ap == 0`)
        if actor.hp_max >= 150 and inc_hp_saved < 18.0:
            return False

        # Squirrel `bgp_autopilot_frontline.nut:847-858` exact engaged Shieldwall EV bar when able to combo or facing >= 2 focused threats
        avail_fat_sw_e = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        can_combo_sw_e = (
            pri_sk is not None
            and my_zoc > 0
            and actor.ap >= pri_sk.ap + sw.ap
            and avail_fat_sw_e >= pri_sk.fat + sw.fat
        )
        if self.p.get("morale_regime_v2", 0.0) >= 0.5:
            reg_sw, _, _, ally_frag_sw = self._assess_morale_regime(b)
            if reg_sw == "CRUSHING" and actor.hp_pct >= 0.50 and my_zoc <= 2:
                return False
            if my_zoc >= 2 and actor.hp_max < 150 and can_combo_sw_e and threat_cnt >= 2 and inc_hp_saved >= 10.0:
                return True
            if reg_sw == "PRESSURE" and "undead" not in actor.flags and (ally_frag_sw >= 0.28 or (b.oath == 0 and actor.hp_pct < 0.75)):
                return (inc_hp_saved * (1.0 + max(0.0, (0.65 - actor.hp_pct) * 2.2))) >= max(6.5, out_hp_ev * self.p["sw_ev_threshold"] * 0.88)

        if my_zoc >= 2 and actor.hp_max < 150 and can_combo_sw_e and threat_cnt >= 2 and inc_hp_saved >= 10.0:
            return True
        surv_mult = 1.0 + max(0.0, (0.65 - actor.hp_pct) * 2.2)
        sw_thresh_mult = self.p["sw_ev_threshold"]
        if (
            1.5 <= self.p.get("g72_undead_heavy_sw", 0.0) < 2.5
            and my_zoc == 1
            and "undead" in actor.flags
            and actor.hp_pct >= 0.90
            and (actor.body_armor + actor.head_armor) >= 240
        ):
            sw_thresh_mult *= 1.15
        espw_ev_m = self.p.get("g72_early_spear_sw", 0.0)
        if (
            0.5 <= espw_ev_m < 2.5
            and "undead" not in actor.flags
            and actor.body_armor_max <= 140
            and (actor.base_mdef <= 18 or actor.hp_pct < 0.72)
        ):
            surv_mult *= 1.25
            sw_thresh_mult *= 0.85
        elif (
            espw_ev_m >= 4.5
            and "undead" not in actor.flags
            and actor.body_armor_max <= (60 if espw_ev_m >= 5.5 else 85)
            and (actor.base_mdef <= 18 or actor.hp_pct < 0.72)
        ):
            # Mode 5.0 (<=85) / Mode 6.0 (<=60 cloth/light-leather early recruits): zero overlap with NomadOutlaw (65+) or Footman (130+)!
            surv_mult *= 1.25
            if my_zoc >= 1:
                sw_thresh_mult *= 0.85
        return (inc_hp_saved * surv_mult) >= max(7.5, out_hp_ev * sw_thresh_mult)

    # ------------------------------------------------------------------
    # Main Turn Step (`CrownJewelsAutopilotPolicy.step_turn`)
    # ------------------------------------------------------------------
    def step_turn(self, b: HeadlessBattle, actor: ActorState):
        if not actor.alive or actor.ap < 2:
            return "END"
        with b.public_decision_mask():
            return self._step_turn_public(b, actor)

    def _find_best_covered_escape_tile(self, b: HeadlessBattle, al_c: ActorState) -> Tuple[int, int, int]:
        """Shared Reforged `rf_cover_ally -> rf_move_under_cover` escape tile validator (1:1 decision & execution)."""
        if (
            not al_c.alive
            or al_c.is_stunned
            or al_c.is_rooted
            or al_c.morale == MORALE_FLEEING
            or al_c.ap < 2
        ):
            return -1, 0, 0
        avail_fe = (al_c.fat_max - al_c.fat) if al_c.uses_fatigue() else 999
        best_esc = -1
        best_esc_sc = -999.0
        best_ap_e = 0
        best_fat_e = 0
        for d_e in range(6):
            nb_e = int(b.neighbors[al_c.tile, d_e])
            if nb_e < 0 or b.occ_actor[nb_e] >= 0 or b.static_blocked[nb_e] == 1 or b.bad_terrain[nb_e] or b.hazard_turns[nb_e] > 0:
                continue
            if abs(int(b.levels[nb_e]) - int(b.levels[al_c.tile])) > al_c.max_trav_lvl:
                continue
            if b.zoc_count_at(nb_e, al_c.side) > 0:
                continue
            ap_e = int(al_c.move_ap_costs()[b.tile_types[nb_e]]) + max(0, int(b.levels[nb_e]) - int(b.levels[al_c.tile])) * al_c.lvl_ap
            fat_e = int(al_c.fat_costs[b.tile_types[nb_e]]) + max(0, int(b.levels[nb_e]) - int(b.levels[al_c.tile])) * al_c.lvl_fat
            if ap_e <= al_c.ap and fat_e <= avail_fe:
                min_foe_d = min(
                    (b.tile_dist(nb_e, fe.tile) for fe in b.actors if fe.alive and fe.side != al_c.side and fe.morale != MORALE_FLEEING),
                    default=6,
                )
                sc_e = min_foe_d * 10.0 + int(b.levels[nb_e]) * 4.0 - ap_e
                if sc_e > best_esc_sc:
                    best_esc_sc = sc_e
                    best_esc = nb_e
                    best_ap_e = ap_e
                    best_fat_e = fat_e
        return best_esc, best_ap_e, best_fat_e

    def _gen82_opening_action(self, b: HeadlessBattle, actor: ActorState):
        if (
            actor.is_non_combatant
            or actor.is_stunned
            or actor.is_rooted
            or actor.morale == MORALE_FLEEING
            or actor.covered_by_ally_uid >= 0
            or "effects.rf_covered_by_ally" in actor.effects
        ):
            return None
        adjacent = [e for e in b.actors if e.alive and e.side != actor.side
                    and b.tile_dist(actor.tile, e.tile) == 1 and b.is_visible_to_player(e)]
        weapon = actor.main
        attack = self._best_primary_attack_skill(actor)
        if attack is None or weapon is None:
            return None

        if actor.has_shield and "undead" not in actor.flags:
            my_z_kb = b.zoc_count_at(actor.tile, actor.side)
            avail_f_kb = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
            control = actor.skills.get("actives.rf_shield_bash") or actor.skills.get("actives.knock_back")
            if my_z_kb == 1 and control is not None and self._can_afford(b, actor, control)[0] and avail_f_kb >= control.fat + 22:
                is_kb = control.id == "actives.knock_back"
                for e in adjacent:
                    if e.is_turn_done or e.is_stunned or e.morale == MORALE_FLEEING:
                        continue
                    if e.main is None or not e.main.is_2h or e.main.is_ranged:
                        continue
                    if not is_kb and (e.imm_daze or e.daze_turns > 0):
                        continue
                    if is_kb:
                        if e.imm_kb or e.is_rooted or "effects.indomitable" in e.effects:
                            continue
                        ally_melee_ready = any(
                            al.alive and al.uid != actor.uid and al.side == actor.side and not al.is_turn_done
                            and not al.is_stunned and not al.is_armed_ranged and "isChief" not in al.flags
                            and b.tile_dist(al.tile, e.tile) <= al.ideal_range
                            for al in b.actors
                        )
                        if ally_melee_ready:
                            continue
                        has_valid_push = False
                        for d_p in range(6):
                            if int(b.neighbors[actor.tile, d_p]) == e.tile:
                                pt = int(b.neighbors[e.tile, d_p])
                                if pt >= 0 and b.occ_actor[pt] < 0 and b.static_blocked[pt] == 0 and int(b.levels[pt]) - int(b.levels[e.tile]) <= 1:
                                    step_back_ap = int(e.move_ap_costs()[b.tile_types[pt]]) + max(0, int(b.levels[actor.tile]) - int(b.levels[pt])) * e.lvl_ap
                                    if int(b.levels[e.tile]) > int(b.levels[pt]) or step_back_ap >= 3 or e.ideal_range == 1:
                                        has_valid_push = True
                                break
                        if not has_valid_push:
                            continue
                    hit = b.calc_hitchance(actor, e, attack) / 100.0
                    if b.expected_damage_against(actor, e, attack)[0] * hit >= 11.0:
                        continue
                    if b.calc_hitchance(actor, e, control) >= 50:
                        self._consume_skill_cost_and_ammo(b, actor, control)
                        b.execute_attack_hit(actor, e, control, allow_diversion=False)
                        return True

        return None

    def _try_pale_ghost_action(self, b: HeadlessBattle, actor: ActorState) -> bool:
        enemies = [e for e in b.actors if e.alive and e.side != actor.side and b.is_visible_to_player(e)]
        fearable = [e for e in enemies if e.morale != MORALE_IGNORE and e.morale > MORALE_FLEEING and "undead" not in e.flags]
        group_wail = actor.skills.get("actives.pale_banshee_wail")
        if group_wail is not None and sum(b.tile_dist(actor.tile, e.tile) <= 4 for e in fearable) >= 3:
            if b.execute_ghost_skill(actor, group_wail, None):
                return True
        options = []
        for e in enemies:
            distance = b.tile_dist(actor.tile, e.tile)
            nether = actor.skills.get("actives.pale_nether_step")
            wail = actor.skills.get("actives.pale_horrific_wail")
            touch = actor.skills.get("actives.pale_ghost_touch")
            if nether is not None and (distance == 2 or actor.pale.ward == 0 or e.hp <= 25):
                options.append((105 + 25 * int(e.hp <= 25) + 10 * int(e.main is not None and e.main.is_ranged), nether, e))
            if wail is not None and any(t.uid == e.uid for t in fearable) and (e.mdef >= 15 or e.ap_max > 8 or (e.main is not None and e.main.is_2h)):
                options.append((90 + max(0, min(30, e.mdef)), wail, e))
            if touch is not None:
                options.append((80 + 20 * int(e.hp <= 25), touch, e))
        options.sort(key=lambda option: option[0], reverse=True)
        for _, skill, enemy in options:
            if b.execute_ghost_skill(actor, skill, enemy):
                return True
        return False

    def _step_turn_public(self, b: HeadlessBattle, actor: ActorState):
        if not actor.alive or actor.ap < 2:
            return "END"

        if self.use_gen82 and actor.faction == 1 and "undead" not in actor.flags and "isChief" not in actor.flags:
            tactic = self._gen82_opening_action(b, actor)
            if tactic is not None:
                return tactic
        if not self.strict_frozen and actor.pale.ghost and self._try_pale_ghost_action(b, actor):
            return True
        is_beast_pet = actor.side == 0 and "undead" not in actor.flags and not actor.is_lich and (
            actor.faction == 2 or any(w in actor.cls for w in ("warhound", "direwolf", "dreadwolf"))
        )
        if is_beast_pet:
            return super().step_turn(b, actor)
        if actor.side == 0 and actor.faction == 2 and (actor.is_lich or "undead" in actor.flags) and self.p.get("pale_formation_parity", 1.0) >= 0.5:
            return self.step_pale_animal_or_lich(b, actor)

        use_g63_hold = self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5
        use_g70_p1 = self.p.get("g70_r1_shield_bait_screen", 0.0) >= 0.5
        if use_g70_p1 and b.round == 1:
            # Align with Squirrel `0a -> 0b` order: R1 Ranged Bait runs BEFORE OpeningTerrain (unless FALLBACK_REAR)!
            if actor.ranged_bait_stepped_round == 1 and not actor.wait_spent:
                return "WAIT"
            if self._get_opening_terrain_plan(b).get("mode", "NONE") != "FALLBACK_REAR":
                w_dec_p1 = self._should_r1_phase1_wait(b, actor)
                if w_dec_p1 == "BAIT_STEP_THEN_WAIT":
                    if self._try_r1_ranged_bait_step(b, actor):
                        return True
                    return "WAIT"
                # Also allow slow shields (when `before_enemies == 0` in R1 Phase 1 under heavy enemy ranged!)
                # to do a controlled 1-tile screen step + Shieldwall instead of sprinting naked 9->0 AP!
                if (
                    self.p.get("g70_r1_shield_bait_screen", 0.0) >= 1.5
                    and actor.has_shield
                    and not actor.wait_spent
                    and actor.tiles_moved_this_turn == 0
                    and actor.ranged_bait_stepped_round != 1
                    and actor.ap >= 6
                    and b.zoc_count_at(actor.tile, actor.side) == 0
                ):
                    fl_sl = self._assess_frontline_state(b)
                    if fl_sl["engaged_bros"] == 0 and fl_sl["e_proj"] >= 4.0 and fl_sl["e_proj"] >= fl_sl["p_proj"] and fl_sl["miasma_priests"] == 0:
                        if self._try_r1_ranged_bait_step(b, actor):
                            # If nobody left to wait for, stay in turn so Step 10 raises Shieldwall!
                            _, _, tb_sl = self._inspect_pre_slot_turn_queue(b, actor)
                            if tb_sl == 0:
                                actor.wait_spent = True
                            return True
        if use_g63_hold and b.round <= 2 and actor.ranged_bait_stepped_round != b.round:
            op_res = self._try_opening_terrain_step(b, actor)
            if op_res:
                return op_res
        if self.p.get("g70_flat_retreat_kite", 0.0) >= 0.5 and (b.round == 1 or (b.round == 2 and self.p.get("g72_adaptive_r2_kite", 0.0) >= 0.5)):
            fr_res = self._try_flat_retreat_kite_step(b, actor)
            if fr_res:
                return fr_res

        # 0. Locked Doctrine 1 & Predictive Turn-Order Wait (`WAIT`, `BAIT_STEP_THEN_WAIT`, or `HOLD_END` for `perk.rf_decisive`)
        if actor.ranged_bait_stepped_round == b.round and not actor.wait_spent:
            return "WAIT"
        w_dec = self._should_r1_phase1_wait(b, actor)
        if w_dec == "BAIT_STEP_THEN_WAIT":
            if self._try_r1_ranged_bait_step(b, actor):
                return True
            return "WAIT"
        if w_dec == "WAIT":
            return "WAIT"
        elif w_dec == "HOLD_END":
            # `perk.rf_decisive`: still cast Sergeant buffs (`Hold Steady` / `Command`) if available before ending turn!
            if self._try_sergeant_skills(b, actor):
                return True
            return "HOLD_END"

        if use_g63_hold and b.round <= 2 and self._try_post_wait_terrain_anchor(b, actor):
            return True

        # 1. BreakFree (Gen 73 `g73_smart_break_free`: defer when safe caster/ranged can cast/shoot first,
        #    or when engaged low-AP/low-MDef/lethal melee should strike/Shieldwall instead of paralyzing itself!)
        if actor.is_rooted and actor.ap >= 4 and (not actor.uses_fatigue() or actor.fat + 15 <= actor.fat_max):
            if not self._should_defer_break_free(b, actor, b.zoc_count_at(actor.tile, actor.side)):
                return super().step_turn(b, actor)

        # 2. Pale Sovereign Chief Mentor / Necromancer / Pet Unleash (Doctrines 2, 3, 4)
        necro_acted = self._step_pale_mentor_or_necro(b, actor)
        if necro_acted:
            return True

        # 2b. Gen 65 (`g65_fow_particles`): Cohesive shield-first fog contact when 0 enemies are visible
        if self.p.get("g65_fow_particles", 0.0) >= 0.5 and not b.get_public_hostile_info()["vis_enemies"]:
            fv_res = self._try_fog_contact_vanguard(b, actor)
            if fv_res is not None:
                return fv_res

        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        zero_ff = self.p["zero_ff_aoe"] >= 0.5
        ttr_fix = self.p["fix_through_the_ranks"] >= 0.5
        bag_fix = self.p["fix_bag_hybrid_parity"] >= 0.5

        # 3. Bag & Hybrid Weapon Parity (`fix_bag_hybrid_parity`, including Reforged 2..3-tile Javelin sweet-spot & Musical Drummer endgame swap!)
        aim_prec = self.p.get("xbow_aim_precision", 0.0) >= 0.5
        holding_drum_p = actor.main is not None and "Musical" in actor.main.wep_types
        if holding_drum_p:
            combat_allies_p = sum(
                1 for u in b.actors
                if u.alive and not u.is_non_combatant and u.side == actor.side and u.uid != actor.uid and u.morale != MORALE_FLEEING
                and not ("Musical" in (u.main.wep_types if u.main is not None else ()))
            )
            if my_zoc > 0 or combat_allies_p <= 2:
                melee_idx = self._find_bag_melee_idx(actor)
                if melee_idx >= 0 and b.swap_bag_weapon(actor, melee_idx):
                    return True
        elif actor.is_armed_ranged and (my_zoc > 0 or not b.has_usable_ammo(actor)):
            if my_zoc > 0 and self._try_disengage(b, actor):
                return True
            if my_zoc == 0 and actor.main is not None and actor.main.is_throw:
                # Out of throwing ammo while safe: swap back to Crossbow/Bow in bag first!
                for idx, bi in enumerate(actor.bag):
                    if bi.is_ranged and not bi.is_throw and b.has_usable_ammo(actor, bi):
                        if b.swap_bag_weapon(actor, idx):
                            return True
            melee_idx = self._find_bag_melee_idx(actor)
            if melee_idx >= 0 and b.swap_bag_weapon(actor, melee_idx):
                return True
        elif bag_fix and actor.is_armed_ranged and my_zoc == 0 and ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks):
            # Reforged Hybrid Ranged <-> Throwing: swap Crossbow to Javelin within 2..3 Mastery range (never inflated 4..7 range)!
            r12_hybrid = self.p.get("g77_r12_xbow_jav_swap_hq_raise", 0.0) >= 0.5
            throw_max_sweet = 3
            close_throw_foes = [
                e for e in b.actors
                if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                and "skeleton" not in e.flags
                and 2 <= b.tile_dist(actor.tile, e.tile) <= throw_max_sweet
                and has_line_of_sight(actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
            ]
            close_throw_tgt = len(close_throw_foes) > 0
            if (self.use_gen82 and actor.main is not None and actor.main.is_throw
                    and "Axe" not in actor.main.wep_types and not actor.quick_hands_spent
                    and not close_throw_tgt and actor.ap >= 5
                    and any(e.alive and e.side != actor.side and "skeleton" in e.flags
                            and 2 <= b.tile_dist(actor.tile, e.tile) <= throw_max_sweet
                            and b.is_visible_to_player(e) for e in b.actors)):
                for idx, item in enumerate(actor.bag):
                    if item.is_throw and "Axe" in item.wep_types and item.ammo > 0 and b.swap_bag_weapon(actor, idx):
                        return True
            if actor.main is not None and not actor.main.is_throw:
                # Holding Crossbow/Bow: once Crossbow is unloaded (after 3-AP shot!), OR with Gen 77 #12 when a high-dodge/elite
                # target is inside 2-3 hexes and we have >=8 AP for a double Javelin burst, 0-AP swap to Javelin!
                r12_loaded_burst = (
                    r12_hybrid
                    and actor.ap >= 8
                    and (actor.fat_max - actor.fat) >= 24
                    and any(
                        e.cls in ("desert_devil", "executioner", "serpent", "assassin", "nomad_leader")
                        or "racial.champion" in e.effects
                        or e.effective_mdef() >= 25
                        or e.hp_pct <= 0.65
                        for e in close_throw_foes
                    )
                )
                if close_throw_tgt and actor.ap >= 4 and (actor.fat_max - actor.fat) >= 12 and ((actor.main.is_xbow and not actor.main.is_loaded) or r12_loaded_burst):
                    for idx, bi in enumerate(actor.bag):
                        if bi.is_throw and bi.ammo > 0:
                            if b.swap_bag_weapon(actor, idx):
                                return True
            elif (actor.main is not None and actor.main.is_throw and not close_throw_tgt
                  and not (self.use_gen82 and "Axe" in actor.main.wep_types and any(
                      e.alive and e.side != actor.side and "skeleton" in e.flags
                      and 2 <= b.tile_dist(actor.tile, e.tile) <= throw_max_sweet
                      and b.is_visible_to_player(e) for e in b.actors
                  ))):
                # Holding Javelins with NO target in 2..3-tile sweet spot: 0-AP swap back to Crossbow/Bow for >=4-tile sniping!
                for idx, bi in enumerate(actor.bag):
                    if bi.is_ranged and not bi.is_throw and b.has_usable_ammo(actor, bi):
                        if b.swap_bag_weapon(actor, idx):
                            return True
        elif bag_fix and not actor.is_armed_ranged and my_zoc == 0:
            has_qh = ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks)
            if has_qh:
                min_ed = min((b.tile_dist(actor.tile, e.tile) for e in b.actors if e.alive and e.side != actor.side), default=99)
                if min_ed > actor.ideal_range + 2:
                    for idx, bi in enumerate(actor.bag):
                        if bi.is_ranged and b.has_usable_ammo(actor, bi) and any(
                            e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                            and bi.r_min <= b.tile_dist(actor.tile, e.tile) <= bi.r_max + max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile]))
                            for e in b.actors
                        ):
                            if b.swap_bag_weapon(actor, idx):
                                return True
                elif min_ed == 2:
                    for idx, bi in enumerate(actor.bag):
                        if bi.is_melee and bi.r_max >= 2 and (actor.off is None or not bi.is_2h):
                            if actor.ap >= (5 if "perk.mastery.polearm" in actor.perks else 6):
                                if b.swap_bag_weapon(actor, idx):
                                    return True

        # 3b. Recover (`actives.recover`) when nearly stamina-locked before moving/acting and out of melee ZoC (`ai_recover`)
        if my_zoc == 0 and actor.ap >= actor.ap_max and actor.tiles_moved_this_turn == 0 and not actor.used_skill_this_turn and "actives.recover" in actor.skills and actor.uses_fatigue():
            if actor.fat >= max(45, actor.fat_max - 24):
                allow_rec = True
                if self.p.get("g72_recover_gate", 0.0) >= 0.5:
                    fl_rc = self._assess_frontline_state(b)
                    if fl_rc["reg"] == "CRUSHING" or len(fl_rc["active_e"]) <= 3:
                        allow_rec = False
                    elif actor.hp_pct < 0.45 and any(
                        not e.is_armed_ranged and not e.is_stunned and b.zoc_count_at(e.tile, e.side) == 0 and b.tile_dist(actor.tile, e.tile) <= 2
                        for e in fl_rc["active_e"]
                    ):
                        allow_rec = False
                    else:
                        pri_rc = self._best_primary_attack_skill(actor)
                        if pri_rc is not None:
                            ok_rc, _, _ = self._can_afford(b, actor, pri_rc)
                            if ok_rc:
                                if actor.fat < max(52, actor.fat_max - 18):
                                    allow_rec = False
                                elif any(
                                    pri_rc.min_r <= b.tile_dist(actor.tile, e.tile) <= pri_rc.max_r
                                    and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= pri_rc.max_lvl
                                    and b.expected_damage_against(actor, e, pri_rc)[0] >= e.hp * 0.85
                                    for e in fl_rc["active_e"]
                                ):
                                    allow_rec = False
                if allow_rec and b.execute_recover(actor):
                    return True

        # 3c. Archer `backline_kite` (`bgp_autopilot_frontline.nut:349`): when `my_zoc == 0` and an active live melee threat is at `dist == 2`,
        # step 1 safe tile back to `dist >= 3` BEFORE shooting (leaving 6-7 AP to still shoot this turn!)
        if (
            self.p.get("pale_formation_parity", 1.0) >= 0.5
            and actor.is_armed_ranged
            and actor.main is not None
            and not actor.main.is_throw
            and my_zoc == 0
            and not actor.is_rooted
            and actor.tiles_moved_this_turn == 0
            and actor.ap >= 6
        ):
            close_m2 = [
                e for e in b.actors
                if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                and not e.is_armed_ranged and not e.is_stunned
                and (e.ideal_range >= 2 or (not e.is_rooted and (b.zoc_count_at(e.tile, e.side) == 0 or "actives.footwork" in e.skills)))
                and b.tile_dist(actor.tile, e.tile) <= 2
            ]
            if close_m2:
                avail_fk = max(0, actor.fat_max - actor.fat)
                best_kt = -1
                best_ksc = -999.0
                for d_k in range(6):
                    nb_k = b.neighbors[actor.tile, d_k]
                    if nb_k < 0 or b.occ_actor[nb_k] >= 0 or b.static_blocked[nb_k] == 1 or b.bad_terrain[nb_k]:
                        continue
                    if abs(int(b.levels[nb_k]) - int(b.levels[actor.tile])) > actor.max_trav_lvl or b.zoc_count_at(nb_k, 0) > 0:
                        continue
                    ap_k = int(actor.move_ap_costs()[b.tile_types[nb_k]]) + max(0, int(b.levels[nb_k]) - int(b.levels[actor.tile])) * actor.lvl_ap
                    fat_k = int(actor.fat_costs[b.tile_types[nb_k]]) + max(0, int(b.levels[nb_k]) - int(b.levels[actor.tile])) * actor.lvl_fat
                    if ap_k > 3 or actor.ap - ap_k < 4 or fat_k > avail_fk:
                        continue
                    min_d_after = min(b.tile_dist(nb_k, ce.tile) for ce in close_m2)
                    if min_d_after <= 2:
                        continue
                    sc_k = min_d_after * 10.0 + int(b.levels[nb_k]) * 4.0 - ap_k
                    if sc_k > best_ksc:
                        best_ksc = sc_k
                        best_kt = nb_k
                if best_kt >= 0:
                    ap_k = int(actor.move_ap_costs()[b.tile_types[best_kt]]) + max(0, int(b.levels[best_kt]) - int(b.levels[actor.tile])) * actor.lvl_ap
                    fat_k = int(actor.fat_costs[b.tile_types[best_kt]]) + max(0, int(b.levels[best_kt]) - int(b.levels[actor.tile])) * actor.lvl_fat
                    b.move_actor_along_path(actor, best_kt, ap_k, fat_k, 1)
                    return True

        # 4. Reload Crossbow / Handgonne when safe
        if actor.main is not None and (actor.main.is_xbow or actor.main.is_firearm) and not actor.main.is_loaded:
            rl_sk = actor.skills.get("actives.reload_handgonne") if actor.main.is_firearm else actor.skills.get("actives.reload_bolt")
            rl_ap = rl_sk.ap if rl_sk is not None else (6 if actor.main.is_firearm else 4)
            rl_fat = rl_sk.fat if rl_sk is not None else (20 if actor.main.is_firearm else 15)
            rl_id = rl_sk.id if rl_sk is not None else ("actives.reload_handgonne" if actor.main.is_firearm else "actives.reload_bolt")
            if my_zoc == 0 and b.has_usable_ammo(actor) and actor.ap >= rl_ap and actor.fat + rl_fat <= actor.fat_max:
                actor.ap -= rl_ap
                actor.fat = min(actor.fat_max, actor.fat + rl_fat)
                if actor.ammo is not None and actor.ammo.ammo > 0:
                    actor.ammo.ammo -= 1
                    actor.main.is_loaded = True
                else:
                    for bi in actor.bag:
                        if bi.ammo_max > 0 and not bi.is_ranged and bi.ammo > 0:
                            bi.ammo -= 1
                            actor.main.is_loaded = True
                            break
                if actor.main.is_loaded:
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", rl_id, actor.tile)
                    return True

        # 5. Sergeant Rally / Hold Steady & Faction Specials (e.g. Mirror Barbarian Drummer / Unhold / Assassin)
        if self._try_sergeant_skills(b, actor):
            return True
        if self._try_mirror_race_specials(b, actor, my_zoc):
            return True

        # 6. Rotation rescue (including Lich King / Shield Bros rescuing wounded bros or Chief!)
        if self._try_rotation_rescue(b, actor, my_zoc):
            return True

        # 6a. Gen 77 (#11 `g77_r11_cover_ally_shield_ctrl`): Reforged 2-unit rescue combo `rf_cover_ally -> rf_move_under_cover`
        # + Shieldbearer turn-start proactive `Recover` (>=72% fat) & high-dodge `Riposte`!
        use_g83_cov = not self.strict_frozen and self.p.get("g83_squad_cover", 0.0) >= 0.5
        use_g83_eg = not self.strict_frozen and self.p.get("g83_endgame_chase", 0.0) >= 0.5
        living_cover_v2 = (self.use_gen82 or use_g83_cov) and "undead" not in actor.flags and not actor.is_pet and actor.faction == 1
        r11_ctrl = self.p.get("g77_r11_cover_ally_shield_ctrl", 0.0) >= 0.5
        if living_cover_v2 or r11_ctrl:
            # Part A: If this endangered ally is currently covered by a shieldbearer, immediately step out of ZoC with ZERO AoO!
            if (actor.covered_by_ally_uid >= 0 or "effects.rf_covered_by_ally" in actor.effects) and my_zoc > 0 and not actor.is_rooted and actor.ap >= 2:
                best_esc, ap_e, fat_e = self._find_best_covered_escape_tile(b, actor)
                if best_esc >= 0:
                    b.occ_actor[actor.tile] = -1
                    actor.tile = best_esc
                    b.occ_actor[best_esc] = actor.uid
                    b.mark_pos_dirty()
                    actor.ap = max(0, actor.ap - ap_e)
                    actor.fat = min(actor.fat_max, actor.fat + fat_e)
                    actor.tiles_moved_this_turn += 1
                    actor.covered_by_ally_uid = -1
                    actor.effects.discard("effects.rf_covered_by_ally")
                    b.stats["p_cov_escaped"] = b.stats.get("p_cov_escaped", 0) + 1
                    return True
            # Part B: Shieldbearer casts `actives.rf_cover_ally` on adjacent endangered ranged/Chief/wounded ally in ZoC!
            cov_sk = actor.skills.get("actives.rf_cover_ally")
            if cov_sk is not None and actor.has_shield:
                ok_cov, _, cov_fat_c = self._can_afford(b, actor, cov_sk)
                fat_buf_ok = (not living_cover_v2) or (not actor.uses_fatigue()) or ((actor.fat_max - actor.fat) >= cov_fat_c + 15)
                if ok_cov and fat_buf_ok:
                    pri_cov_atk = self._best_primary_attack_skill(actor)
                    stun_cov_sk = actor.skills.get("actives.knock_out") or actor.skills.get("actives.strike_down")
                    best_cov_ally = None
                    best_cov_sc = 0.0
                    for d_c in range(6):
                        nb_c = int(b.neighbors[actor.tile, d_c])
                        if nb_c < 0 or b.occ_actor[nb_c] < 0 or abs(int(b.levels[nb_c]) - int(b.levels[actor.tile])) > 1:
                            continue
                        al_c = b.actors[b.occ_actor[nb_c]]
                        if not al_c.alive or al_c.side != actor.side or al_c.is_summon or al_c.covered_by_ally_uid >= 0 or "effects.rf_covered_by_ally" in al_c.effects:
                            continue
                        al_z = b.zoc_count_at(nb_c, al_c.side)
                        if al_z <= 0:
                            continue
                        is_vip_c = r11_ctrl and not al_c.is_turn_done and (
                            "isChief" in al_c.flags or al_c.is_armed_ranged or (al_c.hp_pct <= 0.50 and not al_c.has_shield)
                        )
                        if living_cover_v2 and not is_vip_c and actor.hp_pct >= 0.55 and not al_c.is_turn_done:
                            esc_t_chk, _, _ = self._find_best_covered_escape_tile(b, al_c)
                            if esc_t_chk >= 0:
                                fw_al = al_c.skills.get("actives.footwork")
                                can_self_fw = fw_al is not None and self._can_afford(b, al_c, fw_al)[0]
                                if not can_self_fw:
                                    torn_armor = al_c.body_armor < 0.35 * max(1, al_c.body_armor_max)
                                    qual_ally = (
                                        "isChief" in al_c.flags
                                        or al_c.is_armed_ranged
                                        or (not al_c.has_shield and (al_c.hp_pct <= 0.40 or (al_c.hp_pct <= 0.55 and torn_armor)))
                                        or (al_c.has_shield and al_c.hp_pct <= 0.28 and al_z >= 2)
                                        or (
                                            use_g83_cov
                                            and not al_c.has_shield
                                            and (
                                                al_c.ideal_range >= 2
                                                or al_c.hp_pct <= 0.55
                                                or (al_z >= 2 and al_c.hp_pct <= 0.72)
                                            )
                                        )
                                    )
                                    if qual_ally:
                                        zoc_foes = [
                                            fe for fe in b.actors
                                            if fe.alive and fe.side != al_c.side and fe.morale != MORALE_FLEEING
                                            and not fe.is_stunned and b.tile_dist(al_c.tile, fe.tile) == 1
                                            and abs(int(b.levels[al_c.tile]) - int(b.levels[fe.tile])) <= 1
                                        ]
                                        has_live_danger = len(zoc_foes) >= 2 or any(not fe.is_turn_done for fe in zoc_foes)
                                        if has_live_danger:
                                            opp_better = False
                                            for fe in zoc_foes:
                                                if b.tile_dist(actor.tile, fe.tile) == 1 and abs(int(b.levels[actor.tile]) - int(b.levels[fe.tile])) <= 1:
                                                    if pri_cov_atk is not None and self._can_afford(b, actor, pri_cov_atk)[0]:
                                                        if b.calc_hitchance(actor, fe, pri_cov_atk) >= 50 and b.expected_damage_against(actor, fe, pri_cov_atk)[0] * 1.10 >= fe.hp:
                                                            opp_better = True
                                                            break
                                                    if len(zoc_foes) == 1 and stun_cov_sk is not None and not fe.imm_stun and "effects.indomitable" not in fe.effects and self._can_afford(b, actor, stun_cov_sk)[0]:
                                                        if b.calc_hitchance(actor, fe, stun_cov_sk) >= 55:
                                                            opp_better = True
                                                            break
                                            if opp_better:
                                                b.stats["p_cov_opp_skip"] = b.stats.get("p_cov_opp_skip", 0) + 1
                                            else:
                                                is_vip_c = True
                        if is_vip_c:
                            sc_c = (150.0 if "isChief" in al_c.flags else (120.0 if al_c.is_armed_ranged else 90.0)) + al_z * 20.0 + (1.0 - al_c.hp_pct) * 40.0
                            if sc_c > best_cov_sc:
                                best_cov_sc = sc_c
                                best_cov_ally = al_c
                    if best_cov_ally is not None:
                        self._consume_skill_cost_and_ammo(b, actor, cov_sk)
                        best_cov_ally.covered_by_ally_uid = actor.uid
                        best_cov_ally.effects.add("effects.rf_covered_by_ally")
                        b.stats["p_cov_cast"] = b.stats.get("p_cov_cast", 0) + 1
                        return True
            # Part C: Shieldbearer proactive TurnStart Recover at >=72% fatigue when holding line safely
            if (
                r11_ctrl
                and actor.has_shield
                and not actor.is_summon
                and not actor.is_lich
                and b.can_use_recover(actor)
                and actor.fat >= int(actor.fat_max * 0.72)
                and actor.hp_pct >= 0.48
                and my_zoc <= 2
            ):
                if b.execute_recover(actor):
                    return "END"

        # 6b. Gen 76 (`g76_universal_recover`): Proactive Reforged-legal TurnStart / Wait->Recover for fatigued fighters!
        # Strictly respects Reforged Hard Constraint (`b.can_use_recover(actor)`: 0 moved, 0 skills used, AP >= min(9, ap_max)).
        u_rec_m = float(self.p.get("g76_universal_recover", 0.0))
        if (
            u_rec_m >= 0.5
            and "isChief" not in actor.flags
            and not actor.is_summon
            and not actor.is_pet
            and b.can_use_recover(actor)
            and actor.fat >= int(actor.fat_max * (0.65 if u_rec_m >= 1.5 else 0.74))
            and (my_zoc == 0 or actor.hp_pct >= 0.35)
        ):
            pri_r76 = self._best_primary_attack_skill(actor)
            can_kill_now76 = False
            if pri_r76 is not None and not actor.is_armed_ranged:
                ok_p76, _, _ = self._can_afford(b, actor, pri_r76)
                if ok_p76:
                    for e76 in b.actors:
                        if e76.alive and not e76.is_non_combatant and e76.side != actor.side and e76.morale != MORALE_FLEEING:
                            if pri_r76.min_r <= b.tile_dist(actor.tile, e76.tile) <= pri_r76.max_r:
                                if b.expected_damage_against(actor, e76, pri_r76)[0] * 1.15 >= e76.hp:
                                    can_kill_now76 = True
                                    break
            if not can_kill_now76:
                if b.execute_recover(actor):
                    return "END"

        # 7. Smart Nets (including 0-AP bag net unbagging!)
        if self._try_throw_net(b, actor, my_zoc, allow_bag_unbag=bag_fix):
            return True
        # 7a. P8 (`Quick Hands` net stow -> `Double Grip` `+25%` melee damage):
        if (
            self.use_gen82
            and my_zoc >= 1
            and actor.ap >= 4
            and actor.main is not None
            and actor.main.is_melee
            and not actor.main.is_2h
            and actor.off is not None
            and actor.off.is_tool
            and "throwing_net" in actor.off.id.lower()
        ):
            if b.stow_offhand_to_bag(actor):
                b.stats["p_qh_stow_net"] = b.stats.get("p_qh_stow_net", 0) + 1
                return True

        # 7b. Scourge Corpse Shot (`actives.pale_corpse_shot`) seeding into dense enemy clusters!
        if self._try_corpse_shot(b, actor, my_zoc):
            return True

        # 8. Armor-Aware Counterfactual Shieldwall EV (`bgp_autopilot_frontline.nut:669-743`: pre-attack at `my_zoc >= 2` or `!can_combo_sw`!)
        prefer_riposte = "actives.riposte" in actor.skills and actor.base_msk >= (55 if r11_ctrl else 60) and actor.hp_pct >= (0.48 if r11_ctrl else 0.55)
        if prefer_riposte and (my_zoc >= 3 or (my_zoc >= 2 and actor.hp_pct < (0.95 if r11_ctrl else 0.82))) and "effects.riposte" not in actor.effects:
            rip_sk = actor.skills["actives.riposte"]
            ok_rip, _, _ = self._can_afford(b, actor, rip_sk)
            pri_r_chk = self._best_primary_attack_skill(actor)
            can_kill_adj_r = pri_r_chk is not None and any(
                e.alive and e.side != actor.side and e.morale != MORALE_FLEEING and b.tile_dist(actor.tile, e.tile) == 1
                and b.expected_damage_against(actor, e, pri_r_chk)[0] >= e.hp * 0.85
                for e in b.actors
            )
            if ok_rip and not can_kill_adj_r:
                if b.trace_actions and b.round <= 4:
                    b.record_trace(actor, "skill", rip_sk.id, actor.tile)
                self._consume_skill_cost_and_ammo(b, actor, rip_sk)
                actor.effects.add("effects.riposte")
                return True
        is_g83_endgame_mop = False
        if use_g83_eg:
            pub_eg = b.get_public_hostile_info()
            if not pub_eg["has_undiscovered"]:
                act_e_eg = sum(1 for e in pub_eg["vis_enemies"] if e.morale != MORALE_FLEEING)
                act_p_eg = sum(
                    1 for al in b.actors
                    if al.alive and not al.is_non_combatant and al.side == actor.side and al.morale != MORALE_FLEEING
                )
                is_g83_endgame_mop = (
                    (act_e_eg <= 2 and act_p_eg >= act_e_eg + 1)
                    or (b.round >= 16 and act_e_eg <= 3 and act_p_eg >= act_e_eg)
                    or (b.round >= 20 and act_e_eg <= 4 and act_p_eg >= act_e_eg)
                )
        if actor.has_shield and my_zoc >= 1 and "actives.shieldwall" in actor.skills and "effects.shieldwall" not in actor.effects:
            sw = actor.skills["actives.shieldwall"]
            pri_sw_chk = self._best_primary_attack_skill(actor)
            avail_fat_sw = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
            can_combo_sw = (
                pri_sw_chk is not None
                and actor.ap >= pri_sw_chk.ap + sw.ap
                and avail_fat_sw >= pri_sw_chk.fat + sw.fat
            )
            suppress_eg_pre_sw = (
                is_g83_endgame_mop
                and not can_combo_sw
                and actor.hp_pct >= 0.48
                and (my_zoc <= 1 or (actor.body_armor + actor.head_armor) >= 140)
            )
            if (not suppress_eg_pre_sw) and (not can_combo_sw or my_zoc >= 2 or actor.hp_pct < 0.45) and self._should_use_shieldwall_ev(b, actor, my_zoc):
                if b.trace_actions and b.round <= 4:
                    b.record_trace(actor, "skill", sw.id, actor.tile)
                self._consume_skill_cost_and_ammo(b, actor, sw)
                actor.effects.add("effects.shieldwall")
                actor.sw_cast_round = b.round
                b.stats["p_sw"] += 1
                return True
        # Endgame Shieldwall-turtle cracking via Shield Bash / Knock Back (+25% hit, strips `effects.shieldwall`!) when Split Shield is unavailable
        if (
            is_g83_endgame_mop
            and my_zoc >= 1
            and actor.has_shield
            and "actives.split_shield" not in actor.skills
        ):
            pri_eg_chk = self._best_primary_attack_skill(actor)
            ctrl_eg = actor.skills.get("actives.knock_back") or actor.skills.get("actives.rf_shield_bash")
            if ctrl_eg is not None and self._can_afford(b, actor, ctrl_eg)[0]:
                is_kb_eg = ctrl_eg.id == "actives.knock_back"
                for e_sw in b.actors:
                    if (
                        not e_sw.alive or e_sw.side == actor.side or e_sw.morale == MORALE_FLEEING
                        or "effects.shieldwall" not in e_sw.effects
                        or b.tile_dist(actor.tile, e_sw.tile) != 1
                        or abs(int(b.levels[actor.tile]) - int(b.levels[e_sw.tile])) > 1
                    ):
                        continue
                    if pri_eg_chk is not None and b.calc_hitchance(actor, e_sw, pri_eg_chk) > 48:
                        continue
                    if is_kb_eg:
                        if e_sw.imm_kb or e_sw.is_rooted or "effects.indomitable" in e_sw.effects:
                            continue
                        ok_push_eg = False
                        for d_pe in range(6):
                            if int(b.neighbors[actor.tile, d_pe]) == e_sw.tile:
                                pte = int(b.neighbors[e_sw.tile, d_pe])
                                if pte >= 0 and b.occ_actor[pte] < 0 and b.static_blocked[pte] == 0 and int(b.levels[pte]) - int(b.levels[e_sw.tile]) <= 1:
                                    ok_push_eg = True
                                break
                        if not ok_push_eg:
                            continue
                    if b.calc_hitchance(actor, e_sw, ctrl_eg) >= 52:
                        self._consume_skill_cost_and_ammo(b, actor, ctrl_eg)
                        b.execute_attack_hit(actor, e_sw, ctrl_eg, allow_diversion=False)
                        return True

        # 8a. Gen 63 (#2) + 9811fcb: Early Spearwall opener with O(1) evaluateSpearwallPotential & local charger check (`bgp_autopilot_frontline.nut:672`):
        if (
            use_g63_hold
            and actor.has_shield
            and my_zoc == 0
            and b.round <= 3
            and "actives.spearwall" in actor.skills
            and "effects.spearwall" not in actor.effects
            and "effects.shieldwall" not in actor.effects
            and not (getattr(actor, "_flat_retreat_done_round", -1) == b.round)
            and not (b.round == 1 and getattr(actor, "_flat_retreat_r1_done", False))
        ):
            fl_spw = self._assess_frontline_state(b)
            if (
                fl_spw["e_proj"] < 3.0
                and fl_spw["reg"] != "CRUSHING"
                and not fl_spw["backline_breach"]
                and not self._should_flat_retreat_kite_r1(b, fl_spw)
            ):
                spw_sk = actor.skills["actives.spearwall"]
                ok_spw, _, _ = self._can_afford(b, actor, spw_sk)
                avail_f_spw = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
                espw_sp_m = self.p.get("g72_early_spear_sw", 0.0)
                early_spw = (
                    (0.5 <= espw_sp_m < 2.5 and actor.body_armor_max <= 140)
                    or (4.5 <= espw_sp_m < 5.5 and actor.body_armor_max <= 85)
                    or (espw_sp_m >= 5.5 and actor.body_armor_max <= 60)
                ) and "undead" not in actor.flags and (actor.base_mdef <= 18 or actor.hp_pct < 0.72)
                fat_buf_spw = 10 if early_spw else 24
                if ok_spw and avail_f_spw >= spw_sk.fat + fat_buf_spw:
                    unscr_tot, unscr_d2, open_f = self._evaluate_spearwall_potential(b, actor, fl_spw)
                    loc_chg_5 = sum(
                        1 for e in fl_spw["active_e"]
                        if "actives.charge" in e.skills and not e.is_stunned
                        and b.zoc_count_at(e.tile, e.side) == 0 and b.tile_dist(actor.tile, e.tile) <= 5
                    )
                    req_unscr = (unscr_tot >= 1 and unscr_d2 >= 1) if early_spw else False
                    if (
                        open_f >= 1
                        and (unscr_tot >= 2 or req_unscr)
                        and (fl_spw["engaged_bros"] == 0 or unscr_d2 >= 1)
                        and loc_chg_5 <= 1
                    ):
                        if b.trace_actions and b.round <= 4:
                            b.record_trace(actor, "skill", spw_sk.id, actor.tile)
                        self._consume_skill_cost_and_ammo(b, actor, spw_sk)
                        actor.effects.add("effects.spearwall")
                        return True

        # 8b. Crossbow `Take Aim` (`actives.rf_take_aim`: 2 AP + 3 AP Shoot + 4 AP Reload = 9 AP, zeroes cover penalty & friendly fire!)
        # Hybrid Crossbow+Thrower guard (`aim_prec`): in Reforged (-15%/tile falloff & Throwing Mastery 2..3 tiles only),
        # ONLY skip Take Aim for Javelins when a non-skeleton target is inside the 2..3-tile high-hit/high-damage sweet spot!
        skip_for_hybrid_burst = False
        if aim_prec and ("perk.rf_hybridization" in actor.perks or "perk.quick_hands" in actor.perks):
            has_bag_throw = any(bi.is_throw and bi.ammo > 0 for bi in actor.bag)
            if has_bag_throw and any(
                e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                and "skeleton" not in e.flags
                and 2 <= b.tile_dist(actor.tile, e.tile) <= 3
                and has_line_of_sight(actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
                for e in b.actors
            ):
                skip_for_hybrid_burst = True
        if (
            not skip_for_hybrid_burst
            and (self.p.get("xbow_take_aim", 0.0) >= 0.5 or aim_prec)
            and my_zoc == 0
            and actor.ap >= 9
            and actor.main is not None
            and actor.main.is_xbow
            and actor.main.is_loaded
            and "actives.rf_take_aim" in actor.skills
            and "effects.rf_take_aim" not in actor.effects
        ):
            ta_sk = actor.skills["actives.rf_take_aim"]
            sh_sk = actor.skills.get("actives.shoot_bolt")
            fat_headroom = 24
            if sh_sk is not None and actor.fat + ta_sk.fat + sh_sk.fat + fat_headroom <= actor.fat_max:
                min_melee_near = min(
                    (
                        b.tile_dist(actor.tile, e.tile)
                        for e in b.actors
                        if e.alive and e.side != actor.side and not e.is_armed_ranged and not e.is_stunned and e.morale != MORALE_FLEEING
                        and (e.ideal_range >= 2 or (not e.is_rooted and (b.zoc_count_at(e.tile, e.side) == 0 or "actives.footwork" in e.skills)))
                    ),
                    default=99,
                )
                if min_melee_near > 2:
                    has_clean_hvt = False
                    has_blocked_hvt = False
                    for e in b.actors:
                        if not e.alive or e.side == actor.side or e.morale == MORALE_FLEEING:
                            continue
                        dist = b.tile_dist(actor.tile, e.tile)
                        lvl_adv = max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile]))
                        max_r = sh_sk.max_r + lvl_adv
                        if dist < 2 or dist > max_r:
                            continue
                        if not has_line_of_sight(actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                            continue
                        is_priest = "actives.horror" in e.skills or "actives.miasma" in e.skills
                        if "skeleton" in e.flags and not is_priest:
                            continue
                        is_sniper_hvt = (
                            is_priest
                            or e.is_armed_ranged
                            or any(bi.is_ranged for bi in e.bag)
                            or e.hp_pct <= 0.50
                            or e.cls in ("standard_bearer", "rf_marshal", "rf_sergeant")
                            or (not e.has_shield and e.main is not None and (e.main.is_2h or e.body_armor <= 145))
                        )
                        if not is_sniper_hvt:
                            continue
                        blks = get_ranged_blocked_actors(actor.tile, e.tile, actor.uid, e.uid, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.occ_actor, b.grid_lookup)
                        if len(blks) == 0:
                            has_clean_hvt = True
                        else:
                            has_blocked_hvt = True
                    if has_blocked_hvt and not has_clean_hvt:
                        if b.trace_actions and b.round <= 4:
                            b.record_trace(actor, "skill", ta_sk.id, actor.tile)
                        self._consume_skill_cost_and_ammo(b, actor, ta_sk)
                        actor.effects.add("effects.rf_take_aim")
                        return True

        # 8c. Phase-1 In-ZoC Armor-Crack Turn-Order Sync (`inzoc_armor_combo_wait` / Gen 63 #12B):
        # Fast Cleaver/Sword/Spear DPS in `my_zoc == 1` (`crossover == 0`, no Exploit Opening) waits in Phase 1
        # when sharing a heavy-armor enemy (`>=155`) with an unacted Phase-1 Hammer/Mace ally already in reach!
        use_g63_wait = self.p.get("g63_s9_12_lanes", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5
        has_exploit_st = use_g63_wait and my_zoc > 0 and any(
            b.actors[eid].alive and b.tile_dist(actor.tile, b.actors[eid].tile) == 1 for eid in actor.exploit_opponents
        )
        if (
            (use_g63_wait or self.p.get("inzoc_armor_combo_wait", 0.0) >= 0.5)
            and not actor.wait_spent
            and not has_exploit_st
            and actor.ap >= actor.ap_max
            and actor.tiles_moved_this_turn == 0
            and "perk.rf_decisive" not in actor.perks
            and not actor.is_armed_ranged
            and not actor.has_shield
            and "isChief" not in actor.flags
            and my_zoc == 1
            and actor.hp_pct >= 0.65
            and actor.main is not None
            and ("Cleaver" in actor.main.wep_types or "Sword" in actor.main.wep_types or "Spear" in actor.main.wep_types)
        ):
            before_e_c, before_a_c, tot_bef_c = self._inspect_pre_slot_turn_queue(b, actor)
            if tot_bef_c > 0:
                my_init_c = actor.effective_initiative()
                my_next_c = my_init_c if "perk.relentless" in actor.perks else (my_init_c * 0.75)
                act_foes_c = [ce for ce in b.actors if ce.alive and ce.side != actor.side and ce.morale != MORALE_FLEEING]
                cross_c = self._count_wait_crossover_threats(b, actor, act_foes_c, my_init_c, my_next_c, "perk.relentless" in actor.perks)
                if cross_c == 0:
                    pri_c = self._best_primary_attack_skill(actor)
                    adj_foes = [
                        e for e in b.actors
                        if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING and b.tile_dist(actor.tile, e.tile) <= actor.ideal_range
                    ]
                    can_kill_now = any(
                        pri_c is not None and b.expected_damage_against(actor, e, pri_c)[0] * 1.15 >= e.hp
                        for e in adj_foes
                    )
                    if not can_kill_now and actor.hp_pct >= 0.75 and adj_foes and all(e.is_turn_done and e.body_armor >= 180 for e in adj_foes):
                        has_unacted_cracker = any(
                            not a.wait_spent and a.ap >= 6 and a.main is not None
                            and ("Hammer" in a.main.wep_types or "Mace" in a.main.wep_types)
                            and any(b.tile_dist(a.tile, e.tile) <= a.ideal_range for e in adj_foes)
                            for a in before_a_c
                        )
                        if has_unacted_cracker:
                            return "WAIT"

        # 8d. Safe `inZoC == 0` 2-Tile Polearm Stance-Expiry Wait (`w4_safe_stance_expire` — strictly with `crossover_threats == 0`!):
        if (
            self.p.get("w4_safe_stance_expire", 0.0) >= 0.5
            and not is_g83_endgame_mop
            and not actor.wait_spent
            and not has_exploit_st
            and actor.ap >= actor.ap_max
            and actor.tiles_moved_this_turn == 0
            and "perk.rf_decisive" not in actor.perks
            and not actor.is_armed_ranged
            and actor.ideal_range >= 2
            and my_zoc == 0
        ):
            pri_p = self._best_primary_attack_skill(actor)
            if pri_p is not None:
                before_e_st, _, tot_bef_st = self._inspect_pre_slot_turn_queue(b, actor)
                if tot_bef_st > 0 and self._count_threatening_shooters_before_slot(b, actor, before_e_st) == 0:
                    my_init_s = actor.effective_initiative()
                    my_next_s = my_init_s if "perk.relentless" in actor.perks else (my_init_s * 0.75)
                    act_foes_s = [ce for ce in b.actors if ce.alive and ce.side != actor.side and ce.morale != MORALE_FLEEING]
                    cross_s = self._count_wait_crossover_threats(b, actor, act_foes_s, my_init_s, my_next_s, "perk.relentless" in actor.perks)
                    if cross_s == 0:
                        before_phase1_uids = {e.uid for e in before_e_st if not e.wait_spent}
                        in_range_foes = [
                            e for e in b.actors
                            if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                            and pri_p.min_r <= b.tile_dist(actor.tile, e.tile) <= pri_p.max_r
                            and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= pri_p.max_lvl
                        ]
                        if in_range_foes:
                            can_kill_or_open = any(
                                ("effects.shieldwall" not in e.effects and "effects.indomitable" not in e.effects)
                                or b.expected_damage_against(actor, e, pri_p)[0] * 1.10 >= e.hp
                                for e in in_range_foes
                            )
                            has_expiring_pinned = any(
                                e.uid in before_phase1_uids and b.zoc_count_at(e.tile, e.side) > 0
                                for e in in_range_foes
                            )
                            if not can_kill_or_open and has_expiring_pinned:
                                return "WAIT"

        # 8e. Gen 77 (#6 `g77_r06_necro_corpse_camp_wait`): Anti-Necromancer Corpse-Camping `Wait`
        # Strictly public obs: if a visible enemy Necromancer has not acted yet this round, and this melee unit
        # (`my_zoc == 0`, `!wait_spent`) stands adjacent to a usable enemy corpse with no immediate killable enemy in reach,
        # Wait in place so once the Necromancer raises that corpse, we immediately re-kill it in Phase 2!
        if (
            self.p.get("g77_r06_necro_corpse_camp_wait", 0.0) >= 0.5
            and not actor.wait_spent
            and not actor.is_armed_ranged
            and "isChief" not in actor.flags
            and "perk.rf_decisive" not in actor.perks
            and my_zoc == 0
            and actor.ap >= 4
            and actor.hp_pct >= 0.45
            and b.round >= 2
        ):
            unacted_necro = any(
                e.alive and e.side != actor.side and not e.is_turn_done and b.is_visible_to_player(e)
                and (e.cls == "necromancer" or "actives.raise_undead" in e.skills)
                for e in b.actors
            )
            if unacted_necro:
                adj_usable_corpse = any(
                    b.neighbors[actor.tile, dc] >= 0 and b.has_usable_corpse(int(b.neighbors[actor.tile, dc]))
                    for dc in range(6)
                )
                if adj_usable_corpse:
                    pri_cc = self._best_primary_attack_skill(actor)
                    has_in_reach_foe = pri_cc is not None and any(
                        e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                        and pri_cc.min_r <= b.tile_dist(actor.tile, e.tile) <= pri_cc.max_r
                        and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= pri_cc.max_lvl
                        for e in b.actors
                    )
                    if not has_in_reach_foe:
                        return "WAIT"

        # 9. Immediate Ranged, Tactical Displacement, or Melee Attack (including Counterfactual Split Shield!) from current tile!
        if actor.is_armed_ranged:
            # 9r. Gen 76 (`g76_hvt_ranged_snipe`): Crossbow `rf_take_aim` + Bow `aimed_shot` direct HVT/Champion snipe!
            if self.p.get("g76_hvt_ranged_snipe", 0.0) >= 0.5 and my_zoc == 0 and b.has_usable_ammo(actor):
                hvts76 = [
                    e for e in b.actors
                    if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING
                    and (
                        "racial.champion" in e.effects
                        or e.cls in ("necromancer", "rf_banshee", "ghost", "skeleton_priest", "goblin_shaman", "goblin_overseer", "desert_stalker", "master_archer")
                        or any(sid in e.skills for sid in ("actives.raise_undead", "actives.horror", "actives.miasma", "actives.insect_swarm", "actives.root"))
                    )
                ]
                if hvts76:
                    ta76 = actor.skills.get("actives.rf_take_aim")
                    sb76 = actor.skills.get("actives.shoot_bolt")
                    if (
                        ta76 is not None and sb76 is not None
                        and "effects.rf_take_aim" not in actor.effects
                        and actor.main is not None and actor.main.is_xbow and actor.main.is_loaded
                    ):
                        ok_ta76, ap_ta76, _ = self._can_afford(b, actor, ta76)
                        if ok_ta76 and actor.ap >= ap_ta76 + sb76.ap:
                            if any(
                                sb76.min_r <= b.tile_dist(actor.tile, h.tile) <= sb76.max_r + max(0, int(b.levels[actor.tile]) - int(b.levels[h.tile]))
                                for h in hvts76
                            ):
                                if b.trace_actions and b.round <= 4:
                                    b.record_trace(actor, "skill", ta76.id, actor.tile)
                                self._consume_skill_cost_and_ammo(b, actor, ta76)
                                actor.effects.add("effects.rf_take_aim")
                                return True
                    aim76 = actor.skills.get("actives.aimed_shot")
                    pri76 = self._best_primary_attack_skill(actor)
                    want_aim = (
                        aim76 is not None
                        and self._can_afford(b, actor, aim76)[0]
                        and any(h.cls in ("necromancer", "rf_banshee", "desert_stalker") for h in hvts76)
                    )
                    use_rsk = aim76 if want_aim else pri76
                    if use_rsk is not None and self._can_afford(b, actor, use_rsk)[0]:
                        in_r76 = [
                            h for h in hvts76
                            if use_rsk.min_r <= b.tile_dist(actor.tile, h.tile) <= use_rsk.max_r + max(0, int(b.levels[actor.tile]) - int(b.levels[h.tile]))
                            and has_line_of_sight(actor.tile, h.tile, b.eff_vision(actor.tile, h.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
                        ]
                        if in_r76:
                            bt76 = max(in_r76, key=lambda h: (100.0 if h.cls in ("necromancer", "rf_banshee", "goblin_shaman") else (70.0 if "racial.champion" in h.effects else 50.0)) + (1.0 - h.hp_pct) * 35.0)
                            if b.trace_actions and b.round <= 4:
                                b.record_trace(actor, "skill", use_rsk.id, bt76.tile)
                            self._consume_skill_cost_and_ammo(b, actor, use_rsk)
                            b.execute_attack_hit(actor, bt76, use_rsk, allow_diversion=True)
                            return True
            if (
                self.use_gen82
                and not is_g83_endgame_mop
                and my_zoc == 0
                and not actor.wait_spent
                and actor.tiles_moved_this_turn == 0
                and "perk.rf_decisive" not in actor.perks
                and actor.main is not None
                and actor.main.is_throw
                and b.has_usable_ammo(actor)
            ):
                vis_f_tw = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING and b.is_visible_to_player(e)]
                near_tw = min((b.tile_dist(actor.tile, e.tile) for e in vis_f_tw), default=99)
                if near_tw == 4:
                    my_i_tw = actor.effective_initiative()
                    my_n_tw = my_i_tw if "perk.relentless" in actor.perks else (my_i_tw * 0.75)
                    cross_tw = self._count_wait_crossover_threats(b, actor, vis_f_tw, my_i_tw, my_n_tw, "perk.relentless" in actor.perks)
                    screened_adv = any(
                        not e.is_turn_done and not e.is_stunned and not e.is_rooted and not e.is_armed_ranged
                        and b.tile_dist(actor.tile, e.tile) == 4 and b.zoc_count_at(e.tile, e.side) == 0
                        and any(
                            al.alive and al.side == actor.side and not al.is_armed_ranged and "isChief" not in al.flags
                            and b.tile_dist(actor.tile, al.tile) <= 2 and b.tile_dist(al.tile, e.tile) <= 3
                            for al in b.actors
                        )
                        for e in vis_f_tw
                    )
                    if cross_tw == 0 and screened_adv:
                        return "WAIT"
            if my_zoc == 0 and self.p.get("g70_ranged_move_then_shoot", 0.0) >= 0.5 and self._try_ranged_safe_move_then_shoot(b, actor):
                return True
            if my_zoc == 0 and self._try_ranged_attack_from_here(b, actor, allow_ff=False, respect_through_ranks=ttr_fix):
                return True
        else:
            if (
                self.use_gen82
                and my_zoc == 0
                and not actor.is_rooted
                and ("actives.rf_swordmaster_charge" in actor.skills or "perk.rf_swordmaster_juggernaut" in actor.perks or "perk.bgp_iron_juggernaut" in actor.perks)
            ):
                chg_sk = actor.skills.get("actives.rf_swordmaster_charge")
                chg_ap = chg_sk.ap if chg_sk is not None else 5
                chg_fat = chg_sk.fat if chg_sk is not None else 25
                avail_fc = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
                if actor.ap >= chg_ap and avail_fc >= chg_fat + 18 and actor.hp_pct >= 0.55:
                    pri_jc = self._best_primary_attack_skill(actor)
                    best_jc_t = -1
                    best_jc_foe = None
                    best_jc_sc = 0.0
                    ring_jc = set()
                    for nb1 in b.neighbors[actor.tile]:
                        if nb1 >= 0:
                            ring_jc.add(int(nb1))
                            for nb2 in b.neighbors[int(nb1)]:
                                if nb2 >= 0 and int(nb2) != actor.tile:
                                    ring_jc.add(int(nb2))
                    for t_jc in ring_jc:
                        if b.occ_actor[t_jc] >= 0 or b.static_blocked[t_jc] != 0 or b.bad_terrain[t_jc] or b.hazard_turns[t_jc] > 0:
                            continue
                        d_jc = b.tile_dist(actor.tile, t_jc)
                        if not (1 <= d_jc <= 2) or abs(int(b.levels[actor.tile]) - int(b.levels[t_jc])) > 1:
                            continue
                        dz_jc = b.zoc_count_at(t_jc, actor.side)
                        if dz_jc == 0 or dz_jc > 2:
                            continue
                        adj_f_jc = [
                            b.actors[int(b.occ_actor[nb])]
                            for nb in b.neighbors[t_jc]
                            if nb >= 0 and b.occ_actor[nb] >= 0 and b.actors[int(b.occ_actor[nb])].alive
                            and b.actors[int(b.occ_actor[nb])].side != actor.side and abs(int(b.levels[nb]) - int(b.levels[t_jc])) <= 1
                        ]
                        if not adj_f_jc:
                            continue
                        for fe_jc in adj_f_jc:
                            exp_jc = (b.expected_damage_against(actor, fe_jc, pri_jc)[0] * 1.5) if pri_jc is not None else 35.0
                            kill_b = 45.0 if exp_jc >= fe_jc.hp else 0.0
                            sc_jc = 25.0 + kill_b + len(adj_f_jc) * 12.0 + int(b.levels[t_jc]) * 5.0 - max(0, dz_jc - 1) * 10.0
                            if sc_jc > best_jc_sc:
                                best_jc_sc = sc_jc
                                best_jc_t = t_jc
                                best_jc_foe = fe_jc
                    if best_jc_t >= 0 and b.execute_juggernaut_charge(actor, best_jc_t, best_jc_foe):
                        return True
            if self._try_tactical_displacement(b, actor, my_zoc):
                return True
            if self._try_distract_skill(b, actor, my_zoc, pre_attack=True):
                return True
            if self._try_split_shield(b, actor, smart_ev=(self.p.get("split_shield_ev", 0.0) >= 0.5)):
                return True
            # 9b. Gen 76 (`g76_necro_decapitate`): Cleaver `actives.decapitate` vs wounded non-skeleton undead when Necromancer present!
            if self.p.get("g76_necro_decapitate", 0.0) >= 0.5 and "actives.decapitate" in actor.skills:
                dec76 = actor.skills["actives.decapitate"]
                if self._can_afford(b, actor, dec76)[0]:
                    has_necro76 = any(
                        e.alive and not e.is_non_combatant and e.side != actor.side
                        and (e.cls == "necromancer" or "actives.raise_undead" in e.skills)
                        for e in b.actors
                    )
                    if has_necro76:
                        dec_tgts76 = [
                            e for e in b.actors
                            if e.alive and not e.is_non_combatant and e.side != actor.side
                            and "undead" in e.flags and "skeleton" not in e.flags and e.hp_pct <= 0.72
                            and dec76.min_r <= b.tile_dist(actor.tile, e.tile) <= dec76.max_r
                            and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= dec76.max_lvl
                        ]
                        if dec_tgts76:
                            bt_d76 = max(dec_tgts76, key=lambda e: (1.0 - e.hp_pct) * 50.0 + (20.0 if e.cls in ("rf_zombie_hero", "rf_zombie_hero_bodyguard") else 0.0))
                            if b.trace_actions and b.round <= 4:
                                b.record_trace(actor, "skill", dec76.id, bt_d76.tile)
                            self._consume_skill_cost_and_ammo(b, actor, dec76)
                            b.execute_attack_hit(actor, bt_d76, dec76, allow_diversion=False)
                            return True
            # 9a. Gen 76 (`g76_elite_stun_control`): Proactive Stun on non-immune, non-Indomitable Champions & Elites!
            if self.p.get("g76_elite_stun_control", 0.0) >= 0.5 and my_zoc >= 1:
                st_sk = actor.skills.get("actives.strike_down") or actor.skills.get("actives.knock_out")
                if st_sk is not None:
                    ok_st, _, _ = self._can_afford(b, actor, st_sk)
                    if ok_st:
                        pri_st = self._best_primary_attack_skill(actor)
                        best_st_e = None
                        best_st_hc = 0
                        for e_st in b.actors:
                            if (
                                not e_st.alive or e_st.is_non_combatant or e_st.side == actor.side
                                or e_st.morale == MORALE_FLEEING or e_st.is_stunned or e_st.imm_stun
                                or "effects.indomitable" in e_st.effects
                                or b.tile_dist(actor.tile, e_st.tile) != 1
                                or abs(int(b.levels[actor.tile]) - int(b.levels[e_st.tile])) > 1
                            ):
                                continue
                            is_hi = (
                                "racial.champion" in e_st.effects
                                or e_st.cls in (
                                    "executioner", "desert_devil", "nomad_leader", "rf_zombie_hero",
                                    "rf_zombie_hero_bodyguard", "barbarian_champion", "orc_warlord",
                                    "orc_berserker", "knight", "rf_knight_anointed", "swordmaster",
                                    "hedge_knight", "unhold", "unhold_armored",
                                )
                            )
                            if not is_hi:
                                continue
                            if pri_st is not None and b.expected_damage_against(actor, e_st, pri_st)[0] * 1.15 >= e_st.hp:
                                continue
                            hc_st = b.calc_hitchance(actor, e_st, st_sk)
                            if hc_st >= 50 and hc_st > best_st_hc:
                                best_st_hc = hc_st
                                best_st_e = e_st
                        if best_st_e is not None:
                            if b.trace_actions and b.round <= 4:
                                b.record_trace(actor, "skill", st_sk.id, best_st_e.tile)
                            self._consume_skill_cost_and_ammo(b, actor, st_sk)
                            b.execute_attack_hit(actor, best_st_e, st_sk, allow_diversion=False)
                            return True
            if self.p.get("g70_reach2_safe_pre_surround", 0.0) >= 0.5 and self._try_reach2_safe_pre_surround(b, actor, my_zoc):
                return True
            if self._try_melee_attack_from_here(b, actor, zero_ff_aoe=zero_ff):
                return True
            if self._try_passing_step(b, actor, my_zoc):
                return True
            if self._try_distract_skill(b, actor, my_zoc, pre_attack=False):
                return True

        # 10. Post-attack Armor-Aware Shieldwall / Riposte / Spearwall / Indomitable!
        if (
            use_g70_p1
            and b.round == 1
            and actor.ranged_bait_stepped_round == 1
            and actor.wait_spent
            and my_zoc == 0
            and actor.has_shield
            and "actives.shieldwall" in actor.skills
            and "effects.shieldwall" not in actor.effects
        ):
            sw_b1 = actor.skills["actives.shieldwall"]
            ok_swb1, _, _ = self._can_afford(b, actor, sw_b1)
            avail_fb1 = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
            if ok_swb1 and avail_fb1 >= sw_b1.fat + 18:
                fl_b1 = self._assess_frontline_state(b)
                if fl_b1["e_proj"] >= 2.5 and (fl_b1["hold_line"] or fl_b1["e_proj"] >= 4.0 or actor.ap <= 5):
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", sw_b1.id, actor.tile)
                    self._consume_skill_cost_and_ammo(b, actor, sw_b1)
                    actor.effects.add("effects.shieldwall")
                    actor.sw_cast_round = b.round
                    b.stats["p_sw"] += 1
                    return True
        prefer_rip_post = "actives.riposte" in actor.skills and actor.base_msk >= 60 and actor.hp_pct >= 0.55 and my_zoc >= 2
        allow_post_sw = my_zoc >= 1
        if not allow_post_sw and actor.has_shield:
            fl_sw0 = self._assess_frontline_state(b)
            melee_w2 = sum(
                1 for e in fl_sw0["active_e"]
                if not e.is_armed_ranged and not e.is_stunned and b.tile_dist(actor.tile, e.tile) <= 2
            )
            rooted_fire = actor.is_rooted and fl_sw0["e_proj"] >= 4.0 and actor.ap <= 5
            espw_m = self.p.get("g72_early_spear_sw", 0.0)
            if 1.5 <= espw_m < 2.5:
                early_brace0 = (
                    "undead" not in actor.flags
                    and actor.body_armor_max <= 140
                    and (actor.base_mdef <= 18 or actor.hp_pct < 0.72)
                    and b.round <= 3
                    and actor.ap <= 5
                    and melee_w2 >= 1
                    and fl_sw0["reg"] != "CRUSHING"
                )
            elif 2.5 <= espw_m < 3.5:
                # Mode 3.0: Isolated leftover-AP (<=5 AP, 0 attack sacrifice) pre-contact Shieldwall for thin-armor living shieldbearers (<=85 body armor)
                early_brace0 = (
                    "undead" not in actor.flags
                    and actor.body_armor_max <= 85
                    and (actor.base_mdef <= 18 or actor.hp_pct < 0.72)
                    and b.round <= 3
                    and actor.ap <= 5
                    and melee_w2 >= 1
                    and fl_sw0["reg"] != "CRUSHING"
                )
            elif 3.5 <= espw_m < 4.5:
                # Mode 4.0: Same zero-attack-sacrifice leftover-AP Shieldwall across ALL rounds when thin-armor (<=85) or wounded (<0.72) with melee at dist<=2
                avail_f_b0 = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
                sw_b0 = actor.skills.get("actives.shieldwall")
                early_brace0 = (
                    sw_b0 is not None
                    and "undead" not in actor.flags
                    and actor.body_armor_max <= 85
                    and (actor.base_mdef <= 18 or actor.hp_pct < 0.72)
                    and actor.ap <= 5
                    and avail_f_b0 >= sw_b0.fat + 12
                    and melee_w2 >= 1
                    and fl_sw0["reg"] != "CRUSHING"
                )
            elif espw_m >= 4.5:
                # Mode 5.0 (<=85) / Mode 6.0 (<=60): Early thin-armor living shieldbearer R1-R3 leftover-AP (<=5 AP) 0-ZoC Shieldwall + Spearwall
                early_brace0 = (
                    "undead" not in actor.flags
                    and actor.body_armor_max <= (60 if espw_m >= 5.5 else 85)
                    and (actor.base_mdef <= 18 or actor.hp_pct < 0.72)
                    and b.round <= 3
                    and actor.ap <= 5
                    and melee_w2 >= 1
                    and fl_sw0["reg"] != "CRUSHING"
                )
            else:
                early_brace0 = False
            allow_post_sw = rooted_fire or early_brace0 or (fl_sw0["hold_line"] and melee_w2 >= 2) or (b.round <= 2 and actor.ap <= 5 and fl_sw0["e_proj"] >= 4.0)
        if is_g83_endgame_mop and allow_post_sw and actor.has_shield and actor.hp_pct >= 0.48:
            sw_eg_post = actor.skills.get("actives.shieldwall")
            if sw_eg_post is not None and actor.uses_fatigue() and (actor.fat_max - actor.fat) < sw_eg_post.fat + 18:
                allow_post_sw = False
        if allow_post_sw and actor.has_shield and not prefer_rip_post and self._should_use_shieldwall_ev(b, actor, my_zoc):
            sw = actor.skills["actives.shieldwall"]
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", sw.id, actor.tile)
            self._consume_skill_cost_and_ammo(b, actor, sw)
            actor.effects.add("effects.shieldwall")
            actor.sw_cast_round = b.round
            b.stats["p_sw"] += 1
            return True
        if self._try_vanilla_defensive_stance(
            b, actor, my_zoc, pre_attack=False, skip_shieldwall=actor.has_shield, skip_spearwall=(actor.side == 0)
        ):
            return True

        # 10b. Gen 63 (#1-#6 & Locked Doctrine 1): Pure-melee HoldLine & First-Strike Discipline!
        if use_g63_hold and not is_g83_endgame_mop and my_zoc == 0 and "isChief" not in actor.flags:
            just_anchored = getattr(actor, "_opening_fb_round", -1) == b.round
            can_start_wait = (not actor.wait_spent) and actor.ap >= 4 and (just_anchored or (actor.ap >= actor.ap_max and actor.tiles_moved_this_turn == 0))
            fl_st_h = self._assess_frontline_state(b)
            plan_h = self._get_opening_terrain_plan(b) if b.round <= 2 else None
            if (
                plan_h is not None
                and plan_h["mode"] != "NONE"
                and fl_st_h["engaged_bros"] == 0
                and fl_st_h["miasma_priests"] == 0
                and (fl_st_h["no_enemy_ranged"] or fl_st_h["p_proj"] > fl_st_h["e_proj"] + 1.5)
                and not fl_st_h["backline_breach"]
            ):
                hold_ridge = plan_h["mode"] == "FALLBACK_REAR" or int(b.levels[actor.tile]) > plan_h["base_lvl"] + 0.25
                if hold_ridge and (actor.is_armed_ranged or not self._has_cohesive_same_turn_strike(b, actor, fl_st_h)):
                    if can_start_wait:
                        _, _, tot_b_r = self._inspect_pre_slot_turn_queue(b, actor)
                        if tot_b_r > 0 and "perk.rf_decisive" not in actor.perks:
                            return "WAIT"
                    if actor.has_shield and "actives.shieldwall" in actor.skills and "effects.shieldwall" not in actor.effects:
                        sw_r = actor.skills["actives.shieldwall"]
                        ok_swr, _, _ = self._can_afford(b, actor, sw_r)
                        if ok_swr and (fl_st_h["front_min_dist"] <= 4 or (fl_st_h["e_proj"] >= 3.0 and fl_st_h["front_min_dist"] <= 8)):
                            if b.trace_actions and b.round <= 4:
                                b.record_trace(actor, "skill", sw_r.id, actor.tile)
                            self._consume_skill_cost_and_ammo(b, actor, sw_r)
                            actor.effects.add("effects.shieldwall")
                            actor.sw_cast_round = b.round
                            b.stats["p_sw"] += 1
                            return True
                    if not actor.is_armed_ranged:
                        return "END"

            if not actor.is_armed_ranged and not fl_st_h["backline_breach"]:
                use_p4_hold = (
                    self.p.get("g70_first_strike_vs_counter_ev", 0.0) >= 0.5
                    and fl_st_h.get("squad_contact_mode") == "COUNTER_HOLD"
                )
                if use_p4_hold:
                    if actor.ideal_range >= 2:
                        has_coh_strike = self._has_non_protruding_reach2_strike(b, actor, fl_st_h["active_e"], fl_st_h["front_min_dist"])
                    else:
                        ev_h4 = self._eval_first_strike_vs_counter_ev(
                            b, actor, fl_st_h["active_e"], fl_st_h["bros"], fl_st_h["backline_breach"],
                            fl_st_h["e_proj"], fl_st_h["p_proj"], fl_st_h["ranged_adv"], fl_st_h["no_enemy_ranged"],
                            before_enemies=None, company_vote=False,
                        )
                        has_coh_strike = ev_h4["screen_breach_risk"] or ev_h4["allow_kill_exc"]
                else:
                    has_coh_strike = self._has_cohesive_same_turn_strike(b, actor, fl_st_h)
                if fl_st_h["hold_line"] and not has_coh_strike:
                    if can_start_wait:
                        _, _, tot_b_h = self._inspect_pre_slot_turn_queue(b, actor)
                        if tot_b_h > 0 and "perk.rf_decisive" not in actor.perks:
                            return "WAIT"
                    if actor.has_shield and "actives.shieldwall" in actor.skills and "effects.shieldwall" not in actor.effects and fl_st_h["front_min_dist"] <= 3:
                        sw_h = actor.skills["actives.shieldwall"]
                        ok_swh, _, _ = self._can_afford(b, actor, sw_h)
                        if ok_swh:
                            if b.trace_actions and b.round <= 4:
                                b.record_trace(actor, "skill", sw_h.id, actor.tile)
                            self._consume_skill_cost_and_ammo(b, actor, sw_h)
                            actor.effects.add("effects.shieldwall")
                            actor.sw_cast_round = b.round
                            b.stats["p_sw"] += 1
                            return True
                    return "END"
                if fl_st_h["no_enemy_ranged"] and b.round <= 8 and not has_coh_strike:
                    if can_start_wait:
                        bef_en_n, _, tot_b_n = self._inspect_pre_slot_turn_queue(b, actor)
                        has_p1_near_n = any(
                            not me.wait_spent
                            and not me.is_armed_ranged
                            and not me.is_rooted
                            and b.zoc_count_at(me.tile, me.side) == 0
                            and 2 <= b.tile_dist(actor.tile, me.tile) <= 4
                            for me in bef_en_n
                        )
                        if tot_b_n > 0 and has_p1_near_n and "perk.rf_decisive" not in actor.perks:
                            return "WAIT"

        # 10c. Sync 348dd0f: Round-1 Phase-1 Caster Wait Fallback (score 40.0 in bgp_autopilot_frontline.nut)
        # When Fog/HoldLine delays R1 flat-retreat until Phase 2 and Mentor has leftover AP with no immediate spell in range,
        # Wait instead of Idling/advancing so Mentor retreats cohesively with the melee line in Phase 2!
        if (
            self._is_caster_role(actor)
            and my_zoc == 0
            and b.round == 1
            and not actor.wait_spent
            and actor.ap >= 4
        ):
            fl_cw = self._assess_frontline_state(b)
            if fl_cw["engaged_bros"] == 0 and (fl_cw["heavy_fog_unknown"] or fl_cw["hold_line"] or fl_cw["no_enemy_ranged"]):
                _, _, tot_b_cw = self._inspect_pre_slot_turn_queue(b, actor)
                if tot_b_cw > 0:
                    return "WAIT"

        # 10d. Gen 76 (`g76_heavy_r12_counter_wait`): Disciplined R1-R2 counter-charge Wait for unengaged heavy melee!
        # Mode 2.0 restricts strictly to Battle Forged heavy 2H (`body_armor_max >= 200`, `n_vis_ranged == 0`) so Track C early militia stays 100% untouched!
        cw76_m = float(self.p.get("g76_heavy_r12_counter_wait", 0.0))
        if (
            cw76_m >= 0.5
            and b.round <= 2
            and my_zoc == 0
            and not actor.wait_spent
            and not actor.is_armed_ranged
            and not actor.has_shield
            and not self._is_caster_role(actor)
            and "isChief" not in actor.flags
            and "perk.rf_decisive" not in actor.perks
            and actor.ap >= actor.ap_max
            and actor.tiles_moved_this_turn == 0
            and (
                (cw76_m >= 1.5 and actor.main is not None and actor.main.is_2h and "perk.battle_forged" in actor.perks and actor.body_armor_max >= 200)
                or (cw76_m < 1.5 and ((actor.main is not None and actor.main.is_2h) or actor.body_armor_max >= 140 or "perk.battle_forged" in actor.perks))
            )
        ):
            vis_e76 = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING]
            if vis_e76:
                n_er76 = sum(1 for e in vis_e76 if e.is_armed_ranged)
                max_er_ok = 0 if cw76_m >= 1.5 else 2
                min_ed76 = min(b.tile_dist(actor.tile, e.tile) for e in vis_e76)
                _, _, tot_b76 = self._inspect_pre_slot_turn_queue(b, actor)
                if n_er76 <= max_er_ok and 3 <= min_ed76 <= 5 and tot_b76 > 0:
                    return "WAIT"

        # 11. Movement: Vanilla + Reforged Backbone with Role Parity Fixes!
        # Sync 348dd0f + g72_adaptive_r2_kite: Suppress EngageMelee & safe_approach while flat-ground retreat kite is active or done.
        if (b.round == 1 or (b.round == 2 and self.p.get("g72_adaptive_r2_kite", 0.0) >= 0.5)) and my_zoc == 0 and not actor.is_armed_ranged and not self._is_caster_role(actor):
            if getattr(actor, "_flat_retreat_done_round", -1) == b.round or (b.round == 1 and getattr(actor, "_flat_retreat_r1_done", False)) or self._should_flat_retreat_kite_r1(b, self._assess_frontline_state(b)):
                return "END"
        if use_g63_hold and b.round <= 2 and my_zoc == 0 and getattr(actor, "_opening_fb_round", -1) == b.round:
            allow_p2_rng_adv = (
                actor.is_armed_ranged
                and actor.wait_spent
                and actor.main is not None
                and self._get_opening_terrain_plan(b).get("mode", "NONE") == "NONE"
                and not any(
                    e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING
                    and b.tile_dist(actor.tile, e.tile) <= actor.main.r_max + max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile])) + 1
                    for e in b.actors
                )
            )
            if not allow_p2_rng_adv:
                return "END"
        still_drumming = (
            ("actives.drums_of_war" in actor.skills or "actives.barbarian_drum" in actor.skills)
            and actor.main is not None
            and "Musical" in actor.main.wep_types
        )
        if not actor.is_rooted and not still_drumming and not actor.is_non_combatant:
            if actor.is_armed_ranged:
                if my_zoc > 0:
                    if self._try_disengage(b, actor):
                        return True
                else:
                    mv = self._try_engage_ranged(
                        b, actor, hold_clean_lane=(self.p["ranged_hold_fire_lane"] >= 0.5)
                    )
                    if mv:
                        return mv
            elif not self._is_caster_role(actor):
                if my_zoc > 0 and actor.ideal_range >= 2 and self._try_disengage(b, actor):
                    return True

                # Doctrine 1 R1 Phase-2 Advance / High-Ground Seize / Cohesive Advance (`bgp_autopilot_frontline.nut:106-124, 921-935`):
                enemies = [e for e in b.actors if e.alive and e.side != actor.side]
                if b.round == 1 and enemies:
                    p_rng = sum(a.effective_rsk() for a in b.actors if a.alive and a.side == 0 and a.is_armed_ranged)
                    e_rng = sum(e.effective_rsk() for e in enemies if e.is_armed_ranged)
                    min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
                    if e_rng > p_rng * 1.10 and min_ed >= 5:
                        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
                        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                            actor.tile, actor.side, actor.ap, avail_fat,
                            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                        )
                        cur_lvl = b.levels[actor.tile]
                        best_hill = -1
                        best_hl = cur_lvl
                        for t in range(b.n_tiles):
                            if int(best_ap[t]) <= actor.ap and b.levels[t] > best_hl and b.tile_dist(actor.tile, t) <= 3:
                                best_hl = int(b.levels[t])
                                best_hill = t
                        if best_hill >= 0:
                            b.move_actor_along_path(actor, best_hill, int(best_ap[best_hill]), int(best_fat[best_hill]), int(best_steps[best_hill]))
                            return True
                        if self.p.get("pale_formation_parity", 1.0) < 0.5:
                            return "END"
                        # Authentic Squirrel `cohesive_advance` (`findCohesiveAdvanceTile`, `autopilot.nut:5670`):
                        # In Phase 2 under enemy ranged superiority + heavy melee pressure, advance 1-2 safe hexes
                        # (Shieldbearers preserve 4 AP for Shieldwall; unshielded melee spend <= 4 AP) instead of freezing at spawn!
                        if actor.cohesive_moved_round == 1:
                            return "END"
                        mv_budget = (actor.ap - 4) if (actor.has_shield and "actives.shieldwall" in actor.skills) else min(actor.ap, 4)
                        if mv_budget >= 2:
                            active_e_c = [e for e in enemies if e.morale != MORALE_FLEEING] or enemies
                            cur_d_c = min(b.tile_dist(actor.tile, e.tile) for e in active_e_c)
                            best_ct = -1
                            best_csc = -999.0
                            for t in range(b.n_tiles):
                                ap_c = int(best_ap[t])
                                st_c = int(best_steps[t])
                                if ap_c > mv_budget or st_c > 2 or t == actor.tile or b.hazard_turns[t] > 0:
                                    continue
                                dz_c = b.zoc_count_at(t, actor.side)
                                if (not actor.has_shield and dz_c > 0) or (actor.has_shield and dz_c > 1):
                                    continue
                                new_d_c = min(b.tile_dist(t, e.tile) for e in active_e_c)
                                if new_d_c >= cur_d_c:
                                    continue
                                if not actor.has_shield and any(not e.is_armed_ranged and b.tile_dist(t, e.tile) <= 2 for e in active_e_c):
                                    continue
                                adj_sh_c = b.adj_shield_allies(actor, at_tile=t)
                                csc = (cur_d_c - new_d_c) * 14.0 + min(2, adj_sh_c) * 6.0 + int(b.levels[t]) * 8.0 - ap_c * 0.8
                                if csc > best_csc:
                                    best_csc = csc
                                    best_ct = t
                            if best_ct >= 0:
                                actor.cohesive_moved_round = 1
                                b.move_actor_along_path(actor, best_ct, int(best_ap[best_ct]), int(best_fat[best_ct]), int(best_steps[best_ct]))
                                return True
                            return "END"

                # Outnumbered / Mixed-Squad R1-R2 Cohesive Line Discipline (`outnum_tank_sync` + `g83_squad_cover`):
                # Keep unshielded light/medium melee & polearms from sprinting ahead of our Shieldbearer / BF-210+ frontline before contact!
                if (
                    b.round <= 2
                    and (self.p["outnum_tank_sync"] >= 0.5 or use_g83_cov)
                    and not actor.has_shield
                    and not actor.is_summon
                    and not actor.is_lich
                    and (actor.ideal_range == 1 or (use_g83_cov and actor.ideal_range == 2))
                    and enemies
                ):
                    active_e = [e for e in enemies if e.morale != MORALE_FLEEING] or enemies
                    p_bros = sum(1 for a in b.actors if a.alive and a.side == 0 and not a.is_summon and not a.is_lich)
                    engaged_any = any(a.alive and a.side == 0 and b.zoc_count_at(a.tile, 0) > 0 for a in b.actors)
                    is_bf_heavy_bro = "perk.battle_forged" in actor.perks and actor.body_armor_max >= 210
                    if not engaged_any and (
                        p_bros <= len(active_e) * 0.70
                        or (use_g83_cov and not is_bf_heavy_bro and p_bros <= len(active_e) + 2)
                    ):
                        tanks = [
                            a for a in b.actors
                            if a.alive and a.side == 0 and (
                                a.has_shield or a.is_lich or (use_g83_cov and not a.is_armed_ranged and "perk.battle_forged" in a.perks and a.body_armor_max >= 210)
                            )
                        ]
                        if tanks:
                            tank_front_d = min(min(b.tile_dist(tk.tile, e.tile) for e in active_e) for tk in tanks)
                            my_cur_d = min(b.tile_dist(actor.tile, e.tile) for e in active_e)
                            if use_g83_cov and my_cur_d <= tank_front_d and my_cur_d <= 5:
                                fl_cov_sync = self._assess_frontline_state(b)
                                if fl_cov_sync["e_proj"] <= fl_cov_sync["p_proj"] + 2.0:
                                    unacted_tk = any(not tk.is_turn_done and not tk.wait_spent and tk.ap >= 4 for tk in tanks)
                                    if unacted_tk and not actor.wait_spent and "perk.rf_decisive" not in actor.perks:
                                        return "WAIT"
                                    if my_cur_d <= 4:
                                        return "END"
                            elif my_cur_d <= tank_front_d and my_cur_d <= 4:
                                return "END"

                is_unshielded_dps = not actor.has_shield and not actor.is_summon and not actor.is_lich
                allow_prot = (not is_unshielded_dps) if self.p["fix_remove_dps_protect"] >= 0.5 else True
                max_zoc = int(round(self.p["dps_max_safe_zoc"])) if (is_unshielded_dps and actor.hp_pct < 0.85) else 6
                if self.p.get("morale_regime_v2", 0.0) >= 0.5 and is_unshielded_dps:
                    reg_mv, _, _, _ = self._assess_morale_regime(b)
                    if actor.morale == MORALE_BREAKING and reg_mv != "CRUSHING":
                        max_zoc = 1
                    elif reg_mv == "CRUSHING" and actor.hp_pct >= 0.70:
                        max_zoc = max(max_zoc, 3)
                # Gen 75 (`g75_wounded_no_suicide_dive`): Critically wounded unshielded 2-tile polearm at zoc==0 NEVER steps into dz>=1!
                wnd_m = float(self.p.get("g75_wounded_no_suicide_dive", 0.0))
                if (
                    wnd_m >= 0.5
                    and is_unshielded_dps
                    and "undead" not in actor.flags
                    and my_zoc == 0
                    and actor.ideal_range >= 2
                ):
                    bf_safe = "perk.battle_forged" in actor.perks and actor.body_armor >= 100
                    pole_thr = 0.40 if (wnd_m >= 2.5 and actor.body_armor <= 50) else 0.30
                    if (not bf_safe and actor.hp_pct <= pole_thr) or actor.hp <= 15:
                        max_zoc = 0
                flank_ov = None
                if self.p["fix_role_agent_props"] >= 0.5 and is_unshielded_dps:
                    flank_ov = max(actor.flank_mult, self.p["flank_dps_mult"])

                mv = self._try_engage_melee(
                    b,
                    actor,
                    allow_protect=allow_prot,
                    max_safe_zoc=max_zoc,
                    polearm_step_bonus=self.p["polearm_step_hit_bonus"],
                    flank_override=flank_ov,
                )
                if mv:
                    return mv
            if my_zoc == 0 and "isChief" not in actor.flags:
                rm = self._try_roam(b, actor)
                if rm:
                    return rm
            elif my_zoc == 0 and "isChief" in actor.flags:
                # Chief stays behind allied brothers when 0 enemies are visible
                rm_c = self._try_roam(b, actor) if not any(a.alive and a.side == 0 and a.uid != actor.uid for a in b.actors) else False
                if rm_c:
                    return rm_c

        # 12. Recover (Reforged: requires `actives.recover`, no move/skill yet this turn)
        zar_m = float(self.p.get("g75_zero_action_recover", 0.0))
        rec_step12_thresh = 24.0 if (0.5 <= zar_m < 3.5) else (actor.fat_max * 0.72)
        if actor.uses_fatigue() and actor.ap >= actor.ap_max and actor.tiles_moved_this_turn == 0 and not actor.used_skill_this_turn and "actives.recover" in actor.skills and actor.fat >= rec_step12_thresh:
            if b.execute_recover(actor):
                return "END"

        # 12b. Gen 73 Deferred leftover-AP BreakFree (for casters/ranged/melee that acted first while rooted)
        if (
            self.p.get("g73_smart_break_free", 0.0) >= 0.5
            and actor.is_rooted
            and not actor.is_stunned
            and actor.ap >= 4
            and (not actor.uses_fatigue() or actor.fat + 15 <= actor.fat_max)
        ):
            return super().step_turn(b, actor)

        # 13. End-of-turn Smart `actives.adrenaline` (`hooks_movement_and_stance.nut:577-665` 1:1 parity!)
        if self.p.get("g64_anti_adrenaline_sync", 0.0) >= 0.5 and self._try_smart_player_adrenaline(b, actor, my_zoc):
            return True

        # 13b. Gen 76 (`g76_berserk_postkill_survival`): Legal Reforged post-Berserk +4 AP survival follow-up!
        if (
            self.p.get("g76_berserk_postkill_survival", 0.0) >= 0.5
            and actor.berserk_spent_this_turn
            and (my_zoc >= 1 or actor.hp_pct < 0.72)
        ):
            ind_sk = actor.skills.get("actives.indomitable")
            if ind_sk is not None and "effects.indomitable" not in actor.effects:
                ok_i, _, _ = self._can_afford(b, actor, ind_sk)
                if ok_i:
                    self._consume_skill_cost_and_ammo(b, actor, ind_sk)
                    actor.effects.add("effects.indomitable")
                    return True
            sw_sk76 = actor.skills.get("actives.shieldwall")
            if actor.has_shield and sw_sk76 is not None and "effects.shieldwall" not in actor.effects:
                ok_s, _, _ = self._can_afford(b, actor, sw_sk76)
                if ok_s:
                    self._consume_skill_cost_and_ammo(b, actor, sw_sk76)
                    actor.effects.add("effects.shieldwall")
                    b.stats["p_sw"] += 1
                    return True
            adr_sk76 = actor.skills.get("actives.adrenaline")
            if adr_sk76 is not None and "effects.adrenaline" not in actor.effects and "undead" not in actor.flags:
                ok_a, _, fc_a = self._can_afford(b, actor, adr_sk76)
                if ok_a and (actor.fat_max - actor.fat) >= fc_a + 18:
                    self._consume_skill_cost_and_ammo(b, actor, adr_sk76)
                    actor.effects.add("effects.adrenaline")
                    return True

        return "END"

    def _should_defer_break_free(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """Pure O(1) strictly public-observation gate deciding whether to defer `break_free` until after spells/attacks."""
        bf_m = float(self.p.get("g73_smart_break_free", 0.0))
        if bf_m < 0.5:
            return False
        # (A) Safe caster at zoc==0: cast spells first (Summon/Curse/CE/Weaken) before spending 4 AP on Shaman roots!
        if self._is_caster_role(actor) and my_zoc == 0:
            return True
        # (B) Safe ranged unit at zoc==0 with ammo and a visible shootable enemy in range: shoot first!
        if actor.is_armed_ranged and my_zoc == 0 and actor.main is not None and b.has_usable_ammo(actor):
            r_min = actor.main.r_min
            r_max = actor.main.r_max
            my_lvl = int(b.levels[actor.tile])
            for e in b.actors:
                if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING and not e.is_non_combatant:
                    d_e = b.tile_dist(actor.tile, e.tile)
                    if r_min <= d_e <= r_max + max(0, my_lvl - int(b.levels[e.tile])):
                        return True
        # (C) Engaged melee (`my_zoc >= 1`) with an attackable enemy right in reach
        if my_zoc >= 1 and not actor.is_armed_ranged:
            pri_sk = self._best_primary_attack_skill(actor)
            if pri_sk is not None:
                ok_p, ap_p, _ = self._can_afford(b, actor, pri_sk)
                if ok_p:
                    has_adj_tgt = False
                    can_kill_adj = False
                    best_th = 0
                    my_lvl = int(b.levels[actor.tile])
                    for e in b.actors:
                        if not e.alive or e.side == actor.side or e.is_non_combatant or e.morale == MORALE_FLEEING:
                            continue
                        d_e = b.tile_dist(actor.tile, e.tile)
                        if pri_sk.min_r <= d_e <= pri_sk.max_r and abs(my_lvl - int(b.levels[e.tile])) <= pri_sk.max_lvl:
                            has_adj_tgt = True
                            th_e = b.calc_hitchance(actor, e, pri_sk)
                            if th_e > best_th:
                                best_th = th_e
                            if th_e >= 45 and b.expected_damage_against(actor, e, pri_sk)[0] * 1.10 >= e.hp:
                                can_kill_adj = True
                                break
                    if has_adj_tgt:
                        is_ud = "undead" in actor.flags
                        low_def = actor.base_mdef <= 18
                        cannot_both = actor.ap < 4 + ap_p
                        if cannot_both and (is_ud or low_def or actor.effective_msk() < 65 or can_kill_adj):
                            return True
                        if bf_m >= 1.5 and (can_kill_adj or (is_ud and low_def)):
                            return True
                        if bf_m >= 2.5 and "effects.rooted" in actor.effects and "effects.net" not in actor.effects and best_th >= 50:
                            return True
        return False

    def _try_smart_player_adrenaline(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """Exact port of `hooks_movement_and_stance.nut:577-665` (`ai_adrenaline` smart gate for Autopilot units with `actives.adrenaline`)."""
        adr_sk = actor.skills.get("actives.adrenaline")
        if adr_sk is None or "effects.adrenaline" in actor.effects or "undead" in actor.flags or actor.is_armed_ranged or "isChief" in actor.flags:
            return False
        ok, _, fat_c = self._can_afford(b, actor, adr_sk)
        if not ok:
            return False
        avail_fat = actor.fat_max - actor.fat
        if avail_fat < fat_c + 24:
            return False
        foes = [
            e for e in b.actors
            if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
            and not e.is_armed_ranged and not e.is_stunned and e.cls not in ("ghost", "rf_banshee")
        ]
        if not foes:
            return False
        scan_d = 2 if my_zoc > 0 else 3
        my_next_ini = actor.stat_initiative() - float(fat_c) + min(float(actor.fat + fat_c), float(actor.fat_rec))
        melee_adj = 0
        faster_adj = 0
        heavy_faster_adj = 0
        faster_close = 0
        has_heavy_kill_or_elite = False
        for e in foes:
            d = b.tile_dist(actor.tile, e.tile)
            if d > scan_d:
                continue
            is_adj = d == 1 and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= 1
            if is_adj:
                melee_adj += 1
            e_next_ini = e.stat_initiative() + min(float(e.fat), float(e.fat_rec))
            foe_faster = (e_next_ini >= my_next_ini - 2.0) or ("effects.adrenaline" in e.effects)
            if foe_faster:
                is_heavy = (e.main is not None and e.main.is_2h) or "racial.champion" in e.effects or self._unit_offense_threat(e) >= 1.30
                faster_close += 1
                if is_adj or (d == 2 and e.ideal_range >= 2 and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= 1):
                    faster_adj += 1
                    if is_heavy:
                        heavy_faster_adj += 1
                if d <= 2 and (is_heavy or (e.hp_pct <= 0.50 and e.hp_max >= 85)):
                    has_heavy_kill_or_elite = True

        has_temp_inj = actor.injury_count > 0
        in_danger = my_zoc > 0 and (
            actor.hp_pct <= 0.55
            or (actor.body_armor <= 45 and actor.hp_pct <= 0.75)
            or (melee_adj >= 3 and (actor.hp_pct <= 0.78 or heavy_faster_adj >= 1))
        )
        should_cast = False
        if my_zoc <= 0:
            return False
        if faster_adj == 0 and faster_close == 0:
            should_cast = (in_danger and actor.hp_pct <= 0.50) or has_temp_inj
        elif faster_adj > 0 and (in_danger or has_temp_inj or (heavy_faster_adj > 0 and (actor.hp_pct <= 0.78 or avail_fat >= fat_c + 22))):
            should_cast = True

        if not should_cast:
            return False
        if b.trace_actions and b.round <= 4:
            b.record_trace(actor, "skill", adr_sk.id, actor.tile)
        self._consume_skill_cost_and_ammo(b, actor, adr_sk)
        actor.effects.add("effects.adrenaline")
        return True

    def _try_reach2_safe_pre_surround(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """Gen 70 (P4): Pure O(1) one-shot-safe 1-tile pre-surround step for 2-tile polearms when net hitchance strictly increases."""
        if (
            actor.side != 0
            or actor.is_summon
            or actor.is_lich
            or "isChief" in actor.flags
            or actor.is_armed_ranged
            or actor.has_shield
            or actor.ideal_range < 2
            or my_zoc > 0
            or actor.is_rooted
            or actor.tiles_moved_this_turn > 0
            or actor.hp_pct < 0.60
        ):
            return False
        pri_sk = self._best_primary_attack_skill(actor)
        if pri_sk is None or pri_sk.is_aoe or pri_sk.min_r > 1 or pri_sk.max_r < 2:
            return False
        # Strictly forbid unmastered close-quarters (-15 MSk at dist==1) polearm weapons
        if pri_sk.id in ("actives.rf_flail_pole", "actives.rf_lash_pole") and "perk.mastery.flail" not in actor.perks:
            return False
        if pri_sk.id == "actives.rf_voulge_cleave" and "perk.mastery.cleaver" not in actor.perks:
            return False
        if pri_sk.id in ("actives.impale", "actives.strike", "actives.rupture", "actives.reap", "actives.rf_gouge") and "perk.mastery.polearm" not in actor.perks:
            return False

        # Never ruin an immediate zero-FF multi-target Reap from current tile
        reap_sk = actor.skills.get("actives.reap")
        if reap_sk is not None:
            ok_rp, _, _ = self._can_afford(b, actor, reap_sk)
            if ok_rp:
                for e_rp in b.actors:
                    if e_rp.alive and not e_rp.is_non_combatant and e_rp.side != actor.side and b.tile_dist(actor.tile, e_rp.tile) == 2:
                        if abs(int(b.levels[actor.tile]) - int(b.levels[e_rp.tile])) <= reap_sk.max_lvl:
                            aoe_ts = b.get_aoe_tiles(actor.tile, e_rp.tile, reap_sk.id)
                            h_e = 0
                            h_a = 0
                            for at in aoe_ts:
                                oid = b.occ_actor[at]
                                if oid >= 0 and oid != actor.uid and b.actors[oid].alive:
                                    if b.actors[oid].side == actor.side:
                                        h_a += 1
                                    else:
                                        h_e += 1
                            if h_e >= 2 and h_a == 0:
                                return False

        enemies = [
            e for e in b.actors
            if e.alive and not e.is_non_combatant and e.side != actor.side
        ]
        if not enemies:
            return False
        active_e = [e for e in enemies if e.morale != MORALE_FLEEING]
        p5_mode = self.p.get("g70_reach2_safe_pre_surround", 0.0)
        fl_st = self._assess_frontline_state(b)
        is_endgame_or_crush = (fl_st["reg"] == "CRUSHING") or len(active_e) <= (6 if p5_mode >= 1.5 else 5)

        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        base_ap, _ = b.effective_skill_cost(actor, pri_sk)
        n_here = actor.ap // max(1, base_ap)
        if n_here <= 0:
            return False

        my_t = actor.tile
        my_lvl = int(b.levels[my_t])
        move_costs = actor.move_ap_costs()
        msk_eff = actor.effective_msk()
        surv_buf = float(actor.hp) + 0.60 * float(actor.body_armor)

        best_dest = -1
        best_sc = 0.0
        best_step_ap = 0
        best_step_fat = 0

        for e in enemies:
            if b.tile_dist(my_t, e.tile) != 2:
                continue
            e_lvl = int(b.levels[e.tile])
            if abs(my_lvl - e_lvl) > pri_sk.max_lvl:
                continue
            if "effects.spearwall" in e.effects or "effects.riposte" in e.effects:
                continue

            # Precompute O(1) surround and reach-unlock parameters for target `e`
            adj_a_on_e = 0
            for d_e in range(6):
                nb_e = b.neighbors[e.tile, d_e]
                if nb_e >= 0 and b.occ_actor[nb_e] >= 0 and abs(int(b.levels[nb_e]) - e_lvl) <= 1:
                    oa = b.actors[b.occ_actor[nb_e]]
                    if oa.alive and oa.side == actor.side and oa.uid != actor.uid:
                        adj_a_on_e += 1
            surr_gain = (
                max(0, int(round(actor.surr_bonus - e.surr_def)))
                if (adj_a_on_e >= 1 and "perk.underdog" not in e.perks)
                else 0
            )
            reach_unlock = 0
            if actor.aff_reach and e.aff_reach:
                reach_blocked_here = False
                for d_r in range(6):
                    nb_r = b.neighbors[my_t, d_r]
                    if nb_r >= 0 and b.tile_dist(nb_r, e.tile) == 1 and b.occ_actor[nb_r] >= 0:
                        reach_blocked_here = True
                        break
                if reach_blocked_here:
                    rdiff = actor.effective_reach() - e.effective_reach()
                    if rdiff > 0:
                        rdiff = max(0, rdiff - e.def_ri)
                        if rdiff > 0:
                            r_bon = 0
                            for i_r in range(rdiff):
                                r_bon += max(1, 5 - i_r)
                            reach_unlock = r_bon + rdiff * actor.bonus_ra

            lvl_here = 10 if my_lvl > e_lvl else (-10 * (e_lvl - my_lvl) if e_lvl > my_lvl else 0)
            e_max_dmg = (float(e.main.dmg_max) if e.main is not None else 45.0) * (
                1.25 if (e.main is not None and e.main.is_2h and not e.is_armed_ranged) else 1.0
            ) * (1.20 if "racial.champion" in e.effects else 1.0)

            for d_m in range(6):
                dest = int(b.neighbors[my_t, d_m])
                if dest < 0 or b.occ_actor[dest] >= 0 or b.static_blocked[dest] == 1:
                    continue
                if b.tile_dist(dest, e.tile) != 1 or b.bad_terrain[dest] or b.hazard_turns[dest] > 0:
                    continue
                d_lvl = int(b.levels[dest])
                if d_lvl < my_lvl or abs(d_lvl - my_lvl) > actor.max_trav_lvl or abs(d_lvl - e_lvl) > pri_sk.max_lvl:
                    continue
                step_ap = int(move_costs[b.tile_types[dest]]) + max(0, d_lvl - my_lvl) * actor.lvl_ap
                step_fat = int(actor.fat_costs[b.tile_types[dest]]) + max(0, d_lvl - my_lvl) * actor.lvl_fat
                if step_ap > actor.ap or step_fat > avail_fat:
                    continue
                eff_ap, eff_fat = b.effective_skill_cost(actor, pri_sk, add_tiles=1, dest_tile=dest)
                if actor.ap - step_ap < eff_ap or avail_fat - step_fat < eff_fat:
                    continue
                if ((actor.ap - step_ap) // max(1, eff_ap)) < n_here:
                    continue

                dz = b.zoc_count_at(dest, actor.side)
                if dz > 1:
                    continue
                if dz == 1:
                    e_pinned_ok = (p5_mode >= 1.5) and (b.zoc_count_at(e.tile, e.side) > 0)
                    if not (is_endgame_or_crush or e_pinned_ok):
                        continue
                    if "actives.throw_dirt" in e.skills:
                        continue
                    # Verify the sole ZoC holder is `e` itself and check one-shot survival
                    only_e_zoc = True
                    for d_z in range(6):
                        nb_z = b.neighbors[dest, d_z]
                        if nb_z >= 0 and b.occ_actor[nb_z] >= 0 and abs(int(b.levels[nb_z]) - d_lvl) <= 1:
                            oz = b.actors[b.occ_actor[nb_z]]
                            if oz.alive and oz.side != actor.side and oz.uid != e.uid and b.actor_has_zoc[oz.uid]:
                                only_e_zoc = False
                                break
                    if not only_e_zoc:
                        continue
                    surv_mult_req = 1.50 if p5_mode >= 1.5 else 1.75
                    hp_mult_req = 0.65 if p5_mode >= 1.5 else 0.80
                    if surv_buf < e_max_dmg * surv_mult_req or float(actor.hp) < e_max_dmg * hp_mult_req:
                        continue
                    # Do not walk next to an unengaged third-party melee enemy within 2 hexes of `dest`
                    if any(
                        oe.uid != e.uid and not oe.is_armed_ranged and not oe.is_stunned
                        and b.zoc_count_at(oe.tile, oe.side) == 0 and b.tile_dist(dest, oe.tile) <= 2
                        for oe in active_e
                    ):
                        continue

                lvl_dest = 10 if d_lvl > e_lvl else (-10 * (e_lvl - d_lvl) if e_lvl > d_lvl else 0)
                lvl_delta = lvl_dest - lvl_here
                adj_malus = int(round(msk_eff * 0.10)) if dz > 0 else 0
                net_hit_delta = lvl_delta + surr_gain + reach_unlock - adj_malus
                if net_hit_delta <= 0:
                    continue

                adj_a_dest = 0
                for d_a in range(6):
                    nb_a = b.neighbors[dest, d_a]
                    if nb_a >= 0 and b.occ_actor[nb_a] >= 0 and b.actors[b.occ_actor[nb_a]].side == actor.side and b.actors[b.occ_actor[nb_a]].uid != actor.uid:
                        adj_a_dest += 1
                sc = float(net_hit_delta) * 2.0 + (3.0 if dz == 0 else 0.0) + min(2, adj_a_dest) * 1.5 - float(step_ap) * 0.5
                if sc > best_sc:
                    best_sc = sc
                    best_dest = dest
                    best_step_ap = step_ap
                    best_step_fat = step_fat

        if best_dest >= 0:
            b.move_actor_along_path(actor, best_dest, best_step_ap, best_step_fat, 1)
            return True
        return False

    def _try_ranged_safe_move_then_shoot(self, b: HeadlessBattle, actor: ActorState) -> bool:
        """Gen 70 (P2): Pure O(1) zero-shot-loss safe 1-tile step before shooting for ranged units."""
        p2_mode = self.p.get("g70_ranged_move_then_shoot", 0.0)
        w = actor.main
        if (
            actor.side != 0
            or actor.is_summon
            or w is None
            or not actor.is_armed_ranged
            or actor.is_rooted
            or actor.tiles_moved_this_turn > 0
            or not b.has_usable_ammo(actor)
        ):
            return False
        if (w.is_xbow or w.is_firearm) and not w.is_loaded:
            return False
        if (4.5 <= p2_mode < 5.5 and b.round > 18) or (p2_mode >= 5.5 and b.round >= 25):
            return False
        if b.zoc_count_at(actor.tile, actor.side) > 0:
            return False

        # Respect FALLBACK_REAR opening high-ground discipline
        if b.round <= 2 and self._get_opening_terrain_plan(b).get("mode", "NONE") == "FALLBACK_REAR":
            return False

        enemies = [
            e for e in b.actors
            if e.alive and not e.is_non_combatant and e.side != actor.side
            and e.morale != MORALE_FLEEING and b.is_visible_to_player(e)
        ]
        if not enemies:
            return False
        shoot_targets = [e for e in enemies if e.cls not in ("ghost", "rf_banshee") and "ghost" not in e.flags]
        if not shoot_targets:
            return False

        melee_foes = [e for e in enemies if not e.is_armed_ranged and not e.is_stunned]
        my_t = actor.tile
        my_lvl = int(b.levels[my_t])
        cur_min_melee = min((b.tile_dist(my_t, e.tile) for e in melee_foes), default=99)
        if cur_min_melee < 4:
            return False

        # Identify affordable ranged attack skills from current tile
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        rng_sks = [
            sk for sk in actor.skills.values()
            if sk.is_atk and sk.is_ranged and sk.id != "actives.fire_handgonne"
            and actor.ap >= sk.ap and avail_fat >= sk.fat
        ]
        if not rng_sks:
            return False

        # Check which targets are currently shootable from `my_t` and find the max action economy from `my_t`
        has_ttr = "perk.rf_through_the_ranks" in actor.perks
        has_aim_eff = "effects.rf_take_aim" in actor.effects and w.is_xbow
        here_shots: List[Tuple[ActorState, SkillState, int, int]] = []  # (e, sk, dist, blocked)
        has_quick_here = False
        min_shot_ap_here = 99
        min_shot_fat_here = 99
        for e in shoot_targets:
            d0 = b.tile_dist(my_t, e.tile)
            if not has_line_of_sight(
                my_t, e.tile, b.eff_vision(my_t, e.tile, actor.vision),
                b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup
            ):
                continue
            for sk in rng_sks:
                no_elev = sk.id in ("actives.shoot_stake", "actives.fire_handgonne")
                lvl_adv = 0 if no_elev else (max(0, my_lvl - int(b.levels[e.tile])) if sk.max_r >= 4 else 0)
                if sk.min_r <= d0 <= sk.max_r + lvl_adv:
                    blks = get_ranged_blocked_actors(
                        my_t, e.tile, actor.uid, e.uid,
                        b.dist_mat, b.pos_x, b.pos_y, b.levels, b.occ_actor, b.grid_lookup
                    )
                    blk_flag = 0 if (len(blks) == 0 or has_aim_eff or has_ttr) else 1
                    here_shots.append((e, sk, d0, blk_flag))
                    if sk.ap <= 4:
                        has_quick_here = True
                    if sk.ap < min_shot_ap_here:
                        min_shot_ap_here = sk.ap
                    if sk.fat < min_shot_fat_here:
                        min_shot_fat_here = sk.fat
        if not here_shots:
            # Nothing shootable from current tile: let normal `_try_engage_ranged` handle full approach
            return False

        # Action-economy budget: NEVER lose a shot or same-turn Crossbow reload!
        if w.is_xbow:
            rl_sk = actor.skills.get("actives.reload_bolt")
            rl_ap = rl_sk.ap if rl_sk is not None else 4
            rl_fat = rl_sk.fat if rl_sk is not None else 15
            sh_ap = min_shot_ap_here if min_shot_ap_here < 99 else 3
            if actor.ap >= sh_ap + rl_ap:
                req_ap_after = sh_ap + rl_ap  # Must preserve shoot + reload (7 AP)!
                req_fat_after = min_shot_fat_here + rl_fat
            else:
                req_ap_after = sh_ap
                req_fat_after = min_shot_fat_here
        elif w.is_firearm:
            req_ap_after = min_shot_ap_here
            req_fat_after = min_shot_fat_here
        else:
            # Bow / Throwing / Sling
            if has_quick_here and actor.ap >= min_shot_ap_here * 2:
                # Currently can shoot TWICE (`8 AP`): require `ap_after >= 8` (zero shot loss!), except throwing d=4->3 trade in P2v5/P2v5_r25
                if ((1.5 <= p2_mode < 3.5) or p2_mode >= 5.5) and w.is_throw and all(d0 >= 4 for _, _, d0, _ in here_shots):
                    req_ap_after = min_shot_ap_here
                    req_fat_after = min_shot_fat_here
                else:
                    req_ap_after = min_shot_ap_here * 2
                    req_fat_after = min_shot_fat_here * 2
            else:
                # Only 1 shot possible from here (e.g. Aimed Shot at dist 7 for 7 AP, or ap in [6,7]): keep 1 full shot!
                req_ap_after = min_shot_ap_here
                req_fat_after = min_shot_fat_here

        max_step_ap = actor.ap - req_ap_after
        if max_step_ap < 2:
            return False

        # Compute our frontline minimum melee distance so ranged units NEVER step ahead of our melee screen!
        front_allies = [
            a for a in b.actors
            if a.alive and a.side == actor.side and a.uid != actor.uid
            and not a.is_armed_ranged and "isChief" not in a.flags
        ]
        front_min_melee = (
            min((b.tile_dist(a.tile, e.tile) for a in front_allies for e in melee_foes), default=99)
            if (front_allies and melee_foes)
            else 99
        )
        fl_st_p2 = self._assess_frontline_state(b)
        e_shooters_p2 = [
            e for e in enemies
            if e.is_armed_ranged and b.has_usable_ammo(e) and b.zoc_count_at(e.tile, e.side) == 0
        ]
        cur_min_arch = min((b.tile_dist(my_t, es.tile) for es in e_shooters_p2), default=99)
        cur_has_rcov = (
            any(self._has_ranged_cover_against(b, my_t, actor, es.tile) for es in e_shooters_p2)
            if e_shooters_p2
            else True
        )
        per_tile_val = 15.0 if w.is_throw else (3.0 if w.is_xbow else (4.0 if has_quick_here else 2.5))
        outer_r_thresh = 4 if w.is_throw else max(6, w.r_max)
        fat_headroom = 24 if actor.uses_fatigue() else 0

        # Best baseline target from `my_t` (pure O(1) priority: non-blocked > closer > fragile/low-HP)
        best_here_key = (-999.0, 99)
        anchor_e: Optional[ActorState] = None
        anchor_sk: Optional[SkillState] = None
        anchor_d0 = 99
        anchor_blk0 = 0
        for e, sk, d0, blk0 in here_shots:
            k_val = (0.0 if blk0 == 0 else -18.0) - float(d0) * per_tile_val + (10.0 if my_lvl > int(b.levels[e.tile]) else 0.0) + (8.0 if e.hp_pct <= 0.50 else 0.0)
            if k_val > best_here_key[0]:
                best_here_key = (k_val, d0)
                anchor_e = e
                anchor_sk = sk
                anchor_d0 = d0
                anchor_blk0 = blk0
        if anchor_e is None or anchor_sk is None:
            return False

        # Never step if already at comfortable range with clean LoS on flat/high ground and no climb/clear opportunity
        need_range_close = (anchor_d0 >= outer_r_thresh) or (w.is_bow and not has_quick_here and anchor_d0 >= 7)

        move_costs = actor.move_ap_costs()
        best_dest = -1
        best_gain = 0.0
        best_ap_c = 0
        best_fat_c = 0

        for d_dir in range(6):
            dest = int(b.neighbors[my_t, d_dir])
            if dest < 0 or b.occ_actor[dest] >= 0 or b.static_blocked[dest] == 1:
                continue
            if b.bad_terrain[dest] or b.hazard_turns[dest] > 0 or b.zoc_count_at(dest, actor.side) > 0:
                continue
            d_lvl = int(b.levels[dest])
            # NEVER step down off high ground!
            if d_lvl < my_lvl or abs(d_lvl - my_lvl) > actor.max_trav_lvl:
                continue
            step_ap = int(move_costs[b.tile_types[dest]]) + max(0, d_lvl - my_lvl) * actor.lvl_ap
            step_fat = int(actor.fat_costs[b.tile_types[dest]]) + max(0, d_lvl - my_lvl) * actor.lvl_fat
            if step_ap > max_step_ap or step_fat + req_fat_after + fat_headroom > avail_fat:
                continue

            # Hard melee safety distance (`>= 4` from melee, `>= 5` from unengaged chargers/polearms)
            new_min_melee = min((b.tile_dist(dest, e.tile) for e in melee_foes), default=99)
            if new_min_melee < 4:
                continue
            if any(
                (e.ideal_range >= 2 or "actives.charge" in e.skills)
                and b.zoc_count_at(e.tile, e.side) == 0
                and b.tile_dist(dest, e.tile) < 5
                for e in melee_foes
            ):
                continue
            if min(b.tile_dist(dest, e.tile) for e in enemies) < (2 if w.is_throw else 3):
                continue
            # Do not protrude ahead of melee frontline (unless climbing onto a hill)
            if front_min_melee < 99 and new_min_melee < front_min_melee and d_lvl <= my_lvl:
                continue
            # Require allied cohesion so ranged units never isolate themselves on an unscreened wing tile
            if front_allies:
                near_a1 = sum(1 for al in front_allies if b.tile_dist(dest, al.tile) <= 1)
                near_a2 = sum(1 for al in front_allies if b.tile_dist(dest, al.tile) <= 2)
                if near_a1 == 0 and near_a2 < 2 and d_lvl <= my_lvl:
                    continue
            # In R1-R2 HoldLine, only step if climbing high ground or clearing cover (preserve HoldLine spacing!)
            if b.round <= 2 and fl_st_p2["hold_line"] and d_lvl <= my_lvl and anchor_blk0 == 0:
                continue

            # Enemy ranged-volley & cover safety guard: NEVER step out of ranged cover or into heavy sniper fire (`Goblin22` / `Noble17`)!
            if e_shooters_p2:
                new_min_arch = min(b.tile_dist(dest, es.tile) for es in e_shooters_p2)
                new_has_rcov = any(self._has_ranged_cover_against(b, dest, actor, es.tile) for es in e_shooters_p2)
                if cur_has_rcov and not new_has_rcov and d_lvl <= my_lvl and new_min_arch <= (9 if p2_mode >= 2.5 else 8):
                    continue
                arch_danger_r = (9 if fl_st_p2["e_proj"] >= 8.0 else 7) if p2_mode >= 2.5 else 7
                if fl_st_p2["e_proj"] >= 4.0 and new_min_arch < cur_min_arch and new_min_arch <= arch_danger_r and d_lvl <= my_lvl:
                    if not (anchor_blk0 > 0 and new_has_rcov and fl_st_p2["e_proj"] < 8.0):
                        continue

            # Evaluate pure O(1) shot gain against `anchor_e`
            d_new = b.tile_dist(dest, anchor_e.tile)
            if 4.5 <= p2_mode < 5.5 and d_new > anchor_d0:
                continue
            no_elev = anchor_sk.id in ("actives.shoot_stake", "actives.fire_handgonne")
            lvl_adv_new = 0 if no_elev else (max(0, d_lvl - int(b.levels[anchor_e.tile])) if anchor_sk.max_r >= 4 else 0)
            if d_new < anchor_sk.min_r or d_new > anchor_sk.max_r + lvl_adv_new:
                continue
            if not has_line_of_sight(
                dest, anchor_e.tile, b.eff_vision(dest, anchor_e.tile, actor.vision),
                b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup
            ):
                continue
            blks_new = get_ranged_blocked_actors(
                dest, anchor_e.tile, actor.uid, anchor_e.uid,
                b.dist_mat, b.pos_x, b.pos_y, b.levels, b.occ_actor, b.grid_lookup
            )
            blk_new = 0 if (len(blks_new) == 0 or has_aim_eff or has_ttr) else 1
            if blk_new > anchor_blk0:
                continue

            climbs_hill = d_lvl > my_lvl
            clears_cover = anchor_blk0 > 0 and blk_new == 0
            closes_outer = need_range_close and d_new < anchor_d0
            if w.is_xbow:
                # Heavy Crossbowmen only spend step fatigue for high ground (+10%) or clearing an ally blocker (+18%),
                # never for a tiny +3% flat creep! In mode 2, skip flat cover-clear under heavy enemy ranged (`>= 4.0`).
                if not (climbs_hill or (clears_cover and (p2_mode < 1.5 or fl_st_p2["e_proj"] < 4.0))):
                    continue
            elif not (climbs_hill or clears_cover or closes_outer):
                continue

            dist_gain = float(anchor_d0 - d_new) * per_tile_val
            elev_gain = 10.0 if climbs_hill else 0.0
            cover_gain = 18.0 if clears_cover else 0.0
            sweet_gain = 12.0 if (w.is_throw and anchor_d0 >= 4 and d_new <= 3) else 0.0
            tot_gain = dist_gain + elev_gain + cover_gain + sweet_gain
            if tot_gain < (10.0 if w.is_xbow else 2.5):
                continue
            sc = tot_gain + (d_lvl - my_lvl) * 4.0 - float(step_ap) * 0.5
            if sc > best_gain:
                best_gain = sc
                best_dest = dest
                best_ap_c = step_ap
                best_fat_c = step_fat

        if best_dest >= 0:
            b.move_actor_along_path(actor, best_dest, best_ap_c, best_fat_c, 1)
            return True
        return False


class CrownJewelsAutopilotPolicy(
    CombatEVAndRolloutMixin,
    NecroMentorMixin,
    WaitAndTerrainMixin,
    UndeadFormationMixin,
    VanillaReforgedPolicy,
):
    """Streamlined Player Autopilot Policy: Vanilla+Reforged Backbone + Proven Crown Jewels."""

    pass


_vanilla_backbone.CrownJewelsAutopilotPolicy = CrownJewelsAutopilotPolicy
_vanilla_engagement.CrownJewelsAutopilotPolicy = CrownJewelsAutopilotPolicy
