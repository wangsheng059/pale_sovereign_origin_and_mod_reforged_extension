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
from typing import Dict, List, Optional, Set, Tuple

import numpy as np

from .engine import (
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
    "sw_free_leftover_ap": 0.0,
    "ttr_blocked_mult": 0.90,
    "r1_even_wait": 1.0,
    "ranged_hold_fire_lane": 0.0,
    "polearm_step_hit_bonus": 1.22,
    "flank_dps_mult": 1.65,
    "dps_max_safe_zoc": 2.0,
    # Outnumbered frontline sync, Pet Unleash, Champion & Scourge EV parameters
    "pet_allow_rear_flank": 0.0,
    "outnum_tank_sync": 0.0,
    "xbow_take_aim": 0.0,
    "focus_cracked_armor": 1.0,
    "bow_bullseye_engaged": 0.0,
    "champ_reserve_graft_corpse": 0.0,
    "champ_endgame_melt": 0.0,
    "cshot_limit": 3.0,
    "cshot_min_cluster": 4.0,
    "curse_min_cluster": 4.0,
    "ce_high_hits": 4.0,
    "ce_min_undead": 4.0,
    # Gen 55/56 orthogonal EV switches
    "xbow_aim_precision": 1.0,
    "split_shield_ev": 0.0,
    "mentor_sniper_safe": 0.0,
    "undead_rot_rescue": 0.0,
    "undead_rot_safe": 0.0,
    "endgame_melt_v2": 0.0,
    "smart_lash_crush": 1.0,
    "ranged_high_ground": 0.0,
    "inzoc_armor_combo_wait": 0.0,
    "wounded_focus": 0.0,
    "pole_unshielded": 0.0,
    "cmd_banner_focus": 0.0,
    # Gen 57 Turn-Order + Enemy-Intent + Post-Wait-Slot switches
    "w1_guard_mid_last": 1.0,
    "w2_uphill_relent_bait": 1.0,
    "w3_outnum_polearm_sync": 1.0,
    "w4_safe_stance_expire": 1.0,
    "w5_decisive_r1_nowait": 0.0,
    # Gen 58 Role-Safe Rotation + Proactive Polearm Extraction & Frontline Threat-Hotspot Summon/Raise
    "fix_rotation_polearm_safe": 1.0,
    "summon_hotspot_screen": 1.0,
    "raise_hotspot_prio": 1.0,
    "form_hotspot_pull": 0.0,
    "mentor_pre_summon_step": 1.0,
    # Gen 59 7-AP Zombie Tactics, Mentor Stamina Reserve, Lich Breakthrough & Two-Sided Morale Regime
    "lich_rot_breakthrough": 0.0,
    "zombie_7ap_wait_infuse": 1.0,
    "mentor_fat_reserve": 0.0,
    "morale_regime_v2": 1.0,
    # Gen 60 Endgame Harvesting Speed Acceleration, Anti-Turtle Split Shield, Early Mentor Melt & Minion Smart Focus
    "eg_routing_exec": 1.0,
    "eg_anti_turtle_split": 0.0,
    "eg_mentor_early_melt": 0.0,
    "minion_smart_focus": 0.0,
    # Sim-to-Real 1:1 Parity: PaleFormation (CompanyContact / regroup / reinforce), PaleChampionRotation, max_r=1 screen(), & R1 Phase-2 advance
    "pale_formation_parity": 1.0,
    # Gen 61 Tactical Upgrades (Lich Unblock, Frontline 2H Infusion, Smart AoE vs Skill-1, Oath R2-R3 Tempo, 22-Ply Micro-Rollout)
    "g61_lich_unblock": 1.0,
    "g61_frontline_2h_infuse": 1.0,
    "g61_smart_aoe_skill1": 1.0,
    "g61_oath_r23_tempo": 1.0,
    "g61_micro_rollout_22ply": 1.0,
    "rollout_gamma": 0.52,
    "g61_ranged_2shot_safe": 0.0,
    "g61_endgame_harvest": 0.0,
    # Gen 62 Necro Corpse Split, Champion/Scourge Route Tactics, Hills/Anti-Necro & Universal Rollout
    "g62_corpse_val_split": 1.0,
    "g62_champ_corpse_discipline": 1.0,
    "g62_necro_hills_tactics": 1.0,
    "g62_hills_uphill_sw": 0.0,
    "g62_universal_rollout": 1.0,
    "g62_ranged_rollout": 1.0,
    # Gen 63 Distance-Gated Switches, Fog-of-War Crushing Guard & Pure-Melee HoldLine Discipline (#1-#6)
    "g63_distance_hold_discipline": 1.0,
    # Gen 63 Multi-Ally Coordination (#7-#12) & Step-4 Summon/Camp Breakthrough Switches
    "g63_ally_wait_coord": 0.0,
    "g63_s7_pet_hold": 1.0,
    "g63_s8a_lich_wait": 1.0,
    "g63_s8b_sum_wait": 0.0,
    "g63_s10_scourge_rot": 1.0,
    "g63_s11_rng_filter": 0.0,
    "g63_s9_12_lanes": 0.0,
    "g63_s4_summon_adapt": 1.0,
    "g63_s4_ancient_breaker": 1.0,
    "g63_s4_nomad_tactics": 1.0,
    "g63_s4_necro_geist": 1.0,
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
        # Tiny deterministic-seeded jitter matching Vanilla `TargetPriorityRandomMult` (isolated on `ai_rng` to preserve CRN combat rolls!)
        score += b.ai_rng.random() * 0.04
        base_out = max(0.01, score * 100.0)
        if type(self) is VanillaReforgedPolicy and actor.side == 0 and from_tile is None:
            p_pol = getattr(b, "player_policy", None)
            if (
                isinstance(p_pol, CrownJewelsAutopilotPolicy)
                and p_pol.p.get("minion_smart_focus", 0.0) >= 0.5
                and b.tile_dist(actor.tile, target.tile) <= max(1, actor.ideal_range)
            ):
                return p_pol._apply_crown_focus_multipliers(b, actor, target, sk, from_tile, base_out)
        return base_out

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
        if sk.id == "actives.wolf_bite" and actor.wolf_bite_used_this_turn:
            return False, 99, 99
        if actor.main is not None and actor.disarm_turns == 0 and sk.id in ("actives.zombie_bite", "actives.rf_vampire_bite", "actives.hand_to_hand"):
            return False, 99, 99
        if sk.id == "actives.rf_passing_step" and (not actor.passing_step_ready or actor.is_rooted):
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
        if sk.id != "actives.rf_passing_step":
            actor.passing_step_ready = False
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
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", "actives.reload_bolt", actor.tile)
                    return True

        # 4. Sergeant Rally / Hold Steady / Command & Multi-Camp Enemy Faction Specials
        if self._try_sergeant_skills(b, actor):
            return True
        if actor.side == 1 and self._try_enemy_faction_specials(b, actor, my_zoc):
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

        # 7b. Reforged Vanilla Crossbow `Take Aim` (`ai_rf_take_aim`) when all targets in range are obstructed
        if (
            my_zoc == 0
            and actor.ap >= 9
            and actor.main is not None
            and actor.main.is_xbow
            and actor.main.is_loaded
            and "actives.rf_take_aim" in actor.skills
            and "effects.rf_take_aim" not in actor.effects
        ):
            ta_sk = actor.skills["actives.rf_take_aim"]
            sh_sk = actor.skills.get("actives.shoot_bolt")
            if sh_sk is not None and actor.fat + ta_sk.fat + sh_sk.fat + 10 <= actor.fat_max:
                has_clean = False
                has_blocked = False
                for e in b.actors:
                    if not e.alive or e.side == actor.side or e.morale == MORALE_FLEEING:
                        continue
                    dist = b.tile_dist(actor.tile, e.tile)
                    lvl_adv = max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile]))
                    if 2 <= dist <= sh_sk.max_r + lvl_adv:
                        if has_line_of_sight(actor.tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                            blks = get_ranged_blocked_actors(actor.tile, e.tile, actor.uid, e.uid, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.occ_actor, b.grid_lookup)
                            if len(blks) == 0:
                                has_clean = True
                            else:
                                has_blocked = True
                if has_blocked and not has_clean:
                    self._consume_skill_cost_and_ammo(b, actor, ta_sk)
                    actor.effects.add("effects.rf_take_aim")
                    return True

        # 8. Immediate Ranged, Tactical Displacement, or Melee Attack from current tile!
        if actor.is_armed_ranged:
            if my_zoc == 0 and self._try_ranged_attack_from_here(b, actor, allow_ff=True):
                return True
        else:
            if self._try_tactical_displacement(b, actor, my_zoc):
                return True
            if self._try_distract_skill(b, actor, my_zoc, pre_attack=True):
                return True
            p_pol_p = getattr(getattr(b, "player_policy", None), "p", {}) if actor.side == 0 else {}
            if self._try_split_shield(b, actor, smart_ev=(p_pol_p.get("split_shield_ev", 0.0) >= 0.5)):
                return True
            if self._try_melee_attack_from_here(b, actor, zero_ff_aoe=False):
                return True
            if self._try_passing_step(b, actor, my_zoc):
                return True
            if self._try_distract_skill(b, actor, my_zoc, pre_attack=False):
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
        for sid in ("actives.footwork", "actives.rf_move_under_cover"):
            sk = actor.skills.get(sid)
            if sk is None or actor.is_rooted:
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

    def _try_passing_step(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """Exact Reforged `rf_passing_step_skill.nut`: 0-AP step after cutting sword hit onto an adjacent empty tile that still borders an enemy."""
        ps = actor.skills.get("actives.rf_passing_step")
        if ps is None or not actor.passing_step_ready or actor.is_rooted:
            return False
        ok, ap_c, fat_c = self._can_afford(b, actor, ps)
        if not ok:
            return False
        cur_lvl = int(b.levels[actor.tile])
        best_nb = -1
        best_sc = 2.0  # Require clear positional improvement (`ScoreMult = 1.25` stay bias in `ai_rf_passing_step.nut`)
        for d in range(6):
            nb = b.neighbors[actor.tile, d]
            if nb < 0 or b.occ_actor[nb] >= 0 or b.static_blocked[nb] == 1 or b.hazard_turns[nb] > 0:
                continue
            if abs(int(b.levels[nb]) - cur_lvl) > 1:
                continue
            has_adj_foe = False
            adj_allies = 0
            for d2 in range(6):
                nb2 = b.neighbors[nb, d2]
                if nb2 >= 0 and b.occ_actor[nb2] >= 0 and abs(int(b.levels[nb2]) - int(b.levels[nb])) <= 1:
                    oa = b.actors[b.occ_actor[nb2]]
                    if oa.alive:
                        if oa.side != actor.side and oa.morale != MORALE_FLEEING:
                            has_adj_foe = True
                        elif oa.side == actor.side and oa.uid != actor.uid:
                            adj_allies += 1
            if not has_adj_foe:
                continue
            nz = b.zoc_count_at(nb, actor.side)
            if actor.side == 0 and not actor.has_shield and (nz >= 2 or adj_allies == 0):
                continue
            if nz > my_zoc:
                continue
            sc = (my_zoc - nz) * 8.0 + (int(b.levels[nb]) - cur_lvl) * 6.0 + min(2, adj_allies) * 2.0
            if sc > best_sc:
                best_sc = sc
                best_nb = nb
        if best_nb >= 0:
            self._consume_skill_cost_and_ammo(b, actor, ps)
            actor.passing_step_ready = False
            b.move_actor_along_path(actor, best_nb, 0, 0, 1, ignore_zoc_aoo=True)
            return True
        return False

    def _try_distract_skill(self, b: HeadlessBattle, actor: ActorState, my_zoc: int, pre_attack: bool = False) -> bool:
        """Exact Vanilla + Reforged `ai_distract` (`actives.throw_dirt` / `actives.rf_pocket_sand_skill`: 3 AP, 5 Fat, range 1)."""
        if my_zoc <= 0:
            return False
        sk = actor.skills.get("actives.throw_dirt") or actor.skills.get("actives.rf_pocket_sand_skill")
        if sk is None or sk.rem_uses == 0:
            return False
        # Vanilla `ai_distract` never fires at `AP == APMax` unless smart pre-attack distract is explicitly enabled on Side 0
        smart_pre = actor.side == 0 and getattr(self, "p", {}).get("g62_smart_distract", 0.0) >= 0.5
        if actor.ap >= actor.ap_max and not (pre_attack and smart_pre):
            return False
        ok, _, _ = self._can_afford(b, actor, sk)
        if not ok:
            return False

        pri_sk = self._best_primary_attack_skill(actor)
        can_afford_pri = pri_sk is not None and self._can_afford(b, actor, pri_sk)[0]
        if pre_attack and can_afford_pri and not smart_pre:
            # Vanilla pre-second-swing distract only triggers when primary hit chance is poor (`<= 30%`) or Riposte active
            pass

        best_e: Optional[ActorState] = None
        best_sc = 0.0
        for d in range(6):
            nb = b.neighbors[actor.tile, d]
            if nb < 0 or b.occ_actor[nb] < 0 or abs(int(b.levels[nb]) - int(b.levels[actor.tile])) > sk.max_lvl:
                continue
            e = b.actors[b.occ_actor[nb]]
            if not e.alive or e.side == actor.side or e.morale == MORALE_FLEEING or e.is_stunned:
                continue
            if e.distracted_turns > 0 or "effects.distracted" in e.effects or e.disarm_turns > 0:
                continue
            if pre_attack and can_afford_pri:
                exp_hp = b.expected_damage_against(actor, e, pri_sk)[0]
                to_hit = b.calc_hitchance(actor, e, pri_sk)
                if exp_hp >= e.hp * 0.85:
                    continue
                if smart_pre:
                    # Pre-attack smart Pocket Sand / Throw Dirt: neuter unacted apex 2H / Champion / Riposte hitter while keeping >= 4 AP to strike!
                    is_heavy_hitter = (e.main is not None and e.main.is_2h) or "racial.champion" in e.effects or "effects.riposte" in e.effects
                    if actor.ap - sk.ap < pri_sk.ap or e.is_turn_done or not is_heavy_hitter:
                        continue
                else:
                    if to_hit > 30 and "effects.riposte" not in e.effects:
                        continue
            off_v = float(e.dmg_max) * (1.35 if (e.main is not None and e.main.is_2h) else 1.0) + float(e.effective_msk()) * 0.55
            if not e.is_turn_done:
                off_v *= 1.25
            if "effects.riposte" in e.effects:
                off_v += 25.0
            if off_v > best_sc:
                best_sc = off_v
                best_e = e

        if best_e is not None:
            self._consume_skill_cost_and_ammo(b, actor, sk)
            b.cast_throw_dirt(actor, sk, best_e)
            return True
        return False

    def _try_tactical_displacement(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """1:1 Squirrel `ai_drag` (`hook`), `ai_defend_knock_back` (`knock_back`/`repel`), and `ai_line_breaker` (`rf_pummel`)."""
        foes = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
        if not foes:
            return False

        # 1. Polearm `actives.hook` (`ai_drag`, `r=2..2`): ONLY pull when direct strike cannot finish target AND pulling drops height or feeds >=2 waiting melee allies!
        hk = actor.skills.get("actives.hook")
        if hk is not None:
            ok, _, _ = self._can_afford(b, actor, hk)
            if ok:
                pri_sk = self._best_primary_attack_skill(actor)
                fragile_allies = [
                    a for a in b.actors
                    if a.alive and a.side == actor.side and ("isChief" in a.flags or a.is_armed_ranged)
                ]
                for f in foes:
                    if b.tile_dist(actor.tile, f.tile) != 2 or f.imm_kb or f.is_rooted or "effects.indomitable" in f.effects:
                        continue
                    if pri_sk is not None and b.expected_damage_against(actor, f, pri_sk)[0] >= f.hp * 0.75:
                        continue
                    pull_t = -1
                    for d in range(6):
                        nb = b.neighbors[actor.tile, d]
                        if nb >= 0 and b.occ_actor[nb] < 0 and b.static_blocked[nb] == 0:
                            if b.tile_dist(nb, f.tile) == 1 and abs(int(b.levels[nb]) - int(b.levels[actor.tile])) <= 1 and int(b.levels[nb]) - int(b.levels[f.tile]) <= 1:
                                pull_t = nb
                                break
                    if pull_t < 0:
                        continue
                    if not f.is_armed_ranged and any(b.tile_dist(pull_t, fa.tile) <= 1 for fa in fragile_allies):
                        continue
                    pull_allies = sum(
                        1 for d2 in range(6)
                        if b.neighbors[pull_t, d2] >= 0 and b.occ_actor[b.neighbors[pull_t, d2]] >= 0
                        and b.actors[b.occ_actor[b.neighbors[pull_t, d2]]].side == actor.side
                        and b.occ_actor[b.neighbors[pull_t, d2]] != actor.uid
                    )
                    drops_h = (int(b.levels[f.tile]) - int(b.levels[pull_t])) >= 1
                    is_hvt = f.is_armed_ranged or "actives.raise_undead" in f.skills or "actives.miasma" in f.skills or "actives.root" in f.skills
                    if drops_h or (is_hvt and pull_allies >= 1) or (("effects.shieldwall" in f.effects or "effects.spearwall" in f.effects) and pull_allies >= 2):
                        self._consume_skill_cost_and_ammo(b, actor, hk)
                        b.execute_attack_hit(actor, f, hk, allow_diversion=False)
                        return True

        # 2. `actives.knock_back` / `actives.repel` (`ai_defend_knock_back`): strictly for >=2 cliff drop, peeling fragile ally, or critical low-HP self-peel!
        kb = actor.skills.get("actives.repel") or actor.skills.get("actives.knock_back")
        if kb is not None:
            ok, _, _ = self._can_afford(b, actor, kb)
            if ok:
                for f in foes:
                    dist_f = b.tile_dist(actor.tile, f.tile)
                    if dist_f < kb.min_r or dist_f > kb.max_r or abs(int(b.levels[f.tile]) - int(b.levels[actor.tile])) > kb.max_lvl:
                        continue
                    if f.imm_kb or f.is_rooted or "effects.indomitable" in f.effects:
                        continue
                    push_t = -1
                    for d in range(6):
                        nb = b.neighbors[f.tile, d]
                        if nb >= 0 and b.occ_actor[nb] < 0 and b.static_blocked[nb] == 0 and int(b.levels[nb]) - int(b.levels[f.tile]) <= 1:
                            if b.tile_dist(actor.tile, nb) > dist_f:
                                push_t = nb
                                break
                    if push_t < 0:
                        continue
                    drops_cliff = (int(b.levels[f.tile]) - int(b.levels[push_t])) >= 2
                    adj_allies = 0
                    peels_fragile = False
                    for d in range(6):
                        nb = b.neighbors[f.tile, d]
                        if nb >= 0 and b.occ_actor[nb] >= 0 and abs(int(b.levels[nb]) - int(b.levels[f.tile])) <= 1:
                            oa = b.actors[b.occ_actor[nb]]
                            if oa.alive and oa.side == actor.side:
                                adj_allies += 1
                                if oa.uid != actor.uid and ("isChief" in oa.flags or oa.is_armed_ranged or oa.hp_pct <= 0.40):
                                    peels_fragile = True
                    emerg_self = (actor.hp_pct <= 0.35 and adj_allies <= 1) or (my_zoc >= 3 and actor.hp_pct <= 0.55)
                    pike_self_peel = (actor.side == 1 and kb.id == "actives.repel" and dist_f == 1 and adj_allies <= 1 and actor.hp_pct <= 0.65)
                    if actor.side == 0:
                        breaks_st = ("effects.shieldwall" in f.effects or "effects.spearwall" in f.effects or "effects.riposte" in f.effects)
                        vip_peel = any(
                            b.neighbors[f.tile, d2] >= 0
                            and b.occ_actor[b.neighbors[f.tile, d2]] >= 0
                            and b.actors[b.occ_actor[b.neighbors[f.tile, d2]]].side == 0
                            and b.actors[b.occ_actor[b.neighbors[f.tile, d2]]].uid != actor.uid
                            and ("isChief" in b.actors[b.occ_actor[b.neighbors[f.tile, d2]]].flags or b.actors[b.occ_actor[b.neighbors[f.tile, d2]]].is_armed_ranged)
                            for d2 in range(6)
                        )
                        pri_kb = self._best_primary_attack_skill(actor)
                        hit_kb = b.calc_hitchance(actor, f, pri_kb) if pri_kb is not None else 55
                        if not drops_cliff and not (vip_peel and actor.has_shield) and not emerg_self:
                            continue
                    if dist_f >= 2 and not (drops_cliff or peels_fragile):
                        continue
                    if drops_cliff or peels_fragile or emerg_self or pike_self_peel:
                        if b.trace_actions and b.round <= 4:
                            b.record_trace(actor, "skill", kb.id, f.tile)
                        self._consume_skill_cost_and_ammo(b, actor, kb)
                        b.execute_attack_hit(actor, f, kb, allow_diversion=False)
                        return True

        # 3. `actives.rf_pummel` (`ai_line_breaker`, `6 AP`, `50%` armor ignore + Stagger + Knockback + Step-In)
        pm = actor.skills.get("actives.rf_pummel")
        if pm is not None and not actor.is_rooted and my_zoc >= 1:
            ok, _, _ = self._can_afford(b, actor, pm)
            if ok and (actor.side == 1 or ("undead" in actor.flags or actor.fat_max - actor.fat >= pm.fat + 18)):
                if actor.side == 0 and actor.hp_pct < 0.65:
                    return False
                backliners = [f for f in foes if "isChief" in f.flags or f.is_armed_ranged or "actives.raise_undead" in f.skills or "actives.miasma" in f.skills or "actives.root" in f.skills]
                for f in foes:
                    if b.tile_dist(actor.tile, f.tile) != 1 or abs(int(b.levels[f.tile]) - int(b.levels[actor.tile])) > 1:
                        continue
                    # Destination is `f.tile`; count remaining enemy ZoC on `f.tile` excluding `f`
                    rem_zoc = 0
                    adj_allies = 0
                    for d in range(6):
                        nb = b.neighbors[f.tile, d]
                        if nb >= 0 and b.occ_actor[nb] >= 0 and abs(int(b.levels[nb]) - int(b.levels[f.tile])) <= 1:
                            oa = b.actors[b.occ_actor[nb]]
                            if oa.alive and oa.uid != f.uid and oa.uid != actor.uid:
                                if oa.side != actor.side and oa.has_zoc():
                                    rem_zoc += 1
                                elif oa.side == actor.side:
                                    adj_allies += 1
                    if actor.side == 0 and (rem_zoc >= 2 or adj_allies == 0):
                        continue
                    advances_hvt = bool(backliners) and min(b.tile_dist(f.tile, bl.tile) for bl in backliners) < min(b.tile_dist(actor.tile, bl.tile) for bl in backliners)
                    heavy_arm_target = f.body_armor >= 140 and "actives.smite" not in actor.skills
                    if advances_hvt or heavy_arm_target:
                        self._consume_skill_cost_and_ammo(b, actor, pm)
                        b.execute_attack_hit(actor, f, pm, allow_diversion=False)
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
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", ral.id, actor.tile)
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
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", hs.id, actor.tile)
                    self._consume_skill_cost_and_ammo(b, actor, hs)
                    for a in engaged_allies:
                        a.hold_steady_turns = 2
                    actor.hold_steady_turns = 2
                    return True
        return False

    def _try_enemy_faction_specials(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """High-fidelity enemy specials for `Orc18`, `Necro22`, `Goblin24`, and `Ancient18`."""
        foes = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
        if not foes:
            return False

        # 1. Enemy Necromancer: `actives.raise_undead` & `actives.possess_undead` (`Necro22`)
        r_sk = actor.skills.get("actives.raise_undead")
        if r_sk is not None and my_zoc == 0:
            ok, _, _ = self._can_afford(b, actor, r_sk)
            if ok:
                best_ct = -1
                best_csc = -999.0
                for t in range(b.n_tiles):
                    if b.has_usable_corpse(t, allow_guard=False) and b.occ_actor[t] < 0 and b.static_blocked[t] == 0:
                        if b.tile_dist(actor.tile, t) <= max(8, r_sk.max_r):
                            ed = min(b.tile_dist(t, f.tile) for f in foes)
                            sc = float(b.corpse_max_hp[t]) * 0.25 + float(b.corpse_armor[t]) * 0.08 - ed * 3.0
                            if sc > best_csc:
                                best_csc = sc
                                best_ct = t
                if best_ct >= 0:
                    c_uid = int(b.corpse_actor[best_ct])
                    src_dead = b.actors[c_uid] if c_uid >= 0 else None
                    self._consume_skill_cost_and_ammo(b, actor, r_sk)
                    b.consume_corpse_at(best_ct)
                    b.spawn_unit_from_template("zombie", best_ct, is_raised_corpse=True, source_dead=src_dead, side_override=1)
                    return True

        p_sk = actor.skills.get("actives.possess_undead")
        if p_sk is not None and my_zoc == 0 and actor.side == 1:
            ok, _, _ = self._can_afford(b, actor, p_sk)
            if ok:
                best_u = None
                best_usc = 0.0
                for u in b.actors:
                    if u.alive and u.side == 1 and u.uid != actor.uid and "undead" in u.flags and u.possessed_turns == 0:
                        if b.tile_dist(actor.tile, u.tile) <= max(8, p_sk.max_r):
                            ed = min(b.tile_dist(u.tile, f.tile) for f in foes)
                            usc = u.effective_msk() * 0.5 + (25.0 if ed <= 2 else 0.0) + u.hp_max * 0.1
                            if usc > best_usc:
                                best_usc = usc
                                best_u = u
                if best_u is not None:
                    self._consume_skill_cost_and_ammo(b, actor, p_sk)
                    best_u.possessed_turns = 2
                    best_u.possess_will = 75
                    if not best_u.is_turn_done:
                        best_u.ap = min(best_u.dynamic_ap_max(), best_u.ap + 3)
                    return True

        # 1b. Enemy Necromancer: `actives.wither` (`Necro22`)
        wth_sk = actor.skills.get("actives.wither")
        if wth_sk is not None and my_zoc == 0:
            ok, _, _ = self._can_afford(b, actor, wth_sk)
            if ok:
                cands_w = [
                    f for f in foes
                    if f.wither_turns == 0 and "undead" not in f.flags and b.tile_dist(actor.tile, f.tile) <= max(7, wth_sk.max_r)
                ]
                if cands_w:
                    tgt_w = max(cands_w, key=lambda f: f.effective_msk() + (25 if (f.main is not None and f.main.is_2h) else 0))
                    self._consume_skill_cost_and_ammo(b, actor, wth_sk)
                    tgt_w.wither_turns = 2
                    return True

        # 2. Ghost / Banshee: `actives.horrific_scream` & `actives.rf_wail` (`Necro22`)
        scr_sk = actor.skills.get("actives.horrific_scream")
        if scr_sk is not None:
            ok, _, _ = self._can_afford(b, actor, scr_sk)
            if ok:
                scream_tgts = [f for f in foes if "undead" not in f.flags and b.tile_dist(actor.tile, f.tile) <= max(2, scr_sk.max_r)]
                if scream_tgts:
                    tgt = min(scream_tgts, key=lambda f: f.brav)
                    self._consume_skill_cost_and_ammo(b, actor, scr_sk)
                    for _ in range(2):
                        if tgt.alive and tgt.morale != MORALE_FLEEING:
                            b.check_morale(tgt, -1, -15.0)
                    return True

        wail_sk = actor.skills.get("actives.rf_wail")
        if wail_sk is not None:
            ok, _, _ = self._can_afford(b, actor, wail_sk)
            if ok:
                wail_tgts = [f for f in foes if "undead" not in f.flags and b.tile_dist(actor.tile, f.tile) <= max(6, wail_sk.max_r)]
                if len(wail_tgts) >= 2:
                    self._consume_skill_cost_and_ammo(b, actor, wail_sk)
                    for wt in wail_tgts:
                        dist_w = b.tile_dist(actor.tile, wt.tile)
                        b.check_morale(wt, -1, -5.0 * max(1, 7 - dist_w))
                    return True

        # 3. Goblin Shaman: `actives.root` & `actives.insects` (`Goblin24`), plus Overseer `actives.goblin_whip`
        whip_sk = actor.skills.get("actives.goblin_whip")
        if whip_sk is not None and my_zoc == 0:
            ok, _, _ = self._can_afford(b, actor, whip_sk)
            if ok:
                wav_gobs = [
                    u for u in b.actors
                    if u.alive and u.side == actor.side and u.uid != actor.uid and u.morale <= MORALE_WAVERING
                    and b.tile_dist(actor.tile, u.tile) <= max(5, whip_sk.max_r)
                ]
                if wav_gobs:
                    g_tgt = min(wav_gobs, key=lambda u: u.morale)
                    self._consume_skill_cost_and_ammo(b, actor, whip_sk)
                    g_tgt.morale = MORALE_STEADY if g_tgt.morale == MORALE_FLEEING else MORALE_CONFIDENT
                    b.update_zoc_flag(g_tgt)
                    return True

        rt_sk = actor.skills.get("actives.root")
        if rt_sk is not None and my_zoc == 0:
            ok, _, _ = self._can_afford(b, actor, rt_sk)
            if ok:
                best_rt = -1
                best_rcnt = 1
                for f in foes:
                    if b.tile_dist(actor.tile, f.tile) <= max(7, rt_sk.max_r):
                        cnt = sum(
                            1 for f2 in foes
                            if not f2.is_rooted and not f2.imm_root and b.tile_dist(f.tile, f2.tile) <= 1
                        )
                        if cnt > best_rcnt:
                            best_rcnt = cnt
                            best_rt = f.tile
                if best_rt >= 0:
                    self._consume_skill_cost_and_ammo(b, actor, rt_sk)
                    for f2 in foes:
                        if not f2.imm_root and b.tile_dist(best_rt, f2.tile) <= 1:
                            f2.effects.add("effects.rooted")
                    return True

        swm_sk = actor.skills.get("actives.insects") or actor.skills.get("actives.insect_swarm")
        if swm_sk is not None and my_zoc == 0:
            ok, _, _ = self._can_afford(b, actor, swm_sk)
            if ok:
                cands = [
                    f for f in foes
                    if f.insect_swarm_turns == 0 and b.tile_dist(actor.tile, f.tile) <= max(7, swm_sk.max_r)
                ]
                if cands:
                    tgt = max(cands, key=lambda f: (40.0 if f.is_armed_ranged else 0.0) + f.effective_msk() * 0.5)
                    self._consume_skill_cost_and_ammo(b, actor, swm_sk)
                    tgt.insect_swarm_turns = 2
                    tgt.effects.add("effects.insect_swarm")
                    return True

        # 4. Ancient Priest: `actives.miasma` & `actives.horror` (`Ancient18`)
        mia_sk = actor.skills.get("actives.miasma")
        if mia_sk is not None and my_zoc == 0:
            ok, _, _ = self._can_afford(b, actor, mia_sk)
            if ok:
                best_mt = -1
                best_mcnt = 1
                for f in foes:
                    if b.tile_dist(actor.tile, f.tile) <= max(7, mia_sk.max_r):
                        cnt = sum(
                            1 for f2 in foes
                            if "undead" not in f2.flags and b.hazard_turns[f2.tile] == 0 and b.tile_dist(f.tile, f2.tile) <= 1
                        )
                        if cnt > best_mcnt:
                            best_mcnt = cnt
                            best_mt = f.tile
                if best_mt >= 0:
                    self._consume_skill_cost_and_ammo(b, actor, mia_sk)
                    b.hazard_turns[best_mt] = 3
                    for d in range(6):
                        nb = b.neighbors[best_mt, d]
                        if nb >= 0:
                            b.hazard_turns[nb] = 3
                    return True

        hor_sk = actor.skills.get("actives.horror")
        if hor_sk is not None and my_zoc == 0:
            ok, _, _ = self._can_afford(b, actor, hor_sk)
            if ok:
                best_ht = -1
                best_hcnt = 1
                for f in foes:
                    if b.tile_dist(actor.tile, f.tile) <= max(6, hor_sk.max_r):
                        cnt = sum(1 for f2 in foes if "undead" not in f2.flags and b.tile_dist(f.tile, f2.tile) <= 1)
                        if cnt > best_hcnt:
                            best_hcnt = cnt
                            best_ht = f.tile
                if best_ht >= 0:
                    self._consume_skill_cost_and_ammo(b, actor, hor_sk)
                    for f2 in foes:
                        if "undead" not in f2.flags and b.tile_dist(best_ht, f2.tile) <= 1:
                            if b.check_morale(f2, -1, -10.0) and not f2.imm_stun and "effects.indomitable" not in f2.effects:
                                f2.stun_turns = max(f2.stun_turns, 1)
                                b.update_zoc_flag(f2)
                    return True

        # 5. Orc Warlord `actives.warcry`, Orc Young / Berserker `actives.charge` & Orc Warrior `actives.line_breaker` (`Orc18`)
        wc_sk = actor.skills.get("actives.warcry")
        if wc_sk is not None and b.round >= 2 and "warcry_used" not in actor.effects:
            ok, _, _ = self._can_afford(b, actor, wc_sk)
            if ok:
                actor.effects.add("warcry_used")
                self._consume_skill_cost_and_ammo(b, actor, wc_sk)
                for u in b.actors:
                    if not u.alive or "undead" in u.flags:
                        continue
                    if u.side == actor.side and u.morale < u.max_morale and u.morale != MORALE_FLEEING:
                        b.check_morale(u, 1, 15.0)
                    elif u.side != actor.side and u.morale != MORALE_FLEEING:
                        b.check_morale(u, -1, -5.0)
                return True

        if not actor.is_rooted:
            chg_sk = actor.skills.get("actives.charge")
            if chg_sk is not None and my_zoc == 0:
                ok, _, _ = self._can_afford(b, actor, chg_sk)
                if ok:
                    for f in foes:
                        dist_f = b.tile_dist(actor.tile, f.tile)
                        if 2 <= dist_f <= 4:
                            for d in range(6):
                                nb = b.neighbors[f.tile, d]
                                if nb >= 0 and b.occ_actor[nb] < 0 and b.static_blocked[nb] == 0:
                                    if 2 <= b.tile_dist(actor.tile, nb) <= 4 and abs(int(b.levels[nb]) - int(b.levels[actor.tile])) <= 1 and abs(int(b.levels[nb]) - int(b.levels[f.tile])) <= 1:
                                        self._consume_skill_cost_and_ammo(b, actor, chg_sk)
                                        b.occ_actor[actor.tile] = -1
                                        b.occ_actor[nb] = actor.uid
                                        actor.tile = nb
                                        actor.tiles_moved_this_turn += dist_f
                                        if not f.imm_stun and "effects.indomitable" not in f.effects and b.rng.randint(1, 100) <= 65:
                                            f.stun_turns = max(f.stun_turns, 1)
                                            f.effects.discard("effects.shieldwall")
                                            f.effects.discard("effects.spearwall")
                                            b.update_zoc_flag(f)
                                        b.check_and_mark_company_contact()
                                        b.refresh_auras()
                                        return True

            lb_sk = actor.skills.get("actives.line_breaker") or actor.skills.get("actives.rf_line_breaker")
            if lb_sk is not None and my_zoc >= 1:
                ok, _, _ = self._can_afford(b, actor, lb_sk)
                if ok:
                    # Push an adjacent frontline blocker back 1 tile to breach toward Chief / ranged backliners!
                    backliners = [f for f in foes if "isChief" in f.flags or f.is_armed_ranged]
                    if backliners:
                        cur_bd = min(b.tile_dist(actor.tile, bl.tile) for bl in backliners)
                        for d in range(6):
                            nb = b.neighbors[actor.tile, d]
                            if nb >= 0 and b.occ_actor[nb] >= 0 and abs(int(b.levels[nb]) - int(b.levels[actor.tile])) <= 1:
                                blk = b.actors[b.occ_actor[nb]]
                                if blk.alive and blk.side != actor.side and not blk.imm_kb and not blk.is_rooted and "effects.indomitable" not in blk.effects:
                                    if min(b.tile_dist(nb, bl.tile) for bl in backliners) < cur_bd:
                                        pushed_to = b.knockback_target(actor, blk)
                                        if pushed_to >= 0 and b.occ_actor[nb] < 0:
                                            self._consume_skill_cost_and_ammo(b, actor, lb_sk)
                                            b.occ_actor[actor.tile] = -1
                                            b.occ_actor[nb] = actor.uid
                                            actor.tile = nb
                                            actor.tiles_moved_this_turn += 1
                                            b.refresh_auras()
                                            return True

        return False

    def _try_rotation_rescue(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        rot = actor.skills.get("actives.rotation") or actor.skills.get("actives.rf_dynamic_duo_shuffle")
        if rot is None or actor.is_rooted:
            return False
        ok, ap_c, fat_c = self._can_afford(b, actor, rot)
        if not ok:
            return False

        p_pol = getattr(b, "player_policy", None) if actor.side == 0 else None
        p_pol_p = getattr(p_pol, "p", {}) if isinstance(p_pol, CrownJewelsAutopilotPolicy) else {}
        role_safe = actor.side == 0 and p_pol_p.get("fix_rotation_polearm_safe", 0.0) >= 0.5

        best_nb = -1
        best_ally: Optional[ActorState] = None
        best_prio = -1.0

        if role_safe:
            self_reach2 = (not actor.has_shield) and actor.ideal_range >= 2
            self_fragile = actor.is_armed_ranged or "isChief" in actor.flags
            holding_sw = "effects.shieldwall" in actor.effects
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
                az = b.zoc_count_at(nb, ally.side)
                ally_is_chief = "isChief" in ally.flags
                ally_reach2 = (not ally.has_shield) and ally.ideal_range >= 2
                ally_wants_zero_zoc = ally_is_chief or ally.is_armed_ranged or ally_reach2
                ally_is_summon = ally.is_summon and not ally.is_lich

                # Never cancel our own active Shieldwall unless rescuing Chief from immediate ZoC!
                if holding_sw and not (ally_is_chief and az >= 1 and my_zoc == 0):
                    continue
                # Never rotate a 2-tile Polearm, Ranged, or Chief INTO enemy ZoC (`my_zoc > 0`)!
                if ally_wants_zero_zoc:
                    if az == 0:
                        continue
                    if my_zoc > 0 and not (ally_is_chief and my_zoc < az):
                        continue
                # Self role safety: Ranged/Caster/2-tile Polearm never rotates itself into ZoC except emergency Chief rescue!
                if (self_fragile or self_reach2) and az > 0:
                    if not (self_reach2 and ally_is_chief and my_zoc == 0 and actor.hp_pct >= 0.65):
                        continue

                prio = -1.0
                if actor.is_lich:
                    if ally_is_chief and az >= 1 and my_zoc < az:
                        prio = 155.0 + az * 15.0
                    elif not ally_is_summon and (ally_wants_zero_zoc or ally.hp_pct < 0.55) and my_zoc < az and actor.hp_pct >= (0.45 if ally_wants_zero_zoc else ally.hp_pct + 0.10):
                        if not (("effects.shieldwall" in ally.effects or "effects.spearwall" in ally.effects) and ally.hp_pct >= 0.35):
                            prio = (98.0 if ally_wants_zero_zoc else 88.0) + (1.0 - ally.hp_pct) * 26.0 + (az - my_zoc) * 8.0
                    elif my_zoc == 0 and az >= 1 and actor.hp_pct >= 0.45 and (
                        ally_is_summon
                        or (
                            p_pol_p.get("lich_rot_breakthrough", 0.0) >= 0.5
                            and not ally.has_shield
                            and not ally_wants_zero_zoc
                            and ("undead" in ally.flags or ((actor.possessed_turns > 0 or actor.infusion_turns > 0) and actor.hp_pct >= ally.hp_pct))
                        )
                    ):
                        prio = (70.0 if ally_is_summon else 64.0) + min(2, az) * 4.0
                elif actor.faction == 2:
                    # Summoned/animal skeleton (`Bound Triarius`) with Rotation: rescue Chief, Ranged, trapped 2-tile Polearm, or hurt unshielded human bro from `my_zoc == 0`!
                    use_sum_rot = p_pol_p.get("g63_s4_summon_adapt", 0.0) >= 0.5
                    has_exp_r = use_sum_rot and my_zoc > 0 and any(
                        b.actors[eid].alive and b.tile_dist(actor.tile, b.actors[eid].tile) == 1 for eid in actor.exploit_opponents
                    )
                    if my_zoc == 0 and not has_exp_r and ally.faction == 1 and not ally_is_summon:
                        if ally_is_chief and az >= 1:
                            prio = 140.0 + az * 10.0
                        elif (ally.is_armed_ranged or ally_reach2) and az >= 1:
                            prio = 92.0 + az * 5.0
                        elif use_sum_rot and not ally.has_shield and "undead" not in ally.flags and ally.hp_pct <= 0.45 and az >= 2:
                            prio = 78.0 + (1.0 - ally.hp_pct) * 25.0
                        elif ally.hp_pct <= 0.38 and az >= 2:
                            prio = 78.0 + (1.0 - ally.hp_pct) * 25.0
                else:
                    # Player brother (`Faction.Player`) Role-Safe Rotation + Proactive Polearm ZoC Extraction!
                    if ally.faction != 1 or ally_is_summon or my_zoc >= az:
                        continue
                    has_exp_p = p_pol_p.get("g63_s4_summon_adapt", 0.0) >= 0.5 and my_zoc > 0 and any(
                        b.actors[eid].alive and b.tile_dist(actor.tile, b.actors[eid].tile) == 1 for eid in actor.exploit_opponents
                    )
                    if has_exp_p and not ally_is_chief:
                        continue
                    if ally_is_chief and az >= 1 and actor.hp_pct >= 0.30:
                        prio = 125.0 + (1.0 - ally.hp_pct) * 18.0
                    elif actor.has_shield and my_zoc == 0 and actor.hp_pct >= 0.50 and (ally.is_armed_ranged or ally_reach2) and az >= 1:
                        # Proactive extraction: Shieldbearer steps into frontline while pulling trapped 2-tile Polearm / Archer cleanly to Row 2 (`my_zoc == 0`)!
                        prio = 95.0 + az * 6.0 + (1.0 - ally.hp_pct) * 18.0
                    elif actor.has_shield and my_zoc < az and actor.hp_pct >= 0.40 and not ally.has_shield and ally.hp_pct <= 0.50:
                        prio = 90.0 + (1.0 - ally.hp_pct) * 20.0 + (az - my_zoc) * 5.0
                    elif actor.hp_pct >= 0.72 and my_zoc == 0 and ally.has_shield and az >= 2 and ally.hp_pct <= 0.38:
                        prio = 82.0 + (1.0 - ally.hp_pct) * 18.0

                if prio > best_prio:
                    best_prio = prio
                    best_nb = nb
                    best_ally = ally
        else:
            # Faithful Vanilla + Reforged `ai_defend_rotation` (both Mode 1 self-save from `my_zoc >= 2` and Mode 2 ally-save):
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
                az = b.zoc_count_at(nb, ally.side)
                prio = -1.0
                # Mode 1: Wounded frontline unit (`my_zoc >= 2`, `hp_pct < 0.45`) swaps itself out with healthier non-ranged neighbor at `az == 0` (including 2-tile Polearms!)
                if my_zoc >= 2 and actor.hp_pct < 0.45 and az == 0 and ally.hp_pct >= 0.65 and not ally.is_armed_ranged and "isChief" not in ally.flags:
                    prio = 55.0 + (1.0 - actor.hp_pct) * 20.0
                # Mode 2: Healthy unit (`hp_pct >= 0.60`, `my_zoc <= 1`) rescues wounded/ranged neighbor in `az >= 2`
                elif actor.hp_pct >= 0.60 and my_zoc <= 1 and az >= 2 and (ally.hp_pct < 0.40 or (ally.is_armed_ranged and my_zoc == 0)):
                    prio = 50.0 + (1.0 - ally.hp_pct) * 20.0
                elif actor.side == 0 and "isChief" in ally.flags and az >= 1 and my_zoc == 0 and actor.hp_pct >= 0.35:
                    prio = 100.0 + az * 10.0
                if prio > best_prio:
                    best_prio = prio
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
            actor.ap = max(0, actor.ap - ap_c)
            if "undead" not in actor.flags:
                actor.fat = min(actor.fat_max, actor.fat + fat_c)
            actor.effects.discard("effects.shieldwall")
            best_ally.effects.discard("effects.shieldwall")
            if actor.is_lich:
                actor.lich_rot_used_round = b.round
            b.check_and_mark_company_contact()
            return True
        return False

    def _try_split_shield(self, b: HeadlessBattle, actor: ActorState, smart_ev: bool = False) -> bool:
        ss = actor.skills.get("actives.split_shield")
        if ss is None or actor.main is None or actor.main.shield_dmg < 16:
            return False
        ok, ap_c, fat_c = self._can_afford(b, actor, ss)
        if not ok:
            return False
        s_dmg = int(actor.main.shield_dmg)
        if "perk.mastery.axe" in actor.perks:
            s_dmg = int(math.floor(s_dmg * 1.5))
        fat_buf = 14 if smart_ev else 20
        if "undead" not in actor.flags and actor.fat + fat_c + fat_buf > actor.fat_max and s_dmg < 32:
            return False

        p_pol = getattr(b, "player_policy", None) if actor.side == 0 else None
        p_pol_p = getattr(p_pol, "p", {}) if isinstance(p_pol, CrownJewelsAutopilotPolicy) else {}
        anc_brk = actor.side == 0 and p_pol_p.get("g63_s4_ancient_breaker", 0.0) >= 0.5
        anti_turtle_eg = False
        if actor.side == 0 and p_pol_p.get("eg_anti_turtle_split", 0.0) >= 0.5:
            act_e_cnt = sum(1 for x in b.actors if x.alive and x.side != actor.side and x.morale != MORALE_FLEEING)
            reg_ss = p_pol._assess_morale_regime(b)[0] if isinstance(p_pol, CrownJewelsAutopilotPolicy) else "EVEN"
            anti_turtle_eg = (act_e_cnt <= 4) or (reg_ss == "CRUSHING")

        pri_sk = self._best_primary_attack_skill(actor)
        best_e: Optional[ActorState] = None
        best_sc = 0.0
        for e in b.actors:
            if not e.alive or e.side == actor.side or e.morale == MORALE_FLEEING:
                continue
            if e.off is None or not e.off.is_shield or e.off.cond <= 0:
                continue
            dist = b.tile_dist(actor.tile, e.tile)
            if dist < ss.min_r or dist > ss.max_r or abs(b.levels[e.tile] - b.levels[actor.tile]) > ss.max_lvl:
                continue
            sh_cond = int(e.off.cond)
            eff_sd = max(1, int(math.floor(s_dmg * 0.5))) if "perk.shield_expert" in e.perks else s_dmg
            to_hit = b.calc_hitchance(actor, e, pri_sk) if pri_sk is not None else 50
            exp_hp = b.expected_damage_against(actor, e, pri_sk)[0] if pri_sk is not None else 20.0
            # Never waste AP splitting a shield when a normal hit already likely kills the enemy!
            if exp_hp >= e.hp * 0.85 and to_hit >= 52:
                continue
            has_sw = "effects.shieldwall" in e.effects
            worth_split = "skeleton" in e.flags
            if anc_brk:
                if eff_sd >= sh_cond and (worth_split or to_hit <= 45) and (has_sw or to_hit <= 64 or e.hp >= 40):
                    sc = 115.0 + (35.0 if has_sw else 0.0) + max(0, 70 - to_hit) * 0.8
                elif worth_split and sh_cond <= eff_sd * 2 and eff_sd >= 16 and (has_sw or to_hit <= 48) and e.hp >= 35:
                    sc = 98.0 + (25.0 if has_sw else 0.0) + max(0, 58 - to_hit) * 0.8
                elif anti_turtle_eg and has_sw and to_hit <= 46 and eff_sd >= 20 and sh_cond <= eff_sd * 3:
                    sc = 95.0 + max(0, 55 - to_hit) * 0.9
                else:
                    continue
            elif smart_ev:
                # Reforged shields have 150-300 durability vs 26 shieldDmg: 1-hit shatter normally,
                # plus Gen 60 (`eg_anti_turtle_split`) 2-3 hit Axe/Hammer crack on endgame Shieldwall turtles (`to_hit <= 46`)!
                if s_dmg >= sh_cond and (has_sw or to_hit <= 64 or e.hp >= 45):
                    sc = 110.0 + (35.0 if has_sw else 0.0) + max(0, 70 - to_hit) * 0.8
                elif anti_turtle_eg and has_sw and to_hit <= 46 and s_dmg >= 24 and sh_cond <= s_dmg * 3:
                    sc = 95.0 + max(0, 55 - to_hit) * 0.9
                else:
                    continue
            else:
                # Vanilla baseline (plus `eg_anti_turtle_split` for summoned Axe/Hammer undead in endgame)
                if s_dmg >= 24 and s_dmg >= sh_cond and has_sw and to_hit <= 32:
                    sc = 75.0
                elif anti_turtle_eg and has_sw and to_hit <= 44 and s_dmg >= 24 and sh_cond <= s_dmg * 3:
                    sc = 70.0
                else:
                    continue
            if sc > best_sc:
                best_sc = sc
                best_e = e

        if best_e is not None:
            self._consume_skill_cost_and_ammo(b, actor, ss)
            b.execute_split_shield(actor, best_e, ss)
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
        use_uni_net = actor.side == 0 and getattr(self, "p", {}).get("g62_universal_rollout", 0.0) >= 0.5
        use_nom_net = actor.side == 0 and getattr(self, "p", {}).get("g63_s4_nomad_tactics", 0.0) >= 0.5
        if net_sk is None and use_nom_net and allow_bag_unbag and actor.main is not None and actor.main.is_2h and not actor.is_armed_ranged and actor.ap >= (5 if "perk.quick_hands" in actor.perks else 9):
            # Allow 2H frontliners to unbag a net specifically when an unengaged Desert Devil / Executioner / Champion is within 2 hexes!
            if any(
                e.alive and e.side != actor.side and not e.is_rooted and not e.imm_root and e.morale != MORALE_FLEEING
                and b.tile_dist(actor.tile, e.tile) <= 2 and b.zoc_count_at(e.tile, e.side) == 0
                and (e.cls in ("desert_devil", "executioner") or "racial.champion" in e.effects)
                for e in b.actors
            ):
                for idx, bi in enumerate(actor.bag):
                    if bi.id in ("tool.throwing_net", "tool.reinforced_throwing_net"):
                        if b.swap_bag_weapon(actor, idx):
                            net_sk = actor.skills.get("actives.throw_net")
                        break
        best_t = None
        best_v = 0.0
        for e in b.actors:
            if not e.alive or e.side == actor.side or e.is_rooted or e.imm_root or e.morale == MORALE_FLEEING:
                continue
            dist = b.tile_dist(actor.tile, e.tile)
            if net_sk.min_r <= dist <= net_sk.max_r and abs(b.levels[e.tile] - b.levels[actor.tile]) <= 2:
                val = e.effective_mdef() * 1.6 + e.effective_msk() * 0.8 + (25.0 if "racial.champion" in e.effects else 0.0)
                if use_uni_net:
                    if "perk.dodge" in e.perks or e.cls in ("desert_devil", "executioner", "swordmaster", "orc_berserker", "rf_knight_anointed"):
                        val += 22.0
                    if not e.is_turn_done:
                        unacted_ally_near = any(
                            a.alive and a.side == actor.side and a.uid != actor.uid and not a.is_turn_done
                            and ((a.is_armed_ranged and b.tile_dist(a.tile, e.tile) <= 6) or (not a.is_armed_ranged and b.tile_dist(a.tile, e.tile) <= a.ideal_range + 2))
                            for a in b.actors
                        )
                        if unacted_ally_near:
                            val += 14.0
                if use_nom_net and e.cls in ("desert_devil", "executioner"):
                    val += 14.0
                if val > 62.0 and val > best_v:
                    best_v = val
                    best_t = e
        if best_t is not None:
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", net_sk.id, best_t.tile)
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
                    skip_minion_sw = False
                    if actor.side == 0 and actor.faction == 2:
                        p_pol = getattr(b, "player_policy", None)
                        if isinstance(p_pol, CrownJewelsAutopilotPolicy) and p_pol.p.get("eg_routing_exec", 0.0) >= 0.5:
                            act_e_sw = sum(1 for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING)
                            if act_e_sw <= 2 and actor.hp_pct >= 0.55:
                                skip_minion_sw = True
                    if not skip_minion_sw and (my_zoc >= 3 or (my_zoc >= 2 and actor.hp_pct < 0.68) or (my_zoc >= 1 and actor.hp_pct < 0.38)):
                        use_sw = True
                else:
                    enemies_near = sum(1 for e in b.actors if e.alive and e.side != actor.side and b.tile_dist(actor.tile, e.tile) <= 2)
                    if my_zoc >= 1 or enemies_near >= 2:
                        use_sw = True
                if use_sw:
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", sw.id, actor.tile)
                    self._consume_skill_cost_and_ammo(b, actor, sw)
                    actor.effects.add("effects.shieldwall")
                    if actor.side == 0 and (actor.faction == 1 or actor.is_lich):
                        b.stats["p_sw"] += 1
                    elif actor.side == 1:
                        b.stats["e_sw"] += 1
                    return True

        # Riposte
        rip = actor.skills.get("actives.riposte")
        if rip is not None and "effects.riposte" not in actor.effects and my_zoc >= 2:
            ok, _, _ = self._can_afford(b, actor, rip)
            if ok and (not pre_attack or actor.mdef >= 28):
                if b.trace_actions and b.round <= 4:
                    b.record_trace(actor, "skill", rip.id, actor.tile)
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
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", spw.id, actor.tile)
                    self._consume_skill_cost_and_ammo(b, actor, spw)
                    actor.effects.add("effects.spearwall")
                    return True

        # Indomitable
        ind = actor.skills.get("actives.indomitable")
        if ind is not None and "effects.indomitable" not in actor.effects and my_zoc >= 2 and actor.hp_pct < 0.55:
            ok, _, _ = self._can_afford(b, actor, ind)
            if ok and not pre_attack:
                if b.trace_actions and b.round <= 4:
                    b.record_trace(actor, "skill", ind.id, actor.tile)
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
        use_rng_rollout = (
            actor.side == 0
            and not actor.is_summon
            and hasattr(self, "eval_22ply_micro_rollout")
            and getattr(self, "p", {}).get("g61_micro_rollout_22ply", 0.0) >= 0.5
            and getattr(self, "p", {}).get("g62_ranged_rollout", 0.0) >= 0.5
        )
        rng_cands: List[Tuple[float, SkillState, ActorState, int]] = []

        for sk in ranged_skills:
            ok, ap_c, _ = self._can_afford(b, actor, sk)
            if not ok:
                continue
            # Account for 2 QuickShots / 2 Throws (8 AP) vs 1 AimedShot (7 AP)
            shots_mult = 1.65 if (ap_c <= 4 and actor.ap >= 8 and sk.id == "actives.quick_shot") else 1.0
            n_shots_est = 2 if (ap_c <= 4 and actor.ap >= 8 and not (actor.main is not None and actor.main.is_xbow)) else 1

            for e in b.actors:
                if not e.alive or e.side == actor.side:
                    continue
                dist = b.tile_dist(actor.tile, e.tile)
                is_xbow_sk = sk.id in ("actives.shoot_bolt", "actives.shoot_stake", "actives.fire_handgonne")
                lvl_adv = 0 if is_xbow_sk else max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile]))
                max_r = sk.max_r + (lvl_adv if sk.max_r >= 4 else 0)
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
                has_aim_eff = "effects.rf_take_aim" in actor.effects and actor.main is not None and actor.main.is_xbow
                if ally_blockers > 0 and not has_aim_eff:
                    has_ttr = "perk.rf_through_the_ranks" in actor.perks
                    if not allow_ff and not has_ttr:
                        # Avoid shooting directly into allied back without Through the Ranks if clean targets exist
                        ff_pen = 0.28
                    elif respect_through_ranks and has_ttr:
                        ff_pen = getattr(self, "p", {}).get("ttr_blocked_mult", 0.90)
                    else:
                        ff_pen = 0.55
                else:
                    ff_pen = 1.0

                val = self.query_target_value(b, actor, e, sk) * ff_pen * shots_mult
                if use_rng_rollout and e.morale != MORALE_FLEEING and val > 3.0:
                    rng_cands.append((val, sk, e, n_shots_est))
                if val > best_score:
                    best_score = val
                    best_pair = (sk, e)

        if use_rng_rollout and len(rng_cands) >= 2 and best_pair is not None and best_score > 3.0:
            rng_cands.sort(key=lambda x: x[0], reverse=True)
            top_by_tgt: Dict[int, Tuple[float, SkillState, ActorState, int]] = {}
            for vc, skc, ec, nsh in rng_cands:
                if vc >= best_score * 0.85 and ec.uid not in top_by_tgt:
                    top_by_tgt[ec.uid] = (vc, skc, ec, nsh)
                    if len(top_by_tgt) >= 3:
                        break
            if len(top_by_tgt) >= 2:
                c_list = list(top_by_tgt.values())
                evs_r = [self.eval_22ply_micro_rollout(b, actor, actor.tile, ec, skc, min(2, nsh)) for _, skc, ec, nsh in c_list]
                mean_ev_r = sum(evs_r) / float(len(evs_r))
                best_r_comb = -99999.0
                for (vc, skc, ec, _), ev_i in zip(c_list, evs_r):
                    ro_delta = ev_i - mean_ev_r
                    comb_r = vc * (1.0 + max(-0.08, min(0.10, ro_delta * 0.0050)))
                    if comb_r > best_r_comb:
                        best_r_comb = comb_r
                        best_pair = (skc, ec)
                        best_score = comb_r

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
        best_aoe_kills = 0

        smart_lc = getattr(self, "p", {}).get("smart_lash_crush", 0.0) >= 0.5
        # Living fighters pay 25-30 Fatigue per AoE skill; zero-fatigue undead (`p6:僵尸双手锤`) pay 0 net stamina and keep full 3-target Shatter aggression!
        smart_aoe_sk1 = (
            actor.side == 0
            and "undead" not in actor.flags
            and getattr(self, "p", {}).get("g61_smart_aoe_skill1", 0.0) >= 0.5
        )
        pri_sk = self._best_primary_attack_skill(actor) if (smart_lc or smart_aoe_sk1) else None
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        single_can_kill = False
        n_live_foes = sum(1 for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING)

        use_rollout_22 = (
            actor.side == 0
            and not actor.is_summon
            and hasattr(self, "eval_22ply_micro_rollout")
            and getattr(self, "p", {}).get("g61_micro_rollout_22ply", 0.0) >= 0.5
        )
        single_cands: List[Tuple[float, SkillState, ActorState, int]] = []

        for sk in atk_skills:
            ok, ap_c, fat_c = self._can_afford(b, actor, sk)
            if not ok:
                continue
            ap_eff_mult = 1.35 if ap_c <= 4 and actor.ap >= ap_c * 2 else 1.0
            if smart_aoe_sk1 and not sk.is_aoe and ap_c == 5 and actor.ap >= 10 and n_live_foes <= 14:
                # 10-AP living Polearm / Berserk (`Strike 5+5 = 2` full attacks vs `Reap 6` stranding `4 AP`!):
                ap_eff_mult = max(ap_eff_mult, 1.46)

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
                    cur_aoe_kills = 0
                    for at in aoe_tiles:
                        oid = b.occ_actor[at]
                        if oid >= 0 and oid != actor.uid:
                            oa = b.actors[oid]
                            if oa.alive:
                                if oa.side == actor.side:
                                    hit_allies += 1
                                else:
                                    hit_enemies.append(oa)
                                    t_val = self.query_target_value(b, actor, oa, sk) * 0.88
                                    if smart_aoe_sk1:
                                        exp_aoe_hp = b.expected_damage_against(actor, oa, sk)[0]
                                        aoe_kills_oa = exp_aoe_hp >= oa.hp * 0.92 and b.calc_hitchance(actor, oa, sk) >= 45
                                        if aoe_kills_oa:
                                            cur_aoe_kills += 1
                                        elif sk.id == "actives.shatter" and oa.hp_pct <= 0.58:
                                            # Anti-surround knockback discipline: never shove a wounded focused target out of our >=2 ally surround!
                                            other_allies_zoc = max(0, b.zoc_count_at(oa.tile, oa.side) - 1)
                                            if other_allies_zoc >= 2:
                                                t_val *= 0.72
                                        if not aoe_kills_oa and "undead" not in actor.flags and oa.body_armor >= 195:
                                            t_val *= 0.92
                                    tot_sc += t_val
                    if zero_ff_aoe and hit_allies > 0:
                        continue
                    if len(hit_enemies) >= 2:
                        if hit_allies > 0:
                            tot_sc -= hit_allies * 65.0
                        if tot_sc > best_aoe_score:
                            best_aoe_score = tot_sc
                            best_aoe = (sk, e.tile, hit_enemies)
                            best_aoe_kills = cur_aoe_kills
            else:
                for e in b.actors:
                    if not e.alive or e.side == actor.side:
                        continue
                    dist = b.tile_dist(actor.tile, e.tile)
                    if dist < sk.min_r or dist > sk.max_r or abs(b.levels[e.tile] - b.levels[actor.tile]) > sk.max_lvl:
                        continue
                    # Special skill gating matching Vanilla behaviors (`AttackDecapitate`, `AttackCrushArmor`, `AttackLash`, `AttackPuncture`, `AttackKnockOut`)
                    if sk.id in ("actives.decapitate", "actives.exesword_decapitate") and e.hp_pct > 0.58:
                        continue
                    if sk.id in ("actives.crush_armor", "actives.destroy_armor", "actives.demolish_armor"):
                        if smart_lc:
                            if sk.id == "actives.demolish_armor" and "actives.smite" in actor.skills:
                                # 2H Hammer `Smite` already deals 200% armor dmg + full HP/50% direct dmg + Stagger!
                                continue
                            pri_hp = b.expected_damage_against(actor, e, pri_sk)[0] if pri_sk is not None else 20.0
                            if e.body_armor < 185 or e.hp <= 45 or avail_fat < fat_c + 22 or pri_hp >= e.hp * 0.65:
                                continue
                        elif (e.body_armor + e.head_armor) < 110:
                            continue
                    if sk.id in ("actives.lash", "actives.rf_lash_pole"):
                        if smart_lc:
                            pri_hp = b.expected_damage_against(actor, e, pri_sk)[0] if pri_sk is not None else 20.0
                            if "perk.steel_brow" in e.perks or e.head_armor >= 95 or avail_fat < fat_c + 18 or pri_hp >= e.hp * 0.85:
                                continue
                            if e.body_armor < e.head_armor + 35 and not (e.head_armor == 0 and e.body_armor >= 50):
                                continue
                        elif e.head_armor > e.body_armor + 40:
                            continue
                    if sk.id == "actives.puncture" and ((e.body_armor + e.head_armor) < 130 or b.calc_hitchance(actor, e, sk) < 42):
                        continue
                    if sk.id in ("actives.gash", "actives.rf_gouge"):
                        if "undead" in e.flags or e.injury_count >= 3 or avail_fat < fat_c + 12:
                            continue
                        if e.body_armor > 110 and b.expected_damage_against(actor, e, sk)[0] < 9.0:
                            continue
                    if sk.id in ("actives.knock_out", "actives.strike_down"):
                        if e.imm_stun or e.is_stunned or e.morale == MORALE_FLEEING:
                            continue
                        if smart_lc:
                            pri_hp = b.expected_damage_against(actor, e, pri_sk)[0] if pri_sk is not None else 20.0
                            is_apex = (
                                "racial.champion" in e.effects
                                or (e.main is not None and e.main.is_2h and not e.is_armed_ranged)
                                or e.cls in ("knight", "rf_knight_anointed", "rf_marshal", "orc_warlord", "orc_berserker", "desert_devil", "swordmaster", "rf_skeleton_medium_elite")
                            )
                            cancel_st = ("effects.riposte" in e.effects or "effects.spearwall" in e.effects or "effects.shieldwall" in e.effects) and e.hp_pct >= 0.50
                            if avail_fat < fat_c + 20 or pri_hp >= e.hp * 0.75 or (not is_apex and not cancel_st):
                                continue

                    val = self.query_target_value(b, actor, e, sk) * ap_eff_mult
                    if smart_aoe_sk1:
                        exp_sk_hp = b.expected_damage_against(actor, e, sk)[0]
                        hit_sk = b.calc_hitchance(actor, e, sk)
                        if exp_sk_hp >= e.hp * 0.90 and hit_sk >= 48 and e.morale != MORALE_FLEEING:
                            single_can_kill = True
                            val *= 1.24 * (1.14 if ("perk.berserk" in actor.perks and not actor.berserk_spent_this_turn) else 1.0)
                        elif sk.id == "actives.smite" and e.body_armor >= 170:
                            val *= 1.18
                    if actor.side == 0 and (getattr(self, "p", {}).get("g61_lich_unblock", 0.0) >= 0.5 or getattr(self, "p", {}).get("g62_necro_hills_tactics", 0.0) >= 0.5) and sk.id in ("actives.decapitate", "actives.exesword_decapitate"):
                        if "undead" in e.flags and "skeleton" not in e.flags and "ghost" not in e.flags:
                            has_e_necro = getattr(self, "p", {}).get("g62_necro_hills_tactics", 0.0) >= 0.5 and any(
                                en.alive and en.side == e.side and "actives.raise_undead" in en.skills for en in b.actors
                            )
                            if has_e_necro and b.expected_damage_against(actor, e, sk)[0] >= e.hp * 0.72:
                                val *= 1.52
                            elif b.expected_damage_against(actor, e, sk)[0] >= e.hp * 0.85:
                                val *= 1.35
                    if sk.id in ("actives.crush_armor", "actives.destroy_armor", "actives.demolish_armor"):
                        val *= 1.28 if (smart_lc and e.body_armor >= 205) else 1.12
                    elif sk.id in ("actives.lash", "actives.rf_lash_pole"):
                        val *= 1.38 if (smart_lc and e.head_armor <= 60 and e.body_armor >= 120) else 1.12
                    elif sk.id in ("actives.knock_out", "actives.strike_down") and not e.imm_stun and not e.is_stunned:
                        val *= 1.18
                    elif sk.id in ("actives.gash", "actives.rf_gouge") and "undead" not in e.flags and e.injury_count == 0 and e.body_armor <= 90:
                        val *= 1.18
                    if use_rollout_22 and e.morale != MORALE_FLEEING:
                        single_cands.append((val, sk, e, max(1, actor.ap // max(1, ap_c))))
                    if val > best_single_score:
                        best_single_score = val
                        best_single = (sk, e)

        if use_rollout_22 and len(single_cands) >= 2 and best_single is not None:
            # Keep distinct targets among Top-3 competitive melee candidates and run 22-ply cross-turn micro-rollout!
            single_cands.sort(key=lambda x: x[0], reverse=True)
            top_by_tgt: Dict[int, Tuple[float, SkillState, ActorState, int]] = {}
            for vc, skc, ec, nsw in single_cands:
                if vc >= best_single_score * 0.76 and ec.uid not in top_by_tgt:
                    top_by_tgt[ec.uid] = (vc, skc, ec, nsw)
                    if len(top_by_tgt) >= 3:
                        break
            if len(top_by_tgt) >= 2:
                c_list = list(top_by_tgt.values())
                evs = [self.eval_22ply_micro_rollout(b, actor, actor.tile, ec, skc, min(2, nsw)) for _, skc, ec, nsw in c_list]
                mean_ev = sum(evs) / float(len(evs))
                best_comb_sc = -99999.0
                for (vc, skc, ec, _), ev_i in zip(c_list, evs):
                    ro_delta = ev_i - mean_ev
                    comb_sc = vc * (1.0 + max(-0.10, min(0.12, ro_delta * 0.0055)))
                    if comb_sc > best_comb_sc:
                        best_comb_sc = comb_sc
                        best_single = (skc, ec)
                        best_single_score = comb_sc

        aoe_req_mult = 1.12
        if smart_aoe_sk1 and best_aoe is not None:
            aoe_sk_c, _, aoe_hit_list = best_aoe
            fat_pct = actor.fat / float(max(1, actor.fat_max))
            n_hit_e = len(aoe_hit_list)
            # Living fighters skip wasteful non-lethal AoEs in favor of focused Skill-1 (especially when `n_prim > 1 + n_after`),
            # while preserving 3-target sweeps when heavily outnumbered (`n_live_foes >= 15` & `n_hit_e >= 3`)!
            if best_aoe_kills == 0 and not (n_hit_e >= 3 and n_live_foes >= 15 and b.oath in (1, 2)):
                aoe_req_mult = 1.32 + max(0.0, fat_pct - 0.40) * 0.50
                if single_can_kill:
                    aoe_req_mult += 0.24
                if best_single is not None:
                    p_ap = max(1, best_single[0].ap)
                    n_prim = actor.ap // p_ap
                    n_after = max(0, (actor.ap - aoe_sk_c.ap) // p_ap)
                    if n_prim > 1 + n_after:
                        aoe_req_mult = max(aoe_req_mult, (n_prim - n_after) * 1.15)
                if aoe_sk_c.id in ("actives.thresh", "actives.round_swing"):
                    aoe_req_mult = max(aoe_req_mult, 1.52)

        if best_aoe is not None and best_aoe_score > max(20.0, best_single_score * aoe_req_mult):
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

    def _has_meaningful_ranged_shot_from_tile(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        from_tile: int,
        enemies: List[ActorState],
        check_afford: bool = True,
    ) -> bool:
        """Gen 63 (#11): Exact port of `hasRangedShotAvailable` (`autopilot.nut:1388`), filtering <20% scratch shots, Ghosts, & <35% shielded skeletons."""
        w = actor.main
        if not actor.is_armed_ranged or w is None or not b.has_usable_ammo(actor):
            return False
        if (w.is_xbow or w.is_firearm) and not w.is_loaded:
            return False
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        rng_sks = [
            sk for sk in actor.skills.values()
            if sk.is_atk and sk.is_ranged and (not check_afford or (actor.ap >= sk.ap and avail_fat >= sk.fat))
        ]
        if not rng_sks:
            return False
        u_lvl = int(b.levels[from_tile])
        for e in enemies:
            if not e.alive or e.side == actor.side:
                continue
            if e.cls in ("ghost", "rf_banshee") or "ghost" in e.flags:
                continue
            d = b.tile_dist(from_tile, e.tile)
            for sk in rng_sks:
                is_xbow_sk = sk.id in ("actives.shoot_bolt", "actives.shoot_stake", "actives.fire_handgonne")
                lvl_adv = 0 if is_xbow_sk else (max(0, u_lvl - int(b.levels[e.tile])) if sk.max_r >= 4 else 0)
                if d < sk.min_r or d > sk.max_r + lvl_adv:
                    continue
                if not has_line_of_sight(from_tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                    continue
                return True
        return False

    def _try_engage_ranged(self, b: HeadlessBattle, actor: ActorState, hold_clean_lane: bool = False):
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        use_g63_coord = actor.side == 0 and getattr(self, "p", {}).get("g63_s11_rng_filter", getattr(self, "p", {}).get("g63_ally_wait_coord", 0.0)) >= 0.5
        w_chk = actor.main
        if actor.side == 0 and actor.ap <= 2 and w_chk is not None and b.zoc_count_at(actor.tile, actor.side) == 0:
            if use_g63_coord:
                act_es = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
                if self._has_meaningful_ranged_shot_from_tile(b, actor, actor.tile, act_es, check_afford=False):
                    return False
            elif any(e.alive and e.side != actor.side and w_chk.r_min <= b.tile_dist(actor.tile, e.tile) <= w_chk.r_max for e in b.actors):
                return False
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, actor.ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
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
        hg_prio = getattr(self, "p", {}).get("ranged_high_ground", 0.0) >= 0.5
        r2_safe = actor.side == 0 and getattr(self, "p", {}).get("g61_ranged_2shot_safe", 0.0) >= 0.5
        cur_lvl = int(b.levels[actor.tile])
        has_shot_here = False
        if r2_safe and not b.bad_terrain[actor.tile] and b.zoc_count_at(actor.tile, actor.side) == 0 and b.has_usable_ammo(actor) and (not (w.is_xbow or w.is_firearm) or w.is_loaded):
            if use_g63_coord:
                has_shot_here = self._has_meaningful_ranged_shot_from_tile(b, actor, actor.tile, enemies, check_afford=False)
            else:
                for e in enemies:
                    d_here = b.tile_dist(actor.tile, e.tile)
                    eff_rm_here = w.r_max + (max(0, cur_lvl - int(b.levels[e.tile])) if w.r_max >= 4 else 0)
                    if w.r_min <= d_here <= eff_rm_here and has_line_of_sight(actor.tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                        has_shot_here = True
                        break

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
            if r2_safe:
                # Preserve Bow 2x Quick Shot (`8 AP`) against unnecessary forward flat-ground steps when an enemy is already in range!
                if has_shot_here and w.is_bow and min_ed < cur_min_ed and int(b.levels[t]) <= cur_lvl:
                    if actor.ap >= shoot_ap * 2 and (actor.ap - ap_c) < shoot_ap * 2:
                        continue
                # Never walk forward into `dist <= 2` of any melee enemy or `dist <= 3` of an unengaged Reach-2 Billman/Pike!
                melee_threats = [e for e in enemies if not e.is_armed_ranged]
                if melee_threats:
                    cur_md = min(b.tile_dist(actor.tile, e.tile) for e in melee_threats)
                    new_md = min(b.tile_dist(t, e.tile) for e in melee_threats)
                    if new_md <= 2 and (cur_md > 2 or new_md < cur_md):
                        continue
                    uneng_r2 = [e for e in melee_threats if e.ideal_range >= 2 and b.zoc_count_at(e.tile, e.side) == 0]
                    if has_shot_here and uneng_r2:
                        cur_r2d = min(b.tile_dist(actor.tile, e.tile) for e in uneng_r2)
                        new_r2d = min(b.tile_dist(t, e.tile) for e in uneng_r2)
                        if new_r2d <= 3 and new_r2d < cur_r2d:
                            continue

            can_fire_now = (actor.ap - ap_c) >= shoot_ap and (not (w.is_xbow or w.is_firearm) or w.is_loaded) and b.has_usable_ammo(actor)
            best_shot_here = 0.0
            has_elev_adv = False
            if can_fire_now or min_ed <= w.r_max + max(1, int(b.levels[t])):
                for e in enemies:
                    if use_g63_coord and (e.cls in ("ghost", "rf_banshee") or "ghost" in e.flags):
                        continue
                    d = b.tile_dist(t, e.tile)
                    lvl_diff_te = int(b.levels[t]) - int(b.levels[e.tile])
                    eff_r_max = w.r_max + (max(0, lvl_diff_te) if w.r_max >= 4 else 0)
                    if w.r_min <= d <= eff_r_max:
                        if has_line_of_sight(t, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                            if lvl_diff_te >= 1:
                                has_elev_adv = True
                            blks = get_ranged_blocked_actors(t, e.tile, actor.uid, e.uid, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.occ_actor, b.grid_lookup)
                            clean_bonus = 28.0 if len(blks) == 0 else (16.0 if "perk.rf_through_the_ranks" in actor.perks else 5.0)
                            # Asymmetric height hit bonus: +10% capped uphill vs -10%*lvl downhill!
                            elev_hit_b = (10.0 if lvl_diff_te >= 1 else (lvl_diff_te * 10.0)) if hg_prio else 0.0
                            best_shot_here = max(best_shot_here, clean_bonus + (20.0 if can_fire_now else 0.0) + elev_hit_b)

            dist_err = abs(min_ed - ideal_r)
            t_lvl = int(b.levels[t])
            if best_shot_here == 0.0 and cur_min_ed > w.r_max:
                if min_ed >= cur_min_ed:
                    continue
                # Far outside firing range (e.g. Mirror R1 x=6 vs x=23): reward closing distance toward firing range!
                sc = (cur_min_ed - min_ed) * 8.5 + t_lvl * (10.0 if hg_prio else 6.0) - ap_c * 1.0
            else:
                sc = best_shot_here - dist_err * 6.0 + t_lvl * (10.0 if hg_prio else 6.0) - ap_c * 1.2
            if hg_prio:
                if has_elev_adv:
                    sc += 12.0
                if t_lvl < cur_lvl and cur_min_ed >= 3:
                    sc -= (cur_lvl - t_lvl) * 20.0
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

        pri_sk_chk = self._best_primary_attack_skill(actor)
        chk_min_r = pri_sk_chk.min_r if pri_sk_chk is not None else 1
        chk_max_r = pri_sk_chk.max_r if pri_sk_chk is not None else actor.ideal_range
        chk_max_lvl = pri_sk_chk.max_lvl if pri_sk_chk is not None else 1
        # Vanilla `ai_engage_melee`: if an attackable non-fleeing enemy is ALREADY within weapon melee range
        # (e.g. a 2-tile Polearm at `dist == 2` with 4 leftover AP after striking), do NOT wander away!
        if any(
            e.morale != MORALE_FLEEING
            and chk_min_r <= b.tile_dist(actor.tile, e.tile) <= chk_max_r
            and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= chk_max_lvl
            for e in enemies
        ):
            return False
        # Do not walk away after raising Shieldwall this turn when enemies are within 2 hexes
        if "effects.shieldwall" in actor.effects and any(b.tile_dist(actor.tile, e.tile) <= 2 for e in enemies):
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
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )

        pri_sk = self._best_primary_attack_skill(actor)
        min_r = pri_sk.min_r if pri_sk is not None else 1
        max_r = pri_sk.max_r if pri_sk is not None else actor.ideal_range
        max_lvl_melee = pri_sk.max_lvl if pri_sk is not None else 1
        flank_m = flank_override if flank_override is not None else actor.flank_mult

        # Phase A: Search 1-turn reachable attack destinations (`AP_StepNHit` / 1-turn `EngageMelee`)
        use_g63_hold = (
            actor.side == 0
            and not actor.is_summon
            and not actor.is_lich
            and hasattr(self, "_assess_frontline_state")
            and getattr(self, "p", {}).get("g63_distance_hold_discipline", 0.0) >= 0.5
        )
        use_g63_coord_mv = (
            actor.side == 0
            and getattr(self, "p", {}).get("g63_s9_12_lanes", getattr(self, "p", {}).get("g63_ally_wait_coord", 0.0)) >= 0.5
        )
        unacted_tanks_mv: List[ActorState] = []
        ally_shooters_mv: List[ActorState] = []
        ally_polearms_mv: List[ActorState] = []
        if use_g63_coord_mv:
            if b.round <= 3 and not actor.has_shield and actor.ideal_range == 1 and not actor.is_summon and not actor.is_lich and "isChief" not in actor.flags:
                unacted_tanks_mv = [
                    a for a in b.actors
                    if a.alive and a.side == 0 and a.faction == 1 and not a.is_summon and a.uid != actor.uid and not a.is_turn_done and a.ap >= 4
                    and a.has_shield and b.zoc_count_at(a.tile, 0) == 0
                ]
            if not actor.has_shield:
                ally_shooters_mv = [
                    a for a in b.actors
                    if a.alive and a.side == 0 and a.uid != actor.uid and a.is_armed_ranged and a.main is not None
                    and b.zoc_count_at(a.tile, 0) == 0 and "perk.rf_through_the_ranks" not in a.perks
                ]
            if actor.ideal_range == 1:
                ally_polearms_mv = [
                    a for a in b.actors
                    if a.alive and a.side == 0 and a.uid != actor.uid and not a.is_armed_ranged and not a.has_shield
                    and a.ideal_range >= 2 and not a.is_turn_done and a.ap >= 5
                ]
        fl_st_mv = self._assess_frontline_state(b) if use_g63_hold else None
        req_atk_ap_mv = pri_sk.ap if pri_sk is not None else (6 if (actor.main is not None and actor.main.is_2h) else 4)
        use_rollout_mv = (
            actor.side == 0
            and not actor.is_summon
            and hasattr(self, "eval_22ply_micro_rollout")
            and getattr(self, "p", {}).get("g61_micro_rollout_22ply", 0.0) >= 0.5
        )
        dest_cands: List[Tuple[float, int, Optional[ActorState], int]] = []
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
            best_e_here: Optional[ActorState] = None
            best_swings_here = 0
            for e in enemies:
                dist = b.tile_dist(t, e.tile)
                if min_r <= dist <= max_r and abs(b.levels[e.tile] - b.levels[t]) <= max_lvl_melee:
                    nsw_here = 0
                    eff_atk_here = req_atk_ap_mv
                    if pri_sk is not None:
                        atk_ap, _ = b.effective_skill_cost(actor, pri_sk, add_tiles=int(best_steps[t]), dest_tile=t)
                        eff_atk_here = atk_ap
                        if actor.ap - ap_c >= atk_ap:
                            nsw_here = max(1, (actor.ap - ap_c) // max(1, atk_ap))
                    if fl_st_mv is not None:
                        if self._is_bad_opening_protrusion_or_descent(b, actor, t, e, fl_st_mv):
                            continue
                        if nsw_here == 0 and self._is_giving_melee_first_strike(b, actor, t, fl_st_mv, actor.ap - ap_c, eff_atk_here):
                            continue
                    tv = self.query_target_value(b, actor, e, pri_sk, from_tile=t)
                    surr = b.surrounded_count(e, actor, t)
                    tv += surr * 8.5 * flank_m
                    if nsw_here >= 1:
                        tv *= 1.42 * (polearm_step_bonus if actor.ideal_range >= 2 else 1.0)
                    if tv > best_tgt_here:
                        best_tgt_here = tv
                        best_e_here = e
                        best_swings_here = nsw_here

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
                if use_g63_coord_mv:
                    # Gen 63 (#9): 0-swing unshielded 1-tile DPS softly yields frontline ZoC slots reachable this turn by an unacted Shieldbearer!
                    if best_swings_here == 0 and dz >= 1 and unacted_tanks_mv:
                        if any(b.tile_dist(tk.tile, t) <= min(2, max(1, tk.ap // 2)) for tk in unacted_tanks_mv):
                            sc -= 18.0
                    # Gen 63 (#12A): Avoid stepping directly onto the adjacent firing-line hex of a loaded Crossbow / Bow!
                    if ally_shooters_mv and best_e_here is not None:
                        for sh in ally_shooters_mv:
                            if b.tile_dist(sh.tile, t) == 1 and b.tile_dist(t, best_e_here.tile) < b.tile_dist(sh.tile, best_e_here.tile):
                                sc -= 12.0 if (sh.main is not None and sh.main.is_xbow and sh.main.is_loaded and not sh.is_turn_done) else 5.0
                if (
                    actor.side == 0
                    and b.oath != 1
                    and best_swings_here == 0
                    and b.round <= 3
                    and not actor.has_shield
                    and actor.ideal_range == 1
                    and not actor.is_summon
                    and not actor.is_lich
                    and getattr(self, "p", {}).get("g63_s4_nomad_tactics", 0.0) >= 0.5
                ):
                    has_sh_scr = any(
                        b.neighbors[t, ds] >= 0 and b.occ_actor[b.neighbors[t, ds]] >= 0
                        and b.actors[b.occ_actor[b.neighbors[t, ds]]].side == 0
                        and (b.actors[b.occ_actor[b.neighbors[t, ds]]].has_shield or b.actors[b.occ_actor[b.neighbors[t, ds]]].faction == 2)
                        for ds in range(6)
                    )
                    if not has_sh_scr:
                        dirt_cnt = sum(
                            1 for ef in enemies
                            if ef.morale != MORALE_FLEEING and not ef.is_stunned and not ef.is_rooted
                            and "actives.throw_dirt" in ef.skills
                            and b.tile_dist(t, ef.tile) <= 2 and b.zoc_count_at(ef.tile, ef.side) == 0
                        )
                        if dirt_cnt > 0:
                            sc -= min(2, dirt_cnt) * 20.0
                if use_rollout_mv:
                    dest_cands.append((sc, t, best_e_here, best_swings_here))
                if sc > best_dest_sc:
                    best_dest_sc = sc
                    best_dest = t

        if use_rollout_mv and len(dest_cands) >= 2:
            dest_cands.sort(key=lambda x: x[0], reverse=True)
            best_nsw0 = dest_cands[0][3]
            # Strictly preserve same-turn strike capability (`c[3] >= 1` when top candidate attacks this turn) so rollout never downgrades an attack into passive pacing!
            top4 = [
                c for c in dest_cands[:4]
                if c[0] >= dest_cands[0][0] - 10.0 and (best_nsw0 == 0 or c[3] >= 1)
            ]
            if len(top4) >= 2:
                evs_m = [self.eval_22ply_micro_rollout(b, actor, t_c, e_c, pri_sk, min(2, nsw_c)) for _, t_c, e_c, nsw_c in top4]
                mean_ev_m = sum(evs_m) / float(len(evs_m))
                best_ro_tot = -99999.0
                for (sc_c, t_c, _, _), ev_i in zip(top4, evs_m):
                    ro_delta = ev_i - mean_ev_m
                    tot_c = sc_c + max(-8.0, min(8.0, ro_delta * 0.22))
                    if tot_c > best_ro_tot:
                        best_ro_tot = tot_c
                        best_dest = t_c

        if best_dest >= 0:
            b.move_actor_along_path(
                actor, best_dest, int(best_ap[best_dest]), int(best_fat[best_dest]), int(best_steps[best_dest])
            )
            return True

        # Phase B: Multi-turn approach (`find_approach_path_dijkstra`) toward highest-value/closest enemy!
        active_enemies = [e for e in enemies if e.morale != MORALE_FLEEING] or enemies
        p_pol = getattr(b, "player_policy", None) if actor.side == 0 else None
        use_hot_form = (
            b.round <= 2
            and actor.side == 0
            and (actor.is_summon or actor.is_lich)
            and isinstance(p_pol, CrownJewelsAutopilotPolicy)
            and p_pol.p.get("form_hotspot_pull", 0.0) >= 0.5
        )
        hot_goal_t = p_pol._compute_frontline_threat_hotspot(b, actor.tile, active_enemies)[0] if use_hot_form else -1
        best_goal_enemy = None
        best_goal_sc = -9999.0
        for e in active_enemies:
            d = b.tile_dist(actor.tile, e.tile)
            tv = self.query_target_value(b, actor, e, pri_sk)
            sc = tv - d * 7.5
            if hot_goal_t >= 0 and d >= 4:
                sc -= min(3, b.tile_dist(e.tile, hot_goal_t)) * 1.1
            if sc > best_goal_sc:
                best_goal_sc = sc
                best_goal_enemy = e

        if best_goal_enemy is None:
            return False

        # Wait on Round 1 Phase-1 if `prefer_wait` (or Reforged `rf_military_sergeant_agent` R1 PreferWait) and enemy is far (> 5 tiles)
        min_d_any = min(b.tile_dist(actor.tile, e.tile) for e in active_enemies)
        if not actor.wait_spent and (actor.prefer_wait or "sergeant" in actor.agent_cls) and b.round == 1 and min_d_any >= 6:
            return "WAIT"

        _, path = find_approach_path_dijkstra(
            actor.tile, best_goal_enemy.tile, actor.side,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 4,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            b.dist_mat,
        )
        if len(path) == 0:
            return False

        # Pick farthest reachable step along `path` (for 2-tile polearms, stop 1 step behind shield frontline if enemies within 4 tiles!)
        chosen_step = -1
        prev_step = -1
        for p_tile in path:
            if p_tile == best_goal_enemy.tile:
                break
            if int(best_ap[p_tile]) <= actor.ap and b.occ_actor[p_tile] < 0:
                p_zoc = b.zoc_count_at(p_tile, actor.side)
                if actor.ideal_range >= 2 and p_zoc > 0:
                    break
                if fl_st_mv is not None:
                    ap_left_p = actor.ap - int(best_ap[p_tile])
                    if self._is_giving_melee_first_strike(b, actor, int(p_tile), fl_st_mv, ap_left_p, req_atk_ap_mv):
                        break
                    if self._is_bad_opening_protrusion_or_descent(b, actor, int(p_tile), best_goal_enemy, fl_st_mv):
                        break
                prev_step = chosen_step
                chosen_step = int(p_tile)

        # Gen 63 (#12A): If 0-swing approach stops on an unacted Reach-2 Polearm's `dist == 2, dz == 0` strike window or loaded Crossbow lane,
        # side-step 1 adjacent hex at equal enemy distance if open, or stop 1 step behind!
        if use_g63_coord_mv and chosen_step >= 0 and chosen_step != actor.tile and b.zoc_count_at(chosen_step, actor.side) == 0:
            blocks_pole = bool(
                ally_polearms_mv
                and b.tile_dist(chosen_step, best_goal_enemy.tile) == 2
                and any(b.tile_dist(pl.tile, chosen_step) <= 2 and b.tile_dist(pl.tile, best_goal_enemy.tile) <= 4 for pl in ally_polearms_mv)
            )
            blocks_xbow = bool(
                ally_shooters_mv
                and any(
                    sh.main is not None and sh.main.is_xbow and sh.main.is_loaded and not sh.is_turn_done
                    and b.tile_dist(sh.tile, chosen_step) == 1
                    and b.tile_dist(chosen_step, best_goal_enemy.tile) < b.tile_dist(sh.tile, best_goal_enemy.tile)
                    for sh in ally_shooters_mv
                )
            )
            if (blocks_pole or blocks_xbow) and (fl_st_mv is None or not fl_st_mv["hold_line"]):
                alt_t = -1
                cur_gd = b.tile_dist(chosen_step, best_goal_enemy.tile)
                for d_alt in range(6):
                    nb_a = b.neighbors[chosen_step, d_alt]
                    if nb_a < 0 or nb_a == actor.tile or b.occ_actor[nb_a] >= 0 or int(best_ap[nb_a]) > actor.ap or b.bad_terrain[nb_a]:
                        continue
                    if int(b.levels[nb_a]) < int(b.levels[chosen_step]):
                        continue
                    if b.zoc_count_at(nb_a, actor.side) > 0 or b.tile_dist(nb_a, best_goal_enemy.tile) > cur_gd + 1:
                        continue
                    if fl_st_mv is not None and (
                        self._is_giving_melee_first_strike(b, actor, int(nb_a), fl_st_mv, actor.ap - int(best_ap[nb_a]), req_atk_ap_mv)
                        or self._is_bad_opening_protrusion_or_descent(b, actor, int(nb_a), best_goal_enemy, fl_st_mv)
                    ):
                        continue
                    if ally_polearms_mv and b.tile_dist(nb_a, best_goal_enemy.tile) == 2 and any(b.tile_dist(pl.tile, nb_a) <= 1 for pl in ally_polearms_mv):
                        continue
                    alt_t = int(nb_a)
                    break
                if alt_t >= 0:
                    chosen_step = alt_t
                elif prev_step >= 0 and prev_step != actor.tile:
                    chosen_step = prev_step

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
            if not u.alive or u.is_turn_done or u.morale == MORALE_FLEEING or u.is_stunned:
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
                if u.alive and u.morale != MORALE_FLEEING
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
        live_uids = [u.uid for u in b.actors if u.alive and u.morale != MORALE_FLEEING]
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

        net_ev = 0.0

        def apply_soft_hit(atk: ActorState, dfn: ActorState, exp_hp_raw: float, exp_arm_raw: float, p_hit: float, n_sw: int, weight: float) -> float:
            if n_sw <= 0 or exp_hp_raw <= 0.5:
                return 0.0
            uid_d = dfn.uid
            old_surv = surv[uid_d]
            if old_surv <= 0.04:
                return 0.0
            if use_uni_ro and "perk.overwhelm" in atk.perks and atk.side != dfn.side and uid_d in unacted_uids:
                sim_ovw[uid_d] = min(7, sim_ovw.get(uid_d, 0) + n_sw)
            hp_dealt = min(sim_hp[uid_d] + 12.0, p_hit * exp_hp_raw * n_sw)
            arm_dealt = min(sim_arm[uid_d], p_hit * exp_arm_raw * n_sw)
            sim_arm[uid_d] = max(0.0, sim_arm[uid_d] - arm_dealt)
            sim_hp[uid_d] -= hp_dealt
            # Soft-kill transition eliminates the deterministic "fractional-HP zombie" artifact!
            kill_thresh = max(16.0, exp_hp_raw * 0.85)
            if sim_hp[uid_d] <= 0.0:
                new_surv = max(0.0, old_surv * (1.0 - min(0.92, p_hit * 1.05)))
            elif sim_hp[uid_d] < kill_thresh:
                p_fin = min(0.85, p_hit * (1.0 - sim_hp[uid_d] / kill_thresh))
                new_surv = old_surv * (1.0 - p_fin)
            else:
                new_surv = old_surv
            surv[uid_d] = new_surv
            delta_kill = max(0.0, old_surv - new_surv)
            w_d = val_w[uid_d]
            corpse_b = corpse_val_bonus if (dfn.side != 0 and "ghost" not in dfn.flags) else 0.0
            ev_step = (hp_dealt * 0.55 + arm_dealt * 0.14 + delta_kill * (26.0 + corpse_b)) * w_d
            if dfn.side == 0 and sim_hp[uid_d] <= dfn.hp_max * 0.25 and not dfn.is_summon and not (dfn.is_lich and b.oath == 1):
                ev_step *= 1.45
            return ev_step * weight if atk.side == 0 else -ev_step * weight

        # Step 0: Apply root actor's candidate action purely as a state transition `s -> s'` (updating `sim_hp`, `sim_arm`, `surv`)
        # without re-adding immediate Step-0 reward into `net_ev` (since `query_target_value` already scores `R_0(s, a)` with full perks/stances)!
        if cand_target is not None and cand_target.uid in surv and cand_skill is not None and n_root_swings > 0:
            ehp0, earm0 = b.expected_damage_against(root, cand_target, cand_skill)
            ph0 = b.calc_hitchance(root, cand_target, cand_skill, from_tile=cand_tile) / 100.0
            apply_soft_hit(root, cand_target, ehp0, earm0, ph0, n_root_swings, 0.0)

        # Steps 1..22: Linear greedy playout across the next 22 turns (`gamma^step` parameterized by `rollout_gamma`)
        gamma = float(self.p.get("rollout_gamma", 0.52))
        order = self._build_22ply_rollout_order(b, root.uid, max_plies=22)
        disc = 1.0
        for uid_u in order:
            disc *= gamma
            if disc < 0.002:
                break
            su = surv.get(uid_u, 0.0)
            if su <= 0.05:
                continue
            u = b.actors[uid_u]
            tu = sim_tile[uid_u]
            u_sk = self._best_primary_attack_skill(u)
            atk_ap = u_sk.ap if u_sk is not None else (6 if (u.main is not None and u.main.is_2h) else 4)
            is_rng = u.is_armed_ranged and u.main is not None
            u_netted = sim_net.get(uid_u, False) if use_uni_ro else u.is_rooted
            if is_rng:
                in_zoc_u = any(
                    surv.get(vid, 0.0) > 0.20 and b.actors[vid].side != u.side and not b.actors[vid].is_armed_ranged
                    and b.tile_dist(tu, sim_tile[vid]) == 1
                    for vid in live_uids
                )
                if in_zoc_u:
                    if use_uni_ro:
                        unacted_uids.discard(uid_u)
                        sim_ovw[uid_u] = 0
                        sim_dist[uid_u] = False
                    continue
                reach_u = u.main.r_max
                max_d_u = reach_u + (0 if u_netted else 1)
            else:
                reach_u = u_sk.max_r if u_sk is not None else max(1, u.ideal_range)
                step_b = 0 if u_netted else max(0, (min(9, u.ap_max) - atk_ap) // 2)
                max_d_u = reach_u + min(3, step_b)

            best_v: Optional[ActorState] = None
            best_v_sc = -9999.0
            best_d_uv = 99
            for vid in live_uids:
                if surv[vid] <= 0.06:
                    continue
                v = b.actors[vid]
                if v.side == u.side:
                    continue
                d_uv = b.tile_dist(tu, sim_tile[vid])
                if d_uv > max_d_u or (is_rng and d_uv < 2):
                    continue
                hp_ratio = 1.35 if sim_hp[vid] <= 38.0 else (1.15 if sim_hp[vid] <= v.hp_max * 0.55 else 1.0)
                net_mult = (1.30 if vid in unacted_uids else 1.16) if (use_uni_ro and sim_net.get(vid, False)) else 1.0
                sc_v = val_w[vid] * hp_ratio * net_mult - max(0, d_uv - reach_u) * 0.22 - sim_mdef[vid] * 0.008
                if sc_v > best_v_sc:
                    best_v_sc = sc_v
                    best_v = v
                    best_d_uv = d_uv

            if best_v is None and use_uni_ro and u_netted:
                # Netted melee unit with 0 targets in reach spends its turn breaking free instead of swinging!
                sim_net[uid_u] = False
                sim_mdef[uid_u] = float(max(0, u.mdef))
                unacted_uids.discard(uid_u)
                sim_ovw[uid_u] = 0
                sim_dist[uid_u] = False
                continue

            if best_v is not None:
                vid = best_v.uid
                if not is_rng and best_d_uv > reach_u:
                    # Advance simulated position toward `best_v` (`1-Beam` positional update)
                    for dn in range(6):
                        nb_v = int(b.neighbors[sim_tile[vid], dn])
                        if nb_v >= 0 and b.static_blocked[nb_v] == 0 and b.tile_dist(tu, nb_v) <= max_d_u - reach_u + 1:
                            sim_tile[uid_u] = nb_v
                            break
                if u_sk is not None:
                    ehp_u, earm_u = b.expected_damage_against(u, best_v, u_sk)
                else:
                    raw_d = (u.dmg_min + u.dmg_max) * 0.5
                    ehp_u = max(8.0, raw_d * 0.45)
                    earm_u = raw_d * 0.85
                if use_uni_ro:
                    # If `u` already acted once in this rollout (next-round turn), clear round-1 Distracted penalty!
                    was_dist_live = (u.distracted_turns > 0 or "effects.distracted" in u.effects)
                    if was_dist_live and not sim_dist.get(uid_u, False):
                        ehp_u /= 0.65
                        earm_u /= 0.65
                surr_v = 0
                if not is_rng:
                    surr_v = max(
                        0,
                        sum(
                            1 for aid in live_uids
                            if surv[aid] > 0.25 and b.actors[aid].side == u.side and b.tile_dist(sim_tile[aid], sim_tile[vid]) == 1
                        ) - 1,
                    )
                if use_uni_ro:
                    ovw_st = sim_ovw.get(uid_u, 0)
                    base_ovw = u.overwhelm_stacks
                    # Adjust `effective_msk` / `effective_rsk` for dynamic simulated Overwhelm stacks (`sim_ovw` vs live `base_ovw`)
                    cur_ovw_f = max(0.30, 1.0 - 0.10 * ovw_st) / max(0.30, 1.0 - 0.10 * base_ovw)
                    eff_rsk_u = int(round(u.effective_rsk() * cur_ovw_f))
                    eff_msk_u = int(round(u.effective_msk() * cur_ovw_f))
                    acc_u = eff_rsk_u - best_v.effective_rdef() - best_d_uv * 3 if is_rng else (eff_msk_u - sim_mdef[vid] + surr_v * 5)
                else:
                    acc_u = u.effective_rsk() - best_v.effective_rdef() - best_d_uv * 3 if is_rng else (u.effective_msk() - sim_mdef[vid] + surr_v * 5)
                ph_u = max(0.05, min(0.95, acc_u / 100.0))
                nsw_u = 2 if (best_d_uv <= reach_u and atk_ap <= 4 and u.ap_max >= 8) else 1
                net_ev += apply_soft_hit(u, best_v, ehp_u, earm_u, ph_u, nsw_u, su * disc)
            if use_uni_ro:
                unacted_uids.discard(uid_u)
                sim_ovw[uid_u] = 0
                sim_dist[uid_u] = False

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
            cleanup_straggler = (
                self.p.get("eg_routing_exec", 0.0) >= 0.5
                and not any(e.alive and e.side == target.side and e.morale != MORALE_FLEEING for e in b.actors)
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
    # Smart Companion Pet Unleash & Scourge Corpse Shot
    # ------------------------------------------------------------------
    def _try_smart_pet_unleash(self, b: HeadlessBattle, actor: ActorState) -> bool:
        if "isChief" in actor.flags or "actives.unleash_companion" not in actor.skills:
            return False
        unl_pet = actor.skills["actives.unleash_companion"]
        ok, _, _ = self._can_afford(b, actor, unl_pet)
        if not ok:
            return False

        enemies = [e for e in b.actors if e.alive and e.side != actor.side]
        if not enemies:
            return False
        active_enemies = [e for e in enemies if e.morale != MORALE_FLEEING]
        fleeing_cnt = len(enemies) - len(active_enemies)

        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        engaged_bros = sum(
            1 for a in b.actors if a.alive and a.side == 0 and not a.is_summon and b.zoc_count_at(a.tile, 0) > 0
        )
        allow_rear = self.p["pet_allow_rear_flank"] >= 0.5

        emergency = (
            (b.round <= 1 and ((my_zoc >= 3 and (not actor.has_shield or actor.hp_pct <= 0.60)) or (my_zoc >= 1 and actor.hp_pct <= 0.50)))
            or (b.round >= 2 and ((my_zoc >= 3) or (my_zoc >= 2 and (not actor.has_shield or actor.hp_pct <= 0.60)) or (my_zoc >= 1 and actor.hp_pct <= 0.50)))
        )
        # Exact parity with `autopilot.nut:7604`: `surround_need` requires owner already in melee (`my_zoc >= 1`) & frontline engaged;
        # `pet_allow_rear_flank` allows unleashing onto a safe rear/flank empty tile (`adj_foes == 0`, `adj_allies >= 1`) when front tiles are packed!
        surround_need = (not emergency) and b.round >= 2 and my_zoc >= 1 and engaged_bros >= 1
        safe_cleanup = (fleeing_cnt >= 2 and fleeing_cnt >= len(active_enemies)) or (b.round >= 5 and 0 < len(active_enemies) <= 5 and engaged_bros >= 1)

        if self.p.get("g63_s7_pet_hold", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5 and not emergency:
            fl_pet = self._assess_frontline_state(b)
            if fl_pet["hold_line"] or (fl_pet["engaged_bros"] == 0 and fl_pet["front_min_dist"] > 2 and not safe_cleanup):
                return False

        if not (emergency or surround_need or safe_cleanup):
            return False

        best_t = -1
        best_sc = -9999.0
        for d in range(6):
            nb = b.neighbors[actor.tile, d]
            if nb < 0 or b.occ_actor[nb] >= 0 or b.static_blocked[nb] == 1 or abs(b.levels[nb] - b.levels[actor.tile]) > 1:
                continue
            adj_foes = 0
            adj_allies = 0
            for d2 in range(6):
                n2 = b.neighbors[nb, d2]
                if n2 >= 0 and b.occ_actor[n2] >= 0 and abs(b.levels[n2] - b.levels[nb]) <= 1:
                    occ = b.actors[b.occ_actor[n2]]
                    if occ.alive:
                        if occ.side == actor.side:
                            adj_allies += 1
                        elif occ.morale != MORALE_FLEEING:
                            adj_foes += 1
            if not emergency and adj_foes >= 3:
                continue
            if surround_need and not emergency and adj_foes == 0 and not (allow_rear and adj_allies >= 2):
                continue
            min_ed = min(b.tile_dist(nb, e.tile) for e in enemies)
            sc = 20.0 + min(3, adj_allies) * 6.0 + (28.0 if adj_foes == 1 else (14.0 if adj_foes == 2 else -min_ed * 4.0))
            if sc > best_sc:
                best_sc = sc
                best_t = nb

        if best_t < 0:
            return False

        if b.trace_actions and b.round <= 4:
            b.record_trace(actor, "skill", unl_pet.id, best_t)
        self._consume_skill_cost_and_ammo(b, actor, unl_pet)
        actor.skills.pop("actives.unleash_companion", None)
        pet_kind = "dreadwolf" if (actor.acc is not None and "wolf" in actor.acc.id) else "warhound"
        b.spawn_unit_from_template(pet_kind, best_t)
        return True

    def _try_corpse_shot(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        cs = actor.skills.get("actives.pale_corpse_shot")
        if cs is None or b.oath != 2 or b.corpse_pool <= 0:
            return False
        max_shots = int(round(self.p["cshot_limit"]))
        if max_shots <= 0 or b.corpse_shots_used >= max_shots:
            return False
        if "isChief" in actor.flags or actor.is_armed_ranged or my_zoc > 0:
            return False
        if "undead" not in actor.flags and (actor.fat > actor.fat_max * 0.55 or (actor.fat_max - actor.fat) < cs.fat + 14):
            return False
        ok, _, _ = self._can_afford(b, actor, cs)
        if not ok:
            return False

        enemies = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
        if len(enemies) < 2:
            return False

        my_nearest = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
        if actor.has_shield:
            if my_nearest < 2:
                return False
            if my_nearest == 2 and actor.ap < cs.ap + 4:
                return False
        elif actor.ideal_range >= 2:
            if my_nearest < 2:
                return False
        else:
            if my_nearest <= 2:
                return False

        chief = next((c for c in b.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
        ce_range = 6
        raise_range = 9
        if chief is not None and "actives.bgp_corpse_explosion" in chief.skills:
            ce_range = max(6, chief.skills["actives.bgp_corpse_explosion"].max_r)
        if chief is not None and "actives.bgp_necro_raise" in chief.skills:
            raise_range = max(9, chief.skills["actives.bgp_necro_raise"].max_r)

        corpse_tiles = [t for t in range(b.n_tiles) if b.has_usable_corpse(t)]
        min_clump = int(round(self.p["cshot_min_cluster"]))
        cval_split = self.p.get("g62_corpse_val_split", 0.0) >= 0.5
        alive_undead_cs = sum(1 for u in b.actors if u.alive and u.side == 0 and u.faction == 2 and "undead" in u.flags) if cval_split else 99
        pale_shot_cnt = sum(1 for ct in corpse_tiles if int(b.corpse_actor[ct]) == -2) if cval_split else 0
        can_melee_now = (
            cval_split and not actor.has_shield and actor.ideal_range == 1 and self._has_same_turn_melee_strike(b, actor, enemies)
        )

        best_e = None
        best_sc = 0.0
        for e in enemies:
            d = b.tile_dist(actor.tile, e.tile)
            if d < 1 or d > cs.max_r or b.has_usable_corpse(e.tile, allow_guard=True):
                continue
            if not has_line_of_sight(actor.tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                continue
            # Avoid friendly fire splash if ally adjacent to target at d >= 2
            if d >= 2 and any(
                b.neighbors[e.tile, dir_i] >= 0
                and b.occ_actor[b.neighbors[e.tile, dir_i]] >= 0
                and b.actors[b.occ_actor[b.neighbors[e.tile, dir_i]]].side == actor.side
                for dir_i in range(6)
            ):
                continue

            near_e = sum(1 for fe in enemies if b.tile_dist(e.tile, fe.tile) <= 1)
            cursed_e = sum(1 for fe in enemies if b.tile_dist(e.tile, fe.tile) <= 1 and fe.curse_turns > 0)
            is_lethal_shot = cval_split and e.hp <= 20
            is_uneng_melee_seed = (
                cval_split
                and b.round <= 7
                and alive_undead_cs < 7
                and pale_shot_cnt < 2
                and "skeleton" not in e.flags
                and not e.is_armed_ranged
                and not e.is_rooted
                and not e.is_stunned
                and b.zoc_count_at(e.tile, e.side) == 0
                and chief is not None
                and b.tile_dist(chief.tile, e.tile) <= raise_range
            )
            if near_e < 2 and not (is_lethal_shot or is_uneng_melee_seed):
                continue
            if can_melee_now and near_e < 4 and not is_lethal_shot:
                continue

            # Skip redundant corpse stacking if an adjacent corpse already covers this cluster
            redundant = False
            for ct in corpse_tiles:
                if b.tile_dist(ct, e.tile) <= 1:
                    c_near = sum(1 for fe in enemies if b.tile_dist(ct, fe.tile) <= 1)
                    if near_e < c_near + 2 and not (is_lethal_shot and b.occ_actor[ct] >= 0):
                        redundant = True
                        break
            if redundant:
                continue

            in_ce = chief is not None and b.tile_dist(chief.tile, e.tile) <= ce_range
            in_raise = chief is not None and b.tile_dist(chief.tile, e.tile) <= raise_range
            sc = 0.0
            if in_ce and near_e >= max(4, min_clump):
                sc = 7.5 + near_e * 1.1 + cursed_e * 0.7
            elif cval_split and in_raise and is_lethal_shot:
                # Lethal Corpse Shot kills `e` immediately -> empty tile -> Mentor raises 100%-HP Ironclad Zombie same round!
                sc = 8.4 + near_e * 0.6
            elif in_ce and near_e >= min_clump and len(corpse_tiles) < 4:
                sc = 5.2 + near_e * 0.8 + cursed_e * 0.5
            elif is_uneng_melee_seed:
                # Approaching unengaged melee steps off `e.tile` on its turn -> Mentor raises 100%-HP + 41/41 Ironclad Zombie!
                sc = (6.3 if alive_undead_cs < 5 else 4.7) + min(3, near_e) * 0.55 + (0.6 if not e.is_turn_done else 0.0)
            elif len(corpse_tiles) < 2 and near_e >= 2:
                sc = 3.2 + near_e * 0.4
                if cval_split and e.is_armed_ranged:
                    sc -= 1.5
            if sc > best_sc:
                best_sc = sc
                best_e = e

        if best_e is not None:
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", cs.id, best_e.tile)
            self._consume_skill_cost_and_ammo(b, actor, cs)
            b.cast_corpse_shot(actor, cs, best_e.tile)
            return True
        return False

    # ------------------------------------------------------------------
    # Pale Sovereign Chief Mentor & Necromancy Turn Logic (Doctrines 2, 3, 4 + Scourge)
    # ------------------------------------------------------------------
    def _step_pale_mentor_or_necro(self, b: HeadlessBattle, actor: ActorState) -> Optional[bool]:
        is_chief = "isChief" in actor.flags

        if not is_chief and self._try_smart_pet_unleash(b, actor):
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
                "actives.bgp_necro_curse_of_ages",
                "actives.bgp_corpse_explosion",
            )
        )
        if not is_chief and not has_necro:
            return None

        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        enemies = [e for e in b.actors if e.alive and e.side != actor.side]
        if not enemies:
            return False
        active_enemies = [e for e in enemies if e.morale != MORALE_FLEEING] or enemies

        # Emergency disengage if Chief is in enemy ZoC!
        if is_chief and my_zoc > 0:
            if self._try_disengage(b, actor):
                return True

        # Optional Mentor 1-tile safe forward step toward Frontline Threat Hotspot BEFORE summoning (`mentor_pre_summon_step`):
        # On R1 (9 AP vs 3 AP Unleash + 4 AP Summon = 7 AP -> 2 AP spare!) or R2+ when forward adjacent tiles toward the hotspot are blocked
        # or Mentor is >= 6 tiles from the hotspot, step 1 safe 0-ZoC tile closer while strictly preserving cast AP!
        if (
            is_chief
            and self.p.get("mentor_pre_summon_step", 0.0) >= 0.5
            and my_zoc == 0
            and not actor.is_rooted
            and actor.tiles_moved_this_turn == 0
            and actor.hp_pct >= 0.80
        ):
            unl_chk = actor.skills.get("actives.unleash_companion")
            need_unl = unl_chk is not None and not b.lich_deployed
            has_free_sum = (b.zombie_free_left + b.skel_free_left) > 1
            if need_unl or (has_free_sum and b.round <= 2):
                req_cast_ap = (3 if need_unl else 0) + (4 if (has_free_sum and b.round == 1) else (6 if b.round == 2 else 4))
                if actor.ap - 2 >= req_cast_ap and (actor.fat_max - actor.fat) >= 28:
                    hot_t, _ = self._compute_frontline_threat_hotspot(b, actor.tile, active_enemies)
                    if hot_t >= 0:
                        cur_hd = b.tile_dist(actor.tile, hot_t)
                        fwd_empty = any(
                            b.neighbors[actor.tile, d] >= 0
                            and b.occ_actor[b.neighbors[actor.tile, d]] < 0
                            and b.static_blocked[b.neighbors[actor.tile, d]] == 0
                            and abs(b.levels[b.neighbors[actor.tile, d]] - b.levels[actor.tile]) <= 1
                            and b.tile_dist(b.neighbors[actor.tile, d], hot_t) < cur_hd
                            for d in range(6)
                        )
                        is_hilly_map = int(np.max(b.levels)) >= 2
                        has_orc_chargers = sum(1 for e in active_enemies if "actives.charge" in e.skills) >= 2
                        if (not fwd_empty and cur_hd >= 4) or (is_hilly_map and not has_orc_chargers and cur_hd >= 6):
                            best_st = -1
                            best_st_sc = -999.0
                            for d in range(6):
                                nb = b.neighbors[actor.tile, d]
                                if nb < 0 or b.occ_actor[nb] >= 0 or b.static_blocked[nb] == 1:
                                    continue
                                step_ap = int(actor.move_ap_costs()[b.tile_types[nb]]) + max(0, int(b.levels[nb]) - int(b.levels[actor.tile])) * actor.lvl_ap
                                if step_ap > 2 or actor.ap - step_ap < req_cast_ap or b.zoc_count_at(nb, 0) > 0:
                                    continue
                                nb_melee_d = min((b.tile_dist(nb, e.tile) for e in active_enemies if not e.is_armed_ranged), default=99)
                                if nb_melee_d < 4:
                                    continue
                                nb_hd = b.tile_dist(nb, hot_t)
                                if nb_hd >= cur_hd:
                                    continue
                                # Must have at least 2 empty adjacent tiles around `nb` (when `need_unl` + summon) or 1 empty forward tile!
                                empty_adj = sum(
                                    1 for d2 in range(6)
                                    if b.neighbors[nb, d2] >= 0 and b.occ_actor[b.neighbors[nb, d2]] < 0 and b.static_blocked[b.neighbors[nb, d2]] == 0
                                )
                                if empty_adj < (2 if need_unl else 1):
                                    continue
                                sc_st = (cur_hd - nb_hd) * 10.0 + empty_adj * 2.0 + int(b.levels[nb]) * 2.0
                                if sc_st > best_st_sc:
                                    best_st_sc = sc_st
                                    best_st = nb
                            if best_st >= 0:
                                step_ap = int(actor.move_ap_costs()[b.tile_types[best_st]]) + max(0, int(b.levels[best_st]) - int(b.levels[actor.tile])) * actor.lvl_ap
                                step_fat = int(actor.fat_costs[b.tile_types[best_st]]) + max(0, int(b.levels[best_st]) - int(b.levels[actor.tile])) * actor.lvl_fat
                                b.move_actor_along_path(actor, best_st, step_ap, step_fat, 1)
                                return True

        # 1. Doctrine 3: Chief Unleashes Lich King (`actives.unleash_companion`) immediately onto strictly adjacent (`max_r = 1`) Front-Row tile!
        unl = actor.skills.get("actives.unleash_companion")
        if is_chief and unl is not None and not b.lich_deployed:
            ok, _, _ = self._can_afford(b, actor, unl)
            if ok:
                spawn_t, screen_v = self._score_best_summon_tile(b, actor, active_enemies, max_range=1, is_zombie=False, is_lich_unleash=True)
                if spawn_t >= 0 and screen_v > 0.0:
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", unl.id, spawn_t)
                    self._consume_skill_cost_and_ammo(b, actor, unl)
                    actor.skills.pop("actives.unleash_companion", None)
                    b.spawn_unit_from_template("lich", spawn_t)
                    return True

        # Gather battlefield undead / corpse context matching `autopilot.nut`
        alive_undead = sum(
            1 for u in b.actors if u.alive and u.side == 0 and u.faction == 2 and "undead" in u.flags
        )
        corpse_tiles = [t for t in range(b.n_tiles) if b.has_usable_corpse(t)]
        min_melee_d = min(
            (b.tile_dist(actor.tile, e.tile) for e in active_enemies if not e.is_armed_ranged),
            default=99,
        )
        shooter_d = min(
            (b.tile_dist(actor.tile, e.tile) for e in active_enemies if e.is_armed_ranged),
            default=99,
        )
        any_crisis = (
            my_zoc > 0
            or min_melee_d <= 2
            or (actor.hp_pct < 0.65 and (min_melee_d <= 4 or shooter_d <= 8))
            or (b.round >= 4 and alive_undead <= 3)
        )

        # Evaluate competing Necro/Scourge/Champion actions using exact `A.Actions` score scale!
        best_act = None
        best_score = 0.0

        # Action A: Free Summons (`pale_summon_zombie` & `pale_summon_skeleton`, Doctrine 2!)
        sum_z = actor.skills.get("actives.pale_summon_zombie")
        sum_s = actor.skills.get("actives.pale_summon_skeleton")
        tot_free = b.zombie_free_left + b.skel_free_left
        if tot_free > 0:
            for s_sk, free_cnt, tmpl_n, base_b in (
                (sum_z, b.zombie_free_left, "zombie", 18.0),
                (sum_s, b.skel_free_left, "skeleton", 17.0),
            ):
                if s_sk is None or free_cnt <= 0:
                    continue
                ok, _, _ = self._can_afford(b, actor, s_sk)
                if not ok:
                    continue
                # Doctrine 2: Reserve the LAST free summon charge for Skeleton crisis/arrow-shield!
                if tot_free <= 1 and not any_crisis:
                    continue
                if not any_crisis and tmpl_n == "skeleton" and b.skel_free_left <= 1 and b.zombie_free_left >= 1:
                    continue
                st, screen_val = self._score_best_summon_tile(b, actor, active_enemies, max_range=1, is_zombie=(tmpl_n == "zombie"))
                if st < 0 or screen_val <= 0.0:
                    continue
                sc = screen_val + (20.0 if (tot_free <= 1 and any_crisis) else (base_b if b.round <= 3 else 10.0))
                # Round 2-3 Oath-specific pacing:
                # - Scourge (`actives.bgp_corpse_explosion`): on R2-R3 when frontline screen is solid (`alive_undead >= 5`) and a corpse
                #   in range ALREADY has >= 5 active enemies in blast radius, yield summon so Mentor executes the 8-AP `Curse + CE` nuke!
                #   (Keep `ap <= 5` cap strictly on R2 so `pale_weaken` never steals R3's free zombie blocker!)
                # - Champion (`actives.bgp_necro_flesh_reforge`): yield summon in R2-R3 when casting summon would starve Lich King's
                #   `Possess` + `Infusion` (R2) or `Possess` + `Bone Armor Flesh Reforge` (R3)!
                oath_r23 = self.p.get("g61_oath_r23_tempo", 0.0) >= 0.5
                if not any_crisis and (b.round == 2 or (oath_r23 and b.round == 3)):
                    is_scourge_chief = "actives.bgp_corpse_explosion" in actor.skills
                    if b.round == 2 and actor.ap <= 5:
                        sc = min(sc, 11.5)
                    elif b.lich_uid >= 0 and b.actors[b.lich_uid].alive and not is_scourge_chief:
                        lich = b.actors[b.lich_uid]
                        need_p = lich.possessed_turns == 0 and "actives.possess_undead" in actor.skills
                        need_i = (b.round == 2) and lich.infusion_turns == 0 and "actives.bgp_necro_infusion" in actor.skills
                        need_r = (
                            oath_r23
                            and b.round == 3
                            and "actives.bgp_necro_flesh_reforge" in actor.skills
                            and "effects.bgp_graft_bone" not in lich.effects
                            and alive_undead >= 4
                            and b.tile_dist(actor.tile, lich.tile) <= 5
                            and any(b.tile_dist(lich.tile, ct) <= 1 for ct in corpse_tiles)
                        )
                        need_ap = (3 if need_p else 0) + (3 if need_i else 0) + (3 if need_r else 0)
                        if need_ap > 0 and actor.ap >= min(6, need_ap) and (actor.ap - s_sk.ap) < min(6, need_ap):
                            sc = min(sc, 11.5)
                if sc > best_score:
                    best_score = sc
                    best_act = ("summon", s_sk, st, tmpl_n)

        # Action B: Scourge Curse of Ages (`actives.bgp_necro_curse_of_ages`)
        cval_split = self.p.get("g62_corpse_val_split", 0.0) >= 0.5
        champ_disc = self.p.get("g62_champ_corpse_discipline", 0.0) >= 0.5
        necro_hills = self.p.get("g62_necro_hills_tactics", 0.0) >= 0.5
        enemy_necros_all = [e for e in active_enemies if "actives.raise_undead" in e.skills]

        cu_sk = actor.skills.get("actives.bgp_necro_curse_of_ages")
        if cu_sk is not None:
            ok, _, _ = self._can_afford(b, actor, cu_sk)
            if ok:
                already_cursed = sum(1 for e in active_enemies if e.curse_turns > 0)
                rounds_since = b.round - b.last_curse_round
                ce_sk = actor.skills.get("actives.bgp_corpse_explosion")
                min_cu_hits = int(round(self.p["curse_min_cluster"]))
                for t in range(b.n_tiles):
                    if b.tile_dist(actor.tile, t) > max(7, cu_sk.max_r):
                        continue
                    hits = 0
                    eng_hits = 0
                    morale_vuln_c = 0
                    val = 0.0
                    for e in active_enemies:
                        if e.curse_turns == 0 and b.tile_dist(t, e.tile) <= 1:
                            hits += 1
                            if "undead" not in e.flags:
                                morale_vuln_c += 1
                            w_e = 1.75 + min(0.9, e.hp_max / 140.0)
                            if b.zoc_count_at(e.tile, e.side) > 0:
                                w_e += 0.35
                                eng_hits += 1
                            val += w_e
                    if hits < 2:
                        continue
                    if rounds_since < 2 and not (already_cursed < 2 and hits >= min_cu_hits):
                        continue
                    skel_maj_ce = sum(1 for e in active_enemies if "skeleton" in e.flags) * 2 >= len(active_enemies)
                    anc_ce_ok = self.p.get("g63_s4_ancient_breaker", 0.0) >= 0.5 and skel_maj_ce and not enemy_necros_all and alive_undead >= 5
                    combo_ready = (
                        my_zoc == 0
                        and alive_undead >= 5
                        and b.has_usable_corpse(t)
                        and ce_sk is not None
                        and b.tile_dist(actor.tile, t) <= max(6, ce_sk.max_r)
                        and actor.ap >= cu_sk.ap + ce_sk.ap
                        and (actor.fat_max - actor.fat) >= cu_sk.fat + ce_sk.fat
                        and (not necro_hills or morale_vuln_c > 0 or anc_ce_ok)
                    )
                    if combo_ready and hits >= max(4, min_cu_hits):
                        sc = min(17.8, val + 6.5 + min(2.4, max(0, hits - 5) * 0.9) + (0.5 if eng_hits >= 2 else 0.0))
                    elif hits >= min_cu_hits:
                        cap = 16.5
                        if necro_hills and enemy_necros_all and corpse_tiles and morale_vuln_c == 0:
                            # Steal Fallen Hero / Zombie Knight corpses FIRST before Enemy Necromancer raises them!
                            cap = 8.8
                        elif corpse_tiles and ((b.last_curse_round > 0 and alive_undead < 5) or (already_cursed >= 3 and alive_undead < 5)):
                            cap = 10.5
                        sc = min(cap, val + 4.2 + min(2.0, (hits - min_cu_hits) * 0.9) + (0.5 if eng_hits >= 2 else 0.0))
                    else:
                        sc = min(9.8, val * (0.55 if already_cursed >= 3 else 0.78))
                    if sc > best_score:
                        best_score = sc
                        best_act = ("curse", cu_sk, t, None)

        # Action C: Scourge Corpse Explosion (`actives.bgp_corpse_explosion`)
        ce_sk = actor.skills.get("actives.bgp_corpse_explosion")
        min_ce_ud = int(round(self.p["ce_min_undead"]))
        high_ce_hits = int(round(self.p["ce_high_hits"]))
        if ce_sk is not None and alive_undead >= min_ce_ud and corpse_tiles:
            ok, _, _ = self._can_afford(b, actor, ce_sk)
            if ok:
                w = max(0, actor.will if actor.will > 0 else actor.brav - 20)
                for ct in corpse_tiles:
                    if b.tile_dist(actor.tile, ct) > max(6, ce_sk.max_r):
                        continue
                    is_pale_shot_c = int(b.corpse_actor[ct]) == -2
                    c_hp = max(60, int(b.corpse_max_hp[ct]))
                    c_arm = max(0, int(b.corpse_armor[ct]))
                    blunt = math.floor(c_hp * (0.20 + w / 400.0))
                    cut = math.floor(c_arm * 0.25)
                    hits = 0
                    cursed_h = 0
                    lethal_h = 0
                    armored_h = 0
                    morale_h = 0
                    val = 0.0
                    for e in active_enemies:
                        if b.tile_dist(ct, e.tile) <= 1:
                            hits += 1
                            if e.curse_turns > 0:
                                cursed_h += 1
                            if e.body_armor >= 130:
                                armored_h += 1
                            if "undead" not in e.flags:
                                morale_h += 1
                            val += 1.1 + min(1.8, (blunt + cut * 0.45) / 35.0)
                            if e.hp <= blunt * 0.65:
                                val += 1.6
                                lethal_h += 1
                    if hits < 2 and lethal_h == 0:
                        continue
                    if necro_hills and morale_h == 0 and enemy_necros_all and alive_undead < 6 and hits < 5 and lethal_h < 2:
                        # Against `Necro18` while our undead screen is still building (<6), raise/steal corpses first!
                        continue
                    if (
                        morale_h == 0
                        and not enemy_necros_all
                        and sum(1 for e in active_enemies if "skeleton" in e.flags) * 2 >= len(active_enemies)
                        and self.p.get("g63_s4_ancient_breaker", 0.0) >= 0.5
                        and hits >= 4
                        and alive_undead >= 5
                        and (cursed_h >= 2 or len(corpse_tiles) >= 3 or hits >= 5 or lethal_h >= 1)
                    ):
                        val += 2.4 if (hits >= 5 or cursed_h >= 2) else 1.4
                    cursed_combo = hits >= high_ce_hits and cursed_h >= 2 and (alive_undead >= 5 or len(corpse_tiles) >= 4 or lethal_h >= 2)
                    if lethal_h == 0 and alive_undead < 5 and len(corpse_tiles) <= 2 and not cursed_combo:
                        continue
                    if my_zoc > 0 and alive_undead < 6 and lethal_h == 0:
                        sc = min(5.0, val * 0.40)
                    elif cursed_combo:
                        sc = val + 4.8 + 0.60 * min(5, cursed_h) + min(2.0, max(0, hits - high_ce_hits) * 0.85) + (0.9 if armored_h >= 2 else 0.0) + (0.8 if morale_h >= 3 else 0.0)
                    elif hits >= high_ce_hits and (alive_undead >= 5 or len(corpse_tiles) >= 5):
                        sc = val + 4.0 + min(2.0, max(0, hits - high_ce_hits) * 0.80) + (1.5 if cursed_h >= 2 else 0.0)
                    elif hits == high_ce_hits - 1 and lethal_h < 2:
                        cap4 = 9.6 if (cursed_h >= 2 and alive_undead >= 6) else (8.6 if alive_undead >= 7 and len(corpse_tiles) >= 4 else 7.2)
                        sc = min(cap4, val * (0.78 if cursed_h >= 2 else 0.65))
                    elif hits <= 3 and lethal_h < 2:
                        sc = min(3.8, val * 0.35)
                    else:
                        sc = val
                    if cval_split:
                        if is_pale_shot_c and b.occ_actor[ct] < 0 and alive_undead < 7 and hits < 5 and lethal_h < 2:
                            # Empty `PaleShot` corpse has 0 shrapnel and raises a 100%-HP + 41/41 Ironclad Zombie!
                            sc *= 0.42
                        elif not is_pale_shot_c and c_arm >= 140 and hits >= 4 and armored_h >= 1:
                            sc += min(1.5, cut / 32.0)
                    if sc > best_score:
                        best_score = sc
                        best_act = ("ce", ce_sk, ct, None)

        # Action D: Champion Possess Undead (`actives.possess_undead`, Doctrine 3!)
        pos_sk = actor.skills.get("actives.possess_undead")
        any_possessed = any(u.alive and u.side == 0 and u.possessed_turns > 0 for u in b.actors)
        if pos_sk is not None and not any_possessed:
            ok, _, _ = self._can_afford(b, actor, pos_sk)
            if ok:
                if b.lich_uid >= 0 and b.actors[b.lich_uid].alive:
                    lich = b.actors[b.lich_uid]
                    sc = 13.2
                    if sc > best_score:
                        best_score = sc
                        best_act = ("possess", pos_sk, lich.tile, lich)
                elif b.round > 2:
                    for u in b.actors:
                        if u.alive and u.side == 0 and "undead" in u.flags and u.uid != actor.uid and u.possessed_turns == 0:
                            ed = min(b.tile_dist(u.tile, e.tile) for e in active_enemies)
                            sc = (6.4 if ed <= 1 else (5.2 if ed <= 3 else 3.3)) + min(1.0, u.effective_msk() / 100.0)
                            if sc > best_score:
                                best_score = sc
                                best_act = ("possess", pos_sk, u.tile, u)

        # Action E: Champion Infusion (`actives.bgp_necro_infusion`, Locked Doctrine 3: NEVER repeat on Lich while active!)
        inf_sk = actor.skills.get("actives.bgp_necro_infusion")
        front_2h_inf = self.p.get("g61_frontline_2h_infuse", 0.0) >= 0.5
        alive_shield_bros = sum(1 for u in b.actors if u.alive and u.side == 0 and u.faction == 1 and u.has_shield)
        front_blockers = alive_undead + alive_shield_bros
        lich_graft_ready = False
        if front_2h_inf and "actives.bgp_necro_flesh_reforge" in actor.skills and b.lich_uid >= 0 and b.actors[b.lich_uid].alive and corpse_tiles:
            lu = b.actors[b.lich_uid]
            if b.tile_dist(actor.tile, lu.tile) <= 5 and ("effects.bgp_graft_bone" not in lu.effects or not lu.graft_tendon):
                if any(b.tile_dist(lu.tile, ct) <= 1 for ct in corpse_tiles):
                    lich_graft_ready = True
        if inf_sk is not None:
            ok, _, _ = self._can_afford(b, actor, inf_sk)
            if ok:
                rem_fat_after_inf = actor.fat_max - actor.fat - inf_sk.fat
                any_unbuffed_perm_2h = any(
                    u.alive and u.side == 0 and u.faction == 1 and "undead" in u.flags and not u.has_shield
                    and u.main is not None and u.main.is_2h and u.infusion_turns == 0
                    for u in b.actors
                )
                for u in b.actors:
                    if not u.alive or u.side != 0 or "undead" not in u.flags or u.uid == actor.uid:
                        continue
                    if b.tile_dist(actor.tile, u.tile) > max(8, inf_sk.max_r):
                        continue
                    wound = 1.0 - u.hp_pct
                    ed = min(b.tile_dist(u.tile, e.tile) for e in active_enemies)
                    sc = 0.0
                    if u.is_lich:
                        if u.infusion_turns > 0:
                            continue  # Locked Doctrine 3: NEVER repeat Infusion on Lich King while active!
                        if ed > 6 and b.round < 2:
                            continue
                        if wound >= 0.40:
                            sc = 13.1
                        elif b.round <= 3:
                            sc = min(13.0, 12.4 + (0.0 if u.is_turn_done else 0.6))
                        elif alive_undead < 4 and corpse_tiles:
                            sc = 8.5
                        else:
                            sc = min(13.0, 12.1 + (0.0 if u.is_turn_done else 0.7) + 1.5 * wound)
                    elif u.faction == 1:
                        is_2h_dps = not u.has_shield and u.main is not None and u.main.is_2h
                        z7_inf = (
                            self.p.get("zombie_7ap_wait_infuse", 0.0) >= 0.5
                            and not u.has_shield
                            and u.ap_max <= 7
                            and not u.is_turn_done
                            and 2 <= ed <= 3
                            and alive_undead >= 3
                        )
                        if u.infusion_turns > 0:
                            if wound < 0.70:
                                continue
                            sc = min(12.2, 10.5 + 3.0 * wound)
                        elif (
                            front_2h_inf
                            and is_2h_dps
                            and not u.is_turn_done
                            and not lich_graft_ready
                            and rem_fat_after_inf >= 24
                            and ed <= 3
                            and alive_undead >= 4
                        ):
                            # User Idea #1: Supercharge UNACTED frontline 2H undead DPS (`p6:僵尸双手锤`, `ed <= 3` including `ed == 1` in melee!)
                            # once undead screen >= 4 and Mentor has >= 24 Fatigue headroom, strictly below urgent Raise Dead (`12.0+`)!
                            sc = min(11.88, 11.60 + 0.5 * wound)
                        elif z7_inf:
                            # Unlock 7-AP 2H Zombie (`p6`: 7 -> 11 AP + -1 move AP = instant 2-3 tile step + 6-AP 2H Hammer smash!)
                            sc = min(11.9, 11.4 + 1.5 * wound)
                        elif not u.has_shield and ed <= 3 and (alive_undead >= 5 or not corpse_tiles):
                            sc = min(11.8, 10.2 + (0.0 if u.is_turn_done else 0.8) + 2.0 * wound)
                        elif wound >= 0.45:
                            sc = min(11.8, 10.4 + 2.8 * wound)
                    if sc > best_score:
                        best_score = sc
                        best_act = ("infuse", inf_sk, u.tile, u)

        # Action F: Champion Flesh Reforge (`actives.bgp_necro_flesh_reforge`: Graft 1 Bone Armor/Thorns + Graft 2 +2 Max AP!)
        fr_sk = actor.skills.get("actives.bgp_necro_flesh_reforge")
        if fr_sk is not None and corpse_tiles:
            ok, _, _ = self._can_afford(b, actor, fr_sk)
            if ok:
                for u in b.actors:
                    if not u.alive or u.side != 0 or u.uid == actor.uid or ("bgp_necro_minion" not in u.flags and not u.is_lich):
                        continue
                    if b.tile_dist(actor.tile, u.tile) > max(5, fr_sk.max_r):
                        continue
                    has_bone = "effects.bgp_graft_bone" in u.effects
                    has_tendon = u.graft_tendon or "effects.bgp_graft_tendon" in u.effects
                    if has_bone and has_tendon:
                        continue
                    graft_ct = next((ct for ct in corpse_tiles if b.tile_dist(u.tile, ct) <= 1), -1)
                    if graft_ct < 0:
                        continue
                    ed = min(b.tile_dist(u.tile, e.tile) for e in active_enemies)
                    sc = 0.0
                    if u.is_lich:
                        if champ_disc and ce_sk is None:
                            if alive_undead < 3 and len(corpse_tiles) <= 1:
                                sc = 6.0
                            elif not has_bone:
                                sc = min(13.30, 12.85 + (0.45 if ed <= 3 else 0.0))
                            elif alive_undead >= 4 or len(corpse_tiles) >= 2:
                                sc = min(12.95, 12.45 + (0.50 if ed <= 3 else 0.0))
                            else:
                                sc = 7.0
                        else:
                            if alive_undead < 4 and len(corpse_tiles) <= 1:
                                sc = 6.0
                            elif not has_bone:
                                sc = min(13.0, 12.5 + (0.5 if ed <= 3 else 0.0))
                            elif alive_undead >= 5 or len(corpse_tiles) >= 2:
                                sc = min(12.4, 11.8 + (0.5 if ed <= 3 else 0.0))
                            else:
                                sc = 7.0
                    elif alive_undead >= 6 and len(corpse_tiles) >= 3 and ed <= 3 and u.hp_max >= 110:
                        sc = 6.8 + (0.35 if has_bone else 0.0)
                    if sc > best_score:
                        best_score = sc
                        best_act = ("reforge", fr_sk, graft_ct, u)

        # Action G: Raise Undead (`actives.bgp_necro_raise`, 2 AP / 8 Fat, range 6..99)
        reserve_graft = self.p.get("champ_reserve_graft_corpse", 0.0) >= 0.5 or champ_disc
        endgame_melt_on = self.p.get("champ_endgame_melt", 0.0) >= 0.5
        lich_graft_corpse_set = set()
        if (
            reserve_graft
            and "actives.bgp_necro_flesh_reforge" in actor.skills
            and b.lich_uid >= 0
            and b.actors[b.lich_uid].alive
            and alive_undead >= 3
            and not enemy_necros_all
        ):
            lich_u = b.actors[b.lich_uid]
            miss_bone = "effects.bgp_graft_bone" not in lich_u.effects
            miss_tendon = not lich_u.graft_tendon and "effects.bgp_graft_tendon" not in lich_u.effects
            need_res = miss_bone if champ_disc else (miss_bone or miss_tendon)
            if need_res and b.tile_dist(actor.tile, lich_u.tile) <= 6:
                adj_lich_corpses = [
                    ct for ct in corpse_tiles
                    if b.tile_dist(lich_u.tile, ct) <= 1
                    and not any(
                        (e.is_armed_ranged or "actives.raise_undead" in e.skills) and b.tile_dist(ct, e.tile) <= 1
                        for e in active_enemies
                    )
                ]
                if len(adj_lich_corpses) == 1:
                    lich_graft_corpse_set.add(adj_lich_corpses[0])

        for r_id in ("actives.bgp_necro_raise", "actives.raise_undead"):
            r_sk = actor.skills.get(r_id)
            if r_sk is None or not corpse_tiles:
                continue
            ok, _, _ = self._can_afford(b, actor, r_sk)
            if not ok:
                continue
            raise_rng = max(9, r_sk.max_r)
            use_hot_raise = self.p.get("raise_hotspot_prio", 0.0) >= 0.5
            eg_harv_necro = self.p.get("g61_endgame_harvest", 0.0) >= 0.5
            enemy_necros = enemy_necros_all
            hot_r_tile, _ = self._compute_frontline_threat_hotspot(b, actor.tile, active_enemies) if use_hot_raise else (-1, 0.0)
            for ct in corpse_tiles:
                if ct in lich_graft_corpse_set:
                    continue
                if b.occ_actor[ct] >= 0 or b.static_blocked[ct] == 1 or b.tile_dist(actor.tile, ct) > raise_rng:
                    continue
                ed = min(b.tile_dist(ct, e.tile) for e in active_enemies)
                shutdown_b = 2.4 if any(
                    (
                        e.is_armed_ranged
                        or "actives.raise_undead" in e.skills
                        or "actives.root" in e.skills
                        or "actives.insect_swarm" in e.skills
                        or "actives.horror" in e.skills
                    )
                    and b.tile_dist(ct, e.tile) <= 1
                    for e in active_enemies
                ) else 0.0
                if necro_hills and enemy_necros:
                    necro_deny_b = 2.2 + (1.5 if (b.corpse_max_hp[ct] >= 130 or b.corpse_armor[ct] >= 140) else 0.0)
                else:
                    necro_deny_b = 1.65 if (eg_harv_necro and enemy_necros) else 0.0
                screen_b = 2.0 if any(b.tile_dist(ct, e.tile) <= 1 and b.tile_dist(actor.tile, e.tile) <= 3 for e in active_enemies) else 0.0
                is_pale_shot_c = int(b.corpse_actor[ct]) == -2
                if champ_disc and ce_sk is None and shutdown_b == 0.0 and not enemy_necros and screen_b == 0.0:
                    # Preserve full frontline meatshield rebuild (`alive_undead < 5`), while scaling distant non-urgent 25%-HP raises (`alive_undead >= 5` & `ed >= 3`)
                    # below Lich Reforge (12.95..13.30) & Frontline 2H Permanent Undead Infusion (11.88)!
                    urg = 2.2 if alive_undead < 4 else (1.2 if alive_undead < 6 and b.round >= 2 else 0.0)
                    if alive_undead < 5:
                        urg += 0.8
                    c_val = 1.85 if is_pale_shot_c else min(1.35, 0.35 + (b.corpse_max_hp[ct] * 0.25) / 55.0 + (b.corpse_armor[ct] * 0.25) / 190.0)
                elif cval_split and ce_sk is not None:
                    urg = 2.2 if alive_undead < 4 else (1.2 if alive_undead < 6 and b.round >= 2 else 0.0)
                    c_val = 2.35 if is_pale_shot_c else min(1.30, 0.45 + (b.corpse_max_hp[ct] * 0.25) / 50.0 + (b.corpse_armor[ct] * 0.25) / 200.0)
                else:
                    urg = 2.2 if alive_undead < 4 else (1.2 if alive_undead < 6 and b.round >= 2 else 0.0)
                    if alive_undead < 5 and ce_sk is None:
                        urg += 1.0
                    c_val = min(1.8, b.corpse_max_hp[ct] / 140.0 + b.corpse_armor[ct] / 600.0)
                if use_hot_raise:
                    # Zero-sum calibrated hotspot ranking: differentiates which corpse to raise FIRST toward the highest-threat frontline hotspot
                    # WITHOUT inflating Raise Dead above Flesh Reforge (12.4), Infusion (13.0), or 4-man Corpse Explosion!
                    hot_b = 0.0
                    if any(
                        b.tile_dist(ct, e.tile) <= 1 and ("racial.champion" in e.effects or self._unit_offense_threat(e) >= 1.25)
                        for e in active_enemies
                    ):
                        hot_b += 0.45
                    if any(
                        u.alive and u.side == 0 and u.faction == 1 and "isChief" not in u.flags and not u.is_armed_ranged
                        and b.tile_dist(ct, u.tile) <= 2 and (b.zoc_count_at(u.tile, 0) >= 2 or u.hp_pct <= 0.60)
                        for u in b.actors
                    ):
                        hot_b += 0.40
                    if hot_r_tile >= 0:
                        hd_c = b.tile_dist(ct, hot_r_tile)
                        hot_b += 0.30 if hd_c <= 2 else (0.10 if hd_c <= 4 else -0.35)
                    base_d = 7.25 if ed <= 1 else (6.75 if ed == 2 else (5.75 if ed <= 5 else 3.2))
                    sc = base_d + c_val * 1.6 + shutdown_b + necro_deny_b + screen_b + urg + max(-0.45, min(0.75, hot_b))
                else:
                    sc = (7.0 if ed <= 2 else (5.9 if ed <= 5 else 3.2)) + c_val * 1.6 + shutdown_b + necro_deny_b + screen_b + urg
                if cval_split and ce_sk is not None and not is_pale_shot_c and b.corpse_armor[ct] >= 135 and alive_undead >= 4 and not enemy_necros and shutdown_b == 0.0 and screen_b == 0.0:
                    near_blast_e = sum(1 for e in active_enemies if b.tile_dist(ct, e.tile) <= 1)
                    near_living_e = sum(1 for e in active_enemies if "undead" not in e.flags and b.tile_dist(ct, e.tile) <= 1)
                    if near_blast_e >= 3 and near_living_e >= 2 and b.tile_dist(actor.tile, ct) <= 6:
                        # Save heavy-plate corpse inside >=3 living-enemy cluster for Curse + Corpse Explosion!
                        sc -= 2.2
                if champ_disc and ce_sk is None and shutdown_b == 0.0 and not enemy_necros and screen_b == 0.0 and alive_undead >= 5 and ed >= 3:
                    sc = min(11.4, sc - 1.2)
                early_melt_eg = self.p.get("eg_mentor_early_melt", 0.0) >= 0.5
                reg_eg_r = self._assess_morale_regime(b)[0] if early_melt_eg else "EVEN"
                is_endgame_throttle = (
                    (
                        (early_melt_eg and (reg_eg_r == "CRUSHING" or len(active_enemies) <= 4 or (len(active_enemies) <= 5 and b.round >= 8) or (len(active_enemies) <= 6 and b.round >= 12)))
                        or len(active_enemies) <= 3
                        or (len(active_enemies) <= 5 and b.round >= 11)
                        or (b.round >= 17 and len(active_enemies) <= 6)
                    )
                    if endgame_melt_on
                    else (len(active_enemies) <= 2 or (len(active_enemies) <= 3 and b.round >= 14))
                )
                if is_endgame_throttle and not enemy_necros and alive_undead >= 4 and screen_b == 0.0:
                    sniper_safe_r = self.p.get("mentor_sniper_safe", 0.0) >= 0.5
                    melt_v2 = self.p.get("endgame_melt_v2", 0.0) >= 0.5
                    in_wk_rng = any(b.tile_dist(actor.tile, e.tile) <= 5 for e in active_enemies)
                    no_aimers = not any(
                        e.is_armed_ranged and "actives.rf_take_aim" in e.skills and b.zoc_count_at(e.tile, e.side) == 0
                        for e in active_enemies
                    )
                    allow_pause = (
                        not sniper_safe_r
                        or len(active_enemies) <= (4 if early_melt_eg else 3)
                        or (in_wk_rng and b.round >= (8 if early_melt_eg else 12))
                        or ((melt_v2 or early_melt_eg) and no_aimers and b.round >= (8 if early_melt_eg else 12))
                    )
                    if endgame_melt_on and alive_undead >= 6 and shutdown_b == 0.0 and allow_pause:
                        continue
                    sc *= 0.45 if endgame_melt_on else 0.65
                if ce_sk is None and screen_b == 0.0 and b.lich_uid >= 0 and b.actors[b.lich_uid].alive:
                    lich = b.actors[b.lich_uid]
                    if lich.hp_pct <= 0.55 and (lich.possessed_turns == 0 or lich.infusion_turns == 0):
                        sc = min(sc, 12.6)
                    elif reserve_graft and ("effects.bgp_graft_bone" not in lich.effects or not lich.graft_tendon) and b.tile_dist(lich.tile, ct) <= 1:
                        sc = min(sc, 11.2)
                if sc > best_score:
                    best_score = sc
                    best_act = ("raise", r_sk, ct, None)

        # Action H: Weaken (`actives.pale_weaken`, Locked Doctrine 4: preserve crippled blockers unless same-turn Raise!)
        wk = actor.skills.get("actives.pale_weaken")
        if wk is not None and actor.weaken_cast_round != b.round:
            ok, _, _ = self._can_afford(b, actor, wk)
            if ok:
                r_sk = actor.skills.get("actives.bgp_necro_raise")
                is_scourge_wk = bool(wk.scourge or b.oath == 2)
                for e in enemies:
                    d = b.tile_dist(actor.tile, e.tile)
                    if d < wk.min_r or d > max(5, wk.max_r):
                        continue
                    val = 2.2 + (0.0 if e.weaken_turns > 0 else 0.8)
                    if e.morale == MORALE_FLEEING:
                        val *= 0.6
                    if is_scourge_wk:
                        adj_e_cnt = sum(1 for fe in active_enemies if fe.uid != e.uid and b.tile_dist(e.tile, fe.tile) <= 1)
                        val += 0.85 * adj_e_cnt
                    lethal = 9.5 if e.hp <= 12 else (6.5 if e.hp <= 16 else (3.0 if e.hp <= 20 else 0.0))
                    if lethal > 0.0:
                        raw_same_raise = (
                            r_sk is not None
                            and "ghost" not in e.flags
                            and not b.has_usable_corpse(e.tile, allow_guard=True)
                            and d <= 6
                            and (actor.ap - wk.ap) >= r_sk.ap
                            and (actor.fat_max - actor.fat - wk.fat) >= r_sk.fat
                        )
                        high_val_same_raise = raw_same_raise and (
                            is_scourge_wk
                            or not champ_disc
                            or bool(enemy_necros_all)
                            or e.is_armed_ranged
                            or d <= 2
                            or alive_undead < 3
                        )
                        if high_val_same_raise:
                            lethal += 5.0 if e.hp <= 12 else 3.0
                        else:
                            if raw_same_raise and champ_disc:
                                lethal += 1.0
                            # Locked Doctrine 4: Preserve crippled non-elite frontline blockers when fresh enemies push behind!
                            crippled = e.injury_count >= 2 or (e.injury_count >= 1 and (e.morale in (MORALE_WAVERING, MORALE_BREAKING) or e.is_stunned or e.is_rooted))
                            must_kill = (
                                e.is_armed_ranged
                                or d <= 2
                                or "racial.champion" in e.effects
                                or e.cls in ("ghost", "rf_banshee")
                                or "actives.raise_undead" in e.skills
                                or "actives.horror" in e.skills
                                or "actives.miasma" in e.skills
                            )
                            if crippled and not must_kill and len(active_enemies) >= 5:
                                adj_p_front = any(
                                    a.alive and a.side == 0 and a.faction == 1 and not a.is_armed_ranged and "isChief" not in a.flags and b.tile_dist(a.tile, e.tile) <= 1
                                    for a in b.actors
                                )
                                pushing_behind = any(
                                    fe.uid != e.uid and b.tile_dist(fe.tile, e.tile) <= 2 and fe.hp_pct >= 0.65 and not fe.is_armed_ranged and b.zoc_count_at(fe.tile, fe.side) == 0
                                    for fe in active_enemies
                                )
                                if adj_p_front and pushing_behind:
                                    lethal = 0.0
                                    val *= 0.25
                    elif e.prey_turns == 0 and e.morale != MORALE_FLEEING:
                        if e.hp_max >= 130 or e.body_armor >= 180 or self._unit_offense_threat(e) >= 1.25:
                            val += 2.2
                    is_ghost_snipe = False
                    is_prio_snipe = False
                    use_necro_g = self.p.get("g63_s4_necro_geist", 0.0) >= 0.5
                    use_nom_wk = self.p.get("g63_s4_nomad_tactics", 0.0) >= 0.5
                    if necro_hills:
                        if e.cls in ("ghost", "rf_banshee") or "actives.ghastly_touch" in e.skills:
                            val += 5.2 if use_necro_g else 4.5
                            is_ghost_snipe = use_necro_g
                            is_prio_snipe = True
                        elif "actives.raise_undead" in e.skills or "actives.horror" in e.skills or "actives.miasma" in e.skills:
                            val += 3.0
                            is_prio_snipe = True
                        elif e.cls in ("desert_devil", "swordmaster") or (use_nom_wk and e.cls == "executioner"):
                            val += 3.8 if use_nom_wk else 3.2
                            is_prio_snipe = True
                    tot_w = val + lethal
                    if (
                        self.p.get("mentor_fat_reserve", 0.0) >= 0.5
                        and lethal <= 0.0
                        and not is_scourge_wk
                    ):
                        rem_fat_after_wk = actor.fat_max - actor.fat - wk.fat
                        if rem_fat_after_wk < 14 and len(corpse_tiles) > 0 and alive_undead < 6:
                            continue
                    ghost_burst_ok = (
                        is_scourge_wk
                        and is_ghost_snipe
                        and lethal >= 9.0
                        and alive_undead >= 3
                        and sum(1 for fe in active_enemies if fe.is_armed_ranged) <= 1
                    )
                    if not is_scourge_wk:
                        early_melt_wk = self.p.get("eg_mentor_early_melt", 0.0) >= 0.5
                        is_eg_melt = (
                            (
                                (
                                    (early_melt_wk and (len(active_enemies) <= 4 or (len(active_enemies) <= 5 and b.round >= 8) or (len(active_enemies) <= 6 and b.round >= 12)))
                                    or len(active_enemies) <= 3
                                    or (len(active_enemies) <= 5 and b.round >= 11)
                                    or (b.round >= 17 and len(active_enemies) <= 6)
                                )
                                and alive_undead >= 4
                            )
                            if endgame_melt_on
                            else ((len(active_enemies) <= 2 or (len(active_enemies) <= 3 and b.round >= 14)) and alive_undead >= 4)
                        )
                        if ghost_burst_ok:
                            tot_w += 2.2
                        elif is_eg_melt:
                            tot_w += 4.2 if endgame_melt_on else 3.5
                        allow_high = lethal >= 9.0 and (d <= 2 or (necro_hills and (is_prio_snipe or "racial.champion" in e.effects)))
                        cap_w = 15.85 if ghost_burst_ok else (13.35 if allow_high else (13.05 if is_eg_melt else (12.1 if lethal >= 9.0 else 10.6)))
                        tot_w = min(cap_w, tot_w)
                    else:
                        if ghost_burst_ok:
                            tot_w += 2.2
                        tot_w = min(15.85 if ghost_burst_ok else 13.4, tot_w)
                    if tot_w > best_score:
                        best_score = tot_w
                        best_act = ("weaken", wk, e.tile, e)

        # Execute winning Necro/Scourge/Champion action!
        if best_act is not None and best_score > 1.5:
            kind, sk_use, tgt_tile, tgt_ent = best_act
            if b.trace_actions and b.round <= 4 and kind != "weaken":
                b.record_trace(actor, "skill", sk_use.id, tgt_tile)
            self._consume_skill_cost_and_ammo(b, actor, sk_use)
            w_caster = max(0, actor.will if actor.will > 0 else actor.brav - 20)
            dur_b = 1 if "perk.bgp_necro_grandmaster" in actor.perks else 0
            if kind == "summon":
                if tgt_ent == "zombie":
                    b.zombie_free_left = max(0, b.zombie_free_left - 1)
                else:
                    b.skel_free_left = max(0, b.skel_free_left - 1)
                b.summon_charges_left = b.zombie_free_left + b.skel_free_left
                b.stats["p_sum"] += 1
                b.spawn_unit_from_template(tgt_ent, tgt_tile)
            elif kind == "curse":
                b.cast_curse_of_ages(actor, sk_use, tgt_tile)
            elif kind == "ce":
                b.cast_corpse_explosion(actor, sk_use, tgt_tile)
            elif kind == "possess":
                was_off = tgt_ent.possessed_turns == 0
                tgt_ent.possessed_turns = 2 + dur_b
                tgt_ent.possess_will = w_caster
                if was_off and not tgt_ent.is_turn_done:
                    tgt_ent.ap += 3 + (2 if tgt_ent.graft_tendon else 0)
                b.trigger_grandmaster_pulse(actor)
                b.refresh_auras()
            elif kind == "infuse":
                was_off = tgt_ent.infusion_turns == 0
                tgt_ent.hp = min(tgt_ent.hp_max, tgt_ent.hp + 10 + (w_caster // 4))
                tgt_ent.infusion_turns = 2 + dur_b
                if was_off and not tgt_ent.is_turn_done:
                    tgt_ent.ap += 4
                b.trigger_grandmaster_pulse(actor)
                b.refresh_auras()
            elif kind == "reforge":
                b.cast_flesh_reforge(actor, sk_use, tgt_ent, tgt_tile)
            elif kind == "raise":
                c_uid = int(b.corpse_actor[tgt_tile])
                src_dead = b.actors[c_uid] if c_uid >= 0 else None
                b.consume_corpse_at(tgt_tile)
                b.stats["p_raise"] += 1
                b.spawn_unit_from_template("zombie", tgt_tile, is_raised_corpse=True, source_dead=src_dead, is_pale_shot=(c_uid == -2))
            elif kind == "weaken":
                b.execute_attack_hit(actor, tgt_ent, sk_use, allow_diversion=False)
            return True

        # Chief Mentor Safe Positioning:
        # With `mentor_sniper_safe`:
        # - At full/high HP (>= 80%), keep Mentor at sweet-spot `dist 4-5` so Soul Jade Aura, Flesh Reforge (5), & Corpse Explosion (6) stay at 100% uptime!
        # - Once hurt (< 80% HP, after Lich Ward absorbed first poke) under `rf_take_aim` Crossbow threat (or >= 3 Crossbows within 6 tiles), step out to `dist 8`!
        # - In endgame cleanup, only advance closer (`ed >= 4`) when `<= 3` active enemies remain and no unengaged Crossbow aimer threatens!
        sniper_safe = self.p.get("mentor_sniper_safe", 0.0) >= 0.5
        if is_chief and not actor.is_rooted and actor.ap >= 2:
            min_ed = min(b.tile_dist(actor.tile, e.tile) for e in active_enemies)
            if sniper_safe:
                enemy_xbow_aimers = [
                    e for e in active_enemies
                    if e.is_armed_ranged and "actives.rf_take_aim" in e.skills and b.zoc_count_at(e.tile, e.side) == 0
                ]
                min_xbow_d = min(
                    (b.tile_dist(actor.tile, e.tile) - max(0, int(b.levels[e.tile]) - int(b.levels[actor.tile])) for e in enemy_xbow_aimers),
                    default=99,
                )
                sniper_threat = (
                    (actor.hp_pct < 0.55 and len(enemy_xbow_aimers) >= 1 and min_xbow_d <= 6)
                    or (actor.hp_pct < 0.72 and len(enemy_xbow_aimers) >= 2 and min_xbow_d <= 6)
                    or (len(enemy_xbow_aimers) >= 3 and min_xbow_d <= 6 and int(b.levels[actor.tile]) == 0)
                )
                need_retreat = (min_ed <= 2) or (min_ed <= 3 and actor.hp_pct < 0.72) or sniper_threat
                # At >= 80% HP, still maintain sweet-spot `dist 4-5` when `min_ed >= 6` (unless `sniper_threat` active!)
                melt_v2 = self.p.get("endgame_melt_v2", 0.0) >= 0.5
                early_adv = self.p.get("eg_mentor_early_melt", 0.0) >= 0.5
                need_advance = (not need_retreat) and min_ed >= 6 and (
                    (actor.hp_pct >= 0.80 and (len(active_enemies) >= 4 or len(enemy_xbow_aimers) == 0))
                    or (len(active_enemies) <= (5 if ((melt_v2 and b.round >= 12) or (early_adv and b.round >= 8)) else (4 if early_adv else 3)) and len(enemy_xbow_aimers) == 0 and actor.hp_pct >= 0.62)
                )
                if need_retreat or need_advance:
                    max_mv_ap = min(actor.ap, 4 if (min_ed <= 2 or actor.hp_pct < 0.60 or need_advance) else 2)
                    avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
                    best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                        actor.tile, actor.side, max_mv_ap, avail_fat,
                        actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                        b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                    )
                    best_t = -1
                    best_sc = -999.0
                    for t in range(b.n_tiles):
                        if int(best_ap[t]) > max_mv_ap or t == actor.tile or b.zoc_count_at(t, 0) > 0:
                            continue
                        ed = min(b.tile_dist(t, e.tile) for e in active_enemies)
                        if need_retreat:
                            if ed < min_ed or ed <= 2:
                                continue
                            new_xd = min(
                                (b.tile_dist(t, e.tile) - max(0, int(b.levels[e.tile]) - int(b.levels[t])) for e in enemy_xbow_aimers),
                                default=99,
                            )
                            if sniper_threat and new_xd <= min_xbow_d and ed <= min_ed:
                                continue
                            near_allies = sum(1 for u in b.actors if u.alive and u.side == 0 and u.uid != actor.uid and b.tile_dist(t, u.tile) <= 2)
                            sc = (ed - min_ed) * 14.0 + (max(0, new_xd - min_xbow_d) * 10.0 if sniper_threat else 0.0) + (12.0 if new_xd >= 8 else 0.0) + min(3, near_allies) * 4.5 - int(best_ap[t])
                        else:
                            if 3 <= ed <= 5:
                                screen_allies = sum(1 for u in b.actors if u.alive and u.side == 0 and u.uid != actor.uid and b.tile_dist(u.tile, active_enemies[0].tile) < ed)
                                sc = -abs(ed - 4) * 8.0 + min(4, screen_allies) * 4.0 + b.levels[t] * 4.0 - int(best_ap[t])
                            else:
                                continue
                        if sc > best_sc:
                            best_sc = sc
                            best_t = t
                    if best_t >= 0:
                        b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                        return True
            elif min_ed <= 2 or min_ed >= 6:
                avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, actor.ap, avail_fat,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_t = -1
                best_sc = -999.0
                for t in range(b.n_tiles):
                    if int(best_ap[t]) > actor.ap or t == actor.tile or b.zoc_count_at(t, 0) > 0:
                        continue
                    ed = min(b.tile_dist(t, e.tile) for e in active_enemies)
                    if 3 <= ed <= 5:
                        screen_allies = sum(1 for u in b.actors if u.alive and u.side == 0 and u.uid != actor.uid and b.tile_dist(u.tile, active_enemies[0].tile) < ed)
                        sc = -abs(ed - 4) * 8.0 + min(4, screen_allies) * 4.0 + b.levels[t] * 4.0 - int(best_ap[t])
                        if sc > best_sc:
                            best_sc = sc
                            best_t = t
                if best_t >= 0:
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True

        return False

    def _compute_frontline_threat_hotspot(self, b: HeadlessBattle, origin_tile: int, enemies: List[ActorState]) -> Tuple[int, float]:
        """Identify the frontline's highest-threat enemy tile with continuous frontline-distance decay."""
        front_bros = [
            u for u in b.actors
            if u.alive and u.side == 0 and u.faction == 1 and not u.is_armed_ranged and "isChief" not in u.flags
        ]
        vips = [
            u for u in b.actors
            if u.alive and u.side == 0 and u.faction == 1 and (u.is_armed_ranged or "isChief" in u.flags)
        ]
        best_tile = -1
        best_score = -1.0
        for e in enemies:
            off_thr = self._unit_offense_threat(e) + (0.75 if "racial.champion" in e.effects else 0.0)
            clump = sum(1 for fe in enemies if fe.uid != e.uid and b.tile_dist(e.tile, fe.tile) <= 2) * 0.40
            pressure = 0.0
            min_fb_d = 99
            for fb in front_bros:
                d = b.tile_dist(e.tile, fb.tile)
                if d < min_fb_d:
                    min_fb_d = d
                if d <= 2:
                    bz = b.zoc_count_at(fb.tile, 0)
                    pressure += 1.2 + max(0, bz - 1) * 1.25 + (1.0 - fb.hp_pct) * 2.0
            min_vip_d = min((b.tile_dist(e.tile, vp.tile) for vp in vips), default=99)
            if min_vip_d <= 5:
                pressure += (6 - min_vip_d) * 1.5
            d_orig = b.tile_dist(origin_tile, e.tile)
            eff_d = min(min_fb_d, max(1, d_orig - 2))
            # Continuous inverse-distance decay so distant map-edge enemies (d=11) never outweigh the active spearhead at d=2..5!
            prox_mult = 6.0 / (2.5 + eff_d * 1.05)
            sc = (off_thr * 1.5 + clump + pressure) * prox_mult
            if sc > best_score:
                best_score = sc
                best_tile = e.tile
        return best_tile, best_score

    def _score_best_summon_tile(
        self,
        b: HeadlessBattle,
        caster: ActorState,
        enemies: List[ActorState],
        max_range: int = 1,
        is_zombie: bool = False,
        is_lich_unleash: bool = False,
    ) -> Tuple[int, float]:
        """Exact 1:1 port of Gen 60 `pale_sovereign/autopilot.nut:screen(c, s, t)` on adjacent 6-hex geometry (`max_range = 1`)."""
        best_t = -1
        best_sc = -9999.0
        c_dist = min(b.tile_dist(caster.tile, e.tile) for e in enemies)
        use_hot = self.p.get("summon_hotspot_screen", 0.0) >= 0.5
        hot_tile, _ = self._compute_frontline_threat_hotspot(b, caster.tile, enemies) if use_hot else (-1, 0.0)
        orig_hot_d = b.tile_dist(caster.tile, hot_tile) if hot_tile >= 0 else c_dist

        # Compute exact `mentorSummonCrisis` (`autopilot.nut:23-74`) for crisisBonus
        melee_threat_t = -1
        melee_threat_d = 99
        shooter_t = -1
        shooter_d = 99
        for e in enemies:
            d_ce = b.tile_dist(caster.tile, e.tile)
            if not e.is_armed_ranged and d_ce < melee_threat_d:
                melee_threat_d = d_ce
                melee_threat_t = e.tile
            if e.is_armed_ranged and d_ce < shooter_d:
                shooter_d = d_ce
                shooter_t = e.tile
        in_zoc = b.zoc_count_at(caster.tile, 0) > 0
        has_blk_3 = False
        if melee_threat_d == 3 and melee_threat_t >= 0:
            for d_nb in range(6):
                nb_c = b.neighbors[caster.tile, d_nb]
                if nb_c >= 0 and b.occ_actor[nb_c] >= 0 and b.tile_dist(nb_c, melee_threat_t) < 3:
                    has_blk_3 = True
                    break
        melee_crisis = in_zoc or (melee_threat_d <= 2) or (melee_threat_d == 3 and not has_blk_3)
        ranged_need_cover = (
            shooter_t >= 0
            and shooter_d <= 8
            and not self._has_ranged_cover_against(b, caster.tile, caster, shooter_t)
        )

        # Iterate strictly in BB hex direction order d=0..5 when `max_range == 1` so tie-breaking matches Squirrel `for (dir = 0..5)`!
        cand_tiles: List[int] = []
        if max_range <= 1:
            for d_dir in range(6):
                nb = b.neighbors[caster.tile, d_dir]
                if nb >= 0:
                    cand_tiles.append(int(nb))
        else:
            for t in range(b.n_tiles):
                if 1 <= b.tile_dist(caster.tile, t) <= max_range:
                    cand_tiles.append(t)

        for t in cand_tiles:
            if b.occ_actor[t] >= 0 or b.static_blocked[t] == 1 or b.hazard_turns[t] > 0:
                continue
            if abs(b.levels[t] - b.levels[caster.tile]) > 1:
                continue
            ed = min(b.tile_dist(t, e.tile) for e in enemies)
            zones = b.zoc_count_at(t, 0)
            if use_hot and "isChief" in caster.flags:
                fwd_gain = c_dist - ed
                hot_gain = 0
                open_fwd = False
                if hot_tile >= 0:
                    t_hot_d = b.tile_dist(t, hot_tile)
                    hot_gain = orig_hot_d - t_hot_d
                    open_fwd = (t_hot_d <= 1) or any(
                        b.neighbors[t, d2] >= 0
                        and b.occ_actor[b.neighbors[t, d2]] < 0
                        and b.static_blocked[b.neighbors[t, d2]] == 0
                        and abs(b.levels[b.neighbors[t, d2]] - b.levels[t]) <= 1
                        and b.tile_dist(b.neighbors[t, d2], hot_tile) < t_hot_d
                        for d2 in range(6)
                    )
                use_g63_sum = self.p.get("g63_s9_12_lanes", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5
                use_zom_adapt = use_g63_sum or (self.p.get("g63_s4_summon_adapt", 0.0) >= 0.5 and b.oath == 2)
                zom_adj_b = 1.25 if use_zom_adapt else 0.65
                lane_pen = 0.0
                if use_g63_sum and not is_lich_unleash and not melee_crisis and not ranged_need_cover and zones == 0:
                    for al_s in b.actors:
                        if not al_s.alive or al_s.side != 0 or al_s.uid == caster.uid or al_s.is_turn_done:
                            continue
                        if (
                            al_s.is_armed_ranged and al_s.main is not None and al_s.main.is_xbow and al_s.main.is_loaded
                            and "perk.rf_through_the_ranks" not in al_s.perks
                            and b.zoc_count_at(al_s.tile, 0) == 0
                            and b.tile_dist(al_s.tile, t) == 1
                            and hot_tile >= 0
                            and b.tile_dist(t, hot_tile) < b.tile_dist(al_s.tile, hot_tile)
                        ):
                            lane_pen += 0.85
                        elif (
                            not al_s.is_armed_ranged and not al_s.has_shield and al_s.ideal_range >= 2 and al_s.ap >= 5
                            and ed == 2 and zones == 0 and b.tile_dist(al_s.tile, t) <= 2
                        ):
                            lane_pen += 0.65
                hot_bonus = (
                    fwd_gain * 1.65
                    + hot_gain * 1.10
                    + (0.55 if open_fwd else -0.25)
                    + (zom_adj_b if (is_zombie and ed == 1 and zones <= 2) else 0.0)
                    - lane_pen
                )
                crisis_bonus = 0.0
                if melee_threat_t >= 0 and melee_threat_d <= 4 and b.tile_dist(t, melee_threat_t) < melee_threat_d:
                    crisis_bonus += 7.5 if melee_crisis else 4.2
                if ranged_need_cover and shooter_t >= 0 and b.tile_dist(t, shooter_t) < shooter_d:
                    crisis_bonus += 8.0
                base_val = max(
                    2.6,
                    4.85
                    + hot_bonus
                    + 0.13 * (int(b.levels[t]) - int(b.levels[caster.tile]))
                    - (0.32 if b.bad_terrain[t] else 0.0)
                    - 0.45 * max(0, zones - 1),
                )
                sc = base_val + crisis_bonus
            else:
                anchor, g_tiles = b.formation_group() if not b.company_contact else (-1, [])
                form_pen = 0.0
                if not b.company_contact and anchor >= 0 and g_tiles:
                    lead = max(
                        (min(b.tile_dist(gt, e.tile) for gt in g_tiles) - b.tile_dist(t, e.tile) for e in enemies),
                        default=0,
                    )
                    form_pen = min(2.5, 0.75 * max(0, lead) + 0.18 * b.tile_dist(t, anchor))
                sc = (
                    4.7
                    - form_pen
                    + (1.4 / max(1.0, float(ed)))
                    + 0.13 * (int(b.levels[t]) - int(b.levels[caster.tile]))
                    - (0.32 if b.bad_terrain[t] else 0.0)
                    - 0.45 * max(0, zones - 1)
                )
            if sc > best_sc:
                best_sc = sc
                best_t = t
        return best_t, best_sc

    def _pick_best_summon_tile(self, b: HeadlessBattle, caster: ActorState, enemies: List[ActorState], max_range: int, aggressive: bool) -> int:
        return self._score_best_summon_tile(b, caster, enemies, max_range=min(1, max_range), is_zombie=aggressive)[0]

    # ------------------------------------------------------------------
    # Round-1 Battle Regime, Outnumbered Tank-Sync & Predictive Turn-Order Wait
    # ------------------------------------------------------------------
    def _has_ranged_cover_against(self, b: HeadlessBattle, tile_idx: int, actor: ActorState, shooter_tile: int) -> bool:
        d_s = b.tile_dist(tile_idx, shooter_tile)
        for dir_i in range(6):
            nb = b.neighbors[tile_idx, dir_i]
            if nb >= 0 and b.occ_actor[nb] >= 0 and b.tile_dist(nb, shooter_tile) < d_s:
                occ = b.actors[b.occ_actor[nb]]
                if occ.alive:
                    return True
        return False

    def _has_same_turn_melee_strike(self, b: HeadlessBattle, actor: ActorState, enemies: List[ActorState]) -> bool:
        pri_sk = self._best_primary_attack_skill(actor)
        if pri_sk is None:
            return False
        atk_ap, atk_fat = b.effective_skill_cost(actor, pri_sk)
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        # Immediate attack from current tile?
        for e in enemies:
            d = b.tile_dist(actor.tile, e.tile)
            if pri_sk.min_r <= d <= pri_sk.max_r and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= pri_sk.max_lvl:
                if actor.ap >= atk_ap and avail_fat >= atk_fat:
                    return True
        if actor.is_rooted or b.zoc_count_at(actor.tile, actor.side) > 0:
            return False
        has_va = "perk.rf_vigorous_assault" in actor.perks
        min_atk_ap = max(1, atk_ap - (1 if has_va else 0))
        if actor.ap - min_atk_ap < 2 or avail_fat < atk_fat + 4:
            return False
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, actor.ap - min_atk_ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        for t in range(b.n_tiles):
            ap_c = int(best_ap[t])
            if ap_c > actor.ap or t == actor.tile:
                continue
            if actor.ideal_range >= 2 and b.zoc_count_at(t, actor.side) > 0:
                continue
            eff_ap, eff_fat = b.effective_skill_cost(actor, pri_sk, add_tiles=int(best_steps[t]), dest_tile=t)
            if actor.ap - ap_c < eff_ap or avail_fat - int(best_fat[t]) < eff_fat:
                continue
            for e in enemies:
                d = b.tile_dist(t, e.tile)
                if pri_sk.min_r <= d <= pri_sk.max_r and abs(int(b.levels[t]) - int(b.levels[e.tile])) <= pri_sk.max_lvl:
                    return True
        return False

    def _inspect_pre_slot_turn_queue(self, b: HeadlessBattle, actor: ActorState) -> Tuple[List[ActorState], List[ActorState], int]:
        """Inspect `b.turn_queue` (exact `TurnSequenceBar.m.CurrentEntities` ahead of our post-Wait FIFO slot)."""
        before_enemies: List[ActorState] = []
        before_allies: List[ActorState] = []
        total_before = 0
        seen = set()
        for uid in b.turn_queue:
            if uid == actor.uid or uid in seen:
                continue
            seen.add(uid)
            u = b.actors[uid]
            if not u.alive or u.is_turn_done:
                continue
            total_before += 1
            if u.morale == MORALE_FLEEING or u.is_stunned:
                continue
            if u.side == actor.side:
                before_allies.append(u)
            else:
                before_enemies.append(u)
        return before_enemies, before_allies, total_before

    def _can_enemy_shooter_threaten_tile(self, b: HeadlessBattle, foe: ActorState, target_tile: int, extra_steps: int = 0) -> bool:
        """Gen 63 (#4): Exact port of `canEnemyShooterThreatenTile` (`maxRange + sameTurnSteps + elevBonus + extraSteps`)."""
        if not foe.alive or not foe.is_armed_ranged or foe.main is None or not b.has_usable_ammo(foe):
            return False
        if foe.morale == MORALE_FLEEING or foe.is_stunned or b.zoc_count_at(foe.tile, foe.side) > 0:
            return False
        rng_sks = [sk for sk in foe.skills.values() if sk.is_atk and sk.is_ranged]
        max_r = max((sk.max_r for sk in rng_sks), default=max(2, foe.main.r_max))
        shot_ap = min((sk.ap for sk in rng_sks), default=4)
        if (foe.main.is_xbow or foe.main.is_firearm) and not foe.main.is_loaded:
            shot_ap += 4
        move_steps = 0 if foe.is_rooted else max(0, (foe.ap - shot_ap) // 2)
        elev_b = (
            max(0, int(b.levels[foe.tile]) - int(b.levels[target_tile]))
            if (max_r >= 4 and not (foe.main.is_xbow or foe.main.is_firearm))
            else 0
        )
        return b.tile_dist(foe.tile, target_tile) <= (max_r + move_steps + elev_b + extra_steps)

    def _count_threatening_shooters_before_slot(self, b: HeadlessBattle, actor: ActorState, before_enemies: List[ActorState]) -> int:
        use_g63 = self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5
        cnt = 0
        for se in before_enemies:
            if use_g63:
                if self._can_enemy_shooter_threaten_tile(b, se, actor.tile, extra_steps=0):
                    if not self._has_ranged_cover_against(b, actor.tile, actor, se.tile):
                        cnt += 1
                continue
            if not se.is_armed_ranged or se.main is None or not b.has_usable_ammo(se):
                continue
            if b.zoc_count_at(se.tile, se.side) > 0:
                continue
            eff_rm = se.main.r_max + max(0, int(b.levels[se.tile]) - int(b.levels[actor.tile]))
            step_buf = 0 if se.is_rooted else 2
            if b.tile_dist(actor.tile, se.tile) <= eff_rm + step_buf:
                if not self._has_ranged_cover_against(b, actor.tile, actor, se.tile):
                    cnt += 1
        return cnt

    def _unit_combat_power_v2(self, u: ActorState) -> float:
        """Offense-weighted live CombatPower accounting for 7-AP swing cap, active Shieldwall, and Morale state."""
        pri_ap = 6 if (u.main is not None and u.main.is_2h and not u.main.is_ranged) else 4
        is_exh = ("undead" not in u.flags) and u.fat_max >= 50 and u.fat >= 25 and ((u.fat_max - u.fat) <= 18 or u.fat >= u.fat_max * 0.85)
        can_dbl = pri_ap <= 4 and u.ap_max >= pri_ap * 2
        can_step_hit = u.ap_max >= pri_ap + 2
        swings = (1.0 if is_exh else 1.72) if can_dbl else (1.0 if pri_ap <= 4 else (0.68 if is_exh else (1.05 if can_step_hit else 0.85)))
        cond = 1.0
        if u.is_stunned:
            cond *= 0.45
        if u.is_rooted:
            cond *= 0.78
        if is_exh:
            cond *= 0.80
        if u.injury_count > 0:
            cond *= max(0.68, 1.0 - 0.09 * u.injury_count)
        if u.morale == MORALE_CONFIDENT:
            cond *= 1.12
        elif u.morale > MORALE_CONFIDENT:  # MORALE_IGNORE (Fearless Undead)
            cond *= 1.04
        elif u.morale == MORALE_WAVERING:
            cond *= 0.78
        elif u.morale == MORALE_BREAKING:
            cond *= 0.52
        if u.possessed_turns > 0 or u.infusion_turns > 0:
            cond *= 1.22
        off = self._unit_offense_threat(u) * 52.0 * (swings / 1.45) * cond
        if "effects.shieldwall" in u.effects and u.has_shield:
            off *= 0.62
        if "isChief" in u.flags:
            off += 46.0 * cond
        ehp = max(25.0, (u.hp / max(0.38, u.nimble_mult) + (u.body_armor * 0.68 + u.head_armor * 0.32) * (1.28 if "perk.battle_forged" in u.perks else 1.0)) * (1.0 + max(-0.12, min(0.85, u.mdef * 0.013))))
        return max(0.18, (ehp / 225.0) * 0.38 + (off / 76.0) * 0.62)

    def _assess_morale_regime(self, b: HeadlessBattle) -> Tuple[str, float, float, float]:
        """Compute Two-Sided Morale & Minion-Calibrated Regime (`PRESSURE`, `EVEN`, `FAVORABLE`, `CRUSHING`)."""
        e_all_raw = [e for e in b.actors if e.alive and e.side != 0]
        if not e_all_raw:
            return "CRUSHING", 0.0, 1.0, 0.0
        use_g63 = self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5
        fog_concealed = False
        e_all = e_all_raw
        if use_g63 and b.round <= 2:
            vis_e = [e for e in e_all_raw if b.is_visible_to_player(e)]
            unseen_n = len(e_all_raw) - len(vis_e)
            fog_concealed = len(e_all_raw) >= 6 and unseen_n >= 3 and len(vis_e) < len(e_all_raw) * 0.80
            if vis_e:
                e_all = vis_e
            else:
                return "EVEN", 1.0, 0.0, 0.0
        e_active = [e for e in e_all if e.morale != MORALE_FLEEING]
        if not e_active:
            return ("EVEN", 1.0, 0.0, 0.0) if fog_concealed else ("CRUSHING", 0.0, 1.0, 0.0)
        e_pow = sum(self._unit_combat_power_v2(e) for e in e_active)
        e_conf = sum(1 for e in e_active if e.morale == MORALE_CONFIDENT)
        e_wav = sum(1 for e in e_active if e.morale == MORALE_WAVERING)
        e_brk = sum(1 for e in e_active if e.morale == MORALE_BREAKING)
        e_flee = len(e_all) - len(e_active)
        e_collapse = (e_wav * 0.55 + e_brk * 1.0 + e_flee * 0.85) / max(1, len(e_all))

        p_bros = [a for a in b.actors if a.alive and a.side == 0 and a.faction == 1 and not a.is_summon]
        p_pow = 0.0
        eff_allies = 0.0
        for a in b.actors:
            if not a.alive or a.side != 0 or a.morale == MORALE_FLEEING:
                continue
            cp = self._unit_combat_power_v2(a)
            if a.faction == 1 or a.is_lich:
                p_pow += cp
                eff_allies += 1.0
            else:
                p_pow += cp * 0.60
                eff_allies += 0.45
        if b.round <= 2:
            p_pow += (b.zombie_free_left + b.skel_free_left) * 0.45 + (1.10 if (not b.lich_deployed and b.oath in (1, 2)) else 0.0)
        p_conf = sum(1 for a in p_bros if a.morale == MORALE_CONFIDENT)
        p_fearless = sum(1 for a in p_bros if a.morale > MORALE_CONFIDENT)
        p_wav = sum(1 for a in p_bros if a.morale == MORALE_WAVERING)
        p_brk = sum(1 for a in p_bros if a.morale == MORALE_BREAKING)
        p_flee = sum(1 for a in p_bros if a.morale == MORALE_FLEEING)
        ally_fragile = (p_wav * 0.60 + p_brk * 1.10 + p_flee * 1.20) / max(1, len(p_bros))
        ally_conf = (p_conf * 1.0 + p_fearless * 0.35) / max(1, len(p_bros))

        raw_p = e_pow / max(0.5, p_pow)
        morale_tilt = max(0.58, min(1.45, 1.0 + ally_fragile * 0.35 - e_collapse * 0.38 - ally_conf * 0.08 + (e_conf / max(1, len(e_active))) * 0.10))
        eff_p = raw_p * morale_tilt

        n_act = len(e_active)
        is_pres = (
            eff_p >= 1.28
            or (n_act >= 7 and n_act >= eff_allies * 1.45 and eff_p >= 1.08)
            or (ally_fragile >= 0.42 and (p_brk + p_flee) >= 2 and e_collapse < 0.35)
        )
        is_crush = (
            not is_pres
            and not fog_concealed
            and not ((p_brk + p_flee) >= 2 and n_act >= 3)
            and (
                eff_p <= 0.56
                or (e_collapse >= 0.55 and eff_p <= 0.78 and ally_fragile < 0.25)
                or (n_act <= 4 and eff_p <= 0.70 and eff_allies >= n_act * 1.6)
                or (n_act <= 3 and eff_allies >= n_act * 1.85)
            )
        )
        is_fav = (
            not is_pres
            and not is_crush
            and not fog_concealed
            and not (ally_fragile >= 0.38 and e_collapse < 0.30)
            and (
                eff_p <= 0.86
                or (e_collapse >= 0.40 and eff_p <= 0.98)
                or (n_act <= 5 and eff_allies >= n_act + 2.2 and eff_p <= 0.96)
            )
        )
        reg = "PRESSURE" if is_pres else ("CRUSHING" if is_crush else ("FAVORABLE" if is_fav else "EVEN"))
        return reg, eff_p, e_collapse, ally_fragile

    def _assess_frontline_state(self, b: HeadlessBattle) -> dict:
        """1:1 Squirrel `assessBattle` state (`HoldLine`, `NoEnemyRanged`, distance-gated `#1/#2`, Fog `#5`, dynamic `#6B`)."""
        if not hasattr(b, "_fl_round"):
            b._fl_round = -1
            b._fl_last_min_dist = 99
            b._fl_stall_rounds = 0
            b._fl_stall_broken = False
            b._fl_melee_joined = False
            b._fl_cache_key = None
            b._fl_cache_val = None
        c_key = (b.round, len(b.turn_queue), sum(a.tile for a in b.actors if a.alive))
        if b._fl_cache_key == c_key and b._fl_cache_val is not None:
            return b._fl_cache_val

        e_raw = [e for e in b.actors if e.alive and e.side != 0]
        vis_e = [e for e in e_raw if (b.round > 2 or b.is_visible_to_player(e))]
        active_e = [e for e in vis_e if e.morale != MORALE_FLEEING]
        bros = [a for a in b.actors if a.alive and a.side == 0 and a.faction == 1 and not a.is_summon]
        all_allies = [a for a in b.actors if a.alive and a.side == 0]

        ally_in_hazard = any(b.hazard_turns[a.tile] > 0 and (a.faction == 1 or a.is_lich) for a in all_allies)
        miasma_priests = 0
        chargers = 0
        for e in active_e:
            min_bro_d = min((b.tile_dist(e.tile, br.tile) for br in bros), default=99)
            min_ally_d = min_bro_d if min_bro_d <= 7 else min((b.tile_dist(e.tile, al.tile) for al in all_allies), default=99)
            if ("actives.horror" in e.skills or "actives.miasma" in e.skills) and (min_ally_d <= 7 or ally_in_hazard):
                miasma_priests += 1
            if "actives.charge" in e.skills and not e.is_stunned and b.zoc_count_at(e.tile, e.side) == 0 and min_bro_d <= 7:
                chargers += 1

        p_proj = sum(
            2.0 for a in all_allies
            if (a.is_armed_ranged and b.has_usable_ammo(a))
            or any(bi.is_ranged and b.has_usable_ammo(a, bi) for bi in a.bag)
        )
        e_proj = sum(
            2.0 for e in active_e
            if (e.is_armed_ranged and b.has_usable_ammo(e))
            or any(bi.is_ranged and b.has_usable_ammo(e, bi) for bi in e.bag)
        )
        p_rng = p_proj + sum(1.0 for a in all_allies if not a.is_armed_ranged and ("actives.pale_weaken" in a.skills or "actives.pale_arrow_rain" in a.skills))
        e_rng = e_proj + sum(
            2.5 for e in active_e
            if any(sid in e.skills for sid in ("actives.raise_undead", "actives.horror", "actives.miasma", "actives.insect_swarm", "actives.root", "actives.hex", "actives.sleep"))
        )

        engaged_bros = 0
        max_bro_zoc = 0
        front_min_dist = 99
        enemy_polearm_in_range = False
        for br in bros:
            bz = b.zoc_count_at(br.tile, 0)
            if bz > 0:
                engaged_bros += 1
                if bz > max_bro_zoc:
                    max_bro_zoc = bz
            for e in active_e:
                d = b.tile_dist(br.tile, e.tile)
                if d < front_min_dist:
                    front_min_dist = d
                if d <= 2 and e.ideal_range >= 2 and not e.is_armed_ranged and not e.is_stunned and abs(int(b.levels[br.tile]) - int(b.levels[e.tile])) <= 1:
                    enemy_polearm_in_range = True

        heavy_fog_unknown = b.round <= 3 and len(e_raw) >= 8 and len(vis_e) * 100 < len(e_raw) * 55
        ranged_adv = (not heavy_fog_unknown) and (e_rng <= 0.01 or e_rng < p_rng)
        ranged_adv_pre = ranged_adv and miasma_priests == 0 and chargers < 3
        all_fleeing = len(e_raw) > 0 and all(e.morale == MORALE_FLEEING for e in e_raw)
        if (
            engaged_bros >= 2
            or enemy_polearm_in_range
            or (engaged_bros >= 1 and (b.round >= 3 or max_bro_zoc >= 2 or not ranged_adv_pre))
            or all_fleeing
        ):
            b._fl_melee_joined = True
        elif (
            b._fl_melee_joined
            and b.round <= 5
            and engaged_bros == 0
            and not enemy_polearm_in_range
            and front_min_dist >= 4
            and len(active_e) >= 4
            and not b._fl_stall_broken
            and not all_fleeing
        ):
            any_ud_eng = any(u.faction == 2 and "undead" in u.flags and b.zoc_count_at(u.tile, 0) > 0 for u in all_allies)
            if not any_ud_eng:
                b._fl_melee_joined = False
                b.company_contact = False

        if b.round > b._fl_round:
            if b._fl_round >= 1 and len(active_e) > 0 and engaged_bros == 0:
                if front_min_dist >= b._fl_last_min_dist:
                    b._fl_stall_rounds += 1
                elif front_min_dist <= 2 and b.round >= 3:
                    b._fl_stall_rounds += 1
                else:
                    b._fl_stall_rounds = 0
                if b._fl_stall_rounds >= 2 or (b.round >= 3 and front_min_dist <= 2):
                    b._fl_stall_broken = True
            elif engaged_bros > 0:
                b._fl_stall_rounds = 0
            b._fl_last_min_dist = front_min_dist
            b._fl_round = b.round

        reg, _, _, _ = self._assess_morale_regime(b)
        is_crushing = reg == "CRUSHING"
        has_live_hostiles = len(active_e) > 0
        no_enemy_ranged = (
            not heavy_fog_unknown
            and e_proj <= 0.01
            and miasma_priests == 0
            and chargers < 3
            and not b._fl_stall_broken
            and not all_fleeing
            and not is_crushing
            and has_live_hostiles
        )
        hold_line = (
            (no_enemy_ranged or (b.round == 1 and ranged_adv))
            and not (b.round >= 3 and front_min_dist <= 2)
            and chargers < 3
            and miasma_priests == 0
            and not b._fl_stall_broken
            and not b._fl_melee_joined
            and not is_crushing
            and has_live_hostiles
        )
        backline_breach = any(
            (br.is_armed_ranged or "isChief" in br.flags)
            and any(not e.is_armed_ranged and not e.is_stunned and b.tile_dist(br.tile, e.tile) <= 2 for e in active_e)
            for br in bros
        )
        res_fl = {
            "vis_e": vis_e,
            "active_e": active_e,
            "bros": bros,
            "engaged_bros": engaged_bros,
            "front_min_dist": front_min_dist,
            "miasma_priests": miasma_priests,
            "chargers": chargers,
            "p_proj": p_proj,
            "e_proj": e_proj,
            "p_rng": p_rng,
            "e_rng": e_rng,
            "ranged_adv": ranged_adv,
            "no_enemy_ranged": no_enemy_ranged,
            "hold_line": hold_line,
            "backline_breach": backline_breach,
            "heavy_fog_unknown": heavy_fog_unknown,
            "reg": reg,
        }
        b._fl_cache_key = c_key
        b._fl_cache_val = res_fl
        return res_fl

    def _is_giving_melee_first_strike(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        dest_tile: int,
        fl_st: dict,
        ap_after: int,
        req_atk_ap: int,
    ) -> bool:
        """Exact port of `isGivingMeleeFirstStrike` (`autopilot.nut:2501`): opening R1-R3 pre-clash first-strike guard!"""
        if not fl_st["no_enemy_ranged"] or dest_tile == actor.tile or actor.is_armed_ranged or "isChief" in actor.flags:
            return False
        if b.round > 3 or fl_st["engaged_bros"] > 0 or getattr(b, "_fl_melee_joined", False):
            return False
        if b.zoc_count_at(actor.tile, 0) > 0 or ap_after >= req_atk_ap:
            return False
        bros = fl_st["bros"]
        danger_adj = False
        step_uneng2 = False
        for foe in fl_st["active_e"]:
            nd = b.tile_dist(dest_tile, foe.tile)
            if nd <= 1 and abs(int(b.levels[dest_tile]) - int(b.levels[foe.tile])) <= 1:
                if any(sid in foe.skills for sid in ("actives.raise_undead", "actives.horror", "actives.miasma", "actives.hex", "actives.root", "actives.sleep")):
                    return False
                pinned = b.zoc_count_at(foe.tile, foe.side) > 0
                if any(
                    (br.is_armed_ranged or "isChief" in br.flags)
                    and (b.tile_dist(foe.tile, br.tile) <= 1 or (b.tile_dist(foe.tile, br.tile) == 2 and (not pinned or "isChief" in br.flags)))
                    for br in bros
                ):
                    return False
                if not foe.is_armed_ranged and not foe.is_stunned:
                    danger_adj = True
            elif (
                nd == 2
                and not foe.is_armed_ranged
                and not foe.is_stunned
                and b.zoc_count_at(foe.tile, foe.side) == 0
                and nd < b.tile_dist(actor.tile, foe.tile)
            ):
                step_uneng2 = True
        return danger_adj or step_uneng2

    def _is_bad_opening_protrusion_or_descent(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        dest_tile: int,
        target_foe: Optional[ActorState],
        fl_st: dict,
    ) -> bool:
        """Exact port of `isBadOpeningProtrusionOrDescent` (`autopilot.nut:4294`) + Gen 63 (#6A) anti-scout lunge guard."""
        if b.round > 2 or not fl_st["hold_line"] or fl_st["backline_breach"]:
            return False
        if actor.is_armed_ranged or "isChief" in actor.flags or dest_tile == actor.tile or b.zoc_count_at(actor.tile, 0) > 0:
            return False
        active_e = fl_st["active_e"]
        if len(active_e) <= 2:
            return False
        foe_engaged = False
        if target_foe is not None:
            if target_foe.morale == MORALE_FLEEING or target_foe.hp <= 25:
                return False
            if any(sid in target_foe.skills for sid in ("actives.raise_undead", "actives.horror", "actives.miasma", "actives.hex", "actives.root")):
                return False
            foe_engaged = b.zoc_count_at(target_foe.tile, target_foe.side) > 0
            for d0 in range(6):
                nb0 = b.neighbors[target_foe.tile, d0]
                if nb0 >= 0 and b.occ_actor[nb0] >= 0:
                    occ = b.actors[b.occ_actor[nb0]]
                    if occ.alive and occ.side == 0 and occ.uid != actor.uid:
                        if occ.hp_pct <= 0.50 or b.zoc_count_at(nb0, 0) >= 2:
                            return False
        if int(b.levels[dest_tile]) < int(b.levels[actor.tile]) and not foe_engaged:
            min_elvl = min((int(b.levels[e.tile]) for e in active_e if b.tile_dist(actor.tile, e.tile) <= 6), default=99)
            if min_elvl < int(b.levels[actor.tile]):
                return True
        if not foe_engaged and fl_st["engaged_bros"] == 0 and len(active_e) >= 4 and actor.ideal_range == 1:
            adj_al = sum(
                1 for d0 in range(6)
                if b.neighbors[dest_tile, d0] >= 0
                and b.occ_actor[b.neighbors[dest_tile, d0]] >= 0
                and abs(int(b.levels[b.neighbors[dest_tile, d0]]) - int(b.levels[dest_tile])) <= 1
                and b.occ_actor[b.neighbors[dest_tile, d0]] != actor.uid
                and b.actors[b.occ_actor[b.neighbors[dest_tile, d0]]].side == 0
            )
            if adj_al == 0 and len(fl_st["bros"]) >= 3:
                return True
            melee_bros = [br for br in fl_st["bros"] if br.uid != actor.uid and not br.is_armed_ranged and "isChief" not in br.flags]
            if melee_bros:
                front_avg = min(sum(b.tile_dist(br.tile, e.tile) for e in active_e) / float(len(active_e)) for br in melee_bros)
                dest_avg = sum(b.tile_dist(dest_tile, e.tile) for e in active_e) / float(len(active_e))
                if dest_avg < front_avg - 1.25:
                    return True
        return False

    def _has_cohesive_same_turn_strike(self, b: HeadlessBattle, actor: ActorState, fl_st: dict) -> bool:
        """Check whether `actor` has a same-turn melee strike that respects R1-R2 `isBadOpeningProtrusionOrDescent` (#6A)."""
        enemies = fl_st["active_e"]
        if not enemies:
            return False
        pri_sk = self._best_primary_attack_skill(actor)
        if pri_sk is None:
            return False
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        ok_here, _, _ = self._can_afford(b, actor, pri_sk)
        if ok_here:
            for e in enemies:
                d = b.tile_dist(actor.tile, e.tile)
                if pri_sk.min_r <= d <= pri_sk.max_r and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= pri_sk.max_lvl:
                    return True
        if actor.is_rooted or actor.ap < 2:
            return False
        opt_min_ap = max(1, pri_sk.ap - 2) if ("perk.rf_vigorous_assault" in actor.perks or "perk.rf_vanquisher" in actor.perks) else pri_sk.ap
        if actor.ap - opt_min_ap < 2:
            return False
        max_steps_chk = max(1, (actor.ap - opt_min_ap) // 2) + 1
        if min(b.tile_dist(actor.tile, e.tile) for e in enemies) > pri_sk.max_r + max_steps_chk:
            return False
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, actor.ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        for t in range(b.n_tiles):
            ap_c = int(best_ap[t])
            if ap_c > actor.ap or t == actor.tile:
                continue
            if actor.ideal_range >= 2 and b.zoc_count_at(t, actor.side) > 0:
                continue
            eff_ap, eff_fat = b.effective_skill_cost(actor, pri_sk, add_tiles=int(best_steps[t]), dest_tile=t)
            if actor.ap - ap_c < eff_ap or avail_fat - int(best_fat[t]) < eff_fat:
                continue
            for e in enemies:
                d = b.tile_dist(t, e.tile)
                if pri_sk.min_r <= d <= pri_sk.max_r and abs(int(b.levels[t]) - int(b.levels[e.tile])) <= pri_sk.max_lvl:
                    if not self._is_bad_opening_protrusion_or_descent(b, actor, t, e, fl_st):
                        return True
        return False

    def _should_r1_phase1_wait(self, b: HeadlessBattle, actor: ActorState) -> str:
        """Return `'WAIT'` or `''` using exact pre-slot TurnSequenceBar & Next-Round Crossover checks."""
        if actor.wait_spent or actor.is_summon or actor.is_lich:
            return ""
        w1 = self.p.get("w1_guard_mid_last", 0.0) >= 0.5
        w2 = self.p.get("w2_uphill_relent_bait", 0.0) >= 0.5
        w3 = self.p.get("w3_outnum_polearm_sync", 0.0) >= 0.5
        w5 = self.p.get("w5_decisive_r1_nowait", 0.0) >= 0.5

        # W1 Guard A: Never spend Wait mid-turn after spending AP or moving (preserves Tempo, Vigorous Assault, Reach!)
        if w1 and (actor.ap < actor.ap_max or actor.tiles_moved_this_turn > 0):
            return ""
        use_g63_coord = self.p.get("g63_s11_rng_filter", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5
        if use_g63_coord and any(b.actors[eid].alive and b.tile_dist(actor.tile, b.actors[eid].tile) == 1 for eid in actor.exploit_opponents):
            return ""
        enemies = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
        if b.round == 1 and self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5:
            vis_w = [e for e in enemies if b.is_visible_to_player(e)]
            if vis_w:
                enemies = vis_w
        if not enemies:
            return ""
        before_enemies, before_allies, total_before = self._inspect_pre_slot_turn_queue(b, actor)
        # W1 Guard B: Reforged `canEntityWait` allows waiting when last in `CurrentEntities` — never pay -25% Next-Round Init for 0 turn-order change!
        if w1 and total_before == 0:
            return ""
        # W1 Guard C / W5: Never wipe `perk.rf_decisive` stacks on Round 2+ (or Round 1+ when `w5` lets Marshal advance without Waiting!)
        if "perk.rf_decisive" in actor.perks and (w5 or (w1 and b.round >= 2)):
            return ""
        if self.p.get("morale_regime_v2", 0.0) >= 0.5 and b.round >= 2:
            reg_w, _, _, _ = self._assess_morale_regime(b)
            if reg_w == "CRUSHING" or (reg_w == "FAVORABLE" and len(enemies) <= 4) or b.round >= 10:
                return ""

        min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)

        # Outnumbered R2 Phase-1 Tank-First Sync (`outnum_tank_sync` + `w3_outnum_polearm_sync` for fast 2-tile Polearms like `p12 init=95`):
        max_sync_r = 2 if w3 else 1
        if (
            b.round == 2
            and self.p["outnum_tank_sync"] >= 0.5
            and not actor.has_shield
            and not actor.is_armed_ranged
            and "isChief" not in actor.flags
            and actor.ideal_range <= max_sync_r
            and b.zoc_count_at(actor.tile, actor.side) == 0
        ):
            p_bros = sum(1 for a in b.actors if a.alive and a.side == 0 and not a.is_summon and not a.is_lich)
            if p_bros <= len(enemies) * 0.70 and min_ed >= 3:
                if actor.ideal_range == 1 or not self._has_same_turn_melee_strike(b, actor, enemies):
                    tank_pool = before_allies if w1 else [a for a in b.actors if a.alive and a.side == 0 and not a.is_turn_done]
                    has_unacted_tank = any(
                        (a.has_shield or a.is_lich) and b.tile_dist(actor.tile, a.tile) <= (4 if w3 else 3)
                        for a in tank_pool
                    )
                    if has_unacted_tank:
                        return "WAIT"

        # W2: Round 2+ Uphill-Descent Bait & Zero-Cost `Relentless` Counter-Advance Wait
        if (
            w2
            and 2 <= b.round <= 9
            and len(enemies) > 2
            and len(before_enemies) > 0
            and "isChief" not in actor.flags
            and b.zoc_count_at(actor.tile, actor.side) == 0
        ):
            has_rel = "perk.relentless" in actor.perks
            shooters_before = self._count_threatening_shooters_before_slot(b, actor, before_enemies)
            pri_z7_chk = self._best_primary_attack_skill(actor)
            allow_z7_cov = (
                self.p.get("zombie_7ap_wait_infuse", 0.0) >= 0.5
                and pri_z7_chk is not None
                and actor.ap_max - pri_z7_chk.ap < 2
                and (shooters_before <= 1 or actor.body_armor >= 140)
            )
            if not actor.is_armed_ranged and (shooters_before == 0 or actor.has_shield or allow_z7_cov):
                p_rng_c = sum(a.effective_rsk() for a in b.actors if a.alive and a.side == 0 and a.is_armed_ranged)
                e_rng_c = sum(e.effective_rsk() for e in enemies if e.is_armed_ranged)
                engaged_allies = sum(1 for a in b.actors if a.alive and a.side == 0 and b.zoc_count_at(a.tile, 0) > 0)
                enemy_camping = (e_rng_c > p_rng_c * 1.15 and engaged_allies == 0)
                if not enemy_camping and not self._has_same_turn_melee_strike(b, actor, enemies):
                    my_init = actor.effective_initiative()
                    my_next_wait = my_init if has_rel else (my_init * 0.75)
                    crossover_threats = 0
                    if not has_rel:
                        for ce in enemies:
                            if ce.is_armed_ranged or b.tile_dist(actor.tile, ce.tile) > 4:
                                continue
                            ce_next = ce.effective_initiative() * (0.75 if (ce.wait_spent and "perk.relentless" not in ce.perks) else 1.0)
                            if my_next_wait < ce_next < my_init:
                                crossover_threats += 1
                    has_uphill_p1_melee = any(
                        not me.wait_spent
                        and not me.is_armed_ranged
                        and not me.is_rooted
                        and b.zoc_count_at(me.tile, me.side) == 0
                        and int(b.levels[me.tile]) > int(b.levels[actor.tile])
                        and 2 <= b.tile_dist(actor.tile, me.tile) <= 4
                        for me in before_enemies
                    )
                    has_rel_adv = has_rel and any(
                        not me.wait_spent
                        and not me.is_armed_ranged
                        and not me.is_rooted
                        and b.zoc_count_at(me.tile, me.side) == 0
                        and 3 <= b.tile_dist(actor.tile, me.tile) <= 4
                        for me in before_enemies
                    )
                    pri_z7 = self._best_primary_attack_skill(actor)
                    is_7ap_2h_no_step_strike = (
                        self.p.get("zombie_7ap_wait_infuse", 0.0) >= 0.5
                        and not actor.has_shield
                        and pri_z7 is not None
                        and actor.ap_max - pri_z7.ap < 2
                        and actor.ap - pri_z7.ap < 2
                        and crossover_threats == 0
                        and any(
                            not me.wait_spent
                            and not me.is_armed_ranged
                            and not me.is_rooted
                            and b.zoc_count_at(me.tile, me.side) == 0
                            and 2 <= b.tile_dist(actor.tile, me.tile) <= 3
                            for me in before_enemies
                        )
                    )
                    if (has_uphill_p1_melee and crossover_threats == 0) or has_rel_adv or is_7ap_2h_no_step_strike:
                        return "WAIT"

        if b.round != 1:
            return ""
        if "isChief" in actor.flags:
            return ""
        if w1 and len(before_enemies) == 0:
            return ""

        # Never suppress a ranged actor who ALREADY has a valid loaded shot in range & LoS (`Attack.Bow` fires immediately in Squirrel!)
        if actor.is_armed_ranged and b.zoc_count_at(actor.tile, actor.side) == 0 and b.has_usable_ammo(actor):
            w_r = actor.main
            if w_r is not None and (not (w_r.is_xbow or w_r.is_firearm) or w_r.is_loaded):
                rng_sks = [sk for sk in actor.skills.values() if sk.is_atk and sk.is_ranged and actor.ap >= sk.ap and (actor.fat_max - actor.fat) >= sk.fat]
                max_sk_r = max((sk.max_r for sk in rng_sks), default=w_r.r_max)
                min_sk_r = min((sk.min_r for sk in rng_sks), default=w_r.r_min)
                has_live_shot = any(
                    (not use_g63_coord or (e.cls not in ("ghost", "rf_banshee") and "ghost" not in e.flags))
                    and min_sk_r <= b.tile_dist(actor.tile, e.tile) <= max_sk_r + (min(1, max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile]))) if w_r.is_xbow else (max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile])) if max_sk_r >= 4 else 0))
                    and has_line_of_sight(actor.tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
                    for e in enemies
                )
                if has_live_shot:
                    return ""

        # Squirrel `autopilot.nut:2765` (`hasUnactedShieldAlly`): in Gen 52+, yields Phase 1 in Round 1 ONLY when Mentor still has R1 summons/Lich to deploy!
        if (
            not actor.has_shield
            and not actor.is_armed_ranged
            and b.zoc_count_at(actor.tile, actor.side) == 0
            and not self._has_same_turn_melee_strike(b, actor, enemies)
        ):
            use_g63_sh = self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5
            shield_pool = before_allies if w1 else [a for a in b.actors if a.alive and a.side == 0 and not a.is_turn_done]
            has_unacted_sh_near = (not use_g63_sh) and any(
                (a.has_shield or a.is_lich) and b.tile_dist(actor.tile, a.tile) <= 4
                for a in shield_pool
            )
            has_unacted_mentor = any(
                c.alive and c.side == 0 and "isChief" in c.flags and not c.is_turn_done and c.ap >= 4
                and b.tile_dist(actor.tile, c.tile) <= 6
                and (not b.lich_deployed or (b.zombie_free_left + b.skel_free_left) > 0)
                for c in b.actors
            )
            if has_unacted_sh_near or has_unacted_mentor:
                return "WAIT"

        if min_ed <= 4:
            return ""

        p_rng = sum(a.effective_rsk() for a in b.actors if a.alive and a.side == 0 and a.is_armed_ranged)
        e_rng = sum(e.effective_rsk() for e in enemies if e.is_armed_ranged)

        # Locked Doctrine 1: Enemy has ranged superiority -> Shieldbearers step ~2 tiles forward (`ranged_bait_step`) when far (`min_ed >= 6`) then WAIT; unshielded/ranged WAIT!
        if e_rng > p_rng * 1.10:
            if self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5:
                if not any(self._can_enemy_shooter_threaten_tile(b, se, actor.tile, extra_steps=5) for se in before_enemies):
                    return ""
            if (
                self.p.get("pale_formation_parity", 1.0) >= 0.5
                and actor.has_shield
                and not actor.is_rooted
                and actor.ranged_bait_stepped_round != 1
                and actor.ap >= 6
                and min_ed >= 6
            ):
                return "BAIT_STEP_THEN_WAIT"
            return "WAIT"

        if self.p.get("pale_formation_parity", 1.0) < 0.5 and self.p["r1_even_wait"] >= 0.5 and min_ed >= 6:
            if actor.is_armed_ranged:
                w_max = actor.main.r_max if actor.main is not None else 6
                if min_ed > w_max + 2:
                    return "WAIT"
            else:
                return "WAIT"
        return ""

    def _get_opening_terrain_plan(self, b: HeadlessBattle) -> dict:
        """1:1 Squirrel `evaluateOpeningTerrainPlan` (`SEIZE_FORWARD` / `FALLBACK_REAR` / `NONE`) for R1-R2 unengaged hills/dunes."""
        cached = getattr(b, "_opening_plan_cache", None)
        if cached is not None:
            return cached
        plan = {"mode": "NONE", "base_lvl": 0.0, "avg_dist": 99.0, "target_lvl": 0, "fwd_tiles": set(), "rear_tiles": set(), "max_back": 1}
        bros = [a for a in b.actors if a.alive and a.side == 0 and a.faction == 1]
        enemies = [e for e in b.actors if e.alive and e.side != 0 and e.morale != MORALE_FLEEING]
        if not bros or not enemies:
            b._opening_plan_cache = plan
            return plan
        if any(b.zoc_count_at(a.tile, 0) > 0 for a in bros):
            b._opening_plan_cache = plan
            return plan

        lvl_sum = sum(float(b.levels[a.tile]) for a in bros)
        squad_base = lvl_sum / float(len(bros))
        bro_avgs = {}
        bro_mins = {}
        for a in bros:
            ds = [b.tile_dist(a.tile, e.tile) for e in enemies]
            bro_avgs[a.uid] = sum(ds) / float(len(ds))
            bro_mins[a.uid] = min(ds)
        squad_avg = sum(bro_avgs.values()) / float(len(bros))

        seen_t: Set[int] = set()
        fwd_tiles: Set[int] = set()
        rear_tiles: Set[int] = set()
        fwd_score = 0.0
        rear_score = 0.0
        fwd_max_lvl = 0
        rear_max_lvl = 0
        rear_d1 = 0
        rear_arch = 0
        for a in bros:
            for t in range(b.n_tiles):
                d_bt = b.tile_dist(a.tile, t)
                if d_bt < 1 or d_bt > 2 or t in seen_t:
                    continue
                seen_t.add(t)
                if b.occ_actor[t] >= 0 or b.static_blocked[t] == 1 or b.bad_terrain[t]:
                    continue
                tl = int(b.levels[t])
                if tl <= squad_base + 0.25:
                    continue
                if not any(b.neighbors[t, nd] >= 0 and abs(tl - int(b.levels[b.neighbors[t, nd]])) <= 1 for nd in range(6)):
                    continue
                closest_b = min(bros, key=lambda br: b.tile_dist(br.tile, t))
                min_bd = b.tile_dist(closest_b.tile, t)
                min_bl = int(b.levels[closest_b.tile])
                if min_bd > 2 or tl <= min_bl or (min_bd == 1 and abs(tl - min_bl) > 1):
                    continue
                min_rng_d = min((b.tile_dist(br.tile, t) for br in bros if br.is_armed_ranged), default=99)
                ds_t = [b.tile_dist(t, e.tile) for e in enemies]
                t_avg = sum(ds_t) / float(len(ds_t))
                t_min = min(ds_t)
                t_min_melee = min((b.tile_dist(t, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
                delta_fwd = bro_avgs[closest_b.uid] - t_avg
                elev_gain = tl - squad_base
                if delta_fwd > 0.35 and t_min_melee >= 3 and t_min >= min_bd + 1:
                    fwd_tiles.add(t)
                    fwd_max_lvl = max(fwd_max_lvl, tl)
                    fwd_score += elev_gain * (1.30 if t_min <= 8 else 1.05) * (1.15 if min_bd == 1 else 0.90)
                elif delta_fwd < -0.35 and t_min >= bro_mins[closest_b.uid]:
                    rear_tiles.add(t)
                    rear_max_lvl = max(rear_max_lvl, tl)
                    if min_bd == 1:
                        rear_d1 += 1
                    if min_rng_d <= 2:
                        rear_arch += 1
                    rear_score += elev_gain * (1.35 if min_rng_d <= 2 else 1.0) * (1.15 if min_bd == 1 else 0.90)

        p_proj = sum(1.5 for a in bros if a.is_armed_ranged)
        e_proj = sum(1.5 for e in enemies if e.is_armed_ranged)
        use_g63_op = self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5
        vis_cnt_op = sum(1 for e in enemies if b.is_visible_to_player(e)) if (use_g63_op and b.round <= 3) else len(enemies)
        heavy_fog_op = use_g63_op and len(enemies) >= 8 and vis_cnt_op * 100 < len(enemies) * 55
        miasma_cnt = sum(
            1 for e in enemies
            if ("actives.miasma" in e.skills or "actives.horror" in e.skills)
            and (not use_g63_op or min((b.tile_dist(e.tile, a.tile) for a in bros), default=99) <= 7)
        )
        strong_melee = sum(1 for e in enemies if not e.is_armed_ranged and (e.hp_max >= 90 or (e.main is not None and e.main.is_2h)))
        volley_rush = e_proj >= 10.0 and strong_melee <= 4
        skel_cnt_op = sum(1 for e in enemies if "skeleton" in e.flags)
        champ_no_fb = use_g63_op and b.oath == 1 and skel_cnt_op * 2 >= len(enemies)

        can_fb_full = (not heavy_fog_op) and (not champ_no_fb) and miasma_cnt == 0 and not volley_rush and (e_proj <= 0.01 or p_proj > e_proj + (1.5 if use_g63_op else 0.25))
        can_fb_step1 = (not use_g63_op) and (not can_fb_full) and miasma_cnt == 0 and not volley_rush and e_proj <= 12.5 and p_proj >= e_proj - 0.5 and len(fwd_tiles) == 0 and rear_d1 >= 3
        has_fwd = len(fwd_tiles) >= (1 if len(bros) <= 6 else 2) or (len(fwd_tiles) >= 1 and fwd_max_lvl >= squad_base + 1.5)
        has_rear = (can_fb_full and (len(rear_tiles) >= 2 or rear_arch >= 1)) or can_fb_step1

        mode = "NONE"
        if has_fwd and not has_rear:
            mode = "SEIZE_FORWARD"
        elif has_rear and not has_fwd:
            mode = "FALLBACK_REAR"
        elif has_fwd and has_rear:
            mode = "SEIZE_FORWARD" if (fwd_score >= rear_score * 0.85 or fwd_max_lvl > rear_max_lvl) else "FALLBACK_REAR"

        plan = {
            "mode": mode,
            "base_lvl": squad_base,
            "avg_dist": squad_avg,
            "target_lvl": fwd_max_lvl if mode == "SEIZE_FORWARD" else rear_max_lvl,
            "fwd_tiles": fwd_tiles,
            "rear_tiles": rear_tiles,
            "max_back": 2 if can_fb_full else 1,
        }
        b._opening_plan_cache = plan
        return plan

    def _try_opening_terrain_step(self, b: HeadlessBattle, actor: ActorState):
        """Execute R1-R2 `SEIZE_FORWARD` / `FALLBACK_REAR` OR Gen 63 (#3) `terrain_anchor` (escape Swamp / climb hill)."""
        if b.round > 2 or actor.is_rooted or "isChief" in actor.flags or actor.faction != 1:
            return None
        if b.zoc_count_at(actor.tile, 0) > 0 or getattr(actor, "_opening_fb_round", -1) == b.round or actor.tiles_moved_this_turn > 0:
            return None
        if "effects.shieldwall" in actor.effects or "effects.spearwall" in actor.effects:
            return None
        fl_st = self._assess_frontline_state(b)
        if fl_st["engaged_bros"] > 0 or fl_st["reg"] == "CRUSHING" or fl_st["heavy_fog_unknown"]:
            return None
        # Yield to `0a. RangedBaitPhase1Active` (`565-575 > 545`) or even-ranged standoff Wait when enemy has >=2 shooters without player ranged advantage!
        if (b.round == 1 and fl_st["e_rng"] > fl_st["p_rng"] * 1.10) or (fl_st["e_proj"] >= 3.0 and not fl_st["ranged_adv"] and not bool(b.bad_terrain[actor.tile])):
            return None
        enemies = fl_st["active_e"] or [e for e in b.actors if e.alive and e.side != 0 and e.morale != MORALE_FLEEING]
        if not enemies:
            return None

        on_bad_terrain = bool(b.bad_terrain[actor.tile])
        use_g63_coord_op = self.p.get("g63_s11_rng_filter", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5
        # Ranged units needing reload or already having a live shot on firm ground act first before terrain moves
        if actor.is_armed_ranged and not on_bad_terrain:
            if actor.main is not None and (actor.main.is_xbow or actor.main.is_firearm) and not actor.main.is_loaded:
                return None
            if b.has_usable_ammo(actor) and actor.main is not None:
                max_sk_r = max((sk.max_r for sk in actor.skills.values() if sk.is_atk and sk.is_ranged), default=actor.main.r_max)
                min_sk_r = min((sk.min_r for sk in actor.skills.values() if sk.is_atk and sk.is_ranged), default=actor.main.r_min)
                if any(
                    (not use_g63_coord_op or (e.cls not in ("ghost", "rf_banshee") and "ghost" not in e.flags))
                    and min_sk_r <= b.tile_dist(actor.tile, e.tile) <= max_sk_r + max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile]))
                    and has_line_of_sight(actor.tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
                    for e in fl_st["active_e"]
                ):
                    return None

        plan = self._get_opening_terrain_plan(b)
        mode = plan.get("mode", "NONE")
        min_melee = min((b.tile_dist(actor.tile, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
        if min_melee <= (2 if actor.is_armed_ranged else 1):
            return None
        if not actor.is_armed_ranged and self._has_cohesive_same_turn_strike(b, actor, fl_st):
            return None

        my_lvl = int(b.levels[actor.tile])
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        res_ap = 4 if (actor.has_shield and "actives.shieldwall" in actor.skills and (fl_st["e_proj"] >= 3.0 or min_melee <= 5)) else 0
        if actor.is_armed_ranged and min_melee <= 9:
            res_ap = max(res_ap, 3 if (actor.main is not None and actor.main.is_xbow) else 4)

        if mode == "FALLBACK_REAR":
            cur_avg = sum(b.tile_dist(actor.tile, e.tile) for e in enemies) / float(len(enemies))
            cur_min = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
            if my_lvl >= plan["target_lvl"] and my_lvl > plan["base_lvl"] + 0.25 and cur_avg >= plan["avg_dist"] + 0.25:
                return None
            max_mv_ap = min(actor.ap - res_ap, 6)
            if max_mv_ap >= 2:
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, max_mv_ap, avail_fat,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_t = -1
                best_sc = 0.0
                max_steps = plan["max_back"] if max_mv_ap >= 4 else 1
                for t in range(b.n_tiles):
                    if t == actor.tile or int(best_ap[t]) > max_mv_ap or int(best_steps[t]) > max_steps or b.bad_terrain[t] or b.hazard_turns[t] > 0:
                        continue
                    if b.zoc_count_at(t, 0) > 0 or int(b.levels[t]) < my_lvl:
                        continue
                    t_avg = sum(b.tile_dist(t, e.tile) for e in enemies) / float(len(enemies))
                    t_min = min(b.tile_dist(t, e.tile) for e in enemies)
                    climbs = int(b.levels[t]) > my_lvl
                    if (cur_avg - t_avg) > -0.30 and not climbs:
                        continue
                    if t_min < cur_min:
                        continue
                    if t_avg > plan["avg_dist"] + plan["max_back"] + 0.85 and not climbs:
                        continue
                    adj_allies = sum(1 for d in range(6) if b.neighbors[t, d] >= 0 and b.occ_actor[b.neighbors[t, d]] >= 0 and b.actors[b.occ_actor[b.neighbors[t, d]]].side == 0)
                    sc = ((int(b.levels[t]) - my_lvl) * 36.0 + (14.0 if t in plan["rear_tiles"] else 6.0)) if climbs else (14.0 + min(2.0, t_avg - cur_avg) * 7.0)
                    sc += min(2, adj_allies) * 6.0 - int(best_ap[t]) * 0.8
                    if sc > best_sc:
                        best_sc = sc
                        best_t = t
                if best_t >= 0:
                    actor._opening_fb_round = b.round
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True
            return None

        if mode == "SEIZE_FORWARD" and min_melee >= (5 if actor.is_armed_ranged else (3 if actor.has_shield else 4)):
            if my_lvl >= plan["target_lvl"] and my_lvl > plan["base_lvl"] + 0.25 and not on_bad_terrain:
                return None
            max_mv_ap = min(actor.ap - res_ap, 4 if actor.is_armed_ranged else 6)
            if max_mv_ap >= 2:
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, max_mv_ap, avail_fat,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_t = -1
                best_sc = 0.0
                for t in range(b.n_tiles):
                    if t == actor.tile or int(best_ap[t]) > max_mv_ap or int(best_steps[t]) > 2 or b.bad_terrain[t] or b.hazard_turns[t] > 0:
                        continue
                    if b.zoc_count_at(t, 0) > 0 or int(b.levels[t]) <= my_lvl:
                        continue
                    t_min_m = min((b.tile_dist(t, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
                    if t_min_m < (5 if actor.is_armed_ranged else (3 if actor.has_shield else 4)):
                        continue
                    adj_al = sum(1 for d in range(6) if b.neighbors[t, d] >= 0 and b.occ_actor[b.neighbors[t, d]] >= 0 and b.actors[b.occ_actor[b.neighbors[t, d]]].side == 0)
                    if adj_al == 0 and len(fl_st["bros"]) > 2:
                        continue
                    sc = (int(b.levels[t]) - my_lvl) * 34.0 + (16.0 if t in plan["fwd_tiles"] else 4.0) + min(2, adj_al) * 7.0 - int(best_ap[t]) * 0.8
                    if sc > best_sc:
                        best_sc = sc
                        best_t = t
                if best_t >= 0:
                    actor._opening_fb_round = b.round
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True

        # Gen 63 (#3): High-priority `terrain_anchor` (`bgp_autopilot_frontline.nut:161`: strictly during `decision.Hold`, escaping Swamp or climbing hill)!
        if fl_st["hold_line"] and (fl_st["miasma_priests"] == 0 or on_bad_terrain):
            max_mv_ap = min(actor.ap - res_ap, 4 if actor.is_armed_ranged else 5)
            if max_mv_ap >= 2:
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, max_mv_ap, avail_fat,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_t = -1
                best_sc = 0.0
                for t in range(b.n_tiles):
                    if t == actor.tile or int(best_ap[t]) > max_mv_ap or int(best_steps[t]) > 2 or b.bad_terrain[t] or b.hazard_turns[t] > 0:
                        continue
                    if b.zoc_count_at(t, 0) > 0:
                        continue
                    climbs = int(b.levels[t]) > my_lvl
                    leaves_swamp = on_bad_terrain and not b.bad_terrain[t] and int(b.levels[t]) >= my_lvl
                    if not climbs and not leaves_swamp:
                        continue
                    t_min_m = min((b.tile_dist(t, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
                    if (actor.is_armed_ranged or not actor.has_shield) and t_min_m <= 2:
                        continue
                    if not actor.has_shield and min_melee <= 4 and t_min_m < min_melee:
                        continue
                    adj_al = sum(1 for d in range(6) if b.neighbors[t, d] >= 0 and b.occ_actor[b.neighbors[t, d]] >= 0 and b.actors[b.occ_actor[b.neighbors[t, d]]].side == 0)
                    if adj_al == 0 and len(fl_st["bros"]) > 2:
                        continue
                    sc = (int(b.levels[t]) - my_lvl) * 20.0 + (18.0 if leaves_swamp else 0.0) + min(2, adj_al) * 5.0 - int(best_ap[t]) * 0.8
                    if sc > best_sc:
                        best_sc = sc
                        best_t = t
                if best_t >= 0:
                    actor._opening_fb_round = b.round
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True
        return None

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
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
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
        oath_diff = self.p.get("g61_oath_r23_tempo", 0.0) >= 0.5
        # Champion's Lich (`b.oath != 2`) has Eternal Guard auto-revive & 16-AP Infusion; Scourge's Coffin Pet (`b.oath == 2`) is mortal (`9 AP`)!
        is_eternal_champ = is_champ and (not oath_diff or b.oath != 2)

        if melee_adj == 0:
            if is_champ or pre_attack:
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

        # Gen 60/61 Offense-First Eternal Lich King vs Survival-Anchor Scourge Mortal Pet (`9 AP = 4 AP Strike + 4 AP Shieldwall`):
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
        if is_champ and melee_adj >= 1 and hp_pct >= (0.32 if n_act_e <= 4 else 0.42):
            if can_adj_atk:
                return False
            if n_act_e <= 3 and hp_pct >= 0.50:
                return False

        if melee_adj == 1:
            need = hp_pct <= (0.42 if is_champ else 0.45)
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
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat - pri_sk.fat)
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
                actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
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
            avail_f2 = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
            b_ap, b_fat, b_st, _ = compute_reachable_dijkstra(
                actor.tile, actor.side, actor.ap, avail_f2,
                actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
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

        # 1. BreakFree when rooted (`formation_ai.nut:243` skips Shieldwall at melee_adj==0 so BreakFree runs first!)
        if actor.is_rooted and actor.ap >= 4:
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
            allow_champ_strike = False
            if actor.is_lich:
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
        if self._try_undead_shieldwall_discipline(b, actor, enemies, pre_attack=False):
            return True

        # 8. Engagement movement (`planChampionEngagement` + anti-corner-pocket `EngageMelee`, then `PaleFormation` fallback ONLY for Lich King if all direct slots blocked!)
        if my_zoc == 0 and not actor.is_rooted:
            if self._try_champion_engagement_plan(b, actor, active_enemies):
                return True
            if actor.is_lich and b.company_contact and not actor.form_joined and self.p.get("g61_lich_unblock", 0.0) >= 0.5:
                if self._try_pale_formation_move(b, actor, active_enemies, allow_lich_close_fallback=True):
                    return True

        return "END"

    def _try_r1_ranged_bait_step(self, b: HeadlessBattle, actor: ActorState) -> bool:
        """Exact port of `findRangedBaitStepTile` (`autopilot.nut:4663-4716`): Shieldbearer steps <=2 safe hexes (<=4 AP, keeping >=4 AP) before R1 Wait!"""
        max_mv_ap = min(4, actor.ap - 4)
        if max_mv_ap < 2 or actor.is_rooted:
            return False
        enemies = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
        if not enemies:
            return False
        melee_e = [e for e in enemies if not e.is_armed_ranged]
        if melee_e and min(b.tile_dist(actor.tile, e.tile) for e in melee_e) <= 4:
            return False
        cur_avg = sum(b.tile_dist(actor.tile, e.tile) for e in enemies) / len(enemies)
        avail_fat = 999 if "undead" in actor.flags else max(0, actor.fat_max - actor.fat)
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, max_mv_ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        best_t = -1
        best_sc = 0.0
        cur_lvl = int(b.levels[actor.tile])
        for t in range(b.n_tiles):
            ap_c = int(best_ap[t])
            st_c = int(best_steps[t])
            if ap_c > max_mv_ap or st_c > 2 or t == actor.tile or b.bad_terrain[t] or b.hazard_turns[t] > 0:
                continue
            if b.zoc_count_at(t, actor.side) > 0 or int(b.levels[t]) < cur_lvl:
                continue
            if melee_e and min(b.tile_dist(t, e.tile) for e in melee_e) <= 2:
                continue
            new_avg = sum(b.tile_dist(t, e.tile) for e in enemies) / len(enemies)
            if new_avg >= cur_avg - 0.35 and int(b.levels[t]) <= cur_lvl:
                continue
            adj_sh = b.adj_shield_allies(actor, at_tile=t)
            sc = (cur_avg - new_avg) * 14.0 + (8.0 if st_c == 2 else 2.0) + (int(b.levels[t]) - cur_lvl) * 24.0 + min(2, adj_sh) * 7.0 - ap_c * 0.4
            if sc > best_sc:
                best_sc = sc
                best_t = t
        if best_t >= 0:
            actor.ranged_bait_stepped_round = 1
            b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
            return True
        return False

    # ------------------------------------------------------------------
    # Main Turn Step (`CrownJewelsAutopilotPolicy.step_turn`)
    # ------------------------------------------------------------------
    def step_turn(self, b: HeadlessBattle, actor: ActorState):
        if not actor.alive or actor.ap < 2:
            return "END"

        if actor.side == 0 and actor.faction == 2 and self.p.get("pale_formation_parity", 1.0) >= 0.5:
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
            return "END"

        # 1. BreakFree
        if actor.is_rooted and actor.ap >= 4 and ("undead" in actor.flags or actor.fat + 15 <= actor.fat_max):
            return super().step_turn(b, actor)

        # 2. Pale Sovereign Chief Mentor / Necromancer / Pet Unleash (Doctrines 2, 3, 4)
        necro_acted = self._step_pale_mentor_or_necro(b, actor)
        if necro_acted:
            return True

        my_zoc = b.zoc_count_at(actor.tile, actor.side)
        zero_ff = self.p["zero_ff_aoe"] >= 0.5
        ttr_fix = self.p["fix_through_the_ranks"] >= 0.5
        bag_fix = self.p["fix_bag_hybrid_parity"] >= 0.5

        # 3. Bag & Hybrid Weapon Parity (`fix_bag_hybrid_parity`, including Reforged 2..3-tile Javelin sweet-spot!)
        aim_prec = self.p.get("xbow_aim_precision", 0.0) >= 0.5
        if actor.is_armed_ranged and (my_zoc > 0 or not b.has_usable_ammo(actor)):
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
            # Reforged Hybrid Ranged <-> Throwing: swap unloaded Crossbow to Javelin within 2..4 base range (never inflated 5..7 hill range)!
            throw_max_sweet = 4
            close_throw_tgt = any(
                e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                and "skeleton" not in e.flags
                and 2 <= b.tile_dist(actor.tile, e.tile) <= throw_max_sweet
                and has_line_of_sight(actor.tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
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
            if actor.fat >= max(45, actor.fat_max - 18):
                rec_sk = actor.skills["actives.recover"]
                if b.trace_actions and b.round <= 4:
                    b.record_trace(actor, "skill", rec_sk.id, actor.tile)
                actor.ap = 0
                actor.fat = int(actor.fat * 0.5)
                return True

        # 3c. Archer `backline_kite` (`bgp_autopilot_frontline.nut:349`): when `my_zoc == 0` and an active unrooted melee threat is at `dist == 2`,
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
                and not e.is_armed_ranged and not e.is_rooted and not e.is_stunned
                and b.zoc_count_at(e.tile, e.side) == 0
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
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", "actives.reload_bolt", actor.tile)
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

        # 7b. Scourge Corpse Shot (`actives.pale_corpse_shot`) seeding into dense enemy clusters!
        if self._try_corpse_shot(b, actor, my_zoc):
            return True

        # 8. Armor-Aware Counterfactual Shieldwall EV (pre-attack only if strictly higher EV than attacking!)
        if actor.has_shield and my_zoc >= 2 and self._should_use_shieldwall_ev(b, actor, my_zoc):
            if actor.ap < 8 or actor.hp_pct < 0.42:
                sw = actor.skills["actives.shieldwall"]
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
                and has_line_of_sight(actor.tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup)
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
                        if not has_line_of_sight(actor.tile, e.tile, actor.vision, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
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
                cross_c = sum(
                    1 for ce in b.actors
                    if ce.alive and ce.side != actor.side and ce.morale != MORALE_FLEEING and not ce.is_armed_ranged
                    and b.tile_dist(actor.tile, ce.tile) <= 4
                    and my_next_c < (ce.effective_initiative() * (0.75 if (ce.wait_spent and "perk.relentless" not in ce.perks) else 1.0)) < my_init_c
                )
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
                    cross_s = sum(
                        1 for ce in b.actors
                        if ce.alive and ce.side != actor.side and ce.morale != MORALE_FLEEING and not ce.is_armed_ranged
                        and b.tile_dist(actor.tile, ce.tile) <= 4
                        and my_next_s < (ce.effective_initiative() * (0.75 if (ce.wait_spent and "perk.relentless" not in ce.perks) else 1.0)) < my_init_s
                    )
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
        if actor.has_shield and self._should_use_shieldwall_ev(b, actor, my_zoc):
            sw = actor.skills["actives.shieldwall"]
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", sw.id, actor.tile)
            self._consume_skill_cost_and_ammo(b, actor, sw)
            actor.effects.add("effects.shieldwall")
            b.stats["p_sw"] += 1
            return True
        if not actor.has_shield and self._try_vanilla_defensive_stance(b, actor, my_zoc, pre_attack=False):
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

        # 12. Recover
        if "undead" not in actor.flags and actor.ap >= 9 and actor.fat >= actor.fat_max * 0.72:
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", "actives.recover", actor.tile)
            actor.ap = 0
            actor.fat = int(actor.fat * 0.5)
            return "END"

        return "END"
