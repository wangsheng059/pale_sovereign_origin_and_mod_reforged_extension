"""Tactical AI Policies for the Headless Battle Brothers + Reforged Engine.

Provides:
1. `VanillaReforgedPolicy`: Faithful baseline port of Vanilla v1.5.2.2 + Reforged 0.9.3
   enemy AI (`military_melee_agent`, `military_ranged_agent`, `rf_military_fencer_agent`,
   `rf_military_sergeant_agent`, `zombie_agent`).
2. `CrownJewelsAutopilotPolicy(params)`: Streamlined player Autopilot policy built directly
   on top of the `VanillaReforgedPolicy` movement/weapon backbone, adding ONLY the proven
   Crown Jewels (5 Locked User Doctrines + 4 Vanilla/Reforged parity fixes + parameterized
   Ataraxos counterfactual EV priors for high-speed ablation and optimization).
"""

from __future__ import annotations

import math
from typing import Dict, List, Optional, Tuple

import numpy as np

from .engine import (
    MORALE_BREAKING,
    MORALE_CONFIDENT,
    MORALE_FLEEING,
    MORALE_WAVERING,
    UTILITY_ATTACK_IDS,
    ActorState,
    HeadlessBattle,
    ItemState,
    SkillState,
)
from .hex_numba import (
    compute_reachable_dijkstra,
    find_approach_path_dijkstra,
    get_ranged_blocked_actors,
    has_line_of_sight,
)


DEFAULT_CROWN_PARAMS: Dict[str, float] = {
    # Parity & Backbone switches (1.0 = enabled, 0.0 = disabled for ablation)
    "fix_through_the_ranks": 1.0,
    "fix_remove_dps_protect": 1.0,
    "fix_bag_hybrid_parity": 1.0,
    "fix_role_agent_props": 1.0,
    "zero_ff_aoe": 1.0,
    # Continuous Ataraxos soft multiplicative priors & EV thresholds
    "fleeing_mult": 0.08,
    "adj_breaking_mult": 0.40,
    "cascade_kill_bonus": 1.45,
    "squire_mult": 0.38,
    "cap_focus_weight": 0.35,
    "tank_shieldwall_deprio": 0.58,
    "sw_ev_threshold": 1.15,
    "r1_even_wait": 1.0,
    "ranged_hold_fire_lane": 1.0,
    "polearm_step_hit_bonus": 1.22,
    "flank_dps_mult": 1.65,
    "dps_max_safe_zoc": 2.0,
}


