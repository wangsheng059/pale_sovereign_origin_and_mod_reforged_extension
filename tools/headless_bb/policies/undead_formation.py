"""1:1 Pale Sovereign Undead Formation, Champion Rotation, Undead Wait and Minion Combat Mixin."""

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


class UndeadFormationMixin:
    """State machine for PaleFormation, PaleChampionRotation, PaleUndeadWait, and Lich/Minion melee and Shieldwall."""

    # ------------------------------------------------------------------
    # 1:1 Pale Sovereign Undead State Machine (`formation_ai.nut` + `pale_formation_move.nut` + `pale_champion_rotation.nut` + `champion_ai.nut`)
    # ------------------------------------------------------------------
    def _is_safe_champion_step(self, b: HeadlessBattle, actor: ActorState, tile_idx: int, origin_tile: int, max_zones: int) -> bool:
        if tile_idx < 0 or b.occ_actor[tile_idx] >= 0 or b.static_blocked[tile_idx] == 1 or b.hazard_turns[tile_idx] > 0:
            return False
        if b.bad_terrain[tile_idx] and not b.bad_terrain[origin_tile]:
            return False
        if b.zoc_count_at(tile_idx, actor.side) > max_zones:
            return False
        t_lvl = b.levels[tile_idx]
        for d in range(6):
            nb = b.neighbors[tile_idx, d]
            if nb >= 0 and b.occ_actor[nb] >= 0 and abs(b.levels[nb] - t_lvl) <= 1:
                foe = b.actors[b.occ_actor[nb]]
                if foe.alive and foe.side != actor.side and "effects.spearwall" in foe.effects:
                    return False
        return True

    def _try_pale_champion_rotation(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """Exact 3-priority `pale_champion_rotation.nut` (Order=20, before Shieldwall & Attacks!)."""
        is_champ = actor.is_lich
        if (not is_champ and actor.faction != 2) or actor.lich_rot_used_round == b.round or actor.is_rooted or actor.is_stunned:
            return False
        rot = actor.skills.get("actives.rotation")
        if rot is None:
            return False
        ok, ap_c, _ = self._can_afford(b, actor, rot)
        if not ok:
            return False

        my_hp = actor.hp_pct
        has_sw = "effects.shieldwall" in actor.effects
        chief = next((c for c in b.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
        chief_tile = chief.tile if chief is not None else -1
        ap_after = actor.ap - ap_c
        use_g63_rot = self.p.get("g63_s10_scourge_rot", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5
        has_exploit_rot = use_g63_rot and my_zoc > 0 and any(
            b.actors[eid].alive and b.tile_dist(actor.tile, b.actors[eid].tile) == 1 for eid in actor.exploit_opponents
        )
        is_eternal_champ = (not use_g63_rot) or (b.oath != 2)

        best_nb = -1
        best_ally: Optional[ActorState] = None
        best_score = 0.0

        for d in range(6):
            nb = b.neighbors[actor.tile, d]
            if nb < 0 or abs(b.levels[nb] - b.levels[actor.tile]) > 1:
                continue
            oid = b.occ_actor[nb]
            if oid < 0:
                continue
            ally = b.actors[oid]
            if not ally.alive or ally.side != actor.side or ally.is_rooted or ally.imm_kb:
                continue
            ally_zoc = b.zoc_count_at(nb, ally.side)
            is_chief = "isChief" in ally.flags
            if b.hazard_turns[nb] > 0 and not is_chief:
                continue
            if has_sw and not (is_chief and ally_zoc > 0):
                continue

            sc = 0.0
            # Priority 1: Rescue Mentor from ZoC onto strictly safer tile!
            if is_chief and ally_zoc > 0 and (my_zoc < ally_zoc if is_champ else my_zoc == 0):
                sc = (
                    ((1550.0 if my_zoc == 0 else 1380.0) + ally_zoc * 150.0 + (1.0 - ally.hp_pct) * 300.0)
                    if is_champ
                    else (1400.0 + ally_zoc * 100.0 + (1.0 - ally.hp_pct) * 200.0)
                )
            elif ally_zoc > 0 and not has_exploit_rot:
                ally_hp = ally.hp_pct
                holding_wall = "effects.shieldwall" in ally.effects or "effects.spearwall" in ally.effects
                if holding_wall and ally_hp >= 0.35:
                    continue
                ally_fragile = ally.is_armed_ranged or "actives.bgp_necro_raise" in ally.skills or "actives.raise_undead" in ally.skills
                ally_reach2 = (not ally.has_shield) and ally.ideal_range >= 2
                ally_is_summon = ally.faction == 2 and not ally.is_lich
                if not is_champ:
                    if my_zoc == 0 and not ally_is_summon and ally.faction == 1:
                        if ally_fragile or ally_reach2:
                            sc = 920.0 + ally_zoc * 50.0 + (1.0 - ally_hp) * 150.0
                        elif not ally.has_shield and "undead" not in ally.flags and ally_hp <= 0.45 and ally_zoc >= 2:
                            sc = 780.0 + (1.0 - ally_hp) * 250.0
                # Priority 2: Peel for fragile/ranged, 2-tile Polearm (`ally_reach2`), or wounded human/permanent brother
                elif (
                    not ally_is_summon
                    and (ally_fragile or ally_reach2 or ally_hp < 0.55)
                    and (my_zoc == 0 if ally_reach2 else my_zoc < ally_zoc)
                    and my_hp >= (0.45 if (ally_fragile or ally_reach2) else ally_hp + 0.10)
                ):
                    sc = (980.0 if ally_fragile else (940.0 if ally_reach2 else 880.0)) + (1.0 - ally_hp) * 260.0 + (ally_zoc - my_zoc) * 80.0
                # Priority 3: Breakthrough past a blocking disposable summon (`ally_is_summon`) from `my_zoc == 0` (Eternal Champion Lich King ONLY, never 0-swing)!
                elif is_champ and is_eternal_champ and my_zoc == 0 and (
                    ally_is_summon
                    or (
                        self.p.get("lich_rot_breakthrough", 0.0) >= 0.5
                        and not ally.has_shield
                        and not ally_fragile
                        and not ally_reach2
                        and ("undead" in ally.flags or ((actor.possessed_turns > 0 or actor.infusion_turns > 0) and my_hp >= ally_hp))
                    )
                ):
                    prey_adj = False
                    hvt_adj = False
                    chief_threat_adj = False
                    adj_enemies = 0
                    for d2 in range(6):
                        n2 = b.neighbors[nb, d2]
                        if n2 < 0 or b.occ_actor[n2] < 0 or abs(b.levels[n2] - b.levels[nb]) > 1:
                            continue
                        occ = b.actors[b.occ_actor[n2]]
                        if occ.alive and occ.side != actor.side and occ.morale != MORALE_FLEEING:
                            adj_enemies += 1
                            if occ.prey_turns > 0:
                                prey_adj = True
                            if occ.is_armed_ranged or "actives.rally_the_troops" in occ.skills or "actives.raise_undead" in occ.skills:
                                hvt_adj = True
                            if chief_tile >= 0 and b.tile_dist(n2, chief_tile) <= 2:
                                chief_threat_adj = True
                    if adj_enemies > 0 and (chief_threat_adj or (adj_enemies <= 2 and my_hp >= 0.45)):
                        sc = (
                            (700.0 if ally_is_summon else 560.0)
                            + (180.0 if prey_adj else 0.0)
                            + (160.0 if hvt_adj else 0.0)
                            + (220.0 if chief_threat_adj else 0.0)
                            + (120.0 if ap_after >= 4 else 0.0)
                            + min(2, adj_enemies) * 40.0
                        )
            if sc > best_score:
                best_score = sc
                best_nb = nb
                best_ally = ally

        if best_nb >= 0 and best_ally is not None:
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", rot.id, best_nb)
            t_me = actor.tile
            actor.tile = best_nb
            best_ally.tile = t_me
            b.occ_actor[best_nb] = actor.uid
            b.occ_actor[t_me] = best_ally.uid
            b.mark_pos_dirty()
            actor.ap = max(0, actor.ap - ap_c)
            actor.effects.discard("effects.shieldwall")
            best_ally.effects.discard("effects.shieldwall")
            actor.lich_rot_used_round = b.round
            b.check_and_mark_company_contact()
            return True
        return False

    def _pale_formation_first_step(self, b: HeadlessBattle, actor: ActorState, goal_tile: int, stop_range: int = 0) -> int:
        """Exact port of `pale_formation_move.firstStep` (`pale_formation_move.nut:34-42`)."""
        if stop_range == 0:
            target_goal = goal_tile
        else:
            # Best empty tile within `stop_range` of `goal_tile` (`abs(lvl) <= 1`) closest to `actor.tile`
            target_goal = -1
            best_d = 999
            for d in range(6):
                nb = b.neighbors[goal_tile, d]
                if nb >= 0 and b.occ_actor[nb] < 0 and b.static_blocked[nb] == 0 and abs(b.levels[nb] - b.levels[goal_tile]) <= 1:
                    dd = b.tile_dist(actor.tile, nb)
                    if dd < best_d:
                        best_d = dd
                        target_goal = int(nb)
            if target_goal < 0:
                return -1

        if target_goal == actor.tile:
            return -1
        _, path = find_approach_path_dijkstra(
            actor.tile, target_goal, actor.side,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 4,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            b.dist_mat,
        )
        if len(path) == 0:
            return -1
        first = int(path[0])
        if first == actor.tile or b.occ_actor[first] >= 0 or b.static_blocked[first] == 1 or b.tile_dist(actor.tile, first) != 1:
            return -1
        step_ap = int(actor.move_ap_costs()[b.tile_types[first]]) + max(0, int(b.levels[first]) - int(b.levels[actor.tile])) * actor.lvl_ap
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        step_fat = int(actor.fat_costs[b.tile_types[first]]) + max(0, int(b.levels[first]) - int(b.levels[actor.tile])) * actor.lvl_fat
        if actor.ap < step_ap or avail_fat < step_fat:
            return -1
        return first

    def _try_pale_formation_move(self, b: HeadlessBattle, actor: ActorState, active_enemies: List[ActorState], allow_lich_close_fallback: bool = False) -> bool:
        """Exact port of `pale_formation_move.onEvaluate` + `regroup` + `reinforce` (`pale_formation_move.nut:44-159`)."""
        if not (actor.is_lich or actor.is_formation_summon):
            return False
        if not b.company_contact:
            actor.form_joined = False
        if actor.form_joined or actor.is_rooted or actor.ap < 2:
            return False
        bros = b.field_brothers()
        if not bros:
            b.company_contact = True
            return False
        if b.zoc_count_at(actor.tile, actor.side) > 0:
            if b.company_contact:
                actor.form_joined = True
            return False

        anchor, g_tiles = b.formation_group(bros)
        if anchor < 0 or not g_tiles:
            return False

        threats = [
            (e.tile, min(b.tile_dist(gt, e.tile) for gt in g_tiles), e)
            for e in active_enemies
        ]

        if b.company_contact and actor.is_lich and threats:
            min_td = min(b.tile_dist(actor.tile, et) for et, _, _ in threats)
            if min_td <= 1:
                actor.form_joined = True
                return False
            if min_td <= 6:
                if self.p.get("g61_lich_unblock", 0.0) >= 0.5 and b.oath != 2:
                    if not allow_lich_close_fallback:
                        return False
                else:
                    actor.form_joined = True
                    return False

        if actor.form_visited_round != b.round:
            actor.form_visited_round = b.round
            actor.form_visited_tiles.clear()
        actor.form_visited_tiles.add(actor.tile)

        next_t = -1
        if not b.company_contact:
            # `regroup`: Disposable summons screen 1-2 hexes ahead (`max_lead = 1..2`), while Lich King holds `max_lead = 0`!
            nearest = min(b.tile_dist(gt, actor.tile) for gt in g_tiles)
            is_disp = not actor.is_lich
            enemy_rng = sum(1 for _, _, e in threats if e.is_armed_ranged)
            max_lead = (2 if enemy_rng >= 3 else 1) if is_disp else 0
            lead = max((front - b.tile_dist(actor.tile, et) for et, front, _ in threats), default=0)
            if lead <= max_lead and nearest <= 2 and b.tile_dist(actor.tile, anchor) <= 3 and (not is_disp or lead >= 1):
                return False

            seen: Set[int] = set()
            cands: List[Tuple[float, int]] = []
            for gt in g_tiles:
                for t_cand in [gt] + [int(b.neighbors[gt, d]) for d in range(6) if b.neighbors[gt, d] >= 0]:
                    if t_cand in seen or b.occ_actor[t_cand] >= 0 or b.static_blocked[t_cand] == 1:
                        continue
                    seen.add(t_cand)
                    t_lead = max((front - b.tile_dist(t_cand, et) for et, front, _ in threats), default=0)
                    if t_lead > max_lead or not self._is_safe_champion_step(b, actor, t_cand, actor.tile, 0):
                        continue
                    screen_pref = (-2.4 * t_lead) if (is_disp and max_lead > 0 and t_lead >= 1) else 0.0
                    cost = b.tile_dist(actor.tile, t_cand) + 0.75 * b.tile_dist(t_cand, anchor) + screen_pref
                    cands.append((cost, t_cand))
            cands.sort()
            for _, cand_t in cands:
                first = self._pale_formation_first_step(b, actor, cand_t, stop_range=0)
                if first >= 0:
                    f_lead = max((front - b.tile_dist(first, et) for et, front, _ in threats), default=0)
                    if f_lead <= max(lead, max_lead) and self._is_safe_champion_step(b, actor, first, actor.tile, 0):
                        next_t = first
                        break
        else:
            # `reinforce`
            rng = max(1, actor.ideal_range)
            if self.p.get("g63_s10_scourge_rot", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5:
                max_zones = (2 if b.oath != 2 else 1) if actor.is_lich else 3
            else:
                max_zones = 2 if actor.is_lich else 3
            if not threats and b.contact_tile >= 0:
                threats = [(b.contact_tile, 0, None)]
            scored_th: List[Tuple[float, int]] = []
            for et, front, foe_obj in threats:
                if b.tile_dist(actor.tile, et) <= rng and abs(b.levels[actor.tile] - b.levels[et]) <= 1:
                    actor.form_joined = True
                    return False
                hvt_disc = 0
                if foe_obj is not None:
                    if foe_obj.is_armed_ranged or "actives.rally_the_troops" in foe_obj.skills or "actives.raise_undead" in foe_obj.skills:
                        hvt_disc = 3
                    elif front <= 2 and ("racial.champion" in foe_obj.effects or self._unit_offense_threat(foe_obj) >= 1.30):
                        hvt_disc = 2
                cost = b.tile_dist(actor.tile, et) + (0 if front <= 2 else 3) - hvt_disc
                scored_th.append((float(cost), et))
            scored_th.sort()
            for _, et in scored_th:
                first = self._pale_formation_first_step(b, actor, et, stop_range=rng)
                if first >= 0 and self._is_safe_champion_step(b, actor, first, actor.tile, max_zones):
                    next_t = first
                    break

        if next_t < 0 or next_t in actor.form_visited_tiles:
            return False
        step_ap = int(actor.move_ap_costs()[b.tile_types[next_t]]) + max(0, int(b.levels[next_t]) - int(b.levels[actor.tile])) * actor.lvl_ap
        step_fat = int(actor.fat_costs[b.tile_types[next_t]]) + max(0, int(b.levels[next_t]) - int(b.levels[actor.tile])) * actor.lvl_fat
        b.move_actor_along_path(actor, next_t, step_ap, step_fat, 1)
        return True

    def _undead_target_value(self, b: HeadlessBattle, actor: ActorState, target: ActorState, sk: Optional[SkillState], from_tile: Optional[int] = None) -> float:
        """Exact port of `champion_ai.nut:undeadTargetPriority` + `championAttackScore` + Lich `scoreFocusTarget`."""
        base_v = super().query_target_value(b, actor, target, sk=sk, from_tile=from_tile)
        if base_v <= 0.0:
            return base_v
        if actor.is_lich:
            base_v = self._apply_crown_focus_multipliers(b, actor, target, sk, from_tile, base_v)
        elif self.p.get("minion_smart_focus", 0.0) >= 0.5:
            base_v = self._apply_crown_focus_multipliers(b, actor, target, sk, from_tile, base_v)

        if target.morale == MORALE_FLEEING:
            return base_v

        is_champ = actor.is_lich
        prio = 0.85 if target.prey_turns > 0 else 0.0
        if target.is_stunned:
            prio *= 0.5
        else:
            chief = next((c for c in b.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
            if chief is not None:
                d_ch = b.tile_dist(target.tile, chief.tile)
                ch_lvl_ok = abs(b.levels[target.tile] - b.levels[chief.tile]) <= 1
                if d_ch == 1 and ch_lvl_ok:
                    ch_hurt = chief.hp_pct <= 0.75 or b.zoc_count_at(chief.tile, 0) >= 2
                    prio = max(prio, (3.8 if is_champ else 2.6) if ch_hurt else (2.8 if is_champ else 2.0))
                elif d_ch == 2 and ch_lvl_ok:
                    prio = max(prio, (1.85 if is_champ else 1.45) if chief.hp_pct <= 0.65 else (1.30 if is_champ else 1.10))
                elif d_ch == 3 and b.zoc_count_at(target.tile, target.side) == 0:
                    prio = max(prio, 1.25 if is_champ else 1.05)

            for bro in b.field_brothers():
                if bro.is_armed_ranged and b.tile_dist(target.tile, bro.tile) <= 1:
                    prio = max(prio, 0.90)
                    break

            off_thr = self._unit_offense_threat(target)
            if "actives.raise_undead" in target.skills or "actives.horror" in target.skills or "actives.miasma" in target.skills:
                prio = max(prio, 1.85)
            elif "actives.rally_the_troops" in target.skills or target.cls in ("standard_bearer", "rf_sergeant", "rf_marshal"):
                prio = max(prio, 1.12)
            elif target.is_armed_ranged:
                prio = max(prio, 0.95)
            elif not target.has_shield and ((target.main is not None and target.main.is_2h) or off_thr >= 1.15):
                prio = max(prio, 0.85)

            if target.cls == "rf_squire":
                if any(e.alive and e.side == target.side and e.cls in ("knight", "rf_knight_anointed") for e in b.actors):
                    prio *= 0.25

            if not target.is_turn_done and target.ap >= 4:
                prio += 0.30
            if target.hp_pct <= 0.50:
                prio += (0.55 - target.hp_pct) * 0.95
            if target.body_armor_max > 30 and target.body_armor <= 10:
                prio += 0.25
            if self.p.get("g61_oath_r23_tempo", 0.0) >= 0.5:
                if b.oath == 1 and is_champ and "effects.bgp_graft_bone" not in actor.effects:
                    # Champion Lich without Bone Armor prioritizes finishing adjacent wounded non-ghost foes to spawn its own graft corpse!
                    if target.hp_pct <= 0.48 and "ghost" not in target.flags and b.tile_dist(actor.tile, target.tile) <= 1:
                        prio += 0.35

        use_sk = sk or self._best_primary_attack_skill(actor)
        to_hit = b.calc_hitchance(actor, target, use_sk, from_tile=from_tile) if use_sk is not None else 55
        exp_hp = b.expected_damage_against(actor, target, use_sk)[0] if use_sk is not None else 25.0
        is_lethal = to_hit >= 40 and exp_hp >= target.hp
        if is_lethal:
            prio = max(prio, 1.05)
        conf = (to_hit - 20) / 15.0 if prio > 1.0 else (to_hit - 25) / 25.0
        prio *= max(0.0, min(1.0, conf))
        mult = max(0.20, 1.0 + prio)
        if use_sk is not None and not use_sk.is_ranged and not is_lethal and prio < 2.5 and use_sk.id != "actives.split_shield":
            if ("effects.shieldwall" in target.effects and to_hit < 55) or to_hit < 35:
                mult *= 0.45
            elif target.body_armor >= 200 and target.has_shield and to_hit < 65:
                mult *= 0.72
        return base_v * mult

    def _try_undead_melee_attack(self, b: HeadlessBattle, actor: ActorState) -> bool:
        atk_skills = [sk for sk in actor.skills.values() if sk.is_atk and not sk.is_ranged and sk.id not in UTILITY_ATTACK_IDS]
        if not atk_skills:
            return False
        best_single: Optional[Tuple[SkillState, ActorState]] = None
        best_sc = -9999.0
        for sk in atk_skills:
            ok, ap_c, _ = self._can_afford(b, actor, sk)
            if not ok:
                continue
            ap_eff = 1.35 if ap_c <= 4 and actor.ap >= ap_c * 2 else 1.0
            for e in b.actors:
                if not e.alive or e.side == actor.side:
                    continue
                d = b.tile_dist(actor.tile, e.tile)
                if d < sk.min_r or d > sk.max_r or abs(b.levels[e.tile] - b.levels[actor.tile]) > sk.max_lvl:
                    continue
                if sk.id in ("actives.decapitate", "actives.exesword_decapitate") and e.hp_pct > 0.58:
                    continue
                at_m_dk = float(self.p.get("g75_endgame_anti_turtle", 0.0))
                if (0.5 <= at_m_dk < 2.5) and sk.id in ("actives.decapitate", "actives.exesword_decapitate") and e.body_armor >= 60:
                    if b.expected_damage_against(actor, e, sk)[0] * 1.05 < e.hp:
                        continue
                val = self._undead_target_value(b, actor, e, sk) * ap_eff
                if self.p.get("g61_lich_unblock", 0.0) >= 0.5 and sk.id in ("actives.decapitate", "actives.exesword_decapitate"):
                    if "undead" in e.flags and "skeleton" not in e.flags and "ghost" not in e.flags:
                        if b.expected_damage_against(actor, e, sk)[0] >= e.hp * 0.85:
                            val *= 1.38
                if val > best_sc:
                    best_sc = val
                    best_single = (sk, e)
        if best_single is not None and best_sc > 0.0:
            sk, tgt = best_single
            self._consume_skill_cost_and_ammo(b, actor, sk)
            b.execute_attack_hit(actor, tgt, sk, allow_diversion=False)
            return True
        return False

    def _try_undead_shieldwall_discipline(self, b: HeadlessBattle, actor: ActorState, enemies: List[ActorState], pre_attack: bool) -> bool:
        """Exact port of `formation_ai.nut:236-278` Shieldwall discipline for Lich King & summoned/raised undead."""
        sw = actor.skills.get("actives.shieldwall")
        if sw is None or not actor.has_shield or "effects.shieldwall" in actor.effects:
            return False
        ok, _, _ = self._can_afford(b, actor, sw)
        if not ok:
            return False

        active_e = [e for e in enemies if e.morale != MORALE_FLEEING and not e.is_stunned]
        melee_adj = sum(
            1 for e in active_e
            if not e.is_armed_ranged and b.tile_dist(actor.tile, e.tile) == 1 and abs(b.levels[actor.tile] - b.levels[e.tile]) <= 1
        )
        if actor.is_rooted and melee_adj == 0:
            return False

        n_act_e = sum(1 for e in enemies if e.morale != MORALE_FLEEING)
        hp_pct = actor.hp_pct
        is_champ = actor.is_lich
        is_true_lich = actor.is_promoted_lich
        oath_diff = self.p.get("g61_oath_r23_tempo", 0.0) >= 0.5
        # Champion's Lich (`b.oath != 2`) has Eternal Guard auto-revive & 16-AP Infusion; Scourge's Coffin Pet (`b.oath == 2`) is mortal (`9 AP`)!
        is_eternal_champ = is_true_lich and (not oath_diff or b.oath != 2)

        if melee_adj == 0:
            if is_true_lich or pre_attack:
                return False
            if n_act_e <= 3 and hp_pct >= 0.50:
                return False
            within2 = sum(1 for e in active_e if not e.is_armed_ranged and b.tile_dist(actor.tile, e.tile) <= 2)
            if within2 < 2:
                return False
        else:
            # Turn-order discipline (`hasThreatBeforeNextTurn`): skip Shieldwall if zero enemies in reach act before our next turn!
            my_next_init = actor.effective_initiative() * (0.75 if actor.wait_spent else 1.0)
            threat_before = any(
                b.tile_dist(actor.tile, e.tile) <= max(1, e.ideal_range)
                and ((not e.is_turn_done and e.ap >= 4) or e.effective_initiative() > my_next_init)
                for e in active_e
                if not e.is_armed_ranged
            )
            if not threat_before:
                return False
            if not is_champ and n_act_e <= 3 and hp_pct >= 0.50:
                return False

        # Gen 60/61 Offense-First Eternal Lich King vs Day-2 mortal small pet (`bgp_pet_skeleton_light`, allowed to Shieldwall when engaged!):
        pri_sk = self._best_primary_attack_skill(actor)
        can_adj_atk = (
            pri_sk is not None
            and actor.ap >= pri_sk.ap
            and any(
                e.alive and e.side != actor.side and pri_sk.min_r <= b.tile_dist(actor.tile, e.tile) <= pri_sk.max_r
                and abs(b.levels[actor.tile] - b.levels[e.tile]) <= pri_sk.max_lvl
                for e in enemies
            )
        )
        # Gen 77 (#1 `g77_r01_lich_tiered_sw`): Threat-tiered Lich King Shieldwall discipline
        # - Against pure weak mobs (ordinary zombies/cutthroats/indebted/thralls), forbid burning 4 AP + 20 Fat on Shieldwall when able to attack.
        # - Against high-threat elites (champions/desert_devil/executioner/knights/rf_zombie_hero/heavy ranged focus), KEEP Shieldwall especially with high AP/Infusion (Shieldwall + 1-2 swings).
        r01_sw = self.p.get("g77_r01_lich_tiered_sw", 0.0) >= 0.5
        if r01_sw and is_true_lich and melee_adj >= 1:
            high_thr_adj = 0
            for e_t in active_e:
                if e_t.is_armed_ranged:
                    continue
                if b.tile_dist(actor.tile, e_t.tile) == 1 and abs(b.levels[actor.tile] - b.levels[e_t.tile]) <= 1:
                    if (
                        "racial.champion" in e_t.effects
                        or e_t.cls in (
                            "desert_devil", "executioner", "nomad_leader", "rf_zombie_hero", "rf_zombie_hero_bodyguard",
                            "knight", "rf_knight_anointed", "hedge_knight", "swordmaster", "orc_warlord",
                            "orc_berserker", "barbarian_champion", "unhold", "lindwurm", "assassin",
                        )
                        or self._unit_offense_threat(e_t) >= 1.25
                    ):
                        high_thr_adj += 1
            ranged_focus_lich = sum(
                1 for e_r in active_e
                if e_r.is_armed_ranged and b.has_usable_ammo(e_r) and b.zoc_count_at(e_r.tile, e_r.side) == 0
                and b.tile_dist(actor.tile, e_r.tile) <= 7
            )
            if high_thr_adj == 0 and ranged_focus_lich < 3 and hp_pct > 0.35 and can_adj_atk:
                return False
            if (high_thr_adj >= 1 or ranged_focus_lich >= 3) and (actor.infusion_turns > 0 or actor.ap >= 8) and hp_pct <= 0.88:
                if b.trace_actions and b.round <= 4:
                    b.record_trace(actor, "skill", sw.id, actor.tile)
                self._consume_skill_cost_and_ammo(b, actor, sw)
                actor.effects.add("effects.shieldwall")
                if is_champ:
                    b.stats["p_sw"] += 1
                return True

        lich_sw_m = float(self.p.get("g75_lich_heavy_surround_sw", 0.0))
        lich_heavy_sw = (
            lich_sw_m >= 0.5
            and is_true_lich
            and actor.ap <= 6
            and n_act_e >= 5
            and ((melee_adj >= 3 and hp_pct <= 0.75) or (lich_sw_m >= 1.5 and melee_adj >= 4))
        )
        if is_true_lich and melee_adj >= 1 and hp_pct >= (0.32 if n_act_e <= 4 else 0.42) and not lich_heavy_sw:
            if can_adj_atk:
                return False
            if n_act_e <= 3 and hp_pct >= 0.50:
                return False

        # Gen 75 (`g75_endgame_anti_turtle`): Disposable summoned undead NEVER pick pre-attack Shieldwall over attacking in endgame (`n_act_e <= 4`)!
        at_m_sw = float(self.p.get("g75_endgame_anti_turtle", 0.0))
        if (0.5 <= at_m_sw < 3.5) and pre_attack and actor.is_summon and not is_champ and n_act_e <= 4 and can_adj_atk:
            return False

        if melee_adj == 1:
            if is_true_lich:
                need = hp_pct <= 0.42
            elif is_champ:
                need = hp_pct <= 0.65 or (actor.hp_max <= 65 and actor.ap <= 5)
            else:
                need = hp_pct <= 0.45
            if not need:
                return False
        elif pre_attack and not is_champ and melee_adj == 2 and hp_pct >= 0.68 and can_adj_atk:
            return False

        if b.trace_actions and b.round <= 4:
            b.record_trace(actor, "skill", sw.id, actor.tile)
        self._consume_skill_cost_and_ammo(b, actor, sw)
        actor.effects.add("effects.shieldwall")
        if is_champ:
            b.stats["p_sw"] += 1
        return True

    def _try_champion_engagement_plan(self, b: HeadlessBattle, actor: ActorState, active_enemies: List[ActorState]) -> bool:
        """Exact port of `champion_ai.nut:planChampionEngagement` + anti-corner-pocket guard (`champion_ai.nut:205-419`)."""
        if b.zoc_count_at(actor.tile, actor.side) > 0 or actor.is_rooted:
            return False
        pri_sk = self._best_primary_attack_skill(actor)
        if pri_sk is None:
            return False
        ap_budget = actor.ap - pri_sk.ap
        avail_fat = max(0, actor.fat_max - actor.fat - pri_sk.fat) if actor.uses_fatigue() else 999
        is_champ = actor.is_lich
        # Only Champion's 16-AP Possessed+Infused Eternal-Guard Lich King (`b.oath == 1`) unlocks `max_zones = 2` & `max_step = 3`;
        # Scourge's mortal 9-AP Coffin Pet (`b.oath == 2`, NO Eternal Guard!) strictly keeps conservative `max_zones = 1` & `max_step = 2`!
        lich_unblock = self.p.get("g61_lich_unblock", 0.0) >= 0.5 and b.oath != 2
        lich_buffed = is_champ and b.oath != 2 and actor.possessed_turns > 0 and actor.infusion_turns > 0
        max_zones = (2 if (lich_unblock and lich_buffed) else 1) if is_champ else 3
        max_step_tiles = min(3, max(2, ap_budget // 2)) if (lich_unblock and lich_buffed) else 2

        if ap_budget >= 2 and avail_fat >= 0:
            best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                actor.tile, actor.side, ap_budget, avail_fat,
                actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            )
            chief = next((c for c in b.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
            chief_tile = chief.tile if chief is not None else -1
            guard = chief_tile >= 0 and b.zoc_count_at(chief_tile, 0) > 0

            best_dest = -1
            best_val = 0.0
            min_hit_req = 25 if not is_champ else 35
            champ_cands: List[Tuple[float, int, ActorState, int]] = []
            use_champ_ro = is_champ and self.p.get("g61_micro_rollout_22ply", 0.0) >= 0.5

            use_sum_adapt = self.p.get("g63_s4_summon_adapt", 0.0) >= 0.5
            reach2_sum = use_sum_adapt and not is_champ and pri_sk.max_r >= 2 and not actor.has_shield
            for e in active_enemies:
                if b.tile_dist(actor.tile, e.tile) > pri_sk.max_r + max_step_tiles:
                    continue
                if b.calc_hitchance(actor, e, pri_sk) < min_hit_req:
                    continue
                tv = self._undead_target_value(b, actor, e, pri_sk)
                is_hvt = e.is_armed_ranged or "actives.rally_the_troops" in e.skills or "actives.raise_undead" in e.skills
                near_master = chief_tile >= 0 and b.tile_dist(e.tile, chief_tile) <= 3

                if reach2_sum:
                    cand_nbs = [
                        t_nb for t_nb in range(b.n_tiles)
                        if pri_sk.min_r <= b.tile_dist(t_nb, e.tile) <= pri_sk.max_r
                        and b.tile_dist(actor.tile, t_nb) <= max_step_tiles
                    ]
                else:
                    cand_nbs = [int(b.neighbors[e.tile, d]) for d in range(6) if b.neighbors[e.tile, d] >= 0]

                for nb in cand_nbs:
                    if nb < 0 or nb == actor.tile or int(best_ap[nb]) > ap_budget or int(best_steps[nb]) > max_step_tiles:
                        continue
                    at_m_cp = float(self.p.get("g75_endgame_anti_turtle", 0.0))
                    if (0.5 <= at_m_cp < 3.5) and getattr(actor, "form_visited_round", -1) == b.round and nb in getattr(actor, "form_visited_tiles", ()):
                        continue
                    if b.tile_dist(actor.tile, nb) > max_step_tiles or abs(b.levels[nb] - b.levels[e.tile]) > pri_sk.max_lvl:
                        continue
                    if not self._is_safe_champion_step(b, actor, nb, actor.tile, max_zones):
                        continue
                    cand = tv / (1.0 + 0.15 * int(best_ap[nb])) * (0.85 if b.levels[nb] < b.levels[e.tile] else 1.0)
                    has_ally_adj = any(
                        b.neighbors[nb, d2] >= 0 and b.occ_actor[b.neighbors[nb, d2]] >= 0
                        and b.actors[b.occ_actor[b.neighbors[nb, d2]]].side == actor.side
                        for d2 in range(6)
                    )
                    if has_ally_adj:
                        cand *= 1.15
                    if not is_champ:
                        if is_hvt:
                            cand *= 1.60
                        if near_master:
                            cand *= 1.50
                        nb_z = b.zoc_count_at(nb, actor.side)
                        if reach2_sum:
                            cand *= 1.35 if nb_z == 0 else 0.55
                        elif nb_z >= 2:
                            cand *= 1.25
                    if guard and chief_tile >= 0 and b.tile_dist(nb, chief_tile) > b.tile_dist(actor.tile, chief_tile):
                        cand *= 0.55
                    if use_champ_ro:
                        nsw_ch = max(1, (actor.ap - int(best_ap[nb])) // max(1, pri_sk.ap))
                        champ_cands.append((cand, int(nb), e, min(3, nsw_ch)))
                    if cand > best_val:
                        best_val = cand
                        best_dest = int(nb)

            if use_champ_ro and len(champ_cands) >= 2:
                champ_cands.sort(key=lambda x: x[0], reverse=True)
                top_ch = [c for c in champ_cands[:4] if c[0] >= champ_cands[0][0] * 0.76]
                if len(top_ch) >= 2:
                    evs_ch = [self.eval_22ply_micro_rollout(b, actor, nb_c, e_c, pri_sk, nsw_c) for _, nb_c, e_c, nsw_c in top_ch]
                    mean_ch = sum(evs_ch) / float(len(evs_ch))
                    best_ch_tot = -99999.0
                    for (c_sc, nb_c, _, _), ev_i in zip(top_ch, evs_ch):
                        ro_delta = ev_i - mean_ch
                        tot_ch = c_sc * (1.0 + max(-0.15, min(0.18, ro_delta * 0.0085)))
                        if tot_ch > best_ch_tot:
                            best_ch_tot = tot_ch
                            best_dest = nb_c

            if best_dest >= 0:
                b.move_actor_along_path(actor, best_dest, int(best_ap[best_dest]), int(best_fat[best_dest]), int(best_steps[best_dest]))
                return True

        # Fallback multi-hex `EngageMelee` with `champion_ai.nut:391-419` Lich King corner-pocket protection!
        max_z = 2 if is_champ else 3
        if is_champ:
            avail_f2 = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
            b_ap, b_fat, b_st, _ = compute_reachable_dijkstra(
                actor.tile, actor.side, actor.ap, avail_f2,
                actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            )
            best_d = -1
            best_sc = -9999.0
            for t in range(b.n_tiles):
                ap_c = int(b_ap[t])
                if ap_c > actor.ap or t == actor.tile:
                    continue
                dist_mv = b.tile_dist(actor.tile, t)
                dz = b.zoc_count_at(t, actor.side)
                adj_allies = sum(
                    1 for d2 in range(6)
                    if b.neighbors[t, d2] >= 0 and b.occ_actor[b.neighbors[t, d2]] >= 0
                    and b.occ_actor[b.neighbors[t, d2]] != actor.uid
                    and b.actors[b.occ_actor[b.neighbors[t, d2]]].side == actor.side
                )
                d2_enemies = sum(1 for e in active_enemies if b.tile_dist(t, e.tile) == 2)
                if lich_unblock and lich_buffed:
                    if dz >= 3 or (dist_mv >= 3 and ((dz >= 2 and adj_allies == 0) or (dz >= 1 and adj_allies == 0 and d2_enemies >= 2))):
                        continue
                else:
                    if (dz >= 3 and adj_allies == 0) or (dist_mv >= 3 and (dz >= 2 or (dz >= 1 and adj_allies <= 1 and d2_enemies >= 2))):
                        continue
                best_tgt = -9999.0
                for e in active_enemies:
                    if pri_sk.min_r <= b.tile_dist(t, e.tile) <= pri_sk.max_r and abs(b.levels[t] - b.levels[e.tile]) <= pri_sk.max_lvl:
                        tv = self._undead_target_value(b, actor, e, pri_sk, from_tile=t)
                        if actor.ap - ap_c >= pri_sk.ap:
                            tv *= 1.42
                        best_tgt = max(best_tgt, tv)
                if best_tgt > -9000.0:
                    sc = best_tgt + b.levels[t] * 7.5 + adj_allies * 5.0 - max(0, dz - 1) * 14.0 - ap_c * 1.1
                    if sc > best_sc:
                        best_sc = sc
                        best_d = t
            if best_d >= 0:
                b.move_actor_along_path(actor, best_d, int(b_ap[best_d]), int(b_fat[best_d]), int(b_st[best_d]))
                return True
        return bool(self._try_engage_melee(b, actor, allow_protect=True, max_safe_zoc=max_z))

    def step_pale_animal_or_lich(self, b: HeadlessBattle, actor: ActorState):
        """1:1 state machine for `Faction.PlayerAnimals` (Lich King, PaleFormation summons, raised corpses, and warhounds)."""
        if not actor.alive or actor.ap < 2:
            return "END"
        if actor.is_pet and not actor.is_lich and "undead" not in actor.flags:
            return super().step_turn(b, actor)

        is_form = actor.is_lich or actor.is_formation_summon
        if is_form:
            b.check_and_mark_company_contact()
            if not b.company_contact:
                actor.form_joined = False

        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        enemies = [e for e in b.actors if e.alive and e.side != actor.side]
        if not enemies:
            return "END"
        active_enemies = [e for e in enemies if e.morale != MORALE_FLEEING] or enemies

        # 1. BreakFree when rooted (Gen 73 `g73_smart_break_free`: allow engaged low-MDef/7-AP/lethal undead to strike first!)
        if actor.is_rooted and actor.ap >= 4:
            if not (hasattr(self, "_should_defer_break_free") and self._should_defer_break_free(b, actor, my_zoc)):
                return super().step_turn(b, actor)

        # 1b. Gen 63 (#8): `PaleUndeadWait` (Order=18, before Rotation & Movement!)
        # Eternal Champion Lich King (~150 Init) yields Phase 1 so Mentor casts `Possess` + `Infusion` -> 16 AP same round!
        use_g63_udw_lich = self.p.get("g63_s8a_lich_wait", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5
        use_g63_udw_sum = self.p.get("g63_s8b_sum_wait", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5
        use_g63_udw = use_g63_udw_lich or use_g63_udw_sum
        has_exploit_ud = use_g63_udw and my_zoc > 0 and any(
            b.actors[eid].alive and b.tile_dist(actor.tile, b.actors[eid].tile) == 1 for eid in actor.exploit_opponents
        )
        has_phase1_after_ud = False
        if use_g63_udw and not actor.wait_spent and not has_exploit_ud and actor.ap >= 4:
            bef_e_u, bef_a_u, _ = self._inspect_pre_slot_turn_queue(b, actor)
            has_phase1_after_ud = any(not u.wait_spent for u in bef_e_u) or any(not u.wait_spent for u in bef_a_u)
            if (
                use_g63_udw_lich
                and has_phase1_after_ud
                and actor.is_lich
                and b.oath != 2
                and my_zoc == 0
                and actor.ap >= actor.dynamic_ap_max()
                and actor.tiles_moved_this_turn == 0
                and min((b.tile_dist(actor.tile, e.tile) for e in active_enemies), default=99) >= 4
            ):
                chief_u = next((c for c in b.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
                if (
                    chief_u is not None
                    and not chief_u.is_turn_done
                    and not chief_u.is_stunned
                    and chief_u.ap >= 3
                    and (chief_u.fat_max - chief_u.fat) >= 15
                    and b.zoc_count_at(chief_u.tile, 0) == 0
                ):
                    d_cm = b.tile_dist(actor.tile, chief_u.tile)
                    any_pos_u = any(u.alive and u.side == 0 and u.possessed_turns > 0 for u in b.actors)
                    need_pos_u = actor.possessed_turns == 0 and not any_pos_u and "actives.possess_undead" in chief_u.skills and d_cm <= 8
                    need_inf_u = (
                        actor.infusion_turns == 0
                        and "actives.bgp_necro_infusion" in chief_u.skills
                        and d_cm <= 8
                        and (b.round <= 3 or actor.hp_pct <= 0.60)
                    )
                    if need_pos_u or need_inf_u:
                        return "WAIT"

        # 2. `PaleChampionRotation` (Order=20, runs BEFORE Shieldwall & Attacks!) or Summoned Skeleton rescue Rotation
        if actor.is_lich or (self.p.get("g63_s4_summon_adapt", 0.0) >= 0.5 and is_form and "actives.rotation" in actor.skills):
            if self._try_pale_champion_rotation(b, actor, my_zoc):
                return True
        elif "actives.rotation" in actor.skills:
            if self._try_rotation_rescue(b, actor, my_zoc):
                return True

        # 3. Pre-Contact `PaleFormation` gate (`formation_ai.nut:167-228`)
        if is_form and not b.company_contact:
            p4_counter_hold_u = (
                self.p.get("g70_first_strike_vs_counter_ev", 0.0) >= 0.5
                and hasattr(self, "_assess_frontline_state")
                and self._assess_frontline_state(b).get("squad_contact_mode") == "COUNTER_HOLD"
            )
            allow_champ_strike = False
            if actor.is_lich and not p4_counter_hold_u:
                atk = self._best_primary_attack_skill(actor)
                if atk is not None:
                    max_step = max(0, (actor.ap - atk.ap) // 2)
                    bros = b.field_brothers()
                    for foe in active_enemies:
                        if b.tile_dist(actor.tile, foe.tile) <= max_step + atk.max_r:
                            has_screen = any(
                                u.alive and u.side == 0 and u.faction == 2 and not u.is_lich and b.tile_dist(u.tile, foe.tile) <= 2
                                for u in b.actors
                            ) or any(bro.has_shield and b.tile_dist(bro.tile, foe.tile) <= 2 for bro in bros)
                            if has_screen:
                                allow_champ_strike = True
                                break
            if not allow_champ_strike:
                if my_zoc == 0:
                    if self._try_pale_formation_move(b, actor, active_enemies):
                        return True
                    if self._try_undead_shieldwall_discipline(b, actor, enemies, pre_attack=False):
                        return True
                    if p4_counter_hold_u and not actor.wait_spent and not has_exploit_ud and actor.ap >= 4 and has_phase1_after_ud:
                        return "WAIT"
                    if use_g63_udw_sum and not actor.is_lich and not actor.wait_spent and not has_exploit_ud and actor.ap >= 4 and has_phase1_after_ud:
                        return "WAIT"
                    return "END"
                else:
                    if self._try_undead_shieldwall_discipline(b, actor, enemies, pre_attack=True):
                        return True
                    if self._try_split_shield(b, actor, smart_ev=actor.is_lich):
                        return True
                    if self._try_undead_melee_attack(b, actor):
                        return True
                    if self._try_undead_shieldwall_discipline(b, actor, enemies, pre_attack=False):
                        return True
                    return "END"

        # 4. Post-Contact `PaleFormation.reinforce` (for unjoined summons or Lich > 6 hexes from threats)
        if is_form and b.company_contact and not actor.form_joined:
            if self._try_pale_formation_move(b, actor, active_enemies):
                return True

        # 5. Undead pre-attack Shieldwall discipline (Offense-First Lich King!)
        if self._try_undead_shieldwall_discipline(b, actor, enemies, pre_attack=True):
            return True

        # 6. Immediate Melee Attack (`Split Shield` + `championAttackScore`)
        if self._try_split_shield(b, actor, smart_ev=(actor.is_lich and self.p.get("split_shield_ev", 0.0) >= 0.5)):
            return True
        if self._try_undead_melee_attack(b, actor):
            return True

        # 7. Leftover-AP Undead Shieldwall (`formation_ai.nut:251-276`: after attacks exhausted!)
        # Gen 73/74 (`g73_no_pingpong_and_pet_sw`):
        #   - modes 1,2,3: defer 0-ZoC Shieldwall after Step 8 + forbid Step 8 move while Shieldwall active
        #   - mode 5.0 (Gen 74 minimal fix): keep Step 7 untouched, ONLY forbid Step 8 move once Shieldwall is active!
        pp_m_u = float(self.p.get("g73_no_pingpong_and_pet_sw", 0.0))
        defer_sw0 = (0.5 <= pp_m_u < 3.5)
        lock_sw_move = defer_sw0 or (pp_m_u >= 4.5)
        if (not defer_sw0 or my_zoc > 0) and self._try_undead_shieldwall_discipline(b, actor, enemies, pre_attack=False):
            return True

        # 8. Engagement movement (`planChampionEngagement` + anti-corner-pocket `EngageMelee`, then `PaleFormation` fallback ONLY for Lich King if all direct slots blocked!)
        if my_zoc == 0 and not actor.is_rooted and (not lock_sw_move or "effects.shieldwall" not in actor.effects):
            if self._try_champion_engagement_plan(b, actor, active_enemies):
                return True
            if actor.is_lich and b.company_contact and not actor.form_joined and self.p.get("g61_lich_unblock", 0.0) >= 0.5:
                if self._try_pale_formation_move(b, actor, active_enemies, allow_lich_close_fallback=True):
                    return True
            if not enemies:
                rm_u = self._try_roam(b, actor)
                if rm_u:
                    return rm_u

        if defer_sw0 and my_zoc == 0 and self._try_undead_shieldwall_discipline(b, actor, enemies, pre_attack=False):
            return True

        # Gen 73 deferred leftover-AP BreakFree for undead that attacked/Shieldwalled first while rooted
        if self.p.get("g73_smart_break_free", 0.0) >= 0.5 and actor.is_rooted and not actor.is_stunned and actor.ap >= 4:
            return super().step_turn(b, actor)

        return "END"
