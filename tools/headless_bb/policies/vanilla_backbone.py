"""Vanilla v1.5.2.2 + Reforged 0.9.3 Tactical AI Backbone (Target Value, Utility and Faction Specials)."""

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

# Bound when VanillaReforgedPolicy and CrownJewelsAutopilotPolicy are defined (empty tuple safe for isinstance).
VanillaReforgedPolicy: object = ()
CrownJewelsAutopilotPolicy: object = ()


class VanillaBackboneMixin:
    """Target valuation, cost/ammo accounting, utility skills, faction specials, and main vanilla turn loop."""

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
        if not target.alive or target.is_non_combatant:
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
        if actor.uses_fatigue() and actor.fat + fat_c > actor.fat_max:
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
        if actor.is_rooted and actor.ap >= 4 and (not actor.uses_fatigue() or actor.fat + 15 <= actor.fat_max):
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
                actor.effects.discard("effects.web")
            return True

        # 2. SwitchToMelee when armed with ranged weapon & stuck in enemy ZoC (or out of ammo), OR Musical drummer with <=2 combat allies / in ZoC!
        holding_drum = actor.main is not None and "Musical" in actor.main.wep_types
        if holding_drum:
            combat_allies = sum(
                1 for u in b.actors
                if u.alive and not u.is_non_combatant and u.side == actor.side and u.uid != actor.uid and u.morale != MORALE_FLEEING
                and not ("Musical" in (u.main.wep_types if u.main is not None else ()))
            )
            if my_zoc > 0 or combat_allies <= 2:
                melee_idx = self._find_bag_melee_idx(actor)
                if melee_idx >= 0 and b.swap_bag_weapon(actor, melee_idx):
                    return True
        elif actor.is_armed_ranged and (my_zoc > 0 or not b.has_usable_ammo(actor)):
            # Exception: if Footwork is available and affordable, Vanilla ranged agent prefers Disengage first!
            if my_zoc > 0 and self._try_disengage(b, actor):
                return True
            melee_idx = self._find_bag_melee_idx(actor)
            if melee_idx >= 0 and b.swap_bag_weapon(actor, melee_idx):
                return True

        # 3. Reload Crossbow / Handgonne when safe (`my_zoc == 0`)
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

        # 4. Sergeant Rally / Hold Steady / Command & Multi-Camp Faction Specials
        if self._try_sergeant_skills(b, actor):
            return True
        if actor.side == 1 and self._try_enemy_faction_specials(b, actor, my_zoc):
            return True
        if actor.side == 0 and self._try_mirror_race_specials(b, actor, my_zoc):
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
                        if has_line_of_sight(actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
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
        still_drumming_v = (
            ("actives.drums_of_war" in actor.skills or "actives.barbarian_drum" in actor.skills)
            and actor.main is not None
            and "Musical" in actor.main.wep_types
        )
        if not actor.is_rooted and not still_drumming_v and not actor.is_non_combatant:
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
            if my_zoc == 0:
                rm = self._try_roam(b, actor)
                if rm:
                    return rm

        # 11. Recover if high fatigue & 9 AP left
        if actor.uses_fatigue() and actor.ap >= 9 and actor.fat >= actor.fat_max * 0.72:
            actor.ap = 0
            actor.fat = int(actor.fat * 0.5)
            return "END"

        # 12. Phase-1 `PreferWait` if still unused
        if not actor.wait_spent and actor.prefer_wait and actor.tiles_moved_this_turn == 0:
            return "WAIT"

        # 13. End-of-turn `actives.adrenaline` (`ai_adrenaline`: 1 AP, 20 Fat when engaged or at `d <= 2` vs faster foes!)
        if self._try_adrenaline_end_turn(b, actor, my_zoc):
            return True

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
                    exp_pri_hp = b.expected_damage_against(actor, f, pri_sk)[0] if pri_sk is not None else 0.0
                    if actor.side == 0 and not drops_h and (b.zoc_count_at(f.tile, f.side) > 0 or exp_pri_hp >= f.hp * 0.38):
                        continue
                    if drops_h or (is_hvt and pull_allies >= 2) or (("effects.shieldwall" in f.effects or "effects.spearwall" in f.effects) and pull_allies >= 3):
                        if b.trace_actions and b.round <= 4:
                            b.record_trace(actor, "skill", hk.id, f.tile)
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
                        exp_kb_hp = b.expected_damage_against(actor, f, pri_kb)[0] if pri_kb is not None else 20.0
                        emerg_self = actor.hp_pct <= 0.28 and adj_allies <= 1
                        r11_kb = (
                            getattr(self, "p", {}).get("g77_r11_cover_ally_shield_ctrl", 0.0) >= 0.5
                            and actor.has_shield
                            and my_zoc >= 2
                            and (f.cls in ("desert_devil", "executioner", "swordmaster", "orc_berserker") or "perk.dodge" in f.perks or "racial.champion" in f.effects)
                            and exp_kb_hp < f.hp * 0.55
                        )
                        if not drops_cliff and not (vip_peel and actor.has_shield and exp_kb_hp < f.hp * 0.70 and adj_allies <= 1) and not emerg_self and not r11_kb:
                            continue
                    if dist_f >= 2 and not (drops_cliff or peels_fragile):
                        continue
                    if drops_cliff or peels_fragile or emerg_self or pike_self_peel or (actor.side == 0 and r11_kb):
                        if b.trace_actions and b.round <= 4:
                            b.record_trace(actor, "skill", kb.id, f.tile)
                        self._consume_skill_cost_and_ammo(b, actor, kb)
                        b.execute_attack_hit(actor, f, kb, allow_diversion=False)
                        return True

        # 3. `actives.rf_pummel` (`ai_line_breaker`, `6 AP`, `50%` armor ignore + Stagger + Knockback + Step-In)
        pm = actor.skills.get("actives.rf_pummel")
        if pm is not None and not actor.is_rooted and my_zoc >= 1:
            ok, _, _ = self._can_afford(b, actor, pm)
            if ok and (actor.side == 1 or (not actor.uses_fatigue() or actor.fat_max - actor.fat >= pm.fat + 18)):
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
                if flee_cnt >= 1 or len(need) >= 1:
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", ral.id, actor.tile)
                    self._consume_skill_cost_and_ammo(b, actor, ral)
                    for a in need:
                        b.check_morale(a, 1, 20.0)
                    return True

        hs = actor.skills.get("actives.rf_hold_steady")
        if (
            hs is not None
            and actor.hold_steady_turns == 0
            and ("sergeant" in actor.agent_cls or actor.cls in ("rf_marshal", "rf_sergeant", "standard_bearer"))
            and (actor.side != 0 or b.zoc_count_at(actor.tile, actor.side) == 0)
        ):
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
                for t in b.get_usable_corpse_tiles():
                    if b.occ_actor[t] < 0 and b.static_blocked[t] == 0:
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
                    b.mark_aura_dirty()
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
                                        b.mark_pos_dirty()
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
                                            b.mark_pos_dirty()
                                            actor.tiles_moved_this_turn += 1
                                            b.refresh_auras()
                                            return True

        return self._try_mirror_race_specials(b, actor, my_zoc)

    def _try_mirror_race_specials(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """Race/troop-specific special behaviors (`barbarian_drum`, `fling_back`, Southern bombs & mortar) shared by Enemy & Mirror Side 0."""
        foes = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
        if not foes:
            return False

        # 6. Barbarian Drummer `actives.drums_of_war` (`Barbarian16`: -10 Fatigue to living allies when out of ZoC & holding Musical drum)
        drum_sk = actor.skills.get("actives.drums_of_war") or actor.skills.get("actives.barbarian_drum")
        if drum_sk is not None and actor.main is not None and "Musical" in actor.main.wep_types and my_zoc == 0 and b.round >= 2:
            ok, _, _ = self._can_afford(b, actor, drum_sk)
            if ok:
                fat_allies = [
                    u for u in b.actors
                    if u.alive and u.side == actor.side and u.uid != actor.uid and "undead" not in u.flags and u.fat >= 12
                ]
                if len(fat_allies) >= 2:
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", drum_sk.id, actor.tile)
                    self._consume_skill_cost_and_ammo(b, actor, drum_sk)
                    for u in fat_allies:
                        u.fat = max(0, u.fat - 10)
                    return True

        # 7. Unhold `actives.fling_back` (BB + Reforged `fling_back_skill.nut`: centered on Unhold, straight-rear then +/-1 side-rear, Unhold steps into vacated tile, +10 Fat, 10 base + drop dmg)
        fl_sk = actor.skills.get("actives.fling_back")
        if fl_sk is not None and my_zoc >= 1 and not actor.is_rooted:
            ok, _, _ = self._can_afford(b, actor, fl_sk)
            if ok:
                for d in range(6):
                    nb = b.neighbors[actor.tile, d]
                    if nb < 0 or b.occ_actor[nb] < 0 or abs(int(b.levels[nb]) - int(b.levels[actor.tile])) > 1:
                        continue
                    blk = b.actors[b.occ_actor[nb]]
                    if not blk.alive or blk.side == actor.side or blk.imm_kb or blk.is_rooted or "effects.indomitable" in blk.effects:
                        continue
                    if my_zoc < 2 and "effects.shieldwall" not in blk.effects and "effects.spearwall" not in blk.effects:
                        continue
                    dest_b = b.find_fling_back_dest(actor.tile, nb)
                    if dest_b >= 0:
                        if b.trace_actions and b.round <= 4:
                            b.record_trace(actor, "skill", fl_sk.id, nb)
                        self._consume_skill_cost_and_ammo(b, actor, fl_sk)
                        if b.execute_fling_back(actor, blk, fl_sk):
                            return True

        # 7b. Webknecht Spider `actives.web` (4 AP / 15 Fat, range 1: roots adjacent unrooted enemy with `effects.web`, 0.55x MDef!)
        web_sk = actor.skills.get("actives.web")
        if web_sk is not None and my_zoc >= 1:
            ok, _, _ = self._can_afford(b, actor, web_sk)
            if ok:
                web_tgts = [
                    f for f in foes
                    if b.tile_dist(actor.tile, f.tile) == 1
                    and abs(int(b.levels[actor.tile]) - int(b.levels[f.tile])) <= 1
                    and not f.is_rooted and not f.imm_root and "effects.web" not in f.effects
                ]
                if web_tgts:
                    bt = max(web_tgts, key=lambda f: f.effective_mdef() + (20.0 if f.has_shield else 0.0) + (15.0 if f.hp_pct > 0.5 else 0.0))
                    if b.trace_actions and b.round <= 4:
                        b.record_trace(actor, "skill", web_sk.id, bt.tile)
                    self._consume_skill_cost_and_ammo(b, actor, web_sk)
                    bt.effects.add("effects.web")
                    b.mark_pos_dirty()
                    return True

        # 8. Southern Assassin Bombs (`actives.throw_daze_bomb` / `actives.throw_fire_bomb`, `Southern18`)
        for b_id in ("actives.throw_daze_bomb", "actives.throw_fire_bomb"):
            b_sk = actor.skills.get(b_id)
            if b_sk is not None and b_sk.rem_uses != 0:
                ok, _, _ = self._can_afford(b, actor, b_sk)
                if ok:
                    best_bt = -1
                    best_bcnt = 1
                    for f in foes:
                        if 1 <= b.tile_dist(actor.tile, f.tile) <= max(3, b_sk.max_r):
                            ally_hit = any(
                                u.alive and u.side == actor.side and b.tile_dist(f.tile, u.tile) <= 1
                                for u in b.actors
                            )
                            if ally_hit:
                                continue
                            cnt = sum(1 for f2 in foes if b.tile_dist(f.tile, f2.tile) <= 1)
                            if cnt > best_bcnt:
                                best_bcnt = cnt
                                best_bt = f.tile
                    if best_bt >= 0:
                        if b.trace_actions and b.round <= 4:
                            b.record_trace(actor, "skill", b_sk.id, best_bt)
                        self._consume_skill_cost_and_ammo(b, actor, b_sk)
                        if b_sk.rem_uses > 0:
                            b_sk.rem_uses -= 1
                        else:
                            actor.skills.pop(b_id, None)
                        if b_id == "actives.throw_daze_bomb":
                            for f2 in foes:
                                if b.tile_dist(best_bt, f2.tile) <= 1:
                                    f2.daze_turns = max(f2.daze_turns, 2)
                        else:
                            b.hazard_turns[best_bt] = max(b.hazard_turns[best_bt], 2)
                            for d_f in range(6):
                                nbf = b.neighbors[best_bt, d_f]
                                if nbf >= 0:
                                    b.hazard_turns[nbf] = max(b.hazard_turns[nbf], 2)
                            for f2 in foes:
                                if b.tile_dist(best_bt, f2.tile) <= 1:
                                    if f2.body is not None and f2.body.cond > 0:
                                        f2.body.cond = max(0, f2.body.cond - b.rng.randint(15, 25))
                                    b._apply_direct_spell_hp(actor, f2, b.rng.randint(8, 15))
                        return True

        # 9. Southern Mortar (`actives.fire_mortar`, `Southern18`: fires every other round ONLY when a living unengaged Engineer is adjacent!)
        mor_sk = actor.skills.get("actives.fire_mortar")
        if mor_sk is not None and b.round >= 2 and (b.round % 2 == 0):
            has_eng = any(
                u.alive and u.side == actor.side and "engineer" in u.cls and u.uid != actor.uid
                and not u.is_stunned and u.morale != MORALE_FLEEING
                and b.tile_dist(actor.tile, u.tile) <= 1 and b.zoc_count_at(u.tile, u.side) == 0
                for u in b.actors
            )
            ok, _, _ = self._can_afford(b, actor, mor_sk)
            if has_eng and ok:
                best_mt = -1
                best_mcnt = 1
                for f in foes:
                    if b.tile_dist(actor.tile, f.tile) >= 3:
                        ally_m = any(u.alive and u.side == actor.side and b.tile_dist(f.tile, u.tile) <= 1 for u in b.actors)
                        if ally_m:
                            continue
                        cnt = sum(1 for f2 in foes if b.tile_dist(f.tile, f2.tile) <= 1)
                        if cnt > best_mcnt:
                            best_mcnt = cnt
                            best_mt = f.tile
                if best_mt >= 0:
                    self._consume_skill_cost_and_ammo(b, actor, mor_sk)
                    for f2 in list(foes):
                        if f2.alive and b.tile_dist(best_mt, f2.tile) <= 1:
                            if f2.body is not None and f2.body.cond > 0:
                                f2.body.cond = max(0, f2.body.cond - b.rng.randint(25, 45))
                            b._apply_direct_spell_hp(actor, f2, b.rng.randint(18, 32))
                            f2.daze_turns = max(f2.daze_turns, 2)
                    return True

        return False

    def _try_adrenaline_end_turn(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        """Reforged/Vanilla `ai_adrenaline`: cast `actives.adrenaline` (1 AP, 20 Fat) at end of turn to seize next-round Turn 1!"""
        adr_sk = actor.skills.get("actives.adrenaline")
        if adr_sk is None or "effects.adrenaline" in actor.effects or "undead" in actor.flags or actor.is_armed_ranged:
            return False
        ok, _, fat_c = self._can_afford(b, actor, adr_sk)
        if not ok:
            return False
        # Preserve enough stamina to actually swing next round (`>= 18` after +15 turn-start recovery -> `fat + fat_c <= fat_max - 12`)
        if actor.fat + fat_c > actor.fat_max - 12:
            return False
        foes = [e for e in b.actors if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING]
        if not foes:
            return False
        min_d = min(b.tile_dist(actor.tile, e.tile) for e in foes)
        if my_zoc == 0 and min_d > 2:
            return False
        my_next_init = actor.stat_initiative() - float(fat_c) + 15.0
        faster_threat = any(
            b.tile_dist(actor.tile, e.tile) <= 3
            and (e.effective_initiative() > my_next_init + 5.0 or "effects.adrenaline" in e.effects)
            for e in foes
        )
        if not faster_threat:
            return False
        if b.trace_actions and b.round <= 4:
            b.record_trace(actor, "skill", adr_sk.id, actor.tile)
        self._consume_skill_cost_and_ammo(b, actor, adr_sk)
        actor.effects.add("effects.adrenaline")
        return True

    def _try_rotation_rescue(self, b: HeadlessBattle, actor: ActorState, my_zoc: int) -> bool:
        rot = actor.skills.get("actives.rotation") or actor.skills.get("actives.barbarian_fury") or actor.skills.get("actives.rf_dynamic_duo_shuffle")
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
            b.mark_pos_dirty()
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
        if actor.uses_fatigue() and actor.fat + fat_c + fat_buf > actor.fat_max and s_dmg < 32:
            return False

        p_pol = getattr(b, "player_policy", None) if actor.side == 0 else None
        p_pol_p = getattr(p_pol, "p", {}) if isinstance(p_pol, CrownJewelsAutopilotPolicy) else {}
        self_p = getattr(self, "p", {})
        anc_brk = actor.side == 0 and p_pol_p.get("g63_s4_ancient_breaker", 0.0) >= 0.5
        anti_turtle_eg = False
        if actor.side == 0 and p_pol_p.get("eg_anti_turtle_split", 0.0) >= 0.5:
            act_e_cnt = sum(1 for x in b.actors if x.alive and x.side != actor.side and x.morale != MORALE_FLEEING)
            reg_ss = p_pol._assess_morale_regime(b)[0] if isinstance(p_pol, CrownJewelsAutopilotPolicy) else "EVEN"
            anti_turtle_eg = (act_e_cnt <= 4) or (reg_ss == "CRUSHING")
        # Gen 75 (`g75_endgame_anti_turtle` modes 2.0 / 4.0) + Gen 83 (`g83_endgame_chase`): strictly symmetric surgical Shieldwall crack when <=3..4 active enemies remain!
        at_m_ss = float(self_p.get("g75_endgame_anti_turtle", 0.0))
        g83_eg_ss = actor.side == 0 and p_pol_p.get("g83_endgame_chase", 0.0) >= 0.5 and not getattr(p_pol, "strict_frozen", False)
        g75_turtle_ss = False
        g83_turtle_ss = False
        if (1.5 <= at_m_ss < 2.5) or at_m_ss >= 3.5:
            act_e_cnt75 = sum(1 for x in b.actors if x.alive and x.side != actor.side and x.morale != MORALE_FLEEING)
            g75_turtle_ss = act_e_cnt75 <= 4
        if g83_eg_ss:
            pub_ss = b.get_public_hostile_info()
            if not pub_ss["has_undiscovered"]:
                act_e_ss = sum(1 for x in pub_ss["vis_enemies"] if x.morale != MORALE_FLEEING)
                act_p_ss = sum(
                    1 for al in b.actors
                    if al.alive and not al.is_non_combatant and al.side == actor.side and al.morale != MORALE_FLEEING
                )
                g83_turtle_ss = (
                    (act_e_ss <= 2 and act_p_ss >= act_e_ss + 1)
                    or (b.round >= 16 and act_e_ss <= 3 and act_p_ss >= act_e_ss)
                    or (b.round >= 20 and act_e_ss <= 4 and act_p_ss >= act_e_ss)
                )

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
                elif g75_turtle_ss and has_sw and to_hit <= 36 and eff_sd >= 16 and (sh_cond <= eff_sd * 3 or b.round >= 10):
                    sc = 96.0 + max(0, 50 - to_hit) * 1.0
                elif g83_turtle_ss and has_sw and to_hit <= 50 and eff_sd >= 12 and (sh_cond <= eff_sd * 4 or b.round >= 15):
                    sc = 98.0 + max(0, 55 - to_hit) * 1.0
                else:
                    continue
            elif smart_ev:
                # Reforged shields have 150-300 durability vs 26 shieldDmg: 1-hit shatter normally,
                # plus Gen 60 (`eg_anti_turtle_split`) 2-3 hit Axe/Hammer crack on endgame Shieldwall turtles (`to_hit <= 46`)!
                if s_dmg >= sh_cond and (has_sw or to_hit <= 64 or e.hp >= 45):
                    sc = 110.0 + (35.0 if has_sw else 0.0) + max(0, 70 - to_hit) * 0.8
                elif anti_turtle_eg and has_sw and to_hit <= 46 and s_dmg >= 24 and sh_cond <= s_dmg * 3:
                    sc = 95.0 + max(0, 55 - to_hit) * 0.9
                elif g75_turtle_ss and has_sw and to_hit <= 36 and eff_sd >= 16 and (sh_cond <= eff_sd * 3 or b.round >= 10):
                    sc = 96.0 + max(0, 50 - to_hit) * 1.0
                elif g83_turtle_ss and has_sw and to_hit <= 50 and eff_sd >= 12 and (sh_cond <= eff_sd * 4 or b.round >= 15):
                    sc = 98.0 + max(0, 55 - to_hit) * 1.0
                else:
                    continue
            else:
                # Vanilla baseline (plus `eg_anti_turtle_split` for summoned Axe/Hammer undead in endgame)
                if s_dmg >= 24 and s_dmg >= sh_cond and has_sw and to_hit <= 32:
                    sc = 75.0
                elif anti_turtle_eg and has_sw and to_hit <= 44 and s_dmg >= 24 and sh_cond <= s_dmg * 3:
                    sc = 70.0
                elif g75_turtle_ss and has_sw and to_hit <= 36 and eff_sd >= 16 and (sh_cond <= eff_sd * 3 or b.round >= 10):
                    sc = 88.0 + max(0, 50 - to_hit) * 0.9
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
        # Ranged / throwing specialists holding usable ranged ammo do not swap off their active ranged/throwing attack at `my_zoc == 0`
        # to unbag a net unless peeling an unengaged melee threat right next to Chief!
        block_ranged_unbag = False
        is_rng_or_throw = actor.is_armed_ranged or (actor.main is not None and actor.main.is_throw)
        if actor.side == 0 and is_rng_or_throw and my_zoc == 0 and b.has_usable_ammo(actor):
            chief_a = next((c for c in b.actors if c.alive and "isChief" in c.flags and c.side == 0), None)
            mentor_breach = chief_a is not None and any(
                e.alive and e.side != 0 and not e.is_armed_ranged and not e.is_rooted
                and b.zoc_count_at(e.tile, e.side) == 0 and b.tile_dist(chief_a.tile, e.tile) <= 2
                for e in b.actors
            )
            if not mentor_breach:
                block_ranged_unbag = True
                if actor.main is not None and actor.main.is_throw:
                    return False
        use_uni_net = actor.side == 0 and getattr(self, "p", {}).get("g62_universal_rollout", 0.0) >= 0.5
        use_nom_net = actor.side == 0 and getattr(self, "p", {}).get("g63_s4_nomad_tactics", 0.0) >= 0.5
        use_nom64 = actor.side == 0 and getattr(self, "p", {}).get("g64_nomad_sand_net_lock", 0.0) >= 0.5
        use_adr64 = actor.side == 0 and getattr(self, "p", {}).get("g64_anti_adrenaline_sync", 0.0) >= 0.5
        use_r09_net = actor.side == 0 and getattr(self, "p", {}).get("g77_r09_net_coverage_boost", 0.0) >= 0.5
        actor_is_distracted = "effects.distracted" in actor.effects or actor.distracted_turns > 0

        bag_net_idx = -1
        bag_swap_ap = 0 if ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks) else 4
        if net_sk is None and allow_bag_unbag and not block_ranged_unbag:
            for idx, bi in enumerate(actor.bag):
                if bi.id in ("tool.throwing_net", "tool.reinforced_throwing_net"):
                    bag_net_idx = idx
                    break
            if bag_net_idx < 0:
                return False
            is_2h_net_unbag = actor.main is not None and actor.main.is_2h
            # Reforged 0.9.3 hard constraint: Throw Net costs 5 AP (r <= 2) + bag swap AP!
            req_net_ap = (5 if use_r09_net else 4) + bag_swap_ap
            if is_2h_net_unbag:
                if not ((use_nom_net or use_adr64 or use_r09_net) and not actor.is_armed_ranged and actor.ap >= req_net_ap):
                    return False
            elif actor.off is not None or actor.ap < req_net_ap:
                return False
            avail_fat_n = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
            if avail_fat_n < 15:
                return False
        elif net_sk is None:
            return False
        else:
            ok, _, _ = self._can_afford(b, actor, net_sk)
            if not ok:
                return False

        net_min_r = net_sk.min_r if net_sk is not None else 1
        net_max_r = net_sk.max_r if net_sk is not None else 1
        is_2h_bag_only = (net_sk is None and actor.main is not None and actor.main.is_2h)
        best_t = None
        best_v = 0.0
        for e in b.actors:
            if not e.alive or e.side == actor.side or e.is_rooted or e.imm_root or e.base_body_reach >= 9 or e.morale == MORALE_FLEEING:
                continue
            dist = b.tile_dist(actor.tile, e.tile)
            if net_min_r <= dist <= net_max_r and abs(b.levels[e.tile] - b.levels[actor.tile]) <= 2:
                if is_2h_bag_only:
                    if not (
                        (b.zoc_count_at(e.tile, e.side) == 0 or use_r09_net)
                        and (
                            e.cls in ("desert_devil", "executioner", "nomad_leader", "rf_zombie_hero", "rf_zombie_hero_bodyguard", "swordmaster", "orc_berserker", "knight", "rf_knight_anointed", "unhold")
                            or "racial.champion" in e.effects
                            or (use_r09_net and ("perk.dodge" in e.perks or e.effective_mdef() >= 22))
                            or (use_adr64 and (e.cls == "barbarian_champion" or "effects.adrenaline" in e.effects))
                        )
                    ):
                        continue
                val = e.effective_mdef() * 1.6 + e.effective_msk() * 0.8 + (25.0 if "racial.champion" in e.effects else 0.0)
                if use_r09_net:
                    if e.cls in ("desert_devil", "executioner", "nomad_leader", "rf_zombie_hero", "rf_zombie_hero_bodyguard", "swordmaster", "orc_berserker", "barbarian_champion", "knight", "rf_knight_anointed", "unhold"):
                        val += 24.0
                    elif "perk.dodge" in e.perks or e.effective_mdef() >= 22:
                        val += 16.0
                if use_uni_net:
                    if "perk.dodge" in e.perks or e.cls in ("desert_devil", "executioner", "swordmaster", "orc_berserker", "rf_knight_anointed", "barbarian_champion"):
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
                if use_nom64 and actor_is_distracted:
                    # Sand-blinded unit (`-35%` weapon dmg): throwing net is 100%-hit & unaffected by damage penalty!
                    val += 16.0
                if use_adr64 and (e.cls == "barbarian_champion" or "effects.adrenaline" in e.effects):
                    val += 16.0
                net_thr = 52.0 if use_r09_net else 62.0
                if val > net_thr and val > best_v:
                    best_v = val
                    best_t = e
        if best_t is not None:
            if net_sk is None:
                if bag_net_idx < 0 or not b.swap_bag_weapon(actor, bag_net_idx):
                    return False
                net_sk = actor.skills.get("actives.throw_net")
                if net_sk is None or not self._can_afford(b, actor, net_sk)[0]:
                    return False
            if b.trace_actions and b.round <= 4:
                b.record_trace(actor, "skill", net_sk.id, best_t.tile)
            self._consume_skill_cost_and_ammo(b, actor, net_sk)
            actor.off = None
            actor.skills.pop("actives.throw_net", None)
            best_t.effects.add("effects.net")
            return True
        return False

    def _try_vanilla_defensive_stance(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        my_zoc: int,
        pre_attack: bool,
        skip_shieldwall: bool = False,
        skip_spearwall: bool = False,
    ) -> bool:
        # Shieldwall
        sw = None if skip_shieldwall else actor.skills.get("actives.shieldwall")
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
        spw = None if skip_spearwall else actor.skills.get("actives.spearwall")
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