class VanillaReforgedPolicy:
    """Faithful port of Vanilla v1.5.2.2 + Reforged 0.9.3 tactical AI."""

    def __init__(self):
        pass

    # ------------------------------------------------------------------
    # Target Valuation (`behavior.nut` :: queryTargetValue)
    # ------------------------------------------------------------------
    def query_target_value(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        target: ActorState,
        sk: Optional[SkillState] = None,
        from_tile: Optional[int] = None,
    ) -> float:
        if not target.alive:
            return -9999.0

        use_sk = sk
        if use_sk is None:
            use_sk = self._best_primary_attack_skill(actor)
        if use_sk is None:
            to_hit = max(5, min(95, actor.effective_msk() - target.effective_mdef(b.adj_sw_allies(target))))
            exp_hp = max(5.0, (actor.dmg_min + actor.dmg_max) * 0.25)
            exp_arm = max(5.0, (actor.dmg_min + actor.dmg_max) * 0.50)
        else:
            to_hit = b.calc_hitchance(actor, target, use_sk, from_tile=from_tile)
            exp_hp, exp_arm = b.expected_damage_against(actor, target, use_sk)

        p_hit = to_hit / 100.0
        tot_arm = float(target.body_armor + target.head_armor)
        norm_denom = max(25.0, float(actor.dmg_min + actor.dmg_max))

        score = (
            p_hit * 0.65
            + ((exp_hp + exp_arm * 0.65) / norm_denom) * 0.45
            + min(1.0, 0.55 * (exp_hp / max(1.0, float(target.hp))) + 0.45 * (exp_arm / max(1.0, tot_arm))) * 0.45
            + max(0.0, 1.0 - target.brav / 100.0) * 0.15
            + max(0, MORALE_CONFIDENT - target.morale) * 0.08
        )

        # Finish-off multiplier (`TargetPriorityFinishOpponentMult`)
        if exp_hp * 1.20 >= target.hp:
            score *= 1.55
        elif exp_hp * 2.0 >= target.hp:
            score *= 1.22

        # Debilitated bonus
        if target.is_stunned or target.is_rooted or target.daze_turns > 0:
            score *= 1.22

        # Counter-skills penalty (`effects.riposte`)
        if use_sk is not None and not use_sk.is_ranged and not use_sk.ign_rip and "effects.riposte" in target.effects:
            u_t = actor.tile if from_tile is None else from_tile
            if b.tile_dist(u_t, target.tile) == 1:
                score *= 0.52

        # Fleeing penalty (`TargetPriorityFleeingMult = 0.5` in Vanilla)
        if target.morale == MORALE_FLEEING:
            score *= 0.45

        # Ranged target attraction
        if target.is_armed_ranged:
            score *= actor.ranged_tgt_mult

        score *= target.tgt_attr
        # Tiny deterministic-seeded jitter matching Vanilla `TargetPriorityRandomMult`
        score += b.rng.random() * 0.04
        return max(0.01, score * 100.0)

    def _best_primary_attack_skill(self, actor: ActorState) -> Optional[SkillState]:
        best = None
        for sk in actor.skills.values():
            if not sk.is_atk or sk.id in UTILITY_ATTACK_IDS:
                continue
            if not sk.is_aoe:
                if best is None or sk.ap < best.ap:
                    best = sk
        return best

    def _can_afford(self, b: HeadlessBattle, actor: ActorState, sk: SkillState, add_tiles: int = 0, dest_tile: int = -1) -> Tuple[bool, int, int]:
        if actor.disarm_turns > 0 and sk.is_wep:
            return False, 99, 99
        ap_c, fat_c = b.effective_skill_cost(actor, sk, add_tiles=add_tiles, dest_tile=dest_tile)
        if actor.ap < ap_c:
            return False, ap_c, fat_c
        if "undead" not in actor.flags and actor.fat + fat_c > actor.fat_max:
            return False, ap_c, fat_c
        if sk.is_ranged and sk.is_wep:
            if actor.main is None:
                return False, ap_c, fat_c
            if (actor.main.is_xbow or actor.main.is_firearm) and not actor.main.is_loaded:
                return False, ap_c, fat_c
            if not b.has_usable_ammo(actor):
                return False, ap_c, fat_c
        return True, ap_c, fat_c

    def _consume_skill_cost_and_ammo(self, b: HeadlessBattle, actor: ActorState, sk: SkillState):
        ap_c, fat_c = b.effective_skill_cost(actor, sk)
        # Update movement/perk state flags if 0-AP mastery/opportunist/vanquisher triggered
        if sk.is_atk and not sk.is_ranged and "perk.mastery.spear" in actor.perks and actor.main is not None and "Spear" in actor.main.wep_types:
            max_allow = 0 if actor.main.is_2h else 1
            if not actor.spear_mastery_spent and actor.tiles_moved_this_turn <= max_allow:
                actor.spear_mastery_spent = True
        if sk.is_atk and actor.opportunist_primed and actor.main is not None and actor.main.is_throw:
            actor.opportunist_primed = False
        if sk.is_atk and actor.vanquisher_active:
            actor.vanquisher_active = False
            actor.vanquisher_spent = True

        actor.ap = max(0, actor.ap - ap_c)
        if "undead" not in actor.flags:
            actor.fat = min(actor.fat_max, actor.fat + fat_c)

        if sk.is_ranged and sk.is_wep and actor.main is not None:
            w = actor.main
            if w.is_xbow or w.is_firearm:
                w.is_loaded = False
            elif w.ammo_max > 0:
                w.ammo = max(0, w.ammo - 1)
            elif actor.ammo is not None and actor.ammo.ammo > 0:
                actor.ammo.ammo -= 1
            else:
                for bi in actor.bag:
                    if bi.ammo_max > 0 and not bi.is_ranged and bi.ammo > 0:
                        bi.ammo -= 1
                        break

    # ------------------------------------------------------------------
    # Single Step Turn Execution (`agent.evaluate` + `agent.execute`)
    # ------------------------------------------------------------------
    def step_turn(self, b: HeadlessBattle, actor: ActorState):
        if not actor.alive or actor.ap < 2:
            return "END"

        my_zoc = b.zoc_count_at(actor.tile, actor.side)

        # 1. BreakFree from Net / Root
        if actor.is_rooted and actor.ap >= 4 and ("undead" in actor.flags or actor.fat + 15 <= actor.fat_max):
            actor.ap -= 4
            if "undead" not in actor.flags:
                actor.fat = min(actor.fat_max, actor.fat + 15)
            adj_help = 0
            for d in range(6):
                nb = b.neighbors[actor.tile, d]
                if nb >= 0 and b.occ_actor[nb] >= 0:
                    oa = b.actors[b.occ_actor[nb]]
                    if oa.alive and oa.side == actor.side and not oa.is_rooted and not oa.is_stunned:
                        adj_help += 15
            if b.rng.randint(1, 100) <= max(15, min(95, actor.effective_msk() - 10 + adj_help)):
                actor.effects.discard("effects.net")
                actor.effects.discard("effects.rooted")
            return True

        # 2. SwitchToMelee when armed with ranged weapon & stuck in enemy ZoC (or out of ammo)
        if actor.is_armed_ranged and (my_zoc > 0 or not b.has_usable_ammo(actor)):
            # Exception: if Footwork is available and affordable, Vanilla ranged agent prefers Disengage first!
            if my_zoc > 0 and self._try_disengage(b, actor):
                return True
            melee_idx = self._find_bag_melee_idx(actor)
            if melee_idx >= 0 and b.swap_bag_weapon(actor, melee_idx):
                return True

        # 3. Reload Crossbow when safe (`my_zoc == 0`)
        if actor.main is not None and (actor.main.is_xbow or actor.main.is_firearm) and not actor.main.is_loaded:
            if my_zoc == 0 and b.has_usable_ammo(actor) and actor.ap >= 4 and actor.fat + 15 <= actor.fat_max:
                actor.ap -= 4
                actor.fat = min(actor.fat_max, actor.fat + 15)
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
                    return True

        # 4. Sergeant Rally / Hold Steady / Command
        if self._try_sergeant_skills(b, actor):
            return True

        # 5. Rotation rescue of critical adjacent ally (`hp_pct < 0.36`, `zoc >= 2`)
        if self._try_rotation_rescue(b, actor, my_zoc):
            return True

        # 6. Throw Net if offhand net equipped and high-value adjacent/2-tile target unrooted
        if self._try_throw_net(b, actor, my_zoc, allow_bag_unbag=False):
            return True

        # 7. Vanilla Shieldwall / Spearwall / Riposte / Indomitable pre-attack check
        if self._try_vanilla_defensive_stance(b, actor, my_zoc, pre_attack=True):
            return True

        # 8. Immediate Ranged or Melee Attack from current tile!
        if actor.is_armed_ranged:
            if my_zoc == 0 and self._try_ranged_attack_from_here(b, actor, allow_ff=True):
                return True
        else:
            if self._try_melee_attack_from_here(b, actor, zero_ff_aoe=False):
                return True

        # 9. Post-attack defensive stance with leftover 4 AP (`ap >= 4`)
        if self._try_vanilla_defensive_stance(b, actor, my_zoc, pre_attack=False):
            return True

        # 10. Movement (`EngageRanged` or `EngageMelee` / `Protect`)
        if not actor.is_rooted:
            if actor.is_armed_ranged:
                if my_zoc > 0:
                    if self._try_disengage(b, actor):
                        return True
                else:
                    mv = self._try_engage_ranged(b, actor)
                    if mv:
                        return mv
            else:
                # Polearm / wounded Disengage from ZoC
                if my_zoc > 0 and actor.ideal_range >= 2 and self._try_disengage(b, actor):
                    return True
                mv = self._try_engage_melee(b, actor, allow_protect=True)
                if mv:
                    return mv

        # 11. Recover if high fatigue & 9 AP left
        if "undead" not in actor.flags and actor.ap >= 9 and actor.fat >= actor.fat_max * 0.72:
            actor.ap = 0
            actor.fat = int(actor.fat * 0.5)
            return "END"

        # 12. Phase-1 `PreferWait` if still unused
        if not actor.wait_spent and actor.prefer_wait and actor.tiles_moved_this_turn == 0:
            return "WAIT"

        return "END"

    # ------------------------------------------------------------------
    # Shared Tactical Subroutines
    # ------------------------------------------------------------------
    def _find_bag_melee_idx(self, actor: ActorState) -> int:
        best_i = -1
        best_d = -1.0
        for idx, bi in enumerate(actor.bag):
            if bi.is_melee:
                d = (bi.dmg_min + bi.dmg_max) * 0.5
                if d > best_d:
                    best_d = d
                    best_i = idx
        return best_i

    def _try_disengage(self, b: HeadlessBattle, actor: ActorState) -> bool:
        for sid in ("actives.footwork", "actives.rf_passing_step", "actives.rf_move_under_cover"):
            sk = actor.skills.get(sid)
            if sk is None:
                continue
            ok, ap_c, fat_c = self._can_afford(b, actor, sk)
            if not ok:
                continue
            best_nb = -1
            best_score = -999.0
            for d in range(6):
                nb = b.neighbors[actor.tile, d]
                if nb < 0 or b.occ_actor[nb] >= 0 or b.static_blocked[nb] == 1:
                    continue
                if abs(b.levels[nb] - b.levels[actor.tile]) > actor.max_trav_lvl:
                    continue
                nz = b.zoc_count_at(nb, actor.side)
                if nz == 0:
                    min_ed = min((b.tile_dist(nb, e.tile) for e in b.actors if e.alive and e.side != actor.side), default=5)
                    sc = min_ed * 10.0 + b.levels[nb] * 3.0
                    if sc > best_score:
                        best_score = sc
                        best_nb = nb
            if best_nb >= 0:
                b.move_actor_along_path(actor, best_nb, ap_c, fat_c, 1, ignore_zoc_aoo=True)
                return True
        return False

    def _try_sergeant_skills(self, b: HeadlessBattle, actor: ActorState) -> bool:
        ral = actor.skills.get("actives.rally_the_troops")
        if ral is not None:
            ok, _, _ = self._can_afford(b, actor, ral)
            if ok:
                need = [
                    a for a in b.actors
                    if a.alive and a.side == actor.side and a.uid != actor.uid
                    and a.morale <= MORALE_WAVERING and "undead" not in a.flags
                    and b.tile_dist(actor.tile, a.tile) <= 4
                ]
                flee_cnt = sum(1 for a in need if a.morale <= MORALE_BREAKING)
                if flee_cnt >= 1 or len(need) >= 2:
                    self._consume_skill_cost_and_ammo(b, actor, ral)
                    for a in need:
                        b.check_morale(a, 1, 20.0)
                    return True

        hs = actor.skills.get("actives.rf_hold_steady")
        if hs is not None and actor.hold_steady_turns == 0:
            ok, _, _ = self._can_afford(b, actor, hs)
            if ok:
                engaged_allies = [
                    a for a in b.actors
                    if a.alive and a.side == actor.side and b.tile_dist(actor.tile, a.tile) <= 4
                    and b.zoc_count_at(a.tile, a.side) > 0
                ]
                if len(engaged_allies) >= 3:
                    self._consume_skill_cost_and_ammo(b, actor, hs)
                    for a in engaged_allies:
                        a.hold_steady_turns = 2
                    actor.hold_steady_turns = 2
                    return True
        return False

    def _try_rotation_rescue(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        rot = actor.skills.get("actives.rotation")
        if rot is None or actor.is_rooted or actor.hp_pct < 0.60 or my_zoc >= 2:
            return False
        ok, ap_c, fat_c = self._can_afford(b, actor, rot)
        if not ok:
            return False
        for d in range(6):
            nb = b.neighbors[actor.tile, d]
            if nb < 0 or abs(b.levels[nb] - b.levels[actor.tile]) > 1:
                continue
            oid = b.occ_actor[nb]
            if oid >= 0:
                ally = b.actors[oid]
                if ally.alive and ally.side == actor.side and not ally.is_rooted and not ally.imm_kb:
                    az = b.zoc_count_at(nb, ally.side)
                    if az >= 2 and (ally.hp_pct < 0.38 or (ally.is_armed_ranged and my_zoc == 0)):
                        # Swap tiles!
                        t_me = actor.tile
                        actor.tile = nb
                        ally.tile = t_me
                        b.occ_actor[nb] = actor.uid
                        b.occ_actor[t_me] = ally.uid
                        actor.ap = max(0, actor.ap - ap_c)
                        if "undead" not in actor.flags:
                            actor.fat = min(actor.fat_max, actor.fat + fat_c)
                        actor.effects.discard("effects.shieldwall")
                        ally.effects.discard("effects.shieldwall")
                        return True
        return False

    def _try_throw_net(self, b: HeadlessBattle, actor: ActorState, my_zoc: int, allow_bag_unbag: bool = False) -> bool:
        net_sk = actor.skills.get("actives.throw_net")
        if net_sk is None and allow_bag_unbag and actor.off is None and not (actor.main is not None and actor.main.is_2h):
            for idx, bi in enumerate(actor.bag):
                if bi.id in ("tool.throwing_net", "tool.reinforced_throwing_net"):
                    if b.swap_bag_weapon(actor, idx):
                        net_sk = actor.skills.get("actives.throw_net")
                    break
        if net_sk is None:
            return False
        ok, _, _ = self._can_afford(b, actor, net_sk)
        if not ok:
            return False
        best_t = None
        best_v = 0.0
        for e in b.actors:
            if not e.alive or e.side == actor.side or e.is_rooted or e.imm_root or e.morale == MORALE_FLEEING:
                continue
            dist = b.tile_dist(actor.tile, e.tile)
            if 1 <= dist <= 3 and abs(b.levels[e.tile] - b.levels[actor.tile]) <= 2:
                val = e.effective_mdef() * 1.6 + e.effective_msk() * 0.8 + (25.0 if "racial.champion" in e.effects else 0.0)
                if val > 62.0 and val > best_v:
                    best_v = val
                    best_t = e
        if best_t is not None:
            self._consume_skill_cost_and_ammo(b, actor, net_sk)
            actor.off = None
            actor.skills.pop("actives.throw_net", None)
            best_t.effects.add("effects.net")
            return True
        return False

    def _try_vanilla_defensive_stance(self, b: HeadlessBattle, actor: ActorState, my_zoc: int, pre_attack: bool) -> bool:
        # Shieldwall
        sw = actor.skills.get("actives.shieldwall")
        if sw is not None and actor.has_shield and "effects.shieldwall" not in actor.effects:
            ok, _, _ = self._can_afford(b, actor, sw)
            if ok:
                use_sw = False
                if pre_attack:
                    if my_zoc >= 3 or (my_zoc >= 2 and actor.hp_pct < 0.68) or (my_zoc >= 1 and actor.hp_pct < 0.38):
                        use_sw = True
                else:
                    enemies_near = sum(1 for e in b.actors if e.alive and e.side != actor.side and b.tile_dist(actor.tile, e.tile) <= 2)
                    if my_zoc >= 1 or enemies_near >= 2:
                        use_sw = True
                if use_sw:
                    self._consume_skill_cost_and_ammo(b, actor, sw)
                    actor.effects.add("effects.shieldwall")
                    if actor.side == 0:
                        b.stats["p_sw"] += 1
                    else:
                        b.stats["e_sw"] += 1
                    return True

        # Riposte
        rip = actor.skills.get("actives.riposte")
        if rip is not None and "effects.riposte" not in actor.effects and my_zoc >= 2:
            ok, _, _ = self._can_afford(b, actor, rip)
            if ok and (not pre_attack or actor.mdef >= 28):
                self._consume_skill_cost_and_ammo(b, actor, rip)
                actor.effects.add("effects.riposte")
                return True

        # Spearwall
        spw = actor.skills.get("actives.spearwall")
        if spw is not None and "effects.spearwall" not in actor.effects and my_zoc == 0:
            ok, _, _ = self._can_afford(b, actor, spw)
            if ok:
                approaching = sum(
                    1 for e in b.actors
                    if e.alive and e.side != actor.side and not e.is_armed_ranged
                    and 2 <= b.tile_dist(actor.tile, e.tile) <= 3
                )
                if approaching >= 2:
                    self._consume_skill_cost_and_ammo(b, actor, spw)
                    actor.effects.add("effects.spearwall")
                    return True

        # Indomitable
        ind = actor.skills.get("actives.indomitable")
        if ind is not None and "effects.indomitable" not in actor.effects and my_zoc >= 2 and actor.hp_pct < 0.55:
            ok, _, _ = self._can_afford(b, actor, ind)
            if ok and not pre_attack:
                self._consume_skill_cost_and_ammo(b, actor, ind)
                actor.effects.add("effects.indomitable")
                return True

        return False

    def _try_ranged_attack_from_here(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        allow_ff: bool = True,
        respect_through_ranks: bool = False,
    ) -> bool:
        ranged_skills = [sk for sk in actor.skills.values() if sk.is_atk and sk.is_ranged]
        if not ranged_skills:
            return False

        best_pair: Optional[Tuple[SkillState, ActorState]] = None
        best_score = -9999.0

        for sk in ranged_skills:
            ok, ap_c, _ = self._can_afford(b, actor, sk)
            if not ok:
                continue
            # Account for 2 QuickShots (8 AP) vs 1 AimedShot (7 AP)
            shots_mult = 1.65 if (ap_c <= 4 and actor.ap >= 8 and sk.id == "actives.quick_shot") else 1.0
            eff_max_r = sk.max_r + max(0, b.levels[actor.tile] - 0)  # elevation range bonus checked per target below

            for e in b.actors:
                if not e.alive or e.side == actor.side:
                    continue
                dist = b.tile_dist(actor.tile, e.tile)
                lvl_adv = max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile]))
                max_r = sk.max_r + (1 if lvl_adv >= 1 and sk.max_r >= 4 else 0)
                if dist < sk.min_r or dist > max_r:
                    continue
                if not has_line_of_sight(
                    actor.tile, e.tile, actor.vision,
                    b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup
                ):
                    continue

                blockers = get_ranged_blocked_actors(
                    actor.tile, e.tile, actor.uid, e.uid,
                    b.dist_mat, b.pos_x, b.pos_y, b.levels, b.occ_actor, b.grid_lookup
                )
                ally_blockers = sum(1 for bid in blockers if b.actors[int(bid)].side == actor.side)
                if ally_blockers > 0:
                    has_ttr = "perk.rf_through_the_ranks" in actor.perks
                    if not allow_ff and not has_ttr:
                        # Avoid shooting directly into allied back without Through the Ranks if clean targets exist
                        ff_pen = 0.28
                    elif respect_through_ranks and has_ttr:
                        ff_pen = 0.90
                    else:
                        ff_pen = 0.55
                else:
                    ff_pen = 1.0

                val = self.query_target_value(b, actor, e, sk) * ff_pen * shots_mult
                if val > best_score:
                    best_score = val
                    best_pair = (sk, e)

        if best_pair is not None and best_score > 3.0:
            sk, tgt = best_pair
            self._consume_skill_cost_and_ammo(b, actor, sk)
            b.execute_attack_hit(actor, tgt, sk, allow_diversion=True)
            return True
        return False

    def _try_melee_attack_from_here(self, b: HeadlessBattle, actor: ActorState, zero_ff_aoe: bool = False) -> bool:
        atk_skills = [sk for sk in actor.skills.values() if sk.is_atk and not sk.is_ranged and sk.id not in UTILITY_ATTACK_IDS]
        if not atk_skills:
            return False

        best_single: Optional[Tuple[SkillState, ActorState]] = None
        best_single_score = -9999.0

        best_aoe: Optional[Tuple[SkillState, int, List[ActorState]]] = None
        best_aoe_score = -9999.0

        for sk in atk_skills:
            ok, ap_c, _ = self._can_afford(b, actor, sk)
            if not ok:
                continue
            ap_eff_mult = 1.35 if ap_c <= 4 and actor.ap >= ap_c * 2 else 1.0

            if sk.is_aoe:
                # Check candidate aim tiles (all enemy tiles in [min_r, max_r])
                for e in b.actors:
                    if not e.alive or e.side == actor.side:
                        continue
                    dist = b.tile_dist(actor.tile, e.tile)
                    if dist < sk.min_r or dist > sk.max_r or abs(b.levels[e.tile] - b.levels[actor.tile]) > sk.max_lvl:
                        continue
                    aoe_tiles = b.get_aoe_tiles(actor.tile, e.tile, sk.id)
                    hit_enemies = []
                    hit_allies = 0
                    tot_sc = 0.0
                    for at in aoe_tiles:
                        oid = b.occ_actor[at]
                        if oid >= 0 and oid != actor.uid:
                            oa = b.actors[oid]
                            if oa.alive:
                                if oa.side == actor.side:
                                    hit_allies += 1
                                else:
                                    hit_enemies.append(oa)
                                    tot_sc += self.query_target_value(b, actor, oa, sk) * 0.88
                    if zero_ff_aoe and hit_allies > 0:
                        continue
                    if len(hit_enemies) >= 2:
                        if hit_allies > 0:
                            tot_sc -= hit_allies * 65.0
                        if tot_sc > best_aoe_score:
                            best_aoe_score = tot_sc
                            best_aoe = (sk, e.tile, hit_enemies)
            else:
                for e in b.actors:
                    if not e.alive or e.side == actor.side:
                        continue
                    dist = b.tile_dist(actor.tile, e.tile)
                    if dist < sk.min_r or dist > sk.max_r or abs(b.levels[e.tile] - b.levels[actor.tile]) > sk.max_lvl:
                        continue
                    # Special skill gating matching Vanilla behaviors (`AttackDecapitate`, `AttackCrushArmor`, `AttackPuncture`, `AttackKnockOut`)
                    if sk.id in ("actives.decapitate", "actives.exesword_decapitate") and e.hp_pct > 0.58:
                        continue
                    if sk.id in ("actives.crush_armor", "actives.destroy_armor", "actives.demolish_armor") and (e.body_armor + e.head_armor) < 110:
                        continue
                    if sk.id == "actives.puncture" and ((e.body_armor + e.head_armor) < 130 or b.calc_hitchance(actor, e, sk) < 42):
                        continue
                    if sk.id in ("actives.knock_out", "actives.strike_down") and (e.imm_stun or e.is_stunned or e.morale == MORALE_FLEEING):
                        continue

                    val = self.query_target_value(b, actor, e, sk) * ap_eff_mult
                    if sk.id in ("actives.knock_out", "actives.strike_down") and not e.imm_stun and not e.is_stunned:
                        val *= 1.18
                    if val > best_single_score:
                        best_single_score = val
                        best_single = (sk, e)

        if best_aoe is not None and best_aoe_score > max(20.0, best_single_score * 1.12):
            sk, aim_tile, _ = best_aoe
            self._consume_skill_cost_and_ammo(b, actor, sk)
            for at in b.get_aoe_tiles(actor.tile, aim_tile, sk.id):
                oid = b.occ_actor[at]
                if oid >= 0 and oid != actor.uid:
                    oa = b.actors[oid]
                    if oa.alive:
                        b.execute_attack_hit(actor, oa, sk, allow_diversion=False)
            return True

        if best_single is not None and best_single_score > 0.0:
            sk, tgt = best_single
            self._consume_skill_cost_and_ammo(b, actor, sk)
            b.execute_attack_hit(actor, tgt, sk, allow_diversion=False)
            return True

        return False

    def _try_engage_ranged(self, b: HeadlessBattle, actor: ActorState, hold_clean_lane: bool = False):
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, actor.ap, avail_fat,
            actor.ap_costs, actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        w = actor.main
        if w is None:
            return False
        shoot_ap = 3 if w.is_xbow else 4
        ideal_r = max(3, w.r_max - 1)

        enemies = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
        if not enemies:
            enemies = [e for e in b.actors if e.alive and e.side != actor.side]
        if not enemies:
            return False

        best_tile = -1
        best_sc = -9999.0
        cur_min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)

        for t in range(b.n_tiles):
            ap_c = int(best_ap[t])
            if ap_c > actor.ap or t == actor.tile:
                continue
            if b.zoc_count_at(t, actor.side) > 0:
                continue
            min_ed = min(b.tile_dist(t, e.tile) for e in enemies)
            # Keep safe buffer from melee enemies unless kiting away from close threat
            if min_ed < 2 and cur_min_ed >= 2:
                continue

            can_fire_now = (actor.ap - ap_c) >= shoot_ap and (not (w.is_xbow or w.is_firearm) or w.is_loaded) and b.has_usable_ammo(actor)
            best_shot_here = 0.0
            if can_fire_now or min_ed <= w.r_max + 1:
                for e in enemies:
                    d = b.tile_dist(t, e.tile)
                    if w.r_min <= d <= w.r_max:
                        if has_line_of_sight(t, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                            blks = get_ranged_blocked_actors(t, e.tile, actor.uid, e.uid, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.occ_actor, b.grid_lookup)
                            clean_bonus = 28.0 if len(blks) == 0 else (16.0 if "perk.rf_through_the_ranks" in actor.perks else 5.0)
                            best_shot_here = max(best_shot_here, clean_bonus + (20.0 if can_fire_now else 0.0))

            dist_err = abs(min_ed - ideal_r)
            sc = best_shot_here - dist_err * 6.0 + b.levels[t] * 6.0 - ap_c * 1.2
            if min_ed == 2 and not w.is_throw:
                sc -= 18.0
            if sc > best_sc:
                best_sc = sc
                best_tile = t

        if hold_clean_lane and best_sc < 12.0 and cur_min_ed >= 3:
            return False

        if best_tile >= 0 and best_sc > -18.0:
            b.move_actor_along_path(actor, best_tile, int(best_ap[best_tile]), int(best_fat[best_tile]), int(best_steps[best_tile]))
            return True
        return False

    def _try_engage_melee(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        allow_protect: bool = True,
        max_safe_zoc: int = 6,
        polearm_step_bonus: float = 1.0,
        flank_override: Optional[float] = None,
    ):
        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        if my_zoc > 0:
            # Already in melee ZoC: do not walk out eating free AoOs!
            return False

        enemies = [e for e in b.actors if e.alive and e.side != actor.side]
        if not enemies:
            return False

        # Vanilla `Protect`: guard nearby Marshal / Banner / Ranged ally if threatened
        if allow_protect:
            vips = [
                a for a in b.actors
                if a.alive and a.side == actor.side and a.uid != actor.uid
                and (a.cls in ("rf_marshal", "standard_bearer") or a.is_armed_ranged or "isChief" in a.flags)
                and b.tile_dist(actor.tile, a.tile) <= 4
            ]
            if vips and actor.has_shield:
                for vip in vips:
                    threats = [e for e in enemies if not e.is_armed_ranged and b.tile_dist(vip.tile, e.tile) <= 3]
                    if threats:
                        # Step onto empty tile adjacent to both VIP and threat if reachable
                        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
                        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                            actor.tile, actor.side, actor.ap, avail_fat,
                            actor.ap_costs, actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                        )
                        for d in range(6):
                            nb = b.neighbors[vip.tile, d]
                            if nb >= 0 and nb != actor.tile and int(best_ap[nb]) <= actor.ap:
                                if min(b.tile_dist(nb, th.tile) for th in threats) <= 2:
                                    b.move_actor_along_path(actor, nb, int(best_ap[nb]), int(best_fat[nb]), int(best_steps[nb]))
                                    return True

        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, actor.ap, avail_fat,
            actor.ap_costs, actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )

        pri_sk = self._best_primary_attack_skill(actor)
        min_r = pri_sk.min_r if pri_sk is not None else 1
        max_r = pri_sk.max_r if pri_sk is not None else actor.ideal_range
        flank_m = flank_override if flank_override is not None else actor.flank_mult

        # Phase A: Search 1-turn reachable attack destinations (`AP_StepNHit` / 1-turn `EngageMelee`)
        best_dest = -1
        best_dest_sc = -9999.0
        for t in range(b.n_tiles):
            ap_c = int(best_ap[t])
            if ap_c > actor.ap or t == actor.tile:
                continue
            dz = b.zoc_count_at(t, actor.side)
            if dz > max_safe_zoc:
                continue
            # 2-tile polearms strongly prefer `dz == 0` tiles at `dist == 2`!
            if actor.ideal_range >= 2 and dz > 0 and max_r >= 2:
                zoc_pen = 38.0 * dz
            else:
                zoc_pen = max(0, dz - 1) * (16.0 / max(0.5, actor.multi_opp_mult))

            # Spearwall hazard check
            spw_pen = 0.0
            for d in range(6):
                nb = b.neighbors[t, d]
                if nb >= 0 and b.occ_actor[nb] >= 0:
                    oa = b.actors[b.occ_actor[nb]]
                    if oa.alive and oa.side != actor.side and "effects.spearwall" in oa.effects:
                        spw_pen += 22.0 if actor.has_shield else 48.0

            # Allied cohesion
            adj_allies = 0
            for d in range(6):
                nb = b.neighbors[t, d]
                if nb >= 0 and b.occ_actor[nb] >= 0 and b.actors[b.occ_actor[nb]].side == actor.side:
                    adj_allies += 1

            best_tgt_here = -9999.0
            for e in enemies:
                dist = b.tile_dist(t, e.tile)
                if min_r <= dist <= max_r and abs(b.levels[e.tile] - b.levels[t]) <= 1:
                    tv = self.query_target_value(b, actor, e, pri_sk, from_tile=t)
                    surr = b.surrounded_count(e, actor, t)
                    tv += surr * 8.5 * flank_m
                    if pri_sk is not None:
                        atk_ap, _ = b.effective_skill_cost(actor, pri_sk, add_tiles=int(best_steps[t]), dest_tile=t)
                        if actor.ap - ap_c >= atk_ap:
                            tv *= 1.42 * (polearm_step_bonus if actor.ideal_range >= 2 else 1.0)
                    if tv > best_tgt_here:
                        best_tgt_here = tv

            if best_tgt_here > -9000.0:
                sc = (
                    best_tgt_here
                    + b.levels[t] * 7.5
                    + adj_allies * 4.5 * actor.form_mult
                    - zoc_pen
                    - spw_pen
                    - ap_c * 1.1
                )
                if b.bad_terrain[t]:
                    sc -= 14.0
                if sc > best_dest_sc:
                    best_dest_sc = sc
                    best_dest = t

        if best_dest >= 0:
            b.move_actor_along_path(
                actor, best_dest, int(best_ap[best_dest]), int(best_fat[best_dest]), int(best_steps[best_dest])
            )
            return True

        # Phase B: Multi-turn approach (`find_approach_path_dijkstra`) toward highest-value/closest enemy!
        active_enemies = [e for e in enemies if e.morale != MORALE_FLEEING] or enemies
        best_goal_enemy = None
        best_goal_sc = -9999.0
        for e in active_enemies:
            d = b.tile_dist(actor.tile, e.tile)
            tv = self.query_target_value(b, actor, e, pri_sk)
            sc = tv - d * 7.5
            if sc > best_goal_sc:
                best_goal_sc = sc
                best_goal_enemy = e

        if best_goal_enemy is None:
            return False

        # Wait on Round 1 Phase-1 if `prefer_wait` and enemy is far (> 5 tiles)
        min_d_any = min(b.tile_dist(actor.tile, e.tile) for e in active_enemies)
        if not actor.wait_spent and actor.prefer_wait and b.round == 1 and min_d_any >= 6:
            return "WAIT"

        _, path = find_approach_path_dijkstra(
            actor.tile, best_goal_enemy.tile, actor.side,
            actor.ap_costs, actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 4,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            b.dist_mat,
        )
        if len(path) == 0:
            return False

        # Pick farthest reachable step along `path` (for 2-tile polearms, stop 1 step behind shield frontline if enemies within 4 tiles!)
        chosen_step = -1
        for p_tile in path:
            if p_tile == best_goal_enemy.tile:
                break
            if int(best_ap[p_tile]) <= actor.ap and b.occ_actor[p_tile] < 0:
                if actor.ideal_range >= 2 and b.zoc_count_at(p_tile, actor.side) > 0:
                    break
                chosen_step = int(p_tile)

        if chosen_step >= 0 and chosen_step != actor.tile:
            b.move_actor_along_path(
                actor, chosen_step, int(best_ap[chosen_step]), int(best_fat[chosen_step]), int(best_steps[chosen_step])
            )
            return True
        return False


