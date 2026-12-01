"""22-Ply Soft-Kill Micro-Rollout, Counterfactual Focus Multipliers, Shieldwall EV and Main Turn Dispatch."""

from __future__ import annotations

import math
from typing import Dict, List, Optional, Set, Tuple

import numpy as np

from ..engine import (
    MORALE_BREAKING,
    MORALE_CONFIDENT,
    MORALE_FLEEING,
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
from .params import DEFAULT_CROWN_PARAMS, NEUTRAL_CROWN_DEFAULTS, POLICY_SCHEMA_VERSION
from .undead_formation import UndeadFormationMixin
from .vanilla_engagement import VanillaReforgedPolicy
from .wait_and_terrain import WaitAndTerrainMixin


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

        order = self._build_22ply_rollout_order(b, root.uid, max_plies=22)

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
        if self.p.get("focus_cracked_armor", 0.0) >= 0.5 and target.morale != MORALE_FLEEING:
            # Concentrate fire on enemies whose body armor is stripped/cracked (`<= 55` from `> 50` max)
            if target.body_armor_max > 50 and target.body_armor <= 55:
                base_v *= 1.24
            # Pre-emptive turn denial: bonus for killing or hitting an enemy BEFORE they act this round!
            if not target.is_turn_done and target.ap >= 4 and not target.is_stunned:
                base_v *= 1.22 if likely_kill else 1.08
            # Weapon-to-armor synergy: Hammers/Maces/Crossbows crack heavy plate; Cleavers/Swords/Bows shred cracked/light armor!
            if actor.main is not None and not likely_kill:
                wt = actor.main.wep_types
                if actor.main.is_bow:
                    if target.body_armor <= 90:
                        base_v *= 1.28
                    elif target.body_armor >= 180:
                        base_v *= 0.72
                elif not actor.main.is_ranged:
                    if "Hammer" in wt or "Mace" in wt:
                        if target.body_armor >= 150:
                            base_v *= 1.16
                    elif "Cleaver" in wt or "Sword" in wt or "Spear" in wt:
                        if target.body_armor <= 60:
                            base_v *= 1.20
                        elif target.body_armor >= 185:
                            base_v *= 0.85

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
                    hp_eq = ehp + earm * (0.18 if (actor.body_armor + actor.head_armor) > 140 else 0.32)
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
        if hills_sw and not can_still_attack and uphill_melee >= 1 and ("undead" in actor.flags or actor.fat + sw.fat + 26 <= actor.fat_max):
            if inc_hp_saved * 1.25 >= (4.0 if "undead" in actor.flags else 6.5):
                return True

        # Free leftover-AP Shieldwall (`!can_still_attack`, zero attack sacrifice!) when explicitly enabled
        if free_leftover and not can_still_attack and threat_cnt >= 1 and ("undead" in actor.flags or actor.fat + sw.fat + 22 <= actor.fat_max):
            if inc_hp_saved >= (3.5 if "undead" in actor.flags else 6.5):
                return True

        # Gen 52 heavy-bruiser guard when sacrificing an attack (`can_still_attack` or `sw_free_leftover_ap == 0`)
        if actor.hp_max >= 150 and inc_hp_saved < 18.0:
            return False

        if self.p.get("morale_regime_v2", 0.0) >= 0.5:
            reg_sw, _, _, ally_frag_sw = self._assess_morale_regime(b)
            if reg_sw == "CRUSHING" and actor.hp_pct >= 0.50 and my_zoc <= 2:
                return False
            if reg_sw == "PRESSURE" and "undead" not in actor.flags and (ally_frag_sw >= 0.28 or (b.oath == 0 and actor.hp_pct < 0.75)):
                return (inc_hp_saved * (1.0 + max(0.0, (0.65 - actor.hp_pct) * 2.2))) >= max(6.5, out_hp_ev * self.p["sw_ev_threshold"] * 0.88)

        surv_mult = 1.0 + max(0.0, (0.65 - actor.hp_pct) * 2.2)
        return (inc_hp_saved * surv_mult) >= max(7.5, out_hp_ev * self.p["sw_ev_threshold"])

    # ------------------------------------------------------------------
    # Main Turn Step (`CrownJewelsAutopilotPolicy.step_turn`)
    # ------------------------------------------------------------------
    def step_turn(self, b: HeadlessBattle, actor: ActorState):
        if not actor.alive or actor.ap < 2:
            return "END"
        with b.public_decision_mask():
            return self._step_turn_public(b, actor)

    def _step_turn_public(self, b: HeadlessBattle, actor: ActorState):
        if not actor.alive or actor.ap < 2:
            return "END"

        is_beast_pet = actor.side == 0 and "undead" not in actor.flags and not actor.is_lich and (
            actor.faction == 2 or any(w in actor.cls for w in ("warhound", "direwolf", "dreadwolf"))
        )
        if is_beast_pet:
            return super().step_turn(b, actor)
        if actor.side == 0 and actor.faction == 2 and (actor.is_lich or "undead" in actor.flags) and self.p.get("pale_formation_parity", 1.0) >= 0.5:
            return self.step_pale_animal_or_lich(b, actor)

        use_g63_hold = self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5
        if use_g63_hold and b.round <= 2 and actor.ranged_bait_stepped_round != b.round:
            op_res = self._try_opening_terrain_step(b, actor)
            if op_res:
                return op_res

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

        # 1. BreakFree
        if actor.is_rooted and actor.ap >= 4 and ("undead" in actor.flags or actor.fat + 15 <= actor.fat_max):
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
            # Reforged Hybrid Ranged <-> Throwing: swap unloaded Crossbow to Javelin within 2..3 Mastery range (never inflated 4..7 range)!
            throw_max_sweet = 3
            close_throw_tgt = any(
                e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                and "skeleton" not in e.flags
                and 2 <= b.tile_dist(actor.tile, e.tile) <= throw_max_sweet
                and has_line_of_sight(actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
                for e in b.actors
            )
            if actor.main is not None and not actor.main.is_throw:
                # Holding Crossbow/Bow: once Crossbow is unloaded (after 3-AP shot!), 0-AP swap to Javelin for 2..3-tile burst!
                if close_throw_tgt and actor.ap >= 4 and (actor.fat_max - actor.fat) >= 12 and (actor.main.is_xbow and not actor.main.is_loaded):
                    for idx, bi in enumerate(actor.bag):
                        if bi.is_throw and bi.ammo > 0:
                            if b.swap_bag_weapon(actor, idx):
                                return True
            elif actor.main is not None and actor.main.is_throw and not close_throw_tgt:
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

        # 3b. Recover (`actives.recover`) when nearly stamina-locked at 9 AP and out of melee ZoC (`ai_recover`)
        if my_zoc == 0 and actor.ap >= 9 and "actives.recover" in actor.skills and "undead" not in actor.flags:
            if actor.fat >= max(45, actor.fat_max - 24):
                rec_sk = actor.skills["actives.recover"]
                if b.trace_actions and b.round <= 4:
                    b.record_trace(actor, "skill", rec_sk.id, actor.tile)
                actor.ap = 0
                actor.fat = int(actor.fat * 0.5)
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

        # 7. Smart Nets (including 0-AP bag net unbagging!)
        if self._try_throw_net(b, actor, my_zoc, allow_bag_unbag=bag_fix):
            return True

        # 7b. Scourge Corpse Shot (`actives.pale_corpse_shot`) seeding into dense enemy clusters!
        if self._try_corpse_shot(b, actor, my_zoc):
            return True

        # 8. Armor-Aware Counterfactual Shieldwall EV (`bgp_autopilot_frontline.nut:669-743`: pre-attack at `my_zoc >= 2` or `!can_combo_sw`!)
        prefer_riposte = "actives.riposte" in actor.skills and actor.base_msk >= 60 and actor.hp_pct >= 0.55
        if prefer_riposte and (my_zoc >= 3 or (my_zoc >= 2 and actor.hp_pct < 0.82)) and "effects.riposte" not in actor.effects:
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
        if actor.has_shield and my_zoc >= 1 and "actives.shieldwall" in actor.skills and "effects.shieldwall" not in actor.effects:
            sw = actor.skills["actives.shieldwall"]
            pri_sw_chk = self._best_primary_attack_skill(actor)
            avail_fat_sw = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
            can_combo_sw = (
                pri_sw_chk is not None
                and actor.ap >= pri_sw_chk.ap + sw.ap
                and avail_fat_sw >= pri_sw_chk.fat + sw.fat
            )
            if not prefer_riposte and (not can_combo_sw or my_zoc >= 2 or actor.hp_pct < 0.45) and self._should_use_shieldwall_ev(b, actor, my_zoc):
                if b.trace_actions and b.round <= 4:
                    b.record_trace(actor, "skill", sw.id, actor.tile)
                self._consume_skill_cost_and_ammo(b, actor, sw)
                actor.effects.add("effects.shieldwall")
                b.stats["p_sw"] += 1
                return True

        # 8a. Gen 63 (#2): Early Spearwall opener with local charger check (`bgp_autopilot_frontline.nut:566`):
        # Far-flank Orc Young never disable Spearwall against approaching Orc Warriors / Berserkers / Zombies!
        if (
            use_g63_hold
            and actor.has_shield
            and my_zoc == 0
            and b.round <= 3
            and "actives.spearwall" in actor.skills
            and "effects.spearwall" not in actor.effects
            and "effects.shieldwall" not in actor.effects
        ):
            fl_spw = self._assess_frontline_state(b)
            if fl_spw["e_proj"] < 3.0 and fl_spw["reg"] != "CRUSHING" and not fl_spw["backline_breach"]:
                spw_sk = actor.skills["actives.spearwall"]
                ok_spw, _, _ = self._can_afford(b, actor, spw_sk)
                avail_f_spw = 999 if "undead" in actor.flags else (actor.fat_max - actor.fat)
                if ok_spw and avail_f_spw >= spw_sk.fat + 24:
                    non_chg_3 = sum(
                        1 for e in fl_spw["active_e"]
                        if not e.is_armed_ranged and not e.is_stunned and "actives.charge" not in e.skills
                        and b.tile_dist(actor.tile, e.tile) <= 3
                    )
                    loc_chg_5 = sum(
                        1 for e in fl_spw["active_e"]
                        if "actives.charge" in e.skills and not e.is_stunned
                        and b.zoc_count_at(e.tile, e.side) == 0 and b.tile_dist(actor.tile, e.tile) <= 5
                    )
                    if non_chg_3 >= 2 and loc_chg_5 <= 1:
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
                    (b.tile_dist(actor.tile, e.tile) for e in b.actors if e.alive and e.side != actor.side and not e.is_armed_ranged and e.morale != MORALE_FLEEING),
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

        # 9. Immediate Ranged, Tactical Displacement, or Melee Attack (including Counterfactual Split Shield!) from current tile!
        if actor.is_armed_ranged:
            if my_zoc == 0 and self._try_ranged_attack_from_here(b, actor, allow_ff=False, respect_through_ranks=ttr_fix):
                return True
        else:
            if self._try_tactical_displacement(b, actor, my_zoc):
                return True
            if self._try_distract_skill(b, actor, my_zoc, pre_attack=True):
                return True
            if self._try_split_shield(b, actor, smart_ev=(self.p.get("split_shield_ev", 0.0) >= 0.5)):
                return True
            if self._try_melee_attack_from_here(b, actor, zero_ff_aoe=zero_ff):
                return True
            if self._try_passing_step(b, actor, my_zoc):
                return True
            if self._try_distract_skill(b, actor, my_zoc, pre_attack=False):
                return True

        # 10. Post-attack Armor-Aware Shieldwall / Riposte / Spearwall / Indomitable!
        prefer_rip_post = "actives.riposte" in actor.skills and actor.base_msk >= 60 and actor.hp_pct >= 0.55 and my_zoc >= 2
        if actor.has_shield and not prefer_rip_post and self._should_use_shieldwall_ev(b, actor, my_zoc):
            sw = actor.skills["actives.shieldwall"]
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", sw.id, actor.tile)
            self._consume_skill_cost_and_ammo(b, actor, sw)
            actor.effects.add("effects.shieldwall")
            b.stats["p_sw"] += 1
            return True
        if self._try_vanilla_defensive_stance(
            b, actor, my_zoc, pre_attack=False, skip_shieldwall=actor.has_shield, skip_spearwall=(actor.side == 0)
        ):
            return True

        # 10b. Gen 63 (#1-#6 & Locked Doctrine 1): Pure-melee HoldLine & First-Strike Discipline!
        if use_g63_hold and my_zoc == 0 and "isChief" not in actor.flags:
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
                            b.stats["p_sw"] += 1
                            return True
                    if not actor.is_armed_ranged:
                        return "END"

            if not actor.is_armed_ranged and not fl_st_h["backline_breach"]:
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
                            b.stats["p_sw"] += 1
                            return True
                    return "END"
                if fl_st_h["no_enemy_ranged"] and b.round <= 8 and not has_coh_strike:
                    if can_start_wait:
                        _, _, tot_b_n = self._inspect_pre_slot_turn_queue(b, actor)
                        if tot_b_n > 0 and "perk.rf_decisive" not in actor.perks:
                            return "WAIT"

        # 11. Movement: Vanilla + Reforged Backbone with Role Parity Fixes!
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
            else:
                if my_zoc > 0 and actor.ideal_range >= 2 and self._try_disengage(b, actor):
                    return True

                # Doctrine 1 R1 Phase-2 Advance / High-Ground Seize / Cohesive Advance (`bgp_autopilot_frontline.nut:106-124, 921-935`):
                enemies = [e for e in b.actors if e.alive and e.side != actor.side]
                if b.round == 1 and enemies:
                    p_rng = sum(a.effective_rsk() for a in b.actors if a.alive and a.side == 0 and a.is_armed_ranged)
                    e_rng = sum(e.effective_rsk() for e in enemies if e.is_armed_ranged)
                    min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
                    if e_rng > p_rng * 1.10 and min_ed >= 5:
                        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
                        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                            actor.tile, actor.side, actor.ap, avail_fat,
                            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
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

                # Outnumbered R1-R2 Cohesive Line Discipline (`outnum_tank_sync`):
                # Keep unshielded 1-tile melee from sprinting > 1 tile ahead of our Shieldbearer/Lich line before contact!
                if (
                    b.round <= 2
                    and self.p["outnum_tank_sync"] >= 0.5
                    and not actor.has_shield
                    and not actor.is_summon
                    and not actor.is_lich
                    and actor.ideal_range == 1
                    and enemies
                ):
                    active_e = [e for e in enemies if e.morale != MORALE_FLEEING] or enemies
                    p_bros = sum(1 for a in b.actors if a.alive and a.side == 0 and not a.is_summon and not a.is_lich)
                    engaged_any = any(a.alive and a.side == 0 and b.zoc_count_at(a.tile, 0) > 0 for a in b.actors)
                    if p_bros <= len(active_e) * 0.70 and not engaged_any:
                        tanks = [a for a in b.actors if a.alive and a.side == 0 and (a.has_shield or a.is_lich)]
                        if tanks:
                            tank_front_d = min(min(b.tile_dist(tk.tile, e.tile) for e in active_e) for tk in tanks)
                            my_cur_d = min(b.tile_dist(actor.tile, e.tile) for e in active_e)
                            if my_cur_d <= tank_front_d and my_cur_d <= 4:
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

        # 12. Recover
        if "undead" not in actor.flags and actor.ap >= 9 and actor.fat >= actor.fat_max * 0.72:
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", "actives.recover", actor.tile)
            actor.ap = 0
            actor.fat = int(actor.fat * 0.5)
            return "END"

        # 13. End-of-turn Smart `actives.adrenaline` (`hooks_movement_and_stance.nut:577-665` 1:1 parity!)
        if self.p.get("g64_anti_adrenaline_sync", 0.0) >= 0.5 and self._try_smart_player_adrenaline(b, actor, my_zoc):
            return True

        return "END"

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
