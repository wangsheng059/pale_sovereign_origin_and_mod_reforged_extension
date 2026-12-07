"""Vanilla v1.5.2.2 + Reforged 0.9.3 Ranged/Melee Attack and Dijkstra Engagement Backbone."""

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
from .vanilla_backbone import VanillaBackboneMixin

# Bound when CrownJewelsAutopilotPolicy is defined (empty tuple safe for isinstance).
CrownJewelsAutopilotPolicy: object = ()


class VanillaEngagementMixin:
    """Stationary ranged/melee execution and Dijkstra approach pathfinding."""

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

        aim_ev_m = float(getattr(self, "p", {}).get("g75_ranged_ammo_fat_aim", 0.0))
        rkf_m = float(getattr(self, "p", {}).get("g75_smart_ranged_kill_focus", 0.0))
        avail_fat_r = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        has_aimed_sk = "actives.aimed_shot" in actor.skills
        for sk in ranged_skills:
            ok, ap_c, fat_c_r = self._can_afford(b, actor, sk)
            if not ok:
                continue
            # Account for 2 QuickShots / 2 Throws (8 AP) vs 1 AimedShot (7 AP)
            can_double_q = ap_c <= 4 and actor.ap >= 8 and sk.id == "actives.quick_shot"
            if can_double_q and aim_ev_m >= 0.5:
                ammo_ok2 = (actor.ammo is None or actor.ammo.ammo >= 2)
                can_double_q = ammo_ok2 and (avail_fat_r >= 2 * fat_c_r)
            shots_mult = 1.65 if can_double_q else 1.0
            n_shots_est = 2 if (ap_c <= 4 and actor.ap >= 8 and not (actor.main is not None and actor.main.is_xbow) and (aim_ev_m < 0.5 or avail_fat_r >= 2 * fat_c_r)) else 1

            for e in b.actors:
                if not e.alive or e.side == actor.side:
                    continue
                dist = b.tile_dist(actor.tile, e.tile)
                no_elev_sk = sk.id in ("actives.shoot_stake", "actives.fire_handgonne")
                lvl_adv = 0 if no_elev_sk else max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile]))
                max_r = sk.max_r + (lvl_adv if sk.max_r >= 4 else 0)
                if dist < sk.min_r or dist > max_r:
                    continue
                if not has_line_of_sight(
                    actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision),
                    b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup
                ):
                    continue

                if sk.id == "actives.fire_handgonne":
                    # 6-tile cone AoE scoring (`fire_handgonne_skill.nut`): ignores single-ray cover blockers, scores cone targets!
                    cone_tiles = b.get_aoe_tiles(actor.tile, e.tile, sk.id)
                    cone_foes = 0
                    cone_allies = 0
                    cone_val = 0.0
                    for ct in cone_tiles:
                        oid = b.occ_actor[ct]
                        if oid >= 0 and oid != actor.uid:
                            oa = b.actors[oid]
                            if oa.alive:
                                if oa.side == actor.side:
                                    cone_allies += 1
                                else:
                                    cone_foes += 1
                                    cone_val += self.query_target_value(b, actor, oa, sk) * 0.90
                    if not allow_ff and cone_allies > 0:
                        continue
                    val = cone_val - cone_allies * 55.0
                    if cone_foes >= 1 and val > best_score:
                        best_score = val
                        best_pair = (sk, e)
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

                eff_shots_mult = shots_mult
                if aim_ev_m >= 0.5 and sk.id == "actives.quick_shot" and has_aimed_sk and eff_shots_mult > 1.0:
                    hc_q = b.calc_hitchance(actor, e, sk)
                    if hc_q < (16 if aim_ev_m >= 1.5 else 13):
                        eff_shots_mult = 1.0
                val = self.query_target_value(b, actor, e, sk) * ff_pen * eff_shots_mult
                # Gen 77 (#13 `g77_r13_arrow_to_knee_kiting`): Prioritize `actives.rf_arrow_to_the_knee` (+2 AP/tile x 2R)
                # on unengaged (`zoc == 0`, `dist >= 2`) living 2H heavy melee elites to split enemy waves!
                if (
                    actor.side == 0
                    and getattr(self, "p", {}).get("g77_r13_arrow_to_knee_kiting", 0.0) >= 0.5
                    and sk.id == "actives.rf_arrow_to_the_knee"
                    and e.morale != MORALE_FLEEING
                ):
                    if (
                        "undead" not in e.flags
                        and e.knee_arrow_turns == 0
                        and "effects.rf_arrow_to_the_knee" not in e.effects
                        and not e.is_rooted
                        and not e.is_armed_ranged
                        and b.zoc_count_at(e.tile, e.side) == 0
                        and dist >= 2
                        and (
                            (e.main is not None and e.main.is_2h)
                            or e.cls in ("executioner", "barbarian_champion", "orc_warlord", "orc_berserker", "knight", "rf_knight_anointed", "hedge_knight", "unhold", "nomad_leader")
                            or "racial.champion" in e.effects
                        )
                    ):
                        val *= 2.05
                    elif "undead" in e.flags or b.zoc_count_at(e.tile, e.side) > 0 or e.knee_arrow_turns > 0:
                        val *= 0.55
                if rkf_m >= 0.5 and e.morale != MORALE_FLEEING:
                    exp_r_hp = b.expected_damage_against(actor, e, sk)[0]
                    hit_r = b.calc_hitchance(actor, e, sk)
                    if exp_r_hp >= e.hp * 0.90 and hit_r >= 48:
                        val *= 1.24 * (1.14 if ("perk.berserk" in actor.perks and not actor.berserk_spent_this_turn) else 1.0)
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
                use_asym_r = actor.side == 0 and getattr(self, "p", {}).get("g65_asym_risk_score", 0.0) >= 0.5
                tau_r = max(4.0, float(getattr(self, "p", {}).get("g65_asym_tau", 16.0)))
                best_r_comb = -99999.0
                for (vc, skc, ec, _), ev_i in zip(c_list, evs_r):
                    ro_delta = ev_i - mean_ev_r
                    if use_asym_r and vc > 0.0:
                        z_r = math.tanh(ro_delta / tau_r)
                        comb_r = vc * math.exp(0.16 * max(z_r, 0.0) + 0.40 * min(z_r, 0.0))
                    else:
                        comb_r = vc * (1.0 + max(-0.08, min(0.10, ro_delta * 0.0050)))
                    if comb_r > best_r_comb:
                        best_r_comb = comb_r
                        best_pair = (skc, ec)
                        best_score = comb_r

        if best_pair is not None and best_score > 3.0:
            sk, tgt = best_pair
            self._consume_skill_cost_and_ammo(b, actor, sk)
            if sk.id == "actives.fire_handgonne":
                cone_tiles = b.get_aoe_tiles(actor.tile, tgt.tile, sk.id)
                for ct in cone_tiles:
                    oid = b.occ_actor[ct]
                    if oid >= 0 and oid != actor.uid and b.actors[oid].alive:
                        b.execute_attack_hit(actor, b.actors[oid], sk, allow_diversion=False)
            else:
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
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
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
                        if not (
                            getattr(self, "use_gen82", False)
                            and e.body_armor >= 120
                            and b.calc_hitchance(actor, e, sk) >= 48
                        ):
                            continue
                    if sk.id in ("actives.gash", "actives.rf_gouge"):
                        if "undead" in e.flags or e.injury_count >= 3 or avail_fat < fat_c + 12:
                            continue
                        if e.body_armor > 110 and b.expected_damage_against(actor, e, sk)[0] < 9.0:
                            continue
                    stun_ev_m = float(getattr(self, "p", {}).get("g75_mace_stun_ev", 0.0))
                    ko_early_ok = False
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
                            if stun_ev_m >= 1.5 and not e.is_turn_done and e.hp_pct >= 0.55 and not e.is_armed_ranged and avail_fat >= fat_c + 12 and pri_hp < e.hp * 0.75 and b.calc_hitchance(actor, e, sk) >= 55:
                                ko_early_ok = True
                            if not ko_early_ok and (avail_fat < fat_c + 20 or pri_hp >= e.hp * 0.75 or (not is_apex and not cancel_st)):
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
                    if (
                        getattr(self, "use_gen82", False)
                        and sk.id == "actives.puncture"
                        and "undead" not in actor.flags
                        and e.morale != MORALE_FLEEING
                        and e.morale > 0
                        and "undead" not in e.flags
                        and e.body_armor >= 125
                        and e.hp >= 22
                        and avail_fat >= fat_c + 15
                    ):
                        pri_hp_p = b.expected_damage_preview(actor, e, pri_sk)[0] if pri_sk is not None else 20.0
                        punc_hp_p = b.expected_damage_preview(actor, e, sk)[0]
                        if pri_hp_p < 14.0 and punc_hp_p >= 16.0 and b.calc_hitchance(actor, e, sk) >= 48:
                            val *= 1.55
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
                        if stun_ev_m >= 0.5 and b.calc_hitchance(actor, e, sk) >= 50 and (not e.is_turn_done or "effects.shieldwall" in e.effects or "effects.riposte" in e.effects or "effects.spearwall" in e.effects):
                            val *= 2.35
                        else:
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
                use_asym_s = actor.side == 0 and getattr(self, "p", {}).get("g65_asym_risk_score", 0.0) >= 0.5
                tau_s = max(4.0, float(getattr(self, "p", {}).get("g65_asym_tau", 16.0)))
                best_comb_sc = -99999.0
                for (vc, skc, ec, _), ev_i in zip(c_list, evs):
                    ro_delta = ev_i - mean_ev
                    if use_asym_s and vc > 0.0:
                        z_s = math.tanh(ro_delta / tau_s)
                        comb_sc = vc * math.exp(0.14 * max(z_s, 0.0) + 0.28 * min(z_s, 0.0))
                    else:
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
                elif aoe_sk_c.id in ("actives.split", "actives.swing") and n_hit_e <= 2:
                    aoe_req_mult = max(aoe_req_mult, 1.58)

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
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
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
                no_elev_sk = sk.id in ("actives.shoot_stake", "actives.fire_handgonne")
                lvl_adv = 0 if no_elev_sk else (max(0, u_lvl - int(b.levels[e.tile])) if sk.max_r >= 4 else 0)
                if d < sk.min_r or d > sk.max_r + lvl_adv:
                    continue
                if not has_line_of_sight(from_tile, e.tile, b.eff_vision(from_tile, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                    continue
                return True
        return False

    def _try_engage_ranged(self, b: HeadlessBattle, actor: ActorState, hold_clean_lane: bool = False):
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        use_g63_coord = actor.side == 0 and getattr(self, "p", {}).get("g63_s11_rng_filter", getattr(self, "p", {}).get("g63_ally_wait_coord", 0.0)) >= 0.5
        w_chk = actor.main
        if actor.side == 0 and actor.ap <= 2 and w_chk is not None and b.zoc_count_at(actor.tile, actor.side) == 0:
            if use_g63_coord:
                act_es = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
                if self._has_meaningful_ranged_shot_from_tile(b, actor, actor.tile, act_es, check_afford=True):
                    return False
            elif any(e.alive and e.side != actor.side and w_chk.r_min <= b.tile_dist(actor.tile, e.tile) <= w_chk.r_max and actor.ap >= 3 for e in b.actors):
                return False
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, actor.ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        w = actor.main
        if w is None:
            return False
        shoot_ap = 3 if w.is_xbow else 4
        ideal_r = max(3, w.r_max - 1)

        enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING]
        if not enemies:
            enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
        if not enemies:
            return False

        best_tile = -1
        best_sc = -9999.0
        cur_min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
        use_g65_slot_r = (
            actor.side == 0
            and b.round <= 2
            and getattr(self, "p", {}).get("g65_opening_slot_match", 0.0) >= 0.5
            and hasattr(self, "_opening_slot_bias_at")
            and any(a.alive and a.side == 0 and "isChief" in a.flags for a in b.actors)
        )
        use_g65_fow_r = actor.side == 0 and getattr(self, "p", {}).get("g65_fow_particles", 0.0) >= 0.5 and hasattr(self, "_fog_melee_exposure_at")
        hg_prio = getattr(self, "p", {}).get("ranged_high_ground", 0.0) >= 0.5
        slot_plan_r = self._get_opening_slot_plan(b) if (use_g65_slot_r and b.round <= 2) else None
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
                    if w.r_min <= d_here <= eff_rm_here and has_line_of_sight(actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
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
                        if has_line_of_sight(t, e.tile, b.eff_vision(t, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                            if lvl_diff_te >= 1:
                                has_elev_adv = True
                            blks = get_ranged_blocked_actors(t, e.tile, actor.uid, e.uid, b.dist_mat, b.pos_x, b.pos_y, b.levels, b.occ_actor, b.grid_lookup)
                            clean_bonus = 28.0 if len(blks) == 0 else (16.0 if "perk.rf_through_the_ranks" in actor.perks else 5.0)
                            # Asymmetric height hit bonus: +10% capped uphill vs -10%*lvl downhill!
                            elev_hit_b = (10.0 if lvl_diff_te >= 1 else (lvl_diff_te * 10.0)) if hg_prio else 0.0
                            best_shot_here = max(best_shot_here, clean_bonus + (20.0 if can_fire_now else 0.0) + elev_hit_b)

            eff_ideal_r = (ideal_r + 1) if (use_g65_slot_r and has_elev_adv and w.r_max >= 7) else ideal_r
            dist_err = abs(min_ed - eff_ideal_r)
            t_lvl = int(b.levels[t])
            if best_shot_here == 0.0 and cur_min_ed > w.r_max:
                if min_ed >= cur_min_ed:
                    continue
                # Far outside firing range (e.g. Mirror R1 x=6 vs x=23): reward closing distance toward firing range!
                sc = (cur_min_ed - min_ed) * 8.5 + t_lvl * 6.0 - ap_c * 1.0
            else:
                sc = best_shot_here - dist_err * 6.0 + t_lvl * (10.0 if hg_prio else 6.0) - ap_c * 1.2
            if hg_prio:
                if has_elev_adv and best_shot_here > 0.0:
                    sc += 12.0
                if t_lvl < cur_lvl and 3 <= cur_min_ed <= w.r_max + 1:
                    sc -= (cur_lvl - t_lvl) * 20.0
            elif use_g65_slot_r and has_elev_adv and best_shot_here > 0.0:
                sc += 9.0
            if slot_plan_r is not None and int(b.levels[t]) > cur_lvl:
                sc += self._opening_slot_bias_at(b, actor, t, slot_plan_r) * 0.65
            if use_g65_fow_r:
                sc -= 10.0 * self._fog_melee_exposure_at(b, actor, t)
            if min_ed == 2 and not w.is_throw:
                sc -= 18.0
            if sc > best_sc:
                best_sc = sc
                best_tile = t

        if hold_clean_lane and best_sc < 12.0 and cur_min_ed >= 3 and actor.ap >= shoot_ap:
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

        enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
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
        # Do not walk away after actively raising Shieldwall this turn when enemies are within 2 hexes
        # (Under `g83_endgame_chase` during endgame mop-up, passive `perk.rf_shield_sergeant` auto-Shieldwall at turn start does NOT paralyze unengaged `my_zoc == 0` surround movement!)
        use_g83_eg_raw = (
            actor.side == 0
            and not getattr(self, "strict_frozen", False)
            and getattr(self, "p", {}).get("g83_endgame_chase", 0.0) >= 0.5
        )
        use_g83_eg_mv = False
        if use_g83_eg_raw:
            pub_eg_mv = b.get_public_hostile_info()
            if not pub_eg_mv["has_undiscovered"]:
                act_e_mv = sum(1 for e in pub_eg_mv["vis_enemies"] if e.morale != MORALE_FLEEING)
                act_p_mv = sum(
                    1 for al in b.actors
                    if al.alive and not al.is_non_combatant and al.side == actor.side and al.morale != MORALE_FLEEING
                )
                use_g83_eg_mv = (
                    (act_e_mv <= 2 and act_p_mv >= act_e_mv + 1)
                    or (b.round >= 16 and act_e_mv <= 3 and act_p_mv >= act_e_mv)
                    or (b.round >= 20 and act_e_mv <= 4 and act_p_mv >= act_e_mv)
                )
        use_g83_cov_mv = (
            actor.side == 0
            and not getattr(self, "strict_frozen", False)
            and getattr(self, "p", {}).get("g83_squad_cover", 0.0) >= 0.5
        )
        sw_raised_now = (getattr(actor, "sw_cast_round", -1) == b.round or actor.used_skill_this_turn) if use_g83_eg_mv else True
        if "effects.shieldwall" in actor.effects and sw_raised_now and any(b.tile_dist(actor.tile, e.tile) <= 2 for e in enemies):
            return False

        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        # Vanilla `Protect`: guard nearby Marshal / Banner / Ranged ally if threatened
        vip_reach_cache = None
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
                        # Step onto empty tile adjacent to both VIP and threat if reachable (hoist Dijkstra across VIPs)
                        if vip_reach_cache is None:
                            vip_reach_cache = compute_reachable_dijkstra(
                                actor.tile, actor.side, actor.ap, avail_fat,
                                actor.ap_costs, actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                                b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                            )
                        v_ap, v_fat, v_steps, _ = vip_reach_cache
                        for d in range(6):
                            nb = b.neighbors[vip.tile, d]
                            if nb >= 0 and nb != actor.tile and int(v_ap[nb]) <= actor.ap:
                                if min(b.tile_dist(nb, th.tile) for th in threats) <= 2:
                                    b.move_actor_along_path(actor, nb, int(v_ap[nb]), int(v_fat[nb]), int(v_steps[nb]))
                                    return True

        mv_ap_costs = actor.move_ap_costs()
        if vip_reach_cache is not None and mv_ap_costs is actor.ap_costs:
            best_ap, best_fat, best_steps, _ = vip_reach_cache
        else:
            best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                actor.tile, actor.side, actor.ap, avail_fat,
                mv_ap_costs, actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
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
            and (
                use_g83_cov_mv
                or getattr(self, "p", {}).get("g63_s9_12_lanes", getattr(self, "p", {}).get("g63_ally_wait_coord", 0.0)) >= 0.5
            )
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
        pol_p_mv = getattr(self, "p", {})
        no_pp_mv = float(pol_p_mv.get("g73_no_pingpong_and_pet_sw", 0.0))
        at_m_mv = float(pol_p_mv.get("g75_endgame_anti_turtle", 0.0))
        # Mode 3.0 & 5.0 = undead SW fix only (zero visited_tiles); modes 1,2,4 enable visited-tiles anti-pingpong
        vis_tiles_mv = getattr(actor, "_turn_visited_tiles", ()) if (0.5 <= no_pp_mv < 2.5 or (3.5 <= no_pp_mv < 4.5)) else ()
        if not vis_tiles_mv and (0.5 <= at_m_mv < 3.5) and (actor.is_summon or actor.is_lich) and getattr(actor, "form_visited_round", -1) == b.round:
            vis_tiles_mv = getattr(actor, "form_visited_tiles", ())
        no_lat_shuf_mv = (1.5 <= no_pp_mv < 2.5)
        frag_z2_mv = float(pol_p_mv.get("g73_early_fragile_zoc2_guard", 0.0))
        is_early_fragile_mv = (
            frag_z2_mv >= 0.5
            and not actor.has_shield
            and "undead" not in actor.flags
            and not actor.is_summon
            and not actor.is_lich
            and actor.body_armor <= 70
            and actor.hp_max <= 70
            and "perk.nimble" not in actor.perks
        )
        wnd_mv = float(pol_p_mv.get("g75_wounded_no_suicide_dive", 0.0))
        is_crit_wounded_1t_mv = (
            wnd_mv >= 1.5
            and not actor.has_shield
            and "undead" not in actor.flags
            and not actor.is_summon
            and not actor.is_lich
            and actor.ideal_range == 1
            and actor.body_armor <= 45
            and (actor.hp_pct <= 0.25 or actor.hp <= 15)
            and sum(1 for e_w in enemies if e_w.morale != MORALE_FLEEING) >= 2
            and sum(1 for a_w in b.actors if a_w.alive and a_w.side == actor.side and a_w.uid != actor.uid and a_w.hp_pct >= 0.45) >= 2
        )
        hg_hold_mv = float(pol_p_mv.get("g73_highground_hold_and_endgame", 0.0))
        no_drop_mv = float(pol_p_mv.get("g75_no_blind_downhill_drop", 0.0))
        my_lvl_mv = int(b.levels[actor.tile])
        has_near_melee_approaching = False
        if no_drop_mv >= 0.5:
            nd_min_lvl = 1 if (1.5 <= no_drop_mv < 3.5) else 2
            nd_round_cap = 5 if (1.5 <= no_drop_mv < 3.5) else 6
            nd_safe_env = True
            if no_drop_mv >= 2.5 and fl_st_mv is not None:
                nd_safe_env = (
                    not fl_st_mv["backline_breach"]
                    and fl_st_mv["miasma_priests"] == 0
                    and (fl_st_mv["no_enemy_ranged"] or fl_st_mv["p_proj"] >= fl_st_mv["e_proj"] - 0.5)
                )
            if nd_safe_env and b.round <= nd_round_cap and my_lvl_mv >= nd_min_lvl:
                drop_r = 3 if (1.5 <= no_drop_mv < 3.5) else 4
                has_near_melee_approaching = any(
                    e_d.morale != MORALE_FLEEING
                    and not e_d.is_armed_ranged
                    and b.tile_dist(actor.tile, e_d.tile) <= drop_r
                    and (no_drop_mv < 2.5 or b.zoc_count_at(e_d.tile, e_d.side) == 0)
                    for e_d in enemies
                )
        endgame_uphill_unlock_mv = (
            (hg_hold_mv >= 1.5 and b.round >= 10 and sum(1 for e_c in enemies if e_c.morale != MORALE_FLEEING) <= 4)
            or use_g83_eg_mv
        )
        dist_mv = b._dist_mv
        levels_mv = b._levels_mv
        neighbors_mv = b._neighbors_mv
        occ = b.occ_actor
        # Gen 77 (#14 `g77_r14_duelist_archer_flank_dzoc`): Split `dz` into `dz_melee` vs `dz_ranged` so high-mobility
        # Underdog/Poise/Nimble/Duelist flankers (like `p8 决斗砍刀`) can solo-dive enemy archer clusters while frontline pins main force!
        r14_duelist = (
            actor.side == 0
            and getattr(self, "p", {}).get("g77_r14_duelist_archer_flank_dzoc", 0.0) >= 0.5
            and not actor.has_shield
            and "undead" not in actor.flags
            and not actor.is_summon
            and not actor.is_lich
            and actor.ideal_range == 1
            and actor.hp_pct >= 0.55
            and (
                "perk.underdog" in actor.perks
                or "perk.rf_poise" in actor.perks
                or "perk.nimble" in actor.perks
                or "perk.duelist" in actor.perks
                or "perk.rf_vigorous_assault" in actor.perks
            )
            and (
                b.round >= 2
                or any(a_f.alive and a_f.side == actor.side and a_f.uid != actor.uid and b.zoc_count_at(a_f.tile, actor.side) > 0 for a_f in b.actors)
            )
        )
        reach_tiles_mv = np.flatnonzero(best_ap <= actor.ap).tolist()
        for t in reach_tiles_mv:
            if t == actor.tile or (vis_tiles_mv and t in vis_tiles_mv):
                continue
            # Fast pre-filter: skip tiles that cannot hit any enemy in [min_r, max_r] and max_lvl_melee before paying ZoC/neighbor checks
            t_lvl_mv = levels_mv[t]
            in_range_e = None
            for e in enemies:
                d_te = dist_mv[t, e.tile]
                if min_r <= d_te <= max_r and abs(levels_mv[e.tile] - t_lvl_mv) <= max_lvl_melee:
                    if in_range_e is None:
                        in_range_e = [e]
                    else:
                        in_range_e.append(e)
            if in_range_e is None:
                continue
            ap_c = int(best_ap[t])
            dz = b.zoc_count_at(t, actor.side)
            dz_melee = dz
            dz_ranged = 0
            is_archer_flank_tile = False
            if r14_duelist and dz >= 1:
                dz_melee = 0
                for d_z in range(6):
                    nb_z = neighbors_mv[t, d_z]
                    if nb_z >= 0 and abs(levels_mv[nb_z] - t_lvl_mv) <= 1:
                        oid_z = int(occ[nb_z])
                        if oid_z >= 0:
                            oa_z = b.actors[oid_z]
                            if oa_z.alive and oa_z.side != actor.side and oa_z.morale != MORALE_FLEEING and not oa_z.is_stunned:
                                if oa_z.is_armed_ranged or "actives.raise_undead" in oa_z.skills or "actives.horror" in oa_z.skills or "actives.miasma" in oa_z.skills:
                                    dz_ranged += 1
                                else:
                                    dz_melee += 1
                if dz_ranged >= 1 and dz_melee <= 1:
                    is_archer_flank_tile = True
            if (dz_melee if is_archer_flank_tile else dz) > max_safe_zoc:
                continue
            # 2-tile polearms strongly prefer `dz == 0` tiles at `dist == 2`!
            eff_dz_pen = dz_melee if is_archer_flank_tile else dz
            if actor.ideal_range >= 2 and eff_dz_pen > 0 and max_r >= 2:
                zoc_pen = 38.0 * eff_dz_pen
            else:
                zoc_pen = max(0, eff_dz_pen - 1) * (16.0 / max(0.5, actor.multi_opp_mult))

            # Spearwall hazard & allied cohesion in one neighbor pass
            spw_pen = 0.0
            adj_allies = 0
            for d in range(6):
                nb = neighbors_mv[t, d]
                if nb >= 0:
                    oid = int(occ[nb])
                    if oid >= 0:
                        oa = b.actors[oid]
                        if oa.side == actor.side:
                            adj_allies += 1
                        elif oa.alive and "effects.spearwall" in oa.effects:
                            spw_pen += 22.0 if actor.has_shield else 48.0

            best_tgt_here = -9999.0
            best_e_here: Optional[ActorState] = None
            best_swings_here = 0
            for e in in_range_e:
                nsw_here = 0
                eff_atk_here = req_atk_ap_mv
                if pri_sk is not None:
                    atk_ap, _ = b.effective_skill_cost(actor, pri_sk, add_tiles=int(best_steps[t]), dest_tile=t)
                    eff_atk_here = atk_ap
                    if actor.ap - ap_c >= atk_ap:
                        nsw_here = max(1, (actor.ap - ap_c) // max(1, atk_ap))
                if fl_st_mv is not None and not is_archer_flank_tile:
                    if self._is_bad_opening_protrusion_or_descent(b, actor, t, e, fl_st_mv):
                        continue
                    if nsw_here == 0 and self._is_giving_melee_first_strike(b, actor, t, fl_st_mv, actor.ap - ap_c, eff_atk_here):
                        continue
                    if (not endgame_uphill_unlock_mv) and e.morale != MORALE_FLEEING and e.hp > 24 and self._is_uphill_melee_trap(b, actor, t, fl_st_mv, nsw_here >= 1):
                        continue
                if (
                    hg_hold_mv >= 0.5
                    and b.round <= 6
                    and my_lvl_mv >= 2
                    and t_lvl_mv < my_lvl_mv
                    and (fl_st_mv is None or fl_st_mv["reg"] != "CRUSHING")
                ):
                    is_kill_hg = nsw_here >= 1 and pri_sk is not None and b.expected_damage_against(actor, e, pri_sk)[0] * 1.10 >= e.hp
                    if not is_kill_hg:
                        continue
                if (
                    no_drop_mv >= 0.5
                    and nsw_here == 0
                    and has_near_melee_approaching
                    and t_lvl_mv < my_lvl_mv
                    and e.morale != MORALE_FLEEING
                    and (fl_st_mv is None or fl_st_mv["reg"] != "CRUSHING")
                ):
                    continue
                if is_crit_wounded_1t_mv and dz >= 1 and e.morale != MORALE_FLEEING:
                    is_kill_w1 = nsw_here >= 1 and pri_sk is not None and b.expected_damage_against(actor, e, pri_sk)[0] * 1.10 >= e.hp
                    if not is_kill_w1:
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
                if is_early_fragile_mv and dz >= 2:
                    is_frag_kill = (
                        best_swings_here >= 1
                        and best_e_here is not None
                        and pri_sk is not None
                        and b.expected_damage_against(actor, best_e_here, pri_sk)[0] * 1.10 >= best_e_here.hp
                    )
                    if frag_z2_mv >= 1.5 and not is_frag_kill and adj_allies < 2:
                        continue
                    if best_swings_here == 0 and not is_frag_kill:
                        continue
                    zoc_pen += 45.0 * (dz - 1)
                sc = (
                    best_tgt_here
                    + b.levels[t] * 7.5
                    + adj_allies * 4.5 * actor.form_mult
                    - zoc_pen
                    - spw_pen
                    - ap_c * 1.1
                )
                if getattr(self, "use_gen82", False) and not actor.has_shield and "perk.dodge" in actor.perks:
                    # Only penalize cramped pocket tiles when stepping into multi-enemy ZoC (`dz >= 2`)
                    # OR when >=4 neighbors are blocked by enemies/terrain (NEVER penalize standing next to allies in a `dz == 1` line!)
                    free_or_ally = sum(
                        nb >= 0 and not b.static_blocked[nb] and (
                            nb == actor.tile or b.occ_actor[nb] < 0 or b.actors[b.occ_actor[nb]].side == actor.side
                        )
                        for nb in b.neighbors[t]
                    )
                    if dz >= 2:
                        free_neighbors = sum(
                            nb >= 0 and (nb == actor.tile or b.occ_actor[nb] < 0) and not b.static_blocked[nb]
                            for nb in b.neighbors[t]
                        )
                        sc -= min(2, max(0, 3 - free_neighbors)) * 12.0
                    elif free_or_ally < 3:
                        sc -= (3 - free_or_ally) * 10.0
                if is_archer_flank_tile:
                    # Reward solo Duelist/Poise/Underdog pinning 1-3 enemy archers with <=1 melee ZoC!
                    sc += 28.0 * min(3, dz_ranged) + (18.0 if best_swings_here >= 1 else 6.0)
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
                if (
                    actor.side == 0
                    and not actor.has_shield
                    and not actor.is_summon
                    and not actor.is_lich
                    and getattr(self, "p", {}).get("g65_fow_particles", 0.0) >= 0.5
                    and hasattr(self, "_fog_melee_exposure_at")
                ):
                    sc -= 10.0 * self._fog_melee_exposure_at(b, actor, t)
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
                use_asym_m = actor.side == 0 and getattr(self, "p", {}).get("g65_asym_risk_score", 0.0) >= 0.5
                tau_m = max(4.0, float(getattr(self, "p", {}).get("g65_asym_tau", 16.0)))
                w_pos_m = float(getattr(self, "p", {}).get("g65_asym_move_pos", 4.0))
                w_neg_m = float(getattr(self, "p", {}).get("g65_asym_move_neg", 10.0))
                best_ro_tot = -99999.0
                best_ev_m = evs_m[0]
                best_e_m = top4[0][2]
                for (sc_c, t_c, ec_c, _), ev_i in zip(top4, evs_m):
                    ro_delta = ev_i - mean_ev_m
                    if use_asym_m:
                        # Signed additive injection on potentially negative movement tile scores (never sign-flipping multiplicative!)
                        z_m = math.tanh(ro_delta / tau_m)
                        tot_c = sc_c + w_pos_m * max(z_m, 0.0) + w_neg_m * min(z_m, 0.0)
                    else:
                        tot_c = sc_c + max(-8.0, min(8.0, ro_delta * 0.22))
                    if tot_c > best_ro_tot:
                        best_ro_tot = tot_c
                        best_dest = t_c
                        best_ev_m = ev_i
                        best_e_m = ec_c

                # Gen 65 (`g65_asym_risk_score`): Core unit `my_zoc == 0` proactive ZoC-entry `Q_stay` safety gate
                # Strictly ONLY when a non-Idle fallback (`dz == 0` safe flank or Phase-1 `WAIT`) exists!
                if use_asym_m and best_dest >= 0 and b.zoc_count_at(best_dest, 0) >= 1:
                    is_core_fragile = (
                        "isChief" in actor.flags
                        or actor.is_armed_ranged
                        or actor.cls in ("standard_bearer", "rf_sergeant", "rf_marshal")
                        or (
                            not actor.has_shield
                            and "undead" not in actor.flags
                            and (actor.hp_pct < 0.78 or actor.hp_max <= 85 or actor.body_armor <= 115)
                        )
                    )
                    if is_core_fragile and (fl_st_mv is None or fl_st_mv["reg"] != "CRUSHING"):
                        can_kill_dest = (
                            best_e_m is not None
                            and pri_sk is not None
                            and b.expected_damage_against(actor, best_e_m, pri_sk)[0] * 1.10 >= best_e_m.hp
                        )
                        if not can_kill_dest:
                            q_stay = self.eval_22ply_micro_rollout(b, actor, actor.tile, None, None, 0)
                            if best_ev_m < q_stay - 1.20 * tau_m:
                                safe_alt = next(
                                    (t_c for (_, t_c, _, _), ev_i in zip(top4, evs_m) if b.zoc_count_at(t_c, 0) == 0 and ev_i >= q_stay - 0.80 * tau_m),
                                    -1,
                                )
                                if safe_alt >= 0:
                                    b.stats["asym_qstay_vetoes"] += 1
                                    best_dest = safe_alt
                                elif (
                                    best_nsw0 == 0
                                    and not actor.wait_spent
                                    and "perk.rf_decisive" not in actor.perks
                                    and any(b.actors[q].alive and not b.actors[q].is_turn_done and not b.actors[q].wait_spent and q != actor.uid for q in b.turn_queue)
                                ):
                                    b.stats["asym_qstay_vetoes"] += 1
                                    return "WAIT"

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

        # Vanilla `ai_engage_melee` `WaitBeforeMoving`: when `actor.prefer_wait` is true (e.g. `desert_devil`, flankers) and no enemy is reachable
        # this turn (`Phase B`), wait in Phase 1 if unwaited entities remain; Reforged `sergeant` additionally waits on R1 at `min_d_any >= 6`.
        min_d_any = min(b.tile_dist(actor.tile, e.tile) for e in active_enemies)
        is_decisive_bro = actor.side == 0 and "perk.rf_decisive" in actor.perks
        has_p1_left = any(
            b.actors[q].alive and not b.actors[q].is_turn_done and not b.actors[q].wait_spent and q != actor.uid
            for q in b.turn_queue
        )
        if not actor.wait_spent and not is_decisive_bro and has_p1_left:
            if actor.prefer_wait and min_d_any >= actor.ideal_range + 2:
                return "WAIT"
            if (
                actor.side == 0
                and not actor.is_summon
                and not actor.is_lich
                and actor.ideal_range == 2
                and actor.main is not None
                and actor.main.is_2h
                and not actor.is_armed_ranged
                and min_d_any >= 3
                and not use_g83_eg_mv
            ):
                # Squirrel `bgp_autopilot_frontline.nut:1127` (`terrain_anchor` R1-R2 high ground, score 90.0) & `polearm_row2`:
                # Step onto strictly higher ground (`lvl > my_lvl`) or Row-2 behind shield when `min_d_any <= 5`, else `WaitBeforeMoving`!
                pole_dest = -1
                if b.round >= 2 and not actor.is_rooted and actor.ap >= 2:
                    max_p_ap = 3 if (min_d_any == 3 and actor.ap >= 7) else min(actor.ap, 6)
                    my_lvl_p = int(b.levels[actor.tile])
                    best_psc = -999.0
                    for pt in np.flatnonzero((best_ap <= max_p_ap) & (best_steps <= 2)).tolist():
                        pap = int(best_ap[pt])
                        if pt == actor.tile:
                            continue
                        if b.zoc_count_at(pt, actor.side) > 0 or b.hazard_turns[pt] > 0:
                            continue
                        p_nd = min(b.tile_dist(pt, e.tile) for e in active_enemies)
                        if p_nd < 2 or p_nd >= min_d_any:
                            continue
                        climbs_hg = int(b.levels[pt]) > my_lvl_p
                        if not climbs_hg and min_d_any > 4:
                            continue
                        adj_al_p = sum(
                            1 for d0 in range(6)
                            if b.neighbors[pt, d0] >= 0 and b.occ_actor[b.neighbors[pt, d0]] >= 0
                            and b.occ_actor[b.neighbors[pt, d0]] != actor.uid
                            and b.actors[b.occ_actor[b.neighbors[pt, d0]]].side == actor.side
                        )
                        if adj_al_p == 0 and not climbs_hg:
                            continue
                        adj_sh_p = sum(
                            1 for d0 in range(6)
                            if b.neighbors[pt, d0] >= 0 and b.occ_actor[b.neighbors[pt, d0]] >= 0
                            and b.occ_actor[b.neighbors[pt, d0]] != actor.uid
                            and b.actors[b.occ_actor[b.neighbors[pt, d0]]].side == actor.side
                            and b.actors[b.occ_actor[b.neighbors[pt, d0]]].has_shield
                        )
                        nearest_e_p = min(active_enemies, key=lambda e: b.tile_dist(pt, e.tile))
                        has_scr_p = any(
                            a.alive and a.side == actor.side and a.uid != actor.uid and b.tile_dist(pt, a.tile) == 1
                            and b.tile_dist(a.tile, nearest_e_p.tile) < p_nd
                            for a in b.actors
                        )
                        if not climbs_hg and not has_scr_p and adj_sh_p == 0:
                            continue
                        psc = (int(b.levels[pt]) - my_lvl_p) * 30.0 + (min_d_any - p_nd) * 14.0 + adj_sh_p * 8.0 + adj_al_p * 4.0 - pap * 0.8
                        if psc > best_psc:
                            best_psc = psc
                            pole_dest = pt
                if pole_dest >= 0:
                    b.move_actor_along_path(actor, pole_dest, int(best_ap[pole_dest]), int(best_fat[pole_dest]), int(best_steps[pole_dest]))
                    return True
                return "WAIT"
            if "sergeant" in actor.agent_cls and b.round == 1 and min_d_any >= 6:
                return "WAIT"

        _, path = find_approach_path_dijkstra(
            actor.tile, best_goal_enemy.tile, actor.side,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 4,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            b.dist_mat,
        )
        if len(path) == 0:
            return False
        cur_gd0 = b.tile_dist(actor.tile, best_goal_enemy.tile)
        if cur_gd0 <= 4 and len(path) >= cur_gd0 + 3:
            # Blocked engaged frontline wall: check if reachable step reduces distance; otherwise fall through to `_try_safe_approach_fallback`!
            first_reach = -1
            for p_chk in path:
                if p_chk != best_goal_enemy.tile and int(best_ap[p_chk]) <= actor.ap and b.occ_actor[p_chk] < 0:
                    first_reach = int(p_chk)
            if first_reach < 0 or b.tile_dist(first_reach, best_goal_enemy.tile) >= cur_gd0:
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

        if (
            fl_st_mv is not None
            and not endgame_uphill_unlock_mv
            and chosen_step >= 0
            and chosen_step != actor.tile
            and best_goal_enemy.morale != MORALE_FLEEING
            and best_goal_enemy.hp > 24
            and self._is_uphill_melee_trap(b, actor, chosen_step, fl_st_mv, (actor.ap - int(best_ap[chosen_step])) >= req_atk_ap_mv)
        ):
            return False
        if (
            hg_hold_mv >= 0.5
            and b.round <= 6
            and my_lvl_mv >= 2
            and chosen_step >= 0
            and int(b.levels[chosen_step]) < my_lvl_mv
            and (fl_st_mv is None or fl_st_mv["reg"] != "CRUSHING")
        ):
            return False
        if (
            no_drop_mv >= 0.5
            and has_near_melee_approaching
            and chosen_step >= 0
            and int(b.levels[chosen_step]) < my_lvl_mv
            and best_goal_enemy.morale != MORALE_FLEEING
            and (fl_st_mv is None or fl_st_mv["reg"] != "CRUSHING")
        ):
            return False
        if is_crit_wounded_1t_mv and chosen_step >= 0 and b.zoc_count_at(chosen_step, actor.side) >= 1 and best_goal_enemy.morale != MORALE_FLEEING:
            return False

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
            if vis_tiles_mv and chosen_step in vis_tiles_mv:
                return False
            if (
                no_lat_shuf_mv
                and b.tile_dist(chosen_step, best_goal_enemy.tile) >= cur_gd0
                and int(b.levels[chosen_step]) <= my_lvl_mv
                and b.zoc_count_at(chosen_step, actor.side) == 0
            ):
                return False
            b.move_actor_along_path(
                actor, chosen_step, int(best_ap[chosen_step]), int(best_fat[chosen_step]), int(best_steps[chosen_step])
            )
            return True
        return False

    def _try_roam(self, b: HeadlessBattle, actor: ActorState):
        """Faithful port of Vanilla `ai_roam.nut` (`Behavior.ID.Roam`) when 0 hostile units are currently visible."""
        if actor.is_rooted or b.zoc_count_at(actor.tile, actor.side) > 0:
            return False
        if any(e.alive and e.side != actor.side for e in b.actors):
            return False
        pub = b.get_public_hostile_info()
        if not pub["has_undiscovered"] and pub["fog_discovered"] <= 0:
            return False

        is_decisive_bro = actor.side == 0 and "perk.rf_decisive" in actor.perks
        has_p1_left = any(
            b.actors[q].alive and not b.actors[q].is_turn_done and not b.actors[q].wait_spent and q != actor.uid
            for q in b.turn_queue
        )
        if actor.prefer_wait and not actor.wait_spent and not is_decisive_bro and has_p1_left:
            return "WAIT"

        # 1. Investigate nearest uncleared last-seen tile of a previously spotted enemy if any;
        # 2. Otherwise advance along lane toward the opposite side of the map (`ai_roam`).
        goal_tile = -1
        obs_map = pub.get("obs_enemies", {})
        best_obs_d = 9999
        for oid in sorted(obs_map.keys()):
            rec = obs_map[oid]
            lst = int(rec.get("last_seen_tile", -1))
            if 0 <= lst < b.n_tiles and not rec.get("cleared_last_tile", False) and b.static_blocked[lst] == 0:
                d_lst = b.tile_dist(actor.tile, lst)
                if d_lst > 0 and d_lst < best_obs_d:
                    best_obs_d = d_lst
                    goal_tile = lst

        if goal_tile < 0:
            ally_xs = [int(b.pos_x[a.tile]) for a in b.actors if a.alive and a.side == actor.side]
            avg_ax = (sum(ally_xs) / float(len(ally_xs))) if ally_xs else float(b.pos_x[actor.tile])
            east_x = min(b.width - 3, int(round((b.width - 1) * 0.72)))
            west_x = max(2, (b.width - 1) - east_x)
            goal_x = east_x if avg_ax < (b.width - 1) * 0.5 else west_x
            goal_y = max(2, min(b.height - 3, int(round(0.70 * int(b.pos_y[actor.tile]) + 0.30 * ((b.height - 1) * 0.5)))))
            best_g_err = 999999
            for t in range(b.n_tiles):
                if b.static_blocked[t] != 0 or b.occ_actor[t] >= 0 or t == actor.tile:
                    continue
                err = abs(int(b.pos_x[t]) - goal_x) * 3 + abs(int(b.pos_y[t]) - goal_y) * 2 + (4 if b.bad_terrain[t] else 0)
                if err < best_g_err:
                    best_g_err = err
                    goal_tile = t

        if goal_tile < 0 or goal_tile == actor.tile:
            return False

        # Vanilla `ai_engage_melee` `WaitBeforeMoving` in Round-1 Fog: 2H 2-tile polearms yield Phase 1 to frontliners!
        if (
            actor.side == 0
            and not actor.is_summon
            and not actor.is_lich
            and actor.ideal_range == 2
            and actor.main is not None
            and actor.main.is_2h
            and not actor.is_armed_ranged
            and not actor.wait_spent
            and "perk.rf_decisive" not in actor.perks
            and any(b.actors[q].alive and not b.actors[q].is_turn_done and not b.actors[q].wait_spent and q != actor.uid for q in b.turn_queue)
        ):
            return "WAIT"

        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, actor.ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        _, path = find_approach_path_dijkstra(
            actor.tile, goal_tile, actor.side,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 4,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            b.dist_mat,
        )
        if len(path) == 0:
            return False

        # Advance along approach path: up to 4 steps for ranged or when allies occupy the first 2 steps
        # (matching Vanilla `Engage.Ranged` / `Engage.Melee` fog advance), otherwise <= 2 steps per slice.
        max_roam_steps = 4 if actor.is_armed_ranged else 2
        chosen_step = -1
        for p_tile in path:
            pt = int(p_tile)
            st_p = int(best_steps[pt])
            if int(best_ap[pt]) <= actor.ap and b.occ_actor[pt] < 0 and st_p <= max_roam_steps:
                if b.zoc_count_at(pt, actor.side) == 0:
                    chosen_step = pt
            elif st_p > max_roam_steps:
                if chosen_step >= 0:
                    break
                if int(best_ap[pt]) <= actor.ap and b.occ_actor[pt] < 0 and st_p <= 4 and b.zoc_count_at(pt, actor.side) == 0:
                    chosen_step = pt
                    break

        if chosen_step >= 0 and chosen_step != actor.tile:
            b.move_actor_along_path(
                actor, chosen_step, int(best_ap[chosen_step]), int(best_fat[chosen_step]), int(best_steps[chosen_step])
            )
            return True
        return False


class VanillaReforgedPolicy(VanillaBackboneMixin, VanillaEngagementMixin):
    """Faithful port of Vanilla v1.5.2.2 + Reforged 0.9.3 tactical AI."""

    def __init__(self):
        pass


_vanilla_backbone.VanillaReforgedPolicy = VanillaReforgedPolicy