class CrownJewelsAutopilotPolicy(VanillaReforgedPolicy):
    """Streamlined Player Autopilot Policy: Vanilla+Reforged Backbone + Proven Crown Jewels."""

    def __init__(self, params: Optional[Dict[str, float]] = None):
        super().__init__()
        self.p: Dict[str, float] = dict(DEFAULT_CROWN_PARAMS)
        if params:
            self.p.update(params)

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

        # 1. Dynamic capability threat focus (`cap_focus_weight`)
        w_cap = self.p["cap_focus_weight"]
        if w_cap > 0.0:
            thr = self._unit_offense_threat(target)
            base_v *= 1.0 + w_cap * (thr - 1.0)

        # 2. Reforged `rf_squire` rule: deprioritize Squire while enemy Knight is alive!
        if target.cls == "rf_squire":
            knight_alive = any(
                e.alive and e.side == target.side and e.cls in ("knight", "rf_knight_anointed")
                for e in b.actors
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
                if e.alive and e.side == target.side and e.uid != target.uid
                and e.morale in (MORALE_WAVERING, MORALE_BREAKING) and "undead" not in e.flags
                and b.tile_dist(target.tile, e.tile) <= 4
            )
            berserk_chain = (
                likely_kill and "perk.berserk" in actor.perks and not actor.berserk_spent_this_turn
                and any(
                    e.alive and e.side == target.side and e.uid != target.uid and e.morale != MORALE_FLEEING
                    and b.tile_dist(actor.tile if from_tile is None else from_tile, e.tile) <= actor.ideal_range
                    for e in b.actors
                )
            )
            if likely_kill and (cascade_enemies >= 2 or berserk_chain):
                base_v = raw_unpen * self.p["cascade_kill_bonus"]
            else:
                base_v = raw_unpen * self.p["fleeing_mult"]

        elif target.morale == MORALE_BREAKING:
            u_t = actor.tile if from_tile is None else from_tile
            if b.tile_dist(u_t, target.tile) == 1:
                cascade_enemies = sum(
                    1 for e in b.actors
                    if e.alive and e.side == target.side and e.uid != target.uid
                    and e.morale in (MORALE_WAVERING, MORALE_BREAKING) and "undead" not in e.flags
                    and b.tile_dist(target.tile, e.tile) <= 4
                )
                if likely_kill and cascade_enemies >= 2:
                    base_v *= self.p["cascade_kill_bonus"]
                else:
                    other_active = any(
                        e.alive and e.side == target.side and e.uid != target.uid and e.morale > MORALE_BREAKING
                        and b.tile_dist(u_t, e.tile) <= actor.ideal_range
                        for e in b.actors
                    )
                    if other_active:
                        base_v *= self.p["adj_breaking_mult"]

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

        for e in b.actors:
            if not e.alive or e.side == actor.side or e.morale == MORALE_FLEEING or e.is_stunned:
                continue
            d = b.tile_dist(actor.tile, e.tile)
            if not e.is_armed_ranged and d <= max(1, e.ideal_range) + (1 if not e.is_turn_done else 0):
                threat_cnt += 1
                e_sk = self._best_primary_attack_skill(e)
                if e_sk is not None:
                    h0 = max(5, min(95, e.effective_msk() - cur_mdef)) / 100.0
                    h1 = max(5, min(95, e.effective_msk() - (cur_mdef + sw_gain))) / 100.0
                    ehp, earm = b.expected_damage_against(e, actor, e_sk)
                    hp_eq = ehp + earm * (0.18 if (actor.body_armor + actor.head_armor) > 140 else 0.32)
                    n_swings = 1.6 if d == 1 else 1.0
                    inc_hp_saved += max(0.0, (h0 - h1) * hp_eq * n_swings)

        if threat_cnt == 0:
            return False

        # Estimate outgoing attack EV sacrificed by spending 4 AP on Shieldwall
        # Note: if `actor.ap >= 8` (e.g. 1H weapon can attack once AND Shieldwall!), sacrifice is only 1 swing!
        pri_sk = self._best_primary_attack_skill(actor)
        out_hp_ev = 0.0
        if pri_sk is not None and my_zoc > 0:
            for e in b.actors:
                if e.alive and e.side != actor.side and b.tile_dist(actor.tile, e.tile) <= pri_sk.max_r:
                    th = b.calc_hitchance(actor, e, pri_sk) / 100.0
                    ehp, earm = b.expected_damage_against(actor, e, pri_sk)
                    out_hp_ev = max(out_hp_ev, th * (ehp + earm * 0.25))

        # Survival urgency multiplier when HP is low
        surv_mult = 1.0 + max(0.0, (0.65 - actor.hp_pct) * 2.2)
        if actor.ap == 4 and actor.tiles_moved_this_turn > 0 and my_zoc == 0 and threat_cnt >= 2:
            return True
        return (inc_hp_saved * surv_mult) >= max(6.0, out_hp_ev * self.p["sw_ev_threshold"])

    # ------------------------------------------------------------------
    # Pale Sovereign Chief Mentor & Necromancy Turn Logic (Doctrines 2, 3, 4)
    # ------------------------------------------------------------------
    def _step_pale_mentor_or_necro(self, b: HeadlessBattle, actor: ActorState) -> Optional[bool]:
        is_chief = "isChief" in actor.flags

        # Human brother with Warhound / Dreadwolf accessory (`actives.unleash_companion` on non-Chief!)
        if not is_chief and "actives.unleash_companion" in actor.skills:
            unl_pet = actor.skills["actives.unleash_companion"]
            enemies_close = [e for e in b.actors if e.alive and e.side != actor.side and b.tile_dist(actor.tile, e.tile) <= 3]
            if enemies_close and b.round >= 2:
                ok, _, _ = self._can_afford(b, actor, unl_pet)
                if ok:
                    spawn_t = self._pick_best_summon_tile(b, actor, enemies_close, max_range=1, aggressive=True)
                    if spawn_t >= 0:
                        self._consume_skill_cost_and_ammo(b, actor, unl_pet)
                        actor.skills.pop("actives.unleash_companion", None)
                        pet_kind = "dreadwolf" if (actor.acc is not None and "wolf" in actor.acc.id) else "warhound"
                        b.spawn_unit_from_template(pet_kind, spawn_t)
                        return True

        has_necro = any(
            k in actor.skills
            for k in (
                "actives.pale_summon_zombie",
                "actives.pale_summon_skeleton",
                "actives.possess_undead",
                "actives.bgp_necro_infusion",
                "actives.pale_weaken",
                "actives.bgp_necro_raise",
                "actives.bgp_necro_flesh_reforge",
            )
        )
        if not is_chief and not has_necro:
            return None

        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        enemies = [e for e in b.actors if e.alive and e.side != actor.side]
        if not enemies:
            return False

        # Emergency disengage / rotation if Chief is in enemy ZoC!
        if is_chief and my_zoc > 0:
            if self._try_disengage(b, actor):
                return True

        # 1. Doctrine 3: Chief Unleashes Lich King (`actives.unleash_companion`) immediately!
        unl = actor.skills.get("actives.unleash_companion")
        if is_chief and unl is not None and not b.lich_deployed:
            ok, _, _ = self._can_afford(b, actor, unl)
            if ok:
                spawn_t = self._pick_best_summon_tile(b, actor, enemies, max_range=max(2, unl.max_r), aggressive=True)
                if spawn_t >= 0:
                    self._consume_skill_cost_and_ammo(b, actor, unl)
                    actor.skills.pop("actives.unleash_companion", None)
                    b.spawn_unit_from_template("lich", spawn_t)
                    return True

        # 1b. Doctrine 3: Flesh Reforge heal ONLY when an undead ally (especially Lich King) is <= 30% HP!
        fr = actor.skills.get("actives.bgp_necro_flesh_reforge")
        if fr is not None:
            ok, _, _ = self._can_afford(b, actor, fr)
            if ok:
                hurt_ud = [
                    u for u in b.actors
                    if u.alive and u.side == actor.side and "undead" in u.flags
                    and u.hp_pct <= 0.30 and b.tile_dist(actor.tile, u.tile) <= max(5, fr.max_r)
                ]
                if hurt_ud:
                    hurt_ud.sort(key=lambda u: (1 if u.is_lich else 0, 1.0 - u.hp_pct), reverse=True)
                    tgt_u = hurt_ud[0]
                    self._consume_skill_cost_and_ammo(b, actor, fr)
                    tgt_u.hp = min(tgt_u.hp_max, tgt_u.hp + 65)
                    return True

        # 2. Doctrine 2: Chief Summons — Zombie FIRST, reserve last summon charge for Skeleton!
        sum_z = actor.skills.get("actives.pale_summon_zombie")
        sum_s = actor.skills.get("actives.pale_summon_skeleton")
        free_left = b.summon_charges_left

        emergency_skel = my_zoc > 0 or any(
            a.alive and a.side == 0 and not a.is_summon and a.hp_pct < 0.35 and b.zoc_count_at(a.tile, 0) >= 2
            for a in b.actors
        )
        chosen_sum = None
        tmpl_name = "zombie"
        if free_left > 1 and sum_z is not None and not emergency_skel:
            chosen_sum = sum_z
            tmpl_name = "zombie"
        elif free_left == 1 and sum_s is not None:
            chosen_sum = sum_s
            tmpl_name = "skeleton"
        elif emergency_skel and sum_s is not None and free_left >= 1:
            chosen_sum = sum_s
            tmpl_name = "skeleton"

        if chosen_sum is not None and free_left >= 1:
            ok, _, _ = self._can_afford(b, actor, chosen_sum)
            if ok:
                spawn_t = self._pick_best_summon_tile(b, actor, enemies, max_range=max(2, chosen_sum.max_r), aggressive=(tmpl_name == "zombie"))
                if spawn_t >= 0:
                    self._consume_skill_cost_and_ammo(b, actor, chosen_sum)
                    b.summon_charges_left = max(0, b.summon_charges_left - 1)
                    b.spawn_unit_from_template(tmpl_name, spawn_t)
                    return True

        # 3. Doctrine 3: Raise Undead on fresh battlefield corpses (`bgp_necro_raise` / `raise_undead`)
        for r_id in ("actives.bgp_necro_raise", "actives.raise_undead"):
            r_sk = actor.skills.get(r_id)
            if r_sk is None:
                continue
            ok, _, _ = self._can_afford(b, actor, r_sk)
            if not ok:
                continue
            best_ct = -1
            best_cd = 999
            for t in range(b.n_tiles):
                if b.corpse_actor[t] >= 0 and b.corpse_used[t] == 0 and b.occ_actor[t] < 0 and b.static_blocked[t] == 0:
                    d = b.tile_dist(actor.tile, t)
                    if d <= max(5, r_sk.max_r):
                        ed = min(b.tile_dist(t, e.tile) for e in enemies)
                        if ed < best_cd:
                            best_cd = ed
                            best_ct = t
            if best_ct >= 0:
                src_dead = b.actors[int(b.corpse_actor[best_ct])]
                b.corpse_used[best_ct] = 1
                self._consume_skill_cost_and_ammo(b, actor, r_sk)
                b.spawn_unit_from_template("zombie", best_ct, is_raised_corpse=True, source_dead=src_dead)
                return True

        # 4. Doctrine 3: Possess / Infusion on unbuffed Undead (prefer Lich King or engaged undead; NEVER duplicate!)
        for b_id, attr_name in (("actives.possess_undead", "possessed_turns"), ("actives.bgp_necro_infusion", "infusion_turns")):
            b_sk = actor.skills.get(b_id)
            if b_sk is None:
                continue
            ok, _, _ = self._can_afford(b, actor, b_sk)
            if not ok:
                continue
            cands = [
                u for u in b.actors
                if u.alive and u.side == actor.side and "undead" in u.flags and u.uid != actor.uid
                and u.possessed_turns == 0 and u.infusion_turns == 0
                and b.tile_dist(actor.tile, u.tile) <= max(6, b_sk.max_r)
                and min(b.tile_dist(u.tile, e.tile) for e in enemies) <= 3
            ]
            if cands:
                cands.sort(key=lambda u: (1 if u.is_lich else 0, b.zoc_count_at(u.tile, u.side), u.effective_msk()), reverse=True)
                tgt_u = cands[0]
                self._consume_skill_cost_and_ammo(b, actor, b_sk)
                setattr(tgt_u, attr_name, 2)
                return True

        # 5. Doctrine 4: `pale_weaken` on healthy high-threat frontline enemy (NEVER finish off crippled blocker!)
        wk = actor.skills.get("actives.pale_weaken")
        if wk is not None:
            ok, _, _ = self._can_afford(b, actor, wk)
            if ok:
                best_e = None
                best_wv = -999.0
                for e in enemies:
                    if e.morale == MORALE_FLEEING or e.hp <= 24 or e.weaken_turns > 0:
                        continue
                    d = b.tile_dist(actor.tile, e.tile)
                    if d <= max(4, wk.max_r):
                        wv = self._unit_offense_threat(e) * 40.0 + (20.0 if b.zoc_count_at(e.tile, e.side) > 0 else 0.0)
                        if wv > best_wv:
                            best_wv = wv
                            best_e = e
                if best_e is not None:
                    self._consume_skill_cost_and_ammo(b, actor, wk)
                    b.execute_attack_hit(actor, best_e, wk, allow_diversion=False)
                    return True

        # 6. Chief Mentor Safe Positioning (stay 3-4 tiles behind summons/frontline, out of enemy reach!)
        if is_chief and not actor.is_rooted and actor.ap >= 2:
            min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
            if min_ed <= 2 or min_ed >= 6:
                avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, actor.ap, avail_fat,
                    actor.ap_costs, actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_t = -1
                best_sc = -999.0
                for t in range(b.n_tiles):
                    if int(best_ap[t]) > actor.ap or t == actor.tile or b.zoc_count_at(t, 0) > 0:
                        continue
                    ed = min(b.tile_dist(t, e.tile) for e in enemies)
                    if 3 <= ed <= 5:
                        screen_allies = sum(1 for u in b.actors if u.alive and u.side == 0 and u.uid != actor.uid and b.tile_dist(u.tile, enemies[0].tile) < ed)
                        sc = -abs(ed - 4) * 8.0 + min(4, screen_allies) * 4.0 + b.levels[t] * 4.0 - int(best_ap[t])
                        if sc > best_sc:
                            best_sc = sc
                            best_t = t
                if best_t >= 0:
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True

        return False

    def _pick_best_summon_tile(self, b: HeadlessBattle, caster: ActorState, enemies: List[ActorState], max_range: int, aggressive: bool) -> int:
        best_t = -1
        best_sc = -9999.0
        for t in range(b.n_tiles):
            if b.occ_actor[t] >= 0 or b.static_blocked[t] == 1:
                continue
            dc = b.tile_dist(caster.tile, t)
            if dc < 1 or dc > max_range or abs(b.levels[t] - b.levels[caster.tile]) > 2:
                continue
            ed = min(b.tile_dist(t, e.tile) for e in enemies)
            sc = -ed * (12.0 if aggressive else 6.0) + b.levels[t] * 3.0
            if ed == 1 and aggressive:
                sc += 18.0
            if sc > best_sc:
                best_sc = sc
                best_t = t
        return best_t

    # ------------------------------------------------------------------
    # Round-1 Battle Regime & Ranged-Bait Check (Doctrine 1 + R1 Sync)
    # ------------------------------------------------------------------
    def _should_r1_phase1_wait(self, b: HeadlessBattle, actor: ActorState) -> bool:
        if b.round != 1 or actor.wait_spent or actor.is_summon or actor.is_lich:
            return False
        enemies = [e for e in b.actors if e.alive and e.side != actor.side]
        if not enemies:
            return False
        min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
        if min_ed <= 4:
            return False

        p_rng = sum(a.effective_rsk() for a in b.actors if a.alive and a.side == 0 and a.is_armed_ranged)
        e_rng = sum(e.effective_rsk() for e in enemies if e.is_armed_ranged)

        # Locked Doctrine 1: Enemy has ranged superiority -> Phase-1 WAIT!
        if e_rng > p_rng * 1.10:
            return True

        # Even / Symmetric R1 Phase-1 Wait (`r1_even_wait`): let enemy advance first into our Crossbow + Polearm range!
        if self.p["r1_even_wait"] >= 0.5 and min_ed >= 6:
            # Crossbowmen / Archers also wait in Phase 1 when nobody is in range yet!
            if actor.is_armed_ranged:
                w_max = actor.main.r_max if actor.main is not None else 6
                if min_ed > w_max + 2:
                    return True
            else:
                return True
        return False

    # ------------------------------------------------------------------
    # Main Turn Step (`CrownJewelsAutopilotPolicy.step_turn`)
    # ------------------------------------------------------------------
    def step_turn(self, b: HeadlessBattle, actor: ActorState):
        if not actor.alive or actor.ap < 2:
            return "END"

        # 0. Locked Doctrine 1 & R1 Tactical Sync
        if self._should_r1_phase1_wait(b, actor):
            return "WAIT"

        # 1. BreakFree
        if actor.is_rooted and actor.ap >= 4 and ("undead" in actor.flags or actor.fat + 15 <= actor.fat_max):
            return super().step_turn(b, actor)

        # 2. Pale Sovereign Chief Mentor / Necromancer Crown Jewels (Doctrines 2, 3, 4)
        necro_acted = self._step_pale_mentor_or_necro(b, actor)
        if necro_acted:
            return True

        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        zero_ff = self.p["zero_ff_aoe"] >= 0.5
        ttr_fix = self.p["fix_through_the_ranks"] >= 0.5
        bag_fix = self.p["fix_bag_hybrid_parity"] >= 0.5

        # 3. Bag & Hybrid Weapon Parity (`fix_bag_hybrid_parity`)
        if actor.is_armed_ranged and (my_zoc > 0 or not b.has_usable_ammo(actor)):
            if my_zoc > 0 and self._try_disengage(b, actor):
                return True
            melee_idx = self._find_bag_melee_idx(actor)
            if melee_idx >= 0 and b.swap_bag_weapon(actor, melee_idx):
                return True
        elif bag_fix and not actor.is_armed_ranged and my_zoc == 0:
            # Hybrid check: if no melee target in 1-turn strike range, check 0-AP ranged weapon in bag with usable ammo & target in range!
            has_qh = ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks)
            if has_qh:
                min_ed = min((b.tile_dist(actor.tile, e.tile) for e in b.actors if e.alive and e.side != actor.side), default=99)
                if min_ed > actor.ideal_range + 2:
                    for idx, bi in enumerate(actor.bag):
                        if bi.is_ranged and b.has_usable_ammo(actor, bi) and bi.r_min <= min_ed <= bi.r_max:
                            if b.swap_bag_weapon(actor, idx):
                                return True
                elif min_ed == 2:
                    # 0-AP swap to 2-tile polearm in bag if standing at dist 2 with AP to strike!
                    for idx, bi in enumerate(actor.bag):
                        if bi.is_melee and bi.r_max >= 2 and (actor.off is None or not bi.is_2h):
                            if actor.ap >= (5 if "perk.mastery.polearm" in actor.perks else 6):
                                if b.swap_bag_weapon(actor, idx):
                                    return True

        # 4. Reload Crossbow when safe
        if actor.main is not None and (actor.main.is_xbow or actor.main.is_firearm) and not actor.main.is_loaded:
            if my_zoc == 0 and b.has_usable_ammo(actor) and actor.ap >= 4 and actor.fat + 15 <= actor.fat_max:
                actor.ap -= 4
                actor.fat = min(actor.fat_max, actor.fat + 15)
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
                    return True

        # 5. Sergeant Rally / Hold Steady
        if self._try_sergeant_skills(b, actor):
            return True

        # 6. Rotation rescue (including Lich King / Shield Bros rescuing wounded bros or Chief!)
        if self._try_rotation_rescue(b, actor, my_zoc):
            return True

        # 7. Smart Nets (including 0-AP bag net unbagging!)
        if self._try_throw_net(b, actor, my_zoc, allow_bag_unbag=bag_fix):
            return True

        # 8. Armor-Aware Counterfactual Shieldwall EV (pre-attack only if strictly higher EV than attacking!)
        if actor.has_shield and my_zoc >= 2 and self._should_use_shieldwall_ev(b, actor, my_zoc):
            # Only pre-Shieldwall before attacking if `actor.ap < 8` (cannot both attack & Shieldwall) or critical HP!
            if actor.ap < 8 or actor.hp_pct < 0.42:
                sw = actor.skills["actives.shieldwall"]
                self._consume_skill_cost_and_ammo(b, actor, sw)
                actor.effects.add("effects.shieldwall")
                b.stats["p_sw"] += 1
                return True

        # 9. Immediate Ranged or Melee Attack from current tile!
        if actor.is_armed_ranged:
            if my_zoc == 0 and self._try_ranged_attack_from_here(b, actor, allow_ff=False, respect_through_ranks=ttr_fix):
                return True
        else:
            if self._try_melee_attack_from_here(b, actor, zero_ff_aoe=zero_ff):
                return True

        # 10. Post-attack Armor-Aware Shieldwall / Riposte / Spearwall / Indomitable!
        if actor.has_shield and self._should_use_shieldwall_ev(b, actor, my_zoc):
            sw = actor.skills["actives.shieldwall"]
            self._consume_skill_cost_and_ammo(b, actor, sw)
            actor.effects.add("effects.shieldwall")
            b.stats["p_sw"] += 1
            return True
        if not actor.has_shield and self._try_vanilla_defensive_stance(b, actor, my_zoc, pre_attack=False):
            return True

        # 11. Movement: Vanilla + Reforged Backbone with Role Parity Fixes!
        if not actor.is_rooted:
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

                # Doctrine 1 R1 Phase-2 Ranged-Bait Hold / High-Ground Seize:
                enemies = [e for e in b.actors if e.alive and e.side != actor.side]
                if b.round == 1 and enemies:
                    p_rng = sum(a.effective_rsk() for a in b.actors if a.alive and a.side == 0 and a.is_armed_ranged)
                    e_rng = sum(e.effective_rsk() for e in enemies if e.is_armed_ranged)
                    min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
                    if e_rng > p_rng * 1.10 and min_ed >= 5:
                        # Seize nearby elevated hill (`Level > cur_level`) if reachable without overextending, else hold line!
                        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
                        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                            actor.tile, actor.side, actor.ap, avail_fat,
                            actor.ap_costs, actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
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
                        return "END"

                is_unshielded_dps = not actor.has_shield and not actor.is_summon
                allow_prot = (not is_unshielded_dps) if self.p["fix_remove_dps_protect"] >= 0.5 else True
                max_zoc = int(round(self.p["dps_max_safe_zoc"])) if (is_unshielded_dps and actor.hp_pct < 0.85) else 6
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

        # 12. Recover
        if "undead" not in actor.flags and actor.ap >= 9 and actor.fat >= actor.fat_max * 0.72:
            actor.ap = 0
            actor.fat = int(actor.fat * 0.5)
            return "END"

        return "END"
