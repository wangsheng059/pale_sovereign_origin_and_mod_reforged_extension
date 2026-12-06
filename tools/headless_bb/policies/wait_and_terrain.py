"""Battle Regime Assessment, Fog/Distance HoldLine Guards, Predictive Turn-Order Wait and Opening Terrain Mixin."""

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


class WaitAndTerrainMixin:
    """Battlefield regime assessment, R1-R3 first-strike/protrusion guards, Wait logic, and opening terrain plans."""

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
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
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
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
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
        is_exh = u.uses_fatigue() and u.fat_max >= 50 and u.fat >= 25 and ((u.fat_max - u.fat) <= 18 or u.fat >= u.fat_max * 0.85)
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

    def _is_caster_role(self, actor: ActorState) -> bool:
        """Exact port of Squirrel `isCasterRole` (`battle_assessment.nut:137`)."""
        return "isChief" in actor.flags or any(
            sid in actor.skills
            for sid in (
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

    def _is_dangerous_melee_enemy(self, foe: ActorState) -> bool:
        """Exact port of Squirrel `isDangerousMeleeEnemy` (`battle_assessment.nut:1428`)."""
        if not foe.alive or foe.morale == MORALE_FLEEING or foe.is_stunned:
            return False
        if foe.is_armed_ranged and foe.main is not None and not foe.main.is_throw:
            return False
        if "actives.raise_undead" in foe.skills or "actives.root" in foe.skills or "actives.hex" in foe.skills:
            return False
        return True

    def _evaluate_spearwall_potential(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        fl_st: dict,
    ) -> Tuple[int, int, int]:
        """Exact port of Squirrel O(1) `evaluateSpearwallPotential` (`battle_assessment.nut` commit `9811fcb`).
        Returns `(unscreened_total, unscreened_dist2, open_facing_hexes)`."""
        origin = actor.tile
        my_lvl = int(b.levels[origin])
        open_nbs: List[int] = []
        for d0 in range(6):
            nb = int(b.neighbors[origin, d0])
            if nb >= 0 and b.occ_actor[nb] < 0 and b.static_blocked[nb] == 0 and abs(int(b.levels[nb]) - my_lvl) <= 1:
                open_nbs.append(nb)
        if not open_nbs:
            return 0, 0, 0

        front_allies: List[int] = []
        for ally in b.actors:
            if not ally.alive or ally.side != actor.side or ally.uid == actor.uid:
                continue
            if ally.morale == MORALE_FLEEING or ally.is_armed_ranged or self._is_caster_role(ally):
                continue
            if b.tile_dist(origin, ally.tile) <= 4:
                front_allies.append(ally.tile)

        unscreened_total = 0
        unscreened_dist2 = 0
        facing_used: Set[int] = set()
        for foe in fl_st["vis_e"]:
            if not self._is_dangerous_melee_enemy(foe) or "actives.charge" in foe.skills:
                continue
            ft = foe.tile
            # Already-engaged enemies in melee ZoC will not walk away into our spearwall.
            if b.zoc_count_at(ft, foe.side) > 0:
                continue
            d = b.tile_dist(origin, ft)
            if d < 2 or d > 3:
                continue
            if any(b.tile_dist(at, ft) < d for at in front_allies):
                continue
            f_lvl = int(b.levels[ft])
            has_facing = False
            for nb in open_nbs:
                nd = b.tile_dist(nb, ft)
                if nd < d and (nd > 1 or abs(int(b.levels[nb]) - f_lvl) <= 1):
                    has_facing = True
                    facing_used.add(nb)
            if not has_facing:
                continue
            unscreened_total += 1
            if d == 2:
                unscreened_dist2 += 1
        return unscreened_total, unscreened_dist2, len(facing_used)

    def _assess_morale_regime(self, b: HeadlessBattle) -> Tuple[str, float, float, float]:
        """Compute Two-Sided Morale & Minion-Calibrated Regime (`PRESSURE`, `EVEN`, `FAVORABLE`, `CRUSHING`) using strictly public FoW info."""
        pub = b.get_public_hostile_info()
        vis_e = pub["vis_enemies"]
        vis_uids = pub.get("vis_uids", {e.uid for e in vis_e})
        obs_map = pub.get("obs_enemies", {})
        has_fog_foes = pub["has_undiscovered"] or pub["fog_discovered"] > 0
        if not vis_e:
            return ("EVEN", 1.0, 0.0, 0.0) if has_fog_foes else ("CRUSHING", 0.0, 1.0, 0.0)
        p_bros = [a for a in b.actors if a.alive and a.side == 0 and a.faction == 1 and not a.is_summon]
        use_g63 = self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5
        fog_concealed = (
            use_g63
            and b.round <= 2
            and (
                (pub["has_undiscovered"] and len(vis_e) < len(p_bros))
                or (pub["disc_alive"] >= 6 and pub["fog_discovered"] >= 3 and len(vis_e) * 100 < pub["disc_alive"] * 80)
            )
        )
        e_all = vis_e
        e_active = [e for e in e_all if e.morale != MORALE_FLEEING]
        if not e_active:
            return ("EVEN", 1.0, 0.0, 0.0) if (fog_concealed or has_fog_foes) else ("CRUSHING", 0.0, 1.0, 0.0)
        e_pow = 0.0
        for e in e_all:
            cp_e = self._unit_combat_power_v2(e)
            rec_e = obs_map.get(e.uid)
            if rec_e is not None:
                rec_e["combat_power"] = cp_e
            if e.morale != MORALE_FLEEING:
                e_pow += cp_e
        # Sync 348dd0f: Include publicly known alive enemies temporarily in Fog of War so retreating never deflates enemyPower.
        for oid, rec in obs_map.items():
            if oid in vis_uids:
                continue
            age = b.round - int(rec.get("last_seen_round", b.round))
            decay = 1.0 if age <= 2 else 0.80
            e_pow += float(rec.get("combat_power", 0.65)) * decay
        e_conf = sum(1 for e in e_active if e.morale == MORALE_CONFIDENT)
        e_wav = sum(1 for e in e_active if e.morale == MORALE_WAVERING)
        e_brk = sum(1 for e in e_active if e.morale == MORALE_BREAKING)
        e_flee = len(e_all) - len(e_active)
        known_active = len(e_active) + int(pub["fog_discovered"])
        e_collapse = (e_wav * 0.55 + e_brk * 1.0 + e_flee * 0.85) / max(1, len(e_all) + int(pub["fog_discovered"]))

        p_pow = 0.0
        eff_allies = 0.0
        summon_count = 0
        has_necro_mentor = any("actives.bgp_necro_raise" in br.skills for br in p_bros)
        for a in b.actors:
            if not a.alive or a.side != 0 or a.morale == MORALE_FLEEING:
                continue
            cp = self._unit_combat_power_v2(a)
            if a.faction == 1 or a.is_lich:
                p_pow += cp
                eff_allies += 1.0
            else:
                summon_count += 1
                p_pow += cp * 0.60
                eff_allies += 0.45
        if b.round <= 2 and has_necro_mentor and summon_count < 4 and getattr(b, "_active_persp_side", 0) == 0:
            free_rem = b.zombie_free_left + b.skel_free_left
            bonus_sum = min(4 - summon_count, free_rem)
            if bonus_sum > 0:
                p_pow += bonus_sum * 0.45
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

        is_pres = (
            eff_p >= 1.28
            or (known_active >= 7 and known_active >= eff_allies * 1.45 and eff_p >= 1.08)
            or (ally_fragile >= 0.42 and (p_brk + p_flee) >= 2 and e_collapse < 0.35)
        )
        # Sync 348dd0f: Opening-discipline cutoff — do not trigger IsCrushing blitz during Rounds 1-3 (unless enemy is already routing).
        allow_crushing = b.round >= 4
        is_crush = (
            allow_crushing
            and not is_pres
            and not fog_concealed
            and not ((p_brk + p_flee) >= 2 and known_active >= 3)
            and (
                eff_p <= 0.56
                or (e_collapse >= 0.55 and eff_p <= 0.78 and ally_fragile < 0.25)
                or (known_active <= 4 and eff_p <= 0.70 and eff_allies >= known_active * 1.6)
                or (known_active <= 3 and eff_allies >= known_active * 1.85)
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
                or (known_active <= 5 and eff_allies >= known_active + 2.2 and eff_p <= 0.96)
            )
        )
        reg = "PRESSURE" if is_pres else ("CRUSHING" if is_crush else ("FAVORABLE" if is_fav else "EVEN"))
        return reg, eff_p, e_collapse, ally_fragile

    def _assess_frontline_state(self, b: HeadlessBattle) -> dict:
        """1:1 Squirrel `assessBattle` state (`HoldLine`, `NoEnemyRanged`, distance-gated `#1/#2`, Fog `#5`, dynamic `#6B`)."""
        persp_s = getattr(b, "_active_persp_side", 0)
        if not hasattr(b, "_fl_by_side"):
            b._fl_by_side = {
                0: {"round": -1, "flat_retreat_r1_latched": False, "last_min_dist": 99, "stall_rounds": 0, "stall_broken": False, "melee_joined": False, "ckey": None, "cval": None},
                1: {"round": -1, "flat_retreat_r1_latched": False, "last_min_dist": 99, "stall_rounds": 0, "stall_broken": False, "melee_joined": False, "ckey": None, "cval": None},
            }
        st_s = b._fl_by_side[persp_s]
        pub = b.get_public_hostile_info()
        vis_e = pub["vis_enemies"]
        c_key = (
            b.round,
            persp_s,
            len(b.turn_queue),
            len(vis_e),
            pub["disc_alive"],
            pub["has_undiscovered"],
            sum(a.tile for a in b.actors if a.alive),
        )
        if st_s["ckey"] == c_key and st_s["cval"] is not None:
            return st_s["cval"]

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

        use_short_gun = self.p.get("g64_nomad_sand_net_lock", 0.0) >= 0.5

        def _score_ranged_item(u: ActorState, w: ItemState, in_bag: bool) -> float:
            if w is None or not w.is_ranged or not b.has_usable_ammo(u, w):
                return 0.0
            raw_avg = max(1.0, (w.dmg_min + w.dmg_max) * 0.5 * u.ranged_mult)
            if raw_avg <= 1.0:
                raw_avg = 35.0
            d_pen = max(
                0.10,
                min(
                    1.0,
                    (w.dir_mult + u.dir_add + u.dir_ranged_add + (0.25 if (w.is_throw and "perk.duelist" in u.perks) else 0.0)) * u.dir_mult,
                ),
            )
            eff_acc = u.effective_rsk() + w.acc_add
            acc_f = max(0.45, min(1.26, (eff_acc - 25.0) / 50.0))
            dmg_f = max(0.55, min(1.28, (raw_avg * (0.65 + 0.55 * d_pen)) / 62.0))
            if w.is_throw:
                base_r = 0.95
            elif w.is_firearm and w.r_max <= 3:
                base_r = 0.70 if use_short_gun else 2.0
            elif w.is_xbow or w.is_firearm:
                base_r = 2.35
            else:
                base_r = 2.15 + (0.15 if (w.is_bow and u.ap_max >= 8) else 0.0)
            sc = base_r * acc_f * dmg_f
            if in_bag:
                has_qs = ("perk.quick_hands" in u.perks) or ("perk.rf_hybridization" in u.perks)
                sc *= 0.85 if has_qs else 0.52
            return sc

        def _proj_weight(u: ActorState) -> float:
            main_sc = _score_ranged_item(u, u.main, False) if (u.is_armed_ranged and u.main is not None) else 0.0
            bag_sc = 0.0
            for bi in u.bag:
                if bi.is_ranged:
                    bsc = _score_ranged_item(u, bi, True)
                    if bsc > bag_sc:
                        bag_sc = bsc
            tot = max(main_sc, bag_sc)
            if main_sc > 0.5 and bag_sc > 0.5 and ("perk.quick_hands" in u.perks or "perk.rf_hybridization" in u.perks):
                tot += 0.25
            return tot

        p_proj = sum(_proj_weight(a) for a in all_allies)
        e_proj = sum(_proj_weight(e) for e in active_e)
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

        heavy_fog_unknown = b.round <= 3 and (
            (pub["has_undiscovered"] and len(vis_e) <= max(4, (len(bros) * 55) // 100))
            or (pub["disc_alive"] >= 8 and len(vis_e) * 100 < pub["disc_alive"] * 55)
        )
        ranged_adv = (not heavy_fog_unknown) and (e_rng <= 0.01 or e_rng < p_rng)
        ranged_adv_pre = ranged_adv and miasma_priests == 0 and chargers < 3
        all_fleeing = (
            len(vis_e) > 0
            and not pub["has_undiscovered"]
            and pub["fog_discovered"] == 0
            and all(e.morale == MORALE_FLEEING for e in vis_e)
        )
        if (
            engaged_bros >= 2
            or enemy_polearm_in_range
            or (engaged_bros >= 1 and (b.round >= 3 or max_bro_zoc >= 2 or not ranged_adv_pre))
            or all_fleeing
        ):
            st_s["melee_joined"] = True
        elif (
            st_s["melee_joined"]
            and b.round <= 5
            and engaged_bros == 0
            and not enemy_polearm_in_range
            and front_min_dist >= 4
            and len(active_e) >= 4
            and not st_s["stall_broken"]
            and not all_fleeing
        ):
            any_ud_eng = any(u.faction == 2 and "undead" in u.flags and b.zoc_count_at(u.tile, 0) > 0 for u in all_allies)
            if not any_ud_eng:
                st_s["melee_joined"] = False
                if persp_s == 0:
                    b.company_contact = False

        use_p4 = self.p.get("g70_first_strike_vs_counter_ev", 0.0) >= 0.5
        if b.round > st_s["round"]:
            if st_s["round"] >= 1 and len(active_e) > 0 and engaged_bros == 0:
                if front_min_dist >= st_s["last_min_dist"]:
                    st_s["stall_rounds"] += 1
                elif front_min_dist <= 2 and b.round >= 3:
                    st_s["stall_rounds"] += 1
                else:
                    st_s["stall_rounds"] = 0
                if st_s["stall_rounds"] >= 2 or ((not use_p4) and b.round >= 3 and front_min_dist <= 2):
                    st_s["stall_broken"] = True
            elif engaged_bros > 0:
                st_s["stall_rounds"] = 0
            st_s["last_min_dist"] = front_min_dist
            st_s["round"] = b.round

        reg, _, _, _ = self._assess_morale_regime(b)
        is_crushing = reg == "CRUSHING"
        has_live_hostiles = len(active_e) > 0
        no_enemy_ranged = (
            not heavy_fog_unknown
            and e_proj <= 0.01
            and miasma_priests == 0
            and chargers < 3
            and not st_s["stall_broken"]
            and not all_fleeing
            and not is_crushing
            and has_live_hostiles
        )
        backline_breach = any(
            (br.is_armed_ranged or "isChief" in br.flags)
            and any(not e.is_armed_ranged and not e.is_stunned and b.tile_dist(br.tile, e.tile) <= 2 for e in active_e)
            for br in bros
        )

        # Gen 70 (P4 Layer 1): Pre-contact company-wide `COUNTER_HOLD` vs `ENGAGE_NOW` decision
        # P4v2 (`g70_first_strike_vs_counter_ev >= 1.5`): strict `front_min_dist == 2`, `b.round >= 2`,
        # no heavy enemy ranged (`no_enemy_ranged or ranged_adv or e_proj < 4.0`), and no enemy 2-tile polearms within 3 tiles!
        p4_mode = self.p.get("g70_first_strike_vs_counter_ev", 0.0)
        squad_contact_mode = "ENGAGE_NOW"
        p4_dist_ok = (front_min_dist == 2) if p4_mode >= 1.5 else (2 <= front_min_dist <= 3)
        p4_rnd_ok = (b.round >= 2) if p4_mode >= 1.5 else True
        if (
            use_p4
            and p4_rnd_ok
            and engaged_bros == 0
            and not st_s["stall_broken"]
            and not st_s["melee_joined"]
            and not all_fleeing
            and not is_crushing
            and miasma_priests == 0
            and chargers < 3
            and not backline_breach
            and not heavy_fog_unknown
            and not enemy_polearm_in_range
            and has_live_hostiles
            and p4_dist_ok
        ):
            e_strong_melee = sum(
                1 for e in active_e
                if not e.is_armed_ranged and (e.hp_max >= 90 or (e.main is not None and e.main.is_2h))
            )
            light_volley_rush = e_proj >= 10.0 and e_strong_melee <= 4
            front_1h_bros = [
                br for br in bros
                if not br.is_armed_ranged and "isChief" not in br.flags and br.ideal_range == 1
            ]
            enemy_pike_d3 = (p4_mode >= 1.5) and any(
                not e.is_armed_ranged and not e.is_stunned and e.ideal_range >= 2
                and b.zoc_count_at(e.tile, e.side) == 0
                and any(b.tile_dist(br.tile, e.tile) <= (4 if p4_mode >= 2.5 else 3) for br in front_1h_bros)
                for e in active_e
            )
            if not light_volley_rush and not enemy_pike_d3:
                unacted_d23_melee = sum(
                    1 for e in active_e
                    if not e.is_armed_ranged and not e.is_stunned and not e.is_rooted
                    and not e.is_turn_done and e.ideal_range == 1
                    and (e.dynamic_ap_max() if not e.wait_spent else e.ap) >= 4
                    and b.zoc_count_at(e.tile, e.side) == 0
                    and any(2 <= b.tile_dist(br.tile, e.tile) <= (2 if p4_mode >= 1.5 else 3) for br in front_1h_bros)
                )
                if p4_mode >= 2.5:
                    # P4v3: User rule — ONLY COUNTER_HOLD against pure-melee (zero enemy shooters) with local numerical superiority!
                    all_melee_allies = [
                        al for al in all_allies
                        if al.morale != MORALE_FLEEING and not al.is_stunned and not al.is_armed_ranged and "isChief" not in al.flags
                    ]
                    near_melee_allies = sum(1 for al in all_melee_allies if any(b.tile_dist(al.tile, e.tile) <= 3 for e in active_e))
                    near_melee_foes = sum(
                        1 for e in active_e
                        if not e.is_armed_ranged and not e.is_stunned and any(b.tile_dist(al.tile, e.tile) <= 3 for al in all_melee_allies)
                    )
                    enemy_will_close = no_enemy_ranged and (near_melee_allies > near_melee_foes)
                elif p4_mode >= 1.5:
                    enemy_will_close = (no_enemy_ranged or ranged_adv or (e_proj < 4.0 and unacted_d23_melee >= 2))
                else:
                    enemy_will_close = no_enemy_ranged or ranged_adv or (unacted_d23_melee >= 2)
                if enemy_will_close and front_1h_bros:
                    wait_w = 0.0
                    step_w = 0.0
                    contested_cnt = 0
                    for br in front_1h_bros:
                        if br.is_turn_done or br.is_rooted:
                            continue
                        br_ap_eff = br.dynamic_ap_max() if not br.wait_spent else br.ap
                        if br_ap_eff < 4:
                            continue
                        ev_br = self._eval_first_strike_vs_counter_ev(
                            b, br, active_e, bros, backline_breach, e_proj, p_proj, ranged_adv, no_enemy_ranged,
                            before_enemies=None, company_vote=True,
                        )
                        if not ev_br["contested"]:
                            continue
                        contested_cnt += 1
                        wt = 1.20 if ("undead" in br.flags or br.ap_max <= 8 or int(b.levels[br.tile]) >= 1) else 1.0
                        if ev_br["ev_wait"] > ev_br["ev_step"]:
                            wait_w += wt
                        else:
                            step_w += wt
                    if contested_cnt >= 1 and wait_w > step_w:
                        squad_contact_mode = "COUNTER_HOLD"

        hold_line = (
            (no_enemy_ranged or (b.round == 1 and ranged_adv))
            and (squad_contact_mode == "COUNTER_HOLD" or not (b.round >= 3 and front_min_dist <= 2))
            and chargers < 3
            and miasma_priests == 0
            and not st_s["stall_broken"]
            and not st_s["melee_joined"]
            and not is_crushing
            and has_live_hostiles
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
            "has_undiscovered": pub["has_undiscovered"],
            "reg": reg,
            "squad_contact_mode": squad_contact_mode,
            "stall_broken": st_s["stall_broken"],
            "enemy_polearm_in_range": enemy_polearm_in_range,
        }
        st_s["ckey"] = c_key
        st_s["cval"] = res_fl
        return res_fl

    def _calc_swings_o1(
        self,
        ap_avail: int,
        fat_avail: int,
        first_ap: int,
        first_fat: int,
        base_ap: int,
        base_fat: int,
    ) -> int:
        """Pure O(1) integer swing counter handling 0-AP Spear Mastery, Vigorous Assault, and 7/8/9-AP budgets."""
        if ap_avail < first_ap or fat_avail < first_fat:
            return 0
        rem_ap = ap_avail - first_ap
        rem_fat = fat_avail - first_fat
        b_ap = max(1, base_ap)
        extra_ap = rem_ap // b_ap
        extra_fat = (rem_fat // base_fat) if base_fat > 0 else 9
        return 1 + min(extra_ap, extra_fat)

    def _has_non_protruding_reach2_strike(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        active_e: List[ActorState],
        front_min_dist: int,
    ) -> bool:
        """Check COUNTER_HOLD Exception 1: 2-tile polearm can strike with dz == 0 without protruding ahead of row 1."""
        pri_sk = self._best_primary_attack_skill(actor)
        if pri_sk is None or pri_sk.max_r < 2:
            return False
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        ap0, fat0 = b.effective_skill_cost(actor, pri_sk, add_tiles=0, dest_tile=actor.tile)
        if actor.ap >= ap0 and avail_fat >= fat0 and b.zoc_count_at(actor.tile, actor.side) == 0:
            for e in active_e:
                d = b.tile_dist(actor.tile, e.tile)
                if pri_sk.min_r <= d <= pri_sk.max_r and abs(int(b.levels[actor.tile]) - int(b.levels[e.tile])) <= pri_sk.max_lvl:
                    return True
        if actor.is_rooted or actor.ap < 2:
            return False
        move_costs = actor.move_ap_costs()
        my_lvl = int(b.levels[actor.tile])
        for d0 in range(6):
            nb = int(b.neighbors[actor.tile, d0])
            if nb < 0 or b.occ_actor[nb] >= 0 or b.static_blocked[nb] == 1 or b.bad_terrain[nb] or b.hazard_turns[nb] > 0:
                continue
            if b.zoc_count_at(nb, actor.side) > 0:
                continue
            n_lvl = int(b.levels[nb])
            if abs(n_lvl - my_lvl) > actor.max_trav_lvl:
                continue
            s_ap = int(move_costs[b.tile_types[nb]]) + max(0, n_lvl - my_lvl) * actor.lvl_ap
            s_fat = int(actor.fat_costs[b.tile_types[nb]]) + max(0, n_lvl - my_lvl) * actor.lvl_fat
            if s_ap > actor.ap or s_fat > avail_fat:
                continue
            ap1, fat1 = b.effective_skill_cost(actor, pri_sk, add_tiles=1, dest_tile=nb)
            if actor.ap - s_ap < ap1 or avail_fat - s_fat < fat1:
                continue
            nb_min_ed = min((b.tile_dist(nb, e.tile) for e in active_e), default=99)
            if nb_min_ed < max(2, front_min_dist):
                continue
            for e in active_e:
                d = b.tile_dist(nb, e.tile)
                if pri_sk.min_r <= d <= pri_sk.max_r and abs(n_lvl - int(b.levels[e.tile])) <= pri_sk.max_lvl:
                    return True
        return False

    def _eval_first_strike_vs_counter_ev(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        active_e: List[ActorState],
        bros: List[ActorState],
        backline_breach: bool,
        e_proj: float,
        p_proj: float,
        ranged_adv: bool,
        no_enemy_ranged: bool,
        before_enemies: Optional[List[ActorState]] = None,
        company_vote: bool = False,
    ) -> dict:
        """Gen 70 (P4): Pure O(1) counterfactual first-strike vs counter-attack EV model (zero calc_hitchance/expected_damage loops)."""
        res = {
            "contested": False,
            "recommend_wait": False,
            "allow_kill_exc": False,
            "screen_breach_risk": False,
            "n_step": 0,
            "n_wait": 0,
            "m_stat": 0,
            "m_move": 0,
            "ev_step": 0.0,
            "ev_wait": 0.0,
            "p_kill_step": 0.0,
            "adj_allies_dest": 0,
        }
        if actor.is_armed_ranged or "isChief" in actor.flags or actor.ideal_range != 1 or actor.is_rooted:
            return res
        if b.zoc_count_at(actor.tile, actor.side) > 0:
            return res
        pri_sk = self._best_primary_attack_skill(actor)
        if pri_sk is None or pri_sk.max_r != 1:
            return res

        my_t = actor.tile
        my_lvl = int(b.levels[my_t])
        # Use effective start-of-turn AP/Fat when evaluating an unacted brother in `company_vote`!
        my_ap_eff = actor.dynamic_ap_max() if (company_vote and not actor.is_turn_done and not actor.wait_spent) else actor.ap
        my_fat_eff = (max(0, actor.fat - actor.fat_rec) if (company_vote and not actor.is_turn_done and not actor.wait_spent) else actor.fat) if actor.uses_fatigue() else 0
        avail_fat = max(0, actor.fat_max - my_fat_eff) if actor.uses_fatigue() else 999
        is_undead_me = "undead" in actor.flags
        w = actor.main
        base_atk_ap = pri_sk.ap if pri_sk.ap > 0 else (6 if (w is not None and w.is_2h) else 4)
        base_atk_fat = pri_sk.fat if pri_sk.fat > 0 else (15 if base_atk_ap >= 6 else 10)
        first_ap_stat, first_fat_stat = b.effective_skill_cost(actor, pri_sk, add_tiles=0, dest_tile=my_t)
        n_wait_base = self._calc_swings_o1(my_ap_eff, avail_fat, first_ap_stat, first_fat_stat, base_atk_ap, base_atk_fat)
        if n_wait_base <= 0:
            return res

        has_sw_sk = actor.has_shield and "actives.shieldwall" in actor.skills
        sw_ap_c = actor.skills["actives.shieldwall"].ap if has_sw_sk else 4
        sw_fat_c = actor.skills["actives.shieldwall"].fat if has_sw_sk else 15
        can_sw_wait = has_sw_sk and (my_ap_eff >= first_ap_stat + sw_ap_c) and (avail_fat >= first_fat_stat + sw_fat_c)

        # Scan enemies within dist == 2 (P4v2/v3 strict 1-step clash!) or dist == 2..3 (P4v1)
        p4_val = self.p.get("g70_first_strike_vs_counter_ev", 0.0)
        p4_v2 = p4_val >= 1.5
        p4_v3 = p4_val >= 2.5
        max_scan_d = 2 if p4_v2 else 3
        d23_enemies = [e for e in active_e if 2 <= b.tile_dist(my_t, e.tile) <= max_scan_d]
        if not d23_enemies:
            return res
        # P4v2/v3: Never wait if an unengaged enemy 2-tile polearm is within 3..4 tiles — proactively close in!
        if p4_v2 and any(
            not pe.is_armed_ranged and not pe.is_stunned and pe.ideal_range >= 2
            and b.zoc_count_at(pe.tile, pe.side) == 0 and b.tile_dist(my_t, pe.tile) <= (4 if p4_v3 else 3)
            for pe in active_e
        ):
            return res
        # P4v3/v4: User rule — against unpinned enemy ranged within 9 tiles OR without local numerical superiority (3-tile pocket), close in instead of waiting!
        p4_v4 = p4_val >= 3.5
        if p4_v4 and b.round > 5 and actor.ap_max > 8:
            return res
        if p4_v3:
            has_live_rng_9 = any(
                re.is_armed_ranged and not re.is_stunned and b.has_usable_ammo(re)
                and b.zoc_count_at(re.tile, re.side) == 0 and b.tile_dist(my_t, re.tile) <= 9
                for re in active_e
            )
            if has_live_rng_9:
                return res
            loc_allies_3 = sum(
                1 for al in b.actors
                if al.alive and al.side == actor.side and al.morale != MORALE_FLEEING
                and not al.is_stunned and not al.is_armed_ranged and "isChief" not in al.flags
                and b.tile_dist(my_t, al.tile) <= 3
            )
            loc_enemies_3 = sum(
                1 for oe in active_e
                if not oe.is_armed_ranged and not oe.is_stunned and b.tile_dist(my_t, oe.tile) <= 3
            )
            if loc_allies_3 <= loc_enemies_3:
                return res

        # Immediate disqualifiers: if ANY reachable dist==2..3 target is pinned, already acted, fleeing, ranged, caster, rooted, or 2-tile polearm -> do NOT wait!
        caster_sids = ("actives.raise_undead", "actives.horror", "actives.miasma", "actives.hex", "actives.root", "actives.sleep")
        vips = [br for br in bros if br.uid != actor.uid and (br.is_armed_ranged or "isChief" in br.flags)]
        move_costs = actor.move_ap_costs()
        my_msk = actor.effective_msk()
        my_mdef = actor.effective_mdef()
        my_raw_dmg = 0.5 * float(w.dmg_min + w.dmg_max) if w is not None else 30.0
        my_ign = float(w.dir_mult) if w is not None else 0.30
        my_eff_hp = max(15.0, float(actor.hp) + 0.45 * float(actor.body_armor))

        best_ev_step = -9999.0
        best_ev_wait = -9999.0
        best_wait_ev_step = -9999.0
        best_tuple = None
        best_kill_exc = False
        must_step_hard = False

        # Compute pre-slot wait penalties once (incremental arrow exposure, not double-counting shooters who fire either way!)
        shooters_before = 0
        if before_enemies is not None:
            shooters_before = self._count_threatening_shooters_before_slot(b, actor, before_enemies)
        elif e_proj > 0.01:
            shooters_before = sum(
                1 for e in active_e
                if e.is_armed_ranged and not e.is_turn_done and b.has_usable_ammo(e)
                and b.zoc_count_at(e.tile, e.side) == 0 and b.tile_dist(my_t, e.tile) <= 9
                and not self._has_ranged_cover_against(b, my_t, actor, e.tile)
            )
        has_rel = "perk.relentless" in actor.perks
        my_init = actor.effective_initiative()
        my_next_wait = my_init if has_rel else (my_init * 0.75)
        cross_cnt = self._count_wait_crossover_threats(b, actor, active_e, my_init, my_next_wait, has_rel)
        pen_wait = (
            float(shooters_before) * (2.0 if actor.has_shield else 6.0)
            + float(cross_cnt) * (0.0 if has_rel else (5.0 if is_undead_me else 9.5))
        )

        # Enemy only counts as "camping" if light-melee volley rush (`Goblin22`); melee enemies already at d=2..3 WILL close!
        e_strong_m = sum(1 for ae in active_e if not ae.is_armed_ranged and (ae.hp_max >= 90 or (ae.main is not None and ae.main.is_2h)))
        enemy_camping = e_proj >= 10.0 and e_strong_m <= 4

        for e in d23_enemies:
            d_me = b.tile_dist(my_t, e.tile)
            e_lvl = int(b.levels[e.tile])
            best_my_dest = -1
            best_my_sap = 99
            best_my_sfat = 99
            best_my_steps = 1 if d_me == 2 else 2
            best_my_adj_a = 0
            best_e_sap = 99
            best_e_sfat = 99
            best_e_dest_lvl = my_lvl

            e_mcosts = e.move_ap_costs()
            if d_me == 2:
                # Exact 1-step common neighbor check (at most 2 hexes!)
                for d0 in range(6):
                    nb = int(b.neighbors[my_t, d0])
                    if nb < 0 or b.tile_dist(nb, e.tile) != 1:
                        continue
                    if b.occ_actor[nb] >= 0 or b.static_blocked[nb] == 1 or b.hazard_turns[nb] > 0:
                        continue
                    n_lvl = int(b.levels[nb])
                    if abs(n_lvl - my_lvl) <= actor.max_trav_lvl and abs(n_lvl - e_lvl) <= pri_sk.max_lvl:
                        s_ap = int(move_costs[b.tile_types[nb]]) + max(0, n_lvl - my_lvl) * actor.lvl_ap
                        s_fat = int(actor.fat_costs[b.tile_types[nb]]) + max(0, n_lvl - my_lvl) * actor.lvl_fat
                        if s_ap < best_my_sap:
                            best_my_sap = s_ap
                            best_my_sfat = s_fat
                            best_my_dest = nb
                    if abs(n_lvl - e_lvl) <= e.max_trav_lvl and abs(n_lvl - my_lvl) <= 1:
                        es_ap = int(e_mcosts[b.tile_types[nb]]) + max(0, n_lvl - e_lvl) * e.lvl_ap
                        es_fat = int(e.fat_costs[b.tile_types[nb]]) + max(0, n_lvl - e_lvl) * e.lvl_fat
                        if es_ap < best_e_sap:
                            best_e_sap = es_ap
                            best_e_sfat = es_fat
                            best_e_dest_lvl = n_lvl
            else:
                # Exact pure O(1) 2-step bridge `my_t -> mid (dist 2 from e) -> dest (dist 1 from e)`
                for d0 in range(6):
                    mid = int(b.neighbors[my_t, d0])
                    if mid < 0 or b.tile_dist(mid, e.tile) != 2:
                        continue
                    if b.occ_actor[mid] >= 0 or b.static_blocked[mid] == 1 or b.hazard_turns[mid] > 0:
                        continue
                    m_lvl = int(b.levels[mid])
                    for d1 in range(6):
                        dest2 = int(b.neighbors[mid, d1])
                        if dest2 < 0 or b.tile_dist(dest2, e.tile) != 1:
                            continue
                        if b.occ_actor[dest2] >= 0 or b.static_blocked[dest2] == 1 or b.hazard_turns[dest2] > 0:
                            continue
                        d2_lvl = int(b.levels[dest2])
                        if (
                            abs(m_lvl - my_lvl) <= actor.max_trav_lvl
                            and abs(d2_lvl - m_lvl) <= actor.max_trav_lvl
                            and abs(d2_lvl - e_lvl) <= pri_sk.max_lvl
                            and b.zoc_count_at(mid, actor.side) == 0
                        ):
                            s_ap = (
                                int(move_costs[b.tile_types[mid]]) + max(0, m_lvl - my_lvl) * actor.lvl_ap
                                + int(move_costs[b.tile_types[dest2]]) + max(0, d2_lvl - m_lvl) * actor.lvl_ap
                            )
                            s_fat = (
                                int(actor.fat_costs[b.tile_types[mid]]) + max(0, m_lvl - my_lvl) * actor.lvl_fat
                                + int(actor.fat_costs[b.tile_types[dest2]]) + max(0, d2_lvl - m_lvl) * actor.lvl_fat
                            )
                            if s_ap < best_my_sap:
                                best_my_sap = s_ap
                                best_my_sfat = s_fat
                                best_my_dest = dest2
                        if (
                            abs(d2_lvl - e_lvl) <= e.max_trav_lvl
                            and abs(m_lvl - d2_lvl) <= e.max_trav_lvl
                            and abs(m_lvl - my_lvl) <= 1
                            and b.zoc_count_at(dest2, e.side) == 0
                        ):
                            es_ap = (
                                int(e_mcosts[b.tile_types[dest2]]) + max(0, d2_lvl - e_lvl) * e.lvl_ap
                                + int(e_mcosts[b.tile_types[mid]]) + max(0, m_lvl - d2_lvl) * e.lvl_ap
                            )
                            es_fat = (
                                int(e.fat_costs[b.tile_types[dest2]]) + max(0, d2_lvl - e_lvl) * e.lvl_fat
                                + int(e.fat_costs[b.tile_types[mid]]) + max(0, m_lvl - d2_lvl) * e.lvl_fat
                            )
                            if es_ap < best_e_sap:
                                best_e_sap = es_ap
                                best_e_sfat = es_fat
                                best_e_dest_lvl = m_lvl

            if best_my_dest < 0:
                continue
            d_lvl_m = int(b.levels[best_my_dest])
            best_my_adj_a = sum(
                1 for da in range(6)
                if b.neighbors[best_my_dest, da] >= 0 and b.occ_actor[b.neighbors[best_my_dest, da]] >= 0
                and b.occ_actor[b.neighbors[best_my_dest, da]] != actor.uid
                and b.actors[b.occ_actor[b.neighbors[best_my_dest, da]]].side == actor.side
                and abs(int(b.levels[b.neighbors[best_my_dest, da]]) - d_lvl_m) <= 1
            )

            # Screen Integrity check: only flag if `e` is <= 4 tiles from a VIP AND has an unblocked bypass hex around our ZoC!
            if backline_breach:
                res["screen_breach_risk"] = True
                must_step_hard = True
            elif not e.is_armed_ranged and not e.is_stunned and not e.is_rooted and b.zoc_count_at(e.tile, e.side) == 0:
                for vp in vips:
                    d_ev = b.tile_dist(e.tile, vp.tile)
                    if d_ev <= 4:
                        has_bypass = any(
                            b.neighbors[e.tile, db] >= 0
                            and b.occ_actor[b.neighbors[e.tile, db]] < 0
                            and b.static_blocked[b.neighbors[e.tile, db]] == 0
                            and b.tile_dist(b.neighbors[e.tile, db], vp.tile) < d_ev
                            and b.tile_dist(b.neighbors[e.tile, db], my_t) > 1
                            and b.zoc_count_at(b.neighbors[e.tile, db], e.side) == 0
                            for db in range(6)
                        )
                        if has_bypass:
                            res["screen_breach_risk"] = True
                            must_step_hard = True
                            break

            # Evaluate our step-strike capability into `best_my_dest`
            ap_after = my_ap_eff - best_my_sap
            fat_after = avail_fat - best_my_sfat
            if ap_after >= 0 and fat_after >= 0:
                first_ap_step, first_fat_step = b.effective_skill_cost(actor, pri_sk, add_tiles=best_my_steps, dest_tile=best_my_dest)
                n_step = self._calc_swings_o1(ap_after, fat_after, first_ap_step, first_fat_step, base_atk_ap, base_atk_fat)
                can_sw_step = has_sw_sk and (ap_after >= first_ap_step + sw_ap_c) and (fat_after >= first_fat_step + sw_fat_c)
            else:
                n_step = 0
                can_sw_step = False

            # Enemy effective AP/Fat when `e` acts this round (unstarted Phase-1 enemies will refill to `dynamic_ap_max()`!)
            e_ap_eff = e.dynamic_ap_max() if (not e.is_turn_done and not e.wait_spent) else e.ap
            e_fat_eff = (max(0, e.fat - e.fat_rec) if (not e.is_turn_done and not e.wait_spent) else e.fat) if e.uses_fatigue() else 0
            e_zoc = b.zoc_count_at(e.tile, e.side)
            e_is_caster = any(sid in e.skills for sid in caster_sids)
            e_wont_close = (
                e_zoc > 0
                or e.is_turn_done
                or e.is_stunned
                or e.is_rooted
                or e.is_armed_ranged
                or e_is_caster
                or e.ideal_range >= 2
                or e_ap_eff < best_e_sap
                or best_e_sap >= 99
            )

            # Pure O(1) damage & hit math
            lvl_step_mod = 10 if d_lvl_m > e_lvl else (-10 if d_lvl_m < e_lvl else 0)
            lvl_wait_mod = 10 if my_lvl > best_e_dest_lvl else (-10 if my_lvl < best_e_dest_lvl else 0)
            e_mdef = e.effective_mdef()
            h_us_step = max(5, min(95, int(round(my_msk + lvl_step_mod - e_mdef)))) / 100.0
            h_us_wait = max(5, min(95, int(round(my_msk + lvl_wait_mod - e_mdef)))) / 100.0
            us_eff_dmg = my_raw_dmg * (0.45 + 0.55 * my_ign) if e.body_armor >= 80 else my_raw_dmg * 0.90
            d_us_step = h_us_step * us_eff_dmg
            d_us_wait = h_us_wait * us_eff_dmg
            e_eff_hp = max(15.0, float(e.hp) + 0.35 * float(e.body_armor))
            p_kill_step = min(1.0, (float(n_step) * d_us_step) / e_eff_hp) if n_step > 0 else 0.0

            if p_kill_step >= 0.75 and best_my_adj_a >= 1 and n_step > 0:
                best_kill_exc = True

            # Anti-Protrusion guard: penalize stepping onto an isolated tile exposed to >= 2 enemies
            pot_e_surr = sum(
                1 for oe in active_e
                if oe.uid != e.uid and not oe.is_armed_ranged and not oe.is_stunned and b.tile_dist(best_my_dest, oe.tile) <= 2
            )
            anti_prot_pen = (22.0 + 8.0 * float(pot_e_surr - 2)) if (best_my_adj_a == 0 and pot_e_surr >= 2) else 0.0

            if e_wont_close:
                # Non-closing enemy (ranged/caster/pinned/acted/2-tile): only compete via its actual `EV_step` (hard-step if high-value archer/caster/2-tile at d==2!)
                if n_step > 0:
                    if d_me == 2 and (e.is_armed_ranged or e_is_caster or e.ideal_range >= 2 or p_kill_step >= 0.65):
                        must_step_hard = True
                    hvt_b = 22.0 if (e.is_armed_ranged or e_is_caster) else (8.0 if e.ideal_range >= 2 else 0.0)
                    ev_step_nc = float(n_step) * d_us_step + hvt_b - anti_prot_pen
                    if ev_step_nc > best_ev_step:
                        best_ev_step = ev_step_nc
                continue

            # Enemy attack counts (stationary vs after stepping `best_e_sap` into us)
            e_pri = self._best_primary_attack_skill(e)
            e_atk_ap = (e_pri.ap if (e_pri is not None and e_pri.ap > 0) else (6 if (e.main is not None and e.main.is_2h) else 4))
            e_atk_fat = (e_pri.fat if (e_pri is not None and e_pri.fat > 0) else (15 if e_atk_ap >= 6 else 10))
            e_avail_fat = max(0, e.fat_max - e_fat_eff) if e.uses_fatigue() else 999
            m_stat = self._calc_swings_o1(e_ap_eff, e_avail_fat, e_atk_ap, e_atk_fat, e_atk_ap, e_atk_fat)
            m_move = self._calc_swings_o1(max(0, e_ap_eff - best_e_sap), max(0, e_avail_fat - best_e_sfat), e_atk_ap, e_atk_fat, e_atk_ap, e_atk_fat)

            e_msk = e.effective_msk()
            h_e_stat = max(5, min(95, int(round(e_msk - lvl_step_mod - my_mdef)))) / 100.0
            h_e_move = max(5, min(95, int(round(e_msk - lvl_wait_mod - my_mdef)))) / 100.0
            e_raw = 0.5 * float(e.main.dmg_min + e.main.dmg_max) if e.main is not None else 35.0
            e_ign = float(e.main.dir_mult) if e.main is not None else 0.30
            e_eff_dmg = e_raw * (0.45 + 0.55 * e_ign) if actor.body_armor >= 80 else e_raw * 0.90
            d_e_stat = h_e_stat * e_eff_dmg
            d_e_move = h_e_move * e_eff_dmg

            # Probability enemy kills/cripples/stuns us before our Phase-2 counter
            cc_risk = 0.16 if ("actives.knock_out" in e.skills or "actives.strike_down" in e.skills or "actives.charge" in e.skills) else 0.0
            if is_undead_me:
                p_crit_me = min(0.85, (float(m_move) * d_e_move) / my_eff_hp * 0.65 + (0.08 if "actives.charge" in e.skills else 0.0))
            else:
                p_crit_me = min(0.92, (float(m_move) * d_e_move) / my_eff_hp * (1.25 if actor.hp_pct < 0.60 else 1.05) + cc_risk)

            ev_step = float(n_step) * d_us_step - (1.0 - p_kill_step) * float(m_stat) * d_e_stat - anti_prot_pen
            sw_wait_b = (0.30 * float(m_move) * d_e_move + 6.0) if (can_sw_wait and not can_sw_step) else 0.0
            ev_wait = (1.0 - p_crit_me) * float(n_wait_base) * d_us_wait - float(m_move) * d_e_move + sw_wait_b - pen_wait

            if ev_step > best_ev_step:
                best_ev_step = ev_step
            if ev_wait > best_ev_wait:
                best_ev_wait = ev_wait
                best_wait_ev_step = ev_step
                best_tuple = (n_step, n_wait_base, m_stat, m_move, p_kill_step, best_my_adj_a)

        res["allow_kill_exc"] = best_kill_exc
        if best_tuple is None:
            return res

        n_s, n_w, m_s, m_m, pk_s, adj_a = best_tuple
        res["contested"] = True
        res["n_step"] = n_s
        res["n_wait"] = n_w
        res["m_stat"] = m_s
        res["m_move"] = m_m
        res["ev_step"] = best_ev_step
        res["ev_wait"] = best_ev_wait
        res["p_kill_step"] = pk_s
        res["adj_allies_dest"] = adj_a
        if p4_v2:
            # P4v2: Require zero unshielded pre-slot shooter exposure AND genuine discrete attack-economy edge!
            sh_ok = (shooters_before == 0) or (actor.has_shield and shooters_before <= 1)
            swing_edge = (n_s == 0 and n_w >= 1) or ((n_w - n_s) + (m_s - m_m) >= 2) or (can_sw_wait and actor.ap_max <= 8 and m_s > m_m)
            if (
                sh_ok
                and swing_edge
                and not must_step_hard
                and not enemy_camping
                and pk_s < 0.65
                and best_ev_wait > best_ev_step + 4.0
            ):
                res["recommend_wait"] = True
        elif (
            not must_step_hard
            and not enemy_camping
            and pk_s < 0.65
            and best_ev_wait > best_ev_step + 2.0
        ):
            res["recommend_wait"] = True
        return res

    def _is_uphill_melee_trap(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        dest_tile: int,
        fl_st: dict,
        can_attack_after: bool,
    ) -> bool:
        """Exact port of `isUphillMeleeTrap` (`wait_and_hold.nut:470-540` & `hooks_movement_and_stance.nut:363-381`)."""
        if actor.is_armed_ranged or "isChief" in actor.flags or dest_tile == actor.tile:
            return False
        active_e = fl_st["active_e"]
        if (
            getattr(b, "_fl_stall_broken", False)
            or fl_st["reg"] == "CRUSHING"
            or (fl_st["reg"] == "FAVORABLE" and len(active_e) <= 5)
            or b.round >= 9
            or fl_st["e_proj"] > fl_st["p_rng"] + 2.0
            or len(active_e) <= 3
        ):
            return False
        chief_t = next((br.tile for br in fl_st["bros"] if "isChief" in br.flags), -1)
        d_lvl = int(b.levels[dest_tile])
        for d0 in range(6):
            adj = int(b.neighbors[dest_tile, d0])
            if adj < 0 or b.occ_actor[adj] < 0:
                continue
            a_lvl = int(b.levels[adj])
            if a_lvl <= d_lvl or abs(a_lvl - d_lvl) > 1:
                continue
            occ = b.actors[b.occ_actor[adj]]
            if not occ.alive or occ.side == actor.side or occ.morale == MORALE_FLEEING or occ.is_stunned or occ.is_armed_ranged:
                continue
            if any(sid in occ.skills for sid in ("actives.raise_undead", "actives.horror", "actives.miasma", "actives.hex", "actives.root", "actives.sleep")):
                continue
            if (chief_t >= 0 and b.tile_dist(adj, chief_t) <= 2) or occ.hp <= 24:
                continue
            return True
        if not can_attack_after or actor.has_shield:
            for foe in active_e:
                if foe.is_armed_ranged or foe.ideal_range < 2 or foe.is_stunned:
                    continue
                fl = int(b.levels[foe.tile])
                if fl > d_lvl and abs(fl - d_lvl) <= 1 and b.zoc_count_at(foe.tile, foe.side) == 0 and b.tile_dist(dest_tile, foe.tile) <= 2:
                    return True
        return False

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
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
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
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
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

    def _count_wait_crossover_threats(
        self,
        b: HeadlessBattle,
        actor: ActorState,
        enemies: List[ActorState],
        my_init: float,
        my_next_wait: float,
        has_rel: bool,
    ) -> int:
        """Count nearby (`d <= 4`) melee enemies who overtake `actor` in R+1 (including Gen 64 `Adrenaline` preemption!)."""
        anti_adr = self.p.get("g64_anti_adrenaline_sync", 0.0) >= 0.5
        crossovers = 0
        for ce in enemies:
            if ce.is_armed_ranged:
                continue
            d_ce = b.tile_dist(actor.tile, ce.tile)
            if d_ce > 4:
                continue
            if anti_adr and d_ce <= 3 and "effects.adrenaline" not in actor.effects:
                if "effects.adrenaline" in ce.effects:
                    crossovers += 1
                    continue
            if not has_rel:
                ce_next = ce.effective_initiative() * (0.75 if (ce.wait_spent and "perk.relentless" not in ce.perks) else 1.0)
                if my_next_wait < ce_next < my_init:
                    crossovers += 1
        return crossovers

    def _should_r1_phase1_wait(self, b: HeadlessBattle, actor: ActorState) -> str:
        """Return `'WAIT'` or `''` using exact pre-slot TurnSequenceBar & Next-Round Crossover checks."""
        if actor.wait_spent or actor.is_summon or actor.is_lich:
            return ""
        w1 = self.p.get("w1_guard_mid_last", 0.0) >= 0.5
        w2 = self.p.get("w2_uphill_relent_bait", 0.0) >= 0.5
        w3 = self.p.get("w3_outnum_polearm_sync", 0.0) >= 0.5
        w5 = self.p.get("w5_decisive_r1_nowait", 0.0) >= 0.5

        # W1 Guard A: Never spend Wait mid-turn after spending AP or moving (preserves Tempo, Vigorous Assault, Reach!)
        # Gen 65 (`g65_opening_slot_match`): Ranged shooters who just climbed a 1-step opening high-ground perch in R1
        # while retaining full `shoot_ap` MAY still Wait in Phase 1 so charging enemies walk into closer Phase-2 range!
        use_g65_slot = self.p.get("g65_opening_slot_match", 0.0) >= 0.5 and any(a.alive and a.side == 0 and "isChief" in a.flags for a in b.actors)
        rng_perch_ready = (
            use_g65_slot
            and b.round == 1
            and actor.is_armed_ranged
            and actor.main is not None
            and getattr(actor, "_opening_fb_round", -1) == 1
            and actor.ap >= (3 if actor.main.is_xbow else 4)
        )
        if w1 and not rng_perch_ready and (actor.ap < actor.ap_max or actor.tiles_moved_this_turn > 0):
            return ""
        use_g63_coord = self.p.get("g63_s11_rng_filter", self.p.get("g63_ally_wait_coord", 0.0)) >= 0.5
        if use_g63_coord and any(b.actors[eid].alive and b.tile_dist(actor.tile, b.actors[eid].tile) == 1 for eid in actor.exploit_opponents):
            return ""
        enemies = [e for e in b.actors if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING]
        if b.round <= 2 and self.p.get("g63_distance_hold_discipline", 0.0) >= 0.5:
            enemies = [e for e in enemies if b.is_visible_to_player(e)]
        pub_w = b.get_public_hostile_info()
        # `bgp_autopilot_frontline.nut:276`: Unshielded melee yields R1 Phase 1 to unacted nearby shieldbearer/Mentor even when `1..2` scouts are visible in heavy fog (`has_undiscovered`)!
        if len(enemies) <= 2:
            if (
                len(enemies) >= 1
                and b.round == 1
                and pub_w["has_undiscovered"]
                and not actor.has_shield
                and not actor.is_armed_ranged
                and "isChief" not in actor.flags
                and b.zoc_count_at(actor.tile, actor.side) == 0
                and actor.ap >= 4
                and not self._has_same_turn_melee_strike(b, actor, enemies)
            ):
                _, bef_al_f, tot_bef_f = self._inspect_pre_slot_turn_queue(b, actor)
                if tot_bef_f > 0:
                    has_sh_or_m = any(
                        (a.has_shield or a.is_lich) and b.tile_dist(actor.tile, a.tile) <= 4
                        for a in bef_al_f
                    ) or any(
                        c.alive and c.side == 0 and "isChief" in c.flags and not c.is_turn_done and c.ap >= 4
                        and b.tile_dist(actor.tile, c.tile) <= 6
                        and (not b.lich_deployed or (b.zombie_free_left + b.skel_free_left) > 0)
                        for c in b.actors
                    )
                    if has_sh_or_m:
                        return "WAIT"
            return ""
        before_enemies, before_allies, total_before = self._inspect_pre_slot_turn_queue(b, actor)
        has_phase1_left = any(
            b.actors[q].alive and not b.actors[q].is_turn_done and not b.actors[q].wait_spent and q != actor.uid
            for q in b.turn_queue
        )
        # W1 Guard B (`wait_and_hold.nut:990`): require `!tb.HasAnyoneLeftInPhase1 || tb.TotalAfterMe <= 0`!
        if w1 and (total_before == 0 or not has_phase1_left):
            return ""
        # W1 Guard C / W5: Never wipe `perk.rf_decisive` stacks on Round 2+ (or Round 1+ when `w5` lets Marshal advance without Waiting!)
        if "perk.rf_decisive" in actor.perks and (w5 or (w1 and b.round >= 2)):
            return ""
        if self.p.get("morale_regime_v2", 0.0) >= 0.5 and b.round >= 2:
            reg_w, _, _, _ = self._assess_morale_regime(b)
            if reg_w == "CRUSHING" or (reg_w == "FAVORABLE" and len(enemies) <= 4) or b.round >= 10:
                return ""

        min_ed = min(b.tile_dist(actor.tile, e.tile) for e in enemies)

        # Outnumbered R2 Phase-1 Tank-First Sync (`wait_and_hold.nut:1208`: strictly `ideal_range == 1` & `EngagedBrothers == 0`):
        if (
            b.round == 2
            and self.p["outnum_tank_sync"] >= 0.5
            and not actor.has_shield
            and not actor.is_armed_ranged
            and "isChief" not in actor.flags
            and actor.ideal_range == 1
            and b.zoc_count_at(actor.tile, actor.side) == 0
            and not any(a.alive and a.side == 0 and a.faction == 1 and not a.is_summon and b.zoc_count_at(a.tile, 0) > 0 for a in b.actors)
        ):
            p_bros = sum(1 for a in b.actors if a.alive and a.side == 0 and not a.is_summon and not a.is_lich)
            if p_bros <= len(enemies) * 0.70 and min_ed >= 3:
                if not self._has_same_turn_melee_strike(b, actor, enemies):
                    tank_pool = before_allies if w1 else [a for a in b.actors if a.alive and a.side == 0 and not a.is_turn_done]
                    has_unacted_tank = any(
                        (a.has_shield or a.is_lich) and b.tile_dist(actor.tile, a.tile) <= (4 if w3 else 3)
                        for a in tank_pool
                    )
                    if has_unacted_tank:
                        return "WAIT"

        # Gen 70 (P4): Two-layer Formation Sync (`COUNTER_HOLD`) + Pure O(1) First-Strike vs Counter-Attack EV Wait
        if (
            self.p.get("g70_first_strike_vs_counter_ev", 0.0) >= 0.5
            and 2 <= b.round <= 9
            and "isChief" not in actor.flags
            and not actor.is_armed_ranged
            and b.zoc_count_at(actor.tile, actor.side) == 0
            and actor.ap >= actor.ap_max
            and actor.tiles_moved_this_turn == 0
            and "perk.rf_decisive" not in actor.perks
            and total_before > 0
            and has_phase1_left
        ):
            fl_p4 = self._assess_frontline_state(b)
            if fl_p4.get("squad_contact_mode") == "COUNTER_HOLD" and not fl_p4["backline_breach"]:
                if actor.ideal_range == 1:
                    ev_p4c = self._eval_first_strike_vs_counter_ev(
                        b, actor, fl_p4["active_e"], fl_p4["bros"], fl_p4["backline_breach"],
                        fl_p4["e_proj"], fl_p4["p_proj"], fl_p4["ranged_adv"], fl_p4["no_enemy_ranged"],
                        before_enemies=before_enemies, company_vote=False,
                    )
                    if not ev_p4c["screen_breach_risk"] and not ev_p4c["allow_kill_exc"]:
                        return "WAIT"
                elif actor.ideal_range >= 2:
                    if not self._has_non_protruding_reach2_strike(b, actor, fl_p4["active_e"], fl_p4["front_min_dist"]):
                        return "WAIT"
            elif (
                actor.ideal_range == 1
                and len(before_enemies) > 0
                and not fl_p4.get("stall_broken", False)
                and not fl_p4["backline_breach"]
                and fl_p4["reg"] != "CRUSHING"
            ):
                ev_p4 = self._eval_first_strike_vs_counter_ev(
                    b, actor, fl_p4["active_e"], fl_p4["bros"], fl_p4["backline_breach"],
                    fl_p4["e_proj"], fl_p4["p_proj"], fl_p4["ranged_adv"], fl_p4["no_enemy_ranged"],
                    before_enemies=before_enemies, company_vote=False,
                )
                if ev_p4["recommend_wait"]:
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
                    crossover_threats = self._count_wait_crossover_threats(b, actor, enemies, my_init, my_next_wait, has_rel)
                    has_uphill_p1_melee = any(
                        not me.wait_spent
                        and not me.is_armed_ranged
                        and not me.is_rooted
                        and b.zoc_count_at(me.tile, me.side) == 0
                        and int(b.levels[me.tile]) > int(b.levels[actor.tile])
                        and 2 <= b.tile_dist(actor.tile, me.tile) <= 4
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
                    if (has_uphill_p1_melee and crossover_threats == 0) or is_7ap_2h_no_step_strike:
                        return "WAIT"

        # Gen 77 (#5 `g77_r05_slow_zombie_surround_wait`):
        # (a) Against slow zombies (init <= 55, no ranged pressure) at dist 2..3, Wait so zombies walk in and burn AP -> double-turn counter-strike!
        # (b) Same-turn surround Wait: before stepping in without a kill, if >=1 unacted Phase-1 melee ally can also engage the same target, Wait to eat full surround hit bonus!
        if (
            self.p.get("g77_r05_slow_zombie_surround_wait", 0.0) >= 0.5
            and 1 <= b.round <= 6
            and "isChief" not in actor.flags
            and not actor.is_armed_ranged
            and b.zoc_count_at(actor.tile, actor.side) == 0
            and actor.ap >= actor.ap_max
            and actor.tiles_moved_this_turn == 0
            and "perk.rf_decisive" not in actor.perks
            and len(before_enemies) + len(before_allies) > 0
        ):
            shooters_r05 = self._count_threatening_shooters_before_slot(b, actor, before_enemies)
            if shooters_r05 == 0:
                my_init_5 = actor.effective_initiative()
                has_rel_5 = "perk.relentless" in actor.perks
                my_next_5 = my_init_5 if has_rel_5 else (my_init_5 * 0.75)
                cross_5 = self._count_wait_crossover_threats(b, actor, enemies, my_init_5, my_next_5, has_rel_5)
                if cross_5 == 0:
                    # (a) Slow-zombie counter-charge wait (dist 2..3, zombies haven't acted yet)
                    slow_z_before = [
                        e for e in before_enemies
                        if not e.wait_spent and "undead" in e.flags and not e.is_armed_ranged and not e.is_rooted
                        and e.effective_initiative() <= 55 and b.zoc_count_at(e.tile, e.side) == 0
                        and 2 <= b.tile_dist(actor.tile, e.tile) <= 3
                    ]
                    if slow_z_before and not self._has_same_turn_melee_strike(b, actor, enemies):
                        return "WAIT"
                    # (b) Same-turn surround wait: approaching dist 2..3 enemy while an unacted melee ally is also within dist 2 of that enemy
                    if b.round >= 2 and not actor.has_shield and actor.ideal_range == 1 and before_allies:
                        cand_foes_5 = [
                            e for e in enemies
                            if not e.is_armed_ranged and 2 <= b.tile_dist(actor.tile, e.tile) <= 3
                            and b.zoc_count_at(e.tile, e.side) < 2 and e.hp > 35
                        ]
                        if cand_foes_5 and any(
                            not a.is_armed_ranged and not a.wait_spent and a.ap >= 6
                            and any(b.tile_dist(a.tile, cf.tile) <= 2 for cf in cand_foes_5)
                            for a in before_allies
                        ):
                            return "WAIT"

        # Gen 77 (#10 `g77_r10_anti_ranged_staggered_open`): On R1 against heavy ranged camps (>=3 visible shooters) with Pale Mentor present,
        # let non-ranged squad Wait in Phase 1 so enemies push forward & Mentor double-summons screen the R1 volley!
        if (
            self.p.get("g77_r10_anti_ranged_staggered_open", 0.0) >= 0.5
            and b.round == 1
            and "isChief" not in actor.flags
            and not actor.is_armed_ranged
            and b.zoc_count_at(actor.tile, actor.side) == 0
            and actor.ap >= actor.ap_max
            and actor.tiles_moved_this_turn == 0
            and "perk.rf_decisive" not in actor.perks
            and len(before_enemies) > 0
            and any(a.alive and a.side == 0 and "isChief" in a.flags for a in b.actors)
            and sum(1 for e_s in enemies if e_s.is_armed_ranged and b.has_usable_ammo(e_s)) >= 3
        ):
            return "WAIT"

        if b.round != 1:
            return ""
        if "isChief" in actor.flags:
            return ""
        if w1 and len(before_enemies) == 0:
            return ""

        # R1 Phase-1 Ranged evaluation:
        # - If a high-quality or lethal shot is already available, fire immediately.
        # - Gen 65 (`g65_opening_slot_match`): When enemies are predicted to charge actively (Undead/Orcs/Barbarians
        #   or outgunned mixed camps where `ranged_adv` holds) and unwaited Phase-1 enemies remain (`min_melee_d >= 4`),
        #   Wait in Phase 1 if current best shot is only a low-probability long-range poke (`< 52%` hit, `dist >= 6`, non-lethal)
        #   so enemies close distance in Phase 1 before our archer fires from high/flat ground in Phase 2!
        if actor.is_armed_ranged and b.zoc_count_at(actor.tile, actor.side) == 0 and b.has_usable_ammo(actor):
            w_r = actor.main
            if w_r is not None and (not (w_r.is_xbow or w_r.is_firearm) or w_r.is_loaded):
                rng_sks = [sk for sk in actor.skills.values() if sk.is_atk and sk.is_ranged and actor.ap >= sk.ap and (actor.fat_max - actor.fat) >= sk.fat]
                max_sk_r = max((sk.max_r for sk in rng_sks), default=w_r.r_max)
                min_sk_r = min((sk.min_r for sk in rng_sks), default=w_r.r_min)
                has_live_shot = False
                best_hit_now = 0
                min_tgt_d = 99
                can_kill_now = False
                for e in enemies:
                    if use_g63_coord and (e.cls in ("ghost", "rf_banshee") or "ghost" in e.flags):
                        continue
                    d_re = b.tile_dist(actor.tile, e.tile)
                    eff_rm = max_sk_r + (max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile])) if max_sk_r >= 4 else 0)
                    if min_sk_r <= d_re <= eff_rm and has_line_of_sight(
                        actor.tile, e.tile, b.eff_vision(actor.tile, e.tile, actor.vision),
                        b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup
                    ):
                        has_live_shot = True
                        min_tgt_d = min(min_tgt_d, d_re)
                        if use_g65_slot:
                            for rsk in rng_sks:
                                r_eff_m = rsk.max_r + (max(0, int(b.levels[actor.tile]) - int(b.levels[e.tile])) if rsk.max_r >= 4 else 0)
                                if rsk.min_r <= d_re <= r_eff_m:
                                    hc = b.calc_hitchance(actor, e, rsk)
                                    best_hit_now = max(best_hit_now, hc)
                                    if b.expected_damage_against(actor, e, rsk)[0] * 1.10 >= e.hp and hc >= 35:
                                        can_kill_now = True
                if has_live_shot:
                    if use_g65_slot and "perk.rf_decisive" not in actor.perks and any(not se.wait_spent for se in before_enemies):
                        fl_rng_w = self._assess_frontline_state(b)
                        min_m_rw = min((b.tile_dist(actor.tile, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
                        if (
                            min_m_rw >= 4
                            and self._enemy_will_charge_r1(fl_rng_w)
                            and not can_kill_now
                            and best_hit_now < 58
                            and min_tgt_d >= 6
                            and not (actor.ap >= 8 and w_r.is_bow and best_hit_now >= 48)
                        ):
                            b.stats["ranged_charge_waits"] += 1
                            return "WAIT"
                    return ""
            if total_before > 0 and (self._get_opening_terrain_plan(b).get("mode", "NONE") == "NONE" or rng_perch_ready):
                if rng_perch_ready:
                    b.stats["ranged_charge_waits"] += 1
                return "WAIT"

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

        fl_st_w = self._assess_frontline_state(b)
        min_melee_d = min((b.tile_dist(actor.tile, e.tile) for e in enemies if not e.is_armed_ranged), default=99)

        # Gen 70 (P1): Upgraded R1 Shieldbearer Arrow-Bait Screen + Teammate Wait (`g70_r1_shield_bait_screen`)
        p1_mode = self.p.get("g70_r1_shield_bait_screen", 0.0)
        if p1_mode >= 0.5:
            op_mode_g70 = self._get_opening_terrain_plan(b).get("mode", "NONE")
            min_req_mmd = 3 if p1_mode >= 1.5 else 4
            if (
                not actor.is_armed_ranged
                and op_mode_g70 != "FALLBACK_REAR"
                and fl_st_w["reg"] != "CRUSHING"
                and fl_st_w["engaged_bros"] == 0
                and fl_st_w["miasma_priests"] == 0
                and fl_st_w["e_proj"] >= 2.0
                and fl_st_w["e_proj"] >= fl_st_w["p_proj"]
                and min_melee_d >= min_req_mmd
                and not self._has_same_turn_melee_strike(b, actor, enemies)
            ):
                close_chg = sum(
                    1 for e in enemies
                    if "actives.charge" in e.skills and not e.is_stunned
                    and b.zoc_count_at(e.tile, e.side) == 0 and b.tile_dist(actor.tile, e.tile) <= 6
                )
                # Count ALL visible enemy shooters still to act this round (BOTH Phase 1 and waited Phase 2!)
                unacted_r1_shooters = sum(
                    1 for se in before_enemies if se.is_armed_ranged and b.has_usable_ammo(se)
                )
                if not fl_st_w["hold_line"] and close_chg < 3:
                    if (
                        actor.has_shield
                        and not actor.is_rooted
                        and actor.ranged_bait_stepped_round != 1
                        and actor.ap >= 6
                        and (unacted_r1_shooters > 0 or fl_st_w["e_proj"] >= 4.0)
                    ):
                        return "BAIT_STEP_THEN_WAIT"
                    if not actor.has_shield and unacted_r1_shooters > 0 and fl_st_w["e_proj"] >= 4.0 and min_melee_d >= 4:
                        return "WAIT"
                elif fl_st_w["hold_line"] and close_chg < 2 and min_melee_d >= 4:
                    if (
                        actor.has_shield
                        and not actor.is_rooted
                        and actor.ranged_bait_stepped_round != 1
                        and actor.ap >= 6
                        and (unacted_r1_shooters > 0 or fl_st_w["e_proj"] >= 4.0)
                    ):
                        return "BAIT_STEP_THEN_WAIT"

        # Locked Doctrine 1 (`isRangedBaitPhase1Active`, `opening_terrain.nut:1111`):
        # Enemy ranged outweighs ours -> Shieldbearers step ~2 tiles forward (`MinMelee >= 5`) then WAIT; unshielded melee WAIT!
        if (
            not actor.is_armed_ranged
            and not fl_st_w["hold_line"]
            and fl_st_w["reg"] != "CRUSHING"
            and fl_st_w["engaged_bros"] == 0
            and fl_st_w["miasma_priests"] == 0
            and fl_st_w["chargers"] < 3
            and fl_st_w["e_proj"] >= 4.0
            and fl_st_w["e_proj"] > fl_st_w["p_proj"] + 2.0
            and min_melee_d > 3
            and not self._has_same_turn_melee_strike(b, actor, enemies)
            and any(not se.wait_spent and se.is_armed_ranged for se in before_enemies)
        ):
            if (
                self.p.get("pale_formation_parity", 1.0) >= 0.5
                and actor.has_shield
                and not actor.is_rooted
                and actor.ranged_bait_stepped_round != 1
                and actor.ap >= 6
                and min_melee_d >= 5
            ):
                return "BAIT_STEP_THEN_WAIT"
            return "WAIT"

        # R1 Phase-1 Coordinated Flat Opener Wait (`wait_tank_opener` & `wait_shield_read`, `wait_and_hold.nut:1136-1200`)
        if (
            self.p["r1_even_wait"] >= 0.5
            and fl_st_w["engaged_bros"] == 0
            and fl_st_w["miasma_priests"] == 0
            and min_ed > 2
            and self._get_opening_terrain_plan(b).get("mode", "NONE") == "NONE"
        ):
            if not actor.has_shield and not actor.is_armed_ranged:
                return "WAIT"
            if (
                actor.has_shield
                and not self._has_same_turn_melee_strike(b, actor, enemies)
                and self._count_threatening_shooters_before_slot(b, actor, before_enemies) == 0
                and fl_st_w["e_proj"] < 10.0
            ):
                return "WAIT"
        return ""

    def _get_opening_terrain_plan(self, b: HeadlessBattle) -> dict:
        """1:1 Squirrel `evaluateOpeningTerrainPlan` (`SEIZE_FORWARD` / `FALLBACK_REAR` / `NONE`) for R1-R2 unengaged hills/dunes."""
        bros = [a for a in b.actors if a.alive and a.side == 0 and a.faction == 1]
        pub = b.get_public_hostile_info()
        enemies = [e for e in pub["vis_enemies"] if e.morale != MORALE_FLEEING]
        op_key = (b.round, getattr(b, "_active_persp_side", 0), len(enemies), pub["disc_alive"], pub["has_undiscovered"], sum(a.tile for a in bros))
        if getattr(b, "_opening_plan_cache_key", None) == op_key and getattr(b, "_opening_plan_cache", None) is not None:
            return b._opening_plan_cache
        plan = {"mode": "NONE", "base_lvl": 0.0, "avg_dist": 99.0, "target_lvl": 0, "fwd_tiles": set(), "rear_tiles": set(), "max_back": 1}
        if not bros or not enemies or any(b.zoc_count_at(a.tile, 0) > 0 for a in bros):
            b._opening_plan_cache_key = op_key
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
        heavy_fog_op = use_g63_op and (
            (pub["has_undiscovered"] and len(enemies) <= max(4, (len(bros) * 55) // 100))
            or (pub["disc_alive"] >= 8 and len(enemies) * 100 < pub["disc_alive"] * 55)
        )
        miasma_cnt = sum(
            1 for e in enemies
            if ("actives.miasma" in e.skills or "actives.horror" in e.skills)
            and (not use_g63_op or min((b.tile_dist(e.tile, a.tile) for a in bros), default=99) <= 7)
        )
        strong_melee = sum(1 for e in enemies if not e.is_armed_ranged and (e.hp_max >= 90 or (e.main is not None and e.main.is_2h)))
        volley_rush = e_proj >= 10.0 and strong_melee <= 4
        skel_cnt_op = sum(1 for e in enemies if "skeleton" in e.flags)
        champ_no_fb = use_g63_op and b.oath == 1 and skel_cnt_op * 2 >= len(enemies)

        can_fb_full = (not heavy_fog_op) and (not champ_no_fb) and miasma_cnt == 0 and not volley_rush and (e_proj <= 0.01 or (not pub["has_undiscovered"] and p_proj > e_proj + (1.5 if use_g63_op else 0.25)))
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
        b._opening_plan_cache_key = op_key
        b._opening_plan_cache = plan
        return plan

    def _should_flat_retreat_kite_r1(self, b: HeadlessBattle, fl_st: dict) -> bool:
        """Gen 70 (P6) + 348dd0f + Gen 72 adaptive R2 flat-ground retreat kite (with per-side per-round latch)."""
        persp_s = getattr(b, "_active_persp_side", 0)
        st_s = b._fl_by_side[persp_s] if hasattr(b, "_fl_by_side") else None
        p6_m = self.p.get("g70_flat_retreat_kite", 0.0)
        r2_m = self.p.get("g72_adaptive_r2_kite", 0.0)
        allow_r2 = b.round == 2 and r2_m >= 0.5
        if p6_m < 0.5 or (b.round != 1 and not allow_r2):
            if st_s is not None:
                st_s["flat_retreat_r1_latched"] = False
                st_s["flat_retreat_latched_round"] = -1
            return False
        if fl_st["engaged_bros"] > 0 or fl_st["miasma_priests"] > 0 or fl_st["chargers"] >= 3:
            if st_s is not None:
                st_s["flat_retreat_r1_latched"] = False
                st_s["flat_retreat_latched_round"] = -1
            return False
        if fl_st["heavy_fog_unknown"] or fl_st["backline_breach"] or fl_st["reg"] == "CRUSHING" or not fl_st["active_e"]:
            if st_s is not None:
                st_s["flat_retreat_r1_latched"] = False
                st_s["flat_retreat_latched_round"] = -1
            return False
        # Strictly flat ground (`OpeningPlan == NONE`): NEVER abandon high-ground ridge!
        if self._get_opening_terrain_plan(b).get("mode", "NONE") != "NONE":
            if st_s is not None:
                st_s["flat_retreat_r1_latched"] = False
                st_s["flat_retreat_latched_round"] = -1
            return False
        if p6_m >= 2.5 or allow_r2:
            # P6v3 & R2: Strictly pure-melee confirmed (`no_enemy_ranged`, `!has_undiscovered`), NEVER back away from Enemy Necromancer!
            if not fl_st["no_enemy_ranged"] or fl_st["has_undiscovered"]:
                if st_s is not None:
                    st_s["flat_retreat_r1_latched"] = False
                    st_s["flat_retreat_latched_round"] = -1
                return False
            if any("actives.raise_undead" in e.skills for e in fl_st["active_e"]):
                if st_s is not None:
                    st_s["flat_retreat_r1_latched"] = False
                    st_s["flat_retreat_latched_round"] = -1
                return False
        else:
            # Only when pure-melee enemy (`no_enemy_ranged`) OR clear player ranged advantage (`p_proj > e_proj + 1.5`)
            if not (fl_st["no_enemy_ranged"] or fl_st["p_proj"] > fl_st["e_proj"] + 1.5):
                if st_s is not None:
                    st_s["flat_retreat_r1_latched"] = False
                    st_s["flat_retreat_latched_round"] = -1
                return False
        bros = fl_st["bros"]
        min_fdist_req = 3 if allow_r2 else 2
        if len(bros) < 3 or fl_st["front_min_dist"] <= min_fdist_req:
            if st_s is not None:
                st_s["flat_retreat_r1_latched"] = False
                st_s["flat_retreat_latched_round"] = -1
            return False
        if allow_r2:
            if r2_m >= 2.5:
                # Mode 3.0: Large company (>= 10 bros, e.g. Scg8C / Player1) R2 flat retreat vs pure-melee with < 3 chargers (strictly protects 7-bro Chp8C/Early!)
                if len(bros) < 10 or fl_st["chargers"] >= 3:
                    if st_s is not None:
                        st_s["flat_retreat_latched_round"] = -1
                    return False
            else:
                # Mode 1.0/2.0: Strict zero-charger/adrenaline/fast guard
                has_fast_or_charger = any(
                    "actives.charge" in e.skills or "actives.adrenaline" in e.skills or e.ap_max >= 11
                    for e in fl_st["active_e"]
                )
                if has_fast_or_charger:
                    if st_s is not None:
                        st_s["flat_retreat_latched_round"] = -1
                    return False
                has_caster_b = any(self._is_caster_role(br) for br in bros)
                if r2_m < 1.5:
                    if len(bros) < 9:
                        return False
                else:
                    if not (len(bros) >= 9 or fl_st["p_proj"] >= 1.0 or has_caster_b):
                        return False
        # Sync 348dd0f: Check map-edge clearance ONLY before latching retreat for this round, using squad average X
        # so one backliner stepping to X=2 never aborts the rest of the squad mid-round!
        latched_this_rnd = (st_s is not None and st_s.get("flat_retreat_latched_round", -1) == b.round)
        if not latched_this_rnd:
            e_xs = [int(b.pos_x[e.tile]) for e in fl_st["active_e"]]
            b_xs = [int(b.pos_x[br.tile]) for br in bros]
            avg_ex = sum(e_xs) / float(len(e_xs))
            avg_bx = sum(b_xs) / float(len(b_xs))
            edge_clear = 5.0 if allow_r2 else 4.0
            if avg_ex > avg_bx:
                if avg_bx < edge_clear:
                    return False
            else:
                if avg_bx > b.width - (edge_clear + 1.0):
                    return False
            if st_s is not None:
                st_s["flat_retreat_r1_latched"] = (b.round == 1)
                st_s["flat_retreat_latched_round"] = b.round
        return True

    def _try_flat_retreat_kite_step(self, b: HeadlessBattle, actor: ActorState):
        """Gen 70 (P6) + 348dd0f + Gen 72 adaptive R2: Squad-wide flat-ground 2-tile retreat."""
        p6_mode = self.p.get("g70_flat_retreat_kite", 0.0)
        allow_r2 = b.round == 2 and self.p.get("g72_adaptive_r2_kite", 0.0) >= 0.5
        if p6_mode < 0.5 or (b.round != 1 and not allow_r2) or actor.side != 0 or actor.faction != 1 or actor.is_rooted:
            return None
        if getattr(actor, "_flat_retreat_done_round", -1) == b.round or (b.round == 1 and getattr(actor, "_flat_retreat_r1_done", False)) or b.zoc_count_at(actor.tile, 0) > 0:
            return None
        fl_st = self._assess_frontline_state(b)
        if not self._should_flat_retreat_kite_r1(b, fl_st):
            return None

        enemies = fl_st["active_e"]
        my_t = actor.tile
        my_lvl = int(b.levels[my_t])
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        is_caster = self._is_caster_role(actor)
        is_ranged = actor.is_armed_ranged

        # 1. Ranged unit: if a clean shot is available AND enough AP remains to shoot + retreat 2 tiles (`>= shoot_ap + 4`), SHOOT FIRST!
        if is_ranged and actor.main is not None and b.has_usable_ammo(actor):
            w = actor.main
            loaded_ok = not (w.is_xbow or w.is_firearm) or w.is_loaded
            if loaded_ok:
                rng_sks = [
                    sk for sk in actor.skills.values()
                    if sk.is_atk and sk.is_ranged and actor.ap >= sk.ap + 4 and avail_fat >= sk.fat + 8
                ]
                if rng_sks and self._has_meaningful_ranged_shot_from_tile(b, actor, my_t, enemies, check_afford=True):
                    # Check specifically that at least one affordable `ap + 4 <= actor.ap` ranged skill can hit a target now
                    can_shoot_then_ret = False
                    for e in enemies:
                        if e.cls in ("ghost", "rf_banshee") or "ghost" in e.flags:
                            continue
                        d_e = b.tile_dist(my_t, e.tile)
                        if not has_line_of_sight(my_t, e.tile, b.eff_vision(my_t, e.tile, actor.vision), b.dist_mat, b.pos_x, b.pos_y, b.levels, b.blocks_los, b.grid_lookup):
                            continue
                        for sk in rng_sks:
                            no_el = sk.id in ("actives.shoot_stake", "actives.fire_handgonne")
                            lvl_adv = 0 if no_el else (max(0, my_lvl - int(b.levels[e.tile])) if sk.max_r >= 4 else 0)
                            if sk.min_r <= d_e <= sk.max_r + lvl_adv:
                                can_shoot_then_ret = True
                                break
                        if can_shoot_then_ret:
                            break
                    if can_shoot_then_ret:
                        ttr_f = self.p.get("fix_through_the_ranks", 0.0) >= 0.5
                        if self._try_ranged_attack_from_here(b, actor, allow_ff=False, respect_through_ranks=ttr_f):
                            return True

        # 2. Compute retreat step AP budget (Sync 348dd0f: melee non-caster/non-ranged allow up to 6 AP for 3-AP tundra/snow tiles;
        #    Mentor strictly preserves Unleash + Free Summon AP!)
        if is_caster:
            unl_sk = actor.skills.get("actives.unleash_companion")
            need_unl = ("isChief" in actor.flags) and unl_sk is not None and not b.lich_deployed
            has_free_sum = (
                getattr(b, "_active_persp_side", 0) == 0
                and ("actives.pale_summon_zombie" in actor.skills or "actives.pale_summon_skeleton" in actor.skills)
                and (b.zombie_free_left + b.skel_free_left) > 0
            )
            if 1.5 <= p6_mode < 2.5:
                req_cast_ap = 4 if has_free_sum else (3 if need_unl else 0)
                max_mv_ap = min(6, actor.ap - req_cast_ap)
                max_steps = 2
            else:
                req_cast_ap = (3 if need_unl else 0) + (4 if has_free_sum else 0)
                max_mv_ap = min(6, actor.ap - req_cast_ap)
                max_steps = 2 if max_mv_ap >= 4 else 1
            fat_res = 22 if has_free_sum else 10
            avail_fat = max(0, avail_fat - fat_res)
        else:
            max_mv_ap = min(4, actor.ap) if is_ranged else min(6, actor.ap)
            max_steps = 2

        if max_mv_ap < 2 or avail_fat < 4:
            actor._flat_retreat_done_round = b.round
            if b.round == 1:
                actor._flat_retreat_r1_done = True
            return None

        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            my_t, actor.side, max_mv_ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        cur_avg = sum(b.tile_dist(my_t, e.tile) for e in enemies) / float(len(enemies))
        cur_min = min(b.tile_dist(my_t, e.tile) for e in enemies)

        # Sync 348dd0f: VIP no-retreat-behind guard & unacted rear blocker detection (`WaitForRear`).
        max_done_vip_avg = 999.0
        unacted_rear_blocking = False
        if not is_caster and not is_ranged:
            for bro in fl_st["bros"]:
                if bro.uid == actor.uid:
                    continue
                if (self._is_caster_role(bro) or bro.is_armed_ranged) and bro.is_turn_done:
                    v_avg = sum(b.tile_dist(bro.tile, e.tile) for e in enemies) / float(len(enemies))
                    if v_avg < max_done_vip_avg:
                        max_done_vip_avg = v_avg
                if not bro.is_turn_done and b.tile_dist(my_t, bro.tile) <= 2:
                    b_avg = sum(b.tile_dist(bro.tile, e.tile) for e in enemies) / float(len(enemies))
                    if b_avg > cur_avg + 0.35:
                        unacted_rear_blocking = True

        best_t = -1
        best_sc = 0.0
        for t in range(b.n_tiles):
            st = int(best_steps[t])
            ap_c = int(best_ap[t])
            if t == my_t or st <= 0 or st > max_steps or ap_c > max_mv_ap:
                continue
            if b.bad_terrain[t] or b.hazard_turns[t] > 0 or b.zoc_count_at(t, 0) > 0:
                continue
            if int(b.levels[t]) < my_lvl:
                continue
            # Keep 1-tile safety margin from map edge so backline/summons aren't cramped
            tx = int(b.pos_x[t])
            if tx <= 0 or tx >= b.width - 1:
                continue
            t_avg = sum(b.tile_dist(t, e.tile) for e in enemies) / float(len(enemies))
            t_min = min(b.tile_dist(t, e.tile) for e in enemies)
            gain_d = t_avg - cur_avg
            min_gain = 0.55 if st == 1 else 0.85
            if gain_d < min_gain or t_min < cur_min:
                continue
            if not is_caster and not is_ranged and max_done_vip_avg < 900.0 and t_avg > max_done_vip_avg + 0.35:
                continue
            if is_caster:
                # Ensure Mentor keeps >= 2 empty adjacent tiles to spawn Lich + Summon!
                empty_adj = sum(
                    1 for d0 in range(6)
                    if b.neighbors[t, d0] >= 0 and b.occ_actor[b.neighbors[t, d0]] < 0
                    and b.static_blocked[b.neighbors[t, d0]] == 0 and abs(int(b.levels[b.neighbors[t, d0]]) - int(b.levels[t])) <= 1
                )
                if empty_adj < 2:
                    continue
            adj_al = sum(
                1 for d0 in range(6)
                if b.neighbors[t, d0] >= 0 and b.occ_actor[b.neighbors[t, d0]] >= 0
                and b.occ_actor[b.neighbors[t, d0]] != actor.uid and b.actors[b.occ_actor[b.neighbors[t, d0]]].side == 0
            )
            # Strongly favor stepping straight back (`gain_d` up to 2.0) and staying aligned in formation (`adj_al`)
            sc = gain_d * 18.0 + (int(b.levels[t]) - my_lvl) * 16.0 + min(2, adj_al) * 4.0 - abs(int(b.pos_y[t]) - int(b.pos_y[my_t])) * 1.2 - ap_c * 0.4
            if sc > best_sc:
                best_sc = sc
                best_t = t

        if best_t >= 0:
            actor._flat_retreat_done_round = b.round
            if b.round == 1:
                actor._flat_retreat_r1_done = True
            actor._opening_fb_round = b.round
            b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
            return True
        if unacted_rear_blocking and not actor.wait_spent:
            _, _, tot_b_fr = self._inspect_pre_slot_turn_queue(b, actor)
            if tot_b_fr > 0:
                return "WAIT"
        actor._flat_retreat_done_round = b.round
        if b.round == 1:
            actor._flat_retreat_r1_done = True
        return None

    def _try_opening_terrain_step(self, b: HeadlessBattle, actor: ActorState):
        """Execute R1-R2 `SEIZE_FORWARD` / `FALLBACK_REAR` OR Gen 63 (#3) `terrain_anchor` (escape Swamp / climb hill)."""
        if b.round > 2 or actor.is_rooted or "isChief" in actor.flags or actor.faction != 1:
            return None
        if b.zoc_count_at(actor.tile, 0) > 0 or getattr(actor, "_opening_fb_round", -1) == b.round or actor.tiles_moved_this_turn > 0:
            return None
        if "effects.shieldwall" in actor.effects or "effects.spearwall" in actor.effects:
            return None
        fl_st = self._assess_frontline_state(b)
        if fl_st["engaged_bros"] > 0 or fl_st["reg"] == "CRUSHING" or not fl_st["active_e"]:
            return None
        # Yield to `0a. RangedBaitPhase1Active` (`565-575 > 545`) or even-ranged standoff Wait when enemy has >=2 shooters without player ranged advantage!
        if (b.round == 1 and fl_st["e_proj"] >= 4.0 and fl_st["e_proj"] > fl_st["p_proj"] + 2.0) or (fl_st["e_proj"] >= 3.0 and not fl_st["ranged_adv"] and not bool(b.bad_terrain[actor.tile])):
            return None
        enemies = fl_st["active_e"]

        on_bad_terrain = bool(b.bad_terrain[actor.tile])
        if actor.is_armed_ranged and not on_bad_terrain:
            if actor.main is not None and (actor.main.is_xbow or actor.main.is_firearm) and not actor.main.is_loaded:
                return None

        plan = self._get_opening_terrain_plan(b)
        mode = plan.get("mode", "NONE")
        min_melee = min((b.tile_dist(actor.tile, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
        if min_melee <= (2 if actor.is_armed_ranged else 1):
            return None
        if not actor.is_armed_ranged and (mode != "FALLBACK_REAR" or b.round >= 2) and self._has_cohesive_same_turn_strike(b, actor, fl_st):
            return None

        my_lvl = int(b.levels[actor.tile])
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        res_ap = 4 if (actor.has_shield and "actives.shieldwall" in actor.skills and (fl_st["e_proj"] >= 3.0 or min_melee <= 5)) else 0
        if actor.is_armed_ranged:
            shoot_ap = 3 if (actor.main is not None and actor.main.is_xbow) else 4
            if actor.ap - shoot_ap >= 3:
                res_ap = max(res_ap, shoot_ap)
            elif min_melee <= 9:
                res_ap = max(res_ap, shoot_ap)

        use_g65_slot = self.p.get("g65_opening_slot_match", 0.0) >= 0.5 and any(a.alive and a.side == 0 and "isChief" in a.flags for a in b.actors)
        slot_plan = self._get_opening_slot_plan(b) if use_g65_slot else None

        if mode == "FALLBACK_REAR":
            cur_avg = sum(b.tile_dist(actor.tile, e.tile) for e in enemies) / float(len(enemies))
            cur_min = min(b.tile_dist(actor.tile, e.tile) for e in enemies)
            if my_lvl >= plan["target_lvl"] and my_lvl > plan["base_lvl"] + 0.25 and cur_avg >= plan["avg_dist"] + 0.25:
                return None
            max_mv_ap = min(actor.ap - res_ap, 6)
            if max_mv_ap >= 2:
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, max_mv_ap, avail_fat,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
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
                    if actor.is_armed_ranged and not climbs and my_lvl > plan["base_lvl"] + 0.25:
                        continue
                    if (cur_avg - t_avg) > -0.30 and not climbs:
                        continue
                    if t_min < cur_min:
                        continue
                    if t_avg > plan["avg_dist"] + plan["max_back"] + 0.85 and not climbs:
                        continue
                    adj_allies = sum(1 for d in range(6) if b.neighbors[t, d] >= 0 and b.occ_actor[b.neighbors[t, d]] >= 0 and b.actors[b.occ_actor[b.neighbors[t, d]]].side == 0)
                    sc = ((int(b.levels[t]) - my_lvl) * 36.0 + (14.0 if t in plan["rear_tiles"] else 6.0)) if climbs else (14.0 + min(2.0, t_avg - cur_avg) * 7.0)
                    sc += min(2, adj_allies) * 6.0 - int(best_ap[t]) * 0.8
                    if slot_plan is not None:
                        sc += self._opening_slot_bias_at(b, actor, t, slot_plan)
                    if sc > best_sc:
                        best_sc = sc
                        best_t = t
                if best_t >= 0:
                    if slot_plan is not None and slot_plan["assigned"].get(actor.uid) == best_t:
                        b.stats["slot_matches"] += 1
                    actor._opening_fb_round = b.round
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True
            return None

        if mode == "SEIZE_FORWARD" and min_melee >= (5 if actor.is_armed_ranged else (3 if actor.has_shield else 4)):
            if my_lvl >= plan["target_lvl"] and my_lvl > plan["base_lvl"] + 0.25 and not on_bad_terrain:
                return None
            max_mv_ap = min(actor.ap - res_ap, 4 if actor.is_armed_ranged else 6)
            if max_mv_ap >= 2:
                cur_avg_sf = sum(b.tile_dist(actor.tile, e.tile) for e in enemies) / float(len(enemies))
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, max_mv_ap, avail_fat,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_t = -1
                best_sc = 0.0
                for t in range(b.n_tiles):
                    if t == actor.tile or int(best_ap[t]) > max_mv_ap or int(best_steps[t]) > 2 or b.bad_terrain[t] or b.hazard_turns[t] > 0:
                        continue
                    if b.zoc_count_at(t, 0) > 0 or int(b.levels[t]) <= my_lvl:
                        continue
                    t_avg_sf = sum(b.tile_dist(t, e.tile) for e in enemies) / float(len(enemies))
                    if t_avg_sf > cur_avg_sf + 0.15:
                        continue
                    t_min_m = min((b.tile_dist(t, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
                    if t_min_m < (5 if actor.is_armed_ranged else (3 if actor.has_shield else 4)):
                        continue
                    adj_al = sum(1 for d in range(6) if b.neighbors[t, d] >= 0 and b.occ_actor[b.neighbors[t, d]] >= 0 and b.actors[b.occ_actor[b.neighbors[t, d]]].side == 0)
                    if adj_al == 0 and len(fl_st["bros"]) > 2:
                        continue
                    sc = (int(b.levels[t]) - my_lvl) * 34.0 + (16.0 if t in plan["fwd_tiles"] else 4.0) + min(2, adj_al) * 7.0 - int(best_ap[t]) * 0.8
                    if slot_plan is not None:
                        sc += self._opening_slot_bias_at(b, actor, t, slot_plan)
                    if sc > best_sc:
                        best_sc = sc
                        best_t = t
                if best_t >= 0:
                    if slot_plan is not None and slot_plan["assigned"].get(actor.uid) == best_t:
                        b.stats["slot_matches"] += 1
                    actor._opening_fb_round = b.round
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True

        # Gen 63 (#3) + Gen 65 (`g65_opening_slot_match` high-ground shooter perch before Phase-1 Wait against charging camps):
        allow_prewait_rng_perch = (
            use_g65_slot
            and b.round == 1
            and actor.is_armed_ranged
            and my_lvl <= plan["base_lvl"] + 0.25
            and self._enemy_will_charge_r1(fl_st)
            and 4 <= min_melee <= 10
        )
        if (fl_st["hold_line"] and (fl_st["miasma_priests"] == 0 or on_bad_terrain)) or allow_prewait_rng_perch:
            max_mv_ap = min(actor.ap - res_ap, 4 if actor.is_armed_ranged else 5)
            if max_mv_ap >= 2:
                best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
                    actor.tile, actor.side, max_mv_ap, avail_fat,
                    actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
                    b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
                )
                best_t = -1
                best_sc = 0.0
                for t in range(b.n_tiles):
                    if t == actor.tile or int(best_ap[t]) > max_mv_ap or int(best_steps[t]) > (1 if allow_prewait_rng_perch and not fl_st["hold_line"] else 2) or b.bad_terrain[t] or b.hazard_turns[t] > 0:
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
                    if slot_plan is not None and climbs:
                        sc += self._opening_slot_bias_at(b, actor, t, slot_plan)
                    if sc > best_sc:
                        best_sc = sc
                        best_t = t
                if best_t >= 0:
                    if slot_plan is not None and slot_plan["assigned"].get(actor.uid) == best_t:
                        b.stats["slot_matches"] += 1
                    actor._opening_fb_round = b.round
                    b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
                    return True
        return None

    def _try_post_wait_terrain_anchor(self, b: HeadlessBattle, actor: ActorState) -> bool:
        """Exact port of `bgp_autopilot_frontline.nut:844-872` (`4c. terrain_anchor` AFTER `tacticalWait`):
        On R1-R2 when `OpeningPlan.Mode == 'NONE'` and `engaged_bros == 0`, units at full AP climb adjacent hills or escape Swamp!
        """
        if b.round > 2 or actor.is_rooted or "isChief" in actor.flags or actor.faction != 1:
            return False
        on_bad = bool(b.bad_terrain[actor.tile])
        if b.zoc_count_at(actor.tile, 0) > 0 or getattr(actor, "_opening_fb_round", -1) == b.round or actor.tiles_moved_this_turn > 0:
            return False
        if (actor.ap < actor.ap_max and not on_bad) or "effects.shieldwall" in actor.effects or "effects.spearwall" in actor.effects:
            return False
        fl_st = self._assess_frontline_state(b)
        if fl_st["engaged_bros"] > 0 or fl_st["reg"] == "CRUSHING" or not fl_st["active_e"]:
            return False
        if fl_st["miasma_priests"] > 0 and not on_bad:
            return False
        plan = self._get_opening_terrain_plan(b)
        if plan.get("mode", "NONE") != "NONE" and not on_bad:
            return False
        enemies = fl_st["active_e"]
        my_lvl = int(b.levels[actor.tile])
        if actor.is_armed_ranged and not on_bad:
            if actor.main is not None and (actor.main.is_xbow or actor.main.is_firearm) and not actor.main.is_loaded:
                return False
            if my_lvl >= 1 and self._has_meaningful_ranged_shot_from_tile(b, actor, actor.tile, enemies, check_afford=True):
                return False
        elif not actor.is_armed_ranged and self._has_cohesive_same_turn_strike(b, actor, fl_st):
            return False

        min_melee = min((b.tile_dist(actor.tile, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
        if min_melee > 14 or min_melee <= 1:
            return False
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        res_ap = 4 if (actor.has_shield and "actives.shieldwall" in actor.skills and (fl_st["e_proj"] >= 3.0 or min_melee <= 5)) else 0
        if actor.is_armed_ranged and self._has_meaningful_ranged_shot_from_tile(b, actor, actor.tile, enemies, check_afford=True):
            res_ap = max(res_ap, 3 if (actor.main is not None and actor.main.is_xbow) else 4)
        max_mv_ap = min(actor.ap - res_ap, 4 if actor.is_armed_ranged else 6)
        if max_mv_ap < 2:
            return False
        use_g65_slot = self.p.get("g65_opening_slot_match", 0.0) >= 0.5 and any(a.alive and a.side == 0 and "isChief" in a.flags for a in b.actors)
        slot_plan = self._get_opening_slot_plan(b) if use_g65_slot else None
        cur_avg_ta = sum(b.tile_dist(actor.tile, e.tile) for e in enemies) / float(len(enemies))
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, max_mv_ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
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
            leaves_swamp = on_bad and not b.bad_terrain[t] and int(b.levels[t]) >= my_lvl
            if not climbs and not leaves_swamp:
                continue
            if b.round >= 2 and not fl_st["hold_line"] and not leaves_swamp:
                t_avg_ta = sum(b.tile_dist(t, e.tile) for e in enemies) / float(len(enemies))
                if t_avg_ta > cur_avg_ta + 0.50:
                    continue
            t_min_m = min((b.tile_dist(t, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
            if (actor.is_armed_ranged or not actor.has_shield) and t_min_m <= 2:
                continue
            if not actor.has_shield and min_melee <= 4 and t_min_m < min_melee:
                continue
            near_al2 = sum(1 for br in fl_st["bros"] if br.uid != actor.uid and b.tile_dist(t, br.tile) <= 2)
            if near_al2 == 0 and len(fl_st["bros"]) > 2:
                continue
            adj_al = sum(1 for d in range(6) if b.neighbors[t, d] >= 0 and b.occ_actor[b.neighbors[t, d]] >= 0 and b.actors[b.occ_actor[b.neighbors[t, d]]].side == 0)
            sc = (int(b.levels[t]) - my_lvl) * 20.0 + (18.0 if leaves_swamp else 0.0) + min(2, adj_al) * 5.0 - int(best_ap[t]) * 0.8
            if slot_plan is not None and climbs:
                sc += self._opening_slot_bias_at(b, actor, t, slot_plan)
            if sc > best_sc:
                best_sc = sc
                best_t = t
        if best_t >= 0:
            if slot_plan is not None and slot_plan["assigned"].get(actor.uid) == best_t:
                b.stats["slot_matches"] += 1
            actor._opening_fb_round = b.round
            b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
            return True
        return False

    def _try_r1_ranged_bait_step(self, b: HeadlessBattle, actor: ActorState) -> bool:
        """Exact port of `findRangedBaitStepTile` (`autopilot.nut:4663-4716`): Shieldbearer steps <=2 safe hexes (<=4 AP, keeping >=4 AP) before R1 Wait!"""
        p1_mode_s = self.p.get("g70_r1_shield_bait_screen", 0.0)
        use_g70_p1 = p1_mode_s >= 0.5
        fl_st_b = self._assess_frontline_state(b) if use_g70_p1 else None
        enemies = [
            e for e in b.actors
            if e.alive and not e.is_non_combatant and e.side != actor.side and e.morale != MORALE_FLEEING and b.is_visible_to_player(e)
        ]
        if not enemies:
            return False
        melee_e = [e for e in enemies if not e.is_armed_ranged]
        cur_mmd = min((b.tile_dist(actor.tile, e.tile) for e in melee_e), default=99)
        min_allow_cur = 3 if p1_mode_s >= 1.5 else (4 if use_g70_p1 else 5)
        if melee_e and cur_mmd < min_allow_cur:
            return False
        max_steps_b = 1 if (use_g70_p1 and ((fl_st_b is not None and fl_st_b["hold_line"]) or cur_mmd <= 4)) else 2
        max_mv_ap = min(2 if max_steps_b == 1 else 4, actor.ap - 4)
        if max_mv_ap < 2 or actor.is_rooted:
            return False
        ranged_e = [e for e in enemies if e.is_armed_ranged and b.has_usable_ammo(e)] if use_g70_p1 else []
        near_sh_t = min(ranged_e, key=lambda e: b.tile_dist(actor.tile, e.tile)).tile if ranged_e else -1
        screen_vips = [
            a for a in b.actors
            if a.alive and a.side == actor.side and a.uid != actor.uid
            and ("isChief" in a.flags or a.is_armed_ranged or not a.has_shield)
        ] if (use_g70_p1 and near_sh_t >= 0) else []
        has_fast_chg = use_g70_p1 and any(
            ("actives.charge" in e.skills or "wolfrider" in e.cls) and b.tile_dist(actor.tile, e.tile) <= 7
            for e in melee_e
        )
        min_safe_md = 4 if has_fast_chg else (2 if (p1_mode_s >= 1.5 and cur_mmd == 3) else 3)
        cur_avg = sum(b.tile_dist(actor.tile, e.tile) for e in enemies) / len(enemies)
        avail_fat = max(0, actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        best_ap, best_fat, best_steps, _ = compute_reachable_dijkstra(
            actor.tile, actor.side, max_mv_ap, avail_fat,
            actor.move_ap_costs(), actor.fat_costs, actor.lvl_ap, actor.lvl_fat, actor.max_trav_lvl, int(actor.ignores_movement_zoc),
            b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
        )
        best_t = -1
        best_sc = 0.0
        cur_lvl = int(b.levels[actor.tile])
        for t in range(b.n_tiles):
            ap_c = int(best_ap[t])
            st_c = int(best_steps[t])
            if ap_c > max_mv_ap or st_c > max_steps_b or t == actor.tile or b.bad_terrain[t] or b.hazard_turns[t] > 0:
                continue
            if b.zoc_count_at(t, actor.side) > 0 or int(b.levels[t]) < cur_lvl:
                continue
            if melee_e and min(b.tile_dist(t, e.tile) for e in melee_e) < min_safe_md:
                continue
            new_avg = sum(b.tile_dist(t, e.tile) for e in enemies) / len(enemies)
            if new_avg >= cur_avg - 0.35 and int(b.levels[t]) <= cur_lvl:
                continue
            adj_sh = b.adj_shield_allies(actor, at_tile=t)
            scr_b = 0.0
            if near_sh_t >= 0 and screen_vips:
                dt_sh = b.tile_dist(t, near_sh_t)
                for vp in screen_vips:
                    if b.tile_dist(t, vp.tile) <= 3 and dt_sh < b.tile_dist(vp.tile, near_sh_t):
                        scr_b += 14.0 if "isChief" in vp.flags else 4.0
                scr_b = min(20.0, scr_b)
            sc = (cur_avg - new_avg) * 14.0 + (8.0 if st_c == 2 else 2.0) + (int(b.levels[t]) - cur_lvl) * 24.0 + min(2, adj_sh) * 7.0 + scr_b - ap_c * 0.4
            if sc > best_sc:
                best_sc = sc
                best_t = t
        if best_t >= 0:
            actor.ranged_bait_stepped_round = 1
            b.move_actor_along_path(actor, best_t, int(best_ap[best_t]), int(best_fat[best_t]), int(best_steps[best_t]))
            return True
        return False

    # ------------------------------------------------------------------
    # Gen 65 (#1): Lightweight Public-Observation Belief Particles (`<= 3` per decision)
    # ------------------------------------------------------------------
    def _enemy_will_charge_r1(self, fl_st: dict) -> bool:
        """Predict whether Vanilla/Reforged enemy AI will actively advance into our firing zone on Round 1."""
        if fl_st["miasma_priests"] > 0 or fl_st["heavy_fog_unknown"]:
            return False
        if fl_st["chargers"] >= 2 or (fl_st["no_enemy_ranged"] and not fl_st.get("has_undiscovered", False)):
            return True
        if fl_st.get("has_undiscovered", False):
            return False
        return bool(fl_st["ranged_adv"] and fl_st["p_proj"] > fl_st["e_proj"] + 2.5 and fl_st["e_proj"] <= 4.0)

    def _get_belief_particles(self, b: HeadlessBattle, actor: ActorState) -> List[dict]:
        """Build `1..3` weighted FoW threat hypotheses strictly from public `obs_enemies`, `has_undiscovered`, and allied sight frontier."""
        pub = b.get_public_hostile_info()
        if not pub["has_undiscovered"] and pub["fog_discovered"] <= 0:
            return []
        persp_s = getattr(b, "_active_persp_side", 0)
        vis_uids = {e.uid for e in pub["vis_enemies"]}
        allies = [a for a in b.actors if a.alive and a.side == 0]
        if not allies:
            return []
        b_key = (
            b.round,
            persp_s,
            len(vis_uids),
            pub["disc_alive"],
            pub["has_undiscovered"],
            sum(a.tile for a in allies),
        )
        if getattr(b, "_belief_cache_key", None) == b_key and getattr(b, "_belief_cache_val", None) is not None:
            return b._belief_cache_val

        b.stats["fow_particle_queries"] += 1
        particles: List[dict] = []
        obs_map = pub.get("obs_enemies", {})

        # Precompute tile visibility to side 0 only on candidate neighborhood tiles
        vis_tile_memo: Dict[int, bool] = {}

        def _is_fog_or_stealth_tile(t_idx: int) -> bool:
            if t_idx < 0 or t_idx >= b.n_tiles or b.static_blocked[t_idx] != 0 or b.occ_actor[t_idx] >= 0:
                return False
            if b.hides_entity[t_idx] != 0:
                return not any(b.tile_dist(al.tile, t_idx) <= 1 for al in allies)
            if t_idx not in vis_tile_memo:
                vis_tile_memo[t_idx] = b.is_tile_visible_to_side(t_idx, viewer_side=0)
            return not vis_tile_memo[t_idx]

        # 1. Hypotheses from previously spotted enemies who vanished into fog/bushes (`obs_enemies - vis_uids`)
        for oid in sorted(obs_map.keys()):
            if oid in vis_uids:
                continue
            rec = obs_map[oid]
            lst = int(rec.get("last_seen_tile", -1))
            if lst < 0 or lst >= b.n_tiles:
                continue
            dt = max(1, b.round - int(rec.get("last_seen_round", b.round)))
            rad = min(5, dt * 2)
            best_ft = -1
            best_f_d = 999
            if not rec.get("cleared_last_tile", False) and _is_fog_or_stealth_tile(lst):
                best_ft = lst
                best_f_d = min(b.tile_dist(al.tile, lst) for al in allies)
            else:
                for t in range(b.n_tiles):
                    if b.tile_dist(lst, t) > rad or not _is_fog_or_stealth_tile(t):
                        continue
                    d_al = min(b.tile_dist(al.tile, t) for al in allies)
                    if d_al < best_f_d:
                        best_f_d = d_al
                        best_ft = t
            if best_ft >= 0:
                # Retain >= 0.28 "unit absent / rotated elsewhere" prior so particles never cause paralysis
                w_p = min(0.72, 0.72 * (0.82 ** (dt - 1))) * (0.65 if rec.get("cleared_last_tile", False) else 1.0)
                if w_p >= 0.22:
                    thr_p = 1.30 if rec.get("has_2h", False) else (0.85 if rec.get("HasShield", rec.get("has_shield", False)) else 1.05)
                    particles.append({
                        "tile": best_ft,
                        "weight": w_p,
                        "is_ranged": bool(rec.get("is_ranged", False)),
                        "reach": int(rec.get("ideal_range", 1)),
                        "threat": thr_p,
                        "from_obs": True,
                    })

        # 2. Hypotheses along the forward fog/bush frontier when undiscovered enemies remain (`has_undiscovered == True`)
        if pub["has_undiscovered"] and len(particles) < 3:
            ally_xs = [int(b.pos_x[al.tile]) for al in allies]
            avg_ax = sum(ally_xs) / float(len(ally_xs))
            avg_ay = sum(int(b.pos_y[al.tile]) for al in allies) / float(len(allies))
            enemy_east = avg_ax < (b.width - 1) * 0.5
            frontier_cands: List[Tuple[float, int]] = []
            for t in range(b.n_tiles):
                if b.static_blocked[t] != 0 or b.occ_actor[t] >= 0:
                    continue
                tx = int(b.pos_x[t])
                if enemy_east and tx < avg_ax + 1.0:
                    continue
                if (not enemy_east) and tx > avg_ax - 1.0:
                    continue
                min_ad = min(b.tile_dist(al.tile, t) for al in allies)
                if min_ad < 2 or min_ad > 8:
                    continue
                if not _is_fog_or_stealth_tile(t):
                    continue
                # Must sit right on the fog/bush boundary (within 1..2 hexes of a visible tile or bush pocket)
                y_err = abs(int(b.pos_y[t]) - avg_ay)
                bush_b = 3.5 if b.hides_entity[t] != 0 else 0.0
                f_sc = -min_ad * 3.0 - y_err * 0.8 + bush_b
                frontier_cands.append((f_sc, t))
            frontier_cands.sort(key=lambda x: x[0], reverse=True)
            base_fw = 0.50 if (b.round <= 2 and len(vis_uids) <= 3) else 0.38
            for _, ft in frontier_cands:
                if len(particles) >= 3:
                    break
                if any(b.tile_dist(ft, ep["tile"]) < 4 for ep in particles):
                    continue
                # Only assign elevated ambush weight to stealth bushes (`hides_entity`) or close occlusion (`min_d <= 5`, e.g. Night / ridge shadow)
                min_fd = min(b.tile_dist(al.tile, ft) for al in allies)
                if b.hides_entity[ft] == 0 and min_fd > 5:
                    continue
                particles.append({
                    "tile": ft,
                    "weight": base_fw if b.hides_entity[ft] != 0 else (base_fw * 0.75),
                    "is_ranged": False,
                    "reach": 1,
                    "threat": 1.05,
                    "from_obs": False,
                })

        particles.sort(key=lambda p: p["weight"] * p["threat"], reverse=True)
        res_p = particles[:3]
        b._belief_cache_key = b_key
        b._belief_cache_val = res_p
        return res_p

    def _fog_melee_exposure_at(self, b: HeadlessBattle, actor: ActorState, tile_idx: int) -> float:
        """Compute unscreened fog-ambush melee exposure at `tile_idx` (never rewards stopping at fog edge!)."""
        particles = self._get_belief_particles(b, actor)
        if not particles:
            return 0.0
        risk = 0.0
        for p in particles:
            if p["is_ranged"]:
                continue
            pt = p["tile"]
            d = b.tile_dist(tile_idx, pt)
            reach = p["reach"]
            if d > reach + 1:
                continue
            # Check if an adjacent allied shieldbearer or undead summon screens `tile_idx` toward `pt`
            screened = any(
                b.neighbors[tile_idx, dn] >= 0
                and b.occ_actor[b.neighbors[tile_idx, dn]] >= 0
                and b.occ_actor[b.neighbors[tile_idx, dn]] != actor.uid
                and b.actors[b.occ_actor[b.neighbors[tile_idx, dn]]].side == 0
                and (
                    b.actors[b.occ_actor[b.neighbors[tile_idx, dn]]].has_shield
                    or b.actors[b.occ_actor[b.neighbors[tile_idx, dn]]].faction == 2
                )
                and b.tile_dist(b.neighbors[tile_idx, dn], pt) <= d
                for dn in range(6)
            )
            if screened:
                continue
            prox_w = 1.0 if d <= reach else 0.55
            risk += p["weight"] * p["threat"] * prox_w
        return risk

    def _try_fog_contact_vanguard(self, b: HeadlessBattle, actor: ActorState):
        """1:1 parity with Squirrel `frontline_movement.nut:findFogContactVanguardTile` (cohesive shield-first fog advance when 0 enemies are visible; NEVER returns WAIT)."""
        if actor.is_rooted or b.zoc_count_at(actor.tile, actor.side) > 0:
            return None
        pub = b.get_public_hostile_info()
        if pub["vis_enemies"] or (not pub["has_undiscovered"] and pub["fog_discovered"] <= 0):
            return None
        if self._is_caster_role(actor):
            return None

        particles = self._get_belief_particles(b, actor)
        if not particles:
            return None
        goal_t = int(particles[0]["tile"])
        cur_gd = b.tile_dist(actor.tile, goal_t)
        is_shield = actor.has_shield
        is_ranged = self._is_ranged_role(actor)

        tank_min_gd = 99
        has_tank = False
        for u in b.actors:
            if not u.alive or u.side != actor.side or u.uid == actor.uid:
                continue
            if u.has_shield or u.is_lich:
                has_tank = True
                d_tk = b.tile_dist(u.tile, goal_t)
                if d_tk < tank_min_gd:
                    tank_min_gd = d_tk

        res_ap = 0
        if is_shield and cur_gd <= 5 and actor.ap >= 6 and "actives.shieldwall" in actor.skills:
            res_ap = 4
        elif is_ranged:
            res_ap = 4
        mv_ap = min(actor.ap - res_ap, 4)
        if mv_ap < 2:
            return None

        avail_fat = (actor.fat_max - actor.fat) if actor.uses_fatigue() else 999
        ap_c, fat_c, steps_c, parents = b.bfs_reachable(actor, max_ap=mv_ap)
        my_lvl = int(b.levels[actor.tile])
        best_t = -1
        best_sc = -999.0
        for t in range(b.n_tiles):
            if t == actor.tile or ap_c[t] <= 0 or ap_c[t] > mv_ap or steps_c[t] > 2 or fat_c[t] > avail_fat:
                continue
            if b.occ_actor[t] >= 0 or b.static_blocked[t] != 0 or b.hazard_turns[t] > 0:
                continue
            if b.zoc_count_at(t, actor.side) > 0:
                continue
            new_gd = b.tile_dist(t, goal_t)
            t_lvl = int(b.levels[t])
            if new_gd >= cur_gd and t_lvl <= my_lvl:
                continue
            if (not is_shield) and has_tank and new_gd < tank_min_gd:
                continue
            if is_ranged and new_gd <= 3:
                continue
            adj_al = 0
            adj_sh = 0
            for d0 in range(6):
                nb = b.neighbors[t, d0]
                if nb >= 0 and b.occ_actor[nb] >= 0:
                    oa = b.actors[b.occ_actor[nb]]
                    if oa.alive and oa.side == actor.side and oa.uid != actor.uid:
                        adj_al += 1
                        if oa.has_shield:
                            adj_sh += 1
            sc = (cur_gd - new_gd) * 12.0 + t_lvl * 8.0 + min(2, adj_sh) * 6.0 + min(2, adj_al) * 4.0 - float(ap_c[t]) * 0.8
            if sc > best_sc:
                best_sc = sc
                best_t = t
        if best_t >= 0:
            if b.move_actor(actor, best_t, int(ap_c[best_t]), int(fat_c[best_t]), int(steps_c[best_t]), parents):
                b.stats["fow_vanguard_moves"] += 1
                return True
        return None

    # ------------------------------------------------------------------
    # Gen 65 (#2): Soft-Biased Opening Team Slot Assignment (`<= 16 x 6`, Greedy + 2-Opt)
    # ------------------------------------------------------------------
    def _get_opening_slot_plan(self, b: HeadlessBattle) -> dict:
        """Assign non-caster player brothers (`<= 16`) to de-conflicted opening perches/lanes and reserve Mentor summon hexes."""
        persp_s = getattr(b, "_active_persp_side", 0)
        bros = [a for a in b.actors if a.alive and a.side == 0 and a.faction == 1 and not a.is_summon]
        pub = b.get_public_hostile_info()
        enemies = [e for e in pub["vis_enemies"] if e.morale != MORALE_FLEEING]
        sl_key = (b.round, persp_s, len(enemies), sum(a.tile for a in bros if "isChief" in a.flags))
        if getattr(b, "_slot_plan_key", None) == sl_key and getattr(b, "_slot_plan_val", None) is not None:
            return b._slot_plan_val

        empty_plan = {"assigned": {}, "owner_of_tile": {}, "reserved_summon": set(), "bridge_tiles": {}}
        skel_cnt_sl = sum(1 for e in enemies if "skeleton" in e.flags)
        champ_skel_breach = b.oath == 1 and skel_cnt_sl * 2 >= len(enemies)
        max_slot_r = 1 if b.oath == 0 else 2
        min_open_ed = min((b.tile_dist(a.tile, e.tile) for a in bros for e in enemies), default=99)
        chief = next((a for a in bros if "isChief" in a.flags), None)
        if b.round > max_slot_r or not bros or chief is None or not enemies or champ_skel_breach or min_open_ed > 11 or any(b.zoc_count_at(a.tile, 0) > 0 for a in bros):
            b._slot_plan_key = sl_key
            b._slot_plan_val = empty_plan
            return empty_plan

        # 1. Reserve 1..2 empty adjacent summon hexes beside Mentor (`isChief`) toward enemy hotspot
        reserved_summon: Set[int] = set()
        if not b.lich_deployed or (b.zombie_free_left + b.skel_free_left) > 1:
            hot_e = min(enemies, key=lambda e: b.tile_dist(chief.tile, e.tile))
            c_nbs = []
            for dn in range(6):
                nb = int(b.neighbors[chief.tile, dn])
                if nb >= 0 and b.occ_actor[nb] < 0 and b.static_blocked[nb] == 0 and abs(int(b.levels[nb]) - int(b.levels[chief.tile])) <= 1:
                    c_nbs.append((b.tile_dist(nb, hot_e.tile) - int(b.levels[nb]) * 0.5, nb))
            c_nbs.sort(key=lambda x: x[0])
            for _, nb in c_nbs[:2]:
                reserved_summon.add(nb)

        op_plan = self._get_opening_terrain_plan(b)
        base_lvl = float(op_plan.get("base_lvl", 0.0))
        mode = op_plan.get("mode", "NONE")

        # 2. Sort non-caster brothers (`<= 16`) by role slot priority: Ranged -> Shield -> Polearm -> 1-Tile DPS
        non_casters = [a for a in bros if "isChief" not in a.flags][:16]

        def _role_prio(u: ActorState) -> Tuple[int, int]:
            if u.is_armed_ranged:
                return (0, -u.effective_rsk())
            if u.has_shield:
                return (1, -u.effective_mdef())
            if u.ideal_range >= 2:
                return (2, -u.effective_msk())
            return (3, -u.effective_msk())

        non_casters.sort(key=_role_prio)

        # 3. Build compact candidate list (`stay` + up to 5 reachable `1..2`-hex empty tiles) per brother
        cand_map: Dict[int, List[Tuple[float, int]]] = {}
        util_lookup: Dict[Tuple[int, int], float] = {}
        front_avg = min(
            (sum(b.tile_dist(a.tile, e.tile) for e in enemies) / float(len(enemies)) for a in non_casters if not a.is_armed_ranged),
            default=8.0,
        )

        for br in non_casters:
            avail_f = max(0, br.fat_max - br.fat) if br.uses_fatigue() else 999
            res_ap = 3 if (br.is_armed_ranged and br.main is not None and br.main.is_xbow) else (4 if br.is_armed_ranged else 0)
            mv_ap = max(2, min(br.ap_max - res_ap, 4 if br.is_armed_ranged else 6))
            best_ap, _, best_steps, _ = compute_reachable_dijkstra(
                br.tile, br.side, mv_ap, avail_f,
                br.move_ap_costs(), br.fat_costs, br.lvl_ap, br.lvl_fat, br.max_trav_lvl, 0,
                b.neighbors, b.levels, b.tile_types, b.static_blocked, b.occ_actor, b.actor_side, b.actor_has_zoc,
            )

            def _tile_utility(t_idx: int, ap_req: int) -> float:
                tl = float(b.levels[t_idx])
                d_avg = sum(b.tile_dist(t_idx, e.tile) for e in enemies) / float(len(enemies))
                d_min_m = min((b.tile_dist(t_idx, e.tile) for e in enemies if not e.is_armed_ranged), default=99)
                u_sc = 0.0
                if b.bad_terrain[t_idx]:
                    u_sc -= 18.0
                if t_idx in reserved_summon:
                    u_sc -= 24.0
                if br.is_armed_ranged:
                    u_sc += max(0.0, tl - base_lvl) * 38.0
                    if d_min_m < 4:
                        u_sc -= 25.0
                    elif 5 <= d_min_m <= 8:
                        u_sc += 8.0
                    if d_avg < front_avg - 0.15:
                        u_sc -= 22.0
                elif br.has_shield:
                    u_sc += max(0.0, tl - base_lvl) * 26.0
                    if mode == "SEIZE_FORWARD" and t_idx in op_plan["fwd_tiles"]:
                        u_sc += 14.0
                    elif mode == "FALLBACK_REAR" and t_idx in op_plan["rear_tiles"]:
                        u_sc += 10.0
                    blocked_sides = sum(
                        1 for d0 in range(6)
                        if b.neighbors[t_idx, d0] < 0
                        or b.static_blocked[b.neighbors[t_idx, d0]] == 1
                        or abs(int(b.levels[b.neighbors[t_idx, d0]]) - int(tl)) > 1
                    )
                    u_sc += min(2, blocked_sides) * 4.5
                elif br.ideal_range >= 2:
                    u_sc += max(0.0, tl - base_lvl) * 23.0
                    if d_avg < front_avg - 0.10:
                        u_sc -= 14.0
                else:
                    u_sc += max(0.0, tl - base_lvl) * 22.0
                    if d_min_m < 3:
                        u_sc -= 18.0
                return u_sc - ap_req * 0.7

            stay_u = _tile_utility(br.tile, 0)
            util_lookup[(br.uid, br.tile)] = stay_u
            raw_cands: List[Tuple[float, int]] = []
            for t in range(b.n_tiles):
                if t == br.tile or int(best_ap[t]) > mv_ap or int(best_steps[t]) > 2 or b.occ_actor[t] >= 0 or b.static_blocked[t] == 1:
                    continue
                if b.zoc_count_at(t, 0) > 0 or b.hazard_turns[t] > 0:
                    continue
                ut = _tile_utility(t, int(best_ap[t]))
                if ut > stay_u + 3.0:
                    raw_cands.append((ut, t))
            raw_cands.sort(key=lambda x: x[0], reverse=True)
            top_cands = raw_cands[:5] + [(stay_u, br.tile)]
            for ut, tc in top_cands:
                util_lookup[(br.uid, tc)] = ut
            cand_map[br.uid] = top_cands

        # 4. Greedy initial slot assignment + 1-pass pairwise 2-opt swap
        assigned: Dict[int, int] = {}
        taken_tiles: Set[int] = set()
        for br in non_casters:
            chosen = br.tile
            for ut, tc in cand_map[br.uid]:
                if tc == br.tile or tc not in taken_tiles:
                    chosen = tc
                    break
            assigned[br.uid] = chosen
            if chosen != br.tile:
                taken_tiles.add(chosen)

        n_nc = len(non_casters)
        for i in range(n_nc):
            u1 = non_casters[i].uid
            t1 = assigned[u1]
            for j in range(i + 1, n_nc):
                u2 = non_casters[j].uid
                t2 = assigned[u2]
                if t1 == t2:
                    continue
                if (u1, t2) in util_lookup and (u2, t1) in util_lookup:
                    cur_sum = util_lookup[(u1, t1)] + util_lookup[(u2, t2)]
                    swp_sum = util_lookup[(u1, t2)] + util_lookup[(u2, t1)]
                    if swp_sum > cur_sum + 1.0:
                        assigned[u1] = t2
                        assigned[u2] = t1
                        t1 = t2

        # 5. Identify unique step-1 chokepoint bridge tiles for 2-step assignments (`bridge_tile -> owner_uid`)
        bridge_tiles: Dict[int, int] = {}
        for br in non_casters:
            dst = assigned[br.uid]
            if dst != br.tile and b.tile_dist(br.tile, dst) == 2:
                mids = [
                    int(b.neighbors[br.tile, d0])
                    for d0 in range(6)
                    if b.neighbors[br.tile, d0] >= 0
                    and b.occ_actor[b.neighbors[br.tile, d0]] < 0
                    and b.static_blocked[b.neighbors[br.tile, d0]] == 0
                    and b.tile_dist(int(b.neighbors[br.tile, d0]), dst) == 1
                    and abs(int(b.levels[b.neighbors[br.tile, d0]]) - int(b.levels[br.tile])) <= br.max_trav_lvl
                    and abs(int(b.levels[dst]) - int(b.levels[b.neighbors[br.tile, d0]])) <= br.max_trav_lvl
                ]
                if len(mids) == 1:
                    bridge_tiles[mids[0]] = br.uid

        res_plan = {
            "assigned": assigned,
            "owner_of_tile": {t: uid for uid, t in assigned.items() if t != b.actors[uid].tile},
            "reserved_summon": reserved_summon,
            "bridge_tiles": bridge_tiles,
        }
        b._slot_plan_key = sl_key
        b._slot_plan_val = res_plan
        return res_plan

    def _opening_slot_bias_at(self, b: HeadlessBattle, actor: ActorState, tile_idx: int, slot_plan: Optional[dict] = None) -> float:
        """Compute soft opening slot bias (`+9` own slot, `-11` unacted ally's slot, `-18` Mentor summon hex, `-10` bridge)."""
        if slot_plan is None:
            slot_plan = self._get_opening_slot_plan(b)
        bias = 0.0
        if "isChief" not in actor.flags and tile_idx in slot_plan["reserved_summon"]:
            bias -= 18.0
        my_slot = slot_plan["assigned"].get(actor.uid, -1)
        if tile_idx == my_slot and tile_idx != actor.tile:
            bias += 9.0
        else:
            owner_uid = slot_plan.get("owner_of_tile", {}).get(tile_idx, -1)
            if owner_uid >= 0 and owner_uid != actor.uid:
                ow = b.actors[owner_uid]
                if ow.alive and not ow.is_stunned and ow.morale != MORALE_FLEEING and not ow.is_turn_done and ow.tiles_moved_this_turn == 0:
                    bias -= 11.0
        br_owner = slot_plan.get("bridge_tiles", {}).get(tile_idx, -1)
        if br_owner >= 0 and br_owner != actor.uid:
            bow = b.actors[br_owner]
            if bow.alive and not bow.is_turn_done and bow.tiles_moved_this_turn == 0:
                bias -= 10.0
        return bias
