"""Pale Sovereign Mentor, Eternal Champion and Undead Scourge Tactical Policy Mixin."""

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


class NecroMentorMixin:
    """Companion pet unleash, Corpse Shot, Mentor summons, Curse, Corpse Explosion, Raise, Infuse and Flesh Reforge."""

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

        enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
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
        urgent_targets = []
        if self.use_gen82 and not emergency and "undead" not in actor.flags:
            for foe in active_enemies:
                if not b.is_visible_to_player(foe) or b.tile_dist(actor.tile, foe.tile) > 2:
                    continue
                if foe.cls in ("ghost", "rf_banshee"):
                    urgent_targets.append(foe)
                elif foe.cls == "orc_berserker" and not foe.is_turn_done and not foe.is_rooted:
                    if any(
                        ally.alive and ally.side == actor.side and not ally.has_shield and not ally.is_summon
                        and (ally.is_armed_ranged or ally.hp_pct <= 0.55)
                        and b.tile_dist(actor.tile, ally.tile) <= 2 and b.tile_dist(ally.tile, foe.tile) <= 2
                        for ally in b.actors
                    ):
                        urgent_targets.append(foe)
            emergency = bool(urgent_targets)
        # Exact parity with `autopilot.nut:7604`: `surround_need` requires owner already in melee (`my_zoc >= 1`) & frontline engaged;
        # `pet_allow_rear_flank` allows unleashing onto a safe rear/flank empty tile (`adj_foes == 0`, `adj_allies >= 1`) when front tiles are packed!
        surround_need = (not emergency) and b.round >= 2 and my_zoc >= 1 and engaged_bros >= 1
        safe_cleanup = (fleeing_cnt >= 2 and fleeing_cnt >= len(active_enemies)) or (b.round >= 5 and 0 < len(active_enemies) <= 5 and engaged_bros >= 1)

        # Gen 77 (#8 `g77_r08_pet_late_cleanup_hold`): Hold non-summon companion beasts out of R2 meatgrinder
        # in large camps (>=8 active foes, R<=4) unless emergency, unleashing instead for mid/late cleanup or exposed caster/Necro pursuit!
        if self.p.get("g77_r08_pet_late_cleanup_hold", 0.0) >= 0.5 and not emergency:
            exposed_caster = any(
                b.is_visible_to_player(e)
                and (
                    e.cls in ("necromancer", "goblin_shaman", "goblin_overseer", "skeleton_priest", "desert_stalker", "master_archer")
                    or "actives.raise_undead" in e.skills
                    or "actives.horror" in e.skills
                    or "actives.miasma" in e.skills
                )
                and b.tile_dist(actor.tile, e.tile) <= 7
                for e in active_enemies
            )
            late_window = (b.round >= 5 and len(active_enemies) <= 9 and engaged_bros >= 1) or (b.round >= 6 and exposed_caster)
            if len(active_enemies) >= 8 and b.round <= 4:
                surround_need = False
            if late_window:
                safe_cleanup = True

        if self.p.get("g63_s7_pet_hold", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5 and not emergency:
            fl_pet = self._assess_frontline_state(b)
            if fl_pet["hold_line"] or (fl_pet["engaged_bros"] == 0 and fl_pet["front_min_dist"] > 2 and not safe_cleanup):
                return False

        if not (emergency or surround_need or safe_cleanup):
            return False

        best_t = -1
        best_sc = -9999.0
        has_adj_foe_open = any(
            b.neighbors[actor.tile, d] >= 0
            and b.occ_actor[b.neighbors[actor.tile, d]] < 0
            and b.static_blocked[b.neighbors[actor.tile, d]] == 0
            and abs(b.levels[b.neighbors[actor.tile, d]] - b.levels[actor.tile]) <= 1
            and any(
                b.neighbors[b.neighbors[actor.tile, d], d2] >= 0
                and b.occ_actor[b.neighbors[b.neighbors[actor.tile, d], d2]] >= 0
                and b.actors[b.occ_actor[b.neighbors[b.neighbors[actor.tile, d], d2]]].side != actor.side
                for d2 in range(6)
            )
            for d in range(6)
        )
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
            if surround_need and not emergency and adj_foes == 0 and not (allow_rear and adj_allies >= 1):
                continue
            min_ed = min(b.tile_dist(nb, e.tile) for e in enemies)
            sc = 20.0 + min(3, adj_allies) * 6.0 + (28.0 if adj_foes == 1 else (14.0 if adj_foes == 2 else -min_ed * 4.0))
            if urgent_targets:
                if adj_foes >= 3 or not any(
                    b.tile_dist(nb, e.tile) == 1 and abs(b.levels[nb] - b.levels[e.tile]) <= 1 for e in urgent_targets
                ):
                    continue
                sc += 40.0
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
        if actor.uses_fatigue() and (actor.fat > actor.fat_max * 0.55 or (actor.fat_max - actor.fat) < cs.fat + 14):
            return False
        ok, _, _ = self._can_afford(b, actor, cs)
        if not ok:
            return False

        enemies = [
            e for e in b.actors
            if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING and b.is_visible_to_player(e)
        ]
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

        corpse_tiles = b.get_usable_corpse_tiles()
        min_clump = int(round(self.p["cshot_min_cluster"]))
        cval_split = self.p.get("g62_corpse_val_split", 0.0) >= 0.5
        anc_breach64 = self.p.get("g64_ancient_pike_ce_breach", 0.0) >= 0.5
        skel_maj_cs = anc_breach64 and sum(1 for fe in enemies if "skeleton" in fe.flags) * 2 >= len(enemies) and not any("actives.raise_undead" in fe.skills for fe in enemies)
        alive_undead_cs = sum(1 for u in b.actors if u.alive and u.side == 0 and u.faction == 2 and "undead" in u.flags) if (cval_split or skel_maj_cs) else 99
        pale_shot_cnt = sum(1 for ct in corpse_tiles if int(b.corpse_actor[ct]) == -2) if cval_split else 0
        is_polearm_cs = (not actor.has_shield) and actor.ideal_range >= 2
        can_melee_now = (
            (not actor.has_shield)
            and (not is_polearm_cs)
            and my_nearest == 3
            and actor.ap >= 8
        )

        best_e = None
        best_sc = 0.0
        for e in enemies:
            d = b.tile_dist(actor.tile, e.tile)
            if d < 1 or d > cs.max_r or b.has_usable_corpse(e.tile, allow_guard=True):
                continue
            if not has_line_of_sight(actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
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
            skel_sw_near = sum(1 for fe in enemies if b.tile_dist(e.tile, fe.tile) <= 1 and "skeleton" in fe.flags and fe.has_shield) if skel_maj_cs else 0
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
        enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side]
        if not enemies:
            return False
        active_enemies = [e for e in enemies if e.morale != MORALE_FLEEING] or enemies

        # Emergency disengage if Chief is in enemy ZoC!
        if is_chief and my_zoc > 0:
            if self._try_disengage(b, actor):
                return True

        # Mentor `backline_kite` (`bgp_autopilot_frontline.nut:403-442`): evaluate candidate retreat tile & Squirrel-equivalent score
        # (`20.0` UrgentHigh = 2600/130, `19.6` lowHpSniper = 2550/130, `13.46` deepVolleyZone = 1750/130) so it competes cleanly
        # against `unleash_companion` (~30+) and free crisis summons (~28-31) instead of unconditionally overriding them!
        kite_cand = None
        if (
            is_chief
            and b.round >= 2
            and my_zoc == 0
            and not actor.is_rooted
            and actor.tiles_moved_this_turn == 0
            and actor.ap >= 6
            and (b.lich_deployed or b.oath != 1)
        ):
            vis_act_e = [e for e in active_enemies if b.is_visible_to_player(e)]
            e_shooters = [e for e in vis_act_e if e.is_armed_ranged and b.has_usable_ammo(e)]
            e_proj_m = len(e_shooters) * 2.0
            cur_arch = min((b.tile_dist(actor.tile, e.tile) for e in e_shooters), default=99)
            live_back_threats = [
                e for e in vis_act_e
                if not e.is_armed_ranged and not e.is_stunned
                and (e.ideal_range >= 2 or (not e.is_rooted and (b.zoc_count_at(e.tile, e.side) == 0 or "actives.footwork" in e.skills)))
            ]
            cur_melee = min((b.tile_dist(actor.tile, e.tile) for e in live_back_threats), default=99)
            sniper_r_cov = 8 if e_proj_m >= 5.0 else 7
            near_shooters = [e_s for e_s in e_shooters if b.tile_dist(actor.tile, e_s.tile) <= sniper_r_cov]
            if not near_shooters:
                has_adj_cover = True
            else:
                covered_sh = sum(
                    1 for e_s in near_shooters
                    if any(
                        b.neighbors[actor.tile, dc] >= 0
                        and b.occ_actor[b.neighbors[actor.tile, dc]] >= 0
                        and b.actors[b.occ_actor[b.neighbors[actor.tile, dc]]].side == 0
                        and b.tile_dist(b.neighbors[actor.tile, dc], e_s.tile) < b.tile_dist(actor.tile, e_s.tile)
                        for dc in range(6)
                    )
                )
                has_adj_cover = covered_sh * 4 >= len(near_shooters) * 3
            use_ev_focus = self.p.get("g65_elite_volley_focus", 0.0) >= 0.5
            is_gob_poisoned = actor.goblin_poison_turns > 0 or "effects.goblin_poison" in actor.effects
            low_hp_sniper = (
                use_ev_focus
                and (actor.hp_pct < (0.62 if b.oath == 1 else 0.72) or (is_gob_poisoned and actor.hp_pct < 0.82))
                and e_proj_m >= (6.0 if b.oath == 1 else 2.0)
                and cur_arch <= (9 if e_proj_m >= 8.0 else 7)
            )
            cover_sat_kite = (
                use_ev_focus
                and b.oath != 1
                and (
                    (e_proj_m >= 10.0 and cur_arch <= 7 and not has_adj_cover)
                    or (e_proj_m >= 6.0 and cur_arch <= 5)
                )
            )
            deep_volley = (
                low_hp_sniper
                or cover_sat_kite
                or (
                    (b.oath == 2 or b.round == 2)
                    and (b.zombie_free_left + b.skel_free_left) <= (2 if b.round == 2 else 1)
                    and (
                        (e_proj_m >= 10.0 and cur_arch <= 8 and b.round <= 3 and not has_adj_cover)
                        or (e_proj_m >= 5.0 and cur_arch <= 7 and not has_adj_cover and b.round <= 3)
                    )
                )
            )
            urgent_melee = cur_melee == 1 or (cur_melee == 2 and (actor.hp_pct <= 0.68 or sum(1 for e in live_back_threats if b.tile_dist(actor.tile, e.tile) <= 2 and b.zoc_count_at(e.tile, e.side) == 0) >= 1))
            if urgent_melee or deep_volley:
                avail_fat_k = max(0, actor.fat_max - actor.fat)
                max_k_ap = min(4, actor.ap - 4)
                best_ap_k, best_fat_k, best_st_k, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, max_k_ap, avail_fat_k,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_kt = -1
                best_ksc = 0.0
                for tk in range(b.n_tiles):
                    if tk == actor.tile or int(best_ap_k[tk]) > max_k_ap or int(best_st_k[tk]) > 2 or b.bad_terrain[tk] or b.hazard_turns[tk] > 0:
                        continue
                    if b.zoc_count_at(tk, 0) > 0:
                        continue
                    new_m = min((b.tile_dist(tk, e.tile) for e in vis_act_e if not e.is_armed_ranged and not e.is_stunned), default=99)
                    new_a = min((b.tile_dist(tk, e.tile) for e in e_shooters), default=99)
                    if urgent_melee and new_m <= cur_melee:
                        continue
                    if not urgent_melee and new_a <= cur_arch:
                        continue
                    if new_m < 3 and cur_melee >= 3:
                        continue
                    ksc = (new_m - cur_melee) * 10.0 + (new_a - cur_arch) * 8.0 + int(b.levels[tk]) * 3.0 - int(best_ap_k[tk]) * 0.8
                    if ksc > best_ksc:
                        best_ksc = ksc
                        best_kt = tk
                if best_kt >= 0:
                    kite_prio = 20.0 if urgent_melee else (19.6 if low_hp_sniper else 13.46)
                    kite_cand = (kite_prio, best_kt, int(best_ap_k[best_kt]), int(best_fat_k[best_kt]), int(best_st_k[best_kt]))

        # Optional Mentor 1-tile safe forward step toward Frontline Threat Hotspot BEFORE summoning (`mentor_pre_summon_step` or Gen 77 #7):
        r07_mentor = self.p.get("g77_r07_mentor_r1_dblsum_necro_focus", 0.0) >= 0.5
        if (
            is_chief
            and (self.p.get("mentor_pre_summon_step", 0.0) >= 0.5 or (r07_mentor and b.round == 1))
            and my_zoc == 0
            and not actor.is_rooted
            and actor.ap >= actor.ap_max
            and actor.tiles_moved_this_turn == 0
            and actor.hp_pct >= 0.80
        ):
            unl_chk = actor.skills.get("actives.unleash_companion")
            r10_defer_chk = (
                self.p.get("g77_r10_anti_ranged_staggered_open", 0.0) >= 0.5
                and b.round == 1
                and (b.zombie_free_left + b.skel_free_left) >= 2
                and sum(1 for e_s in active_enemies if b.is_visible_to_player(e_s) and e_s.is_armed_ranged and b.has_usable_ammo(e_s)) >= 3
            )
            need_unl = unl_chk is not None and not b.lich_deployed and not r10_defer_chk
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
                        r07_safe_shoot = (
                            r07_mentor
                            and b.round == 1
                            and sum(1 for e_s in active_enemies if b.is_visible_to_player(e_s) and e_s.is_armed_ranged and b.has_usable_ammo(e_s)) <= 2
                            and cur_hd >= 5
                        )
                        if (not fwd_empty and cur_hd >= 4) or (is_hilly_map and not has_orc_chargers and cur_hd >= 6) or (r07_safe_shoot and not has_orc_chargers):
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
        # Gen 77 (#10 `g77_r10_anti_ranged_staggered_open`): Against heavy-ranged camps (>=3 visible shooters), defer Lich King unleash on R1
        # so Mentor opens with double free summons screening the R1 volley, then unleashes Lich King in R2 with immediate Possess+Infusion!
        r10_stagger = self.p.get("g77_r10_anti_ranged_staggered_open", 0.0) >= 0.5
        heavy_ranged_open = (
            r10_stagger
            and b.round == 1
            and my_zoc == 0
            and (b.zombie_free_left + b.skel_free_left) >= 2
            and sum(1 for e_s in active_enemies if b.is_visible_to_player(e_s) and e_s.is_armed_ranged and b.has_usable_ammo(e_s)) >= 3
        )
        unl = actor.skills.get("actives.unleash_companion")
        if is_chief and unl is not None and not b.lich_deployed and not heavy_ranged_open:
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
        corpse_tiles = b.get_usable_corpse_tiles()
        live_melee_crisis = [
            e for e in active_enemies
            if not e.is_armed_ranged and not e.is_stunned
            and (e.ideal_range >= 2 or (not e.is_rooted and (b.zoc_count_at(e.tile, e.side) == 0 or "actives.footwork" in e.skills)))
        ]
        min_melee_d = min(
            (b.tile_dist(actor.tile, e.tile) for e in live_melee_crisis),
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
                if (r07_mentor or heavy_ranged_open) and b.round == 1 and tot_free >= 2:
                    sc += 3.5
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
                        p_ap_c = actor.skills["actives.possess_undead"].ap if need_p else 0
                        i_ap_c = actor.skills["actives.bgp_necro_infusion"].ap if need_i else 0
                        r_ap_c = actor.skills["actives.bgp_necro_flesh_reforge"].ap if need_r else 0
                        need_ap = p_ap_c + i_ap_c + r_ap_c
                        if need_ap > 0 and actor.ap >= need_ap and (actor.ap - s_sk.ap) < need_ap:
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
                curse_cand_tiles = sorted(
                    {
                        nb
                        for e in active_enemies
                        for nb in ([e.tile] + [int(b.neighbors[e.tile, d_nb]) for d_nb in range(6) if b.neighbors[e.tile, d_nb] >= 0])
                    }
                )
                for t in curse_cand_tiles:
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
                    anc_breach64 = self.p.get("g64_ancient_pike_ce_breach", 0.0) >= 0.5 and skel_maj_ce and not enemy_necros_all
                    anc_ce_ok = (self.p.get("g63_s4_ancient_breaker", 0.0) >= 0.5 or anc_breach64) and skel_maj_ce and not enemy_necros_all and alive_undead >= 5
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
                    min_combo_cu = max(4, min_cu_hits)
                    if combo_ready and hits >= min_combo_cu:
                        sc = min(17.8, val + 6.5 + min(2.4, max(0, hits - 4) * 0.9) + (0.5 if eng_hits >= 2 else 0.0))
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
        skel_maj_all = sum(1 for e in active_enemies if "skeleton" in e.flags) * 2 >= len(active_enemies) and not enemy_necros_all
        anc_ce_64 = self.p.get("g64_ancient_pike_ce_breach", 0.0) >= 0.5 and skel_maj_all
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
                    skel_sw_h = 0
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
                            if "skeleton" in e.flags and e.has_shield:
                                skel_sw_h += 1
                            val += 1.1 + min(1.8, (blunt + cut * 0.45) / 35.0)
                            if e.hp <= blunt * 0.65:
                                val += 1.6
                                lethal_h += 1
                    if hits < 2 and lethal_h == 0:
                        continue
                    if necro_hills and morale_h == 0 and enemy_necros_all and alive_undead < 6 and hits < 5 and lethal_h < 2:
                        # Against `Necro18` while our undead screen is still building (<6), raise/steal corpses first!
                        continue
                    anc_phalanx_blast = (
                        anc_ce_64
                        and morale_h == 0
                        and alive_undead >= 5
                        and hits >= 4
                        and cursed_h >= 2
                        and skel_sw_h >= 2
                    )
                    if anc_phalanx_blast:
                        val += 2.6 + 0.25 * min(3, skel_sw_h)
                    elif (
                        morale_h == 0
                        and not enemy_necros_all
                        and skel_maj_all
                        and self.p.get("g63_s4_ancient_breaker", 0.0) >= 0.5
                        and hits >= 4
                        and alive_undead >= 5
                        and (cursed_h >= 2 or len(corpse_tiles) >= 3 or hits >= 5 or lethal_h >= 1)
                    ):
                        val += 2.4 if (hits >= 5 or cursed_h >= 2) else 1.4
                    cursed_combo = (
                        anc_phalanx_blast
                        or (hits >= high_ce_hits and cursed_h >= 2 and (alive_undead >= 5 or len(corpse_tiles) >= 4 or lethal_h >= 2))
                    )
                    if lethal_h == 0 and alive_undead < 5 and len(corpse_tiles) <= 2 and not cursed_combo:
                        continue
                    if my_zoc > 0 and alive_undead < 6 and lethal_h == 0 and not anc_phalanx_blast:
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
                            # Empty `PaleShot` corpse has 0 shrapnel and ALWAYS raises a 100%-HP + 41/41 Ironclad Zombie (even on Ancient15)!
                            sc *= 0.42
                        elif not is_pale_shot_c and c_arm >= 140 and hits >= 4 and armored_h >= 1:
                            sc += min(1.5, cut / 32.0)
                    if sc > best_score:
                        best_score = sc
                        best_act = ("ce", ce_sk, ct, None)

        # Action D: Champion Possess Undead (`actives.possess_undead`, Doctrine 3!)
        r03_swing = self.p.get("g77_r03_infuse_swing_thresh", 0.0) >= 0.5
        pos_sk = actor.skills.get("actives.possess_undead")
        any_possessed = any(u.alive and u.side == 0 and u.possessed_turns > 0 for u in b.actors)
        if pos_sk is not None and not any_possessed:
            ok, _, _ = self._can_afford(b, actor, pos_sk)
            if ok:
                if b.lich_uid >= 0 and b.actors[b.lich_uid].alive:
                    lich = b.actors[b.lich_uid]
                    sc = 13.2
                    if r07_mentor and enemy_necros_all and any(b.tile_dist(lich.tile, en.tile) <= 4 for en in enemy_necros_all):
                        sc += 3.2
                    if r10_stagger and b.round == 2:
                        sc += 2.2
                    if sc > best_score:
                        best_score = sc
                        best_act = ("possess", pos_sk, lich.tile, lich)
                elif b.round > 2:
                    for u in b.actors:
                        if u.alive and u.side == 0 and "undead" in u.flags and u.uid != actor.uid and u.possessed_turns == 0:
                            ed = min(b.tile_dist(u.tile, e.tile) for e in active_enemies)
                            sc = (6.4 if ed <= 1 else (5.2 if ed <= 3 else 3.3)) + min(1.0, u.effective_msk() / 100.0)
                            if r03_swing and u.faction == 1 and not u.has_shield and ed <= 1:
                                sc += 3.2
                            if r07_mentor and enemy_necros_all and any(b.tile_dist(u.tile, en.tile) <= 4 for en in enemy_necros_all):
                                sc += 3.2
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
                    # Gen 77 (#3 `g77_r03_infuse_swing_thresh`): Integer swing-count arithmetic for single Nether Vigor (+4 AP) vs Possess Undead
                    if r03_swing and sc > 0.0 and not u.is_lich and u.infusion_turns == 0:
                        pri_u = self._best_primary_attack_skill(u)
                        atk_ap_u = max(1, pri_u.ap if pri_u is not None else (6 if (u.main is not None and u.main.is_2h) else 4))
                        cur_ap_u = u.ap if not u.is_turn_done else u.ap_max
                        adds_swing = ((cur_ap_u + 4) // atk_ap_u) > (cur_ap_u // atk_ap_u)
                        unlocks_step_hit = (ed >= 2 and (cur_ap_u + 4) >= (atk_ap_u + 2) and cur_ap_u < (atk_ap_u + 2))
                        if not adds_swing and not unlocks_step_hit and u.possessed_turns == 0 and u.hp_pct >= 0.55:
                            sc -= 3.0
                    # Gen 77 (#7 / #10): Concentrate double-buff on spearhead pushing enemy Necromancer or R2 Lich King
                    if sc > 0.0:
                        if r07_mentor and enemy_necros_all and any(b.tile_dist(u.tile, en.tile) <= 4 for en in enemy_necros_all):
                            sc += 2.8
                        if r10_stagger and u.is_lich and b.round == 2:
                            sc += 2.0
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
                if anc_ce_64 and ce_sk is not None and alive_undead >= 5 and not enemy_necros and shutdown_b == 0.0 and screen_b == 0.0 and b.tile_dist(actor.tile, ct) <= 6:
                    near_skel_e = sum(1 for e in active_enemies if "skeleton" in e.flags and b.tile_dist(ct, e.tile) <= 1)
                    near_cursed_sk = sum(1 for e in active_enemies if "skeleton" in e.flags and e.curse_turns > 0 and b.tile_dist(ct, e.tile) <= 1)
                    if near_skel_e >= 3 and near_cursed_sk >= 2:
                        # Gen 64: Preserve cursed 3+ Ancient15 skeleton phalanx corpse for immediate Corpse Explosion!
                        sc -= 2.6
                elif cval_split and ce_sk is not None and not is_pale_shot_c and b.corpse_armor[ct] >= 135 and alive_undead >= 4 and not enemy_necros and shutdown_b == 0.0 and screen_b == 0.0:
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
                # Gen 77 (#7): Prioritize raising corpses closest to visible enemy Necromancer when spearhead breaks center
                if r07_mentor and enemy_necros_all:
                    min_en_d = min(b.tile_dist(ct, en.tile) for en in enemy_necros_all)
                    if min_en_d <= 3:
                        sc += 3.2 - 0.5 * min_en_d
                # Gen 77 (#12b `g77_r12_xbow_jav_swap_hq_raise`): Prioritize raising fallen high-armor allies/elites!
                if self.p.get("g77_r12_xbow_jav_swap_hq_raise", 0.0) >= 0.5:
                    c_uid_q = int(b.corpse_actor[ct])
                    src_q = b.actors[c_uid_q] if c_uid_q >= 0 else None
                    if src_q is not None and src_q.side == 0 and src_q.faction == 1 and src_q.body_armor_max >= 120:
                        sc += 2.6
                    elif b.corpse_armor[ct] >= 140 or b.corpse_max_hp[ct] >= 125:
                        sc += 1.6
                if sc > best_score:
                    best_score = sc
                    best_act = ("raise", r_sk, ct, None)

        # Action G2: Pale Soul Chain (`actives.pale_soul_chain`) & Pale Soul Bind (`actives.pale_soul_bind`)
        sc_sk = actor.skills.get("actives.pale_soul_chain")
        if sc_sk is not None and b.soul_chain_marked_uid < 0 and self._can_afford(b, actor, sc_sk)[0]:
            for e in active_enemies:
                if b.tile_dist(actor.tile, e.tile) <= max(6, sc_sk.max_r) and e.hp * 100 <= e.hp_max * 50:
                    if "racial.champion" in e.effects or e.hp_max >= 120 or e.body_armor_max >= 160:
                        sc_v = 11.4 + (1.5 if "racial.champion" in e.effects else 0.0)
                        if sc_v > best_score:
                            best_score = sc_v
                            best_act = ("soul_chain", sc_sk, e.tile, e)
        sb_sk = actor.skills.get("actives.pale_soul_bind")
        if sb_sk is not None and not b.soul_bind_used and corpse_tiles and self._can_afford(b, actor, sb_sk)[0]:
            for ct in corpse_tiles:
                if b.occ_actor[ct] >= 0 or b.static_blocked[ct] != 0:
                    continue
                du = int(b.corpse_actor[ct])
                da = b.actors[du] if 0 <= du < len(b.actors) else None
                if da is not None and "undead" in da.flags and (da.hp_max >= 110 or da.body_armor_max >= 140 or "racial.champion" in da.effects):
                    sb_v = 13.6 + (1.5 if "racial.champion" in da.effects else 0.0)
                    if sb_v > best_score:
                        best_score = sb_v
                        best_act = ("soul_bind", sb_sk, ct, None)

        # Action H: Weaken (`actives.pale_weaken`, Locked Doctrine 4: preserve crippled blockers unless same-turn Raise!)
        wk = actor.skills.get("actives.pale_weaken")
        if wk is not None and actor.weaken_cast_round != b.round:
            ok, _, _ = self._can_afford(b, actor, wk)
            if ok:
                r_sk = actor.skills.get("actives.bgp_necro_raise")
                is_scourge_wk = wk.scourge
                for e in enemies:
                    d = b.tile_dist(actor.tile, e.tile)
                    if not b.can_target_weaken(actor, e, wk):
                        continue
                    val = 2.2 + (0.0 if e.weaken_turns > 0 else 0.8)
                    wk_p_m = float(self.p.get("g75_mentor_weaken_prio", 0.0))
                    if wk_p_m >= 0.5 and e.morale != MORALE_FLEEING:
                        if wk_p_m < 2.5:
                            if "effects.shieldwall" in e.effects:
                                val += 1.6 + (1.5 if (wk_p_m >= 1.5 and len(active_enemies) <= 4) else 0.0)
                            if b.zoc_count_at(e.tile, e.side) > 0:
                                val += 1.2
                            if 20 < e.hp <= 36:
                                val += 1.0
                        else:
                            # Modes 3.0 / 4.0: Strictly preserve Scourge Corpse-Explosion cluster targeting (`is_scourge_wk`)!
                            if not is_scourge_wk:
                                if "effects.shieldwall" in e.effects:
                                    val += 1.6 + (1.5 if len(active_enemies) <= 4 else 0.0)
                                if b.zoc_count_at(e.tile, e.side) > 0:
                                    val += 0.6 if wk_p_m >= 3.5 else 1.2
                                if 20 < e.hp <= 36:
                                    val += 1.0
                            elif len(active_enemies) <= 4 and "effects.shieldwall" in e.effects:
                                val += 1.8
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
                            nom_lock64 = self.p.get("g64_nomad_sand_net_lock", 0.0) >= 0.5 and (not is_scourge_wk or alive_undead >= 6 or len(corpse_tiles) == 0)
                            val += 4.5 if nom_lock64 else (3.8 if use_nom_wk else 3.2)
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
                    # Gen 77 (#2 `g77_r02_weaken_ghost_mentor_rec`): Precision `pale_weaken` targeting —
                    # rf_banshee Champion = absolute top kill target, ordinary ghost = high priority, suppress waste on ordinary non-ghost foes!
                    if self.p.get("g77_r02_weaken_ghost_mentor_rec", 0.0) >= 0.5:
                        is_banshee_champ = (e.cls == "rf_banshee" and "racial.champion" in e.effects)
                        is_any_ghost = (e.cls in ("ghost", "rf_banshee") or "ghost" in e.flags or "actives.ghastly_touch" in e.skills)
                        is_enemy_caster = ("actives.raise_undead" in e.skills or "actives.horror" in e.skills or "actives.miasma" in e.skills)
                        if is_banshee_champ:
                            tot_w = max(tot_w, 18.2)
                        elif is_any_ghost:
                            tot_w = max(tot_w, 15.8 if e.hp <= 20 else 14.2)
                        elif not is_enemy_caster and lethal < 9.0 and "racial.champion" not in e.effects:
                            tot_w = min(5.5, tot_w * 0.35)
                    if tot_w > best_score:
                        best_score = tot_w
                        best_act = ("weaken", wk, e.tile, e)

        # Execute winning Necro/Scourge/Champion action (or higher-priority Mentor backline_kite)!
        if kite_cand is not None and kite_cand[0] > best_score:
            _, best_kt, k_ap, k_fat, k_st = kite_cand
            b.move_actor_along_path(actor, best_kt, k_ap, k_fat, k_st)
            return True

        # Gen 77 (#2 `g77_r02_weaken_ghost_mentor_rec`): Mentor proactive Fatigue-bank Recover at >=75% fat when safe,
        # trading 1 turn for a 3-4x Raise Dead burst next round (even if non-urgent corpses exist, unless Banshee/Ghost crisis)!
        if (
            self.p.get("g77_r02_weaken_ghost_mentor_rec", 0.0) >= 0.5
            and is_chief
            and my_zoc == 0
            and not any_crisis
            and b.can_use_recover(actor)
            and actor.fat >= actor.fat_max * 0.75
            and len(active_enemies) >= 3
            and alive_undead >= 4
            and (best_act is None or best_score < 14.0)
        ):
            if b.execute_recover(actor):
                return True

        # Gen 75 (`g75_zero_action_recover` >= 1.5): Safe fatigue-locked Mentor recovers instead of burning turn on non-lethal filler `weaken`!
        zar_cm = float(self.p.get("g75_zero_action_recover", 0.0))
        if (
            zar_cm >= 1.5
            and is_chief
            and my_zoc == 0
            and not any_crisis
            and actor.ap >= actor.ap_max
            and actor.tiles_moved_this_turn == 0
            and not actor.used_skill_this_turn
            and "actives.recover" in actor.skills
            and actor.uses_fatigue()
            and actor.fat >= actor.fat_max * (0.68 if (2.5 <= zar_cm < 3.5) else 0.72)
            and len(active_enemies) >= 2
        ):
            rec_ok = (best_act is None) or (best_act[0] == "weaken" and best_score < (11.0 if (2.5 <= zar_cm < 3.5) else 10.5))
            if rec_ok and b.execute_recover(actor):
                return True

        if best_act is not None and best_score > 1.5:
            # Gen 70 (P3): Pre-first-spell safe forward push to maximize 4-tile Grandmaster pulse coverage
            if self.p.get("g70_mentor_grandmaster_aura_push", 0.0) >= 0.5:
                if self._try_pre_spell_grandmaster_push(b, actor, best_act, active_enemies, my_zoc, any_crisis):
                    return True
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
            elif kind == "soul_chain":
                b.cast_pale_soul_chain(actor, sk_use, tgt_ent)
            elif kind == "soul_bind":
                b.cast_pale_soul_bind(actor, sk_use, tgt_tile)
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
                need_advance = (not need_retreat) and actor.ap >= actor.ap_max and min_ed >= 6 and (
                    (actor.hp_pct >= 0.80 and (len(active_enemies) >= 4 or len(enemy_xbow_aimers) == 0))
                    or (len(active_enemies) <= (5 if ((melt_v2 and b.round >= 12) or (early_adv and b.round >= 8)) else (4 if early_adv else 3)) and len(enemy_xbow_aimers) == 0 and actor.hp_pct >= 0.62)
                )
                if need_retreat or need_advance:
                    max_mv_ap = min(actor.ap, 4 if (min_ed <= 2 or actor.hp_pct < 0.60 or need_advance) else 2)
                    avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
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
            elif min_ed <= 2 or (min_ed >= 6 and actor.ap >= actor.ap_max):
                if min_ed >= 6 and b.round == 1:
                    fl_m1 = self._assess_frontline_state(b)
                    if (
                        getattr(actor, "_flat_retreat_r1_done", False)
                        or self._should_flat_retreat_kite_r1(b, fl_m1)
                        or (
                            not actor.wait_spent
                            and actor.ap >= 4
                            and fl_m1["engaged_bros"] == 0
                            and (fl_m1["heavy_fog_unknown"] or fl_m1["hold_line"] or fl_m1["no_enemy_ranged"])
                        )
                    ):
                        return False
                use_ev_repos = self.p.get("g65_elite_volley_focus", 0.0) >= 0.5
                if use_ev_repos and min_ed >= 6:
                    is_gob_p = actor.goblin_poison_turns > 0 or "effects.goblin_poison" in actor.effects
                    if actor.tiles_moved_this_turn > 0 or actor.hp_pct < 0.62 or (is_gob_p and actor.hp_pct < 0.84):
                        return False
                e_shooters_rep = [e for e in active_enemies if e.is_armed_ranged and b.has_usable_ammo(e) and b.is_visible_to_player(e)] if use_ev_repos else []
                e_proj_rep = len(e_shooters_rep) * 2.0
                avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
                max_rep_ap = min(actor.ap, 4) if (use_ev_repos and min_ed >= 6) else actor.ap
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, max_rep_ap, avail_fat,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_t = -1
                best_sc = -999.0
                min_safe_ed = (5 if (e_proj_rep >= 10.0 and b.oath != 1) else 4) if (use_ev_repos and min_ed >= 6 and len(active_enemies) > 2) else 3
                for t in range(b.n_tiles):
                    if int(best_ap[t]) > max_rep_ap or t == actor.tile or b.zoc_count_at(t, 0) > 0:
                        continue
                    ed = min(b.tile_dist(t, e.tile) for e in active_enemies)
                    if min_safe_ed <= ed <= 5:
                        if use_ev_repos and e_shooters_rep and min_ed >= 6 and (b.oath != 1 or e_proj_rep >= 10.0):
                            t_arch_d = min(b.tile_dist(t, es.tile) for es in e_shooters_rep)
                            sniper_r = 8 if e_proj_rep >= 8.0 else 7
                            if t_arch_d <= sniper_r:
                                if e_proj_rep >= 10.0 or not self._has_ranged_cover_against(b, t, actor, e_shooters_rep[0].tile):
                                    continue
                        screen_allies = sum(1 for u in b.actors if u.alive and u.side == 0 and u.uid != actor.uid and b.tile_dist(u.tile, active_enemies[0].tile) < ed)
                        sc = -abs(ed - 4) * 8.0 + min(4, screen_allies) * 4.0 + b.levels[t] * 4.0 - int(best_ap[t])
                        if sc > best_sc:
                            best_sc = sc
                            best_t = t
                if best_t >= 0:
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True

        # Gen 70 (P3): Post-cast safe Grandmaster aura centroid follow-up (even at min_ed == 4..5!)
        if (
            self.p.get("g70_mentor_grandmaster_aura_push", 0.0) >= 0.5
            and my_zoc == 0
            and not actor.is_rooted
            and actor.tiles_moved_this_turn == 0
            and actor.ap >= 2
        ):
            if self._try_post_spell_grandmaster_repos(b, actor, active_enemies, any_crisis):
                return True

        return False

    def _score_grandmaster_aura_tile(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        tile_idx: int,
        friendly_undead: List[ActorState],
    ) -> Tuple[int, float]:
        """Pure O(1)-per-unit count and weighted value of friendly undead within 4-tile Grandmaster pulse."""
        cnt = 0
        w_sum = 0.0
        for u in friendly_undead:
            if b.tile_dist(tile_idx, u.tile) <= 4:
                cnt += 1
                w = 1.0
                if u.faction == 1 or u.is_lich:
                    w += 0.55
                if u.hp_pct < 0.88:
                    w += 0.65
                if b.zoc_count_at(u.tile, actor.side) > 0:
                    w += 0.40
                w_sum += w
        return cnt, w_sum

    def _is_safe_grandmaster_push_tile(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        dest: int,
        vis_e: List[ActorState],
        live_shooters: List[ActorState],
        e_proj_live: float,
        all_front_allies: List[ActorState],
    ) -> bool:
        """Pure O(1) hard safety check for Mentor/Necromancer Grandmaster forward push."""
        if b.zoc_count_at(dest, actor.side) > 0 or b.bad_terrain[dest] or b.hazard_turns[dest] > 0:
            return False
        min_any_m = 99
        min_uneng_m = 99
        nearest_m_tile = -1
        d2_pinned_foes: List[ActorState] = []
        d3_uneng_foes: List[ActorState] = []
        for e in vis_e:
            d_e = b.tile_dist(dest, e.tile)
            if "actives.horror" in e.skills or "actives.miasma" in e.skills:
                if d_e <= 5 and b.zoc_count_at(e.tile, e.side) == 0:
                    return False
            if e.is_armed_ranged:
                if e.main is not None and e.main.is_firearm and d_e <= 4 and b.zoc_count_at(e.tile, e.side) == 0:
                    return False
                continue
            if e.is_stunned:
                continue
            if d_e < min_any_m:
                min_any_m = d_e
                nearest_m_tile = e.tile
            e_pinned = b.zoc_count_at(e.tile, e.side) > 0 and "actives.footwork" not in e.skills
            if d_e <= 2:
                if not e_pinned or e.ideal_range >= 2 or "actives.charge" in e.skills or "actives.footwork" in e.skills:
                    return False
                d2_pinned_foes.append(e)
            if not e_pinned or e.ideal_range >= 2:
                if d_e < min_uneng_m:
                    min_uneng_m = d_e
                if "actives.charge" in e.skills and not e_pinned and d_e <= 4:
                    return False
                if e.ideal_range >= 2 and not e_pinned and d_e <= 3:
                    return False
                if d_e == 3 and not e_pinned:
                    d3_uneng_foes.append(e)
        if min_uneng_m <= 2 or min_any_m <= 1:
            return False
        # Verify every dist==2 pinned foe has a healthy allied wall on a common neighbor between `dest` and `e`
        if d2_pinned_foes:
            p3_m_chk = self.p.get("g70_mentor_grandmaster_aura_push", 0.0)
            if 2.5 <= p3_m_chk < 3.5:
                return False
            if actor.hp_pct < 0.78:
                return False
            for pe in d2_pinned_foes:
                walled = any(
                    b.neighbors[dest, d0] >= 0
                    and b.tile_dist(b.neighbors[dest, d0], pe.tile) == 1
                    and b.occ_actor[b.neighbors[dest, d0]] >= 0
                    and b.actors[b.occ_actor[b.neighbors[dest, d0]]].side == actor.side
                    and b.actors[b.occ_actor[b.neighbors[dest, d0]]].hp_pct >= 0.45
                    for d0 in range(6)
                )
                if not walled:
                    return False
        # Verify any unengaged 1-tile melee enemy at dist==3 is walled off by >= 2 allied blockers closer to it
        if d3_uneng_foes:
            for ue in d3_uneng_foes:
                wall_u = sum(
                    1 for al in all_front_allies
                    if al.hp_pct >= 0.40 and b.tile_dist(dest, al.tile) <= 2 and b.tile_dist(al.tile, ue.tile) < 3
                )
                if wall_u < 2:
                    return False
        # Must remain screened behind at least 1 allied melee/undead relative to nearest melee threat
        if nearest_m_tile >= 0 and all_front_allies:
            screen_cnt = sum(1 for al in all_front_allies if b.tile_dist(al.tile, nearest_m_tile) < min_any_m)
            if screen_cnt < 1:
                return False
        # Ranged safety guard against unpinned enemy shooters
        if live_shooters:
            cur_arch = min(b.tile_dist(actor.tile, es.tile) for es in live_shooters)
            new_arch = min(b.tile_dist(dest, es.tile) for es in live_shooters)
            has_cov = any(self._has_ranged_cover_against(b, dest, actor, es.tile) for es in live_shooters[:3])
            if new_arch <= 5:
                return False
            if e_proj_live >= 4.0 and new_arch < cur_arch and (new_arch <= 7 or not has_cov):
                return False
            if e_proj_live >= 2.0 and new_arch <= 6 and not has_cov:
                return False
        return True

    def _try_pre_spell_grandmaster_push(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        best_act: tuple,
        active_enemies: List[ActorState],
        my_zoc: int,
        any_crisis: bool,
    ) -> bool:
        """Gen 70 (P3): Step 1-2 safe tiles before first Necro spell to maximize 4-tile Grandmaster pulse."""
        if (
            actor.side != 0
            or "perk.bgp_necro_grandmaster" not in actor.perks
            or b.grandmaster_pulsed_round.get(actor.uid) == b.round
            or my_zoc > 0
            or any_crisis
            or actor.is_rooted
            or actor.tiles_moved_this_turn > 0
            or actor.hp_pct < 0.74
            or actor.goblin_poison_turns > 0
            or "effects.goblin_poison" in actor.effects
        ):
            return False

        p3_mode = self.p.get("g70_mentor_grandmaster_aura_push", 0.0)
        if p3_mode >= 3.5 and b.round < 4:
            return False
        vis_e = [e for e in active_enemies if b.is_visible_to_player(e)]
        if not vis_e:
            return False
        live_shooters = [
            e for e in vis_e
            if e.is_armed_ranged and b.has_usable_ammo(e) and not e.is_stunned and b.zoc_count_at(e.tile, e.side) == 0
        ]
        e_proj_live = len(live_shooters) * 2.0
        fl_st = self._assess_frontline_state(b)
        engaged_bros = fl_st["engaged_bros"]
        low_ranged_or_midlate = (
            e_proj_live < 3.0
            or (b.round >= 4 and engaged_bros >= 2 and e_proj_live < 6.0)
            or (len(vis_e) <= 4 and e_proj_live < 4.0)
        )
        if not low_ranged_or_midlate:
            return False

        friendly_undead = [
            u for u in b.actors
            if u.alive and u.side == actor.side and u.uid != actor.uid and "undead" in u.flags
        ]
        if len(friendly_undead) < 3:
            return False
        cur_cnt, cur_w = self._score_grandmaster_aura_tile(b, actor, actor.tile, friendly_undead)
        if cur_cnt >= len(friendly_undead) - 1:
            return False

        kind, sk_use, tgt_tile, _ = best_act
        req_ap = sk_use.ap
        req_fat = sk_use.fat
        # Preserve critical multi-spell combos (Scourge Curse+CE, Champion R2-3 Lich Possess+Infuse, and P3v2 second-spell AP!)
        if kind == "curse":
            ce_sk = actor.skills.get("actives.bgp_corpse_explosion")
            if ce_sk is not None and actor.ap >= sk_use.ap + ce_sk.ap:
                req_ap = sk_use.ap + ce_sk.ap
                req_fat = sk_use.fat + ce_sk.fat
        elif b.round <= 3 and b.lich_uid >= 0 and b.actors[b.lich_uid].alive:
            lich_u = b.actors[b.lich_uid]
            need_p = lich_u.possessed_turns == 0 and "actives.possess_undead" in actor.skills
            need_i = lich_u.infusion_turns == 0 and "actives.bgp_necro_infusion" in actor.skills
            if need_p and need_i and actor.ap >= 6:
                req_ap = max(req_ap, 6)
                req_fat = max(req_fat, 30)
        if 1.5 <= p3_mode < 3.5:
            # P3v2: cap pre-spell push to 1 tile (2 AP) and reserve >= 6 AP whenever multiple casts (Raise/Infuse/Possess) are available
            if actor.ap >= 8 and (len(b.get_usable_corpse_tiles()) >= 1 or b.round <= 5):
                req_ap = max(req_ap, 6)
            max_step_ap = min(2, actor.ap - req_ap)
        else:
            max_step_ap = min(4, actor.ap - req_ap)
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        fat_budget = avail_fat - req_fat
        if max_step_ap < 2 or fat_budget < 4:
            return False

        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, max_step_ap, fat_budget,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        all_front_allies = [
            u for u in b.actors
            if u.alive and u.side == actor.side and u.uid != actor.uid and not u.is_armed_ranged and "isChief" not in u.flags
        ]
        max_cast_r = max(7, sk_use.max_r) if kind == "curse" else (
            max(6, sk_use.max_r) if kind == "ce" else (
                max(8, sk_use.max_r) if kind in ("possess", "infuse") else (
                    max(5, sk_use.max_r) if kind in ("reforge", "weaken") else (
                        max(9, sk_use.max_r) if kind == "raise" else 1
                    )
                )
            )
        )

        best_dest = -1
        best_sc = 0.0
        for t in range(b.n_tiles):
            st = int(best_steps[t])
            ap_c = int(best_ap[t])
            if t == actor.tile or st <= 0 or st > 2 or ap_c > max_step_ap:
                continue
            if kind == "summon":
                has_empty_adj = any(
                    b.neighbors[t, d0] >= 0 and b.occ_actor[b.neighbors[t, d0]] < 0
                    and b.static_blocked[b.neighbors[t, d0]] == 0 and b.hazard_turns[b.neighbors[t, d0]] == 0
                    and abs(int(b.levels[b.neighbors[t, d0]]) - int(b.levels[t])) <= 1
                    for d0 in range(6)
                )
                if not has_empty_adj:
                    continue
            elif tgt_tile >= 0 and b.tile_dist(t, tgt_tile) > max_cast_r:
                continue
            if not self._is_safe_grandmaster_push_tile(b, actor, t, vis_e, live_shooters, e_proj_live, all_front_allies):
                continue
            new_cnt, new_w = self._score_grandmaster_aura_tile(b, actor, t, friendly_undead)
            d_cnt = new_cnt - cur_cnt
            d_w = new_w - cur_w
            if not ((d_cnt >= 2 and new_cnt >= 3) or (d_cnt >= 1 and d_w >= 1.85 and new_cnt >= 3)):
                continue
            adj_al = sum(
                1 for d0 in range(6)
                if b.neighbors[t, d0] >= 0 and b.occ_actor[b.neighbors[t, d0]] >= 0
                and b.actors[b.occ_actor[b.neighbors[t, d0]]].side == actor.side
                and b.actors[b.occ_actor[b.neighbors[t, d0]]].uid != actor.uid
            )
            sc = d_w * 12.0 + d_cnt * 8.0 + int(b.levels[t]) * 2.5 + min(3, adj_al) * 2.0 - ap_c * 0.8
            if sc > best_sc:
                best_sc = sc
                best_dest = t

        if best_dest >= 0:
            b.move_actor_along_path(actor, best_dest, int(best_ap[best_dest]), int(best_fat[best_dest]), int(best_steps[best_dest]))
            return True
        return False

    def _try_post_spell_grandmaster_repos(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        active_enemies: List[ActorState],
        any_crisis: bool,
    ) -> bool:
        """Gen 70 (P3): Post-cast safe follow-up toward undead cluster when next-round 4-tile coverage is lagging."""
        if (
            actor.side != 0
            or "perk.bgp_necro_grandmaster" not in actor.perks
            or any_crisis
            or actor.hp_pct < 0.74
            or actor.goblin_poison_turns > 0
            or "effects.goblin_poison" in actor.effects
        ):
            return False
        vis_e = [e for e in active_enemies if b.is_visible_to_player(e)]
        if not vis_e:
            return False
        live_shooters = [
            e for e in vis_e
            if e.is_armed_ranged and b.has_usable_ammo(e) and not e.is_stunned and b.zoc_count_at(e.tile, e.side) == 0
        ]
        e_proj_live = len(live_shooters) * 2.0
        fl_st = self._assess_frontline_state(b)
        if not (e_proj_live < 3.0 or (b.round >= 4 and fl_st["engaged_bros"] >= 2 and e_proj_live < 6.0) or (len(vis_e) <= 4 and e_proj_live < 4.0)):
            return False
        friendly_undead = [
            u for u in b.actors
            if u.alive and u.side == actor.side and u.uid != actor.uid and "undead" in u.flags
        ]
        if len(friendly_undead) < 3:
            return False
        cur_cnt, cur_w = self._score_grandmaster_aura_tile(b, actor, actor.tile, friendly_undead)
        if cur_cnt >= len(friendly_undead) - 1:
            return False

        max_step_ap = min(4, actor.ap)
        avail_fat = max(0, actor.fat_max - actor.fat - 4) if actor.uses_fatigue() else 999
        if max_step_ap < 2 or avail_fat < 4:
            return False
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, max_step_ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, 0,
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        all_front_allies = [
            u for u in b.actors
            if u.alive and u.side == actor.side and u.uid != actor.uid and not u.is_armed_ranged and "isChief" not in u.flags
        ]
        best_dest = -1
        best_sc = 0.0
        for t in range(b.n_tiles):
            st = int(best_steps[t])
            ap_c = int(best_ap[t])
            if t == actor.tile or st <= 0 or st > 2 or ap_c > max_step_ap:
                continue
            if not self._is_safe_grandmaster_push_tile(b, actor, t, vis_e, live_shooters, e_proj_live, all_front_allies):
                continue
            new_cnt, new_w = self._score_grandmaster_aura_tile(b, actor, t, friendly_undead)
            if new_cnt - cur_cnt < 2 or new_cnt < 3:
                continue
            sc = (new_w - cur_w) * 12.0 + (new_cnt - cur_cnt) * 8.0 + int(b.levels[t]) * 2.5 - ap_c * 0.8
            if sc > best_sc:
                best_sc = sc
                best_dest = t
        if best_dest >= 0:
            b.move_actor_along_path(actor, best_dest, int(best_ap[best_dest]), int(best_fat[best_dest]), int(best_steps[best_dest]))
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
